extends RefCounted
## One host-side instance per cast (including echoes). Ground attacks leave
## their source behind; the two sword skills read the live body throughout.

const FISSURE_SPEED := 24.0
const FISSURE_SEGMENT := 1.6
const WAVE_COUNT := 3
const WAVE_GAP := 0.34
const WAVE_TIME := 0.72
const WAVE_EDGE := 0.24
const CUT_GAP := 0.32
const CUT_TRAVEL := 0.18
const CUT_DOT := 0.21644 # 155 degree arc
const SPIN_TIME := 0.20
const WAIST := Vector3.UP * 0.95

var _floor := Vector3.INF
var _line_start := Vector3.INF
var _travelled := 0.0
var _beat := -1
var _heading := Vector3.FORWARD
var _next_contact := 0.0
var _last_front := 0.0
var _struck: Dictionary = {}


func begin(c) -> void:
	if not c.actor.authoritative:
		return
	_heading = c.forward
	if c.id == "earthsplitter" or c.id == "earthquake":
		var feet: Vector3 = c.actor.global_position
		_floor = c.ground(feet - Vector3.UP * 1.2)
		if not _floor.is_finite() or not c.clear_line(feet + WAIST, _floor + Vector3.UP * 0.2):
			_floor = Vector3.INF
			return
		_line_start = _floor
		c.fx("impact", _floor, Vector3.UP, 1.25, 0.32)


func step(c, dt: float) -> bool:
	if not c.actor.authoritative:
		return true
	match c.id:
		"earthsplitter":
			return _split(c)
		"earthquake":
			return _quake(c)
		"blade_dance":
			return _dance(c, dt)
		"bladestorm":
			return _spin(c)
	return true


# Walk the surface in short spans. A ray between the endpoints alone would
# bridge a ravine, while a floor sample alone would step through a thin wall.
func _surface(c, start: Vector3, end: Vector3) -> Vector3:
	var delta := end - start
	delta.y = 0.0
	var steps := maxi(1, ceili(delta.length() / 0.7))
	var stride := delta / float(steps)
	var rise := 0.14 + stride.length() * 0.8
	var at := start
	for i in steps:
		var next: Vector3 = c.ground(at + stride - Vector3.UP * 0.75)
		if not next.is_finite() or absf(next.y - at.y) > rise:
			return Vector3.INF
		var lift := Vector3.UP * 0.28
		if not c.clear_line(at + lift, next + lift):
			return Vector3.INF
		at = next
	return at


func _on_wave(c, start: Vector3, unit: Node3D) -> bool:
	if unit.is_in_group("flying_mobs"):
		return false
	var floor_at := _surface(c, start, unit.global_position)
	return floor_at.is_finite() and absf(unit.global_position.y - floor_at.y) <= 0.42


func _split(c) -> bool:
	if not _floor.is_finite():
		return true
	var length: float = 14.0 + c.bonus
	var width: float = 0.95 + 0.05 * c.bonus
	var goal := minf(length, c.elapsed * FISSURE_SPEED)
	if goal < length and goal - _travelled < 0.35:
		return false
	# Sweep every bit of the lane, including the partial step at an obstacle.
	while _travelled < goal:
		var distance := minf(goal - _travelled, 0.6)
		var next := _surface(c, _floor, _floor + _heading * distance)
		if not next.is_finite():
			_finish_line(c, width)
			return true
		var middle := _floor.lerp(next, 0.5)
		for unit in c.enemies(middle + WAIST, width + 1.6):
			var key: int = unit.get_instance_id()
			if _struck.has(key):
				continue
			var offset: Vector3 = unit.global_position - _floor
			offset.y = 0.0
			var along := offset.dot(_heading)
			if along < -0.24 or along > distance + 0.24:
				continue
			if (offset - _heading * along).length_squared() > width * width:
				continue
			if _on_wave(c, middle, unit):
				_struck[key] = true
				c.hit(unit, c.weapon_damage * 1.25)
		_floor = next
		_travelled += distance
		if _line_start.distance_squared_to(_floor) >= FISSURE_SEGMENT * FISSURE_SEGMENT:
			c.fx("line", _line_start, _floor, width, 0.40)
			_line_start = _floor
	if _travelled < length:
		return false
	_finish_line(c, width)
	return true


func _finish_line(c, width: float) -> void:
	if not _line_start.is_equal_approx(_floor):
		c.fx("line", _line_start, _floor, width, 0.40)
	c.fx("impact", _floor, Vector3.UP, width, 0.28)


func _quake(c) -> bool:
	if not _floor.is_finite():
		return true
	var radius: float = 6.0 + 0.45 * c.bonus
	var finished: bool = c.elapsed >= WAVE_TIME + WAVE_GAP * (WAVE_COUNT - 1)
	var newest := mini(WAVE_COUNT - 1, floori(c.elapsed / WAVE_GAP))
	if newest == _beat and not finished and c.elapsed - _last_front < 0.03:
		return false
	var power: float = c.weapon_damage * 0.48 * (1.0 + 0.03 * c.bonus)
	var bodies: Array = c.enemies(_floor + WAIST, radius + 2.0)
	for wave: int in newest + 1:
		var age: float = c.elapsed - wave * WAVE_GAP
		var previous := _last_front - wave * WAVE_GAP
		if previous >= WAVE_TIME:
			continue
		if _beat < wave:
			_beat = wave
			c.fx("ring", _floor, Vector3.UP, radius, WAVE_TIME)
		var inner := maxf(0.0, radius * previous / WAVE_TIME - WAVE_EDGE)
		var outer := minf(radius, radius * age / WAVE_TIME + WAVE_EDGE)
		# Waves overlap in time. One bit per front, not one hit per cast or
		# one per tick spent touching the ring.
		var bit := 1 << wave
		for unit in bodies:
			if not is_instance_valid(unit) or unit.is_queued_for_deletion():
				continue
			var key: int = unit.get_instance_id()
			var mask: int = _struck.get(key, 0)
			if mask & bit:
				continue
			var delta: Vector3 = unit.global_position - _floor
			delta.y = 0.0
			var d2 := delta.length_squared()
			if d2 < inner * inner or d2 > outer * outer:
				continue
			if _on_wave(c, _floor, unit):
				_struck[key] = mask | bit
				c.hit(unit, power)
	_last_front = c.elapsed
	return finished


# Combat's aim is the validated crosshair on both the host and a guest's
# authoritative body. Commit once per cut, never steer a lunge halfway through.
func _dance(c, dt: float) -> bool:
	var reach: float = 2.65 + 0.10 * c.bonus
	for cut in 3:
		var age: float = c.elapsed - cut * CUT_GAP
		if age < 0.0 or age - dt >= CUT_TRAVEL:
			continue
		var finisher := cut == 2
		var fresh := cut != _beat
		if fresh:
			_beat = cut
			_struck.clear()
			if cut > 0:
				var aim: Vector3 = c.actor.combat.aim_point - c.actor.global_position
				aim.y = 0.0
				if aim.is_finite() and aim.length_squared() > 0.01:
					_heading = aim.normalized()
			c.fx("slash", c.actor.global_position + WAIST, _heading, reach, 0.29 if finisher else 0.23)
		var power: float = c.weapon_damage * (0.75 * (1.0 + 0.06 * c.bonus) if finisher else 0.50)
		if fresh:
			_sweep(c, reach, power, true)
			_next_contact = c.elapsed + 0.045
		# Echoes repeat the cuts, not the displacement. Integrating the same
		# eased distance over each tick keeps the stride independent of FPS.
		if c.copy_index == 0:
			var part := smoothstep(0.0, CUT_TRAVEL, age) - smoothstep(0.0, CUT_TRAVEL, age - dt)
			_advance(c, part * (1.6 if finisher else 1.2))
		if age >= CUT_TRAVEL or c.elapsed >= _next_contact:
			_sweep(c, reach, power, true)
			_next_contact = c.elapsed + 0.045
	return c.elapsed >= 2.0 * CUT_GAP + CUT_TRAVEL


# Keep the body's regular movement/air solver in charge. This is an extra
# capsule sweep, never a teleport, second move_and_slide or velocity override.
func _advance(c, distance: float) -> void:
	var actor = c.actor
	if not actor.is_on_floor() or actor.skill_effects.root_left > 0.0 or actor.roll.active or actor.slide.active \
			or actor.combat.stagger_time > 0.0 or actor.downed or not actor.alive:
		return
	while distance > 0.0001:
		var stride := minf(0.20, distance)
		var motion := _heading * stride
		var destination: Vector3 = actor.position + motion
		if absf(destination.x) > actor.bounds or absf(destination.z) > actor.bounds:
			return
		var floor_at: Vector3 = c.ground(actor.global_position + motion - Vector3.UP * 1.2)
		if not floor_at.is_finite() or absf(floor_at.y - actor.global_position.y) > 0.30:
			return
		motion.y = maxf(0.0, floor_at.y - actor.global_position.y)
		if actor.move_and_collide(motion) != null:
			return
		distance -= stride


func _spin(c) -> bool:
	var count: int = 10 + c.bonus
	var reach: float = 2.8 + c.bonus * 0.06
	var current := mini(count - 1, floori(c.elapsed / SPIN_TIME))
	while _beat < current:
		_beat += 1
		_struck.clear()
		var facing := _heading.rotated(Vector3.UP, _beat * 0.55)
		if not c.triggered:
			c.fx("slash", c.actor.global_position + WAIST, facing, reach, 0.24)
		_sweep(c, reach, c.weapon_damage * 0.20, false)
		_next_contact = c.elapsed + 0.05
	# Pick up new contacts as the player runs through the pack, not just
	# those present at the start of each revolution.
	if c.elapsed >= _next_contact:
		_sweep(c, reach, c.weapon_damage * 0.20, false)
		_next_contact = c.elapsed + 0.05
	return c.elapsed >= count * SPIN_TIME


func _sweep(c, reach: float, power: float, directional: bool) -> void:
	var at: Vector3 = c.actor.global_position + WAIST
	for unit in c.enemies(at, reach):
		var key: int = unit.get_instance_id()
		if _struck.has(key):
			continue
		var center: Vector3 = c.center(unit)
		var offset := center - at
		if absf(offset.y) > 1.55:
			continue
		offset.y = 0.0
		if directional and offset.dot(_heading) < CUT_DOT * offset.length():
			continue
		if c.clear_line(at, center):
			_struck[key] = true
			c.hit(unit, power)
