"""Compare exact live full-speed control/candidate traces and actual soles."""
import json, math, pathlib, sys
def witness_summary(rows):
    assert rows and all(type(r['supported']) is bool for r in rows)
    for r in rows:
        assert all(math.isfinite(r[k]) for k in ('root_offset_m','total_lift_m','residual_lift_m'))
        assert 0<=r['residual_lift_m']<=r['total_lift_m']<=.200001
        assert (len(r['clearances'])==2 if r['supported'] else not r['clearances'])
        assert (len(r['audit_clearances'])==2 if r['supported'] else not r['audit_clearances'])
        assert all(c is None or math.isfinite(c) for c in r['clearances']+r['audit_clearances'])
        assert r['supported'] or r['total_lift_m']==0
    supported=[r for r in rows if r['supported']]
    observed=[r for r in supported if any(c is not None for c in r['clearances'])]
    def grounded(r):
        return any(c is not None and -.012<=c<=.055 for c in r['clearances'])
    def both_grounded(r):
        return len(r['clearances'])==2 and all(c is not None and -.012<=c<=.055 for c in r['clearances'])
    return {'ticks':len(rows),'supported_ticks':len(supported),'observed_ticks':len(observed),
            'coherent_samples':sum(c is not None for r in supported for c in r['clearances']),
            'audit_coherent_samples':sum(c is not None for r in supported for c in r['audit_clearances']),
            'audit_penetration_m':max([0.0]+[-c for r in supported for c in r['audit_clearances'] if c is not None]),
            'contact_ticks':sum(grounded(r) for r in supported),
            'settled_both_contact_ticks':sum(both_grounded(r) for r in rows[-10:]),
            'max_total_lift_m':max(r['total_lift_m'] for r in rows),
            'max_root_step_m':max((abs(x['root_offset_m']-y['root_offset_m']) for x,y in zip(rows,rows[1:])),default=0),
            'max_lift_step_m':max((abs(x['total_lift_m']-y['total_lift_m']) for x,y in zip(rows,rows[1:])),default=0)}
def verify(a,b):
    assert a['candidate'] is False and b['candidate'] is True
    assert len(a['routes'])==len(b['routes'])==16
    failures=[]; summary=[]
    def check(ok,msg):
        if not ok: failures.append(msg)
    for x,y in zip(a['routes'],b['routes']):
        label=('sprint' if y['sprint'] else 'run')+'/'+y['heading']
        check((x['sprint'],x['heading'])==(y['sprint'],y['heading']),label+' route identity')
        check(x['trace']==y['trace'] and len(y['trace'])==80,label+' physical parity')
        check(y['state']==('sprint_' if y['sprint'] else 'run_')+y['heading'],label+' actual clip')
        check(y['measured_frames']==50 and y['near_floor_frames']>=8 and y['near_floor_vertex_pairs']>=60,label+' genuine skin contact coverage')
        check(all(math.isfinite(y[k]) for k in ('mean_vertex_drift_mps','peak_penetration_m','settled_pose_step_rad','max_pose_step_rad')),label+' finite metrics')
        # Running has an aerial interval; compare measured planted vertices
        # rather than forcing the walking contact fraction on a sprint.
        check(0<=y['mean_vertex_drift_mps']<=min(1.50,.50*x['mean_vertex_drift_mps']),label+' >=50% drift reduction and <=1.5m/s')
        check(y['peak_penetration_m']<=.012,label+' <=12mm actual penetration')
        check(y['settled_pose_step_rad']<=.55 and y['max_pose_step_rad']<=.75,label+' bounded pose continuity')
        summary.append({'route':label,'control_drift':x['mean_vertex_drift_mps'],'candidate_drift':y['mean_vertex_drift_mps'],'candidate_penetration':y['peak_penetration_m'],'contact_frames':y['near_floor_frames'],'settled_pose_step_rad':y['settled_pose_step_rad'],'max_pose_step_rad':y['max_pose_step_rad']})
    at,bt=a['transitions'],b['transitions']
    check(at['trace']==bt['trace'] and len(bt['trace'])>=350,'continuous transition physical parity')
    check(bt['air_ticks']>0 and bt['air_ticks']==at['air_ticks'],'actual jump/landing parity')
    check(bt['peak_pose_step_rad']<=.85,'continuous transition pose continuity')
    transition_summary=[]
    previous_candidate=None
    check(len(at['stages'])==len(bt['stages'])==12,'all transition stages')
    for control,stage in zip(at['stages'],bt['stages']):
        label=stage['stage']
        check(label==control['stage'],label+' stage identity')
        check(stage['peak_penetration_m']<=.012,label+' transition sole penetration')
        x,y=witness_summary(control['witnesses']),witness_summary(stage['witnesses'])
        check(x['ticks']==y['ticks'] and x['supported_ticks']==y['supported_ticks'],label+' witness time parity')
        check(y['coherent_samples']==stage['coherent_samples'],label+' original contact readback parity')
        check(y['audit_coherent_samples']>=.90*x['audit_coherent_samples'],label+' clearance witness coverage')
        check(y['audit_penetration_m']<=.012,label+' expanded audit sole penetration')
        check(y['contact_ticks']>0,label+' actual near-floor contact')
        # Provisional per-tick engineering ceiling based on the standing
        # solver's existing 3m/s acquisition rate at 60Hz, not an art signoff.
        check(y['max_lift_step_m']<=.050001,label+' visual lift continuity')
        first=stage['witnesses'][0]
        if previous_candidate is not None:
            check(abs(first['total_lift_m']-previous_candidate['total_lift_m'])<=.050001,label+' interstage lift continuity')
        previous_candidate=stage['witnesses'][-1]
        if label=='crouch_stop':
            check(y['settled_both_contact_ticks']>=8,label+' stationary two-foot contact')
        transition_summary.append({**{k:v for k,v in stage.items() if k!='witnesses'},'quality':y,'reference_quality':x})
    terrain=[]
    check(len(a['terrain'])==len(b['terrain'])==8,'all full-speed terrain routes')
    for x,y in zip(a['terrain'],b['terrain']):
        label=('sprint' if y['sprint'] else 'run')+'/'+y['route']
        check((x['sprint'],x['route'])==(y['sprint'],y['route']) and x['trace']==y['trace'],label+' terrain physical parity')
        check(y['coherent_samples']>=20,label+' independent terrain support coverage')
        check(y['peak_penetration_m']<=.012,label+' <=12mm terrain penetration')
        check(y['peak_pose_step_rad']<=.85,label+' terrain pose continuity')
        q0,q1=witness_summary(x['witnesses']),witness_summary(y['witnesses'])
        check(q0['ticks']==q1['ticks'] and q0['supported_ticks']==q1['supported_ticks'],label+' witness time parity')
        check(q1['coherent_samples']==y['coherent_samples'],label+' original contact readback parity')
        check(q1['audit_coherent_samples']>=.90*q0['audit_coherent_samples'],label+' clearance witness coverage')
        check(q1['audit_penetration_m']<=.012,label+' expanded audit sole penetration')
        check(q1['contact_ticks']>=8,label+' genuine near-floor contact')
        check(q1['max_lift_step_m']<=.050001,label+' visual lift continuity')
        terrain.append({**{k:v for k,v in y.items() if k not in ('trace','witnesses')},'quality':q1,'reference_quality':q0})
    return {'status':'rejected' if failures else 'pass','failures':failures,'routes':summary,'transitions':{**{k:v for k,v in bt.items() if k not in ('trace','stages')},'stages':transition_summary},'terrain':terrain}
if __name__=='__main__':
    a,b,out=map(pathlib.Path,sys.argv[1:])
    report=verify(json.loads(a.read_text()),json.loads(b.read_text()))
    out.write_text(json.dumps(report,indent=2,allow_nan=False))
    print('FULL_SPEED_LIVE_COMPARISON',json.dumps(report))
    if report['failures']: raise SystemExit('Live gait rejected')
    print('FULL_SPEED_LIVE: PASS')
