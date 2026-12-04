extends SceneTree
## Actual configured boot path, onboarding, pause in each phase, repeat match
## lifecycle, and optional rendered screenshots. No human performance claim.
const HOME := "res://scenes/menu/home.tscn"
const GAME := "res://scenes/3d/game_world_3d.tscn"
var failures: Array[String] = []
var rendered := false

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	rendered = DisplayServer.get_name() != "headless"
	ProjectSettings.set_setting("chalk_gaon/3d_test_onboarding", true)
	ProjectSettings.set_setting("chalk_gaon/solo_drawing_seconds", 40.0)
	ProjectSettings.set_setting("chalk_gaon/solo_search_phase_seconds", 30.0)
	ProjectSettings.set_setting("chalk_gaon/3d_match_seed", 290001)
	ProjectSettings.set_setting("chalk_gaon/solo_cheating_enabled", false)
	if rendered:
		root.mode = Window.MODE_WINDOWED
		root.size = Vector2i(1280, 720)
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://3d-qa-frames"))
	var configured := str(ProjectSettings.get_setting("application/run/main_scene", "res://scenes/main.tscn"))
	if change_scene_to_file(configured) != OK or not await _wait_scene(HOME, 600):
		_fail("Configured F5 boot failed to reach home screen")
		return
	await _capture("01_home")
	for round_index in range(3):
		if round_index != 1:
			var launch := _find_button(current_scene, "PLAY 3D VILLAGE — VS CPU")
			if launch == null:
				_fail("Actual 3D launch button missing")
				return
			launch.pressed.emit()
			await process_frame
			var picker := current_scene._difficulty_picker as VillageLaunch3D
			if picker == null:
				_fail("Dedicated 3D mode selector missing")
				return
			if round_index == 0:
				await _capture("01b_3d_mode_selector")
			var normal := picker.find_child("Difficulty1", true, false) as Button
			if normal == null or normal.text != "NORMAL" or normal.disabled:
				_fail("Normal difficulty action missing")
				return
			normal.pressed.emit()
		if not await _wait_scene(GAME, 180):
			_fail("Round %d did not enter 3D world" % round_index)
			return
		var game := current_scene
		_check(game.match_difficulty == 1, "Normal button selects Normal match difficulty")
		for i in range(6):
			await process_frame
		_check(game.navigation_ready and game.waiting_for_ready and game.readiness_panel.visible, "Navigation and readiness panel")
		game.walker.set_meta("actual_planar_velocity", Vector3(3,0,0))
		game.cpu_body.set_meta("actual_planar_velocity", Vector3(3,0,0))
		game._physics_process(1.0 / 60.0)
		_check(game.walker.get_meta("actual_planar_velocity") == Vector3.ZERO and game.cpu_body.get_meta("actual_planar_velocity") == Vector3.ZERO, "Readiness clears stale accepted motion")
		_check(game.camera.current, "Current 3D camera exists")
		_check(game.camera.global_transform.is_finite(), "Camera transform is finite")
		_check(game.camera_rig is VillageCamera3D, "Independent camera controller installed")
		var independent := VillageCamera3D.new()
		_check(independent.camera_collision_shape != game.camera_rig.camera_collision_shape, "Camera state and collision shape are per-session")
		_check(is_equal_approx(game.camera_follow_distance, game.camera_rig.camera_follow_distance), "World compatibility accessor reads controller-owned state")
		_check(VillageCamera3D._camera_should_use_eye(0.9, false) and not VillageCamera3D._camera_should_use_eye(1.6, true), "Extracted controller preserves baseline collision hysteresis")
		_check(game._camera_should_use_eye(0.9, false), "Near obstruction switches to eye view")
		_check(game._camera_should_use_eye(1.25, true), "Eye view persists in hysteresis band")
		_check(not game._camera_should_use_eye(1.25, false), "Third-person view persists in hysteresis band")
		_check(not game._camera_should_use_eye(1.6, true), "Clearance restores third-person view")
		var before: float = game.phase_left
		await create_timer(0.25).timeout
		_check(is_equal_approx(game.phase_left, before) and game.drawn_cpu_count == 0, "Readiness stops both timer and CPU placement")
		if round_index == 0:
			await _capture("02_readiness")
			var practice := _find_button(game.readiness_panel, "PRACTISE FIRST (NO TIMER)")
			if practice == null:
				_fail("Practice action not found")
				return
			practice.pressed.emit()
			_check(game.practice_active and not game.waiting_for_ready, "Practice available")
			await create_timer(0.3).timeout
			_check(is_equal_approx(game.phase_left, before) and game.drawn_cpu_count == 0, "Practice untimed; CPU frozen")
			_check(is_instance_valid(game.practice_target), "Physical practice chalk target exists")
			await _capture("03_practice")
			game._start_ready_match()
		else:
			var ready := _find_button(game.readiness_panel, "READY — START MATCH")
			if ready == null:
				_fail("Start action missing")
				return
			ready.pressed.emit()
		_check(not game.waiting_for_ready and not game.practice_active and game.saved_human_lines.is_empty(), "Ready starts clean match")
		_check(game.practice_target == null and game.practice_lines.is_empty(), "Practice data excluded from match")
		for phase_name in ["DRAWING", "MEETING", "COIN_RESULT", "SEARCHING", "SEARCHING"]:
			_check(game.phase == phase_name, "Expected phase %s" % phase_name)
			if game.phase != phase_name:
				_fail("Unexpected phase before pause")
				return
			if round_index == 0:
				if phase_name == "DRAWING":
					await _capture("04_drawing")
				elif phase_name == "MEETING":
					await _capture("05_meeting")
				elif phase_name == "COIN_RESULT":
					await _capture("06_coin_result")
				else:
					await _capture("07_search_%d" % game.search_number)
			game._set_match_paused(true)
			var remaining: float = game.phase_left
			await create_timer(0.08).timeout
			_check(game.match_paused and is_equal_approx(remaining, game.phase_left), "Pause freezes " + phase_name)
			game._set_match_paused(false)
			_check(not game.match_paused, "Resume works")
			game._advance_phase()
		_check(game.phase == "RESULT" and game.result_panel.visible, "Both searches finish with result")
		await create_timer(0.4).timeout
		_check(current_scene == game and game.result_panel.visible, "Result waits for explicit action")
		if round_index == 0:
			await _capture("08_result")
			var replay := _find_button(game.result_panel, "PLAY AGAIN")
			if replay == null:
				_fail("Replay action missing")
				return
			replay.pressed.emit()
			await process_frame
			await process_frame
			_check(current_scene != game, "Replay loads new match")
		else:
			var menu := _find_button(game.result_panel, "MAIN MENU")
			if menu == null:
				_fail("Main menu action missing")
				return
			menu.pressed.emit()
			_check(await _wait_scene(HOME, 180), "Result returns to actual menu")
			_check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "Menu releases cursor")
	await _capture("09_home_after_three_matches")
	if failures.is_empty():
		print("CHALK_GAON_3D_VERTICAL_SLICE: PASS (three lifecycle cycles, onboarding, pause and explicit results; rendered=%s)" % rendered)
		quit(0)
	else:
		for issue in failures:
			push_error("3D VERTICAL SLICE: " + issue)
		quit(1)

func _wait_scene(path: String, frames: int) -> bool:
	for i in range(frames):
		if current_scene != null and current_scene.scene_file_path == path:
			return true
		await process_frame
	return false

func _find_button(node: Node, title: String) -> Button:
	if node is Button and node.text == title:
		return node
	for child in node.get_children():
		var found := _find_button(child, title)
		if found != null:
			return found
	return null

func _capture(label: String) -> void:
	if not rendered:
		return
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	_check(image != null and not image.is_empty(), "Rendered " + label)
	if image == null or image.is_empty():
		return
	var colors: Dictionary = {}
	for y in range(8):
		for x in range(12):
			var p := image.get_pixel(clampi(int((x + 0.5) * image.get_width() / 12.0), 0, image.get_width() - 1), clampi(int((y + 0.5) * image.get_height() / 8.0), 0, image.get_height() - 1))
			colors[p.to_html(false)] = true
	_check(colors.size() > 5, "Rendered frame is not blank: " + label)
	_check(image.save_png("res://3d-qa-frames/%s.png" % label) == OK, "Screenshot saved: " + label)

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)

func _fail(label: String) -> void:
	push_error(label)
	quit(1)
