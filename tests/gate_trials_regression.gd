extends SceneTree
## Play the rolled prices against real run constructors. The same seed and
## ordinary roster make an extra elite distinguishable from a replacement.
const Director = preload("res://scripts/roguelite/run_director.gd")
const Trials = preload("res://scripts/roguelite/gate_trials.gd")
const Blasts = preload("res://scripts/roguelite/trial_blasts.gd")
var failures := 0
var run: Director
var hero: WarbandBody
var prices := {}


func _initialize() -> void:
	play.call_deferred()


func check(ok: bool, text: String) -> void:
	if not ok:
		failures += 1
		push_error("GATE_TRIALS: " + text)


func play() -> void:
	for service in ["PlayerState", "Warband", "Roguelite"]:
		root.get_node(service).save_path = "user://gate_trials_%s.save" % service
	root.get_node("PlayerState").reset(false)
	root.get_node("Warband").reset_state()
	root.get_node("Roguelite").reset(false)
	root.get_node("GameFlow").active = false
	root.get_node("GameFlow").world_start = "town"
	var game = load("res://scenes/warband_world.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	run = game.roguelite
	seed(51423)
	check(run.start_run().ok, "the party can enter the wood")
	hero = game.controller.active_body()
	await physics_frame
	for biome in ["wilderness", "caves", "sanctuary", "arena"]:
		check_pool(biome)
	check_floor_effects()
	check_return()
	check_blasts()
	check_party_scaling()
	run._close_run()
	game.queue_free()
	await process_frame
	await root.get_node("Audio").finish_playback()
	print("GATE_TRIALS_REGRESSION failures=", failures)
	quit(1 if failures else 0)


func check_pool(biome: String) -> void:
	var dice := RandomNumberGenerator.new()
	dice.seed = 912431
	var seen := {}
	var level := 22 if biome == "sanctuary" else 12 if biome == "caves" else 2
	for _sample in 512:
		var price := Trials.roll(dice, biome)
		seen[price.id] = price
	check(seen.size() == 20, "%s: exactly twenty reachable prices" % biome)
	check(seen.has("bat") == (biome == "caves"), "only Cave gates offer an elite bat")
	if biome == "wilderness": prices = seen
	var base := roster(level, biome, {})
	var champion_count := 0
	for price: Dictionary in seen.values():
		if not price.has("champion") and price.id != "twins": continue
		var wave := roster(level, biome, price)
		var extra := 2 if price.id == "twins" else 1
		check(wave.size() == base.size() + extra and wave.slice(0, base.size()) == base,
			price.label + " adds to the ordinary fight, never pays for itself from the wave")
		for newcomer in wave.slice(base.size()):
			check(newcomer.elite and (biome != "arena" or newcomer.kind == "clone"), "real ranked addition in " + biome)
			check(biome == "caves" or newcomer.get("species") != "screech_bat", "no extra bats outside the Cave")
		if price.has("champion"):
			champion_count += 1
			if price.id == "bat":
				check(wave.back().kind == "flying" and wave.back().species == "screech_bat", "the extra elite really flies")
			if price.id == "archer":
				check(wave.back().has("spell"), "the named archer has a committed rite")
	check(champion_count == 4, "four local champions in " + biome)


func roster(level: int, biome: String, params: Dictionary) -> Array[Dictionary]:
	var dice := RandomNumberGenerator.new()
	var rites := RandomNumberGenerator.new()
	dice.seed = 6021
	rites.seed = 9243
	return run._roll_wave(level, biome, 32.0, params, dice, rites)


func enter(id: String) -> void:
	run.wave = 3
	run.active_contract = run._starter_contract()
	if not id.is_empty():
		run.active_contract.trial = "double"
		run.active_contract.trial_params = prices[id]
		run.active_contract.chest.mult = 2
	run._rng.seed = 1587
	run._begin_level()


func blood():
	run._spawn_spec({"kind": "blood_spawn", "form": 1, "seed": 87}, run.stage.middle())
	return run._mobs.back()


func check_floor_effects() -> void:
	enter("")
	var budget := run.wave_budget()
	var cap := run._depth_cap()
	var brood := run._brood.total
	var base = blood()
	var life: float = base.max_health
	var damage: float = base._damage
	var speed: float = base._speed
	var elite: float = run._mobs[0].max_health
	enter("swarm")
	check(is_equal_approx(run.wave_budget(), budget * 1.5) and run._depth_cap() == cap + 6, "Swarm still buys the larger wave and cap")
	enter("tide")
	check(run._brood.total == brood * 1.5, "the tide hatches half again as many bodies")
	enter("volatile")
	check(blood().volatile_body, "even an ordinary nest arrival can burst")
	enter("hunters")
	var hunter = blood()
	check(hunter.fast and hunter._speed > speed, "the slow form joins the fast pack")
	enter("runt")
	check(run._mobs.back().mob_id == "hollow_runt" and run._mobs.back().has_node(Director.CorpseHold.RANK_TAG), "the Forest gate adds an elite runt")
	enter("giants")
	check(is_equal_approx(run._mobs[0].max_health, elite * 2.0) and is_equal_approx(blood().max_health, life), "only ranked pools double")
	for row in [["life", 1.5, 1.0, 1.0], ["damage", 1.0, 1.5, 1.0], ["speed", 1.0, 1.0, 1.5],
			["glass", 0.7, 2.0, 1.0], ["juggernauts", 2.0, 1.0, 0.75], ["frenzy", 1.0, 1.3, 1.3], ["", 1.0, 1.0, 1.0]]:
		enter(row[0])
		var mob = blood()
		check(is_equal_approx(mob.health, life * row[1]) and is_equal_approx(mob._damage, damage * row[2])
			and is_equal_approx(mob._speed, speed * row[3]) and is_equal_approx(run.wave_budget(), budget),
			"independent stats and no Swarm surcharge: " + str(row[0]))
	enter("regen")
	var wounded = blood()
	wounded.health *= 0.99
	run._tick_trial(1.0)
	check(is_equal_approx(wounded.health, life), "regeneration does not overheal")


func check_party_scaling() -> void:
	for level in range(1, Director.FINAL_LEVEL + 1):
		var index := int((level - 1) / Director.LEVELS_PER_ISLAND)
		var step := level - index * Director.LEVELS_PER_ISLAND
		var normal := Director.LEVEL_BUDGET * pow(Director.ISLAND_GROWTH, index) * pow(Director.WAVE_GROWTH, step - 1)
		var boss := Director.BOSS_COST if index == 0 and step == Director.BOSS_EVERY else 0.0
		var share := (Director.OPENING_SPAWN_SCALE if level < Director.LIGHT_FOREST_START else 1.0) * Director.ENEMY_COUNT_SCALE
		check(is_equal_approx(run._budget_at(index, step, 1.0) - boss, (normal - boss) * share),
			"level %d scales the population without removing its boss" % level)
	enter("")
	var budget := run.wave_budget()
	var arrivals := run._brood.total
	var escort := run._budget_at(0, Director.BOSS_EVERY, 1.0) - Director.BOSS_COST
	var cave := run._budget_at(1, Director.BOSS_EVERY, 1.0)
	var solo = blood()
	var life: float = solo.max_health
	var damage: float = solo._damage
	var occupied := [run.world.controller.player_for_peer(1)]
	for row in [[2, 1.5, 1.25], [3, 2.0, 1.5]]:
		var peer := int(row[0])
		var id := int(run.world.warband.enlist_player("Guest %d" % peer, occupied))
		occupied.append(id)
		run.world.spawn_peer(peer, id)
		run.peer_field_ready(peer)
		enter("")
		var mob = blood()
		var expected_arrivals := roundi(24.0 * run._floor_population(run.level) * float(row[1]))
		check(is_equal_approx(run.wave_budget(), budget * row[1]) and run._brood.total == expected_arrivals,
			"both enemy groups scale from solo for %d players" % peer)
		check(is_equal_approx(run._budget_at(0, Director.BOSS_EVERY, 1.0) - Director.BOSS_COST, escort * row[1])
			and is_equal_approx(run._budget_at(1, Director.BOSS_EVERY, 1.0), cave * row[1]),
			"party scaling applies to the reduced Forest escort and the full Cave budget")
		check(is_equal_approx(mob.max_health, life * row[1]) and is_equal_approx(mob._damage, damage * row[2]),
			"monster health and damage scale independently for %d players" % peer)
	enter("damage")
	check(is_equal_approx(blood()._damage, damage * 1.5 * 1.5), "the damage gate multiplies co-op damage once")


func check_return() -> void:
	enter("respawn")
	var saved_level := run.level
	run.level = 5
	run.queue_clear()
	run._free_mobs()
	var at: Vector3 = run.stage.middle()
	run._spawn_spec({"kind": "watcher", "species": "hollow_runt", "elite": true}, at)
	var first = run._mobs.front()
	first.take_damage(1.0e7, 1)
	run._on_enemy_defeated(first, 40)
	check(run._queue.size() == 1, "even a repeated death receipt owes just one return")
	run.tick(6.0)
	check(run.wave_active and run.live_mobs().size() == 1, "the last kill cannot pay the floor before the return")
	if run.live_mobs().size() == 1:
		var second = run.live_mobs().front()
		check(second != first and second.has_node(Director.CorpseHold.RANK_TAG), "fresh foe, same elite rank")
		second.take_damage(1.0e7, 1)
		run.tick(0.01)
		check(run.level_cleared and run._owed_chests.size() == 1, "no infinite resurrections; one personal chest on milestone floor 5")
	run.level = saved_level


func check_blasts() -> void:
	enter("rain")
	var hp: float = hero.health
	run._tick_trial(3.5)
	var live := run._blasts.pending()
	check(live.size() == 1 and live[0].rain, "one visible skyfall warning for one standing player")
	if live.is_empty(): return
	run._blasts.step(1.0, [hero])
	var wire := run._blast_event(run._blasts.pending().front())
	var guest := Director.new()
	guest._client = true
	guest.stage = run.stage
	guest.run_active = true
	guest.wave_active = true
	guest.run_seed = run.run_seed
	guest._floor_serial = run._floor_serial + 1
	guest.apply_event(wire)
	check(not guest._blasts.active(), "a late warning cannot cross a gate")
	guest._floor_serial = run._floor_serial
	guest.apply_event(wire)
	check(guest._blasts.active() and guest._blasts.pending().front().left < Blasts.RAIN_FUSE, "a join resumes the remaining fuse")
	guest.tick(1.0)
	check(not guest._blasts.active() and hero.health == hp, "a replica presents the explosion without damage; no early host hit")
	guest.free()
	run._blasts.step(1.0, [hero])
	check(hero.health < hp, "skyfall deals damage at expiry")
	hp = hero.health
	run._blasts.step(2.0, [hero])
	check(hero.health == hp, "spent blast cannot hit twice")
	enter("rupture")
	var where := hero.global_position
	run._spawn_spec({"kind": "watcher", "species": "hollow_runt"}, where)
	run._mobs.back().take_damage(1.0e7, 1)
	check(run._blasts.active(), "a fallen foe lights a fuse")
	hero.global_position += Vector3.RIGHT * 4.0
	run._blasts.step(2.0, [hero])
	check(hero.health == hp, "leaving the marked spot dodges the blast")
	hero.global_position = where
	run._warn_blast(where, false)
	run._clear_wave()
	run._blasts.step(3.0, [hero])
	check(not run._blasts.active() and hero.health == hp, "clear cancels outstanding hits")
