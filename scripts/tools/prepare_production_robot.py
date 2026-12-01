"""Pinned, licensed noncombat adaptation of the Godot TPS robot model.
Only model data is fetched. No demo gameplay code, weapon or effect scene is
imported. Embedded weapon meshes and weapon animation clips are stripped.
"""
from pathlib import Path
import hashlib
import json
import re
import struct
import urllib.request

SOURCE = "https://raw.githubusercontent.com/godotengine/tps-demo/a82f15448e9b015440d3bbdf5e10801b260c4e9f/player/model/player.glb"
BLOB = "d4cfd9ac472f1a9798f6daa1ad0e78b6c75a5575"
ROOT = Path("assets/3d/production")
WEAPON = re.compile(r"gun|rifle|weapon|bullet|muzzle|laser|ammo|projectile|cannon", re.I)
CLIPS = {"idle", "running_nogun", "jump_2_upwards", "jump_4_falling", "jump_5_hardlanding"}

def norm(s):
    return "".join(c for c in s.lower() if c.isalnum())

def prepare(raw):
    assert raw[:4]==b"glTF" and struct.unpack_from("<I",raw,4)[0]==2
    assert struct.unpack_from("<I",raw,8)[0]==len(raw)
    size,tag=struct.unpack_from("<I4s",raw,12)
    assert tag==b"JSON"
    doc=json.loads(raw[20:20+size])
    off=20+size
    n,tag=struct.unpack_from("<I4s",raw,off)
    assert tag==b"BIN\0" and off+8+n==len(raw)
    buf=bytearray(raw[off+8:])
    assert len(doc["buffers"])==1 and "uri" not in doc["buffers"][0]
    assert all("uri" not in im for im in doc.get("images",[]))
    nodes=doc["nodes"]
    meshes=doc.get("meshes",[])
    materials=doc.get("materials",[])
    removed=[]
    for node in nodes:
        if "mesh" not in node:
            continue
        mesh=meshes[node["mesh"]]
        label=node.get("name","")+" "+mesh.get("name","")
        if WEAPON.search(label):
            removed.append(label)
            node.pop("mesh",None)
            node.pop("skin",None)
    for mesh in meshes:
        mesh["primitives"]=[p for p in mesh["primitives"]
            if "material" not in p or not WEAPON.search(materials[p["material"]].get("name",""))]
    for node in nodes:
        if "mesh" in node and not meshes[node["mesh"]]["primitives"]:
            removed.append(node.get("name",""))
            node.pop("mesh",None)
            node.pop("skin",None)
    # A model cannot retain an empty primitive list even when detached.
    for mesh in meshes:
        if not mesh["primitives"]:
            fallback=next(m["primitives"] for m in meshes if m["primitives"])
            mesh["primitives"]=fallback[:1]
    print("SOURCE_ROBOT_CLIPS", [a.get("name","") for a in doc["animations"]], flush=True)
    selected=[]
    for a in doc["animations"]:
        name=norm(a.get("name","").removesuffix("-cycle"))
        matches=[clip for clip in CLIPS if name.endswith(norm(clip))]
        if matches:
            a["name"]=max(matches,key=len)
            selected.append(a)
    doc["animations"]=selected
    joint_indices=set(j for skin in doc["skins"] for j in skin["joints"])
    roots={i for i in joint_indices if not any(i in node.get("children",[]) for j,node in enumerate(nodes) if j in joint_indices)}
    # Keep authored stance and vertical movement; the physics actor owns all
    # displacement and facing. Remove root rotation and horizontal travel.
    for a in doc["animations"]:
        kept=[]
        for c in a["channels"]:
            target=c["target"]
            i=target.get("node")
            name=norm(nodes[i].get("name","")) if i is not None else ""
            if WEAPON.search(nodes[i].get("name","")) if i is not None else False:
                continue
            root=i in roots or name in {"root","rootmotion","hips","pelvis","hip"}
            if root and target.get("path")=="rotation" and (i in roots or name.startswith("root")):
                continue
            if root and target.get("path")=="translation":
                sampler=a["samplers"][c["sampler"]]
                acc=doc["accessors"][sampler["output"]]
                assert acc["componentType"]==5126 and acc["type"]=="VEC3" and "sparse" not in acc
                view=doc["bufferViews"][acc["bufferView"]]
                pos=view.get("byteOffset",0)+acc.get("byteOffset",0)
                stride=view.get("byteStride",12)
                cubic=sampler.get("interpolation")=="CUBICSPLINE"
                first=struct.unpack_from("<3f",buf,pos+(stride if cubic else 0))
                for j in range(acc["count"]):
                    x,y,z=struct.unpack_from("<3f",buf,pos+j*stride)
                    x,z=((0.,0.) if cubic and j%3!=1 else (first[0],first[2]))
                    struct.pack_into("<3f",buf,pos+j*stride,x,y,z)
            kept.append(c)
        a["channels"]=kept
    names=[a.get("name","") for a in doc["animations"]]
    active_meshes=[node.get("name","")+" "+meshes[node["mesh"]].get("name","") for node in nodes if "mesh" in node]
    assert active_meshes and not any(WEAPON.search(name) for name in active_meshes)
    assert "idle" in [n.lower() for n in names] and "running_nogun" in [n.lower() for n in names], names
    print("ROBOT_ACTIVE_MESHES",active_meshes,"REMOVED_WEAPON_MESHES",removed,"CLIPS",names)
    print("ROBOT_JOINTS",[nodes[i].get("name","") for i in sorted(joint_indices)])
    encoded=json.dumps(doc,separators=(",",":"),ensure_ascii=False).encode()
    encoded+=b" "*((-len(encoded))%4)
    header=struct.pack("<4sII",b"glTF",2,12+8+len(encoded)+8+len(buf))
    return header+struct.pack("<I4s",len(encoded),b"JSON")+encoded+struct.pack("<I4s",len(buf),b"BIN\0")+buf

def main():
    raw=urllib.request.urlopen(SOURCE,timeout=90).read(32*1024*1024)
    actual=hashlib.sha1(f"blob {len(raw)}\0".encode()+raw).hexdigest()
    assert actual==BLOB, actual
    data=prepare(raw)
    ROOT.mkdir(parents=True,exist_ok=True)
    (ROOT/"robot.glb").write_bytes(data)
    (ROOT/"robot-provenance.json").write_text(json.dumps({
        "source":SOURCE,"source_git_blob":BLOB,"prepared_sha256":hashlib.sha256(data).hexdigest(),
        "license":"CC BY 3.0; Juan Linietsky and Fernando Miguel Calabró",
        "modifications":"Noncombat scene adaptation: weapon mesh nodes/material primitives detached; native idle/no-gun run/air clips only; physics-authoritative in-place root motion."
    },indent=2)+"\n")
    print("PRODUCTION_ROBOT_PREPARED",len(data))

if __name__=="__main__":
    main()
