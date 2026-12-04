class_name CoverTransaction3D
extends RefCounted
## Isolated authoritative cover transaction candidate. Physics queries and
## timer are independent of actor presentation, UI and match scoring.
## Call from physics ticks. Fixed-orientation translation only at this stage.
enum State { RESTING, LIFTING, LIFTED, CARRYING, RETURNING }
const RETURN_AFTER := 5.0
const SPEED := 1.20
const MAX_CARRY_SPEED := 1.8
const EXIT_HYSTERESIS := .25
const REACH := 2.4
var body: RigidBody3D
var owner: CharacterBody3D
var shapes: Array[CollisionShape3D] = []
var state := State.RESTING
var resting_transform := Transform3D.IDENTITY
var lift_target := Transform3D.IDENTITY
var zone_radius := 0.0
var placement_rule: Callable
var away_seconds := 0.0
var departed := false
var automatic_return := false
var blocked := false

func install(candidate: CollisionObject3D, working_radius: float, valid_place: Callable) -> bool:
	if not candidate is RigidBody3D or not candidate.is_in_group("future_movable_props") or not is_finite(working_radius) or working_radius <= 0.0 or not valid_place.is_valid():
		return false
	var found: Array[CollisionShape3D] = []
	for child in candidate.get_children():
		if child is CollisionShape3D and not child.disabled:
			if child.shape == null or child.shape is ConcavePolygonShape3D or child.shape is WorldBoundaryShape3D or child.shape is SeparationRayShape3D:
				return false
			found.append(child)
	if found.is_empty():
		return false
	body = candidate as RigidBody3D
	shapes = found
	zone_radius = working_radius
	placement_rule = valid_place
	resting_transform = body.global_transform
	lift_target = resting_transform
	body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	body.freeze = true
	owner = null
	state = State.RESTING
	away_seconds = 0.0
	departed = false
	automatic_return = false
	blocked = false
	return true

func state_name() -> String:
	return State.keys()[state]

func _near(actor: CharacterBody3D, center: Vector3, radius: float) -> bool:
	if not is_instance_valid(actor) or not actor.global_position.is_finite():
		return false
	var offset := actor.global_position-center
	return Vector2(offset.x,offset.z).length() <= radius and absf(offset.y) <= 2.8

func _query(collider: CollisionShape3D, at: Transform3D) -> PhysicsShapeQueryParameters3D:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = collider.shape
	query.transform = at * collider.transform
	query.exclude = [body.get_rid()]
	query.collision_mask = 0xffffffff
	query.collide_with_bodies = true
	query.collide_with_areas = false
	return query

func _path_clear(target: Transform3D) -> bool:
	if not is_instance_valid(body) or not target.is_finite() or not target.basis.is_equal_approx(body.global_basis):
		return false
	var space := body.get_world_3d().direct_space_state
	var start := body.global_transform
	var delta := target.origin - start.origin
	for collider in shapes:
		if not is_instance_valid(collider) or collider.disabled:
			return false
		var q := _query(collider,start)
		# cast_motion ignores initial overlaps. Check both endpoints explicitly.
		if not space.intersect_shape(q,1).is_empty():
			return false
		q.motion = delta
		if delta.length_squared() > .00000001:
			var fractions := space.cast_motion(q)
			if fractions.size()!=2 or fractions[0]<.99999:
				return false
		q.motion = Vector3.ZERO
		q.transform = target * collider.transform
		if not space.intersect_shape(q,1).is_empty():
			return false
	return true

func _step_to(target: Transform3D, delta: float, speed: float) -> bool:
	# Test the whole path BEFORE any descent, not just the next endpoint.
	if not _path_clear(target):
		blocked = true
		return false
	blocked = false
	var current := body.global_transform
	current.origin = current.origin.move_toward(target.origin,speed*delta)
	body.global_transform = current
	return current.origin.is_equal_approx(target.origin)

func request_lift(actor: CharacterBody3D, height: float) -> bool:
	if state != State.RESTING or not is_instance_valid(body) or not _near(actor,resting_transform.origin,zone_radius) or not is_finite(height) or height<.15 or height>1.8:
		return false
	var target := resting_transform
	target.origin.y += height
	if not _path_clear(target):
		blocked = true
		return false
	owner = actor
	lift_target = target
	state = State.LIFTING
	away_seconds = 0.0
	departed = false
	blocked = false
	return true

func request_manual_return(actor: CharacterBody3D) -> bool:
	if state == State.RESTING or not is_instance_valid(body) or not (_near(actor,resting_transform.origin,zone_radius) or _near(actor,body.global_position,REACH)):
		return false
	automatic_return = false
	state = State.RETURNING
	away_seconds = 0.0
	return true

func begin_carry(actor: CharacterBody3D) -> bool:
	if state != State.LIFTED or actor!=owner or not _near(actor,body.global_position,REACH):
		return false
	state = State.CARRYING
	away_seconds = 0.0
	departed = false
	return true

func move_carried(actor: CharacterBody3D, target: Transform3D, delta: float) -> bool:
	if state != State.CARRYING or actor!=owner or not is_finite(delta) or delta<=0.0 or not target.is_finite() or not _near(actor,target.origin,REACH) or not _near(actor,body.global_position,REACH):
		return false
	return _step_to(target,minf(delta,.05),MAX_CARRY_SPEED)

func commit_place(actor: CharacterBody3D) -> bool:
	if state != State.CARRYING or actor!=owner or not _near(actor,body.global_position,REACH) or not placement_rule.is_valid():
		return false
	var pose := body.global_transform
	if not _path_clear(pose) or not bool(placement_rule.call(pose)):
		return false
	resting_transform = pose
	_finish_return()
	return true

func _finish_return() -> void:
	state = State.RESTING
	owner = null
	away_seconds = 0.0
	departed = false
	automatic_return = false
	blocked = false

func tick(delta: float, paused: bool = false) -> void:
	if paused or not is_instance_valid(body) or not is_finite(delta) or delta<=0.0:
		return
	delta = minf(delta,.05)
	if state == State.LIFTING:
		if _step_to(lift_target,delta,SPEED):
			state = State.LIFTED
		return
	if state == State.RESTING or state == State.CARRYING:
		return
	var nearby := _near(owner,resting_transform.origin,zone_radius if departed else zone_radius+EXIT_HYSTERESIS)
	if state == State.RETURNING:
		if automatic_return and nearby:
			state = State.LIFTED
			away_seconds = 0.0
			departed = false
			automatic_return = false
			blocked = false
			return
		if _step_to(resting_transform,delta,SPEED):
			_finish_return()
		return
	if nearby:
		away_seconds = 0.0
		departed = false
		return
	departed = true
	away_seconds += delta
	if away_seconds >= RETURN_AFTER-0.000001:
		automatic_return = true
		state = State.RETURNING
