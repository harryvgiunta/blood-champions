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
