extends "res://scripts/devil_mob.gd"
## Ocular combat extends shared perception, pursuit, authority, movement and death.
## Animation and receipts only describe these decisions; neither can book a hit.

signal brood_released(specs: Array[Dictionary])

const OcularAttack = preload("res://scripts/ocular_attack.gd")
const ACTIONS := ["", "gaze", "stare", "leap", "skewer", "bite"]
const GRAVITY := 18.0
const BABY_RADIUS := 0.145
const BABY_HEIGHT := 0.42
# Mesh-end positions at Skewer .600s; authored metadata attack_contacts_m.
const SKEWER_REACH := 2.5
const NEEDLE_TIP := Vector3(0.30, 0.667, -2.12)
const OCULAR_PROFILES := {
	"ocular_spider": {"display": "Ocular Spider", "kind": 16, "health": 110.0,
		"damage": 13.0, "reach": SKEWER_REACH, "walk_speed": 3.0, "run_speed": 10.0,
		"orbit": 5.0, "sight": 32.0, "gold": 14, "radius": 0.65, "height": 1.9,
		"aim": 1.3, "windup": 0.6, "strike": 0.15, "recover": 0.5,
		"cooldown": 1.6, "lunge": 0.0, "turn": 7.0, "behaviour": "crawler",
		"strafe": 1.0, "blood": 1.1, "packed": false, "roam": 8.0},
	"ocular_spiderling": {"display": "Ocular Spiderling", "kind": 17, "health": 8.0,
		"damage": 3.0, "reach": 0.9, "walk_speed": 3.0, "run_speed": 8.0,
		"orbit": 1.8, "sight": 26.0, "gold": 1, "radius": BABY_RADIUS, "height": BABY_HEIGHT,
		"aim": 0.29, "windup": 0.3, "strike": 0.12, "recover": 0.38,
		"cooldown": 1.2, "lunge": 0.0, "turn": 12.0, "behaviour": "crawler",
		"strafe": 1.6, "blood": 0.2, "packed": true, "roam": 4.0},
}
const TIMINGS := {"gaze": Vector2(0.8, 2.4), "stare": Vector2(0.7, 1.5),
	"leap": Vector2(0.35, 0.55), "skewer": Vector2(0.6, 1.25), "bite": Vector2(0.3, 0.8)}
const COOLDOWNS := {"gaze": 8.5, "stare": 10.0, "leap": 5.5, "skewer": 3.5, "bite": 1.2}
var egg_sac := false
var brood_count := 0
var brood_scale := 1.0
var ocular_seed := 1
var stare_seconds := 1.25
var _action := ""
var _action_time := 0.0
var _action_serial := 0
var _revision := 0
var _released := false
var _contacted := false
var _heading := Vector3.FORWARD
var _locked := Vector3.ZERO
var _beam_end := Vector3.ZERO
var _tick_left := 0.0
var _cooldowns: Dictionary = {}
var _airborne := false
var _landing_time := -1.0
var _launch := Vector3.ZERO
var _launch_delay := 0.0
var _newborn_launch := false
var _brood_sent := false
var _death_sent := false
var _fx: Node3D
var _trails: Array[Dictionary] = []
var _trail_tick := 0.0
var _gaze_tail := false

func _init() -> void:
	mob_id = "ocular_spider"

func configure(spec: Dictionary) -> void:
	mob_id = str(spec.get("species", "ocular_spider"))
	ocular_seed = int(spec.get("seed", 1))
	egg_sac = bool(spec.get("egg_sac", false)) and mob_id == "ocular_spider"
	brood_count = clampi(int(spec.brood_count), 20, 50) if spec.has("brood_count") else 0
	_launch = spec.get("launch", Vector3.ZERO)
	_launch_delay = maxf(0.0, float(spec.get("launch_delay", 0.0)))
	_newborn_launch = mob_id == "ocular_spiderling" and not _launch.is_zero_approx()

func _profiles() -> Dictionary: return OCULAR_PROFILES
func _group_name() -> String: return "ocular_mobs"
func _node_prefix() -> String: return "Ocular_"
func _visual_script(): return preload("res://scripts/ocular_mob_visual.gd")
func voice_id() -> String: return "ocular"
func _eye_height() -> float: return float(profile.get("aim", 1.3))
func _contact_range() -> float: return float(profile.reach)
func _charge_reach() -> float: return 5.0 if _baby() else 16.0
func _baby() -> bool: return mob_id == "ocular_spiderling"

func _ready() -> void:
	super._ready()
	_rng.seed = ocular_seed
	max_slides = 4
	floor_snap_length = 0.15 if _baby() else 0.35
	_visual.set_variant(egg_sac)
	if _newborn_launch and not replica:
		# Registered but not targetable until this exit's staggered launch.
		visible = _launch_delay <= 0.0
		if _launch_delay > 0.0: collision_layer = 0

func _apply_shown() -> void:
	super._apply_shown()
	if _newborn_launch and _launch_delay > 0.0: hide()

func _wave_weapon_in_range(distance: float) -> bool:
	return distance <= _charge_reach() and not DemonFireScript.cover_clips(self, get_aim_position(), _aim(_target))

func _think(delta: float) -> void:
	if _action != "" or _newborn_launch or _airborne:
		return
	super._think(delta)

func _circle(delta: float, distance: float, direction: Vector3) -> void:
	if not _senses.seen:
		_hunt(delta)
		return
	if _attack_cooldown <= 0.0 and is_on_floor():
		var choices: Array[String] = []
		if _baby():
			if distance <= 0.95: choices.append("bite")
			elif distance >= 2.0 and distance <= 5.0: choices.append("leap")
		else:
			if distance >= 9.0 and distance <= 14.0: choices.append("leap")
			if distance >= 3.0 and distance <= 16.0: choices.append("gaze")
			if distance <= 8.0: choices.append("stare")
			if distance <= SKEWER_REACH: choices.append("skewer")
			if distance <= 1.65: choices.append("bite")
		for action in choices:
			if float(_cooldowns.get(action, 0.0)) <= 0.0 and begin_ocular_attack(action, _target): return
	_move_intent = _steer(direction, _target.global_position)
	_move_speed = float(profile.run_speed) if distance > float(profile.reach) else float(profile.walk_speed)
	_face_intent = direction

## Explicit action entry also used by deterministic combat rehearsals. It keeps
## every authority, membership, floor and cover gate of the normal picker.
func begin_ocular_attack(action: String, victim: CharacterBody3D) -> bool:
	if replica or not alive or resting or dormant or _rite_held or _newborn_launch or _airborne:
		return false
	if _action != "" or state == "STAGGER" or not TIMINGS.has(action): return false
	if not MobSenses.can_target(victim) or not _eligible(victim): return false
	if _baby() and action not in ["bite", "leap"]: return false
	if not is_on_floor() or DemonFireScript.cover_clips(self, get_aim_position(), _aim(victim)): return false
	var offset := victim.global_position - global_position
	var distance := Vector2(offset.x, offset.z).length()
	var reach := {"gaze": 16.0, "stare": 8.0, "leap": 5.0 if _baby() else 14.0,
		"skewer": SKEWER_REACH, "bite": 0.95 if _baby() else 1.65}
	if distance > float(reach[action]): return false
	if action == "leap" and distance < (1.5 if _baby() else 9.0): return false
	_target = victim
	_heading = Vector3(offset.x, 0.0, offset.z).normalized()
	if _heading.is_zero_approx(): _heading = -global_basis.z
	_locked = victim.global_position - _heading * (0.35 if _baby() else 1.0)
	if action == "leap":
		var ground := _floor_at(_locked + Vector3.UP * 1.5, 5.0)
		if ground.is_empty(): return false
		_locked = ground.position
		var apex := 1.0 if _baby() else 3.5
		var vy := sqrt(2.0 * GRAVITY * apex)
		var rise := _locked.y - global_position.y
		if rise >= apex: return false
		var flight := (vy + sqrt(vy * vy - 2.0 * GRAVITY * rise)) / GRAVITY
		_launch = Vector3((_locked.x - global_position.x) / flight, vy, (_locked.z - global_position.z) / flight)
	_action = action
	_action_time = 0.0
	_state_time = 0.0
	state = "CAST"
	_action_serial += 1
	_revision = 0
	_released = false
	_contacted = false
	_landing_time = -1.0
	_tick_left = 0.0
	_trail_tick = 0.0
	_cooldowns[action] = float(COOLDOWNS[action])
	_face_intent = _heading
	_move_intent = Vector3.ZERO
	_move_speed = 0.0
	velocity.x = 0.0
	velocity.z = 0.0
	profile["cast_windup"] = float(TIMINGS[action].x)
	_sign("begin", action)
	if action in ["gaze", "stare"]:
		SfxScript.play("ocular_gaze", get_aim_position())
	elif action in ["skewer", "bite"]:
		SfxScript.play("ocular_chitter", get_aim_position())
	return true

func _advance_strike(delta: float) -> void:
	if replica or resting or dormant or not alive: return
	for key in _cooldowns: _cooldowns[key] = maxf(0.0, float(_cooldowns[key]) - delta)
	_advance_trails(delta)
	if _action == "":
		super._advance_strike(delta)
		return
	_action_time += delta
	_state_time = _action_time
	var timing: Vector2 = TIMINGS[_action]
	if not _released and _action_time >= timing.x:
		_released = true
		_sign("release", _action)
		if _action == "leap":
			SfxScript.play("ocular_leap", global_position)
			velocity = _launch
			_airborne = true
		else:
			_contacted = true
			match _action:
				"stare": _stare()
				"skewer": _melee(SKEWER_REACH, 0.88, 16.0, false)
				"bite": _melee(0.95 if _baby() else 1.65, 0.55, 3.0 if _baby() else 10.0, true)
			if _action == "": return # A real parry interrupted the strike.
	if _action == "gaze" and _released and _action_time < timing.y:
		_track_gaze(delta)
	if _action == "leap":
		if _landing_time >= 0.0:
			_landing_time += delta
			if _landing_time >= timing.y: _finish_action()
	elif _action_time >= timing.y:
		_finish_action()

func _drive(delta: float) -> void:
	if _newborn_launch:
		_launch_delay -= delta
		if _launch_delay > 0.0:
			_achieved_motion = Vector3.ZERO
			return
		_newborn_launch = false
		collision_layer = 2
		visible = true
		velocity = _launch
		_airborne = true
	if not _airborne:
		super._drive(delta)
		return
	# A single swept capsule, with gravity and slide contacts. No arc teleport,
	# air steering, target correction, or timer-generated landing is possible.
	# Slow the arc's own clock, not its range or landing point.
	velocity.y -= GRAVITY * delta * _motion_rate
	MobLod.slide_at_rate(self, _motion_rate, true)
	_achieved_motion = get_real_velocity()
	if is_on_ceiling() and velocity.y > 0.0: velocity.y = 0.0
	if is_on_floor() and velocity.y <= 0.0:
		_airborne = false
		velocity = Vector3.ZERO
		if _action == "leap" and not _contacted:
			_contacted = true
			_landing_time = 0.0
			_locked = global_position
			_sign("contact", "leap")
			if not _baby(): _landing_blast()

func _eligible(victim) -> bool:
	return is_instance_valid(victim) and (targets.has(victim) or victim == player) and _is_hostile(victim) \
		and victim.get("downed") != true and not victim.is_queued_for_deletion()

func _aim(victim) -> Vector3:
	if not is_instance_valid(victim): return global_position
	return victim.get_aim_position() if victim.has_method("get_aim_position") else victim.global_position + Vector3.UP

func _ocular_damage_scale() -> float:
	return _rank_power * float(profile.damage) / float(OCULAR_PROFILES[mob_id].damage)

func _eye_muzzle() -> Vector3:
	# Eye center is z=-.15, radius .65. Start just outside the wet pupil,
	# without changing the body's aim/head-zone contract used by incoming hits.
	var center := get_aim_position()
	var forward := -global_basis.z.normalized()
	var pupil := center + forward * (0.82 * (0.22 if _baby() else 1.0) * _rank_size)
	var query := PhysicsRayQueryParameters3D.create(center, pupil, 1)
	query.hit_from_inside = true
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return Vector3(hit.position) - forward * 0.02 if not hit.is_empty() else pupil

func _status(victim, id: String, seconds: float, magnitude: float) -> void:
	if not replica and _eligible(victim) and victim.has_method("apply_hostile_status"):
		victim.apply_hostile_status(id, seconds, magnitude, fire_damage_source())

func _melee(reach: float, facing: float, damage: float, poison: bool) -> void:
	if _action == "skewer": _heading = -global_basis.z.normalized()
	_locked = get_aim_position() + _heading * reach
	_sign("contact", _action)
	if not _eligible(_target): return
	var offset: Vector3 = _target.global_position - global_position
	var flat := Vector3(offset.x, 0.0, offset.z)
	if flat.length() > reach or absf(offset.y) > (0.85 if _baby() else 1.7): return
	if flat.length_squared() > 0.01 and flat.normalized().dot(_heading) < facing: return
	if DemonFireScript.cover_clips(self, get_aim_position(), _aim(_target)): return
	if _action == "skewer" and not _needle_touches(): return
	var before := float(_target.get("health"))
	var outcome := CombatScript.DEFENSE_NONE
	if _target.has_method("note_attacker"): _target.note_attacker(self)
	if _target.has_method("receive_melee"):
		outcome = int(_target.receive_melee(damage * _ocular_damage_scale(), fire_damage_source(), global_position))
	elif _target.has_method("take_damage"):
		_target.take_damage(damage * _ocular_damage_scale(), fire_damage_source())
	if outcome == CombatScript.DEFENSE_PARRY: stagger(CombatScript.PARRY_STAGGER)
	if poison and outcome == CombatScript.DEFENSE_NONE and float(_target.get("health")) < before:
		_status(_target, "poison", 3.0 if _baby() else 5.0, (0.8 if _baby() else 2.0) * _ocular_damage_scale())

func _needle_points() -> PackedVector3Array:
	var points := PackedVector3Array()
	var side := _heading.cross(Vector3.UP)
	for sign_value: float in [-1.0, 1.0]:
		var start := global_position + side * NEEDLE_TIP.x * sign_value + _heading * 0.85 + Vector3.UP * 1.3
		var tip := global_position + side * NEEDLE_TIP.x * sign_value - _heading * NEEDLE_TIP.z + Vector3.UP * NEEDLE_TIP.y
		var query := PhysicsRayQueryParameters3D.create(start, tip, 1)
		query.hit_from_inside = true
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		points.append(start)
		points.append(hit.position if not hit.is_empty() else tip)
	return points

func _needle_touches() -> bool:
	var radius := _quarry_radius()
	var height := _target_capsule.height if _target_capsule != null else 1.8
	var points := _needle_points()
	var center := _target.global_position
	for index in [0, 2]:
		var start := points[index]
		var end := points[index + 1]
		var flat := Vector2(end.x - start.x, end.z - start.z)
		if flat.length_squared() < 0.0001: continue
		var offset := Vector2(center.x - start.x, center.z - start.z)
		var along := clampf(offset.dot(flat) / flat.length_squared(), 0.0, 1.0)
		var needle := start.lerp(end, along)
		var capsule := Vector3(center.x, clampf(needle.y, center.y + radius, center.y + height - radius), center.z)
		if needle.distance_squared_to(capsule) <= pow(radius + 0.08, 2) \
				and not DemonFireScript.cover_clips(self, needle, capsule): return true
	return false

func _stare() -> void:
	_sign("contact", "stare")
	for victim in _candidates():
		if not _eligible(victim): continue
		var offset: Vector3 = victim.global_position - global_position
		var flat := Vector3(offset.x, 0.0, offset.z)
		if flat.length() > 8.0 or absf(offset.y) > 2.0: continue
		if flat.length_squared() > 0.01 and flat.normalized().dot(_heading) < 0.5: continue
		var facing: Vector3 = -victim.global_basis.z
		var rig = victim.get("rig")
		if is_instance_valid(rig): facing = -rig.global_basis.z
		if facing.normalized().dot(_aim(victim).direction_to(get_aim_position())) < 0.5: continue
		if DemonFireScript.cover_clips(self, get_aim_position(), _aim(victim)): continue
		_status(victim, "petrify", clampf(stare_seconds, 0.5, 3.0), 0.0)

func _landing_blast() -> void:
	for victim in _candidates():
		if not _eligible(victim): continue
		var offset: Vector3 = victim.global_position - global_position
		if Vector2(offset.x, offset.z).length() > 2.2 or absf(offset.y) > 0.9: continue
		if DemonFireScript.cover_clips(self, global_position + Vector3.UP * 0.2, _aim(victim)): continue
		DemonFireScript.wound(victim, 14.0 * _ocular_damage_scale(), self, offset.normalized())

func _gaze_endpoint(origin: Vector3) -> Vector3:
	var endpoint := origin + _heading * 16.0
	var query := PhysicsRayQueryParameters3D.create(origin, endpoint, 1)
	query.hit_from_inside = true
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return hit.position if not hit.is_empty() else endpoint

func _track_gaze(delta: float) -> void:
	var origin := _eye_muzzle()
	if _eligible(_target):
		var desired := origin.direction_to(_aim(_target))
		var angle := _heading.angle_to(desired)
		if angle > 0.0001: _heading = _heading.slerp(desired, minf(1.0, delta * 0.85 / angle)).normalized()
	_face_intent = Vector3(_heading.x, 0.0, _heading.z).normalized()
	_tick_left -= delta
	if _tick_left > 0.0: return
	_tick_left += 0.12
	_beam_end = _gaze_endpoint(origin)
	var length := origin.distance_to(_beam_end)
	for victim in _candidates():
		if not _eligible(victim): continue
		var aim := _aim(victim)
		var along := (aim - origin).dot(_heading)
		if along < 0.0 or along > length: continue
		if aim.distance_to(origin + _heading * along) > 0.48: continue
		if DemonFireScript.cover_clips(self, origin, aim): continue
		var before := float(victim.get("health"))
		DemonFireScript.wound(victim, 1.8 * _ocular_damage_scale(), self, _heading)
		if float(victim.get("health")) < before: _status(victim, "corrosion", 4.0, 0.35)
	# Ground is queried below the clipped line, never stamped through a wall or
	# onto a guessed y=0 plane. Missing terrain leaves a genuine gap in the trail.
	for index in range(1, ceili(length) + 1):
		var point := origin + _heading * minf(float(index), length)
		var ground := _floor_at(point, 2.5)
		if ground.is_empty(): continue
		var found := false
		for trail in _trails:
			if Vector3(trail.at).distance_squared_to(ground.position) < 0.45:
				trail.left = 2.0
				found = true
				break
		if not found and _trails.size() < OcularAttack.MAX_TRAILS:
			_trails.append({"at": ground.position, "normal": ground.normal, "left": 2.0})
	_sign("contact", "gaze")

func _advance_trails(delta: float) -> void:
	if _trails.is_empty(): return
	for index in range(_trails.size() - 1, -1, -1):
		_trails[index].left = float(_trails[index].left) - delta
		if float(_trails[index].left) <= 0.0: _trails.remove_at(index)
	_trail_tick -= delta
	if _trail_tick <= 0.0:
		_trail_tick += 0.4
		for victim in _candidates():
			if not _eligible(victim): continue
			for trail in _trails:
				var offset: Vector3 = victim.global_position - Vector3(trail.at)
				if absf(offset.y) > 0.45 or Vector2(offset.x, offset.z).length() > 0.66: continue
				if DemonFireScript.cover_clips(self, Vector3(trail.at) + Vector3.UP * 0.1, _aim(victim)): continue
				DemonFireScript.wound(victim, 2.5 * _ocular_damage_scale(), self)
				break # Overlapping strips are one burning corridor, not stacked damage.
		if _gaze_tail: _sign("contact", "gaze")
	if _trails.is_empty() and _gaze_tail:
		_sign("end", "gaze")
		_gaze_tail = false

func _floor_at(from: Vector3, depth: float) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, from - Vector3.UP * depth, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty() and Vector3(hit.normal).dot(Vector3.UP) >= cos(floor_max_angle): return hit
	return {}

func _finish_action() -> void:
	var previous := _action
	_action = ""
	_gaze_tail = previous == "gaze" and not _trails.is_empty()
	if _gaze_tail: _sign("contact", previous)
	else: _sign("end", previous)
	_attack_cooldown = 2.2 if previous == "gaze" else (0.8 if _baby() else 1.1)
	_enter("CIRCLE")

func _cancel_cast() -> void:
	if _action != "" or _gaze_tail: _sign("cancel", _action if _action != "" else "gaze")
	if _newborn_launch:
		_newborn_launch = false
		_launch_delay = 0.0
		_launch = Vector3.ZERO
		if not replica: collision_layer = 2
		_apply_shown()
	_action = ""
	_gaze_tail = false
	_trails.clear()
	_contacted = true
	_move_speed = 0.0
	_move_intent = Vector3.ZERO
	if state == "CAST": _enter("CIRCLE")
	super._cancel_cast()

func mob_sleep() -> void:
	_cancel_cast()
	super.mob_sleep()

func _sign(cue: String, action: String) -> void:
	if replica: return
	_revision += 1
	var muzzle := _eye_muzzle()
	if action == "gaze" and cue == "release": _beam_end = _gaze_endpoint(muzzle)
	var target := _beam_end if action == "gaze" and cue != "begin" else _locked
	var life := 0.45
	if cue == "begin": life = float(TIMINGS[action].x)
	elif action == "leap" and cue == "release": life = 4.0
	elif action == "death": life = 0.85
	elif action == "gaze": life = 0.6
	var size := 0.22 if _baby() else _rank_size
	var event := {"cue": cue, "cast": _action_serial, "spell": "ocular_" + action,
		"revision": _revision, "at": muzzle, "feet": global_position,
		"target": target, "forward": _heading, "life": life,
		"size": size, "sac": egg_sac,
		"radius": (2.2 if action == "leap" else (8.0 if action == "stare" else 1.0)) * size,
		"beam_active": _action == "gaze" and _released, "trails": _trails.duplicate(true)}
	if action == "skewer" and cue in ["release", "contact"]: event["needles"] = _needle_points()
	if is_instance_valid(_fx) and not _fx.is_queued_for_deletion(): _fx.apply_receipt(event, 0.0)
	elif cue not in ["end", "cancel"]: _fx = OcularAttack.mirror(get_parent(), event)
	fire_stage.emit(event)

func _advance_presentation() -> void:
	super._advance_presentation()
	if not is_instance_valid(_visual) or _present_band > 1: return
	profile["ocular_landed"] = _action == "leap" and _landing_time >= 0.0
	var action := _action
	var elapsed := _state_time if replica else _action_time
	if action == "leap" and _landing_time >= 0.0: elapsed = _state_time if replica else _landing_time
	if action == "":
		var motion: Vector3 = velocity if replica else _achieved_motion
		var speed := Vector2(motion.x, motion.z).length()
		action = "hit" if state == "STAGGER" else ("run" if speed > 4.0 else ("walk" if speed > 0.2 else "idle"))
		elapsed = _state_time
	_visual.set_action(action, elapsed, _airborne if not replica else not _replica_grounded)

func snapshot() -> Dictionary:
	var row := super.snapshot()
	var packed: Vector4 = row.x
	packed.w = ACTIONS.find(_action)
	if _action == "leap" and _landing_time >= 0.0:
		packed.w += 8.0
		row.t = _landing_time
	if _newborn_launch and _launch_delay > 0.0: packed.w += 16.0
	row.x = packed
	return row

func _apply_subclass_pose(row: Dictionary, _admission: bool) -> void:
	var packed: Vector4 = row.get("x", Vector4.ZERO)
	var action_index := int(packed.w) & 7
	_action = ACTIONS[clampi(action_index, 0, ACTIONS.size() - 1)] if str(row.s) == "CAST" else ""
	_action_time = float(row.t)
	_landing_time = _action_time if _action == "leap" and (int(packed.w) & 8) != 0 else -1.0
	_newborn_launch = (int(packed.w) & 16) != 0
	_launch_delay = 1.0 if _newborn_launch else 0.0

func apply_snapshot(row: Dictionary, tick: int = -1) -> void:
	if _obsolete_sample(tick):
		return
	var packed: Vector4 = row.get("x", Vector4.ZERO)
	_newborn_launch = (int(packed.w) & 16) != 0
	_launch_delay = 1.0 if _newborn_launch else 0.0
	super.apply_snapshot(row, tick)

func _enter_dead(announce: bool, severed := Vector3.ZERO, damage := 0.0, cleaved := Vector3.ZERO) -> void:
	if _death_sent: return
	_death_sent = true
	_cancel_cast()
	_visual.set_variant(false)
	if not replica and announce:
		_action_serial += 1
		_sign("contact", "death")
		# This finite burst belongs to the field, not to the corpse's lifetime.
		_fx = null
		if egg_sac and not _baby() and not _brood_sent:
			_brood_sent = true
			brood_released.emit(_brood_specs())
	super._enter_dead(announce, severed, damage, cleaved)

func _brood_specs() -> Array[Dictionary]:
	var specs: Array[Dictionary] = []
	var count := brood_count if brood_count > 0 else _rng.randi_range(20, 50)
	count = roundi(count * brood_scale)
	var shape := CapsuleShape3D.new()
	shape.radius = BABY_RADIUS
	shape.height = BABY_HEIGHT
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.collision_mask = 1
	query.margin = 0.015
	var exits: Array[Vector3] = []
	# Finite search of the mother's occupied, world-clear capsule and its nearby
	# floor. Safe exits can be reused on staggered launch clocks in narrow rooms.
	for index in 97:
		var radius := 0.0 if index == 0 else 0.22 + 1.6 * sqrt(float(index) / 96.0)
		var angle := float(index) * 2.39996323
		var point := global_position + Vector3(cos(angle) * radius, 1.0, sin(angle) * radius)
		var ground := _floor_at(point, 5.0)
		if ground.is_empty(): continue
		point = Vector3(ground.position) + Vector3.UP * 0.025
		if DemonFireScript.cover_clips(self, get_aim_position(), point + Vector3.UP * 0.2): continue
		query.transform = Transform3D(Basis.IDENTITY, point + Vector3.UP * BABY_HEIGHT * 0.5)
		if get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty(): exits.append(point)
	# An airborne mother can die over a pit: the interior of her clear capsule
	# is a physical falling start, not an invented floor or a discarded brood.
	if exits.is_empty():
		for index in 5:
			var point := global_position + Vector3.UP * (0.05 + float(index) * 0.22)
			query.transform = Transform3D(Basis.IDENTITY, point + Vector3.UP * BABY_HEIGHT * 0.5)
			if get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty(): exits.append(point)
	assert(not exits.is_empty(), "A live mother capsule must contain a world-clear newborn start")
	for index in count:
		var slot := index % exits.size()
		var angle := float(index) * 2.39996323 + float(posmod(ocular_seed, 997)) * 0.01
		var speed := 2.5 + float(index % 4) * 0.45
		specs.append({"kind": "ocular", "species": "ocular_spiderling",
			"seed": ocular_seed * 131 + index + 1, "at": exits[slot],
			"launch": Vector3(cos(angle) * speed, 3.5 + float(index % 3) * 0.4, sin(angle) * speed),
			"launch_delay": float(index / exits.size()) * 0.12, "egg_sac": false})
	return specs

func _exit_tree() -> void:
	if is_instance_valid(_fx): _fx.queue_free()
