extends "res://scripts/devil_mob.gd"
## The Lich — the first dedicated Watchers boss.
##
## A towering crowned undead arch-sorcerer on the 65-bone Archer rig carrying
## the ornate Soul Crook. Alternates four readable necromantic spells with
## staff-sweep melee when cornered, raises capped spectral thralls, and enters
## Phase 2 ("Unbound Phylactery") at 50% HP with faster casts, wider volleys,
## multi-point grave eruptions, and a dramatic awakening nova.

signal thrall_born(spec: Dictionary, at: Vector3)

const LichVisual = preload("res://scripts/warband/lich_visual.gd")
const LichSpells = preload("res://scripts/warband/lich_spells.gd")

const LICH_ID := "the_lich"
const DAMAGE_SOURCE := LichSpells.DAMAGE_SOURCE
const MAX_LIVE_THRALLS := 3
const PHASE2_SHARE := 0.50
const PHASE2_COOLDOWN_SCALE := 0.78
const PHASE2_WINDUP_SCALE := 0.88

const LICH_PROFILES := {
	LICH_ID: {
		"display": "The Lich", "kind": 96,
		"health": 135.0, "damage": 18.0, "reach": 2.9,
		"walk_speed": 1.85, "run_speed": 3.35, "orbit": 11.5,
		"sight": 42.0, "gold": 45,
		"radius": 0.46, "height": 2.05, "aim": 1.38,
		"windup": 0.68, "strike": 0.22, "recover": 0.68,
		"cooldown": 1.9, "lunge": 2.2, "turn": 7.5,
		"behaviour": "charger", "strafe": 0.75, "blood": 0.25,
		"packed": false, "roam": 4.0,
	},
}

var phase := 1
var spell_damage_scale := 1.0
var boss := false
var _lich_cooldowns: Dictionary = {}
var _lich_cast := ""
var _lich_left := -1.0
var _lich_points: Array = []
var _lich_facing := Vector3.FORWARD
var _lich_windup := 0.0
var _lich_tell: Node3D
var _lich_bolts: Array = []
var _thralls: Array[WeakRef] = []
var _summon_serial := 0
var _phase_entered := false
var _last_phase_wire := 1


func _init() -> void:
	mob_id = LICH_ID


func _profiles() -> Dictionary:
	return LICH_PROFILES


func _group_name() -> String:
	return "lich_bosses"


func _node_prefix() -> String:
	return "Lich_"


func _visual_script():
	return LichVisual


func voice_id() -> String:
	return "hollow_warden"


func fire_damage_source() -> int:
	return DAMAGE_SOURCE


func _fire_kit() -> Array[String]:
	return []


func casting() -> bool:
	return not _lich_cast.is_empty() or super()


func _ready() -> void:
	super()
	_lich_cooldowns = {
		LichSpells.SOUL_VOLLEY: 1.4,
		LichSpells.GRAVE_ERUPTION: 3.4,
		LichSpells.BLIGHT_NOVA: 2.0,
		LichSpells.CALL_DEAD: 5.5,
	}


func get_display_name() -> String:
	return "The Lich"


func rank_tag_height() -> float:
	if is_instance_valid(_visual) and _visual.has_method("drawn_height"):
		return maxf(super(), float(_visual.drawn_height()) * 2.22 + 0.45)
	return super() + 0.55


## Keep The Lich's crowned skull and ribcage intact rather than slicing it as flesh.
func note_arrow_headshot(_velocity: Vector3, _amount: float) -> void:
	pass


func note_cleave(_force: Vector3, _kind: String = "horizontal") -> void:
	pass


func _wave_weapon_in_range(distance: float) -> bool:
	return distance <= 22.0 and not DemonFireScript.cover_clips(self, get_aim_position(), _target.get_aim_position() if _target.has_method("get_aim_position") else _target.global_position + Vector3.UP)


func track_thrall(mob: Node3D) -> void:
	if is_instance_valid(mob):
		_thralls.append(weakref(mob))


func live_thrall_count() -> int:
	var count := 0
	var kept: Array[WeakRef] = []
	for ref in _thralls:
		var node = ref.get_ref()
		if is_instance_valid(node) and not node.is_queued_for_deletion() and node.get("alive") == true:
			kept.append(ref)
			count += 1
	_thralls = kept
	return count


func lich_cooldown(spell_id: String) -> float:
	return maxf(0.0, float(_lich_cooldowns.get(spell_id, 0.0)))


func take_damage(amount: float, source_id: int, headshot: bool = false) -> void:
	super(amount, source_id, headshot)
	if not replica and alive and not _phase_entered and max_health > 0.0 and health <= max_health * PHASE2_SHARE:
		_enter_phase_two()


func _enter_phase_two() -> void:
	if _phase_entered:
		return
	_phase_entered = true
	phase = 2
	if is_instance_valid(_visual) and _visual.has_method("set_phase"):
		_visual.set_phase(2)
	# Ready Call the Dead promptly when the phylactery breaks open.
	_lich_cooldowns[LichSpells.CALL_DEAD] = minf(lich_cooldown(LichSpells.CALL_DEAD), 1.5)
	_lich_cooldowns[LichSpells.SOUL_VOLLEY] = minf(lich_cooldown(LichSpells.SOUL_VOLLEY), 0.8)
	var parent := get_parent() as Node3D
	if is_instance_valid(parent):
		LichSpells.draw_nova(parent, global_position, float(LichSpells.SPELLS[LichSpells.PHASE_PULSE].radius), 2)
	_fire_serial += 1
	_emit_lich_stage("release", LichSpells.PHASE_PULSE, global_position, _lich_facing, [global_position],
		{"radius": float(LichSpells.SPELLS[LichSpells.PHASE_PULSE].radius)})


func _physics_process(delta: float) -> void:
	if not replica and alive:
		for key in _lich_cooldowns.keys():
			_lich_cooldowns[key] = maxf(0.0, float(_lich_cooldowns[key]) - delta)
		if casting() and _lich_left >= 0.0:
			_advance_lich_cast(delta)
	if casting() and _lich_left >= 0.0:
		if is_instance_valid(_visual):
			_face_intent = _lich_facing
			rotation.y = lerp_angle(rotation.y, atan2(-_lich_facing.x, -_lich_facing.z), clampf(delta * float(profile.turn), 0.0, 1.0))
			_visual.set_motion(Vector3.ZERO, is_on_floor())
			_visual.set_combat(state, _state_time)
		return
	super(delta)


func _circle(delta: float, distance: float, direction: Vector3) -> void:
	if not _senses.seen or not is_instance_valid(_target):
		super(delta, distance, direction)
		return
	if casting():
		_move_intent = Vector3.ZERO
		_move_speed = 0.0
		_face_intent = _lich_facing
		return
	# Try signature necromantic spells before falling back to movement / staff sweep.
	var gap := global_position.distance_to(_target.global_position)
	if _pick_lich_spell(gap, direction):
		_move_intent = Vector3.ZERO
		_move_speed = 0.0
		_face_intent = _lich_facing
		return
	var orbit := float(profile.orbit)
	if distance <= _contact_range() and _attack_cooldown <= 0.0 and not guard_up():
		_choose_attack()
		_enter("WINDUP")
		return
	var away := -direction
	if gap < 5.5:
		# Drift smoothly backward while circling rather than camping face-to-face.
		var tangent := Vector3(-direction.z, 0.0, direction.x) * _strafe_dir
		_move_intent = _steer((away * 0.72 + tangent * 0.55).normalized())
		_move_speed = float(profile.walk_speed)
	elif gap > orbit + 4.5:
		_move_intent = _steer(direction)
		_move_speed = float(profile.run_speed)
	else:
		var tangent := Vector3(-direction.z, 0.0, direction.x) * _strafe_dir
		_move_intent = _steer(tangent)
		_move_speed = float(profile.walk_speed) * 0.92
	_face_intent = direction


func _pick_lich_spell(gap: float, direction: Vector3) -> bool:
	if replica or not alive or state != "CIRCLE" or not _aggro_allowed(_target.global_position):
		return false
	if gap <= float(LichSpells.SPELLS[LichSpells.BLIGHT_NOVA].range) and lich_cooldown(LichSpells.BLIGHT_NOVA) <= 0.0:
		return begin_lich_spell(LichSpells.BLIGHT_NOVA, direction)
	if live_thrall_count() <= 1 and lich_cooldown(LichSpells.CALL_DEAD) <= 0.0 and gap <= float(LichSpells.SPELLS[LichSpells.CALL_DEAD].range):
		return begin_lich_spell(LichSpells.CALL_DEAD, direction)
	if gap <= float(LichSpells.SPELLS[LichSpells.GRAVE_ERUPTION].range) and lich_cooldown(LichSpells.GRAVE_ERUPTION) <= 0.0:
		if not DemonFireScript.cover_clips(self, _throw_point(), _target.global_position + Vector3.UP * 0.35):
			return begin_lich_spell(LichSpells.GRAVE_ERUPTION, direction)
	if gap <= float(LichSpells.SPELLS[LichSpells.SOUL_VOLLEY].range) and lich_cooldown(LichSpells.SOUL_VOLLEY) <= 0.0:
		var aim: Vector3 = _target.get_aim_position() if _target.has_method("get_aim_position") else _target.global_position + Vector3.UP
		if not DemonFireScript.cover_clips(self, _throw_point(), aim):
			return begin_lich_spell(LichSpells.SOUL_VOLLEY, direction)
	return false


## Start a named Lich spell cast immediately (used by boss AI and rehearsals).
func begin_lich_spell(spell_id: String, direction: Vector3 = Vector3.ZERO) -> bool:
	var row := LichSpells.spell(spell_id)
	if row.is_empty() or replica or not alive or casting():
		return false
	var flat := Vector3(direction.x, 0.0, direction.z)
	if flat.is_zero_approx():
		flat = (_target.global_position - global_position) if is_instance_valid(_target) else -global_basis.z
		flat.y = 0.0
	_lich_facing = flat.normalized() if not flat.is_zero_approx() else Vector3.FORWARD
	_face_intent = _lich_facing
	var cd_scale := PHASE2_COOLDOWN_SCALE if phase >= 2 else 1.0
	var wu_scale := PHASE2_WINDUP_SCALE if phase >= 2 else 1.0
	_lich_cast = spell_id
	_lich_windup = maxf(0.10, float(row.windup) * wu_scale)
	_lich_left = _lich_windup
	_lich_cooldowns[spell_id] = float(row.cooldown) * cd_scale
	_lich_points = _solve_points(spell_id, row)
	profile["cast_windup"] = _lich_windup
	profile["cast_style"] = 2 if spell_id in [LichSpells.GRAVE_ERUPTION, LichSpells.BLIGHT_NOVA, LichSpells.CALL_DEAD] else 0
	profile["pose_pitch"] = 0.0
	_enter("CAST")
	_voice.say("attack")
	var parent := get_parent() as Node3D
	if is_instance_valid(parent):
		var tell_radius := 1.15 if spell_id == LichSpells.CALL_DEAD else float(row.radius)
		var tell_pts := [_cast_origin()] if spell_id == LichSpells.SOUL_VOLLEY else _lich_points
		_lich_tell = LichSpells.tell(parent, spell_id, tell_pts, tell_radius, _lich_windup, phase)
	_fire_serial += 1
	_emit_lich_stage("begin", spell_id, _cast_origin() if spell_id == LichSpells.SOUL_VOLLEY else global_position,
		_lich_facing, [_cast_origin()] if spell_id == LichSpells.SOUL_VOLLEY else _lich_points,
		{"windup": _lich_windup, "radius": 1.15 if spell_id == LichSpells.CALL_DEAD else float(row.radius)})
	return true


func _solve_points(spell_id: String, _row: Dictionary) -> Array:
	match spell_id:
		LichSpells.BLIGHT_NOVA:
			return [_floor_point(global_position)]
		LichSpells.GRAVE_ERUPTION:
			var pts: Array = []
			var base := _target.global_position if is_instance_valid(_target) else global_position + _lich_facing * 7.0
			pts.append(_floor_point(base))
			if phase >= 2:
				var side := Vector3(-_lich_facing.z, 0.0, _lich_facing.x)
				pts.append(_floor_point(base + side * 4.0 + _lich_facing * 1.4))
				pts.append(_floor_point(base - side * 4.0 + _lich_facing * 1.4))
			return pts
		LichSpells.CALL_DEAD:
			var pts: Array = []
			var needed := mini(3 if phase >= 2 else 2, maxi(0, MAX_LIVE_THRALLS - live_thrall_count()))
			if needed <= 0:
				needed = 1
			var space := get_world_3d().direct_space_state if is_inside_tree() else null
			for i in needed:
				var candidate := global_position + _lich_facing.rotated(Vector3.UP, (float(i) - 0.5 * float(needed - 1)) * 1.05) * 3.1
				if space != null:
					var q := PhysicsRayQueryParameters3D.create(candidate + Vector3.UP * 2.5, candidate - Vector3.UP * 3.5, 1)
					var hit := space.intersect_ray(q)
					if not hit.is_empty():
						candidate = hit.position
				pts.append(candidate)
			return pts
	return [global_position]


func _floor_point(at: Vector3) -> Vector3:
	if not is_inside_tree():
		return at
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 2.0, at - Vector3.UP * 4.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.position if not hit.is_empty() else at


func _cast_origin() -> Vector3:
	if is_instance_valid(_visual) and _visual.has_method("cast_origin"):
		return _visual.cast_origin()
	return _throw_point()


func _advance_lich_cast(delta: float) -> void:
	_state_time += delta
	_lich_left -= delta
	if _lich_left > 0.0:
		return
	var spell_id := _lich_cast
	var pts := _lich_points.duplicate()
	var dir := _lich_facing
	_lich_cast = ""
	_lich_left = -1.0
	_clear_lich_tell()
	if state != "CAST" or not alive:
		return
	_visual.set_combat("CAST", _lich_windup)
	_resolve_lich_spell(spell_id, dir, pts)
	_enter("CIRCLE")
	_attack_cooldown = maxf(_attack_cooldown, 0.85)


func _resolve_lich_spell(spell_id: String, dir: Vector3, pts: Array) -> void:
	var row := LichSpells.spell(spell_id)
	var parent := get_parent() as Node3D
	if row.is_empty() or not is_instance_valid(parent):
		return
	row.damage = float(row.damage) * _rank_power * spell_damage_scale
	var radius := float(row.radius)
	match spell_id:
		LichSpells.SOUL_VOLLEY:
			var count := 5 if phase >= 2 else 3
			var spread := 24.0 if phase >= 2 else 15.0
			var origin := _cast_origin()
			var bolts := LichSpells.spawn_volley(parent, origin, dir, count, spread, row, self, phase)
			for b in bolts:
				_lich_bolts.append(b)
			_emit_lich_stage("release", spell_id, origin, dir, [origin],
				{"count": count, "spread": spread, "radius": radius})
		LichSpells.GRAVE_ERUPTION:
			LichSpells.draw_eruptions(parent, pts, radius, phase)
			_emit_lich_stage("release", spell_id, pts[0] if not pts.is_empty() else global_position, dir, pts, {"radius": radius})
			var hit_bodies := {}
			for pt in pts:
				if not pt is Vector3:
					continue
				for body: Node3D in DemonFireScript.bodies(self):
					if hit_bodies.has(body) or not is_instance_valid(body) or body == self or body.get("alive") == false or body.get("downed") == true:
						continue
					var off: Vector3 = body.global_position - (pt as Vector3)
					if absf(off.y) <= 2.6 and Vector2(off.x, off.z).length_squared() <= radius * radius:
						hit_bodies[body] = true
						DemonFireScript.wound(body, float(row.damage), self)
		LichSpells.BLIGHT_NOVA:
			LichSpells.draw_nova(parent, global_position, radius, phase)
			_emit_lich_stage("release", spell_id, global_position, dir, [global_position], {"radius": radius})
			for body: Node3D in DemonFireScript.bodies(self):
				if not is_instance_valid(body) or body == self or body.get("alive") == false or body.get("downed") == true:
					continue
				var off := body.global_position - global_position
				if absf(off.y) <= 2.2 and Vector2(off.x, off.z).length_squared() <= radius * radius:
					var aim: Vector3 = body.get_aim_position() if body.has_method("get_aim_position") else body.global_position + Vector3.UP
					if not DemonFireScript.cover_clips(self, get_aim_position(), aim):
						DemonFireScript.wound(body, float(row.damage), self, off.normalized())
		LichSpells.CALL_DEAD:
			LichSpells.draw_eruptions(parent, pts, 1.15, phase)
			_emit_lich_stage("release", spell_id, global_position, dir, pts, {"radius": 1.15})
			for pt in pts:
				if live_thrall_count() >= MAX_LIVE_THRALLS:
					break
				if not pt is Vector3 or not pt.is_finite():
					continue
				_summon_serial += 1
				var spec := {
					"kind": "watcher",
					"species": "hollow_runt",
					"arm": "club_makeshift",
					"summoned": true,
					"summoned_tint": LichSpells.colour_for(phase),
					"life": 0.65,
					"damage": 0.70,
					"seed": _summon_serial * 7919,
				}
				thrall_born.emit(spec, pt)


func _emit_lich_stage(cue: String, spell_id: String, at: Vector3, dir: Vector3,
		pts: Array, extra: Dictionary = {}) -> void:
	if replica or not fire_stage.has_connections():
		return
	var event := {
		"cue": cue,
		"cast": _fire_serial,
		"spell": spell_id,
		"at": at,
		"forward": dir,
		"points": pts,
		"phase": phase,
	}
	event.merge(extra, true)
	fire_stage.emit(event)


func _clear_lich_tell() -> void:
	if is_instance_valid(_lich_tell):
		_lich_tell.queue_free()
	_lich_tell = null


func _cancel_cast() -> void:
	if not _lich_cast.is_empty():
		_emit_lich_stage("cancel", _lich_cast, global_position, _lich_facing, _lich_points)
	_lich_cast = ""
	_lich_left = -1.0
	_clear_lich_tell()
	super()


func _release_fire() -> void:
	for bolt in _lich_bolts:
		if is_instance_valid(bolt):
			bolt.queue_free()
	_lich_bolts.clear()
	super()


func snapshot() -> Dictionary:
	var out := super()
	var action: Vector4 = out.x
	action.w = float(phase)
	out.x = action
	return out


func _apply_subclass_pose(packet: Dictionary, _admission: bool) -> void:
	var action: Vector4 = packet.get("x", Vector4.ZERO)
	var wire_phase := maxi(1, roundi(action.w))
	if wire_phase != _last_phase_wire:
		_last_phase_wire = wire_phase
		phase = wire_phase
		if is_instance_valid(_visual) and _visual.has_method("set_phase"):
			_visual.set_phase(phase)
