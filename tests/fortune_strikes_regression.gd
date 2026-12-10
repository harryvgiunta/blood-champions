extends SceneTree
## Drive the run's real hit hooks, director, collision queries and FX receiver.
## No timers or statistical tolerances: each roll is chosen on a separate RNG.

const Player = preload("res://scripts/roguelite/run_player.gd")
const Proc = preload("res://scripts/roguelite/proc_engine.gd")
const Shaft = preload("res://scripts/arrow.gd")
const Blade = preload("res://scripts/thrown_weapon.gd")
const Spell = preload("res://scripts/spell_projectile.gd")
const Fight = preload("res://scripts/combat.gd")
const Fortune = preload("res://scripts/roguelite/fortune_strikes.gd")
const ProcFx = preload("res://scripts/roguelite/proc_fx.gd")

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

class Owner extends CharacterBody3D:
	var authoritative := true
	var slot := 7
	var rig
	var ability
	var alive := true
	var downed := false
	var roguelite
	var roguelite_hold_downed := false
	var max_health := 100.0
	var health := 100.0
	func note_attack_landed(target, hand: String, paid: float, crit: bool, reach: float) -> void:
		roguelite.melee_hit(target, hand, paid, crit, reach)

class Cast extends RefCounted:
	var active := true
	var active_definition := {"id": "bone_spear", "effect": {"kind": "projectile"}}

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
var owner_body := Owner.new()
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
	run.bind(owner_body, director, 1, 17, "bow_long", "hatchet_makeshift")
	combat.actor = owner_body
	combat.source_id = owner_body.slot
	await physics_frame
	await physics_frame
	var state: int = run.engine.rng.state
	var bare := run.hit_hook()
	bare.call(mob, mob.get_aim_position(), 10.0, false, 1.0)
	check(run.engine.rng.state == state and run._fortune.pending.is_empty(), "disabled Fortune consumes no RNG")
	for id in ["lucky_single", "lucky_pair", "lucky_triple"]: run.engine.add_mod(id, 5)
	for tier in range(1, 4): _paid_volley(tier)
	await _misses()
	_rejections()
	_spell_receipt()
	_kill_ownership()
	_echo_paths()
	_proc_replica_receipts()
	run.unbind()
	combat.free()
	director.free()
	field.free()
	print("FORTUNE_STRIKES_REGRESSION checks=", checks, " failures=", failures)
	quit(int(failures != 0))

# Every tier holds five real stacks. Choose a seed where the reference dice
# refuse the higher tiers and accept this one; the live engine rolls normally.
func _seed_for(tier: int) -> int:
	var oracle := RandomNumberGenerator.new()
	for seed_value in 4096:
		oracle.seed = seed_value
		var chosen := 3 if oracle.randf() < 0.175 else (2 if oracle.randf() < 0.275 else (1 if oracle.randf() < 0.40 else 0))
		if chosen == tier: return seed_value
	return -1

func _paid_volley(tier: int) -> void:
	var seed_value := _seed_for(tier)
	check(seed_value >= 0, "reference sequence exists")
	run.engine.rng.seed = seed_value
	var hp := mob.health
	var count: int = run.engine.events
	var streak: int = run.engine.streak
	var old_messages := director.messages.size()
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
	check(is_equal_approx(mob.health, hp - 10.0), "paid direct strike, no immediate scalar")
	check(run.engine.events == count + (4 - tier), "highest first; stop on the first success")
	var rng_after: int = run.engine.rng.state
	for beat in range(1, tier + 1):
		run._physics_process(0.119)
		check(is_equal_approx(mob.health, hp - 10 - (beat - 1) * 6), "no early strike")
		run._physics_process(0.001)
		check(is_equal_approx(mob.health, hp - 10 - beat * 6), "one 60% blow each 0.12s")
	run._physics_process(0.50)
	check(run._fortune.pending.is_empty() and run.engine.rng.state == rng_after and run.engine.streak == streak + 1,
		"echoes finish without firing ordinary listeners or rolling")
	var packets := director.messages.slice(old_messages)
	check(packets.size() == tier and mob.last_hitter == owner_body.slot, "one host strike and FX per beat")
	if packets.is_empty(): return
	var event: Dictionary = packets.back()
	check(event.get("kind") == "fortune_strike" and event.get("field") == 3 and event.get("seed") == 998
		and event.at.distance_to(owner_body.global_position) < 2.0 and event.points[0].distance_to(mob.global_position) < 2.0,
		"reliable FX names both solved world points and the field")
	director._client = true
	var nodes := field.get_child_count()
	var old := event.duplicate()
	old.field -= 1
	director.apply_event(old)
	check(nodes == field.get_child_count(), "guest drops a stale stamp")
	director.apply_event(event)
	check(nodes < field.get_child_count() and run.engine.rng.state == rng_after and is_equal_approx(mob.health, hp - 10 - tier * 6),
		"guest draws only; no roll and no damage")
	director._client = false

func _cut(direct := true) -> void:
	var state := {"damage": 10.0, "victims": {}, "reach": 2.2, "variant": "ability", "melee_foley": direct}
	combat._resolve_melee_contact("right", state, mob, mob.get_aim_position(), false)

func _book_single() -> void:
	run.engine.rng.seed = _seed_for(1)
	run.melee_hit(mob, "right", 10.0, false, 2.2)
	check(run._fortune.pending.size() == 1, "one volley pending")

func _misses() -> void:
	var hp := mob.health
	_book_single()
	mob.position.x += 1.7
	mob.force_update_transform()
	await physics_frame
	run._fortune.advance(run, 0.12)
	check(mob.health == hp, "sidestep the stamped line")
	mob.position.x -= 1.7
	mob.force_update_transform()
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.0, 2.0, 0.3)
	shape.shape = box
	wall.add_child(shape)
	wall.position = Vector3(0, 1, -0.8)
	field.add_child(wall)
	await physics_frame
	_book_single()
	run._fortune.advance(run, 0.12)
	check(mob.health == hp, "intervening geometry intercepts the strike")
	wall.free()
	_book_single()
	owner_body.position.z += 4.0
	owner_body.force_update_transform()
	run._fortune.advance(run, 0.12)
	check(mob.health == hp, "owner must still reach the target")
	owner_body.position.z -= 4.0
	_book_single()
	mob.defense = Fight.DEFENSE_PARRY
	run._fortune.advance(run, 0.12)
	check(mob.health == hp, "the echo itself may be parried")
	mob.defense = Fight.DEFENSE_NONE
	_book_single()
	mob.alive = false
	run._fortune.advance(run, 0.12)
	mob.alive = true
	check(mob.health == hp and run._fortune.pending.is_empty(), "a dead target cancels the volley")
	_book_single()
	owner_body.position.x = 15.0
	run._fortune.advance(run, 0.12)
	owner_body.position.x = 0.0
	check(mob.health == hp, "no contact from outside the field")
	_book_single()
	var old_hook := run.hit_hook()
	director._floor_serial += 1
	run._fortune.advance(run, 0.12)
	var rng_after: int = run.engine.rng.state
	old_hook.call(mob, mob.get_aim_position(), 10.0, false, 1.0)
	check(mob.health == hp and run._fortune.pending.is_empty() and run.engine.rng.state == rng_after,
		"old volley and even old projectile hook cannot book on the new floor")
	var evicted := Mob.new()
	field.add_child(evicted)
	director._mob_specs[evicted.get_instance_id()] = {}
	run.engine.rng.seed = _seed_for(3)
	run.melee_hit(evicted, "right", 10.0, false, 2.0)
	check(not run._fortune.pending.is_empty(), "volley booked before target deletion")
	director._mob_specs.erase(evicted.get_instance_id())
	evicted.free()
	run._fortune.advance(run, 0.12)
	check(run._fortune.pending.is_empty(), "a freed target leaves no damage or dangling queue entry")
	_book_single()
	run.unbind()
	run.bind(owner_body, director, 1, 17, "bow_long", "hatchet_makeshift")
	check(run._fortune.pending.is_empty(), "unbind/rebind tears down all beats")
	run.engine.add_mod("lucky_single", 5)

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
	director._mob_specs[mob.get_instance_id()] = {}
	_cut(false)
	check(run.engine.rng.state == rng_before and run._fortune.pending.is_empty(), "a pure area beat cannot roll Fortune")

func _spell_receipt() -> void:
	# The cast ends before its spear arrives. The impact, not the caster's
	# next weapon, must decide both the paid amount and the echo's art.
	owner_body.ability = Cast.new()
	var spell := Spell.new()
	spell.on_hit = run.hit_hook()
	spell.source_id = owner_body.slot
	spell.damage = 20
	owner_body.ability = null
	run.engine.rng.seed = _seed_for(3)  # low enough to hit our sole 40% row
	mob.reduction = 0.5
	mob.health = 14.0
	spell._apply_direct(mob, mob.get_aim_position())
	spell.free()
	mob.reduction = 0.0
	check(mob.health == 4.0 and run._fortune.pending.size() == 1, "mitigated direct spell contact")
	if run._fortune.pending.size() == 1:
		var volley: Dictionary = run._fortune.pending[0]
		check(volley.damage == 6 and volley.style == "bone_spear", "six tenths of paid damage, original staff school frozen")
	run._fortune.advance(run, 0.12)
	check(not mob.alive and run.kills == 1 and director.total_kills == 1 and director.income == 5,
		"lethal echo spends one director defeat and one run kill")

func _kill_ownership() -> void:
	# A real Double Tap may kill synchronously inside the direct hit hook.
	mob = Mob.new()
	mob.position = Vector3(0, 0, -2)
	field.add_child(mob)
	director._mob_specs[mob.get_instance_id()] = {}
	mob.defeated.connect(director._on_enemy_defeated)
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
	check(not mob.alive and run.kills == 2 and director.credits == 2, "synchronous Double Tap owns exactly one kill")
	run.proc_hit(mob, true, 7.0)
	check(run.kills == 2 and director.total_kills == 2 and director.income == 10 and director.credits == 2,
		"a second death report has no receipt to spend")


func _echo_paths() -> void:
	var owner := Node3D.new()
	field.add_child(owner)
	owner.position = Vector3(3, 2, -1)
	var start := owner.global_position + Vector3.RIGHT
	var stop := start + Vector3(0, 3, -2)
	for style in ["shaft", "bone_spear", "fireball", "thrown"]:
		Fortune.draw(owner, style, start, stop, 1)
		var echo := owner.get_child(owner.get_child_count() - 1) as ProcFx.Echo
		echo.set_process(false)
		var damage_before := mob.health
		echo._process(echo.seconds * 0.5)
		check(echo.global_position.is_equal_approx(echo.start.lerp(stop, 0.5)),
			style + " follows solved world endpoints under an offset parent")
		echo._process(echo.seconds * 0.5)
		check(echo.global_position.is_equal_approx(stop) and mob.health == damage_before,
			style + " arrival cannot spend another hit")
		echo._process(0.17)
		check(echo.is_queued_for_deletion(), style + " travel tail has a finite cleanup deadline")
	owner.free()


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
