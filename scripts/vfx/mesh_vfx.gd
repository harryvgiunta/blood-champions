extends RefCounted
## Five-layer mesh effects. Presentation clocks never issue damage or advance a cast.
const Stock = preload("res://scripts/vfx/mesh_vfx_materials.gd")
const LAMPS := &"ability_spill_light"
const EMITTERS := &"mesh_vfx_emitters"
const EFFECTS := &"mesh_vfx_assemblies"
const MAX_LIGHTS := 4
static var _process_stock: Dictionary = {}
static var _spark_paints: Dictionary = {}
static var _scale_curve: CurveTexture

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

static func _light(parent: Node3D, colour: Color, energy: float, reach: float) -> OmniLight3D:
	if parent.get_tree().get_node_count_in_group(LAMPS) >= MAX_LIGHTS: return null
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
	if _scale_curve == null:
		var curve := Curve.new()
		curve.max_value = 1.2
		for point: Vector2 in [Vector2(0,0.18), Vector2(0.10,1.15), Vector2(0.22,1), Vector2(0.72,0.8), Vector2(1,0.02)]: curve.add_point(point)
		_scale_curve = CurveTexture.new()
		_scale_curve.curve = curve
	var p := GPUParticles3D.new()
	p.name = "Accents_" + mesh_id
	p.emitting = false
	p.amount = clampi(int(options.get("amount", 18)), 1, 48)
	var busy := parent.get_tree().get_node_count_in_group(EMITTERS)
	if busy >= 96: p.amount = maxi(3, p.amount / (4 if busy >= 192 else 2))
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

static func impact(parent: Node3D, at: Vector3, colour: Color, radius := 1.0,
		normal := Vector3.UP, terrain := false) -> Assembly:
	var root := Assembly.new()
	root.name = "MeshImpact"
	root.radius = maxf(radius, 0.35)
	parent.add_child(root)
	var up := normal.normalized() if not normal.is_zero_approx() else Vector3.UP
	root.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, up)), at)
	root.add_to_group(EFFECTS)
	root.core = Stock.node(root, "impact_dome", Stock.material(colour), "Core")
	(root.core.material_override as ShaderMaterial).set_shader_parameter(&"scale_punch", 0.0)
	root.core.scale = Vector3(radius * 0.84, clampf(radius * 0.44, 0.35, 1.5), radius * 0.84)
	root.flash = _flash(root, colour, clampf(radius * 0.7, 0.6, 1.7))
	root.wave = Stock.node(root, "radial_shell", Stock.material(colour, Stock.RING), "Shockwave")
	root.wave.position.y = 0.045
	root.wave.scale = Vector3(0.1, 0.22, 0.1)
	if terrain and up.y >= 0.5:
		var scorch := Stock.material(colour, Stock.RING)
		scorch.set_shader_parameter(&"ground_stamp", true)
		scorch.set_shader_parameter(&"inner_radius", 0.0)
		scorch.set_shader_parameter(&"energy_strength", 0.45)
		root.mark = Stock.node(root, "rune_disc", scorch, "GroundMark")
		root.mark.position.y = 0.025
		root.mark.scale = Vector3.ONE * (radius * 0.72)
	root.lamp = _light(root, colour, root.light_energy, minf(2.0 + radius, 5.5))
	if root.lamp != null: root.lamp.position = Vector3.UP * 0.4
	particles(root, "elongated_streak", colour, {"amount": 16, "life": 0.50,
		"size": 0.65, "speed": minf(radius * 3.2, 8.0), "spread": 78.0})
	particles(root, "sharp_splinter", colour, {"amount": 20, "life": 0.85,
		"size": 0.30, "speed": minf(radius * 2.3, 6.5), "spread": 85.0})
	var tail := particles(root, "diamond_ember", colour, {"amount": 9, "life": 1.15,
		"size": 0.12, "speed": 1.0, "gravity": Vector3.UP * 0.2, "spread": 70.0})
	tail.finished.connect(root.queue_free, CONNECT_ONE_SHOT)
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
