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
const BOSS_SHOCKWAVE_MAX_RADIUS := 15.5
const BOSS_SHOCKWAVE_DURATION := 1.15
const BOSS_SHOCKWAVE_BAND := 1.65
const BOSS_SHOCKWAVE_JUMP_CLEAR := 1.05
const BOSS_SHOCKWAVE_WINDUP := 0.85
const BOSS_SHOCKWAVE_CD := 5.8
const BOSS_ERUPTION_RADIUS := 2.35
const BOSS_ERUPTION_DELAY := 0.95
const BOSS_ERUPTION_STAGGER := 0.10
const BOSS_ERUPTION_POOL_LIFE := 3.4
const BOSS_ERUPTION_CD := 6.6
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
var boss := false
var elite := false
var _shockwave_cd := 2.4
var _eruption_cd := 4.2
var _cast_kind := ""
var _cast_fired := false
var _cast_windup := 0.85
var _cast_duration := 1.45
var _last_boss_move := ""
var _active_waves: Array[Dictionary] = []
var _active_eruptions: Array[Dictionary] = []
var _pending_echo_waves: Array[Dictionary] = []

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


func apply_rank(is_boss: bool) -> void:
	elite = true
	if is_boss:
		boss = true
	await super(is_boss)


func _is_ram_caster() -> bool:
	return mob_id == RAM and (boss or elite)

func take_damage(amount: float, source_id: int, headshot := false) -> void:
	if not replica: super(amount, source_id, headshot)

func _wave_weapon_in_range(distance: float) -> bool:
	if mob_id != RAM: return super(distance)
	return distance <= float(profile.reach)

func _circle(delta: float, distance: float, direction: Vector3) -> void:
	if mob_id != RAM:
		super(delta, distance, direction)
		return
	if _is_ram_caster():
		_shockwave_cd = maxf(0.0, _shockwave_cd - delta)
		_eruption_cd = maxf(0.0, _eruption_cd - delta)
	_face_intent = direction
	if _attack_cooldown > 0.0 or not is_on_floor():
		# Get the horns out of melee for the next pass.
		_move_intent = _steer(-direction if distance < 6.0 else Vector3(-direction.z, 0, direction.x) * _strafe_dir)
		_move_speed = profile.walk_speed
		return
	if _is_ram_caster():
		var enraged := boss and health <= max_health * 0.55
		# Spell 1: Caldera Shockwave Ring — punishes sidestepping & close-mid kiting; must jump/roll/fly over!
		if _shockwave_cd <= 0.0 and distance <= 14.0 and (_last_boss_move != "shockwave" or _eruption_cd > 0.0):
			_begin_shockwave_cast(enraged)
			return
		# Spell 2: Brimstone Fissure Barrage — predictive + left/right flanking lava meteors & pillars!
		if _eruption_cd <= 0.0 and distance >= 4.2 and distance <= 26.5 and _last_boss_move != "eruption":
			_begin_eruption_cast(direction, enraged)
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
		if _is_ram_caster() and _eruption_cd <= 0.0 and distance <= 26.5:
			_begin_eruption_cast(direction, boss and health <= max_health * 0.55)
			return
		_move_intent = _steer(direction, _target.global_position)
		_move_speed = profile.run_speed
		return
	_last_boss_move = "charge"
	_enter("WINDUP")
	rotation.y = atan2(-_strike_direction.x, -_strike_direction.z)
	velocity = Vector3.ZERO
	_hit.clear()
	_mark({"spell": Magma.WAKE, "at": global_position, "forward": _strike_direction,
		"length": _rush_left + float(profile.radius), "radius": _half_lane(), "life": profile.windup})


func _begin_shockwave_cast(enraged: bool) -> void:
	_cast_kind = "shockwave"
	_cast_fired = false
	_cast_windup = (0.76 if enraged else BOSS_SHOCKWAVE_WINDUP) if boss else 0.96
	_cast_duration = _cast_windup + 0.58
	_last_boss_move = "shockwave"
	var cd_scale := (0.78 if enraged else 1.0) if boss else 1.35
	_shockwave_cd = (BOSS_SHOCKWAVE_CD * cd_scale) / maxf(0.5, difficulty_rate)
	_attack_cooldown = _cooldown_seconds() * (0.58 if boss else 0.85)
	velocity = Vector3.ZERO
	_move_intent = Vector3.ZERO
	_move_speed = 0.0
	_enter("CAST")
	_voice.say("attack")
	var at := _floor_point(global_position)
	_fire_serial += 1
	var ev := {"cast": _fire_serial, "spell": Magma.SHOCKWAVE, "cue": "begin",
		"at": at, "radius": 4.8 if boss else 3.8, "windup": _cast_windup}
	_hazard = Magma.draw(self, ev)
	fire_stage.emit(ev)


func _begin_eruption_cast(direction: Vector3, enraged: bool) -> void:
	_cast_kind = "eruption"
	_cast_fired = false
	_cast_windup = 0.48 if boss else 0.58
	_cast_duration = _cast_windup + 0.70
	_last_boss_move = "eruption"
	var cd_scale := (0.80 if enraged else 1.0) if boss else 1.35
	_eruption_cd = (BOSS_ERUPTION_CD * cd_scale) / maxf(0.5, difficulty_rate)
	_attack_cooldown = _cooldown_seconds() * (0.64 if boss else 0.88)
	_strike_direction = direction
	_face_intent = direction
	velocity = Vector3.ZERO
	_move_intent = Vector3.ZERO
	_move_speed = 0.0
	_enter("CAST")
	_voice.say("attack")


func _release_shockwave(origin: Vector3, echo_second: bool) -> void:
	Fx.retire(_hazard)
	_hazard = null
	var max_r := BOSS_SHOCKWAVE_MAX_RADIUS if boss else 12.0
	var dur := BOSS_SHOCKWAVE_DURATION if boss else 1.05
	var host_parent := get_parent() as Node3D
	_fire_serial += 1
	var ev := {
		"cast": _fire_serial, "spell": Magma.SHOCKWAVE, "cue": "release",
		"at": origin, "start_radius": 1.5, "max_radius": max_r,
		"band": BOSS_SHOCKWAVE_BAND, "duration": dur,
	}
	if is_instance_valid(host_parent):
		Magma.draw(host_parent, ev, 0.0)
	fire_stage.emit(ev)
	_active_waves.append({
		"origin": origin, "age": 0.0, "duration": dur,
		"start_r": 1.5, "max_r": max_r, "band": BOSS_SHOCKWAVE_BAND, "hit": {},
	})
	# Scorch a burning magma crater beneath the Ram so melee cannot hug passively.
	_active_eruptions.append({
		"pt": origin, "fire_t": 0.0, "age": 0.0, "radius": 3.2,
		"pool_life": 3.2, "erupted": true, "next_burn": BURN_INTERVAL,
	})
	_fire_serial += 1
	var crater_ev := {"cast": _fire_serial, "spell": Magma.POOL, "cue": "release",
		"at": origin, "radius": 3.2, "life": 3.2}
	if is_instance_valid(host_parent):
		Magma.draw(host_parent, crater_ev, 0.0)
	fire_stage.emit(crater_ev)
	if echo_second:
		_pending_echo_waves.append({"left": 0.58, "origin": origin})


func _release_eruption_barrage() -> void:
	var host_parent := get_parent() as Node3D
	var origin := _floor_point(global_position)
	var count := (7 if health <= max_health * 0.55 else 6) if boss else 4
	var pts := _pick_eruption_points(count)
	if pts.is_empty():
		return
	var delay := (0.86 if (boss and health <= max_health * 0.55) else BOSS_ERUPTION_DELAY)
	var rad := BOSS_ERUPTION_RADIUS if boss else 2.05
	_fire_serial += 1
	var ev := {
		"cast": _fire_serial, "spell": Magma.ERUPTION, "cue": "release",
		"at": origin, "points": pts, "radius": rad,
		"delay": delay, "stagger": BOSS_ERUPTION_STAGGER, "pool_life": BOSS_ERUPTION_POOL_LIFE,
	}
	if is_instance_valid(host_parent):
		Magma.draw(host_parent, ev, 0.0)
	fire_stage.emit(ev)
	for i in pts.size():
		_active_eruptions.append({
			"pt": pts[i], "fire_t": delay + float(i) * BOSS_ERUPTION_STAGGER,
			"age": 0.0, "radius": rad, "pool_life": BOSS_ERUPTION_POOL_LIFE,
			"erupted": false, "next_burn": BURN_INTERVAL,
		})


func _pick_eruption_points(count: int) -> Array[Vector3]:
	var pts: Array[Vector3] = []
	var target_pos := global_position + _strike_direction * 8.0
	var target_vel := Vector3.ZERO
	if is_instance_valid(_target):
		target_pos = _target.global_position
		var v: Variant = _target.get("velocity")
		if v is Vector3:
			target_vel = Vector3((v as Vector3).x, 0.0, (v as Vector3).z)
	var to_t := target_pos - global_position
	to_t.y = 0.0
	var fwd := to_t.normalized() if to_t.length_squared() > 0.01 else _strike_direction
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	var raw_candidates: Array[Vector3] = [
		# 0: Lead the player's movement directly
		target_pos + target_vel * 0.65,
		# 1 & 2: Left/right flanking eruptions punishing a lazy sidestep!
		target_pos + right * 3.6 + target_vel * 0.3,
		target_pos - right * 3.6 + target_vel * 0.3,
		# 3 & 4: Behind & ahead of player to cut off linear retreat/rush
		target_pos + fwd * 4.4,
		target_pos - fwd * 3.8,
	]
	for extra_i in maxi(0, count - raw_candidates.size() + 2):
		var ang := _rng.randf_range(0.0, TAU)
		var dist := _rng.randf_range(4.2, 9.2)
		raw_candidates.append(target_pos + Vector3(cos(ang) * dist, 0.0, sin(ang) * dist))
	for cand in raw_candidates:
		if pts.size() >= count:
			break
		var grounded := _valid_floor_point(cand)
		if not grounded.is_finite():
			continue
		var too_close := false
		for prev in pts:
			if Vector2(prev.x - grounded.x, prev.z - grounded.z).length_squared() < 2.4 * 2.4:
				too_close = true
				break
		if not too_close:
			pts.append(grounded)
	return pts


func _floor_point(from: Vector3) -> Vector3:
	if not is_inside_tree():
		return from
	var hit := get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(from + Vector3.UP * 1.4, from - Vector3.UP * 5.0, 1))
	return Vector3(hit.position) if not hit.is_empty() else from


func _valid_floor_point(from: Vector3) -> Vector3:
	if not is_inside_tree():
		return from
	var hit := get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(from + Vector3.UP * 2.8, from - Vector3.UP * 4.5, 1))
	if hit.is_empty() or Vector3(hit.normal).y < 0.72:
		return Vector3.INF
	if absf(Vector3(hit.position).y - global_position.y) > 3.2:
		return Vector3.INF
	return Vector3(hit.position)

func _half_lane() -> float:
	return float(profile.radius) + 0.46

func _advance_strike(delta: float) -> void:
	if mob_id == RAM and state == "CAST":
		_state_time += delta
		_move_intent = Vector3.ZERO
		_move_speed = 0.0
		if is_instance_valid(_target) and not _cast_fired and _state_time < _cast_windup * 0.6:
			var to_t := _target.global_position - global_position
			to_t.y = 0.0
			if to_t.length_squared() > 0.001:
				_strike_direction = to_t.normalized()
				_face_intent = _strike_direction
		if not _cast_fired and _state_time >= _cast_windup:
			_cast_fired = true
			if _cast_kind == "shockwave":
				_release_shockwave(_floor_point(global_position), boss and health <= max_health * 0.55)
			elif _cast_kind == "eruption":
				_release_eruption_barrage()
		if _state_time >= _cast_duration:
			_cast_kind = ""
			_enter("CIRCLE")
		return
	if mob_id != RAM:
		super(delta)
	elif state == "STRIKE":
		_state_time += delta # Distance, not the shared melee timer, ends this pass.
	else:
		super(delta)
		if state == "STRIKE":
			_struck = true # Never also book the shared proximity hit.
			SfxScript.play("brimstone_charge", global_position)


func _enter(next_state: String, reset_time: bool = true) -> void:
	super(next_state, reset_time)
	if next_state == "STRIKE" and mob_id == "magma_salamander":
		SfxScript.play("salamander_hiss", get_aim_position())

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
		_attack_cooldown = _cooldown_seconds() * (0.62 if boss else 1.0)
		velocity = Vector3.ZERO

func _cancel_cast() -> void:
	if mob_id == RAM:
		if is_instance_valid(_hazard):
			if state == "CAST":
				Fx.retire(_hazard)
				_hazard = null
				fire_stage.emit({"cast": _fire_serial, "spell": Magma.SHOCKWAVE, "cue": "cancel"})
			else:
				_end_mark()
		if alive and state in ["WINDUP", "STRIKE", "CAST"]:
			_cast_kind = ""
			_enter("RECOVER")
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
			SfxScript.play("magma_erupt", global_position)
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
	else: _step_boss_hazards(delta)
	super(delta)


func _step_boss_hazards(delta: float) -> void:
	if not _pending_echo_waves.is_empty():
		for i in range(_pending_echo_waves.size() - 1, -1, -1):
			var echo: Dictionary = _pending_echo_waves[i]
			echo.left = float(echo.left) - delta
			if float(echo.left) <= 0.0:
				_pending_echo_waves.remove_at(i)
				if alive:
					_release_shockwave(echo.origin, false)
	if not _active_waves.is_empty():
		for i in range(_active_waves.size() - 1, -1, -1):
			var w: Dictionary = _active_waves[i]
			w.age = float(w.age) + delta
			var dur: float = maxf(0.01, float(w.duration))
			if float(w.age) >= dur:
				_active_waves.remove_at(i)
				continue
			var u := clampf(float(w.age) / dur, 0.0, 1.0)
			var r := lerpf(float(w.start_r), float(w.max_r), u)
			var half_b := float(w.band) * 0.55
			var origin: Vector3 = w.origin
			var hit_map: Dictionary = w.hit
			for victim in _candidates():
				if not _is_hostile(victim) or hit_map.has(victim):
					continue
				var off: Vector3 = victim.global_position - origin
				# Jumping cleanly vaults over the shockwave ring!
				if off.y > BOSS_SHOCKWAVE_JUMP_CLEAR or off.y < -1.5:
					continue
				var dist := Vector2(off.x, off.z).length()
				if absf(dist - r) > half_b:
					continue
				if DemonFireScript.cover_clips(self, origin + Vector3.UP * 0.75, victim.global_position + Vector3.UP * 0.85):
					continue
				hit_map[victim] = true
				attacked.emit(self, _strike_damage() * 1.10, victim)
				if not alive:
					return
	if not _active_eruptions.is_empty():
		for i in range(_active_eruptions.size() - 1, -1, -1):
			var e: Dictionary = _active_eruptions[i]
			e.age = float(e.age) + delta
			var fire_t: float = float(e.fire_t)
			var pool_life: float = float(e.pool_life)
			if float(e.age) >= fire_t + pool_life:
				_active_eruptions.remove_at(i)
				continue
			if float(e.age) < fire_t:
				continue
			var pt: Vector3 = e.pt
			var rad: float = float(e.radius)
			if not bool(e.erupted):
				e.erupted = true
				for victim in _candidates():
					if not _is_hostile(victim):
						continue
					var off: Vector3 = victim.global_position - pt
					if off.y > 3.6 or off.y < -1.2 or Vector2(off.x, off.z).length_squared() > rad * rad:
						continue
					if DemonFireScript.cover_clips(self, pt + Vector3.UP * 0.5, victim.global_position + Vector3.UP * 0.85):
						continue
					attacked.emit(self, _strike_damage() * 1.15, victim)
					if not alive:
						return
			else:
				var post := float(e.age) - fire_t
				if post >= float(e.next_burn):
					e.next_burn = post + BURN_INTERVAL
					for victim in _candidates():
						if not _is_hostile(victim):
							continue
						var off: Vector3 = victim.global_position - pt
						if absf(off.y) > 0.75 or Vector2(off.x, off.z).length_squared() > rad * rad:
							continue
						DemonFireScript.wound(victim, _strike_damage() * 0.42, self)
						if not alive:
							return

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
