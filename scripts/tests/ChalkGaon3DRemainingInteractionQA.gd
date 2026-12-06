extends SceneTree
## Dedicated V10/V11/V22/V53 regression using actual physical rays, geometry,
## camera projection, real match cover operations and CharacterBody3D movement.
var problems: Array[String] = []
var rendered := false

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	rendered = DisplayServer.get_name() != "headless"
	ProjectSettings.set_setting("chalk_gaon/3d_test_onboarding", true)
	ProjectSettings.set_setting("chalk_gaon/3d_match_seed", 290013)
	if rendered:
		root.mode = Window.MODE_WINDOWED
		root.size = Vector2i(1280,720)
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://3d-interaction-frames"))
	await _corner_and_corridor()
	await _cover_and_target()
	if problems.is_empty():
		print("CHALK_GAON_3D_REMAINING_INTERACTION_QA: PASS")
		quit(0)
	else:
		for issue in problems:
			push_error("3D REMAINING QA: " + issue)
		quit(1)

func _corner_and_corridor() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var actor := CharacterBody3D.new()
	actor.position = Vector3(-27,0.75,0)
	actor.floor_snap_length = 0.35
	var collider := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.height = 1.7
	capsule.radius = 0.35
	collider.shape = capsule
	actor.add_child(collider)
	var rig := CharacterRig3D.new()
	rig.name = "HumanAvatar"
	actor.add_child(rig)
	world.add_child(actor)
	_surface(world, Vector3(-27,-0.6,0), Vector3(12,1,16))
	# Flush adjacent colliders, followed by a perpendicular outside corner.
	_surface(world, Vector3(-27.9,0.9,-0.48), Vector3(0.8,2,0.2))
	_surface(world, Vector3(-27.4,0.9,-0.68), Vector3(0.2,2,0.6))
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.position = Vector3(-25.8,2.0,1.9)
	camera.look_at(Vector3(-27.4,1,-0.4))
	camera.current = true
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-42,-30,0)
	world.add_child(light)
	var drawer := DrawController3D.new()
	world.add_child(drawer)
	drawer.configure(camera, actor)
	rig.set_carrying_chalk(true)
	await physics_frame
	await physics_frame
	var start := camera.unproject_position(Vector3(-27.52,1.0,-0.38))
	var finish := camera.unproject_position(Vector3(-27.30,1.0,-0.58))
	_check(not drawer._trace(start).is_empty() and not drawer._trace(finish).is_empty(), "V10 both corner faces physically drawable")
	drawer._begin_stroke(start)
	drawer._append_stroke(finish)
	drawer.reset_input()
	_check(drawer.strokes.size() == 1, "V10 one continuous cross-collider corner gesture is one mark")
	if not drawer.strokes.is_empty():
		var stroke := drawer.strokes[0]
		var side := false
		var front := false
		for normal in stroke.local_normals:
			side = side or absf(normal.x) > 0.8
			front = front or absf(normal.z) > 0.8
		_check(side and front, "V10 stroke contains actual samples on both perpendicular faces")
	await _capture("01_corner")
	# Move a real capsule down a 1.05m corridor: wider than 0.70m actor,
	# narrow enough to expose any accidental collider inflation.
	_surface(world, Vector3(-28.0,1.0,3.8), Vector3(0.4,2.2,5.0))
	_surface(world, Vector3(-26.55,1.0,3.8), Vector3(0.4,2.2,5.0))
	actor.global_position = Vector3(-27.275,0.75,1.7)
	actor.velocity = Vector3.ZERO
	for frame in range(100):
		await physics_frame
		actor.velocity = Vector3(0,-0.1,3.0)
		actor.move_and_slide()
		if actor.global_position.z > 5.7:
			break
	_check(actor.global_position.z > 5.5 and absf(actor.global_position.x + 27.275) < 0.1, "V22 real capsule traverses narrow corridor")
	world.queue_free()
	await process_frame

func _cover_and_target() -> void:
	var scene := load("res://scenes/3d/game_world_3d.tscn") as PackedScene
	var game := scene.instantiate()
	root.add_child(game)
	for i in range(8):
		await process_frame
	game._begin_practice()
	_check(game.practice_step == 0 and game.practice_active, "Guided practice starts with movement")
	game.walker.global_position = game.practice_origin + Vector3(1,0,0)
	game._tick_guided_practice()
	_check(game.practice_step == 1, "Real position change advances movement lesson")
	game.set_process(false)
	game.set_physics_process(false)
	# Start outside the original brick, not with the capsule already
	# interpenetrating its volume. Settle the real capsule before drawing.
	game.walker.global_position = Vector3(-25,0.76,.22)
	game.walker.velocity = Vector3.ZERO
	game._revalidate_contact_after_reposition()
	await physics_frame
	for i in range(8):
		game.walker.velocity=Vector3(0,-.2,0)
		game.walker.move_and_slide()
		await physics_frame
	game.walker.velocity=Vector3.ZERO
	_check(DrawController3D.actor_has_writing_support(game.walker),"Guided writer has actual floor support")
	var cover := RigidBody3D.new()
	cover.name = "QABrick"
	cover.freeze = true
	cover.position = Vector3(-25,0.075,-0.5)
	cover.add_to_group("future_movable_props")
	cover.add_to_group("graybox_surfaces")
	_add_shape(cover, Vector3(0.75,0.26,0.55))
	game.add_child(cover)
	var original := cover.global_transform
	await physics_frame
	_check(DrawController3D.actor_has_writing_support(game.walker),"Guided writer stands clear of closed brick")
	# First draw independently of the cover; advance via actual stroke signal.
	game.camera.global_position = Vector3(-25,2.1,2.0)
	game.camera.look_at(Vector3(-25.25,-0.1,0.25))
	game.draw_controller.enabled = true
	game.draw_controller._begin_stroke(game.camera.unproject_position(Vector3(-25.35,-0.1,0.25)))
	game.draw_controller._append_stroke(game.camera.unproject_position(Vector3(-25.15,-0.1,0.25)))
	game.draw_controller.reset_input()
	_check(game.practice_step == 2 and game.practice_lines.size() == 1, "Guided draw step advances only on a real stroke")
	game.practice_cover = cover
	game.camera.global_position = game.walker.global_position + Vector3.UP * ChalkMatchRules.EYE_OFFSET_METRES
	game.camera.look_at(cover.global_position)
	await physics_frame
	await process_frame
	game._request_interact()
	_check(bool(cover.get_meta("cover_lifted", false)) and game.practice_step == 3, "V11 reticle lifts real cover and advances guided lesson")
	await physics_frame
	# Walk into the now-vacant footprint. The original fixture teleported
	# into a closed brick and could not represent a valid writing stance.
	for i in range(14):
		game.walker.velocity=Vector3(0,-.1,-.95)
		game.walker.move_and_slide()
		await physics_frame
	game.walker.velocity=Vector3.ZERO
	_check(absf(game.walker.position.z)<.06 and DrawController3D.actor_has_writing_support(game.walker),"Guided writer physically approaches opened cover")
	game.camera.global_position = Vector3(-25,2.1,2.0)
	game.camera.look_at(Vector3(-25,-0.1,-0.5))
	game.draw_controller.enabled = true
	game.draw_controller._begin_stroke(game.camera.unproject_position(Vector3(-25.12,-0.1,-0.50)))
	game.draw_controller._append_stroke(game.camera.unproject_position(Vector3(-24.88,-0.1,-0.50)))
	game.draw_controller.reset_input()
	_check(game.practice_lines.size() == 2, "V11 actual ray draw beneath lifted cover")
	_check(game.practice_step == 4, "Real concealed mark advances hiding lesson")
	if game.practice_lines.size() >= 2:
		var mark := game.practice_lines[1] as ChalkStroke3D
		_check(game._practice_mark_under_cover(mark), "V11 stroke lies beneath the original physical cover")
		var physics: PhysicsDirectSpaceState3D = game.get_world_3d().direct_space_state
		var eye := Vector3(-25,1.4,-0.5)
		_check(mark.visible_to_eye(eye, physics,3.5), "V11 mark visible when cover lifted")
		# The writer is deliberately close to the brick for physical chalk reach.
		# That stance overlaps its footprint; it must not be forced through the actor.
		_check(not game._can_restore_cover(cover), "V11 blocked footprint rejects restoration")
		game.walker.global_position = Vector3(-25,0.75,0.8)
		await physics_frame
		await physics_frame
		_check(game._can_restore_cover(cover), "V11 clear footprint permits replacing cover")
		game.camera.global_position = game.walker.global_position + Vector3.UP * ChalkMatchRules.EYE_OFFSET_METRES
		game.camera.look_at(cover.global_position)
		await process_frame
		game._request_interact()
		_check(not bool(cover.get_meta("cover_lifted", false)) and cover.global_position.distance_to(original.origin) < 0.02 and game.practice_step == 5, "V11 reticle restores original transform and advances lesson")
		await physics_frame
		await physics_frame
		_check(not mark.visible_to_eye(eye, physics,3.5), "V11 replaced physical cover conceals the mark")
		await _capture("02_concealed_chalk")
	# Aim at the actual practice target and use the real interaction handler.
	if is_instance_valid(game.practice_target):
		var practice_point: Vector3 = game.practice_target.to_global(game.practice_target.local_center)
		game.walker.global_position = practice_point + Vector3(0,0.85,1.0)
		game.walker.velocity = Vector3.ZERO
		game.camera.global_position = game.walker.global_position + Vector3.UP * ChalkMatchRules.EYE_OFFSET_METRES
		game.camera.look_at(practice_point)
		await physics_frame
		await process_frame
		game._request_interact()
	_check(game.practice_step == 6 and game.practice_target.struck, "Guided strike advances to coin lesson")
	# Practice step 7 is isolated from the real coin-call state.
	game._call_coin(1)
	_check(game.practice_step == 7 and game.practice_call == 1 and game.coin_call == -1, "Guided practice coin selection cannot change real match")
	game._start_ready_match()
	_check(game.practice_lines.is_empty() and game.saved_human_lines.is_empty() and game.phase_left == game.configured_draw_seconds, "Practice is discarded; match receives full clock")
	game.phase = "SEARCHING"
	game.searcher = 1
	game.walker.global_position = Vector3(27,0.75,0)
	game.walker.velocity = Vector3.ZERO
	game.cpu_body.global_position = Vector3(40,0.85,10)
	var wall := _surface(game, Vector3(27,0.9,-2.0), Vector3(3,2,0.2))
	var left := _mark(wall,Vector3(26.55,1.0,-1.9),Vector3(26.55,1.2,-1.9))
	var right := _mark(wall,Vector3(27.5,1.0,-1.9),Vector3(27.5,1.2,-1.9))
	game.cpu_lines.append(left)
	game.cpu_lines.append(right)
	game.camera.global_position = Vector3(27,1.7,2.4)
	game.camera.look_at(Vector3(27.5,1.1,-1.9))
	await physics_frame
	await process_frame
	# The real viewport can update its projection on the next rendered frame.
	# Exercise targeting once the camera and viewport are both settled.
	if rendered:
		await RenderingServer.frame_post_draw
	game._reveal_nearby_cpu_strokes()
	print("RETICLE_QA target=%s right=%s left=%s viewport=%s" % [str(game.current_target),str(right),str(left),str(game.camera.get_viewport().get_visible_rect().size)])
	_check(game.current_target == right, "V53 reticle selects right mark despite left-first registry")
	await _capture("03_target_right")
	game._human_strike_visible()
	_check(right.struck and not left.struck, "V53 strike removes intended mark only")
	game.camera.look_at(Vector3(26.55,1.1,-1.9))
	game._human_strike_visible()
	_check(left.struck, "V53 retargeting selects remaining mark")
	game.queue_free()
	await process_frame

func _mark(body: StaticBody3D, a: Vector3, b: Vector3) -> ChalkStroke3D:
	var stroke := ChalkStroke3D.new()
	stroke.owner_id = 2
	body.add_child(stroke)
	stroke.add_surface_point(a,Vector3.BACK)
	stroke.add_surface_point(b,Vector3.BACK)
	return stroke

func _surface(world: Node3D, at: Vector3, dimensions: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = at
	body.add_to_group("graybox_surfaces")
	_add_shape(body, dimensions)
	world.add_child(body)
	return body

func _add_shape(body: CollisionObject3D, dimensions: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = dimensions
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	var visual := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = dimensions
	visual.mesh = box
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.48,0.32,0.22)
	visual.material_override = material
	body.add_child(visual)

func _capture(label: String) -> void:
	if not rendered:
		return
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	_check(image != null and not image.is_empty() and image.save_png("res://3d-interaction-frames/%s.png" % label) == OK, "Rendered " + label)

func _check(ok: bool, label: String) -> void:
	if not ok:
		problems.append(label)
