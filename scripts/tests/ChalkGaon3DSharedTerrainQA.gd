extends SceneTree
## Actual GameWorld3D controllers, production capsules and Territory3D.
## An elevated isolated test platform avoids dependence on decorative
## village geometry. Only the opt-in setting differs from normal startup.
const DT := 1.0/60.0
const FLOOR_Y := 12.0
var failures: Array[String] = []
var checks := 0
var speed_study := false
var speed_candidate := false
var speed_rendered := false
var speed_motion_review := false
var short_fast_blend := false
var slope_leg_priority := false
var jump_arm_study := false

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
	if speed_rendered:
		var visual := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size=size
		visual.mesh=mesh
		var mat := StandardMaterial3D.new()
		mat.albedo_color=Color(.52,.39,.25)
		visual.material_override=mat
		body.add_child(visual)

## Repeat actual human input and actual CPU route on independent lanes.
## The two modes share identical physical fixtures; a long drop must not
## be made into grounded gait, and a short drop never authorizes foot IK.
func _descent_route(game: Node, visual_handoff: bool, long_drop: bool) -> Dictionary:
	var edge_z := 18.0 if long_drop else 8.0
	var rise := .85 if long_drop else .18
	var ground_y := FLOOR_Y
	for x in [-7.0,7.0]:
		_platform(game,Vector3(float(x),ground_y-.2,edge_z+1.0),Vector3(4,.4,8))
		_platform(game,Vector3(float(x),ground_y+rise*.5,edge_z-1.5),Vector3(4,rise,3))
	var human: CharacterBody3D=game.walker
	var cpu: CharacterBody3D=game.cpu_body
	var human_rig := human.get_node("HumanAvatar") as CharacterRig3D
	var cpu_rig := cpu.get_node("CpuAvatar") as CharacterRig3D
	human.position=Vector3(-7,ground_y+rise+.86,edge_z-.8)
	cpu.position=Vector3(7,ground_y+rise+.86,edge_z-.8)
	human.velocity=Vector3.ZERO
	cpu.velocity=Vector3.ZERO
	game.mobile_move=Vector2.ZERO
	game.mobile_jump=false
	game.cpu_draw_travelling=false
	game.cpu_path.clear()
	game.cpu_route_index=0
	game.cpu_speed=1.65
	game._revalidate_contact_after_reposition()
	# Exercise the exact render-process pose consumer at a deterministic
	# cadence here; separate real rendering qualification remains required.
	human_rig.set_process(false)
	cpu_rig.set_process(false)
	await physics_frame
	for i in range(24):
		game._physics_process(DT)
		human_rig._process(DT)
		cpu_rig._process(DT)
		await physics_frame
	_check(game.human_step_motor.motor_supported(human) and game.cpu_step_motor.motor_supported(cpu),"Both descent lanes start physically grounded")
	var origin_h := human.position
	var origin_c := cpu.position
	game.mobile_move=Vector2(0,.33)
	game.cpu_draw_travelling=true
	game.cpu_path=PackedVector3Array([Vector3(7,ground_y+.85,edge_z+3.8)])
	game.cpu_route_index=0
	var h_air := 0
	var c_air := 0
	var h_override := 0
	var c_override := 0
	var h_air_pose := 0
	var c_air_pose := 0
	var h_land_pose := 0
	var c_land_pose := 0
	var trace: Array = []
	for tick in range(120):
		game._physics_process(DT)
		var rh: Dictionary=game.human_contact_result
		var rc: Dictionary=game.cpu_contact_result
		human_rig._process(DT)
		cpu_rig._process(DT)
		var hs: bool=rh["supported"]
		var cs: bool=rc["supported"]
		h_air+=int(not hs)
		c_air+=int(not cs)
		h_air_pose+=int(human_rig.was_airborne)
		c_air_pose+=int(cpu_rig.was_airborne)
		h_land_pose+=int(human_rig.landing_blend>.01)
		c_land_pose+=int(cpu_rig.landing_blend>.01)
		if visual_handoff:
			_check(human_rig.terrain_physical_supported==hs and cpu_rig.terrain_physical_supported==cs,"Descent packets preserve real physical support")
			h_override+=int(not hs and human_rig.terrain_animation_grounded)
			c_override+=int(not cs and cpu_rig.terrain_animation_grounded)
			if not hs:
				_check(human_rig.grounded_foot_count==0 and human_rig.ground_foot_targets==[Vector3.INF,Vector3.INF],"Airborne human never plants proxy feet")
			if not cs:
				_check(cpu_rig.grounded_foot_count==0 and cpu_rig.ground_foot_targets==[Vector3.INF,Vector3.INF],"Airborne CPU never plants proxy feet")
			if long_drop:
				_check(human_rig.terrain_animation_grounded==hs and cpu_rig.terrain_animation_grounded==cs,"Long drop never receives gait override")
		_check(rh["accepted"] and rc["accepted"] and not rh["stepped"] and not rc["stepped"],"Downward route never fabricates ascent or rejection")
		trace.append({"human":[human.position.x,human.position.y,human.position.z],"cpu":[cpu.position.x,cpu.position.y,cpu.position.z],"human_velocity":[human.velocity.x,human.velocity.y,human.velocity.z],"cpu_velocity":[cpu.velocity.x,cpu.velocity.y,cpu.velocity.z],"human_supported":hs,"cpu_supported":cs,"human_native_floor":rh["native_floor"],"cpu_native_floor":rc["native_floor"]})
		await physics_frame
	_check(human.position.z-origin_h.z>2.0 and cpu.position.z-origin_c.z>2.0,"Both actors traverse the actual drop")
	_check(absf(human.position.y-origin_h.y+rise)<.025 and absf(cpu.position.y-origin_c.y+rise)<.025,"Both settle at actual lower floor height")
	_check(h_air>0 and c_air>0 and game.human_step_motor.motor_supported(human) and game.cpu_step_motor.motor_supported(cpu),"Actual airborne descent and landing exercised")
	if visual_handoff:
		if long_drop:
			_check(h_override==0 and c_override==0 and h_air_pose>0 and c_air_pose>0 and h_land_pose>0 and c_land_pose>0,"Long drop retains actual airborne and landing animation")
		else:
			_check(h_override>0 and c_override>0,"Both real short descents exercise gait-only override")
			_check(h_air_pose==0 and c_air_pose==0 and h_land_pose==0 and c_land_pose==0,"Short descent never triggers false jump/landing pose")
	game.mobile_move=Vector2.ZERO
	game.cpu_draw_travelling=false
	human_rig.set_process(true)
	cpu_rig.set_process(true)
	return {"physical_trace":trace,"human_air_ticks":h_air,"cpu_air_ticks":c_air,"human_override_ticks":h_override,"cpu_override_ticks":c_override,"human_air_pose_ticks":h_air_pose,"cpu_air_pose_ticks":c_air_pose,"human_landing_ticks":h_land_pose,"cpu_landing_ticks":c_land_pose}

func _directional_routes(game: Node, rig: CharacterRig3D) -> void:
	var model := rig.production_human as DirectionalHumanCandidate3D
	if model==null:
		_check(false,"Pinned authored human required; fallback cannot qualify")
		return
	var human: CharacterBody3D=game.walker
	_platform(game,Vector3(-20,FLOOR_Y-.2,0),Vector3(10,.4,10))
	game.cpu_draw_travelling=false
	game.mobile_jump=false
	rig.set_process(false)
	var headings := [Vector2(0,-1),Vector2(1,-1),Vector2(1,0),Vector2(1,1),Vector2(0,1),Vector2(-1,1),Vector2(-1,0),Vector2(-1,-1)]
	var expected := ["walk","forward_right","strafe_right","backward_right","backward","backward_left","strafe_left","forward_left"]
	var results: Array = []
	for i in range(headings.size()):
		game.mobile_move=Vector2.ZERO
		human.position=Vector3(-20,FLOOR_Y+.86,0)
		human.velocity=Vector3.ZERO
		game.yaw=0.0
		rig.rotation.y=0.0
		rig.focus_left=0.0
		rig.cancel_writing()
		game._revalidate_contact_after_reposition()
		await physics_frame
		for settle in range(24):
			game._physics_process(DT)
			rig._process(DT)
			await physics_frame
		var heading: Vector2=headings[i]
		game.mobile_move=heading.normalized()*.33
		var origin := human.position
		for tick in range(45):
			game._physics_process(DT)
			var pose_before := human.global_transform
			rig._process(DT)
			_check(human.global_transform.is_equal_approx(pose_before),"Authored pose cannot move authoritative capsule")
			for bone in range(model.skeleton.get_bone_count()):
				var q := model.skeleton.get_bone_pose_rotation(bone)
				_check(q.is_finite() and q.is_normalized(),"Authored local rotation finite and normalized")
			await physics_frame
		var travel := human.position-origin
		var world_heading := Vector3(heading.x,0,heading.y).normalized()
		_check(travel.dot(world_heading)>.8 and game.human_step_motor.motor_supported(human),"Actual input moves in requested direction")
		_check(model.driver.state==expected[i],"Expected settled authored direction: "+str(expected[i])+" actual "+model.driver.state)
		_check(absf(rig.global_rotation.y)<.02,"Independent view facing retained")
		results.append({"expected":expected[i],"state":model.driver.state,"travel":[travel.x,travel.y,travel.z]})
	game.mobile_move=Vector2.ZERO
	rig.set_process(true)
	print("LIVE_DIRECTIONAL_REPORT: ",JSON.stringify({"states":results,"authored_updates":model.authored_updates,"bones":model.skeleton.get_bone_count(),"skins":model.mesh_count}))

## The existing eight-way fixture is at the authored walking speed.
## Independently exercise the shipped 5m/s input and 8m/s sprint speeds.
## Record actual weighted-sole world drift; no low-speed result may be
## represented as full-speed visual quality. This is diagnostic evidence,
## not a waiver or a new numerical acceptance threshold.
func _full_speed_diagnostic(game: Node,rig: CharacterRig3D) -> void:
	var model := rig.production_human as DirectionalHumanCandidate3D
	if model==null:
		_check(false,"Full speed diagnostic requires exact human")
		return
	_check(model.full_speed_enabled==speed_candidate and model.driver.fast_transition_study==short_fast_blend and model.slope_leg_priority_study==slope_leg_priority and model.jump_arm_study==jump_arm_study,"Exact full-speed refinement profile, no fallback")
	var human: CharacterBody3D=game.walker
	var center := Vector3(-35,FLOOR_Y,0)
	_platform(game,center-Vector3.UP*.2,Vector3(24 if speed_study else 17,.4,24 if speed_study else 17))
	var headings := [Vector2(0,-1),Vector2(1,-1),Vector2.RIGHT,Vector2(1,1),Vector2(0,1),Vector2(-1,1),Vector2.LEFT,Vector2(-1,-1)]
	var expected := ["jog","forward_right","strafe_right","backward_right","backward","backward_left","strafe_left","forward_left"]
	var result: Array=[]
	var speed_headings := ["forward","forward_right","right","backward_right","backward","backward_left","left","forward_left"]
	rig.set_process(false)
	for sprint in [false,true]:
		var shift := InputEventKey.new()
		shift.keycode=KEY_SHIFT
		shift.physical_keycode=KEY_SHIFT
		shift.pressed=sprint
		Input.parse_input_event(shift)
		await process_frame
		# Input.parse_input_event is queued; verify the held state during
		# actual settled motor ticks, not on the submission frame.
		for i in range(headings.size()):
			game.mobile_move=Vector2.ZERO
			game.mobile_jump=false
			game.cpu_draw_travelling=false
			human.position=center+Vector3.UP*.86
			human.velocity=Vector3.ZERO
			game.yaw=0.0
			rig.rotation.y=0.0
			rig.focus_left=0.0
			rig.cancel_writing()
			game._revalidate_contact_after_reposition()
			await physics_frame
			for settle in range(24):
				game._physics_process(DT)
				rig._process(DT)
				await physics_frame
			game.mobile_move=(headings[i] as Vector2).normalized()
			var prior: Array[PackedVector3Array]=[]
			var sum_speed := 0.0
			var sum_drift := 0.0
			var count := 0
			var frames := 0
			var peak_penetration := 0.0
			var max_pose_step := 0.0
			var prior_pose: Array[Quaternion]=[]
			var trace: Array=[]
			var settled_peak := 0.0
			var peak_bone := ""
			var peak_frame := -1
			var peak_clip := ""
			var peak_position := 0.0
			var prior_raw: Array[Dictionary]=[]
			var raw_peak := 0.0
			var raw_peak_bone := ""
			var phase_pairs := 0
			var phase_drift := 0.0
			var phase_vector := Vector3.ZERO
			var phase_debug: Array=[]
			var prior_phase := -1.0
			var near_frames := 0
			var total_ticks := 80 if speed_study else 50
			for tick in range(total_ticks):
				game._physics_process(DT)
				var pose_before := human.global_transform
				rig._process(DT)
				_check(human.global_transform.is_equal_approx(pose_before) and game.human_step_motor.motor_supported(human),"Full speed physics remains authoritative and supported")
				var pose: Array[Quaternion]=[]
				for bone in range(model.skeleton.get_bone_count()):
					var q := model.skeleton.get_bone_pose_rotation(bone)
					_check(q.is_finite() and q.is_normalized(),"Full speed bone rotation finite")
					if prior_pose.size()>bone:
						var step := q.angle_to(prior_pose[bone])
						max_pose_step=maxf(max_pose_step,step)
						if tick>=30 and step>settled_peak:
							settled_peak=step
							peak_bone=model.skeleton.get_bone_name(bone)
							peak_frame=tick
							peak_clip=str(model.player.current_animation)
							peak_position=model.player.current_animation_position
					pose.append(q)
				prior_pose=pose
				var raw: Array[Dictionary]=model.driver.snapshot_raw
				if tick>=30 and raw.size()==prior_raw.size():
					for bone in range(raw.size()):
						var q: Quaternion=raw[bone]["q"]
						var before: Quaternion=prior_raw[bone]["q"]
						var step := q.angle_to(before)
						if step>raw_peak:
							raw_peak=step
							raw_peak_bone=model.skeleton.get_bone_name(bone)
				prior_raw=raw.duplicate(true)
				var phase := fposmod(model.player.current_animation_position/maxf(.001,model.player.current_animation_length),1.0)
				var points := model.weighted_contact.sole_world_points()
				if tick>=30:
					_check(Input.is_key_pressed(KEY_SHIFT)==sprint,"Actual sprint input state during measured movement")
					_check(model.player.current_animation==model.driver.clips[model.driver.state],"Actual player clip matches declared driver state")
					var v: Vector3=human.get_meta("actual_planar_velocity")
					sum_speed+=Vector2(v.x,v.z).length()
					frames+=1
					var before_pairs := count
					if points.size()==2 and prior.size()==2:
						for side in range(2):
							for j in range(points[side].size()):
								var now: Vector3=points[side][j]
								var old: Vector3=prior[side][j]
								peak_penetration=maxf(peak_penetration,FLOOR_Y-now.y)
								# Same vertex, both frames close to the verified
								# flat floor. Unlike ankle drift this is skin data.
								if absf(now.y-FLOOR_Y)<=.025 and absf(old.y-FLOOR_Y)<=.025:
									sum_drift+=Vector2(now.x-old.x,now.z-old.z).length()/DT
									count+=1
								if speed_candidate and prior_phase>=0.0:
									var foot_phase := fposmod(phase+float(side)*.5,1.0)
									var old_phase := fposmod(prior_phase+float(side)*.5,1.0)
									if foot_phase<(.24 if sprint else .30) and old_phase<(.24 if sprint else .30) and foot_phase>old_phase:
										phase_pairs+=1
										phase_drift+=Vector2(now.x-old.x,now.z-old.z).length()/DT
										phase_vector+=(now-old)/DT
					near_frames+=int(count>before_pairs)
					if speed_study and (i==0 or i==4):
						var left := model.skeleton.to_global(model._bone("leftfoot").origin)
						var right := model.skeleton.to_global(model._bone("rightfoot").origin)
						phase_debug.append({"tick":tick,"phase":phase,"actor":[human.position.x,human.position.y,human.position.z],"velocity":[v.x,v.y,v.z],"rig_yaw":rig.global_rotation.y,"model_yaw":model.global_rotation.y,"model_forward":[-model.global_basis.z.x,-model.global_basis.z.y,-model.global_basis.z.z],"left":[left.x,left.y,left.z],"right":[right.x,right.y,right.z],"leg_weight":model.leg_pose_weight,"hips_basis_x":[model._bone("hips").basis.x.x,model._bone("hips").basis.x.y,model._bone("hips").basis.x.z],"hips_basis_z":[model._bone("hips").basis.z.x,model._bone("hips").basis.z.y,model._bone("hips").basis.z.z],"snapshot_remaining":model.driver.snapshot_source.size(),"focus":rig.focus_left,"contact":rig.contact_active,"pose":rig.pose})
				if speed_study:
					trace.append([human.position.x,human.position.y,human.position.z,human.velocity.x,human.velocity.y,human.velocity.z,game.human_contact_result["supported"]])
				if speed_rendered and tick in [36,47,58,69,79]:
					game._update_player_camera(DT,true)
					_check(game.camera_rig.view_valid and rig.visible,"Actual speed camera valid")
					await RenderingServer.frame_post_draw
					var img := root.get_texture().get_image()
					_check(img!=null and not img.is_empty() and img.save_png("res://full-speed-frames/%s_%02d_%02d.png" % ["sprint" if sprint else "run",i,tick])==OK,"Full-speed rendered frame")
				prior=points
				prior_phase=phase
				await physics_frame
			var target := 8.0 if sprint else 5.0
			_check(frames==total_ticks-30 and absf(sum_speed/float(frames)-target)<.05,"Actual full gameplay speed reached")
			var expected_state := ("sprint_" if sprint else "run_")+str(speed_headings[i]) if speed_candidate else str(expected[i])
			_check(model.driver.state==expected_state,"Full speed authored direction selected: "+expected_state)
			result.append({"sprint":sprint,"heading":speed_headings[i],"state":model.driver.state,"mean_speed_mps":sum_speed/float(frames),"playback_rate":model.driver.rate,"near_floor_vertex_pairs":count,"near_floor_frames":near_frames,"measured_frames":frames,"mean_vertex_drift_mps":sum_drift/maxi(1,count) if count>0 else -1.0,"peak_penetration_m":peak_penetration,"max_pose_step_rad":max_pose_step,"settled_pose_step_rad":settled_peak,"peak_bone":peak_bone,"peak_frame":peak_frame,"peak_clip":peak_clip,"peak_clip_position":peak_position,"raw_pose_step_rad":raw_peak,"raw_peak_bone":raw_peak_bone,"phase_pairs":phase_pairs,"phase_drift_mps":phase_drift/maxi(1,phase_pairs) if phase_pairs>0 else -1.0,"phase_velocity":[phase_vector.x/maxi(1,phase_pairs),phase_vector.y/maxi(1,phase_pairs),phase_vector.z/maxi(1,phase_pairs)],"phase_debug":phase_debug,"trace":trace})
	var release := InputEventKey.new()
	release.keycode=KEY_SHIFT
	release.physical_keycode=KEY_SHIFT
	release.pressed=false
	Input.parse_input_event(release)
	game.mobile_move=Vector2.ZERO
	rig.set_process(true)
	var diagnostics: Array=[]
	for row in result:
		var compact: Dictionary=row.duplicate()
		compact.erase("trace")
		compact.erase("phase_debug")
		diagnostics.append(compact)
	print("LIVE_FULL_SPEED_DIAGNOSTIC: ",JSON.stringify(diagnostics))
	if speed_study:
		var transitions := await _speed_transitions(game,rig)
		var terrain: Array=[]
		for sprint in [false,true]:
			for route in ["uphill","downhill","step_up","step_down"]:
				terrain.append(await _speed_terrain_route(game,rig,route,sprint))
		var out := OS.get_environment("FULL_SPEED_REPORT")
		if not out.is_empty():
			var file := FileAccess.open(out,FileAccess.WRITE)
			_check(file!=null,"Full speed evidence file")
			if file!=null:
				file.store_string(JSON.stringify({"candidate":speed_candidate,"short_fast_blend":short_fast_blend,"slope_leg_priority":slope_leg_priority,"jump_arm_study":jump_arm_study,"routes":result,"transitions":transitions,"terrain":terrain}))
				file.close()

func _set_shift(pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode=KEY_SHIFT
	event.physical_keycode=KEY_SHIFT
	event.pressed=pressed
	Input.parse_input_event(event)

## Read back actual final visible geometry, not the solver's own report.
## Null means unverified, never zero clearance. Retain every physical tick
## so a momentary lift/float cannot disappear in an aggregate.
func _speed_pose_witness(model: DirectionalHumanCandidate3D,actor: CharacterBody3D,supported: bool) -> Dictionary:
	var clearances: Array=[]
	var audit_clearances: Array=[]
	if supported:
		for points in model.weighted_contact.sole_world_points():
			var foot := model.weighted_support.sample_foot(actor,points,true,actor.position.y-.85)
			clearances.append(float(foot["clearance"]) if foot.get("supported",false) else null)
			var audit := model.weighted_support.sample_foot(actor,points,true,actor.position.y-.85,false,true)
			audit_clearances.append(float(audit["clearance"]) if audit.get("supported",false) else null)
	var lift := model.grounding_lift+model.full_speed_residual_lift
	var offset := model.position.y-model.base_y
	_check(is_finite(lift) and is_finite(offset),"Full-speed finite visual root")
	_check(lift>=0.0 and lift<=.200001,"Full-speed bounded visual lift")
	if not supported:
		_check(lift==0.0,"No standing or residual lift in air")
	return {"supported":supported,"clearances":clearances,"audit_clearances":audit_clearances,"root_offset_m":offset,"total_lift_m":lift,"residual_lift_m":model.full_speed_residual_lift,"clip":model.driver.state,"clip_phase":fposmod(model.player.current_animation_position/maxf(.001,model.player.current_animation_length),1.0),"blend_elapsed_s":model.driver.snapshot_elapsed,"blend_duration_s":model.driver.snapshot_duration,"blend_active":not model.driver.snapshot_source.is_empty()}

## Final evaluated shoulder/elbow/wrist geometry, independent of the
## candidate's requested arm direction. Normalize by actual arm lengths.
func _jump_arm_witness(model: DirectionalHumanCandidate3D,rig: CharacterRig3D) -> Dictionary:
	model.skeleton.force_update_all_bone_transforms()
	var lateral := rig.global_basis.x.normalized()
	var arms: Array[Dictionary]=[]
	for side in ["left","right"]:
		var shoulder := model.skeleton.to_global(model._bone(side+"arm").origin)
		var elbow := model.skeleton.to_global(model._bone(side+"forearm").origin)
		var wrist := model.skeleton.to_global(model._bone(side+"hand").origin)
		var upper := elbow-shoulder
		var lower := wrist-elbow
		var length := upper.length()+lower.length()
		_check(shoulder.is_finite() and elbow.is_finite() and wrist.is_finite() and upper.length()>.05 and lower.length()>.05,"Actual jump arm finite segments")
		arms.append({"side":side,"upper_m":upper.length(),"lower_m":lower.length(),"lateral_reach":absf((wrist-shoulder).dot(lateral))/maxf(.001,length),"upper_lateral":absf(upper.normalized().dot(lateral)),"lower_lateral":absf(lower.normalized().dot(lateral))})
	return {"arms":arms,"carrying":bool(rig.get("carrying_chalk")),"weight":model.jump_arm_weight}

func _speed_capture(game: Node,rig: CharacterRig3D,label: String,save_sample: bool=true,save_motion: bool=false) -> void:
	game._update_player_camera(DT,true)
	_check(game.camera_rig.view_valid and rig.visible,"Actual transition/terrain camera valid")
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	_check(img!=null and not img.is_empty(),"Full-speed rendered image")
	if img==null or img.is_empty():
		return
	if save_sample:
		_check(img.save_png("res://full-speed-frames/"+label+".png")==OK,"Full-speed transition/terrain rendered frame")
	if save_motion:
		_check(img.save_png("res://full-speed-motion/"+label+".png")==OK,"Full-speed continuous motion frame")

## No teleports between stages: actual acceleration, reversal, sprint
## entry/exit, stop, crouch and explicit jump/land are one continuous route.
func _speed_transitions(game: Node,rig: CharacterRig3D) -> Dictionary:
	var actor: CharacterBody3D=game.walker
	var model := rig.production_human as DirectionalHumanCandidate3D
	rig.set_process(false)
	game.mobile_move=Vector2.ZERO
	game.mobile_jump=false
	_set_shift(false)
	actor.position=Vector3(-35,FLOOR_Y+.86,0)
	actor.velocity=Vector3.ZERO
	game.yaw=0.0
	rig.rotation.y=0.0
	rig.focus_left=0.0
	rig.cancel_writing()
	game._revalidate_contact_after_reposition()
	await physics_frame
	for i in range(24):
		game._physics_process(DT)
		rig._process(DT)
		await physics_frame
	var stages := [
		["walk",Vector2(0,-.33),false,30],
		["run",Vector2(0,-1),false,35],
		["sprint",Vector2(0,-1),true,35],
		["right",Vector2.RIGHT,true,35],
		["backward",Vector2(0,1),true,35],
		["left",Vector2.LEFT,true,35],
		["run_diagonal",Vector2(-1,1).normalized(),false,35],
		["stop",Vector2.ZERO,false,35],
		["crouch",Vector2(0,-1),false,35],
		["crouch_sprint",Vector2(0,1),true,35],
		["crouch_stop",Vector2.ZERO,false,25],
		["jump",Vector2.ZERO,false,70]]
	var trace: Array=[]
	var reports: Array=[]
	var previous: Array[Quaternion]=[]
	var peak := 0.0
	var air_ticks := 0
	var all_states: Dictionary={}
	for entry in stages:
		var label: String=entry[0]
		game.mobile_move=entry[1]
		_set_shift(bool(entry[2]))
		if label=="crouch" or label=="jump":
			game._toggle_crouch()
		var states: Dictionary={}
		var stage_peak := 0.0
		var stage_bone := ""
		var stage_penetration := 0.0
		var stage_samples := 0
		var witnesses: Array=[]
		for i in range(int(entry[3])):
			if label=="jump":
				game.mobile_jump=i<6
			game._physics_process(DT)
			var body := actor.global_transform
			rig._process(DT)
			_check(actor.global_transform.is_equal_approx(body),"Transition presentation cannot move actor")
			var physical_supported: bool=game.human_contact_result["supported"]
			air_ticks+=int(not physical_supported and label=="jump")
			if not physical_supported:
				_check(model.grounding_lift==0.0,"No ground correction in air")
			var pose: Array[Quaternion]=[]
			for bone in range(model.skeleton.get_bone_count()):
				var q := model.skeleton.get_bone_pose_rotation(bone)
				_check(q.is_finite() and q.is_normalized(),"Transition finite pose")
				if previous.size()>bone:
					var step := previous[bone].angle_to(q)
					if step>stage_peak:
						stage_peak=step
						stage_bone=model.skeleton.get_bone_name(bone)
					peak=maxf(peak,step)
				pose.append(q)
			previous=pose
			states[model.driver.state]=int(states.get(model.driver.state,0))+1
			all_states[model.driver.state]=int(all_states.get(model.driver.state,0))+1
			var witness := _speed_pose_witness(model,actor,physical_supported)
			if label=="jump":
				witness["jump_arms"]=_jump_arm_witness(model,rig)
			witnesses.append(witness)
			for clearance in witness["clearances"]:
				if clearance!=null:
					stage_samples+=1
					stage_penetration=maxf(stage_penetration,-float(clearance))
			trace.append([actor.position.x,actor.position.y,actor.position.z,actor.velocity.x,actor.velocity.y,actor.velocity.z,physical_supported])
			var sample_frame := speed_rendered and i in [0,int(float(entry[3])*.5),int(entry[3])-1]
			var motion_frame := speed_motion_review and label in ["left","jump"]
			if sample_frame or motion_frame:
				await _speed_capture(game,rig,"transition_%s_%02d" % [label,i],sample_frame,motion_frame)
			await physics_frame
		reports.append({"stage":label,"states":states,"peak_pose_step_rad":stage_peak,"peak_bone":stage_bone,"peak_penetration_m":stage_penetration,"coherent_samples":stage_samples,"witnesses":witnesses})
	_check(not game.crouched and game.human_step_motor.motor_supported(actor) and air_ticks>0,"Transition crouch release and actual jump/landing")
	for state in ["walk","crouch_walk","crouch_idle","idle","takeoff","air","land"]:
		_check(all_states.has(state),"Transition actual state "+state)
	if speed_candidate:
		for state in ["run_forward","sprint_forward","sprint_right","sprint_backward","sprint_left","run_backward_left"]:
			_check(all_states.has(state),"Transition full-speed state "+state)
	game.mobile_jump=false
	game.mobile_move=Vector2.ZERO
	_set_shift(false)
	rig.set_process(true)
	var compact: Array=[]
	for report in reports:
		var row: Dictionary=report.duplicate()
		row.erase("witnesses")
		compact.append(row)
	print("LIVE_SPEED_TRANSITIONS: ",JSON.stringify({"stages":compact,"peak_pose_step_rad":peak,"air_ticks":air_ticks}))
	return {"stages":reports,"trace":trace,"peak_pose_step_rad":peak,"air_ticks":air_ticks}

func _terrain_box(parent: Node3D, at: Vector3, size: Vector3, tilt: float=0.0) -> void:
	var body := StaticBody3D.new()
	body.collision_layer=1
	body.collision_mask=0
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size=size
	collider.shape=shape
	body.add_child(collider)
	parent.add_child(body)
	body.position=at
	body.rotation.z=tilt
	if speed_rendered:
		# Render the exact collision box, including its tilt and curb height.
		var visual := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size=size
		visual.mesh=mesh
		var material := StandardMaterial3D.new()
		material.albedo_color=Color(.52,.39,.25)
		visual.material_override=material
		body.add_child(visual)

## Actual high-speed 20 degree ramps and 18cm curbs, independent static
## support readback. Separate elevated geometry avoids decorative obstacles.
func _speed_terrain_route(game: Node,rig: CharacterRig3D,route: String,sprint: bool) -> Dictionary:
	var actor: CharacterBody3D=game.walker
	var model := rig.production_human as DirectionalHumanCandidate3D
	var fixture := Node3D.new()
	game.add_child(fixture)
	var center := Vector3(-20,18,0)
	var reverse := route in ["downhill","step_down"]
	var ramp := route in ["uphill","downhill"]
	var direction := -1.0 if reverse else 1.0
	var x := 5.0 if reverse else -5.0
	var ground := 0.0
	if ramp:
		var tilt := deg_to_rad(20.0)
		var normal := Vector3(-sin(tilt),cos(tilt),0)
		_terrain_box(fixture,center-normal*.2,Vector3(16,.4,6),tilt)
		ground=x*tan(tilt)
	else:
		_terrain_box(fixture,center-Vector3.UP*.2,Vector3(16,.4,6))
		_terrain_box(fixture,center+Vector3(4,.09,0),Vector3(8,.18,6))
		ground=.18 if reverse else 0.0
	rig.set_process(false)
	game.mobile_move=Vector2.ZERO
	game.mobile_jump=false
	_set_shift(sprint)
	actor.position=center+Vector3(x,ground+.86,0)
	actor.velocity=Vector3.ZERO
	game.yaw=PI/2.0 if reverse else -PI/2.0
	rig.rotation.y=game.yaw
	rig.focus_left=0.0
	rig.cancel_writing()
	game._revalidate_contact_after_reposition()
	await physics_frame
	for i in range(24):
		game._physics_process(DT)
		rig._process(DT)
		await physics_frame
	var start := actor.position
	var trace: Array=[]
	var peak := 0.0
	var samples := 0
	var unsupported := 0
	var max_step := 0.0
	var previous: Array[Quaternion]=[]
	var witnesses: Array=[]
	game.mobile_move=Vector2(0,-1)
	for i in range(80):
		game._physics_process(DT)
		var body := actor.global_transform
		rig._process(DT)
		_check(actor.global_transform.is_equal_approx(body),"High-speed terrain cannot move physical body")
		var supported: bool=game.human_contact_result["supported"]
		unsupported+=int(not supported)
		var witness := _speed_pose_witness(model,actor,supported)
		witnesses.append(witness)
		for clearance in witness["clearances"]:
			if clearance!=null:
				samples+=1
				peak=maxf(peak,-float(clearance))
		if not supported:
			_check(model.grounding_lift==0.0,"High-speed terrain no lift in air")
		var pose: Array[Quaternion]=[]
		for bone in range(model.skeleton.get_bone_count()):
			var q := model.skeleton.get_bone_pose_rotation(bone)
			_check(q.is_finite() and q.is_normalized(),"High-speed terrain finite pose")
			if previous.size()>bone:
				max_step=maxf(max_step,q.angle_to(previous[bone]))
			pose.append(q)
		previous=pose
		trace.append([actor.position.x,actor.position.y,actor.position.z,actor.velocity.x,actor.velocity.y,actor.velocity.z,supported])
		var sample_frame := speed_rendered and i in [0,20,40]
		var motion_frame := speed_motion_review and sprint and ramp
		if sample_frame or motion_frame:
			await _speed_capture(game,rig,"terrain_%s_%s_%02d" % [route,"sprint" if sprint else "run",i],sample_frame,motion_frame)
		if (actor.position.x-start.x)*direction>=8.5:
			break
		await physics_frame
	var moved := actor.position-start
	_check(moved.x*direction>4.0,"High-speed terrain traversed actual route "+route)
	_check(game.human_step_motor.motor_supported(actor),"High-speed terrain ends supported "+route)
	if ramp:
		_check(moved.y*direction>.8,"Actual high-speed slope elevation")
	else:
		_check(absf(moved.y-direction*.18)<.035,"Actual high-speed curb elevation")
	var report := {"route":route,"sprint":sprint,"trace":trace,"witnesses":witnesses,"peak_penetration_m":peak,"coherent_samples":samples,"unsupported_ticks":unsupported,"peak_pose_step_rad":max_step,"displacement":[moved.x,moved.y,moved.z]}
	print("LIVE_SPEED_TERRAIN: ",JSON.stringify({"route":route,"sprint":sprint,"peak_penetration_m":peak,"samples":samples,"unsupported":unsupported,"peak_pose_step_rad":max_step}))
	game.mobile_move=Vector2.ZERO
	_set_shift(false)
	rig.set_process(true)
	fixture.queue_free()
	await physics_frame
	await physics_frame
	return report

func _touch_event(index: int,point: Vector2,pressed: bool,canceled: bool=false) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.index=index
	event.position=point
	event.pressed=pressed
	event.canceled=canceled
	return event

## Exercise the same live scene and touch handlers, with two distinct
## fingers, compare accepted motion against real keyboard Shift input.
## No claim of physical touchscreen latency or ergonomic acceptance.
func _mobile_sprint_parity(game: Node,rig: CharacterRig3D) -> void:
	var actor: CharacterBody3D=game.walker
	game._make_touch_controls(true)
	game.drawing_mode=false
	game._update_mobile_buttons()
	await process_frame
	var button := game.mobile_buttons.get("SPRINT") as Button
	if button==null:
		_check(false,"Touch sprint control installed")
		return
	var touch_point := button.get_global_rect().get_center()
	_check(button.visible and not button.disabled and button.get_global_rect().size.x>=90.0,"Touch sprint visible and sized")
	var reports: Array=[]
	rig.set_process(false)
	for touch in [false,true]:
		game._reset_match_input()
		_set_shift(false)
		Input.flush_buffered_events()
		await process_frame
		actor.position=Vector3(-35,FLOOR_Y+.86,0)
		actor.velocity=Vector3.ZERO
		game.yaw=0.0
		rig.rotation.y=0.0
		rig.focus_left=0.0
		rig.cancel_writing()
		await physics_frame
		game._revalidate_contact_after_reposition()
		for i in range(24):
			game._physics_process(DT)
			rig._process(DT)
			await physics_frame
		var start := Vector2(90,200)
		if touch:
			game._unhandled_input(_touch_event(4,start,true))
			var drag := InputEventScreenDrag.new()
			drag.index=4
			drag.position=start+Vector2(0,-75)
			drag.relative=Vector2(0,-75)
			game._unhandled_input(drag)
			game._input(_touch_event(5,touch_point,true))
			_check(game.mobile_move_touch==4 and game.mobile_sprint_touch==5 and game.mobile_move.is_equal_approx(Vector2(0,-1)),"Independent touch movement and sprint fingers")
			game._input(_touch_event(6,touch_point,false))
			_check(game.mobile_sprint_touch==5,"Unowned release cannot cancel sprint")
		else:
			game.mobile_move=Vector2(0,-1)
			_set_shift(true)
			Input.flush_buffered_events()
		# Both arms begin at the same explicit input-delivery boundary.
		# Flush the real Input queue rather than relying on process_frame ordering.
		Input.flush_buffered_events()
		_check((game.mobile_sprint_touch>=0 if touch else Input.is_key_pressed(KEY_SHIFT)),"Sprint acquired before first motor tick")
		var trace: Array=[]
		var peak := 0.0
		for i in range(65):
			if i==40:
				if touch:
					game._input(_touch_event(5,touch_point+Vector2(0,200),false))
					_check(game.mobile_sprint_touch<0 and game.mobile_move_touch==4,"Release outside sprint preserves steering")
				else:
					_set_shift(false)
					Input.flush_buffered_events()
				Input.flush_buffered_events()
				_check(game.mobile_sprint_touch<0 and not Input.is_key_pressed(KEY_SHIFT),"Sprint released before motor tick")
			var held: bool = int(game.mobile_sprint_touch)>=0 if touch else Input.is_key_pressed(KEY_SHIFT)
			_check(held==(i<40),"Sprint input state at motor tick %d" % i)
			game._physics_process(DT)
			rig._process(DT)
			var accepted: Vector3=actor.get_meta("actual_planar_velocity",Vector3.ZERO)
			peak=maxf(peak,Vector2(accepted.x,accepted.z).length())
			var model := rig.production_human as DirectionalHumanCandidate3D
			trace.append([actor.position.x,actor.position.y,actor.position.z,actor.velocity.x,actor.velocity.y,actor.velocity.z,model.driver.state])
			await physics_frame
		_check(peak>=7.90 and peak<=8.01,"Touch/keyboard reaches same legal sprint speed")
		reports.append({"peak_mps":peak,"trace":trace})
		game._reset_match_input()
		_set_shift(false)
		Input.flush_buffered_events()
		await process_frame
	rig.set_process(true)
	var differences: Array=[]
	var maximum_position_delta := 0.0
	var maximum_velocity_delta := 0.0
	var state_mismatches := 0
	if reports.size()==2:
		for i in range(reports[0]["trace"].size()):
			var keyboard: Array=reports[0]["trace"][i]
			var mobile: Array=reports[1]["trace"][i]
			var pd := Vector3(keyboard[0],keyboard[1],keyboard[2]).distance_to(Vector3(mobile[0],mobile[1],mobile[2]))
			var vd := Vector3(keyboard[3],keyboard[4],keyboard[5]).distance_to(Vector3(mobile[3],mobile[4],mobile[5]))
			maximum_position_delta=maxf(maximum_position_delta,pd)
			maximum_velocity_delta=maxf(maximum_velocity_delta,vd)
			state_mismatches+=int(keyboard[6]!=mobile[6])
			if keyboard!=mobile:
				differences.append({"tick":i,"keyboard":keyboard,"touch":mobile})
		_check(differences.is_empty(),"Touch/keyboard sprint and release physical and animation trace parity")
	var evidence := {"keyboard_peak_mps":reports[0]["peak_mps"],"touch_peak_mps":reports[1]["peak_mps"],"trace_ticks":reports[0]["trace"].size(),"trace_equal":differences.is_empty(),"maximum_position_delta_m":maximum_position_delta,"maximum_velocity_delta_mps":maximum_velocity_delta,"state_mismatches":state_mismatches,"differences":differences}
	var output := FileAccess.open("res://speed-touch-parity.json",FileAccess.WRITE)
	if output!=null:
		output.store_string(JSON.stringify(evidence))
		output.close()
	# Reset and cancellation boundaries; no held finger survives a pause,
	# mode switch, focus loss or phase banner.
	game._update_mobile_buttons()
	game._input(_touch_event(5,touch_point,true))
	game._input(_touch_event(5,touch_point,false,true))
	_check(game.mobile_sprint_touch<0,"Canceled sprint touch released")
	game._input(_touch_event(5,touch_point,true))
	_check(game.mobile_sprint_touch==5,"Sprint can reacquire after cancellation")
	game._set_match_paused(true)
	_check(game.mobile_sprint_touch<0,"Pause clears sprint")
	game._input(_touch_event(5,touch_point,true))
	_check(game.mobile_sprint_touch<0,"Paused input cannot acquire sprint")
	game._set_match_paused(false)
	game._update_mobile_buttons()
	game._input(_touch_event(5,touch_point,true))
	game._toggle_drawing()
	_check(game.mobile_sprint_touch<0,"Drawing mode clears sprint")
	game._toggle_drawing()
	game._update_mobile_buttons()
	game._input(_touch_event(5,touch_point,true))
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(game.mobile_sprint_touch<0,"Focus loss clears sprint")
	game._input(_touch_event(5,touch_point,true))
	game.phase_banner_seconds=.1
	game._physics_process(DT)
	_check(game.mobile_sprint_touch<0,"Phase transition clears sprint")
	game.phase_banner_seconds=0.0
	game._reset_match_input()
	evidence.erase("differences")
	print("MOBILE_SPRINT_PARITY: ",JSON.stringify(evidence))
	if speed_rendered:
		await _mobile_sprint_layout(game)

## Inspect the actual control layout at both supported aspect ratios.
## Desktop simulation cannot certify a physical phone's notch or reach.
func _mobile_sprint_layout(game: Node) -> void:
	var overlay := game.get_node_or_null("Mobile3DControls") as CanvasLayer
	_check(overlay!=null,"Touch overlay available for layout")
	if overlay==null:
		return
	var original := root.size
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://speed-touch-layout"))
	for size in [Vector2i(1280,720),Vector2i(720,1280)]:
		root.size=size
		await process_frame
		await process_frame
		game._resize_match_viewport()
		game._update_mobile_buttons()
		await process_frame
		var viewport_rect := root.get_visible_rect()
		var sprint := game.mobile_buttons.get("SPRINT") as Button
		_check(is_instance_valid(sprint) and sprint.is_visible_in_tree(),"Sprint visible in orientation")
		if is_instance_valid(sprint):
			var rect := sprint.get_global_rect()
			_check(viewport_rect.encloses(rect),"Sprint fits visible viewport")
			for key in game.mobile_buttons:
				var other := game.mobile_buttons[key] as Button
				if other!=sprint and other.is_visible_in_tree():
					_check(not rect.intersects(other.get_global_rect()),"Sprint layout no overlapping "+str(key))
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		_check(img!=null and not img.is_empty() and img.save_png("res://speed-touch-layout/%dx%d.png" % [size.x,size.y])==OK,"Touch layout captured")
	root.size=original
	await process_frame
	print("MOBILE_SPRINT_LAYOUT: complete")

func _run() -> void:
	ProjectSettings.set_setting("chalk_gaon/3d_contact_follow_candidate",true)
	var visual_handoff := "--terrain-visual-handoff" in OS.get_cmdline_user_args()
	var directional := "--directional-human-candidate" in OS.get_cmdline_user_args()
	speed_study="--full-speed-study" in OS.get_cmdline_user_args()
	speed_candidate="--full-speed-candidate" in OS.get_cmdline_user_args()
	speed_rendered=speed_study and DisplayServer.get_name()!="headless"
	speed_motion_review=speed_rendered and "--full-speed-motion-review" in OS.get_cmdline_user_args()
	short_fast_blend=speed_candidate and "--short-fast-blend-study" in OS.get_cmdline_user_args()
	slope_leg_priority=speed_candidate and "--slope-leg-priority-study" in OS.get_cmdline_user_args()
	jump_arm_study=speed_candidate and "--jump-arm-study" in OS.get_cmdline_user_args()
	ProjectSettings.set_setting("chalk_gaon/3d_directional_jump_arm_study",jump_arm_study)
	ProjectSettings.set_setting("chalk_gaon/3d_directional_fast_transition_study",short_fast_blend)
	ProjectSettings.set_setting("chalk_gaon/3d_directional_slope_leg_priority_study",slope_leg_priority)
	ProjectSettings.set_setting("chalk_gaon/3d_directional_full_speed",speed_candidate)
	if speed_study:
		for key in ["3d_directional_weighted_contact","3d_directional_grounding_v2","3d_directional_grounding_start","3d_directional_grounding_reset"]:
			ProjectSettings.set_setting("chalk_gaon/"+key,true)
		if speed_rendered:
			root.size=Vector2i(1280,720)
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://full-speed-frames"))
			if speed_motion_review:
				DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://full-speed-motion"))
	ProjectSettings.set_setting("chalk_gaon/3d_terrain_visual_handoff",visual_handoff)
	ProjectSettings.set_setting("chalk_gaon/3d_directional_human_candidate",directional)
	var packed := load("res://scenes/3d/game_world_3d.tscn") as PackedScene
	if packed==null:
		push_error("Shared terrain scene missing")
		quit(1)
		return
	var game = packed.instantiate()
	root.add_child(game)
	await physics_frame
	await process_frame
	if speed_rendered:
		for i in range(180):
			if game.navigation_ready:
				break
			await process_frame
		game._start_ready_match()
		_check(not game.waiting_for_ready and not game.readiness_panel.visible,"Actual ready transition for rendered study")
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
	_check((human_rig.production_human is DirectionalHumanCandidate3D)==directional,"Actual human uses selected skin, not fallback")
	if bool(ProjectSettings.get_setting("chalk_gaon/3d_directional_packaged_asset",false)):
		var qa_status: Dictionary=game.performance_qa.summary()["qa_candidate"]
		_check(bool(qa_status["qualified"]) and bool(qa_status["flags"]["3d_directional_grounding_start"]) and bool(qa_status["flags"]["3d_directional_grounding_reset"]) and bool(qa_status["flags"]["3d_directional_writing_stance"]),"Packaged QA build actually installed and activated all candidate modes")
		var expected_profile: String = ("integrated" if jump_arm_study else "full-speed") if speed_candidate else "candidate"
		_check(str(qa_status["profile"])==expected_profile and bool(qa_status["flags"]["3d_directional_jump_arm_study"])==jump_arm_study,"Exact packaged runtime profile and jump flag")
		if bool(qa_status["qualified"]) and str(qa_status["profile"])==expected_profile:
			print("PACKAGED_QA_PROFILE: ",expected_profile)
	_check(is_instance_valid(cpu_rig.production_robot) and cpu_rig.production_robot.installed and cpu_rig.production_robot._asset_path()==ProductionRobot3D.ROBOT_ASSET,"Actual robot retains original installed asset")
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
	var short_descent := await _descent_route(game,visual_handoff,false)
	var long_descent := await _descent_route(game,visual_handoff,true)
	print("LIVE_TERRAIN_DESCENT_REPORT: ",JSON.stringify({"visual_handoff":visual_handoff,"short":short_descent,"long":long_descent}))
	if directional:
		await _directional_routes(game,human_rig)
		await _full_speed_diagnostic(game,human_rig)
		if "--mobile-sprint-study" in OS.get_cmdline_user_args():
			await _mobile_sprint_parity(game,human_rig)
	print("SHARED_TERRAIN_REPORT: ",JSON.stringify({"visual_handoff":visual_handoff,"checks":checks,"human_steps":human_steps,"cpu_steps":cpu_steps,"human_denied":human_denied,"cpu_denied":cpu_denied,"human_drop_m":drop_h,"cpu_drop_m":drop_c,"jump_air_ticks":air_ticks,"jump_height_m":jump_peak-jump_origin,"failures":failures}))
	# The rendered fixture runs a simulated 60Hz clock, but the audio
	# mixer releases playback on real time. Mirror the independently
	# qualified full-match/writing teardown; retain only weak references.
	# Do not hide shutdown warnings or grant this grace to gameplay.
	var audio_refs: Dictionary={}
	if speed_rendered and is_instance_valid(game.soundscape):
		var sources: Array[Node]=game.soundscape.find_children("*","AudioStreamPlayer3D",true,false)
		sources.append_array(game.soundscape.find_children("*","AudioStreamPlayer",true,false))
		for source in sources:
			if source.stream!=null:
				audio_refs[str(source.name)+"/clip"]=weakref(source.stream)
			if source.has_stream_playback():
				audio_refs[str(source.name)+"/playback"]=weakref(source.get_stream_playback())
	game.queue_free()
	await physics_frame
	await process_frame
	await process_frame
	if speed_rendered:
		var deadline := Time.get_ticks_msec()+350
		while Time.get_ticks_msec()<deadline:
			await process_frame
		var retained: Array[String]=[]
		for key in audio_refs:
			var reference := audio_refs[key] as WeakRef
			if reference.get_ref()!=null:
				retained.append(key)
		print("FULL_SPEED_AUDIO_RELEASE retained=",retained)
		_check(retained.is_empty(),"Rendered full-speed audio released")
	if failures.is_empty():
		print("CHALK_GAON_3D_SHARED_TERRAIN: PASS")
		quit(0)
	else:
		for issue in failures:
			push_error("SHARED_TERRAIN: "+issue)
		quit(1)
