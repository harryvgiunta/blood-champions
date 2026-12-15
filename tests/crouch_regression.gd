extends SceneTree
## Wall contact must not own the player's stance. A real ceiling still limits
## standing, jumping and the capsule that a second player sees.
const Actor = preload("res://scripts/warband/warband_body.gd")
const DT := 1.0 / 60.0
var scene := Node3D.new()
var actor := Actor.new()
var floor_body: StaticBody3D
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("run")

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)

func box(size: Vector3, center: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = center
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	body.add_child(collider)
	scene.add_child(body)
	return body

func drive(frames: int, motion := Vector2.ZERO) -> void:
	for frame in frames:
		actor.update_input(motion, false)
		actor.step(DT, [actor])
		actor.rig.advance_animation(DT)

func relocate(point: Vector3) -> void:
	actor.spawn_point = point
	actor.revive()
	drive(20)

func capsule_clear() -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = actor.crouch._capsule
	query.collision_mask = actor.collision_mask
	query.exclude = [actor.get_rid(), floor_body.get_rid()]
	query.transform = actor.crouch._collider.global_transform
	return scene.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()

func wall_contact() -> void:
	var wall := box(Vector3(6, 1.4, 0.4), Vector3(0, 0.7, -1))
	await physics_frame
	relocate(Vector3.ZERO)
	drive(30, Vector2.UP)
	check(actor.is_on_wall() and not actor.crouch.crouched, "Low obstacles stop travel without ducking the character")
	var start := actor.position
	actor.rig.set_weapon("bow")
	actor.combat.set_aim(actor.global_position + Vector3(0, 1.6, -10))
	check(actor.combat.begin_draw(), "A nearby wall doesn't lock the hands")
	drive(15)
	var paid := actor.stamina
	actor.combat.release_draw()
	check(actor.rig.phase == "RELEASE" and actor.stamina < paid and actor.position.distance_to(start) < 0.01,
		"The shot commits on release without moving the body")
	drive(54, Vector2.RIGHT)
	check(actor.position.x > 3.5, "Movement continues past the end of the wall")
	wall.free()

func tree_contact() -> void:
	var species: Dictionary = WorldStyle.frontier().species_by_id("ironoak")
	var variant: Dictionary = TreeKit.build_variants(species, 4242)[0]
	var trunk := StaticBody3D.new()
	scene.add_child(trunk)
	TreeKit.add_trunk_solids(trunk, Vector3.ZERO, variant, 1.2)
	var radius := TreeKit.trunk_footprint(variant, 1.2)
	var ball := StaticBody3D.new()
	ball.position = Vector3(8, 1.05, 0)
	var collider := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 0.85
	collider.shape = shape
	ball.add_child(collider)
	scene.add_child(ball)
	await physics_frame
	relocate(Vector3(0, 0, radius + 3.0))
	drive(70, Vector2.UP)
	check(actor.is_on_floor() and actor.crouch.can_stand() and not actor.crouch.crouched
		and absf(actor.position.z - radius - actor.crouch._capsule.radius) < 0.04,
		"The standing capsule stops at the generated trunk's drawn footprint")
	relocate(Vector3(8, 0, 4))
	drive(70, Vector2.UP)
	check(actor.is_on_floor() and actor.crouch.can_stand() and not actor.crouch.crouched,
		"Side contact with a round prop isn't a ceiling")
	ball.free()
	trunk.free()

func interrupted_rise() -> void:
	relocate(Vector3.ZERO)
	actor.set_crouch(true)
	drive(15)
	check(actor.crouch.crouched and actor.crouch._capsule.height < 1.2, "Crouch shrinks the live capsule")
	actor.set_crouch(false)
	drive(2)
	var interrupted := actor.crouch._capsule.height
	var ceiling := box(Vector3(2, 0.2, 2), actor.position + Vector3.UP * (interrupted + 0.12))
	await physics_frame
	drive(1)
	check(is_equal_approx(actor.crouch._capsule.height, interrupted) and not actor.crouch.crouched and capsule_clear(),
		"Blocked mid-rise cannot grow through the ceiling during grace")
	var guest := Actor.new()
	scene.add_child(guest)
	var state := Actor.unpack_body_snapshot(bytes_to_var(var_to_bytes(actor.pack_body_snapshot())))
	guest.apply_snapshot(state)
	check(is_equal_approx(guest.crouch._capsule.height, interrupted) and is_equal_approx(guest.rig._crouch_amount, actor.rig._crouch_amount),
		"A joining guest sees the same partial stance and collision height")
	guest.free()
	drive(20)
	check(actor.crouch.crouched and actor.crouch._capsule.height < 1.2, "Sustained obstruction folds the body back down")
	ceiling.free()
	drive(20)
	check(not actor.crouch.crouched and is_equal_approx(actor.crouch._capsule.height, 1.8), "Clearance restores standing")

func sloped_lintel() -> void:
	var tilt := atan(1.5)
	# The centreline clears a standing head, but its shoulder would clip the slope.
	var roof := box(Vector3(2, 0.2, 2.2), Vector3(0, 2.01 + 0.1 / cos(tilt), 0))
	roof.rotation.z = -tilt
	var wall := box(Vector3(0.6, 1.8, 4), Vector3(-3, 0.9, 0))
	await physics_frame
	relocate(Vector3(0, 0, 2.5))
	actor.set_crouch(true)
	drive(15)
	drive(66, Vector2.UP)
	drive(10)
	actor.set_crouch(false)
	check(not actor.crouch.force_stand(), "A forced stand respects the full shoulder volume")
	actor.press_jump(false)
	drive(10)
	check(actor.is_on_floor() and actor.crouch.crouched and capsule_clear(), "A blocked jump stays under the sloped lintel")
	var partial := false
	var clear := true
	for frame in 65:
		drive(1, Vector2.LEFT)
		if actor.crouch.crouch_amount > 0.0:
			clear = clear and capsule_clear()
			partial = partial or actor.crouch.crouch_amount < 0.99
	check(clear and partial and not actor.crouch.crouched, "Walking out leaves room to rise smoothly without clipping")
	actor.set_crouch(true)
	drive(15, Vector2.LEFT)
	actor.set_crouch(false)
	drive(25, Vector2.LEFT)
	check(actor.is_on_wall() and is_equal_approx(actor.crouch._capsule.height, 1.8), "Standing next to a vertical face needs no extra lateral space")
	wall.free()
	roof.free()

func run() -> void:
	root.add_child(scene)
	floor_body = box(Vector3(44, 1, 44), Vector3(0, -0.5, 0))
	actor.authoritative = true
	scene.add_child(actor)
	actor.configure(1, "Crouch", Vector3.ZERO)
	actor.ability.roll_sample = func(): return 1.0
	actor.rig.set_physics_process(false)
	await wall_contact()
	await tree_contact()
	await interrupted_rise()
	await sloped_lintel()
	scene.free()
	print("CROUCH_REGRESSION checks=", checks, " failures=", failures)
	quit(int(failures != 0))
