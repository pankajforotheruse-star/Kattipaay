class_name ProductionHuman3D
extends Node3D
## A skinned visual actor is independent of the authoritative physics and
## chalk-contact rig. Native captured idle/walk animations are blended, and
## the actual imported arm is solved against the same physical grip target.
const ASSET := "res://assets/3d/production/human.glb"
var skeleton: Skeleton3D
var player: AnimationPlayer
var bones: Dictionary = {}
var clips: Dictionary = {}
var current_clip := ""
var base_y := 0.0
var grip_error := INF
var mesh_count := 0
var installed := false

func install() -> bool:
	if not ResourceLoader.exists(ASSET):
		return false
	var packed := ResourceLoader.load(ASSET) as PackedScene
	if packed == null:
		return false
	var imported := packed.instantiate() as Node3D
	if imported == null:
		return false
	add_child(imported)
	var skeletons := imported.find_children("*", "Skeleton3D", true, false)
	var players := imported.find_children("*", "AnimationPlayer", true, false)
	if skeletons.size() != 1 or players.is_empty():
		return false
	skeleton = skeletons[0] as Skeleton3D
	player = players[0] as AnimationPlayer
	for i in range(skeleton.get_bone_count()):
		var key := _normalize(skeleton.get_bone_name(i))
		bones[key] = i
	for key in ["hips","spine","head","leftarm","leftforearm","lefthand","rightarm","rightforearm","righthand","leftupleg","leftleg","leftfoot","rightupleg","rightleg","rightfoot"]:
		if not bones.has(key):
			push_warning("Production human missing required bone: " + key)
			return false
	for name in player.get_animation_list():
		clips[String(name).get_file().to_lower()] = name
	if not clips.has("idle") or not clips.has("walk"):
		return false
	var bounds := AABB()
	var have_bounds := false
	for node in imported.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.mesh == null or not mesh.is_visible_in_tree() or mesh.skin == null:
			continue
		mesh_count += 1
		var local_box := (global_transform.affine_inverse() * mesh.global_transform) * mesh.get_aabb()
		bounds = bounds.merge(local_box) if have_bounds else local_box
		have_bounds = true
	if not have_bounds or bounds.size.y < 0.4 or mesh_count < 1:
		return false
	var ratio := 1.74 / bounds.size.y
	scale = Vector3.ONE * ratio
	# Source avatar-studio asset faces +Z; gameplay rig faces -Z.
	rotation.y = PI
	base_y = -0.85 - bounds.position.y * ratio
	position.y = base_y
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for key in ["idle","walk"]:
		player.get_animation(clips[key]).loop_mode = Animation.LOOP_LINEAR
	installed = true
	_play("idle")
	player.advance(0.0)
	print("PRODUCTION_HUMAN_INSTALLED bones=%d skins=%d clips=%s" % [skeleton.get_bone_count(),mesh_count,str(clips.keys())])
	return true

func _normalize(value: String) -> String:
	return value.to_lower().replace("mixamorig","").replace(":","").replace("_","").replace(".","").replace(" ","")

func _play(key: String) -> void:
	if not clips.has(key):
		key = "idle"
	if current_clip == key:
		return
	current_clip = key
	player.play(clips[key], 0.20)

func update_from_proxy(proxy: Node3D, delta: float, moving: bool, writing: bool) -> void:
	if not installed:
		return
	var actor := proxy.get_parent() as CharacterBody3D
	if actor == null:
		return
	var real := actor.get_real_velocity()
	var speed := Vector2(real.x, real.z).length()
	var proxy_root := proxy.get("visual_root") as Node3D
	var torso := proxy.get("torso") as Node3D
	var head := proxy.get("head") as Node3D
	var carried := bool(proxy.get("carrying_chalk"))
	var action := str(proxy.get("pose"))
	var procedural_legs := writing or speed > 2.8 or bool(actor.get_meta("crouched",false)) or absf(actor.velocity.y) > 0.8
	var clip := "walk" if moving and not procedural_legs else "idle"
	if not writing and not moving and action == "argue" and clips.has("argue"):
		clip = "argue"
	elif not writing and not moving and action == "win" and clips.has("cheer"):
		clip = "cheer"
	_play(clip)
	player.speed_scale = clampf(speed / 1.5, 0.65, 1.65) if clip == "walk" else 1.0
	position.y = base_y + proxy_root.position.y if procedural_legs else base_y
	# Begin each evaluation from the native pose, not last frame's IK result.
	player.advance(delta)
	if procedural_legs:
		_align("spine","head",torso.global_basis.y)
		_align("leftupleg","leftleg",_direction(proxy.get("left_leg"),proxy.get("knees")[0]))
		_align("leftleg","leftfoot",_direction(proxy.get("knees")[0],proxy.get("feet")[0]))
		_align("rightupleg","rightleg",_direction(proxy.get("right_leg"),proxy.get("knees")[1]))
		_align("rightleg","rightfoot",_direction(proxy.get("knees")[1],proxy.get("feet")[1]))
	if writing or action in ["inspect","strike","coin"]:
		_align("leftarm","leftforearm",_direction(proxy.get("left_arm"),proxy.get("elbows")[0]))
		var left_elbow := proxy.get("elbows")[0] as Node3D
		_align("leftforearm","lefthand",-left_elbow.global_basis.y)
	if carried or writing or action in ["inspect","strike","coin"]:
		var wrist := proxy.get("right_wrist") as Node3D
		var elbow := proxy.get("elbows")[1] as Node3D
		_solve_grip(wrist,elbow)
	else:
		grip_error = 0.0

func _direction(a: Node3D, b: Node3D) -> Vector3:
	return (b.global_position - a.global_position).normalized()

func _bone(key: String) -> Transform3D:
	return skeleton.get_bone_global_pose(int(bones[key]))

func _align(key: String, child: String, world_direction: Vector3) -> void:
	if world_direction.length_squared() < 0.001:
		return
	var pose := _bone(key)
	var from := (_bone(child).origin - pose.origin).normalized()
	var to := (skeleton.global_basis.inverse() * world_direction).normalized()
	if from.length_squared() < 0.001 or to.length_squared() < 0.001:
		return
	pose.basis = Basis(Quaternion(from,to)) * pose.basis
	skeleton.set_bone_global_pose(int(bones[key]),pose)

func _solve_grip(wrist: Node3D, proxy_elbow: Node3D) -> void:
	var shoulder := _bone("rightarm").origin
	var elbow := _bone("rightforearm").origin
	var hand := _bone("righthand").origin
	var upper := shoulder.distance_to(elbow)
	var lower := elbow.distance_to(hand)
	if upper < 0.01 or lower < 0.01:
		return
	var desired_world := wrist.global_position + wrist.global_basis.y.normalized() * 0.045
	var desired := skeleton.to_local(desired_world)
	var offset := desired - shoulder
	if offset.length_squared() < 0.00001:
		return
	var direction := offset.normalized()
	var distance := clampf(offset.length(), absf(upper-lower)+0.001, upper+lower-0.001)
	var bend_direction := (skeleton.to_local(proxy_elbow.global_position)-shoulder).slide(direction).normalized()
	if bend_direction.length_squared() < 0.001:
		bend_direction = Vector3.DOWN.slide(direction).normalized()
	var along := (upper*upper-lower*lower+distance*distance)/(2.0*distance)
	var bend := sqrt(maxf(0.0,upper*upper-along*along))
	var elbow_goal := shoulder+direction*along+bend_direction*bend
	var hand_goal := shoulder+direction*distance
	_align("rightarm","rightforearm",skeleton.global_basis*(elbow_goal-shoulder))
	_align("rightforearm","righthand",skeleton.global_basis*(hand_goal-elbow_goal))
	# Rotate the actual wrist toward the chalk shaft using its own rest axes.
	if bones.has("righthandmiddle1"):
		_align("righthand","righthandmiddle1",-wrist.global_basis.y)
	grip_error = skeleton.to_global(_bone("righthand").origin).distance_to(desired_world)
