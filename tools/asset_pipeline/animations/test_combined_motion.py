import copy
import unittest
from check_combined_motion import compare


def fixture():
    names=[f"{name}_yaw_{yaw}" for yaw in (0,90) for name in ("forward","backward","right","left","forward_right","back_left","forward_left","back_right","stop")]+["wall_block"]
    phases={}
    for name in names:
        stopped=name.startswith(("stop","wall"))
        phases[name]={"net_displacement":[0.,0.,0.] if stopped else [1.,0.,0.],"settled_ticks":20,"max_local_bone_step_rad":.2,"near_floor_samples":0 if stopped else 50,"mean_toe_drift_mps":0. if stopped else 1.,"same_sample_raw_mean_mps":0. if stopped else 1.,"lock_accepted":0,"lock_rejected":0}
    original={"phases":phases}
    baseline={"phases":copy.deepcopy(phases),"eight_way_enabled":True,"snapshot_blend_enabled":True,"ticks":1890,"bone_checks":151200,"max_penetration_m":0.,"peak_speed":1.65,"states":{"walk":1890},"foot_lock_enabled":False}
    for n,p in baseline["phases"].items():
        if not n.startswith(("forward_yaw_","backward_yaw_","stop","wall")):
            p["mean_toe_drift_mps"]=.5
            p["same_sample_raw_mean_mps"]=.5
    candidate=copy.deepcopy(baseline)
    candidate.update(foot_lock_enabled=True,foot_lock_profile="backward_smooth_v2",lock_attempts=20,lock_accepted=18,lock_rejected=2)
    for n,p in candidate["phases"].items():
        if n.startswith("backward_yaw_"):
            p.update(mean_toe_drift_mps=.3,lock_accepted=9,lock_rejected=1)
    return original,baseline,candidate


class CombinedMotionTests(unittest.TestCase):
    def test_valid_combination(self):
        self.assertEqual(compare(*fixture())["status"],"pass")
    def test_rejects_stop_spike(self):
        a,b,c=fixture()
        c["phases"]["stop_yaw_0"]["max_local_bone_step_rad"]=.56
        self.assertTrue(any("pose-step" in x for x in compare(a,b,c)["failures"]))
    def test_rejects_changed_contact_mask(self):
        a,b,c=fixture()
        c["phases"]["backward_yaw_0"]["near_floor_samples"]=40
        self.assertTrue(any("contact mask" in x for x in compare(a,b,c)["failures"]))
    def test_rejects_forward_regression_and_no_backward_improvement(self):
        a,b,c=fixture()
        c["phases"]["forward_yaw_0"]["mean_toe_drift_mps"]=1.2
        c["phases"]["backward_yaw_0"]["mean_toe_drift_mps"]=.95
        failures=compare(a,b,c)["failures"]
        self.assertTrue(any("Non-target gait" in x for x in failures))
        self.assertTrue(any("Backward drift" in x for x in failures))
    def test_rejects_physics_change(self):
        a,b,c=fixture()
        c["phases"]["left_yaw_0"]["net_displacement"]=[2.,0.,0.]
        self.assertTrue(any("displacement" in x for x in compare(a,b,c)["failures"]))


if __name__=="__main__":
    unittest.main()
