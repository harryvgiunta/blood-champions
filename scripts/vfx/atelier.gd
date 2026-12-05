extends RefCounted
## The shared vertex data is resident before the first live cue. No gameplay
## lookup may run a sculptor, perform I/O or generate an upload from arrays.
const BANK := preload("res://assets/vfx/cast_meshes.res")
static var _meshes: Dictionary = BANK.get_meta(&"meshes")

static func mesh(key: StringName) -> ArrayMesh:
	return _meshes[key]

## Offline only: tools/bake_cast_meshes.gd serializes each finished stroke.
static func sculpt(draw: Callable) -> ArrayMesh:
	var pen := Pen.new()
	draw.call(pen)
	return pen.finish()

## A finite, world-placed impression. Never move the caster, run a collision
## query or invent a contact. Only the caller-supplied private paint is clocked.
static func flash(parent: Node3D, at: Transform3D, surface: Mesh, mat: ShaderMaterial, seconds: float) -> MeshInstance3D:
	var mark := MeshInstance3D.new()
	mark.mesh = surface
	mark.material_override = mat
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mat.set_shader_parameter(&"phase", 0.0)
	parent.add_child(mark)
	mark.global_transform = at
	var clock := mark.create_tween()
	clock.tween_property(mat, "shader_parameter/phase", 1.0, maxf(seconds, 0.0167))
	clock.tween_callback(mark.queue_free)
	return mark

class Pen extends RefCounted:
	var _p := PackedVector3Array()
	var _n := PackedVector3Array()
	var _uv := PackedVector2Array()
	var _uv2 := PackedVector2Array()
	var _c := PackedColorArray()
	var _i := PackedInt32Array()

	func _vertex(p: Vector3, n: Vector3, uv: Vector2, ink: Color, timing: Vector2) -> void:
		_p.append(p)
		_n.append(n)
		_uv.append(uv)
		_uv2.append(timing)
		_c.append(ink)

	# Artist-defined front = (b-a) cross (c-a); Godot's front is clockwise.
	func _triangle(a: int, b: int, c: int) -> void:
		_i.append(a)
		_i.append(c)
		_i.append(b)

	func tri(a: Vector3, b: Vector3, c: Vector3, ink: Color, timing := Vector2.ZERO) -> void:
		var normal := (b - a).cross(c - a).normalized()
		if normal.is_zero_approx(): return
		var k := _p.size()
		_vertex(a, normal, Vector2.ZERO, ink, timing)
		_vertex(b, normal, Vector2.RIGHT, ink, timing)
		_vertex(c, normal, Vector2(0.5, 1.0), ink, timing)
		_triangle(k, k + 1, k + 2)

	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, ink: Color, timing := Vector2.ZERO) -> void:
		var normal := (c - a).cross(d - b).normalized()
		if normal.is_zero_approx(): return
		var k := _p.size()
		_vertex(a, normal, Vector2.ZERO, ink, timing)
		_vertex(b, normal, Vector2.RIGHT, ink, timing)
		_vertex(c, normal, Vector2.ONE, ink, timing)
		_vertex(d, normal, Vector2.DOWN, ink, timing)
		_triangle(k, k + 1, k + 2)
		_triangle(k, k + 2, k + 3)

	func _tangent(path: PackedVector3Array, k: int) -> Vector3:
		var tangent := path[mini(k + 1, path.size() - 1)] - path[maxi(k - 1, 0)]
		if tangent.length_squared() < 1e-12:
			tangent = path[k] - path[maxi(0, k - 1)]
		return tangent.normalized() if tangent.length_squared() > 1e-12 else Vector3.UP

	func _perpendicular(tangent: Vector3) -> Vector3:
		return tangent.cross(Vector3.UP if absf(tangent.y) < 0.8 else Vector3.FORWARD).normalized()

	func ribbon(points: PackedVector3Array, widths: PackedFloat32Array, normal: Vector3,
			ink: Color, timing := Vector2.ZERO) -> void:
		assert(not widths.is_empty() and (widths.size() == 1 or widths.size() == points.size()))
		if points.size() < 2: return
		var k := _p.size()
		var last_side := Vector3.ZERO
		for j in points.size():
			var tangent := _tangent(points, j)
			var side := normal.cross(tangent)
			if side.length_squared() < 1e-8:
				side = last_side.slide(tangent)
			if side.length_squared() < 1e-8:
				side = _perpendicular(tangent)
			side = side.normalized()
			if j > 0 and last_side.dot(side) < 0.0: side = -side
			last_side = side
			var facing := tangent.cross(side).normalized()
			side *= widths[0 if widths.size() == 1 else j] * 0.5
			var u := float(j) / (points.size() - 1)
			_vertex(points[j] - side, facing, Vector2(u, 0), ink, timing)
			_vertex(points[j] + side, facing, Vector2(u, 1), ink, timing)
			if j > 0:
				var b := k + (j - 1) * 2
				_triangle(b, b + 2, b + 1)
				_triangle(b + 1, b + 2, b + 3)

	func tube(points: PackedVector3Array, radii: PackedFloat32Array, sides: int,
			ink: Color, timing := Vector2.ZERO) -> void:
		assert(not radii.is_empty() and (radii.size() == 1 or radii.size() == points.size()))
		if points.size() < 2 or sides < 3: return
		var k := _p.size()
		var right := _perpendicular(_tangent(points, 0))
		# Parallel-transport the ring frame through the stroke instead of
		# switching world-up at a bend (which would flip the UV seam).
		for j in points.size():
			var tangent := _tangent(points, j)
			right = right.slide(tangent).normalized()
			if right.is_zero_approx(): right = _perpendicular(tangent)
			var up := tangent.cross(right)
			var radius := radii[0 if radii.size() == 1 else j]
			for s in sides + 1:
				var v := float(s) / sides
				var n := right * cos(TAU * v) + up * sin(TAU * v)
				_vertex(points[j] + n * radius, n, Vector2(float(j) / (points.size() - 1), v), ink, timing)
				if j > 0 and s > 0:
					var b := k + (j - 1) * (sides + 1) + s - 1
					_triangle(b, b + 1, b + sides + 1)
					_triangle(b + 1, b + sides + 2, b + sides + 1)

	## A solid from corresponding perimeter samples. Supply the rings along the
	## axis, wound consistently in either direction, without a duplicate seam.
	## Caps are flat fans (their centre must see the whole perimeter).
	func loft(rings: Array[PackedVector3Array], ink: Color, timing := Vector2.ZERO, caps := true) -> void:
		if rings.size() < 2 or rings[0].size() < 3: return
		var sides := rings[0].size()
		var last := rings.size() - 1
		var centres := PackedVector3Array()
		for ring in rings:
			assert(ring.size() == sides, "Loft perimeter count changes along the shape")
			var centre := Vector3.ZERO
			for p in ring: centre += p
			centres.append(centre / sides)
		# Determine handedness at the best-conditioned section, not at a pinched tip.
		var winding := 0.0
		for j in rings.size():
			var area := Vector3.ZERO
			for s in sides:
				area += (rings[j][s] - centres[j]).cross(rings[j][(s + 1) % sides] - centres[j])
			var signed_area := area.dot(_tangent(centres, j))
			if absf(signed_area) > absf(winding): winding = signed_area
		var orient := -1.0 if winding < 0.0 else 1.0
		var start := _p.size()
		var stride := sides + 1
		for j in rings.size():
			for s in stride:
				var slot := s % sides
				var around := rings[j][(slot + 1) % sides] - rings[j][(slot + sides - 1) % sides]
				var along := rings[mini(j + 1, last)][slot] - rings[maxi(j - 1, 0)][slot]
				var n := around.cross(along).normalized() * orient
				if n.is_zero_approx(): n = _tangent(centres, j) * (-1.0 if j == 0 else 1.0)
				_vertex(rings[j][slot], n, Vector2(float(j) / last, float(s) / sides), ink, timing)
				if j == last or s == sides: continue
				var a := start + j * stride + s
				if winding >= 0.0:
					_triangle(a, a + 1, a + stride)
					_triangle(a + 1, a + stride + 1, a + stride)
				else:
					_triangle(a, a + stride, a + 1)
					_triangle(a + 1, a + stride, a + stride + 1)
		if not caps: return
		for end in 2:
			var j := 0 if end == 0 else last
			var area := Vector3.ZERO
			for s in sides:
				area += (rings[j][s] - centres[j]).cross(rings[j][(s + 1) % sides] - centres[j])
			if area.length_squared() < 1e-20: continue
			var reverse := (winding < 0.0) != (end == 0)
			var n := area.normalized() * (-1.0 if reverse else 1.0)
			var k := _p.size()
			_vertex(centres[j], n, Vector2(0.5, 0.5), ink, timing)
			for s in sides:
				var theta := TAU * float(s) / sides
				_vertex(rings[j][s], n, Vector2(0.5, 0.5) + 0.5 * Vector2(cos(theta), sin(theta)), ink, timing)
				var a := k + 1 + s
				var b := k + 1 + (s + 1) % sides
				_triangle(k, b if reverse else a, a if reverse else b)

	func finish() -> ArrayMesh:
		assert(not _i.is_empty(), "An authored effect needs drawable geometry")
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _p
		arrays[Mesh.ARRAY_NORMAL] = _n
		arrays[Mesh.ARRAY_TEX_UV] = _uv
		arrays[Mesh.ARRAY_TEX_UV2] = _uv2
		arrays[Mesh.ARRAY_COLOR] = _c
		arrays[Mesh.ARRAY_INDEX] = _i
		var made := ArrayMesh.new()
		made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return made
