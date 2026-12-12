extends "res://scripts/devil_mob.gd"
## Ground escort of the central seal. Perception, pursuit, ordinary bites,
## defences and replica poses all belong to the shared hostile controller.
const Art := preload("res://scripts/sanctuary_mob_visual.gd")
const Magma := preload("res://scripts/roguelite/magma_mark.gd")
const Fx := preload("res://scripts/vfx/mesh_vfx.gd")
const RAM := "brimstone_ram"
const LEAP_SECONDS := 1.05
const POOL_RADIUS := 1.18
const POOL_SECONDS := 3.0
const BURN_INTERVAL := 0.55
const RUSH_SPEED := 15.0
const GROUND_PROFILES := {
	RAM: {
		"display": "Brimstone Ram", "kind": 101,
		"health": 132.0, "damage": 21.0, "reach": 19.0,
		"walk_speed": 1.65, "run_speed": 3.0, "orbit": 8.0,
		"sight": 34.0, "gold": 16, "radius": 0.68, "height": 1.65, "aim": 1.0,
		"windup": 0.95, "lunge": RUSH_SPEED, "recover": 1.05, "cooldown": 3.8, "turn": 7.0,
		"behaviour": "charger", "blood": 1.25,
	},
	"magma_salamander": {
		"display": "Magma Salamander", "kind": 102,
		"health": 27.0, "damage": 6.0, "reach": 1.42,
		"walk_speed": 1.4, "run_speed": 3.6, "orbit": 2.4,
		"sight": 30.0, "gold": 5, "radius": 0.34, "height": 0.70, "aim": 0.35,
		"windup": 0.31, "strike": 0.15, "recover": 0.51,
		"cooldown": 1.18, "lunge": 5.8, "turn": 13.0,
		"behaviour": "crawler", "strafe": 1.6, "blood": 0.55,
	},
}

var _rush_left := 0.0
var _hit := {}
var _vent := Vector3.ZERO
var _pool_at := Vector3.INF
var _pool_clock := 0.0
var _next_burn := 0.0

func _init() -> void:
	mob_id = RAM

func _profiles() -> Dictionary:
	return GROUND_PROFILES

func _group_name() -> String:
	return "sanctuary_mobs"

func _visual_script():
	return Art

func voice_id() -> String:
	return "beast" if mob_id == RAM else "spawn"

func _ready() -> void:
	super()
	if mob_id == RAM:
		_attack_cooldown = _rng.randf_range(0.8, 2.4)

func take_damage(amount: float, source_id: int, headshot := false) -> void:
	if not replica: super(amount, source_id, headshot)

func _wave_weapon_in_range(distance: float) -> bool:
	if mob_id != RAM: return super(distance)
	return distance <= float(profile.reach)

func _circle(delta: float, distance: float, direction: Vector3) -> void:
	if mob_id != RAM:
		super(delta, distance, direction)
		return
	_face_intent = direction
	if _attack_cooldown > 0.0 or not is_on_floor():
		# Get the horns out of melee for the next pass.
		_move_intent = _steer(-direction if distance < 6.0 else Vector3(-direction.z, 0, direction.x) * _strafe_dir)
		_move_speed = profile.walk_speed
		return
	# A centre ray would promise a lane the ram's shoulders can't fit. Lift
	# the sweep just off the flat deck, and clip it against the actual ward.
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _collision.shape
	query.transform = _collision.global_transform
	query.transform.origin.y += 0.06
	query.collision_mask = 1
	query.motion = direction * clampf(distance + 5.0, 9.0, 24.0)
	var fraction := get_world_3d().direct_space_state.cast_motion(query)[0]
	_rush_left = query.motion.length() * fraction
	if _rush_left < distance - float(profile.radius) - 0.4 or _rush_left < 0.2:
		_move_intent = _steer(direction, _target.global_position)
		_move_speed = profile.run_speed
		return
	_enter("WINDUP")
	rotation.y = atan2(-_strike_direction.x, -_strike_direction.z)
	velocity = Vector3.ZERO
	_hit.clear()
	_mark({"spell": Magma.WAKE, "at": global_position, "forward": _strike_direction,
		"length": _rush_left + float(profile.radius), "radius": _half_lane(), "life": profile.windup})

func _half_lane() -> float:
	return float(profile.radius) + 0.46

func _advance_strike(delta: float) -> void:
	if mob_id != RAM:
		super(delta)
	elif state == "STRIKE":
		_state_time += delta # Distance, not the shared melee timer, ends this pass.
	else:
		super(delta)
		if state == "STRIKE": _struck = true # Never also book the shared proximity hit.

func _drive(delta: float) -> void:
	if mob_id != RAM or state != "STRIKE":
		super(delta)
		return
	var start := global_position
	var step := minf(_rush_left, float(profile.lunge) * delta * _motion_rate)
	# Pass through the party, never slide along a wall into a different lane.
	collision_mask = 1
	var wall := move_and_collide(_strike_direction * step)
	collision_mask = 1 | 4
	_achieved_motion = (global_position - start) / delta
	_rush_left -= step
	var reach := start.distance_to(global_position) + float(profile.radius)
	for victim in targets:
		if not _is_hostile(victim) or _hit.has(victim): continue
		var offset := victim.global_position - start
		var along := offset.dot(_strike_direction)
		if absf(offset.y) > 1.6 or along < 0.0 or along > reach: continue
		if absf(offset.cross(_strike_direction).y) > _half_lane(): continue
		if DemonFireScript.cover_clips(self, get_aim_position(), victim.global_position + Vector3.UP): continue
		_hit[victim] = true
		attacked.emit(self, _strike_damage(), victim)
		if state != "STRIKE" or not alive: return # Parried or killed during contact.
	if wall != null or _rush_left <= 0.001:
		_end_mark()
		_enter("RECOVER")
		_attack_cooldown = _cooldown_seconds()
		velocity = Vector3.ZERO

func _cancel_cast() -> void:
	if mob_id == RAM and is_instance_valid(_hazard):
		_end_mark()
		if alive: _enter("RECOVER")
	super()

# The world already owns a valid touchdown. Only this birth traverses the
# non-walkable sea and the ward; the player and the rest of the swarm cannot.
func erupt_from(vent: Vector3, delay: float) -> void:
	_vent = vent
	_enter("ERUPT")
	_state_time = -delay
	global_position = vent
	_body.hide()
	collision_layer = 0
	rotation.y = atan2(vent.x - home.x, vent.z - home.z)

func _advance_presentation() -> void:
	if state == "ERUPT":
		if replica and collision_layer != 0: collision_layer = 0
		if _state_time < 0.0:
			_body.hide()
			return
		if not _body.visible and _state_time < 0.24:
			Fx.impact(get_parent(), global_position, Color("ff690e"), 1.45)
	elif replica and alive and collision_layer == 0:
		collision_layer = 2
	if not _body.visible: _body.show()
	super()

func _physics_process(delta: float) -> void:
	if not alive or replica or resting or dormant or is_queued_for_deletion():
		super(delta)
		return
	if state == "ERUPT":
		# Pairs break the surface as the party crosses the causeway. The
		# timeout also brings out the far bank if the party holds the entry.
		if _state_time < 0.0 and _nearest_ranger() > 22.0:
			_state_time += delta * 0.38
		else:
			_state_time += delta
		if _state_time < 0.0: return
		var progress := minf(1.0, _state_time / LEAP_SECONDS)
		var before := global_position
		global_position = _vent.lerp(home, progress) + Vector3.UP * (15.0 * progress * (1.0 - progress))
		_achieved_motion = (global_position - before) / delta
		_advance_presentation()
		if progress < 1.0: return
		collision_layer = 2
		_enter("CIRCLE")
		_leave_pool()
		return
	if mob_id != RAM: _step_pool(delta)
	super(delta)

func _leave_pool() -> void:
	var query := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 0.25,
		global_position - Vector3.UP, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or hit.normal.y < 0.8: return
	_pool_at = hit.position
	_pool_clock = 0.0
	_next_burn = BURN_INTERVAL
	_mark({"spell": Magma.POOL, "at": _pool_at, "radius": POOL_RADIUS, "life": POOL_SECONDS})

func _step_pool(delta: float) -> void:
	if _pool_clock < POOL_SECONDS and _pool_at.is_finite():
		_pool_clock += delta
		if _pool_clock >= POOL_SECONDS:
			_end_mark()
		elif _pool_clock >= _next_burn:
			_next_burn = _pool_clock + BURN_INTERVAL
			for victim in targets:
				if not _is_hostile(victim): continue
				var gap := victim.global_position - _pool_at
				if absf(gap.y) > 0.65 or Vector2(gap.x, gap.z).length_squared() > POOL_RADIUS * POOL_RADIUS: continue
				if DemonFireScript.cover_clips(self, _pool_at + Vector3.UP * 0.15, victim.global_position + Vector3.UP): continue
				DemonFireScript.wound(victim, _strike_damage() * 0.5, self)
				if not alive: return
	elif is_on_floor() and global_position.distance_squared_to(_pool_at) > 3.2 * 3.2:
		_leave_pool()

func _mark(event: Dictionary) -> void:
	_fire_serial += 1
	event["cast"] = _fire_serial
	event["cue"] = "release"
	_hazard = Magma.draw(self, event)
	fire_stage.emit(event)

func _end_mark() -> void:
	Fx.retire(_hazard)
	_hazard = null
	fire_stage.emit({"cast": _fire_serial, "spell": Magma.WAKE if mob_id == RAM else Magma.POOL, "cue": "end"})
