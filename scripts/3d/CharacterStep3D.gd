class_name CharacterStep3D
extends RefCounted
## Collision-tested capsule step-up, not a jump or forced 32cm lift.
## All three motion segments are tested before committing any transform.
## Reject ordinary clear walking, missing/low support and steep landings.
const MIN_RISE := 0.005
const SUPPORT_PROBE := 0.04

static func _has_walkable_contact(actor: CharacterBody3D, collision: KinematicCollision3D) -> bool:
	var minimum_dot := cos(actor.floor_max_angle)
	for i in range(collision.get_collision_count()):
		if collision.get_normal(i).dot(Vector3.UP) >= minimum_dot:
			return true
	return false

## A capsule can first touch the sharp lip of a real curb at an oblique
## normal even though the actual surface immediately beyond that contact
## is horizontal. Verify that same collider at a tiny forward offset.
## Never use a distant ray as a substitute for the capsule sweep.
static func _edge_contact_height(actor: CharacterBody3D, collision: KinematicCollision3D, i: int, direction: Vector3) -> float:
	var minimum_dot := cos(actor.floor_max_angle)
	var n := collision.get_normal(i)
	if n.y<=0.20 or n.y>=minimum_dot or n.dot(direction)>=-0.1:
		return INF
	var point := collision.get_position(i)
	if not point.is_finite():
		return INF
	var witness := point+direction*.015
	var query := PhysicsRayQueryParameters3D.create(witness+Vector3.UP*.04,witness-Vector3.UP*.025,actor.collision_mask,[actor.get_rid()])
	var hit := actor.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or hit["rid"]!=collision.get_collider_rid(i) or not hit["collider"] is StaticBody3D:
		return INF
	var normal: Vector3 = hit["normal"]
	var at: Vector3 = hit["position"]
	if normal.is_finite() and at.is_finite() and normal.y>=minimum_dot and absf(at.y-point.y)<=.012:
		return at.y
	return INF

static func _edge_support_height(actor: CharacterBody3D, collision: KinematicCollision3D, direction: Vector3) -> float:
	for i in range(collision.get_collision_count()):
		var height := _edge_contact_height(actor,collision,i,direction)
		if is_finite(height):
			return height
	return INF

## Experimental incremental support-following route. Unlike the full-top
## lift, this lands at the swept capsule contact, including a verified
## static curb lip. Caller supplies the actual previous support decision;
## never interpret an arbitrary airborne body as a stepping walker.
## Keep this isolated until the real motor and both callers are qualified.
static func supported_edge(actor: CharacterBody3D, direction: Vector3) -> bool:
	if not is_instance_valid(actor) or not actor.is_inside_tree() or not direction.is_finite() or direction.length_squared()<.000001:
		return false
	var collision := KinematicCollision3D.new()
	if not actor.test_move(actor.global_transform,Vector3.DOWN*SUPPORT_PROBE,collision,actor.safe_margin,false,4):
		return false
	# A lip must be close enough to support the actual rounded capsule.
	# Do not convert a 4cm fall into an artificial floor.
	if collision.get_travel().length()>actor.safe_margin*2.0+.003:
		return false
	return is_finite(_edge_support_height(actor,collision,direction.normalized()))

## Separate geometric evidence from CharacterBody3D's last slide flags.
## Used for qualification of the experimental route; never rewrites flags.
static func has_immediate_support(actor: CharacterBody3D, direction: Vector3) -> bool:
	if not is_instance_valid(actor) or not actor.is_inside_tree() or not direction.is_finite() or direction.length_squared()<.000001:
		return false
	var collision := KinematicCollision3D.new()
	if not actor.test_move(actor.global_transform,Vector3.DOWN*SUPPORT_PROBE,collision,actor.safe_margin,false,4):
		return false
	if collision.get_travel().length()>actor.safe_margin*2.0+.003:
		return false
	return _has_walkable_contact(actor,collision) or is_finite(_edge_support_height(actor,collision,direction.normalized()))

## The incremental sweep is a curb solver, not a second slope motor.
## Require the actual landing contact to belong to a static level top.
## A rounded capsule can have an inclined contact normal at a sharp lip;
## use a tiny same-collider witness there, not a distant ground ray.
static func _has_static_level_top(actor: CharacterBody3D, landing: KinematicCollision3D, direction: Vector3) -> bool:
	for i in range(landing.get_collision_count()):
		if not landing.get_collider(i) is StaticBody3D:
			continue
		var point := landing.get_position(i)
		var normal := landing.get_normal(i)
		if not point.is_finite() or not normal.is_finite():
			continue
		if normal.y>=.999:
			return true
		if normal.y<=.20 or normal.dot(direction)>=-.1:
			continue
		var witness := point+direction*.015
		var query := PhysicsRayQueryParameters3D.create(witness+Vector3.UP*.04,witness-Vector3.UP*.025,actor.collision_mask,[actor.get_rid()])
		query.collide_with_areas=false
		var hit := actor.get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty() or hit["rid"]!=landing.get_collider_rid(i):
			continue
		var top_normal: Vector3=hit["normal"]
		var top: Vector3=hit["position"]
		if top_normal.is_finite() and top.is_finite() and top_normal.y>=.999 and absf(top.y-point.y)<=.012:
			return true
	return false

## A blocked native slide can encounter a real height/normal discontinuity
## between distinct static collision surfaces (roof/bridge/ramp). Unlike
## ordinary continuous-slope travel, allow the bounded recovery sweep at
## that seam. Both support and landing remain actual capsule contacts.
static func _has_static_surface_transition(actor: CharacterBody3D, support: KinematicCollision3D, landing: KinematicCollision3D, direction: Vector3) -> bool:
	var source_rids: Array[RID] = []
	var source_edges: Array[RID] = []
	var minimum_dot := cos(actor.floor_max_angle)
	var immediate := support.get_travel().length()<=actor.safe_margin*2.0+.003
	for i in range(support.get_collision_count()):
		if not support.get_collider(i) is StaticBody3D:
			continue
		var rid := support.get_collider_rid(i)
		if support.get_normal(i).y>=minimum_dot:
			source_rids.append(rid)
		elif immediate and is_finite(_edge_contact_height(actor,support,i,direction)):
			source_edges.append(rid)
	if source_rids.is_empty() and source_edges.is_empty():
		return false
	for i in range(landing.get_collision_count()):
		if not landing.get_collider(i) is StaticBody3D:
			continue
		var rid := landing.get_collider_rid(i)
		# A short acceleration-limited step can land on the rounded
		# capsule's oblique contact with an inclined ramp lip. Require a
		# nearby walkable witness on THAT collider; continue the same
		# edge only while the source also has immediate verified contact.
		# A continuous walkable face on the same RID remains native.
		if source_rids.has(rid) and not source_edges.has(rid):
			continue
		if landing.get_normal(i).y>=minimum_dot or is_finite(_edge_contact_height(actor,landing,i,direction)):
			return true
	return false

static func try_step(actor: CharacterBody3D, horizontal_motion: Vector3, step_height: float = 0.32, follow_contact: bool = false, allow_surface_transition: bool = false) -> bool:
	if not is_instance_valid(actor) or not actor.is_inside_tree() or not horizontal_motion.is_finite() or not is_finite(step_height):
		return false
	if step_height <= MIN_RISE or absf(horizontal_motion.y) > 0.00001 or horizontal_motion.length_squared() < 0.00001:
		return false
	var before := actor.global_transform
	# This helper is for an obstructed, supported walker, never an airborne
	# body or clear path. Use actual capsule contact, not a center ray.
	if not actor.test_move(before,horizontal_motion):
		return false
	var support := KinematicCollision3D.new()
	if not actor.test_move(before,Vector3.DOWN*SUPPORT_PROBE,support,actor.safe_margin,false,4):
		return false
	if not _has_walkable_contact(actor,support) and not (follow_contact and support.get_travel().length()<=actor.safe_margin*2.0+.003 and is_finite(_edge_support_height(actor,support,horizontal_motion.normalized()))):
		return false
	var rise := Vector3.UP*step_height
	if actor.test_move(before,rise):
		return false
	var elevated := before.translated(rise)
	if actor.test_move(elevated,horizontal_motion):
		return false
	var advanced := elevated.translated(horizontal_motion)
	# Sweep the full capsule down from the already-tested raised path.
	# Require a positive supported rise, not just any floor below a ray.
	var landing := KinematicCollision3D.new()
	if not actor.test_move(advanced,Vector3.DOWN*(step_height+SUPPORT_PROBE),landing,actor.safe_margin,false,4):
		return false
	if follow_contact and not _has_static_level_top(actor,landing,horizontal_motion.normalized()):
		if not allow_surface_transition or not _has_static_surface_transition(actor,support,landing,horizontal_motion.normalized()):
			return false
	var walkable_landing := _has_walkable_contact(actor,landing)
	var edge_height := INF
	if not walkable_landing:
		edge_height=_edge_support_height(actor,landing,horizontal_motion.normalized())
		if not is_finite(edge_height):
			return false
	var descent := landing.get_travel()
	var achieved_rise := step_height+descent.y
	if not descent.is_finite() or Vector2(descent.x,descent.z).length() > actor.safe_margin*2.0+0.001:
		return false
	if descent.y>0.0 or achieved_rise<MIN_RISE or achieved_rise>step_height+0.001:
		return false
	if not walkable_landing and not follow_contact:
		# The rounded capsule contact can be below the true step top. A
		# partial rise merely repeats the wall collision on the next tick.
		# Use only the verified top rise relative to actual current support.
		var support_y := -INF
		for i in range(support.get_collision_count()):
			if support.get_normal(i).y>=cos(actor.floor_max_angle):
				support_y=maxf(support_y,support.get_position(i).y)
		var top_rise := edge_height-support_y
		if not is_finite(top_rise) or top_rise<achieved_rise-0.002 or top_rise>step_height or top_rise<MIN_RISE:
			return false
		var down := Vector3.DOWN*(step_height-top_rise)
		if down.length()>0.000001 and actor.test_move(advanced,down):
			return false
		descent=down
	# Atomic commit of the three collision-tested sweeps. No intermediate
	# raised pose, no unchecked horizontal translation; caller still owns
	# normal gravity, floor snapping, velocity, and territory validation.
	actor.global_transform=advanced.translated(descent)
	return true

## Post-slide step resolution: consume only the remaining planar displacement
## budget for this physics tick. A slide may have already moved sideways;
## charge its full planar displacement, not just its forward projection.
## The final sweep may include tiny collision recovery, but cannot create
## an additional horizontal stride. Rejection preserves the post-slide pose.
static func remaining_motion(commanded: Vector3, travelled: Vector3) -> Vector3:
	if not commanded.is_finite() or not travelled.is_finite() or absf(commanded.y)>0.00001:
		return Vector3.ZERO
	var budget := commanded.length()
	if budget<=0.000001:
		return Vector3.ZERO
	var consumed := Vector2(travelled.x,travelled.z).length()
	return commanded * (maxf(0.0,budget-consumed)/budget)

static func try_step_after_slide(actor: CharacterBody3D, start: Vector3, commanded: Vector3, step_height: float = 0.32, follow_contact: bool = false) -> bool:
	if not is_instance_valid(actor) or not actor.is_inside_tree() or not start.is_finite():
		return false
	var before := actor.global_transform
	var travelled := before.origin-start
	var remaining := remaining_motion(commanded,travelled)
	# Post-slide recovery can authorize a verified nonlevel static seam.
	# Ordinary unobstructed direct travel remains native.
	if not try_step(actor,remaining,step_height,follow_contact,follow_contact):
		return false
	var added := actor.global_position-before.origin
	var consumed := Vector2(travelled.x,travelled.z).length()+Vector2(added.x,added.z).length()
	if not is_finite(consumed) or consumed>commanded.length()+0.002:
		actor.global_transform=before
		return false
	return true


## Shared opt-in contact-following movement transaction. One instance per
## actor. Native move_and_slide owns ordinary locomotion; a manually
## committed sweep or rollback invalidates trust in its cached floor flag.
var witness_actor_id: int = 0
var witness_direction := Vector3.ZERO

func reset_contact_follow() -> void:
	witness_actor_id=0
	witness_direction=Vector3.ZERO

func motor_supported(actor: CharacterBody3D) -> bool:
	if not is_instance_valid(actor) or not actor.is_inside_tree():
		return false
	if witness_actor_id==actor.get_instance_id():
		return has_immediate_support(actor,witness_direction)
	return actor.is_on_floor()

func _require_support_witness(actor: CharacterBody3D, direction: Vector3) -> void:
	witness_actor_id=actor.get_instance_id()
	if direction.length_squared()>.000001:
		witness_direction=direction.normalized()
	elif witness_direction.length_squared()<=.000001:
		witness_direction=Vector3.FORWARD

## Explicit repositioning (round transitions, respawns) invalidates native
## floor state too. Re-query actual support on the next motor tick.
func revalidate_contact(actor: CharacterBody3D) -> void:
	reset_contact_follow()
	if is_instance_valid(actor) and actor.is_inside_tree():
		_require_support_witness(actor,Vector3.FORWARD)

func _rollback_contact(actor: CharacterBody3D, before: Transform3D, direction: Vector3, attempted: bool = false) -> Dictionary:
	actor.global_transform=before
	actor.velocity=Vector3.ZERO
	_require_support_witness(actor,direction)
	return {"accepted":false,"stepped":false,"attempted":attempted,"supported":motor_supported(actor),"native_floor":actor.is_on_floor(),"displacement":Vector3.ZERO}

## Caller sets velocity using motor_supported() and its existing controller.
## Permission callback evaluates the same actor-specific territory rule at
## the final position, including after any step. A rejected whole tick
## cannot contribute movement, step count, or stale support ownership.
func advance_contact(actor: CharacterBody3D, delta: float, jumped: bool, position_allowed: Callable) -> Dictionary:
	var invalid := {"accepted":false,"stepped":false,"attempted":false,"supported":false,"native_floor":false,"displacement":Vector3.ZERO}
	if not is_instance_valid(actor) or not actor.is_inside_tree() or not actor.velocity.is_finite() or not is_finite(delta) or delta<=0.0 or delta>.1 or not position_allowed.is_valid():
		return invalid
	var before := actor.global_transform
	var motion := Vector3(actor.velocity.x,0,actor.velocity.z)*delta
	var direction := motion.normalized()
	var can_step := motor_supported(actor) and not jumped and actor.velocity.y<=.01 and motion.length()>.001
	var stepped := false
	var attempted := false
	# Once native motion has encountered a wall, or a previous manual
	# sweep owns an independently witnessed edge, try the same bounded
	# seam recovery before another slide can drop the rounded capsule
	# off its lip. This is not a general ramp override: try_step still
	# requires distinct static support or a verified continuing edge.
	var continuing_edge := witness_actor_id==actor.get_instance_id() and supported_edge(actor,witness_direction)
	var allow_direct_seam := actor.is_on_wall() or continuing_edge
	if can_step and try_step(actor,motion,.32,true,allow_direct_seam):
		attempted=true
		var travel := actor.global_position-before.origin
		if Vector2(travel.x,travel.z).length()<=motion.length()+.002 and has_immediate_support(actor,direction):
			stepped=true
			_require_support_witness(actor,direction)
		else:
			actor.global_transform=before
	if not stepped:
		actor.move_and_slide()
		reset_contact_follow()
		if not bool(position_allowed.call(actor.global_position)):
			return _rollback_contact(actor,before,direction,attempted)
		var slide_travel := actor.global_position-before.origin
		if can_step and (actor.is_on_wall() or Vector2(slide_travel.x,slide_travel.z).length()<motion.length()*.75):
			attempted=true
			var post_slide := actor.global_transform
			if try_step_after_slide(actor,before.origin,motion,.32,true):
				if has_immediate_support(actor,direction):
					stepped=true
					_require_support_witness(actor,direction)
				else:
					actor.global_transform=post_slide
	if not bool(position_allowed.call(actor.global_position)):
		return _rollback_contact(actor,before,direction,attempted)
	return {"accepted":true,"stepped":stepped,"attempted":attempted,"supported":motor_supported(actor),"native_floor":actor.is_on_floor(),"displacement":actor.global_position-before.origin}
