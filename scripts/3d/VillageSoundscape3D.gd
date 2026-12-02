class_name VillageSoundscape3D
extends Node3D
## Original lightweight procedural village soundscape, positional in 3D.
## Wind, cicadas, birds, and earth/stone footfalls; no copyrighted samples.
## Audio is disabled in headless CI; never creates an AudioServer stream there.
const RATE := 11025
var rng := RandomNumberGenerator.new()
var wind_player: AudioStreamPlayer3D
var insect_player: AudioStreamPlayer3D
var bird_player: AudioStreamPlayer3D
var step_player: AudioStreamPlayer3D
var cpu_step_player: AudioStreamPlayer3D
var foot_distances := [0.0, 0.0]
var cue_clips: Dictionary = {}
var cue_sources: Array[AudioStreamPlayer3D] = []
var ui_source: AudioStreamPlayer
var paused := false
var step_earth: AudioStreamWAV
var step_stone: AudioStreamWAV
var bird_wait := 3.0
var active := false

func _ready() -> void:
	rng.seed = 71947
	if DisplayServer.get_name() == "headless":
		return
	if not bool(ProjectSettings.get_setting("chalk_gaon/3d_sound_enabled", true)):
		return
	active = true
	wind_player = _source("WindInBanyan", Vector3(-12, 3, -10), -28.0)
	wind_player.stream = _wave("wind", 7.0, true)
	wind_player.play()
	insect_player = _source("EveningCicadas", Vector3(21, 1.7, 17), -34.0)
	insect_player.stream = _wave("insects", 5.0, true)
	insect_player.play()
	bird_player = _source("CourtyardBird", Vector3(-12, 4.6, -13), -23.0)
	bird_player.stream = _wave("bird", 0.6, false)
	step_player = _source("Footfall", Vector3.ZERO, -17.0)
	cpu_step_player = _source("CpuFootfall", Vector3.ZERO, -22.0)
	step_earth = _wave("step_earth", 0.19, false)
	step_stone = _wave("step_stone", 0.17, false)
	for i in range(4):
		cue_sources.append(_source("WorldCue%d" % i, Vector3.ZERO, -12.0))
	ui_source = AudioStreamPlayer.new()
	ui_source.name = "MatchCue"
	ui_source.volume_db = -12.0
	add_child(ui_source)
	for kind in ["chalk", "strike", "cover_lift", "cover_drop", "coin_flip", "coin_clink", "warning", "argument"]:
		cue_clips[kind] = _wave(kind, cue_duration(kind), false)

func _source(label: String, at: Vector3, volume: float) -> AudioStreamPlayer3D:
	var source := AudioStreamPlayer3D.new()
	source.name = label
	source.position = at
	source.volume_db = volume
	source.unit_size = 3.0
	source.max_distance = 36.0
	source.max_db = 0.0
	add_child(source)
	return source

func _process(delta: float) -> void:
	if not active or paused:
		return
	bird_wait -= delta
	if bird_wait <= 0.0:
		bird_wait = rng.randf_range(5.0, 13.0)
		bird_player.position = Vector3(rng.randf_range(-38.0, 38.0), rng.randf_range(3.0, 6.0), rng.randf_range(-18.0, 18.0))
		bird_player.pitch_scale = rng.randf_range(0.89, 1.12)
		bird_player.play()

## Distance-based cadence uses completed displacement, not desired velocity.
static func stride_metres(speed: float, crouched: bool) -> float:
	return 0.55 if crouched else lerpf(0.75, 1.55, clampf((speed - 1.0) / 7.0, 0.0, 1.0))

func movement_step(actor: CharacterBody3D, before: Vector3, was_grounded: bool, delta: float, cpu: bool = false) -> void:
	if not active or paused or delta <= 0.0:
		return
	var index := 1 if cpu else 0
	var motion := actor.global_position - before
	var distance := Vector2(motion.x, motion.z).length()
	if not actor.is_on_floor() or distance > 1.0:
		foot_distances[index] = 0.0
		return
	var speed := distance / delta
	if speed < 0.25:
		foot_distances[index] = 0.0
		return
	var crouched := bool(actor.get_meta("crouched", false))
	var stride := stride_metres(speed, crouched)
	foot_distances[index] = float(foot_distances[index]) + distance
	if not was_grounded or float(foot_distances[index]) >= stride:
		foot_distances[index] = fmod(float(foot_distances[index]), stride)
		var source := cpu_step_player if cpu else step_player
		source.global_position = actor.global_position
		source.stream = step_stone if _stone_underfoot(actor) else step_earth
		source.volume_db = (-22.0 if cpu else -17.0) - (7.0 if crouched else 0.0)
		source.pitch_scale = rng.randf_range(0.92, 1.10)
		source.play()

func _stone_underfoot(actor: CharacterBody3D) -> bool:
	var start := actor.global_position
	var ray := PhysicsRayQueryParameters3D.create(start, start + Vector3.DOWN * 1.5)
	ray.exclude = [actor.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	var surface := hit.get("collider") as CollisionObject3D
	if surface == null:
		return false
	var label := str(surface.name).to_lower()
	return "roof" in label or "ramp" in label or "stone" in label or "masonry" in label or "brick" in label

static func cue_duration(kind: String) -> float:
	return float({"chalk": 0.16, "strike": 0.21, "cover_lift": 0.26, "cover_drop": 0.19, "coin_flip": 0.42, "coin_clink": 0.17, "warning": 0.42, "argument": 0.50}.get(kind, 0.15))

func play_cue(kind: String, at: Vector3 = Vector3.ZERO, positional: bool = false) -> void:
	if not active or paused or not cue_clips.has(kind):
		return
	if not positional:
		ui_source.stream = cue_clips[kind]
		ui_source.play()
		return
	for source in cue_sources:
		if not source.playing:
			source.global_position = at
			source.stream = cue_clips[kind]
			source.pitch_scale = rng.randf_range(0.96, 1.04)
			source.play()
			return

func set_match_paused(value: bool) -> void:
	paused = value
	foot_distances = [0.0, 0.0]
	if not active:
		return
	for source in [wind_player, insect_player, bird_player]:
		source.stream_paused = value
	if value:
		step_player.stop()
		cpu_step_player.stop()
		ui_source.stop()
		for source in cue_sources:
			source.stop()

func _exit_tree() -> void:
	if not active:
		return
	for source in [wind_player, insect_player, bird_player, step_player, cpu_step_player]:
		source.stop()
		source.stream = null
	for source in cue_sources:
		source.stop()
		source.stream = null
	ui_source.stop()
	ui_source.stream = null

func _wave(kind: String, seconds: float, looping: bool) -> AudioStreamWAV:
	var count := int(float(RATE) * seconds)
	var data := PackedByteArray()
	data.resize(count * 2)
	var noise_state := 0.0
	var phase := 0.0
	for i in range(count):
		var t := float(i) / float(RATE)
		var v := 0.0
		match kind:
			"wind":
				noise_state = lerpf(noise_state, rng.randf_range(-1.0, 1.0), 0.012)
				v = noise_state * 0.20 + 0.025 * sin(TAU * 72.0 * t)
			"insects":
				v = 0.11 * sin(TAU * 2850.0 * t) * (0.5 + 0.5 * sin(TAU * 7.0 * t))
				v += 0.04 * sin(TAU * 3400.0 * t)
			"bird":
				var envelope := pow(sin(PI * minf(t / seconds, 1.0)), 2.0)
				var chirp := 1600.0 + 750.0 * sin(TAU * 3.0 * t)
				phase += chirp / float(RATE)
				v = envelope * 0.24 * sin(TAU * phase)
			"step_earth", "step_stone":
				var decay := exp(-t * (27.0 if kind == "step_earth" else 39.0))
				noise_state = lerpf(noise_state, rng.randf_range(-1.0, 1.0), 0.34 if kind == "step_earth" else 0.68)
				v = noise_state * decay * 0.35
				v += sin(TAU * (95.0 if kind == "step_earth" else 195.0) * t) * decay * 0.10
			"chalk", "strike":
				var envelope := sin(PI * t / seconds)
				noise_state = lerpf(noise_state, rng.randf_range(-1.0, 1.0), 0.62)
				v = envelope * (noise_state * (0.32 if kind == "strike" else 0.21) + sin(TAU * 920.0 * t) * 0.035)
			"cover_lift", "cover_drop":
				noise_state = lerpf(noise_state, rng.randf_range(-1.0, 1.0), 0.18)
				var decay := exp(-t * 18.0)
				v = decay * (noise_state * 0.22 + 0.18 * sin(TAU * (95.0 if kind == "cover_drop" else 145.0) * t))
			"coin_flip", "coin_clink":
				var local_t := fmod(t, 0.14) if kind == "coin_flip" else t
				v = exp(-local_t * 42.0) * (0.22 * sin(TAU * 1420.0 * local_t) + 0.12 * sin(TAU * 2390.0 * local_t))
			"warning":
				var tick := fmod(t, 0.14)
				v = 0.24 * sin(TAU * 1250.0 * tick) * exp(-tick * 65.0) if tick < 0.06 else 0.0
			"argument":
				phase += lerpf(240.0, 580.0, t / seconds) / float(RATE)
				v = sin(PI * t / seconds) * 0.19 * sin(TAU * phase)
		# Fade clip boundaries to zero, including loop seams; no hard clicks.
		var edge := 0.12 if looping else 0.008
		v *= minf(1.0, minf(t, float(count - 1 - i) / float(RATE)) / edge)
		var sample := clampi(int(v * 32767.0), -32768, 32767)
		data[i * 2] = sample & 255
		data[i * 2 + 1] = (sample >> 8) & 255
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.stereo = false
	stream.data = data
	if looping:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_end = count
	return stream

