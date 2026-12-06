"""Compare qualified start grounding against a one-shot explicit reset seed."""
import json
import pathlib
import sys
p=pathlib.Path(sys.argv[1])
a,b=[json.loads((p/f"contact-grounding-reset-{m}.json").read_text()) for m in ("start","reset")]
assert a["weighted"] and b["weighted"] and a["grounding_v2"] and b["grounding_v2"] and a["grounding_start"] and b["grounding_start"]
assert not a["grounding_reset"] and b["grounding_reset"]
assert not a["failures"] and not b["failures"]
assert set(a["routes"])==set(b["routes"])=={"flat","uphill","downhill","step_up","step_down"}
report={}
def penetration(samples):
    return max([0.]+[-x for x in samples])
for name,old in a["routes"].items():
    new=b["routes"][name]
    assert old["physical_trace"]==new["physical_trace"],(name,"exact physical/state parity")
    assert new["peak_pose_step_rad"]<=old["peak_pose_step_rad"]+.15,(name,"pose continuity")
    x,y=old["independent_trace"],new["independent_trace"]
    matched=set(x)&set(y)
    assert len(matched)>=.8*len(x) and len(matched)>=40,(name,"movement measurement coverage")
    assert new["independent_support"]["peak_penetration_m"]<=.006,(name,"moving penetration regression")
    evidence={}
    for phase in ("start_frames","stop_frames"):
        old_frames,new_frames=old[phase],new[phase]
        assert len(old_frames)==len(new_frames)==24
        prior=None
        paired_old,paired_new=[],[]
        all_new=[]
        seeds=[]
        for i,(o,n) in enumerate(zip(old_frames,new_frames)):
            assert all(o[k]==n[k] for k in ("position","velocity","supported","state")),(name,phase,"physics diverged")
            assert 0.<=n["lift"]<=.1001
            if n["seed"]:
                seeds.append(i)
                assert phase=="start_frames" and i<3 and n["supported"] and n["state"]=="idle",(name,"seed outside reposition boundary")
            elif prior is not None and n["supported"] and old_frames[i]["supported"]:
                assert abs(n["lift"]-prior)<=.0501,(name,phase,"normal lift rate exceeded")
            if not n["supported"]:
                assert n["lift"]==0 and not n["seed"]
            prior=n["lift"]
            all_new.extend(n["clearances"].values())
            for side in set(o["clearances"])&set(n["clearances"]):
                before,after=o["clearances"][side],n["clearances"][side]
                assert after>=min(0.,before)-.0011,(name,phase,"new penetration")
                assert after-before<=.1011,(name,phase,"unbounded hover")
                paired_old.append(before)
                paired_new.append(after)
        assert len(seeds)<=1 and (phase!="start_frames" or len(seeds)==1),(name,phase,"one-shot seed coverage")
        assert len(paired_new)>=12 and len(all_new)>=12,(name,phase,"missing support evidence")
        assert penetration(all_new)<=.012,(name,phase,"stationary penetration exceeds 12mm",penetration(all_new))
        if phase=="start_frames" and name in ("uphill","downhill"):
            assert penetration(paired_new)<=.25*penetration(paired_old)+.001,(name,"initial slope residual must reduce by at least 75%")
        evidence[phase]={"paired_samples":len(paired_new),"all_measured":len(all_new),"control_peak_m":penetration(paired_old),"candidate_peak_m":penetration(all_new),"seed_ticks":seeds}
    report[name]={"moving_peak_m":new["independent_support"]["peak_penetration_m"],"matched_samples":len(matched),"transition":evidence}
(p/"contact-grounding-reset-comparison.json").write_text(json.dumps(report,indent=2))
print("LIVE_GROUNDING_RESET_PARITY: PASS",json.dumps(report))
