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

func sample_foot(actor: CharacterBody3D, points: PackedVector3Array, grounded: bool, reference_y: float) -> Dictionary:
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
		var ray := PhysicsRayQueryParameters3D.create(p+Vector3.UP*ABOVE,p-Vector3.UP*BELOW,actor.collision_mask,[actor.get_rid()])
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
func correct_vertical(actor: CharacterBody3D, rig: Skeleton3D, contact: RefCounted, solver: RefCounted, chains: Array[Vector3i], grounded: bool, reference_y: float) -> Dictionary:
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
		if not bool(solver.call("apply_vertical_leg",rig,chain,offset)):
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
		if not same_support or absf(float(corrected.get("clearance",INF))-TARGET_CLEARANCE)>0.003:
			for i in range(3):
				rig.set_bone_pose_rotation(chain[i],saved[i])
			rig.force_update_all_bone_transforms()
			item["reason"]="weighted_clearance_rejected"
			continue
		item["accepted"]=true
		item["corrected_clearance"]=corrected["clearance"]
		accepted+=1
	return {"feet":feet,"accepted":accepted}
