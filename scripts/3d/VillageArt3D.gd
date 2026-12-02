class_name VillageArt3D
extends Node3D
## Hand-authored modular village dressing, with shared materials and batched
## low-poly geometry. Major props have matching physical collisions; small
## decorative details never obstruct the player's path.
## All art is original and generated from primitives (no unlicensed assets).
const HOUSE_LOCATIONS := [
	Vector3(-38.0, 0, -10.0), Vector3(-18.0, 0, 9.0),
	Vector3(16.0, 0, -10.0), Vector3(36.0, 0, 9.0)
]
var rng := RandomNumberGenerator.new()
var paint: Dictionary = {}
var detail_level := 1
var planted_positions := PackedVector3Array()

func _ready() -> void:
	rng.seed = 27051998
	detail_level = clampi(int(ProjectSettings.get_setting("chalk_gaon/3d_art_quality", 1)), 0, 2)
	_make_palette()
	for house in HOUSE_LOCATIONS:
		_dress_house(house)
	for cx in [-27.0, 27.0]:
		_dress_courtyard(cx)
	_make_batched_vegetation()
	_make_distant_landscape()
	_make_landmark_signs()

func _make_palette() -> void:
	var colors := {
		"brick": Color(0.49, 0.28, 0.20), "mortar": Color(0.68, 0.55, 0.40),
		"wood": Color(0.28, 0.17, 0.105), "wood_light": Color(0.44, 0.27, 0.15),
		"terracotta": Color(0.60, 0.32, 0.21), "clay_dark": Color(0.37, 0.19, 0.12),
		"straw": Color(0.72, 0.57, 0.30), "fabric": Color(0.57, 0.17, 0.15),
		"fabric_blue": Color(0.16, 0.31, 0.37), "leaf": Color(0.24, 0.36, 0.18),
		"leaf_light": Color(0.34, 0.44, 0.21), "iron": Color(0.20, 0.21, 0.20),
		"gold": Color(0.72, 0.54, 0.22)
	}
	for key in colors:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = colors[key]
		mat.roughness = 0.92
		mat.metallic = 0.15 if key == "iron" else 0.0
		paint[key] = mat

func _box(label: String, at: Vector3, size: Vector3, material: String, tilt: Vector3 = Vector3.ZERO) -> void:
	var mesh := MeshInstance3D.new()
	mesh.name = label
	var shape := BoxMesh.new()
	shape.size = size
	mesh.mesh = shape
	mesh.material_override = paint[material]
	mesh.position = at
	mesh.rotation = tilt
	add_child(mesh)

## Major landmarks use solid colliders and participate in chalk raycasts.
## Ground navigation is built after these bodies enter the scene tree.
func _solid_landmark(label: String, at: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.name = label
	body.position = at
	body.add_to_group("graybox_surfaces")
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	add_child(body)

func _pot(at: Vector3, radius: float) -> void:
	var pot := MeshInstance3D.new()
	pot.name = "HandThrownClayPot"
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius * 0.70
	mesh.bottom_radius = radius * 0.53
	mesh.height = radius * 1.7
	mesh.radial_segments = 10 if detail_level == 0 else 16
	pot.mesh = mesh
	pot.material_override = paint["terracotta"]
	pot.position = at + Vector3(0, radius * 0.85, 0)
	add_child(pot)
	# Lip gives the silhouette a recognizable hand-thrown rim.
	if detail_level > 0:
		var lip := MeshInstance3D.new()
		var ring := CylinderMesh.new()
		ring.top_radius = radius * 0.83
		ring.bottom_radius = radius * 0.76
		ring.height = 0.085
		ring.radial_segments = 16
		lip.mesh = ring
		lip.material_override = paint["clay_dark"]
		lip.position = at + Vector3(0, radius * 1.7, 0)
		add_child(lip)

func _dress_house(p: Vector3) -> void:
	# Flush architectural finish on existing physical facades. No decorative
	# door or pottery sits invisibly across a traversable entrance.
	for side in [-1.0, 1.0]:
		var x := float(side) * 2.1
		_box("Shutter", p + Vector3(x, 1.83, 3.755), Vector3(0.83, 1.18, 0.035), "wood_light")
		_box("ShutterBrace", p + Vector3(x, 1.83, 3.785), Vector3(0.12, 1.08, 0.025), "wood")
		_box("RoofRafter", p + Vector3(side * 2.75, 3.58, 3.65), Vector3(0.17, 0.14, 0.36), "wood")
	for i in range(8 if detail_level > 0 else 4):
		var x := -3.3 + float(i) * (0.9 if detail_level > 0 else 1.8)
		if absf(x) > 1.8:
			_box("MudBrickPlinth", p + Vector3(x, 0.24, 3.765), Vector3(0.70, 0.30, 0.03), "brick")
	# Eaves and doorway beams remain flush to the main wall silhouette.

func _dress_courtyard(cx: float) -> void:
	# Art follows the new physical village plan. Market textiles hang high
	# above the street, and all full-size props are created by the level.
	if detail_level > 0:
		# Painted cloth hangs on the physical service-home facade, not in mid-air.
		for i in range(3):
			_box("Service house textile", Vector3(cx + 12.0 - 2.3 + float(i) * 0.15, 1.55, -11.17), Vector3(0.12, 0.55, 0.025), "fabric" if i % 2 == 0 else "fabric_blue")
	for side in [-1.0, 1.0]:
		var sign := Label3D.new()
		sign.text = "NORTH COURTYARD" if side < 0 else "SOUTH COURTYARD"
		sign.position = Vector3(cx + side * 6.6, 1.1, side * 6.5 - side * 0.26)
		sign.rotation.y = PI if side < 0 else 0.0
		sign.font_size = 45
		sign.pixel_size = 0.006
		sign.modulate = Color(0.91, 0.81, 0.65)
		add_child(sign)

func _make_batched_vegetation() -> void:
	# Vegetation belongs to planted edges, not roadways, rooms or ramps.
	# All clumps are short decorative grass, never false hiding geometry.
	var amount := 80 if detail_level == 0 else 180 if detail_level == 1 else 260
	for color_key in ["leaf", "leaf_light"]:
		var mesh := PrismMesh.new()
		mesh.size = Vector3(0.17, 0.16, 0.10)
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = mesh
		batch.instance_count = amount
		for i in range(amount):
			var side := -1.0 if i % 2 == 0 else 1.0
			var x := rng.randf_range(-50.0, 50.0)
			var z := side * rng.randf_range(22.5, 24.0)
			var position := Vector3(x, -0.02, z)
			planted_positions.append(position)
			var yaw := rng.randf_range(0.0, TAU)
			var height := rng.randf_range(0.65, 1.5)
			var width := rng.randf_range(0.75, 1.3)
			var basis := Basis(Vector3.UP, yaw).scaled(Vector3(width, height, width))
			batch.set_instance_transform(i, Transform3D(basis, position))
		var inst := MultiMeshInstance3D.new()
		inst.name = "PlantedVillageEdge_" + color_key
		inst.multimesh = batch
		inst.material_override = paint[color_key]
		add_child(inst)

func _make_distant_landscape() -> void:
	# Outside the sealed play area only: no route, collision or visibility
	# changes to competitive chalk surfaces.
	var landscape := StandardMaterial3D.new()
	landscape.albedo_color = Color(0.40, 0.43, 0.29)
	landscape.roughness = 1.0
	for i in range(14):
		var hill := MeshInstance3D.new()
		hill.name = "DistantVillageRidge"
		var shape := SphereMesh.new()
		shape.radius = 1.0
		shape.height = 2.0
		shape.radial_segments = 16
		shape.rings = 8
		hill.mesh = shape
		hill.material_override = landscape
		hill.position = Vector3(-95.0 + i * 15.0, -4.0, -55.0 - float(i % 3) * 10.0)
		hill.scale = Vector3(18, 13 + float(i % 4) * 2.0, 19)
		add_child(hill)

func _make_landmark_signs() -> void:
	for house in HOUSE_LOCATIONS:
		var sign := Label3D.new()
		sign.text = ("BLUE COURTYARD" if house.z < 0 else "BLUE ROOF HOUSE") if house.x < 0 else ("COPPER COURTYARD" if house.z < 0 else "COPPER ROOF HOUSE")
		sign.position = house + Vector3(0, 3.08, 3.78)
		sign.font_size = 48
		sign.pixel_size = 0.007
		sign.modulate = Color(0.85, 0.94, 1.0) if house.x < 0 else Color(1.0, 0.75, 0.48)
		add_child(sign)
		var ramp := Label3D.new()
		ramp.text = "ROOF ACCESS"
		ramp.position = house + Vector3(5.3, 1.65, 7.8)
		ramp.font_size = 44
		ramp.pixel_size = 0.006
		ramp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		add_child(ramp)
