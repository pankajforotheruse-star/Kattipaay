"""Experimental full-speed gaits for the exact qualified skin.

Procedural authorship, not motion capture. Preserve every existing clip and
binary accessor. Separate run/sprint library, not a production replacement.
"""
import copy
import hashlib
import json
import pathlib
import sys
import numpy as np
from author_lateral_gait import append, save, solve, align, proper, quat, unit
from gait_contact_profile import Asset, require

SOURCE="912b6e054433fc961f0ca2ff24589914234de55e59db8fccf986834ddcf8ead1"
PROFILES={"Run":(5.,.56,.30,.22,.15),"Sprint":(8.,.48,.24,.265,.19)}
HEADINGS={"Forward":0.,"Forward_Right":45.,"Right":90.,"Backward_Right":135.,
          "Backward":180.,"Backward_Left":-135.,"Left":-90.,"Forward_Left":-45.}
SAMPLES=96

def swing_cycle(p,speed,duration,duty,lift):
    p=np.asarray(p)%1.
    span=speed*duration*duty
    u=np.clip((p-duty)/(1.-duty),0.,1.)
    # Smooth return, with bounded overshoot via short endpoint tangents.
    # Stance derivative is exactly -speed, continuous at the loop seam.
    m=-speed*duration*(1.-duty)
    t=.10
    # Quintic smootherstep base plus short localized Hermite end tangents.
    q=10*u**3-15*u**4+6*u**5
    # Endpoint derivative m; decay within 10% of swing to avoid overreach.
    a=np.clip(u/t,0.,1.); b=np.clip((1.-u)/t,0.,1.)
    end=m*t*(a*(1.-a)**2-b*(1.-b)**2)
    offset=np.where(p<duty,span*.5-speed*duration*p,-span*.5+span*q+end)
    # Actual weighted shoe contact extends past mathematical duty.
    # A shorter smooth lift ramp gives the normal run a true flight
    # interval without weakening the measured coverage gate.
    ramp=np.clip(np.minimum(u,1.-u)/.17,0.,1.)
    run_lift=ramp*ramp*(3.-2.*ramp)
    height=np.where(p<duty,0.,lift*(run_lift if duty>=.30 else np.sin(np.pi*u)**2))
    return offset,height

def turn_basis(right,up,forward,degrees):
    a=np.deg2rad(degrees); c,s=np.cos(a),np.sin(a)
    return np.outer(right*c-forward*s,right)+np.outer(up,up)+np.outer(forward*c+right*s,forward)

def append_clip(asset,doc,data,name,angle,profile,scale):
    speed,duration,duty,drop,lift=profile
    v=speed/scale
    rest=asset.pose(None,np.array([0.]))[0]
    names={n.get('name','').split(':')[-1]:i for i,n in enumerate(asset.nodes) if n.get('name','').startswith('mixamorig:')}
    hip,spine,spine1,spine2=[names[k] for k in ('Hips','Spine','Spine1','Spine2')]
    require(asset.parents[spine]==hip and asset.parents[spine1]==spine and asset.parents[spine2]==spine1,'Unexpected torso chain')
    up=np.array([0.,1.,0.]); left=unit(rest[names['LeftUpLeg'],:3,3]-rest[names['RightUpLeg'],:3,3])
    forward=unit(np.cross(left,up)); right=-left
    radians=np.deg2rad(angle); travel=right*np.sin(radians)+forward*np.cos(radians)
    # Backpedal for rear headings; turn pelvis toward lateral travel
    # rather than making two long lateral strides cross through each other.
    yaw=angle if abs(angle)<=90 else angle-np.sign(angle)*180.
    yaw=np.clip(yaw,-75.,75.)
    turn=turn_basis(right,up,forward,yaw)
    half=turn_basis(right,up,forward,yaw*.5)
    rotations=[proper(m[:3,:3]) for m in rest]
    p=np.linspace(0.,1.,SAMPLES+1)
    # Hip bob peaks in the aerial interval; the contact foot remains
    # exactly stationary vertically in the planted part of each cycle.
    shift=(-drop+.018*np.cos(4*np.pi*(p-duty*.5)))[:,None]*up
    parent=asset.parents[hip]
    require(parent is not None,'Missing pelvis parent')
    translation=np.array(asset.nodes[hip]['translation'])+shift@np.linalg.inv(rest[parent,:3,:3]).T
    def fixed(index,m):
        return np.tile(quat(m),(len(p),1))
    changes={(hip,'translation'):translation,
             (hip,'rotation'):fixed(hip,rotations[parent].T@turn@rotations[hip]),
             (spine,'rotation'):fixed(spine,rotations[hip].T@rotations[spine]),
             (spine1,'rotation'):fixed(spine1,(turn@rotations[spine]).T@half@rotations[spine1]),
             (spine2,'rotation'):fixed(spine2,(half@rotations[spine1]).T@rotations[spine2])}
    targets=[]; max_reach=0.
    pivot=rest[hip,:3,3]
    for side,phase,sign in [('Left',0.,-1.),('Right',.5,1.)]:
        h,k,f,t=[names[side+s] for s in ('UpLeg','Leg','Foot','ToeBase')]
        require([asset.parents[i] for i in [h,k,f,t]]==[spine,h,k,f],'Unexpected leg chain')
        hp,kp,fp=rest[[h,k,f],:3,3]
        upper=np.linalg.norm(kp-hp); lower=np.linalg.norm(fp-kp)
        base=fp+(sign*.42/2-fp@right)*right
        base=pivot+turn@(base-pivot)
        offset,height=swing_cycle(p+phase,v,duration,duty,lift)
        goals=base+offset[:,None]*travel+height[:,None]*up
        targets.append(goals)
        out={i:[] for i in [h,k,f,t]}
        for i,goal in enumerate(goals):
            start=pivot+turn@(hp-pivot)+shift[i]
            knee=solve(start,goal,upper,lower,turn@forward)
            max_reach=max(max_reach,np.linalg.norm(goal-start)/(upper+lower))
            thigh=align(turn@(kp-hp),knee-start)@turn@rotations[h]
            calf=align(turn@(fp-kp),goal-knee)@turn@rotations[k]
            foot=turn@rotations[f]
            matrices=[(turn@rotations[spine]).T@thigh,thigh.T@calf,calf.T@foot,rotations[f].T@rotations[t]]
            for j,m in zip([h,k,f,t],matrices):
                q=quat(m)
                if out[j] and np.dot(out[j][-1],q)<0:q=-q
                out[j].append(q)
        for j in out:changes[(j,'rotation')]=np.array(out[j])
        for j in [h,k,f,t]:
            for kind,default in [('translation',[0,0,0]),('scale',[1,1,1])]:
                changes[(j,kind)]=np.tile(asset.nodes[j].get(kind,default),(len(p),1))
    gap=float(np.min((targets[1]-targets[0])@(turn@right)))
    require(gap>.10,'Crossing feet: '+name)
    # Retain the proven looping upper-body walk source until a distinct
    # running arm motion is qualified. Do not copy the discontinuous jog.
    walk=next(a for a in asset.doc['animations'] if a['name']=='CG_Walk_Loop')
    old_duration=max(asset.access(s['input'])[-1,0] for s in walk['samplers'])
    animation={'name':name,'channels':[],'samplers':[]}
    new_time=append(doc,data,p*duration,'SCALAR');used=set();retimed={}
    for ch in walk['channels']:
        key=(ch['target']['node'],ch['target']['path']);old=walk['samplers'][ch['sampler']]
        if key in changes:
            output=append(doc,data,changes[key],'VEC4' if key[1]=='rotation' else 'VEC3');inp=new_time;used.add(key)
        else:
            require(old.get('interpolation','LINEAR') in ('LINEAR','STEP'),'Unsupported source sampler')
            if old['input'] not in retimed:
                retimed[old['input']]=append(doc,data,asset.access(old['input'])[:,0]/old_duration*duration,'SCALAR')
            inp=retimed[old['input']];output=old['output']
        animation['channels'].append({'target':copy.deepcopy(ch['target']),'sampler':len(animation['samplers'])})
        animation['samplers'].append({'input':inp,'output':output,'interpolation':'LINEAR' if key in changes else old.get('interpolation','LINEAR')})
    require(used==set(changes),'Missing authored track: '+str(set(changes)-used))
    doc['animations'].append(animation)
    return {'speed_mps':speed,'duration_s':duration,'stance_fraction':duty,'pelvis_yaw_deg':float(yaw),'minimum_ankle_gap_m_asset':gap,'max_reach_fraction':float(max_reach)}

def main():
    source,out=map(pathlib.Path,sys.argv[1:]);out.mkdir(parents=True,exist_ok=True)
    asset=Asset(source)
    require(hashlib.sha256(asset.raw).hexdigest()==SOURCE,'Wrong qualified input')
    scale=asset.profile(('CG_Walk_Loop',))['height_scale']
    doc=copy.deepcopy(asset.doc);data=bytearray(asset.bin[:doc['buffers'][0]['byteLength']])
    geometry={}
    for tier,profile in PROFILES.items():
        for heading,angle in HEADINGS.items():
            name='CG_'+tier+'_'+heading
            geometry[name]=append_clip(asset,doc,data,name,angle,profile,scale)
    doc['buffers'][0]['byteLength']=len(data)
    path=out/'full-speed-candidate.glb'
    require(path.resolve()!=source.resolve(),'Do not overwrite source')
    save(path,doc,bytes(data))
    result=Asset(path)
    require(result.doc['animations'][:15]==asset.doc['animations'] and len(result.doc['animations'])==31,'Original animation declarations changed')
    require(result.bin[:asset.doc['buffers'][0]['byteLength']]==asset.bin[:asset.doc['buffers'][0]['byteLength']],'Original binary data changed')
    require(all(result.doc[k]==asset.doc[k] for k in ('nodes','skins','meshes','scenes')),'Mesh or rig changed')
    profile=result.profile(tuple(geometry));rest=result.pose(None,np.array([0.]))[0]
    names={n.get('name','').split(':')[-1]:i for i,n in enumerate(result.nodes) if n.get('name','').startswith('mixamorig:')}
    failures=[]
    def check(ok,msg):
        if not ok: failures.append(msg)
    for name,g in geometry.items():
        clip=next(a for a in result.doc['animations'] if a['name']==name)
        pose=result.pose(clip,np.linspace(0,g['duration_s'],241))
        seam=float(np.max(np.abs(pose[0]-pose[-1])))
        check(seam<.002,name+' loop seam')
        g['loop_seam']=seam
        for side in ('Left','Right'):
            h,k,f=[names[side+s] for s in ('UpLeg','Leg','Foot')]
            for i,j in [(h,k),(k,f)]:
                length=np.linalg.norm(rest[i,:3,3]-rest[j,:3,3])
                check(np.max(np.abs(np.linalg.norm(pose[:,i,:3,3]-pose[:,j,:3,3],axis=1)-length))<.0002,name+' fixed leg length')
        stats=profile['clips'][name]
        angle=HEADINGS[name.split('_',2)[2]]
        expected=-g['speed_mps']*np.array([np.sin(np.deg2rad(angle)),np.cos(np.deg2rad(angle))])
        for foot in stats['feet']:
            velocity=foot['median_velocity_right_up_forward_mps']
            check(velocity is not None and np.linalg.norm(np.array(velocity)[[0,2]]-expected)<.20,name+' stance direction/speed')
            check(.16<=foot['contact_fraction']<=.48,name+' contact coverage')
            check(foot['max_clearance_m']<=.24,name+' excessive lift')
        check(min(stats['raw_min_sole_m'])>=-.012,name+' raw floor penetration')
        check(.05<=stats['both_above_contact_fraction']<=.55,name+' running flight phase')
    profile.update(source_sha256=SOURCE,geometry=geometry,status='rejected' if failures else 'pass',failures=failures)
    (out/'full-speed-profile.json').write_text(json.dumps(profile,indent=2,allow_nan=False)+'\n')
    print('FULL_SPEED_AUTHORING_REPORT',json.dumps({'status':profile['status'],'asset_sha256':profile['asset_sha256'],'geometry':geometry,'failures':failures}))
    if failures: raise SystemExit('Full-speed offline qualification rejected')
    print('FULL_SPEED_AUTHORING: PASS (offline geometry only)')

if __name__=='__main__':main()
