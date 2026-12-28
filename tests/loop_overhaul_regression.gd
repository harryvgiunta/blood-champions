extends SceneTree
## Integration test for the ARPG roguelite loop overhaul:
## - Single forward gate per cleared floor (no 3-gate board, no market portal)
## - Entry Peddler + Lectern on every combat & boss floor
## - Random opt-in Risk Shrine ambush + bonus Risk Chest on clear
## - Chests drop gold + bandages + potions + PoE gear (equip OR sell, no upgrade cards)
## - Gentle capped linear reroll fee (15 -> 25 -> 35 max)
## - Peddler WEAPONS / GEAR / SUPPLIES tabs & mid-run weapon pivot
## - Lectern gold spending & hotkey binding live through RunDirector
## - Screech bat nerfs & rare fountains & longer floor scaling

const WorldScene = preload("res://scenes/warband_world.tscn")
const Director = preload("res://scripts/roguelite/run_director.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const GearStats = preload("res://scripts/roguelite/gear_stats.gd")
const FlyingMob = preload("res://scripts/flying_mob.gd")
const RelicPosts = preload("res://scripts/roguelite/relic_posts.gd")
const RelicEffects = preload("res://scripts/roguelite/relic_effects.gd")
const StaffInk = preload("res://scripts/staff_ink.gd")
const PassiveCard = preload("res://scripts/warband/skill_card.gd")
const ShopStock = preload("res://scripts/roguelite/shop_stock.gd")
const GearCompare = preload("res://scripts/ui/gear_compare.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const SkillRunner = preload("res://scripts/skills/skill_runner.gd")
const Traits = preload("res://scripts/attack_traits.gd")
const LecternTree = preload("res://scripts/roguelite/lectern_tree.gd")
const ProcEngine = preload("res://scripts/roguelite/proc_engine.gd")
const MobArchetypes = preload("res://scripts/roguelite/elites/mob_archetypes.gd")
const CorpseHold = preload("res://scripts/corpse_hold.gd")

var failures := 0
var checks := 0


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("FAIL: " + msg)


func _run() -> void:
	_check_static_tuning()
	var flow = root.get_node("GameFlow")
	flow.active = false
	flow.world_start = "town"
	var world = WorldScene.instantiate()
	root.add_child(world)
	for _i in 1800:
		if world.controller != null and not world.bodies.is_empty(): break
		await physics_frame
	var d = world.roguelite
	_check(d != null, "RunDirector exists on world")
	if d == null:
		quit(1)
		return

	# Ensure host purse has gold for Peddler & Lectern tests.
	seed(777)
	d.start_run()
	world.warband.award_gold(2500)
	for _i in 6:
		await physics_frame
	_check(d.run_active and d.level == 1, "run started on floor 1")

	# 1. Mid-way Peddler + Lectern on floor 1, and NO Risk Shrine while floor is still active
	var peddler: Node3D = null
	var lectern: Node3D = null
	var shrine: Node3D = null
	for prop in d._props:
		match Props.prop_kind(prop):
			Props.PEDDLER: peddler = prop
			Props.LECTERN: lectern = prop
			Props.RISK_SHRINE: shrine = prop
	_check(peddler != null, "Peddler spawns on floor 1")
	_check(lectern != null, "Lectern spawns on floor 1")
	_check(shrine == null, "Risk Shrine does NOT spawn while floor 1 is still in combat")
	if peddler != null and lectern != null:
		var mid_pt: Vector3 = d.stage.midway_point()
		var entry_pt: Vector3 = d.stage.entry_posts(1)[0]
		_check(d.stage.contains(peddler.global_position) and d.stage.contains(lectern.global_position),
			"mid-way Peddler and Lectern stand on valid walkable ground")
		_check(peddler.global_position.distance_to(mid_pt) <= 6.5 and lectern.global_position.distance_to(mid_pt) <= 6.5,
			"Peddler and Lectern stand at the mid-way hub (dist=%.1fm, %.1fm)" % [
				peddler.global_position.distance_to(mid_pt), lectern.global_position.distance_to(mid_pt)])
		_check(peddler.global_position.distance_to(entry_pt) > 15.0 and lectern.global_position.distance_to(entry_pt) > 15.0,
			"Peddler and Lectern are placed mid-way through the floor, not at Entry")

	# Check Peddler tabs & capped reroll fee
	var p_serial := int(peddler.get_meta("serial"))
	var wares: Array = d.shop_wares_for(p_serial, 1)
	var has_wep := false
	var has_gear := false
	var has_sup := false
	var wep_idx := -1
	for i in wares.size():
		var tab := str(wares[i].get("tab", ""))
		if tab == "weapons":
			has_wep = true
			if wep_idx < 0: wep_idx = i
		elif tab == "gear":
			has_gear = true
		elif tab == "supplies":
			has_sup = true
	_check(has_wep and has_gear and has_sup, "Peddler carries weapons, gear, and supplies tabs")

	# Move player next to Peddler to test reroll fee & mid-run weapon buy
	var run = d.players[1]
	run.body.global_position = peddler.global_position + Vector3(0, 0, 1.2)
	var q0: Dictionary = d.reroll_quote(p_serial, 1, true)
	_check(int(q0.price) == Director.reroll_price(1, 0), "first Floor 1 reroll costs %dg (got %d)" % [Director.reroll_price(1, 0), int(q0.get("price", -1))])
	_check(bool(d.reroll(p_serial, 1, q0).ok), "first reroll succeeds")
	var q1: Dictionary = d.reroll_quote(p_serial, 1, true)
	_check(int(q1.price) == Director.reroll_price(1, 1) and int(q1.price) > int(q0.price),
		"second reroll rises to %dg (got %d)" % [Director.reroll_price(1, 1), int(q1.get("price", -1))])
	_check(bool(d.reroll(p_serial, 1, q1).ok), "second reroll succeeds")
	var q2: Dictionary = d.reroll_quote(p_serial, 1, true)
	_check(int(q2.price) == Director.reroll_price(1, 2) and int(q2.price) > int(q1.price),
		"third reroll rises to %dg (got %d)" % [Director.reroll_price(1, 2), int(q2.get("price", -1))])
	_check(bool(d.reroll(p_serial, 1, q2).ok), "third reroll succeeds")
	var q3: Dictionary = d.reroll_quote(p_serial, 1, true)
	_check(int(q3.price) == Director.reroll_price(1, 3) and int(q3.price) > int(q2.price),
		"fourth reroll keeps rising uncapped to %dg (got %d)" % [Director.reroll_price(1, 3), int(q3.get("price", -1))])
	_check(Director.reroll_price(15, 0) > Director.reroll_price(5, 0) and Director.reroll_price(5, 0) > Director.reroll_price(1, 0)
		and Director.reroll_price(25, 4) > Director.reroll_price(25, 3),
		"reroll cost scales strongly with floor level and never caps")
	var rf_piece := {"slot": GearStats.WEAPON_SLOT, "item_id": "sword_short", "level": 1, "reforge_count": 0}
	var rf0 := GearStats.reforge_cost(rf_piece, 1)
	rf_piece["reforge_count"] = 3
	var rf3 := GearStats.reforge_cost(rf_piece, 1)
	var rf3_l15 := GearStats.reforge_cost(rf_piece, 15)
	_check(rf3 > rf0 and rf3_l15 > rf3,
		"Forge reforge cost rises uncapped per reforge and scales with floor level (%d < %d < %d)" % [rf0, rf3, rf3_l15])
	# Verify Peddler Lectern tree upgrades: more items, rarer armor, cheaper/free rerolls, Unique showcase, Forge discount & sell bonus!
	var base_weps_n: int = ShopStock.weapons(run, 5, 1, 99, 0).size()
	var base_gear_n: int = ShopStock.gear(run, 5, 99, 0, 1).size()
	var base_sell: int = run.sell_price_of(rf_piece)
	var base_up_cost: int = run.forge_upgrade_cost(rf_piece)
	run.lectern_ranks["peddler_haggle"] = 3
	run.lectern_ranks["peddler_reroll_cut"] = 3
	run.lectern_ranks["peddler_more_weapons"] = 2
	run.lectern_ranks["peddler_more_gear"] = 2
	run.lectern_ranks["peddler_free_roll"] = 1
	run.lectern_ranks["peddler_fine_armor"] = 3
	run.lectern_ranks["peddler_forge_deal"] = 2
	run.lectern_ranks["peddler_broker"] = 2
	run.lectern_ranks["ks_royal_vault"] = 1
	run.apply_stats()
	var up_weps: Array = ShopStock.weapons(run, 5, 1, 99, 0)
	var up_gear: Array = ShopStock.gear(run, 5, 99, 0, 1)
	_check(up_weps.size() == base_weps_n + 2 and up_gear.size() == base_gear_n + 2,
		"Peddler tree adds +2 weapons and +2 armor/jewelry to Peddler stock (%d->%d wep, %d->%d gear)" % [base_weps_n, up_weps.size(), base_gear_n, up_gear.size()])
	var has_unique_showcase := false
	for w in up_weps:
		if str(w.get("rarity", "")) == GearStats.RARITY_UNIQUE:
			has_unique_showcase = true
			break
	_check(has_unique_showcase, "Royal Vault guarantees a Chase Unique showcase in Peddler weapons")
	var saved_rolls: Vector2i = d._shop_rolls.get(run.player_id, Vector2i.ZERO)
	d._shop_rolls[run.player_id] = Vector2i.ZERO
	var q_free: Dictionary = d.reroll_quote(p_serial, 1, true)
	d._shop_rolls[run.player_id] = Vector2i(0, 1)
	var q_disc: Dictionary = d.reroll_quote(p_serial, 1, true)
	d._shop_rolls[run.player_id] = saved_rolls
	_check(int(q_free.price) == 0 and int(q_disc.price) < Director.reroll_price(1, 0),
		"Peddler tree grants FREE first reroll (0g) and discounts subsequent rerolls (%dg < %dg)" % [int(q_disc.price), Director.reroll_price(1, 0)])
	_check(run.sell_price_of(rf_piece) > base_sell and run.forge_upgrade_cost(rf_piece) < base_up_cost,
		"Peddler tree boosts gear sell gold (%d->%d) and discounts Forge costs (%d->%d)" % [base_sell, run.sell_price_of(rf_piece), base_up_cost, run.forge_upgrade_cost(rf_piece)])
	for pk in ["peddler_haggle", "peddler_reroll_cut", "peddler_more_weapons", "peddler_more_gear",
			"peddler_free_roll", "peddler_fine_armor", "peddler_forge_deal", "peddler_broker", "ks_royal_vault"]:
		run.lectern_ranks.erase(pk)
	run.apply_stats()

	# Buy a weapon from Peddler to pivot build mid-run
	var refreshed: Array = d.shop_wares_for(p_serial, 1)
	var buy_idx := -1
	for i in refreshed.size():
		if str(refreshed[i].get("tab", "")) == "weapons":
			buy_idx = i
			break
	_check(buy_idx >= 0, "weapon still stocked after rerolls")
	var bought_piece: Dictionary = refreshed[buy_idx].piece.duplicate(true)
	var buy_res: Dictionary = d.buy(p_serial, buy_idx, 1, d.shop_quote(refreshed[buy_idx], 1))
	_check(bool(buy_res.ok), "Peddler weapon purchase succeeds: %s" % str(buy_res.get("message", "")))
	_check(run.weapon_id == str(bought_piece.item_id) and run.body.rig.held_main_id == str(bought_piece.item_id),
		"weapon swapped on runner and rig after Peddler buy")
	_check(str(run.weapon_piece.get("uid", "")) == str(bought_piece.get("uid", "")),
		"runner holds the purchased weapon_piece roll")

	# Verify I Inventory (WarbandPaperdoll) shows the bought weapon's rolled name, rarity, and stats
	var host_pid: int = world.controller.player_for_peer(1)
	world.paperdoll.open(host_pid)
	await process_frame
	var main_slot_row: Dictionary = world.paperdoll.slot_rows.get("main", {})
	var main_tile = main_slot_row.get("button")
	_check(not main_slot_row.is_empty() and main_tile != null, "paperdoll has Main Hand slot tile")
	if main_tile != null:
		var entry: Dictionary = main_tile.entry
		_check(str(entry.get("name", "")) == GearStats.display_name(run.weapon_piece),
			"paperdoll Main Hand displays rolled weapon name (%s vs %s)" % [str(entry.get("name", "")), GearStats.display_name(run.weapon_piece)])
		_check(not str(entry.get("status", "")).is_empty() and str(entry.get("source", "")) == "run_worn",
			"paperdoll Main Hand displays rolled weapon stats as run_worn")
		_check(str(main_slot_row.get("run_piece", {}).get("uid", "")) == str(bought_piece.get("uid", "")),
			"paperdoll Main Hand tracks rolled run_piece")

	# Buy a SECOND weapon (staff -> non-staff swap) and verify:
	# 1. Previous rolled weapon is stashed in Carried (run_pack_rows), not deleted!
	# 2. Swapping from a staff to a non-staff clears stale staff RMB default spell!
	# 3. Buying a rolled weapon of the SAME base item_id updates weapon_piece & paperdoll!
	var staff_roll := {
		"uid": "test_staff_roll_1", "slot": "main", "set": -1, "item_id": "staff_fire",
		"name": "Ashen Ember Staff", "base_name": "Ember Staff", "level": 2, "tier": 1,
		"rarity": "epic", "upgrade_level": 0, "stats": {"fire_damage_mult": 0.24, "cast_speed_mult": 0.14},
		"grants": {"fireball": 1}, "skill_bonus": {"fire_nova": 2},
	}
	var staff_roll_2 := {
		"uid": "test_staff_roll_2", "slot": "main", "set": -1, "item_id": "staff_fire",
		"name": "Sunflare Spire", "base_name": "Sunflare Spire", "level": 2, "tier": 1,
		"rarity": GearStats.RARITY_UNIQUE, "unique": true, "upgrade_level": 0,
		"flavor": "A sliver of noon trapped in blackened oak.",
		"stats": {"fire_damage_mult": 0.35, "spell_damage_mult": 0.18},
		"grants": {"fireball": 2}, "skill_bonus": {"meteor": 2},
	}
	var bow_roll := {
		"uid": "test_bow_roll_1", "slot": "main", "set": -1, "item_id": "bow_long",
		"name": "Cruel Longbow", "base_name": "Longbow", "level": 2, "tier": 1,
		"rarity": "rare", "upgrade_level": 0, "stats": {"local_phys_pct": 0.32, "arrow_damage_mult": 0.18},
	}
	d.shop_wares[p_serial][1] = [
		{"id": staff_roll.uid, "name": staff_roll.name, "kind": "weapon", "tab": "weapons", "piece": staff_roll, "rarity": "epic", "list_price": 120, "price": 120},
		{"id": staff_roll_2.uid, "name": staff_roll_2.name, "kind": "weapon", "tab": "weapons", "piece": staff_roll_2, "rarity": GearStats.RARITY_UNIQUE, "list_price": 180, "price": 180},
		{"id": bow_roll.uid, "name": bow_roll.name, "kind": "weapon", "tab": "weapons", "piece": bow_roll, "rarity": "rare", "list_price": 140, "price": 140},
	]
	var sr1: Dictionary = d.buy(p_serial, 0, 1, d.shop_quote(d.shop_wares[p_serial][1][0], 1))
	_check(bool(sr1.ok) and run.weapon_id == "staff_fire" and run.body.skill_for_slot("rmb") == "fireball",
		"buying Ember Staff equips it and binds Fireball to RMB")
	_check(run.packed_armor.has(str(bought_piece.uid)),
		"displaced previous rolled weapon moves cleanly into Carried pack")
	var sr2: Dictionary = d.buy(p_serial, 1, 1, d.shop_quote(d.shop_wares[p_serial][1][1], 1))
	_check(bool(sr2.ok) and str(run.weapon_piece.get("uid", "")) == staff_roll_2.uid,
		"buying a same-base Unique Ember Staff replaces weapon_piece cleanly")
	world.paperdoll.refresh()
	var u_entry: Dictionary = world.paperdoll.slot_rows.main.button.entry
	_check(str(u_entry.get("name", "")) == "Sunflare Spire" and str(u_entry.get("rarity", "")) == "unique"
		and str(u_entry.get("status", "")).contains("+2 to Meteor") and world.paperdoll.run_pack_rows.has(staff_roll.uid),
		"paperdoll updates on same-base weapon swap with Unique name, rarity, +skill bonus, and stashed old staff")
	_check(d.sale_price("unique") > 0, "dropped Uniques have a non-zero sell price")
	var br1: Dictionary = d.buy(p_serial, 2, 1, d.shop_quote(d.shop_wares[p_serial][1][2], 1))
	_check(bool(br1.ok) and run.weapon_id == "bow_long" and run.body.rig.weapon == "bow" and not run.body.rig.staff_active,
		"buying Longbow replaces staff cleanly on runner and 3D rig")
	_check(run.body.skill_for_slot("rmb") == "",
		"swapping from Ember Staff to Longbow clears stale staff-only RMB spell")
	# Re-equip stashed Sunflare Spire from Carried via inventory_action, then unequip it cleanly
	var eq_back: Dictionary = d.inventory_action(1, "equip", "run_pack", staff_roll_2.uid, bow_roll.uid)
	_check(bool(eq_back.ok) and str(run.weapon_piece.get("uid", "")) == staff_roll_2.uid and run.packed_armor.has(bow_roll.uid),
		"re-equipping a stashed weapon from Carried swaps it with the equipped weapon")
	var uneq: Dictionary = d.inventory_action(1, "unequip", "run_worn", "main", staff_roll_2.uid)
	_check(bool(uneq.ok) and run.packed_armor.has(staff_roll_2.uid) and run.weapon_id == run._roster_main_id,
		"unequipping a rolled weapon returns it to Carried and restores starter weapon")
	# Re-equip bow_roll for subsequent Forge checks
	_check(bool(d.inventory_action(1, "equip", "run_pack", bow_roll.uid, run.weapon_id).ok),
		"re-equipping bow_roll succeeds before Forge checks")
	world.paperdoll.close()

	# Verify Active Hotkey Bar keycap badges (RMB, F, G, 1..4) and Lectern bound_slots
	var rhud = world.roguelite_hud
	_check(bool(d.lectern_buy(1, "fireball").ok) and bool(d.lectern_buy(1, "fire_nova").ok),
		"unlocking Fireball and Fire Nova at Lectern succeeds")
	_check(run.body.skill_for_slot("f") == "fireball" or run.body.skill_for_slot("f") == "fire_nova",
		"unlocked active skill auto-binds to F")
	_check(bool(d.lectern_bind(1, "f", "fire_nova").ok), "binding Fire Nova to F succeeds")
	run.body.bind_skill_slot("g", "")
	rhud._refresh_weapon_and_hotkeys(run)
	await process_frame
	_check(rhud._hotkey_bar.visible, "ActiveHotkeyBar is visible during run")
	var f_widget: Dictionary = rhud._hotkey_widgets.get("f", {})
	var f_cap: Label = f_widget.get("cap")
	var f_rank: Label = f_widget.get("rank")
	_check(f_cap != null and f_cap.visible and f_cap.text == "F" and f_cap.size.x >= 18.0 and f_cap.size.y >= 16.0
		and f_cap.has_theme_stylebox_override("normal"),
		"F hotkey badge renders as a styled, visible keycap pill (size=%s)" % str(f_cap.size if f_cap else Vector2.ZERO))
	_check(f_rank != null and f_rank.visible and f_rank.text == "L1",
		"F slot rank badge shows L1 cleanly alongside the F keycap")
	var g_widget: Dictionary = rhud._hotkey_widgets.get("g", {})
	var g_rank: Label = g_widget.get("rank")
	_check(g_rank != null and not g_rank.visible, "empty G slot hides its rank badge while keeping its G keycap visible")
	var lstate: Dictionary = rhud._lectern._tree_state()
	_check(str(lstate.get("bound_slots", {}).get("fire_nova", "")) == "F",
		"Lectern tree canvas receives bound hotkey badge F for Fire Nova")
	_check(bool(d.lectern_refund(1, "fire_nova").ok) and bool(d.lectern_refund(1, "fireball").ok),
		"refunding Fire Nova and Fireball leaves F/G empty before next checks")
	world.warband.award_gold(1500)

	# 2. Lectern buying, 70% refund & binding live through RunDirector
	for _r in 5:
		var rj: Dictionary = d.lectern_buy(1, "extra_jump")
		_check(bool(rj.ok), "extra_jump purchase succeeded")
	var rfly: Dictionary = d.lectern_buy(1, "fly")
	_check(bool(rfly.ok), "fly unlocked after extra_jump Lv5")
	var blocked_ref: Dictionary = d.lectern_refund(1, "extra_jump")
	_check(not bool(blocked_ref.ok), "cannot refund extra_jump while fly depends on it")
	var rbind: Dictionary = d.lectern_bind(1, "1", "fly")
	_check(bool(rbind.ok) and run.body.skill_for_slot("1") == "fly", "fly bound to hotkey 1")
	var gold_pre_ref: int = world.warband.gold()
	var ok_ref: Dictionary = d.lectern_refund(1, "fly")
	_check(bool(ok_ref.ok) and world.warband.gold() > gold_pre_ref, "refunding leaf node returns gold")
	_check(run.body.skill_for_slot("1") == "", "refunding leaf node clears its hotkey binding")
	# Re-buy fly (auto-binds to first empty slot F), then re-bind to 1 for snapshot check.
	_check(bool(d.lectern_buy(1, "fly").ok), "can re-buy fly after refund")
	_check(run.body.skill_for_slot("f") == "fly", "re-bought active skill auto-binds to first empty slot")
	_check(bool(d.lectern_bind(1, "1", "fly").ok), "can re-bind fly to hotkey 1")

	# 2b. Peddler Forge upgrade (+0 -> +1 -> +2) & reforge live through RunDirector
	var fg1: Dictionary = d.forge_upgrade(1)
	_check(bool(fg1.ok) and GearStats.upgrade_level(run.weapon_piece) == 1, "Forge upgrades weapon to +1")
	var fg2: Dictionary = d.forge_upgrade(1)
	_check(bool(fg2.ok) and GearStats.upgrade_level(run.weapon_piece) == 2, "Forge upgrades weapon to +2")
	if not bool(run.weapon_piece.get("unique", false)):
		var rf: Dictionary = d.forge_reforge(1)
		_check(bool(rf.ok) and GearStats.upgrade_level(run.weapon_piece) == 2, "Forge reforge preserves +2")

	# 2c. Pity pivot drop: starting melee triggers a high-tier non-melee pivot weapon in chest!
	d._floors_since_pivot = 3
	var p_offers: Dictionary = d._gear_offers(1, "common", false)
	var saw_pivot := false
	for k in p_offers:
		var pc: Dictionary = p_offers[k]
		if str(pc.get("slot", "")) == GearStats.WEAPON_SLOT and bool(pc.get("pivot", false)):
			saw_pivot = true
	_check(saw_pivot, "pity director guarantees a build-pivot weapon offer after dry streak")

	# 3. Single forward gate contracts (no 3-gate choices)
	for nxt in [2, 5, 10, 11, 20, 21, 30]:
		var contracts: Array = d._gate_contracts(nxt)
		_check(contracts.size() == 1, "floor %d has exactly 1 forward gate (got %d)" % [nxt, contracts.size()])

	# 4. Reward chests only appear every 5 levels (floors 5, 10, 15, 20, 25, 30)
	for lvl in range(1, 31):
		_check(Director.is_reward_chest_level(lvl) == (lvl % 5 == 0),
			"is_reward_chest_level(%d) matches every-5-levels rule" % lvl)

	# Base Risk Shrine chance is 35% & Blood Arena chance is 25% before Portals tree investment.
	_check(is_equal_approx(d.RISK_SHRINE_CHANCE, 0.35) and is_equal_approx(d.effective_risk_shrine_chance(), 0.35),
		"base Risk Shrine spawn chance is 35%% before Portals tree investment (got %.2f)" % d.effective_risk_shrine_chance())
	_check(is_equal_approx(d.BLOOD_ARENA_PORTAL_CHANCE, 0.25) and is_equal_approx(d.effective_blood_arena_chance(), 0.25),
		"base Blood Arena spawn chance is 25%% before Portals tree investment (got %.2f)" % d.effective_blood_arena_chance())
	# Temporarily grant Shrine Keeper keystone for deterministic portal-side Risk Shrine layout tests.
	run.lectern_ranks["ks_shrine_keeper"] = 1
	run.apply_stats()
	_check(is_equal_approx(d.effective_risk_shrine_chance(), 1.0),
		"Shrine Keeper keystone raises Risk Shrine spawn chance to 100%% (got %.2f)" % d.effective_risk_shrine_chance())
	# Clear floor 1 without Risk Shrine -> 0 reward chests, forward gate opens immediately
	d._free_mobs()
	d._clear_level()
	var f1_chests := 0
	var f1_portals := 0
	var f1_shrines := 0
	var f1_portal_node: Node3D = null
	var f1_shrine_node: Node3D = null
	for prop in d._props:
		var k := Props.prop_kind(prop)
		if k == "chest": f1_chests += 1
		elif k == "portal":
			f1_portals += 1
			if not bool(Props.payload_of(prop).get("blood_arena", false)):
				f1_portal_node = prop
		elif k == Props.RISK_SHRINE:
			f1_shrines += 1
			f1_shrine_node = prop
	_check(f1_chests == 0 and f1_portals >= 1 and f1_portal_node != null and d._opened.has("chest"),
		"non-milestone floor 1 clear stands 0 reward chests and reveals the forward gate immediately (chests=%d portals=%d)" % [f1_chests, f1_portals])
	_check(f1_shrines == 1 and f1_shrine_node != null and f1_portal_node != null
		and f1_shrine_node.global_position.distance_to(f1_portal_node.global_position) <= 9.5,
		"post-clear floor 1 stands a Risk Shrine right beside the exit portal (count=%d, dist=%.1fm)" % [
			f1_shrines, f1_shrine_node.global_position.distance_to(f1_portal_node.global_position) if (f1_shrine_node != null and f1_portal_node != null) else -1.0])

	# Enter milestone floor 5: NO Risk Shrine at start; clears -> milestone chest -> portals + portal Risk Shrine -> Risk Chest
	d._enter_level(5, 0, "wilderness", {}, null)
	peddler = null
	shrine = null
	for prop in d._props:
		match Props.prop_kind(prop):
			Props.PEDDLER: peddler = prop
			Props.RISK_SHRINE: shrine = prop
	if peddler != null:
		p_serial = int(peddler.get_meta("serial"))
	_check(shrine == null, "milestone floor 5 has NO Risk Shrine before clear")

	# Clear floor 5 and verify milestone chest = gold + bandages/potions + PoE gear (no Risk Shrine until portal opens)
	var bandages_before: int = world.warband.supply_count("bandage")
	var gold_before: int = world.warband.gold()
	d._free_mobs()
	d._clear_level()
	var chests: Array = []
	var shrine_before_gate: Node3D = null
	for prop in d._props:
		var pk := Props.prop_kind(prop)
		if pk == "chest":
			chests.append(prop)
		elif pk == Props.RISK_SHRINE:
			shrine_before_gate = prop
	_check(chests.size() >= 1, "cleared milestone floor 5 stands its main Reward Chest (got %d)" % chests.size())
	_check(shrine_before_gate == null, "Risk Shrine waits until portals open after milestone chest is claimed")

	var first_chest: Node3D = chests[0]
	var c1_payload := Props.payload_of(first_chest)
	_check(str(c1_payload.get("offer_kind", "")) == "gear", "chest offers gear, not upgrade/skill cards")
	_check((c1_payload.get("gear", {}) as Dictionary).size() == 3, "chest rolls 3 PoE gear pieces")

	# Open & sell offer immediately on chest 1 -> reveals forward portal + portal-side Risk Shrine
	run.body.global_position = first_chest.global_position + Vector3(0, 0, 1.0)
	var c1_serial := int(first_chest.get_meta("serial"))
	d._open_chest(c1_serial, run.body)
	_check(world.warband.supply_count("bandage") > bandages_before, "opening chest grants bandages")
	_check(world.warband.gold() > gold_before, "opening chest grants gold")
	var c1_offers: Array = d._offers_for(c1_serial, 1)
	var gold_mid: int = world.warband.gold()
	var sell_res: Dictionary = d.sell_chest_offer(1, c1_serial, 0, str(c1_offers[0]))
	_check(bool(sell_res.ok), "instant chest sell succeeded")
	_check(world.warband.gold() > gold_mid, "instant chest sell credited gold")

	var portals := 0
	var market_portals := 0
	var f5_portal: Node3D = null
	shrine = null
	for prop in d._props:
		var pk2 := Props.prop_kind(prop)
		if pk2 == "portal":
			var pp := Props.payload_of(prop)
			if bool(pp.get("market", false)):
				market_portals += 1
			elif not bool(pp.get("blood_arena", false)):
				portals += 1
				f5_portal = prop
		elif pk2 == Props.RISK_SHRINE:
			shrine = prop
	_check(portals == 1, "exactly 1 forward portal revealed after clearing milestone chest (got %d)" % portals)
	_check(market_portals == 0, "no separate market portal spawned")
	_check(shrine != null and f5_portal != null and shrine.global_position.distance_to(f5_portal.global_position) <= 9.5,
		"portal-side Risk Shrine spawns beside the revealed floor 5 exit portal")

	# Activate portal-side Risk Shrine -> empowers NEXT level (Floor 6) without sealing Floor 5 portal
	var mobs_on_f5: int = d._mobs.size()
	d._activate_risk_shrine(int(shrine.get_meta("serial")), run.body)
	_check(d._pending_risk_mult >= 2 and d.level_cleared and d._mobs.size() == mobs_on_f5,
		"portal Risk Shrine empowers the next floor (%dx) without spawning an ambush on the cleared floor" % d._pending_risk_mult)
	var chosen_mult: int = d._pending_risk_mult
	# Step through portal into Floor 6 -> Floor 6 is now a 2x-5x risk floor!
	d.advance_level()
	_check(d.level == 6 and d._risk_shrine_active and d._risk_mult == chosen_mult and d._pending_risk_mult == 0,
		"entering the empowered portal carries %dx Risk Shrine into Floor 6" % chosen_mult)
	peddler = null
	for prop in d._props:
		if Props.prop_kind(prop) == Props.PEDDLER:
			peddler = prop
			p_serial = int(prop.get_meta("serial"))
			break
	d._free_mobs()
	d._clear_level()
	var second_chest: Node3D = null
	var risk_chests := 0
	for prop in d._props:
		if Props.prop_kind(prop) == "chest" and bool(Props.payload_of(prop).get("risk", false)):
			second_chest = prop
			risk_chests += 1
	_check(risk_chests == 1 and second_chest != null, "clearing the empowered Risk Floor 6 stands 1 Risk Shrine Chest (got %d)" % risk_chests)

	# Open & equip offer on the Risk Shrine Chest -> reveals Floor 7 portal AND a fresh portal Risk Shrine
	run.body.global_position = second_chest.global_position + Vector3(0, 0, 1.0)
	var c2_serial := int(second_chest.get_meta("serial"))
	d._open_chest(c2_serial, run.body)
	var c2_offers: Array = d._offers_for(c2_serial, 1)
	var equip_res: Dictionary = d.choose_draft(1, c2_serial, 0, str(c2_offers[0]))
	_check(bool(equip_res.ok), "Risk Shrine chest gear equip succeeded: %s" % str(equip_res.get("message", "")))

	# Also confirm HUD opens Lectern visual graph (branch + ALL constellation) & Forge tab cleanly
	if world.get("roguelite_hud") != null:
		world.roguelite_hud.open_lectern()
		_check(world.roguelite_hud.open_panels(), "Lectern panel opens cleanly")
		_check(world.roguelite_hud._lectern._branch == LecternTree.branch_for_weapon(run.weapon_id),
			"Lectern opens to the held weapon's branch (%s -> %s)" % [run.weapon_id, world.roguelite_hud._lectern._branch])
		world.roguelite_hud._lectern._select_branch("all")
		_check(world.roguelite_hud._lectern._canvas.visible_nodes.size() >= 115, "ALL constellation renders all 115+ nodes")
		world.roguelite_hud.close_all()
		var saved_wep: Dictionary = run.weapon_piece.duplicate(true)
		var bone_test := {"uid": "test_lectern_bone", "slot": "main", "set": -1, "item_id": "staff_bone",
			"name": "Bone Staff", "level": 1, "tier": 1, "rarity": "common", "stats": {}}
		run.equip_weapon_piece(bone_test, false)
		world.roguelite_hud.open_lectern()
		_check(world.roguelite_hud._lectern._branch == "necromancy" and world.roguelite_hud._lectern._selected_id == "bone_spear",
			"holding staff_bone opens Lectern directly to Necromancy")
		world.roguelite_hud.close_all()
		var sword_test := {"uid": "test_lectern_sword", "slot": "main", "set": -1, "item_id": "sword_great",
			"name": "Greatsword", "level": 1, "tier": 1, "rarity": "common", "stats": {}}
		run.equip_weapon_piece(sword_test, false)
		world.roguelite_hud.open_lectern()
		_check(world.roguelite_hud._lectern._branch == "martial",
			"holding sword_great opens Lectern directly to Martial")
		world.roguelite_hud.close_all()
		run.equip_weapon_piece(saved_wep, false)
		var shud = world.roguelite_hud
		if peddler != null:
			run.body.global_position = peddler.global_position + Vector3(0, 0, 1.2)
		shud.open_shop(p_serial, d.shop_wares_for(p_serial, 1))
		for _f in 3: await process_frame
		var shop_panel: Control = shud._overlay.get_node("ShopPanel")
		var base_shop_rect: Rect2 = shop_panel.get_global_rect()
		var base_tab_rects := [
			shud._gear_button.get_global_rect(),
			shud._training_button.get_global_rect(),
			shud._forge_button.get_global_rect(),
			shud._supplies_button.get_global_rect(),
		]
		_check(shud._tab_sparkles.size() == 4,
			"Peddler attaches animated sparkle overlays to all 4 tabs")
		_check(shud._gear_button.text == "◆ WEAPONS ◆"
			and shud._tab_sparkles[shud.ShopPage.WEAPONS].selected
			and not shud._tab_sparkles[shud.ShopPage.GEAR].selected
			and not shud._tab_sparkles[shud.ShopPage.FORGE].selected
			and not shud._tab_sparkles[shud.ShopPage.SUPPLIES].selected,
			"Peddler highlights selected Weapons tab while sparkling unselected tabs")
		var fx_before: float = shud._tab_fx_time
		shud._process(0.25)
		_check(shud._tab_fx_time > fx_before
			and is_equal_approx(shud._tab_sparkles[shud.ShopPage.GEAR].elapsed, shud._tab_fx_time),
			"Peddler sparkle animation clock advances live while shop is open")
		shud._turn_gear()
		for _f in 3: await process_frame
		_check(shop_panel.get_global_rect().is_equal_approx(base_shop_rect)
			and shud._gear_button.get_global_rect().is_equal_approx(base_tab_rects[0])
			and shud._training_button.get_global_rect().is_equal_approx(base_tab_rects[1])
			and shud._forge_button.get_global_rect().is_equal_approx(base_tab_rects[2])
			and shud._supplies_button.get_global_rect().is_equal_approx(base_tab_rects[3]),
			"switching to Gear keeps Peddler panel and tab buttons fixed in place")
		shud._turn_forge()
		for _f in 3: await process_frame
		_check(shud.open_panels(), "Peddler Forge tab opens cleanly")
		_check(shop_panel.get_global_rect().is_equal_approx(base_shop_rect)
			and shud._gear_button.get_global_rect().is_equal_approx(base_tab_rects[0])
			and shud._training_button.get_global_rect().is_equal_approx(base_tab_rects[1])
			and shud._forge_button.get_global_rect().is_equal_approx(base_tab_rects[2])
			and shud._supplies_button.get_global_rect().is_equal_approx(base_tab_rects[3]),
			"switching to Forge keeps Peddler panel and tab buttons fixed in place")
		_check(shud._forge_button.text == "◆ FORGE ◆"
			and shud._tab_sparkles[shud.ShopPage.FORGE].selected
			and shud._gear_button.text == "WEAPONS"
			and not shud._tab_sparkles[shud.ShopPage.WEAPONS].selected,
			"switching to Forge moves the active highlight cleanly and restores Weapons sparkles")
		shud._turn_supplies()
		for _f in 3: await process_frame
		_check(shop_panel.get_global_rect().is_equal_approx(base_shop_rect)
			and shud._gear_button.get_global_rect().is_equal_approx(base_tab_rects[0])
			and shud._training_button.get_global_rect().is_equal_approx(base_tab_rects[1])
			and shud._forge_button.get_global_rect().is_equal_approx(base_tab_rects[2])
			and shud._supplies_button.get_global_rect().is_equal_approx(base_tab_rects[3]),
			"switching to Supplies keeps Peddler panel and tab buttons fixed in place")
		_check(shud._supplies_button.text == "◆ SUPPLIES ◆"
			and shud._tab_sparkles[shud.ShopPage.SUPPLIES].selected
			and not shud._tab_sparkles[shud.ShopPage.FORGE].selected,
			"switching to Supplies highlights Supplies and restores Forge sparkles")
		shud.close_all()

	# Confirm scaling curves grow strictly monotonically across Forest -> Caves -> Sanctuary (ZERO Floor 11 dip!)
	d.stage_index = 0; d.wave = 1; d.level = 1
	var h1: float = d.depth_health()
	var dmg1: float = d.depth_damage()
	d.stage_index = 0; d.wave = 10; d.level = 10
	var h10: float = d.depth_health()
	d.stage_index = 1; d.wave = 1; d.level = 11
	var h11: float = d.depth_health()
	d.stage_index = 1; d.wave = 10; d.level = 20
	var h20: float = d.depth_health()
	d.stage_index = 2; d.wave = 10; d.level = 30
	var h30: float = d.depth_health()
	var dmg30: float = d.depth_damage()
	_check(h1 < h10 and h10 < h11 and h11 < h20 and h20 < h30 and h30 >= 7.5,
		"enemy depth_health scales strictly monotonically with zero Floor 11 dip (%.2f < %.2f < %.2f < %.2f < %.2f)" % [h1, h10, h11, h20, h30])
	_check(dmg1 < 1.0 and dmg30 >= 1.80,
		"enemy depth_damage starts gentler on Floor 1 (%.2fx) and climbs meaningfully to Floor 30 (%.2fx)" % [dmg1, dmg30])

	# 5. Multiplayer fairness, personal ownership & guest hotkey/weapon replication
	var guest_peer := 1234567890
	var guest_pid := int(world.warband.enlist_player("Lyra", [world.controller.player_for_peer(1)]))
	world.spawn_peer(guest_peer, guest_pid)
	d.peer_field_ready(guest_peer)
	_check(d.players.has(guest_peer), "guest peer joined live run cleanly")
	var host_snap: Dictionary = run.inventory_snapshot()
	_check(host_snap.has("hotkeys") and host_snap.hotkeys.extra.get("1", "") == "fly", "inventory snapshot replicates extra hotkeys")
	var g_run = d.players[guest_peer]
	var prev_f: String = run.body.skill_id
	run.body.bind_skill_slot("f", "meteor")
	d._dress_weapon(run.body, run.player_id, run.weapon_id)
	_check(run.body.skill_id == "meteor", "_dress_weapon preserves run-bound F skill during weapon swap")
	run.body.skill_id = prev_f
	# Guest has own independent Peddler stock
	_check(d.shop_wares.get(p_serial, {}).has(guest_peer), "late-joining guest receives personal Peddler stock")
	# Non-milestone floor 2 clear opens gate immediately with 0 reward chests
	d._enter_level(2, 0, "wilderness", {}, null)
	d._free_mobs()
	d._clear_level()
	var f2_chests := 0
	for prop in d._props:
		if Props.prop_kind(prop) == "chest": f2_chests += 1
	_check(f2_chests == 0 and d._owed_chests.is_empty() and d._opened.has("chest"),
		"non-milestone floor 2 clear stands 0 reward chests in co-op")
	# Advance to milestone floor 5 so both host and guest get fresh personal chests on clear
	d._enter_level(5, 0, "wilderness", {}, null)
	d._free_mobs()
	d._clear_level()
	var host_chest: Node3D = null
	var guest_chest: Node3D = null
	for prop in d._props:
		if Props.prop_kind(prop) == "chest":
			var owner := int(Props.payload_of(prop).get("owner", 0))
			if owner == 1 and host_chest == null: host_chest = prop
			elif owner == guest_peer and guest_chest == null: guest_chest = prop
	_check(host_chest != null and guest_chest != null, "both host and guest get their own personal reward chest on floor 5")
	if host_chest != null and guest_chest != null:
		g_run.body.global_position = host_chest.global_position + Vector3(0, 0, 1.0)
		var hc_serial := int(host_chest.get_meta("serial"))
		d._open_chest(hc_serial, g_run.body)
		_check(d._owed_chests.has(hc_serial), "guest cannot open host's personal chest")
		var gold_before_spoof: int = world.warband.gold()
		var spoof_res: Dictionary = d.sell_chest_offer(guest_peer, hc_serial, 0, "fake")
		_check(not bool(spoof_res.ok) and world.warband.gold() == gold_before_spoof, "guest cannot sell host's chest offer")
		# Guest opens and claims own chest safely
		g_run.body.global_position = guest_chest.global_position + Vector3(0, 0, 1.0)
		var gc_serial := int(guest_chest.get_meta("serial"))
		d._open_chest(gc_serial, g_run.body)
		var g_offers: Array = d._offers_for(gc_serial, guest_peer)
		_check(not g_offers.is_empty() and bool(d.sell_chest_offer(guest_peer, gc_serial, 0, str(g_offers[0])).ok), "guest can claim & sell own chest cleanly")
	# Guest Lectern sync round-trip
	var g_gold_pre: int = world.warband.gold()
	world.warband.award_gold(300)
	_check(bool(d.lectern_buy(guest_peer, "vitality").ok), "guest can buy Lectern node using authenticated sender peer")
	_check(bool(d.lectern_bind(guest_peer, "2", "throw").ok) or not g_run.is_skill_unlocked("throw"), "guest lectern_bind enforces unlock rules fairly")
	_check(int(g_run.lectern_ranks.get("vitality", 0)) == 1 and world.warband.gold() < g_gold_pre + 300, "guest lectern purchase updated rank and deducted gold")

	# 5b. Post-clear portal Risk Shrines (2x/3x/4x/5x monsters, elites, bosses &
	# Common/Uncommon/Rare/Legendary chest awards), boss-floor safety, 2x gold, and ivory Bone Spear.
	_check(RelicEffects.CACHE_GOLD == 48, "gold coffer reward is doubled to 48 gold")
	_check(StaffInk.LEGACY_STAFF.get("bone_spear") == StaffInk.Ossuary
		and StaffInk.FLIGHTS["bone_spear"][0].b > 0.7,
		"bone_spear uses sculpted ivory Ossuary visuals instead of fiery red/fireball art")
	# Verify Risk Shrine depth gating & weights:
	# - Early floors (1..4): strictly 2x (no 3x/4x/5x yet)
	# - Late Briarwood (5..9): 2x majority + 3x unlocks (no 4x/5x yet)
	# - Early Caves (10..14): 2x majority + 3x/4x unlocked (no 5x yet)
	# - Deep Caves & Sanctuary (15..29): all 2x/3x/4x/5x & all 4 chest rarities roll, with 2x still the majority
	# Clear Portals keystone before baseline Risk Shrine tier distribution assertions
	run.lectern_ranks.erase("ks_shrine_keeper")
	run.apply_stats()
	var early_non_2x := 0
	for _r1 in 80:
		var o1: Dictionary = d._roll_risk_shrine_offer(1)
		if int(o1.get("mult", 0)) != 2:
			early_non_2x += 1
	_check(early_non_2x == 0, "early Floor 1 Risk Shrines are strictly 2x (non-2x=%d)" % early_non_2x)
	var mid_counts: Dictionary = {2: 0, 3: 0, 4: 0, 5: 0}
	for _r2 in 160:
		var o2: Dictionary = d._roll_risk_shrine_offer(7)
		var m2 := int(o2.get("mult", 0))
		mid_counts[m2] = int(mid_counts.get(m2, 0)) + 1
	_check(int(mid_counts[2]) > 90 and int(mid_counts[3]) > 0 and int(mid_counts[4]) == 0 and int(mid_counts[5]) == 0,
		"Floor 7 Risk Shrines are mostly 2x with 3x unlocked and no 4x/5x (%s)" % str(mid_counts))
	var cave_counts: Dictionary = {2: 0, 3: 0, 4: 0, 5: 0}
	for _r3 in 200:
		var o3: Dictionary = d._roll_risk_shrine_offer(12)
		var m3 := int(o3.get("mult", 0))
		cave_counts[m3] = int(cave_counts.get(m3, 0)) + 1
	_check(int(cave_counts[2]) > 100 and int(cave_counts[4]) > 0 and int(cave_counts[5]) == 0,
		"Floor 12 Risk Shrines are mostly 2x with 4x unlocked and no 5x yet (%s)" % str(cave_counts))
	var late_counts: Dictionary = {2: 0, 3: 0, 4: 0, 5: 0}
	var seen_tiers: Dictionary = {}
	for _r4 in 400:
		var offer: Dictionary = d._roll_risk_shrine_offer(22)
		var rm := int(offer.get("mult", 0))
		var rt := str(offer.get("tier", ""))
		late_counts[rm] = int(late_counts.get(rm, 0)) + 1
		seen_tiers[rt] = true
	_check(int(late_counts[2]) > 200 and int(late_counts[3]) > 0 and int(late_counts[4]) > 0 and int(late_counts[5]) > 0,
		"late Floor 22 Risk Shrines unlock all 2x/3x/4x/5x while staying majority 2x (%s)" % str(late_counts))
	_check(seen_tiers.has("common") and seen_tiers.has("uncommon") and seen_tiers.has("rare") and seen_tiers.has("legendary"),
		"Risk Shrine rolls all Common/Uncommon/Rare/Legendary chest awards (%s)" % str(seen_tiers.keys()))

	# Measure baseline 1x Floor 2 roster, encounter cost, elite count, and brood total for exact 2x/5x comparison.
	d._enter_level(2, 0, "wilderness", {}, null)
	var base_f2_roster: int = d._roster.size()
	var base_f2_cost := 0.0
	var base_f2_elites := 0
	for sp: Dictionary in d._roster:
		base_f2_cost += float(sp.get("cost", 1.0))
		if bool(sp.get("elite", false)):
			base_f2_elites += 1
	var base_f2_brood: int = d._brood.total if d._brood != null else 0

	# Clear Floor 1 -> portal + Risk Shrine side-by-side (with Shrine Keeper active) -> empower portal 2x Common -> enter Floor 2 (double level!)
	run.armor.clear()
	run.weapon_piece = {}
	run.ensure_weapon_piece()
	run.engine.set_worn(run.worn_all())
	run.lectern_ranks["ks_shrine_keeper"] = 1
	run.apply_stats()
	d._enter_level(1, 0, "wilderness", {}, null)
	var pre_clear_shrines := 0
	for prop in d._props:
		if Props.prop_kind(prop) == Props.RISK_SHRINE:
			pre_clear_shrines += 1
	_check(pre_clear_shrines == 0, "no Risk Shrine exists before floor clear")
	d.queue_clear()
	d._dismiss_encounter()
	var g_pre_clear: int = d.gold()
	d._clear_level()
	_check(d.gold() == g_pre_clear + 2 * (10 + 3 * 1 + 10 * 0),
		"floor clear reward pays 2x gold (expected +%d, got +%d)" % [2 * (10 + 3), d.gold() - g_pre_clear])
	var main_portal_pos := Vector3.ZERO
	var shrine_node: Node3D = null
	for prop in d._props:
		var pk3 := Props.prop_kind(prop)
		if pk3 == "portal" and not bool(Props.payload_of(prop).get("blood_arena", false)):
			main_portal_pos = prop.global_position
		elif pk3 == Props.RISK_SHRINE:
			shrine_node = prop
	_check(shrine_node != null and shrine_node.global_position.distance_to(main_portal_pos) <= 9.5,
		"Risk Shrine spawns right beside the portal after level clear")

	# Test 2x Common double level on Floor 2
	var p2x: Dictionary = Props.payload_of(shrine_node)
	p2x["mult"] = 2
	p2x["tier"] = "common"
	shrine_node.set_meta("payload", p2x)
	run.body.global_position = shrine_node.global_position + Vector3(1.2, 0.0, 0.0)
	var ok_2x: bool = d.interact(run.body)
	world.roguelite_hud._refresh_level()
	_check(ok_2x and d._pending_risk_mult == 2 and d._pending_risk_tier == "common" and d.level_cleared
		and bool(Props.payload_of(shrine_node).get("spent", false)),
		"2x Common Risk Shrine empowers next level cleanly without spawning an ambush on Floor 1")
	_check("NEXT LEVEL: 2× ENEMIES" in world.roguelite_hud._risk_label.text and "COMMON CHEST" in world.roguelite_hud._risk_label.text,
		"HUD shows armed 2x Common next-level banner (%s)" % world.roguelite_hud._risk_label.text)
	_check(d._resolve_prop(shrine_node.global_position, d.INTERACT_REACH, run.body, null, false) != shrine_node,
		"spent Risk Shrine stops intercepting R interactions")
	d.advance_level()
	var f2_2x_elites := 0
	var f2_2x_cost := 0.0
	for sp2: Dictionary in d._roster:
		f2_2x_cost += float(sp2.get("cost", 1.0))
		if bool(sp2.get("elite", false)):
			f2_2x_elites += 1
	var f2_2x_brood: int = d._brood.total if d._brood != null else 0
	_check(d.level == 2 and d._risk_shrine_active and d._risk_mult == 2
		and f2_2x_elites == base_f2_elites * 2 and f2_2x_brood == base_f2_brood * 2
		and f2_2x_cost >= base_f2_cost * 1.8 and d._roster.size() > base_f2_roster,
		"2x portal makes Floor 2 a true double level (cost=%.1f vs %.1f, roster=%d vs %d, elites=%d vs %d, brood=%d vs %d)" % [
			f2_2x_cost, base_f2_cost, d._roster.size(), base_f2_roster, f2_2x_elites, base_f2_elites, f2_2x_brood, base_f2_brood])

	# Test 5x Legendary mega level on Floor 2 + Legendary Risk Shrine Chest + fresh Risk Shrine after clearing it!
	d._enter_level(1, 0, "wilderness", {}, null)
	d.queue_clear()
	d._dismiss_encounter()
	d._clear_level()
	shrine_node = null
	for prop in d._props:
		if Props.prop_kind(prop) == Props.RISK_SHRINE:
			shrine_node = prop
			break
	var s_payload: Dictionary = Props.payload_of(shrine_node)
	s_payload["mult"] = 5
	s_payload["tier"] = "legendary"
	shrine_node.set_meta("payload", s_payload)
	run.body.global_position = shrine_node.global_position + Vector3(1.2, 0.0, 0.0)
	d.interact(run.body)
	d.advance_level()
	world.roguelite_hud._refresh_level()
	var f2_5x_elites := 0
	var f2_5x_cost := 0.0
	for sp5: Dictionary in d._roster:
		f2_5x_cost += float(sp5.get("cost", 1.0))
		if bool(sp5.get("elite", false)):
			f2_5x_elites += 1
	var f2_5x_brood: int = d._brood.total if d._brood != null else 0
	_check(d.level == 2 and d._risk_shrine_active and d._risk_mult == 5
		and f2_5x_elites == base_f2_elites * 5 and f2_5x_brood == base_f2_brood * 5
		and f2_5x_cost >= base_f2_cost * 4.5,
		"5x portal multiplies entire Floor 2 by 5x (cost=%.1f vs %.1f, roster=%d vs %d, elites=%d vs %d, brood=%d vs %d)" % [
			f2_5x_cost, base_f2_cost, d._roster.size(), base_f2_roster, f2_5x_elites, base_f2_elites, f2_5x_brood, base_f2_brood])
	_check("RISK: 5× LEVEL" in world.roguelite_hud._risk_label.text
		and "LEGENDARY CHEST" in world.roguelite_hud._risk_label.text and world.roguelite_hud._risk_label.visible,
		"HUD risk banner shows active 5x LEVEL & LEGENDARY CHEST (%s)" % world.roguelite_hud._risk_label.text)
	for live_mob in d._mobs:
		if is_instance_valid(live_mob):
			_check(d.stage.contains(live_mob.global_position), "5x level mob spawns on valid walkable ground")
	d.queue_clear()
	d._dismiss_encounter()
	d._clear_level()
	var post_risk_chests: Array[Node3D] = []
	for prop in d._props:
		if Props.prop_kind(prop) == "chest" and bool(Props.payload_of(prop).get("risk", false)):
			post_risk_chests.append(prop)
	_check(post_risk_chests.size() == 2,
		"clearing 5x Risk Floor 2 stands personal Legendary Risk Shrine Chest for each player (got %d)" % post_risk_chests.size())
	for rc in post_risk_chests:
		if int(Props.payload_of(rc).get("owner", 0)) == 1:
			var rcp: Dictionary = Props.payload_of(rc)
			_check(str(rcp.get("tier", "")) == "legendary",
				"5x Risk Floor drops a LEGENDARY Risk Shrine Chest (got %s)" % str(rcp.get("tier", "")))
			var rc_gear: Dictionary = rcp.get("gear", {})
			var all_leg := not rc_gear.is_empty()
			for g_uid in rc_gear:
				var g_rar := str((rc_gear[g_uid] as Dictionary).get("rarity", ""))
				if not (g_rar in ["legendary", "unique"]):
					all_leg = false
			_check(all_leg, "Legendary Risk Shrine Chest guarantees Legendary/Unique gear offers")
			var g_rc: int = d.gold()
			run.body.global_position = rc.global_position + Vector3(0, 0, 1.0)
			d._open_chest(int(rc.get_meta("serial")), run.body)
			_check(d.gold() == g_rc + 420, "Legendary Risk Shrine Chest pays 420g on island 1 (got +%d)" % (d.gold() - g_rc))
		d._owed_chests.erase(int(rc.get_meta("serial")))
	d._reveal_gates_if_ready()
	var next_floor_shrine: Node3D = null
	for prop in d._props:
		if Props.prop_kind(prop) == Props.RISK_SHRINE:
			next_floor_shrine = prop
			break
	_check(next_floor_shrine != null, "clearing a juiced Risk Floor still stands a fresh portal Risk Shrine for the next floor")

	# Boss floor (Floor 10) entered through a 3x Uncommon Risk Shrine portal -> spawns 3 Liches & requires all 3 to fall!
	d._enter_level(9, 0, "wilderness", {}, null)
	d.queue_clear()
	d._dismiss_encounter()
	d._clear_level()
	var f9_shrine: Node3D = null
	for prop in d._props:
		if Props.prop_kind(prop) == Props.RISK_SHRINE:
			f9_shrine = prop
			break
	_check(f9_shrine != null, "cleared floor 9 stands a portal-side Risk Shrine before Boss Floor 10")
	if f9_shrine != null:
		var p3x: Dictionary = Props.payload_of(f9_shrine)
		p3x["mult"] = 3
		p3x["tier"] = "uncommon"
		f9_shrine.set_meta("payload", p3x)
		run.body.global_position = f9_shrine.global_position + Vector3(1.2, 0.0, 0.0)
		d.interact(run.body)
		d.advance_level()
		var live_bosses: Array = []
		for mob in d._mobs:
			if is_instance_valid(mob) and bool(d._mob_specs.get((mob as Node).get_instance_id(), {}).get("boss", false)):
				live_bosses.append(mob)
		_check(d.level == 10 and d.boss_level and live_bosses.size() == 3,
			"3x portal into Boss Floor 10 spawns 3 Faction Bosses (got %d)" % live_bosses.size())
		if live_bosses.size() == 3:
			d._on_enemy_defeated(live_bosses[0], 45)
			_check(not d._boss_fell and not d.level_cleared, "defeating 1 of 3 bosses does NOT prematurely clear 3x Boss Floor 10")
			d._on_enemy_defeated(live_bosses[1], 45)
			_check(not d._boss_fell and not d.level_cleared, "defeating 2 of 3 bosses does NOT prematurely clear 3x Boss Floor 10")
			d._on_enemy_defeated(live_bosses[2], 45)
			_check(d._boss_fell, "defeating final 3rd boss marks _boss_fell=true on 3x Boss Floor 10")
			for _pf in 3:
				await physics_frame
			var boss_chests := 0
			var boss_risk_chests := 0
			for prop in d._props:
				if Props.prop_kind(prop) == "chest":
					boss_chests += 1
					if bool(Props.payload_of(prop).get("risk", false)) and str(Props.payload_of(prop).get("tier", "")) == "uncommon":
						boss_risk_chests += 1
			_check(d.level_cleared and boss_chests == 4 and boss_risk_chests == 2,
				"clearing 3x Boss Floor 10 stands Warden's Hoard + Uncommon Risk Shrine Chest per player (total=%d risk=%d)" % [boss_chests, boss_risk_chests])
	# Bone Staff displays Bone Spear (not Fireball) in passive starter card.
	var bone_check := {"uid": "test_bone_card", "slot": "weapon", "item_id": "staff_bone",
		"name": "Bone Staff", "rarity": "common", "level": 1, "stats": {}, "grants": {"bone_spear": 1}}
	run.equip_weapon_piece(bone_check, false)
	var carried_cards := PassiveCard.carried(run.body)
	_check(not carried_cards.is_empty() and str(carried_cards[0].id) == "bone_spear",
		"Bone Staff displays bone_spear (not fireball) on the HUD starter emblem")

	# 5b. Universal Gear Comparison (GearCompare engine, Peddler, Chest Draft, Ground Loot, Inventory, Town Armory)
	var cmp_low := GearCompare.build(
		"armor_plate_chest",
		{"uid": "cand_low", "slot": "chest", "set": 2, "item_id": "armor_plate_chest", "name": "Fortified Plate", "rarity": "rare", "level": 3, "stats": {"damage_taken_flat": -3.0, "skill_cd_mult": -0.15, "max_hp_flat": 25.0}},
		"armor_mail_chest",
		{"uid": "worn_low", "slot": "chest", "set": 1, "item_id": "armor_mail_chest", "name": "Mail Cuirass", "rarity": "common", "level": 1, "stats": {"damage_taken_flat": -1.0, "skill_cd_mult": -0.05, "max_hp_flat": 10.0}})
	var dt_good := 0
	var cd_good := 0
	for row: Dictionary in cmp_low.deltas:
		var rt := str(row.text)
		if "incoming damage per hit" in rt: dt_good = int(row.good)
		if "skill cooldown" in rt: cd_good = int(row.good)
	_check(dt_good == 1 and cd_good == 1,
		"GearCompare treats lower damage_taken_flat and lower skill_cd_mult as upgrades (good=1)")

	# Peddler hover/focus comparison without resizing ShopPanel
	var ped_for_cmp: Node3D = null
	for prop in d._props:
		if Props.prop_kind(prop) == Props.PEDDLER:
			ped_for_cmp = prop
			break
	if ped_for_cmp != null and world.get("roguelite_hud") != null:
		var cmp_hud = world.roguelite_hud
		var ped_ser := int(ped_for_cmp.get_meta("serial"))
		run.body.global_position = ped_for_cmp.global_position + Vector3(0, 0, 1.2)
		cmp_hud.open_shop(ped_ser, d.shop_wares_for(ped_ser, 1))
		for _f in 3: await process_frame
		var sp_rect: Rect2 = cmp_hud._overlay.get_node("ShopPanel").get_global_rect()
		if not cmp_hud._shop_buttons.is_empty():
			cmp_hud._shop_buttons[0].mouse_entered.emit()
			for _f in 2: await process_frame
			var pop_txt: String = cmp_hud._compare_popup.summary_text()
			_check(cmp_hud._compare_popup.visible and "CURRENTLY WEARING" in pop_txt and "Bone Staff" in pop_txt,
				"highlighting a Peddler weapon shows floating comparison against currently worn weapon")
			_check(cmp_hud._overlay.get_node("ShopPanel").get_global_rect().is_equal_approx(sp_rect),
				"Peddler comparison popup never resizes ShopPanel")
			cmp_hud._shop_buttons[0].mouse_exited.emit()
		cmp_hud.close_all()
		_check(not cmp_hud._compare_popup.visible, "closing Peddler clears comparison popup")

	# Chest Draft hover/focus comparison
	if world.get("roguelite_hud") != null:
		var ch_hud = world.roguelite_hud
		var test_chest_piece := {"uid": "cmp_chest_1", "slot": "main", "item_id": "sword_great", "tier": 2,
			"name": "Cruel Greatsword", "rarity": "rare", "level": 4, "stats": {"power": 18.0, "max_hp_flat": 20.0}}
		var cmp_chest: Node3D = d._spawn_prop("chest", run.body.global_position + Vector3(0, 0, 1.0),
			{"owner": 1, "gear": {"cmp_chest_1": test_chest_piece}, "kind": "gear", "tier": "rare"})
		ch_hud._open_gear_choice(int(cmp_chest.get_meta("serial")), cmp_chest, ["cmp_chest_1"], "REWARD CHEST", "Pick one")
		for _f in 2: await process_frame
		var eq_btn := ch_hud._gear_choice.find_child("Equip_0", true, false) as Button
		_check(eq_btn != null, "Chest Draft builds Equip_0 button")
		if eq_btn != null:
			eq_btn.mouse_entered.emit()
			for _f in 2: await process_frame
			var ch_txt: String = ch_hud._compare_popup.summary_text()
			_check(ch_hud._compare_popup.visible and "CURRENTLY WEARING" in ch_txt and "Bone Staff" in ch_txt and "VS EQUIPPED" in ch_txt,
				"highlighting a Reward Chest offer shows floating comparison against currently worn gear")
		ch_hud.close_all()
		d._props.erase(cmp_chest)
		cmp_chest.queue_free()

	# Ground Loot HUD comparison (rolled run armor drop)
	var drop_pos: Vector3 = run.body.global_position + Vector3(1.2, 0.0, 0.0)
	var ground_piece := {"uid": "cmp_ground_helm", "slot": "head", "set": 2, "item_id": "armor_plate_head",
		"name": "Iron Greathelm", "rarity": "rare", "level": 3, "stats": {"max_hp_flat": 22.0, "damage_taken_flat": -2.0}}
	var drop_node: WarbandPickup = world.spawn_pickup("armor_plate_head", drop_pos, false, "Iron Greathelm",
		"run_armor", {"kind": "run_armor", "piece": ground_piece})
	await physics_frame
	var cam: Camera3D = world.controller.camera_rig.camera
	cam.look_at_from_position(run.body.global_position + Vector3(0.0, 1.8, 2.2), drop_node.global_position)
	world._update_prompt()
	var g_txt: String = world.hud.ground_compare_text()
	_check("HIGHLIGHTED" in g_txt and "Iron Greathelm" in g_txt and "CURRENTLY WEARING" in g_txt and "VS EQUIPPED" in g_txt,
		"highlighting a ground gear drop shows HUD comparison against currently worn gear")
	world.pickups.erase(drop_node)
	drop_node.queue_free()
	world._update_prompt()
	_check(world.hud.ground_compare_text().is_empty(),
		"looking away from ground gear clears HUD comparison")

	# Inventory paperdoll comparison without resizing the sheet
	run.packed_armor["cmp_pack_helm"] = ground_piece
	world.paperdoll.open(world.controller.player_for_peer(1))
	for _f in 2: await process_frame
	var inv_rect: Rect2 = world.paperdoll._shell.get_node("Frame").get_global_rect() if world.paperdoll._shell.has_node("Frame") else Rect2()
	if world.paperdoll.run_pack_rows.has("cmp_pack_helm"):
		world.paperdoll._shelves._inspect(world.paperdoll.run_pack_rows["cmp_pack_helm"])
		for _f in 2: await process_frame
		_check(world.paperdoll._detail._compare_panel.visible,
			"highlighting carried gear in Inventory shows inline comparison vs currently wearing")
		if inv_rect.size.x > 0.0:
			_check(world.paperdoll._shell.get_node("Frame").get_global_rect().is_equal_approx(inv_rect),
				"Inventory comparison never resizes the gear menu")
	world.paperdoll.close()
	run.packed_armor.erase("cmp_pack_helm")

	# Remove Shrine Keeper before baseline Blood Arena probability & exact gold checks!
	run.lectern_ranks.erase("ks_shrine_keeper")
	run.apply_stats()
	# 5c. 3x level sizing & optional Blood Arena portal with gold bonuses
	_check(d.stage.play_radius() >= 55.0 and d.stage.arena_layout.walk_box.get_area() >= 10000.0,
		"Forest arena scaled to 3x playable area (radius=%.1f, area=%.0f)" % [d.stage.play_radius(), d.stage.arena_layout.walk_box.get_area()])
	var arena_spawns := 0
	var saved_seed: int = d.run_seed
	var arena_seed := -1
	d.biome_id = "wilderness"
	for s in 40:
		d.run_seed = 1000 + s * 97
		var board_s: Array = d._gate_contracts(3)
		if board_s.size() == 2 and bool(board_s[1].get("blood_arena", false)):
			arena_spawns += 1
			if arena_seed < 0:
				arena_seed = d.run_seed
		# Boss & biome-transition floors never offer an optional Blood Arena portal.
		_check(d._gate_contracts(10).size() == 1 and d._gate_contracts(11).size() == 1,
			"boss/transition floors never spawn an optional Blood Arena portal")
	_check(arena_spawns >= 3 and arena_spawns <= 22 and arena_seed > 0,
		"optional Blood Arena portal spawns randomly (~25%% base) across seeds (got %d/40)" % arena_spawns)
	d.run_seed = arena_seed
	d._enter_level(2, 0, "wilderness", {}, null)
	d.queue_clear()
	d._dismiss_encounter()
	d._clear_level()
	var arena_portal: Node3D = null
	var forward_portals_2 := 0
	for prop in d._props:
		if Props.prop_kind(prop) == "portal":
			if bool(Props.payload_of(prop).get("blood_arena", false)):
				arena_portal = prop
			else:
				forward_portals_2 += 1
	_check(forward_portals_2 == 1 and arena_portal != null,
		"cleared floor stands 1 forward gate plus optional Blood Arena bonus portal")
	if arena_portal != null:
		run.body.global_position = arena_portal.global_position + Vector3(0, 0, 1.0)
		_check("BLOOD ARENA" in d.prompt_line(run.body) and "2× GOLD" in d.prompt_line(run.body),
			"Blood Arena portal prompt clearly advertises optional 2x gold bonus")
		# Take the Blood Arena portal via live async gate preparation!
		d._take_portal(int(arena_portal.get_meta("serial")), run.body)
		for _w in 240:
			if not d.is_preparing(): break
			await process_frame
		_check(not d.is_preparing() and d.biome_id == "arena" and d.run_biome_id == "wilderness"
			and d.level == 2 and not d.boss_level,
			"entering optional Blood Arena loads the Blood Pit without advancing floor/biome or forcing a boss")
		_check(d.stage.play_radius() >= 53.0,
			"Blood Arena itself is 3x playable area (radius=%.1f)" % d.stage.play_radius())
		world.roguelite_hud._refresh_level()
		_check("BLOOD ARENA" in world.roguelite_hud._wave_label.text and "2× GOLD BONUS" in world.roguelite_hud._trial_label.text,
			"HUD displays BLOOD ARENA and 2x GOLD BONUS banner while in the Blood Arena")
		# Kill a Blood Clone in the Blood Arena -> pays 2x bonus kill gold!
		if d._mobs.is_empty():
			d._tick_spawn(5.0)
		var clone_gold_before: int = d.gold()
		var live_clone = d._mobs[0] if not d._mobs.is_empty() else null
		if is_instance_valid(live_clone):
			live_clone.take_damage(1.0e6, 1)
			d.tick(0.05)
			_check(d.gold() > clone_gold_before,
				"killing a Blood Arena clone pays 2x bonus kill gold (+%dg)" % (d.gold() - clone_gold_before))
		# Clear Blood Arena -> pays 2.5x clear purse + guaranteed personal Blood Arena Hoard!
		var clear_gold_before: int = d.gold()
		d.queue_clear()
		d._dismiss_encounter()
		d._clear_level()
		var expected_arena_clear := roundi(float(2 * (10 + 3 * 2 + 10 * 0)) * d.BLOOD_ARENA_CLEAR_GOLD_MULT)
		_check(d.gold() == clear_gold_before + expected_arena_clear,
			"clearing Blood Arena pays 2.5x clear bonus gold (expected +%d, got +%d)" % [expected_arena_clear, d.gold() - clear_gold_before])
		var arena_hoard: Node3D = null
		for prop in d._props:
			if Props.prop_kind(prop) == "chest" and bool(Props.payload_of(prop).get("arena_hoard", false)) \
					and int(Props.payload_of(prop).get("owner", 0)) == 1:
				arena_hoard = prop
				break
		_check(arena_hoard != null, "clearing Blood Arena guarantees a personal BLOOD ARENA HOARD chest")
		if arena_hoard != null:
			var hoard_ser := int(arena_hoard.get_meta("serial"))
			var g_pre_hoard: int = d.gold()
			run.body.global_position = arena_hoard.global_position + Vector3(0, 0, 1.0)
			d._open_chest(hoard_ser, run.body)
			var expected_hoard_gold := roundi(float(150 * 2) * d.BLOOD_ARENA_CHEST_GOLD_MULT)
			_check(d.gold() == g_pre_hoard + expected_hoard_gold,
				"Blood Arena Hoard pays 1.75x elite chest gold (expected +%d, got +%d)" % [expected_hoard_gold, d.gold() - g_pre_hoard])
			world.roguelite_hud.close_all()
			var offers_a: Array = d._offers_for(hoard_ser, 1)
			if not offers_a.is_empty():
				d.choose_draft(1, hoard_ser, 0, str(offers_a[0]))
		# Claiming all owed chests inside Blood Arena opens ONLY the main forward gate (Floor 3, Forest).
		for s_rem: int in d._owed_chests.keys():
			d._owed_chests.erase(s_rem)
		d._reveal_gates_if_ready()
		var exit_portals := 0
		var exit_arena := 0
		var exit_next := 0
		for prop in d._props:
			if Props.prop_kind(prop) == "portal":
				exit_portals += 1
				var ep := Props.payload_of(prop)
				if bool(ep.get("blood_arena", false)): exit_arena += 1
				else: exit_next = int(ep.get("next_level", 0))
		_check(exit_portals == 1 and exit_arena == 0 and exit_next == 3,
			"exiting Blood Arena opens only the main progression gate back to Floor 3 (got portals=%d arena=%d next=%d)" % [exit_portals, exit_arena, exit_next])
	d.run_seed = saved_seed

	# 5d. Axe melee hit detection (point-blank / flanks / parallax aim), mixed combo swings, and halved Fireball damage
	_check(is_equal_approx(AbilityRules.damage_for(AbilityRules.by_id("fireball"), null), 18.0),
		"Fireball base damage is halved to 18.0 (got %.2f)" % AbilityRules.damage_for(AbilityRules.by_id("fireball"), null))
	d._enter_level(1, 0, "wilderness", {}, null)
	d.queue_clear()
	d._dismiss_encounter()
	for _f in 3: await physics_frame
	run.set_weapon("hatchet_makeshift")
	d._dress_weapon(run.body, run.player_id, "hatchet_makeshift")
	run.body.max_stamina = 10000.0
	run.body.stamina = 10000.0
	var melee_mid: Vector3 = d.stage.midway_point()
	run.body.global_position = melee_mid
	run.body.rotation.y = 0.0
	world.controller.camera_rig.yaw = 0.0
	world.controller.camera_rig.pitch = -0.04
	var axe_plain: Array[String] = []
	for _c in 4:
		var ev_p := InputEventMouseButton.new()
		ev_p.button_index = MOUSE_BUTTON_LEFT
		ev_p.pressed = true
		world.controller._mouse_press(ev_p)
		ev_p.pressed = false
		world.controller._mouse_release(ev_p)
		axe_plain.append(str(run.body.rig.melee_variant("right")))
		for _t in 100:
			await physics_frame
			if not run.body.rig.has_melee("right"): break
		await physics_frame
	_check(axe_plain == ["diagonal_right", "diagonal_left", "overhead", "diagonal_right"],
		"axe LMB cycles through mixed overhand swings with zero underhand rising_return (got %s)" % [axe_plain])
	var axe_shift: Array[String] = []
	for _c in 4:
		var ev_s := InputEventMouseButton.new()
		ev_s.button_index = MOUSE_BUTTON_LEFT
		ev_s.pressed = true
		ev_s.shift_pressed = true
		world.controller._mouse_press(ev_s)
		ev_s.pressed = false
		world.controller._mouse_release(ev_s)
		axe_shift.append(str(run.body.rig.melee_variant("right")))
		for _t in 100:
			await physics_frame
			if not run.body.rig.has_melee("right"): break
		await physics_frame
	_check(axe_shift == ["diagonal_left", "overhead", "diagonal_right", "diagonal_left"] and not axe_shift.has("rising_return"),
		"axe Shift+LMB (sprinting) keeps varied overhand swings and never plays underhand rising_return (got %s)" % [axe_shift])
	var pb_cases: Array = [
		["point_blank_0.45m", Vector3(0.0, 0.0, -0.45), Vector3.ZERO],
		["hugging_0.65m", Vector3(0.0, 0.0, -0.65), Vector3.ZERO],
		["flank_right", Vector3(0.55, 0.0, -0.35), Vector3.ZERO],
		["flank_left", Vector3(-0.55, 0.0, -0.35), Vector3.ZERO],
		["parallax_aim", Vector3(0.0, 0.0, -0.55), Vector3(0.45, 1.0, 0.15)],
	]
	for variant_id: String in ["diagonal_right", "diagonal_left", "overhead", "rising_return", "stab"]:
		for pb_row in pb_cases:
			var pb_tag: String = pb_row[0]
			var pb_off: Vector3 = pb_row[1]
			var aim_override: Vector3 = pb_row[2]
			d._dismiss_encounter()
			d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, melee_mid + pb_off)
			var pb_mob = d._mobs[0]
			pb_mob.set_physics_process(false)
			pb_mob.global_position = melee_mid + pb_off
			pb_mob.force_update_transform()
			run.body.global_position = melee_mid
			run.body.rig.global_basis = Basis.IDENTITY
			run.body.combat.stop()
			run.body.combat.melee_progress = 1.0
			run.body.combat.set_aim(melee_mid + aim_override if aim_override != Vector3.ZERO else pb_mob.get_aim_position())
			var hp_pre: float = pb_mob.health
			run.body.combat.begin_melee("right", variant_id)
			for _t in 100:
				run.body.rig.advance_animation(1.0 / 60.0)
				run.body.combat.advance(1.0 / 60.0)
				if not run.body.rig.has_melee("right"): break
			_check(pb_mob.health < hp_pre,
				"axe %s hits %s reliably without whiffing" % [variant_id, pb_tag])
	d._dismiss_encounter()

	# 5e. Unified melee speed across styles + Axe implicit (Grants Throw & 10% throw at random nearby enemy)
	var axe_piece := {"uid": "test_axe_imp", "slot": GearStats.WEAPON_SLOT, "item_id": "axe_makeshift",
		"name": "Makeshift Axe", "rarity": "common", "level": 1,
		"stats": {"axe_throw_chance": 0.10}, "implicit_stats": {"axe_throw_chance": 0.10}, "grants": {"throw": 1}}
	run.body.bind_skill_slot("f", "")
	run.equip_weapon_piece(axe_piece, false)
	for _f in 2: await physics_frame
	_check(run.is_skill_unlocked("throw") and run.effective_skill_level("throw") >= 1,
		"equipping an axe implicitly grants Lv1 Throw skill")
	_check(run.body.skill_for_slot("f") == "throw",
		"equipping an axe auto-binds Throw onto empty F slot")
	var axe_spd_dr: float = run.body.rig.swing_interval("right", "diagonal_right")
	var axe_spd_dl: float = run.body.rig.swing_interval("right", "diagonal_left")
	var axe_spd_ov: float = run.body.rig.swing_interval("right", "overhead")
	_check(is_equal_approx(axe_spd_dr, axe_spd_dl) and is_equal_approx(axe_spd_dr, axe_spd_ov),
		"axe has identical attack speed across diagonal_right/diagonal_left/overhead (%.3f/%.3f/%.3f)" % [axe_spd_dr, axe_spd_dl, axe_spd_ov])
	# Spawn 2 nearby enemies and verify 10% axe implicit procs real ThrownWeapon axes at nearby enemies without spending F cooldown.
	d._dismiss_encounter()
	d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, melee_mid + Vector3(0.0, 0.0, -1.2))
	d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, melee_mid + Vector3(4.5, 0.0, -3.5))
	var struck_mob = d._mobs[0]
	var other_mob = d._mobs[1]
	struck_mob.health = 5000.0
	struck_mob.max_health = 5000.0
	other_mob.health = 5000.0
	other_mob.max_health = 5000.0
	run.body.global_position = melee_mid
	run.body.combat.throw_cooldown = 0.0
	var proj_before: int = world.projectiles.size()
	for _hit in 120:
		run._try_axe_implicit_throw(struck_mob)
	var axe_procced: int = world.projectiles.size() - proj_before
	_check(axe_procced >= 3 and axe_procced <= 30,
		"axe 10%% implicit procs thrown axes at nearby opponents (~12/120 expected, got %d)" % axe_procced)
	_check(is_zero_approx(run.body.combat.throw_cooldown),
		"axe implicit throw proc does not lock out manual F Throw cooldown")
	# Swapping off axe onto a sword clears the weapon-granted F Throw binding when Throw was not bought at Lectern.
	var sw_piece := {"uid": "test_sw_imp", "slot": GearStats.WEAPON_SLOT, "item_id": "sword_short",
		"name": "Shortsword", "rarity": "common", "level": 1,
		"stats": {"crit_chance": 0.06, "melee_damage_mult": 0.08}}
	run.equip_weapon_piece(sw_piece, false)
	for _f in 2: await physics_frame
	_check(run.body.skill_for_slot("f") == "" and not run.is_skill_unlocked("throw"),
		"swapping off an axe ungrants Throw and clears weapon-bound F slot")
	d._dismiss_encounter()

	# 5f. Epic Barrage, Trigger-Skill Procs (scaling with rank), Cleave Splash, Dual Wield,
	#     Necro Raise Dead start, Bone Spear nerf/scaling, +1 item spell grant, and Summon Demon!
	d._dismiss_encounter()
	# 5f-1. Bone Spear -30% dmg nerf (38.5 base) & Necromancer starts with Raise Dead on F
	_check(is_equal_approx(AbilityRules.damage_for(AbilityRules.by_id("bone_spear"), null), 38.5),
		"Bone Spear base damage nerfed 30%% to 38.5 (got %.2f)" % AbilityRules.damage_for(AbilityRules.by_id("bone_spear"), null))
	var bone_staff_p := {"uid": "test_necro_start", "slot": GearStats.WEAPON_SLOT, "item_id": "staff_bone",
		"name": "Bone Staff", "rarity": "common", "level": 1,
		"stats": {"spell_damage_mult": 0.10}, "grants": {"bone_spear": 1, "raise_dead": 1}}
	run.body.bind_skill_slot("rmb", "")
	run.body.bind_skill_slot("f", "")
	run.equip_weapon_piece(bone_staff_p, false)
	for _f in 2: await physics_frame
	_check(run.is_skill_unlocked("raise_dead") and run.body.skill_for_slot("f") == "raise_dead"
		and run.body.skill_for_slot("rmb") == "bone_spear",
		"Necromancer (Bone Staff) starts with Raise Dead on F and Bone Spear on RMB")

	# 5f-2. +1 to Soul Harvest on a ring grants & auto-binds Soul Harvest with ZERO prerequisites!
	run.lectern_ranks.erase("soul_harvest")
	run.lectern_ranks.erase("bone_power")
	run.body.bind_skill_slot("g", "")
	var harvest_ring := {"uid": "ring_sh_test", "slot": "ring", "item_id": "ring_blood",
		"name": "Band of Reaping", "rarity": "rare", "level": 2,
		"stats": {"max_hp_flat": 8.0}, "skill_bonus": {"soul_harvest": 1}}
	run.armor["ring"] = harvest_ring
	run.engine.set_worn(run.worn_all())
	run.apply_stats()
	_check(run.is_skill_unlocked("soul_harvest") and run.effective_skill_level("soul_harvest") == 1,
		"equipping +1 to Soul Harvest unlocks Lv1 Soul Harvest with zero tree prerequisites")
	var sh_bound := false
	for hk in ["f", "g", "1", "2", "3", "4"]:
		if run.body.skill_for_slot(hk) == "soul_harvest":
			sh_bound = true
			break
	_check(sh_bound, "equipping +1 to Soul Harvest auto-binds it to an open hotkey slot")
	run.remove_worn("ring", "ring_sh_test", false)
	_check(not run.is_skill_unlocked("soul_harvest"),
		"unequipping +1 to Soul Harvest revokes the item-granted skill")

	# 5f-3. Epic Barrage fires 9+rank arrows across 3 fan salvos with higher scaling
	var bow_p := {"uid": "test_barrage_bow", "slot": GearStats.WEAPON_SLOT, "item_id": "bow_recurve",
		"name": "Emberdraw", "rarity": GearStats.RARITY_UNIQUE, "level": 3,
		"stats": {"trigger_fireball_on_hit": 1.0}}
	run.equip_weapon_piece(bow_p, false)
	run.lectern_ranks["barrage"] = 1
	run.apply_stats()
	var bar_skill_res := SkillRunner.trigger_skill(world, run.body, "barrage", melee_mid + Vector3(0, 1.0, -10.0), 1)
	_check(bar_skill_res, "Epic Barrage launches cleanly")
	var bar_cast = null
	for ch in d.stage.get_children():
		if ch.get("id") == "barrage":
			bar_cast = ch
	if is_instance_valid(bar_cast):
		for _f in 14: await physics_frame
		_check(int(bar_cast._handler._bursts) == 3 and int(bar_cast._handler._flying.size()) >= 9,
			"Lv1 Epic Barrage fires >=9 arrows across 3 fan volleys (got %d)" % int(bar_cast._handler._flying.size()))
		bar_cast.queue_free()
	run.lectern_ranks["barrage"] = 4
	run.apply_stats()
	SkillRunner.trigger_skill(world, run.body, "barrage", melee_mid + Vector3(0, 1.0, -10.0), 1)
	var bar_cast4 = null
	for ch in d.stage.get_children():
		if ch.get("id") == "barrage" and not ch.is_queued_for_deletion():
			bar_cast4 = ch
	if is_instance_valid(bar_cast4):
		for _f in 14: await physics_frame
		_check(int(bar_cast4._handler._flying.size()) >= 12,
			"Lv4 Epic Barrage adds +1 arrow per level (>=12 arrows fired, got %d)" % int(bar_cast4._handler._flying.size()))
		bar_cast4.queue_free()

	# 5f-4. Trigger-skill procs (Bow Fireball on hit scales with Fireball level; Fly on jump; 2H Bladestorm; Cleave Splash)
	d._dismiss_encounter()
	d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, melee_mid + Vector3(0.0, 0.0, -4.0))
	d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, melee_mid + Vector3(1.5, 0.0, -4.0))
	var t_mob1 = d._mobs[0]
	var t_mob2 = d._mobs[1]
	t_mob1.set_physics_process(false)
	t_mob2.set_physics_process(false)
	t_mob1.health = 5000.0; t_mob1.max_health = 5000.0
	t_mob2.health = 5000.0; t_mob2.max_health = 5000.0
	run.body.global_position = melee_mid
	run.lectern_ranks["fireball"] = 4
	run.apply_stats()
	run._trigger_cd.clear()
	run._try_skill_triggers({"position": t_mob1.global_position, "crit": false}, t_mob1, Traits.Trigger.ON_HIT)
	var found_fb_rank := 0
	for ch in d.stage.get_children():
		if ch.get("id") == "fireball" and not ch.is_queued_for_deletion():
			found_fb_rank = int(ch.level)
			ch.queue_free()
	_check(found_fb_rank == 4,
		"bow trigger_fireball_on_hit casts Fireball scaled to current Fireball skill level (expected 4, got %d)" % found_fb_rank)

	# Arrow/ranged on-hit procs activate WHERE THE ARROW HIT (not back at the archer)!
	var far_pos := melee_mid + Vector3(0.0, 0.0, -14.0)
	t_mob1.global_position = far_pos
	t_mob2.global_position = far_pos + Vector3(1.5, 0.0, 0.0)
	var arrow_bow := {"uid": "bow_impact_procs", "slot": GearStats.WEAPON_SLOT, "item_id": "bow_short",
		"name": "Impact Arc", "rarity": GearStats.RARITY_UNIQUE, "level": 4,
		"stats": {
			"trigger_fire_nova_on_hit": 1.0,
			"trigger_fan_knives_on_hit": 1.0,
			"trigger_fireball_on_hit": 1.0,
			"trigger_bone_spear_on_hit": 1.0,
		}}
	run.equip_weapon_piece(arrow_bow, false)
	for _f in 2: await physics_frame
	run._trigger_cd.clear()
	var arrow_ctx := {"kind": "ranged", "event": Traits.Hit.PROJECTILE,
		"position": far_pos + Vector3.UP * 1.0, "crit": false}
	run._try_skill_triggers(arrow_ctx, t_mob1, Traits.Trigger.ON_HIT)
	var triggered_origins: Dictionary = {}
	for ch in d.stage.get_children():
		var cid := str(ch.get("id")) if ch.get("id") != null else ""
		if cid in ["fire_nova", "fan_of_knives", "fireball", "bone_spear"] and not ch.is_queued_for_deletion():
			triggered_origins[cid] = ch.origin
			ch.queue_free()
	for sid: String in ["fire_nova", "fan_of_knives", "fireball", "bone_spear"]:
		var has_s := triggered_origins.has(sid)
		var dist_hit := (triggered_origins[sid] as Vector3).distance_to(far_pos + Vector3.UP * 1.0) if has_s else 999.0
		var dist_player := (triggered_origins[sid] as Vector3).distance_to(run.body.global_position) if has_s else 0.0
		_check(has_s and dist_hit < 2.0 and dist_player > 10.0,
			"arrow on-hit %s activates at arrow impact point (hit_dist=%.2fm, player_dist=%.2fm)" % [sid, dist_hit, dist_player])
	# Restore mobs to fresh HP & melee range for the subsequent melee cleave test.
	t_mob1.global_position = melee_mid + Vector3(0.0, 0.0, -4.0)
	t_mob2.global_position = melee_mid + Vector3(1.5, 0.0, -4.0)
	t_mob1.health = 5000.0
	t_mob2.health = 5000.0

	# Legendary Fly boots proc Fly on jump!
	run.armor["feet"] = {"uid": "boots_fly_test", "slot": "feet", "item_id": "armor_leather_feet", "set": 0,
		"name": "Skyborn Striders", "rarity": GearStats.RARITY_UNIQUE, "level": 3, "stats": {"trigger_fly_on_jump": 1.0}}
	run.engine.set_worn(run.worn_all())
	run.apply_stats()
	run._trigger_cd.clear()
	run.body.skill_effects.fly_left = 0.0
	var flew: bool = run.on_jump()
	_check(flew and float(run.body.skill_effects.fly_left) > 2.0,
		"Legendary Fly boots trigger real Fly flight state on jump (fly_left=%.2f)" % float(run.body.skill_effects.fly_left))
	run.body.skill_effects.clear(run.body)
	run.remove_worn("feet", "boots_fly_test", false)

	# 2H Greatsword triggers Bladestorm & Cleave Splash damages surrounding enemies!
	var gs_p := {"uid": "gs_ww_test", "slot": GearStats.WEAPON_SLOT, "item_id": "sword_great",
		"name": "Cyclone Cleaver", "rarity": GearStats.RARITY_UNIQUE, "level": 4,
		"stats": {"two_hand_ww_chance": 1.0, "melee_splash_pct": 0.60}}
	run.equip_weapon_piece(gs_p, false)
	for _f in 2: await physics_frame
	run._trigger_cd.clear()
	var m1_hp_pre: float = t_mob1.health
	var m2_hp_pre: float = t_mob2.health
	run._try_melee_splash(t_mob1, {"damage": 100.0, "position": t_mob1.global_position})
	_check(t_mob2.health < m2_hp_pre - 20.0 and is_equal_approx(t_mob1.health, m1_hp_pre),
		"Melee Cleave Splash damages surrounding enemies without double-hitting primary victim (mob2 HP %.1f -> %.1f)" % [m2_hp_pre, t_mob2.health])
	run._try_skill_triggers({"position": t_mob1.global_position, "crit": false}, t_mob1, Traits.Trigger.MELEE_HIT)
	var spawned_ww := false
	for ch in d.stage.get_children():
		if ch.get("id") == "bladestorm" and not ch.is_queued_for_deletion():
			spawned_ww = true
			ch.queue_free()
	_check(spawned_ww, "2H melee hit with two_hand_ww_chance casts real Bladestorm")

	# 5f-5. True Dual Wield tree & equipping ANY two 1H weapons (rejecting 2H!)
	var axe1 := {"uid": "dw_axe1", "slot": GearStats.WEAPON_SLOT, "item_id": "hatchet_makeshift",
		"name": "Twin Hatchet", "rarity": "rare", "level": 2, "stats": {"local_phys_flat": 6.0}}
	var sw2 := {"uid": "dw_sw2", "slot": GearStats.WEAPON_SLOT, "item_id": "sword_short",
		"name": "Offhand Dirk", "rarity": "rare", "level": 2, "stats": {"local_phys_flat": 9.0, "crit_chance": 0.08}}
	run.equip_weapon_piece(axe1, false)
	for _f in 2: await physics_frame
	run.lectern_ranks.erase("dual_wield")
	run.apply_stats()
	var dw_blocked: Dictionary = run.equip_offhand_piece(sw2)
	_check(not bool(dw_blocked.ok), "off-hand dual wielding is blocked before unlocking Dual Wield node")
	run.lectern_ranks["dual_wield"] = 1
	run.apply_stats()
	var dw_2h_refused: Dictionary = run.equip_offhand_piece(gs_p)
	_check(not bool(dw_2h_refused.ok), "two-handed weapons are rejected for dual-wield off-hand")
	var dw_ok: Dictionary = run.equip_offhand_piece(sw2)
	for _f in 2: await physics_frame
	_check(bool(dw_ok.ok) and run.off_weapon_id == "sword_short" and run.body.rig.weapon == "dual",
		"Dual Wield lets player equip any two 1H weapons (axe + sword -> rig.weapon == dual)")
	_check(is_equal_approx(run.local_phys_flat("left"), 9.0) and is_equal_approx(run.local_phys_flat("right"), 6.0),
		"Dual Wield tracks separate local weapon stats for main hand (6) and off hand (9)")
	# Equipping a 2H weapon in main hand automatically stashes off-hand weapon into pack!
	run.equip_weapon_piece(gs_p, true)
	for _f in 2: await physics_frame
	_check(run.off_weapon_id.is_empty() and run.packed_armor.has("dw_sw2"),
		"equipping a 2H main weapon auto-stashes the dual-wielded off-hand weapon")

	# 5f-6. Summon Demon Necromancy Keystone spawns the 3D Crimson Dreadlord who cleaves enemies!
	run.equip_weapon_piece(bone_staff_p, false)
	run.lectern_ranks["summon_demon"] = 1
	run.apply_stats()
	d._dismiss_encounter()
	d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, melee_mid + Vector3(0.0, 0.0, -2.2))
	var dm_mob = d._mobs[0]
	dm_mob.set_physics_process(false)
	dm_mob.health = 5000.0; dm_mob.max_health = 5000.0
	run.body.global_position = melee_mid
	run.body.rig.global_basis = Basis.IDENTITY
	var demon_ok := SkillRunner.trigger_skill(world, run.body, "summon_demon", melee_mid + Vector3(0, 1.0, -3.0), 1)
	_check(demon_ok, "Summon Demon keystone launches cleanly")
	for _f in 80:
		await physics_frame
	var demon_node = run.body.get_meta(&"summoned_demon", null)
	_check(is_instance_valid(demon_node) and demon_node.alive and dm_mob.health < 5000.0,
		"Summoned Crimson Dreadlord spawns alive and cleaves nearby enemies with fire damage (mob HP=%.1f)" % dm_mob.health)
	if is_instance_valid(demon_node):
		demon_node._dismiss()
	d._dismiss_encounter()

	# 5g. Portals Lectern Tree (Risk Shrine spawn chance, 3x-5x weights, Blood Arena 100%, Rift Plunder bonus chests)
	# & Balance Overhaul ceiling checks (no 2,000+ damage explosions even with maxed damage nodes + keystones!).
	run.lectern_ranks.clear()
	run.apply_stats()
	_check(is_equal_approx(d.effective_risk_shrine_chance(), 0.35), "base Risk Shrine chance = 35%%")
	run.lectern_ranks["portal_totem_call"] = 4
	run.apply_stats()
	_check(is_equal_approx(d.effective_risk_shrine_chance(), 0.35 + 0.48),
		"4 ranks of Totem Beacon boost Risk Shrine chance to 83%% (got %.2f)" % d.effective_risk_shrine_chance())
	run.lectern_ranks["ks_blood_sovereign"] = 1
	run.apply_stats()
	var sov_arenas := 0
	d.biome_id = "wilderness"
	for s2 in 20:
		d.run_seed = 5000 + s2 * 31
		var b2: Array = d._gate_contracts(4)
		if b2.size() == 2 and bool(b2[1].get("blood_arena", false)):
			sov_arenas += 1
	_check(sov_arenas == 20, "Blood Sovereign keystone guarantees Blood Arena portal on 20/20 eligible floors (got %d/20)" % sov_arenas)
	# Rift Overlord dramatically increases 3x/4x/5x Risk Shrine rolls & Rift Plunder spawns bonus chests on non-milestone floors!
	run.lectern_ranks["ks_rift_overlord"] = 1
	run.lectern_ranks["portal_extra_chest"] = 4
	run.lectern_ranks["portal_high_rift"] = 3
	run.lectern_ranks["portal_colosseum"] = 3
	run.apply_stats()
	var hi_risk_count := 0
	for _hr in 200:
		var hr_offer: Dictionary = d._roll_risk_shrine_offer(22)
		if int(hr_offer.get("mult", 2)) >= 3:
			hi_risk_count += 1
	_check(hi_risk_count >= 110, "Rift Overlord + Apex Totems push 3x-5x Risk Shrines past 55%% on deep floors (got %d/200)" % hi_risk_count)
	d._enter_level(2, 0, "wilderness", {}, null)
	d._free_mobs()
	d._clear_level()
	var plunder_chests := 0
	for prop in d._props:
		if Props.prop_kind(prop) == "chest" and "RIFT PLUNDER" in str(Props.payload_of(prop).get("label", "")):
			plunder_chests += 1
	_check(plunder_chests >= 1, "Portals Rift Plunder + Rift Overlord (>=91%% chance) drops bonus Rift Plunder chests even on non-milestone Floor 2 (got %d)" % plunder_chests)
	# Risk Shrine floors increase monster HP (+22%/extra x) and Boss HP scales meaningfully!
	run.lectern_ranks.clear()
	run.apply_stats()
	d._enter_level(10, 0, "wilderness", {}, null)
	var base_boss_hp := 0.0
	for mob in d._mobs:
		if is_instance_valid(mob) and bool(d._mob_specs.get((mob as Node).get_instance_id(), {}).get("boss", false)):
			base_boss_hp = float(mob.max_health)
			break
	d._pending_risk_mult = 3
	d._pending_risk_tier = "rare"
	d._enter_level(10, 0, "wilderness", {}, null)
	var risk3_boss_hp := 0.0
	for mob in d._mobs:
		if is_instance_valid(mob) and bool(d._mob_specs.get((mob as Node).get_instance_id(), {}).get("boss", false)):
			risk3_boss_hp = float(mob.max_health)
			break
	_check(base_boss_hp > 0.0 and risk3_boss_hp > base_boss_hp * 1.35,
		"3x Risk Shrine boosts boss toughness (+44%% HP: base=%.0f -> 3x=%.0f)" % [base_boss_hp, risk3_boss_hp])
	# Degenerate MAX build ceiling check: max out ALL offensive nodes + Keystones + forged +5 legendary weapon -> NEVER hits 2,000+!
	for nid: String in ["melee_power", "attack_haste", "crit_mastery", "martial_force", "martial_sunder", "martial_brutal",
			"martial_duelist", "martial_warlord", "martial_titan", "ks_berserker", "ks_executioner",
			"dw_edge", "dw_tempo", "dw_apex_speed", "vit_omni_power", "vit_ascend", "vit_bloodrush", "vit_first_light",
			"fire_power", "pyro_sear", "pyro_echo", "pyro_solar", "ks_glass_pyre", "ks_cinder_pact",
			"bone_power", "necro_marrow", "necro_spire", "necro_soul_crown", "ks_lich_bargain"]:
		run.lectern_ranks[nid] = int(LecternTree.NODES[nid].max_rank)
	run.apply_stats()
	var god_sword := {"uid": "god_sword", "slot": GearStats.WEAPON_SLOT, "item_id": "sword_great",
		"name": "God Greatsword", "rarity": "legendary", "level": 30, "upgrade_level": 5,
		"stats": {"local_phys_flat": 18.0, "local_phys_pct": 0.95, "melee_damage_mult": 0.35, "crit_mult_flat": 0.45, "damage_mult": 0.25}}
	run.equip_weapon_piece(god_sword, false)
	run._damage_window = 4.0
	var max_sw: Dictionary = run.melee_swing(Vector3.FORWARD, "right", true)
	var base_gs := float(run.body.rig.melee_damage("right")) + float(max_sw.get("damage_add", 0.0))
	var max_crit_mult := float(run.engine.crit_multiplier())
	var max_melee_crit: float = base_gs * (float(max_sw.get("damage_scale", 1.0)) / maxf(1.0, float(max_sw.get("crit_mult", 1.0)))) * max_crit_mult
	_check(max_melee_crit > 250.0 and max_melee_crit < 1850.0,
		"fully maxed degenerate melee build hits strong but NEVER explodes past 2k (max crit=%.1f)" % max_melee_crit)
	var god_staff := {"uid": "god_staff", "slot": GearStats.WEAPON_SLOT, "item_id": "staff_fire",
		"name": "God Ember Staff", "rarity": "legendary", "level": 30, "upgrade_level": 5,
		"stats": {"fire_damage_mult": 0.45, "spell_damage_mult": 0.45, "crit_mult_flat": 0.45}}
	run.equip_weapon_piece(god_staff, false)
	var fb_base := 18.0 * (1.0 + ProcEngine.diminish(0.14 * 12.0, 0.75, 0.80))
	var fb_plan: Dictionary = run.spell_plan(fb_base, "staff", "fire")
	var fb_non_crit := float(fb_plan.damage) / (max_crit_mult if bool(fb_plan.crit) else 1.0)
	var fb_max_crit := fb_non_crit * float(run.engine.element_power("fire", 0)) * max_crit_mult
	_check(fb_max_crit > 150.0 and fb_max_crit < 1500.0,
		"fully maxed degenerate Fireball build hits hard but NEVER explodes past 2k (max crit=%.1f)" % fb_max_crit)
	run.lectern_ranks.clear()
	run.apply_stats()

	# 5h. Boosted Boss HP & 4 New Champion Mob Types (RAMPAGING, VIBRANT, SPELLTWISTER, ARMORED) alongside ELITE!
	d._enter_level(10, 0, "wilderness", {}, null)
	var f10_boss_hp := 0.0
	for mob in d._mobs:
		if is_instance_valid(mob) and bool(d._mob_specs.get((mob as Node).get_instance_id(), {}).get("boss", false)):
			f10_boss_hp = float(mob.max_health)
			break
	_check(f10_boss_hp >= 2200.0, "Floor 10 Boss (The Lich) has meaty boosted health (>=2200, got %.0f)" % f10_boss_hp)
	d._enter_level(30, 2, "sanctuary", {}, null)
	var f30_boss_hp := 0.0
	for mob in d._mobs:
		if is_instance_valid(mob) and bool(d._mob_specs.get((mob as Node).get_instance_id(), {}).get("boss", false)):
			f30_boss_hp = float(mob.max_health)
			break
	_check(f30_boss_hp >= 10500.0, "Floor 30 Sanctuary Boss has massive climactic health (>=10500, got %.0f)" % f30_boss_hp)

	# Verify natural elite roll distribution includes classic ELITE + all 4 specialist champion types.
	var arch_seen: Dictionary = {"elite": 0, "rampaging": 0, "vibrant": 0, "spelltwister": 0, "armored": 0}
	var arch_rng := RandomNumberGenerator.new()
	arch_rng.seed = 202604
	var rite_rng := RandomNumberGenerator.new()
	rite_rng.seed = 202605
	for _ai in 150:
		var sp_e: Dictionary = d._draw_spec(true, 5, "wilderness", arch_rng, rite_rng)
		var ak := str(sp_e.get("archetype", ""))
		if ak.is_empty():
			arch_seen["elite"] = int(arch_seen["elite"]) + 1
		else:
			arch_seen[ak] = int(arch_seen.get(ak, 0)) + 1
	_check(int(arch_seen["elite"]) > 10 and int(arch_seen["rampaging"]) > 5 and int(arch_seen["vibrant"]) > 5
		and int(arch_seen["spelltwister"]) > 5 and int(arch_seen["armored"]) > 5,
		"elite wave rolls produce ELITE plus all 4 new archetypes (%s)" % str(arch_seen))

	# Early Blood Arena & Floor 2 pacing: no elite/tagged clones on Floors 2-4, classic ELITE on Floor 5,
	# and full tagged champions later on (Floor 16+).
	var ba_rng := RandomNumberGenerator.new()
	ba_rng.seed = 202607
	var ba_rites := RandomNumberGenerator.new()
	ba_rites.seed = 202608
	var early_arena_elites := 0
	var early_arena_tagged := 0
	for early_lvl in [2, 3, 4]:
		for _t in 10:
			var w: Array = d._roll_wave(early_lvl, "arena", 26.0, {"blood_arena": true}, ba_rng, ba_rites)
			for sp in w:
				if bool(sp.get("elite", false)):
					early_arena_elites += 1
				if not str(sp.get("archetype", "")).is_empty():
					early_arena_tagged += 1
	_check(early_arena_elites == 0 and early_arena_tagged == 0,
		"early Blood Arena (Floors 2-4) spawns 0 elite/tagged clones (elites=%d tagged=%d)" % [early_arena_elites, early_arena_tagged])
	var f5_arena_elites := 0
	var f5_arena_tagged := 0
	for _t in 20:
		var w5: Array = d._roll_wave(5, "arena", 32.0, {"blood_arena": true}, ba_rng, ba_rites)
		for sp in w5:
			if bool(sp.get("elite", false)):
				f5_arena_elites += 1
			if not str(sp.get("archetype", "")).is_empty():
				f5_arena_tagged += 1
	_check(f5_arena_elites == 20 and f5_arena_tagged == 0,
		"Floor 5 Blood Arena spawns 1 classic ELITE and 0 specialist tagged clones (elites=%d tagged=%d)" % [f5_arena_elites, f5_arena_tagged])
	var late_arena_elites := 0
	var late_arena_tagged := 0
	for _t in 20:
		var w16: Array = d._roll_wave(16, "arena", 90.0, {"blood_arena": true}, ba_rng, ba_rites)
		for sp in w16:
			if bool(sp.get("elite", false)):
				late_arena_elites += 1
			if not str(sp.get("archetype", "")).is_empty():
				late_arena_tagged += 1
	_check(late_arena_elites >= 40 and late_arena_tagged >= 15,
		"late Blood Arena (Floor 16) ramps up to multiple elite & tagged champion clones (elites=%d tagged=%d)" % [late_arena_elites, late_arena_tagged])
	var f2_wild_tagged := 0
	for _t in 40:
		var sp2: Dictionary = d._draw_spec(true, 2, "wilderness", ba_rng, ba_rites)
		if not str(sp2.get("archetype", "")).is_empty():
			f2_wild_tagged += 1
	_check(f2_wild_tagged == 0, "Floor 2 wilderness elites stay classic ELITE without early specialist tag spikes (tagged=%d)" % f2_wild_tagged)

	# Fire Ray nerf check: tighter width (0.34m at Lv1), reduced DPS (~0.9x), capped pierce (3 at Lv1)!
	d._enter_level(3, 0, "wilderness", {}, null)
	d.queue_clear()
	d._dismiss_encounter()
	var fr_mid: Vector3 = d.stage.entry_posts(1)[0]
	run.body.global_position = fr_mid
	run.body.combat.aim_point = fr_mid + Vector3(0.0, 1.1, -12.0)
	run.body.combat.update_aim()
	var lined: Array = []
	for li in 6:
		var lpos := fr_mid + Vector3(0.0, 0.0, -2.5 - float(li) * 1.4)
		if d.stage.has_method("ground_y"):
			lpos.y = float(d.stage.ground_y(lpos.x, lpos.z))
		d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, lpos)
		var lm = d._mobs[d._mobs.size() - 1]
		lm.set_physics_process(false)
		lm.health = 5000.0
		lm.max_health = 5000.0
		lined.append(lm)
	await physics_frame
	var fr_ray = d.world.abilities.launch_skill_spell(run.body, "fire_ray", 1, fr_mid + Vector3(0.0, 1.1, -12.0), null)
	_check(is_instance_valid(fr_ray), "Fire Ray skill launches cleanly")
	if is_instance_valid(fr_ray):
		_check(int(fr_ray.max_victims) == 3 and float(fr_ray.radius) < 0.45,
			"Lv1 Fire Ray has capped pierce (3, got %d) and tighter width (%.2fm)" % [int(fr_ray.max_victims), float(fr_ray.radius)])
		fr_ray.set_physics_process(false)
		fr_ray._physics_process(0.0)
		var hit_lined := 0
		for lm in lined:
			if float(lm.health) < 5000.0:
				hit_lined += 1
		_check(hit_lined <= 3 and hit_lined >= 1,
			"Lv1 Fire Ray pierces at most 3 of 6 lined-up enemies (hit %d)" % hit_lined)
		fr_ray.queue_free()

	# Live behavioral verification of all 4 new champion archetypes side-by-side against a baseline ELITE!
	d._enter_level(5, 0, "wilderness", {}, null)
	d.queue_clear()
	d._dismiss_encounter()
	var c_mid: Vector3 = d.stage.entry_posts(1)[0]
	var spot := func(dx: float, dz: float) -> Vector3:
		var p := Vector3(c_mid.x + dx, c_mid.y, c_mid.z + dz)
		if d.stage.has_method("ground_y"):
			p.y = float(d.stage.ground_y(p.x, p.z))
		return p
	d._spawn_spec({"kind": "watcher", "species": "hollow_warden", "cost": 3.0, "elite": true}, spot.call(-8.0, -6.0))
	var m_elite = d._mobs[d._mobs.size() - 1]
	d._spawn_spec({"kind": "watcher", "species": "hollow_warden", "cost": 3.0, "elite": true, "archetype": "rampaging"}, spot.call(-4.0, -6.0))
	var m_ramp = d._mobs[d._mobs.size() - 1]
	d._spawn_spec({"kind": "watcher", "species": "hollow_warden", "cost": 3.0, "elite": true, "archetype": "vibrant"}, spot.call(0.0, -6.0))
	var m_vib = d._mobs[d._mobs.size() - 1]
	d._spawn_spec({"kind": "watcher", "species": "hollow_warden", "cost": 3.0, "elite": true, "archetype": "spelltwister"}, spot.call(4.0, -6.0))
	var m_twist = d._mobs[d._mobs.size() - 1]
	d._spawn_spec({"kind": "watcher", "species": "hollow_warden", "cost": 3.0, "elite": true, "archetype": "armored"}, spot.call(8.0, -6.0))
	var m_arm = d._mobs[d._mobs.size() - 1]
	for _af in 3:
		await physics_frame

	# Check overhead labels & metadata
	_check(str((m_elite.get_node(CorpseHold.RANK_TAG) as Label3D).text) == "ELITE"
		and str((m_ramp.get_node(CorpseHold.RANK_TAG) as Label3D).text) == "RAMPAGING"
		and str((m_vib.get_node(CorpseHold.RANK_TAG) as Label3D).text) == "VIBRANT"
		and str((m_twist.get_node(CorpseHold.RANK_TAG) as Label3D).text) == "SPELLTWISTER"
		and str((m_arm.get_node(CorpseHold.RANK_TAG) as Label3D).text) == "ARMORED",
		"all 5 ranked mob types show their exact 3D overhead titles")

	# RAMPAGING: faster movement, faster attack cadence, stronger blows
	_check(float(m_ramp.profile.run_speed) > float(m_elite.profile.run_speed) * 1.30
		and float(m_ramp.swing_gap_scale) < float(m_elite.swing_gap_scale) * 0.80
		and float(m_ramp.blow_scale) > float(m_elite.blow_scale) * 1.18,
		"RAMPAGING moves faster (%.2f vs %.2f), swings faster (gap %.2f vs %.2f), and hits harder (%.2f vs %.2f)" % [
			float(m_ramp.profile.run_speed), float(m_elite.profile.run_speed),
			float(m_ramp.swing_gap_scale), float(m_elite.swing_gap_scale),
			float(m_ramp.blow_scale), float(m_elite.blow_scale)])

	# VIBRANT: huge health pool + continuous regeneration
	_check(float(m_vib.max_health) > float(m_elite.max_health) * 1.70,
		"VIBRANT has massive boosted health pool (%.0f vs elite %.0f)" % [float(m_vib.max_health), float(m_elite.max_health)])
	m_vib.health = m_vib.max_health * 0.50
	var vib_before := float(m_vib.health)
	for _rt in 8:
		d._tick_archetypes(0.25)
	_check(float(m_vib.health) > vib_before + m_vib.max_health * 0.06,
		"VIBRANT rapidly regenerates health over 2s (%.1f -> %.1f / %.1f)" % [vib_before, float(m_vib.health), float(m_vib.max_health)])

	# SPELLTWISTER: registered in EliteConductor with full boss 5-spell book & pops off spells like a boss!
	var tw_rec: Dictionary = d.elite_rites._members.get(m_twist, {})
	var el_rec: Dictionary = d.elite_rites._members.get(m_elite, {})
	_check(bool(tw_rec.get("spelltwister", false)) and (tw_rec.get("ids", []) as Array).size() == 5
		and (el_rec.get("ids", []) as Array).size() == 3,
		"SPELLTWISTER learns all 5 boss rites (vs 3 for normal elite)")
	run.body.global_position = spot.call(4.0, -1.5)
	run.body.floor_pending = false
	run.body.downed = false
	run.body.alive = true
	m_twist.state = "CIRCLE"
	d.elite_rites._next_cast = 0.0
	d.elite_rites._poll = 0.0
	tw_rec["ready"] = 0.0
	d.elite_rites.step(0.25)
	var tw_cast_live := false
	for r_cast in d.elite_rites._live.values():
		if r_cast.caster == m_twist:
			tw_cast_live = true
			break
	_check(tw_cast_live, "SPELLTWISTER pops off live boss-tier EliteRite spells in combat")

	# ARMORED: 55% incoming damage reduction!
	m_elite.guard_between_swings = false; m_elite._guard_left = 0.0
	m_arm.guard_between_swings = false; m_arm._guard_left = 0.0
	var el_hp0 := float(m_elite.health)
	var arm_hp0 := float(m_arm.health)
	m_elite.take_damage(100.0, 1, false)
	m_arm.take_damage(100.0, 1, false)
	var el_lost := el_hp0 - float(m_elite.health)
	var arm_lost := arm_hp0 - float(m_arm.health)
	_check(is_equal_approx(arm_lost, el_lost * 0.45),
		"ARMORED reduces incoming damage by 55%% (armored lost %.1f vs elite lost %.1f)" % [arm_lost, el_lost])

	# Co-op replica parity for new champion archetypes
	var rep_ev: Dictionary = d._mob_events.get(str(m_twist.name), {})
	var rep_node = d._build_replica(rep_ev, d.stage)
	_check(is_instance_valid(rep_node) and str((rep_node.get_node(CorpseHold.RANK_TAG) as Label3D).text) == "SPELLTWISTER"
		and str(rep_node.get_meta(&"bar_tag", "")) == "SPELLTWISTER",
		"co-op replica displays SPELLTWISTER overhead tag and colored bar metadata")
	if is_instance_valid(rep_node):
		rep_node.queue_free()
	d._dismiss_encounter()

	# 5g. Spellbook & Hotbar Reorganization when player owns >7 active skills
	var sb_who: int = world.controller.player_for_peer(1)
	run.lectern_ranks.clear()
	run.armor.clear()
	run.equip_weapon_piece({
		"uid": "sb-staff", "slot": "main", "item_id": "staff_fire", "level": 5,
		"name": "Ember Staff", "rarity": "rare",
		"stats": {"fire_damage_mult": 0.10}, "grants": {"fireball": 1},
	}, false)
	run.armor["ring"] = {
		"uid": "sb-ring", "slot": "ring", "item_id": "ring_blood", "level": 5,
		"name": "Harvest Ring", "rarity": "epic", "stats": {},
		"skill_bonus": {"soul_harvest": 1, "bone_spear": 1},
	}
	run.engine.set_worn(run.worn_all())
	# Unlock 8 more active skills via Lectern -> 11 total active skills (> 7 hotbar boxes!)
	for sk_node in ["fireball", "fire_nova", "fire_ray", "meteor", "raise_dead", "bladestorm", "barrage", "fan_of_knives"]:
		run.lectern_ranks[sk_node] = 1
	run.apply_stats()
	# Fill all 7 hotbar boxes explicitly
	d.lectern_bind(1, "rmb", "fireball")
	d.lectern_bind(1, "f", "fire_nova")
	d.lectern_bind(1, "g", "fire_ray")
	d.lectern_bind(1, "1", "meteor")
	d.lectern_bind(1, "2", "raise_dead")
	d.lectern_bind(1, "3", "soul_harvest")
	d.lectern_bind(1, "4", "bladestorm")
	# Buying a 12th skill while all 7 boxes are full succeeds and routes it cleanly to Spellbook!
	var buy_overflow: Dictionary = run.buy_lectern_node("throw", 99999)
	_check(bool(buy_overflow.ok) and "Spellbook" in str(buy_overflow.message)
		and run.body.skill_for_slot("4") == "bladestorm" and run.unlocked_active_skills().has("throw"),
		"buying a skill with all 7 hotbar boxes full stores it in Spellbook without overwriting hotbar (%s)" % str(buy_overflow.message))
	var unlocked_all: Array[String] = run.unlocked_active_skills()
	_check(unlocked_all.size() >= 11 and unlocked_all.has("barrage") and unlocked_all.has("fan_of_knives")
		and unlocked_all.has("bone_spear") and unlocked_all.has("soul_harvest"),
		"unlocked_active_skills() exposes all >=11 Lectern + Weapon + Gear active skills (got %d)" % unlocked_all.size())
	# Press KEY_U to open Spellbook directly, verify all >=11 spell cards and zero layout jump on tab switch
	var key_u := InputEventKey.new()
	key_u.keycode = KEY_U
	key_u.pressed = true
	world._unhandled_input(key_u)
	await process_frame
	_check(world.paperdoll.is_spellbook_open() and world.paperdoll.spellbook_board.spell_cards.size() == unlocked_all.size(),
		"KEY_U opens Spellbook showing all %d active skills (cards=%d)" % [unlocked_all.size(), world.paperdoll.spellbook_board.spell_cards.size()])
	var sb_col_rect: Rect2 = world.paperdoll._column.get_global_rect()
	# Drag an overflow Spellbook skill (barrage) onto hotbar slot [1] (which currently holds meteor)
	var board = world.paperdoll.spellbook_board
	var drag_barrage: Dictionary = board.spell_cards["barrage"]._get_drag_data(Vector2.ZERO)
	_check(board.hotbar_cards["1"]._can_drop_data(Vector2.ZERO, drag_barrage), "hotbar box accepts Spellbook card drop")
	board.hotbar_cards["1"]._drop_data(Vector2.ZERO, drag_barrage)
	_check(run.body.skill_for_slot("1") == "barrage" and board.spell_cards.has("meteor")
		and (board.spell_cards["meteor"].bound_slots as Array).is_empty(),
		"dropping overflow Spellbook skill onto [1] equips Barrage and keeps displaced Meteor in Spellbook")
	# Drag hotbar box [2] (raise_dead) onto hotbar box [f] (fire_nova) -> swaps cleanly with zero duplicates!
	var drag_slot2: Dictionary = board.hotbar_cards["2"]._get_drag_data(Vector2.ZERO)
	board.hotbar_cards["f"]._drop_data(Vector2.ZERO, drag_slot2)
	_check(run.body.skill_for_slot("f") == "raise_dead" and run.body.skill_for_slot("2") == "fire_nova",
		"dragging hotbar box [2] onto [F] swaps Raise Dead and Fire Nova cleanly")
	# Click a 1-click slot pill on Meteor to bind it to [4], then click its active pill to clear [4]!
	(board.spell_cards["meteor"].slot_pills["4"] as Button).pressed.emit()
	_check(run.body.skill_for_slot("4") == "meteor", "1-click slot pill binds Meteor directly to [4]")
	(board.spell_cards["meteor"].slot_pills["4"] as Button).pressed.emit()
	_check(run.body.skill_for_slot("4").is_empty(), "clicking active slot pill clears [4] cleanly")
	# Clearing a gear-granted skill (soul_harvest on [3]) must stick even after apply_stats() runs!
	board.select_slot("3")
	board._clear_button.pressed.emit()
	run.apply_stats()
	_check(run.body.skill_for_slot("3").is_empty() and run.unlocked_active_skills().has("soul_harvest"),
		"clearing a gear-granted skill stays cleared after apply_stats() while remaining in Spellbook")
	# Switching between SPELLBOOK and INVENTORY keeps exact window geometry and shows [BOOK] overflow tiles
	world.paperdoll.set_view("inventory")
	await process_frame
	_check(world.paperdoll._column.get_global_rect().is_equal_approx(sb_col_rect)
		and world.paperdoll._shelves.cells.has("spellbook:fan_of_knives")
		and world.paperdoll._shelves.cells.has("spellbook:soul_harvest"),
		"switching Spellbook -> Inventory preserves exact layout and lists overflow [BOOK] skills")
	# Pressing KEY_U from Inventory switches to Spellbook; pressing KEY_U again closes it
	world._unhandled_input(key_u)
	_check(world.paperdoll.is_spellbook_open(), "KEY_U switches from Inventory directly to Spellbook")
	world._unhandled_input(key_u)
	_check(not world.paperdoll.is_open(), "second KEY_U closes the Spellbook")
	# Combat HUD [U] Spellbook badge shows overflow count when >0 skills remain stored
	world.roguelite_hud._refresh_level()
	_check(world.roguelite_hud._spellbook_badge.visible and "+" in world.roguelite_hud._spellbook_count_lbl.text,
		"combat HUD displays glowing [U] +N BOOK badge when extra skills sit in Spellbook (%s)" % world.roguelite_hud._spellbook_count_lbl.text)
	var _unused_sb_who := sb_who

	# 5h. "The Bois" exact character copies: full visual/dual-wield kit, active buffs,
	# exact 1.0x damage/defense/bonuses (via bonus_run), multi-slot active spell rotation,
	# bow multi-shot inheritance, and wire validity with empty F/G slots.
	var BoysScript = preload("res://scripts/skills/the_boys.gd")
	var BoysWire = preload("res://scripts/skills/the_boys_wire.gd")
	var SkillEffectsScript = preload("res://scripts/skills/skill_effects.gd")
	var ElementsScript = preload("res://scripts/elements.gd")
	d._enter_level(4, 0, "wilderness", {}, null)
	d._free_mobs()
	run.lectern_ranks.clear()
	run.lectern_ranks["dual_wield"] = 1
	run.lectern_ranks["the_boys"] = 2
	run.lectern_ranks["fireball"] = 2
	run.lectern_ranks["fire_nova"] = 2
	run.lectern_ranks["fire_ray"] = 2
	run.lectern_ranks["meteor"] = 2
	run.lectern_ranks["ember_edge"] = 2
	run.lectern_ranks["bladestorm"] = 2
	run.lectern_ranks["soul_harvest"] = 2
	run.lectern_ranks["pyro_ember_veins"] = 3
	run.lectern_ranks["vit_thick_blood"] = 2
	run.armor.clear()
	run.armor["chest"] = {
		"uid": "boy-chest", "slot": "chest", "item_id": "armor_mail_chest",
		"set": int(root.get_node("PlayerState").ITEMS.armor_mail_chest.set), "level": 6,
		"name": "Valor Mail", "rarity": "rare",
		"stats": {"fire_damage_mult": 0.35, "melee_damage_mult": 0.40, "spell_damage_mult": 0.35, "move_mult": 0.15},
	}
	run.equip_weapon_piece({
		"uid": "boy-main", "slot": "main", "item_id": "sword_short", "level": 6,
		"name": "Sunblade", "rarity": "rare",
		"stats": {"local_phys_flat": 12.0, "local_phys_pct": 0.30},
	}, false)
	var boy_dw_ok: Dictionary = run.equip_offhand_piece({
		"uid": "boy-off", "slot": "main", "item_id": "hatchet_makeshift", "level": 6,
		"name": "Offhand Axe", "rarity": "rare",
		"stats": {"local_phys_flat": 8.0},
	}, false)
	_check(bool(boy_dw_ok.ok), "setup dual-wield loadout before summoning The Bois")
	run.apply_stats()
	d.lectern_bind(1, "f", "fire_nova")
	d.lectern_bind(1, "g", "meteor")
	d.lectern_bind(1, "1", "the_boys")
	d.lectern_bind(1, "2", "soul_harvest")
	d.lectern_bind(1, "3", "bladestorm")
	d.lectern_bind(1, "4", "fire_ray")
	# Activate Ember Edge on caster before summoning so Boys inherit live buffs too!
	run.body.ember_edge.activate(run.body, 2, 1)
	var boy_spawn: Vector3 = d.stage.entry_posts(1)[0]
	run.body.global_position = boy_spawn
	run.body.floor_pending = false
	run.body.downed = false
	run.body.alive = true
	run.slot_cooldowns.clear()
	var boy_mob_pos := boy_spawn + Vector3(3.2, 0.0, 0.0)
	if d.stage.has_method("ground_y"):
		boy_mob_pos.y = float(d.stage.ground_y(boy_mob_pos.x, boy_mob_pos.z))
	d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, boy_mob_pos)
	var boy_mob = d._mobs[d._mobs.size() - 1]
	boy_mob.set_physics_process(false)
	boy_mob.max_health = 5000.0
	boy_mob.health = 5000.0
	await physics_frame
	var summoned_boys := SkillRunner.launch_slot(world, run.body, "1", boy_mob.global_position)
	_check(summoned_boys and run.body.has_meta(BoysScript.KEY), "The Bois summons via slot [1]")
	var crew = run.body.get_meta(BoysScript.KEY)
	_check(crew != null and crew.members.size() == 2 and is_instance_valid(crew.members[0]),
		"Lv2 The Bois spawns 2 exact copies")
	var b0 = crew.members[0]
	_check(b0.is_boy and b0.roguelite == null and b0.bonus_run() == run,
		"Boy keeps roguelite=null while sharing summoner RunPlayer via bonus_run()")
	_check(b0.rig.held_main_id == "sword_short" and b0.rig.held_off_id == "hatchet_makeshift"
		and b0.rig.weapon == "dual" and b0.rig.armor_bits() == run.body.rig.armor_bits()
		and b0.rig.starter_armor_mask == run.body.rig.starter_armor_mask
		and is_equal_approx(b0.rig.run_rate_scale, run.body.rig.run_rate_scale),
		"Boy is an exact visual, dual-wield, armor, and 1.0x speed copy of the caster")
	_check(b0.ember_edge.left > 0.0 and is_equal_approx(b0.roguelite_move_scale(), run.body.roguelite_move_scale()),
		"Boy inherits active Ember Edge buff and exact move speed bonuses")
	# Exact damage & elemental parity (no 0.25x nerf!)
	var b_strike = SkillEffectsScript.commit(b0)
	_check(b_strike != null and b_strike.power >= 0.99,
		"Boy deals full 1.0x exact copy damage (got %.2fx instead of 0.25x)" % (b_strike.power if b_strike != null else 0.0))
	var p_fire_mult: float = ElementsScript.multiplier(boy_mob, ElementsScript.FIRE, run.body)
	var b_fire_mult: float = ElementsScript.multiplier(boy_mob, ElementsScript.FIRE, b0)
	_check(is_equal_approx(b_fire_mult, p_fire_mult) and b_fire_mult > 1.25,
		"Boy inherits exact elemental damage multipliers (boy=%.2f vs player=%.2f)" % [b_fire_mult, p_fire_mult])
	var p_swing: Dictionary = run.body.roguelite_melee_swing(20.0, "right")
	var b_swing: Dictionary = b0.roguelite_melee_swing(20.0, "right")
	_check(b_swing.damage > 30.0 and is_equal_approx(float(b_swing.reach), float(p_swing.reach)),
		"Boy inherits local weapon flat/pct and melee damage multipliers (boy=%.1f vs player=%.1f)" % [float(b_swing.damage), float(p_swing.damage)])
	# Exact defense parity (no 4x paper penalty and zero player pool_debt mutation!)
	var debt_before: float = run._pool_debt
	var hp_p0: float = run.body.health
	var hp_b0: float = b0.health
	run.body.take_damage(20.0, 99, false, false)
	b0.take_damage(20.0, 99, false, false)
	var p_lost := hp_p0 - float(run.body.health)
	var b_lost := hp_b0 - float(b0.health)
	_check(b_lost <= p_lost * 1.15 and is_equal_approx(run._pool_debt, debt_before),
		"Boy takes 1.0x copy damage with defensive bonuses instead of 4x (boy lost %.1f vs player %.1f)" % [b_lost, p_lost])
	# Multi-slot active spell rotation: tick crew so Boy casts across multiple hotbar slots (F, G, 2, 3, 4)!
	var p_f_cd_pre := float(run.slot_cooldowns.get("f", 0.0))
	var p_g_cd_pre := float(run.slot_cooldowns.get("g", 0.0))
	var p_2_cd_pre := float(run.slot_cooldowns.get("2", 0.0))
	for _bt in 45:
		crew._physics_process(0.05)
	var b0_cds: Dictionary = crew._member_cds[0]
	_check(b0_cds.size() >= 3 and not b0_cds.has("1"),
		"Boy casts multiple active spells across hotbar slots F/G/2/3/4 without recasting The Bois (%s)" % str(b0_cds.keys()))
	_check(is_equal_approx(float(run.slot_cooldowns.get("f", 0.0)), p_f_cd_pre)
		and is_equal_approx(float(run.slot_cooldowns.get("g", 0.0)), p_g_cd_pre)
		and is_equal_approx(float(run.slot_cooldowns.get("2", 0.0)), p_2_cd_pre),
		"Boy spell casts use their own cooldowns without consuming the player's hotbar cooldowns")
	# Wire packet stays valid even if F or G slot is empty!
	b0.skill_f_id = ""
	var wire_pkt = BoysScript.pack(run.body)
	_check(BoysWire.valid(wire_pkt), "The Boys co-op wire packet stays valid when F/G slot is empty")
	BoysScript.clear(run.body)

	# Bow Boy inherits full multi-shot / split arrows & arrow bonuses via RunDirector.fire()
	run.unequip_offhand(false)
	run.equip_weapon_piece({
		"uid": "boy-bow", "slot": "main", "item_id": "bow_recurve", "level": 6,
		"name": "Stormbow", "rarity": "rare",
		"stats": {"local_phys_flat": 10.0, "arrow_damage_mult": 0.45, "pierce": 2.0},
	}, false)
	run.take_mod("split_shot")
	run.apply_stats()
	BoysScript.summon(world, d.stage, run.body, 1)
	var bow_crew = run.body.get_meta(BoysScript.KEY)
	var bow_boy = bow_crew.members[0]
	var boy_proj_before: int = world.projectiles.size()
	var fired_boy: bool = d.fire(bow_boy, bow_boy.global_position + Vector3.UP, Vector3.FORWARD, 40.0, 1.0)
	var spawned_arrows: int = world.projectiles.size() - boy_proj_before
	_check(fired_boy and spawned_arrows >= 2 and world.projectiles.back().shooter == bow_boy
		and int(world.projectiles.back().pierce) >= 2,
		"Bow Boy fires multi-shot piercing arrows with player's exact bow bonuses (arrows=%d)" % spawned_arrows)
	BoysScript.clear(run.body)
	d._dismiss_encounter()

	# 6. Supplies (bandages & potions) and gold are strictly session/run-level and wiped on run end
	world.warband.add_supply("bandage", 5)
	world.warband.add_supply("potion", 4)
	_check(world.warband.supply_count("bandage") >= 5 and world.warband.supply_count("potion") >= 4,
		"bandages and potions accumulate during a run")
	d._close_run()
	_check(world.warband.supply_count("bandage") == 0 and world.warband.supply_count("potion") == 0,
		"returning to town clears all run bandages and potions back to 0")
	_check(world.warband.gold() == root.get_node("PlayerState").STARTING_CREDITS,
		"returning to town resets run gold cleanly")
	_check(not world.warband.save_state() and not root.get_node("PlayerState").save_state()
		and not root.get_node("Roguelite").save_meta(),
		"zero gameplay state persists to disk")

	world.queue_free()
	await process_frame
	print("LOOP_OVERHAUL_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _check_static_tuning() -> void:
	_check(is_equal_approx(Director.LEVEL_LENGTH, 1.0), "LEVEL_LENGTH raised to 1.0")
	_check(is_equal_approx(Director.ENEMY_COUNT_SCALE, 0.75), "enemy counts reduced by 25% (0.75x)")
	_check(is_equal_approx(Director.EARLY_SPAWN_INTERVAL_MULT, 4.5), "early floor spawn intervals slowed to 4.5x")
	_check(Director.EARLY_BROOD_PACK == 2, "early floor brood hatches reduced to 2 per beat")
	_check(is_equal_approx(Director.early_spawn_interval_mult(1), 4.5)
		and is_equal_approx(Director.early_spawn_interval_mult(3), 4.5)
		and is_equal_approx(Director.early_spawn_interval_mult(5), 3.5)
		and is_equal_approx(Director.early_spawn_interval_mult(7), 2.2)
		and is_equal_approx(Director.early_spawn_interval_mult(9), 1.5)
		and is_equal_approx(Director.early_spawn_interval_mult(10), 1.0),
		"early floor spawn interval multiplier slows floors 1..9 smoothly and restores 1.0x at floor 10+")
	_check(Director.MAP_SWEEP_PARTY_CLEAR >= 11.0, "safe entry radius widened around camp props")
	_check(FlyingMob.BAT_FLIGHT_RATE <= 0.55, "Screech bat flight speed nerfed")
	for p in FlyingMob.ZIG_PERIODS:
		_check(float(p) >= 0.65, "Screech bat zig period slowed (%s)" % p)
	_check(RelicPosts.MARKET_KINDS.is_empty(), "market fountains removed")
	_check(RelicPosts.WELL_CHANCE <= 0.10, "combat fountains rare")
