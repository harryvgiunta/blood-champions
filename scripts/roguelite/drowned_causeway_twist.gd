class_name DrownedCausewayTwist
extends Node3D
## Drowned Causeway Biome Combat Twist — Periodic Crashing Surge Waves.
## Mounted as a child of RogueliteStage when `biome_id == "drowned_causeway"`.
##
## Every 15–20 seconds (first wave 9–12 s into an active fight), the host picks
## one of the three flooded drainage lanes (south / mid / north) and sweep
## direction (+X West->East or -X East->West), broadcasts one reliable
## `biome_twist` event, telegraphs with a boiling undertow strip & frothing
## sea-wall arch for 2.2 s, then sweeps a sculpted 3D curling wave wall across
## the lane over 3.2 s — washing players and light enemies sideways while heavy
## Anchor-Brutes brace and wall-bolted Abyssal Mortars hold fast.

signal twist_event(event: Dictionary)

const Causeway := preload("res://scripts/roguelite/drowned_causeway.gd")
const Fx := preload("res://scripts/vfx/mesh_vfx.gd")
const Sfx := preload("res://scripts/audio/sfx.gd")

const BIOME_ID := Causeway.ID
const FIRST_INTERVAL_MIN := 9.0
const FIRST_INTERVAL_MAX := 12.0
const INTERVAL_MIN := 15.0
const INTERVAL_MAX := 20.0
const WARN_SECONDS := 2.2
const TRANSIT_SECONDS := 3.2

const WAVE_HEIGHT := 3.55
const WAVE_DEPTH := 5.6
const WAVE_BAND_HALF_X := 3.2
const WAVE_OVERHANG_MARGIN := 2.4

const PLAYER_CURRENT_SPEED := 13.5
const PLAYER_DASH_CURRENT_SPEED := 2.2
const MOB_PUSH_SPEED := 14.5
const MOB_PUSH_RATE := 9.0

const WATER_FOAM := Color("dffaff")
const WATER_CYAN := Color("5ad8ec")

enum Phase { IDLE, WARN, TRANSIT }

const UNDERTOW_SHADER_CODE := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform sampler2D foam_map : filter_linear_mipmap, repeat_enable;
uniform float flow_dir = 1.0;
uniform float intensity = 1.0;
uniform float progress = 0.0;
uniform vec4 foam_color : source_color = vec4(0.84, 0.97, 1.0, 1.0);
uniform vec4 cyan_color : source_color = vec4(0.18, 0.68, 0.80, 1.0);

void fragment() {
	float t = TIME;
	vec2 uv_a = vec2(UV.x * 5.5 - flow_dir * t * 1.15, UV.y * 2.2 + sin(UV.x * 12.0 + t * 2.0) * 0.04);
	vec2 uv_b = vec2(UV.x * 8.5 - flow_dir * t * 1.85, UV.y * 3.4 - t * 0.25);
	vec3 fa = texture(foam_map, uv_a).rgb;
	vec3 fb = texture(foam_map, uv_b).rgb;
	float streak = clamp(fa.r * 0.62 + fb.r * 0.56, 0.0, 1.0);
	// Directional warning chevrons sliding along the sweep direction.
	float chev_u = fract(UV.x * 10.0 - flow_dir * t * 2.2 - abs(UV.y - 0.5) * 1.6);
	float chevron = smoothstep(0.62, 0.84, chev_u) * (1.0 - smoothstep(0.86, 0.98, chev_u));
	// Soft lateral lane borders and outer ends.
	float edge_z = smoothstep(0.0, 0.16, UV.y) * (1.0 - smoothstep(0.84, 1.0, UV.y));
	float edge_x = smoothstep(0.0, 0.05, UV.x) * (1.0 - smoothstep(0.95, 1.0, UV.x));
	float border_band = (smoothstep(0.0, 0.08, UV.y) * (1.0 - smoothstep(0.08, 0.20, UV.y)))
		+ (smoothstep(0.80, 0.92, UV.y) * (1.0 - smoothstep(0.92, 1.0, UV.y)));
	float pulse = 0.72 + 0.28 * sin(t * 7.5 + progress * 4.0);
	float foam = clamp(streak * 0.82 + chevron * 0.58 + border_band * 0.65, 0.0, 1.0);
	vec3 col = mix(cyan_color.rgb, foam_color.rgb, smoothstep(0.28, 0.82, foam));
	ALBEDO = col * (0.95 + 0.55 * progress) * pulse;
	ALPHA = clamp((0.18 + foam * 0.56) * edge_z * edge_x * intensity * (0.55 + 0.45 * progress), 0.0, 0.86);
}
"""

static var _undertow_shader: Shader
static var _wave_meshes: Dictionary = {}

var stage: Node3D
var director = null
var world = null
var client := false
var enabled := true
var lanes: Array[Dictionary] = []

var _configured := false
var _rng := RandomNumberGenerator.new()
var _cooldown := 10.5
var _last_lane := -1
var _wave_serial := 0
var _last_received_serial := 0

var _phase: int = Phase.IDLE
var _active_lane_idx := -1
var _active_lane: Dictionary = {}
var _active_dir := 1
var _active_warn := WARN_SECONDS
var _active_transit := TRANSIT_SECONDS
var _wave_elapsed := 0.0
var _wave_x := 0.0
var _crash_played := false

var _undertow_node: MeshInstance3D
var _undertow_mat: ShaderMaterial
var _breach_root: Node3D
var _breach_swell: MeshInstance3D
var _wave_root: Node3D
var _wave_mesh: MeshInstance3D
var _wave_mat: ShaderMaterial
var _wave_spray: GPUParticles3D

var _maelstrom_active := false
var _maelstrom_center := Vector3.ZERO
var _maelstrom_radius := 27.0
var _maelstrom_pull := 6.2
var _maelstrom_swirl := 5.4


## Driven by the Rotten Sea Captain's Maelstrom Turbine spell so the whirlpool
## physically pulls players inward and swirls them tangentially across the flooded floor.
func set_maelstrom(active: bool, center: Vector3 = Vector3.ZERO, radius: float = 27.0,
		pull_speed: float = 6.2, swirl_speed: float = 5.4) -> void:
	_maelstrom_active = active
	_maelstrom_center = center
	_maelstrom_radius = maxf(1.0, radius)
	_maelstrom_pull = pull_speed
	_maelstrom_swirl = swirl_speed


func _init() -> void:
	name = "DrownedCausewayTwist"
	process_physics_priority = -5


func _ready() -> void:
	add_to_group("drowned_causeway_twist")
	if not _configured and get_parent() is Node3D:
		setup(get_parent() as Node3D, director, client)


func _exit_tree() -> void:
	clear()


## Unified floor-mount entry point matching PaleGorgeTwist.begin_floor(director, stage).
func begin_floor(run_director, stage_node: Node3D = null) -> void:
	var target_stage: Node3D = stage_node if stage_node != null else (get_parent() as Node3D)
	var is_remote := bool(run_director.is_client()) if is_instance_valid(run_director) and run_director.has_method("is_client") else false
	var seed_val := int(run_director.get("run_seed")) if is_instance_valid(run_director) and run_director.get("run_seed") != null else 0
	setup(target_stage, run_director, is_remote, seed_val)


## Initialize against a mounted RogueliteStage (and optional RunDirector).
func setup(stage_node: Node3D, run_director = null, remote: bool = false, rng_seed: int = 0) -> void:
	stage = stage_node
	director = run_director
	world = director.get("world") if director != null else null
	client = remote
	_configured = true
	_refresh_lanes()
	var seed_val := rng_seed
	if seed_val == 0 and stage != null:
		seed_val = int(stage.get("seed_value")) ^ (int(stage.get("stage_index")) * 7919) ^ 0x5049e7
	if seed_val == 0:
		seed_val = 0x5049e7
	_rng.seed = seed_val
	_last_lane = -1
	_wave_serial = 0
	_last_received_serial = 0
	_cooldown = _rng.randf_range(FIRST_INTERVAL_MIN, FIRST_INTERVAL_MAX)
	_retire_visuals()
	_phase = Phase.IDLE


func _refresh_lanes() -> void:
	if stage == null:
		return
	var lay = stage.get("arena_layout")
	if lay != null:
		lanes = Causeway.wave_lanes(lay)


func _encounter_live() -> bool:
	if not enabled:
		return false
	if director == null:
		return true
	return bool(director.get("run_active")) \
		and bool(director.get("wave_active")) \
		and not bool(director.get("level_cleared")) \
		and not bool(director.get("shop_level"))


func _physics_process(delta: float) -> void:
	if is_queued_for_deletion():
		return
	if lanes.is_empty():
		_refresh_lanes()
	if _phase != Phase.IDLE:
		_step_active_wave(delta)
		return
	if client or lanes.is_empty() or not _encounter_live():
		return
	_cooldown -= delta
	if _cooldown <= 0.0:
		trigger_surge()


## Host-authoritative trigger for a Crashing Surge Wave. When lane_idx < 0 or
## dir == 0, selects deterministically from `_rng` without immediate lane repeat.
func trigger_surge(lane_idx: int = -1, dir: int = 0, warn: float = WARN_SECONDS,
		transit: float = TRANSIT_SECONDS) -> Dictionary:
	if lanes.is_empty():
		_refresh_lanes()
	if lanes.is_empty():
		return {}
	var chosen := lane_idx
	if chosen < 0 or chosen >= lanes.size():
		if lanes.size() == 1:
			chosen = 0
		else:
			chosen = _rng.randi_range(0, lanes.size() - 1)
			if chosen == _last_lane:
				chosen = (chosen + 1 + _rng.randi_range(0, lanes.size() - 2)) % lanes.size()
	var sweep_dir := dir
	if sweep_dir == 0:
		sweep_dir = 1 if (_rng.randi() & 1) == 0 else -1
	else:
		sweep_dir = 1 if sweep_dir > 0 else -1
	_last_lane = chosen
	_wave_serial += 1
	_cooldown = _rng.randf_range(INTERVAL_MIN, INTERVAL_MAX)

	var packet := _build_packet(chosen, sweep_dir, warn, transit, 0.0)
	_start_wave(chosen, sweep_dir, warn, transit, 0.0)
	_emit_packet(packet, 0)
	return packet


func _build_packet(lane_idx: int, dir: int, warn: float, transit: float, elapsed: float) -> Dictionary:
	var packet := {
		"t": "biome_twist",
		"biome": BIOME_ID,
		"op": "surge",
		"lane": lane_idx,
		"dir": dir,
		"warn": warn,
		"transit": transit,
		"serial": _wave_serial,
	}
	if elapsed > 0.001:
		packet["elapsed"] = elapsed
	if director != null:
		packet["seed"] = int(director.get("run_seed"))
		packet["field"] = int(director.get("_floor_serial"))
		packet["tick"] = Engine.get_physics_frames()
	return packet


func _emit_packet(packet: Dictionary, peer: int = 0) -> void:
	twist_event.emit(packet)
	if director == null or client:
		return
	if peer > 1 and director.has_method("_send_to"):
		director.call("_send_to", peer, packet)
	elif director.has_method("_broadcast"):
		director.call("_broadcast", packet)


## Co-op guest event receiver for reliable `biome_twist` packets.
func apply_event(event: Dictionary) -> void:
	if str(event.get("t", "")) != "biome_twist":
		return
	if str(event.get("biome", "")) != BIOME_ID:
		return
	if str(event.get("op", "")) != "surge":
		return
	var serial := int(event.get("serial", 0))
	if serial > 0 and serial <= _last_received_serial:
		return
	if serial > 0:
		_last_received_serial = serial
	if lanes.is_empty():
		_refresh_lanes()
	if lanes.is_empty():
		return
	var lane_idx := clampi(int(event.get("lane", 0)), 0, lanes.size() - 1)
	var dir := 1 if int(event.get("dir", 1)) >= 0 else -1
	var warn := maxf(0.1, float(event.get("warn", WARN_SECONDS)))
	var transit := maxf(0.2, float(event.get("transit", TRANSIT_SECONDS)))
	var elapsed := maxf(0.0, float(event.get("elapsed", 0.0)))
	if elapsed >= warn + transit:
		return
	_start_wave(lane_idx, dir, warn, transit, elapsed)


## Synchronize any active surge wave to a newly joined peer.
func sync_peer(peer: int = 0) -> void:
	if client or _phase == Phase.IDLE or _active_lane_idx < 0:
		return
	var packet := _build_packet(_active_lane_idx, _active_dir, _active_warn, _active_transit, _wave_elapsed)
	_emit_packet(packet, peer)


## Clear active surge state and visuals (floor reset / teardown).
func clear() -> void:
	_retire_visuals()
	_maelstrom_active = false
	_phase = Phase.IDLE
	_active_lane_idx = -1
	_active_lane = {}
	_wave_elapsed = 0.0
	_crash_played = false
	_wave_serial = 0
	_last_received_serial = 0
	_cooldown = _rng.randf_range(FIRST_INTERVAL_MIN, FIRST_INTERVAL_MAX)


func _start_wave(lane_idx: int, dir: int, warn: float, transit: float, elapsed: float) -> void:
	_retire_visuals()
	_active_lane_idx = lane_idx
	_active_lane = lanes[lane_idx]
	_active_dir = dir
	_active_warn = maxf(0.1, warn)
	_active_transit = maxf(0.2, transit)
	_wave_elapsed = clampf(elapsed, 0.0, _active_warn + _active_transit)
	_crash_played = false

	var start_x := _wave_start_x()
	_wave_x = start_x

	if _wave_elapsed < _active_warn:
		_phase = Phase.WARN
		_build_telegraph_visuals()
		if _wave_elapsed < 0.35:
			Sfx.play("surge_warn", Vector3(start_x, float(_active_lane.y) + 0.65, float(_active_lane.z)))
	else:
		_phase = Phase.TRANSIT
		_build_wave_visuals()
		_update_transit_position()
		if (_wave_elapsed - _active_warn) < 0.35:
			Sfx.play("surge_crash", Vector3(_wave_x, float(_active_lane.y) + 1.2, float(_active_lane.z)))
			_crash_played = true


func _wave_start_x() -> float:
	var x_min := float(_active_lane.x_min)
	var x_max := float(_active_lane.x_max)
	return (x_min - WAVE_OVERHANG_MARGIN) if _active_dir > 0 else (x_max + WAVE_OVERHANG_MARGIN)


func _wave_end_x() -> float:
	var x_min := float(_active_lane.x_min)
	var x_max := float(_active_lane.x_max)
	return (x_max + WAVE_OVERHANG_MARGIN) if _active_dir > 0 else (x_min - WAVE_OVERHANG_MARGIN)


func _step_active_wave(delta: float) -> void:
	_wave_elapsed += delta
	if _phase == Phase.WARN:
		var warn_t := clampf(_wave_elapsed / _active_warn, 0.0, 1.0)
		_update_telegraph_visuals(warn_t)
		if _wave_elapsed >= _active_warn:
			_phase = Phase.TRANSIT
			_build_wave_visuals()
			_update_transit_position()
			if not _crash_played:
				_crash_played = true
				Sfx.play("surge_crash", Vector3(_wave_x, float(_active_lane.y) + 1.2, float(_active_lane.z)))
		return

	if _phase == Phase.TRANSIT:
		var transit_elapsed := _wave_elapsed - _active_warn
		var transit_t := clampf(transit_elapsed / _active_transit, 0.0, 1.0)
		_update_transit_position()
		# Fade out the undertow warning strip smoothly as the wall sweeps in.
		if is_instance_valid(_undertow_mat):
			var fade := 1.0 - smoothstep(0.0, 0.32, transit_t)
			_undertow_mat.set_shader_parameter(&"intensity", fade)
			if fade <= 0.005:
				Fx.retire(_undertow_node)
				_undertow_node = null
				_undertow_mat = null
		if is_instance_valid(_breach_root) and transit_t >= 0.25:
			Fx.retire(_breach_root)
			_breach_root = null
			_breach_swell = null
		if not client and _encounter_live():
			_push_enemies(delta)
		if transit_elapsed >= _active_transit:
			_retire_visuals()
			_phase = Phase.IDLE
			_active_lane_idx = -1
			_active_lane = {}
			_wave_elapsed = 0.0


func _update_transit_position() -> void:
	var transit_t := clampf((_wave_elapsed - _active_warn) / _active_transit, 0.0, 1.0)
	_wave_x = lerpf(_wave_start_x(), _wave_end_x(), transit_t)
	if not is_instance_valid(_wave_root):
		return
	var rise := smoothstep(0.0, 0.11, transit_t)
	var crash_fade := 1.0 - smoothstep(0.86, 1.0, transit_t)
	var envelope := rise * crash_fade
	_wave_root.global_position = Vector3(_wave_x, float(_active_lane.y) - 0.10, float(_active_lane.z))
	if is_instance_valid(_wave_mesh):
		_wave_mesh.scale = Vector3(1.0, lerpf(0.28, 1.0, envelope), lerpf(0.55, 1.0, envelope))
	if is_instance_valid(_wave_mat):
		_wave_mat.set_shader_parameter(&"surge_intensity", lerpf(0.35, 1.25, envelope))
	if is_instance_valid(_wave_spray):
		_wave_spray.emitting = transit_t < 0.88


## Unified deterministic stage-surface API consumed by WarbandBody across biomes.
func surface_at(world_pos: Vector3, is_dashing: bool = false) -> Dictionary:
	return {
		"traction_scale": 1.0,
		"roll_boost": 1.0,
		"slide_boost": 1.0,
		"current_vel": current_at(world_pos, is_dashing),
		"in_water": true,
	}


## Returns sideways washing current velocity when `world_pos` is inside the
## active sweeping Surge Wave wall. Timing a dodge-roll or slide (`is_dashing`)
## slashes the push from 13.5 m/s down to 2.2 m/s so skilled players cut right
## through the crest.
func current_at(world_pos: Vector3, is_dashing: bool = false) -> Vector3:
	var vel := Vector3.ZERO
	if _maelstrom_active:
		var off := Vector2(world_pos.x - _maelstrom_center.x, world_pos.z - _maelstrom_center.z)
		var dist := off.length()
		if dist > 0.65 and dist <= _maelstrom_radius and absf(world_pos.y - _maelstrom_center.y) <= 3.5:
			var radial_in := -off / dist
			var tang := Vector2(-radial_in.y, radial_in.x) # CCW spiral current!
			var falloff := 1.0 - smoothstep(_maelstrom_radius * 0.68, _maelstrom_radius, dist)
			var dash_scale := 0.30 if is_dashing else 1.0
			var cur2 := (radial_in * _maelstrom_pull + tang * _maelstrom_swirl) * falloff * dash_scale
			vel += Vector3(cur2.x, 0.0, cur2.y)
	if _phase != Phase.TRANSIT or _active_lane.is_empty():
		return vel
	var lane_y := float(_active_lane.y)
	if world_pos.y < lane_y - 1.5 or world_pos.y > lane_y + WAVE_HEIGHT + 1.2:
		return vel
	var lane_z := float(_active_lane.z)
	var half_w := float(_active_lane.half_width)
	if absf(world_pos.z - lane_z) > half_w:
		return vel
	if absf(world_pos.x - _wave_x) > WAVE_BAND_HALF_X:
		return vel
	var speed := PLAYER_DASH_CURRENT_SPEED if is_dashing else PLAYER_CURRENT_SPEED
	return vel + Vector3(float(_active_dir) * speed, 0.0, 0.0)


func _push_enemies(delta: float) -> void:
	var enemies := _enemy_list()
	if enemies.is_empty():
		return
	var lane_z := float(_active_lane.z)
	var half_w := float(_active_lane.half_width)
	var lane_y := float(_active_lane.y)
	var blend := clampf(delta * MOB_PUSH_RATE, 0.0, 1.0)
	for entry in enemies:
		if not is_instance_valid(entry) or not (entry is CharacterBody3D) or entry.is_queued_for_deletion():
			continue
		var mob := entry as CharacterBody3D
		if mob.get("alive") != true or mob.get("replica") == true or mob.get("resting") == true:
			continue
		if mob.global_position.y < lane_y - 1.5 or mob.global_position.y > lane_y + WAVE_HEIGHT + 0.65:
			continue
		if absf(mob.global_position.z - lane_z) > half_w:
			continue
		if absf(mob.global_position.x - _wave_x) > WAVE_BAND_HALF_X:
			continue
		var push_scale := _mob_push_scale(mob)
		if push_scale <= 0.001:
			continue
		if mob.get("dormant") == true and mob.has_method("mob_wake"):
			mob.call("mob_wake")
		var target_vx := float(_active_dir) * MOB_PUSH_SPEED * push_scale
		var next_vx := lerpf(mob.velocity.x, target_vx, blend)
		# Guarantee heavy bracing mobs still register a subtle weighted skid over
		# static floor traction without ever teleporting through walls.
		var min_step := float(_active_dir) * minf(absf(target_vx), 0.75 * push_scale + 0.55)
		if _active_dir > 0:
			next_vx = maxf(next_vx, min_step)
		else:
			next_vx = minf(next_vx, min_step)
		mob.velocity.x = next_vx


func _enemy_list() -> Array:
	if is_instance_valid(world) and world.get("guards") is Array:
		return world.get("guards") as Array
	if director != null:
		if director.get("world") != null and director.world.get("guards") is Array:
			return director.world.get("guards") as Array
		if director.has_method("live_mobs"):
			return director.call("live_mobs") as Array
	return []


static func _mob_push_scale(mob: CharacterBody3D) -> float:
	if mob.has_method("wave_push_scale"):
		return maxf(0.0, float(mob.call("wave_push_scale")))
	var is_boss := bool(mob.get("boss"))
	var rank_size: Variant = mob.get("_rank_size")
	if rank_size != null and float(rank_size) >= 1.35:
		is_boss = true
	var radius := 0.45
	var prof: Variant = mob.get("profile")
	if prof is Dictionary and (prof as Dictionary).has("radius"):
		radius = float((prof as Dictionary)["radius"])
	elif mob.get("body_size") != null:
		radius = 0.36 * float(mob.get("body_size"))
	if is_boss or radius > 0.55:
		return 0.3
	return 1.2


func is_wave_active() -> bool:
	return _phase == Phase.TRANSIT


func is_warning() -> bool:
	return _phase == Phase.WARN


func active_lane_info() -> Dictionary:
	if _phase == Phase.IDLE or _active_lane.is_empty():
		return {}
	return {
		"phase": "warn" if _phase == Phase.WARN else "transit",
		"lane_index": _active_lane_idx,
		"lane_id": str(_active_lane.get("id", "")),
		"dir": _active_dir,
		"wave_x": _wave_x,
		"elapsed": _wave_elapsed,
		"warn": _active_warn,
		"transit": _active_transit,
	}


# --- visuals ----------------------------------------------------------------

func _build_telegraph_visuals() -> void:
	var x_min := float(_active_lane.x_min)
	var x_max := float(_active_lane.x_max)
	var lane_len := maxf(4.0, x_max - x_min)
	var lane_width := float(_active_lane.half_width) * 2.0
	var center_x := (x_min + x_max) * 0.5
	var lane_y := float(_active_lane.y)
	var lane_z := float(_active_lane.z)

	if _undertow_shader == null:
		_undertow_shader = Shader.new()
		_undertow_shader.code = UNDERTOW_SHADER_CODE

	_undertow_mat = ShaderMaterial.new()
	_undertow_mat.shader = _undertow_shader
	var foam_tex := load(Causeway.DIR + "water_foam.png") as Texture2D
	if foam_tex != null:
		_undertow_mat.set_shader_parameter(&"foam_map", foam_tex)
	_undertow_mat.set_shader_parameter(&"flow_dir", float(_active_dir))
	_undertow_mat.set_shader_parameter(&"intensity", 1.0)
	_undertow_mat.set_shader_parameter(&"progress", 0.0)

	var strip_mesh := PlaneMesh.new()
	strip_mesh.size = Vector2(lane_len, lane_width)
	_undertow_node = MeshInstance3D.new()
	_undertow_node.name = "SurgeUndertowStrip"
	_undertow_node.mesh = strip_mesh
	_undertow_node.material_override = _undertow_mat
	_undertow_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_undertow_node)
	_undertow_node.global_position = Vector3(center_x, lane_y + 0.075, lane_z)

	# Churning surf swell & frothing spray at the incoming sea-wall drainage arch.
	var arch_x := x_min if _active_dir > 0 else x_max
	_breach_root = Node3D.new()
	_breach_root.name = "SurgeBreachFoam"
	add_child(_breach_root)
	_breach_root.global_transform = Transform3D(
		Basis.looking_at(Vector3(float(_active_dir), 0.0, 0.0), Vector3.UP),
		Vector3(arch_x, lane_y - 0.05, lane_z)
	)
	_breach_swell = MeshInstance3D.new()
	_breach_swell.name = "BreachSwell"
	_breach_swell.mesh = _curling_wave_mesh(lane_width * 0.88)
	var swell_mat := Causeway.surge_material()
	swell_mat.set_shader_parameter(&"surge_intensity", 1.15)
	_breach_swell.material_override = swell_mat
	_breach_swell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_breach_swell.scale = Vector3(1.0, 0.22, 0.40)
	_breach_root.add_child(_breach_swell)

	if DisplayServer.get_name() != "headless":
		Fx.particles(_breach_root, "diamond_ember", WATER_FOAM, {
			"amount": 22, "life": 0.55, "size": 0.16, "speed": 4.2,
			"gravity": Vector3.DOWN * 8.0, "direction": Vector3(0.0, 0.65, -0.85).normalized(),
			"spread": 36.0, "box": Vector3(lane_width * 0.40, 0.55, 0.55),
			"one_shot": false, "local": true,
		})
		Fx.particles(_breach_root, "sharp_splinter", WATER_CYAN, {
			"amount": 16, "life": 0.48, "size": 0.22, "speed": 4.8,
			"gravity": Vector3.DOWN * 9.5, "direction": Vector3(0.0, 0.72, -0.75).normalized(),
			"spread": 42.0, "box": Vector3(lane_width * 0.38, 0.45, 0.45),
			"one_shot": false, "local": true,
		})


func _update_telegraph_visuals(warn_t: float) -> void:
	if is_instance_valid(_undertow_mat):
		_undertow_mat.set_shader_parameter(&"progress", warn_t)
	if is_instance_valid(_breach_swell):
		_breach_swell.scale = Vector3(1.0, lerpf(0.22, 0.72, warn_t), lerpf(0.40, 0.75, warn_t))


func _build_wave_visuals() -> void:
	Fx.retire(_wave_root)
	_wave_root = null
	_wave_mesh = null
	_wave_mat = null
	_wave_spray = null

	var lane_width := float(_active_lane.half_width) * 2.0
	_wave_root = Node3D.new()
	_wave_root.name = "CrashingSurgeWave"
	add_child(_wave_root)
	_wave_root.global_transform = Transform3D(
		Basis.looking_at(Vector3(float(_active_dir), 0.0, 0.0), Vector3.UP),
		Vector3(_wave_x, float(_active_lane.y) - 0.10, float(_active_lane.z))
	)

	_wave_mat = Causeway.surge_material()
	_wave_mat.set_shader_parameter(&"surge_intensity", 1.2)
	_wave_mesh = MeshInstance3D.new()
	_wave_mesh.name = "SurgeWaveCrest"
	_wave_mesh.mesh = _curling_wave_mesh(lane_width)
	_wave_mesh.material_override = _wave_mat
	_wave_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_wave_mesh.extra_cull_margin = 2.0
	_wave_root.add_child(_wave_mesh)

	if DisplayServer.get_name() != "headless":
		var spray_anchor := Node3D.new()
		spray_anchor.name = "WaveCrestSprayAnchor"
		spray_anchor.position = Vector3(0.0, WAVE_HEIGHT * 0.52, -WAVE_DEPTH * 0.36)
		_wave_root.add_child(spray_anchor)
		_wave_spray = Fx.particles(spray_anchor, "diamond_ember", WATER_FOAM, {
			"amount": 32, "life": 0.52, "size": 0.19, "speed": 5.4,
			"gravity": Vector3.DOWN * 10.5, "direction": Vector3(0.0, 0.72, -0.78).normalized(),
			"spread": 38.0, "box": Vector3(lane_width * 0.45, 0.75, 0.55),
			"one_shot": false, "local": true,
		})
		Fx.particles(spray_anchor, "sharp_splinter", WATER_CYAN, {
			"amount": 22, "life": 0.46, "size": 0.26, "speed": 4.8,
			"gravity": Vector3.DOWN * 11.5, "direction": Vector3(0.0, 0.55, -0.88).normalized(),
			"spread": 44.0, "box": Vector3(lane_width * 0.44, 0.60, 0.45),
			"one_shot": false, "local": true,
		})


## Sculpted 3D curling cresting wave wall matching drowned_surge.gdshader:
##   - Local X spans [-width/2, +width/2], UV.x in [0, 1]
##   - Local Y rises from 0.0 (trough base) to WAVE_HEIGHT (2.85 m)
##   - Local -Z is forward sweep direction, curling overhang lip forward
##   - UV.y in [0, 1] maps trough base -> crest overhang lip
static func _curling_wave_mesh(width: float) -> ArrayMesh:
	var key := roundi(width * 10.0)
	if _wave_meshes.has(key):
		return _wave_meshes[key] as ArrayMesh

	# Cross-section stations: [y_m, z_m, uv_y] from trailing water base -> crest -> overhanging lip -> front hollow toe.
	var half_d := WAVE_DEPTH * 0.5
	var profile: Array = [
		[0.00,  half_d,        0.00],
		[0.62,  half_d * 0.72, 0.20],
		[1.48,  half_d * 0.36, 0.44],
		[2.32, -half_d * 0.05, 0.68],
		[WAVE_HEIGHT, -half_d * 0.42, 0.86],
		[WAVE_HEIGHT * 0.96, -half_d * 0.76, 0.95],
		[WAVE_HEIGHT * 0.74, -half_d * 0.98, 1.00],
		[WAVE_HEIGHT * 0.42, -half_d * 0.78, 0.78],
		[0.65, -half_d * 0.58, 0.42],
		[0.00, -half_d * 0.92, 0.08],
	]

	var cols := 24
	var rows := profile.size()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var grid: Array = []
	for r in rows:
		var row_pts: Array = []
		var py: float = profile[r][0]
		var pz: float = profile[r][1]
		var v: float = profile[r][2]
		for c in cols + 1:
			var u := float(c) / float(cols)
			var x := (u - 0.5) * width
			# Taper crest height gently at the lane boundaries so wave flanks blend naturally into water.
			var flank := sin(u * PI)
			var taper := lerpf(0.58, 1.0, pow(flank, 0.45))
			# Subtle organic crest undulation along the width.
			var swell := 1.0 + 0.055 * sin(u * TAU * 2.5) * flank
			var pos := Vector3(x, py * taper * swell, pz)
			row_pts.append([pos, Vector2(u, v)])
		grid.append(row_pts)

	# Compute smooth per-vertex normals from neighboring grid stations.
	var normals: Array = []
	for r in rows:
		var n_row: Array = []
		var r_prev := maxi(0, r - 1)
		var r_next := mini(rows - 1, r + 1)
		for c in cols + 1:
			var c_prev := maxi(0, c - 1)
			var c_next := mini(cols, c + 1)
			var dx: Vector3 = grid[r][c_next][0] - grid[r][c_prev][0]
			var dy: Vector3 = grid[r_next][c][0] - grid[r_prev][c][0]
			var n := dy.cross(dx)
			if n.length_squared() < 0.00001:
				n = Vector3.UP
			else:
				n = n.normalized()
			n_row.append(n)
		normals.append(n_row)

	for r in rows - 1:
		for c in cols:
			var a_pos: Vector3 = grid[r][c][0]
			var b_pos: Vector3 = grid[r][c + 1][0]
			var c_pos: Vector3 = grid[r + 1][c + 1][0]
			var d_pos: Vector3 = grid[r + 1][c][0]
			var a_uv: Vector2 = grid[r][c][1]
			var b_uv: Vector2 = grid[r][c + 1][1]
			var c_uv: Vector2 = grid[r + 1][c + 1][1]
			var d_uv: Vector2 = grid[r + 1][c][1]
			var a_n: Vector3 = normals[r][c]
			var b_n: Vector3 = normals[r][c + 1]
			var c_n: Vector3 = normals[r + 1][c + 1]
			var d_n: Vector3 = normals[r + 1][c]

			for vert in [
				[a_pos, a_n, a_uv], [b_pos, b_n, b_uv], [c_pos, c_n, c_uv],
				[a_pos, a_n, a_uv], [c_pos, c_n, c_uv], [d_pos, d_n, d_uv],
			]:
				st.set_normal(vert[1])
				st.set_uv(vert[2])
				st.add_vertex(vert[0])

	var mesh := st.commit()
	_wave_meshes[key] = mesh
	return mesh


func _retire_visuals() -> void:
	Fx.retire(_undertow_node)
	_undertow_node = null
	_undertow_mat = null
	Fx.retire(_breach_root)
	_breach_root = null
	_breach_swell = null
	Fx.retire(_wave_root)
	_wave_root = null
	_wave_mesh = null
	_wave_mat = null
	_wave_spray = null
