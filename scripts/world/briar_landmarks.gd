extends RefCounted
## The windthrow oak. One side of the stool has torn away; the surviving side
## has grown nearly sideways over the stone that held its roots. All the wood,
## leaves, moss and stone are one opaque, static surface.

const PAINT := preload("res://scripts/world/shaders/briar_landmark.gdshader")
const PIGMENT := preload("res://assets/world/textures/terrain_noise.png")
const BARK := Color("897d69")
const BLEACHED := Color("b0a78b")
const HEART := Color("cbab79")
const MOSS := Color("858b4e")
const LEAF := Color("acaa57")
const COPPER := Color("c29546")

# Only the current run's local mesh and its final RNG draw. The lift and the
# radius affect placement, not geometry; no stage node is retained.
static var _last_seed: int
static var _mesh: ArrayMesh
static var _bearing: float

class Batch:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var colours := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()

	func finish(mat: Material) -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = points
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colours
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, mat)
		return mesh


static func plant(stage: Node3D, radius: float, seed_value: int, pace: Callable = Callable()) -> void:
	if _mesh == null or seed_value != _last_seed:
		await _grow(seed_value, pace)
	var oak := MeshInstance3D.new()
	oak.name = "BriarWindthrow"
	oak.mesh = _mesh
	# Entry is (0, .62r) facing -Z. Local X is tangent to the rim.
	oak.rotation.y = -_bearing
	oak.position = Vector3(sin(_bearing), 0.0, -cos(_bearing)) * (radius + 6.1)
	stage.add_child(oak)


static func _grow(seed_value: int, pace: Callable) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ 0x42524941
	var st := Batch.new()
	var mat := ShaderMaterial.new()
	mat.shader = PAINT
	mat.set_shader_parameter(&"pigment", PIGMENT)

	_old_oak(st)
	# A single granite erratic split into three faces. The oak roots clasp the
	# biggest piece; moss takes the sloping tops rather than a floating decal.
	_erratic(st, rng, Vector3(1.9, -0.3, 0.9), Vector3(3.6, 2.7, 2.0))
	_erratic(st, rng, Vector3(5.5, -0.3, -0.1), Vector3(2.3, 1.7, 1.6))
	_erratic(st, rng, Vector3(-6.7, -0.3, 0.5), Vector3(2.8, 1.8, 1.9))
	if pace.is_valid():
		await pace.call()

	# Crown masses stay at the ends of surviving boughs, not a sphere around
	# the trunk. The split spear of bare wood between them stays sky-backed.
	_crown(st, rng, Vector3(9.9, 15.7, 0.0), 4.4, LEAF)
	if pace.is_valid():
		await pace.call()
	_crown(st, rng, Vector3(6.4, 18.4, -1.3), 3.5, COPPER)
	if pace.is_valid():
		await pace.call()
	_crown(st, rng, Vector3(1.6, 21.6, -1.1), 3.2, LEAF)
	if pace.is_valid():
		await pace.call()
	_crown(st, rng, Vector3(-6.8, 12.0, 0.4), 2.9, LEAF.darkened(0.10))
	if pace.is_valid():
		await pace.call()
	for foot: Vector3 in [Vector3(-6.3, 0.03, 2.1), Vector3(3.8, 0.04, 2.4)]:
		for j in 7:
			var a := j * TAU / 7.0 + rng.randf_range(-0.18, 0.18)
			_spray(st, foot, Vector3(cos(a), 0.75, sin(a)), rng.randf_range(1.2, 2.0),
				Color("839652"))

	_mesh = st.finish(mat)
	_bearing = 0.31 + rng.randf_range(-0.025, 0.025)
	_last_seed = seed_value


static func _old_oak(st: Batch) -> void:
	# Each Vector4 is (centre x, y, z, radius), in metres. Buttresses and limbs
	# start inside their parent; torn limbs taper to irregular shards.
	_limb(st, [Vector4(-3.8,-0.7,0,2.9), Vector4(-4.1,2.6,0.2,2.2),
		Vector4(-3.1,6.6,-0.2,1.9), Vector4(-1.7,9.0,-0.5,1.55),
		Vector4(1.8,10.7,-0.7,1.45), Vector4(5.5,11.4,0.1,1.1),
		Vector4(8.7,13.5,0.4,0.76), Vector4(9.9,15.7,0,0.35)], 13, BARK)
	_limb(st, [Vector4(-3.4,5.9,-0.3,1.55), Vector4(-4.1,9.5,-0.7,1.19),
		Vector4(-5.8,12.8,-1.4,0.95), Vector4(-5.6,16.0,-1.6,0.68),
		Vector4(-7.0,18.3,-1.3,0.46), Vector4(-7.6,20.6,-1.4,0.08)], 9, BLEACHED)
	_limb(st, [Vector4(-5.65,15.4,-1.35,0.55), Vector4(-4.8,17.9,-1.35,0.32),
		Vector4(-4.6,20.0,-1.2,0.04)], 6, HEART)
	_limb(st, [Vector4(-3.6,8.7,-0.4,0.8), Vector4(-5.4,10.2,0.3,0.65),
		Vector4(-6.8,12.0,0.4,0.24)], 7, BARK)
	_limb(st, [Vector4(1.3,10.3,-0.9,1.0), Vector4(2.5,13.0,-1.4,0.84),
		Vector4(1.4,16.5,-1.5,0.65), Vector4(0.5,19.2,-1.3,0.48),
		Vector4(1.6,21.6,-1.1,0.24)], 9, BARK)
	_limb(st, [Vector4(2.1,13.5,-1.45,0.69), Vector4(4.6,15.1,-2.0,0.57),
		Vector4(5.2,17.1,-1.8,0.40), Vector4(6.4,18.4,-1.3,0.22)], 7, BLEACHED)
	_limb(st, [Vector4(-3.9,3.8,0.2,1.33), Vector4(-2,2.3,1.1,0.98),
		Vector4(0.7,2.6,1.2,0.69), Vector4(3.9,1.8,1.7,0.49),
		Vector4(5.7,0.4,1.9,0.30), Vector4(8.2,-0.15,2.1,0.10)], 9, BARK)
	_limb(st, [Vector4(-3.9,3.6,0.3,1.26), Vector4(-5.1,1.5,1.0,0.88),
		Vector4(-7.8,0.9,1.2,0.55), Vector4(-9.8,-0.1,1.9,0.18)], 8, BARK)
	_limb(st, [Vector4(-3.5,3.2,-0.3,1.23), Vector4(-1.9,1.3,-1.5,0.83),
		Vector4(0.6,0.45,-2.5,0.51), Vector4(3.9,-0.2,-3.1,0.12)], 8, BARK)


static func _centre(k: Vector4) -> Vector3:
	return Vector3(k.x, k.y, k.z)


static func _limb(st: Batch, knots: Array[Vector4], sides: int, tint: Color) -> void:
	var start := st.points.size()
	var run := 0.0
	for j in knots.size():
		var p := _centre(knots[j])
		var prev := _centre(knots[maxi(0, j - 1)])
		var axis := (_centre(knots[mini(j + 1, knots.size() - 1)]) - prev).normalized()
		var across := Vector3.BACK.slide(axis).normalized()
		var around := axis.cross(across)
		run += p.distance_to(prev)
		for i in range(sides + 1):
			var a := TAU * float(i % sides) / float(sides)
			var twist := a + 0.08 * j
			var n := across * cos(twist) + around * sin(twist)
			var flute := 0.09 * sin(5.0 * a + 0.3 * j) + 0.045 * cos(3.0 * a - 0.4 * j)
			var point := p + n * knots[j].w * (1.0 + flute)
			var hue := tint.darkened(0.10 - flute * 0.7)
			# Moss follows the top of an elbow, not the vertical sides of the bole.
			hue = hue.lerp(MOSS, smoothstep(0.3, 0.85, n.y) * 0.84)
			_vertex(st, point, n, hue, Vector2(float(i) / sides * 4.0, run * 0.09))
			if i < sides and j > 0:
				var high := start + j * (sides + 1) + i
				var low := high - sides - 1
				_indices(st, low, high, low + 1)
				_indices(st, low + 1, high, high + 1)
	# Close the exposed end with pale end grain.
	var rim := start + (knots.size() - 1) * (sides + 1)
	var end := st.points.size()
	var tip := _centre(knots[-1])
	_vertex(st, tip, (tip - _centre(knots[-2])).normalized(), HEART, Vector2.ZERO)
	for i in sides:
		_indices(st, end, rim + i + 1, rim + i)


static func _erratic(st: Batch, rng: RandomNumberGenerator, base: Vector3, size: Vector3) -> void:
	var heel := PackedVector3Array()
	var belly := PackedVector3Array()
	var ledge := PackedVector3Array()
	var crest := base + Vector3(-size.x * 0.14, size.y, -size.z * 0.2)
	var stone := Color("818987")
	for i in 8:
		var a := TAU * i / 8.0 + rng.randf_range(-0.16, 0.16)
		var out := Vector3(sin(a) * size.x, 0.0, cos(a) * size.z) * rng.randf_range(0.88, 1.06)
		heel.append(base + out * 0.78)
		belly.append(base + out + Vector3.UP * size.y * rng.randf_range(0.23, 0.45))
		ledge.append(crest + out * rng.randf_range(0.55, 0.8) - Vector3.UP * size.y * rng.randf_range(0.09, 0.25))
	for i in 8:
		var k := (i + 1) % 8
		var cheek := stone.darkened(rng.randf_range(0.0, 0.12))
		_face(st, heel[i], belly[i], heel[k], cheek)
		_face(st, heel[k], belly[i], belly[k], cheek)
		_face(st, belly[i], ledge[i], belly[k], cheek)
		_face(st, belly[k], ledge[i], ledge[k], cheek.lerp(MOSS, 0.32))
		_face(st, ledge[i], crest, ledge[k], MOSS.lerp(cheek, rng.randf_range(0.15, 0.48)))


static func _crown(st: Batch, rng: RandomNumberGenerator, hub: Vector3, reach: float, tint: Color) -> void:
	# Wide, overlapping pinnate sprays make a ragged low crown. Alternate high
	# and low leaders so daylight breaks through at the outer edge.
	var phase := rng.randf_range(0.0, TAU)
	for i in 12:
		var a := i * TAU / 12.0 + phase + rng.randf_range(-0.1, 0.1)
		var dir := Vector3(cos(a), rng.randf_range(0.3, 0.65) + 0.65 * (i % 2), sin(a))
		_spray(st, hub, dir, reach * rng.randf_range(0.84, 1.16), tint.darkened(rng.randf_range(0.0, 0.19)))


static func _spray(st: Batch, foot: Vector3, direction: Vector3, length: float, tint: Color) -> void:
	var dir := direction.normalized()
	var wing := dir.cross(Vector3.UP).normalized()
	var tip := foot + dir * length
	var bow := Vector3.UP * (length * 0.16)
	var elbow := foot.lerp(tip, 0.5) + bow
	_limb(st, [Vector4(foot.x, foot.y, foot.z, length * 0.055),
		Vector4(elbow.x, elbow.y, elbow.z, length * 0.035),
		Vector4(tip.x, tip.y, tip.z, length * 0.009)], 5, BARK)
	for i in 5:
		var t := 0.17 + i * 0.17
		var root := foot.lerp(elbow, 2.0 * t) if t < 0.5 else elbow.lerp(tip, 2.0 * t - 1.0)
		for side: float in [-1.0, 1.0]:
			var vein := (wing * side * (1.0 - t * 0.6) + dir * 0.65).normalized() * length * (0.53 - t * 0.20)
			var flank := Vector3.UP.cross(vein).normalized() * length * (0.12 - t * 0.045)
			var mid := root + vein * 0.54
			var ridge := mid + Vector3.UP * length * 0.095
			var end := root + vein - Vector3.UP * length * 0.05
			var right := mid + flank
			var left := mid - flank
			# Thin solid folded blade: one warm face beside one cooler face. The
			# underside matters from the low shoulder camera.
			_face(st, root, ridge, left, tint)
			_face(st, left, ridge, end, tint)
			_face(st, root, right, ridge, tint.darkened(0.12))
			_face(st, ridge, right, end, tint.darkened(0.12))
			_face(st, root, left, end, tint.darkened(0.19))
			_face(st, root, end, right, tint.darkened(0.19))


# All facets are wound clockwise when seen from outside (Godot front face).
static func _face(st: Batch, a: Vector3, b: Vector3, c: Vector3, tint: Color) -> void:
	var n := (c - a).cross(b - a).normalized()
	var start := st.points.size()
	for p: Vector3 in [a, b, c]:
		_vertex(st, p, n, tint, Vector2(p.x + p.z * 0.51, p.y + p.z * 0.73) * 0.34)
	_indices(st, start, start + 1, start + 2)


static func _vertex(st: Batch, point: Vector3, n: Vector3, tint: Color, uv: Vector2) -> void:
	st.points.append(point)
	st.normals.append(n)
	st.colours.append(tint)
	st.uvs.append(uv)


static func _indices(st: Batch, a: int, b: int, c: int) -> void:
	st.indices.append(a)
	st.indices.append(b)
	st.indices.append(c)
