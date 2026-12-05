extends RefCounted
## A small mixed group of opaque atlas pieces. Dense stands still use the
## shared MultiMesh; this is for the many nearly empty mesh-by-cell bins.
## Preserve each source's authored vertex frame, UVs and imported LOD indices.
## No simplifier, readbacks or camera-dependent rebuilds during the fight.

static var _sources: Dictionary[Mesh, ImporterMesh] = {}

## Only the cave kit's one indexed, UV-normal-mapped triangle surface. Leave
## reflected, sheared and singular frames on their original instancing path.
static func can_pack(mesh: Mesh, poses: Array[Transform3D]) -> bool:
	if not mesh is ArrayMesh or mesh.get_surface_count() != 1:
		return false
	if (mesh as ArrayMesh).surface_get_primitive_type(0) != Mesh.PRIMITIVE_TRIANGLES:
		return false
	var required := Mesh.ARRAY_FORMAT_NORMAL | Mesh.ARRAY_FORMAT_TANGENT | Mesh.ARRAY_FORMAT_TEX_UV | Mesh.ARRAY_FORMAT_INDEX
	if ((mesh as ArrayMesh).surface_get_format(0) & required) != required:
		return false
	for at in poses:
		var b := at.basis
		if b.determinant() <= 1e-8 or absf(b.x.dot(b.y)) + absf(b.x.dot(b.z)) + absf(b.y.dot(b.z)) > 1e-5:
			return false
	return true


static func source(mesh: Mesh) -> ImporterMesh:
	if not _sources.has(mesh):
		_sources[mesh] = ImporterMesh.from_mesh(mesh)
	return _sources[mesh]

var _points := PackedVector3Array()
var _normals := PackedVector3Array()
var _tangents := PackedFloat32Array()
var _uv := PackedVector2Array()
var _uv2 := PackedVector2Array()
var _pieces: Array[Dictionary] = []
var _levels := 0

func add(mesh: Mesh, at: Transform3D) -> void:
	var src := source(mesh)
	var a := src.get_surface_arrays(0)
	var base := _points.size()
	var pos: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var norm: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var tan: PackedFloat32Array = a[Mesh.ARRAY_TANGENT]
	_points.append_array(at * pos)
	_uv.append_array(a[Mesh.ARRAY_TEX_UV])
	if a[Mesh.ARRAY_TEX_UV2] != null:
		_uv2.resize(base)
		_uv2.append_array(a[Mesh.ARRAY_TEX_UV2])
	elif not _uv2.is_empty():
		_uv2.resize(_points.size())
	var normal_basis := at.basis.inverse().transposed()
	_normals.resize(base + norm.size())
	_tangents.resize(4 * (base + norm.size()))
	for i in norm.size():
		var n := (normal_basis * norm[i]).normalized()
		var t := at.basis * Vector3(tan[4 * i], tan[4 * i + 1], tan[4 * i + 2])
		t = (t - n * n.dot(t)).normalized()
		_normals[base + i] = n
		var k := 4 * (base + i)
		_tangents[k] = t.x
		_tangents[k + 1] = t.y
		_tangents[k + 2] = t.z
		_tangents[k + 3] = tan[4 * i + 3]
	# The caller keeps reflected/sheared pieces instanced. On an orthogonal
	# frame the largest column length bounds the stretched simplification error.
	var scale := at.basis.get_scale().abs()
	var count := src.get_surface_lod_count(0)
	_pieces.append({"src": src, "base": base, "indices": a[Mesh.ARRAY_INDEX],
		"stretch": maxf(scale.x, maxf(scale.y, scale.z)), "count": count})
	_levels = maxi(_levels, count)

func build(pace := Callable()) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _points
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_TANGENT] = _tangents
	arrays[Mesh.ARRAY_TEX_UV] = _uv
	if not _uv2.is_empty():
		arrays[Mesh.ARRAY_TEX_UV2] = _uv2
	var lods := {}
	for level in range(-1, _levels):
		var indices := PackedInt32Array()
		var error := 0.0
		for p in _pieces:
			var native_level := mini(level, int(p.count) - 1)
			var ix: PackedInt32Array = p.indices
			if native_level >= 0:
				var src: ImporterMesh = p.src
				ix = src.get_surface_lod_indices(0, native_level)
				error = maxf(error, src.get_surface_lod_size(0, native_level) * float(p.stretch))
			var start := indices.size()
			indices.resize(start + ix.size())
			var base: int = p.base
			for i in ix.size():
				indices[start + i] = base + ix[i]
			if pace.is_valid() and not await pace.call(): return null
		if level < 0:
			arrays[Mesh.ARRAY_INDEX] = indices
		else:
			# Never switch earlier than the largest piece at this level.
			lods[error] = indices
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods)
	return result
