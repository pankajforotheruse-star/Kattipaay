"""Inventory pinned free candidate motion sources; no game asset is modified."""
import hashlib
import json
import pathlib
import re
import sys
import zipfile

from acquire_library import glb_document

REVISION = "fab331eff1cb9c552c60399ea10186ef675cd460"
PACKS = {
    "kaykit": {
        "filename": "KayKit-Character-Animations-Free-1.1.zip",
        "bytes": 14858957,
        "sha256": "65882f31f905ad2e953819648a59287cdeab8f623908d5ef701971d3758be20f",
        "source": "https://kaylousberg.com/game-assets/character-animations",
        "license": "https://kaylousberg.itch.io/kaykit-character-animations",
    },
    "ual2": {
        "filename": "Quaternius-Universal-Animation-Library-2-Standard.zip",
        "bytes": 18735003,
        "sha256": "4008ea208a604773a2b2177d965f0f5d3195498b5bf838c3f5785d68e95f2a68",
        "source": "https://quaternius.itch.io/universal-animation-library-2",
        "license": "https://creativecommons.org/publicdomain/zero/1.0/",
    },
}
MIRROR = "https://media.githubusercontent.com/media/MightyBubble/Ludots-Assets/" + REVISION + "/animations/"

def classify(name):
    # Candidate labels only; never infer direction from a forward clip.
    n = re.sub(r"[^a-z0-9]+", "_", name.lower())
    if not any(w in n for w in ("walk", "running", "run_", "jog", "strafe", "step")):
        return None
    if "dodge" in n or "attack" in n or "jump" in n:
        return None
    backward = bool(re.search(r"(?:^|_)(?:bwd|backward|backwards|back)(?:_|$)", n))
    left = bool(re.search(r"(?:^|_)(?:l|left)(?:_|$)", n))
    right = bool(re.search(r"(?:^|_)(?:r|right)(?:_|$)", n))
    if left and right:
        return None
    if backward and left:
        return "back_left"
    if backward and right:
        return "back_right"
    if backward:
        return "backward"
    if left:
        return "left"
    if right:
        return "right"
    return None

def inventory(key, archive):
    spec = PACKS[key]
    payload = archive.read_bytes()
    if len(payload) != spec["bytes"] or hashlib.sha256(payload).hexdigest() != spec["sha256"]:
        raise ValueError(f"{key}: archive integrity mismatch")
    files = []
    with zipfile.ZipFile(archive) as z:
        for member in sorted(z.infolist(), key=lambda m: m.filename):
            if member.is_dir() or not member.filename.lower().endswith(".glb"):
                continue
            if not 0 < member.file_size <= 64 * 1024 * 1024:
                raise ValueError("Unexpected GLB size: " + member.filename)
            data = z.read(member)
            doc = glb_document(data)
            nodes = doc.get("nodes", [])
            joints = {j for skin in doc.get("skins", []) for j in skin["joints"]}
            # Animation-only exports may have a named node hierarchy without skins.
            joint_scope = joints or set(range(len(nodes)))
            names = []
            candidates = []
            for anim in doc.get("animations", []):
                name = anim.get("name", "")
                if not name or name in names:
                    raise ValueError("Missing or duplicate animation name in " + member.filename)
                names.append(name)
                category = classify(name)
                channels = anim.get("channels", [])
                rotation = [ch for ch in channels if ch["target"].get("path") == "rotation"
                            and ch["target"].get("node") in joint_scope]
                if not category or not rotation:
                    continue
                times = []
                for ch in rotation:
                    sampler = anim["samplers"][ch["sampler"]]
                    accessor = doc["accessors"][sampler["input"]]
                    if "min" in accessor and "max" in accessor:
                        times.append(float(accessor["max"][0])-float(accessor["min"][0]))
                candidates.append({"name": name, "category": category,
                    "rotation_channels":len(rotation), "duration_s":max(times, default=None)})
            if names:
                files.append({"member":member.filename, "sha256":hashlib.sha256(data).hexdigest(),
                    "joint_count":len(joints), "nodes":len(nodes), "clips":names, "candidates":candidates})
    if not files:
        raise ValueError(f"{key}: no animated GLB found")
    return {"pack":key, "source":spec["source"], "license_reference":spec["license"],
        "archive_sha256":spec["sha256"], "mirror_revision":REVISION,
        "files":files, "categories":sorted({c["category"] for f in files for c in f["candidates"]})}

KAYKIT_MEMBER = "KayKit_Character_Animations_1.1/Animations/gltf/Rig_Medium/Rig_Medium_MovementAdvanced.glb"
KAYKIT_MEMBER_SHA256 = "8b2317cf81e3f24149e4b791c27e1932bebd46cd378ed962e7d27d642fad8c56"

def extract_kaykit_member(archive, destination):
    spec = PACKS["kaykit"]
    payload = archive.read_bytes()
    if len(payload) != spec["bytes"] or hashlib.sha256(payload).hexdigest() != spec["sha256"]:
        raise ValueError("KayKit archive integrity mismatch")
    with zipfile.ZipFile(archive) as z:
        if sum(i.filename == KAYKIT_MEMBER for i in z.infolist()) != 1:
            raise ValueError("Missing or duplicate KayKit GLB member")
        data = z.read(KAYKIT_MEMBER)
    if hashlib.sha256(data).hexdigest() != KAYKIT_MEMBER_SHA256:
        raise ValueError("KayKit GLB integrity mismatch")
    destination.write_bytes(data)
    print("DIRECTIONAL_SOURCE_MEMBER: PASS", KAYKIT_MEMBER)

def main():
    if len(sys.argv)==4 and sys.argv[1]=="--extract-kaykit":
        extract_kaykit_member(pathlib.Path(sys.argv[2]),pathlib.Path(sys.argv[3]))
        return
    directory = pathlib.Path(sys.argv[1])
    out = pathlib.Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)
    reports = []
    for key, spec in PACKS.items():
        report = inventory(key, directory / spec["filename"])
        reports.append(report)
        (out / (key + ".json")).write_text(json.dumps(report,indent=2)+"\n")
        print("DIRECTIONAL_SOURCE", key, "animated_glbs=",len(report["files"]),
              "candidate_categories=",report["categories"])
    # Inventory is intentionally not an approval gate. Motion direction,
    # looping, root translation, retarget fit and rendered quality remain open.
    (out / "summary.json").write_text(json.dumps({
        "status":"inventory_only", "categories":{r["pack"]:r["categories"] for r in reports}},indent=2)+"\n")
    print("DIRECTIONAL_SOURCE_INVENTORY: PASS (bytes and metadata only)")

if __name__ == "__main__":
    main()
