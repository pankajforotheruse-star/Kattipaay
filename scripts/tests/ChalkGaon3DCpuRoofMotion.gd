extends SceneTree
## The actual GameWorld3D CPU controller must climb and descend a real roof.
## This does not merely walk a test capsule along hand-supplied waypoints.
var faults: Array[String] = []
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	var candidate := "--contact-follow-candidate" in OS.get_cmdline_user_args()
	var normal_route := "--normal-search-start" in OS.get_cmdline_user_args()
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
	game.cpu_speed = 3.6 if normal_route else 4.7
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
		game.cpu_body.global_position = Vector3(-3.5,.85,0) if normal_route else base.global_position + Vector3(0, 0, 1.3)
		game.cpu_body.velocity = Vector3.ZERO
		if candidate:
			game._revalidate_contact_after_reposition()
		var route_ok: bool = game._assign_physical_roof_route(game.human_nav)
		_check(route_ok, "CPU obtains real rooftop route from nearby ground")
		if route_ok:
			var max_height: float = game.cpu_body.global_position.y
			var stationary_ticks := 0
			var max_stationary_ticks := 0
			var diagnostics := 0
			for frame in range(1600):
				var before: Vector3 = game.cpu_body.global_position
				game._physics_process(1.0 / 60.0)
				if candidate:
					_check(not game.cpu_contact_result.is_empty(),"Live rooftop tick uses shared transaction")
					_check(Territory3D.can_enter(2,game.cpu_body.global_position,"SEARCHING",2),"Rooftop candidate respects actual territory")
				max_height = maxf(max_height, game.cpu_body.global_position.y)
				if candidate:
					var body: CharacterBody3D = game.cpu_body
					stationary_ticks=stationary_ticks+1 if body.global_position.distance_to(before)<.005 and body.is_on_wall() else 0
					max_stationary_ticks=maxi(max_stationary_ticks,stationary_ticks)
					if stationary_ticks==30 and diagnostics<5 and game.cpu_route_index<game.cpu_path.size():
						diagnostics+=1
						var goal: Vector3 = game.cpu_path[game.cpu_route_index]
						var direction := Vector3(goal.x-body.global_position.x,0,goal.z-body.global_position.z).normalized()
						var motion: Vector3 = direction*float(game.cpu_speed)/60.0
						var clipped_command: Vector3 = VillageLocomotion3D.horizontal_velocity(body.velocity,direction*float(game.cpu_speed),true,1.0/60.0)/60.0
						var source := KinematicCollision3D.new()
						var obstruction := KinematicCollision3D.new()
						var landing := KinematicCollision3D.new()
						var transform := body.global_transform
						body.test_move(transform,Vector3.DOWN*.04,source,body.safe_margin,false,4)
						body.test_move(transform,motion,obstruction,body.safe_margin,false,4)
						var raised := transform.translated(Vector3.UP*.32)
						var up_blocked := body.test_move(transform,Vector3.UP*.32)
						var forward_blocked := body.test_move(raised,motion)
						body.test_move(raised.translated(motion),Vector3.DOWN*.36,landing,body.safe_margin,false,4)
						var small_landing := KinematicCollision3D.new()
						var small_obstruction := KinematicCollision3D.new()
						body.test_move(transform,clipped_command,small_obstruction,body.safe_margin,false,4)
						body.test_move(raised.translated(clipped_command),Vector3.DOWN*.36,small_landing,body.safe_margin,false,4)
						print("ROOF_SEAM_DIAGNOSTIC: ",JSON.stringify({"frame":frame,"route_index":game.cpu_route_index,"position":str(body.global_position),"goal":str(goal),"source":_contacts(source),"obstruction":_contacts(obstruction),"landing":_contacts(landing),"landing_travel":str(landing.get_travel()),"up_blocked":up_blocked,"forward_blocked":forward_blocked,"small_motion":str(clipped_command),"small_obstruction":_contacts(small_obstruction),"small_landing":_contacts(small_landing),"small_landing_travel":str(small_landing.get_travel()),"small_forward_blocked":body.test_move(raised,clipped_command),"stuck_timer":game.cpu_stuck_seconds}))
				await physics_frame
				if game.cpu_roof_visits >= 1 and game.cpu_roof_return_count >= 1:
					break
			if candidate:
				print("CPU_ROOF_STATIONARY: max_ticks=",max_stationary_ticks," normal_route=",normal_route," repaths=",game.cpu_repath_count)
				if normal_route:
					_check(game.cpu_repath_count==0,"Normal route must physically complete without recovery masking a seam defect")
				_check(max_stationary_ticks<75,"Candidate cannot remain obstructed for 1.25s")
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

func _contacts(collision: KinematicCollision3D) -> Array:
	var contacts: Array = []
	for i in range(collision.get_collision_count()):
		var collider := collision.get_collider(i) as Node
		contacts.append({"name":str(collider.name) if is_instance_valid(collider) else "unknown","rid":str(collision.get_collider_rid(i)),"normal":str(collision.get_normal(i)),"point":str(collision.get_position(i))})
	return contacts
