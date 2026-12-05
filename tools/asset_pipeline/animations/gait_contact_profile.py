"""Profile actual weighted soles and toe trajectories of a pinned glTF gait.
Read-only asset audit; instantaneous lift is optimistic, not physical contact.
Uses NumPy shipped with Blender; no extra download or SciPy dependency.
"""
import hashlib
import json
import pathlib
import struct
import sys
import numpy as np

CLIPS = ('CG_Walk_Loop','CG_Walking_Backwards','CG_Running_Strafe_Left','CG_Running_Strafe_Right')
STEPS = 240


def require(ok, message):
    if not ok:
        raise ValueError(message)


def slerp(times, quats, query):
    q = np.asarray(quats,dtype=float)
    q = q / np.linalg.norm(q,axis=1,keepdims=True)
    if len(times)==1:
        return np.tile(q[0],(len(query),1))
    t = np.clip(query,times[0],times[-1])
    i = np.clip(np.searchsorted(times,t,side='right')-1,0,len(times)-2)
    f = ((t-times[i])/(times[i+1]-times[i]))[:,None]
    a,b=q[i],q[i+1].copy()
    dot=np.sum(a*b,axis=1,keepdims=True)
    b=np.where(dot<0,-b,b)
    dot=np.clip(np.abs(dot),0.,1.)
    angle=np.arccos(dot)
    sine=np.sin(angle)
    safe=np.where(sine<1e-7,1.,sine)
    curved=(np.sin((1-f)*angle)*a+np.sin(f*angle)*b)/safe
    out=np.where(sine<1e-7,(1-f)*a+f*b,curved)
    return out/np.linalg.norm(out,axis=1,keepdims=True)


def rotation(q):
    x,y,z,w=(q/np.linalg.norm(q,axis=1,keepdims=True)).T
    return np.stack((1-2*(y*y+z*z),2*(x*y-z*w),2*(x*z+y*w),
        2*(x*y+z*w),1-2*(x*x+z*z),2*(y*z-x*w),
        2*(x*z-y*w),2*(y*z+x*w),1-2*(x*x+y*y)),axis=1).reshape(-1,3,3)


def contact_stats(height, toe, dt):
    require(height.ndim==2 and height.shape[1]==2 and toe.shape==(len(height),2,3) and len(height)>1 and dt>0 and np.isfinite(height).all() and np.isfinite(toe).all(),'Invalid contact sequence')
    contact=height<=.025
    count=len(height)-1
    result={'both_above_contact_fraction':float(np.mean(~contact[:-1].any(axis=1))),'feet':[]}
    for side in range(2):
        mask=contact[:-1,side]&contact[1:,side]
        v=np.diff(toe[:,side],axis=0)[mask]/dt
        edges=np.flatnonzero(np.diff(np.r_[False,contact[:-1,side],False]))/count
        result['feet'].append({'contact_fraction':float(np.mean(contact[:-1,side])),
            'contact_pair_count':int(mask.sum()),'contact_runs_normalized':edges.reshape(-1,2).tolist(),
            'max_clearance_m':float(height[:,side].max()),
            'median_velocity_right_up_forward_mps':np.median(v,axis=0).tolist() if len(v) else None,
            'mean_velocity_right_up_forward_mps':np.mean(v,axis=0).tolist() if len(v) else None})
    return result


class Asset:
    def __init__(self,path):
        self.raw=path.read_bytes()
        magic,version,length,n,kind=struct.unpack_from('<4sIIII',self.raw)
        require(magic==b'glTF' and version==2 and length==len(self.raw) and kind==0x4e4f534a,'Invalid GLB')
        self.doc=json.loads(self.raw[20:20+n])
        size,kind=struct.unpack_from('<II',self.raw,20+n)
        require(kind==0x004e4942 and 28+n+size==length,'Invalid binary chunk')
        self.bin=self.raw[28+n:]
        self.nodes=self.doc['nodes']; self.order=[]; self.parents={}
        def visit(i,p):
            require(i not in self.parents,'Invalid active hierarchy')
            self.parents[i]=p; self.order.append(i)
            for child in self.nodes[i].get('children',[]): visit(child,i)
        for i in self.doc['scenes'][self.doc['scene']]['nodes']: visit(i,None)
        self.names={}
        for i in self.order:
            name=self.nodes[i].get('name','').split(':')[-1]
            if name in ('Hips','Head','LeftUpLeg','RightUpLeg','LeftFoot','RightFoot','LeftToeBase','RightToeBase'):
                require(name not in self.names,'Duplicate anatomical landmark: '+name)
                self.names[name]=i
        require(len(self.names)==8,'Missing anatomy')
        require(len(self.doc['skins'])==1,'Expected one target skin')
        skin=self.doc['skins'][0]; self.joints=np.array(skin['joints'])
        self.bind=self.access(skin['inverseBindMatrices']).reshape(-1,4,4).transpose(0,2,1)
        require(len(self.bind)==len(self.joints) and all(j in self.parents for j in self.joints),'Invalid bind hierarchy')

    def access(self,i):
        a=self.doc['accessors'][i]; v=self.doc['bufferViews'][a['bufferView']]
        dtype={5126:'<f4',5123:'<u2',5121:'u1'}[a['componentType']]
        width={'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4,'MAT4':16}[a['type']]
        require(v['buffer']==0 and 'byteStride' not in v and 'sparse' not in a and not a.get('normalized',False),'Unsupported accessor')
        relative=a.get('byteOffset',0); offset=v.get('byteOffset',0)+relative
        size=a['count']*width*np.dtype(dtype).itemsize
        require(relative>=0 and offset>=0 and size>0 and relative+size<=v['byteLength'] and offset+size<=len(self.bin),'Invalid accessor bounds')
        x=np.frombuffer(self.bin,dtype=dtype,count=a['count']*width,offset=offset).reshape(a['count'],width).astype(float)
        require(np.isfinite(x).all(),'Nonfinite accessor')
        return x

    def pose(self,animation,times):
        count=len(times); tracks={}; result=np.zeros((count,len(self.nodes),4,4))
        if animation is not None:
            for channel in animation['channels']:
                target=channel['target']; key=(target['node'],target['path']); s=animation['samplers'][channel['sampler']]
                require(key not in tracks and key[0] in self.parents and key[1] in ('translation','rotation','scale') and s.get('interpolation','LINEAR') in ('LINEAR','STEP'),'Unsupported animation channel')
                ts=self.access(s['input'])[:,0]; values=self.access(s['output'])
                require(len(ts)==len(values) and np.all(np.diff(ts)>0),'Invalid animation times')
                if s.get('interpolation','LINEAR')=='STEP':
                    tracks[key]=values[np.clip(np.searchsorted(ts,times,side='right')-1,0,len(ts)-1)]
                else:
                    tracks[key]=slerp(ts,values,times) if key[1]=='rotation' else np.column_stack([np.interp(times,ts,values[:,j]) for j in range(values.shape[1])])
        for i in self.order:
            n=self.nodes[i]; require('matrix' not in n,'Matrix nodes unsupported')
            t=tracks.get((i,'translation'),np.tile(n.get('translation',[0,0,0]),(count,1)))
            q=tracks.get((i,'rotation'),np.tile(n.get('rotation',[0,0,0,1]),(count,1)))
            s=tracks.get((i,'scale'),np.tile(n.get('scale',[1,1,1]),(count,1)))
            m=np.tile(np.eye(4),(count,1,1));m[:,:3,:3]=rotation(q)*s[:,None,:];m[:,:3,3]=t
            p=self.parents[i];result[:,i]=m if p is None else result[:,p]@m
        require(np.isfinite(result).all(),'Invalid evaluated pose')
        return result

    def profile(self, clips=CLIPS):
        rest=self.pose(None,np.array([0.]))[0]
        meshes=[]; world_vertices=[]
        for i in self.order:
            n=self.nodes[i]
            if 'mesh' not in n: continue
            require(n.get('skin')==0,'Unexpected mesh skin')
            for p in self.doc['meshes'][n['mesh']]['primitives']:
                a=p['attributes']; v=self.access(a['POSITION']); w=self.access(a['WEIGHTS_0']); j=self.access(a['JOINTS_0']).astype(int)
                require(len(v)==len(w)==len(j) and w.shape==j.shape and np.all(w>=0) and np.all(j>=0) and np.all(j<len(self.joints)) and np.all(w.sum(1)>0),'Invalid skin weights')
                v=np.column_stack([v,np.ones(len(v))]); pos=(rest[i]@v.T).T
                world_vertices.append(pos[:,1]);meshes.append((v,w,j))
        require(bool(meshes),'No skinned meshes')
        floor=min(v.min() for v in world_vertices); extent=max(v.max() for v in world_vertices)-floor
        require(extent>.1,'Invalid height'); scale=1.74/extent
        samples=[[],[]]; skin=rest[self.joints]@self.bind
        for v,w,j in meshes:
            positions=np.einsum('nvij,nj->nvi',skin[j],v)
            positions=(positions*w[:,:,None]).sum(1)/w.sum(1)[:,None]
            side_weights=np.array([(w*np.isin(self.joints[j],[self.names[side+'Foot'],self.names[side+'ToeBase']])).sum(1) for side in ('Left','Right')]).T
            sides=side_weights.argmax(1);height=(positions[:,1]-floor)*scale
            for side in range(2):
                keep=(sides==side)&(side_weights[:,side]>=.5)&(height<=.105)&(height>=-.03)&(w.sum(1)>=.99)&(w.sum(1)<=1.01)
                if keep.any(): samples[side].append((v[keep],w[keep],j[keep]))
        counts=[sum(len(x[0]) for x in group) for group in samples]
        require(min(counts)>=3 and sum(counts)<=1500,'Invalid sole coverage')
        left=rest[self.names['LeftUpLeg'],:3,3]-rest[self.names['RightUpLeg'],:3,3];left[1]=0;left/=np.linalg.norm(left)
        up=np.array([0.,1.,0.]);forward=np.cross(left,up);basis=np.column_stack((-left,up,forward))
        report={'asset_sha256':hashlib.sha256(self.raw).hexdigest(),'steps_per_cycle':STEPS,'sole_samples':counts,'height_scale':scale,
            'contact_height_m':.025,'method':'instantaneous bounded lift, fixed body, weighted sole vertices; optimistic contact proxy, not physics/IK','clips':{}}
        for name in clips:
            matches=[a for a in self.doc['animations'] if a['name']==name];require(len(matches)==1,'Missing or duplicate '+name);a=matches[0]
            duration=max(self.access(s['input'])[-1,0] for s in a['samplers']);require(duration>0,'Empty clip')
            g=self.pose(a,np.linspace(0,duration,STEPS+1));skin=g[:,self.joints]@self.bind;heights=[]
            for group in samples:
                values=[]
                for v,w,j in group:
                    p=np.einsum('tnvij,nj->tnvi',skin[:,j],v)
                    p=(p*w[None,:,:,None]).sum(2)/w.sum(1)[None,:,None];values.append(p[:,:,1])
                heights.append((np.concatenate(values,axis=1).min(1)-floor)*scale)
            raw=np.array(heights).T; lift=np.clip(.004-raw.min(1),0,.18);corrected=raw+lift[:,None]
            toe=g[:,:,:3,3][:,[self.names['LeftToeBase'],self.names['RightToeBase']]]@basis*scale
            toe[:,:,1]+=lift[:,None]
            result=contact_stats(corrected,toe,duration/STEPS)
            result.update(duration_s=duration,max_instant_lift_m=float(lift.max()),raw_min_sole_m=raw.min(0).tolist(),raw_max_sole_m=raw.max(0).tolist())
            report['clips'][name]=result
        return report


def main():
    args=sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else sys.argv[1:]
    asset,out=map(pathlib.Path,args)
    report=Asset(asset).profile()
    out.write_text(json.dumps(report,indent=2,allow_nan=False)+'\n')
    print('GAIT_CONTACT_PROFILE: PASS (measurement only)',json.dumps({'samples':report['sole_samples'],'both_above_contact_fraction':{name:r['both_above_contact_fraction'] for name,r in report['clips'].items()}}))

if __name__=='__main__': main()
