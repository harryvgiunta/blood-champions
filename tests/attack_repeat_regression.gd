extends SceneTree
## Explicit normal combat clocks, imported rigs, and real swept collisions.
## --case=timing|staff|families|chain|world|interrupt|input|status limits a rehearsal.
## --capture-dir=<absolute directory> renders selected timing cases to PNG.
const Body = preload("res://scripts/warband/warband_body.gd")
const Effects = preload("res://scripts/warband/warband_abilities.gd")
const Player = preload("res://scripts/roguelite/run_player.gd")
const State = preload("res://scripts/player_state.gd")
const Fixture = preload("res://tests/combat_proc_fixture.gd")
const Arrow = preload("res://scripts/arrow.gd")
const Spell = preload("res://scripts/spell_projectile.gd")
const Controls = preload("res://scripts/warband/possession_controller.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const Combat = preload("res://scripts/combat.gd")
const Weapons = preload("res://scripts/roguelite/weapon_registry.gd")
const DT := 1.0 / 240.0

class Field extends Node3D:
	var projectiles: Array = []
	var guards: Array = []
	var receipts: Array[Dictionary] = []
	func contains(at: Vector3) -> bool:
		return global_position.distance_to(at) < 40.0
	func _arm_projectile(projectile, actor) -> void:
		projectile.lag_ticks = int(actor.combat.lag_ticks)
	func _projectile_exclude(actor) -> Array[RID]:
		return [actor.get_rid()]
	func _keep_projectile(projectile) -> void:
		projectile.set_physics_process(false)
		projectiles.append(projectile)
		receipts.append({"script": projectile.get_script(), "id": projectile.ability_id})

class Host extends "res://scripts/roguelite/run_director.gd":
	var credits := 0
	var income := 0
	func _award_gold(amount: int, _combat_receipt: bool) -> void:
		income += amount
	func _broadcast(_event: Dictionary) -> void:
		pass
	func execute_effect(run, effect: Dictionary) -> void:
		if effect.kind == "kill_credit": credits += 1
		super(run, effect)

class Victim extends Body:
	var paid: Array[float] = []
	var last_hitter := -1
	func take_damage(amount: float, source: int, headshot: bool = false,
			react: bool = true, weapon_class: String = "", incoming := Vector3.ZERO) -> void:
		var before := health
		last_hitter = source
		super(amount, source, headshot, react, weapon_class, incoming)
		if health < before: paid.append(before - health)

class Mortal extends "res://scripts/roguelite/blood_spawn.gd":
	var paid: Array[float] = []
	func take_damage(amount: float, source: int, headshot := false) -> void:
		var before := health
		super(amount, source, headshot)
		if health < before: paid.append(before - health)

var world := Field.new()
var director := Host.new()
var body := Body.new()
var effects := Effects.new()
var run := Player.new()
var controls := Controls.new()
var target := Victim.new()
var other := Victim.new()
var flights: Array = []
var starts: Array[Dictionary] = []
var cues: Array[Dictionary] = []
var releases: Array[Dictionary] = []
var fixture_nodes: Array[Node] = []
var checks := 0
var failures := 0
var clock := 0.0
var case_name := "setup"
var selected := ""
var selected_weapon := ""
var capture_dir := ""
var success_seed := -1
var reseed := false

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("ATTACK_REPEAT_FAIL %s: %s" % [case_name, message])

func near(actual: float, expected: float, message: String, tolerance := 0.004) -> void:
	check(absf(actual - expected) <= tolerance,
		"%s actual=%.6f expected=%.6f" % [message, actual, expected])

func wants(group: String) -> bool:
	return selected.is_empty() or selected == group

func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--case="): selected = arg.trim_prefix("--case=")
		if arg.begins_with("--capture-dir="): capture_dir = arg.trim_prefix("--capture-dir=")
		if arg.begins_with("--weapon="): selected_weapon = arg.trim_prefix("--weapon=")
	check(selected in ["", "timing", "staff", "families", "chain", "world", "interrupt", "input", "status"], "known case selector")
	root.add_child(world)
	current_scene = world
	body.authoritative = true
	world.add_child(body)
	body.configure(1, "Queue caster", Vector3.ZERO)
	controls.active_actor = body
	body.set_physics_process(false)
	body.set_process(false)
	body.rig.set_physics_process(false)
	body.combat.target_mask = 2
	body.add_child(run)
	run.set_physics_process(false)
	director.world = world
	director.stage = world
	director.run_active = true
	director.run_seed = 881
	director._floor_serial = 4
	director.players[1] = run
	run.bind(body, director, 1, 1, "sword_short")
	world.add_child(effects)
	effects.setup(world, null)
	effects.bind_body(body)
	effects.set_physics_process(false)
	effects.child_entered_tree.connect(func(node):
		if node is Arrow or node is Spell:
			node.set_physics_process(false)
			flights.append(node)
			world.receipts.append({"script": node.get_script(), "id": node.ability_id if node is Arrow else node.performance_id}))
	body.fired.connect(func(_slot, origin, direction, speed, charge):
		releases.append({"at": clock, "charge": charge})
		check(director.fire(body, origin, direction, speed, charge), "director accepts actual basic shaft"))
	body.ability.activated.connect(func(id, _definition):
		starts.append({"id": id, "at": clock, "rate": body.ability.playback_rate,
			"charge": body.ability.charge, "bonus": run.extra_attacks.active}))
	body.ability.cue.connect(func(id, cue, index):
		cues.append({"id": id, "cue": cue, "index": index, "at": clock}))
	for victim in [target, other]:
		victim.slot = 10 if victim == target else 11
		victim.authoritative = true
		world.add_child(victim)
		victim.configure(victim.slot, "Real victim", Vector3(20, 0, 0))
		victim.set_physics_process(false)
		victim.set_process(false)
		victim.rig.set_physics_process(false)
		victim.rig.apply_loadout(State.build_loadout("", "", {}))
		for child in victim.get_children():
			if child is CollisionShape3D and child.shape is CapsuleShape3D:
				child.shape.radius = 0.7
				child.shape.height = 2.4
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 1, 80)
	floor_shape.shape = box
	floor_body.add_child(floor_shape)
	floor_body.position.y = -0.5
	world.add_child(floor_body)
	var oracle := RandomNumberGenerator.new()
	for candidate in 65536:
		oracle.seed = candidate
		if oracle.randf() < 0.01 and oracle.randf() < 0.01:
			success_seed = candidate
			break
	check(success_seed >= 0, "independent oracle finds successful ordinary chance rolls")
	if not capture_dir.is_empty(): _camera()
	fixture_nodes = world.get_children()
	await physics_frame
	await physics_frame
	if wants("timing"):
		_bow_profiles()
		await _melee_balance()
		await _timing()
		await _patterns()
	if wants("timing") or selected == "staff":
		_staff_cadence()
		await _staff_melee_repeat()
	if wants("families"): await _families()
	if wants("chain"): await _chain()
	if wants("world"): await _world_cases()
	if wants("interrupt"): await _interruptions()
	if wants("input"): await _input_cases()
	if wants("status"): await _status()
	run.unbind()
	controls.free()
	director.free()
	world.free()
	print("ATTACK_REPEAT_REGRESSION checks=", checks, " failures=", failures)
	quit(int(failures != 0))

func reset(weapon: String, skill: String, basic := false, haste := false) -> void:
	controls._end_attack(body)
	body.combat.stop()
	run.clear_extra_attacks()
	for node in flights + world.projectiles:
		if is_instance_valid(node): node.free()
	flights.clear()
	world.projectiles.clear()
	for node in world.get_children():
		if not fixture_nodes.has(node): node.free()
	world.receipts.clear()
	effects.practice_elements.clear()
	run._wounds.clear()
	director.elements.clear()
	director._mob_specs.clear()
	director._mobs = [target, other]
	director._client = false
	run.engine.replace_stacks({})
	run.engine.streak = 0
	run.engine.rng.seed = 413789
	body.authoritative = true
	body.revive()
	body.position = Vector3.ZERO
	body.rig.global_basis = Basis.IDENTITY
	body.rig.apply_loadout(State.build_loadout(weapon, "", {}))
	body.combat.stagger_time = 0.0
	body.combat.set_motion(Vector3.ZERO, false, true)
	check(Fixture.prepare(body, weapon, skill), "real kit owns " + skill)
	if basic: body.ability.roll_sample = func(): return 1.0
	if haste:
		check(run.engine.add_mod("rapid_fire"), "normal haste equips")
		if body.rig.staff_active:
			check(run.engine.add_mod("spell_cast", 2), "staff haste includes two Spell Cast stacks")
		run.apply_stats()
	# These cases isolate cadence/recursion; exhaustion has its own regression.
	body.max_stamina = 100000.0
	body.stamina = body.max_stamina
	for victim in [target, other]:
		victim.revive()
		Body.HitFeedback.stop(victim)
		victim.max_health = 100000.0
		victim.health = 100000.0
		victim.collision_layer = 2
		victim.position = Vector3(0, 0, -1.15 if weapon == "sword_short" else -5) if victim == target else Vector3(15, 0, -5)
		victim.paid.clear()
		if victim.has_meta(&"run_kill_booked"): victim.remove_meta(&"run_kill_booked")
		victim.force_update_transform()
		director._mob_specs[victim.get_instance_id()] = {"kind": "watcher"}
	body.combat.set_aim(target.get_aim_position())
	starts.clear()
	cues.clear()
	releases.clear()
	clock = 0.0
	reseed = false

func synchronize() -> void:
	await physics_frame
	await physics_frame

func tick(delta := DT) -> void:
	clock += delta
	if reseed: run.engine.rng.seed = success_seed
	for node in flights + world.projectiles:
		if is_instance_valid(node) and not node.is_queued_for_deletion(): node._physics_process(delta)
	body.ability.advance(delta)
	body.combat.advance(delta)
	body.rig.advance_animation(delta)
	run._physics_process(delta)

func advance(seconds: float) -> void:
	var end := clock + seconds
	while clock < end - 0.0000001: tick(minf(DT, end - clock))

func idle() -> bool:
	return not body.ability.active and body.rig.phase == "READY" and body.combat.melee_progress >= 1.0

func finish(limit := 8.0) -> void:
	var deadline := clock + limit
	while clock < deadline and (not idle() or run.extra_attacks.active or run.extra_attacks.pending > 0): tick()
	check(idle() and not run.extra_attacks.active and run.extra_attacks.pending == 0, "finite full recovery and queue cleanup")
	near(body.rig.extra_attack_rate, 1.0, "normal rate restored")

func start() -> void:
	if body.rig.staff_active:
		check(body.combat.begin_staff(), "normal staff admission")
	elif body.rig.weapon == "bow":
		check(body.combat.begin_draw(), "normal bow admission")
		if body.rig.is_crossbow():
			check(body.rig.phase in ["RELEASE", "ABILITY"], "a crossbow commits on the press")
			return
		var deadline := clock + 4.0
		while body.rig.phase == "DRAWING" and clock < deadline: tick()
		check(body.rig.phase == "HOLDING", "baseline draw reaches full charge")
		body.combat.release_draw()
	else:
		check(body.combat.begin_melee("right", "diagonal_right"), "normal melee admission")

func _bow_profiles() -> void:
	for row in [["bow_short", 1.0, 0.28, 0.475, 3.0, 1.0, 35.0, 1.0],
		["bow_recurve", 2.0, 0.28, 0.95, 2.25, 1.0, 38.0, 1.18],
		["bow_long", 3.0, 0.28, 0.95, 1.5, 1.0, 60.0, 1.36],
		["xbow_heavy", 0.0, 0.14, 0.96, 1.0, 1.0, 90.0, 1.15],
		["xbow_auto", 0.0, 0.12, 0.22, 1.0, 1.0, 16.0, 0.55]]:
		case_name = "base_cadence/" + row[0]
		reset(row[0], "snap_shot", true)
		near(body.rig.charge_seconds(), row[1] / (row[4] * row[5]), "base draw and unchanged run modifier")
		near(body.rig.release_seconds(), row[2] / row[4], "base release cadence")
		near(body.rig.recover_seconds(), row[3] / row[4], "base recovery cadence")
		check(Rules.main_item(body.rig) == row[0], "ability fallback keeps the equipped ranged identity")
		var options := Rules.starter_options_for_item(State.ITEMS[row[0]])
		var crossbow: bool = row[0] in ["xbow_heavy", "xbow_auto"]
		check(options.has("belfry_bolt") == crossbow and options.has("heron_flight") != crossbow,
			"compacted bow indices keep their distinct starter specialties")
		for charge in [0.0, 0.4, 1.0]:
			near(Combat.damage_for(body.rig.bow_index, charge), row[6] if crossbow else row[6] * charge, "only drawn bows scale with charge")
		if row[0] in ["bow_long", "xbow_heavy", "xbow_auto"]:
			near(Rules.damage_for({"effect": {"kind": "projectile"}}, body.rig), row[6], "ability fallback uses this bow's damage")
		start()
		check(world.projectiles.size() == 1, "one actual basic projectile is launched")
		if world.projectiles.size() == 1:
			near(world.projectiles[0].damage, row[6] * row[7], "actual run shot retains its damage modifier")
		finish()
		var cycle: float = (row[1] / row[5] + row[2] + row[3]) / row[4]
		near(clock, cycle / row[5] if crossbow else cycle, "complete shot cadence with the equipped profile", DT * 3.0)
	case_name = "flat_damage_before_multipliers"
	reset("bow_recurve", "snap_shot", true)
	run.engine.replace_stacks({"broadhead": 3, "heavy_caliber": 1, "slow_hammer": 1, "lucky_charm": 1})
	run.apply_stats()
	body.rig.trinket_stats = {"flat_ranged": 4.0, "ranged_damage": 0.25}
	check(body.combat.begin_draw(), "start a half-draw with both flat bonuses")
	advance(body.rig.charge_seconds() * 0.5)
	run.engine.rng.seed = success_seed
	body.combat.release_draw()
	check(world.projectiles.size() == 1 and world.projectiles[0].crit, "one real critical arrow")
	if world.projectiles.size() == 1:
		var expected := (38.0 + 4.0 + 3.0) * 0.5 * 1.25 * 1.16 * 1.5 * 1.18 * 2.0
		near(world.projectiles[0].damage, expected, "both flats scale with draw, gear, Heavy Caliber, Slow Hammer, profile and crit exactly once")
	finish()
	case_name = "starter_twig_bow"
	check(Weapons.has("bow_twig") and Weapons.is_default("bow_twig"), "Twig Bow is the starter ranged weapon")
	reset("bow_twig", "snap_shot", true)
	near(Combat.damage_for(body.rig.bow_index, 1.0), 20.0, "Twig Bow deals 20 base damage at full draw")
	start()
	check(world.projectiles.size() == 1, "Twig Bow launches one real arrow")
	finish()
	case_name = "removed_weapon"
	check(not Weapons.has("bow_removed_legacy") and Weapons.get_weapon("bow_removed_legacy").is_empty(), "removed weapon cannot enter the armory")
	run.set_weapon("bow_removed_legacy")
	check(run.weapon_id.is_empty() and run.active_profile().is_empty(), "removed weapon resolves to an empty run hand, never a replacement bow")
	var invalid := State.build_loadout("bow_removed_legacy", "shield_wood", {})
	body.rig.apply_loadout(invalid)
	check(invalid.main.is_empty() and body.rig.weapon == "none" and body.rig.shield_equipped,
		"removed main item leaves the hand empty and preserves the explicitly chosen shield")

func _melee_balance() -> void:
	for row in [["dagger_iron", "quick_stab", "diagonal_right", 0.525 / 1.15, 14.0],
		["dagger_iron", "quick_stab", "overhead", 0.625 / 1.15, 28.0],
		["dagger_iron", "quick_stab", "stab", 0.5 / (3.0 * 1.15), 14.0],
		["branch_heavy", "heavy_swing", "diagonal_right", 0.92, 18.0]]:
		case_name = "melee_balance/" + row[0] + "/" + row[2]
		reset(row[0], row[1], true)
		if row[0] == "branch_heavy": target.position = Vector3(0, 0, -1.15)
		await synchronize()
		check(body.combat.begin_melee("right", row[2]), "balanced swing is admitted")
		near(body.rig.melee_seconds("right"), row[3], "actual committed swing duration keeps run and passive rates")
		near(body.combat._swing_state("right").damage, row[4], "committed hit carries the balanced weapon damage")
		finish()
		near(clock, row[3], "actual melee recovery completes on the balanced clock", DT * 3.0)
		if row[0] == "branch_heavy":
			check(target.paid.size() == 1, "heavy branch lands one actual hit")
			near(100000.0 - target.health, 18.0, "heavy branch pays twenty percent more on collision", 0.02)
	reset("sword_short", "quick_cut", true)
	near(body.rig.swing_interval("right", "stab"), 0.5, "iron dagger balance does not slow an unrelated sword thrust")

func _timing() -> void:
	for kit in [["sword_short", "quick_cut"], ["bow_short", "snap_shot"],
		["bow_long", "snap_shot"], ["bow_recurve", "snap_shot"],
		["xbow_heavy", "snap_shot"], ["xbow_auto", "snap_shot"], ["staff_bone", "splinter_bolt"],
		["sword_short", "double_slash"], ["bow_short", "barrage"]]:
		if not selected_weapon.is_empty() and kit[0] != selected_weapon: continue
		for basic in ([false, true] if kit[0] != "staff_bone" and kit[1] not in ["double_slash", "barrage"] else [false]):
			for haste in [false, true]:
				case_name = "timing/%s/%s/basic=%s/haste=%s" % [kit[0], kit[1], basic, haste]
				reset(kit[0], kit[1], basic, haste)
				await synchronize()
				start()
				finish()
				var baseline := clock
				var baseline_starts := starts.duplicate(true)
				var baseline_cues := cues.duplicate(true)
				advance(0.5)
				var paid := target.health
				var hits := target.paid.size()
				check(hits > 0, "baseline reaches a real victim collider")
				if not basic:
					var contacts := 6 if kit[1] == "barrage" else (2 if kit[1] == "double_slash" else 1)
					check(hits == contacts, "independent authored contact count")
					# Every previous physical contact exposes the target by another 3%.
					var authored := {"quick_cut": 24.0, "double_slash": 27.0 * 2.03, "barrage": 15.0 * (6.0 + 0.03 * 15), "splinter_bolt": 32.0}
					if authored.has(kit[1]): near(100000.0 - paid, authored[kit[1]], "independent authored damage", 0.15)
				reset(kit[0], kit[1], basic, haste)
				await synchronize()
				run.queue_extra_attacks(1)
				run._physics_process(0.0)
				check(run.extra_attacks.active and body.rig.phase != "READY", "queue commits a real animated attack")
				near(body.rig.extra_attack_rate, 5.0, "bonus multiplier is exactly five")
				var pose := _pose()
				await capture("start")
				advance(baseline / 10.0)
				check(_pose() != pose, "imported skeleton changes pose during the bonus")
				await capture("middle")
				if body.rig.weapon == "bow" or body.rig.staff_active:
					while world.receipts.is_empty() and clock < baseline: tick()
					check(not world.receipts.is_empty(), "bonus launches real projectile geometry")
					if not capture_dir.is_empty(): advance(0.025)
					await capture("projectile")
				finish()
				near(clock, baseline / 5.0, "full draw/windup/cues/recovery duration scales by five", DT * 8.0)
				await capture("finish")
				advance(0.5)
				near(target.health, paid, "bonus pays normal authored damage, not an echo scalar", 0.1)
				check(target.paid.size() == hits, "authored contact count stays unchanged")
				check(starts.size() == baseline_starts.size(), "bonus rerolls ordinary ability admission")
				if not starts.is_empty() and not baseline_starts.is_empty():
					check(starts[0].id == kit[1], "exact normal ability identity")
					near(starts[0].rate, baseline_starts[0].rate * 5.0, "ability playback includes ordinary haste")
					if body.rig.weapon == "bow": near(starts[0].charge, 1.0, "bonus ability auto-releases at full charge")
				check(cues.size() == baseline_cues.size(), "all authored beats retained")
				for i in mini(cues.size(), baseline_cues.size()):
					near(cues[i].at, baseline_cues[i].at / 5.0, "authored cue timing", DT * 8.0)
				for release in releases: near(release.charge, 1.0, "basic bonus shaft auto-releases fully drawn")
				for receipt in world.receipts:
					if kit[0] == "staff_bone":
						check(receipt.script == Spell and receipt.id == kit[1], "real named SpellProjectile, not echo art")
					else:
						check(receipt.script == Arrow and (basic or receipt.id == kit[1]), "real named Arrow, not echo art")
				for node in flights + world.projectiles:
					if not is_instance_valid(node) or node.is_queued_for_deletion(): continue
					node._physics_process(12.0)
					check(node.is_queued_for_deletion(), "real projectile has a finite cleanup deadline")

func _patterns() -> void:
	case_name = "authored_split_pattern"
	reset("bow_short", "barrage")
	await synchronize()
	check(run.engine.add_mod("split_fletching", 2), "static split upgrade equips")
	run.queue_extra_attacks(1)
	finish()
	advance(0.5)
	check(world.receipts.size() == 8 and starts.size() == 1,
		"six authored Barrage releases plus two static split shafts remain one attack")
	var strength: float = run.ability_damage_multiplier("bow")
	# The first beat carries both extra shafts, before the five later looses.
	var shares := 1.0 + 0.25 * (1.03 + 1.06) + 5.0 + 0.03 * (3 + 4 + 5 + 6 + 7)
	near(100000.0 - target.health, 15.0 * shares * strength, "split shafts deal a quarter of a powered arrow with Bleed exposure", 0.15)
	for basic_root in [true, false]:
		case_name = "fresh_ability_selection/" + str(basic_root)
		reset("sword_short", "quick_cut", basic_root)
		await synchronize()
		start()
		run.queue_extra_attacks(1)
		body.ability.roll_sample = func(): return 0.0 if basic_root else 1.0
		finish()
		check(starts.size() == 1 and target.paid.size() == 2,
			"bonus performs fresh ordinary ability selection, rather than copying the root")
		if starts.size() == 1:
			check((starts[0].at > 0.0) == basic_root, "the selected ability belongs to the intended root or bonus")

func _families() -> void:
	for mod in ["echo_cast", "chain_cast", "spell_siphon", "spellstorm", "lucky_single", "lucky_pair", "lucky_triple", "double_tap", "double_nock", "hunters_focus"]:
		case_name = "family/" + mod
		var weapon := "staff_bone" if mod in ["spell_siphon", "spellstorm"] else "bow_short"
		reset(weapon, "splinter_bolt" if weapon == "staff_bone" else "snap_shot")
		await synchronize()
		check(run.engine.add_mod(mod), "equips queue-producing family")
		run.apply_stats()
		reseed = true
		run.engine.rng.seed = success_seed
		start()
		var deadline := clock + 3.0
		while run.extra_attacks.pending == 0 and not run.extra_attacks.active and clock < deadline: tick()
		check(run.extra_attacks.pending > 0 or run.extra_attacks.active, "family routes into shared normal-attack queue")
		run.engine.replace_stacks({})
		run.apply_stats()
		reseed = false
		finish()
		advance(0.5)
		check(starts.size() >= 2 and target.paid.size() >= 2, "family produces a second real ability and collision")
		check(run.engine.streak >= 2, "bonus collision invokes normal on-hit listeners")
	for weapon in ["sword_short", "staff_bone"]:
		reset(weapon, "quick_cut" if weapon == "sword_short" else "splinter_bolt")
		for mod in ["double_tap", "double_nock", "hunters_focus"]:
			check(not run.engine.add_mod(mod), "bow family refuses " + weapon)

func _chain() -> void:
	for mod in ["echo_cast", "lucky_single"]:
		case_name = "unrestricted_recursive_chain/" + mod
		reset("staff_bone", "splinter_bolt")
		await synchronize()
		check(run.engine.add_mod(mod), "recursive ordinary proc equips")
		reseed = true
		run.engine.rng.seed = success_seed
		start()
		var normal_rate: float = starts[0].rate
		var deadline := clock + 20.0
		while starts.size() < 41 and clock < deadline: tick()
		check(starts.size() >= 41, "at least forty bonus generations execute; no depth/total/pending cap")
		for i in range(1, starts.size()):
			near(starts[i].rate, normal_rate * 5.0, "recursive rate never compounds to twenty-five")
			if i > 1 and mod == "echo_cast":
				near(starts[i].at - starts[i - 1].at, 0.7 / (normal_rate * 5.0), "every generation finishes its own full animation", DT * 4.0)
		# Remove the actual source to end the chain; production has no cap.
		run.engine.replace_stacks({})
		run.apply_stats()
		reseed = false
		finish()
		advance(0.5)
		check(target.paid.size() >= 41 and run.engine.streak >= 41, "recursive real spells pay and roll ordinary on-hit effects")

func _world_cases() -> void:
	for mode in ["live_aim", "miss", "cover", "stale_floor"]:
		case_name = "world/" + mode
		reset("bow_short", "snap_shot")
		other.position = Vector3(4, 0, -5)
		other.force_update_transform()
		await synchronize()
		run.queue_extra_attacks(1)
		run._physics_process(0.0)
		var wall: StaticBody3D
		match mode:
			"live_aim": body.combat.set_aim(other.get_aim_position())
			"miss": body.combat.set_aim(Vector3(-15, 2, -5))
			"stale_floor": director._floor_serial += 1
			"cover":
				wall = StaticBody3D.new()
				var shape := CollisionShape3D.new()
				var box := BoxShape3D.new()
				box.size = Vector3(5, 4, 0.3)
				shape.shape = box
				wall.add_child(shape)
				wall.position = Vector3(0, 1.5, -2.5)
				world.add_child(wall)
				await synchronize()
		finish()
		advance(0.8)
		check(target.paid.is_empty(), "no remembered target damage through miss/cover/floor/retarget")
		check((not other.paid.is_empty()) == (mode == "live_aim"), "live aim, not stamped endpoints, decides collision")
		if is_instance_valid(wall): wall.free()

func _interruptions() -> void:
	for mode in ["stop", "menu", "focus", "stagger", "death", "downed", "authority", "client", "gear", "floor"]:
		case_name = "interrupt/" + mode
		reset("staff_bone", "splinter_bolt")
		await synchronize()
		run.queue_extra_attacks(3)
		run._physics_process(0.0)
		check(run.extra_attacks.active, "committed attack exists before interruption")
		match mode:
			"stop": controls._perform(body, "stop", null)
			"menu": controls.cancel_attack()
			"focus": controls._notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
			"stagger": body.combat.stagger(0.5)
			"death": body.take_damage(body.health * 2.0, 99, false)
			"downed": body.enter_downed()
			"authority": body.authoritative = false
			"client": director._client = true
			"gear": body.rig.apply_loadout(State.build_loadout("sword_short", "", {}))
			"floor": director._floor_serial += 1
		advance(0.6)
		check(run.extra_attacks.pending == 0 and not run.extra_attacks.active, "interrupt clears current and all queued attacks")
		near(body.rig.extra_attack_rate, 1.0, "interrupt restores normal speed")
		check(target.paid.is_empty(), "cancelled windup cannot emit damage")

func _input_cases() -> void:
	for weapon in ["bow_short", "xbow_auto"]:
		case_name = "mouse_up/" + weapon
		reset(weapon, "snap_shot")
		await synchronize()
		check(controls._perform(body, "attack_down", {"aim": target.get_aim_position(), "variant": "diagonal_right"}), "real held input accepted")
		run.queue_extra_attacks(1)
		var deadline := clock + 5.0
		while not run.extra_attacks.active and clock < deadline:
			controls._step_attack(body)
			tick()
		var phase := "ABILITY" if body.rig.is_crossbow() else "DRAWING"
		check(run.extra_attacks.active and body.rig.phase == phase, "queued bonus takes priority over held next shot")
		advance(body.rig.charge_seconds() * 0.25)
		var before := starts.size()
		controls._perform(body, "attack_up", target.get_aim_position())
		check(run.extra_attacks.active and body.rig.phase == phase and starts.size() == before,
			"ordinary mouse-up neither cancels nor repeats a committed bonus shot")
		finish()
		advance(0.5)
		check(starts.size() == 2, "held root plus one bonus, no stolen extra normal attack")
		if starts.size() == 2: near(starts[1].charge, 1.0, "mouse-up still leaves full-charge bonus")

func _status() -> void:
	case_name = "secondary_wounds"
	reset("sword_short", "quick_cut")
	await synchronize()
	check(run.engine.add_mod("time_claws"), "normal hit wound equips")
	run.queue_extra_attacks(2)
	finish()
	check(target.paid.size() >= 2 and run.engine.streak == 2, "both real bonus cuts book ordinary wounds")
	var before: int = run.engine.events
	var health: float = target.health
	advance(1.5)
	check(target.health < health, "real secondary wound damage executes")
	check(run.engine.events == before and run.engine.streak == 2 and run.extra_attacks.pending == 0,
		"secondary wound ticks do not recursively enter normal hit hooks")
	case_name = "real_queued_lethal_receipt"
	reset("bow_short", "snap_shot")
	# Warband fighters are downed before death. Use a real hostile's lethal
	# path for kill-credit evidence, not a player pretending to be mortal.
	target.position.x = 20.0
	var mortal := Mortal.new()
	mortal.configure({"seed": 41}, 16.0 / 28.0, 1.0, 1.0)
	mortal.position = Vector3(0, 0, -5)
	world.add_child(mortal)
	mortal.set_physics_process(false)
	mortal.defeated.connect(director._on_enemy_defeated)
	director._mobs.append(mortal)
	director._mob_specs[mortal.get_instance_id()] = {"kind": "blood_spawn"}
	body.combat.set_aim(mortal.get_aim_position())
	run.kills = 0
	director.credits = 0
	director.total_kills = 0
	director.income = 0
	await synchronize()
	check(run.engine.add_mod("double_tap"), "lethal bonus source equips")
	reseed = true
	start()
	var deadline := clock + 3.0
	while mortal.paid.is_empty() and clock < deadline: tick()
	check(mortal.alive and mortal.paid.size() == 1 and run.extra_attacks.pending > 0,
		"first real shaft pays once and books, rather than instantly killing")
	run.engine.replace_stacks({})
	run.apply_stats()
	reseed = false
	finish()
	advance(0.5)
	check(not mortal.alive and mortal.last_hitter == body.slot and mortal.paid.size() == 2,
		"queued real arrow owns the lethal second collision")
	check(run.kills == 1 and director.credits == 1 and director.total_kills == 1 and director.income == 2,
		"one real queued kill pays one director receipt and the blood spawn's gold")
	before = run.engine.events
	run.proc_hit(mortal, true, 10.5)
	director._on_enemy_defeated(mortal, 1)
	check(run.kills == 1 and director.credits == 1 and director.total_kills == 1 and director.income == 2
		and run.engine.events == before, "late collision/death receipts cannot pay or roll twice")

func _pose() -> Array:
	var result: Array = []
	check(is_instance_valid(body.rig.skeleton), "real imported skeleton exists")
	if not is_instance_valid(body.rig.skeleton): return result
	for i in body.rig.skeleton.get_bone_count(): result.append(body.rig.skeleton.get_bone_pose(i))
	return result

func _camera() -> void:
	check(DisplayServer.get_name() != "headless", "capture requires a rendered Godot process")
	DirAccess.make_dir_recursive_absolute(capture_dir)
	root.size = Vector2i(1280, 720)
	var camera := Camera3D.new()
	camera.fov = 48.0
	world.add_child(camera)
	camera.position = Vector3(4, 2.6, 4)
	camera.look_at(Vector3(0, 1, -1.5))
	camera.current = true
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-45, -25, 0)
	light.light_energy = 2.0
	world.add_child(light)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color(0.12, 0.15, 0.18)
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color.WHITE
	environment.environment.ambient_light_energy = 0.7
	world.add_child(environment)

func capture(label: String) -> void:
	if capture_dir.is_empty(): return
	await process_frame
	await RenderingServer.frame_post_draw
	var name := case_name.replace("/", "_").replace("=", "-") + "_" + label + ".png"
	check(root.get_texture().get_image().save_png(capture_dir.path_join(name)) == OK, "writes rendered " + label)


## Compare elapsed admission/recovery, not just profile seconds. Held cases go
## through the real authority input latch at 60 Hz; explicit presses use 240 Hz.
func _staff_cadence() -> void:
	for haste in [false, true]:
		for held in [false, true]:
			var reference: Array = []
			for weapon: String in ["sword_great", "staff_fire", "staff_bone"]:
				case_name = "staff_cadence/%s/haste=%s/held=%s" % [weapon, haste, held]
				reset(weapon, "heavy_swing" if weapon == "sword_great" else "fireball", true, haste)
				var times: Array[float] = []
				var variants: Array[String] = []
				var record := func(hand: String):
					times.append(clock)
					variants.append(body.rig.melee_variant(hand))
				body.rig.melee_started.connect(record)
				if held:
					check(controls._perform(body, "attack_down", {"aim": target.get_aim_position(), "variant": "diagonal_right"}), "held melee press admitted")
				else:
					check(body.combat.begin_melee("right", "diagonal_right"), "explicit first cut admitted")
				var delta := 1.0 / 60.0 if held else DT
				while times.size() < 3 and clock < 4.0:
					tick(delta)
					if held:
						controls._step_attack(body)
					elif idle():
						body.combat.begin_melee("right", "diagonal_left" if times.size() == 1 else "diagonal_right")
				if held: controls._perform(body, "attack_up", target.get_aim_position())
				finish()
				body.rig.melee_started.disconnect(record)
				check(variants == ["diagonal_right", "diagonal_left", "diagonal_right"], "successive presses/hold preserve the high-low-high rhythm")
				if times.size() != 3: continue
				var elapsed := [times[1] - times[0], times[2] - times[1], clock - times[2]]
				var rate: float = run.engine.melee_attack_scale()
				for index in 3:
					near(elapsed[index], 1.02 / (rate * (1.3 if index == 1 else 1.0)), "actual full swing and recovery", delta + DT * 2.0)
				if weapon == "sword_great":
					reference = elapsed
				else:
					for index in 3:
						near(elapsed[index], reference[index], "staff matches actual greatsword admission cadence", delta + DT)

func _staff_melee_repeat() -> void:
	var reference: Dictionary = {}
	for weapon: String in ["sword_great", "staff_fire", "staff_bone"]:
		for haste in [false, true]:
			case_name = "staff_melee_repeat/%s/haste=%s" % [weapon, haste]
			reset(weapon, "heavy_swing" if weapon == "sword_great" else "fireball", true, haste)
			target.position = Vector3(0, 0, -1.0)
			target.force_update_transform()
			body.combat.set_aim(target.get_aim_position())
			await synchronize()
			check(body.combat.begin_melee("right", "diagonal_right"), "staff admits its normal physical attack")
			var interval: float = body.rig.melee_seconds("right")
			advance(interval + DT)
			check(target.paid.size() == 1 and world.receipts.is_empty(), "normal staff swing hits once without a forced spell")
			var paid := target.health
			var start_time := clock
			run.queue_extra_attacks(1)
			run._physics_process(0.0)
			check(body.rig.is_melee() and not body.ability.active, "earned staff melee repeat stays physical rather than becoming a cast")
			finish()
			var elapsed := clock - start_time
			if weapon == "sword_great":
				reference[haste] = elapsed
			else:
				near(elapsed, reference[haste], "staff bonus matches actual greatsword bonus recovery", DT * 2.0)
			near(clock - start_time, interval / (1.3 * 5.0), "staff bonus pays its normal return-cut momentum and five-times clock", DT * 8.0)
			var bleed_mult := 1.03 if weapon == "sword_great" else 1.0
			near(paid - target.health, (100000.0 - paid) * bleed_mult,
				"greatsword benefits from innate Bleed while staff has no innate Bleed", 0.02)
			check(target.paid.size() == 2 and world.receipts.is_empty(), "one extra staff swing cannot duplicate its hit or guarantee a spell")
