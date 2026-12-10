extends SceneTree
## Weapon starters, tagged upgrades and the combat paths that consume them.

const AbilityRules = preload("res://scripts/ability_rules.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const ProcEngineScript = preload("res://scripts/roguelite/proc_engine.gd")
const RunPlayerScript = preload("res://scripts/roguelite/run_player.gd")
const SpellProjectile = preload("res://scripts/spell_projectile.gd")
const State = preload("res://scripts/player_state.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const ProcFixture = preload("res://tests/combat_proc_fixture.gd")

var checks := 0
var failures := 0


class DummyTarget extends StaticBody3D:
	var alive := true


func carrier(item: String, off := "") -> Body:
	var actor := Body.new()
	actor.authoritative = true
	root.add_child(actor)
	actor.rig.apply_loadout(State.build_loadout(item, off, {}))
	return actor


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
	print("ABILITY_UPGRADES_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)


func _check_starters() -> void:
	var actor := Body.new()
	root.add_child(actor)
	var run := RunPlayerScript.new()
	run.bind(actor, null, 1, 1, "bow_short")
	var disciplines := {}
	for weapon in RunPlayerScript.Weapons.all_ids():
		var item: Dictionary = State.ITEMS[weapon]
		var family := AbilityRules.starter_family_for_item(item)
		var options := AbilityRules.starter_options_for_item(item)
		check(options.size() == 3 and options[0] != options[1] and options.find(options[2]) == 2,
			"%s offers a distinct default, alternate and discipline" % weapon)
		if options.size() != 3: continue
		disciplines[options[2]] = true
		run.set_weapon(weapon)
		actor.rig.apply_loadout(State.build_loadout(weapon, "", {}))
		for choice in options:
			actor.rig.starter_choices = {family: choice}
			check(AbilityRules.primary_starter(actor.rig) == choice and run.ability_level(choice) == 1,
				"%s carries %s at rank one" % [weapon, choice])
	for weapon in ["bow_short", "javelin_iron", "club_makeshift", "sword_arming"]:
		var item: Dictionary = State.ITEMS[weapon]
		var own := AbilityRules.starter_options_for_item(item)
		actor.rig.apply_loadout(State.build_loadout(weapon, "", {}))
		for other in disciplines:
			if own.has(other): continue
			actor.rig.starter_choices = {AbilityRules.starter_family_for_item(item): other}
			check(AbilityRules.primary_starter(actor.rig) == own[0], "a stale %s does not change %s" % [other, weapon])
	actor.rig.apply_loadout(State.build_loadout("sword_short", "shield_kite", {}))
	run.set_weapon("sword_short")
	check(AbilityRules.primary_starter(actor.rig) == "quick_cut" and run.ability_level("quick_cut") == 1,
		"the sword keeps its starter with a shield equipped")
	check(AbilityRules.starter_options_for_item(State.ITEMS.shield_kite).is_empty(), "a shield offers no starter lessons")
	for id in ["shield_shove", "rim_hook", "tidegate"]:
		check(run.ability_level(id) == 0 and run.gain_ability(id) and run.ability_level(id) == 1,
			"%s must be earned even with a shield equipped" % id)
	check(run.gain_ability("shield_bash") and not run.gain_ability("barrage"),
		"only a technique the hands can perform may be earned")
	for level in range(2, AbilityRules.MAX_PROC_LEVEL + 1):
		check(run.gain_ability("shield_bash") and run.ability_level("shield_bash") == level
			and AbilityRules.proc_power("shield_bash", level) > AbilityRules.proc_power("shield_bash", level - 1)
			and AbilityRules.proc_chance("shield_bash", level) > AbilityRules.proc_chance("shield_bash", level - 1),
			"rank %d increases the shield proc's chance and power" % level)
	check(not run.gain_ability("shield_bash"), "the cap refuses a further rank")
	run.unbind()
	run.free()
	actor.free()


func _check_catalog() -> void:
	for row in Mods.all():
		if str(row.family) != Mods.FAMILY_ABILITY:
			continue
		var id := str(row.id)
		var tags := Mods.tags_of(id)
		var verb := Mods.verb_of(id)
		check(not tags.is_empty() or not verb.is_empty(),
			"%s is categorized as a verb or a family" % id)
		check(bool(row.get("ready", true)) == (not tags.is_empty()),
			"%s is live when it is a family row" % id)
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
	engine.add_mod("serrated_edge", 2)
	engine.add_mod("ricochet_rounds", 1)
	engine.add_mod("guardians_instinct", 3)
	check(engine.stat_for("bow", "ability_recast_chance") > 0.0,
		"Echo Cast reaches a bow")
	check(engine.stat_for("staff", "ability_recast_chance") > 0.0,
		"and a staff")
	check(engine.stat_for("sword", "bleed_chance") > 0.0,
		"Serrated Edge reaches a sword")
	check(is_zero_approx(engine.stat_for("bow", "bleed_chance")),
		"not a bow")
	check(engine.stat_for("staff", "projectile_bounce") > 0.0,
		"Ricochet Rounds reaches a staff (ranged)")
	check(is_zero_approx(engine.stat_for("sword", "projectile_bounce")),
		"not a sword")
	engine.add_mod("heavy_robes", 1)
	check(is_equal_approx(engine.stat("move_mult"), -0.08), "Heavy Robes trades movement for spell power")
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
	var actor := carrier("bow_twig")
	caster.bind(actor, null, 1, 1, "bow_twig")
	for id in ["focused_force", "focused_force", "focused_force",
			"split_fletching", "split_fletching",
			"bouncing_arrows", "bouncing_arrows", "spiral_shot",
			"double_nock", "double_nock", "double_nock", "double_nock",
			"quick_draw", "quick_draw",
			"ricochet_rounds", "magical_nock"]:
		caster.engine.add_mod(id, 1)
	check(caster.ability_damage_multiplier("bow") > 1.0,
		"Focused Force raises bow ability damage")
	check(caster.ability_arrow_split("bow") == 2,
		"Split Fletching adds two shafts")
	check(caster.ability_bounces("bow") == 3, "two bow stacks and a projectile stack buy three hops")
	check(caster.ability_spiral("bow"), "Spiral Shot marks the arrow")
	check(caster.bow_draw_scale() > 1.0, "Quick Draw shortens the draw")
	check(caster.bow_no_nock(), "Magical Nock reaches the run's bow as the no-nock flag")
	var plan: Dictionary = caster.fire_plan(Vector3.ZERO, Vector3.FORWARD)
	check(int(plan.get("arrow_split", 0)) == 2,
		"the fire plan carries the split shafts")
	check(int(plan.get("shots", 1)) >= 3,
		"the fire plan counts them (%d)" % int(plan.get("shots", 1)))
	check(bool(plan.get("spiral", false)), "the fire plan carries the spiral")
	check(int(plan.get("ricochet", 0)) == int(caster.active_profile().get("ricochet", 0)) + 3,
		"the fire plan adds the family hops once")
	var staff := carrier("staff_fire")
	var mage := RunPlayerScript.new()
	mage.bind(staff, null, 2, 2, "staff_fire")
	check(mage.engine.add_mod("arcane_focus", 2) and mage.engine.add_mod("ricochet_rounds"), "the staff can earn both upgrades")
	var spell: Dictionary = mage.spell_plan(20.0, "staff")
	check(float(spell.get("damage", 0.0)) > 20.0,
		"Arcane Focus raises spell damage (%.1f)" % float(spell.get("damage", 0.0)))
	check(int(spell.get("bounces", 0)) >= 1,
		"Ricochet Rounds reaches a staff cast")
	caster.free()
	mage.free()
	actor.free()
	staff.free()


## Measure actual non-crit output, not the row's authored percentage. The
## second +10 spell card meets the same curve as the first +10 any-family card.
func _check_stack_curves() -> void:
	var caster = RunPlayerScript.new()
	var staff := carrier("staff_fire")
	caster.bind(staff, null, 1, 1, "staff_fire")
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
	var archer := carrier("bow_twig")
	var bow := RunPlayerScript.new()
	bow.bind(archer, null, 2, 2, "bow_twig")
	check(bow.engine.add_mod("focused_force", 2) and not bow.engine.add_mod("arcane_focus"), "the bow only earns generic power")
	check(is_equal_approx(float(bow.fire_plan(Vector3.ZERO, Vector3.FORWARD).damage_scale), 1.0), "generic skill power does not improve a basic draw")
	var bow_skill := float(bow.spell_plan(100.0, "bow").damage)
	check(is_equal_approx(bow_skill, 100.0 * (1.0 + 0.2 / 1.2)), "the bow gets only generic power")
	check(bow.engine.add_mod("spiral_shot") and not caster.engine.add_mod("spiral_shot")
		and float(bow.fire_plan(Vector3.ZERO, Vector3.FORWARD).damage_scale) > 1.0
		and float(bow.spell_plan(100.0, "bow").damage) > bow_skill, "Spiral Shot upgrades both kinds of arrow, never staff")
	bow.free()
	archer.free()
	caster.engine.add_mod("heavy_caliber")
	check(is_equal_approx(float(caster.spell_plan(100.0, "staff").damage), previous + 35.0),
		"general weapon power is additive, not a second multiplier on the upgrade")
	var curves := ProcEngineScript.new(77, 1)
	for id in ["bloodletting", "whirling_fury", "guardians_instinct", "echo_cast"]:
		var key: String = Mods.get_mod(id).stats.keys()[0]
		var family := "shield" if id == "guardians_instinct" else "two_hand"
		previous = absf(curves.stat_for(family, key))
		last_gain = INF
		for rank in Mods.max_stacks(id):
			curves.add_mod(id)
			var value: float = absf(curves.stat_for(family, key))
			var gain := value - previous
			check(gain > 0.0 and gain < last_gain, "%s rank %d gives less additional benefit" % [id, rank + 1])
			previous = value
			last_gain = gain
	caster.free()
	staff.free()


func _check_costs_and_counters() -> void:
	var actor := carrier("staff_fire")
	var caster = RunPlayerScript.new()
	caster.bind(actor, null, 1, 1, "staff_fire")
	for id in ["heavy_robes", "gemstone", "turbo_ring", "glass_cannon", "bribe"]:
		caster.engine.add_mod(id, Mods.max_stacks(id))
	caster.islands = 1000000
	check(caster.conditional_multiplier() <= 2.0 and caster.timed_rate_multiplier() <= 1.75,
		"even a million cleared islands cannot grow skill damage or rate forever")
	check(caster.engine.stat("move_mult") <= -0.08 * Mods.max_stacks("heavy_robes"),
		"the movement penalties survive positive weapon bonuses")
	check(is_equal_approx(caster.engine.stat("max_hp_mult"), -2.0 + 1.5),
		"Glass Cannon costs its full pool share even with Bribe health")
	var bribe: Dictionary = caster.engine.on_player_damaged(5.0, -1)
	check(is_equal_approx(float(bribe.requests[0].amount), -24.0), "a three-stack bribe still costs 24 gold per hit")
	check(not caster.engine.add_mod("brawler"), "a staff cannot take the melee bargain")
	var sword := carrier("sword_short")
	var fighter := RunPlayerScript.new()
	fighter.bind(sword, null, 2, 2, "sword_short")
	var bare: float = fighter.engine.melee_damage_multiplier()
	check(fighter.engine.add_mod("brawler", 3) and is_equal_approx(fighter.engine.melee_damage_multiplier() - bare, 3.0 * (0.60 - 0.35)),
		"three Brawler bonuses and all three global costs are applied to the actual hand")
	fighter.free()
	sword.free()
	caster.free()
	actor.free()


func _check_cue_scope() -> void:
	var actor := carrier("bow_twig")
	var runner = actor.ability
	var caster = RunPlayerScript.new()
	caster.bind(actor, null, 1, -1, "bow_twig")
	check(ProcFixture.prepare(actor, "bow_twig", "barrage"), "the archer owns Barrage")
	for id in ["split_fletching", "hunters_focus", "double_nock", "bouncing_arrows", "ricochet_rounds"]:
		caster.engine.add_mod(id, Mods.max_stacks(id))
	var splits: Array[int] = []
	var extra_rolls: Array[int] = []
	var observe := func(_id: String, _cue: String, _index: int) -> void:
		splits.append(caster.ability_arrow_split("bow"))
		var before := int(caster.engine.events)
		caster.roll_extra_arrow("bow")
		extra_rolls.append(int(caster.engine.events) - before)
	runner.cue.connect(observe)
	check(ProcFixture.loose(actor) and runner.active_id == "barrage", "the real release starts the six-beat attack")
	runner.advance(runner.duration / runner.playback_rate)
	runner.cue.disconnect(observe)
	check(splits == [2, 0, 0, 0, 0, 0] and extra_rolls == [1, 0, 0, 0, 0, 0],
		"the six real barrage beats share two split arrows and one Double Nock roll")
	check(int(caster.fire_plan(Vector3.ZERO, Vector3.FORWARD).arrow_split) == 2,
		"basic fire retains its own draw budget outside a skill cue")
	actor.rig.apply_loadout(State.build_loadout("staff_fire", "", {}))
	caster.set_weapon("staff_fire")
	caster.apply_stats()
	for id in ["ember_spread", "piercing_hex"]:
		check(caster.engine.add_mod(id, Mods.max_stacks(id)), "the staff earns " + id)
	runner.active = true
	for id in ["bone_spear", "cinder_lance", "fireball", "grave_bloom", "fire_ray"]:
		runner.active_definition = AbilityRules.by_id(id)
		var radius := float(runner.active_definition.effect.radius)
		var plan: Dictionary = caster.spell_plan(20.0, "staff")
		check(float(plan.radius) <= radius * 0.5 and (float(plan.radius) > 0.0) == (radius > 0.0),
			"%s widens an existing shape, never turns a point hit into a blast" % id)
		if id == "fire_ray":
			check(plan.pierce == 0 and plan.bounces == 0, "a beam cannot inherit projectile-only modifiers")
		else:
			check(plan.pierce == 2 and plan.bounces == 3, "staff projectiles get their pierce and hop budgets")
	caster.set_weapon("sword_short")
	actor.rig.apply_loadout(State.build_loadout("sword_short", "shield_kite", {}))
	caster.apply_stats()
	for id in ["cleaving_steel", "broad_arc"]:
		check(caster.engine.add_mod(id, Mods.max_stacks(id)), "the sword earns " + id)
	runner.active_definition = AbilityRules.by_id("shield_bash")
	check(caster.melee_family("right") == "shield", "a shield beat is not its main-hand sword")
	runner.active_definition = AbilityRules.by_id("three_strike")
	check(caster.melee_family("right") == "melee", "a necklace cut gets generic melee but not sword tags")
	# The wave asks WarbandAbilities' same family/cleave questions on all
	# three cues. Broad Arc is generic melee; Cleaving Steel is sword only.
	runner.cancel()
	check(ProcFixture.prepare(actor, "sword_short", "three_strike"), "the sword carrier earns Three Strike")
	var waves = runner
	var cleaves: Array[int] = []
	waves.cue.connect(func(_id: String, _beat: String, _index: int) -> void:
		cleaves.append(caster.ability_cleave("any")))
	check(actor.combat.begin_melee("right", "diagonal_right") and waves.active_id == "three_strike", "a sword attack performs Three Strike")
	waves.advance((float(waves.active_definition.cues.back().at) + 0.001) / waves.playback_rate)
	check(cleaves == [3, 0, 0], "Three Strike buys three generic cleaves once, not on all three waves")
	caster.engine.add_mod("time_claws", 2)
	var contact: float = 100.0 * caster.ability_damage_multiplier("any") * caster.engine.melee_damage_multiplier()
	var requests: Array = caster.engine.on_hit({"target": actor, "damage": contact, "is_melee": true})
	var deferred := 0.0
	for request in requests:
		if request.kind == "wound":
			deferred += float(request.damage)
	var profile_scale := float(caster.active_profile().damage_mult)
	check(is_equal_approx(contact, 100.0 * profile_scale) and is_equal_approx(deferred, 90.0 * profile_scale),
		"Slow Cut pays the weapon-scaled bonus only in the wound, never twice")
	waves.active_definition = AbilityRules.by_id("lunge_thrust")
	check(caster.ability_cleave("sword") == 3, "a travelling lane keeps its shared cap between cues")
	waves.cancel()
	check(caster.melee_family("right") == "sword", "basic contact uses the equipped weapon family")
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
	var body := carrier("sword_short", "shield_kite")
	var caster = RunPlayerScript.new()
	caster.bind(body, null, 1, -1, "sword_short")
	for id in ["guardians_instinct", "guardians_instinct", "guardians_instinct",
			"guardians_instinct", "guardians_instinct", "bulwark", "bulwark",
			"bulwark", "bulwark", "shield_wall", "shield_wall", "shield_wall"]:
		caster.engine.add_mod(id, 1)
	var blocked := false
	var hurt := false
	var intercept_state: int = 0
	for _roll in 120:
		var before: int = caster.engine.rng.state
		var answer: Dictionary = caster.filter_incoming(10.0, -1)
		if bool(answer.get("blocked", false)):
			blocked = true
			intercept_state = before
		else:
			hurt = true
		if blocked and hurt:
			break
	check(blocked, "a shield with passive-block rows turns a blow while lowered")
	check(hurt, "and still lets some blows through")
	check(caster.engine.stat_for("shield", "passive_block_chance")
		<= 0.75, "the passive block stays under its 75% cap")
	check(caster.gain_ability("shield_shove"), "the passive shield carrier earns a counter")
	body.ability.roll_sample = func(): return 0.0
	body.rig.global_basis = Basis.IDENTITY
	var hp := body.health
	for incoming: Vector3 in [Vector3.FORWARD, Vector3.ZERO, Vector3.BACK]:
		caster.engine.rng.state = intercept_state
		body.take_damage(10.0, -1, false, true, "", incoming)
		check(body.health == hp, "the learned lowered shield passive still prevents the damage")
		check(body.ability.active_id == ("shield_shove" if incoming == Vector3.BACK else ""),
			"only a directional front intercept starts a passive shield counter")
	check(not body.combat.blocking, "a lowered shield counter does not raise guard")
	caster.free()
	body.free()


