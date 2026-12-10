extends SceneTree
## Weapon starters, tagged upgrades and the combat paths that consume them.

const AbilityRules = preload("res://scripts/ability_rules.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const ProcEngineScript = preload("res://scripts/roguelite/proc_engine.gd")
const RunPlayerScript = preload("res://scripts/roguelite/run_player.gd")
const SpellProjectile = preload("res://scripts/spell_projectile.gd")
const AbilityRunner = preload("res://scripts/ability_runner.gd")
const State = preload("res://scripts/player_state.gd")

var checks := 0
var failures := 0


class DummyTarget extends StaticBody3D:
	var alive := true


class BlockRig extends RefCounted:
	var shield_equipped := true
	var weapon := "bow"
	var staff_active := false
	var run_rate_scale := 1.0
	var run_compact_rate := 1.0
	var bow_draw_scale := 1.0
	var bow_no_nock := false
	var ability_extra_slots := 0

	func swing_weapon_class(hand: String) -> String:
		return "dagger" if hand == "left" else "sword"


class BlockCombat extends RefCounted:
	var blocking := false


class BlockBody extends Node:
	var rig = BlockRig.new()
	var combat = BlockCombat.new()
	var ability
	var max_health := 100.0
	var health := 100.0
	var roguelite
	var roguelite_hold_downed := false
	var alive := true


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("ABILITY_UPGRADES_FAIL  ", message)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_check_starters()
	_check_catalog()
	_check_tagged_stats()
	_check_melee_requests()
	_check_run_plans()
	_check_stack_curves()
	_check_costs_and_counters()
	_check_cue_scope()
	await _check_spell_bounce()
	_check_passive_block()
	_check_recast_token()
	print("ABILITY_UPGRADES_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)


func _check_starters() -> void:
	check(AbilityRules.STARTER_BY_FAMILY.size() == 8,
		"eight families carry a free starter")
	# The original two choices are shared by a family. The third belongs to
	# the actual implement: a crossbow must not inherit a wood bow's pinions.
	var disciplines := {}
	for weapon in RunPlayerScript.Weapons.all_ids():
		var item: Dictionary = State.ITEMS[weapon]
		var family := AbilityRules.starter_family_for_item(item)
		var options := AbilityRules.starter_options_for_item(item)
		check(options.size() == 3 and options[0] != options[1] and options.find(options[2]) == 2,
			"%s offers a distinct default, alternate and discipline" % weapon)
		if options.size() != 3: continue
		disciplines[options[2]] = true
		for i in range(1, options.size()):
			var chosen := {}
			chosen[family] = options[i]
			var grants := AbilityRules.starter_ids_for_gear(item, {}, chosen)
			check(grants == [options[i], "focus"] and AbilityRules.fits_gear(AbilityRules.by_id(options[i]), item, {})
				and not AbilityRules.is_unlockable(options[i]), "%s replaces just its family starter with %s" % [weapon, options[i]])
	for item in [State.ITEMS.bow_short, State.ITEMS.javelin_iron, State.ITEMS.club_makeshift, State.ITEMS.sword_arming]:
		var family := AbilityRules.starter_family_for_item(item)
		var own := AbilityRules.starter_options_for_item(item)
		for other in disciplines:
			if own.has(other): continue
			var wrong := {}
			wrong[family] = other
			check(not AbilityRules.is_valid_item_starter(item, other) and AbilityRules.starter_ids_for_gear(item, {}, wrong) == [own[0], "focus"],
				"a stale %s does not change %s's default technique" % [other, item.name])
	check(AbilityRules.unlockable_ids().size() == 28,
		"the 28 purchased skills are unchanged")
	for family in AbilityRules.STARTER_BY_FAMILY:
		var id := str(AbilityRules.STARTER_BY_FAMILY[family])
		check(AbilityRules.is_automatic(id) and AbilityRules.is_starter(id),
			"%s is automatic and is a starter" % id)
		check(not AbilityRules.unlockable_ids().has(id),
			"%s is never sold" % id)
	var bow := AbilityRules.starter_ids_for_gear(State.ITEMS["bow_short"], {})
	check(bow == ["snap_shot", "focus"],
		"a bow gets Snap Shot and Focus (%s)" % str(bow))
	var great := AbilityRules.starter_ids_for_gear(State.ITEMS["sword_great"], {})
	check(great == ["heavy_swing", "focus"],
		"a greatsword gets only the two-hand starter (%s)" % str(great))
	var board := AbilityRules.starter_ids_for_gear(State.ITEMS["sword_short"],
		State.ITEMS["shield_kite"])
	check(board == ["quick_cut", "shield_shove", "focus"],
		"sword and board gets both family starters (%s)" % str(board))
	var bare := AbilityRules.starter_ids_for_gear({}, {})
	check(bare == ["charge", "focus"], "empty hands get Charge and Focus (%s)" % str(bare))
	check(AbilityRules.starter_ids_for_gear(State.ITEMS["staff_fire"], {})
		== ["fireball", "focus"], "a staff gets Fireball and Focus")


func _check_catalog() -> void:
	var ability_rows := 0
	for row in Mods.all():
		if str(row.family) != Mods.FAMILY_ABILITY:
			continue
		ability_rows += 1
		var id := str(row.id)
		var tags := Mods.tags_of(id)
		var verb := Mods.verb_of(id)
		check(not tags.is_empty() or not verb.is_empty(),
			"%s is categorized as a verb or a family" % id)
		check(bool(row.get("ready", true)) == (not tags.is_empty()),
			"%s is live when it is a family row" % id)
	check(ability_rows == 61, "61 ability rows: 19 verbs + 42 family (%d)" % ability_rows)
	check(Mods.tags_of("echo_cast") == ["any"], "Echo Cast is any-family")
	check(Mods.tags_of("spiral_shot") == ["bow"], "Spiral Shot is bow-only")
	check(Mods.verb_of("fleet_roll") == "roll", "Fleet Roll is a roll verb")
	check(Mods.family_label_of("spiral_shot") == "ABILITY  ·  BOW",
		"a family row names its ability tag (%s)" % Mods.family_label_of("spiral_shot"))
	check(Mods.family_label_of("fleet_roll") == "ABILITY  ·  ROLL",
		"a verb row names both its family and verb")
	for id in ["echo_cast", "spiral_shot", "whirlwind_edge", "guardians_instinct",
			"magical_nock"]:
		check(Mods.ready_of(id), "%s is offered" % id)


func _check_tagged_stats() -> void:
	var engine = ProcEngineScript.new(77, 1)
	engine.add_mod("echo_cast", 2)
	engine.add_mod("duelists_grace", 2)
	engine.add_mod("serrated_edge", 2)
	engine.add_mod("ricochet_rounds", 1)
	engine.add_mod("guardians_instinct", 3)
	check(engine.stat_for("bow", "ability_recast_chance") > 0.0,
		"Echo Cast reaches a bow")
	check(engine.stat_for("staff", "ability_recast_chance") > 0.0,
		"and a staff")
	check(engine.stat_for("sword", "ability_stamina_mult") < 0.0,
		"Duelist's Grace discounts sword skills")
	check(is_zero_approx(engine.stat_for("bow", "ability_stamina_mult")),
		"but not a bow")
	check(engine.stat_for("sword", "bleed_chance") > 0.0,
		"Serrated Edge reaches a sword")
	check(is_zero_approx(engine.stat_for("bow", "bleed_chance")),
		"not a bow")
	check(engine.stat_for("staff", "projectile_bounce") > 0.0,
		"Ricochet Rounds reaches a staff (ranged)")
	check(is_zero_approx(engine.stat_for("sword", "projectile_bounce")),
		"not a sword")
	engine.add_mod("heavy_robes", 1)
	check(absf(engine.stat("melee_damage_mult") + 0.25) < 0.001,
		"Heavy Robes pays 25% melee")
	check(is_equal_approx(engine.stat_for("staff", "spell_damage_mult"), 1.0 / 11.0),
		"the robe's 10 spell power points give a bounded spell bonus")
	check(engine.stat_for("shield", "passive_block_chance") > 0.0,
		"Guardian's Instinct reaches a shield")
	check(is_zero_approx(engine.stat_for("bow", "passive_block_chance")),
		"not a bow")
	# The tagged chance is curved, not counted: more stacks approach the cap.
	var small = ProcEngineScript.new(77, 1)
	small.add_mod("guardians_instinct", 1)
	var big = ProcEngineScript.new(77, 1)
	big.add_mod("guardians_instinct", 5)
	check(big.stat_for("shield", "passive_block_chance")
		> small.stat_for("shield", "passive_block_chance"),
		"the block chance grows with stacks")
	check(big.stat_for("shield", "passive_block_chance") <= 0.75,
		"and never passes its 75% cap")


func _check_melee_requests() -> void:
	var engine = ProcEngineScript.new(4242, 1)
	engine.add_mod("bloodletting", 5)
	engine.add_mod("bloodstorm", 3)
	engine.add_mod("whirling_fury", 4)
	engine.add_mod("broad_arc", 2)
	var target := DummyTarget.new()
	target.name = "Dummy"
	var saw_bleed := false
	var saw_whirl := false
	for _roll in 200:
		var ctx := {"kind": "melee", "target": target, "position": Vector3.ZERO,
			"damage": 50.0, "crit": false, "family": "two_hand", "is_melee": true,
			"proc": 1.0}
		for request in engine.on_hit(ctx):
			if str(request.get("kind", "")) == "bleed":
				saw_bleed = true
			if str(request.get("kind", "")) == "whirlwind":
				saw_whirl = true
		if saw_bleed and saw_whirl:
			break
	check(saw_bleed, "a bleed row answers a melee hit with a bleed")
	check(saw_whirl, "a whirlwind row answers a melee hit with a whirlwind")
	check(engine.stat_for("two_hand", "ability_cleave") >= 2.0,
		"cleave rows stack on the two-hand family")
	target.free()


func _check_run_plans() -> void:
	var caster = RunPlayerScript.new()
	caster.bind(null, null, 1, -1, "bow_twig", "hatchet_makeshift")
	for id in ["focused_force", "focused_force", "focused_force",
			"quickening", "quickening", "split_fletching", "split_fletching",
			"bouncing_arrows", "bouncing_arrows", "spiral_shot",
			"double_nock", "double_nock", "double_nock", "double_nock",
			"quick_draw", "quick_draw", "arcane_focus", "arcane_focus",
			"ricochet_rounds", "magical_nock"]:
		caster.engine.add_mod(id, 1)
	check(caster.ability_damage_multiplier("bow") > 1.0,
		"Focused Force raises bow ability damage")
	check(caster.ability_stamina_scale("bow") < 1.0,
		"Quickening reduces the stamina price of the shot")
	check(caster.ability_arrow_split("bow") == 2,
		"Split Fletching adds two shafts")
	check(caster.ability_bounces("bow") == 2,
		"two bow stacks and a ranged stack share the hop budget")
	check(caster.ability_spiral("bow"), "Spiral Shot marks the arrow")
	check(caster.bow_draw_scale() > 1.0, "Quick Draw shortens the draw")
	check(caster.bow_no_nock(), "Magical Nock reaches the run's bow as the no-nock flag")
	var plan: Dictionary = caster.fire_plan(Vector3.ZERO, Vector3.FORWARD)
	check(int(plan.get("arrow_split", 0)) == 2,
		"the fire plan carries the split shafts")
	check(int(plan.get("shots", 1)) >= 3,
		"the fire plan counts them (%d)" % int(plan.get("shots", 1)))
	check(bool(plan.get("spiral", false)), "the fire plan carries the spiral")
	check(int(plan.get("ricochet", 0)) == int(caster.active_profile().get("ricochet", 0)) + 2,
		"the fire plan adds the family hops once")
	var spell: Dictionary = caster.spell_plan(20.0, "staff")
	check(float(spell.get("damage", 0.0)) > 20.0,
		"Arcane Focus raises spell damage (%.1f)" % float(spell.get("damage", 0.0)))
	check(int(spell.get("bounces", 0)) >= 1,
		"Ricochet Rounds reaches a staff cast")
	caster.free()


## Measure actual non-crit output, not the row's authored percentage. The
## second +10 spell card meets the same curve as the first +10 any-family card.
func _check_stack_curves() -> void:
	var caster = RunPlayerScript.new()
	caster.bind(null, null, 1, -1, "bow_twig", "hatchet_makeshift")
	var previous := 100.0
	var last_gain := INF
	for id in ["focused_force", "arcane_focus", "focused_force", "arcane_focus"]:
		caster.engine.add_mod(id)
		var damage := float(caster.spell_plan(100.0, "staff").damage)
		var gain := damage - previous
		check(gain > 0.0 and gain < last_gain, "equal family power buys less actual spell damage")
		previous = damage
		last_gain = gain
	check(is_equal_approx(previous, 100.0 * (1.0 + 0.4 / 1.4)),
		"generic and staff rows use one budget, not multiplied channels")
	check(is_equal_approx(float(caster.fire_plan(Vector3.ZERO, Vector3.FORWARD).damage_scale), 1.0),
		"neither spell power nor generic skill power improves a basic draw")
	var bow_skill := float(caster.spell_plan(100.0, "bow").damage)
	check(is_equal_approx(bow_skill, 100.0 * (1.0 + 0.2 / 1.2)), "the bow skill takes only generic power")
	caster.engine.add_mod("spiral_shot")
	check(float(caster.fire_plan(Vector3.ZERO, Vector3.FORWARD).damage_scale) > 1.0
		and float(caster.spell_plan(100.0, "bow").damage) > bow_skill
		and is_equal_approx(float(caster.spell_plan(100.0, "staff").damage), previous),
		"Spiral Shot upgrades both kinds of arrow, never staff")
	caster.engine.add_mod("heavy_caliber")
	check(is_equal_approx(float(caster.spell_plan(100.0, "staff").damage), previous + 35.0),
		"general weapon power is additive, not a second multiplier on the upgrade")
	for id in ["light_hands", "quickening", "battle_trance", "bloodletting", "whirling_fury", "guardians_instinct", "echo_cast"]:
		var key: String = Mods.get_mod(id).stats.keys()[0]
		var family := "shield" if id == "guardians_instinct" else "two_hand"
		previous = absf(caster.engine.stat_for(family, key))
		last_gain = INF
		for rank in Mods.max_stacks(id):
			caster.engine.add_mod(id)
			var value: float = absf(caster.engine.stat_for(family, key))
			var gain := value - previous
			check(gain > 0.0 and gain < last_gain, "%s rank %d gives less additional benefit" % [id, rank + 1])
			previous = value
			last_gain = gain
		if id == "light_hands":
			check(is_equal_approx(caster.ability_stamina_scale("dagger"), 0.8), "four Light Hands alone pay 80% of cost")
	caster.engine.add_mod("duelists_grace", 4)
	var generic_price := float(caster.ability_stamina_scale("bow"))
	check(caster.ability_stamina_scale("sword") > 0.60
		and caster.ability_stamina_scale("sword") < generic_price,
		"sword and generic cost reductions share the stamina floor")
	caster.engine.add_mod("quick_hands", 4)
	check(caster.ability_stamina_scale("dagger") < generic_price
		and is_equal_approx(caster.ability_stamina_scale("bow"), generic_price),
		"Quick Hands saves stamina on the dagger, not on a shot")
	caster.free()


func _check_costs_and_counters() -> void:
	var actor := BlockBody.new()
	var caster = RunPlayerScript.new()
	caster.bind(actor, null, 1, -1, "bow_twig", "hatchet_makeshift")
	for id in ["heavy_robes", "gemstone", "turbo_ring", "glass_cannon", "brawler", "bribe"]:
		caster.engine.add_mod(id, Mods.max_stacks(id))
	caster.islands = 1000000
	check(caster.conditional_multiplier() <= 2.0 and caster.timed_rate_multiplier() <= 1.75,
		"even a million cleared islands cannot grow skill damage or rate forever")
	check(is_equal_approx(caster.engine.stat("melee_damage_mult"), 1.80 - 0.75),
		"every robe still takes 25% melee even amongst positive hand bonuses")
	check(is_equal_approx(caster.engine.stat("max_hp_mult"), -2.0 + 1.5),
		"Glass Cannon costs its full pool share even with Bribe health")
	var bribe: Dictionary = caster.engine.on_player_damaged(5.0, -1)
	check(is_equal_approx(float(bribe.requests[0].amount), -24.0), "a three-stack bribe still costs 24 gold per hit")
	var base := 100.0
	var penalty := 1.05
	var paid := float(caster.spell_plan(base, "staff").damage)
	check(paid < base * (3.0 + 0.3 / 1.3 - penalty) and paid > base,
		"three Brawler penalties survive even at extreme positive depth")
	var without_tax = RunPlayerScript.new()
	without_tax.bind(actor, null, 1, -1, "bow_twig", "hatchet_makeshift")
	without_tax.islands = caster.islands
	for id in ["heavy_robes", "gemstone", "glass_cannon", "bribe"]:
		without_tax.engine.add_mod(id, Mods.max_stacks(id))
	check(is_equal_approx(float(without_tax.spell_plan(base).damage) - paid, base * penalty),
		"three Brawler costs remove exactly 105 damage per 100 base, after the curve")
	without_tax.free()
	caster.free()
	actor.free()


func _check_cue_scope() -> void:
	var actor := BlockBody.new()
	var runner = AbilityRunner.new()
	actor.ability = runner
	var caster = RunPlayerScript.new()
	caster.bind(actor, null, 1, -1, "bow_twig", "hatchet_makeshift")
	for id in ["split_fletching", "hunters_focus", "double_nock", "ember_spread", "piercing_hex",
			"bouncing_arrows", "ricochet_rounds", "cleaving_steel", "broad_arc"]:
		caster.engine.add_mod(id, Mods.max_stacks(id))
	runner.active = true
	runner.active_definition = AbilityRules.by_id("barrage")
	var splits: Array[int] = []
	var extra_rolls: Array[int] = []
	var observe := func(_id: String, _cue: String, _index: int) -> void:
		splits.append(caster.ability_arrow_split("bow"))
		var before := int(caster.engine.events)
		caster.ability_extra_arrow("bow")
		extra_rolls.append(int(caster.engine.events) - before)
	runner.cue.connect(observe)
	runner.elapsed = float(runner.active_definition.duration)
	runner._emit_due_cues()
	check(splits == [2, 0, 0, 0, 0, 0] and extra_rolls == [1, 0, 0, 0, 0, 0],
		"the six real barrage beats share two split arrows and one Double Nock roll")
	check(int(caster.fire_plan(Vector3.ZERO, Vector3.FORWARD).arrow_split) == 2,
		"basic fire retains its own draw budget outside a skill cue")
	for id in ["bone_spear", "cinder_lance", "fireball", "grave_bloom", "fire_ray"]:
		runner.active_definition = AbilityRules.by_id(id)
		var radius := float(runner.active_definition.effect.radius)
		var plan: Dictionary = caster.spell_plan(20.0, "staff")
		check(float(plan.radius) <= radius * 0.5 and (float(plan.radius) > 0.0) == (radius > 0.0),
			"%s widens an existing shape, never turns a point hit into a blast" % id)
		check(plan.pierce == 2 and plan.bounces == 2, "staff gets only its own bonus pierce and ranged hops")
	actor.rig.weapon = "dual"
	runner.active_definition = AbilityRules.by_id("shield_bash")
	check(caster.melee_family("right") == "shield", "a shield beat is not its main-hand sword")
	runner.active_definition = AbilityRules.by_id("three_strike")
	check(caster.melee_family("right") == "melee", "a necklace cut gets generic melee but not sword tags")
	# The wave asks WarbandAbilities' same family/cleave questions on all
	# three cues. Broad Arc is generic melee; Cleaving Steel is sword only.
	var waves = AbilityRunner.new()
	actor.ability = waves
	waves.active = true
	waves.active_definition = runner.active_definition
	waves.elapsed = float(waves.active_definition.duration)
	var cleaves: Array[int] = []
	waves.cue.connect(func(_id: String, _beat: String, _index: int) -> void:
		cleaves.append(caster.ability_cleave("any")))
	waves._emit_due_cues()
	check(cleaves == [2, 0, 0], "Three Strike buys generic cleave once, not on all three waves")
	caster.engine.add_mod("time_claws", 2)
	var contact: float = 100.0 * caster.ability_damage_multiplier("any") * caster.engine.melee_damage_multiplier()
	var requests: Array = caster.engine.on_hit({"target": actor, "damage": contact, "is_melee": true})
	var deferred := 0.0
	for request in requests:
		if request.kind == "wound":
			deferred += float(request.damage)
	check(is_equal_approx(contact, 100.0) and is_equal_approx(deferred, 90.0),
		"Slow Cut pays its 90 bonus only in the wound, not a second time at contact")
	waves.active_definition = AbilityRules.by_id("lunge_thrust")
	check(caster.ability_cleave("sword") == 3, "a travelling lane keeps its shared cap between cues")
	waves.recast_pending = true
	check(caster.ability_cleave("sword") == 1, "an echoed cut splits the same budget across both strikes")
	waves.free()
	actor.ability = runner
	runner.active = false
	check(caster.melee_family("right") == "sword" and caster.melee_family("left") == "dagger",
		"basic landed procs read the striking wrist")
	runner.free()
	caster.free()
	actor.free()


func _check_spell_bounce() -> void:
	var spell = SpellProjectile.new()
	var first := DummyTarget.new()
	first.name = "First"
	var second := DummyTarget.new()
	second.name = "Second"
	second.position = Vector3(0.0, 0.0, -4.0)
	var holder := Node3D.new()
	holder.add_child(first)
	holder.add_child(second)
	spell.velocity = Vector3.ZERO
	spell.process_mode = Node.PROCESS_MODE_DISABLED
	holder.add_child(spell)
	root.add_child(holder)
	await process_frame
	spell.damage = 30.0
	spell.velocity = Vector3(0.0, 0.0, -10.0)
	spell.bounces = 1
	spell.bounce_scale = 0.5
	spell.bounce_provider = func(_at: Vector3, _taken: Dictionary, _reach: float):
		return second
	var bounced := spell._try_bounce(first, first.global_position)
	check(bounced, "a spell with a bounce budget folds to the next body")
	check(spell.bounces == 0, "the bounce is spent")
	check(absf(spell.damage - 15.0) < 0.001, "and the hop pays half")
	spell.free()
	holder.free()


func _check_passive_block() -> void:
	var body := BlockBody.new()
	var caster = RunPlayerScript.new()
	caster.bind(body, null, 1, -1, "bow_twig", "hatchet_makeshift")
	for id in ["guardians_instinct", "guardians_instinct", "guardians_instinct",
			"guardians_instinct", "guardians_instinct", "bulwark", "bulwark",
			"bulwark", "bulwark", "shield_wall", "shield_wall", "shield_wall"]:
		caster.engine.add_mod(id, 1)
	var blocked := false
	var hurt := false
	for _roll in 120:
		var answer: Dictionary = caster.filter_incoming(10.0, -1)
		if bool(answer.get("blocked", false)):
			blocked = true
		else:
			hurt = true
		if blocked and hurt:
			break
	check(blocked, "a shield with passive-block rows turns a blow while lowered")
	check(hurt, "and still lets some blows through")
	check(caster.engine.stat_for("shield", "passive_block_chance")
		<= 0.75, "the passive block stays under its 75% cap")
	caster.free()
	body.free()


func _check_recast_token() -> void:
	var runner = AbilityRunner.new()
	runner.recast_pending = true
	check(runner.take_recast(), "a recast token pays once")
	check(not runner.take_recast(), "and only once")
	runner.free()
