import unittest
import numpy as np
from author_lateral_gait import trajectory, solve, align, quat, DURATION, SPEED, STANCE, WIDTH
from gait_contact_profile import rotation

class LateralGaitTests(unittest.TestCase):
    def test_support_overlap_and_no_crossing(self):
        p=np.linspace(0,1,1001)
        for direction in [-1,1]:
            a,h=trajectory(p,direction)
            b,k=trajectory(p+.5,direction)
            self.assertTrue(np.all((h<1e-8)|(k<1e-8)))
            self.assertGreater(np.min(WIDTH+a-b),.10)
            self.assertLessEqual(max(h.max(),k.max()),.09)
            np.testing.assert_allclose([a[0],h[0]],[a[-1],h[-1]],atol=1e-8)
    def test_stance_velocity_and_boundary_derivatives(self):
        p=np.linspace(.05,STANCE-.05,51)
        for d in [-1,1]:
            x,h=trajectory(p,d)
            np.testing.assert_allclose(np.diff(x)/np.diff(p)/DURATION,-d*SPEED,atol=1e-8)
            np.testing.assert_array_equal(h,0.)
            eps=1e-6
            for at in [0.,STANCE]:
                x,h=trajectory(np.array([at-eps,at,at+eps]),d)
                self.assertLess(abs((x[2]-x[1])/eps-(x[1]-x[0])/eps),.0001)
    def test_leg_reach_and_rotation(self):
        h=np.array([0.,.78,0.]);a=np.array([.25,.1,0.]);u=l=.4
        k=solve(h,a,u,l,np.array([0.,0.,1.]))
        self.assertAlmostEqual(np.linalg.norm(k-h),u,places=7)
        self.assertAlmostEqual(np.linalg.norm(a-k),l,places=7)
        self.assertGreater(k[2],0)
        with self.assertRaises(ValueError): solve(h,np.array([2.,0.,0.]),u,l,np.array([0.,0.,1.]))
        r=align(np.array([1.,0.,0.]),np.array([0.,0.,1.]))
        np.testing.assert_allclose(r@[1.,0.,0.],[0.,0.,1.],atol=1e-8)
        np.testing.assert_allclose(r.T@r,np.eye(3),atol=1e-8)
        self.assertAlmostEqual(np.linalg.det(r),1.)
        np.testing.assert_allclose(rotation(quat(r)[None,:])[0],r,atol=1e-8)

if __name__=='__main__': unittest.main()
