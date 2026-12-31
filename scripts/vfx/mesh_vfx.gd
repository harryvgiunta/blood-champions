extends RefCounted
## Five-layer mesh effects. Presentation clocks never issue damage or advance a cast.
const Stock = preload("res://scripts/vfx/mesh_vfx_materials.gd")
const EnergyShader = preload("res://scripts/skills/skill_energy.gdshader")
const NOISE_TEX = preload("res://assets/vfx/seamless_noise.png")
const RUNE_TEX = preload("res://assets/vfx/rune_ring.png")
const FLAME_TEX = preload("res://assets/vfx/flame_8x1.png")
const SMOKE_TEX = preload("res://assets/vfx/smoke_8x1.png")
const LAMPS := &"ability_spill_light"
const EMITTERS := &"mesh_vfx_emitters"
const EFFECTS := &"mesh_vfx_assemblies"
const MAX_LIGHTS := 3
const MAX_IMPACTS := 18
const MAX_EMITTERS := 28
static var _process_stock: Dictionary = {}
static var _spark_paints: Dictionary = {}
static var _cloud_mats: Dictionary = {}
static var _recent_impacts: Array[Dictionary] = []
static var _scale_curve: CurveTexture
static var _billow_quad: QuadMesh
static var _flame_mats: Dictionary = {}
static var _smoke_mat: StandardMaterial3D
static var _flame_ramp: Gradient
static var _smoke_ramp: Gradient
static var _billow_curve: Curve
static var _cloud_mesh: ArrayMesh

class Timing:
	static func out_expo(t: float) -> float:
		return (1.0 - pow(2.0, -8.0 * clampf(t, 0.0, 1.0))) / (1.0 - pow(2.0, -8.0))
	static func punch(t: float) -> float:
		if t < 0.10: return 1.15 * out_expo(t / 0.10)
		return lerpf(1.15, 1.0, out_expo((t - 0.10) / 0.12))
	static func erode(t: float, hold := 0.32) -> float:
		return out_expo((t - hold) / (1.0 - hold))

class Assembly extends Node3D:
	var age := 0.0
	var seconds := 1.2
	var core_seconds := 0.65
	var core: MeshInstance3D
	var cloud: MeshInstance3D
	var cloud_scale := Vector3.ONE
	var flash: MeshInstance3D
	var wave: MeshInstance3D
	var mark: MeshInstance3D
	var lamp: OmniLight3D
	var radius := 1.0
	var light_energy := 2.0
	var sweep := 0.0

	func _process(delta: float) -> void:
		age += delta
		if age >= seconds:
			queue_free()
			return
		if core != null:
			var t := clampf(age / core_seconds, 0.0, 1.0)
			var paint := core.material_override as ShaderMaterial
			paint.set_shader_parameter(&"scale_punch", Timing.punch(t))
			paint.set_shader_parameter(&"deformation", Vector3(1.0 + 0.10 * exp(-age * 22.0), 1.0 - 0.12 * exp(-age * 22.0), 1.0 + 0.10 * exp(-age * 22.0)))
			paint.set_shader_parameter(&"dissolve_progress", Timing.erode(t))
			if sweep != 0.0: core.rotation.y = sweep * Timing.out_expo(t)
		if cloud != null:
			var ct := clampf(age / (core_seconds * 1.12), 0.0, 1.0)
			if ct >= 1.0:
				cloud.queue_free()
				cloud = null
			else:
				var c_ease := 1.0 - pow(1.0 - ct, 3.0)
				cloud.scale = cloud_scale * lerpf(0.32, 1.18, c_ease)
				cloud.position.y = radius * 0.14 * c_ease
				cloud.rotation.y += delta * 0.75
				(cloud.material_override as ShaderMaterial).set_shader_parameter(&"fade_mul", 1.0 - smoothstep(0.24, 1.0, ct))
		if flash != null:
			if age >= 0.065:
				flash.queue_free()
				flash = null
			else:
				(flash.material_override as ShaderMaterial).set_shader_parameter(&"scale_punch", 1.0 - Timing.out_expo(age / 0.065))
		if wave != null:
			var breadth := lerpf(0.10, radius, Timing.out_expo(age / 0.32))
			wave.scale = Vector3(breadth, 0.22, breadth)
			(wave.material_override as ShaderMaterial).set_shader_parameter(&"dissolve_progress", Timing.erode(age / 0.62, 0.42))
		if mark != null:
			(mark.material_override as ShaderMaterial).set_shader_parameter(&"dissolve_progress", Timing.erode(age / seconds, 0.50))
		if lamp != null:
			if age >= 0.20:
				lamp.queue_free()
				lamp = null
			else: lamp.light_energy = light_energy * pow(1.0 - age / 0.20, 3.0)

class Flight extends MeshInstance3D:
	var age := 0.0
	var flash: MeshInstance3D
	var lamp: OmniLight3D
	var light_energy := 1.5

	func _process(delta: float) -> void:
		age += delta
		var paint := material_override as ShaderMaterial
		paint.set_shader_parameter(&"scale_punch", Timing.punch(age / 0.65))
		paint.set_shader_parameter(&"deformation", Vector3(1.0 - 0.14 * exp(-age * 24.0), 1.0 + 0.16 * exp(-age * 24.0), 1.0 - 0.14 * exp(-age * 24.0)))
		if flash != null:
			if age >= 0.065:
				flash.queue_free()
				flash = null
			else: (flash.material_override as ShaderMaterial).set_shader_parameter(&"scale_punch", 1.0 - Timing.out_expo(age / 0.065))
		if lamp != null:
			if age >= 0.20:
				lamp.queue_free()
				lamp = null
			else: lamp.light_energy = light_energy * pow(1.0 - age / 0.20, 3.0)
		if age >= 0.22: set_process(false) # GPU noise continues, no perpetual CPU pulse.

class Boundary extends MeshInstance3D:
	var age := 0.0
	var seconds := 0.5
	var motes: GPUParticles3D

	func _process(delta: float) -> void:
		age += delta
		if seconds > 0.0 and age >= seconds:
			queue_free()
			return
		var charge := smoothstep(0.0, seconds, age) if seconds > 0.0 else 1.0
		(material_override as ShaderMaterial).set_shader_parameter(&"charge_progress", charge)
		motes.amount_ratio = 0.25 + 0.75 * charge * charge

class Charge extends Node3D:
	var age := 0.0
	var seconds := 0.5
	var core: MeshInstance3D
	var swirl: MeshInstance3D
	var lamp: OmniLight3D

	func _process(delta: float) -> void:
		age += delta
		if age >= seconds:
			queue_free()
			return
		var t := smoothstep(0.0, seconds, age)
		(core.material_override as ShaderMaterial).set_shader_parameter(&"charge_progress", t)
		(core.material_override as ShaderMaterial).set_shader_parameter(&"scale_punch", lerpf(0.4, 1.0, Timing.out_expo(t)))
		swirl.rotation.y = -age * 4.5
		if lamp != null: lamp.light_energy = 0.12 + 0.5 * t * t

static func _light(parent: Node3D, colour: Color, energy: float, reach: float, priority := false) -> OmniLight3D:
	var tree := parent.get_tree() if is_instance_valid(parent) else null
	if tree != null:
		var lamps := tree.get_nodes_in_group(LAMPS)
		if lamps.size() >= MAX_LIGHTS:
			if not priority:
				return null
			var oldest := lamps[0]
			if is_instance_valid(oldest):
				oldest.remove_from_group(LAMPS)
				oldest.queue_free()
	var lamp := OmniLight3D.new()
	lamp.name = "GroundingLight"
	lamp.light_color = colour
	lamp.light_energy = energy
	lamp.omni_range = reach
	lamp.shadow_enabled = false
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = 15.0
	lamp.distance_fade_length = 7.0
	parent.add_child(lamp)
	lamp.add_to_group(LAMPS)
	return lamp

static func _flash(parent: Node3D, colour: Color, size: float) -> MeshInstance3D:
	var paint := Stock.material(colour)
	paint.set_shader_parameter(&"hot_hdr", 4.0)
	paint.set_shader_parameter(&"charge_progress", 1.0)
	paint.set_shader_parameter(&"displacement", 0.0)
	var star := Stock.node(parent, "flash_star", paint, "Flash")
	star.scale = Vector3.ONE * size
	return star

static func particles(parent: Node3D, mesh_id: String, colour: Color, options := {}) -> GPUParticles3D:
	var tree := parent.get_tree() if is_instance_valid(parent) else null
	var busy := tree.get_node_count_in_group(EMITTERS) if tree != null else 0
	if busy >= MAX_EMITTERS:
		var stub := GPUParticles3D.new()
		stub.name = "Accents_Stub"
		stub.amount = 1
		stub.lifetime = maxf(0.05, float(options.get("life", 0.2)))
		stub.one_shot = bool(options.get("one_shot", true))
		stub.emitting = false
		stub.visible = false
		stub.material_override = Stock.material(colour)
		stub.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(stub)
		if stub.one_shot:
			var tw := stub.create_tween()
			tw.tween_interval(stub.lifetime)
			tw.tween_callback(func() -> void:
				if is_instance_valid(stub):
					stub.finished.emit()
					stub.queue_free())
		return stub
	if _scale_curve == null:
		var curve := Curve.new()
		curve.max_value = 1.2
		for point: Vector2 in [Vector2(0,0.18), Vector2(0.10,1.15), Vector2(0.22,1), Vector2(0.72,0.8), Vector2(1,0.02)]: curve.add_point(point)
		_scale_curve = CurveTexture.new()
		_scale_curve.curve = curve
	var p := GPUParticles3D.new()
	p.name = "Accents_" + mesh_id
	p.emitting = false
	p.amount = clampi(int(options.get("amount", 18)), 1, 32)
	if busy >= 16:
		p.amount = maxi(3, p.amount / 2)
	p.lifetime = float(options.get("life", 0.65))
	p.one_shot = bool(options.get("one_shot", true))
	p.explosiveness = 1.0 if p.one_shot else 0.0
	p.local_coords = bool(options.get("local", false))
	p.fixed_fps = 30
	p.draw_pass_1 = Stock.mesh(mesh_id)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var axial := mesh_id in ["elongated_streak", "energy_spike", "crystal_shard"]
	var colour_key := str([colour, axial, mesh_id == "elongated_streak"])
	if not _spark_paints.has(colour_key):
		if _spark_paints.size() >= 128: _spark_paints.clear()
		var paint := Stock.material(colour)
		paint.set_shader_parameter(&"displacement", 0.0)
		paint.set_shader_parameter(&"particle_mode", true)
		paint.set_shader_parameter(&"particle_axis", axial)
		paint.set_shader_parameter(&"particle_width", 2.4 if mesh_id == "elongated_streak" else 1.0)
		_spark_paints[colour_key] = paint
	p.material_override = _spark_paints[colour_key]
	var size := float(options.get("size", 0.22))
	var speed := float(options.get("speed", 4.0))
	var radius := float(options.get("radius", 0.0))
	var gravity: Vector3 = options.get("gravity", Vector3.DOWN * 4.0)
	var direction: Vector3 = options.get("direction", Vector3.UP)
	var spread := float(options.get("spread", 70.0))
	var inward := bool(options.get("inward", false))
	var ring := bool(options.get("ring", false))
	var box: Vector3 = options.get("box", Vector3.ZERO)
	var key := str([size,speed,radius,gravity,direction,spread,inward,axial,ring,box])
	if not _process_stock.has(key):
		if _process_stock.size() >= 128: _process_stock.clear()
		var motion := ParticleProcessMaterial.new()
		motion.direction = direction
		motion.spread = spread
		motion.gravity = gravity
		motion.damping_min = 0.4
		motion.damping_max = 1.2
		motion.initial_velocity_min = 0.0 if inward else speed * 0.6
		motion.initial_velocity_max = 0.0 if inward else speed
		motion.scale_min = size * 0.7
		motion.scale_max = size
		motion.scale_curve = _scale_curve
		motion.particle_flag_align_y = axial
		motion.angular_velocity_min = -130
		motion.angular_velocity_max = 170
		if radius > 0.0:
			motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING if ring else ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE
			motion.emission_sphere_radius = radius
			motion.emission_ring_axis = Vector3.UP
			motion.emission_ring_height = 0.02
			motion.emission_ring_radius = radius
			motion.emission_ring_inner_radius = radius * 0.92
		if not box.is_zero_approx():
			motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
			motion.emission_box_extents = box
		if inward:
			motion.radial_velocity_min = -speed
			motion.radial_velocity_max = -speed * 0.8
		_process_stock[key] = motion
	p.process_material = _process_stock[key]
	var travel := radius + box.length() + speed * p.lifetime + gravity.length() * p.lifetime * p.lifetime + size
	p.visibility_aabb = AABB(Vector3.ONE * -travel, Vector3.ONE * travel * 2.0)
	parent.add_child(p)
	p.add_to_group(EMITTERS)
	if p.one_shot:
		p.finished.connect(p.queue_free, CONNECT_ONE_SHOT)
		if DisplayServer.get_name() == "headless":
			var clock := p.create_tween()
			clock.tween_interval(p.lifetime + 0.1)
			clock.tween_callback(p.queue_free)
	p.emitting = true
	return p

static func ground(parent: Node3D, pose: Transform3D, radius: float, colour: Color, seconds := 0.0) -> Boundary:
	var boundary := Boundary.new()
	boundary.name = "MeshBoundary"
	boundary.mesh = Stock.mesh("tapered_ring")
	boundary.material_override = Stock.material(colour, Stock.RING)
	(boundary.material_override as ShaderMaterial).set_shader_parameter(&"inner_radius", 0.90)
	boundary.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	boundary.seconds = seconds
	parent.add_child(boundary)
	boundary.global_transform = pose
	boundary.scale *= Vector3(radius, 0.3, radius)
	boundary.add_to_group(EFFECTS)
	boundary.add_to_group(&"mesh_vfx_surfaces")
	boundary.motes = particles(boundary, "diamond_ember", colour, {"amount": 14, "life": 0.65,
		"size": 0.09, "speed": 0.75, "radius": 0.96, "ring": true, "gravity": Vector3.ZERO,
		"spread": 8.0, "one_shot": false, "local": true})
	boundary.motes.scale.y = 1.0 / 0.3
	if seconds <= 0.0:
		(boundary.material_override as ShaderMaterial).set_shader_parameter(&"charge_progress", 1.0)
		boundary.motes.amount_ratio = 1.0
		boundary.set_process(false)
	return boundary

static func charge(parent: Node3D, at: Vector3, colour: Color, seconds: float, mesh_id := "fractured_orb") -> Charge:
	var root := Charge.new()
	root.name = "MeshCharge"
	root.seconds = maxf(seconds, 0.01)
	parent.add_child(root)
	root.global_position = at
	root.add_to_group(EFFECTS)
	root.core = Stock.node(root, mesh_id, Stock.material(colour), "Core")
	(root.core.material_override as ShaderMaterial).set_shader_parameter(&"scale_punch", 0.4)
	root.core.scale = Vector3.ONE * 0.62
	root.swirl = Stock.node(root, "warped_torus", Stock.material(colour), "ChargeVortex")
	root.swirl.scale = Vector3.ONE * 0.44
	root.swirl.rotation.x = 0.45
	particles(root, "diamond_ember", colour, {"amount": 18, "life": 0.55, "size": 0.10,
		"speed": 1.4, "radius": 0.8, "gravity": Vector3.ZERO, "inward": true, "one_shot": false, "local": true})
	root.lamp = _light(root, colour, 0.12, 2.8)
	return root

static func cast(parent: Node3D, at: Vector3, heading: Vector3, colour: Color) -> Assembly:
	var root := Assembly.new()
	root.name = "MeshCast"
	root.seconds = 0.65
	root.core_seconds = 0.34
	parent.add_child(root)
	root.global_position = at
	var forward := heading.normalized() if not heading.is_zero_approx() else Vector3.FORWARD
	root.global_basis = Basis.looking_at(forward, Vector3.RIGHT if absf(forward.y) > 0.99 else Vector3.UP)
	root.add_to_group(EFFECTS)
	root.core = Stock.node(root, "muzzle_burst", Stock.material(colour), "Core")
	(root.core.material_override as ShaderMaterial).set_shader_parameter(&"scale_punch", 0.0)
	root.core.scale = Vector3(0.34, 0.34, 0.8)
	root.flash = _flash(root, colour, 0.8)
	root.lamp = _light(root, colour, root.light_energy, 3.5)
	var sparks := particles(root, "elongated_streak", colour, {"amount": 12, "life": 0.52,
		"size": 0.35, "speed": 4.2, "direction": Vector3.FORWARD, "spread": 20.0})
	sparks.finished.connect(root.queue_free, CONNECT_ONE_SHOT)
	return root

static func flight(parent: Node3D, colour: Color, mesh_id := "fractured_orb") -> Flight:
	var core := Flight.new()
	core.name = "MeshFlight"
	core.mesh = Stock.mesh(mesh_id)
	core.material_override = Stock.material(colour)
	(core.material_override as ShaderMaterial).set_shader_parameter(&"scale_punch", 0.0)
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	core.custom_aabb = core.mesh.get_aabb().grow(0.28)
	core.scale = Vector3.ONE * 0.70
	if mesh_id in ["energy_spike", "crystal_shard", "sharp_splinter", "spiral_bolt"]:
		# Centre-authored stock ends exactly at the physics tip, even during punch.
		var paint := core.material_override as ShaderMaterial
		var shift := Vector3.BACK * -core.mesh.get_aabb().position.z
		paint.set_shader_parameter(&"pivot_shift", shift)
		paint.set_shader_parameter(&"displacement_axes", Vector3(1, 1, 0))
		core.custom_aabb.position += shift
	parent.add_child(core)
	core.add_to_group(EFFECTS)
	core.add_to_group(&"mesh_vfx_surfaces")
	core.flash = _flash(core, colour, 1.3)
	core.lamp = _light(core, colour, core.light_energy, 3.0)
	particles(core, "sharp_splinter", colour, {"amount": 12, "life": 0.35, "size": 0.18,
		"speed": 0.5, "gravity": Vector3.DOWN * 0.3, "direction": Vector3.BACK, "spread": 28.0, "one_shot": false})
	return core

static func slash(parent: Node3D, pose: Transform3D, colour: Color, size := 1.0) -> Assembly:
	var root := Assembly.new()
	root.name = "MeshSlash"
	root.seconds = 0.48
	root.core_seconds = 0.26
	parent.add_child(root)
	root.global_transform = pose
	root.add_to_group(EFFECTS)
	root.core = Stock.node(root, "slash_arc", Stock.material(colour), "Core")
	root.core.scale = Vector3.ONE * size
	(root.core.material_override as ShaderMaterial).set_shader_parameter(&"scale_punch", 0.0)
	root.flash = _flash(root, colour, 0.7 * size)
	root.lamp = _light(root, colour, root.light_energy, 3.0)
	var sparks := particles(root, "elongated_streak", colour, {"amount": 12, "life": 0.40,
		"size": 0.32, "speed": 2.7, "spread": 80.0})
	sparks.finished.connect(root.queue_free, CONNECT_ONE_SHOT)
	return root

static func _ensure_billow_assets() -> void:
	if _billow_quad != null:
		return
	_billow_quad = QuadMesh.new()
	_billow_quad.size = Vector2(1.0, 1.0)
	_smoke_mat = StandardMaterial3D.new()
	_smoke_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_smoke_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_smoke_mat.billboard_keep_scale = true
	_smoke_mat.particles_anim_h_frames = 8
	_smoke_mat.particles_anim_v_frames = 1
	_smoke_mat.particles_anim_loop = false
	_smoke_mat.vertex_color_use_as_albedo = true
	_smoke_mat.albedo_texture = SMOKE_TEX
	_smoke_mat.albedo_color = Color(0.18, 0.14, 0.13, 0.72)
	_smoke_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_smoke_mat.disable_receive_shadows = true
	_flame_ramp = Gradient.new()
	_flame_ramp.set_color(0, Color(1.0, 0.82, 0.38, 0.0))
	_flame_ramp.set_color(1, Color(0.26, 0.04, 0.015, 0.0))
	_flame_ramp.add_point(0.08, Color(1.0, 0.74, 0.26, 0.66))
	_flame_ramp.add_point(0.46, Color(0.96, 0.42, 0.09, 0.52))
	_flame_ramp.add_point(0.78, Color(0.58, 0.12, 0.03, 0.24))
	_smoke_ramp = Gradient.new()
	_smoke_ramp.set_color(0, Color(0.75, 0.34, 0.16, 0.0))
	_smoke_ramp.set_color(1, Color(0.18, 0.16, 0.16, 0.0))
	_smoke_ramp.add_point(0.18, Color(0.58, 0.28, 0.18, 0.64))
	_smoke_ramp.add_point(0.60, Color(0.24, 0.20, 0.20, 0.42))
	_billow_curve = Curve.new()
	_billow_curve.max_value = 1.8
	_billow_curve.add_point(Vector2(0.0, 0.45))
	_billow_curve.add_point(Vector2(0.28, 1.25))
	_billow_curve.add_point(Vector2(1.0, 1.65))

static func _flame_material(colour: Color) -> StandardMaterial3D:
	_ensure_billow_assets()
	var key := colour.to_html(false)
	if not _flame_mats.has(key):
		if _flame_mats.size() >= 64:
			_flame_mats.clear()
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
		# Use soft cloud-shaped smoke atlas tinted saturated fire & additive so quads NEVER show hard edges!
		m.albedo_texture = SMOKE_TEX
		m.albedo_color = colour.lerp(Color(1.0, 0.46, 0.08), 0.52)
		m.albedo_color.a = 0.62
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		m.disable_receive_shadows = true
		_flame_mats[key] = m
	return _flame_mats[key]

## Painterly billowing 8-frame fire & curling smoke puffs layered onto explosions.
static func spawn_fire_puffs(parent: Node3D, colour: Color, radius: float,
		flame_count := 14, smoke_count := 8) -> void:
	if DisplayServer.get_name() == "headless" or not is_instance_valid(parent):
		return
	var tree := parent.get_tree()
	if tree != null and tree.get_node_count_in_group(EMITTERS) >= MAX_EMITTERS:
		return
	_ensure_billow_assets()
	var r := clampf(radius, 0.45, 5.5)
	if flame_count > 0:
		var flames := CPUParticles3D.new()
		flames.name = "FireBillows"
		flames.mesh = _billow_quad
		flames.material_override = _flame_material(colour)
		flames.amount = clampi(flame_count, 4, 18)
		flames.lifetime = clampf(0.44 + r * 0.08, 0.44, 0.80)
		flames.lifetime_randomness = 0.26
		flames.one_shot = true
		flames.explosiveness = 0.94
		flames.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		flames.emission_sphere_radius = r * 0.34
		flames.direction = Vector3.UP
		flames.spread = 68.0
		flames.initial_velocity_min = r * 0.95
		flames.initial_velocity_max = r * 2.25
		flames.gravity = Vector3(0.0, 1.55, 0.0)
		flames.damping_min = 1.8
		flames.damping_max = 3.0
		flames.scale_amount_min = r * 0.50
		flames.scale_amount_max = r * 0.92
		flames.scale_amount_curve = _billow_curve
		flames.color_ramp = _flame_ramp
		flames.anim_speed_min = 0.85
		flames.anim_speed_max = 1.2
		flames.angle_min = -180.0
		flames.angle_max = 180.0
		flames.position = Vector3.UP * (r * 0.44)
		flames.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(flames)
		flames.add_to_group(EMITTERS)
		flames.emitting = true
	if smoke_count > 0:
		var smoke := CPUParticles3D.new()
		smoke.name = "BlastSmoke"
		smoke.mesh = _billow_quad
		smoke.material_override = _smoke_mat
		smoke.amount = clampi(smoke_count, 3, 12)
		smoke.lifetime = clampf(0.68 + r * 0.12, 0.68, 1.18)
		smoke.lifetime_randomness = 0.26
		smoke.one_shot = true
		smoke.explosiveness = 0.90
		smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		smoke.emission_sphere_radius = r * 0.40
		smoke.direction = Vector3.UP
		smoke.spread = 64.0
		smoke.initial_velocity_min = r * 0.85
		smoke.initial_velocity_max = r * 1.95
		smoke.gravity = Vector3(0.0, 1.25, 0.0)
		smoke.damping_min = 1.3
		smoke.damping_max = 2.3
		smoke.scale_amount_min = r * 0.58
		smoke.scale_amount_max = r * 1.08
		smoke.scale_amount_curve = _billow_curve
		smoke.color_ramp = _smoke_ramp
		smoke.anim_speed_min = 0.85
		smoke.anim_speed_max = 1.15
		smoke.angle_min = -180.0
		smoke.angle_max = 180.0
		smoke.position = Vector3.UP * (r * 0.48)
		smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(smoke)
		smoke.add_to_group(EMITTERS)
		smoke.emitting = true

static func _build_cloud_mesh() -> ArrayMesh:
	if _cloud_mesh != null:
		return _cloud_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lobes := [
		[Vector3(0.0, 0.38, 0.0), Vector3(0.62, 0.58, 0.62), 0.7],
		[Vector3(0.46, 0.25, 0.14), Vector3(0.46, 0.40, 0.44), 1.9],
		[Vector3(-0.44, 0.28, 0.22), Vector3(0.44, 0.42, 0.46), 3.1],
		[Vector3(0.14, 0.26, -0.46), Vector3(0.46, 0.38, 0.42), 4.4],
		[Vector3(-0.34, 0.24, -0.36), Vector3(0.42, 0.38, 0.42), 5.8],
		[Vector3(0.02, 0.80, 0.04), Vector3(0.38, 0.40, 0.38), 12.7],
	]
	var rings := 5
	var segs := 8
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
					st.set_color(Color(0.95, 0.0, 0.0, 0.92))
					st.add_vertex(vert[0])
	_cloud_mesh = st.commit()
	return _cloud_mesh

static func _cloud_material(colour: Color) -> ShaderMaterial:
	var key := "%d:%d:%d" % [roundi(colour.r * 24.0), roundi(colour.g * 24.0), roundi(colour.b * 24.0)]
	if not _cloud_mats.has(key):
		if _cloud_mats.size() >= 64:
			_cloud_mats.clear()
		var m := ShaderMaterial.new()
		m.shader = EnergyShader
		m.set_shader_parameter(&"tint", colour)
		m.set_shader_parameter(&"shadow_ink", Color.from_hsv(fposmod(colour.h - 0.04, 1.0), 0.90, 0.36))
		m.set_shader_parameter(&"noise_tex", NOISE_TEX)
		m.set_shader_parameter(&"rune_tex", RUNE_TEX)
		m.set_shader_parameter(&"fade_mul", 1.0)
		_cloud_mats[key] = m
	return _cloud_mats[key]

static func impact(parent: Node3D, at: Vector3, colour: Color, radius := 1.0,
		normal := Vector3.UP, terrain := false) -> Assembly:
	var tree := parent.get_tree() if is_instance_valid(parent) else null
	if tree != null:
		var now_ms := Time.get_ticks_msec()
		# Coalesce overlapping rapid AoE explosions within 2.0m / 70ms to prevent VFX snowstorms!
		var kept: Array[Dictionary] = []
		var dup := false
		for rec: Dictionary in _recent_impacts:
			if now_ms - int(rec.t) <= 70:
				kept.append(rec)
				if (rec.at as Vector3).distance_squared_to(at) <= 4.0:
					dup = true
		_recent_impacts = kept
		var active_n := tree.get_node_count_in_group(EFFECTS)
		if dup and radius < 2.0 and active_n >= 6:
			# Coalesced tiny duplicate hit: return a zero-draw hidden stub so callers never null-deref.
			var stub := Assembly.new()
			stub.name = "MeshImpactStub"
			stub.radius = maxf(radius, 0.35)
			stub.seconds = 0.05
			stub.core_seconds = 0.05
			stub.visible = false
			parent.add_child(stub)
			stub.global_position = at
			stub.core = MeshInstance3D.new()
			stub.core.name = "Core"
			stub.core.visible = false
			stub.core.material_override = Stock.material(colour)
			stub.add_child(stub.core)
			return stub
		if active_n >= MAX_IMPACTS:
			for old_node in tree.get_nodes_in_group(EFFECTS):
				if old_node is Assembly and is_instance_valid(old_node):
					old_node.remove_from_group(EFFECTS)
					old_node.queue_free()
					break
		_recent_impacts.append({"at": at, "t": now_ms})
	var root := Assembly.new()
	root.name = "MeshImpact"
	root.radius = maxf(radius, 0.35)
	parent.add_child(root)
	var up := normal.normalized() if not normal.is_zero_approx() else Vector3.UP
	root.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, up)), at)
	root.add_to_group(EFFECTS)
	var yaw := fposmod(at.x * 3.17 + at.z * 5.29, TAU)
	var blob_ink := Stock.material(colour)
	blob_ink.set_shader_parameter(&"scale_punch", 0.0)
	blob_ink.set_shader_parameter(&"hot_hdr", 2.9)
	blob_ink.set_shader_parameter(&"mid_hdr", 1.4)
	root.core = Stock.blob_node(root, blob_ink, "Core", 0.20)
	root.core.scale = Vector3(radius * 0.62, clampf(radius * 0.56, 0.36, 1.75), radius * 0.62)
	root.core.rotation.y = yaw
	# Soft translucent volumetric fire-cloud shell enveloping the incandescent core!
	if DisplayServer.get_name() != "headless" and radius >= 0.65:
		root.cloud = MeshInstance3D.new()
		root.cloud.name = "FireCloud"
		root.cloud.mesh = _build_cloud_mesh()
		root.cloud.material_override = _cloud_material(colour)
		root.cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.cloud_scale = Vector3(radius * 0.88, clampf(radius * 0.82, 0.52, 2.65), radius * 0.88)
		root.cloud.scale = root.cloud_scale * 0.32
		root.cloud.rotation.y = yaw + 0.9
		root.add_child(root.cloud)
	root.flash = _flash(root, colour, clampf(radius * 0.62, 0.5, 1.5))
	root.wave = Stock.ring_node(root, Stock.material(colour, Stock.RING), "Shockwave")
	root.wave.position.y = 0.045
	root.wave.scale = Vector3(0.1, 0.18, 0.1)
	if terrain and up.y >= 0.5:
		var scorch := Stock.material(colour, Stock.RING)
		scorch.set_shader_parameter(&"ground_stamp", true)
		scorch.set_shader_parameter(&"inner_radius", 0.0)
		scorch.set_shader_parameter(&"energy_strength", 0.45)
		root.mark = Stock.node(root, "rune_disc", scorch, "GroundMark")
		root.mark.position.y = 0.025
		root.mark.scale = Vector3.ONE * (radius * 0.72)
	root.lamp = _light(root, colour, root.light_energy, minf(2.0 + radius, 5.5))
	if root.lamp != null: root.lamp.position = Vector3.UP * 0.45
	var flames_n := 16 if radius >= 1.5 else 10 if radius >= 0.75 else 6
	var smoke_n := 10 if radius >= 1.5 else 6 if radius >= 0.85 else 0
	spawn_fire_puffs(root, colour, radius, flames_n, smoke_n)
	particles(root, "elongated_streak", colour, {"amount": 14, "life": 0.48,
		"size": 0.52, "speed": minf(radius * 3.2, 8.0), "spread": 78.0})
	particles(root, "sharp_splinter", colour, {"amount": 12, "life": 0.75,
		"size": 0.24, "speed": minf(radius * 2.2, 6.2), "spread": 85.0})
	var tail := particles(root, "diamond_ember", colour, {"amount": 10, "life": 1.05,
		"size": 0.13, "speed": 1.4, "gravity": Vector3.UP * 0.45, "spread": 74.0})
	if tail != null:
		tail.finished.connect(root.queue_free, CONNECT_ONE_SHOT)
	else:
		var tw := root.create_tween()
		tw.tween_interval(root.seconds)
		tw.tween_callback(root.queue_free)
	return root

## A continuous ribbon layer; the owning ability supplies flash, accents and grounding.
class Line extends MeshInstance3D:
	var age := 0.0
	var seconds := 0.0
	var width := 0.12
	var points := PackedVector3Array()
	var _from := Vector3.INF
	var _to := Vector3.INF

	func _init() -> void:
		points.resize(16)

	func set_endpoints(from: Vector3, to: Vector3) -> void:
		if from == _from and to == _to: return
		_from = from
		_to = to
		global_transform = Transform3D(Basis.IDENTITY, from)
		points[0] = Vector3.ZERO
		points[1] = to - from
		(material_override as ShaderMaterial).set_shader_parameter(&"path_points", points)
		custom_aabb = AABB(Vector3.ZERO, Vector3.ZERO).expand(points[1]).grow(width * 1.5)
		visible = points[1].length_squared() > 0.000001

	func _process(delta: float) -> void:
		age += delta
		if age >= seconds:
			queue_free()
			return
		var paint := material_override as ShaderMaterial
		paint.set_shader_parameter(&"half_width", width * maxf(0.001, Timing.punch(age / minf(seconds, 0.65))))
		paint.set_shader_parameter(&"dissolve_progress", Timing.erode(age / seconds, 0.45))

static func line(parent: Node3D, from: Vector3, to: Vector3, colour: Color, width: float, seconds := 0.0, taper := false) -> Line:
	var node := Line.new()
	node.name = "MeshEnergyLine"
	node.mesh = Stock.mesh("trail_tube")
	node.material_override = Stock.material(colour, Stock.TRAIL)
	var paint := node.material_override as ShaderMaterial
	paint.set_shader_parameter(&"path_count", 2)
	paint.set_shader_parameter(&"half_width", width)
	paint.set_shader_parameter(&"tail_erosion", 0.65 if taper else 0.0)
	paint.set_shader_parameter(&"taper_trail", taper)
	node.width = width
	node.seconds = seconds
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	node.add_to_group(EFFECTS)
	node.add_to_group(&"mesh_vfx_surfaces")
	node.set_endpoints(from, to)
	node.set_process(seconds > 0.0)
	return node

static func expire(node: Node, seconds: float) -> void:
	var clock := node.create_tween()
	clock.tween_interval(seconds)
	clock.tween_callback(node.queue_free)
	node.set_meta(&"mesh_vfx_deadline", clock)

## Advance a newly reconstructed effect from birth, not an already aged clock.
static func seek(node: Node3D, age: float) -> void:
	if age <= 0.0: return
	if node is Assembly or node is Flight or node is Charge or node is Boundary:
		node.call(&"_process", age)
	elif node is Line and node.seconds > 0.0:
		node.call(&"_process", age)
	if node.has_meta(&"mesh_vfx_deadline"):
		var clock := node.get_meta(&"mesh_vfx_deadline") as Tween
		if clock.is_valid(): clock.custom_step(age)
	if node is GPUParticles3D: node.preprocess = minf(age, node.lifetime)
	for child in node.get_children():
		if child is Node3D: seek(child, age)

static func retire(node) -> void:
	if not is_instance_valid(node): return
	if node is Node3D: node.hide()
	node.queue_free()
