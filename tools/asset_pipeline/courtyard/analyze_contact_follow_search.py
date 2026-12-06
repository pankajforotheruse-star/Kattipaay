"""Compare committed live CPU search traces; no opponent-location access.

A small paired sample diagnoses regressions, not population-level game balance.
Keep an explicit failed coverage gate if candidate coverage drops materially.
"""
import json
import math
import pathlib
import sys

p = pathlib.Path(sys.argv[1])
def read(name):
    return json.loads((p / name).read_text())

def summarize(rows):
    assert len(rows) >= 60
    assert [r["tick"] for r in rows] == list(range(len(rows)))
    distance = 0.0
    longest_blocked = run = 0
    blocked_ticks = 0
    stalls = []
    first_roof = first_return = None
    for i, r in enumerate(rows):
        if i:
            distance += math.dist(r["cpu"], rows[i-1]["cpu"])
        speed = math.hypot(r["actual"][0], r["actual"][2])
        # Do not count stationary inspection, argument or planned pauses.
        blocked = (r["wall"] and r["has_goal"] and speed < .12
                   and r["hold"] <= 0 and r["argument_delay"] <= 0)
        if blocked:
            run += 1
            blocked_ticks += 1
            if run == 30:
                stalls.append({k:r[k] for k in ("tick","left","cpu","goal","route_index","route_size","stuck_timer","velocity","step_attempts","roof_visits","roof_returns")})
        else:
            run = 0
        longest_blocked = max(longest_blocked, run)
        if r["roof_visits"] and first_roof is None:
            first_roof = r["tick"]
        if r["roof_returns"] and first_return is None:
            first_return = r["tick"]
    last = rows[-1]
    return {"ticks":len(rows),"distance_m":distance,
            "cells":last["cells"],"inspections":last["inspections"],
            "roof_tick":first_roof,"return_tick":first_return,
            "blocked_ticks":blocked_ticks,"longest_blocked_ticks":longest_blocked,
            "stalls":stalls[:10],"repaths":last["repaths"],
            "step_attempts":last["step_attempts"]-rows[0]["step_attempts"],
            "step_successes":last["step_successes"]-rows[0]["step_successes"],
            "local_bypasses":last.get("local_bypasses",0)-rows[0].get("local_bypasses",0),
            "bypass_profiles":[r["local_bypass_profile"] for r in rows if "local_bypass_profile" in r],
            "last_route_index":last["route_index"],"last_route_size":last["route_size"]}

a,b=(read(f"contact-search-{m}.json") for m in ("legacy","candidate"))
assert a["candidate"] is False and b["candidate"] is True
assert set(a["traces"]) == set(b["traces"]) and len(a["traces"]) == 3
matches=[{str(r["seed"]):r for r in read(f"contact-search-match-{m}.json")["matches"]} for m in ("legacy","candidate")]
assert set(matches[0]) == set(matches[1]) == set(a["traces"])
pairs={}
for seed in sorted(a["traces"]):
    old,new=(m[seed] for m in matches)
    for k in ("seed","difficulty","profile","cpu_draw_target"):
        assert old[k]==new[k],(seed,k)
    left,right=a["traces"][seed],b["traces"][seed]
    first_difference=None
    for l,r in zip(left,right):
        if math.dist(l["cpu"],r["cpu"])>.05 or l["route_index"]!=r["route_index"]:
            first_difference={"tick":l["tick"],"legacy":l,"candidate":r}
            break
    pairs[seed]={"legacy":summarize(left),"candidate":summarize(right),"first_difference":first_difference,
                 "legacy_match":old,"candidate_match":new}
totals={mode:{k:sum(v[mode][k] for v in pairs.values()) for k in ("cells","inspections","distance_m","blocked_ticks")} for mode in ("legacy","candidate")}
# Compare real collision-resolution sections (human and CPU), not
# artificial FPS from --fixed-fps. The measurements include territory
# checks and CPU cell bookkeeping, exclude navigation planning/animation.
def percentile(values, fraction):
    ordered=sorted(values)
    return ordered[max(0,math.ceil(len(ordered)*fraction)-1)]

def timing_summary(samples):
    assert len(samples)>5000, "missing full-clock transaction timing"
    seq=[r[0] for r in samples]
    assert all(y>x for x,y in zip(seq,seq[1:])), "duplicate/out-of-order timing samples"
    assert all(r[3]>=0 and r[4]>=0 for r in samples)
    def stats(values):
        return {"samples":len(values),"p50_us":percentile(values,.50),
                "p95_us":percentile(values,.95),"p99_us":percentile(values,.99),
                "max_us":max(values)}
    return {"human":stats([r[3] for r in samples]),
            "cpu":stats([r[4] for r in samples]),
            "combined":stats([r[3]+r[4] for r in samples])}

timings={}
for mode,data in (("legacy",a),("candidate",b)):
    samples=data["resolution_samples"]
    assert set(samples)==set(data["traces"])
    timings[mode]={seed:timing_summary(rows) for seed,rows in samples.items()}
    for seed,summary in timings[mode].items():
        print("CONTACT_RESOLUTION_PROFILE:",mode,seed,json.dumps(summary))
report={"pairs":pairs,"totals":totals,"resolution_timing":timings}
(p/"contact-search-analysis.json").write_text(json.dumps(report,indent=2))
for seed,v in pairs.items():
    print("CONTACT_SEARCH_PAIR:",seed,json.dumps({m:v[m] for m in ("legacy","candidate")}))
print("CONTACT_SEARCH_TOTALS:",json.dumps(totals))
# Conservative qualification guard chosen for this movement investigation:
# no sustained new obstruction and no >20% aggregate search coverage loss.
# Inspection count is recorded, not forced equal: visibility/trajectory may
# legitimately differ. All original full-clock and collision gates remain.
assert all(v["candidate"]["longest_blocked_ticks"]<75 for v in pairs.values()),"candidate remains obstructed for 1.25s"
assert totals["candidate"]["cells"]>=.8*totals["legacy"]["cells"],"candidate aggregate coverage regressed by >20%"
print("CONTACT_SEARCH_COVERAGE: PASS")
# Broad diagnostic headroom on this runner, not device FPS certification.
# Use percentiles rather than a single scheduler-sensitive maximum.
for seed,summary in timings["candidate"].items():
    assert summary["combined"]["p95_us"]<4000, (seed,"collision resolution p95 exceeds 4ms")
    assert summary["combined"]["p99_us"]<8000, (seed,"collision resolution p99 exceeds 8ms")
print("CONTACT_RESOLUTION_PROFILE: PASS")
