"""Import and round-trip the CC0 source rig; do not retarget private Mixamo assets."""
import json
import math
import pathlib
import sys
import bpy

out = pathlib.Path(sys.argv[sys.argv.index("--") + 1]).resolve()
if bpy.app.version[:3] != (5, 3, 0):
    raise RuntimeError("Unexpected Blender version: " + bpy.app.version_string)
bpy.ops.wm.read_factory_settings(use_empty=True)
if bpy.ops.import_scene.gltf(filepath=str(out / "source-in-place.glb")) != {"FINISHED"}:
    raise RuntimeError("Source GLB import failed")
rigs = [o for o in bpy.context.scene.objects if o.type == "ARMATURE"]
meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
if not rigs or not meshes:
    raise RuntimeError("Missing mannequin mesh or rig")
actions = list(bpy.data.actions)
if len(actions) < 3:
    raise RuntimeError("Missing Blender actions")
for rig in rigs:
    for bone in rig.data.bones:
        if not all(math.isfinite(v) for row in bone.matrix_local for v in row):
            raise RuntimeError("Invalid rest transform: " + bone.name)
report = {"blender": bpy.app.version_string,
          "rigs": [{"name": o.name, "bones": len(o.data.bones)} for o in rigs],
          "meshes": [{"name": o.name, "vertices": len(o.data.vertices)} for o in meshes],
          "actions": [{"name": a.name, "frame_range": list(a.frame_range)} for a in actions]}
(out / "blender-inventory.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
bpy.ops.file.pack_all()
assert bpy.ops.wm.save_as_mainfile(filepath=str(out / "ual-source.blend")) == {"FINISHED"}
assert bpy.ops.export_scene.gltf(filepath=str(out / "ual-roundtrip.glb"),
    export_format="GLB", export_yup=True, export_animations=True,
    export_animation_mode="ACTIONS", export_force_sampling=True,
    export_cameras=False, export_lights=False) == {"FINISHED"}
print("UAL_BLENDER: PASS actions=%d rigs=%d" % (len(actions), len(rigs)))
