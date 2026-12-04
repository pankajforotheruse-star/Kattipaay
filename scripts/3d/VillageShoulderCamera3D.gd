class_name VillageShoulderCamera3D
extends RefCounted
## Candidate camera, isolated from the old follow-camera and avatar visibility.
## Physics sphere sweep controls the entire boom. Obstructed space retracts
## immediately; clearance restores at a damped rate. No involuntary eye switch.
const RADIUS := 0.20
const MARGIN := 0.025
const MIN_VIEW_DISTANCE := 0.68
const RESTORE_RATE := 9.0
const AIM_DISTANCE := 1.65
const EXPLORE_DISTANCE := 3.65
const WIDE_AIM_DISTANCE := 2.25
const WIDE_CROUCH_AIM_DISTANCE := 2.65
const SHOULDER_SWITCH_GAIN := 0.45
var sphere := SphereShape3D.new()
var view_yaw := 0.0
var view_pitch := -0.14
var eye_height := 0.60
var boom_distance := 0.0
var shoulder := 0.45
var obstructed := false
var initialized := false
## Opt-in comparison profile. Existing game/camera tests keep original framing.
var framing_v2 := false
var shoulder_side := 1.0

func _init() -> void:
	sphere.radius = RADIUS

func _query(actor: CharacterBody3D, at: Vector3) -> PhysicsShapeQueryParameters3D:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = sphere
	q.transform = Transform3D(Basis.IDENTITY, at)
	q.margin = MARGIN
	q.collision_mask = 1
	q.exclude = [actor.get_rid()]
	return q

func position_clear(actor: CharacterBody3D, at: Vector3) -> bool:
	if not is_instance_valid(actor) or not at.is_finite():
		return false
	return actor.get_world_3d().direct_space_state.intersect_shape(_query(actor, at), 1).is_empty()

func _clear_distance(actor: CharacterBody3D, pivot: Vector3, offset: Vector3) -> float:
	if not position_clear(actor, pivot) or not offset.is_finite() or offset.length_squared() < 0.000001:
		return -1.0
	var query := _query(actor, pivot)
	query.motion = offset
	var fractions := actor.get_world_3d().direct_space_state.cast_motion(query)
	if fractions.size() < 2:
		return -1.0
	var length := offset.length()
	var distance := length * clampf(fractions[0], 0.0, 1.0)
	if fractions[0] < 1.0:
		distance = maxf(distance - 0.035, 0.0)
	return distance

func update_view(actor: CharacterBody3D, camera: Camera3D, yaw: float, pitch: float, crouched: bool, aiming: bool, delta: float, snap: bool = false, aim_target: Vector3 = Vector3.INF) -> bool:
	if not is_instance_valid(actor) or not is_instance_valid(camera) or not is_finite(yaw) or not is_finite(pitch) or not is_finite(delta) or delta < 0.0:
		return false
	snap = snap or not initialized
	var blend := 1.0 if snap else 1.0 - exp(-18.0 * delta)
	view_yaw = lerp_angle(view_yaw, yaw, blend)
	view_pitch = lerpf(view_pitch, clampf(pitch, -1.10, 0.70), blend)
	eye_height = lerpf(eye_height, 0.27 if crouched else 0.60, blend)
	var pivot := actor.global_position + Vector3.UP * eye_height
	var forward := Vector3(-sin(view_yaw), 0.0, -cos(view_yaw))
	var right := Vector3(cos(view_yaw), 0.0, -sin(view_yaw))
	var length := AIM_DISTANCE if aiming else EXPLORE_DISTANCE
	if framing_v2 and aiming:
		length = WIDE_CROUCH_AIM_DISTANCE if crouched else WIDE_AIM_DISTANCE
	var lateral := 0.55 if aiming else 0.32
	var rear := -forward * length * cos(view_pitch) + Vector3.UP * (0.25 - length * sin(view_pitch))
	if framing_v2:
		# Side-wall contact can shorten an otherwise clear rear boom. Compare
		# both shoulders using the same physical sweep; retain current side
		# unless the opposite gives meaningfully better clearance.
		var current_clear := _clear_distance(actor, pivot, rear + right * lateral * shoulder_side)
		var alternate_clear := _clear_distance(actor, pivot, rear - right * lateral * shoulder_side)
		if alternate_clear >= 0.0 and alternate_clear > current_clear + SHOULDER_SWITCH_GAIN:
			shoulder_side = -shoulder_side
	var desired_shoulder := lateral * shoulder_side if framing_v2 else lateral
	shoulder = lerpf(shoulder, desired_shoulder, blend)
	var offset := rear + right * shoulder
	var clear := _clear_distance(actor, pivot, offset)
	if clear < 0.0:
		# Never pretend an already-overlapping pivot has a safe sweep.
		obstructed = true
		return false
	if snap or clear < boom_distance:
		boom_distance = clear
	else:
		boom_distance = lerpf(boom_distance, clear, 1.0 - exp(-RESTORE_RATE * delta))
	var position := pivot + offset.normalized() * boom_distance
	if not position_clear(actor, position):
		# Conservative retry avoids numerical overlap at a contact boundary.
		boom_distance = maxf(0.0, boom_distance - 0.06)
		position = pivot + offset.normalized() * boom_distance
		if not position_clear(actor, position):
			obstructed = true
			return false
	var direction := Vector3(forward.x * cos(view_pitch), sin(view_pitch), forward.z * cos(view_pitch))
	var focus := aim_target if aiming and aim_target.is_finite() and aim_target.distance_squared_to(position) > 0.0025 else pivot + direction * 5.0
	if not focus.is_finite() or position.distance_squared_to(focus) < 0.00001:
		return false
	camera.global_position = position
	camera.look_at(focus, Vector3.UP)
	camera.near = 0.055
	var desired_fov := 52.0 if aiming else 63.0
	if framing_v2 and aiming:
		desired_fov = 64.0 if crouched else 60.0
	camera.fov = lerpf(camera.fov, desired_fov, blend)
	initialized = true
	obstructed = boom_distance < MIN_VIEW_DISTANCE
	return not obstructed
