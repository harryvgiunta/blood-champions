extends RefCounted
## An on-hit staff imbue. The host owns its seven-second life; replicas only show it.
signal burst(at: Vector3, normal: Vector3, radius: float)
const Rules = preload("res://scripts/ability_rules.gd")
const Elements = preload("res://scripts/elements.gd")
const Traits = preload("res://scripts/attack_traits.gd")
const Stamina = preload("res://scripts/stamina.gd")
const ID := "ember_edge"
var left := 0.0
var _shape := SphereShape3D.new()
var _overlap := PhysicsShapeQueryParameters3D.new()
var _sight := PhysicsRayQueryParameters3D.new()

func _init() -> void:
	_overlap.shape = _shape
	_sight.collision_mask = 1
	_sight.hit_from_inside = true

## A paid contact's already-sampled fire, never a second fire hit on its victim.
## Secondary damage uses the same hostile mask and scenery sight as melee, but
## is not another attack: only its kill credit may enter the run's proc path.
func splash(actor, primary: Node3D, hand: String, landed: float, event: int,
		at: Vector3, damage: float) -> void:
	if damage <= 0.0 or landed <= 0.0 or not at.is_finite() \
			or not actor.authoritative or not actor.alive or actor.downed \
			or not actor.combat.damage_enabled or hand != "right" or event != Traits.Hit.MELEE:
		return
	var radius := float(Rules.by_id(ID).effect.splash_radius)
	burst.emit(at, at.direction_to(actor.get_aim_position()), radius)
	_shape.radius = radius
	_overlap.transform = Transform3D(Basis.IDENTITY, at)
	_overlap.collision_mask = actor.combat.target_mask
	_overlap.exclude = [actor.get_rid()]
	_sight.from = at
	_sight.exclude = [actor.get_rid()]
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
		var run = actor.roguelite
		if run != null and is_instance_valid(run.director) and run.director.fortune_field(run, unit, true) >= 0:
			run.director.elements.apply(unit, Elements.FIRE, paid, actor.slot, run)
			run.proc_hit(unit, not unit.alive, paid)
		elif unit.has_meta(&"admin_practice") and actor.practice_elements != null:
			actor.practice_elements.apply(unit, Elements.FIRE, paid, actor.slot)

func rank_for(actor) -> int:
	if not actor.rig.staff_active or not Rules.fits_rig(Rules.by_id(ID), actor.rig):
		return 0
	return actor.roguelite.ability_level(ID) if actor.roguelite != null \
		else int(Rules.primary_starter(actor.rig) == ID)

func on_hit(actor, hand: String, damage: float, event: int) -> void:
	if not actor.authoritative or not actor.alive or actor.downed \
			or hand != "right" or event != Traits.Hit.MELEE or damage <= 0.0:
		return
	var rank := rank_for(actor)
	var definition := Rules.by_id(ID)
	if rank <= 0 or not Stamina.can_pay(actor, float(definition.stamina_cost), true):
		return
	var sample: float = actor.ability.roll_sample.call() if actor.ability.roll_sample.is_valid() \
		else actor.ability.proc_rng.randf()
	if sample < Rules.proc_chance(ID, rank) and Stamina.spend(actor, float(definition.stamina_cost), true):
		_set_left(actor, float(definition.effect.seconds))

func contact_damage(actor, hand: String, event: int) -> float:
	if left <= 0.0 or not actor.authoritative or not actor.alive or actor.downed \
			or hand != "right" or event != Traits.Hit.MELEE:
		return 0.0
	var rank := rank_for(actor)
	if rank <= 0:
		return 0.0
	# Both worn channels improve one melee fire hit; the base is counted once.
	var worn: float = maxf(0.0, actor.rig.melee_scale() + actor.rig.spell_scale() - 1.0)
	var damage := float(Rules.by_id(ID).effect.damage) * Rules.proc_power(ID, rank) * worn
	var run = actor.roguelite
	if run == null:
		return damage
	var engine = run.engine
	var power: float = 1.0 + engine.stat("damage_mult") + engine.stat("melee_damage_mult") \
		+ engine.stat_for("two_hand", "ability_damage_mult") + engine.stat_for("staff", "spell_damage_mult")
	# The delayed wound receives the withheld share through the ordinary melee hit.
	return damage * maxf(0.0, power) * engine.stat("compact_damage_factor") \
		* maxf(0.0, 1.0 - engine.stat("melee_delay_share")) \
		* run.conditional_multiplier() * run.timed_damage_multiplier() \
		* float(run.active_profile().get("damage_mult", 1.0))

func advance(actor, delta: float) -> void:
	if left <= 0.0:
		return
	if not actor.alive or actor.downed or rank_for(actor) <= 0:
		clear(actor)
	else:
		_set_left(actor, maxf(0.0, left - delta))

func clear(actor) -> void:
	_set_left(actor, 0.0)

func receive(actor, seconds: float) -> void:
	_set_left(actor, clampf(seconds, 0.0, float(Rules.by_id(ID).effect.seconds)) \
		if actor.alive and not actor.downed and Rules.fits_rig(Rules.by_id(ID), actor.rig) else 0.0)

func _set_left(actor, seconds: float) -> void:
	var was_lit := left > 0.0
	left = seconds
	if was_lit != (left > 0.0):
		actor.rig.set_ember_edge(left > 0.0)
