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
const Art = preload("res://scripts/roguelite/breakable_art.gd")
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
			check(body._model.multimesh.use_colors, "the intact ink preserves the mesh's vertex pigment")
	check(kinds.has_all(Posts.KINDS) and not director.live_mobs().is_empty(),
		"ordinary relics are reachable on the live first floor")
	check(ledger._live.values().filter(func(body): return body.kind in Posts.WELL_KINDS).size() <= 1,
		"the opening floor has at most one healing or stamina well")
	if kinds.has_all(Posts.KINDS):
		var wells := font_fixtures()
		actor = game.bodies[0]
		if "--relic-break-frames" in OS.get_cmdline_user_args():
			await benchmark_breaks()
			finish()
			return
		await occlusion(kinds.powder_keg.global_position + Vector3.UP * 25.0)
		cache(kinds.guild_cache)
		single_blast(kinds.powder_keg.global_position + Vector3.UP * 20.0)
		if wells.size() == 2:
			fonts(wells.life_font, wells.wind_font)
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
		var silent := 0
		for body in ledger._live.values():
			if body.kind == "breach_seal":
				silent += 1
				var direction := Vector3(0, -0.4, -1).normalized()
				var arrow := Arrow.new()
				arrow.source_id = actor.slot
				game.add_child(arrow)
				arrow.launch(body.get_aim_position() - direction * 2.4, direction, 32.0, 500.0, [])
				var started := Time.get_ticks_usec()
				arrow._fly(0.1)
				print("FIELD_RELIC_SPENT_SEAL_CONTACT_US=", Time.get_ticks_usec() - started)
				check(not body.alive and not arrow.flying, "a shaft really broke the cleared seal")
		check(silent > 0 and director.live_mobs().is_empty() and director.gold() == purse,
			"a spent rift cannot buy another fight or a payout")
		await cave_breach()
	await rich_ground()
	await market_fountains()
	finish()


func finish() -> void:
	director._close_run()
	for suffix in ["player.json", "band.json", "meta.json"]:
		if FileAccess.file_exists(PREFIX + suffix):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(PREFIX + suffix))
	print("FIELD_RELICS_REGRESSION failures=", failures)
	quit(1 if failures else 0)


func cache(body: Body) -> void:
	var pool := ledger._root
	var handles := pool.find_children("*", "MultiMeshInstance3D", true, false).size()
	var living: int = director.live_mobs().size()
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
	var started := Time.get_ticks_usec()
	bolt._fly(0.1)
	print("FIELD_RELIC_CACHE_CONTACT_US=", Time.get_ticks_usec() - started)
	check(not body.alive and body.collision_layer == 0, "a point spell breaks the collider immediately")
	body.receive_relic_hit(100, actor.slot)  # second contact in the same physics beat
	check(director.gold() == purse + Effects.CACHE_GOLD and director.total_kills == kills,
		"one real shared purse booking, not a hostile reward")
	var burst := pool.slots[0]
	check(director.live_mobs().size() == living and burst.visible and burst.age == 0.0,
		"the coffer shows one shatter, never an encounter")
	check(pool.slots.size() <= Art.BURST_LIMIT and burst.draws[0].multimesh.instance_count == 24
		and burst.draws[1].multimesh.instance_count == 6 and burst.draws[2].multimesh == null
		and pool.find_children("*", "MultiMeshInstance3D", true, false).size() == handles,
		"one real bolt uses pre-existing handles for the mint and broken plate")
	check(burst.draws[0].multimesh.use_colors and burst.draws[1].multimesh.use_colors,
		"compatibility shatters supply colour alongside the flight's instance data")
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
	var prepared := guest._root.slots[0]
	var started := Time.get_ticks_usec()
	guest.apply_event(terminal)
	print("FIELD_RELIC_CACHE_REPLICA_US=", Time.get_ticks_usec() - started)
	check(prepared.visible and prepared.draws[0].multimesh == ledger._root.slots[0].draws[0].multimesh,
		"the live terminal draws already mounted shared geometry on its own replica clock")
	prepared._process(Art.LIFETIME)
	guest.apply_event(terminal)
	guest.apply_event(spawn)
	check(guest._live.is_empty() and not prepared.visible and not prepared.is_processing(),
		"even after the burst expires, retries cannot resurrect it or the prop")
	guest.clear_floor()
	replica._floor_serial += 1
	guest.apply_event(spawn)
	check(guest._live.is_empty(), "a previous field cannot repopulate the next")
	guest.apply_event(terminal.merged({"field": replica._floor_serial}, true))
	check(guest._root == null and guest._spent.has(terminal.id),
		"an unseen terminal records its receipt without touching any presentation")
	# More simultaneous terminals than visual slots: spend *every* serial,
	# play the admitted bursts and never allocate a ninth set of draw handles.
	for i in Art.BURST_LIMIT + 2:
		var stamp := {"field": replica._floor_serial, "id": 100 + i}
		guest.apply_event(spawn.merged(stamp, true))
		guest.apply_event(terminal.merged(stamp, true))
	check(guest._root.slots.size() == Art.BURST_LIMIT and guest._live.is_empty()
		and guest._root.slots.all(func(slot): return slot.visible), "saturation limits art, not receipts")
	replica.stage.queue_free()
	replica.free()


## Real-display replay: the intact target is on camera before a pre-launched
## shaft sweeps it. Frame intervals include draw and the subsequent 20 frames,
## not just the script timer. No damage, spawns or effects are mocked out.
func benchmark_breaks() -> void:
	if DisplayServer.get_name() == "headless":
		check(false, "--relic-break-frames needs a rendered viewport")
		return
	var camera := Camera3D.new()
	game.add_child(camera)
	camera.make_current()
	for kind: String in ["life_font", "guild_cache", "breach_seal"]:
		if kind == "breach_seal":
			director.admin_kill_all()
			director.tick(0.016)
			check(director.level_cleared, "time the silent seal, not elite construction")
		var timed := 0
		for id in ledger._live.keys():
			var target: Body = ledger._live.get(id)
			if target == null or target.kind != kind:
				continue
			var at := target.get_aim_position()
			camera.global_position = at + Vector3(0.0, 1.35, 4.4)
			camera.look_at(at)
			var shaft := Arrow.new()
			shaft.source_id = actor.slot
			game.add_child(shaft)
			var direction := Vector3(0, -0.4, -1).normalized()
			shaft.launch(at - direction * 2.4, direction, 32.0, 500.0, [])
			shaft.set_physics_process(false)
			for i in 10: await RenderingServer.frame_post_draw
			var samples := PackedInt64Array()
			var previous := Time.get_ticks_usec()
			var contact := 0
			for frame in 26:
				if frame == 5:
					var start := Time.get_ticks_usec()
					shaft._fly(0.1)
					contact = Time.get_ticks_usec() - start
					check(is_instance_valid(target) and not target.alive and not shaft.flying, "shaft hit " + kind)
				await RenderingServer.frame_post_draw
				var now := Time.get_ticks_usec()
				samples.append(now - previous)
				previous = now
			print("RELIC_FRAME_US kind=", kind, " id=", id, " contact=", contact, " kill_index=5 frames=", samples)
			shaft.queue_free()
			timed += 1
		check(timed > 0, "timed a live " + kind)
	camera.queue_free()


## Exercise both pulse consumers independently of the optional floor roll.
func font_fixtures() -> Dictionary:
	var out := {}
	var survey := Posts._survey(director)
	survey.sample_ground(Posts.GRID)
	var serial: int = ledger._live.keys().max() + 1
	for kind: String in Posts.WELL_KINDS:
		var at := survey.next_site()
		check(at.is_finite(), "the pulse fixture has a safe post")
		if not at.is_finite(): break
		survey.add(kind, at)
		var body := ledger._mount(serial, kind, at)
		body.struck.connect(ledger._on_hit)
		out[kind] = body
		serial += 1
	return out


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


## Isolate a single explosion from the seeded chain, using real recipients
## and no intervening tick (no regen, AI movement or collateral hits).
func single_blast(at: Vector3) -> void:
	var mob := Director.BloodSpawn.new()
	mob.configure({"form": 0}, 5.0, 1.0, 1.0)
	director.stage.add_child(mob)
	director._mobs.append(mob)
	var player_at: Vector3 = actor.global_position
	var player_hp: float = actor.health
	mob.global_position = at + Vector3.RIGHT
	mob.health = 100.0
	actor.global_position = at + Vector3.LEFT
	actor.health = actor.max_health
	Effects._detonate(director, at, actor.slot)
	check(is_equal_approx(mob.health, 65.0), "one keg deals 35 base damage to an enemy")
	check(is_equal_approx(actor.max_health - actor.health, 16.0 * (1.0 - actor.rig.damage_reduction(false))),
		"one keg deals 16 to the party before armor")
	director._mobs.erase(mob)
	mob.free()
	actor.global_position = player_at
	actor.health = player_hp


func blast(keg: Body) -> void:
	var standing: Array = ledger._live.values().filter(func(item): return item.kind == "powder_keg")
	var at := keg.global_position
	actor.global_position = at + Vector3.RIGHT * 1.5
	actor.health = actor.max_health
	var mob = director.live_mobs()[0]
	mob.global_position = at + Vector3.FORWARD * 1.6
	mob.health = 300.0
	var victims: Array = director.live_mobs().slice(1, 3)
	check(victims.size() == 2, "two real casualties for the chained payout")
	var payout := [0]
	for i in victims.size():
		var victim = victims[i]
		victim.global_position = at + Vector3.BACK * 1.5 + Vector3.RIGHT * (i * 0.9)
		victim.health = 1.0
	# Count every actual casualty, including one already near the paired keg.
	var foes: Array = director.live_mobs()
	var note_defeat := func(unit, value):
		if unit is Director.BloodSpawn:
			payout[0] += int(value > 0 and unit.state != "BURST")
		else:
			payout[0] += ceili(maxf(1.0, value) * 0.5)
	for foe in foes: foe.defeated.connect(note_defeat)
	var purse: int = director.gold()
	var saves := [0]
	var note := func(): saves[0] += 1
	var state := root.get_node("PlayerState")
	state.connect(&"changed", note)
	keg.receive_relic_hit(1000, actor.slot)
	state.disconnect(&"changed", note)
	for foe in foes: foe.defeated.disconnect(note_defeat)
	check(payout[0] > 0 and not victims.any(func(v): return v.alive) and saves[0] == 1
		and director.gold() == purse + payout[0], "multiple real deaths settle the entire purse once")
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
	var floors: Array[StaticBody3D] = director.stage.floor_bodies()
	var supplies := {}
	var seal: Body
	for body: Body in ledger._live.values():
		supplies[body.kind] = true
		var at := body.global_position
		var space := body.get_world_3d().direct_space_state
		var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.4, at - Vector3.UP * 0.4, 1)
		var ground := space.intersect_ray(ray)
		check(not ground.is_empty() and floors.has(ground.collider) \
			and absf(ground.position.y - at.y) < 0.02, "a Hollow relic stands on the actual floor mesh")
		if body.kind == "breach_seal":
			seal = body
	check(director.boss_level and supplies.has_all(Posts.KINDS),
		"the Hollow boss floor fields ordinary relics on its uneven ground")
	check(ledger._live.values().filter(func(body): return body.kind in Posts.WELL_KINDS).size() <= 1,
		"boss floors also have at most one well")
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
		var under: Dictionary = director.stage.get_world_3d().direct_space_state.intersect_ray(ray)
		check(not under.is_empty() and floors.has(under.collider) \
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
	for count in 9: player.take_mod("rich_ground")
	director.wave = 2
	director._begin_island("arena")
	director._begin_level()
	# Survey the baseline with exactly the same registered static/actor state.
	# The actual floor still mounts the upgraded result on its scheduled beat.
	ledger.set_physics_process(false)
	for i in 3: await physics_frame
	var survey = Posts._survey(director)
	var base: Array = survey.layout(0)
	var rich := Posts._survey(director).layout(Posts.bonus_posts(director))
	check(rich.size() == base.size() + 10 and rich.slice(0, base.size()) == base,
		"ten stacks add ten safe sites without rerolling the ordinary supply (%d -> %d)" % [base.size(), rich.size()])
	well_chances()
	ledger._physics_process(1.0 / 60.0)
	check(ledger._live.size() == rich.size(), "the authoritative floor really mounts every earned breakable")
	var kinds := {}
	for i in range(base.size(), rich.size()):
		var item = ledger._live[i+1]
		kinds[item.kind] = true
		check(item.global_position.is_equal_approx(rich[i].at) and director.stage.contains(item.global_position), "the bonus prop stands on surveyed island ground")
		for j in range(i):
			check(item.global_position.distance_to(rich[j].at) >= Posts.WALK_GAP - 0.02, "the bonus site leaves walking room")
	check(kinds.size() == Posts.KINDS.size(), "a rich floor grows a mix of ordinary relics, not extra wells")
	await blocked_breach()


func well_chances() -> void:
	var original_seed: int = director.run_seed
	var outcomes := {"none": 0, "life_font": 0, "wind_font": 0}
	for sample in 128:
		director.run_seed = 1000 + sample
		var base := Posts._survey(director).layout(0)
		var rich := Posts._survey(director).layout(Posts.MAX_BONUS_POSTS)
		var wells := base.filter(func(post): return post.kind in Posts.WELL_KINDS)
		var extra_wells := rich.filter(func(post): return post.kind in Posts.WELL_KINDS)
		check(wells.size() <= 1 and wells == extra_wells,
			"a seeded floor rolls at most one well, unchanged by Rich Ground")
		outcomes["none" if wells.is_empty() else wells[0].kind] += 1
	director.run_seed = original_seed
	check(outcomes.none > 0 and outcomes.life_font > 0 and outcomes.wind_font > 0,
		"seeded floors cover no well, healing well and stamina well")
	var frequency := float(outcomes.life_font + outcomes.wind_font) / 128.0
	check(frequency > 0.15 and frequency < 0.35, "well frequency stays near one floor in four: %s" % outcomes)


## Use every real market layout with Rich Ground capped by the preceding test.
func market_fountains() -> void:
	for level in [3, 6, 9, 13, 16, 19, 23, 26, 29]:
		check(director.admin_goto_level(level).ok, "reach trading floor %d" % level)
		for frame in 5: await physics_frame
		if level in [9, 19, 29]:
			check(ledger._live.is_empty(), "full shop %d has no market fountains" % level)
			continue
		var fonts := ledger._live.values()
		check(fonts.size() in [1, 2, 3, 4] and fonts.all(func(item): return item.kind == "life_font"),
			"market %d has only one to four healing fountains, even with Rich Ground" % level)
		if fonts.is_empty(): continue
		var counts := {}
		for sample in 32:
			var survey := Posts._survey(director)
			survey.rng.seed = 1000 + sample
			var sites := survey.layout(Posts.MAX_BONUS_POSTS)
			counts[sites.size()] = true
			for i in sites.size():
				check(sites[i].kind == "life_font" and director.stage.contains(sites[i].at), "fountains stand on market ground")
				for j in i:
					check(sites[i].at.distance_to(sites[j].at) >= Posts.WALK_GAP - 0.02, "market fountains leave walking room")
		check(counts.size() == 4 and counts.has_all([1, 2, 3, 4]), "market %d can roll every fountain count" % level)
		var fountain: Body = fonts[0]
		actor.global_position = fountain.global_position + Vector3.RIGHT * 1.3
		actor.health = 10.0
		fountain.receive_relic_hit(1.0, actor.slot)
		check(fountain.alive and actor.health == 10.0, "a damaged market fountain waits for the breaking hit")
		fountain.receive_relic_hit(100.0, actor.slot)
		fountain.receive_relic_hit(100.0, actor.slot)
		check(not fountain.alive and actor.health == 10.0 + Effects.LIFE_HEAL and ledger._live.size() == fonts.size() - 1,
			"breaking a market fountain heals once without an active wave")


func blocked_breach() -> void:
	# The other silent seal: live encounter, but no safe elite footprint. A
	# real layer-2 blocker covers the pit (and cannot fake a layer-1 floor).
	var blocker := StaticBody3D.new()
	blocker.collision_layer = 2
	blocker.collision_mask = 0
	var shape := BoxShape3D.new()
	shape.size = Vector3(300, 12, 300)
	var hull := CollisionShape3D.new()
	hull.shape = shape
	blocker.add_child(hull)
	director.stage.add_child(blocker)
	blocker.global_position = director.stage.middle()
	await physics_frame
	await physics_frame
	var before: int = director.live_mobs().size()
	var count := 0
	for seal in ledger._live.values():
		if seal.kind != "breach_seal": continue
		var started := Time.get_ticks_usec()
		seal.receive_relic_hit(1e4, actor.slot)
		print("FIELD_RELIC_BLOCKED_SEAL_US=", Time.get_ticks_usec() - started)
		seal.receive_relic_hit(1e4, actor.slot)
		check(not seal.alive and seal.version == 1, "a failed placement still spends exactly one seal")
		count += 1
	check(count >= 2 and director.wave_active and director.live_mobs().size() == before,
		"repeated blocked ruptures do not create illegal elites or clear the floor")
	blocker.queue_free()
