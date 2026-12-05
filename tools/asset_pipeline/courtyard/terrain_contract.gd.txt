extends SceneTree
## Actual capsule physics fixtures. Explicit fixture resets between cases only.
## Neither a visual foot-placement test nor a replacement for the four-roof QA.
const Step := preload("res://scripts/3d/CharacterStep3D.gd")
const Motor := preload("res://scripts/3d/VillageLocomotion3D.gd")
const Avatar := preload("res://CourtyardAvatarCandidate3D.gd")
const DT := 1.0/60.0
var checks := 0
var failures: Array[String] = []
var results: Dictionary = {}
var fixture: Node3D
var actor: CharacterBody3D

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, message: String) -> void:
	checks+=1
	if not ok:
		failures.append(message)

func _box(center: Vector3, size: Vector3, angle: float = 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer=1
	body.collision_mask=0
	var shape := BoxShape3D.new()
	shape.size=size
	var collision := CollisionShape3D.new()
	collision.shape=shape
	body.add_child(collision)
	fixture.add_child(body)
	body.position=center
	body.rotation.z=angle
	return body

func _setup(floor: bool = true) -> void:
	if is_instance_valid(fixture):
		fixture.queue_free()
		await physics_frame
		await physics_frame
	fixture=Node3D.new()
	root.add_child(fixture)
	if floor:
		_box(Vector3(0,-.2,0),Vector3(10,.4,8))
	actor=CharacterBody3D.new()
	actor.collision_layer=2
	actor.collision_mask=1
	actor.floor_snap_length=.35
	var shape := CapsuleShape3D.new()
	shape.radius=.35
	shape.height=1.7
	var collision := CollisionShape3D.new()
	collision.shape=shape
	actor.add_child(collision)
	fixture.add_child(actor)
	actor.position=Vector3(-.04,.86,0)

func _settle() -> void:
	await physics_frame
	for i in range(12):
		actor.velocity=Vector3(0,-.2,0)
		actor.move_and_slide()
		await physics_frame
	_check(actor.is_on_floor(),"Fixture starts grounded")

func _step_case(name: String, expect: bool, motion: Vector3, max_step: float = .32) -> void:
	var before := actor.global_transform
	var accepted := Step.try_step(actor,motion,max_step)
	var moved := actor.global_position-before.origin
	results[name]={"accepted":accepted,"displacement":[moved.x,moved.y,moved.z]}
	_check(accepted==expect,name+": expected "+str(expect)+" got "+str(accepted))
	if expect:
		_check(absf(moved.x-motion.x)<.01 and moved.y>0.0 and moved.y<=max_step+.001,name+": bounded step and horizontal progress")
	else:
		_check(actor.global_transform.is_equal_approx(before),name+": rejected move preserves transform")

func _curb(height: float, name: String, expected: bool, overhead: bool = false) -> void:
	await _setup()
	_box(Vector3(1.31,height/2,0),Vector3(2,height,3))
	if overhead:
		_box(Vector3(.5,1.93,0),Vector3(3,.2,3))
	await _settle()
	var motion := Vector3(.12,0,0)
	_check(actor.test_move(actor.global_transform,motion),name+": obstructed forward movement")
	_step_case(name,expected,motion)
	if expected:
		for i in range(70):
			actor.velocity=Vector3(1.65,-.1,0) if actor.is_on_floor() else Vector3(1.65,actor.velocity.y-Motor.GRAVITY*DT,0)
			actor.move_and_slide()
			await physics_frame
		_check(actor.is_on_floor() and absf(actor.position.y-(.85+height))<.035 and actor.position.x>.9,name+": actually settles on raised surface")

func _slope(angle: float, name: String, expect_climb: bool, downhill: bool = false) -> void:
	await _setup(false)
	# Tilt a broad box around Z; the upper face runs uphill in +X.
	var tilt := deg_to_rad(angle)
	var n := Vector3(-sin(tilt),cos(tilt),0)
	_box(Vector3(0,0,0)-n*.20,Vector3(8,.4,4),tilt)
	var start_x := 1.5 if downhill else -1.5
	actor.position=Vector3(start_x,start_x*tan(tilt)+1.2,0)
	await physics_frame
	for i in range(75):
		actor.velocity=Vector3(0,actor.velocity.y-Motor.GRAVITY*DT,0)
		actor.move_and_slide()
		await physics_frame
	var start := actor.position
	var floor_ticks := 0
	for i in range(90):
		var flat := Motor.horizontal_velocity(actor.velocity,Vector3(-1.65 if downhill else 1.65,0,0),actor.is_on_floor(),DT)
		actor.velocity=Vector3(flat.x,-.1 if actor.is_on_floor() else actor.velocity.y-Motor.GRAVITY*DT,flat.z)
		actor.move_and_slide()
		floor_ticks+=int(actor.is_on_floor())
		await physics_frame
	var moved := actor.position-start
	results[name]={"displacement":[moved.x,moved.y,moved.z],"floor_ticks":floor_ticks}
	if expect_climb:
		if downhill:
			_check(moved.x < -1.0 and moved.y < -.25 and floor_ticks>=80,name+": actual grounded slope descent")
		else:
			_check(moved.x>1.0 and moved.y>.25 and floor_ticks>=80,name+": actual slope ascent")
	else:
		_check(floor_ticks<10 or moved.y<.10,name+": steep slope is not a walkable floor")

## Real walking off a ledge must become airborne, not manufacture a step
## or bridge an unsupported gap. A lower catch floor bounds the fixture.
func _gap() -> void:
	await _setup(false)
	_box(Vector3(-1,-.2,0),Vector3(2,.4,3))
	_box(Vector3(2,-.2,0),Vector3(1.5,.4,3))
	_box(Vector3(0,-1.5,0),Vector3(8,.4,6))
	actor.position=Vector3(-.6,.86,0)
	await _settle()
	var first_air := -1
	var max_y := actor.position.y
	var min_y := actor.position.y
	var accepted := 0
	for i in range(90):
		var grounded := actor.is_on_floor()
		var before := actor.position
		var flat := Motor.horizontal_velocity(actor.velocity,Vector3(1.65,0,0),grounded,DT)
		actor.velocity=Vector3(flat.x,-.1 if grounded else actor.velocity.y-Motor.GRAVITY*DT,flat.z)
		actor.move_and_slide()
		if grounded and (actor.position-before).length()<.005:
			accepted+=int(Step.try_step(actor,Vector3(1.65*DT,0,0)))
		if not actor.is_on_floor() and first_air<0:
			first_air=i
		max_y=maxf(max_y,actor.position.y)
		min_y=minf(min_y,actor.position.y)
		await physics_frame
	results["unsupported_gap"]={"first_air_tick":first_air,"accepted_steps":accepted,"max_y":max_y,"min_y":min_y}
	_check(first_air>=0 and first_air<60,"Gap becomes airborne")
	_check(accepted==0,"No step fabricated across gap")
	_check(min_y<.2 and max_y<.90,"Gap falls to lower catch floor, no upward teleport")

## Exercise the actual courtyard avatar stance code without requiring its
## visual mesh. A 15mm standing clearance must not be blocked by probing
## a shape shifted 25mm above its final physical location.
func _stance_case(name: String, ceiling: float, allowed: bool) -> void:
	await _setup()
	var avatar := Avatar.new()
	avatar.actor=actor
	avatar.collider=actor.get_child(0) as CollisionShape3D
	await _settle()
	var center := actor.position
	avatar._stance(true)
	var capsule := avatar.collider.shape as CapsuleShape3D
	_check(avatar.crouched and absf(capsule.height-1.1)<.001 and absf(avatar.collider.position.y+.3)<.001,name+": crouch preserves capsule bottom")
	_box(Vector3(0,ceiling+.15,0),Vector3(3,.3,3))
	await physics_frame
	avatar._stance(false)
	var standing := not avatar.crouched
	results[name]={"standing":standing,"height":capsule.height,"offset":avatar.collider.position.y,"ceiling":ceiling}
	_check(standing==allowed,name+": correct standing clearance")
	_check(actor.position.is_equal_approx(center),name+": stance cannot move physical body")
	_check(absf(capsule.height-(1.7 if allowed else 1.1))<.001 and absf(avatar.collider.position.y-(0.0 if allowed else -.3))<.001,name+": shape and stance state agree")
	if not allowed:
		# Move away while still crouched, then ensure retry can stand.
		for i in range(150):
			actor.velocity=Vector3(1.65,-.1,0)
			actor.move_and_slide()
			await physics_frame
		avatar._stance(false)
		_check(not avatar.crouched and absf(capsule.height-1.7)<.001,name+": stand after clearing overhead obstacle")

func _run() -> void:
	await _setup()
	await _settle()
	_step_case("clear_ground_not_step",false,Vector3(.12,0,0))
	await _setup()
	await _settle()
	_step_case("vertical_request_rejected",false,Vector3(0,.12,0))
	await _curb(.18,"curb_18cm",true)
	await _curb(.28,"curb_28cm",true)
	await _curb(.45,"wall_45cm",false)
	await _curb(.18,"blocked_overhead",false,true)
	await _setup(false)
	_box(Vector3(-1,-.2,0),Vector3(2.2,.4,3))
	_box(Vector3(1.3,-.25,0),Vector3(2.2,.4,3))
	await _settle()
	_step_case("lower_support_not_step",false,Vector3(.45,0,0))
	await _slope(20.0,"slope_20deg",true)
	await _slope(20.0,"downhill_20deg",true,true)
	await _gap()
	await _stance_case("low_ceiling",1.4,false)
	await _stance_case("tight_clearance",1.715,true)
	await _stance_case("open_clearance",2.3,true)
	await _slope(60.0,"slope_60deg",false)
	print("TERRAIN_CONTRACT_REPORT: ",JSON.stringify(results))
	fixture.queue_free()
	await physics_frame
	await physics_frame
	if failures.is_empty():
		print("TERRAIN_CONTRACT: PASS checks=",checks)
		quit(0)
	else:
		for issue in failures:
			push_error("TERRAIN_CONTRACT: "+issue)
		quit(1)
