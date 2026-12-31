extends SceneTree
## Comprehensive regression test for the RNG-Gated Unified Skill Tree Pivot:
## 1) Unified radial constellation, zero duplicate stat sets, >=90px spacing, 100% reachability
## 2) Cross-branch combo nodes & prereqs
## 3) 3-option Skill Chest RNG roller (Starter, Known non-max, New Fork / Combo) across all phases
## 4) Gold NEVER buys or refunds skill points; clearing floors awards +1/+2 SP; Gear adds live +SP
## 5) End-of-level Skill Chest spawns every floor; choosing unlocks + spends 1 SP; skipping keeps SP
## 6) Fog-of-war obscuring invariants (discovered vs shrouded "?" frontier vs deep hidden)
## 7) Shorter levels (LEVEL_LENGTH, EARLY_SPAWN_INTERVAL_MULT, CAVE_ARRIVAL_SECONDS)
## 8) Co-op snapshot replication & UI Skill Tree viewer / Skill Chest modal smoke test

const WorldScene = preload("res://scenes/warband_world.tscn")
const Director = preload("res://scripts/roguelite/run_director.gd")
const LecternTree = preload("res://scripts/roguelite/lectern_tree.gd")
const LecternPanel = preload("res://scripts/roguelite/lectern_panel.gd")
const GearStats = preload("res://scripts/roguelite/gear_stats.gd")
const ArmorLoot = preload("res://scripts/roguelite/armor_loot.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const StarterKits = preload("res://scripts/roguelite/starter_kits.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")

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
	_check_unified_tree_and_dedupe()
	_check_rng_skill_chest_roller()
	_check_starter_canvas_and_directional_bias()
	_check_attunement_bias()
	_check_origin_auto_connect()
	_check_obscurity_fog_of_war()
	_check_gear_skill_points_affixes()
	_check_high_tier_gear_up_to_60()
	_check_shorter_level_tuning()
	await _check_live_world_pivot_flow()
	print("SKILL_PIVOT_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _check_unified_tree_and_dedupe() -> void:
	# Global pairwise separation across the ENTIRE unified radial constellation!
	var ids: Array = LecternTree.NODES.keys()
	var min_d := INF
	for i in ids.size():
		var p1: Vector2 = LecternTree.NODES[ids[i]].pos
		for j in range(i + 1, ids.size()):
			var p2: Vector2 = LecternTree.NODES[ids[j]].pos
			min_d = minf(min_d, p1.distance_to(p2))
	_check(min_d >= 95.0, "unified radial tree nodes separated by >=95px globally (min=%.1f)" % min_d)

	# Zero exact duplicate per_rank stat sets!
	var seen_sigs := {}
	var dup_count := 0
	for id: String in ids:
		var per: Dictionary = LecternTree.NODES[id].get("per_rank", {})
		if per.is_empty():
			continue
		var keys: Array = per.keys()
		keys.sort()
		var sig := ",".join(keys)
		if seen_sigs.has(sig):
			dup_count += 1
			printerr("DUP STAT SET: %s and %s -> %s" % [str(seen_sigs[sig]), id, sig])
		else:
			seen_sigs[sig] = id
	_check(dup_count == 0, "zero exact duplicate stat sets in unified tree (found %d)" % dup_count)

	# 100% inductive reachability from empty ranks!
	var reachable := {}
	var changed := true
	while changed:
		changed = false
		for id: String in ids:
			if reachable.has(id):
				continue
			var reqs: Dictionary = LecternTree.NODES[id].prereqs
			var ok := true
			for req_id: String in reqs:
				if int(reachable.get(req_id, 0)) < int(reqs[req_id]):
					ok = false
					break
			if ok:
				reachable[id] = int(LecternTree.NODES[id].max_rank)
				changed = true
	_check(reachable.size() == ids.size(), "all %d nodes reachable from empty ranks (got %d)" % [ids.size(), reachable.size()])

	# Cross-branch combo nodes exist and properly link multiple sectors
	for cid in ["combo_pyro_plague", "combo_shadow_reaper", "combo_tempest_volley", "combo_bulwark_titan", "combo_gilded_warlord", "combo_battle_mage"]:
		_check(LecternTree.is_combo_node(cid) and LecternTree.node_branches(cid).size() >= 2,
			"combo node %s bridges >=2 sectors" % cid)


func _check_rng_skill_chest_roller() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 424242
	# Floor 1 blank build (starter sword): always 3 distinct valid cards!
	var o0 := LecternTree.roll_skill_chest_offers(rng, {}, {}, {}, "sword_makeshift")
	_check(o0.size() == 3, "Floor 1 blank Skill Chest deals 3 options (got %d)" % o0.size())
	_check(str(o0[0].id) != str(o0[1].id) and str(o0[1].id) != str(o0[2].id) and str(o0[0].id) != str(o0[2].id),
		"Floor 1 Skill Chest deals 3 strictly distinct nodes")
	_check(str(o0[0].slot_kind) == LecternTree.OFFER_STARTER, "Slot 0 is a random Starter node")

	# Mid-run build with known non-max nodes: exact trio (starter, known, fork)!
	var ranks := {"fire_power": 1, "pyro_spark": 1, "fireball": 1, "pyro_burn": 1, "bone_power": 1}
	var saw_combo := false
	for _t in 60:
		var o := LecternTree.roll_skill_chest_offers(rng, ranks, {}, {}, "staff_fire")
		_check(o.size() == 3, "mid-run Skill Chest always deals 3 options")
		var uniq := {str(o[0].id): true, str(o[1].id): true, str(o[2].id): true}
		_check(uniq.size() == 3, "mid-run Skill Chest deals 3 distinct nodes")
		_check(str(o[0].slot_kind) == LecternTree.OFFER_STARTER, "mid-run Slot 0 is starter")
		_check(str(o[1].slot_kind) == LecternTree.OFFER_KNOWN and int(ranks.get(str(o[1].id), 0)) >= 1
			and int(ranks[str(o[1].id)]) < int(LecternTree.NODES[str(o[1].id)].max_rank),
			"mid-run Slot 1 is already known & not maxed (%s)" % str(o[1].id))
		_check(str(o[2].slot_kind) == LecternTree.OFFER_FORK and int(ranks.get(str(o[2].id), 0)) == 0
			and LecternTree.missing_prereqs(str(o[2].id), ranks).is_empty(),
			"mid-run Slot 2 is valid unowned fork (%s)" % str(o[2].id))
		if LecternTree.is_combo_node(str(o[2].id)):
			saw_combo = true
	# Ensure combo node (Pyro+Necro) shows up when prereqs satisfied!
	var combo_ranks := {"corpse_explosion": 1, "pyro_burn": 1, "bone_power": 2, "soul_harvest": 1, "raise_dead": 1, "pyro_spark": 1}
	for _c in 40:
		var oc := LecternTree.roll_skill_chest_offers(rng, combo_ranks, {}, {}, "staff_bone")
		if LecternTree.is_combo_node(str(oc[2].id)):
			saw_combo = true
			break
	_check(saw_combo, "cross-branch combo nodes appear in New Fork slot once prereqs met")


func _check_starter_canvas_and_directional_bias() -> void:
	# 1) Exact 3 blank-canvas starters, and Gnarled Staff has ZERO free innate spell.
	_check(StarterKits.WEAPON_IDS.size() == 3
		and StarterKits.WEAPON_IDS.has("staff_makeshift")
		and StarterKits.WEAPON_IDS.has("sword_makeshift")
		and StarterKits.WEAPON_IDS.has("bow_twig"),
		"StarterKits exposes strictly the 3 blank-canvas starter weapons")
	_check(LecternTree.weapon_grants("staff_makeshift").is_empty()
		and LecternTree.weapon_default_rmb("staff_makeshift") == ""
		and AbilityRules.default_starter_for_item("staff_makeshift", "staff") == "",
		"Gnarled Staff grants zero free spell (pure melee until player unlocks a spell)")

	# 2) Floor 1 First Skill Chest guarantees 3 distinct, immediately usable active skills!
	var rng := RandomNumberGenerator.new()
	rng.seed = 202601
	var dir_expect := {
		"staff_makeshift": ["pyromancy", "necromancy"],
		"sword_makeshift": ["martial", "dual_wield"],
		"bow_twig": ["marksman"],
	}
	for wid: String in dir_expect:
		var expected_br: Array = dir_expect[wid]
		for _trial in 20:
			var first := LecternTree.roll_skill_chest_offers(rng, {}, {}, {}, wid, {}, LecternTree.CHEST_FIRST_SKILL)
			_check(first.size() == 3, "First Skill Chest (%s) deals 3 options" % wid)
			var uniq := {}
			for row: Dictionary in first:
				var nid := str(row.id)
				uniq[nid] = true
				var node: Dictionary = LecternTree.NODES[nid]
				_check(str(node.kind) == "skill" and (node.prereqs as Dictionary).is_empty(),
					"First Skill Chest (%s) card %s is an immediately usable Tier-1 active skill" % [wid, nid])
				_check(str(row.slot_kind) == LecternTree.OFFER_FIRST_SKILL,
					"First Skill Chest card tagged OFFER_FIRST_SKILL")
			_check(uniq.size() == 3, "First Skill Chest (%s) deals 3 distinct active skills" % wid)
			var slot0_br := str(LecternTree.NODES[str(first[0].id)].branch)
			_check(slot0_br in expected_br,
				"First Skill Chest (%s) Slot 0 is on weapon direction (%s in %s)" % [wid, slot0_br, str(expected_br)])

	# 3) Directional bias across standard Skill Chests: Staff -> Caster, Sword -> Melee, Bow -> Marksman.
	var stats := {}
	for wid: String in ["staff_makeshift", "sword_makeshift", "bow_twig"]:
		rng.seed = 884422
		var counts := {"caster": 0, "melee": 0, "bow": 0}
		for _i in 240:
			var offers := LecternTree.roll_skill_chest_offers(rng, {}, {}, {}, wid)
			for row: Dictionary in offers:
				var br := str(LecternTree.NODES[str(row.id)].branch)
				if br in ["pyromancy", "necromancy"]:
					counts["caster"] += 1
				elif br in ["martial", "dual_wield"]:
					counts["melee"] += 1
				elif br == "marksman":
					counts["bow"] += 1
		stats[wid] = counts
	_check(int(stats["staff_makeshift"]["caster"]) > int(stats["sword_makeshift"]["caster"]) * 1.4
		and int(stats["staff_makeshift"]["caster"]) > int(stats["bow_twig"]["caster"]) * 1.4,
		"Gnarled Staff strongly biases caster trees (staff=%d vs sword=%d vs bow=%d)" % [
			stats["staff_makeshift"]["caster"], stats["sword_makeshift"]["caster"], stats["bow_twig"]["caster"]])
	_check(int(stats["sword_makeshift"]["melee"]) > int(stats["staff_makeshift"]["melee"]) * 1.4
		and int(stats["sword_makeshift"]["melee"]) > int(stats["bow_twig"]["melee"]) * 1.4,
		"Makeshift Sword strongly biases melee trees (sword=%d vs staff=%d vs bow=%d)" % [
			stats["sword_makeshift"]["melee"], stats["staff_makeshift"]["melee"], stats["bow_twig"]["melee"]])
	_check(int(stats["bow_twig"]["bow"]) > int(stats["staff_makeshift"]["bow"]) * 1.4
		and int(stats["bow_twig"]["bow"]) > int(stats["sword_makeshift"]["bow"]) * 1.4,
		"Twig Bow strongly biases marksman tree (bow=%d vs staff=%d vs sword=%d)" % [
			stats["bow_twig"]["bow"], stats["staff_makeshift"]["bow"], stats["sword_makeshift"]["bow"]])

	# 4) Boss Ascension Chest tries to offer 3 next-tier upgrades (tier >= 1, unowned ascensions)!
	var mid_ranks := {"fire_power": 2, "pyro_spark": 1, "fireball": 2, "melee_power": 2, "martial_reach": 1}
	rng.seed = 9911
	for _b in 25:
		var boss_o := LecternTree.roll_skill_chest_offers(rng, mid_ranks, {}, {}, "staff_makeshift", {}, LecternTree.CHEST_BOSS_UPGRADE)
		_check(boss_o.size() == 3, "Boss Ascension Chest deals 3 options")
		var uniq_b := {}
		for row: Dictionary in boss_o:
			var nid := str(row.id)
			uniq_b[nid] = true
			var node: Dictionary = LecternTree.NODES[nid]
			_check(str(row.slot_kind) == LecternTree.OFFER_BOSS_UPGRADE, "Boss Ascension card tagged OFFER_BOSS_UPGRADE")
			_check(int(node.tier) >= 1 and int(mid_ranks.get(nid, 0)) == 0
				and LecternTree.missing_prereqs(nid, mid_ranks).is_empty(),
				"Boss Ascension card %s is an eligible next-tier upgrade (T%d)" % [nid, int(node.tier)])
		_check(uniq_b.size() == 3, "Boss Ascension Chest deals 3 distinct next-tier nodes")


func _check_attunement_bias() -> void:
	for p: String in LecternTree.PRACTICE_BRANCHES:
		var aid := "attune_" + p
		_check(LecternTree.NODES.has(aid) and str(LecternTree.NODES[aid].get("attune_practice", "")) == p,
			"Attunement node %s exists for practice %s" % [aid, p])
	# Check weight multipliers: Favor (+1), Neutral (0), Suppress (-1), and Fate Weaver keystone (2x)
	var r1 := {"attune_pyromancy": 1, "attune_necromancy": 1}
	var b1 := {"pyromancy": 1, "necromancy": -1}
	_check(is_equal_approx(LecternTree.practice_weight_mult("fire_power", r1, b1), 1.55),
		"R1 Favor multiplies practice weight to 1.55x")
	_check(absf(LecternTree.practice_weight_mult("bone_power", r1, b1) - (1.0 / 1.75)) < 0.01,
		"R1 Suppress reduces practice weight to ~0.57x")
	_check(is_equal_approx(LecternTree.practice_weight_mult("bone_power", r1, {"necromancy": 0}), 1.0),
		"Neutral toggle restores exact 1.00x weight")
	var r5 := {"attune_pyromancy": 5, "attune_necromancy": 5}
	_check(is_equal_approx(LecternTree.practice_weight_mult("fire_power", r5, b1), 3.75),
		"R5 Favor multiplies practice weight to 3.75x")
	_check(absf(LecternTree.practice_weight_mult("bone_power", r5, b1) - (1.0 / 4.75)) < 0.01,
		"R5 Suppress reduces practice weight to ~0.21x")
	var rk := {"attune_pyromancy": 5, "attune_necromancy": 5, "ks_fate_weaver": 1}
	_check(is_equal_approx(LecternTree.practice_weight_mult("fire_power", rk, b1), 6.50),
		"Fate Weaver doubles Favor bonus (R5 = 6.50x)")
	_check(absf(LecternTree.practice_weight_mult("bone_power", rk, b1) - (1.0 / 8.50)) < 0.01,
		"Fate Weaver doubles Suppress penalty (R5 = ~0.12x)")
	# Statistical roll verification: 400 rolls favoring Pyromancy R5 and suppressing Necromancy R5
	var rng := RandomNumberGenerator.new()
	rng.seed = 7777
	var pyro_hits := 0
	var necro_hits := 0
	for _i in 400:
		var offers := LecternTree.roll_skill_chest_offers(rng, r5, {}, {}, "", b1)
		for row in offers:
			var nid := str(row.id)
			var br := str(LecternTree.NODES[nid].branch)
			if br == "pyromancy":
				pyro_hits += 1
			elif br == "necromancy":
				necro_hits += 1
	_check(pyro_hits > necro_hits * 3 and pyro_hits >= 50,
		"Attunement strongly biases Skill Chest rolls (pyro=%d vs necro=%d)" % [pyro_hits, necro_hits])


func _check_origin_auto_connect() -> void:
	# First weapon-granted active skill (T1, prereqs={}) MUST connect directly to Origin!
	var staff_fire_grants := LecternTree.weapon_grants("staff_fire")
	var roots_fire := LecternTree.origin_roots({}, staff_fire_grants)
	_check(roots_fire.has("fireball"), "Origin auto-connects first staff_fire skill (fireball): %s" % str(roots_fire))
	# Bone Staff grants bone_spear (T1 prereqs={}) AND raise_dead (T2 prereqs={bone_power:2}).
	# Item-granted raise_dead unfogs its prereq bone_power at rank 0, so the organic tree grows
	# Origin -> bone_power (0/max prereq) -> raise_dead (granted)!
	var staff_bone_grants := LecternTree.weapon_grants("staff_bone")
	var bone_prereqs := LecternTree.item_prereq_chain({}, staff_bone_grants)
	_check(bone_prereqs.has("bone_power") and LecternTree.visibility_state("bone_power", {}, staff_bone_grants) == "prereq",
		"item-granted raise_dead unfogs missing prereq bone_power at rank 0")
	var roots_bone := LecternTree.origin_roots({}, staff_bone_grants)
	_check(roots_bone.has("bone_spear") and roots_bone.has("bone_power") and not roots_bone.has("raise_dead"),
		"Origin connects bone_spear and unfogged bone_power, which feeds raise_dead organically: %s" % str(roots_bone))
	# Once bone_power is owned, bone_power stays anchored to Origin and feeds raise_dead.
	var roots_bone_linked := LecternTree.origin_roots({"bone_power": 1}, staff_bone_grants)
	_check(roots_bone_linked.has("bone_power") and not roots_bone_linked.has("raise_dead"),
		"owned bone_power anchors to Origin and connects raise_dead cleanly: %s" % str(roots_bone_linked))
	# Multi-hop item-granted skill (+1 Meteor) unfogs entire ancestor chain!
	var meteor_prereqs := LecternTree.item_prereq_chain({}, {}, {"meteor": 1})
	_check(meteor_prereqs.has("fire_nova") and meteor_prereqs.has("fire_ray") and meteor_prereqs.has("fireball"),
		"+1 Meteor item recursively unfogs fire_nova, fire_ray, and fireball: %s" % str(meteor_prereqs.keys()))
	# Verify 5x boosted Skill Chest roll odds for item-granted prerequisites!
	var rng_p := RandomNumberGenerator.new()
	rng_p.seed = 9001
	var base_hits := 0
	var boost_hits := 0
	for _i in 300:
		for row in LecternTree.roll_skill_chest_offers(rng_p, {}, {}, {}):
			if str(row.id) == "bone_power":
				base_hits += 1
	rng_p.seed = 9001
	for _i in 300:
		for row in LecternTree.roll_skill_chest_offers(rng_p, {}, staff_bone_grants, {}):
			if str(row.id) == "bone_power":
				boost_hits += 1
	_check(boost_hits > base_hits * 2 and boost_hits >= 30,
		"item-granted raise_dead strongly boosts bone_power Skill Chest odds (base=%d vs boost=%d)" % [base_hits, boost_hits])
	# Verify organic auto-layout produces non-overlapping connected coordinates from Origin!
	var layout := LecternTree.compute_organic_layout({"fire_power": 1, "pyro_spark": 1}, staff_bone_grants, {"meteor": 1})
	var lpos: Dictionary = layout.positions
	var lids: Array = lpos.keys()
	var lmin := INF
	for i in lids.size():
		var p1: Vector2 = lpos[lids[i]]
		_check(p1.is_finite(), "organic layout node %s position finite" % str(lids[i]))
		for j in range(i + 1, lids.size()):
			lmin = minf(lmin, p1.distance_to(lpos[lids[j]]))
	_check(lmin >= 90.0 and (layout.roots as Array).size() >= 1 and not (layout.edges as Array).is_empty(),
		"organic auto-layout keeps nodes well-separated (min=%.1f) and connected from Origin" % lmin)
	# Verify upgrade bonus preview strings & Bulwark Stance shield clarity!
	var up_lines := "\n".join(LecternTree.rank_bonus_summary("melee_power", 2))
	_check("+20%" in up_lines and "+30%" in up_lines and "+10%" in up_lines,
		"rank_bonus_summary shows exact before -> after (+delta) upgrade bonus (%s)" % up_lines)
	var sw_lines := "\n".join(LecternTree.rank_bonus_summary("shield_wall", 1))
	_check("shield" in sw_lines.to_lower()
		and "requires a shield" in str(LecternTree.NODES["shield_wall"].text).to_lower()
		and "requires a shield" in str(LecternTree.NODES["ks_aegis_juggernaut"].text).to_lower()
		and "requires a shield" in str(LecternTree.NODES["combo_bulwark_titan"].text).to_lower(),
		"Bulwark Stance and shield passive-block nodes clearly state Requires a shield")
	# Hatchet Throw (T1 prereqs={}) & standalone Skill Chest starter both anchor to Origin.
	var roots_axe := LecternTree.origin_roots({}, LecternTree.weapon_grants("hatchet_makeshift"))
	_check(roots_axe.has("throw"), "Origin auto-connects hatchet Throw skill: %s" % str(roots_axe))
	var roots_chest := LecternTree.origin_roots({"fire_power": 1, "fate_compass": 1})
	_check(roots_chest.has("fire_power") and roots_chest.has("fate_compass"),
		"Origin auto-connects starters from multiple directions: %s" % str(roots_chest))


func _check_high_tier_gear_up_to_60() -> void:
	_check(GearStats.MAX_GEAR_LEVEL == 60 and GearStats.MAX_GEAR_TIER == 10,
		"GearStats supports 10 tiers up to Level 60")
	_check(GearStats.tier_for_level(1) == 1 and GearStats.tier_for_level(30) == 5
		and GearStats.tier_for_level(40) == 7 and GearStats.tier_for_level(60) == 10,
		"tier_for_level maps LV 1/30/40/60 to Tiers 1/5/7/10")
	_check(ArmorLoot.UNIQUES.size() >= 55,
		"expanded high-tier catalog has >= 55 Chase Uniques (got %d)" % ArmorLoot.UNIQUES.size())
	var rng := RandomNumberGenerator.new()
	rng.seed = 6060
	var low_wep := ArmorLoot.roll_weapon(rng, 1, 1, "sword_great", 0, false, 0)
	var hi_wep := ArmorLoot.roll_weapon(rng, 60, 10, "sword_great", 2, false, 0)
	_check(int(hi_wep.tier) == 10 and int(low_wep.tier) == 1,
		"LV 60 greatsword rolls Tier 10 vs LV 1 Tier 1")
	_check(GearStats.sell_price(hi_wep) > GearStats.sell_price(low_wep) * 2,
		"LV 60 Tier 10 gear sells for far more gold (%d vs %d)" % [GearStats.sell_price(hi_wep), GearStats.sell_price(low_wep)])
	_check("TIER 10 GODSLAYER" in ArmorLoot.offer_description(hi_wep),
		"offer_description displays Tier 10 Godslayer label (%s)" % ArmorLoot.offer_description(hi_wep).split("\n")[0])
	_check(" of " in str(hi_wep.name),
		"Tier 5+ high-tier gear rolls prefix + evolved base + suffix name (%s)" % str(hi_wep.name))
	# Check flat & % scaling up to Level 60 on Uniques
	var u_low: Dictionary = {}
	var u_hi: Dictionary = {}
	for u: Dictionary in ArmorLoot.UNIQUES:
		if str(u.id) == "worldsplitter":
			u_low = ArmorLoot._build_unique_piece(u, 5)
			u_hi = ArmorLoot._build_unique_piece(u, 60)
			break
	_check(float(u_hi.stats.local_phys_flat) > float(u_low.stats.local_phys_flat) * 2.5
		and float(u_hi.stats.melee_damage_mult) > float(u_low.stats.melee_damage_mult) * 1.6,
		"Uniques scale massively from LV 5 to LV 60 (flat %.0f->%.0f, melee %.2f->%.2f)" % [
			float(u_low.stats.local_phys_flat), float(u_hi.stats.local_phys_flat),
			float(u_low.stats.melee_damage_mult), float(u_hi.stats.melee_damage_mult)])
	# Check Level 60 armor & jewelry scaling
	var hi_chest := ArmorLoot.roll(rng, 60, 10, {}, 0, 2, "chest")
	var low_chest := ArmorLoot.roll(rng, 1, 1, {}, 0, 0, "chest")
	_check(int(hi_chest.tier) == 10 and absf(float(hi_chest.stats.get("damage_taken_flat", 0.0))) > absf(float(low_chest.stats.get("damage_taken_flat", 0.0))) * 2.0,
		"LV 60 Tier 10 chest drastically outperforms LV 1 chest")
	# Check Forge preview scales at LV 60
	var p_low := GearStats.upgrade_preview(low_wep)
	var p_hi := GearStats.upgrade_preview(hi_wep)
	_check(float(p_hi.local_phys_flat) > float(p_low.local_phys_flat) * 2.0,
		"Forge upgrades scale up for Level 60 weapons (%.0f vs %.0f flat)" % [float(p_hi.local_phys_flat), float(p_low.local_phys_flat)])


func _check_obscurity_fog_of_war() -> void:
	var ranks := {"fire_power": 1}
	_check(LecternTree.visibility_state("fire_power", ranks) == "discovered", "owned node is discovered")
	_check(LecternTree.visibility_state("pyro_reach", ranks) == "frontier", "1-hop child node is shrouded frontier")
	_check(LecternTree.visibility_state("pyro_cinder_ward", ranks) == "hidden", "2-hop distant node stays hidden")
	_check(LecternTree.visibility_state("ks_midas", ranks) == "hidden", "unrelated constellation keystone stays hidden")
	_check(not LecternTree.can_spend_point("pyro_reach", ranks), "cannot spend SP directly on shrouded frontier node")
	_check(LecternTree.can_spend_point("fire_power", ranks), "can spend SP directly on discovered non-maxed node")
	ranks["fire_power"] = int(LecternTree.NODES["fire_power"].max_rank)
	_check(not LecternTree.can_spend_point("fire_power", ranks), "cannot spend SP on maxed discovered node")
	var known_br := LecternTree.discovered_branches(ranks)
	_check(known_br.has("pyromancy") and not known_br.has("necromancy") and not known_br.has("portals"),
		"only sectors with discovered nodes light up")


func _check_gear_skill_points_affixes() -> void:
	# 1. No Chase Unique or rolled piece may ever grant flat +Skill Points.
	for u: Dictionary in ArmorLoot.UNIQUES:
		_check(not (u.stats as Dictionary).has("skill_points") and not u.has("skill_points"),
			"Unique %s has no flat skill_points" % str(u.id))
	var rng := RandomNumberGenerator.new()
	rng.seed = 9191
	var lv1_skills := 0
	var lv1_bad_tier := 0
	var lv1_bad_amt := 0
	var lv10_bad_tier := 0
	var lv16_bad_tier := 0
	var lv50_skills := 0
	var lv50_multi := 0
	var lv50_max_t1 := 0
	var lv50_max_t4 := 0
	var any_sp_rolled := 0
	for _i in 80:
		var w1 := ArmorLoot.roll_weapon(rng, 2, 1, "staff_fire", 1)
		if w1.has("skill_points") or (w1.stats as Dictionary).has("skill_points"):
			any_sp_rolled += 1
		if w1.has("skill_bonus"):
			for sk: String in w1.skill_bonus:
				lv1_skills += 1
				if GearStats.skill_tier(sk) > 1:
					lv1_bad_tier += 1
				if int(w1.skill_bonus[sk]) != 1:
					lv1_bad_amt += 1
		var w10 := ArmorLoot.roll_weapon(rng, 10, 2, "staff_fire", 2)
		if w10.has("skill_bonus"):
			for sk: String in w10.skill_bonus:
				if GearStats.skill_tier(sk) > 2:
					lv10_bad_tier += 1
		var w16 := ArmorLoot.roll_weapon(rng, 16, 3, "staff_fire", 2)
		if w16.has("skill_bonus"):
			for sk: String in w16.skill_bonus:
				if GearStats.skill_tier(sk) > 3:
					lv16_bad_tier += 1
		var w50 := ArmorLoot.roll_weapon(rng, 52, 8, "staff_fire", 3)
		if w50.has("skill_points") or (w50.stats as Dictionary).has("skill_points"):
			any_sp_rolled += 1
		if w50.has("skill_bonus"):
			var sb: Dictionary = w50.skill_bonus
			if sb.size() >= 1:
				lv50_skills += 1
			if sb.size() >= 2:
				lv50_multi += 1
			for sk: String in sb:
				var st := GearStats.skill_tier(sk)
				if st == 1:
					lv50_max_t1 = maxi(lv50_max_t1, int(sb[sk]))
				elif st == 4:
					lv50_max_t4 = maxi(lv50_max_t4, int(sb[sk]))
		var nk := ArmorLoot.roll(rng, 28, 5, {}, 2, 2, "neck")
		if nk.has("skill_points") or (nk.stats as Dictionary).has("skill_points"):
			any_sp_rolled += 1
	_check(any_sp_rolled == 0, "rolled weapons and jewelry NEVER grant flat +Skill Points (found %d)" % any_sp_rolled)
	_check(lv1_skills >= 10 and lv1_bad_tier == 0 and lv1_bad_amt == 0,
		"LV 2 weapons only roll Tier 1 skills at +1 (rolled=%d, bad_tier=%d, bad_amt=%d)" % [lv1_skills, lv1_bad_tier, lv1_bad_amt])
	_check(lv10_bad_tier == 0, "LV 10 weapons never roll Tier 3/4 skills (bad=%d)" % lv10_bad_tier)
	_check(lv16_bad_tier == 0, "LV 16 weapons never roll Tier 4 capstones (bad=%d)" % lv16_bad_tier)
	_check(lv50_skills >= 50 and lv50_multi >= 12,
		"LV 52 high-rarity weapons frequently roll 1-3 random skill bonuses (any=%d/80, multi=%d/80)" % [lv50_skills, lv50_multi])
	# 2. Exact Skill-Tier x Weapon-Level range monotonicity
	_check(GearStats.skill_bonus_range("meteor", 4, true, 5) == Vector2i.ZERO,
		"Tier 3 Meteor cannot roll on a LV 4 weapon")
	_check(GearStats.skill_bonus_range("phoenix", 18, true, 5) == Vector2i.ZERO,
		"Tier 4 Phoenix cannot roll on a LV 18 weapon")
	var t1_lv25 := GearStats.skill_bonus_range("fireball", 25, true, 5)
	var t2_lv25 := GearStats.skill_bonus_range("fire_ray", 25, true, 5)
	var t3_lv25 := GearStats.skill_bonus_range("meteor", 25, true, 5)
	var t4_lv25 := GearStats.skill_bonus_range("phoenix", 25, true, 5)
	_check(t1_lv25.y > t3_lv25.y and t3_lv25.y >= t4_lv25.y and t4_lv25.y == 1 and t2_lv25.y >= t3_lv25.y,
		"at LV 25, lower skill tiers roll higher +levels than higher tiers (T1=%s T2=%s T3=%s T4=%s)" % [t1_lv25, t2_lv25, t3_lv25, t4_lv25])
	var t1_lv55 := GearStats.skill_bonus_range("fireball", 55, true, 5)
	var t1_lv55_arm := GearStats.skill_bonus_range("fireball", 55, false, 5)
	_check(t1_lv55.y > t1_lv25.y and t1_lv55.y > t1_lv55_arm.y,
		"higher weapon level scales +levels upward and outpaces armor (wep55=%s > wep25=%s, arm55=%s)" % [t1_lv55, t1_lv25, t1_lv55_arm])
	_check(lv50_max_t1 >= 4 and (lv50_max_t4 == 0 or lv50_max_t4 <= 3),
		"LV 52 rolls respect per-tier caps (max_t1=%d, max_t4=%d)" % [lv50_max_t1, lv50_max_t4])
	# 3. Formatting uses clean LecternTree skill names and ignores stale skill_points keys
	var fmt_txt := "\n".join(GearStats.lines({"max_hp_flat": 10.0, "skill_points": 2.0}, {"skill_bonus": {"fire_nova": 3, "the_boys": 1}}))
	_check("+3 to Flame Nova" in fmt_txt and "+1 to The Bois" in fmt_txt and "Skill Point" not in fmt_txt,
		"GearStats formats +N to [Skill] cleanly and suppresses flat Skill Points (%s)" % fmt_txt)
	# 4. Random-skill armor/jewelry uniques roll level-scaled random skill bonuses on drop
	var rift_amulet: Dictionary = {}
	for u: Dictionary in ArmorLoot.UNIQUES:
		if str(u.id) == "amulet_of_the_rift":
			rift_amulet = ArmorLoot._build_unique_piece(u, 40, rng, "staff_fire")
			break
	_check(not rift_amulet.is_empty() and rift_amulet.has("skill_bonus") and (rift_amulet.skill_bonus as Dictionary).size() == 2,
		"Riftstone Heart Unique rolls 2 random skill level bonuses instead of flat SP (%s)" % str(rift_amulet.get("skill_bonus", {})))


func _check_shorter_level_tuning() -> void:
	_check(Director.LEVEL_LENGTH <= 0.65, "LEVEL_LENGTH tightened to make floors shorter (got %.2f)" % Director.LEVEL_LENGTH)
	_check(Director.LEVEL_BUDGET <= 17.5, "LEVEL_BUDGET shortened (got %.2f)" % Director.LEVEL_BUDGET)
	_check(Director.early_spawn_interval_mult(1) <= 2.5, "early spawn interval multiplier sped up (got %.2f)" % Director.early_spawn_interval_mult(1))
	_check(Director.CAVE_ARRIVAL_SECONDS <= 1.8, "cave reinforcement interval sped up (got %.2f)" % Director.CAVE_ARRIVAL_SECONDS)


func _check_live_world_pivot_flow() -> void:
	var flow = root.get_node("GameFlow")
	flow.active = false
	flow.world_start = "town"
	var world = WorldScene.instantiate()
	root.add_child(world)
	for _i in 1800:
		if world.controller != null and not world.bodies.is_empty():
			break
		await physics_frame
	var d = world.roguelite
	seed(31337)
	# Equip starter Gnarled Staff in town before entering the run so we test melee-only staff + first-spell RMB binding!
	var host_pid: int = world.controller.player_for_peer(1)
	_check(world.warband.fit_armory(host_pid, "main", "staff_makeshift", true).ok,
		"town armory equips starter Gnarled Staff")
	world.controller.refresh_gear(host_pid)
	d.start_run()
	world.warband.award_gold(9999)
	for _i in 6:
		await physics_frame
	var run = d.players[1]
	_check(run.weapon_id == "staff_makeshift", "run starts with Gnarled Staff")
	_check(not run.body.has_staff_cast() and not run.body.cast_staff_primary(world, Vector3.FORWARD),
		"Gnarled Staff has NO free spell on Floor 1 until player unlocks one")
	_check(run.available_skill_points() == 0 and run.skill_points_earned == 0,
		"new run starts with 0 Skill Points")

	# Direct tree spending still requires SP (never buys undiscovered nodes directly with gold)!
	var gold_before: int = world.warband.gold()
	var fail_buy: Dictionary = d.lectern_buy(1, "fire_power")
	_check(not bool(fail_buy.ok) and world.warband.gold() == gold_before,
		"cannot buy undiscovered skill node directly from tree even with 9999g")

	# Peddler sells Skill Points starting at 100g, doubling each buy (100 -> 200 -> 400 -> 800)!
	var peddler: Node3D = null
	for prop in d._props:
		if Props.prop_kind(prop) == Props.PEDDLER:
			peddler = prop
			break
	_check(peddler != null, "Floor 1 camp stands a Peddler")
	if peddler != null:
		run.body.global_position = peddler.global_position + Vector3(0, 0, 1.0)
		var p_ser := int(peddler.get_meta("serial"))
		var wares: Array = d.shop_wares_for(p_ser, 1)
		var sp_idx := -1
		for idx in wares.size():
			if str((wares[idx] as Dictionary).get("supply", "")) == "skill_point":
				sp_idx = idx
				break
		_check(sp_idx >= 0, "Peddler Supplies shelf stocks Skill Point ware")
		if sp_idx >= 0:
			var expected_prices := [100, 200, 400, 800]
			var gold_start: int = world.warband.gold()
			for step_i in expected_prices.size():
				var want_p: int = expected_prices[step_i]
				var cur_w: Dictionary = d.shop_wares_for(p_ser, 1)[sp_idx]
				_check(int(cur_w.price) == want_p and run.peddler_sp_price() == want_p,
					"Peddler SP purchase #%d costs exactly %dg (got %dg)" % [step_i + 1, want_p, int(cur_w.price)])
				var q: Dictionary = d.shop_quote(cur_w, 1)
				var bres: Dictionary = d.buy(p_ser, sp_idx, 1, q)
				_check(bool(bres.ok), "Peddler SP purchase #%d succeeds (%s)" % [step_i + 1, str(bres.get("message", ""))])
			_check(run.skill_points_bought == 4 and run.skill_points_earned == 4 and run.peddler_sp_price() == 1600,
				"4 Peddler SP buys bank +4 SP and double next price to 1600g (got %dg)" % run.peddler_sp_price())
			_check(world.warband.gold() == gold_start - (100 + 200 + 400 + 800),
				"4 Peddler SP buys spent exact 1500g (delta=%d)" % (gold_start - world.warband.gold()))
			# Reset purchased SP back to 0 earned for clean downstream chest/debt assertions (keep bought=4 to test snapshot!).
			run.skill_points_earned = 0

	# Stale +skill_points on gear grants 0 SP; instead gear grants +levels to random skills!
	var skill_ring := {
		"uid": "skill_ring_test", "slot": "ring", "set": -1, "item_id": "ring_blood",
		"name": "Runed Band", "level": 12, "rarity": "rare",
		"stats": {"skill_points": 2.0},
		"skill_bonus": {"fire_nova": 2},
	}
	run.armor["ring"] = skill_ring
	run.engine.set_worn(run.worn_all())
	run.apply_stats()
	_check(run.gear_skill_points() == 0 and run.available_skill_points() == 0,
		"items NEVER grant flat Skill Points even if a stale skill_points key is present")
	_check(run.effective_skill_level("fire_nova") == 2 and LecternTree.is_discovered("fire_nova", run.lectern_ranks, run._granted_skills(), run._gear_skill_bonuses()),
		"wearing +2 to Flame Nova ring grants Lv2 Flame Nova and unfogs it in the tree")
	# Give 2 earned SP (as if banked from Peddler/chests) to exercise spending on discovered nodes
	run.grant_skill_points(2)
	_check(run.available_skill_points() == 2, "earned SP grants 2 available Skill Points")
	# Still cannot buy UNDISCOVERED nodes with earned SP!
	_check(not bool(d.lectern_buy(1, "meteor").ok),
		"cannot bypass chest RNG by spending SP on undiscovered node")

	# Clear Floor 1 -> spawns FIRST SKILL CHEST guaranteeing 3 usable active skills (+1 SP inside chest)!
	d._free_mobs()
	d._clear_level()
	_check(run.skill_points_earned == 2 and run.available_skill_points() == 2,
		"regular Floor 1 clear puts its +1 SP inside the First Skill Chest (earned=2, avail=2)")
	var skill_chest: Node3D = null
	for prop in d._props:
		if Props.prop_kind(prop) == "chest" and str(Props.payload_of(prop).get("payout", "")) == Mods.PAYOUT_SKILLS:
			skill_chest = prop
	_check(skill_chest != null, "clearing Floor 1 spawns a personal First Skill Chest")
	var sc_payload := Props.payload_of(skill_chest)
	_check(str(sc_payload.get("chest_mode", "")) == LecternTree.CHEST_FIRST_SKILL,
		"Floor 1 Skill Chest runs in CHEST_FIRST_SKILL mode")
	var sc_serial := int(skill_chest.get_meta("serial"))
	var sc_offers: Array = d._offers_for(sc_serial, 1)
	_check(sc_offers.size() == 3, "Floor 1 First Skill Chest offers 3 RNG active skill choices")
	for sid in sc_offers:
		_check(str(LecternTree.NODES[str(sid)].kind) == "skill",
			"Floor 1 First Skill Chest option %s is a usable active skill" % str(sid))

	# Open Skill Chest modal & verify UI renders all 3 cards + View Tree + Skip button!
	run.body.global_position = skill_chest.global_position + Vector3(0, 0, 1.0)
	d._open_chest(sc_serial, run.body)
	await process_frame
	var hud = world.roguelite_hud
	_check(hud.draft_open() and hud.draft_count() == 3, "Skill Chest opens 3-card modal UI")
	_check(hud._gear_choice.find_child("SkipSkillChest", true, false) == null
		and hud._gear_choice.find_child("CloseSkillChest", true, false) != null,
		"Skill Chest modal forbids SP banking (no SkipSkillChest) and offers non-banking CloseSkillChest")
	_check(hud._gear_choice.find_child("ViewTreeBtn", true, false) != null, "Skill Chest modal has View My Tree [T] button")

	# Pick option 0 -> unlocks active skill, auto-binds onto RMB for Gnarled Staff, leaves gear SP untouched!
	var chosen_id := str(sc_offers[0])
	var unchosen_id := str(sc_offers[2])
	var gold_pre_pick: int = world.warband.gold()
	var pick_res: Dictionary = d.choose_draft(1, sc_serial, 0, chosen_id)
	_check(bool(pick_res.ok) and int(run.lectern_ranks.get(chosen_id, 0)) == 1
		and run.skill_points_earned == 3 and run.available_skill_points() == 2 and world.warband.gold() == gold_pre_pick,
		"picking First Skill Chest option discovers + grants rank 1, leaves banked SP intact, spends 0 gold")
	_check(run.body.skill_for_slot("rmb") == chosen_id and run.body.has_staff_cast(),
		"unlocking first active skill with Gnarled Staff auto-binds it to RMB (%s)" % run.body.skill_for_slot("rmb"))
	_check(not LecternTree.is_discovered(unchosen_id, run.lectern_ranks, run._granted_skills(), run._gear_skill_bonuses()),
		"unchosen Skill Chest card stays obscured until genuinely rolled & picked")
	_check(d._opened.has("chest"), "claiming Skill Chest unseals Floor 1 exit gate")

	# Open Personal Tree Viewer -> verifies canvas only lists discovered + 1-hop frontier!
	hud.open_lectern()
	await process_frame
	_check(hud.is_lectern_open(), "Tree Viewer opens cleanly")
	var canvas: LecternPanel.TreeCanvas = hud._lectern._canvas
	_check(canvas.visible_nodes.has(chosen_id) and str(canvas.node_vis[chosen_id]) == "discovered",
		"Tree Viewer canvas displays discovered node")
	_check(canvas.visible_nodes.size() < LecternTree.node_count() / 3,
		"Tree Viewer obscures the vast majority of the tree (%d / %d visible)" % [canvas.visible_nodes.size(), LecternTree.node_count()])
	hud.close_all()

	# Spending bonus gear SP ranks up an ALREADY discovered node (gold untouched!)
	if int(LecternTree.NODES[chosen_id].max_rank) > 1:
		var up_res: Dictionary = d.lectern_buy(1, chosen_id)
		_check(bool(up_res.ok) and int(run.lectern_ranks[chosen_id]) == 2
			and run.available_skill_points() == 1 and world.warband.gold() == gold_pre_pick,
			"extra gear SP ranks up already discovered node without spending gold")
	_check(not bool(d.lectern_refund(1, chosen_id).ok), "skill tree refunds are disabled")

	# Verify touching Floor 2 Skill Chest opens exit gates immediately, refuses SP banking,
	# and requires picking from the 3 presented choices!
	d._enter_level(2, 0, "wilderness", {}, null)
	d._free_mobs()
	d._clear_level()
	var sc2: Node3D = null
	for prop in d._props:
		if Props.prop_kind(prop) == "chest" and str(Props.payload_of(prop).get("payout", "")) == Mods.PAYOUT_SKILLS:
			sc2 = prop
	_check(sc2 != null, "clearing Floor 2 also spawns a Skill Chest")
	_check(not d._opened.has("chest"), "exit gates wait until a player touches a chest")
	run.body.global_position = sc2.global_position + Vector3(0, 0, 1.0)
	var sc2_serial := int(sc2.get_meta("serial"))
	d._open_chest(sc2_serial, run.body)
	var sp_before_skip: int = run.available_skill_points()
	var skip_res: Dictionary = d.skip_skill_chest(1, sc2_serial)
	_check(not bool(skip_res.ok) and run.available_skill_points() == sp_before_skip and d._opened.has("chest"),
		"touching Skill Chest opens exit gate immediately while banking SP via skip is refused")
	var sc2_offers: Array = d._offers_for(sc2_serial, 1)
	if not sc2_offers.is_empty():
		var sc2_pick: Dictionary = d.choose_draft(1, sc2_serial, 0, str(sc2_offers[0]))
		_check(bool(sc2_pick.ok) and run.available_skill_points() == sp_before_skip,
			"picking one of the 3 presented Skill Chest choices spends its point directly without banking")

	# Spend ALL banked SP, remove the +2 Flame Nova ring, and verify skill bonus cleanly drops to 0 without affecting SP!
	while run.available_skill_points() > 0 and int(run.lectern_ranks.get(chosen_id, 0)) < int(LecternTree.NODES[chosen_id].max_rank):
		d.lectern_buy(1, chosen_id)
	run.armor.erase("ring")
	run.engine.set_worn(run.worn_all())
	run.apply_stats()
	_check(run.effective_skill_level("fire_nova") == 0 and run.available_skill_points() == 0,
		"removing +2 Flame Nova ring cleanly removes the bonus skill levels without touching SP")

	# Boss floor clear stands TWO Skill Chests (1 standard + 1 Boss Ascension Upgrade Box = +2 SP total)!
	var earned_pre_boss: int = run.skill_points_earned
	d._enter_level(10, 0, "wilderness", {}, null)
	d.boss_level = true
	d._free_mobs()
	d._boss_fell = true
	d._clear_level()
	_check(run.skill_points_earned == earned_pre_boss,
		"Boss Floor 10 puts both Skill Points inside its 2 Skill Chests (no silent SP before opening)")
	var boss_skill_chests: Array[Node3D] = []
	var saw_boss_upgrade_box := false
	for prop in d._props:
		if Props.prop_kind(prop) == "chest" and str(Props.payload_of(prop).get("payout", "")) == Mods.PAYOUT_SKILLS:
			boss_skill_chests.append(prop)
			if str(Props.payload_of(prop).get("chest_mode", "")) == LecternTree.CHEST_BOSS_UPGRADE:
				saw_boss_upgrade_box = true
	_check(boss_skill_chests.size() == 2 and saw_boss_upgrade_box,
		"Boss Floor 10 spawns 2 Skill Chests including the Boss Ascension Upgrade Box (got %d)" % boss_skill_chests.size())
	for bsc in boss_skill_chests:
		run.body.global_position = bsc.global_position + Vector3(0, 0, 1.0)
		var bsc_ser := int(bsc.get_meta("serial"))
		d._open_chest(bsc_ser, run.body)
		var bsc_offers: Array = d._offers_for(bsc_ser, 1)
		_check(bsc_offers.size() == 3 and bool(d.choose_draft(1, bsc_ser, 0, str(bsc_offers[0])).ok),
			"Boss Skill Chest (%s) remains pickable even during gear SP debt" % str(Props.payload_of(bsc).get("label", "")))
	_check(run.skill_points_earned == earned_pre_boss + 2,
		"claiming both Boss Floor 10 Skill Chests grants +2 SP total (pre=%d, post=%d)" % [earned_pre_boss, run.skill_points_earned])

	# Check Risk Shrine 10% base chance + Portals tree scaling
	_check(is_equal_approx(Director.RISK_SHRINE_CHANCE, 0.10) and is_equal_approx(d.effective_risk_shrine_chance(), 0.10),
		"Risk Shrine base chance is 10%% (got %.2f)" % d.effective_risk_shrine_chance())
	run.lectern_ranks["portal_totem_call"] = 2
	run.lectern_ranks["portal_escalate"] = 2
	run.apply_stats()
	_check(is_equal_approx(d.effective_risk_shrine_chance(), 0.10 + 0.24 + 0.08),
		"Totem Beacon + Rift Escalation boost Risk Shrine chance from 10%% to 42%% (got %.2f)" % d.effective_risk_shrine_chance())
	run.lectern_ranks.erase("portal_totem_call")
	run.lectern_ranks.erase("portal_escalate")
	run.apply_stats()

	# Check portals & Risk Shrine spawn close to Peddler / Skill Tree (midway_point), never 30-68m away!
	var mid_pt: Vector3 = d.stage.midway_point()
	for prop in d._props:
		var pk := Props.prop_kind(prop)
		if pk == "portal" or pk == Props.RISK_SHRINE:
			var dist := Vector2(prop.global_position.x - mid_pt.x, prop.global_position.z - mid_pt.z).length()
			_check(dist <= 16.0, "%s spawns close to Peddler / Skill Tree (dist=%.1fm)" % [pk, dist])

	# Attunement toggle rules: refused before unlock, defaults to +1 Favor on unlock, persists in snapshot
	_check(not bool(d.set_practice_bias(1, "pyromancy", -1).ok),
		"cannot toggle practice bias before unlocking its Attunement node")
	_check(bool(run.discover_and_grant_node("fate_compass").ok),
		"can unlock Attunement starter fate_compass")
	_check(bool(run.discover_and_grant_node("attune_pyromancy").ok),
		"can unlock attune_pyromancy")
	_check(int(run.practice_bias.get("pyromancy", 0)) == 1,
		"unlocking an Attunement node defaults its practice bias to +1 (Favor)")
	_check(bool(d.set_practice_bias(1, "pyromancy", -1).ok) and int(run.practice_bias.get("pyromancy", 0)) == -1,
		"director.set_practice_bias switches unlocked practice to Suppress (-1)")
	_check(bool(d.set_practice_bias(1, "pyromancy", 0).ok) and int(run.practice_bias.get("pyromancy", 9)) == 0,
		"director.set_practice_bias switches unlocked practice to Neutral (0)")

	# Snapshot round-trip preserves skill_points_earned, skill_points_bought, practice_bias & lectern_ranks
	var snap: Dictionary = run.inventory_snapshot()
	var earned_snap: int = run.skill_points_earned
	var bought_snap: int = run.skill_points_bought
	run.skill_points_earned = 0
	run.skill_points_bought = 0
	run.practice_bias.clear()
	run.restore_inventory(snap)
	_check(run.skill_points_earned == earned_snap, "inventory snapshot preserves skill_points_earned")
	_check(run.skill_points_bought == bought_snap and bought_snap == 4 and run.peddler_sp_price() == 1600,
		"inventory snapshot preserves skill_points_bought & doubled Peddler SP price")
	_check(run.practice_bias.has("pyromancy") and int(run.practice_bias["pyromancy"]) == 0,
		"inventory snapshot preserves practice_bias")

	world.queue_free()
	await process_frame
