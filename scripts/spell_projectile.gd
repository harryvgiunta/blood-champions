extends Node3D
## Host-authoritative staff bolt.
## The bolt pays point contacts; the scene pays the terminal area, skipping
## bodies already booked by this bolt.

signal detonated(centre: Vector3, direction: Vector3)
signal impacted(enemy_hit: bool, position: Vector3)
## One solved visual contact, after the authoritative bounce/pierce decision.
signal ink_contact(at: Vector3, normal: Vector3, radius: float, continues: bool,
		resume: Vector3, outgoing: Vector3)

const StaffInk = preload("res://scripts/staff_ink.gd")
const BloodFx = preload("res://scripts/blood_fx.gd")
const ImpactRules = preload("res://scripts/impact_rules.gd")
const Perf = preload("res://scripts/perf_probe.gd")

const GRAVITY := Vector3(0.0, -1.6, 0.0)
# Above the combined authored pierce and hop budgets. At the cap stop at the
# last swept point, never advance blindly through the rest of a crowded lane.
const MAX_CONTACTS_PER_TICK := 16
enum Leg { STOP, PIERCE, BOUNCE }

var kind := "fireball"
var velocity := Vector3.ZERO
var flying := true
var age := 0.0
var damage := 0.0
var blast_radius := 3.0
var pierce := 0
var source_id := -1
var hit_mask := 1 | 2
var authoritative_damage := true
## The arena's on-hit chain for a staff's bolt. A campaign spell leaves it empty.
var crit := false
var proc_coeff := 1.0
var on_hit: Callable = Callable()
## A ranged bounce budget, shared by the bow and staff rows. A spell that folds
## to another body deals its direct hit there instead of detonating on the first.
var bounces := 0
var bounce_scale := 0.8
var bounce_provider: Callable = Callable()
var source_rig
## The caster's body; mobs read it through `note_attacker`.
var shooter: Node3D
var attacker_position := Vector3.ZERO
var visual_only := false
## Set before add_child only for the reliable staff mirror: its flight uses the
## same gravity but never queries local collisions or enters a hit callback.
var mirror_school := ""
var _query := PhysicsRayQueryParameters3D.new()
var _excluded: Array[RID] = []
var _victims: Dictionary = {}
var _school := "fireball"


func _ready() -> void:
	# Cinder Lance deliberately uses the fireball simulation. Read the active
	# spell for its skin, never retag `kind` or change how it pays a hit.
	_school = "grave_bloom" if kind == "bone" else kind
	if kind == "fireball" and is_instance_valid(shooter):
		var casting = shooter.get("ability")
		if is_instance_valid(casting) and str(casting.get("active_id")) == "cinder_lance":
			_school = "cinder_lance"
	if not mirror_school.is_empty():
		_school = mirror_school
	if not StaffInk.FLIGHTS.has(_school):
		_school = "fireball"
	StaffInk.flight(self, _school)
	_query.collision_mask = hit_mask
	_query.hit_from_inside = true


func launch(origin: Vector3, direction: Vector3, launch_speed: float,
		launch_damage: float, exclusions: Array[RID], mask: int,
		authoritative: bool, caster_position: Vector3 = Vector3.ZERO,
		radius: float = 3.0, pierce_count: int = 0, only_visual: bool = false) -> void:
	global_position = origin
	var aim := direction.normalized()
	if aim.length_squared() < 0.5:
		aim = Vector3.FORWARD
	velocity = aim * launch_speed
	damage = launch_damage
	blast_radius = radius
	pierce = pierce_count
	hit_mask = mask
	authoritative_damage = authoritative
	visual_only = only_visual
	source_rig = null
	attacker_position = caster_position if caster_position.is_finite() else origin
	_query.collision_mask = mask
	_excluded = exclusions.duplicate()
	_query.exclude = _excluded
	look_at(global_position + aim, Vector3.RIGHT if absf(aim.y) > 0.999 else Vector3.UP)


func _physics_process(delta: float) -> void:
	Perf.begin("missile")
	_fly(delta)
	Perf.end()


func _fly(delta: float) -> void:
	if not flying or is_queued_for_deletion() or delta <= 0.0:
		return
	# Expiry isn't a contact. Only sweep the fraction the bolt is still alive.
	var remaining := minf(delta, maxf(0.0, 5.0 - age))
	age += delta
	var end := global_position + (velocity + GRAVITY * (0.5 * remaining)) * remaining
	if visual_only or not mirror_school.is_empty():
		global_position = end
		velocity += GRAVITY * remaining
	else:
		var space := get_world_3d().direct_space_state
		var pending_at := Vector3.INF
		var pending_normal := Vector3.ZERO
		for _step in MAX_CONTACTS_PER_TICK:
			if remaining <= 0.0:
				break
			_query.from = global_position
			_query.to = end
			var hit := space.intersect_ray(_query)
			if hit.is_empty():
				global_position = end
				velocity += GRAVITY * remaining
				break
			# Report the previous mark before solving the next contact. If no
			# further body intervenes the last mark instead carries the exact
			# end-of-tick pose, where its mirror must resume next tick.
			if pending_at.is_finite():
				_contact(pending_at, pending_normal, 0.0)
			var length := global_position.distance_to(end)
			var fraction := clampf(global_position.distance_to(hit.position) / length,
				0.0, 1.0) if length > 0.0 else 0.0
			var spent := remaining * fraction
			velocity += GRAVITY * spent
			global_position = hit.position
			remaining -= spent
			var leg := _handle_hit(hit)
			if leg == Leg.STOP:
				return
			pending_at = hit.position
			pending_normal = hit.normal
			if leg == Leg.BOUNCE:
				end = global_position + (velocity + GRAVITY * (0.5 * remaining)) * remaining
			# A pierce retains this sweep's endpoint. No unswept exit nudge:
			# even a thin wall touching the far side of a body owns its hit.
		if pending_at.is_finite():
			_contact(pending_at, pending_normal, 0.0)
	if velocity.length_squared() > 0.000001:
		var aim := velocity.normalized()
		look_at(global_position + aim, Vector3.RIGHT if absf(aim.y) > 0.999 else Vector3.UP)
	if age >= 5.0 or global_position.y < -30.0:
		queue_free()


func _handle_hit(hit: Dictionary) -> Leg:
	var collider: Node3D = hit.collider
	var unit := not collider.has_method("is_shield") and (
		collider.has_method("take_damage") or collider.has_method("receive_melee"))
	var enemy_hit := unit and collider.has_method("take_damage")
	var leg := Leg.STOP
	if authoritative_damage and unit and not _victims.has(collider.get_instance_id()):
		var incoming := velocity
		var amount := damage
		var id := collider.get_instance_id()
		_victims[id] = true # The provider must not choose this body, either.
		if _try_bounce(collider, hit.position):
			leg = Leg.BOUNCE
		elif pierce > 0:
			pierce -= 1
			leg = Leg.PIERCE
		if leg != Leg.STOP or blast_radius <= 0.0:
			_apply_direct(collider, hit.position, incoming, amount)
		else:
			_victims.erase(id) # This body belongs to the area, not a point hit.
	elif authoritative_damage and not unit and blast_radius <= 0.0:
		if collider.has_method("receive_training_hit"):
			collider.call("receive_training_hit", velocity, damage)
		elif collider.has_method("receive_relic_hit"):
			collider.call("receive_relic_hit", damage, source_id)
	if leg != Leg.STOP:
		_excluded.append(hit.rid) # Not the body we're aiming at next.
		_query.exclude = _excluded
		impacted.emit(enemy_hit, hit.position)
		return leg
	flying = false
	if authoritative_damage:
		impacted.emit(enemy_hit, hit.position)
		_contact(hit.position, hit.normal, blast_radius)
		if blast_radius > 0.0:
			detonated.emit(hit.position, velocity.normalized())
	queue_free()
	return Leg.STOP


## Fold to the next body instead of detonating. The spell keeps one projectile's
## worth of life and loses `bounce_scale` of its damage on each hop.
func _try_bounce(collider: Object, at: Vector3) -> bool:
	if bounces <= 0 or not bounce_provider.is_valid():
		return false
	var found: Variant = bounce_provider.call(at, _victims, 12.0)
	if not found is CollisionObject3D or not is_instance_valid(found):
		return false
	var target: CollisionObject3D = found
	if target == collider or _victims.has(target.get_instance_id()) or _excluded.has(target.get_rid()):
		return false
	var aim: Vector3 = target.get_aim_position() if target.has_method("get_aim_position") \
		else target.global_position + Vector3.UP * 1.1
	var direction := aim - at
	if not direction.is_finite() or direction.length_squared() <= 0.0001:
		return false
	bounces -= 1
	damage *= maxf(0.0, bounce_scale)
	velocity = direction.normalized() * maxf(velocity.length(), 12.0)
	return true


func _apply_direct(unit: Node3D, at: Vector3, incoming: Vector3 = velocity, amount: float = damage) -> void:
	var direction := incoming.normalized()
	if is_instance_valid(shooter) and unit.has_method("note_attacker"):
		unit.note_attacker(shooter)
	if unit.has_method("note_impact"):
		unit.note_impact(ImpactRules.projectile_force(direction, ImpactRules.SPELL_STRENGTH))
	var before: Variant = unit.get("health")
	var defense := 0
	if unit.has_method("receive_melee"):
		defense = int(unit.receive_melee(amount, source_id, attacker_position, false))
	else:
		unit.take_damage(amount, source_id, false)
	if defense != 0 or not is_instance_valid(unit):
		return
	var paid := amount if before == null else float(before) - float(unit.get("health"))
	if paid <= 0.0:
		return
	if is_instance_valid(source_rig):
		BloodFx.impact(source_rig, at, direction, paid, false)
	if on_hit.is_valid():
		on_hit.call(unit, at, paid, crit, proc_coeff)


## WarbandAbilities is a plain Node, not a spatial root. Leave the print in
## the nearest world-space ancestor so freeing the missile cannot erase it.
func _contact(at: Vector3, outward: Vector3, radius: float) -> void:
	var world := get_parent()
	while world != null and not world is Node3D:
		world = world.get_parent()
	StaffInk.contact(world as Node3D, _school, at, outward, radius, flying)
	if ink_contact.has_connections():
		ink_contact.emit(at, outward, radius, flying, global_position, velocity)
