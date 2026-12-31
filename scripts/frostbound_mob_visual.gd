extends "res://scripts/devil_mob_visual.gd"
## Visual presentation for the three Frostbound creatures of the Pale Gorge.
## Physics controllers own locomotion, slide-charge travel, flight altitude and
## combat clocks; this node samples the authored GLB rigs and clips verbatim.

const MODELS := {
	"glacier_ram": "res://assets/characters/frostbound/ironwood_glacier_ram.glb",
	"shard_hound": "res://assets/characters/frostbound/ironwood_shard_hound.glb",
	"frost_valkyrie": "res://assets/characters/frostbound/ironwood_frost_valkyrie.glb",
	"rime_sapling": "res://assets/characters/frostbound/ironwood_rime_sapling.glb",
	"glacier_sovereign": "res://assets/characters/frostbound/ironwood_glacier_sovereign.glb",
}

const CLIPS := {
	"glacier_ram": {
		"idle": "GlacierRam_Idle",
		"walk": "GlacierRam_Walk",
		"run": "GlacierRam_Run",
		"attack": "GlacierRam_Attack",
		"hit": "GlacierRam_Hit",
		"death": "GlacierRam_Death",
		"walk_speed": 2.923,
		"run_speed": 12.96,
		"run_threshold": 7.0,
		"walk_stride": 1.9,
		"run_stride": 5.4,
		"impact": 0.85,
		"duration": 1.65,
		"head_radius": 0.36,
		"head_half": 0.18,
	},
	"shard_hound": {
		"idle": "ShardHound_Idle",
		"walk": "ShardHound_Walk",
		"run": "ShardHound_Run",
		"attack": "ShardHound_Attack",
		"hit": "ShardHound_Hit",
		"death": "ShardHound_Death",
		"walk_speed": 2.636,
		"run_speed": 9.6,
		"run_threshold": 3.6,
		"walk_stride": 1.45,
		"run_stride": 3.2,
		"impact": 0.3333,
		"duration": 0.783333,
		"head_radius": 0.21,
		"head_half": 0.11,
	},
	"frost_valkyrie": {
		"idle": "FrostValkyrie_Idle",
		"walk": "FrostValkyrie_Walk",
		"run": "FrostValkyrie_Run",
		"attack": "FrostValkyrie_Attack",
		"hit": "FrostValkyrie_Hit",
		"death": "FrostValkyrie_Death",
		"walk_speed": 2.7,
		"run_speed": 5.0233,
		"run_threshold": 3.7,
		"walk_stride": 2.7,
		"run_stride": 3.6,
		"impact": 0.62,
		"duration": 1.25,
		"head_radius": 0.16,
		"head_half": 0.12,
	},
	"rime_sapling": {
		"idle": "RimeSapling_Idle",
		"walk": "RimeSapling_Walk",
		"run": "RimeSapling_Run",
		"attack": "RimeSapling_AttackRight",
		"attack_left": "RimeSapling_AttackLeft",
		"attack_right": "RimeSapling_AttackRight",
		"attack_whip": "RimeSapling_AttackWhip",
		"hit": "RimeSapling_Hit",
		"death": "RimeSapling_Death",
		"walk_speed": 1.6875,
		"run_speed": 4.6875,
		"run_threshold": 2.8,
		"walk_stride": 1.35,
		"run_stride": 2.25,
		"impact": 0.34,
		"duration": 0.75,
		"whip_impact": 0.56,
		"whip_duration": 1.15,
		"head_radius": 0.18,
		"head_half": 0.16,
	},
	"glacier_sovereign": {
		"idle": "GlacierSovereign_Idle",
		"walk": "GlacierSovereign_Walk",
		"run": "GlacierSovereign_Run",
		"attack": "GlacierSovereign_Attack",
		"cast_slam": "GlacierSovereign_Slam",
		"cast_buzzsaw": "GlacierSovereign_Buzzsaw",
		"cast_cleave": "GlacierSovereign_Cleave",
		"cast_prism": "GlacierSovereign_Prism",
		"hit": "GlacierSovereign_Hit",
		"death": "GlacierSovereign_Death",
		"walk_speed": 1.74,
		"run_speed": 4.44,
		"run_threshold": 2.6,
		"walk_stride": 2.0,
		"run_stride": 3.2,
		"impact": 0.68,
		"duration": 1.35,
		"head_radius": 0.24,
		"head_half": 0.16,
	},
}

var _attack_variant := "right"
var _cast_variant := "slam"


func set_attack_variant(variant: String) -> void:
	_attack_variant = variant


func set_cast_variant(variant: String) -> void:
	_cast_variant = variant


func _scenes() -> Dictionary:
	return MODELS


func _data_table() -> Dictionary:
	return CLIPS


func set_combat(state: String, time: float) -> void:
	# During Glacier-Ram's committed straight-line ice slide-charge, drive the
	# head-lowered run cycle paced by actual velocity rather than stretching the
	# stationary attack clip; move_and_collide does not refresh floor flags.
	if mob_id == "glacier_ram" and state == "STRIKE":
		_grounded = true
		super("CIRCLE", time)
	elif mob_id == "rime_sapling" and state == "CAST":
		_combat_state = "CAST"
		_combat_time = time
		if _player != null and not _dead and _clip != str(_data.attack_whip):
			_clip = str(_data.attack_whip)
			_attack_playing = true
			_player.active = true
			_player.speed_scale = 0.0
			_player.play(_clip, 0.0)
	elif mob_id == "glacier_sovereign" and state == "CAST":
		_combat_state = "CAST"
		_combat_time = time
		var want_clip := str(_data.get("cast_" + _cast_variant, _data.attack))
		if _player != null and not _dead and _clip != want_clip and _player.has_animation(want_clip):
			_clip = want_clip
			_attack_playing = true
			_player.active = true
			_player.speed_scale = 0.0
			_player.play(_clip, 0.0)
	else:
		if mob_id == "rime_sapling" and state == "WINDUP":
			var want := str(_data.attack_left) if _attack_variant == "left" else str(_data.attack_right)
			_data = _data.duplicate()
			_data["attack"] = want
		super(state, time)


func _gait_rate(mode: String, clip: String) -> float:
	if mob_id == "frost_valkyrie":
		return clampf(_speed / maxf(0.01, float(_data[mode + "_speed"])), 0.80, 1.30)
	return super(mode, clip)


func _seek_attack() -> void:
	if mob_id != "glacier_ram":
		super()
		return
	var impact := float(_data.impact)
	var sample := minf(_combat_time, impact)
	if _combat_state == "RECOVER":
		var recover := maxf(0.01, float(profile.get("recover", 1.05)))
		sample = lerpf(impact, float(_data.duration), clampf(_combat_time / recover, 0.0, 1.0))
	_player.seek(sample, true)


func _animate(delta: float) -> void:
	if _combat_state == "CAST" and mob_id == "frost_valkyrie" and not _dead:
		_player.seek(minf(_combat_time, float(_data.duration)), true)
		_blend_native_entry(smoothstep(0.0, 0.09, _combat_time))
		return
	if _combat_state == "CAST" and mob_id == "rime_sapling" and not _dead:
		_player.seek(minf(_combat_time, float(_data.get("whip_duration", 1.15))), true)
		_blend_native_entry(smoothstep(0.0, 0.07, _combat_time))
		return
	if _combat_state == "CAST" and mob_id == "glacier_ram" and not _dead:
		_player.seek(minf(_combat_time * 1.18, float(_data.duration)), true)
		_blend_native_entry(smoothstep(0.0, 0.08, _combat_time))
		return
	if _combat_state == "CAST" and mob_id == "glacier_sovereign" and not _dead and _player != null:
		var anim: Animation = _player.get_animation(_clip) if _player.has_animation(_clip) else null
		var anim_len := anim.length if anim != null and anim.length > 0.05 else 1.2
		var sample := fmod(_combat_time, anim_len) if _cast_variant in ["buzzsaw", "prism"] else minf(_combat_time, anim_len)
		_player.seek(sample, true)
		_blend_native_entry(smoothstep(0.0, 0.08, _combat_time))
		return
	super(delta)


func die(_direction := Vector3.ZERO) -> void:
	if _dead:
		return
	_dead = true
	if _player == null:
		return
	_attack_playing = false
	_hit_playing = false
	_clip = str(_data.death)
	_player.active = true
	_player.speed_scale = 1.0
	_player.play(_clip, 0.05)
