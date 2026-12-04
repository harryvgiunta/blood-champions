extends RefCounted
## The field cohort lends this presenter a parent, a palette ID and a seed. No
## queries, physics bodies, gameplay callbacks, sounds, pickups or light nodes.

const Library := preload("res://assets/props/field_relics/field_relics.glb")
const Ink := preload("res://scripts/roguelite/field_relic_ink.gdshader")
const ENAMEL := {
	"powder_keg": Color("ff9e59"), "life_font": Color("ff7172"),
	"wind_font": Color("7af0e2"), "guild_cache": Color("ffdb7c"),
	"breach_seal": Color("bf88ff"),
}
const BURST_LIMIT := 8
const LIFETIME := 1.65

enum Flight { SPLINTER, EMBER, PLUME, MASONRY, DROP, BLOOM, VANE, SPECIE, FOLD, IRIS }

static var _models: Dictionary = {}  # Mesh resources only; no stage refs.
static var _plate: ShaderMaterial
static var _plume: ShaderMaterial


class RelicMesh extends MeshInstance3D:
	var response: Tween


static func _load_plate() -> void:
	if _plate != null:
		return
	var sheet: Node = Library.instantiate()
	for found in sheet.find_children("*", "MeshInstance3D", true, false):
		var source := found as MeshInstance3D
		_models[String(source.name)] = source.mesh
	var base: BaseMaterial3D = (_models["life_font"] as Mesh).surface_get_material(0) as BaseMaterial3D
	_plate = ShaderMaterial.new()
	_plate.shader = Ink
	_plate.set_shader_parameter(&"pigment", base.albedo_texture)
	_plate.set_shader_parameter(&"engraving", base.normal_texture)
	if base is ORMMaterial3D:
		_plate.set_shader_parameter(&"orm", (base as ORMMaterial3D).orm_texture)
	else:
		_plate.set_shader_parameter(&"orm", (base as StandardMaterial3D).roughness_texture)
	_plume = _plate.duplicate(false) as ShaderMaterial
	_plume.set_shader_parameter(&"airborne_soot", true)
	sheet.free()


static func mount(parent: Node3D, kind: String, seed_value: int) -> Node3D:
	if not is_instance_valid(parent) or not ENAMEL.has(kind):
		return null
	_load_plate()
	var model := RelicMesh.new()
	model.name = "Relic_" + kind
	model.mesh = _models[kind]
	# A live prop owns four uniforms, NOT its maps or arrays. In particular,
	# another full-health vessel in the same room never inherits its cracks.
	var local := _plate.duplicate(false) as ShaderMaterial
	local.set_shader_parameter(&"seam_ink", ENAMEL[kind])
	local.set_shader_parameter(&"signature", float(posmod(seed_value, 997)) / 997.0 * TAU)
	local.set_shader_parameter(&"crown_height", model.mesh.get_aabb().size.y)
	model.material_override = local
	parent.add_child(model)
	return model


static func strike(model: Node3D, health_fraction: float, impact: bool = true) -> void:
	if not is_instance_valid(model) or model.is_queued_for_deletion() or not model is RelicMesh:
		return
	var item := model as RelicMesh
	var mat := item.material_override as ShaderMaterial
	mat.set_shader_parameter(&"hurt", 1.0 - clampf(health_fraction, 0.0, 1.0))
	if not impact:
		return  # Replay wears the vessel; it doesn't replay the blow.
	if item.response != null:
		item.response.kill()
	if item.is_inside_tree():
		mat.set_shader_parameter(&"shock", 1.0)
		item.response = item.create_tween()
		item.response.tween_property(mat, "shader_parameter/shock", 0.0, 0.20).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


class Flake:
	var draw: MultiMesh
	var slot: int
	var flight: Flight
	var heading: float
	var delay: float
	var reach: float
	var foot: float
	var vy: float
	var touchdown: float
	var spin: float
	var axis: Vector3
	var weight: float


class Burst extends Node3D:
	var age := 0.0
	var flakes: Array[Flake] = []
	var rng := RandomNumberGenerator.new()
	var eye_yaw := 0.0

	func layer(mesh: Mesh, mat: Material, number: int, mode: Flight) -> void:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = number
		# The bound includes the furthest arc even before its first upload.
		mm.custom_aabb = AABB(Vector3(-7,-0.6,-7), Vector3(14,5.8,14))
		var batch := MultiMeshInstance3D.new()
		batch.multimesh = mm
		batch.material_override = mat
		batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(batch)
		var offset := rng.randf_range(0.0, TAU)
		for i in number:
			var f := Flake.new()
			f.draw = mm
			f.slot = i
			f.flight = mode
			f.heading = offset + TAU * (float(i) + rng.randf_range(-0.19, 0.19)) / number
			f.weight = rng.randf_range(0.68, 1.24)
			f.delay = rng.randf_range(0.0, 0.07)
			f.spin = rng.randf_range(4.2, 9.7) * (-1.0 if i % 2 else 1.0)
			f.axis = Vector3(cos(f.heading), 0.41 + 0.22 * sin(f.heading), sin(f.heading)).normalized()
			f.foot = 0.79 + rng.randf_range(-0.17, 0.22)
			f.vy = rng.randf_range(2.3, 4.3)
			f.reach = rng.randf_range(1.1, 2.8)
			match mode:
				Flight.SPLINTER:
					f.reach *= 1.50
				Flight.EMBER:
					f.reach *= 1.65
					f.vy *= 1.30
				Flight.PLUME:
					f.delay = rng.randf_range(0.0, 0.27)
				Flight.BLOOM, Flight.VANE:
					f.delay = rng.randf_range(0.08, 0.23)
				Flight.SPECIE:
					f.delay = rng.randf_range(0.0, 0.19)
					f.vy = rng.randf_range(3.4, 5.7)
					f.spin *= 2.0
				Flight.FOLD:
					f.foot = rng.randf_range(0.25, 2.62)
				Flight.IRIS:
					f.delay = 0.0
			f.touchdown = (f.vy + sqrt(f.vy * f.vy + 26.0 * f.foot)) / 13.0
			flakes.append(f)

	func _process(delta: float) -> void:
		age += delta
		if age >= LIFETIME:
			queue_free()
			return
		for f in flakes:
			var t := maxf(0.0, age - f.delay)
			var s := clampf(t / (LIFETIME - f.delay), 0.0, 1.0)
			var a := f.heading
			var extent := Vector3.ONE * f.weight
			var radius: float
			var y: float
			var rotation_basis := Basis(f.axis, f.spin * t + a)
			match f.flight:
				Flight.IRIS:
					# A wound tearing open vertically, then closing edge-first.
					# Always broadside to the eye at break; not a portal in world.
					radius = 0.0
					y = 1.19
					var gape := smoothstep(0.0, 0.23, s) * (1.0 - smoothstep(0.66, 0.98, s))
					extent = Vector3(0.014 + 0.74 * gape, 0.08 + 1.13 * sqrt(gape), 0.9)
					rotation_basis = Basis(Vector3.UP, eye_yaw) * Basis(Vector3.BACK, 0.15 * sin(s * 5.4))
				Flight.FOLD:
					var recoil := sin(PI * smoothstep(0.0, 0.45, s))
					var fold := smoothstep(0.19, 0.81, s)
					radius = (0.46 + recoil * (0.27 + f.weight * 0.27)) * (1.0 - fold)
					a += fold * 3.23
					y = lerpf(f.foot + recoil * 0.22, 1.19, fold)
					extent *= (1.0 - fold) * 1.4
				Flight.PLUME:
					radius = 0.14 + s * f.weight * 0.69
					a += s * 0.8
					y = 0.50 + s * (1.55 + f.weight * 0.59)
					extent *= Vector3.ONE * (0.15 + smoothstep(0.0, 0.53, s)) * (1.0 - smoothstep(0.52, 0.96, s))
				Flight.BLOOM:
					# Successive unfurling red leaves travel out on the healing wave.
					var unfold := smoothstep(0.0, 0.79, s)
					radius = 0.29 + 3.55 * unfold
					y = 0.12 + 0.55 * sin(PI * unfold) + 0.13 * f.weight
					extent *= 2.2 * sin(PI * s)
					rotation_basis = Basis(Vector3.UP, a) * Basis(Vector3.RIGHT, unfold * 0.92)
				Flight.VANE:
					var wave := smoothstep(0.0, 0.93, s)
					radius = 0.12 + wave * 5.33
					a += wave * 1.81
					y = 0.32 + 0.54 * sin(PI * wave) + 0.16 * f.weight
					extent *= 0.63 + sin(PI * s) * 1.15
					rotation_basis = Basis(Vector3.UP, -a) * Basis(Vector3.RIGHT, 0.21 * sin(a))
				_:
					# All heavy matter has a finite parabola and one short bounce.
					# Coins tumble edge-over-face, then lie flat; no rigid bodies.
					var fall := minf(t, f.touchdown)
					var after := maxf(0.0, t - f.touchdown)
					var bounce := minf(after, 0.28)
					radius = 0.10 + f.reach * (fall + 0.52 * bounce)
					y = maxf(0.0, f.foot + f.vy * fall - 6.5 * fall * fall) + 6.5 * bounce * (0.28 - bounce)
					if f.flight == Flight.SPECIE:
						y += 0.032
						rotation_basis = rotation_basis.slerp(Basis(Vector3.UP, a), smoothstep(0.0, 0.28, after))
					elif f.flight == Flight.EMBER or f.flight == Flight.DROP:
						extent *= 1.0 - smoothstep(0.0, 0.20, after)
					else:
						y += 0.11
						rotation_basis = rotation_basis.slerp(Basis(Vector3.UP, a) * Basis(Vector3.RIGHT, 1.34), smoothstep(0.0, 0.24, after))
			var tail := (1.0 - smoothstep(0.78, 1.0, s)) * smoothstep(0.0, 0.04, t)
			# A nonzero scale keeps normal transformation well-defined at birth.
			extent = (extent * tail).max(Vector3.ONE * 0.0002)
			var pose := Transform3D(rotation_basis.scaled_local(extent), Vector3(cos(a) * radius, y, sin(a) * radius))
			f.draw.set_instance_transform(f.slot, pose)


static func shatter(parent: Node3D, at: Vector3, kind: String, seed_value: int) -> void:
	if not is_instance_valid(parent) or not parent.is_inside_tree() or parent.is_queued_for_deletion() \
			or not at.is_finite() or not ENAMEL.has(kind):
		return
	# A chained keg can arrive on this very frame. Queued roots still hold a
	# slot until freed. Deleting a floor removes all of its draws immediately.
	var slot := ""
	for i in BURST_LIMIT:
		var key := "RelicShatter%d" % i
		if not parent.has_node(NodePath(key)):
			slot = key
			break
	if slot.is_empty():
		return
	_load_plate()
	var burst := Burst.new()
	burst.name = slot
	burst.rng.seed = seed_value
	burst.position = parent.to_local(at)
	parent.add_child(burst)
	var camera := parent.get_viewport().get_camera_3d()
	if camera != null:
		var eye := burst.to_local(camera.global_position)
		burst.eye_yaw = atan2(eye.x, eye.z)
	match kind:
		"powder_keg":
			burst.layer(_models["fx_stave_chip"], _plate, 9, Flight.SPLINTER)
			burst.layer(_models["fx_cinder"], _plate, 15, Flight.EMBER)
			burst.layer(_models["fx_smoke"], _plume, 7, Flight.PLUME)
		"life_font":
			burst.layer(_models["fx_life_rim"], _plate, 6, Flight.MASONRY)
			burst.layer(_models["fx_life_drop"], _plate, 16, Flight.DROP)
			burst.layer(_models["fx_leaf"], _plate, 12, Flight.BLOOM)
		"wind_font":
			burst.layer(_models["fx_wind_rim"], _plate, 6, Flight.MASONRY)
			burst.layer(_models["fx_wind_drop"], _plate, 14, Flight.DROP)
			burst.layer(_models["fx_gust"], _plate, 8, Flight.VANE)
		"guild_cache":
			burst.layer(_models["fx_mint"], _plate, 24, Flight.SPECIE)
			burst.layer(_models["fx_plate"], _plate, 6, Flight.MASONRY)
		"breach_seal":
			burst.layer(_models["fx_rift"], _plate, 1, Flight.IRIS)
			burst.layer(_models["fx_shale"], _plate, 16, Flight.FOLD)
	burst._process(0.0)
