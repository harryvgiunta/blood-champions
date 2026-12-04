extends RefCounted
## The kit still builds a prop in material order. At upload, combine the known
## building paints into two opaque surfaces (plain and normal-mapped), each with
## at most four texture pairs. Keep the prop as the frustum / local light unit.
## Bark (mesh UVs), granite (different BRDF), emission, signs and effects retain
## their original surfaces; this is not a general-purpose material converter.

const SHADER := preload("res://scripts/world/shaders/village_surface.gdshader")
const RELIEF_SHADER := preload("res://scripts/world/shaders/village_relief.gdshader")

var _batch_for: Dictionary[Material, ShaderMaterial] = {}
var _tile_for: Dictionary[Material, int] = {}
var _wood: Dictionary[Material, bool] = {}
# Unit charts depend on the native cylinder's topology, not its taper or pose.
var _rings: Dictionary[int, PackedVector3Array] = {}


func _init(mats: Dictionary) -> void:
	var plain := _palette(mats, [["log", "log_dark", "stake"], ["timber", "wicker"], ["daub"]])
	for key in ["log", "log_dark", "stake", "timber", "wicker"]:
		if _batch_for.get(mats[key]) == plain and not (mats[key] as StandardMaterial3D).normal_enabled:
			_wood[mats[key]] = true
	for key in ["ash", "char", "iron", "clay", "clay_dark", "rag", "ochre", "moss", "feather"]:
		_batch_for[mats[key]] = plain
		_tile_for[mats[key]] = -1
	_palette(mats, [["thatch", "thatch_dark"], ["hide", "hide_dark", "hide_wall"], ["bone"], ["wattle"]])


func _palette(mats: Dictionary, tiles: Array) -> ShaderMaterial:
	var batch := ShaderMaterial.new()
	var first: StandardMaterial3D = mats[tiles[0][0]]
	batch.shader = RELIEF_SHADER if first.normal_enabled else SHADER
	batch.set_shader_parameter("blend_sharpness", first.uv1_triplanar_sharpness)
	if first.normal_enabled:
		batch.set_shader_parameter("normal_depth", first.normal_scale)
	for tile in tiles.size():
		var source: StandardMaterial3D = mats[tiles[tile][0]]
		batch.set_shader_parameter("paint%d" % tile, source.albedo_texture)
		if source.normal_enabled:
			batch.set_shader_parameter("relief%d" % tile, source.normal_texture)
		for key in tiles[tile]:
			var paint: StandardMaterial3D = mats[key]
			# New art need not fit this palette. If a tint gains a map of its own,
			# leave it on the stock material until it has a compatible tile.
			if paint.albedo_texture != source.albedo_texture or paint.normal_texture != source.normal_texture \
					or paint.normal_enabled != first.normal_enabled \
					or paint.uv1_triplanar_sharpness != first.uv1_triplanar_sharpness \
					or (paint.normal_enabled and paint.normal_scale != first.normal_scale):
				continue
			_batch_for[paint] = batch
			_tile_for[paint] = tile
	return batch


func can_project(material: Material) -> bool:
	return _tile_for.get(material, -1) >= 0


func can_wrap(rod: CylinderMesh, material: Material) -> bool:
	var radius := maxf(rod.top_radius, rod.bottom_radius)
	return _wood.has(material) and rod.rings == 0 and rod.cap_top and rod.cap_bottom \
		and minf(rod.top_radius, rod.bottom_radius) > 0.0 and radius <= 0.24 and rod.height >= 4.0 * radius


# The native side seam has distinct u=0/1 vertices. Return the strip through
# the same wood grain on the return half rather than squeezing a whole repeat
# round a 5 cm stick or leaving a discontinuity. The turn is at a real edge
# even on a five-sided pole. Flat end caps keep their own circular chart.
func _unit_ring(rod: CylinderMesh) -> PackedVector3Array:
	var sides := rod.radial_segments
	if _rings.has(sides):
		return _rings[sides]
	var arrays := rod.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var ns: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var ring := PackedVector3Array()
	ring.resize(verts.size())
	var turn := floorf(sides * 0.5) / sides
	var perimeter := 2.0 * sides * sin(PI / sides)
	for i in verts.size():
		var side := signf(verts[i].y)
		if absf(ns[i].y) > 0.999:
			var r := rod.top_radius if side > 0.0 else rod.bottom_radius
			ring[i] = Vector3(verts[i].x / r, verts[i].z / r, side)
		else:
			var u := uvs[i].x
			var arc := u if u <= turn else turn * (1.0 - u) / (1.0 - turn)
			ring[i] = Vector3(arc * perimeter, 0.0, side)
	_rings[sides] = ring
	return ring


class Grain:
	var coords := PackedFloat32Array()


func append_wood_chart(grain: Grain, rod: CylinderMesh, xf: Transform3D, material: StandardMaterial3D) -> void:
	var ring := _unit_ring(rod)
	var scale_at := material.uv1_scale.x
	var radial := xf.basis.x.length() * scale_at
	var half_length := rod.height * 0.5 * xf.basis.y.length() * scale_at
	var phase := Vector2(0.8 * xf.origin.x - 0.6 * xf.origin.z, -xf.origin.y) * scale_at
	var offset := grain.coords.size()
	grain.coords.resize(offset + 2 * ring.size())
	for i in ring.size():
		var p := ring[i]
		var radius := radial * (rod.top_radius if p.z > 0.0 else rod.bottom_radius)
		grain.coords[offset + 2 * i] = phase.x + p.x * radius
		grain.coords[offset + 2 * i + 1] = phase.y - p.z * half_length + p.y * radius


class Batch:
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var colors := PackedColorArray()
	var tiles := PackedVector2Array()
	var finishes := PackedVector2Array()
	var charts := PackedFloat32Array()
	var tangents := PackedFloat32Array()

	func append(arrays: Array, mat: StandardMaterial3D, tile: int, panel: bool, grain: Grain) -> void:
		var start := positions.size()
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		positions.append_array(verts)
		normals.append_array(arrays[Mesh.ARRAY_NORMAL])
		var local = arrays[Mesh.ARRAY_INDEX]
		var count: int = verts.size() if local == null else local.size()
		var offset := indices.size()
		indices.resize(offset + count)
		for i in count:
			indices[offset + i] = start + (i if local == null else int(local[i]))
		# Tile and its metre scale retain their UV lanes. A quarter step marks a
		# baked chart without changing the (nearest integer) sampler index.
		var paint := PackedColorArray()
		paint.resize(verts.size())
		paint.fill(mat.albedo_color)
		colors.append_array(paint)
		var pair := PackedVector2Array()
		pair.resize(verts.size())
		pair.fill(Vector2(tile + (0.25 if panel or grain != null else 0.0), mat.uv1_scale.x))
		tiles.append_array(pair)
		pair.fill(Vector2(mat.metallic, mat.roughness))
		finishes.append_array(pair)
		if grain != null:
			charts.resize(start * 2)
			charts.append_array(grain.coords)
		if panel:
			# Panels are appended after the curved pieces. Allocate this channel
			# only on batches with charts; the other vertices never read it.
			charts.resize(positions.size() * 2)
			var frame: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
			var ns: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			for i in verts.size():
				var k := i * 4
				var t := Vector3(frame[k], frame[k + 1], frame[k + 2]).normalized()
				var b := ns[i].cross(t).normalized() * frame[k + 3]
				var uv := Vector2(verts[i].dot(t), -verts[i].dot(b)) * mat.uv1_scale.x
				charts[(start + i) * 2] = uv.x
				charts[(start + i) * 2 + 1] = uv.y
		if panel and mat.normal_enabled:
			# Only the charted relief panels read the native tangent. A rounded
			# source can have no tangent at all (its frame is built in vertex()).
			if tangents.is_empty() and start > 0:
				tangents.resize(start * 4)
				for k in range(0, tangents.size(), 4):
					tangents[k] = 1.0
					tangents[k + 3] = 1.0
			tangents.append_array(arrays[Mesh.ARRAY_TANGENT])

	func commit(mesh: ArrayMesh) -> void:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = positions
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_INDEX] = indices
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_TEX_UV] = tiles
		arrays[Mesh.ARRAY_TEX_UV2] = finishes
		var flags := 0
		if not charts.is_empty():
			arrays[Mesh.ARRAY_CUSTOM0] = charts
			flags = Mesh.ARRAY_CUSTOM_RG_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		if not charts.is_empty() and not tangents.is_empty():
			arrays[Mesh.ARRAY_TANGENT] = tangents
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)


func build_mesh(surfaces: Dictionary, panels: Dictionary, rods: Dictionary, grains: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var batches: Dictionary[ShaderMaterial, Batch] = {}
	_collect(mesh, batches, surfaces, false, {})
	_collect(mesh, batches, panels, true, {})
	_collect(mesh, batches, rods, false, grains)
	for shader in batches:
		batches[shader].commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, shader)
	return mesh


func _collect(mesh: ArrayMesh, batches: Dictionary[ShaderMaterial, Batch], surfaces: Dictionary,
		panel: bool, grains: Dictionary) -> void:
	for material: Material in surfaces:
		var st: SurfaceTool = surfaces[material]
		if not _batch_for.has(material):
			st.commit(mesh)
			mesh.surface_set_material(mesh.get_surface_count() - 1, material)
			continue
		var shader := _batch_for[material]
		if not batches.has(shader):
			batches[shader] = Batch.new()
		batches[shader].append(st.commit_to_arrays(), material as StandardMaterial3D, _tile_for[material],
			panel, grains.get(material))
