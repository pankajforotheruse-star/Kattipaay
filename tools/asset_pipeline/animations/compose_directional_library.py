"""Offline arm-mask composition on identical target rigs; never modify input assets."""
import copy
import hashlib
import json
import math
import pathlib
import struct
import sys

REFERENCE = {'CG_Walking_Backwards':'CG_Walk_Loop',
             'CG_Running_Strafe_Left':'CG_Walk_Loop',
             'CG_Running_Strafe_Right':'CG_Walk_Loop'}
WIDTH = {'SCALAR':1,'VEC3':3,'VEC4':4,'MAT4':16}


def require(ok, message):
    if not ok:
        raise ValueError(message)


def load_glb(path):
    data = path.read_bytes()
    require(len(data)>=28,'Truncated GLB')
    magic,version,length,n,kind = struct.unpack_from('<4sIIII',data)
    require(magic==b'glTF' and version==2 and length==len(data) and kind==0x4e4f534a,'Invalid GLB header')
    require(20+n+8<=len(data),'Truncated GLB JSON')
    doc=json.loads(data[20:20+n])
    size,kind=struct.unpack_from('<II',data,20+n)
    require(kind==0x004e4942 and 28+n+size==len(data),'Expected exactly one binary chunk')
    require(len(doc['buffers'])==1 and 'uri' not in doc['buffers'][0],'Expected embedded buffer')
    length=doc['buffers'][0]['byteLength']
    require(0<=size-length<=3,'Unexpected buffer length')
    return doc,data[28+n:28+n+length]


def read_accessor(doc,data,index):
    a=doc['accessors'][index]
    require(a['componentType']==5126 and a['type'] in WIDTH and 'sparse' not in a and not a.get('normalized',False),'Unsupported float accessor')
    view=doc['bufferViews'][a['bufferView']]
    width=WIDTH[a['type']]*4
    require(view['buffer']==0 and 'byteStride' not in view and 'extensions' not in view,'Unsupported animation buffer view')
    relative=a.get('byteOffset',0)
    start=view.get('byteOffset',0)+relative
    length=a['count']*width
    require(a['count']>0 and relative>=0 and start>=0 and relative+length<=view['byteLength'] and start+length<=len(data),'Accessor outside buffer')
    raw=bytes(data[start:start+length])
    require(all(math.isfinite(x[0]) for x in struct.iter_unpack('<f',raw)),'Non-finite animation data')
    return raw,a


def append_accessor(doc,data,raw,meta):
    data.extend(b'\0'*(-len(data)%4))
    offset=len(data)
    data.extend(raw)
    doc['bufferViews'].append({'buffer':0,'byteOffset':offset,'byteLength':len(raw)})
    a={k:copy.deepcopy(meta[k]) for k in ('componentType','count','type','min','max') if k in meta}
    a['bufferView']=len(doc['bufferViews'])-1
    doc['accessors'].append(a)
    return len(doc['accessors'])-1


def named_clips(doc):
    clips={}
    for a in doc['animations']:
        require(a['name'] not in clips,'Duplicate animation: '+a['name'])
        clips[a['name']]=a
    return clips


def tracks(animation):
    result={}
    for channel in animation['channels']:
        target=channel['target']
        key=(target['node'],target['path'])
        require(key not in result and target['path'] in ('translation','rotation','scale'),'Duplicate or non-skeletal track')
        require(not channel.get('extensions') and not target.get('extensions'),'Unsupported channel extension')
        result[key]=animation['samplers'][channel['sampler']]
    return result


def time_values(doc,data,sampler):
    raw,a=read_accessor(doc,data,sampler['input'])
    require(a['type']=='SCALAR','Expected scalar animation time')
    values=[v[0] for v in struct.iter_unpack('<f',raw)]
    require(values[0]>=0 and all(b>a for a,b in zip(values,values[1:])),'Non-monotonic animation time')
    return values,a


def bounds(doc,data,channels):
    times=[time_values(doc,data,s)[0] for s in channels.values()]
    start=min(t[0] for t in times); end=max(t[-1] for t in times)
    require(end>start,'Empty animation')
    return start,end


def arm_subtrees(doc):
    nodes=doc['nodes']; result=set()
    for name in ('mixamorig:LeftShoulder','mixamorig:RightShoulder'):
        roots=[i for i,n in enumerate(nodes) if n.get('name')==name]
        require(len(roots)==1,'Missing or ambiguous arm root: '+name)
        pending=roots[:]
        while pending:
            index=pending.pop()
            require(index not in result,'Overlapping arm subtree or invalid hierarchy')
            result.add(index)
            pending.extend(nodes[index].get('children',[]))
    return result


def compose(base,base_data,directional,directional_data):
    # These are independently exported from the same target character. Fail
    # closed if the skeleton/skin/rest hierarchy or mesh declarations differ.
    for key in ('nodes','skins','scenes','scene','meshes'):
        require(base.get(key)==directional.get(key),'Incompatible target '+key)
    for skin in base['skins']:
        if 'inverseBindMatrices' in skin:
            i=skin['inverseBindMatrices']
            require(read_accessor(base,base_data,i)[0]==read_accessor(directional,directional_data,i)[0],'Bind matrices differ')
    doc=copy.deepcopy(base); data=bytearray(base_data)
    baseline=named_clips(base); candidate=named_clips(directional)
    require(set(candidate)==set(REFERENCE) and not set(candidate)&set(baseline),'Unexpected directional clip set')
    arms=arm_subtrees(base)
    report={'baseline_clips':list(baseline),'clips':{}}
    for name,reference in REFERENCE.items():
        require(reference in baseline,'Missing arm reference '+reference)
        lower=tracks(candidate[name]); upper=tracks(baseline[reference])
        require(set(lower)==set(upper),'Track coverage mismatch: '+name)
        a,b=bounds(directional,directional_data,lower); c,d=bounds(base,base_data,upper)
        anim={'name':name,'channels':[],'samplers':[]}
        caches={}; arm_count=0; lower_count=0
        for key in lower:
            masked=key[0] in arms
            source_doc,source_data,s=(base,base_data,upper[key]) if masked else (directional,directional_data,lower[key])
            interpolation=s.get('interpolation','LINEAR')
            require(interpolation in ('LINEAR','STEP'),'Unsupported interpolation')
            times,meta=time_values(source_doc,source_data,s)
            raw,out_meta=read_accessor(source_doc,source_data,s['output'])
            require(out_meta['count']==len(times) and out_meta['type']==('VEC4' if key[1]=='rotation' else 'VEC3'),'Track dimensions differ')
            if key[1]=='rotation':
                require(all(abs(sum(v*v for v in q)-1)<0.004 for q in struct.iter_unpack('<4f',raw)),'Unnormalized rotation')
            time_key=(masked,s['input'])
            if time_key not in caches:
                if masked:
                    times=[a+(t-c)*(b-a)/(d-c) for t in times]
                payload=struct.pack('<'+'f'*len(times),*times)
                stored=[v[0] for v in struct.iter_unpack('<f',payload)]
                require(all(y>x for x,y in zip(stored,stored[1:])),'Remapped times overlap')
                caches[time_key]=append_accessor(doc,data,payload,dict(meta,min=[stored[0]],max=[stored[-1]]))
            output_key=('output',s['output'])
            if masked:
                output=s['output']; arm_count+=1
            else:
                if output_key not in caches:
                    caches[output_key]=append_accessor(doc,data,raw,out_meta)
                output=caches[output_key]; lower_count+=1
            anim['channels'].append({'target':{'node':key[0],'path':key[1]},'sampler':len(anim['samplers'])})
            anim['samplers'].append({'input':caches[time_key],'output':output,'interpolation':interpolation})
        require(arm_count>0 and lower_count>0,'Missing motion partition')
        doc['animations'].append(anim)
        report['clips'][name]={'arm_reference':reference,'arm_tracks':arm_count,'directional_tracks':lower_count,'duration_s':b,'source_time_start_s':a}
    doc['buffers'][0]['byteLength']=len(data)
    return doc,bytes(data),report


def save_glb(path,doc,data):
    js=json.dumps(doc,separators=(',',':'),allow_nan=False).encode('utf-8');js+=b' '*(-len(js)%4)
    binary=data+b'\0'*(-len(data)%4)
    path.write_bytes(struct.pack('<4sIIII',b'glTF',2,28+len(js)+len(binary),len(js),0x4e4f534a)+js+struct.pack('<II',len(binary),0x004e4942)+binary)


def main():
    base,source,out=map(pathlib.Path,sys.argv[1:])
    out.mkdir(parents=True,exist_ok=True)
    a,ad=load_glb(base);b,bd=load_glb(source)
    doc,data,report=compose(a,ad,b,bd)
    path=out/'combined-candidate.glb'
    save_glb(path,doc,data)
    loaded,loaded_data=load_glb(path)
    require(loaded==doc and loaded_data==data,'GLB round-trip mismatch')
    report.update(base_sha256=hashlib.sha256(base.read_bytes()).hexdigest(),directional_sha256=hashlib.sha256(source.read_bytes()).hexdigest(),combined_sha256=hashlib.sha256(path.read_bytes()).hexdigest())
    (out/'composition-report.json').write_text(json.dumps(report,indent=2)+'\n')
    print('DIRECTIONAL_COMPOSITION: PASS',json.dumps(report))

if __name__=='__main__':main()
