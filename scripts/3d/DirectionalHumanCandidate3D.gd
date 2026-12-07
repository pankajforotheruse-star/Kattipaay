class_name DirectionalHumanCandidate3D
extends ProductionHuman3D
## Separate opt-in live human. The exact qualified GLB is provisioned only
## by the pinned-artifact QA workflow. Never silently replace production art.
const DIRECTIONAL_ASSET := "res://assets/3d/production/human-directional-candidate.glb"
const PACKAGED_ASSET := "res://assets/3d/production/human-directional-candidate.bin"
const FULL_SPEED_ASSET := "res://assets/3d/production/human-full-speed-candidate.glb"
const FULL_SPEED_PACKAGED_ASSET := "res://assets/3d/production/human-full-speed-candidate.bin"
const FULL_SPEED_SHA256 := "d88c7b77e15ec3e9b8a1bbf347cd52bca42315028032e0cee9af3fbb037fce72"
var full_speed_enabled := bool(ProjectSettings.get_setting("chalk_gaon/3d_directional_full_speed",false))
const PACKAGED_SHA256 := "912b6e054433fc961f0ca2ff24589914234de55e59db8fccf986834ddcf8ead1"
var packaged_asset_verified := false
var packaged_asset_digest := ""
var driver := NativeLocomotion3D.new()
var jump_consumed := false
var authored_updates := 0
var action_weight := 0.0
# Separate, default-off visual study for the imported jump arm spread.
var jump_arm_study := bool(ProjectSettings.get_setting("chalk_gaon/3d_directional_jump_arm_study",false))
var jump_arm_weight := 0.0
var jump_arm_previous: Dictionary={}
var jump_arm_releasing: Dictionary={}
# Independently disabled until the actual game-model terrain comparison
# passes. The previously qualified authored flat path stays unchanged.
var weighted_contact_enabled := bool(ProjectSettings.get_setting("chalk_gaon/3d_directional_weighted_contact",false))
# Separate default-off experiment; v1 remains the comparison baseline.
var grounding_v2_enabled := bool(ProjectSettings.get_setting("chalk_gaon/3d_directional_grounding_v2",false))
var grounding_lift := 0.0
# Stationary-to-gait support study. Keep the qualified V2 behavior as control.
var grounding_start_enabled := bool(ProjectSettings.get_setting("chalk_gaon/3d_directional_grounding_start",false))
# Explicit reposition boundary only; never use a stale ground sample or
# bypass the ordinary walking/stopping correction rate.
var grounding_reset_enabled := bool(ProjectSettings.get_setting("chalk_gaon/3d_directional_grounding_reset",false))
var grounding_reset_ticks := 0
var grounding_reset_sequence := -1
var awaiting_terrain_packet := false
var grounding_reset_applied := false
const GROUNDING_MAX_LIFT := .10
# Candidate-only residual clearance guard. Keep the existing stance IK
# and its 10cm root budget unchanged for the reference profile.
const FULL_SPEED_MAX_TOTAL_LIFT := .20
var full_speed_residual_lift := 0.0
var full_speed_previous_total_lift := 0.0
# Separate experiments; neither changes the current candidate default.
var slope_leg_priority_study := bool(ProjectSettings.get_setting("chalk_gaon/3d_directional_slope_leg_priority_study",false))
var weighted_contact := NativeFootContact3D.new()
var weighted_solver := NativeFootLock3D.new()
var weighted_support := NativeTerrainSupport3D.new()
var weighted_chains: Array[Vector3i] = []
var last_weighted_report: Dictionary = {}
var weighted_last_us := 0
# Writing pose adjustment is visual-only. The accepted chalk tip, physical
# body, bone translations/scales and segment lengths remain authoritative.
const WRITE_MAX_LOWER := .22
const WRITE_MAX_LIFT := .12
const WRITE_MAX_WALL_BEND := .50
const WRITE_MAX_FLOOR_BEND := .70
const WRITE_SETTLE_RATE := 3.0
const WRITE_RELEASE_RATE := 1.8
var writing_height_offset := 0.0
var writing_spine_additive := Quaternion.IDENTITY
var writing_pose_report: Dictionary = {}
var writing_leg_additives: Dictionary = {}
# Independent floor-writing posture candidate. The existing physical
# contact arm and accepted chalk samples remain authoritative.
var writing_stance_enabled := bool(ProjectSettings.get_setting("chalk_gaon/3d_directional_writing_stance",false))
# Separate, default-off reach study; the accepted grip and motor stay unchanged.
var writing_reach_study := full_speed_enabled and writing_stance_enabled and bool(ProjectSettings.get_setting("chalk_gaon/3d_directional_writing_reach_study",false))
# Independent default-off lower-body continuity experiment. Cache the
# evaluated local pose, not a quaternion sign chosen against a moving source.
var writing_transition_study := full_speed_enabled and writing_stance_enabled and bool(ProjectSettings.get_setting("chalk_gaon/3d_directional_writing_transition_study",false))
const WRITE_TRANSITION_RATE := 16.0
var writing_transition_previous: Dictionary={}
var writing_transition_active := false
var writing_squat_weight := 0.0
var writing_squat_solved := 0
var writing_neutral_ankles: Array[Basis]=[]
# Full-speed carry fixes an independently observed finger solver flip.
var stable_carry_fingers: Dictionary={}
var stable_carry_basis := Basis.IDENTITY

func _asset_path() -> String:
	if full_speed_enabled:
		return FULL_SPEED_PACKAGED_ASSET if bool(ProjectSettings.get_setting("chalk_gaon/3d_directional_packaged_asset",false)) else FULL_SPEED_ASSET
	return PACKAGED_ASSET if bool(ProjectSettings.get_setting("chalk_gaon/3d_directional_packaged_asset",false)) else DIRECTIONAL_ASSET

## Use the identical GLTFDocument generation path proven with this
## exact asset. The conventional editor importer may rename channels,
## alter ownership or wrap the scene differently.
func _load_model_scene(path: String) -> Node3D:
	if not FileAccess.file_exists(path):
		return null
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var code: Error
	packaged_asset_verified=false
	packaged_asset_digest=""
	if path in [PACKAGED_ASSET,FULL_SPEED_PACKAGED_ASSET]:
		var expected_digest := FULL_SPEED_SHA256 if path==FULL_SPEED_PACKAGED_ASSET else PACKAGED_SHA256
		# The QA APK contains raw bytes, not a second editor-imported GLB.
		# FileAccess works for packed res:// paths; verify before decoding.
		var bytes := FileAccess.get_file_as_bytes(path)
		var hash := HashingContext.new()
		if bytes.is_empty() or hash.start(HashingContext.HASH_SHA256)!=OK or hash.update(bytes)!=OK or hash.finish().hex_encode()!=expected_digest:
			print("LIVE_DIRECTIONAL_PACKAGED_REJECTED: digest mismatch")
			return null
		code=document.append_from_buffer(bytes,path.get_base_dir(),state)
		packaged_asset_verified=code==OK
		if packaged_asset_verified:
			packaged_asset_digest=expected_digest
			print("LIVE_DIRECTIONAL_PACKAGED_ASSET: PASS sha256=",packaged_asset_digest)
	else:
		# Desktop and editor must use the same immutable bytes as Android.
		# A correctly named but changed GLB is not a qualified candidate.
		var digest := FULL_SPEED_SHA256 if path==FULL_SPEED_ASSET else PACKAGED_SHA256
		if FileAccess.get_sha256(path)!=digest:
			print("LIVE_DIRECTIONAL_IMPORT_REJECTED: digest mismatch")
			return null
		code=document.append_from_file(ProjectSettings.globalize_path(path),state)
	if code!=OK:
		print("LIVE_DIRECTIONAL_IMPORT_REJECTED code=",code)
		return null
	return document.generate_scene(state,30) as Node3D

func _clip_aliases() -> Dictionary:
	var aliases := {}
	for key in clips:
		var name := String(key).trim_prefix("cg_")
		if name=="idle_loop":
			aliases["idle"]=key
		elif name=="walk_loop":
			aliases["walk"]=key
	return aliases

func _anatomical_forward() -> Vector3:
	var proxy := get_parent() as Node3D
	var local_basis := proxy.global_basis.inverse()*skeleton.global_basis
	var up := local_basis*(skeleton.get_bone_global_rest(int(bones["head"])).origin-skeleton.get_bone_global_rest(int(bones["hips"])).origin)
	var lateral := local_basis*(skeleton.get_bone_global_rest(int(bones["leftupleg"])).origin-skeleton.get_bone_global_rest(int(bones["rightupleg"])).origin)
	var forward := lateral.cross(up)
	forward.y=0.0
	return forward.normalized() if forward.is_finite() and forward.length_squared()>.00001 else Vector3.ZERO

func install() -> bool:
	if not super.install():
		return false
	var forward := _anatomical_forward()
	if forward==Vector3.ZERO:
		return _install_rejected("degenerate anatomical forward")
	rotation.y-=atan2(-forward.x,-forward.z)
	force_update_transform()
	if _anatomical_forward().dot(Vector3.FORWARD)<.999:
		return _install_rejected("anatomical alignment="+str(_anatomical_forward().dot(Vector3.FORWARD)))
	driver.phase_timing_v2=true
	driver.walk_calibration_v3=true
	driver.fast_transition_study=full_speed_enabled and bool(ProjectSettings.get_setting("chalk_gaon/3d_directional_fast_transition_study",false))
	if not driver.install_eight_way(player,full_speed_enabled):
		return _install_rejected("eight-way clip inventory="+str(player.get_animation_list()))
	if not driver.enable_snapshot_blend(skeleton):
		return _install_rejected("snapshot binding")
	# The writing posture also needs the real visible sole geometry,
	# independently of whether uneven-terrain locomotion IK is enabled.
	if not _install_weighted_contact():
		return _install_rejected("weighted skin sole or leg-chain validation")
	print("LIVE_DIRECTIONAL_HUMAN: installed clips=",driver.clips.size())
	return true

func _uses_authored_locomotion(_proxy: Node3D) -> bool:
	return driver.eight_way_enabled

func _advance_authored_locomotion(proxy: Node3D, delta: float, real: Vector3, writing: bool) -> bool:
	var actor := proxy.get_parent() as CharacterBody3D
	var valid := bool(proxy.get("terrain_motion_valid"))
	# An explicit reposition invalidates native floor flags. Do not burn
	# the spawn grace window (or enter air/land) on presentation-only ticks.
	if awaiting_terrain_packet:
		if not valid:
			current_clip=driver.state
			return true
		awaiting_terrain_packet=false
	var grounded := bool(proxy.get("terrain_animation_grounded")) if valid else actor.is_on_floor()
	var jump_episode := bool(proxy.get("terrain_jump_episode")) if valid else false
	var jumped := jump_episode and not jump_consumed
	jump_consumed=jump_episode
	var velocity := Vector3.ZERO if writing else real
	var crouched := bool(actor.get_meta("crouched",false)) and not writing
	# Only the imported pose is evaluated. Upper-body chalk action remains
	# in ProductionHuman3D's existing contact/carry solve afterwards.
	var ok := driver.update_directional(delta,velocity,proxy.global_rotation.y,grounded,crouched,jumped)
	if ok:
		current_clip=driver.state
		authored_updates+=1
	return ok

func _install_weighted_contact() -> bool:
	var actor := get_parent().get_parent() as CharacterBody3D
	if actor==null:
		return false
	var feet: Array[int]=[int(bones.get("leftfoot",-1)),int(bones.get("rightfoot",-1)),int(bones.get("lefttoebase",-1)),int(bones.get("righttoebase",-1))]
	weighted_chains=[Vector3i(int(bones.get("leftupleg",-1)),int(bones.get("leftleg",-1)),feet[0]),Vector3i(int(bones.get("rightupleg",-1)),int(bones.get("rightleg",-1)),feet[1])]
	for chain in weighted_chains:
		if mini(chain.x,mini(chain.y,chain.z))<0 or skeleton.get_bone_parent(chain.y)!=chain.x or skeleton.get_bone_parent(chain.z)!=chain.y:
			return false
	var meshes: Array[Node]=[]
	for node in find_children("*","MeshInstance3D",true,false):
		var mesh := node as MeshInstance3D
		if mesh.is_visible_in_tree() and mesh.skin!=null:
			meshes.append(mesh)
	if not weighted_contact.install(skeleton,meshes,feet,actor.global_position.y-.85):
		return false
	skeleton.force_update_all_bone_transforms()
	writing_neutral_ankles.clear()
	for chain in weighted_chains:
		writing_neutral_ankles.append(skeleton.get_bone_global_pose(chain.z).basis.orthonormalized())
	return writing_neutral_ankles.size()==2

## The current rig uses a .535m imported arm versus the longer proxy
## reach. The grip IK misses its clamped theoretical target by <1mm;
## correct the actual stance and shoulder, not the physical chalk tip.
func _prepare_authored_writing(proxy: Node3D, delta: float, writing: bool) -> void:
	if not writing and absf(writing_height_offset)<.000001 and writing_spine_additive.angle_to(Quaternion.IDENTITY)<.000001 and writing_leg_additives.is_empty() and writing_squat_weight<=.00001 and not writing_transition_active:
		return
	var actor := proxy.get_parent() as CharacterBody3D
	var supported := bool(proxy.get("terrain_physical_supported")) if bool(proxy.get("terrain_motion_valid")) else actor.is_on_floor()
	var floor_y := actor.global_position.y-.85
	var flat := supported and weighted_support.classify_ground(actor,floor_y)=="flat"
	var contact: Vector3=proxy.get("contact_point")
	var normal: Vector3=proxy.get("contact_normal")
	var squat := writing_stance_enabled and writing and flat and normal.y>.65 and contact.y<actor.global_position.y-.35
	if writing_stance_enabled:
		_apply_writing_squat(proxy,delta,squat,flat)
	if writing_transition_study:
		_smooth_writing_squat(delta,squat,flat)
	var goal_height := 0.0
	# The parent has just reset the model transform and procedural legs.
	# Evaluate this fresh stance, not the preceding rendered pose.
	force_update_transform()
	skeleton.force_update_all_bone_transforms()
	var raw_sole := weighted_contact.sole_heights()
	var raw_support: Array[Dictionary]=[]
	if writing and flat:
		for points in weighted_contact.sole_world_points():
			raw_support.append(weighted_support.sample_foot(actor,points,supported,floor_y,true))
	var feet_verified := raw_support.size()==2
	for item in raw_support:
		feet_verified=feet_verified and bool(item.get("supported",false))
	if writing and flat and feet_verified and raw_sole.is_finite():
		goal_height=clampf(NativeTerrainSupport3D.TARGET_CLEARANCE-minf(float(raw_support[0]["clearance"]),float(raw_support[1]["clearance"])),-WRITE_MAX_LOWER,WRITE_MAX_LIFT)
	var previous_height := writing_height_offset
	var budget := maxf(0.0,delta)*(WRITE_SETTLE_RATE if writing else WRITE_RELEASE_RATE)
	writing_height_offset=move_toward(previous_height,goal_height,budget)
	if writing and flat and feet_verified:
		# Never ease through the measured floor; upward safety is immediate.
		writing_height_offset=maxf(writing_height_offset,goal_height)
	elif writing or not flat:
		# No verified writing plane: do not carry a downward correction
		# over an edge, onto an unknown support, or into the air.
		writing_height_offset=0.0
	elif flat and raw_sole.is_finite():
		writing_height_offset=maxf(writing_height_offset,minf(0.0,clampf(floor_y+.004-minf(raw_sole.x,raw_sole.y),-WRITE_MAX_LOWER,WRITE_MAX_LIFT)))
	position.y+=writing_height_offset
	force_update_transform()
	skeleton.force_update_all_bone_transforms()
	var spine_index := int(bones["spine"])
	var before := skeleton.get_bone_pose_rotation(spine_index)
	var goal := Quaternion.IDENTITY
	var reach_before := 0.0
	var actual_reach := 0.0
	if writing and supported:
		var wrist := proxy.get("right_wrist") as Node3D
		var target := wrist.global_position+wrist.global_basis.y.normalized()*.045
		var pivot := skeleton.to_global(_bone("spine").origin)
		var shoulder := skeleton.to_global(_bone("rightarm").origin)
		var elbow := skeleton.to_global(_bone("rightforearm").origin)
		var hand := skeleton.to_global(_bone("righthand").origin)
		actual_reach=shoulder.distance_to(elbow)+elbow.distance_to(hand)
		reach_before=shoulder.distance_to(target)
		var from := shoulder-pivot
		var toward := target-pivot
		var radius := from.length()
		var distance := toward.length()
		if radius>.01 and distance>.01 and actual_reach>.03:
			var u := from/radius
			var v := toward/distance
			var angle := acos(clampf(u.dot(v),-1.0,1.0))
			var desired_reach := actual_reach-.015
			var desired_angle := acos(clampf((radius*radius+distance*distance-desired_reach*desired_reach)/(2.0*radius*distance),-1.0,1.0))
			var max_bend := WRITE_MAX_FLOOR_BEND if target.y<actor.global_position.y-.35 else WRITE_MAX_WALL_BEND
			if squat:
				max_bend=.48
			var bend := clampf(angle-desired_angle,0.0,max_bend)
			if angle>.00001 and bend>.00001:
				var turn := Quaternion(u,v)
				if u.dot(v)<-.99999:
					var axis := u.cross(Vector3.RIGHT if absf(u.x)<.8 else Vector3.UP).normalized()
					turn=Quaternion(axis,PI)
				# Check the actual evaluated skeleton at every candidate bend,
				# including the original cap: the baseline far-floor torso
				# already violated the head/spine bound. Never infer the
				# final pose solely from a predicted world-space rotation.
				if writing_reach_study and flat and feet_verified:
					var capped_reach: float = sqrt(maxf(0.0,radius*radius+distance*distance-2.0*radius*distance*cos(angle-bend)))
					var extended := bend
					if capped_reach>actual_reach+.005:
						var upper_bend: float = .60 if squat else .72 if normal.y<=.65 and target.y>=actor.global_position.y-.35 else max_bend
						extended=clampf(angle-desired_angle,bend,maxf(bend,upper_bend))
					for fraction in [1.0,.95,.90,.85,.80,.70,.60,.50,.25,0.0]:
						var trial_bend := extended*float(fraction)
						skeleton.set_bone_pose_rotation(spine_index,before)
						skeleton.force_update_all_bone_transforms()
						_align("spine","rightarm",Quaternion.IDENTITY.slerp(turn,trial_bend/angle)*u)
						skeleton.force_update_all_bone_transforms()
						var actual_head := skeleton.to_global(_bone("head").origin)
						var actual_spine := skeleton.to_global(_bone("spine").origin)
						var actual_pelvis := skeleton.to_global(_bone("hips").origin)
						if (actual_head-actual_spine).normalized().dot(Vector3.UP)>=.405 and actual_head.y-actual_pelvis.y>=.245:
							goal=(before.inverse()*skeleton.get_bone_pose_rotation(spine_index)).normalized()
							break
				else:
					var direction := Quaternion.IDENTITY.slerp(turn,bend/angle)*u
					_align("spine","rightarm",direction)
					goal=(before.inverse()*skeleton.get_bone_pose_rotation(spine_index)).normalized()
				skeleton.set_bone_pose_rotation(spine_index,before)
				skeleton.force_update_all_bone_transforms()
	# Keep the original authored/procedural source separate. Release the
	# additive lean instead of freezing a writing pose into the next gait.
	writing_spine_additive=weighted_solver.smooth_rotation_correction(writing_spine_additive,goal,delta)
	if not supported:
		writing_spine_additive=Quaternion.IDENTITY
	if writing_spine_additive.angle_to(Quaternion.IDENTITY)>.000001:
		if not native_rotations.has(spine_index):
			native_rotations[spine_index]=before
		skeleton.set_bone_pose_rotation(spine_index,(before*writing_spine_additive).normalized())
	skeleton.force_update_all_bone_transforms()
	# The procedural torso/leg pose can change the weighted readback after
	# the initial stance estimate. Use the final evaluated pose, before the
	# shared arm/grip solve. Limit the total root change relative to the
	# preceding frame, not relative to the provisional offset.
	var pre_final_sole := weighted_contact.sole_heights()
	if writing and flat and feet_verified and pre_final_sole.is_finite():
		var residual := floor_y+NativeTerrainSupport3D.TARGET_CLEARANCE-minf(pre_final_sole.x,pre_final_sole.y)
		var final_goal := clampf(writing_height_offset+residual,-WRITE_MAX_LOWER,WRITE_MAX_LIFT)
		var final_offset := maxf(final_goal,previous_height-budget)
		final_offset=clampf(final_offset,-WRITE_MAX_LOWER,WRITE_MAX_LIFT)
		position.y+=final_offset-writing_height_offset
		writing_height_offset=final_offset
		force_update_transform()
		skeleton.force_update_all_bone_transforms()
	var before_legs := weighted_contact.sole_heights()
	var leg_report := _settle_writing_legs(actor,floor_y,delta,writing and flat and feet_verified,flat and supported and leg_pose_weight>.00001)
	var sole := weighted_contact.sole_heights()
	var final_support: Array[Dictionary]=[]
	if writing and flat:
		for points in weighted_contact.sole_world_points():
			final_support.append(weighted_support.sample_foot(actor,points,supported,floor_y,true))
	writing_pose_report={"flat":flat,"feet_verified":feet_verified,"foot_support":final_support,"offset_m":writing_height_offset,"target_offset_m":goal_height,"pre_final_clearances_m":[pre_final_sole.x-floor_y,pre_final_sole.y-floor_y],"before_leg_clearances_m":[before_legs.x-floor_y,before_legs.y-floor_y],"leg_settle":leg_report,"spine_bend_rad":writing_spine_additive.angle_to(Quaternion.IDENTITY),"lowest_sole_clearance_m":minf(sole.x,sole.y)-floor_y,"sole_clearances_m":[sole.x-floor_y,sole.y-floor_y],"reach_before_m":reach_before,"arm_length_m":actual_reach,"natural_squat":squat,"squat_weight":writing_squat_weight,"squat_solved_legs":writing_squat_solved}

## The legacy proxy's deep writing angles place the knees behind the
## facing direction. Reconstruct the native human's lower body with a
## forward knee and backward shin, a neutral anatomical shoe basis,
## and the existing measured sole/root and fixed-length leg solve.
## No skeleton position/scale or actor transform changes.
func _apply_writing_squat(proxy: Node3D,delta: float,acquire: bool,flat: bool) -> void:
	writing_squat_solved=0
	if not flat:
		writing_squat_weight=0.0
		return
	writing_squat_weight=move_toward(writing_squat_weight,1.0 if acquire else 0.0,maxf(0.0,delta)*8.0)
	var blend := minf(writing_squat_weight,leg_pose_weight)
	if blend<=.00001 or writing_neutral_ankles.size()!=2:
		return
	var forward := -proxy.global_basis.z
	forward.y=0.0
	if forward.length_squared()<.001:
		return
	forward=forward.normalized()
	# Explicit ankle target in world metres relative to each hip. The
	# knees must bend toward the writing target, the tibias must descend
	# to the shoes, and the pelvis stays behind/over the foot support.
	# A shallow pelvis-to-ankle height is intentional for a deep squat.
	var world_to_rig := skeleton.global_basis.inverse()
	var squat_depth: float = .045 if writing_reach_study else .10
	var target_offset := world_to_rig*(forward*.17+Vector3.DOWN*squat_depth)
	var pole_direction := (world_to_rig*forward).normalized()
	for side in range(2):
		var chain := weighted_chains[side]
		skeleton.force_update_all_bone_transforms()
		var hip := skeleton.get_bone_global_pose(chain.x).origin
		var knee := skeleton.get_bone_global_pose(chain.y).origin
		var ankle := skeleton.get_bone_global_pose(chain.z).origin
		var upper := hip.distance_to(knee)
		var lower := knee.distance_to(ankle)
		var distance := target_offset.length()
		if minf(upper,lower)<.001 or distance<=absf(upper-lower)+.001 or distance>=upper+lower-.001:
			continue
		var axis := target_offset/distance
		var pole := pole_direction-axis*pole_direction.dot(axis)
		if pole.length_squared()<.0001:
			continue
		pole=pole.normalized()
		var along := (upper*upper-lower*lower+distance*distance)/(2.0*distance)
		var bend := sqrt(maxf(0.0,upper*upper-along*along))
		var goal_knee := hip+axis*along+pole*bend
		var goal_ankle := hip+target_offset
		var saved: Dictionary={}
		for bone in [chain.x,chain.y,chain.z]:
			saved[bone]=skeleton.get_bone_pose_rotation(bone)
		var solved := weighted_solver._rotate_segment(skeleton,chain.x,chain.y,goal_knee)
		if solved:
			solved=weighted_solver._rotate_segment(skeleton,chain.y,chain.z,goal_ankle)
		if solved:
			solved=weighted_solver._set_global_rotation(skeleton,chain.z,writing_neutral_ankles[side])
		if solved:
			var actual_knee := skeleton.get_bone_global_pose(chain.y).origin
			var actual_ankle := skeleton.get_bone_global_pose(chain.z).origin
			solved=actual_knee.distance_to(goal_knee)<.002 and actual_ankle.distance_to(goal_ankle)<.002 and absf(hip.distance_to(actual_knee)-upper)<.001 and absf(actual_knee.distance_to(actual_ankle)-lower)<.001
		var goals: Dictionary={}
		if solved:
			writing_squat_solved+=1
			for bone in saved:
				goals[bone]=skeleton.get_bone_pose_rotation(bone)
		for bone in saved:
			var original: Quaternion=saved[bone]
			if solved:
				if not native_rotations.has(bone):
					native_rotations[bone]=original
				var goal: Quaternion=goals[bone]
				if original.dot(goal)<0.0:
					goal=-goal
				skeleton.set_bone_pose_rotation(bone,original.slerp(goal,blend).normalized())
			else:
				skeleton.set_bone_pose_rotation(bone,original)
		skeleton.force_update_all_bone_transforms()

## Smooth actual local leg poses before the weighted sole/root checks.
## A fresh shortest arc from the preceding evaluated pose avoids the
## antipodal branch change when the procedural/native source crosses 180°.
## Release follows the fresh native target, not a frozen squat pose.
func _smooth_writing_squat(delta: float, acquire: bool, flat: bool) -> void:
	if not flat or not is_finite(delta) or delta<=0.0 or delta>.1:
		writing_transition_previous.clear()
		writing_transition_active=false
		return
	if not acquire and not writing_transition_active:
		return
	var pending := false
	var budget := WRITE_TRANSITION_RATE*minf(delta,.05)
	for chain in weighted_chains:
		for bone in [chain.x,chain.y,chain.z]:
			var goal := skeleton.get_bone_pose_rotation(bone)
			var prior: Quaternion=writing_transition_previous.get(bone,goal)
			if prior.dot(goal)<0.0:
				goal=-goal
			var distance := prior.angle_to(goal)
			var applied := prior.slerp(goal,minf(1.0,budget/distance) if distance>.00001 else 1.0).normalized()
			if not native_rotations.has(bone):
				native_rotations[bone]=skeleton.get_bone_pose_rotation(bone)
			skeleton.set_bone_pose_rotation(bone,applied)
			writing_transition_previous[bone]=applied
			pending=pending or applied.angle_to(goal)>.0001
	writing_transition_active=acquire or pending
	skeleton.force_update_all_bone_transforms()

## Stationary writing only: after the common visual root settles the
## lower shoe, independently lower the higher one with the validated
## fixed-length leg solver. Never plant on an unsupported or uneven plane.
## Preserve the exact source rotations and smooth linked joint deltas.
func _settle_writing_legs(actor: CharacterBody3D, floor_y: float, delta: float, acquire: bool, eligible: bool) -> Array[Dictionary]:
	var reports: Array[Dictionary]=[]
	if not eligible or not is_finite(delta) or delta<=0.0:
		writing_leg_additives.clear()
		return reports
	for side in range(weighted_chains.size()):
		var chain := weighted_chains[side]
		var points := weighted_contact.sole_world_points()
		if points.size()!=2:
			writing_leg_additives.clear()
			return reports
		var raw := weighted_support.sample_foot(actor,points[side],true,floor_y,true)
		var item := {"side":side,"raw":raw,"accepted":false}
		reports.append(item)
		var saved: Dictionary={}
		var desired: Dictionary={}
		for bone in [chain.x,chain.y,chain.z]:
			saved[bone]=skeleton.get_bone_pose_rotation(bone)
			desired[bone]=Quaternion.IDENTITY
		if not raw.get("supported",false):
			for bone in saved:
				writing_leg_additives.erase(bone)
			continue
		var raw_clearance := float(raw["clearance"])
		if acquire and raw_clearance>NativeTerrainSupport3D.TARGET_CLEARANCE+.003:
			var offset := clampf(NativeTerrainSupport3D.TARGET_CLEARANCE-raw_clearance,-NativeFootLock3D.MAX_OFFSET,0.0)
			# Test exact target first and safe partial targets only if
			# the leg cannot physically reach the full requested position.
			for fraction in [1.0,.75,.5,.25]:
				var requested := offset*float(fraction)
				if weighted_solver.apply_vertical_leg(skeleton,chain,requested):
					var evaluated := weighted_contact.sole_world_points()
					var measured := weighted_support.sample_foot(actor,evaluated[side],true,floor_y,true) if evaluated.size()==2 else {}
					if measured.get("supported",false):
						var clearance := float(measured["clearance"])
						if clearance>=-.006 and clearance<raw_clearance-.001:
							for bone in saved:
								var original: Quaternion=saved[bone]
								desired[bone]=(original.inverse()*skeleton.get_bone_pose_rotation(bone)).normalized()
							break
				for bone in saved:
					skeleton.set_bone_pose_rotation(bone,saved[bone])
				skeleton.force_update_all_bone_transforms()
		for bone in saved:
			skeleton.set_bone_pose_rotation(bone,saved[bone])
		skeleton.force_update_all_bone_transforms()
		var peak := 0.0
		for bone in saved:
			var prior: Quaternion=writing_leg_additives.get(bone,Quaternion.IDENTITY)
			var goal: Quaternion=desired[bone]
			peak=maxf(peak,prior.angle_to(goal))
		var blend := minf(1.0,4.8*minf(delta,.05)/peak) if peak>.000001 else 1.0
		var applied: Dictionary={}
		for bone in saved:
			var prior: Quaternion=writing_leg_additives.get(bone,Quaternion.IDENTITY)
			var goal: Quaternion=desired[bone]
			if prior.dot(goal)<0.0:
				goal=-goal
			var correction := prior.slerp(goal,blend).normalized()
			applied[bone]=correction
			var original: Quaternion=saved[bone]
			if not native_rotations.has(bone):
				native_rotations[bone]=original
			skeleton.set_bone_pose_rotation(bone,(original*correction).normalized())
		skeleton.force_update_all_bone_transforms()
		var corrected_points := weighted_contact.sole_world_points()
		var corrected := weighted_support.sample_foot(actor,corrected_points[side],true,floor_y,true) if corrected_points.size()==2 else {}
		var clearance := float(corrected.get("clearance",INF))
		var valid := bool(corrected.get("supported",false)) and clearance>=minf(0.0,raw_clearance)-.001
		if acquire:
			valid=valid and absf(clearance-NativeTerrainSupport3D.TARGET_CLEARANCE)<=absf(raw_clearance-NativeTerrainSupport3D.TARGET_CLEARANCE)+.001
		if valid:
			for bone in applied:
				var correction: Quaternion=applied[bone]
				if correction.angle_to(Quaternion.IDENTITY)>.00001:
					writing_leg_additives[bone]=correction
				else:
					writing_leg_additives.erase(bone)
			item["accepted"]=clearance<raw_clearance-.001
			item["corrected_clearance"]=clearance
		else:
			for bone in saved:
				skeleton.set_bone_pose_rotation(bone,saved[bone])
				writing_leg_additives.erase(bone)
			skeleton.force_update_all_bone_transforms()
			item["reason"]="unsafe_writing_leg_correction"
	return reports

func _clear_weighted_contact(mode: String) -> void:
	grounding_lift=0.0
	weighted_support.reset_temporal()
	last_weighted_report={"mode":mode,"accepted":0,"feet":[]}
	weighted_last_us=0

func _apply_authored_feet(proxy: Node3D, delta: float, moving: bool, writing: bool) -> void:
	_apply_standing_authored_feet(proxy,delta,moving,writing)
	if full_speed_enabled:
		_apply_full_speed_residual_clearance(proxy,delta,writing)
	if writing_transition_study and not writing_transition_active:
		# Seed from the actual last displayed idle/gait pose, after terrain.
		for chain in weighted_chains:
			for bone in [chain.x,chain.y,chain.z]:
				writing_transition_previous[bone]=skeleton.get_bone_pose_rotation(bone)

## The standing solver deliberately excludes crouch/takeoff/landing.
## The high-speed slope can also outrun its temporal acquisition budget.
## After the existing solve, read the actual weighted sole again. Add
## only the minimum upward visual compensation required by a coherent
## static plane. Never alter physical support or anchor an airborne foot.
## This is an experimental safety layer, not a final natural gait claim.
func _apply_full_speed_residual_clearance(proxy: Node3D, delta: float, writing: bool) -> void:
	var previous := full_speed_residual_lift
	var previous_total := full_speed_previous_total_lift
	full_speed_residual_lift=0.0
	full_speed_previous_total_lift=0.0
	if not weighted_contact_enabled or not grounding_v2_enabled or writing or not is_finite(delta) or delta<=0.0 or delta>.1:
		return
	if not bool(proxy.get("terrain_motion_valid")) or not bool(proxy.get("terrain_physical_supported")):
		return
	var actor := proxy.get_parent() as CharacterBody3D
	var floor_y := actor.global_position.y-.85
	var mode := str(last_weighted_report.get("mode",""))
	# Keep the already-qualified ordinary flat running path intact.
	# During crouch/landing or release, classify physical geometry afresh.
	var step_budget := 3.0*minf(delta,.05)
	if mode in ["flat","standing_flat"] and previous<=.00001 and (grounding_reset_applied or absf(grounding_lift-previous_total)<=step_budget+.000001):
		full_speed_previous_total_lift=grounding_lift
		return
	var classification := weighted_support.classify_ground(actor,floor_y)
	if classification not in ["flat","uneven"]:
		full_speed_previous_total_lift=grounding_lift
		return
	force_update_transform()
	skeleton.force_update_all_bone_transforms()
	var before: Array[Dictionary]=[]
	var desired := 0.0
	var witnesses := 0
	for points in weighted_contact.sole_world_points():
		var support := weighted_support.sample_foot(actor,points,true,floor_y)
		before.append(support)
		if bool(support.get("supported",false)):
			witnesses+=1
			desired=maxf(desired,NativeTerrainSupport3D.TARGET_CLEARANCE-float(support["clearance"]))
	if witnesses==0:
		full_speed_previous_total_lift=grounding_lift
		return
	var pre_solve: Array[Dictionary]=[]
	var leg_budgets: Array[float]=[NativeFootLock3D.MAX_OFFSET,NativeFootLock3D.MAX_OFFSET]
	if slope_leg_priority_study and classification=="uneven":
		# A tilted support can be reached by flexing the offending leg
		# before adding more global lift. No pre-solve on flat curb tops.
		var tilted := false
		for support in before:
			if bool(support.get("supported",false)):
				var normal: Vector3=support["normal"]
				tilted=tilted or normal.y<.999
		if tilted and desired>.020:
			pre_solve=_full_speed_clearance_legs(actor,floor_y,[.08,.08])
			for item in pre_solve:
				if bool(item.get("accepted",false)):
					var side := int(item["side"])
					leg_budgets[side]=maxf(0.0,leg_budgets[side]-float(item["requested_m"]))
			desired=0.0
			for points in weighted_contact.sole_world_points():
				var support := weighted_support.sample_foot(actor,points,true,floor_y)
				if bool(support.get("supported",false)):
					desired=maxf(desired,NativeTerrainSupport3D.TARGET_CLEARANCE-float(support["clearance"]))
	var existing := grounding_lift
	var available := maxf(0.0,FULL_SPEED_MAX_TOTAL_LIFT-existing)
	var target := clampf(desired,0.0,available)
	var ideal := existing+minf(available,minf(target+.012,maxf(target,move_toward(previous,target,1.8*minf(delta,.05)))))
	# Reallocate the original standing lift and residual as a single
	# continuous root budget. Landing starts at zero; a per-leg upward
	# solve must handle any remainder rather than teleport the whole rig.
	var total := clampf(ideal,maxf(0.0,previous_total-step_budget),minf(FULL_SPEED_MAX_TOTAL_LIFT,previous_total+step_budget))
	if grounding_reset_applied:
		total=ideal
	grounding_lift=minf(existing,total)
	full_speed_residual_lift=total-grounding_lift
	full_speed_previous_total_lift=total
	position.y+=total-existing
	force_update_transform()
	skeleton.force_update_all_bone_transforms()
	var leg_report := _full_speed_clearance_legs(actor,floor_y,leg_budgets)
	var after: Array[Dictionary]=[]
	for points in weighted_contact.sole_world_points():
		after.append(weighted_support.sample_foot(actor,points,true,floor_y))
	last_weighted_report["full_speed_residual"]={"lift_m":full_speed_residual_lift,"previous_m":previous,"required_m":desired,"total_lift_m":total,"previous_total_m":previous_total,"ideal_total_m":ideal,"witnesses":witnesses,"before":before,"after":after,"classification":classification,"leg_clearance":leg_report,"pre_solve":pre_solve}

## Upward-only residual IK. Fixed leg lengths and shoe orientation are
## verified by NativeFootLock3D; accept only a measured improvement on
## the same coherent static plane. Never lower a swing foot or anchor air.
func _full_speed_clearance_legs(actor: CharacterBody3D,floor_y: float,leg_budgets: Array[float]) -> Array[Dictionary]:
	var reports: Array[Dictionary]=[]
	for side in range(weighted_chains.size()):
		var points := weighted_contact.sole_world_points()
		if points.size()!=2:
			break
		var raw := weighted_support.sample_foot(actor,points[side],true,floor_y)
		var item := {"side":side,"accepted":false,"raw":raw}
		reports.append(item)
		if not bool(raw.get("supported",false)) or float(raw["clearance"])>=-.003:
			continue
		var chain := weighted_chains[side]
		var saved: Dictionary={}
		for bone in [chain.x,chain.y,chain.z]:
			saved[bone]=skeleton.get_bone_pose_rotation(bone)
		var requested := clampf(NativeTerrainSupport3D.TARGET_CLEARANCE-float(raw["clearance"]),0.0,leg_budgets[side])
		if requested<=.002:
			continue
		for fraction in [1.0,.75,.5,.25]:
			if not weighted_solver.apply_vertical_leg(skeleton,chain,requested*float(fraction)):
				continue
			var evaluated := weighted_contact.sole_world_points()
			var corrected := weighted_support.sample_foot(actor,evaluated[side],true,floor_y) if evaluated.size()==2 else {}
			var same := false
			if bool(corrected.get("supported",false)):
				var normal: Vector3=corrected["normal"]
				var old_normal: Vector3=raw["normal"]
				same=normal.dot(old_normal)>=NativeTerrainSupport3D.NORMAL_COHERENCE and absf(float(corrected["height"])-float(raw["height"]))<=.004
			if same and float(corrected["clearance"])>=float(raw["clearance"])+.002 and float(corrected["clearance"])<=.012:
				for bone in saved:
					if not native_rotations.has(bone):
						native_rotations[bone]=saved[bone]
				item["accepted"]=true
				item["corrected"]=corrected
				item["requested_m"]=requested*float(fraction)
				break
			for bone in saved:
				skeleton.set_bone_pose_rotation(bone,saved[bone])
			skeleton.force_update_all_bone_transforms()
	return reports

func _apply_standing_authored_feet(proxy: Node3D, delta: float, moving: bool, writing: bool) -> void:
	grounding_reset_applied=false
	if not weighted_contact_enabled:
		return
	# Count fresh accepted physics packets, not display frames or time
	# spent behind a phase banner. A reposition seed must never be based
	# on the pre-teleport CharacterBody3D floor flag.
	var packet_valid := bool(proxy.get("terrain_motion_valid"))
	var packet_sequence := int(proxy.get("terrain_motion_sequence"))
	var fresh_packet := packet_valid and packet_sequence!=grounding_reset_sequence
	var reset_window := fresh_packet and grounding_reset_ticks>0
	if fresh_packet:
		grounding_reset_sequence=packet_sequence
		grounding_reset_ticks=maxi(0,grounding_reset_ticks-1)
	var actor := proxy.get_parent() as CharacterBody3D
	var standing_eligible := bool(proxy.get("terrain_motion_valid")) and bool(proxy.get("terrain_physical_supported")) and not writing and str(proxy.get("pose"))=="idle" and not bool(actor.get_meta("crouched",false)) and leg_pose_weight<=.00001 and driver.is_standing_gait()
	var eligible := standing_eligible and moving and driver.state!="idle"
	var stationary_lift := grounding_v2_enabled and grounding_start_enabled and standing_eligible and not eligible
	if (not eligible and not stationary_lift) or not is_finite(delta) or delta<=0.0 or delta>.1:
		_clear_weighted_contact("ineligible")
		return
	# A short render hitch must not erase a verified ground correction.
	# Limit additive progression to the same 50ms budget, re-probing the
	# fresh animated sole; fail closed above 100ms or without support.
	var correction_delta := minf(delta,.05)
	var began := Time.get_ticks_usec()
	var floor_y := actor.global_position.y-.85
	var classification := weighted_support.classify_ground(actor,floor_y)
	var lift_report: Dictionary={}
	if grounding_v2_enabled and classification in ["flat","uneven"]:
		var seed := grounding_reset_enabled and grounding_start_enabled and stationary_lift and reset_window and driver.state=="idle"
		lift_report=_apply_grounding_lift(actor,floor_y,correction_delta,seed)
		if grounding_reset_applied:
			grounding_reset_ticks=0
	if classification!="uneven" or stationary_lift:
		# Do not install flat root-lift or backward locking here. Their
		# transition contract is a separate qualification. Unknown support
		# fails closed; no other solver operates on this native pose.
		# Preserve only shared visual lift, never an old terrain joint solve.
		var retained_lift := grounding_lift if grounding_v2_enabled and classification in ["flat","uneven"] else 0.0
		_clear_weighted_contact("standing_"+classification if stationary_lift else classification)
		grounding_lift=retained_lift
		last_weighted_report["grounding_lift"]=lift_report
		weighted_last_us=Time.get_ticks_usec()-began
		return
	skeleton.force_update_all_bone_transforms()
	# Restore these exact pre-correction channels before the next driver
	# evaluation, including on interrupted snapshot blends or writing.
	for chain in weighted_chains:
		for bone in [chain.x,chain.y,chain.z]:
			if not native_rotations.has(bone):
				native_rotations[bone]=skeleton.get_bone_pose_rotation(bone)
	last_weighted_report=weighted_support.correct_vertical_temporal(actor,skeleton,weighted_contact,weighted_solver,weighted_chains,true,floor_y,correction_delta)
	last_weighted_report["mode"]="uneven"
	last_weighted_report["grounding_lift"]=lift_report
	weighted_last_us=Time.get_ticks_usec()-began

## Upward-only visual compensation before the existing uneven leg solve.
## Acquire only from measured static sole support; never move the capsule.
func _apply_grounding_lift(actor: CharacterBody3D, floor_y: float, delta: float, seed: bool = false) -> Dictionary:
	force_update_transform()
	skeleton.force_update_all_bone_transforms()
	var samples := weighted_contact.sole_world_points()
	var desired := 0.0
	var witnessed := 0
	var before: Array[Dictionary]=[]
	for points in samples:
		var support := weighted_support.sample_foot(actor,points,true,floor_y)
		before.append(support)
		if support.get("supported",false):
			witnessed+=1
			desired=maxf(desired,NativeTerrainSupport3D.TARGET_CLEARANCE-float(support["clearance"]))
	desired=clampf(desired,0.0,GROUNDING_MAX_LIFT)
	var prior := grounding_lift
	var rate := 3.0 if desired>prior else 1.8
	# Explicit reposition already breaks spatial pose continuity. Initialize
	# the new stationary visual pose from freshly witnessed support rather
	# than displaying a transient embedded shoe after the teleport. This
	# exception is consumed once and capped by the same 10cm visual budget.
	grounding_reset_applied=seed and witnessed>0
	grounding_lift=desired if grounding_reset_applied else move_toward(prior,desired,rate*delta)
	position.y+=grounding_lift
	force_update_transform()
	skeleton.force_update_all_bone_transforms()
	return {"lift_m":grounding_lift,"target_m":desired,"previous_m":prior,"witnesses":witnessed,"reset_seed":grounding_reset_applied,"raw_support":before}

## The pinned locomotion library does not contain the old argument/cheer
## clips. Preserve the existing action intention using a bounded upper-body
## overlay, not a second animation player or a change to the physical rig.
## Exact chalk contact and inspection/strike/coin solvers take precedence.
## Restrict excessive sideways extension of a free arm during the
## authored jump, retaining its original sagittal motion and segment
## lengths. This does not change legs, body movement or chalk authority.
## The source pose is freshly evaluated each tick; _align restores its
## original channels through native_rotations on the next evaluation.
func _limit_jump_arm_segment(proxy: Node3D,key: String,child: String,cap: float) -> void:
	var direction := skeleton.global_basis*(_bone(child).origin-_bone(key).origin)
	if not direction.is_finite() or direction.length_squared()<.000001:
		return
	direction=direction.normalized()
	var lateral := proxy.global_basis.x.normalized()
	var projection := direction.dot(lateral)
	if absf(projection)<=cap:
		return
	var sagittal := direction-lateral*projection
	# Near a lateral singularity the tiny sagittal component may reverse
	# direction between samples. Add a smooth down/forward bias there.
	var fallback := (-proxy.global_basis.y.normalized()-proxy.global_basis.z.normalized()*.45).normalized()
	sagittal=sagittal+fallback*(.25*(1.0-smoothstep(.0,.45,sagittal.length())))
	if sagittal.length_squared()<.0001:
		sagittal=fallback
	sagittal=sagittal.normalized()
	var target := (sagittal*sqrt(1.0-cap*cap)+lateral*signf(projection)*cap).normalized()
	_align(key,child,target,jump_arm_weight)
	skeleton.force_update_all_bone_transforms()

## Bound the actual local output, not merely the overlay weight. A
## changing target can otherwise flip a forearm even at constant weight.
## During release continue until the live authored sample is reached.
func _jump_arm_channel(proxy: Node3D,key: String,child: String,cap: float,delta: float) -> void:
	var index := int(bones[key])
	var authored := skeleton.get_bone_pose_rotation(index)
	var previous: Quaternion=jump_arm_previous.get(index,authored)
	var active := jump_arm_weight>.00001
	if active:
		_limit_jump_arm_segment(proxy,key,child,cap)
	var goal := skeleton.get_bone_pose_rotation(index)
	if active or jump_arm_releasing.has(index):
		var angle := previous.angle_to(goal)
		var budget := 24.0*delta
		var solved := previous.slerp(goal,minf(1.0,budget/maxf(.000001,angle))).normalized()
		if not native_rotations.has(index):
			native_rotations[index]=authored
		skeleton.set_bone_pose_rotation(index,solved)
		skeleton.force_update_all_bone_transforms()
		if active or angle>budget+.00001:
			jump_arm_releasing[index]=true
		else:
			jump_arm_releasing.erase(index)
	jump_arm_previous[index]=skeleton.get_bone_pose_rotation(index)

func _apply_jump_arm_study(proxy: Node3D,delta: float,writing: bool) -> void:
	if not full_speed_enabled or not jump_arm_study:
		return
	# Physical writing/strike/coin and other expressive poses take priority.
	if writing or str(proxy.get("pose"))!="idle" or not is_finite(delta) or delta<=0.0 or delta>.1:
		jump_arm_weight=0.0
		jump_arm_previous.clear()
		jump_arm_releasing.clear()
		return
	var in_jump := driver.state in ["takeoff","air","land"]
	jump_arm_weight=move_toward(jump_arm_weight,1.0 if in_jump else 0.0,6.0*delta)
	_jump_arm_channel(proxy,"leftarm","leftforearm",.42,delta)
	_jump_arm_channel(proxy,"leftforearm","lefthand",.50,delta)
	# The existing exact carry solver remains authoritative on the right.
	if not bool(proxy.get("carrying_chalk")):
		_jump_arm_channel(proxy,"rightarm","rightforearm",.42,delta)
		_jump_arm_channel(proxy,"rightforearm","righthand",.50,delta)
	else:
		for key in ["rightarm","rightforearm"]:
			var index := int(bones[key])
			jump_arm_previous.erase(index)
			jump_arm_releasing.erase(index)

func _apply_authored_action(proxy: Node3D, delta: float, moving: bool, writing: bool) -> void:
	_apply_jump_arm_study(proxy,delta,writing)
	var action := str(proxy.get("pose"))
	if writing or action in ["inspect","strike","coin"]:
		action_weight=0.0
		return
	var actor := proxy.get_parent() as CharacterBody3D
	var supported := bool(proxy.get("terrain_physical_supported")) if bool(proxy.get("terrain_motion_valid")) else actor.is_on_floor()
	var target := 1.0 if supported and not moving and action in ["argue","win"] else 0.0
	action_weight=move_toward(action_weight,target,delta*7.0)
	if action_weight<=0.0:
		return
	var left := proxy.get("left_arm") as Node3D
	var right := proxy.get("right_arm") as Node3D
	var left_elbow := proxy.get("elbows")[0] as Node3D
	var right_elbow := proxy.get("elbows")[1] as Node3D
	_align("leftarm","leftforearm",_direction(left,left_elbow),action_weight)
	_align("leftforearm","lefthand",-left_elbow.global_basis.y,action_weight)
	# Carry already uses the exact existing right-arm/hand solver.
	if not bool(proxy.get("carrying_chalk")):
		_align("rightarm","rightforearm",_direction(right,right_elbow),action_weight)
		_align("rightforearm","righthand",-right_elbow.global_basis.y,action_weight)

## A rigid held chalk grip is local to the anatomical hand. Re-solving
## finger aim in world coordinates every gait tick can flip the middle
## finger by >1rad despite a continuous raw clip. Cache the original
## valid local grip once and carry it with the real animated hand.
## Exact writing/inspection grip continues through the common solver.
func _attach_carry_chalk(chalk: MeshInstance3D, wrist: Node3D) -> void:
	if not full_speed_enabled:
		super._attach_carry_chalk(chalk,wrist)
		return
	skeleton.force_update_all_bone_transforms()
	var hand_basis := (skeleton.global_basis*_bone("righthand").basis).orthonormalized()
	if stable_carry_fingers.is_empty():
		super._attach_carry_chalk(chalk,wrist)
		stable_carry_basis=hand_basis.inverse()*chalk.global_basis.orthonormalized()
		for digit in ["thumb","index","middle"]:
			for joint in ["1","2"]:
				var key := "righthand"+str(digit)+str(joint)
				if bones.has(key):
					var index := int(bones[key])
					stable_carry_fingers[index]=skeleton.get_bone_pose_rotation(index)
		return
	for index in stable_carry_fingers:
		if not native_rotations.has(index):
			native_rotations[index]=skeleton.get_bone_pose_rotation(index)
		skeleton.set_bone_pose_rotation(index,stable_carry_fingers[index])
	skeleton.force_update_all_bone_transforms()
	var actual_wrist := skeleton.to_global(_bone("righthand").origin)
	var basis := (hand_basis*stable_carry_basis).orthonormalized()
	carry_anchor=actual_wrist-basis.y*.075-basis.z*.015
	if bones.has("righthandthumb2") and bones.has("righthandindex2"):
		carry_anchor=(skeleton.to_global(_bone("righthandthumb2").origin)+skeleton.to_global(_bone("righthandindex2").origin))*.5
	carry_anchor=actual_wrist+(carry_anchor-actual_wrist).limit_length(.145)
	chalk.global_transform=Transform3D(basis,carry_anchor)
	carry_grip_error=chalk.global_position.distance_to(carry_anchor)
	finger_contact_error=0.0
	for digit in ["thumb","index","middle"]:
		var key := "righthand"+str(digit)+"3"
		if bones.has(key):
			var goal := carry_anchor+basis.x*(-.016 if digit=="thumb" else .016)
			finger_contact_error=maxf(finger_contact_error,skeleton.to_global(_bone(key).origin).distance_to(goal))

func reset_authored_motion() -> void:
	awaiting_terrain_packet=true
	grounding_reset_sequence=-1
	grounding_reset_ticks=3 if grounding_reset_enabled and grounding_start_enabled and grounding_v2_enabled and weighted_contact_enabled else 0
	grounding_reset_applied=false
	full_speed_residual_lift=0.0
	full_speed_previous_total_lift=0.0
	jump_consumed=false
	action_weight=0.0
	jump_arm_weight=0.0
	jump_arm_previous.clear()
	jump_arm_releasing.clear()
	writing_height_offset=0.0
	writing_spine_additive=Quaternion.IDENTITY
	writing_pose_report.clear()
	writing_leg_additives.clear()
	writing_transition_previous.clear()
	writing_transition_active=false
	writing_squat_weight=0.0
	writing_squat_solved=0
	if weighted_contact_enabled:
		_clear_weighted_contact("reset")
	if is_instance_valid(player) and is_instance_valid(skeleton):
		# Restore previously overridden channels before reinitializing the
		# snapshot blend. No stale airborne or directional transition.
		for index in native_rotations:
			skeleton.set_bone_pose_rotation(int(index),native_rotations[index])
		native_rotations.clear()
		if full_speed_enabled:
			player.stop()
			skeleton.reset_bone_poses()
		driver.install_eight_way(player,full_speed_enabled)
		driver.enable_snapshot_blend(skeleton)
		current_clip=driver.state
