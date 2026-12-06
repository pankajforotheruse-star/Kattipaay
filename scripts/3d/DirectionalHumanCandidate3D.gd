class_name DirectionalHumanCandidate3D
extends ProductionHuman3D
## Separate opt-in live human. The exact qualified GLB is provisioned only
## by the pinned-artifact QA workflow. Never silently replace production art.
const DIRECTIONAL_ASSET := "res://assets/3d/production/human-directional-candidate.glb"
var driver := NativeLocomotion3D.new()
var jump_consumed := false
var authored_updates := 0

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

func reset_authored_motion() -> void:
	jump_consumed=false
	if is_instance_valid(player) and is_instance_valid(skeleton):
		# Restore previously overridden channels before reinitializing the
		# snapshot blend. No stale airborne or directional transition.
		for index in native_rotations:
			skeleton.set_bone_pose_rotation(int(index),native_rotations[index])
		native_rotations.clear()
		driver.install_eight_way(player)
		driver.enable_snapshot_blend(skeleton)
		current_clip=driver.state
