extends SceneTree
## Real personal chests and host-authored shop stock, through display and claims.
const World = preload("res://scenes/warband_world.tscn")
const Director = preload("res://scripts/roguelite/run_director.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const GearStats = preload("res://scripts/roguelite/gear_stats.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const State = preload("res://scripts/player_state.gd")
const GUEST := 2097

class ReplicaWorld extends Node3D:
	var bodies: Array = []
	var guards: Array = []
	var warband = null
	var controller = null
	var roguelite_hud = null
	var flow = null

var game
var host: Director
var guest: Director
var replica_view: SubViewport
var checks := 0
var failures := 0
var saves: Array[String] = []

func _initialize() -> void:
	call_deferred("execute")

func check(ok: bool, message: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		push_error("CHEST_PROMISE_FAIL  " + message)
	return ok

func execute() -> void:
	for singleton in ["PlayerState", "Warband", "Roguelite"]:
		var store = root.get_node(singleton)
		var path := "user://chest_promise_%d_%s.json" % [OS.get_process_id(), singleton]
		saves.append(path)
		store.save_path = path
		if singleton == "Warband": store.reset_state()
		else: store.reset(false)
	var flow = root.get_node("GameFlow")
	flow.active = false
	flow.world_start = "town"
	game = World.instantiate()
	root.add_child(game)
	current_scene = game
	for frame in 180:
		if is_instance_valid(game.controller) and is_instance_valid(game.controller.active_body()): break
		await physics_frame
	host = game.roguelite
	seed(77231)
	if check(is_instance_valid(game.controller.active_body()) and host.start_run().ok, "the real champion enters a run"):
		var player_id := int(game.warband.enlist_player("Promise guest"))
		game.controller.spawn_player(GUEST, player_id, game.controller.active_body().global_position + Vector3.RIGHT * 2.0, true)
		host.peer_field_ready(GUEST)
		host.admin_give_weapon(GUEST, "staff_fire")
		# Exhaust shared body wards so the production guest hand contains
		# genuinely staff-only spells for the stale-equipment rejection case.
		for id: String in ["focus", "energy_shield", "stone_skin"]:
			host.players[GUEST].ability_levels[id] = Rules.MAX_PROC_LEVEL
		host.admin_kill_all()
		host.tick(0.2)
		_make_replica(player_id)
		_check_warning_clock()
		_check_skill_chests()
		_check_typed_cards()
		_check_sparse_shelf()
		_check_shop_quotes()
		_check_stamina_cards()
		await _check_trading()
	if is_instance_valid(replica_view): replica_view.queue_free()
	game.queue_free()
	await process_frame
	for path in saves:
		if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("CHEST_PROMISE_REGRESSION checks=", checks, " failures=", failures)
	quit(int(failures != 0))

func _make_replica(player_id: int) -> void:
	replica_view = SubViewport.new()
	replica_view.world_3d = World3D.new()
	replica_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(replica_view)
	var mirror := ReplicaWorld.new()
	replica_view.add_child(mirror)
	mirror.warband = game.warband
	mirror.controller = PossessionController.new()
	mirror.controller.local_peer_id = GUEST
	mirror.controller.auto_simulate = false
	mirror.controller.input_enabled = false
	mirror.add_child(mirror.controller)
	mirror.controller.setup(game.warband, null, mirror)
	mirror.bodies.append(mirror.controller.spawn_player(GUEST, player_id, Vector3.ZERO, false))
	guest = Director.new()
	mirror.add_child(guest)
	guest.world = mirror
	guest._client = true
	guest.run_active = true
	guest.run_seed = host.run_seed
	guest._floor_serial = host._floor_serial
	guest.stage = Node3D.new()
	mirror.add_child(guest.stage)
	guest._add_runner(GUEST)
	guest.apply_event(host._inventory_event(host.players[GUEST]))

func _check_warning_clock() -> void:
	var actor: WarbandBody = guest.players[GUEST].body
	actor.update_input(Vector2.ZERO, false)
	var ack := actor.latest_prediction_seq()
	for i in 12:
		actor.update_input(Vector2.ZERO, false)
	actor.reconcile({"ack":[ack, actor.position, Vector3.ZERO]}, [actor])
	guest.wave_active = true
	guest.apply_event({"t":"trial_blast", "field":guest.pose_field(), "seed":guest.run_seed, "rain":true,
		"at":Vector3.ZERO, "normal":Vector3.UP, "left":1.6, "radius":2.8})
	var pending := guest._blasts.pending()
	check(pending.size() == 1 and is_equal_approx(pending[0].left, 1.5),
		"A 12-frame round trip removes 100ms from the guest's remaining blast warning")
	guest._blasts.clear()
	guest.wave_active = false

func _mirror_prop(prop: Node3D) -> Node3D:
	var serial := int(prop.get_meta("serial"))
	guest.apply_event({"t": "prop", "serial": serial, "kind": Props.prop_kind(prop),
		"at": prop.global_position, "payload": Props.payload_of(prop).duplicate(true)})
	return guest.prop_for_serial(serial)

func _stand(surface: String, tier: String, peer: int = 1) -> Node3D:
	return host._stand_reward_chest(Mods.promise(surface, tier), peer, host.stage.reward_point(0, 1))

func _open(prop: Node3D, peer: int) -> void:
	var actor = host.players[peer].body
	actor.global_position = prop.global_position + Vector3.BACK
	host._open_chest(int(prop.get_meta("serial")), actor)

func _check_skill_chests() -> void:
	for peer in [1, GUEST]:
		var chest: Node3D
		for prop in host._props:
			var payload := Props.payload_of(prop)
			if Props.prop_kind(prop) == "chest" and payload.get("owner") == peer and payload.get("surface") == Mods.CHEST_ABILITY:
				chest = prop
				break
		if not check(chest != null, "first-floor clear creates each human's actual skill chest"): continue
		var payload := Props.payload_of(chest)
		var offers := host.offers_of(payload, peer)
		var run = host.players[peer]
		check(offers.has(Rules.primary_starter(run.body.rig)) and offers.any(func(id): return run.ability_level(id) == 0),
			"opening hand offers a starter rank alongside discovery")
		check(not offers.is_empty() and payload.payout == Mods.PAYOUT_SKILLS and payload.offer_kind == "skill", "ability promise pays only combat skills")
		for id in offers:
			check(run.can_gain_ability(str(id)) and Mods.get_mod(str(id)).is_empty(), "skill fits its actual recipient: " + str(id))
		check(host.offers_of(payload, GUEST if peer == 1 else 1).is_empty(), "another human never receives the private hand")
		if offers.is_empty(): continue
		var serial := int(chest.get_meta("serial"))
		_open(chest, peer)
		var purse := host.gold()
		var before: Dictionary = run.inventory_snapshot()
		if peer == GUEST:
			var copy := _mirror_prop(chest)
			check(guest.offers_of(Props.payload_of(copy), GUEST) == offers, "replica reads the host's skill hand and tier")
			# Worn gear changes before the cached run weapon catches up.
			run.body.rig.apply_loadout(State.build_loadout("sword_short", "", {}))
			guest.players[GUEST].body.rig.apply_loadout(State.build_loadout("sword_short", "", {}))
			check(run.weapon_id == "staff_fire" and host._offers_for(serial, peer).is_empty(), "actual worn sword invalidates a cached staff's spells")
			var refused := guest.choose_draft(GUEST, serial, 0, str(offers[0]))
			check(not refused.ok and refused.offers.is_empty(), "guest refuses stale spell before sending a choice")
			host.handle_request(GUEST, {"t": "choose", "serial": serial, "index": 0, "id": offers[0]})
			check(run.inventory_snapshot() == before and host.gold() == purse, "host also refuses stale guest spell without gold or inventory changes")
			host.refresh_runner_gear(run.body)
			guest.apply_event(host._inventory_event(run))
			guest._dress_weapon(guest.players[GUEST].body, run.player_id, run.weapon_id)
		else:
			var first := str(offers[0])
			run.ability_levels[first] = Rules.MAX_PROC_LEVEL
			host._publish_inventory(run)
			var remaining := host._offers_for(serial, peer)
			if not check(not remaining.is_empty(), "opening skill hand has another eligible choice"): continue
			check(game.roguelite_hud._draft.exhibits[0].offer_id == str(remaining[0]), "open display withdraws a newly capped skill")
			var capped: Dictionary = run.inventory_snapshot()
			var result := host.choose_draft(peer, serial, 0, first)
			check(not result.ok and result.offers == remaining and run.inventory_snapshot() == capped and host.gold() == purse, "stale index cannot grant the newly shifted neighbour")
			var pick := str(remaining[0])
			var rank := int(run.ability_level(pick))
			check(host.choose_draft(peer, serial, 0, pick).ok and run.ability_level(pick) == rank + 1, "fresh displayed identity grants exactly its own rank")
			run.ability_levels = before.upgrades.ability_levels.duplicate()
			run.apply_stats()
	game.roguelite_hud.close_all()

func _check_typed_cards() -> void:
	var run = host.players[1]
	var tags: Array = run.carrier_tags()
	var shelf := Mods.shelf(Mods.CHEST_HEALTH, Mods.RARITY_COMMON, tags)
	if not check(shelf.size() >= 2, "real health shelf supports a typed boundary check"): return
	var good := str(shelf[0])
	var foreign := ""
	var higher := ""
	for id in Mods.shelf("", Mods.RARITY_COMMON, tags):
		if not Mods.in_chest_surface(id, Mods.CHEST_HEALTH): foreign = id; break
	for tier in Mods.STANDARD_TIERS:
		if tier == Mods.RARITY_COMMON: continue
		var rows := Mods.shelf(Mods.CHEST_HEALTH, tier, tags)
		if not rows.is_empty(): higher = str(rows[0]); break
	if not check(not foreign.is_empty() and not higher.is_empty(), "catalog has independent category and tier counterexamples"): return
	var chest := _stand(Mods.CHEST_HEALTH, Mods.RARITY_COMMON)
	var serial := int(chest.get_meta("serial"))
	var payload := Props.payload_of(chest)
	for id in host.offers_of(payload, 1):
		check(Mods.in_chest_surface(str(id), Mods.CHEST_HEALTH) and Mods.rarity_of(str(id)) == Mods.RARITY_COMMON, "production deal honors category and tier")
	var skills := host._ability_offers(1)
	var poisoned: Array = [foreign, higher, str(skills[0]), 42, "not_a_reward", good, good]
	host._write_offer_row(chest, serial, 1, poisoned)
	check(host.offers_of(payload, 1) == [good], "live offer boundary removes wrong category, tier, kind, malformed and duplicate rows")
	_open(chest, 1)
	var before: Dictionary = run.inventory_snapshot()
	var purse := host.gold()
	for bad in [foreign, higher, str(skills[0])]:
		var result := host.choose_draft(1, serial, 0, bad)
		check(not result.ok and run.inventory_snapshot() == before and host.gold() == purse, "refused typed choice never pays another row: " + bad)
	check(host.choose_draft(1, serial, 0, good).ok and run.engine.stacks_of(good) == int(before.upgrades.stacks.get(good, 0)) + 1, "valid typed choice reaches the inventory")
	game.roguelite_hud.close_all()
	# A payload's payout/kind/tier must agree before even the opening purse pays.
	for mutation in [{"payout": Mods.PAYOUT_HOARD}, {"payout": Mods.PAYOUT_SKILLS, "offer_kind": "skill"}, {"offer_kind": "skill"}, {"tier": "invented"}, {"surface": "invented"}]:
		var malformed := _stand(Mods.CHEST_HEALTH, Mods.RARITY_COMMON)
		var data := Props.payload_of(malformed)
		data.merge(mutation, true)
		var malformed_serial := int(malformed.get_meta("serial"))
		var inventory: Dictionary = run.inventory_snapshot()
		purse = host.gold()
		_open(malformed, 1)
		check(host.offers_of(data, 1).is_empty() and not host._chest_paid.has(malformed_serial), "malformed promise cannot open a different payout: " + str(mutation))
		check(not host.choose_draft(1, malformed_serial, 0, good).ok and host.gold() == purse and run.inventory_snapshot() == inventory, "malformed claim preserves price and inventory")
	# The guest receives the same poisoned host payload, not a separately rolled hand.
	var guest_chest := _stand(Mods.CHEST_HEALTH, Mods.RARITY_COMMON, GUEST)
	var guest_serial := int(guest_chest.get_meta("serial"))
	var guest_rows := host._offers_for(guest_serial, GUEST)
	if check(not guest_rows.is_empty(), "guest's production health chest has eligible cards"):
		var guest_good := str(guest_rows[0])
		host._write_offer_row(guest_chest, guest_serial, GUEST, [foreign, higher, guest_good])
		var copy := _mirror_prop(guest_chest)
		check(guest.offers_of(Props.payload_of(copy), GUEST) == host._offers_for(guest_serial, GUEST), "host and replica reject identical cross-category and cross-tier rows")
		_open(guest_chest, GUEST)
		var guest_before: Dictionary = host.players[GUEST].inventory_snapshot()
		purse = host.gold()
		host.handle_request(GUEST, {"t": "choose", "serial": guest_serial, "index": 0, "id": foreign})
		check(host.players[GUEST].inventory_snapshot() == guest_before and host.gold() == purse, "guest wire cannot turn a stale card into a neighbour")
		host.handle_request(GUEST, {"t": "choose", "serial": guest_serial, "index": 0, "id": guest_good})
		guest.apply_event(host._inventory_event(host.players[GUEST]))
		check(guest.players[GUEST].engine.stacks_of(guest_good) == int(guest_before.upgrades.stacks.get(guest_good, 0)) + 1, "host-approved guest reward replicates its absolute inventory")
	# A stale cached staff must not qualify a modifier after the actual rig swaps.
	var weapon_chest := _stand(Mods.CHEST_WEAPONS, Mods.RARITY_COMMON, GUEST)
	var weapon_serial := int(weapon_chest.get_meta("serial"))
	var staff = host.players[GUEST]
	var weapon_rows := host._offers_for(weapon_serial, GUEST)
	_open(weapon_chest, GUEST)
	staff.body.rig.apply_loadout(State.build_loadout("sword_short", "", {}))
	var current := host._offers_for(weapon_serial, GUEST)
	var checked := false
	for id in weapon_rows:
		if current.has(id): continue
		checked = true
		var inventory: Dictionary = staff.inventory_snapshot()
		var balance := host.gold()
		var result := host.choose_draft(GUEST, weapon_serial, weapon_rows.find(id), str(id))
		check(not result.ok and staff.inventory_snapshot() == inventory and host.gold() == balance, "worn weapon mismatch also rejects stale modifier cards")
		break
	check(checked, "production weapon chest contained a staff-specific modifier")
	host.refresh_runner_gear(staff.body)

func _check_sparse_shelf() -> void:
	var run = host.players[1]
	var saved: Dictionary = run.engine.stacks.duplicate()
	var shelf := Mods.shelf(Mods.CHEST_HEALTH, Mods.RARITY_COMMON, run.carrier_tags())
	if not check(not shelf.is_empty(), "health shelf exists for sparse production deal"): return
	var only := str(shelf[0])
	var stacks := saved.duplicate()
	for id in shelf:
		stacks[id] = Mods.max_stacks(id)
	stacks.erase(only)
	run.engine.replace_stacks(stacks)
	run.apply_stats()
	var chest := _stand(Mods.CHEST_HEALTH, Mods.RARITY_COMMON)
	check(host.offers_of(Props.payload_of(chest), 1) == [only], "a sparse shelf stands exactly one genuine choice")
	stacks[only] = Mods.max_stacks(only)
	run.engine.replace_stacks(stacks)
	run.apply_stats()
	var empty := _stand(Mods.CHEST_HEALTH, Mods.RARITY_COMMON)
	var serial := int(empty.get_meta("serial"))
	check(host._offers_for(serial, 1).is_empty(), "a fully spent shelf stands no unrelated choices")
	var before: Dictionary = run.inventory_snapshot()
	_open(empty, 1)
	var purse := host.gold()
	check(host.prop_for_serial(serial) == null and run.inventory_snapshot() == before, "empty personal chest settles without a replacement reward")
	host._open_chest(serial, run.body)
	check(host.gold() == purse, "empty chest cannot pay its opening purse twice")
	run.engine.replace_stacks(saved)
	run.apply_stats()

func _check_stamina_cards() -> void:
	for peer in [1, GUEST]:
		var run = host.players[peer]
		# The largest hand is five. Cap one of the two kill refunds during
		# each deal, leaving exactly five eligible cards in the six-card pool.
		check(run.take_mod("big_chests").ok and run.take_mod("big_chests").ok, "expand Stamina drafts by two")
		for id in ["stamina_on_kill", "efficient_attacks", "efficient_abilities", "efficient_skill", "deep_reserves", "victors_breath"]:
			var held: Dictionary = run.engine.stacks.duplicate()
			var hidden := "stamina_on_kill" if id == "victors_breath" else "victors_breath"
			run.engine.add_mod(hidden, Mods.max_stacks(hidden))
			var chest := _stand(Mods.CHEST_STAMINA, Mods.RARITY_COMMON, peer)
			run.engine.replace_stacks(held)
			var serial := int(chest.get_meta("serial"))
			var offers := host._offers_for(serial, peer)
			if not check(offers.has(id), "actual Stamina chest offers %s to peer %d" % [id, peer]): continue
			var before: int = run.engine.stacks_of(id)
			_open(chest, peer)
			check(host.choose_draft(peer, serial, offers.find(id), id).ok
				and run.engine.stacks_of(id) == before + 1,
				"claimed Stamina card grants its own stack: " + id)
			if peer == GUEST:
				guest.apply_event(host._inventory_event(run))
				guest.apply_event(host._inventory_event(run))
				check(guest.players[GUEST].engine.stacks_of(id) == before + 1
					and is_equal_approx(guest.players[GUEST].body.max_stamina, run.body.max_stamina),
					"repeated inventory replication preserves the exact stamina rank and capacity: " + id)
		run.drop_upgrade("mod", "big_chests")
		run.drop_upgrade("mod", "big_chests")
	game.roguelite_hud.close_all()


func _check_shop_quotes() -> void:
	var stock := {1: host._shop_wares(host.players[1]), GUEST: host._shop_wares(host.players[GUEST])}
	var shop := host._spawn_prop("shop", host.stage.reward_point(0, 1, 3.2), {"stock": stock})
	var serial := int(shop.get_meta("serial"))
	host.shop_wares[serial] = stock
	_mirror_prop(shop)
	for peer in [1, GUEST]:
		var run = host.players[peer]
		var wares := host.shop_wares_for(serial, peer)
		if not check(not wares.is_empty(), "production stall has usable personal stock"): continue
		var ware: Dictionary = wares[0]
		var quote := host.shop_quote(ware, peer)
		if peer == GUEST:
			var mirrored := guest.shop_wares_for(serial, peer)
			check(mirrored == wares and guest.shop_quote(mirrored[0], peer) == quote, "guest receives exact host costs, rarities and quote identity")
		run.body.global_position = shop.global_position + Vector3.BACK
		var purse := host.gold()
		var inventory: Dictionary = run.inventory_snapshot()
		var altered := quote.duplicate()
		altered.price = int(quote.price) + 1
		check(not host.buy(serial, 0, peer, altered).ok and host.gold() == purse and run.inventory_snapshot() == inventory and not ware.get("sold", false), "altered purchase quote spends nothing and leaves stock price unchanged")
		check(host.shop_quote(ware, peer) == quote, "refusal does not reprice the ware")
		var stacks: Dictionary = run.engine.stacks.duplicate()
		var capped := stacks.duplicate()
		capped[str(ware.id)] = Mods.max_stacks(str(ware.id))
		run.engine.replace_stacks(capped)
		run.apply_stats()
		var capped_inventory: Dictionary = run.inventory_snapshot()
		check(not host.buy(serial, 0, peer, quote).ok and host.gold() == purse and run.inventory_snapshot() == capped_inventory, "stale shop index and quote never purchase a shifted neighbour")
		run.engine.replace_stacks(stacks)
		run.apply_stats()
		host._earn_gold(int(quote.price), run)
		purse = host.gold()
		var before := int(run.engine.stacks_of(str(ware.id)))
		check(host.buy(serial, 0, peer, quote).ok and host.gold() == purse - int(quote.price)
			and run.engine.stacks_of(str(ware.id)) == before + 1, "unchanged authoritative quote still buys its exact reward at its exact cost")
		check(host.shop_quote(ware, peer) == quote and ware.get("sold", false), "successful purchase records a sale without rewriting the quoted price")
		if peer == GUEST:
			guest.apply_event({"t": "stock", "serial": serial, "peer": peer,
				"wares": stock[peer].duplicate(true), "field": host._floor_serial, "seed": host.run_seed})
			guest.apply_event(host._inventory_event(run))
			check(guest.shop_wares_for(serial, peer) == host.shop_wares_for(serial, peer), "guest's receipt preserves the sold ware and its host-authored price")
	# Untyped dropped cards retain their authored row, even above common tier.
	var drops := Mods.shelf("", Mods.RARITY_EPIC, host.players[1].carrier_tags())
	if check(not drops.is_empty(), "an untyped epic drop has an eligible row"):
		var id := str(drops[0])
		var card := host._spawn_prop("chest", shop.global_position + Vector3.RIGHT * 2.0,
			{"payout": Mods.PAYOUT_CARDS, "style": "mini", "owner": 1, "offers": {1: [id]}})
		var drop_serial := int(card.get_meta("serial"))
		_open(card, 1)
		var before := int(host.players[1].engine.stacks_of(id))
		check(host.choose_draft(1, drop_serial, 0, id).ok and host.players[1].engine.stacks_of(id) == before + 1, "intentional surfaceless dropped card remains claimable")
	game.roguelite_hud.close_all()


func _lesson(peer: int, id: String) -> Dictionary:
	for row in host.training_wares_for(peer):
		if row.id == id:
			return host.shop_quote(row, peer)
	return {}


func _shop_picture(page: String) -> void:
	for frame in 3: await process_frame
	if DisplayServer.get_name() == "headless" or not OS.get_cmdline_user_args().has("--capture-shop"):
		return
	await RenderingServer.frame_post_draw
	var file := "res://.runtime/shop_%s.png" % page
	check(root.get_texture().get_image().save_png(file) == OK, "saved actual shop view: " + page)


func _check_trading() -> void:
	var buyer = host.players[1]
	var other = host.players[GUEST]
	for run in [buyer, other]:
		run.engine.replace_stacks({})
		run.ability_levels.clear()
		run.apply_stats()
	var starter := Rules.primary_starter(other.body.rig)
	if not check(not starter.is_empty() and other.ability_level(starter) == 1, "guest starts with the staff's free rank"): return
	for id in ["vitality", "rapid_fire", "speed_demon", "power_punch", "lucky_charm", "thick_blood"]:
		check(buyer.take_mod(id).ok, "holder can use a bargain copy of " + id)
	game.warband.award_gold(20000)
	var hud = game.roguelite_hud
	var rank := 1
	for stop in [3, 6, 9, 13, 16, 19]:
		host.admin_goto_level(stop)
		if not check(host.shop_wares.size() == 1, "one personal stock per stop %d" % stop): return
		var counters := host._props.filter(func(prop): return Props.prop_kind(prop) == Props.GEAR_STALL)
		if not check(counters.size() == int(stop in [3, 6, 13, 16]), "a separate gear stall only at markets: %d" % stop): return
		var serial: int = host.shop_wares.keys()[0]
		var stall := host.prop_for_serial(serial)
		await physics_frame
		var dummy := host.market_dummy
		if not check(is_instance_valid(dummy), "a practice target stands at stop %d" % stop): return
		var aim := dummy.get_aim_position()
		var lane := PhysicsRayQueryParameters3D.create(aim + Vector3.BACK * 3.0, aim, 1 | 2)
		var hit := dummy.get_world_3d().direct_space_state.intersect_ray(lane)
		check(hit.get("collider") == dummy and host._brood.sheltered(dummy.global_position, -3.4),
			"the protected practice lane reaches the dummy on floor %d" % stop)
		check(dummy.get_node("DpsMeter").text == "0.0 DPS" and not host.live_mobs().has(dummy),
			"each stop starts a fresh meter outside the encounter")
		buyer.body.global_position = stall.global_position + Vector3.BACK
		other.body.global_position = stall.global_position + Vector3.BACK + Vector3.RIGHT
		var capacity := 2 if stop in [3, 6, 13, 16] else 3
		check(host.training_left(GUEST) == capacity, "a new floor refreshes the lesson budget")
		check(host.reroll_quote(serial, 1, false).price == Director.REROLL_BASE
			and host.reroll_quote(serial, 1, true).price == Director.REROLL_BASE,
			"a new market or full shop resets both reroll fees")
		_check_armor_stock(host.gear_wares_for(serial, 1))
		if stop == 6:
			await _shop_investments(serial, buyer, hud)
			guest._floor_serial = host._floor_serial
			guest.shop_level = true
			guest.market_level = true
			guest.level = stop
			guest.apply_event(host._inventory_event(other))
			check(guest.training_wares_for(GUEST) == host.training_wares_for(GUEST), "guest sees the same lessons as the host")
			await _check_rerolls(stall, serial, buyer, hud)
		if not counters.is_empty():
			await _check_gear_stall(counters[0], serial, buyer, hud)
		for lesson in capacity:
			var quote := _lesson(GUEST, starter)
			if rank == Rules.MAX_PROC_LEVEL:
				check(quote.is_empty(), "the master rank leaves training even with an unused lesson")
				break
			if not check(not quote.is_empty(), "owned skill is trainable at rank %d" % rank): return
			var purse := host.gold()
			if rank == 1:
				for invalid in [{"price": 1}, {"rank": 0}, {"player_id": buyer.player_id}, {"id": "unowned"}]:
					check(not host.train(serial, GUEST, quote.merged(invalid, true)).ok, "altered lesson refused: " + str(invalid))
				other.body.global_position += Vector3.BACK * 12
				check(not host.train(serial, GUEST, quote).ok, "remote training refused")
				other.body.global_position -= Vector3.BACK * 12
				game.warband.spend_gold(purse)
				check(not host.train(serial, GUEST, quote).ok and host.training_left(GUEST) == capacity
					and other.ability_level(starter) == rank, "no gold: no charge, lesson or rank consumed")
				game.warband.award_gold(purse)
			var packet := {"t": "train", "serial": serial, "quote": quote}
			host.handle_request(GUEST, packet)
			host.handle_request(GUEST, packet)
			rank += 1
			check(host.gold() == purse - quote.price and other.ability_level(starter) == rank
				and host.training_left(GUEST) == capacity - lesson - 1,
				"even a replay buys one guest rank for exactly the displayed price")
			if stop == 6:
				guest.apply_event(host._inventory_event(other))
				check(guest.training_left(GUEST) == host.training_left(GUEST)
					and guest.players[GUEST].ability_level(starter) == rank, "absolute lesson receipts reach the guest")
		if rank < Rules.MAX_PROC_LEVEL:
			check(not host.train(serial, GUEST, _lesson(GUEST, starter)).ok, "no extra lesson on a spent floor")
	check(rank == 10 and other.ability_level(starter) == 10, "regular stops can master a starter without random ranks")


func _check_gear_stall(counter: Node3D, market: int, buyer, hud) -> void:
	var serial := int(counter.get_meta("serial"))
	var gear := host.gear_wares_for(market, 1)
	var before := host.gold()
	var quote := host.shop_quote(gear[0], 1)
	var roll := host.reroll_quote(serial, 1, true)
	var start: Vector3 = buyer.body.global_position
	check(host.stage.contains(counter.global_position) and host._brood.sheltered(counter.global_position, -Director.INTERACT_REACH),
		"the entire gear counter approach is on protected market ground")
	check(not host.buy(serial, 0, 1, quote).ok and not host.reroll(serial, 1, roll).ok,
		"the main counter is not in reach of the gear stall")
	buyer.body.global_position = counter.global_position + Vector3.BACK
	game._try_interact()
	if not check(hud._shop_open and hud._shop_buttons.size() == gear.size() and host.gold() == before,
		"interacting opens just the gear shelf without charging"): return
	check(host.reroll_quote(serial, 1, false).is_empty() and not hud._training_button.visible
		and not host.buy(serial, 0, 1, host.shop_quote(host.shop_wares_for(market, 1)[0], 1)).ok,
		"the gear counter cannot sell or reroll general wares")
	if host.level == 6:
		_mirror_prop(counter)
		check(guest.shop_wares_for(serial, GUEST) == host.gear_wares_for(market, GUEST),
			"joining guests see their own already-rerolled shelf at the gear stall")
		await _shop_picture("gear_stall")
	var sample := counter.get_node("Samples").get_child(0) as Node3D
	hud._shop_buttons[0].pressed.emit()
	check(host.gold() == before - quote.price and buyer.armor_piece(gear[0].piece.slot) == gear[0].piece
		and not sample.visible and gear[0].get("sold", false), "a stall purchase equips the advertised piece and retires its sample")
	hud._reroll_button.pressed.emit()
	var fresh := host.gear_wares_for(market, 1)
	_check_armor_stock(fresh)
	check(host.gold() == before - quote.price - roll.price and fresh[0].id != quote.id
		and host.reroll_quote(market, 1, true).price == 2 * roll.price and not host.buy(serial, 0, 1, quote).ok,
		"both counters see the same new stock and reroll fee; stale quotes cannot spend")
	buyer.body.global_position = start
	hud._refresh()
	check(not hud._shop_open, "walking back to the main stall closes the gear stall")


func _check_armor_stock(gear: Array) -> void:
	var slots := {}
	var premium := 0
	for ware: Dictionary in gear:
		var piece: Dictionary = ware.piece
		var item: Dictionary = State.ITEMS[piece.item_id]
		check(ware.price > 0 and item.slot == piece.slot and item.set == piece.set
			and (piece.item_id.begins_with("armor_leather_") or piece.item_id.begins_with("armor_makeshift_")),
			"the gear shop sells basic armor for real gold")
		slots[piece.slot] = true
		check(piece.stats.size() in [2, 3] and not piece.has("mods"), "even basic shop armor has stats, not ranks")
		check(piece.rarity == ware.rarity and ware.list_price == Mods.stall_price(piece.rarity, host.level)
			and ware.price > Mods.sell_price(piece.rarity, host.level), "gear keeps its shelf grade and cannot be flipped for profit")
		check(ware.rarity == (Mods.RARITY_UNCOMMON if piece.stats.size() == 3 else Mods.RARITY_COMMON),
			"each gear roll offers only common two-stat and uncommon three-stat pieces")
		if piece.stats.size() == 3: premium += 1
	check(slots.size() == 5 and premium in [1, 2], "one offer per armor slot with one or two premium pieces")


func _check_rerolls(stall: Node3D, serial: int, buyer, hud) -> void:
	var market := host.shop_wares_for(serial, 1).duplicate(true)
	var neighbor: Array = host.shop_wares[serial][GUEST].duplicate(true)
	var gear := host.gear_wares_for(serial, 1)
	var lessons := host.training_left(1)
	var initial := host.reroll_quote(serial, 1, true)
	var price := int(initial.price)
	var cash := host.gold()
	hud.open_shop(serial, market)
	hud._gear_button.pressed.emit()
	await _shop_picture("gear")
	var grid: GridContainer = hud._overlay_body.get_node("Cards")
	check(grid.get_child_count() == gear.size() and hud._reroll_button.is_visible_in_tree()
		and hud._reroll_button.text.contains(str(price)), "the gear shelf displays a priced reroll")
	var idx := gear.find_custom(func(row): return row.piece.stats.size() == 3)
	if not check(idx >= 0, "a three-stat item is available to buy"): return
	var item: Dictionary = gear[idx]
	var quote := host.shop_quote(item, 1)
	var card = grid.get_child(idx)
	var before: Dictionary = buyer.engine.stacks.duplicate()
	for line in GearStats.lines(item.piece.stats):
		check(card._body.text.contains(line) and card._value.text.contains(str(item.price)) and card._sigil.texture != null,
			"all rolled stats, price and icon are visible before purchase")
	game.warband.spend_gold(cash)
	hud._refresh()
	check(hud._reroll_button.disabled and card.disabled and not host.reroll(serial, 1, initial).ok
		and not host.buy(serial, idx, 1, quote).ok and not item.get("sold", false)
		and host.reroll_quote(serial, 1, true) == initial, "insufficient gold neither consumes equipment nor raises the reroll fee")
	game.warband.award_gold(cash)
	hud._refresh()
	card.pressed.emit()
	cash -= int(item.price)
	check(host.gold() == cash and buyer.armor_piece(item.piece.slot) == item.piece
		and buyer.engine.stacks == before and buyer.engine.gear_stats == GearStats.total(buyer.armor)
		and not host.buy(serial, idx, 1, quote).ok, "a purchase equips and charges once without granting any ranks")
	var ordinary := gear.find_custom(func(row): return row.piece.stats.size() == 2)
	var plain: Dictionary = gear[ordinary]
	check(host.buy(serial, ordinary, 1, host.shop_quote(plain, 1)).ok and buyer.armor_piece(plain.piece.slot) == plain.piece
		and host.gold() == cash - int(plain.price), "a plain piece also equips for the quoted gold")
	cash = host.gold()
	var unsold := gear.find_custom(func(row): return not row.get("sold", false))
	var stale := host.shop_quote(gear[unsold], 1)
	var stock_before := host.shop_wares_for(serial, 1).duplicate(true)
	var next_reward := host._rng.state
	hud._reroll_button.pressed.emit()
	cash -= price
	var rolled := host.gear_wares_for(serial, 1)
	_check_armor_stock(rolled)
	check(host.gold() == cash and not rolled.any(func(row): return row.get("sold", false))
		and host.shop_wares_for(serial, 1) == stock_before and host.reroll_quote(serial, 1, false).price == price,
		"gear reroll refills sold slots without touching market wares or price")
	check(not host.buy(serial, unsold, 1, stale).ok and not host.reroll(serial, 1, initial).ok
		and host.reroll_quote(serial, 1, true).price == 2 * price and host.gold() == cash,
		"old purchases and reroll requests cannot spend gold against the new shelf")
	hud.close_all()
	host._open_shop(serial, buyer.body)
	hud._gear_button.pressed.emit()
	check(hud._reroll_button.text.contains(str(2 * price)), "closing the shop does not reset a reroll")
	hud._reroll_button.pressed.emit()
	cash -= 2 * price
	check(host.gold() == cash and host.reroll_quote(serial, 1, true).price == 4 * price,
		"second gear reroll costs double and raises the next charge again")
	var kept := host.gear_wares_for(serial, 1).duplicate(true)
	hud._gear_button.pressed.emit()
	var compacts := stock_before.filter(func(w): return w.get("compact", false))
	var old_ware := host.shop_quote(stock_before[0], 1)
	hud._reroll_button.pressed.emit()
	var refreshed := host.shop_wares_for(serial, 1)
	check(host.gold() == cash - price and host.reroll_quote(serial, 1, false).price == price * 2
		and refreshed != stock_before and not host.buy(serial, 0, 1, old_ware).ok, "market reroll replaces old quotes and doubles its own price")
	check(kept == host.gear_wares_for(serial, 1) and host.training_left(1) == lessons
		and refreshed.filter(func(w): return w.get("compact", false)) == compacts and host._rng.state == next_reward,
		"rerolls preserve the other shelf, compacts, lesson allowance and upcoming encounter rolls")
	check(host.shop_wares[serial][GUEST] == neighbor, "a buyer cannot reroll the other player's shelf")
	hud.close_all()
	_mirror_prop(stall)
	var request := {"t":"reroll", "serial":serial, "quote":guest.reroll_quote(serial, GUEST, true)}
	cash = host.gold()
	host.handle_request(GUEST, request.merged({"quote":initial}, true))
	host.handle_request(GUEST, request.merged({"quote":request.quote.merged({"price":1}, true)}, true))
	host.players[GUEST].body.global_position += Vector3.BACK * 10
	host.handle_request(GUEST, request)
	host.players[GUEST].body.global_position -= Vector3.BACK * 10
	check(host.gold() == cash and host.shop_wares[serial][GUEST] == neighbor, "foreign, altered and out-of-reach rerolls fail without spending")
	host.handle_request(GUEST, request)
	host.handle_request(GUEST, request)
	guest.apply_event({"t":"stock", "peer":GUEST, "serial":serial, "wares":host.shop_wares[serial][GUEST].duplicate(true),
		"field":host._floor_serial, "seed":host.run_seed})
	guest.apply_event(host._inventory_event(host.players[GUEST]))
	check(host.gold() == cash - price and guest.gear_wares_for(serial, GUEST) == host.gear_wares_for(serial, GUEST)
		and guest.reroll_quote(serial, GUEST, true).price == 2 * price, "one guest reroll spends once and mirrors the new gear and fee")


func _shop_investments(serial: int, buyer, hud) -> void:
	var stock := host.shop_wares_for(serial, 1)
	var peer_stock := host.shop_wares_for(serial, GUEST).duplicate(true)
	hud.open_shop(serial, stock)
	for id in ["collectors_bounty", "special_delivery"]:
		var index := stock.find_custom(func(w): return w.id == id)
		if not check(index >= 0, "market supports early investment in " + id): return
		var purse := host.gold()
		var button: Button = hud._overlay_body.get_node("Cards/Ware_%d" % index)
		button.pressed.emit()
		check(hud._shop_open and buyer.engine.stacks_of(id) == 1 and host.gold() == purse - stock[index].price,
			"the market stays open after the exact price is spent")
	check(host._earn_gold(100, buyer) == 115, "the very next personal payout includes the earnings perk")
	var extra := host.shop_wares_for(serial, 1).filter(func(w): return w.get("bargain", false))
	if not check(extra.size() == 1 and buyer.engine.stacks_of(extra[0].id) > 0
		and extra[0].price * 2 == extra[0].list_price, "immediate half-price copy from the buyer's build"): return
	var quote := _lesson(1, "special_delivery")
	var train: Button = hud._overlay.find_child("Training", true, false)
	train.pressed.emit()
	var lesson: Button = hud._overlay_body.get_node("Cards/TrainMod_special_delivery")
	lesson.pressed.emit()
	check(buyer.engine.stacks_of("special_delivery") == 2 and host.training_left(1) == 1,
		"one lesson increases the current stock immediately")
	buyer.drop_upgrade("mod", "special_delivery")
	host._publish_inventory(buyer)
	check(not host.train(serial, 1, quote).ok, "dropping a rank cannot replay a paid quote")
	check(buyer.take_mod("special_delivery").ok, "the original delivery can be re-equipped")
	host._publish_inventory(buyer)
	var deals := host.shop_wares_for(serial, 1).filter(func(w): return w.get("bargain", false))
	check(deals.size() == 2 and deals[0].id == extra[0].id and deals[0].id != deals[1].id,
		"re-equipping never duplicates or rerolls a delivery")
	var stale_price := host.shop_quote(extra[0], 1)
	buyer.engine.add_mod("ring_of_value", 10)
	buyer.engine.add_mod("special_delivery", 8)
	host._publish_inventory(buyer)
	stock = host.shop_wares_for(serial, 1)
	var bargain_index := stock.find_custom(func(w): return w.id == extra[0].id)
	check(not host.buy(serial, bargain_index, 1, stale_price).ok, "the old price cannot buy a repriced ware")
	var unique := {}
	var bargains := 0
	for ware in stock:
		check(not unique.has(ware.id), "stock never repeats " + str(ware.id))
		unique[ware.id] = true
		if ware.get("bargain", false):
			bargains += 1
			check(ware.price == roundi(ware.list_price * 0.30) and ware.price > Mods.sell_price(ware.rarity, host.level),
				"even a fully discounted delivery costs more than its resale value")
	check(bargains == 10 and host.shop_wares_for(serial, GUEST) == peer_stock, "ten delivery slots stay personal")
	await _shop_picture("training")
	train.pressed.emit()
	await _shop_picture("wares")
	var deal: Dictionary = stock[bargain_index]
	var before: int = buyer.engine.stacks_of(deal.id)
	var gold := host.gold()
	var buy: Button = hud._overlay_body.get_node("Cards/Ware_%d" % bargain_index)
	buy.pressed.emit()
	check(host.gold() == gold - deal.price and buyer.engine.stacks_of(deal.id) == before + 1,
		"the discounted copy is a real, individually priced upgrade")
	hud.close_all()
