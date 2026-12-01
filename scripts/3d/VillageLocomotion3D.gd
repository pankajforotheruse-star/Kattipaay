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

func take_jump(held: bool, grounded: bool) -> bool:
	var edge := held and not jump_held
	jump_held = held
	return edge and grounded

func reset_jump(held: bool = false) -> void:
	jump_held = held
