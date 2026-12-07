extends SceneTree
## Actual surface raycasts and mouse-coordinate samples, fixed bone grip,
## contiguous local strokes, carry/relocation, and live CPU contact/score tests.
var failures: Array[String] = []
var rendered := false
var directional := false
var full_speed := false
var combined_refinement := false
var jump_arm_study := false
var natural_stance := false
var writing_matrix := false
var writing_pose_trace := false
var writing_reach_study := false
var writing_transition_study := false
var composition := false
var grip_diagnostic := false
var directional_evidence: Dictionary = {}
var pose_samples: Array[Dictionary] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	rendered = DisplayServer.get_name() != "headless"
	directional="--directional-human-candidate" in OS.get_cmdline_user_args()
	full_speed="--full-speed-candidate" in OS.get_cmdline_user_args()
	ProjectSettings.set_setting("chalk_gaon/3d_directional_full_speed",full_speed)
	_check(not full_speed or directional,"Full-speed writing requires directional candidate")
	combined_refinement="--combined-movement-refinement" in OS.get_cmdline_user_args()
	_check(not combined_refinement or full_speed,"Refined writing requires full-speed candidate")
	jump_arm_study="--jump-arm-study" in OS.get_cmdline_user_args()
	_check(not jump_arm_study or (full_speed and combined_refinement),"Integrated writing requires full-speed refinements")
	ProjectSettings.set_setting("chalk_gaon/3d_directional_jump_arm_study",jump_arm_study)
	ProjectSettings.set_setting("chalk_gaon/3d_directional_fast_transition_study",combined_refinement)
	ProjectSettings.set_setting("chalk_gaon/3d_directional_slope_leg_priority_study",combined_refinement)
	natural_stance="--natural-writing-stance" in OS.get_cmdline_user_args()
	writing_matrix="--writing-matrix" in OS.get_cmdline_user_args()
	writing_pose_trace="--writing-pose-trace" in OS.get_cmdline_user_args()
	_check(not writing_pose_trace or (writing_matrix and directional and full_speed and combined_refinement and jump_arm_study and rendered),"Pose trace requires actual integrated rendered matrix")
	writing_reach_study="--writing-reach-study" in OS.get_cmdline_user_args()
	_check(not writing_reach_study or (writing_pose_trace and natural_stance),"Reach study requires integrated rendered natural stance trace")
	ProjectSettings.set_setting("chalk_gaon/3d_directional_writing_reach_study",writing_reach_study)
	writing_transition_study="--writing-transition-study" in OS.get_cmdline_user_args()
	_check(not writing_transition_study or (writing_pose_trace and natural_stance),"Transition study requires integrated rendered natural stance trace")
	ProjectSettings.set_setting("chalk_gaon/3d_directional_writing_transition_study",writing_transition_study)
	composition="--camera-composition" in OS.get_cmdline_user_args()
	ProjectSettings.set_setting("chalk_gaon/3d_camera_composition_v2",composition)
	ProjectSettings.set_setting("chalk_gaon/3d_directional_writing_stance",natural_stance)
	grip_diagnostic=directional or "--grip-diagnostic" in OS.get_cmdline_user_args()
	if grip_diagnostic:
		ProjectSettings.set_setting("chalk_gaon/3d_contact_follow_candidate",true)
		ProjectSettings.set_setting("chalk_gaon/3d_terrain_visual_handoff",true)
		ProjectSettings.set_setting("chalk_gaon/3d_directional_human_candidate",directional)
	ProjectSettings.set_setting("chalk_gaon/3d_match_seed", 290013)
	ProjectSettings.set_setting("chalk_gaon/solo_drawing_seconds", 40.0)
	ProjectSettings.set_setting("chalk_gaon/solo_cheating_enabled", false)
	if rendered:
		root.mode = Window.MODE_WINDOWED
		root.size = Vector2i(1280, 720)
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://3d-writing-frames"))
	await _human_fixture()
	if natural_stance:
		await _live_human_world()
	if writing_matrix:
		await _live_writing_matrix()
	await _cpu_live()
	if directional:
		directional_evidence["independent_writing_geometry"]=pose_samples
		print("LIVE_DIRECTIONAL_ACTION_REPORT: ",JSON.stringify(directional_evidence))
	if failures.is_empty():
		print("CHALK_GAON_3D_WRITING_QA: PASS")
		quit(0)
	else:
		for issue in failures:
			push_error("3D WRITING QA: " + issue)
		quit(1)

func _xyz(v: Vector3) -> Array:
	return [v.x,v.y,v.z]

## Compare the actual imported limb geometry, not an assumed shoulder
## position or the hidden proxy's length. Report the theoretical reach
## deficit separately from solver residual on exactly the accepted grip.
func _grip_geometry(rig: CharacterRig3D, label: String) -> void:
	var model := rig.production_human
	if not is_instance_valid(model):
		_check(false,"Missing installed human for grip diagnostic")
		return
	model.skeleton.force_update_all_bone_transforms()
	var actor := rig.get_parent() as CharacterBody3D
	var shoulder := model.skeleton.to_global(model._bone("rightarm").origin)
	var elbow := model.skeleton.to_global(model._bone("rightforearm").origin)
	var wrist := model.skeleton.to_global(model._bone("righthand").origin)
	var target := rig.right_wrist.global_position+rig.right_wrist.global_basis.y.normalized()*.045
	var arm_length := shoulder.distance_to(elbow)+elbow.distance_to(wrist)
	var deficit := maxf(0.0,shoulder.distance_to(target)-arm_length)
	var bones_world: Dictionary = {}
	for key in ["hips","spine","head","leftfoot","rightfoot","leftupleg","rightupleg","leftleg","rightleg"]:
		bones_world[key]=_xyz(model.skeleton.to_global(model._bone(key).origin)-actor.global_position)
	var report := {"mode":"directional" if directional else "original","label":label,"body":_xyz(actor.global_position),"shoulder":_xyz(shoulder-actor.global_position),"elbow":_xyz(elbow-actor.global_position),"wrist":_xyz(wrist-actor.global_position),"target":_xyz(target-actor.global_position),"proxy_shoulder":_xyz(rig.right_arm.global_position-actor.global_position),"proxy_hips":_xyz(rig.left_leg.global_position-actor.global_position),"proxy_torso_up":_xyz(rig.torso.global_basis.y),"arm_length_m":arm_length,"distance_to_target_m":shoulder.distance_to(target),"reach_deficit_m":deficit,"actual_error_m":wrist.distance_to(target),"excess_over_deficit_m":wrist.distance_to(target)-deficit,"model_position":_xyz(model.position),"model_scale":_xyz(model.scale),"bones":bones_world}
	var candidate := model as DirectionalHumanCandidate3D
	if candidate!=null:
		_check(candidate.full_speed_enabled==full_speed and candidate.driver.full_speed_enabled==full_speed,"Actual writing model matches requested speed profile")
		if full_speed:
			_check(candidate.driver.clips.size()==31,"Full-speed writing uses all 31 pinned clips")
		_check(candidate.driver.fast_transition_study==combined_refinement and candidate.slope_leg_priority_study==combined_refinement,"Exact writing movement refinement flags")
		_check(candidate.jump_arm_study==jump_arm_study,"Exact writing jump refinement flag")
		_check(candidate.writing_reach_study==writing_reach_study,"Exact writing reach study flag")
		_check(candidate.jump_arm_weight<=.00001,"No jump overlay during non-jump writing fixture")
		report["jump_arm_study"]=candidate.jump_arm_study
		report["combined_refinement"]=combined_refinement
		report["full_speed"]=candidate.full_speed_enabled
		report["writing_pose"]=candidate.writing_pose_report.duplicate(true)
		var support_probe := NativeTerrainSupport3D.new()
		var soles: Array=[]
		for points in candidate.weighted_contact.sole_world_points():
			soles.append(support_probe.sample_foot(actor,points,actor.is_on_floor(),actor.global_position.y-.85,true))
		report["independent_sole_support"]=soles
		pose_samples.append(report.duplicate(true))
	print("LIVE_GRIP_GEOMETRY: ",JSON.stringify(report))

func _verify_writing_support(model: DirectionalHumanCandidate3D, actor: CharacterBody3D, label: String) -> void:
	var probe := NativeTerrainSupport3D.new()
	var measured: Array[Dictionary]=[]
	for points in model.weighted_contact.sole_world_points():
		measured.append(probe.sample_foot(actor,points,actor.is_on_floor(),actor.global_position.y-.85,true))
	_check(measured.size()==2,label+": two independent actual shoe supports")
	if measured.size()!=2:
		return
	var lowest := INF
	for side in range(2):
		var item := measured[side]
		_check(bool(item.get("supported",false)),label+": static flat support under shoe "+str(side))
		if not item.get("supported",false):
			continue
		var clearance := float(item["clearance"])
		_check(clearance>=-.006,label+": no shoe penetration "+str(side))
		_check(clearance<=.10,label+": bounded secondary shoe hover "+str(side))
		lowest=minf(lowest,clearance)
	_check(lowest<=.025,label+": stance clearance tightened to 25mm")

func _human_fixture() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var actor := CharacterBody3D.new()
	actor.position = Vector3(-27, 0.75, 0)
	var capsule := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.35
	shape.height = 1.7
	capsule.shape = shape
	actor.add_child(capsule)
	var human := CharacterRig3D.new()
	human.name = "HumanAvatar"
	actor.add_child(human)
	world.add_child(actor)
	var floor_body := _fixture_surface(world, Vector3(-27, -0.6, 0), Vector3(8, 1, 8))
	var wall := _fixture_surface(world, Vector3(-27, 0.9, -0.70), Vector3(3, 2, 0.2))
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.position = Vector3(-25.8, 2.0, 2.1)
	camera.look_at(Vector3(-27, 1.0, -0.60))
	camera.current = true
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-45, -35, 0)
	world.add_child(light)
	var drawer := DrawController3D.new()
	world.add_child(drawer)
	drawer.configure(camera, actor)
	human.set_carrying_chalk(true)
	await physics_frame
	await physics_frame
	var model := human.production_human as DirectionalHumanCandidate3D
	if directional:
		_check(model!=null and model.installed,"Actual directional asset installed for writing; fallback forbidden")
		if model!=null:
			_check(model.full_speed_enabled==full_speed and model.driver.full_speed_enabled==full_speed,"Writing fixture exact requested profile")
		if model==null:
			world.queue_free()
			await process_frame
			return
	# Every writing fixture requires actual capsule support, including
	# the legacy control. No native floor bit or physics contact is faked.
	for i in range(8):
		actor.velocity=Vector3(0,-.2,0)
		actor.move_and_slide()
		await physics_frame
	actor.velocity=Vector3.ZERO
	_check(DrawController3D.actor_has_writing_support(actor),"Writing fixture physically supported")
	_check(human.visual_root.name == "HumanBody" and human.head.get_node_or_null("Face") != null, "Human has original face and non-robot body")
	_check(human.right_wrist.get_node_or_null("Thumb") != null and human.right_wrist.get_node_or_null("IndexFinger") != null, "Chalk has a real pinching grip")
	_check(human.chalk_tip.get_parent() == human.right_wrist, "Tip is attached to wrist grip")
	var first := Vector3(-27.10, 0.88, -0.60)
	var last := Vector3(-27.10, 1.10, -0.60)
	var first_screen := camera.unproject_position(first)
	var last_screen := camera.unproject_position(last)
	_check(not drawer._trace(first_screen).is_empty(), "Real camera ray reaches nearby wall")
	# Native velocity alone can be zero after a collision response. The
	# accepted physical travel must still reject writing for both actors.
	actor.set_meta("actual_planar_velocity",Vector3(.8,0,0))
	_check(drawer._trace(first_screen).is_empty() and drawer.last_reject_reason=="Stop walking before drawing","Accepted displacement forbids writing despite zero commanded velocity")
	actor.set_meta("actual_planar_velocity",Vector3.ZERO)
	_check(not drawer._trace(first_screen).is_empty(),"Writing re-arms when both movement witnesses stop")
	var ground_pose := actor.global_transform
	actor.global_position+=Vector3.UP*.25
	await physics_frame
	_check(drawer._trace(first_screen).is_empty() and drawer.last_reject_reason=="Land before drawing","A stationary jump apex cannot write even with stale native floor state")
	actor.global_transform=ground_pose
	await physics_frame
	_check(not drawer._trace(first_screen).is_empty(),"Actual floor support re-arms writing")
	drawer._begin_stroke(first_screen)
	drawer._append_stroke(last_screen)
	for i in range(24):
		await process_frame
	_check(drawer.current != null and drawer.current.local_points.size() >= 2, "Actual freehand samples create a stroke")
	_check(human.contact_active and human.writing_state == "contact", "Actual sample drives writing contact")
	_check(human.contact_error < 0.045, "Wall chalk tip reaches accepted sample: %.4f m" % human.contact_error)
	print("WRITING_WALL_TIP_ERROR_M=%.5f" % human.contact_error)
	if grip_diagnostic:
		_grip_geometry(human,"wall")
	if directional:
		directional_evidence["wall_tip_m"]=human.contact_error
		directional_evidence["wall_wrist_m"]=model.grip_error
		_check(is_finite(model.grip_error) and model.grip_error<.12,"Directional imported wrist reaches actual wall grip")
		directional_evidence["wall_posture"]=model.writing_pose_report.duplicate(true)
		_check(bool(model.writing_pose_report.get("flat",false)) and float(model.writing_pose_report.get("lowest_sole_clearance_m",-INF))>=-.006,"Wall writing stance does not bury actual shoe skin")
		_verify_writing_support(model,actor,"wall")
	await _capture("01_human_wall_contact")
	if rendered and directional:
		await _capture_writing_profile(camera,human,actor,"01_human_wall_contact")
	drawer.reset_input()
	_check(drawer.strokes.size() == 1 and human.writing_state == "hover", "Release scores one mark and retains the writing posture")
	for i in range(3):
		await process_frame
	_check(human.hand_lift <= CharacterRig3D.TIP_LIFT + 0.001 and human.hand_lift > 0.0, "Between strokes only a small tip lift")
	var adjacent_first := first + Vector3.RIGHT * 0.13
	var adjacent_last := last + Vector3.RIGHT * 0.13
	human.prepare_chalk_contact(adjacent_first, Vector3.BACK)
	_check(human.writing_state == "hover", "Adjacent reposition does not return to a carry stance")
	drawer._begin_stroke(camera.unproject_position(adjacent_first))
	drawer._append_stroke(camera.unproject_position(adjacent_last))
	for i in range(8):
		await process_frame
	_check(human.contact_active and human.contact_error < 0.045, "Adjacent mark maintains physical tip contact")
	await _capture("02_human_adjacent_lines")
	actor.velocity = Vector3(2.0, 0.0, 0.0)
	drawer._process(0.016)
	human._process(0.016)
	_check(drawer.current == null and drawer.strokes.size() == 2, "Movement ends existing stroke without scoring more marks")
	_check(human.writing_state == "carry" and not human.contact_active and human.chalk_tool.visible, "While walking chalk is held normally and drawing stops")
	_check(drawer._trace(first_screen).is_empty(), "Moving actor cannot start another stroke")
	if directional:
		directional_evidence["carry_attachment_m"]=model.carry_grip_error
		_check(model.carry_grip_error<.005,"Directional carry retains chalk attachment")
		var hand := model.skeleton.to_global(model._bone("righthand").origin)
		_check(human.chalk_tool.global_position.distance_to(hand)<.18,"Directional chalk remains within actual hand")
	await _capture("03_human_carry")
	actor.velocity = Vector3.ZERO
	var floor_point := actor.global_position + Vector3(0.25, -0.85, 0.40)
	var floor_hit := {"collider": floor_body, "position": floor_point}
	var physics := world.get_world_3d().direct_space_state
	_check(DrawController3D.chalk_contact_reject_reason(floor_hit, 1, actor, ChalkMatchRules.DRAW_REACH_METRES, physics).is_empty(), "Ground is a reachable physical writing surface")
	human.prepare_chalk_contact(floor_point, Vector3.UP)
	for i in range(24):
		await process_frame
	human.set_chalk_contact(floor_point, Vector3.UP)
	for i in range(12):
		await process_frame
	_check(human.contact_error < 0.045, "Bent stance reaches floor without extending arm: %.4f m" % human.contact_error)
	print("WRITING_FLOOR_TIP_ERROR_M=%.5f" % human.contact_error)
	if grip_diagnostic:
		_grip_geometry(human,"floor")
	if directional:
		directional_evidence["floor_tip_m"]=human.contact_error
		directional_evidence["floor_wrist_m"]=model.grip_error
		_check(is_finite(model.grip_error) and model.grip_error<.12,"Directional imported wrist reaches actual floor grip")
		directional_evidence["floor_posture"]=model.writing_pose_report.duplicate(true)
		var clearance := float(model.writing_pose_report.get("lowest_sole_clearance_m",INF))
		_check(bool(model.writing_pose_report.get("flat",false)) and clearance>=-.006 and clearance<=.04,"Floor writing stance grounds actual shoe skin without penetration")
		_verify_writing_support(model,actor,"floor")
		if natural_stance:
			var forward := -human.global_basis.z
			forward.y=0.0
			forward=forward.normalized()
			var hips := model.skeleton.to_global(model._bone("hips").origin)
			var spine := model.skeleton.to_global(model._bone("spine").origin)
			var head := model.skeleton.to_global(model._bone("head").origin)
			var knees: Array[float]=[]
			var shin_down: Array[float]=[]
			var ankle_forward: Array[float]=[]
			var ankles: Array[Vector3]=[]
			for prefix in ["left","right"]:
				var hip := model.skeleton.to_global(model._bone(prefix+"upleg").origin)
				var knee := model.skeleton.to_global(model._bone(prefix+"leg").origin)
				var ankle := model.skeleton.to_global(model._bone(prefix+"foot").origin)
				knees.append((knee-hip).dot(forward))
				ankles.append(ankle)
				shin_down.append(knee.y-ankle.y)
				ankle_forward.append((ankle-hip).dot(forward))
				_check(knee.y-ankle.y>=.02,"Natural squat tibia descends to shoe "+prefix)
				_check((ankle-hip).dot(forward)>=.06 and (ankle-hip).dot(forward)<=.24,"Shoe lies in front of pelvis "+prefix)
				_check((knee-hip).dot(forward)>.08,"Natural floor stance has anatomically forward knee "+prefix)
				_check(knee.y>=actor.global_position.y-.85-.006,"Knee not below verified floor "+prefix)
			var spine_up := (head-spine).normalized().dot(Vector3.UP)
			var midpoint := (ankles[0]+ankles[1])*.5
			var balance := Vector2(hips.x-midpoint.x,hips.z-midpoint.z).length()
			_check(model.writing_stance_enabled and model.writing_squat_weight>=.99 and model.writing_squat_solved==2,"Natural floor stance actually active")
			_check(head.y-hips.y>=.24 and spine_up>=.40,"Natural floor stance is not a horizontal torso")
			_check(balance<=.25,"Pelvis remains over the shoe stance")
			_check(model.grip_error<=.05,"Natural floor stance preserves visible wrist contact within 5cm")
			directional_evidence["natural_stance"]={"knee_forward_m":knees,"shin_down_m":shin_down,"ankle_forward_m":ankle_forward,"spine_up_dot":spine_up,"head_above_hips_m":head.y-hips.y,"pelvis_ankle_midpoint_m":balance,"wrist_error_m":model.grip_error}
	await _capture("04_human_ground_contact")
	if rendered and directional:
		await _capture_writing_profile(camera,human,actor,"04_human_ground_contact")
	_check(not CharacterRig3D.can_reach_contact(actor.global_position, actor.global_position + Vector3(1.5, 0, 0)), "Remote painting is rejected")
	_check(is_instance_valid(wall), "Real wall remained present")
	if directional:
		human.set_carrying_chalk(false)
		human.set_process(false)
		var action_reports: Dictionary = {}
		for action in ["inspect","strike","coin","argue","win"]:
			human.set_pose(action,1.0)
			var before := actor.global_transform
			for i in range(24):
				human._process(1.0/60.0)
			_check(actor.global_transform.is_equal_approx(before),"Action overlay never changes physical body")
			for bone in range(model.skeleton.get_bone_count()):
				var q := model.skeleton.get_bone_pose_rotation(bone)
				_check(q.is_finite() and q.is_normalized(),"Directional action finite normalized rotation "+str(action))
			var left_target := (human.elbows[0].global_position-human.left_arm.global_position).normalized()
			var right_target := (human.elbows[1].global_position-human.right_arm.global_position).normalized()
			var left_actual := (model.skeleton.to_global(model._bone("leftforearm").origin)-model.skeleton.to_global(model._bone("leftarm").origin)).normalized()
			var right_actual := (model.skeleton.to_global(model._bone("rightforearm").origin)-model.skeleton.to_global(model._bone("rightarm").origin)).normalized()
			var left_dot := left_target.dot(left_actual)
			var right_dot := right_target.dot(right_actual)
			if action in ["argue","win"]:
				_check(model.action_weight>=.99 and left_dot>.97 and right_dot>.97,"Missing authored action receives intended upper-body overlay "+str(action))
			else:
				_check(model.action_weight==0.0 and is_finite(model.grip_error),"Exact action solver takes precedence "+str(action))
			action_reports[action]={"left_alignment":left_dot,"right_alignment":right_dot,"overlay_weight":model.action_weight,"wrist_error_m":model.grip_error}
			await _capture("action_"+str(action))
		human.set_pose("idle",0.0)
		for i in range(16):
			human._process(1.0/60.0)
		_check(model.action_weight==0.0,"Action overlay releases back to authored locomotion")
		_check(absf(model.writing_height_offset)<.0001 and model.writing_spine_additive.angle_to(Quaternion.IDENTITY)<.0001 and model.writing_leg_additives.is_empty() and model.writing_squat_weight<=.00001,"Writing adjustment releases to native stance")
		directional_evidence["actions"]=action_reports
		await _capture("action_release")
		human.set_process(true)
	world.queue_free()
	await process_frame

func _fixture_surface(world: Node3D, at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = at
	body.add_to_group("graybox_surfaces")
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	collision.shape = box
	body.add_child(collision)
	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	visual.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.49, 0.36, 0.25)
	visual.material_override = material
	body.add_child(visual)
	world.add_child(body)
	return body

## End-to-end actual game scene, physical surface, projected screen input,
## registered score and interruption. This uses synthetic touch events
## through the real input handler, not injected ChalkStroke3D objects.
func _live_human_world() -> void:
	var packed := load("res://scenes/3d/game_world_3d.tscn") as PackedScene
	var game := packed.instantiate()
	root.add_child(game)
	await process_frame
	for i in range(120):
		if game.navigation_ready:
			break
		await process_frame
	if game.waiting_for_ready:
		game._start_ready_match()
	_check(not game.waiting_for_ready,"Live writing: actual ready transition")
	game.set_process(false)
	game.set_physics_process(false)
	var actor: CharacterBody3D=game.walker
	var human := actor.get_node("HumanAvatar") as CharacterRig3D
	var model := human.production_human as DirectionalHumanCandidate3D
	if model==null:
		_check(false,"Live writing: no directional fallback")
		game.queue_free()
		await process_frame
		return
	human.set_process(false)
	var drawer: DrawController3D=game.draw_controller
	drawer.set_process(false)
	var floor_y := 12.0
	_fixture_surface(game,Vector3(-20,floor_y-.2,0),Vector3(8,.4,8))
	actor.position=Vector3(-20,floor_y+.86,0)
	actor.velocity=Vector3.ZERO
	game.mobile_move=Vector2.ZERO
	game.cpu_draw_travelling=false
	game.yaw=0.0
	game.pitch=-.8
	human.rotation.y=0.0
	human.focus_left=0.0
	game._revalidate_contact_after_reposition()
	await physics_frame
	for i in range(24):
		game._physics_process(1.0/60.0)
		human._process(1.0/60.0)
		await physics_frame
	_check(human.terrain_physical_supported,"Live writing: actual body support")
	game._update_player_camera(0.0,true)
	game._update_chalk_carry_states()
	game._toggle_drawing()
	_check(game.drawing_mode and drawer.enabled and game.camera_rig.view_valid,"Live writing: actual camera and input mode")
	var first := actor.global_position+Vector3(.20,-.85,-.37)
	var last := first+Vector3.RIGHT*.15
	var a: Vector2=game.camera.unproject_position(first)
	var b: Vector2=game.camera.unproject_position(last)
	_check(root.get_visible_rect().has_point(a) and root.get_visible_rect().has_point(b),"Live writing: sample is on screen")
	_check(not drawer._trace(a).is_empty() and not drawer._trace(b).is_empty(),"Live writing: actual camera reaches both floor samples")
	var before_marks: int=game.saved_human_lines.size()
	var press := InputEventScreenTouch.new()
	press.index=7
	press.position=a
	press.pressed=true
	drawer._unhandled_input(press)
	var drag := InputEventScreenDrag.new()
	drag.index=7
	drag.position=b
	drag.relative=b-a
	drawer._unhandled_input(drag)
	for i in range(36):
		game._physics_process(1.0/60.0)
		human._process(1.0/60.0)
		await physics_frame
	_check(is_instance_valid(drawer.current) and drawer.current.local_points.size()>=2,"Live writing: actual gesture creates multi-sample stroke")
	_check(game.saved_human_lines.size()==before_marks,"Live writing: unfinished gesture not scored")
	_check(human.contact_active and model.writing_squat_weight>=.99 and model.writing_squat_solved==2,"Live writing: actual natural squat during gesture")
	_check(human.contact_error<.045 and model.grip_error<.12,"Live writing: actual accepted sample and visible grip")
	if is_instance_valid(drawer.current):
		var pending := drawer.current
		var points := pending.local_points.size()
		var cancel := InputEventScreenTouch.new()
		cancel.index=7
		cancel.position=game.camera.unproject_position(last+Vector3.RIGHT*.12)
		cancel.pressed=false
		cancel.canceled=true
		drawer._unhandled_input(cancel)
		_check(pending.local_points.size()==points,"Cancelled touch does not invent a final sample")
		_check(drawer.active_touch_id==-1 and drawer.current==null and game.saved_human_lines.size()==before_marks+1 and game.saved_human_lines.back()==pending,"Live writing: actual accepted stroke scores exactly once")
		drawer._unhandled_input(cancel)
		_check(game.saved_human_lines.size()==before_marks+1,"Duplicate cancelled release cannot score again")
	# Input-mode switch must not erase accepted travel or restart the
	# authored driver/teleport-only seed. Preserve the physics packet.
	actor.set_meta("actual_planar_velocity",Vector3(.8,0,0))
	var sequence := human.terrain_motion_sequence
	var state := model.driver.state
	var budget := model.grounding_reset_ticks
	game._toggle_drawing()
	_check(human.terrain_motion_valid and human.terrain_motion_sequence==sequence and model.driver.state==state and model.grounding_reset_ticks==budget,"Input mode switch preserves support and animation state")
	_check(actor.get_meta("actual_planar_velocity")==Vector3(.8,0,0),"Input mode switch preserves accepted movement witness")
	actor.set_meta("actual_planar_velocity",Vector3.ZERO)
	game._toggle_drawing()
	game.phase_banner_seconds=.3
	game._process(1.0/60.0)
	_check(not drawer.enabled,"Phase banner disables actual drawing input")
	drawer._unhandled_input(press)
	_check(drawer.active_touch_id==-1 and drawer.current==null,"Blocked phase cannot start hidden stroke")
	game.phase_banner_seconds=0.0
	game._set_match_paused(true)
	_check(human.terrain_motion_valid and human.terrain_motion_sequence==sequence and model.grounding_reset_ticks==budget,"Pause retains last committed support without arming teleport")
	game._set_match_paused(false)
	human.set_process(false)
	game.queue_free()
	await process_frame
	await process_frame
	print("LIVE_HUMAN_GESTURE: completed audit path")

## Real camera, actual input samples and accepted scores across writing
## heights, azimuths and reachable floor distances. No direct IK targets.
## Independent, read-only geometry witness at the fixture's fixed 60Hz cadence.
## Wrist target is the already accepted proxy grip; no IK or physics injection.
func _writing_trace_sample(model: DirectionalHumanCandidate3D, human: CharacterRig3D, actor: CharacterBody3D, previous: Dictionary, phase: String, tick: int) -> Dictionary:
	_check(model.writing_reach_study==writing_reach_study,"Actual trace model reach study flag")
	_check(model.writing_transition_study==writing_transition_study,"Actual trace model transition study flag")
	model.skeleton.force_update_all_bone_transforms()
	var points: Dictionary = {}
	var steps: Dictionary = {}
	for key in ["hips","spine","head","leftupleg","leftleg","leftfoot","rightupleg","rightleg","rightfoot","rightarm","rightforearm","righthand"]:
		var point: Vector3 = model.skeleton.to_global(model._bone(key).origin)-actor.global_position
		var rotation: Quaternion = model.skeleton.get_bone_pose_rotation(int(model.bones[key]))
		_check(point.is_finite() and rotation.is_finite() and rotation.is_normalized(),"Writing trace finite actual bone "+key)
		var prior: Quaternion = previous.get(key,rotation)
		steps[key]=prior.angle_to(rotation)
		previous[key]=rotation
		points[key]=_xyz(point)
	var shoulder: Vector3 = model.skeleton.to_global(model._bone("rightarm").origin)
	var elbow: Vector3 = model.skeleton.to_global(model._bone("rightforearm").origin)
	var wrist: Vector3 = model.skeleton.to_global(model._bone("righthand").origin)
	var target: Vector3 = human.right_wrist.global_position+human.right_wrist.global_basis.y.normalized()*.045
	var arm_length: float = shoulder.distance_to(elbow)+elbow.distance_to(wrist)
	var deficit: float = maxf(0.0,shoulder.distance_to(target)-arm_length)
	var sole := model.weighted_contact.sole_heights()
	var floor_y := actor.global_position.y-.85
	_check(sole.is_finite(),"Writing trace finite actual weighted soles")
	return {"phase":phase,"tick":tick,"actor_world":_xyz(actor.global_position),"contact_active":human.contact_active,"writing_state":human.writing_state,"tip_m":human.contact_error if is_finite(human.contact_error) else null,"wrist_m":wrist.distance_to(target),"reach_deficit_m":deficit,"excess_over_deficit_m":wrist.distance_to(target)-deficit,"arm_length_m":arm_length,"target":_xyz(target-actor.global_position),"bones":points,"local_pose_step_rad":steps,"sole_clearances_m":[sole.x-floor_y,sole.y-floor_y],"transition_active":model.writing_transition_active,"root_offset_m":model.writing_height_offset,"squat_weight":model.writing_squat_weight,"spine_bend_rad":model.writing_spine_additive.angle_to(Quaternion.IDENTITY)}

func _live_writing_matrix() -> void:
	# Explicitly exercise real onboarding even in headless mode.
	ProjectSettings.set_setting("chalk_gaon/3d_test_onboarding",true)
	var scene := load("res://scenes/3d/game_world_3d.tscn") as PackedScene
	var game := scene.instantiate()
	root.add_child(game)
	await process_frame
	for i in range(180):
		if game.navigation_ready:
			break
		await process_frame
	game._start_ready_match()
	_check(not game.waiting_for_ready and is_instance_valid(game.readiness_panel) and not game.readiness_panel.visible,"Writing matrix actual readiness transition")
	game.set_process(false)
	game.set_physics_process(false)
	var actor: CharacterBody3D=game.walker
	var human := actor.get_node("HumanAvatar") as CharacterRig3D
	var model := human.production_human as DirectionalHumanCandidate3D
	if model==null:
		_check(false,"Writing matrix requires installed native human")
		game.queue_free()
		await process_frame
		ProjectSettings.set_setting("chalk_gaon/3d_test_onboarding",false)
		return
	human.set_process(false)
	var drawer: DrawController3D=game.draw_controller
	drawer.set_process(false)
	var floor_y := 12.0
	_fixture_surface(game,Vector3(-20,floor_y-.2,0),Vector3(10,.4,10))
	_fixture_surface(game,Vector3(-20,floor_y+1.0,-.72),Vector3(3,2,.14))
	actor.position=Vector3(-20,floor_y+.86,0)
	actor.velocity=Vector3.ZERO
	game.mobile_move=Vector2.ZERO
	game.cpu_draw_travelling=false
	game.yaw=0.0
	game.pitch=-.8
	human.rotation.y=0.0
	human.focus_left=0.0
	game._revalidate_contact_after_reposition()
	await physics_frame
	for i in range(24):
		game._physics_process(1.0/60.0)
		human._process(1.0/60.0)
		await physics_frame
	game._update_player_camera(0.0,true)
	game._update_chalk_carry_states()
	game._toggle_drawing()
	_check(game.camera_rig.composition_enabled==composition and game.drawing_mode,"Actual requested camera mode")
	var cases := [
		["floor_left",Vector3(-.25,-.85,-.35),Vector3.RIGHT*.10,-.8],
		["floor_right",Vector3(.20,-.85,-.35),Vector3.RIGHT*.10,-.8],
		["floor_far",Vector3(.02,-.85,-.55),Vector3.RIGHT*.12,-.8],
		["wall_low",Vector3(-.10,-.43,-.65),Vector3.RIGHT*.12,-.35],
		["wall_mid",Vector3(-.12,.05,-.65),Vector3.RIGHT*.12,-.14],
		["wall_high",Vector3(-.12,.45,-.65),Vector3.RIGHT*.12,.10],
		["floor_return",Vector3(-.18,-.85,-.43),Vector3.RIGHT*.12,-.8]
	]
	var matrix: Array=[]
	var trace_cases: Array=[]
	for entry in cases:
		var name: String=entry[0]
		var point := actor.global_position+(entry[1] as Vector3)
		var end := point+(entry[2] as Vector3)
		game.pitch=float(entry[3])
		game._update_player_camera(0.0,true)
		var a: Vector2=game.camera.unproject_position(point)
		var b: Vector2=game.camera.unproject_position(end)
		_check(game.camera_rig.view_valid and not game.camera_fallback and human.visible,name+": safe actual camera")
		_check(root.get_visible_rect().has_point(a) and root.get_visible_rect().has_point(b),name+": both actual samples on screen")
		var first := drawer._trace(a)
		var last := drawer._trace(b)
		_check(not first.is_empty() and not last.is_empty(),name+": accepted real camera rays")
		if first.is_empty() or last.is_empty():
			matrix.append({"case":name,"rejection":drawer.last_reject_reason})
			continue
		var previous: int=game.saved_human_lines.size()
		var previous_rotations: Dictionary={}
		var trace: Array=[]
		if writing_pose_trace:
			trace.append(_writing_trace_sample(model,human,actor,previous_rotations,"before",-1))
		var press := InputEventScreenTouch.new()
		press.index=8
		press.pressed=true
		press.position=a
		drawer._unhandled_input(press)
		var drag := InputEventScreenDrag.new()
		drag.index=8
		drag.position=b
		drag.relative=b-a
		drawer._unhandled_input(drag)
		for i in range(42):
			game._physics_process(1.0/60.0)
			human._process(1.0/60.0)
			if writing_pose_trace:
				trace.append(_writing_trace_sample(model,human,actor,previous_rotations,"contact",i))
			await physics_frame
		_check(human.contact_active and human.contact_error<.045,name+": authoritative chalk tip contact")
		_check(is_finite(model.grip_error) and model.grip_error<=.12,name+": imported wrist within 12cm")
		_verify_writing_support(model,actor,name)
		if writing_pose_trace:
			_grip_geometry(human,name)
		var projected_head: Vector2=game.camera.unproject_position(model.skeleton.to_global(model._bone("head").origin))
		var projected_hip: Vector2=game.camera.unproject_position(model.skeleton.to_global(model._bone("hips").origin))
		var projected_foot: Vector2=game.camera.unproject_position(model.skeleton.to_global(model._bone("leftfoot").origin))
		_check(root.get_visible_rect().has_point(projected_head) and root.get_visible_rect().has_point(projected_hip) and root.get_visible_rect().has_point(projected_foot),name+": actual character landmarks framed")
		matrix.append({"case":name,"tip_m":human.contact_error,"wrist_m":model.grip_error,"natural_squat":model.writing_squat_weight,"head": [projected_head.x,projected_head.y],"hip":[projected_hip.x,projected_hip.y],"foot":[projected_foot.x,projected_foot.y],"camera_distance":game.camera_follow_distance})
		await _capture("matrix_"+name)
		if rendered:
			await _capture_writing_profile(game.camera,human,actor,"matrix_"+name)
		var release := InputEventScreenTouch.new()
		release.index=8
		release.pressed=false
		release.position=b
		drawer._unhandled_input(release)
		_check(game.saved_human_lines.size()==previous+1 and drawer.current==null,name+": exactly one completed mark")
		human.cancel_writing()
		for i in range(20):
			human._process(1.0/60.0)
			if writing_pose_trace:
				trace.append(_writing_trace_sample(model,human,actor,previous_rotations,"release",i))
			await physics_frame
		if writing_pose_trace:
			trace_cases.append({"case":name,"samples":trace})
	if writing_pose_trace:
		_check(trace_cases.size()==cases.size(),"Every writing pose trace case completed")
		var output := FileAccess.open("res://candidate-writing-pose-trace.json",FileAccess.WRITE)
		_check(output!=null,"Writing trace output available")
		if output!=null:
			output.store_string(JSON.stringify({"cadence_hz":60,"writing_reach_study":writing_reach_study,"writing_transition_study":writing_transition_study,"cases":trace_cases}))
			output.close()
	directional_evidence["writing_matrix"]={"composition":composition,"cases":matrix}
	game.queue_free()
	await process_frame
	await process_frame
	ProjectSettings.set_setting("chalk_gaon/3d_test_onboarding",false)

func _cpu_live() -> void:
	var packed := load("res://scenes/3d/game_world_3d.tscn") as PackedScene
	var game := packed.instantiate()
	root.add_child(game)
	await process_frame
	if game.waiting_for_ready:
		for i in range(8):
			await process_frame
		game._start_ready_match()
	var robot := game.cpu_body.get_node_or_null("CpuAvatar") as CharacterRig3D
	_check(robot.visual_root.name == "RobotBody" and robot.head.get_node_or_null("OpticalVisor") != null and robot.head.get_node_or_null("Face") == null, "CPU uses visibly different robot geometry, not a recolored human")
	_check(robot.torso.get_node_or_null("PowerCore") != null, "Robot has mechanical power core")
	var progress_seen := false
	var carry_seen := false
	var adjacent_seen := false
	var contact_seen := false
	var movement_error := false
	var score_before_completion := false
	var count := 0
	var max_error := 0.0
	for frame in range(1800):
		await process_frame
		if game.phase != "DRAWING":
			break
		var active: bool = is_instance_valid(game.cpu_pending_stroke)
		var speed: float = Vector2(game.cpu_body.velocity.x, game.cpu_body.velocity.z).length()
		if active and game.cpu_contact_progress > 0.0 and game.cpu_contact_progress < 1.0:
			progress_seen = true
			if game.cpu_lines.has(game.cpu_pending_stroke):
				score_before_completion = true
			if speed > CharacterRig3D.MOVING_SPEED or game.cpu_draw_travelling:
				movement_error = true
		if robot.writing_state == "contact":
			contact_seen = true
			max_error = maxf(max_error, robot.contact_error)
			if speed > CharacterRig3D.MOVING_SPEED:
				movement_error = true
		if active and game.drawn_cpu_count > 0 and robot.writing_state == "hover" and not game.cpu_draw_travelling:
			adjacent_seen = true
		if game.cpu_draw_travelling and speed > CharacterRig3D.MOVING_SPEED:
			carry_seen = carry_seen or (robot.writing_state == "carry" and robot.chalk_tool.visible)
		if game.drawn_cpu_count > count:
			count = game.drawn_cpu_count
		if progress_seen and contact_seen and carry_seen and adjacent_seen and game.cpu_contact_relocations >= 1 and count >= 19:
			break
	_check(progress_seen and contact_seen, "Live CPU draws progressively instead of instant mark creation")
	_check(not movement_error, "CPU never writes during physical travel")
	_check(not score_before_completion, "Incomplete CPU stroke cannot enter score registry")
	_check(carry_seen, "Live CPU carries chalk during actual navigation")
	_check(adjacent_seen, "CPU holds the writing posture between adjacent marks")
	_check(count >= 19 and game.cpu_contact_relocations >= 1, "CPU completes a patch and relocates before another patch")
	print("WRITING_CPU_COMPLETED=%d RELOCATIONS=%d MAX_CONTACT_ERROR_M=%.4f" % [count, game.cpu_contact_relocations, max_error])
	# Capture the robot without exposing any hidden marks in actual gameplay.
	if rendered:
		game.set_physics_process(false)
		game.set_process(false)
		var bot_pos: Vector3 = game.cpu_body.global_position
		game.camera.global_position = bot_pos + Vector3(1.4, 1.1, 2.2)
		game.camera.look_at(bot_pos + Vector3.UP * 0.15)
		robot.cancel_writing()
		robot.set_carrying_chalk(true)
		await _capture("05_robot_carry")
	# Actual rendered writing fixture may exit while the independent audio
	# mixer retains playback; keep strict leak detection and verify release.
	var audio_refs: Dictionary={}
	if rendered and is_instance_valid(game.soundscape):
		var sources: Array[Node]=game.soundscape.find_children("*","AudioStreamPlayer3D",true,false)
		sources.append_array(game.soundscape.find_children("*","AudioStreamPlayer",true,false))
		for source in sources:
			if source.stream!=null:
				audio_refs[str(source.name)+"/clip"]=weakref(source.stream)
			if source.has_stream_playback():
				audio_refs[str(source.name)+"/playback"]=weakref(source.get_stream_playback())
	game.queue_free()
	await process_frame
	if rendered:
		await process_frame
		var deadline := Time.get_ticks_msec()+350
		while Time.get_ticks_msec()<deadline:
			await process_frame
		var retained: Array[String]=[]
		for key in audio_refs:
			var reference := audio_refs[key] as WeakRef
			if reference.get_ref()!=null:
				retained.append(key)
		print("WRITING_AUDIO_RELEASE retained=",retained)
		_check(retained.is_empty(),"Rendered writing audio released")

# A high three-quarter view can conceal knees, feet and extreme torso
# folding. Capture the same committed pose from both lateral viewpoints
# and preserve the original gameplay-ray camera for subsequent actions.
func _capture_writing_profile(camera: Camera3D,human: CharacterRig3D,actor: CharacterBody3D,label: String) -> void:
	var original := camera.global_transform
	var processing := human.is_processing()
	human.set_process(false)
	var center := actor.global_position
	for side in [-1.0,1.0]:
		camera.global_position=center+Vector3(side*2.7,.32,.20)
		camera.look_at(center+Vector3.DOWN*.20)
		await _capture(label+"_profile_"+("left" if side<0.0 else "right"))
	camera.global_transform=original
	human.set_process(processing)

func _capture(label: String) -> void:
	if not rendered:
		return
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	_check(image != null and not image.is_empty() and image.save_png("res://3d-writing-frames/%s.png" % label) == OK, "Rendered screenshot: " + label)

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)
