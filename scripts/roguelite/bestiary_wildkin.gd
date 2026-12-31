extends "res://scripts/forest_mob.gd"
## Practice roster bodies use the existing mob authority, wire format and corpse
## lifecycle. Species/loadout are construction data on BOTH peers, never a path
## from a packet. Only the Cinder pack's footwork needs extra motion states.

const NativeVisual = preload("res://scripts/roguelite/wildkin_visual.gd")
const CinderVisual = preload("res://scripts/roguelite/cinder_pack_visual.gd")
const Arrow = preload("res://scripts/arrow.gd")
const Step = preload("res://scripts/dodge_step.gd")
const Fx = preload("res://scripts/vfx/mesh_vfx.gd")
const Stock = preload("res://scripts/vfx/mesh_vfx_materials.gd")
const Palette = preload("res://scripts/vfx/vfx_palette.gd")
const Ribbon = preload("res://scripts/vfx/flight_ribbon.gd")
const CINDER_ARMS := {
	"claw": ["", 8.0, 1.8], "dagger": ["dagger_iron", 6.0, 1.6],
	"sword": ["sword_short", 11.0, 2.0], "bow": ["bow_recurve", 7.0, 16.0],
}
const LEGACY_PROFILES := {
	"wolf": {"display":"Briar wolf", "kind":0, "health":38.0, "damage":13.0,
		"reach":2.1, "walk_speed":2.0, "run_speed":3.1, "sight":23.0, "gold":0,
		"radius":0.40, "height":0.95, "aim":0.68, "windup":0.60, "strike":0.14,
		"recover":0.76, "cooldown":0.0, "lunge":0.0, "turn":9.0, "blood":1.0,
		"packed":true, "roam":6.0},
	"cinder_devil": {"display":"Cinder devil", "kind":2, "health":24.0,
		"walk_speed":1.8, "run_speed":6.8, "sight":30.0, "gold":0,
		"radius":0.34, "height":2.15, "aim":1.25, "windup":0.30, "strike":0.20,
		"recover":0.30, "cooldown":1.05, "lunge":0.0, "turn":12.0, "blood":1.2,
		"packed":true, "roam":6.0},
}
const WARDEN_EXCHANGE := ["overhead", "slash", "stab"]
const CINDER_MOVES := ["STEP", "SLIDE", "LEAP", "DIVE"]

var weapon := "sword"
var host: Node3D
var shots_fired := 0
var _step: Step
var _maneuver_line := Vector3.ZERO
var _maneuver_time := 0.0
var _maneuver_wait := 0.0
var _leap_attack := false
var _maneuver_fx: Node3D
var _drawn_move := ""
var _maneuver_wake: Ribbon.Streak
var _wake_age := 0.0


func _process(delta: float) -> void:
	super(delta)
	_present_maneuver()
	if is_instance_valid(_maneuver_wake):
		_wake_age += delta
		_maneuver_wake.sample(_maneuver_fx.global_position, _wake_age)


## Read the same movement state on authority and snapshot copies. These
## embers neither move the body nor grant a hit or a new warning delay.
func _present_maneuver() -> void:
	if mob_id != "cinder_devil": return
	var next := state if alive and not culled and not stale and state in CINDER_MOVES else ""
	if next == _drawn_move: return
	var previous := _drawn_move
	_drawn_move = next
	Fx.retire(_maneuver_fx)
	_maneuver_wake = null
	_maneuver_fx = null
	if next.is_empty():
		if not previous.is_empty() and alive and not culled and not stale and state in ["WINDUP", "CIRCLE"]:
			Fx.impact(get_parent(), global_position, Palette.colour("cinder_lance"), 0.7 if previous in ["LEAP", "DIVE"] else 0.35, Vector3.UP, true)
		return
	_maneuver_fx = Node3D.new()
	_maneuver_fx.name = "CinderManeuverVfx"
	add_child(_maneuver_fx)
	_maneuver_fx.position.y = 0.25 if next in ["STEP", "SLIDE"] else 0.65
	var colour := Palette.colour("cinder_lance")
	var line := _maneuver_line if _maneuver_line.length_squared() > 0.001 else -global_basis.z
	Fx.cast(_maneuver_fx, _maneuver_fx.global_position, line, colour)
	var core := Stock.node(_maneuver_fx, "muzzle_burst" if next == "DIVE" else "warped_torus", Stock.material(colour), "ManeuverCore")
	core.scale = Vector3.ONE * (0.25 if next == "STEP" else 0.38)
	(core.material_override as ShaderMaterial).set_shader_parameter(&"spin", 5.0)
	var opening := core.create_tween()
	opening.tween_property(core.material_override, "shader_parameter/scale_punch", 1.15, 0.035).from(0.0).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	opening.tween_property(core.material_override, "shader_parameter/scale_punch", 1.0, 0.075).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	_maneuver_wake = Ribbon.Streak.new()
	_maneuver_wake.install(Stock.mesh("trail_tube"), Stock.material(colour, Stock.TRAIL))
	_maneuver_fx.add_child(_maneuver_wake)
	_maneuver_wake.open(colour, colour, Ribbon.Style.SPELL, 0, "fireball")
	_wake_age = 0.0
	_maneuver_wake.sample(_maneuver_fx.global_position, _wake_age)
	Fx.particles(_maneuver_fx, "elongated_streak", colour, {"amount": 10,
		"life": 0.25, "size": 0.24, "speed": 0.6, "direction": Vector3.BACK, "spread": 24.0, "one_shot": false})
	Fx.particles(_maneuver_fx, "diamond_ember", colour, {"amount": 6,
		"life": 0.42, "size": 0.07, "speed": 0.4, "direction": Vector3.UP, "one_shot": false})


func configure(spec: Dictionary) -> void:
	assert(not is_inside_tree(), "Configure a native species before adding it to the scene")
	mob_id = str(spec.species)
	weapon = str(spec.get("weapon", "sword")) if mob_id == "cinder_devil" else ""


func _profiles() -> Dictionary:
	if not LEGACY_PROFILES.has(mob_id):
		return FOREST_PROFILES
	if mob_id == "wolf":
		return LEGACY_PROFILES
	if not CINDER_ARMS.has(weapon):
		return {} # Parent rejects an unknown construction spec before creating any body.
	var cinder: Dictionary = LEGACY_PROFILES.cinder_devil.duplicate()
	cinder.damage = CINDER_ARMS[weapon][1]
	cinder.reach = CINDER_ARMS[weapon][2]
	if weapon == "bow":
		cinder.windup = 0.25
		cinder.strike = 0.14
		cinder.recover = 0.16
	return {mob_id: cinder}


func _ready() -> void:
	super()
	if profile.is_empty():
		return
	profile.gold = 0
	if mob_id == "cinder_devil":
		_step = Step.new()
		_step.travel = Step.TRAVEL * 0.5
		_step.duration = 0.22
		add_child(_step)
		_visual.set_held_weapon(held_weapon_id())


func _visual_script():
	return CinderVisual if mob_id == "cinder_devil" else NativeVisual


func voice_id() -> String:
	if mob_id == "wolf":
		return "wolf"
	if mob_id == "cinder_devil":
		return "hell_goat"
	return "hollow_warden"


func _group_name() -> String:
	if mob_id == "cinder_devil":
		return "cinder_devils"
	return "briar_wolves" if mob_id == "wolf" else super()


func _node_prefix() -> String:
	return "Wildkin_"


func held_weapon_id() -> String:
	return str(CINDER_ARMS[weapon][0]) if mob_id == "cinder_devil" else ""


func blood_weapon_anchor() -> Node3D:
	return _visual.weapon_anchor() if mob_id == "cinder_devil" else null


func take_damage(amount: float, source_id: int, headshot: bool = false) -> void:
	if replica or not alive:
		return
	var previous := health
	super(amount, source_id, headshot)
	if alive and health < previous and state != "STAGGER":
		_visual.wound()


func snapshot() -> Dictionary:
	var out := super()
	if weapon == "bow" and state != "CAST":
		var action: Vector4 = out.x
		# Absolute release bit, not an event. A blocked draw, duplicate or
		# dropped packet cannot invent a local projectile or a string snap.
		action.w = roundi(float(_visual.bow_pitch) * 1024.0) * 2 + int(_visual.loosed)
		out.x = action
	return out


func _apply_subclass_pose(packet: Dictionary, _admission: bool) -> void:
	if weapon == "bow" and packet.s != "CAST":
		var action: Vector4 = packet.get("x", Vector4.ZERO)
		var packed := int(action.w)
		_visual.bow_pitch = float(packed >> 1) / 1024.0
		_visual.loosed = (packed & 1) != 0


func apply_snapshot(packet: Dictionary, tick: int = -1) -> void:
	if _obsolete_sample(tick):
		return
	var admission := not _received_pose or stale
	var previous := health
	super(packet, tick)
	if not admission and alive and health < previous and state != "STAGGER":
		_visual.wound()


func _advance_strike(delta: float) -> void:
	if weapon == "bow" and state == "WINDUP" and is_instance_valid(_target):
		var origin: Vector3 = _visual.bow_origin()
		var aim := _target.global_position + Vector3.UP + _target.velocity * 0.12
		var flight := origin.distance_to(aim) / 30.0
		aim.y += 2.0 * flight * flight
		var line := aim - origin
		var flat := Vector3(line.x, 0.0, line.z)
		if not flat.is_zero_approx():
			_face_intent = flat.normalized()
			_visual.bow_pitch = atan2(line.y, flat.length())
	super(delta)


func _windup_seconds() -> float:
	return super() / _rank_pace


func _charge_reach() -> float:
	return 12.0 if weapon == "bow" else super()


func _wave_weapon_in_range(distance: float) -> bool:
	if not LEGACY_PROFILES.has(mob_id):
		return super(distance)
	if mob_id == "wolf":
		return _wave_melee_lane(1.65 * _rank_size, 1.7 * _rank_size)
	if weapon == "bow":
		# Inside the bow's near limit its ordinary step makes firing room.
		return global_position.distance_to(_target.global_position) <= float(profile.reach) and _clear_lane(_visual.bow_origin())
	if distance < 8.0 and is_on_floor() and not guard_up() and _attack_cooldown <= 0.0 and _pack_has_slot():
		return _wave_melee_lane(8.0, 1.25 * _rank_size)
	return _wave_melee_lane(float(profile.reach), 1.25 * _rank_size)


func _choose_attack() -> void:
	if mob_id == "hollow_warden":
		_commit_attack(WARDEN_EXCHANGE[_exchange_step])
		_exchange_step = (_exchange_step + 1) % WARDEN_EXCHANGE.size()
	elif weapon == "bow":
		_commit_attack("bow")


func _circle(delta: float, distance: float, direction: Vector3) -> void:
	if not LEGACY_PROFILES.has(mob_id):
		super(delta, distance, direction)
		return
	if not _senses.seen:
		_hunt(delta)
		return
	_face_intent = direction
	if mob_id == "wolf":
		if distance < 1.65 * _rank_size and not guard_up():
			_enter("WINDUP")
		else:
			_move_intent = _steer(direction)
			_move_speed = float(profile.run_speed)
		return
	var ranged := weapon == "bow"
	var tangent := Vector3(-direction.z, 0.0, direction.x) * _strafe_dir
	var radius := 9.0 if ranged else 4.4
	_move_intent = _steer((tangent + direction * clampf((distance - radius) / 2.0, -2.0, 2.0)).normalized())
	_move_speed = float(profile.run_speed)
	if not is_on_floor() or guard_up():
		return
	if _attack_cooldown <= 0.0 and _pack_has_slot():
		if ranged and distance >= 6.0 and distance <= float(profile.reach) and _clear_lane(_visual.bow_origin()):
			_choose_attack()
			_enter("WINDUP")
			return
		if not ranged and distance < 8.0 and distance <= float(profile.reach):
			_leap_attack = false
			_enter("WINDUP")
			return
		if not ranged and distance < 8.0:
			_start_move("DIVE", direction)
			return
	if _maneuver_wait > 0.0 or (ranged and distance >= 6.0):
		return
	var roll := _rng.randf()
	var line := _steer((tangent + direction * (-0.75 if ranged else 0.65)).normalized())
	if roll < 0.32:
		_start_move("LEAP", line)
		velocity.y = 6.5
	elif roll < 0.64 and _step.try_step(line, true, false):
		_start_move("STEP", line)
	else:
		_start_move("SLIDE", line)


func _pack_has_slot() -> bool:
	var committed := 0
	for other in get_tree().get_nodes_in_group("cinder_devils"):
		if other != self and other.alive and other._target == _target and other.state in ["WINDUP", "DIVE", "STRIKE"]:
			committed += 1
			if committed >= 3:
				return false
	return true


func _start_move(move: String, line: Vector3) -> void:
	_maneuver_time = 0.0
	_maneuver_line = line
	_maneuver_wait = 1.4
	_enter(move)


func _drive(delta: float) -> void:
	if _step != null:
		_step.advance(delta, is_on_floor())
		_maneuver_wait = maxf(0.0, _maneuver_wait - delta)
	if state not in CINDER_MOVES:
		super(delta)
		return
	_maneuver_time += delta
	_move_intent = _maneuver_line
	var end_move := false
	match state:
		"STEP":
			_move_speed = _step.velocity().length() * _rank_pace
			end_move = not _step.active
		"SLIDE":
			_move_speed = lerpf(9.4, 4.0, minf(1.0, _maneuver_time / 0.46)) * _rank_pace
			end_move = _maneuver_time >= 0.46 or not is_on_floor()
		"LEAP":
			_move_speed = 7.2 * _rank_pace
			end_move = is_on_floor() and _maneuver_time > 0.18
		"DIVE":
			_move_speed = 9.2 * _rank_pace
			end_move = _maneuver_time >= 0.48 or not is_instance_valid(_target) or global_position.distance_to(_target.global_position) < float(profile.reach)
	super(delta)
	if end_move:
		var was_leap := state == "LEAP"
		if wave_pursuit and (not is_instance_valid(_target) or not _senses.seen
				or not _wave_melee_lane(float(profile.reach), 1.25 * _rank_size)):
			_enter("CIRCLE")
			return
		if (was_leap or state == "DIVE") and weapon != "bow" and is_instance_valid(_target) and _is_hostile(_target) and _attack_cooldown <= 0.0 and _pack_has_slot():
			_leap_attack = was_leap
			_enter("WINDUP")
		else:
			_enter("CIRCLE")


func _clear_lane(origin: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(origin, _target.global_position + Vector3.UP, 1, [get_rid()])
	query.hit_from_inside = wave_pursuit
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _resolve_strike() -> void:
	if not LEGACY_PROFILES.has(mob_id):
		super()
		return
	var line := _target.global_position - global_position
	if weapon != "bow":
		if wave_pursuit and not _wave_melee_lane(float(profile.reach), (1.7 if mob_id == "wolf" else 1.25) * _rank_size):
			return
		if Vector2(line.x, line.z).length() >= float(profile.reach) or absf(line.y) >= (1.7 if mob_id == "wolf" else 1.25) * _rank_size:
			return
		if mob_id == "cinder_devil" and (_strike_direction.dot(Vector3(line.x, 0.0, line.z).normalized()) < 0.15 or not _clear_lane(get_aim_position())):
			return
		attacked.emit(self, _strike_damage() + (2.0 * _rank_power if _leap_attack else 0.0), _target)
		return
	var origin: Vector3 = _visual.bow_origin()
	if not _clear_lane(origin) or line.length() > float(profile.reach):
		return
	var pitch: float = _visual.bow_pitch
	var heading := _strike_direction * cos(pitch) + Vector3.UP * sin(pitch)
	_visual.loose()
	var arrow := Arrow.new()
	arrow.source_id = fire_damage_source()
	arrow.shooter = self
	arrow.hit_mask = 1 | 4 | 8
	arrow.authoritative_damage = true
	arrow.set_meta("admin_practice", true)
	get_parent().add_child(arrow)
	arrow.launch(origin, heading, 30.0, _strike_damage(), [get_rid()], origin)
	if is_instance_valid(host) and host.has_method("_keep_projectile"):
		host.call("_keep_projectile", arrow)
	shots_fired += 1
