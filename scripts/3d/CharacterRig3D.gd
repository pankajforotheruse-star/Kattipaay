class_name CharacterRig3D
extends Node3D
## Original articulated human and mechanical CPU. Drawing uses a two-link
## analytic arm solve driven by accepted physical chalk samples, not a timer.
const UPPER_ARM := 0.36
const LOWER_ARM := 0.35
const CHALK_LENGTH := 0.13
const CONTACT_REACH := 0.70
const MOVING_SPEED := 0.24
const NEARBY_GAP := 0.30
const HOVER_SECONDS := 0.32
const TIP_LIFT := 0.025

var left_arm: Node3D
var right_arm: Node3D
var left_leg: Node3D
var right_leg: Node3D
var stride := 0.0
var breathing := 0.0
var animation_blend := 0.0
var pose := "idle"
var activity := "idle"
var focus_point := Vector3.ZERO
var focus_left := 0.0
var pose_timer := 0.0
var torso: Node3D
var head: Node3D
var visual_root: Node3D
var elbows: Array[Node3D] = []
var knees: Array[Node3D] = []
var feet: Array[MeshInstance3D] = []
var chalk_tool: MeshInstance3D
var right_wrist: Node3D
var chalk_tip: Marker3D
var carrying_chalk := false
var writing_state := "idle"
var contact_active := false
var contact_point := Vector3.ZERO
var contact_normal := Vector3.UP
var stroke_tangent := Vector3.RIGHT
var hover_left := 0.0
var hand_lift := 0.0
var display_contact := Vector3.ZERO
var contact_initialized := false
var contact_error := 0.0
var ground_foot_targets: Array[Vector3] = [Vector3.INF, Vector3.INF]
var grounded_foot_count := 0
var production_human: ProductionHuman3D
var production_robot: ProductionRobot3D
var was_airborne := false
var landing_blend := 0.0
var air_pose_weight := 0.0
# Presentation-only fixed-tick handoff. Separate flag until the live
# animation path is qualified. Never feeds movement or chalk authority.
var terrain_visual_enabled := bool(ProjectSettings.get_setting("chalk_gaon/3d_terrain_visual_handoff",false))
var terrain_visual_support := NativeTerrainSupport3D.new()
var terrain_motion_valid := false
var terrain_physical_supported := false
var terrain_animation_grounded := false
var terrain_recent_step_ticks := 0
var terrain_jump_episode := false
var terrain_motion_sequence := 0
var right_shoulder_home := Vector3(0.26, 0.32, 0)
@export var opponent := false

func _ready() -> void:
	visual_root = Node3D.new()
	visual_root.name = "RobotBody" if opponent else "HumanBody"
	add_child(visual_root)
	torso = Node3D.new()
	torso.name = "UpperBody"
	visual_root.add_child(torso)
	head = Node3D.new()
	head.name = "HeadLook"
	torso.add_child(head)
	var cloth := _material(Color(0.19, 0.39, 0.43))
	var skin := _material(Color(0.58, 0.40, 0.28))
	var trousers := _material(Color(0.27, 0.26, 0.22))
	var shoes := _material(Color(0.12, 0.11, 0.10))
	var hair := _material(Color(0.09, 0.08, 0.07))
	var metal := _material(Color(0.67, 0.73, 0.77), 0.7)
	var dark_metal := _material(Color(0.12, 0.17, 0.21), 0.55)
	var accent := _material(Color(0.86, 0.39, 0.12), 0.35)
	var light := _material(Color(0.16, 0.90, 1.0))
	light.emission_enabled = true
	light.emission = Color(0.10, 0.85, 1.0)
	light.emission_energy_multiplier = 1.8
	if opponent:
		_part("RobotChest", _box(Vector3(0.48, 0.50, 0.30)), Vector3(0, 0.12, 0), metal, torso)
		_part("ChestInset", _box(Vector3(0.31, 0.32, 0.065)), Vector3(0, 0.12, -0.17), dark_metal, torso)
		_part("PowerCore", _sphere(0.07), Vector3(0, 0.15, -0.21), light, torso)
		_part("RobotWaist", _box(Vector3(0.36, 0.20, 0.26)), Vector3(0, -0.18, 0), dark_metal, torso)
		for panel_index in range(4):
			_part("CoolingFin", _box(Vector3(0.25, 0.025, 0.035)), Vector3(0, -0.02 + panel_index * 0.075, 0.17), dark_metal, torso)
		for side in [-1, 1]:
			_part("ShoulderAccent", _box(Vector3(0.08, 0.12, 0.20)), Vector3(float(side) * 0.25, 0.25, 0), accent, torso)
		_part("HeadHousing", _box(Vector3(0.38, 0.28, 0.31)), Vector3(0, 0.65, 0), metal, head)
		_part("OpticalVisor", _box(Vector3(0.32, 0.11, 0.045)), Vector3(0, 0.67, -0.17), dark_metal, head)
		_part("OpticalStrip", _box(Vector3(0.24, 0.045, 0.028)), Vector3(0, 0.67, -0.20), light, head)
		_part("Antenna", _capsule(0.017, 0.17), Vector3(0.12, 0.86, 0), dark_metal, head)
		_part("AntennaLight", _sphere(0.032), Vector3(0.12, 0.95, 0), accent, head)
	else:
		_part("Shirt", CharacterSurfaces3D.human_shirt(), Vector3.ZERO, cloth, torso)
		_part("ShirtPlacket", _box(Vector3(0.035, 0.32, 0.012)), Vector3(0, 0.09, -0.145), cloth, torso)
		for button_index in range(3):
			_part("ShirtButton", _sphere(0.009), Vector3(0, -0.02 + button_index * 0.09, -0.153), shoes, torso)
		_part("Neck", _capsule(0.082, 0.16), Vector3(0, 0.43, 0), skin, torso)
		_part("Face", CharacterSurfaces3D.human_head(), Vector3(0, 0.63, 0), skin, head)
		_part("Hair", CharacterSurfaces3D.human_hair(), Vector3(0, 0.72, 0.0), hair, head)
		_part("LowerLip", _capsule(0.012, 0.062), Vector3(0, 0.54, -0.141), _material(Color(0.38, 0.20, 0.15)), head).rotation.z = PI * 0.5
		_part("Nose", _sphere(0.035), Vector3(0, 0.62, -0.17), skin, head)
		_part("Collar", _capsule(0.12, 0.25), Vector3(0, 0.37, 0), trousers, torso)
		_part("Belt", _box(Vector3(0.35, 0.07, 0.25)), Vector3(0, -0.20, 0), shoes, torso)
		for side in [-1, 1]:
			_part("EyeWhite", _sphere(0.022), Vector3(float(side) * 0.058, 0.65, -0.135), _material(Color(0.86, 0.82, 0.72)), head)
			_part("Eye", _sphere(0.011), Vector3(float(side) * 0.058, 0.65, -0.153), hair, head)
			_part("Eyebrow", _capsule(0.012, 0.064), Vector3(float(side) * 0.058, 0.69, -0.137), hair, head).rotation.z = PI * 0.5
			_part("Ear", _sphere(0.037), Vector3(float(side) * 0.17, 0.62, 0), skin, head)
	for side in [-1, 1]:
		var sign_side := float(side)
		var arm := Node3D.new()
		arm.position = Vector3(sign_side * right_shoulder_home.x, right_shoulder_home.y, 0)
		torso.add_child(arm)
		if opponent:
			_part("ShoulderJoint", _sphere(0.105), Vector3.ZERO, dark_metal, arm)
			_part("UpperArmPlating", _box(Vector3(0.13, 0.27, 0.13)), Vector3(0, -0.17, 0), metal, arm)
		else:
			_part("Sleeve", _capsule(0.095, 0.22), Vector3(0, -0.10, 0), cloth, arm)
			_part("UpperArm", _capsule(0.069, 0.20), Vector3(0, -0.25, 0), skin, arm)
		var elbow := Node3D.new()
		elbow.position.y = -UPPER_ARM
		arm.add_child(elbow)
		elbows.append(elbow)
		if opponent:
			_part("ElbowJoint", _sphere(0.073), Vector3.ZERO, dark_metal, elbow)
			_part("ForearmPlating", _box(Vector3(0.13, 0.25, 0.14)), Vector3(0, -0.14, 0), metal, elbow)
			_part("ForearmAccent", _box(Vector3(0.135, 0.055, 0.145)), Vector3(0, -0.22, 0), accent, elbow)
		else:
			_part("Forearm", _capsule(0.064, 0.29), Vector3(0, -0.15, 0), skin, elbow)
		var wrist := Node3D.new()
		wrist.position.y = -LOWER_ARM
		elbow.add_child(wrist)
		_part("Palm", _box(Vector3(0.083, 0.083, 0.055)), Vector3(0, 0.018, 0.018), metal if opponent else skin, wrist)
		# Thumb and index pinch the shaft; curled middle finger supports it.
		_part("Thumb", _capsule(0.019, 0.066), Vector3(-0.027, -0.011, -0.010), dark_metal if opponent else skin, wrist).rotation.z = -0.40
		_part("IndexFinger", _capsule(0.017, 0.071), Vector3(0.028, -0.014, -0.012), dark_metal if opponent else skin, wrist).rotation.z = 0.29
		_part("MiddleFinger", _capsule(0.016, 0.055), Vector3(0.014, 0.007, -0.034), dark_metal if opponent else skin, wrist).rotation.x = 0.72
		_part("CurledFingers", _capsule(0.021, 0.058), Vector3(0.038, 0.023, 0.021), dark_metal if opponent else skin, wrist)
		if side > 0:
			right_wrist = wrist
			var chalk := CylinderMesh.new()
			chalk.top_radius = 0.013
			chalk.bottom_radius = 0.011
			chalk.height = CHALK_LENGTH
			chalk.radial_segments = 10
			chalk_tool = _part("PinchedChalk", chalk, Vector3(0, -0.035, -0.021), _material(Color(0.98, 0.94, 0.81)), wrist)
			chalk_tip = Marker3D.new()
			chalk_tip.name = "ChalkContactTip"
			chalk_tip.position = chalk_tool.position + Vector3.DOWN * CHALK_LENGTH * 0.5
			wrist.add_child(chalk_tip)
			chalk_tool.hide()
		var leg := Node3D.new()
		leg.position = Vector3(sign_side * 0.135, -0.26, 0)
		visual_root.add_child(leg)
		_part("Thigh", _box(Vector3(0.15, 0.29, 0.15)) if opponent else CharacterSurfaces3D.trouser_leg(), Vector3(0, -0.14, 0), metal if opponent else trousers, leg)
		var knee := Node3D.new()
		knee.position.y = -0.29
		leg.add_child(knee)
		knees.append(knee)
		if opponent:
			_part("KneeJoint", _sphere(0.08), Vector3.ZERO, dark_metal, knee)
		_part("Shin", _box(Vector3(0.13, 0.25, 0.14)) if opponent else _capsule(0.084, 0.27), Vector3(0, -0.12, 0), metal if opponent else trousers, knee)
		feet.append(_part("Foot", _box(Vector3(0.17, 0.12, 0.26)), Vector3(0, -0.26, -0.055), dark_metal if opponent else shoes, knee))
		if side < 0:
			left_arm = arm
			left_leg = leg
		else:
			right_arm = arm
			right_leg = leg
	# The old geometry is a physical contact/pose driver. Hide it only after
	# the actual imported skinned model has validated its joints and clips.
	if not opponent and ResourceLoader.exists(ProductionHuman3D.ASSET):
		var candidate: ProductionHuman3D
		if terrain_visual_enabled and bool(ProjectSettings.get_setting("chalk_gaon/3d_directional_human_candidate",false)):
			candidate=DirectionalHumanCandidate3D.new()
		else:
			candidate=ProductionHuman3D.new()
		candidate.name = "ProductionSkinnedHuman"
		add_child(candidate)
		var ok := candidate.install()
		if not ok and candidate is DirectionalHumanCandidate3D:
			# Visible diagnostic; qualification explicitly requires the new
			# model and cannot pass through this legacy fallback.
			push_warning("Directional human candidate rejected; retaining existing human")
			candidate.free()
			candidate=ProductionHuman3D.new()
			candidate.name="ProductionSkinnedHuman"
			add_child(candidate)
			ok=candidate.install()
		if ok:
			production_human = candidate
			for node in visual_root.find_children("*", "MeshInstance3D", true, false):
				if node != chalk_tool:
					(node as MeshInstance3D).hide()
		else:
			candidate.queue_free()
	elif opponent and ResourceLoader.exists(ProductionRobot3D.ROBOT_ASSET):
		var candidate := ProductionRobot3D.new()
		candidate.name = "ProductionSkinnedRobot"
		add_child(candidate)
		if candidate.install():
			production_robot = candidate
			for node in visual_root.find_children("*", "MeshInstance3D", true, false):
				if node != chalk_tool:
					(node as MeshInstance3D).hide()
		else:
			candidate.queue_free()

## Local writing envelope, same for human and robot; the 3.5m eye/raycast
## ceiling remains a separate rule. Ground contact uses a bent stance.
## One movement exclusion rule for visible writing and actual scoring.
## Native velocity may be clipped to zero after a manual step or slide;
## accepted displacement is independently authoritative as well.
static func actor_is_moving(actor: CharacterBody3D) -> bool:
	if not is_instance_valid(actor):
		return true
	var actual: Vector3=actor.get_meta("actual_planar_velocity",actor.get_real_velocity())
	if not actual.is_finite() or not actor.velocity.is_finite():
		return true
	return Vector2(actor.velocity.x,actor.velocity.z).length()>MOVING_SPEED or Vector2(actual.x,actual.z).length()>MOVING_SPEED or absf(actor.velocity.y)>.8

static func can_reach_contact(actor_position: Vector3, point: Vector3) -> bool:
	var relative := point - actor_position
	var planar := Vector2(relative.x, relative.z).length()
	return planar <= CONTACT_REACH and relative.y >= -1.02 and relative.y <= 0.91

func set_carrying_chalk(active: bool) -> void:
	carrying_chalk = active
	if not active:
		cancel_writing()

func set_chalk_contact(point: Vector3, normal: Vector3) -> void:
	if not carrying_chalk:
		carrying_chalk = true
	var direction := point - contact_point
	if writing_state == "idle" or writing_state == "carry" or direction.length() > NEARBY_GAP:
		stroke_tangent = normal.cross(Vector3.UP).normalized()
		if stroke_tangent.length_squared() < 0.01:
			stroke_tangent = Vector3.RIGHT
	elif direction.length_squared() > 0.00001:
		var tangent := direction.slide(normal.normalized()).normalized()
		if tangent.length_squared() > 0.01:
			stroke_tangent = tangent
	if not contact_initialized or writing_state == "carry" or writing_state == "idle":
		display_contact = point
		contact_initialized = true
	contact_point = point
	contact_normal = normal.normalized()
	contact_active = true
	hover_left = HOVER_SECONDS
	hand_lift = 0.0
	writing_state = "contact"

func prepare_chalk_contact(point: Vector3, normal: Vector3) -> void:
	if contact_active:
		return
	carrying_chalk = true
	if not contact_initialized or writing_state == "idle" or writing_state == "carry":
		display_contact = point
		contact_initialized = true
		stroke_tangent = normal.cross(Vector3.UP).normalized()
		if stroke_tangent.length_squared() < 0.01:
			stroke_tangent = Vector3.RIGHT
	contact_point = point
	contact_normal = normal.normalized()
	hover_left = HOVER_SECONDS
	writing_state = "hover"

func end_chalk_contact() -> void:
	if contact_active:
		contact_active = false
		hover_left = HOVER_SECONDS
		writing_state = "hover"

func cancel_writing() -> void:
	contact_active = false
	hover_left = 0.0
	hand_lift = 0.0
	contact_initialized = false
	writing_state = "carry" if carrying_chalk else "idle"

func set_pose(action: String, seconds: float = 0.35) -> void:
	# Drawing poses are exclusively controlled by actual accepted contacts.
	if action == "draw":
		return
	cancel_writing()
	pose = action
	pose_timer = maxf(seconds, 0.0)

func focus_on(point: Vector3, seconds: float) -> void:
	focus_point = point
	focus_left = maxf(seconds, 0.0)

## A forward gait must face accepted travel. View/inspection targets may
## control the stationary pose, but cannot override a moving body heading.
static func travel_facing(actual_velocity: Vector3, stationary_facing: Vector3) -> Vector3:
	var planar := Vector3(actual_velocity.x, 0, actual_velocity.z)
	if planar.is_finite() and planar.length_squared() > MOVING_SPEED * MOVING_SPEED:
		return planar
	return Vector3(stationary_facing.x, 0, stationary_facing.z) if stationary_facing.is_finite() else Vector3.ZERO

## Publish only the final committed physics result, once per fixed tick.
## Real foot IK uses actual support; a short-drop override is gait-only.
func accept_terrain_motion(result: Dictionary, velocity: Vector3, jumped: bool, delta: float) -> void:
	if not terrain_visual_enabled:
		return
	var actor := get_parent() as CharacterBody3D
	if actor==null or result.is_empty() or not velocity.is_finite() or not is_finite(delta) or delta<=0.0:
		reset_terrain_motion()
		return
	terrain_motion_valid=true
	terrain_motion_sequence+=1
	terrain_physical_supported=bool(result.get("supported",false))
	if jumped:
		terrain_jump_episode=true
	elif terrain_physical_supported:
		terrain_jump_episode=false
	terrain_recent_step_ticks=3 if bool(result.get("stepped",false)) else maxi(0,terrain_recent_step_ticks-1)
	var reference_y := actor.global_position.y-.85
	# Both production capsules use the same bottom height even when the
	# human crouches (the shorter capsule is shifted downward).
	var speed := Vector2(velocity.x,velocity.z).length()
	var gait := "idle"
	if bool(actor.get_meta("crouched",false)):
		gait="crouch"
	elif speed>=MOVING_SPEED:
		gait="walk" if speed<3.0 else "jog"
	var rejected := not bool(result.get("accepted",false))
	terrain_animation_grounded=terrain_visual_support.visual_grounded_for_short_drop(actor,reference_y,terrain_physical_supported,terrain_jump_episode or rejected,terrain_recent_step_ticks>0,velocity,actor.velocity.y,gait,delta)

func reset_terrain_motion() -> void:
	if not terrain_visual_enabled:
		return
	terrain_visual_support.reset_short_drop()
	terrain_motion_valid=false
	terrain_physical_supported=false
	terrain_animation_grounded=false
	terrain_recent_step_ticks=0
	terrain_jump_episode=false
	was_airborne=false
	air_pose_weight=0.0
	landing_blend=0.0
	ground_foot_targets=[Vector3.INF,Vector3.INF]
	if production_human is DirectionalHumanCandidate3D:
		production_human.reset_authored_motion()

func _process(delta: float) -> void:
	var actor := get_parent() as CharacterBody3D
	if actor == null:
		return
	var actual_velocity: Vector3 = actor.get_meta("actual_planar_velocity", actor.get_real_velocity())
	# Intent still cancels writing; authored gait is driven by actual travel.
	var moving := actor_is_moving(actor)
	if moving or not carrying_chalk or (contact_active and not can_reach_contact(actor.global_position, contact_point)):
		cancel_writing()
	elif not contact_active and hover_left > 0.0:
		hover_left = maxf(0.0, hover_left - delta)
		writing_state = "hover" if hover_left > 0.0 else "carry"
	var writing := carrying_chalk and (contact_active or hover_left > 0.0) and not moving
	focus_left = maxf(0.0, focus_left - delta)
	var stationary_facing := Vector3.ZERO
	if focus_left > 0.0:
		stationary_facing = focus_point - actor.global_position
	elif actor.has_meta("view_yaw"):
		var aim_yaw := float(actor.get_meta("view_yaw"))
		stationary_facing = Vector3(-sin(aim_yaw), 0, -cos(aim_yaw))
	var facing := (contact_point - actor.global_position) if writing else travel_facing(actual_velocity, stationary_facing)
	# The eight-way human candidate uses independent view-facing and
	# accepted travel. Otherwise the travel-facing proxy can only select
	# forward clips. Preserve writing target and action focus precedence.
	if production_human is DirectionalHumanCandidate3D and not writing and focus_left<=0.0 and actor.has_meta("view_yaw"):
		var aim := float(actor.get_meta("view_yaw"))
		facing=Vector3(-sin(aim),0,-cos(aim))
	facing.y = 0
	if facing.length_squared() > 0.001:
		var desired := atan2(-facing.x, -facing.z)
		rotation.y = lerp_angle(rotation.y, desired, 1.0 - exp(- (24.0 if writing else 10.0) * delta))
	# Cadence derives from actual displacement speed, not a rapid timed arm
	# swing. A two-step cycle covers roughly 1.5m walking / 3m running.
	var gait_speed := Vector2(actual_velocity.x, actual_velocity.z).length() if moving else 0.0
	var pace := clampf(gait_speed / 5.0, 0.0, 1.5)
	animation_blend = lerpf(animation_blend, pace, 1.0 - exp(-8.0 * delta))
	var cycle_length := lerpf(1.5, 3.0, clampf(gait_speed / 5.0, 0.0, 1.0))
	stride += gait_speed * delta * TAU / (cycle_length * 3.1)
	var visual_grounded := terrain_animation_grounded if terrain_visual_enabled and terrain_motion_valid else actor.is_on_floor()
	var airborne := not visual_grounded and (was_airborne or absf(actor.velocity.y) > 0.8)
	if terrain_visual_enabled and terrain_motion_valid and terrain_jump_episode and not terrain_physical_supported:
		airborne=true
	if was_airborne and visual_grounded:
		landing_blend = 1.0
	was_airborne = airborne
	air_pose_weight = move_toward(air_pose_weight, 1.0 if airborne else 0.0, delta * (9.0 if airborne else 7.0))
	landing_blend = move_toward(landing_blend, 0.0, delta * 5.0)
	breathing += delta * 1.65
	var swing := sin(stride * 3.1) * 0.54 * minf(animation_blend, 1.0)
	var crouch_amount := 1.0 if bool(actor.get_meta("crouched", false)) else landing_blend * 0.24
	var lean := 0.0
	var crouch_angle := 0.95 * crouch_amount
	if writing:
		var relative_y := contact_point.y - actor.global_position.y
		crouch_amount = maxf(crouch_amount, clampf((0.26 - relative_y) / 1.0, 0.0, 1.0))
		crouch_angle = 1.29 * crouch_amount
		lean = 0.08 + 0.09 * crouch_amount
	var stance_y := -0.58 * (1.0 - cos(crouch_angle))
	visual_root.position.y = lerpf(visual_root.position.y, stance_y + (0.0 if writing else 0.025 * sin(stride * 6.2) * minf(animation_blend, 1.0)), 1.0 - exp(-18.0 * delta))
	torso.position.z = lerpf(torso.position.z, -lean, 1.0 - exp(-18.0 * delta))
	torso.rotation.x = lerpf(torso.rotation.x, -0.74 * crouch_amount if writing else -0.18 * crouch_amount, 1.0 - exp(-10.0 * delta))
	head.rotation.x = lerpf(head.rotation.x, 0.30 * crouch_amount if writing else (0.25 if pose == "lose" else 0.0), 1.0 - exp(-12.0 * delta))
	head.rotation.y = lerpf(head.rotation.y, 0.0 if writing else sin(breathing * 0.5) * 0.06, 1.0 - exp(-8.0 * delta))
	left_leg.rotation.x = lerpf(left_leg.rotation.x, swing - crouch_angle, 1.0 - exp(-12.0 * delta))
	right_leg.rotation.x = lerpf(right_leg.rotation.x, -swing - crouch_angle, 1.0 - exp(-12.0 * delta))
	var left_target := -swing * 0.78
	var right_target := swing * 0.78
	if air_pose_weight > 0.0:
		# Keep the jump pose at the apex, with a continuous landing release.
		left_leg.rotation.x = lerpf(left_leg.rotation.x, -0.28, air_pose_weight * (1.0 - exp(-12.0 * delta)))
		right_leg.rotation.x = lerpf(right_leg.rotation.x, -0.40, air_pose_weight * (1.0 - exp(-12.0 * delta)))
		left_target = lerpf(left_target, -0.36, air_pose_weight)
		right_target = lerpf(right_target, -0.22, air_pose_weight)
	if activity == "search" and not writing:
		head.rotation.y = lerpf(head.rotation.y, sin(breathing * 2.4) * 0.32, 1.0 - exp(-10.0 * delta))
		left_target -= 0.15
		right_target -= 0.2
	elif activity == "defend" and not moving:
		left_target = -0.35
		right_target = -0.35
	if not writing and focus_left > 0.0:
		var look_delta := focus_point - head.global_position
		head.rotation.x = lerpf(head.rotation.x, clampf(atan2(-look_delta.y, maxf(0.1, Vector2(look_delta.x, look_delta.z).length())), -0.55, 0.75), 1.0 - exp(-12.0 * delta))
	if pose_timer > 0.0:
		pose_timer -= delta
		match pose:
			"inspect":
				right_target = -0.9
				left_target = -0.5
			"strike":
				right_target = -1.6 + sin((0.35 - pose_timer) * 15.0) * 0.5
			"argue":
				right_target = -1.2 + sin(breathing * 7.0) * 0.4
				left_target = -0.9
			"coin":
				right_target = -0.9
			"win":
				right_target = -2.35
				left_target = -2.35
	else:
		pose = "idle"
	if carrying_chalk and pose == "idle":
		right_target = -0.36 + swing * 0.12
	left_arm.rotation.x = lerpf(left_arm.rotation.x, -0.20 if writing else left_target, 1.0 - exp(-12.0 * delta))
	for i in range(knees.size()):
		var knee_target := 2.0 * crouch_angle + maxf(0.0, (-swing if i == 0 else swing)) * 0.9
		knee_target = lerpf(knee_target, 0.72 if i == 0 else 0.94, air_pose_weight)
		knees[i].rotation.x = lerpf(knees[i].rotation.x, knee_target, 1.0 - exp(-18.0 * delta))
		feet[i].rotation.x = lerpf(feet[i].rotation.x, -crouch_angle, 1.0 - exp(-18.0 * delta))
	_update_grounded_feet(actor, moving and not writing and crouch_amount < 0.1, delta)
	elbows[0].rotation.x = lerpf(elbows[0].rotation.x, -0.14 - absf(swing) * 0.45, 1.0 - exp(-12.0 * delta))
	if writing:
		hand_lift = move_toward(hand_lift, 0.0 if contact_active else TIP_LIFT, delta * 0.8)
		# During a mark the tip follows accepted samples exactly; between nearby
		# marks, glide laterally with only a tiny clearance above the surface.
		display_contact = contact_point if contact_active else display_contact.lerp(contact_point, 1.0 - exp(-32.0 * delta))
		_solve_writing_arm(display_contact + contact_normal * hand_lift)
	else:
		contact_error = 0.0
		var blend := 1.0 - exp(-14.0 * delta)
		right_arm.quaternion = right_arm.quaternion.slerp(Quaternion(Vector3.RIGHT, right_target), blend)
		elbows[1].quaternion = elbows[1].quaternion.slerp(Quaternion(Vector3.RIGHT, -0.65 if carrying_chalk else (-0.4 if pose != "idle" else -0.14)), blend)
		right_wrist.quaternion = right_wrist.quaternion.slerp(Quaternion(Vector3.FORWARD, 0.15 if carrying_chalk else 0.0), blend)
	chalk_tool.visible = carrying_chalk
	# The imported carry pose may move the visual tool to its own hand.
	# Restore the fixed local contact-tool transform before each writing pose.
	chalk_tool.transform = Transform3D(Basis.IDENTITY, Vector3(0,-0.035,-0.021))
	if is_instance_valid(production_human):
		production_human.update_from_proxy(self, delta, moving, writing)
	if is_instance_valid(production_robot):
		production_robot.update_from_proxy(self, delta, moving, writing)

func _solve_writing_arm(tip_target: Vector3) -> void:
	# The shaft is tilted like a pencil. Offset the grip by the real tip
	# transform, then solve shoulder/elbow/wrist with fixed bone lengths.
	var shaft_up := (contact_normal * 0.82 - stroke_tangent * 0.57).normalized()
	var wrist_basis := _basis_with_y(shaft_up, global_transform.basis.x)
	var wrist_goal := tip_target - wrist_basis * chalk_tip.position
	var shoulder := right_arm.global_position
	var difference := wrist_goal - shoulder
	var distance := clampf(difference.length(), 0.035, UPPER_ARM + LOWER_ARM - 0.002)
	var direction := difference.normalized()
	if direction.length_squared() < 0.01:
		direction = -global_transform.basis.z
	var elbow_plane := (global_transform.basis.x * 0.75 + Vector3.DOWN * 0.65).slide(direction).normalized()
	if elbow_plane.length_squared() < 0.01:
		elbow_plane = Vector3.FORWARD.slide(direction).normalized()
	var along := (UPPER_ARM * UPPER_ARM - LOWER_ARM * LOWER_ARM + distance * distance) / (2.0 * distance)
	var bend := sqrt(maxf(0.0, UPPER_ARM * UPPER_ARM - along * along))
	var elbow_point := shoulder + direction * along + elbow_plane * bend
	var wrist_point := shoulder + direction * distance
	right_arm.global_basis = _basis_with_y((shoulder - elbow_point).normalized(), global_transform.basis.x)
	elbows[1].global_basis = _basis_with_y((elbow_point - wrist_point).normalized(), global_transform.basis.x)
	right_wrist.global_basis = wrist_basis
	contact_error = chalk_tip.global_position.distance_to(tip_target)

func _basis_with_y(axis: Vector3, preferred_x: Vector3) -> Basis:
	var y := axis.normalized()
	var x := preferred_x.slide(y).normalized()
	if x.length_squared() < 0.01:
		x = Vector3.FORWARD.slide(y).normalized()
	if x.length_squared() < 0.01:
		x = Vector3.UP.slide(y).normalized()
	return Basis(x, y, x.cross(y).normalized()).orthonormalized()

func _part(label: String, shape: Mesh, at: Vector3, paint: Material, parent_node: Node3D) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = label
	instance.mesh = shape
	instance.position = at
	instance.material_override = paint
	parent_node.add_child(instance)
	return instance

func _box(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh

func _capsule(radius: float, height: float) -> CapsuleMesh:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = maxf(height, radius * 2.0)
	return mesh

func _sphere(radius: float) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	return mesh

func _material(color: Color, metallic: float = 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.metallic = metallic
	mat.roughness = 0.38 if metallic > 0.0 else 0.91
	# Profile surfaces are closed at tiny terminal rings and use explicit normals.
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat

## Terrain-aware stance correction. The locomotion animation owns the swing
## foot; stance feet are projected onto real ground and use a fixed-length
## two-link leg solve, never moving the physics actor or drawing hand.
func _update_grounded_feet(actor: CharacterBody3D, walking: bool, delta: float) -> void:
	grounded_foot_count = 0
	var supported := terrain_physical_supported if terrain_visual_enabled and terrain_motion_valid else actor.is_on_floor()
	if not walking or not supported:
		ground_foot_targets = [Vector3.INF, Vector3.INF]
		return
	var physics := get_world_3d().direct_space_state
	var legs: Array[Node3D] = [left_leg, right_leg]
	var forward := -global_basis.z.normalized()
	for i in range(2):
		var stance := cos(stride * 3.1 + float(i) * PI) > -0.1
		if not stance:
			ground_foot_targets[i] = Vector3.INF
			continue
		var hip := legs[i].global_position
		var foot := feet[i].global_position
		var query := PhysicsRayQueryParameters3D.create(foot + Vector3.UP * 0.35, foot + Vector3.DOWN * 0.42, 1, [actor.get_rid()])
		var hit := physics.intersect_ray(query)
		if hit.is_empty():
			ground_foot_targets[i] = Vector3.INF
			continue
		var normal: Vector3 = hit["normal"]
		if normal.y < 0.6:
			continue
		var candidate: Vector3 = hit["position"] + normal * 0.065
		# Retain a plant in world coordinates until it would overextend the
		# leg. At sprint speed, release earlier instead of dragging the shoe.
		var target := ground_foot_targets[i]
		if target == Vector3.INF or hip.distance_to(target) > 0.56 or absf(target.y - candidate.y) > 0.12:
			target = candidate
		else:
			target.y = lerpf(target.y, candidate.y, minf(1.0, delta * 10.0))
		ground_foot_targets[i] = target
		var ankle := target - forward * 0.055
		var offset := ankle - hip
		var distance := offset.length()
		if distance < 0.07 or distance > 0.57:
			continue
		var direction := offset / distance
		var bend_direction := forward.slide(direction).normalized()
		if bend_direction.length_squared() < 0.01:
			continue
		var upper := 0.29
		var lower := 0.26
		var length := clampf(distance, 0.06, upper + lower - 0.002)
		var along := (upper * upper - lower * lower + length * length) / (2.0 * length)
		var bend := sqrt(maxf(0.0, upper * upper - along * along))
		var knee := hip + direction * along + bend_direction * bend
		var end := hip + direction * length
		legs[i].global_basis = _basis_with_y((hip - knee).normalized(), global_basis.x)
		knees[i].global_basis = _basis_with_y((knee - end).normalized(), global_basis.x)
		feet[i].global_basis = _basis_with_y(normal, global_basis.x)
		grounded_foot_count += 1
