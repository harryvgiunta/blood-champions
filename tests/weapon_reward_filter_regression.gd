extends SceneTree
## Exercise real reward selection with almost-exhausted pools: even a guaranteed
## pick must go empty rather than widen its weapon class or resurrect a spent row.
const Rules = preload("res://scripts/ability_rules.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const Player = preload("res://scripts/roguelite/run_player.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const Archer = preload("res://scripts/archer.gd")
const State = preload("res://scripts/player_state.gd")
const Kit = preload("res://scripts/weapon_classes.gd")
const PassiveCard = preload("res://scripts/warband/skill_card.gd")
const SkillRules = preload("res://scripts/skills/skill_rules.gd")
const Shop = preload("res://scripts/roguelite/shop_stock.gd")

const CASES := {
	"bow_long": [["piercing_points"], ["spiral_shot"], ["hunters_focus"]],
	"sword_short": [["blender"], ["cleaving_steel"], ["bloodstorm"]],
	"staff_fire": [["arcane_focus", "blender"], ["piercing_hex"], ["arcane_surge", "bloodstorm"]],
}
## Expected memberships are authored here, independently of the catalog predicate.
const CASE_SURFACES := {
	"piercing_points": ["weapons", "damage", "attack"],
	"spiral_shot": ["weapons", "damage", "attack"],
	"hunters_focus": ["weapons", "attack"],
	"blender": ["weapons", "attack"],
	"cleaving_steel": ["weapons", "damage", "attack"],
	"bloodstorm": ["weapons", "attack"],
	"arcane_focus": ["weapons", "damage"],
	"piercing_hex": ["weapons", "damage", "attack"],
	"arcane_surge": ["weapons", "damage"],
}
var failures := 0


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _initialize() -> void:
	for definition in Rules.ABILITIES:
		check(Kit.fits(int(definition.get("weapon_classes", 0)), Kit.ALL),
			"Missing ability class: %s" % definition.id)
	for row in Mods.all():
		check(Kit.fits(int(row.get("weapon_classes", 0)), Kit.ALL), "Missing upgrade class: %s" % row.id)
		check(Mods.inventory_group_of(row.id) in ["damage", "ability", "upgrade"], "Missing inventory section: %s" % row.id)
	check_inventory_sections()
	check(not Rules.fits_gear({"families": ["any"]}, State.ITEMS.bow_long, {}), "An unclassified skill was accepted")
	check(not Mods.row_fits_carrier("not_a_card", []), "An unknown upgrade was accepted")
	var rng := RandomNumberGenerator.new()
	rng.seed = 23711
	for id in CASES:
		var run := new_run(id)
		check_surfaces(run, rng)
		free_run(run)
	check_grants()
	check_skill_upgrades()
	check_specialties()
	check_categories(rng)
	check_family_boundaries(rng)
	check_staff_hybrid_eligibility()
	check_staff_gear_switching()
	print("WEAPON_REWARD_FILTER_REGRESSION failures=%d" % failures)
	quit(1 if failures else 0)


func check_inventory_sections() -> void:
	# Chest promises overlap, but each carried row has one home, by its benefit.
	var cases := {
		"ability": ["lucky_triple", "double_tap", "echo_cast", "spellstorm", "hunters_focus",
			"split_shot", "scatter_shot", "melee_shockwave", "bloodstorm"],
		"damage": ["heavy_caliber", "bloodletting", "damage_slide", "crit_blast", "money_is_power",
			"glass_cannon", "slow_hammer", "arcane_focus", "level_up_skill"],
		"upgrade": ["rapid_fire", "long_flight", "glass_springs", "ring_of_defense", "shockwave",
			"ring_of_luck", "health_shot", "collectors_bounty", "double_jump"],
	}
	for group in cases:
		for id in cases[group]:
			check(Mods.inventory_group_of(id) == group, "%s belongs in the %s inventory section" % [id, group])
	var run := new_run("staff_fire")
	check(run.gain_ability("fire_ray") and run.take_mod("spellstorm").ok and run.take_mod("red_ledger").ok,
		"Staff receives an ability, a repeat-cast mod and a damage bargain")
	check(run.take_mod("heal_on_kill").ok and run.take_mod("heal_on_kill").ok
		and run.take_mod("heal_on_hit").ok, "healing upgrades stack in the staff inventory")
	check(run.take_mod("spell_cast").ok and run.take_mod("spell_cast").ok, "Spell Cast stacks in the staff inventory")
	var cards := {}
	for entry in PassiveCard.carried(run.body): cards[entry.id] = entry
	check(cards.has("fire_ray") and cards.fire_ray.group == "ability" and cards.fire_ray.source == "ability",
		"A learned spell keeps its own action source")
	check(cards.has("spellstorm") and cards.spellstorm.group == "ability" and cards.spellstorm.source == "mod"
		and cards.spellstorm.stats.contains(String.num(8.0, 2) + "%")
		and cards.spellstorm.stats.contains(String.num(100.0 * 0.15 / 1.15, 2) + "%"),
		"A repeat-cast mod shows its real pooled odds and power in Abilities, but drops as a mod")
	check(cards.has("red_ledger") and cards.red_ledger.group == "damage" and cards.red_ledger.detail.contains("cannot be dropped"),
		"A signed bargain explains its restriction in its effect's section")
	check(cards.has("heal_on_kill") and cards.heal_on_kill.group == "upgrade"
		and cards.heal_on_kill.brief == "Health per kill: " + String.num(4.0, 2),
		"two Heal on Kill copies display four flat health, without Grim Harvest's extra point")
	check(cards.has("heal_on_hit") and cards.heal_on_hit.group == "upgrade"
		and cards.heal_on_hit.brief == "Health per hit: " + String.num(1.0, 2),
		"Heal on Hit displays one flat health, not a percentage")
	check(cards.has("spell_cast") and cards.spell_cast.group == "upgrade" and cards.spell_cast.level == 2
		and cards.spell_cast.brief == "Spell casting speed bonus: " + String.num(14.0, 2) + "%",
		"two Spell Cast copies display fourteen percent without diminishing returns")
	run.body.skill_id = "ember_edge"
	run.body.skill_f_id = "the_boys"
	check(run.take_mod("level_up_skill").ok, "a staff can level both equipped skills separately from its starter")
	cards.clear()
	for entry in PassiveCard.carried(run.body): cards[entry.id] = entry
	check(not cards.has("ember_edge") and not cards.has("the_boys") and cards.has("fireball") and cards.fireball.level == 1,
		"equipping skills does not introduce passive ranks or replace the staff spell")
	check(cards.has("level_up_skill") and cards.level_up_skill.icon != null
		and cards.level_up_skill.stats.contains("[F] Ember Edge\n" + SkillRules.growth("ember_edge"))
		and cards.level_up_skill.stats.contains("[G] The Boys\n" + SkillRules.growth("the_boys"))
		and cards.level_up_skill.stats.contains("Level 2/") and SkillRules.level(run.body) == 2,
		"the level card explains each binding’s growth and counts the free base level")
	run.body.skill_id = "fly"
	run.body.skill_f_id = "ambush"
	check(run.take_mod("quick_throw").ok, "a staff can speed up both skill clocks")
	for entry in PassiveCard.carried(run.body): cards[entry.id] = entry
	check(cards.has("quick_throw") and cards.quick_throw.stats.contains("[F] Fly: 8.73 s")
		and cards.quick_throw.stats.contains("[G] Ambush: 10.44 s"),
		"Quick Skill discounts the reduced level-two base on both keys")
	free_run(run)


func new_run(weapon: String, off: String = "") -> Player:
	var body := Body.new()
	var rig := Archer.new()
	body.add_child(rig)
	body.rig = rig
	dress_rig(rig, weapon, off)
	var run := Player.new()
	body.add_child(run)
	run.bind(body, null, 7, 91, weapon)
	return run


func dress_rig(rig: Archer, weapon: String, off: String = "") -> void:
	rig.player_hands = true
	var main: Dictionary = State.ITEMS.get(weapon, {"kind": "none"})
	rig.held_main_id = weapon
	rig.held_off_id = off
	rig.shield_equipped = not off.is_empty()
	rig.staff_active = main.kind == "staff"
	rig.main_hand_kind = str(main.kind)
	rig.weapon = "sword" if rig.staff_active else str(main.kind)
	match str(main.kind):
		"bow": rig.bow_index = int(main.index)
		"sword": rig.sword_index = int(main.index)
		"dagger": rig.dagger_index = int(main.index)
		"staff": rig.staff_index = int(main.index)


func free_run(run: Player) -> void:
	var body = run.body
	run.unbind()
	body.free()


func except_these(ids: Array) -> Array[String]:
	var taken: Array[String] = []
	for row in Mods.live_rows():
		if not ids.has(str(row.id)):
			taken.append(str(row.id))
	return taken


func check_surfaces(run: Player, rng: RandomNumberGenerator) -> void:
	var tiers := [Mods.RARITY_COMMON, Mods.RARITY_EPIC, Mods.RARITY_LEGENDARY]
	var by_tier: Array = CASES[run.weapon_id]
	var eligible := []
	for group: Array in by_tier:
		eligible.append_array(group)
	var remaining := []
	for groups: Array in CASES.values():
		for group: Array in groups:
			remaining.append_array(group)
	var spent := except_these(remaining)
	var tags := run.carrier_tags()
	for index in tiers.size():
		var tier: String = tiers[index]
		for surface in Mods.CARD_SURFACES:
			var expected := []
			for id in by_tier[index]:
				if CASE_SURFACES[id].has(surface):
					expected.append(id)
			var cards := Mods.deal(rng, Mods.promise(surface, tier), 3, spent, tags)
			cards.sort()
			expected.sort()
			check(cards == expected, "%s: %s/%s offered %s instead of %s" % [run.weapon_id, surface, tier, cards, expected])
			var exhausted := spent.duplicate()
			exhausted.append_array(by_tier[index])
			check(Mods.deal(rng, Mods.promise(surface, tier), 3, exhausted, tags).is_empty(),
				"%s: exhausted %s/%s borrowed another category, class or tier" % [run.weapon_id, surface, tier])
	for source in [Mods.SOURCE_CACHE, Mods.SOURCE_STALL, Mods.SOURCE_HOARD]:
		var cards := Mods.roll_shelf(rng, source, 5, 10, 0, spent, tags)
		var expected_tiers := Mods.source_tiers(source, 5)
		for id in eligible:
			check(cards.has(id) == expected_tiers.has(Mods.rarity_of(id)), "%s: %s missed or added %s" % [run.weapon_id, source, id])
		for id in cards:
			check(eligible.has(id), "%s: %s offered %s" % [run.weapon_id, source, id])
	var hoard := Mods.hoard(rng, 1, 0, 5, spent, tags)
	check(hoard.size() == 1 and by_tier[2].has(hoard[0]), "%s: wrong guaranteed legendary %s" % [run.weapon_id, hoard])
	spent.append_array(eligible)
	check(Mods.hoard(rng, 1, 0, 5, spent, tags).is_empty(), "Exhausted hand crossed weapon classes")


func check_skill_upgrades() -> void:
	var universal := ["heavy_throw", "double_throw", "triple_throw", "quick_throw", "fire_throw",
		"cold_throw", "nature_throw", "level_up_skill", "efficient_skill"]
	var excluded := except_these(universal)
	for weapon in ["sword_short", "sword_great", "dagger_iron", "staff_fire", "bow_long", "xbow_auto"]:
		var run := new_run(weapon)
		run.body.skill_id = "meteor"
		run.body.skill_f_id = "avatar"
		var tags := run.carrier_tags()
		var shop := Mods.roll_shelf(run.engine.rng, Mods.SOURCE_STALL, 1, universal.size(), 0, excluded, tags)
		var cache := Mods.roll_shelf(run.engine.rng, Mods.SOURCE_CACHE, 1, universal.size(), 0, excluded, tags)
		for id in universal:
			check(shop.has(id) and cache.has(id) and run.take_mod(id).ok,
				"%s can collect %s in ordinary shops and loot with Meteor equipped" % [weapon, id])
		check(run.take_mod("melee_throw").ok == tags.has("melee"), "%s still needs melee contact for Reflex" % weapon)
		var quick := PassiveCard.carried(run.body).filter(func(entry): return entry.id == "quick_throw")
		check(quick.size() == 1
			and quick[0].stats.contains("[F] Meteor: " + String.num(SkillRules.cooldown("meteor") * 1.1, 2))
			and quick[0].stats.contains("[G] Avatar: " + String.num(SkillRules.cooldown("avatar", 2) * 1.1, 2)),
			"the cooldown card includes Heavy and Quick on each selected skill")
		free_run(run)
	var unarmed := new_run("")
	check(unarmed.chest_draft(Mods.CHEST_DAMAGE, Mods.RARITY_COMMON, 100).has("level_up_skill"),
		"Level Up Skill can be offered even between weapons")
	for rank in range(1, 11):
		check(unarmed.take_mod("level_up_skill").ok and SkillRules.level(unarmed.body) == rank + 1,
			"each rank adds one skill level, including rank %d" % rank)
	check(not unarmed.take_mod("level_up_skill").ok and unarmed.maxed_mods().has("level_up_skill")
		and not unarmed.chest_draft(Mods.CHEST_DAMAGE, Mods.RARITY_COMMON, 100).has("level_up_skill"),
		"a capped level upgrade leaves Damage drafts")
	unarmed.body.skill_id = "fan_of_knives"
	check(unarmed.drop_upgrade("mod", "level_up_skill") and SkillRules.level(unarmed.body) == 10,
		"switching skills preserves the levels and dropping one rank removes just one level")
	var weps: Array = Shop.weapons(unarmed, 1, 1, 1, 0)
	var gear_rows: Array = Shop.gear(unarmed, 1, 1, 0, 1)
	var sups: Array = Shop.supplies(unarmed, 1)
	check(weps.size() >= 4 and gear_rows.size() >= 5 and sups.size() >= 3,
		"peddler stock carries weapons, gear and supplies without legacy training stubs")
	free_run(unarmed)


func check_categories(rng: RandomNumberGenerator) -> void:
	var memberships := {
		"heavy_robes": ["weapons", "damage"],
		"anti_crit": ["damage"],
		"fast_shot": ["weapons", "attack"],
		"speed_demon": ["speed"],
		"ring_of_swiftness": ["speed"],
		"spell_cast": ["weapons", "speed"],
		"damage_slide": ["damage", "speed"],
		"hard_target": ["health"],
		"guardians_instinct": ["weapons", "health"],
		"ember_spread": ["weapons", "attack"],
		"echo_cast": ["attack"],
		"glass_cannon": ["damage"],
		"brute_force": ["damage"],
		"lead_lining": ["health"],
		"slow_hammer": ["damage"],
		"glass_springs": ["attack"],
		"copper_lungs": ["speed"],
		"black_contract": [],
		"heavy_throw": ["damage"], "level_up_skill": ["damage"],
		"cold_throw": ["damage"], "fire_throw": ["damage"], "nature_throw": ["damage"],
		"double_throw": ["luck"], "triple_throw": ["luck"],
		"melee_throw": ["weapons", "luck"], "quick_throw": ["speed"],
		"sticky_throw": ["weapons", "damage"],
		"wide_burst": ["weapons"],
		"braced_guard": ["weapons", "health", "stamina"],
		"stamina_on_kill": ["stamina"],
		"deep_reserves": ["stamina"],
		"victors_breath": ["stamina"],
		"efficient_attacks": ["stamina"],
		"efficient_abilities": ["stamina"],
		"efficient_skill": ["stamina"],
	}
	for id in memberships:
		check(Mods.chest_surfaces_of(id) == memberships[id],
			"%s: expected beneficial categories %s, got %s" % [id, memberships[id], Mods.chest_surfaces_of(id)])
	var tags := ["staff", "projectile", "attack_proc", "spell_radius", "any"]
	var stamina_cards := ["stamina_on_kill", "efficient_attacks", "efficient_abilities", "efficient_skill", "deep_reserves", "victors_breath"]
	var stamina_deal := Mods.deal(rng, Mods.promise("stamina", Mods.RARITY_COMMON), stamina_cards.size(), [], tags)
	for id in stamina_cards:
		check(stamina_deal.has(id), "Common Stamina rewards include " + id)
	check(Mods.keeps_promise(Mods.promise("stamina", Mods.RARITY_COMMON)),
		"Universal stamina upgrades fill a Common Stamina promise")
	for tier in Mods.STANDARD_TIERS:
		if tier == Mods.RARITY_COMMON: continue
		check(Mods.shelf("stamina", tier, tags).is_empty()
			and not Mods.keeps_promise(Mods.promise("stamina", tier)),
			"Other tiers cannot substitute spell power or movement for stamina savings at %s" % tier)
	for surface in ["", "unknown", "ability", "key", "gear"]:
		check(Mods.deal(rng, Mods.promise(surface, Mods.RARITY_COMMON), 3, [], tags).is_empty(),
			"Invalid/non-mod promise %s leaked mod cards" % surface)
	for tier in ["", "unknown", Mods.RARITY_GREED]:
		check(Mods.deal(rng, Mods.promise("damage", tier), 3, [], tags).is_empty()
			and not Mods.keeps_promise(Mods.promise("damage", tier)),
			"Invalid typed tier %s produced a promise or cards" % tier)
	check(Mods.deal(rng, {}, 3, [], tags).is_empty(), "An empty promise became a random chest")
	var spent := except_these(["arcane_focus", "speed_demon"])
	var untyped := Mods.shelf("", Mods.RARITY_COMMON, tags, spent)
	check(untyped == ["arcane_focus", "speed_demon"], "Untyped shelves lost their cross-category pool")
	check(Mods.deal(rng, Mods.promise("damage", Mods.RARITY_COMMON), 0, spent, tags).is_empty(),
		"Zero requested cards still dealt a reward")


func check_family_boundaries(rng: RandomNumberGenerator) -> void:
	var candidates := ["serrated_edge", "opening_vein", "guardians_instinct", "arcane_focus", "spell_cast", "quick_draw"]
	var spent := except_these(candidates)
	var cases := [
		["sword_short", "", ["serrated_edge"]],
		["sword_short", "shield_wood", ["serrated_edge", "guardians_instinct"]],
		["dagger_iron", "", ["opening_vein"]],
		["staff_fire", "", ["arcane_focus", "spell_cast"]],
		["bow_long", "", ["quick_draw"]],
		["xbow_auto", "", []],
	]
	for entry in cases:
		var run := new_run(entry[0], entry[1])
		var cards := Mods.deal(rng, Mods.promise("weapons", Mods.RARITY_COMMON), 10, spent, run.carrier_tags())
		cards.sort()
		var expected: Array = entry[2].duplicate()
		expected.sort()
		check(cards == expected, "%s/%s crossed a weapon subfamily: %s" % [entry[0], entry[1], cards])
		var speed := Mods.deal(rng, Mods.promise("speed", Mods.RARITY_COMMON), 3, except_these(["spell_cast"]), run.carrier_tags())
		check(speed == (["spell_cast"] if entry[0] == "staff_fire" else []), "Spell Cast's Speed reward respects the actual weapon")
		free_run(run)
	var two_hand_spent := except_these(["whirling_fury", "spell_siphon"])
	for entry in [["sword_short", []], ["sword_great", ["whirling_fury"]], ["staff_fire", ["spell_siphon", "whirling_fury"]]]:
		var run := new_run(entry[0])
		var cards := Mods.deal(rng, Mods.promise("attack", Mods.RARITY_EPIC), 3, two_hand_spent, run.carrier_tags())
		cards.sort()
		check(cards == entry[1], "%s lost its two-hand/staff attack eligibility" % entry[0])
		free_run(run)


func check_staff_hybrid_eligibility() -> void:
	for weapon in ["staff_fire", "staff_bone"]:
		var run := new_run(weapon)
		var rig = run.body.rig
		var main: Dictionary = State.ITEMS[weapon]
		rig.player_hands = false
		check(not Rules.fits_rig(Rules.by_id("spin_slash"), rig)
			and Rules.fits_rig(Rules.by_id("fireball"), rig),
			"%s enemy staff keeps its authored spell-only kit" % weapon)
		rig.player_hands = true
		rig.starter_choices = {"staff": "ember_edge"}
		run.apply_stats()
		check(not Rules.is_valid_item_starter(main, "ember_edge") and not run.gain_ability("ember_edge")
			and run.ability_level("ember_edge") == 0 and run.ability_level("fireball") == 1,
			"%s ignores a retired Ember starter choice and keeps its spell rank" % weapon)
		check(run.take_mod("ember_spread").ok, "%s base Fireball still qualifies for its blast upgrade" % weapon)
		for definition in Rules.ABILITIES:
			check(Rules.fits_rig(definition, rig) == Rules.fits_gear(definition, main, {}),
				"%s rig and gear disagree on %s" % [weapon, definition.id])
		for id in ["spin_slash", "wide_sweep", "ground_breaker", "executioner", "fire_ray", "three_strike", "dash"]:
			check(Rules.fits_gear(Rules.by_id(id), main, {}) and run.gain_ability(id),
				"%s can earn hybrid ability %s" % [weapon, id])
		for id in ["double_slash", "knife_work", "barrage", "shield_bash", "meridian_fall", "cairn_choir", "reedwake"]:
			check(not Rules.fits_gear(Rules.by_id(id), main, {}) and not run.gain_ability(id),
				"%s must not borrow another weapon's technique %s" % [weapon, id])
		for id in ["whirling_fury", "whirlwind_edge", "bloodstorm", "arcane_focus"]:
			check(run.take_mod(id).ok, "%s accepts hybrid modifier %s" % [weapon, id])
		for id in ["serrated_edge", "opening_vein", "guardians_instinct", "split_fletching", "spiral_shot"]:
			check(not run.take_mod(id).ok, "%s refuses unrelated modifier %s" % [weapon, id])
		check(run.take_mod("heavy_arc").ok and run.take_mod("heavy_arc").ok and run.take_mod("broad_arc").ok,
			"%s can fill its learned two-hand cleave" % weapon)
		var before: float = run.ability_damage_multiplier("two_hand")
		for rank in range(3, 11):
			check(run.take_mod("heavy_arc").ok and run.ability_cleave("two_hand") == 3
				and run.ability_damage_multiplier("two_hand") > before,
				"%s rank %d raises power without exceeding the opening cleave budget" % [weapon, rank])
			before = run.ability_damage_multiplier("two_hand")
		check(not run.take_mod("heavy_arc").ok and run.take_mod("broad_arc").ok,
			"%s caps one card without locking out other useful melee upgrades" % weapon)
		free_run(run)


func check_staff_gear_switching() -> void:
	var run := new_run("staff_fire")
	check(run.gain_ability("wide_sweep") and run.gain_ability("fire_ray")
		and run.take_mod("whirling_fury").ok and run.take_mod("arcane_focus").ok,
		"Staff learns and owns both attack paths")
	for entry in [["sword_great", true, false], ["sword_short", false, false],
			["bow_long", false, false], ["staff_bone", true, true]]:
		var weapon: String = entry[0]
		run.set_weapon(weapon)
		dress_rig(run.body.rig, weapon)
		run.apply_stats()
		check(run.can_gain_ability("wide_sweep") == entry[1] and run.can_gain_ability("fire_ray") == entry[2],
			"%s refreshes earned hybrid ability eligibility" % weapon)
		check((run.engine.stat_for("two_hand", "whirlwind_chance") > 0.0) == entry[1]
			and (run.engine.stat_for("staff", "spell_damage_mult") > 0.0) == entry[2],
			"%s activates only usable carried hybrid modifiers" % weapon)
		check(run.ability_level("wide_sweep") == 1 and run.ability_level("fire_ray") == 1,
			"%s preserves earned hybrid ranks across gear changes" % weapon)
	free_run(run)


func check_grants() -> void:
	var run := new_run("bow_long")
	run.body.rig.starter_choices = {"bow": "heron_flight"}
	check(run.ability_level("heron_flight") == 1 and run.ability_level("snap_shot") == 0,
		"Only the chosen starter gets a free rank")
	check(run.gain_ability("heron_flight") and run.ability_level("heron_flight") == 2,
		"First starter reward must reach rank two")
	check(not run.gain_ability("snap_shot") and not run.gain_ability("fire_ray") and not run.gain_ability("three_strike"),
		"A stale class or non-selected starter was granted")
	check(not run.gain_ability("bandage"), "Medicine entered the ability pool")
	for rank in range(1, Rules.MAX_PROC_LEVEL + 1):
		check(run.gain_ability("barrage") and run.ability_level("barrage") == rank, "Barrage rank %d did not land" % rank)
		if rank > 1:
			check(Rules.proc_chance("barrage", rank) > Rules.proc_chance("barrage", rank - 1) and
				Rules.proc_chance("barrage", rank) < 1.0 and Rules.proc_power("barrage", rank) > Rules.proc_power("barrage", rank - 1),
				"Ability rank %d did not improve the attack" % rank)
	check(not run.gain_ability("barrage"), "A capped ability was granted again")
	check(not run.take_mod("bloodthirst").ok, "Bow bought melee lifesteal")
	for _stack in Mods.max_stacks("broadhead"):
		check(run.take_mod("broadhead").ok, "A legal Broadhead stack was refused")
	check(not run.take_mod("broadhead").ok and run.maxed_mods().has("broadhead"), "A capped mod remained purchasable")
	for _stack in Mods.max_stacks("bouncing_arrows"):
		check(run.take_mod("bouncing_arrows").ok, "A bounce upgrade below the shared cap was refused")
	var flight_before := run.ability_speed_scale("bow")
	check(Mods.shelf("", Mods.RARITY_EPIC, run.carrier_tags()).has("ricochet_rounds")
		and run.take_mod("ricochet_rounds").ok and run.ability_bounces("bow") == 3
		and run.ability_speed_scale("bow") > flight_before,
		"Ricochet Rounds still speeds up arrows after Bouncing Arrows fills the hop budget")
	var listed := PassiveCard.carried(run.body).filter(func(entry): return entry.id == "bouncing_arrows")
	check(listed.size() == 1 and listed[0].active and listed[0].level == Mods.max_stacks("bouncing_arrows"),
		"A fully effective bonus must remain on the HUD even though no more copies can be offered")
	var saved := run.inventory_snapshot()
	check(saved.gear.weapon_id == "bow_long" and saved.upgrades.ability_levels.barrage == Rules.MAX_PROC_LEVEL,
		"The network inventory lost gear or proc progression")
	var receiver := new_run("sword_short")
	check(receiver.take_mod("sharp_claws").ok, "Melee setup failed")
	check(receiver.restore_inventory(saved), "Changed main weapon did not request dressing")
	dress_rig(receiver.body.rig, "bow_long")
	receiver.apply_stats()
	check(not receiver.restore_inventory(saved), "Replaying inventory requested another dress")
	check(receiver.engine.stacks_of("sharp_claws") == 0 and receiver.engine.stacks_of("broadhead") == Mods.max_stacks("broadhead"),
		"Absolute stacks retained a removed card or duplicated a reward")
	check(receiver.ability_level("barrage") == Rules.MAX_PROC_LEVEL and receiver.weapon_id == "bow_long", "Replica lost weapon or rank")
	run.set_weapon("sword_short")
	dress_rig(run.body.rig, "sword_short")
	run.apply_stats()
	check(is_zero_approx(run.engine.stat("flat_damage")) and run.engine.stacks_of("broadhead") > 0,
		"A bow-only upgrade still applied after replacement, or was destroyed")
	free_run(receiver)
	free_run(run)


func check_specialties() -> void:
	var sword := new_run("sword_short", "shield_wood")
	sword.body.rig.starter_choices = {"shield": "rim_hook"}
	check(sword.ability_level("rim_hook") == 0 and sword.take_mod("guardians_instinct").ok and not sword.take_mod("shield_force").ok,
		"A shield alone qualifies for guard upgrades but not shield skill power")
	var only_free := sword.inventory_snapshot()
	only_free.upgrades.ability_levels["rim_hook"] = 1
	only_free.upgrades.included_starters["rim_hook"] = true
	sword.restore_inventory(only_free)
	check(sword.ability_level("rim_hook") == 0 and not sword.take_mod("shield_force").ok,
		"an old free-only lesson cannot qualify the shield for skill damage upgrades")
	check(sword.gain_ability("rim_hook") and sword.ability_level("rim_hook") == 1 and sword.take_mod("shield_force").ok,
		"Learning a shield skill opens shield power upgrades")
	check(sword.gain_ability("shield_bash"), "A compatible shield skill could not be discovered")
	check(sword.gain_ability("rim_hook"), "Rim Hook can be upgraded")
	var old := sword.inventory_snapshot()
	old.upgrades.included_starters["rim_hook"] = true
	sword.restore_inventory(old)
	check(sword.ability_level("rim_hook") == 1 and sword.can_drop_upgrade("ability", "rim_hook"),
		"Restoring an old rank two removes only the former shield starter point")
	sword.body.rig.held_off_id = ""
	sword.body.rig.shield_equipped = false
	sword.apply_stats()
	check(not sword.gain_ability("shield_bash") and not sword.take_mod("bulwark").ok, "Shield removal failed to invalidate old offers")
	check(sword.ability_level("rim_hook") == 1 and sword.drop_upgrade("ability", "rim_hook")
		and sword.ability_level("rim_hook") == 0 and not sword.drop_upgrade("ability", "rim_hook"),
		"an absent shield leaves only its one purchased rank to drop")
	sword.body.rig.held_off_id = "shield_wood"
	sword.body.rig.shield_equipped = true
	sword.apply_stats()
	check(sword.ability_level("rim_hook") == 0 and not sword.can_drop_upgrade("ability", "rim_hook") and sword.ability_level("shield_bash") == 1,
		"re-equipping the shield restores no free rank and preserves the earned bash")
	free_run(sword)
	var staff := new_run("staff_bone")
	staff.body.rig.starter_choices = {"staff": "splinter_bolt"}
	check(not staff.take_mod("ember_spread").ok, "Radius upgrade offered for a spell with no blast")
	check(staff.gain_ability("grave_bloom") and staff.take_mod("ember_spread").ok, "A learned blast did not open its radius upgrade")
	check(not staff.take_mod("split_fletching").ok and staff.gain_ability("dash"), "A hybrid staff rejects arrow upgrades but accepts a universal melee move")
	free_run(staff)
	var repeater := new_run("xbow_auto")
	check(not repeater.take_mod("magical_nock").ok and not repeater.take_mod("quick_draw").ok,
		"A self-cocking crossbow was offered a bowstring or nock upgrade")
	free_run(repeater)
	var empty := new_run("")
	check(Rules.primary_starter(empty.body.rig).is_empty() and empty.ability_level("charge") == 0,
		"An empty hand displayed an attack starter")
	for id in Rules.catalog_ids():
		check(not empty.can_gain_ability(id), "An empty hand was offered %s" % id)
	for id in ["blender", "rapid_fire", "overcharge", "arcane_focus", "heavy_caliber", "hollow_crown"]:
		check(not empty.take_mod(id).ok, "An empty hand bought %s" % id)
	check(empty.take_mod("vitality").ok and empty.take_mod("speed_demon").ok,
		"An empty hand could not buy ordinary body upgrades")
	free_run(empty)
