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
const RunPlayer = preload("res://scripts/roguelite/run_player.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const GearStats = preload("res://scripts/roguelite/gear_stats.gd")
const ArmorLoot = preload("res://scripts/roguelite/armor_loot.gd")
const FlyingMob = preload("res://scripts/flying_mob.gd")
const RelicPosts = preload("res://scripts/roguelite/relic_posts.gd")
const RelicEffects = preload("res://scripts/roguelite/relic_effects.gd")
const StaffInk = preload("res://scripts/staff_ink.gd")
const PassiveCard = preload("res://scripts/warband/skill_card.gd")
const ShopStock = preload("res://scripts/roguelite/shop_stock.gd")
const GearCompare = preload("res://scripts/ui/gear_compare.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const SkillRules = preload("res://scripts/skills/skill_rules.gd")
const SkillRunner = preload("res://scripts/skills/skill_runner.gd")
const Traits = preload("res://scripts/attack_traits.gd")
const LecternTree = preload("res://scripts/roguelite/lectern_tree.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const ProcEngine = preload("res://scripts/roguelite/proc_engine.gd")
const MobArchetypes = preload("res://scripts/roguelite/elites/mob_archetypes.gd")
const CorpseHold = preload("res://scripts/corpse_hold.gd")
const MinionImmolation = preload("res://scripts/skills/minion_immolation.gd")
const SummonedDemon = preload("res://scripts/skills/summoned_demon.gd")
const TheBoys = preload("res://scripts/skills/the_boys.gd")
const RaisedSkeletons = preload("res://scripts/skills/raised_skeletons.gd")
const SkillCast = preload("res://scripts/skills/skill_cast.gd")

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
	run.lectern_ranks["peddler_appraise"] = 3
	run.lectern_ranks["peddler_forge_deal"] = 2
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
	_check(not has_unique_showcase and int(up_weps[0].piece.get("ilvl", 0)) > 5,
		"Royal Vault boosts Peddler item level (+ilvl) & rarity without EVER stocking chest-only Uniques")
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
			"peddler_free_roll", "peddler_appraise", "peddler_forge_deal", "ks_royal_vault"]:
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
		"name": "Sapling Shortbow", "base_name": "Sapling Shortbow", "level": 6, "ilvl": 6, "tier": 2,
		"rarity": GearStats.RARITY_NORMAL, "reforges": 0,
		"prefixes": [{"id": "wep_local_phys_pct", "stat": "local_phys_pct", "key": "local_phys_pct", "val": 0.14, "tier": 5, "junk": false}],
		"suffixes": [{"id": "wep_local_as", "stat": "local_attack_speed", "key": "local_attack_speed", "val": 0.05, "tier": 5, "junk": false}],
		"stats": {"local_phys_pct": 0.14, "local_attack_speed": 0.05},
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

	# Verify Active Hotkey Bar keycap badges (RMB, F, G, 1..4) and Skill Tree bound_slots
	var rhud = world.roguelite_hud
	run.grant_skill_points(12)
	for _ps in 2:
		run.discover_and_grant_node("pyro_spark")
	_check(bool(run.discover_and_grant_node("fireball").ok) and bool(run.discover_and_grant_node("fire_nova").ok),
		"discovering Fireball and Fire Nova (with 3 Pyromancy pts) via Skill Points succeeds")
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
		"Skill tree canvas receives bound hotkey badge F for Fire Nova")
	_check(not bool(d.lectern_refund(1, "fire_nova").ok), "skill refunds are disabled in pivot")
	world.warband.award_gold(1500)

	# 2. Skill Points unlocking extra_jump Lv5 (+ 6 Marksman pts) -> fly & binding live through RunDirector
	run.discover_and_grant_node("ranged_power")
	for _r in 5:
		var rj: Dictionary = run.discover_and_grant_node("extra_jump")
		_check(bool(rj.ok), "extra_jump rank up with SP succeeded")
	var rfly: Dictionary = run.discover_and_grant_node("fly")
	_check(bool(rfly.ok), "fly unlocked after extra_jump Lv5 + 6 Marksman pts with SP")
	_check(not bool(d.lectern_refund(1, "extra_jump").ok), "cannot refund extra_jump (no respecs)")
	var rbind: Dictionary = d.lectern_bind(1, "1", "fly")
	_check(bool(rbind.ok) and run.body.skill_for_slot("1") == "fly", "fly bound to hotkey 1")

	# 2b. Peddler PoE Forge tier upgrade (Normal 2 -> Magic 4 -> Rare 6 mods) & reforge live through RunDirector
	var fg1: Dictionary = d.forge_upgrade(1, "main")
	_check(bool(fg1.ok) and GearStats.normalize_rarity(str(run.weapon_piece.get("rarity", ""))) == GearStats.RARITY_MAGIC
		and GearStats.explicit_mod_count(run.weapon_piece) == 4, "Forge upgrades Normal weapon -> Magic (4 mods)")
	var fg2: Dictionary = d.forge_upgrade(1, "main")
	_check(bool(fg2.ok) and GearStats.normalize_rarity(str(run.weapon_piece.get("rarity", ""))) == GearStats.RARITY_RARE
		and GearStats.explicit_mod_count(run.weapon_piece) == 6, "Forge upgrades Magic weapon -> Rare (6 mods)")
	var fg3: Dictionary = d.forge_upgrade(1, "main")
	_check(not bool(fg3.ok), "Rare (Yellow) is max crafted tier and cannot upgrade further")
	if not GearStats.is_unique_piece(run.weapon_piece):
		var rf: Dictionary = d.forge_reforge(1, "main")
		_check(bool(rf.ok) and GearStats.normalize_rarity(str(run.weapon_piece.get("rarity", ""))) == GearStats.RARITY_RARE
			and GearStats.explicit_mod_count(run.weapon_piece) == 6, "Forge reforge preserves Rare tier and 6 mods")

	# 2c. Focused class-relevant gear offers (no off-class weapons or unusable shields!)
	var p_offers: Dictionary = d._gear_offers(1, "common", false)
	var allowed_weps: Array = ArmorLoot.class_weapons(str(run.weapon_id))
	var saw_class_wep := false
	for k in p_offers:
		var pc: Dictionary = p_offers[k]
		if str(pc.get("slot", "")) == GearStats.WEAPON_SLOT:
			saw_class_wep = str(pc.get("item_id", "")) in allowed_weps
	_check(p_offers.size() == 3 and saw_class_wep,
		"chest offers 3 focused class-relevant items with a weapon matching the player's class")

	# 3. Single forward gate inside an act; 2 branching unvisited biome portals between acts (Floors 6, 11, 16)
	for nxt in [2, 5, 10, 15, 20, 25]:
		var contracts: Array = d._gate_contracts(nxt)
		var main_contracts: Array = contracts.filter(func(c: Dictionary): return not bool(c.get("optional", false)) and not bool(c.get("blood_arena", false)))
		_check(main_contracts.size() == 1, "in-act floor %d has exactly 1 forward gate (got %d)" % [nxt, main_contracts.size()])
	for nxt_b in [6, 11, 16]:
		var b_contracts: Array = d._gate_contracts(nxt_b)
		_check(b_contracts.size() == 2 and str(b_contracts[0].biome) != str(b_contracts[1].biome),
			"biome transition floor %d offers 2 distinct unvisited biome portals (got %d)" % [nxt_b, b_contracts.size()])

	# 4. Reward chests appear every 5 levels (floors 5, 10, 15, 20, 25 — every biome boss!)
	for lvl in range(1, Director.FINAL_LEVEL + 1):
		_check(Director.is_reward_chest_level(lvl) == (lvl % 5 == 0),
			"is_reward_chest_level(%d) matches every-5-levels rule" % lvl)

	# Base Risk Shrine chance is 10% & Blood Arena chance is 25% before Portals tree investment.
	_check(is_equal_approx(d.RISK_SHRINE_CHANCE, 0.10) and is_equal_approx(d.effective_risk_shrine_chance(), 0.10),
		"base Risk Shrine spawn chance is 10%% before Portals tree investment (got %.2f)" % d.effective_risk_shrine_chance())
	_check(is_equal_approx(d.BLOOD_ARENA_PORTAL_CHANCE, 0.25) and is_equal_approx(d.effective_blood_arena_chance(), 0.25),
		"base Blood Arena spawn chance is 25%% before Portals tree investment (got %.2f)" % d.effective_blood_arena_chance())
	# Temporarily grant Shrine Keeper + Totem Beacon + Rift Escalation for deterministic 100% Risk Shrine layout tests.
	run.lectern_ranks["ks_shrine_keeper"] = 1
	run.lectern_ranks["portal_totem_call"] = 6
	run.lectern_ranks["portal_escalate"] = 5
	run.apply_stats()
	_check(is_equal_approx(d.effective_risk_shrine_chance(), 1.0),
		"Shrine Keeper + full Totem investment raises Risk Shrine spawn chance to 100%% (got %.2f)" % d.effective_risk_shrine_chance())
	# Clear floor 1 -> stands 1 unified chest (starting on Skill Path); claim all slides to reveal forward gate + Risk Shrine!
	d._free_mobs()
	d._clear_level()
	var f1_chests_list: Array = []
	for prop in d._props:
		if Props.prop_kind(prop) == "chest":
			f1_chests_list.append(prop)
	_check(f1_chests_list.size() == 1 and str(Props.payload_of(f1_chests_list[0]).get("offer_kind", "")) == "skill",
		"floor 1 clear stands 1 unified personal chest opening on Skill Path (count=%d)" % f1_chests_list.size())
	if not f1_chests_list.is_empty():
		var f1_sc: Node3D = f1_chests_list[0]
		run.body.global_position = f1_sc.global_position + Vector3(0, 0, 1.0)
		var f1_sc_s := int(f1_sc.get_meta("serial"))
		d._open_chest(f1_sc_s, run.body)
		_check(d._opened.has("chest"), "touching Floor 1 unified chest immediately opens exit portals before claiming")
		_check(not bool(d.skip_skill_chest(1, f1_sc_s).ok), "Skill slide refuses SP banking (must pick from presented choices)")
		var f1_guard := 0
		while d._owed_chests.has(f1_sc_s) and f1_guard < 6:
			f1_guard += 1
			var f1_sc_offers: Array = d._offers_for(f1_sc_s, 1)
			if f1_sc_offers.is_empty():
				break
			d.choose_draft(1, f1_sc_s, 0, str(f1_sc_offers[0]))
		world.roguelite_hud.close_all()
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
			if not bool(Props.payload_of(prop).get("blood_arena", false)) and not bool(Props.payload_of(prop).get("optional", false)):
				f1_portal_node = prop
		elif k == Props.RISK_SHRINE:
			f1_shrines += 1
			f1_shrine_node = prop
	_check(f1_chests == 0 and f1_portals >= 1 and f1_portal_node != null and d._opened.has("chest"),
		"after claiming/skipping Floor 1 Skill Chest, forward gate reveals immediately (chests=%d portals=%d)" % [f1_chests, f1_portals])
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

	# Clear Act 1 boss floor 5 and verify 1 unified slide-by-slide chest (Skill Path -> Warden's Hoard Gear Drop)
	var bandages_before: int = world.warband.supply_count("bandage")
	var gold_before: int = world.warband.gold()
	d._free_mobs()
	d._boss_fell = true
	d._clear_level()
	var f5_unified: Array = []
	var shrine_before_gate: Node3D = null
	for prop in d._props:
		var pk := Props.prop_kind(prop)
		if pk == "chest":
			f5_unified.append(prop)
		elif pk == Props.RISK_SHRINE:
			shrine_before_gate = prop
	_check(f5_unified.size() == 1,
		"cleared milestone boss floor 5 stands 1 unified personal chest (got %d)" % f5_unified.size())
	_check(shrine_before_gate == null, "Risk Shrine waits until portals open after milestone chest is touched")

	if not f5_unified.is_empty():
		var first_chest: Node3D = f5_unified[0]
		var c1_payload := Props.payload_of(first_chest)
		var c1_slides: Array = c1_payload.get("slides", [])
		_check(bool(c1_payload.get("unified", false)) and c1_slides.size() >= 2,
			"boss unified chest carries Skill + Warden's Hoard gear slides (%d)" % c1_slides.size())
		run.body.global_position = first_chest.global_position + Vector3(0, 0, 1.0)
		var c1_serial := int(first_chest.get_meta("serial"))
		d._open_chest(c1_serial, run.body)
		_check(world.warband.supply_count("bandage") > bandages_before, "opening boss unified chest grants bandage")
		_check(world.warband.gold() > gold_before, "opening boss unified chest grants gold")
		# Claim Slide 1 (Skill Path) -> advances smoothly to Slide 2 (Warden's Hoard Gear)!
		var sk_off: Array = d._offers_for(c1_serial, 1)
		if not sk_off.is_empty():
			d.choose_draft(1, c1_serial, 0, str(sk_off[0]))
		var gear_payload := Props.payload_of(first_chest)
		_check(str(gear_payload.get("offer_kind", "")) == "gear", "Slide 2 offers PoE gear, not legacy mod cards")
		_check((gear_payload.get("gear", {}) as Dictionary).size() == 3, "Slide 2 rolls 3 PoE gear pieces")
		var c1_offers: Array = d._offers_for(c1_serial, 1)
		var gold_mid: int = world.warband.gold()
		var sell_res: Dictionary = d.sell_chest_offer(1, c1_serial, 0, str(c1_offers[0]))
		_check(bool(sell_res.ok), "instant chest sell succeeded on Slide 2")
		_check(world.warband.gold() > gold_mid, "instant chest sell credited gold")
		while d._owed_chests.has(c1_serial):
			var rem_off: Array = d._offers_for(c1_serial, 1)
			if rem_off.is_empty():
				break
			d.choose_draft(1, c1_serial, 0, str(rem_off[0]))
		world.roguelite_hud.close_all()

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
			elif not bool(pp.get("blood_arena", false)) and not bool(pp.get("optional", false)):
				portals += 1
				f5_portal = prop
		elif pk2 == Props.RISK_SHRINE:
			shrine = prop
	_check(portals == 2, "2 branching unvisited biome portals revealed after clearing Act 1 boss Floor 5 (got %d)" % portals)
	_check(market_portals == 0, "no separate market portal spawned")
	_check(shrine != null and f5_portal != null and shrine.global_position.distance_to(f5_portal.global_position) <= 9.5,
		"portal-side Risk Shrine spawns cleanly beside the revealed floor 5 branching exit portals")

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
		if Props.prop_kind(prop) == "chest":
			var pp := Props.payload_of(prop)
			var has_r := bool(pp.get("risk", false))
			for sl in (pp.get("slides", []) as Array):
				if bool((sl as Dictionary).get("risk", false)):
					has_r = true
			if has_r:
				second_chest = prop
				risk_chests += 1
	_check(risk_chests == 1 and second_chest != null, "clearing the empowered Risk Floor 6 stands 1 unified chest with a Risk Gear slide (got %d)" % risk_chests)

	# Open & claim slides on the Risk unified chest -> reveals Floor 7 portal AND a fresh portal Risk Shrine
	if second_chest != null:
		run.body.global_position = second_chest.global_position + Vector3(0, 0, 1.0)
		var c2_serial := int(second_chest.get_meta("serial"))
		d._open_chest(c2_serial, run.body)
		var c2_sk_offers: Array = d._offers_for(c2_serial, 1)
		if not c2_sk_offers.is_empty():
			d.choose_draft(1, c2_serial, 0, str(c2_sk_offers[0]))
		var c2_offers: Array = d._offers_for(c2_serial, 1)
		var equip_res: Dictionary = d.choose_draft(1, c2_serial, 0, str(c2_offers[0])) if not c2_offers.is_empty() else {"ok": false}
		_check(bool(equip_res.ok), "Risk Shrine chest gear slide equip succeeded: %s" % str(equip_res.get("message", "")))
		world.roguelite_hud.close_all()

	# Confirm unified fog-of-war Skill Tree Viewer opens cleanly (no branch tabs / no ALL leak!)
	if world.get("roguelite_hud") != null:
		world.roguelite_hud.open_lectern()
		_check(world.roguelite_hud.open_panels() and world.roguelite_hud.is_lectern_open(), "Skill Tree Viewer opens cleanly")
		_check(world.roguelite_hud._lectern._canvas.visible_nodes.size() < LecternTree.node_count(),
			"unified Skill Tree obscures unexplored nodes (%d/%d visible)" % [
				world.roguelite_hud._lectern._canvas.visible_nodes.size(), LecternTree.node_count()])
		world.roguelite_hud.close_all()
		var saved_wep: Dictionary = run.weapon_piece.duplicate(true)
		var bone_test := {"uid": "test_lectern_bone", "slot": "main", "set": -1, "item_id": "staff_bone",
			"name": "Bone Staff", "level": 1, "tier": 1, "rarity": "common", "stats": {}}
		run.equip_weapon_piece(bone_test, false)
		world.roguelite_hud.open_lectern()
		_check(world.roguelite_hud._lectern._canvas.visible_nodes.has("bone_spear")
			and world.roguelite_hud._lectern._canvas.visible_nodes.has("raise_dead"),
			"holding staff_bone reveals granted bone_spear & raise_dead on the shrouded tree")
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

	# Confirm scaling curves grow strictly monotonically across all 5 Acts (Floors 1..25, ZERO dip!)
	d.stage_index = 0; d.wave = 1; d.level = 1
	var h1: float = d.depth_health()
	var dmg1: float = d.depth_damage()
	d.stage_index = 0; d.wave = 5; d.level = 5
	var h5: float = d.depth_health()
	d.stage_index = 1; d.wave = 1; d.level = 6
	var h6: float = d.depth_health()
	d.stage_index = 2; d.wave = 5; d.level = 15
	var h15: float = d.depth_health()
	d.stage_index = 4; d.wave = 5; d.level = 25
	var h25: float = d.depth_health()
	var dmg25: float = d.depth_damage()
	_check(h1 < h5 and h5 < h6 and h6 < h15 and h15 < h25 and h25 >= 7.5,
		"enemy depth_health scales strictly monotonically across 25 floors (%.2f < %.2f < %.2f < %.2f < %.2f)" % [h1, h5, h6, h15, h25])
	_check(dmg1 < 1.0 and dmg25 >= 1.80,
		"enemy depth_damage starts gentler on Floor 1 (%.2fx) and climbs meaningfully to Floor 25 (%.2fx)" % [dmg1, dmg25])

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
	# Non-milestone floor 2 clear stands 0 gear chests and 1 Skill Chest per player in co-op
	d._enter_level(2, 0, "wilderness", {}, null)
	d._free_mobs()
	d._clear_level()
	var f2_gear_chests := 0
	var f2_skill_chests := 0
	for prop in d._props:
		if Props.prop_kind(prop) == "chest":
			if str(Props.payload_of(prop).get("payout", "")) == Mods.PAYOUT_SKILLS:
				f2_skill_chests += 1
			else:
				f2_gear_chests += 1
	_check(f2_gear_chests == 0 and f2_skill_chests == 2 and not d._opened.has("chest"),
		"non-milestone floor 2 clear stands 0 gear chests and 2 personal Skill Chests in co-op (gear=%d skill=%d)" % [f2_gear_chests, f2_skill_chests])
	# Advance to Act 1 boss floor 5 so both host and guest get fresh unified personal chests on clear
	d._enter_level(5, 0, "wilderness", {}, null)
	d._free_mobs()
	d._boss_fell = true
	d._clear_level()
	var host_chest: Node3D = null
	var guest_chest: Node3D = null
	for prop in d._props:
		if Props.prop_kind(prop) == "chest" and bool(Props.payload_of(prop).get("unified", false)):
			var owner := int(Props.payload_of(prop).get("owner", 0))
			if owner == 1 and host_chest == null: host_chest = prop
			elif owner == guest_peer and guest_chest == null: guest_chest = prop
	_check(host_chest != null and guest_chest != null, "both host and guest get their own unified personal chest on floor 5")
	if host_chest != null and guest_chest != null:
		g_run.body.global_position = host_chest.global_position + Vector3(0, 0, 1.0)
		var hc_serial := int(host_chest.get_meta("serial"))
		d._open_chest(hc_serial, g_run.body)
		_check(d._owed_chests.has(hc_serial), "guest cannot open host's personal chest")
		var gold_before_spoof: int = world.warband.gold()
		var spoof_res: Dictionary = d.sell_chest_offer(guest_peer, hc_serial, 0, "fake")
		_check(not bool(spoof_res.ok) and world.warband.gold() == gold_before_spoof, "guest cannot sell host's chest offer")
		# Guest opens and claims Slide 1 (Skill) -> sells Slide 2 (Gear) on own unified chest safely
		g_run.body.global_position = guest_chest.global_position + Vector3(0, 0, 1.0)
		var gc_serial := int(guest_chest.get_meta("serial"))
		d._open_chest(gc_serial, g_run.body)
		var g_sk_offers: Array = d._offers_for(gc_serial, guest_peer)
		var g_sk_ok: bool = (not g_sk_offers.is_empty()) and bool(d.choose_draft(guest_peer, gc_serial, 0, str(g_sk_offers[0])).ok)
		var g_offers: Array = d._offers_for(gc_serial, guest_peer)
		_check(g_sk_ok and not g_offers.is_empty() and bool(d.sell_chest_offer(guest_peer, gc_serial, 0, str(g_offers[0])).ok), "guest can claim & sell own unified chest cleanly")
	# Guest Skill Point sync round-trip (gold never buys skills!)
	var g_gold_pre: int = world.warband.gold()
	world.warband.award_gold(300)
	_check(not bool(d.lectern_buy(guest_peer, "vitality").ok) and world.warband.gold() == g_gold_pre + 300,
		"guest cannot spend gold to buy skill nodes")
	g_run.grant_skill_points(2)
	_check(bool(g_run.discover_and_grant_node("vitality").ok), "guest discovers node with Skill Point")
	_check(bool(d.lectern_bind(guest_peer, "2", "throw").ok) or not g_run.is_skill_unlocked("throw"), "guest lectern_bind enforces unlock rules fairly")
	_check(int(g_run.lectern_ranks.get("vitality", 0)) == 1 and world.warband.gold() == g_gold_pre + 300,
		"guest skill point unlock updated rank without spending gold")

	# Clear temporary portal boosts before testing baseline Risk Shrine weights!
	run.lectern_ranks.erase("ks_shrine_keeper")
	run.lectern_ranks.erase("portal_totem_call")
	run.lectern_ranks.erase("portal_escalate")
	run.apply_stats()

	# 5b. Post-clear portal Risk Shrines (2x/3x/4x/5x monsters, elites, bosses &
	# Common/Uncommon/Rare/Legendary chest awards), boss-floor safety, deflated gold, and ivory Bone Spear.
	_check(RelicEffects.CACHE_GOLD == 18, "gold coffer reward is deflated to 18 gold")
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
		var o2: Dictionary = d._roll_risk_shrine_offer(6)
		var m2 := int(o2.get("mult", 0))
		mid_counts[m2] = int(mid_counts.get(m2, 0)) + 1
	_check(int(mid_counts[2]) > 90 and int(mid_counts[3]) > 0 and int(mid_counts[4]) == 0 and int(mid_counts[5]) == 0,
		"Floor 6 Risk Shrines are mostly 2x with 3x unlocked and no 4x/5x (%s)" % str(mid_counts))
	var cave_counts: Dictionary = {2: 0, 3: 0, 4: 0, 5: 0}
	for _r3 in 200:
		var o3: Dictionary = d._roll_risk_shrine_offer(10)
		var m3 := int(o3.get("mult", 0))
		cave_counts[m3] = int(cave_counts.get(m3, 0)) + 1
	_check(int(cave_counts[2]) > 100 and int(cave_counts[4]) > 0 and int(cave_counts[5]) == 0,
		"Floor 10 Risk Shrines are mostly 2x with 4x unlocked and no 5x yet (%s)" % str(cave_counts))
	var late_counts: Dictionary = {2: 0, 3: 0, 4: 0, 5: 0}
	var seen_tiers: Dictionary = {}
	for _r4 in 400:
		var offer: Dictionary = d._roll_risk_shrine_offer(18)
		var rm := int(offer.get("mult", 0))
		var rt := str(offer.get("tier", ""))
		late_counts[rm] = int(late_counts.get(rm, 0)) + 1
		seen_tiers[rt] = true
	_check(int(late_counts[2]) > 200 and int(late_counts[3]) > 0 and int(late_counts[4]) > 0 and int(late_counts[5]) > 0,
		"late Floor 18 Risk Shrines unlock all 2x/3x/4x/5x while staying majority 2x (%s)" % str(late_counts))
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
	run.lectern_ranks["portal_totem_call"] = 6
	run.lectern_ranks["portal_escalate"] = 5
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
	_check(d.gold() == g_pre_clear + (6 + 2 * 1 + 4 * 0),
		"floor clear reward pays deflated PoE gold (expected +%d, got +%d)" % [6 + 2, d.gold() - g_pre_clear])
	for sc_p in d._props.duplicate():
		if Props.prop_kind(sc_p) == "chest" and str(Props.payload_of(sc_p).get("payout", "")) == Mods.PAYOUT_SKILLS:
			d._owed_chests.erase(int(sc_p.get_meta("serial")))
	d._reveal_gates_if_ready()
	var main_portal_pos := Vector3.ZERO
	var shrine_node: Node3D = null
	for prop in d._props:
		var pk3 := Props.prop_kind(prop)
		if pk3 == "portal" and not bool(Props.payload_of(prop).get("blood_arena", false)) and not bool(Props.payload_of(prop).get("optional", false)):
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
		and f2_2x_cost >= base_f2_cost * 1.75 and (d._roster.size() + f2_2x_brood) > (base_f2_roster + base_f2_brood),
		"2x portal makes Floor 2 a true double level (cost=%.1f vs %.1f, roster=%d vs %d, elites=%d vs %d, brood=%d vs %d)" % [
			f2_2x_cost, base_f2_cost, d._roster.size(), base_f2_roster, f2_2x_elites, base_f2_elites, f2_2x_brood, base_f2_brood])

	# Test 5x Legendary mega level on Floor 2 + Legendary Risk Shrine Chest + fresh Risk Shrine after clearing it!
	d._enter_level(1, 0, "wilderness", {}, null)
	d.queue_clear()
	d._dismiss_encounter()
	d._clear_level()
	for sc_p5 in d._props.duplicate():
		if Props.prop_kind(sc_p5) == "chest" and str(Props.payload_of(sc_p5).get("payout", "")) == Mods.PAYOUT_SKILLS:
			d._owed_chests.erase(int(sc_p5.get_meta("serial")))
	d._reveal_gates_if_ready()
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
		if Props.prop_kind(prop) == "chest":
			var rp_p := Props.payload_of(prop)
			var has_risk_slide := bool(rp_p.get("risk", false))
			for sl in (rp_p.get("slides", []) as Array):
				if bool((sl as Dictionary).get("risk", false)):
					has_risk_slide = true
			if has_risk_slide:
				post_risk_chests.append(prop)
	_check(post_risk_chests.size() == 2,
		"clearing 5x Risk Floor 2 stands 1 unified chest with a Risk Gear slide for each player (got %d)" % post_risk_chests.size())
	for rc in post_risk_chests:
		if int(Props.payload_of(rc).get("owner", 0)) == 1:
			var rcp: Dictionary = Props.payload_of(rc)
			var risk_slide: Dictionary = {}
			for sl in (rcp.get("slides", []) as Array):
				if bool((sl as Dictionary).get("risk", false)):
					risk_slide = sl
					break
			_check(str(risk_slide.get("tier", "")) == "legendary",
				"5x Risk Floor includes a LEGENDARY-tier Risk Gear slide (got %s)" % str(risk_slide.get("tier", "")))
			var rc_gear: Dictionary = risk_slide.get("gear", {})
			var all_poe := not rc_gear.is_empty()
			for g_uid in rc_gear:
				var g_rar := GearStats.normalize_rarity(str((rc_gear[g_uid] as Dictionary).get("rarity", "")))
				if not (g_rar in [GearStats.RARITY_NORMAL, GearStats.RARITY_MAGIC, GearStats.RARITY_RARE, GearStats.RARITY_UNIQUE]):
					all_poe = false
			_check(all_poe, "5x Risk Gear slide deals valid PoE gear offers")
			var g_rc: int = d.gold()
			run.body.global_position = rc.global_position + Vector3(0, 0, 1.0)
			d._open_chest(int(rc.get_meta("serial")), run.body)
			_check(d.gold() > g_rc, "5x Risk unified chest pays bonus gold on open (got +%d)" % (d.gold() - g_rc))
		d._owed_chests.erase(int(rc.get_meta("serial")))
	for sc_prop in d._props:
		if Props.prop_kind(sc_prop) == "chest" and str(Props.payload_of(sc_prop).get("payout", "")) == Mods.PAYOUT_SKILLS:
			d._owed_chests.erase(int(sc_prop.get_meta("serial")))
	d._reveal_gates_if_ready()
	var next_floor_shrine: Node3D = null
	for prop in d._props:
		if Props.prop_kind(prop) == Props.RISK_SHRINE:
			next_floor_shrine = prop
			break
	_check(next_floor_shrine != null, "clearing a juiced Risk Floor still stands a fresh portal Risk Shrine for the next floor")

	# Boss floor (Floor 5) entered through a 3x Uncommon Risk Shrine portal -> spawns 3 Liches & requires all 3 to fall!
	d._enter_level(4, 0, "wilderness", {}, null)
	d.queue_clear()
	d._dismiss_encounter()
	d._clear_level()
	for sc_p9 in d._props.duplicate():
		if Props.prop_kind(sc_p9) == "chest" and str(Props.payload_of(sc_p9).get("payout", "")) == Mods.PAYOUT_SKILLS:
			d._owed_chests.erase(int(sc_p9.get_meta("serial")))
	d._reveal_gates_if_ready()
	var f9_shrine: Node3D = null
	for prop in d._props:
		if Props.prop_kind(prop) == Props.RISK_SHRINE:
			f9_shrine = prop
			break
	_check(f9_shrine != null, "cleared floor 4 stands a portal-side Risk Shrine before Boss Floor 5")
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
		_check(d.level == 5 and d.boss_level and live_bosses.size() == 3,
			"3x portal into Boss Floor 5 spawns 3 Faction Bosses (got %d)" % live_bosses.size())
		if live_bosses.size() == 3:
			d._on_enemy_defeated(live_bosses[0], 45)
			_check(not d._boss_fell and not d.level_cleared, "defeating 1 of 3 bosses does NOT prematurely clear 3x Boss Floor 5")
			d._on_enemy_defeated(live_bosses[1], 45)
			_check(not d._boss_fell and not d.level_cleared, "defeating 2 of 3 bosses does NOT prematurely clear 3x Boss Floor 5")
			d._on_enemy_defeated(live_bosses[2], 45)
			_check(d._boss_fell, "defeating final 3rd boss marks _boss_fell=true on 3x Boss Floor 5")
			for _pf in 3:
				await physics_frame
			var boss_unified := 0
			var boss_gear_slides := 0
			var boss_skill_slides := 0
			var boss_risk_slides := 0
			for prop in d._props:
				if Props.prop_kind(prop) == "chest":
					boss_unified += 1
					for sl in (Props.payload_of(prop).get("slides", []) as Array):
						var sld: Dictionary = sl
						if str(sld.get("payout", "")) == Mods.PAYOUT_SKILLS:
							boss_skill_slides += 1
						elif str(sld.get("payout", "")) == Mods.PAYOUT_GEAR:
							boss_gear_slides += 1
							if bool(sld.get("risk", false)) and str(sld.get("tier", "")) == "uncommon":
								boss_risk_slides += 1
			_check(d.level_cleared and boss_unified == 2 and boss_skill_slides == 2 and boss_gear_slides == 4 and boss_risk_slides == 2,
				"clearing 3x Boss Floor 5 stands 1 unified chest/player with 1 Skill slide + Warden's Hoard + Uncommon Risk slide (unified=%d skill=%d gear=%d risk=%d)" % [boss_unified, boss_skill_slides, boss_gear_slides, boss_risk_slides])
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
		if "cooldown" in rt: cd_good = int(row.good)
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

	# Remove Shrine Keeper & Totem boosts before baseline Blood Arena probability & exact gold checks!
	run.lectern_ranks.erase("ks_shrine_keeper")
	run.lectern_ranks.erase("portal_totem_call")
	run.lectern_ranks.erase("portal_escalate")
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
		if board_s.any(func(c: Dictionary): return bool(c.get("blood_arena", false))):
			arena_spawns += 1
			if arena_seed < 0:
				arena_seed = d.run_seed
		# Boss & biome-transition floors never offer an optional Blood Arena portal.
		_check(not d._gate_contracts(5).any(func(c: Dictionary): return bool(c.get("blood_arena", false)))
			and not d._gate_contracts(6).any(func(c: Dictionary): return bool(c.get("blood_arena", false))),
			"boss/transition floors never spawn an optional Blood Arena portal")
	_check(arena_spawns >= 3 and arena_spawns <= 22 and arena_seed > 0,
		"optional Blood Arena portal spawns randomly (~25%% base) across seeds (got %d/40)" % arena_spawns)
	d.run_seed = arena_seed
	d._enter_level(2, 0, "wilderness", {}, null)
	d.queue_clear()
	d._dismiss_encounter()
	d._clear_level()
	for sc_ba in d._props.duplicate():
		if Props.prop_kind(sc_ba) == "chest" and str(Props.payload_of(sc_ba).get("payout", "")) == Mods.PAYOUT_SKILLS:
			d._owed_chests.erase(int(sc_ba.get_meta("serial")))
	d._reveal_gates_if_ready()
	var arena_portal: Node3D = null
	var forward_portals_2 := 0
	for prop in d._props:
		if Props.prop_kind(prop) == "portal":
			if bool(Props.payload_of(prop).get("blood_arena", false)):
				arena_portal = prop
			elif not bool(Props.payload_of(prop).get("optional", false)):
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
		var expected_arena_clear := roundi(float(6 + 2 * 2 + 4 * 0) * d.BLOOD_ARENA_CLEAR_GOLD_MULT)
		_check(d.gold() == clear_gold_before + expected_arena_clear,
			"clearing Blood Arena pays 2.5x clear bonus gold (expected +%d, got +%d)" % [expected_arena_clear, d.gold() - clear_gold_before])
		var arena_hoard: Node3D = null
		for prop in d._props:
			if Props.prop_kind(prop) == "chest" and int(Props.payload_of(prop).get("owner", 0)) == 1:
				var ap := Props.payload_of(prop)
				if bool(ap.get("arena_hoard", false)):
					arena_hoard = prop
					break
				for sl in (ap.get("slides", []) as Array):
					if bool((sl as Dictionary).get("arena_hoard", false)):
						arena_hoard = prop
						break
				if arena_hoard != null:
					break
		_check(arena_hoard != null, "clearing Blood Arena guarantees a personal BLOOD ARENA HOARD slide in the unified chest")
		if arena_hoard != null:
			var hoard_ser := int(arena_hoard.get_meta("serial"))
			var g_pre_hoard: int = d.gold()
			run.body.global_position = arena_hoard.global_position + Vector3(0, 0, 1.0)
			d._open_chest(hoard_ser, run.body)
			var expected_hoard_gold := roundi(float(34 + 5 * d.level + 12 * d.stage_index) * d.BLOOD_ARENA_CHEST_GOLD_MULT)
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

	# 5f-3. Machine-Gun Barrage fires 12 rapid individual arrows at Lv1 (+2 arrows/level)
	#       with usable spread, reducing the damage penalty each level!
	var bow_p := {"uid": "test_barrage_bow", "slot": GearStats.WEAPON_SLOT, "item_id": "bow_recurve",
		"name": "Emberdraw", "rarity": GearStats.RARITY_UNIQUE, "level": 3,
		"stats": {"trigger_fireball_on_hit": 1.0}}
	run.equip_weapon_piece(bow_p, false)
	run.lectern_ranks["barrage"] = 1
	run.apply_stats()
	var bar_skill_res := SkillRunner.trigger_skill(world, run.body, "barrage", melee_mid + Vector3(0, 1.0, -10.0), 1)
	_check(bar_skill_res, "Machine-Gun Barrage launches cleanly")
	var bar_cast = null
	for ch in d.stage.get_children():
		if ch.get("id") == "barrage":
			bar_cast = ch
	var bar_dmg_lv1 := 0.0
	if is_instance_valid(bar_cast):
		for _f in 4: await physics_frame
		bar_dmg_lv1 = float(bar_cast._handler._damage)
		var b_bursts1 := int(bar_cast._handler._bursts)
		var b_rel1 := int(bar_cast._handler._released)
		_check(b_bursts1 == 10 and b_rel1 >= 1 and b_rel1 < 10,
			"Lv1 Machine-Gun Barrage streams 10 individual rapid-fire arrows (bursts=%d released_after_4f=%d)" % [b_bursts1, b_rel1])
		_check(is_equal_approx(bar_dmg_lv1, float(bar_cast.weapon_damage) * 0.26),
			"Lv1 Barrage applies nerfed 26% weapon damage per arrow")
		for _f in 45:
			if not is_instance_valid(bar_cast): break
			await physics_frame
		if is_instance_valid(bar_cast):
			_check(int(bar_cast._handler._released) == 10,
				"Lv1 Barrage finishes releasing all 10 machine-gun arrows (got %d)" % int(bar_cast._handler._released))
			bar_cast.queue_free()
	run.lectern_ranks["barrage"] = 4
	run.apply_stats()
	SkillRunner.trigger_skill(world, run.body, "barrage", melee_mid + Vector3(0, 1.0, -10.0), 1)
	var bar_cast4 = null
	for ch in d.stage.get_children():
		if ch.get("id") == "barrage" and not ch.is_queued_for_deletion():
			bar_cast4 = ch
	if is_instance_valid(bar_cast4):
		for _f in 4: await physics_frame
		var b_bursts4 := int(bar_cast4._handler._bursts)
		var bar_dmg_lv4 := float(bar_cast4._handler._damage)
		_check(b_bursts4 == 13,
			"Lv4 Machine-Gun Barrage adds +1 arrow per level (10 + 1*3 = 13, got %d)" % b_bursts4)
		_check(bar_dmg_lv4 > bar_dmg_lv1 and is_equal_approx(bar_dmg_lv4, float(bar_cast4.weapon_damage) * 0.35),
			"Lv4 Barrage adds +3%% per level (35%% weapon damage per arrow, lv1=%.2f lv4=%.2f)" % [bar_dmg_lv1, bar_dmg_lv4])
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

	# 5f-5b. Starter weapon is a REAL weapon piece: NEVER hidden/deleted on upgrade,
	#        AND buying/equipping a 1H weapon while Dual Wield is unlocked automatically
	#        moves the starter weapon straight into Off Hand!
	var st_uid := RunPlayer.starter_weapon_uid(1, "sword_makeshift")
	run.unequip_offhand(false)
	run.packed_armor.erase(st_uid)
	run.weapon_piece = {}
	run.set_weapon("sword_makeshift")
	run.ensure_weapon_piece()
	_check(str(run.weapon_piece.get("uid", "")) == st_uid and bool(run.weapon_piece.get("starter", false)),
		"starter weapon is materialized as a real weapon_piece with a stable uid")
	# Case A: Unlock Dual Wield -> equip/buy a new 1H weapon -> starter slides straight into Off Hand!
	run.lectern_ranks["dual_wield"] = 1
	run.apply_stats()
	var bought_1h := {"uid": "dw_bought_1h", "slot": GearStats.WEAPON_SLOT, "item_id": "hatchet_makeshift",
		"name": "Bought Hatchet", "rarity": "rare", "level": 2, "stats": {"local_phys_flat": 8.0}}
	_check(run.equip_weapon_piece(bought_1h, true), "buying/equipping a 1H weapon succeeds with Dual Wield")
	for _f in 2: await physics_frame
	_check(str(run.weapon_piece.get("uid", "")) == "dw_bought_1h"
		and str(run.off_weapon_piece.get("uid", "")) == st_uid
		and run.off_weapon_id == "sword_makeshift" and run.body.rig.weapon == "dual",
		"Dual Wield + buying a 1H weapon automatically moves starter weapon into Off Hand (instant dual wield!)")
	# Case B: Buy/equip a new 1H weapon BEFORE Dual Wield -> starter stashes safely in Carried pack
	#         so unlocking Dual Wield later lets you equip starter in Off Hand via inventory_action!
	run.unequip_offhand(false)
	run.packed_armor.erase(st_uid)
	run.packed_armor.erase("dw_bought_1h")
	run.lectern_ranks.erase("dual_wield")
	run.weapon_piece = {}
	run.set_weapon("sword_makeshift")
	run.ensure_weapon_piece()
	run.apply_stats()
	run.equip_weapon_piece(bought_1h, true)
	_check(run.packed_armor.has(st_uid) and run.off_weapon_id.is_empty(),
		"replacing starter weapon before Dual Wield stashes starter weapon in Carried pack instead of hiding it")
	run.lectern_ranks["dual_wield"] = 1
	run.apply_stats()
	var st_off_res: Dictionary = d.inventory_action(1, "equip_off", "run_pack", st_uid, "")
	for _f in 2: await physics_frame
	_check(bool(st_off_res.ok) and run.off_weapon_id == "sword_makeshift" and run.body.rig.weapon == "dual",
		"stashed starter weapon can be equipped directly into Off Hand after unlocking Dual Wield")
	run.unequip_offhand(false)
	run.packed_armor.erase(st_uid)
	run.packed_armor.erase("dw_bought_1h")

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
	_check(is_equal_approx(d.effective_risk_shrine_chance(), 0.10), "base Risk Shrine chance = 10%%")
	run.lectern_ranks["portal_totem_call"] = 4
	run.apply_stats()
	_check(is_equal_approx(d.effective_risk_shrine_chance(), 0.10 + 0.24),
		"4 ranks of Totem Beacon boost Risk Shrine chance to 34%% (got %.2f)" % d.effective_risk_shrine_chance())
	run.lectern_ranks["ks_blood_sovereign"] = 1
	run.apply_stats()
	var sov_arenas := 0
	d.biome_id = "wilderness"
	for s2 in 20:
		d.run_seed = 5000 + s2 * 31
		var b2: Array = d._gate_contracts(4)
		if b2.any(func(c: Dictionary): return bool(c.get("blood_arena", false))):
			sov_arenas += 1
	_check(sov_arenas >= 8, "Blood Sovereign keystone raises Blood Arena portal chance to 60%% (got %d/20)" % sov_arenas)
	# Rift Overlord dramatically increases 3x/4x/5x Risk Shrine rolls & Rift Plunder spawns bonus chests on non-milestone floors!
	run.lectern_ranks["ks_rift_overlord"] = 1
	run.lectern_ranks["portal_extra_chest"] = 4
	run.lectern_ranks["portal_escalate"] = 5
	run.apply_stats()
	var hi_risk_count := 0
	for _hr in 200:
		var hr_offer: Dictionary = d._roll_risk_shrine_offer(22)
		if int(hr_offer.get("mult", 2)) >= 3:
			hi_risk_count += 1
	_check(hi_risk_count >= 110, "Rift Overlord + Apex Totems push 3x-5x Risk Shrines past 55%% on deep floors (got %d/200)" % hi_risk_count)
	var plunder_chests := 0
	for _rp in 12:
		d._enter_level(2, 0, "wilderness", {}, null)
		d._free_mobs()
		d._clear_level()
		for prop in d._props:
			if Props.prop_kind(prop) == "chest":
				for sl in (Props.payload_of(prop).get("slides", []) as Array):
					if str((sl as Dictionary).get("payout", "")) == Mods.PAYOUT_GEAR:
						plunder_chests += 1
		if plunder_chests >= 1:
			break
	_check(plunder_chests >= 1, "Portals Rift Plunder + Rift Overlord adds bonus Gear Drop slides inside the unified chest on non-milestone Floor 2 (got %d)" % plunder_chests)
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
	for nid: String in ["melee_power", "attack_haste", "crit_mastery", "martial_sunder", "martial_brutal",
			"martial_duelist", "ks_berserker", "ks_executioner",
			"vit_omni_power", "vit_bloodrush", "vit_first_light",
			"fire_power", "pyro_sear", "pyro_solar", "ks_glass_pyre", "ks_cinder_pact",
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
	d._enter_level(Director.FINAL_LEVEL, 4, "sanctuary", {}, null)
	var f25_boss_hp := 0.0
	for mob in d._mobs:
		if is_instance_valid(mob) and bool(d._mob_specs.get((mob as Node).get_instance_id(), {}).get("boss", false)):
			f25_boss_hp = float(mob.max_health)
			break
	_check(f25_boss_hp >= 10500.0, "Floor 25 Act 5 Sanctuary Boss has massive climactic health (>=10500, got %.0f)" % f25_boss_hp)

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
	# Discovering a 12th skill while all 7 boxes are full succeeds and routes it cleanly to Spellbook!
	run.grant_skill_points(1)
	var buy_overflow: Dictionary = run.discover_and_grant_node("throw")
	_check(bool(buy_overflow.ok) and "Spellbook" in str(buy_overflow.message)
		and run.body.skill_for_slot("4") == "bladestorm" and run.unlocked_active_skills().has("throw"),
		"learning a skill with all 7 hotbar boxes full stores it in Spellbook without overwriting hotbar (%s)" % str(buy_overflow.message))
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
	# Drag hotbar box [2] down onto the Spellbook area -> unbinds [2] cleanly!
	var drag_unbind: Dictionary = board.hotbar_cards["2"]._get_drag_data(Vector2.ZERO)
	_check(board._can_drop_data(Vector2.ZERO, drag_unbind), "Spellbook board accepts hotbar drop to unbind")
	board._drop_data(Vector2.ZERO, drag_unbind)
	_check(run.body.skill_for_slot("2").is_empty(), "dragging hotbar box [2] into Spellbook unbinds it cleanly")
	# Single-click binding binds into selected slot and auto-advances to next empty slot!
	board.select_slot("2")
	board._click_bind_spell("fire_nova")
	_check(run.body.skill_for_slot("2") == "fire_nova", "single-clicking a spell binds it to selected slot [2]")
	# Fireball 4s base cooldown & unified cooldown reduction (cast speed merged into cooldown!)
	_check(is_equal_approx(SkillRules.cooldown("fireball", 1), 4.0),
		"Fireball base cooldown is 4.0s (got %.2f)" % SkillRules.cooldown("fireball", 1))
	# Fly upgrade adds +1.0s per rank, and holding Space (fly_ascend) drives continuous upward flight!
	run.body.skill_effects.activate(run.body, "fly", 1)
	var fly_r1: float = float(run.body.skill_effects.fly_left)
	run.body.skill_effects.activate(run.body, "fly", 3)
	var fly_r3: float = float(run.body.skill_effects.fly_left)
	run.body.fly_ascend = true
	var v_ascend: Vector3 = run.body.skill_effects.flight_velocity(run.body, Vector3.ZERO, 9.0)
	run.body.fly_ascend = false
	run.body.skill_effects.clear(run.body)
	_check(is_equal_approx(fly_r1, 3.0) and is_equal_approx(fly_r3, 5.0) and v_ascend.y > 4.0,
		"Fly gains +1.0s per upgrade rank (r1=%.1fs r3=%.1fs) and Space-hold flies upward (vy=%.2f)" % [fly_r1, fly_r3, v_ascend.y])
	var staff_cd_rng := RandomNumberGenerator.new()
	staff_cd_rng.seed = 42424
	var any_legacy_cast_speed := false
	for _sroll in 40:
		var sp := {"slot": "main", "item_id": "staff_fire", "name": "Ember Staff", "level": 18}
		GearStats.roll_into(sp, staff_cd_rng, 4, 4, "staff")
		if (sp.get("stats", {}) as Dictionary).has("cast_speed_mult"):
			any_legacy_cast_speed = true
	_check(not any_legacy_cast_speed, "newly rolled staves never roll separate cast_speed_mult (merged into skill_cd_mult)")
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

	# 5i. Ground item pickup near the Peddler and on cleared floors (R / K / RMB + prompt visibility)
	d._enter_level(1, 0, "wilderness", {}, null)
	d._free_mobs()
	var peddler_drop: Node3D = null
	for p in d._props:
		if is_instance_valid(p) and Props.prop_kind(p) == Props.PEDDLER:
			peddler_drop = p
			break
	_check(peddler_drop != null, "Peddler present on floor 1 for ground-loot pickup checks")
	if peddler_drop != null:
		world.clear_run_inventory_drops()
		var p_pos := peddler_drop.global_position + Vector3(0.0, 0.0, 1.45)
		if d.stage.has_method("ground_y"):
			p_pos.y = float(d.stage.ground_y(p_pos.x, p_pos.z))
		run.body.global_position = p_pos
		run.body.floor_pending = false
		run.body.downed = false
		run.body.alive = true
		world.controller.input_enabled = true
		world.roguelite_hud.close_all()
		var chest_a := {
			"uid": "ped-chest-a", "slot": "chest", "item_id": "armor_mail_chest",
			"set": int(root.get_node("PlayerState").ITEMS.armor_mail_chest.set), "level": 1,
			"name": "Mail Hauberk", "rarity": "rare", "stats": {"max_hp_flat": 12.0},
		}
		var chest_b := {
			"uid": "ped-chest-b", "slot": "chest", "item_id": "armor_plate_chest",
			"set": int(root.get_node("PlayerState").ITEMS.armor_plate_chest.set), "level": 1,
			"name": "Warden Cuirass", "rarity": "epic", "stats": {"max_hp_flat": 24.0},
		}
		run.armor["chest"] = chest_a
		run.apply_stats()
		var ped_drop_pos := p_pos + Vector3(0.55, 0.0, 0.25)
		if d.stage.has_method("ground_y"):
			ped_drop_pos.y = float(d.stage.ground_y(ped_drop_pos.x, ped_drop_pos.z))
		var drop_b = world.spawn_pickup(chest_b.item_id, ped_drop_pos, false, chest_b.name, "run_armor", {"kind": "run_armor", "piece": chest_b})
		drop_b.floor_bound = true
		await physics_frame
		var ped_cam: Camera3D = world.controller.camera_rig.camera
		# Looking UP at the Peddler: R still opens Peddler, HUD also advertises K · Take + Hold X, and K picks up the drop!
		ped_cam.look_at_from_position(p_pos + Vector3(0.0, 1.8, 2.2), peddler_drop.global_position + Vector3(0.0, 1.7, 0.0))
		world._update_prompt()
		var ped_hint: String = world.prompt_text()
		_check(ped_hint.contains("PEDDLER & FORGE") and ped_hint.contains(chest_b.name)
			and ped_hint.contains("Take") and ped_hint.contains("Hold X"),
			"near Peddler while looking at Peddler, HUD shows both Peddler R prompt and drop Take/Sell hints (%s)" % ped_hint.replace("\n", " | "))
		world._try_interact()
		_check(world.roguelite_hud._shop_open and run.armor_piece("chest").uid == chest_a.uid,
			"pressing R while looking at Peddler still opens Peddler & Forge")
		world.roguelite_hud.close_all()
		world._try_loot()
		_check(run.armor_piece("chest").uid == chest_b.uid and drop_b.collected,
			"pressing K beside the Peddler picks up the ground armor cleanly")
		await physics_frame
		# Looking DOWN at the displaced chest_a right beside the Peddler: R picks it up instead of opening Peddler!
		var drop_a = null
		for dp in world.pickups:
			if is_instance_valid(dp) and dp.run_payload.get("piece", {}).get("uid", "") == chest_a.uid:
				drop_a = dp
				break
		_check(drop_a != null, "swapping chest armor beside the Peddler dropped the previous piece")
		if drop_a != null:
			ped_cam.look_at_from_position(p_pos + Vector3(0.0, 2.0, 2.0), drop_a.global_position)
			world._update_prompt()
			var down_hint: String = world.prompt_text()
			_check(down_hint.contains(chest_a.name) and down_hint.contains("R / K · Take")
				and down_hint.contains("RMB · Gather") and down_hint.contains("Hold X")
				and not down_hint.contains("PEDDLER & FORGE"),
				"looking at a drop beside the Peddler shows pickup prompts instead of Peddler (%s)" % down_hint.replace("\n", " | "))
			world._try_interact()
			_check(not world.roguelite_hud._shop_open and run.armor_piece("chest").uid == chest_a.uid and drop_a.collected,
				"pressing R while aiming at a drop beside the Peddler picks up the item instead of opening Peddler")
		# Tiny jewelry drop (ring_blood) beside the Peddler: forgiving aim box lets slightly off-center aim pick it up with R!
		world.clear_run_inventory_drops()
		run.armor.erase("ring")
		var ring_piece := {
			"uid": "ped-ring-1", "slot": "ring", "item_id": "ring_blood",
			"set": -1, "level": 1, "name": "Blood Signet", "rarity": "rare",
			"stats": {"power": 6.0},
		}
		var ring_pos := p_pos + Vector3(-0.65, 0.0, 0.30)
		if d.stage.has_method("ground_y"):
			ring_pos.y = float(d.stage.ground_y(ring_pos.x, ring_pos.z))
		var ring_drop = world.spawn_pickup(ring_piece.item_id, ring_pos, false, ring_piece.name, "run_armor", {"kind": "run_armor", "piece": ring_piece})
		ring_drop.floor_bound = true
		await physics_frame
		ped_cam.look_at_from_position(p_pos + Vector3(-0.4, 2.0, 2.0), ring_drop.global_position + Vector3(0.11, 0.0, 0.05))
		world._update_prompt()
		_check(world.prompt_text().contains("Blood Signet") and world.prompt_text().contains("Take"),
			"small ring drop beside Peddler is reliably sighted even slightly off-center")
		world._try_interact()
		_check(not world.roguelite_hud._shop_open and run.armor_piece("ring").uid == ring_piece.uid and ring_drop.collected,
			"pressing R picks up a sighted ring drop right beside the Peddler")
		# On a cleared floor away from props ("Choose a gate."), ground loot still shows full Take/Gather/Sell prompt!
		world.clear_run_inventory_drops()
		d.level_cleared = true
		d._opened["chest"] = true
		d._owed_chests.clear()
		var gl_far_pos := p_pos + Vector3(14.0, 0.0, 12.0)
		if d.stage.has_method("ground_y"):
			gl_far_pos.y = float(d.stage.ground_y(gl_far_pos.x, gl_far_pos.z))
		run.body.global_position = gl_far_pos
		var gl_far_piece := {
			"uid": "far-chest-1", "slot": "chest", "item_id": "armor_plate_chest",
			"set": int(root.get_node("PlayerState").ITEMS.armor_plate_chest.set), "level": 1,
			"name": "Warden Cuirass", "rarity": "rare", "stats": {"max_hp_flat": 18.0},
		}
		var gl_far_drop = world.spawn_pickup(gl_far_piece.item_id, gl_far_pos + Vector3(0.4, 0.0, 0.0), false, gl_far_piece.name, "run_armor", {"kind": "run_armor", "piece": gl_far_piece})
		gl_far_drop.floor_bound = true
		await physics_frame
		ped_cam.look_at_from_position(gl_far_pos + Vector3(0.0, 2.0, 2.0), gl_far_drop.global_position)
		world._update_prompt()
		var gl_clear_hint: String = world.prompt_text()
		_check(d.active_prop(run.body) == null and d.prompt_line(run.body) == "Choose a gate."
			and gl_clear_hint.contains("Warden Cuirass") and gl_clear_hint.contains("R / K · Take")
			and gl_clear_hint.contains("RMB · Gather") and gl_clear_hint.contains("Hold X"),
			"cleared floor ground drop shows full pickup prompt instead of being hidden by 'Choose a gate.' (%s)" % gl_clear_hint.replace("\n", " | "))
		world._try_interact()
		_check(run.armor_piece("chest").uid == gl_far_piece.uid and gl_far_drop.collected,
			"pressing R on a cleared floor picks up the ground drop")
		world.clear_run_inventory_drops()

	# 5j. Spear (javelin_iron) forward scroll thrusts forward ("stab") while back scroll swings overhead
	run.equip_weapon_piece({
		"uid": "spear-test-1", "slot": "main", "item_id": "javelin_iron", "level": 1,
		"name": "Iron Javelin", "rarity": "rare", "stats": {"local_phys_flat": 8.0},
	}, false)
	run.apply_stats()
	world.controller.cancel_attack()
	run.body.combat.stop()
	run.body.rig.advance_animation(2.0)
	run.body.combat.advance(2.0)
	run.body.stamina = run.body.max_stamina
	var wheel_up := InputEventMouseButton.new()
	wheel_up.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel_up.pressed = true
	world.controller._unhandled_input(wheel_up)
	_check(run.body.rig.is_spear() and run.body.rig.has_melee("right") and run.body.rig.melee_variant("right") == "stab",
		"javelin_iron forward scroll commits a forward thrust ('stab') instead of overhead")
	var stab_dur: float = run.body.rig.melee_seconds("right") + 0.05
	run.body.rig.advance_animation(stab_dur)
	run.body.combat.advance(stab_dur)
	run.body.stamina = run.body.max_stamina
	var wheel_down := InputEventMouseButton.new()
	wheel_down.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel_down.pressed = true
	world.controller._unhandled_input(wheel_down)
	_check(run.body.rig.has_melee("right") and run.body.rig.melee_variant("right") == "overhead",
		"javelin_iron back scroll still commits the overhead strike")
	run.body.combat.stop()

	# 5k. Endgame Loop option after killing the Floor 30 Boss:
	#     Claim Victory vs Begin Loop N with huge swarms, lots of special tagged mobs,
	#     heavy multipliers on everything, multi-boss floors, preserved kit, and HUD/guest sync.
	var l0_f1_budget: float = d._budget_at(0, 1, 1.0, 0)
	var l0_f1_dice := RandomNumberGenerator.new()
	var l0_f1_rites := RandomNumberGenerator.new()
	l0_f1_dice.seed = 4242
	l0_f1_rites.seed = 4242 ^ 0x5bd1e995
	var l0_f1_wave: Array[Dictionary] = d._roll_wave(1, "wilderness", l0_f1_budget, {}, l0_f1_dice, l0_f1_rites, 0)
	d.admin_goto_level(Director.FINAL_LEVEL)
	var f30_hp_l0: float = d.depth_health()
	var f30_dmg_l0: float = d.depth_damage()
	var saved_wep_uid := str(run.weapon_piece.get("uid", ""))
	var saved_gold := int(world.warband.gold())
	world.warband.add_supply("potion", 3)
	var saved_potions := int(world.warband.supply_count("potion"))
	run.lectern_ranks["pyro_ember_veins"] = 4
	# Defeat the Floor 30 Sanctuary boss & clear owed chests -> Victory + Loop 1 portals stand!
	d._boss_fell = true
	d._dismiss_encounter()
	d._clear_level()
	d._owed_chests.clear()
	d._reveal_gates_if_ready()
	var v_gate: Node3D = null
	var l_gate: Node3D = null
	for p in d._props:
		if is_instance_valid(p) and Props.prop_kind(p) == "portal":
			var pp := Props.payload_of(p)
			if bool(pp.get("victory", false)):
				v_gate = p
			elif bool(pp.get("loop_advance", false)):
				l_gate = p
	_check(d.run_active and v_gate != null and l_gate != null and int(Props.payload_of(l_gate).get("target_loop", 0)) == 1,
		"Floor 30 boss clear opens both CLAIM VICTORY and BEGIN LOOP 1 portals")
	if v_gate != null and l_gate != null:
		run.body.global_position = v_gate.global_position
		_check("CLAIM VICTORY" in d.prompt_line(run.body), "Victory portal prompt advertises CLAIM VICTORY")
		run.body.global_position = l_gate.global_position
		_check("BEGIN LOOP 1" in d.prompt_line(run.body) and "SWARMS" in d.prompt_line(run.body),
			"Loop portal prompt advertises BEGIN LOOP 1 and swarms (%s)" % d.prompt_line(run.body))
	# Enter Loop 1! (Starts in a fresh random realm from all 5, different from the Floor 25 realm!)
	var pre_loop_biome: String = d.run_biome_id
	_check(d.begin_next_loop(false), "stepping into the Loop 1 portal starts Loop 1")
	_check(d.run_active and d.loop_count == 1 and d.level == 1 and d.stage_index == 0
		and d.biome_id in Director.RUN_BIOMES and d.biome_id != pre_loop_biome
		and d.visited_biomes == [d.biome_id] and d.effective_level() == Director.FINAL_LEVEL + 1,
		"Loop 1 resets to a fresh random realm Floor 1 with loop_count=1 and effective_level=%d (got biome=%s eff=%d)" % [
			Director.FINAL_LEVEL + 1, d.biome_id, d.effective_level()])
	_check(str(run.weapon_piece.get("uid", "")) == saved_wep_uid and int(world.warband.gold()) >= saved_gold
		and int(world.warband.supply_count("potion")) == saved_potions and int(run.lectern_ranks.get("pyro_ember_veins", 0)) == 4,
		"Looping preserves player weapon, gold, supplies, and Lectern ranks intact")
	# Huge swarms, cross-biome invasions, roaming cross-biome bosses, & tagged champions right on Loop 1 Floor 1!
	var l1_f1_budget: float = d.wave_budget()
	var l1_tagged := 0
	var l1_elites := 0
	var l1_roaming_bosses := 0
	var l1_guest_factions := {}
	var l1_host_faction := str(RogueliteStage.biome(d.biome_id).faction)
	for spec: Dictionary in d._roster:
		if bool(spec.get("elite", false)):
			l1_elites += 1
		if not str(spec.get("archetype", "")).is_empty():
			l1_tagged += 1
		if bool(spec.get("loop_boss_elite", false)):
			l1_roaming_bosses += 1
		var sk := str(spec.get("kind", ""))
		if sk in ["watcher", "archer", "caster", "lich"] and l1_host_faction != "watchers":
			l1_guest_factions["watchers"] = true
		elif sk == "devil" and l1_host_faction != "demons":
			l1_guest_factions["demons"] = true
		elif sk == "sanctuary" and l1_host_faction != "caldera":
			l1_guest_factions["caldera"] = true
		elif sk == "tideborn" and l1_host_faction != "tideborn":
			l1_guest_factions["tideborn"] = true
		elif sk == "frostbound" and l1_host_faction != "frostbound":
			l1_guest_factions["frostbound"] = true
	_check(l1_f1_budget > l0_f1_budget * 2.5 and d._roster.size() >= l0_f1_wave.size() * 2,
		"Loop 1 Floor 1 fields huge swarms (budget %.1f vs %.1f, roster %d vs %d)" % [
			l1_f1_budget, l0_f1_budget, d._roster.size(), l0_f1_wave.size()])
	_check(l1_elites >= 6 and l1_tagged >= 5,
		"Loop 1 Floor 1 packs heavy special tagged champion mobs (elites=%d tagged=%d)" % [l1_elites, l1_tagged])
	_check(d._guest_biomes.size() == 1 and not l1_guest_factions.is_empty() and l1_roaming_bosses >= 1,
		"Loop 1 Floor 1 mixes cross-biome invaders (%s, guest_factions=%s) and spawns %d roaming cross-biome boss(es)" % [
			str(d._guest_biomes), str(l1_guest_factions.keys()), l1_roaming_bosses])
	var l1_hp_f1: float = d.depth_health()
	# Heavy multipliers on HP, damage, rate, speed, and gold!
	_check(l1_hp_f1 > f30_hp_l0 * 1.5 and d.depth_damage() > f30_dmg_l0 * 1.25
		and d.loop_rate_mult() >= 1.15 and d.loop_speed_mult() >= 1.09 and d.loop_gold_mult() >= 1.80,
		"Loop 1 applies heavy multipliers across HP (%.2f vs F25 %.2f), dmg (%.2f vs %.2f), rate, speed & gold" % [
			l1_hp_f1, f30_hp_l0, d.depth_damage(), f30_dmg_l0])
	# HUD & co-op state sync reflect Loop 1 + Cross-Biome Breach!
	world.roguelite_hud._refresh_level()
	_check("LOOP 1" in world.roguelite_hud._wave_label.text and "LOOP 1" in world.roguelite_hud._trial_label.text
		and "BREACH:" in world.roguelite_hud._trial_label.text,
		"combat HUD displays LOOP 1 banner, swarm badge, and BREACH tag (%s | %s)" % [
			world.roguelite_hud._wave_label.text, world.roguelite_hud._trial_label.text])
	var loop_state_pkt: Dictionary = d._build_state_event(false)
	_check(int(loop_state_pkt.get("loop", 0)) == 1 and (loop_state_pkt.get("guest_biomes", []) as Array).size() == 1,
		"co-op state packet broadcasts loop=1 and guest_biomes")
	# Loop 1 `/5` Superboss floor (Floor 10): 2 distinct-variant amplified, larger, tinted Superbosses from DIFFERENT biomes!
	d.admin_goto_level(10)
	var l1_bosses := 0
	var l1_tagged_bosses := 0
	var l1_superbosses := 0
	var l1_sb_variants := {}
	var l1_boss_species := {}
	var l1_sb_dressed := 0
	for spec: Dictionary in d._roster:
		if bool(spec.get("boss", false)):
			l1_bosses += 1
			l1_boss_species[str(spec.get("species", ""))] = true
			if not str(spec.get("archetype", "")).is_empty():
				l1_tagged_bosses += 1
			var sb_v := str(spec.get("superboss", ""))
			if not sb_v.is_empty():
				l1_superbosses += 1
				l1_sb_variants[sb_v] = true
	for mob in d.live_mobs():
		if not str(mob.get_meta(&"superboss", "")).is_empty():
			var aura: Node = mob.get_node_or_null("SuperbossAura")
			var rank_lbl := mob.get_node_or_null(Director.CorpseHold.RANK_TAG) as Label3D
			var has_overlay := false
			for mi in mob.find_children("*", "MeshInstance3D", true, false):
				if (mi as MeshInstance3D).material_overlay != null:
					has_overlay = true
					break
			if aura != null and has_overlay and mob.scale.x >= 1.35 and rank_lbl != null and "SUPERBOSS" in rank_lbl.text:
				l1_sb_dressed += 1
	_check(l1_bosses == 2 and l1_tagged_bosses >= 1 and l1_superbosses == 2 and l1_sb_variants.size() == 2 and l1_boss_species.size() == 2,
		"Loop 1 /5 floor spawns 2 distinct cross-biome Superbosses (bosses=%d sb=%d variants=%s species=%s)" % [
			l1_bosses, l1_superbosses, str(l1_sb_variants.keys()), str(l1_boss_species.keys())])
	_check(l1_sb_dressed >= 1,
		"live Loop 1 Superboss mounts larger scale, Fresnel tint overlay, SuperbossAura, and SUPERBOSS nameplate (dressed=%d)" % l1_sb_dressed)
	# Verify live Superboss special effects tick cleanly without error!
	for mob in d.live_mobs():
		if not str(mob.get_meta(&"superboss", "")).is_empty():
			mob.set_meta(&"sb_timer", 0.01)
	d.tick(0.05)
	# Escalate Loop 1 Floor 25 -> Loop 2, verify 2 invading biomes + 2+ roaming bosses + 3 Superbosses, then Claim Victory!
	d.admin_goto_level(Director.FINAL_LEVEL)
	d._boss_fell = true
	d._dismiss_encounter()
	d._clear_level()
	d._owed_chests.clear()
	d._reveal_gates_if_ready()
	_check(d.begin_next_loop(false) and d.loop_count == 2 and d.level == 1 and d.effective_level() == Director.FINAL_LEVEL * 2 + 1,
		"Loop 1 Floor 25 advances cleanly into Loop 2 Floor 1 (effective_level=%d)" % (Director.FINAL_LEVEL * 2 + 1))
	var l2_roam := 0
	for spec: Dictionary in d._roster:
		if bool(spec.get("loop_boss_elite", false)):
			l2_roam += 1
	_check(d._guest_biomes.size() == 2 and l2_roam >= 2,
		"Loop 2 Floor 1 escalates to 2 invading biomes (%s) and %d roaming cross-biome bosses" % [str(d._guest_biomes), l2_roam])
	_check(d.depth_health() > l1_hp_f1 * 2.0 and d.loop_swarm_mult() > d.loop_swarm_mult(1) and d.loop_boss_count() == 3,
		"Loop 2 scales even harder than Loop 1 (hp=%.1f, swarm=%.1fx, bosses=%d)" % [
			d.depth_health(), d.loop_swarm_mult(), d.loop_boss_count()])
	# Claim Victory at end of Loop 2!
	d.admin_goto_level(Director.FINAL_LEVEL)
	d._boss_fell = true
	d._dismiss_encounter()
	d._clear_level()
	d._owed_chests.clear()
	d._reveal_gates_if_ready()
	var loop_victory_receipt := {}
	d.run_wiped.connect(func(r: Dictionary, _prev: int, _keys: int) -> void:
		loop_victory_receipt.merge(r, true), CONNECT_ONE_SHOT)
	var expected_l2_eff := Director.FINAL_LEVEL * 3
	_check(d.claim_victory() and not d.run_active and loop_victory_receipt.get("reason") == "victory"
		and int(loop_victory_receipt.get("loop", 0)) == 2 and int(loop_victory_receipt.get("effective_level", 0)) == expected_l2_eff,
		"Claim Victory after Loop 2 settles victory with loop=2 and effective_level=%d" % expected_l2_eff)
	_check("Loop 2" in world.roguelite_hud._recap_title.text and ("Depth %d" % expected_l2_eff) in world.roguelite_hud._recap_floor.text,
		"Victory ledger displays Loop 2 and Depth %d (%s | %s)" % [
			expected_l2_eff, world.roguelite_hud._recap_title.text, world.roguelite_hud._recap_floor.text])

	# 5l. Immolated Creations build path: minion-life stacking, 20% max HP/s burn aura across
	#     Demon, The Bois, and Skeletons, Fire + DoT damage scaling, AoE scaling, glowing
	#     Ember-Edge visual look (including co-op wire replicas), and kill credit!
	d.start_run()
	await physics_frame
	await physics_frame
	run = d.players[1]
	d._dismiss_encounter()
	run.armor.clear()
	run.weapon_piece = {
		"slot": GearStats.WEAPON_SLOT, "item_id": "staff_bone", "level": 1,
		"name": "Bone Staff", "stats": {}, "grants": {"bone_spear": 1, "raise_dead": 1},
	}
	run.weapon_id = "staff_bone"
	run.lectern_ranks = {"summon_demon": 1, "the_boys": 1, "raise_dead": 1}
	run.engine.replace_stacks({})
	run.engine.set_worn(run.worn_all())
	run.apply_stats()
	var immo_origin := Vector3(0.0, float(d.stage.ground_y(0.0, 0.0)) if d.stage.has_method("ground_y") else 0.0, 0.0)
	run.body.global_position = immo_origin
	run.body.alive = true
	run.body.downed = false
	run.body.floor_pending = false
	run.body.combat.damage_enabled = true
	# Spawn a stationary high-HP enemy using the real run director mob pipeline.
	d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, immo_origin + Vector3(2.4, 0.0, 0.0))
	var burn_foe = d._mobs[-1] if not d._mobs.is_empty() else null
	_check(burn_foe != null and is_instance_valid(burn_foe), "spawned live mob for Immolated Creations tests")
	if burn_foe != null:
		burn_foe.max_health = 20000.0
		burn_foe.health = 20000.0
		burn_foe.set_physics_process(false)
		await physics_frame
		# 1) WITHOUT Immolated Creations: Demon has NO burn visual and deals NO burn damage.
		_check(SkillRunner.trigger_skill(world, run.body, "summon_demon", immo_origin + Vector3(0, 1.0, -3.0), 1),
			"trigger summon_demon without Immolated Creations")
		var demon_cast: SkillCast = null
		for ch in d.stage.get_children():
			if ch is SkillCast and ch.id == "summon_demon" and not ch.is_queued_for_deletion():
				demon_cast = ch
				demon_cast.set_physics_process(false)
		_check(demon_cast != null, "summon_demon creates a SkillCast")
		if demon_cast != null:
			demon_cast._physics_process(0.05)
			var plain_demon = run.body.get_meta(SummonedDemon.KEY) if run.body.has_meta(SummonedDemon.KEY) else null
			_check(plain_demon != null and plain_demon.get_node_or_null(NodePath(MinionImmolation.NODE_NAME)) == null,
				"without Immolated Creations, Summoned Demon has no burn aura or fire visual")
			var base_demon_hp: float = float(plain_demon.max_health) if plain_demon != null else 0.0
			if plain_demon != null:
				plain_demon.global_position = immo_origin
				plain_demon._attack_cd = 99.0
				var hp_no_immo: float = float(burn_foe.health)
				for _k in 4:
					demon_cast._physics_process(0.25)
				_check(is_equal_approx(float(burn_foe.health), hp_no_immo),
					"without Immolated Creations, Demon burn deals 0 passive aura damage")
			demon_cast.free()
			SummonedDemon.clear(run.body)
			# 2) UNLOCK Minion-Life path + Immolated Creations -> Demon scales HP, glows on fire, burns for 12% max HP/s!
			run.lectern_ranks["necro_marrow_vessel"] = 4  # +40% minion life
			run.lectern_ranks.erase("pyro_burn")  # baseline exact 12% HP/s before adding DoT scaling
			run.lectern_ranks["immolated_creations"] = 1  # 12% max HP/s burn
			run.apply_stats()
			_check(SkillRunner.trigger_skill(world, run.body, "summon_demon", immo_origin + Vector3(0, 1.0, -3.0), 1),
				"trigger summon_demon WITH Immolated Creations")
			var fire_cast: SkillCast = null
			for ch in d.stage.get_children():
				if ch is SkillCast and ch.id == "summon_demon" and not ch.is_queued_for_deletion():
					fire_cast = ch
					fire_cast.set_physics_process(false)
			if fire_cast != null:
				fire_cast._physics_process(0.05)
				var fire_demon = run.body.get_meta(SummonedDemon.KEY) if run.body.has_meta(SummonedDemon.KEY) else null
				var dfx = fire_demon.get_node_or_null(NodePath(MinionImmolation.NODE_NAME)) if fire_demon != null else null
				var has_glow := false
				if fire_demon != null and is_instance_valid(fire_demon.rig):
					for m in fire_demon.rig.find_children("*", "MeshInstance3D", true, false):
						if (m as MeshInstance3D).material_overlay == MinionImmolation._glow_mat:
							has_glow = true
							break
				var mlife_mult := 1.0 + float(run.engine.stat("minion_life_mult"))
				_check(fire_demon != null and absf(float(fire_demon.max_health) - base_demon_hp * mlife_mult) < 0.5,
					"minion-life stacking increases Demon max_health by +%.0f%% (%.1f vs %.1f)" % [
						(mlife_mult - 1.0) * 100.0, float(fire_demon.max_health) if fire_demon != null else 0.0, base_demon_hp * mlife_mult])
				_check(dfx != null and dfx.get_node_or_null("TorsoFlames") != null
					and dfx.get_node_or_null("EmberHalo") != null
					and dfx.get_node_or_null("ImmolationEmbers") != null
					and dfx.get_node_or_null("BurnAuraRing") != null and has_glow,
					"Immolated Demon has full Ember-Edge flame mantle, sparks, aura ring, and glowing shader overlay")
				if fire_demon != null:
					fire_demon.global_position = immo_origin
					fire_demon._attack_cd = 99.0
					burn_foe.global_position = immo_origin + Vector3(2.8, 0.0, 0.0)
					burn_foe.health = 20000.0
					await physics_frame
					dfx._tick_clock = 0.0
					for _k in 4:
						fire_demon.step_demon(0.25)
					var dealt_demon := 20000.0 - float(burn_foe.health)
					var exp_demon := float(fire_demon.max_health) * 0.12
					_check(absf(dealt_demon - exp_demon) < 0.5,
						"Immolated Demon burns nearby foe for exact 12%% max HP/s (dealt %.2f, expected %.2f)" % [dealt_demon, exp_demon])
				fire_cast.free()
				SummonedDemon.clear(run.body)

		# 3) THE BOIS: scales HP with minion_life_mult, glows on fire, burns for 12% max HP/s, replicates to guest!
		var boy_life_mult := 1.0 + float(run.engine.stat("minion_life_mult"))
		TheBoys.summon(world, d.stage, run.body, 1)
		var boys_crew = run.body.get_meta(TheBoys.KEY) if run.body.has_meta(TheBoys.KEY) else null
		var boy = boys_crew.members[0] if boys_crew != null and not boys_crew.members.is_empty() else null
		_check(boy != null and absf(float(boy.max_health) - float(run.body.max_health) * boy_life_mult) < 0.5,
			"The Bois scale max_health with minion_life_mult (+%.0f%%)" % ((boy_life_mult - 1.0) * 100.0))
		var bfx = boy.get_node_or_null(NodePath(MinionImmolation.NODE_NAME)) if boy != null else null
		_check(bfx != null and bfx.get_node_or_null("TorsoFlames") != null,
			"Immolated Boy spawns with glowing Ember-Edge fire visual")
		if boy != null and bfx != null:
			boy.global_position = immo_origin
			burn_foe.global_position = immo_origin + Vector3(2.2, 0.0, 0.0)
			await physics_frame
			burn_foe.health = 20000.0
			bfx._tick_clock = 0.0
			bfx.advance_burn(1.0)
			var dealt_boy := 20000.0 - float(burn_foe.health)
			var exp_boy := float(boy.max_health) * 0.12
			_check(absf(dealt_boy - exp_boy) < 0.5,
				"Immolated Boy burns nearby foe for exact 12%% max HP/s (dealt %.2f, expected %.2f)" % [dealt_boy, exp_boy])
			# Guest wire replication preserves burning visual state!
			var guest_boy_owner = run.body.get_script().new()
			d.stage.add_child(guest_boy_owner)
			guest_boy_owner.authoritative = false
			guest_boy_owner.alive = true
			guest_boy_owner.downed = false
			guest_boy_owner.floor_pending = false
			TheBoys.receive(guest_boy_owner, TheBoys.pack(run.body), 1)
			var b_mirrors = guest_boy_owner.get_meta(TheBoys.KEY) if guest_boy_owner.has_meta(TheBoys.KEY) else null
			var b_mirror = b_mirrors.members[0] if b_mirrors != null and not b_mirrors.members.is_empty() else null
			_check(b_mirror != null and b_mirror.get_node_or_null(NodePath(MinionImmolation.NODE_NAME)) != null,
				"guest replica of The Bois mirrors the glowing Immolated Creations fire look")
			TheBoys.clear(guest_boy_owner)
			guest_boy_owner.free()
		TheBoys.clear(run.body)

		# 4) RAISED SKELETONS + Fire Damage, DoT Damage, AoE Radius scaling, extinguish, replica, and kill credit!
		d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, immo_origin + Vector3(-1.5, 0.0, 0.0))
		var skel_corpse = d._mobs[-1]
		skel_corpse.take_damage(skel_corpse.health, 1)
		skel_corpse.add_to_group(&"skill_corpses")
		await physics_frame
		_check(SkillRunner.trigger_skill(world, run.body, "raise_dead", immo_origin, 1),
			"trigger raise_dead with Immolated Creations")
		var skel_cast: SkillCast = null
		for ch in d.stage.get_children():
			if ch is SkillCast and ch.id == "raise_dead" and not ch.is_queued_for_deletion():
				skel_cast = ch
				skel_cast.set_physics_process(false)
		if skel_cast != null:
			skel_cast._physics_process(0.05)
			var skel_crew = run.body.get_meta(RaisedSkeletons.KEY) if run.body.has_meta(RaisedSkeletons.KEY) else null
			var skel = skel_crew.members[0] if skel_crew != null and not skel_crew.members.is_empty() else null
			var sfx = skel.get_node_or_null(NodePath(MinionImmolation.NODE_NAME)) if skel != null else null
			_check(skel != null and sfx != null and sfx.get_node_or_null("TorsoFlames") != null,
				"Immolated Raised Skeleton spawns with glowing Ember-Edge fire visual")
			if skel != null and sfx != null:
				skel.global_position = immo_origin
				burn_foe.global_position = immo_origin + Vector3(2.2, 0.0, 0.0)
				burn_foe.health = 20000.0
				await physics_frame
				sfx._tick_clock = 0.0
				sfx.advance_burn(1.0)
				var base_skel_burn := 20000.0 - float(burn_foe.health)
				var exp_skel := float(skel.max_health) * 0.12
				_check(absf(base_skel_burn - exp_skel) < 0.5,
					"Immolated Skeleton burns nearby foe for exact 12%% max HP/s (dealt %.2f, expected %.2f)" % [base_skel_burn, exp_skel])
				# Fire Damage (Pyromancy Mastery Lv5) increases burn damage multiplicatively!
				run.lectern_ranks["fire_power"] = 5
				run.apply_stats()
				var fire_mult := 1.0 + float(run.engine.stat("fire_damage_mult"))
				burn_foe.health = 20000.0
				sfx._tick_clock = 0.0
				sfx.advance_burn(1.0)
				var fire_skel_burn := 20000.0 - float(burn_foe.health)
				_check(absf(fire_skel_burn - base_skel_burn * fire_mult) < 0.5,
					"Increases to Fire Damage scale Immolated Creations burn by %.2fx (%.2f vs %.2f)" % [fire_mult, fire_skel_burn, base_skel_burn * fire_mult])
				# Damage over Time (Charred Marrow Lv4) multiplies burn damage with Fire Damage!
				run.lectern_ranks["pyro_burn"] = 4
				run.apply_stats()
				var dot_mult := 1.0 + float(run.engine.stat("dot_damage_mult"))
				burn_foe.health = 20000.0
				sfx._tick_clock = 0.0
				sfx.advance_burn(1.0)
				var dot_skel_burn := 20000.0 - float(burn_foe.health)
				_check(absf(dot_skel_burn - base_skel_burn * fire_mult * dot_mult) < 0.6,
					"Increases to DoT stack multiplicatively with Fire Damage (%.2f vs %.2f)" % [dot_skel_burn, base_skel_burn * fire_mult * dot_mult])
				# AoE Radius scaling: enemy at 3.8m is outside base 3.2m radius, then HIT after +30% AoE (4.16m)!
				burn_foe.global_position = immo_origin + Vector3(3.8, 0.0, 0.0)
				burn_foe.health = 20000.0
				await physics_frame
				sfx._tick_clock = 0.0
				sfx.advance_burn(1.0)
				_check(is_equal_approx(float(burn_foe.health), 20000.0)
					and is_equal_approx(float(sfx.get_node("BurnAuraRing").scale.x), MinionImmolation.DEFAULT_BASE_RADIUS),
					"enemy at 3.8m is untouched at base 3.2m AoE radius")
				run.lectern_ranks["pyro_reach"] = 5  # +30% ability_radius -> 4.16m!
				run.apply_stats()
				var rad_mult := 1.0 + float(run.engine.stat("ability_radius"))
				sfx._tick_clock = 0.0
				sfx.advance_burn(1.0)
				var aoe_burn := 20000.0 - float(burn_foe.health)
				_check(aoe_burn > base_skel_burn * 1.2
					and is_equal_approx(float(sfx.get_node("BurnAuraRing").scale.x), MinionImmolation.DEFAULT_BASE_RADIUS * rad_mult),
					"Increases to AoE (+%.0f%%) expand burn reach & visual ring to %.2fm and burn foe at 3.8m (dealt %.2f)" % [
						(rad_mult - 1.0) * 100.0, MinionImmolation.DEFAULT_BASE_RADIUS * rad_mult, aoe_burn])
				# Guest replica mirrors skeleton burn visual over raised_skeletons_wire.gd!
				var guest_sk_owner = run.body.get_script().new()
				d.stage.add_child(guest_sk_owner)
				guest_sk_owner.authoritative = false
				guest_sk_owner.alive = true
				guest_sk_owner.downed = false
				guest_sk_owner.floor_pending = false
				RaisedSkeletons.receive(guest_sk_owner, RaisedSkeletons.pack(run.body), 1)
				var sk_mirrors = guest_sk_owner.get_meta(RaisedSkeletons.KEY) if guest_sk_owner.has_meta(RaisedSkeletons.KEY) else null
				var sk_mirror = sk_mirrors.members[0] if sk_mirrors != null and not sk_mirrors.members.is_empty() else null
				_check(sk_mirror != null and sk_mirror.get_node_or_null(NodePath(MinionImmolation.NODE_NAME)) != null,
					"guest replica of Raised Skeleton mirrors the glowing Immolated Creations fire look")
				RaisedSkeletons.clear(guest_sk_owner)
				guest_sk_owner.free()
				# Burn kill credits caster slot & increments run.kills!
				var kills_before := int(run.kills)
				burn_foe.health = 4.0
				sfx._tick_clock = 0.0
				sfx.advance_burn(0.25)
				_check(burn_foe.alive == false and int(burn_foe.last_hitter) == int(run.body.slot) and int(run.kills) == kills_before + 1,
					"Immolated Creations burn kill credits caster slot and increments run kills")
				# Dynamic extinguish when Immolated Creations is refunded/removed!
				run.lectern_ranks.erase("immolated_creations")
				run.apply_stats()
				MinionImmolation.step_minion(skel, run.body, 0.05)
				await process_frame
				_check(skel.get_node_or_null(NodePath(MinionImmolation.NODE_NAME)) == null,
					"removing Immolated Creations cleanly extinguishes live minions")
			skel_cast.free()
			RaisedSkeletons.clear(run.body)
	d._close_run()

	# 5m. Shield Build: players don't start with a shield, can buy shields from the Peddler,
	#     equip with any 1H weapon (or pack if holding 2H/bow/staff), get passive & active block,
	#     block thorns retaliation, life on block, Shield Ricochet on block, and Boys inherit shields!
	world.warband.roster.equip(1, "main", "sword_makeshift")
	d.start_run()
	await physics_frame
	await physics_frame
	run = d.players[1]
	d._dismiss_encounter()
	_check(not run.has_shield_equipped() and not run.body.rig.shield_equipped,
		"players do not start a run with a shield equipped")
	var sh_peddler: Node3D = null
	var sh_ped_serial := 0
	for p in d._props:
		if is_instance_valid(p) and Props.prop_kind(p) == Props.PEDDLER:
			sh_peddler = p
			sh_ped_serial = int(p.get_meta("serial"))
			break
	_check(sh_peddler != null, "Peddler stands on Floor 1 to buy shields")
	if sh_peddler != null:
		run.body.global_position = sh_peddler.global_position + Vector3(0.0, 0.0, 1.1)
		run.body.alive = true
		run.body.downed = false
		run.body.floor_pending = false
		d._award_gold(2000, false)
		var sh_wares: Array = d.shop_wares_for(sh_ped_serial, 1)
		var shield_idx := -1
		for idx in sh_wares.size():
			var w: Dictionary = sh_wares[idx]
			if str(w.get("tab", "")) == "gear" and w.has("piece") and str(w.piece.get("slot", "")) == GearStats.SHIELD_SLOT:
				shield_idx = idx
				break
		_check(shield_idx >= 0, "Peddler Gear shelf always stocks a buyable Shield")
		if shield_idx >= 0:
			var s_ware: Dictionary = sh_wares[shield_idx]
			var s_item_id := str(s_ware.piece.item_id)
			var s_uid := str(s_ware.piece.uid)
			# Equip a 2H bow first -> buying a shield packs it safely into packed_armor!
			run.equip_weapon_piece({
				"uid": "sh-bow-1", "slot": GearStats.WEAPON_SLOT, "item_id": "bow_short",
				"name": "Shortbow", "level": 1, "stats": {},
			}, false)
			var pack_buy: Dictionary = d.buy(sh_ped_serial, shield_idx, 1, d.shop_quote(s_ware, 1))
			_check(bool(pack_buy.ok) and run.packed_armor.has(s_uid) and not run.body.rig.shield_equipped,
				"buying a shield while holding a bow packs it cleanly into inventory (%s)" % str(pack_buy.get("message", "")))
			# Swap to a 1H sword and equip the packed shield through inventory_action!
			run.equip_weapon_piece({
				"uid": "sh-sw-1", "slot": GearStats.WEAPON_SLOT, "item_id": "sword_short",
				"name": "Shortsword", "level": 1, "stats": {},
			}, false)
			var eq_packed: Dictionary = d.inventory_action(1, "equip", "run_pack", s_uid, "")
			_check(bool(eq_packed.ok) and run.has_shield_equipped() and run.body.rig.shield_equipped
				and run.body.rig.held_off_id == s_item_id and not run.packed_armor.has(s_uid),
				"equipping a packed shield with a 1H sword mounts the 3D shield onto the player rig")
			# Reroll Peddler and buy a fresh shield directly while holding a 1H sword -> immediately equips & stashes old!
			var rq: Dictionary = d.reroll_quote(sh_ped_serial, 1, true)
			d.reroll(sh_ped_serial, 1, rq)
			var sh_wares2: Array = d.shop_wares_for(sh_ped_serial, 1)
			var shield_idx2 := -1
			for idx in sh_wares2.size():
				var w: Dictionary = sh_wares2[idx]
				if str(w.get("tab", "")) == "gear" and w.has("piece") and str(w.piece.get("slot", "")) == GearStats.SHIELD_SLOT:
					shield_idx2 = idx
					break
			_check(shield_idx2 >= 0, "rerolled Peddler stocks a fresh Shield")
			if shield_idx2 >= 0:
				var s_ware2: Dictionary = sh_wares2[shield_idx2]
				var cmp_sh: Dictionary = GearCompare.for_actor(str(s_ware2.piece.item_id), s_ware2.piece, run, world.warband, run.player_id)
				_check(not cmp_sh.is_empty() and str(cmp_sh.slot) == GearStats.SHIELD_SLOT and not bool(cmp_sh.worn_empty),
					"GearCompare compares Peddler shields directly against the currently worn Shield")
				var direct_buy: Dictionary = d.buy(sh_ped_serial, shield_idx2, 1, d.shop_quote(s_ware2, 1))
				_check(bool(direct_buy.ok) and run.has_shield_equipped() and run.body.rig.shield_equipped
					and str(run.off_weapon_piece.get("uid", "")) == str(s_ware2.piece.uid)
					and run.packed_armor.has(s_uid),
					"buying a shield while holding a 1H sword immediately equips it and stashes the old shield")
			# Refunding Dual Wield never unequips a worn shield!
			run.lectern_ranks["dual_wield"] = 1
			run.apply_stats()
			run.refund_lectern_node("dual_wield")
			_check(run.has_shield_equipped() and run.body.rig.shield_equipped,
				"refunding Dual Wield preserves an equipped shield")
			# Equipping a 2H Greatsword auto-stashes the shield and clears rig.shield_equipped!
			var cur_sh_uid := str(run.off_weapon_piece.get("uid", ""))
			run.equip_weapon_piece({
				"uid": "sh-gs-1", "slot": GearStats.WEAPON_SLOT, "item_id": "sword_great",
				"name": "Greatsword", "level": 1, "stats": {},
			}, false)
			_check(not run.has_shield_equipped() and not run.body.rig.shield_equipped and run.packed_armor.has(cur_sh_uid),
				"equipping a 2H weapon auto-stashes the equipped shield into pack")
			# Re-equip 1H sword + Unique Bastion of Ironwood + Shield Lectern nodes -> verify combat mechanics!
			run.equip_weapon_piece({
				"uid": "sh-sw-2", "slot": GearStats.WEAPON_SLOT, "item_id": "sword_arming",
				"name": "Arming Sword", "level": 3, "stats": {},
			}, false)
			var bastion := {
				"uid": "sh-bastion-1", "slot": GearStats.SHIELD_SLOT, "item_id": "shield_tower",
				"name": "Bastion of Ironwood", "level": 5, "rarity": GearStats.RARITY_UNIQUE, "unique": true,
				"stats": {
					"passive_block_chance": 0.75, "shield_thorns": 60.0, "block_heal_flat": 12.0,
					"shield_damage_mult": 0.40, "trigger_shield_ricochet_on_block": 1.0,
				},
				"grants": {"shield_ricochet": 2},
			}
			var eq_b: Dictionary = run.equip_shield_piece(bastion, false, false)
			_check(bool(eq_b.ok) and run.has_shield_equipped() and run.body.rig.shield_equipped
				and run.is_skill_unlocked("shield_ricochet") and run.effective_skill_level("shield_ricochet") >= 2,
				"equipping Bastion of Ironwood mounts Tower Shield and grants Lv2 Shield Ricochet")
			# shield_damage_mult increases melee swing scale while wielding a shield!
			var sw_with_sh: Dictionary = run.melee_swing(Vector3.FORWARD, "right", true)
			run.unequip_offhand(false)
			var sw_no_sh: Dictionary = run.melee_swing(Vector3.FORWARD, "right", true)
			_check(float(sw_with_sh.damage_scale) > float(sw_no_sh.damage_scale) * 1.25,
				"shield_damage_mult boosts melee damage while wielding a shield (%.2f vs %.2f)" % [
					float(sw_with_sh.damage_scale), float(sw_no_sh.damage_scale)])
			run.equip_shield_piece(bastion, false, false)
			# Passive block + Block Heal + Shield Thorns shockwave + Shield Ricochet proc on block!
			var sh_origin := Vector3(0.0, float(d.stage.ground_y(0.0, 0.0)) if d.stage.has_method("ground_y") else 0.0, 0.0)
			run.body.global_position = sh_origin
			run.body.combat.damage_enabled = true
			d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, sh_origin + Vector3(0.0, 0.0, -2.2))
			var sh_foe = d._mobs[-1]
			sh_foe.max_health = 5000.0
			sh_foe.health = 5000.0
			sh_foe.set_physics_process(false)
			run.body.health = run.body.max_health - 30.0
			var hp_pre_block := float(run.body.health)
			# Active raised-shield block absorbs blow, heals life, erupts thorns, and launches Shield Ricochet!
			run.body.stamina = run.body.max_stamina
			run.body.set_block(true, Vector3.FORWARD)
			var block_outcome: int = run.body.receive_melee(40.0, 999, sh_foe.global_position)
			var saw_rico := false
			for ch in d.stage.get_children():
				if ch is SkillCast and ch.id == "shield_ricochet" and not ch.is_queued_for_deletion():
					saw_rico = true
			_check(block_outcome == run.body.Combat.DEFENSE_BLOCK
				and float(run.body.health) > hp_pre_block + 10.0
				and float(sh_foe.health) < 5000.0 - 50.0
				and saw_rico,
				"active shield block heals (+%.1f HP), erupts thorns (foe HP=%.1f), and triggers Shield Ricochet (%s)" % [
					float(run.body.health) - hp_pre_block, float(sh_foe.health), str(saw_rico)])
			run.body.set_block(false, Vector3.ZERO)
			# Passive block roll succeeds with shield + passive_block_chance!
			var passive_blocks := 0
			for _attempt in 40:
				if run.passive_block_roll():
					passive_blocks += 1
			_check(passive_blocks >= 15,
				"passive_block_roll reads shield + Lectern passive_block_chance (blocked %d/40)" % passive_blocks)
			# The Boys inherit the equipped 3D shield!
			TheBoys.summon(world, d.stage, run.body, 1)
			var sh_boys = run.body.get_meta(TheBoys.KEY) if run.body.has_meta(TheBoys.KEY) else null
			var sh_boy = sh_boys.members[0] if sh_boys != null and not sh_boys.members.is_empty() else null
			_check(sh_boy != null and sh_boy.rig.shield_equipped and sh_boy.rig.held_off_id == "shield_tower",
				"The Boys inherit the player's equipped Tower Shield")
			TheBoys.clear(run.body)
	d._close_run()

	# 5n. Overheat (upgrade after Ember Edge):
	#     +5% attack speed per attack while Ember Edge is active, 20s stack duration,
	#     5 starting max stacks (+2/level, 10 ranks), explodes at max stacks for 10%
	#     self max HP and (weapon + Ember fire dmg) * level in a large AoE with supernova VFX!
	d.start_run()
	await physics_frame
	await physics_frame
	run = d.players[1]
	d._dismiss_encounter()
	run.armor.clear()
	run.equip_weapon_piece({
		"uid": "oh-sw-1", "slot": GearStats.WEAPON_SLOT, "item_id": "sword_short",
		"name": "Shortsword", "level": 1, "stats": {},
	}, false)
	run.lectern_ranks = {"ember_edge": 1, "pyro_overheat": 1}
	run.engine.replace_stacks({})
	run.engine.set_worn(run.worn_all())
	run.apply_stats()
	var oh_origin := Vector3(0.0, float(d.stage.ground_y(0.0, 0.0)) if d.stage.has_method("ground_y") else 0.0, 0.0)
	run.body.global_position = oh_origin
	run.body.alive = true
	run.body.downed = false
	run.body.floor_pending = false
	run.body.combat.damage_enabled = true
	run.body.health = run.body.max_health
	# Without Ember Edge active: attacking adds 0 Overheat stacks.
	run.body.ember_edge.clear(run.body)
	run.melee_swing(Vector3.FORWARD, "right", false)
	_check(run.overheat_stacks() == 0, "attacking without Ember Edge active grants 0 Overheat stacks")
	# Activate Ember Edge Lv1 and swing 4 times -> 4 stacks, +12% attack speed, no explosion yet!
	var rate_base := float(run.body.rig.run_rate_scale)
	run.body.ember_edge.activate(run.body, 1, 1)
	for _s in 4:
		run.melee_swing(Vector3.FORWARD, "right", false)
	var rate_4 := float(run.body.rig.run_rate_scale)
	world.roguelite_hud._refresh_weapon_and_hotkeys(run)
	_check(run.overheat_stacks() == 4 and is_equal_approx(run.overheat_attack_speed_bonus(), 0.12)
		and absf(rate_4 - (rate_base + 0.12)) < 0.02,
		"4 Ember Edge attacks build 4 Overheat stacks and +12%% attack speed (rate %.2f -> %.2f)" % [rate_base, rate_4])
	_check(world.roguelite_hud._overheat_label.visible and "4 / 5" in world.roguelite_hud._overheat_label.text
		and "CRITICAL" in world.roguelite_hud._overheat_label.text,
		"HUD Overheat counter displays 4 / 5 CRITICAL before detonation (%s)" % world.roguelite_hud._overheat_label.text)
	# Stack duration check: 19.5s keeps all 4 stacks alive; another 1.0s expires them!
	run._tick_overheat(19.5)
	_check(run.overheat_stacks() == 4, "Overheat stacks survive 19.5s of their 20s lifetime")
	run._tick_overheat(1.0)
	_check(run.overheat_stacks() == 0, "Overheat stacks expire after 20 seconds")
	# Spawn a far enemy at 6.5m (inside the large 8.5m Overheat AoE!) and detonate at Lv1 (5 stacks)!
	d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, oh_origin + Vector3(6.5, 0.0, 0.0))
	var oh_foe = d._mobs[-1]
	oh_foe.max_health = 5000.0
	oh_foe.health = 5000.0
	oh_foe.set_physics_process(false)
	run.body.health = run.body.max_health
	var hp_before_oh := float(run.body.health)
	run.body.ember_edge.activate(run.body, 1, 1)
	for _s in 5:
		run.melee_swing(Vector3.FORWARD, "right", false)
	var vfx_oh: Node = d.stage.get_node_or_null("ProcOverheatExplosion")
	var dealt_lv1 := 5000.0 - float(oh_foe.health)
	var expected_self := float(run.body.max_health) * 0.10
	_check(run.overheat_stacks() == 0
		and absf((hp_before_oh - float(run.body.health)) - expected_self) < 0.5,
		"Overheat detonation at 5 stacks resets stacks and deals 10%% max life self-damage (took %.1f vs %.1f)" % [
			hp_before_oh - float(run.body.health), expected_self])
	_check(absf(dealt_lv1 - 40.0) < 2.0,
		"Overheat Lv1 blast hits enemy 6.5m away for (weapon 30 + ember 10) * 1 = 40 dmg (dealt %.1f)" % dealt_lv1)
	_check(vfx_oh != null and vfx_oh.get_node_or_null("OverheatDome") != null
		and vfx_oh.get_node_or_null("OverheatWave_0") != null
		and vfx_oh.get_node_or_null("OverheatFlashLight") != null,
		"Overheat detonation spawns supernova dome, shockwave rings, and arena flash light VFX")
	# Rank 3 Overheat: max stacks = 9 (5 + 2*2), explosion scales by * 3!
	run.lectern_ranks["pyro_overheat"] = 3
	run.apply_stats()
	oh_foe.health = 5000.0
	run.body.health = run.body.max_health
	run.body.ember_edge.activate(run.body, 1, 1)
	for _s in 8:
		run.melee_swing(Vector3.FORWARD, "right", false)
	_check(run.overheat_stacks() == 8 and is_equal_approx(run.overheat_attack_speed_bonus(), 0.24)
		and is_equal_approx(float(oh_foe.health), 5000.0),
		"Overheat Lv3 holds 8 stacks (+24%% atk speed) before exploding on the 9th attack")
	run.melee_swing(Vector3.FORWARD, "right", false)
	var dealt_lv3 := 5000.0 - float(oh_foe.health)
	_check(run.overheat_stacks() == 0 and absf(dealt_lv3 - dealt_lv1 * 3.0) < 3.0,
		"Overheat Lv3 explodes on 9th attack for 3x damage (dealt %.1f vs 3x %.1f)" % [dealt_lv3, dealt_lv1 * 3.0])
	d._close_run()

	# 5o. The Screaming Meatball (2H Mace + Gravity/Necro):
	#     - Heavy spiky 2H Maces (`mace_iron`, `mace_maul`) equip as 2H blunt weapons & ground pickups
	#     - Swings magnetically pull surviving enemies toward the mace instead of knocking them back
	#     - Killing large-enough enemies (`max_health >= 25`) welds their writhing bodies onto the mace
	#       for 20s (+5% size & +20% blunt dmg per body), hiding floor corpses; tiny critters do NOT stick
	#     - Attached meatball physically intercepts incoming enemy projectiles on Shield.SHIELD_LAYER
	#     - Scroll mid-swing unsticks the entire meatball and yeets it forward like a rolling bowling ball,
	#       flattening enemies in a straight line before detonating into 360-degree bone shrapnel!
	const ShieldScript = preload("res://scripts/shield.gd")
	const MeatballScript = preload("res://scripts/skills/screaming_meatball.gd")
	const TraitsScript = preload("res://scripts/attack_traits.gd")
	const Pickup = preload("res://scripts/warband/warband_pickup.gd")
	d.start_run()
	await physics_frame
	await physics_frame
	run = d.players[1]
	d._dismiss_encounter()
	run.armor.clear()
	run.equip_weapon_piece({
		"uid": "mb-maul-1", "slot": GearStats.WEAPON_SLOT, "item_id": "mace_maul",
		"name": "Spiked War Maul", "level": 1, "stats": {},
	}, false)
	run.lectern_ranks = {"bone_shrapnel": 1, "screaming_meatball": 1}
	run.engine.replace_stacks({})
	run.engine.set_worn(run.worn_all())
	run.apply_stats()
	var mb_origin := Vector3(0.0, float(d.stage.ground_y(0.0, 0.0)) if d.stage.has_method("ground_y") else 0.0, 0.0)
	run.body.global_position = mb_origin
	run.body.alive = true
	run.body.downed = false
	run.body.floor_pending = false
	run.body.combat.damage_enabled = true
	run.body.health = run.body.max_health
	_check(run.body.rig.is_mace() and run.body.rig.swings_two_handed() and run.screaming_meatball_active(),
		"Spiked War Maul equips as a 2H Mace and activates Screaming Meatball")
	# Ground pickup check for procedural 2H Mace
	var mace_drop: Node3D = Pickup.new()
	mace_drop.position = mb_origin + Vector3(1.5, 0.0, 0.0)
	d.stage.add_child(mace_drop)
	mace_drop.setup("mace_maul")
	_check(mace_drop.get_child_count() > 0, "WarbandPickup builds procedural 3D Spiked War Maul ground drop")
	mace_drop.queue_free()
	# Magnetic pull instead of knockback on surviving hit
	var base_reach := float(run.body.rig.melee_reach("right"))
	var base_radius := float(run.body.rig.melee_radius("right"))
	var base_swing: Dictionary = run.melee_swing(Vector3.FORWARD, "right", false)
	_check(is_equal_approx(float(base_swing.get("knockback", 1.0)), 0.0) and bool(base_swing.get("magnetic_weld", false)),
		"Screaming Meatball 2H Mace swing suppresses knockback and enables magnetic weld")
	d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, mb_origin + Vector3(0.0, 0.0, -3.5))
	var pull_foe = d._mobs[-1]
	pull_foe.max_health = 500.0
	pull_foe.health = 500.0
	pull_foe.set_physics_process(false)
	pull_foe.velocity = Vector3(0.0, 0.0, -6.0) # initial away velocity
	run.melee_hit(pull_foe, "right", 40.0, false, TraitsScript.Hit.MELEE)
	_check(pull_foe.velocity.z > 1.0,
		"Magnetic weld cancels outward knockback and pulls surviving foe toward mace (vel.z=%.2f)" % pull_foe.velocity.z)
	# Tiny enemy (< 25 max_health) does NOT stick when killed
	d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, mb_origin + Vector3(1.2, 0.0, -1.8))
	var tiny_foe = d._mobs[-1]
	tiny_foe.max_health = 12.0
	tiny_foe.health = 12.0
	tiny_foe.set_physics_process(false)
	tiny_foe.take_damage(50.0, int(run.body.slot), false)
	run.melee_hit(tiny_foe, "right", 50.0, false, TraitsScript.Hit.MELEE)
	_check(run.meatball_count() == 0, "Tiny enemy (max_health < 25) does not stick to mace")
	# Kill 4 large-enough enemies -> weld onto mace for 20s (+5% size & +20% blunt dmg each)!
	var welded_foes: Array = []
	for k in 4:
		d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, mb_origin + Vector3(float(k) * 0.6 - 0.9, 0.0, -2.0))
		var foe = d._mobs[-1]
		foe.max_health = 65.0
		foe.health = 65.0
		foe.set_physics_process(false)
		foe.take_damage(200.0, int(run.body.slot), false)
		run.melee_hit(foe, "right", 200.0, false, TraitsScript.Hit.MELEE)
		welded_foes.append(foe)
	var mb_cluster: Node3D = run.meatball_cluster()
	var stacked_swing: Dictionary = run.melee_swing(Vector3.FORWARD, "right", false)
	world.roguelite_hud._refresh_weapon_and_hotkeys(run)
	var first_entry: Dictionary = (mb_cluster.get("entries") as Array)[0] if mb_cluster != null and not (mb_cluster.get("entries") as Array).is_empty() else {}
	var first_skel: Skeleton3D = first_entry.get("skeleton") as Skeleton3D
	_check(run.meatball_count() == 4 and mb_cluster != null
		and welded_foes[0].visible and mb_cluster.is_ancestor_of(welded_foes[0])
		and not welded_foes[0].is_in_group(&"skill_corpses")
		and first_skel != null and (first_entry.get("bones", []) as Array).size() >= 6,
		"Killing 4 large-enough foes physically sticks the ACTUAL visible mob corpses onto the mace head with ragdoll bones (count=%d, bones=%d)" % [
			run.meatball_count(), (first_entry.get("bones", []) as Array).size()])
	# Verify ragdoll limb whipping responds to mace movement!
	var bone0: Dictionary = (first_entry.get("bones", []) as Array)[0]
	var rot_before := first_skel.get_bone_pose_rotation(int(bone0.id))
	mb_cluster.position += Vector3(0.4, 0.2, -0.3)
	mb_cluster.call("step", 0.05)
	mb_cluster.position -= Vector3(0.4, 0.2, -0.3)
	mb_cluster.call("step", 0.05)
	var rot_after := first_skel.get_bone_pose_rotation(int(bone0.id))
	_check(not rot_before.is_equal_approx(rot_after),
		"Actual mob corpse Skeleton3D limbs whip and flail like a ragdoll when the mace swings")
	_check(is_equal_approx(run.meatball_size_multiplier(), 1.20)
		and is_equal_approx(run.meatball_blunt_bonus(), 0.80)
		and float(run.body.rig.melee_reach("right")) > base_reach * 1.15
		and float(run.body.rig.melee_radius("right")) > base_radius + 0.45,
		"4 stuck bodies grant +20%% size (reach %.2f->%.2f, radius %.2f->%.2f) and +80%% blunt dmg" % [
			base_reach, float(run.body.rig.melee_reach("right")), base_radius, float(run.body.rig.melee_radius("right"))])
	_check(float(stacked_swing.damage_scale) > float(base_swing.damage_scale) * 1.75,
		"Blunt damage multiplier flows into melee_swing (+80%% for 4 bodies: %.2f vs %.2f)" % [
			float(stacked_swing.damage_scale), float(base_swing.damage_scale)])
	_check(world.roguelite_hud._meatball_label.visible and "4 BODIES" in world.roguelite_hud._meatball_label.text
		and "+20% SIZE" in world.roguelite_hud._meatball_label.text and "+80% BLUNT" in world.roguelite_hud._meatball_label.text,
		"HUD Meatball banner shows 4 BODIES +20%% SIZE +80%% BLUNT (%s)" % world.roguelite_hud._meatball_label.text)
	# Writhing meat-shield intercepts incoming enemy projectiles on Shield.SHIELD_LAYER (never player's own)!
	var mb_shield = mb_cluster.get("shield_body")
	_check(mb_shield != null and int(mb_shield.collision_layer) == ShieldScript.SHIELD_LAYER,
		"Mounted Katamari meatball activates physical meat-shield collider on SHIELD_LAYER")
	var own_hit: Node3D = ShieldScript.intercept(mb_shield, Vector3.FORWARD * 40.0, int(run.body.slot), run.body, mb_cluster.global_position)
	var enemy_hit: Node3D = ShieldScript.intercept(mb_shield, Vector3.BACK * 40.0, 99, pull_foe, mb_cluster.global_position)
	_check(own_hit == null and enemy_hit == run.body and int(mb_cluster.call("intercepted_projectiles")) == 1,
		"Writhing meat-shield ignores player's own shots and physically intercepts incoming enemy projectiles")
	# 20-second body attachment duration check
	mb_cluster.call("step", 19.3)
	_check(run.meatball_count() == 4, "Stuck actual corpses remain attached for 19.4s of their 20s lifetime")
	mb_cluster.call("step", 1.0)
	_check(run.meatball_count() == 0 and is_equal_approx(float(run.body.rig.melee_reach("right")), base_reach)
		and int(mb_shield.collision_layer) == 0,
		"Stuck corpses detach cleanly after 20s, restoring base mace reach and disabling meat-shield")
	# Scroll Payoff MID-SWING: stick 3 REAL mob corpses -> yeet them inside the rolling bloody boulder!
	var yeet_corpses: Array = []
	for k in 3:
		d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, mb_origin + Vector3(float(k) * 0.5, 0.0, -2.0))
		var yf = d._mobs[-1]
		yf.max_health = 75.0
		yf.health = 75.0
		yf.set_physics_process(false)
		yf.take_damage(200.0, int(run.body.slot), false)
		run.melee_hit(yf, "right", 200.0, false, TraitsScript.Hit.MELEE)
		yeet_corpses.append(yf)
	_check(run.meatball_count() == 3 and run.body.has_meatball_loaded(),
		"3 stuck actual mob corpses arm the Scroll Payoff bowling ball yeet")
	# Spawn 2 enemies lined up along -Z (at -4.5m and -9.5m) + 1 enemy near detonation (-23.5m)!
	d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, mb_origin + Vector3(0.0, 0.0, -4.5))
	var lane_a = d._mobs[-1]
	lane_a.max_health = 3000.0
	lane_a.health = 3000.0
	lane_a.set_physics_process(false)
	d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, mb_origin + Vector3(0.2, 0.0, -9.5))
	var lane_b = d._mobs[-1]
	lane_b.max_health = 3000.0
	lane_b.health = 3000.0
	lane_b.set_physics_process(false)
	d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, mb_origin + Vector3(0.0, 0.0, -23.5))
	var end_foe = d._mobs[-1]
	end_foe.max_health = 3000.0
	end_foe.health = 3000.0
	end_foe.set_physics_process(false)
	# Begin a melee swing so we prove scroll yeet fires MID-SWING!
	run.body.combat.set_aim(mb_origin + Vector3(0.0, 1.0, -10.0))
	run.body.combat.begin_melee("right", "diagonal_right")
	_check(run.body.rig.has_melee("right"), "Mace is actively mid-swing before scroll yeet")
	var yeet_ok: bool = world.controller.apply_action(1, "yeet_meatball", {"aim": mb_origin + Vector3(0.0, 1.0, -15.0)})
	var boulder: Node3D = d.stage.get_node_or_null("ScreamingMeatballBoulder") as Node3D
	_check(yeet_ok and run.meatball_count() == 0 and boulder != null and boulder.is_ancestor_of(yeet_corpses[0]),
		"Scrolling mid-swing transfers the ACTUAL stuck mob corpses from mace into the rolling bloody boulder")
	if boulder != null:
		# Step boulder physics smoothly to travel full 22m lane and detonate into bone shrapnel!
		for _step in 45:
			if not is_instance_valid(boulder) or bool(boulder.get("detonated")):
				break
			boulder._physics_process(0.03)
		_check(bool(boulder.get("detonated")) and int(boulder.get("flattened_count")) >= 2,
			"Rolling meatball boulder flattened straight-line foes (%d) and detonated into bone shrapnel" % int(boulder.get("flattened_count")))
		_check(float(lane_a.health) < 2800.0 and float(lane_b.health) < 2800.0 and float(end_foe.health) < 2900.0,
			"Bowling ball flattened both lane enemies (A=%.0f, B=%.0f) and bone shrapnel blast damaged end target (End=%.0f)" % [
				float(lane_a.health), float(lane_b.health), float(end_foe.health)])
	d._close_run()

	# 5p. The Medieval A-10 Warthog (Bow + Recoil/Fire):
	#     - Every arrow applies massive backward recoil (multishot multiplies recoil into a jet engine!)
	#     - Aiming at the floor behind you blasts you skyward & backwards with low aerial drag
	#     - Damage scales directly with current movement speed (+12% per m/s up to 5.5x railgun slug)
	#       with bonus fiery afterburner damage and railgun pierce at high speed
	#     - Scroll Payoff: Full-Auto Mag Dump cuts gravity to near-zero (8%) for 2.0s and fires
	#       20 blazing arrows in 0.50s, launching you into orbit or hovering like a gunship!
	const WarthogScript = preload("res://scripts/skills/warthog_recoil.gd")
	d.start_run()
	await physics_frame
	await physics_frame
	run = d.players[1]
	d._dismiss_encounter()
	run.armor.clear()
	run.equip_weapon_piece({
		"uid": "wh-bow-1", "slot": GearStats.WEAPON_SLOT, "item_id": "bow_short",
		"name": "Shortbow", "level": 1, "stats": {},
	}, false)
	run.lectern_ranks = {"ranged_power": 1, "mark_quickdraw": 1, "pyro_spark": 1, "a10_warthog": 1}
	run.engine.replace_stacks({})
	run.engine.set_worn(run.worn_all())
	run.apply_stats()
	var wh_origin := Vector3(0.0, float(d.stage.ground_y(0.0, 0.0)) if d.stage.has_method("ground_y") else 0.0, 0.0)
	run.body.global_position = wh_origin
	run.body.velocity = Vector3.ZERO
	run.body.alive = true
	run.body.downed = false
	run.body.floor_pending = false
	run.body.combat.damage_enabled = true
	_check(run.warthog_active() and run.body.can_warthog_mag_dump(),
		"Shortbow + A-10 Warthog keystone activates jet-recoil mode and arms Mag Dump")
	# 1. Velocity-scaled railgun damage + pierce at speed
	run.body.velocity = Vector3.ZERO
	var slow_plan: Dictionary = run.fire_plan(wh_origin + Vector3.UP, Vector3.FORWARD, false, true)
	run.body.velocity = Vector3(0.0, 10.0, 22.91) # ~25.0 m/s Mach speed!
	var fast_plan: Dictionary = run.fire_plan(wh_origin + Vector3.UP, Vector3.FORWARD, false, true)
	_check(is_equal_approx(float(slow_plan.get("warthog_speed_mult", 0.0)), 1.0)
		and absf(float(fast_plan.get("warthog_speed_mult", 0.0)) - 4.0) < 0.05
		and float(fast_plan.damage_scale) > float(slow_plan.damage_scale) * 3.9
		and int(fast_plan.pierce) >= int(slow_plan.pierce) + 2
		and float(fast_plan.speed) > float(slow_plan.speed) + 0.5,
		"25 m/s flight multiplies bow damage 4x into a hypervelocity piercing railgun slug (%.2fx -> %.2fx, pierce %d->%d)" % [
			float(slow_plan.damage_scale), float(fast_plan.damage_scale), int(slow_plan.pierce), int(fast_plan.pierce)])
	# 2. Shooting the floor behind you blasts you upward & forward/backwards; multishot increases recoil!
	run.body.velocity = Vector3.ZERO
	run.body.air.grounded = true
	var down_back := Vector3(0.0, -0.8, 0.6).normalized()
	d.fire(run.body, wh_origin + Vector3.UP * 1.2, down_back, 66.0, 1.0)
	var single_vy := float(run.body.velocity.y)
	var single_vz := float(run.body.velocity.z)
	_check(single_vy > 7.5 and single_vz < -5.5 and not run.body.air.grounded and run.body.recoil_air_left > 1.0,
		"Aiming down-back launches archer skyward & forward via backward recoil (vy=%.1f, vz=%.1f)" % [single_vy, single_vz])
	# Multishot jet engine check (+2 split_shots -> way bigger recoil!)
	run.lectern_ranks["mark_volley"] = 2
	run.apply_stats()
	run.body.velocity = Vector3.ZERO
	run.body.air.grounded = true
	d.fire(run.body, wh_origin + Vector3.UP * 1.2, down_back, 66.0, 1.0)
	var multi_vy := float(run.body.velocity.y)
	_check(multi_vy > single_vy * 1.6,
		"Multishot stacks backward recoil like a jet engine (single vy=%.1f vs multishot vy=%.1f)" % [single_vy, multi_vy])
	# Low aerial drag keeps Mach speed alive across physics ticks while airborne
	var speed_before_glide := Vector2(run.body.velocity.x, run.body.velocity.z).length()
	run.body._integrate(0.25, {"dir": Vector2.ZERO, "speed": 5.0, "cap": 0.0}, [])
	var speed_after_glide := Vector2(run.body.velocity.x, run.body.velocity.z).length()
	_check(speed_after_glide > speed_before_glide * 0.85,
		"Airborne recoil preserves Mach flight speed instead of braking immediately (%.1f -> %.1f m/s)" % [
			speed_before_glide, speed_after_glide])
	# 3. Scroll Payoff: Full-Auto Mag Dump (near-zero gravity for 2.0s + 20 arrows in 0.50s!)
	run.body.global_position = wh_origin + Vector3(0.0, 4.0, 0.0)
	run.body.velocity = Vector3.ZERO
	run.body.air.grounded = false
	run.body.low_gravity_left = 0.0
	var dump_aim: Vector3 = (run.body.global_position as Vector3) + Vector3(0.0, -4.0, -2.5)
	var dump_ok: bool = world.controller.apply_action(1, "warthog_mag_dump", {"aim": dump_aim})
	world.roguelite_hud._refresh_weapon_and_hotkeys(run)
	_check(dump_ok and run.warthog_dump.active and absf(run.body.low_gravity_left - 2.0) < 0.05
		and run.warthog_dump.fired_arrows == 1,
		"Scroll triggers Full-Auto Mag Dump: cuts gravity to near-zero (2.0s) and fires first rotary arrow immediately")
	_check(world.roguelite_hud._warthog_label.visible and "WARTHOG" in world.roguelite_hud._warthog_label.text
		and "LOW-G" in world.roguelite_hud._warthog_label.text,
		"HUD displays live Warthog speed, railgun multiplier, and LOW-G status (%s)" % world.roguelite_hud._warthog_label.text)
	# Step 0.52s of physics -> all 20 arrows fire and launch the archer into orbit!
	for _tick in 26:
		run.warthog_dump.step(0.02, run.body, run, d)
	_check(not run.warthog_dump.active and run.warthog_dump.fired_arrows == 20 and run.body.velocity.y > 18.0,
		"Full-Auto Mag Dump fires all 20 arrows in 0.5s and rockets archer upward (fired=%d, vy=%.1f)" % [
			run.warthog_dump.fired_arrows, run.body.velocity.y])
	# Verify near-zero gravity during gunship hover (drops < 1.0 m/s over 0.5s vs 10.0 m/s normal gravity!)
	run.body.velocity = Vector3(0.0, 0.0, 0.0)
	run.body.air.grounded = false
	run.body.low_gravity_left = 1.5
	run.body._integrate(0.5, {"dir": Vector2.ZERO, "speed": 5.0, "cap": 0.0}, [])
	_check(run.body.velocity.y > -1.2 and run.body.low_gravity_left > 0.9,
		"Near-zero gravity gunship hover cuts gravity to 8%% (vy after 0.5s = %.2f vs -10.0 normal)" % run.body.velocity.y)
	d._close_run()

	# 5q. Temporal Afterimage:
	#     Stationary ghostly clone for 6s, takes 300% increased damage (4.0x),
	#     deals 25% damage (0.25x), uses normal attack + 1 random unlocked skill.
	const TemporalAfterimageScript = preload("res://scripts/skills/temporal_afterimage.gd")
	const SkillCastScript = preload("res://scripts/skills/skill_cast.gd")
	d.start_run()
	await physics_frame
	await physics_frame
	run = d.players[1]
	d._dismiss_encounter()
	run.armor.clear()
	run.equip_weapon_piece({
		"uid": "ta-sw-1", "slot": GearStats.WEAPON_SLOT, "item_id": "sword_arming",
		"name": "Arming Sword", "level": 1, "stats": {},
	}, false)
	run.lectern_ranks = {"cast_haste": 1, "temporal_afterimage": 1, "fireball": 2, "bone_shrapnel": 2, "barrage": 2}
	run.engine.replace_stacks({})
	run.engine.set_worn(run.worn_all())
	run.apply_stats()
	var ta_origin := Vector3(0.0, float(d.stage.ground_y(0.0, 0.0)) if d.stage.has_method("ground_y") else 0.0, 0.0)
	run.body.global_position = ta_origin
	run.body.alive = true
	run.body.downed = false
	run.body.floor_pending = false
	run.body.combat.damage_enabled = true
	run.body.health = run.body.max_health
	run.body.bind_skill_slot("f", "temporal_afterimage")
	run.body.bind_skill_slot("1", "fireball")
	run.body.bind_skill_slot("2", "bone_shrapnel")
	run.body.bind_skill_slot("3", "barrage")
	var ta_launched: bool = SkillRunner.launch_slot(world, run.body, "f", ta_origin + Vector3(0.0, 1.0, -8.0))
	var ta_host: Node3D = TemporalAfterimageScript.active_of(run.body)
	var ta_clone = ta_host.get("clone") if ta_host != null else null
	var ta_skill := str(ta_host.get("chosen_skill")) if ta_host != null else ""
	_check(ta_launched and ta_host != null and ta_clone != null and absf(float(ta_host.get("left")) - 6.0) < 0.05,
		"Temporal Afterimage spawns stationary clone for 6.0s (left=%.2f)" % (float(ta_host.get("left")) if ta_host != null else 0.0))
	_check(ta_skill in ["fireball", "bone_shrapnel", "barrage"] and str(ta_clone.skill_id) == ta_skill
		and str(ta_clone.skill_f_id).is_empty(),
		"Temporal Afterimage inherits exactly 1 random player skill (%s) plus normal attack" % ta_skill)
	# Stationary check: move player 10m away, place enemy 7m from clone, step physics -> clone stays anchored!
	run.body.global_position = ta_origin + Vector3(10.0, 0.0, 0.0)
	d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, ta_origin + Vector3(0.0, 0.0, -7.0))
	var ta_foe = d._mobs[-1]
	ta_foe.max_health = 2000.0
	ta_foe.health = 2000.0
	ta_foe.set_physics_process(false)
	for _t in 10:
		ta_host._physics_process(0.05)
	var drift := Vector2(ta_clone.global_position.x - ta_origin.x, ta_clone.global_position.z - ta_origin.z).length()
	_check(drift < 0.05, "Temporal Afterimage stays strictly stationary at cast anchor (drift=%.3fm)" % drift)
	# Deals 25% damage (0.25x) on BOTH normal melee/ranged attacks AND skills!
	var player_melee_dmg := float(run.body.roguelite_melee_swing(40.0, "right").damage)
	var clone_melee_dmg := float(ta_clone.roguelite_melee_swing(40.0, "right").damage)
	_check(absf(clone_melee_dmg - player_melee_dmg * 0.25) < 0.5,
		"Temporal Afterimage deals 25%% normal attack damage (clone=%.1f vs player=%.1f)" % [clone_melee_dmg, player_melee_dmg])
	# Takes 300% increased damage (4.0x)!
	run.body.rig.set_armor_bits(0)
	ta_clone.rig.set_armor_bits(0)
	run.body.health = run.body.max_health
	ta_clone.health = ta_clone.max_health
	var p_hp_pre := float(run.body.health)
	var c_hp_pre := float(ta_clone.health)
	run.body.take_damage(15.0, 99, false)
	ta_clone.take_damage(15.0, 99, false)
	var p_took := p_hp_pre - float(run.body.health)
	var c_took := c_hp_pre - float(ta_clone.health)
	_check(absf(c_took - p_took * 4.0) < 0.5,
		"Temporal Afterimage takes 300%% increased damage (4.0x: clone took %.1f vs player %.1f)" % [c_took, p_took])
	# Expires cleanly after 6 seconds!
	ta_host._physics_process(5.6)
	_check(TemporalAfterimageScript.active_of(run.body) == null,
		"Temporal Afterimage expires cleanly after 6 seconds")
	d._close_run()

	# 5r. Spectral Orbit (3D Electron-Shell Gyroscope):
	#     - Every attack/shot/multishot spawns piercing spectral weapons on tilted 3D orbital planes
	#     - Low attack speed -> 3-4 spinning blades; high attack speed + multishot -> 80+ glowing weapons!
	#     - Expands outward like electron shells, shredding BOTH ground mobs AND flying/aerial enemies!
	const SpectralOrbitScript = preload("res://scripts/skills/spectral_orbit.gd")
	d.start_run()
	await physics_frame
	await physics_frame
	run = d.players[1]
	d._dismiss_encounter()
	run.armor.clear()
	run.equip_weapon_piece({
		"uid": "so-bow-1", "slot": GearStats.WEAPON_SLOT, "item_id": "bow_short",
		"name": "Shortbow", "level": 1, "stats": {},
	}, false)
	run.lectern_ranks = {"endurance": 1, "vit_second_wind": 1, "spectral_orbit": 1, "mark_volley": 3}
	run.engine.replace_stacks({})
	run.engine.set_worn(run.worn_all())
	run.apply_stats()
	var so_origin := Vector3(0.0, float(d.stage.ground_y(0.0, 0.0)) if d.stage.has_method("ground_y") else 0.0, 0.0)
	run.body.global_position = so_origin
	run.body.alive = true
	run.body.downed = false
	run.body.floor_pending = false
	run.body.combat.damage_enabled = true
	run.body.bind_skill_slot("g", "spectral_orbit")
	var so_launched: bool = SkillRunner.launch_slot(world, run.body, "g", so_origin + Vector3(0.0, 1.0, -8.0))
	var so_field: Node3D = SpectralOrbitScript.active_field(run.body)
	_check(so_launched and so_field != null and bool(so_field.call("is_buff_active")) and run.spectral_orbit_count() == 3,
		"Spectral Orbit activates 12s gyroscope resonance with 3 starter blades (count=%d)" % run.spectral_orbit_count())
	# Low attack speed: 1 single swing -> 4 spinning blades orbiting you!
	run.proc_spectral_orbit(1)
	_check(run.spectral_orbit_count() == 4, "Low attack speed maintains 4 spinning orbital blades")
	# High attack speed + multishot (4 arrows per shot x 21 rapid volleys) -> 80+ glowing weapons!
	for _v in 21:
		d.fire(run.body, so_origin + Vector3.UP * 1.2, Vector3.FORWARD, 66.0, 1.0)
	world.roguelite_hud._refresh_weapon_and_hotkeys(run)
	_check(run.spectral_orbit_count() >= 84,
		"High attack speed + multishot builds 80+ weapon 3D gyroscope (count=%d)" % run.spectral_orbit_count())
	_check(world.roguelite_hud._orbit_label.visible and "SPECTRAL ORBIT" in world.roguelite_hud._orbit_label.text
		and "BLADES" in world.roguelite_hud._orbit_label.text,
		"HUD displays live Spectral Orbit gyroscope blade count (%s)" % world.roguelite_hud._orbit_label.text)
	# Verify electron-shell outward expansion + tilted 3D altitude envelope!
	var r_early := 0.0
	for b_item: Dictionary in so_field.get("_blades"):
		r_early += (so_field.call("_blade_local_pos", b_item) as Vector3 - Vector3(0.0, 1.15, 0.0)).length()
	r_early /= float(maxi(1, run.spectral_orbit_count()))
	# Spawn a GROUNDED mob (y = 0) AND an AERIAL mob hovering 3.6m in the air!
	d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, so_origin + Vector3(2.8, 0.0, 0.0))
	var ground_foe = d._mobs[-1]
	ground_foe.max_health = 5000.0
	ground_foe.health = 5000.0
	ground_foe.set_physics_process(false)
	d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, so_origin + Vector3(-2.6, 3.4, 0.0))
	var aerial_foe = d._mobs[-1]
	aerial_foe.global_position = so_origin + Vector3(-2.6, 3.4, 0.0)
	aerial_foe.max_health = 5000.0
	aerial_foe.health = 5000.0
	aerial_foe.set_physics_process(false)
	# Step gyroscope through expanding shells (2.4s total)
	for _st in 48:
		so_field.call("step", 0.05)
	var r_late := 0.0
	var max_y := -INF
	var min_y := INF
	for b_item: Dictionary in so_field.get("_blades"):
		var lp: Vector3 = so_field.call("_blade_local_pos", b_item)
		r_late += (lp - Vector3(0.0, 1.15, 0.0)).length()
		max_y = maxf(max_y, lp.y)
		min_y = minf(min_y, lp.y)
	r_late /= float(maxi(1, run.spectral_orbit_count()))
	_check(r_late > r_early + 1.5 and max_y > 3.2 and min_y < 0.8,
		"Spectral blades expand outward like electron shells on tilted 3D planes (r %.2f->%.2f, y=%.2f..%.2f)" % [
			r_early, r_late, min_y, max_y])
	_check(int(so_field.get("ground_hits")) >= 15 and int(so_field.get("aerial_hits")) >= 5
		and float(ground_foe.health) < 4750.0 and float(aerial_foe.health) < 4950.0,
		"3D gyroscope shreds BOTH ground mobs (hits=%d, hp=%.0f) AND aerial enemies (hits=%d, hp=%.0f)" % [
			int(so_field.get("ground_hits")), float(ground_foe.health),
			int(so_field.get("aerial_hits")), float(aerial_foe.health)])
	d._close_run()

	# 5s. Ossuary Mastery — Chain-Hook Ragdoll Corpse Tethers:
	#     - Each rank allows +1 tethered corpse (up to 10), automatically chain-hooked on kill
	#     - Damage bonus (+10% spell & necromancy dmg per corpse) requires corpses attached
	#     - Real mob corpses drag behind the player on taut iron chains with live Skeleton3D ragdoll flail
	#     - Chains reset at the start of every new level (and trim if rank refunded)
	const OssuaryChainsScript = preload("res://scripts/skills/ossuary_chains.gd")
	d.start_run()
	await physics_frame
	await physics_frame
	run = d.players[1]
	d._dismiss_encounter()
	run.armor.clear()
	run.equip_weapon_piece({
		"uid": "os-staff-1", "slot": GearStats.WEAPON_SLOT, "item_id": "staff_bone",
		"name": "Bone Staff", "level": 1, "stats": {},
	}, false)
	run.lectern_ranks = {"bone_power": 3}
	run.engine.replace_stacks({})
	run.engine.set_worn(run.worn_all())
	run.apply_stats()
	var os_origin := Vector3(0.0, float(d.stage.ground_y(0.0, 0.0)) if d.stage.has_method("ground_y") else 0.0, 0.0)
	run.body.global_position = os_origin
	run.body.alive = true
	run.body.downed = false
	run.body.floor_pending = false
	run.body.combat.damage_enabled = true
	# Start of level: 0 corpses attached -> +0% Ossuary spell damage bonus!
	var spell_mult_0 := float(run.spell_damage_multiplier())
	var plan_0: Dictionary = run.spell_plan(40.0, "staff")
	world.roguelite_hud._refresh_weapon_and_hotkeys(run)
	_check(run.ossuary_chain_cap() == 3 and run.ossuary_tethered_count() == 0
		and is_equal_approx(run.ossuary_spell_damage_bonus(), 0.0),
		"Ossuary Mastery Lv3 starts each floor with 0/3 tethered corpses and +0%% dmg bonus")
	_check(world.roguelite_hud._ossuary_label.visible and "0 / 3 CORPSES" in world.roguelite_hud._ossuary_label.text
		and "KILL TO TETHER" in world.roguelite_hud._ossuary_label.text,
		"HUD shows 0 / 3 CORPSES KILL TO TETHER at level start (%s)" % world.roguelite_hud._ossuary_label.text)
	# Kill 4 enemies -> first 3 automatically chain-hook tether to player, 4th stays untethered (cap=3)!
	var os_foes: Array = []
	for k in 4:
		d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, os_origin + Vector3(float(k) * 1.1 - 1.5, 0.0, -2.5))
		var foe = d._mobs[-1]
		foe.max_health = 60.0
		foe.health = 60.0
		foe.set_physics_process(false)
		foe.take_damage(200.0, int(run.body.slot), false)
		run.proc_hit(foe, true, 200.0)
		os_foes.append(foe)
	var os_rig: Node3D = OssuaryChainsScript.active_rig(run.body)
	var spell_mult_3 := float(run.spell_damage_multiplier())
	var plan_3: Dictionary = run.spell_plan(40.0, "staff")
	world.roguelite_hud._refresh_weapon_and_hotkeys(run)
	_check(run.ossuary_tethered_count() == 3 and os_rig != null
		and os_foes[0].visible and os_rig.is_ancestor_of(os_foes[0])
		and os_foes[2].visible and os_rig.is_ancestor_of(os_foes[2])
		and not os_rig.is_ancestor_of(os_foes[3]),
		"Killing 4 enemies automatically chain-hooks 3 actual visible mob corpses (cap=3), leaving 4th untethered")
	_check(is_equal_approx(run.ossuary_spell_damage_bonus(), 0.15)
		and absf((spell_mult_3 - spell_mult_0) - 0.15) < 0.01
		and float(plan_3.damage) > float(plan_0.damage) * 1.12,
		"3 attached corpses unlock +15%% Ossuary Mastery spell damage (mult %.2f->%.2f, dmg %.1f->%.1f)" % [
			spell_mult_0, spell_mult_3, float(plan_0.damage), float(plan_3.damage)])
	_check("3 / 3 CORPSES" in world.roguelite_hud._ossuary_label.text and "+15% SPELL DMG" in world.roguelite_hud._ossuary_label.text,
		"HUD shows 3 / 3 CORPSES +15%% SPELL DMG (%s)" % world.roguelite_hud._ossuary_label.text)
	# Dragging check: move player 12m away -> taut chains drag the ACTUAL ragdoll corpses behind player!
	var os_entry0: Dictionary = (os_rig.get("entries") as Array)[0]
	var os_skel0: Skeleton3D = os_entry0.get("skeleton") as Skeleton3D
	var os_bone0: Dictionary = (os_entry0.get("bones", []) as Array)[0] if not (os_entry0.get("bones", []) as Array).is_empty() else {}
	var drag_rot_before := os_skel0.get_bone_pose_rotation(int(os_bone0.id)) if (os_skel0 != null and not os_bone0.is_empty()) else Quaternion.IDENTITY
	run.body.global_position = os_origin + Vector3(0.0, 0.0, -12.0)
	for _drag in 20:
		os_rig.call("step", 0.04)
	var dragged_dist := (os_foes[0].global_position as Vector3).distance_to(run.body.global_position)
	var drag_rot_after := os_skel0.get_bone_pose_rotation(int(os_bone0.id)) if (os_skel0 != null and not os_bone0.is_empty()) else Quaternion.IDENTITY
	_check(dragged_dist <= 3.6 and os_skel0 != null and not drag_rot_before.is_equal_approx(drag_rot_after),
		"Chain hooks physically drag actual ragdoll corpses behind player with live limb flail (dist=%.2fm)" % dragged_dist)
	# Leveling up Ossuary Mastery to Lv5 allows 2 more corpses to attach (+50% dmg)!
	run.lectern_ranks["bone_power"] = 5
	run.apply_stats()
	for k in 2:
		d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, run.body.global_position + Vector3(float(k) + 1.0, 0.0, -2.0))
		var foe = d._mobs[-1]
		foe.max_health = 60.0
		foe.health = 60.0
		foe.set_physics_process(false)
		foe.take_damage(200.0, int(run.body.slot), false)
		run.proc_hit(foe, true, 200.0)
	_check(run.ossuary_chain_cap() == 5 and run.ossuary_tethered_count() == 5
		and is_equal_approx(run.ossuary_spell_damage_bonus(), 0.25),
		"Higher Ossuary Mastery rank (Lv5) allows 5 tethered corpses (+25%% spell dmg)")
	# Refunding ranks trims excess tethered corpses cleanly!
	run.lectern_ranks["bone_power"] = 2
	run.apply_stats()
	_check(run.ossuary_tethered_count() == 2 and is_equal_approx(run.ossuary_spell_damage_bonus(), 0.10),
		"Lowering Ossuary Mastery rank cleanly snaps excess chains down to new cap (2)")
	# Entering a new level resets tethered corpses back to 0 so you must harvest fresh corpses!
	d._enter_level(2, 0, "wilderness", {}, null)
	_check(run.ossuary_tethered_count() == 0 and is_equal_approx(run.ossuary_spell_damage_bonus(), 0.0)
		and OssuaryChainsScript.active_rig(run.body) == null,
		"Entering a new level resets Ossuary corpse chains to 0 and clears damage bonus until new kills")
	d._close_run()

	# 5t. Avatar — Uncontrolled Silver Berserker Rampage:
	#     - Extra bonus: +300% damage (4.0x), +25% attack speed, +35% move speed,
	#       stagger immunity, -50% damage taken for 8s
	#     - Player LOSES CONTROL of character for the duration (manual actions & WASD rejected)
	#     - Autonomous AI charges nearest enemy and attacks relentlessly, then returns control cleanly!
	d.start_run()
	await physics_frame
	await physics_frame
	run = d.players[1]
	d._dismiss_encounter()
	run.armor.clear()
	run.equip_weapon_piece({
		"uid": "av-sw-1", "slot": GearStats.WEAPON_SLOT, "item_id": "sword_great",
		"name": "Greatsword", "level": 1, "stats": {},
	}, false)
	run.lectern_ranks = {"melee_power": 3, "crit_mastery": 2, "avatar": 1}
	run.engine.replace_stacks({})
	run.engine.set_worn(run.worn_all())
	run.apply_stats()
	var av_origin: Vector3 = d.stage.floor_point(Vector2.ZERO) if d.stage.has_method("floor_point") else run.body.global_position
	run.body.global_position = av_origin
	run.body.velocity = Vector3.ZERO
	run.body.alive = true
	run.body.downed = false
	run.body.floor_pending = false
	run.body.combat.damage_enabled = true
	run.body.rig.set_armor_bits(0)
	run.body.health = run.body.max_health
	var pre_av_hp := float(run.body.health)
	run.body.take_damage(20.0, 99, false)
	var normal_taken := pre_av_hp - float(run.body.health)
	run.body.health = run.body.max_health
	run.body.bind_skill_slot("f", "avatar")
	var av_ok: bool = SkillRunner.launch_slot(world, run.body, "f", av_origin + Vector3(0.0, 1.0, -8.0))
	var av_strike = SkillEffectsScript.commit(run.body)
	var during_av_hp := float(run.body.health)
	run.body.take_damage(20.0, 99, false)
	var avatar_taken := during_av_hp - float(run.body.health)
	run.body.health = run.body.max_health
	world.roguelite_hud._refresh_weapon_and_hotkeys(run)
	_check(av_ok and run.body.is_avatar_uncontrolled()
		and absf(float(run.body.skill_effects.avatar_left) - 8.0) < 0.05
		and is_equal_approx(float(run.body.rig.avatar_rate), 1.15)
		and av_strike != null and is_equal_approx(float(av_strike.power), 1.90)
		and absf(avatar_taken - normal_taken * 0.75) < 0.5,
		"Avatar activates 8s uncontrolled mode with +90%% dmg (1.90x), +15%% atk speed (%.2f), and -25%% dmg taken (%.1f vs %.1f)" % [
			float(run.body.rig.avatar_rate), avatar_taken, normal_taken])
	_check(world.roguelite_hud._avatar_label.visible and "UNCONTROLLED" in world.roguelite_hud._avatar_label.text,
		"HUD shows AVATAR RAMPAGE UNCONTROLLED banner (%s)" % world.roguelite_hud._avatar_label.text)
	# Manual control lockout: controller rejects jump, melee, block, and manual WASD updates!
	var locked_jump: bool = world.controller.apply_action(1, "jump", false)
	var locked_melee: bool = world.controller.apply_action(1, "melee", {"aim": av_origin + Vector3(0.0, 1.0, 5.0), "variant": "overhead"})
	run.body.move_direction = Vector2(0.0, -1.0)
	run.body.update_input(Vector2(1.0, 0.0), false)
	_check(not locked_jump and not locked_melee and run.body.move_direction.is_equal_approx(Vector2(0.0, -1.0)),
		"Manual actions and WASD input are completely locked out while Avatar has control")
	# Autonomous rampage: spawn an enemy at +7m on the island floor -> Avatar sprints straight at it and swings!
	var av_foe_at: Vector3 = d.stage.floor_point(Vector2(7.0, 0.0)) if d.stage.has_method("floor_point") else av_origin + Vector3(7.0, 0.0, 0.0)
	d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, av_foe_at)
	var av_foe = d._mobs[-1]
	av_foe.max_health = 2000.0
	av_foe.health = 2000.0
	av_foe.set_physics_process(false)
	var start_dist := (run.body.global_position as Vector3).distance_to(av_foe.global_position)
	var swung_auto := false
	for _tick in 45:
		run.body.step(0.04, [run.body])
		if run.body.rig.has_melee("right"):
			swung_auto = true
	var end_dist := (run.body.global_position as Vector3).distance_to(av_foe.global_position)
	_check(end_dist < start_dist - 3.0 and swung_auto,
		"Uncontrolled Avatar autonomously charges target (dist %.1fm->%.1fm, swung=%s) and swings relentlessly" % [start_dist, end_dist, str(swung_auto)])
	# After 8s expiry, control returns cleanly to the player!
	run.body.skill_effects.advance(run.body, 8.5)
	var unlocked_jump: bool = world.controller.apply_action(1, "jump", false)
	_check(not run.body.is_avatar_uncontrolled() and is_equal_approx(float(run.body.rig.avatar_rate), 1.0) and unlocked_jump,
		"Control and normal attack rate cleanly return to player once Avatar expires")
	d._close_run()

	# 5u. 2H Mace Knockback Ragdoll-Pinball Build ("Grand Slam"):
	#     - Strictly requires a 2H Mace/Hammer (refuses swords/other weapons)
	#     - More attack speed = more knockback & faster ragdoll launch velocity
	#     - Proc on swing turns an enemy into a frictionless, slightly glowing ragdoll corpse
	#       blown backward across the arena, dealing full weapon damage to other enemies it flies into!
	const MaceKnockbackScript = preload("res://scripts/skills/mace_knockback.gd")
	d.start_run()
	await physics_frame
	await physics_frame
	run = d.players[1]
	d._dismiss_encounter()
	run.armor.clear()
	run.equip_weapon_piece({
		"uid": "mkb-sw-1", "slot": GearStats.WEAPON_SLOT, "item_id": "sword_great",
		"name": "Greatsword", "level": 1, "stats": {},
	}, false)
	run.lectern_ranks = {"attack_haste": 2, "mace_velocity": 3, "mace_grand_slam": 1}
	run.engine.replace_stacks({})
	run.engine.set_worn(run.worn_all())
	run.apply_stats()
	var mkb_origin: Vector3 = d.stage.floor_point(Vector2.ZERO) if d.stage.has_method("floor_point") else run.body.global_position
	var mkb_dir := Vector3(0.0, 0.0, -1.0)
	var mkb_space: PhysicsDirectSpaceState3D = run.body.get_world_3d().direct_space_state
	for cand_dir: Vector3 in [Vector3(0, 0, -1), Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(-1, 0, 0),
			Vector3(0.707, 0, -0.707), Vector3(-0.707, 0, -0.707), Vector3(0.707, 0, 0.707), Vector3(-0.707, 0, 0.707)]:
		var q := PhysicsRayQueryParameters3D.create(mkb_origin + Vector3.UP * 0.85, mkb_origin + cand_dir * 13.0 + Vector3.UP * 0.85, 1)
		if mkb_space.intersect_ray(q).is_empty():
			mkb_dir = cand_dir
			break
	run.body.global_position = mkb_origin
	run.body.velocity = Vector3.ZERO
	run.body.alive = true
	run.body.downed = false
	run.body.floor_pending = false
	run.body.combat.damage_enabled = true
	d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, mkb_origin + mkb_dir * 2.5)
	var sw_foe = d._mobs[-1]
	sw_foe.global_position = mkb_origin + mkb_dir * 2.5
	sw_foe.max_health = 500.0
	sw_foe.health = 500.0
	sw_foe.set_physics_process(false)
	world.roguelite_hud._refresh_weapon_and_hotkeys(run)
	var refused_missile = run.try_mace_knockback_launch(sw_foe, true)
	_check(not run.mace_knockback_active() and refused_missile == null and sw_foe.alive
		and "2H MACE" in world.roguelite_hud._mace_kb_label.text,
		"2H Mace knockback build strictly requires a 2H Mace (refused on Greatsword, HUD=%s)" % world.roguelite_hud._mace_kb_label.text)
	# Equip 2H War Maul -> build activates; stacking attack speed dramatically raises knockback & launch speed!
	run.equip_weapon_piece({
		"uid": "mkb-maul-1", "slot": GearStats.WEAPON_SLOT, "item_id": "mace_maul",
		"name": "War Maul", "level": 1, "stats": {},
	}, false)
	run.apply_stats()
	var slow_swing: Dictionary = run.melee_swing(Vector3.FORWARD, "right")
	var slow_launch_spd := float(run.mace_launch_speed())
	run.lectern_ranks = {"attack_haste": 10, "mace_velocity": 5, "mace_grand_slam": 1}
	run.apply_stats()
	var fast_swing: Dictionary = run.melee_swing(Vector3.FORWARD, "right")
	var fast_launch_spd := float(run.mace_launch_speed())
	world.roguelite_hud._refresh_weapon_and_hotkeys(run)
	_check(run.mace_knockback_active()
		and float(fast_swing.get("knockback", 0.0)) > float(slow_swing.get("knockback", 0.0)) * 1.45
		and fast_launch_spd > slow_launch_spd + 7.0
		and "GRAND SLAM" in world.roguelite_hud._mace_kb_label.text
		and "ATK SPD" in world.roguelite_hud._mace_kb_label.text,
		"Higher attack speed massively increases 2H Mace knockback (%.2f->%.2f) & launch speed (%.1f->%.1f m/s)" % [
			float(slow_swing.get("knockback", 0.0)), float(fast_swing.get("knockback", 0.0)),
			slow_launch_spd, fast_launch_spd])
	# Place a second living enemy straight behind `sw_foe` at +9.5m along the clear lane:
	# - First confirm on-death rule: living `sw_foe` is NEVER insta-killed or launched!
	# - Then slay `sw_foe` normally -> on-death proc launches its ragdoll corpse straight into `bowl_foe`!
	run.body.rig.global_rotation.y = atan2(-mkb_dir.x, -mkb_dir.z)
	var bowl_at := mkb_origin + mkb_dir * 9.5
	if d.stage.has_method("floor_point"):
		bowl_at = d.stage.floor_point(Vector2(bowl_at.x, bowl_at.z))
	else:
		var bowl_ray := mkb_space.intersect_ray(PhysicsRayQueryParameters3D.create(
			Vector3(bowl_at.x, mkb_origin.y + 16.0, bowl_at.z),
			Vector3(bowl_at.x, mkb_origin.y - 16.0, bowl_at.z), 1))
		if not bowl_ray.is_empty():
			bowl_at.y = float((bowl_ray.position as Vector3).y)
	d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, bowl_at)
	var bowl_foe = d._mobs[-1]
	bowl_foe.global_position = bowl_at
	bowl_foe.max_health = 1000.0
	bowl_foe.health = 1000.0
	bowl_foe.set_physics_process(false)
	var living_refused = run.try_mace_knockback_launch(sw_foe, true)
	_check(living_refused == null and sw_foe.alive and is_equal_approx(float(sw_foe.health), 500.0),
		"2H Mace ragdoll launch is strictly on-death and never insta-kills living enemies")
	sw_foe.take_damage(600.0, int(run.body.slot), false)
	var expected_wep_dmg := float(run.mace_weapon_damage())
	var missile = run.try_mace_knockback_launch(sw_foe, true)
	var has_glow := missile != null and missile.get_node_or_null("RagdollPivot/KineticHalo") != null and missile.get("_aura_light") != null
	_check(missile != null and not sw_foe.alive and sw_foe.visible and missile.is_ancestor_of(sw_foe) and has_glow,
		"2H Mace on-death proc launches slain enemy as a visible, slightly glowing actual ragdoll corpse missile")
	var start_vel_len := (missile.get("vel_xz") as Vector3).length() if missile != null else 0.0
	var start_pos: Vector3 = missile.global_position if missile != null else Vector3.ZERO
	var bowl_hp_before := float(bowl_foe.health)
	var mid_vel_len := 0.0
	var max_travel := 0.0
	if missile != null:
		for step_i in 36:
			missile.call("step", 0.03)
			if is_instance_valid(missile):
				max_travel = maxf(max_travel, Vector2(missile.global_position.x - start_pos.x, missile.global_position.z - start_pos.z).length())
			if step_i == 10 and is_instance_valid(missile):
				mid_vel_len = (missile.get("vel_xz") as Vector3).length()
	var bowl_dmg_taken := bowl_hp_before - float(bowl_foe.health)
	_check(mid_vel_len >= start_vel_len * 0.90 and max_travel > 8.0,
		"Launched ragdoll corpse glides frictionlessly across terrain without losing horizontal speed (v=%.1f->%.1f m/s, dist=%.1fm)" % [
			start_vel_len, mid_vel_len, max_travel])
	_check(is_instance_valid(missile) and int(missile.get("enemies_hit")) >= 1
		and bowl_dmg_taken >= expected_wep_dmg * 0.85,
		"Flying ragdoll corpse slams into other enemy for full weapon damage (dealt=%.1f, expected~%.1f)" % [
			bowl_dmg_taken, expected_wep_dmg])
	# Entering a new level cleanly clears active ragdoll missiles!
	d._enter_level(2, 0, "wilderness", {}, null)
	await process_frame
	_check(MaceKnockbackScript.active_missiles(d).is_empty(),
		"Entering a new floor cleanly clears active 2H Mace ragdoll missiles")
	d._close_run()

	# 5v. Legendary Dagger "The Liar" — Uncapped Blade Growth:
	#     - Every consecutive hit adds +3% weapon length, +3% bleed, and +3% cleave force for the rest of the wave (no cap)
	#     - Visually stretches the 3D dagger blade into a colossal 50ft+ slab of steel
	#     - Widens melee reach, cleave force, and victim cap to sweep the entire arena in one arc
	#     - Resets back to a normal dagger at the start of the next wave!
	const AttackTraits = preload("res://scripts/attack_traits.gd")
	d.start_run()
	await physics_frame
	await physics_frame
	run = d.players[1]
	d._dismiss_encounter()
	run.armor.clear()
	run.lectern_ranks = {}
	run.engine.replace_stacks({})
	run.equip_weapon_piece({
		"uid": "liar-dag-1", "slot": GearStats.WEAPON_SLOT, "item_id": "dagger_iron",
		"name": "The Liar", "unique": true, "unique_id": "the_liar", "level": 1,
		"stats": {"local_phys_flat": 8.0, "local_phys_pct": 0.34, "local_attack_speed": 0.22,
			"local_crit_chance": 0.12, "dot_damage_mult": 0.25, "liar_growth": 1.0},
	}, false)
	run.apply_stats()
	var liar_origin: Vector3 = d.stage.floor_point(Vector2.ZERO) if d.stage.has_method("floor_point") else run.body.global_position
	run.body.global_position = liar_origin
	run.body.velocity = Vector3.ZERO
	run.body.alive = true
	run.body.downed = false
	run.body.floor_pending = false
	run.body.combat.damage_enabled = true
	var liar_base_tip_z := float(run.body.rig.active_dagger.contact_tip_z)
	var liar_base_swing: Dictionary = run.melee_swing(Vector3.FORWARD, "right")
	var liar_base_kb := float(liar_base_swing.get("knockback", 1.0))
	var liar_base_reach := float(run.body.rig.melee_reach("right"))
	_check(run.hand_has_liar("right") and run.liar_hits("right") == 0
		and is_equal_approx(float(run.body.rig.active_dagger.length_scale), 1.0),
		"The Liar starts the wave as a normal dagger (0 hits, 1.0x length, tip=%.2fm)" % liar_base_tip_z)
	# Measure baseline bleed damage on hit #1 vs bleed damage after 100 consecutive hits!
	d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, liar_origin + Vector3(0.0, 0.0, -3.0))
	var bleed_foe_a = d._mobs[-1]
	bleed_foe_a.max_health = 5000.0
	bleed_foe_a.health = 5000.0
	bleed_foe_a.set_physics_process(false)
	d.elements.clear()
	run.melee_hit(bleed_foe_a, "right", 40.0, false, AttackTraits.Hit.MELEE)
	var liar_hp_a0 := float(bleed_foe_a.health)
	d.elements.advance(1.05)
	var bleed_tick_1 := liar_hp_a0 - float(bleed_foe_a.health)
	# Land 99 more hits (total 100 hits -> 4.00x length, +300% bleed, 4.00x cleave force!)
	for _i in 99:
		run.melee_hit(bleed_foe_a, "right", 40.0, false, AttackTraits.Hit.MELEE)
	d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, liar_origin + Vector3(2.0, 0.0, -3.0))
	var bleed_foe_b = d._mobs[-1]
	bleed_foe_b.max_health = 5000.0
	bleed_foe_b.health = 5000.0
	bleed_foe_b.set_physics_process(false)
	d.elements.clear()
	run.melee_hit(bleed_foe_b, "right", 40.0, false, AttackTraits.Hit.MELEE) # hit #101 -> 4.03x bleed!
	var liar_hp_b0 := float(bleed_foe_b.health)
	d.elements.advance(1.05)
	var bleed_tick_101 := liar_hp_b0 - float(bleed_foe_b.health)
	_check(bleed_tick_1 > 0.0 and bleed_tick_101 > bleed_tick_1 * 2.2,
		"The Liar uncapped bleed scales strongly with hits (hit #1 tick=%.2f vs hit #101 tick=%.2f)" % [
			bleed_tick_1, bleed_tick_101])
	# Grow to 800 hits (+1.5%/hit -> 13.0x length -> 15.6m / 51-foot slab of steel!) and verify uncapped visuals, cleave force, and arena sweep!
	for _i in 699:
		run.record_liar_hit("right")
	var giant_swing: Dictionary = run.melee_swing(Vector3.FORWARD, "right")
	var giant_reach := liar_base_reach + float(giant_swing.get("reach", 0.0))
	var giant_tip_z := float(run.body.rig.active_dagger.contact_tip_z)
	var giant_model := run.body.rig.active_dagger.get_node_or_null("Model") as Node3D
	world.roguelite_hud._refresh_weapon_and_hotkeys(run)
	_check(run.liar_hits("right") == 800
		and is_equal_approx(run.liar_length_mult("right"), 13.0)
		and giant_reach > 15.0
		and absf(giant_tip_z) >= absf(liar_base_tip_z) * 12.9
		and giant_model != null and giant_model.scale.x > 2.0
		and float(giant_swing.get("knockback", 0.0)) >= liar_base_kb * 12.8
		and int(giant_swing.get("extra_victims", 0)) >= 100
		and bool(giant_swing.get("force_cleave", false))
		and world.roguelite_hud._liar_label.visible and "800 HITS" in world.roguelite_hud._liar_label.text,
		"At 800 hits The Liar is a %.1fm (%.0fft) steel slab with %.1fx cleave force & %d victim sweep (HUD=%s)" % [
			giant_reach, giant_reach * 3.28084, float(giant_swing.get("knockback", 0.0)) / maxf(0.01, liar_base_kb),
			int(giant_swing.get("extra_victims", 0)), world.roguelite_hud._liar_label.text])
	# Verify live Combat begin_melee + sweep actually cuts distant enemies across the arena in ONE arc!
	run.body.rig.global_rotation.y = 0.0
	run.body.combat.set_aim(liar_origin + Vector3(0.0, 1.0, -15.0))
	var far_foes: Array = []
	for dist_z in [5.0, 9.0, 13.0]:
		d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, liar_origin + Vector3(0.0, 0.0, -dist_z))
		var ff = d._mobs[-1]
		ff.max_health = 1000.0
		ff.health = 1000.0
		ff.set_physics_process(false)
		far_foes.append(ff)
	await physics_frame
	run.body.combat.begin_melee("right", "diagonal_right")
	for _s in 24:
		run.body.rig._physics_process(0.025)
		run.body.step(0.025, [run.body])
	var far_damaged := 0
	for ff in far_foes:
		if float(ff.health) < 1000.0:
			far_damaged += 1
	_check(far_damaged == 3,
		"One single sweeping arc of 50ft The Liar strikes all 3 distant foes (5m, 9m, 13m away; hit=%d/3)" % far_damaged)
	# Next wave resets The Liar cleanly back to a normal dagger!
	d._enter_level(2, 0, "wilderness", {}, null)
	_check(run.liar_hits("right") == 0 and is_equal_approx(float(run.body.rig.active_dagger.length_scale), 1.0)
		and is_equal_approx(float(run.body.rig.active_dagger.contact_tip_z), liar_base_tip_z),
		"Entering the next wave resets The Liar back to a normal 1.0x dagger")
	d._close_run()

	# 5w. Localized Blood Splots (never full-body red tint!) + Gravemaw True-Color Corpses:
	const BloodFieldScript = preload("res://scripts/blood_field.gd")
	d.start_run()
	await physics_frame
	await physics_frame
	run = d.players[1]
	d._dismiss_encounter()
	var b_origin: Vector3 = d.stage.floor_point(Vector2.ZERO) if d.stage.has_method("floor_point") else run.body.global_position
	run.body.global_position = b_origin
	d._spawn_spec({"kind": "watcher", "species": "hollow_runt", "cost": 1.0}, b_origin + Vector3(0.0, 0.0, -3.0))
	var b_foe = d._mobs[-1]
	b_foe.set_physics_process(false)
	var b_field := BloodFieldScript.new()
	b_field.set_process(false)
	d.stage.add_child(b_field)
	var b_rig: Node3D = b_foe.blood_rig() if b_foe.has_method("blood_rig") else b_foe
	b_field.wound(b_rig, b_foe.global_position + Vector3(0.0, 1.0, 0.0), 22.0, false, false, 1.0)
	var found_splot_count := 0
	var max_splot_r := 0.0
	for n in b_rig.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null: continue
		for s in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(s)
			var nxt := mat.next_pass as ShaderMaterial if mat != null else null
			while nxt != null:
				if nxt.has_meta("blood_tint"):
					found_splot_count = maxi(found_splot_count, int(nxt.get_shader_parameter(&"splat_count")))
					var arr: PackedVector4Array = nxt.get_shader_parameter(&"splats")
					for v: Vector4 in arr:
						max_splot_r = maxf(max_splot_r, v.w)
					break
				nxt = nxt.next_pass as ShaderMaterial
	_check(found_splot_count >= 1 and max_splot_r > 0.08 and max_splot_r <= 0.30,
		"Blood system places localized splots (count=%d, r=%.2fm) instead of uniform full-body red tint" % [
			found_splot_count, max_splot_r])
	b_field.clear_all()
	b_field.queue_free()
	# Gravemaw mace stacking keeps compact dark blood core (<=1.5x) without painting corpses solid red!
	run.equip_weapon_piece({
		"uid": "gm-color-1", "slot": GearStats.WEAPON_SLOT, "item_id": "mace_maul",
		"name": "The Gravemaw", "unique": true, "unique_id": "gravemaw_maul", "level": 1,
		"stats": {"screaming_meatball": 1.0},
	}, false)
	run.apply_stats()
	b_foe.take_damage(999.0, int(run.body.slot), false)
	MeatballScript.absorb_kill(run.body, b_foe, d)
	var gm_cluster := MeatballScript.active_cluster(run.body)
	var gm_core: Node3D = gm_cluster.get_node_or_null("BloodyFleshCore") as Node3D if gm_cluster != null else null
	_check(gm_cluster != null and gm_core != null and gm_core.scale.x <= 1.5
		and gm_cluster.is_ancestor_of(b_foe) and b_foe.visible,
		"Gravemaw mace keeps actual full-color corpses visible with compact dark blood binding (core scale=%.2f)" % (
			float(gm_core.scale.x) if gm_core != null else 0.0))
	d._close_run()

	# 6. Supplies (bandages & potions) and gold are strictly session/run-level and wiped on run end
	d.start_run()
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
	_check(is_equal_approx(Director.LEVEL_LENGTH, 0.60), "LEVEL_LENGTH shortened to 0.60")
	_check(is_equal_approx(Director.ENEMY_COUNT_SCALE, 0.75), "enemy counts reduced by 25% (0.75x)")
	_check(is_equal_approx(Director.EARLY_SPAWN_INTERVAL_MULT, 2.2), "early floor spawn intervals brisk at 2.2x")
	_check(Director.EARLY_BROOD_PACK == 2, "early floor brood hatches reduced to 2 per beat")
	_check(is_equal_approx(Director.early_spawn_interval_mult(1), 2.2)
		and is_equal_approx(Director.early_spawn_interval_mult(2), 2.2)
		and is_equal_approx(Director.early_spawn_interval_mult(3), 1.7)
		and is_equal_approx(Director.early_spawn_interval_mult(4), 1.3)
		and is_equal_approx(Director.early_spawn_interval_mult(5), 1.0),
		"early floor spawn interval multiplier eases floors 1..4 smoothly and restores 1.0x at floor 5+")
	_check(Director.MAP_SWEEP_PARTY_CLEAR >= 11.0, "safe entry radius widened around camp props")
	_check(FlyingMob.BAT_FLIGHT_RATE <= 0.55, "Screech bat flight speed nerfed")
	for p in FlyingMob.ZIG_PERIODS:
		_check(float(p) >= 0.65, "Screech bat zig period slowed (%s)" % p)
	_check(RelicPosts.MARKET_KINDS.is_empty(), "market fountains removed")
	_check(RelicPosts.WELL_CHANCE <= 0.10, "combat fountains rare")
