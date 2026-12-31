extends RefCounted
## The Rotten Sea Captain's 4 Signature Boss Spells + Treasure Mound Emergence:
##   1. The Phantom Broadside    — 20 spectral cannon ports + 50 pause-and-rocket chained shot
##                                 with red targeting lasers + jumpable anchor floor-waves + friendly fire on adds
##   2. Spiked Naval-Mine Pinball — 15 high-speed ricocheting spiked sea-mines; players can smack/shoot
##                                 mines straight back into the Captain for massive stagger & chain detonations
##   3. Harpoon-Chain Guillotine — 12 crisscrossing low (jump-over) & high (duck/dash-under) glowing chains
##                                 with 100-mph barnacle-saws & periodic sea-lightning snaps
##   4. The Maelstrom Turbine    — roaring 27m whirlpool physically pulling & swirling players while
##                                 slinging 68 spinning ship-wheels, jagged planks & cutlasses in a Touhou spiral
##
## Host resolves authoritative damage, stagger, friendly-fire & chain detonations;
## co-op guests call `mirror()` for full visual parity with zero damage authority.

const Causeway := preload("res://scripts/roguelite/drowned_causeway.gd")
const Fx := preload("res://scripts/vfx/mesh_vfx.gd")
const Sfx := preload("res://scripts/audio/sfx.gd")
const Fire := preload("res://scripts/warband/demon_fire.gd")

const BROADSIDE := "captain_broadside"
const MINES := "captain_mines"
const GUILLOTINE := "captain_guillotine"
const MAELSTROM := "captain_maelstrom"
const EMERGE := "captain_emerge"
const IDS: Array[String] = [BROADSIDE, MINES, GUILLOTINE, MAELSTROM, EMERGE]

const WATER_Y := Causeway.WATER_Y
const DEFAULT_BASIN_RADIUS := 26.5

const SPECTRAL_TEAL := Color("48ffb8")
const SPECTRAL_CYAN := Color("62e8ff")
const TARGET_RED := Color("ff2832")
const GOLD_SPARK := Color("ffbe3b")

static var _cannonball_mesh: SphereMesh
static var _port_mesh: BoxMesh
static var _mine_mesh: ArrayMesh
static var _saw_mesh: ArrayMesh
static var _harpoon_mesh: ArrayMesh
static var _wheel_mesh: ArrayMesh
static var _plank_mesh: ArrayMesh
static var _cutlass_mesh: ArrayMesh
static var _whirlpool_shader: Shader


static func _unshaded_mat(col: Color, alpha: float = 0.92, emit: float = 2.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col.r, col.g, col.b, alpha)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if alpha < 0.99 else BaseMaterial3D.TRANSPARENCY_DISABLED
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = emit
	m.roughness = 0.25
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func _iron_mat(albedo: Color, emit: Color = Color.BLACK, emit_e: float = 0.0,
		rough: float = 0.45, metal: float = 0.78) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.roughness = rough
	m.metallic = metal
	if emit_e > 0.001:
		m.emission_enabled = true
		m.emission = emit
		m.emission_energy_multiplier = emit_e
	return m


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var n := (b - a).cross(c - a)
	n = n.normalized() if not n.is_zero_approx() else Vector3.UP
	st.set_normal(n); st.add_vertex(a)
	st.set_normal(n); st.add_vertex(b)
	st.set_normal(n); st.add_vertex(c)


static func _add_box_to_st(st: SurfaceTool, center: Vector3, size: Vector3, basis: Basis = Basis.IDENTITY) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var v := [
		center + basis * Vector3(-hx, -hy, -hz),
		center + basis * Vector3( hx, -hy, -hz),
		center + basis * Vector3( hx,  hy, -hz),
		center + basis * Vector3(-hx,  hy, -hz),
		center + basis * Vector3(-hx, -hy,  hz),
		center + basis * Vector3( hx, -hy,  hz),
		center + basis * Vector3( hx,  hy,  hz),
		center + basis * Vector3(-hx,  hy,  hz),
	]
	var faces := [
		[0, 1, 2, 3], [5, 4, 7, 6],
		[4, 0, 3, 7], [1, 5, 6, 2],
		[3, 2, 6, 7], [4, 5, 1, 0],
	]
	for f: Array in faces:
		_tri(st, v[f[0]], v[f[1]], v[f[2]])
		_tri(st, v[f[0]], v[f[2]], v[f[3]])


static func _add_cone_to_st(st: SurfaceTool, base: Vector3, axis: Vector3, radius: float, length: float, sides: int = 6) -> void:
	var dir := axis.normalized()
	var up := Vector3.RIGHT if absf(dir.y) > 0.92 else Vector3.UP
	var right := dir.cross(up).normalized()
	var fwd := right.cross(dir).normalized()
	var tip := base + dir * length
	var ring: Array[Vector3] = []
	for i in sides:
		var a := TAU * float(i) / float(sides)
		ring.append(base + (right * cos(a) + fwd * sin(a)) * radius)
	for i in sides:
		var ni := (i + 1) % sides
		_tri(st, ring[i], ring[ni], tip)


## Sculpted rusted spiked naval sea-mine (core hull + 12 contact horns).
static func mine_mesh() -> ArrayMesh:
	if _mine_mesh != null:
		return _mine_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Octagonal riveted naval-mine hull (radius 0.56 m)
	var lat := 6
	var lon := 10
	var rad := 0.56
	var rings: Array[Array] = []
	for i in lat + 1:
		var phi := PI * float(i) / float(lat)
		var r := sin(phi) * rad
		var y := cos(phi) * rad
		var row: Array[Vector3] = []
		for j in lon:
			var th := TAU * float(j) / float(lon)
			row.append(Vector3(cos(th) * r, y, sin(th) * r))
		rings.append(row)
	for i in lat:
		for j in lon:
			var nj := (j + 1) % lon
			var a: Vector3 = rings[i][j]
			var b: Vector3 = rings[i][nj]
			var c: Vector3 = rings[i + 1][nj]
			var d: Vector3 = rings[i + 1][j]
			if i > 0:
				_tri(st, a, b, c)
			if i < lat - 1:
				_tri(st, a, c, d)
	# 12 protruding spiked contact horns around equator + upper/lower crowns
	for k in 8:
		var ang := TAU * float(k) / 8.0
		var dir := Vector3(cos(ang), 0.14 if (k % 2 == 0) else -0.14, sin(ang)).normalized()
		_add_cone_to_st(st, dir * (rad * 0.85), dir, 0.085, 0.36, 5)
	for k in 4:
		var ang := TAU * float(k) / 4.0 + PI * 0.25
		var dir := Vector3(cos(ang) * 0.55, 0.84, sin(ang) * 0.55).normalized()
		_add_cone_to_st(st, dir * (rad * 0.82), dir, 0.08, 0.34, 5)
	_mine_mesh = st.commit()
	return _mine_mesh


## Jagged spinning iron shackle & barnacle-saw disc for Harpoon-Chain Guillotine.
static func saw_mesh() -> ArrayMesh:
	if _saw_mesh != null:
		return _saw_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var teeth := 12
	var inner_r := 0.42
	var outer_r := 0.74
	var half_t := 0.055
	for i in teeth:
		var a0 := TAU * float(i) / float(teeth)
		var a1 := TAU * (float(i) + 0.55) / float(teeth)
		var a2 := TAU * float(i + 1) / float(teeth)
		var p0t := Vector3(cos(a0) * inner_r, half_t, sin(a0) * inner_r)
		var p2t := Vector3(cos(a2) * inner_r, half_t, sin(a2) * inner_r)
		var tip := Vector3(cos(a1) * outer_r, 0.0, sin(a1) * outer_r)
		var p0b := Vector3(cos(a0) * inner_r, -half_t, sin(a0) * inner_r)
		var p2b := Vector3(cos(a2) * inner_r, -half_t, sin(a2) * inner_r)
		var ct := Vector3(0.0, half_t * 1.4, 0.0)
		var cb := Vector3(0.0, -half_t * 1.4, 0.0)
		_tri(st, ct, p0t, p2t)
		_tri(st, cb, p2b, p0b)
		_tri(st, p0t, tip, p2t)
		_tri(st, p2b, tip, p0b)
		_tri(st, p0t, p0b, tip)
		_tri(st, p2b, p2t, tip)
	_saw_mesh = st.commit()
	return _saw_mesh


## Barbed heavy iron harpoon head anchored in the sea-wall.
static func harpoon_mesh() -> ArrayMesh:
	if _harpoon_mesh != null:
		return _harpoon_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_box_to_st(st, Vector3(0, 0, 0.4), Vector3(0.11, 0.11, 1.5))
	_add_cone_to_st(st, Vector3(0, 0, -0.35), Vector3(0, 0, -1), 0.22, 0.85, 4)
	# Swept rear barbs
	_add_cone_to_st(st, Vector3(0.08, 0, -0.45), Vector3(0.55, 0, 0.84), 0.10, 0.58, 4)
	_add_cone_to_st(st, Vector3(-0.08, 0, -0.45), Vector3(-0.55, 0, 0.84), 0.10, 0.58, 4)
	_harpoon_mesh = st.commit()
	return _harpoon_mesh


## Spoked oak ship's helm wheel for Maelstrom Turbine spiral.
static func ship_wheel_mesh() -> ArrayMesh:
	if _wheel_mesh != null:
		return _wheel_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# 8 rim segments + 8 handles + central hub
	var segs := 8
	var r := 0.58
	for i in segs:
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var mid := (Vector3(cos(a0) * r, 0, sin(a0) * r) + Vector3(cos(a1) * r, 0, sin(a1) * r)) * 0.5
		var tang := (Vector3(cos(a1), 0, sin(a1)) - Vector3(cos(a0), 0, sin(a0))).normalized()
		var rad_dir := Vector3(cos((a0 + a1) * 0.5), 0, sin((a0 + a1) * 0.5))
		var b_rim := Basis(tang, Vector3.UP, rad_dir)
		_add_box_to_st(st, mid, Vector3(0.48, 0.11, 0.11), b_rim)
		var sp_dir := Vector3(cos(a0), 0, sin(a0))
		var sp_b := Basis(sp_dir.cross(Vector3.UP), Vector3.UP, sp_dir)
		_add_box_to_st(st, sp_dir * 0.44, Vector3(0.08, 0.08, 0.90), sp_b)
	_add_box_to_st(st, Vector3.ZERO, Vector3(0.24, 0.18, 0.24))
	_wheel_mesh = st.commit()
	return _wheel_mesh


## Jagged splintered oak ship-hull plank for Maelstrom Turbine spiral.
static func hull_plank_mesh() -> ArrayMesh:
	if _plank_mesh != null:
		return _plank_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_box_to_st(st, Vector3.ZERO, Vector3(0.32, 0.08, 1.35))
	_add_cone_to_st(st, Vector3(0.06, 0, -0.65), Vector3(0.05, 0, -1), 0.14, 0.45, 4)
	_add_cone_to_st(st, Vector3(-0.07, 0, 0.65), Vector3(-0.06, 0, 1), 0.12, 0.38, 4)
	_plank_mesh = st.commit()
	return _plank_mesh


## Rusted curved pirate cutlass blade for Maelstrom Turbine spiral.
static func cutlass_mesh() -> ArrayMesh:
	if _cutlass_mesh != null:
		return _cutlass_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_box_to_st(st, Vector3(0, 0, 0.42), Vector3(0.06, 0.06, 0.34)) # Hilt
	_add_box_to_st(st, Vector3(0, 0, 0.24), Vector3(0.28, 0.08, 0.07)) # Basket guard
	_add_box_to_st(st, Vector3(0.02, 0, -0.18), Vector3(0.11, 0.035, 0.78)) # Heavy blade
	_add_cone_to_st(st, Vector3(0.04, 0, -0.56), Vector3(0.16, 0, -0.98), 0.085, 0.44, 4) # Curved tip
	_cutlass_mesh = st.commit()
	return _cutlass_mesh


static func _ensure_whirlpool_shader() -> Shader:
	if _whirlpool_shader != null:
		return _whirlpool_shader
	var s := Shader.new()
	s.code = """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform sampler2D foam_map : filter_linear_mipmap, repeat_enable;
uniform float intensity = 1.0;
uniform float spin_speed = 2.6;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float ang = atan(p.y, p.x);
	float t = TIME * spin_speed;
	// 4 logarithmic spiral vortex arms curling violently inward!
	float swirl = ang * 4.0 + log(max(r, 0.035)) * 7.5 - t * 2.4;
	float arms = pow(0.5 + 0.5 * sin(swirl), 2.4);
	float fine_swirl = ang * 8.0 + r * 14.0 - t * 3.8;
	float streaks = 0.5 + 0.5 * sin(fine_swirl);
	vec2 fuv = vec2(ang / 6.28318 * 4.0 - t * 0.25, r * 3.6 - t * 0.45);
	float foam = texture(foam_map, fuv).r;
	float eye = smoothstep(0.05, 0.16, r);
	float outer = 1.0 - smoothstep(0.76, 1.0, r);
	float eye_glow = (1.0 - smoothstep(0.0, 0.22, r)) * 0.9;
	vec3 abyss = vec3(0.02, 0.10, 0.16);
	vec3 teal = vec3(0.14, 0.72, 0.80);
	vec3 crest = vec3(0.84, 0.98, 1.0);
	vec3 col = mix(abyss, teal, clamp(arms * 0.7 + foam * 0.45, 0.0, 1.0));
	col = mix(col, crest, clamp(arms * streaks * foam * 1.15, 0.0, 1.0));
	col += vec3(0.28, 0.98, 0.74) * eye_glow;
	float alpha = clamp((0.28 + arms * 0.48 + foam * 0.24 + eye_glow * 0.5) * outer * intensity, 0.0, 0.88);
	// Dark churn right at center hole
	col *= mix(0.35, 1.0, eye);
	ALBEDO = col * 1.25;
	ALPHA = alpha;
}
"""
	_whirlpool_shader = s
	return _whirlpool_shader


## Helper: checks if a player body is currently ducking/crouching/rolling/sliding low enough
## to pass cleanly underneath a HIGH harpoon chain (`y = 1.62m`).
static func _player_is_ducking(victim: Node, floor_y: float) -> bool:
	var roll: Variant = victim.get("roll")
	if roll != null and bool(roll.get("active")):
		return true
	var slide: Variant = victim.get("slide")
	if slide != null and bool(slide.get("active")):
		return true
	var crouch: Variant = victim.get("crouch")
	if crouch != null:
		if bool(crouch.get("crouched")) or bool(crouch.get("crouch_requested")):
			return true
		var ca: Variant = crouch.get("crouch_amount")
		if ca != null and float(ca) > 0.35:
			return true
	if victim.has_method("head_hitbox_center"):
		var head_y: float = (victim.call("head_hitbox_center") as Vector3).y
		if head_y < floor_y + 1.44:
			return true
	return false


## Helper: checks if a victim is jumping/flying cleanly above a low floor wave or waist chain.
static func _player_jumped_over(victim: Node, floor_y: float, clearance: float = 0.95) -> bool:
	return (victim.global_position.y - floor_y) > clearance


## Treasure Mound explosion + gold/seawater eruption when the Sea Captain bursts out!
static func spawn_emerge_burst(parent: Node3D, at: Vector3, age: float = 0.0) -> Node3D:
	if not is_instance_valid(parent) or age >= 1.8:
		return null
	var root := Node3D.new()
	root.name = "CaptainEmergeBurst"
	root.top_level = true
	parent.add_child(root)
	root.global_position = at
	if age < 0.30:
		Sfx.play("captain_emerge", at)
		Fx.impact(root, Vector3.UP * 0.6, GOLD_SPARK, 3.6)
		Fx.impact(root, Vector3.UP * 0.3, SPECTRAL_TEAL, 4.4)
		Fx.particles(root, "diamond_ember", GOLD_SPARK, {
			"amount": 42, "life": 1.15, "radius": 1.6, "size": 0.16,
			"speed": 7.5, "gravity": Vector3.DOWN * 13.0, "one_shot": true,
		})
		Fx.particles(root, "diamond_ember", SPECTRAL_CYAN, {
			"amount": 36, "life": 0.95, "radius": 2.2, "size": 0.22,
			"speed": 6.8, "gravity": Vector3.DOWN * 11.0, "one_shot": true,
		})
	var tw := root.create_tween()
	tw.tween_interval(maxf(0.1, 1.8 - age))
	tw.tween_callback(root.queue_free)
	return root


# =============================================================================
# SPELL 1: THE PHANTOM BROADSIDE (Airborne Pause-and-Rocket + Floor Waves)
# =============================================================================
class PhantomBroadside extends Node3D:
	const PORT_COUNT := 20
	const SHOT_COUNT := 50
	const LAUNCH_SEC := 0.62
	const STALL_SEC := 1.20
	const LOCK_TRACK_SEC := 0.80
	const DROP_SPEED := 40.0
	const SHOT_STAGGER := 0.044
	const BLAST_RADIUS := 2.10
	const FLOOR_WAVE_TIMES := [1.45, 2.35, 3.25]

	var _caster: Node = null
	var _visual_only := false
	var _origin := Vector3.ZERO
	var _basin_r := DEFAULT_BASIN_RADIUS
	var _floor_y := WATER_Y
	var _damage := 24.0
	var _age := 0.0
	var _total_life := 6.6
	var _rng := RandomNumberGenerator.new()

	var _ports: Array[Dictionary] = []
	var _shots: Array[Dictionary] = []
	var _waves: Array[Dictionary] = []

	var _port_mm: MultiMeshInstance3D
	var _ball_mm: MultiMeshInstance3D
	var _laser_mi: MeshInstance3D
	var _laser_mat: StandardMaterial3D
	var _wave_mi: MeshInstance3D
	var _wave_mat: StandardMaterial3D
	var _wave_crest_mat: StandardMaterial3D

	func configure(origin: Vector3, seed_val: int, basin_r: float, damage: float,
			caster: Node, visual_only: bool, initial_age: float = 0.0) -> void:
		top_level = true
		global_position = Vector3.ZERO
		_origin = origin
		_floor_y = origin.y
		_basin_r = clampf(basin_r, 14.0, 32.0)
		_damage = damage
		_caster = caster
		_visual_only = visual_only
		_age = initial_age
		_rng.seed = seed_val

		var spells := load("res://scripts/sea_captain_spells.gd")
		# Build 20 glowing spectral cannon ports high in the fog around the sea-walls
		var p_box := BoxMesh.new()
		p_box.size = Vector3(1.55, 1.25, 0.55)
		var p_mm := MultiMesh.new()
		p_mm.transform_format = MultiMesh.TRANSFORM_3D
		p_mm.mesh = p_box
		p_mm.instance_count = PORT_COUNT
		_port_mm = MultiMeshInstance3D.new()
		_port_mm.multimesh = p_mm
		_port_mm.material_override = spells._iron_mat(Color("162a32"), SPECTRAL_TEAL, 1.15, 0.52, 0.35)
		_port_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_port_mm)

		for i in PORT_COUNT:
			var ang := TAU * float(i) / float(PORT_COUNT) + _rng.randf_range(-0.07, 0.07)
			var pr := _basin_r * _rng.randf_range(0.84, 0.96)
			var py := _floor_y + _rng.randf_range(6.8, 10.6)
			var pos := Vector3(_origin.x + cos(ang) * pr, py, _origin.z + sin(ang) * pr)
			var dir_in := Vector3(-cos(ang), -0.15, -sin(ang)).normalized()
			var b := Basis.looking_at(dir_in, Vector3.UP)
			_ports.append({"pos": pos, "basis": b})
			p_mm.set_instance_transform(i, Transform3D(b, pos))

		# Build 50 glowing chained iron cannonballs
		var ball_geo := SphereMesh.new()
		ball_geo.radius = 0.36
		ball_geo.height = 0.72
		ball_geo.radial_segments = 10
		ball_geo.rings = 6
		var b_mm := MultiMesh.new()
		b_mm.transform_format = MultiMesh.TRANSFORM_3D
		b_mm.mesh = ball_geo
		b_mm.instance_count = SHOT_COUNT
		_ball_mm = MultiMeshInstance3D.new()
		_ball_mm.multimesh = b_mm
		_ball_mm.material_override = spells._iron_mat(Color("222a32"), Color("48ffb8"), 2.4, 0.35, 0.85)
		_ball_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_ball_mm)

		# Crimson targeting lasers + chain trails (1 dynamic mesh per frame!)
		_laser_mat = spells._unshaded_mat(TARGET_RED, 0.85, 3.6)
		_laser_mi = MeshInstance3D.new()
		_laser_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_laser_mi)

		# Low jumpable water-shockwaves dragged by the Captain's anchor
		_wave_mat = spells._unshaded_mat(SPECTRAL_CYAN, 0.78, 1.8)
		_wave_mi = MeshInstance3D.new()
		_wave_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_wave_mi)

		var target_fallback := _primary_target_pos()
		for i in SHOT_COUNT:
			var port: Dictionary = _ports[i % PORT_COUNT]
			var p_pos: Vector3 = port.pos
			var launch_t := float(i) * 0.022
			var apex_t := launch_t + LAUNCH_SEC
			var drop_t := apex_t + STALL_SEC + float(i) * (SHOT_STAGGER - 0.022)
			var spread_ang := _rng.randf_range(0.0, TAU)
			var spread_r := _rng.randf_range(0.6, 5.8)
			var apex := Vector3(
				lerpf(p_pos.x, target_fallback.x, 0.45) + cos(spread_ang) * _rng.randf_range(2.0, 9.5),
				_floor_y + _rng.randf_range(14.5, 19.0),
				lerpf(p_pos.z, target_fallback.z, 0.45) + sin(spread_ang) * _rng.randf_range(2.0, 9.5)
			)
			var scatter := Vector3(cos(spread_ang) * spread_r, 0.0, sin(spread_ang) * spread_r)
			_shots.append({
				"port": p_pos,
				"apex": apex,
				"scatter": scatter,
				"target": Vector3(target_fallback.x + scatter.x, _floor_y, target_fallback.z + scatter.z),
				"launch_t": launch_t,
				"apex_t": apex_t,
				"drop_t": drop_t,
				"locked": false,
				"landed": false,
				"lock_sfx": false,
			})
		for wt: float in FLOOR_WAVE_TIMES:
			_waves.append({"start_t": wt, "dur": 1.35, "max_r": 23.0, "hit": {}, "sfx": false})
		_total_life = _shots.back().drop_t + 1.15
		if initial_age < 0.25:
			Sfx.play("captain_whistle", _origin + Vector3.UP * 2.0)
			Sfx.play("captain_cannon", _origin + Vector3.UP * 6.0)
		_step_visuals(0.0)

	func _primary_target_pos() -> Vector3:
		if is_instance_valid(_caster):
			var t: Variant = _caster.get("_target")
			if is_instance_valid(t):
				return (t as Node3D).global_position
		return _origin + Vector3(0, 0, -6.0)

	func _physics_process(delta: float) -> void:
		_age += delta
		if _age >= _total_life:
			queue_free()
			return
		_step_visuals(delta)

	func _step_visuals(delta: float) -> void:
		var live_target := _primary_target_pos()
		var b_mm := _ball_mm.multimesh
		var p_mm := _port_mm.multimesh
		var port_fade := 1.0 - smoothstep(1.3, 2.4, _age)
		for i in PORT_COUNT:
			var port: Dictionary = _ports[i]
			var s_port := maxf(0.001, port_fade)
			p_mm.set_instance_transform(i, Transform3D((port.basis as Basis).scaled(Vector3.ONE * s_port), port.pos))

		var st_laser := SurfaceTool.new()
		st_laser.begin(Mesh.PRIMITIVE_TRIANGLES)
		var laser_verts := 0
		var cannon_sfx_budget := 2

		for i in SHOT_COUNT:
			var sh: Dictionary = _shots[i]
			var launch_t: float = sh.launch_t
			var apex_t: float = sh.apex_t
			var drop_t: float = sh.drop_t
			var p_pos: Vector3 = sh.port
			var apex: Vector3 = sh.apex
			var cur_pos := Vector3(0, -500, 0)
			var cur_scale := 0.001

			if _age < launch_t or bool(sh.landed):
				b_mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0, -500, 0)))
				continue
			elif _age < apex_t:
				# Steep launch into the sky
				var u := clampf((_age - launch_t) / LAUNCH_SEC, 0.0, 1.0)
				var ease_u := 1.0 - pow(1.0 - u, 2.2)
				cur_pos = p_pos.lerp(apex, ease_u)
				cur_scale = 1.0
			elif _age < drop_t:
				# Apex stall for 1.2s — humming & projecting thin crimson targeting laser!
				var stall_elapsed := _age - apex_t
				var hover := Vector3(0.0, sin(_age * 16.0 + float(i)) * 0.14, 0.0)
				cur_pos = apex + hover
				cur_scale = 1.12
				if not bool(sh.lock_sfx) and (i % 12 == 0):
					sh.lock_sfx = true
					if _age - apex_t < 0.25:
						Sfx.play("captain_cannon_lock", apex)
				# Track player smoothly for first 0.80s of stall, then LOCK crimson!
				if stall_elapsed < LOCK_TRACK_SEC and not bool(sh.locked):
					var desired := Vector3(live_target.x + (sh.scatter as Vector3).x, _floor_y, live_target.z + (sh.scatter as Vector3).z)
					var off_c := Vector2(desired.x - _origin.x, desired.z - _origin.z)
					if off_c.length() > _basin_r - 1.5:
						off_c = off_c.normalized() * (_basin_r - 1.5)
						desired = Vector3(_origin.x + off_c.x, _floor_y, _origin.z + off_c.y)
					sh.target = (sh.target as Vector3).lerp(desired, clampf(delta * 5.2, 0.0, 1.0))
				else:
					sh.locked = true
				# Draw thin crimson targeting laser beam from stalled cannonball to target ground point!
				var tgt: Vector3 = sh.target
				var beam_dir := (tgt - cur_pos).normalized()
				var side_v := beam_dir.cross(Vector3.UP)
				if side_v.length_squared() < 0.001:
					side_v = Vector3.RIGHT
				side_v = side_v.normalized()
				var side_w := beam_dir.cross(side_v).normalized()
				var w := 0.055 if bool(sh.locked) else 0.032
				for ax: Vector3 in [side_v, side_w]:
					st_laser.add_vertex(cur_pos - ax * w); st_laser.add_vertex(cur_pos + ax * w); st_laser.add_vertex(tgt + ax * w)
					st_laser.add_vertex(cur_pos - ax * w); st_laser.add_vertex(tgt + ax * w); st_laser.add_vertex(tgt - ax * w)
					laser_verts += 6
			else:
				# Supersonic rocket drop!
				var tgt: Vector3 = sh.target
				var drop_dist := maxf(1.0, apex.distance_to(tgt))
				var drop_dur := drop_dist / DROP_SPEED
				var du := clampf((_age - drop_t) / drop_dur, 0.0, 1.0)
				cur_pos = apex.lerp(tgt, du * du * 0.4 + du * 0.6)
				cur_scale = 1.25
				if du >= 1.0:
					sh.landed = true
					cur_scale = 0.001
					_detonate_shot(tgt, cannon_sfx_budget > 0)
					if cannon_sfx_budget > 0:
						cannon_sfx_budget -= 1
			b_mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * cur_scale), cur_pos))

		if laser_verts > 0:
			var lm := st_laser.commit()
			lm.surface_set_material(0, _laser_mat)
			_laser_mi.mesh = lm
		else:
			_laser_mi.mesh = null

		# Render & resolve simultaneous jumpable anchor-drag floor shockwaves!
		var st_wave := SurfaceTool.new()
		st_wave.begin(Mesh.PRIMITIVE_TRIANGLES)
		var wave_verts := 0
		var center: Vector3 = (_caster as Node3D).global_position if is_instance_valid(_caster) else _origin
		center.y = _floor_y + 0.05
		for wv: Dictionary in _waves:
			var wt := _age - float(wv.start_t)
			var dur := float(wv.dur)
			if wt < 0.0 or wt >= dur:
				continue
			if not bool(wv.sfx):
				wv.sfx = true
				Sfx.play("anchor_slam", center)
			var u := clampf(wt / dur, 0.0, 1.0)
			var rad := lerpf(1.6, float(wv.max_r), u)
			var band := 1.25
			var h := 0.72 * (1.0 - smoothstep(0.70, 1.0, u))
			const SEGS := 36
			for k in SEGS:
				var a0 := TAU * float(k) / float(SEGS)
				var a1 := TAU * float(k + 1) / float(SEGS)
				var r_in := maxf(0.2, rad - band * 0.45)
				var r_out := rad + band * 0.45
				var p_in0 := center + Vector3(cos(a0) * r_in, 0.0, sin(a0) * r_in)
				var p_in1 := center + Vector3(cos(a1) * r_in, 0.0, sin(a1) * r_in)
				var p_out0 := center + Vector3(cos(a0) * r_out, 0.0, sin(a0) * r_out)
				var p_out1 := center + Vector3(cos(a1) * r_out, 0.0, sin(a1) * r_out)
				var p_top0 := center + Vector3(cos(a0) * rad, h, sin(a0) * rad)
				var p_top1 := center + Vector3(cos(a1) * rad, h, sin(a1) * rad)
				st_wave.add_vertex(p_out0); st_wave.add_vertex(p_out1); st_wave.add_vertex(p_top1)
				st_wave.add_vertex(p_out0); st_wave.add_vertex(p_top1); st_wave.add_vertex(p_top0)
				st_wave.add_vertex(p_in1); st_wave.add_vertex(p_in0); st_wave.add_vertex(p_top0)
				st_wave.add_vertex(p_in1); st_wave.add_vertex(p_top0); st_wave.add_vertex(p_top1)
				wave_verts += 12
			if not _visual_only and is_instance_valid(_caster) and _caster.get("alive") == true:
				var hit_map: Dictionary = wv.hit
				for victim in _caster.call("_candidates"):
					if not _caster.call("_is_hostile", victim) or hit_map.has(victim):
						continue
					if load("res://scripts/sea_captain_spells.gd")._player_jumped_over(victim, _floor_y, 0.88):
						continue
					var dist := Vector2(victim.global_position.x - center.x, victim.global_position.z - center.z).length()
					if absf(dist - rad) <= band * 0.65:
						hit_map[victim] = true
						_caster.attacked.emit(_caster, _damage * 0.85, victim)
		if wave_verts > 0:
			var wm := st_wave.commit()
			wm.surface_set_material(0, _wave_mat)
			_wave_mi.mesh = wm
		else:
			_wave_mi.mesh = null

	func _detonate_shot(at: Vector3, play_sfx: bool) -> void:
		if play_sfx:
			Sfx.play("captain_cannon", at)
		Fx.impact(self, at + Vector3.UP * 0.25, SPECTRAL_CYAN, 1.85)
		if _visual_only or not is_instance_valid(_caster) or _caster.get("alive") != true:
			return
		# Hit players caught in the cannonball landing zone
		for victim in _caster.call("_candidates"):
			if not _caster.call("_is_hostile", victim):
				continue
			var off: Vector3 = victim.global_position - at
			if absf(off.y) > 2.2 or Vector2(off.x, off.z).length_squared() > BLAST_RADIUS * BLAST_RADIUS:
				continue
			_caster.attacked.emit(_caster, _damage * 0.68, victim)
		# Friendly fire: baiting the falling cannonballs onto the Captain's own adds flattens them!
		var tree := get_tree()
		if tree == null:
			return
		for grp in ["tideborn_mobs", "roguelite_mobs", "devil_mobs"]:
			for mob in tree.get_nodes_in_group(grp):
				if not is_instance_valid(mob) or mob == _caster or mob.get("alive") != true or mob.get("replica") == true:
					continue
				var off_m: Vector3 = (mob as Node3D).global_position - at
				if absf(off_m.y) > 2.6 or Vector2(off_m.x, off_m.z).length_squared() > (BLAST_RADIUS + 0.4) * (BLAST_RADIUS + 0.4):
					continue
				if mob.has_method("take_damage"):
					mob.call("take_damage", 65.0, int(_caster.get("kind")), false)
				if mob.get("alive") == true and mob.has_method("stagger"):
					mob.call("stagger", 1.1)


# =============================================================================
# SPELL 2: SPIKED NAVAL-MINE PINBALL (15 Interactive Smackable Sea-Mines)
# =============================================================================
class SeaMineBody extends StaticBody3D:
	var pinball: NavalMinePinball = null
	var mine_idx := 0
	var vel := Vector3.ZERO
	var alive_mine := true
	var reflected := false
	var age := 0.0
	var chain_fuse := -1.0
	var _mesh_node: MeshInstance3D
	var _mat: StandardMaterial3D
	var _ring_light: OmniLight3D

	func setup_mine(owner_node: NavalMinePinball, idx: int, start_pos: Vector3, launch_vel: Vector3) -> void:
		pinball = owner_node
		mine_idx = idx
		vel = launch_vel
		name = "NavalMine_%02d" % idx
		# Layer 2 = enemy/target layer so swords, arrows, crossbows, and spells hit mines cleanly!
		collision_layer = 2
		collision_mask = 0
		var col := CollisionShape3D.new()
		var sph := SphereShape3D.new()
		sph.radius = 0.72
		col.shape = sph
		add_child(col)
		var spells := load("res://scripts/sea_captain_spells.gd")
		_mat = spells._iron_mat(Color("242a30"), Color("c83416"), 0.35, 0.42, 0.82)
		_mesh_node = MeshInstance3D.new()
		_mesh_node.mesh = spells.mine_mesh()
		_mesh_node.material_override = _mat
		_mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_mesh_node)
		position = start_pos

	func take_damage(_amount: float, _source_id: int = 0, _headshot: bool = false) -> void:
		if not alive_mine or pinball == null:
			return
		pinball.smack_mine(self)

	func receive_cover_hit(_amount: float, _source_id: int = 0, _is_heavy: bool = false, _force: Vector3 = Vector3.ZERO) -> void:
		take_damage(_amount, _source_id, false)

	func receive_relic_hit(_amount: float, _source_id: int = 0) -> void:
		take_damage(_amount, _source_id, false)

	func mark_reflected() -> void:
		reflected = true
		if _mat != null:
			_mat.albedo_color = Color("7a4814")
			_mat.emission = GOLD_SPARK
			_mat.emission_energy_multiplier = 2.1


class NavalMinePinball extends Node3D:
	const MINE_COUNT := 15
	const EMERGE_SEC := 0.55
	const BASE_SPEED := 23.5
	const REFLECT_SPEED := 36.0
	const MINE_LIFE := 9.5
	const CHAIN_RADIUS := 5.6

	var _caster: Node = null
	var _visual_only := false
	var _origin := Vector3.ZERO
	var _floor_y := WATER_Y
	var _basin_r := DEFAULT_BASIN_RADIUS
	var _damage := 24.0
	var _age := 0.0
	var _mines: Array[SeaMineBody] = []
	var _rng := RandomNumberGenerator.new()

	func configure(origin: Vector3, seed_val: int, basin_r: float, damage: float,
			caster: Node, visual_only: bool, initial_age: float = 0.0) -> void:
		top_level = true
		global_position = Vector3.ZERO
		_origin = origin
		_floor_y = origin.y
		_basin_r = clampf(basin_r, 14.0, 32.0)
		_damage = damage
		_caster = caster
		_visual_only = visual_only
		_age = initial_age
		_rng.seed = seed_val

		for i in MINE_COUNT:
			var ang := TAU * float(i) / float(MINE_COUNT) + _rng.randf_range(-0.18, 0.18)
			var dist := _rng.randf_range(4.2, minf(16.0, _basin_r * 0.62))
			var start_p := Vector3(_origin.x + cos(ang) * dist, _floor_y - 0.8, _origin.z + sin(ang) * dist)
			# Surge-wave launch bias across +X / tangential pinball scatter!
			var v_ang := ang + _rng.randf_range(-0.9, 0.9)
			var spd := BASE_SPEED * _rng.randf_range(0.88, 1.14)
			var v := Vector3(cos(v_ang) * spd, 0.0, sin(v_ang) * spd)
			var m := SeaMineBody.new()
			m.setup_mine(self, i, start_p, v)
			add_child(m)
			_mines.append(m)
		if initial_age < 0.25:
			Sfx.play("captain_mine_bounce", _origin)
			Fx.impact(self, _origin + Vector3.UP * 0.4, SPECTRAL_CYAN, 3.2)
		if initial_age > 0.0:
			_simulate(initial_age)

	func smack_mine(mine: SeaMineBody) -> void:
		if _visual_only or not mine.alive_mine:
			return
		mine.mark_reflected()
		var aim_dir := -mine.vel.normalized()
		if is_instance_valid(_caster) and _caster.get("alive") == true:
			var to_boss: Vector3 = (_caster as Node3D).global_position - mine.global_position
			to_boss.y = 0.0
			if to_boss.length_squared() > 0.01:
				aim_dir = to_boss.normalized()
		mine.vel = aim_dir * REFLECT_SPEED
		Sfx.play("captain_mine_bounce", mine.global_position)
		Fx.impact(self, mine.global_position, GOLD_SPARK, 1.45)

	func _physics_process(delta: float) -> void:
		_age += delta
		if _age >= MINE_LIFE:
			for m in _mines:
				if is_instance_valid(m) and m.alive_mine:
					_explode_mine(m, false)
			queue_free()
			return
		_simulate(delta)

	func _simulate(delta: float) -> void:
		var any_alive := false
		for m in _mines:
			if not is_instance_valid(m) or not m.alive_mine:
				continue
			any_alive = true
			m.age += delta
			if m.chain_fuse >= 0.0:
				m.chain_fuse -= delta
				if m.chain_fuse <= 0.0:
					_explode_mine(m, true)
					continue
			if m.age < EMERGE_SEC:
				var u := clampf(m.age / EMERGE_SEC, 0.0, 1.0)
				m.position.y = lerpf(_floor_y - 0.85, _floor_y + 0.56, u)
				m._mesh_node.rotate_y(delta * 4.0)
				continue
			m.position.y = _floor_y + 0.56 + sin(m.age * 7.5 + float(m.mine_idx)) * 0.06
			# Homing nudge on player-smacked mines so they reliably slam the Captain's face!
			if m.reflected and is_instance_valid(_caster) and _caster.get("alive") == true:
				var to_c: Vector3 = (_caster as Node3D).global_position - m.position
				to_c.y = 0.0
				if to_c.length_squared() > 0.01:
					var want := to_c.normalized() * REFLECT_SPEED
					m.vel = m.vel.lerp(want, clampf(delta * 6.5, 0.0, 1.0))
			m.position += m.vel * delta
			m._mesh_node.rotate_y(delta * (11.0 if m.reflected else 6.5))
			m._mesh_node.rotate_x(delta * 3.8)
			# Wall ricochet off the octagonal sea-fort walls with sparks & spray!
			var rel := Vector2(m.position.x - _origin.x, m.position.z - _origin.z)
			var wall_r := _basin_r - 1.2
			if rel.length() > wall_r:
				var n2 := rel.normalized()
				m.position.x = _origin.x + n2.x * wall_r
				m.position.z = _origin.z + n2.y * wall_r
				var vn := m.vel.x * n2.x + m.vel.z * n2.y
				if vn > 0.0:
					m.vel.x -= 2.0 * vn * n2.x
					m.vel.z -= 2.0 * vn * n2.y
					Sfx.play("captain_mine_bounce", m.position)
					Fx.impact(self, m.position, GOLD_SPARK, 1.05)

		if not any_alive:
			queue_free()
			return
		if _visual_only:
			return

		# Check Captain face-slam, mine-on-mine chain collisions, and player hits!
		for i in _mines.size():
			var m := _mines[i]
			if not is_instance_valid(m) or not m.alive_mine or m.age < EMERGE_SEC:
				continue
			# Reflected mine slamming into the Sea Captain -> MASSIVE STAGGER & BONUS DAMAGE!
			if m.reflected and is_instance_valid(_caster) and _caster.get("alive") == true:
				var boss_pos: Vector3 = (_caster as Node3D).global_position
				if Vector2(m.position.x - boss_pos.x, m.position.z - boss_pos.z).length() <= 2.25:
					_explode_mine(m, true, true)
					continue
			# Mine-on-mine collision -> CHAIN DETONATION!
			if m.age >= 0.95 or m.reflected:
				for j in range(i + 1, _mines.size()):
					var other := _mines[j]
					if not is_instance_valid(other) or not other.alive_mine or other.age < EMERGE_SEC:
						continue
					if Vector2(m.position.x - other.position.x, m.position.z - other.position.z).length_squared() <= 1.55 * 1.55:
						_explode_mine(m, true)
						_explode_mine(other, true)
						break
			if not m.alive_mine:
				continue
			# Un-reflected mine hits players
			if not m.reflected and is_instance_valid(_caster) and _caster.get("alive") == true:
				for victim in _caster.call("_candidates"):
					if not _caster.call("_is_hostile", victim):
						continue
					var off: Vector3 = victim.global_position - m.position
					if off.y > 1.25 or off.y < -1.2:
						continue
					if Vector2(off.x, off.z).length_squared() <= 1.25 * 1.25:
						_caster.attacked.emit(_caster, _damage * 0.95, victim)
						_explode_mine(m, false)
						break

	func _explode_mine(mine: SeaMineBody, trigger_chain: bool, direct_boss_slam: bool = false) -> void:
		if not mine.alive_mine:
			return
		mine.alive_mine = false
		var at := mine.position
		mine.hide()
		mine.collision_layer = 0
		Sfx.play("captain_mine_blast", at)
		Fx.impact(self, at + Vector3.UP * 0.4, GOLD_SPARK if direct_boss_slam else Color("ff6c1e"), 3.2 if direct_boss_slam else 2.4)
		Fx.impact(self, at + Vector3.UP * 0.2, SPECTRAL_CYAN, 2.8)
		if _visual_only:
			return
		if direct_boss_slam and is_instance_valid(_caster) and _caster.get("alive") == true:
			var bonus_dmg := maxf(85.0, float(_caster.get("max_health")) * 0.075)
			if _caster.has_method("take_damage"):
				_caster.call("take_damage", bonus_dmg, 1, true)
			if _caster.get("alive") == true and _caster.has_method("stagger"):
				_caster.call("stagger", 1.85)
		if trigger_chain:
			for other in _mines:
				if not is_instance_valid(other) or not other.alive_mine or other.chain_fuse >= 0.0:
					continue
				if Vector2(other.position.x - at.x, other.position.z - at.z).length() <= CHAIN_RADIUS:
					other.chain_fuse = 0.12
			# Chain blasts damage Captain if caught within blast radius!
			if not direct_boss_slam and is_instance_valid(_caster) and _caster.get("alive") == true:
				var bp: Vector3 = (_caster as Node3D).global_position
				if Vector2(bp.x - at.x, bp.z - at.z).length() <= CHAIN_RADIUS:
					var chain_dmg := maxf(55.0, float(_caster.get("max_health")) * 0.045)
					if _caster.has_method("take_damage"):
						_caster.call("take_damage", chain_dmg, 1, false)
					if _caster.get("alive") == true and _caster.has_method("stagger"):
						_caster.call("stagger", 1.15)
		# Splash nearby players on chain detonation
		if trigger_chain and not direct_boss_slam and is_instance_valid(_caster) and _caster.get("alive") == true:
			for victim in _caster.call("_candidates"):
				if not _caster.call("_is_hostile", victim):
					continue
				var off: Vector3 = victim.global_position - at
				if absf(off.y) > 2.4 or Vector2(off.x, off.z).length() > 3.6:
					continue
				_caster.attacked.emit(_caster, _damage * 0.72, victim)


# =============================================================================
# SPELL 3: HARPOON-CHAIN GUILLOTINE (12 3D Chains + Barnacle-Saws + Lightning)
# =============================================================================
class HarpoonChainGuillotine extends Node3D:
	const CHAIN_COUNT := 12
	const LOW_Y := 0.78
	const HIGH_Y := 1.62
	const SAW_SPEED := 28.0
	const YANK_TIMES := [0.85, 2.65, 4.45]
	const ZAP_WINDOWS := [
		{"warn": 1.15, "fire": 1.90, "end": 2.15, "parity": 0}, # Low chains snap taut!
		{"warn": 2.95, "fire": 3.70, "end": 3.95, "parity": 1}, # High chains snap taut!
		{"warn": 4.75, "fire": 5.50, "end": 5.75, "parity": 2}, # Alternating 6 snap taut!
	]
	const TOTAL_LIFE := 6.55

	var _caster: Node = null
	var _visual_only := false
	var _origin := Vector3.ZERO
	var _floor_y := WATER_Y
	var _basin_r := DEFAULT_BASIN_RADIUS
	var _damage := 24.0
	var _age := 0.0

	var _chains: Array[Dictionary] = []
	var _saws: Array[Dictionary] = []
	var _yank_fired: Array[bool] = [false, false, false]
	var _zap_hits: Array[Dictionary] = [{}, {}, {}]
	var _zap_sfx: Array[bool] = [false, false, false]

	var _chain_mi: MeshInstance3D
	var _zap_mi: MeshInstance3D
	var _saw_mm: MultiMeshInstance3D
	var _harpoon_mm: MultiMeshInstance3D
	var _chain_low_mat: StandardMaterial3D
	var _zap_mat: StandardMaterial3D

	func configure(origin: Vector3, seed_val: int, basin_r: float, damage: float,
			caster: Node, visual_only: bool, initial_age: float = 0.0) -> void:
		top_level = true
		global_position = Vector3.ZERO
		_origin = origin
		_floor_y = origin.y
		_basin_r = clampf(basin_r, 14.0, 32.0)
		_damage = damage
		_caster = caster
		_visual_only = visual_only
		_age = initial_age
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_val
		var spells := load("res://scripts/sea_captain_spells.gd")

		# 12 barbed harpoons embedded into surrounding sea-walls
		var h_mm := MultiMesh.new()
		h_mm.transform_format = MultiMesh.TRANSFORM_3D
		h_mm.mesh = spells.harpoon_mesh()
		h_mm.instance_count = CHAIN_COUNT
		_harpoon_mm = MultiMeshInstance3D.new()
		_harpoon_mm.multimesh = h_mm
		_harpoon_mm.material_override = spells._iron_mat(Color("343d44"), Color("48ffb8"), 0.7, 0.38, 0.85)
		_harpoon_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_harpoon_mm)

		for i in CHAIN_COUNT:
			var ang := TAU * float(i) / float(CHAIN_COUNT) + rng.randf_range(-0.08, 0.08)
			var is_high := (i % 2 == 1)
			var h_y := _floor_y + (HIGH_Y if is_high else LOW_Y)
			var dir := Vector3(cos(ang), 0.0, sin(ang))
			var start_p := Vector3(_origin.x, h_y, _origin.z)
			var end_p := Vector3(_origin.x + dir.x * _basin_r, h_y, _origin.z + dir.z * _basin_r)
			_chains.append({
				"start": start_p, "end": end_p, "dir": dir,
				"high": is_high, "length": _basin_r, "idx": i,
			})
			var hb := Basis.looking_at(dir, Vector3.UP)
			h_mm.set_instance_transform(i, Transform3D(hb, end_p))

		_chain_low_mat = spells._unshaded_mat(Color("5ad8f0"), 0.88, 1.8)
		_chain_mi = MeshInstance3D.new()
		_chain_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_chain_mi)

		_zap_mat = spells._unshaded_mat(Color("b6ffff"), 0.96, 4.4)
		_zap_mi = MeshInstance3D.new()
		_zap_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_zap_mi)

		# Up to 36 spinning barnacle-saws riding the chains
		var s_mm := MultiMesh.new()
		s_mm.transform_format = MultiMesh.TRANSFORM_3D
		s_mm.mesh = spells.saw_mesh()
		s_mm.instance_count = CHAIN_COUNT * 3
		_saw_mm = MultiMeshInstance3D.new()
		_saw_mm.multimesh = s_mm
		_saw_mm.material_override = spells._iron_mat(Color("343c44"), Color("e87818"), 0.85, 0.32, 0.88)
		_saw_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_saw_mm)
		for k in CHAIN_COUNT * 3:
			s_mm.set_instance_transform(k, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0, -500, 0)))

		if initial_age < 0.25:
			Sfx.play("captain_chain_yank", _origin + Vector3.UP * 1.4)
		_update_frame(0.0)

	func _physics_process(delta: float) -> void:
		_age += delta
		if _age >= TOTAL_LIFE:
			queue_free()
			return
		_update_frame(delta)

	func _chain_in_zap(chain_idx: int, parity: int) -> bool:
		if parity == 0:
			return chain_idx % 2 == 0
		if parity == 1:
			return chain_idx % 2 == 1
		return chain_idx % 3 != 0

	func _update_frame(delta: float) -> void:
		var spells := load("res://scripts/sea_captain_spells.gd")
		# Trigger harp-yank waves of spinning barnacle-saws!
		for y_idx in YANK_TIMES.size():
			if not _yank_fired[y_idx] and _age >= float(YANK_TIMES[y_idx]):
				_yank_fired[y_idx] = true
				Sfx.play("captain_chain_yank", _origin + Vector3.UP * 1.2)
				var reverse := (y_idx == 1)
				for c: Dictionary in _chains:
					_saws.append({
						"chain": int(c.idx),
						"dist": float(c.length) if reverse else 0.6,
						"dir_sign": -1.0 if reverse else 1.0,
						"alive": true,
						"hit": {},
					})

		# Render 12 taut glowing anchor chains (extending from hub to walls over first 0.35s)
		var ext := clampf(_age / 0.35, 0.0, 1.0)
		var st_c := SurfaceTool.new()
		st_c.begin(Mesh.PRIMITIVE_TRIANGLES)
		var st_z := SurfaceTool.new()
		st_z.begin(Mesh.PRIMITIVE_TRIANGLES)
		var zap_verts := 0

		for c: Dictionary in _chains:
			var sp: Vector3 = c.start
			var ep: Vector3 = sp.lerp(c.end, ext)
			var dir: Vector3 = c.dir
			var perp := Vector3(-dir.z, 0.0, dir.x)
			var is_high: bool = c.high
			var rad := 0.068 if is_high else 0.056
			# Determine if this chain is warning or snapping with sea-lightning
			var state_zap := 0 # 0=idle, 1=warn, 2=active snap!
			for z_i in ZAP_WINDOWS.size():
				var zw: Dictionary = ZAP_WINDOWS[z_i]
				if not _chain_in_zap(int(c.idx), int(zw.parity)):
					continue
				if _age >= float(zw.fire) and _age <= float(zw.end):
					state_zap = 2
					if not _zap_sfx[z_i]:
						_zap_sfx[z_i] = true
						Sfx.play("captain_chain_yank", _origin + Vector3.UP * 1.5)
					# Authoritative lightning snap damage!
					if not _visual_only and is_instance_valid(_caster) and _caster.get("alive") == true:
						var hit_m: Dictionary = _zap_hits[z_i]
						for victim in _caster.call("_candidates"):
							if not _caster.call("_is_hostile", victim) or hit_m.has(victim):
								continue
							if is_high and spells._player_is_ducking(victim, _floor_y):
								continue
							if not is_high and spells._player_jumped_over(victim, _floor_y, 0.96):
								continue
							var vp: Vector3 = victim.global_position
							var v2 := Vector2(vp.x - sp.x, vp.z - sp.z)
							var proj := v2.dot(Vector2(dir.x, dir.z))
							if proj < 0.8 or proj > float(c.length):
								continue
							var lat := absf(v2.x * (-dir.z) + v2.y * dir.x)
							if lat <= 0.72:
								hit_m[victim] = true
								_caster.attacked.emit(_caster, _damage * 0.95, victim)
				elif _age >= float(zw.warn) and _age < float(zw.fire):
					state_zap = 1

			# Chain ribbon geometry (two crossed quads so visible from every angle)
			for ax: Vector3 in [perp, Vector3.UP]:
				st_c.add_vertex(sp - ax * rad); st_c.add_vertex(sp + ax * rad); st_c.add_vertex(ep + ax * rad)
				st_c.add_vertex(sp - ax * rad); st_c.add_vertex(ep + ax * rad); st_c.add_vertex(ep - ax * rad)

			if state_zap > 0:
				var segs := 14
				var amp := 0.28 if state_zap == 2 else 0.10
				var zrad := 0.13 if state_zap == 2 else 0.045
				var prev := sp
				for s_k in range(1, segs + 1):
					var fu := float(s_k) / float(segs)
					var base_p := sp.lerp(ep, fu)
					var jag := sin(fu * 24.0 + _age * 42.0 + float(c.idx) * 2.1) * amp
					var jag_y := cos(fu * 19.0 - _age * 36.0 + float(c.idx)) * amp * 0.65
					var nxt := base_p + (perp * jag + Vector3.UP * jag_y) * (1.0 if s_k < segs else 0.0)
					for ax: Vector3 in [perp, Vector3.UP]:
						st_z.add_vertex(prev - ax * zrad); st_z.add_vertex(prev + ax * zrad); st_z.add_vertex(nxt + ax * zrad)
						st_z.add_vertex(prev - ax * zrad); st_z.add_vertex(nxt + ax * zrad); st_z.add_vertex(nxt - ax * zrad)
						zap_verts += 6
					prev = nxt

		var cm := st_c.commit()
		cm.surface_set_material(0, _chain_low_mat)
		_chain_mi.mesh = cm
		if zap_verts > 0:
			var zm := st_z.commit()
			zm.surface_set_material(0, _zap_mat)
			_zap_mi.mesh = zm
		else:
			_zap_mi.mesh = null

		# Advance & render all spinning 100-mph barnacle-saws!
		var s_mm := _saw_mm.multimesh
		for k in s_mm.instance_count:
			if k >= _saws.size() or not bool(_saws[k].alive):
				s_mm.set_instance_transform(k, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0, -500, 0)))
				continue
			var sw: Dictionary = _saws[k]
			var ch: Dictionary = _chains[int(sw.chain)]
			sw.dist = float(sw.dist) + float(sw.dir_sign) * SAW_SPEED * delta
			var d: float = float(sw.dist)
			if d < 0.2 or d > float(ch.length):
				sw.alive = false
				s_mm.set_instance_transform(k, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0, -500, 0)))
				continue
			var pos: Vector3 = (ch.start as Vector3) + (ch.dir as Vector3) * d
			var spin_b := Basis(Vector3.UP, _age * 26.0 + float(k))
			s_mm.set_instance_transform(k, Transform3D(spin_b, pos))
			# Authoritative saw contact check (respecting Jump over Low / Duck under High!)
			if not _visual_only and is_instance_valid(_caster) and _caster.get("alive") == true:
				var is_high: bool = ch.high
				var hm: Dictionary = sw.hit
				for victim in _caster.call("_candidates"):
					if not _caster.call("_is_hostile", victim) or hm.has(victim):
						continue
					if is_high and spells._player_is_ducking(victim, _floor_y):
						continue
					if not is_high and spells._player_jumped_over(victim, _floor_y, 0.96):
						continue
					if Vector2(victim.global_position.x - pos.x, victim.global_position.z - pos.z).length_squared() <= 1.05 * 1.05:
						hm[victim] = true
						_caster.attacked.emit(_caster, _damage * 0.85, victim)


# =============================================================================
# SPELL 4: THE MAELSTROM TURBINE (Roaring Whirlpool + 68-Projectile Touhou Spiral)
# =============================================================================
class MaelstromTurbine extends Node3D:
	const DURATION := 6.4
	const VORTEX_RADIUS := 27.0
	const PULL_SPEED := 6.2
	const SWIRL_SPEED := 5.4
	const ARMS := 4
	const VOLLEY_INTERVAL := 0.34 # 17 volleys x 4 arms = 68 nautical spiral projectiles!
	const DEBRIS_SPEED := 13.8
	const MAX_PER_KIND := 28

	var _caster: Node = null
	var _twist: Node = null
	var _visual_only := false
	var _center := Vector3.ZERO
	var _floor_y := WATER_Y
	var _damage := 24.0
	var _age := 0.0
	var _next_volley := 0.25
	var _spiral_angle := 0.0
	var _volley_count := 0

	var _vortex_mi: MeshInstance3D
	var _vortex_mat: ShaderMaterial
	var _mm_wheels: MultiMeshInstance3D
	var _mm_planks: MultiMeshInstance3D
	var _mm_cutlasses: MultiMeshInstance3D
	var _projectiles: Array[Dictionary] = []

	func configure(center: Vector3, damage: float, caster: Node, twist_node: Node,
			visual_only: bool, initial_age: float = 0.0) -> void:
		top_level = true
		global_position = Vector3.ZERO
		_center = Vector3(center.x, center.y, center.z)
		_floor_y = center.y
		_damage = damage
		_caster = caster
		_twist = twist_node
		_visual_only = visual_only
		_age = initial_age

		var spells := load("res://scripts/sea_captain_spells.gd")
		_vortex_mi = MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(VORTEX_RADIUS * 2.0, VORTEX_RADIUS * 2.0)
		_vortex_mi.mesh = plane
		_vortex_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_vortex_mat = ShaderMaterial.new()
		_vortex_mat.shader = spells._ensure_whirlpool_shader()
		_vortex_mat.set_shader_parameter(&"foam_map", load("res://assets/world/drowned_causeway/water_foam.png"))
		_vortex_mat.set_shader_parameter(&"intensity", 0.0)
		_vortex_mi.material_override = _vortex_mat
		_vortex_mi.position = Vector3(_center.x, _floor_y + 0.09, _center.z)
		add_child(_vortex_mi)

		_mm_wheels = _make_mm(spells.ship_wheel_mesh(), spells._iron_mat(Color("5c4128"), Color("42d8cc"), 0.55, 0.72, 0.15))
		_mm_planks = _make_mm(spells.hull_plank_mesh(), spells._iron_mat(Color("4a3522"), Color("38b8c4"), 0.45, 0.78, 0.10))
		_mm_cutlasses = _make_mm(spells.cutlass_mesh(), spells._iron_mat(Color("7c868e"), Color("ffaa40"), 1.05, 0.34, 0.86))

		if is_instance_valid(_twist) and _twist.has_method("set_maelstrom"):
			_twist.call("set_maelstrom", true, _center, VORTEX_RADIUS, PULL_SPEED, SWIRL_SPEED)
		if initial_age < 0.25:
			Sfx.play("captain_maelstrom", _center + Vector3.UP * 1.5)
		if initial_age > 0.0:
			_step_maelstrom(initial_age)

	func _exit_tree() -> void:
		if is_instance_valid(_twist) and _twist.has_method("set_maelstrom"):
			_twist.call("set_maelstrom", false, Vector3.ZERO, 0.0, 0.0, 0.0)

	func _make_mm(geo: ArrayMesh, mat: Material) -> MultiMeshInstance3D:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = geo
		mm.instance_count = MAX_PER_KIND
		for i in MAX_PER_KIND:
			mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0, -500, 0)))
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		return mi

	func _physics_process(delta: float) -> void:
		_age += delta
		if _age >= DURATION + 1.8:
			queue_free()
			return
		_step_maelstrom(delta)

	func _step_maelstrom(delta: float) -> void:
		var active_spin: bool = _age < DURATION and (not is_instance_valid(_caster) or _caster.get("alive") == true)
		var fade := smoothstep(0.0, 0.45, _age) * (1.0 - smoothstep(DURATION - 0.55, DURATION + 0.25, _age))
		if _vortex_mat != null:
			_vortex_mat.set_shader_parameter(&"intensity", clampf(fade, 0.0, 1.0))
		if not active_spin and is_instance_valid(_twist) and _twist.has_method("set_maelstrom"):
			_twist.call("set_maelstrom", false, Vector3.ZERO, 0.0, 0.0, 0.0)

		# Spawn 4-arm Touhou spiral of ship-wheels, jagged planks, and rusted cutlasses
		# across varying 3D elevations so players can jump over low sweepers, duck/slide
		# under high sweepers, weave between mid-height arms, or sprint out!
		if active_spin and _age >= _next_volley:
			_next_volley += VOLLEY_INTERVAL
			_volley_count += 1
			_spiral_angle += 0.31
			for arm in ARMS:
				var a := _spiral_angle + TAU * float(arm) / float(ARMS)
				var kind_idx := (_volley_count + arm) % 3
				# 4 distinct 3D elevation bands rotating across arms & volleys:
				#   0 = LOW  (0.42 m - jumpable over ankles)
				#   1 = MID  (1.06 m - chest-height strafe/weave)
				#   2 = HIGH (1.58 m - duck/crouch/slide/roll underneath)
				#   3 = WAVE (undulates smoothly 0.44 m <-> 1.62 m as it spirals out)
				var elev_mode := (_volley_count + arm) % 4
				var init_h := 0.42 if elev_mode == 0 else (1.06 if elev_mode == 1 else (1.58 if elev_mode == 2 else 1.02))
				_projectiles.append({
					"kind": kind_idx,
					"elev_mode": elev_mode,
					"phase": float(arm) * 1.57 + float(_volley_count) * 0.7,
					"pos": Vector3(_center.x + cos(a) * 1.4, _floor_y + init_h, _center.z + sin(a) * 1.4),
					"ang": a,
					"r": 1.4,
					"age": 0.0,
					"alive": true,
					"hit": {},
				})
			if _volley_count % 5 == 1:
				Sfx.play("captain_maelstrom", _center + Vector3.UP * 1.2)

		var spells := load("res://scripts/sea_captain_spells.gd")
		var curs := [0, 0, 0]
		var mms := [_mm_wheels.multimesh, _mm_planks.multimesh, _mm_cutlasses.multimesh]
		for p: Dictionary in _projectiles:
			if not bool(p.alive):
				continue
			p.age = float(p.age) + delta
			p.r = float(p.r) + DEBRIS_SPEED * delta
			# Curved spiral trajectory — tight multi-armed nautical Touhou lanes!
			p.ang = float(p.ang) + 0.42 * delta
			var r: float = float(p.r)
			if r > VORTEX_RADIUS + 2.0 or float(p.age) > 2.4:
				p.alive = false
				continue
			var ang: float = float(p.ang)
			var mode := int(p.get("elev_mode", 1))
			var ph := float(p.get("phase", 0.0))
			var p_age := float(p.age)
			var h_off := 1.06
			match mode:
				0: # LOW: skims above the tidewater — jump over it!
					h_off = 0.42 + sin(p_age * 7.0 + ph) * 0.06
				1: # MID: torso-level sweep — weave/strafe or dash out!
					h_off = 1.06 + sin(p_age * 8.0 + ph) * 0.10
				2: # HIGH: head/shoulder height — duck/crouch/slide/roll under!
					h_off = 1.58 + sin(p_age * 6.5 + ph) * 0.08
				_: # UNDULATING WAVE: climbs & dips dynamically between jumpable and duckable!
					h_off = lerpf(0.44, 1.62, 0.5 + 0.5 * sin(p_age * 4.2 + ph))
			var pos := Vector3(_center.x + cos(ang) * r, _floor_y + h_off, _center.z + sin(ang) * r)
			p.pos = pos
			var k_idx := int(p.kind)
			var slot: int = curs[k_idx]
			if slot < MAX_PER_KIND:
				curs[k_idx] = slot + 1
				var tilt := 0.16 if mode == 0 else (-0.18 if mode == 2 else 0.28 * sin(p_age * 6.0 + ph))
				var rot := Basis(Vector3.UP, ang + p_age * 12.0) * Basis(Vector3.RIGHT, tilt)
				(mms[k_idx] as MultiMesh).set_instance_transform(slot, Transform3D(rot, pos))
			if not _visual_only and is_instance_valid(_caster) and _caster.get("alive") == true:
				var hm: Dictionary = p.hit
				for victim in _caster.call("_candidates"):
					if not _caster.call("_is_hostile", victim) or hm.has(victim):
						continue
					# 3D elevation evasion: jump clears LOW debris, crouch/slide/roll clears HIGH debris!
					if h_off <= 0.68 and spells._player_jumped_over(victim, _floor_y, h_off + 0.28):
						continue
					if h_off >= 1.38 and spells._player_is_ducking(victim, _floor_y):
						continue
					var v_feet: float = victim.global_position.y
					var v_top: float = v_feet + (1.02 if spells._player_is_ducking(victim, _floor_y) else 1.78)
					if pos.y + 0.26 < v_feet or pos.y - 0.26 > v_top:
						continue
					var dx: float = victim.global_position.x - pos.x
					var dz: float = victim.global_position.z - pos.z
					if dx * dx + dz * dz <= 0.92 * 0.92:
						hm[victim] = true
						_caster.attacked.emit(_caster, _damage * 0.65, victim)

		for k_idx in 3:
			var mm: MultiMesh = mms[k_idx]
			for s_i in range(int(curs[k_idx]), MAX_PER_KIND):
				mm.set_instance_transform(s_i, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0, -500, 0)))


static func spawn_broadside(parent: Node3D, origin: Vector3, seed_val: int, basin_r: float = DEFAULT_BASIN_RADIUS,
		damage: float = 24.0, caster: Node = null, visual_only: bool = false, age: float = 0.0) -> Node3D:
	if not is_instance_valid(parent) or age >= 6.5:
		return null
	var node := PhantomBroadside.new()
	node.name = "PhantomBroadside"
	parent.add_child(node)
	node.configure(origin, seed_val, basin_r, damage, caster, visual_only, age)
	return node


static func spawn_mines(parent: Node3D, origin: Vector3, seed_val: int, basin_r: float = DEFAULT_BASIN_RADIUS,
		damage: float = 24.0, caster: Node = null, visual_only: bool = false, age: float = 0.0) -> Node3D:
	if not is_instance_valid(parent) or age >= NavalMinePinball.MINE_LIFE:
		return null
	var node := NavalMinePinball.new()
	node.name = "NavalMinePinball"
	parent.add_child(node)
	node.configure(origin, seed_val, basin_r, damage, caster, visual_only, age)
	return node


static func spawn_guillotine(parent: Node3D, origin: Vector3, seed_val: int, basin_r: float = DEFAULT_BASIN_RADIUS,
		damage: float = 24.0, caster: Node = null, visual_only: bool = false, age: float = 0.0) -> Node3D:
	if not is_instance_valid(parent) or age >= HarpoonChainGuillotine.TOTAL_LIFE:
		return null
	var node := HarpoonChainGuillotine.new()
	node.name = "HarpoonChainGuillotine"
	parent.add_child(node)
	node.configure(origin, seed_val, basin_r, damage, caster, visual_only, age)
	return node


static func spawn_maelstrom(parent: Node3D, center: Vector3, damage: float = 24.0, caster: Node = null,
		twist_node: Node = null, visual_only: bool = false, age: float = 0.0) -> Node3D:
	if not is_instance_valid(parent) or age >= MaelstromTurbine.DURATION + 1.5:
		return null
	var node := MaelstromTurbine.new()
	node.name = "MaelstromTurbine"
	parent.add_child(node)
	node.configure(center, damage, caster, twist_node, visual_only, age)
	return node


## Co-op guest pure-presentation mirror called by InfernalMirror.
static func mirror(parent: Node3D, event: Dictionary, age: float = 0.0) -> Node3D:
	if not is_instance_valid(parent):
		return null
	var spell := str(event.get("spell", ""))
	var at: Vector3 = event.get("at", Vector3.ZERO)
	var seed_val := int(event.get("seed", 1337))
	var basin_r := float(event.get("basin_r", DEFAULT_BASIN_RADIUS))
	match spell:
		EMERGE:
			return spawn_emerge_burst(parent, at, age)
		BROADSIDE:
			return spawn_broadside(parent, at, seed_val, basin_r, 0.0, null, true, age)
		MINES:
			return spawn_mines(parent, at, seed_val, basin_r, 0.0, null, true, age)
		GUILLOTINE:
			return spawn_guillotine(parent, at, seed_val, basin_r, 0.0, null, true, age)
		MAELSTROM:
			return spawn_maelstrom(parent, at, 0.0, null, null, true, age)
	return null
