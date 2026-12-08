extends SceneTree
## A body fights with its hands, not its feet.
##
## The bow is drawn, held and loosed while the body sprints and while it is in the
## air, a blade comes up to throw and leaves the hand in the air, and a skill
## starts at a run, in the air and survives a leap without losing the sprint.
## What is checked is the real path a player takes: `Combat`'s own gates, the
## rig's own phase machine, the ability runner's refusal list and the world's
## projectile list - so a `grounded` check coming back, a jump cancelling the
## draw, or a skill dropping the run fails here instead of in a fight.
## Staff and ward checks use an empty lane: one authoritative fighter, real
## collision, and the same cue listener that launches spells in the world.

const WORLD = "res://scenes/warband_world.tscn"
const AbilityRules = preload("res://scripts/ability_rules.gd")
const Actor = preload("res://scripts/warband/warband_body.gd")
const Abilities = preload("res://scripts/warband/warband_abilities.gd")
const State = preload("res://scripts/player_state.gd")
const DT := 1.0 / 60.0
const TEST_STATE := "user://mobile_fire_state.json"
const TEST_WARBAND := "user://mobile_fire_warband.json"
const TEST_META := "user://mobile_fire_meta.json"
const ARMOR := {"head": 0, "chest": 0, "hands": 0, "legs": 0, "feet": 0}

var game
var body
var caster: Actor
var spells: Abilities
var cues: Array[String] = []
var checks := 0
var failures := 0


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("BLOOD_FAIL  ", message)


func _initialize() -> void:
	call_deferred("execute")


func _remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func execute() -> void:
	_remove(TEST_STATE)
	_remove(TEST_WARBAND)
	_remove(TEST_META)
	var meta = root.get_node("Roguelite")
	meta.save_path = TEST_META
	meta.reset(false)
	await _check_spell_lane()
	await _open_world()
	await _check_airborne_bow()
	await _check_running_bow()
	await _check_draw_starts_on_the_move()
	await _check_abilities_on_the_move()
	await _check_airborne_throw()
	_finish()


func _open_world() -> void:
	var state = root.get_node("PlayerState")
	var warband = root.get_node("Warband")
	var flow = root.get_node("GameFlow")
	state.save_path = TEST_STATE
	state.reset(false)
	warband.save_path = TEST_WARBAND
	warband.reset_state()
	flow.active = false
	flow.world_start = "town"
	game = load(WORLD).instantiate()
	root.add_child(game)
	current_scene = game
	var waited := 0.0
	while waited < 40.0 and (game.get("controller") == null or game.bodies.size() < 1):
		await physics_frame
		waited += 0.016
	check(game.bodies.size() >= 1, "the world stands a body up")
	if game.bodies.size() < 1:
		return
	body = game.bodies[0]
	for _frame in 6:
		await physics_frame
	check(str(body.rig.weapon) == "bow", "the body carries a bow in the square")


## This lane runs before the town exists. Step the capsule and its rig exactly
## once per simulated tick; no AI, input polling or wall-clock sleeps can move
## the caster, spend its stamina, or contribute a missile to the assertions.
func _check_spell_lane() -> void:
	var lane := Node3D.new()
	root.add_child(lane)
	current_scene = lane
	var ground := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var slab := BoxShape3D.new()
	slab.size = Vector3(32, 1, 32)
	collider.shape = slab
	ground.position.y = -0.5
	ground.add_child(collider)
	lane.add_child(ground)
	caster = Actor.new()
	caster.authoritative = true
	lane.add_child(caster)
	caster.configure(1, "Caster", Vector3.ZERO)
	caster.rig.set_physics_process(false)
	spells = Abilities.new()
	lane.add_child(spells)
	spells.setup(lane, null)
	spells.bind_body(caster)
	caster.ability.cue.connect(func(id: String, beat: String, _index: int): cues.append(id + ":" + beat))
	caster.rig.apply_loadout(State.build_loadout("staff_fire", "", {}, {}, true))
	caster.rig.set_ability_loadout(["cinder_lance"]) # Fireball is the second, starter slot.
	await physics_frame
	_check_turning_cast()
	_check_evading_casts()
	for guard_first in [true, false]:
		_check_guard_cast(guard_first)
	_check_refused_casts()
	_check_melee_ward()
	lane.free()


func _cast_ticks(frames: int, motion := Vector2.ZERO, running := false) -> void:
	for _frame in frames:
		caster.update_input(motion, running)
		caster.step(DT, [caster])
		caster.rig.advance_animation(DT)


func _new_cast_case() -> void:
	for missile in spells.missiles():
		missile.free()
	caster.revive()
	_cast_ticks(12)
	caster.combat.set_aim(caster.get_aim_position() + Vector3.FORWARD * 30.0)
	cues.clear()
	check(caster.is_on_floor(), "the caster starts on solid ground")


func _pay_for_spell(slot: int, id: String) -> void:
	var before := caster.stamina
	var price: float = caster.ability.stamina_cost_for(AbilityRules.by_id(id))
	var result := caster.try_ability(slot)
	check(result.ok and caster.ability.active_id == id and price > 0.0 and is_equal_approx(before - caster.stamina, price),
		"slot %d starts %s and spends its price once (%s)" % [slot + 1, id, result.get("message", "")])


func _expect_fireball(context: String) -> void:
	var shots := spells.missiles()
	check(cues == ["fireball:cast"] and shots.size() == 1, "%s: one cast beat and one projectile" % context)
	if shots.size() == 1:
		var shot = shots[0]
		check(shot.performance_id == "fireball" and shot.shooter == caster and shot.authoritative_damage
			and shot.flying and shot.damage > 0.0, "%s: the paid Fireball belongs to this fighter" % context)


func _check_turning_cast() -> void:
	_new_cast_case()
	_cast_ticks(16, Vector2.RIGHT, true)
	var start := caster.position
	_pay_for_spell(1, "fireball")
	_cast_ticks(12, Vector2.RIGHT, true)
	var turn := caster.position
	check(turn.x - start.x > 1.0 and cues.is_empty() and spells.missiles().is_empty(),
		"the sprint carries the capsule through Fireball's wind-up, before the release")
	var paid := caster.stamina
	var repeated := caster.try_ability(1)
	var other := caster.try_ability(0)
	check(not repeated.ok and not other.ok and is_equal_approx(caster.stamina, paid),
		"neither a repeat nor the other affordable numbered spell steals the casting slot or spends again")
	_cast_ticks(16, Vector2.UP)
	check(turn.z - caster.position.z > 0.45 and cues.is_empty() and spells.missiles().is_empty(),
		"new steering changes the capsule's path while the release is still pending")
	# Sample the live socket on the beat itself, after the world's cue listener
	# has launched the bolt but before another move or animation tick.
	caster.ability.cue.connect(_check_release_origin, CONNECT_ONE_SHOT)
	_cast_ticks(4, Vector2.UP)
	_expect_fireball("turn from sprint to walk")
	var shots := spells.missiles()
	if shots.size() == 1:
		var shot = shots[0]
		var origin: Vector3 = shot.global_position
		shot._fly(DT)
		check(shot.global_position.distance_to(origin) > 0.2, "the released bolt advances on its flight path")
	_cast_ticks(45)
	_expect_fireball("after recovery from a repeated press")
	check(not caster.ability.active, "the numbered slot is free after recovery")


func _check_release_origin(_id: String, _beat: String, _index: int) -> void:
	var shots := spells.missiles()
	if shots.size() == 1:
		var origin: Vector3 = shots[0].global_position
		check(origin.distance_to(caster.rig.cast_origin()) < 0.01 or origin.distance_to(caster.get_aim_position()) < 0.01,
			"the bolt leaves the moved caster's socket or its retracted muzzle, not the position of the keypress")


func _check_evading_casts() -> void:
	_new_cast_case()
	var start := caster.position
	caster.update_input(Vector2.RIGHT, false)
	caster.press_jump(true)
	_cast_ticks(5) # Release the movement key: only the committed roll supplies travel.
	check(caster.roll.active and not caster.is_on_floor(), "the cast key is pressed inside the airborne roll")
	_pay_for_spell(1, "fireball")
	_cast_ticks(31)
	check(caster.roll.active and caster.position.x - start.x > 4.5,
		"casting during the flip preserves its committed speed through the release")
	_expect_fireball("cast during roll")

	_new_cast_case()
	_pay_for_spell(1, "fireball")
	_cast_ticks(20)
	start = caster.position
	var paid := caster.stamina
	check(caster.try_step(Vector3.RIGHT) and is_equal_approx(paid - caster.stamina, Actor.DodgeStep.STAMINA_COST),
		"a step can be bought during the staff wind-up")
	_cast_ticks(12)
	check(caster.dodge.active and caster.position.x - start.x > 0.9,
		"the grounded evasion moves the capsule across the cast beat without walk input")
	_expect_fireball("step during cast")
	_cast_ticks(6)
	check(caster.position.x - start.x > 1.3, "the paid step keeps its travel after the bolt leaves")


func _check_guard_cast(guard_first: bool) -> void:
	_new_cast_case()
	if guard_first:
		caster.set_block(true, Vector3.FORWARD)
		_cast_ticks(4)
	_pay_for_spell(1, "fireball")
	if not guard_first:
		_cast_ticks(4)
		caster.set_block(true, Vector3.FORWARD)
	_cast_ticks(4)
	var health := caster.health
	var defense := caster.receive_melee(10.0, -1, caster.position + Vector3.FORWARD)
	var order := "guard then cast" if guard_first else "cast then guard"
	check(defense != Actor.Combat.DEFENSE_NONE and is_equal_approx(health, caster.health),
		"%s: the held guard actually turns away a front blow during wind-up" % order)
	_cast_ticks(28)
	_expect_fireball(order)
	check(caster.combat.blocking, "%s: performing the beat did not lower the guard" % order)
	caster.set_block(false, Vector3.FORWARD)


func _check_refused_casts() -> void:
	_new_cast_case()
	caster.stamina = 1.0
	var denied := caster.try_ability(1)
	check(not denied.ok and is_equal_approx(caster.stamina, 1.0), "an unaffordable Fireball spends nothing")
	_cast_ticks(32)
	check(cues.is_empty() and spells.missiles().is_empty(), "an unpaid press never releases a bolt")
	for cause in ["stagger", "full stop", "equipment loss"]:
		_new_cast_case()
		_pay_for_spell(1, "fireball")
		_cast_ticks(12)
		if cause == "stagger":
			caster.stagger(0.4)
		elif cause == "full stop":
			caster.combat.stop()
		else:
			caster.rig.apply_loadout(State.build_loadout("sword_short", "", {}))
		_cast_ticks(32)
		check(not caster.ability.active and cues.is_empty() and spells.missiles().is_empty(),
			"%s cancels the paid cast before it can release" % cause)


func _check_melee_ward() -> void:
	_new_cast_case()
	caster.rig.apply_loadout(State.build_loadout("sword_short", "", {}))
	caster.rig.set_ability_loadout(["energy_shield"])
	check(caster.combat.begin_melee("right", "diagonal_right"), "the sword commits a cut before the ward key")
	_cast_ticks(3)
	_pay_for_spell(0, "energy_shield")
	var struck := false
	for _frame in 36:
		_cast_ticks(1)
		struck = struck or caster.rig.in_strike_window("right")
	check(struck and cues == ["energy_shield:ward"], "the original cut reaches contact and the ward performs one beat")
	var health := caster.health
	var stamina := caster.stamina
	caster.take_damage(20.0, -1, false, false)
	check(is_equal_approx(health - caster.health, 10.0) and is_equal_approx(stamina - caster.stamina, 20.0),
		"the ward actually moves half of an unarmoured blow from health onto stamina")


## A draw held when the body jumps is still a draw in the air, and the shaft it
## looses leaves from the air.
func _check_airborne_bow() -> void:
	await _wait_ready()
	body.combat.set_aim(body.global_position + Vector3(0.0, 1.3, -30.0))
	check(bool(body.combat.begin_draw()), "the bow draws on the ground")
	for _frame in 18:
		await physics_frame
	body.press_jump(false)
	check(str(body.rig.phase) in ["DRAWING", "HOLDING"],
		"the jump does not cancel the draw (%s)" % str(body.rig.phase))
	var airborne := false
	for _frame in 30:
		await physics_frame
		if not body.is_on_floor():
			airborne = true
			break
	check(airborne, "the body leaves the floor")
	if airborne:
		check(str(body.rig.phase) in ["DRAWING", "HOLDING"],
			"the string is still back in the air (%s)" % str(body.rig.phase))
		var before: int = game.projectiles.size()
		body.combat.release_draw()
		var fired := false
		for _frame in 6:
			await physics_frame
			if game.projectiles.size() > before:
				fired = true
				break
		check(fired, "the arrow leaves the bow in the air")
	for _frame in 45:
		await physics_frame


## A draw at a run: the combat is told the same motion a sprinting body reports
## every tick, and the shot must still come out.
func _check_running_bow() -> void:
	await _wait_ready()
	body.combat.set_aim(body.global_position + Vector3(0.0, 1.3, -30.0))
	check(bool(body.combat.begin_draw()), "the bow draws on the run")
	var running := false
	for _frame in 24:
		body.combat.set_motion(Vector3(0.0, 0.0, -5.5), true, true)
		if str(body.combat.movement_mode) == "RUNNING":
			running = true
		await physics_frame
	check(running, "the combat is told the body is running")
	var before: int = game.projectiles.size()
	body.combat.release_draw()
	var fired := false
	for _frame in 6:
		await physics_frame
		if game.projectiles.size() > before:
			fired = true
			break
	check(fired, "the arrow leaves the bow at a run")
	body.combat.set_motion(Vector3.ZERO, false, true)
	for _frame in 20:
		await physics_frame


## A fresh draw started while the body is already moving: at a sprint and in
## the air. Holding a draw across a leap is the previous check; this one is the
## press that starts it, which is the state the player actually complains about.
func _check_draw_starts_on_the_move() -> void:
	# The world's own driver reads the keyboard; the test holds the walk itself.
	game.controller.input_enabled = false
	await _wait_ready()
	await _wait_floor()
	body.stamina = body.max_stamina
	var sprinted := false
	for _frame in 40:
		body.update_input(Vector2(0.0, -1.0), true)
		await physics_frame
		if bool(body._last_running):
			sprinted = true
			break
	check(sprinted, "the body reaches a sprint before the draw")
	body.combat.set_aim(body.global_position + Vector3(0.0, 1.3, -30.0))
	check(bool(body.combat.begin_draw()), "the bow starts to draw at a sprint")
	var held_run := false
	for _frame in 12:
		body.update_input(Vector2(0.0, -1.0), true)
		await physics_frame
		if str(body.rig.phase) in ["DRAWING", "HOLDING"] and bool(body._last_running):
			held_run = true
	check(held_run, "the sprint and the draw hold together")
	body.combat.release_draw()
	for _frame in 20:
		await physics_frame
	# A draw started in the air: no floor to plant the feet on, no reason to
	# refuse the string.
	await _wait_ready()
	await _wait_floor()
	body.press_jump(false)
	var airborne := false
	for _frame in 30:
		await physics_frame
		if not body.is_on_floor():
			airborne = true
			break
	check(airborne, "the body leaves the floor before the draw starts")
	if airborne:
		body.combat.set_aim(body.global_position + Vector3(0.0, 1.3, -30.0))
		check(bool(body.combat.begin_draw()), "the bow starts to draw in the air")
		check(str(body.rig.phase) in ["DRAWING", "HOLDING"],
			"the fresh string is drawn in the air (%s)" % str(body.rig.phase))
		body.combat.release_draw()
	for _frame in 60:
		await physics_frame


## A skill is done with the hands: the key starts it at a sprint, in the air and
## survives a leap, and the sprint keeps running underneath it.
func _check_abilities_on_the_move() -> void:
	await _wait_ready()
	await _wait_floor()
	var state = root.get_node("PlayerState")
	body.rig.apply_loadout(state.build_loadout("bow_short", "", ARMOR))
	body.rig.set_ability_loadout(["barrage"])
	await _wait_ready()
	var slot := _ability_slot("barrage")
	check(slot >= 0, "the anointed shortbow grants the Barrage")
	if slot < 0:
		return
	# --- the key at a sprint
	body.stamina = body.max_stamina
	body.ability.reset()
	var sprinted := false
	for _frame in 40:
		body.update_input(Vector2(0.0, -1.0), true)
		await physics_frame
		if bool(body._last_running):
			sprinted = true
			break
	check(sprinted, "the body reaches a sprint before the skill")
	var started: Dictionary = body.try_ability(slot)
	check(bool(started.get("ok", false)),
		"a sprinting body starts the Barrage (%s)" % str(started.get("message", "")))
	var sprint_kept := false
	for _frame in 10:
		body.update_input(Vector2(0.0, -1.0), true)
		await physics_frame
		if body.ability.active and bool(body._last_running):
			sprint_kept = true
	check(sprint_kept, "the sprint keeps running under the skill")
	# --- the leap taken mid-skill
	body.press_jump(false)
	check(bool(body.jump_requested) or bool(body.roll.active),
		"a leap is taken during the skill")
	check(body.ability.active, "the leap does not cancel the skill")
	var airborne := false
	for _frame in 30:
		await physics_frame
		if not body.is_on_floor():
			airborne = true
			break
	check(airborne, "the body leaves the floor with the skill running")
	check(body.ability.active and str(body.rig.phase) == "ABILITY",
		"the skill is still performed in the air (%s)" % str(body.rig.phase))
	for _frame in 90:
		await physics_frame
	# --- the key in the air
	await _wait_ready()
	await _wait_floor()
	body.stamina = body.max_stamina
	body.ability.reset()
	body.press_jump(false)
	airborne = false
	for _frame in 30:
		await physics_frame
		if not body.is_on_floor():
			airborne = true
			break
	check(airborne, "the body leaves the floor before the skill starts")
	if airborne:
		var air_start: Dictionary = body.try_ability(slot)
		check(bool(air_start.get("ok", false)),
			"the Barrage starts in the air (%s)" % str(air_start.get("message", "")))
		check(body.ability.active and str(body.rig.phase) == "ABILITY",
			"the airborne skill is being performed (%s)" % str(body.rig.phase))
	for _frame in 90:
		await physics_frame


func _ability_slot(id: String) -> int:
	var grants: Array = AbilityRules.granted(body.rig)
	for index in grants.size():
		if str(grants[index].get("id", "")) == id:
			return index
	return -1


## The other hand: a blade raised to throw survives the same jump.
func _check_airborne_throw() -> void:
	await _wait_ready()
	var merc := int(game.controller.merc_of(body))
	game.roguelite._dress_weapon(body, merc, "sword_short")
	check(str(body.rig.weapon) == "sword", "the body holds a blade")
	body.combat.set_aim(body.global_position + Vector3(0.0, 1.3, -30.0))
	check(bool(body.combat.begin_throw()), "the blade comes up to throw")
	for _frame in 8:
		await physics_frame
	body.press_jump(false)
	check(str(body.rig.phase) in ["T_DRAW", "T_HOLD"],
		"the jump does not cancel the throw (%s)" % str(body.rig.phase))
	var airborne := false
	for _frame in 30:
		await physics_frame
		if not body.is_on_floor():
			airborne = true
			break
	check(airborne, "the body leaves the floor with the blade raised")
	if airborne:
		var before: int = game.projectiles.size()
		body.combat.release_throw()
		var thrown := false
		for _frame in 6:
			await physics_frame
			if game.projectiles.size() > before:
				thrown = true
				break
		check(thrown, "the blade leaves the hand in the air")


func _wait_ready() -> void:
	for _frame in 150:
		if str(body.rig.phase) == "READY":
			return
		await physics_frame


func _wait_floor() -> void:
	for _frame in 120:
		if body.is_on_floor():
			return
		await physics_frame


func _finish() -> void:
	_remove(TEST_STATE)
	_remove(TEST_WARBAND)
	_remove(TEST_META)
	print("MOBILE_FIRE_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)
