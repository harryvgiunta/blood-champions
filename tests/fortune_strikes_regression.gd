extends SceneTree
## Drive the run's real hit hooks, director, collision queries and FX receiver.
## No timers or statistical tolerances: each roll is chosen on a separate RNG.

const Player = preload("res://scripts/roguelite/run_player.gd")
const Proc = preload("res://scripts/roguelite/proc_engine.gd")
const Shaft = preload("res://scripts/arrow.gd")
const Blade = preload("res://scripts/thrown_weapon.gd")
const Spell = preload("res://scripts/spell_projectile.gd")
const Fight = preload("res://scripts/combat.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const State = preload("res://scripts/player_state.gd")

class Field extends Node3D:
	func contains(at: Vector3) -> bool:
		return global_position.distance_to(at) < 12.0

class Host extends "res://scripts/roguelite/run_director.gd":
	var messages: Array[Dictionary] = []
	var credits := 0
	var income := 0
	func _award_gold(amount: int, _combat_receipt: bool) -> void:
		income += amount
	func _broadcast(event: Dictionary) -> void:
		messages.append(event)
	func execute_effect(run, effect: Dictionary) -> void:
		if effect.kind == "kill_credit": credits += 1
		super(run, effect)


class Mob extends StaticBody3D:
	signal defeated(unit, reward: int)
	var reduction := 0.0
	var health := 400.0
	var alive := true
	var immune := false
	var defense := 0
	var last_hitter := -1
	var combat
	func get_aim_position() -> Vector3:
		return global_position + Vector3.UP * 1.0
	func take_damage(amount: float, source: int, _head: bool) -> void:
		if immune or not alive: return
		last_hitter = source
		health = maxf(0.0, health - amount * (1.0 - reduction))
		alive = health > 0.0
		if not alive:
			collision_layer = 0
			defeated.emit(self, 2)
	func receive_melee(amount: float, source: int, _at: Vector3, head: bool) -> int:
		if defense == 0: take_damage(amount, source, head)
		return defense

var field := Field.new()
var director := Host.new()
var owner_body := Body.new()
var mob := Mob.new()
var run := Player.new()
var combat := Fight.new()
var checks := 0
var failures := 0

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FORTUNE_STRIKES_FAIL " + message)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	field.position = Vector3(155, 0, 472)  # floor-local points would all miss
	root.add_child(field)
	field.add_child(owner_body)
	owner_body.authoritative = true
	owner_body.slot = 7
	owner_body.set_physics_process(false)
	owner_body.rig.set_physics_process(false)
	owner_body.rig.apply_loadout(State.build_loadout("bow_long", "", {}))
	field.add_child(mob)
	mob.position = Vector3(0, 0, -2)
	mob.collision_layer = 2
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.70, 1.9, 0.70)
	shape.shape = box
	shape.position.y = 0.95
	mob.add_child(shape)
	field.add_child(run)
	run.set_physics_process(false)
	director.stage = field
	director.run_active = true
	director.run_seed = 998
	director._floor_serial = 3
	director._mob_specs[mob.get_instance_id()] = {"kind": "watcher"}
	mob.defeated.connect(director._on_enemy_defeated)
	director.players[1] = run
	run.bind(owner_body, director, 1, 17, "bow_long")
	combat.actor = owner_body
	combat.source_id = owner_body.slot
	await physics_frame
	await physics_frame
	var state: int = run.engine.rng.state
	var bare := run.hit_hook()
	bare.call(mob, mob.get_aim_position(), 10.0, false, 1.0)
	check(run.engine.rng.state == state and run.extra_attacks.pending == 0, "disabled Fortune consumes no RNG")
	for id in ["lucky_single", "lucky_pair", "lucky_triple"]: run.engine.add_mod(id, 10)
	for tier in range(1, 4): _paid_volley(tier)
	_stale_hook()
	_rejections()
	_spell_receipt()
	_kill_ownership()
	_proc_replica_receipts()
	run.unbind()
	combat.free()
	director.free()
	field.free()
	print("FORTUNE_STRIKES_REGRESSION checks=", checks, " failures=", failures)
	quit(int(failures != 0))

# Every tier holds ten real stacks. Choose a seed where the reference dice
# refuse the higher tiers and accept this one; the live engine rolls normally.
func _seed_for(tier: int) -> int:
	var oracle := RandomNumberGenerator.new()
	for seed_value in 4096:
		oracle.seed = seed_value
		var chosen := 3 if oracle.randf() < 0.12 else (2 if oracle.randf() < 0.18 else (1 if oracle.randf() < 0.30 else 0))
		if chosen == tier: return seed_value
	return -1

func _paid_volley(tier: int) -> void:
	director.elements.clear() # Isolate each price from earlier tiers' Bleed.
	run.clear_extra_attacks()
	run.engine.rng.seed = _seed_for(tier)
	var hp := mob.health
	var count: int = run.engine.events
	var streak: int = run.engine.streak
	if tier == 2:
		_cut()
	else:
		var arrow := Shaft.new()
		field.add_child(arrow)
		arrow.on_hit = run.hit_hook()
		arrow.source_id = owner_body.slot
		arrow.damage = 10.0
		arrow._apply_body_hit(mob, mob.get_aim_position(), false)
		arrow.free()
	check(is_equal_approx(mob.health, hp - 10.0), "only the paid contact damages synchronously")
	check(run.engine.events == count + (4 - tier), "highest tier first; stop on first success")
	check(run.extra_attacks.pending == tier and not run.extra_attacks.active,
		"Lucky tier books ordinary attacks in the shared serial queue")
	check(run.engine.streak == streak + 1, "booking attacks is not a synthetic hit")
	run.clear_extra_attacks()

func _cut(direct := true) -> void:
	var state := {"damage": 10.0, "victims": {}, "reach": 2.2, "variant": "ability", "melee_foley": direct}
	combat._resolve_melee_contact("right", state, mob, mob.get_aim_position(), false)

func _stale_hook() -> void:
	var old_hook := run.hit_hook()
	director._floor_serial += 1
	var before: int = run.engine.rng.state
	old_hook.call(mob, mob.get_aim_position(), 10.0, false, 1.0)
	check(run.extra_attacks.pending == 0 and run.engine.rng.state == before,
		"old projectile hooks cannot book attacks on another floor")

func _rejections() -> void:
	var rng_before: int = run.engine.rng.state
	var streak: int = run.engine.streak
	var hook := run.hit_hook()
	mob.immune = true
	_cut()
	var arrow := Shaft.new()
	arrow.damage = 10
	arrow.on_hit = hook
	arrow._apply_body_hit(mob, mob.get_aim_position(), false)
	arrow.free()
	var thrown := Blade.new()
	thrown.damage = 10
	thrown.on_hit = hook
	thrown._apply_body_hit(mob, mob.get_aim_position(), false)
	thrown.free()
	var spell := Spell.new()
	spell.damage = 10
	spell.on_hit = hook
	spell._apply_direct(mob, mob.get_aim_position())
	mob.immune = false
	mob.defense = Fight.DEFENSE_PARRY
	spell._apply_direct(mob, mob.get_aim_position())
	spell.free()
	_cut()
	mob.defense = Fight.DEFENSE_NONE
	check(run.engine.rng.state == rng_before and run.engine.streak == streak, "no paid listeners on immunity or parry")
	for mode in ["client", "replica", "training", "foreign"]:
		director._client = mode == "client"
		owner_body.authoritative = mode != "replica"
		if mode == "training": mob.set_meta(&"admin_practice", true)
		if mode == "foreign": director._mob_specs.erase(mob.get_instance_id())
		hook.call(mob, mob.get_aim_position(), 10.0, false, 1.0)
		if mob.has_meta(&"admin_practice"): mob.remove_meta(&"admin_practice")
	check(run.engine.rng.state == rng_before and run.engine.streak == streak, "only current host body hitting a real hostile earns anything")
	director._client = false
	owner_body.authoritative = true
	director._mob_specs[mob.get_instance_id()] = {}
	_cut(false)
	check(run.engine.rng.state == rng_before and run.extra_attacks.pending == 0, "a pure area beat cannot roll Fortune")

func _spell_receipt() -> void:
	owner_body.combat.advance(Fight.PARRY_STAGGER + 0.001)
	owner_body.rig.advance_animation(Fight.PARRY_STAGGER + 0.001)
	var spell := Spell.new()
	spell.on_hit = run.hit_hook()
	spell.source_id = owner_body.slot
	spell.damage = 20
	run.engine.rng.seed = _seed_for(3)
	mob.reduction = 0.5
	mob.health = 14.0
	spell._apply_direct(mob, mob.get_aim_position())
	spell.free()
	mob.reduction = 0.0
	check(mob.health == 4.0 and mob.alive and run.extra_attacks.pending == 3,
		"a mitigated spell books attacks, never synchronous duplicate damage")
	run.clear_extra_attacks()

func _kill_ownership() -> void:
	director.elements.clear()
	run.engine = Proc.new(1, 1)
	run.engine.add_mod("double_tap", 5)
	var oracle := RandomNumberGenerator.new()
	for value in 1000:
		oracle.seed = value
		if oracle.randf() < run.engine.stat("double_chance"):
			run.engine.rng.seed = value
			break
	mob.health = 17.0
	_cut()
	check(mob.alive and mob.health == 7.0 and run.extra_attacks.pending == 1,
		"Double Tap books a normal attack rather than a synchronous kill")
	_cut()
	check(not mob.alive and run.kills == 1 and director.credits == 1,
		"the actual lethal contact owns exactly one kill")
	var before: int = run.engine.rng.state
	run.proc_hit(mob, true, 7.0)
	director._on_enemy_defeated(mob, 2)
	check(run.kills == 1 and director.total_kills == 1 and director.income == 1 and director.credits == 1,
		"a second death report has no receipt to spend")
	check(run.engine.rng.state == before, "a corpse cannot roll a new attack")
	run.clear_extra_attacks()


func _proc_replica_receipts() -> void:
	director._client = true
	var event := {"kind": "proc_flight", "serial": 9001, "seed": director.run_seed,
		"field": director._floor_serial, "at": field.global_position + Vector3.UP,
		"points": [Vector3.RIGHT * 18.0], "carrier": "wave", "radius": 1.4, "seconds": 0.42}
	director._apply_fx(event)
	var crest = director._proc_visuals[9001].node.get_ref()
	crest.set_physics_process(false)
	check(crest.radius == 1.4 and crest.life == 0.42 and crest.velocity == Vector3.RIGHT * 18.0,
		"replica carries the host's exact sweep radius, duration and velocity")
	var stop: Vector3 = event.at + Vector3.RIGHT * 2.0
	var receipt := {"kind": "proc_motion", "serial": 9001, "seed": director.run_seed,
		"field": director._floor_serial, "at": stop, "velocity": Vector3.RIGHT * 18.0,
		"age": 0.11, "finished": true}
	director._apply_fx(receipt)
	check(crest.global_position == stop and crest.is_queued_for_deletion(),
		"confirmed terminal point retires the guest without inferring contact from its clock")
	event.serial = 9002
	event.carrier = "bomb"
	event.points = [Vector3.ZERO]
	event.seconds = 1.7
	event.delay = 1.2
	director._apply_fx(event)
	var bomb = director._proc_visuals[9002].node.get_ref()
	bomb.set_physics_process(false)
	bomb._physics_process(1.3)
	check(not bomb._detonated, "guest bomb waits for the booked contact beyond its fuse")
	var before := field.get_child_count()
	var blast := {"kind": "bomb_contact", "serial": 9002, "seed": director.run_seed,
		"field": director._floor_serial, "at": event.at, "radius": 1.4}
	director._apply_fx(blast)
	director._apply_fx(blast)
	director._apply_fx(event)
	check(field.get_child_count() == before + 1 and not director._proc_visuals.has(9002),
		"one confirmed bomb receipt creates one blast, even if receipt and spawn are replayed")
	director._client = false
