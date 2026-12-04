extends Node3D
## Host-authoritative spell projectile: the Ember Staff's fireball and the Bone
## Staff's spear. Direct hits and detonations are presentation here; the scene
## that owns authority applies the area damage from the `detonated` signal.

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
var _bounced: Dictionary = {}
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
	look_at(global_position + aim, Vector3.UP)


func _physics_process(delta: float) -> void:
	Perf.begin("missile")
	_fly(delta)
	Perf.end()


func _fly(delta: float) -> void:
	age += delta
	if not flying:
		if age > 4.0:
			queue_free()
		return
	var next := global_position + velocity * delta + GRAVITY * (0.5 * delta * delta)
	velocity += GRAVITY * delta
	if mirror_school.is_empty():
		_query.from = global_position
		_query.to = next
		var hit := get_world_3d().direct_space_state.intersect_ray(_query)
		if not hit.is_empty():
			_handle_hit(hit, next)
			return
	global_position = next
	look_at(global_position + velocity, Vector3.UP)
	if age > 5.0 or global_position.y < -30.0:
		queue_free()


func _handle_hit(hit: Dictionary, next: Vector3) -> void:
	var collider: Object = hit.collider
	var is_shield: bool = collider.has_method("is_shield")
	var unit: Object = collider
	var is_unit := is_instance_valid(unit) and unit is Node3D \
		and (unit.has_method("take_damage") or unit.has_method("receive_melee")) \
		and not is_shield
	var enemy_hit := is_unit and collider.has_method("take_damage")
	global_position = hit.position
	if is_unit and not visual_only \
			and not _victims.has(unit.get_instance_id()) and bounces > 0:
		_victims[unit.get_instance_id()] = true
		if authoritative_damage:
			_apply_direct(unit, hit.position)
		if _try_bounce(unit, hit.position):
			_contact(hit.position, hit.normal, 0.0)
			impacted.emit(enemy_hit, hit.position)
			return
	if is_unit and not visual_only and not _victims.has(unit.get_instance_id()) and pierce > 0:
		_victims[unit.get_instance_id()] = true
		pierce -= 1
		if authoritative_damage:
			_apply_direct(unit, hit.position)
		var resume: Vector3 = hit.position + velocity.normalized() * 0.12
		_contact(hit.position, hit.normal, 0.0, resume)
		impacted.emit(enemy_hit, hit.position)
		# Punch through: exclude the body and resume just past the contact.
		var rid: RID = hit.rid
		if not _excluded.has(rid):
			_excluded.append(rid)
		_query.exclude = _excluded
		global_position = resume
		return
	flying = false
	if not visual_only:
		# Scenery stops the bolt. A bursting spell's Combat.ability_blast
		# already includes this collider; only a point spell needs a direct hit.
		if authoritative_damage and blast_radius <= 0.0 and collider.has_method("receive_training_hit"):
			collider.call("receive_training_hit", velocity, damage)
		if authoritative_damage and blast_radius <= 0.0 and collider.has_method("receive_relic_hit"):
			collider.call("receive_relic_hit", damage, source_id)
		impacted.emit(enemy_hit, hit.position)
		_contact(hit.position, hit.normal, blast_radius)
		detonated.emit(global_position, velocity.normalized())
	queue_free()


## Fold to the next body instead of detonating. The spell keeps one projectile's
## worth of life and loses `bounce_scale` of its damage on each hop.
func _try_bounce(collider: Object, at: Vector3) -> bool:
	if bounces <= 0 or not bounce_provider.is_valid():
		return false
	if collider != null and collider is Node:
		_bounced[(collider as Node).get_instance_id()] = true
	var found: Variant = bounce_provider.call(at, _bounced, 12.0)
	if not (found is Node3D) or not is_instance_valid(found):
		return false
	var target: Node3D = found
	if not (target is CollisionObject3D):
		return false
	var direction: Vector3 = (target.global_position + Vector3.UP * 1.1) - at
	if direction.length_squared() <= 0.0001:
		return false
	bounces -= 1
	damage *= maxf(0.0, bounce_scale)
	flying = true
	global_position = at + direction.normalized() * 0.08
	velocity = direction.normalized() * maxf(velocity.length(), 12.0)
	look_at(global_position + velocity, Vector3.UP)
	var rid: RID = target.get_rid()
	if not _excluded.has(rid):
		_excluded.append(rid)
	_query.exclude = _excluded
	return true


func _apply_direct(unit: Node3D, at: Vector3) -> void:
	var direction := velocity.normalized()
	if is_instance_valid(shooter) and unit.has_method("note_attacker"):
		unit.note_attacker(shooter)
	if unit.has_method("note_impact"):
		unit.note_impact(ImpactRules.projectile_force(direction, ImpactRules.SPELL_STRENGTH))
	var before: Variant = unit.get("health")
	var defense := 0
	if unit.has_method("receive_melee"):
		defense = int(unit.receive_melee(damage, source_id, attacker_position, false))
	else:
		unit.take_damage(damage, source_id, false)
	if defense != 0 or not is_instance_valid(unit):
		return
	var paid := damage if before == null else float(before) - float(unit.get("health"))
	if paid <= 0.0:
		return
	if is_instance_valid(source_rig):
		BloodFx.impact(source_rig, at, direction, paid, false)
	if on_hit.is_valid():
		on_hit.call(unit, at, paid, crit, proc_coeff)


## WarbandAbilities is a plain Node, not a spatial root. Leave the print in
## the nearest world-space ancestor so freeing the missile cannot erase it.
func _contact(at: Vector3, outward: Vector3, radius: float,
		resume: Vector3 = Vector3.INF) -> void:
	var world := get_parent()
	while world != null and not world is Node3D:
		world = world.get_parent()
	StaffInk.contact(world as Node3D, _school, at, outward, radius, flying)
	if ink_contact.has_connections():
		ink_contact.emit(at, outward, radius, flying,
			resume if resume.is_finite() else global_position, velocity)
