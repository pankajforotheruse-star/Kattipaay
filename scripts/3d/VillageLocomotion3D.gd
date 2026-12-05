class_name VillageLocomotion3D
extends RefCounted
## Independent fixed-tick locomotion. Source reference concepts: bounded
## ground acceleration, friction/braking, constrained air steering and a
## release-to-jump latch. No Valve source code or game assets are reused.
const GROUND_ACCELERATION := 28.0
const GROUND_BRAKING := 36.0
const AIR_ACCELERATION := 5.5
const JUMP_SPEED := 4.8
const GRAVITY := 17.5
const FACING_MAX_RATE := 7.5
const FACING_RESPONSE := 14.0
const FACING_MIN_SPEED := 0.18
var jump_held := false

static func horizontal_velocity(current: Vector3, desired: Vector3, grounded: bool, delta: float) -> Vector3:
	var flat := Vector3(current.x, 0, current.z)
	var wish := Vector3(desired.x, 0, desired.z)
	var dt := clampf(delta, 0.0, 0.1)
	if grounded:
		var reversing := flat.dot(wish) < 0.0
		var slowing := wish.length_squared() < flat.length_squared()
		return flat.move_toward(wish, (GROUND_BRAKING if reversing or slowing else GROUND_ACCELERATION) * dt)
	# Air movement cannot pump speed via diagonal input or repeated key turns.
	if wish.length_squared() <= 0.0001:
		return flat
	var limit := maxf(flat.length(), wish.length())
	return flat.move_toward(wish, AIR_ACCELERATION * dt).limit_length(limit)

## Candidate travel-facing yaw, from accepted displacement rather than wish.
## A bounded angular rate prevents a near-180 degree input reversal from
## snapping the visual body. This is not a camera-locked strafe mode.
static func travel_facing(current_yaw: float, accepted_velocity: Vector3, delta: float) -> float:
	if not is_finite(current_yaw) or not accepted_velocity.is_finite() or not is_finite(delta):
		return current_yaw
	var flat := Vector3(accepted_velocity.x,0,accepted_velocity.z)
	if flat.length() <= FACING_MIN_SPEED or delta <= 0.0:
		return current_yaw
	var dt := minf(delta,0.1)
	var target := atan2(-flat.x,-flat.z)
	var error := wrapf(target-current_yaw,-PI,PI)
	var step := clampf(error*(1.0-exp(-FACING_RESPONSE*dt)),-FACING_MAX_RATE*dt,FACING_MAX_RATE*dt)
	return wrapf(current_yaw+step,-PI,PI)

func take_jump(held: bool, grounded: bool) -> bool:
	var edge := held and not jump_held
	jump_held = held
	return edge and grounded

func reset_jump(held: bool = false) -> void:
	jump_held = held
