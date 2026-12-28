extends RefCounted
## Companion 3D accents for hero F/G skills: volumetric impact domes, beveled
## shockwaves, incandescent flash stars, billowing animated smoke plumes, flying
## 3D ember/debris/bone/spark bursts, parabolic mortar trails, and pooled lights.
## Purely visual and strictly capped so Triple Skill volleys stay smooth.

const Stock = preload("res://scripts/vfx/mesh_vfx_materials.gd")
const Rules = preload("res://scripts/skills/skill_rules.gd")
const Forms = preload("res://scripts/skills/skill_tableaux.gd")
const EnergyShader = preload("res://scripts/skills/skill_energy.gdshader")
const NOISE_TEX = preload("res://assets/vfx/seamless_noise.png")
const RUNE_TEX = preload("res://assets/vfx/rune_ring.png")
const FLAME_TEX = preload("res://assets/vfx/flame_8x1.png")
const SMOKE_TEX = preload("res://assets/vfx/smoke_8x1.png")
const SPARK_TEX = preload("res://assets/vfx/spark_4x4.png")
const MAX_ACCENTS := 28
const MAX_LIGHTS := 6

class Budget:
	static var accents := 0
	static var lights := 0
static var _dome_mesh: ArrayMesh
static var _dome_mist_mesh: ArrayMesh
static var _flame_mat: StandardMaterial3D
static var _grave_flame_mat: StandardMaterial3D
static var _smoke_mat: StandardMaterial3D
static var _grave_smoke_mat: StandardMaterial3D
static var _dust_smoke_mat: StandardMaterial3D
static var _shadow_smoke_mat: StandardMaterial3D
static var _ember_mat: StandardMaterial3D
static var _spark_mat: StandardMaterial3D
static var _rock_mat: StandardMaterial3D
static var _bone_mat: StandardMaterial3D
static var _sky_mat: StandardMaterial3D
static var _violet_mat: StandardMaterial3D
static var _stamina_mat: StandardMaterial3D
static var _crimson_mat: StandardMaterial3D
static var _silver_mat: StandardMaterial3D
static var _smoke_quad: QuadMesh
static var _rock_mesh: BoxMesh
static var _shard_mesh: ArrayMesh


class PulseDome extends Node3D:
	var age := 0.0
	var life := 0.65
	var dome: MeshInstance3D
	var wave: MeshInstance3D
	var flash: MeshInstance3D
	var radius := 1.0
	var light: OmniLight3D
	var light_peak := 2.6
	var is_accent := true

	func _process(delta: float) -> void:
		age += delta
		if age >= life:
			queue_free()
			return
		var t := clampf(age / life, 0.0, 1.0)
		var ease_out := 1.0 - pow(1.0 - t, 3.0)
		if dome != null:
			var ease_s := lerpf(0.32, 1.16, ease_out)
			dome.scale = Vector3(radius * 0.84 * ease_s, radius * 0.78 * ease_s, radius * 0.84 * ease_s)
			dome.position.y = radius * 0.12 * ease_out
			dome.rotation.y += delta * 0.85
			(dome.material_override as ShaderMaterial).set_shader_parameter(&"fade_mul", 1.0 - smoothstep(0.22, 1.0, t))
		if wave != null:
			var r := lerpf(0.18, radius * 1.12, ease_out)
			wave.scale = Vector3(r, 0.24 + 0.16 * (1.0 - t), r)
			(wave.material_override as ShaderMaterial).set_shader_parameter(&"dissolve_progress", clampf((t - 0.22) / 0.78, 0.0, 1.0))
		if flash != null:
			if age >= 0.12:
				flash.queue_free()
				flash = null
			else:
				var ft := age / 0.12
				flash.scale = Vector3.ONE * lerpf(radius * 0.68, radius * 0.14, ft)
				(flash.material_override as ShaderMaterial).set_shader_parameter(&"dissolve_progress", ft * ft)
		if light != null:
			light.light_energy = light_peak * pow(1.0 - t, 2.0)

	func _exit_tree() -> void:
		if is_accent:
			Budget.accents = maxi(0, Budget.accents - 1)
		if light != null:
			Budget.lights = maxi(0, Budget.lights - 1)
			light = null


class Follower extends Node3D:
	var age := 0.0
	var life := 1.0
	var start_pos := Vector3.ZERO
	var end_pos := Vector3.ZERO
	var lift := 0.0
	var light: OmniLight3D
	var light_base := 1.8
	var flicker := true
	var particles: Array[CPUParticles3D] = []

	func _process(delta: float) -> void:
		age += delta
		var t := clampf(age / life, 0.0, 1.0)
		var pos := start_pos.lerp(end_pos, t)
		if lift > 0.0:
			pos.y += 4.0 * t * (1.0 - t) * lift
		global_position = pos
		if light != null:
			var env := 1.0 - smoothstep(0.75, 1.0, t)
			var f := 1.0 + (0.14 * sin(age * 21.0) if flicker else 0.0)
			light.light_energy = light_base * f * env
		if age >= life:
			for p in particles:
				if is_instance_valid(p):
					p.emitting = false
			if age >= life + 1.15:
				queue_free()

	func _exit_tree() -> void:
		Budget.accents = maxi(0, Budget.accents - 1)
		if light != null:
			Budget.lights = maxi(0, Budget.lights - 1)
			light = null


class EmitterHolder extends Node3D:
	var age := 0.0
	var life := 1.4
	var stop_at := 0.0
	var particles: Array[CPUParticles3D] = []
	var light: OmniLight3D
	var light_base := 1.6

	func _process(delta: float) -> void:
		age += delta
		if stop_at > 0.0 and age >= stop_at:
			stop_at = 0.0
			for p in particles:
				if is_instance_valid(p):
					p.emitting = false
		if light != null:
			var t := clampf(age / maxf(0.01, life - 0.8), 0.0, 1.0)
			light.light_energy = light_base * (1.0 + 0.14 * sin(age * 18.0)) * (1.0 - smoothstep(0.72, 1.0, t))
		if age >= life:
			queue_free()

	func _exit_tree() -> void:
		Budget.accents = maxi(0, Budget.accents - 1)
		if light != null:
			Budget.lights = maxi(0, Budget.lights - 1)
			light = null


static func _build_smooth_dome(style_g: float) -> ArrayMesh:
	# Multi-lobe organic billowing fireball cloud cluster (BLOB mode = 28) — zero smooth sphere outline!
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lobes := [
		[Vector3(0.0, 0.36, 0.0), Vector3(0.56, 0.54, 0.56), 0.7],
		[Vector3(0.46, 0.25, 0.14), Vector3(0.42, 0.36, 0.40), 1.9],
		[Vector3(-0.44, 0.28, 0.22), Vector3(0.40, 0.38, 0.42), 3.1],
		[Vector3(0.14, 0.26, -0.46), Vector3(0.44, 0.35, 0.39), 4.4],
		[Vector3(-0.34, 0.24, -0.36), Vector3(0.38, 0.34, 0.38), 5.8],
		[Vector3(0.28, 0.22, 0.42), Vector3(0.37, 0.32, 0.39), 7.2],
		[Vector3(-0.10, 0.20, 0.46), Vector3(0.34, 0.30, 0.35), 8.5],
		[Vector3(0.20, 0.66, -0.14), Vector3(0.38, 0.40, 0.36), 9.9],
		[Vector3(-0.22, 0.62, 0.16), Vector3(0.35, 0.38, 0.34), 11.3],
		[Vector3(0.02, 0.84, 0.04), Vector3(0.32, 0.35, 0.32), 12.7],
		[Vector3(-0.42, 0.48, -0.06), Vector3(0.31, 0.33, 0.30), 14.1],
	]
	var rings := 10
	var segs := 16
	for lobe_def: Array in lobes:
		var c: Vector3 = lobe_def[0]
		var r: Vector3 = lobe_def[1]
		var sd: float = lobe_def[2]
		var grid: Array = []
		for ri in rings + 1:
			var v := float(ri) / float(rings)
			var lat := (v - 0.5) * PI
			var cl := cos(lat)
			var sl := sin(lat)
			var row: Array = []
			for si in segs + 1:
				var u := float(si) / float(segs)
				var lon := u * TAU
				var d := Vector3(cl * cos(lon), sl, cl * sin(lon))
				var lump := 1.0 + 0.15 * sin(d.x * 3.8 + sd) * cos(d.y * 3.4 - sd * 0.7) \
					+ 0.10 * sin(d.z * 4.5 + d.y * 2.9 + sd * 1.3)
				var pos := c + Vector3(d.x * r.x, d.y * r.y, d.z * r.z) * lump
				pos.y = maxf(-0.04, pos.y)
				var n := Vector3(d.x / maxf(0.1, r.x), d.y / maxf(0.1, r.y), d.z / maxf(0.1, r.z)).normalized()
				row.append([pos, n, Vector2(v, u * 2.0 - 1.0)])
			grid.append(row)
		for ri in rings:
			for si in segs:
				var a: Array = grid[ri][si]
				var b: Array = grid[ri][si + 1]
				var cc: Array = grid[ri + 1][si + 1]
				var dd: Array = grid[ri + 1][si]
				for vert: Array in [a, b, cc, a, cc, dd]:
					st.set_normal(vert[1])
					st.set_uv(vert[2])
					st.set_uv2(Vector2(28.0, sd))
					st.set_color(Color(0.95, style_g, 0.0, 0.92))
					st.add_vertex(vert[0])
	return st.commit()


static func _dome_material(col: Color, shadow_col: Color, is_fire: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = EnergyShader
	m.set_shader_parameter(&"tint", Color("ff6a18") if is_fire else col)
	m.set_shader_parameter(&"shadow_ink", Color("7a0d0f") if is_fire else shadow_col)
	m.set_shader_parameter(&"noise_tex", NOISE_TEX)
	m.set_shader_parameter(&"rune_tex", RUNE_TEX)
	return m


static func _ensure_assets() -> void:
	if _smoke_quad != null:
		return
	_dome_mesh = _build_smooth_dome(0.0)
	_dome_mist_mesh = _build_smooth_dome(1.0)
	_smoke_quad = QuadMesh.new()
	_smoke_quad.size = Vector2(1.0, 1.0)
	_rock_mesh = BoxMesh.new()
	_rock_mesh.size = Vector3(0.18, 0.13, 0.15)
	_shard_mesh = Stock.mesh("sharp_splinter")

	_flame_mat = _make_flame_mat(Color(1.0, 0.56, 0.12, 0.68))
	_grave_flame_mat = _make_flame_mat(Color(0.58, 0.20, 0.92, 0.42))
	_smoke_mat = _make_smoke_mat(Color(0.24, 0.19, 0.17, 0.72))
	_grave_smoke_mat = _make_smoke_mat(Color(0.32, 0.16, 0.52, 0.62))
	_dust_smoke_mat = _make_smoke_mat(Color(0.54, 0.44, 0.34, 0.58))
	_shadow_smoke_mat = _make_smoke_mat(Color(0.14, 0.08, 0.24, 0.84))

	_ember_mat = _make_glow_mat(Color(1.0, 0.66, 0.24), Color(1.0, 0.48, 0.12), 2.4)
	_spark_mat = _make_glow_mat(Color(1.0, 0.94, 0.78), Color(1.0, 0.82, 0.52), 2.6)
	_sky_mat = _make_glow_mat(Color(0.68, 0.88, 1.0), Color(0.45, 0.78, 1.0), 2.4)
	_violet_mat = _make_glow_mat(Color(0.82, 0.62, 1.0), Color(0.68, 0.42, 1.0), 2.2)
	_stamina_mat = _make_glow_mat(Color(0.36, 0.98, 0.72), Color(0.18, 0.88, 0.56), 2.4)
	_crimson_mat = _make_glow_mat(Color(1.0, 0.34, 0.56), Color(0.92, 0.16, 0.44), 2.4)
	_silver_mat = _make_glow_mat(Color(0.92, 0.96, 1.0), Color(0.82, 0.90, 1.0), 2.2)

	_rock_mat = StandardMaterial3D.new()
	_rock_mat.albedo_color = Color(0.22, 0.16, 0.13)
	_rock_mat.roughness = 0.92

	_bone_mat = StandardMaterial3D.new()
	_bone_mat.albedo_color = Color(0.82, 0.78, 0.74)
	_bone_mat.emission_enabled = true
	_bone_mat.emission = Color(0.45, 0.28, 0.72)
	_bone_mat.emission_energy_multiplier = 0.65
	_bone_mat.roughness = 0.58


static func _make_flame_mat(tint: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.particles_anim_h_frames = 8
	m.particles_anim_v_frames = 1
	m.particles_anim_loop = false
	m.vertex_color_use_as_albedo = true
	# Soft cloud atlas tinted additive eliminates hard flat quad edges while glowing organically!
	m.albedo_texture = SMOKE_TEX
	m.albedo_color = tint
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.disable_receive_shadows = true
	return m


static func _make_smoke_mat(tint: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.particles_anim_h_frames = 8
	m.particles_anim_v_frames = 1
	m.particles_anim_loop = false
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = SMOKE_TEX
	m.albedo_color = tint
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.disable_receive_shadows = true
	return m


static func _make_glow_mat(albedo: Color, emit: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.albedo_color = albedo
	m.emission_enabled = true
	m.emission = emit
	m.emission_energy_multiplier = energy
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.disable_receive_shadows = true
	return m


static func _add_light(parent: Node3D, col: Color, energy: float, reach: float, offset := Vector3.UP * 0.85) -> OmniLight3D:
	if Budget.lights >= MAX_LIGHTS:
		return null
	var lamp := OmniLight3D.new()
	lamp.light_color = col
	lamp.light_energy = energy
	lamp.omni_range = reach
	lamp.shadow_enabled = false
	lamp.position = offset
	parent.add_child(lamp)
	Budget.lights += 1
	return lamp


static func _smoke_ramp(fade_in := 0.14) -> Gradient:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0.0))
	g.set_color(1, Color(0.5, 0.5, 0.5, 0.0))
	g.add_point(fade_in, Color(1, 1, 1, 0.92))
	g.add_point(0.55, Color(0.82, 0.82, 0.82, 0.58))
	return g


static func _billow_curve(start_s: float, end_s: float) -> Curve:
	var c := Curve.new()
	c.max_value = maxf(start_s, end_s) + 0.1
	c.add_point(Vector2(0.0, start_s))
	c.add_point(Vector2(0.45, lerpf(start_s, end_s, 0.65)))
	c.add_point(Vector2(1.0, end_s))
	return c


static func _flame_ramp() -> Gradient:
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.98, 0.85, 0.0))
	g.set_color(1, Color(0.28, 0.06, 0.03, 0.0))
	g.add_point(0.08, Color(1.0, 0.96, 0.82, 0.98))
	g.add_point(0.45, Color(1.0, 0.72, 0.34, 0.88))
	g.add_point(0.78, Color(0.75, 0.20, 0.06, 0.44))
	return g


static func _spawn_flame(parent: Node3D, mat: Material, amount: int, life: float, radius: float,
		rise_min: float, rise_max: float, s0: float, s1: float, spread := 66.0) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.mesh = _smoke_quad
	p.material_override = mat
	p.amount = amount
	p.lifetime = life
	p.lifetime_randomness = 0.28
	p.one_shot = true
	p.explosiveness = 0.94
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = radius
	p.direction = Vector3.UP
	p.spread = spread
	p.initial_velocity_min = rise_min
	p.initial_velocity_max = rise_max
	p.gravity = Vector3(0.0, 1.35, 0.0)
	p.damping_min = 1.4
	p.damping_max = 2.4
	p.scale_amount_curve = _billow_curve(s0, s1)
	p.color_ramp = _flame_ramp()
	p.anim_speed_min = 0.9
	p.anim_speed_max = 1.25
	p.angle_min = -180.0
	p.angle_max = 180.0
	p.position = Vector3.UP * (radius * 0.68)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	p.emitting = true
	return p


static func _spawn_smoke(parent: Node3D, mat: Material, amount: int, life: float, radius: float,
		rise_min: float, rise_max: float, s0: float, s1: float, one_shot: bool,
		spread := 42.0, local := false, preprocess := 0.0, box := Vector3.ZERO) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.mesh = _smoke_quad
	p.material_override = mat
	p.amount = amount
	p.lifetime = life
	p.lifetime_randomness = 0.25
	p.one_shot = one_shot
	p.explosiveness = 0.92 if one_shot else 0.0
	p.local_coords = local
	p.preprocess = preprocess
	if not box.is_zero_approx():
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		p.emission_box_extents = box
	elif radius > 0.0:
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		p.emission_sphere_radius = radius
	p.direction = Vector3.UP
	p.spread = spread
	p.initial_velocity_min = rise_min
	p.initial_velocity_max = rise_max
	p.gravity = Vector3(0.0, 0.55, 0.0)
	p.damping_min = 0.4
	p.damping_max = 1.1
	p.scale_amount_curve = _billow_curve(s0, s1)
	p.color_ramp = _smoke_ramp()
	p.anim_speed_min = 0.85
	p.anim_speed_max = 1.15
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	p.emitting = true
	return p


static func _spawn_mesh_burst(parent: Node3D, mesh: Mesh, mat: Material, amount: int, life: float,
		speed_min: float, speed_max: float, scale_min: float, scale_max: float,
		gravity: Vector3, one_shot: bool, radius := 0.25, spread := 72.0,
		local := false, preprocess := 0.0, box := Vector3.ZERO) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.mesh = mesh
	p.material_override = mat
	p.amount = amount
	p.lifetime = life
	p.lifetime_randomness = 0.28
	p.one_shot = one_shot
	p.explosiveness = 0.95 if one_shot else 0.0
	p.local_coords = local
	p.preprocess = preprocess
	if not box.is_zero_approx():
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		p.emission_box_extents = box
	elif radius > 0.0:
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		p.emission_sphere_radius = radius
	p.direction = Vector3.UP
	p.spread = spread
	p.initial_velocity_min = speed_min
	p.initial_velocity_max = speed_max
	p.gravity = gravity
	p.scale_amount_min = scale_min
	p.scale_amount_max = scale_max
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1.0))
	g.set_color(1, Color(1, 1, 1, 0.0))
	p.color_ramp = g
	p.angular_velocity_min = -260.0
	p.angular_velocity_max = 260.0
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	p.emitting = true
	return p


## Main dispatcher called by skill_fx.gd after scheduling MultiMesh geometry.
static func spawn(parent: Node3D, id: String, kind: String, at: Vector3, to: Vector3,
		size: float, seconds: float, lift := 0.0) -> void:
	if Budget.accents >= MAX_ACCENTS:
		return
	_ensure_assets()
	match kind:
		"impact":
			_impact(parent, id, at, to, size)
		"mortar":
			_mortar_trail(parent, at, to, size, seconds, lift)
		"bolt":
			if id in ["big_arrow", "meteor"]:
				_bolt_trail(parent, id, at, to, size, seconds)
		"beam":
			if id == "soul_harvest":
				_siphon_stream(parent, at, to, seconds)
		"wall":
			_wall_plume(parent, at, to, size, seconds)
		"storm":
			match id:
				"fire_tornado": _tornado_plume(parent, at, to, size, seconds)
				"pyromancer": _patch_plume(parent, at, size, seconds)
				"bone_prison": _prison_mist(parent, at, size, seconds)
				"phoenix": _phoenix_sparks(parent, at, size, seconds)
				"fly": _fly_motes(parent, at, size, seconds)
				"arrow_rain": _rain_dust(parent, at, size, seconds)
		"ring":
			match id:
				"fan_of_knives": _fan_knives_burst(parent, at, size, seconds)
				"fire_nova": _nova_sparks(parent, at, size, seconds)
				"earthquake": _quake_dust(parent, at, size, seconds)
				"ambush": _ambush_cloak(parent, at, size, seconds)
				"avatar": _avatar_pillar(parent, at, size, seconds)
				"corpse_explosion": _corpse_ring_mist(parent, at, size, seconds)
		"line":
			if id == "earthsplitter":
				_fissure_debris(parent, at, to, size, seconds)
		"slash":
			if id in ["blade_dance", "bladestorm"]:
				_slash_sparks(parent, at, to, size)


static func _impact(parent: Node3D, id: String, at: Vector3, _normal: Vector3, size: float) -> void:
	var flame := id in ["meteor", "pyromancer", "phoenix", "fire_nova", "flame_wall", "fire_tornado"]
	var grave := id in ["corpse_explosion", "raise_dead", "soul_harvest", "bone_prison"]
	var stone := id in ["earthsplitter", "earthquake"]
	if id == "ambush":
		# Crisp violet-white flash star + sharp spark spray on backstab!
		var root := PulseDome.new()
		root.life = 0.34
		root.radius = size
		root.position = at
		root.top_level = true
		parent.add_child(root)
		Budget.accents += 1
		var fmat := Stock.material(Color("b66aff"))
		fmat.set_shader_parameter(&"hot_color", Color("efe2ff"))
		fmat.set_shader_parameter(&"edge_color", Color("2b0d52"))
		fmat.set_shader_parameter(&"hot_hdr", 2.0)
		fmat.set_shader_parameter(&"displacement", 0.0)
		root.flash = Stock.node(root, "flash_star", fmat, "AmbushFlash")
		root.light = _add_light(root, Color("b66aff"), 2.4, 4.5, Vector3.ZERO)
		root.light_peak = 2.4
		_spawn_mesh_burst(root, Stock.mesh("elongated_streak"), _violet_mat, 14, 0.32, 3.5, 7.5, 0.16, 0.32, Vector3.DOWN * 3.0, true, 0.15, 78.0)
		return
	if not (flame or grave or stone):
		return
	var col := Rules.color(id)
	var root := PulseDome.new()
	root.life = 0.72 if flame or grave else 0.55
	root.radius = clampf(size, 0.8, 5.5)
	root.position = at
	root.top_level = true
	parent.add_child(root)
	Budget.accents += 1
	# Smooth procedural rounded volumetric fireball/soul-blast dome (ZERO flat origami holes!).
	root.dome = MeshInstance3D.new()
	root.dome.mesh = _dome_mesh if flame else _dome_mist_mesh
	var dmat := _dome_material(col, Forms.shadow(id), flame)
	root.dome.material_override = dmat
	root.dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.dome.scale = Vector3(root.radius * 0.28, root.radius * 0.22, root.radius * 0.28)
	root.add_child(root.dome)
	var wmat := Stock.material(Color("ff6a18") if flame else col, Stock.RING)
	wmat.set_shader_parameter(&"inner_radius", 0.74)
	wmat.set_shader_parameter(&"hot_color", Color("ffd07a") if flame else col.lerp(Color.WHITE, 0.45))
	wmat.set_shader_parameter(&"hot_hdr", 1.35)
	wmat.set_shader_parameter(&"mid_hdr", 0.88)
	root.wave = Stock.ring_node(root, wmat, "Wave")
	root.wave.position.y = 0.05
	var fmat := Stock.material(Color("ff9d2e") if flame else col)
	fmat.set_shader_parameter(&"hot_color", Color("ffe8a6") if flame else col.lerp(Color.WHITE, 0.50))
	fmat.set_shader_parameter(&"edge_color", Forms.shadow(id))
	fmat.set_shader_parameter(&"hot_hdr", 1.65)
	fmat.set_shader_parameter(&"mid_hdr", 0.95)
	fmat.set_shader_parameter(&"displacement", 0.0)
	root.flash = Stock.node(root, "flash_star", fmat, "Flash")
	root.flash.position.y = 0.35
	root.light = _add_light(root, Color("ff7a28") if flame else col, 2.8 if flame else 2.0, minf(root.radius * 2.4 + 3.0, 12.0), Vector3.UP * 0.8)
	root.light_peak = 2.8 if flame else 2.0

	if flame:
		_spawn_flame(root, _flame_mat, 22, 0.72, root.radius * 0.44, 1.8, 5.2, root.radius * 0.56, root.radius * 1.48, 72.0)
		_spawn_smoke(root, _smoke_mat, 22, 1.25, root.radius * 0.48, 2.0, 4.8, root.radius * 0.65, root.radius * 1.65, true, 56.0)
		_spawn_mesh_burst(root, Stock.mesh("diamond_ember"), _ember_mat, 22, 0.90, 3.2, 8.8, 0.14, 0.30, Vector3.DOWN * 5.0, true, root.radius * 0.25, 72.0)
		_spawn_mesh_burst(root, _shard_mesh, _rock_mat, 14, 0.95, 3.8, 7.6, 0.32, 0.64, Vector3.DOWN * 13.0, true, root.radius * 0.22, 62.0)
	elif grave:
		_spawn_flame(root, _grave_flame_mat, 16, 0.64, root.radius * 0.40, 1.4, 4.2, root.radius * 0.48, root.radius * 1.28, 70.0)
		_spawn_smoke(root, _grave_smoke_mat, 20, 1.05, root.radius * 0.44, 1.6, 3.8, root.radius * 0.55, root.radius * 1.45, true, 60.0)
		_spawn_mesh_burst(root, _shard_mesh, _bone_mat, 16, 0.82, 3.5, 8.2, 0.24, 0.48, Vector3.DOWN * 10.0, true, root.radius * 0.20, 74.0)
		_spawn_mesh_burst(root, Stock.mesh("diamond_ember"), _violet_mat, 18, 0.80, 2.2, 6.2, 0.12, 0.24, Vector3.UP * 1.2, true, root.radius * 0.25, 70.0)
	else:
		_spawn_smoke(root, _dust_smoke_mat, 14, 0.95, root.radius * 0.50, 1.4, 3.2, root.radius * 0.55, root.radius * 1.38, true, 66.0)
		_spawn_mesh_burst(root, _shard_mesh, _rock_mat, 14, 0.80, 3.2, 6.8, 0.28, 0.56, Vector3.DOWN * 14.0, true, root.radius * 0.3, 60.0)


static func _mortar_trail(parent: Node3D, at: Vector3, to: Vector3, size: float, seconds: float, lift: float) -> void:
	var f := Follower.new()
	f.start_pos = at
	f.end_pos = to
	f.lift = lift
	f.life = seconds
	f.position = at
	f.top_level = true
	parent.add_child(f)
	Budget.accents += 1
	f.light = _add_light(f, Color("ff8c3a"), 2.4, 7.5, Vector3.ZERO)
	f.light_base = 2.4
	f.particles.append(_spawn_smoke(f, _smoke_mat, 16, 0.85, size * 0.42, 0.3, 1.2, size * 1.4, size * 3.1, false, 35.0))
	f.particles.append(_spawn_mesh_burst(f, Stock.mesh("diamond_ember"), _ember_mat, 16, 0.55, 0.8, 2.6, 0.11, 0.22, Vector3.DOWN * 5.5, false, size * 0.35, 80.0))


static func _siphon_stream(parent: Node3D, at: Vector3, to: Vector3, seconds: float) -> void:
	var f := Follower.new()
	f.start_pos = at
	f.end_pos = to
	f.lift = minf(0.55, at.distance_to(to) * 0.10)
	f.life = maxf(0.14, seconds * 0.85)
	f.position = at
	f.top_level = true
	parent.add_child(f)
	Budget.accents += 1
	# Dual flowing orbs returning from victim -> caster: crimson-violet life + emerald-teal stamina.
	f.particles.append(_spawn_mesh_burst(f, Stock.mesh("diamond_ember"), _crimson_mat, 6, 0.24, 0.35, 1.1, 0.10, 0.20, Vector3.ZERO, false, 0.14, 55.0))
	f.particles.append(_spawn_mesh_burst(f, Stock.mesh("diamond_ember"), _stamina_mat, 6, 0.24, 0.35, 1.1, 0.09, 0.18, Vector3.ZERO, false, 0.14, 55.0))


static func _bolt_trail(parent: Node3D, id: String, at: Vector3, to: Vector3, size: float, seconds: float) -> void:
	var f := Follower.new()
	f.start_pos = at
	f.end_pos = to
	f.life = seconds
	f.position = at
	f.top_level = true
	parent.add_child(f)
	Budget.accents += 1
	var is_meteor := id == "meteor"
	f.light = _add_light(f, Color("ff7c2e") if is_meteor else Rules.SKY, 2.8 if is_meteor else 1.8, 9.0 if is_meteor else 6.0, Vector3.ZERO)
	f.light_base = 2.8 if is_meteor else 1.8
	if is_meteor:
		f.particles.append(_spawn_smoke(f, _smoke_mat, 16, 0.78, size * 0.55, 0.4, 1.4, size * 1.5, size * 3.6, false, 30.0))
		f.particles.append(_spawn_mesh_burst(f, Stock.mesh("diamond_ember"), _ember_mat, 18, 0.48, 1.2, 3.6, 0.12, 0.26, Vector3.DOWN * 2.0, false, size * 0.45, 70.0))
	else:
		f.particles.append(_spawn_mesh_burst(f, Stock.mesh("diamond_ember"), _sky_mat, 14, 0.42, 0.4, 1.6, 0.09, 0.18, Vector3.ZERO, false, size * 0.4, 65.0))


static func _wall_plume(parent: Node3D, at: Vector3, to: Vector3, _height: float, seconds: float) -> void:
	var mid := at.lerp(to, 0.5)
	var axis := to - at
	var span := axis.length()
	var h := EmitterHolder.new()
	h.stop_at = seconds
	h.life = seconds + 1.2
	h.top_level = true
	parent.add_child(h)
	h.global_transform = Transform3D(Basis.looking_at(axis.normalized() if span > 0.01 else Vector3.FORWARD, Vector3.UP), mid + Vector3.UP * 0.85)
	Budget.accents += 1
	var half_len := maxf(0.5, span * 0.48)
	h.particles.append(_spawn_smoke(h, _smoke_mat, 18, 1.2, 0.0, 1.1, 2.5, 0.9, 2.1, false, 18.0, false, 0.35, Vector3(0.32, 0.4, half_len)))
	h.particles.append(_spawn_mesh_burst(h, Stock.mesh("diamond_ember"), _ember_mat, 22, 0.95, 1.4, 3.4, 0.09, 0.18, Vector3.UP * 1.4, false, 0.0, 22.0, false, 0.3, Vector3(0.32, 0.45, half_len)))
	h.light = _add_light(h, Color("ff7a28"), 2.1, span * 0.72 + 4.0, Vector3.UP * 0.4)
	h.light_base = 2.1


static func _tornado_plume(parent: Node3D, at: Vector3, to: Vector3, radius: float, seconds: float) -> void:
	var f := Follower.new()
	f.start_pos = at
	f.end_pos = to
	f.life = seconds
	f.position = at
	f.top_level = true
	parent.add_child(f)
	Budget.accents += 1
	f.light = _add_light(f, Color("ff8030"), 2.4, radius * 2.8 + 3.0, Vector3.UP * 1.8)
	f.light_base = 2.4
	var smoke := _spawn_smoke(f, _smoke_mat, 18, 1.15, radius * 0.55, 2.2, 4.4, 1.1, 2.9, false, 32.0, false, 0.4)
	smoke.position = Vector3.UP * 3.1
	f.particles.append(smoke)
	var embers := _spawn_mesh_burst(f, Stock.mesh("diamond_ember"), _ember_mat, 22, 0.9, 2.4, 5.2, 0.10, 0.22, Vector3.UP * 1.8, false, radius * 0.48, 35.0, false, 0.3)
	embers.position = Vector3.UP * 0.6
	f.particles.append(embers)


static func _patch_plume(parent: Node3D, at: Vector3, radius: float, seconds: float) -> void:
	var h := EmitterHolder.new()
	h.stop_at = seconds
	h.life = seconds + 1.05
	h.top_level = true
	parent.add_child(h)
	h.position = at + Vector3.UP * 0.25
	Budget.accents += 1
	h.particles.append(_spawn_smoke(h, _smoke_mat, 14, 1.15, radius * 0.62, 0.9, 2.2, 0.9, 2.2, false, 24.0, false, 0.3))
	h.particles.append(_spawn_mesh_burst(h, Stock.mesh("diamond_ember"), _ember_mat, 18, 0.95, 1.1, 2.9, 0.09, 0.19, Vector3.UP * 1.2, false, radius * 0.65, 24.0, false, 0.3))
	h.light = _add_light(h, Color("ff7828"), 1.65, radius * 1.8 + 2.5, Vector3.UP * 0.85)
	h.light_base = 1.65


static func _prison_mist(parent: Node3D, at: Vector3, radius: float, seconds: float) -> void:
	var h := EmitterHolder.new()
	h.stop_at = seconds
	h.life = seconds + 0.95
	h.top_level = true
	parent.add_child(h)
	h.position = at + Vector3.UP * 0.3
	Budget.accents += 1
	h.particles.append(_spawn_smoke(h, _grave_smoke_mat, 14, 1.05, radius * 0.72, 0.6, 1.7, 0.85, 2.0, false, 30.0, false, 0.25))
	h.particles.append(_spawn_mesh_burst(h, Stock.mesh("diamond_ember"), _violet_mat, 14, 0.9, 0.7, 2.1, 0.08, 0.17, Vector3.UP * 0.9, false, radius * 0.78, 25.0, false, 0.25))
	h.light = _add_light(h, Color("a66eff"), 1.5, radius * 2.0 + 2.2, Vector3.UP * 1.0)
	h.light_base = 1.5


static func _phoenix_sparks(parent: Node3D, at: Vector3, radius: float, _seconds: float) -> void:
	var h := EmitterHolder.new()
	h.life = 0.75
	h.top_level = true
	parent.add_child(h)
	h.position = at + Vector3.UP * 0.35
	Budget.accents += 1
	_spawn_mesh_burst(h, Stock.mesh("diamond_ember"), _ember_mat, 12, 0.52, 0.6, 2.5, 0.10, 0.20, Vector3.DOWN * 3.5, true, radius * 0.6, 65.0)
	h.light = _add_light(h, Color("ff8e3a"), 1.6, radius * 2.0, Vector3.UP * 1.2)
	h.light_base = 1.6


static func _fly_motes(parent: Node3D, at: Vector3, size: float, seconds: float) -> void:
	var h := EmitterHolder.new()
	h.life = seconds + 0.65
	h.top_level = true
	parent.add_child(h)
	h.position = at + Vector3.UP * 0.45
	Budget.accents += 1
	_spawn_mesh_burst(h, Stock.mesh("diamond_ember"), _sky_mat, 18, 0.75, 1.5, 3.8, 0.09, 0.19, Vector3.UP * 1.4, true, size * 0.55, 35.0)
	h.light = _add_light(h, Rules.SKY, 1.8, 5.2, Vector3.UP * 1.0)
	h.light_base = 1.8


static func _rain_dust(parent: Node3D, at: Vector3, radius: float, seconds: float) -> void:
	var h := EmitterHolder.new()
	h.stop_at = seconds
	h.life = seconds + 0.75
	h.top_level = true
	parent.add_child(h)
	h.position = at + Vector3.UP * 0.2
	Budget.accents += 1
	h.particles.append(_spawn_smoke(h, _dust_smoke_mat, 12, 0.65, radius * 0.75, 0.6, 1.8, 0.55, 1.35, false, 45.0))
	h.particles.append(_spawn_mesh_burst(h, Stock.mesh("diamond_ember"), _sky_mat, 18, 0.45, 2.2, 5.2, 0.08, 0.16, Vector3.DOWN * 5.0, false, radius * 0.72, 65.0))


static func _fan_knives_burst(parent: Node3D, at: Vector3, radius: float, seconds: float) -> void:
	var h := EmitterHolder.new()
	h.life = seconds + 0.48
	h.top_level = true
	parent.add_child(h)
	h.position = at + Vector3.UP * 0.25
	Budget.accents += 1
	var sparks := _spawn_mesh_burst(h, Stock.mesh("elongated_streak"), _silver_mat, 24, 0.36, radius * 1.6, radius * 3.0, 0.14, 0.30, Vector3.DOWN * 2.2, true, 0.35, 86.0)
	sparks.direction = Vector3.UP
	_spawn_mesh_burst(h, Stock.mesh("diamond_ember"), _sky_mat, 18, 0.38, radius * 1.2, radius * 2.4, 0.10, 0.22, Vector3.ZERO, true, 0.45, 88.0)
	h.light = _add_light(h, Rules.STEEL, 2.2, radius * 1.8 + 2.5, Vector3.UP * 0.55)
	h.light_base = 2.2


static func _nova_sparks(parent: Node3D, at: Vector3, radius: float, seconds: float) -> void:
	var h := EmitterHolder.new()
	h.life = seconds + 0.65
	h.top_level = true
	parent.add_child(h)
	h.position = at + Vector3.UP * 0.35
	Budget.accents += 1
	_spawn_flame(h, _flame_mat, 18, 0.62, radius * 0.42, 1.5, 4.2, 0.72, 1.85, 82.0)
	_spawn_smoke(h, _smoke_mat, 12, 0.78, radius * 0.35, 1.0, 2.5, 0.7, 1.8, true, 78.0)
	_spawn_mesh_burst(h, Stock.mesh("diamond_ember"), _ember_mat, 22, 0.58, radius * 1.2, radius * 2.2, 0.12, 0.24, Vector3.DOWN * 2.5, true, 0.4, 82.0)
	h.light = _add_light(h, Color("ff7f2c"), 2.8, radius * 2.0 + 3.0, Vector3.UP * 0.9)
	h.light_base = 2.8


static func _quake_dust(parent: Node3D, at: Vector3, radius: float, seconds: float) -> void:
	var h := EmitterHolder.new()
	h.life = seconds + 0.6
	h.top_level = true
	parent.add_child(h)
	h.position = at + Vector3.UP * 0.25
	Budget.accents += 1
	_spawn_smoke(h, _dust_smoke_mat, 18, 0.95, radius * 0.52, 1.1, 2.9, 0.95, 2.35, true, 76.0)
	_spawn_mesh_burst(h, _shard_mesh, _rock_mat, 14, 0.78, 2.4, 5.8, 0.28, 0.58, Vector3.DOWN * 13.0, true, radius * 0.35, 68.0)


static func _ambush_cloak(parent: Node3D, at: Vector3, size: float, seconds: float) -> void:
	var h := EmitterHolder.new()
	h.life = seconds + 0.6
	h.top_level = true
	parent.add_child(h)
	h.position = at + Vector3.UP * 0.75
	Budget.accents += 1
	_spawn_smoke(h, _shadow_smoke_mat, 16, 0.82, size * 0.38, 0.5, 2.0, 0.95, 2.15, true, 68.0)
	_spawn_mesh_burst(h, Stock.mesh("diamond_ember"), _violet_mat, 14, 0.55, 0.8, 2.8, 0.08, 0.16, Vector3.UP * 0.8, true, size * 0.42, 65.0)
	h.light = _add_light(h, Color("9b52ff"), 1.6, 4.5, Vector3.ZERO)
	h.light_base = 1.6


static func _avatar_pillar(parent: Node3D, at: Vector3, size: float, seconds: float) -> void:
	var h := EmitterHolder.new()
	h.life = seconds + 0.7
	h.top_level = true
	parent.add_child(h)
	h.position = at + Vector3.UP * 0.3
	Budget.accents += 1
	_spawn_mesh_burst(h, Stock.mesh("diamond_ember"), _silver_mat, 22, 0.82, 1.8, 4.6, 0.08, 0.18, Vector3.UP * 1.4, true, size * 0.55, 26.0)
	h.light = _add_light(h, Color("d8ecff"), 2.4, 6.2, Vector3.UP * 1.4)
	h.light_base = 2.4


static func _corpse_ring_mist(parent: Node3D, at: Vector3, radius: float, seconds: float) -> void:
	var h := EmitterHolder.new()
	h.life = seconds + 0.55
	h.top_level = true
	parent.add_child(h)
	h.position = at + Vector3.UP * 0.35
	Budget.accents += 1
	_spawn_smoke(h, _grave_smoke_mat, 10, 0.72, radius * 0.35, 1.2, 2.8, 0.75, 1.8, true, 70.0)


static func _fissure_debris(parent: Node3D, at: Vector3, to: Vector3, width: float, seconds: float) -> void:
	var mid := at.lerp(to, 0.5)
	var h := EmitterHolder.new()
	h.life = seconds + 0.65
	h.top_level = true
	parent.add_child(h)
	h.global_position = mid + Vector3.UP * 0.25
	Budget.accents += 1
	_spawn_smoke(h, _dust_smoke_mat, 10, 0.78, width * 0.55, 1.2, 2.8, 0.75, 1.65, true, 48.0)
	_spawn_mesh_burst(h, _shard_mesh, _rock_mat, 8, 0.65, 2.8, 5.8, 0.26, 0.52, Vector3.DOWN * 13.0, true, width * 0.4, 52.0)
	_spawn_mesh_burst(h, Stock.mesh("diamond_ember"), _ember_mat, 6, 0.48, 2.0, 4.8, 0.08, 0.16, Vector3.DOWN * 4.0, true, width * 0.35, 58.0)
	h.light = _add_light(h, Color("ff9a38"), 1.5, 4.8, Vector3.UP * 0.5)
	h.light_base = 1.5


static func _slash_sparks(parent: Node3D, at: Vector3, heading: Vector3, size: float) -> void:
	var h := EmitterHolder.new()
	h.life = 0.45
	h.top_level = true
	parent.add_child(h)
	h.position = at
	Budget.accents += 1
	var fwd := Vector3(heading.x, 0.0, heading.z).normalized()
	if fwd.is_zero_approx():
		fwd = Vector3.FORWARD
	var p := _spawn_mesh_burst(h, Stock.mesh("elongated_streak"), _spark_mat, 10, 0.30, 3.0, 6.2, 0.12, 0.26, Vector3.DOWN * 3.5, true, size * 0.3, 62.0)
	p.direction = fwd
