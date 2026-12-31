extends SceneTree
## Headless telemetry probe for the Path of Exile gearing, skill tree, and Act 2-5
## monster HP overhaul. Runs 100 seeded simulations across Melee, Bow, and Staff
## builds from Floor 1 to Floor 50 and prints concrete balance telemetry.
##
## Run with: godot --headless --script tools/gear_progression_probe.gd

const ItemBases = preload("res://scripts/roguelite/item_bases.gd")
const GearStats = preload("res://scripts/roguelite/gear_stats.gd")
const ArmorLoot = preload("res://scripts/roguelite/armor_loot.gd")
const LecternTree = preload("res://scripts/roguelite/lectern_tree.gd")
const ShopStock = preload("res://scripts/roguelite/shop_stock.gd")
const RunDirector = preload("res://scripts/roguelite/run_director.gd")
const RunPlayer = preload("res://scripts/roguelite/run_player.gd")
const ProcEngine = preload("res://scripts/roguelite/proc_engine.gd")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	print("=== POE GEARING & COMBAT TELEMETRY PROBE ===")
	_probe_weapon_and_hp_curve()
	_probe_rarity_mod_counts_and_junk()
	_probe_peddler_vs_chest_uniques()
	_probe_keystone_floor_distribution()
	print("=== PROBE COMPLETE ===")
	quit(0)


func _probe_weapon_and_hp_curve() -> void:
	print("\n[1] WEAPON BASE LADDER vs ACT 2-5 MONSTER HP (Base 50 HP Mob)")
	var rng := RandomNumberGenerator.new()
	rng.seed = 1337
	var floors := [1, 5, 6, 10, 11, 15, 16, 20, 21, 25, 35, 50]
	for fl: int in floors:
		var t := float(maxi(0, fl - 1))
		var loop_idx := maxi(0, (fl - 1) / 25)
		var loop_mult := pow(2.2, float(loop_idx)) if loop_idx > 0 else 1.0
		var hp_scale := (0.72 + 0.125 * t + 0.0068 * t * t) * RunDirector.act_health_mult(fl) * loop_mult
		var mob_hp := 50.0 * hp_scale
		var dmg_sums := {"melee": 0.0, "ranged": 0.0, "staff": 0.0}
		var n := 60
		for _i in n:
			for cls_w in [["melee", "sword_makeshift"], ["ranged", "bow_twig"], ["staff", "staff_makeshift"]]:
				var piece := ArmorLoot.roll_class_weapon(rng, fl, GearStats.tier_for_level(fl), cls_w[1], 0, false, 0, false)
				var phys := GearStats.weapon_phys_damage(str(piece.item_id), piece)
				dmg_sums[cls_w[0]] += float(phys.get("effective", 10.0))
		var avg_m: float = dmg_sums["melee"] / float(n)
		var avg_r: float = dmg_sums["ranged"] / float(n)
		var avg_s: float = dmg_sums["staff"] / float(n)
		print("  F%02d (Act%d, actMult=%.2fx) | MobHP=%6.0f | AvgWepEff: Melee=%4.1f  Bow=%4.1f  Staff=%4.1f | RawHits(Melee)=%.1f" % [
			fl, mini(5, 1 + (fl - 1) / 5), RunDirector.act_health_mult(fl), mob_hp, avg_m, avg_r, avg_s, mob_hp / maxf(1.0, avg_m)])


func _probe_rarity_mod_counts_and_junk() -> void:
	print("\n[2] MOD COUNTS (2/4/6), TIER UPGRADES & JUNK DILUTION (1,000 items)")
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	var junk_mods := 0
	var total_mods := 0
	var bad_counts := 0
	var t6_t5_at_ilvl25 := 0
	var mods_at_ilvl25 := 0
	for i in 1000:
		var ilvl := 1 + (i % 30)
		var piece := ArmorLoot.roll_class_weapon(rng, ilvl, GearStats.tier_for_level(ilvl), "sword_makeshift", 0, false, 0, true)
		var rar := GearStats.normalize_rarity(str(piece.get("rarity", "")))
		var mc := GearStats.mod_counts_for_rarity(rar)
		var expected := mc.x + mc.y
		var actual := GearStats.explicit_mod_count(piece)
		if actual != expected:
			bad_counts += 1
		for m in (piece.get("prefixes", []) as Array) + (piece.get("suffixes", []) as Array):
			total_mods += 1
			if bool(m.get("junk", false)):
				junk_mods += 1
			if ilvl >= 25:
				mods_at_ilvl25 += 1
				if int(m.get("tier", 6)) >= 5:
					t6_t5_at_ilvl25 += 1
	var junk_pct := 100.0 * float(junk_mods) / float(maxi(1, total_mods))
	var low_tier_pct := 100.0 * float(t6_t5_at_ilvl25) / float(maxi(1, mods_at_ilvl25))
	print("  Exact 2/4/6 violations: %d / 1000" % bad_counts)
	print("  Junk/dilution mod share: %.1f%% (%d / %d mods)" % [junk_pct, junk_mods, total_mods])
	print("  Low-tier (T5/T6) still present at iLvl 25+: %.1f%% (%d / %d mods)" % [low_tier_pct, t6_t5_at_ilvl25, mods_at_ilvl25])


func _probe_peddler_vs_chest_uniques() -> void:
	print("\n[3] PEDDLER vs CHEST UNIQUES (300 Peddler floors + 600 Chest rolls)")
	var run := RunPlayer.new()
	run.engine = ProcEngine.new(777, 1)
	run.weapon_id = "sword_makeshift"
	run.player_id = 1
	var peddler_uniques := 0
	var peddler_items := 0
	var peddler_has_sp := false
	for fl in range(1, 31):
		for roll in 10:
			for w in ShopStock.weapons(run, fl, GearStats.tier_for_level(fl), fl, roll):
				peddler_items += 1
				if GearStats.is_unique_piece(w.piece):
					peddler_uniques += 1
			for g in ShopStock.gear(run, fl, fl, roll, GearStats.tier_for_level(fl), "wilderness"):
				peddler_items += 1
				if GearStats.is_unique_piece(g.piece):
					peddler_uniques += 1
		for s in ShopStock.supplies(run, fl):
			if str(s.get("supply", "")) == "skill_point":
				peddler_has_sp = true
	run.free()
	var rng := RandomNumberGenerator.new()
	rng.seed = 9001
	var early_u := 0
	var late_u := 0
	for _i in 300:
		var p_early := ArmorLoot.roll_class_weapon(rng, 5, 1, "sword_makeshift", 0, true, 0, false)
		if GearStats.is_unique_piece(p_early):
			early_u += 1
		var p_late := ArmorLoot.roll_class_weapon(rng, 22, 4, "sword_makeshift", 1, true, 0, false)
		if GearStats.is_unique_piece(p_late):
			late_u += 1
	print("  Peddler Uniques: %d / %d (%.2f%%) | Peddler sells SP: %s" % [peddler_uniques, peddler_items, 100.0 * float(peddler_uniques) / float(maxi(1, peddler_items)), str(peddler_has_sp)])
	print("  Chest Early Lottery Uniques (F5): %d / 300 (%.1f%%) | Chest Late Chase Uniques (F22): %d / 300 (%.1f%%)" % [
		early_u, 100.0 * float(early_u) / 300.0, late_u, 100.0 * float(late_u) / 300.0])


func _probe_keystone_floor_distribution() -> void:
	print("\n[4] FIRST KEYSTONE FLOOR ACROSS 100 SEEDED RUNS (1 SP/floor, focused branch drafting)")
	var first_ks_floors: Array[int] = []
	var reached_by_f25 := 0
	var min_ks := 999
	for run_idx in 100:
		var rng := RandomNumberGenerator.new()
		rng.seed = 5000 + run_idx * 97
		var wep: String = str(["sword_makeshift", "bow_twig", "staff_makeshift"][run_idx % 3])
		var fav_branches := LecternTree.weapon_bias_branches(wep)
		var ranks := {}
		var ks_floor := -1
		for fl in range(1, 26):
			var mode := LecternTree.CHEST_FIRST_SKILL if fl == 1 else LecternTree.CHEST_STANDARD
			var offers := LecternTree.roll_skill_chest_offers(rng, ranks, {}, {}, wep, {}, mode)
			if offers.is_empty():
				break
			# Simulate a savvy player focusing their main branch to reach a Keystone as fast as possible!
			var best_id := str(offers[0].id)
			var best_score := -1.0
			for o in offers:
				var oid := str(o.id)
				var node: Dictionary = LecternTree.NODES[oid]
				var sc := float(int(node.tier)) * 10.0
				if str(node.shape) == "keystone":
					sc += 1000.0
				if str(node.branch) in fav_branches:
					sc += 25.0
				if sc > best_score:
					best_score = sc
					best_id = oid
			ranks[best_id] = int(ranks.get(best_id, 0)) + 1
			if ks_floor < 0 and str(LecternTree.NODES[best_id].shape) == "keystone":
				ks_floor = fl
		if ks_floor > 0:
			first_ks_floors.append(ks_floor)
			reached_by_f25 += 1
			min_ks = mini(min_ks, ks_floor)
	first_ks_floors.sort()
	var median_ks := first_ks_floors[first_ks_floors.size() / 2] if not first_ks_floors.is_empty() else -1
	print("  Runs reaching a Keystone by F25: %d / 100 | Earliest Keystone Floor: %d | Median First Keystone Floor: %d" % [
		reached_by_f25, min_ks if min_ks < 999 else -1, median_ks])
	print("  Total Lectern Nodes: %d | Keystones: %d" % [LecternTree.node_count(), LecternTree.keystone_count()])
