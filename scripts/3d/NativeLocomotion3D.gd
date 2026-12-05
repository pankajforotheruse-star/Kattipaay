class_name NativeLocomotion3D
extends RefCounted
## Candidate animation driver; physics owns translation and collision.
## Never used as a fallback for an incomplete clip library.
const REQUIRED := {
	"idle": "idle_loop", "walk": "walk_loop", "jog": "jog_fwd_loop",
	"crouch_idle": "crouch_idle_loop", "crouch_walk": "crouch_fwd_loop",
	"takeoff": "jump_start", "air": "jump_loop", "land": "jump_land"
}
const LOOPS := ["idle", "walk", "jog", "crouch_idle", "crouch_walk", "air"]
# Calibration candidates, not game speed changes.
const WALK_SPEED := 1.65
# Measured candidate stance velocity from the pinned retargeted walk clip.
# Only animation playback changes; the physical WALK_SPEED stays 1.65m/s.
const WALK_NATIVE_STANCE_SPEED := 0.90
const JOG_SPEED := 3.2
const CROUCH_SPEED := 0.95
# Candidate phase calibration for the pinned retargeted library. Physics
# remains authoritative; animation never delays or changes the jump.
const TAKEOFF_WINDOW := 0.24
const TAKEOFF_CLIP_FRACTION := 0.35
const LAND_WINDOW := 0.42
const LAND_MOVING_WINDOW := 0.24
const SPAWN_SETTLE_WINDOW := 0.10
var player: AnimationPlayer
var clips: Dictionary = {}
var state := ""
var elapsed := 0.0
var moving := false
var jogging := false
var airborne := false
var rate := 1.0
var phase_timing_v2 := false
var walk_calibration_v3 := false
var ground_seen := false
var spawn_elapsed := 0.0

func install(candidate: AnimationPlayer) -> bool:
	if not is_instance_valid(candidate):
		return false
	var found := {}
	for name in candidate.get_animation_list():
		var key := String(name).get_file().to_lower().trim_prefix("cg_")
		for mode in REQUIRED:
			if key == REQUIRED[mode]:
				if found.has(mode):
					return false
				found[mode] = name
	if found.size() != REQUIRED.size():
		return false
	for mode in found:
		var clip := candidate.get_animation(found[mode])
		if clip == null or not is_finite(clip.length) or clip.length <= 0.01 or clip.get_track_count() == 0:
			return false
	player = candidate
	clips = found
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for mode in clips:
		player.get_animation(clips[mode]).loop_mode = Animation.LOOP_LINEAR if mode in LOOPS else Animation.LOOP_NONE
	state = ""
	elapsed = 0.0
	moving = false
	jogging = false
	airborne = false
	ground_seen = false
	spawn_elapsed = 0.0
	rate = 1.0
	_enter("idle", 0.0)
	player.advance(0.0)
	return true

func _enter(next: String, blend: float = 0.16) -> void:
	if next == state:
		return
	state = next
	elapsed = 0.0
	player.play(clips[state], blend)

func update(delta: float, planar_speed: float, grounded: bool, crouched: bool, jumped: bool) -> bool:
	if not is_instance_valid(player) or not is_finite(delta) or delta < 0.0 or not is_finite(planar_speed) or planar_speed < 0.0:
		return false
	var previous_state := state
	if phase_timing_v2:
		# The controller may spawn millimetres above its floor and need a
		# physics tick to acquire contact. Do not play a spurious landing.
		if grounded or jumped:
			ground_seen = true
		elif not ground_seen and not airborne:
			spawn_elapsed += delta
			if spawn_elapsed < SPAWN_SETTLE_WINDOW:
				grounded = true
	elapsed += delta
	moving = planar_speed > (0.14 if moving else 0.24)
	jogging = planar_speed > (2.12 if jogging else 2.45)
	if jumped:
		airborne = true
		_enter("takeoff", 0.10)
	elif not grounded:
		if not airborne:
			airborne = true
			_enter("air", 0.12)
		elif state == "takeoff" and elapsed >= (TAKEOFF_WINDOW if phase_timing_v2 else 0.16):
			_enter("air", 0.12)
	elif airborne:
		airborne = false
		_enter("land", 0.12)
	elif state != "land" or elapsed >= ((LAND_MOVING_WINDOW if moving else LAND_WINDOW) if phase_timing_v2 else 0.22):
		if crouched:
			_enter("crouch_walk" if moving else "crouch_idle")
		else:
			_enter(("jog" if jogging else "walk") if moving else "idle")
	var target_rate := 1.0
	match state:
		"walk":
			var reference := WALK_NATIVE_STANCE_SPEED if walk_calibration_v3 else WALK_SPEED
			target_rate = clampf(planar_speed / reference, 0.12, 2.0 if walk_calibration_v3 else 1.8)
		"jog": target_rate = clampf(planar_speed / JOG_SPEED, 0.45, 1.8)
		"crouch_walk": target_rate = clampf(planar_speed / CROUCH_SPEED, 0.12, 1.8)
		"takeoff", "land": target_rate = 1.6
	if phase_timing_v2:
		# Traverse the authored lift/apex pose, then blend to airborne.
		# Landing traverses compression and recovery at a calibrated rate;
		# moving actors can blend out earlier without delaying input.
		if state == "takeoff":
			target_rate = player.get_animation(clips[state]).length * TAKEOFF_CLIP_FRACTION / TAKEOFF_WINDOW
		elif state == "land":
			target_rate = player.get_animation(clips[state]).length / LAND_WINDOW
	if phase_timing_v2 and (state in ["takeoff", "land"] or previous_state in ["takeoff", "land"]):
		rate = target_rate
	else:
		rate = lerpf(rate, target_rate, 1.0 - exp(-12.0 * delta))
	player.speed_scale = rate
	player.advance(delta)
	return true
