extends SceneTree

const Arrow = preload("res://scripts/arrow.gd")
const Mob = preload("res://scripts/devil_mob.gd")
var failures := 0
var defeats := 0
var arena: Node3D

class Target extends StaticBody3D:
	var health := 100.0
	var healing := 0.0

	func take_damage(amount: float, _source: int, _head: bool) -> void:
		health -= amount

	func heal_from_hit(amount: float) -> void:
		healing += amount

func _initialize() -> void:
	call_deferred("run")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func fire(damage: float) -> Node3D:
	var arrow := Arrow.new()
	arena.add_child(arrow)
	var excluded: Array[RID] = []
	arrow.launch(Vector3(0, 1, 5), Vector3.FORWARD, 32.0, damage, excluded)
	return arrow

func box(body: StaticBody3D, at: Vector3, size: Vector3, centre := Vector3.ZERO) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = centre
	body.add_child(collision)
	body.position = at
	arena.add_child(body)

func shaft() -> Arrow:
	var arrow := Arrow.new()
	arena.add_child(arrow)
	arrow.set_physics_process(false) # Advance exactly one measured tick ourselves.
	return arrow

func close_pierce() -> void:
	var first := Target.new()
	var second := Target.new()
	var wall := StaticBody3D.new()
	var size := Vector3(0.02, 2, 1)
	box(first, Vector3(0.20, 2, 15), size)
	box(second, Vector3(0.24, 2, 15), size)
	box(wall, Vector3(0.28, 2, 15), size)
	await physics_frame
	await physics_frame
	var arrow := shaft()
	arrow.pierce_growth = 0.5
	arrow.gravity_scale = 25.0
	var receipts: Array = []
	var stops: Array = []
	arrow.on_hit = func(unit, _at, paid, _crit, _proc): receipts.append([unit, paid, arrow.velocity.y])
	arrow.impacted.connect(func(body_hit, _at): stops.append(body_hit))
	var origin := Vector3(0, 2, 15)
	arrow.launch(origin, Vector3.RIGHT, 20.0, 10.0, [], Vector3.INF, 2)
	arrow._fly(0.05)
	check(stops == [true, true, false] and not arrow.flying and arrow.pierce == 0,
		"Two thin bodies and the wall must all resolve in order in one tick")
	check(absf(arrow.position.x - 0.27) < 0.001 and is_equal_approx(arrow.age, 0.05),
		"The arrow stops at the wall face and advances its age only once")
	check(first.health == 90 and second.health == 85 and receipts.size() == 2,
		"Each pierce pays once, with growth applied only to the following victim")
	if receipts.size() == 2:
		check(receipts[0][0] == first and receipts[1][0] == second
			and absf(receipts[0][2] + 0.95) < 0.01 and absf(receipts[1][2] + 1.15) < 0.01,
			"Each wound sees its own incoming velocity, not the end-of-tick velocity")
	var mirror := shaft()
	mirror.authoritative_damage = false
	mirror.gravity_scale = 0.0
	mirror.launch(origin, Vector3.RIGHT, 20.0, 10.0, [])
	mirror._fly(0.05)
	check(mirror.flying and mirror.position.is_equal_approx(origin + Vector3.RIGHT)
		and first.health == 90, "A visual copy flies through even a nonempty hit mask")

func two_body_ricochet() -> void:
	var first := Target.new()
	var second := Target.new()
	var shooter := Target.new()
	arena.add_child(shooter)
	var size := Vector3(0.10, 0.3, 0.10)
	box(first, Vector3(0.25, 0, 18), size, Vector3.UP * 1.1)
	box(second, Vector3(0.40, 0, 18.4), size, Vector3.UP * 1.1)
	await physics_frame
	await physics_frame
	var arrow := shaft()
	arrow.gravity_scale = 0.0
	arrow.bounces = 2
	arrow.bounce_scale = 0.7
	arrow.shooter = shooter
	arrow.heal_on_hit = 3.0
	var victims: Array = []
	arrow.on_hit = func(unit, _at, _paid, _crit, _proc): victims.append(unit)
	arrow.bounce_provider = func(_at, taken, _reach):
		check(taken.has(first.get_instance_id()), "Redirect provider must exclude the original unit by identity")
		return null if taken.has(second.get_instance_id()) else second
	arrow.launch(Vector3(0, 1.1, 18), Vector3.RIGHT, 60.0, 20.0, [])
	arrow._fly(1.0 / 60.0)
	check(victims == [first, second] and first.health == 80 and second.health == 86,
		"The redirected ray must actually strike the off-axis second collider with reduced damage")
	check(not arrow.flying and arrow.bounces == 1 and shooter.healing == 6.0,
		"Two paid hits heal twice; no third victim means no third payment or bounce spend")

func vertical_turnaround() -> void:
	var ceiling := StaticBody3D.new()
	box(ceiling, Vector3(0, 2.028, 21), Vector3(1, 0.008, 1))
	await physics_frame
	await physics_frame
	var arrow := shaft()
	arrow.gravity_scale = 4.0
	arrow.launch(Vector3(0, 2, 21), Vector3.UP, 1.0, 10.0, [])
	arrow._fly(0.125) # Ends at launch height, but rises above the underside first.
	check(not arrow.flying and absf(arrow.position.y - 2.024) < 0.001
		and absf(arrow.velocity.y - sqrt(1.0 - 32.0 * 0.024)) < 0.01,
		"Vertical turnaround must meet the ceiling on the ascent at contact speed")
	check(arrow.global_basis.is_finite() and -arrow.global_basis.z.dot(Vector3.UP) > 0.999,
		"A straight-up shaft keeps a finite frame aimed along its impact velocity")

func run() -> void:
	arena = Node3D.new()
	root.add_child(arena)
	# This mob integrates gravity even without a player. Give it the same layer-1
	# ground as the playable field; otherwise it falls out of the arrow's path
	# while the wall is taking the first shot.
	var floor_body := StaticBody3D.new()
	var ground := CollisionShape3D.new()
	var slab := BoxShape3D.new()
	slab.size = Vector3(24, 1, 24)
	ground.shape = slab
	ground.position.y = -0.5
	floor_body.add_child(ground)
	arena.add_child(floor_body)
	var enemy := Mob.new()
	enemy.mob_id = "hell_goat"
	enemy.position = Vector3(0, 0, -3)
	arena.add_child(enemy)
	enemy.defeated.connect(func(_enemy, _reward): defeats += 1)
	var original_health := enemy.health
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	var shape := BoxShape3D.new()
	shape.size = Vector3(3, 3, 0.3)
	var collision := CollisionShape3D.new()
	collision.position.y = 1.5
	collision.shape = shape
	wall.add_child(collision)
	arena.add_child(wall)
	await physics_frame
	await physics_frame
	var blocked := fire(20.0)
	await create_timer(0.4).timeout
	check(not blocked.flying and absf(blocked.position.z - 0.15) < 0.02, "Physical wall must stop the swept arrow at its surface")
	check(enemy.health == original_health, "An enemy behind a wall must not receive arrow damage")
	wall.queue_free()
	await physics_frame
	await physics_frame
	var direct := fire(20.0)
	await create_timer(0.4).timeout
	check(not direct.flying and enemy.health == original_health - 20.0, "Unobstructed arrow must hit the real enemy collider")
	fire(original_health)
	await create_timer(0.4).timeout
	check(not enemy.alive and defeats == 1, "Lethal arrow must defeat the enemy exactly once")
	fire(original_health)
	await create_timer(0.4).timeout
	check(defeats == 1, "Dead enemies must not yield repeated kill rewards")
	await close_pierce()
	await two_body_ricochet()
	await vertical_turnaround()
	arena.queue_free()
	await process_frame
	print("PROJECTILE_REGRESSION failures=", failures)
	quit(0 if failures == 0 else 1)
