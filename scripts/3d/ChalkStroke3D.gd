class_name ChalkStroke3D
extends Node3D
## Versioned 3D chalk stroke attached to a physical drawing surface.
## This model deliberately does not modify the original 2D ChalkLine resource.
signal created(stroke: ChalkStroke3D)

var owner_id: int = -1
var stroke_id: int = -1
var surface_id: String = ""
var local_points: PackedVector3Array = PackedVector3Array()
var local_normals: PackedVector3Array = PackedVector3Array()
var width_m: float = 0.085
var discovered: bool = false
var struck: bool = false
var is_sneak: bool = false
var stroke_mesh: MeshInstance3D
var local_center := Vector3.ZERO
var local_radius := 0.0
static var chalk_material: StandardMaterial3D

func _ready() -> void:
	stroke_mesh = MeshInstance3D.new()
	stroke_mesh.name = "ChalkGeometry"
	add_child(stroke_mesh)
	rebuild_mesh()

func add_surface_point(world_position: Vector3, world_normal: Vector3, update_mesh: bool = true) -> void:
	var p := to_local(world_position)
	var n := (global_transform.basis.inverse() * world_normal).normalized()
	if not local_points.is_empty() and local_points[local_points.size() - 1].distance_to(p) < 0.015:
		return
	if local_points.is_empty():
		local_center = p
		local_radius = 0.0
	else:
		# Conservative, incremental bounding sphere. No mark is discarded.
		var delta := p.distance_to(local_center)
		if delta > local_radius:
			var enlarged := (local_radius + delta) * 0.5
			local_center += (p - local_center).normalized() * (enlarged - local_radius)
			local_radius = enlarged
	local_points.append(p)
	local_normals.append(n)
	if update_mesh:
		rebuild_mesh()

func rebuild_mesh() -> void:
	if stroke_mesh == null or local_points.size() < 2:
		return
	var output := ImmediateMesh.new()
	output.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	# Shared vertex pairs make adjacent segments meet at the same joint.
	var left := PackedVector3Array()
	var right := PackedVector3Array()
	for i in range(local_points.size()):
		var p := local_points[i]
		var n := local_normals[i].normalized()
		var tangent := (local_points[mini(i + 1, local_points.size() - 1)] - local_points[maxi(i - 1, 0)]).normalized()
		var lateral := tangent.cross(n).normalized()
		if lateral.length_squared() < 0.01:
			lateral = (local_points[mini(i + 1, local_points.size() - 1)] - p).cross(n).normalized()
		if lateral.length_squared() < 0.01 and i > 0:
			lateral = (right[i - 1] - left[i - 1]).normalized()
		var center := p + n * 0.012
		left.append(center - lateral * width_m * 0.5)
		right.append(center + lateral * width_m * 0.5)
	for i in range(1, local_points.size()):
		var n := local_normals[i].normalized()
		for point in [left[i - 1], right[i - 1], left[i], left[i], right[i - 1], right[i]]:
			output.surface_set_normal(n)
			output.surface_add_vertex(point)
	output.surface_end()
	stroke_mesh.mesh = output
	if chalk_material == null:
		chalk_material = StandardMaterial3D.new()
		chalk_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		chalk_material.albedo_color = Color(1.0, 0.98, 0.90, 1.0)
		chalk_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		chalk_material.no_depth_test = false
	stroke_mesh.material_override = chalk_material

func visible_to_eye(eye_position: Vector3, physics: PhysicsDirectSpaceState3D, max_distance: float = 12.0, viewer_rid: RID = RID(), view_direction: Vector3 = Vector3.ZERO, min_dot: float = ChalkMatchRules.VIEW_MIN_DOT) -> bool:
	if local_points.is_empty() or struck:
		return false
	# Broad-phase before any physics raycast. Parent may be a moving cover,
	# so evaluate the cached sphere in world space each time.
	var scale := global_transform.basis.get_scale()
	var world_radius := local_radius * maxf(scale.x, maxf(scale.y, scale.z))
	if eye_position.distance_to(to_global(local_center)) > max_distance + world_radius:
		return false
	# Visibility is evaluated per visible stroke segment, not per entire mark
	# and not merely by one stored endpoint. Long strokes can be partly hidden.
	for i in range(local_points.size()):
		if _sample_point_visible(local_points[i], eye_position, physics, max_distance, viewer_rid, view_direction, min_dot):
			return true
		if i == 0:
			continue
		var a := local_points[i - 1]
		var b := local_points[i]
		var subdivisions := mini(64, maxi(1, ceili(a.distance_to(b) / 0.2)))
		for j in range(1, subdivisions):
			var p := a.lerp(b, float(j) / float(subdivisions))
			if _sample_point_visible(p, eye_position, physics, max_distance, viewer_rid, view_direction, min_dot):
				return true
	return false

func _sample_point_visible(p: Vector3, eye: Vector3, physics: PhysicsDirectSpaceState3D, max_distance: float, viewer_rid: RID, view_direction: Vector3 = Vector3.ZERO, min_dot: float = ChalkMatchRules.VIEW_MIN_DOT) -> bool:
	var target := to_global(p)
	var dist := eye.distance_to(target)
	if dist > max_distance or dist < 0.02:
		return false
	var direction := (eye - target) / dist
	if view_direction.length_squared() > 0.001 and (-direction).dot(view_direction.normalized()) < min_dot:
		return false
	var query := PhysicsRayQueryParameters3D.create(eye, target + direction * 0.025)
	if viewer_rid.is_valid():
		query.exclude = [viewer_rid]
	var hit := physics.intersect_ray(query)
	if hit.is_empty():
		return true
	# A hit against the same surface only counts when it is at the actual chalk
	# sample, not when the wall itself hides a stroke on the far face.
	if get_parent() is CollisionObject3D and hit.get("collider") == get_parent():
		return (hit["position"] as Vector3).distance_to(target) < 0.12
	# Adjacent static surfaces can share a gesture without claiming visibility
	# through intervening cover. Only the actual sample location may qualify.
	if get_parent() is StaticBody3D and hit.get("collider") is StaticBody3D:
		return (hit["position"] as Vector3).distance_to(target) < 0.035
	return false

func to_save_dict() -> Dictionary:
	var packed_points: Array[Array] = []
	var packed_normals: Array[Array] = []
	for p in local_points:
		packed_points.append([p.x, p.y, p.z])
	for n in local_normals:
		packed_normals.append([n.x, n.y, n.z])
	return {"version": 1, "owner": owner_id, "id": stroke_id, "surface": surface_id,
		"points": packed_points, "normals": packed_normals, "width": width_m,
		"discovered": discovered, "struck": struck, "sneak": is_sneak}

func from_save_dict(data: Dictionary) -> bool:
	if int(data.get("version", 0)) != 1:
		return false
	owner_id = int(data.get("owner", -1))
	stroke_id = int(data.get("id", -1))
	surface_id = str(data.get("surface", ""))
	width_m = clampf(float(data.get("width", 0.06)), 0.01, 0.25)
	discovered = bool(data.get("discovered", false))
	struck = bool(data.get("struck", false))
	is_sneak = bool(data.get("sneak", false))
	local_points.clear()
	local_normals.clear()
	local_center = Vector3.ZERO
	local_radius = 0.0
	var raw_points: Array = data.get("points", [])
	var raw_normals: Array = data.get("normals", [])
	if raw_points.size() != raw_normals.size() or raw_points.size() > 10000:
		return false
	for i in range(raw_points.size()):
		var p: Array = raw_points[i]
		var n: Array = raw_normals[i]
		if p.size() != 3 or n.size() != 3:
			return false
		var point := Vector3(float(p[0]), float(p[1]), float(p[2]))
		var normal := Vector3(float(n[0]), float(n[1]), float(n[2])).normalized()
		add_surface_point(to_global(point), (global_transform.basis * normal).normalized(), false)
	rebuild_mesh()
	return true

## Select an actual visible sample, not the first registry entry or a hidden center.
func best_visible_sample(eye: Vector3, physics: PhysicsDirectSpaceState3D, view_direction: Vector3, viewer_rid: RID, max_distance: float = ChalkMatchRules.DISCOVERY_DISTANCE_METRES, min_dot: float = ChalkMatchRules.AIM_MIN_DOT, aim_camera: Camera3D = null) -> Dictionary:
	if struck or local_points.is_empty() or view_direction.length_squared() < 0.001:
		return {}
	var scale := global_transform.basis.get_scale()
	var radius := local_radius * maxf(scale.x, maxf(scale.y, scale.z))
	if eye.distance_to(to_global(local_center)) > max_distance + radius:
		return {}
	var best: Dictionary = {}
	var best_score := -INF
	var forward := view_direction.normalized()
	for i in range(local_points.size()):
		var samples := PackedVector3Array([local_points[i]])
		if i > 0:
			var a := local_points[i - 1]
			var b := local_points[i]
			var count := mini(64, maxi(1, ceili(a.distance_to(b) / 0.15)))
			for j in range(1, count):
				samples.append(a.lerp(b, float(j) / float(count)))
		for sample in samples:
			var point := to_global(sample)
			var offset := point - eye
			var distance := offset.length()
			if distance < 0.02 or distance > max_distance:
				continue
			var dot := offset.normalized().dot(forward)
			var score := dot - distance * 0.005
			if aim_camera != null:
				if aim_camera.is_position_behind(point):
					continue
				var viewport_size := aim_camera.get_viewport().get_visible_rect().size
				var screen_error := aim_camera.unproject_position(point).distance_to(viewport_size * 0.5)
				if screen_error > minf(viewport_size.x, viewport_size.y) * 0.075:
					continue
				# Rank the mark actually under the reticle, not the actor-eye cone alone.
				score = -screen_error - distance * 0.005
				if not _sample_point_visible(sample, aim_camera.global_position, physics, 50.0, viewer_rid):
					continue
			if dot >= min_dot and score > best_score and _sample_point_visible(sample, eye, physics, max_distance, viewer_rid, forward, min_dot):
				best_score = score
				best = {"point": point, "score": score}
	return best

## Shared physical targeting. Camera projection is a human input adapter,
## not a second range or line-of-sight rule. AI ranks only visible samples.
static func select_visible_target(lines: Array[ChalkStroke3D], viewer: int, phase: String, eye: Vector3, physics: PhysicsDirectSpaceState3D, forward: Vector3, viewer_rid: RID, distance: float = ChalkMatchRules.DISCOVERY_DISTANCE_METRES, aim_camera: Camera3D = null) -> Dictionary:
	var best: Dictionary = {}
	var best_score := -INF
	for stroke in lines:
		if not is_instance_valid(stroke) or not ChalkMatchRules.can_strike(stroke.owner_id, viewer, phase, stroke.struck):
			continue
		var sample := stroke.best_visible_sample(eye, physics, forward, viewer_rid, distance, ChalkMatchRules.VIEW_MIN_DOT, aim_camera)
		if not sample.is_empty() and float(sample["score"]) > best_score:
			best_score = float(sample["score"])
			best = sample
			best["stroke"] = stroke
	return best
