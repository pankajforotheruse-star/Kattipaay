class_name NativeTerrainSupport3D
extends RefCounted
## Experimental support detection only. Never moves the actor, skeleton
## or terrain. Call from physics with independently evaluated world soles.
## A coherent local plane is a conservative proxy, not a full contact patch.
const ABOVE := 0.18
const BELOW := 0.20
const MAX_RISE := 0.32
const MAX_DROP := 0.28
const PLANE_TOLERANCE := 0.012
const NORMAL_COHERENCE := 0.985
const CONTACT_BAND := 0.055
const TARGET_CLEARANCE := 0.004
const MAX_CORRECTION := 0.12

func _unsupported(reason: String, rays: int = 0) -> Dictionary:
	return {"supported":false,"reason":reason,"rays":rays}

## Select actual sole vertices, not invented rectangular corner points.
## The central sample plus four extrema give at most five raycasts per foot.
func _indices(points: PackedVector3Array, center: Vector3) -> Array[int]:
	var middle := 0
	var min_x := 0
	var max_x := 0
	var min_z := 0
	var max_z := 0
	var distance := INF
	for i in range(points.size()):
		var p := points[i]
		var d := Vector2(p.x-center.x,p.z-center.z).length_squared()
		if d < distance:
			distance=d
			middle=i
		if p.x<points[min_x].x: min_x=i
		if p.x>points[max_x].x: max_x=i
		if p.z<points[min_z].z: min_z=i
		if p.z>points[max_z].z: max_z=i
	var selected: Array[int] = []
	for i in [middle,min_x,max_x,min_z,max_z]:
		if not selected.has(i):
			selected.append(i)
	return selected

func sample_foot(actor: CharacterBody3D, points: PackedVector3Array, grounded: bool, reference_y: float, flat_writing_probe: bool = false, audit_envelope: bool = false) -> Dictionary:
	if not grounded or not is_instance_valid(actor) or not actor.is_inside_tree() or not is_finite(reference_y):
		return _unsupported("airborne_or_invalid_actor")
	if points.size()<3 or points.size()>1500:
		return _unsupported("invalid_footprint_size")
	var center := Vector3.ZERO
	var low := Vector3(INF,INF,INF)
	var high := Vector3(-INF,-INF,-INF)
	for p in points:
		if not p.is_finite():
			return _unsupported("invalid_sole")
		center+=p
		low=low.min(p)
		high=high.max(p)
	center/=float(points.size())
	if high.x-low.x<0.01 or high.z-low.z<0.01 or high.y-low.y>0.35 or high.x-low.x>0.60 or high.z-low.z>0.60:
		return _unsupported("degenerate_footprint")
	var indices := _indices(points,center)
	if indices.size()<3:
		return _unsupported("insufficient_coverage")
	var space := actor.get_world_3d().direct_space_state
	var hits: Array[Dictionary] = []
	var rays := 0
	for i in indices:
		var p := points[i]
		# A stationary writing shoe can be tilted enough that its upper
		# sampled vertices are more than BELOW above the verified floor.
		# Probe down to the physical reference plane only in writing mode;
		# do not extend the gait contact acquisition band or slope rays.
		var start := p+Vector3.UP*ABOVE
		var end := p-Vector3.UP*BELOW
		if flat_writing_probe:
			start.y=maxf(start.y,reference_y+ABOVE)
			end.y=reference_y-.04
		elif audit_envelope:
			# QA readback only: a high swing shoe is not missing ground
			# simply because its regular acquisition ray is too short.
			# The original normal, height, static and coherence gates
			# still apply. No runtime correction uses this envelope.
			start.y=maxf(start.y,reference_y+MAX_RISE)
			end.y=minf(end.y,reference_y-MAX_DROP)
		var ray := PhysicsRayQueryParameters3D.create(start,end,actor.collision_mask,[actor.get_rid()])
		ray.collide_with_areas=false
		ray.hit_from_inside=false
		var hit := space.intersect_ray(ray)
		rays+=1
		if hit.is_empty():
			return _unsupported("missing_support",rays)
		# Moving supports need their own tracked anchors. Fail closed here.
		if not hit["collider"] is StaticBody3D:
			return _unsupported("nonstatic_support",rays)
		var n: Vector3 = hit["normal"]
		var at: Vector3 = hit["position"]
		if not n.is_finite() or not at.is_finite() or n.y<cos(actor.floor_max_angle) or at.y-reference_y>MAX_RISE or at.y-reference_y< -MAX_DROP:
			return _unsupported("steep_or_out_of_range",rays)
		if flat_writing_probe and (n.y<.999 or absf(at.y-reference_y)>.012):
			return _unsupported("writing_foot_not_on_reference_plane",rays)
		hits.append(hit)
	var origin: Vector3 = hits[0]["position"]
	var normal: Vector3 = hits[0]["normal"]
	for hit in hits:
		var n: Vector3 = hit["normal"]
		var p: Vector3 = hit["position"]
		if n.dot(normal)<NORMAL_COHERENCE or absf(normal.dot(p-origin))>PLANE_TOLERANCE:
			return _unsupported("discontinuous_support",rays)
	# Evaluate every weighted sole vertex against the verified plane, even
	# though only a bounded subset was raycast. Report vertical clearance,
	# not distance from the ankle or assumed world floor.
	var clearance := INF
	for p in points:
		clearance=minf(clearance,normal.dot(p-origin)/normal.y)
	var height := origin.y-(normal.x*(center.x-origin.x)+normal.z*(center.z-origin.z))/normal.y
	if not is_finite(clearance) or not is_finite(height):
		return _unsupported("invalid_plane",rays)
	var near_contact := clearance<=CONTACT_BAND
	var offset := clampf(TARGET_CLEARANCE-clearance,-MAX_CORRECTION,MAX_CORRECTION) if near_contact else 0.0
	return {"supported":true,"height":height,"normal":normal,"clearance":clearance,
		"near_contact":near_contact,"vertical_offset":offset,"rays":rays}

## Isolated vertical correction experiment on fresh authored poses.
## Requires coherent support, verifies actual skin clearance after the solve,
## and rolls back any unsuccessful change. No orientation alignment,
## pelvis movement, temporal smoothing or unsupported-edge planting yet.
func correct_vertical(actor: CharacterBody3D, rig: Skeleton3D, contact: RefCounted, solver: RefCounted, chains: Array[Vector3i], grounded: bool, reference_y: float, allow_partial_penetration: bool = false) -> Dictionary:
	var feet: Array[Dictionary] = []
	var accepted := 0
	if not is_instance_valid(rig) or not is_instance_valid(contact) or not is_instance_valid(solver) or chains.size()!=2:
		return {"feet":feet,"accepted":accepted}
	var points: Array = contact.call("sole_world_points")
	if points.size()!=2:
		return {"feet":feet,"accepted":accepted}
	for side in range(2):
		var raw := sample_foot(actor,points[side],grounded,reference_y)
		var item := raw.duplicate()
		item["accepted"]=false
		feet.append(item)
		if not raw.get("supported",false) or not raw.get("near_contact",false):
			continue
		var offset: float = raw["vertical_offset"]
		item["corrected_clearance"]=raw["clearance"]
		# Millimetre-scale differences do not justify perturbing a good pose.
		if absf(offset)<=0.003:
			continue
		var chain := chains[side]
		if mini(chain.x,mini(chain.y,chain.z))<0 or maxi(chain.x,maxi(chain.y,chain.z))>=rig.get_bone_count():
			item["reason"]="invalid_chain"
			continue
		var saved: Array[Quaternion] = []
		for bone in [chain.x,chain.y,chain.z]:
			saved.append(rig.get_bone_pose_rotation(bone))
		# A deeply penetrating authored foot can require more than the
		# allowed 12cm lift, or exceed the analytic leg's reachable target.
		# For temporal IK only, search a bounded set of smaller upward
		# targets rather than discard every safe partial improvement.
		# The original exact-contact API remains strict by default.
		var partial_allowed := allow_partial_penetration and float(raw["clearance"])< -CONTACT_BAND and offset>0.0
		var fractions: Array[float] = [1.0]
		if partial_allowed:
			fractions.append(.75)
			fractions.append(.5)
			fractions.append(.25)
		for fraction in fractions:
			var requested := offset*fraction
			if not bool(solver.call("apply_vertical_leg",rig,chain,requested)):
				item["reason"]="unreachable_leg"
				continue
			var evaluated: Array = contact.call("sole_world_points")
			var corrected: Dictionary = {}
			if evaluated.size()==2:
				corrected=sample_foot(actor,evaluated[side],grounded,reference_y)
			var same_support := false
			if corrected.get("supported",false):
				var normal: Vector3 = corrected["normal"]
				var old_normal: Vector3 = raw["normal"]
				same_support=normal.dot(old_normal)>=NORMAL_COHERENCE and absf(float(corrected["height"])-float(raw["height"]))<=0.004
			var clearance := float(corrected.get("clearance",INF))
			var exact := absf(clearance-TARGET_CLEARANCE)<=0.003
			var partial := partial_allowed and clearance<=TARGET_CLEARANCE+.003 and clearance-float(raw["clearance"])>=.003
			if same_support and (exact or partial):
				item.erase("reason")
				item["accepted"]=true
				item["partial_target"]=not exact
				item["requested_offset"]=requested
				item["corrected_clearance"]=clearance
				accepted+=1
				break
			for i in range(3):
				rig.set_bone_pose_rotation(chain[i],saved[i])
			rig.force_update_all_bone_transforms()
			item["reason"]="weighted_clearance_rejected"
	return {"feet":feet,"accepted":accepted}

## Experimental stateful additive IK. The previous instantaneous solve
## remains available as a baseline. Each call starts from a fresh authored
## pose, never from last tick's corrected skeleton. State is rig-local.
var temporal_rotations: Dictionary = {}
var temporal_rig_id: int = 0

## Without ankle alignment or pelvis compensation, a vertical-only solve
## on a tilted plane has lower confidence than a level step top. Limit the
## coordinated additive excursion on slopes so even a fail-closed reset
## cannot introduce a large snap. Fade the envelope across shallow grades.
const SLOPE_RESET_ANGLE := 0.135
func temporal_goal_scale(peak: float, normal: Vector3) -> float:
	if not is_finite(peak) or peak<0.0 or not normal.is_finite() or normal.length_squared()<.000001:
		return 0.0
	if peak<=SLOPE_RESET_ANGLE:
		return 1.0
	var slope := acos(clampf(normal.normalized().y,-1.0,1.0))
	var confidence := smoothstep(deg_to_rad(5.0),deg_to_rad(15.0),slope)
	return lerpf(1.0,SLOPE_RESET_ANGLE/peak,confidence)

func reset_temporal() -> void:
	temporal_rotations.clear()
	temporal_rig_id=0

func correct_vertical_temporal(actor: CharacterBody3D, rig: Skeleton3D, contact: RefCounted, solver: RefCounted, chains: Array[Vector3i], grounded: bool, reference_y: float, delta: float) -> Dictionary:
	if not is_instance_valid(rig) or not is_instance_valid(contact) or not is_instance_valid(solver) or chains.size()!=2 or not is_finite(delta) or delta<=0.0:
		reset_temporal()
		return {"feet":[],"accepted":0}
	if temporal_rig_id!=rig.get_instance_id():
		reset_temporal()
		temporal_rig_id=rig.get_instance_id()
	var authored: Dictionary = {}
	for chain in chains:
		if mini(chain.x,mini(chain.y,chain.z))<0 or maxi(chain.x,maxi(chain.y,chain.z))>=rig.get_bone_count() or rig.get_bone_parent(chain.y)!=chain.x or rig.get_bone_parent(chain.z)!=chain.y:
			reset_temporal()
			return {"feet":[],"accepted":0}
		for bone in [chain.x,chain.y,chain.z]:
			if authored.has(bone):
				reset_temporal()
				return {"feet":[],"accepted":0}
			authored[bone]=rig.get_bone_pose_rotation(bone)
	var target := correct_vertical(actor,rig,contact,solver,chains,grounded,reference_y,true)
	var feet: Array = target["feet"]
	if feet.size()!=2:
		reset_temporal()
		return {"feet":[],"accepted":0}
	var desired: Dictionary = {}
	for bone in authored:
		var raw: Quaternion = authored[bone]
		desired[bone]=(raw.inverse()*rig.get_bone_pose_rotation(bone)).normalized()
		rig.set_bone_pose_rotation(bone,raw)
	rig.force_update_all_bone_transforms()
	var accepted := 0
	for side in range(2):
		var chain := chains[side]
		var item: Dictionary = feet[side]
		var supported: bool = item.get("supported",false)
		var near: bool = item.get("near_contact",false)
		var target_accepted: bool = item.get("accepted",false)
		item["accepted"]=false
		item["instant_accepted"]=target_accepted
		if supported:
			item["corrected_clearance"]=item["clearance"]
		var raw_foot := rig.get_bone_global_pose(chain.z)
		var candidate: Dictionary = {}
		var active := false
		# Advance linked joints by the same fraction of their shortest arcs.
		# Independent caps can distort a coordinated bent-knee solution.
		var goals: Dictionary = {}
		var peak_goal := 0.0
		for bone in [chain.x,chain.y,chain.z]:
			var goal: Quaternion = desired[bone] if target_accepted else Quaternion.IDENTITY
			if goal.dot(Quaternion.IDENTITY)<0.0:
				goal=-goal
			goals[bone]=goal
			peak_goal=maxf(peak_goal,goal.angle_to(Quaternion.IDENTITY))
		var goal_scale := temporal_goal_scale(peak_goal,item.get("normal",Vector3.UP))
		for bone in goals:
			var goal: Quaternion = goals[bone]
			goals[bone]=Quaternion.IDENTITY.slerp(goal,goal_scale).normalized()
		var peak_arc := 0.0
		for bone in [chain.x,chain.y,chain.z]:
			var previous: Quaternion = temporal_rotations.get(bone,Quaternion.IDENTITY)
			var goal: Quaternion = goals[bone]
			peak_arc=maxf(peak_arc,previous.angle_to(goal))
		for bone in [chain.x,chain.y,chain.z]:
			var previous: Quaternion = temporal_rotations.get(bone,Quaternion.IDENTITY)
			var goal: Quaternion = goals[bone]
			var arc := previous.angle_to(goal)
			var joint_delta := minf(delta,.1)*arc/peak_arc if peak_arc>.000001 else delta
			var correction: Quaternion = solver.call("smooth_rotation_correction",previous,goal,joint_delta) if arc>.000001 else goal
			candidate[bone]=correction
			active=active or correction.angle_to(Quaternion.IDENTITY)>0.00001
			var raw: Quaternion = authored[bone]
			rig.set_bone_pose_rotation(bone,(raw*correction).normalized())
		rig.force_update_all_bone_transforms()
		var candidate_foot := rig.get_bone_global_pose(chain.z)
		var shift := rig.global_basis*(candidate_foot.origin-raw_foot.origin)
		var angle := raw_foot.basis.orthonormalized().get_rotation_quaternion().angle_to(candidate_foot.basis.orthonormalized().get_rotation_quaternion())
		var valid := grounded and shift.is_finite() and shift.length()<=MAX_CORRECTION+.001 and Vector2(shift.x,shift.z).length()<=.025 and angle<=.10
		var corrected: Dictionary = {}
		if valid and active and supported:
			var evaluated: Array = contact.call("sole_world_points")
			if evaluated.size()==2:
				corrected=sample_foot(actor,evaluated[side],grounded,reference_y)
			valid=corrected.get("supported",false)
			if valid:
				var normal: Vector3 = corrected["normal"]
				var old_normal: Vector3 = item["normal"]
				var clearance: float = corrected["clearance"]
				var raw_clearance: float = item["clearance"]
				valid=normal.dot(old_normal)>=NORMAL_COHERENCE and absf(float(corrected["height"])-float(item["height"]))<=.008
				valid=valid and clearance>=minf(0.0,raw_clearance)-.001
				if near:
					valid=valid and absf(clearance-TARGET_CLEARANCE)<=absf(raw_clearance-TARGET_CLEARANCE)+.001
		elif active and not supported:
			# Unsupported feet cannot acquire or retain a ground anchor.
			# Only upward/neutral visual release is allowed; otherwise reset.
			valid=valid and not target_accepted and shift.y>=-.002
		if not valid:
			for bone in candidate:
				rig.set_bone_pose_rotation(bone,authored[bone])
				temporal_rotations.erase(bone)
			rig.force_update_all_bone_transforms()
			if active:
				item["temporal_reason"]="unsafe_partial_pose_reset"
			continue
		for bone in candidate:
			temporal_rotations[bone]=candidate[bone]
		if active and supported and not corrected.is_empty():
			item["corrected_clearance"]=corrected["clearance"]
			if near and absf(float(corrected["clearance"])-TARGET_CLEARANCE)<absf(float(item["clearance"])-TARGET_CLEARANCE)-.0001:
				item["accepted"]=true
				accepted+=1
		elif active:
			item["temporal_reason"]="unsupported_visual_release"
	return {"feet":feet,"accepted":accepted}

## Classify collision geometry independently of animated foot height. A high
## swing foot must not make an otherwise level floor look uneven.
## This is a conservative route-selection probe, not a planting solver.
## Missing/steep/moving support is unknown, never permission to plant.
func classify_ground(actor: CharacterBody3D, reference_y: float) -> String:
	if not is_instance_valid(actor) or not actor.is_inside_tree() or not is_finite(reference_y):
		return "unknown"
	var center := actor.global_position
	var space := actor.get_world_3d().direct_space_state
	var low := INF
	var high := -INF
	var tilted := false
	for x in [-.45,0.0,.45]:
		for z in [-.45,0.0,.45]:
			var point := Vector3(center.x+x,reference_y,center.z+z)
			var ray := PhysicsRayQueryParameters3D.create(point+Vector3.UP*MAX_RISE,point-Vector3.UP*MAX_DROP,actor.collision_mask,[actor.get_rid()])
			ray.collide_with_areas=false
			ray.hit_from_inside=false
			var hit := space.intersect_ray(ray)
			if hit.is_empty() or not hit["collider"] is StaticBody3D:
				return "unknown"
			var normal: Vector3 = hit["normal"]
			var at: Vector3 = hit["position"]
			if not normal.is_finite() or not at.is_finite() or normal.y<cos(actor.floor_max_angle):
				return "unknown"
			tilted=tilted or normal.y<.999
			low=minf(low,at.y)
			high=maxf(high,at.y)
	if tilted or high-low>.008:
		return "uneven"
	if absf(low-reference_y)>.012 or absf(high-reference_y)>.012:
		return "unknown"
	return "flat"

## Isolated animation-only short-drop candidate. This never changes body
## velocity, transforms, gravity, collision state or foot-IK eligibility.
## Once an airborne episode is rejected it cannot be reacquired mid-air.
const SHORT_DROP_MAX_HEIGHT := .20
const SHORT_DROP_MAX_TIME := .12
const SHORT_DROP_GAITS := ["walk","jog","backward","strafe_left","strafe_right","forward_left","forward_right","backward_left","backward_right"]
var drop_last_grounded := false
var drop_active := false
var drop_last_ground_y := 0.0
var drop_start_y := 0.0
var drop_elapsed := 0.0

func reset_short_drop() -> void:
	drop_last_grounded=false
	drop_active=false
	drop_last_ground_y=0.0
	drop_start_y=0.0
	drop_elapsed=0.0

func _short_drop_support(actor: CharacterBody3D, reference_y: float, planar: Vector3) -> bool:
	var forward := planar.normalized()
	var lateral := Vector3(-forward.z,0,forward.x)
	var center := Vector3(actor.global_position.x,reference_y,actor.global_position.z)
	var low := INF
	var high := -INF
	var space := actor.get_world_3d().direct_space_state
	for offset in [Vector3.ZERO,forward*.18,lateral*.16,-lateral*.16]:
		var point: Vector3 = center+offset
		var ray := PhysicsRayQueryParameters3D.create(point+Vector3.UP*.02,point-Vector3.UP*SHORT_DROP_MAX_HEIGHT,actor.collision_mask,[actor.get_rid()])
		ray.collide_with_areas=false
		ray.hit_from_inside=false
		var hit := space.intersect_ray(ray)
		if hit.is_empty() or not hit["collider"] is StaticBody3D:
			return false
		var normal: Vector3 = hit["normal"]
		var at: Vector3 = hit["position"]
		if not normal.is_finite() or not at.is_finite() or normal.y<.98 or at.y>reference_y+.003 or drop_start_y-at.y>SHORT_DROP_MAX_HEIGHT or drop_start_y-at.y<.005:
			return false
		low=minf(low,at.y)
		high=maxf(high,at.y)
	return high-low<=.008

func visual_grounded_for_short_drop(actor: CharacterBody3D, reference_y: float, grounded: bool, jumped: bool, recent_step: bool, velocity: Vector3, vertical_speed: float, gait: String, delta: float) -> bool:
	if not is_instance_valid(actor) or not actor.is_inside_tree() or not is_finite(reference_y) or not velocity.is_finite() or not is_finite(vertical_speed) or not is_finite(delta) or delta<=0.0 or delta>.034 or jumped:
		reset_short_drop()
		return grounded
	if grounded:
		drop_last_grounded=true
		drop_last_ground_y=reference_y
		drop_active=false
		drop_elapsed=0.0
		return true
	var was_grounded := drop_last_grounded
	drop_last_grounded=false
	if was_grounded:
		drop_start_y=drop_last_ground_y
		drop_elapsed=0.0
		drop_active=true
	var planar := Vector3(velocity.x,0,velocity.z)
	if not drop_active or recent_step or not gait in SHORT_DROP_GAITS or planar.length()<.24 or vertical_speed>.01 or vertical_speed< -2.4:
		drop_active=false
		return false
	drop_elapsed+=delta
	if drop_elapsed>SHORT_DROP_MAX_TIME or not _short_drop_support(actor,reference_y,planar):
		drop_active=false
		return false
	return true
