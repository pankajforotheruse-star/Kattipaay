extends SceneTree
## Public route topology, exact spawn/ramp access and fixed-tick movement.
var failures: Array[String] = []
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	var m := VillageLocomotion3D.new()
	_check(m.take_jump(true, true), "First press jumps")
	_check(not m.take_jump(true, false) and not m.take_jump(true, true), "Holding jump never bunny-hops on landing")
	_check(not m.take_jump(false, true) and m.take_jump(true, true), "Release/repress permits deliberate jump")
	var v := Vector3.ZERO
	for i in range(60):
		v = VillageLocomotion3D.horizontal_velocity(v, Vector3(5,0,0), true, 1.0/60.0)
	_check(is_equal_approx(v.x, 5.0), "Bounded acceleration converges to walk speed")
	for i in range(20):
		v = VillageLocomotion3D.horizontal_velocity(v, Vector3.ZERO, true, 1.0/60.0)
	_check(v.length() < 0.01, "Released input brakes without drift")
	var air := Vector3(5,0,0)
	for i in range(120):
		air = VillageLocomotion3D.horizontal_velocity(air, Vector3(0,0,5), false, 1.0/60.0)
	_check(air.length() <= 5.001, "Air steering does not increase speed")
	var scene := load("res://scenes/3d/game_world_3d.tscn") as PackedScene
	var game := scene.instantiate()
	root.add_child(game)
	await physics_frame
	await process_frame
	for i in range(2):
		var nav: GroundNavigation3D = game.human_nav if i == 0 else game.cpu_nav
		var multi: MultiLevelNavigation3D = game.human_multilevel if i == 0 else game.cpu_multilevel
		var cx: float = VillagePlan3D.HALF_CENTERS[i]
		var points := VillagePlan3D.landmarks(cx)
		_check(nav.built, "Public ground navigation initialized")
		for j in range(points.size()):
			var path := nav.find_path_near(points[0], points[j], 1)
			_check(not path.is_empty(), "Half %d route %d connected to spawn" % [i,j])
		_check(multi.transitions.size() == 2, "Half %d preserves two validated physical roof routes" % i)
		var space: PhysicsDirectSpaceState3D = game.get_world_3d().direct_space_state
		# The main street should have a straight public corridor between
		# spawn and meeting approach, with collision-free capsule clearance.
		var capsule := CapsuleShape3D.new()
		capsule.height = 1.7
		capsule.radius = 0.36
		for step in range(23):
			var at := Vector3(cx + (1.0 if i == 0 else -1.0) * step, 0.85, 0)
			var q := PhysicsShapeQueryParameters3D.new()
			q.shape = capsule
			q.transform = Transform3D(Basis.IDENTITY,at)
			q.exclude = [game.walker.get_rid(), game.cpu_body.get_rid()]
			_check(space.intersect_shape(q,1).is_empty(), "Half %d street clearance at %d" % [i,step])
	print("VILLAGE_PLAN_QA connected_public_landmarks=14 roofs=4 failures=%d" % failures.size())
	if failures.is_empty():
		print("CHALK_GAON_3D_VILLAGE_PLAN_QA: PASS")
		quit(0)
	else:
		for issue in failures:
			push_error("VILLAGE PLAN QA: " + issue)
		quit(1)
func _check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)
