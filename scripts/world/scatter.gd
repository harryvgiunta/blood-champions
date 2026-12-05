class_name WorldScatter
extends RefCounted
## Packs instances into one MultiMesh per XZ chunk.
##
## Keeping each chunk's instances in a single MultiMesh gives cheap culling,
## visibility ranges tied to a local AABB, and instance colours for per-tree/
## per-clump tinting. Nodes are deterministically named and ordered so rebuilt
## worlds are byte-stable, and empty chunks produce no node at all.
##
## `instances` entries are `{"transform": Transform3D, "color": Color}` (colour
## optional, defaults to white).

const _DEFAULT_CHUNK := 16.0
const _ENTRY_SLICE := 128
const _UPLOAD_SLICE := 64
const _CHUNK_SLICE := 4


static func batch(parent: Node3D, label: String, mesh: Mesh, material: Material,
		instances: Array[Dictionary], chunk_size: float, options: Dictionary = {}) -> int:
	# No valid pace means no suspension, including in the nested upload loop.
	return batch_paced.call(parent, label, mesh, material, instances, chunk_size, options, Callable())


## Returns the number of completed chunks, or -1 if pace() cancelled. Only
## finished MultiMeshes are attached; existing children are owned by parent.
static func batch_paced(parent: Node3D, label: String, mesh: Mesh, material: Material,
		instances: Array[Dictionary], chunk_size: float, options: Dictionary, pace: Callable = Callable()) -> int:
	if parent == null or mesh == null or instances.is_empty():
		return 0
	var chunk := maxf(0.25, chunk_size if chunk_size > 0.0 else _DEFAULT_CHUNK)
	var visible_end := float(options.get("visible_end", 0.0))
	var visible_margin := float(options.get("visible_margin", 0.0))
	var cast_shadow := bool(options.get("cast_shadow", true))
	var sort_instances := bool(options.get("sort", true))

	# The packed field used to cross into GDScript for every comparison of two
	# dictionaries. Sort the positions in engine code, not the instance records.
	var ordered := instances
	if sort_instances:
		ordered = []
		if not await _order_into(ordered, instances, pace):
			return -1

	var chunks: Dictionary = {}
	var keys: Array[Vector2i] = []
	for i in ordered.size():
		if i % _ENTRY_SLICE == 0 and pace.is_valid() and not await pace.call():
			return -1
		var entry := ordered[i]
		var transform_value = entry.get("transform")
		if not (transform_value is Transform3D):
			continue
		var origin: Vector3 = (transform_value as Transform3D).origin
		if not origin.is_finite():
			continue
		var key := Vector2i(floori(origin.x / chunk), floori(origin.z / chunk))
		if not chunks.has(key):
			keys.append(key)
			chunks[key] = [] as Array[Dictionary]
		(chunks[key] as Array[Dictionary]).append(entry)
	if chunks.is_empty():
		return 0

	if pace.is_valid() and not await pace.call():
		return -1
	keys.sort() # Vector2i is lexicographic: chunk X, then chunk Z.

	var safe_label := label if not label.is_empty() else "Scatter"
	var built := 0
	for i in keys.size():
		if i % _CHUNK_SLICE == 0 and pace.is_valid() and not await pace.call():
			return -1
		var key := keys[i]
		var entries: Array[Dictionary] = chunks[key]
		if not await _emit_paced(parent, "%s_%d_%d" % [safe_label, key.x, key.y], mesh, material,
				entries, visible_end, visible_margin, cast_shadow, pace):
			return -1
		built += 1
	return built


## A bounded stand of one variant: submitting a separate draw for each tree
## in a mostly empty cell costs more than clipping a few offscreen instances.
## The caller already has them in deterministic planting order.
static func cluster(parent: Node3D, label: String, mesh: Mesh, material: Material,
		instances: Array[Dictionary]) -> void:
	_emit_paced.call(parent, label, mesh, material, instances, 0.0, 0.0, true, Callable())


static func _emit_paced(parent: Node3D, label: String, mesh: Mesh, material: Material,
		entries: Array[Dictionary], end: float, margin: float, shadows: bool, pace: Callable) -> bool:
	if entries.is_empty() or parent == null or mesh == null:
		return false
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_colors = true
	multi.mesh = mesh
	multi.instance_count = entries.size()
	var local_box := mesh.get_aabb()
	var bounds := AABB()
	for i in entries.size():
		if i > 0 and i % _UPLOAD_SLICE == 0 and pace.is_valid() and not await pace.call():
			return false
		var at: Transform3D = entries[i]["transform"]
		multi.set_instance_transform(i, at)
		multi.set_instance_color(i, entries[i].get("color", Color.WHITE))
		var box := at * local_box
		bounds = box if i == 0 else bounds.merge(box)
	multi.custom_aabb = bounds.grow(0.05)
	var node := MultiMeshInstance3D.new()
	node.name = label
	node.multimesh = multi
	node.material_override = material
	if end > 0.0:
		node.visibility_range_end = end
		node.visibility_range_end_margin = maxf(0.0, margin)
	if not shadows:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	return true


static func _order_into(ordered: Array[Dictionary], instances: Array[Dictionary], pace: Callable) -> bool:
	var by_position := {}
	var keys := PackedVector3Array()
	for i in instances.size():
		if i % _ENTRY_SLICE == 0 and pace.is_valid() and not await pace.call():
			return false
		var entry := instances[i]
		var transform_value = entry.get("transform")
		if not (transform_value is Transform3D):
			continue
		var p: Vector3 = (transform_value as Transform3D).origin
		if not p.is_finite():
			continue
		# Native lexicographic Vector3 order, with Z before Y as in _instance_before.
		var key := Vector3(p.x, p.z, p.y)
		if by_position.has(key):
			# Stacked cards need the original tint tie-break (and identical equal-key
			# order even when their bases differ). Do not sort the caller's array.
			if pace.is_valid() and not await pace.call():
				return false
			ordered.assign(instances)
			ordered.sort_custom(_instance_before)
			return true
		by_position[key] = entry
		keys.append(key)
	if pace.is_valid() and not await pace.call():
		return false
	keys.sort()
	ordered.resize(keys.size())
	for i in keys.size():
		if i % _ENTRY_SLICE == 0 and pace.is_valid() and not await pace.call():
			return false
		ordered[i] = by_position[keys[i]]
	return true


static func _instance_before(a: Dictionary, b: Dictionary) -> bool:
	var pa: Vector3 = (a["transform"] as Transform3D).origin
	var pb: Vector3 = (b["transform"] as Transform3D).origin
	if pa.x != pb.x:
		return pa.x < pb.x
	if pa.z != pb.z:
		return pa.z < pb.z
	if pa.y != pb.y:
		return pa.y < pb.y
	# Stable tie-breaker for instances sharing an origin (e.g. stacked cards).
	var ca: Color = a.get("color", Color.WHITE)
	var cb: Color = b.get("color", Color.WHITE)
	return ca.to_rgba32() < cb.to_rgba32()
