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

const LAYERS := {
	"powder_keg": [["stave_chip", 9, Flight.SPLINTER], ["cinder", 15, Flight.EMBER], ["smoke", 7, Flight.PLUME]],
	"life_font": [["life_rim", 6, Flight.MASONRY], ["life_drop", 16, Flight.DROP], ["leaf", 12, Flight.BLOOM]],
	"wind_font": [["wind_rim", 6, Flight.MASONRY], ["wind_drop", 14, Flight.DROP], ["gust", 8, Flight.VANE]],
	"guild_cache": [["mint", 24, Flight.SPECIE], ["plate", 6, Flight.MASONRY]],
	"breach_seal": [["rift", 1, Flight.IRIS], ["shale", 16, Flight.FOLD]],
}
static var _models: Dictionary = {}  # Mesh resources only; no stage refs.
static var _intact: Dictionary = {}
static var _layers: Dictionary = {}
static var _plate: ShaderMaterial


class RelicMesh extends MultiMeshInstance3D:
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
	sheet.free()


## Original PBR mesh for non-combat displays; does not prepare a burst batch.
static func specimen_mesh(kind: String) -> Mesh:
	if not ENAMEL.has(kind): return null
	_load_plate()
	return _models[kind]


## Compile/use the same instanced ink path for the standing vessel as for its
## debris. Buffers belong to the five designs, never to the individual kill.
static func _prepare(kind: String) -> void:
	if _intact.has(kind):
		return
	_load_plate()
	var vessel := _batch(_models[kind], 1, -1)
	_intact[kind] = vessel
	var batches: Array[MultiMesh] = []
	for layer: Array in LAYERS[kind]:
		batches.append(_batch(_models["fx_" + str(layer[0])], layer[1], layer[2]))
	_layers[kind] = batches


static func _batch(mesh: Mesh, count: int, mode: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	# Compatibility packs colour and custom data into the same instanced
	# attribute. Its shader multiplies COLOR_0 by that colour even when only
	# custom data was requested. Supply the neutral multiplier explicitly.
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = count
	mm.custom_aabb = mesh.get_aabb() if mode < 0 else AABB(Vector3(-7, -0.6, -7), Vector3(14, 5.8, 14))
	var rng := RandomNumberGenerator.new()
	rng.seed = 61027 + mode
	var offset := rng.randf()
	for i in count:
		mm.set_instance_transform(i, Transform3D.IDENTITY)
		mm.set_instance_color(i, Color.WHITE)
		mm.set_instance_custom_data(i, Color(mode, offset + (i + rng.randf_range(-0.19, 0.19)) / count,
			rng.randf(), rng.randf()))
	return mm


static func mount(parent: Node3D, kind: String, seed_value: int) -> Node3D:
	if not is_instance_valid(parent) or not ENAMEL.has(kind):
		return null
	_prepare(kind)
	var model := RelicMesh.new()
	model.name = "Relic_" + kind
	model.multimesh = _intact[kind]
	# A live prop owns four uniforms, NOT its maps or arrays. In particular,
	# another full-health vessel in the same room never inherits its cracks.
	var local := _plate.duplicate(false) as ShaderMaterial
	local.set_shader_parameter(&"seam_ink", ENAMEL[kind])
	local.set_shader_parameter(&"signature", float(posmod(seed_value, 997)) / 997.0 * TAU)
	local.set_shader_parameter(&"crown_height", model.multimesh.custom_aabb.size.y)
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

static func shatter_pool() -> Shatters:
	_load_plate()
	var pool := Shatters.new()
	pool.plate = _plate
	pool.layers = _layers
	return pool


## The floor owns at most eight sets of three draw handles. One uniform clock
## runs all the authored flights in a burst; no allocations, per-piece transforms
## or rendering-server buffer uploads on a lethal hit or the following frames.
class Burst extends Node3D:
	var ink: ShaderMaterial
	var age := -1.0
	var draws: Array[MultiMeshInstance3D] = []

	func _ready() -> void:
		# The caller allocated this slot's one private clock before adding it.
		for i in 3:
			var draw := MultiMeshInstance3D.new()
			draw.material_override = ink
			draw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(draw)
			draws.append(draw)
		hide()
		set_process(false)

	func play(at: Vector3, layers: Array, iris: bool, seed_value: int) -> void:
		global_position = at
		for i in draws.size():
			draws[i].multimesh = layers[i] if i < layers.size() else null
		ink.set_shader_parameter(&"signature", float(posmod(seed_value, 997)) / 997.0 * TAU)
		var camera := get_viewport().get_camera_3d()
		if iris:
			var eye := to_local(camera.global_position) if camera != null else Vector3.BACK
			ink.set_shader_parameter(&"eye_yaw", atan2(eye.x, eye.z))
		age = 0.0
		ink.set_shader_parameter(&"flight_age", age)
		show()
		set_process(true)

	func _process(delta: float) -> void:
		age += delta
		if age < LIFETIME:
			ink.set_shader_parameter(&"flight_age", age)
		else:
			age = -1.0
			hide()
			set_process(false)


class Shatters extends Node3D:
	var slots: Array[Burst] = []
	var plate: ShaderMaterial
	var layers: Dictionary

	## Called after mounting each intact vessel, on either peer. A small floor
	## never needs more slots than it has relics. Floor teardown owns all draws.
	func reserve() -> void:
		if slots.size() < BURST_LIMIT:
			var burst := Burst.new()
			burst.ink = plate.duplicate(false) as ShaderMaterial
			add_child(burst)
			slots.append(burst)

	func play(at: Vector3, kind: String, seed_value: int) -> void:
		for slot in slots:
			if slot.age < 0.0:
				slot.play(at, layers[kind], kind == "breach_seal", seed_value)
				return
