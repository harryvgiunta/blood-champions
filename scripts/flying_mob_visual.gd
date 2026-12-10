extends "res://scripts/devil_mob_visual.gd"
## The shared imported sampler owns rigs, materials, hit zones and locomotion.
## Flight never reverses a wingbeat or freezes it for lack of floor contact.

const FLYING_SCENES := {
	"cursed_grimoire": "res://assets/characters/flying/ironwood_cursed_grimoire.glb",
	"screech_bat": "res://assets/characters/flying/ironwood_screech_bat.glb",
}
const FLYING_DATA := {
	"cursed_grimoire": {
		"idle": "Grimoire_Idle", "walk": "Grimoire_Walk", "run": "Grimoire_Run",
		"attack": "Grimoire_Attack", "hit": "Grimoire_Hit", "death": "Grimoire_Death",
		"walk_speed": 2.0, "run_speed": 4.5, "run_threshold": 3.0,
		"impact": 0.5, "duration": 1.2, "head_offset": Vector3.ZERO,
		"head_radius": 0.24, "head_half": 0.18, "organic": false, "hover": 0.0,
	},
	"screech_bat": {
		"idle": "ScreechBat_Idle", "walk": "ScreechBat_Walk", "run": "ScreechBat_Run",
		"attack": "ScreechBat_Attack", "hit": "ScreechBat_Hit", "death": "ScreechBat_Death",
		"spray": "ScreechBat_Spray",
		"walk_speed": 3.0, "run_speed": 6.8, "run_threshold": 4.0,
		"impact": 0.5, "duration": 1.2, "head_offset": Vector3.ZERO,
		"head_radius": 0.19, "head_half": 0.15, "organic": true, "hover": 0.0,
	},
}

var _imported_basis := Basis.IDENTITY
var _flight_tilt := Vector2.ZERO
var _wanted_tilt := Vector2.ZERO

func _ready() -> void:
	super()
	if mob_id == "screech_bat" and _player != null:
		_imported_basis = _instance.basis
		_player.get_animation(str(_data.spray)).loop_mode = Animation.LOOP_LINEAR

func set_motion(velocity: Vector3, grounded: bool) -> void:
	super(velocity, grounded)
	if mob_id != "screech_bat" or _dead:
		return
	# The controller supplies post-collision travel, never desired steering.
	var local := global_basis.orthonormalized().inverse() * velocity
	_wanted_tilt = Vector2(clampf(local.y * 0.025, -0.16, 0.16), clampf(-local.x * 0.035, -0.28, 0.28))

func set_combat(state: String, time: float) -> void:
	if mob_id != "screech_bat" or _dead or state not in ["CAST", "RECOVER"]:
		super(state, time)
		return
	_combat_state = state
	_combat_time = time
	_last_state = state
	_hit_playing = false
	_attack_playing = false
	var target := str(_data.spray) if state == "CAST" and time >= 0.5 else str(_data.attack)
	if _clip != target:
		_clip = target
		_player.play(_clip, 0.0)
	_player.speed_scale = 0.0

func _scenes() -> Dictionary:
	return FLYING_SCENES

func _data_table() -> Dictionary:
	return FLYING_DATA

func _gait_rate(mode: String, _clip_name: String) -> float:
	return clampf(_speed / float(_data[mode + "_speed"]), 0.65, 1.6)

func _animate(delta: float) -> void:
	if _player == null:
		return
	if mob_id == "screech_bat":
		_flight_tilt = _flight_tilt.lerp(Vector2.ZERO if _dead else _wanted_tilt, 1.0 - exp(-delta * 10.0))
		# Always compose against the imported basis: no accumulated bone/root tilt
		# or scale drift, and the parent still owns yaw and boss sizing.
		_instance.basis = Basis(Vector3.BACK, _flight_tilt.y) * Basis(Vector3.RIGHT, _flight_tilt.x) * _imported_basis
	if _dead:
		return # AnimationPlayer plays Death once and holds its last pose.
	if _combat_state == "CAST":
		if mob_id == "screech_bat":
			var sample := clampf(_combat_time, 0.0, 0.5)
			if _combat_time >= 0.5:
				sample = fposmod(_combat_time - 0.5, _player.get_animation(str(_data.spray)).length)
			_player.seek(sample, true)
			return
		_player.seek(clampf(_combat_time, 0.0, 1.2), true)
		return
	if mob_id == "screech_bat" and _combat_state == "RECOVER":
		_player.seek(0.85 + clampf(_combat_time, 0.0, 0.35), true)
		return
	super(delta)

func die(_direction: Vector3 = Vector3.ZERO) -> void:
	if _dead or _player == null:
		return
	_dead = true
	_attack_playing = false
	_hit_playing = false
	_clip = str(_data.death)
	_player.speed_scale = 1.0
	_player.play(_clip, 0.05)
