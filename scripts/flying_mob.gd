extends "res://scripts/devil_mob.gd"
## Flight specializes the shared mob's movement and casting hooks only. Health,
## perception, authority, difficulty, hit feedback, snapshots and corpse lifetime
## remain the same controller used by the other enemy families.

const FlyingVisual = preload("res://scripts/flying_mob_visual.gd")
const FlyingSpell = preload("res://scripts/flying_spell.gd")
const GrimoireSpell = preload("res://scripts/grimoire_spell.gd")
const RELEASE := 0.5
const CAST_SECONDS := 1.2
const SPRAY_MIN := 0.3
const SPRAY_MAX := 2.0
const BOSS_SPRAY_MIN := 2.5
const BOSS_SPRAY_MAX := 4.0
const SPRAY_RECOVER := 0.35
const BAT_ATTACK_RATE := 0.5
const BAT_FLIGHT_RATE := 0.52
const FLIGHT_CLEARANCE := 1.1
const HOLD_FAR := 14.0
const ZIG_PERIODS := [0.75, 0.95, 0.82, 1.05, 0.70, 0.90]
const FLYING_PROFILES := {
	"cursed_grimoire": {
		"display": "Cursed grimoire", "kind": 94,
		"health": 48.0, "damage": 10.0, "reach": 17.0,
		"walk_speed": 2.0, "run_speed": 4.5, "orbit": 11.0,
		"sight": 32.0, "gold": 12, "radius": 0.32, "height": 1.0, "aim": 0.62,
		"windup": 0.5, "strike": 0.24, "recover": 0.46,
		"cooldown": 2.8, "lunge": 0.0, "turn": 9.0,
		"behaviour": "flyer", "strafe": 1.0, "blood": 0.3,
		"packed": false, "roam": 5.0,
	},
	"screech_bat": {
		"display": "Screech bat", "kind": 95,
		"health": 38.0, "damage": 7.0, "reach": 16.0,
		"walk_speed": 3.0 * BAT_FLIGHT_RATE, "run_speed": 6.8 * BAT_FLIGHT_RATE, "orbit": 11.0,
		# At 5× boss size the radius still fits the 2.1 m steering probe.
		"sight": 32.0, "gold": 10, "radius": 0.42, "height": 1.12, "aim": 0.59,
		"windup": 0.5, "strike": 0.24, "recover": SPRAY_RECOVER,
		"cooldown": 1.5 / BAT_ATTACK_RATE, "lunge": 0.0, "turn": 14.0,
		"behaviour": "flyer", "strafe": 1.0, "blood": 0.65,
		"packed": false, "roam": 6.0,
	},
}

var boss := false
## Authority chooses once per attack; fixtures may set either exact boundary.
## Presentation reads CAST/state time, never this random duration.
var spray_duration := 0.0
var _next_spray_at := RELEASE
## World-space destination, refreshed around the live quarry every 1.5–2.5 s.
var flight_goal := Vector3.ZERO
var flight_goal_left := 0.0
var _flight_high := false
var _round := 0
var _zig_time := 0.0
var _zig_index := 0
var _ground_y := 0.0
var _floor_query := PhysicsRayQueryParameters3D.new()
var _volleys: Dictionary = {}
## A book owns every selected spell until its terminal cue, including effects
## surviving the opening that launched them. Sonar groups stay bat-only.
var _book_pending: Array[int] = []
var _book_active: Dictionary = {}

func _init() -> void:
	mob_id = "cursed_grimoire"

func _profiles() -> Dictionary:
	return FLYING_PROFILES

func _group_name() -> String:
	return "flying_mobs"

func _node_prefix() -> String:
	return "Flying_"

func _visual_script():
	return FlyingVisual

func voice_id() -> String:
	return "screech_bat" if mob_id == "screech_bat" else "the_lich"

func _ready() -> void:
	super()
	if mob_id == "screech_bat":
		_steering.require_support = false
	floor_snap_length = 0.0
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	_floor_query.collision_mask = 1
	_ground_y = home.y
	if not replica:
		place_in_flight(home)

static func rank_size(species: String, is_boss: bool) -> float:
	return (5.0 if species == "screech_bat" else 3.0) if is_boss else RankBody.size(false)

func apply_rank(is_boss: bool) -> void:
	if not is_node_ready():
		await ready
	boss = is_boss
	var size := rank_size(mob_id, boss)
	var ratio := size / _rank_size
	var pace_ratio := RankBody.pace(boss) / _rank_pace
	_rank_size = size
	_rank_pace = RankBody.pace(boss)
	_rank_power = 1.0 if boss else RankBody.power(false)
	# Director owns health; authored boss shots already carry their larger hit.
	# Range and the dodgeable release cue never scale with the visual's size.
	RankBody.resize_capsule(_collision, ratio)
	for key in ["height", "radius", "aim"]:
		profile[key] = float(profile[key]) * ratio
	for key in ["walk_speed", "run_speed"]:
		profile[key] = float(profile[key]) * pace_ratio
	_set_rank_visual(size)

func flight_clearance() -> float:
	return maxf(FLIGHT_CLEARANCE, 0.4 * _rank_size)

func place_in_flight(at: Vector3) -> void:
	home = at
	_ground_y = at.y
	global_position = at + Vector3.UP * flight_clearance()
	velocity = Vector3.ZERO
	flight_goal = global_position
	flight_goal_left = 0.0

func get_aim_position() -> Vector3:
	return global_position + Vector3.UP * float(profile.get("aim", 0.6))

func _throw_point() -> Vector3:
	_visual.set_combat(state, _state_time)
	_visual._animate(0.0)
	return head_hitbox_center()

func _charge_reach() -> float:
	return HOLD_FAR

func _wave_weapon_in_range(distance: float) -> bool:
	return distance <= HOLD_FAR

func _circle(_delta: float, _distance: float, direction: Vector3) -> void:
	_face_intent = direction
	# Flight continues through the tell, sustained spray and recovery; the shared
	# senses and budgeted brain still decide whether an attack may start.
	_move_intent = direction
	_move_speed = float(profile.run_speed)

func _cooldown_seconds() -> float:
	var seconds := super()
	return seconds * (3.5 / 2.8) if mob_id == "cursed_grimoire" and boss else seconds


func _cast_step(distance: float, direction: Vector3) -> void:
	if replica or not alive or resting or dormant or _rite_held or state != "CIRCLE" or _attack_cooldown > 0.0 \
			or distance > float(profile.reach) or not is_instance_valid(_target) \
			or not _senses.seen or not _is_hostile(_target) or _target.get("downed") == true:
		return
	var aim := _target.global_position + Vector3.UP
	if _target.has_method("get_aim_position"):
		aim = _target.get_aim_position()
	var origin := _throw_point()
	if DemonFireScript.cover_clips(self, origin, aim):
		return
	var ground: Dictionary = {}
	var pool: Array[String] = []
	if mob_id == "cursed_grimoire":
		_floor_query.from = aim + Vector3.UP * 0.25
		_floor_query.to = aim - Vector3.UP * 64.0
		ground = get_world_3d().direct_space_state.intersect_ray(_floor_query)
		if not ground.is_empty() and (Vector3(ground.normal).y < 0.5 \
				or DemonFireScript.cover_clips(self, origin, Vector3(ground.position) + Vector3.UP * 0.12)):
			ground.clear()
		pool = GrimoireSpell.eligible(origin.distance_to(aim), not ground.is_empty())
		if pool.has("ember_rain") and origin.distance_to(Vector3(ground.position)) > float(DemonFireScript.SPELLS.ember_rain.range):
			pool.erase("ember_rain")
		if pool.is_empty():
			return
	_cast_aim = aim
	_cast_facing = direction
	_cast_spell = FlyingSpell.SOUNDWAVE if mob_id == "screech_bat" else "grimoire_volley"
	_cast_left = RELEASE
	_round = 0
	if mob_id == "screech_bat":
		spray_duration = _rng.randf_range(BOSS_SPRAY_MIN, BOSS_SPRAY_MAX) if boss \
			else _rng.randf_range(SPRAY_MIN, SPRAY_MAX)
		_next_spray_at = RELEASE
	profile["cast_windup"] = RELEASE
	_enter("CAST")
	_attack_cooldown = _cooldown_seconds()
	if mob_id == "cursed_grimoire":
		_begin_book(origin, ground, pool)

func _begin_book(origin: Vector3, ground: Dictionary, pool: Array[String]) -> void:
	var count := mini(pool.size(), _rng.randi_range(4, 6) if boss else _rng.randi_range(2, 3))
	var selected: Array[String] = []
	var projectiles := 0
	for i in count:
		var index := _rng.randi_range(0, pool.size() - 1)
		var id := pool[index]
		pool.remove_at(index)
		selected.append(id)
		if id != "fire_ray" and id != "ember_rain":
			projectiles += 1
	var power := (1.2 if boss else 0.8) * float(profile.damage) / 10.0 * _rank_power
	var side := Vector3(-_cast_facing.z, 0.0, _cast_facing.x).normalized()
	var projectile := 0
	for i in count:
		var id := selected[i]
		var size := (1.45 if i < ceili(float(count) * 0.5) else 1.0) if boss else 0.8
		var row := GrimoireSpell.row(id, power, size)
		var target := _cast_aim
		if id == "ember_rain":
			target = ground.position
		elif row.shape == "projectile":
			# Separate lanes across the locked player region rather than stacking
			# every projectile on one pixel. The ray remains an exact locked lane.
			var spread := lerpf(-1.1, 1.1, float(projectile) / float(projectiles - 1)) if projectiles > 1 else 0.0
			target += side * (spread + _rng.randf_range(-0.15, 0.15))
			projectile += 1
		_fire_serial += 1
		var serial := _fire_serial
		var packet := {"book": true, "spell": id, "cast": serial, "cue": "begin",
			"at": origin, "origin": origin, "target": target,
			"forward": (target - origin).normalized(), "row": row}
		if not ground.is_empty():
			packet["feet"] = ground.position
		var spell := GrimoireSpell.new()
		spell.configure(self, packet)
		_book_active[serial] = spell
		_book_pending.append(serial)
		spell.stage.connect(_book_stage)
		spell.finished.connect(_book_finished.bind(serial))
		get_parent().add_child(spell)
	# All modules are owned before a begin listener can interrupt the opening.
	SfxScript.field_sound("grimoire_cast", origin, true)
	for serial in _book_pending.duplicate():
		if _book_active.has(serial):
			_book_active[serial].begin()

func _release_book() -> void:
	var origin := _throw_point()
	while not _book_pending.is_empty():
		var serial: int = _book_pending.pop_front()
		if _book_active.has(serial):
			_book_active[serial].release(origin)

func _book_stage(event: Dictionary) -> void:
	fire_stage.emit(event)

func _book_finished(serial: int) -> void:
	_book_pending.erase(serial)
	_book_active.erase(serial)

func _advance_cast(delta: float) -> void:
	if _cast_spell.is_empty():
		return
	if replica or not alive or resting or dormant or state != "CAST" or _rite_held \
			or not is_instance_valid(_target) or not _is_hostile(_target) or _target.get("downed") == true:
		_cancel_cast()
		if alive and state == "CAST" and not _rite_held:
			_enter("CIRCLE")
		return
	_state_time += delta
	_cast_left = maxf(0.0, RELEASE - _state_time)
	if mob_id == "screech_bat":
		var end := RELEASE + spray_duration
		# The interval is half-open: never fire on/after its closing boundary,
		# including a late tick that skipped the remainder of the active window.
		if _state_time < end and _state_time + 0.000001 >= _next_spray_at:
			_release_round()
			if _cast_spell.is_empty() or state != "CAST" or replica:
				return # A release listener may interrupt or kill this body.
			# Schedule from the actual release, not a backlog: a delayed host
			# tick must not flood the arena with several groups at once.
			var interval := _rng.randf_range(0.12, 0.18) if boss else _rng.randf_range(0.10, 0.16)
			_next_spray_at = _state_time + interval / BAT_ATTACK_RATE
		if _state_time + 0.000001 >= end:
			var overshoot := maxf(0.0, _state_time - end)
			_cancel_cast()
			_enter("RECOVER")
			_state_time = overshoot
			if _state_time >= SPRAY_RECOVER:
				_enter("CIRCLE")
		return
	if _round == 0 and _state_time + 0.000001 >= RELEASE:
		_release_book()
		if _cast_spell.is_empty() or state != "CAST":
			return
		_round = 1
	if _state_time >= CAST_SECONDS:
		_cast_spell = ""
		_cast_left = -1.0
		_enter("CIRCLE")

func _release_round() -> void:
	if mob_id == "screech_bat":
		_cast_aim = _target.get_aim_position() if _target.has_method("get_aim_position") \
			else _target.global_position + Vector3.UP
		_cast_facing = _cast_aim - global_position
		_cast_facing.y = 0.0
		_cast_facing = _cast_facing.normalized()
		_face_intent = _cast_facing
	var origin := _throw_point()
	var direction := (_cast_aim - origin).normalized()
	if direction.is_zero_approx():
		direction = -global_basis.z
	var shots: Array[Dictionary] = []
	if mob_id == "screech_bat":
		var yaw := atan2(-direction.x, -direction.z)
		var pitch := asin(clampf(direction.y, -1.0, 1.0))
		# A boss samples all three parts of the old 330-degree fan over time,
		# not twenty-three wavefronts on every release. The rear gap stays open.
		for i in (3 if boss else 1):
			var spread := deg_to_rad(_rng.randf_range(-165.0 + 110.0 * i, -55.0 + 110.0 * i)) \
				if boss else _rng.randf_range(-0.65, 0.65)
			var elevation := clampf(pitch + _rng.randf_range(-0.24, 0.24), -1.2, 1.2)
			var shot_direction := Vector3(-sin(yaw + spread) * cos(elevation),
				sin(elevation), -cos(yaw + spread) * cos(elevation))
			shots.append(_shot(shot_direction, 23.0 if boss else 27.0,
				0.72 if boss else 0.38, 12.0 if boss else float(profile.damage)))
	_fire_serial += 1
	var serial := _fire_serial
	var event := {"cue": "release", "spell": _cast_spell, "cast": serial,
		"at": origin, "shots": shots, "boss": boss}
	var group := FlyingSpell.launch_volley(get_parent() as Node3D, event, self)
	_volleys[serial] = group
	group.finished.connect(_volley_finished.bind(serial, _cast_spell))
	group.echoed.connect(_volley_echo.bind(serial))
	fire_stage.emit(event)

func _shot(direction: Vector3, speed: float, size: float, amount: float) -> Dictionary:
	var power := float(profile.damage) / float(FLYING_PROFILES[mob_id].damage) * _rank_power
	return {"velocity": direction * speed, "radius": size, "damage": amount * power}

func _volley_echo(event: Dictionary, serial: int) -> void:
	if not alive or replica: return
	event["cast"] = serial
	fire_stage.emit(event)

func _volley_finished(serial: int, spell_id: String) -> void:
	_volleys.erase(serial)
	if not replica:
		fire_stage.emit({"cue": "end", "spell": spell_id, "cast": serial, "at": global_position})

func _cancel_cast() -> void:
	_cast_spell = ""
	_cast_left = -1.0
	_round = 0
	_next_spray_at = RELEASE
	_free_tell()
	while not _book_pending.is_empty():
		var serial: int = _book_pending.pop_front()
		if _book_active.has(serial):
			_book_active[serial].cancel()

func _release_fire() -> void:
	super()
	for serial in _book_active.keys():
		if _book_active.has(serial):
			_book_active[serial].cancel()
	_book_active.clear()
	for serial in _volleys.keys():
		var group = _volleys[serial]
		if is_instance_valid(group):
			group.finish()
	_volleys.clear()

func rest(value: bool, nearest: float = INF) -> void:
	if value:
		_release_fire()
		if alive and state == "CAST":
			_enter("CIRCLE")
	super(value, nearest)

func mob_sleep() -> void:
	_release_fire()
	if alive and state == "CAST":
		_enter("CIRCLE")
	super()

func _enter_dead(announce: bool, severed := Vector3.ZERO, damage := 0.0,
		cleaved := Vector3.ZERO) -> void:
	motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	super(announce, severed, damage, cleaved)

func _death_velocity() -> Vector3:
	if mob_id != "screech_bat":
		return Vector3.ZERO
	# The wire already carries the authority's scaled drift. A guest must not
	# scale it again, or substitute its non-simulated local motion measurement.
	if replica:
		return velocity
	var momentum := _achieved_motion * 0.8
	momentum.y = minf(momentum.y, 1.5)
	return momentum

func snapshot() -> Dictionary:
	var data := super()
	if mob_id == "screech_bat" and not alive:
		data.v = velocity
	return data

func fire_damage_source() -> int:
	return kind

func take_damage(amount: float, source_id: int, headshot: bool = false) -> void:
	if not replica:
		super(amount, source_id, headshot)

func _exit_tree() -> void:
	_release_fire()

func _drive(delta: float) -> void:
	if mob_id == "screech_bat":
		if alive and not replica and not resting and not dormant:
			_drive_bat(delta)
		return
	_zig_time += delta
	while _zig_time >= float(ZIG_PERIODS[_zig_index]):
		_zig_time -= float(ZIG_PERIODS[_zig_index])
		_zig_index = (_zig_index + 1) % ZIG_PERIODS.size()
		_strafe_dir = -_strafe_dir
	var desired := _move_intent * _move_speed
	if state == "STAGGER" or _rite_held:
		desired = Vector3.ZERO
	elif is_instance_valid(_target) and state in ["CIRCLE", "CAST", "RECOVER"] \
			and (_senses.seen or wave_pursuit):
		var offset := _target.global_position - global_position
		offset.y = 0.0
		var distance := offset.length()
		var axis := offset / distance if distance > 0.001 else -global_basis.z
		var radial := clampf((distance - float(profile.orbit)) * 2.2,
			-float(profile.run_speed), float(profile.run_speed))
		var tangent := Vector3(-axis.z, 0.0, axis.x)
		var lateral := 1.3 * float(profile.run_speed) / float(FLYING_PROFILES[mob_id].run_speed)
		desired = axis * radial + tangent * lateral * _strafe_dir
		var planar_speed := desired.length()
		if planar_speed > 0.001:
			desired = _steer(desired / planar_speed) * planar_speed
	# Read terrain beneath the body and a short distance ahead. Physics owns
	# the whole body's height; no floating mesh over a grounded hurt capsule.
	var ahead := global_position + desired * 0.18
	_floor_query.from = ahead + Vector3.UP * 0.4
	_floor_query.to = ahead - Vector3.UP * 64.0
	var hit := get_world_3d().direct_space_state.intersect_ray(_floor_query)
	if not hit.is_empty():
		_ground_y = Vector3(hit.position).y
	var clearance := flight_clearance()
	var height := _ground_y + clearance
	_floor_query.from = global_position + Vector3.UP * float(profile.height)
	_floor_query.to = _floor_query.from + Vector3.UP * (clearance + 0.5)
	var ceiling := get_world_3d().direct_space_state.intersect_ray(_floor_query)
	if not ceiling.is_empty():
		height = minf(height, Vector3(ceiling.position).y - float(profile.height) - 0.08)
	var acceleration := 18.0
	velocity.x = move_toward(velocity.x, desired.x, acceleration * delta)
	velocity.z = move_toward(velocity.z, desired.z, acceleration * delta)
	velocity.y = clampf((height - global_position.y) * 6.0, -4.0, 5.0)
	MobLod.slide_at_rate(self, _motion_rate, true)
	_achieved_motion = get_real_velocity()

func _choose_flight_goal() -> void:
	var away := global_position - _target.global_position
	away.y = 0.0
	if away.length_squared() < 0.01:
		away = global_basis.z
	# Cross the quarry's region on long oblique passes instead of reversing
	# tangent every few frames on one hover ring. Alternate real altitude bands.
	var crossing := -away.normalized().rotated(Vector3.UP, _rng.randf_range(-0.95, 0.95))
	flight_goal = _target.global_position + crossing * _rng.randf_range(7.0, 17.0)
	_flight_high = not _flight_high
	flight_goal.y = _target.global_position.y + flight_clearance() \
		+ (_rng.randf_range(1.2, 2.4) if _flight_high else _rng.randf_range(0.0, 0.7))
	flight_goal_left = _rng.randf_range(1.5, 2.5)

func _drive_bat(delta: float) -> void:
	var desired := _move_intent * _move_speed
	var height := _ground_y + flight_clearance()
	if state == "STAGGER" or _rite_held:
		desired = Vector3.ZERO
	elif is_instance_valid(_target) and _target.get("downed") != true \
			and state in ["CIRCLE", "CAST", "RECOVER"] and (_senses.seen or wave_pursuit):
		flight_goal_left -= delta
		if flight_goal_left <= 0.0 or global_position.distance_squared_to(flight_goal) < 4.0:
			_choose_flight_goal()
		var bearing := flight_goal - global_position
		bearing.y = 0.0
		# Reuse the shared, cached body-width obstacle fan, not ground navmesh
		# waypoints that would force a flyer to land before taking a crossing.
		desired = _steer(bearing.normalized()) * float(profile.run_speed)
		if state == "CAST":
			# Give players a clean punish window while the bat winds up its screech.
			desired *= 0.25
		height = flight_goal.y
	var space := get_world_3d().direct_space_state
	var ahead := global_position + desired * 0.25
	# Read both support planes: an ahead probe alone drops clearance while the
	# rear of the capsule is still crossing the lip of a raised deck.
	_floor_query.from = global_position + Vector3.UP * 0.4
	_floor_query.to = _floor_query.from - Vector3.UP * 64.0
	var floor_hit := space.intersect_ray(_floor_query)
	if not floor_hit.is_empty():
		_ground_y = Vector3(floor_hit.position).y
	var floor_height := _ground_y
	_floor_query.from = ahead + Vector3.UP * 0.4
	_floor_query.to = _floor_query.from - Vector3.UP * 64.0
	var ahead_floor := space.intersect_ray(_floor_query)
	if not ahead_floor.is_empty():
		floor_height = maxf(floor_height, Vector3(ahead_floor.position).y)
	height = maxf(height, floor_height + flight_clearance())
	var roof := INF
	for probe in 2:
		var at := global_position if probe == 0 else ahead
		_floor_query.from = at + Vector3.UP * 0.05
		_floor_query.to = Vector3(at.x, maxf(height, at.y) + float(profile.height) + 0.5, at.z)
		var ceiling := space.intersect_ray(_floor_query)
		if not ceiling.is_empty():
			roof = minf(roof, Vector3(ceiling.position).y - float(profile.height) - 0.12)
	height = minf(height, roof)
	var planar_step := 18.0 * BAT_FLIGHT_RATE * delta
	velocity.x = move_toward(velocity.x, desired.x, planar_step)
	velocity.z = move_toward(velocity.z, desired.z, planar_step)
	var climb := clampf((height - global_position.y) * 3.0, -4.5, 4.5) * BAT_FLIGHT_RATE
	velocity.y = move_toward(velocity.y, climb, 12.0 * BAT_FLIGHT_RATE * delta)
	# Brake at measured clearance even while reversing a fast climb or dive.
	velocity.y = clampf(velocity.y, minf(0.0, (floor_height + 0.15 - global_position.y) / delta),
		maxf(0.0, (roof - global_position.y) / delta))
	MobLod.slide_at_rate(self, _motion_rate, true)
	_achieved_motion = get_real_velocity()
