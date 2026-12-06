"""Compare two independent opt-in full-speed refinements against the exact
same 31-clip baseline, not just against the old walking library."""
import argparse, json, pathlib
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

def study(reference, baseline, trials):
    assert not baseline['short_fast_blend'] and not baseline['slope_leg_priority']
    assert verify(reference,baseline)['status']=='pass'
    result={}
    for name, trial in trials:
        assert trial['short_fast_blend']==(name in ('short_blend','combined'))
        assert trial['slope_leg_priority']==(name in ('slope_priority','combined'))
        full=verify(reference,trial)
        failures=list(full['failures'])
        base_stages, trial_stages=stages(baseline),stages(trial)
        base_terrain, trial_terrain=terrain(baseline),terrain(trial)
        flights={k:[flight(v['witnesses']),flight(trial_stages[k]['witnesses'])]
                 for k,v in base_stages.items()}
        lifts={f'{k[0]}/{"sprint" if k[1] else "run"}':
               [peak_lift(v),peak_lift(trial_terrain[k])] for k,v in base_terrain.items()}
        if name in ('short_blend','combined'):
            if flights['left'][1]>min(7,flights['left'][0]-2):
                failures.append('left reversal: meaningful reduction of prolonged dual-foot flight')
            for k,(old,new) in flights.items():
                if new>old+2:
                    failures.append(k+': increased dual-foot flight')
        if name in ('slope_priority','combined'):
            if lifts['uphill/sprint'][1]>lifts['uphill/sprint'][0]-.020:
                failures.append('uphill sprint: reduce peak root lift by at least 20mm')
            for k,(old,new) in lifts.items():
                if new>old+.010:
                    failures.append(k+': increased peak root lift')
        result[name]={'status':'pass' if not failures else 'rejected','failures':failures,
                      'flight_ticks':flights,'peak_lift_m':lifts,'original_gates':full}
    return result

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('paths',nargs='+',type=pathlib.Path)
    selection=parser.add_mutually_exclusive_group()
    selection.add_argument('--slope-only',action='store_true')
    selection.add_argument('--combined-only',action='store_true')
    parser.add_argument('--combined',type=pathlib.Path)
    args=parser.parse_args()
    paths=args.paths
    assert len(paths)==(4 if args.slope_only or args.combined_only else 5)
    reference, baseline, *inputs=[json.loads(p.read_text()) for p in paths[:-1]]
    names=('combined',) if args.combined_only else ('slope_priority',) if args.slope_only else ('short_blend','slope_priority')
    trials=list(zip(names,inputs))
    if args.combined:
        assert not args.slope_only and not args.combined_only
        trials.append(('combined',json.loads(args.combined.read_text())))
    report=study(reference,baseline,trials)
    paths[-1].write_text(json.dumps(report,indent=2,allow_nan=False))
    print('FULL_SPEED_REFINEMENT',json.dumps(report))
    if any(v['failures'] for v in report.values()):
        raise SystemExit('One or more optional refinements rejected')
