class_name ProductionHuman3D
extends Node3D
## A skinned visual actor is independent of the authoritative physics and
## chalk-contact rig. Native captured idle/walk animations are blended, and
## the actual imported arm is solved against the same physical grip target.
const ASSET := "res://assets/3d/production/human.glb"
var skeleton: Skeleton3D
var player: AnimationPlayer
var bones: Dictionary = {}
var clips: Dictionary = {}
var current_clip := ""
var base_y := 0.0
var grip_error := INF
var carry_grip_error := INF
var carry_anchor := Vector3.ZERO
var finger_contact_error := INF
var mesh_count := 0
var installed := false
# Preserve animation-owned local rotations separately from procedural overrides.
var native_rotations: Dictionary = {}
var leg_pose_weight := 0.0
var fast_gait := false
var gait_active := false

func _load_model_scene(path: String) -> Node3D:
	if not ResourceLoader.exists(path):
		return null
	var packed := ResourceLoader.load(path) as PackedScene
	return packed.instantiate() as Node3D if packed!=null else null

func _install_rejected(reason: String) -> bool:
	print("SKIN_INSTALL_REJECTED path=",_asset_path()," reason=",reason)
	return false

func install() -> bool:
	var path := _asset_path()
	var imported := _load_model_scene(path)
	if imported == null:
		return _install_rejected("model scene unavailable")
	add_child(imported)
	var skeletons := imported.find_children("*", "Skeleton3D", true, false)
	var players := imported.find_children("*", "AnimationPlayer", true, false)
	if skeletons.size() != 1 or players.is_empty():
		return _install_rejected("skeletons=%d players=%d" % [skeletons.size(),players.size()])
	skeleton = skeletons[0] as Skeleton3D
	player = players[0] as AnimationPlayer
	for i in range(skeleton.get_bone_count()):
		var key := _normalize(skeleton.get_bone_name(i))
		bones[key] = i
	var aliases := _bone_aliases()
	for canonical in aliases:
		for variant in aliases[canonical]:
			var normalized := _normalize(str(variant))
			if bones.has(normalized):
				bones[canonical] = bones[normalized]
				break
	for key in ["hips","spine","head","leftarm","leftforearm","lefthand","rightarm","rightforearm","righthand","leftupleg","leftleg","leftfoot","rightupleg","rightleg","rightfoot"]:
		if not bones.has(key):
			push_warning("Production human missing required bone: " + key)
			return false
	for name in player.get_animation_list():
		clips[String(name).get_file().to_lower()] = name
	var clip_aliases := _clip_aliases()
	for canonical in clip_aliases:
		if clips.has(clip_aliases[canonical]):
			clips[canonical] = clips[clip_aliases[canonical]]
	if not clips.has("idle") or not clips.has("walk"):
		return _install_rejected("idle/walk aliases missing; clips="+str(clips.keys()))
	var bounds := AABB()
	var have_bounds := false
	for node in imported.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.mesh == null or not mesh.is_visible_in_tree() or mesh.skin == null:
			continue
		mesh_count += 1
		var local_box := (global_transform.affine_inverse() * mesh.global_transform) * mesh.get_aabb()
		bounds = bounds.merge(local_box) if have_bounds else local_box
		have_bounds = true
	if not have_bounds or bounds.size.y < 0.4 or mesh_count < 1:
		return _install_rejected("invalid visible skinned bounds="+str(bounds)+" count="+str(mesh_count))
	var ratio := 1.74 / bounds.size.y
	scale = Vector3.ONE * ratio
	# Source avatar-studio asset faces +Z; gameplay rig faces -Z.
	rotation.y = _asset_forward_yaw()
	base_y = -0.85 - bounds.position.y * ratio
	position.y = base_y
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for key in ["idle","walk"]:
		player.get_animation(clips[key]).loop_mode = Animation.LOOP_LINEAR
	installed = true
	_play("idle")
	player.advance(0.0)
	print("PRODUCTION_HUMAN_INSTALLED bones=%d skins=%d clips=%s" % [skeleton.get_bone_count(),mesh_count,str(clips.keys())])
	return true

func _normalize(value: String) -> String:
	return value.to_lower().replace("mixamorig","").replace(":","").replace("_","").replace(".","").replace(" ","")

func _play(key: String) -> void:
	if not clips.has(key):
		key = "idle"
	if current_clip == key:
		return
	current_clip = key
	player.play(clips[key], 0.20)

func update_from_proxy(proxy: Node3D, delta: float, moving: bool, writing: bool) -> void:
	if not installed:
		return
	var actor := proxy.get_parent() as CharacterBody3D
	if actor == null:
		return
	var real: Vector3 = actor.get_meta("actual_planar_velocity", actor.get_real_velocity())
	var speed := Vector2(real.x, real.z).length()
	var proxy_root := proxy.get("visual_root") as Node3D
	var torso := proxy.get("torso") as Node3D
	var head := proxy.get("head") as Node3D
	var carried := bool(proxy.get("carrying_chalk"))
	var action := str(proxy.get("pose"))
	# Hysteresis keeps clips stable during acceleration and braking.
	fast_gait = not _native_legs_at_speed(speed)
	gait_active = speed > (0.18 if gait_active else 0.32)
	var air_weight := float(proxy.get("air_pose_weight"))
	var landing := float(proxy.get("landing_blend"))
	var authored := _uses_authored_locomotion(proxy)
	var procedural_legs := writing or (not authored and (fast_gait or bool(actor.get_meta("crouched",false)) or air_weight > 0.01 or landing > 0.01))
	var target_weight := 1.0 if procedural_legs else 0.0
	# Chalk contact must remain exact; ordinary locomotion blends in and out.
	leg_pose_weight = 1.0 if writing else move_toward(leg_pose_weight, target_weight, delta * 7.0)
	var clip := "walk" if gait_active and not procedural_legs else "idle"
	if not writing and not moving and action == "argue" and clips.has("argue"):
		clip = "argue"
	elif not writing and not moving and action == "win" and clips.has("cheer"):
		clip = "cheer"
	position.y = base_y + proxy_root.position.y * leg_pose_weight
	# Preserve the legacy evaluation order when the authored path is off.
	if not authored:
		_play(clip)
		player.speed_scale = _gait_playback_rate(speed) if clip == "walk" else 1.0
	# Restore only channels touched by our IK before evaluating the next clip.
	# Untracked animation channels must not accumulate procedural rotations.
	for index in native_rotations:
		skeleton.set_bone_pose_rotation(int(index), native_rotations[index])
	native_rotations.clear()
	if authored:
		if not _advance_authored_locomotion(proxy,delta,real,writing):
			push_error("Live authored locomotion failed")
			return
	else:
		player.advance(delta)
	if leg_pose_weight > 0.0:
		_align("spine","head",torso.global_basis.y, leg_pose_weight)
		_align("leftupleg","leftleg",_direction(proxy.get("left_leg"),proxy.get("knees")[0]), leg_pose_weight)
		_align("leftleg","leftfoot",_direction(proxy.get("knees")[0],proxy.get("feet")[0]), leg_pose_weight)
		_align("rightupleg","rightleg",_direction(proxy.get("right_leg"),proxy.get("knees")[1]), leg_pose_weight)
		_align("rightleg","rightfoot",_direction(proxy.get("knees")[1],proxy.get("feet")[1]), leg_pose_weight)
	if authored:
		_prepare_authored_writing(proxy,delta,writing)
		_apply_authored_feet(proxy,delta,moving,writing)
		_apply_authored_action(proxy,delta,moving,writing)
	if writing or action in ["inspect","strike","coin"]:
		_align("leftarm","leftforearm",_direction(proxy.get("left_arm"),proxy.get("elbows")[0]))
		var left_elbow := proxy.get("elbows")[0] as Node3D
		_align("leftforearm","lefthand",-left_elbow.global_basis.y)
	var wrist := proxy.get("right_wrist") as Node3D
	var elbow := proxy.get("elbows")[1] as Node3D
	var chalk := proxy.get("chalk_tool") as MeshInstance3D
	if writing or action in ["inspect","strike","coin"]:
		_solve_grip(wrist,elbow)
		if carried:
			_pinch_chalk(chalk.global_position, chalk.global_basis.x.normalized())
	elif carried:
		# Carry follows the new skeleton's own arm lengths and actual hand.
		# Never stretch a differently proportioned arm toward the old rig.
		_align("rightarm","rightforearm",_direction(proxy.get("right_arm"),elbow))
		_align("rightforearm","righthand",-elbow.global_basis.y)
		if bones.has("righthandmiddle1"):
			_align("righthand","righthandmiddle1",-wrist.global_basis.y)
		_attach_carry_chalk(chalk,wrist)
	else:
		grip_error = 0.0

## Candidate visual subclasses may own clip evaluation, never the
## shared arm/contact solver or gameplay authority.
func _uses_authored_locomotion(_proxy: Node3D) -> bool:
	return false

func _advance_authored_locomotion(_proxy: Node3D, _delta: float, _real: Vector3, _writing: bool) -> bool:
	return false

func _prepare_authored_writing(_proxy: Node3D, _delta: float, _writing: bool) -> void:
	pass

func _apply_authored_feet(_proxy: Node3D, _delta: float, _moving: bool, _writing: bool) -> void:
	pass

func _apply_authored_action(_proxy: Node3D, _delta: float, _moving: bool, _writing: bool) -> void:
	pass

func _direction(a: Node3D, b: Node3D) -> Vector3:
	return (b.global_position - a.global_position).normalized()

func _bone(key: String) -> Transform3D:
	return skeleton.get_bone_global_pose(int(bones[key]))

func _align(key: String, child: String, world_direction: Vector3, weight: float = 1.0) -> void:
	# Solve in the parent's coordinate system, and change rotation ONLY.
	# Multiplying a global bone basis by a rotation and decomposing it back
	# into local TRS introduces shear under non-uniform inherited scale.
	# This applies to both the human and the aliased robot skeleton.
	if not world_direction.is_finite():
		push_error("3D pose: non-finite target direction for " + key)
		return
	if world_direction.length_squared() < 0.001:
		return
	var index := int(bones[key])
	var parent_index := skeleton.get_bone_parent(index)
	var parent_basis := Basis.IDENTITY
	if parent_index >= 0:
		parent_basis = skeleton.get_bone_global_pose(parent_index).basis
	var world_parent := skeleton.global_basis * parent_basis
	if not parent_basis.is_finite() or not world_parent.is_finite() or parent_basis.determinant() == 0.0 or world_parent.determinant() == 0.0:
		push_error("3D pose: singular or non-finite parent basis for " + key)
		return
	var current_offset := _bone(child).origin - _bone(key).origin
	var from := parent_basis.inverse() * current_offset
	var to := world_parent.inverse() * world_direction
	if not from.is_finite() or not to.is_finite():
		push_error("3D pose: non-finite local directions for " + key)
		return
	if from.length_squared() < 0.00000001 or to.length_squared() < 0.00000001:
		return
	from = from.normalized()
	to = to.normalized()
	var current := skeleton.get_bone_pose_rotation(index)
	if not current.is_finite() or not current.is_normalized():
		push_error("3D pose: invalid native local quaternion for " + key)
		return
	var correction := Quaternion(from, to)
	# Opposite vectors have infinitely many valid rotation axes; choose
	# a deterministic perpendicular axis instead of relying on the importer.
	if from.dot(to) < -0.99999:
		var reference := Vector3.RIGHT if absf(from.x) < 0.8 else Vector3.UP
		correction = Quaternion(from.cross(reference).normalized(), PI)
	var result := (correction * current).normalized()
	if not result.is_finite() or not result.is_normalized():
		push_error("3D pose: invalid solved local quaternion for " + key)
		return
	if not native_rotations.has(index):
		native_rotations[index] = current
	skeleton.set_bone_pose_rotation(index, current.slerp(result, clampf(weight, 0.0, 1.0)).normalized())

func _solve_grip(wrist: Node3D, proxy_elbow: Node3D) -> void:
	var shoulder := _bone("rightarm").origin
	var elbow := _bone("rightforearm").origin
	var hand := _bone("righthand").origin
	var upper := shoulder.distance_to(elbow)
	var lower := elbow.distance_to(hand)
	if upper < 0.01 or lower < 0.01:
		return
	var desired_world := wrist.global_position + wrist.global_basis.y.normalized() * 0.045
	var desired := skeleton.to_local(desired_world)
	var offset := desired - shoulder
	if offset.length_squared() < 0.00001:
		return
	var direction := offset.normalized()
	var distance := clampf(offset.length(), absf(upper-lower)+0.001, upper+lower-0.001)
	var bend_direction := (skeleton.to_local(proxy_elbow.global_position)-shoulder).slide(direction).normalized()
	if bend_direction.length_squared() < 0.001:
		bend_direction = Vector3.DOWN.slide(direction).normalized()
	var along := (upper*upper-lower*lower+distance*distance)/(2.0*distance)
	var bend := sqrt(maxf(0.0,upper*upper-along*along))
	var elbow_goal := shoulder+direction*along+bend_direction*bend
	var hand_goal := shoulder+direction*distance
	_align("rightarm","rightforearm",skeleton.global_basis*(elbow_goal-shoulder))
	_align("rightforearm","righthand",skeleton.global_basis*(hand_goal-elbow_goal))
	# Rotate the actual wrist toward the chalk shaft using its own rest axes.
	if bones.has("righthandmiddle1"):
		_align("righthand","righthandmiddle1",-wrist.global_basis.y)
	grip_error = skeleton.to_global(_bone("righthand").origin).distance_to(desired_world)

func _attach_carry_chalk(chalk: MeshInstance3D, wrist: Node3D) -> void:
	var actual_wrist := skeleton.to_global(_bone("righthand").origin)
	var basis := wrist.global_basis.orthonormalized()
	carry_anchor = actual_wrist - basis.y * 0.075 - basis.z * 0.015
	if bones.has("righthandthumb2") and bones.has("righthandindex2"):
		carry_anchor = (skeleton.to_global(_bone("righthandthumb2").origin)+skeleton.to_global(_bone("righthandindex2").origin))*0.5
	# Retargeted mechanical finger offsets can exceed the grip envelope.
	# Keep the carry attachment inside the wrist-to-palm volume.
	carry_anchor = actual_wrist + (carry_anchor - actual_wrist).limit_length(0.145)
	chalk.global_transform = Transform3D(basis,carry_anchor)
	_pinch_chalk(carry_anchor,basis.x)
	carry_grip_error = chalk.global_position.distance_to(carry_anchor)

func _pinch_chalk(center: Vector3, across: Vector3) -> void:
	# Solve real articulated fingers on the imported skin, not the invisible
	# contact-driver hand. The writing tip itself remains physics-authoritative.
	finger_contact_error = 0.0
	for digit in ["thumb","index","middle"]:
		var first: String = "righthand"+digit+"1"
		var second: String = "righthand"+digit+"2"
		var third: String = "righthand"+digit+"3"
		if not bones.has(first) or not bones.has(second) or not bones.has(third):
			continue
		var goal := center + across * (-0.016 if digit=="thumb" else 0.016)
		_align(first,second,goal-skeleton.to_global(_bone(first).origin))
		_align(second,third,goal-skeleton.to_global(_bone(second).origin))
		finger_contact_error = maxf(finger_contact_error,skeleton.to_global(_bone(third).origin).distance_to(goal))

func _asset_path() -> String:
	return ASSET

func _asset_forward_yaw() -> float:
	return PI

func _bone_aliases() -> Dictionary:
	return {}

func _clip_aliases() -> Dictionary:
	return {}

func _native_legs_at_speed(speed: float) -> bool:
	return speed <= (2.55 if fast_gait else 3.05)

func _native_stride_speed() -> float:
	return 1.5

func _gait_playback_rate(speed: float) -> float:
	# Match clip cadence to real displacement, including slow starts/stops.
	return clampf(speed / _native_stride_speed(), 0.05, 2.0)
