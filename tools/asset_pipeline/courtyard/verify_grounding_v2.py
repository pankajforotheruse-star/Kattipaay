"""Compare shared visual lift with qualified v1, not the uncorrected actor."""
import json
import pathlib
import sys
p=pathlib.Path(sys.argv[1])
a,b=[json.loads((p/f"contact-grounding-{m}.json").read_text()) for m in ("v1","v2")]
assert a["weighted"] and b["weighted"] and not a["grounding_v2"] and b["grounding_v2"]
assert not a["failures"] and not b["failures"]
assert set(a["routes"])==set(b["routes"])=={"flat","uphill","downhill","step_up","step_down"}
report={}
for name,old in a["routes"].items():
    new=b["routes"][name]
    assert old["physical_trace"]==new["physical_trace"],(name,"physical or authored state parity")
    assert new["peak_pose_step_rad"]<=old["peak_pose_step_rad"]+.15,(name,"pose continuity")
    x,y=old["independent_trace"],new["independent_trace"]
    matched=set(x)&set(y)
    assert len(matched)>=.8*len(x) and len(matched)>=40,(name,"support coverage",len(matched),len(x))
    old_peak=max(0.,-min(x[k] for k in matched))
    new_peak=max(0.,-min(y[k] for k in matched))
    full_peak=new["independent_support"]["peak_penetration_m"]
    assert full_peak<=old["independent_support"]["peak_penetration_m"]+.0011,(name,"whole route penetration worsened")
    assert new_peak<=.75*old_peak+.001,(name,"matched peak needs 25% reduction",old_peak,new_peak)
    old_pen=sum(max(0.,-x[k]) for k in matched)
    new_pen=sum(max(0.,-y[k]) for k in matched)
    assert new_pen<=.85*old_pen+.001,(name,"matched accumulated penetration needs 15% reduction")
    assert new["grounding_lift"]["frames"]>=5,(name,"no live lift coverage")
    assert new["grounding_lift"]["peak_m"]<=.1001
    assert new["grounding_lift"]["peak_step_m"]<=.1001
    report[name]={"matched_samples":len(matched),"v1_peak_m":old_peak,"v2_peak_m":new_peak,"v1_sum_m":old_pen,"v2_sum_m":new_pen,"v2_full_peak_m":full_peak,"v2_lift":new["grounding_lift"],"v1_p95_us":old["profile_p95_us"],"v2_p95_us":new["profile_p95_us"]}
(p/"contact-grounding-comparison.json").write_text(json.dumps(report,indent=2))
print("LIVE_GROUNDING_V2_PARITY: PASS",json.dumps(report))
