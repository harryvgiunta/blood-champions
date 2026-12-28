extends RefCounted
## One cast pays for one fixed window. Only the authority samples weapon contacts;
## guests receive the remaining time, never a cast, a proc roll or a damage cue.
signal burst(at: Vector3, normal: Vector3, radius: float)
const Skills = preload("res://scripts/skills/skill_rules.gd")
const Elements = preload("res://scripts/elements.gd")
const Traits = preload("res://scripts/attack_traits.gd")
const ID := "ember_edge"
const SECONDS := 7.0
var left := 0.0
var _damage := 0.0
var _radius := 0.0
var _shape := SphereShape3D.new()
var _overlap := PhysicsShapeQueryParameters3D.new()
var _sight := PhysicsRayQueryParameters3D.new()

func _init() -> void:
	_overlap.shape = _shape
	_sight.collision_mask = 1
	_sight.hit_from_inside = true


func activate(actor, level: int, copies: int) -> void:
	if not actor.authoritative or not actor.alive or actor.downed or actor.rig.weapon == "none":
		return
	var bonus := clampi(level, 1, Skills.MAX_LEVEL) - 1
	# Fold repeated casts into one stronger flame, not extra contact receipts.
	_damage = (18.0 + 3.0 * bonus) * clampi(copies, 1, 3)
	_radius = 0.7 + 0.08 * bonus
	_set_left(actor, SECONDS)


func contact_damage(actor, hand: String, event: int) -> float:
	if left <= 0.0 or not actor.authoritative or not actor.alive or actor.downed \
			or not actor.combat.damage_enabled or event == Traits.Hit.PROC:
		return 0.0
	var rig = actor.rig
	var melee := event == Traits.Hit.MELEE
	var bow: bool = rig.weapon == "bow"
	var worn: float
	if rig.staff_active:
		# The staff is a hybrid: the worn channels add, the base counts once.
		worn = rig.spell_scale()
		if melee: worn += rig.melee_scale() - 1.0
	else:
		worn = rig.ranged_scale() if bow else rig.melee_scale()
	var damage := _damage * maxf(0.0, worn)
	# A held ray spends a second's fire across its five ticks. Periodic status
	# damage and secondary procs do not enter the weapon resolver at all.
	if event == Traits.Hit.TICK:
		damage *= 0.2
	var run = actor.bonus_run() if actor.has_method("bonus_run") else actor.roguelite
	if run == null:
		return damage
	var engine = run.engine
	var power: float = 1.0 + engine.stat("damage_mult")
	if melee:
		power += engine.stat("melee_damage_mult") + engine.stat_for(run.melee_family(hand), "ability_damage_mult")
		# The ordinary melee receipt owns the delayed wound.
		damage *= maxf(0.0, 1.0 - engine.stat("melee_delay_share"))
	if rig.staff_active:
		power += engine.stat_for("staff", "spell_damage_mult")
	elif bow:
		power += engine.stat_for("bow", "arrow_damage_mult")
	return damage * maxf(0.0, power) * (1.0 + engine.stat("throw_damage_mult")) \
		* engine.stat("compact_damage_factor") * run.conditional_multiplier() \
		* run.timed_damage_multiplier() * float(run.active_profile().get("damage_mult", 1.0))


## A projectile can pierce, bounce, or arrive after the window closes. Sample
## once per actual body contact. X is the unexposed splash price; Y joins the
## original attack through defense and is apportioned by paid health loss.
static func projectile_fire(actor, unit: Node, amount: float) -> Vector2:
	if amount <= 0.0 or not is_instance_valid(actor):
		return Vector2.ZERO
	var edge = actor.get("ember_edge")
	if edge == null or edge.left <= 0.0:
		return Vector2.ZERO
	var base: float = edge.contact_damage(actor, "right", Traits.Hit.PROJECTILE)
	return Vector2(base, base * Elements.multiplier(unit, Elements.FIRE, actor))


static func projectile_hit(actor, unit: Node3D, at: Vector3, paid: float, amount: float,
		fire: Vector2, hook: Callable, crit: bool, proc: float) -> void:
	if fire.x > 0.0 and is_instance_valid(actor):
		var share := fire.y / amount
		actor.ember_edge.splash(actor, unit, at, fire.x, paid * share)
		if hook.is_valid(): hook.call(unit, at, paid, crit, proc, share)
	elif hook.is_valid():
		hook.call(unit, at, paid, crit, proc)


## The original receipt owns primary damage, native status and on-hit procs.
## Only adjacent enemies take another hit, each with its own fire exposure.
func splash(actor, primary: Node3D, at: Vector3, damage: float, paid_fire: float) -> void:
	if left <= 0.0 or damage <= 0.0 or not at.is_finite() or not actor.authoritative or not actor.alive \
			or actor.downed or not actor.combat.damage_enabled:
		return
	var run = actor.bonus_run() if actor.has_method("bonus_run") else actor.roguelite
	var in_run := run != null and is_instance_valid(run.director)
	if in_run and paid_fire > 0.0 and primary.get("alive") == true \
			and (primary.has_meta(&"admin_practice") or run.director.fortune_field(run, primary) >= 0):
		run.apply_skill_coatings(primary, paid_fire)
	burst.emit(at, at.direction_to(actor.get_aim_position()), _radius)
	_shape.radius = _radius
	_overlap.transform = Transform3D(Basis.IDENTITY, at)
	_overlap.collision_mask = actor.combat.target_mask
	_overlap.exclude = [actor.get_rid()]
	_sight.from = at
	_sight.exclude = _overlap.exclude
	var space: PhysicsDirectSpaceState3D = actor.get_world_3d().direct_space_state
	var victims := {primary.get_instance_id(): true}
	for hit in space.intersect_shape(_overlap, actor.combat.MAX_CLEAVE_CONTACTS):
		var unit = hit.collider
		if unit == actor or victims.has(unit.get_instance_id()) \
				or not unit.has_method("take_damage") or unit.get("alive") != true:
			continue
		victims[unit.get_instance_id()] = true
		_sight.to = unit.get_aim_position() if unit.has_method("get_aim_position") else unit.global_position
		if not space.intersect_ray(_sight).is_empty():
			continue
		if unit.has_method("note_attacker"):
			unit.note_attacker(actor)
		var before: Variant = unit.get("health")
		var amount := damage * Elements.multiplier(unit, Elements.FIRE, actor)
		unit.take_damage(amount, actor.combat.source_id, false)
		if not is_instance_valid(unit): continue
		var paid := amount if before == null else float(before) - float(unit.get("health"))
		if paid <= 0.0: continue
		if in_run and (unit.has_meta(&"admin_practice") or run.director.fortune_field(run, unit, true) >= 0):
			run.skill_hit(unit, paid, Elements.FIRE, false, false)
		elif unit.has_meta(&"admin_practice") and actor.practice_elements != null:
			actor.practice_elements.apply(unit, Elements.FIRE, paid, actor.slot)


func advance(actor, delta: float) -> void:
	if left > 0.0:
		_set_left(actor, maxf(0.0, left - delta) if actor.alive and not actor.downed else 0.0)


func clear(actor) -> void:
	_set_left(actor, 0.0)


func receive(actor, seconds: float) -> void:
	var has_ember: bool = actor.skill_id == ID or actor.skill_f_id == ID \
		or (actor.get("extra_skills") is Dictionary and (actor.extra_skills as Dictionary).values().has(ID))
	_set_left(actor, clampf(seconds, 0.0, SECONDS) if actor.alive and not actor.downed \
		and has_ember and actor.rig.weapon != "none" else 0.0)


func copy_from(actor, other) -> void:
	if other == null or float(other.left) <= 0.0 or not actor.alive or actor.downed or actor.rig.weapon == "none":
		return
	_damage = float(other._damage)
	_radius = float(other._radius)
	_set_left(actor, float(other.left))


func _set_left(actor, seconds: float) -> void:
	var was_lit := left > 0.0
	left = seconds
	if was_lit != (left > 0.0):
		actor.rig.set_ember_edge(left > 0.0)
