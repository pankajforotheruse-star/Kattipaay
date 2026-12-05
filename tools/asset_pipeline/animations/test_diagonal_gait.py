import unittest
import numpy as np
from author_lateral_gait import trajectory, DURATION, SPEED, STANCE

class DiagonalGaitTests(unittest.TestCase):
    def test_all_diagonal_vectors_have_unit_speed_and_overlap(self):
        from author_diagonal_gait import DIRECTIONS, planar_trajectory
        phase=np.linspace(.05,STANCE-.05,51)
        for name,direction in DIRECTIONS.items():
            v=np.asarray(direction)
            self.assertAlmostEqual(np.linalg.norm(v),1.)
            points,height=planar_trajectory(phase,direction)
            np.testing.assert_allclose(np.diff(points,axis=0)/np.diff(phase)[:,None]/DURATION,np.tile(-v*SPEED,(50,1)),atol=1e-8)
            np.testing.assert_array_equal(height,0.)
            p=np.linspace(0,1,1001)
            _,a=planar_trajectory(p,direction)
            _,b=planar_trajectory(p+.5,direction)
            self.assertTrue(np.all((a<1e-8)|(b<1e-8)))
    def test_diagonal_vectors_are_distinct(self):
        from author_diagonal_gait import DIRECTIONS
        self.assertEqual(len(DIRECTIONS),4)
        self.assertEqual({tuple(np.sign(v)) for v in DIRECTIONS.values()},{(-1.,-1.),(-1.,1.),(1.,-1.),(1.,1.)})

if __name__=='__main__': unittest.main()
