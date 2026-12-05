extends RefCounted
## Topology selection is independent of pose. A selected surface contains only
## the referenced corners, in first-use order, and can be posed like a whole one.


static func select(row: Dictionary, mask: PackedByteArray) -> Dictionary:
	var all_owned: bool = row.full
	var any := false
	for bind: int in row.used:
		if bind >= 0 and bind < mask.size() and mask[bind] != 0:
			any = true
		else:
			all_owned = false
	if all_owned and any:
		return row
	if not any:
		return {}
	var src: Array = row.source
	var vertices: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
	var share := PackedFloat32Array()
	share.resize(vertices.size())
	var offsets: PackedInt32Array = row.offsets
	var binds: PackedInt32Array = row.binds
	var weights: PackedFloat32Array = row.weights
	for i in vertices.size():
		var w := 0.0
		for k in range(offsets[i], offsets[i + 1]):
			var b := binds[k]
			if b >= 0 and b < mask.size() and mask[b] != 0:
				w += weights[k]
		share[i] = w
	var order: PackedInt32Array
	if src[Mesh.ARRAY_INDEX] != null:
		order = src[Mesh.ARRAY_INDEX]
	var count := vertices.size() if order.is_empty() else order.size()
	var faces := PackedInt32Array()
	var ids := PackedInt32Array()
	var remap := PackedInt32Array()
	remap.resize(vertices.size())
	remap.fill(-1)
	for i in range(0, count - 2, 3):
		var a := i if order.is_empty() else order[i]
		var b := i + 1 if order.is_empty() else order[i + 1]
		var c := i + 2 if order.is_empty() else order[i + 2]
		if share[a] + share[b] + share[c] < 1.5:
			continue
		for k in range(i, i + 3):
			var v := k if order.is_empty() else order[k]
			if remap[v] < 0:
				remap[v] = ids.size()
				ids.append(v)
			faces.append(remap[v])
	if faces.is_empty():
		return {}
	return subset(row, ids, faces)


## Gather immutable inputs together, including CSR skin weights, not a corpse
## shape. The same ownership mask on two victims still consumes two palettes.
static func subset(row: Dictionary, ids: PackedInt32Array, faces: PackedInt32Array) -> Dictionary:
	var src: Array = row.source
	var dst := []
	dst.resize(Mesh.ARRAY_MAX)
	dst[Mesh.ARRAY_INDEX] = faces
	for channel in range(Mesh.ARRAY_VERTEX, Mesh.ARRAY_CUSTOM3 + 1):
		var input = src[channel]
		if input == null:
			continue
		var output = input.slice(0, 0)
		var lanes: int = input.size() / src[Mesh.ARRAY_VERTEX].size()
		if lanes > 1:
			output.resize(ids.size() * lanes)
			for i in ids.size():
				var k := ids[i] * lanes
				for axis in lanes:
					output[i * lanes + axis] = input[k + axis]
		else:
			output.resize(ids.size())
			for i in ids.size():
				output[i] = input[ids[i]]
		dst[channel] = output
	var starts: PackedInt32Array = row.offsets
	var joints: PackedInt32Array = row.binds
	var influences: PackedFloat32Array = row.weights
	var offsets := PackedInt32Array()
	var binds := PackedInt32Array()
	var weights := PackedFloat32Array()
	offsets.resize(ids.size() + 1)
	for i in ids.size():
		var id := ids[i]
		for k in range(starts[id], starts[id + 1]):
			binds.append(joints[k])
			weights.append(influences[k])
		offsets[i + 1] = binds.size()
	return {"source": dst, "offsets": offsets, "binds": binds, "weights": weights, "rigid": row.rigid}


## A packed rigid surface in the piece's coordinate system. The common affine
## transform (rigid skin or static prop) is a native whole-array operation. For
## a deforming surface only non-negligible influences enter the weighted sum.
static func pose(row: Dictionary, poses: Array[Transform3D], into: Transform3D) -> Array:
	var src: Array = row.source
	var rest: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
	var dst := src.duplicate() # Shallow: immutable UV sets, colors and indices stay shared.
	dst[Mesh.ARRAY_BONES] = null
	dst[Mesh.ARRAY_WEIGHTS] = null
	var has_normals: bool = src[Mesh.ARRAY_NORMAL] != null
	var raw := PackedVector3Array()
	if has_normals:
		raw = src[Mesh.ARRAY_NORMAL]
	var points: PackedVector3Array
	var normals: PackedVector3Array
	var rigid: int = row.rigid
	var spans: PackedInt32Array = row.get("spans", PackedInt32Array())
	if poses.is_empty() or (rigid >= 0 and rigid < poses.size()):
		var xf := into if poses.is_empty() else poses[rigid]
		if not poses.is_empty():
			xf.origin += into.origin
		points = xf * rest
		if has_normals:
			normals = _directions(xf.basis, raw)
	elif not spans.is_empty():
		var begin := 0
		for s in range(0, spans.size(), 2):
			var end := spans[s]
			var bind := spans[s + 1]
			var xf := poses[bind] if bind < poses.size() else Transform3D(
				Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3.ZERO)
			xf.origin += into.origin
			points.append_array(xf * rest.slice(begin, end))
			if has_normals:
				normals.append_array(_directions(xf.basis, raw.slice(begin, end)))
			begin = end
	else:
		var offsets: PackedInt32Array = row.offsets
		var binds: PackedInt32Array = row.binds
		var weights: PackedFloat32Array = row.weights
		points.resize(rest.size())
		if has_normals:
			normals.resize(rest.size())
		for i in rest.size():
			var at := rest[i]
			var n := raw[i] if has_normals else Vector3.ZERO
			var p := Vector3.ZERO
			var normal := Vector3.ZERO
			for k in range(offsets[i], offsets[i + 1]):
				var bind := binds[k]
				if bind < 0 or bind >= poses.size():
					continue
				var xf := poses[bind]
				var w := weights[k]
				p += (xf * at) * w
				normal += (xf.basis * n) * w
			points[i] = into.origin + p
			if has_normals:
				normals[i] = normal.normalized()
	dst[Mesh.ARRAY_VERTEX] = points
	if has_normals:
		dst[Mesh.ARRAY_NORMAL] = normals
	# Keep the source tangent convention: it follows the piece frame (not the
	# skin normal) and carries its fourth, handedness, component unchanged.
	if src[Mesh.ARRAY_TANGENT] != null:
		var basis := into.basis
		if basis.x.x <= 0.0 or basis != Basis.from_scale(Vector3.ONE * basis.x.x):
			var packed: PackedFloat32Array = src[Mesh.ARRAY_TANGENT].duplicate()
			for j in range(0, packed.size(), 4):
				var t := (basis * Vector3(packed[j], packed[j + 1], packed[j + 2])).normalized()
				packed[j] = t.x
				packed[j + 1] = t.y
				packed[j + 2] = t.z
			dst[Mesh.ARRAY_TANGENT] = packed
	return dst


static func _directions(basis: Basis, src: PackedVector3Array) -> PackedVector3Array:
	# Imported normals are unit vectors. A conformal map has a single common
	# scale; normalize that once rather than visiting the entire output.
	if basis.is_conformal() and basis.x.length_squared() > 1e-16:
		return Transform3D(basis.orthonormalized(), Vector3.ZERO) * src
	var out := Transform3D(basis, Vector3.ZERO) * src
	for i in out.size():
		out[i] = out[i].normalized()
	return out


static func lowest_vertex(arrays: Array, order: PackedInt32Array) -> Vector3:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var lowest := Vector3.INF
	# Ties choose the first triangle's corner (the original hinge convention),
	# even for surfaces whose vertex order doesn't match first index use.
	if not order.is_empty():
		for id in order:
			var p := points[id]
			if p.y < lowest.y:
				lowest = p
	else:
		for p in points:
			if p.y < lowest.y:
				lowest = p
	return lowest
