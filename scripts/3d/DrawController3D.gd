class_name DrawController3D
extends Node3D
## Camera-targeted world-space freehand drawing; no preset drawing locations.
signal stroke_finished(stroke: ChalkStroke3D)
## Emitted when a press cannot start a stroke, so the HUD can name the rule that stopped it.
signal draw_rejected(reason: String)
## Player-facing wording for the three independent ways a trace can fail.
const REJECT_OFF_SURFACE := "You can't draw on that"
const REJECT_WRONG_SIDE := "That's the CPU's side"
const REJECT_TOO_FAR := "Too far — walk closer"
@export var draw_range := ChalkMatchRules.DRAW_REACH_METRES
@export var point_spacing := 0.065
@export var max_connected_gap := 2.0
@export var camera_ray_length := 50.0
var camera: Camera3D
var player: CharacterBody3D
var strokes: Array[ChalkStroke3D] = []
var owner_id := 1
var enabled := true
var current: ChalkStroke3D
var next_stroke_id := 1
var active_touch_id := -1
var last_reject_reason := ""
var mouse_drawing := false
var last_screen_point := Vector2.ZERO
var mesh_dirty := false
var previous_rejection := ""
var actor_rig: CharacterRig3D

func configure(view: Camera3D, actor: CharacterBody3D) -> void:
	camera = view
	player = actor
	actor_rig = actor.get_node_or_null("HumanAvatar") as CharacterRig3D

func reset_input() -> void:
	_end_stroke()
	active_touch_id = -1
	mouse_drawing = false
	previous_rejection = ""
	if is_instance_valid(actor_rig):
		actor_rig.end_chalk_contact()

func _unhandled_input(event: InputEvent) -> void:
	if not enabled or camera == null or player == null:
		if current != null or active_touch_id >= 0 or mouse_drawing:
			reset_input()
		return
	# Mouse-to-touch and touch-to-mouse emulation must not submit a gesture twice.
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventScreenTouch:
		if event.pressed and active_touch_id == -1 and not mouse_drawing:
			active_touch_id = event.index
			last_screen_point = event.position
			_begin_stroke(event.position)
		elif not event.pressed and event.index == active_touch_id:
			# Android may cancel a finger at an arbitrary screen position.
			# Finalize already accepted samples, never invent a last segment.
			if not event.canceled:
				_append_stroke(event.position)
			reset_input()
	elif event is InputEventScreenDrag and event.index == active_touch_id:
		_append_stroke(event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and active_touch_id < 0:
		if event.pressed and not mouse_drawing:
			mouse_drawing = true
			last_screen_point = event.position
			_begin_stroke(event.position)
		elif not event.pressed and mouse_drawing:
			_append_stroke(event.position)
			reset_input()
	elif event is InputEventMouseMotion and mouse_drawing and active_touch_id < 0:
		_append_stroke(event.position)

func _trace(screen_point: Vector2) -> Dictionary:
	if not is_instance_valid(camera) or not is_instance_valid(player) or not screen_point.is_finite():
		last_reject_reason=REJECT_OFF_SURFACE
		return {}
	var origin := camera.project_ray_origin(screen_point)
	var end := origin + camera.project_ray_normal(screen_point) * camera_ray_length
	var query := PhysicsRayQueryParameters3D.create(origin, end)
	query.exclude = [player.get_rid()]
	var physics := get_world_3d().direct_space_state
	var hit := physics.intersect_ray(query)
	last_reject_reason = chalk_contact_reject_reason(hit, owner_id, player, draw_range, physics)
	return hit if last_reject_reason.is_empty() else {}

func _begin_stroke(screen_point: Vector2) -> void:
	if current != null:
		return
	last_screen_point = screen_point
	var hit := _trace(screen_point)
	if hit.is_empty():
		_report_rejection(last_reject_reason)
		return
	_begin_surface_segment(hit)

func _append_stroke(screen_point: Vector2) -> void:
	# Project intermediate screen positions, rather than joining world-space
	# chords that can run through corners, air or the opponent's territory.
	var distance_px := last_screen_point.distance_to(screen_point)
	if distance_px < 0.01:
		return
	var steps := clampi(ceili(distance_px / 4.0), 1, 128)
	var end_hit := _trace(screen_point)
	if current != null and not end_hit.is_empty():
		var last := current.to_global(current.local_points[current.local_points.size() - 1])
		steps = maxi(steps, clampi(ceili(last.distance_to(end_hit["position"]) / point_spacing), 1, 128))
	var origin := last_screen_point
	for i in range(1, steps + 1):
		var screen := origin.lerp(screen_point, float(i) / float(steps))
		var hit := _trace(screen)
		if hit.is_empty():
			_report_rejection(last_reject_reason)
			_end_stroke()
			continue
		previous_rejection = ""
		if current == null:
			_begin_surface_segment(hit)
			continue
		var point: Vector3 = hit["position"]
		var last := current.to_global(current.local_points[current.local_points.size() - 1])
		var distance := last.distance_to(point)
		var parent_surface := current.get_parent() as CollisionObject3D
		var next_surface := hit["collider"] as CollisionObject3D
		var same_anchor := next_surface == parent_surface or (parent_surface is StaticBody3D and next_surface is StaticBody3D)
		# Static neighbours can share one physical anchor. Independently movable
		# covers cannot: their chalk must follow their own transform.
		if not same_anchor or distance > minf(max_connected_gap, 0.4):
			_end_stroke()
			_begin_surface_segment(hit)
			continue
		if distance >= point_spacing:
			current.add_surface_point(point, hit["normal"], false)
			mesh_dirty = true
			if is_instance_valid(actor_rig):
				actor_rig.set_chalk_contact(point, hit["normal"])
	last_screen_point = screen_point

func _end_stroke() -> void:
	if is_instance_valid(actor_rig):
		actor_rig.end_chalk_contact()
	if current == null:
		return
	var completed := current
	current = null
	if mesh_dirty:
		completed.rebuild_mesh()
	mesh_dirty = false
	if completed.local_points.size() < 2:
		completed.queue_free()
	else:
		strokes.append(completed)
		stroke_finished.emit(completed)

func find_visible_strokes(eye_position: Vector3, max_distance: float = 8.0) -> Array[ChalkStroke3D]:
	var visible_strokes: Array[ChalkStroke3D] = []
	for stroke in strokes:
		if is_instance_valid(stroke) and stroke.visible_to_eye(eye_position, get_world_3d().direct_space_state, max_distance):
			visible_strokes.append(stroke)
	return visible_strokes

func save_strokes() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for stroke in strokes:
		if is_instance_valid(stroke):
			result.append(stroke.to_save_dict())
	return result

## Resolve stable scene paths; reject unknown/unavailable surfaces, never spawn strokes in midair.
func load_strokes(records: Array[Dictionary], world_root: Node) -> int:
	var restored := 0
	for data in records:
		if int(data.get("version", 0)) != 1:
			continue
		var path := NodePath(str(data.get("surface", "")))
		var surface := world_root.get_node_or_null(path) as CollisionObject3D
		if surface == null or not surface.is_in_group("graybox_surfaces"):
			continue
		var stroke := ChalkStroke3D.new()
		stroke.name = "LoadedStroke_%d" % restored
		surface.add_child(stroke)
		if not stroke.from_save_dict(data):
			stroke.queue_free()
			continue
		strokes.append(stroke)
		restored += 1
	return restored

static func physical_reject_reason(hit: Dictionary, drawing_owner: int, actor: CharacterBody3D, reach: float, physics: PhysicsDirectSpaceState3D) -> String:
	var eye := actor.global_position + Vector3.UP * ChalkMatchRules.EYE_OFFSET_METRES
	var reason := reject_reason(hit, drawing_owner, eye, reach)
	if not reason.is_empty():
		return reason
	var point: Vector3 = hit["position"]
	var direction := (point - eye).normalized()
	var query := PhysicsRayQueryParameters3D.create(eye, point + direction * 0.07)
	query.exclude = [actor.get_rid()]
	var physical := physics.intersect_ray(query)
	if physical.is_empty() or physical.get("collider") != hit.get("collider") or (physical["position"] as Vector3).distance_to(point) > 0.10:
		return REJECT_OFF_SURFACE
	return ""

func _begin_surface_segment(hit: Dictionary) -> void:
	var surface := hit["collider"] as CollisionObject3D
	var stroke := ChalkStroke3D.new()
	stroke.name = "Stroke_%d" % next_stroke_id
	stroke.stroke_id = next_stroke_id
	stroke.owner_id = owner_id
	stroke.surface_id = str(surface.get_path())
	surface.add_child(stroke)
	current = stroke
	next_stroke_id += 1
	stroke.add_surface_point(hit["position"], hit["normal"], false)
	mesh_dirty = true
	if is_instance_valid(actor_rig):
		actor_rig.set_chalk_contact(hit["position"], hit["normal"])

func _report_rejection(reason: String) -> void:
	if not reason.is_empty() and reason != previous_rejection:
		previous_rejection = reason
		draw_rejected.emit(reason)

func _process(_delta: float) -> void:
	var gesture_active := current != null or active_touch_id >= 0 or mouse_drawing
	if gesture_active and (CharacterRig3D.actor_is_moving(player) or not actor_has_writing_support(player)):
		reset_input()
		if is_instance_valid(actor_rig):
			actor_rig.cancel_writing()
		return
	if not enabled and (current != null or active_touch_id >= 0 or mouse_drawing):
		reset_input()
	elif mesh_dirty and is_instance_valid(current):
		# At most one preview rebuild per rendered frame, not per input sample.
		current.rebuild_mesh()
		mesh_dirty = false

## Empty string means the proposed point meets the geometric drawing rules.
static func reject_reason(hit: Dictionary, drawing_owner: int, eye: Vector3, reach: float) -> String:
	if hit.is_empty():
		return REJECT_OFF_SURFACE
	var surface: Object = hit.get("collider")
	if not (surface is CollisionObject3D) or not surface.is_in_group("graybox_surfaces"):
		return REJECT_OFF_SURFACE
	var point: Vector3 = hit.get("position", Vector3.ZERO)
	if not Territory3D.can_draw(drawing_owner, point):
		return REJECT_WRONG_SIDE
	if eye.distance_to(point) > reach:
		return REJECT_TOO_FAR
	return ""

## A jump apex can have near-zero vertical velocity without any support.
## Prefer the actual committed motor packet, otherwise witness the capsule
## directly (native floor flags can be stale after a manual reposition).
static func actor_has_writing_support(actor: CharacterBody3D) -> bool:
	if not is_instance_valid(actor) or not actor.is_inside_tree():
		return false
	for avatar_name in ["HumanAvatar","CpuAvatar"]:
		var rig := actor.get_node_or_null(avatar_name) as CharacterRig3D
		if is_instance_valid(rig) and rig.terrain_visual_enabled and rig.terrain_motion_valid:
			return rig.terrain_physical_supported
	return CharacterStep3D.has_immediate_support(actor,Vector3.FORWARD)

## Both participants must stop and be able to bring a physical chalk tip to
## the sample. This is deliberately separate from the broader eye ray limit.
static func chalk_contact_reject_reason(hit: Dictionary, drawing_owner: int, actor: CharacterBody3D, reach: float, physics: PhysicsDirectSpaceState3D) -> String:
	var reason := physical_reject_reason(hit, drawing_owner, actor, reach, physics)
	if not reason.is_empty():
		return reason
	if CharacterRig3D.actor_is_moving(actor):
		return "Stop walking before drawing"
	if not actor_has_writing_support(actor):
		return "Land before drawing"
	if not CharacterRig3D.can_reach_contact(actor.global_position, hit["position"]):
		return "Walk closer — chalk must touch the surface"
	return ""
