"""Vendor a licensed, pinned Rocketbox derivative as model data only.

No third-party scripts are downloaded or executed. The original blob hash is
verified before processing. Alternate outfits and unused clips are removed from
the active scene, and hip translation is made in-place for physics authority.
"""
from pathlib import Path
import hashlib
import json
import struct
import urllib.request

SOURCE = "https://raw.githubusercontent.com/memoriesrohit/avatar-studio/2fd9ec82fbe1613d40ae38aadcca3f410725f740/models/arjun_smart.glb"
BLOB = "ff072e481798bc84a8e4b5f95cac23c9e86e3f68"
ROOT = Path("assets/3d/production")
DROP = ("outfit_formal", "skin_formal", "top_shirt", "skin_shirt", "top_tee", "skin_tee", "trousers", "shoes")
CLIPS = {"idle", "walk", "argue", "cheer", "think", "shrug"}

def normalized(s):
    return "".join(ch for ch in s.lower() if ch.isalnum())

def prepare(raw):
    assert raw[:4] == b"glTF" and struct.unpack_from("<I",raw,4)[0] == 2
    assert struct.unpack_from("<I",raw,8)[0] == len(raw)
    size, tag = struct.unpack_from("<I4s",raw,12)
    assert tag == b"JSON"
    doc = json.loads(raw[20:20+size])
    off = 20 + size
    binary_size, binary_tag = struct.unpack_from("<I4s",raw,off)
    assert binary_tag == b"BIN\0" and off + 8 + binary_size == len(raw)
    buf = bytearray(raw[off+8:])
    # Embedded data only: never allow an importer to fetch external resources.
    assert len(doc["buffers"]) == 1 and "uri" not in doc["buffers"][0]
    assert all("uri" not in im for im in doc.get("images", []))
    nodes = doc["nodes"]
    disabled = set()
    def descend(i):
        if i not in disabled:
            disabled.add(i)
            for c in nodes[i].get("children", []):
                descend(c)
    for i, node in enumerate(nodes):
        if any(normalized(node.get("name","")).startswith(normalized(label)) for label in DROP):
            descend(i)
    for node in nodes:
        if "children" in node:
            node["children"] = [i for i in node["children"] if i not in disabled]
    for scene in doc["scenes"]:
        scene["nodes"] = [i for i in scene["nodes"] if i not in disabled]
    for skin in doc.get("skins", []):
        assert not disabled.intersection(skin["joints"]), "Cannot remove skeletal joints"
    doc["animations"] = [a for a in doc["animations"] if a.get("name","").split("/")[-1].lower() in CLIPS]
    for a in doc["animations"]:
        a["channels"] = [c for c in a["channels"] if c["target"].get("node") not in disabled]
        for c in a["channels"]:
            target = c["target"]
            if target.get("path") != "translation":
                continue
            node = nodes[target["node"]]
            if not normalized(node.get("name","")).endswith("hips"):
                continue
            sampler = a["samplers"][c["sampler"]]
            acc = doc["accessors"][sampler["output"]]
            assert acc["componentType"] == 5126 and acc["type"] == "VEC3" and "sparse" not in acc
            view = doc["bufferViews"][acc["bufferView"]]
            pos = view.get("byteOffset",0) + acc.get("byteOffset",0)
            stride = view.get("byteStride",12)
            cubic = sampler.get("interpolation") == "CUBICSPLINE"
            first = struct.unpack_from("<3f",buf,pos + (stride if cubic else 0))
            for j in range(acc["count"]):
                x,y,z = struct.unpack_from("<3f",buf,pos+j*stride)
                x,z = ((0.0,0.0) if cubic and j%3 != 1 else (first[0],first[2]))
                struct.pack_into("<3f",buf,pos+j*stride,x,y,z)
    names = [a.get("name","") for a in doc["animations"]]
    assert any(n.lower()=="idle" for n in names) and any(n.lower()=="walk" for n in names), names
    assert doc.get("skins"), "Source model lacks skin"
    # Preserve the original material/skin/accessor indices. Unreachable data
    # remains embedded; this avoids corrupting shared buffer references.
    encoded = json.dumps(doc,separators=(",",":"),ensure_ascii=False).encode()
    encoded += b" " * ((-len(encoded))%4)
    header = struct.pack("<4sII",b"glTF",2,12+8+len(encoded)+8+len(buf))
    print("SOURCE_SKIN_JOINTS",len(doc["skins"][0]["joints"]),"CLIPS",names,"REMOVED_NODES",len(disabled))
    return header + struct.pack("<I4s",len(encoded),b"JSON") + encoded + struct.pack("<I4s",len(buf),b"BIN\0") + buf

def main():
    raw = urllib.request.urlopen(SOURCE, timeout=90).read(32*1024*1024)
    actual = hashlib.sha1(f"blob {len(raw)}\0".encode()+raw).hexdigest()
    assert actual == BLOB, f"Source blob mismatch {actual}"
    result = prepare(raw)
    ROOT.mkdir(parents=True,exist_ok=True)
    (ROOT/"human.glb").write_bytes(result)
    (ROOT/"human-provenance.json").write_text(json.dumps({
        "source":SOURCE,"source_git_blob":BLOB,
        "prepared_sha256":hashlib.sha256(result).hexdigest(),
        "license":"MIT (Microsoft Rocketbox; avatar-studio adaptation)",
        "modifications":"Original outfit retained; alternate outfit nodes removed from active scene; selected animations and in-place hip motion."
    },indent=2)+"\n")
    print("PRODUCTION_HUMAN_PREPARED",len(result))

if __name__ == "__main__":
    main()
