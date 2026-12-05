"""Offline retarget candidate. Only output artifacts; never replace the game asset."""
import hashlib
import json
import math
import pathlib
import sys
import bpy
import numpy as np
from mathutils import Matrix

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from retarget_math import CORE, NEXT, body_frame, proper, transfer_orientation, local_rotation, hip_displacement, resolve_bones, unit, select_clip_name
from acquire_library import glb_document, active_mesh_names
from kaykit_profile import resolve_kaykit, CLIPS as KAYKIT_CLIPS

CLIPS = ("Idle_Loop", "Walk_Loop", "Jog_Fwd_Loop", "Crouch_Idle_Loop",
         "Crouch_Fwd_Loop", "Jump_Start", "Jump_Loop", "Jump_Land")

def require(condition, message):
    if not condition:
        raise RuntimeError(message)

def array(v):
    return np.asarray(tuple(tuple(row) for row in v),dtype=float)

def rest(bone):
    return proper(array(bone.matrix_local.to_3x3()))

def point(bone):
    return np.asarray(tuple(bone.head_local),dtype=float)

def rig_import(path):
    before=set(bpy.data.objects)
    before_actions=set(bpy.data.actions)
    require(bpy.ops.import_scene.gltf(filepath=str(path)) == {"FINISHED"}, "GLB import failed")
    objects=set(bpy.data.objects)-before
    rigs=[o for o in objects if o.type=="ARMATURE"]
    require(len(rigs)==1, f"Expected one rig: {path}, got {len(rigs)}")
    return rigs[0], objects, list(set(bpy.data.actions)-before_actions)

def choose_action(actions, clip):
    name=select_clip_name([action.name for action in actions],clip)
    return next(action for action in actions if action.name==name)

def attach(rig, action):
    rig.animation_data_create()
    rig.animation_data.action=action
    if len(action.slots):
        require(len(action.slots)==1, "Source action has multiple slots; explicit mapping required")
        rig.animation_data.action_slot=action.slots[0]

def ordered_bones(rig):
    def depth(b):
        n=0
        while b.parent is not None:
            b=b.parent; n+=1
        return n
    return sorted(rig.data.bones,key=depth)

def main():
    args=sys.argv[sys.argv.index("--")+1:]
    require(len(args) in (3,4),"Expected source, target, out and optional source profile")
    source_path,target_path,out=map(lambda p:pathlib.Path(p).resolve(),args[:3])
    source_profile=args[3] if len(args)==4 else "ual"
    require(source_profile in ("ual","kaykit"),"Unknown source profile")
    clips=KAYKIT_CLIPS if source_profile=="kaykit" else CLIPS
    if source_profile=="kaykit":
        require(hashlib.sha256(source_path.read_bytes()).hexdigest()=="8b2317cf81e3f24149e4b791c27e1932bebd46cd378ed962e7d27d642fad8c56","Unexpected KayKit source member")
    out.mkdir(parents=True,exist_ok=True)
    require(bpy.app.version[:3]==(5,3,0),"Blender 5.3.0 required")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene=bpy.context.scene
    scene.render.fps=30
    source,source_objects,source_actions=rig_import(source_path)
    target,target_objects,_=rig_import(target_path)
    # The prepared source intentionally leaves unused glTF nodes disconnected.
    # Blender imports them into inactive collections; the exporter can otherwise
    # resurrect all alternate clothing layers. Match the actual active scene.
    expected_meshes=active_mesh_names(glb_document(target_path.read_bytes()))
    imported_meshes={obj.name:obj for obj in target_objects if obj.type=="MESH"}
    require(expected_meshes.issubset(imported_meshes),
            f"Missing active target meshes: {expected_meshes-set(imported_meshes)}")
    dropped=sorted(set(imported_meshes)-expected_meshes)
    for name in dropped:
        obj=imported_meshes[name]
        require(not obj.children, "Inactive mesh unexpectedly parents other objects: "+name)
        target_objects.remove(obj)
        bpy.data.objects.remove(obj,do_unlink=True)
    require({o.name for o in target_objects if o.type=="MESH"}==expected_meshes,
            "Target mesh pruning mismatch")
    print("RETARGET_MESH_SCOPE active=",sorted(expected_meshes),"removed=",dropped,flush=True)
    source_names=[b.name for b in source.data.bones]
    sm=resolve_kaykit(source_names) if source_profile=="kaykit" else resolve_bones(source_names,"source")
    tm=resolve_bones([b.name for b in target.data.bones],"target")
    mapped=[k for k in sm if k in tm]
    sp={k:point(source.data.bones[sm[k]]) for k in mapped}
    tp={k:point(target.data.bones[tm[k]]) for k in mapped}
    sr={k:rest(source.data.bones[sm[k]]) for k in mapped}
    tr={k:rest(target.data.bones[tm[k]]) for k in mapped}
    sf=body_frame(sp["hips"],sp["head"],sp["leftthigh"],sp["rightthigh"])
    tf=body_frame(tp["hips"],tp["head"],tp["leftthigh"],tp["rightthigh"])
    align=tf@sf.T
    sh=float((sp["hips"]-(sp["leftfoot"]+sp["rightfoot"])*.5)@sf[:,1])
    th=float((tp["hips"]-(tp["leftfoot"]+tp["rightfoot"])*.5)@tf[:,1])
    require(sh>1e-5 and th>1e-5,"Invalid hip height")
    ratio=th/sh
    require(math.isfinite(ratio) and ratio>0,"Invalid scale ratio")
    print("RETARGET_MAP",json.dumps({"source":sm,"target":tm,"mapped":len(mapped),"hip_ratio":ratio},sort_keys=True),flush=True)
    # Detach animation/NLA from both rigs, but keep the imported actions available.
    source.animation_data_clear()
    target.animation_data_clear()
    # Other target object animations must not change the body while baking.
    for obj in target_objects:
        if obj != target:
            obj.animation_data_clear()
    reverse={tm[k]:k for k in mapped}
    ordered=ordered_bones(target)
    target_rest={b.name:rest(b) for b in ordered}
    target_actions=[]
    clip_reports={}
    for clip in clips:
        action=choose_action(source_actions,clip)
        attach(source,action)
        start,end=map(float,action.frame_range)
        require(end>start, "Empty source action "+clip)
        count=max(2,int(round(end-start))+1)
        require(count<=600,"Unexpected long locomotion action")
        target.animation_data_create()
        target.animation_data.action=None
        previous={}
        max_error=0.0
        max_horizontal=0.0
        for frame in range(count):
            at=start+(end-start)*frame/(count-1)
            scene.frame_set(math.floor(at),subframe=at-math.floor(at))
            bpy.context.view_layer.update()
            source_pose={k:source.pose.bones[sm[k]].matrix.copy() for k in mapped}
            desired={}
            for k in mapped:
                child=NEXT.get(k)
                sd=sp[child]-sp[k] if child in mapped else None
                td=tp[child]-tp[k] if child in mapped else None
                if sd is not None and (np.linalg.norm(sd)<1e-7 or np.linalg.norm(td)<1e-7):
                    sd=td=None
                desired[k]=transfer_orientation(sr[k],array(source_pose[k].to_3x3()),tr[k],align,sd,td)
            pose_rot={}
            for b in ordered:
                pb=target.pose.bones[b.name]
                pb.rotation_mode="QUATERNION"
                pb.location=(0,0,0)
                pb.scale=(1,1,1)
                parent_rest=target_rest[b.parent.name] if b.parent else np.eye(3)
                parent_pose=pose_rot[b.parent.name] if b.parent else np.eye(3)
                base=parent_pose@parent_rest.T@target_rest[b.name]
                key=reverse.get(b.name)
                r=local_rotation(parent_rest,parent_pose,target_rest[b.name],desired[key]) if key else np.eye(3)
                q=Matrix(r.tolist()).to_quaternion().normalized()
                if b.name in previous and previous[b.name].dot(q)<0: q.negate()
                previous[b.name]=q.copy()
                pb.rotation_quaternion=q
                pose_rot[b.name]=proper(base@r)
                if key=="hips":
                    delta=np.asarray(tuple(source_pose[key].translation))-sp[key]
                    shift=hip_displacement(delta,sf[:,1],tf[:,1],ratio)
                    pb.location=tuple(base.T@shift)
                    max_horizontal=max(max_horizontal,float(np.linalg.norm(shift-tf[:,1]*(shift@tf[:,1]))))
                if key:
                    pb.keyframe_insert(data_path="rotation_quaternion",frame=at,group=b.name)
                    if key=="hips": pb.keyframe_insert(data_path="location",frame=at,group=b.name)
            bpy.context.view_layer.update()
            # Verify evaluated target, not merely our intermediate matrix.
            for k in mapped:
                measured=proper(array(target.pose.bones[tm[k]].matrix.to_3x3()))
                angle=float(np.arccos(np.clip((np.trace(desired[k].T@measured)-1)/2,-1,1)))
                max_error=max(max_error,angle)
            require(max_error<0.035,f"Target evaluation diverged: {clip} radians={max_error}")
        baked=target.animation_data.action
        require(baked is not None,"No baked action")
        baked.name="CG_"+clip
        baked.use_fake_user=True
        target_actions.append(baked)
        clip_reports[clip]={"baked_frames":count,"source_duration":(end-start)/30.0,"max_orientation_error_rad":max_error,"horizontal_hip_shift":max_horizontal}
        print("RETARGET_CLIP",clip,json.dumps(clip_reports[clip]),flush=True)
        target.animation_data.action=None
    # Delete source objects and all unneeded actions before export.
    for obj in source_objects:
        bpy.data.objects.remove(obj,do_unlink=True)
    for action in list(bpy.data.actions):
        if action not in target_actions:
            bpy.data.actions.remove(action,do_unlink=True)
    for action in target_actions:
        track=target.animation_data.nla_tracks.new()
        track.name=action.name
        track.strips.new(action.name,1,action)
    scene.frame_start=1
    scene.frame_end=max(int(a.frame_range[1]) for a in target_actions)
    scene.frame_set(1)
    bpy.ops.file.pack_all()
    require(bpy.ops.wm.save_as_mainfile(filepath=str(out/"retarget-candidate.blend"))=={"FINISHED"},"Save failed")
    require(bpy.ops.export_scene.gltf(filepath=str(out/"retarget-candidate.glb"),export_format="GLB",
        export_animations=True,export_animation_mode="NLA_TRACKS",export_force_sampling=True,
        export_yup=True,export_cameras=False,export_lights=False)=={"FINISHED"},"Export failed")
    exported_meshes=active_mesh_names(glb_document((out/"retarget-candidate.glb").read_bytes()))
    require(exported_meshes==expected_meshes,
            f"Export changed active wardrobe: expected={expected_meshes} exported={exported_meshes}")
    report={"source_profile":source_profile,"source_mapping":sm,"target_mapping":tm,"active_meshes":sorted(expected_meshes),"removed_inactive_meshes":dropped,
        "source_sha256":hashlib.sha256(source_path.read_bytes()).hexdigest(),
        "target_sha256":hashlib.sha256(target_path.read_bytes()).hexdigest(),
        "source_bones":len(sm),"target_bones":len(target.data.bones),"mapped_bones":len(mapped),
        "unmapped_target":[b.name for b in ordered if b.name not in reverse],
        "clips":clip_reports,"hip_ratio":ratio}
    (out/"retarget-report.json").write_text(json.dumps(report,indent=2)+"\n",encoding="utf-8")
    print("RETARGET_BAKE: PASS",len(target_actions),"clips",len(mapped),"mapped joints",flush=True)

if __name__=="__main__":
    main()
