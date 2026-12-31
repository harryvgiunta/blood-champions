extends "res://scripts/devil_mob_visual.gd"
## The sanctuary natives use their own rigs, including the gargoyle's wing
## cycles. The physics controller supplies the clocks, never an animation key.
const MODELS := {
	"brimstone_ram": "res://assets/characters/sanctuary/ironwood_brimstone_ram.glb",
	"magma_salamander": "res://assets/characters/sanctuary/ironwood_magma_salamander.glb",
	"ashen_gargoyle": "res://assets/characters/sanctuary/ironwood_ashen_gargoyle.glb",
}
const CLIPS := {
	"brimstone_ram": {
		"idle": "BrimstoneRam_Idle", "walk": "BrimstoneRam_Walk", "run": "BrimstoneRam_Run",
		"attack": "BrimstoneRam_Attack", "hit": "BrimstoneRam_Hit", "death": "BrimstoneRam_Death",
		"walk_speed": 3.0, "run_speed": 14.0, "run_threshold": 7.0,
		"walk_stride": 1.8, "run_stride": 5.6, "impact": 0.95, "duration": 1.8,
		"head_radius": 0.32, "head_half": 0.16,
	},
	"magma_salamander": {
		"idle": "MagmaSalamander_Idle", "walk": "MagmaSalamander_Walk", "run": "MagmaSalamander_Run",
		"attack": "MagmaSalamander_Attack", "hit": "MagmaSalamander_Hit", "death": "MagmaSalamander_Death",
		"walk_speed": 1.4, "run_speed": 4.5, "run_threshold": 2.5,
		"walk_stride": 0.84, "run_stride": 1.35, "impact": 0.36, "duration": 0.967,
		"head_radius": 0.215, "head_half": 0.105,
	},
	"ashen_gargoyle": {
		"idle": "AshenGargoyle_Idle", "walk": "AshenGargoyle_Walk", "run": "AshenGargoyle_Run",
		"attack": "AshenGargoyle_Attack", "hit": "AshenGargoyle_Hit", "death": "AshenGargoyle_Death",
		"walk_speed": 2.7, "run_speed": 5.2, "run_threshold": 3.6,
		"impact": 0.60, "duration": 1.20, "head_radius": 0.16, "head_half": 0.105,
	},
}

func _scenes() -> Dictionary:
	return MODELS

func _data_table() -> Dictionary:
	return CLIPS

func set_combat(state: String, time: float) -> void:
	# The actual crossing is a distance-paced gallop between the authored
	# lowering and raising of the horns, not a stretched stationary swing.
	if mob_id == "brimstone_ram" and state == "STRIKE":
		_grounded = true # move_and_collide doesn't report slide floor flags.
		super("CIRCLE", time)
	else:
		super(state, time)

func _gait_rate(mode: String, clip: String) -> float:
	if mob_id == "ashen_gargoyle": return clampf(_speed / float(_data[mode + "_speed"]), 0.80, 1.3)
	if _combat_state == "ERUPT": return 0.55
	return super(mode, clip)

func _seek_attack() -> void:
	if mob_id != "brimstone_ram":
		super()
		return
	var sample := minf(_combat_time, float(_data.impact))
	if _combat_state == "RECOVER":
		sample = lerpf(_data.impact, _data.duration, clampf(_combat_time / float(profile.recover), 0.0, 1.0))
	_player.seek(sample, true)

func _animate(delta: float) -> void:
	if _combat_state == "CAST" and mob_id == "ashen_gargoyle" and not _dead:
		_player.seek(minf(_combat_time, float(_data.duration)), true)
		_blend_native_entry(smoothstep(0.0, 0.09, _combat_time))
		return
	if _combat_state == "CAST" and mob_id == "brimstone_ram" and not _dead:
		var dur := float(_data.duration)
		_player.seek(minf(_combat_time * 1.18, dur), true)
		_blend_native_entry(smoothstep(0.0, 0.08, _combat_time))
		return
	super(delta)

func die(_direction := Vector3.ZERO) -> void:
	if _dead: return
	_dead = true
	_clip = str(_data.death)
	_player.active = true
	_player.speed_scale = 1.0
	_player.play(_clip, 0.05)
