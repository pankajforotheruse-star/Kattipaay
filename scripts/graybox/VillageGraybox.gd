extends "res://scripts/3d/VillageEnvironment3D.gd"
## Development-only exploration controls. Production matches share the
## environment and movement infrastructure, not this debug controller.
var spawn_index := 0
var debug_phase := "DRAWING"
var debug_owner_id := 1

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_F:
				drawing_mode = not drawing_mode
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if drawing_mode else Input.MOUSE_MODE_CAPTURED
			KEY_ESCAPE:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			KEY_G:
				debug_phase = "SEARCHING" if debug_phase == "DRAWING" else "DRAWING"
			KEY_TAB:
				spawn_index = 1 - spawn_index
				debug_owner_id = 1 if spawn_index == 0 else 2
				draw_controller.owner_id = debug_owner_id
				walker.global_position = Vector3(ZONE_CENTERS[spawn_index], 1.3, 0)
				walker.velocity = Vector3.ZERO
	super._unhandled_input(event)

func _process(delta: float) -> void:
	_update_player_camera(delta)
	if draw_controller != null:
		draw_controller.enabled = drawing_mode and debug_phase == "DRAWING"

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	info.text = "CHALK GAON | 3D GRAYBOX ONLY\nWASD move | Mouse look | Space jump | Shift run | C crouch | F draw | G phase | Tab role/zone | Esc free mouse\nZone: %s | Position: %s\nNo 2D match, drawing or CPU integration in this scene." % ["PLAYER" if walker.global_position.x < 0 else "CPU", str(walker.global_position.round())]

func _player_position_allowed(position: Vector3) -> bool:
	return Territory3D.can_enter(debug_owner_id, position, debug_phase, debug_owner_id)
