extends RefCounted
## Presentation only. The same absolute footprint goes to both players;
## neither a moving caster nor a delayed replay can drag it over the floor.
const Fx := preload("res://scripts/vfx/mesh_vfx.gd")
const Sfx := preload("res://scripts/audio/sfx.gd")
const PAINT := preload("res://scripts/world/shaders/magma_mark.gdshader")
const FLUX := "res://assets/world/sanctuary/magma.png"
const WAKE := "magma_wake"
const POOL := "magma_pool"
const SHOCKWAVE := "magma_shockwave"
const ERUPTION := "magma_eruption"
const IDS: Array[String] = [WAKE, POOL, SHOCKWAVE, ERUPTION]

static var _pillar_mesh: ArrayMesh
static var _meteor_mesh: SphereMesh
static var _ring_mat_base: StandardMaterial3D
static var _pillar_mat_base: StandardMaterial3D


static func draw(parent: Node3D, event: Dictionary, age := 0.0) -> Node3D:
	var spell := str(event.get("spell", ""))
	if spell == SHOCKWAVE:
		return _draw_shockwave(parent, event, age)
	if spell == ERUPTION:
		return _draw_eruption(parent, event, age)
	var lane: bool = spell == WAKE
	var life: float = float(event.get("life", 1.0))
	if not lane and age >= life: return null
	var radius: float = float(event.get("radius", 1.2))
	var reach: float = float(event.get("length", 0.0))
	var axis: Vector3 = event.get("forward", Vector3.FORWARD)
	var mark := MeshInstance3D.new()
	mark.name = "BrimstoneWake" if lane else "MagmaPool"
	mark.top_level = true
	var sheet := PlaneMesh.new()
	sheet.size = Vector2(radius * 2.0, reach if lane else radius * 2.0)
	mark.mesh = sheet
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ink := ShaderMaterial.new()
	ink.shader = PAINT
	ink.set_shader_parameter(&"flux", load(FLUX))
	ink.set_shader_parameter(&"length_m", reach)
	mark.material_override = ink
	parent.add_child(mark)
	mark.global_transform = Transform3D(Basis.looking_at(axis), event.at + axis * (reach * 0.5) + Vector3.UP * 0.042)
	var t := mark.create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	t.tween_method(func(value: float): ink.set_shader_parameter(&"progress", value), 0.0, 1.0, life)
	# A frozen ram keeps its warning until it really charges or is interrupted.
	if not lane: t.tween_callback(mark.queue_free)
	if age > 0.0: t.custom_step(age)
	if lane:
		if age < 0.35: Sfx.play("stone_lock", event.at)
	else:
		Fx.particles(mark, "diamond_ember", Color("ff7520"), {"amount": 12, "life": 0.64,
			"radius": radius * 0.78, "size": 0.11, "speed": 1.0, "gravity": Vector3.UP * 0.7, "one_shot": false})
	return mark


static func _pillar_geometry() -> ArrayMesh:
	if _pillar_mesh != null:
		return _pillar_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 7
	var base_r := 0.52
	var mid_r := 0.36
	var top_r := 0.12
	var h_mid := 0.48
	var h_top := 1.0
	var b_ring: Array[Vector3] = []
	var m_ring: Array[Vector3] = []
	var t_ring: Array[Vector3] = []
	for i in sides:
		var a := TAU * float(i) / float(sides)
		var jag := 1.0 + 0.22 * sin(float(i) * 2.7 + 0.4)
		b_ring.append(Vector3(cos(a) * base_r * jag, 0.0, sin(a) * base_r * jag))
		m_ring.append(Vector3(cos(a + 0.14) * mid_r * jag, h_mid, sin(a + 0.14) * mid_r * jag))
		t_ring.append(Vector3(cos(a + 0.26) * top_r * jag, h_top, sin(a + 0.26) * top_r * jag))
	var apex := Vector3(0.0, h_top + 0.18, 0.0)
	for i in sides:
		var ni := (i + 1) % sides
		_tri(st, b_ring[i], b_ring[ni], m_ring[ni])
		_tri(st, b_ring[i], m_ring[ni], m_ring[i])
		_tri(st, m_ring[i], m_ring[ni], t_ring[ni])
		_tri(st, m_ring[i], t_ring[ni], t_ring[i])
		_tri(st, t_ring[i], t_ring[ni], apex)
	_pillar_mesh = st.commit()
	return _pillar_mesh


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var n := (b - a).cross(c - a)
	n = n.normalized() if not n.is_zero_approx() else Vector3.UP
	st.set_normal(n); st.add_vertex(a)
	st.set_normal(n); st.add_vertex(b)
	st.set_normal(n); st.add_vertex(c)


static func _magma_mat(albedo: Color, emit: Color, energy: float, alpha: float = 0.92) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(albedo.r, albedo.g, albedo.b, alpha)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.28
	m.metallic = 0.08
	m.emission_enabled = true
	m.emission = emit
	m.emission_energy_multiplier = energy
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func _draw_shockwave(parent: Node3D, event: Dictionary, age: float) -> Node3D:
	var cue := str(event.get("cue", "release"))
	var at: Vector3 = event.get("at", Vector3.ZERO)
	if cue == "begin":
		var windup := maxf(0.15, float(event.get("windup", 0.85)))
		if age >= windup:
			return null
		var tell := MagmaShockwaveTell.new()
		tell.name = "CalderaShockwaveTell"
		tell.top_level = true
		parent.add_child(tell)
		tell.configure(at, float(event.get("radius", 4.6)), windup, age)
		if age < 0.25:
			Sfx.play("stone_lock", at)
		return tell
	var duration := maxf(0.2, float(event.get("duration", 1.15)))
	if age >= duration + 0.15:
		return null
	var ring := MagmaShockwaveRing.new()
	ring.name = "CalderaShockwaveRing"
	ring.top_level = true
	parent.add_child(ring)
	ring.configure(at, float(event.get("start_radius", 1.5)), float(event.get("max_radius", 15.5)),
		float(event.get("band", 1.65)), duration, age)
	if age < 0.22:
		Sfx.play("magma_erupt", at)
		Sfx.play("brimstone_charge", at)
	return ring


static func _draw_eruption(parent: Node3D, event: Dictionary, age: float) -> Node3D:
	var raw_points: Variant = event.get("points", [])
	if not (raw_points is Array) or (raw_points as Array).is_empty():
		return null
	var delay := maxf(0.25, float(event.get("delay", 0.95)))
	var stagger := maxf(0.0, float(event.get("stagger", 0.10)))
	var pool_life := maxf(0.5, float(event.get("pool_life", 3.4)))
	var total := delay + float((raw_points as Array).size()) * stagger + pool_life + 0.4
	if age >= total:
		return null
	var barrage := MagmaEruptionBarrage.new()
	barrage.name = "BrimstoneEruptionBarrage"
	barrage.top_level = true
	parent.add_child(barrage)
	barrage.configure(event.get("at", Vector3.ZERO), raw_points as Array,
		float(event.get("radius", 2.35)), delay, stagger, pool_life, age)
	if age < 0.25:
		Sfx.play("stone_lock", event.get("at", Vector3.ZERO))
	return barrage


## Telegraph ring & glowing molten buildup under the Ram's hooves before slamming.
class MagmaShockwaveTell extends Node3D:
	var _age := 0.0
	var _windup := 0.85
	var _radius := 4.6
	var _ink: ShaderMaterial
	var _light: OmniLight3D

	func configure(at: Vector3, radius: float, windup: float, initial_age: float) -> void:
		global_position = at + Vector3.UP * 0.05
		_radius = radius
		_windup = windup
		_age = initial_age
		var disc := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(radius * 2.0, radius * 2.0)
		disc.mesh = plane
		disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ink = ShaderMaterial.new()
		_ink.shader = load("res://scripts/world/shaders/magma_mark.gdshader")
		_ink.set_shader_parameter(&"flux", load(FLUX))
		_ink.set_shader_parameter(&"length_m", 0.0)
		disc.material_override = _ink
		add_child(disc)
		_light = OmniLight3D.new()
		_light.light_color = Color("ff6c1a")
		_light.light_energy = 2.6
		_light.omni_range = radius * 2.0
		_light.position = Vector3.UP * 1.1
		add_child(_light)
		Fx.particles(self, "diamond_ember", Color("ff8024"), {"amount": 16, "life": 0.55,
			"radius": radius * 0.55, "size": 0.13, "speed": 2.4, "gravity": Vector3.UP * 2.8, "one_shot": false})
		_update_visual()

	func _physics_process(delta: float) -> void:
		_age += delta
		if _age >= _windup:
			queue_free()
			return
		_update_visual()

	func _update_visual() -> void:
		var u := clampf(_age / maxf(0.01, _windup), 0.0, 1.0)
		if _ink != null:
			_ink.set_shader_parameter(&"progress", u * 0.85)
		if is_instance_valid(_light):
			_light.light_energy = lerpf(1.6, 5.2, u)


## Expanding 360-degree molten shockwave wall (jumpable / rollable).
class MagmaShockwaveRing extends Node3D:
	var _age := 0.0
	var _duration := 1.15
	var _start_r := 1.5
	var _max_r := 15.5
	var _band := 1.65
	var _wall_mesh: MeshInstance3D
	var _crest_mesh: MeshInstance3D
	var _wall_mat: StandardMaterial3D
	var _crest_mat: StandardMaterial3D
	var _light: OmniLight3D

	func configure(at: Vector3, start_r: float, max_r: float, band: float, duration: float, initial_age: float) -> void:
		global_position = at + Vector3.UP * 0.05
		_start_r = start_r
		_max_r = max_r
		_band = band
		_duration = duration
		_age = initial_age
		_wall_mat = load("res://scripts/roguelite/magma_mark.gd")._magma_mat(
			Color("7a1606"), Color("e83e0a"), 1.65, 0.92)
		_crest_mat = load("res://scripts/roguelite/magma_mark.gd")._magma_mat(
			Color("ff9224"), Color("ff7816"), 2.35, 0.96)
		_wall_mesh = MeshInstance3D.new()
		_wall_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_wall_mesh)
		_crest_mesh = MeshInstance3D.new()
		_crest_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_crest_mesh)
		_light = OmniLight3D.new()
		_light.light_color = Color("ff7820")
		_light.light_energy = 4.2
		_light.omni_range = 12.0
		_light.position = Vector3.UP * 1.2
		add_child(_light)
		Fx.impact(self, Vector3.UP * 0.35, Color("ff6814"), 2.2)
		_rebuild()

	func _physics_process(delta: float) -> void:
		_age += delta
		if _age >= _duration:
			queue_free()
			return
		_rebuild()

	func _rebuild() -> void:
		var u := clampf(_age / maxf(0.01, _duration), 0.0, 1.0)
		var r := lerpf(_start_r, _max_r, u)
		var fade := 1.0 - smoothstep(0.72, 1.0, u)
		var half_w := _band * 0.44 * (0.75 + 0.25 * fade)
		var wall_h := 0.92 * (0.85 + 0.20 * sin(u * PI)) * (0.45 + 0.55 * fade)
		_wall_mat.albedo_color.a = 0.92 * fade
		_wall_mat.emission_energy_multiplier = 1.65 * fade
		_crest_mat.albedo_color.a = 0.96 * fade
		_crest_mat.emission_energy_multiplier = 2.35 * fade
		if is_instance_valid(_light):
			_light.light_energy = 4.4 * fade
			_light.omni_range = clampf(r * 1.25, 6.0, 18.0)
		const SEGS := 40
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var st_c := SurfaceTool.new()
		st_c.begin(Mesh.PRIMITIVE_TRIANGLES)
		var r_in := maxf(0.2, r - half_w)
		var r_out := r + half_w
		for i in SEGS:
			var a0 := TAU * float(i) / float(SEGS)
			var a1 := TAU * float(i + 1) / float(SEGS)
			var jag0 := 1.0 + 0.28 * sin(float(i) * 3.0 + _age * 11.0)
			var jag1 := 1.0 + 0.28 * sin(float(i + 1) * 3.0 + _age * 11.0)
			var c0 := cos(a0); var s0 := sin(a0)
			var c1 := cos(a1); var s1 := sin(a1)
			var p_in0 := Vector3(c0 * r_in, 0.0, s0 * r_in)
			var p_in1 := Vector3(c1 * r_in, 0.0, s1 * r_in)
			var p_out0 := Vector3(c0 * r_out, 0.0, s0 * r_out)
			var p_out1 := Vector3(c1 * r_out, 0.0, s1 * r_out)
			var p_top0 := Vector3(c0 * r, wall_h * jag0, s0 * r)
			var p_top1 := Vector3(c1 * r, wall_h * jag1, s1 * r)
			# Outer molten slope & inner molten slope forming a fierce triangular wave ridge
			st.add_vertex(p_out0); st.add_vertex(p_out1); st.add_vertex(p_top1)
			st.add_vertex(p_out0); st.add_vertex(p_top1); st.add_vertex(p_top0)
			st.add_vertex(p_in1); st.add_vertex(p_in0); st.add_vertex(p_top0)
			st.add_vertex(p_in1); st.add_vertex(p_top0); st.add_vertex(p_top1)
			# White-hot glowing crest band along the top of the wave
			var c_low0 := p_top0 * 0.72 + Vector3(c0 * r, 0.0, s0 * r) * 0.28
			var c_low1 := p_top1 * 0.72 + Vector3(c1 * r, 0.0, s1 * r) * 0.28
			st_c.add_vertex(c_low0); st_c.add_vertex(c_low1); st_c.add_vertex(p_top1)
			st_c.add_vertex(c_low0); st_c.add_vertex(p_top1); st_c.add_vertex(p_top0)
		var m := st.commit()
		m.surface_set_material(0, _wall_mat)
		_wall_mesh.mesh = m
		var mc := st_c.commit()
		mc.surface_set_material(0, _crest_mat)
		_crest_mesh.mesh = mc


## Predictive + flanking volcanic meteor & erupting magma-geyser barrage.
class MagmaEruptionBarrage extends Node3D:
	var _age := 0.0
	var _origin := Vector3.ZERO
	var _radius := 2.35
	var _pool_life := 3.4
	var _sites: Array[Dictionary] = []
	var _total_life := 5.0

	func configure(origin: Vector3, points: Array, radius: float, delay: float,
			stagger: float, pool_life: float, initial_age: float) -> void:
		global_position = Vector3.ZERO
		_origin = origin + Vector3.UP * 2.1
		_radius = radius
		_pool_life = pool_life
		_age = initial_age
		var mag_script := load("res://scripts/roguelite/magma_mark.gd")
		var pillar_geo: ArrayMesh = mag_script._pillar_geometry()
		var bomb_mesh := SphereMesh.new()
		bomb_mesh.radius = 0.34
		bomb_mesh.height = 0.68
		bomb_mesh.radial_segments = 10
		bomb_mesh.rings = 6
		for i in points.size():
			var pt: Vector3 = points[i]
			var fire_t := delay + float(i) * stagger
			var disc := MeshInstance3D.new()
			var plane := PlaneMesh.new()
			plane.size = Vector2(radius * 2.0, radius * 2.0)
			disc.mesh = plane
			disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			disc.position = pt + Vector3.UP * 0.055
			var ink := ShaderMaterial.new()
			ink.shader = load("res://scripts/world/shaders/magma_mark.gdshader")
			ink.set_shader_parameter(&"flux", load(FLUX))
			ink.set_shader_parameter(&"length_m", 0.0)
			disc.material_override = ink
			add_child(disc)

			var bomb := MeshInstance3D.new()
			bomb.mesh = bomb_mesh
			bomb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			bomb.material_override = mag_script._magma_mat(Color("ffaa22"), Color("ff5500"), 5.0, 0.96)
			bomb.position = _origin
			add_child(bomb)

			var pillar := MeshInstance3D.new()
			pillar.mesh = pillar_geo
			pillar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var pmat: StandardMaterial3D = mag_script._magma_mat(Color("421008"), Color("f04a0c"), 1.85, 0.95)
			pillar.material_override = pmat
			pillar.position = pt
			pillar.scale = Vector3(radius * 0.72, 0.01, radius * 0.72)
			pillar.visible = false
			add_child(pillar)

			_sites.append({
				"pt": pt,
				"fire_t": fire_t,
				"erupted": false,
				"disc": disc,
				"ink": ink,
				"bomb": bomb,
				"pillar": pillar,
				"pmat": pmat,
			})
		_total_life = delay + float(points.size()) * stagger + pool_life + 0.35
		_update_sites()

	func _physics_process(delta: float) -> void:
		_age += delta
		if _age >= _total_life:
			queue_free()
			return
		_update_sites()

	func _update_sites() -> void:
		for s: Dictionary in _sites:
			var pt: Vector3 = s.pt
			var fire_t: float = s.fire_t
			var disc: MeshInstance3D = s.disc
			var ink: ShaderMaterial = s.ink
			var bomb: MeshInstance3D = s.bomb
			var pillar: MeshInstance3D = s.pillar
			var pmat: StandardMaterial3D = s.pmat
			if _age < fire_t:
				var u := clampf(_age / maxf(0.05, fire_t), 0.0, 1.0)
				ink.set_shader_parameter(&"progress", u * 0.72)
				# High-arcing volcanic bomb streaking from Ram's horns into the ground rune!
				var arc_h := 9.0 * u * (1.0 - u)
				bomb.visible = true
				bomb.position = _origin.lerp(pt, u) + Vector3.UP * arc_h
				bomb.scale = Vector3.ONE * lerpf(0.75, 1.25, u)
			else:
				bomb.visible = false
				var post := _age - fire_t
				if not bool(s.erupted):
					s.erupted = true
					if post < 0.25:
						Sfx.play("magma_erupt", pt)
						Fx.impact(self, pt + Vector3.UP * 0.4, Color("ff7018"), _radius * 0.95)
						Fx.particles(self, "diamond_ember", Color("ff9028"), {"amount": 18, "life": 0.75,
							"radius": _radius * 0.65, "size": 0.14, "speed": 4.2, "gravity": Vector3.DOWN * 6.5, "one_shot": true})
				# Towering 3.6m lava geyser column erupts sharply over 0.18s then collapses over 0.72s
				if post < 0.92:
					pillar.visible = true
					var h_u := clampf(post / 0.16, 0.0, 1.0) if post < 0.16 else 1.0 - smoothstep(0.16, 0.92, post)
					pillar.scale = Vector3(_radius * 0.72 * (0.75 + 0.25 * h_u), maxf(0.05, 3.6 * h_u), _radius * 0.72 * (0.75 + 0.25 * h_u))
					pmat.albedo_color.a = 0.94 * clampf(1.0 - smoothstep(0.55, 0.92, post), 0.0, 1.0)
					pmat.emission_energy_multiplier = 2.1 * clampf(h_u + 0.25, 0.0, 1.1)
				else:
					pillar.visible = false
				# Lingering burning magma crater fades out cleanly over _pool_life
				if post < _pool_life:
					disc.visible = true
					ink.set_shader_parameter(&"progress", clampf(0.70 + 0.30 * (post / _pool_life), 0.0, 1.0))
				else:
					disc.visible = false
