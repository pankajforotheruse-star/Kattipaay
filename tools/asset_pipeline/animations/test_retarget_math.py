import unittest
import sys
import pathlib
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import numpy as np
from retarget_math import rotation_between, body_frame, transfer_orientation, local_rotation, hip_displacement, resolve_bones, BONE_ALIASES, CORE

def rot_z(angle):
    a=np.deg2rad(angle)
    return np.array([[np.cos(a),-np.sin(a),0],[np.sin(a),np.cos(a),0],[0,0,1.]])

class RetargetMathTests(unittest.TestCase):
    def test_antiparallel_is_proper_rotation(self):
        r=rotation_between([1,0,0],[-1,0,0]); np.testing.assert_allclose(r@[1,0,0],[-1,0,0],atol=1e-8); self.assertAlmostEqual(np.linalg.det(r),1)
    def test_body_frame_is_proper_and_independent_of_translation(self):
        a=body_frame([0,1,0],[0,2,0],[1,1,0],[-1,1,0]); b=body_frame([5,1,3],[5,2,3],[6,1,3],[4,1,3]); np.testing.assert_allclose(a,b,atol=1e-8); self.assertAlmostEqual(np.linalg.det(a),1)
        with self.assertRaises(ValueError): body_frame([0,0,0],[0,0,0],[1,0,0],[-1,0,0])
    def test_different_rest_arm_alignment_preserves_animated_direction(self):
        srest=rot_z(90); spose=rot_z(35); trest=rot_z(-20); sdir=srest@[0,1,0]; tdir=trest@[0,1,0]; align=rot_z(20)
        result=transfer_orientation(srest,spose,trest,align,sdir,tdir)
        np.testing.assert_allclose(result@[0,1,0],align@spose@[0,1,0],atol=1e-7)
        self.assertAlmostEqual(np.linalg.det(result),1)
    def test_parent_local_rotation_does_not_double_apply_motion(self):
        rest_parent=rot_z(10); pose_parent=rot_z(35); rest_child=rot_z(20); desired=rot_z(45)
        np.testing.assert_allclose(local_rotation(rest_parent,pose_parent,rest_child,desired),np.eye(3),atol=1e-8)
    def test_root_horizontal_motion_never_transferred(self):
        delta=hip_displacement([4,-.3,5],np.array([0,1,0]),np.array([0,0,1]),1.2)
        np.testing.assert_allclose(delta,[0,0,-.36],atol=1e-8)
        with self.assertRaises(ValueError): hip_displacement([0,0,0],[0,1,0],[0,0,1],0)
    def test_mapping_requires_unambiguous_core_and_preserves_accessories(self):
        names=[BONE_ALIASES[k][1][0] for k in CORE]+['Backpack','Hat']
        mapping=resolve_bones(names,'target')
        self.assertEqual(set(mapping),set(CORE)); self.assertNotIn('Backpack',mapping.values())
        with self.assertRaises(ValueError): resolve_bones(names+['mixamorig:Hips'],'target')
        with self.assertRaises(ValueError): resolve_bones(names[1:],'target')
    def test_exact_clip_identity_rejects_idle_variants_and_duplicates(self):
        from retarget_math import select_clip_name
        names=['Crouch_Idle_Loop','Idle_Loop','Pistol_Idle_Loop','Swim_Idle_Loop']
        self.assertEqual(select_clip_name(names,'Idle_Loop'),'Idle_Loop')
        with self.assertRaises(ValueError): select_clip_name(['Crouch_Idle_Loop'],'Idle_Loop')
        with self.assertRaises(ValueError): select_clip_name(['Idle_Loop','Idle_Loop.001'],'Idle_Loop')
    def test_invalid_matrices_rejected(self):
        with self.assertRaises(ValueError): transfer_orientation(np.zeros((3,3)),np.eye(3),np.eye(3),np.eye(3))
        with self.assertRaises(ValueError): rotation_between([float('nan'),0,0],[1,0,0])

if __name__=='__main__':
    result=unittest.main(argv=[__file__], exit=False).result
    if not result.wasSuccessful():
        raise RuntimeError("Retarget math regression failed")
