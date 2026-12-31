extends SceneTree
## Dedicated regression suite for the Path of Exile Gearing, Crafting,
## Unified Slide-by-Slide Chest, Delayed Keystones, and Act 2-5 Monster HP overhaul.

const ItemBases = preload("res://scripts/roguelite/item_bases.gd")
const GearStats = preload("res://scripts/roguelite/gear_stats.gd")
const ArmorLoot = preload("res://scripts/roguelite/armor_loot.gd")
const LecternTree = preload("res://scripts/roguelite/lectern_tree.gd")
const ShopStock = preload("res://scripts/roguelite/shop_stock.gd")
const RunDirector = preload("res://scripts/roguelite/run_director.gd")
const RunPlayer = preload("res://scripts/roguelite/run_player.gd")
const ProcEngine = preload("res://scripts/roguelite/proc_engine.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const Weapons = preload("res://scripts/roguelite/weapon_registry.gd")

var checks := 0
var failures := 0


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("FAIL: " + msg)


func _run() -> void:
	_check_item_bases_ladder()
	_check_poe_rarity_mod_counts_and_junk()
	_check_gold_tier_upgrade_and_reforge()
	_check_chest_only_uniques_and_early_lottery()
	_check_peddler_no_uniques_no_sp()
	_check_flooded_skill_tree_and_keystone_gating()
	_check_act_2_to_5_monster_hp_curve()
	_check_weapon_registry_and_nerfs()
	_check_unified_slide_chest_flow()
	print("POE_GEARING_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _check_item_bases_ladder() -> void:
	var sw0 := ItemBases.starter_base_for("sword_makeshift")
	var bw0 := ItemBases.starter_base_for("bow_twig")
	var st0 := ItemBases.starter_base_for("staff_makeshift")
	_check(is_equal_approx(float(sw0.get("base_damage", 0.0)), 10.0), "Makeshift Sword starter base_damage == 10")
	_check(is_equal_approx(float(bw0.get("base_damage", 0.0)), 11.0), "Twig Bow starter base_damage == 11")
	_check(is_equal_approx(float(st0.get("base_damage", 0.0)), 10.0), "Gnarled Staff starter base_damage == 10")
	var rng := RandomNumberGenerator.new()
	rng.seed = 404
	var low_max_tier := 0
	var high_max_tier := 0
	for _i in 80:
		var b_low := ItemBases.roll_weapon_base(rng, 2, "melee")
		low_max_tier = maxi(low_max_tier, int(b_low.get("tier", 0)))
		var b_high := ItemBases.roll_weapon_base(rng, 26, "melee")
		high_max_tier = maxi(high_max_tier, int(b_high.get("tier", 0)))
	_check(low_max_tier <= 2, "Floor 2 weapon bases never exceed T2 (got T%d)" % low_max_tier)
	_check(high_max_tier >= 5, "Floor 26 weapon bases reach T5/T6 pinnacle tier (got T%d)" % high_max_tier)
	_check(ItemBases.WEAPONS.size() >= 55, "Extensive middle weapon base ladder has >= 55 bases (got %d)" % ItemBases.WEAPONS.size())


func _check_poe_rarity_mod_counts_and_junk() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	var junk_seen := 0
	var total_mods := 0
	var t6_t5_high_ilvl := 0
	var high_ilvl_mods := 0
	var bad_counts := 0
	for i in 300:
		var ilvl := 1 + (i % 30)
		var w := ArmorLoot.roll_class_weapon(rng, ilvl, GearStats.tier_for_level(ilvl), "sword_makeshift", 0, false, 0, true)
		var rar := GearStats.normalize_rarity(str(w.get("rarity", "")))
		var mc := GearStats.mod_counts_for_rarity(rar)
		var expect := mc.x + mc.y
		var actual := GearStats.explicit_mod_count(w)
		if actual != expect:
			bad_counts += 1
		for m in (w.get("prefixes", []) as Array) + (w.get("suffixes", []) as Array):
			total_mods += 1
			if bool(m.get("junk", false)):
				junk_seen += 1
			if ilvl >= 24:
				high_ilvl_mods += 1
				if int(m.get("tier", 6)) >= 5:
					t6_t5_high_ilvl += 1
	_check(bad_counts == 0, "Every rolled item has exact PoE mod count (2/4/6); violations=%d" % bad_counts)
	var junk_ratio := float(junk_seen) / float(maxi(1, total_mods))
	_check(junk_ratio >= 0.20 and junk_ratio <= 0.60, "Junk/dilution pool represents real share of rolls (%.1f%%)" % (junk_ratio * 100.0))
	_check(t6_t5_high_ilvl > 0, "Low-tier T5/T6 rolls stay in the pool at iLvl 24+ (%d / %d)" % [t6_t5_high_ilvl, high_ilvl_mods])


func _check_gold_tier_upgrade_and_reforge() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 909
	var run := RunPlayer.new()
	run.engine = ProcEngine.new(909, 1)
	run.weapon_id = "sword_makeshift"
	run.peer_id = 1
	run.player_id = 1
	var piece := ArmorLoot.roll(rng, 8, 2, {}, 0, 0, "chest", "melee", true)
	# Force Normal (2 mods) to test full Normal -> Magic -> Rare upgrade ladder on armor!
	GearStats.roll_into(piece, rng, 2, 2, "melee", GearStats.RARITY_NORMAL)
	piece["uid"] = "test_chest_1"
	run.armor["chest"] = piece
	_check(GearStats.explicit_mod_count(run.armor["chest"]) == 2, "Normal chest starts with 2 explicit mods")
	var first_p_id := str(run.armor["chest"].prefixes[0].key)
	var first_s_id := str(run.armor["chest"].suffixes[0].key)

	var up1 := run.upgrade_item_piece("chest", 500)
	_check(bool(up1.get("ok", false)), "Normal -> Magic gold upgrade succeeds on armor")
	_check(str(run.armor["chest"].rarity) == GearStats.RARITY_MAGIC, "Chest upgraded to Magic (Blue)")
	_check(GearStats.explicit_mod_count(run.armor["chest"]) == 4, "Magic chest has exactly 4 explicit mods (2P + 2S)")
	_check(str(run.armor["chest"].prefixes[0].key) == first_p_id and str(run.armor["chest"].suffixes[0].key) == first_s_id,
		"Upgrading preserves existing explicit modifiers")

	var up2 := run.upgrade_item_piece("chest", 500)
	_check(bool(up2.get("ok", false)), "Magic -> Rare gold upgrade succeeds on armor")
	_check(str(run.armor["chest"].rarity) == GearStats.RARITY_RARE, "Chest upgraded to Rare (Yellow)")
	_check(GearStats.explicit_mod_count(run.armor["chest"]) == 6, "Rare chest has exactly 6 explicit mods (3P + 3S)")

	var up3 := run.upgrade_item_piece("chest", 5000)
	_check(not bool(up3.get("ok", false)), "Rare (Yellow) is max crafted tier and refuses further upgrade")

	var rf_cost1 := run.forge_reforge_cost(run.armor["chest"])
	var rf := run.reforge_item_piece("chest", 5000)
	_check(bool(rf.get("ok", false)), "Reforge succeeds on Rare armor")
	_check(GearStats.explicit_mod_count(run.armor["chest"]) == 6, "Reforge keeps Rare 6-mod count")
	_check(run.forge_reforge_cost(run.armor["chest"]) > rf_cost1, "Reforge cost escalates with each reforge")

	# Uniques can NEVER be upgraded or reforged.
	var uniq := ArmorLoot.roll_unique(rng, 25, "sword_short", true)
	uniq["uid"] = "test_uniq_1"
	run.packed_armor["test_uniq_1"] = uniq
	_check(not bool(run.upgrade_item_piece("test_uniq_1", 9999).get("ok", false)), "Unique refuses tier upgrade")
	_check(not bool(run.reforge_item_piece("test_uniq_1", 9999).get("ok", false)), "Unique refuses reforge")
	run.free()


func _check_chest_only_uniques_and_early_lottery() -> void:
	var early_count := 0
	var late_chase := 0
	for u in ArmorLoot.UNIQUES:
		if bool(u.get("early_lottery", false)):
			early_count += 1
			_check(int(u.get("min_level", 99)) <= 5, "Early lottery unique %s arrives early (min_level=%d)" % [str(u.id), int(u.get("min_level", 99))])
		else:
			late_chase += 1
			_check(int(u.get("min_level", 0)) >= 14, "Chase unique %s arrives later (min_level=%d)" % [str(u.id), int(u.get("min_level", 0))])
	_check(early_count >= 8, "At least 8 heavily nerfed early/mid lottery Uniques exist (got %d)" % early_count)
	_check(late_chase >= 12, "Chase Uniques exist for late-game chests (got %d)" % late_chase)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	# Even with allow_unique=true, is_shop=true MUST never return a Unique.
	var shop_uniques := 0
	for _i in 200:
		var sw := ArmorLoot.roll_class_weapon(rng, 25, 5, "sword_makeshift", 2, true, 10, true)
		if GearStats.is_unique_piece(sw):
			shop_uniques += 1
	_check(shop_uniques == 0, "is_shop=true guarantees 0 Uniques even at iLvl 25 with 10 luck (got %d)" % shop_uniques)


func _check_peddler_no_uniques_no_sp() -> void:
	var run := RunPlayer.new()
	run.engine = ProcEngine.new(5150, 1)
	run.weapon_id = "bow_twig"
	run.player_id = 1
	# Even with Royal Vault + Black Market unlocked, Peddler stocks ZERO Uniques!
	run.lectern_ranks = {"peddler_smuggler": 4, "ks_royal_vault": 1, "peddler_more_weapons": 3, "peddler_more_gear": 3}
	run.engine.set_lectern(LecternTree.stat_totals(run.lectern_ranks))
	var peddler_uniques := 0
	for fl in [1, 5, 10, 18, 25]:
		for w in ShopStock.weapons(run, fl, GearStats.tier_for_level(fl), fl, 0):
			if GearStats.is_unique_piece(w.piece):
				peddler_uniques += 1
		for g in ShopStock.gear(run, fl, fl, 0, GearStats.tier_for_level(fl), "sanctuary"):
			if GearStats.is_unique_piece(g.piece):
				peddler_uniques += 1
		for s in ShopStock.supplies(run, fl):
			_check(str(s.get("supply", "")) != "skill_point", "Peddler supplies at F%d never sell Skill Points" % fl)
	_check(peddler_uniques == 0, "Peddler NEVER stocks Uniques even with Royal Vault (got %d)" % peddler_uniques)
	_check(not bool(run.buy_peddler_skill_point().get("ok", false)), "buy_peddler_skill_point refuses purchase")
	run.free()


func _check_flooded_skill_tree_and_keystone_gating() -> void:
	_check(LecternTree.node_count() >= 230, "Skill tree pool flooded with >= 230 nodes (got %d)" % LecternTree.node_count())
	# With only 4 points invested in Pyromancy, NO Tier 4 Keystone can be bought!
	var early_ranks := {"fire_power": 2, "pyro_spark": 1, "pyro_magma": 2} # 5 pts < 9 required
	_check(not LecternTree.can_buy("ks_cinder_pact", early_ranks),
		"Tier 4 Keystone ks_cinder_pact locked with only 5 points in Pyromancy")
	# Simulate 40 focused runs through Floor 9: ZERO Keystones may appear in first 9 floors!
	var early_ks_hits := 0
	for run_idx in 40:
		var rng := RandomNumberGenerator.new()
		rng.seed = 8000 + run_idx * 31
		var ranks := {}
		for fl in range(1, 10):
			var mode := LecternTree.CHEST_FIRST_SKILL if fl == 1 else LecternTree.CHEST_STANDARD
			var offers := LecternTree.roll_skill_chest_offers(rng, ranks, {}, {}, "sword_makeshift", {}, mode)
			for o in offers:
				if str(LecternTree.NODES[str(o.id)].shape) == "keystone":
					early_ks_hits += 1
			if not offers.is_empty():
				var pick := str(offers[0].id)
				ranks[pick] = int(ranks.get(pick, 0)) + 1
	_check(early_ks_hits == 0, "Keystones cannot appear in Floors 1-9 (got %d early keystone offers)" % early_ks_hits)


func _check_act_2_to_5_monster_hp_curve() -> void:
	_check(RunDirector.act_health_mult(1) <= 1.0, "Act 1 Floor 1 HP multiplier is fair for nerfed starters (%.2f)" % RunDirector.act_health_mult(1))
	_check(RunDirector.act_health_mult(6) >= 2.0, "Act 2 Floor 6 monsters have >= 2.0x HP (%.2f)" % RunDirector.act_health_mult(6))
	_check(RunDirector.act_health_mult(10) >= 2.4, "Act 2 Boss Floor 10 has >= 2.4x HP (%.2f)" % RunDirector.act_health_mult(10))
	_check(RunDirector.act_health_mult(15) >= 3.4, "Act 3 Boss Floor 15 has >= 3.4x HP (%.2f)" % RunDirector.act_health_mult(15))
	_check(RunDirector.act_health_mult(20) >= 4.3, "Act 4 Boss Floor 20 has >= 4.3x HP (%.2f)" % RunDirector.act_health_mult(20))
	_check(RunDirector.act_health_mult(25) >= 4.95, "Act 5 Boss Floor 25 has ~5.0x HP (%.2f)" % RunDirector.act_health_mult(25))
	# Verify monster damage formula was NOT buffed (remains 0.85 + 0.0417 * t).
	var d := RunDirector.new()
	d.level = 1
	var dmg1 := d.depth_damage()
	d.level = 25
	var dmg25 := d.depth_damage()
	_check(is_equal_approx(dmg1, 0.85), "Monster damage Floor 1 untouched (%.3f)" % dmg1)
	_check(absf(dmg25 - 1.8508) < 0.01, "Monster damage Floor 25 untouched (%.3f)" % dmg25)
	d.free()


func _check_weapon_registry_and_nerfs() -> void:
	for wid in ["bow_twig", "bow_short", "bow_long", "xbow_heavy", "xbow_auto", "mace_iron", "mace_maul", "javelin_iron", "throwing_axe"]:
		var row := Weapons.get_weapon(wid)
		_check(is_equal_approx(float(row.get("damage_mult", 0.0)), 1.0),
			"WeaponRegistry %s damage_mult flattened to 1.0 (got %.2f)" % [wid, float(row.get("damage_mult", 0.0))])
	_check(is_equal_approx(ProcEngine.CRIT_MULTIPLIER, 1.75), "ProcEngine base crit mult nerfed to 1.75x")


func _check_unified_slide_chest_flow() -> void:
	# Verify _apply_slide_to_payload and slide deck integrity directly.
	var payload := {
		"unified": true,
		"slides": [
			{"payout": Mods.PAYOUT_SKILLS, "offer_kind": "skill", "label": "SKILL PATH", "tier": Mods.RARITY_RARE,
				"chest_mode": LecternTree.CHEST_STANDARD, "skill_offers": [{"id": "fire_power"}], "offers": {1: ["fire_power"]}},
			{"payout": Mods.PAYOUT_GEAR, "offer_kind": "gear", "label": "GEAR DROP", "tier": Mods.RARITY_RARE,
				"gear": {"g1": {"uid": "g1", "name": "Test"}}, "offers": {1: ["g1"]}},
		],
		"slide_index": 0,
		"slide_total": 2,
	}
	RunDirector._apply_slide_to_payload(payload, payload.slides[0])
	_check(str(payload.offer_kind) == "skill" and str(payload.label) == "SKILL PATH", "Slide 0 mirrors Skill Path onto chest payload")
	RunDirector._apply_slide_to_payload(payload, payload.slides[1])
	_check(str(payload.offer_kind) == "gear" and str(payload.label) == "GEAR DROP", "Slide 1 mirrors Gear Drop onto chest payload")
	_check(not payload.has("skill_offers") and payload.has("gear"), "Advancing slide swaps payload cleanly without stale fields")
