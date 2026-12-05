extends RefCounted
## A stand-local ward. The caller owns the returned node, not its shared mesh
## or palette material; hide/remove the node without redressing the exhibit.

const PLASMA := preload("res://scripts/warband/armory_plasma.gdshader")
const NOISE := preload("res://assets/world/textures/terrain_noise.png")
const SIDES := 24
# (radius, height): full shoulders beside the steel, a rising vault above it.
const RINGS := [Vector2(.99, -.50), Vector2(1.01, -.42), Vector2(1.0, .18),
	Vector2(.99, .30), Vector2(.93, .37), Vector2(.76, .43), Vector2(.48, .475)]
static var _mesh: ArrayMesh
static var _palette: Dictionary[Color, ShaderMaterial] = {}


## bounds must be in the same local space as the returned node's parent.
static func shell(bounds: AABB, tint: Color) -> MeshInstance3D:
	if _mesh == null:
		_mesh = _build_mesh()
	if not _palette.has(tint):
		var mat := ShaderMaterial.new()
		mat.shader = PLASMA
		mat.set_shader_parameter(&"mist", NOISE)
		mat.set_shader_parameter(&"tint", tint)
		_palette[tint] = mat
	var field := MeshInstance3D.new()
	field.name = "PlasmaShell"
	field.mesh = _mesh
	field.material_override = _palette[tint]
	field.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	field.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var box := bounds.abs()
	# At 45 degrees the fourth-power oval has x = z = .841 of the
	# radius. The 1.23 fit contains even the four corners at the shoulder.
	var height := maxf(.44, (box.size.y + .045) / .80)
	field.scale = Vector3(maxf(.24, box.size.x * .615 + .055), height,
		maxf(.19, box.size.z * .615 + .055))
	field.position = box.get_center()
	field.position.y = box.position.y - .018 + height * .5
	return field


static func _build_mesh() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var heel := RINGS.size() * SIDES
	var crown := heel + 1
	for j in RINGS.size():
		var ring: Vector2 = RINGS[j]
		var prev: Vector2 = RINGS[maxi(0, j - 1)]
		var next: Vector2 = RINGS[j + 1] if j + 1 < RINGS.size() else Vector2(0, .5)
		var slope := (next.x - prev.x) / (next.y - prev.y)
		for i in SIDES:
			var a := TAU * i / SIDES
			var x := signf(cos(a)) * sqrt(absf(cos(a)))
			var z := signf(sin(a)) * sqrt(absf(sin(a)))
			vertices.append(Vector3(ring.x * x, ring.y, ring.x * z))
			# Gradient of x^4 + z^4 = radius(y)^4, before instance scale.
			normals.append(Vector3(x*x*x, -slope, z*z*z).normalized())
			var here := j * SIDES + i
			var around := j * SIDES + (i + 1) % SIDES
			# Clockwise from outside. Reuse the first vertex across the seam.
			if j == 0:
				indices.append_array(PackedInt32Array([heel, around, here]))
			if j + 1 < RINGS.size():
				indices.append_array(PackedInt32Array([here, around, here + SIDES,
					around, around + SIDES, here + SIDES]))
			else:
				indices.append_array(PackedInt32Array([crown, here, around]))
	vertices.append(Vector3(0, -.50, 0))
	normals.append(Vector3.DOWN)
	vertices.append(Vector3(0, .50, 0))
	normals.append(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
