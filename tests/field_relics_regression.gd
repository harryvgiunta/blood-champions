extends SceneTree
## The real opening encounter: a shaft chips the coffer, a bolt spends it,
## and a radial melee contact opens a font without claiming a creature kill.
## The same host constructor/hit/terminal receipts travel through a second
## ledger, deliberately replayed across a break and a field transition.

const Body = preload("res://scripts/roguelite/breakable_body.gd")
const Field = preload("res://scripts/roguelite/field_relics.gd")
const Director = preload("res://scripts/roguelite/run_director.gd")
const Effects = preload("res://scripts/roguelite/relic_effects.gd")
const Arrow = preload("res://scripts/arrow.gd")
const Bolt = preload("res://scripts/spell_projectile.gd")
const Posts = preload("res://scripts/roguelite/relic_posts.gd")
const PREFIX := "user://field_relics_test_"
var failures := 0
var game
var director
var ledger: Field
var actor


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
		push_error("FIELD_RELICS_FAIL  " + detail)


func run() -> void:
	var state = root.get_node("PlayerState")
	var band = root.get_node("Warband")
	var meta = root.get_node("Roguelite")
	state.save_path = PREFIX + "player.json"
	band.save_path = PREFIX + "band.json"
	meta.save_path = PREFIX + "meta.json"
	state.reset(false)
	band.reset_state()
	meta.reset(false)
	var flow = root.get_node("GameFlow")
	flow.active = false
	flow.world_start = "town"
	game = load("res://scenes/warband_world.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	for i in 600:
		if game.controller != null and not game.bodies.is_empty():
			break
		await physics_frame
	director = game.roguelite
	seed(0x57265)
	check(director.start_run().get("ok", false), "opening floor must start")
	for node in director.get_children():
		if node is Field:
			ledger = node
	for i in 8:
		await physics_frame
	var kinds := {}
	if ledger != null:
		for body in ledger._live.values():
			if not kinds.has(body.kind):
				kinds[body.kind] = body
			check(not director.live_mobs().has(body), "a relic is not a live mob")
	check(kinds.size() == 5 and not director.live_mobs().is_empty(),
		"all five kinds are reachable on the live first floor")
	if kinds.size() == 5:
		actor = game.bodies[0]
		await occlusion(kinds.powder_keg.global_position + Vector3.UP * 25.0)
		cache(kinds.guild_cache)
		fonts(kinds.life_font, kinds.wind_font)
		blast(kinds.powder_keg)
		var before: int = director.live_mobs().size()
		kinds.breach_seal.receive_relic_hit(10000, actor.slot)
		var gained: int = director.live_mobs().size() - before
		check(gained > 0 and gained <= 3 and not director.level_cleared,
			"an active seal adds a bounded, counted encounter")
		director.admin_kill_all()
		director.tick(0.016)
		check(director.level_cleared, "untouched relics do not hold the reward chests")
		var purse: int = director.gold()
		for body in ledger._live.values():
			if body.kind == "breach_seal":
				body.receive_relic_hit(10000, actor.slot)
		check(director.live_mobs().is_empty() and director.gold() == purse,
			"a spent rift cannot buy another fight or a payout")
		await cave_breach()
	await rich_ground()
	director._close_run()
	for suffix in ["player.json", "band.json", "meta.json"]:
		if FileAccess.file_exists(PREFIX + suffix):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(PREFIX + suffix))
	print("FIELD_RELICS_REGRESSION failures=", failures)
	quit(1 if failures else 0)


func cache(body: Body) -> void:
	var purse: int = director.gold()
	var kills: int = director.total_kills
	var at := body.get_aim_position()
	var direction := Vector3(0, -0.4, -1).normalized()
	var start := at - direction * 2.4
	var spawn := ledger._receipt("spawn", body)
	var arrow := Arrow.new()
	game.add_child(arrow)
	arrow.launch(start, direction, 32.0, 8.0, [])
	arrow._fly(0.1)
	check(body.health == Body.POOLS[body.kind] - 8.0 and not arrow.flying,
		"the swept arrow reaches layer-2 scenery without treating it as terrain")
	var hit := ledger._receipt("hit", body)
	var bolt := Bolt.new()
	bolt.kind = "bone"
	game.add_child(bolt)
	bolt.launch(start, direction, 32.0, 100.0, [], 1 | 2, true, start, 0.0)
	bolt._fly(0.1)
	check(not body.alive and body.collision_layer == 0, "a point spell breaks the collider immediately")
	body.receive_relic_hit(100, actor.slot)  # second contact in the same physics beat
	check(director.gold() == purse + Effects.CACHE_GOLD and director.total_kills == kills,
		"one real shared purse booking, not a hostile reward")
	mirror(spawn, hit, ledger._receipt("break", body))


func mirror(spawn: Dictionary, hit: Dictionary, terminal: Dictionary) -> void:
	var replica := Director.new()
	replica._client = true
	replica.run_active = true
	replica.run_seed = director.run_seed
	replica._floor_serial = director._floor_serial
	replica.level = 1
	replica.stage = Node3D.new()
	root.add_child(replica.stage)
	var guest := Field.new()
	replica.stage.add_child(guest)
	guest.setup(replica)
	guest.apply_event(spawn)
	guest.apply_event(hit)
	guest.apply_event(spawn)
	var body: Body = guest._live[spawn.id]
	body.receive_relic_hit(10000, 0)
	check(body.health == hit.hp and body.alive, "no stale heal or replica damage")
	guest.apply_event(terminal)
	guest.apply_event(terminal)
	guest.apply_event(spawn)
	check(guest._live.is_empty(), "terminal is permanent for this serial")
	guest.clear_floor()
	replica._floor_serial += 1
	guest.apply_event(spawn)
	check(guest._live.is_empty(), "a previous field cannot repopulate the next")
	replica.stage.queue_free()
	replica.free()


func fonts(life: Body, wind: Body) -> void:
	actor.global_position = life.global_position + Vector3.RIGHT * 1.4
	actor.health = actor.max_health - 1.0
	actor.stamina = 2.0
	actor.combat.ability_strike(2.3, 360.0, 200.0, 0.0, true)
	check(not life.alive and actor.health == actor.max_health and actor.stamina == 2.0,
		"melee contact opens a life pulse capped at the actual health maximum")
	actor.global_position = wind.global_position + Vector3.RIGHT * 1.4
	actor.stamina = actor.max_stamina - 1.0
	actor.health = 20.0
	wind.receive_relic_hit(1000, actor.slot)
	check(actor.stamina == actor.max_stamina and actor.health == 20.0,
		"wind fills only stamina to its own maximum")


func blast(keg: Body) -> void:
	var standing: Array = ledger._live.values().filter(func(item): return item.kind == "powder_keg")
	var at := keg.global_position
	actor.global_position = at + Vector3.RIGHT * 1.5
	actor.health = actor.max_health
	var mob = director.live_mobs()[0]
	mob.global_position = at + Vector3.FORWARD * 1.6
	mob.health = 300.0
	keg.receive_relic_hit(1000, actor.slot)
	check(actor.health < actor.max_health and mob.health < 300,
		"a visible keg victim is wounded regardless of faction, including its breaker")
	var ignited := standing.filter(func(item): return not item.alive).size()
	check(ignited >= 2 and ignited <= Field.MAX_IGNITIONS, "the seeded powder pair chains within its budget")


func occlusion(at: Vector3) -> void:
	var wall := StaticBody3D.new()
	director.stage.add_child(wall)
	wall.global_position = at
	var shape := BoxShape3D.new()
	shape.size = Vector3(3, 2, 0.2)
	var solid := CollisionShape3D.new()
	solid.shape = shape
	wall.add_child(solid)
	await physics_frame
	await physics_frame
	check(not Effects.visible(director, at + Vector3.FORWARD, at + Vector3.BACK),
		"a real wall, not a difference in floor heights, stops a horizontal blast ray")
	check(not Effects.visible(director, at + Vector3.DOWN * 2, at + Vector3.UP * 2),
		"a solid between storeys occludes an upwards blast")
	check(Effects.visible(director, at + Vector3.RIGHT * 4, at + Vector3.RIGHT * 4 + Vector3.UP),
		"open air beside the wall is not occluded")
	wall.queue_free()


func cave_breach() -> void:
	director.wave = director.BOSS_EVERY
	director._begin_island("caves")
	director._begin_level()
	for i in 8:
		await physics_frame
	var floor_root: Node3D = director.stage.get_node("Dressing/CaveChamber/Room/WalkableFloor")
	var supplies := {}
	var seal: Body
	for body: Body in ledger._live.values():
		supplies[body.kind] = true
		var at := body.global_position
		var space := body.get_world_3d().direct_space_state
		var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.4, at - Vector3.UP * 0.4, 1)
		var ground := space.intersect_ray(ray)
		check(not ground.is_empty() and ground.collider.get_parent() == floor_root \
			and absf(ground.position.y - at.y) < 0.02, "a Hollow relic stands on the actual floor chunk")
		if body.kind == "breach_seal":
			seal = body
	check(director.boss_level and supplies.size() == 5,
		"the Hollow boss floor fields the five supplies on its uneven ground")
	if seal == null:
		return
	var old: Array = director.live_mobs()
	var origin := seal.global_position
	seal.receive_relic_hit(1e4, actor.slot)
	var count := 0
	for mob in director.live_mobs():
		if old.has(mob):
			continue
		count += 1
		var foot: Vector3 = mob.global_position
		var ray := PhysicsRayQueryParameters3D.create(foot + Vector3.UP * 1.5, foot - Vector3.UP * 2.0, 1)
		var under := floor_root.get_world_3d().direct_space_state.intersect_ray(ray)
		check(not under.is_empty() and under.collider.get_parent() == floor_root \
			and foot.distance_squared_to(origin) > 9.0,
			"the elite is on genuine cave ground away from the broken seal")
	check(count > 0 and count <= 3, "a Hollow rupture can legally field a bounded boss escort")


func rich_ground() -> void:
	# The dealt floor is fixed. A purchase changes the *next* floor's
	# number of breakables without moving the existing fixtures or exits.
	var count_before: int = ledger._live.size()
	var player = director.player_for(game.bodies[0])
	if not is_instance_valid(player):
		check(false, "a seated soul owns the density purchase")
		return
	var granted: Dictionary = player.take_mod("rich_ground")
	check(granted.get("ok", false) and count_before == ledger._live.size(), "a purchase does not regenerate live relics")
	for count in 4: player.take_mod("rich_ground")
	director.wave = 2
	director._begin_island("arena")
	director._begin_level()
	# Survey the baseline with exactly the same registered static/actor state.
	# The actual floor still mounts the upgraded result on its scheduled beat.
	ledger.set_physics_process(false)
	for i in 3: await physics_frame
	var survey = Posts._survey(director)
	var base: Array = survey.layout(0)
	var rich := Posts.plan(director)
	check(rich.size() == base.size() + 10 and rich.slice(0, base.size()) == base,
		"five stacks add ten safe sites without rerolling the ordinary supply (%d -> %d)" % [base.size(), rich.size()])
	ledger._physics_process(1.0 / 60.0)
	check(ledger._live.size() == rich.size(), "the authoritative floor really mounts every earned breakable")
	var kinds := {}
	for i in range(base.size(), rich.size()):
		var item = ledger._live[i+1]
		kinds[item.kind] = true
		check(item.global_position.is_equal_approx(rich[i].at) and director.stage.contains(item.global_position), "the bonus prop stands on surveyed island ground")
		for j in range(i):
			check(item.global_position.distance_to(rich[j].at) >= Posts.WALK_GAP - 0.02, "the bonus site leaves walking room")
	check(kinds.size() == Posts.KINDS.size(), "a rich floor grows a mix of all five kinds")
