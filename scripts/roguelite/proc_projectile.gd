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

const Geo = preload("res://scripts/geo.gd")
const Atelier = preload("res://scripts/vfx/atelier.gd")
const Hitbox = preload("res://scripts/hitbox.gd")
const BloodFx = preload("res://scripts/blood_fx.gd")

const GRAVITY := Vector3(0.0, -5.0, 0.0)
const WORLD := 1
# The authored wind crest travels 0.9 m above the floor.
const CREST_HEIGHT := 0.16
const CONTACT_RESOLUTION := 0.001 # metres along the flight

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
var _explode_at := Vector3.ZERO
var _cover: PhysicsShapeQueryParameters3D
var _sweep: PhysicsShapeQueryParameters3D
var _capsule: CapsuleShape3D
var _spent: Array[RID] = []
var _visited: Array[RID] = []


func _ready() -> void:
	_query.collision_mask = hit_mask
	if not visual_only and kind in ["wave", "splinter"]:
		_prepare_sweep()
	_build_visual()


func launch(origin: Vector3, direction: Vector3, speed: float, shot_damage: float) -> void:
	global_position = origin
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


func _physics_process(delta: float) -> void:
	var life_left := maxf(life - _age, 0.0)
	_age += delta
	match kind:
		"bomb":
			_tick_bomb(delta)
		"wave", "splinter":
			_tick_sweep(minf(delta, life_left))
		_:
			_tick_blade(delta)
	if _age >= life:
		queue_free()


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


func _scale_wave(delta: float) -> void:
	if _visual == null:
		return
	var grow := 1.0 + _age * 2.4
	_visual.scale = Vector3(grow, 1.0, 1.0)
	if _visual is MeshInstance3D:
		(_visual as MeshInstance3D).transparency = clampf(_age / maxf(life, 0.01), 0.0, 1.0)


# --- the charge ------------------------------------------------------------

func _tick_bomb(delta: float) -> void:
	if _detonated:
		return
	if is_instance_valid(_visual):
		var pulse := 1.0 + sin(_age * 30.0) * 0.14
		_visual.scale = Vector3.ONE * pulse
	if _age >= delay:
		_detonate()


func _detonate() -> void:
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
	# The flash is a tween on this node, so the charge stays long enough for it
	# to play out; `_physics_process` frees it on the extended clock.
	life = _age + 0.4


func _detonated_visual() -> void:
	var flash_radius := maxf(radius, 1.0) * 0.5
	var flash := Geo.mesh_node(self, Atelier.mesh(&"proc_sphere"),
		Geo.material(Color(0.9, 0.18, 0.12), 0.0, 0.4))
	flash.scale = Vector3.ONE * flash_radius
	flash.name = "BombFlash"
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var light := OmniLight3D.new()
	light.light_color = Color(0.95, 0.22, 0.12)
	light.light_energy = 4.0
	light.omni_range = maxf(radius, 1.0) * 3.0
	add_child(light)
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(flash, "scale", Vector3.ONE * (flash_radius * 2.4), 0.22)
	tween.tween_property(light, "light_energy", 0.0, 0.26)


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
		unit.take_damage(applied, source_id, false)
		BloodFx.impact(self, at, velocity.normalized(), applied, false)
		var died: bool = unit.get("alive") == false
		if hit_callback.is_valid():
			hit_callback.call(unit, died, applied)
	if kind == "dagger":
		return
	if pierce > 0:
		pierce -= 1
		return
	if kind == "splinter":
		queue_free()


# --- looks -----------------------------------------------------------------

func _build_visual() -> void:
	match kind:
		"dagger":
			_visual = _make_dagger()
		"splinter":
			_visual = _make_splinter()
		"wave":
			_visual = _make_wave()
		"bomb":
			_visual = _make_bomb()
		_:
			_visual = _make_splinter()
	if _visual != null:
		add_child(_visual)


func _make_dagger() -> Node3D:
	var root := Node3D.new()
	root.name = "ProcDagger"
	var iron := Geo.material(Color(0.62, 0.65, 0.67), 0.55, 0.36)
	var hide := Geo.material(Color(0.26, 0.18, 0.12), 0.0, 0.9)
	var blade := Geo.mesh_node(root, Atelier.mesh(&"proc_dagger_blade"), iron, Vector3(0.0, 0.0, -0.17))
	blade.name = "Blade"
	Geo.mesh_node(root, Atelier.mesh(&"proc_dagger_grip"), hide, Vector3(0.0, 0.0, 0.06))
	var glow := Geo.mesh_node(root, Atelier.mesh(&"proc_sphere"),
		Geo.material(Color(0.95, 0.36, 0.24), 0.0, 0.3), Vector3(0.0, 0.0, -0.33))
	glow.scale = Vector3.ONE * 0.055
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return root


func _make_splinter() -> Node3D:
	var root := Node3D.new()
	root.name = "ProcSplinter"
	var bone := Geo.material(Color(0.86, 0.78, 0.64), 0.0, 0.55)
	Geo.mesh_node(root, Atelier.mesh(&"proc_splinter_shaft"), bone, Vector3(0.0, 0.0, -0.21))
	return root


func _make_wave() -> Node3D:
	var root := Node3D.new()
	root.name = "ProcWave"
	var blood := Geo.material(Color(0.62, 0.10, 0.09), 0.0, 0.42)
	blood.emission_enabled = true
	blood.emission = Color(0.55, 0.06, 0.05)
	blood.emission_energy_multiplier = 1.4
	# A crescent built from three overlapping blades of wind: wide in the middle,
	# thinning to points at either end.
	var middle := Geo.mesh_node(root, Atelier.mesh(&"proc_wave_middle"), blood)
	middle.name = "Wave"
	middle.rotation.x = 0.0
	for side in [-1.0, 1.0]:
		var tip := Geo.mesh_node(root, Atelier.mesh(&"proc_wave_tip"), blood,
			Vector3(float(side) * 1.35, 0.0, 0.25))
		tip.rotation.y = float(side) * 0.42
	return root


func _make_bomb() -> Node3D:
	var root := Node3D.new()
	root.name = "ProcBomb"
	var meat := Geo.material(Color(0.42, 0.06, 0.06), 0.0, 0.5)
	meat.emission_enabled = true
	meat.emission = Color(0.75, 0.10, 0.06)
	meat.emission_energy_multiplier = 2.2
	var sphere := Atelier.mesh(&"proc_sphere")
	Geo.mesh_node(root, sphere, meat).scale = Vector3.ONE * 0.20
	for index in 4:
		var spike := Geo.mesh_node(root, sphere, meat,
			Vector3(cos(TAU * index / 4.0) * 0.24, 0.06, sin(TAU * index / 4.0) * 0.24))
		spike.scale = Vector3.ONE * 0.07
		spike.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return root
