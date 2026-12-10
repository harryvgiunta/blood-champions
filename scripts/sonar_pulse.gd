extends "res://scripts/flying_spell.gd"
## A directed acoustic front, not a solid missile. Orange calls spread across
## a disc; contacts return green echoes. Every leg spends the same range budget.
signal echoed
const Front = preload("res://scripts/vfx/sonar_front.gd")
const MAX_DISTANCE := 100.0
const SPREAD := 0.12
const ECHO_GAIN := 0.55
const MIN_ENERGY := 0.04
const FRONT_DEPTH := 0.12
const TRAIL_SECONDS := 0.55
var age := 0.0
var travelled := 0.0
var segment_distance := 0.0
var energy := 1.0
var echo := false
var reflections := 0
var _front: Node3D
var _trail: Node3D
var _trail_state: Dictionary = {}
var _receipts: Dictionary = {}
var _last_body := RID()
var _since_bounce := INF
var _body_shape := CylinderShape3D.new()
var _world_shape := CylinderShape3D.new()
var _body_query := PhysicsShapeQueryParameters3D.new()
var _cover_query := PhysicsRayQueryParameters3D.new()
var _space: PhysicsDirectSpaceState3D

func _init() -> void:
	spell = SOUNDWAVE
	life = SONAR_LIFE

func _ready() -> void:
	_space = get_world_3d().direct_space_state
	_sweep = ShapeCast3D.new()
	_world_shape.radius = radius
	_world_shape.height = FRONT_DEPTH
	_sweep.shape = _world_shape
	_sweep.basis = Basis(Vector3.RIGHT, PI * 0.5)
	_sweep.margin = 0.002
	_sweep.collision_mask = 1
	_sweep.enabled = false
	add_child(_sweep)
	_body_query.shape = _body_shape
	_body_query.collision_mask = 2 | 4
	_cover_query.collision_mask = 1
	if is_instance_valid(caster):
		_sweep.add_exception(caster)
		_body_query.exclude = [caster.get_rid()]
	_front = Front.new()
	add_child(_front)
	_face()
	_update_front()

func wave_radius() -> float:
	return radius + segment_distance * SPREAD

func visible_energy() -> float:
	return energy * pow(maxf(0.0, 1.0 - travelled / MAX_DISTANCE), 1.35)

func _physics_process(delta: float) -> void:
	_flight(delta)

func _flight(delta: float) -> void:
	if spent: return
	if not replica and (not is_instance_valid(caster) or not caster.alive or caster.resting):
		finish()
		return
	var step := minf(delta, maxf(0.0, SONAR_LIFE - age))
	age += step
	life = SONAR_LIFE - age
	var remaining := step
	var speed := velocity.length()
	while remaining > 0.000001 and travelled < MAX_DISTANCE and energy >= MIN_ENERGY:
		var length := minf(minf(speed * remaining, MAX_DISTANCE - travelled), 1.0)
		var axis := velocity / speed
		var motion := axis * length
		var contact_at := Vector3.ZERO
		var start := global_position
		_world_shape.radius = radius + (segment_distance + length) * SPREAD
		_sweep.target_position = _sweep.to_local(start + motion)
		_sweep.force_shapecast_update()
		var collided := _sweep.is_colliding()
		var fraction := _sweep.get_closest_collision_safe_fraction() if collided else 1.0
		var normal := _sweep.get_collision_normal(0) if collided else Vector3.ZERO
		var body: Node3D
		if not replica:
			var contact := _body_contact(start, axis, length * fraction)
			if not contact.is_empty():
				collided = true
				fraction = float(contact.distance) / maxf(length, 0.000001)
				normal = -axis
				body = contact.body
				contact_at = contact.at
		var moved := length * fraction
		global_position += axis * moved
		travelled += moved
		segment_distance += moved
		_since_bounce += moved
		remaining -= moved / speed
		if not collided: continue
		if normal.is_zero_approx():
			finish()
			return
		if is_instance_valid(body):
			var id := body.get_instance_id()
			if not _receipts.has(id) and caster.fire_targets().has(body) and caster._is_hostile(body) and body.get("downed") != true:
				_receipts[id] = true
				Fire.wound(body, damage * energy, caster, velocity)
			_last_body = body.get_rid()
			_since_bounce = 0.0
		_remember_incident()
		if is_instance_valid(body): global_position = contact_at
		var returning := axis.bounce(normal)
		if not is_instance_valid(body): returning = (returning + normal * SPREAD * 2.0).normalized()
		velocity = returning * speed
		global_position += normal * (FRONT_DEPTH * 0.5 + SKIN)
		energy *= ECHO_GAIN
		echo = true
		reflections += 1
		segment_distance = 0.0
		_face()
		if not replica: echoed.emit()
	if travelled >= MAX_DISTANCE - 0.00001 or age >= SONAR_LIFE or energy < MIN_ENERGY:
		finish()
		return
	_update_trail(step)
	_update_front()

func _body_contact(start: Vector3, axis: Vector3, reach: float) -> Dictionary:
	# The expanding disc catches off-axis bodies as well as the central lane.
	# A separate cover ray prevents that broad-phase disc reaching through walls.
	_body_shape.radius = radius + (segment_distance + reach) * SPREAD
	_body_shape.height = maxf(FRONT_DEPTH, reach + FRONT_DEPTH)
	var up := Vector3.RIGHT if absf(axis.y) > 0.99 else Vector3.UP
	_body_query.transform = Transform3D(Basis.looking_at(axis, up) * Basis(Vector3.RIGHT, PI * 0.5), start + axis * reach * 0.5)
	var nearest := INF
	var found: Node3D
	for hit: Dictionary in _space.intersect_shape(_body_query, 128):
		var body = hit.collider
		if not body is CharacterBody3D or body.get("alive") == false: continue
		if body.get_rid() == _last_body and _since_bounce < 0.3: continue
		var aim: Vector3 = body.get_aim_position() if body.has_method("get_aim_position") else body.global_position
		var along := (aim - start).dot(axis)
		if along < -FRONT_DEPTH or along > reach + FRONT_DEPTH or along >= nearest: continue
		_cover_query.from = start
		_cover_query.to = aim
		if not _space.intersect_ray(_cover_query).is_empty(): continue
		nearest = maxf(0.0, along)
		found = body
	return {"body": found, "distance": minf(nearest, reach), "at": found.get_aim_position() if found.has_method("get_aim_position") else found.global_position} if found != null else {}

func _remember_incident() -> void:
	if is_instance_valid(_trail): _trail.queue_free()
	_trail = Front.new()
	_trail.top_level = true
	add_child(_trail)
	_trail.global_transform = global_transform
	_trail_state = {"at": global_position, "forward": -global_basis.z,
		"radius": wave_radius(), "energy": visible_energy(), "echo": echo,
		"progress": travelled / MAX_DISTANCE, "age": 0.0}
	_update_trail(0.0)

func _update_trail(delta: float) -> void:
	if not is_instance_valid(_trail): return
	_trail_state.age = float(_trail_state.age) + delta
	var fade := 1.0 - float(_trail_state.age) / TRAIL_SECONDS
	if fade <= 0.0:
		_trail.queue_free()
		_trail = null
		_trail_state = {}
		return
	_trail.set_wave(float(_trail_state.radius) * (1.0 + float(_trail_state.age) * 0.12),
		float(_trail_state.energy) * fade * fade, float(_trail_state.progress),
		bool(_trail_state.echo), age)

func _update_front() -> void:
	_front.set_wave(wave_radius(), visible_energy(), travelled / MAX_DISTANCE, echo, age)

func acoustic_state() -> Dictionary:
	var row := {"slot": slot, "at": global_position, "velocity": velocity,
		"radius": radius, "damage": damage, "travelled": travelled,
		"segment_distance": segment_distance, "energy": energy, "reflections": reflections,
		"echo": echo, "age": age, "spent": spent}
	if not _trail_state.is_empty(): row.trail = _trail_state.duplicate()
	return row

func apply_acoustic_state(row: Dictionary) -> void:
	global_position = row.get("at", global_position)
	velocity = row.get("velocity", velocity)
	radius = float(row.get("radius", radius))
	damage = float(row.get("damage", damage))
	travelled = float(row.get("travelled", 0.0))
	segment_distance = float(row.get("segment_distance", travelled))
	energy = float(row.get("energy", 1.0))
	reflections = int(row.get("reflections", 0))
	echo = bool(row.get("echo", false))
	age = float(row.get("age", 0.0))
	life = SONAR_LIFE - age
	_face()
	if is_instance_valid(_trail): _trail.queue_free()
	_trail = null
	_trail_state = row.get("trail", {}).duplicate()
	if not _trail_state.is_empty():
		_trail = Front.new()
		_trail.top_level = true
		add_child(_trail)
		_trail.global_position = _trail_state.at
		var forward: Vector3 = _trail_state.forward
		_trail.look_at(_trail.global_position + forward, Vector3.RIGHT if absf(forward.y) > 0.99 else Vector3.UP)
		_update_trail(0.0)
	_update_front()

func advance_mirror(elapsed: float) -> void:
	# Spatial steps keep a growing front conservative during late-packet replay.
	# Characters are host-only contacts; reliable echo snapshots carry them here.
	if elapsed > 0.0: _flight(elapsed)
	elif age >= SONAR_LIFE or travelled >= MAX_DISTANCE or energy < MIN_ENERGY: finish()
