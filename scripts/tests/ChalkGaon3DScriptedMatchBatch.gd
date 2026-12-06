extends SceneTree
## Complete clock-driven 3D match batch with a deterministic *scripted*
## human opponent. Actual CPU drawing, navigation, perception and scoring run.
## NOT a human playtest; full mode uses 40s draw + 15s meet + 2x30s search.
## Godot --fixed-fps 60 runs fixed-delta simulations without realtime pacing.
var failures: Array[String] = []
var match_records: Array[Dictionary] = []
var match_count := 1
var selected_difficulty := 0
var fast_smoke := false
var rendered_acceptance := false
var sprint_match_study := false
var sprint_input_held := false
var jump_match_study := false
var jump_input_held := false
var checked_frames := 0
var captured_phases: Dictionary = {}

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--rounds="):
			match_count = clampi(int(argument.trim_prefix("--rounds=")), 1, 500)
		elif argument.begins_with("--difficulty="):
			selected_difficulty = clampi(int(argument.trim_prefix("--difficulty=")), 0, 3)
		elif argument == "--fast":
			fast_smoke = true
		elif argument == "--rendered-acceptance":
			rendered_acceptance = true
		elif argument == "--sprint-match-study":
			sprint_match_study = true
		elif argument == "--jump-match-study":
			jump_match_study = true
	if (sprint_match_study or jump_match_study) and (not rendered_acceptance or fast_smoke):
		push_error("Sprint match study requires rendered full clocks")
		quit(1)
		return
	if rendered_acceptance:
		if DisplayServer.get_name() == "headless" or fast_smoke:
			push_error("Rendered acceptance requires graphics and full clocks")
			quit(1)
			return
		root.size = Vector2i(960, 540)
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://3d-full-clock-frames"))
	var draw_seconds := 3.0 if fast_smoke else 40.0
	var meeting_seconds := 0.4 if fast_smoke else 15.0
	var search_seconds := 2.0 if fast_smoke else 30.0
	ProjectSettings.set_setting("chalk_gaon/solo_drawing_seconds", draw_seconds)
	ProjectSettings.set_setting("chalk_gaon/solo_meeting_max_seconds", meeting_seconds)
	ProjectSettings.set_setting("chalk_gaon/solo_coin_result_hold_seconds", 0.2 if fast_smoke else 2.0)
	ProjectSettings.set_setting("chalk_gaon/solo_search_phase_seconds", search_seconds)
	ProjectSettings.set_setting("chalk_gaon/solo_winner_hold_seconds", 0.5)
	ProjectSettings.set_setting("chalk_gaon/solo_cheating_enabled", false)
	ProjectSettings.set_setting("chalk_gaon/3d_benchmark_no_decor", not rendered_acceptance)
	ProjectSettings.set_setting("chalk_gaon/3d_session_kind", "scripted_benchmark")
	var state := root.get_node_or_null("GameState")
	if state == null:
		push_error("Scripted benchmark missing GameState autoload")
		quit(1)
		return
	for match_index in range(match_count):
		state.set("cpu_difficulty", selected_difficulty)
		var seed := 290001 + selected_difficulty * 10000 + match_index
		# Seed before _ready(), including initial CPU target and navigation.
		ProjectSettings.set_setting("chalk_gaon/3d_match_seed", seed)
		var scene := load("res://scenes/3d/game_world_3d.tscn") as PackedScene
		var game := scene.instantiate()
		root.add_child(game)
		game.result_scene_exit_enabled = false
		await physics_frame
		await process_frame
		if rendered_acceptance:
			for i in range(120):
				if game.navigation_ready:
					break
				await process_frame
			if game.waiting_for_ready:
				game._start_ready_match()
			if game.waiting_for_ready:
				push_error("Rendered acceptance could not start match")
				quit(1)
				return
		var allowed := ChalkMatchRules.cpu_target_range(selected_difficulty)
		if game.match_seed != seed or not (allowed.x <= game.cpu_target and game.cpu_target <= allowed.y):
			failures.append("Initial match seed or target is invalid")
		var frame := 0
		var last_mark_frame := -100
		var last_strike_frame := -100
		var scripted_marks := 0
		var attempted_marks := 0
		var attempted_strikes := 0
		var starting_cycle: float = game._cpu_mark_cycle()
		captured_phases.clear()
		var profile := match_index % 3
		var mark_interval: int = int([72, 52, 36][profile]) if not fast_smoke else 24
		var frame_limit := int((draw_seconds + meeting_seconds + search_seconds * 2.0 + 5.0) * 60.0)
		while game.phase != "RESULT" and frame < frame_limit:
			frame += 1
			if game.phase == "DRAWING":
				# Alternate relocation and writing; do not grant the scripted human remote or walking marks.
				var since_mark := frame - last_mark_frame
				game.mobile_move = Vector2.ZERO if since_mark >= mark_interval - 20 else _movement(frame, profile)
				if since_mark >= mark_interval:
					last_mark_frame = frame
					attempted_marks += 1
					if _scripted_surface_mark(game, scripted_marks):
						scripted_marks += 1
			elif game.phase == "MEETING":
				game.mobile_move = Vector2.ZERO
				game.coin_call = 0
			elif game.phase == "SEARCHING":
				if game.searcher == 1:
					game.mobile_move = _movement(frame + 120, profile)
					if frame - last_strike_frame >= 15:
						game.find_interact_requested = true
						last_strike_frame = frame
						attempted_strikes += 1
				else:
					game.mobile_move = Vector2.ZERO
			if sprint_match_study:
				# Use the actual keyboard sprint input in legal searching
				# time, with normal movement/collision and no teleport.
				# Preserve the existing scripted drawing and scoring.
				var sprint_requested: bool=game.phase=="SEARCHING" and game.searcher==1 and game.phase_banner_seconds<=0.0 and game.mobile_move.length_squared()>.05 and frame%240<120
				if sprint_requested:
					game.mobile_move=game.mobile_move.normalized()
				_set_study_sprint(sprint_requested)
			if jump_match_study:
				# Real Space input during legal search, outside sprint interval.
				# The production motor decides whether contact authorizes takeoff.
				var jump_requested: bool = game.phase=="SEARCHING" and game.searcher==1 and game.phase_banner_seconds<=0.0 and frame%240>=150 and frame%240<155
				_set_study_jump(jump_requested)
			await process_frame
			if rendered_acceptance:
				if not _validate_rendered_frame(game):
					failures.append("Invalid rendered transform at frame %d phase %s" % [frame, game.phase])
					break
				var phase_key := str(game.phase) + ("_%d" % game.search_number if game.phase == "SEARCHING" else "")
				# Keep phase-entry proof, and also capture real play after the
				# transition tint/banner has cleared. Earlier first-frame
				# screenshots alone obscured the search presentation.
				var settled_key := phase_key+"_PLAY"
				if game.phase in ["DRAWING","SEARCHING"] and game.phase_banner_seconds<=0.0:
					var phase_total: float=game.configured_draw_seconds if game.phase=="DRAWING" else game.configured_search_seconds
					if game.phase_left<=phase_total-3.0 and not captured_phases.has(settled_key):
						captured_phases[settled_key]=true
						await RenderingServer.frame_post_draw
						var play_image := root.get_texture().get_image()
						if play_image==null or play_image.is_empty() or play_image.save_png("res://3d-full-clock-frames/%d_%s.png" % [match_index,settled_key])!=OK:
							failures.append("Unable to capture settled play "+settled_key)
				if not captured_phases.has(phase_key):
					captured_phases[phase_key] = true
					await RenderingServer.frame_post_draw
					var image := root.get_texture().get_image()
					if image == null or image.is_empty() or image.save_png("res://3d-full-clock-frames/%d_%s.png" % [match_index, phase_key]) != OK:
						failures.append("Unable to capture " + phase_key)
		game.mobile_move = Vector2.ZERO
		if sprint_match_study:
			_set_study_sprint(false)
		if jump_match_study:
			_set_study_jump(false)
		if rendered_acceptance:
			for required in ["DRAWING", "MEETING", "COIN_RESULT", "SEARCHING_1", "SEARCHING_2", "RESULT", "DRAWING_PLAY", "SEARCHING_1_PLAY", "SEARCHING_2_PLAY"]:
				if not captured_phases.has(required):
					failures.append("Rendered phase missing: " + required)
			if game.phase == "RESULT" and (not game.result_panel.visible or game.phase_hud.visible or game.action_panel.visible or game.aiming_reticle.visible):
				failures.append("Results overlay retains gameplay HUD")
			if attempted_marks == 0 or scripted_marks == 0:
				failures.append("Full-clock scenario did not exercise human chalk")
		if game.phase != "RESULT":
			failures.append("Difficulty %d match %d timed out in phase %s" % [selected_difficulty, match_index, game.phase])
		else:
			var metrics: Dictionary = game.acceptance_metrics()
			match_records.append({
				"schema": "chalk_gaon_3d_match_v1",
				"session_kind": "scripted_benchmark",
				"difficulty": selected_difficulty,
				"result": game.result,
				"cpu_inspections": metrics["cpu_strikes_and_inspections"],
				"cpu_search_cells": metrics["cpu_search_cells"],
				"human_marks": metrics["human_marks"],
				"cpu_marks": metrics["cpu_marks"],
				"cpu_draw_target": metrics["cpu_draw_target"],
				"cpu_draw_shortfall": metrics["cpu_draw_shortfall"],
				"cpu_draw_failures": metrics["cpu_draw_failures"],
				"cpu_draw_site_replans": metrics["cpu_draw_site_replans"],
				"cpu_roof_visits": metrics["cpu_roof_visits"],
				"human_survivors": metrics["human_survivors"],
				"cpu_survivors": metrics["cpu_survivors"],
				"seed": seed,
				"profile": profile,
				"scripted_mark_attempts": attempted_marks,
				"scripted_marks_accepted": scripted_marks,
				"scripted_strike_attempts": attempted_strikes,
				"cpu_mark_cycle_seconds": starting_cycle
			})
		# The simulated fixed-FPS clock and the audio server's real clock differ.
		# Retain weak references only, then let the mixer release its playback.
		var audio_refs: Dictionary = {}
		if rendered_acceptance and is_instance_valid(game.soundscape):
			var sources: Array[Node] = game.soundscape.find_children("*", "AudioStreamPlayer3D", true, false)
			sources.append_array(game.soundscape.find_children("*", "AudioStreamPlayer", true, false))
			for source in sources:
				if source.stream != null:
					audio_refs[str(source.name) + "/clip"] = weakref(source.stream)
				if source.has_stream_playback():
					audio_refs[str(source.name) + "/playback"] = weakref(source.get_stream_playback())
		game.queue_free()
		await process_frame
		await process_frame
		if rendered_acceptance:
			var audio_deadline := Time.get_ticks_msec() + 350
			while Time.get_ticks_msec() < audio_deadline:
				await process_frame
			var retained: Array[String] = []
			for key in audio_refs:
				var reference := audio_refs[key] as WeakRef
				if reference.get_ref() != null:
					retained.append(key)
			print("FULL_MATCH_AUDIO_RELEASE retained=", retained)
			if not retained.is_empty():
				failures.append("Audio resources retained after wall-clock teardown: " + str(retained))
		if (match_index + 1) % 10 == 0 or match_index + 1 == match_count:
			print("SCRIPTED_3D_PROGRESS difficulty=%d completed=%d/%d" % [selected_difficulty, match_index + 1, match_count])
	var summary := MatchAnalytics3D.analyze(match_records, selected_difficulty, "scripted_benchmark")
	var human_total := 0
	var cpu_total := 0
	var attempts := 0
	var accepted := 0
	var strikes := 0
	for record in match_records:
		human_total += int(record["human_marks"])
		cpu_total += int(record["cpu_marks"])
		attempts += int(record["scripted_mark_attempts"])
		accepted += int(record["scripted_marks_accepted"])
		strikes += int(record["scripted_strike_attempts"])
	print("SCRIPTED_3D_THROUGHPUT difficulty=%d human_marks=%d cpu_marks=%d attempted_marks=%d accepted_marks=%d strike_attempts=%d" % [selected_difficulty, human_total, cpu_total, attempts, accepted, strikes])
	var report := FileAccess.open("user://chalk_gaon_3d_scripted_balance_%d.json" % selected_difficulty, FileAccess.WRITE)
	if report != null:
		report.store_string(JSON.stringify({
			"study": "scripted_physical_3d_matches_not_human_playtests",
			"full_clock": not fast_smoke, "rendered_acceptance": rendered_acceptance, "checked_frames": checked_frames, "summary": summary, "matches": match_records
		}, "  "))
		report.close()
	print("SCRIPTED_3D_BALANCE difficulty=%d matches=%d human_wins=%d cpu_wins=%d draws=%d mean_search_cells=%.2f mean_cpu_inspections=%.2f mean_draw_shortfall=%.2f" % [
		selected_difficulty, summary["matches"], summary["human_wins"],
		summary["cpu_wins"], summary["draws"], summary["mean_cpu_search_cells"],
		summary["mean_cpu_inspections"], summary["mean_cpu_draw_shortfall"]])
	if failures.is_empty() and int(summary["matches"]) == match_count:
		if rendered_acceptance:
			print("CHALK_GAON_3D_FULL_CLOCK_RENDERED: PASS checked_frames=%d" % checked_frames)
		print("CHALK_GAON_3D_SCRIPTED_MATCH_BATCH: PASS")
		quit(0)
	else:
		for failure in failures:
			push_error("SCRIPTED_3D_MATCH: " + failure)
		quit(1)

func _set_study_sprint(held: bool) -> void:
	if held==sprint_input_held:
		return
	sprint_input_held=held
	var event := InputEventKey.new()
	event.keycode=KEY_SHIFT
	event.physical_keycode=KEY_SHIFT
	event.pressed=held
	Input.parse_input_event(event)

func _set_study_jump(held: bool) -> void:
	if held==jump_input_held:
		return
	jump_input_held=held
	var event := InputEventKey.new()
	event.keycode=KEY_SPACE
	event.physical_keycode=KEY_SPACE
	event.pressed=held
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	if Input.is_key_pressed(KEY_SPACE)!=held:
		failures.append("Jump study input delivery mismatch")

func _movement(frame: int, profile: int) -> Vector2:
	var segment: int = (frame / int([105, 75, 55][profile])) % 4
	match segment:
		0: return Vector2(0.6, 0.65)
		1: return Vector2(-0.8, 0.25)
		2: return Vector2(0.2, -0.8)
		_: return Vector2(0.9, -0.25)

func _scripted_surface_mark(game: Node3D, mark_index: int) -> bool:
	var eye: Vector3 = game.walker.global_position + Vector3.UP * ChalkMatchRules.EYE_OFFSET_METRES
	var offset := Vector3(-0.15 + float(mark_index % 3) * 0.15, -2.3, -0.48)
	var query := PhysicsRayQueryParameters3D.create(eye, eye + offset)
	query.exclude = [game.walker.get_rid()]
	var hit := game.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return false
	var surface := hit.get("collider") as CollisionObject3D
	if surface == null or not surface.is_in_group("graybox_surfaces"):
		return false
	var point: Vector3 = hit["position"]
	var normal: Vector3 = hit["normal"]
	if not DrawController3D.chalk_contact_reject_reason(hit, 1, game.walker, ChalkMatchRules.DRAW_REACH_METRES, game.get_world_3d().direct_space_state).is_empty():
		return false
	var second_origin := point + Vector3(0.14, 0.0, 0.0) + normal * 0.35
	var second_query := PhysicsRayQueryParameters3D.create(second_origin, second_origin - normal * 0.7)
	var second_hit := game.get_world_3d().direct_space_state.intersect_ray(second_query)
	if second_hit.is_empty() or second_hit.get("collider") != surface:
		return false
	if not DrawController3D.chalk_contact_reject_reason(second_hit, 1, game.walker, ChalkMatchRules.DRAW_REACH_METRES, game.get_world_3d().direct_space_state).is_empty():
		return false
	var stroke := ChalkStroke3D.new()
	stroke.stroke_id = 500000 + mark_index
	stroke.surface_id = str(surface.get_path())
	surface.add_child(stroke)
	stroke.add_surface_point(point, normal)
	stroke.add_surface_point(second_hit["position"], second_hit["normal"])
	game._human_stroke_created(stroke)
	return true

func _validate_rendered_frame(game: Node3D) -> bool:
	checked_frames += 1
	for actor in [game.walker, game.cpu_body]:
		if not actor.global_transform.is_finite() or not actor.velocity.is_finite():
			return false
		var rig := actor.get_node_or_null("HumanAvatar" if actor == game.walker else "CpuAvatar") as CharacterRig3D
		if rig == null:
			return false
		var model: ProductionHuman3D = rig.production_human if actor == game.walker else rig.production_robot
		if model == null or not model.installed or not model.global_transform.is_finite():
			return false
		for i in range(model.skeleton.get_bone_count()):
			var pose := model.skeleton.get_bone_global_pose(i)
			var rotation := model.skeleton.get_bone_pose_rotation(i)
			if not pose.is_finite() or absf(pose.basis.determinant()) < 0.000000000001 or not rotation.is_finite() or not rotation.is_normalized():
				return false
	return game.camera.global_transform.is_finite()
