"""Compare two independent opt-in full-speed refinements against the exact
same 31-clip baseline, not just against the old walking library."""
import json, pathlib, sys
from verify_full_speed_live import verify

def flight(rows):
    # Both feet must have independently verified static planes. Unknown
    # support interrupts the measurement; actual physical jumping is excluded.
    longest = current = 0
    for row in rows:
        feet = row['audit_clearances']
        high = row['supported'] and len(feet)==2 and all(c is not None and c>.055 for c in feet)
        current = current+1 if high else 0
        longest=max(longest,current)
    return longest

def stages(report):
    return {r['stage']: r for r in report['transitions']['stages']}

def terrain(report):
    return {(r['route'],r['sprint']): r for r in report['terrain']}

def peak_lift(route):
    return max(w['total_lift_m'] for w in route['witnesses'])

def study(reference, baseline, short, slope):
    assert not baseline['short_fast_blend'] and not baseline['slope_leg_priority']
    assert short['short_fast_blend'] and not short['slope_leg_priority']
    assert slope['slope_leg_priority'] and not slope['short_fast_blend']
    assert verify(reference,baseline)['status']=='pass'
    result={}
    for name, trial in [('short_blend',short),('slope_priority',slope)]:
        full=verify(reference,trial)
        failures=list(full['failures'])
        base_stages, trial_stages=stages(baseline),stages(trial)
        base_terrain, trial_terrain=terrain(baseline),terrain(trial)
        flights={k:[flight(v['witnesses']),flight(trial_stages[k]['witnesses'])]
                 for k,v in base_stages.items()}
        lifts={f'{k[0]}/{"sprint" if k[1] else "run"}':
               [peak_lift(v),peak_lift(trial_terrain[k])] for k,v in base_terrain.items()}
        if name=='short_blend':
            if flights['left'][1]>min(7,flights['left'][0]-2):
                failures.append('left reversal: meaningful reduction of prolonged dual-foot flight')
            for k,(old,new) in flights.items():
                if new>old+2:
                    failures.append(k+': increased dual-foot flight')
        else:
            if lifts['uphill/sprint'][1]>lifts['uphill/sprint'][0]-.020:
                failures.append('uphill sprint: reduce peak root lift by at least 20mm')
            for k,(old,new) in lifts.items():
                if new>old+.010:
                    failures.append(k+': increased peak root lift')
        result[name]={'status':'pass' if not failures else 'rejected','failures':failures,
                      'flight_ticks':flights,'peak_lift_m':lifts,'original_gates':full}
    return result

if __name__=='__main__':
    paths=list(map(pathlib.Path,sys.argv[1:]))
    assert len(paths)==5
    report=study(*(json.loads(p.read_text()) for p in paths[:4]))
    paths[-1].write_text(json.dumps(report,indent=2,allow_nan=False))
    print('FULL_SPEED_REFINEMENT',json.dumps(report))
    if any(v['failures'] for v in report.values()):
        raise SystemExit('One or more optional refinements rejected')
