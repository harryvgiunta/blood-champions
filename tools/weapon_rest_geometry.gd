extends RefCounted
## Read the rigid geometry the renderer was actually given, not an assumed
## tip height (a bow's curved limbs are a MultiMesh and shields have width).
static func _vertices(mesh: Mesh, xf: Transform3D, points: PackedVector3Array) -> void:
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		if arrays.size() == Mesh.ARRAY_MAX and arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array:
			points.append_array(xf * (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array))

static func bounds(prop: Node3D, floor_y: float, palm: Vector3) -> Dictionary:
	var points := PackedVector3Array()
	var inv := prop.global_transform.affine_inverse()
	for node in [prop] + prop.find_children("*", "GeometryInstance3D", true, false):
		if not node.is_visible_in_tree(): continue
		var xf: Transform3D = inv * node.global_transform
		if node is MeshInstance3D and node.mesh:
			_vertices(node.mesh, xf, points)
		elif node is MultiMeshInstance3D and node.multimesh and node.multimesh.mesh:
			var multi: MultiMesh = node.multimesh
			var count := multi.visible_instance_count if multi.visible_instance_count >= 0 else multi.instance_count
			for i in count:
				_vertices(multi.mesh, xf * multi.get_instance_transform(i), points)
	if points.is_empty(): return {}
	var shape := AABB(points[0], Vector3.ZERO)
	var low := INF
	var nearest := INF
	var transform := prop.global_transform
	for vertex in points:
		shape = shape.expand(vertex)
		var world := transform * vertex
		low = minf(low, world.y)
		nearest = minf(nearest, world.distance_squared_to(palm))
	var scale_m := transform.basis.get_scale()
	return {"vertices": points.size(), "span_local_m": shape.size.length(),
		"mesh_scale": [scale_m.x, scale_m.y, scale_m.z],
		"floor_m": low - floor_y, "nearest_vertex_to_palm_m": sqrt(nearest)}
