class_name NativeFootLock3D
extends RefCounted
## Experimental flat-ground contact correction, visual skeleton only.
## No actor transform, collision shape, root motion or physical speed changes.
## Caller must feed the fresh authored animation and weighted sole height
## every tick. Slopes, steps, stairs and airborne motion are not supported.
const ACQUIRE_HEIGHT := 0.025
const RELEASE_HEIGHT := 0.055
const MAX_OFFSET := 0.12
const RELEASE_DRIFT := 0.22
const EPS := 0.000001
var anchors: Array[Vector3] = [Vector3.ZERO,Vector3.ZERO]
var active: Array[bool] = [false,false]
var suppressed: Array[bool] = [false,false]

func reset() -> void:
	for side in range(2):
		_clear_side(side)

func _clear_side(side: int) -> void:
	anchors[side]=Vector3.ZERO
	active[side]=false
	suppressed[side]=false

## Anchor horizontal toe position while a real weighted sole is near the
## flat floor. Independent left/right anchors; fade out during lift-off or
## excessive drift rather than yanking the leg beyond its reach.
func contact_offset(side: int, toe: Vector3, sole_y: float, floor_y: float, grounded: bool) -> Vector3:
	if side<0 or side>=2:
		return Vector3.ZERO
	if not grounded or not toe.is_finite() or not is_finite(sole_y) or not is_finite(floor_y):
		_clear_side(side)
		return Vector3.ZERO
	var height := sole_y-floor_y
	if height>=RELEASE_HEIGHT:
		_clear_side(side)
		return Vector3.ZERO
	if height < -0.012:
		_clear_side(side)
		return Vector3.ZERO
	if suppressed[side]:
		return Vector3.ZERO
	var flat := Vector3(toe.x,0.0,toe.z)
	if not active[side]:
		if height<=ACQUIRE_HEIGHT:
			anchors[side]=flat
			active[side]=true
		return Vector3.ZERO
	var offset := anchors[side]-flat
	var drift := offset.length()
	if drift>=RELEASE_DRIFT:
		active[side]=false
		suppressed[side]=true
		return Vector3.ZERO
	var height_weight := 1.0-smoothstep(ACQUIRE_HEIGHT,RELEASE_HEIGHT,height)
	var reach_weight := 1.0-smoothstep(MAX_OFFSET,RELEASE_DRIFT,drift)
	return offset.limit_length(MAX_OFFSET)*height_weight*reach_weight

## Analytic two-link solution in rig space. Use the existing animated knee
## as the bend-plane reference. Reject degenerate planes; don't invent a
## knee direction or stretch a limb. Clamp unreachable goals to the annulus.
func solve_leg(hip: Vector3, knee: Vector3, ankle: Vector3, target: Vector3) -> Dictionary:
	if not hip.is_finite() or not knee.is_finite() or not ankle.is_finite() or not target.is_finite():
		return {}
	var upper := hip.distance_to(knee)
	var lower := knee.distance_to(ankle)
	var aim := target-hip
	var distance := aim.length()
	if minf(upper,lower)<=EPS or distance<=EPS:
		return {}
	var axis := aim/distance
	var pole := knee-hip
	pole -= axis*pole.dot(axis)
	if pole.length()<=EPS:
		return {}
	pole=pole.normalized()
	var margin := minf(upper,lower)*0.00001
	var reach := clampf(distance,absf(upper-lower)+margin,upper+lower-margin)
	var along := (upper*upper-lower*lower+reach*reach)/(2.0*reach)
	var height := sqrt(maxf(0.0,upper*upper-along*along))
	var solved_knee := hip+axis*along+pole*height
	var solved_ankle := hip+axis*reach
	if not solved_knee.is_finite() or not solved_ankle.is_finite():
		return {}
	return {"knee":solved_knee,"ankle":solved_ankle}

func _set_global_rotation(rig: Skeleton3D, index: int, desired: Basis) -> bool:
	var parent := rig.get_bone_parent(index)
	var parent_basis := rig.get_bone_global_pose(parent).basis if parent>=0 else Basis.IDENTITY
	if not parent_basis.is_finite() or parent_basis.determinant()<=EPS:
		return false
	var local := parent_basis.inverse()*desired
	if not local.is_finite() or local.determinant()<=EPS:
		return false
	var q := local.orthonormalized().get_rotation_quaternion().normalized()
	if not q.is_finite():
		return false
	rig.set_bone_pose_rotation(index,q)
	rig.force_update_all_bone_transforms()
	return true

func _rotate_segment(rig: Skeleton3D, index: int, child: int, target: Vector3) -> bool:
	var pose := rig.get_bone_global_pose(index)
	var before := rig.get_bone_global_pose(child).origin-pose.origin
	var after := target-pose.origin
	if before.length()<=EPS or after.length()<=EPS:
		return false
	var turn := Quaternion(before.normalized(),after.normalized())
	return _set_global_rotation(rig,index,Basis(turn)*pose.basis)

## The offset is measured in world metres but solved in skeleton space.
## Only local rotations change. Verify the evaluated chain and restore the
## exact input rotations if an unusual rig/scale prevents a valid solve.
func apply_leg(rig: Skeleton3D, chain: Vector3i, world_offset: Vector3) -> bool:
	return _apply_leg_offset(rig,chain,world_offset,false)

## Terrain-only vertical solve. No change to legacy horizontal anchoring.
## Do not accept a reach-clamped target which misses its actual support.
func apply_vertical_leg(rig: Skeleton3D, chain: Vector3i, offset_y: float) -> bool:
	return _apply_leg_offset(rig,chain,Vector3.UP*offset_y,true)

func _apply_leg_offset(rig: Skeleton3D, chain: Vector3i, world_offset: Vector3, vertical: bool) -> bool:
	if not is_instance_valid(rig) or not world_offset.is_finite():
		return false
	if world_offset.length()>MAX_OFFSET+EPS:
		return false
	if vertical:
		if Vector2(world_offset.x,world_offset.z).length()>EPS:
			return false
	elif absf(world_offset.y)>EPS:
		return false
	if mini(chain.x,mini(chain.y,chain.z))<0 or maxi(chain.x,maxi(chain.y,chain.z))>=rig.get_bone_count():
		return false
	if rig.get_bone_parent(chain.y)!=chain.x or rig.get_bone_parent(chain.z)!=chain.y:
		return false
	if world_offset.length()<=EPS:
		return true
	var world_basis := rig.global_basis
	if not world_basis.is_finite() or world_basis.determinant()<=EPS:
		return false
	rig.force_update_all_bone_transforms()
	var hip := rig.get_bone_global_pose(chain.x)
	var knee := rig.get_bone_global_pose(chain.y)
	var foot := rig.get_bone_global_pose(chain.z)
	var target := foot.origin+world_basis.inverse()*world_offset
	var solved := solve_leg(hip.origin,knee.origin,foot.origin,target)
	if solved.is_empty():
		return false
	var saved: Array[Quaternion] = [rig.get_bone_pose_rotation(chain.x),rig.get_bone_pose_rotation(chain.y),rig.get_bone_pose_rotation(chain.z)]
	var ok := _rotate_segment(rig,chain.x,chain.y,solved["knee"])
	if ok:
		ok=_rotate_segment(rig,chain.y,chain.z,solved["ankle"])
	if ok:
		ok=_set_global_rotation(rig,chain.z,foot.basis)
	if ok:
		var h := rig.get_bone_global_pose(chain.x).origin
		var k := rig.get_bone_global_pose(chain.y).origin
		var a := rig.get_bone_global_pose(chain.z)
		var upper := hip.origin.distance_to(knee.origin)
		var lower := knee.origin.distance_to(foot.origin)
		var tolerance := maxf(EPS*10.0,(upper+lower)*0.0001)
		var goal: Vector3 = solved["ankle"]
		ok=h.distance_to(hip.origin)<=tolerance and absf(h.distance_to(k)-upper)<=tolerance and absf(k.distance_to(a.origin)-lower)<=tolerance and a.origin.distance_to(goal)<=tolerance
		ok=ok and a.basis.orthonormalized().get_rotation_quaternion().angle_to(foot.basis.orthonormalized().get_rotation_quaternion())<=0.002
		# A reach clamp may move the ankle vertically: flat contact only.
		var actual_world := world_basis*(a.origin-foot.origin)
		if vertical:
			ok=ok and actual_world.is_finite() and actual_world.distance_to(world_offset)<=0.002 and actual_world.length()<=MAX_OFFSET+0.001
		else:
			ok=ok and actual_world.is_finite() and absf(actual_world.y)<=0.005 and actual_world.length()<=MAX_OFFSET+0.001
	if not ok:
		rig.set_bone_pose_rotation(chain.x,saved[0])
		rig.set_bone_pose_rotation(chain.y,saved[1])
		rig.set_bone_pose_rotation(chain.z,saved[2])
		rig.force_update_all_bone_transforms()
	return ok

## Smooth only the additive local IK correction relative to the authored
## animation, never the complete pose. At 60 Hz this permits at most 0.08
## rad of correction change per tick. The candidate must still pass actual
## evaluated-pose and sole-clearance checks.
func smooth_rotation_correction(previous: Quaternion, desired: Quaternion, delta: float) -> Quaternion:
	if not previous.is_finite() or previous.length_squared()<=EPS:
		return Quaternion.IDENTITY
	var start := previous.normalized()
	if not desired.is_finite() or desired.length_squared()<=EPS or not is_finite(delta) or delta<=0.0:
		return start
	var goal := desired.normalized()
	if start.dot(goal)<0.0:
		goal=-goal
	var angle := start.angle_to(goal)
	if angle<=EPS:
		return goal
	return start.slerp(goal,minf(1.0,4.8*minf(delta,0.1)/angle)).normalized()

## Retain the proven backward-only correction across animation ticks. reset()
## resets contact anchors only (including the original phase-fixture reset).
## Clear this dictionary on explicit rig replacement/teleport by caller.
var previous_corrections: Dictionary = {}

func apply_backward_contact(rig: Skeleton3D, contact: RefCounted, chains: Array[Vector3i], raw_toes: Array[Vector3], raw_sole: Vector2, floor_y: float, allowed_contact: bool, delta: float) -> Dictionary:
	var lock_attempts := 0
	var lock_accepted := 0
	var lock_rejected := 0
	for side in range(2):
		var chain: Vector3i = chains[side]
		var raw_rotations: Dictionary = {}
		var raw_foot := rig.get_bone_global_pose(chain.z)
		for bone in [chain.x,chain.y,chain.z]:
			raw_rotations[bone]=rig.get_bone_pose_rotation(bone)
		var offset := contact_offset(side,raw_toes[side],raw_sole[side],floor_y,allowed_contact)
		var target_corrections: Dictionary = {}
		if offset.length()>0.000001 and apply_leg(rig,chain,offset):
			for bone in raw_rotations:
				var raw: Quaternion = raw_rotations[bone]
				target_corrections[bone]=(raw.inverse()*rig.get_bone_pose_rotation(bone)).normalized()
		for bone in raw_rotations:
			rig.set_bone_pose_rotation(bone,raw_rotations[bone])
		var candidate_corrections: Dictionary = {}
		var has_correction := false
		for bone in raw_rotations:
			var raw: Quaternion = raw_rotations[bone]
			var previous: Quaternion = previous_corrections.get(bone,Quaternion.IDENTITY)
			var desired: Quaternion = target_corrections.get(bone,Quaternion.IDENTITY)
			var correction := smooth_rotation_correction(previous,desired,delta)
			candidate_corrections[bone]=correction
			has_correction=has_correction or correction.angle_to(Quaternion.IDENTITY)>0.00001
			rig.set_bone_pose_rotation(bone,(raw*correction).normalized())
		rig.force_update_all_bone_transforms()
		if not has_correction:
			for bone in candidate_corrections:
				previous_corrections[bone]=Quaternion.IDENTITY
			if offset.length()>0.000001:
				lock_attempts+=1
				lock_rejected+=1
			continue
		lock_attempts+=1
		var candidate_sole: Vector2 = contact.sole_heights()
		var candidate_foot := rig.get_bone_global_pose(chain.z)
		var foot_angle := raw_foot.basis.orthonormalized().get_rotation_quaternion().angle_to(candidate_foot.basis.orthonormalized().get_rotation_quaternion())
		var shift := rig.global_basis*(candidate_foot.origin-raw_foot.origin)
		if not candidate_sole.is_finite() or floor_y-minf(candidate_sole.x,candidate_sole.y)>=0.012 or foot_angle>0.10 or absf(shift.y)>0.012 or shift.length()>0.121:
			# Reject a physically implausible partial correction.
			# A resulting discontinuity is counted by the unchanged
			# full-route pose-step gate, never hidden from QA.
			for bone in raw_rotations:
				rig.set_bone_pose_rotation(bone,raw_rotations[bone])
				previous_corrections[bone]=Quaternion.IDENTITY
			rig.force_update_all_bone_transforms()
			lock_rejected+=1
		else:
			for bone in candidate_corrections:
				previous_corrections[bone]=candidate_corrections[bone]
			lock_accepted+=1
	return {"attempts":lock_attempts,"accepted":lock_accepted,"rejected":lock_rejected,"sole_heights":contact.sole_heights()}
