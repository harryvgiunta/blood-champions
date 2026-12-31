extends RefCounted
## One instance per cast. Only the physics step queries scenery, pays hits or
## changes momentum. The bodies still own gravity, collision and replication.

const METEOR_DELAY := 1.5
const NOVA_TIME := 0.48
const RAIN_DELAY := 0.75
const VOLLEY_TIME := 0.26
const CHEST := Vector3.UP * 0.85

var _start := Vector3.INF
var _end := Vector3.INF
var _radius := 0.0
var _duration := 0.0
var _next_hit := 0.0
var _next_scan := 0.0
var _started := false
var _falling := false
var _contacts := {} # Per-body first contact (nova) or next burn time (wall).
var _captives: Array[CharacterBody3D] = []


func begin(c) -> void:
	_start = c.origin if c.pinned_origin else c.actor.global_position


func step(c, dt: float) -> bool:
	if not c.actor.authoritative:
		return true
	if not _started:
		_started = true
		_open(c)
		if not _start.is_finite():
			return true
	match c.id:
		"meteor":
			return _meteor(c)
		"fire_tornado":
			return _tornado(c)
		"fire_nova":
			return _nova(c, dt)
		"flame_wall":
			return _wall(c)
		"phoenix":
			return _phoenix(c)
		"arrow_rain":
			return _rain(c)
		"bone_prison":
			return _prison(c, dt)
	return true


func _open(c) -> void:
	var rank: int = c.bonus
	match c.id:
		"meteor", "arrow_rain", "bone_prison":
			# Start the probe just above the reticle, not a storey above a
			# head-height aim point under a walkway. Require an open lane too.
			_start = c.ground(c.target - Vector3.UP * 1.2)
			if not _start.is_finite() or not c.clear_line(c.origin, _start + CHEST):
				_start = Vector3.INF
				return
			match c.id:
				"meteor":
					_radius = 3.8 + 0.18 * rank
					c.fx("tell", _start, Vector3.UP, _radius, METEOR_DELAY)
				"arrow_rain":
					_radius = 3.5 + 0.15 * rank
					_next_hit = RAIN_DELAY
					_duration = (6 + rank) * VOLLEY_TIME
					c.fx("tell", _start, Vector3.UP, _radius, RAIN_DELAY)
				"bone_prison":
					_radius = 3.0 + 0.13 * rank
					_duration = 2.4 + 0.18 * rank
					_erupt(c)
		"fire_nova":
			if c.pinned_origin:
				var floored: Vector3 = c.ground(_start)
				if floored.is_finite():
					_start = floored
			_radius = 5.0 + 0.25 * rank
			c.fx("ring", _start, Vector3.UP, _radius, NOVA_TIME)
		"fire_tornado", "flame_wall":
			_start = c.ground(_start - Vector3.UP * 1.2)
			if not _start.is_finite():
				return
			var reach: float = maxf(0.0, (c.target - _start).dot(c.forward))
			if c.id == "fire_tornado":
				_radius = 3.0
				_duration = 3.2 + 0.16 * rank
				_end = _trace_floor(c, _start, c.forward, minf(reach, 2.2 * _duration))
				c.fx("storm", _start, _end, _radius, _duration)
			else:
				var across: Vector3 = c.forward.cross(Vector3.UP)
				var pivot := _trace_floor(c, _start, c.forward, minf(reach, 5.0))
				var span := 3.8 + 0.25 * rank
				_start = _trace_floor(c, pivot, -across, span)
				_end = _trace_floor(c, pivot, across, span)
				_duration = 3.6 + 0.2 * rank
				c.fx("wall", _start, _end, 2.2, _duration)
		"phoenix":
			_radius = 3.1 + 0.16 * rank
			_launch(c)


## Clip a line to continuous, visible floor before sending its endpoints to FX.
func _trace_floor(c, at: Vector3, direction: Vector3, distance: float) -> Vector3:
	var last := at
	for i in ceili(distance / 0.6):
		var sample := at + direction * minf(distance, (i + 1) * 0.6)
		sample.y = last.y
		var foot: Vector3 = c.ground(sample - Vector3.UP * 0.8)
		if not foot.is_finite() or absf(foot.y - last.y) > 0.65 \
				or not c.clear_line(at + CHEST, foot + CHEST):
			break
		last = foot
	return last


func _meteor(c) -> bool:
	if not _falling and c.elapsed >= METEOR_DELAY - 0.5:
		_falling = true
		# Start beneath low ceilings rather than showing a rock through a roof.
		var height := 12.0
		while height > 1.5 and not c.clear_line(_start + CHEST, _start + Vector3.UP * height):
			height *= 0.5
		c.fx("bolt", _start + Vector3.UP * height, _start, _radius * 0.23, maxf(0.01, METEOR_DELAY - c.elapsed))
	if c.elapsed < METEOR_DELAY:
		return false
	c.fx("impact", _start, Vector3.UP, _radius, 0.45)
	c.fx("ring", _start, Vector3.UP, _radius, 0.32)
	c.blast(_start + CHEST, _radius, c.weapon_damage * (1.75 + 0.13 * c.bonus), "fire")
	return true


func _rain(c) -> bool:
	if c.elapsed < _next_hit:
		return false
	if not _falling:
		_falling = true
		c.fx("storm", _start, _start, _radius, _duration)
	# Reacquire each volley: leaving the mark evades the remaining arrows.
	var source := _start + CHEST
	for unit in c.enemies(source, _radius + 1.5):
		var point: Vector3 = c.center(unit)
		var delta := point - source
		if Vector2(delta.x, delta.z).length_squared() > _radius * _radius or absf(delta.y) > 3.5:
			continue
		if c.clear_line(source, point) and c.clear_line(point + Vector3.UP * 1.8, point):
			c.hit(unit, c.weapon_damage * 0.20)
	_next_hit += VOLLEY_TIME
	return _next_hit >= RAIN_DELAY + _duration - 0.001


func _wall(c) -> bool:
	if c.elapsed >= _duration:
		return true
	if c.elapsed < _next_scan:
		return false
	_next_scan = c.elapsed + 0.075
	var mid := (_start + _end) * 0.5 + CHEST
	var axis := _end - _start
	axis.y = 0.0
	var length_sq := maxf(0.001, axis.length_squared())
	for unit in c.enemies(mid, axis.length() * 0.5 + 2.0):
		var key: int = unit.get_instance_id()
		if c.elapsed < _contacts.get(key, 0.0):
			continue
		var point: Vector3 = c.center(unit)
		var along := clampf(axis.dot(point - _start) / length_sq, 0.0, 1.0)
		var nearest := _start.lerp(_end, along) + CHEST
		var offset := point - nearest
		if absf(offset.y) <= 1.5 and Vector2(offset.x, offset.z).length_squared() <= 0.8 * 0.8 \
				and c.clear_line(nearest, point):
			_contacts[key] = c.elapsed + 0.45
			c.hit(unit, c.weapon_damage * 0.30, "fire")
	return false


func _movable(unit) -> bool:
	return is_instance_valid(unit) and unit is CharacterBody3D and unit.is_inside_tree() \
		and not unit.is_queued_for_deletion() and unit.get("alive") == true \
		and unit.get("replica") != true and unit.get("authoritative") != false


func _nova(c, dt: float) -> bool:
	var outer := _radius * minf(1.0, c.elapsed / NOVA_TIME)
	var inner := maxf(0.0, _radius * (c.elapsed - dt) / NOVA_TIME - 0.55)
	var source := _start + CHEST
	for unit in c.enemies(source, outer + 2.0):
		var key: int = unit.get_instance_id()
		if _contacts.has(key):
			continue
		var point: Vector3 = c.center(unit)
		var away := point - source
		if absf(away.y) > 2.0:
			continue
		away.y = 0.0
		var distance := away.length()
		if distance < inner or distance > outer or not c.clear_line(source, point):
			continue
		_contacts[key] = true
		if c.hit(unit, c.weapon_damage * 0.68, "fire") <= 0.0 or not _movable(unit):
			continue
		# Keep vertical and tangential velocity. Overlapping rings must not
		# compound an already-fast shove into a launch across the arena.
		var outward: Vector3 = away / distance if distance > 0.001 else c.forward
		var speed: float = 8.0 + c.bonus * 0.4
		var body := unit as CharacterBody3D
		body.velocity += outward * maxf(0.0, speed - body.velocity.dot(outward))
	return c.elapsed >= NOVA_TIME


func _tornado(c) -> bool:
	if c.elapsed >= _duration:
		return true
	if c.elapsed < _next_scan:
		return false
	_next_scan += 0.08
	var burn: bool = c.elapsed >= _next_hit
	if burn:
		_next_hit += 0.4
	var source := _start.lerp(_end, c.elapsed / _duration) + CHEST
	for unit in c.enemies(source, _radius + 1.5):
		var point: Vector3 = c.center(unit)
		var pull := source - point
		pull.y = 0.0
		if pull.length_squared() > _radius * _radius or not c.clear_line(source, point):
			continue
		if burn:
			c.hit(unit, c.weapon_damage * 0.20, "fire")
		if not _movable(unit) or unit.get("elite") == true or unit.get("boss") == true \
				or unit.get("matriarch") == true:
			continue
		var profile = unit.get("profile")
		if profile is Dictionary and (profile.get("radius", 0.0) > 0.5 or profile.get("height", 0.0) > 2.2):
			continue
		# Pull hard at the rim, easing into the moving core instead of
		# slinging a body past it. AI and physics still solve every stride.
		var inward := (pull * 4.0).limit_length(4.8 + 0.35 * c.bonus)
		var body := unit as CharacterBody3D
		body.velocity.x = inward.x
		body.velocity.z = inward.z
	return false


func _erupt(c) -> void:
	c.fx("storm", _start, _start, _radius, _duration)
	var source := _start + CHEST
	for unit in c.enemies(source, _radius + 1.0):
		var point: Vector3 = c.center(unit)
		var offset := point - source
		if absf(offset.y) > 1.7 or Vector2(offset.x, offset.z).length_squared() > _radius * _radius:
			continue
		if c.clear_line(source, point) and c.hit(unit, c.weapon_damage * 0.52) > 0.0 and _movable(unit):
			_captives.append(unit)


func _prison(c, dt: float) -> bool:
	if c.elapsed >= _duration:
		return true
	# Only the enemies caught by the eruption collide with the inside edge.
	# Never install a world blocker (it would also snag allies and projectiles).
	for i in range(_captives.size() - 1, -1, -1):
		if not _movable(_captives[i]):
			_captives.remove_at(i)
			continue
		var body := _captives[i]
		var point: Vector3 = c.center(body)
		var radial := point - _start
		radial.y = 0.0
		var distance := radial.length()
		if distance > _radius + 0.8 or absf(point.y - _start.y) > 3.0:
			_captives.remove_at(i) # A blink or a flight over the bones escapes.
			continue
		var gap := _radius - 0.22 - distance
		if gap > body.velocity.length() * dt or distance < 0.001:
			continue
		if not c.clear_line(_start + CHEST, point):
			_captives.remove_at(i)
			continue
		var normal := radial / distance
		var outward := body.velocity.dot(normal)
		body.velocity -= normal * maxf(0.0, outward - maxf(0.0, gap) / maxf(dt, 0.001))
		if gap < 0.0:
			# Committed lunges can replace velocity. Sweep only their overflow
			# back inward; do not warp or cancel the tangential part of a stride.
			body.move_and_collide(normal * maxf(gap, -16.0 * dt))
	return false


func _launch(c) -> void:
	var actor = c.actor
	# Echo casts add another explosion and shower to the same flight, not
	# another vertical impulse. Preserve spent air jumps and lateral control.
	if c.copy_index == 0 and actor.skill_effects.root_left <= 0.0 and not actor.roll.active and not actor.air.strike_flight \
			and actor.combat.stagger_time <= 0.0 and actor.crouch.prepare_jump():
		if actor.slide.active:
			actor.slide.reset()
			actor.rig.set_slide(-1.0, Vector3.FORWARD)
		actor.combat.stop_for_airborne()
		actor.jump_requested = false
		actor.air.grounded = false
		actor.velocity.y = maxf(actor.velocity.y, 9.5 + 0.25 * c.bonus)
	c.fx("impact", _start, c.forward, _radius, 0.42)
	c.fx("ring", _start, c.forward, _radius, 0.28)
	c.blast(_start + CHEST, _radius, c.weapon_damage * 0.75, "fire")


func _phoenix(c) -> bool:
	var actor = c.actor
	if c.elapsed >= 2.5 or actor.air.grounded:
		return true
	if actor.velocity.y >= 0.0 or c.elapsed < _next_hit:
		return false
	_next_hit = c.elapsed + 0.15
	var foot: Vector3 = c.ground(actor.global_position - Vector3.UP * 1.2)
	if foot.is_finite() and c.clear_line(actor.global_position + CHEST, foot + CHEST):
		c.fx("storm", foot, c.forward, _radius, 0.2)
		c.blast(foot + CHEST, _radius, c.weapon_damage * 0.24, "fire")
	return false
