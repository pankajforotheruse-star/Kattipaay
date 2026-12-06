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
const DIRECTION_REQUIRED := {"backward":"walking_backwards", "strafe_left":"running_strafe_left", "strafe_right":"running_strafe_right"}
const DIRECTION_HYSTERESIS := 0.12
const DIAGONAL_REQUIRED := {"forward_left":"walk_forward_left","forward_right":"walk_forward_right","backward_left":"walk_backward_left","backward_right":"walk_backward_right"}
# Separately qualified run/sprint tiers. Never silently substitute a
# missing clip or alter the original 15-clip walking library.
const FULL_SPEED_REQUIRED := {
	"run_forward":"run_forward","run_forward_right":"run_forward_right",
	"run_right":"run_right","run_backward_right":"run_backward_right",
	"run_backward":"run_backward","run_backward_left":"run_backward_left",
	"run_left":"run_left","run_forward_left":"run_forward_left",
	"sprint_forward":"sprint_forward","sprint_forward_right":"sprint_forward_right",
	"sprint_right":"sprint_right","sprint_backward_right":"sprint_backward_right",
	"sprint_backward":"sprint_backward","sprint_backward_left":"sprint_backward_left",
	"sprint_left":"sprint_left","sprint_forward_left":"sprint_forward_left"
}
const EIGHT_WAY_HYSTERESIS := 0.045
const EIGHT_WAY_BLEND := 0.24
# Avoid nested crossfade restarts on transient acceleration headings.
# Only standing visual selection is delayed; physics and action precedence are unchanged.
const EIGHT_WAY_CONFIRM_SECONDS := 0.05
const STANDING_GAITS := ["idle","walk","jog","backward","strafe_left","strafe_right","forward_left","forward_right","backward_left","backward_right"]
# Unit playback stance estimates from the actual retargeted toe trajectories.
# Provisional: source gait has a forward component during lateral travel.
const BACKWARD_STANCE_SPEED := 1.70
const STRAFE_STANCE_SPEED := 3.25
# Measured weighted-skin stance speed of the separately authored lateral walk.
const LATERAL_WALK_STANCE_SPEED := 0.9612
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
var directional_enabled := false
var lateral_walk_profile := false
var eight_way_enabled := false
var full_speed_enabled := false
# Isolated shorter crossfade study; default is the qualified .18s path.
# .12s was rejected by the independent flight gate; evaluate .09s next.
var fast_transition_study := false
var sprinting := false
var pending_gait := ""
var pending_gait_seconds := 0.0
var snapshot_blend_enabled := false
var snapshot_rig: Skeleton3D
var snapshot_source: Array[Dictionary] = []
var snapshot_raw: Array[Dictionary] = []
var snapshot_duration := 0.0
var snapshot_elapsed := 0.0

func install(candidate: AnimationPlayer) -> bool:
	return _install(candidate,false)

func install_directional(candidate: AnimationPlayer) -> bool:
	return _install(candidate,true)

## The expanded library is separately qualified; never infer its presence
## from a partial set or enable it silently on the original gameplay path.
func install_eight_way(candidate: AnimationPlayer, enable_full_speed: bool = false) -> bool:
	return _install(candidate,true,true,enable_full_speed)

func _install(candidate: AnimationPlayer, enable_directional: bool, enable_diagonal: bool = false, enable_full_speed: bool = false) -> bool:
	if not is_instance_valid(candidate):
		return false
	var required := REQUIRED.duplicate()
	if enable_directional:
		required.merge(DIRECTION_REQUIRED)
	if enable_diagonal:
		required.merge(DIAGONAL_REQUIRED)
	if enable_full_speed:
		if not enable_diagonal:
			return false
		required.merge(FULL_SPEED_REQUIRED)
	var found := {}
	for name in candidate.get_animation_list():
		var key := String(name).get_file().to_lower().trim_prefix("cg_")
		for mode in required:
			if key == required[mode]:
				if found.has(mode):
					return false
				found[mode] = name
	if found.size() != required.size():
		return false
	for mode in found:
		var clip := candidate.get_animation(found[mode])
		if clip == null or not is_finite(clip.length) or clip.length <= 0.01 or clip.get_track_count() == 0:
			return false
	_clear_snapshot()
	player = candidate
	player.stop()
	clips = found
	directional_enabled = enable_directional
	if eight_way_enabled and not enable_diagonal:
		lateral_walk_profile = false
	eight_way_enabled = enable_diagonal
	full_speed_enabled=enable_full_speed
	sprinting=false
	if enable_diagonal:
		lateral_walk_profile = true
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for mode in clips:
		player.get_animation(clips[mode]).loop_mode = Animation.LOOP_LINEAR if mode in LOOPS or mode in DIRECTION_REQUIRED or mode in DIAGONAL_REQUIRED or mode in FULL_SPEED_REQUIRED else Animation.LOOP_NONE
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

## Explicitly bind the skeleton used by the expanded library. The legacy
## AnimationPlayer path is unchanged. This owns local skeletal blending
## only; callers still own physical movement and post-animation contact.
func enable_snapshot_blend(rig: Skeleton3D) -> bool:
	if not eight_way_enabled or not is_instance_valid(player) or not is_instance_valid(rig) or rig.get_bone_count()==0:
		return false
	var animation_root := player.get_node_or_null(player.root_node)
	if animation_root==null or (animation_root!=rig and not animation_root.is_ancestor_of(rig)):
		return false
	snapshot_rig=rig
	snapshot_blend_enabled=true
	snapshot_source.clear()
	snapshot_raw=_capture_pose()
	snapshot_duration=0.0
	snapshot_elapsed=0.0
	return true

func _clear_snapshot() -> void:
	snapshot_blend_enabled=false
	snapshot_rig=null
	snapshot_source.clear()
	snapshot_raw.clear()
	snapshot_duration=0.0
	snapshot_elapsed=0.0

func _capture_pose() -> Array[Dictionary]:
	var poses: Array[Dictionary] = []
	for i in range(snapshot_rig.get_bone_count()):
		poses.append({"p":snapshot_rig.get_bone_pose_position(i),"q":snapshot_rig.get_bone_pose_rotation(i),"s":snapshot_rig.get_bone_pose_scale(i)})
	return poses

func _restore_pose(poses: Array[Dictionary]) -> void:
	for i in range(poses.size()):
		snapshot_rig.set_bone_pose_position(i,poses[i]["p"])
		snapshot_rig.set_bone_pose_rotation(i,poses[i]["q"])
		snapshot_rig.set_bone_pose_scale(i,poses[i]["s"])

func _advance_snapshot(delta: float) -> void:
	# Restore the last unblended sample before evaluation so an untracked
	# property cannot accumulate the previous output interpolation.
	_restore_pose(snapshot_raw)
	player.advance(delta)
	snapshot_raw=_capture_pose()
	if snapshot_source.is_empty():
		return
	snapshot_elapsed=minf(snapshot_duration,snapshot_elapsed+delta)
	var alpha := smoothstep(0.0,1.0,snapshot_elapsed/maxf(snapshot_duration,0.000001))
	for i in range(snapshot_raw.size()):
		var source := snapshot_source[i]
		var target := snapshot_raw[i]
		var p: Vector3 = source["p"]
		var q: Quaternion = source["q"]
		var s: Vector3 = source["s"]
		var goal: Quaternion = target["q"]
		if q.dot(goal)<0.0:
			goal=-goal
		snapshot_rig.set_bone_pose_position(i,p.lerp(target["p"],alpha))
		snapshot_rig.set_bone_pose_rotation(i,q.slerp(goal,alpha).normalized())
		snapshot_rig.set_bone_pose_scale(i,s.lerp(target["s"],alpha))
	if snapshot_elapsed>=snapshot_duration:
		snapshot_source.clear()
	snapshot_rig.force_update_all_bone_transforms()

func _enter(next: String, blend: float = 0.16) -> void:
	pending_gait = ""
	pending_gait_seconds = 0.0
	if next == state:
		return
	var fast_to_fast := full_speed_enabled and FULL_SPEED_REQUIRED.has(state) and FULL_SPEED_REQUIRED.has(next)
	var phase := 0.0
	if fast_to_fast:
		# All new clips share a left-foot stance origin, so direction and
		# tier changes preserve normalized cycle phase instead of snapping.
		phase=fposmod(player.current_animation_position/maxf(.001,player.get_animation(clips[state]).length),1.0)
	if eight_way_enabled and is_standing_gait() and (next in STANDING_GAITS or FULL_SPEED_REQUIRED.has(next)):
		blend=(.09 if fast_transition_study else .18) if fast_to_fast else maxf(blend,EIGHT_WAY_BLEND)
	state = next
	elapsed = 0.0
	if snapshot_blend_enabled:
		# Capture the currently displayed pose, including any interrupted
		# crossfade. Discard AnimationPlayer's internal blend stack.
		snapshot_source=_capture_pose()
		# The calibrated takeoff reaches a fast knee-flexion key at ~0.26s
		# of clip playback. Keep visual blending active through that key,
		# but finish before the 0.24s takeoff window; never delay physics.
		snapshot_duration=maxf(blend,0.20) if next=="takeoff" and phase_timing_v2 else blend
		snapshot_elapsed=0.0
		player.stop(true)
		# GLTFDocument can omit constant rest channels. A previous diagonal
		# pelvis rotation must not survive into a neutral straight clip.
		# Preserve the displayed pose in snapshot_source, but establish
		# the new raw clip from anatomical rest, not the previous raw pose.
		if full_speed_enabled:
			snapshot_rig.reset_bone_poses()
		player.play(clips[state],0.0)
		if full_speed_enabled:
			player.advance(0.0)
		if fast_to_fast:
			player.seek(phase*player.get_animation(clips[state]).length,true)
		if full_speed_enabled:
			snapshot_raw=_capture_pose()
	else:
		player.play(clips[state], blend)

## Legacy speed-only caller remains supported on the original install.
func update(delta: float, planar_speed: float, grounded: bool, crouched: bool, jumped: bool) -> bool:
	if directional_enabled:
		return false
	return _advance(delta,planar_speed,grounded,crouched,jumped,Vector3.ZERO)

## Use collision-accepted world motion, never requested input, to select gait.
## Facing yaw is the independently controlled character/camera heading.
func update_directional(delta: float, accepted_velocity: Vector3, facing_yaw: float, grounded: bool, crouched: bool, jumped: bool) -> bool:
	if not directional_enabled or not accepted_velocity.is_finite() or not is_finite(facing_yaw):
		return false
	var planar := Vector3(accepted_velocity.x,0.0,accepted_velocity.z)
	var local := Basis(Vector3.UP,facing_yaw).inverse()*planar
	return _advance(delta,planar.length(),grounded,crouched,jumped,local)

## Four authored travel directions with hysteresis at diagonal boundaries.
## This crossfades whole clips, not an eight-direction phase-synchronized
## blend space. It intentionally does not claim authentic diagonal gait.
func _standing_direction(local: Vector3) -> String:
	if eight_way_enabled:
		return _eight_way_direction(local)
	var unit := local.normalized()
	var forward := -unit.z
	var scores := {"forward":forward,"backward":-forward,"strafe_left":-unit.x,"strafe_right":unit.x}
	var best := "forward"
	for key in ["backward","strafe_left","strafe_right"]:
		if float(scores[key]) > float(scores[best])+0.00001:
			best = key
	var previous := "forward" if state in ["walk","jog"] else state
	if scores.has(previous) and float(scores[previous])>0.0 and float(scores[previous])+DIRECTION_HYSTERESIS>=float(scores[best]):
		best = previous
	return ("jog" if jogging else "walk") if best=="forward" else best

## Eight authored walking headings with bounded sector hysteresis. This is
## an eight-way clip selector with crossfades, not a continuous blend space.
func is_standing_gait() -> bool:
	return state in STANDING_GAITS or (full_speed_enabled and FULL_SPEED_REQUIRED.has(state))

func _heading_for_state() -> String:
	if state in ["walk","jog","run_forward","sprint_forward"]:
		return "forward"
	var base := state.trim_prefix("run_").trim_prefix("sprint_")
	if base in ["left","right"]:
		return "strafe_"+base
	return base

func _full_speed_gait(heading: String) -> String:
	if not full_speed_enabled or not jogging:
		return heading
	var key := "forward" if heading in ["walk","jog"] else heading.trim_prefix("strafe_")
	return ("sprint_" if sprinting else "run_")+key

func _eight_way_direction(local: Vector3) -> String:
	var unit := local.normalized()
	var forward := -unit.z
	var right := unit.x
	var diagonal := sqrt(0.5)
	var scores := {"forward":forward,"forward_right":(forward+right)*diagonal,
		"strafe_right":right,"backward_right":(-forward+right)*diagonal,
		"backward":-forward,"backward_left":(-forward-right)*diagonal,
		"strafe_left":-right,"forward_left":(forward-right)*diagonal}
	var best := "forward"
	for key in scores:
		if float(scores[key])>float(scores[best])+0.00001:
			best=key
	var previous := _heading_for_state()
	if scores.has(previous) and float(scores[previous])>0.0 and float(scores[previous])+EIGHT_WAY_HYSTERESIS>=float(scores[best]):
		best=previous
	return _full_speed_gait(("jog" if jogging else "walk") if best=="forward" else best)

## Confirm a newly selected standing gait for a bounded interval. A rapid
## reversal can cross multiple sectors in two or three physics ticks.
## Do not repeatedly interrupt the AnimationPlayer's active crossfade.
func _enter_standing(next: String, delta: float) -> void:
	if snapshot_blend_enabled or not eight_way_enabled or next == state or next == "idle" or state == "idle" or not state in STANDING_GAITS:
		_enter(next)
		return
	if next != pending_gait:
		pending_gait = next
		pending_gait_seconds = 0.0
	pending_gait_seconds += delta
	if pending_gait_seconds + 0.000001 >= EIGHT_WAY_CONFIRM_SECONDS:
		_enter(next)

func _advance(delta: float, planar_speed: float, grounded: bool, crouched: bool, jumped: bool, local: Vector3) -> bool:
	if not is_instance_valid(player) or not is_finite(delta) or delta < 0.0 or not is_finite(planar_speed) or planar_speed < 0.0:
		return false
	if snapshot_blend_enabled and (not is_instance_valid(snapshot_rig) or snapshot_rig.get_bone_count()!=snapshot_raw.size()):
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
	sprinting=full_speed_enabled and planar_speed>(6.15 if sprinting else 6.70)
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
			_enter_standing((_standing_direction(local) if directional_enabled else ("jog" if jogging else "walk")) if moving else "idle",delta)
	var target_rate := 1.0
	match state:
		"walk":
			var reference := WALK_NATIVE_STANCE_SPEED if walk_calibration_v3 else WALK_SPEED
			target_rate = clampf(planar_speed / reference, 0.12, 2.0 if walk_calibration_v3 else 1.8)
		"jog": target_rate = clampf(planar_speed / JOG_SPEED, 0.45, 1.8)
		"backward": target_rate = clampf(planar_speed / BACKWARD_STANCE_SPEED,0.12,1.8)
		"strafe_left","strafe_right":
			var reference := LATERAL_WALK_STANCE_SPEED if lateral_walk_profile else STRAFE_STANCE_SPEED
			target_rate = clampf(planar_speed / reference,0.12,1.8)
		"forward_left","forward_right","backward_left","backward_right": target_rate = clampf(planar_speed / LATERAL_WALK_STANCE_SPEED,0.12,1.8)
		"crouch_walk": target_rate = clampf(planar_speed / CROUCH_SPEED, 0.12, 1.8)
		"takeoff", "land": target_rate = 1.6
	if full_speed_enabled and FULL_SPEED_REQUIRED.has(state):
		# These clips were authored at the actual 5/8m/s speeds; never
		# stretch a slow walk to sprint by increasing playback blindly.
		target_rate=clampf(planar_speed/(8.0 if state.begins_with("sprint_") else 5.0),.40,1.50)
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
	if snapshot_blend_enabled:
		_advance_snapshot(delta)
	else:
		player.advance(delta)
	return true
