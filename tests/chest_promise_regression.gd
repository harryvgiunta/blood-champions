extends SceneTree
## Real personal chests and host-authored shop stock, through display and claims.
const World = preload("res://scenes/warband_world.tscn")
const Director = preload("res://scripts/roguelite/run_director.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const Rules = preload("res://scripts/ability_rules.gd")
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
		_check_skill_chests()
		_check_typed_cards()
		_check_sparse_shelf()
		_check_shop_quotes()
		_check_stamina_cards()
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
		for id in ["stamina_on_kill", "efficient_attacks", "efficient_abilities"]:
			var chest := _stand(Mods.CHEST_STAMINA, Mods.RARITY_COMMON, peer)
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
				check(guest.players[GUEST].engine.stacks_of(id) == before + 1,
					"repeated inventory replication preserves the exact stamina rank: " + id)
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
