import copy
import importlib
import math
import struct
import unittest


def fixture(direction=False):
    names = ['mixamorig:Hips', 'mixamorig:LeftUpLeg', 'mixamorig:LeftShoulder', 'mixamorig:LeftArm', 'mixamorig:RightShoulder', 'mixamorig:RightArm']
    nodes = [{'name': n} for n in names]
    nodes[0]['children'] = [1, 2, 4]
    nodes[2]['children'] = [3]
    nodes[4]['children'] = [5]
    doc = {'asset':{'version':'2.0'},'nodes':nodes,'skins':[{'joints':list(range(6))}], 'buffers':[{'byteLength':0}], 'bufferViews':[], 'accessors':[], 'animations':[]}
    data = bytearray()
    def add(values, kind):
        offset = len(data)
        raw = struct.pack('<'+'f'*len(values), *values)
        data.extend(raw)
        doc['bufferViews'].append({'buffer':0,'byteOffset':offset,'byteLength':len(raw)})
        width = 1 if kind=='SCALAR' else 4
        acc={'bufferView':len(doc['bufferViews'])-1,'componentType':5126,'count':len(values)//width,'type':kind}
        if kind=='SCALAR': acc.update(min=[values[0]],max=[values[-1]])
        doc['accessors'].append(acc)
        return len(doc['accessors'])-1
    names = ['CG_Walking_Backwards','CG_Running_Strafe_Left','CG_Running_Strafe_Right'] if direction else ['CG_Walk_Loop','CG_Jog_Fwd_Loop']
    for name in names:
        t = add([0., .5, 1.] if direction else [0.,1.,2.], 'SCALAR')
        v = add([0.,0.,0.,1., 0.,.6 if direction else .8,0.,.8 if direction else .6, 0.,0.,0.,1.], 'VEC4')
        a={'name':name,'channels':[],'samplers':[]}
        for node in range(6):
            a['channels'].append({'target':{'node':node,'path':'rotation'},'sampler':len(a['samplers'])})
            a['samplers'].append({'input':t,'output':v,'interpolation':'LINEAR'})
        doc['animations'].append(a)
    doc['buffers'][0]['byteLength']=len(data)
    return doc,bytes(data)


class CompositionTests(unittest.TestCase):
    def setUp(self):
        try: self.mod=importlib.import_module('compose_directional_library')
        except ModuleNotFoundError as e: self.fail(f'Missing composition implementation: {e}')
        self.base,self.bdata=fixture()
        self.direction,self.ddata=fixture(True)

    def test_preserves_baseline_and_masks_only_arm_subtrees(self):
        doc,data,report=self.mod.compose(self.base,self.bdata,self.direction,self.ddata)
        self.assertEqual(doc['animations'][:2],self.base['animations'])
        self.assertEqual(data[:len(self.bdata)],self.bdata)
        self.assertEqual(doc['nodes'],self.base['nodes'])
        self.assertEqual(len(doc['animations']),5)
        anim=doc['animations'][2]
        for ch in anim['channels']:
            sampler=anim['samplers'][ch['sampler']]
            values=self.mod.read_accessor(doc,data,sampler['output'])[0]
            y=struct.unpack_from('<f',values,5*4)[0]
            self.assertAlmostEqual(y,.8 if ch['target']['node'] in (2,3,4,5) else .6)
            time=self.mod.read_accessor(doc,data,sampler['input'])[0]
            self.assertAlmostEqual(struct.unpack_from('<f',time,8)[0],1.)
        self.assertEqual(report['clips']['CG_Walking_Backwards']['arm_tracks'],4)
        self.assertTrue(all(c['arm_reference']=='CG_Walk_Loop' for c in report['clips'].values()))
        self.assertEqual(len(self.base['animations']),2)

    def test_rejects_mismatched_target_rig(self):
        self.direction['nodes'][1]['translation']=[1,0,0]
        with self.assertRaises(ValueError): self.mod.compose(self.base,self.bdata,self.direction,self.ddata)

    def test_rejects_missing_channels(self):
        self.direction['animations'][0]['channels'].pop()
        with self.assertRaises(ValueError): self.mod.compose(self.base,self.bdata,self.direction,self.ddata)

    def test_rejects_duplicate_candidate_animation(self):
        self.direction['animations'].append(copy.deepcopy(self.direction['animations'][0]))
        with self.assertRaises(ValueError): self.mod.compose(self.base,self.bdata,self.direction,self.ddata)

    def test_rejects_bad_animation_accessor(self):
        self.direction['accessors'][1]['componentType']=5123
        with self.assertRaises(ValueError): self.mod.compose(self.base,self.bdata,self.direction,self.ddata)

if __name__=='__main__': unittest.main()
