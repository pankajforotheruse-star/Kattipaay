class_name ChalkSpatialIndex3D
extends RefCounted
## Broad phase only. Static marks are indexed by their conservative world-space
## bounding sphere, and moving marks are always checked at their current location.
## Never uses hidden chalk to choose navigation goals.
const CELL_SIZE := 4.0
var cells: Dictionary = {}
var moving: Array[ChalkStroke3D] = []
var indexed_count := -1
var last_id := -1

func nearby(lines: Array[ChalkStroke3D], eye: Vector3, reach: float) -> Array[ChalkStroke3D]:
	var newest := -1
	if not lines.is_empty() and is_instance_valid(lines.back()):
		newest = lines.back().get_instance_id()
	if indexed_count != lines.size() or newest != last_id:
		_rebuild(lines)
	var result: Array[ChalkStroke3D] = []
	var seen: Dictionary = {}
	var low := _cell(eye - Vector3(reach, 0, reach))
	var high := _cell(eye + Vector3(reach, 0, reach))
	for x in range(low.x, high.x + 1):
		for z in range(low.y, high.y + 1):
			for candidate in cells.get(Vector2i(x, z), []):
				_add_candidate(candidate, seen, result)
	for candidate in moving:
		_add_candidate(candidate, seen, result)
	return result

func _cell(at: Vector3) -> Vector2i:
	return Vector2i(floori(at.x / CELL_SIZE), floori(at.z / CELL_SIZE))

func _rebuild(lines: Array[ChalkStroke3D]) -> void:
	cells.clear()
	moving.clear()
	indexed_count = lines.size()
	last_id = lines.back().get_instance_id() if not lines.is_empty() and is_instance_valid(lines.back()) else -1
	for stroke in lines:
		if not is_instance_valid(stroke) or stroke.local_points.is_empty():
			continue
		if not stroke.get_parent() is StaticBody3D:
			moving.append(stroke)
			continue
		var scale := stroke.global_transform.basis.get_scale()
		var radius := stroke.local_radius * maxf(scale.x, maxf(scale.y, scale.z))
		var center := stroke.to_global(stroke.local_center)
		var low := _cell(center - Vector3(radius, 0, radius))
		var high := _cell(center + Vector3(radius, 0, radius))
		for x in range(low.x, high.x + 1):
			for z in range(low.y, high.y + 1):
				var key := Vector2i(x, z)
				if not cells.has(key):
					cells[key] = []
				cells[key].append(stroke)

func _add_candidate(stroke: ChalkStroke3D, seen: Dictionary, result: Array[ChalkStroke3D]) -> void:
	if not is_instance_valid(stroke) or stroke.struck or seen.has(stroke.get_instance_id()):
		return
	seen[stroke.get_instance_id()] = true
	result.append(stroke)
