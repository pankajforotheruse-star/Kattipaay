extends SceneTree
## Actual GameWorld3D controllers, production capsules and Territory3D.
## An elevated isolated test platform avoids dependence on decorative
## village geometry. Only the opt-in setting differs from normal startup.
const DT := 1.0/60.0
const FLOOR_Y := 12.0
var failures: Array[String] = []
var checks := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks+=1
	if not ok and failures.size()<40:
		failures.append(label)

func _platform(parent: Node3D, center: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer=1
	body.collision_mask=0
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size=size
	collision.shape=box
	body.add_child(collision)
	parent.add_child(body)
	body.position=center

func _run() -> void:
	ProjectSettings.set_setting("chalk_gaon/3d_contact_follow_candidate",true)
	var visual_handoff := "--terrain-visual-handoff" in OS.get_cmdline_user_args()
	ProjectSettings.set_setting("chalk_gaon/3d_terrain_visual_handoff",visual_handoff)
	var packed := load("res://scenes/3d/game_world_3d.tscn") as PackedScene
	if packed==null:
		push_error("Shared terrain scene missing")
		quit(1)
		return
	var game = packed.instantiate()
	root.add_child(game)
	await physics_frame
	await process_frame
	game.set_process(false)
	game.set_physics_process(false)
	game.waiting_for_ready=false
	game.match_paused=false
	game.practice_active=false
	game.phase_banner_seconds=0.0
	game.phase="DRAWING"
	game.drawing_mode=false
	game.yaw=0.0
	game.cpu_speed=4.7
	_platform(game,Vector3(0,FLOOR_Y-.2,0),Vector3(10,.4,4))
	_platform(game,Vector3(-1,FLOOR_Y+.09,0),Vector3(2,.18,4))
	_platform(game,Vector3(1,FLOOR_Y+.14,0),Vector3(2,.28,4))
	var human: CharacterBody3D = game.walker
	var cpu: CharacterBody3D = game.cpu_body
	var human_rig := human.get_node("HumanAvatar") as CharacterRig3D
	var cpu_rig := cpu.get_node("CpuAvatar") as CharacterRig3D
	_check(human_rig.terrain_visual_enabled==visual_handoff and cpu_rig.terrain_visual_enabled==visual_handoff,"Visual handoff opt-in applies to both live rigs")
	human.position=Vector3(-3,FLOOR_Y+.86,0)
	cpu.position=Vector3(3,FLOOR_Y+.86,0)
	human.velocity=Vector3.ZERO
	cpu.velocity=Vector3.ZERO
	game._revalidate_contact_after_reposition()
	game.cpu_draw_travelling=false
	_check(game.contact_follow_enabled,"Actual scene enables candidate for both controllers")
	await physics_frame
	for i in range(24):
		game._physics_process(DT)
		await physics_frame
	_check(game.human_step_motor.motor_supported(human) and game.cpu_step_motor.motor_supported(cpu),"Both actual bodies settle before route")
	var origin_h := human.position
	var origin_c := cpu.position
	var peak_h := origin_h.y
	var peak_c := origin_c.y
	var drop_h := 0.0
	var drop_c := 0.0
	var human_steps := 0
	var cpu_steps := 0
	var human_denied := 0
	var cpu_denied := 0
	game.mobile_move=Vector2.RIGHT
	game.cpu_draw_travelling=true
	game.cpu_path=PackedVector3Array([Vector3(-3,FLOOR_Y+1.13,0)])
	game.cpu_route_index=0
	for tick in range(100):
		var before_h := human.position
		var before_c := cpu.position
		game._physics_process(DT)
		var rh: Dictionary = game.human_contact_result
		var rc: Dictionary = game.cpu_contact_result
		_check(not rh.is_empty() and not rc.is_empty(),"Both live controllers use shared transaction")
		if rh.is_empty() or rc.is_empty():
			break
		_check(rh["displacement"].is_equal_approx(human.position-before_h) and rc["displacement"].is_equal_approx(cpu.position-before_c),"Both committed displacements match real bodies")
		_check(Territory3D.can_enter(1,human.position,"DRAWING",1) and Territory3D.can_enter(2,cpu.position,"DRAWING",1),"Actual match territory remains authoritative")
		_check(rh["supported"] and rc["supported"],"Both actors continuously supported")
		if visual_handoff:
			_check(human_rig.terrain_motion_valid and cpu_rig.terrain_motion_valid,"Both actual rigs receive committed motion")
			_check(human_rig.terrain_physical_supported==rh["supported"] and cpu_rig.terrain_physical_supported==rc["supported"],"Physical support handoff matches transaction")
			_check(human_rig.terrain_animation_grounded and cpu_rig.terrain_animation_grounded,"Supported curb ascent stays in grounded animation")
		if rh["stepped"]:
			human_steps+=1
			_check(CharacterStep3D.has_immediate_support(human,Vector3.RIGHT),"Live human step independently supported")
		if rc["stepped"]:
			cpu_steps+=1
			_check(CharacterStep3D.has_immediate_support(cpu,Vector3.LEFT),"Live CPU step independently supported")
		if not rh["accepted"]:
			human_denied+=1
			_check(human.position.is_equal_approx(before_h) and human.velocity==Vector3.ZERO and not rh["stepped"],"Human territory rejection atomic")
		if not rc["accepted"]:
			cpu_denied+=1
			_check(cpu.position.is_equal_approx(before_c) and cpu.velocity==Vector3.ZERO and not rc["stepped"],"CPU territory rejection atomic")
		peak_h=maxf(peak_h,human.position.y)
		peak_c=maxf(peak_c,cpu.position.y)
		drop_h=maxf(drop_h,peak_h-human.position.y)
		drop_c=maxf(drop_c,peak_c-cpu.position.y)
		await physics_frame
		if human_denied>0 and cpu_denied>0:
			break
	_check(human_steps>0 and cpu_steps>0,"Both real controllers climb using candidate")
	_check(human_denied>0 and cpu_denied>0,"Both real territory denials exercised")
	_check(absf(human.position.y-origin_h.y-.18)<.035 and absf(cpu.position.y-origin_c.y-.28)<.035,"Both finish atop curb")
	_check(drop_h<=.008 and drop_c<=.008,"Neither real controller bounces during ascent")
	_check(game.cpu_step_successes>=cpu_steps and game.cpu_step_attempts>=game.cpu_step_successes,"Existing CPU counters remain coherent")
	game.mobile_move=Vector2.ZERO
	game.cpu_draw_travelling=false
	var jump_origin := human.position.y
	var jump_peak := jump_origin
	var air_ticks := 0
	game.mobile_jump=true
	for i in range(65):
		if i==6:
			game.mobile_jump=false
		game._physics_process(DT)
		var rh: Dictionary = game.human_contact_result
		_check(not rh["stepped"],"Real explicit jump cannot be a step")
		air_ticks+=int(not rh["supported"])
		if visual_handoff:
			_check(human_rig.terrain_physical_supported==rh["supported"],"Explicit jump keeps physical support authoritative")
			_check(human_rig.terrain_animation_grounded==rh["supported"],"Explicit jump never uses short-drop gait override")
		jump_peak=maxf(jump_peak,human.position.y)
		await physics_frame
	_check(air_ticks>0 and jump_peak-jump_origin>.30 and game.human_step_motor.motor_supported(human),"Real human jump ascends and lands normally")
	if visual_handoff:
		_check(human_rig.terrain_motion_sequence>65 and cpu_rig.terrain_motion_sequence>65,"Both rigs receive fixed-tick sequence")
		game._revalidate_contact_after_reposition()
		_check(not human_rig.terrain_motion_valid and not cpu_rig.terrain_motion_valid and not human_rig.terrain_jump_episode and not cpu_rig.terrain_jump_episode,"Reposition invalidates presentation state")
	print("SHARED_TERRAIN_REPORT: ",JSON.stringify({"visual_handoff":visual_handoff,"checks":checks,"human_steps":human_steps,"cpu_steps":cpu_steps,"human_denied":human_denied,"cpu_denied":cpu_denied,"human_drop_m":drop_h,"cpu_drop_m":drop_c,"jump_air_ticks":air_ticks,"jump_height_m":jump_peak-jump_origin,"failures":failures}))
	game.queue_free()
	await physics_frame
	await process_frame
	await process_frame
	if failures.is_empty():
		print("CHALK_GAON_3D_SHARED_TERRAIN: PASS")
		quit(0)
	else:
		for issue in failures:
			push_error("SHARED_TERRAIN: "+issue)
		quit(1)
