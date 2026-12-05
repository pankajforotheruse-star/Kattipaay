"""Compare exact same-asset snapshot-only and snapshot-plus-backward-IK runs."""
import json
import math
import pathlib
import sys


def compare(original, baseline, candidate):
    errors = []
    def check(ok, reason):
        if not ok:
            errors.append(reason)
    for name, run in (("snapshot",baseline),("combined",candidate)):
        check(run["eight_way_enabled"] and run["snapshot_blend_enabled"],name+": missing expanded snapshot profile")
        check(run["ticks"]==1890 and run["bone_checks"]==151200,name+": incomplete route")
        check(run["max_penetration_m"]<.012,name+": sole penetration")
    check(not baseline["foot_lock_enabled"],"Snapshot control must exclude IK")
    check(candidate["foot_lock_enabled"] and candidate["foot_lock_profile"]=="backward_smooth_v2","Combined profile must enable qualified backward IK")
    check(candidate["lock_accepted"]>0 and candidate["lock_attempts"]==candidate["lock_accepted"]+candidate["lock_rejected"],"No valid correction coverage")
    check(baseline["states"]==candidate["states"],"State distribution changed")
    check(abs(baseline["peak_speed"]-candidate["peak_speed"])<.001,"Physical speed changed")
    a,b,c=(r["phases"] for r in (original,baseline,candidate))
    check(set(a)==set(b)==set(c) and len(a)==19,"Incomplete or mismatched phases")
    details={}
    for n in sorted(set(a)&set(b)&set(c)):
        x,y,z=a[n],b[n],c[n]
        check(math.dist(y["net_displacement"],z["net_displacement"])<.003,"Physical displacement changed: "+n)
        check(x["settled_ticks"]==y["settled_ticks"]==z["settled_ticks"]==20,"Settled motion changed: "+n)
        check(z["max_local_bone_step_rad"]<=x["max_local_bone_step_rad"]+.15,"Original pose-step gate: "+n)
        check(z["max_local_bone_step_rad"]<=y["max_local_bone_step_rad"]+.15,"Snapshot pose-step regression: "+n)
        check(z["near_floor_samples"]==y["near_floor_samples"],"Pre-IK contact mask changed: "+n)
        if y["near_floor_samples"]>0:
            check(abs(z["same_sample_raw_mean_mps"]-y["mean_toe_drift_mps"])<.02,"Raw pose drift mismatch: "+n)
        if n.startswith("backward_yaw_"):
            check(z["near_floor_samples"]>=20,"Insufficient backward contact: "+n)
            check(z["lock_accepted"]>0,"No backward correction: "+n)
            check(z["mean_toe_drift_mps"]<=.85*y["mean_toe_drift_mps"],"Backward drift must improve >=15%: "+n)
        elif y["near_floor_samples"]>0:
            check(z["mean_toe_drift_mps"]<=1.10*y["mean_toe_drift_mps"],"Non-target gait regressed >10%: "+n)
        if n.startswith(("left_yaw_","right_yaw_","forward_left_yaw_","forward_right_yaw_","back_left_yaw_","back_right_yaw_")):
            threshold=.70 if n.startswith(("left_yaw_","right_yaw_")) else .85
            check(z["near_floor_samples"]>=max(20,x["near_floor_samples"]),"Original contact coverage gate: "+n)
            check(z["mean_toe_drift_mps"]<=threshold*x["mean_toe_drift_mps"],"Original directional drift gate: "+n)
        elif x["near_floor_samples"]>0:
            check(z["mean_toe_drift_mps"]<=1.10*x["mean_toe_drift_mps"],"Original other gait regression: "+n)
        details[n]={"baseline_samples":y["near_floor_samples"],"candidate_samples":z["near_floor_samples"],"baseline_drift_mps":y["mean_toe_drift_mps"],"candidate_drift_mps":z["mean_toe_drift_mps"],"candidate_raw_drift_mps":z["same_sample_raw_mean_mps"],"baseline_pose_step_rad":y["max_local_bone_step_rad"],"candidate_pose_step_rad":z["max_local_bone_step_rad"],"accepted":z["lock_accepted"],"rejected":z["lock_rejected"]}
    return {"status":"pass" if not errors else "rejected","failures":errors,"phases":details,"attempts":candidate["lock_attempts"],"accepted":candidate["lock_accepted"],"rejected":candidate["lock_rejected"]}


def main():
    orig,base,cand,out=map(pathlib.Path,sys.argv[1:])
    runs=[json.loads(p.read_text())["camera_relative_review"] for p in (orig,base,cand)]
    result=compare(*runs)
    out.write_text(json.dumps(result,indent=2,allow_nan=False)+"\n")
    print("COMBINED_MOTION_COMPARISON",json.dumps(result))
    if result["failures"]:
        raise SystemExit("Combined motion rejected: "+"; ".join(result["failures"]))
    print("COMBINED_MOTION_QUALITY: PASS")


if __name__=="__main__":
    main()
