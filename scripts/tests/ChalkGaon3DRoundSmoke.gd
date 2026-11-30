extends SceneTree
## Godot 4.4 development 3D round state smoke. No graphical claims.
var failures: Array[String] = []
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	var p := load("res://scenes/3d/game_world_3d.tscn") as PackedScene
	_check(p != null, "3D match scene resource")
	if p == null:
		quit(1)
		return
	var game := p.instantiate()
	root.add_child(game)
	await process_frame
	_check(game.get_node_or_null("GrayboxExplorer") is CharacterBody3D, "Human physical controller")
	_check(game.get_node_or_null("GhostOpponent3D") is CharacterBody3D, "Physical CPU character")
	_check(game.get_node_or_null("DrawController3D") is DrawController3D, "3D raycasting drawer")
	_check(game.phase == "DRAWING", "Drawing phase starts")
	await process_frame
	_check(game.cpu_nav.built, "CPU ground navigation built")
	# The CPU must finish its real writing action before earning a mark.
	for frame in range(180):
		await physics_frame
		if game.drawn_cpu_count > 0:
			break
	_check(game.drawn_cpu_count > 0, "CPU physically completes a progressive chalk line on a village surface")
	var remaining: float = game.phase_left
	game.match_paused = true
	game._process(1.0)
	_check(is_equal_approx(game.phase_left, remaining), "Pause freezes 3D round clock")
	game.match_paused = false
	game.phase_left = 5.2
	game.five_second_warned = false
	game._process(0.3)
	_check(game.clock_warning_count >= 1, "Last five seconds warning triggers")
	game._advance_phase()
	_check(game.phase == "MEETING", "Meeting after drawing")
	game._advance_phase()
	_check(game.phase == "COIN_RESULT", "Coin result has its own timed state")
	_check(game.search_number == 0, "Search has not begun while coin is shown")
	game._advance_phase()
	_check(game.phase == "SEARCHING" and game.search_number == 1, "First search")
	_check(is_equal_approx(game.phase_left, game.configured_search_seconds), "First search receives full timer")
	var first: int = game.searcher
	game._advance_phase()
	_check(game.phase == "SEARCHING" and game.search_number == 2 and game.searcher != first, "Opposite searcher")
	game._advance_phase()
	_check(game.phase == "RESULT", "Match reaches results")
	_check(not game.result.is_empty(), "Survivor scoring resolves")
	if failures.is_empty():
		print("CHALK_GAON_3D_ROUND: PASS")
		quit(0)
	else:
		for failure in failures:
			push_error("3D round: " + failure)
		quit(1)
func _check(ok: bool, description: String) -> void:
	if not ok:
		failures.append(description)
