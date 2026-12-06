class_name AndroidPerformance3D
extends Node
## Opt-in real-runtime sampling on Android/desktop. CSV + JSON under user://.
## No claim of device results until an actual handset runs the scene.
const SAMPLE_SECONDS := 0.5
const MAX_SAMPLES := 3600
var enabled := false
var elapsed := 0.0
var samples: Array[Dictionary] = []
var peak_static_bytes := 0.0
var frame_histogram := PackedInt32Array()
var frame_sample_count := 0
var frame_over_200ms := 0
var max_frame_ms := 0.0
var display_label: Label
var candidate_observed_samples := 0
var candidate_fallback_samples := 0
# One process session can contain several scene instances (replay).
static var qa_session_id := ""
var qa_segment_id := ""
var segment_started_unix := 0.0
var active_phase_seconds: Dictionary = {}
var active_frame_histogram := PackedInt32Array()
var active_frame_count := 0
var active_seconds := 0.0
var active_stalls := 0
var active_max_ms := 0.0
var interrupted_intervals := 0
var interrupted_seconds := 0.0
var prior_tick_us := 0
var prior_active_phase := ""
var last_candidate_status: Dictionary = {}
var snapshot_sequence := 0

func _ready() -> void:
	enabled = bool(ProjectSettings.get_setting("chalk_gaon/3d_profile_enabled", false))
	set_process(enabled)
	if enabled:
		segment_started_unix=Time.get_unix_time_from_system()
		if qa_session_id.is_empty():
			qa_session_id="%s-%s-%s" % [OS.get_process_id(),str(segment_started_unix),Time.get_ticks_usec()]
		qa_segment_id="%s-%s" % [qa_session_id,Time.get_ticks_usec()]
		var layer := CanvasLayer.new()
		layer.name = "PerformanceQA"
		add_child(layer)
		display_label = Label.new()
		display_label.name = "PerformanceReadout"
		display_label.position = Vector2(15, 115)
		display_label.add_theme_font_size_override("font_size", 15)
		display_label.add_theme_color_override("font_color", Color(0.95, 0.91, 0.68))
		display_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(display_label)

func _process(delta: float) -> void:
	if not enabled:
		return
	_record_frame_delta(delta * 1000.0)
	# Measure consecutive live-play wall-clock intervals, not a capped
	# engine delta, paused/menu time or a gap while the app was suspended.
	var phase := _active_phase()
	var now := Time.get_ticks_usec()
	if prior_tick_us>0 and not phase.is_empty() and not prior_active_phase.is_empty():
		_record_live_interval(float(now-prior_tick_us)/1000000.0,prior_active_phase)
	prior_tick_us=now
	prior_active_phase=phase
	elapsed += delta
	if elapsed < SAMPLE_SECONDS:
		return
	elapsed -= SAMPLE_SECONDS
	var fps := maxf(1.0, float(Performance.get_monitor(Performance.TIME_FPS)))
	var frame_ms := 1000.0 / fps
	var draw_calls := float(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var memory_bytes := float(Performance.get_monitor(Performance.MEMORY_STATIC))
	var physics_ms := float(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0
	add_measurement(frame_ms, draw_calls, memory_bytes, physics_ms, false)
	var status := _candidate_status()
	last_candidate_status=status
	if bool(status["requested"]):
		if bool(status["qualified"]):
			candidate_observed_samples+=1
		else:
			candidate_fallback_samples+=1
	if display_label != null:
		var tag := "CANDIDATE" if bool(status["qualified"]) else "FALLBACK / INVALID" if bool(status["requested"]) else "BASELINE"
		display_label.text = "QA %s  |  %d fps  |  %.1f ms  |  %d draws  |  %.0f MB" % [
			tag, roundi(fps), frame_ms, roundi(draw_calls), memory_bytes / 1048576.0]

func add_measurement(frame_ms: float, draw_calls: float, memory_bytes: float, physics_ms: float = 0.0, count_frame: bool = true) -> void:
	if count_frame:
		_record_frame_delta(frame_ms)
	peak_static_bytes = maxf(peak_static_bytes, memory_bytes)
	if samples.size() >= MAX_SAMPLES:
		samples.pop_front()
	samples.append({
		"frame_ms": frame_ms, "draw_calls": draw_calls,
		"memory_bytes": memory_bytes, "physics_ms": physics_ms
	})

func _active_phase() -> String:
	var world := get_parent()
	if not is_instance_valid(world) or not world.has_method("_revalidate_contact_after_reposition"):
		return ""
	if bool(world.get("waiting_for_ready")) or bool(world.get("match_paused")) or float(world.get("phase_banner_seconds"))>0.0:
		return ""
	var phase := str(world.get("phase"))
	if phase not in ["DRAWING","SEARCHING"]:
		return ""
	return "PRACTICE" if bool(world.get("practice_active")) else phase

func _record_live_interval(seconds: float, phase: String) -> void:
	if not is_finite(seconds) or seconds<=0.0 or phase not in ["DRAWING","SEARCHING","PRACTICE"]:
		return
	# Count long gaps explicitly, but never let a background/suspend gap
	# satisfy the sustained active-play duration requirement.
	if seconds>1.0:
		interrupted_intervals+=1
		interrupted_seconds+=seconds
		return
	var ms := seconds*1000.0
	if active_frame_histogram.is_empty():
		active_frame_histogram.resize(401)
	active_frame_histogram[clampi(roundi(ms*2.0),0,400)]+=1
	active_frame_count+=1
	active_seconds+=seconds
	active_phase_seconds[phase]=float(active_phase_seconds.get(phase,0.0))+seconds
	active_max_ms=maxf(active_max_ms,ms)
	if ms>200.0:
		active_stalls+=1

## Histogram records actual frame deltas every frame, with 0.5ms buckets
## (0..200ms). CSV samples remain low-frequency to minimize storage writes.
func _record_frame_delta(frame_ms: float) -> void:
	if frame_histogram.is_empty():
		frame_histogram.resize(401)
	max_frame_ms = maxf(max_frame_ms, frame_ms)
	if frame_ms > 200.0:
		frame_over_200ms += 1
	var bucket := clampi(roundi(frame_ms * 2.0), 0, 400)
	frame_histogram[bucket] += 1
	frame_sample_count += 1

func _frame_percentile(percentile: float) -> float:
	if frame_sample_count == 0:
		return 0.0
	var target := maxi(1, ceili(float(frame_sample_count) * percentile))
	var cumulative := 0
	for i in range(frame_histogram.size()):
		cumulative += frame_histogram[i]
		if cumulative >= target:
			return float(i) * 0.5
	return 200.0

## Build intent is not proof of installation. Read the actual world rig
## when available; isolated performance fixtures remain supported.
func _candidate_status() -> Dictionary:
	var requested := bool(ProjectSettings.get_setting("chalk_gaon/3d_directional_human_candidate",false))
	var flags: Dictionary={}
	for key in ["3d_contact_follow_candidate","3d_terrain_visual_handoff","3d_directional_human_candidate","3d_directional_weighted_contact","3d_directional_grounding_v2","3d_directional_grounding_start","3d_directional_grounding_reset","3d_directional_writing_stance","3d_directional_packaged_asset","3d_directional_full_speed","3d_directional_fast_transition_study","3d_directional_slope_leg_priority_study","3d_directional_jump_arm_study","3d_camera_composition_v2"]:
		flags[key]=bool(ProjectSettings.get_setting("chalk_gaon/"+key,false))
	var world := get_parent()
	var installed := false
	var verified := false
	var active := false
	var digest := ""
	var clip_count := 0
	var full_speed := bool(flags["3d_directional_full_speed"])
	if is_instance_valid(world) and world.has_method("_revalidate_contact_after_reposition"):
		var actor := world.get("walker") as CharacterBody3D
		if is_instance_valid(actor):
			var rig := actor.get_node_or_null("HumanAvatar") as CharacterRig3D
			if rig!=null:
				var model := rig.production_human as DirectionalHumanCandidate3D
				if model!=null:
					installed=model.installed
					verified=model.packaged_asset_verified
					digest=model.packaged_asset_digest if verified else ""
					clip_count=model.driver.clips.size()
					active=model.weighted_contact_enabled and model.grounding_v2_enabled and model.grounding_start_enabled==bool(flags["3d_directional_grounding_start"]) and model.grounding_reset_enabled==bool(flags["3d_directional_grounding_reset"]) and model.writing_stance_enabled==bool(flags["3d_directional_writing_stance"]) and rig.terrain_visual_enabled and bool(world.get("contact_follow_enabled"))
					active=active and model.full_speed_enabled==full_speed and model.driver.full_speed_enabled==full_speed and clip_count==(31 if full_speed else 15)
					active=active and model.driver.fast_transition_study==bool(flags["3d_directional_fast_transition_study"]) and model.slope_leg_priority_study==bool(flags["3d_directional_slope_leg_priority_study"]) and model.jump_arm_study==bool(flags["3d_directional_jump_arm_study"])
					var camera_rig = world.get("camera_rig")
					active=active and is_instance_valid(camera_rig) and bool(camera_rig.get("composition_enabled"))==bool(flags["3d_camera_composition_v2"])
	var expected := DirectionalHumanCandidate3D.FULL_SPEED_SHA256 if full_speed else DirectionalHumanCandidate3D.PACKAGED_SHA256
	var qualified := requested and installed and verified and active and digest==expected
	return {"requested":requested,"installed":installed,"packaged_asset_verified":verified,"all_live_modes":active,"qualified":qualified,"flags":flags,"asset_sha256":digest,"clip_count":clip_count,"profile":("integrated" if bool(flags["3d_directional_jump_arm_study"]) else "full-speed") if full_speed else "candidate" if requested else "baseline"}

func summary() -> Dictionary:
	var frames: Array[float] = []
	var draw_sum := 0.0
	var physics_sum := 0.0
	for row in samples:
		frames.append(float(row["frame_ms"]))
		draw_sum += float(row["draw_calls"])
		physics_sum += float(row["physics_ms"])
	frames.sort()
	var count := frames.size()
	return {
		"schema": "chalk_gaon_3d_perf_v1",
		"platform": OS.get_name(),
		"qa_build_revision": str(ProjectSettings.get_setting("chalk_gaon/3d_qa_build_revision","")),
		"qa_quality": str(ProjectSettings.get_setting("chalk_gaon/3d_quality_tier","balanced")),
		"qa_candidate": _candidate_status(),
		"candidate_observed_samples": candidate_observed_samples,
		"candidate_fallback_samples": candidate_fallback_samples,
		"qa_session_id": qa_session_id if enabled else "",
		"qa_segment_id": qa_segment_id,
		"snapshot_sequence": snapshot_sequence,
		"segment_started_unix": segment_started_unix,
		"snapshot_unix": Time.get_unix_time_from_system(),
		"active_seconds": active_seconds,
		"active_phase_seconds": active_phase_seconds.duplicate(),
		"active_frame_count": active_frame_count,
		"active_frame_histogram_0_5ms": Array(active_frame_histogram),
		"active_frame_over_200ms": active_stalls,
		"active_max_frame_ms": active_max_ms,
		"interrupted_intervals": interrupted_intervals,
		"interrupted_seconds": interrupted_seconds,
		"sample_count": count,
		"frame_p50_ms": _frame_percentile(0.50),
		"frame_p95_ms": _frame_percentile(0.95),
		"frame_p99_ms": _frame_percentile(0.99),
		"frame_sample_count": frame_sample_count,
		"frame_over_200ms": frame_over_200ms,
		"max_frame_ms": max_frame_ms,
		"percentile_upper_bucket_ms": 200.0,
		"frame_percentile_source": "per_frame_delta_0.5ms_histogram",
		"mean_draw_calls": draw_sum / float(maxi(count, 1)),
		"mean_physics_ms": physics_sum / float(maxi(count, 1)),
		"peak_static_mb": peak_static_bytes / 1048576.0,
		"device_thermal": "not_available_from_godot_runtime",
		"note": "Frame percentiles use game-loop delta, not GPU presentation timestamps. Confirm with Android GPU tools."
	}

func _percentile(sorted: Array[float], percentile: float) -> float:
	if sorted.is_empty():
		return 0.0
	var index := clampi(ceili(float(sorted.size()) * percentile) - 1, 0, sorted.size() - 1)
	return sorted[index]

func export_report() -> bool:
	if samples.is_empty():
		return false
	var csv := FileAccess.open("user://chalk_gaon_3d_perf.csv", FileAccess.WRITE)
	if csv == null:
		return false
	csv.store_line("sample,frame_ms,draw_calls,memory_bytes,physics_ms")
	for i in range(samples.size()):
		var row := samples[i]
		csv.store_line("%d,%.3f,%.0f,%.0f,%.3f" % [
			i, float(row["frame_ms"]), float(row["draw_calls"]),
			float(row["memory_bytes"]), float(row["physics_ms"])])
	csv.close()
	var file := FileAccess.open("user://chalk_gaon_3d_perf_summary.json", FileAccess.WRITE)
	if file == null:
		return false
	snapshot_sequence+=1
	var report := summary()
	file.store_string(JSON.stringify(report, "  "))
	file.close()
	# Append snapshots rather than summing multiple exports of one scene.
	# Only the explicit QA build writes the persistent session journal.
	if enabled and not str(report["qa_build_revision"]).is_empty() and not qa_segment_id.is_empty():
		var path := "user://chalk_gaon_3d_perf_sessions.jsonl"
		var journal := FileAccess.open(path,FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
		if journal==null:
			return false
		journal.seek_end()
		journal.store_line(JSON.stringify(report))
		journal.close()
	return true
