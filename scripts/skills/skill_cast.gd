extends Node3D
## One paid skill or echo, owned by the field where it was released. Gameplay
## lives on the physics clock. The visual node may expire before or after it.
const Combat = preload("res://scripts/combat.gd")
const Elements = preload("res://scripts/elements.gd")
const Feedback = preload("res://scripts/skills/skill_feedback.gd")
const MAX_TARGET_DISTANCE := 24.0
const ECHO_INTERVAL := 0.125

var id: String
var world: Node3D
var actor
var run
var level: int
var bonus: int
var copy_index: int
var copies: int
var secondary: bool
var grapple_serial: int
var strike
var origin: Vector3
var direction: Vector3
var forward: Vector3
var target: Vector3
var aim_point: Vector3
var weapon_damage: float
var elapsed: float
var _field := 0
var _handler
var _started := false
var _power := 1.0
var _ray := PhysicsRayQueryParameters3D.new()
var _sphere := SphereShape3D.new()
var _overlap := PhysicsShapeQueryParameters3D.new()

func setup(scene: Node3D, caster, skill: String, handler, at: Vector3, point: Vector3,
		rank: int, index: int, count: int, on_f: bool, opening) -> void:
	world = scene
	actor = caster
	run = caster.roguelite
	id = skill
	_handler = handler
	level = rank
	bonus = rank - 1
	copy_index = index
	copies = count
	secondary = on_f
	strike = opening
	if id == "grapple_hook": grapple_serial = actor.skill_effects.grapple.serial
	elapsed = -index * ECHO_INTERVAL
	origin = at
	direction = at.direction_to(point)
	if direction.is_zero_approx(): direction = -actor.rig.global_basis.z
	forward = Vector3(direction.x, 0.0, direction.z).normalized()
	if forward.is_zero_approx(): forward = -actor.global_basis.z
	aim_point = point
	target = at.move_toward(point, MAX_TARGET_DISTANCE)
	weapon_damage = Combat.throw_damage(actor.rig) / Combat.THROW_DAMAGE
	if is_instance_valid(run):
		_field = run.director.pose_field()
		_power = run.damage_multiplier() * (1.0 + run.engine.stat("throw_damage_mult"))
		weapon_damage *= float(run.active_profile().get("damage_mult", 1.0))
	_ray.collision_mask = 1
	_ray.hit_from_inside = true
	_overlap.collision_mask = 2
	_overlap.shape = _sphere

func _physics_process(dt: float) -> void:
	if not is_instance_valid(actor) or not actor.is_inside_tree() or not actor.authoritative \
			or not actor.alive or actor.downed or actor.floor_pending or not actor.combat.damage_enabled \
			or actor.roguelite != run or get_parent().is_queued_for_deletion():
		queue_free()
		return
	if _field != 0 and (not is_instance_valid(run) or not is_instance_valid(run.director) \
			or run.director.pose_field() != _field or run.director.stage != get_parent()):
		queue_free()
		return
	elapsed += dt
	if elapsed <= 0.0: return
	if not _started:
		_started = true
		dt = minf(dt, elapsed)
		# Projectiles retain full travel. A targeted area cannot be placed on
		# the far side of scenery visible only from the shoulder camera.
		var obstruction := _trace(origin, target)
		if not obstruction.is_empty(): target = obstruction.position - direction * 0.08
		_handler.begin(self)
	if _handler.step(self, dt): queue_free()

func _trace(a: Vector3, b: Vector3) -> Dictionary:
	_ray.from = a
	_ray.to = b
	return get_world_3d().direct_space_state.intersect_ray(_ray)

func clear_line(a: Vector3, b: Vector3) -> bool:
	return _trace(a, b).is_empty()

func ground(at: Vector3) -> Vector3:
	var hit := _trace(at + Vector3.UP * 1.5, at - Vector3.UP * 4.0)
	return hit.position if not hit.is_empty() and hit.normal.y > 0.35 else Vector3.INF

func center(unit: Node3D) -> Vector3:
	return unit.get_aim_position() if unit.has_method("get_aim_position") else unit.global_position + Vector3.UP

func can_hit(unit: Node3D) -> bool:
	if not is_instance_valid(unit) or unit == actor or unit.is_queued_for_deletion(): return false
	if unit.has_method("receive_training_hit"): return true
	if id in ["big_arrow", "grapple_hook"] and unit.has_method("receive_relic_hit"):
		return unit.get("alive") == true and unit.get("replica") != true
	if unit.get("alive") != true or unit.get("replica") == true or not unit.has_method("take_damage"): return false
	return run == null or unit.has_meta(&"admin_practice") or run.director.fortune_field(run, unit) == _field

## Layer 2 includes multi-part training targets. Return one entry per body,
## not one per collision shape, and use actual centres for area boundaries.
func enemies(at: Vector3, radius: float) -> Array[Node3D]:
	var targets: Array[Node3D] = []
	_sphere.radius = radius
	_overlap.transform = Transform3D(Basis.IDENTITY, at)
	var seen := {}
	for entry in get_world_3d().direct_space_state.intersect_shape(_overlap, 512):
		if seen.has(entry.collider_id): continue
		seen[entry.collider_id] = true
		var unit := entry.collider as Node3D
		if can_hit(unit) and at.distance_squared_to(center(unit)) <= radius * radius:
			targets.append(unit)
	return targets

func hit(unit: Node3D, base: float, element := Elements.PHYSICAL, crit_bonus := 0.0, crit_damage_bonus := 0.0) -> float:
	if not can_hit(unit): return 0.0
	var amount := base * _power
	if strike != null: amount *= strike.factor(unit)
	var crit := false
	if run != null:
		var roll: Dictionary = run.engine.roll_crit(crit_bonus)
		crit = roll.crit
		var multiplier: float = roll.mult + (crit_damage_bonus if crit else 0.0)
		amount *= multiplier * run.proximity_multiplier(center(unit))
	elif crit_bonus > 0.0:
		crit = actor.ability.proc_rng.randf() < crit_bonus
		if crit: amount *= 2.0 + crit_damage_bonus
	if unit.has_method("receive_training_hit"):
		unit.receive_training_hit(origin.direction_to(center(unit)), amount)
		if strike != null: strike.landed(unit, amount)
		return amount
	if unit.has_method("receive_relic_hit"):
		unit.receive_relic_hit(amount, actor.combat.source_id)
		if strike != null: strike.landed(unit, amount)
		return amount
	amount *= Elements.multiplier(unit, element, actor)
	if unit.has_method("note_attacker"): unit.note_attacker(actor)
	var before: float = unit.get("health")
	unit.take_damage(amount, actor.combat.source_id, false)
	if not is_instance_valid(unit): return 0.0
	var paid := clampf(before - float(unit.get("health")), 0.0, before)
	if paid <= 0.0: return 0.0
	if strike != null: strike.landed(unit, paid)
	var serrated := id == "fan_of_knives" and level >= 3 and crit
	if run != null:
		run.skill_hit(unit, paid, element, crit, serrated)
	elif unit.has_meta(&"admin_practice") and actor.practice_elements != null:
		actor.practice_elements.apply(unit, element, paid, actor.slot)
	return paid

func blast(at: Vector3, radius: float, base: float, element := Elements.PHYSICAL) -> int:
	var count := 0
	for unit in enemies(at, radius):
		if clear_line(at, center(unit)) and hit(unit, base, element) > 0.0:
			count += 1
	return count

func fx(kind: String, at: Vector3, to: Vector3, size: float, seconds: float) -> void:
	Feedback.emit(get_parent(), id, kind, at, to, size, seconds)
