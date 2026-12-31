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
		check(not host._owed_chests.is_empty() and not host._opened.has("chest"),
			"clearing floor 1 stands personal Skill Chests sealing the gate")
		host.admin_goto_level(5)
		host.admin_kill_all()
		host.tick(0.2)
		_make_replica(player_id)
		_check_warning_clock()
		_check_skill_chests()
		_check_pure_gear_and_supply_chests()
		_check_shop_quotes()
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
			if Props.prop_kind(prop) == "chest" and payload.get("owner") == peer and bool(payload.get("unified", false)):
				chest = prop
				break
		if not check(chest != null, "milestone floor 5 clear creates each human's unified personal chest"): continue
		var serial := int(chest.get_meta("serial"))
		_open(chest, peer)
		# Claim Slide 1 (Skill Path) to advance to Slide 2 (PoE Gear Drop)!
		var sk_offers := host._offers_for(serial, peer)
		if not check(not sk_offers.is_empty(), "Slide 1 offers Skill Path choices"): continue
		var sk_res := host.choose_draft(peer, serial, 0, str(sk_offers[0]))
		if not check(bool(sk_res.get("ok", false)) and sk_res.has("next_slide"),
			"claiming Slide 1 advances cleanly to Slide 2 (PoE Gear Drop)"): continue
		var payload := Props.payload_of(chest)
		var offers := host.offers_of(payload, peer)
		var run = host.players[peer]
		check(offers.size() == 3 and payload.payout == Mods.PAYOUT_GEAR and payload.offer_kind == "gear",
			"Slide 2 offers three rolled PoE gear pieces")
		check(host.offers_of(payload, GUEST if peer == 1 else 1).is_empty(),
			"another human never receives the private hand")
		if offers.is_empty(): continue
		var purse := host.gold()
		var before: Dictionary = run.inventory_snapshot()
		if peer == GUEST:
			var copy := _mirror_prop(chest)
			check(guest.offers_of(Props.payload_of(copy), GUEST) == offers,
				"replica reads the host's exact gear hand")
			# Wrong uid at index 0 must be refused cleanly without charging or mutating inventory.
			host.handle_request(GUEST, {"t": "choose", "serial": serial, "index": 0, "id": str(offers[1])})
			check(run.inventory_snapshot() == before and host.gold() == purse,
				"host refuses mismatched gear index/id without inventory or gold drift")
			var pick_idx := 1
			var pick := str(offers[pick_idx])
			var chosen: Dictionary = payload.gear[pick]
			var res := host.choose_draft(GUEST, serial, pick_idx, pick)
			check(res.ok and (run.weapon_piece == chosen if str(chosen.get("slot", "")) == "main" else run.armor_piece(str(chosen.slot)) == chosen),
				"valid guest gear pick equips cleanly on host")
			guest.apply_event(host._inventory_event(run))
			check((guest.players[GUEST].weapon_piece == chosen if str(chosen.get("slot", "")) == "main" else guest.players[GUEST].armor_piece(str(chosen.slot)) == chosen),
				"guest replica mirrors equipped gear piece")
		else:
			var sell_idx := 1
			var sell_uid := str(offers[sell_idx])
			var expected_gold := GearStats.sell_price(payload.gear[sell_uid])
			var res := host.sell_chest_offer(1, serial, sell_idx, sell_uid)
			check(res.ok and host.gold() == purse + expected_gold and host.prop_for_serial(serial) == null,
				"host can quick-sell a chest offer for its exact gold value")
	game.roguelite_hud.close_all()

func _check_pure_gear_and_supply_chests() -> void:
	var run = host.players[1]
	# Malformed/legacy card or skill payloads are rejected without paying gold or mutating inventory.
	for bad_payload: Dictionary in [
		{"payout": Mods.PAYOUT_CARDS, "offer_kind": "mod", "offers": {1: ["broadhead"]}},
		{"payout": Mods.PAYOUT_SKILLS, "offer_kind": "skill", "offers": {1: ["fireball"]}},
		{"payout": Mods.PAYOUT_GEAR, "offer_kind": "mod", "offers": {1: ["broadhead"]}},
		{"payout": Mods.PAYOUT_GEAR, "offer_kind": "gear", "tier": "invented", "offers": {1: ["x"]}},
	]:
		var box := host._spawn_prop("chest", host.stage.reward_point(0, 1), bad_payload.merged({"owner": 1}))
		var bad_serial := int(box.get_meta("serial"))
		var purse := host.gold()
		var snap: Dictionary = run.inventory_snapshot()
		_open(box, 1)
		check(host.offers_of(Props.payload_of(box), 1).is_empty() and not host._chest_paid.has(bad_serial),
			"malformed or legacy card/skill chest payload is rejected: " + str(bad_payload.payout))
		check(not host.choose_draft(1, bad_serial, 0, "broadhead").ok and host.gold() == purse
			and run.inventory_snapshot() == snap, "rejected payload spends nothing and mutates no inventory")
	# Supply & Gold Hoard chest pays elevated gold + bandages + potions immediately.
	var hoard := host._stand_reward_chest(
		{"surface": "", "tier": Mods.RARITY_UNCOMMON, "payout": Mods.PAYOUT_HOARD, "style": "chest", "mult": 1},
		1, host.stage.reward_point(0, 1, 2.5))
	var h_serial := int(hoard.get_meta("serial"))
	var g_before := host.gold()
	var b_before: int = game.warband.supply_count("bandage")
	var p_before: int = game.warband.supply_count("potion")
	_open(hoard, 1)
	check(host.prop_for_serial(h_serial) == null and host.gold() > g_before
		and game.warband.supply_count("bandage") > b_before and game.warband.supply_count("potion") > p_before,
		"Supply & Gold Hoard chest pays gold, bandages and potions immediately")
	# Re-opening a spent hoard chest pays nothing twice.
	var g_after := host.gold()
	host._open_chest(h_serial, run.body)
	check(host.gold() == g_after, "spent supply chest cannot pay twice")
	# Gear chests never drop makeshift starter weapons.
	var gear_chest := host._stand_reward_chest(
		{"surface": "", "tier": Mods.RARITY_RARE, "payout": Mods.PAYOUT_GEAR, "style": "chest", "mult": 1},
		1, host.stage.reward_point(0, 1, 4.0))
	var gear_map: Dictionary = Props.payload_of(gear_chest).get("gear", {})
	for uid: String in gear_map:
		var item_id := str(gear_map[uid].get("item_id", ""))
		check(item_id not in ["bow_twig", "hatchet_makeshift", "sword_makeshift", "dagger_ironwood"],
			"chest drops never roll makeshift starter weapon: " + item_id)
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
		if not check(not wares.is_empty(), "production Peddler stall has usable personal stock"): continue
		var idx := wares.find_custom(func(w): return str(w.get("tab", "")) == "gear" and not w.get("sold", false))
		if not check(idx >= 0, "Peddler stock includes PoE gear"): continue
		var ware: Dictionary = wares[idx]
		var quote := host.shop_quote(ware, peer)
		if peer == GUEST:
			var mirrored := guest.shop_wares_for(serial, peer)
			check(mirrored == wares and guest.shop_quote(mirrored[idx], peer) == quote,
				"guest receives exact host costs, rarities and quote identity")
		run.body.global_position = shop.global_position + Vector3.BACK
		var purse := host.gold()
		var inventory: Dictionary = run.inventory_snapshot()
		var altered := quote.duplicate()
		altered.price = int(quote.price) + 1
		check(not host.buy(serial, idx, peer, altered).ok and host.gold() == purse and run.inventory_snapshot() == inventory and not ware.get("sold", false),
			"altered purchase quote spends nothing and leaves stock price unchanged")
		check(host.shop_quote(ware, peer) == quote, "refusal does not reprice the ware")
		host._earn_gold(int(quote.price), run)
		purse = host.gold()
		check(host.buy(serial, idx, peer, quote).ok and host.gold() == purse - int(quote.price)
			and run.armor_piece(str(ware.piece.slot)) == ware.piece,
			"unchanged authoritative quote buys and equips the PoE piece at its exact cost")
		check(host.shop_quote(ware, peer) == quote and ware.get("sold", false),
			"successful purchase records a sale without rewriting the quoted price")
		if peer == GUEST:
			guest.apply_event({"t": "stock", "serial": serial, "peer": peer,
				"wares": stock[peer].duplicate(true), "field": host._floor_serial, "seed": host.run_seed})
			guest.apply_event(host._inventory_event(run))
			check(guest.shop_wares_for(serial, peer) == host.shop_wares_for(serial, peer),
				"guest's receipt preserves the sold ware and its host-authored price")
	game.roguelite_hud.close_all()


func _check_trading() -> void:
	var buyer = host.players[1]
	var other = host.players[GUEST]
	game.warband.award_gold(20000)
	var hud = game.roguelite_hud
	# Verify entry camp Peddler + Lectern + uncapped level-scaled rerolls + Forge across floors.
	var prev_floor_base := 0
	for stop in [3, 6, 13]:
		check(host.admin_goto_level(stop).ok, "reach combat floor %d with entry camp" % stop)
		var shops := host._props.filter(func(p): return Props.prop_kind(p) == Props.PEDDLER)
		var lecterns := host._props.filter(func(p): return Props.prop_kind(p) == Props.LECTERN)
		if not check(shops.size() == 1 and lecterns.size() == 1, "floor %d stands both Peddler and Lectern" % stop): return
		var stall: Node3D = shops[0]
		var serial := int(stall.get_meta("serial"))
		buyer.body.global_position = stall.global_position + Vector3.BACK
		other.body.global_position = stall.global_position + Vector3.BACK + Vector3.RIGHT
		var q0 := host.reroll_quote(serial, 1, true)
		var expected_base := Director.reroll_price(stop, 0)
		check(int(q0.price) == expected_base and expected_base > prev_floor_base,
			"floor %d resets reroll base to level-scaled %d (> prev %d)" % [stop, expected_base, prev_floor_base])
		prev_floor_base = expected_base
		if stop == 6:
			# Verify uncapped escalating reroll progression on floor 6!
			var cash := host.gold()
			check(host.reroll(serial, 1, q0).ok and host.gold() == cash - int(q0.price), "first reroll pays level-scaled base fee")
			var q1 := host.reroll_quote(serial, 1, true)
			check(int(q1.price) == Director.reroll_price(stop, 1) and int(q1.price) > int(q0.price),
				"second reroll rises strictly to %d" % int(q1.price))
			check(not host.reroll(serial, 1, q0).ok, "replaying stale reroll quote is refused")
			check(host.reroll(serial, 1, q1).ok, "second reroll succeeds")
			var q2 := host.reroll_quote(serial, 1, true)
			check(int(q2.price) == Director.reroll_price(stop, 2) and int(q2.price) > int(q1.price),
				"third reroll rises strictly to %d" % int(q2.price))
			check(host.reroll(serial, 1, q2).ok, "third reroll succeeds")
			var q3 := host.reroll_quote(serial, 1, true)
			check(int(q3.price) == Director.reroll_price(stop, 3) and int(q3.price) > int(q2.price),
				"fourth reroll keeps rising uncapped to %d" % int(q3.price))
			# Verify Forge weapon upgrade (+0 -> +1) and reforge on host.
			var up: Dictionary = host.forge_upgrade(1)
			check(up.get("ok", false) and GearStats.upgrade_level(buyer.weapon_piece) == 1,
				"Forge upgrades equipped weapon to +1")
			var rf: Dictionary = host.forge_reforge(1)
			check(rf.get("ok", false) and GearStats.upgrade_level(buyer.weapon_piece) == 1,
				"Forge reforge keeps +1 upgrade level")
			# Verify Skill Point spending (no gold buying/refunds) + guest replica sync.
			var gold_pre_sp: int = host.gold()
			check(not host.lectern_buy(GUEST, "fire_power").get("ok", false) and host.gold() == gold_pre_sp,
				"gold cannot buy undiscovered skill node for guest")
			other.grant_skill_points(2)
			var lec_buy: Dictionary = other.discover_and_grant_node("fire_power")
			check(lec_buy.get("ok", false) and int(other.lectern_ranks.get("fire_power", 0)) == 1,
				"guest discovers node with Skill Point")
			var lec_up: Dictionary = host.lectern_buy(GUEST, "fire_power")
			check(lec_up.get("ok", false) and int(other.lectern_ranks.get("fire_power", 0)) == 2 and host.gold() == gold_pre_sp,
				"guest ranks up discovered node with bonus SP and 0 gold spent")
			guest._floor_serial = host._floor_serial
			guest.apply_event(host._inventory_event(other))
			check(int(guest.players[GUEST].lectern_ranks.get("fire_power", 0)) == 2
				and guest.players[GUEST].skill_points_earned == other.skill_points_earned,
				"guest replica mirrors skill ranks and earned SP")
			var lec_ref: Dictionary = host.lectern_refund(GUEST, "fire_power")
			check(not lec_ref.get("ok", false),
				"skill tree refunds are disabled")
	hud.close_all()
