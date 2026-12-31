extends "res://scripts/devil_mob.gd"
## Ground Frostbound roster of the Pale Gorge:
## - Glacier-Ram: committed straight-line ice slide-charge that cannot turn once
##   locked, telegraphs a shimmering frost lane, chills players crossed in its
##   path, and shatters Destructible Frozen Monoliths on impact (staggering itself).
## - Shard-Hound: swift, brittle swarmer whose death erupts a radial ring of 10
##   jagged blue-white ice spikes that burst and linger to slow players.

const Art := preload("res://scripts/frostbound_mob_visual.gd")
const Frost := preload("res://scripts/frost_lance_wall.gd")
const Fx := preload("res://scripts/vfx/mesh_vfx.gd")
const Sfx := preload("res://scripts/audio/sfx.gd")

const GLACIER_RAM := "glacier_ram"
const SHARD_HOUND := "shard_hound"
const RIME_SAPLING := "rime_sapling"
const RUSH_SPEED := 16.5
const MONOLITH_STAGGER := 1.2
const SHARD_SHATTER_RADIUS := 3.4
const SHARD_SHATTER_LIFE := 2.2
const SPRAY_INTERVAL := 0.065
const WHIP_MIN_RANGE := 2.2
const WHIP_MAX_RANGE := 7.6
const WHIP_IMPACT_TIME := 0.56
const WHIP_DURATION := 1.15
const WHIP_COOLDOWN := 3.2
const BOSS_QUAKE_MAX_RADIUS := 16.0
const BOSS_QUAKE_DURATION := 1.15
const BOSS_QUAKE_BAND := 1.65
const BOSS_QUAKE_JUMP_CLEAR := 1.05
const BOSS_QUAKE_WINDUP := 0.85
const BOSS_QUAKE_CD := 5.8
const BOSS_AVALANCHE_RADIUS := 2.35
const BOSS_AVALANCHE_DELAY := 0.95
const BOSS_AVALANCHE_STAGGER := 0.10
const BOSS_AVALANCHE_POOL_LIFE := 3.2
const BOSS_AVALANCHE_CD := 6.6

const GROUND_PROFILES := {
	GLACIER_RAM: {
		"display": "Glacier Ram", "kind": 114,
		"health": 138.0, "damage": 22.0, "reach": 20.0,
		"walk_speed": 1.9, "run_speed": 3.4, "orbit": 8.5,
		"sight": 36.0, "gold": 16, "radius": 0.72, "height": 1.85, "aim": 1.15,
		"windup": 0.85, "strike": 0.20, "recover": 1.05,
		"cooldown": 3.6, "lunge": RUSH_SPEED, "turn": 6.5,
		"behaviour": "charger", "strafe": 0.8, "blood": 1.25,
	},
	SHARD_HOUND: {
		"display": "Shard Hound", "kind": 115,
		"health": 26.0, "damage": 7.0, "reach": 1.65,
		"walk_speed": 2.2, "run_speed": 6.4, "orbit": 2.2,
		"sight": 34.0, "gold": 6, "radius": 0.38, "height": 0.90, "aim": 0.55,
		"windup": 0.33, "strike": 0.16, "recover": 0.45,
		"cooldown": 1.05, "lunge": 7.2, "turn": 14.0,
		"behaviour": "crawler", "strafe": 1.6, "blood": 0.55,
	},
	RIME_SAPLING: {
		"display": "Rime Sapling", "kind": 116,
		"health": 72.0, "damage": 13.0, "reach": 2.05,
		"walk_speed": 2.0, "run_speed": 4.9, "orbit": 4.8,
		"sight": 34.0, "gold": 11, "radius": 0.42, "height": 1.22, "aim": 0.88,
		"windup": 0.34, "strike": 0.16, "recover": 0.38,
		"cooldown": 1.20, "lunge": 4.8, "turn": 11.5,
		"behaviour": "crawler", "strafe": 1.4, "blood": 0.65,
	},
}

var _rush_left := 0.0
var _hit := {}
var _spray_clock := 0.0
var _shattered := false
var _whip_cooldown := 0.8
var _whip_fired := false
var _melee_left_next := false
var boss := false
var elite := false
var _quake_cd := 2.4
var _avalanche_cd := 4.2
var _ram_cast_kind := ""
var _ram_cast_fired := false
var _ram_cast_windup := 0.85
var _ram_cast_duration := 1.45
var _last_ram_move := ""
var _active_quakes: Array[Dictionary] = []
var _active_avalanches: Array[Dictionary] = []
var _pending_echo_quakes: Array[Dictionary] = []


func _init() -> void:
	mob_id = GLACIER_RAM


func _profiles() -> Dictionary:
	return GROUND_PROFILES


func _group_name() -> String:
	return "frostbound_mobs"


func _node_prefix() -> String:
	return "Frostbound_"


func _visual_script():
	return Art


func voice_id() -> String:
	if mob_id == GLACIER_RAM:
		return "glacier_ram"
	if mob_id == RIME_SAPLING:
		return "rime_sapling"
	return "frost_hound"


func fire_damage_source() -> int:
	return kind


func _ready() -> void:
	super()
	if mob_id == GLACIER_RAM:
		_attack_cooldown = _rng.randf_range(0.6, 1.8)
	elif mob_id == RIME_SAPLING:
		_whip_cooldown = _rng.randf_range(0.5, 1.6)
		_melee_left_next = _rng.randf() < 0.5


func apply_rank(is_boss: bool) -> void:
	elite = true
	if is_boss:
		boss = true
	await super(is_boss)


func _is_ram_caster() -> bool:
	return mob_id == GLACIER_RAM and (boss or elite)


func _enter(next_state: String, reset_time: bool = true) -> void:
	if mob_id == RIME_SAPLING and next_state == "WINDUP":
		_melee_left_next = not _melee_left_next
		if is_instance_valid(_visual) and _visual.has_method("set_attack_variant"):
			_visual.set_attack_variant("left" if _melee_left_next else "right")
	super(next_state, reset_time)
	if mob_id == RIME_SAPLING and next_state == "STRIKE":
		var host_parent := get_parent() as Node3D
		if is_instance_valid(host_parent):
			Frost.spawn_claw_arc(host_parent, global_position, _strike_direction, _melee_left_next)


func take_damage(amount: float, source_id: int, headshot := false) -> void:
	if not replica:
		super(amount, source_id, headshot)


func _wave_weapon_in_range(distance: float) -> bool:
	if mob_id == GLACIER_RAM:
		return distance <= float(profile.reach)
	if mob_id == RIME_SAPLING:
		return distance <= WHIP_MAX_RANGE
	return super(distance)


func _half_lane() -> float:
	return float(profile.radius) + 0.48


func _turn(delta: float) -> void:
	# Glacier-Ram locks its heading on WINDUP and cannot steer mid-charge.
	if mob_id == GLACIER_RAM and state in ["WINDUP", "STRIKE"]:
		return
	super(delta)


func _circle(delta: float, distance: float, direction: Vector3) -> void:
	if mob_id == RIME_SAPLING:
		_whip_cooldown = maxf(0.0, _whip_cooldown - delta)
		if _senses.seen and _attack_cooldown <= 0.0 and _whip_cooldown <= 0.0 and is_on_floor() \
				and distance > WHIP_MIN_RANGE and distance <= WHIP_MAX_RANGE \
				and not DemonFireScript.cover_clips(self, get_aim_position(), _target.global_position + Vector3.UP * 0.9):
			_strike_direction = direction
			_face_intent = direction
			_whip_fired = false
			_whip_cooldown = WHIP_COOLDOWN / maxf(0.5, difficulty_rate)
			_attack_cooldown = _cooldown_seconds()
			if is_instance_valid(_visual) and _visual.has_method("set_attack_variant"):
				_visual.set_attack_variant("whip")
			_enter("CAST")
			_voice.say("attack")
			return
		super(delta, distance, direction)
		return
	if mob_id != GLACIER_RAM:
		super(delta, distance, direction)
		return
	if _is_ram_caster():
		_quake_cd = maxf(0.0, _quake_cd - delta)
		_avalanche_cd = maxf(0.0, _avalanche_cd - delta)
	if not _senses.seen:
		_hunt(delta)
		return
	_face_intent = direction
	if _attack_cooldown > 0.0 or not is_on_floor():
		var away := -direction if distance < 6.2 else Vector3(-direction.z, 0.0, direction.x) * _strafe_dir
		_move_intent = _steer(away)
		_move_speed = float(profile.walk_speed)
		return
	if _is_ram_caster():
		var enraged := boss and health <= max_health * 0.55
		# Spell 1: Permafrost Quake Ring — 360-degree jumpable/rollable ice shockwave that chills & shatters monoliths!
		if _quake_cd <= 0.0 and distance <= 14.5 and (_last_ram_move != "quake" or _avalanche_cd > 0.0):
			_begin_quake_cast(enraged)
			return
		# Spell 2: Avalanche Spire Volley — predictive + left/right flanking crystal meteors & spires!
		if _avalanche_cd <= 0.0 and distance >= 4.2 and distance <= 26.5 and _last_ram_move != "avalanche":
			_begin_avalanche_cast(direction, enraged)
			return
	if distance > float(profile.reach):
		_move_intent = _steer(direction, _target.global_position)
		_move_speed = float(profile.run_speed)
		return
	# Sweep our actual capsule off the deck to verify a clear charge lane.
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _collision.shape
	query.transform = _collision.global_transform
	query.transform.origin.y += 0.14
	query.collision_mask = 1
	var sweep_len := clampf(distance + 5.5, 9.0, 24.0)
	query.motion = direction * sweep_len
	var space := get_world_3d().direct_space_state
	var fractions := space.cast_motion(query)
	_rush_left = sweep_len * fractions[0]
	var hits_monolith := false
	if fractions[0] < 1.0:
		var ray_from := global_position + Vector3.UP * 0.9
		var ray_to := ray_from + direction * (sweep_len * fractions[1] + float(profile.radius) + 0.65)
		var probe := PhysicsRayQueryParameters3D.create(ray_from, ray_to, 1)
		var obstacle := space.intersect_ray(probe)
		if not obstacle.is_empty():
			hits_monolith = _monolith_from_collider(obstacle.get("collider")) != null
	# Commit cleanly if a straight lane has >= 1.2 m clear space AND either
	# reaches the player or drives straight into a destructible Frozen Monolith.
	var clear_to_target := _rush_left >= distance - float(profile.radius) - 0.4
	if _rush_left < 1.2 or (not clear_to_target and not hits_monolith):
		if _is_ram_caster() and _avalanche_cd <= 0.0 and distance <= 26.5:
			_begin_avalanche_cast(direction, boss and health <= max_health * 0.55)
			return
		_move_intent = _steer(direction, _target.global_position)
		_move_speed = float(profile.run_speed)
		return
	if hits_monolith:
		_rush_left += 0.55
	_last_ram_move = "charge"
	_enter("WINDUP")
	rotation.y = atan2(-_strike_direction.x, -_strike_direction.z)
	velocity = Vector3.ZERO
	_hit.clear()
	_spray_clock = 0.0
	_mark({
		"spell": Frost.WAKE,
		"at": global_position,
		"forward": _strike_direction,
		"length": _rush_left + float(profile.radius),
		"radius": _half_lane(),
		"life": float(profile.get("effective_windup", profile.windup)),
	})


func _advance_strike(delta: float) -> void:
	if mob_id == RIME_SAPLING and state == "CAST":
		_state_time += delta
		_move_intent = Vector3.ZERO
		_move_speed = 0.0
		if is_instance_valid(_target) and not _whip_fired:
			var to_t := _target.global_position - global_position
			to_t.y = 0.0
			if to_t.length_squared() > 0.001:
				_strike_direction = to_t.normalized()
				_face_intent = _strike_direction
		if not _whip_fired and _state_time >= WHIP_IMPACT_TIME:
			_whip_fired = true
			_fire_ice_whips()
		if _state_time >= WHIP_DURATION:
			_enter("CIRCLE")
		return
	if mob_id != GLACIER_RAM:
		super(delta)
		return
	match state:
		"CAST":
			_state_time += delta
			_move_intent = Vector3.ZERO
			_move_speed = 0.0
			if is_instance_valid(_target) and not _ram_cast_fired and _state_time < _ram_cast_windup * 0.6:
				var to_t := _target.global_position - global_position
				to_t.y = 0.0
				if to_t.length_squared() > 0.001:
					_strike_direction = to_t.normalized()
					_face_intent = _strike_direction
			if not _ram_cast_fired and _state_time >= _ram_cast_windup:
				_ram_cast_fired = true
				if _ram_cast_kind == "quake":
					_release_quake(_ground_below(global_position), boss and health <= max_health * 0.55)
				elif _ram_cast_kind == "avalanche":
					_release_avalanche_volley()
			if _state_time >= _ram_cast_duration:
				_ram_cast_kind = ""
				_enter("CIRCLE")
		"WINDUP":
			_state_time += delta
			if _state_time >= float(profile.get("effective_windup", _windup_seconds())):
				# Keep the exact heading locked when WINDUP began (no turning).
				var locked := _strike_direction
				_enter("STRIKE")
				_strike_direction = locked
				_face_intent = locked
				_struck = true # Lane sweep owns contact damage, never proximity melee.
		"STRIKE":
			_state_time += delta
		"RECOVER":
			_state_time += delta
			var rec_dur := float(profile.recover) * (0.65 if boss else 1.0)
			if _state_time >= rec_dur:
				_enter("CIRCLE")


func _drive(delta: float) -> void:
	if mob_id != GLACIER_RAM or state != "STRIKE":
		super(delta)
		return
	var start := global_position
	var step := minf(_rush_left, float(profile.lunge) * delta * _motion_rate)
	# Lift briefly off the deck so flat floor margins and sloped glacier ramps
	# never prematurely abort the committed straight-line slide, then settle
	# back onto walkable terrain while passing straight through players (layer 4).
	const STEP_LIFT := 0.14
	collision_mask = 1
	global_position.y += STEP_LIFT
	var wall := move_and_collide(_strike_direction * step)
	var drop := move_and_collide(Vector3.DOWN * (STEP_LIFT + 0.35))
	if drop == null:
		global_position.y -= STEP_LIFT
	collision_mask = 1 | 4
	_achieved_motion = (global_position - start) / maxf(delta, 0.0001)
	_rush_left -= step
	_spray_clock -= delta
	if _spray_clock <= 0.0:
		_spray_clock = SPRAY_INTERVAL
		Frost.spawn_charge_spray(get_parent() as Node3D, global_position, _strike_direction)
	var reach := start.distance_to(global_position) + float(profile.radius)
	var lane := _half_lane()
	for victim in _candidates():
		if not _is_hostile(victim) or _hit.has(victim):
			continue
		var offset: Vector3 = victim.global_position - start
		var along := offset.dot(_strike_direction)
		if absf(offset.y) > 1.6 or along < -float(profile.radius) * 0.4 or along > reach:
			continue
		if absf(offset.cross(_strike_direction).y) > lane:
			continue
		if DemonFireScript.cover_clips(self, get_aim_position(), victim.global_position + Vector3.UP):
			continue
		_hit[victim] = true
		attacked.emit(self, _strike_damage(), victim)
		if state != "STRIKE" or not alive:
			return # Parried or slain during contact.
		Frost.apply_cold(victim, 2, kind, self)
	if wall != null:
		var collider := wall.get_collider()
		var monolith := _monolith_from_collider(collider)
		if monolith != null and bool(monolith.get("alive")):
			monolith.call("shatter_by_ram", self, _strike_direction)
			_end_mark()
			_attack_cooldown = _cooldown_seconds()
			velocity = Vector3.ZERO
			if alive:
				stagger(MONOLITH_STAGGER)
			return
		var ice_wall := _ice_wall_from_collider(collider)
		if ice_wall != null and bool(ice_wall.get("alive")):
			ice_wall.call("shatter", _strike_direction)
			_end_mark()
			_enter("RECOVER")
			_attack_cooldown = _cooldown_seconds()
			velocity = Vector3.ZERO
			return
		if wall.get_normal().y < 0.72:
			_end_mark()
			_enter("RECOVER")
			_attack_cooldown = _cooldown_seconds()
			velocity = Vector3.ZERO
			return
	if _rush_left <= 0.001:
		_end_mark()
		_enter("RECOVER")
		_attack_cooldown = _cooldown_seconds() * (0.62 if boss else 1.0)
		velocity = Vector3.ZERO


func _physics_process(delta: float) -> void:
	if alive and not replica and not resting and not dormant and not is_queued_for_deletion() and mob_id == GLACIER_RAM:
		_step_ram_hazards(delta)
	super(delta)


func _begin_quake_cast(enraged: bool) -> void:
	_ram_cast_kind = "quake"
	_ram_cast_fired = false
	_ram_cast_windup = (0.76 if enraged else BOSS_QUAKE_WINDUP) if boss else 0.96
	_ram_cast_duration = _ram_cast_windup + 0.56
	_last_ram_move = "quake"
	var cd_scale := (0.78 if enraged else 1.0) if boss else 1.35
	_quake_cd = (BOSS_QUAKE_CD * cd_scale) / maxf(0.5, difficulty_rate)
	_attack_cooldown = _cooldown_seconds() * (0.58 if boss else 0.85)
	velocity = Vector3.ZERO
	_move_intent = Vector3.ZERO
	_move_speed = 0.0
	_enter("CAST")
	_voice.say("attack")
	var at := _ground_below(global_position)
	_fire_serial += 1
	var ev := {"cast": _fire_serial, "spell": Frost.QUAKE, "cue": "begin",
		"at": at, "radius": 4.8 if boss else 3.8, "windup": _ram_cast_windup}
	_hazard = Frost.spawn_quake_tell(self, at, float(ev.radius), _ram_cast_windup, 0.0)
	fire_stage.emit(ev)


func _begin_avalanche_cast(direction: Vector3, enraged: bool) -> void:
	_ram_cast_kind = "avalanche"
	_ram_cast_fired = false
	_ram_cast_windup = 0.48 if boss else 0.58
	_ram_cast_duration = _ram_cast_windup + 0.68
	_last_ram_move = "avalanche"
	var cd_scale := (0.80 if enraged else 1.0) if boss else 1.35
	_avalanche_cd = (BOSS_AVALANCHE_CD * cd_scale) / maxf(0.5, difficulty_rate)
	_attack_cooldown = _cooldown_seconds() * (0.64 if boss else 0.88)
	_strike_direction = direction
	_face_intent = direction
	velocity = Vector3.ZERO
	_move_intent = Vector3.ZERO
	_move_speed = 0.0
	_enter("CAST")
	_voice.say("attack")


func _release_quake(origin: Vector3, echo_second: bool) -> void:
	Fx.retire(_hazard)
	_hazard = null
	var max_r := BOSS_QUAKE_MAX_RADIUS if boss else 12.5
	var dur := BOSS_QUAKE_DURATION if boss else 1.05
	var host_parent := get_parent() as Node3D
	_fire_serial += 1
	var ev := {
		"cast": _fire_serial, "spell": Frost.QUAKE, "cue": "release",
		"at": origin, "start_radius": 1.5, "max_radius": max_r,
		"band": BOSS_QUAKE_BAND, "duration": dur,
	}
	if is_instance_valid(host_parent):
		Frost.spawn_quake_ring(host_parent, origin, 1.5, max_r, BOSS_QUAKE_BAND, dur, 0.0)
	fire_stage.emit(ev)
	_active_quakes.append({
		"origin": origin, "age": 0.0, "duration": dur,
		"start_r": 1.5, "max_r": max_r, "band": BOSS_QUAKE_BAND, "hit": {}, "monoliths": {},
	})
	if echo_second:
		_pending_echo_quakes.append({"left": 0.58, "origin": origin})


func _release_avalanche_volley() -> void:
	var host_parent := get_parent() as Node3D
	var origin := _ground_below(global_position)
	var count := (7 if health <= max_health * 0.55 else 6) if boss else 4
	var pts := _pick_avalanche_points(count)
	if pts.is_empty():
		return
	var delay := (0.86 if (boss and health <= max_health * 0.55) else BOSS_AVALANCHE_DELAY)
	var rad := BOSS_AVALANCHE_RADIUS if boss else 2.05
	_fire_serial += 1
	var ev := {
		"cast": _fire_serial, "spell": Frost.AVALANCHE, "cue": "release",
		"at": origin, "points": pts, "radius": rad,
		"delay": delay, "stagger": BOSS_AVALANCHE_STAGGER, "pool_life": BOSS_AVALANCHE_POOL_LIFE,
	}
	if is_instance_valid(host_parent):
		Frost.spawn_avalanche(host_parent, origin, pts, rad, delay, BOSS_AVALANCHE_STAGGER, BOSS_AVALANCHE_POOL_LIFE, 0.0)
	fire_stage.emit(ev)
	for i in pts.size():
		_active_avalanches.append({
			"pt": pts[i], "fire_t": delay + float(i) * BOSS_AVALANCHE_STAGGER,
			"age": 0.0, "radius": rad, "pool_life": BOSS_AVALANCHE_POOL_LIFE,
			"erupted": false, "next_chill": 0.65,
		})


func _pick_avalanche_points(count: int) -> Array[Vector3]:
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
		target_pos + target_vel * 0.65,
		target_pos + right * 3.6 + target_vel * 0.3,
		target_pos - right * 3.6 + target_vel * 0.3,
		target_pos + fwd * 4.4,
		target_pos - fwd * 3.8,
	]
	for _extra_i in maxi(0, count - raw_candidates.size() + 2):
		var ang := _rng.randf_range(0.0, TAU)
		var dist := _rng.randf_range(4.2, 9.2)
		raw_candidates.append(target_pos + Vector3(cos(ang) * dist, 0.0, sin(ang) * dist))
	for cand in raw_candidates:
		if pts.size() >= count:
			break
		var grounded := _valid_ground_point(cand)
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


func _valid_ground_point(from: Vector3) -> Vector3:
	if not is_inside_tree():
		return from
	var hit := get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(from + Vector3.UP * 2.8, from - Vector3.UP * 4.5, 1))
	if hit.is_empty() or Vector3(hit.normal).y < 0.72:
		return Vector3.INF
	if absf(Vector3(hit.position).y - global_position.y) > 3.2:
		return Vector3.INF
	return Vector3(hit.position)


func _step_ram_hazards(delta: float) -> void:
	if not _pending_echo_quakes.is_empty():
		for i in range(_pending_echo_quakes.size() - 1, -1, -1):
			var echo: Dictionary = _pending_echo_quakes[i]
			echo.left = float(echo.left) - delta
			if float(echo.left) <= 0.0:
				_pending_echo_quakes.remove_at(i)
				if alive:
					_release_quake(echo.origin, false)
	if not _active_quakes.is_empty():
		for i in range(_active_quakes.size() - 1, -1, -1):
			var w: Dictionary = _active_quakes[i]
			w.age = float(w.age) + delta
			var dur: float = maxf(0.01, float(w.duration))
			if float(w.age) >= dur:
				_active_quakes.remove_at(i)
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
				if off.y > BOSS_QUAKE_JUMP_CLEAR or off.y < -1.5:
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
				Frost.apply_cold(victim, 2, kind, self)
	if not _active_avalanches.is_empty():
		for i in range(_active_avalanches.size() - 1, -1, -1):
			var e: Dictionary = _active_avalanches[i]
			e.age = float(e.age) + delta
			var fire_t: float = float(e.fire_t)
			var pool_life: float = float(e.pool_life)
			if float(e.age) >= fire_t + pool_life:
				_active_avalanches.remove_at(i)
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
					Frost.apply_cold(victim, 2, kind, self)
			else:
				var post := float(e.age) - fire_t
				if post >= float(e.next_chill):
					e.next_chill = post + 0.65
					for victim in _candidates():
						if not _is_hostile(victim):
							continue
						var off: Vector3 = victim.global_position - pt
						if absf(off.y) > 0.85 or Vector2(off.x, off.z).length_squared() > rad * rad:
							continue
						Frost.apply_cold(victim, 1, kind, self)


static func _monolith_from_collider(collider: Object) -> Node:
	if not is_instance_valid(collider):
		return null
	if collider.has_meta("glacier_monolith"):
		var m: Variant = collider.get_meta("glacier_monolith")
		if is_instance_valid(m) and m.has_method("shatter_by_ram"):
			return m as Node
	if collider is Node:
		var parent := (collider as Node).get_parent()
		if is_instance_valid(parent):
			if parent.has_meta("glacier_monolith"):
				var pm: Variant = parent.get_meta("glacier_monolith")
				if is_instance_valid(pm) and pm.has_method("shatter_by_ram"):
					return pm as Node
			if parent.has_method("shatter_by_ram"):
				return parent
	return null


static func _ice_wall_from_collider(collider: Object) -> Node:
	if not is_instance_valid(collider):
		return null
	if collider.has_meta("frost_ice_wall"):
		var w: Variant = collider.get_meta("frost_ice_wall")
		if is_instance_valid(w) and w.has_method("shatter"):
			return w as Node
	return null


func _cancel_cast() -> void:
	if mob_id == GLACIER_RAM:
		if is_instance_valid(_hazard):
			if state == "CAST":
				Fx.retire(_hazard)
				_hazard = null
				fire_stage.emit({"cast": _fire_serial, "spell": Frost.QUAKE, "cue": "cancel"})
			else:
				_end_mark()
		if alive and state in ["WINDUP", "STRIKE", "CAST"]:
			_ram_cast_kind = ""
			_enter("RECOVER")
	super()


func _release_fire() -> void:
	if mob_id == GLACIER_RAM and is_instance_valid(_hazard):
		_end_mark()
	super()


func _enter_dead(announce: bool, severed := Vector3.ZERO, damage := 0.0,
		cleaved := Vector3.ZERO) -> void:
	# Emit Shard-Hound's death ice-spike ring BEFORE super() emits `defeated`
	# so RunDirector still holds this mob in `_mob_specs` and replicates the
	# shatter ring cleanly to co-op guests.
	if mob_id == SHARD_HOUND and not replica and announce and not _shattered and alive:
		_shattered = true
		_trigger_shard_shatter()
	super(announce, severed, damage, cleaved)


func _trigger_shard_shatter() -> void:
	var at := _ground_below(global_position)
	_fire_serial += 1
	var serial := _fire_serial
	var event := {
		"cast": serial,
		"spell": Frost.SHATTER,
		"cue": "release",
		"at": at,
		"radius": SHARD_SHATTER_RADIUS,
		"life": SHARD_SHATTER_LIFE,
	}
	fire_stage.emit(event)
	var host_parent := get_parent() as Node3D
	if is_instance_valid(host_parent):
		Frost.spawn_shard_ring(
			host_parent,
			at,
			SHARD_SHATTER_RADIUS,
			SHARD_SHATTER_LIFE,
			0.0,
			false,
			_strike_damage() * 1.15,
			self,
			_candidates(),
			kind,
			serial
		)


func _fire_ice_whips() -> void:
	var forward := Vector3(_strike_direction.x, 0.0, _strike_direction.z)
	forward = forward.normalized() if forward.length_squared() > 0.0001 else -global_basis.z
	var origin := global_position
	var host_parent := get_parent() as Node3D
	if is_instance_valid(host_parent):
		Frost.spawn_ice_whip(host_parent, origin, forward, WHIP_MAX_RANGE, 0.0)
	_fire_serial += 1
	fire_stage.emit({
		"cast": _fire_serial,
		"spell": Frost.WHIP,
		"cue": "release",
		"at": origin,
		"forward": forward,
		"reach": WHIP_MAX_RANGE,
	})
	var dmg := _strike_damage() * 1.15
	for victim in _candidates():
		if not _is_hostile(victim):
			continue
		var offset: Vector3 = victim.global_position - origin
		var horiz := Vector3(offset.x, 0.0, offset.z)
		var dist := horiz.length()
		if absf(offset.y) > 2.0 or dist > WHIP_MAX_RANGE + 0.55:
			continue
		if dist > 0.65 and horiz.normalized().dot(forward) < 0.42:
			continue
		if DemonFireScript.cover_clips(self, get_aim_position(), victim.global_position + Vector3.UP * 0.9):
			continue
		attacked.emit(self, dmg, victim)
		if alive:
			Frost.apply_cold(victim, 2, kind, self)


func _ground_below(from: Vector3) -> Vector3:
	if not is_inside_tree():
		return from
	var ray := PhysicsRayQueryParameters3D.create(from + Vector3.UP * 0.45, from - Vector3.UP * 5.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	return Vector3(hit.position) if not hit.is_empty() else from


func _mark(event: Dictionary) -> void:
	_fire_serial += 1
	event["cast"] = _fire_serial
	event["cue"] = "release"
	_hazard = Frost.draw_mark(self, event)
	fire_stage.emit(event)


func _end_mark() -> void:
	Fx.retire(_hazard)
	_hazard = null
	fire_stage.emit({"cast": _fire_serial, "spell": Frost.WAKE, "cue": "end"})
