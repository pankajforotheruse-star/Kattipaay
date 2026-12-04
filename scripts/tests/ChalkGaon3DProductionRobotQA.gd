extends SceneTree
## Separate release gate for the actual imported artist-authored skin.
## No fallback can satisfy this test.
var problems: Array[String] = []
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	var rendered := DisplayServer.get_name() != "headless"
	var world := Node3D.new()
	root.add_child(world)
	var actor := CharacterBody3D.new()
	actor.position = Vector3(0,0.85,0)
	world.add_child(actor)
	var rig := CharacterRig3D.new()
	rig.opponent = true
	actor.add_child(rig)
	var human := rig.production_robot
	if human == null or not human.installed:
		push_error("PRODUCTION ROBOT: imported skinned actor was not installed")
		quit(1)
		return
	_check(human.mesh_count > 0 and human.skeleton.get_bone_count() >= 25, "Actual skinned mesh and skeleton")
	_check(not (rig.head.get_node("HeadHousing") as MeshInstance3D).visible,"Prototype face is no longer rendered")
	_check(human.clips.has("idle") and human.clips.has("walk"),"Native idle and no-gun running clip")
	_check(CharacterRig3D.travel_facing(Vector3(0,0,-2), Vector3.BACK) == Vector3(0,0,-2), "Forward gait follows actual displacement even when CPU view target is behind")
	_check(CharacterRig3D.travel_facing(Vector3(2,0,0), Vector3.FORWARD) == Vector3(2,0,0), "Wall slide heading follows actual sideways travel")
	_check(CharacterRig3D.travel_facing(Vector3.ZERO, Vector3.BACK) == Vector3.BACK, "Stopped actor may inspect without marching backwards")
	for node in human.find_children("*","MeshInstance3D",true,false):
		var label := str(node.name).to_lower()
		_check(not ("gun" in label or "rifle" in label or "weapon" in label or "cannon" in label), "No weapon mesh in the live robot")
	var floor := MeshInstance3D.new()
	var floor_mesh := BoxMesh.new()
	floor_mesh.size = Vector3(6,0.1,6)
	floor.mesh = floor_mesh
	floor.position.y = -0.05
	world.add_child(floor)
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.position = Vector3(2.1,1.3,-3.0)
	camera.look_at(Vector3(0,0.9,0))
	camera.current = true
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-35,-40,0)
	world.add_child(light)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.27,0.33,0.33)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.9,0.88,0.83)
	e.ambient_light_energy = 0.8
	env.environment = e
	world.add_child(env)
	rig.set_carrying_chalk(true)
	for i in range(40):
		await process_frame
		_check_finite_pose(human)
	_check(human.carry_grip_error < 0.005, "Visible chalk is attached to the actual imported carry hand")
	var hand_world := human.skeleton.to_global(human.skeleton.get_bone_global_pose(int(human.bones["righthand"])).origin)
	_check(rig.chalk_tool.global_position.distance_to(hand_world) < 0.18, "Carry chalk remains within actual hand length")
	print("PRODUCTION_ROBOT_CARRY_ATTACHMENT_ERROR_M=",human.carry_grip_error," FINGER_ERROR_M=",human.finger_contact_error)
	if rendered:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://3d-production-robot-frames"))
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://3d-production-robot-frames/01_carry.png")
	rig.set_chalk_contact(Vector3(0.15,1.10,-0.45),Vector3.BACK)
	for i in range(40):
		await process_frame
		_check_finite_pose(human)
	_check(rig.contact_error < 0.045, "Authoritative chalk tip remains on physical sample")
	_check(human.grip_error < 0.12, "Actual imported wrist reaches writing grip")
	print("PRODUCTION_ROBOT_WRITE_WRIST_ERROR_M=",human.grip_error," FINGER_ERROR_M=",human.finger_contact_error)
	if rendered:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://3d-production-robot-frames/02_write.png")
	rig.cancel_writing()
	actor.velocity = Vector3(2,0,0)
	for i in range(20):
		await process_frame
		_check_finite_pose(human)
	_check(not rig.contact_active and rig.writing_state == "carry","Relocation cancels real writing pose")
	# Exercise the real imported pose on both sides of the jump apex and
	# through crouch recovery. These are deterministic pose transitions;
	# full physics jumps are covered by the world movement suite.
	rig.set_carrying_chalk(false)
	rig.set_process(false)
	actor.velocity = Vector3(0, 3.0, 0)
	for i in range(12):
		rig._process(1.0 / 60.0)
		_check_finite_pose(human)
	_check(rig.was_airborne and rig.air_pose_weight > 0.9, "Jump establishes airborne pose")
	actor.velocity = Vector3.ZERO
	rig._process(1.0 / 60.0)
	_check(rig.was_airborne and rig.air_pose_weight > 0.9, "Jump pose survives zero vertical velocity at apex")
	_check(human.leg_pose_weight > 0.9, "Imported skin follows airborne pose")
	# Reset the synthetic airborne state before checking standing/crouching.
	rig.was_airborne = false
	rig.air_pose_weight = 0.0
	actor.set_meta("crouched", true)
	for i in range(18):
		rig._process(1.0 / 60.0)
		_check_finite_pose(human)
	_check(human.leg_pose_weight > 0.99, "Crouched pose reaches full blend")
	actor.set_meta("crouched", false)
	rig._process(1.0 / 60.0)
	_check(human.leg_pose_weight > 0.0 and human.leg_pose_weight < 1.0, "Standing recovery blends rather than snaps")
	for i in range(18):
		rig._process(1.0 / 60.0)
		_check_finite_pose(human)
	_check(human.leg_pose_weight < 0.01, "Standing recovery completes")
	_check(human._gait_playback_rate(0.3) < 0.65, "Slow movement reduces clip cadence")
	_check(is_equal_approx(human._gait_playback_rate(human._native_stride_speed()), 1.0), "Native stride speed plays at normal cadence")
	rig.set_process(true)
	for issue in problems:
		push_error("PRODUCTION ROBOT: "+issue)
	if problems.is_empty():
		print("CHALK_GAON_3D_PRODUCTION_ROBOT_QA: PASS")
	quit(0 if problems.is_empty() else 1)
func _check(ok: bool, description: String) -> void:
	if not ok:
		problems.append(description)

func _check_finite_pose(model: ProductionHuman3D) -> void:
	# Check every evaluated frame, including bones not driven by IK.
	for index in range(model.skeleton.get_bone_count()):
		var rotation := model.skeleton.get_bone_pose_rotation(index)
		var transform := model.skeleton.get_bone_global_pose(index)
		var label := str(model.skeleton.get_bone_name(index))
		_check(rotation.is_finite() and rotation.is_normalized(), "Invalid local quaternion: " + label)
		_check(transform.is_finite() and transform.basis.determinant() != 0.0, "Invalid global bone transform: " + label)
