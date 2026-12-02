extends SceneTree
## Rendered audio lifecycle check; Dummy audio cannot certify audibility.
func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var audio := root.get_node_or_null("AudioManager")
	if audio == null or audio.get_node_or_null("AudioManagerPlayer") != null:
		push_error("Audio should not create a persistent playback before first cue")
		quit(1)
		return
	audio.play_coin_flip()
	var source := audio.get_node_or_null("AudioManagerPlayer") as AudioStreamPlayer
	if source == null or not (source.stream is AudioStreamWAV):
		push_error("Expected finite PCM playback")
		quit(1)
		return
	var clip := source.stream as AudioStreamWAV
	if clip.get_length() < 0.40:
		push_error("Coin cue truncated")
		quit(1)
		return
	await create_timer(0.65).timeout
	if source.playing:
		push_error("Finite cue did not finish")
		quit(1)
		return
	audio.queue_free()
	await process_frame
	await process_frame
	print("CHALK_GAON_3D_AUDIO_LIFECYCLE: PASS")
	quit(0)
