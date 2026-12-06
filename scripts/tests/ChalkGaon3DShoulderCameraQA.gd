extends SceneTree
## Candidate camera QA: real colliders, actual clearances, no avatar visibility hacks.
var failures: Array[String] = []
var world: Node3D
var actor: CharacterBody3D
var view: Camera3D
var avatar: Node3D
var rig := VillageShoulderCamera3D.new()
var checks := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)

func _wall(at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	world.add_child(body)
	body.position = at
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	return body

func _update(yaw: float, crouch: bool, aim: bool, snap: bool = false, target: Vector3 = Vector3.INF) -> void:
	rig.update_view(actor, view, yaw, -0.14, crouch, aim, 1.0 / 60.0, snap, target)
	_check(view.global_transform.is_finite(), "Camera transform finite")
	_check(rig.position_clear(actor, view.global_position), "Camera sphere does not overlap world")
	_check(avatar.visible, "Avatar never involuntarily hidden")

func _run() -> void:
	world = Node3D.new()
	root.add_child(world)
	_wall(Vector3(0,-0.1,0),Vector3(20,0.2,20))
	actor = CharacterBody3D.new()
	actor.collision_layer = 2
	actor.collision_mask = 1
	world.add_child(actor)
	actor.position = Vector3(0,0.85,0)
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.7
	var shape := CollisionShape3D.new()
	shape.shape = capsule
	actor.add_child(shape)
	avatar = Node3D.new()
	avatar.name = "HumanAvatar"
	actor.add_child(avatar)
	view = Camera3D.new()
	world.add_child(view)
	await physics_frame
	await physics_frame
	_update(0.0,false,false,true)
	var open_distance := rig.boom_distance
	_check(open_distance > 3.5, "Full exploration boom")
	var rear := _wall(Vector3(0,1.3,1.0),Vector3(5,2.6,0.20))
	await physics_frame
	await physics_frame
	_update(0.0,false,false)
	_check(rig.boom_distance < 0.9 and rig.boom_distance < open_distance, "Rear wall immediately retracts")
	var close := rig.boom_distance
	rear.queue_free()
	await process_frame
	await physics_frame
	await physics_frame
	_update(0.0,false,false)
	_check(rig.boom_distance > close and rig.boom_distance < open_distance, "Restoration damped")
	for i in range(60):
		_update(0.0,false,false)
	_check(absf(rig.boom_distance-open_distance)<0.02, "Restores full boom")
	var target := Vector3(0.3,0.1,-1.2)
	_update(0.0,true,true,true,target)
	_check(rig.boom_distance < 2.0 and rig.boom_distance > 1.5, "Close shoulder drawing mode")
	_check((-view.global_basis.z).dot((target-view.global_position).normalized()) > 0.999, "Aim aligned to physical contact")
	# Comparison profile retains physical aim and chooses a safer shoulder.
	rig.framing_v2 = true
	_update(0.0,true,true,true,target)
	_check(rig.boom_distance > 2.5 and view.fov >= 63.0, "Wide crouch aim composition")
	_check((-view.global_basis.z).dot((target-view.global_position).normalized()) > 0.999, "Wide aim still aligned to contact")
	var near_side := _wall(Vector3(0.52,1.3,0),Vector3(0.20,2.6,8))
	await physics_frame
	await physics_frame
	_update(0.0,false,false,true)
	_check(rig.shoulder_side < 0.0 and rig.shoulder < 0.0, "Side-wall clearance switches shoulder")
	_check(rig.boom_distance > 3.5, "Opposite shoulder restores clear exploration boom")
	near_side.queue_free()
	await process_frame
	await physics_frame
	await physics_frame
	_update(0.0,false,false,true)
	_check(rig.shoulder_side < 0.0, "No gratuitous shoulder flip in open space")
	rig.framing_v2 = false
	_update(0.0,false,false,true)
	# Corner camera orbit: never interpolate a world-space camera through walls.
	var side := _wall(Vector3(1.0,1.3,0),Vector3(0.2,2.6,5))
	var back := _wall(Vector3(0,1.3,1.0),Vector3(5,2.6,0.2))
	await physics_frame
	await physics_frame
	for i in range(120):
		_update(float(i)*TAU/120.0,false,false)
		await physics_frame
	# Explicitly reject a blocked pivot instead of using an invalid cast result.
	var obstruction := _wall(actor.global_position+Vector3.UP*rig.eye_height,Vector3(0.5,0.5,0.5))
	await physics_frame
	await physics_frame
	_check(not rig.update_view(actor,view,0.0,-0.14,false,false,1.0/60.0,true), "Overlapping pivot is explicit failure")
	_check(avatar.visible, "No forced eye fallback when no safe camera space")
	obstruction.queue_free()
	side.queue_free()
	back.queue_free()
	await process_frame
	await physics_frame
	await physics_frame
	# Also qualify the actual live follow camera, not only the isolated
	# shoulder candidate. A low roof intersects the smoothed standing
	# pivot but leaves a physically clear lower eye.
	var live := VillageCamera3D.new()
	live.update_view(actor,view,0.0,-.14,false,1.0/60.0,true)
	_check(live.view_valid and live.position_clear(actor,view.global_position),"Live follow camera clear in open space")
	var roof := _wall(actor.global_position+Vector3.UP*.78,Vector3(3,.24,3))
	await physics_frame
	await physics_frame
	_check(not live.position_clear(actor,actor.global_position+Vector3.UP*.67),"Live camera fixture truly overlaps standing pivot")
	live.update_view(actor,view,0.0,-.14,true,1.0/60.0)
	_check(live.view_valid and live.position_clear(actor,view.global_position),"Live camera recovers from overlapping crouch transition")
	var solid := _wall(actor.global_position,Vector3(2,2,2))
	await physics_frame
	await physics_frame
	var previous := view.global_transform
	live.update_view(actor,view,0.0,-.14,false,1.0/60.0,true)
	_check(not live.view_valid and view.global_transform.is_equal_approx(previous),"Live camera explicitly rejects all blocked pivots")
	solid.queue_free()
	roof.queue_free()
	await process_frame
	await physics_frame
	await physics_frame
	live.update_view(actor,view,0.0,-.14,false,1.0/60.0,true)
	_check(live.view_valid and live.position_clear(actor,view.global_position),"Live camera restores after blockage removed")
	var baseline_distance := live.camera_follow_distance
	live.composition_enabled=true
	live.update_view(actor,view,0.0,-.14,false,1.0/60.0,true)
	_check(live.view_valid and live.position_clear(actor,view.global_position) and avatar.visible,"Composition candidate keeps safe visible avatar")
	_check(live.camera_follow_distance<baseline_distance*.9 and view.fov==70.0,"Closer actual shoulder composition")
	var stable := view.global_transform
	live.update_view(actor,view,0.0,-.14,false,1.0/60.0,true,true)
	_check(view.global_transform.is_equal_approx(stable),"Entering chalk mode does not shift camera")
	var side_wall := _wall(Vector3(.52,1.3,1.0),Vector3(.20,2.6,6))
	await physics_frame
	await physics_frame
	live.update_view(actor,view,0.0,-.14,false,1.0/60.0,true)
	_check(live.view_valid and live.position_clear(actor,view.global_position),"Composition retracts/switches safely beside wall")
	var side_before := live.composition_side
	live.update_view(actor,view,0.0,-.14,false,1.0/60.0,true,true)
	_check(live.composition_side==side_before,"Drawing never switches shoulder")
	side_wall.queue_free()
	await process_frame
	world.queue_free()
	await process_frame
	await process_frame
	for failure in failures:
		push_error("SHOULDER_CAMERA: "+failure)
	if failures.is_empty():
		print("CHALK_GAON_3D_SHOULDER_CAMERA: PASS checks=",checks)
	quit(0 if failures.is_empty() else 1)
