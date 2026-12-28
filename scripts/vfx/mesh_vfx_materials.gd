extends RefCounted
## Shared immutable Blender stock and the four stylized VFX programs.
const DIR := "res://assets/vfx/enemy_meshes/"
const NOISE = preload("res://assets/vfx/seamless_noise.png")
const VOLUME = preload("res://scripts/vfx/vfx_erode_volume.gdshader")
const TRAIL = preload("res://scripts/vfx/vfx_ribbon_trail.gdshader")
const RING = preload("res://scripts/vfx/vfx_shockwave_ring.gdshader")
const HIT_FLASH = preload("res://scripts/vfx/vfx_hit_flash.gdshader")
const MESH_IDS := ["crystal_shard", "energy_spike", "spiral_bolt", "fractured_orb",
	"tapered_ring", "warped_torus", "radial_shell", "twisted_funnel", "muzzle_burst",
	"sharp_splinter", "elongated_streak", "diamond_ember", "slash_arc", "impact_dome",
	"flash_star", "trail_tube", "rune_disc"]
static var _meshes: Dictionary[String, ArrayMesh] = {}
static var _flash: ShaderMaterial
static var _fire_blob: ArrayMesh
static var _smooth_ring: ArrayMesh

static func mesh(id: String) -> ArrayMesh:
	if not _meshes.has(id):
		var packed := load(DIR + id + ".glb") as PackedScene
		assert(packed != null, "Missing authored VFX: " + id)
		var imported := packed.instantiate()
		var pieces := imported.find_children("*", "MeshInstance3D", true, false)
		assert(pieces.size() == 1, "VFX stock must contain exactly one authored surface")
		_meshes[id] = pieces[0].mesh as ArrayMesh
		imported.free()
	return _meshes[id]

## Smoothly welded multi-lobe organic billowing fireball cloud mesh.
## Continuous per-lobe radial normals ensure vertex boiling never cracks seams.
static func fire_blob_mesh() -> ArrayMesh:
	if _fire_blob != null:
		return _fire_blob
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lobes := [
		# [center, radii, seed]
		[Vector3(0.0, 0.36, 0.0), Vector3(0.56, 0.54, 0.56), 0.7],
		[Vector3(0.46, 0.25, 0.14), Vector3(0.42, 0.36, 0.40), 1.9],
		[Vector3(-0.44, 0.28, 0.22), Vector3(0.40, 0.38, 0.42), 3.1],
		[Vector3(0.14, 0.26, -0.46), Vector3(0.44, 0.35, 0.39), 4.4],
		[Vector3(-0.34, 0.24, -0.36), Vector3(0.38, 0.34, 0.38), 5.8],
		[Vector3(0.28, 0.22, 0.42), Vector3(0.37, 0.32, 0.39), 7.2],
		[Vector3(-0.10, 0.20, 0.46), Vector3(0.34, 0.30, 0.35), 8.5],
		[Vector3(0.20, 0.66, -0.14), Vector3(0.38, 0.40, 0.36), 9.9],
		[Vector3(-0.22, 0.62, 0.16), Vector3(0.35, 0.38, 0.34), 11.3],
		[Vector3(0.02, 0.84, 0.04), Vector3(0.32, 0.35, 0.32), 12.7],
		[Vector3(-0.42, 0.48, -0.06), Vector3(0.31, 0.33, 0.30), 14.1],
	]
	var rings := 10
	var segs := 16
	for lobe_def: Array in lobes:
		var c: Vector3 = lobe_def[0]
		var r: Vector3 = lobe_def[1]
		var sd: float = lobe_def[2]
		var grid: Array = []
		for ri in rings + 1:
			var v := float(ri) / float(rings)
			var lat := (v - 0.5) * PI
			var cl := cos(lat)
			var sl := sin(lat)
			var row: Array = []
			for si in segs + 1:
				var u := float(si) / float(segs)
				var lon := u * TAU
				var d := Vector3(cl * cos(lon), sl, cl * sin(lon))
				var lump := 1.0 + 0.14 * sin(d.x * 3.8 + sd) * cos(d.y * 3.4 - sd * 0.7) \
					+ 0.10 * sin(d.z * 4.5 + d.y * 2.9 + sd * 1.3)
				var pos := c + Vector3(d.x * r.x, d.y * r.y, d.z * r.z) * lump
				pos.y = maxf(-0.04, pos.y)
				var n := Vector3(d.x / maxf(0.1, r.x), d.y / maxf(0.1, r.y), d.z / maxf(0.1, r.z)).normalized()
				row.append([pos, n, Vector2(u, v)])
			grid.append(row)
		for ri in rings:
			for si in segs:
				var a: Array = grid[ri][si]
				var b: Array = grid[ri][si + 1]
				var cc: Array = grid[ri + 1][si + 1]
				var dd: Array = grid[ri + 1][si]
				# Godot outward front-face winding (CW when viewed from outside):
				for vert: Array in [a, b, cc, a, cc, dd]:
					st.set_normal(vert[1])
					st.set_uv(vert[2])
					st.add_vertex(vert[0])
	_fire_blob = st.commit()
	return _fire_blob

## Smooth 48-segment ground blast ring replacing the low-poly 10-sided octagon.
static func smooth_ring_mesh() -> ArrayMesh:
	if _smooth_ring != null:
		return _smooth_ring
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 48
	var r_in := 0.36
	var r_mid := 0.82
	var r_out := 1.04
	for i in segs:
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var d0 := Vector3(sin(a0), 0.0, -cos(a0))
		var d1 := Vector3(sin(a1), 0.0, -cos(a1))
		var p_i0 := d0 * r_in
		var p_i1 := d1 * r_in
		var p_m0 := d0 * r_mid + Vector3.UP * 0.14
		var p_m1 := d1 * r_mid + Vector3.UP * 0.14
		var p_o0 := d0 * r_out
		var p_o1 := d1 * r_out
		var u0 := float(i) / float(segs)
		var u1 := float(i + 1) / float(segs)
		for tri: Array in [
			[p_i0, Vector2(u0, 0.0)], [p_m1, Vector2(u1, 0.5)], [p_i1, Vector2(u1, 0.0)],
			[p_i0, Vector2(u0, 0.0)], [p_m0, Vector2(u0, 0.5)], [p_m1, Vector2(u1, 0.5)],
			[p_m0, Vector2(u0, 0.5)], [p_o1, Vector2(u1, 1.0)], [p_m1, Vector2(u1, 0.5)],
			[p_m0, Vector2(u0, 0.5)], [p_o0, Vector2(u0, 1.0)], [p_o1, Vector2(u1, 1.0)],
		]:
			st.set_normal(Vector3.UP)
			st.set_uv(tri[1])
			st.add_vertex(tri[0])
	_smooth_ring = st.commit()
	return _smooth_ring

static func blob_node(parent: Node3D, ink: ShaderMaterial, title: String, boil := 0.24) -> MeshInstance3D:
	ink.set_shader_parameter(&"displacement", 0.0)
	ink.set_shader_parameter(&"blob_boil", boil)
	var piece := MeshInstance3D.new()
	piece.name = title
	piece.mesh = fire_blob_mesh()
	piece.material_override = ink
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	piece.custom_aabb = piece.mesh.get_aabb().grow(0.45)
	piece.visibility_range_end = 84.0
	parent.add_child(piece)
	piece.add_to_group(&"mesh_vfx_surfaces")
	return piece

static func ring_node(parent: Node3D, ink: ShaderMaterial, title: String) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	piece.name = title
	piece.mesh = smooth_ring_mesh()
	piece.material_override = ink
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	piece.custom_aabb = piece.mesh.get_aabb().grow(0.28)
	piece.visibility_range_end = 84.0
	parent.add_child(piece)
	piece.add_to_group(&"mesh_vfx_surfaces")
	return piece

static func material(mid: Color, shader: Shader = VOLUME) -> ShaderMaterial:
	var ink := ShaderMaterial.new()
	ink.shader = shader
	ink.set_shader_parameter(&"noise_texture", NOISE)
	ink.set_shader_parameter(&"hot_color", Color(1.0, 0.97, 0.9))
	ink.set_shader_parameter(&"mid_color", mid)
	ink.set_shader_parameter(&"edge_color", Color.from_hsv(fposmod(mid.h + 0.13, 1.0), 0.88, 0.14))
	ink.set_shader_parameter(&"hot_hdr", 3.3)
	ink.set_shader_parameter(&"mid_hdr", 1.1)
	ink.set_shader_parameter(&"noise_scale", 2.4)
	ink.set_shader_parameter(&"uv_speed", Vector2(0.13, -0.75))
	ink.set_shader_parameter(&"dissolve_progress", 0.0)
	ink.set_shader_parameter(&"charge_progress", 0.0)
	ink.set_shader_parameter(&"energy_strength", 1.0)
	if shader == VOLUME:
		ink.set_shader_parameter(&"scale_punch", 1.0)
		ink.set_shader_parameter(&"deformation", Vector3.ONE)
		ink.set_shader_parameter(&"displacement", 0.085)
	return ink

static func hit_overlay() -> ShaderMaterial:
	if _flash == null:
		_flash = ShaderMaterial.new()
		_flash.shader = HIT_FLASH
		_flash.set_shader_parameter(&"hdr_energy", 3.4)
		_flash.set_shader_parameter(&"surface_lift", 0.003)
	return _flash

static func node(parent: Node3D, id: String, ink: ShaderMaterial, title: String) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	piece.name = title
	piece.mesh = mesh(id)
	piece.material_override = ink
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	piece.custom_aabb = piece.mesh.get_aabb().grow(0.28)
	piece.visibility_range_end = 84.0
	parent.add_child(piece)
	piece.add_to_group(&"mesh_vfx_surfaces")
	return piece
