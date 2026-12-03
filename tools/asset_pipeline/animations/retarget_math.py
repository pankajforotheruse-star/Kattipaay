"""Rest-space humanoid rotation transfer. No Blender or Godot dependencies."""
import numpy as np

BONE_ALIASES = {
    'hips': (('pelvis',), ('Hips',)),
    'spine': (('spine_01',), ('Spine',)),
    'chest': (('spine_02',), ('Spine1',)),
    'upperchest': (('spine_03',), ('Spine2',)),
    'neck': (('neck_01',), ('Neck',)),
    'head': (('head',), ('Head',)),
}
for side, suffix in (('Left','l'),('Right','r')):
    for key, source, target in (
        ('shoulder','clavicle','Shoulder'),('arm','upperarm','Arm'),
        ('forearm','lowerarm','ForeArm'),('hand','hand','Hand'),
        ('thigh','thigh','UpLeg'),('calf','calf','Leg'),
        ('foot','foot','Foot'),('toe','ball','ToeBase')):
        BONE_ALIASES[side.lower()+key]=((source+'_'+suffix,), (side+target,))
    for digit, target in (('thumb','Thumb'),('index','Index'),('middle','Middle'),('ring','Ring'),('pinky','Pinky')):
        for n in range(1,4):
            BONE_ALIASES[side.lower()+digit+str(n)]=((f'{digit}_{n:02d}_{suffix}',),(f'{side}Hand{target}{n}',))
CORE=('hips','spine','chest','upperchest','neck','head')+tuple(s+k for s in ('left','right') for k in ('shoulder','arm','forearm','hand','thigh','calf','foot','toe'))
NEXT={'spine':'chest','chest':'upperchest','upperchest':'neck','neck':'head'}
for s in ('left','right'):
    NEXT.update({s+k:s+v for k,v in (('shoulder','arm'),('arm','forearm'),('forearm','hand'),('hand','middle1'),('thigh','calf'),('calf','foot'),('foot','toe'))})
    for d in ('thumb','index','middle','ring','pinky'):
        for n in (1,2): NEXT[s+d+str(n)]=s+d+str(n+1)

def normalize_name(name):
    return ''.join(c for c in name.lower().replace('mixamorig','') if c.isalnum())

def resolve_bones(names, role):
    if role not in ('source','target'): raise ValueError('unknown rig role')
    result={}
    for key, alternatives in BONE_ALIASES.items():
        aliases={normalize_name(n) for n in alternatives[0 if role=='source' else 1]}
        matches=[n for n in names if normalize_name(n) in aliases]
        if len(matches)>1: raise ValueError(f'ambiguous {role} joint {key}: {matches}')
        if matches: result[key]=matches[0]
        elif key in CORE: raise ValueError(f'missing {role} joint {key}: {names}')
    return result

def unit(v):
    v=np.asarray(v,dtype=float); n=np.linalg.norm(v)
    if v.shape!=(3,) or not np.isfinite(n) or n<1e-8: raise ValueError('invalid direction')
    return v/n

def proper(m):
    m=np.asarray(m,dtype=float)
    if m.shape!=(3,3) or not np.isfinite(m).all() or np.linalg.det(m)<1e-8: raise ValueError('invalid rotation basis')
    u,_,v=np.linalg.svd(m); r=u@v
    if np.linalg.det(r)<0.999999: raise ValueError('reflected rotation')
    return r

def rotation_between(a,b):
    a,b=unit(a),unit(b); c=float(np.clip(a@b,-1,1)); cross=np.cross(a,b); s=np.linalg.norm(cross)
    if s<1e-8:
        if c>0: return np.eye(3)
        axis=unit(np.cross(a,np.eye(3)[np.argmin(np.abs(a))])); return 2*np.outer(axis,axis)-np.eye(3)
    x,y,z=cross/s; k=np.array([[0,-z,y],[z,0,-x],[-y,x,0]])
    return np.eye(3)+s*k+(1-c)*(k@k)

def body_frame(hips,head,left,right):
    up=unit(np.asarray(head)-hips); lateral=np.asarray(left)-right; x=unit(lateral-up*(lateral@up)); z=unit(np.cross(x,up))
    return proper(np.column_stack((x,up,z)))

def transfer_orientation(srest,spose,trest,align,sdir=None,tdir=None):
    sr,sp,tr,a=map(proper,(srest,spose,trest,align))
    correction=np.eye(3) if sdir is None or tdir is None else rotation_between(tdir,a@unit(sdir))
    return proper(a@sp@sr.T@a.T@correction@tr)

def local_rotation(parent_rest,parent_pose,child_rest,desired):
    pr,pp,cr,d=map(proper,(parent_rest,parent_pose,child_rest,desired))
    return proper((pp@pr.T@cr).T@d)

def hip_displacement(delta,source_up,target_up,ratio):
    delta=np.asarray(delta,dtype=float)
    if not np.isfinite(delta).all() or not np.isfinite(ratio) or ratio<=0: raise ValueError('invalid hip displacement or scale')
    return unit(target_up)*float(delta@unit(source_up))*ratio


def select_clip_name(names, clip):
    import re
    matches=[n for n in names if re.sub(r'\.\d{3}$','',n.rsplit('|',1)[-1]).casefold()==clip.casefold()]
    if len(matches)!=1: raise ValueError(f'expected exactly one {clip}: {matches}')
    return matches[0]
