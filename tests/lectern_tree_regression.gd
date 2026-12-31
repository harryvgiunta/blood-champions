extends SceneTree
## Regression checks for the D2/PoE Lectern Skill & Passive Tree, Staff RMB
## active spells, PoE local vs global item modifiers, hotkeys, and layered procs.

const LecternTree = preload("res://scripts/roguelite/lectern_tree.gd")
const TreeNodeIcons = preload("res://scripts/roguelite/tree_node_icons.gd")
const Skills = preload("res://scripts/skills/skill_rules.gd")
const GearStats = preload("res://scripts/roguelite/gear_stats.gd")
const ArmorLoot = preload("res://scripts/roguelite/armor_loot.gd")
const AbilityRunner = preload("res://scripts/ability_runner.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const RunPlayer = preload("res://scripts/roguelite/run_player.gd")
const WarbandBody = preload("res://scripts/warband/warband_body.gd")
const ProcEngine = preload("res://scripts/roguelite/proc_engine.gd")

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
	_check_tree_integrity()
	_check_node_icons()
	_check_prereqs_and_costs()
	_check_refunds_and_keystones()
	_check_weapon_implicits_and_poe_stats()
	_check_archetype_smart_rolls_and_uniques()
	_check_forge_upgrades_and_reforge()
	_check_hotkeys_and_staff_rmb()
	_check_run_player_integration()
	print("LECTERN_TREE_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _check_tree_integrity() -> void:
	_check(LecternTree.BRANCHES.size() == 10 and LecternTree.BRANCHES.has("dual_wield")
		and LecternTree.BRANCHES.has("assassin")
		and LecternTree.BRANCHES.has("peddler") and LecternTree.BRANCHES.has("portals")
		and LecternTree.BRANCHES.has("attunement"),
		"expected 10 Lectern branches including Assassin, Dual Wield, Peddler, Portals, and Attunement")
	_check(LecternTree.NODES["fan_of_knives"].branch == "assassin"
		and LecternTree.NODES["ambush"].branch == "assassin"
		and LecternTree.NODES["ks_nightblade"].branch == "assassin",
		"Fan of Knives, Ambush, and Nightblade's Vow sit on the dedicated Assassin branch")
	_check(LecternTree.node_count() >= 165 and LecternTree.node_count() <= 185, "deduped unified skill tree has 165..185 distinct nodes (got %d)" % LecternTree.node_count())
	_check(LecternTree.keystone_count() >= 30, "tree preserves >= 30 keystones (got %d)" % LecternTree.keystone_count())
	_check(LecternTree.cross_branch_count() >= 12, "unified tree has >= 12 cross-branch combo prereq nodes (got %d)" % LecternTree.cross_branch_count())
	var by_branch: Dictionary = {}
	for id: String in LecternTree.NODES:
		var node: Dictionary = LecternTree.NODES[id]
		var b := str(node.branch)
		_check(LecternTree.BRANCHES.has(b), "node %s valid branch" % id)
		_check(node.has("pos") and node.pos is Vector2 and node.pos.is_finite(), "node %s has finite pos" % id)
		if not by_branch.has(b):
			by_branch[b] = []
		(by_branch[b] as Array).append(id)
		if str(node.kind) == "skill":
			_check(Skills.valid(str(node.skill)), "skill node %s exists in SkillRules" % id)
		var prereqs: Dictionary = node.prereqs
		for req_id: String in prereqs:
			_check(LecternTree.NODES.has(req_id), "node %s prereq %s exists" % [id, req_id])
	# Verify no two nodes in the same branch overlap right on top of each other.
	for b: String in by_branch:
		var ids: Array = by_branch[b]
		for i in ids.size():
			for j in range(i + 1, ids.size()):
				var p1: Vector2 = LecternTree.NODES[ids[i]].pos
				var p2: Vector2 = LecternTree.NODES[ids[j]].pos
				_check(p1.distance_to(p2) >= 75.0, "branch %s nodes %s & %s well separated (%.1f)" % [b, ids[i], ids[j], p1.distance_to(p2)])
	for sk in ["fireball", "fire_ray", "bone_spear", "summon_demon"]:
		_check(Skills.valid(sk), "active skill %s exists in SkillRules" % sk)
	_check(LecternTree.NODES.has("dual_wield") and LecternTree.NODES["dual_wield"].branch == "dual_wield",
		"Dual Wield unlock node sits in the dual_wield branch")
	_check(LecternTree.NODES.has("summon_demon") and LecternTree.NODES["summon_demon"].shape == "keystone"
		and LecternTree.NODES["summon_demon"].kind == "skill" and LecternTree.NODES["summon_demon"].branch == "necromancy",
		"Summon Demon is a Necromancy Keystone active skill")
	for notable_id in ["martial_sunder", "martial_2h_whirlwind", "mark_spellshot", "pyro_meteor_proc", "necro_corpse_proc", "vit_sky_leap",
			"necro_marrow_vessel", "immolated_creations",
			"shield_wall", "shield_ricochet", "shield_thorns_notable", "ks_aegis_juggernaut",
			"pyro_overheat",
			"peddler_haggle", "peddler_reroll_cut", "peddler_more_gear", "peddler_more_weapons", "peddler_free_roll",
			"ks_guild_charter", "ks_royal_vault", "ks_golden_anvil",
			"portal_totem_call", "portal_arena_call", "portal_escalate", "portal_chest_grade", "portal_extra_chest",
			"ks_shrine_keeper", "ks_rift_overlord", "ks_blood_sovereign",
			"fate_compass", "ks_fate_weaver",
			"attune_pyromancy", "attune_necromancy", "attune_martial", "attune_dual_wield",
			"attune_marksman", "attune_assassin", "attune_vitality", "attune_peddler", "attune_portals",
			"assassin_poise", "ks_nightblade",
			"combo_pyro_plague", "combo_shadow_reaper", "combo_tempest_volley", "combo_bulwark_titan", "combo_gilded_warlord", "combo_battle_mage"]:
		_check(LecternTree.NODES.has(notable_id), "power-spike/peddler/portals node %s exists in tree" % notable_id)
	_check(LecternTree.NODES["immolated_creations"].branch == "necromancy"
		and LecternTree.NODES["immolated_creations"].shape == "keystone"
		and is_equal_approx(float(LecternTree.NODES["immolated_creations"].per_rank.get("minion_immolation", 0.0)), 0.20),
		"Immolated Creations is a Necromancy Keystone granting 20% minion health/s burn")
	# Knee-diminishing-return curve: exact linear below knee, smoothly bounded above knee.
	_check(is_equal_approx(ProcEngine.diminish(0.50, 0.65, 1.25), 0.50),
		"ProcEngine.diminish is 100%% linear below the knee")
	_check(ProcEngine.diminish(10.0, 0.65, 1.25) < 1.90 and ProcEngine.diminish(10.0, 0.65, 1.25) > 1.70,
		"ProcEngine.diminish smoothly caps extreme stacks below knee + extra_cap")
	_check(ProcEngine.diminish(-0.25, 0.65, 1.25) == -0.25,
		"ProcEngine.diminish preserves negative penalties linearly")
	# Bone Spear cooldown rebalance (+2s CD -> 2.70s at Lv1, scales down per level)
	_check(is_equal_approx(Skills.cooldown("bone_spear", 1), 2.70)
		and Skills.cooldown("bone_spear", 5) < Skills.cooldown("bone_spear", 1)
		and Skills.cooldown("bone_spear", 10) >= 0.85,
		"Bone Spear has 2.70s base CD and scales slightly lower per level (Lv1=%.2f, Lv5=%.2f)" % [
			Skills.cooldown("bone_spear", 1), Skills.cooldown("bone_spear", 5)])


func _check_node_icons() -> void:
	var seen_figs := {}
	var dup_figs := 0
	var missing_plates := 0
	var missing_emblems := 0
	var blank_icons := 0
	for id: String in LecternTree.NODES:
		var node: Dictionary = LecternTree.NODES[id]
		var plate := TreeNodeIcons.icon(id)
		var emb := TreeNodeIcons.emblem(id)
		if plate == null:
			missing_plates += 1
			printerr("MISSING PLATE ICON: " + id)
		else:
			var img := plate.get_image()
			if img == null or img.get_width() < 96 or img.is_empty():
				blank_icons += 1
		if emb == null:
			missing_emblems += 1
			printerr("MISSING EMBLEM ICON: " + id)
		else:
			var eimg := emb.get_image()
			if eimg == null or eimg.get_width() < 96 or eimg.is_empty():
				blank_icons += 1
		if str(node.get("kind", "")) != "skill":
			var fig := TreeNodeIcons._node_figure(id)
			if fig.is_empty():
				missing_plates += 1
			elif seen_figs.has(fig):
				dup_figs += 1
				printerr("DUPLICATE NODE ICON SVG: %s and %s" % [str(seen_figs[fig]), id])
			else:
				seen_figs[fig] = id
	_check(missing_plates == 0 and missing_emblems == 0 and blank_icons == 0,
		"all %d skill tree nodes rasterize non-blank plate & emblem icons (missing_p=%d missing_e=%d blank=%d)" % [
			LecternTree.node_count(), missing_plates, missing_emblems, blank_icons])
	_check(dup_figs == 0 and seen_figs.size() >= 135,
		"every passive/notable/combo/attunement/keystone node has unique bespoke SVG artwork (unique=%d dups=%d)" % [
			seen_figs.size(), dup_figs])


func _check_refunds_and_keystones() -> void:
	var ranks := {"fireball": 1, "fire_nova": 1}
	_check(not LecternTree.can_refund("fireball", ranks), "skill choices are permanent (no gold refunds)")
	_check(not LecternTree.can_refund("fire_nova", ranks), "cannot refund leaf node fire_nova either")
	_check(LecternTree.gold_cost("fire_nova", 0) == 0 and LecternTree.refund_value("fire_nova", 1) == 0,
		"gold cannot price or refund skill points")
	_check(LecternTree.NODES["ks_glass_pyre"].shape == "keystone", "Glass Pyre is a keystone")
	_check(LecternTree.NODES["ks_storm_shafts"].shape == "keystone", "Storm of Shafts is a keystone")
	_check(LecternTree.NODES["ks_midas"].shape == "keystone", "Midas Touch is a keystone")


func _check_archetype_smart_rolls_and_uniques() -> void:
	_check(ArmorLoot.UNIQUES.size() >= 15, "at least 15 Chase Uniques authored (got %d)" % ArmorLoot.UNIQUES.size())
	var unique_ids: Array[String] = []
	for urow in ArmorLoot.UNIQUES:
		unique_ids.append(str(urow.id))
	_check("skyborn_striders" in unique_ids and "emberdraw" in unique_ids and "cyclone_cleaver" in unique_ids
		and "pyre_reliquary" in unique_ids and "aegis_bastion" in unique_ids and "ricochet_buckler" in unique_ids,
		"Skyborn Striders, Emberdraw, Cyclone Cleaver, Pyre Reliquary, and Chase Unique Shields exist")
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	# Legendary boots guarantee trigger_fly_on_jump in their rolled stats.
	var leg_boots := {"slot": "feet", "item_id": "armor_leather_feet", "set": 0, "level": 5, "name": "Boots", "stats": {}}
	GearStats.roll_into(leg_boots, rng, 6, 5)
	_check(float(leg_boots.stats.get("trigger_fly_on_jump", 0.0)) >= 0.05,
		"Legendary boots roll >=5%% chance to trigger Fly on jump (got %.3f)" % float(leg_boots.stats.get("trigger_fly_on_jump", 0.0)))
	var fly_txt := "\n".join(GearStats.lines(leg_boots.stats, leg_boots))
	_check("chance on jump to trigger Fly" in fly_txt, "GearStats formats trigger_fly_on_jump cleanly (%s)" % fly_txt)
	var staff_rolled_phys_or_as := false
	for _i in 24:
		var st := ArmorLoot.roll_weapon(rng, 5, 2, "staff_fire", 1)
		_check(not GearStats.weapon_phys_line("staff_fire", st).is_empty(), "fire staff displays physical damage line")
		if st.stats.has("local_phys_flat") or st.stats.has("local_phys_pct") or st.stats.has("local_attack_speed") or st.stats.has("attack_mult"):
			staff_rolled_phys_or_as = true
		_check(not st.stats.has("arrow_damage_mult"), "fire staff never rolls dead arrow_damage_mult")
		if st.has("skill_bonus"):
			for sk: String in st.skill_bonus:
				_check(sk in GearStats.WEAPON_POOL_BY_ARCH["staff"].fire_skills, "staff_fire rolls fire skill bonus (%s)" % sk)
		var bw := ArmorLoot.roll_weapon(rng, 5, 2, "bow_recurve", 1)
		_check(not bw.stats.has("fire_damage_mult") and not bw.stats.has("spell_damage_mult"), "bow never rolls dead spell filler")
	_check(staff_rolled_phys_or_as, "staves can roll physical damage & attack speed modifiers")
	var pivot := ArmorLoot.roll_pivot_weapon(rng, 4, 1, "hatchet_makeshift", true, 2)
	_check(GearStats.archetype_of(str(pivot.item_id)) != "melee", "pivot weapon from hatchet chooses non-melee archetype (%s)" % str(pivot.item_id))
	_check(str(pivot.rarity) in ["epic", "legendary", GearStats.RARITY_UNIQUE], "forced high pivot is epic/legendary/unique (%s)" % str(pivot.rarity))


func _check_forge_upgrades_and_reforge() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 555
	var wep := ArmorLoot.roll_weapon(rng, 2, 1, "bow_short", 0)
	var flat0 := float(wep.stats.get("local_phys_flat", 0.0))
	for lv in GearStats.MAX_UPGRADE:
		_check(GearStats.upgrade_cost(wep) == int(GearStats.UPGRADE_COSTS[lv]), "upgrade cost matches curve at +%d" % lv)
		_check(GearStats.upgrade_weapon(wep), "upgrade succeeds at +%d" % lv)
	_check(GearStats.upgrade_level(wep) == GearStats.MAX_UPGRADE, "weapon reaches +5 max")
	_check(GearStats.upgrade_cost(wep) < 0, "maxed weapon reports no further upgrade cost")
	_check(float(wep.stats.get("local_phys_flat", 0.0)) > flat0 + 10.0, "upgrades materially raise local phys flat")
	_check(GearStats.display_name(wep).ends_with("+5"), "display_name appends +5")
	_check(GearStats.reforge_weapon(wep, rng), "reforge succeeds on non-unique weapon")
	_check(GearStats.upgrade_level(wep) == GearStats.MAX_UPGRADE, "reforge preserves +5 upgrade level")
	var u := ArmorLoot.roll_unique(rng, 4, "", true)
	_check(not GearStats.reforge_weapon(u, rng), "uniques cannot be reforged")
	_check(GearStats.upgrade_weapon(u), "uniques CAN still be forged to +1!")


func _check_prereqs_and_costs() -> void:
	var ranks := {}
	_check(not LecternTree.can_buy("meteor", ranks), "meteor locked initially")
	ranks["fireball"] = 1
	_check(LecternTree.can_buy("fire_nova", ranks), "fire_nova unlocked after fireball")
	_check(LecternTree.can_buy("fire_ray", ranks), "fire_ray unlocked after fireball")
	ranks["fire_nova"] = 1
	_check(not LecternTree.can_buy("meteor", ranks), "meteor still locked with only fire_nova")
	ranks["fire_ray"] = 1
	_check(LecternTree.can_buy("meteor", ranks), "meteor unlocked once both fire_nova and fire_ray owned")

	# Ember Staff granted Fireball satisfies Flame Nova / Fire Ray prereq!
	var staff_granted := LecternTree.weapon_grants("staff_fire")
	_check(LecternTree.can_buy("fire_nova", {}, staff_granted), "Ember Staff Lv1 Fireball unlocks fire_nova prereq")
	_check(LecternTree.can_buy("fire_ray", {}, staff_granted), "Ember Staff Lv1 Fireball unlocks fire_ray prereq")

	# Extra Jump Lv5 -> Fly
	var jump_ranks := {"extra_jump": 4}
	_check(not LecternTree.can_buy("fly", jump_ranks), "fly locked at extra_jump Lv4")
	var missing := LecternTree.missing_prereqs("fly", jump_ranks)
	_check(missing.size() == 1 and missing[0].contains("Lv5"), "fly missing prereq mentions Lv5")
	jump_ranks["extra_jump"] = 5
	_check(LecternTree.can_buy("fly", jump_ranks), "fly unlocked at extra_jump Lv5")

	# Gold cost disabled (skill points only)
	_check(LecternTree.gold_cost("fireball", 0) == 0 and LecternTree.gold_cost("fireball", 2) == 0,
		"gold cannot buy skill nodes (gold_cost == 0)")


func _check_weapon_implicits_and_poe_stats() -> void:
	var fire_imp := LecternTree.weapon_implicit("staff_fire")
	_check(is_equal_approx(float(fire_imp.stats.fire_damage_mult), 0.10), "staff_fire grants +10% fire dmg")
	_check(int(fire_imp.grants.fireball) == 1, "staff_fire grants Lv1 fireball")
	_check(LecternTree.weapon_default_rmb("staff_fire") == "fireball", "staff_fire default RMB is fireball")

	var bone_imp := LecternTree.weapon_implicit("staff_bone")
	_check(is_equal_approx(float(bone_imp.stats.spell_damage_mult), 0.10), "staff_bone grants +10% spell dmg")

	# Held weapon -> natural initial Lectern skill tree branch & default node
	_check(LecternTree.branch_for_weapon("staff_fire") == "pyromancy", "staff_fire opens Pyromancy")
	_check(LecternTree.branch_for_weapon("staff_bone") == "necromancy", "staff_bone opens Necromancy")
	for wid in ["bow_twig", "bow_short", "bow_recurve", "bow_long", "xbow_heavy", "xbow_auto"]:
		_check(LecternTree.branch_for_weapon(wid) == "marksman", "%s opens Marksman" % wid)
	for wid in ["dagger_ironwood", "dagger_iron", "dagger_throwing"]:
		_check(LecternTree.branch_for_weapon(wid) == "assassin", "%s opens Assassin" % wid)
	for wid in ["sword_makeshift", "sword_short", "sword_arming", "sword_great",
			"hatchet_makeshift", "throwing_axe", "javelin_iron"]:
		_check(LecternTree.branch_for_weapon(wid) == "martial", "%s opens Martial" % wid)
	for wid in ["staff_fire", "staff_bone", "bow_twig", "dagger_ironwood", "sword_makeshift", "hatchet_makeshift", ""]:
		var b := LecternTree.branch_for_weapon(wid)
		var dn := LecternTree.default_node_for_weapon(wid)
		_check(LecternTree.NODES.has(dn) and str(LecternTree.NODES[dn].branch) == b,
			"default node %s for %s belongs to branch %s" % [dn, wid, b])
	_check(int(bone_imp.grants.bone_spear) == 1, "staff_bone grants Lv1 bone_spear")
	_check(int(bone_imp.grants.get("raise_dead", 0)) == 1, "staff_bone grants Lv1 raise_dead so Necromancers start with skeletons")
	_check(LecternTree.weapon_default_rmb("staff_bone") == "bone_spear", "staff_bone default RMB is bone_spear")
	_check(LecternTree.weapon_default_f("staff_bone") == "raise_dead", "staff_bone default F is raise_dead")
	# Architectural invariant: AbilityRules and LecternTree must ALWAYS agree on every staff's default spell!
	for staff_id: String in AbilityRules.STAFF_ITEMS:
		_check(LecternTree.weapon_default_rmb(staff_id) == AbilityRules.default_starter_for_item(staff_id, AbilityRules.TYPE_STAFF),
			"single source of truth: LecternTree and AbilityRules agree on %s starter (%s)" % [
				staff_id, LecternTree.weapon_default_rmb(staff_id)])

	# PoE local vs global separation
	var sword := {
		"slot": GearStats.WEAPON_SLOT,
		"item_id": "sword_short",
		"level": 3,
		"name": "Tempered Shortsword",
		"stats": {
			"local_phys_flat": 7.0,
			"local_phys_pct": 0.25,
			"local_attack_speed": 0.10,
			"local_crit_chance": 0.08,
			"fire_damage_mult": 0.15,
			"luck": 2.0,
		},
		"grants": {"fireball": 1},
		"skill_bonus": {"fireball": 2},
	}
	var worn := {"main": sword}
	var globals := GearStats.total(worn)
	var locals := GearStats.local_stats(sword)
	_check(not globals.has("local_phys_flat") and not globals.has("local_phys_pct"), "local weapon mods excluded from global total")
	_check(is_equal_approx(float(globals.get("fire_damage_mult", 0.0)), 0.15), "global fire dmg kept in total")
	_check(is_equal_approx(float(globals.get("luck", 0.0)), 2.0), "luck moved to gear total")
	_check(is_equal_approx(float(locals.get("local_phys_flat", 0.0)), 7.0), "local_phys_flat extracted")
	_check(is_equal_approx(float(locals.get("local_phys_pct", 0.0)), 0.25), "local_phys_pct extracted")
	var eff := LecternTree.effective_skill_rank("fireball", {}, GearStats.granted_skills(worn), GearStats.skill_bonuses(worn))
	_check(eff == 3, "Grants Lv1 + +2 to Fireball = Lv3 (got %d)" % eff)
	# +1 to Soul Harvest on ANY item grants & unlocks Soul Harvest even without prerequisites or Lectern ranks!
	var sh_ring := {"slot": "ring", "item_id": "ring_blood", "name": "Harvest Band", "stats": {}, "skill_bonus": {"soul_harvest": 1}}
	var sh_bonuses := GearStats.skill_bonuses({"ring": sh_ring})
	_check(LecternTree.is_skill_unlocked("soul_harvest", {}, {}, sh_bonuses)
		and LecternTree.effective_skill_rank("soul_harvest", {}, {}, sh_bonuses) == 1,
		"+1 to Soul Harvest on an item unlocks and grants Lv1 Soul Harvest without prerequisites")
	# +1 to all skills alone does NOT unlock every unowned spell, only specific +N skill bonuses do.
	_check(not LecternTree.is_skill_unlocked("meteor", {}, {}, {"all_skills": 1})
		and LecternTree.effective_skill_rank("meteor", {}, {}, {"all_skills": 1}) == 0,
		"+1 to all skills alone does not unlock unowned spells")
	_check(LecternTree.effective_skill_rank("soul_harvest", {}, {}, {"soul_harvest": 1, "all_skills": 2}) == 3,
		"+1 to Soul Harvest + +2 to all skills = Lv3 Soul Harvest")

	var text := "\n".join(GearStats.lines(sword.stats, sword))
	_check(text.contains("(local)"), "GearStats.lines labels local modifiers")
	_check(text.contains("Grants Lv1 Fireball"), "GearStats.lines displays granted skills")
	_check(text.contains("+2 to Fireball"), "GearStats.lines displays +N to skill")
	_check(GearStats.sell_price(sword) >= 30, "sell_price produces meaningful gold value")

	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var rolled_staff := ArmorLoot.roll_weapon(rng, 2, 1, "staff_fire", 1)
	_check(rolled_staff.slot == GearStats.WEAPON_SLOT, "roll_weapon uses main slot")
	_check(int(rolled_staff.grants.get("fireball", 0)) == 1, "rolled staff_fire preserves Fireball grant")
	_check(float(rolled_staff.stats.get("fire_damage_mult", 0.0)) >= 0.10, "rolled staff_fire preserves +10% fire dmg")

	# Melee class implicits: axes grant Lv1 Throw + 10% throw proc; swords/daggers/blunt/greatsword carry class bonuses.
	for axe_id: String in ["hatchet_makeshift", "axe_makeshift", "throwing_axe"]:
		var axe_imp := LecternTree.weapon_implicit(axe_id)
		_check(is_equal_approx(float(axe_imp.stats.get("axe_throw_chance", 0.0)), 0.10),
			"%s implicit has 10%% axe throw proc chance" % axe_id)
		_check(int(axe_imp.grants.get("throw", 0)) == 1 and LecternTree.weapon_default_f(axe_id) == "throw",
			"%s implicitly grants Lv1 Throw and defaults F to throw" % axe_id)
		var rolled_axe := ArmorLoot.roll_weapon(rng, 2, 1, axe_id, 1)
		var axe_lines := "\n".join(GearStats.lines(rolled_axe.stats, rolled_axe))
		_check("Grants Lv1 Throw" in axe_lines and "+10% chance on hit to throw axe" in axe_lines,
			"rolled %s card displays Throw grant and 10%% throw proc (%s)" % [axe_id, axe_lines])
	_check(float(LecternTree.weapon_implicit("sword_short").stats.get("crit_chance", 0.0)) > 0.0,
		"1H swords carry native crit/melee implicit")
	_check(float(LecternTree.weapon_implicit("dagger_ironwood").stats.get("local_crit_chance", 0.0)) > 0.0,
		"daggers carry native local crit implicit")
	_check(float(LecternTree.weapon_implicit("sword_great").stats.get("melee_reach", 0.0)) > 0.0,
		"greatsword carries native reach implicit")
	_check(float(LecternTree.weapon_implicit("club_makeshift").stats.get("knockback_mult", 0.0)) > 0.0,
		"clubs carry native knockback implicit")


func _check_hotkeys_and_staff_rmb() -> void:
	var body := WarbandBody.new()
	root.add_child(body)
	body.rig.set_weapon("sword")
	body.rig.set_staff(0, true)
	body.rig.held_main_id = "staff_fire"
	_check(body.skill_for_slot("rmb") == "fireball", "staff_fire falls back to fireball on RMB")
	body.bind_skill_slot("1", "meteor")
	body.bind_skill_slot("2", "fire_nova")
	body.bind_skill_slot("3", "fire_ray")
	body.bind_skill_slot("4", "fly")
	_check(body.skill_for_slot("1") == "meteor", "slot 1 bound to meteor")
	_check(body.skill_for_slot("2") == "fire_nova", "slot 2 bound to fire_nova")
	_check(body.skill_for_slot("3") == "fire_ray", "slot 3 bound to fire_ray")
	_check(body.skill_for_slot("4") == "fly", "slot 4 bound to fly")
	# Swapping an already-bound skill between two hotbar boxes swaps cleanly without duplicates or clearing active buffs!
	body.ember_edge.left = 5.0
	body.bind_skill_slot("f", "ember_edge")
	body.bind_skill_slot("g", "raise_dead")
	var swapped_from := body.swap_or_bind_skill_slot("2", "ember_edge")
	_check(swapped_from == "f" and body.skill_for_slot("2") == "ember_edge"
		and body.skill_for_slot("f") == "fire_nova" and body.ember_edge.left > 4.0,
		"swap_or_bind_skill_slot swaps F and 2 cleanly without dropping active ember_edge buff")
	# Swapping staff RMB with slot 1 swaps cleanly without duplicating Fireball
	var swapped_rmb := body.swap_or_bind_skill_slot("rmb", "meteor")
	_check(swapped_rmb == "1" and body.skill_for_slot("rmb") == "meteor" and body.skill_for_slot("1") == "fireball",
		"swap_or_bind_skill_slot swaps staff RMB with slot 1 without duplicating native spell")
	# Clearing a slot empties only that slot
	body.swap_or_bind_skill_slot("4", "")
	_check(body.skill_for_slot("4").is_empty() and body.skill_for_slot("3") == "fire_ray",
		"swap_or_bind_skill_slot clears a single hotbar slot cleanly")
	body.queue_free()


func _check_run_player_integration() -> void:
	var rp := RunPlayer.new()
	rp.engine = ProcEngine.new(99, 1)
	rp.set_weapon("staff_fire")
	rp.ensure_weapon_piece()
	rp.engine.set_worn(rp.worn_all())
	rp.apply_stats()
	_check(is_equal_approx(rp.engine.stat("fire_damage_mult"), 0.10), "plain starter staff_fire adds +10% fire dmg")
	_check(rp.effective_skill_level("fireball") == 1, "plain starter staff_fire grants Lv1 fireball")
	_check(rp.is_skill_unlocked("fireball"), "fireball unlocked by starter staff_fire")

	rp.grant_skill_points(3)
	var buy1 := rp.discover_and_grant_node("fire_nova")
	_check(bool(buy1.ok), "can discover fire_nova via Skill Chest using starter Ember Staff fireball prereq")
	var buy_meteor_fail := rp.discover_and_grant_node("meteor")
	_check(not bool(buy_meteor_fail.ok), "cannot learn meteor without fire_ray")
	var buy2 := rp.discover_and_grant_node("fire_ray")
	_check(bool(buy2.ok), "can discover fire_ray via Skill Chest")
	var buy_meteor_ok := rp.discover_and_grant_node("meteor")
	_check(bool(buy_meteor_ok.ok), "can discover meteor once both prereqs met")
	_check(rp.available_skill_points() == 3, "Skill Chest discoveries carry their own +1 SP and leave banked 3 SP intact")
	_check(bool(rp.spend_skill_node("fire_nova").ok) and bool(rp.spend_skill_node("fire_ray").ok)
		and bool(rp.spend_skill_node("meteor").ok), "can spend banked SP to rank up discovered nodes")
	_check(rp.available_skill_points() == 0, "spending 3 banked SP drops available SP to 0")

	# Local weapon stats flow into fire_plan & melee_swing
	rp.weapon_piece = {
		"slot": GearStats.WEAPON_SLOT,
		"item_id": "sword_short",
		"stats": {"local_phys_flat": 10.0, "local_phys_pct": 0.50, "local_attack_speed": 0.20, "local_crit_chance": 0.10},
	}
	rp.weapon_id = "sword_short"
	rp.apply_stats()
	_check(is_equal_approx(rp.local_phys_flat(), 10.0), "run_player local_phys_flat")
	_check(is_equal_approx(rp.local_phys_pct(), 0.50), "run_player local_phys_pct")
	var swing := rp.melee_swing(Vector3.FORWARD, "right", true)
	_check(is_equal_approx(float(swing.damage_add), 10.0), "melee_swing carries local_phys_flat")
	_check(float(swing.damage_scale) >= 1.49, "melee_swing scales by local_phys_pct")
	var shot := rp.fire_plan(Vector3.ZERO, Vector3.FORWARD, true)
	_check(is_equal_approx(float(shot.damage_add), 10.0), "fire_plan carries local_phys_flat")
	_check(float(shot.damage_scale) >= 1.49, "fire_plan scales by local_phys_pct")

	# Minion modifier pool (GearStats, ModCatalog, ProcEngine, LecternTree, ArmorLoot)
	var minion_lines := "\n".join(GearStats.lines({
		"minion_damage_mult": 0.25, "minion_duration_mult": 0.30, "minion_life_mult": 0.40}))
	_check("Minions deal +25% more damage" in minion_lines
		and "Minions last +30% longer" in minion_lines
		and "Minions have +40% more life" in minion_lines,
		"GearStats formats all three minion modifiers cleanly")
	var mrng := RandomNumberGenerator.new()
	mrng.seed = 9091
	var saw_dmg := false
	var saw_dur := false
	var saw_life := false
	for _k in 60:
		var bone := ArmorLoot.roll_weapon(mrng, 4, 2, "staff_bone", 2)
		if bone.stats.has("minion_damage_mult"): saw_dmg = true
		if bone.stats.has("minion_duration_mult"): saw_dur = true
		if bone.stats.has("minion_life_mult"): saw_life = true
	_check(saw_dmg and saw_dur and saw_life,
		"staff_bone rolls minion_damage_mult, minion_duration_mult, and minion_life_mult from the gear pool")
	rp.weapon_id = "staff_bone"
	rp.weapon_piece = {
		"slot": GearStats.WEAPON_SLOT, "item_id": "staff_bone",
		"stats": {"minion_damage_mult": 0.30, "minion_duration_mult": 0.25, "minion_life_mult": 0.40},
	}
	rp.lectern_ranks["necro_lord_banner"] = 1
	rp.engine.set_lectern(LecternTree.stat_totals(rp.lectern_ranks))
	rp.engine.set_worn(rp.worn_all())
	rp.apply_stats()
	_check(is_equal_approx(rp.engine.stat("minion_damage_mult"), 0.50)
		and is_equal_approx(rp.engine.stat("minion_duration_mult"), 0.40)
		and is_equal_approx(rp.engine.stat("minion_life_mult"), 0.65),
		"ProcEngine sums minion damage, duration, and life modifiers across gear and Lectern passives")
	# Minion-life stacking path & Immolated Creations cross-branch prereq chain (Necro + Pyro) + ProcEngine stats
	var immo_ranks := {}
	_check(not LecternTree.can_buy("immolated_creations", immo_ranks), "Immolated Creations locked without prereq path")
	immo_ranks["necro_marrow_vessel"] = 1
	_check(not LecternTree.can_buy("immolated_creations", immo_ranks), "Immolated Creations also requires Charred Marrow (Pyro)")
	immo_ranks["pyro_burn"] = 1
	_check(LecternTree.can_buy("immolated_creations", immo_ranks), "Undying Vessels + Charred Marrow unlocks Immolated Creations")
	immo_ranks["immolated_creations"] = 1
	rp.lectern_ranks = immo_ranks.duplicate()
	rp.engine.set_lectern(LecternTree.stat_totals(rp.lectern_ranks))
	rp.engine.set_worn({})
	rp.apply_stats()
	_check(is_equal_approx(rp.engine.stat("minion_immolation"), 0.20)
		and is_equal_approx(rp.engine.stat("minion_life_mult"), 0.22)
		and is_equal_approx(rp.engine.stat("minion_duration_mult"), 0.10),
		"Minion-life build path feeds minion_immolation, minion_life_mult, and minion_duration_mult into ProcEngine")
	var immo_fmt := "\n".join(GearStats.lines({"minion_immolation": 0.20}))
	_check("20%" in immo_fmt and "max life/sec" in immo_fmt,
		"GearStats formats minion_immolation cleanly (%s)" % immo_fmt)
	# Shield build path, shield implicits, shield rolling, and passive block capping
	var sh_ranks := {}
	_check(not LecternTree.can_buy("shield_ricochet", sh_ranks), "Shield Ricochet locked without Bulwark Stance")
	sh_ranks["shield_wall"] = 2
	_check(LecternTree.can_buy("shield_ricochet", sh_ranks), "Bulwark Stance unlocks Shield Ricochet")
	sh_ranks["shield_ricochet"] = 1
	_check(LecternTree.can_buy("shield_thorns_notable", sh_ranks), "Shield Ricochet unlocks Spiked Boss")
	sh_ranks["shield_thorns_notable"] = 2
	_check(LecternTree.can_buy("ks_aegis_juggernaut", sh_ranks), "Spiked Boss unlocks Living Fortress")
	sh_ranks["ks_aegis_juggernaut"] = 1
	var sh_rng := RandomNumberGenerator.new()
	sh_rng.seed = 7771
	var rolled_shield := ArmorLoot.roll_shield(sh_rng, 5, 2, "shield_kite", 1, 2)
	_check(str(rolled_shield.slot) == GearStats.SHIELD_SLOT and str(rolled_shield.item_id) == "shield_kite"
		and float(rolled_shield.stats.get("passive_block_chance", 0.0)) >= 0.23,
		"roll_shield produces an off-hand shield combining implicit + rolled passive_block_chance")
	rp.weapon_id = "sword_short"
	rp.weapon_piece = {"slot": GearStats.WEAPON_SLOT, "item_id": "sword_short", "stats": {}}
	rp.off_weapon_id = "shield_kite"
	rp.off_weapon_piece = rolled_shield
	rp.lectern_ranks = sh_ranks.duplicate()
	rp.engine.set_lectern(LecternTree.stat_totals(rp.lectern_ranks))
	rp.engine.set_worn(rp.worn_all())
	rp.apply_stats()
	_check(rp.has_shield_equipped() and rp.has_active_offhand()
		and rp.engine.stat("passive_block_chance") >= 0.55 and rp.engine.stat("passive_block_chance") <= 0.75
		and rp.engine.stat("shield_thorns") >= 89.0
		and rp.engine.stat("block_heal_flat") >= 6.0
		and rp.engine.stat("shield_damage_mult") >= 0.50,
		"Shield + Martial Bulwark path sums passive block (capped <=75%%), thorns, block heal, and shield damage")
	# Overheat upgrade after Ember Edge: prereq, 10 max ranks, 5 + 2*(lv-1) top stacks
	_check(not LecternTree.can_buy("pyro_overheat", {}), "Overheat locked without Ember Edge")
	_check(LecternTree.can_buy("pyro_overheat", {"ember_edge": 1})
		and int(LecternTree.NODES["pyro_overheat"].max_rank) == 10
		and str(LecternTree.NODES["pyro_overheat"].branch) == "pyromancy",
		"Overheat unlocks directly after Ember Edge on Pyromancy with 10 total ranks")
	rp.lectern_ranks = {"ember_edge": 1, "pyro_overheat": 1}
	rp.engine.set_lectern(LecternTree.stat_totals(rp.lectern_ranks))
	rp.apply_stats()
	_check(rp.overheat_level() == 1 and rp.overheat_max_stacks() == 5,
		"Overheat Lv1 starts with 5 max stacks (got %d)" % rp.overheat_max_stacks())
	rp.lectern_ranks["pyro_overheat"] = 3
	rp.engine.set_lectern(LecternTree.stat_totals(rp.lectern_ranks))
	rp.apply_stats()
	_check(rp.overheat_level() == 3 and rp.overheat_max_stacks() == 9,
		"Overheat Lv3 adds +2 top stacks per level -> 9 max stacks (got %d)" % rp.overheat_max_stacks())
	rp.lectern_ranks["pyro_overheat"] = 10
	rp.engine.set_lectern(LecternTree.stat_totals(rp.lectern_ranks))
	rp.apply_stats()
	_check(rp.overheat_level() == 10 and rp.overheat_max_stacks() == 23,
		"Overheat Lv10 reaches 23 max stacks (got %d)" % rp.overheat_max_stacks())

	# 2H Spiked Maces + The Screaming Meatball Keystone + Chase Unique "The Gravemaw"
	const WeaponArt = preload("res://scripts/weapon_art.gd")
	const ArmoryExhibits = preload("res://scripts/warband/armory_exhibits.gd")
	const InventoryArt = preload("res://scripts/ui/inventory_art.gd")
	const ItemPassives = preload("res://scripts/item_passives.gd")
	const State = preload("res://scripts/player_state.gd")
	for mace_id: String in ["mace_iron", "mace_maul"]:
		_check(State.ITEMS.has(mace_id) and str(State.ITEMS[mace_id].category) == "2h",
			"%s registered as a two-handed weapon in catalog" % mace_id)
		_check(ItemPassives.class_of(State.ITEMS[mace_id]) == "blunt",
			"%s resolves to blunt weapon class" % mace_id)
		_check(GearStats.archetype_of(mace_id) == "melee" and ArmorLoot.WEAPON_POOL.has(mace_id),
			"%s is in melee archetype and weapon loot pool" % mace_id)
		var m_mesh := WeaponArt.model(mace_id)
		_check(m_mesh != null and m_mesh.get_surface_count() >= 3 and m_mesh.get_aabb().position.z < -1.1,
			"%s synthesizes 3D spiked mace mesh extending along -Z" % mace_id)
		var m_hand := ArmoryExhibits.build_hand(mace_id, State.ITEMS[mace_id], false)
		_check(m_hand != null, "%s builds display/pickup hand specimen cleanly" % mace_id)
		if m_hand != null: m_hand.free()
		var m_icon := InventoryArt.item_icon(mace_id)
		_check(m_icon != null and m_icon.get_width() == 64 and m_icon.get_height() == 64,
			"%s renders procedural 64x64 mace icon" % mace_id)
	_check(not LecternTree.can_buy("screaming_meatball", {}), "Screaming Meatball locked without Bone Shrapnel + Kinetic Swing")
	_check(LecternTree.can_buy("screaming_meatball", {"bone_shrapnel": 1, "mace_velocity": 1})
		and str(LecternTree.NODES["screaming_meatball"].branch) == "necromancy"
		and str(LecternTree.NODES["screaming_meatball"].shape) == "keystone"
		and LecternTree.is_combo_node("screaming_meatball"),
		"Screaming Meatball is a cross-branch Necromancy+Martial Keystone unlocked by Bone Shrapnel + Kinetic Swing")
	var found_gravemaw := false
	for u: Dictionary in ArmorLoot.UNIQUES:
		if str(u.id) == "gravemaw_maul":
			found_gravemaw = str(u.item_id) == "mace_maul" and float((u.stats as Dictionary).get("screaming_meatball", 0.0)) >= 1.0
	_check(found_gravemaw, "Chase Unique The Gravemaw exists on mace_maul with screaming_meatball")
	rp.lectern_ranks = {"bone_shrapnel": 1, "screaming_meatball": 1}
	rp.engine.set_lectern(LecternTree.stat_totals(rp.lectern_ranks))
	rp.apply_stats()
	_check(rp.has_screaming_meatball(), "Screaming Meatball keystone activates through ProcEngine")

	# The Medieval A-10 Warthog (Cross-branch Bow + Fire!) Keystone + Chase Unique "Afterburner"
	_check(not LecternTree.can_buy("a10_warthog", {}), "A-10 Warthog locked without Quickdraw + Kindling")
	_check(LecternTree.can_buy("a10_warthog", {"mark_quickdraw": 1, "pyro_spark": 1})
		and str(LecternTree.NODES["a10_warthog"].branch) == "marksman"
		and str(LecternTree.NODES["a10_warthog"].shape) == "keystone"
		and LecternTree.is_combo_node("a10_warthog"),
		"A-10 Warthog is a cross-branch Marksman+Pyromancy Keystone unlocked by Quickdraw + Kindling")
	var found_afterburner := false
	for u: Dictionary in ArmorLoot.UNIQUES:
		if str(u.id) == "warthog_bow":
			found_afterburner = str(u.item_id) == "bow_short" and float((u.stats as Dictionary).get("a10_warthog", 0.0)) >= 1.0
	_check(found_afterburner, "Chase Unique Afterburner exists on bow_short with a10_warthog")
	rp.set_weapon("bow_short")
	rp.weapon_piece = {"slot": GearStats.WEAPON_SLOT, "item_id": "bow_short", "stats": {}}
	rp.lectern_ranks = {"ranged_power": 1, "mark_quickdraw": 1, "pyro_spark": 1, "a10_warthog": 1}
	rp.engine.set_lectern(LecternTree.stat_totals(rp.lectern_ranks))
	rp.apply_stats()
	_check(rp.has_warthog() and rp.warthog_active() and rp.engine.stat("fire_damage_mult") >= 0.15,
		"A-10 Warthog keystone activates through ProcEngine with fire damage synergy")

	# Temporal Afterimage & Spectral Orbit skills (SkillRules, SkillIcons, LecternTree)
	const SkillRules = preload("res://scripts/skills/skill_rules.gd")
	const SkillIcons = preload("res://scripts/skills/skill_icons.gd")
	for sk_id: String in ["temporal_afterimage", "spectral_orbit"]:
		_check(SkillRules.valid(sk_id) and SkillRules.IDS.has(sk_id),
			"%s registered cleanly in SkillRules" % sk_id)
		_check(LecternTree.NODES.has(sk_id) and str(LecternTree.NODES[sk_id].kind) == "skill",
			"%s exists as an active skill node in LecternTree" % sk_id)
		var sk_tex: Texture2D = SkillIcons.icon(sk_id)
		_check(sk_tex != null, "%s builds custom procedural SVG icon" % sk_id)
	_check(not LecternTree.can_buy("temporal_afterimage", {}) and LecternTree.can_buy("temporal_afterimage", {"cast_haste": 1}),
		"Temporal Afterimage unlocks after Arcane Cadence on Vitality")
	_check(not LecternTree.can_buy("spectral_orbit", {}) and LecternTree.can_buy("spectral_orbit", {"vit_second_wind": 1}),
		"Spectral Orbit unlocks after Second Wind on Vitality")

	# Ossuary Mastery (`bone_power`): +1 ragdoll corpse chain cap/rank, damage bonus strictly gated on attached corpses!
	rp.lectern_ranks = {"bone_power": 4}
	rp.engine.set_lectern(LecternTree.stat_totals(rp.lectern_ranks))
	rp.apply_stats()
	_check(rp.ossuary_chain_cap() == 4 and is_equal_approx(rp.ossuary_spell_damage_bonus(), 0.0)
		and is_equal_approx(rp.engine.stat("spell_damage_mult"), 0.0),
		"Ossuary Mastery Lv4 grants 4 corpse chain slots and 0%% passive spell dmg until corpses are attached")

	# 2H Mace Knockback Ragdoll-Pinball Build (`mace_velocity` + `mace_grand_slam` + Unique `comet_maul`)
	_check(not LecternTree.can_buy("mace_velocity", {}) and LecternTree.can_buy("mace_velocity", {"attack_haste": 1}),
		"Kinetic Swing unlocks after Swift Steel on Martial")
	_check(not LecternTree.can_buy("mace_grand_slam", {"attack_haste": 1})
		and LecternTree.can_buy("mace_grand_slam", {"attack_haste": 1, "mace_velocity": 1})
		and str(LecternTree.NODES["mace_grand_slam"].shape) == "keystone",
		"Grand Slam is a Martial Keystone unlocked directly after Kinetic Swing")
	var found_comet := false
	for u: Dictionary in ArmorLoot.UNIQUES:
		if str(u.id) == "comet_maul":
			found_comet = str(u.item_id) == "mace_maul" and float((u.stats as Dictionary).get("mace_knockback_build", 0.0)) >= 1.0 \
				and float((u.stats as Dictionary).get("mace_launch_chance", 0.0)) >= 0.30
	_check(found_comet, "Chase Unique Cometbreaker exists on mace_maul with mace_launch_chance & mace_knockback_build")
	rp.lectern_ranks = {"attack_haste": 2, "mace_velocity": 3, "mace_grand_slam": 1}
	rp.engine.set_lectern(LecternTree.stat_totals(rp.lectern_ranks))
	rp.set_weapon("sword_great")
	rp.weapon_piece = {"slot": GearStats.WEAPON_SLOT, "item_id": "sword_great", "stats": {}}
	rp.apply_stats()
	_check(rp.has_mace_knockback_build() and not rp.mace_knockback_active(),
		"Grand Slam knockback build does NOT activate on non-mace 2H Greatsword")
	rp.set_weapon("mace_maul")
	rp.weapon_piece = {"slot": GearStats.WEAPON_SLOT, "item_id": "mace_maul", "stats": {}}
	rp.apply_stats()
	var low_as_kb := float(rp.mace_knockback_speed_mult())
	var low_as_spd := float(rp.mace_launch_speed())
	rp.lectern_ranks = {"attack_haste": 10, "mace_velocity": 5, "mace_grand_slam": 1}
	rp.engine.set_lectern(LecternTree.stat_totals(rp.lectern_ranks))
	rp.apply_stats()
	var high_as_kb := float(rp.mace_knockback_speed_mult())
	var high_as_spd := float(rp.mace_launch_speed())
	_check(rp.mace_knockback_active() and is_equal_approx(rp.mace_launch_chance(), 0.55)
		and high_as_kb > low_as_kb + 0.8 and high_as_spd > low_as_spd + 12.0,
		"2H Mace knockback build activates on mace_maul and scales knockback (%.2fx->%.2fx) & launch speed (%.1f->%.1f m/s) with attack speed" % [
			low_as_kb, high_as_kb, low_as_spd, high_as_spd])

	# Legendary Dagger "The Liar" — Uncapped Blade Growth (+3% length, bleed, cleave force per hit)
	var found_liar := false
	var liar_row: Dictionary = {}
	for u: Dictionary in ArmorLoot.UNIQUES:
		if str(u.id) == "the_liar":
			liar_row = u
			found_liar = str(u.name) == "The Liar" and str(u.item_id) == "dagger_iron" \
				and float((u.stats as Dictionary).get("liar_growth", 0.0)) >= 1.0
	_check(found_liar, "Legendary Dagger 'The Liar' exists in ArmorLoot.UNIQUES on dagger_iron with liar_growth")
	var liar_txt := "\n".join(GearStats.lines(liar_row.get("stats", {}), liar_row))
	_check("Uncapped Blade Growth" in liar_txt and "+3%" in liar_txt,
		"GearStats formats The Liar's Uncapped Blade Growth cleanly (%s)" % liar_txt)
	rp.set_weapon("dagger_iron")
	rp.weapon_piece = {"slot": GearStats.WEAPON_SLOT, "item_id": "dagger_iron", "unique_id": "the_liar",
		"stats": (liar_row.get("stats", {}) as Dictionary).duplicate()}
	rp.reset_liar_growth()
	for _h in 400:
		rp.record_liar_hit("right")
	_check(rp.hand_has_liar("right") and rp.liar_hits("right") == 400
		and is_equal_approx(rp.liar_length_mult("right"), 13.0)
		and is_equal_approx(rp.liar_bleed_bonus("right"), 12.0)
		and is_equal_approx(rp.liar_cleave_force_mult("right"), 13.0),
		"The Liar scales uncapped (+3%%/hit -> 400 hits = 13.0x length, +1200%% bleed, 13.0x cleave force)")
	rp.reset_liar_growth()
	_check(rp.liar_hits("right") == 0 and is_equal_approx(rp.liar_length_mult("right"), 1.0),
		"The Liar resets cleanly back to 0 hits (1.0x length) at wave start")
	rp.free()
