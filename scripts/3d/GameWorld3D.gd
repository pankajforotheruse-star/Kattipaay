extends "res://scripts/3d/VillageEnvironment3D.gd"
## Independent 3D Play vs CPU development match. Does not replace production 2D flow.
## 40s draw -> coin meeting -> two 30s search phases -> survivor comparison.
## Physical NPC movement and occlusion check, not access to opponent stroke locations.
const DRAW_TIME := ChalkMatchRules.DRAW_SECONDS
const MEETING_TIME := ChalkMatchRules.MEETING_SECONDS
const SEARCH_TIME := ChalkMatchRules.SEARCH_SECONDS
const BOT_SPEED := 4.2
const CPU_SEARCH_SPEEDS := [3.0, 3.6, 4.2, 4.7]
const CPU_STRIKE_DELAYS := [1.3, 0.9, 0.65, 0.45]
# Initial calibration, seconds per mark: physical cadence never speeds up to
# catch up to a quota. The owner-approved target ranges remain ceilings.
const CPU_MIN_MARK_CYCLES := [0.50, 0.38, 0.30, 0.24]
const HINT_FEEDBACK_SECONDS := 2.5
const HUMAN_ID := ChalkMatchRules.HUMAN_ID
const CPU_ID := ChalkMatchRules.CPU_ID

var phase := "DRAWING"
var phase_left := DRAW_TIME
var configured_draw_seconds := DRAW_TIME
var configured_search_seconds := SEARCH_TIME
var configured_meeting_seconds := MEETING_TIME
var searcher := HUMAN_ID
var first_searcher := HUMAN_ID
var search_number := 0
var cpu_body: CharacterBody3D
var cpu_step_motor := CharacterStep3D.new()
var cpu_contact_result: Dictionary = {}
var cpu_resolution_us := 0
var cpu_resolution_sequence := 0
var cpu_path := PackedVector3Array()
var cpu_route_index := 0
var cpu_wander_target := Vector3.ZERO
var cpu_idle_time := 0.0
var cpu_nav := GroundNavigation3D.new()
var human_nav := GroundNavigation3D.new()
var cpu_multilevel := MultiLevelNavigation3D.new()
var human_multilevel := MultiLevelNavigation3D.new()
var cpu_lines: Array[ChalkStroke3D] = []
var saved_human_lines: Array[ChalkStroke3D] = []
var rng := RandomNumberGenerator.new()
var message := ""
## Transient "why did that fail" line shown in the centre-bottom hint slot.
var hint_feedback := ""
var hint_feedback_left := 0.0
var mobile_buttons: Dictionary = {}
var argument_uses := 0
var argument_delay := 0.0
var sneak_uses := 0
var result := ""
var drawn_cpu_count := 0
var cpu_target := 0
var cpu_draw_interval := 0.5
var cpu_recent_positions := PackedVector3Array()
var cpu_contact_patch: Array[Dictionary] = []
var cpu_draw_travelling := false
var cpu_pending_stroke: ChalkStroke3D
var cpu_pending_contact: Dictionary = {}
var cpu_contact_progress := 0.0
var cpu_contact_duration := 0.14
var cpu_contact_prepare := 0.0
var cpu_contact_initial_prepare := 0.0
var cpu_contact_sneak := false
var cpu_contact_last_sample := Vector3.ZERO
var cpu_contact_rest := 0.0
var cpu_contact_relocations := 0
var cpu_contact_cancellations := 0
var cpu_draw_site := Vector3.INF
var cpu_draw_site_replan_timer := 0.0
var cpu_draw_attempts := 0
var cpu_draw_failures := 0
var cpu_consecutive_draw_failures := 0
var cpu_draw_site_replans := 0
var cheating_enabled := false
var bot_follow_refresh := 0.0
var human_idle_seconds := 0.0
var checked_public_covers: Dictionary = {}
var last_result_saved := false
var cpu_roof_attempted := false
var cpu_speed := BOT_SPEED
var cpu_inspection_radius := ChalkMatchRules.DISCOVERY_DISTANCE_METRES
var cpu_strike_delay := 0.9
var cpu_strike_cooldown := 0.0
var find_interact_requested := false
var coin_call := -1
var coin_face := -1
var cpu_sneak_uses := 0
var cpu_argue_uses := 0
var human_strike_delay := 0.0
var match_paused := false
var readiness_panel: PanelContainer
var waiting_for_ready := false
var practice_active := false
var practice_step := 0
var practice_origin := Vector3.ZERO
var practice_cover: RigidBody3D
var practice_guide: Label
var practice_arrow: Label3D
var practice_call := -1
var physical_coin: Node3D
var phase_transition_tint: ColorRect
var phase_transition_total := 0.0
var cpu_action_hold := 0.0
var practice_lines: Array[ChalkStroke3D] = []
var practice_target: ChalkStroke3D
var practice_notice: Label
var coin_result_seconds := 2.0
var navigation_ready := false
var coin_summary := ""
var cpu_view_yaw := 0.0
var strike_prompt: Label3D
var current_target: ChalkStroke3D
var phase_banner_seconds := 0.0
var phase_banner: Label
var territory_status: Label
var draw_preview: MeshInstance3D
var draw_preview_clock := 0.0
var search_grace_triggered := false
var old_content_scale := Vector2i.ZERO
var content_scale_changed := false
var match_difficulty := 1
var five_second_warned := false
var clock_warning_count := 0
var result_hold_left := 0.0
var result_scene_exit_enabled := true
var cpu_patrol_step := 0
var cpu_inspection_count := 0
var cpu_scan_cooldown := 0.0
var human_mark_index := ChalkSpatialIndex3D.new()
var cpu_mark_index := ChalkSpatialIndex3D.new()
var cpu_stuck_seconds := 0.0
# Explicit unresolved route intent, independent of collision-clipped velocity.
var cpu_route_motion_requested := false
var cpu_route_motion_direction := Vector3.ZERO
var cpu_local_bypass_count := 0
var cpu_local_bypass_waypoint := Vector3.INF
var cpu_local_bypass_retry := 0.0
var cpu_repath_count := 0
var cpu_step_attempts := 0
var cpu_step_successes := 0
var coin_panel: Panel
var coin_face_label: Label
var coin_landed := false
var result_panel: Panel
var result_label: Label
var pause_menu: PanelContainer
var phase_hud: Panel
var phase_hud_label: Label
var phase_progress: ProgressBar
var aiming_reticle: Label
var interaction_hint: Label
var action_panel: Panel
var hud_context := ""
var hud_context_left := 0.0
var hud_last_message := ""
var hud_message_left := 0.0
const HUD_CONTEXT_SECONDS := 4.0
var human_reveal_scan_cooldown := 0.0
var human_follow_path := PackedVector3Array()
var human_follow_index := 0
var human_follow_refresh := 0.0
var cpu_open_cover: RigidBody3D
var cpu_cover_hold_seconds := 0.0
var cpu_roof_visits := 0
var cpu_roof_return_count := 0
var cpu_total_inspections := 0
var cpu_search_cells: Dictionary = {}
var player_input_seconds := 0.0
var match_seed := 0
var cpu_total_roof_visits := 0
var cpu_total_roof_returns := 0
var cpu_roof_anchor: Vector3 = Vector3.INF
var cpu_roof_base: Vector3 = Vector3.INF

func _ready() -> void:
	_apply_match_viewport()
	super._ready()
	var supplied_seed := int(ProjectSettings.get_setting("chalk_gaon/3d_match_seed", -1))
	if supplied_seed >= 0:
		rng.seed = supplied_seed
	else:
		rng.randomize()
	match_seed = rng.seed
	configured_draw_seconds = maxf(0.1, float(ProjectSettings.get_setting("chalk_gaon/solo_drawing_seconds", DRAW_TIME)))
	configured_search_seconds = maxf(0.1, float(ProjectSettings.get_setting("chalk_gaon/solo_search_phase_seconds", SEARCH_TIME)))
	configured_meeting_seconds = maxf(0.1, float(ProjectSettings.get_setting("chalk_gaon/solo_meeting_max_seconds", MEETING_TIME)))
	coin_result_seconds = maxf(0.1, float(ProjectSettings.get_setting("chalk_gaon/solo_coin_result_hold_seconds", 2.0)))
	phase_left = configured_draw_seconds
	cheating_enabled = bool(ProjectSettings.get_setting("chalk_gaon/solo_cheating_enabled", false))
	var difficulty := clampi(GameState.cpu_difficulty, 0, 3)
	match_difficulty = difficulty
	cpu_speed = float(CPU_SEARCH_SPEEDS[difficulty])
	cpu_inspection_radius = ChalkMatchRules.DISCOVERY_DISTANCE_METRES
	cpu_strike_delay = float(CPU_STRIKE_DELAYS[difficulty])
	var count_range: Vector2i = ChalkMatchRules.cpu_target_range(difficulty)
	cpu_target = rng.randi_range(count_range.x, count_range.y)
	cpu_draw_interval = configured_draw_seconds / float(cpu_target)
	drawing_mode = false
	_make_cpu_body()
	_make_touch_controls()
	_make_coin_visual()
	_make_physical_coin()
	_make_result_visual()
	_make_phase_hud()
	_make_strike_prompt()
	_make_pause_menu()
	# Delay ground graph sampling until the physics bodies are registered.
	call_deferred("_begin_navigation")
	draw_controller.stroke_finished.connect(_human_stroke_created)
	draw_controller.draw_rejected.connect(_on_draw_rejected)
	_update_hud()
	_update_player_camera(0.0, true)
	if DisplayServer.get_name() != "headless" or bool(ProjectSettings.get_setting("chalk_gaon/3d_test_onboarding", false)):
		_make_readiness_panel()

func _begin_navigation() -> void:
	cpu_nav.build(get_world_3d().direct_space_state, Territory3D.Zone.CPU, [walker.get_rid(), cpu_body.get_rid()])
	human_nav.build(get_world_3d().direct_space_state, Territory3D.Zone.PLAYER, [walker.get_rid(), cpu_body.get_rid()])
	var ignored: Array[RID] = [walker.get_rid(), cpu_body.get_rid()]
	cpu_multilevel.build(self, get_world_3d().direct_space_state, Territory3D.Zone.CPU, cpu_nav, ignored)
	human_multilevel.build(self, get_world_3d().direct_space_state, Territory3D.Zone.PLAYER, human_nav, ignored)
	navigation_ready = true
	_choose_cpu_destination()

func _make_cpu_body() -> void:
	cpu_body = CharacterBody3D.new()
	cpu_body.name = "GhostOpponent3D"
	cpu_body.position = Vector3(27, 0.85, 0)
	cpu_body.collision_layer = 2
	cpu_body.collision_mask = 3
	cpu_body.floor_snap_length = 0.35
	var collision := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.35
	shape.height = 1.7
	collision.shape = shape
	cpu_body.add_child(collision)
	var avatar := CharacterRig3D.new()
	avatar.name = "CpuAvatar"
	avatar.opponent = true
	cpu_body.add_child(avatar)
	add_child(cpu_body)
	if contact_follow_enabled:
		cpu_step_motor.revalidate_contact(cpu_body)

## Sprint has a separate finger owner, independent of movement/look.
## Capture before GUI dispatch so a second finger can coexist with the
## movement joystick. No emulated keyboard or separate movement motor.
func _clear_mobile_sprint() -> void:
	mobile_sprint_touch=-1
	var button := mobile_buttons.get("SPRINT") as Button
	if is_instance_valid(button):
		button.set_pressed_no_signal(false)

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.index==mobile_sprint_touch and (not event.pressed or event.canceled):
			_clear_mobile_sprint()
			get_viewport().set_input_as_handled()
			return
		if event.index==mobile_move_touch and (not event.pressed or event.canceled):
			mobile_move_touch=-1
			mobile_move=Vector2.ZERO
			get_viewport().set_input_as_handled()
			return
		var sprint := mobile_buttons.get("SPRINT") as Button
		if event.pressed and not event.canceled and mobile_sprint_touch<0 and event.index!=mobile_move_touch and not drawing_mode and not _actions_blocked() and is_instance_valid(sprint) and sprint.is_visible_in_tree() and not sprint.disabled and sprint.get_global_rect().has_point(event.position):
			mobile_sprint_touch=event.index
			sprint.set_pressed_no_signal(true)
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and event.index==mobile_sprint_touch:
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT,NOTIFICATION_APPLICATION_PAUSED,NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		_clear_mobile_sprint()
		mobile_move_touch=-1
		mobile_move=Vector2.ZERO
		mobile_jump=false

func _unhandled_input(event: InputEvent) -> void:
	if waiting_for_ready:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_P or event.keycode == KEY_ESCAPE:
			if phase == "RESULT":
				_return_to_menu()
			else:
				_set_match_paused(not match_paused)
			get_viewport().set_input_as_handled()
			return
		if phase == "RESULT" and event.keycode == KEY_R:
			_restart_match()
			return
		if match_paused or phase == "RESULT" or phase == "COIN_RESULT":
			return
		if practice_active and event.keycode == KEY_ENTER:
			_start_ready_match()
			return
		match event.keycode:
			KEY_H:
				_call_coin(0)
				return
			KEY_T:
				_call_coin(1)
				return
			KEY_F:
				_toggle_drawing()
				return
			KEY_E:
				_request_interact()
				return
			KEY_Q:
				_request_argument()
				return
			KEY_G, KEY_TAB:
				get_viewport().set_input_as_handled()
				return
	if _actions_blocked():
		return
	super._unhandled_input(event)

func _clear_accepted_motion() -> void:
	for body in [walker, cpu_body]:
		if is_instance_valid(body):
			body.set_meta("actual_planar_velocity", Vector3.ZERO)
			# No spatial relocation occurred. Keep the last actual support
			# packet and the authored blend; the real reposition path alone
			# invalidates contact and arms the one-shot reset seed.

func _physics_process(delta: float) -> void:
	if _actions_blocked() or drawing_mode:
		_clear_mobile_sprint()
	if waiting_for_ready or match_paused or phase == "RESULT" or phase == "COIN_RESULT" or phase_banner_seconds > 0.0:
		_clear_accepted_motion()
		return
	# Existing graybox controller moves one controllable human.
	# Disable original debug territory switch; enforce phase gates here.
	super._physics_process(delta)
	if practice_active:
		if is_instance_valid(cpu_body):
			cpu_body.set_meta("actual_planar_velocity", Vector3.ZERO)
		return
	var human_moving := Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_D) or mobile_move.length_squared() > 0.05
	if human_moving or (draw_controller != null and draw_controller.current != null):
		player_input_seconds += delta
	if cpu_body == null or phase == "RESULT":
		return
	var bot_grounded := _cpu_motor_supported()
	if bot_grounded:
		cpu_body.velocity.y = -0.1
	else:
		cpu_body.velocity.y -= 17.5 * delta
	cpu_route_motion_requested=false
	cpu_route_motion_direction=Vector3.ZERO
	cpu_local_bypass_retry=maxf(0.0,cpu_local_bypass_retry-delta)
	if argument_delay > 0.0 and phase == "SEARCHING" and searcher == CPU_ID:
		argument_delay = maxf(0.0, argument_delay - delta)
		cpu_body.velocity.x = 0.0
		cpu_body.velocity.z = 0.0
	else:
		_advance_bot()
	var old_bot_position := cpu_body.global_position
	# Capture command before native collision recovery, for stuck detection.
	var commanded_velocity := Vector3(cpu_body.velocity.x, 0, cpu_body.velocity.z)
	var resolution_start := Time.get_ticks_usec() if contact_motion_profile_enabled else 0
	if contact_follow_enabled:
		cpu_contact_result=cpu_step_motor.advance_contact(cpu_body,delta,false,_cpu_position_allowed)
		cpu_step_attempts+=int(cpu_contact_result["attempted"])
		cpu_step_successes+=int(cpu_contact_result["stepped"])
		if phase == "SEARCHING" and searcher == CPU_ID:
			var grid_cell := Vector2i(floori(cpu_body.global_position.x / 2.0), floori(cpu_body.global_position.z / 2.0))
			cpu_search_cells[grid_cell] = true
	else:
		cpu_body.move_and_slide()
		var slide_allowed := Territory3D.can_enter(CPU_ID, cpu_body.global_position, phase, searcher)
		if not slide_allowed:
			cpu_body.global_position = old_bot_position
			cpu_body.velocity = Vector3.ZERO
		if phase == "SEARCHING" and searcher == CPU_ID:
			var grid_cell := Vector2i(floori(cpu_body.global_position.x / 2.0), floori(cpu_body.global_position.z / 2.0))
			cpu_search_cells[grid_cell] = true
		var moved := cpu_body.global_position - old_bot_position
		var intended_motion := commanded_velocity * delta
		if slide_allowed and bot_grounded and intended_motion.length() > 0.001 and (
				cpu_body.is_on_wall() or Vector2(moved.x, moved.z).length() < intended_motion.length() * 0.75):
			cpu_step_attempts += 1
			if CharacterStep3D.try_step_after_slide(cpu_body, old_bot_position, intended_motion):
				if Territory3D.can_enter(CPU_ID, cpu_body.global_position, phase, searcher):
					cpu_step_successes += 1
				else:
					cpu_body.global_position = old_bot_position
					cpu_body.velocity = Vector3.ZERO
	if contact_motion_profile_enabled:
		cpu_resolution_us=Time.get_ticks_usec()-resolution_start
		cpu_resolution_sequence+=1
	# Derive facing and perception from the accepted physical travel, not the
	# requested route vector before collision/territory resolution.
	var accepted_motion := (cpu_body.global_position - old_bot_position) / maxf(delta, 0.000001)
	var actual_planar := Vector3(accepted_motion.x, 0, accepted_motion.z)
	cpu_body.set_meta("actual_planar_velocity", actual_planar)
	if contact_follow_enabled:
		var avatar := cpu_body.get_node_or_null("CpuAvatar") as CharacterRig3D
		if is_instance_valid(avatar):
			avatar.accept_terrain_motion(cpu_contact_result,accepted_motion,false,delta)
	if actual_planar.length_squared() > 0.08:
		cpu_view_yaw = lerp_angle(cpu_view_yaw, atan2(-actual_planar.x, -actual_planar.z), 1.0 - exp(-10.0 * delta))
	elif phase == "SEARCHING" and searcher == CPU_ID and argument_delay <= 0.0:
		cpu_view_yaw = wrapf(cpu_view_yaw + delta * 1.8, -PI, PI)
	cpu_body.set_meta("view_yaw", cpu_view_yaw)
	if soundscape != null:
		soundscape.movement_step(cpu_body, old_bot_position, bot_grounded, delta, true)
	if cpu_roof_anchor != Vector3.INF and cpu_body.global_position.distance_to(cpu_roof_anchor) < 1.8 and cpu_body.global_position.y > 3.0:
		cpu_roof_visits += 1
		cpu_total_roof_visits += 1
		cpu_roof_anchor = Vector3.INF
	if cpu_roof_base != Vector3.INF and cpu_roof_visits > cpu_roof_return_count and cpu_body.global_position.distance_to(cpu_roof_base) < 1.8 and cpu_body.global_position.y < 1.8:
		cpu_roof_return_count += 1
		cpu_total_roof_returns += 1
		cpu_roof_base = Vector3.INF
	var commanded := Vector2(commanded_velocity.x, commanded_velocity.z).length()
	var blocked := commanded > 1.5 and cpu_body.global_position.distance_to(old_bot_position) < 0.012
	if contact_follow_enabled:
		# A wall clips the velocity to zero every frame. The next acceleration
		# increment can be below 1.5m/s indefinitely despite a live route wish.
		# Track committed forward progress only while a goal is actively sought.
		var progress := (cpu_body.global_position-old_bot_position).dot(cpu_route_motion_direction)
		blocked=cpu_route_motion_requested and progress<.002 and (cpu_body.is_on_wall() or not bool(cpu_contact_result.get("accepted",true)))
	if blocked:
		cpu_stuck_seconds += delta
	else:
		cpu_stuck_seconds = 0.0
	# Resolve a live ground blocker well before the long-stall watchdog.
	# Preserve the current public route's destination and normal motor.
	if contact_follow_enabled and cpu_stuck_seconds>=.25 and cpu_local_bypass_retry<=0.0 and phase=="SEARCHING" and searcher==CPU_ID and cpu_body.global_position.y<=2.1 and cpu_roof_base==Vector3.INF:
		cpu_local_bypass_retry=.5
		var nav := human_nav if Territory3D.zone_of(cpu_body.global_position)==Territory3D.Zone.PLAYER else cpu_nav
		var bypass := nav.find_local_bypass(cpu_body,cpu_path,cpu_route_index,_cpu_position_allowed)
		if not bypass.is_empty():
			cpu_path=bypass["path"]
			cpu_route_index=0
			cpu_local_bypass_waypoint=bypass["waypoint"]
			cpu_local_bypass_count+=1
			cpu_stuck_seconds=0.0
	if cpu_stuck_seconds > 1.25:
		cpu_stuck_seconds = 0.0
		cpu_repath_count += 1
		if contact_follow_enabled and cpu_body.global_position.y>2.1:
			# Never replace an elevated route with a ground-only path. Retain
			# the current itinerary if no validated physical descent exists.
			if cpu_roof_base!=Vector3.INF:
				var levels := human_multilevel if Territory3D.zone_of(cpu_body.global_position)==Territory3D.Zone.PLAYER else cpu_multilevel
				var return_path := levels.route_between(cpu_body.global_position,cpu_roof_base)
				if not return_path.is_empty():
					cpu_path=return_path
					cpu_route_index=0
		else:
			cpu_path.clear()
			cpu_route_index = 0
			if phase == "DRAWING":
				_begin_cpu_relocation()
			else:
				_choose_cpu_destination()

func _process(delta: float) -> void:
	if waiting_for_ready:
		_update_hud()
		return
	if match_paused:
		draw_controller.enabled = false
		_update_hud()
		return
	# Camera follows on the rendered frame while motion remains fixed-tick.
	if phase != "RESULT" and phase != "COIN_RESULT" and phase_banner_seconds <= 0.0:
		_update_player_camera(delta)
	# The match owns action permissions.
	draw_controller.enabled = not _actions_blocked() and camera_rig.view_valid and drawing_mode and (phase == "DRAWING" or (cheating_enabled and phase == "SEARCHING" and searcher == CPU_ID and sneak_uses < 3))
	_update_chalk_carry_states()
	_update_draw_preview(delta)
	_update_physical_coin()
	_update_actor_activity()
	if practice_active:
		_tick_guided_practice()
		hint_feedback_left = maxf(0.0, hint_feedback_left - delta)
		_update_hud(delta)
		return
	if phase == "RESULT":
		result_hold_left -= delta
		_update_hud(delta)
		return
	if phase_banner_seconds > 0.0:
		phase_banner_seconds = maxf(0.0, phase_banner_seconds - delta)
		if phase_transition_tint != null:
			phase_transition_tint.color.a = 0.72 * phase_banner_seconds / maxf(phase_transition_total, 0.001)
			phase_transition_tint.visible = phase_banner_seconds > 0.0
		if phase_banner_seconds <= 0.0 and phase_banner != null:
			phase_banner.hide()
		_update_hud(delta)
		return
	phase_left -= delta
	if phase == "COIN_RESULT":
		if phase_left <= 0.0:
			_advance_phase()
		_update_hud(delta)
		return
	if phase != "MEETING" and phase_left <= 5.0 and not five_second_warned:
		five_second_warned = true
		clock_warning_count += 1
		message = "LAST 5 SECONDS!"
		_play_cue("play_draw_warning")
	if cpu_open_cover != null and is_instance_valid(cpu_open_cover):
		cpu_cover_hold_seconds -= delta
		if cpu_cover_hold_seconds <= 0.0:
			if _can_restore_cover(cpu_open_cover):
				_toggle_cover_body(cpu_open_cover)
				cpu_open_cover = null
			else:
				cpu_cover_hold_seconds = 0.25
	human_strike_delay = maxf(0.0, human_strike_delay - delta)
	hint_feedback_left = maxf(0.0, hint_feedback_left - delta)
	cpu_strike_cooldown = maxf(0.0, cpu_strike_cooldown - delta)
	cpu_scan_cooldown = maxf(0.0, cpu_scan_cooldown - delta)
	human_reveal_scan_cooldown = maxf(0.0, human_reveal_scan_cooldown - delta)
	cpu_idle_time -= delta
	cpu_action_hold = maxf(0.0, cpu_action_hold - delta)
	if phase == "DRAWING":
		_tick_cpu_writing(delta)
	elif phase == "SEARCHING":
		if is_instance_valid(cpu_pending_stroke):
			_tick_cpu_contact(delta)
		if cheating_enabled and searcher == HUMAN_ID and cpu_idle_time <= 0.0:
			_cpu_defender_action()
			cpu_idle_time = 3.5
		if searcher == CPU_ID:
			if argument_delay <= 0.0:
				_cpu_inspect()
		else:
			if human_reveal_scan_cooldown <= 0.0:
				human_reveal_scan_cooldown = 0.12
				_reveal_nearby_cpu_strokes()
			if find_interact_requested:
				_human_strike_visible()
		find_interact_requested = false
		_check_search_completion()
	if phase_left <= 0.0:
		_advance_phase()
	_update_hud(delta)

func _human_stroke_created(stroke: ChalkStroke3D) -> void:
	if practice_active:
		practice_lines.append(stroke)
		if practice_step == 1:
			practice_step = 2
		elif practice_step == 3 and _practice_mark_under_cover(stroke):
			practice_step = 4
		_set_feedback("Practice chalk accepted — follow the next instruction.")
		_play_cue("play_chalk_draw")
		return
	if phase != "DRAWING" and not (cheating_enabled and phase == "SEARCHING" and searcher == CPU_ID and sneak_uses < 3):
		stroke.struck = true
		stroke.visible = false
		return
	stroke.owner_id = HUMAN_ID
	if phase == "SEARCHING":
		if not cheating_enabled or searcher != CPU_ID or sneak_uses >= 3:
			stroke.struck = true
			return
		stroke.is_sneak = true
		sneak_uses += 1
		# A sneak can be noticed only when CPU has unobstructed sight to the action.
		if _sneak_visible_to(stroke, CPU_ID):
			stroke.struck = true
			stroke.visible = false
			_penalize_nearby(stroke, saved_human_lines)
			message = "CPU caught you sneaking — that mark and nearby lines are gone"
	saved_human_lines.append(stroke)
	if not stroke.struck:
		_set_feedback("Chalk accepted — %d marks drawn" % saved_human_lines.size())
	_play_cue("play_chalk_draw")

func _choose_cpu_destination() -> void:
	if cpu_body == null or not cpu_nav.built:
		return
	if phase == "DRAWING" and cpu_draw_site != Vector3.INF:
		if cpu_body.global_position.distance_to(cpu_draw_site) < 1.1:
			cpu_path.clear()
			cpu_route_index = 0
			return
		var draw_route := cpu_nav.find_path_near(cpu_body.global_position, cpu_draw_site)
		if not draw_route.is_empty():
			cpu_path = draw_route
			cpu_route_index = 0
			return
		cpu_draw_site = Vector3.INF
	var destination_zone := Territory3D.Zone.CPU if phase == "DRAWING" or searcher == HUMAN_ID else Territory3D.Zone.PLAYER
	var nav := cpu_nav if destination_zone == Territory3D.Zone.CPU else human_nav
	if phase == "SEARCHING" and searcher == CPU_ID:
		# Public-map patrol sweeps the courtyard before attempting a roof.
		# This avoids spending the whole 30-second search on a distant ramp.
		if not cpu_roof_attempted:
			cpu_roof_attempted = true
			if _assign_physical_roof_route(nav):
				return
		var patrol_points := VillagePlan3D.patrol_points(destination_zone)
		if cpu_patrol_step < patrol_points.size():
			var waypoint: Vector3 = patrol_points[cpu_patrol_step]
			cpu_patrol_step += 1
			var patrol_path := nav.find_path_near(cpu_body.global_position, waypoint)
			if not patrol_path.is_empty():
				cpu_path = patrol_path
				cpu_route_index = 0
				return
	var candidates := PackedVector3Array()
	for i in range(24):
		var x := rng.randf_range(5, 48) * (-1.0 if destination_zone == Territory3D.Zone.PLAYER else 1.0)
		var z := rng.randf_range(-21, 21)
		var point := Vector3(x, 0, z)
		if nav.find_path(point, point).size() > 0:
			candidates.append(point)
	if candidates.is_empty():
		return
	cpu_wander_target = candidates[rng.randi_range(0, candidates.size() - 1)]
	cpu_path = nav.find_path_near(cpu_body.global_position, cpu_wander_target)
	cpu_route_index = 0

func _advance_bot() -> void:
	if phase == "SEARCHING" and cpu_action_hold > 0.0:
		cpu_body.velocity.x = 0.0
		cpu_body.velocity.z = 0.0
		return
	if is_instance_valid(cpu_pending_stroke) or (phase == "DRAWING" and not cpu_draw_travelling):
		cpu_body.velocity.x = 0.0
		cpu_body.velocity.z = 0.0
		return
	if phase == "DRAWING" and cpu_draw_travelling and cpu_route_index >= cpu_path.size():
		cpu_draw_travelling = false
		cpu_body.velocity.x = 0.0
		cpu_body.velocity.z = 0.0
		return
	if phase == "MEETING":
		cpu_body.velocity.x = 0.0
		cpu_body.velocity.z = 0.0
		return
	if phase == "SEARCHING" and searcher == HUMAN_ID and cpu_nav.built:
		bot_follow_refresh -= get_physics_process_delta_time()
		if walker.global_position.distance_to(cpu_body.global_position) <= 3.2 or Territory3D.zone_of(walker.global_position) != Territory3D.Zone.CPU:
			cpu_path.clear()
			cpu_route_index = 0
			cpu_body.velocity.x = 0.0
			cpu_body.velocity.z = 0.0
			return
		if bot_follow_refresh <= 0.0:
			bot_follow_refresh = 0.8
			cpu_path = cpu_multilevel.route_between(cpu_body.global_position, walker.global_position)
			cpu_route_index = 0
	elif cpu_route_index >= cpu_path.size():
		_choose_cpu_destination()
	if cpu_route_index < cpu_path.size():
		var goal := cpu_path[cpu_route_index]
		var horizontal := Vector3(goal.x - cpu_body.global_position.x, 0, goal.z - cpu_body.global_position.z)
		var bypass_goal := contact_follow_enabled and goal==cpu_local_bypass_waypoint
		var tolerance := .18 if bypass_goal else .65
		if horizontal.length() < tolerance and absf(cpu_body.global_position.y - goal.y) < 1.3:
			if bypass_goal:
				cpu_local_bypass_waypoint=Vector3.INF
			cpu_route_index += 1
		else:
			var direction := horizontal.normalized()
			cpu_route_motion_requested=true
			cpu_route_motion_direction=direction
			var flat := VillageLocomotion3D.horizontal_velocity(cpu_body.velocity, direction * cpu_speed, _cpu_motor_supported(), get_physics_process_delta_time())
			cpu_body.velocity.x = flat.x
			cpu_body.velocity.z = flat.z
	else:
		cpu_body.velocity.x = 0.0
		cpu_body.velocity.z = 0.0

func _attempt_cpu_draw() -> bool:
	# A successful call reserves a physical writing action, NOT a score.
	# Each subsequent frame lays another checked part of the actual line.
	if phase != "DRAWING" or drawn_cpu_count >= cpu_target or not cpu_nav.built or cpu_draw_travelling or is_instance_valid(cpu_pending_stroke):
		return false
	if not _cpu_motor_supported() or Vector2(cpu_body.velocity.x, cpu_body.velocity.z).length() > CharacterRig3D.MOVING_SPEED:
		return false
	cpu_draw_attempts += 1
	if cpu_contact_patch.is_empty():
		cpu_contact_patch = _make_cpu_contact_patch()
	while not cpu_contact_patch.is_empty():
		var candidate: Dictionary = cpu_contact_patch.pop_front()
		if _start_cpu_contact_stroke(candidate):
			return true
	cpu_draw_failures += 1
	_begin_cpu_relocation()
	return false

## Real stationary clusters of parallel short chalk lines. Adjacent lines
## use the same local writing area; no access to the opponent's chalk registry.
func _make_cpu_contact_patch() -> Array[Dictionary]:
	var best: Array[Dictionary] = []
	var wall_best: Array[Dictionary] = []
	var floor_best: Array[Dictionary] = []
	var origin := cpu_body.global_position
	var offset := rng.randf_range(-PI, PI)
	for azimuth in range(8):
		var angle := offset + float(azimuth) * TAU / 8.0
		var forward := Vector3(sin(angle), 0.0, cos(angle))
		var right := forward.cross(Vector3.UP).normalized()
		var floor_patch: Array[Dictionary] = []
		var wall_patch: Array[Dictionary] = []
		for row in range(3):
			for column in range(6):
				var side := (float(column) - 2.5) * 0.115
				var depth := 0.14 + float(row) * 0.18
				var foot := origin + forward * depth + right * side
				var finish := foot + forward * 0.12
				var first := _cpu_surface_ray(foot + Vector3.UP * 0.50, foot + Vector3.DOWN * 1.20)
				var second := _cpu_surface_ray(finish + Vector3.UP * 0.50, finish + Vector3.DOWN * 1.20)
				var floor_line := _validated_cpu_pair(first, second)
				if not floor_line.is_empty():
					floor_patch.append(floor_line)
				var wall_start := origin + right * side + Vector3.UP * (-0.26 + float(row) * 0.24)
				var wall_end := wall_start + Vector3.UP * 0.12
				first = _cpu_surface_ray(wall_start, wall_start + forward * 0.74)
				second = _cpu_surface_ray(wall_end, wall_end + forward * 0.74)
				var wall_line := _validated_cpu_pair(first, second)
				if not wall_line.is_empty():
					wall_patch.append(wall_line)
		if floor_patch.size() > floor_best.size():
			floor_best = floor_patch
		if wall_patch.size() > wall_best.size():
			wall_best = wall_patch
		# Prefer a productive wall when physically accessible; otherwise the
		# floor remains a real surface. All proposals are checked again at use.
		if wall_best.size() >= 15:
			return wall_best
		if floor_best.size() >= 18 and azimuth >= 2:
			break
	best = wall_best if wall_best.size() >= 12 else floor_best
	return best

func _cpu_surface_ray(from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.exclude = [cpu_body.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query)

func _validated_cpu_pair(first: Dictionary, second: Dictionary) -> Dictionary:
	if first.is_empty() or second.is_empty() or first.get("collider") != second.get("collider"):
		return {}
	var surface := first.get("collider") as CollisionObject3D
	if surface == null or not surface.is_in_group("graybox_surfaces"):
		return {}
	var point: Vector3 = first["position"]
	var end: Vector3 = second["position"]
	var normal: Vector3 = first["normal"]
	var end_normal: Vector3 = second["normal"]
	if point.distance_to(end) < 0.10 or point.distance_to(end) > 0.22 or normal.dot(end_normal) < 0.96:
		return {}
	var physics := get_world_3d().direct_space_state
	if not DrawController3D.chalk_contact_reject_reason(first, CPU_ID, cpu_body, ChalkMatchRules.DRAW_REACH_METRES, physics).is_empty() or not DrawController3D.chalk_contact_reject_reason(second, CPU_ID, cpu_body, ChalkMatchRules.DRAW_REACH_METRES, physics).is_empty():
		return {}
	for prior in cpu_recent_positions:
		if prior.distance_to(point) < 0.105:
			return {}
	return {"surface": surface, "start": surface.to_local(point), "end": surface.to_local(end), "normal": (surface.global_basis.inverse() * normal).normalized()}

func _start_cpu_contact_stroke(candidate: Dictionary, sneak: bool = false) -> bool:
	var surface := candidate.get("surface") as CollisionObject3D
	if not is_instance_valid(surface):
		return false
	var point := surface.to_global(candidate["start"])
	var end := surface.to_global(candidate["end"])
	var normal := (surface.global_basis * (candidate["normal"] as Vector3)).normalized()
	var physics := get_world_3d().direct_space_state
	for sample in [point, end]:
		if not DrawController3D.chalk_contact_reject_reason({"collider": surface, "position": sample}, CPU_ID, cpu_body, ChalkMatchRules.DRAW_REACH_METRES, physics).is_empty():
			return false
	var stroke := ChalkStroke3D.new()
	stroke.stroke_id = (20000 + cpu_sneak_uses) if sneak else (10000 + drawn_cpu_count)
	stroke.owner_id = CPU_ID
	stroke.is_sneak = sneak
	stroke.surface_id = str(surface.get_path())
	surface.add_child(stroke)
	stroke.hide()
	cpu_pending_stroke = stroke
	cpu_pending_contact = candidate
	cpu_contact_sneak = sneak
	cpu_contact_progress = 0.0
	cpu_contact_last_sample = point
	# No late-game catch-up acceleration. The contact phase takes a fixed share
	# of the selected difficulty cadence regardless of remaining quota/time.
	cpu_contact_duration = clampf(_cpu_mark_cycle() * 0.50, 0.12, 0.25)
	var rig := _chalk_rig(CPU_ID)
	var adjacent := is_instance_valid(rig) and rig.writing_state == "hover" and rig.contact_point.distance_to(point) <= CharacterRig3D.NEARBY_GAP
	cpu_contact_prepare = 0.025 if adjacent else 0.16
	cpu_contact_initial_prepare = cpu_contact_prepare
	if is_instance_valid(rig):
		rig.prepare_chalk_contact(point, normal)
	cpu_body.velocity.x = 0.0
	cpu_body.velocity.z = 0.0
	return true

func _cpu_mark_cycle() -> float:
	return maxf(cpu_draw_interval, float(CPU_MIN_MARK_CYCLES[match_difficulty]))

func _tick_cpu_writing(delta: float) -> void:
	if is_instance_valid(cpu_pending_stroke):
		_tick_cpu_contact(delta)
		return
	if cpu_draw_travelling or drawn_cpu_count >= cpu_target:
		return
	cpu_contact_rest = maxf(0.0, cpu_contact_rest - delta)
	if cpu_contact_rest > 0.0:
		return
	_attempt_cpu_draw()

func _tick_cpu_contact(delta: float) -> void:
	if not is_instance_valid(cpu_pending_stroke):
		return
	var surface := cpu_pending_contact.get("surface") as CollisionObject3D
	if not is_instance_valid(surface):
		_cancel_cpu_contact()
		return
	var normal := (surface.global_basis * (cpu_pending_contact["normal"] as Vector3)).normalized()
	var start := surface.to_global(cpu_pending_contact["start"])
	var end := surface.to_global(cpu_pending_contact["end"])
	var rig := _chalk_rig(CPU_ID)
	if cpu_contact_prepare > 0.0:
		cpu_contact_prepare -= delta
		if is_instance_valid(rig):
			rig.prepare_chalk_contact(start, normal)
		return
	var progress := minf(1.0, cpu_contact_progress + delta / cpu_contact_duration)
	var desired := start.lerp(end, progress)
	# Validate the actual sample against the surface again; a moving cover or
	# obstruction can invalidate a previously reserved stroke.
	var sample := _cpu_surface_ray(desired + normal * 0.10, desired - normal * 0.10)
	if sample.is_empty() or sample.get("collider") != surface or not DrawController3D.chalk_contact_reject_reason(sample, CPU_ID, cpu_body, ChalkMatchRules.DRAW_REACH_METRES, get_world_3d().direct_space_state).is_empty():
		_cancel_cpu_contact()
		cpu_contact_patch.clear()
		if phase == "DRAWING":
			_begin_cpu_relocation()
		return
	if cpu_pending_stroke.local_points.is_empty():
		cpu_pending_stroke.add_surface_point(start, normal, false)
	var point: Vector3 = sample["position"]
	cpu_pending_stroke.add_surface_point(point, sample["normal"], false)
	cpu_pending_stroke.rebuild_mesh()
	cpu_contact_last_sample = point
	cpu_contact_progress = progress
	if is_instance_valid(rig):
		rig.set_chalk_contact(point, sample["normal"])
	if progress < 1.0:
		return
	var completed := cpu_pending_stroke
	cpu_pending_stroke = null
	cpu_pending_contact.clear()
	if is_instance_valid(rig):
		rig.end_chalk_contact()
	if completed.local_points.size() < 2:
		completed.queue_free()
		return
	cpu_lines.append(completed)
	cpu_recent_positions.append(start)
	if cpu_contact_sneak:
		cpu_sneak_uses += 1
		if _sneak_visible_to(completed, HUMAN_ID):
			completed.struck = true
			completed.hide()
			_penalize_nearby(completed, cpu_lines)
			message = "You spotted CPU sneaking; nearby marks penalized"
	else:
		drawn_cpu_count += 1
		if drawn_cpu_count % 6 == 0:
			_play_cue("play_chalk_draw", start, true)
	cpu_contact_sneak = false
	# Leave a genuine lift/recovery interval, even when the target is behind.
	cpu_contact_rest = maxf(0.035, _cpu_mark_cycle() - cpu_contact_duration - cpu_contact_initial_prepare)
	cpu_consecutive_draw_failures = 0
	# Leave each completed patch to physically find another location.
	if phase == "DRAWING" and cpu_contact_patch.is_empty() and drawn_cpu_count < cpu_target:
		_begin_cpu_relocation()

func _cancel_cpu_contact() -> void:
	if is_instance_valid(cpu_pending_stroke):
		cpu_pending_stroke.queue_free()
		cpu_contact_cancellations += 1
	cpu_pending_stroke = null
	cpu_pending_contact.clear()
	cpu_contact_progress = 0.0
	cpu_contact_prepare = 0.0
	cpu_contact_sneak = false
	var rig := _chalk_rig(CPU_ID)
	if is_instance_valid(rig):
		rig.cancel_writing()

func _begin_cpu_relocation() -> void:
	cpu_contact_patch.clear()
	var rig := _chalk_rig(CPU_ID)
	if is_instance_valid(rig):
		rig.cancel_writing()
	cpu_draw_travelling = false
	cpu_path.clear()
	cpu_route_index = 0
	var origin := cpu_body.global_position
	var start_angle := rng.randf_range(-PI, PI)
	# Short public navigation routes keep travel visible without making
	# Nightmare's quota depend on crossing the whole village each time.
	for i in range(16):
		var angle := start_angle + float(i) * TAU / 16.0
		var distance := 1.8 if i < 8 else 2.8
		var target := origin + Vector3(cos(angle), 0.0, sin(angle)) * distance
		if Territory3D.zone_of(target) != Territory3D.Zone.CPU:
			continue
		var route := cpu_nav.find_path_near(origin, target, 1)
		if route.size() < 2:
			continue
		var destination := route[route.size() - 1]
		if Vector2(destination.x - origin.x, destination.z - origin.z).length() < 1.2:
			continue
		cpu_path = route
		cpu_route_index = 0
		cpu_draw_travelling = true
		cpu_contact_relocations += 1
		cpu_draw_site_replans += 1
		return
	cpu_contact_rest = 0.10

func _plan_cpu_draw_site() -> void:
	cpu_draw_site_replan_timer = 1.2
	cpu_draw_site = Vector3.INF
	var best := PackedVector3Array()
	# Bounded expensive physics probes for mobile CPUs.
	for i in range(6):
		var proposed := Vector3(rng.randf_range(6.0, 48.0), 0.85, rng.randf_range(-20.0, 20.0))
		var route := cpu_nav.find_path_near(cpu_body.global_position, proposed)
		if route.is_empty():
			continue
		var destination := route[route.size() - 1]
		var sites := CpuSurfacePlanner3D.collect_candidates(get_world_3d(), CPU_ID, destination, 2.7)
		if sites.is_empty():
			continue
		best = route
		break
	if not best.is_empty():
		cpu_draw_site = best[best.size() - 1]
		cpu_path = best
		cpu_route_index = 0
		cpu_draw_site_replans += 1

func _cpu_view_direction() -> Vector3:
	return Vector3(-sin(cpu_view_yaw), -0.5, -cos(cpu_view_yaw)).normalized()

func _sneak_visible_to(stroke: ChalkStroke3D, viewer: int) -> bool:
	# Both parties share eye height, distance, field of view and real occlusion.
	var actor := walker if viewer == HUMAN_ID else cpu_body
	var view := -camera.global_basis.z if viewer == HUMAN_ID else _cpu_view_direction()
	var eye := actor.global_position + Vector3.UP * ChalkMatchRules.EYE_OFFSET_METRES
	return stroke.visible_to_eye(eye, get_world_3d().direct_space_state, ChalkMatchRules.DISCOVERY_DISTANCE_METRES, actor.get_rid(), view, ChalkMatchRules.VIEW_MIN_DOT)

func _cpu_inspect() -> void:
	if phase != "SEARCHING" or searcher != CPU_ID or argument_delay > 0.0:
		return
	if cpu_strike_cooldown > 0.0 or cpu_scan_cooldown > 0.0 or cpu_action_hold > 0.0:
		return
	cpu_scan_cooldown = 0.15
	_inspect_nearby_public_cover()
	# Opening cover is a distinct physical action, not an instant strike.
	if cpu_action_hold > 0.0:
		return
	var eye := cpu_body.global_position + Vector3.UP * ChalkMatchRules.EYE_OFFSET_METRES
	var target := ChalkStroke3D.select_visible_target(human_mark_index.nearby(saved_human_lines, eye, cpu_inspection_radius), CPU_ID, phase, eye, get_world_3d().direct_space_state, _cpu_view_direction(), cpu_body.get_rid(), cpu_inspection_radius)
	if target.is_empty():
		return
	var stroke := target["stroke"] as ChalkStroke3D
	stroke.struck = true
	stroke.discovered = true
	stroke.hide()
	message = "CPU struck one of your lines"
	_actor_pose(CPU_ID, "strike")
	cpu_action_hold = 0.20
	var robot := _chalk_rig(CPU_ID)
	if is_instance_valid(robot):
		robot.focus_on(target["point"], 0.35)
	cpu_inspection_count += 1
	cpu_total_inspections += 1
	_play_cue("play_line_strike", target["point"], true)
	cpu_strike_cooldown = cpu_strike_delay

func _human_strike_visible() -> void:
	if phase != "SEARCHING" or searcher != HUMAN_ID:
		return
	if human_strike_delay > 0.0:
		_set_feedback("CPU distracted you: wait before striking")
		return
	var target := _find_human_strike_target(cpu_mark_index.nearby(cpu_lines, walker.global_position + Vector3.UP * ChalkMatchRules.EYE_OFFSET_METRES, ChalkMatchRules.DISCOVERY_DISTANCE_METRES))
	if target.is_empty():
		_set_feedback("Aim at nearby visible chalk, then strike")
		return
	var stroke := target["stroke"] as ChalkStroke3D
	stroke.struck = true
	stroke.discovered = true
	stroke.hide()
	current_target = null
	strike_prompt.hide()
	message = "You struck a CPU chalk line"
	_set_feedback(message)
	_actor_pose(HUMAN_ID, "strike")
	var human := _chalk_rig(HUMAN_ID)
	if is_instance_valid(human):
		human.focus_on(target["point"], 0.35)
	_play_cue("play_line_strike", target["point"], true)

func _advance_phase() -> void:
	if phase == "RESULT" or practice_active or waiting_for_ready:
		return
	_cancel_cpu_contact()
	cpu_contact_patch.clear()
	cpu_draw_travelling = false
	phase_banner_seconds = 0.0
	cpu_action_hold = 0.0
	if phase_transition_tint != null:
		phase_transition_tint.hide()
	if phase_banner != null:
		phase_banner.hide()
	_reset_match_input()
	five_second_warned = false
	drawing_mode = false
	_set_game_cursor()
	if phase == "DRAWING":
		phase = "MEETING"
		coin_call = -1
		coin_face = -1
		coin_panel.show()
		coin_landed=false
		coin_panel.scale=Vector2.ONE
		coin_face_label.text = "CALL\nHEADS / TAILS"
		phase_left = configured_meeting_seconds
		walker.global_position = Vector3(-2, 0.85, 0)
		cpu_body.global_position = Vector3(2, 0.85, 0)
		_revalidate_contact_after_reposition()
		walker.velocity = Vector3.ZERO
		cpu_body.velocity = Vector3.ZERO
		yaw = -PI / 2.0
		_update_player_camera(0.0, true)
		_restore_open_cover()
		message = "Meeting — choose heads or tails"
		_show_phase_banner("MEET AT THE ALLEY", configured_meeting_seconds)
		_actor_pose(HUMAN_ID, "coin")
		_actor_pose(CPU_ID, "coin")
		_play_cue("play_coin_flip")
	elif phase == "MEETING":
		var automatic := coin_call < 0
		if automatic:
			coin_call = rng.randi_range(0, 1)
		coin_face = rng.randi_range(0, 1)
		first_searcher = ChalkMatchRules.first_searcher(coin_face, coin_call)
		coin_summary = "%s: %s | Toss: %s | %s searches first" % ["Auto-call" if automatic else "Your call", "HEADS" if coin_call == 0 else "TAILS", "HEADS" if coin_face == 0 else "TAILS", "You" if first_searcher == HUMAN_ID else "CPU"]
		message = "Coin in flight — wait for landing"
		phase = "COIN_RESULT"
		phase_left = coin_result_seconds
		_play_cue("play_coin_clink")
		_animate_coin_flip()
		_actor_pose(HUMAN_ID, "coin")
		_actor_pose(CPU_ID, "coin")
	elif phase == "COIN_RESULT":
		coin_panel.hide()
		if physical_coin != null:
			physical_coin.hide()
		search_number = 1
		_begin_search(first_searcher)
		message = coin_summary + " — Search 1"
	elif phase == "SEARCHING" and search_number == 1:
		search_number = 2
		_begin_search(ChalkMatchRules.searcher_for_phase(first_searcher, 2))
	elif phase == "SEARCHING":
		_finish_match()

func _begin_search(who: int) -> void:
	five_second_warned = false
	phase = "SEARCHING"
	_restore_open_cover()
	checked_public_covers.clear()
	cpu_open_cover = null
	cpu_cover_hold_seconds = 0.0
	cpu_roof_attempted = false
	cpu_roof_anchor = Vector3.INF
	cpu_roof_base = Vector3.INF
	cpu_roof_visits = 0
	cpu_roof_return_count = 0
	human_follow_path.clear()
	human_follow_index = 0
	human_follow_refresh = 0.0
	cpu_patrol_step = 0
	cpu_inspection_count = 0
	cpu_strike_cooldown = 0.0
	cpu_scan_cooldown = 0.0
	cpu_stuck_seconds = 0.0
	cpu_local_bypass_waypoint=Vector3.INF
	cpu_local_bypass_retry=0.0
	phase_left = configured_search_seconds
	human_idle_seconds = 0.0
	bot_follow_refresh = 0.0
	searcher = who
	search_grace_triggered = false
	argument_delay = 0.0
	human_strike_delay = 0.0
	cpu_path.clear()
	cpu_route_index = 0
	if who == HUMAN_ID:
		walker.global_position = Vector3(3.5, 0.85, 0)
		cpu_body.global_position = Vector3(27, 0.85, 0)
	else:
		walker.global_position = Vector3(-27, 0.85, 0)
		cpu_body.global_position = Vector3(-3.5, 0.85, 0)
	_revalidate_contact_after_reposition()
	walker.velocity = Vector3.ZERO
	cpu_body.velocity = Vector3.ZERO
	yaw = -PI / 2.0 if who == HUMAN_ID else PI / 2.0
	_update_player_camera(0.0, true)
	_choose_cpu_destination()
	cpu_idle_time = 2.0
	message = "Search %d: %s" % [search_number, "your turn to search" if who == HUMAN_ID else "CPU searches"]
	_show_phase_banner("SEARCH %d OF 2 — %s" % [search_number, "YOUR TURN" if who == HUMAN_ID else "DEFEND YOUR MARKS"], configured_search_seconds)

func _finish_match() -> void:
	if phase == "RESULT":
		return
	_cancel_cpu_contact()
	cpu_contact_patch.clear()
	cpu_draw_travelling = false
	phase = "RESULT"
	_update_chalk_carry_states()
	result_hold_left = maxf(3.0, float(ProjectSettings.get_setting("chalk_gaon/solo_winner_hold_seconds", 3.0)))
	drawing_mode = false
	if draw_controller != null:
		draw_controller.enabled = false
	if cpu_body != null:
		cpu_body.velocity = Vector3.ZERO
	if walker != null:
		walker.velocity = Vector3.ZERO
	phase_left = 0.0
	var player_survivors := 0
	var bot_survivors := 0
	for stroke in saved_human_lines:
		if is_instance_valid(stroke) and not stroke.struck:
			player_survivors += 1
	for stroke in cpu_lines:
		if is_instance_valid(stroke) and not stroke.struck:
			bot_survivors += 1
	var winner := ChalkMatchRules.winner_label(player_survivors, bot_survivors)
	result = "%s | Human %d : CPU %d" % [winner, player_survivors, bot_survivors]
	message = result
	if player_survivors != bot_survivors:
		_actor_pose(HUMAN_ID, "win" if player_survivors > bot_survivors else "lose")
		_actor_pose(CPU_ID, "win" if bot_survivors > player_survivors else "lose")
	_show_result_visual()
	_save_round_result()
	if performance_qa != null and performance_qa.enabled:
		performance_qa.export_report()

func _update_hud(delta: float = 0.0) -> void:
	if info == null:
		return
	var status := ("PRACTICE — UNTIMED" if practice_active else ("SEARCH %d/2 — %s" % [search_number, "YOU SEARCH" if searcher == HUMAN_ID else "YOU DEFEND"] if phase == "SEARCHING" else phase.replace("_", " "))) + (" • PAUSED" if match_paused else "")
	var clock := "%02d:%02d" % [floori(maxf(0.0, phase_left) / 60.0), int(maxf(0.0, phase_left)) % 60]
	if phase_hud_label != null:
		phase_hud_label.text = "%s  •  %s\nYOU %d   |   CPU %d" % [status, "NO TIMER" if practice_active else clock, _count_survivors(saved_human_lines), _count_survivors(cpu_lines)]
	if phase_progress != null:
		var phase_duration := configured_draw_seconds if phase == "DRAWING" else configured_meeting_seconds if phase == "MEETING" else coin_result_seconds if phase == "COIN_RESULT" else configured_search_seconds
		phase_progress.value = clampf(phase_left / maxf(phase_duration, 0.01) * 100.0, 0.0, 100.0)
	if aiming_reticle != null:
		aiming_reticle.visible = phase == "DRAWING" or phase == "SEARCHING"
		aiming_reticle.text = "◎" if drawing_mode else "+" 
	var active := not waiting_for_ready and not match_paused and phase != "RESULT"
	if phase_hud != null:
		phase_hud.visible = active
	if territory_status != null:
		territory_status.visible = active and phase in ["DRAWING", "SEARCHING"]
	if aiming_reticle != null:
		aiming_reticle.visible = aiming_reticle.visible and active and phase_banner_seconds <= 0.0
	if interaction_hint != null:
		# One transient notification channel. Essential choices remain available.
		var context := "%s/%s/%s/%s" % [phase, searcher, drawing_mode, practice_active]
		var changed := context != hud_context
		hud_context_left = maxf(0.0, hud_context_left - delta)
		hud_message_left = maxf(0.0, hud_message_left - delta)
		if changed:
			hud_context = context
			hud_context_left = HUD_CONTEXT_SECONDS
			hud_message_left = 0.0
			hint_feedback_left = 0.0
		if message != hud_last_message:
			hud_last_message = message
			if not changed:
				hud_message_left = HINT_FEEDBACK_SECONDS
		var rejecting := hint_feedback_left > 0.0 and not hint_feedback.is_empty()
		var essential := practice_active or phase == "MEETING" or phase == "COIN_RESULT" or (phase == "SEARCHING" and searcher == HUMAN_ID and is_instance_valid(current_target))
		interaction_hint.text = hint_feedback if rejecting else (message if hud_message_left > 0.0 and not essential else _phase_hint())
		interaction_hint.add_theme_color_override("font_color", Color(1.0, 0.72, 0.55) if rejecting else Color(0.96, 0.90, 0.75))
		action_panel.visible = active and phase_banner_seconds <= 0.0 and not interaction_hint.text.is_empty() and (rejecting or essential or hud_context_left > 0.0 or hud_message_left > 0.0)
	_update_mobile_buttons()
	info.text = message
	info.hide()
	if territory_status != null:
		var zone := Territory3D.zone_of(walker.global_position)
		var territory := "YOUR HALF" if zone == Territory3D.Zone.PLAYER else "CPU HALF" if zone == Territory3D.Zone.CPU else "CENTRAL ALLEY"
		territory_status.text = "%s  |  %s  |  %s" % [territory, ["EASY", "NORMAL", "HARD", "NIGHTMARE"][match_difficulty], "CHALK MODE" if drawing_mode else "MOVE / LOOK"]
	if practice_notice != null:
		practice_notice.visible = practice_active

## One hint line per phase, naming only the controls that actually act now.
func _phase_hint() -> String:
	if practice_active:
		return _practice_instruction()
	if phase == "COIN_RESULT":
		return coin_summary if coin_landed else "COIN IN FLIGHT — WAIT FOR LANDING"
	if phase == "RESULT":
		return "R: PLAY AGAIN  •  P: MENU"
	if phase == "MEETING":
		return "H: HEADS  •  T: TAILS  —  CALL THE COIN"
	if phase == "DRAWING":
		if drawing_mode:
			return "CHALK MODE — STOP CLOSE TO SURFACE • DRAG • DRAW TO WALK" if _uses_touch_controls() else "CHALK MODE ON — LEFT DRAG ON NEARBY SURFACE  •  WASD: RELOCATE"
		return "DRAW: CHALK MODE • DRAG TO WALK / LOOK" if _uses_touch_controls() else "F: CHALK MODE  •  WASD: WALK  •  MOUSE: LOOK  •  ESC: PAUSE"
	if phase == "SEARCHING":
		if searcher == HUMAN_ID:
			return "E: STRIKE TARGETED CHALK / FIND" if is_instance_valid(current_target) else "E: STRIKE / INSPECT COVER  •  AIM AND WALK CLOSE"
		return "CPU PAUSED %.1fs" % argument_delay if argument_delay > 0.0 else "Q: INTERRUPT CPU FOR 3s (ONCE)  •  FOLLOW THE CPU"
	return ""

## Short-lived explanation of why the last draw or strike attempt was refused.
func _set_feedback(text: String) -> void:
	message = text
	hint_feedback = text
	hint_feedback_left = HINT_FEEDBACK_SECONDS

func _on_draw_rejected(reason: String) -> void:
	_set_feedback(reason)

## Touch buttons stay on screen for a stable layout but dim out when they cannot act.
func _update_mobile_buttons() -> void:
	if mobile_buttons.is_empty():
		return
	var can_draw_now := phase == "DRAWING" or (cheating_enabled and phase == "SEARCHING" and searcher == CPU_ID and sneak_uses < 3)
	var states := {
		"PAUSE": not waiting_for_ready and not match_paused and phase!="RESULT",
		"JUMP": not _actions_blocked(),
		"SPRINT": not drawing_mode and not _actions_blocked(),
		"CROUCH": not _actions_blocked(),
		"SAVE QA": not waiting_for_ready and not match_paused,
		"SNAP": not waiting_for_ready and not match_paused,
		"DRAW": can_draw_now,
		"FIND": phase == "DRAWING" or (phase == "SEARCHING" and searcher == HUMAN_ID),
		"HEADS": phase == "MEETING" or (practice_active and practice_step == 6),
		"TAILS": phase == "MEETING" or (practice_active and practice_step == 6),
		"ARGUE": phase == "SEARCHING" and searcher == CPU_ID and argument_uses < 1,
	}
	for caption in states:
		var button: Button = mobile_buttons.get(caption)
		if button == null or not is_instance_valid(button):
			continue
		var debug_or_pause: bool = caption in ["PAUSE","SAVE QA","SNAP"]
		var live := bool(states[caption]) and (debug_or_pause or not _actions_blocked())
		button.disabled = not live
		button.visible = live
		if caption=="SPRINT" and not live:
			_clear_mobile_sprint()

func _push_nearby_crate() -> void:
	var origin := walker.global_position + Vector3(0, 1.0, 0)
	var direction := -camera.global_transform.basis.z
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * 3.0)
	query.exclude = [walker.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return
	var body := hit.get("collider") as RigidBody3D
	if body == null or not body.is_in_group("future_movable_props"):
		return
	if body.global_position.distance_to(walker.global_position) > 3.2:
		return
	body.apply_central_impulse(Vector3(direction.x, 0, direction.z).normalized() * 22.0)
	message = "You moved the cover"

func _cpu_defender_action() -> void:
	if searcher != HUMAN_ID or phase != "SEARCHING" or is_instance_valid(cpu_pending_stroke):
		return
	if cpu_argue_uses < 1 and cpu_sneak_uses > 0:
		cpu_argue_uses += 1
		human_strike_delay = 3.0
		message = "CPU argued back — your strike is delayed"
		return
	if cpu_sneak_uses >= 3 or Vector2(cpu_body.velocity.x, cpu_body.velocity.z).length() > CharacterRig3D.MOVING_SPEED:
		return
	for candidate in _make_cpu_contact_patch():
		if _start_cpu_contact_stroke(candidate, true):
			return

func _penalize_nearby(caught: ChalkStroke3D, owned_lines: Array[ChalkStroke3D]) -> void:
	if caught.local_points.is_empty():
		return
	var location := caught.to_global(caught.local_points[0])
	var penalties := 0
	for candidate in owned_lines:
		if candidate == caught or not is_instance_valid(candidate) or candidate.struck or candidate.local_points.is_empty():
			continue
		if candidate.to_global(candidate.local_points[0]).distance_to(location) < 5.0:
			candidate.struck = true
			candidate.visible = false
			penalties += 1
			if penalties >= 2:
				break

func _reveal_nearby_cpu_strokes() -> void:
	if phase != "SEARCHING" or searcher != HUMAN_ID:
		return
	if not camera_rig.view_valid:
		current_target=null
		strike_prompt.hide()
		return
	var eye := walker.global_position + Vector3.UP * ChalkMatchRules.EYE_OFFSET_METRES
	var view := -camera.global_transform.basis.z
	for stroke in cpu_mark_index.nearby(cpu_lines, eye, ChalkMatchRules.DISCOVERY_DISTANCE_METRES):
		if not is_instance_valid(stroke) or stroke.struck or stroke.discovered:
			continue
		if stroke.visible_to_eye(eye, get_world_3d().direct_space_state, ChalkMatchRules.DISCOVERY_DISTANCE_METRES, walker.get_rid(), view):
			stroke.discovered = true
			stroke.visible = true
			message = "Chalk spotted — aim and strike"
	var target := _find_human_strike_target(cpu_mark_index.nearby(cpu_lines, walker.global_position + Vector3.UP * ChalkMatchRules.EYE_OFFSET_METRES, ChalkMatchRules.DISCOVERY_DISTANCE_METRES))
	current_target = target.get("stroke") as ChalkStroke3D
	strike_prompt.visible = is_instance_valid(current_target)
	if strike_prompt.visible:
		strike_prompt.global_position = (target["point"] as Vector3) + Vector3.UP * 0.18

func _make_touch_controls(force_for_qa: bool = false) -> void:
	if not mobile_buttons.is_empty() or (not force_for_qa and not _uses_touch_controls()):
		return
	var overlay := CanvasLayer.new()
	overlay.name = "Mobile3DControls"
	add_child(overlay)
	var field := Control.new()
	field.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	field.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(field)
	mobile_buttons["PAUSE"] = _mobile_button(field, "PAUSE", -105, -325, func() -> void:
		_set_match_paused(not match_paused))
	if performance_qa != null and performance_qa.enabled:
		mobile_buttons["SAVE QA"] = _mobile_button(field, "SAVE QA", -215, -325, func() -> void:
			performance_qa.export_report())
		mobile_buttons["SNAP"] = _mobile_button(field, "SNAP", -325, -325, func() -> void:
			get_viewport().get_texture().get_image().save_png("user://chalk_gaon_3d_qa_screenshot.png"))
	mobile_buttons["JUMP"] = _mobile_button(field, "JUMP", -105, -245, func() -> void:
		if _actions_blocked():
			return
		mobile_jump = true
		await get_tree().create_timer(0.22).timeout
		mobile_jump = false)
	mobile_buttons["CROUCH"] = _mobile_button(field, "CROUCH", -215, -245, func() -> void:
		if not _actions_blocked():
			_toggle_crouch())
	var sprint := _mobile_button(field, "SPRINT", -325, -245, func() -> void: pass)
	sprint.toggle_mode=true
	sprint.focus_mode=Control.FOCUS_NONE
	# Native screen touch is authoritative; mouse emulation must not latch
	# the button independently of its owned touch ID.
	sprint.mouse_filter=Control.MOUSE_FILTER_IGNORE
	mobile_buttons["SPRINT"]=sprint
	mobile_buttons["DRAW"] = _mobile_button(field, "DRAW", -105, -165, _toggle_drawing)
	mobile_buttons["FIND"] = _mobile_button(field, "FIND", -215, -165, _request_interact)
	mobile_buttons["ARGUE"] = _mobile_button(field, "ARGUE", -105, -85, _request_argument)
	mobile_buttons["HEADS"] = _mobile_button(field, "HEADS", -325, -85, _call_coin.bind(0))
	mobile_buttons["TAILS"] = _mobile_button(field, "TAILS", -215, -85, _call_coin.bind(1))

func _mobile_button(root: Control, caption: String, right_offset: float, bottom_offset: float, action: Callable) -> Button:
	var control := Button.new()
	control.text = caption
	control.custom_minimum_size = Vector2(94, 58)
	control.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	var window_size := DisplayServer.window_get_size()
	var safe := DisplayServer.get_display_safe_area()
	var viewport_size := get_viewport().get_visible_rect().size
	var right_inset := 0.0
	var bottom_inset := 0.0
	if safe.size.x > 0 and safe.size.y > 0:
		right_inset = maxf(0.0, float(window_size.x - safe.end.x)) * viewport_size.x / float(maxi(window_size.x, 1))
		bottom_inset = maxf(0.0, float(window_size.y - safe.end.y)) * viewport_size.y / float(maxi(window_size.y, 1))
	control.offset_left = right_offset - right_inset
	control.offset_right = right_offset + 94.0 - right_inset
	control.offset_top = bottom_offset - bottom_inset
	control.offset_bottom = bottom_offset + 58.0 - bottom_inset
	control.add_theme_font_size_override("font_size", 17)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.18, 0.20, 0.86)
	style.border_color = Color(0.74, 0.62, 0.38, 0.9)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	control.add_theme_stylebox_override("normal", style)
	var pressed := style.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.30, 0.43, 0.40, 0.96)
	control.add_theme_stylebox_override("pressed", pressed)
	control.pressed.connect(action)
	root.add_child(control)
	return control

## Brick/crate cover is physically lifted and replaced. This is not a disguised
## visibility flag: the rigid body actually moves, changing physics raycasts.
func _toggle_cover_body(body: RigidBody3D) -> void:
	if body == null or not body.is_in_group("future_movable_props"):
		return
	var opened := bool(body.get_meta("cover_lifted", false))
	if opened:
		if not _can_restore_cover(body):
			message = "You can't close the cover with someone underneath"
			return
		var base: Transform3D = body.get_meta("cover_base_transform", body.global_transform)
		body.global_transform = base
		body.freeze = false
		body.set_meta("cover_lifted", false)
		_play_cue("play_cover_drop")
	else:
		body.set_meta("cover_base_position", body.global_position)
		body.set_meta("cover_base_transform", body.global_transform)
		body.freeze = true
		body.global_position += Vector3.UP * 1.8
		body.set_meta("cover_lifted", true)
		_play_cue("play_cover_lift")

func _toggle_aimed_cover() -> bool:
	if phase != "DRAWING" and not (phase == "SEARCHING" and searcher == HUMAN_ID):
		return false
	var body := _find_aimed_cover()
	if body == null:
		return false
	var before := bool(body.get_meta("cover_lifted", false))
	_toggle_cover_body(body)
	var after := bool(body.get_meta("cover_lifted", false))
	if before != after:
		message = "You lifted the cover — inspect underneath" if after else "You put the cover back"
		_set_feedback(message)
		if practice_active and body == practice_cover:
			if after and practice_step == 2:
				practice_step = 3
			elif not after and practice_step == 4:
				practice_step = 5
			elif not after and practice_step == 3:
				practice_step = 2
		_actor_pose(HUMAN_ID, "inspect")
	return true

func _inspect_nearby_public_cover() -> void:
	if phase != "SEARCHING" or searcher != CPU_ID or cpu_open_cover != null:
		return
	for node in get_tree().get_nodes_in_group("future_movable_props"):
		var body := node as RigidBody3D
		if body == null or checked_public_covers.has(body.get_instance_id()):
			continue
		if Territory3D.zone_of(body.global_position) != Territory3D.Zone.PLAYER:
			continue
		if cpu_body.global_position.distance_to(body.global_position) >= 2.6:
			continue
		var eye := cpu_body.global_position + Vector3.UP * ChalkMatchRules.EYE_OFFSET_METRES
		var view := Vector3(-sin(cpu_view_yaw), -0.5, -cos(cpu_view_yaw)).normalized()
		if (body.global_position - eye).normalized().dot(view) < ChalkMatchRules.VIEW_MIN_DOT:
			continue
		var query := PhysicsRayQueryParameters3D.create(eye, body.global_position)
		query.exclude = [cpu_body.get_rid()]
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty() or hit.get("collider") != body:
			continue
		checked_public_covers[body.get_instance_id()] = true
		_toggle_cover_body(body)
		cpu_open_cover = body
		cpu_cover_hold_seconds = 1.2
		message = "CPU checked a hiding spot"
		_actor_pose(CPU_ID, "inspect")
		cpu_action_hold = 0.35
		var robot := _chalk_rig(CPU_ID)
		if is_instance_valid(robot):
			robot.focus_on(body.global_position, 0.5)
		cpu_inspection_count += 1
		cpu_total_inspections += 1
		return

## Choose a validated multilevel route. Each roof has its own navigation
## region and ramp link; all legs are followed by real CharacterBody3D motion.
func _assign_physical_roof_route(nav: GroundNavigation3D) -> bool:
	var levels := human_multilevel if nav == human_nav else cpu_multilevel
	var route := levels.route_to_roof(cpu_body.global_position)
	if route.is_empty():
		return false
	cpu_path = route["path"]
	cpu_roof_anchor = route["roof"]
	cpu_roof_base = route["base"]
	cpu_route_index = 0
	message = "CPU is searching the rooftops"
	return true

## Use complete cached 3D clips instead of overflowing the shared generator.
func _play_cue(method: String, at: Vector3 = Vector3.ZERO, positional: bool = false) -> void:
	if soundscape == null:
		return
	var kind := str({"play_chalk_draw": "chalk", "play_line_strike": "strike", "play_cover_lift": "cover_lift", "play_cover_drop": "cover_drop", "play_coin_flip": "coin_flip", "play_coin_clink": "coin_clink", "play_draw_warning": "warning", "play_argument_start": "argument"}.get(method, ""))
	if not kind.is_empty():
		soundscape.play_cue(kind, at, positional)

## Result persistence, not save/resume: the original SaveManager remains
## the owner of local storage and never overwrites legacy match saves.
func _save_round_result() -> void:
	if last_result_saved:
		return
	last_result_saved = true
	var store := get_node_or_null("/root/SaveManager")
	var summary := {
		"schema": "chalk_gaon_3d_result_v1",
		"result": result,
		"human_strokes": saved_human_lines.size(),
		"cpu_strokes": cpu_lines.size(),
		"cpu_difficulty": clampi(GameState.cpu_difficulty, 0, 3),
		"first_searcher": first_searcher,
		"human_survivors": _count_survivors(saved_human_lines),
		"cpu_survivors": _count_survivors(cpu_lines),
		"metrics": acceptance_metrics()
	}
	if store != null and store.has_method("save_local"):
		store.call("save_local", "chalk_gaon_3d_latest_result", summary)
	MatchAnalytics3D.append_match({
		"schema": "chalk_gaon_3d_match_v1",
		"difficulty": clampi(GameState.cpu_difficulty, 0, 3),
		"result": result,
		"human_marks": saved_human_lines.size(),
		"cpu_marks": cpu_lines.size(),
		"cpu_draw_target": cpu_target,
		"cpu_draw_shortfall": maxi(0, cpu_target - drawn_cpu_count),
		"cpu_draw_failures": cpu_draw_failures,
		"cpu_draw_site_replans": cpu_draw_site_replans,
		"cpu_contact_relocations": cpu_contact_relocations,
		"cpu_contact_cancellations": cpu_contact_cancellations,
		"human_survivors": _count_survivors(saved_human_lines),
		"cpu_survivors": _count_survivors(cpu_lines),
		"cpu_inspections": cpu_total_inspections,
		"cpu_search_cells": cpu_search_cells.size(),
		"cpu_roof_visits": cpu_total_roof_visits,
		"cpu_roof_returns": cpu_total_roof_returns,
		"player_input_seconds": player_input_seconds,
		"rng_seed": match_seed,
		"session_kind": str(ProjectSettings.get_setting("chalk_gaon/3d_session_kind", "local_play_vs_cpu"))
	})

func _count_survivors(lines: Array[ChalkStroke3D]) -> int:
	var count := 0
	for stroke in lines:
		if is_instance_valid(stroke) and not stroke.struck:
			count += 1
	return count

## The original childhood-cover rule returns opened cover to place before search.
func _restore_open_cover() -> void:
	for node in get_tree().get_nodes_in_group("future_movable_props"):
		var body := node as RigidBody3D
		if body != null and is_instance_valid(body) and bool(body.get_meta("cover_lifted", false)):
			_toggle_cover_body(body)

## A real animated coin UI rather than an instant text-only result. The
## panel has no full-screen dimming layer and never intercepts input.
func _make_coin_visual() -> void:
	var layer := CanvasLayer.new()
	layer.name = "CoinTossPresentation"
	add_child(layer)
	coin_panel = Panel.new()
	coin_panel.name = "Coin"
	coin_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	coin_panel.offset_left = -108.0
	coin_panel.offset_right = 108.0
	coin_panel.offset_top = 155.0
	coin_panel.offset_bottom = 371.0
	coin_panel.pivot_offset = Vector2(108, 108)
	coin_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.85, 0.63, 0.19)
	style.border_color = Color(0.98, 0.88, 0.54)
	style.set_border_width_all(6)
	style.set_corner_radius_all(108)
	coin_panel.add_theme_stylebox_override("panel", style)
	layer.add_child(coin_panel)
	coin_face_label = Label.new()
	coin_face_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	coin_face_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	coin_face_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	coin_face_label.add_theme_font_size_override("font_size", 26)
	coin_face_label.add_theme_color_override("font_color", Color(0.23, 0.17, 0.08))
	coin_face_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	coin_panel.add_child(coin_face_label)
	coin_panel.hide()

func _animate_coin_flip() -> void:
	if coin_panel == null:
		return
	coin_panel.show()
	coin_panel.scale = Vector2.ONE
	coin_landed=false
	coin_face_label.text = "TOSS..."
	# The panel, HUD and 3D coin use one match clock. An independent UI
	# tween previously revealed the face before the coin landed.

func _make_result_visual() -> void:
	var layer := CanvasLayer.new()
	layer.name = "RoundResultPresentation"
	add_child(layer)
	result_panel = Panel.new()
	result_panel.theme = VillageTheme3D.build()
	result_panel.name = "ResultBanner"
	result_panel.set_anchors_preset(Control.PRESET_CENTER)
	result_panel.offset_left = -320.0
	result_panel.offset_right = 320.0
	result_panel.offset_top = -150.0
	result_panel.offset_bottom = 150.0
	result_panel.pivot_offset = Vector2(320, 150)
	result_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.13, 0.16, 0.95)
	style.border_color = Color(0.80, 0.67, 0.40)
	style.set_border_width_all(3)
	style.set_corner_radius_all(16)
	result_panel.add_theme_stylebox_override("panel", style)
	layer.add_child(result_panel)
	result_label = Label.new()
	result_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	result_label.add_theme_font_size_override("font_size", 22)
	result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	result_label.add_theme_color_override("font_color", Color(0.97, 0.94, 0.86))
	result_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	result_panel.add_child(result_label)
	result_label.offset_bottom = -55.0
	var actions := HBoxContainer.new()
	actions.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	actions.offset_top = -50.0
	actions.offset_bottom = -8.0
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	result_panel.add_child(actions)
	var replay := Button.new()
	replay.text = "PLAY AGAIN"
	replay.custom_minimum_size = Vector2(220, 42)
	replay.pressed.connect(_restart_match)
	actions.add_child(replay)
	var menu := Button.new()
	menu.text = "MAIN MENU"
	menu.custom_minimum_size = Vector2(220, 42)
	menu.pressed.connect(_return_to_menu)
	actions.add_child(menu)
	result_panel.hide()

func _show_result_visual() -> void:
	if result_panel == null:
		return
	_reset_match_input()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var advice := "Explore more hiding places while drawing." if saved_human_lines.size() < cpu_lines.size() else "Hide chalk carefully and inspect more surfaces."
	result_label.text = result + "\nMost surviving chalk marks wins.\nYou: " + _chalk_stats(saved_human_lines) + "\nCPU: " + _chalk_stats(cpu_lines) + "\n" + advice + "\nR: Replay   •   Esc / P: Menu"
	result_panel.show()
	result_panel.scale = Vector2(0.86, 0.86)
	create_tween().tween_property(result_panel, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

## Idle human defender follows via public obstacle-aware navigation, not a
## straight-line slide through walls. Manual movement always overrides it.
func _defender_follow_velocity(delta: float) -> Vector3:
	if not human_nav.built or cpu_body == null:
		return Vector3.ZERO
	if walker.global_position.distance_to(cpu_body.global_position) <= 3.2 or Territory3D.zone_of(cpu_body.global_position) != Territory3D.Zone.PLAYER:
		human_follow_path.clear()
		return Vector3.ZERO
	human_follow_refresh -= delta
	if human_follow_refresh <= 0.0 or human_follow_index >= human_follow_path.size():
		human_follow_refresh = 0.8
		human_follow_path = human_multilevel.route_between(walker.global_position, cpu_body.global_position)
		human_follow_index = 0
	if human_follow_index >= human_follow_path.size():
		return Vector3.ZERO
	var target := human_follow_path[human_follow_index]
	var planar := target - walker.global_position
	planar.y = 0.0
	if planar.length() < 0.6 and absf(target.y - walker.global_position.y) < 0.85:
		human_follow_index += 1
		return Vector3.ZERO
	return planar.normalized() * 2.5

func _can_restore_cover(body: RigidBody3D) -> bool:
	if body == null or not is_instance_valid(body) or not body.is_inside_tree():
		return false
	if not body.has_meta("cover_base_transform"):
		return false
	var base: Transform3D = body.get_meta("cover_base_transform")
	var physics := get_world_3d().direct_space_state
	var checked := 0
	for child in body.find_children("*", "CollisionShape3D", true, false):
		var collider := child as CollisionShape3D
		if collider == null or collider.disabled or collider.shape == null:
			continue
		checked += 1
		var relative_shape := body.global_transform.affine_inverse() * collider.global_transform
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = collider.shape
		query.transform = base * relative_shape
		query.exclude = [body.get_rid()]
		query.collision_mask = 0xFFFFFFFF
		query.margin = 0.002
		if not physics.intersect_shape(query, 128).is_empty():
			return false
	return checked > 0

## Compact, contrast-safe round HUD. The original graybox debug text remains
## only as contextual instructions; phase and clock are always legible.
func _make_phase_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "MatchHUD3D"
	add_child(layer)
	phase_hud = Panel.new()
	phase_hud.name = "PhaseBar"
	phase_hud.set_anchors_preset(Control.PRESET_CENTER_TOP)
	phase_hud.offset_left = -210.0
	phase_hud.offset_right = 210.0
	phase_hud.offset_top = 12.0
	phase_hud.offset_bottom = 80.0
	phase_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.11, 0.13, 0.92)
	style.border_color = Color(0.65, 0.54, 0.34)
	style.set_border_width_all(2)
	style.set_corner_radius_all(9)
	phase_hud.add_theme_stylebox_override("panel", style)
	layer.add_child(phase_hud)
	phase_hud_label = Label.new()
	phase_hud_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	phase_hud_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	phase_hud_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	phase_hud_label.add_theme_font_size_override("font_size", 18)
	phase_hud_label.add_theme_color_override("font_color", Color(0.96, 0.94, 0.86))
	phase_hud_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	phase_hud.add_child(phase_hud_label)
	phase_progress = ProgressBar.new()
	phase_progress.name = "RoundClockProgress"
	phase_progress.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	phase_progress.offset_top = -5.0
	phase_progress.offset_bottom = -1.0
	phase_progress.show_percentage = false
	phase_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	phase_hud.add_child(phase_progress)
	aiming_reticle = Label.new()
	aiming_reticle.name = "AimReticle"
	aiming_reticle.set_anchors_preset(Control.PRESET_CENTER)
	aiming_reticle.offset_left = -16.0
	aiming_reticle.offset_top = -21.0
	aiming_reticle.offset_right = 16.0
	aiming_reticle.offset_bottom = 21.0
	aiming_reticle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	aiming_reticle.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	aiming_reticle.add_theme_font_size_override("font_size", 27)
	aiming_reticle.add_theme_color_override("font_color", Color(1.0, 0.92, 0.68))
	aiming_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(aiming_reticle)
	action_panel = Panel.new()
	var touch := _uses_touch_controls()
	# On landscape/mobile the old bottom-minus-400 offset placed this
	# panel across the avatar and aim target. Keep the compact hint
	# directly below the existing clock/territory header for touch.
	action_panel.set_anchors_preset(Control.PRESET_CENTER_TOP if touch else Control.PRESET_CENTER_BOTTOM)
	action_panel.offset_left = -340
	action_panel.offset_right = 340
	action_panel.offset_top = 112 if touch else -77
	action_panel.offset_bottom = 172 if touch else -17
	action_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	action_panel.add_theme_stylebox_override("panel", style)
	layer.add_child(action_panel)
	interaction_hint = Label.new()
	interaction_hint.name = "ContextActionHint"
	interaction_hint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	interaction_hint.offset_left = 12
	interaction_hint.offset_right = -12
	interaction_hint.offset_top = 8
	interaction_hint.offset_bottom = -8
	interaction_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	interaction_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	interaction_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	interaction_hint.add_theme_font_size_override("font_size", 17)
	interaction_hint.add_theme_color_override("font_color", Color(0.96, 0.90, 0.75))
	interaction_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	action_panel.add_child(interaction_hint)
	info.reparent(action_panel, false)
	info.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	info.offset_left = 12
	info.offset_right = -12
	info.offset_top = 62
	info.offset_bottom = -6
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.add_theme_font_size_override("font_size", 19)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	territory_status = Label.new()
	territory_status.set_anchors_preset(Control.PRESET_CENTER_TOP)
	territory_status.offset_left = -320
	territory_status.offset_right = 320
	territory_status.offset_top = 82
	territory_status.offset_bottom = 108
	territory_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	territory_status.add_theme_font_size_override("font_size", 15)
	territory_status.add_theme_constant_override("outline_size", 8)
	territory_status.add_theme_color_override("font_outline_color", Color(0.06, 0.10, 0.12))
	territory_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(territory_status)
	phase_transition_tint = ColorRect.new()
	phase_transition_tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	phase_transition_tint.color = Color(0.12, 0.085, 0.05, 0.0)
	phase_transition_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(phase_transition_tint)
	phase_transition_tint.hide()
	phase_banner = Label.new()
	phase_banner.set_anchors_preset(Control.PRESET_CENTER)
	phase_banner.offset_left = -330
	phase_banner.offset_right = 330
	phase_banner.offset_top = -45
	phase_banner.offset_bottom = 45
	phase_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	phase_banner.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	phase_banner.add_theme_font_size_override("font_size", 30)
	phase_banner.add_theme_constant_override("outline_size", 10)
	phase_banner.add_theme_color_override("font_outline_color", Color(0.03, 0.06, 0.08))
	phase_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(phase_banner)
	phase_banner.hide()

## Match-local diagnostics used for actual 40/30/30 gameplay observation.
## Values are public outcomes and movement counters, not hidden mark locations.
func acceptance_metrics() -> Dictionary:
	return {
		"phase": phase,
		"difficulty": clampi(GameState.cpu_difficulty, 0, 3),
		"human_marks": saved_human_lines.size(),
		"cpu_marks": cpu_lines.size(),
		"cpu_strikes_and_inspections": cpu_total_inspections,
		"cpu_roof_visits": cpu_total_roof_visits,
		"cpu_roof_returns": cpu_total_roof_returns,
		"cpu_repaths": cpu_repath_count,
		"cpu_draw_target": cpu_target,
		"cpu_draw_actual": drawn_cpu_count,
		"cpu_draw_shortfall": maxi(0, cpu_target - drawn_cpu_count),
		"cpu_draw_attempts": cpu_draw_attempts,
		"cpu_draw_failures": cpu_draw_failures,
		"cpu_draw_site_replans": cpu_draw_site_replans,
		"cpu_search_cells": cpu_search_cells.size(),
		"player_input_seconds": player_input_seconds,
		"human_survivors": _count_survivors(saved_human_lines),
		"cpu_survivors": _count_survivors(cpu_lines)
	}

## Gameplay actions drive the visual rig; no animation event controls scoring.
func _actor_pose(owner: int, action: String) -> void:
	var body := walker if owner == HUMAN_ID else cpu_body
	if body == null:
		return
	var avatar := body.get_node_or_null("HumanAvatar" if owner == HUMAN_ID else "CpuAvatar") as CharacterRig3D
	if avatar != null:
		avatar.set_pose(action)

## Dedicated pause/settings menu. Unlike a debug pause flag, this supports
## touch resume, master-volume control and a clear exit to the main menu.
func _make_pause_menu() -> void:
	var layer := CanvasLayer.new()
	layer.name = "PauseAndAudioSettings"
	add_child(layer)
	pause_menu = PanelContainer.new()
	pause_menu.theme = VillageTheme3D.build()
	pause_menu.name = "PausePanel"
	pause_menu.set_anchors_preset(Control.PRESET_CENTER)
	pause_menu.offset_left = -205.0
	pause_menu.offset_right = 205.0
	pause_menu.offset_top = -170.0
	pause_menu.offset_bottom = 170.0
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.055, 0.105, 0.12, 0.97)
	style.border_color = Color(0.75, 0.59, 0.33)
	style.set_border_width_all(3)
	style.set_corner_radius_all(15)
	pause_menu.add_theme_stylebox_override("panel", style)
	layer.add_child(pause_menu)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 22)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	pause_menu.add_child(margin)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 14)
	margin.add_child(stack)
	var heading := Label.new()
	heading.text = "CHALK GAON  •  PAUSED"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size", 24)
	stack.add_child(heading)
	var resume := Button.new()
	resume.text = "RESUME MATCH"
	resume.custom_minimum_size.y = 54.0
	resume.pressed.connect(func() -> void: _set_match_paused(false))
	stack.add_child(resume)
	var volume_label := Label.new()
	volume_label.text = "MASTER VOLUME"
	stack.add_child(volume_label)
	var volume := HSlider.new()
	volume.name = "MasterVolume"
	volume.min_value = 0.0
	volume.max_value = 1.0
	volume.step = 0.05
	volume.value = 0.0 if AudioServer.is_bus_mute(0) else clampf(db_to_linear(AudioServer.get_bus_volume_db(0)), 0.0, 1.0)
	volume.custom_minimum_size.y = 44.0
	volume.value_changed.connect(func(level: float) -> void:
		AudioServer.set_bus_mute(0, level <= 0.0)
		AudioServer.set_bus_volume_db(0, linear_to_db(maxf(level, 0.001))))
	stack.add_child(volume)
	var exit := Button.new()
	exit.text = "EXIT TO MAIN MENU"
	exit.custom_minimum_size.y = 54.0
	exit.pressed.connect(_return_to_menu)
	var restart := Button.new()
	restart.text = "RESTART MATCH"
	restart.custom_minimum_size.y = 54.0
	restart.pressed.connect(_restart_match)
	stack.add_child(restart)
	stack.add_child(exit)
	pause_menu.hide()

func _set_match_paused(paused: bool) -> void:
	if waiting_for_ready or phase == "RESULT":
		return
	match_paused = paused
	if soundscape != null:
		soundscape.set_match_paused(paused)
	message = "PAUSED" if paused else "RESUMED"
	if pause_menu != null:
		pause_menu.visible = paused
	for owner in [HUMAN_ID, CPU_ID]:
		var rig := _chalk_rig(owner)
		if is_instance_valid(rig):
			rig.set_process(not paused)
	if paused:
		_reset_match_input()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		_set_game_cursor()

func _reset_match_input(clear_motion: bool = true) -> void:
	if clear_motion:
		_clear_accepted_motion()
	current_target = null
	if strike_prompt != null:
		strike_prompt.hide()
	if draw_preview != null:
		draw_preview.hide()
	if draw_controller != null:
		draw_controller.enabled = false
		draw_controller.reset_input()
		if is_instance_valid(draw_controller.actor_rig):
			draw_controller.actor_rig.cancel_writing()
	mobile_move = Vector2.ZERO
	mobile_move_touch = -1
	mobile_jump = false
	_clear_mobile_sprint()
	locomotion.reset_jump(Input.is_key_pressed(KEY_SPACE))
	find_interact_requested = false

func _return_to_menu() -> void:
	_reset_match_input()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# Route directly to the actual home screen, not an empty bootstrap scene.
	var tree := get_tree()
	if not GameState.transition(GameState.State.MAIN_MENU) or tree.current_scene == self:
		SceneManager.go_to("menu/home.tscn")

func _restart_match() -> void:
	_reset_match_input()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var err := get_tree().reload_current_scene()
	if err != OK:
		push_error("Unable to restart match: %d" % err)

func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if content_scale_changed:
		get_tree().root.size_changed.disconnect(_resize_match_viewport)
		get_tree().root.content_scale_size = old_content_scale

func _make_readiness_panel() -> void:
	waiting_for_ready = true
	_reset_match_input()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	readiness_panel = PanelContainer.new()
	readiness_panel.theme = VillageTheme3D.build()
	readiness_panel.set_anchors_preset(Control.PRESET_CENTER)
	readiness_panel.offset_left = -290.0
	readiness_panel.offset_right = 290.0
	readiness_panel.offset_top = -210.0
	readiness_panel.offset_bottom = 210.0
	layer.add_child(readiness_panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 12)
	readiness_panel.add_child(stack)
	var guide := Label.new()
	guide.text = "CHALK GAON — HOW TO PLAY\nDraw as many chalk marks as you can on your side in 40 seconds.\nOne continuous valid stroke counts as one mark. Walk close enough for the chalk to touch, stop, then draw.\nHide marks under movable covers. Call heads or tails at the meeting.\nTake turns searching for 30 seconds. Most unstruck marks wins.\n\nWASD: walk • Mouse: look • F: chalk mode\nLeft drag: draw • E: inspect cover or strike nearby chalk\nH / T: coin call • Q: interrupt CPU once • Esc: pause\nTouch: use movement, look and action controls. Hold SPRINT with a second finger while moving."
	guide.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	guide.add_theme_font_size_override("font_size", 20)
	stack.add_child(guide)
	var start := Button.new()
	start.text = "READY — START MATCH"
	start.custom_minimum_size.y = 56.0
	start.pressed.connect(_start_ready_match)
	stack.add_child(start)
	var practice := Button.new()
	practice.text = "PRACTISE FIRST (NO TIMER)"
	practice.custom_minimum_size.y = 56.0
	practice.pressed.connect(_begin_practice)
	stack.add_child(practice)
	var finish_practice := Button.new()
	finish_practice.text = "START MATCH / ENTER"
	finish_practice.custom_minimum_size = Vector2(200, 46)
	finish_practice.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	finish_practice.offset_left = -220
	finish_practice.offset_right = -12
	finish_practice.offset_top = 110
	finish_practice.offset_bottom = 156
	finish_practice.pressed.connect(_start_ready_match)
	layer.add_child(finish_practice)
	finish_practice.hide()
	practice_notice = Label.new()
	practice_notice.text = "UNTIMED PRACTICE • 1/7"
	practice_notice.position = Vector2(18, 110)
	practice_notice.add_theme_font_size_override("font_size", 20)
	practice_notice.add_theme_constant_override("outline_size", 6)
	layer.add_child(practice_notice)
	practice_notice.hide()
	practice_notice.set_meta("finish_button", finish_practice)
	var leave := Button.new()
	leave.text = "MAIN MENU"
	leave.pressed.connect(_return_to_menu)
	stack.add_child(leave)

func _make_territory_signs() -> void:
	for side in [-1, 1]:
		var sign := Label3D.new()
		sign.text = "YOUR TERRITORY" if side < 0 else "CPU TERRITORY"
		sign.position = Vector3(side * 5.0, 3.2, 0.0)
		sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sign.font_size = 64
		sign.pixel_size = 0.012
		sign.modulate = Color(0.55, 0.85, 1.0) if side < 0 else Color(1.0, 0.65, 0.4)
		add_child(sign)
	var meeting := Label3D.new()
	meeting.text = "COIN MEETING"
	meeting.position = Vector3(0, 3.5, 0)
	meeting.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	meeting.font_size = 56
	meeting.pixel_size = 0.01
	add_child(meeting)

func _chalk_stats(lines: Array[ChalkStroke3D]) -> String:
	var drawn := 0
	var struck := 0
	for stroke in lines:
		if is_instance_valid(stroke):
			drawn += 1
			if stroke.struck:
				struck += 1
	return "%d drawn / %d struck / %d left" % [drawn, struck, drawn - struck]

func _set_game_cursor() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if drawing_mode or _uses_touch_controls() else Input.MOUSE_MODE_CAPTURED

func _actions_blocked() -> bool:
	return waiting_for_ready or match_paused or phase == "RESULT" or phase == "COIN_RESULT" or phase_banner_seconds > 0.0

func _toggle_drawing() -> void:
	if _actions_blocked() or (phase != "DRAWING" and not (cheating_enabled and phase == "SEARCHING" and searcher == CPU_ID and sneak_uses < 3)):
		return
	# Switching input mode is not a teleport or a physics tick.
	_reset_match_input(false)
	drawing_mode = not drawing_mode
	draw_controller.enabled = drawing_mode and camera_rig.view_valid
	_set_game_cursor()

func _call_coin(face: int) -> void:
	if practice_active and practice_step == 6 and not match_paused:
		practice_call = face
		practice_step = 7
		_set_feedback("Practice call: %s. The real toss decides who searches first." % ("HEADS" if face == 0 else "TAILS"))
		return
	if _actions_blocked() or phase != "MEETING" or coin_call >= 0:
		return
	coin_call = face
	_advance_phase()

func _request_interact() -> void:
	if _actions_blocked() or not camera_rig.view_valid:
		return
	if _toggle_aimed_cover():
		return
	if practice_active and is_instance_valid(practice_target) and not practice_target.struck:
		var targets: Array[ChalkStroke3D] = [practice_target]
		if not _find_human_strike_target(targets).is_empty():
			practice_target.struck = true
			practice_target.hide()
			if practice_step == 5:
				practice_step = 6
			_set_feedback("Practice strike accepted. Try calling the coin next.")
			return
	if phase == "SEARCHING" and searcher == HUMAN_ID:
		find_interact_requested = true
	elif not practice_active:
		_push_nearby_crate()

func _request_argument() -> void:
	if _actions_blocked() or phase != "SEARCHING" or searcher != CPU_ID or argument_uses >= 1:
		return
	_actor_pose(HUMAN_ID, "argue")
	_play_cue("play_argument_start")
	argument_uses += 1
	argument_delay = 3.0
	message = "You interrupted the CPU for 3 seconds"

func _begin_practice() -> void:
	waiting_for_ready = false
	practice_active = true
	practice_step = 0
	practice_origin = walker.global_position
	practice_call = -1
	readiness_panel.hide()
	_set_game_cursor()
	var finish_button := practice_notice.get_meta("finish_button") as Button
	finish_button.show()
	practice_notice.show()
	message = "Guided practice is untimed. You can skip at any point."
	practice_cover = _nearest_practice_cover()
	practice_arrow = Label3D.new()
	practice_arrow.text = "PRACTICE"
	practice_arrow.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	practice_arrow.font_size = 48
	practice_arrow.pixel_size = 0.008
	practice_arrow.modulate = Color(1.0, 0.88, 0.45)
	add_child(practice_arrow)
	practice_arrow.hide()
	# The demonstration line is physically attached to nearby ground and never enters the score.
	var physics := get_world_3d().direct_space_state
	var start := walker.global_position + Vector3(0.7, 2, -2.0)
	var first := PhysicsRayQueryParameters3D.create(start, start + Vector3.DOWN * 5.0)
	first.exclude = [walker.get_rid()]
	var hit := physics.intersect_ray(first)
	if not hit.is_empty():
		var second := PhysicsRayQueryParameters3D.create(start + Vector3(0.4, 0, 0), start + Vector3(0.4, -5, 0))
		second.exclude = [walker.get_rid()]
		var end := physics.intersect_ray(second)
		var surface := hit.get("collider") as CollisionObject3D
		if surface != null and surface.is_in_group("graybox_surfaces") and end.get("collider") == surface:
			practice_target = ChalkStroke3D.new()
			practice_target.owner_id = CPU_ID
			surface.add_child(practice_target)
			practice_target.add_surface_point(hit["position"], hit["normal"])
			practice_target.add_surface_point(end["position"], end["normal"])

func _start_ready_match() -> void:
	if match_paused or (not waiting_for_ready and not practice_active):
		return
	if not navigation_ready:
		_set_feedback("Preparing village — try again")
		return
	_reset_match_input()
	for stroke in practice_lines:
		if is_instance_valid(stroke):
			draw_controller.strokes.erase(stroke)
			stroke.queue_free()
	practice_lines.clear()
	if is_instance_valid(practice_target):
		practice_target.queue_free()
	practice_target = null
	if is_instance_valid(practice_arrow):
		practice_arrow.queue_free()
	practice_arrow = null
	practice_cover = null
	_restore_open_cover()
	waiting_for_ready = false
	practice_active = false
	match_paused = false
	drawing_mode = false
	phase_left = configured_draw_seconds
	walker.global_position = Vector3(-27, 1.3, 0)
	walker.velocity = Vector3.ZERO
	cpu_body.global_position = Vector3(27, 0.85, 0)
	cpu_body.velocity = Vector3.ZERO
	_revalidate_contact_after_reposition()
	yaw = 0.0
	pitch = -0.14
	_update_player_camera(0.0, true)
	hud_context = ""
	readiness_panel.hide()
	practice_notice.hide()
	var finish_button := practice_notice.get_meta("finish_button") as Button
	finish_button.hide()
	_set_game_cursor()
	message = "Draw on your side. Hide chalk to keep it safe."

func _cpu_motor_supported() -> bool:
	return cpu_step_motor.motor_supported(cpu_body) if contact_follow_enabled else cpu_body.is_on_floor()

func _cpu_position_allowed(position: Vector3) -> bool:
	return Territory3D.can_enter(CPU_ID,position,phase,searcher)

func _revalidate_contact_after_reposition() -> void:
	_clear_accepted_motion()
	if contact_follow_enabled:
		human_step_motor.revalidate_contact(walker)
		cpu_step_motor.revalidate_contact(cpu_body)
		human_contact_result.clear()
		cpu_contact_result.clear()
		for body in [walker,cpu_body]:
			if is_instance_valid(body):
				var avatar := body.get_node_or_null("HumanAvatar" if body==walker else "CpuAvatar") as CharacterRig3D
				if is_instance_valid(avatar):
					avatar.reset_terrain_motion()

func _player_position_allowed(position: Vector3) -> bool:
	return Territory3D.can_enter(HUMAN_ID, position, phase, searcher)

func _make_strike_prompt() -> void:
	strike_prompt = Label3D.new()
	strike_prompt.text = "E / FIND — STRIKE"
	strike_prompt.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	strike_prompt.font_size = 40
	strike_prompt.pixel_size = 0.006
	strike_prompt.modulate = Color(1.0, 0.92, 0.55)
	strike_prompt.no_depth_test = false
	add_child(strike_prompt)
	strike_prompt.hide()
	draw_preview = MeshInstance3D.new()
	var bead := SphereMesh.new()
	bead.radius = 0.055
	bead.height = 0.11
	draw_preview.mesh = bead
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.albedo_color = Color(0.45, 0.95, 0.75)
	draw_preview.material_override = paint
	add_child(draw_preview)
	draw_preview.hide()

func _find_human_strike_target(lines: Array[ChalkStroke3D]) -> Dictionary:
	if not camera_rig.view_valid:
		return {}
	var eye := walker.global_position + Vector3.UP * ChalkMatchRules.EYE_OFFSET_METRES
	return ChalkStroke3D.select_visible_target(lines, HUMAN_ID, "SEARCHING", eye, get_world_3d().direct_space_state, -camera.global_basis.z, walker.get_rid(), ChalkMatchRules.DISCOVERY_DISTANCE_METRES, camera)

func _desired_horizontal_motion(move: Vector3, speed: float, delta: float) -> Vector3:
	if phase != "SEARCHING" or searcher != CPU_ID or drawing_mode:
		return move * speed
	if move.length_squared() > 0.01:
		human_idle_seconds = 0.0
		human_follow_path.clear()
		human_follow_index = 0
		return move * speed
	human_idle_seconds += delta
	return _defender_follow_velocity(delta) if human_idle_seconds > 3.0 else Vector3.ZERO

func _apply_match_viewport() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var window := get_tree().root
	old_content_scale = window.content_scale_size
	content_scale_changed = true
	_resize_match_viewport()
	window.size_changed.connect(_resize_match_viewport)

func _resize_match_viewport() -> void:
	var window := get_tree().root
	var preferred := Vector2i(1280, 720) if window.size.x >= window.size.y else Vector2i(720, 1280)
	if window.content_scale_size != preferred:
		_clear_mobile_sprint()
		mobile_move_touch=-1
		mobile_move=Vector2.ZERO
		window.content_scale_size = preferred

func _show_phase_banner(label: String, phase_duration: float) -> void:
	phase_banner_seconds = minf(0.85, phase_duration * 0.1)
	phase_transition_total = phase_banner_seconds
	if phase_transition_tint != null:
		phase_transition_tint.color.a = 0.72
		phase_transition_tint.show()
	if phase_banner != null:
		phase_banner.text = label
		phase_banner.show()

func _check_search_completion() -> void:
	if search_grace_triggered or cheating_enabled or phase != "SEARCHING":
		return
	var targets: Array[ChalkStroke3D] = cpu_lines if searcher == HUMAN_ID else saved_human_lines
	if _count_survivors(targets) > 0:
		return
	search_grace_triggered = true
	var grace_setting := "chalk_gaon/solo_empty_phase_grace_seconds" if targets.is_empty() else "chalk_gaon/solo_early_exit_grace_seconds"
	phase_left = minf(phase_left, maxf(0.1, float(ProjectSettings.get_setting(grace_setting, 1.0))))
	message = "All available chalk struck — search complete" if not targets.is_empty() else "No marks to search — changing phase"

func _update_draw_preview(delta: float) -> void:
	if draw_preview == null:
		return
	if not draw_controller.enabled or _actions_blocked():
		draw_preview.hide()
		return
	draw_preview_clock -= delta
	if draw_preview_clock > 0.0:
		return
	draw_preview_clock = 0.05
	var point := get_viewport().get_mouse_position()
	if _uses_touch_controls():
		if draw_controller.active_touch_id < 0:
			draw_preview.hide()
			return
		point = draw_controller.last_screen_point
	var hit := draw_controller._trace(point)
	draw_preview.visible = not hit.is_empty()
	if draw_preview.visible:
		draw_preview.global_position = (hit["position"] as Vector3) + (hit["normal"] as Vector3) * 0.055
		if draw_controller.current == null and is_instance_valid(draw_controller.actor_rig):
			draw_controller.actor_rig.prepare_chalk_contact(hit["position"], hit["normal"])

func _find_aimed_cover() -> RigidBody3D:
	if not camera_rig.view_valid:
		return null
	var physics := get_world_3d().direct_space_state
	var screen := get_viewport().get_visible_rect().size * 0.5
	if drawing_mode and not _uses_touch_controls():
		screen = get_viewport().get_mouse_position()
	# The cover must be the actual object under the cursor/reticle, not an
	# arbitrary nearby cover selected by an actor-eye angle.
	var ray_start := camera.project_ray_origin(screen)
	var ray := PhysicsRayQueryParameters3D.create(ray_start, ray_start + camera.project_ray_normal(screen) * 50.0)
	ray.exclude = [walker.get_rid()]
	var aimed := physics.intersect_ray(ray)
	var cover := aimed.get("collider") as RigidBody3D
	if cover == null or not cover.is_in_group("future_movable_props"):
		return null
	if not Territory3D.can_draw(HUMAN_ID if phase == "DRAWING" else CPU_ID, cover.global_position):
		return null
	var eye := walker.global_position + Vector3.UP * ChalkMatchRules.EYE_OFFSET_METRES
	var point: Vector3 = aimed["position"]
	if eye.distance_to(point) > ChalkMatchRules.DRAW_REACH_METRES:
		return null
	var physical := PhysicsRayQueryParameters3D.create(eye, point + (point - eye).normalized() * 0.07)
	physical.exclude = [walker.get_rid()]
	var hit := physics.intersect_ray(physical)
	return cover if hit.get("collider") == cover else null

## Headless CI must exercise desktop prompts, not the dummy display's touch capability.
func _uses_touch_controls() -> bool:
	return DisplayServer.get_name() != "headless" and DisplayServer.is_touchscreen_available()

func _chalk_rig(owner: int) -> CharacterRig3D:
	var actor := walker if owner == HUMAN_ID else cpu_body
	if actor == null:
		return null
	return actor.get_node_or_null("HumanAvatar" if owner == HUMAN_ID else "CpuAvatar") as CharacterRig3D

func _update_chalk_carry_states() -> void:
	var human := _chalk_rig(HUMAN_ID)
	var bot := _chalk_rig(CPU_ID)
	if is_instance_valid(human):
		human.set_carrying_chalk(phase == "DRAWING" or (cheating_enabled and phase == "SEARCHING" and searcher == CPU_ID and drawing_mode))
	if is_instance_valid(bot):
		bot.set_carrying_chalk((phase == "DRAWING" and not practice_active) or is_instance_valid(cpu_pending_stroke))

func _nearest_practice_cover() -> RigidBody3D:
	var best: RigidBody3D
	var distance := INF
	for node in get_tree().get_nodes_in_group("future_movable_props"):
		var body := node as RigidBody3D
		if body != null and Territory3D.can_draw(HUMAN_ID, body.global_position):
			var d := body.global_position.distance_to(walker.global_position)
			if d < distance:
				distance = d
				best = body
	return best

func _tick_guided_practice() -> void:
	if practice_step == 0 and Vector2(walker.global_position.x - practice_origin.x, walker.global_position.z - practice_origin.z).length() >= 0.8:
		practice_step = 1
	if practice_step in [2, 3, 4] and not is_instance_valid(practice_cover):
		practice_step = 5
	if practice_step == 5 and is_instance_valid(practice_target) and practice_target.struck:
		practice_step = 6
	if practice_notice != null:
		practice_notice.text = "UNTIMED PRACTICE • %d/7" % mini(practice_step + 1, 7)
	if is_instance_valid(practice_arrow):
		practice_arrow.hide()
		if practice_step in [2, 3, 4] and is_instance_valid(practice_cover):
			practice_arrow.text = "PRACTICE COVER"
			var at := practice_cover.global_position
			if practice_step == 3:
				at = practice_cover.get_meta("cover_base_position", at)
			practice_arrow.global_position = at + Vector3.UP * 0.65
			practice_arrow.show()
		elif practice_step == 5 and is_instance_valid(practice_target):
			practice_arrow.text = "PRACTICE CHALK"
			practice_arrow.global_position = practice_target.to_global(practice_target.local_center) + Vector3.UP * 0.5
			practice_arrow.show()

func _practice_instruction() -> String:
	match practice_step:
		0: return "1/7 WALK — use the left thumb or WASD to move."
		1: return "2/7 DRAW — approach a wall or floor, stop, enter chalk mode and drag."
		2: return "3/7 LIFT — aim at the marked practice cover and use E / FIND."
		3: return "4/7 HIDE — draw a line on the exposed ground underneath the cover."
		4: return "5/7 REPLACE — aim at the lifted cover and use E / FIND again."
		5: return "6/7 SEARCH — leave chalk mode, aim at the practice mark and press E / FIND."
		6: return "7/7 COIN — choose H / HEADS or T / TAILS. Most surviving marks wins."
		_: return "PRACTICE COMPLETE — START MATCH / ENTER when ready."

func _practice_mark_under_cover(stroke: ChalkStroke3D) -> bool:
	if not is_instance_valid(practice_cover) or not bool(practice_cover.get_meta("cover_lifted", false)):
		return false
	var base: Transform3D = practice_cover.get_meta("cover_base_transform", practice_cover.global_transform)
	for child in practice_cover.find_children("*", "CollisionShape3D", true, false):
		var collider := child as CollisionShape3D
		if collider == null or not collider.shape is BoxShape3D:
			continue
		var dimensions := (collider.shape as BoxShape3D).size * 0.5
		var frame := base * practice_cover.global_transform.affine_inverse() * collider.global_transform
		var under := true
		for point in stroke.local_points:
			var local := frame.affine_inverse() * stroke.to_global(point)
			if absf(local.x) > dimensions.x or absf(local.z) > dimensions.z or absf(local.y + dimensions.y) > 0.18:
				under = false
				break
		if under and stroke.local_points.size() >= 2:
			return true
	return false

func _make_physical_coin() -> void:
	physical_coin = Node3D.new()
	physical_coin.name = "PhysicalTossCoin"
	add_child(physical_coin)
	var gold := StandardMaterial3D.new()
	gold.albedo_color = Color(0.86, 0.62, 0.24)
	gold.metallic = 0.72
	gold.roughness = 0.33
	var coin_mesh := CylinderMesh.new()
	coin_mesh.top_radius = 0.18
	coin_mesh.bottom_radius = 0.18
	coin_mesh.height = 0.032
	coin_mesh.radial_segments = 48
	var body := MeshInstance3D.new()
	body.mesh = coin_mesh
	body.material_override = gold
	physical_coin.add_child(body)
	for face in [0, 1]:
		var imprint := Label3D.new()
		imprint.text = "H" if face == 0 else "T"
		imprint.font_size = 64
		imprint.pixel_size = 0.003
		imprint.modulate = Color(0.24, 0.12, 0.045)
		imprint.position.y = 0.018 if face == 0 else -0.018
		imprint.rotation.x = -PI * 0.5 if face == 0 else PI * 0.5
		physical_coin.add_child(imprint)
	physical_coin.hide()

func _update_physical_coin() -> void:
	if physical_coin == null:
		return
	physical_coin.visible = phase == "MEETING" or phase == "COIN_RESULT"
	if not physical_coin.visible:
		return
	if phase == "MEETING":
		physical_coin.position = Vector3(0, 1.25, 0)
		physical_coin.rotation = Vector3(PI * 0.25, 0, 0)
		return
	var t := clampf((coin_result_seconds - phase_left) / maxf(coin_result_seconds * 0.65, 0.01), 0.0, 1.0)
	# Presentation follows the authoritative result; physics visuals never choose the winner.
	physical_coin.position = Vector3(0, 1.25 + 1.4 * 4.0 * t * (1.0 - t), 0)
	physical_coin.rotation = Vector3(TAU * 3.0 * t + (PI * t if coin_face == 1 else 0.0), 0, 0)
	if coin_panel!=null and coin_face_label!=null:
		coin_panel.scale.x=maxf(.05,absf(cos(TAU*3.0*t)))
		if t>=1.0 and not coin_landed:
			coin_landed=true
			coin_panel.scale=Vector2.ONE
			coin_face_label.text=("HEADS" if coin_face==0 else "TAILS")+"\n"+("YOU FIRST" if first_searcher==HUMAN_ID else "CPU FIRST")
			message=coin_summary
	if t >= 1.0:
		var human := _chalk_rig(HUMAN_ID)
		var robot := _chalk_rig(CPU_ID)
		if is_instance_valid(human):
			human.focus_on(physical_coin.global_position, 0.1)
		if is_instance_valid(robot):
			robot.focus_on(physical_coin.global_position, 0.1)

func _update_actor_activity() -> void:
	var robot := _chalk_rig(CPU_ID)
	if not is_instance_valid(robot):
		return
	if phase == "SEARCHING":
		if searcher == HUMAN_ID:
			robot.activity = "defend"
			robot.focus_on(walker.global_position + Vector3.UP * 0.45, 0.12)
		else:
			robot.activity = "search"
	else:
		robot.activity = "idle"
