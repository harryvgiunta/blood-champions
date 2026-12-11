extends SceneTree
## The real host receipts, the world's G route, a distant guest with a high ENet ID, and
## a guest receiving duplicate/old reliable prop receipts. No simulated payout.

const Card = preload("res://scripts/roguelite/fortune_pickup.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const Director = preload("res://scripts/roguelite/run_director.gd")
const Player = preload("res://scripts/roguelite/run_player.gd")
const Procs = preload("res://scripts/roguelite/proc_engine.gd")
const Arrow = preload("res://scripts/arrow.gd")
const PREFIX := "user://fortune_pickup_test_"
const GUEST := 1234567890
var game
var d: Director
var hero
var ally
var failures := 0


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
		push_error("FORTUNE_PICKUP_FAIL  " + detail)


func run() -> void:
	var band = root.get_node("Warband")
	var state = root.get_node("PlayerState")
	var meta = root.get_node("Roguelite")
	state.save_path = PREFIX + "state.json"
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
	d = game.roguelite
	seed(0x57265)
	check(d.start_run().get("ok", false), "opening encounter")
	for i in 8:
		await physics_frame
	hero = d.players.get(d.local_peer())
	var guest_id := int(band.enlist_player("Gwen", [game.controller.player_for_peer(1)]))
	game.spawn_peer(GUEST, guest_id)
	d.peer_field_ready(GUEST)
	ally = d.run_of_player(guest_id)
	check(is_instance_valid(hero) and is_instance_valid(ally) and hero != ally, "two distinct live owners")
	if is_instance_valid(hero) and is_instance_valid(ally) and hero != ally:
		check_projectile()
		check_chain()
		check_kills()
		check_exhausted()
	d._close_run()
	check(cards().is_empty(), "no personal prop beyond the run")
	game.queue_free()
	await process_frame
	await root.get_node("Audio").finish_playback()
	for suffix in ["state.json", "band.json", "meta.json"]:
		if FileAccess.file_exists(PREFIX + suffix):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(PREFIX + suffix))
	print("FORTUNE_PICKUP_REGRESSION failures=", failures)
	quit(1 if failures else 0)


func cards() -> Array:
	return d._props.filter(func(prop): return prop is Card)


## Search PCG states, not deaths. Return the state just AFTER the requested
## rolls so the test can distinguish one roll from two even when both miss.
func set_rolls(lo: float, hi: float, count := 1) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7471
	var matched := 0
	var start := rng.state
	for i in 200000:
		var value := rng.randf()
		if value >= lo and value < hi:
			matched += 1
			if matched == count:
				d._fortune_rng.state = start
				return rng.state
		else:
			matched = 0
			start = rng.state
	check(false, "could not prepare roll interval")
	return -1


func check_projectile() -> void:
	var stamp := d._fortune_rng.state
	d.roll_relic_fortune(hero.body.slot, hero.body.global_position)
	check(stamp == d._fortune_rng.state, "no RNG for zero chance")
	check(hero.take_mod("salvagers_luck").ok, "salvage stack")
	d.roll_relic_fortune(-1, hero.body.global_position)
	check(stamp == d._fortune_rng.state, "no RNG for absent breaker")
	var fonts: Array = d.field_relics._live.values().filter(func(body): return body.kind == "guild_cache")
	check(not fonts.is_empty(), "fixture reached its real survey post")
	if fonts.is_empty(): return
	var font = fonts[0]
	var at: Vector3 = font.get_aim_position()
	var dir := Vector3(0, -0.4, -1).normalized()
	var arrow := Arrow.new()
	arrow.source_id = hero.body.slot
	game.add_child(arrow)
	var after := set_rolls(0.049, 0.05)
	var gold := d.gold()
	arrow.launch(at - dir * 2.4, dir, 32.0, 500.0, [])
	arrow._fly(0.1)
	check(not arrow.flying and not font.alive, "the projectile, not the replay, spent the relic")
	font.receive_relic_hit(500, hero.body.slot)
	check(not font.alive and cards().size() == 1 and d._fortune_rng.state == after,
		"one real shaft terminal, roll once at the 5% boundary")
	if cards().size() != 1: return
	var card: Card = cards()[0]
	var serial := int(card.get_meta("serial"))
	var before: int = hero.engine.total_stacks()
	var other: int = ally.engine.total_stacks()
	ally.body.global_position = card.global_position
	card.take(ally.body, ally.peer_id)
	card.take(ally.body, hero.peer_id)
	hero.body.global_position = card.global_position + Vector3.RIGHT * 8
	card.take(hero.body, hero.peer_id)
	check(d.prop_for_serial(serial) == card and hero.engine.total_stacks() == before,
		"different owner, false body and out-of-reach owner refused")
	hero.body.global_position = card.global_position
	var eye := root.get_camera_3d()
	var previous := eye.global_transform
	var seal := card.global_position + Vector3.UP * 0.55
	eye.look_at_from_position(seal + Vector3.BACK * 1.6, seal)
	game._update_prompt()
	var detail := card.get_node("FocusDetail") as Node3D
	check(detail.is_visible_in_tree() and game.prompt_text().contains("FORTUNE"),
		"the local focus shows the same sealed reward G can open")
	hero.body.global_position += Vector3.RIGHT * 8.0
	game._update_prompt()
	check(not detail.is_visible_in_tree(), "leaving reach clears the seal's detail")
	hero.body.global_position = card.global_position
	game._update_prompt()
	var use := {"t": "fortune_use", "serial": serial, "seed": d.run_seed, "field": d._floor_serial - 1}
	d.handle_request(hero.peer_id, use)
	check(d.prop_for_serial(serial) == card, "previous field cannot collect this serial")
	mirror_collection(card)
	check(not detail.is_visible_in_tree(), "consuming hides the item and its detail immediately")
	eye.global_transform = previous
	use.field = d._floor_serial
	d.handle_request(hero.peer_id, use)
	check(hero.engine.total_stacks() == before + 1 and ally.engine.total_stacks() == other
		and d.prop_for_serial(serial) == null and d._owed_chests.is_empty() and cards().is_empty()
		and d.gold() == gold + d.field_relics.Effects.CACHE_GOLD,
		"G assigns exactly one upgrade without extra money beyond the broken coffer, debt, leftovers or replay")


func mirror_collection(card: Card) -> void:
	var guest := Director.new()
	guest._client = true
	guest.run_active = true
	guest.run_seed = d.run_seed
	guest._floor_serial = d._floor_serial
	guest.stage = Node3D.new()
	root.add_child(guest.stage)
	var runner := Player.new()
	runner.peer_id = hero.peer_id
	runner.player_id = hero.player_id
	runner.engine = Procs.new(0, hero.peer_id)
	guest.players[hero.peer_id] = runner
	var serial := int(card.get_meta("serial"))
	var spawn := {"t": "prop", "serial": serial, "kind": Card.KIND,
		"at": card.global_position, "payload": card.get_meta("payload")}
	guest.apply_event(spawn)
	guest.apply_event(spawn)
	check(guest._props.size() == 1 and runner.engine.total_stacks() == 0, "late sync is a drawing, not a grant")
	var mirrored := guest.prop_for_serial(serial)
	if mirrored != null:
		check(not (mirrored.get_node("FocusDetail") as Node3D).is_visible_in_tree(),
			"a replay spawns the seal, never a different peer's focused plaque")
	var before := d._inventory_event(hero)
	guest.apply_event(before)
	game._try_interact()
	var settled := d._inventory_event(hero)
	guest.apply_event(settled)
	guest.apply_event(settled)
	check(runner.engine.stacks == hero.engine.stacks and runner.engine.stacks != before.inventory.upgrades.stacks,
		"the guest receives the host's resulting inventory, including the collected stack")
	var end := {"t": "fortune_end", "serial": serial, "seed": d.run_seed, "field": d._floor_serial}
	guest.apply_event(end)
	guest.apply_event(end)
	guest.apply_event(spawn)
	check(guest._props.is_empty() and runner.engine.stacks == settled.inventory.upgrades.stacks,
		"replayed terminal and constructor cannot grant a second stack or revive a spent card")
	guest._clear_stage_props()
	guest._floor_serial += 1
	guest.apply_event(spawn)
	guest.apply_event(end)
	guest.apply_event(before)
	check(guest._props.is_empty() and runner.engine.stacks == settled.inventory.upgrades.stacks,
		"old-field receipts cannot recreate the card or roll back the owner's inventory")
	guest.stage.free()
	guest.free()
	runner.free()


func check_chain() -> void:
	check(ally.engine.add_mod("salvagers_luck", 10) and ally.engine.add_mod("hunters_luck", 10),
		"ally carries its own capped salvage and hunter stacks")
	var kegs: Array = d.field_relics._live.values().filter(func(body): return body.kind == "powder_keg")
	var pair: Array = []
	for keg in kegs:
		for neighbor in kegs:
			if neighbor != keg and keg.global_position.distance_to(neighbor.global_position) <= 5.5 \
					and d.field_relics.Effects.visible(d, keg.global_position + Vector3.UP * 0.65,
						neighbor.global_position + Vector3.UP * 0.65):
				pair = [keg, neighbor]
				break
		if not pair.is_empty(): break
	check(not pair.is_empty(), "survey provides a visible powder pair")
	if pair.is_empty(): return
	var at: Vector3 = pair[0].global_position
	# The paired keg has a real hostile standing over it. The powder carries
	# its breaker's slot into the death, as well as into the second break.
	d._spawn_spec({"kind": "blood_spawn", "hatchling": true}, pair[1].global_position)
	var victim = d._mobs.back()
	hero.body.global_position = at + Vector3.RIGHT * 9
	ally.body.global_position = at + Vector3.RIGHT * 13
	var before: int = ally.engine.total_stacks()
	set_rolls(0.005, 0.095, 3)
	pair[0].receive_relic_hit(10000, ally.body.slot)
	var loot := cards()
	check(not victim.alive and victim.last_hitter == ally.body.slot and loot.size() >= 3,
		"one hunter roll for the powder kill plus salvage rolls for both spent kegs")
	for card in loot:
		check(card.owns(ally.body, GUEST) and not card.owns(hero.body, hero.peer_id),
			"the guest who broke the keg owns the chain's drops")
		var post: Vector3 = card.global_position
		card._physics_process(5.0)
		check(card.global_position == post and ally.engine.total_stacks() == before,
			"a high human ID does not make the card fly home or auto-collect")
	for card in loot:
		ally.body.global_position = card.global_position
		d.handle_request(GUEST, {"t": "fortune_use", "serial": card.get_meta("serial"),
			"seed": d.run_seed, "field": d._floor_serial})
	check(ally.engine.total_stacks() == before + loot.size() and cards().is_empty(),
		"the remote human collects each chain drop through their own interaction")


func check_kills() -> void:
	check(hero.take_mod("hunters_luck").ok, "hunter stack")
	for spec in [{"matriarch": true}, {"boss": true}, {"elite": true},
			{"species": "beast"}, {"species": "hell_goat"}, {"species": "gargoyle"}]:
		check(Card.hunt_scale(spec) == 5, "large class: " + str(spec))
	var at: Vector3 = hero.body.global_position + Vector3.FORWARD * 9
	for spec in [{"kind": "blood_spawn", "hatchling": true}, {"kind": "devil", "species": "beast"}]:
		d._spawn_spec(spec, at)
		var mob = d._mobs.back()
		var after := set_rolls(0.045, 0.05)
		mob.take_damage(100000, hero.body.slot)
		d._on_enemy_defeated(mob, 1)
		check(d._fortune_rng.state == after and cards().size() == (1 if spec.kind == "devil" else 0),
			"same 4.5–5% roll: big beast wins, little hatchling misses, duplicate death cannot roll")
	# Exercise the exact sender-attributed request accepted over the reliable
	# channel. The sender may not supply a lucky peer, row or position.
	for card in cards():
		var start: Vector3 = hero.body.global_position
		var before: int = hero.engine.total_stacks()
		var request := {"t": "fortune_use", "serial": card.get_meta("serial"),
			"seed": d.run_seed, "field": d._floor_serial, "peer": hero.peer_id}
		hero.body.global_position = card.global_position
		d.handle_request(827, request)
		check(hero.engine.total_stacks() == before and d.prop_for_serial(request.serial) == card,
			"a claimed peer in the request cannot impersonate the owner")
		d.handle_request(hero.peer_id, request)
		check(hero.engine.total_stacks() == before + 1 and d.prop_for_serial(request.serial) == null,
			"the real sender can settle its own fortune")
		hero.body.global_position = start
	d._spawn_spec({"kind": "blood_spawn"}, at)
	var small = d._mobs.back()
	var after := set_rolls(0.009, 0.01)
	small.take_damage(100000, hero.body.slot)
	check(cards().size() == 1 and d._fortune_rng.state == after, "small pays at 1% per stack")
	for card in cards():
		hero.body.global_position = card.global_position
		card.take(hero.body, hero.peer_id)
	set_rolls(0.0, 0.04)
	d.roll_relic_fortune(ally.body.slot, ally.body.global_position)
	check(cards().size() == 1, "guest owns an uncollected reward on disconnect")
	var id := int(ally.player_id)
	d.peer_departed(GUEST)
	game.remove_peer(GUEST)
	check(cards().is_empty() and d.run_of_player(id) == null, "departure retires the guest's drop and runtime")
	after = d._fortune_rng.state
	d._spawn_spec({"kind": "blood_spawn", "volatile": true}, at)
	var volatile_mob = d._mobs.back()
	volatile_mob.take_damage(0.1, hero.body.slot)
	volatile_mob._detonate()
	d._spawn_spec({"kind": "blood_spawn"}, at)
	d._mobs.back().take_damage(100000, -1)
	d._spawn_spec({"kind": "blood_spawn"}, at)
	var practice = d._mobs.back()
	practice.set_meta(&"admin_practice", true)
	practice.take_damage(100000, hero.body.slot)
	check(cards().is_empty() and d._fortune_rng.state == after,
		"touched then self-ruptured, environment and practice bodies cannot roll")


func check_exhausted() -> void:
	set_rolls(0.0, 0.04)
	d.roll_relic_fortune(hero.body.slot, hero.body.global_position)
	check(cards().size() == 1, "an unopened card exists before the hand changes")
	if cards().is_empty(): return
	# Leave the rows the current hand does not fit unspent. No fallback to a
	# capped row, off-kit skill or unchosen Greed deal just to pay something.
	for row in Mods.live_rows():
		if row.rarity != Mods.RARITY_GREED and Mods.row_fits_carrier(row.id, hero.carrier_tags()):
			hero.engine.add_mod(row.id, Mods.max_stacks(row.id))
	var gold := d.gold()
	var before: int = hero.engine.total_stacks()
	var card: Card = cards()[0]
	hero.body.global_position = card.global_position
	game._try_interact()
	check(cards().is_empty() and hero.engine.total_stacks() == before and d.gold() == gold,
		"no legal row: one clean retirement, no coins or extra copies")
