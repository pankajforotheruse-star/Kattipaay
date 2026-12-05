extends SceneTree
## The actual GameWorld3D CPU controller must climb and descend a real roof.
## This does not merely walk a test capsule along hand-supplied waypoints.
var faults: Array[String] = []
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	var candidate := "--contact-follow-candidate" in OS.get_cmdline_user_args()
	if candidate:
		ProjectSettings.set_setting("chalk_gaon/3d_contact_follow_candidate",true)
	var packed := load("res://scenes/3d/game_world_3d.tscn") as PackedScene
	if packed == null:
		push_error("CPU roof scene missing")
		quit(1)
		return
	var game := packed.instantiate()
	root.add_child(game)
	await physics_frame
	await process_frame
	game.set_process(false)
	game.set_physics_process(false)
	game.phase = "SEARCHING"
	game.searcher = 2
	game.cpu_speed = 4.7
	game.cpu_roof_attempted = true
	if candidate:
		_check(game.contact_follow_enabled,"Actual roof controller uses opt-in shared motor")
		print("CPU_ROOF_CONTACT_FOLLOW: enabled=",game.contact_follow_enabled)
	var base: Marker3D
	for marker in game.get_children():
		if marker is Marker3D and marker.name.begins_with("RampBase_") and marker.global_position.x < 0:
			base = marker
			break
	if base == null:
		faults.append("Player-side ramp base is missing")
	else:
		game.cpu_body.global_position = base.global_position + Vector3(0, 0, 1.3)
		game.cpu_body.velocity = Vector3.ZERO
		if candidate:
			game._revalidate_contact_after_reposition()
		var route_ok: bool = game._assign_physical_roof_route(game.human_nav)
		_check(route_ok, "CPU obtains real rooftop route from nearby ground")
		if route_ok:
			var max_height: float = game.cpu_body.global_position.y
			for frame in range(1600):
				game._physics_process(1.0 / 60.0)
				if candidate:
					_check(not game.cpu_contact_result.is_empty(),"Live rooftop tick uses shared transaction")
					_check(Territory3D.can_enter(2,game.cpu_body.global_position,"SEARCHING",2),"Rooftop candidate respects actual territory")
				max_height = maxf(max_height, game.cpu_body.global_position.y)
				await physics_frame
				if game.cpu_roof_visits >= 1 and game.cpu_roof_return_count >= 1:
					break
			_check(max_height > 3.1, "Actual CPU body physically ascends rooftop")
			_check(game.cpu_roof_visits >= 1, "CPU physically reaches rooftop anchor")
			_check(game.cpu_roof_return_count >= 1, "CPU physically descends via ramp")
			print("CPU_ROOF_MOTION height=%.2f visits=%d returns=%d repaths=%d steps=%d/%d floor=%s wall=%s velocity=%s route=%d/%d goal=%s pos=%s" % [
				max_height, game.cpu_roof_visits, game.cpu_roof_return_count,
				game.cpu_repath_count, game.cpu_step_successes, game.cpu_step_attempts,
				str(game.cpu_body.is_on_floor()), str(game.cpu_body.is_on_wall()), str(game.cpu_body.velocity),
				game.cpu_route_index, game.cpu_path.size(),
				str(game.cpu_path[mini(game.cpu_route_index, game.cpu_path.size() - 1)]), str(game.cpu_body.global_position)])
	if faults.is_empty():
		print("CHALK_GAON_3D_CPU_ROOF_MOTION: PASS")
		quit(0)
	else:
		for issue in faults:
			push_error("CPU_ROOF_MOTION: " + issue)
		quit(1)
func _check(ok: bool, label: String) -> void:
	if not ok:
		faults.append(label)
