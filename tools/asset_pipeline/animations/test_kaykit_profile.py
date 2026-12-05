import importlib
import unittest

JOINTS = ['root','hips','spine','chest','head'] + [
    f'{joint}.{side}' for side in ('l','r') for joint in
    ('upperarm','lowerarm','wrist','hand','handslot','upperleg','lowerleg','foot','toes')]

class KayKitProfileTests(unittest.TestCase):
    def setUp(self):
        try:
            self.profile = importlib.import_module('kaykit_profile')
        except ModuleNotFoundError as e:
            self.fail(f'Missing KayKit source profile: {e}')

    def test_exact_anatomical_mapping_excludes_unavailable_joints(self):
        mapped = self.profile.resolve_kaykit(JOINTS)
        self.assertEqual(len(mapped),18)
        self.assertEqual(mapped['leftcalf'],'lowerleg.l')
        self.assertEqual(mapped['righthand'],'wrist.r')
        self.assertEqual(mapped['lefttoe'],'toes.l')
        self.assertNotIn('neck',mapped)
        self.assertNotIn('leftshoulder',mapped)
        self.assertNotIn('upperchest',mapped)
        self.assertNotIn('handslot.l',mapped.values())

    def test_missing_and_duplicate_joint_rejected(self):
        with self.assertRaises(ValueError):
            self.profile.resolve_kaykit([j for j in JOINTS if j!='lowerleg.l'])
        with self.assertRaises(ValueError):
            self.profile.resolve_kaykit(JOINTS+['hips'])

    def test_exact_directional_clip_set(self):
        self.assertEqual(self.profile.CLIPS,('Walking_Backwards','Running_Strafe_Left','Running_Strafe_Right'))

if __name__ == '__main__':
    unittest.main()
