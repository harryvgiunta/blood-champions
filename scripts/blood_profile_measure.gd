extends RefCounted
## Offline rest-shell construction from actual skin weights. Also usable by a
## procedural, previously unauthored mesh which has no imported panel profile.
const ANGLE_BUCKETS := 24
const AXIAL_BANDS := 12
const CELLS := ANGLE_BUCKETS * AXIAL_BANDS
const MAX_SAMPLED_VERTICES := 6000

static func measure_bones(skeleton: Skeleton3D, meshes: Array) -> Dictionary:
	var empty := {"bones": {}}
	var bone_count := skeleton.get_bone_count()
	if bone_count <= 0:
		return empty
	var axes := PackedVector3Array()
	var ups := PackedVector3Array()
	var widths := PackedVector3Array()
	var rests: Array[Transform3D] = []
	var rests_inv: Array[Transform3D] = []
	axes.resize(bone_count)
	ups.resize(bone_count)
	widths.resize(bone_count)
	rests.resize(bone_count)
	rests_inv.resize(bone_count)
	for index in bone_count:
		var rest := skeleton.get_bone_global_rest(index)
		rests[index] = rest
		rests_inv[index] = rest.affine_inverse()
		var direction := Vector3.UP
		var children := skeleton.get_bone_children(index)
		if not children.is_empty():
			direction = skeleton.get_bone_global_rest(children[0]).origin - rest.origin
		elif skeleton.get_bone_parent(index) >= 0:
			direction = rest.origin \
				- skeleton.get_bone_global_rest(skeleton.get_bone_parent(index)).origin
		var local := (rest.basis.inverse() * direction.normalized()).normalized()
		if local.length_squared() < 0.000001:
			local = Vector3.UP
		axes[index] = local
		var up := local.cross(Vector3.FORWARD)
		if up.length_squared() < 0.0001:
			up = local.cross(Vector3.RIGHT)
		up = up.normalized()
		ups[index] = up
		widths[index] = up.cross(local).normalized()
	# Every visible cloth vertex, once. A bone's profile has to know the
	# outermost garment over it (a belt weighted to the spine still covers the
	# hip), so neighbours are measured too, not only the bone's own weights.
	var positions := PackedVector3Array()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var total := 0
	for node in meshes:
		var mesh_node := node as MeshInstance3D
		var mesh := mesh_node.mesh
		if mesh_node.skin == null or mesh == null:
			continue
		# There is no length accessor every `Mesh` answers - a primitive
		# (`CylinderMesh`) answers none, which is what the Godot 3 call here used
		# to assume. `surface_get_arrays` is the one answer an `ArrayMesh` and a
		# primitive both give, and `Mesh.ARRAY_VERTEX` in it is the vertex count:
		# the same arrays the sampling pass below reads, so the count costs one
		# call per surface rather than a second walk over the vertices. A surface
		# that answers no vertex array is skipped instead of erroring the frame.
		for surface in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(surface)
			if arrays.is_empty():
				continue
			var vertices = arrays[Mesh.ARRAY_VERTEX]
			if vertices is PackedVector3Array:
				total += (vertices as PackedVector3Array).size()
	var step: int = maxi(1, int(ceil(float(total) / float(MAX_SAMPLED_VERTICES))))
	for node in meshes:
		var mesh_node := node as MeshInstance3D
		var skin: Skin = mesh_node.skin
		if skin == null or mesh_node.mesh == null:
			continue
		var mesh_transform := mesh_node.transform
		var bind_map := _bind_map(skin, skeleton)
		for surface in mesh_node.mesh.get_surface_count():
			var arrays := mesh_node.mesh.surface_get_arrays(surface)
			var vertices = arrays[Mesh.ARRAY_VERTEX]
			var skin_bones = arrays[Mesh.ARRAY_BONES]
			var skin_weights = arrays[Mesh.ARRAY_WEIGHTS]
			if vertices == null or skin_bones == null or skin_weights == null:
				continue
			var points: PackedVector3Array = vertices
			var indices: PackedInt32Array = skin_bones
			var influence: PackedFloat32Array = skin_weights
			var vertex_count := points.size()
			if vertex_count == 0:
				continue
			var stride: int = maxi(1, indices.size() / vertex_count)
			for vertex in range(0, vertex_count, step):
				# The strongest influence and its bone, held in scalars: this loop
				# runs over every sampled vertex of every visible garment, and an
				# array per vertex was most of what a first hit cost.
				var dominant := -1
				var best := 0.0
				var total_weight := 0.0
				var base := vertex * stride
				for slot in stride:
					var weight := influence[base + slot]
					if weight <= 0.0:
						continue
					total_weight += weight
					if weight <= best:
						continue
					best = weight
					# A weight whose skin bone resolves to nothing keeps the
					# strongest slot but names no bone: the vertex is dropped
					# rather than pinned to the next influence down.
					var skin_bone := indices[base + slot]
					dominant = -1
					if skin_bone >= 0 and skin_bone < bind_map.size():
						dominant = bind_map[skin_bone]
				if total_weight <= 0.0:
					continue
				positions.append(mesh_transform * points[vertex])
				bones.append(dominant)
				weights.append(best / total_weight)
	# Profiles are built from each vertex's dominant bone plus the garment layers
	# that continue along the same chain, which is cheap; the whole-garment sample
	# below is what corrects a splash onto the outermost layer in the current pose.
	var record_bones := PackedInt32Array()
	var record_h := PackedFloat32Array()
	var record_angle := PackedFloat32Array()
	var record_radius := PackedFloat32Array()
	# Which bones a vertex's dominant bone also paints: itself, the parent it
	# continues from, and the children it continues into. Fixed by the armature,
	# so it is solved once per bone instead of once per vertex.
	var chains: Array[PackedInt32Array] = []
	chains.resize(bone_count)
	for bone in bone_count:
		var chain := PackedInt32Array()
		chain.append(bone)
		var parent := skeleton.get_bone_parent(bone)
		if parent >= 0:
			var back: Vector3 = rests[parent].origin - rests[bone].origin
			if back.length_squared() > 0.000001:
				var back_dir: Vector3 = (rests[bone].basis.inverse() * back) \
					.normalized()
				if back_dir.dot(axes[bone]) < -0.6:
					chain.append(parent)
		if chain.size() < 5:
			for child in skeleton.get_bone_children(bone):
				if chain.size() >= 5:
					break
				var offset: Vector3 = rests[child].origin - rests[bone].origin
				if offset.length_squared() < 0.000001:
					continue
				var forward: Vector3 = (rests[bone].basis.inverse() * offset) \
					.normalized()
				if forward.dot(axes[bone]) > 0.6:
					chain.append(child)
		chains[bone] = chain
	var sample: int = maxi(1, int(ceil(float(positions.size()) \
		/ float(MAX_SAMPLED_VERTICES))))
	for index in range(0, positions.size(), sample):
		var dominant := bones[index]
		if dominant < 0 or dominant >= bone_count or weights[index] <= 0.0:
			continue
		var at := positions[index]
		for target in chains[dominant]:
			var point: Vector3 = rests_inv[target] * at
			var h: float = point.dot(axes[target])
			var planar: Vector3 = point - axes[target] * h
			var radius := planar.length()
			if radius <= 0.002 or radius > 0.9:
				continue
			record_bones.append(target)
			record_h.append(h)
			record_angle.append(atan2(planar.dot(widths[target]),
				planar.dot(ups[target])))
			record_radius.append(radius)
	var lows := PackedFloat32Array()
	var highs := PackedFloat32Array()
	lows.resize(bone_count)
	highs.resize(bone_count)
	for bone in bone_count:
		lows[bone] = INF
		highs[bone] = -INF
	for index in record_bones.size():
		var bone := record_bones[index]
		lows[bone] = minf(lows[bone], record_h[index])
		highs[bone] = maxf(highs[bone], record_h[index])
	var peaks := PackedFloat32Array()
	peaks.resize(bone_count * CELLS)
	for index in record_bones.size():
		var bone := record_bones[index]
		var span := maxf(highs[bone] - lows[bone], 0.01)
		var band := clampi(int((record_h[index] - lows[bone]) / span
			* float(AXIAL_BANDS)), 0, AXIAL_BANDS - 1)
		var bucket := int((record_angle[index] + PI) / TAU * float(ANGLE_BUCKETS)) \
			% ANGLE_BUCKETS
		var cell := bone * CELLS + band * ANGLE_BUCKETS + bucket
		peaks[cell] = maxf(peaks[cell], record_radius[index])
	var profiles := {}
	for bone in bone_count:
		if lows[bone] == INF:
			continue
		var peak := 0.0
		for band in AXIAL_BANDS:
			for bucket in ANGLE_BUCKETS:
				peak = maxf(peak, peaks[bone * CELLS + band * ANGLE_BUCKETS + bucket])
		if peak <= 0.0:
			continue
		profiles[bone] = {
			"kind": "bone",
			"skeleton": skeleton,
			"index": bone,
			"name": skeleton.get_bone_name(bone),
			"axis": axes[bone],
			"u": ups[bone],
			"v": widths[bone],
			"length": maxf(highs[bone] - lows[bone], 0.01),
			"low": lows[bone],
			"high": highs[bone],
			"peak": peak,
			"radii": peaks.slice(bone * CELLS, bone * CELLS + CELLS),
		}
	return {"bones": profiles}

## Imported GLB skins bind by bone name and leave `bind_bone` unset, so the
## vertex bone index has to be resolved through the skeleton itself.
static func _bind_map(skin: Skin, skeleton: Skeleton3D) -> PackedInt32Array:
	var map := PackedInt32Array()
	map.resize(maxi(skin.get_bind_count(), skeleton.get_bone_count()))
	for index in map.size():
		var bone := -1
		if index < skin.get_bind_count():
			bone = skin.get_bind_bone(index)
			if bone < 0:
				var bone_name := skin.get_bind_name(index)
				if not bone_name.is_empty():
					bone = skeleton.find_bone(bone_name)
		if bone < 0 and index < skeleton.get_bone_count():
			bone = index
		map[index] = bone
	return map
