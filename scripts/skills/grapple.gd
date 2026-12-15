extends RefCounted
## One rope per caster. The cast owns flight and chain presentation; only the
## movement clock reels the rope in. Never reposition the body here: even a
## released launch goes through the host's usual capsule move_and_slide.
const Air = preload("res://scripts/warband/air_jump_state.gd")
const REEL_SPEED := 22.0
const SWING_SPEED := 9.0
const REEL_SECONDS := 2.25
const HOLD_SECONDS := 3.0
const CARRY_SECONDS := 0.32

enum Phase { IDLE, FLYING, PULL, HOLD, CARRY }

var serial := 0
var active: bool:
	get: return _phase != Phase.IDLE
var attached: bool:
	get: return _phase == Phase.PULL or _phase == Phase.HOLD
var anchor: Vector3
var _phase := Phase.IDLE
var _secondary: bool
var _held: bool
var _cast
var _target: Node3D
var _local_anchor: Vector3
var _normal: Vector3
var _offset: Vector3
var _momentum: Vector3
var _left: float


func launch(secondary: bool) -> void:
	clear()
	serial += 1
	_secondary = secondary
	_held = true
	_phase = Phase.FLYING


func release(secondary: bool) -> void:
	# A tap before impact still gets its shot and the first pull impulse.
	if secondary == _secondary:
		_held = false


func clear() -> void:
	_phase = Phase.IDLE
	_cast = null
	_target = null


func claim(c) -> void:
	if c.copy_index != 0 or c.grapple_serial != serial or _phase != Phase.FLYING or _cast != null:
		return
	_cast = c
	c.tree_exiting.connect(_retire.bind(serial), CONNECT_ONE_SHOT)


func owns(c) -> bool:
	return _cast == c


func _retire(ticket: int) -> void:
	# A replaced cast can leave the tree after the next one has landed.
	if ticket == serial and _cast != null:
		clear()


func latch(c, at: Vector3, offset: Vector3, target: Node3D, normal := Vector3.ZERO) -> void:
	if not owns(c): return
	_phase = Phase.PULL
	_left = REEL_SECONDS
	_offset = offset
	anchor = at
	_normal = normal
	_target = target
	if is_instance_valid(target):
		_local_anchor = target.to_local(at)
	var line: Vector3 = (c.actor.global_position + offset).direction_to(at)
	if line.is_zero_approx(): line = c.direction
	# Keep sideways speed instead of replacing a running jump with a rail.
	var velocity: Vector3 = c.actor.velocity
	_momentum = line * REEL_SPEED + velocity.slide(line).limit_length(SWING_SPEED)


func advance(actor, dt: float) -> Variant:
	if not attached and _phase != Phase.CARRY: return null
	_left -= dt
	if _left <= 0.0:
		clear()
		return null
	if _phase == Phase.CARRY:
		_momentum.y -= Air.GRAVITY * dt
		return _momentum

	var scenery := not _normal.is_zero_approx()
	if is_instance_valid(_target) and _target.is_inside_tree() and not _target.is_queued_for_deletion():
		if scenery or _cast.can_hit(_target):
			anchor = _target.to_global(_local_anchor)
		else:
			_target = null # A killing hit still reels to the point of impact.
	elif not is_same(_target, null):
		_target = null
		if scenery:
			clear()
			return null
	var chest: Vector3 = actor.global_position + _offset
	# The caster or victim can move around cover after the shot. Trace to
	# just outside the attachment face, not into the wall that owns it.
	if not _cast.clear_line(chest, anchor + _normal * 0.04):
		clear()
		return null
	# Offset along the surface normal, not the rope: at an oblique angle
	# the capsule would otherwise hit the wall before reaching the hang.
	var delta := anchor - chest
	if scenery:
		delta += _normal * (0.36 + 0.6 * absf(_normal.y) + (_offset.y - 0.9) * _normal.y)
		# A low wall attachment can be below chest height even when the
		# standing capsule has reached it. Don't reel into the floor.
		if actor.is_on_floor() and absf(_normal.y) < 0.1:
			delta.y = maxf(0.0, delta.y)
	var distance := delta.length()
	var stop := 0.06 if scenery else 1.15
	if _phase == Phase.PULL and distance <= stop + 0.02:
		if scenery:
			_phase = Phase.HOLD
			_left = HOLD_SECONDS
		elif _held:
			# Brake on the near side. Passing the last 22 m/s pull back to the
			# walk solver would carry the caster straight through the victim.
			clear()
			return Vector3.ZERO
	if not _held:
		if _phase == Phase.HOLD:
			# A stationary hang stores the approach. Redirect inward speed
			# off the surface and keep the tangent for a wall jump or swing.
			_momentum = _momentum.slide(_normal).limit_length(SWING_SPEED) \
				+ _normal * 6.0 + Vector3.UP.slide(_normal) * Air.TAKEOFF
		_phase = Phase.CARRY
		_left = CARRY_SECONDS
		_cast = null
		_target = null
		return _momentum
	if _phase == Phase.HOLD:
		if distance <= stop + 0.02: return Vector3.ZERO
		# Follow a moving attachment without renewing the hang timer.
		return (delta / maxf(dt, 0.0001)).limit_length(REEL_SPEED)
	var line := delta / distance
	var tangent := _momentum.slide(line).limit_length(SWING_SPEED)
	var gap := distance - stop
	_momentum = line * REEL_SPEED + tangent * minf(1.0, gap * 0.5)
	return _momentum.limit_length(gap / maxf(dt, 0.0001))
