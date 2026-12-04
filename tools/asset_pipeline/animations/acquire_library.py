"""Acquire only the pinned CC0 Standard archive's in-place Godot GLB."""
import hashlib
import json
import pathlib
import struct
import sys
import zipfile

ARCHIVE_SHA256 = "cc73fc4e495b82958207316596317a3f40b9fa38065bde1027937452da537724"
ARCHIVE_BYTES = 15904933
ARCHIVE_REVISION = "fab331eff1cb9c552c60399ea10186ef675cd460"
SOURCE = "https://quaternius.itch.io/universal-animation-library"
MIRROR = "https://github.com/MightyBubble/Ludots-Assets/tree/" + ARCHIVE_REVISION
FILENAME = "UAL1_Standard.glb"


def glb_document(data):
    if len(data) < 20:
        raise ValueError("truncated GLB")
    magic, version, length, json_length, chunk_type = struct.unpack_from("<4sIIII", data)
    if magic != b"glTF" or version != 2 or length != len(data):
        raise ValueError("invalid GLB 2.0 header")
    if chunk_type != 0x4E4F534A or json_length > len(data) - 20:
        raise ValueError("invalid GLB JSON chunk")
    return json.loads(data[20:20 + json_length].decode("utf-8"))


def active_mesh_names(doc):
    """Only meshes reachable from the selected glTF scene; never resurrect disabled outfits."""
    nodes = doc.get("nodes", [])
    scenes = doc.get("scenes", [])
    index = doc.get("scene", 0)
    if not isinstance(index, int) or not 0 <= index < len(scenes):
        raise ValueError("invalid active scene")
    pending = list(scenes[index].get("nodes", []))
    visited = set()
    names = []
    while pending:
        node_id = pending.pop()
        if not isinstance(node_id, int) or not 0 <= node_id < len(nodes):
            raise ValueError("invalid node index")
        if node_id in visited:
            continue
        visited.add(node_id)
        node = nodes[node_id]
        pending.extend(node.get("children", []))
        if "mesh" in node:
            name = node.get("name")
            if not isinstance(name, str) or not name or name in names:
                raise ValueError("missing/ambiguous active mesh name")
            names.append(name)
    if not names:
        raise ValueError("no active meshes")
    return set(names)


def select_member(archive):
    matches = [
        item for item in archive.infolist()
        if not item.is_dir()
        and pathlib.PurePosixPath(item.filename.replace("\\", "/")).name.casefold() == FILENAME.casefold()
    ]
    if len(matches) != 1:
        raise ValueError("expected exactly one in-place " + FILENAME + "; candidates: " +
                         str([i.filename for i in archive.infolist() if i.filename.lower().endswith(".glb")]))
    if not 0 < matches[0].file_size <= 64 * 1024 * 1024:
        raise ValueError("unexpected GLB size")
    return matches[0]


def inspect_glb(data):
    doc = glb_document(data)
    if not doc.get("skins") or not doc.get("nodes"):
        raise ValueError("no skinned rig")
    joint_ids = {j for skin in doc["skins"] for j in skin["joints"]}
    names = []
    for anim in doc.get("animations", []):
        name = anim.get("name")
        if not isinstance(name, str) or not name.strip() or name in names:
            raise ValueError("missing or duplicate animation name")
        if not any(ch["target"].get("node") in joint_ids and
                   ch["target"].get("path") == "rotation" for ch in anim.get("channels", [])):
            raise ValueError("animation has no skeletal rotation: " + name)
        names.append(name)
    if len(names) < 3:
        raise ValueError("missing animation library")
    return {"animations": names, "joints": sorted(doc["nodes"][j].get("name", str(j)) for j in joint_ids)}


def acquire(archive_path, out):
    payload = archive_path.read_bytes()
    if len(payload) != ARCHIVE_BYTES or hashlib.sha256(payload).hexdigest() != ARCHIVE_SHA256:
        raise ValueError("archive size/checksum mismatch")
    with zipfile.ZipFile(archive_path) as archive:
        member = select_member(archive)
        data = archive.read(member)
        report = inspect_glb(data)
        report.update({"source": SOURCE, "mirror": MIRROR, "license": "CC0-1.0",
                       "archive_sha256": ARCHIVE_SHA256, "archive_member": member.filename,
                       "glb_sha256": hashlib.sha256(data).hexdigest()})
    out.mkdir(parents=True, exist_ok=True)
    (out / "source-in-place.glb").write_bytes(data)
    (out / "source-inventory.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print("UAL_SOURCE: PASS clips=%d joints=%d member=%s" %
          (len(report["animations"]), len(report["joints"]), report["archive_member"]))


if __name__ == "__main__":
    acquire(pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]))
