"""Render actual candidate poses for review. Not a game environment or quality claim."""
import base64
import math
import pathlib
import sys
import bpy
import numpy as np
from mathutils import Vector

sys.path.insert(0,str(pathlib.Path(__file__).resolve().parent))
from retarget_math import resolve_bones, body_frame, select_clip_name

args=sys.argv[sys.argv.index("--")+1:]
out=pathlib.Path(args[0]).resolve()
profile=args[1] if len(args)>1 else "ual"
if profile not in ("ual","kaykit","combined","diagonal"): raise RuntimeError("Unknown render profile")
if profile in ("combined","diagonal"):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps=30
    if bpy.ops.import_scene.gltf(filepath=str(out/("diagonal-walk-candidate.glb" if profile=="diagonal" else "combined-candidate.glb")))!={"FINISHED"}:
        raise RuntimeError("Combined GLB import failed")
else:
    bpy.ops.wm.open_mainfile(filepath=str(out/"retarget-candidate.blend"),load_ui=False)
scene=bpy.context.scene
rigs=[obj for obj in scene.objects if obj.type=="ARMATURE"]
if len(rigs)!=1: raise RuntimeError("Expected one candidate rig")
rig=rigs[0]
mapping=resolve_bones([b.name for b in rig.data.bones],"target")
def rest_point(key):
    return rig.matrix_world @ rig.data.bones[mapping[key]].head_local
hips,head,left,right=[rest_point(k) for k in ("hips","head","leftthigh","rightthigh")]
frame=body_frame(tuple(hips),tuple(head),tuple(left),tuple(right))
side,up,forward=[Vector(frame[:,i].tolist()) for i in range(3)]
feet=(rest_point("leftfoot")+rest_point("rightfoot"))*.5
# Frame based on the actual model, not an assumed scale.
extent=(head-feet).length
if extent<.001: raise RuntimeError("Invalid character size")
center=feet+up*extent*.55
floor=feet-up*extent*.08
bpy.ops.mesh.primitive_plane_add(size=extent*12,location=floor)
plane=bpy.context.object
plane.rotation_mode="QUATERNION"
plane.rotation_quaternion=Vector((0,0,1)).rotation_difference(up)
mat=bpy.data.materials.new("Review floor")
mat.diffuse_color=(.25,.25,.25,1)
plane.data.materials.append(mat)
def aim(obj, point):
    obj.rotation_euler=(point-obj.location).to_track_quat("-Z","Y").to_euler()
bpy.ops.object.camera_add(location=center+forward*extent*2.9+side*extent*.75+up*extent*.2)
camera=bpy.context.object
aim(camera,center)
camera.data.type="ORTHO"
camera.data.ortho_scale=extent*1.7
camera.data.clip_start=max(.00001,extent*.001)
camera.data.clip_end=extent*100
scene.camera=camera
for vector,energy,size in ((forward*2+side+up*3,500,2),(-forward*1.5-side*2+up*2,300,3)):
    bpy.ops.object.light_add(type="AREA",location=center+vector*extent)
    light=bpy.context.object
    aim(light,center)
    light.data.energy=energy*extent*extent
    light.data.shape="DISK"
    light.data.size=size*extent
if scene.world is None: scene.world=bpy.data.worlds.new("Review world")
scene.world.use_nodes=True
scene.world.node_tree.nodes.get("Background").inputs["Strength"].default_value=.45
scene.render.engine="CYCLES"
scene.cycles.device="CPU"
scene.cycles.samples=12
scene.render.resolution_x=448
scene.render.resolution_y=448
scene.render.resolution_percentage=100
scene.render.image_settings.file_format="JPEG"
scene.render.image_settings.quality=80
scene.render.film_transparent=False
tracks={t.name:t for t in rig.animation_data.nla_tracks}
rig.animation_data.action=None
actions=list(bpy.data.actions)
if profile in ("combined","diagonal"):
    rig.animation_data_clear()
    rig.animation_data_create()
poses=(("Idle_Loop",.25),("Walk_Loop",.25),("Walk_Loop",.75),
       ("Jog_Fwd_Loop",.25),("Crouch_Idle_Loop",.5),
       ("Crouch_Fwd_Loop",.25),("Jump_Start",.75),("Jump_Loop",.5),("Jump_Land",.3))
if profile in ("kaykit","combined"):
    poses=tuple((name,fraction) for name in ("Walking_Backwards","Running_Strafe_Left","Running_Strafe_Right") for fraction in (.25,.75))
if profile=="diagonal":
    poses=tuple((name,fraction) for name in ("Walk_Forward_Left","Walk_Forward_Right","Walk_Backward_Left","Walk_Backward_Right") for fraction in (.25,.75))
for clip,fraction in poses:
    name="CG_"+clip
    if profile in ("combined","diagonal"):
        exact=select_clip_name([a.name for a in actions],name)
        action=next(a for a in actions if a.name==exact)
        rig.animation_data.action=action
        if len(action.slots)!=1:
            raise RuntimeError("Expected one action slot: "+exact)
        rig.animation_data.action_slot=action.slots[0]
        start,end=map(float,action.frame_range)
        time=start+(end-start)*fraction
    else:
        if name not in tracks: raise RuntimeError("Missing review clip "+name)
        for t in tracks.values(): t.mute=t.name!=name
        strip=tracks[name].strips[0]
        time=strip.frame_start+(strip.frame_end-strip.frame_start)*fraction
    scene.frame_set(math.floor(time),subframe=time-math.floor(time))
    bpy.context.view_layer.update()
    path=out/f"review-{clip}-{int(fraction*100):02d}.jpg"
    scene.render.filepath=str(path)
    if bpy.ops.render.render(write_still=True)!={"FINISHED"} or not path.is_file():
        raise RuntimeError("Render failed "+str(path))
    # Emit one compact image for actual in-session visual review. Preserve all originals.
    if clip=="Walk_Loop" and fraction==.25:
        print("RETARGET_REVIEW_JPEG:"+base64.b64encode(path.read_bytes()).decode("ascii"),flush=True)
    print("RETARGET_REVIEW_FRAME",path.name,flush=True)
print(f"RETARGET_VISUAL_CAPTURE: PASS {len(poses)} poses (not a visual acceptance verdict)",flush=True)
