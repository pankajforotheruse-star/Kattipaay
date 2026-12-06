"""Compare exact live full-speed control/candidate traces and actual soles."""
import json, math, pathlib, sys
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
    for stage in bt['stages']:
        check(stage['peak_penetration_m']<=.012,stage['stage']+' transition sole penetration')
    terrain=[]
    check(len(a['terrain'])==len(b['terrain'])==8,'all full-speed terrain routes')
    for x,y in zip(a['terrain'],b['terrain']):
        label=('sprint' if y['sprint'] else 'run')+'/'+y['route']
        check((x['sprint'],x['route'])==(y['sprint'],y['route']) and x['trace']==y['trace'],label+' terrain physical parity')
        check(y['coherent_samples']>=20,label+' independent terrain support coverage')
        check(y['peak_penetration_m']<=.012,label+' <=12mm terrain penetration')
        check(y['peak_pose_step_rad']<=.85,label+' terrain pose continuity')
        terrain.append({k:v for k,v in y.items() if k!='trace'})
    return {'status':'rejected' if failures else 'pass','failures':failures,'routes':summary,'transitions':{k:v for k,v in bt.items() if k!='trace'},'terrain':terrain}
if __name__=='__main__':
    a,b,out=map(pathlib.Path,sys.argv[1:])
    report=verify(json.loads(a.read_text()),json.loads(b.read_text()))
    out.write_text(json.dumps(report,indent=2,allow_nan=False))
    print('FULL_SPEED_LIVE_COMPARISON',json.dumps(report))
    if report['failures']: raise SystemExit('Live gait rejected')
    print('FULL_SPEED_LIVE: PASS')
