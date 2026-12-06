"""Independent V2 vs stationary-grounding candidate; preserve prior V1/V2 gate."""
import json
import pathlib
import sys
p=pathlib.Path(sys.argv[1])
a,b=[json.loads((p/f"contact-grounding-start-{m}.json").read_text()) for m in ("v2","start")]
assert a["weighted"] and b["weighted"] and a["grounding_v2"] and b["grounding_v2"]
assert not a["grounding_start"] and b["grounding_start"]
assert not a["failures"] and not b["failures"]
assert set(a["routes"])==set(b["routes"])=={"flat","uphill","downhill","step_up","step_down"}
report={}
def peak(values):
    return max(0.,-min(values)) if values else 0.
for name,old in a["routes"].items():
    new=b["routes"][name]
    assert old["physical_trace"]==new["physical_trace"],(name,"exact physical/state parity")
    assert new["peak_pose_step_rad"]<=old["peak_pose_step_rad"]+.15,(name,"pose continuity")
    x,y=old["independent_trace"],new["independent_trace"]
    matched=set(x)&set(y)
    assert len(matched)>=.8*len(x) and len(matched)>=40,(name,"measurement coverage")
    old_peak=old["independent_support"]["peak_penetration_m"]
    new_peak=new["independent_support"]["peak_penetration_m"]
    assert new_peak<=old_peak+.0011,(name,"route penetration regression",old_peak,new_peak)
    if name in ("uphill","downhill"):
        assert new_peak<=.65*old_peak+.001,(name,"slope-start peak needs 35% reduction",old_peak,new_peak)
    evidence={}
    for phase in ("start_frames","stop_frames"):
        old_frames,new_frames=old[phase],new[phase]
        assert len(old_frames)==len(new_frames)==24
        matched_clearances=[]
        prior=0. if phase=="start_frames" else None
        for o,n in zip(old_frames,new_frames):
            assert all(o[k]==n[k] for k in ("position","velocity","supported","state")),(name,phase,"physics diverged")
            assert 0.<=n["lift"]<=.1001
            if not n["supported"]:
                assert n["lift"]==0.
            if prior is not None and n["supported"] and o["supported"]:
                assert abs(n["lift"]-prior)<=.0501,(name,phase,"lift step exceeds rate")
            prior=n["lift"]
            for side in set(o["clearances"])&set(n["clearances"]):
                # Root correction may intentionally lift a free shoe, but not
                # by more than the independently bounded visual root offset.
                before,after=o["clearances"][side],n["clearances"][side]
                assert after>=min(0.,before)-.0011,(name,phase,"new penetration")
                assert after-before<=.1011,(name,phase,"unbounded hover")
                matched_clearances.append(after)
        assert matched_clearances,(name,phase,"no independent support evidence")
        evidence[phase]={"paired_samples":len(matched_clearances),"peak_penetration_m":peak(matched_clearances),"end_lift_m":new_frames[-1]["lift"]}
    report[name]={"v2_peak_m":old_peak,"start_candidate_peak_m":new_peak,"matched_route_samples":len(matched),"transition":evidence}
(p/"contact-grounding-start-comparison.json").write_text(json.dumps(report,indent=2))
print("LIVE_GROUNDING_START_PARITY: PASS",json.dumps(report))
