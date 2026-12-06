#!/usr/bin/env python3
"""Compare sustained on-device QA sessions, not synthetic or desktop timings."""
import argparse
import json
import math
import re
from pathlib import Path

FLAGS = ("3d_contact_follow_candidate", "3d_terrain_visual_handoff",
         "3d_directional_human_candidate", "3d_directional_weighted_contact",
         "3d_directional_grounding_v2", "3d_directional_grounding_start",
         "3d_directional_grounding_reset", "3d_directional_writing_stance", "3d_directional_packaged_asset")
DIGEST = "912b6e054433fc961f0ca2ff24589914234de55e59db8fccf986834ddcf8ead1"
FULL_SPEED_DIGEST = "d88c7b77e15ec3e9b8a1bbf347cd52bca42315028032e0cee9af3fbb037fce72"
FULL_SPEED_FLAGS = ("3d_directional_full_speed","3d_directional_fast_transition_study","3d_directional_slope_leg_priority_study","3d_camera_composition_v2")
JUMP_FLAG = "3d_directional_jump_arm_study"

def require(ok, message):
    if not ok:
        raise ValueError(message)

def percentile(hist, q):
    target = math.ceil(sum(hist)*q)
    total = 0
    for i, count in enumerate(hist):
        total += count
        if total >= target:
            return i/2
    raise ValueError("empty histogram")

def summarize(rows, last, candidate, minimum=1800):
    require(candidate in (False,True,"full-speed","integrated"),"unknown device profile")
    full_speed = candidate in ("full-speed","integrated")
    integrated = candidate=="integrated"
    expected_profile = candidate if full_speed else "candidate" if candidate else "baseline"
    requested = bool(candidate)
    session = last.get("qa_session_id")
    require(bool(session), "missing live session ID")
    segments = {}
    for row in rows:
        if row.get("qa_session_id") != session:
            continue
        key = row["qa_segment_id"]
        require(bool(key), "missing scene segment ID")
        old = segments.get(key)
        if old is None or row["snapshot_sequence"] > old["snapshot_sequence"]:
            segments[key] = row
        elif row["snapshot_sequence"] == old["snapshot_sequence"]:
            require(row == old, "conflicting duplicate snapshot")
    require(bool(segments), "session journal missing")
    require(segments.get(last["qa_segment_id"]) == last, "last report not in journal")
    hist = [0]*401
    seconds, stalls, interrupted, frames = 0., 0, 0, 0
    phase_seconds = {}
    observed = 0
    intervals = []
    revision, quality = last["qa_build_revision"], last["qa_quality"]
    require(len(revision)==40 and all(c in "0123456789abcdef" for c in revision), "missing exact build revision")
    for row in segments.values():
        require(row["schema"]=="chalk_gaon_3d_perf_v1" and row["platform"]=="Android", "not an Android runtime report")
        require(row["qa_build_revision"]==revision and row["qa_quality"]==quality, "mixed revisions or quality tiers")
        status = row["qa_candidate"]
        require(status["requested"] is requested, "wrong QA profile")
        require(all(status["flags"].get(k) is requested for k in FLAGS), "missing or unexpected QA flags")
        require(all(status["flags"].get(k,False) is full_speed for k in FULL_SPEED_FLAGS), "wrong full-speed profile flags")
        require(status["flags"].get(JUMP_FLAG,False) is integrated,"wrong jump refinement flag")
        if full_speed:
            require(status.get("profile")==expected_profile and status.get("clip_count")==31 and status["flags"].get(JUMP_FLAG) is integrated,"missing exact 31-clip runtime witness")
        if integrated:
            require(status.get("all_live_modes") is True,"integrated runtime modes not witnessed")
        if requested:
            require(status["qualified"] and status["installed"] and status["packaged_asset_verified"] and status["asset_sha256"]==(FULL_SPEED_DIGEST if full_speed else DIGEST), "candidate fallback or wrong asset")
            require(row["candidate_fallback_samples"]==0 and row["candidate_observed_samples"]>0, "missing candidate sampling")
            observed += row["candidate_observed_samples"]
        h = row["active_frame_histogram_0_5ms"]
        require(len(h)==401 and all(type(n) is int and n>=0 for n in h), "invalid active histogram")
        n = row["active_frame_count"]
        require(type(n) is int and sum(h)==n and n>0, "invalid active frame count")
        duration = row["active_seconds"]
        require(math.isfinite(duration) and duration>0 and duration<=n, "invalid active duration")
        stall_count=row["active_frame_over_200ms"]
        gap_count=row["interrupted_intervals"]
        gap_seconds=row["interrupted_seconds"]
        require(type(stall_count) is int and 0<=stall_count<=h[-1],"invalid per-segment stall count")
        require(type(gap_count) is int and gap_count>=0 and math.isfinite(gap_seconds) and gap_seconds>=gap_count,"invalid interruption evidence")
        require(gap_count==0 and gap_seconds==0,"uninterrupted active-play timing required; long gap could conceal a stall")
        represented=sum(i*.0005*count for i,count in enumerate(h))
        tolerance=n*.000251+.001
        require(represented-tolerance<=duration<=represented+tolerance+.8*stall_count,"histogram duration inconsistent with elapsed time")
        phase = row["active_phase_seconds"]
        require(set(phase)<= {"DRAWING","SEARCHING","PRACTICE"} and all(math.isfinite(v) and v>=0 for v in phase.values()), "invalid phase totals")
        require(abs(sum(phase.values())-duration)<.01, "phase duration mismatch")
        start,end = row["segment_started_unix"],row["snapshot_unix"]
        require(math.isfinite(start) and math.isfinite(end) and end>=start and duration<=end-start+1., "invalid wall-clock interval")
        intervals.append((start,end))
        for k,v in phase.items():
            phase_seconds[k]=phase_seconds.get(k,0.)+v
        for i,count in enumerate(h):
            hist[i]+=count
        seconds+=duration
        frames+=n
        stalls+=row["active_frame_over_200ms"]
        interrupted+=row["interrupted_intervals"]
    intervals.sort()
    require(all(b[0]>=a[1]-.5 for a,b in zip(intervals,intervals[1:])), "overlapping scene segments")
    span=intervals[-1][1]-intervals[0][0]
    require(phase_seconds.get("PRACTICE",0)==0, "practice is not eligible for paired performance qualification")
    require(seconds>=minimum, f"need {minimum}s actual match play, got {seconds:.1f}s")
    require(span<=seconds*1.5+60, "excessive inactive time; not sustained")
    require(all(b[0]-a[1]<=120 for a,b in zip(intervals,intervals[1:])), "long break between scenes")
    require(phase_seconds.get("DRAWING",0)>=min(60,minimum/4) and phase_seconds.get("SEARCHING",0)>=min(60,minimum/4), "insufficient actual match activity")
    require(stalls>=0 and stalls<=frames and interrupted==0, "invalid stall or interruption count")
    return {"revision":revision,"quality":quality,"profile":expected_profile,"active_seconds":seconds,"wall_span_seconds":span,"segments":len(segments),"frames":frames,"p50_ms":percentile(hist,.5),"p95_ms":percentile(hist,.95),"p99_ms":percentile(hist,.99),"mean_fps":frames/seconds,"stalls_over_200ms":stalls,"interrupted_intervals":interrupted,"phase_seconds":phase_seconds,"candidate_samples":observed}

def physical_identity(serial, properties):
    props=dict(re.findall(r"^\[([^\]]+)\]: \[([^\]]*)\]$",properties,re.M))
    require(not serial.startswith("emulator-"),"emulator serial is not physical device evidence")
    require(all(props.get(k,"0")!="1" for k in ("ro.kernel.qemu","ro.boot.qemu")),"emulated Android is not physical evidence")
    require(not any(x in (props.get("ro.hardware","")+" "+props.get("ro.product.device","")).lower() for x in ("goldfish","ranchu","generic","vbox")),"emulated/generic Android hardware")
    require("arm64-v8a" in props.get("ro.product.cpu.abilist","").split(","),"ARM64 handset required for these APKs")
    fingerprint,model=props.get("ro.build.fingerprint"),props.get("ro.product.model")
    require(bool(fingerprint) and bool(model),"missing device identity")
    return (serial,fingerprint,model)

def validate_installed_apk(manifest, hash_line, report, candidate):
    package="com.chalkgaon.ghostlines"+(".integratedqa" if candidate=="integrated" else ".fullspeedqa" if candidate=="full-speed" else ".candidateqa" if candidate else "")
    require(manifest["status"]=="signed_manifest_verified_not_device_qualified","APK manifest not signed/verified")
    require(manifest["package"]==package and manifest["revision"]==report["revision"] and manifest["quality"]==report["quality"],"APK manifest identity mismatch")
    if candidate:
        require(manifest["asset_sha256"]==(FULL_SPEED_DIGEST if candidate in ("full-speed","integrated") else DIGEST),"APK manifest asset mismatch")
    if candidate in ("full-speed","integrated"):
        require(manifest.get("profile")==candidate and manifest.get("clip_count")==31 and report.get("profile")==candidate,"wrong 31-clip manifest profile")
        require(manifest.get("jump_arm_study",False) is (candidate=="integrated"),"wrong manifest jump refinement flag")
    parts=hash_line.split()
    require(bool(parts) and re.fullmatch(r"[a-f0-9]{64}",parts[0]) is not None and parts[0]==manifest["apk_sha256"],"installed APK hash mismatch")

def load(folder,candidate,manifest_path):
    folder=Path(folder)
    for name in ("adb-devices.txt","device-properties.txt","gfxinfo.txt","meminfo.txt","thermalservice.txt","battery.txt"):
        require((folder/name).is_file() and (folder/name).stat().st_size>0, f"missing device evidence {name}")
    devices=[line.split()[0] for line in (folder/"adb-devices.txt").read_text().splitlines() if len(line.split())>=2 and line.split()[1]=="device"]
    require(len(devices)==1,"collect with exactly one connected device")
    rows=[json.loads(line) for line in (folder/"chalk_gaon_3d_perf_sessions.jsonl").read_text().splitlines() if line.strip()]
    last=json.loads((folder/"chalk_gaon_3d_perf_summary.json").read_text())
    report=summarize(rows,last,candidate)
    identity=physical_identity(devices[0],(folder/"device-properties.txt").read_text())
    validate_installed_apk(json.loads(Path(manifest_path).read_text()),(folder/"installed-apk-sha256.txt").read_text(),report,candidate)
    return identity,report

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline")
    parser.add_argument("candidate")
    parser.add_argument("--baseline-manifest",required=True)
    parser.add_argument("--candidate-manifest",required=True)
    parser.add_argument("--target-fps",type=int,choices=(30,60),required=True)
    parser.add_argument("--candidate-profile",choices=("candidate","full-speed","integrated"),default="candidate")
    args=parser.parse_args()
    base_device,base=load(args.baseline,False,args.baseline_manifest)
    cand_device,cand=load(args.candidate,True if args.candidate_profile=="candidate" else args.candidate_profile,args.candidate_manifest)
    require(base_device==cand_device,"baseline and candidate must use the same device")
    require(base["revision"]==cand["revision"] and base["quality"]==cand["quality"],"build or quality mismatch")
    budget=1000/args.target_fps
    checks={"baseline_target":base["mean_fps"]>=args.target_fps*.95 and base["p95_ms"]<=budget+.5,
            "candidate_target":cand["mean_fps"]>=args.target_fps*.95 and cand["p95_ms"]<=budget+.5 and cand["p99_ms"]<=2*budget+.5,
            "candidate_p95_regression":cand["p95_ms"]<=base["p95_ms"]+max(2,base["p95_ms"]*.1)}
    report={"baseline":base,"candidate":cand,"target_fps":args.target_fps,"checks":checks,"status":"runtime_timing_pass" if all(checks.values()) else "runtime_timing_fail","remaining_review":"Inspect thermal, memory, GPU presentation, touch and visual evidence manually; this is not release acceptance."}
    print(json.dumps(report,indent=2))
    return 0 if all(checks.values()) else 1

if __name__=="__main__":
    try:
        raise SystemExit(main())
    except (ValueError, KeyError, TypeError, OSError) as exc:
        raise SystemExit(f"DEVICE QA INVALID: {exc}")
