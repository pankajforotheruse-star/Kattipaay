extends SceneTree
## Full 40-second drawing budget, fixed seeds and maximum legal targets.
## Preserve the existing 60% physical-throughput gate; report all shortfalls.
func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var ok := true
	ProjectSettings.set_setting("chalk_gaon/solo_drawing_seconds", ChalkMatchRules.DRAW_SECONDS)
	ProjectSettings.set_setting("chalk_gaon/solo_meeting_max_seconds", 15.0)
	for difficulty in range(4):
		ProjectSettings.set_setting("chalk_gaon/3d_match_seed", 290001 + difficulty)
		var state := root.get_node_or_null("GameState")
		if state != null:
			state.set("cpu_difficulty", difficulty)
		var scene := load("res://scenes/3d/game_world_3d.tscn") as PackedScene
		if scene == null:
			push_error("Balance benchmark scene load failed")
			quit(1)
			return
		var game := scene.instantiate()
		root.add_child(game)
		var allowed: Vector2i = ChalkMatchRules.cpu_target_range(difficulty)
		if game.cpu_target < allowed.x or game.cpu_target > allowed.y:
			push_error("Difficulty %d randomized target is outside the owner range" % difficulty)
			ok = false
		# Deliberately test the top of each difficulty range, never a favorable random quota.
		game.cpu_target = allowed.y
		game.cpu_draw_interval = ChalkMatchRules.DRAW_SECONDS / float(game.cpu_target)
		var initial_cycle: float = game._cpu_mark_cycle()
		var original_left: float = game.phase_left
		game.phase_left = 0.05
		if not is_equal_approx(game._cpu_mark_cycle(), initial_cycle):
			push_error("CPU cadence accelerates when time expires")
			ok = false
		game.phase_left = original_left
		if initial_cycle < float(game.CPU_MIN_MARK_CYCLES[difficulty]):
			push_error("CPU cadence violates physical difficulty floor")
			ok = false
		var start_pos: Vector3 = game.cpu_body.global_position
		var travelled := 0.0
		var previous := start_pos
		var frames := 0
		while game.phase == "DRAWING" and frames < 2520:
			await process_frame
			var current: Vector3 = game.cpu_body.global_position
			if game.phase == "DRAWING":
				travelled += previous.distance_to(current)
				previous = current
			frames += 1
		var made: int = game.drawn_cpu_count
		var target: int = game.cpu_target
		print("CPU_BALANCE_3D difficulty=%d target=%d actual=%d expected_by_elapsed=%.1f reach_rate=%.3f displacement_m=%.2f shortfall=%d" % [difficulty, target, made, float(target), float(made) / float(target), travelled, target - made])
		if game.phase == "DRAWING" or travelled < 1.0 or made > target or float(made) < float(target) * 0.60:
			push_error("Difficulty %d: full-clock physical placement gate failed" % difficulty)
			ok = false
		game.queue_free()
		await process_frame
	if ok:
		print("CHALK_GAON_3D_BALANCE_DIAGNOSTIC: PASS (four full-clock maximum-target trials; not a human win-rate certification)")
		quit(0)
	else:
		quit(1)
