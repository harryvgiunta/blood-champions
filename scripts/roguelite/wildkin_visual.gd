extends "res://scripts/forest_mob_visual.gd"
## One native GLB and mixer per actor. Rank changes the parent scale, not a
## joint's rest axes. Only the authored take drives the striking limb.

const WOLF_SCENE := "res://assets/characters/ironwood_wolf.glb"
const WOLF_DATA := {"idle":"Wolf_Idle_Loop", "walk":"Wolf_Trot_Loop", "run":"Wolf_Trot_Loop",
	"attack":"Wolf_Attack", "death":"Wolf_Death", "impact":0.65, "duration":1.50,
	"walk_speed":1.15/0.60, "run_speed":1.15/0.60, "run_threshold":2.0,
	"walk_stride":1.15, "run_stride":1.15, "organic":true,
	"head_radius":0.55, "head_half":0.18}

var _local_travel := Vector3.ZERO
var _lean := Vector2.ZERO
var _support := Vector3.UP
var _wound_left := 0.0
var _death_force := Vector3.ZERO
var _death_time := 0.0
var _death_held := false
var _death_entry_basis := Basis.IDENTITY


func _scenes() -> Dictionary:
	return {"wolf": WOLF_SCENE} if mob_id == "wolf" else super()


func _data_table() -> Dictionary:
	return {"wolf": WOLF_DATA} if mob_id == "wolf" else super()


func _build_sampler() -> void:
	super()
	# A club overlay measured on a watcher's arm doesn't belong on an authored
	# bite, rake, warden swing or root slam, even if a joint name matches.
	_swing_bones.clear()
	if mob_id == "wolf":
		_strike_bone = _skeleton.find_bone("jaw")


func set_motion(travel: Vector3, grounded: bool) -> void:
	super(travel, grounded)
	_local_travel = global_basis.orthonormalized().inverse() * travel / _rank_size


func set_support_normal(normal: Vector3) -> void:
	_support = global_basis.orthonormalized().inverse() * normal.normalized()


func set_combat(state: String, time: float) -> void:
	# The body's death receipt supplies the fall direction (also on a replica).
	if _dead or state == "DEAD":
		return
	if state == "STAGGER":
		_wound_left = 0.0
		_attack_playing = false
		_hit_playing = true
		_combat_time = time
		_combat_state = state
		_last_state = state
		# The wolf has no authored flinch. Brace its planted idle and recoil
		# through the model holder, never through a fabricated humanoid clip.
		var hit := stagger_clip()
		_sample_once(hit if not hit.is_empty() else str(_data.idle), time)
		return
	if _last_state == "STAGGER":
		_hit_playing = false
	if state in ["WINDUP", "STRIKE", "RECOVER"]:
		_wound_left = 0.0
		var selected := str(_attack_entry().clip)
		if not _attack_playing or _clip != selected:
			_clip = selected
			_player.play(selected, 0.0)
		_attack_playing = true
		_hit_playing = false
		_last_state = state
		_combat_state = state
		_combat_time = time
		_player.speed_scale = 0.0
		_seek_attack() # Includes the physics tick that books the blow.
		return
	if state == "CAST":
		_wound_left = 0.0
	if _wound_left > 0.0:
		_combat_state = state
		return
	super(state, time)


func wound() -> void:
	if _dead or _combat_state in ["WINDUP", "STRIKE", "RECOVER", "CAST", "STAGGER"]:
		return # An ordinary nick cannot conceal a committed blow.
	var hit := str(_data.get("hit", ""))
	_wound_left = _player.get_animation(hit).length if has_clip(hit) else 0.24
	if has_clip(hit):
		_sample_once(hit, 0.0)


func _sample_once(clip: String, seconds: float) -> void:
	if _clip != clip:
		_clip = clip
		_player.play(clip, 0.0)
	_player.speed_scale = 0.0
	_player.seek(clampf(seconds, 0.0, _player.get_animation(clip).length), true)


func _animate(delta: float) -> void:
	if _dead:
		_advance_death(delta)
		return
	var tilt := Vector2.ZERO
	if _combat_state == "STAGGER" or _wound_left > 0.0:
		var hit := str(_data.get("hit", ""))
		if _wound_left > 0.0:
			_wound_left = maxf(0.0, _wound_left - delta)
			if has_clip(hit):
				_sample_once(hit, _player.get_animation(hit).length - _wound_left)
		if mob_id == "wolf":
			var t := _combat_time if _combat_state == "STAGGER" else 0.24 - _wound_left
			tilt.x = 0.09 * sin(PI * clampf(t / 0.24, 0.0, 1.0))
	elif not _attack_playing:
		super(delta)
		if _grounded and _speed > MOVE_THRESHOLD:
			# A small planted lean into travel and grade, faded in the air. No
			# integration of the prior displayed transform into the bone pose.
			tilt.x = clampf(_local_travel.z * 0.009, -0.09, 0.09)
			tilt.y = clampf(-_local_travel.x * 0.018, -0.09, 0.09)
			if _combat_state == "SLIDE":
				tilt.x = -0.19
	if _grounded:
		# Split the grade with the rig instead of lifting the full length of
		# a wolf's downhill paws off the soil. The capsule stays upright.
		tilt += Vector2(clampf(_support.z, -0.36, 0.36), clampf(-_support.x, -0.36, 0.36)) * 0.55
	_lean = _lean.lerp(tilt, 1.0 - exp(-delta * 14.0))
	_instance.basis = Basis(Vector3.RIGHT, _lean.x) * Basis(Vector3.BACK, _lean.y)


func die(direction: Vector3 = Vector3.ZERO) -> void:
	if _dead:
		return
	_dead = true
	_hit_playing = false
	_attack_playing = false
	_death_time = 0.0
	_death_force = direction
	# A far-away actor can have an inactive mixer. Spend just this last clip
	# on the manual sampler; a parked gait must not turn into a standing corpse.
	_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_player.active = true
	_clip = str(_data.death)
	_start_native_take() # the worn pose, not the idle pose the clip starts in
	_death_entry_basis = _instance.basis
	_advance_death(0.0)
	if is_instance_valid(_held):
		_held.hide()


func _advance_death(delta: float) -> void:
	if _death_held:
		return
	_death_time += delta
	var duration := _player.get_animation(_clip).length
	_sample_once(_clip, _death_time)
	var entry := smoothstep(0.0, 0.09, _death_time)
	_blend_native_entry(entry)
	_instance.basis = _death_entry_basis.slerp(Basis.IDENTITY, entry)
	if _death_time >= duration:
		_death_held = true
		_player.pause()
		set_process(false)
		CorpsePhysics.start_limp(self, _death_force)
