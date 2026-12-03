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
var camera_follow_distance := 0.0
var camera_eye_height := 0.67
var camera_yaw := 0.0
var camera_pitch := -0.14
var camera_collision_shape := SphereShape3D.new()

func _init() -> void:
	camera_collision_shape.radius = 0.22

func update_view(walker: CharacterBody3D, camera: Camera3D, yaw: float, pitch: float, crouched: bool, delta: float, snap: bool = false) -> void:
	if not is_instance_valid(walker) or not is_instance_valid(camera):
		return
	var blend := 1.0 if snap else 1.0 - exp(-24.0 * delta)
	camera_eye_height = lerpf(camera_eye_height, 0.32 if crouched else 0.67, blend)
	camera_yaw = lerp_angle(camera_yaw, yaw, blend)
	camera_pitch = lerpf(camera_pitch, pitch, blend)
	var target := walker.global_position + Vector3.UP * camera_eye_height
	var forward := Vector3(-sin(camera_yaw), 0.0, -cos(camera_yaw))
	var offset := -forward * 4.3 * cos(camera_pitch) + Vector3.UP * (1.1 - sin(camera_pitch) * 3.1)
	# Sweep along the current viewing ray. Interpolating world positions can
	# cut across corners when yaw changes, or swing through the avatar.
	var desired := _safe_camera_position(walker, target, target + offset)
	var clear_distance := desired.distance_to(target)
	if snap or clear_distance < camera_follow_distance:
		camera_follow_distance = clear_distance
	else:
		camera_follow_distance = lerpf(camera_follow_distance, clear_distance, 1.0 - exp(-CAMERA_FOLLOW_RATE * delta))
	var candidate := _safe_camera_position(walker, target, target + offset.normalized() * camera_follow_distance)
	camera_follow_distance = candidate.distance_to(target)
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

func _safe_camera_position(walker: CharacterBody3D, target: Vector3, desired: Vector3) -> Vector3:
	var motion := desired - target
	if motion.length_squared() < 0.001:
		return target
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = camera_collision_shape
	query.transform = Transform3D(Basis.IDENTITY, target)
	query.motion = motion
	query.margin = 0.03
	query.collision_mask = 1
	query.exclude = [walker.get_rid()]
	var safe := walker.get_world_3d().direct_space_state.cast_motion(query)
	var fraction := safe[0] if safe.size() > 0 else 1.0
	return target + motion * maxf(0.0, fraction - 0.015 if fraction < 1.0 else fraction)

