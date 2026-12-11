extends "res://scripts/devil_mob_visual.gd"

## Imported eight-leg rig. Physics and attack clocks belong to OcularMob;
## this single manual sampler never emits gameplay events or moves its root.
const OCULAR_SCENES := {
	"ocular_spider": "res://assets/characters/ocular/ironwood_ocular_spider.glb",
	"ocular_spiderling": "res://assets/characters/ocular/ironwood_ocular_spiderling.glb",
}
const ACTION_CLIPS := {
	"idle": "Ocular_Idle", "walk": "Ocular_Walk", "run": "Ocular_Run",
	"gaze": "Ocular_Gaze", "stare": "Ocular_Stare", "leap": "Ocular_Jump",
	"skewer": "Ocular_Skewer", "bite": "Ocular_Bite", "hit": "Ocular_Hit",
	"death": "Ocular_Death",
}
var _ocular_action := "idle"
var _ocular_elapsed := 0.0
var _gait_phase := 0.0
var _idle_clock := 0.0
var _death_clock := 0.0
var _leap_flew := false
var _leap_landed := false
var _has_sac := false
var _sac: MeshInstance3D


func _scenes() -> Dictionary:
	return OCULAR_SCENES


func _data_table() -> Dictionary:
	var adult := {
		"idle": "Ocular_Idle", "walk": "Ocular_Walk", "run": "Ocular_Run",
		"attack": "Ocular_Bite", "hit": "Ocular_Hit", "death": "Ocular_Death",
		"walk_speed": 1.0625, "run_speed": 2.79310345, "run_threshold": 2.0,
		"walk_stride": 0.85, "run_stride": 1.35,
		"impact": 0.3, "duration": 0.8, "head_offset": Vector3(0, 0, -0.07),
		"head_radius": 0.65, "head_half": 0.3, "organic": true, "hover": 0.0,
	}
	var baby := adult.duplicate()
	for key in ["walk_speed", "run_speed", "walk_stride", "run_stride", "head_radius", "head_half"]:
		baby[key] = float(baby[key]) * 0.22
	baby["head_offset"] = adult["head_offset"] * 0.22
	baby["run_threshold"] = 0.65
	return {"ocular_spider": adult, "ocular_spiderling": baby}


func _ready() -> void:
	super()
	if _player == null:
		return
	_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for clip in ACTION_CLIPS.values():
		assert(_player.has_animation(clip), "Missing ocular action: " + str(clip))
	assert(_player.has_animation("Ocular_Land"), "Missing ocular landing")
	for key in ACTION_CLIPS:
		_player.get_animation(ACTION_CLIPS[key]).loop_mode = Animation.LOOP_LINEAR if key in ["idle", "walk", "run"] else Animation.LOOP_NONE
	_player.get_animation("Ocular_Land").loop_mode = Animation.LOOP_NONE
	_sac = _instance.find_child("OcularEggSac", true, false) as MeshInstance3D
	set_variant(_has_sac)
	_sample_ocular()


func _tune_materials() -> void:
	# Read-only palettes, meshes and images stay shared across a 50-body brood.
	for child in _instance.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.get_active_material(surface) as StandardMaterial3D
			if material != null:
				material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC


func set_tint(value: Color) -> void:
	if value != Color.WHITE and _paint.is_empty() and _instance != null:
		super._tune_materials()
	super.set_tint(value)


func set_variant(has_sac: bool) -> void:
	_has_sac = has_sac and mob_id != "ocular_spiderling"
	if is_instance_valid(_sac):
		_sac.visible = _has_sac


func set_action(action: String, elapsed: float, airborne: bool = false) -> void:
	if _dead or not ACTION_CLIPS.has(action):
		return
	if action == "death":
		die()
		_death_clock = maxf(0.0, elapsed)
		_sample_ocular()
		return
	if action != _ocular_action:
		_leap_flew = false
		_leap_landed = false
	_ocular_action = action
	_ocular_elapsed = maxf(0.0, elapsed)
	if action == "leap":
		if bool(profile.get("ocular_landed", false)):
			_leap_landed = true
		elif airborne:
			_leap_flew = true
		elif _leap_flew and not _leap_landed:
			_leap_landed = true
	_sample_ocular()


func set_combat(state: String, elapsed: float) -> void:
	# The inherited controller calls this before its ocular action hook. Retain
	# status for callers, but never let its humanoid/native sampler seize a clip.
	_combat_state = state
	_combat_time = elapsed
	if state == "DEAD":
		die()


func die(_direction: Vector3 = Vector3.ZERO) -> void:
	if _dead:
		return
	_dead = true
	_ocular_action = "death"
	_death_clock = 0.0
	set_process(true)
	_sample_ocular()


func _animate(delta: float) -> void:
	if _player == null or (_parked and not _dead):
		return
	if _dead:
		_death_clock += delta
	elif _ocular_action in ["walk", "run"]:
		var stride := float(_data["run_stride" if _ocular_action == "run" else "walk_stride"])
		_gait_phase = fposmod(_gait_phase + _speed * delta / stride, 1.0)
	else:
		_idle_clock += delta
	_sample_ocular()
	if _dead and _death_clock >= _player.get_animation("Ocular_Death").length:
		set_process(false)


func _sample_ocular() -> void:
	if _player == null:
		return
	var next_clip: String = ACTION_CLIPS[_ocular_action]
	var time := _ocular_elapsed
	if _dead:
		time = _death_clock
	elif _ocular_action == "idle":
		time = fposmod(_idle_clock, 2.0)
	elif _ocular_action in ["walk", "run"]:
		time = _gait_phase * _player.get_animation(next_clip).length
	elif _ocular_action == "leap":
		if _leap_landed:
			next_clip = "Ocular_Land"
			time = _ocular_elapsed
		elif _leap_flew:
			time = 0.35
	if _clip != next_clip or _player.current_animation != next_clip:
		_clip = next_clip
		_player.play(_clip, 0.0)
	_player.seek(minf(time, _player.get_animation(_clip).length), true)


func set_distance(distance: float) -> void:
	# LOD may hide surfaces, but cannot replace this manual clock with an
	# automatically advancing player or freeze a visible death collapse.
	if _instance != null:
		for child in _instance.find_children("*", "GeometryInstance3D", true, false):
			(child as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if distance <= MobLod.SHADOW_DISTANCE else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
