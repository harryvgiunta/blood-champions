extends RefCounted
## The Glacier Sovereign's 5 High-Energy Pale Gorge Boss Spells:
##   1. The Ice-Lance Firing Squad — 40 perimeter spears pause & laser-lock 1.0s, rocket across,
##                                   and plant destructible ice-spear pillars across the glacier
##   2. The Avalanche Pinball      — 8 massive spinning 80-mph monoliths skid/bounce & explode into
##                                   360° ice-shrapnel blasts on monolith/spear/player-shot impact
##   3. The Black-Ice Ricochet     — flash-freezes entire arena to triple-dash mirror black ice while
##                                   boss ricochets as a 20ft crystal buzzsaw shedding 12 bouncing chakrams/wall
##   4. The Chasm-Splitter         — 60ft crystal blade splits arena with a glowing fissure, raining icicles,
##                                   sweeping frost-beam per side, then slamming shut in a jumpable shockwave
##   5. The Prism-Core Detonation  — rips planted spears into a destructible orbital crystal shell firing 6
##                                   rotating beams; hide behind a Frozen Monolith OR shatter shell early to stagger!

const Frost := preload("res://scripts/frost_lance_wall.gd")
const Fx := preload("res://scripts/vfx/mesh_vfx.gd")
const Sfx := preload("res://scripts/audio/sfx.gd")
const Fire := preload("res://scripts/warband/demon_fire.gd")

const SPEARS := "sovereign_spears"
const PINBALL := "sovereign_pinball"
const BLACK_ICE := "sovereign_black_ice"
const CHASM := "sovereign_chasm"
const PRISM := "sovereign_prism"
const AWAKEN := "sovereign_awaken"
const IDS: Array[String] = [SPEARS, PINBALL, BLACK_ICE, CHASM, PRISM, AWAKEN]

const DEFAULT_BASIN_R := 25.0
const ICE_CYAN := Color("6ceaff")
const ICE_COBALT := Color("1e7ce6")
const ICE_WHITE := Color("e8fbff")
const LOCK_RED := Color("ff3858")

static var _chakram_mesh: ArrayMesh
static var _monolith_block_mesh: ArrayMesh
static var _black_ice_shader: Shader
static var _chasm_shader: Shader


static func _crystal_mat(albedo: Color, emit: Color, energy: float = 1.15, alpha: float = 0.94) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(albedo.r, albedo.g, albedo.b, alpha)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if alpha < 0.99 else BaseMaterial3D.TRANSPARENCY_DISABLED
	m.roughness = 0.16
	m.metallic = 0.18
	m.rim_enabled = true
	m.rim = 0.82
	m.emission_enabled = true
	m.emission = emit
	m.emission_energy_multiplier = energy
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func _monolith_pbr_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color("2862b0")
	var alb: Texture2D = load("res://assets/world/pale_gorge/monolith_albedo.png")
	var nrm: Texture2D = load("res://assets/world/pale_gorge/monolith_normal.png")
	var orm: Texture2D = load("res://assets/world/pale_gorge/monolith_orm.png")
	if alb != null:
		m.albedo_texture = alb
	if nrm != null:
		m.normal_enabled = true
		m.normal_texture = nrm
		m.normal_scale = 1.2
	if orm != null:
		m.roughness_texture = orm
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		m.ao_enabled = true
		m.ao_texture = orm
		m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.roughness = 0.24
	m.metallic = 0.14
	m.rim_enabled = true
	m.rim = 0.80
	m.emission_enabled = true
	m.emission = Color("1268d0")
	m.emission_energy_multiplier = 0.45
	return m


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var n := (b - a).cross(c - a)
	n = n.normalized() if not n.is_zero_approx() else Vector3.UP
	st.set_normal(n); st.set_uv(Vector2(a.x * 0.45 + 0.5, a.y * 0.45 + 0.5)); st.add_vertex(a)
	st.set_normal(n); st.set_uv(Vector2(b.x * 0.45 + 0.5, b.y * 0.45 + 0.5)); st.add_vertex(b)
	st.set_normal(n); st.set_uv(Vector2(c.x * 0.45 + 0.5, c.y * 0.45 + 0.5)); st.add_vertex(c)


static func chakram_mesh() -> ArrayMesh:
	if _chakram_mesh != null:
		return _chakram_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var teeth := 10
	var inner_r := 0.45
	var outer_r := 0.88
	var h := 0.06
	for i in teeth:
		var a0 := TAU * float(i) / float(teeth)
		var a1 := TAU * (float(i) + 0.5) / float(teeth)
		var a2 := TAU * float(i + 1) / float(teeth)
		var i0t := Vector3(cos(a0) * inner_r, h, sin(a0) * inner_r)
		var i2t := Vector3(cos(a2) * inner_r, h, sin(a2) * inner_r)
		var i0b := Vector3(cos(a0) * inner_r, -h, sin(a0) * inner_r)
		var i2b := Vector3(cos(a2) * inner_r, -h, sin(a2) * inner_r)
		var tip := Vector3(cos(a1) * outer_r, 0.0, sin(a1) * outer_r)
		_tri(st, i0t, tip, i2t)
		_tri(st, i2b, tip, i0b)
		_tri(st, i0t, i0b, tip)
		_tri(st, i2b, i2t, tip)
	_chakram_mesh = st.commit()
	return _chakram_mesh


static func monolith_block_mesh() -> ArrayMesh:
	if _monolith_block_mesh != null:
		return _monolith_block_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 7
	var r_bot := 1.05
	var r_mid := 1.28
	var r_top := 0.82
	var h_bot := -0.95
	var h_mid := 0.15
	var h_top := 1.25
	var b: Array[Vector3] = []
	var m: Array[Vector3] = []
	var t: Array[Vector3] = []
	for i in sides:
		var a := TAU * float(i) / float(sides)
		var jag := 1.0 + 0.18 * sin(float(i) * 2.4)
		b.append(Vector3(cos(a) * r_bot * jag, h_bot, sin(a) * r_bot * jag))
		m.append(Vector3(cos(a + 0.16) * r_mid * jag, h_mid, sin(a + 0.16) * r_mid * jag))
		t.append(Vector3(cos(a + 0.30) * r_top * jag, h_top, sin(a + 0.30) * r_top * jag))
	var cap_t := Vector3(0.0, h_top + 0.45, 0.0)
	var cap_b := Vector3(0.0, h_bot - 0.30, 0.0)
	for i in sides:
		var ni := (i + 1) % sides
		_tri(st, b[ni], b[i], cap_b)
		_tri(st, b[i], b[ni], m[ni]); _tri(st, b[i], m[ni], m[i])
		_tri(st, m[i], m[ni], t[ni]); _tri(st, m[i], t[ni], t[i])
		_tri(st, t[i], t[ni], cap_t)
	_monolith_block_mesh = st.commit()
	return _monolith_block_mesh


static func _ensure_black_ice_shader() -> Shader:
	if _black_ice_shader != null:
		return _black_ice_shader
	var s := Shader.new()
	s.code = """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform float intensity = 1.0;
uniform sampler2D scratch_tex : repeat_enable, filter_linear_mipmap;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float edge = 1.0 - smoothstep(0.76, 1.0, r);
	vec2 uv_a = UV * 4.2 + vec2(0.08, -0.05);
	vec2 uv_b = vec2(UV.x * 0.72 - UV.y * 0.69, UV.x * 0.69 + UV.y * 0.72) * 7.8;
	float s1 = texture(scratch_tex, uv_a).r;
	float s2 = texture(scratch_tex, uv_b).r;
	float fractures = smoothstep(0.56, 0.92, max(s1, s2 * 0.92));
	float sweep = pow(0.5 + 0.5 * sin(p.x * 4.5 + p.y * 3.2 - TIME * 1.4), 3.0);
	float frost_rim = smoothstep(0.66, 0.94, r) * edge;
	vec3 obsidian_mirror = vec3(0.016, 0.052, 0.120);
	vec3 deep_glaze = vec3(0.045, 0.165, 0.340);
	vec3 scratch_cyan = vec3(0.32, 0.84, 1.00);
	vec3 col = mix(obsidian_mirror, deep_glaze, sweep * 0.42 + frost_rim * 0.48);
	col = mix(col, scratch_cyan, fractures * 0.68 + frost_rim * 0.28);
	ALBEDO = col;
	ALPHA = clamp((0.76 + fractures * 0.14) * edge * intensity, 0.0, 0.88);
}
"""
	_black_ice_shader = s
	return _black_ice_shader


static func _ensure_chasm_shader() -> Shader:
	if _chasm_shader != null:
		return _chasm_shader
	var s := Shader.new()
	s.code = """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform sampler2D scratch_tex : repeat_enable, filter_linear_mipmap;

void fragment() {
	float end_fade = smoothstep(0.0, 0.08, UV.y) * (1.0 - smoothstep(0.92, 1.0, UV.y));
	float jag = texture(scratch_tex, vec2(UV.y * 4.5, 0.35)).r - 0.5;
	float u = abs(UV.x * 2.0 - 1.0) + jag * 0.26;
	float mask = (1.0 - smoothstep(0.84, 0.98, u)) * end_fade;
	float core_void = 1.0 - smoothstep(0.46, 0.66, u);
	float rift_rim = smoothstep(0.44, 0.66, u) * (1.0 - smoothstep(0.72, 0.88, u));
	float outer_lip = smoothstep(0.70, 0.84, u) * (1.0 - smoothstep(0.86, 0.98, u));
	float mist = texture(scratch_tex, vec2(UV.x * 2.4, UV.y * 5.0 - TIME * 0.85)).r;
	float glow_pulse = 0.78 + 0.22 * sin(TIME * 4.5 + UV.y * 12.0);
	vec3 abyss = vec3(0.006, 0.016, 0.042) + vec3(0.02, 0.14, 0.30) * mist * 0.65;
	vec3 electric_rim = vec3(0.08, 0.64, 1.00) * (1.15 * glow_pulse);
	vec3 shelf_shadow = vec3(0.04, 0.14, 0.32);
	vec3 col = abyss * core_void + electric_rim * rift_rim + shelf_shadow * outer_lip;
	ALBEDO = col;
	ALPHA = clamp(mask * 0.96, 0.0, 0.96);
}
"""
	_chasm_shader = s
	return _chasm_shader


static func spawn_awaken_burst(parent: Node3D, at: Vector3, age: float = 0.0) -> Node3D:
	if not is_instance_valid(parent) or age >= 1.8:
		return null
	var root := Node3D.new()
	root.name = "SovereignAwakenBurst"
	root.top_level = true
	parent.add_child(root)
	root.global_position = at
	if age < 0.30:
		Sfx.play("sovereign_chasm_split", at)
		Fx.impact(root, Vector3.UP * 1.0, ICE_CYAN, 4.6)
		Frost.spawn_ice_debris(parent, at + Vector3.UP * 1.0, 18, 1.2, 4.5, 9.5, 0.65)
	var tw := root.create_tween()
	tw.tween_interval(maxf(0.1, 1.8 - age))
	tw.tween_callback(root.queue_free)
	return root


# =============================================================================
# DESTRUCTIBLE PLANTED SPEAR PILLAR (created by Spell 1, weaponized by Spells 2 & 5!)
# =============================================================================
class PlantedSpearBody extends StaticBody3D:
	var alive_spear := true
	var hp := 28.0
	var age := 0.0
	const MAX_LIFE := 18.0
	var _owner_boss: Node = null
	var _mesh: MeshInstance3D

	func setup_spear(at: Vector3, tilt_dir: Vector3, boss_ref: Node) -> void:
		name = "PlantedIceSpear"
		_owner_boss = boss_ref
		collision_layer = 2
		collision_mask = 0
		var col := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.55
		cyl.height = 2.6
		col.shape = cyl
		col.position = Vector3.UP * 1.2
		add_child(col)
		_mesh = MeshInstance3D.new()
		_mesh.mesh = Frost.spike_mesh()
		_mesh.material_override = load("res://scripts/glacier_sovereign_spells.gd")._crystal_mat(
			Color("0c3678"), Color("1c84e8"), 0.85, 0.96)
		_mesh.scale = Vector3(1.65, 2.75, 1.65)
		var flat := Vector3(tilt_dir.x, 0.0, tilt_dir.z)
		if flat.length_squared() > 0.01:
			_mesh.rotation = Vector3(flat.normalized().z * 0.22, 0.0, -flat.normalized().x * 0.22)
		_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_mesh)
		position = at
		add_to_group("sovereign_planted_spears")

	func _physics_process(delta: float) -> void:
		age += delta
		if age >= MAX_LIFE:
			shatter(false)

	func take_damage(amount: float, _source_id: int = 0, _headshot: bool = false) -> void:
		if not alive_spear:
			return
		hp -= maxf(amount, 14.0)
		if hp <= 0.0:
			shatter(true)

	func receive_cover_hit(amount: float, _source_id: int = 0, is_heavy: bool = false, _force: Vector3 = Vector3.ZERO) -> void:
		take_damage(amount * (3.0 if is_heavy else 1.0))

	func receive_relic_hit(amount: float, _source_id: int = 0) -> void:
		take_damage(amount)

	func shatter(play_fx: bool = true) -> void:
		if not alive_spear:
			return
		alive_spear = false
		if play_fx and is_instance_valid(get_parent()):
			Sfx.play("shard_shatter", global_position)
			Frost.spawn_ice_debris(get_parent() as Node3D, global_position + Vector3.UP * 0.8, 8, 0.35, 3.0, 6.8, 0.42)
		queue_free()


# =============================================================================
# SPELL 1: THE ICE-LANCE FIRING SQUAD (40 Pause-and-Rocket Spears -> Spear Forest!)
# =============================================================================
class IceLanceFiringSquad extends Node3D:
	const SPEAR_COUNT := 40
	const RISE_SEC := 0.55
	const LOCK_SEC := 1.00
	const TRACK_SEC := 0.62
	const ROCKET_SPEED := 36.0
	const STAGGER := 0.048
	const MAX_PLANTED := 14

	var _caster: Node = null
	var _visual_only := false
	var _origin := Vector3.ZERO
	var _floor_y := 0.0
	var _basin_r := DEFAULT_BASIN_R
	var _damage := 24.0
	var _age := 0.0
	var _total_life := 5.8
	var _planted_count := 0
	var _spears: Array[Dictionary] = []

	var _spear_mm: MultiMeshInstance3D
	var _laser_mi: MeshInstance3D
	var _laser_mat: StandardMaterial3D

	func configure(origin: Vector3, seed_val: int, basin_r: float, damage: float,
			caster: Node, visual_only: bool, initial_age: float = 0.0) -> void:
		top_level = true
		global_position = Vector3.ZERO
		_origin = origin
		_floor_y = origin.y
		_basin_r = clampf(basin_r, 15.0, 32.0)
		_damage = damage
		_caster = caster
		_visual_only = visual_only
		_age = initial_age
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_val
		var spells := load("res://scripts/glacier_sovereign_spells.gd")

		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = Frost.lance_mesh()
		mm.instance_count = SPEAR_COUNT
		_spear_mm = MultiMeshInstance3D.new()
		_spear_mm.multimesh = mm
		_spear_mm.material_override = spells._crystal_mat(Color("0a306e"), Color("1c84ec"), 1.05, 0.96)
		_spear_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_spear_mm)

		_laser_mat = spells._crystal_mat(Color("b8061c"), Color("e8102c"), 1.35, 0.94)
		_laser_mi = MeshInstance3D.new()
		_laser_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_laser_mi)

		var tgt_init := _primary_target_pos()
		for i in SPEAR_COUNT:
			var ang := TAU * float(i) / float(SPEAR_COUNT) + rng.randf_range(-0.05, 0.05)
			var pr := _basin_r * rng.randf_range(0.86, 0.98)
			var py := _floor_y + rng.randf_range(2.2, 5.2)
			var start_p := Vector3(_origin.x + cos(ang) * pr, py, _origin.z + sin(ang) * pr)
			var rise_t := float(i) * 0.014
			var lock_t := rise_t + RISE_SEC
			var fire_t := lock_t + LOCK_SEC + float(i) * (STAGGER - 0.014)
			var scatter_ang := rng.randf_range(0.0, TAU)
			var scatter_r := rng.randf_range(0.4, 5.5)
			var scatter := Vector3(cos(scatter_ang) * scatter_r, 0.0, sin(scatter_ang) * scatter_r)
			_spears.append({
				"start": start_p,
				"scatter": scatter,
				"target": Vector3(tgt_init.x + scatter.x, _floor_y + 0.15, tgt_init.z + scatter.z),
				"rise_t": rise_t,
				"lock_t": lock_t,
				"fire_t": fire_t,
				"locked": false,
				"landed": false,
				"lock_sfx": false,
				"plant": (i % 3 == 0),
			})
		_total_life = _spears.back().fire_t + 1.35
		if initial_age < 0.25:
			Sfx.play("sovereign_spear_rise", _origin + Vector3.UP * 2.0)
		_step(0.0)

	func _primary_target_pos() -> Vector3:
		if is_instance_valid(_caster):
			var t: Variant = _caster.get("_target")
			if is_instance_valid(t):
				return (t as Node3D).global_position
		return _origin + Vector3(0, 0, -5.0)

	func _physics_process(delta: float) -> void:
		_age += delta
		if _age >= _total_life:
			queue_free()
			return
		_step(delta)

	func _step(delta: float) -> void:
		var live_tgt := _primary_target_pos()
		var mm := _spear_mm.multimesh
		var st_l := SurfaceTool.new()
		st_l.begin(Mesh.PRIMITIVE_TRIANGLES)
		var l_verts := 0
		var sfx_budget := 2

		for i in SPEAR_COUNT:
			var sp: Dictionary = _spears[i]
			if _age < float(sp.rise_t) or bool(sp.landed):
				mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0, -500, 0)))
				continue
			var start_p: Vector3 = sp.start
			var tgt: Vector3 = sp.target
			var pos := start_p
			if _age < float(sp.lock_t):
				var ru := clampf((_age - float(sp.rise_t)) / RISE_SEC, 0.0, 1.0)
				pos = Vector3(start_p.x, lerpf(_floor_y - 3.5, start_p.y, 1.0 - pow(1.0 - ru, 2.0)), start_p.z)
			elif _age < float(sp.fire_t):
				var lock_elapsed := _age - float(sp.lock_t)
				if not bool(sp.lock_sfx) and (i % 10 == 0):
					sp.lock_sfx = true
					if lock_elapsed < 0.25:
						Sfx.play("sovereign_spear_lock", start_p)
				if lock_elapsed < TRACK_SEC and not bool(sp.locked):
					var want := Vector3(live_tgt.x + (sp.scatter as Vector3).x, _floor_y + 0.15, live_tgt.z + (sp.scatter as Vector3).z)
					var rel := Vector2(want.x - _origin.x, want.z - _origin.z)
					if rel.length() > _basin_r - 1.8:
						rel = rel.normalized() * (_basin_r - 1.8)
						want = Vector3(_origin.x + rel.x, _floor_y + 0.15, _origin.z + rel.y)
					sp.target = tgt.lerp(want, clampf(delta * 5.5, 0.0, 1.0))
					tgt = sp.target
				else:
					sp.locked = true
				pos = start_p + Vector3(0.0, sin(_age * 18.0 + float(i)) * 0.09, 0.0)
				# Razor laser targeting line
				var bdir := (tgt - pos).normalized()
				var side_v := bdir.cross(Vector3.UP)
				if side_v.length_squared() < 0.001:
					side_v = Vector3.RIGHT
				side_v = side_v.normalized()
				var w := 0.072 if bool(sp.locked) else 0.038
				st_l.add_vertex(pos - side_v * w); st_l.add_vertex(pos + side_v * w); st_l.add_vertex(tgt + side_v * w)
				st_l.add_vertex(pos - side_v * w); st_l.add_vertex(tgt + side_v * w); st_l.add_vertex(tgt - side_v * w)
				l_verts += 6
			else:
				var dist := maxf(1.0, start_p.distance_to(tgt))
				var flight_dur := dist / ROCKET_SPEED
				var fu := clampf((_age - float(sp.fire_t)) / flight_dur, 0.0, 1.0)
				pos = start_p.lerp(tgt, fu)
				if fu >= 1.0:
					sp.landed = true
					_on_spear_land(tgt, (tgt - start_p).normalized(), bool(sp.plant), sfx_budget > 0)
					if sfx_budget > 0:
						sfx_budget -= 1
					mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0, -500, 0)))
					continue
			var look_dir := (tgt - pos).normalized()
			if look_dir.is_zero_approx():
				look_dir = Vector3.FORWARD
			var b := Basis.looking_at(look_dir, Vector3.UP if absf(look_dir.y) < 0.96 else Vector3.RIGHT).scaled(Vector3(1.55, 1.55, 2.05))
			mm.set_instance_transform(i, Transform3D(b, pos))

		if l_verts > 0:
			var lm := st_l.commit()
			lm.surface_set_material(0, _laser_mat)
			_laser_mi.mesh = lm
		else:
			_laser_mi.mesh = null

	func _on_spear_land(at: Vector3, dir: Vector3, should_plant: bool, play_sfx: bool) -> void:
		if play_sfx:
			Sfx.play("sovereign_spear_fire", at)
		Frost.spawn_ice_debris(self, at + Vector3.UP * 0.3, 6, 0.30, 2.8, 6.2, 0.36)
		if should_plant and _planted_count < MAX_PLANTED and is_instance_valid(get_parent()):
			_planted_count += 1
			var pillar := PlantedSpearBody.new()
			pillar.setup_spear(Vector3(at.x, _floor_y, at.z), dir, _caster)
			get_parent().add_child(pillar)
		if _visual_only or not is_instance_valid(_caster) or _caster.get("alive") != true:
			return
		for victim in _caster.call("_candidates"):
			if not _caster.call("_is_hostile", victim):
				continue
			var off: Vector3 = victim.global_position - at
			if absf(off.y) > 2.0 or Vector2(off.x, off.z).length_squared() > 1.85 * 1.85:
				continue
			_caster.attacked.emit(_caster, _damage * 0.65, victim)
			if _caster.get("alive") == true:
				Frost.apply_cold(victim, 1, int(_caster.get("kind")), _caster)


# =============================================================================
# SPELL 2: THE AVALANCHE PINBALL (8 Spinning 80-MPH Monoliths + Shrapnel Shotgun!)
# =============================================================================
class TumblingMonolithBody extends StaticBody3D:
	var owner_pinball: AvalanchePinball = null
	var idx := 0
	var vel := Vector3.ZERO
	var alive_block := true
	var age := 0.0
	var hp := 30.0
	var _mesh: MeshInstance3D

	func setup_block(p_owner: AvalanchePinball, i: int, start_pos: Vector3, init_vel: Vector3) -> void:
		owner_pinball = p_owner
		idx = i
		vel = init_vel
		name = "TumblingMonolith_%02d" % i
		collision_layer = 2
		collision_mask = 0
		var col := CollisionShape3D.new()
		var sph := SphereShape3D.new()
		sph.radius = 1.25
		col.shape = sph
		add_child(col)
		var spells := load("res://scripts/glacier_sovereign_spells.gd")
		_mesh = MeshInstance3D.new()
		_mesh.mesh = spells.monolith_block_mesh()
		_mesh.material_override = spells._monolith_pbr_mat()
		_mesh.scale = Vector3.ONE * 1.18
		_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(_mesh)
		position = start_pos

	func take_damage(amount: float, _source_id: int = 0, _headshot: bool = false) -> void:
		if not alive_block or owner_pinball == null:
			return
		hp -= maxf(amount, 16.0)
		if hp <= 0.0:
			owner_pinball.detonate_block(self, true)

	func receive_cover_hit(amount: float, _source_id: int = 0, is_heavy: bool = false, _force: Vector3 = Vector3.ZERO) -> void:
		take_damage(amount * (2.5 if is_heavy else 1.0))

	func receive_relic_hit(amount: float, _source_id: int = 0) -> void:
		take_damage(amount)


class AvalanchePinball extends Node3D:
	const BLOCK_COUNT := 8
	const BLOCK_SPEED := 25.0
	const SHARD_SPEED := 20.5
	const LIFE := 8.5

	var _caster: Node = null
	var _visual_only := false
	var _origin := Vector3.ZERO
	var _floor_y := 0.0
	var _basin_r := DEFAULT_BASIN_R
	var _damage := 24.0
	var _age := 0.0
	var _blocks: Array[TumblingMonolithBody] = []
	var _shards: Array[Dictionary] = []
	var _shard_mm: MultiMeshInstance3D

	func configure(origin: Vector3, seed_val: int, basin_r: float, damage: float,
			caster: Node, visual_only: bool, initial_age: float = 0.0) -> void:
		top_level = true
		global_position = Vector3.ZERO
		_origin = origin
		_floor_y = origin.y
		_basin_r = clampf(basin_r, 15.0, 32.0)
		_damage = damage
		_caster = caster
		_visual_only = visual_only
		_age = initial_age
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_val
		var spells := load("res://scripts/glacier_sovereign_spells.gd")

		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = Frost.shard_chunk_mesh()
		mm.instance_count = 96
		for k in 96:
			mm.set_instance_transform(k, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0, -500, 0)))
		_shard_mm = MultiMeshInstance3D.new()
		_shard_mm.multimesh = mm
		_shard_mm.material_override = spells._crystal_mat(Color("0c387e"), Color("2294f8"), 1.15, 0.95)
		_shard_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_shard_mm)

		for i in BLOCK_COUNT:
			var ang := TAU * float(i) / float(BLOCK_COUNT) + rng.randf_range(-0.15, 0.15)
			var start_p := Vector3(_origin.x + cos(ang) * (_basin_r * 0.78), _floor_y + 1.1, _origin.z + sin(ang) * (_basin_r * 0.78))
			var v_ang := ang + PI + rng.randf_range(-0.55, 0.55)
			var spd := BLOCK_SPEED * rng.randf_range(0.88, 1.14)
			var blk := TumblingMonolithBody.new()
			blk.setup_block(self, i, start_p, Vector3(cos(v_ang) * spd, 0.0, sin(v_ang) * spd))
			add_child(blk)
			_blocks.append(blk)
		if initial_age < 0.25:
			Sfx.play("sovereign_monolith_roll", _origin)
		if initial_age > 0.0:
			_sim(initial_age)

	func detonate_block(blk: TumblingMonolithBody, player_popped: bool) -> void:
		if not blk.alive_block:
			return
		blk.alive_block = false
		var at := blk.position
		blk.hide()
		blk.collision_layer = 0
		Sfx.play("sovereign_monolith_roll", at)
		Sfx.play("monolith_shatter", at)
		Frost.spawn_ice_debris(self, at, 14, 0.65, 4.0, 9.0, 0.62)
		# 360-degree shotgun blast of 12 floor-skimming ice shrapnel shards!
		for k in 12:
			var a := TAU * float(k) / 12.0
			_shards.append({
				"pos": Vector3(at.x, _floor_y + 0.65, at.z),
				"vel": Vector3(cos(a) * SHARD_SPEED, 0.0, sin(a) * SHARD_SPEED),
				"age": 0.0,
				"alive": true,
				"hit": {},
			})
		if not _visual_only and player_popped and is_instance_valid(_caster) and _caster.get("alive") == true:
			var bp: Vector3 = (_caster as Node3D).global_position
			if Vector2(bp.x - at.x, bp.z - at.z).length() <= 5.8:
				var dmg := maxf(65.0, float(_caster.get("max_health")) * 0.06)
				if _caster.has_method("take_damage"):
					_caster.call("take_damage", dmg, 1, false)
				if _caster.get("alive") == true and _caster.has_method("stagger"):
					_caster.call("stagger", 1.5)

	func _physics_process(delta: float) -> void:
		_age += delta
		if _age >= LIFE + 1.5:
			queue_free()
			return
		_sim(delta)

	func _sim(delta: float) -> void:
		var tree := get_tree()
		var spears: Array = tree.get_nodes_in_group("sovereign_planted_spears") if tree != null else []
		for blk in _blocks:
			if not is_instance_valid(blk) or not blk.alive_block:
				continue
			blk.age += delta
			if _age >= LIFE:
				detonate_block(blk, false)
				continue
			blk.position += blk.vel * delta
			blk.position.y = _floor_y + 1.15
			blk._mesh.rotate_y(delta * 5.2)
			blk._mesh.rotate_x(delta * 4.4)
			var rel := Vector2(blk.position.x - _origin.x, blk.position.z - _origin.z)
			var wr := _basin_r - 1.5
			if rel.length() > wr:
				var n2 := rel.normalized()
				blk.position.x = _origin.x + n2.x * wr
				blk.position.z = _origin.z + n2.y * wr
				var vn := blk.vel.x * n2.x + blk.vel.z * n2.y
				if vn > 0.0:
					blk.vel.x -= 2.0 * vn * n2.x
					blk.vel.z -= 2.0 * vn * n2.y
					Sfx.play("sovereign_monolith_roll", blk.position)
			# Colliding into a leftover Planted Spear detonates BOTH into a 360° shotgun blast!
			for sp in spears:
				if not is_instance_valid(sp) or not bool(sp.get("alive_spear")):
					continue
				var sp_pos: Vector3 = (sp as Node3D).global_position
				if Vector2(blk.position.x - sp_pos.x, blk.position.z - sp_pos.z).length_squared() <= 1.85 * 1.85:
					sp.call("shatter", true)
					detonate_block(blk, false)
					break
			if not blk.alive_block or _visual_only:
				continue
			if is_instance_valid(_caster) and _caster.get("alive") == true:
				for victim in _caster.call("_candidates"):
					if not _caster.call("_is_hostile", victim):
						continue
					var off: Vector3 = victim.global_position - blk.position
					if absf(off.y) > 1.8 or Vector2(off.x, off.z).length_squared() > 1.65 * 1.65:
						continue
					_caster.attacked.emit(_caster, _damage * 1.05, victim)
					Frost.apply_cold(victim, 2, int(_caster.get("kind")), _caster)
					detonate_block(blk, false)
					break

		# Monolith-on-monolith collision -> BOTH violently detonate into 360° shrapnel!
		for i in _blocks.size():
			var a := _blocks[i]
			if not is_instance_valid(a) or not a.alive_block or a.age < 0.7:
				continue
			for j in range(i + 1, _blocks.size()):
				var b := _blocks[j]
				if not is_instance_valid(b) or not b.alive_block or b.age < 0.7:
					continue
				if Vector2(a.position.x - b.position.x, a.position.z - b.position.z).length_squared() <= 2.35 * 2.35:
					detonate_block(a, false)
					detonate_block(b, false)
					break

		# Step 360° floor-skimming ice-shrapnel shotgun shards!
		var mm := _shard_mm.multimesh
		var cur := 0
		for sh: Dictionary in _shards:
			if not bool(sh.alive):
				continue
			sh.age = float(sh.age) + delta
			if float(sh.age) > 1.45:
				sh.alive = false
				continue
			sh.pos = (sh.pos as Vector3) + (sh.vel as Vector3) * delta
			var p: Vector3 = sh.pos
			if cur < 96:
				var rot := Basis(Vector3.UP, float(sh.age) * 14.0).scaled(Vector3.ONE * 1.35)
				mm.set_instance_transform(cur, Transform3D(rot, p))
				cur += 1
			if not _visual_only and is_instance_valid(_caster) and _caster.get("alive") == true:
				var hm: Dictionary = sh.hit
				for victim in _caster.call("_candidates"):
					if not _caster.call("_is_hostile", victim) or hm.has(victim):
						continue
					var off: Vector3 = victim.global_position - p
					if off.y > 1.0 or off.y < -1.0 or Vector2(off.x, off.z).length_squared() > 0.90 * 0.90:
						continue
					hm[victim] = true
					_caster.attacked.emit(_caster, _damage * 0.58, victim)
					Frost.apply_cold(victim, 1, int(_caster.get("kind")), _caster)
		for k in range(cur, 96):
			mm.set_instance_transform(k, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0, -500, 0)))


# =============================================================================
# SPELL 3: THE BLACK-ICE RICOCHET (Mirror Black-Ice Triple-Dash + Buzzsaw + Chakrams!)
# =============================================================================
class BlackIceRicochet extends Node3D:
	const DURATION := 6.6
	const CHAKRAM_SPEED := 16.5
	const MAX_CHAKRAMS := 60

	var _caster: Node = null
	var _twist: Node = null
	var _visual_only := false
	var _origin := Vector3.ZERO
	var _floor_y := 0.0
	var _basin_r := DEFAULT_BASIN_R
	var _damage := 24.0
	var _age := 0.0

	var _ice_mi: MeshInstance3D
	var _ice_mat: ShaderMaterial
	var _buzzsaw_mi: MeshInstance3D
	var _chakram_mm: MultiMeshInstance3D
	var _chakrams: Array[Dictionary] = []

	func configure(origin: Vector3, basin_r: float, damage: float, caster: Node,
			twist_node: Node, visual_only: bool, initial_age: float = 0.0) -> void:
		top_level = true
		global_position = Vector3.ZERO
		_origin = origin
		_floor_y = origin.y
		_basin_r = clampf(basin_r, 15.0, 32.0)
		_damage = damage
		_caster = caster
		_twist = twist_node
		_visual_only = visual_only
		_age = initial_age
		var spells := load("res://scripts/glacier_sovereign_spells.gd")

		_ice_mi = MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(_basin_r * 2.1, _basin_r * 2.1)
		_ice_mi.mesh = plane
		_ice_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ice_mat = ShaderMaterial.new()
		_ice_mat.shader = spells._ensure_black_ice_shader()
		var scratch_tex: Texture2D = load("res://assets/world/pale_gorge/ice_scratches.png")
		if scratch_tex != null:
			_ice_mat.set_shader_parameter(&"scratch_tex", scratch_tex)
		_ice_mat.set_shader_parameter(&"intensity", 0.0)
		_ice_mi.material_override = _ice_mat
		_ice_mi.position = Vector3(_origin.x, _floor_y + 0.06, _origin.z)
		add_child(_ice_mi)

		# 20-foot (radius ~3.1m) horizontal crystalline buzzsaw aura orbiting the ricocheting boss!
		_buzzsaw_mi = MeshInstance3D.new()
		_buzzsaw_mi.mesh = spells.chakram_mesh()
		_buzzsaw_mi.material_override = spells._crystal_mat(Color("082858"), Color("1898f8"), 1.15, 0.95)
		_buzzsaw_mi.scale = Vector3(3.6, 2.4, 3.6)
		_buzzsaw_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_buzzsaw_mi.position = Vector3(_origin.x, _floor_y + 1.05, _origin.z)
		add_child(_buzzsaw_mi)

		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = spells.chakram_mesh()
		mm.instance_count = MAX_CHAKRAMS
		for k in MAX_CHAKRAMS:
			mm.set_instance_transform(k, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0, -500, 0)))
		_chakram_mm = MultiMeshInstance3D.new()
		_chakram_mm.multimesh = mm
		_chakram_mm.material_override = spells._crystal_mat(Color("1662c8"), Color("38ccff"), 2.1, 1.0)
		_chakram_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_chakram_mm)

		if is_instance_valid(_twist) and _twist.has_method("set_black_ice"):
			_twist.call("set_black_ice", true)
		if initial_age < 0.25:
			Sfx.play("sovereign_black_ice", _origin)
		# Initial ring of 12 bouncing ice-chakrams on activation!
		shed_chakram_ring(_origin)
		if initial_age > 0.0:
			_step_chakrams(minf(initial_age, 0.52))

	func _exit_tree() -> void:
		if is_instance_valid(_twist) and _twist.has_method("set_black_ice"):
			_twist.call("set_black_ice", false)

	func shed_chakram_ring(at: Vector3) -> void:
		Sfx.play("sovereign_chakram_bounce", at)
		Frost.spawn_ice_debris(self, at + Vector3.UP * 0.6, 10, 0.5, 3.5, 7.5, 0.45)
		for k in 12:
			var a := TAU * float(k) / 12.0 + _age * 0.7
			_chakrams.append({
				"pos": Vector3(at.x, _floor_y + 0.48, at.z),
				"vel": Vector3(cos(a) * CHAKRAM_SPEED, 0.0, sin(a) * CHAKRAM_SPEED),
				"age": 0.0,
				"alive": true,
				"hit": {},
			})

	func _physics_process(delta: float) -> void:
		_age += delta
		if _age >= DURATION + 1.2:
			queue_free()
			return
		var fade := smoothstep(0.0, 0.35, _age) * (1.0 - smoothstep(DURATION - 0.45, DURATION + 0.25, _age))
		if _ice_mat != null:
			_ice_mat.set_shader_parameter(&"intensity", clampf(fade, 0.0, 1.0))
		if _age >= DURATION and is_instance_valid(_twist) and _twist.has_method("set_black_ice"):
			_twist.call("set_black_ice", false)
		if _age < DURATION and ((is_instance_valid(_caster) and _caster.get("alive") == true) or _caster == null):
			_buzzsaw_mi.visible = true
			if is_instance_valid(_caster):
				_buzzsaw_mi.position = (_caster as Node3D).global_position + Vector3.UP * 1.05
			else:
				_buzzsaw_mi.position = _origin + Vector3.UP * 1.05
			_buzzsaw_mi.rotate_y(delta * 24.0)
		else:
			_buzzsaw_mi.visible = false
		_step_chakrams(delta)

	func _step_chakrams(delta: float) -> void:
		var mm := _chakram_mm.multimesh
		var cur := 0
		for ch: Dictionary in _chakrams:
			if not bool(ch.alive):
				continue
			ch.age = float(ch.age) + delta
			if float(ch.age) > 4.2 or _age >= DURATION + 0.8:
				ch.alive = false
				continue
			var pos: Vector3 = (ch.pos as Vector3) + (ch.vel as Vector3) * delta
			var rel := Vector2(pos.x - _origin.x, pos.z - _origin.z)
			var wr := _basin_r - 1.0
			if rel.length() > wr:
				var n2 := rel.normalized()
				pos.x = _origin.x + n2.x * wr
				pos.z = _origin.z + n2.y * wr
				var v: Vector3 = ch.vel
				var vn := v.x * n2.x + v.z * n2.y
				if vn > 0.0:
					v.x -= 2.0 * vn * n2.x
					v.z -= 2.0 * vn * n2.y
					ch.vel = v
					(ch.hit as Dictionary).clear()
			ch.pos = pos
			if cur < MAX_CHAKRAMS:
				mm.set_instance_transform(cur, Transform3D(Basis(Vector3.UP, float(ch.age) * 18.0).scaled(Vector3.ONE * 1.25), pos))
				cur += 1
			if not _visual_only and is_instance_valid(_caster) and _caster.get("alive") == true:
				var hm: Dictionary = ch.hit
				for victim in _caster.call("_candidates"):
					if not _caster.call("_is_hostile", victim) or hm.has(victim):
						continue
					var off: Vector3 = victim.global_position - pos
					# Floor-skimming chakrams are cleanly JUMPABLE!
					if off.y > 0.85 or off.y < -0.9 or Vector2(off.x, off.z).length_squared() > 0.95 * 0.95:
						continue
					hm[victim] = true
					_caster.attacked.emit(_caster, _damage * 0.62, victim)
					Frost.apply_cold(victim, 1, int(_caster.get("kind")), _caster)
		for k in range(cur, MAX_CHAKRAMS):
			mm.set_instance_transform(k, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0, -500, 0)))


# =============================================================================
# SPELL 4: THE CHASM-SPLITTER (60ft Cleave + Glowing Fissure + Ice Rain + Frost-Beam + Slam!)
# =============================================================================
class ChasmSplitter extends Node3D:
	const TOTAL_LIFE := 7.6
	const CLEAVE_AT := 0.85
	const BEAM_W_START := 1.45
	const BEAM_W_END := 3.45
	const BEAM_E_START := 3.85
	const BEAM_E_END := 5.85
	const SLAM_AT := 6.25
	const GAP_HALF_W := 2.75 # 5.5 m wide glowing chasm gap to dash-sling across!

	var _caster: Node = null
	var _visual_only := false
	var _center := Vector3.ZERO
	var _floor_y := 0.0
	var _damage := 24.0
	var _age := 0.0
	var _cleave_sfx := false
	var _slam_fired := false

	var _giant_blade: MeshInstance3D
	var _fissure_mi: MeshInstance3D
	var _beam_mi: MeshInstance3D
	var _beam_mat: StandardMaterial3D
	var _rain_sites: Array[Dictionary] = []
	var _rain_mm: MultiMeshInstance3D
	var _beam_tick := 0.0
	var _gap_tick := 0.0

	func configure(center: Vector3, seed_val: int, damage: float, caster: Node,
			visual_only: bool, initial_age: float = 0.0) -> void:
		top_level = true
		global_position = Vector3.ZERO
		_center = center
		_floor_y = center.y
		_damage = damage
		_caster = caster
		_visual_only = visual_only
		_age = initial_age
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_val
		var spells := load("res://scripts/glacier_sovereign_spells.gd")

		# Colossal 60-foot (18m) crystal blade rising & cleaving straight down the center!
		_giant_blade = MeshInstance3D.new()
		var b_box := BoxMesh.new()
		b_box.size = Vector3(0.65, 18.0, 2.2)
		_giant_blade.mesh = b_box
		_giant_blade.material_override = spells._crystal_mat(Color("0c3e8c"), Color("229eff"), 1.55, 0.94)
		_giant_blade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_giant_blade.position = Vector3(_center.x, _floor_y + 9.0, _center.z)
		add_child(_giant_blade)

		# Glowing bottomless chasm fissure splitting West (-X) and East (+X) shelves
		_fissure_mi = MeshInstance3D.new()
		var f_plane := PlaneMesh.new()
		f_plane.size = Vector2(GAP_HALF_W * 2.35, 52.0)
		_fissure_mi.mesh = f_plane
		var f_mat := ShaderMaterial.new()
		f_mat.shader = spells._ensure_chasm_shader()
		var scratch_tex: Texture2D = load("res://assets/world/pale_gorge/ice_scratches.png")
		if scratch_tex != null:
			f_mat.set_shader_parameter(&"scratch_tex", scratch_tex)
		_fissure_mi.material_override = f_mat
		_fissure_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_fissure_mi.position = Vector3(_center.x, _floor_y + 0.08, _center.z)
		_fissure_mi.scale = Vector3(0.01, 1.0, 1.0)
		add_child(_fissure_mi)

		# Massive sweeping glacial frost-beam clearing one shelf at a time (deep cobalt sheath + bright cyan core)!
		_beam_mat = spells._crystal_mat(Color("0a4296"), Color("1c8eff"), 1.35, 0.86)
		_beam_mi = MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 1.65
		cyl.bottom_radius = 1.65
		cyl.height = 30.0
		_beam_mi.mesh = cyl
		_beam_mi.material_override = _beam_mat
		_beam_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var core_mi := MeshInstance3D.new()
		var core_cyl := CylinderMesh.new()
		core_cyl.top_radius = 0.72
		core_cyl.bottom_radius = 0.72
		core_cyl.height = 30.0
		core_mi.mesh = core_cyl
		core_mi.material_override = spells._crystal_mat(Color("3caeff"), Color("94ecff"), 1.85, 0.94)
		core_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_beam_mi.add_child(core_mi)
		_beam_mi.visible = false
		add_child(_beam_mi)

		# 26 falling icicle-rain shards across both halves of the arena
		var r_mm := MultiMesh.new()
		r_mm.transform_format = MultiMesh.TRANSFORM_3D
		r_mm.mesh = Frost.lance_mesh()
		r_mm.instance_count = 26
		for k in 26:
			r_mm.set_instance_transform(k, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0, -500, 0)))
			var side_sign := -1.0 if (k % 2 == 0) else 1.0
			var rx := _center.x + side_sign * rng.randf_range(GAP_HALF_W + 1.8, 21.0)
			var rz := _center.z + rng.randf_range(-19.0, 19.0)
			_rain_sites.append({
				"pt": Vector3(rx, _floor_y, rz),
				"drop_t": 1.25 + float(k) * 0.18,
				"landed": false,
			})
		_rain_mm = MultiMeshInstance3D.new()
		_rain_mm.multimesh = r_mm
		_rain_mm.material_override = spells._crystal_mat(Color("0c3474"), Color("1e8ef4"), 1.15, 0.96)
		_rain_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_rain_mm)

		if initial_age < 0.25:
			Sfx.play("sovereign_chasm_split", _center)
		_physics_process(0.0)

	func _physics_process(delta: float) -> void:
		_age += delta
		if _age >= TOTAL_LIFE:
			queue_free()
			return
		# 60-foot blade cleave animation (0..1.1s)
		if _age < 1.15:
			_giant_blade.visible = true
			var cu := clampf(_age / CLEAVE_AT, 0.0, 1.0)
			var pitch := lerpf(-0.95, 1.48, cu * cu)
			_giant_blade.rotation = Vector3(pitch, 0.0, 0.0)
			_giant_blade.position = Vector3(_center.x, _floor_y + lerpf(9.5, 2.2, cu), _center.z)
		else:
			_giant_blade.visible = false

		# Fissure opens at CLEAVE_AT and slams shut at SLAM_AT!
		if _age >= CLEAVE_AT and _age < SLAM_AT:
			if not _cleave_sfx:
				_cleave_sfx = true
				Sfx.play("monolith_shatter", _center)
			var open_u := clampf((_age - CLEAVE_AT) / 0.35, 0.0, 1.0)
			_fissure_mi.visible = true
			_fissure_mi.scale = Vector3(open_u, 1.0, 1.0)
			# Grounded players standing inside the glowing chasm fissure take updraft cold damage!
			if not _visual_only and is_instance_valid(_caster) and _caster.get("alive") == true:
				_gap_tick -= delta
				if _gap_tick <= 0.0:
					_gap_tick = 0.38
					for victim in _caster.call("_candidates"):
						if not _caster.call("_is_hostile", victim):
							continue
						var vp: Vector3 = victim.global_position
						# Jumping/dashing/flying above the chasm clears it cleanly!
						if (vp.y - _floor_y) > 0.72:
							continue
						if absf(vp.x - _center.x) < GAP_HALF_W - 0.35 and absf(vp.z - _center.z) < 25.0:
							_caster.attacked.emit(_caster, _damage * 0.45, victim)
							Frost.apply_cold(victim, 1, int(_caster.get("kind")), _caster)
		else:
			_fissure_mi.visible = false

		# Sweeping frost-beam across West shelf (-X), then East shelf (+X)!
		var beam_side := 0.0
		var beam_u := 0.0
		if _age >= BEAM_W_START and _age <= BEAM_W_END:
			beam_side = -1.0
			beam_u = (_age - BEAM_W_START) / (BEAM_W_END - BEAM_W_START)
		elif _age >= BEAM_E_START and _age <= BEAM_E_END:
			beam_side = 1.0
			beam_u = (_age - BEAM_E_START) / (BEAM_E_END - BEAM_E_START)
		if beam_side != 0.0:
			_beam_mi.visible = true
			var sweep_z := lerpf(-20.0, 20.0, beam_u)
			var beam_origin := Vector3(_center.x, _floor_y + 1.35, sweep_z)
			var beam_dir := Vector3(beam_side, 0.0, 0.0)
			_beam_mi.position = beam_origin + beam_dir * 14.0
			_beam_mi.rotation = Vector3(0.0, 0.0, PI * 0.5)
			if not _visual_only and is_instance_valid(_caster) and _caster.get("alive") == true:
				_beam_tick -= delta
				if _beam_tick <= 0.0:
					_beam_tick = 0.25
					for victim in _caster.call("_candidates"):
						if not _caster.call("_is_hostile", victim):
							continue
						var vp: Vector3 = victim.global_position
						if (vp.x - _center.x) * beam_side > 1.2 and absf(vp.z - sweep_z) <= 2.3 and absf(vp.y - _floor_y) <= 2.8:
							_caster.attacked.emit(_caster, _damage * 0.72, victim)
							Frost.apply_cold(victim, 2, int(_caster.get("kind")), _caster)
		else:
			_beam_mi.visible = false

		# Sky ice-shard rain
		var mm := _rain_mm.multimesh
		for k in _rain_sites.size():
			var rs: Dictionary = _rain_sites[k]
			var dt := _age - float(rs.drop_t)
			if dt < 0.0 or bool(rs.landed):
				mm.set_instance_transform(k, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0, -500, 0)))
				continue
			var u := clampf(dt / 0.55, 0.0, 1.0)
			var pt: Vector3 = rs.pt
			var pos := Vector3(pt.x, lerpf(_floor_y + 18.0, _floor_y, u), pt.z)
			mm.set_instance_transform(k, Transform3D(Basis(Vector3.RIGHT, -PI * 0.5).scaled(Vector3(1.4, 1.4, 1.7)), pos))
			if u >= 1.0:
				rs.landed = true
				Frost.spawn_ice_debris(self, pt + Vector3.UP * 0.2, 4, 0.25, 2.2, 5.0, 0.32)
				if not _visual_only and is_instance_valid(_caster) and _caster.get("alive") == true:
					for victim in _caster.call("_candidates"):
						if not _caster.call("_is_hostile", victim):
							continue
						if Vector2(victim.global_position.x - pt.x, victim.global_position.z - pt.z).length_squared() <= 1.75 * 1.75:
							_caster.attacked.emit(_caster, _damage * 0.52, victim)

		# Slam-shut shockwave ring at SLAM_AT!
		if not _slam_fired and _age >= SLAM_AT:
			_slam_fired = true
			Sfx.play("sovereign_chasm_split", _center)
			if is_instance_valid(get_parent()):
				Frost.spawn_quake_ring(get_parent() as Node3D, _center, 1.6, 25.0, 1.8, 1.15, 0.0)
			if not _visual_only and is_instance_valid(_caster) and _caster.get("alive") == true:
				for victim in _caster.call("_candidates"):
					if not _caster.call("_is_hostile", victim):
						continue
					if (victim.global_position.y - _floor_y) > 0.98:
						continue
					_caster.attacked.emit(_caster, _damage * 0.95, victim)
					Frost.apply_cold(victim, 2, int(_caster.get("kind")), _caster)


# =============================================================================
# SPELL 5: THE PRISM-CORE DETONATION (Cover Behind Monolith OR Greedy DPS-Break!)
# =============================================================================
class PrismShellBody extends StaticBody3D:
	var owner_prism: PrismCoreDetonation = null
	var shell_hp := 180.0
	var max_shell_hp := 180.0
	var broken := false
	var _shell_mi: MeshInstance3D

	func setup_shell(p_owner: PrismCoreDetonation, center: Vector3, hp_val: float) -> void:
		owner_prism = p_owner
		shell_hp = hp_val
		max_shell_hp = hp_val
		name = "PrismCrystalShell"
		collision_layer = 2
		collision_mask = 0
		var col := CollisionShape3D.new()
		var sph := SphereShape3D.new()
		sph.radius = 2.4
		col.shape = sph
		add_child(col)
		var spells := load("res://scripts/glacier_sovereign_spells.gd")
		_shell_mi = MeshInstance3D.new()
		var geo := SphereMesh.new()
		geo.radius = 2.45
		geo.height = 4.90
		geo.radial_segments = 10
		geo.rings = 5
		_shell_mi.mesh = geo
		_shell_mi.material_override = spells._crystal_mat(Color("0a2e6a"), Color("1888f0"), 0.92, 0.78)
		_shell_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(_shell_mi)
		# Orbiting ripped-up ice spears & monolith shards circling the crystal shell!
		var orbit_mat: StandardMaterial3D = spells._crystal_mat(Color("08265c"), Color("229eff"), 1.25, 0.96)
		for k in 10:
			var ang := TAU * float(k) / 10.0
			var shard := MeshInstance3D.new()
			shard.mesh = Frost.spike_mesh()
			shard.material_override = orbit_mat
			shard.scale = Vector3(1.15, 1.95, 1.15)
			shard.position = Vector3(cos(ang) * 3.15, sin(ang * 2.0) * 0.95, sin(ang) * 3.15)
			shard.rotation = Vector3(0.45, -ang, 0.55)
			shard.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_shell_mi.add_child(shard)
		position = center + Vector3.UP * 1.8

	func take_damage(amount: float, _source_id: int = 0, _headshot: bool = false) -> void:
		if broken or owner_prism == null:
			return
		shell_hp -= maxf(amount, 1.0)
		Sfx.play("shard_shatter", global_position)
		if shell_hp <= 0.0:
			broken = true
			hide()
			collision_layer = 0
			owner_prism.on_shell_shattered()

	func receive_cover_hit(amount: float, _source_id: int = 0, is_heavy: bool = false, _force: Vector3 = Vector3.ZERO) -> void:
		take_damage(amount * (1.35 if is_heavy else 1.0))

	func receive_relic_hit(amount: float, _source_id: int = 0) -> void:
		take_damage(amount)


class PrismCoreDetonation extends Node3D:
	const CHARGE_SEC := 4.5
	const BEAM_COUNT := 6
	const BEAM_LEN := 26.0
	const ROT_SPEED := 0.78

	var _caster: Node = null
	var _twist: Node = null
	var _visual_only := false
	var _center := Vector3.ZERO
	var _floor_y := 0.0
	var _damage := 24.0
	var _age := 0.0
	var _resolved := false
	var _beam_tick := 0.0

	var shell_body: PrismShellBody
	var _beam_mi: MeshInstance3D
	var _beam_mat: StandardMaterial3D
	var _light: OmniLight3D

	func configure(center: Vector3, shell_hp: float, damage: float, caster: Node,
			twist_node: Node, visual_only: bool, initial_age: float = 0.0) -> void:
		top_level = true
		global_position = Vector3.ZERO
		_center = center
		_floor_y = center.y
		_damage = damage
		_caster = caster
		_twist = twist_node
		_visual_only = visual_only
		_age = initial_age
		var spells := load("res://scripts/glacier_sovereign_spells.gd")

		# Magnetically rip every leftover Planted Spear off the floor into the prism shell!
		var tree := get_tree()
		if tree != null:
			for sp in tree.get_nodes_in_group("sovereign_planted_spears"):
				if is_instance_valid(sp) and bool(sp.get("alive_spear")):
					sp.call("shatter", true)

		shell_body = PrismShellBody.new()
		shell_body.setup_shell(self, _center, shell_hp)
		add_child(shell_body)

		_beam_mat = spells._crystal_mat(Color("0a429e"), Color("1c96ff"), 1.45, 0.94)
		_beam_mi = MeshInstance3D.new()
		_beam_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_beam_mi)

		_light = OmniLight3D.new()
		_light.light_color = ICE_CYAN
		_light.light_energy = 3.0
		_light.omni_range = 18.0
		_light.position = _center + Vector3.UP * 2.2
		add_child(_light)

		if is_instance_valid(_twist) and _twist.has_method("set_prism_pull"):
			_twist.call("set_prism_pull", true, _center, BEAM_LEN, 4.4)
		if initial_age < 0.25:
			Sfx.play("sovereign_prism_core", _center + Vector3.UP * 2.0)

	func _exit_tree() -> void:
		if is_instance_valid(_twist) and _twist.has_method("set_prism_pull"):
			_twist.call("set_prism_pull", false, Vector3.ZERO, 0.0, 0.0)

	func on_shell_shattered() -> void:
		if _resolved:
			return
		_resolved = true
		if is_instance_valid(_twist) and _twist.has_method("set_prism_pull"):
			_twist.call("set_prism_pull", false, Vector3.ZERO, 0.0, 0.0)
		Sfx.play("monolith_shatter", _center)
		Frost.spawn_ice_debris(self, _center + Vector3.UP * 1.8, 22, 1.0, 4.2, 9.5, 0.65)
		if not _visual_only and is_instance_valid(_caster) and _caster.get("alive") == true:
			var bonus_dmg := maxf(95.0, float(_caster.get("max_health")) * 0.10)
			if _caster.has_method("take_damage"):
				_caster.call("take_damage", bonus_dmg, 1, true)
			if _caster.get("alive") == true and _caster.has_method("stagger"):
				_caster.call("stagger", 2.4)
		queue_free()

	func _physics_process(delta: float) -> void:
		if _resolved:
			return
		_age += delta
		if _age >= CHARGE_SEC:
			_detonate_whiteout()
			return
		var u := clampf(_age / CHARGE_SEC, 0.0, 1.0)
		if is_instance_valid(shell_body) and is_instance_valid(shell_body._shell_mi):
			shell_body._shell_mi.rotate_y(delta * (3.0 + 7.0 * u))
			shell_body._shell_mi.rotate_x(delta * 2.2)
		if is_instance_valid(_light):
			_light.light_energy = lerpf(2.8, 9.0, u * u)

		# 6 rotating beams of refracted frost-light (disco ball)!
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var hub := _center + Vector3.UP * 1.45
		var base_ang := _age * ROT_SPEED
		var bw := 0.36 + 0.16 * u
		for b_i in BEAM_COUNT:
			var a := base_ang + TAU * float(b_i) / float(BEAM_COUNT)
			var dir := Vector3(cos(a), 0.0, sin(a))
			var perp := Vector3(-dir.z, 0.0, dir.x)
			var tip := hub + dir * BEAM_LEN
			for ax: Vector3 in [perp, Vector3.UP]:
				st.add_vertex(hub - ax * bw); st.add_vertex(hub + ax * bw); st.add_vertex(tip + ax * bw)
				st.add_vertex(hub - ax * bw); st.add_vertex(tip + ax * bw); st.add_vertex(tip - ax * bw)
		var bm := st.commit()
		bm.surface_set_material(0, _beam_mat)
		_beam_mi.mesh = bm

		if not _visual_only and is_instance_valid(_caster) and _caster.get("alive") == true:
			_beam_tick -= delta
			if _beam_tick <= 0.0:
				_beam_tick = 0.30
				for victim in _caster.call("_candidates"):
					if not _caster.call("_is_hostile", victim):
						continue
					var vp: Vector3 = victim.global_position
					if absf(vp.y - _floor_y) > 2.4:
						continue
					var v2 := Vector2(vp.x - _center.x, vp.z - _center.z)
					if v2.length() < 2.2 or v2.length() > BEAM_LEN:
						continue
					for b_i in BEAM_COUNT:
						var a := base_ang + TAU * float(b_i) / float(BEAM_COUNT)
						var dir2 := Vector2(cos(a), sin(a))
						if v2.dot(dir2) > 0.0 and absf(v2.x * (-dir2.y) + v2.y * dir2.x) <= 0.88:
							if not Fire.cover_clips(_caster, hub, vp + Vector3.UP * 0.9):
								_caster.attacked.emit(_caster, _damage * 0.55, victim)
								Frost.apply_cold(victim, 1, int(_caster.get("kind")), _caster)
							break

	func _detonate_whiteout() -> void:
		_resolved = true
		if is_instance_valid(_twist) and _twist.has_method("set_prism_pull"):
			_twist.call("set_prism_pull", false, Vector3.ZERO, 0.0, 0.0)
		Sfx.play("sovereign_prism_core", _center)
		Sfx.play("monolith_shatter", _center)
		if is_instance_valid(get_parent()):
			Frost.spawn_quake_ring(get_parent() as Node3D, _center, 1.5, 28.0, 2.6, 1.0, 0.0)
			Fx.impact(get_parent() as Node3D, _center + Vector3.UP * 1.4, ICE_WHITE, 7.0)
		if not _visual_only and is_instance_valid(_caster) and _caster.get("alive") == true:
			var blast_origin := _center + Vector3.UP * 1.4
			for victim in _caster.call("_candidates"):
				if not _caster.call("_is_hostile", victim):
					continue
				# Cover vs Greed: hiding behind ANY intact Frozen Monolith blocks the whiteout!
				if Fire.cover_clips(_caster, blast_origin, victim.global_position + Vector3.UP * 0.9):
					continue
				_caster.attacked.emit(_caster, _damage * 1.65, victim)
				Frost.apply_cold(victim, 3, int(_caster.get("kind")), _caster)
		queue_free()


static func spawn_spears(parent: Node3D, origin: Vector3, seed_val: int, basin_r: float = DEFAULT_BASIN_R,
		damage: float = 24.0, caster: Node = null, visual_only: bool = false, age: float = 0.0) -> Node3D:
	if not is_instance_valid(parent) or age >= 5.6:
		return null
	var n := IceLanceFiringSquad.new()
	n.name = "IceLanceFiringSquad"
	parent.add_child(n)
	n.configure(origin, seed_val, basin_r, damage, caster, visual_only, age)
	return n


static func spawn_pinball(parent: Node3D, origin: Vector3, seed_val: int, basin_r: float = DEFAULT_BASIN_R,
		damage: float = 24.0, caster: Node = null, visual_only: bool = false, age: float = 0.0) -> Node3D:
	if not is_instance_valid(parent) or age >= AvalanchePinball.LIFE:
		return null
	var n := AvalanchePinball.new()
	n.name = "AvalanchePinball"
	parent.add_child(n)
	n.configure(origin, seed_val, basin_r, damage, caster, visual_only, age)
	return n


static func spawn_black_ice(parent: Node3D, origin: Vector3, basin_r: float = DEFAULT_BASIN_R,
		damage: float = 24.0, caster: Node = null, twist_node: Node = null,
		visual_only: bool = false, age: float = 0.0) -> Node3D:
	if not is_instance_valid(parent) or age >= BlackIceRicochet.DURATION + 1.0:
		return null
	var n := BlackIceRicochet.new()
	n.name = "BlackIceRicochet"
	parent.add_child(n)
	n.configure(origin, basin_r, damage, caster, twist_node, visual_only, age)
	return n


static func spawn_chasm(parent: Node3D, center: Vector3, seed_val: int, damage: float = 24.0,
		caster: Node = null, visual_only: bool = false, age: float = 0.0) -> Node3D:
	if not is_instance_valid(parent) or age >= ChasmSplitter.TOTAL_LIFE:
		return null
	var n := ChasmSplitter.new()
	n.name = "ChasmSplitter"
	parent.add_child(n)
	n.configure(center, seed_val, damage, caster, visual_only, age)
	return n


static func spawn_prism(parent: Node3D, center: Vector3, shell_hp: float = 180.0, damage: float = 24.0,
		caster: Node = null, twist_node: Node = null, visual_only: bool = false, age: float = 0.0) -> Node3D:
	if not is_instance_valid(parent) or age >= PrismCoreDetonation.CHARGE_SEC:
		return null
	var n := PrismCoreDetonation.new()
	n.name = "PrismCoreDetonation"
	parent.add_child(n)
	n.configure(center, shell_hp, damage, caster, twist_node, visual_only, age)
	return n


static func mirror(parent: Node3D, event: Dictionary, age: float = 0.0) -> Node3D:
	if not is_instance_valid(parent):
		return null
	var spell := str(event.get("spell", ""))
	var at: Vector3 = event.get("at", Vector3.ZERO)
	var seed_val := int(event.get("seed", 2026))
	var basin_r := float(event.get("basin_r", DEFAULT_BASIN_R))
	match spell:
		AWAKEN:
			return spawn_awaken_burst(parent, at, age)
		SPEARS:
			return spawn_spears(parent, at, seed_val, basin_r, 0.0, null, true, age)
		PINBALL:
			return spawn_pinball(parent, at, seed_val, basin_r, 0.0, null, true, age)
		BLACK_ICE:
			return spawn_black_ice(parent, at, basin_r, 0.0, null, null, true, age)
		CHASM:
			return spawn_chasm(parent, at, seed_val, 0.0, null, true, age)
		PRISM:
			return spawn_prism(parent, at, 180.0, 0.0, null, null, true, age)
	return null
