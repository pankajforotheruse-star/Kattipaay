class_name GroundNavigation3D
extends RefCounted
## Obstacle-aware *ground-only* path graph. Roof, ladder and jump links require
## separate action transitions; never pretend this graph can reach elevated surfaces.
const CELL_SIZE := 1.25
var graph := AStarGrid2D.new()
var built := false

func build(physics: PhysicsDirectSpaceState3D, zone: int, ignored_bodies: Array[RID] = []) -> void:
	graph.region = Rect2i(-43, -19, 86, 38)
	graph.cell_size = Vector2.ONE * CELL_SIZE
	graph.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	graph.update()
	var capsule := CapsuleShape3D.new()
	capsule.height = 1.7
	capsule.radius = 0.4
	for x in range(graph.region.position.x, graph.region.end.x):
		for z in range(graph.region.position.y, graph.region.end.y):
			var cell := Vector2i(x, z)
			var world_point := cell_to_world(cell)
			if Territory3D.zone_of(world_point) != zone:
				graph.set_point_solid(cell, true)
				continue
			var query := PhysicsShapeQueryParameters3D.new()
			query.shape = capsule
			query.exclude = ignored_bodies
			query.transform = Transform3D(Basis.IDENTITY, world_point + Vector3(0, 0.85, 0))
			if not physics.intersect_shape(query, 1).is_empty():
				graph.set_point_solid(cell, true)
	built = true

func cell_to_world(cell: Vector2i) -> Vector3:
	return Vector3((float(cell.x) + 0.5) * CELL_SIZE, 0.0, (float(cell.y) + 0.5) * CELL_SIZE)

func world_to_cell(pos: Vector3) -> Vector2i:
	return Vector2i(floori(pos.x / CELL_SIZE), floori(pos.z / CELL_SIZE))

func find_path(start: Vector3, destination: Vector3) -> PackedVector3Array:
	var result := PackedVector3Array()
	if not built:
		return result
	var start_cell := world_to_cell(start)
	var end_cell := world_to_cell(destination)
	if not graph.is_in_boundsv(start_cell) or not graph.is_in_boundsv(end_cell):
		return result
	if graph.is_point_solid(start_cell) or graph.is_point_solid(end_cell):
		return result
	for point in graph.get_id_path(start_cell, end_cell):
		result.append(cell_to_world(point))
	return result

## Use the nearest collision-free grid cell when a requested marker lies just
## inside a ramp lip or a moving cover. No teleportation: only path endpoints
## are snapped to publicly traversable ground.
func find_path_near(start: Vector3, destination: Vector3, radius_cells: int = 3) -> PackedVector3Array:
	var result := PackedVector3Array()
	if not built:
		return result
	var from_cell := _nearest_open_cell(world_to_cell(start), radius_cells)
	var to_cell := _nearest_open_cell(world_to_cell(destination), radius_cells)
	if not graph.is_in_boundsv(from_cell) or not graph.is_in_boundsv(to_cell):
		return result
	for point in graph.get_id_path(from_cell, to_cell):
		result.append(cell_to_world(point))
	return result

func _nearest_open_cell(cell: Vector2i, radius_cells: int) -> Vector2i:
	if graph.is_in_boundsv(cell) and not graph.is_point_solid(cell):
		return cell
	var best := Vector2i(-9999, -9999)
	var distance := 999999
	for radius in range(1, maxi(1, radius_cells) + 1):
		for x in range(-radius, radius + 1):
			for y in range(-radius, radius + 1):
				var candidate := cell + Vector2i(x, y)
				if not graph.is_in_boundsv(candidate) or graph.is_point_solid(candidate):
					continue
				var d := x * x + y * y
				if d < distance:
					best = candidate
					distance = d
		if distance < 999999:
			break
	return best


## Local, read-only capsule connector validation for ground route recovery.
## The static grid deliberately ignores moving actors. Validate an actual
## body-sized path around a live obstruction without editing the graph,
## disabling collision or moving the actor during planning.
static func _ground_connector(actor: CharacterBody3D, from: Transform3D, target: Vector3, allowed: Callable) -> Dictionary:
	var planar := Vector3(target.x-from.origin.x,0,target.z-from.origin.z)
	if planar.length()<.10 or planar.length()>4.5:
		return {}
	var samples := ceili(planar.length()/.25)
	var pose := from
	var increment := planar/float(samples)
	for i in range(samples):
		# A small lifted probe avoids false floor collisions on a slope.
		# This is only a query; the live motor still traverses every tick.
		var lift := Vector3.UP*.12
		if actor.test_move(pose,lift):
			return {}
		var raised := pose.translated(lift)
		if actor.test_move(raised,increment):
			return {}
		var advanced := raised.translated(increment)
		var landing := KinematicCollision3D.new()
		if not actor.test_move(advanced,Vector3.DOWN*.28,landing,actor.safe_margin,false,4):
			return {}
		var supported := false
		for c in range(landing.get_collision_count()):
			if landing.get_collider(c) is StaticBody3D and landing.get_normal(c).y>=cos(actor.floor_max_angle):
				supported=true
				break
		if not supported:
			return {}
		var descent := landing.get_travel()
		if not descent.is_finite() or Vector2(descent.x,descent.z).length()>.003:
			return {}
		pose=advanced.translated(descent)
		if pose.origin.y>2.1 or not bool(allowed.call(pose.origin)):
			return {}
	return {"pose":pose}

## Try bounded alternatives around a blocked route connector; rejoin an
## existing ground itinerary beyond the obstruction, not the same nearest
## cell. No hidden target information or actor position access is needed.
func find_local_bypass(actor: CharacterBody3D, route: PackedVector3Array, index: int, allowed: Callable) -> Dictionary:
	if not built or not is_instance_valid(actor) or not actor.is_inside_tree() or not allowed.is_valid() or index<0 or index>=route.size() or actor.global_position.y>2.1:
		return {}
	var origin := actor.global_transform
	var goal := route[index]
	var heading := Vector3(goal.x-origin.origin.x,0,goal.z-origin.origin.z).normalized()
	if heading.length_squared()<.5:
		return {}
	var best: Dictionary = {}
	var best_cost := INF
	# Try both sides, including a retreat angle when the actor is
	# already touching a blocker. Deterministic bounded search.
	for angle in [90.0,-90.0,135.0,-135.0,60.0,-60.0,180.0]:
		var side: Vector3 = heading.rotated(Vector3.UP,deg_to_rad(float(angle)))
		for distance in [1.25,1.85,2.5]:
			var waypoint: Vector3 = origin.origin+side*float(distance)
			if not bool(allowed.call(waypoint)):
				continue
			var first := _ground_connector(actor,origin,waypoint,allowed)
			if first.is_empty():
				continue
			var first_pose: Transform3D=first["pose"]
			for rejoin in range(index+1,mini(route.size(),index+7)):
				var target := route[rejoin]
				if target.y>1.8 or not bool(allowed.call(target)):
					continue
				var second := _ground_connector(actor,first_pose,target,allowed)
				if second.is_empty():
					continue
				var cost := origin.origin.distance_to(first_pose.origin)+first_pose.origin.distance_to(target)
				if cost>=best_cost:
					continue
				var next := PackedVector3Array([first_pose.origin])
				next.append_array(route.slice(rejoin))
				best={"path":next,"rejoin_index":rejoin,"waypoint":first_pose.origin}
				best_cost=cost
	return best
