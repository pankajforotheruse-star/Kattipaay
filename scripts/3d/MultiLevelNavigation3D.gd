class_name MultiLevelNavigation3D
extends RefCounted
## Hybrid multilevel route graph for the physical village. Ground obstacles
## remain in GroundNavigation3D; each roof has its own NavigationRegion3D.
## Only validated, walkable ramp transitions join the levels. No teleporting,
## wall climbing or fabricated ladder/ledge traversal.
const AGENT_HEIGHT := 1.7
const MIN_WALKABLE_NORMAL_Y := 0.68
var root: Node3D
var zone: int
var ground: GroundNavigation3D
var transitions: Array[Dictionary] = []
var rejected_transitions: Array[String] = []
var ignored_rids: Array[RID] = []

func build(world_root: Node3D, physics: PhysicsDirectSpaceState3D, target_zone: int, ground_graph: GroundNavigation3D, ignored: Array[RID] = []) -> void:
	root = world_root
	zone = target_zone
	ground = ground_graph
	ignored_rids = ignored.duplicate()
	transitions.clear()
	rejected_transitions.clear()
	for node in root.get_children():
		if not (node is Marker3D) or not node.name.begins_with("RoofAnchor_"):
			continue
		var anchor := node as Marker3D
		if Territory3D.zone_of(anchor.global_position) != zone:
			continue
		var suffix := anchor.name.trim_prefix("RoofAnchor_")
		var base := root.get_node_or_null("RampBase_" + suffix) as Marker3D
		var top := root.get_node_or_null("RampTop_" + suffix) as Marker3D
		var entry := root.get_node_or_null("RoofEntry_" + suffix) as Marker3D
		if base == null or top == null or entry == null:
			rejected_transitions.append(suffix + ": missing authored transition markers")
			continue
		if not _valid_transition(physics, base.global_position, top.global_position):
			rejected_transitions.append(suffix + ": ramp lacks continuous walkable physical support")
			continue
		if not _valid_transition(physics, top.global_position, entry.global_position):
			rejected_transitions.append(suffix + ": landing lacks walkable support")
			continue
		if not _valid_transition(physics, entry.global_position, anchor.global_position):
			rejected_transitions.append(suffix + ": roof lacks walkable support")
			continue
		var region := NavigationRegion3D.new()
		region.name = "RoofNavigationRegion_" + suffix
		region.navigation_layers = 1
		var mesh := NavigationMesh.new()
		# Mesh vertices are authored in the region's local space.
		var roof_width := 3.0
		mesh.set_vertices(PackedVector3Array([
			Vector3(-roof_width, 0, -roof_width), Vector3(roof_width, 0, -roof_width),
			Vector3(roof_width, 0, roof_width), Vector3(-roof_width, 0, roof_width)
		]))
		mesh.add_polygon(PackedInt32Array([0, 1, 2, 3]))
		region.navigation_mesh = mesh
		region.position = Vector3(anchor.position.x, anchor.position.y - 0.22, anchor.position.z)
		root.add_child(region)
		var link := NavigationLink3D.new()
		link.name = "PhysicalRampLink_" + suffix
		link.bidirectional = true
		link.start_position = base.position
		link.end_position = top.position
		# The live controller follows the validated ramp samples instead of
		# teleporting to the link endpoint.
		root.add_child(link)
		transitions.append({
			"id": suffix, "base": base.global_position, "top": top.global_position,
			"entry": entry.global_position, "roof": anchor.global_position,
			"region": region, "link": link
		})

func _support(physics: PhysicsDirectSpaceState3D, point: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(
		point + Vector3.UP * 2.1, point + Vector3.DOWN * 2.8)
	query.exclude = ignored_rids
	var hit := physics.intersect_ray(query)
	if hit.is_empty():
		return {}
	var surface := hit.get("collider") as CollisionObject3D
	if surface == null or not surface.is_in_group("graybox_surfaces"):
		return {}
	if (hit["normal"] as Vector3).y < MIN_WALKABLE_NORMAL_Y:
		return {}
	return hit

func _valid_transition(physics: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> bool:
	if Territory3D.zone_of(from) != zone or Territory3D.zone_of(to) != zone:
		return false
	var length := from.distance_to(to)
	if length < 0.1 or length > 24.0:
		return false
	var samples := maxi(3, ceili(length / 0.55))
	var previous_y := -INF
	for i in range(samples + 1):
		var p := from.lerp(to, float(i) / float(samples))
		var hit := _support(physics, p)
		if hit.is_empty():
			return false
		var floor_y: float = (hit["position"] as Vector3).y
		# The waypoint must actually be at walking height above its support;
		# a vertical ledge must not be validated by the ground far below it.
		if absf(floor_y - (p.y - 0.85)) > 0.8:
			return false
		if i > 0 and absf(floor_y - previous_y) > 0.75:
			return false
		previous_y = floor_y
	return true

## Returns a collision-validated itinerary with ground approach and sampled
## ramp/roof legs. A missing link is *unreachable*, never a teleport fallback.
func route_to_roof(from: Vector3, prefer_nearest: bool = true) -> Dictionary:
	if ground == null or not ground.built:
		return {}
	var options := transitions.duplicate()
	if prefer_nearest:
		options.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return from.distance_squared_to(a["base"]) < from.distance_squared_to(b["base"]))
	for option in options:
		var base: Vector3 = option["base"]
		var approach := base + Vector3(0, 0, 1.3)
		var path := ground.find_path_near(from, approach)
		if path.is_empty():
			continue
		path.append(base)
		_append_leg(path, base, option["top"])
		_append_leg(path, option["top"], option["entry"])
		_append_leg(path, option["entry"], option["roof"])
		_append_leg(path, option["roof"], option["entry"])
		_append_leg(path, option["entry"], option["top"])
		_append_leg(path, option["top"], base)
		return {"path": path, "roof": option["roof"], "base": base, "id": option["id"]}
	return {}

func _append_leg(path: PackedVector3Array, from: Vector3, to: Vector3) -> void:
	var count := maxi(1, ceili(from.distance_to(to) / 0.6))
	for i in range(1, count + 1):
		path.append(from.lerp(to, float(i) / float(count)))

## Point-to-point following, including descent when the followed actor changes
## floors. Only the already validated authored ramps connect the levels.
func route_between(from: Vector3, to: Vector3) -> PackedVector3Array:
	if ground == null or not ground.built or Territory3D.zone_of(to) != zone:
		return PackedVector3Array()
	var from_link := _closest_elevated_leg(from)
	var to_link := _closest_elevated_leg(to)
	if (from.y > 2.1 and from_link.is_empty()) or (to.y > 2.1 and to_link.is_empty()):
		return PackedVector3Array()
	var path := PackedVector3Array()
	var ground_start := from
	if not from_link.is_empty():
		var from_path: PackedVector3Array = from_link["path"]
		var from_index: int = from_link["index"]
		if not to_link.is_empty() and from_link["id"] == to_link["id"]:
			var to_index: int = to_link["index"]
			var step := 1 if to_index >= from_index else -1
			for i in range(from_index, to_index + step, step):
				path.append(from_path[i])
			_append_supported_endpoint(path, to)
			return path
		for i in range(from_index, -1, -1):
			path.append(from_path[i])
		ground_start = from_path[0]
	var ground_target := to
	if not to_link.is_empty():
		var to_path: PackedVector3Array = to_link["path"]
		ground_target = to_path[0]
	var ground_route := ground.find_path_near(ground_start, ground_target)
	if ground_route.is_empty() and ground_start.distance_to(ground_target) > 1.0:
		return PackedVector3Array()
	path.append_array(ground_route)
	if not to_link.is_empty():
		var to_path: PackedVector3Array = to_link["path"]
		for i in range(int(to_link["index"]) + 1):
			path.append(to_path[i])
		_append_supported_endpoint(path, to)
	return path

func _closest_elevated_leg(point: Vector3) -> Dictionary:
	if point.y <= 1.6:
		return {}
	var best: Dictionary = {}
	var distance := 4.2
	for transition in transitions:
		var path := PackedVector3Array([transition["base"]])
		_append_leg(path, transition["base"], transition["top"])
		_append_leg(path, transition["top"], transition["entry"])
		_append_leg(path, transition["entry"], transition["roof"])
		for i in range(path.size()):
			var candidate := path[i]
			if absf(candidate.y - point.y) > 0.85:
				continue
			var d := point.distance_to(candidate)
			if d < distance:
				distance = d
				best = {"id": transition["id"], "path": path, "index": i}
	return best

func _append_supported_endpoint(path: PackedVector3Array, point: Vector3) -> void:
	if path.is_empty():
		return
	var last := path[path.size() - 1]
	if last.distance_to(point) > 0.1 and _valid_transition(root.get_world_3d().direct_space_state, last, point):
		_append_leg(path, last, point)
