"""Exact physical/flat-pose comparison of the actual live weighted candidate."""
import json
import pathlib
import sys
p=pathlib.Path(sys.argv[1])
a,b=[json.loads((p/f"contact-weighted-{mode}.json").read_text()) for mode in ("reference","candidate")]
assert a["weighted"] is False and b["weighted"] is True
assert not a["failures"] and not b["failures"]
assert set(a["routes"])==set(b["routes"])=={"flat","uphill","downhill","step_up","step_down"}
report={}
for name,old in a["routes"].items():
    new=b["routes"][name]
    assert len(old["physical_trace"])==len(new["physical_trace"])==120
    assert old["physical_trace"]==new["physical_trace"],(name,"physical or authored state diverged")
    assert new["peak_pose_step_rad"]<=old["peak_pose_step_rad"]+.15,(name,"pose continuity")
    if name=="flat":
        assert old["pose_sha"]==new["pose_sha"],"flat pose changed"
        assert new["accepted"]==0 and new["modes"].get("uneven",0)==0
    elif name in ("uphill","downhill"):
        assert new["near_contacts"]>=20 and new["accepted"]>=5,(name,"insufficient real correction coverage")
        assert new["corrected_error"]<=.9*new["raw_error"],(name,"<10% mean contact improvement")
    assert new["corrected_max_penetration"]<=new["raw_max_penetration"]+.0011,name
    report[name]={k:v for k,v in new.items() if k not in ("physical_trace","pose_sha")}
    report[name]["reference_peak_pose_step_rad"]=old["peak_pose_step_rad"]
assert sum(b["routes"][k]["accepted"] for k in ("step_up","step_down"))>0,"curb solver never exercised"
(p/"contact-weighted-comparison.json").write_text(json.dumps(report,indent=2))
print("LIVE_WEIGHTED_PHYSICAL_AND_FLAT_PARITY: PASS",json.dumps(report))
