"""Reject a jump-arm experiment unless the original movement gates,
physical trace, arm dimensions and actual airborne geometry all agree."""
import json, math, pathlib, sys
from verify_full_speed_live import verify

def jump(report):
    return next(s for s in report["transitions"]["stages"] if s["stage"]=="jump")["witnesses"]

def p90(values):
    values=sorted(values)
    return values[math.ceil(.90*len(values))-1]

def study(reference,baseline,trial,matched_refinements=False):
    assert not baseline["jump_arm_study"] and trial["jump_arm_study"]
    for k in ("short_fast_blend","slope_leg_priority"):
        assert baseline[k] is matched_refinements and trial[k] is matched_refinements
    assert verify(reference,baseline)["status"]=="pass"
    full=verify(reference,trial)
    failures=list(full["failures"])
    a,b=jump(baseline),jump(trial)
    assert len(a)==len(b) and len(a)>30
    before=[]; after=[]; upper_before=[]; upper_after=[]; weights=[]
    length_delta=0.0
    for x,y in zip(a,b):
        assert x["supported"]==y["supported"] and x["clip"]==y["clip"]
        old,new=x["jump_arms"],y["jump_arms"]
        assert old["carrying"]==new["carrying"]
        assert len(old["arms"])==len(new["arms"])==2
        assert old["weight"]==0 and 0<=new["weight"]<=1
        weights.append(new["weight"])
        for u,v in zip(old["arms"],new["arms"]):
            assert u["side"]==v["side"]
            for item in (u,v):
                assert all(math.isfinite(item[k]) and 0<=item[k]<=1.00001 for k in ("lateral_reach","upper_lateral","lower_lateral"))
                assert all(math.isfinite(item[k]) and item[k]>.05 for k in ("upper_m","lower_m"))
            length_delta=max(length_delta,abs(u["upper_m"]-v["upper_m"]),abs(u["lower_m"]-v["lower_m"]))
            if not x["supported"] and (u["side"]=="left" or not old["carrying"]):
                before.append(u["lateral_reach"]); after.append(v["lateral_reach"])
                upper_before.append(u["upper_lateral"]); upper_after.append(v["upper_lateral"])
    assert len(before)>=20
    if length_delta>.002: failures.append("arm segment length changed >2mm")
    if p90(before)<.65: failures.append("baseline excessive spread not reproduced; diagnose before changing pose")
    if p90(after)>.80*p90(before): failures.append("airborne free-arm lateral reach reduction <20%")
    if p90(upper_after)>.85*p90(upper_before): failures.append("upper-arm lateral spread reduction <15%")
    if max(weights)<.9 or weights[-1]>.10: failures.append("jump correction did not acquire/release")
    return {"status":"rejected" if failures else "pass","failures":failures,"free_airborne_arm_samples":len(before),"p90_reach":[p90(before),p90(after)],"p90_upper_lateral":[p90(upper_before),p90(upper_after)],"max_length_delta_m":length_delta,"final_weight":weights[-1],"original_gates":full}

if __name__=="__main__":
    import argparse
    parser=argparse.ArgumentParser()
    parser.add_argument("paths",nargs=4,type=pathlib.Path)
    parser.add_argument("--matched-refinements",action="store_true")
    args=parser.parse_args()
    a,b,c,out=args.paths
    report=study(*(json.loads(x.read_text()) for x in (a,b,c)),matched_refinements=args.matched_refinements)
    out.write_text(json.dumps(report,indent=2,allow_nan=False))
    print("FULL_SPEED_JUMP_STUDY",json.dumps(report))
    if report["failures"]: raise SystemExit("Jump arm study rejected")
