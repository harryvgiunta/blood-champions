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
const Director = preload("res://scripts/roguelite/run_director.gd")
const BloodSpawn = preload("res://scripts/roguelite/blood_spawn.gd")
const Arrow = preload("res://scripts/arrow.gd")
const Traits = preload("res://scripts/attack_traits.gd")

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
	_check_dual_starter()
	_check_staff_spell_primary()
	_check_ember_starter()
	_check_catalog()
	_check_tagged_stats()
	_check_melee_requests()
	_check_run_plans()
	_check_stack_curves()
	_check_costs_and_counters()
	_check_cue_scope()
	_check_flat_healing()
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
		var expected := 4 if weapon == "staff_fire" else 3
		check(options.size() == expected and options[0] != options[1] and options.find(options[2]) == 2,
			"%s retains its own starter set; only the Ember Staff adds Ember Edge" % weapon)
		if options.size() != expected: continue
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


func _check_dual_starter() -> void:
	var actor := carrier("sword_short")
	var pair := State.build_loadout("sword_short", "sword_short", {})
	pair.starter_choices = {"sword": "three_strike"}
	actor.rig.apply_loadout(pair)
	var hands: int = actor.rig.packed_hand_kit
	var run := RunPlayerScript.new()
	run.bind(actor, null, 1, 1, "sword_short")
	check(run.ability_level("three_strike") == 1 and run.ability_level("quick_cut") == 0
		and not run.can_drop_upgrade("ability", "three_strike"), "only the selected dual technique has a free rank")
	actor.ability.roll_sample = func() -> float: return 0.0
	check(actor.combat.begin_melee("right", "diagonal_right") and actor.ability.active_id == "three_strike",
		"the dual starter can trigger on a main-hand swing before any rewards")
	actor.combat.stop()
	check(run.gain_ability("three_strike") and run.ability_level("three_strike") == 2, "a reward upgrades the dual starter")
	var solo := State.build_loadout("sword_short", "", {})
	solo.starter_choices = pair.starter_choices
	actor.rig.apply_loadout(solo)
	run.apply_stats()
	check(run.ability_level("quick_cut") == 1 and run.ability_level("three_strike") == 1
		and run.can_drop_upgrade("ability", "three_strike"), "stowing the offhand removes only the free Three Strike rank")
	Body.SeatLoadout.restore_hands(actor.rig, hands)
	run.apply_stats()
	check(AbilityRules.primary_starter(actor.rig) == "three_strike" and run.ability_level("three_strike") == 2,
		"replicated hands restore the dual starter and exactly one free rank")
	run.unbind()
	run.free()
	actor.free()


func _check_staff_spell_primary() -> void:
	for weapon in ["staff_fire", "staff_bone"]:
		var actor := carrier(weapon)
		var run := RunPlayerScript.new()
		run.bind(actor, null, 1, 1, weapon)
		check(run.gain_ability("wide_sweep") and run.gain_ability("fire_ray"),
			"%s earns melee and spell procs without changing its primary" % weapon)
		for choice in AbilityRules.starter_options_for_item(State.ITEMS[weapon]):
			actor.rig.starter_choices = {"staff": choice, "two_hand": "heavy_swing"}
			run.apply_stats()
			check(AbilityRules.primary_family(actor.rig) == "staff"
				and AbilityRules.primary_starter(actor.rig) == choice
				and run.ability_level(choice) == 1,
				"%s keeps selected starter %s as its primary" % [weapon, choice])
			var cast := AbilityRules.staff_cast(actor.rig)
			check(cast == ("fireball" if choice == "ember_edge" else choice)
				and AbilityRules.is_spell(AbilityRules.by_id(cast)),
				"%s keeps a real RMB cast with selected %s" % [weapon, choice])
			check(run.ability_level("heavy_swing") == 0 and run.ability_level("fault_stamp") == 0
				and not run.can_gain_ability("heavy_swing"),
				"Hybrid eligibility grants no free or unselected two-hand starter")
		actor.ability.roll_sample = func() -> float: return 1.0
		check(actor.combat.begin_staff() and actor.ability.active_id == AbilityRules.staff_cast(actor.rig),
			"%s guarantees its spell primary even when all earned hybrid procs miss" % weapon)
		run.unbind()
		run.free()
		actor.free()


func _check_ember_starter() -> void:
	var actor := carrier("staff_fire")
	var run := RunPlayerScript.new()
	run.bind(actor, null, 1, 1, "staff_fire")
	check(not run.can_gain_ability("ember_edge"), "an unselected staff starter is not a discovery reward")
	actor.rig.starter_choices = {"staff": "ember_edge"}
	run.apply_stats()
	check(run.ability_level("ember_edge") == 1 and run.ability_level("fireball") == 0,
		"Ember owns the supplied rank; the base Fireball cast does not mint another starter")
	check(not run.can_drop_upgrade("ability", "ember_edge"), "the supplied Ember rank cannot be traded")
	for rank in range(2, AbilityRules.MAX_PROC_LEVEL + 1):
		check(run.gain_ability("ember_edge") and run.ability_level("ember_edge") == rank,
			"Ember reward raises the selected starter to rank %d" % rank)
		check(is_equal_approx(AbilityRules.proc_chance("ember_edge", rank), 0.5)
			and AbilityRules.proc_power("ember_edge", rank) > AbilityRules.proc_power("ember_edge", rank - 1),
			"Ember rank %d raises power without changing its fixed melee-hit chance" % rank)
	check(not run.gain_ability("ember_edge") and is_zero_approx(AbilityRules.proc_chance("ember_edge", 0)),
		"Ember respects the rank cap and an absent rank cannot proc")
	var saved := run.inventory_snapshot()
	var replica := carrier("staff_fire")
	replica.rig.starter_choices = {"staff": "ember_edge"}
	var restored := RunPlayerScript.new()
	restored.bind(replica, null, 2, 2, "staff_fire")
	restored.restore_inventory(saved)
	check(restored.ability_level("ember_edge") == AbilityRules.MAX_PROC_LEVEL
		and restored.can_drop_upgrade("ability", "ember_edge"), "snapshot preserves earned Ember ranks and their tradability")
	actor.rig.starter_choices = {"staff": "fireball"}
	run.apply_stats()
	check(run.ability_level("ember_edge") == AbilityRules.MAX_PROC_LEVEL - 1,
		"changing starter removes only Ember's supplied rank")
	actor.rig.starter_choices = {"staff": "ember_edge"}
	run.apply_stats()
	check(run.ability_level("ember_edge") == AbilityRules.MAX_PROC_LEVEL,
		"selecting Ember again restores exactly one supplied rank")
	actor.combat.staff_melee = true
	actor.ability.roll_sample = func() -> float: return 0.0
	check(not actor.ability.resolve_attack(0.9) and not actor.ability.active and actor.ability._layers.is_empty(),
		"even a successful attack roll cannot turn Ember into a performance or cast")
	check(run.gain_ability("wide_sweep") and run.gain_ability("fire_ray"), "Ember staff learns both melee and spell abilities")
	check(actor.ability.resolve_attack(0.9) and actor.ability.active_id == "wide_sweep"
		and actor.ability._layers.size() == 1 and actor.ability._layers[0].active_id == "fire_ray",
		"Ember leaves physical replacements and learned spell layers intact")
	actor.ability.cancel()
	actor.combat.staff_melee = false
	check(actor.ability.resolve_attack(1.2) and actor.ability.active_id == "fireball"
		and actor.ability._layers.size() == 1 and actor.ability._layers[0].active_id == "fire_ray",
		"RMB guarantees base Fireball alongside the learned spell, never the melee technique")
	actor.ability.cancel()
	for weapon in ["staff_bone", "sword_short", "sword_great", "dagger_iron", "bow_short"]:
		run.set_weapon(weapon)
		actor.rig.apply_loadout(State.build_loadout(weapon, "", {}))
		run.apply_stats()
		check(not run.can_gain_ability("ember_edge") and not AbilityRules.fits_rig(AbilityRules.by_id("ember_edge"), actor.rig),
			"%s cannot use or upgrade the Ember Staff's on-hit starter" % weapon)
		check(run.ability_level("ember_edge") == AbilityRules.MAX_PROC_LEVEL - 1,
			"%s retains only the earned Ember ranks" % weapon)
	restored.unbind()
	restored.free()
	replica.free()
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
	check(is_equal_approx(engine.stat("move_mult"), -0.03), "Heavy Robes trades movement for spell power")
	check(is_equal_approx(engine.stat_for("staff", "spell_damage_mult"), 1.0 / 6.0),
		"the robe's 20 spell power points give a bounded spell bonus")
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
	var actor := carrier("bow_short")
	caster.bind(actor, null, 1, 1, "bow_short")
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
	var archer := carrier("bow_short")
	var bow := RunPlayerScript.new()
	bow.bind(archer, null, 2, 2, "bow_short")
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
	check(is_equal_approx(float(caster.spell_plan(100.0, "staff").damage), previous + 16.0),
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
	check(is_equal_approx(caster.engine.move_scale(), 0.70), "ten robes trade movement without pinning speed at the floor")
	check(is_equal_approx(caster.engine.stat("max_hp_mult"), -0.8 + 2.0),
		"Glass Cannon costs its full pool share even with Bribe health")
	var bribe: Dictionary = caster.engine.on_player_damaged(5.0, -1)
	check(is_equal_approx(float(bribe.requests[0].amount), -40.0), "a full Bribe pays for its health on every hit")
	check(caster.engine.add_mod("brawler"), "a hybrid staff can take the melee bargain")
	var sword := carrier("sword_short")
	var fighter := RunPlayerScript.new()
	fighter.bind(sword, null, 2, 2, "sword_short")
	var bare: float = fighter.engine.melee_damage_multiplier()
	check(fighter.engine.add_mod("brawler", 3) and is_equal_approx(fighter.engine.melee_damage_multiplier() - bare, 3.0 * (0.30 - 0.12)),
		"three Brawler bonuses and all three global costs are applied to the actual hand")
	fighter.free()
	sword.free()
	caster.free()
	actor.free()


func _check_cue_scope() -> void:
	var actor := carrier("bow_short")
	var runner = actor.ability
	var caster = RunPlayerScript.new()
	caster.bind(actor, null, 1, -1, "bow_short")
	check(ProcFixture.prepare(actor, "bow_short", "barrage"), "the archer owns Barrage")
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
	# Broad Arc adds skill power even once its cleave budget is full. Price
	# the active wave first, then measure only the damage Slow Cut defers.
	var immediate: float = 100.0 * caster.ability_damage_multiplier("any") * caster.engine.melee_damage_multiplier()
	caster.engine.add_mod("time_claws", 2)
	var contact: float = 100.0 * caster.ability_damage_multiplier("any") * caster.engine.melee_damage_multiplier()
	var requests: Array = caster.engine.on_hit({"target": actor, "damage": contact, "is_melee": true})
	var deferred := 0.0
	for request in requests:
		if request.kind == "wound":
			deferred += float(request.damage)
	var bonus := 2.0 * float(Mods.get_mod("time_claws").stats.melee_damage_mult)
	check(is_equal_approx(contact, immediate) and is_equal_approx(deferred, immediate * bonus),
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


func _heal_amount(requests: Array, id: String) -> float:
	var amount := 0.0
	for request in requests:
		if request.get("kind") == "heal" and request.get("mod") == id:
			amount += float(request.amount)
	return amount


func _healing_target(world: Node3D, director, hp: float) -> BloodSpawn:
	var target := BloodSpawn.new()
	target.configure({"form": 0}, 10.0, 1.0, 1.0)
	target.position = Vector3(0, 0, -2)
	world.add_child(target)
	target.set_physics_process(false)
	target.health = hp
	director._mob_specs[target.get_instance_id()] = {"kind": "blood_spawn"}
	return target


func _check_flat_healing() -> void:
	var excluded: Array[String] = []
	for row in Mods.all():
		if row.id not in ["heal_on_hit", "heal_on_kill"]: excluded.append(str(row.id))
	var rng := RandomNumberGenerator.new()
	rng.seed = 721
	for tags: Array in [["sword", "melee", "any"], ["bow", "ranged", "any"], ["staff", "any"]]:
		var offers := Mods.deal(rng, Mods.promise(Mods.CHEST_HEALTH, Mods.RARITY_COMMON), 3, excluded, tags)
		check(offers.size() == 2 and offers.has("heal_on_hit") and offers.has("heal_on_kill"),
			"a short Health shelf actually deals both healing upgrades to " + str(tags))
	var world := Node3D.new()
	root.add_child(world)
	var director := Director.new()
	director.world = world
	director.stage = world
	director.run_active = true
	director.run_seed = 721
	var actor := carrier("sword_short")
	actor.authoritative = true
	actor.slot = 7
	actor.set_physics_process(false)
	actor.rig.set_physics_process(false)
	var caster := RunPlayerScript.new()
	caster.bind(actor, director, 1, 17, "sword_short")
	director.players[1] = caster
	check(caster.take_mod("heal_on_hit").ok and caster.take_mod("heal_on_kill").ok,
		"the player can acquire both healing upgrades")
	var target := _healing_target(world, director, 100.0)
	var combat := Body.Combat.new()
	combat.actor = actor
	combat.source_id = actor.slot
	actor.health = 20.0
	combat._resolve_melee_contact("right", {"damage": 10.0, "victims": {}, "reach": 2.2,
		"variant": "ability", "melee_foley": true}, target, target.get_aim_position(), false)
	var arrow := Arrow.new()
	world.add_child(arrow)
	arrow.source_id = actor.slot
	arrow.damage = 10.0
	arrow.on_hit = caster.hit_hook()
	arrow._apply_body_hit(target, target.get_aim_position(), false)
	var spell := SpellProjectile.new()
	spell.source_id = actor.slot
	spell.damage = 10.0
	spell.on_hit = caster.hit_hook({}, spell.element)
	spell._apply_direct(target, target.get_aim_position())
	# The physical arrow benefits from the cut's Bleed; the fire spell does not.
	check(is_equal_approx(target.health, 69.7) and is_equal_approx(actor.health, 23.0),
		"melee, arrow and spell contacts each heal one HP in the same beat")
	caster.melee_hit(target, "right", 0.0, false, Traits.Hit.MELEE)
	director._client = true
	arrow.on_hit.call(target, target.get_aim_position(), 10.0, false, 1.0)
	director._client = false
	target.set_meta(&"admin_practice", true)
	arrow.on_hit.call(target, target.get_aim_position(), 10.0, false, 1.0)
	target.remove_meta(&"admin_practice")
	check(is_equal_approx(actor.health, 23.0), "zero damage, replica receipts and practice targets cannot heal")
	actor.health = actor.max_health - 0.5
	arrow._apply_body_hit(target, target.get_aim_position(), false)
	check(is_equal_approx(actor.health, actor.max_health), "on-hit healing cannot overfill health")
	check(caster.take_mod("heal_on_hit").ok and caster.take_mod("heal_on_kill").ok,
		"a second copy increases both healing amounts")
	actor.health = 20.0
	target.health = 10.0
	arrow._apply_body_hit(target, target.get_aim_position(), false)
	check(not target.alive and caster.kills == 1 and is_equal_approx(actor.health, 26.0),
		"a lethal hit pays two HP for contact and four HP for the kill at two stacks")
	arrow._apply_body_hit(target, target.get_aim_position(), false)
	caster.proc_hit(target, true, 10.0)
	check(caster.kills == 1 and is_equal_approx(actor.health, 26.0), "the corpse cannot pay either reward again")
	var secondary := _healing_target(world, director, 10.0)
	secondary.take_damage(10.0, actor.slot, false)
	caster.proc_hit(secondary, true, 10.0)
	check(caster.kills == 2 and is_equal_approx(actor.health, 30.0), "a secondary kill heals without an extra on-hit proc")
	var foreign := _healing_target(world, director, 10.0)
	foreign.take_damage(10.0, actor.slot + 1, false)
	caster.proc_hit(foreign, true, 10.0)
	check(caster.kills == 2 and is_equal_approx(actor.health, 30.0), "another player's kill cannot pay this player")
	var healthy := _healing_target(world, director, 100.0)
	for _copy in 2:
		caster.engine.remove_acquired("heal_on_hit")
		caster.engine.remove_acquired("heal_on_kill")
	arrow._apply_body_hit(healthy, healthy.get_aim_position(), false)
	check(is_equal_approx(actor.health, 30.0), "dropping all copies stops on-hit healing immediately")
	var stacked := ProcEngineScript.new(721, 1)
	stacked.add_mod("heal_on_hit", 2)
	stacked.add_mod("heal_on_kill", 2)
	stacked.add_mod("health_shot")
	stacked.add_mod("grim_harvest")
	var ctx := {"target": healthy, "event": Traits.Hit.PROJECTILE, "damage": 10.0}
	for hit in 2:
		var paid := stacked.on_hit(ctx)
		check(_heal_amount(paid, "heal_on_hit") == 2.0 and _heal_amount(paid, "health_shot") == (2.0 if hit == 0 else 0.0),
			"flat healing bypasses Leech Shot's cooldown without changing Leech Shot")
	stacked.advance(1.0)
	var later := stacked.on_hit(ctx)
	check(_heal_amount(later, "heal_on_hit") == 2.0 and _heal_amount(later, "health_shot") == 2.0,
		"Leech Shot's separate one-second cooldown still expires")
	for gibbed in [false, true]:
		var paid := stacked.on_kill({"gibbed": gibbed})
		check(_heal_amount(paid, "heal_on_kill") == 4.0 and _heal_amount(paid, "grim_harvest") == (4.0 if gibbed else 2.0),
			"flat kill healing is linear and never borrows Grim Harvest's base or gib bonus")
	check(_heal_amount(stacked.on_hit({"target": healthy, "damage": 0.0}), "heal_on_hit") == 0.0,
		"a zero-damage event cannot pay flat healing at the proc boundary")
	caster.unbind()
	caster.free()
	combat.free()
	spell.free()
	director.free()
	actor.free()
	world.free()
