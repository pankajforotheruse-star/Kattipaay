"""Append four experimental diagonal walks to an isolated lateral candidate."""
import json
import pathlib
import sys
import numpy as np
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parent))
from author_lateral_gait import bake, save, unit, planar_trajectory, DURATION, SPEED
from gait_contact_profile import Asset, require

DIRECTIONS={'CG_Walk_Forward_Left':(-2**-.5,2**-.5),
            'CG_Walk_Forward_Right':(2**-.5,2**-.5),
            'CG_Walk_Backward_Left':(-2**-.5,-2**-.5),
            'CG_Walk_Backward_Right':(2**-.5,-2**-.5)}


def main():
    args=sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else sys.argv[1:]
    source,out=map(pathlib.Path,args);out.mkdir(parents=True,exist_ok=True)
    path=out/'diagonal-walk-candidate.glb';require(path.resolve()!=source.resolve(),'Do not overwrite source')
    asset=Asset(source);require(len(asset.doc['animations'])==11,'Expected eleven-clip lateral candidate')
    doc,data,geometry=bake(asset,DIRECTIONS);save(path,doc,data);candidate=Asset(path)
    require(len(candidate.doc['animations'])==15,'Expected fifteen unique clips')
    require(candidate.doc['animations'][:11]==asset.doc['animations'],'Existing animation declarations changed')
    require(candidate.bin[:asset.doc['buffers'][0]['byteLength']]==asset.bin[:asset.doc['buffers'][0]['byteLength']],'Existing binary data changed')
    require(all(asset.doc[k]==candidate.doc[k] for k in ('nodes','skins','meshes','scenes')),'Rig or mesh changed')
    result=candidate.profile(tuple(DIRECTIONS));result['authored_geometry']=geometry
    rest=candidate.pose(None,np.array([0.]))[0]
    names={n.get('name','').split(':')[-1]:i for i,n in enumerate(candidate.nodes) if n.get('name','').startswith('mixamorig:')}
    left=unit(rest[names['LeftUpLeg'],:3,3]-rest[names['RightUpLeg'],:3,3])
    for name,direction in DIRECTIONS.items():
        clip=next(a for a in candidate.doc['animations'] if a['name']==name)
        pose=candidate.pose(clip,np.linspace(0,DURATION,241))
        seam=float(np.max(np.abs(pose[0]-pose[-1])))
        require(seam<.001,'Loop endpoint mismatch: '+name)
        for side in ('Left','Right'):
            h,k,f=[names[side+s] for s in ('UpLeg','Leg','Foot')]
            for i,j in [(h,k),(k,f)]:
                length=np.linalg.norm(rest[i,:3,3]-rest[j,:3,3]);actual=np.linalg.norm(pose[:,i,:3,3]-pose[:,j,:3,3],axis=1)
                require(np.max(np.abs(actual-length))<.0001,'Leg segment length changed: '+name)
        gap=(pose[:,names['LeftFoot'],:3,3]-pose[:,names['RightFoot'],:3,3])@left
        require(gap.min()>.10,'Evaluated foot crossing: '+name)
        geometry[name]['evaluated_minimum_ankle_gap_m_asset']=float(gap.min())
        geometry[name]['global_pose_endpoint_error']=seam
        stats=result['clips'][name]
        require(stats['both_above_contact_fraction']<=.02,'Insufficient walking support: '+name)
        require(max(f['max_clearance_m'] for f in stats['feet'])<=.12,'Excessive lift: '+name)
        require(min(f['contact_fraction'] for f in stats['feet'])>=.50,'Insufficient stance: '+name)
        expected=-np.array(direction)*SPEED*result['height_scale']
        for foot in stats['feet']:
            v=foot['median_velocity_right_up_forward_mps']
            require(v is not None and np.linalg.norm(np.array(v)[[0,2]]-expected)<.05,'Incorrect diagonal stance: '+name)
    (out/'diagonal-walk-profile.json').write_text(json.dumps(result,indent=2,allow_nan=False)+'\n')
    print('DIAGONAL_WALK_AUTHORING: PASS (offline candidate)',json.dumps(geometry))

if __name__=='__main__':main()
