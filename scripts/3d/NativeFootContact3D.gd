class_name NativeFootContact3D
extends RefCounted
## Candidate: evaluate weighted sole vertices using the imported skin, not
## ankle origins. This is bounded visual grounding, not leg IK or root motion.
const SOLE_BAND := 0.105
const MAX_LIFT := 0.18
const FLOOR_CLEARANCE := 0.004
const RELEASE_RATE := 14.0
var samples: Array[Dictionary] = []
var skeleton: Skeleton3D
var lift := 0.0

func install(rig: Skeleton3D, meshes: Array[Node], foot_bones: Array[int], floor_y: float) -> bool:
	samples.clear()
	skeleton = rig
	lift = 0.0
	if not is_instance_valid(rig) or foot_bones.size() != 4 or foot_bones.has(-1):
		return false
	var side_count := [0, 0]
	for node in meshes:
		var mesh := node as MeshInstance3D
		if mesh == null or mesh.skin == null or mesh.mesh == null:
			continue
		var skin := mesh.skin
		var binds: Array[int] = []
		for i in range(skin.get_bind_count()):
			var named := skin.get_bind_name(i)
			var index := rig.find_bone(named) if not named.is_empty() else skin.get_bind_bone(i)
			binds.append(index)
		for surface in range(mesh.mesh.get_surface_count()):
			var arrays := mesh.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var indices = arrays[Mesh.ARRAY_BONES]
			var weights = arrays[Mesh.ARRAY_WEIGHTS]
			if indices == null or weights == null or vertices.is_empty():
				continue
			var stride := int(indices.size() / vertices.size())
			if stride < 1 or indices.size() != weights.size() or stride * vertices.size() != indices.size():
				return false
			for i in range(vertices.size()):
				var points: Array[Vector3] = []
				var joints: Array[int] = []
				var amounts: Array[float] = []
				var side_weights := [0.0, 0.0]
				var rest_position := Vector3.ZERO
				var total := 0.0
				for j in range(stride):
					var weight := float(weights[i * stride + j])
					if weight <= 0.00001:
						continue
					var bind := int(indices[i * stride + j])
					if bind < 0 or bind >= binds.size() or binds[bind] < 0:
						return false
					var bone := binds[bind]
					var local := skin.get_bind_pose(bind) * vertices[i]
					points.append(local)
					joints.append(bone)
					amounts.append(weight)
					rest_position += (rig.get_bone_global_rest(bone) * local) * weight
					total += weight
					if bone == foot_bones[0] or bone == foot_bones[2]:
						side_weights[0] += weight
					elif bone == foot_bones[1] or bone == foot_bones[3]:
						side_weights[1] += weight
				if total < 0.99 or total > 1.01:
					continue
				var side := 0 if side_weights[0] >= side_weights[1] else 1
				var world_rest := mesh.global_transform * (rest_position / total)
				if side_weights[side] < 0.5 or world_rest.y > floor_y + SOLE_BAND or world_rest.y < floor_y - 0.03:
					continue
				samples.append({"mesh": mesh, "points": points, "joints": joints, "weights": amounts, "total": total, "side": side})
				side_count[side] += 1
	print("NATIVE_SOLE_SAMPLES left=", side_count[0], " right=", side_count[1])
	return side_count[0] >= 3 and side_count[1] >= 3 and samples.size() <= 1500

func sole_heights() -> Vector2:
	var result := Vector2(INF, INF)
	var poses: Array[Transform3D] = []
	for i in range(skeleton.get_bone_count()):
		poses.append(skeleton.get_bone_global_pose(i))
	for sample in samples:
		var p := Vector3.ZERO
		for i in range(sample["joints"].size()):
			p += (poses[sample["joints"][i]] * sample["points"][i]) * float(sample["weights"][i])
		var mesh: MeshInstance3D = sample["mesh"]
		var point := mesh.global_transform * (p / float(sample["total"]))
		if not point.is_finite():
			return Vector2(INF, INF)
		var side: int = sample["side"]
		result[side] = minf(result[side], point.y)
	return result

func lowest() -> float:
	var heights := sole_heights()
	return minf(heights.x, heights.y)

static func required_lift(lowest_y: float, floor_y: float, grounded: bool) -> float:
	if not grounded or not is_finite(lowest_y) or not is_finite(floor_y):
		return 0.0
	return clampf(floor_y + FLOOR_CLEARANCE - lowest_y, 0.0, MAX_LIFT)

func apply(visual: Node3D, base_y: float, floor_y: float, grounded: bool, delta: float) -> Dictionary:
	visual.position.y = base_y
	var raw := lowest()
	var target := required_lift(raw, floor_y, grounded)
	# Retract penetration immediately, release gently. Airborne clips retain
	# their authored flight rather than being pulled onto the ground.
	lift = 0.0 if not grounded else maxf(target, lerpf(lift, target, 1.0 - exp(-RELEASE_RATE * delta)))
	visual.position.y = base_y + lift
	var corrected_sides := sole_heights()
	var corrected := minf(corrected_sides.x, corrected_sides.y)
	return {"raw": raw, "corrected": corrected, "lift": lift, "sole_heights":corrected_sides}

## Independent world-space weighted skin samples for the terrain candidate.
## Keep the existing scalar flat-ground evaluation unchanged.
func sole_world_points() -> Array[PackedVector3Array]:
	var result: Array[PackedVector3Array] = [PackedVector3Array(),PackedVector3Array()]
	if not is_instance_valid(skeleton):
		result.clear()
		return result
	var poses: Array[Transform3D] = []
	for i in range(skeleton.get_bone_count()):
		poses.append(skeleton.get_bone_global_pose(i))
	for sample in samples:
		var p := Vector3.ZERO
		for i in range(sample["joints"].size()):
			p += (poses[sample["joints"][i]] * sample["points"][i]) * float(sample["weights"][i])
		var mesh: MeshInstance3D = sample["mesh"]
		var point := mesh.global_transform * (p / float(sample["total"]))
		if not point.is_finite():
			result.clear()
			return result
		var side: int = sample["side"]
		var points := result[side]
		points.append(point)
		result[side]=points
	return result
