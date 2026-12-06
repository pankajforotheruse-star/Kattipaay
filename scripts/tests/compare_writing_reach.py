"""Read independent geometry from matched actual rendered writing fixtures."""
import json
import math
from pathlib import Path

CASES = ["floor_left", "floor_right", "floor_far", "wall_low", "wall_mid", "wall_high", "floor_return"]
TICKS = [("before", -1)] + [("contact", i) for i in range(42)] + [("release", i) for i in range(20)]

def load(path, flag):
    report = json.loads(Path(path).read_text())
    assert report["cadence_hz"] == 60 and report["writing_reach_study"] is flag
    assert [c["case"] for c in report["cases"]] == CASES
    result = {}
    for case in report["cases"]:
        rows = case["samples"]
        assert [(s["phase"], s["tick"]) for s in rows] == TICKS
        for row in rows:
            assert all(math.isfinite(row[k]) for k in ("wrist_m", "reach_deficit_m", "arm_length_m", "excess_over_deficit_m", "root_offset_m", "squat_weight", "spine_bend_rad"))
            assert row["wrist_m"] >= 0 and row["reach_deficit_m"] >= 0 and row["arm_length_m"] > 0
            assert len(row["bones"]) == len(row["local_pose_step_rad"]) == 12
            assert all(len(v) == 3 and all(math.isfinite(x) for x in v) for v in [*row["bones"].values(), row["target"], row["actor_world"]])
            assert all(math.isfinite(v) and 0 <= v <= math.pi + .001 for v in row["local_pose_step_rad"].values())
        result[case["case"]] = rows
    return result

def peak(rows):
    return max(v for s in rows[1:] for v in s["local_pose_step_rad"].values())

def main():
    control = load("candidate-writing-pose-control.json", False)
    trial = load("candidate-writing-pose-trace.json", True)
    failures, results = [], []
    def check(ok, label):
        if not ok:
            failures.append(label)
    for name in CASES:
        a, b = control[name], trial[name]
        x, y = a[42], b[42]
        check(x["contact_active"] and y["contact_active"], name + ": settled accepted contact")
        check(x["tip_m"] is not None and y["tip_m"] is not None and x["tip_m"] < .045 and y["tip_m"] < .045 and y["tip_m"] <= x["tip_m"] + .001, name + ": physical chalk tip")
        for u, v in zip(a, b):
            check(math.dist(u["actor_world"], v["actor_world"]) <= .001, name + ": physical actor invariant")
            check(abs(u["arm_length_m"] - v["arm_length_m"]) <= .002, name + ": arm length invariant")
            if u["phase"] == "contact":
                check(u["contact_active"] == v["contact_active"] and math.dist(u["target"], v["target"]) <= .001, name + ": accepted grip target invariant")
        check(y["wrist_m"] <= x["wrist_m"] + .005, name + ": no wrist regression >5mm")
        if name in ("floor_far", "wall_mid"):
            check(x["wrist_m"] >= .05, name + ": control problem reproduced")
            check(y["wrist_m"] <= .75*x["wrist_m"] and y["reach_deficit_m"] <= .75*x["reach_deficit_m"], name + ": at least 25% reach improvement")
        check(y["excess_over_deficit_m"] <= .002, name + ": solver excess <=2mm")
        check(peak(b) <= peak(a) + .15, name + ": no new pose-step regression >.15rad")
        if name.startswith("floor"):
            spine, head, hips = (y["bones"][k] for k in ("spine", "head", "hips"))
            check(y["squat_weight"] >= .99 and head[1]-hips[1] >= .24 and (head[1]-spine[1])/max(.000001,math.dist(head,spine)) >= .40, name + ": actual torso and squat bounds")
        check(b[-1]["squat_weight"] <= .00001, name + ": squat fully released")
        results.append({"case":name,"control_wrist_m":x["wrist_m"],"trial_wrist_m":y["wrist_m"],"control_deficit_m":x["reach_deficit_m"],"trial_deficit_m":y["reach_deficit_m"],"control_peak_step_rad":peak(a),"trial_peak_step_rad":peak(b),"control_tip_m":x["tip_m"],"trial_tip_m":y["tip_m"]})
    output = {"status":"pass" if not failures else "fail","cases":results,"failures":sorted(set(failures))}
    Path("candidate-writing-reach-comparison.json").write_text(json.dumps(output,indent=2,allow_nan=False))
    print(json.dumps(output,indent=2,allow_nan=False))
    if failures:
        raise SystemExit(1)

if __name__ == "__main__":
    main()
