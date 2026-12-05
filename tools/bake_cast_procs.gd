extends RefCounted
## Offline pages for the proc effects. Materials, clocks, contacts and fitted
## dimensions are instance state; none belongs to the bank key.
const AbilityFx = preload("res://scripts/ability_fx.gd")

static func bake(pages: Dictionary) -> void:
	pages[&"proc_shockwave_arc"] = AbilityFx.arc_ribbon_mesh(120.0, 26, 0.58, true)
	pages[&"proc_spiral_forward"] = _spiral(1.0)
	pages[&"proc_spiral_back"] = _spiral(-1.0)
	pages[&"proc_bomb_studs"] = _fitted(_studs(0.35), _studs(1.4))
	pages[&"proc_aura_notches"] = _notches()
	var disc := CylinderMesh.new()
	disc.bottom_radius = 1.0
	disc.top_radius = 1.0
	disc.height = 0.02
	disc.radial_segments = 28 # Keep this disc's original intermediate rings.
	pages[&"proc_aura_disc"] = _mesh(disc.get_mesh_arrays())
	pages[&"proc_aura_ring"] = _mesh(_torus(0.94, 1.0, 48, 6))
	pages[&"proc_ring"] = _mesh(_torus(0.9, 1.0, 24, 8))
	pages[&"proc_ring_min"] = _fitted(_torus(0.55 / 0.62, 1.0, 24, 8), _torus(0.9, 1.0, 24, 8))
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 12
	sphere.rings = 6
	pages[&"proc_sphere"] = _mesh(sphere.get_mesh_arrays())
	pages[&"proc_spike"] = _cylinder(0.12, 0.0, 1.0, 5)
	pages[&"proc_level_column"] = _cylinder(0.32, 0.62, 6.0, 10)
	var card := QuadMesh.new()
	card.size = Vector2.ONE * 2.0
	pages[&"proc_floor_card"] = _mesh(card.get_mesh_arrays())
	pages[&"proc_arc_blade"] = _box(Vector3(0.95, 0.04, 0.30))
	pages[&"proc_dagger_blade"] = _box(Vector3(0.06, 0.012, 0.34))
	pages[&"proc_dagger_grip"] = _box(Vector3(0.05, 0.03, 0.12))
	pages[&"proc_splinter_shaft"] = _box(Vector3(0.028, 0.028, 0.42))
	pages[&"proc_wave_middle"] = _box(Vector3(2.1, 0.16, 0.10))
	pages[&"proc_wave_tip"] = _box(Vector3(0.9, 0.10, 0.08))


static func _mesh(arrays: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Positions in these two recipes are affine in the fit parameter; normals,
## tangents, UVs and indices are constant. Store the absolute endpoint as a
## normalized blend shape. Both fits use the original one-surface material.
static func _fitted(base: Array, end: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	mesh.add_blend_shape(&"Fit")
	mesh.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_NORMALIZED
	var target := []
	target.resize(Mesh.ARRAY_MAX)
	for channel in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT]:
		target[channel] = end[channel]
	var shapes: Array[Array] = [target]
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, base, shapes)
	return mesh


static func _box(size: Vector3) -> ArrayMesh:
	var box := BoxMesh.new()
	box.size = size
	return _mesh(box.get_mesh_arrays())


static func _cylinder(bottom: float, top: float, height: float, sides: int) -> ArrayMesh:
	var cylinder := CylinderMesh.new()
	cylinder.bottom_radius = bottom
	cylinder.top_radius = top
	cylinder.height = height
	cylinder.radial_segments = sides
	cylinder.rings = 0
	return _mesh(cylinder.get_mesh_arrays())


static func _torus(inner: float, outer: float, rings: int, segments: int) -> Array:
	var torus := TorusMesh.new()
	torus.inner_radius = inner
	torus.outer_radius = outer
	torus.rings = rings
	torus.ring_segments = segments
	return torus.get_mesh_arrays()


## Fixed-size individual studs, translated radially as the collar opens.
static func _studs(radius: float) -> Array:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for index in 8:
		var angle := TAU * float(index) / 8.0
		var direction := Vector3(cos(angle), 0.0, sin(angle))
		var foot := direction * radius
		var half := Vector3(-direction.z, 0.0, direction.x) * 0.075
		var out := direction * 0.075
		var base := vertices.size()
		vertices.append(foot - half - out)
		vertices.append(foot + half - out)
		vertices.append(foot + half + out)
		vertices.append(foot - half + out)
		vertices.append(foot + direction * 0.02 + Vector3.UP * 0.24)
		for _corner in 5:
			normals.append(direction)
		for corner in 4:
			indices.append_array([base + corner, base + (corner + 1) % 4, base + 4])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays


## Unit-radius XZ trapezoids; the aura supplies the notch radius and spin.
static func _notches() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for index in 12:
		var angle := TAU * float(index) / 12.0
		var direction := Vector3(cos(angle), 0.0, sin(angle))
		var inner := direction * 0.86
		var half := Vector3(-direction.z, 0.0, direction.x) * 0.055
		var base := vertices.size()
		vertices.append(inner - half)
		vertices.append(inner + half)
		vertices.append(direction + half)
		vertices.append(direction - half)
		for _corner in 4:
			normals.append(Vector3.UP)
			colors.append(Color.WHITE)
		indices.append_array([base, base + 1, base + 2, base, base + 2, base + 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	return _mesh(arrays)


## Zero-intercept, unit-lift profile; proc_fx fits the lift AND translates
## the original 6 cm intercept with the opening tween.
static func _spiral(hand: float) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for index in 45:
		var t := float(index) / 44.0
		var angle := TAU * 1.35 * t * hand
		var direction := Vector3(cos(angle), 0.0, sin(angle))
		var radius := 0.18 + 0.82 * t
		var fade := pow(clampf(1.0 - t, 0.0, 1.0), 0.7)
		vertices.append(direction * radius + Vector3.UP * t)
		colors.append(Color(1.0, 1.0, 1.0, fade * 0.10))
		vertices.append(direction * radius + Vector3.UP * (t + 0.55 * (1.0 - t * 0.5)))
		colors.append(Color(1.0, 1.0, 1.0, fade * 0.85))
	for index in 44:
		var base := index * 2
		indices.append_array([base, base + 1, base + 2, base + 1, base + 3, base + 2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	return _mesh(arrays)
