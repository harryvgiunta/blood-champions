class_name ProcProjectile
extends Node3D
## A proc's own body: the spinning blade, the splinter ring, the crescent wave
## and the planted blood charge.
##
## These are deliberately not `arrow.gd`. An arrow is a player's shot with its own
## lag compensation, ammo and equipment rules; a proc is a consequence that the
## authority already decided to pay for. It flies for a short life, applies one
## damage figure it was handed, and tells its owner's runtime what it struck so
## the kill can be booked like any other.
##
## Damage from a proc never rolls procs again. That is the one rule that keeps
## Arrow Nova from eating the frame: eight splinters that each rolled a nova would
## be an unbounded fan-out, so the fan-out is exactly one deep by construction.

const Elements = preload("res://scripts/elements.gd")
const Fx = preload("res://scripts/vfx/mesh_vfx.gd")
const ProcFx = preload("res://scripts/roguelite/proc_fx.gd")
const Ribbon = preload("res://scripts/vfx/flight_ribbon.gd")
signal detonated(at: Vector3, reach: float)
signal presented(at: Vector3, motion: Vector3, age: float, finished: bool)
signal contacted(at: Vector3, normal: Vector3, terrain: bool, sequence: int)
const Hitbox = preload("res://scripts/hitbox.gd")
const BloodFx = preload("res://scripts/blood_fx.gd")
const MobLod = preload("res://scripts/mob_lod.gd")
const CombatReceipts = preload("res://scripts/warband/combat_receipts.gd")

const GRAVITY := Vector3(0.0, -5.0, 0.0)
const WORLD := 1
# The authored wind crest travels 0.9 m above the floor.
const CREST_HEIGHT := 0.16
const CONTACT_RESOLUTION := 0.001 # metres along the flight
const MAX_LIVE_PROCS := 28
static var _live_procs: Array[Node3D] = []

var kind := "dagger"
var velocity := Vector3.ZERO
var damage := 0.0
var source_id := -1
var shooter: Node3D
var hit_mask := 1 | 2
var pierce := 0
var radius := 0.0
var delay := 0.0
var life := 2.5
var crit := false
var proc := 1.0
## A guest's copy: it draws the flight and touches nothing. The host owns every
## blow, and a visual that applied damage would double it on the wire.
var visual_only := false
## Called with `(target, is_kill, damage)` after a blow lands, so the owner's
## runtime can book a kill without this node knowing what a kill is worth.
var hit_callback: Callable = Callable()
## The target a homing blade was pointed at when it was spawned.
var homing_target: Node3D
var homing_turn := 0.0

var _age := 0.0
var _struck: Dictionary = {}
var _spin := 0.0
var _visual: Node3D
var _detonated := false
var _query := PhysicsRayQueryParameters3D.new()
var _cover: PhysicsShapeQueryParameters3D
var _sweep: PhysicsShapeQueryParameters3D
var _capsule: CapsuleShape3D
var _spent: Array[RID] = []
var _visited: Array[RID] = []
var colour := ProcFx.BLOOD
var _trail: Ribbon.Streak
var _present_clock := 0.0
var _receipt_age := -1.0
var _receipt_point := Vector3.ZERO
var _contact_serial := 0


func _ready() -> void:
	_query.collision_mask = hit_mask
	if not visual_only and kind in ["wave", "splinter"]:
		_prepare_sweep()
	var kept: Array[Node3D] = []
	for p in _live_procs:
		if is_instance_valid(p) and not p.is_queued_for_deletion():
			kept.append(p)
	var cap := 14 if MobLod.crowd_count >= 24 else MAX_LIVE_PROCS
	while kept.size() >= cap:
		var oldest: Node3D = kept.pop_front()
		oldest.queue_free()
	kept.append(self)
	_live_procs = kept


func launch(origin: Vector3, direction: Vector3, speed: float, shot_damage: float) -> void:
	global_position = origin
	_receipt_point = origin
	velocity = direction.normalized() * speed
	damage = shot_damage
	if shooter is CollisionObject3D:
		var excluded: Array[RID] = [(shooter as CollisionObject3D).get_rid()]
		_query.exclude = excluded
		if _cover != null:
			_cover.exclude = excluded
			_spent.assign(excluded)
	if velocity.length_squared() > 0.0001:
		look_at(global_position + velocity.normalized(), Vector3.UP)
	_build_visual()
	if kind != "bomb":
		_trail = Ribbon.take(self, colour, colour, Ribbon.Style.SPELL, 0,
			"bone_spear" if kind == "splinter" else "splinter_bolt")
		if _trail != null: _trail.sample(global_position, 0.0)


func _physics_process(delta: float) -> void:
	if is_queued_for_deletion(): return
	var life_left := maxf(life - _age, 0.0)
	_age += delta
	match kind:
		"bomb":
			_tick_bomb(delta)
		"wave", "splinter":
			_tick_sweep(minf(delta, life_left))
		_:
			_tick_blade(delta)
	if _trail != null: _trail.sample(global_position, _age)
	if _age >= life:
		queue_free()
	if not visual_only:
		_present_clock += delta
		if is_queued_for_deletion() or (kind == "dagger" and homing_turn > 0.0 and _present_clock >= 0.05):
			_present_clock = 0.0
			presented.emit(global_position, velocity, _age, is_queued_for_deletion())


## Authoritative path correction, never a local hit test or arrival inference.
func receive_motion(at: Vector3, motion: Vector3, age: float) -> void:
	if not visual_only or age < _receipt_age: return
	global_position = at
	velocity = motion
	_age = age
	if _trail != null:
		# Replace the extrapolated tail, rather than connecting a correction back
		# through a predicted bend or mixing backwards particle timestamps.
		_trail.clear_history()
		_trail.sample(_receipt_point, maxf(_receipt_age, 0.0))
		_trail.sample(at, age)
	_receipt_age = age
	_receipt_point = at


func _show_contact(at: Vector3, normal: Vector3, terrain: bool) -> void:
	Fx.impact(get_parent() as Node3D, at, colour, 0.4, normal, terrain)
	_contact_serial += 1
	contacted.emit(at, normal, terrain, _contact_serial)


# --- flight ---------------------------------------------------------------

func _tick_blade(delta: float) -> void:
	if kind == "dagger":
		_spin += 18.0 * delta
		if _visual != null:
			_visual.rotation.z = _spin
		if is_instance_valid(homing_target) and homing_turn > 0.0:
			var wanted: Vector3 = (homing_target.global_position + Vector3.UP * 1.1) - global_position
			if wanted.length_squared() > 0.04:
				velocity = velocity.lerp(wanted.normalized() * velocity.length(),
					clampf(homing_turn * delta, 0.0, 1.0))
	var next := global_position + velocity * delta + GRAVITY * (0.5 * delta * delta)
	if kind == "dagger":
		velocity += GRAVITY * delta
	if visual_only:
		global_position = next
		return
	_query.from = global_position
	_query.to = next
	var hit := get_world_3d().direct_space_state.intersect_ray(_query)
	if hit.is_empty():
		global_position = next
		return
	global_position = hit.position
	_apply(hit.collider, hit.position)
	_show_contact(hit.position, hit.normal, ((hit.collider as CollisionObject3D).collision_layer & WORLD) != 0)
	queue_free()


func _prepare_sweep() -> void:
	var reach := maxf(radius, 0.6)
	_capsule = CapsuleShape3D.new()
	_capsule.radius = reach
	_sweep = PhysicsShapeQueryParameters3D.new()
	_sweep.shape = _capsule
	_sweep.collision_mask = hit_mask & ~WORLD
	_cover = PhysicsShapeQueryParameters3D.new()
	_cover.collision_mask = hit_mask & WORLD
	if kind == "wave":
		# The wind travels at shin height. Its full 1.4 m damage sphere dips
		# into the floor; only the thin, equally wide crest collides with terrain.
		var crest := CylinderShape3D.new()
		crest.radius = reach
		crest.height = CREST_HEIGHT
		_cover.shape = crest
	else:
		var splinter := SphereShape3D.new()
		splinter.radius = reach
		_cover.shape = splinter
	_query.collision_mask = _cover.collision_mask
	_query.hit_from_inside = true


func _tick_sweep(delta: float) -> void:
	if kind == "wave":
		_scale_wave(delta)
	var motion := velocity * delta
	if visual_only:
		global_position += motion
		return
	var space := get_world_3d().direct_space_state
	var start := global_position
	_cover.transform = Transform3D(Basis.IDENTITY, start)
	_cover.motion = Vector3.ZERO
	# A motion cast alone ignores cover already intersecting the launch volume.
	if not space.intersect_shape(_cover, 1).is_empty():
		queue_free()
		return
	var blocked := false
	if not motion.is_zero_approx():
		_cover.motion = motion
		var safe := space.cast_motion(_cover)[0]
		blocked = safe < 1.0
		motion *= safe
	_sweep_bodies(space, start, motion)
	if not is_queued_for_deletion():
		global_position = start + motion
		if blocked:
			queue_free()


# The union of a sphere along a segment is a capsule. One overlap clears an
# empty lane. Only on a hit do we narrow the occupied prefix to the first mm
# of contact. Unlike point samples, nested prefixes cannot skip a thin flank.
func _sweep_bodies(space: PhysicsDirectSpaceState3D, start: Vector3, motion: Vector3) -> void:
	var length := motion.length()
	var direction := motion / length if length > 0.0 else Vector3.UP
	var basis := Basis(Quaternion(Vector3.UP, direction))
	var travelled := 0.0
	_visited.assign(_spent)
	while not is_queued_for_deletion():
		_sweep.exclude = _visited
		var remaining := length - travelled
		var origin := global_position
		var hits := _contacts(space, origin, direction, basis, remaining)
		if hits.is_empty():
			return
		var initial := _contacts(space, origin, direction, basis, 0.0)
		if not initial.is_empty():
			hits = initial
		else:
			var clear := 0.0
			var contact := remaining
			while contact - clear > CONTACT_RESOLUTION:
				var mid := (clear + contact) * 0.5
				var earlier := _contacts(space, origin, direction, basis, mid)
				if earlier.is_empty():
					clear = mid
				else:
					contact = mid
					hits = earlier
			travelled = minf(length, travelled + contact)
			global_position = start + direction * travelled
		# Physics does not promise overlap order. Resolve simultaneous contacts
		# stably, and exclude every visited RID (including ineligible contacts)
		# before another query, even if we started inside several shapes.
		hits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return a.collider_id < b.collider_id)
		for hit in hits:
			if not _visited.has(hit.rid):
				_visited.append(hit.rid)
			var unit := hit.collider as CollisionObject3D
			if not is_instance_valid(unit) or _struck.has(hit.collider_id):
				continue
			# A broad hit shape can protrude through a thin or low wall. Check
			# its shape centre from contact, not from the end of the frame.
			var owner_id := unit.shape_find_owner(hit.shape)
			_query.from = global_position
			_query.to = unit.to_global(unit.shape_owner_get_transform(owner_id).origin)
			if not _query.from.is_equal_approx(_query.to) and not space.intersect_ray(_query).is_empty():
				continue
			_apply(unit, global_position)
			if _struck.has(hit.collider_id):
				_spent.append(hit.rid)
			if is_queued_for_deletion():
				return


func _contacts(space: PhysicsDirectSpaceState3D, origin: Vector3, direction: Vector3,
		basis: Basis, distance: float) -> Array[Dictionary]:
	_capsule.height = 2.0 * _capsule.radius + distance
	_sweep.transform = Transform3D(basis, origin + direction * (0.5 * distance))
	return space.intersect_shape(_sweep)


func _scale_wave(_delta: float) -> void:
	if not is_instance_valid(_visual): return
	((_visual as MeshInstance3D).material_override as ShaderMaterial).set_shader_parameter(&"dissolve_progress",
		Fx.Timing.erode(_age / maxf(life, 0.01), 0.72))


# --- the charge ------------------------------------------------------------

func _tick_bomb(_delta: float) -> void:
	if _detonated or visual_only: return
	if _age >= delay:
		_detonate()


func _detonate() -> void:
	if _detonated or visual_only: return
	_detonated = true
	if not visual_only:
		var shape := SphereShape3D.new()
		shape.radius = maxf(radius, 1.0)
		var params := PhysicsShapeQueryParameters3D.new()
		params.shape = shape
		params.transform = Transform3D(Basis(), global_position)
		params.collision_mask = hit_mask
		params.exclude = _query.exclude
		var hits := get_world_3d().direct_space_state.intersect_shape(params, 24)
		for entry in hits:
			_apply(entry.get("collider"), global_position)
	_detonated_visual()
	detonated.emit(global_position, maxf(radius, 1.0))
	# Presentation is detached under the owning scene, not a second fuse timer.
	queue_free()


func _detonated_visual() -> void:
	Fx.retire(_visual)
	ProcFx.blast_front(get_parent() as Node3D, global_position, maxf(radius, 1.0), colour)


# --- the blow --------------------------------------------------------------

func _apply(collider: Object, at: Vector3) -> void:
	if visual_only:
		return
	if collider == null or not (collider is Node):
		return
	var unit := collider as Node
	var relic := unit.has_method("receive_relic_hit")
	if not relic and not unit.has_method("take_damage"):
		return
	if unit == shooter:
		return
	var id := unit.get_instance_id()
	if _struck.has(id):
		return
	_struck[id] = true
	var applied := damage * (Hitbox.damage_multiplier(true) if crit else 1.0)
	if relic:
		unit.call("receive_relic_hit", applied, source_id)
	else:
		if unit.has_method("note_attacker") and is_instance_valid(shooter):
			unit.note_attacker(shooter)
		if unit.has_method("note_impact"):
			unit.note_impact(velocity.normalized() * maxf(velocity.length(), 1.0) * 0.33)
		applied *= Elements.exposure(unit, Elements.FIRE if kind == "bomb" else Elements.PHYSICAL)
		unit.take_damage(applied, source_id, false)
		BloodFx.impact(self, at, velocity.normalized(), applied, false)
		CombatReceipts.enrich_contact(unit, at, velocity.normalized(), "", "right", false, false, true, source_id)
		var died: bool = unit.get("alive") == false
		if hit_callback.is_valid():
			hit_callback.call(unit, died, applied)
	if kind in ["wave", "splinter"]:
		_show_contact(at, -velocity.normalized(), false)
	if kind == "dagger":
		return
	if pierce > 0:
		pierce -= 1
		return
	if kind == "splinter":
		queue_free()


# --- looks -----------------------------------------------------------------

func _build_visual() -> void:
	if kind == "bomb":
		_visual = ProcFx.bomb_charge(self, global_position, radius, delay, colour)
		return
	var mesh_id := "slash_arc" if kind in ["wave", "dagger"] else "sharp_splinter"
	var core := Fx.flight(self, colour, mesh_id)
	_visual = core
	if kind == "wave":
		# Fit the authored crest inside the actual sweep: no age-driven widening.
		var bounds := core.mesh.get_aabb().size
		core.scale = Vector3(2.0 * maxf(radius, 0.6) / (bounds.x * 1.15),
			CREST_HEIGHT / (bounds.y * 1.15 * 1.16), maxf(radius, 0.6) / (bounds.z * 1.15))
		(core.material_override as ShaderMaterial).set_shader_parameter(&"displacement", 0.0)
	else:
		core.scale = Vector3(0.32, 0.32, 0.5) if kind == "dagger" else Vector3(0.15, 0.15, 0.42)
