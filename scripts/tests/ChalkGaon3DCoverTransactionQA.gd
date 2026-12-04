extends SceneTree
## Candidate real-physics cover contract. The live game is not replaced.
const DT := 1.0 / 60.0
var world: Node3D
var holder: CharacterBody3D
var other: CharacterBody3D
var cover: RigidBody3D
var controller: RefCounted
var failures: Array[String] = []
var checks := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)

func _shape(body: CollisionObject3D, size: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)

func _actor(at: Vector3) -> CharacterBody3D:
	var body := CharacterBody3D.new()
	world.add_child(body)
	body.position = at
	body.collision_layer = 2
	body.collision_mask = 1
	_shape(body, Vector3(.50,1.65,.50))
	return body

func _settle() -> void:
	await physics_frame
	await physics_frame

func _step(count: int, paused: bool = false) -> void:
	for i in range(count):
		controller.tick(DT, paused)
		await physics_frame

func _supported(t: Transform3D) -> bool:
	return absf(t.origin.y-.22)<.015 and t.origin.x>-6.0 and t.origin.x<-1.0

func _run() -> void:
	# Dynamic load makes a missing candidate fail as a test, not a parser error.
	var candidate = load("res://scripts/3d/CoverTransaction3D.gd")
	if candidate == null:
		push_error("COVER_TRANSACTION: missing implementation")
		quit(1)
		return
	controller = candidate.new()
	world = Node3D.new()
	root.add_child(world)
	var floor_body := StaticBody3D.new()
	world.add_child(floor_body)
	floor_body.position = Vector3(0,-.10,0)
	_shape(floor_body,Vector3(20,.20,20))
	cover = RigidBody3D.new()
	world.add_child(cover)
	cover.freeze = true
	cover.position = Vector3(-3,.22,0)
	cover.rotation.y = .27
	cover.add_to_group("future_movable_props")
	_shape(cover,Vector3(1,.4,.8))
	holder = _actor(Vector3(-4.4,.85,0))
	other = _actor(Vector3(3,.85,0))
	await _settle()
	var original := cover.global_transform
	_check(not controller.install(floor_body,1.4,Callable(self,"_supported")), "Fixed structural surface rejected")
	if not controller.install(cover,1.6,Callable(self,"_supported")):
		push_error("COVER_TRANSACTION: eligible cover setup failed")
		quit(1)
		return
	var floor_mark := ChalkStroke3D.new()
	floor_body.add_child(floor_mark)
	floor_mark.owner_id = 1
	floor_mark.stroke_id = 1
	floor_mark.add_surface_point(Vector3(-3.2,0,0),Vector3.UP,false)
	floor_mark.add_surface_point(Vector3(-2.8,0,0),Vector3.UP)
	var underside := ChalkStroke3D.new()
	cover.add_child(underside)
	underside.owner_id = 1
	underside.stroke_id = 2
	underside.add_surface_point(cover.to_global(Vector3(-.2,-.2,0)),Vector3.DOWN,false)
	underside.add_surface_point(cover.to_global(Vector3(.2,-.2,0)),Vector3.DOWN)
	var floor_point := floor_mark.to_global(floor_mark.local_points[0])
	var local_underside := underside.local_points[0]
	_check(controller.request_lift(holder,1.8),"Eligible lift starts")
	await _step(125)
	_check(controller.state_name()=="LIFTED","Controlled lift reaches working height")
	var lifted := cover.global_transform
	_check(lifted.origin.y>1.95 and lifted.basis.is_equal_approx(original.basis),"Original orientation retained")
	# Same observable input for idle and prolonged drawing: actor remains nearby.
	await _step(660)
	_check(controller.state_name()=="LIFTED" and controller.away_seconds==0.0,"11 seconds nearby idle cannot start return")
	holder.position = Vector3(-3.0,.85,0)
	await _settle()
	await _step(660)
	_check(controller.state_name()=="LIFTED" and controller.away_seconds==0.0,"11 seconds beneath exposed surface cannot start return")
	_check(cover.global_transform.is_equal_approx(lifted),"No automatic movement above working actor")
	holder.position = Vector3(-6.5,.85,0)
	await _settle()
	await _step(240)
	_check(controller.state_name()=="LIFTED" and absf(controller.away_seconds-4.0)<.02,"Four seconds away does not restore")
	await _step(180,true)
	_check(absf(controller.away_seconds-4.0)<.02,"Pause freezes countdown")
	holder.position = Vector3(-4.4,.85,0)
	await _settle()
	await _step(1)
	_check(controller.away_seconds==0.0,"Reentry cancels countdown")
	holder.position = Vector3(-6.5,.85,0)
	await _settle()
	await _step(299)
	_check(controller.state_name()=="LIFTED","299 physics ticks is less than five seconds")
	await _step(1)
	_check(controller.state_name()=="RETURNING","300 ticks starts automatic return")
	holder.position = Vector3(-4.4,.85,0)
	await _settle()
	await _step(1)
	_check(controller.state_name()=="LIFTED" and cover.global_transform.is_equal_approx(lifted),"Reentry interrupts auto return before descent")
	holder.position = Vector3(-6.5,.85,0)
	other.position = Vector3(-3,.85,0)
	await _settle()
	await _step(300)
	await _step(90)
	_check(controller.state_name()=="RETURNING" and controller.blocked,"Other actor blocks full swept return")
	_check(cover.global_transform.is_equal_approx(lifted),"No partial descent onto other actor")
	other.position = Vector3(3,.85,0)
	await _settle()
	await _step(130)
	_check(controller.state_name()=="RESTING" and cover.global_transform.is_equal_approx(original),"Clearance resumes safe exact restoration")
	holder.position = Vector3(-4.4,.85,0)
	await _settle()
	_check(controller.request_lift(holder,1.8),"Relift")
	await _step(125)
	_check(controller.request_manual_return(holder),"Manual return remains available without departure")
	await _step(130)
	_check(controller.state_name()=="RESTING" and cover.global_transform.is_equal_approx(original),"Manual exact restoration")
	_check(controller.request_lift(holder,1.8),"Lift for intentional relocation")
	await _step(125)
	_check(controller.begin_carry(holder),"Start explicit carry")
	var destination := Transform3D(original.basis,Vector3(-5.4,.22,0))
	holder.position = Vector3(-5.4,.85,1.2)
	await _settle()
	for i in range(160):
		controller.move_carried(holder,destination,DT)
		await physics_frame
	_check(cover.global_position.distance_to(destination.origin)<.005,"Carry moves through physical increments to new location")
	_check(controller.commit_place(holder),"Valid supported placement commits new resting transform")
	_check(controller.state_name()=="RESTING" and controller.resting_transform.is_equal_approx(destination),"New resting position and original rotation stored")
	holder.position = Vector3(-8.0,.85,0)
	await _settle()
	await _step(400)
	_check(cover.global_transform.is_equal_approx(destination),"Placed object never snaps back to authored spawn")
	_check(floor_mark.to_global(floor_mark.local_points[0]).is_equal_approx(floor_point),"Floor chalk does not move")
	_check(underside.local_points[0].is_equal_approx(local_underside) and underside.to_global(local_underside).is_equal_approx(cover.to_global(local_underside)),"Underside chalk follows object-local transform")
	_check(underside.owner_id==1 and underside.stroke_id==2 and floor_mark.stroke_id==1,"Mark identity preserved")
	holder.position = Vector3(-5.4,.85,1.2)
	await _settle()
	_check(controller.request_lift(holder,1.8),"Relift at new resting point")
	await _step(125)
	_check(controller.request_manual_return(holder),"Return to relocated resting point")
	await _step(130)
	_check(cover.global_transform.is_equal_approx(destination),"Manual restoration uses new resting point")
	controller = null
	world.queue_free()
	await process_frame
	await process_frame
	for failure in failures:
		push_error("COVER_TRANSACTION: "+failure)
	if failures.is_empty():
		print("CHALK_GAON_3D_COVER_TRANSACTION: PASS checks=",checks)
	quit(0 if failures.is_empty() else 1)
