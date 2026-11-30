class_name VillageLaunch3D
extends Control
## Separate 3D launch experience. The original 2D home remains available.
signal difficulty_chosen(difficulty: int)
signal dismissed
var preview: SubViewport

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = VillageTheme3D.build()
	var background := ColorRect.new()
	background.color = Color(0.06, 0.10, 0.11)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for edge in ["left","right","top","bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 18)
	add_child(margin)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 10)
	margin.add_child(stack)
	var title := Label.new()
	title.text = "CHALK GAON | GHOST LINES"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 32)
	stack.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "HUMAN vs ROBOT • 3D VILLAGE"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 21)
	stack.add_child(subtitle)
	var preview_box := SubViewportContainer.new()
	preview_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_box.custom_minimum_size = Vector2(0, 130)
	preview_box.stretch = true
	preview_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(preview_box)
	preview = SubViewport.new()
	preview.own_world_3d = true
	preview.render_target_update_mode = SubViewport.UPDATE_ALWAYS if DisplayServer.get_name() != "headless" else SubViewport.UPDATE_DISABLED
	preview_box.add_child(preview)
	_make_preview()
	var guide := Label.new()
	guide.text = "Draw and hide chalk for 40 seconds. Call the coin. Search twice for 30 seconds. Most surviving marks wins."
	guide.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	guide.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(guide)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	stack.add_child(grid)
	for difficulty in range(4):
		var limits := ChalkMatchRules.cpu_target_range(difficulty)
		var button := Button.new()
		button.text = "%s\nRobot target %d–%d" % [["EASY", "NORMAL", "HARD", "NIGHTMARE"][difficulty], limits.x, limits.y]
		button.custom_minimum_size.y = 62
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(func() -> void: difficulty_chosen.emit(difficulty))
		grid.add_child(button)
	var hint := Label.new()
	hint.text = "New player? Choose Easy and use the untimed practice lesson."
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(hint)
	var back := Button.new()
	back.text = "BACK TO MAIN MENU"
	back.custom_minimum_size.y = 44
	back.pressed.connect(func() -> void: dismissed.emit())
	stack.add_child(back)

func _make_preview() -> void:
	var scene := Node3D.new()
	preview.add_child(scene)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-38, -40, 0)
	light.light_energy = 1.5
	scene.add_child(light)
	var env := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.38, 0.48, 0.48)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.92, 0.88, 0.78)
	environment.ambient_light_energy = 0.8
	env.environment = environment
	scene.add_child(env)
	_box(scene, Vector3(0,-0.10,0), Vector3(10,0.2,8), Color(0.60,0.43,0.27))
	_box(scene, Vector3(-2.7,1.3,1.8), Vector3(3.2,2.6,0.6), Color(0.66,0.49,0.32))
	_box(scene, Vector3(2.7,1.4,1.8), Vector3(3.4,2.8,0.6), Color(0.54,0.32,0.25))
	for side in [-1,1]:
		var actor := CharacterBody3D.new()
		actor.position = Vector3(float(side)*0.9,0.85,0)
		var rig := CharacterRig3D.new()
		rig.opponent = side > 0
		actor.add_child(rig)
		scene.add_child(actor)
		rig.rotation.y = -0.12 if side < 0 else 0.12
		rig.set_carrying_chalk(true)
	var camera := Camera3D.new()
	scene.add_child(camera)
	camera.position = Vector3(0,1.45,-4.4)
	camera.look_at(Vector3(0,0.95,0))
	camera.current = true

func _box(scene: Node3D, at: Vector3, dimensions: Vector3, color: Color) -> void:
	var mesh := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = dimensions
	mesh.mesh = shape
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	mesh.material_override = material
	mesh.position = at
	scene.add_child(mesh)
