extends SceneTree
## Target the actual 3D looping WAV players, not only the shared finite UI cue.
## WeakRef reports server-held playback or clip references without retaining them.
## No production code change; this is a diagnostic reproduction test.
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _wait_wall_ms(ms: int) -> void:
	var deadline := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < deadline:
		await process_frame

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Graphical backend required")
		quit(1)
		return
	for scenario in ["playing", "paused", "resumed", "playing"]:
		var world := Node3D.new()
		root.add_child(world)
		var view := Camera3D.new()
		world.add_child(view)
		view.current = true
		var sound := VillageSoundscape3D.new()
		world.add_child(sound)
		await _wait_wall_ms(150)
		var refs: Dictionary = {}
		for source in [sound.wind_player, sound.insect_player]:
			if source == null or source.stream == null or not source.has_stream_playback():
				failures.append(scenario + ": ambient playback did not initialize")
				continue
			refs[str(source.name) + "/clip"] = weakref(source.stream)
			refs[str(source.name) + "/playback"] = weakref(source.get_stream_playback())
		sound.play_cue("chalk", Vector3.ZERO, true)
		if scenario != "playing":
			sound.set_match_paused(true)
			await _wait_wall_ms(60)
			if scenario == "resumed":
				sound.set_match_paused(false)
				await _wait_wall_ms(60)
		world.queue_free()
		await process_frame
		await _wait_wall_ms(350)
		var retained: Array[String] = []
		for key in refs:
			var reference := refs[key] as WeakRef
			if reference.get_ref() != null:
				retained.append(key)
		print("VILLAGE_AUDIO_TEARDOWN scenario=", scenario, " retained=", retained)
		if not retained.is_empty():
			failures.append(scenario + ": audio retained " + str(retained))
	if failures.is_empty():
		print("CHALK_GAON_3D_VILLAGE_AUDIO: PASS")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)
