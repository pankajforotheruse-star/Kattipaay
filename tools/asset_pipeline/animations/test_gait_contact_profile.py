import unittest
import numpy as np
from gait_contact_profile import slerp, contact_stats

class ContactProfileTests(unittest.TestCase):
    def test_quaternion_hemisphere_and_midpoint(self):
        q=np.array([[0.,0.,0.,1.],[0.,0.,1.,0.]])
        out=slerp(np.array([0.,1.]),q,np.array([0.,.5,1.]))
        np.testing.assert_allclose(out[1],[0.,0.,2**-.5,2**-.5],atol=1e-8)
        q[1]*=-1
        np.testing.assert_allclose(np.abs(slerp(np.array([0.,1.]),q,np.array([0.,.5,1.]))[1]),np.abs(out[1]),atol=1e-8)
    def test_contact_and_flight_use_segments_not_duplicate_endpoint(self):
        height=np.array([[0.,.1],[0.,.1],[.1,0.],[.1,.1],[0.,.1]])
        toe=np.zeros((5,2,3));toe[:,0,0]=np.arange(5)*.1
        r=contact_stats(height,toe,.1)
        self.assertEqual(r['both_above_contact_fraction'],.25)
        self.assertEqual(r['feet'][0]['contact_fraction'],.5)
        self.assertEqual(r['feet'][0]['contact_pair_count'],1)
        self.assertAlmostEqual(r['feet'][0]['median_velocity_right_up_forward_mps'][0],1.)
        self.assertEqual(r['feet'][0]['contact_runs_normalized'],[[0.,.5]])
    def test_empty_contact_is_not_zero_velocity(self):
        r=contact_stats(np.full((5,2),.2),np.zeros((5,2,3)),.1)
        self.assertEqual(r['both_above_contact_fraction'],1.)
        self.assertIsNone(r['feet'][1]['median_velocity_right_up_forward_mps'])
if __name__=='__main__': unittest.main()
