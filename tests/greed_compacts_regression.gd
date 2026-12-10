extends SceneTree
## Price each compact on the host's live equipment, health pool, purse and wave.
## Step the actual weapon clips in physics ticks (not rendered wall time).
const STEP := 1.0 / 60.0
const FILES := ["user://greed_compact_state.json", "user://greed_compact_warband.json", "user://greed_compact_meta.json"]
const Rules = preload("res://scripts/ability_rules.gd")
var game
var director
var body
var run
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("execute")

func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(label)

func near(actual: float, expected: float, label: String, tolerance := 0.001) -> void:
	check(absf(actual - expected) <= tolerance, "%s: got %.4f, expected %.4f" % [label, actual, expected])

func grant(id: String, count := 1) -> void:
	check(bool(director.admin_grant_mod(run.peer_id, id, count).ok), "host grants " + id)

func equip(id: String) -> void:
	var result: Dictionary = director.admin_give_weapon(run.peer_id, id)
	check(bool(result.ok) and run.weapon_id == id, "equipped " + id)

func ticks_to(phase: String) -> int:
	var ticks := 0
	while body.rig.phase != phase and ticks < 800:
		body.rig.advance_animation(STEP)
		body.combat.advance(STEP)
		ticks += 1
	check(ticks > 0 and ticks < 800, "reached " + phase)
	return ticks

## [windup/full cut, reload, attack damage]. Read the committed combat state
## for a cut and the projectile the real release booked for a shaft/throw.
func attack(id: String, kind: String) -> Vector3:
	equip(id)
	if kind == "swing":
		check(body.combat.begin_melee(), "commit " + id)
		var swing_damage := float(body.combat._swing_state("right").damage)
		return Vector3(ticks_to("READY"), 0, swing_damage)
	var throwing := kind == "throw"
	check(body.combat.begin_throw() if throwing else body.combat.begin_draw(), "begin " + id)
	var charge := ticks_to("T_HOLD" if throwing else "HOLDING")
	var previous = game.projectiles.back() if not game.projectiles.is_empty() else null
	if throwing:
		body.combat.release_throw()
	else:
		body.combat.release_draw()
	var missile = game.projectiles.back() if not game.projectiles.is_empty() else null
	check(is_instance_valid(missile) and missile != previous, "launched " + id)
	var damage := float(missile.damage) if is_instance_valid(missile) else 0.0
	return Vector3(charge, ticks_to("READY"), damage)

## Price the actual projectile and the full cast clock of the equipped staff.
func staff_sample(id: String) -> Vector3:
	equip(id)
	game.controller.camera_rig.follow(body, true)
	var starter := Rules.primary_starter(body.rig)
	var press := InputEventMouseButton.new()
	press.pressed = true
	for button in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		press.button_index = button
		game.controller._mouse_press(press)
		check(not body.ability.active and not body.rig.is_melee(), "staff wheel input does not commit a cut or cast")
	var missiles: Array = game.abilities.missiles()
	press.button_index = MOUSE_BUTTON_LEFT
	game.controller._mouse_press(press)
	press.pressed = false
	game.controller._mouse_release(press)
	check(body.ability.active and body.ability.active_id == starter, id + ": basic attack starts its spell")
	var ticks := 0
	while body.ability.active and ticks < 800:
		body.rig.advance_animation(STEP)
		body.ability.advance(STEP)
		body.combat.advance(STEP)
		ticks += 1
	check(ticks > 0 and ticks < 800, id + ": cast recovers")
	var shots: Array = game.abilities.missiles()
	var shot = shots.back() if not shots.is_empty() else null
	var launched := is_instance_valid(shot) and not missiles.has(shot)
	check(launched and shot.performance_id == starter and shot.shooter == body,
		id + ": the starter released its paid projectile")
	return Vector3(ticks, 0, float(shot.damage) if launched else 0.0)


func hand_sample() -> Dictionary:
	return {"ember cast": staff_sample("staff_fire"), "bone cast": staff_sample("staff_bone"),
		"axe swing": attack("hatchet_makeshift", "swing"),
		"throw": attack("dagger_throwing", "throw"), "bow": attack("bow_twig", "draw"),
		"crossbow": attack("xbow_auto", "draw")}

func compare_hands(base: Dictionary, rate: float, damage: float) -> void:
	var now := hand_sample()
	for id in now:
		var first: Vector3 = base[id]
		var next: Vector3 = now[id]
		check(first.x > 0 and first.z > 0, "nonzero baseline for " + str(id))
		near(next.x, first.x / rate, str(id) + " charge/cut ticks", 2.0)
		near(next.y, first.y / rate, str(id) + " release/recovery ticks", 2.0)
		near(next.z, first.z * damage, str(id) + " committed damage")

func paid_hit() -> float:
	var before := float(body.health)
	body.take_damage(8.0, int(body.slot) + 100, false, false)
	return before - float(body.health)

## Same seeded, whole-map opening. Compare bodies that actually took posts,
## not a stat or the size of the budget before it was spent.
func floor_sample() -> Vector2:
	director._rng.seed = 59231
	director._begin_level()
	check(not director._mobs.is_empty(), "seeded floor has hostiles")
	if director._mobs.is_empty():
		return Vector2.ZERO
	return Vector2(director._mobs.size(), director._mobs[0].max_health)

func health_and_economy() -> void:
	equip("hatchet_makeshift")  # Keep the weapon profile constant when comparing outgoing multipliers.
	var pool := float(body.max_health)
	var walk := float(body.roguelite_move_scale())
	var hit := paid_hit()
	check(hit > 0, "unmodified blow consumes HP")
	var cast := float(run.spell_plan(100.0).damage)
	grant("red_ledger")
	near(paid_hit(), hit * 1.35, "ledger's incoming cost")
	near(run.spell_plan(100.0).damage, cast * 1.35, "ledger's outgoing payment")
	grant("lead_lining")
	near(body.max_health, pool * 1.5, "lead lining's pool")
	near(body.roguelite_move_scale(), walk * 0.75, "lead lining's movement cost")
	body.health = body.max_health
	equip("staff_fire")
	near(body.health, pool * 1.5, "full bonus pool survives gear refresh")
	paid_hit()
	var hurt := float(body.health)
	equip("hatchet_makeshift")
	near(body.health, hurt, "hurt bonus pool survives gear refresh")
	grant("copper_lungs")
	near(body.roguelite_move_scale(), walk, "copper and lining movement deltas compose")
	near(paid_hit(), hit * 1.85, "copper still charges for an incoming blow")
	var cut_before := attack("hatchet_makeshift", "swing")
	grant("hollow_crown")
	var cut_after := attack("hatchet_makeshift", "swing")
	check(cut_after.x < cut_before.x, "Hollow Crown quickens the equipped axe's actual attack")
	near(body.max_health, pool * 1.05, "crown charges HP independently of lining")
	check(body.health <= body.max_health, "smaller crown pool clamps current HP")
	var floor_before := floor_sample()
	grant("riot_oath")
	near(run.spell_plan(100.0).damage, cast * 1.35 * 1.3, "riot and ledger damage compose")
	grant("banquet_bell")
	near(body.max_health, pool * 1.30, "banquet awards its extra HP")
	grant("black_contract")
	var floor_after := floor_sample()
	check(floor_after.x > floor_before.x, "bell and riot actually post more bodies")
	near(floor_after.y, floor_before.y * 1.4, "contract gives the same enemy a larger pool", 0.01)
	var gold := int(director.gold())
	director.execute_effect(run, {"kind": "currency", "amount": 20})
	near(director.gold() - gold, 10, "contract halves earned currency")
	gold = int(director.gold())
	for scrap in 2:
		director.execute_effect(run, {"kind": "currency", "amount": 1})
	near(director.gold() - gold, 1, "one-gold scraps do not round away a half-rate contract")
	gold = int(director.gold())
	director._earn_gold(14)
	near(director.gold() - gold, 7, "the shared clear uses this solo earner's actual penalty")
	grant("misers_tithe")
	gold = int(director.gold())
	director.execute_effect(run, {"kind": "currency", "amount": 20})
	near(director.gold() - gold, 20, "miser's earning delta offsets the contract")
	grant("glass_cannon", 5)
	grant("damage_seeker")
	var minimum := float(body.max_health)
	paid_hit()
	check(minimum >= run.MIN_POOL, "stacked HP costs leave a playable pool")
	near(body.max_health, minimum, "a hit at the pool floor can neither shrink nor inflate it")

## Several landed blows can pay or charge the one purse in the same step. Count
## *observable replacements* of its sealed file, not clock time or log messages.
## Each seal has a fresh nonce, so this also catches a rewrite of the same total.
func purse_burst(state) -> void:
	var expected := int(director.gold())
	state.save_state()
	var previous := FileAccess.get_file_as_bytes(state.save_path)
	check(not previous.is_empty(), "pacing probe starts with a written purse")
	var seals := 0
	for amount: int in [3, -2, 1, -3, 8, -2]:
		director.execute_effect(run, {"kind": "currency", "amount": amount})
		expected += amount
		check(int(state.credits) == expected and director.gold() == expected,
			"the next blow or purchase sees the new balance immediately")
		var current := FileAccess.get_file_as_bytes(state.save_path)
		if current != previous:
			seals += 1
		previous = current
	check(seals <= 1, "one combat burst rewrote the purse %d times before yielding (budget 1)" % seals)
	# No explicit save yet: coalescing must still make the payout durable by
	# the next completed simulation step, even with no further purse mutation.
	await physics_frame
	await physics_frame
	check(int(SaveFile.read(state.save_path).get("credits", -1)) == expected,
		"an otherwise quiet purse still autosaves the completed burst")
	# A save pressed inside the next burst is a fence, not another dirty flag.
	director.execute_effect(run, {"kind": "currency", "amount": 1})
	state.save_state()
	check(int(SaveFile.read(state.save_path).get("credits", -1)) == expected + 1,
		"explicit save returns with the latest balance readable, without a frame")

func execute() -> void:
	var state = root.get_node("PlayerState")
	var warband = root.get_node("Warband")
	var meta = root.get_node("Roguelite")
	state.save_path = FILES[0]
	warband.save_path = FILES[1]
	meta.save_path = FILES[2]
	state.reset(false)
	warband.reset_state()
	meta.reset(false)
	var flow = root.get_node("GameFlow")
	flow.active = false
	flow.world_start = "town"
	game = load("res://scenes/warband_world.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	for tick in 2400:
		if game.controller != null and not game.bodies.is_empty(): break
		await physics_frame
	if game.bodies.is_empty():
		check(false, "host body exists")
		quit(1)
		return
	director = game.roguelite
	for first in ["glass_springs", "slow_hammer"]:
		var started: Dictionary = director.start_run()
		if not started.ok:
			check(false, str(started.message))
			break
		run = director.players[1]
		body = run.body
		var pool := float(body.max_health)
		body.ability.roll_sample = func(): return 1.0  # Keep optional replacements out of weapon baselines.
		if first == "glass_springs":
			await purse_burst(state)
		else:
			check(run.ability_level("barrage") == 0, "the new run does not inherit the previous run's Barrage rank")
		# Get beyond the staff soft cap's linear region before buying a trade.
		equip("bow_twig")
		grant("heavy_caliber", 3)
		grant("broadhead", 3)
		var base := hand_sample()
		var cast := float(run.spell_plan(100.0).damage)
		grant(first)
		var fast: bool = first == "glass_springs"
		compare_hands(base, 1.5 if fast else 0.5, 0.5 if fast else 1.5)
		near(run.spell_plan(100.0).damage, cast * (0.5 if fast else 1.5), "whole staff damage trade beyond the soft cap")
		if fast:
			grant("misers_tithe")
			var gold := int(director.gold())
			director.execute_effect(run, {"kind": "currency", "amount": 20})
			near(director.gold() - gold, 30, "miser increases earned currency by half")
			gold = int(director.gold())
			paid_hit()
			near(gold - director.gold(), 12, "tithe is a fixed debit, not 12 x earnings")
			warband.spend_gold(int(director.gold()) - 5)
			paid_hit()
			near(director.gold(), 0, "tithe takes the last five, never refuses or overdraws")
			equip("bow_twig")
			check(director.admin_give_ability(run.peer_id, "barrage").ok and run.ability_level("barrage") == 1,
				"the first run owns Barrage before returning to town")
		else:
			grant("glass_springs")
			compare_hands(base, 0.75, 0.75)
			near(run.spell_plan(100.0).damage, cast * 0.75, "opposing staff damage is multiplicative")
			health_and_economy()
			equip("bow_twig")
			grant("quick_draw")
			grant("magical_nock")
			check(body.rig.bow_draw_scale > 1 and body.rig.bow_no_nock, "bow-only stats are live before unbind")
		director._close_run()
		check(body.roguelite == null and not body.roguelite_hold_downed, "unbind removes the run's combat and downed hooks")
		near(body.max_health, pool, "unbind restores the campaign pool")
		near(body.rig.run_rate_scale, 1, "unbind clears swing/draw rate")
		near(body.rig.run_compact_rate, 1, "unbind clears release rate")
		check(body.rig.bow_draw_scale == 1.0 and not body.rig.bow_no_nock, "unbind restores draw and reload")
		await process_frame
	for path in FILES:
		if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("GREED_COMPACTS_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))
