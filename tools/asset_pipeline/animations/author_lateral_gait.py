"""Experimental in-place side shuffle, authored on the exact human rig.
Preserve the other nine clips and mesh/skin bytes; never overwrite inputs.
This is procedural authorship, not a claim of captured human motion.
"""
import copy
import json
import pathlib
import struct
import sys
import numpy as np
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parent))
from gait_contact_profile import Asset, require

DURATION=.80
SPEED=1.0  # asset units/second; audit scales to 1.74m avatar
STANCE=.58
WIDTH=.53
LIFT=.08
PELVIS_DROP=.145
STEPS=80


def trajectory(phase,direction):
    p=np.asarray(phase)%1.
    stride=SPEED*DURATION
    a=stride*STANCE/2; b=-a
    u=np.clip((p-STANCE)/(1-STANCE),0.,1.)
    # Match the stance derivative at both ends of the swing.
    m=-stride*(1-STANCE)
    swing=(2*u**3-3*u*u+1)*b+(u**3-2*u*u+u)*m+(-2*u**3+3*u*u)*a+(u**3-u*u)*m
    return direction*np.where(p<STANCE,a-stride*p,swing),LIFT*np.sin(np.pi*u)**2


def planar_trajectory(phase,direction):
    vector=np.asarray(direction,dtype=float)
    require(vector.shape==(2,) and np.isfinite(vector).all() and abs(np.linalg.norm(vector)-1.)<1e-8,'Expected unit planar direction')
    offset,lift=trajectory(phase,1)
    return offset[:,None]*vector,lift


def unit(v):
    n=np.linalg.norm(v); require(n>1e-8,'Degenerate vector');return v/n


def solve(hip,ankle,upper,lower,pole):
    d=ankle-hip;r=np.linalg.norm(d)
    require(abs(upper-lower)+1e-5<r<upper+lower-1e-5,'Unreachable authored ankle')
    axis=d/r; bend=unit(pole-axis*np.dot(pole,axis))
    a=(upper*upper-lower*lower+r*r)/(2*r)
    return hip+axis*a+bend*np.sqrt(max(0.,upper*upper-a*a))


def align(a,b):
    a,b=unit(a),unit(b);v=np.cross(a,b);c=float(np.dot(a,b))
    require(c>-.99999,'Antiparallel segment')
    k=np.array([[0.,-v[2],v[1]],[v[2],0.,-v[0]],[-v[1],v[0],0.]])
    return np.eye(3)+k+k@k/(1+c)


def proper(m):
    u,_,v=np.linalg.svd(m);r=u@v
    require(np.linalg.det(r)>0,'Improper rotation');return r


def quat(m):
    # Largest-diagonal eigenvector of the symmetric quaternion matrix.
    m=proper(m);x,y,z=m
    k=np.array([[x[0]-y[1]-z[2],y[0]+x[1],z[0]+x[2],y[2]-z[1]],
        [y[0]+x[1],y[1]-x[0]-z[2],z[1]+y[2],z[0]-x[2]],
        [z[0]+x[2],z[1]+y[2],z[2]-x[0]-y[1],x[1]-y[0]],
        [y[2]-z[1],z[0]-x[2],x[1]-y[0],x[0]+y[1]+z[2]]])
    # Matrix convention: glTF xyzw, active rotation.
    q=np.linalg.eigh(k)[1][:,-1];q[:3]*=-1
    return q


def append(doc,data,values,kind):
    a=np.asarray(values,dtype='<f4');require(np.isfinite(a).all(),'Nonfinite output')
    data.extend(b'\0'*(-len(data)%4));offset=len(data);raw=a.tobytes();data.extend(raw)
    doc['bufferViews'].append({'buffer':0,'byteOffset':offset,'byteLength':len(raw)})
    meta={'bufferView':len(doc['bufferViews'])-1,'componentType':5126,'count':len(a),'type':kind}
    if kind=='SCALAR':meta.update(min=[float(a.min())],max=[float(a.max())])
    doc['accessors'].append(meta);return len(doc['accessors'])-1


def bake(asset, directions=None):
    doc=copy.deepcopy(asset.doc);data=bytearray(asset.bin[:doc['buffers'][0]['byteLength']]);rest=asset.pose(None,np.array([0.]))[0]
    names={n.get('name','').split(':')[-1]:i for i,n in enumerate(asset.nodes) if n.get('name','').startswith('mixamorig:')}
    hip,spine=names['Hips'],names['Spine'];require(asset.parents[spine]==hip,'Unexpected pelvis hierarchy')
    left=unit(rest[names['LeftUpLeg'],:3,3]-rest[names['RightUpLeg'],:3,3]);up=np.array([0.,1.,0.]);forward=unit(np.cross(left,up));right=-left
    require(abs(left@up)<.001,'Unexpected lateral axis')
    rotations=[proper(m[:3,:3]) for m in rest];p=np.linspace(0,1,STEPS+1)
    clips={a['name']:a for a in doc['animations']};walk=clips['CG_Walk_Loop'];duration=max(asset.access(s['input'])[-1,0] for s in walk['samplers'])
    report={}
    selected=[('CG_Running_Strafe_Left',-1),('CG_Running_Strafe_Right',1)] if directions is None else list(directions.items())
    for name,direction in selected:
        require(directions is None or name not in clips,'Refuse to replace an existing diagonal clip')
        # Modest pelvis bob and lowered stance keep full leg reach; no root translation track.
        shift=(-PELVIS_DROP+.006*np.cos(4*np.pi*p))[:,None]*up
        parent=asset.parents[hip];require(parent is not None,'Missing pelvis parent')
        hip_translation=np.array(asset.nodes[hip]['translation'])+shift@np.linalg.inv(rest[parent,:3,:3]).T
        changes={(hip,'translation'):hip_translation,(hip,'rotation'):np.tile(asset.nodes[hip]['rotation'],(len(p),1)),(spine,'rotation'):np.tile(asset.nodes[spine]['rotation'],(len(p),1))}
        min_gap=10.;max_reach=0.;targets=[]
        for side,phase,sign in [('Left',0.,-1),('Right',.5,1)]:
            h,k,f,t=[names[side+s] for s in ('UpLeg','Leg','Foot','ToeBase')]
            require([asset.parents[i] for i in [h,k,f,t]]==[spine,h,k,f],'Unexpected leg chain')
            hp,kp,fp=rest[[h,k,f],:3,3];upper=np.linalg.norm(kp-hp);lower=np.linalg.norm(fp-kp)
            if directions is None:
                offset,lift=trajectory(p+phase,direction)
                goals=fp+(sign*WIDTH/2+offset-fp@right)[:,None]*right+lift[:,None]*up
            else:
                planar,lift=planar_trajectory(p+phase,direction)
                goals=fp+(sign*WIDTH/2+planar[:,0]-fp@right)[:,None]*right+planar[:,1,None]*forward+lift[:,None]*up
            targets.append(goals)
            out={i:[] for i in [h,k,f,t]}
            for i,goal in enumerate(goals):
                start=hp+shift[i];knee=solve(start,goal,upper,lower,forward)
                max_reach=max(max_reach,np.linalg.norm(goal-start)/(upper+lower))
                thigh=align(kp-hp,knee-start)@rotations[h]
                calf=align(fp-kp,goal-knee)@rotations[k]
                locals_=[rotations[spine].T@thigh,thigh.T@calf,calf.T@rotations[f],rotations[f].T@rotations[t]]
                for j,m in zip([h,k,f,t],locals_):
                    q=quat(m)
                    if out[j] and np.dot(out[j][-1],q)<0:q=-q
                    out[j].append(q)
            for j in out:changes[(j,'rotation')]=np.array(out[j])
            for j in [h,k,f,t]:
                for kind,default in [('translation',[0,0,0]),('scale',[1,1,1])]:changes[(j,kind)]=np.tile(asset.nodes[j].get(kind,default),(len(p),1))
        min_gap=float(np.min((targets[1]-targets[0])@right));require(min_gap>.10,'Crossing feet')
        animation={'name':name,'channels':[],'samplers':[]};new_time=append(doc,data,p*DURATION,'SCALAR');used=set();retimed={}
        for ch in walk['channels']:
            key=(ch['target']['node'],ch['target']['path']);old=walk['samplers'][ch['sampler']]
            if key in changes:
                values=changes[key];output=append(doc,data,values,'VEC4' if key[1]=='rotation' else 'VEC3');inp=new_time;used.add(key)
            else:
                require(old.get('interpolation','LINEAR') in ('LINEAR','STEP'),'Unsupported walk sampler')
                if old['input'] not in retimed:retimed[old['input']]=append(doc,data,asset.access(old['input'])[:,0]/duration*DURATION,'SCALAR')
                inp=retimed[old['input']];output=old['output']
            animation['channels'].append({'target':copy.deepcopy(ch['target']),'sampler':len(animation['samplers'])})
            animation['samplers'].append({'input':inp,'output':output,'interpolation':'LINEAR' if key in changes else old.get('interpolation','LINEAR')})
        require(used==set(changes),'Missing authored track')
        if directions is None:
            doc['animations'][doc['animations'].index(clips[name])]=animation
        else:
            doc['animations'].append(animation)
        report[name]={'minimum_ankle_gap_m_asset':min_gap,'max_leg_reach_fraction':float(max_reach)}
    doc['buffers'][0]['byteLength']=len(data)
    return doc,bytes(data),report


def save(path,doc,data):
    js=json.dumps(doc,separators=(',',':'),allow_nan=False).encode();js+=b' '*(-len(js)%4);data+=b'\0'*(-len(data)%4)
    path.write_bytes(struct.pack('<4sIIII',b'glTF',2,28+len(js)+len(data),len(js),0x4e4f534a)+js+struct.pack('<II',len(data),0x004e4942)+data)


def main():
    args=sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else sys.argv[1:]
    source,out=map(pathlib.Path,args);out.mkdir(parents=True,exist_ok=True)
    asset=Asset(source);doc,data,report=bake(asset);path=out/'lateral-walk-candidate.glb';require(path.resolve()!=source.resolve(),'Do not overwrite source');save(path,doc,data)
    candidate=Asset(path)
    require(candidate.bin[:asset.doc['buffers'][0]['byteLength']]==asset.bin[:asset.doc['buffers'][0]['byteLength']],'Original binary data changed')
    require(all(a==b for a,b in zip(asset.doc['animations'],candidate.doc['animations']) if a['name'] not in report),'Unrelated animation changed')
    require(all(asset.doc[k]==candidate.doc[k] for k in ('nodes','skins','meshes','scenes')),'Rig or mesh changed')
    result=candidate.profile();result['authored_geometry']=report
    rest=candidate.pose(None,np.array([0.]))[0]
    names={n.get('name','').split(':')[-1]:i for i,n in enumerate(candidate.nodes) if n.get('name','').startswith('mixamorig:')}
    for name in report:
        clip=next(a for a in candidate.doc['animations'] if a['name']==name)
        pose=candidate.pose(clip,np.linspace(0,DURATION,241))
        require(np.max(np.abs(pose[0]-pose[-1]))<.001,'Loop endpoint mismatch: '+name)
        for side in ('Left','Right'):
            h,k,f=[names[side+s] for s in ('UpLeg','Leg','Foot')]
            for i,j in [(h,k),(k,f)]:
                length=np.linalg.norm(rest[i,:3,3]-rest[j,:3,3]);actual=np.linalg.norm(pose[:,i,:3,3]-pose[:,j,:3,3],axis=1)
                require(np.max(np.abs(actual-length))<.0001,'Leg segment length changed: '+name)
        left=unit(rest[names['LeftUpLeg'],:3,3]-rest[names['RightUpLeg'],:3,3])
        gap=(pose[:,names['LeftFoot'],:3,3]-pose[:,names['RightFoot'],:3,3])@left
        require(gap.min()>.10,'Evaluated foot crossing: '+name)
        report[name]['evaluated_minimum_ankle_gap_m_asset']=float(gap.min())
        report[name]['global_pose_endpoint_error']=float(np.max(np.abs(pose[0]-pose[-1])))
    (out/'lateral-walk-profile.json').write_text(json.dumps(result,indent=2,allow_nan=False)+'\n')
    for name in report:
        clip=result['clips'][name]
        require(clip['both_above_contact_fraction']<=.02,'Insufficient walking support: '+name)
        require(max(f['max_clearance_m'] for f in clip['feet'])<=.12,'Excessive lift: '+name)
        require(min(f['contact_fraction'] for f in clip['feet'])>=.50,'Insufficient stance: '+name)
        expected=1 if name.endswith('Left') else -1
        for foot in clip['feet']:
            v=foot['median_velocity_right_up_forward_mps']
            require(v is not None and abs(v[0]-expected*SPEED*result['height_scale'])<.05 and abs(v[2])<.05,'Incorrect stance direction: '+name)
    print('LATERAL_WALK_AUTHORING: PASS (offline candidate)',json.dumps(report))

if __name__=='__main__':main()
