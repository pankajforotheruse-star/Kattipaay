extends SceneTree
## Stage 00 diagnostic only: boot the configured scene and reach actual home.
## No gameplay or project settings changes. Software rendering is not visual acceptance.
const HOME := "res://scenes/menu/home.tscn"

func _initialize() -> void:
	call_deferred("_run")

func _fail(reason: String) -> void:
	push_error("STAGE00_STARTUP: " + reason)
	quit(1)

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		_fail("Graphical backend required")
		return
	var expected := OS.get_environment("STAGE00_EXPECTED_RENDERER")
	var actual := RenderingServer.get_current_rendering_method()
	print("STAGE00_RENDERER: expected=", expected, " actual=", actual, " driver=", RenderingServer.get_current_rendering_driver_name())
	if expected.is_empty() or actual != expected:
		_fail("Unexpected renderer or fallback")
		return
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(1280, 720)
	var configured := str(ProjectSettings.get_setting("application/run/main_scene"))
	if configured.is_empty() or change_scene_to_file(configured) != OK:
		_fail("Configured scene failed to load")
		return
	var deadline := Time.get_ticks_msec() + 90000
	while current_scene == null or current_scene.scene_file_path != HOME:
		if Time.get_ticks_msec() >= deadline:
			_fail("Configured boot did not reach home")
			return
		await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var evidence := OS.get_environment("STAGE00_EVIDENCE")
	var mode := OS.get_environment("STAGE00_PROBE_MODE")
	if evidence.is_empty() or mode not in ["cold", "warm"] or image == null or image.is_empty():
		_fail("Invalid evidence configuration or screenshot")
		return
	if image.save_png(evidence.path_join(mode + "-home.png")) != OK:
		_fail("Screenshot could not be saved")
		return
	print("STAGE00_BOOT: configured=", configured, " home=", current_scene.scene_file_path, " size=", image.get_size())
	# Clean scene teardown before quitting. Autoloads are disposed by SceneTree.
	current_scene.queue_free()
	await process_frame
	await process_frame
	print("STAGE00_STARTUP: PASS")
	quit(0)
