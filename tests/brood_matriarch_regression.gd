extends SceneTree
## Real nest -> paid adult -> director constructor per child, in a translated
## World3D. An immobile physical quarry holds ground rather than clearing a
## convenient landing space for the test. No manual calls to the delivery step.
const Spawn = preload("res://scripts/roguelite/blood_spawn.gd")
const Brood = preload("res://scripts/roguelite/blood_spawn_brood.gd")
const Stage = preload("res://scripts/roguelite/roguelite_stage.gd")
const Director = preload("res://scripts/roguelite/run_director.gd")
const Fixture = preload("res://tests/blood_spawn_regression.gd")

class Field extends Node3D:
	var bodies: Array = []
	var guards: Array = []

var world: Field
var stage: Stage
var director: Director
var quarry: Fixture.Witness
var mother: Spawn
var checks := 0
var failures := 0
var stamps: Array[int] = []
var seeds := {}
var guest_signals := 0
var max_socket_error := 0.0

func _initialize() -> void:
	call_deferred("run")

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error("MAW_FAIL  " + message)

func frames(count: int) -> void:
	for _i in count: await physics_frame

func solid(at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var box := BoxShape3D.new()
	box.size = size
	var shape := CollisionShape3D.new()
	shape.shape = box
	body.add_child(shape)
	# Register at the destination: a new 1.4m box at the stage origin
	# would lift the mother by .7m before the first physics sync.
	body.position = stage.to_local(at)
	stage.add_child(body)
	return body

func setup() -> void:
	world = Field.new()
	world.position = Vector3(85, 21, -48)
	root.add_child(world)
	current_scene = world
	stage = Stage.new()
	stage.radius = 16.0
	world.add_child(stage)
	solid(stage.global_position - Vector3.UP * 0.5, Vector3(48, 1, 48))
	director = Director.new()
	world.add_child(director)
	director.world = world
	director.stage = stage
	director.run_active = true
	director.wave_active = true
	director.level = 3
	director.wave = 3
	quarry = Fixture.Witness.new()
	world.add_child(quarry)
	world.bodies.append(quarry)
	await frames(2)

func displayed_open_center() -> Vector3:
	# Compare the live child's centre to the independently submitted draw
	# transform and the two decoded incisor landmarks in the held VAT slice.
	var draw: Transform3D = mother._handle._skin.at
	return (draw * mother._stroke.lower[0]).lerp(draw * mother._stroke.upper[0], 0.5)

func observe_birth(spec: Dictionary, at: Vector3) -> void:
	stamps.append(Engine.get_physics_frames())
	seeds[int(spec.seed)] = true
	var child_center := at + Vector3.UP * (Brood.BASE_HEIGHT * Brood.MINI_SIZE * 0.5)
	var error_m := displayed_open_center().distance_to(child_center)
	max_socket_error = maxf(max_socket_error, error_m)
	check(mother.state == "MAW_OPEN" and error_m < 0.005,
		"each receipt is centred between the held-open teeth (error %.4fm)" % error_m)
	check(not spec.get("elite", true) and not spec.get("volatile", true) and not spec.get("matriarch", false),
		"children do not inherit rank, volatility or another brood")
	var baby: Spawn = director._mobs.back()
	var event: Dictionary = director._mob_events[str(baby.name)]
	check(baby != mother and baby.hatchling and baby.state == "CRAWL" and baby.global_position.is_equal_approx(at)
		and event.at.is_equal_approx(at) and event.spec == spec and world.guards.has(baby),
		"a distinct counted, replicated physics body starts at the jaw, not the landing site")
	check(baby._mother == mother and mother.get_collision_exceptions().has(baby) and baby.collision_mask == 1,
		"stable mother name resolves in this field and kin cannot jam the exit")

func plant(use_nest: bool, budget := 0) -> bool:
	stamps.clear()
	seeds.clear()
	quarry.downed = false
	quarry.global_position = world.global_position
	if use_nest:
		var party: Array[Vector3] = [quarry.global_position]
		var posts: Array[Vector3] = []
		var nest := Brood.new(478, 3, false, false, party, posts)
		if budget > 0: nest.total = budget
		nest.hatch(stage, nest.cap, party, director._spawn_spec)
	else:
		director._spawn_spec({"kind": Brood.KIND, "elite": true, "matriarch": true,
			"species": "maw_matriarch", "seed": 478}, stage.global_position + Vector3.UP * 0.08)
	if director._mobs.is_empty():
		check(false, "the normal floor-three brood rolls a paid adult on clear ground")
		return false
	mother = director._mobs[0] as Spawn
	check(mother != null and mother.matriarch and not mother.volatile_body, "ordinary route fields the giant Gullet")
	if mother == null or not mother.matriarch: return false
	mother.hatchling_born.connect(observe_birth)
	quarry.global_position = mother.global_position + Vector3(0.1, 0.0, -3.3)
	for _i in 140:
		await physics_frame
		if mother.state == "MAW_LOAD": return true
	check(false, "the adult plants under its own chase clock")
	return false

func clear_field() -> void:
	director._free_mobs()
	await process_frame
	await frames(2)

func full_litter() -> void:
	if not await plant(true): return
	var feet := mother.global_position
	var shell := (mother.get_node("Hurtbox") as CollisionShape3D).shape as CylinderShape3D
	check(mother.scale.is_equal_approx(Vector3.ONE) and is_equal_approx(shell.radius, Spawn.RADIUS * Brood.MAW_SIZE)
		and is_equal_approx(shell.height, Spawn.HEIGHT * Brood.MAW_SIZE)
		and mother.get_aim_position().is_equal_approx(feet + Vector3.UP * shell.height * 0.5)
		and mother._handle._skin.at.basis.get_scale().is_equal_approx(Vector3.ONE * Brood.MAW_SIZE),
		"the scaled draw, physical shell and aim share one foot, not a scaled root")
	var nameplate := mother.get_node(Director.CorpseHold.RANK_TAG) as Label3D
	check(nameplate.position.y > shell.height + 0.8, "the rank plate clears the open maw instead of covering the birth")
	var planted := true
	var held := true
	var crawl_sample := false
	var host_open := {}
	var baby_sample := {}
	var baby_event := {}
	for _i in 320:
		await physics_frame
		if mother.state.begins_with("MAW_"):
			planted = planted and mother.global_position.distance_to(feet) < 0.02
		if mother.state == "MAW_OPEN":
			host_open = mother.snapshot()
			held = held and is_equal_approx(mother._handle._pose.r, Spawn.Visual.Clip.BITE) \
				and is_equal_approx(mother._handle._pose.g, Spawn.Visual.OPEN_JAW_PHASE)
			if stamps.size() == 2: mother.apply_blast_impulse(Vector3.RIGHT * 5.0)
		if not crawl_sample and director._mobs.size() > 1:
			var child: Spawn = director._mobs[1]
			if child.state == "CRAWL" and child._age > 0.12:
				crawl_sample = child.global_position.distance_to(child._crawl_start) > 0.15 \
					and child.global_position.y > child._crawl_end.y + 0.22
				baby_sample = child.snapshot()
				baby_event = director._mob_events[str(child.name)]
		if mother._brood_spent and mother.state == "RECOVER": break
	check(planted and held and not host_open.is_empty(), "load and open hold the actual incisor pose and the planted foot")
	check(crawl_sample, "a live hatchling traverses the jaw before reaching the ground")
	check(stamps.size() == 10 and seeds.size() == 10, "one finite litter of exactly ten distinct children")
	if stamps.size() == 10:
		var duration := float(stamps.back() - stamps.front()) / Engine.physics_ticks_per_second
		check(duration >= 1.75 and duration <= 2.25, "ten deliveries are spread over roughly two seconds")
	await frames(360)
	check(stamps.size() == 10 and director.live_mobs().size() == 11 and director._mob_events.size() == 11,
		"holding ground leaves ten living, counted children; no repeat and no recursion")
	var rejoined := true
	for body: Spawn in director._mobs:
		if body == mother: continue
		rejoined = rejoined and body.hatchling and body.alive and body.state != "CRAWL" and body.hunting() \
			and not body.matriarch and not body.volatile_body and body.collision_mask == 7 \
			and not mother.get_collision_exceptions().has(body) and body._mother == null \
			and body._handle._skin.at.basis.get_scale().is_equal_approx(Vector3.ONE * Brood.MINI_SIZE)
	check(rejoined, "all ten regain ordinary pack combat, draw scale and collisions")
	if not host_open.is_empty() and not baby_sample.is_empty():
		await replica_reentry(host_open, baby_event, baby_sample)

func replica_reentry(open: Dictionary, event: Dictionary, baby_snap: Dictionary) -> void:
	# On interest re-entry event.at can be the child's CURRENT position; the
	# replica plays snapshots there, not a second trip from a local mother.
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var room := Node3D.new()
	viewport.add_child(room)
	var copies: Array[Spawn] = []
	for pair in [[director._mob_events[str(mother.name)], open], [event, baby_snap]]:
		var packet: Dictionary = pair[0]
		var snap: Dictionary = pair[1]
		var copy := Spawn.new()
		copy.replica = true
		copy.configure(packet.spec, packet.life, packet.rate, packet.damage)
		copy.hatchling_born.connect(func(_spec, _at): guest_signals += 1)
		copy.position = snap.p
		room.add_child(copy)
		copies.append(copy)
		copy.apply_snapshot(snap, 10)
		copy.set_streamed(false, 11)
		copy.apply_snapshot(snap, 12)
		check(copy.state == snap.s and copy.global_position.is_equal_approx(snap.p), "re-entry restores host pose and foot")
	check(is_equal_approx(copies[0]._handle._pose.g, Spawn.Visual.OPEN_JAW_PHASE)
		and copies[1]._handle._pose.r == Spawn.Visual.Clip.CHASE, "guest holds the same real open jaw and moving gait")
	await frames(150)
	var actors := 0
	for child in room.get_children():
		if child is Spawn: actors += 1
	check(guest_signals == 0 and actors == 2, "replicas only draw their two paid constructors")
	viewport.queue_free()

func interrupted(mode: String) -> void:
	if not await plant(false): return
	if mode == "death":
		# Build a real obstruction AFTER commitment. It fills the proposed
		# socket; no fallback on the far side, no receipts spent in the wall.
		var wall := solid(displayed_open_center(), Vector3(1.0, 1.4, 0.16))
		await frames(66)
		check(stamps.is_empty() and mother.state == "MAW_OPEN",
			"wall at %s must hold loaded mouth at %s; state=%s, deliveries=%d" % [
			wall.global_position, displayed_open_center(), mother.state, stamps.size()])
		wall.queue_free()
		await process_frame
	for _i in 180:
		await physics_frame
		if stamps.size() >= 4: break
	check(stamps.size() == 4, "four live deliveries before " + mode)
	match mode:
		"death": mother.take_damage(mother.max_health * 2.0, -1)
		"wipe": quarry.downed = true
		"transition": director._free_mobs()
		"clear":
			director.level_cleared = true
			mother.cancel_brood()
	await frames(160)
	check(stamps.size() == 4, "no late deliveries after " + mode)
	if mode == "death": check(director.live_mobs().size() == 4, "death leaves already delivered children alive and counted")
	director.level_cleared = false
	print("MAW_SOCKET_MAX_ERROR_M ", max_socket_error)

func run() -> void:
	await setup()
	var party: Array[Vector3] = [quarry.global_position]
	var fixtures: Array[Vector3] = []
	for rule in [[2,false,false,false], [3,false,false,true], [4,false,false,false],
			[6,false,true,false], [9,false,true,false], [10,true,false,true]]:
		var nest := Brood.new(12591, rule[0], rule[1], rule[2], party, fixtures)
		var found: Array[bool] = []
		nest.hatch(stage, nest.cap, party, func(spec, _at): found.append(spec.get("matriarch", false)))
		check(not found.is_empty() and found.count(true) == int(rule[3]), "earned floor schedule: " + str(rule))
	await full_litter()
	await clear_field()
	if await plant(true, 5):
		await frames(320)
		check(stamps.size() == 4 and director.live_mobs().size() == 5,
			"a five-body nest cannot issue ten children on top of the mother")
	await clear_field()
	for mode in ["death", "wipe", "transition", "clear"]:
		await interrupted(mode)
		await clear_field()
	world.queue_free()
	await process_frame
	print("BROOD_MATRIARCH_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)
