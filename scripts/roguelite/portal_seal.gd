extends Node3D
## Solid cut metal. Both sides of the storm have their own outward-facing
## casting, so an asymmetric sign reads the same from either approach.
const GALLERY := preload("res://assets/props/gates/portal_seals.glb")
const ENCHANTMENT := preload("res://scripts/roguelite/portal_metal.gdshader")
static var _meshes: Dictionary[String, Mesh] = {}
static var _finishes: Dictionary[Color, ShaderMaterial] = {}

var _height: float
var _phase: float


static func _casting(id: String) -> Mesh:
	if _meshes.is_empty():
		var gallery := GALLERY.instantiate()
		for item: MeshInstance3D in gallery.get_children():
			_meshes[String(item.name).trim_prefix("Seal_")] = item.mesh
		gallery.free()
	return _meshes[id]


## The gate and reward galleries use the same four sheets of metal and crystal.
static func finish(mesh: Mesh, tint: Color) -> ShaderMaterial:
	if _finishes.has(tint): return _finishes[tint]
	var stock := mesh.surface_get_material(0) as BaseMaterial3D
	var metal := ShaderMaterial.new()
	metal.shader = ENCHANTMENT
	metal.set_shader_parameter("pigment", stock.albedo_texture)
	metal.set_shader_parameter("relief", stock.normal_texture)
	metal.set_shader_parameter("finish", (stock as ORMMaterial3D).orm_texture if stock is ORMMaterial3D \
		else (stock as StandardMaterial3D).roughness_texture)
	metal.set_shader_parameter("aura", tint)
	_finishes[tint] = metal
	return metal


func mount(parent: Node3D, label: String, id: String, at: Vector3, span: float, tint: Color) -> void:
	name = label
	position = at
	_height = at.y
	_phase = float(posmod(id.hash(), 628)) * 0.01
	scale = Vector3.ONE * span
	var mesh := _casting(id)
	var paint := finish(mesh, tint)
	var gap := mesh.get_aabb().size.z * 0.5 + 0.17
	for side: float in [1.0, -1.0]:
		var face := MeshInstance3D.new()
		face.name = "Front" if side > 0.0 else "Back"
		face.mesh = mesh
		face.material_override = paint
		face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		face.position.z = side * gap
		if side < 0.0: face.rotation.y = PI
		add_child(face)
	parent.add_child(self)


func _process(delta: float) -> void:
	if not is_visible_in_tree(): return
	_phase = fmod(_phase + delta, 10.0 * TAU)
	position.y = _height + scale.y * 0.038 * sin(_phase * 1.6)
	rotation = Vector3(0.075 * cos(_phase * 1.1), 0.21 * sin(_phase * 0.9), 0.026 * sin(_phase))
