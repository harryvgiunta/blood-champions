extends "res://scripts/devil_mob.gd"
## Captain Vane, The Rotten Sea Captain — Boss of The Drowned Causeway.
## Emerges from the Sunken Treasure Mound trap and unleashes 4 escalating
## bullet-hell & spatial-counterplay nautical spells:
##   1. The Phantom Broadside    — 20 spectral cannon ports + 50 pause-and-rocket shot + floor waves
##   2. Spiked Naval-Mine Pinball — 15 interactive ricocheting sea-mines (smackable into the Captain!)
##   3. Harpoon-Chain Guillotine — 12 crisscrossing low/high chains + 36 barnacle-saws + lightning snaps
##   4. The Maelstrom Turbine    — roaring 27m whirlpool current + 68 spinning nautical debris spiral

const Art := preload("res://scripts/tideborn_mob_visual.gd")
const Spells := preload("res://scripts/sea_captain_spells.gd")
const Causeway := preload("res://scripts/roguelite/drowned_causeway.gd")
const Fx := preload("res://scripts/vfx/mesh_vfx.gd")
const Sfx := preload("res://scripts/audio/sfx.gd")

const SEA_CAPTAIN := "sea_captain"

const CAPTAIN_PROFILES := {
	SEA_CAPTAIN: {
		"display": "Rotten Sea Captain",
		"kind": 117,
		"health": 168.0,
		"damage": 24.0,
		"reach": 3.45,
		"walk_speed": 1.65,
		"run_speed": 4.0,
		"orbit": 6.5,
		"sight": 46.0,
		"gold": 95,
		"radius": 0.72,
		"height": 2.35,
		"aim": 1.50,
		"windup": 0.78,
		"strike": 0.24,
		"recover": 0.58,
		"cooldown": 2.0,
		"lunge": 4.2,
		"turn": 7.5,
		"behaviour": "brute",
		"blood": 1.45,
	},
}

const SPELL_ORDER := ["broadside", "mines", "guillotine", "maelstrom"]
const SPELL_COOLDOWN := 7.2
const SPELL_COOLDOWN_ENRAGED := 5.6

var boss := true
var elite := true

var _spell_cd := 2.2
var _spell_cursor := 0
var _cast_kind := ""
var _cast_fired := false
var _cast_windup := 0.85
var _cast_duration := 1.45
var _active_spells: Array[Node3D] = []
var _maelstrom_node: Node3D = null


func _init() -> void:
	mob_id = SEA_CAPTAIN


func _profiles() -> Dictionary:
	return CAPTAIN_PROFILES


func _group_name() -> String:
	return "tideborn_mobs"


func _node_prefix() -> String:
	return "SeaCaptain_"


func _visual_script():
	return Art


func voice_id() -> String:
	return "sea_captain"


func wave_push_scale() -> float:
	return 0.08


func apply_rank(is_boss: bool) -> void:
	elite = true
	if is_boss:
		boss = true
	await super(is_boss)


func _ready() -> void:
	super()
	_spell_cursor = _rng.randi_range(0, SPELL_ORDER.size() - 1)
	_spell_cd = 1.8 if not has_meta(&"admin_practice") else 2.2


func _exit_tree() -> void:
	_retire_spells()


func take_damage(amount: float, source_id: int, headshot := false) -> void:
	if not replica:
		super(amount, source_id, headshot)


func stagger(seconds: float) -> void:
	if _cast_kind == "maelstrom" and is_instance_valid(_maelstrom_node):
		Fx.retire(_maelstrom_node)
		_maelstrom_node = null
	_cast_kind = ""
	super(seconds)


func _wave_weapon_in_range(distance: float) -> bool:
	return distance <= 34.0


func _arena_center_and_radius() -> Dictionary:
	var p := get_parent()
	while is_instance_valid(p):
		if p.has_method("is_causeway") and bool(p.call("is_causeway")):
			var lay: Variant = p.get("arena_layout")
			var sc := float(lay.get("XZ_SCALE")) if lay != null and lay.get("XZ_SCALE") != null else 1.0
			var c: Vector3 = (p as Node3D).global_position
			c.y = (p as Node3D).global_position.y + Causeway.WATER_Y
			return {"center": c, "radius": 28.0 * sc, "twist": p.get("twist")}
		p = p.get_parent()
	if is_inside_tree():
		for tw in get_tree().get_nodes_in_group("drowned_causeway_twist"):
			if not is_instance_valid(tw) or tw.is_queued_for_deletion():
				continue
			var st: Variant = tw.get("stage")
			var st_node: Node3D = st as Node3D if is_instance_valid(st) else (tw.get_parent() as Node3D)
			if is_instance_valid(st_node) and st_node.is_queued_for_deletion():
				continue
			if is_instance_valid(st_node):
				var lay: Variant = st_node.get("arena_layout")
				var sc := float(lay.get("XZ_SCALE")) if lay != null and lay.get("XZ_SCALE") != null else 1.0
				var c := st_node.global_position
				c.y = st_node.global_position.y + Causeway.WATER_Y
				return {"center": c, "radius": 28.0 * sc, "twist": tw}
			var c_tw := global_position
			c_tw.y = _floor_y(global_position)
			return {"center": c_tw, "radius": 24.0, "twist": tw}
		for st_raw in get_tree().get_nodes_in_group("roguelite_stage"):
			var st_any := st_raw as Node3D
			if not is_instance_valid(st_any) or st_any.is_queued_for_deletion():
				continue
			var c_any: Vector3 = st_any.call("middle") if st_any.has_method("middle") else st_any.global_position
			c_any.y = _floor_y(c_any)
			var r_any := clampf(float(st_any.call("play_radius")) * 0.65, 16.0, 28.0) if st_any.has_method("play_radius") else 24.0
			return {"center": c_any, "radius": r_any, "twist": null}
	var fallback := global_position
	fallback.y = _floor_y(global_position)
	return {"center": fallback, "radius": 24.0, "twist": null}


func _floor_y(from: Vector3) -> float:
	if not is_inside_tree():
		return from.y
	var hit := get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(from + Vector3.UP * 1.5, from - Vector3.UP * 5.0, 1))
	return float(Vector3(hit.position).y) if not hit.is_empty() else from.y


func _circle(delta: float, distance: float, direction: Vector3) -> void:
	_spell_cd = maxf(0.0, _spell_cd - delta)
	if _senses.seen and _spell_cd <= 0.0 and _attack_cooldown <= 0.0 and is_on_floor() and distance <= 36.0:
		var next_spell: String = SPELL_ORDER[_spell_cursor % SPELL_ORDER.size()]
		_spell_cursor += 1
		_begin_captain_spell(next_spell, direction)
		return
	super(delta, distance, direction)


func _begin_captain_spell(kind_id: String, direction: Vector3) -> void:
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
		"broadside":
			_cast_windup = 0.72
			_cast_duration = 1.45
			_spell_cd = (base_cd + 1.6) / maxf(0.5, difficulty_rate)
			_set_visual_cast("whistle")
		"mines":
			_cast_windup = 0.55
			_cast_duration = 1.15
			_spell_cd = (base_cd + 1.2) / maxf(0.5, difficulty_rate)
			_set_visual_cast("stomp")
		"guillotine":
			_cast_windup = 0.65
			_cast_duration = 1.35
			_spell_cd = (base_cd + 1.5) / maxf(0.5, difficulty_rate)
			_set_visual_cast("yank")
		"maelstrom":
			_cast_windup = 0.55
			_cast_duration = Spells.MaelstromTurbine.DURATION + 0.65
			_spell_cd = (base_cd + 2.4) / maxf(0.5, difficulty_rate)
			_set_visual_cast("spin")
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
		if _cast_kind == "maelstrom" and _cast_fired:
			# Spin anchor smoothly in the eye of the storm!
			rotation.y += delta * 6.5
		elif is_instance_valid(_target) and not _cast_fired:
			var to_t := _target.global_position - global_position
			to_t.y = 0.0
			if to_t.length_squared() > 0.001:
				_strike_direction = to_t.normalized()
				_face_intent = _strike_direction
		if not _cast_fired and _state_time >= _cast_windup:
			_cast_fired = true
			_fire_captain_spell(_cast_kind)
		if _state_time >= _cast_duration:
			_cast_kind = ""
			_enter("CIRCLE")
		return
	super(delta)


func _fire_captain_spell(kind_id: String) -> void:
	var host_parent := get_parent() as Node3D
	if not is_instance_valid(host_parent):
		return
	var arena := _arena_center_and_radius()
	var center: Vector3 = arena.center
	var basin_r: float = float(arena.radius)
	var twist: Node = arena.twist
	var cast_seed := _rng.randi()
	var dmg := _strike_damage()
	_fire_serial += 1
	var spell_node: Node3D = null
	match kind_id:
		"broadside":
			spell_node = Spells.spawn_broadside(host_parent, center, cast_seed, basin_r, dmg, self, false, 0.0)
			fire_stage.emit({
				"cast": _fire_serial, "spell": Spells.BROADSIDE, "cue": "release",
				"at": center, "seed": cast_seed, "basin_r": basin_r,
			})
		"mines":
			spell_node = Spells.spawn_mines(host_parent, center, cast_seed, basin_r, dmg, self, false, 0.0)
			# Trigger a simultaneous Drowned Causeway surge wave to rocket the 15 mines across the arena!
			if is_instance_valid(twist) and twist.has_method("trigger_surge") and int(twist.get("_phase")) == 0:
				twist.call("trigger_surge", -1, 0, 1.1, 2.8)
			fire_stage.emit({
				"cast": _fire_serial, "spell": Spells.MINES, "cue": "release",
				"at": center, "seed": cast_seed, "basin_r": basin_r,
			})
		"guillotine":
			var hub := global_position
			hub.y = center.y
			spell_node = Spells.spawn_guillotine(host_parent, hub, cast_seed, basin_r, dmg, self, false, 0.0)
			fire_stage.emit({
				"cast": _fire_serial, "spell": Spells.GUILLOTINE, "cue": "release",
				"at": hub, "seed": cast_seed, "basin_r": basin_r,
			})
		"maelstrom":
			var eye := global_position
			eye.y = center.y
			spell_node = Spells.spawn_maelstrom(host_parent, eye, dmg, self, twist, false, 0.0)
			_maelstrom_node = spell_node
			fire_stage.emit({
				"cast": _fire_serial, "spell": Spells.MAELSTROM, "cue": "release",
				"at": eye, "seed": cast_seed, "basin_r": basin_r,
			})
	if is_instance_valid(spell_node):
		_active_spells.append(spell_node)


func trigger_emerge_fx() -> void:
	var host_parent := get_parent() as Node3D
	var at := global_position
	if is_instance_valid(host_parent):
		Spells.spawn_emerge_burst(host_parent, at, 0.0)
	_fire_serial += 1
	fire_stage.emit({
		"cast": _fire_serial, "spell": Spells.EMERGE, "cue": "release", "at": at,
	})


func _enter_dead(announce: bool, severed := Vector3.ZERO, damage := 0.0, cleaved := Vector3.ZERO) -> void:
	_retire_spells()
	super(announce, severed, damage, cleaved)


func _retire_spells() -> void:
	if is_instance_valid(_maelstrom_node):
		Fx.retire(_maelstrom_node)
	_maelstrom_node = null
	for n in _active_spells:
		if is_instance_valid(n):
			Fx.retire(n)
	_active_spells.clear()
