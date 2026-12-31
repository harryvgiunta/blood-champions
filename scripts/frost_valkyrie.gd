extends "res://scripts/flying_mob.gd"
## Aerial frost lancer of the Pale Gorge. Hovers and banks at mid-range, draws
## back her crystalline ice-lance, and hurls it at the quarry — dealing Cold
## damage on direct hits or pinning into the floor to erupt a temporary
## destructible jagged Ice-Lance Wall barricade.

const Art := preload("res://scripts/frostbound_mob_visual.gd")
const Frost := preload("res://scripts/frost_lance_wall.gd")
const Sfx := preload("res://scripts/audio/sfx.gd")
const Fx := preload("res://scripts/vfx/mesh_vfx.gd")

const VALKYRIE_CAST_SECONDS := 1.25
const LANCE_SPEED := 24.0
const WALL_HP := 36.0
const WALL_LIFE := 8.0
const MAX_ACTIVE_WALLS := 2

const PROFILE := {
	"frost_valkyrie": {
		"display": "Frost Valkyrie", "kind": 116,
		"health": 58.0, "damage": 13.0, "reach": 22.0,
		"walk_speed": 2.7, "run_speed": 4.8, "orbit": 12.5,
		"sight": 36.0, "gold": 13, "radius": 0.45, "height": 2.08, "aim": 1.55,
		"windup": 0.62, "strike": 0.20, "recover": 0.43,
		"cooldown": 4.4, "lunge": 0.0, "turn": 9.0,
		"behaviour": "flyer", "strafe": 1.1, "blood": 0.65,
	},
}

var _active_walls: Array[Node3D] = []


func _init() -> void:
	mob_id = "frost_valkyrie"


func _profiles() -> Dictionary:
	return PROFILE


func _visual_script():
	return Art


func voice_id() -> String:
	return "frost_valkyrie"


func _ready() -> void:
	super()
	_steering.require_support = false
	_attack_cooldown = _rng.randf_range(0.9, 2.6)


func _wave_weapon_in_range(distance: float) -> bool:
	return distance <= float(profile.reach)


func _drive(delta: float) -> void:
	var desired := _move_intent * _move_speed
	if state == "STAGGER" or _rite_held:
		desired = Vector3.ZERO
	elif state in ["CIRCLE", "CAST"] and _senses.seen and is_instance_valid(_target):
		var offset := _target.global_position - global_position
		offset.y = 0.0
		var dist := offset.length()
		var axis := offset / dist if dist > 0.001 else -global_basis.z
		var radial := clampf((dist - float(profile.orbit)) / 4.2, -1.0, 1.0)
		var flank := Vector3(-axis.z, 0.0, axis.x) * _strafe_dir
		var course := (axis * radial + flank * (1.0 - absf(radial) * 0.82)).normalized()
		var speed := float(profile.walk_speed) if state == "CAST" else float(profile.run_speed)
		desired = _steer(course) * speed
	# Sample deck altitude safely without dropping into twin chasm voids.
	var ahead := global_position + desired * 0.16
	_floor_query.from = ahead + Vector3.UP * 1.2
	_floor_query.to = ahead - Vector3.UP * 32.0
	var floor_hit := get_world_3d().direct_space_state.intersect_ray(_floor_query)
	if not floor_hit.is_empty() and Vector3(floor_hit.normal).y >= 0.55:
		_ground_y = Vector3(floor_hit.position).y
	var height := _ground_y + flight_clearance() + (0.85 if state == "CAST" else 0.0)
	_floor_query.from = global_position + Vector3.UP * float(profile.height)
	_floor_query.to = _floor_query.from + Vector3.UP * (flight_clearance() + 0.6)
	var ceiling := get_world_3d().direct_space_state.intersect_ray(_floor_query)
	if not ceiling.is_empty():
		height = minf(height, Vector3(ceiling.position).y - float(profile.height) - 0.10)
	desired.y = clampf((height - global_position.y) * 4.2, -3.2, 3.2)
	velocity = velocity.move_toward(desired, 16.0 * delta)
	MobLod.slide_at_rate(self, _motion_rate, true)
	_achieved_motion = get_real_velocity()


func _cast_step(distance: float, direction: Vector3) -> void:
	if replica or not alive or resting or dormant or _rite_held or state != "CIRCLE" \
			or _attack_cooldown > 0.0 or not _senses.seen or distance > float(profile.reach):
		return
	if not is_instance_valid(_target) or not _is_hostile(_target) or _target.get("downed") == true:
		return
	var target_aim: Vector3 = _target.get_aim_position() if _target.has_method("get_aim_position") \
		else _target.global_position + Vector3.UP
	if DemonFireScript.cover_clips(self, get_aim_position(), target_aim):
		return
	_cast_facing = direction
	_cast_spell = Frost.LANCE
	_cast_left = float(profile.windup)
	profile["cast_windup"] = _cast_left
	_enter("CAST")
	_attack_cooldown = _cooldown_seconds() * _rng.randf_range(0.9, 1.15)
	if DisplayServer.get_name() != "headless":
		_free_tell()
		_cast_tell = Fx.charge(self, _visual.strike_hand_position(), Frost.ICE_CORE, _cast_left)


func _advance_cast(delta: float) -> void:
	if state != "CAST":
		return
	if replica or not alive or resting or dormant or _rite_held \
			or not is_instance_valid(_target) or not _is_hostile(_target) \
			or _target.get("downed") == true:
		_cancel_cast()
		if alive and state == "CAST" and not _rite_held:
			_enter("CIRCLE")
		return
	_state_time += delta
	if _cast_left > 0.15:
		var track := _target.global_position - global_position
		track.y = 0.0
		if track.length_squared() > 0.001:
			_cast_facing = track.normalized()
	if is_instance_valid(_cast_tell):
		_cast_tell.global_position = _visual.strike_hand_position()
	if _cast_left > 0.0:
		_cast_left -= delta
		if _cast_left <= 0.0:
			_free_tell()
			_visual.set_combat(state, _state_time)
			_visual._animate(0.0)
			var hand: Vector3 = _visual.strike_hand_position()
			var aim_pt := _lance_aim_point(hand)
			Sfx.play("lance_throw", hand)
			_fire_serial += 1
			var serial := _fire_serial
			var shot := Frost.Lance.new()
			_volleys[serial] = shot
			shot.finished.connect(_lance_finished.bind(serial))
			shot.wall_spawned.connect(_on_wall_spawned)
			shot.launch(self, hand, aim_pt, serial, _strike_damage(), LANCE_SPEED, WALL_HP, WALL_LIFE, kind)
	if _state_time >= VALKYRIE_CAST_SECONDS:
		_cancel_cast()
		_enter("CIRCLE")


func _lance_aim_point(origin: Vector3) -> Vector3:
	var aim: Vector3 = _target.get_aim_position() if _target.has_method("get_aim_position") \
		else _target.global_position + Vector3.UP * 0.95
	# Subtle lead so moving targets must sidestep while stationary targets take direct hits.
	var flight_t := clampf(origin.distance_to(aim) / LANCE_SPEED, 0.0, 0.45)
	var lead := Vector3(_target.velocity.x, 0.0, _target.velocity.z) * (flight_t * 0.35)
	if lead.length() > 1.8:
		lead = lead.normalized() * 1.8
	return aim + lead


func _lance_finished(serial: int) -> void:
	_volleys.erase(serial)


func _on_wall_spawned(wall: Node3D) -> void:
	_prune_walls()
	_active_walls.append(wall)
	if wall.has_signal("destroyed"):
		wall.destroyed.connect(_on_wall_destroyed, CONNECT_ONE_SHOT)
	while _active_walls.size() > MAX_ACTIVE_WALLS:
		var oldest := _active_walls.pop_front() as Node3D
		if is_instance_valid(oldest) and oldest.has_method("expire_now"):
			oldest.call("expire_now")


func _on_wall_destroyed(wall: Node3D) -> void:
	_active_walls.erase(wall)


func _prune_walls() -> void:
	for i in range(_active_walls.size() - 1, -1, -1):
		if not is_instance_valid(_active_walls[i]) or _active_walls[i].is_queued_for_deletion():
			_active_walls.remove_at(i)


func _retire_walls() -> void:
	for wall in _active_walls.duplicate():
		if is_instance_valid(wall) and wall.has_method("expire_now"):
			wall.call("expire_now")
	_active_walls.clear()


func rest(value: bool, nearest: float = INF) -> void:
	if value:
		_retire_walls()
	super(value, nearest)


func mob_sleep() -> void:
	_retire_walls()
	super()


func _exit_tree() -> void:
	_retire_walls()
	super()
