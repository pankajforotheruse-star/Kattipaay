class_name VillageCamera3D
extends RefCounted
## Extraction of the qualified baseline follow-camera behaviour.
## Scene/actor ownership remains with the world; camera state and collision
## queries are independent of village art, match phase, UI and input devices.
## Deliberately preserves the legacy perspective until the new camera's
## rendered prototypes are evaluated. This is not a visual acceptance claim.
const CAMERA_HIDE_DISTANCE := 1.10
const CAMERA_SHOW_DISTANCE := 1.45
const CAMERA_FOLLOW_RATE := 12.0
var camera_fallback := false
var view_valid := false
var camera_follow_distance := 0.0
var camera_eye_height := 0.67
var camera_yaw := 0.0
var camera_pitch := -0.14
var camera_collision_shape := SphereShape3D.new()
# Independently disabled until actual game framing and chalk rays qualify.
var composition_enabled := bool(ProjectSettings.get_setting("chalk_gaon/3d_camera_composition_v2",false))
var composition_side := 1.0
var composition_shoulder := .45

func _init() -> void:
	camera_collision_shape.radius = 0.22

func update_view(walker: CharacterBody3D, camera: Camera3D, yaw: float, pitch: float, crouched: bool, delta: float, snap: bool = false, drawing: bool = false) -> void:
	view_valid=false
	if not is_instance_valid(walker) or not walker.is_inside_tree() or not is_instance_valid(camera) or not is_finite(yaw) or not is_finite(pitch) or not is_finite(delta) or delta<0.0:
		return
	var blend := 1.0 if snap else 1.0 - exp(-24.0 * delta)
	camera_eye_height = lerpf(camera_eye_height, 0.32 if crouched else 0.67, blend)
	camera_yaw = lerp_angle(camera_yaw, yaw, blend)
	camera_pitch = lerpf(camera_pitch, pitch, blend)
	var target := walker.global_position + Vector3.UP * camera_eye_height
	# cast_motion ignores shapes already overlapping its start. The
	# smoothed standing eye can overlap a ceiling just after crouching.
	# Choose a verified lower pivot within the capsule; otherwise do not
	# publish an invalid view or permit camera-dependent interactions.
	if not position_clear(walker,target):
		var recovered := false
		for height in [.32,.16,0.0]:
			var alternative := walker.global_position+Vector3.UP*float(height)
			if position_clear(walker,alternative):
				target=alternative
				recovered=true
				break
		if not recovered:
			camera_follow_distance=0.0
			return
	var forward := Vector3(-sin(camera_yaw), 0.0, -cos(camera_yaw))
	var offset := -forward * 4.3 * cos(camera_pitch) + Vector3.UP * (1.1 - sin(camera_pitch) * 3.1)
	if composition_enabled:
		# Closer shoulder composition with the entire avatar still visible.
		# No automatic target tracking or mode-dependent camera jump: chalk
		# continues using the exact same camera projection as exploration.
		var right := Vector3(cos(camera_yaw),0,-sin(camera_yaw))
		var rear := -forward*3.35*cos(camera_pitch)+Vector3.UP*(.64-sin(camera_pitch)*2.65)
		if not drawing:
			var here := _safe_camera_position(walker,target,target+rear+right*.45*composition_side).distance_to(target)
			var other := _safe_camera_position(walker,target,target+rear-right*.45*composition_side).distance_to(target)
			if other>here+.40:
				composition_side=-composition_side
		composition_shoulder=lerpf(composition_shoulder,.45*composition_side,blend)
		offset=rear+right*composition_shoulder
	# Sweep along the current viewing ray. Interpolating world positions can
	# cut across corners when yaw changes, or swing through the avatar.
	var desired := _safe_camera_position(walker, target, target + offset)
	var clear_distance := desired.distance_to(target)
	if snap or clear_distance < camera_follow_distance:
		camera_follow_distance = clear_distance
	else:
		camera_follow_distance = lerpf(camera_follow_distance, clear_distance, 1.0 - exp(-CAMERA_FOLLOW_RATE * delta))
	var candidate := _safe_camera_position(walker, target, target + offset.normalized() * camera_follow_distance)
	if not position_clear(walker,candidate):
		camera_follow_distance=0.0
		return
	camera_follow_distance = candidate.distance_to(target)
	view_valid=true
	if composition_enabled:
		camera.fov=70.0
	# Hysteresis prevents rapid first/third-person flickering at corners.
	camera_fallback = _camera_should_use_eye(camera_follow_distance, camera_fallback)
	var avatar := walker.get_node_or_null("HumanAvatar") as Node3D
	if avatar != null:
		avatar.visible = not camera_fallback
	if camera_fallback:
		# Temporarily use the player's eye instead of forcing a camera into a wall.
		camera.global_position = target
		camera.look_at(target + Vector3(forward.x * cos(camera_pitch), sin(camera_pitch), forward.z * cos(camera_pitch)) * 4.0)
	else:
		camera.global_position = candidate
		camera.look_at(target + forward * 2.0 + Vector3.UP * sin(camera_pitch) * 2.8)


static func _camera_should_use_eye(distance: float, was_eye: bool) -> bool:
	return distance < (CAMERA_SHOW_DISTANCE if was_eye else CAMERA_HIDE_DISTANCE)

func _query(walker: CharacterBody3D, at: Vector3) -> PhysicsShapeQueryParameters3D:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape=camera_collision_shape
	query.transform=Transform3D(Basis.IDENTITY,at)
	query.margin=.03
	query.collision_mask=1
	query.exclude=[walker.get_rid()]
	return query

func position_clear(walker: CharacterBody3D, at: Vector3) -> bool:
	return is_instance_valid(walker) and walker.is_inside_tree() and at.is_finite() and walker.get_world_3d().direct_space_state.intersect_shape(_query(walker,at),1).is_empty()

func _safe_camera_position(walker: CharacterBody3D, target: Vector3, desired: Vector3) -> Vector3:
	if not position_clear(walker,target) or not desired.is_finite():
		return target
	var motion := desired - target
	if motion.length_squared() < 0.001:
		return target
	var query := _query(walker,target)
	query.motion=motion
	var safe := walker.get_world_3d().direct_space_state.cast_motion(query)
	if safe.size()<2:
		return target
	var fraction := clampf(safe[0],0.0,1.0)
	var limit := maxf(0.0,fraction-.015 if fraction<1.0 else fraction)
	var at := target+motion*limit
	if position_clear(walker,at):
		return at
	# Final point check also catches numerical overlap at the boundary.
	var lo := 0.0
	var hi := limit
	for i in range(8):
		var mid := (lo+hi)*.5
		if position_clear(walker,target+motion*mid):
			lo=mid
		else:
			hi=mid
	return target+motion*lo

