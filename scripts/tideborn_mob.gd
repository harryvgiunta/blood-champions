extends "res://scripts/devil_mob.gd"
## Authoritative Tideborn faction enemies for The Drowned Causeway:
##   - Anchor-Brute: heavy overhead anchor slam + expanding Water-Shockwave
##   - Fin-Stalker: high-speed submerged tidewater skim + surface-breach lunge
##   - Abyssal Mortar: wall-bolted stationary siege turret lobbing high-arcing
##     acid globs that burst into bubbling corrosive pools

const Art := preload("res://scripts/tideborn_mob_visual.gd")
const Acid := preload("res://scripts/abyssal_acid.gd")
const Causeway := preload("res://scripts/roguelite/drowned_causeway.gd")
const Fx := preload("res://scripts/vfx/mesh_vfx.gd")
const Sfx := preload("res://scripts/audio/sfx.gd")

const ANCHOR_BRUTE := "anchor_brute"
const FIN_STALKER := "fin_stalker"
const ABYSSAL_MORTAR := "abyssal_mortar"
const REEF_CRAB := "reef_crab"
const REEF_CRAB_MELEE_MULT := 0.55

const MORTAR_UPROOT_DIST := 17.5
const MORTAR_BURROW_DIST := 14.0
const MORTAR_MAX_CRAWL_SEC := 4.4
const MORTAR_BURROW_HOLD_SEC := 5.5

const SHOCKWAVE_RADIUS := 5.4
const SHOCKWAVE_LIFE := 2.6
const SHOCKWAVE_DAMAGE_SHARE := 0.45

const FIN_SKIM_MIN_SPEED := 3.2
const FIN_LUNGE_RANGE := 5.8
const FIN_WAKE_INTERVAL := 0.12

const ACID_SPLASH_RADIUS := 2.4
const ACID_POOL_LIFE := 5.0
const ACID_FLIGHT_MIN := 1.45
const ACID_FLIGHT_MAX := 2.0
const ACID_ARC_MIN := 9.5
const ACID_ARC_MAX := 12.5

const GROUND_PROFILES := {
	ANCHOR_BRUTE: {
		"display": "Anchor Brute",
		"kind": 111,
		"health": 148.0,
		"damage": 24.0,
		"reach": 3.15,
		"walk_speed": 1.583,
		"run_speed": 3.529,
		"orbit": 4.5,
		"sight": 36.0,
		"gold": 18,
		"radius": 0.72,
		"height": 2.50,
		"aim": 1.55,
		"windup": 0.85,
		"strike": 0.22,
		"recover": 0.65,
		"cooldown": 2.2,
		"lunge": 3.0,
		"turn": 6.0,
		"behaviour": "brute",
		"blood": 1.35,
	},
	FIN_STALKER: {
		"display": "Fin Stalker",
		"kind": 112,
		"health": 34.0,
		"damage": 9.0,
		"reach": 2.15,
		"walk_speed": 2.462,
		"run_speed": 6.4,
		"orbit": 3.2,
		"sight": 38.0,
		"gold": 7,
		"radius": 0.44,
		"height": 1.05,
		"aim": 0.60,
		"windup": 0.42,
		"strike": 0.18,
		"recover": 0.45,
		"cooldown": 1.25,
		"lunge": 11.5,
		"turn": 12.5,
		"behaviour": "crawler",
		"strafe": 1.8,
		"blood": 0.65,
	},
	ABYSSAL_MORTAR: {
		"display": "Abyssal Mortar",
		"kind": 113,
		"health": 92.0,
		"damage": 16.0,
		"reach": 42.0,
		"walk_speed": 2.05,
		"run_speed": 3.35,
		"orbit": 13.5,
		"sight": 56.0,
		"gold": 14,
		"radius": 0.78,
		"height": 2.05,
		"aim": 1.35,
		"windup": 0.82,
		"strike": 0.18,
		"recover": 0.68,
		"cooldown": 3.6,
		"lunge": 0.0,
		"turn": 6.5,
		"behaviour": "sentinel",
		"blood": 0.85,
	},
	REEF_CRAB: {
		"display": "Reef-Crab",
		"kind": 114,
		"health": 86.0,
		"damage": 11.0,
		"reach": 2.05,
		"walk_speed": 2.30,
		"run_speed": 5.80,
		"orbit": 2.8,
		"sight": 40.0,
		"gold": 9,
		"radius": 0.56,
		"height": 0.92,
		"aim": 0.46,
		"windup": 0.36,
		"strike": 0.16,
		"recover": 0.36,
		"cooldown": 1.15,
		"lunge": 6.2,
		"turn": 11.5,
		"behaviour": "crawler",
		"strafe": 2.6,
		"blood": 0.55,
	},
}

## Optional override for standalone tests without a DrownedCauseway stage.
var force_water := false

var _perched := false
var _perch_yaw := 0.0
var _mortar_burrowed := false
var _mortar_burrow_cd := 4.0
var _mortar_shots_here := 0
var _mortar_crawl_time := 0.0
var _skimming := false
var _wake_clock := 0.0
var _breach_lunge := false
var _breach_speed := 0.0
var _active_effects: Array[Node3D] = []


func _init() -> void:
	mob_id = ANCHOR_BRUTE


func _profiles() -> Dictionary:
	return GROUND_PROFILES


func _group_name() -> String:
	return "tideborn_mobs"


func _node_prefix() -> String:
	return "Tideborn_"


func _visual_script():
	return Art


func voice_id() -> String:
	if mob_id == ANCHOR_BRUTE:
		return "anchor_brute"
	if mob_id == ABYSSAL_MORTAR:
		return "abyssal_mortar"
	if mob_id == REEF_CRAB:
		return "reef_crab"
	return "fin_stalker"


## Resistance/susceptibility scalar against the Drowned Causeway Surge Wave:
##   - Anchor-Brute (0.18): massive titan braces solidly against the current
##   - Reef-Crab (0.55): heavy armored crustacean braces low to the seabed
##   - Fin-Stalker (1.35): light pack rusher easily herded into AoE clumps
##   - Abyssal Mortar (0.0 when burrowed, 0.28 while uprooted & scuttling)
func wave_push_scale() -> float:
	match mob_id:
		ANCHOR_BRUTE:
			return 0.18
		REEF_CRAB:
			return 0.55
		FIN_STALKER:
			return 1.35
		ABYSSAL_MORTAR:
			return 0.0 if (_perched or _mortar_burrowed) else 0.28
	return 1.0


## Heavy chitinous carapace on Reef-Crabs resists direct melee blows (0.55x);
## ranged shots, spells, and elemental procs bypass the shell for full damage.
func melee_damage_multiplier() -> float:
	return REEF_CRAB_MELEE_MULT if mob_id == REEF_CRAB else 1.0


func receive_melee(amount: float, source_id: int, _attacker_pos: Vector3 = Vector3.ZERO, headshot: bool = false) -> int:
	if replica or not alive:
		return 0
	var dmg := amount
	if mob_id == REEF_CRAB:
		dmg *= REEF_CRAB_MELEE_MULT
		Sfx.play("crab_shell_clank", get_aim_position())
		if DisplayServer.get_name() != "headless" and is_instance_valid(get_parent()):
			Fx.impact(get_parent() as Node3D, get_aim_position(), Color("d8c49a"), 0.42)
	take_damage(dmg, source_id, headshot)
	return 0


## Configure sea-wall perch anchoring for the Abyssal Mortar.
func configure_perch(yaw: float, perched: bool) -> void:
	_perch_yaw = yaw
	_perched = perched
	_mortar_burrowed = perched
	rotation.y = yaw
	if _perched:
		velocity = Vector3.ZERO
		_achieved_motion = Vector3.ZERO


func is_perched() -> bool:
	return _perched


func is_burrowed() -> bool:
	return _mortar_burrowed


func uproot_mortar() -> void:
	if mob_id != ABYSSAL_MORTAR or not _mortar_burrowed:
		return
	_perched = false
	_mortar_burrowed = false
	_mortar_crawl_time = 0.0
	_mortar_shots_here = 0
	Sfx.play("acid_lob", global_position)
	var parent := get_parent() as Node3D
	if is_instance_valid(parent):
		_track_effect(Acid.spawn_breach(parent, _ground_point(global_position), -global_basis.z))


func burrow_mortar() -> void:
	if mob_id != ABYSSAL_MORTAR or _mortar_burrowed:
		return
	_mortar_burrowed = true
	_mortar_burrow_cd = MORTAR_BURROW_HOLD_SEC
	_mortar_crawl_time = 0.0
	_mortar_shots_here = 0
	_attack_cooldown = minf(_attack_cooldown, 0.75)
	velocity.x = 0.0
	velocity.z = 0.0
	_move_intent = Vector3.ZERO
	_move_speed = 0.0
	Sfx.play("acid_burst", global_position)
	var parent := get_parent() as Node3D
	if is_instance_valid(parent):
		_track_effect(Acid.spawn_breach(parent, _ground_point(global_position), Vector3.UP))


func is_skimming() -> bool:
	return _skimming


func _ready() -> void:
	super()
	if mob_id == ABYSSAL_MORTAR:
		if _perched:
			_mortar_burrowed = true
			rotation.y = _perch_yaw
			velocity = Vector3.ZERO
		elif has_meta(&"admin_practice"):
			_mortar_burrowed = true
		else:
			# Floor-spawned reinforcement mortars scuttle in first, then burrow!
			_mortar_burrowed = false
		_mortar_burrow_cd = _rng.randf_range(3.5, 6.0)
		_attack_cooldown = 0.35 if has_meta(&"admin_practice") else _rng.randf_range(0.55, 1.35)


func _exit_tree() -> void:
	_retire_effects()


func take_damage(amount: float, source_id: int, headshot := false) -> void:
	if not replica:
		super(amount, source_id, headshot)


func _may_sleep() -> bool:
	if mob_id == ABYSSAL_MORTAR and (_perched or _mortar_burrowed):
		return not (wave_pursuit and hunting()) and not _senses.aggressive()
	return super()


func _charge_reach() -> float:
	if mob_id == ABYSSAL_MORTAR:
		return float(profile.reach) if _mortar_burrowed else MORTAR_BURROW_DIST
	return super()


func _wave_weapon_in_range(distance: float) -> bool:
	if mob_id == ABYSSAL_MORTAR:
		return _mortar_burrowed and distance <= float(profile.reach)
	if mob_id == FIN_STALKER and _attack_cooldown <= 0.0:
		var lunge_reach := FIN_LUNGE_RANGE * _rank_size
		return distance <= lunge_reach and _wave_melee_lane(lunge_reach, 2.4)
	return super(distance)


func _separate() -> void:
	if mob_id == ABYSSAL_MORTAR and (_perched or _mortar_burrowed):
		return
	super()


func _return_home(delta: float) -> void:
	if mob_id == ABYSSAL_MORTAR and (_perched or _mortar_burrowed):
		_move_intent = Vector3.ZERO
		_move_speed = 0.0
		if _perched:
			_face_intent = Vector3(-sin(_perch_yaw), 0.0, -cos(_perch_yaw))
		if state != "IDLE":
			_enter("IDLE", false)
		return
	super(delta)


func _think(delta: float) -> void:
	super(delta)
	if mob_id != ABYSSAL_MORTAR or not alive or replica or dormant or _rite_held:
		return
	_mortar_burrow_cd = maxf(0.0, _mortar_burrow_cd - delta)
	if not is_instance_valid(_target) or not _is_hostile(_target) or not _aggro_allowed(_target.global_position):
		if _mortar_burrowed:
			_move_intent = Vector3.ZERO
			_move_speed = 0.0
		return
	var to_target := _target.global_position - global_position
	to_target.y = 0.0
	var dist := to_target.length()
	var dir := to_target / dist if dist > 0.001 else -global_basis.z
	var blocked := DemonFireScript.cover_clips(self, get_aim_position(), _target.global_position + Vector3.UP)
	if _mortar_burrowed:
		_move_intent = Vector3.ZERO
		_move_speed = 0.0
		_face_intent = dir
		# Uproot and scuttle closer when the player kites far away, hides behind cover,
		# or after shelling a couple volleys from long range (keeps combat active!).
		if not has_meta(&"admin_practice") and state in ["IDLE", "CIRCLE", "RETURN"] \
				and _mortar_burrow_cd <= 0.0 \
				and (dist > MORTAR_UPROOT_DIST or blocked or (_mortar_shots_here >= 2 and dist > 12.0)):
			uproot_mortar()
			return
		if state in ["IDLE", "CIRCLE", "RETURN"] and (_senses.seen or wave_pursuit):
			if dist <= float(profile.reach) and _attack_cooldown <= 0.0 and not guard_up():
				_enter("WINDUP")
	else:
		# Uprooted crustacean scuttles briskly toward the player until in ideal shelling range, then burrows!
		_mortar_crawl_time += delta
		if state in ["IDLE", "CIRCLE", "RETURN"]:
			var ready_to_burrow := is_on_floor() and (
				(dist <= MORTAR_BURROW_DIST and not blocked and _mortar_crawl_time >= 0.75)
				or (_mortar_crawl_time >= MORTAR_MAX_CRAWL_SEC and dist <= 22.0)
			)
			if ready_to_burrow:
				burrow_mortar()
			else:
				_move_intent = _steer(dir, _target.global_position)
				_move_speed = float(profile.run_speed) if dist > MORTAR_BURROW_DIST else float(profile.walk_speed)
				_face_intent = dir
				if state != "CIRCLE":
					_enter("CIRCLE", false)


func _circle(delta: float, distance: float, direction: Vector3) -> void:
	if mob_id == ABYSSAL_MORTAR:
		if _mortar_burrowed:
			_move_intent = Vector3.ZERO
			_move_speed = 0.0
			_face_intent = direction
			if distance <= float(profile.reach) and _attack_cooldown <= 0.0 and not guard_up() \
					and is_instance_valid(_target) and _is_hostile(_target):
				_enter("WINDUP")
		else:
			_move_intent = _steer(direction, _target.global_position)
			_move_speed = float(profile.run_speed)
			_face_intent = direction
		return
	if mob_id == REEF_CRAB and is_instance_valid(_target) and _is_hostile(_target):
		# Pack surround tactics: each crab picks a distinct flank/rear angle around
		# the player, skittering briskly sideways to encircle and darting in to pinch!
		if _attack_cooldown <= 0.0 and distance <= _contact_range() * 1.15 and not guard_up():
			_choose_attack()
			_enter("WINDUP")
			return
		var target_fwd := -_target.global_basis.z
		target_fwd.y = 0.0
		target_fwd = target_fwd.normalized() if target_fwd.length_squared() > 0.001 else Vector3.FORWARD
		const FLANK_ANGLES := [-2.35, -1.25, -0.52, 0.52, 1.25, 2.35]
		var slot_ang: float = FLANK_ANGLES[posmod(get_instance_id(), FLANK_ANGLES.size())]
		var want_radius := maxf(1.45, _contact_range() * 0.85) if _attack_cooldown <= 0.35 else float(profile.orbit)
		var flank_pt := _target.global_position + target_fwd.rotated(Vector3.UP, slot_ang) * want_radius
		var to_flank := flank_pt - global_position
		to_flank.y = 0.0
		if to_flank.length() > 0.55:
			_move_intent = _steer(to_flank.normalized(), flank_pt)
			_move_speed = float(profile.run_speed) if (distance > 3.2 or _attack_cooldown <= 0.35) else float(profile.walk_speed) * 1.45
		else:
			var tangent := Vector3(-direction.z, 0.0, direction.x) * _strafe_dir
			_move_intent = _steer((direction * 0.55 + tangent * 0.85).normalized(), _target.global_position)
			_move_speed = float(profile.walk_speed) * 1.35
		_face_intent = direction
		return
	if mob_id == FIN_STALKER and _senses.seen and _attack_cooldown <= 0.0 and not guard_up() \
			and is_instance_valid(_target) and _is_hostile(_target):
		var lunge_reach := FIN_LUNGE_RANGE * _rank_size
		if distance <= lunge_reach and absf(_target.global_position.y - global_position.y) < 2.2 \
				and not DemonFireScript.cover_clips(self, get_aim_position(), _target.global_position + Vector3.UP):
			_begin_fin_lunge(distance)
			return
	super(delta, distance, direction)


func _begin_fin_lunge(distance: float) -> void:
	var was_skimming := _skimming
	_skimming = false
	var close_contact := _contact_range()
	_breach_lunge = distance > close_contact * 1.05
	if _breach_lunge:
		var travel_time := maxf(0.15, _windup_seconds() + float(profile.strike) * 0.34)
		var gap := maxf(0.0, distance - float(profile.reach) * 0.50)
		_breach_speed = clampf(gap / travel_time, 3.6, float(profile.lunge) * 0.88)
	else:
		_breach_speed = 0.0
	_choose_attack()
	_enter("WINDUP")
	Sfx.play("fin_lunge", global_position)
	if was_skimming or _in_tidewater() or _breach_lunge:
		_fire_serial += 1
		var breach_pos := _ground_point(global_position)
		var event := {
			"cast": _fire_serial,
			"spell": Acid.BREACH,
			"cue": "release",
			"at": breach_pos,
			"forward": _strike_direction,
		}
		var parent := get_parent() as Node3D
		if is_instance_valid(parent):
			_track_effect(Acid.spawn_breach(parent, breach_pos, _strike_direction))
		fire_stage.emit(event)


func _enter(next_state: String, reset_time := true) -> void:
	super(next_state, reset_time)
	if mob_id == FIN_STALKER and next_state in ["WINDUP", "STRIKE", "RECOVER", "STAGGER", "DEAD"]:
		_skimming = false
		if next_state not in ["WINDUP", "STRIKE"]:
			_breach_lunge = false
			_breach_speed = 0.0


func _drive(delta: float) -> void:
	if mob_id == ABYSSAL_MORTAR and (_perched or _mortar_burrowed):
		velocity.x = 0.0
		velocity.z = 0.0
		if _perched:
			velocity = Vector3.ZERO
			_achieved_motion = Vector3.ZERO
			return
		if is_on_floor():
			velocity = Vector3.ZERO
			_achieved_motion = Vector3.ZERO
		else:
			velocity.y -= 18.0 * delta
			MobLod.slide_at_rate(self, _motion_rate)
			_achieved_motion = Vector3.ZERO
		return

	if mob_id == FIN_STALKER and state == "WINDUP" and _breach_lunge and _breach_speed > 0.0:
		var desired := _strike_direction * _breach_speed
		var control := 34.0 if is_on_floor() else 10.0
		velocity.x = move_toward(velocity.x, desired.x, control * delta)
		velocity.z = move_toward(velocity.z, desired.z, control * delta)
		if is_instance_valid(_target):
			var to_quarry := _target.global_position - global_position
			if absf(to_quarry.y) < float(profile.height) * 0.65:
				to_quarry.y = 0.0
				var dist := to_quarry.length()
				if dist > 0.001:
					var axis := to_quarry / dist
					var clearance := maxf(0.0, dist - float(profile.radius) - _quarry_radius() - 0.025)
					velocity -= axis * maxf(0.0, velocity.dot(axis) - clearance / maxf(delta, 0.001))
		if is_on_floor() and velocity.y <= 0.0:
			velocity.y = 0.0
		elif not is_on_floor():
			velocity.y -= 18.0 * delta
		if MobLod.moving(self):
			MobLod.slide_at_rate(self, _motion_rate)
			_achieved_motion = get_real_velocity()
		else:
			_achieved_motion = Vector3.ZERO
		return

	super(delta)


func _physics_process(delta: float) -> void:
	super(delta)
	if not alive or resting or dormant or is_queued_for_deletion():
		return
	if mob_id == FIN_STALKER:
		_step_fin_skim(delta)


func _step_fin_skim(delta: float) -> void:
	if not replica:
		var planar := Vector2(_achieved_motion.x, _achieved_motion.z).length()
		_skimming = _in_tidewater() \
			and state in ["CHASE", "CIRCLE"] \
			and is_on_floor() \
			and planar > FIN_SKIM_MIN_SPEED
	if _skimming:
		_wake_clock -= delta
		if _wake_clock <= 0.0:
			_wake_clock = FIN_WAKE_INTERVAL
			var parent := get_parent() as Node3D
			if is_instance_valid(parent):
				var wake_pos := Vector3(global_position.x, _water_surface_y(), global_position.z)
				Acid.spawn_wake(parent, wake_pos, -global_basis.z)
	else:
		_wake_clock = 0.0


func _resolve_strike() -> void:
	if mob_id == ABYSSAL_MORTAR:
		_fire_mortar_acid()
		return
	if mob_id == REEF_CRAB:
		Sfx.play("crab_pinch", get_aim_position())
	super()
	if mob_id == ANCHOR_BRUTE and alive and state == "STRIKE":
		_emit_anchor_shockwave()


func _emit_anchor_shockwave() -> void:
	var forward := _strike_direction
	forward.y = 0.0
	forward = forward.normalized() if forward.length_squared() > 0.001 else -global_basis.z
	var slam_offset := minf(1.85 * _rank_size, float(profile.reach) * 0.65)
	var slam_pos := _ground_point(global_position + forward * slam_offset)
	Sfx.play("anchor_slam", slam_pos)
	var wave_radius := SHOCKWAVE_RADIUS * _rank_size
	var wave_life := SHOCKWAVE_LIFE
	_fire_serial += 1
	var event := {
		"cast": _fire_serial,
		"spell": Acid.SHOCKWAVE,
		"cue": "release",
		"at": slam_pos,
		"radius": wave_radius,
		"life": wave_life,
	}
	var parent := get_parent() as Node3D
	if is_instance_valid(parent):
		var shock := Acid.spawn_shockwave(parent, slam_pos, wave_radius, wave_life,
			_strike_damage() * SHOCKWAVE_DAMAGE_SHARE, self, false)
		_track_effect(shock)
	fire_stage.emit(event)


func _fire_mortar_acid() -> void:
	if not is_instance_valid(_target):
		return
	_mortar_shots_here += 1
	var muzzle_pos: Vector3 = _visual.muzzle_world_position(true) if is_instance_valid(_visual) \
		else global_position + Vector3.UP * (float(profile.height) * 0.92)
	var land_pos := _compute_mortar_landing()
	var planar := Vector2(land_pos.x - muzzle_pos.x, land_pos.z - muzzle_pos.z).length()
	var flight_time := clampf(ACID_FLIGHT_MIN + planar * 0.015, ACID_FLIGHT_MIN, ACID_FLIGHT_MAX)
	var arc_height := clampf(ACID_ARC_MIN + planar * 0.085, ACID_ARC_MIN, ACID_ARC_MAX)
	var splash_radius := ACID_SPLASH_RADIUS * _rank_size
	Sfx.play("acid_lob", muzzle_pos)
	_fire_serial += 1
	var event := {
		"cast": _fire_serial,
		"spell": Acid.ACID,
		"cue": "release",
		"at": muzzle_pos,
		"target": land_pos,
		"flight": flight_time,
		"arc": arc_height,
		"radius": splash_radius,
		"life": ACID_POOL_LIFE,
	}
	var parent := get_parent() as Node3D
	if is_instance_valid(parent):
		var glob := Acid.spawn_acid_glob(parent, muzzle_pos, land_pos, flight_time,
			arc_height, splash_radius, _strike_damage(), ACID_POOL_LIFE, self, false)
		_track_effect(glob)
	fire_stage.emit(event)


func _compute_mortar_landing() -> Vector3:
	var base := _target.global_position
	var lead := Vector3.ZERO
	if _target is CharacterBody3D:
		var vel := (_target as CharacterBody3D).velocity
		lead = Vector3(vel.x, 0.0, vel.z) * 0.35
		if lead.length() > 3.2:
			lead = lead.normalized() * 3.2
	var candidate := base + lead
	var flat_from_self := Vector3(candidate.x - global_position.x, 0.0, candidate.z - global_position.z)
	var max_reach := float(profile.reach)
	if flat_from_self.length() > max_reach:
		candidate = global_position + flat_from_self.normalized() * max_reach
		candidate.y = base.y
	return _ground_point(candidate)


func _ground_point(point: Vector3) -> Vector3:
	if not is_inside_tree():
		return point
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(
		point + Vector3.UP * 4.0,
		point - Vector3.UP * 6.0,
		1
	)
	var hit := space.intersect_ray(query)
	if not hit.is_empty():
		return Vector3(hit.position)
	return point


func _in_tidewater() -> bool:
	if force_water:
		return true
	if has_meta(&"admin_practice"):
		return false
	var parent := get_parent()
	if parent == null:
		return false
	var director = parent.get("roguelite")
	if director == null or str(director.get("biome_id")) != Causeway.ID:
		return false
	var stage = director.get("stage")
	if stage == null or not (stage is Node3D):
		return true
	var local_y := global_position.y - (stage as Node3D).global_position.y
	return local_y <= Causeway.WATER_Y + 0.04


func _water_surface_y() -> float:
	var parent := get_parent()
	if parent != null:
		var director = parent.get("roguelite")
		if director != null:
			var stage = director.get("stage")
			if stage is Node3D:
				return (stage as Node3D).global_position.y + Causeway.WATER_Y
	return global_position.y + Causeway.WATER_Y


func _track_effect(node: Node3D) -> void:
	if not is_instance_valid(node):
		return
	_active_effects.append(node)
	node.tree_exited.connect(_prune_effects, CONNECT_ONE_SHOT)


func _prune_effects() -> void:
	var kept: Array[Node3D] = []
	for node in _active_effects:
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			kept.append(node)
	_active_effects = kept


func _retire_effects() -> void:
	for node in _active_effects:
		Fx.retire(node)
	_active_effects.clear()


func _advance_presentation() -> void:
	if is_instance_valid(_visual) and mob_id == FIN_STALKER:
		_visual.submerged = _skimming and alive \
			and state not in ["WINDUP", "STRIKE", "RECOVER", "STAGGER", "DEAD"]
	if is_instance_valid(_visual) and mob_id == ABYSSAL_MORTAR:
		_visual.burrowed = _mortar_burrowed and alive
	if mob_id == ABYSSAL_MORTAR and (_perched or _mortar_burrowed):
		_replica_grounded = true
	super()
	if mob_id == ABYSSAL_MORTAR and (_perched or _mortar_burrowed) and is_instance_valid(_visual) and _present_band <= 1:
		_visual.set_motion(Vector3.ZERO, true)


func snapshot() -> Dictionary:
	var snap := super()
	if mob_id == ABYSSAL_MORTAR:
		if _perched or _mortar_burrowed:
			snap["g"] = true
		var action_m: Vector4 = snap.get("x", Vector4.ZERO)
		action_m.w = 1.0 if _mortar_burrowed else 0.0
		snap["x"] = action_m
	if mob_id == FIN_STALKER:
		var action: Vector4 = snap.get("x", Vector4.ZERO)
		action.w = 1.0 if _skimming else 0.0
		snap["x"] = action
	return snap


func _apply_subclass_pose(snap: Dictionary, _admission: bool) -> void:
	if mob_id == FIN_STALKER:
		var action: Vector4 = snap.get("x", Vector4.ZERO)
		_skimming = action.w > 0.5
	elif mob_id == ABYSSAL_MORTAR:
		var action_m: Vector4 = snap.get("x", Vector4.ZERO)
		_mortar_burrowed = action_m.w > 0.5
		if _perched or _mortar_burrowed:
			_replica_grounded = true
