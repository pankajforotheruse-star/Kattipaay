extends Node3D
## Shared village geometry, movement, camera and physical surface infrastructure.
const ZONE_HALF := 23.0
const ZONE_CENTERS := [-27.0, 27.0]
const GROUND_COLOR := Color(0.58, 0.45, 0.32)
var walker: CharacterBody3D
var camera: Camera3D
var camera_rig := VillageCamera3D.new()
# Transitional compatibility accessors; the independent controller owns state.
const CAMERA_HIDE_DISTANCE := VillageCamera3D.CAMERA_HIDE_DISTANCE
const CAMERA_SHOW_DISTANCE := VillageCamera3D.CAMERA_SHOW_DISTANCE
var camera_fallback: bool:
	get: return camera_rig.camera_fallback
	set(value): camera_rig.camera_fallback = value
var camera_follow_distance: float:
	get: return camera_rig.camera_follow_distance
	set(value): camera_rig.camera_follow_distance = value
var camera_collision_shape: SphereShape3D:
	get: return camera_rig.camera_collision_shape
	set(value): camera_rig.camera_collision_shape = value
var yaw := 0.0
var pitch := -0.14
var velocity_y := 0.0
var info: Label
var crouched := false
var draw_controller: DrawController3D
var drawing_mode := false
var mobile_move := Vector2.ZERO
var mobile_move_touch := -1
var mobile_start := Vector2.ZERO
var mobile_jump := false
var mobile_sprint_touch := -1
var material_textures: Dictionary = {}
var normal_textures: Dictionary = {}
var surface_material_cache: Dictionary = {}
var soundscape: VillageSoundscape3D
var performance_qa: AndroidPerformance3D
var locomotion := VillageLocomotion3D.new()
# Default-off until both actual controllers and full-match acceptance pass.
var contact_follow_enabled := bool(ProjectSettings.get_setting("chalk_gaon/3d_contact_follow_candidate",false))
var human_step_motor := CharacterStep3D.new()
var human_contact_result: Dictionary = {}
# Opt-in qualification timing; never drives simulation or presentation.
var contact_motion_profile_enabled := bool(ProjectSettings.get_setting("chalk_gaon/3d_contact_motion_profile",false))
var human_resolution_us := 0
var human_resolution_sequence := 0
var camera_eye_height: float:
	get: return camera_rig.camera_eye_height
	set(value): camera_rig.camera_eye_height = value
var camera_yaw: float:
	get: return camera_rig.camera_yaw
	set(value): camera_rig.camera_yaw = value
var camera_pitch: float:
	get: return camera_rig.camera_pitch
	set(value): camera_rig.camera_pitch = value
const CAMERA_FOLLOW_RATE := VillageCamera3D.CAMERA_FOLLOW_RATE

func _ready() -> void:
	_make_light()
	var earth := _add_box("Earth", Vector3(0, -0.6, 0), Vector3(108, 1, 51), GROUND_COLOR)
	var street_material := ShaderMaterial.new()
	street_material.shader = preload("res://shaders/village_ground.gdshader")
	(earth.get_child(1) as MeshInstance3D).material_override = street_material
	_add_box("North boundary", Vector3(0, 1.35, -25.0), Vector3(108, 2.7, 1.0), Color(0.42, 0.32, 0.26))
	_add_box("South boundary", Vector3(0, 1.35, 25.0), Vector3(108, 2.7, 1.0), Color(0.42, 0.32, 0.26))
	_add_box("West boundary", Vector3(-54, 1.35, 0), Vector3(1, 2.7, 51), Color(0.42, 0.32, 0.26))
	_add_box("East boundary", Vector3(54, 1.35, 0), Vector3(1, 2.7, 51), Color(0.42, 0.32, 0.26))
	# Village halves meet at a common market gate. The divider belongs to
	# the compound architecture, not an unexplained invisible boundary.
	_add_box("North divider", Vector3(0, 1.5, -15.0), Vector3(0.65, 3.0, 19.0), Color(0.8, 0.7, 0.49))
	_add_box("South divider", Vector3(0, 1.5, 15.0), Vector3(0.65, 3.0, 19.0), Color(0.8, 0.7, 0.49))
	for sign_side in [-1, 1]:
		_add_box("Market gate pier", Vector3(0, 1.8, float(sign_side) * 5.1), Vector3(1.0, 3.6, 1.0), Color(0.55, 0.39, 0.26))
	_add_box("Market gate timber", Vector3(0, 3.55, 0), Vector3(0.55, 0.38, 11.0), Color(0.28, 0.19, 0.12))
	for i in range(2):
		_build_zone(ZONE_CENTERS[i], i)
		_add_marker("PlayerSpawn3D" if i == 0 else "CpuSpawn3D", Vector3(ZONE_CENTERS[i], 0.85, 0))
	if not bool(ProjectSettings.get_setting("chalk_gaon/3d_benchmark_no_decor", false)):
		var village_art := VillageArt3D.new()
		village_art.name = "AuthoredVillageDressing"
		add_child(village_art)
	_make_walker()
	soundscape = VillageSoundscape3D.new()
	soundscape.name = "SpatialVillageSoundscape"
	add_child(soundscape)
	performance_qa = AndroidPerformance3D.new()
	performance_qa.name = "AndroidPerformanceQA"
	add_child(performance_qa)
	_make_ui()
	_make_draw_controller()
	_validate_layout()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _make_light() -> void:
	var quality := str(ProjectSettings.get_setting("chalk_gaon/3d_quality_tier", "balanced"))
	get_viewport().scaling_3d_scale = 0.75 if quality == "low" else 1.0 if quality == "high" else 0.9
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-43, -36, 0)
	sun.light_color = Color(1.0, 0.94, 0.83)
	sun.light_energy = 1.2
	sun.shadow_enabled = quality != "low"
	sun.directional_shadow_max_distance = 70.0
	sun.directional_shadow_blend_splits = true
	add_child(sun)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.28, 0.47, 0.69)
	sky_material.sky_horizon_color = Color(0.79, 0.82, 0.80)
	sky_material.ground_bottom_color = Color(0.22, 0.20, 0.16)
	sky.sky_material = sky_material
	e.sky = sky
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.fog_enabled = quality != "low"
	e.fog_density = 0.003
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.79, 0.84, 0.91)
	e.ambient_light_energy = 0.65
	env.environment = e
	add_child(env)

func _add_box(label: String, pos: Vector3, size: Vector3, color: Color, tilt: Vector3 = Vector3.ZERO) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "%s_%d" % [label.validate_node_name(), get_child_count()]
	body.add_to_group("graybox_surfaces")
	if label.begins_with("MOVABLE_CANDIDATE"):
		body.add_to_group("future_movable_props")
	body.position = pos
	body.rotation = tilt
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	var mesh := MeshInstance3D.new()
	var cube := BoxMesh.new()
	cube.size = size
	mesh.mesh = cube
	mesh.material_override = _cached_surface_material(label, color)
	body.add_child(mesh)
	add_child(body)
	return body

## Cache material instances by texture category and color to reduce render-state
## changes and Android VRAM allocations across repeated village modules.
func _cached_surface_material(label: String, color: Color) -> StandardMaterial3D:
	var category := _surface_category(label)
	var key := category + "_" + color.to_html()
	if surface_material_cache.has(key):
		return surface_material_cache[key]
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = float({"wood": 0.84, "terracotta": 0.89, "stone": 0.92, "plaster": 0.96, "soil": 0.98, "foliage": 0.96, "fabric": 0.94, "brick": 0.94}[category])
	material.albedo_texture = _surface_texture(label)
	material.uv1_triplanar = true
	material.uv1_scale = Vector3(1.2, 0.24, 1.2) if category == "wood" else Vector3.ONE * (0.85 if category == "stone" or category == "brick" else 0.58)
	if str(ProjectSettings.get_setting("chalk_gaon/3d_quality_tier", "balanced")) != "low":
		if not normal_textures.has(category):
			var normal := NoiseTexture2D.new()
			normal.width = 128
			normal.height = 128
			normal.seamless = true
			normal.as_normal_map = true
			normal.bump_strength = 1.4
			normal.noise = (material.albedo_texture as NoiseTexture2D).noise
			normal_textures[category] = normal
		material.normal_enabled = true
		material.normal_texture = normal_textures[category]
		material.normal_scale = 0.28 if category == "plaster" or category == "fabric" else 0.45
	surface_material_cache[key] = material
	return material

## Classify by construction material, not by whether it is part of a house.
static func _surface_category(label: String) -> String:
	var lower := label.to_lower()
	if "brick" in lower:
		return "brick"
	if "tree crown" in lower or "leaf" in lower:
		return "foliage"
	if "woven" in lower or "hay" in lower:
		return "fabric"
	if "timber" in lower or "wood" in lower or "crate" in lower or "cart" in lower or "log" in lower or "trunk" in lower or "shelf" in lower or "lintel" in lower or "window" in lower:
		return "wood"
	if "ramp" in lower or "stone" in lower or "step" in lower or "masonry" in lower or "threshold" in lower:
		return "stone"
	if "pitched roof" in lower or "flat roof" in lower:
		return "terracotta"
	if "roof" in lower or "wall" in lower or "house" in lower or "shed" in lower or "front" in lower or "boundary" in lower or "divider" in lower or "pier" in lower:
		return "plaster"
	return "soil"

func _surface_texture(label: String) -> Texture2D:
	var key := _surface_category(label)
	if material_textures.has(key):
		return material_textures[key]
	var noise := FastNoiseLite.new()
	noise.seed = int({"soil": 125, "plaster": 84, "wood": 27, "stone": 39, "brick": 57, "terracotta": 71, "foliage": 92, "fabric": 103}[key])
	noise.frequency = 0.075 if key == "wood" or key == "fabric" else 0.042
	noise.fractal_octaves = 4
	noise.fractal_gain = 0.52
	var texture := NoiseTexture2D.new()
	texture.width = 128
	texture.height = 128
	texture.noise = noise
	texture.seamless = true
	var gradient := Gradient.new()
	var dark := 0.63 if key == "wood" or key == "stone" or key == "brick" else 0.78
	gradient.set_color(0, Color(dark, dark * 0.98, dark * 0.95))
	gradient.set_color(1, Color(1.0, 0.99, 0.97))
	gradient.add_point(0.5, Color(0.91, 0.90, 0.88))
	texture.color_ramp = gradient
	material_textures[key] = texture
	return texture

## Decorative trim does not affect collisions or CPU navigation.
func _visual_trim(label: String, at: Vector3, dimensions: Vector3, paint: Color) -> void:
	var mesh := MeshInstance3D.new()
	mesh.name = label.validate_node_name()
	mesh.position = at
	var shape := BoxMesh.new()
	shape.size = dimensions
	mesh.mesh = shape
	mesh.material_override = _cached_surface_material(label, paint)
	add_child(mesh)

func _build_zone(cx: float, index: int) -> void:
	var wall := Color(0.72, 0.63, 0.48) if index == 0 else Color(0.67, 0.49, 0.36)
	var stone := Color(0.46, 0.42, 0.35)
	var wood := Color(0.38, 0.26, 0.15)
	# Two main homes and two service homes sit in coherent compounds,
	# connected by a wide through-street and a north/south cross-lane.
	for offset in VillagePlan3D.ROOF_HOUSE_OFFSETS:
		_build_house(cx + offset.x, offset.y, wall)
	for offset in VillagePlan3D.STOREHOUSE_OFFSETS:
		_build_service_home(cx + offset.x, offset.y, wall)
	# Compound boundaries attach to homes, leaving deliberate courtyard
	# entrances and roof-ramp approaches open. No isolated random walls.
	_add_box("North courtyard rear wall", Vector3(cx - 2.0, 1.0, -20.5), Vector3(16, 2.0, 0.5), wall)
	_add_box("South courtyard rear wall", Vector3(cx + 2.0, 1.0, 21.0), Vector3(16, 2.0, 0.5), wall)
	_add_box("North stable yard west wall", Vector3(cx - 20, 1.0, -11.5), Vector3(0.5, 2.0, 11), wall)
	_add_box("South stable yard east wall", Vector3(cx + 20, 1.0, 13.0), Vector3(0.5, 2.0, 11), wall)
	_add_box("North garden wall", Vector3(cx + 7, 0.66, -6.5), Vector3(7, 1.32, 0.44), wall)
	_add_box("South garden wall", Vector3(cx - 7, 0.66, 6.5), Vector3(7, 1.32, 0.44), wall)
	# Public village functions are clustered, not sprinkled into empty ground.
	# Wells, charpai and grain stores are physical, draw-capable objects.
	_build_well(Vector3(cx + 5.8, 0, -10.0))
	_add_box("Charpai woven platform", Vector3(cx - 8.5, 0.55, 9.5), Vector3(2.5, 0.18, 1.35), Color(0.68, 0.53, 0.31))
	for dx in [-1.0, 1.0]:
		for dz in [-0.48, 0.48]:
			_add_box("Charpai timber leg", Vector3(cx - 8.5 + dx, 0.22, 9.5 + dz), Vector3(0.16, 0.62, 0.16), wood)
	for j in range(3):
		_add_box("Grain store crate", Vector3(cx + 8.5 + j * 1.35, 0.5, -17.8), Vector3(1.12, 1.15, 1.12), wood)
	_add_box("Cart base", Vector3(cx - 15.8, 0.45, 19.0), Vector3(3.2, 0.9, 1.65), wood)
	_add_box("Cart screen", Vector3(cx - 15.8, 1.25, 19.7), Vector3(3.2, 0.85, 0.20), wood)
	_add_box("Hay store", Vector3(cx + 16.8, 0.75, -18.1), Vector3(2.4, 1.65, 1.6), Color(0.60, 0.46, 0.24))
	_add_box("Stone seating", Vector3(cx + 7.0, 0.38, -5.8), Vector3(3.1, 0.76, 0.62), stone)
	_add_box("Stone seating", Vector3(cx - 7.0, 0.38, 5.8), Vector3(3.1, 0.76, 0.62), stone)
	_add_round_tree(Vector3(cx + 18, 0, -10))
	_add_round_tree(Vector3(cx - 18, 0, 10))
	_add_movable_crate(Vector3(cx + 8.8, 0.60, -4.5))
	_add_small_cover("LooseBrick", Vector3(cx - 3.2, 0.04, 2.4), Vector3(0.75, 0.26, 0.55), Color(0.56, 0.28, 0.18), 2.5)
	_add_small_cover("LeafCover", Vector3(cx + 1.4, 0.0, 6.4), Vector3(1.05, 0.18, 0.8), Color(0.42, 0.36, 0.18), 0.9)
	# Fixed public route markers serve navigation and level acceptance.
	for i in range(VillagePlan3D.PUBLIC_WAYPOINTS.size()):
		var offset: Vector2 = VillagePlan3D.PUBLIC_WAYPOINTS[i]
		_add_marker("VillageRoute_%d_%d" % [index, i], Vector3(cx + offset.x, 0.85, offset.y))
	# Flush spawn paint cannot block or cover a valid chalk mark.
	var spawn_paint := _add_box("Territory marker", Vector3(cx, -0.096, 0), Vector3(1.3, 0.002, 1.3), Color(0.30, 0.40, 0.42) if index == 0 else Color(0.51, 0.34, 0.23))
	(spawn_paint.get_child(0) as CollisionShape3D).disabled = true

func _build_service_home(x: float, z: float, wall: Color) -> void:
	# Two real rooms with a full-width open doorway, recessed front and
	# physically supported eaves. Service roofs are too steep to traverse.
	_add_box("Service house rear wall", Vector3(x, 1.35, z - 2.6), Vector3(6.6, 2.7, 0.4), wall)
	_add_box("Service house west wall", Vector3(x - 3.1, 1.35, z), Vector3(0.4, 2.7, 5.2), wall)
	_add_box("Service house east wall", Vector3(x + 3.1, 1.35, z), Vector3(0.4, 2.7, 5.2), wall)
	for side in [-1.0, 1.0]:
		_add_box("Service house front pier", Vector3(x + side * 2.27, 1.35, z + 2.6), Vector3(1.65, 2.7, 0.4), wall)
		_add_box("Service pitched roof", Vector3(x + side * 1.78, 3.34, z), Vector3(4.0, 0.25, 6.1), Color(0.47, 0.29, 0.19), Vector3(0, 0, -side * 0.62))
	_add_box("Service doorway lintel", Vector3(x, 2.53, z + 2.6), Vector3(2.9, 0.34, 0.44), wall)
	_add_box("Service interior shelf", Vector3(x, 0.50, z - 2.1), Vector3(2.0, 1.0, 0.55), Color(0.37, 0.25, 0.16))

func _build_well(at: Vector3) -> void:
	var body := _add_box("Masonry well", at + Vector3(0, 0.46, 0), Vector3(2.0, 1.12, 2.0), Color(0.47, 0.35, 0.25))
	var shape := CylinderShape3D.new()
	shape.radius = 1.0
	shape.height = 1.12
	(body.get_child(0) as CollisionShape3D).shape = shape
	var mesh := CylinderMesh.new()
	mesh.top_radius = 1.0
	mesh.bottom_radius = 1.0
	mesh.height = 1.12
	mesh.radial_segments = 24
	(body.get_child(1) as MeshInstance3D).mesh = mesh
	_add_box("Well timber cap", at + Vector3(0, 1.08, 0), Vector3(1.75, 0.12, 1.75), Color(0.32, 0.21, 0.13))
	for side in [-1.0, 1.0]:
		_add_box("Well timber upright", at + Vector3(side * 1.0, 1.22, 0), Vector3(0.15, 2.62, 0.15), Color(0.31, 0.21, 0.13))
	_add_box("Well crossbeam", at + Vector3(0, 2.52, 0), Vector3(2.3, 0.15, 0.15), Color(0.31, 0.21, 0.13))

func _build_house(x: float, z: float, wall: Color) -> void:
	# U-shaped room with doorway gap; roof provides a drawing-ready overhead surface.
	_add_box("House left", Vector3(x - 3.5, 1.6, z), Vector3(0.5, 3.2, 7), wall)
	_add_box("House right", Vector3(x + 3.5, 1.6, z), Vector3(0.5, 3.2, 7), wall)
	_add_box("House back", Vector3(x, 1.6, z - 3.5), Vector3(7, 3.2, 0.5), wall)
	_add_box("Front left", Vector3(x - 2.6, 1.6, z + 3.5), Vector3(1.8, 3.2, 0.5), wall)
	_add_box("Front right", Vector3(x + 2.6, 1.6, z + 3.5), Vector3(1.8, 3.2, 0.5), wall)
	_add_marker("RoofAnchor_%d_%d" % [int(x), int(z)], Vector3(x, 3.85, z))
	_add_marker("RampBase_%d_%d" % [int(x), int(z)], Vector3(x + 5.3, 0.85, z + 7.3))
	_add_marker("RampTop_%d_%d" % [int(x), int(z)], Vector3(x + 5.3, 3.90, z - 4.1))
	_add_marker("RoofEntry_%d_%d" % [int(x), int(z)], Vector3(x + 3.5, 3.90, z - 3.9))
	_add_box("Flat roof", Vector3(x, 3.45, z), Vector3(7.7, 0.35, 7.7), Color(0.55, 0.37, 0.28))
	# Keep a physical parapet but leave the ramp landing unobstructed.
	_add_box("Roof parapet", Vector3(x - 0.9, 3.95, z - 3.7), Vector3(5.5, 0.9, 0.4), wall)
	# A bridge connects the side-mounted ramp to the roof without crossing the house wall.
	_add_box("Roof ramp landing", Vector3(x + 3.8, 3.46, z - 3.6), Vector3(2.0, 0.28, 1.0), Color(0.53, 0.46, 0.36))
	# Inclined solid ramp is actually walkable, unlike decorative stairs.
	var rise := 3.45
	var run := 10.0
	var angle := atan(rise / run)
	_add_box("Roof access ramp", Vector3(x + 5.3, rise * 0.5 - 0.08, z + 1.5), Vector3(1.9, 0.45, 12.3), Color(0.47, 0.44, 0.39), Vector3(angle, 0, 0))
	# Recessed windows, timber frames and trim add scale without blocking ramps.
	for side in [-1, 1]:
		_visual_trim("Weathered timber window frame", Vector3(x + float(side) * 3.79, 1.9, z + 0.5), Vector3(0.06, 1.15, 1.0), Color(0.25, 0.18, 0.12))
		_visual_trim("Window dark recess", Vector3(x + float(side) * 3.83, 1.9, z + 0.5), Vector3(0.07, 0.85, 0.72), Color(0.10, 0.12, 0.12))
	_visual_trim("Door lintel", Vector3(x, 2.75, z + 3.78), Vector3(2.1, 0.18, 0.18), Color(0.32, 0.22, 0.15))
	_visual_trim("Door threshold", Vector3(x, 0.12, z + 3.9), Vector3(2.1, 0.18, 0.55), Color(0.40, 0.36, 0.31))
	_visual_trim("Roof weathering band", Vector3(x, 3.58, z + 3.85), Vector3(7.5, 0.16, 0.12), Color(0.39, 0.29, 0.22))
	# Ramp upper end overlaps the rooftop edge; verify this transition in-engine.

func _make_walker() -> void:
	walker = CharacterBody3D.new()
	walker.name = "GrayboxExplorer"
	walker.position = Vector3(ZONE_CENTERS[0], 1.3, 0)
	walker.floor_snap_length = 0.35
	walker.collision_layer = 2
	walker.collision_mask = 3
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.7
	var collider := CollisionShape3D.new()
	collider.name = "CollisionShape3D"
	collider.shape = capsule
	walker.add_child(collider)
	var avatar := CharacterRig3D.new()
	avatar.name = "HumanAvatar"
	walker.add_child(avatar)
	add_child(walker)
	if contact_follow_enabled:
		human_step_motor.revalidate_contact(walker)
	camera = Camera3D.new()
	camera.current = true
	camera.near = 0.06
	add_child(camera)

func _make_ui() -> void:
	var canvas := CanvasLayer.new()
	add_child(canvas)
	info = Label.new()
	info.position = Vector2(18, 16)
	info.add_theme_font_size_override("font_size", 19)
	canvas.add_child(info)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and not drawing_mode:
		if event.pressed and event.position.x < get_viewport().get_visible_rect().size.x * 0.45 and mobile_move_touch < 0:
			mobile_move_touch = event.index
			mobile_start = event.position
		elif not event.pressed and event.index == mobile_move_touch:
			mobile_move_touch = -1
			mobile_move = Vector2.ZERO
	if event is InputEventScreenDrag and not drawing_mode:
		if event.index == mobile_move_touch:
			mobile_move = (event.position - mobile_start) / 75.0
			mobile_move = mobile_move.limit_length(1.0)
		elif event.position.x >= get_viewport().get_visible_rect().size.x * 0.45:
			yaw -= event.relative.x * 0.006
			pitch = clampf(pitch - event.relative.y * 0.006, -0.9, 0.3)
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw -= event.relative.x * 0.003
		pitch = clampf(pitch - event.relative.y * 0.003, -0.9, 0.3)
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F9 and performance_qa != null:
			performance_qa.export_report()
		if event.keycode == KEY_F10 and performance_qa != null and performance_qa.enabled:
			get_viewport().get_texture().get_image().save_png("user://chalk_gaon_3d_qa_screenshot.png")
		if event.keycode == KEY_C:
			_toggle_crouch()
	if event is InputEventMouseButton and event.pressed and not drawing_mode:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _physics_process(delta: float) -> void:
	var direction := Vector2.ZERO
	direction.x = float(Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)) - float(Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT))
	direction.y = float(Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)) - float(Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP))
	direction = (direction + mobile_move).limit_length(1.0)
	if drawing_mode and direction.length_squared() > 0.01 and draw_controller != null:
		draw_controller.reset_input()
		if is_instance_valid(draw_controller.actor_rig):
			draw_controller.actor_rig.cancel_writing()
	var forward := Vector3(-sin(yaw), 0, -cos(yaw))
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	var move := (right * direction.x - forward * direction.y)
	var speed := (8.0 if Input.is_key_pressed(KEY_SHIFT) or mobile_sprint_touch>=0 else 5.0) * (0.5 if crouched else 1.0)
	var desired := _desired_horizontal_motion(move, speed, delta)
	var on_ground := human_step_motor.motor_supported(walker) if contact_follow_enabled else walker.is_on_floor()
	var flat := VillageLocomotion3D.horizontal_velocity(walker.velocity, desired, on_ground, delta)
	walker.velocity.x = flat.x
	walker.velocity.z = flat.z
	var jump_now := locomotion.take_jump(Input.is_key_pressed(KEY_SPACE) or mobile_jump, on_ground)
	if on_ground:
		if jump_now:
			if draw_controller != null:
				draw_controller.reset_input()
			walker.velocity.y = VillageLocomotion3D.JUMP_SPEED
		else:
			walker.velocity.y = -0.1
	else:
		walker.velocity.y -= VillageLocomotion3D.GRAVITY * delta
	var before_move := walker.global_position
	var walker_grounded := on_ground
	var resolution_start := Time.get_ticks_usec() if contact_motion_profile_enabled else 0
	if contact_follow_enabled:
		human_contact_result=human_step_motor.advance_contact(walker,delta,jump_now,_player_position_allowed)
	else:
		var commanded_motion := Vector3(walker.velocity.x, 0, walker.velocity.z) * delta
		walker.move_and_slide()
		var walker_motion := walker.global_position - before_move
		if walker_grounded and not jump_now and _player_position_allowed(walker.global_position) and Vector2(walker_motion.x, walker_motion.z).length() < 0.014 and desired.length_squared() > 0.1:
			CharacterStep3D.try_step_after_slide(walker, before_move, commanded_motion)
		if not _player_position_allowed(walker.global_position):
			walker.global_position = before_move
			walker.velocity = Vector3.ZERO
	if contact_motion_profile_enabled:
		human_resolution_us=Time.get_ticks_usec()-resolution_start
		human_resolution_sequence+=1
	# The accepted displacement includes step resolution and territory rollback.
	# Presentation must never animate a rejected or obstructed movement command.
	var accepted_motion := (walker.global_position - before_move) / maxf(delta, 0.000001)
	walker.set_meta("actual_planar_velocity", Vector3(accepted_motion.x, 0, accepted_motion.z))
	if contact_follow_enabled:
		var avatar := walker.get_node_or_null("HumanAvatar") as CharacterRig3D
		if is_instance_valid(avatar):
			avatar.accept_terrain_motion(human_contact_result,accepted_motion,jump_now,delta)
	if soundscape != null:
		soundscape.movement_step(walker, before_move, walker_grounded, delta)
	walker.set_meta("view_yaw", yaw)

func _toggle_crouch() -> void:
	var collider := walker.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if collider == null or not collider.shape is CapsuleShape3D:
		push_error("Player capsule unavailable for crouch")
		return
	var capsule := collider.shape as CapsuleShape3D
	if crouched:
		var query := PhysicsShapeQueryParameters3D.new()
		var standing := CapsuleShape3D.new()
		standing.radius = 0.35
		standing.height = 1.7
		query.shape = standing
		query.transform = Transform3D(Basis.IDENTITY, walker.global_position)
		query.exclude = [walker.get_rid()]
		if not get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty():
			return
		capsule.height = 1.7
		collider.position.y = 0.0
		crouched = false
	else:
		capsule.height = 1.1
		collider.position.y = -0.3
		crouched = true
	walker.set_meta("crouched", crouched)

func _validate_layout() -> void:
	assert(ZONE_CENTERS.size() == 2)
	assert(walker != null and camera != null)
	print("Village environment and movement infrastructure ready")

## World-space waypoints for future territory and navigation adapters.
## These markers do not move the existing CPU or change gameplay rules.
func _add_marker(marker_name: String, marker_position: Vector3) -> void:
	var marker := Marker3D.new()
	marker.name = marker_name
	marker.position = marker_position
	add_child(marker)

func _make_draw_controller() -> void:
	draw_controller = DrawController3D.new()
	draw_controller.name = "DrawController3D"
	add_child(draw_controller)
	draw_controller.configure(camera, walker)
	draw_controller.enabled = false


## Physically movable concealment props. RigidBody3D provides real collision,
## friction and raycast occlusion; strokes parented here follow the object.
func _add_movable_crate(at: Vector3) -> void:
	var body := RigidBody3D.new()
	body.name = "MovableCrate_%d" % get_child_count()
	body.position = at
	body.mass = 12.0
	body.linear_damp = 2.5
	body.angular_damp = 3.0
	body.add_to_group("graybox_surfaces")
	body.add_to_group("future_movable_props")
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.2, 1.2, 1.2)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	var cube := BoxMesh.new()
	cube.size = shape.size
	var skin := MeshInstance3D.new()
	skin.mesh = cube
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(0.61, 0.42, 0.18)
	skin.material_override = paint
	body.add_child(skin)
	add_child(body)

func _player_position_allowed(position: Vector3) -> bool:
	return Territory3D.can_enter(ChalkMatchRules.HUMAN_ID, position, "DRAWING", ChalkMatchRules.HUMAN_ID)

func _update_player_camera(delta: float, snap: bool = false) -> void:
	camera_rig.update_view(walker, camera, yaw, pitch, crouched, delta, snap, drawing_mode)

static func _camera_should_use_eye(distance: float, was_eye: bool) -> bool:
	return VillageCamera3D._camera_should_use_eye(distance, was_eye)

func _safe_camera_position(target: Vector3, desired: Vector3) -> Vector3:
	return camera_rig._safe_camera_position(walker, target, desired)

func _desired_horizontal_motion(move: Vector3, speed: float, _delta: float) -> Vector3:
	return move * speed

func _add_small_cover(label: String, at: Vector3, dimensions: Vector3, color: Color, mass_value: float) -> void:
	var body := RigidBody3D.new()
	body.name = "%s_%d" % [label, get_child_count()]
	body.position = at
	body.mass = mass_value
	body.linear_damp = 3.0
	body.angular_damp = 4.0
	body.add_to_group("graybox_surfaces")
	body.add_to_group("future_movable_props")
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = dimensions
	collision.shape = shape
	body.add_child(collision)
	var visual := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = dimensions
	visual.mesh = box
	visual.material_override = _cached_surface_material(label, color)
	body.add_child(visual)
	add_child(body)

func _add_round_tree(at: Vector3) -> void:
	var trunk := _add_box("Tree trunk", at + Vector3(0, 2.1, 0), Vector3(1, 4.2, 1), Color(0.33, 0.21, 0.12))
	var trunk_shape := CylinderShape3D.new()
	trunk_shape.radius = 0.5
	trunk_shape.height = 4.2
	(trunk.get_child(0) as CollisionShape3D).shape = trunk_shape
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.5
	trunk_mesh.bottom_radius = 0.5
	trunk_mesh.height = 4.2
	(trunk.get_child(1) as MeshInstance3D).mesh = trunk_mesh
	for offset in [Vector3(0, 5.2, 0), Vector3(-1.6, 4.5, 0), Vector3(1.6, 4.5, 0), Vector3(0, 4.5, -1.6), Vector3(0, 4.5, 1.6)]:
		var crown := _add_box("Tree crown", at + offset, Vector3(2.6, 2.6, 2.6), Color(0.27, 0.43, 0.23))
		var sphere_shape := SphereShape3D.new()
		sphere_shape.radius = 1.3
		(crown.get_child(0) as CollisionShape3D).shape = sphere_shape
		var sphere := SphereMesh.new()
		sphere.radius = 1.3
		sphere.height = 2.6
		sphere.radial_segments = 12
		sphere.rings = 6
		(crown.get_child(1) as MeshInstance3D).mesh = sphere
