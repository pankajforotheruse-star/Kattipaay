"""Original calibration fixture only. Never use as production village art."""
import pathlib
import sys
import bpy
from mathutils import Vector

output = pathlib.Path(sys.argv[sys.argv.index("--") + 1]).resolve()
output.mkdir(parents=True, exist_ok=True)
if bpy.app.version[:3] != (5, 3, 0):
    raise RuntimeError(f"Expected Blender 5.3.0, got {bpy.app.version_string}")
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = "METRIC"
scene.unit_settings.scale_length = 1.0
bpy.ops.mesh.primitive_cube_add(size=1.0)
cube = bpy.context.object
cube.name = "PipelineCalibrationCube"
material = bpy.data.materials.new("CalibrationTerracotta")
material.use_nodes = True
principled = material.node_tree.nodes.get("Principled BSDF")
principled.inputs["Base Color"].default_value = (0.50, 0.19, 0.09, 1)
principled.inputs["Roughness"].default_value = 0.65
cube.data.materials.append(material)
# Save and export before adding any preview-only lights or camera.
assert bpy.ops.wm.save_as_mainfile(filepath=str(output / "pipeline-probe.blend")) == {"FINISHED"}
assert bpy.ops.export_scene.gltf(
    filepath=str(output / "pipeline-probe.glb"),
    export_format="GLB",
    export_yup=True,
    export_animations=False,
    export_cameras=False,
    export_lights=False,
) == {"FINISHED"}
bpy.ops.object.camera_add(location=(2.7, -3.1, 2.2))
camera = bpy.context.object
camera.rotation_euler = (-camera.location).to_track_quat("-Z", "Y").to_euler()
scene.camera = camera
bpy.ops.object.light_add(type="AREA", location=(2, -2, 4))
light = bpy.context.object
light.rotation_euler = (-light.location).to_track_quat("-Z", "Y").to_euler()
light.data.energy = 500
light.data.shape = "DISK"
light.data.size = 3
if scene.world is None:
    scene.world = bpy.data.worlds.new("CalibrationWorld")
scene.world.use_nodes = True
scene.world.node_tree.nodes.get("Background").inputs["Strength"].default_value = 0.35
scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.samples = 8
scene.render.resolution_x = 512
scene.render.resolution_y = 512
scene.render.resolution_percentage = 100
scene.render.image_settings.file_format = "PNG"
scene.render.filepath = str(output / "preview.png")
assert bpy.ops.render.render(write_still=True) == {"FINISHED"}
for name in ("pipeline-probe.blend", "pipeline-probe.glb", "preview.png"):
    if (output / name).stat().st_size <= 0:
        raise RuntimeError(f"Empty output: {name}")
print("BLENDER_ASSET_PROBE: PASS")
