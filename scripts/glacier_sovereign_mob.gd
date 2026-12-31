extends "res://scripts/devil_mob.gd"
## The Glacier Sovereign — High-Energy Boss of The Pale Gorge.
## Unleashes 5 kinetic, arena-altering glacial spells:
##   1. The Ice-Lance Firing Squad — 40 perimeter spears pause-lock & plant destructible ice pillars
##   2. The Avalanche Pinball      — 8 massive spinning monoliths bouncing & exploding into 360° shrapnel
##   3. The Black-Ice Ricochet     — flash-freezes floor to triple-dash black ice + Mach-1 buzzsaw + chakrams
##   4. The Chasm-Splitter         — 60ft blade splits arena with glowing fissure, ice rain & sweeping frost-beam
##   5. The Prism-Core Detonation  — rips planted spears into a DPS-breakable orbital crystal shell + 6 beams

const Art := preload("res://scripts/frostbound_mob_visual.gd")
const Spells := preload("res://scripts/glacier_sovereign_spells.gd")
const Frost := preload("res://scripts/frost_lance_wall.gd")
const Fx := preload("res://scripts/vfx/mesh_vfx.gd")
const Sfx := preload("res://scripts/audio/sfx.gd")

const GLACIER_SOVEREIGN := "glacier_sovereign"

const SOVEREIGN_PROFILES := {
	GLACIER_SOVEREIGN: {
		"display": "Glacier Sovereign",
		"kind": 118,
		"health": 175.0,
		"damage": 24.0,
		"reach": 3.55,
		"walk_speed": 1.74,
		"run_speed": 4.44,
		"orbit": 6.8,
		"sight": 48.0,
		"gold": 100,
		"radius": 0.72,
		"height": 2.55,
		"aim": 1.65,
		"windup": 0.68,
		"strike": 0.24,
		"recover": 0.56,
		"cooldown": 1.85,
		"lunge": 4.6,
		"turn": 8.0,
		"behaviour": "brute",
		"blood": 1.4,
	},
}

const SPELL_ORDER := ["spears", "pinball", "black_ice", "chasm", "prism"]
const SPELL_COOLDOWN := 6.8
const SPELL_COOLDOWN_ENRAGED := 5.2
const BUZZSAW_SPEED := 25.0

var boss := true
var elite := true

var _spell_cd := 1.8
var _spell_cursor := 0
var _cast_kind := ""
var _cast_fired := false
var _cast_windup := 0.60
var _cast_duration := 1.30
var _active_spells: Array[Node3D] = []
var _buzzsaw_node: Spells.BlackIceRicochet = null
var _buzzsaw_vel := Vector3.ZERO
var _buzzsaw_hit := {}
var _prism_node: Spells.PrismCoreDetonation = null


func _init() -> void:
	mob_id = GLACIER_SOVEREIGN


func _profiles() -> Dictionary:
	return SOVEREIGN_PROFILES


func _group_name() -> String:
	return "frostbound_mobs"


func _node_prefix() -> String:
	return "GlacierSovereign_"


func _visual_script():
	return Art


func voice_id() -> String:
	return "glacier_sovereign"


func apply_rank(is_boss: bool) -> void:
	elite = true
	if is_boss:
		boss = true
	await super(is_boss)


func _ready() -> void:
	super()
	_spell_cursor = 0
	_spell_cd = 1.6 if not has_meta(&"admin_practice") else 2.2


func _exit_tree() -> void:
	_retire_spells()


func take_damage(amount: float, source_id: int, headshot := false) -> void:
	if not replica:
		super(amount, source_id, headshot)


func stagger(seconds: float) -> void:
	if _cast_kind == "black_ice" and is_instance_valid(_buzzsaw_node):
		Fx.retire(_buzzsaw_node)
		_buzzsaw_node = null
	if _cast_kind == "prism" and is_instance_valid(_prism_node):
		Fx.retire(_prism_node)
		_prism_node = null
	_cast_kind = ""
	super(seconds)


func _wave_weapon_in_range(distance: float) -> bool:
	return distance <= 36.0


func _arena_info() -> Dictionary:
	var p := get_parent()
	while is_instance_valid(p):
		if p.has_method("is_gorge") and bool(p.call("is_gorge")):
			var lay: Variant = p.get("arena_layout")
			var sc := float(lay.get("XZ_SCALE")) if lay != null and lay.get("XZ_SCALE") != null else 1.0
			var c: Vector3 = (p as Node3D).global_position
			c.y = _floor_y(c)
			return {"center": c, "radius": 26.5 * sc, "twist": p.get("twist")}
		p = p.get_parent()
	if is_inside_tree():
		for tw in get_tree().get_nodes_in_group("pale_gorge_twist"):
			if not is_instance_valid(tw) or tw.is_queued_for_deletion():
				continue
			var st: Variant = tw.get("_stage")
			var st_node: Node3D = st as Node3D if is_instance_valid(st) else (tw.get_parent() as Node3D)
			if is_instance_valid(st_node) and st_node.is_queued_for_deletion():
				continue
			if is_instance_valid(st_node):
				var lay: Variant = st_node.get("arena_layout")
				var sc := float(lay.get("XZ_SCALE")) if lay != null and lay.get("XZ_SCALE") != null else 1.0
				var c := st_node.global_position
				c.y = _floor_y(c)
				return {"center": c, "radius": 26.5 * sc, "twist": tw}
			var c_tw := global_position
			c_tw.y = _floor_y(global_position)
			return {"center": c_tw, "radius": 24.0, "twist": tw}
		for st_raw in get_tree().get_nodes_in_group("roguelite_stage"):
			var st_any := st_raw as Node3D
			if not is_instance_valid(st_any) or st_any.is_queued_for_deletion():
				continue
			var c_any: Vector3 = st_any.call("middle") if st_any.has_method("middle") else st_any.global_position
			c_any.y = _floor_y(c_any)
			var r_any := clampf(float(st_any.call("play_radius")) * 0.65, 16.0, 26.5) if st_any.has_method("play_radius") else 24.0
			return {"center": c_any, "radius": r_any, "twist": null}
	var fallback := global_position
	fallback.y = _floor_y(global_position)
	return {"center": fallback, "radius": 24.0, "twist": null}


func _floor_y(from: Vector3) -> float:
	if not is_inside_tree():
		return from.y
	var hit := get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(from + Vector3.UP * 2.0, from - Vector3.UP * 6.0, 1))
	return float(Vector3(hit.position).y) if not hit.is_empty() else from.y


func _circle(delta: float, distance: float, direction: Vector3) -> void:
	_spell_cd = maxf(0.0, _spell_cd - delta)
	if _senses.seen and _spell_cd <= 0.0 and _attack_cooldown <= 0.0 and is_on_floor() and distance <= 38.0:
		var next_spell: String = SPELL_ORDER[_spell_cursor % SPELL_ORDER.size()]
		_spell_cursor += 1
		_begin_sovereign_spell(next_spell, direction)
		return
	super(delta, distance, direction)


func _begin_sovereign_spell(kind_id: String, direction: Vector3) -> void:
	_cast_kind = kind_id
	_cast_fired = false
	_strike_direction = direction
	_face_intent = direction
	velocity = Vector3.ZERO
	_move_intent = Vector3.ZERO
	_move_speed = 0.0
	var enraged := health <= max_health * 0.50
	var base_cd := SPELL_COOLDOWN_ENRAGED if enraged else SPELL_COOLDOWN
	match kind_id:
		"spears":
			_cast_windup = 0.58
			_cast_duration = 1.25
			_spell_cd = (base_cd + 1.2) / maxf(0.5, difficulty_rate)
			_set_visual_cast("slam")
		"pinball":
			_cast_windup = 0.58
			_cast_duration = 1.20
			_spell_cd = (base_cd + 1.4) / maxf(0.5, difficulty_rate)
			_set_visual_cast("slam")
		"black_ice":
			_cast_windup = 0.52
			_cast_duration = Spells.BlackIceRicochet.DURATION + 0.52
			_spell_cd = (base_cd + 1.8) / maxf(0.5, difficulty_rate)
			_set_visual_cast("buzzsaw")
		"chasm":
			_cast_windup = 0.85
			_cast_duration = 1.55
			_spell_cd = (base_cd + 2.2) / maxf(0.5, difficulty_rate)
			_set_visual_cast("cleave")
		"prism":
			_cast_windup = 0.50
			_cast_duration = Spells.PrismCoreDetonation.CHARGE_SEC + 0.55
			_spell_cd = (base_cd + 2.0) / maxf(0.5, difficulty_rate)
			_set_visual_cast("prism")
	_attack_cooldown = _cooldown_seconds() * 0.75
	_enter("CAST")
	_voice.say("attack")


func _set_visual_cast(variant: String) -> void:
	if is_instance_valid(_visual) and _visual.has_method("set_cast_variant"):
		_visual.call("set_cast_variant", variant)


func _advance_strike(delta: float) -> void:
	if state == "CAST":
		_state_time += delta
		_move_intent = Vector3.ZERO
		_move_speed = 0.0
		if _cast_kind == "black_ice" and _cast_fired:
			rotation.y += delta * 18.0
			_step_buzzsaw_ricochet(delta)
		elif _cast_kind == "prism" and _cast_fired:
			if not is_instance_valid(_prism_node):
				_cast_kind = ""
				_enter("CIRCLE")
				return
		elif is_instance_valid(_target) and not _cast_fired:
			var to_t := _target.global_position - global_position
			to_t.y = 0.0
			if to_t.length_squared() > 0.001:
				_strike_direction = to_t.normalized()
				_face_intent = _strike_direction
		if not _cast_fired and _state_time >= _cast_windup:
			_cast_fired = true
			_fire_sovereign_spell(_cast_kind)
		if _state_time >= _cast_duration:
			_cast_kind = ""
			_buzzsaw_node = null
			_prism_node = null
			_enter("CIRCLE")
		return
	super(delta)


func _step_buzzsaw_ricochet(delta: float) -> void:
	var arena := _arena_info()
	var center: Vector3 = arena.center
	var basin_r: float = float(arena.radius) - 1.4
	if _buzzsaw_vel.length_squared() < 1.0:
		_buzzsaw_vel = _strike_direction.normalized() * BUZZSAW_SPEED
	var start := global_position
	collision_mask = 1
	global_position.y += 0.14
	var hit := move_and_collide(_buzzsaw_vel * delta)
	var drop := move_and_collide(Vector3.DOWN * 0.50)
	if drop == null:
		global_position.y -= 0.14
	collision_mask = 1 | 4
	_achieved_motion = (global_position - start) / maxf(delta, 0.0001)
	var bounced := false
	if hit != null and hit.get_normal().y < 0.65:
		var n := Vector3(hit.get_normal().x, 0.0, hit.get_normal().z)
		if n.length_squared() > 0.01:
			n = n.normalized()
			_buzzsaw_vel = _buzzsaw_vel.bounce(n).normalized() * BUZZSAW_SPEED
			bounced = true
	else:
		var rel := Vector2(global_position.x - center.x, global_position.z - center.z)
		if rel.length() > basin_r:
			var n2 := rel.normalized()
			global_position.x = center.x + n2.x * basin_r
			global_position.z = center.z + n2.y * basin_r
			var vn := _buzzsaw_vel.x * n2.x + _buzzsaw_vel.z * n2.y
			if vn > 0.0:
				_buzzsaw_vel.x -= 2.0 * vn * n2.x
				_buzzsaw_vel.z -= 2.0 * vn * n2.y
				bounced = true
	if bounced:
		_buzzsaw_hit.clear()
		if is_instance_valid(_buzzsaw_node):
			_buzzsaw_node.shed_chakram_ring(global_position)
		# Bias slightly toward the player on bounce so every pass is thrilling!
		if is_instance_valid(_target):
			var to_p := (_target.global_position - global_position)
			to_p.y = 0.0
			if to_p.length_squared() > 0.5:
				_buzzsaw_vel = (_buzzsaw_vel.normalized() * 0.62 + to_p.normalized() * 0.38).normalized() * BUZZSAW_SPEED
	# Buzzsaw contact damage (20ft crystal disc around the spinning Sovereign)
	for victim in _candidates():
		if not _is_hostile(victim) or _buzzsaw_hit.has(victim):
			continue
		var off: Vector3 = victim.global_position - global_position
		if absf(off.y) > 1.85 or Vector2(off.x, off.z).length_squared() > 2.85 * 2.85:
			continue
		_buzzsaw_hit[victim] = true
		attacked.emit(self, _strike_damage() * 0.90, victim)
		if alive:
			Frost.apply_cold(victim, 2, kind, self)


func _fire_sovereign_spell(kind_id: String) -> void:
	var host_parent := get_parent() as Node3D
	if not is_instance_valid(host_parent):
		return
	var arena := _arena_info()
	var center: Vector3 = arena.center
	var basin_r: float = float(arena.radius)
	var twist: Node = arena.twist
	var cast_seed := _rng.randi()
	var dmg := _strike_damage()
	_fire_serial += 1
	var spell_node: Node3D = null
	match kind_id:
		"spears":
			spell_node = Spells.spawn_spears(host_parent, center, cast_seed, basin_r, dmg, self, false, 0.0)
			fire_stage.emit({
				"cast": _fire_serial, "spell": Spells.SPEARS, "cue": "release",
				"at": center, "seed": cast_seed, "basin_r": basin_r,
			})
		"pinball":
			spell_node = Spells.spawn_pinball(host_parent, center, cast_seed, basin_r, dmg, self, false, 0.0)
			fire_stage.emit({
				"cast": _fire_serial, "spell": Spells.PINBALL, "cue": "release",
				"at": center, "seed": cast_seed, "basin_r": basin_r,
			})
		"black_ice":
			_buzzsaw_hit.clear()
			var launch_dir := _strike_direction.normalized() if _strike_direction.length_squared() > 0.01 else Vector3.FORWARD
			_buzzsaw_vel = launch_dir * BUZZSAW_SPEED
			var b_node := Spells.spawn_black_ice(host_parent, center, basin_r, dmg, self, twist, false, 0.0)
			_buzzsaw_node = b_node as Spells.BlackIceRicochet
			spell_node = b_node
			fire_stage.emit({
				"cast": _fire_serial, "spell": Spells.BLACK_ICE, "cue": "release",
				"at": center, "seed": cast_seed, "basin_r": basin_r,
			})
		"chasm":
			spell_node = Spells.spawn_chasm(host_parent, center, cast_seed, dmg, self, false, 0.0)
			fire_stage.emit({
				"cast": _fire_serial, "spell": Spells.CHASM, "cue": "release",
				"at": center, "seed": cast_seed, "basin_r": basin_r,
			})
		"prism":
			var eye := global_position
			eye.y = center.y
			var shell_hp := maxf(140.0, max_health * 0.14)
			var p_node := Spells.spawn_prism(host_parent, eye, shell_hp, dmg, self, twist, false, 0.0)
			_prism_node = p_node as Spells.PrismCoreDetonation
			spell_node = p_node
			fire_stage.emit({
				"cast": _fire_serial, "spell": Spells.PRISM, "cue": "release",
				"at": eye, "seed": cast_seed, "basin_r": basin_r,
			})
	if is_instance_valid(spell_node):
		_active_spells.append(spell_node)


func trigger_awaken_fx() -> void:
	var host_parent := get_parent() as Node3D
	var at := global_position
	if is_instance_valid(host_parent):
		Spells.spawn_awaken_burst(host_parent, at, 0.0)
	_fire_serial += 1
	fire_stage.emit({
		"cast": _fire_serial, "spell": Spells.AWAKEN, "cue": "release", "at": at,
	})


func _enter_dead(announce: bool, severed := Vector3.ZERO, damage := 0.0, cleaved := Vector3.ZERO) -> void:
	_retire_spells()
	super(announce, severed, damage, cleaved)


func _retire_spells() -> void:
	_buzzsaw_node = null
	_prism_node = null
	for n in _active_spells:
		if is_instance_valid(n):
			Fx.retire(n)
	_active_spells.clear()
