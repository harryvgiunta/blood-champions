extends RefCounted
## Partitions one rigid, already posed surface in its piece frame. Source IDs
## include UV/material seams; only an identical pair of IDs shares a crossing.

const PLANE_EPSILON := 0.0001
const FLAT := 1e-12


class Crossings:
	var points: PackedVector3Array
	var distance: PackedFloat32Array
	var positions := PackedVector3Array()
	var endpoints := PackedInt32Array()
	var fractions := PackedFloat32Array()
	var slots: Dictionary[Vector2i, int] = {}
	var base: int

	func _init(vertices: PackedVector3Array, across: PackedFloat32Array) -> void:
		points = vertices
		distance = across
		base = vertices.size()

	func edge(a: int, b: int) -> int:
		var key := Vector2i(mini(a, b), maxi(a, b))
		var id: int = slots.get(key, -1)
		if id < 0:
			var d: float = distance[key.x]
			var t := d / (d - distance[key.y])
			id = base + positions.size()
			slots[key] = id
			endpoints.append(key.x)
			endpoints.append(key.y)
			fractions.append(t)
			positions.append(points[key.x].lerp(points[key.y], t))
		return id

	func fan(poly: PackedInt32Array, size: int, faces: PackedInt32Array) -> void:
		var a := poly[0]
		var p := points[a] if a < base else positions[a - base]
		for i in range(1, size - 1):
			var b := poly[i]
			var c := poly[i + 1]
			var q := points[b] if b < base else positions[b - base]
			var r := points[c] if c < base else positions[c - base]
			if (q - p).cross(r - p).length_squared() >= FLAT:
				faces.append(a)
				faces.append(b)
				faces.append(c)


## Returns [positive, negative]. An empty side is {}; otherwise arrays is an
## indexed Mesh.ARRAY_MAX array, lowest its first lowest used corner, and seam
## its used crossings (including original vertices lying exactly on the plane).
static func partition(source: Array, plane: Vector3) -> Array[Dictionary]:
	var result: Array[Dictionary] = [{}, {}]
	if source.size() < Mesh.ARRAY_MAX or source[Mesh.ARRAY_VERTEX] == null:
		return result
	var points: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
	var n := points.size()
	if n < 3:
		return result
	var distance := PackedFloat32Array()
	distance.resize(n)
	for i in n:
		distance[i] = plane.dot(points[i])
	var edges := Crossings.new(points, distance)
	var indices := PackedInt32Array()
	if source[Mesh.ARRAY_INDEX] != null:
		indices = source[Mesh.ARRAY_INDEX]
	if indices.is_empty():
		indices = PackedInt32Array()
		indices.resize(n)
		for i in n:
			indices[i] = i
	var faces: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array()]
	var pos := PackedInt32Array([0, 0, 0, 0])
	var neg := PackedInt32Array([0, 0, 0, 0])
	# Keep contiguous runs of unchanged triangles as ranges in the source index
	# buffer. A homogeneous surface doesn't need a new index buffer at all.
	var run := -1
	var start := 0
	var end := indices.size() - indices.size() % 3
	for i in range(0, end, 3):
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		var da := distance[a]
		var db := distance[b]
		var dc := distance[c]
		var lo := minf(da, minf(db, dc))
		var hi := maxf(da, maxf(db, dc))
		var side := -1
		# Epsilon rejects a whole coplanar triangle, not individual corners.
		if lo < -PLANE_EPSILON or hi > PLANE_EPSILON:
			if lo < 0.0 and hi > 0.0:
				side = 2 # Straddles: each side keeps part of the triangle.
			else:
				var p := points[a]
				if (points[b] - p).cross(points[c] - p).length_squared() >= FLAT:
					side = 0 if lo >= 0.0 else 1
		if side == run:
			continue
		if run >= 0:
			faces[run].append_array(indices.slice(start, i))
		run = -1
		if side < 0:
			continue
		if side < 2:
			run = side
			start = i
			continue
		var ids := Vector3i(a, b, c)
		var d := Vector3(da, db, dc)
		var np := 0
		var nn := 0
		for k in 3:
			var next := (k + 1) % 3
			if d[k] >= 0.0:
				pos[np] = ids[k]
				np += 1
			if d[k] <= 0.0:
				neg[nn] = ids[k]
				nn += 1
			if (d[k] > 0.0 and d[next] < 0.0) or (d[k] < 0.0 and d[next] > 0.0):
				var cut := edges.edge(ids[k], ids[next])
				pos[np] = cut
				neg[nn] = cut
				np += 1
				nn += 1
		edges.fan(pos, np, faces[0])
		edges.fan(neg, nn, faces[1])
	if run >= 0:
		if start == 0 and end == indices.size():
			faces[run] = indices
		else:
			faces[run].append_array(indices.slice(start, end))
	for side in 2:
		if not faces[side].is_empty():
			result[side] = _surface(source, faces[side], edges,
				faces[1 - side].is_empty() and edges.positions.is_empty())
	return result


static func _surface(source: Array, faces: PackedInt32Array, edges: Crossings,
		can_reuse: bool) -> Dictionary:
	var points := edges.points
	var n := points.size()
	var distance := edges.distance
	var cuts := edges.positions
	var remap := PackedInt32Array()
	remap.resize(n + cuts.size()) # zero = unseen; positive = output index + 1
	var order := PackedInt32Array()
	var seam := PackedVector3Array()
	var lowest := Vector3(0.0, INF, 0.0)
	# Only accepted triangles can populate the remap (no bounds-extending or
	# cap-extending debris from rejected faces). Visit ties in face/corner order.
	for i in faces.size():
		var id := faces[i]
		var slot := remap[id]
		if slot == 0:
			order.append(id)
			slot = order.size()
			remap[id] = slot
			var p := points[id] if id < n else cuts[id - n]
			if p.y < lowest.y:
				lowest = p
			if id >= n or distance[id] == 0.0:
				seam.append(p)
		if not can_reuse:
			faces[i] = slot - 1 # generated index buffer, never the source's
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	if can_reuse and order.size() == n:
		# All vertices referenced, no crossings. Preserve immutable packed
		# channels wholesale; filtered triangles (if any) are already in faces.
		for channel in range(Mesh.ARRAY_VERTEX, Mesh.ARRAY_CUSTOM3 + 1):
			arrays[channel] = source[channel]
		arrays[Mesh.ARRAY_INDEX] = faces
		return {"arrays": arrays, "seam": seam, "lowest": lowest}
	if can_reuse:
		# One-sided, but the source contained unused vertices. Its original
		# index buffer may have been borrowed; never alter it in place.
		faces = faces.duplicate()
		for i in faces.size():
			faces[i] = remap[faces[i]] - 1
	arrays[Mesh.ARRAY_INDEX] = faces
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var tangents := PackedFloat32Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var colors := PackedColorArray()
	var src_n := PackedVector3Array()
	var src_t := PackedFloat32Array()
	var src_uv := PackedVector2Array()
	var src_uv2 := PackedVector2Array()
	var src_col := PackedColorArray()
	var count := order.size()
	vertices.resize(count)
	var has_n: bool = source[Mesh.ARRAY_NORMAL] != null
	var has_t: bool = source[Mesh.ARRAY_TANGENT] != null
	var has_uv: bool = source[Mesh.ARRAY_TEX_UV] != null
	var has_uv2: bool = source[Mesh.ARRAY_TEX_UV2] != null
	var has_col: bool = source[Mesh.ARRAY_COLOR] != null
	if has_n:
		src_n = source[Mesh.ARRAY_NORMAL]
		normals.resize(count)
	if has_t:
		src_t = source[Mesh.ARRAY_TANGENT]
		tangents.resize(count * 4)
	if has_uv:
		src_uv = source[Mesh.ARRAY_TEX_UV]
		uvs.resize(count)
	if has_uv2:
		src_uv2 = source[Mesh.ARRAY_TEX_UV2]
		uv2s.resize(count)
	if has_col:
		src_col = source[Mesh.ARRAY_COLOR]
		colors.resize(count)
	var endpoints := edges.endpoints
	var fractions := edges.fractions
	for i in count:
		var id := order[i]
		if id < n:
			vertices[i] = points[id]
			if has_n:
				normals[i] = src_n[id]
			if has_uv:
				uvs[i] = src_uv[id]
			if has_uv2:
				uv2s[i] = src_uv2[id]
			if has_col:
				colors[i] = src_col[id]
			if has_t:
				var k := id * 4
				var dst := i * 4
				tangents[dst] = src_t[k]
				tangents[dst + 1] = src_t[k + 1]
				tangents[dst + 2] = src_t[k + 2]
				tangents[dst + 3] = src_t[k + 3]
			continue
		var edge := id - n
		var a := endpoints[edge * 2]
		var b := endpoints[edge * 2 + 1]
		var t := fractions[edge]
		vertices[i] = cuts[edge]
		if has_uv:
			uvs[i] = src_uv[a].lerp(src_uv[b], t)
		if has_uv2:
			uv2s[i] = src_uv2[a].lerp(src_uv2[b], t)
		if has_col:
			colors[i] = src_col[a].lerp(src_col[b], t)
		if has_n:
			var v := src_n[a].lerp(src_n[b], t)
			normals[i] = v.normalized() if v.length_squared() > 0.000001 else src_n[a]
		if has_t:
			var ka := a * 4
			var kb := b * 4
			var first := Vector3(src_t[ka], src_t[ka + 1], src_t[ka + 2])
			var v := first.lerp(Vector3(src_t[kb], src_t[kb + 1], src_t[kb + 2]), t)
			v = v.normalized() if v.length_squared() > 0.000001 else first
			var dst := i * 4
			tangents[dst] = v.x
			tangents[dst + 1] = v.y
			tangents[dst + 2] = v.z
			tangents[dst + 3] = src_t[ka + 3]
	arrays[Mesh.ARRAY_VERTEX] = vertices
	if has_n:
		arrays[Mesh.ARRAY_NORMAL] = normals
	if has_t:
		arrays[Mesh.ARRAY_TANGENT] = tangents
	if has_uv:
		arrays[Mesh.ARRAY_TEX_UV] = uvs
	if has_uv2:
		arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	if has_col:
		arrays[Mesh.ARRAY_COLOR] = colors
	for channel in range(Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM3 + 1):
		if source[channel] == null:
			continue
		var data: PackedFloat32Array = source[channel]
		var lanes := data.size() / n
		var out := PackedFloat32Array()
		out.resize(count * lanes)
		for i in count:
			var id := order[i]
			if id < n:
				for j in lanes:
					out[i * lanes + j] = data[id * lanes + j]
			else:
				var e := id - n
				var a := endpoints[e * 2] * lanes
				var b := endpoints[e * 2 + 1] * lanes
				for j in lanes:
					out[i * lanes + j] = lerpf(data[a + j], data[b + j], fractions[e])
		arrays[channel] = out
	return {"arrays": arrays, "seam": seam, "lowest": lowest}
