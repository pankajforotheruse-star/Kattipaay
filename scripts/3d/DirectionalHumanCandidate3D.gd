class_name DirectionalHumanCandidate3D
extends ProductionHuman3D
## Separate opt-in live human. The exact qualified GLB is provisioned only
## by the pinned-artifact QA workflow. Never silently replace production art.
const DIRECTIONAL_ASSET := "res://assets/3d/production/human-directional-candidate.glb"
var driver := NativeLocomotion3D.new()
var jump_consumed := false
var authored_updates := 0
var action_weight := 0.0
# Independently disabled until the actual game-model terrain comparison
# passes. The previously qualified authored flat path stays unchanged.
var weighted_contact_enabled := bool(ProjectSettings.get_setting("chalk_gaon/3d_directional_weighted_contact",false))
var weighted_contact := NativeFootContact3D.new()
var weighted_solver := NativeFootLock3D.new()
var weighted_support := NativeTerrainSupport3D.new()
var weighted_chains: Array[Vector3i] = []
var last_weighted_report: Dictionary = {}
var weighted_last_us := 0

func _asset_path() -> String:
	return DIRECTIONAL_ASSET

## Use the identical GLTFDocument generation path proven with this
## exact asset. The conventional editor importer may rename channels,
## alter ownership or wrap the scene differently.
func _load_model_scene(path: String) -> Node3D:
	if not FileAccess.file_exists(path):
		return null
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var code := document.append_from_file(ProjectSettings.globalize_path(path),state)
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
	if not driver.install_eight_way(player):
		return _install_rejected("eight-way clip inventory="+str(player.get_animation_list()))
	if not driver.enable_snapshot_blend(skeleton):
		return _install_rejected("snapshot binding")
	if weighted_contact_enabled and not _install_weighted_contact():
		return _install_rejected("weighted skin sole or leg-chain validation")
	print("LIVE_DIRECTIONAL_HUMAN: installed clips=",driver.clips.size())
	return true

func _uses_authored_locomotion(_proxy: Node3D) -> bool:
	return driver.eight_way_enabled

func _advance_authored_locomotion(proxy: Node3D, delta: float, real: Vector3, writing: bool) -> bool:
	var actor := proxy.get_parent() as CharacterBody3D
	var valid := bool(proxy.get("terrain_motion_valid"))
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
	return weighted_contact.install(skeleton,meshes,feet,actor.global_position.y-.85)

func _clear_weighted_contact(mode: String) -> void:
	weighted_support.reset_temporal()
	last_weighted_report={"mode":mode,"accepted":0,"feet":[]}
	weighted_last_us=0

func _apply_authored_feet(proxy: Node3D, delta: float, moving: bool, writing: bool) -> void:
	if not weighted_contact_enabled:
		return
	var actor := proxy.get_parent() as CharacterBody3D
	var eligible := bool(proxy.get("terrain_motion_valid")) and bool(proxy.get("terrain_physical_supported")) and moving and not writing and str(proxy.get("pose"))=="idle" and not bool(actor.get_meta("crouched",false)) and leg_pose_weight<=.00001 and driver.state in NativeLocomotion3D.STANDING_GAITS and driver.state!="idle"
	if not eligible or not is_finite(delta) or delta<=0.0 or delta>.05:
		_clear_weighted_contact("ineligible")
		return
	var began := Time.get_ticks_usec()
	var floor_y := actor.global_position.y-.85
	var classification := weighted_support.classify_ground(actor,floor_y)
	if classification!="uneven":
		# Do not install flat root-lift or backward locking here. Their
		# transition contract is a separate qualification. Unknown support
		# fails closed; no other solver operates on this native pose.
		_clear_weighted_contact(classification)
		weighted_last_us=Time.get_ticks_usec()-began
		return
	skeleton.force_update_all_bone_transforms()
	# Restore these exact pre-correction channels before the next driver
	# evaluation, including on interrupted snapshot blends or writing.
	for chain in weighted_chains:
		for bone in [chain.x,chain.y,chain.z]:
			if not native_rotations.has(bone):
				native_rotations[bone]=skeleton.get_bone_pose_rotation(bone)
	last_weighted_report=weighted_support.correct_vertical_temporal(actor,skeleton,weighted_contact,weighted_solver,weighted_chains,true,floor_y,delta)
	last_weighted_report["mode"]="uneven"
	weighted_last_us=Time.get_ticks_usec()-began

## The pinned locomotion library does not contain the old argument/cheer
## clips. Preserve the existing action intention using a bounded upper-body
## overlay, not a second animation player or a change to the physical rig.
## Exact chalk contact and inspection/strike/coin solvers take precedence.
func _apply_authored_action(proxy: Node3D, delta: float, moving: bool, writing: bool) -> void:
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

func reset_authored_motion() -> void:
	jump_consumed=false
	action_weight=0.0
	if weighted_contact_enabled:
		_clear_weighted_contact("reset")
	if is_instance_valid(player) and is_instance_valid(skeleton):
		# Restore previously overridden channels before reinitializing the
		# snapshot blend. No stale airborne or directional transition.
		for index in native_rotations:
			skeleton.set_bone_pose_rotation(int(index),native_rotations[index])
		native_rotations.clear()
		driver.install_eight_way(player)
		driver.enable_snapshot_blend(skeleton)
		current_clip=driver.state
