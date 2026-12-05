extends Resource
## Immutable imported bind-space surfaces. Never stores an actor, a material,
## a sampled pose or the result of a cut.
@export var surfaces: Dictionary = {}


static func key(mesh: Mesh) -> String:
	if mesh == null or mesh.resource_name.is_empty():
		return ""
	var file := mesh.resource_path.get_slice("::", 0)
	if not file.begins_with("res://") or file.get_extension().to_lower() != "glb":
		return ""
	return file + "|" + mesh.resource_name


## Reject stale tables without reading the geometry back from the renderer.
## An empty result asks the caller to prepare this mesh's actual surfaces.
func lookup(mesh: Mesh) -> Array:
	var imported := mesh as ArrayMesh
	if imported == null:
		return []
	var rows: Array = surfaces.get(key(mesh), [])
	if rows.size() != mesh.get_surface_count():
		return []
	for s in rows.size():
		var row: Dictionary = rows[s]
		if imported.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
			if not row.is_empty():
				return []
			continue
		if row.is_empty():
			return []
		var source: Array = row.source
		var indices: Variant = source[Mesh.ARRAY_INDEX]
		if imported.surface_get_array_len(s) != source[Mesh.ARRAY_VERTEX].size() or \
				imported.surface_get_array_index_len(s) != (0 if indices == null else indices.size()):
			return []
	return rows


## Compress only inactive lanes. Order, bind indices and original float32
## values are retained; in particular, do not renormalize quantized weights.
static func prepare(source: Array, format: int = 0) -> Dictionary:
	if source.size() != Mesh.ARRAY_MAX or not source[Mesh.ARRAY_VERTEX] is PackedVector3Array:
		return {}
	var count: int = source[Mesh.ARRAY_VERTEX].size()
	if count == 0:
		return {}
	var offsets := PackedInt32Array()
	var binds := PackedInt32Array()
	var weights := PackedFloat32Array()
	var used := PackedInt32Array()
	var full := false
	var rigid := -1
	var rigid_spans := PackedInt32Array()
	if source[Mesh.ARRAY_BONES] != null or source[Mesh.ARRAY_WEIGHTS] != null:
		if not source[Mesh.ARRAY_BONES] is PackedInt32Array or not source[Mesh.ARRAY_WEIGHTS] is PackedFloat32Array:
			return {}
		var bones: PackedInt32Array = source[Mesh.ARRAY_BONES]
		var raw: PackedFloat32Array = source[Mesh.ARRAY_WEIGHTS]
		if bones.size() != raw.size() or bones.size() % count != 0:
			return {}
		var lanes := bones.size() / count
		offsets.resize(count + 1)
		full = true
		var single := true
		var seen := {}
		for i in count:
			var total := 0.0
			for j in range(i * lanes, (i + 1) * lanes):
				var w := raw[j]
				if w <= 0.0001:
					continue
				var b := bones[j]
				if b < 0 or not is_finite(w):
					return {}
				binds.append(b)
				weights.append(w)
				total += w
				if not seen.has(b):
					used.append(b)
					seen[b] = true
			offsets[i + 1] = binds.size()
			if total < 0.5:
				full = false
			if binds.size() == offsets[i] + 1 and total == 1.0:
				var sole := binds[offsets[i]]
				if i == 0:
					rigid = sole
				elif rigid != sole:
					rigid = -1
			else:
				rigid = -1
				single = false
		# Horns, teeth and fittings often contain several rigid islands in one
		# material. Native packed transforms can handle a contiguous island.
		if single and rigid < 0:
			var begin := 0
			for end in range(1, count + 1):
				if end == count or binds[end] != binds[begin]:
					rigid_spans.append(end)
					rigid_spans.append(binds[begin])
					begin = end
			if rigid_spans.size() * 8 > count:
				rigid_spans.clear() # Fragmented IDs are cheaper in the general kernel.
	# Cache the original triangle-order tie break for the fall hinge. Don't
	# include an unreferenced vertex even on a fully owned surface.
	var first := PackedInt32Array()
	if full and source[Mesh.ARRAY_INDEX] != null:
		var seen := PackedByteArray()
		seen.resize(count)
		for id: int in source[Mesh.ARRAY_INDEX]:
			if seen[id] == 0:
				seen[id] = 1
				first.append(id)
		full = first.size() == count
	var channels := source.duplicate()
	channels[Mesh.ARRAY_BONES] = null
	channels[Mesh.ARRAY_WEIGHTS] = null
	# CPU interpolants have one canonical representation, including the
	# equipped armour shader's CUSTOM0 rest position. Preserve GPU semantics
	# for normalized bytes and half-floats without interpolating raw bytes.
	for c in range(Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM3 + 1):
		if channels[c] is PackedByteArray:
			var shift := Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT + (c - Mesh.ARRAY_CUSTOM0) * Mesh.ARRAY_FORMAT_CUSTOM_BITS
			var encoding := (format >> shift) & Mesh.ARRAY_FORMAT_CUSTOM_MASK
			var bytes: PackedByteArray = channels[c]
			var decoded := PackedFloat32Array()
			if encoding == Mesh.ARRAY_CUSTOM_RG_HALF or encoding == Mesh.ARRAY_CUSTOM_RGBA_HALF:
				decoded.resize(bytes.size() / 2)
				for i in decoded.size():
					decoded[i] = bytes.decode_half(i * 2)
			else:
				decoded.resize(bytes.size())
				for i in decoded.size():
					decoded[i] = maxf(bytes.decode_s8(i) / 127.0, -1.0) if encoding == Mesh.ARRAY_CUSTOM_RGBA8_SNORM else bytes[i] / 255.0
			channels[c] = decoded
	return {"source": channels, "offsets": offsets, "binds": binds, "weights": weights,
		"used": used, "full": full, "rigid": rigid, "spans": rigid_spans, "first": first}


static func custom_flags(arrays: Array) -> int:
	var flags := 0
	var count: int = arrays[Mesh.ARRAY_VERTEX].size()
	for c in range(Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM3 + 1):
		if arrays[c] != null:
			var lanes: int = arrays[c].size() / count
			var shift := Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT + (c - Mesh.ARRAY_CUSTOM0) * Mesh.ARRAY_FORMAT_CUSTOM_BITS
			flags |= (Mesh.ARRAY_CUSTOM_R_FLOAT + lanes - 1) << shift
	return flags


## Bind envelopes per cluster, never pose samples. At contact these can reject
## *interior* clusters only. All six final extrema come from actual vertices.
static func prepare_support(row: Dictionary) -> Array:
	var rest: PackedVector3Array = row.source[Mesh.ARRAY_VERTEX]
	var starts: PackedInt32Array = row.offsets
	var binds: PackedInt32Array = row.binds
	var weights: PackedFloat32Array = row.weights
	var blocks: Array = []
	for begin in range(0, rest.size(), 64):
		var end := mini(begin + 64, rest.size())
		var boxes := {}
		var sums := Vector2(INF, 0.0)
		for i in range(begin, end):
			var total := 0.0
			var at := rest[i]
			for k in range(starts[i], starts[i + 1]):
				var b := binds[k]
				boxes[b] = (boxes[b] as AABB).expand(at) if boxes.has(b) else AABB(at, Vector3.ZERO)
				total += weights[k]
			sums = Vector2(minf(sums.x, total), maxf(sums.y, total))
		blocks.append([end, PackedInt32Array(boxes.keys()), boxes.values(), sums])
	return blocks


static func include_bounds(bounds: AABB, row: Dictionary, palette: Array[Transform3D], into: Transform3D) -> AABB:
	var rest: PackedVector3Array = row.source[Mesh.ARRAY_VERTEX]
	if palette.is_empty():
		for p in into * rest:
			bounds = AABB(p, Vector3.ZERO) if bounds.position == Vector3.INF else bounds.expand(p)
		return bounds
	var starts: PackedInt32Array = row.offsets
	var binds: PackedInt32Array = row.binds
	var weights: PackedFloat32Array = row.weights
	var blocks: Array = row.get("support", [])
	var begin := 0
	for j in maxi(blocks.size(), 1):
		var end := rest.size()
		if not blocks.is_empty():
			var block: Array = blocks[j]
			end = block[0]
			if bounds.position != Vector3.INF and _inside(bounds, block, palette, into.origin):
				begin = end
				continue
		for i in range(begin, end):
			var p := Vector3.ZERO
			var at := rest[i]
			for k in range(starts[i], starts[i + 1]):
				var b := binds[k]
				if b < palette.size():
					p += (palette[b] * at) * weights[k]
			p += into.origin
			bounds = AABB(p, Vector3.ZERO) if bounds.position == Vector3.INF else bounds.expand(p)
		begin = end
	return bounds


static func _inside(exact: AABB, block: Array, palette: Array[Transform3D], offset: Vector3) -> bool:
	var ids: PackedInt32Array = block[1]
	var boxes: Array = block[2]
	var envelope := AABB()
	for k in ids.size():
		var id := ids[k]
		var box: AABB = palette[id] * (boxes[k] as AABB) if id < palette.size() else AABB()
		envelope = box if k == 0 else envelope.merge(box)
	# A positive-weight blend lies inside this envelope times the sum of its
	# weights. Quantized weights need not sum to one. Pad for float roundoff.
	var sums: Vector2 = block[3]
	var low := (envelope.position * sums.x).min(envelope.position * sums.y) + offset
	var high := (envelope.end * sums.x).max(envelope.end * sums.y) + offset
	return exact.encloses(AABB(low, high - low).grow(0.0001))
