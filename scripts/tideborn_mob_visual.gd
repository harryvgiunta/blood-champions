extends "res://scripts/devil_mob_visual.gd"
## Native rigged presentation for the Drowned Causeway's Tideborn faction:
## Anchor-Brute, Fin-Stalker, and Abyssal Mortar.
## Every gait stride, speed, duration, impact frame, and head envelope matches
## its adjacent JSON manifest so creature rehearsal gait cadence stays exact.

const MODELS := {
	"anchor_brute": "res://assets/characters/tideborn/ironwood_anchor_brute.glb",
	"fin_stalker": "res://assets/characters/tideborn/ironwood_fin_stalker.glb",
	"abyssal_mortar": "res://assets/characters/tideborn/ironwood_abyssal_mortar.glb",
	"reef_crab": "res://assets/characters/tideborn/ironwood_reef_crab.glb",
	"sea_captain": "res://assets/characters/tideborn/ironwood_sea_captain.glb",
}

const CLIPS := {
	"anchor_brute": {
		"idle": "AnchorBrute_Idle",
		"walk": "AnchorBrute_Walk",
		"run": "AnchorBrute_Run",
		"attack": "AnchorBrute_Attack",
		"hit": "AnchorBrute_Hit",
		"death": "AnchorBrute_Death",
		"walk_speed": 1.583,
		"run_speed": 3.529,
		"run_threshold": 2.35,
		"walk_stride": 1.9,
		"run_stride": 3.0,
		"impact": 0.85,
		"duration": 1.6,
		"head_radius": 0.24,
		"head_half": 0.16,
		"organic": true,
		"hover": 0.0,
	},
	"fin_stalker": {
		"idle": "FinStalker_Idle",
		"walk": "FinStalker_Walk",
		"run": "FinStalker_Run",
		"attack": "FinStalker_Attack",
		"hit": "FinStalker_Hit",
		"death": "FinStalker_Death",
		"walk_speed": 2.462,
		"run_speed": 6.72,
		"run_threshold": 3.80,
		"walk_stride": 1.6,
		"run_stride": 2.8,
		"impact": 0.42,
		"duration": 0.95,
		"head_radius": 0.20,
		"head_half": 0.10,
		"organic": true,
		"hover": 0.0,
	},
	"abyssal_mortar": {
		"idle": "AbyssalMortar_Idle",
		"walk": "AbyssalMortar_Walk",
		"run": "AbyssalMortar_Run",
		"attack": "AbyssalMortar_Attack",
		"hit": "AbyssalMortar_Hit",
		"death": "AbyssalMortar_Death",
		"walk_speed": 2.05,
		"run_speed": 3.35,
		"run_threshold": 2.65,
		"walk_stride": 1.35,
		"run_stride": 1.95,
		"impact": 0.82,
		"duration": 1.5,
		"head_radius": 0.42,
		"head_half": 0.24,
		"muzzle_rest": Vector3(0.0, 1.84016, -0.78359),
		"muzzle_attack_release": Vector3(0.0, 2.18198, -0.31948),
		"organic": true,
		"hover": 0.0,
	},
	"reef_crab": {
		"idle": "ReefCrab_Idle",
		"walk": "ReefCrab_Walk",
		"run": "ReefCrab_Run",
		"attack": "ReefCrab_Attack",
		"hit": "ReefCrab_Hit",
		"death": "ReefCrab_Death",
		"walk_speed": 2.30,
		"run_speed": 5.80,
		"run_threshold": 3.55,
		"walk_stride": 1.84,
		"run_stride": 2.55,
		"impact": 0.36,
		"duration": 0.883333,
		"head_radius": 0.24,
		"head_half": 0.14,
		"organic": true,
		"hover": 0.0,
	},
	"sea_captain": {
		"idle": "SeaCaptain_Idle",
		"walk": "SeaCaptain_Walk",
		"run": "SeaCaptain_Run",
		"attack": "SeaCaptain_Attack",
		"cast_whistle": "SeaCaptain_Whistle",
		"cast_stomp": "SeaCaptain_Stomp",
		"cast_yank": "SeaCaptain_Yank",
		"cast_spin": "SeaCaptain_Spin",
		"hit": "SeaCaptain_Hit",
		"death": "SeaCaptain_Death",
		"walk_speed": 1.65,
		"run_speed": 4.0,
		"run_threshold": 2.4,
		"walk_stride": 1.9,
		"run_stride": 3.0,
		"impact": 0.78,
		"duration": 1.45,
		"head_radius": 0.24,
		"head_half": 0.16,
		"organic": true,
		"hover": 0.0,
	},
}

const SUBMERGED_OFFSET_Y := -0.34
const SUBMERGED_MIN_SPEED := 3.2
const BURROWED_OFFSET_Y := -0.18

## Driven by TidebornMob during high-speed flooded water skims so the
## Fin-Stalker's 1.22 m dorsal fin & gill ridge slice menacingly above the tide.
var submerged := false
## Driven by Abyssal Mortar when dug into the floor/wall to shell vs uprooted & scuttling.
var burrowed := false
var _cast_variant := "whistle"


func set_cast_variant(variant: String) -> void:
	_cast_variant = variant


func _scenes() -> Dictionary:
	return MODELS


func _data_table() -> Dictionary:
	return CLIPS


func _build_sampler() -> void:
	super()
	if _skeleton != null and mob_id in ["anchor_brute", "sea_captain"]:
		var anchor_idx := _skeleton.find_bone("anchor_bone")
		if anchor_idx >= 0:
			_strike_bone = anchor_idx
	elif _skeleton != null and mob_id == "reef_crab":
		var claw_idx := _skeleton.find_bone("Claw_R_Lower")
		if claw_idx < 0:
			claw_idx = _skeleton.find_bone("Claw_L_Lower")
		if claw_idx >= 0:
			_strike_bone = claw_idx


func set_combat(state: String, time: float) -> void:
	if mob_id == "sea_captain" and state == "CAST":
		_combat_state = "CAST"
		_combat_time = time
		var want_clip := str(_data.get("cast_" + _cast_variant, _data.attack))
		if _player != null and not _dead and _clip != want_clip and _player.has_animation(want_clip):
			_clip = want_clip
			_attack_playing = true
			_player.active = true
			_player.speed_scale = 0.0
			_player.play(_clip, 0.0)
		return
	super(state, time)


func muzzle_world_position(release: bool = true) -> Vector3:
	if _data == null or _data.is_empty():
		return global_position + Vector3.UP * 1.85
	var key := "muzzle_attack_release" if release else "muzzle_rest"
	var local_muzzle: Vector3 = _data.get(key, Vector3(0.0, 1.85, -0.5))
	return global_transform * local_muzzle


func _animate(delta: float) -> void:
	if _combat_state == "CAST" and mob_id == "sea_captain" and not _dead and _player != null:
		var anim: Animation = _player.get_animation(_clip) if _player.has_animation(_clip) else null
		var anim_len := anim.length if anim != null and anim.length > 0.05 else 1.2
		var sample := fmod(_combat_time, anim_len) if _cast_variant == "spin" else minf(_combat_time, anim_len)
		_player.seek(sample, true)
		_blend_native_entry(smoothstep(0.0, 0.08, _combat_time))
		return
	super(delta)
	if _dead or _instance == null:
		return
	if mob_id == "abyssal_mortar":
		var b_target := BURROWED_OFFSET_Y if burrowed else 0.0
		_instance.position.y = lerpf(_instance.position.y, b_target, clampf(delta * 7.0, 0.0, 1.0))
		if not burrowed and absf(_instance.position.y) < 0.002:
			_instance.position.y = 0.0
		return
	if mob_id != "fin_stalker":
		return
	var dipping: bool = submerged \
		and not _attack_playing \
		and not _hit_playing \
		and _combat_state not in ["WINDUP", "STRIKE", "RECOVER", "STAGGER", "DEAD"] \
		and _speed >= SUBMERGED_MIN_SPEED
	var target_y := SUBMERGED_OFFSET_Y if dipping else 0.0
	var rate := 8.5 if dipping else 18.0
	_instance.position.y = lerpf(_instance.position.y, target_y, clampf(delta * rate, 0.0, 1.0))
	if not dipping and absf(_instance.position.y) < 0.002:
		_instance.position.y = 0.0


func die(_direction := Vector3.ZERO) -> void:
	if _dead:
		return
	_dead = true
	_attack_playing = false
	_hit_playing = false
	submerged = false
	burrowed = false
	if _instance != null and not is_zero_approx(_instance.position.y):
		if DisplayServer.get_name() == "headless":
			_instance.position.y = 0.0
		else:
			var tw := create_tween()
			tw.tween_property(_instance, "position:y", 0.0, 0.16)
	if _player == null:
		return
	_clip = str(_data.death)
	_player.active = true
	_player.speed_scale = 1.0
	_player.play(_clip, 0.05)
