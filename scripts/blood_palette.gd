extends RefCounted
## Imported stain textures and shared materials. Kept separate from scene
## dispatch so BloodFx can preload the field and its garment data without a cycle.
const LIFETIME := 60.0
const FADE_SECONDS := 3.0
## Pooled blood outlives the spray: it stays under a body for as long as the
## corpse lies there (`scripts/corpse_hold.gd` holds corpses for five minutes).
const POOL_LIFETIME := 300.0
const SPLATS := [
	preload("res://assets/vfx/blood/splat_0.png"), preload("res://assets/vfx/blood/splat_1.png"),
	preload("res://assets/vfx/blood/splat_2.png"),
]
const SOAKS := [
	preload("res://assets/vfx/blood/soak_0.png"), preload("res://assets/vfx/blood/soak_1.png"),
	preload("res://assets/vfx/blood/soak_2.png"),
]
const SPLAT_VARIANTS := 3
const POOL := preload("res://assets/vfx/blood/pool.png")
const FOOTPRINT := preload("res://assets/vfx/blood/footprint.png")
const BLOOD_TINT_SHADER := preload("res://scripts/world/shaders/blood_tint.gdshader")
static var _patch_materials: Array[StandardMaterial3D] = []
static var _soak_materials: Array[StandardMaterial3D] = []
static var _pool_material: StandardMaterial3D
static var _footprint_material: StandardMaterial3D
static var _blot_material: StandardMaterial3D
static var _blot_mesh: SphereMesh
static var _drop_mesh: SphereMesh
static var _drop_material: StandardMaterial3D
static var _prepared := false

# --- shared art ------------------------------------------------------------

static func splat_texture(variant: int = -1) -> Texture2D:
	if variant < 0:
		variant = randi() % SPLAT_VARIANTS
	return SPLATS[clampi(variant, 0, SPLAT_VARIANTS - 1)]

static func pool_texture() -> Texture2D:
	return POOL

static func patch_material(variant: int = -1) -> StandardMaterial3D:
	prepare()
	if variant < 0:
		variant = randi() % SPLAT_VARIANTS
	return _patch_materials[clampi(variant, 0, _patch_materials.size() - 1)]

## Blood soaked into cloth or hide: a flat unshaded dye with a crisp rim, so a
## stain reads as colour on the garment instead of a lit blob sitting on top of
## it.
static func soak_material(variant: int = -1) -> StandardMaterial3D:
	prepare()
	if variant < 0:
		variant = randi() % SPLAT_VARIANTS
	return _soak_materials[clampi(variant, 0, _soak_materials.size() - 1)]

static func pool_material() -> StandardMaterial3D:
	prepare()
	return _pool_material

## Solid unshaded blood for footprints: the patch geometry is the foot shape,
## so a flat colour (not a circular splat texture) is what makes it read as a
## foot instead of a blob.
static func footprint_material() -> StandardMaterial3D:
	prepare()
	return _footprint_material

static func blot_material() -> StandardMaterial3D:
	prepare()
	return _blot_material

static func blot_mesh() -> SphereMesh:
	prepare()
	return _blot_mesh

static func drop_mesh() -> SphereMesh:
	prepare()
	return _drop_mesh

static func drop_material() -> StandardMaterial3D:
	prepare()
	return _drop_material

## Per-rig blood tint pass applied to armor/body surfaces via `next_pass`.
static func new_blood_tint_material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = BLOOD_TINT_SHADER
	mat.set_meta("blood_tint", true)
	mat.set_shader_parameter(&"amount", 0.0)
	return mat


static func prepare() -> void:
	if _prepared:
		return
	_prepared = true
	_blot_material = StandardMaterial3D.new()
	_blot_material.albedo_color = Color(0.235, 0.008, 0.006, 1.0)
	_blot_material.roughness = 0.16
	_blot_material.metallic = 0.02

	_blot_mesh = SphereMesh.new()
	_blot_mesh.radius = 1.0
	_blot_mesh.height = 2.0
	_blot_mesh.radial_segments = 8
	_blot_mesh.rings = 4

	_drop_mesh = SphereMesh.new()
	_drop_mesh.radius = 1.0
	_drop_mesh.height = 2.0
	_drop_mesh.radial_segments = 5
	_drop_mesh.rings = 3

	_drop_material = StandardMaterial3D.new()
	# CPUParticles3D instance colors do not tint a StandardMaterial3D on the
	# compatibility renderer, so the blood tint lives on the shared material.
	_drop_material.albedo_color = Color(0.31, 0.022, 0.017, 1.0)
	_drop_material.vertex_color_use_as_albedo = false
	_drop_material.roughness = 0.48

	_patch_materials.clear()
	_soak_materials.clear()
	for variant in SPLAT_VARIANTS:
		var material := StandardMaterial3D.new()
		material.albedo_texture = SPLATS[variant]
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		material.render_priority = 0
		_patch_materials.append(material)
		# Unshaded flat colour: the stain reads as a dye on the cloth, not a
		# lit blob. A lit dark-red patch on a dark hood vanishes in shadow.
		var soak := StandardMaterial3D.new()
		soak.albedo_texture = SOAKS[variant]
		soak.albedo_color = [Color(1.0, 0.90, 0.88), Color(0.94, 0.80, 0.76),
			Color(0.86, 0.70, 0.66)][variant]
		soak.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		soak.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		soak.cull_mode = BaseMaterial3D.CULL_DISABLED
		soak.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		soak.render_priority = 1
		_soak_materials.append(soak)
	_pool_material = StandardMaterial3D.new()
	_pool_material.albedo_texture = POOL
	_pool_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_pool_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_pool_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_pool_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_footprint_material = StandardMaterial3D.new()
	_footprint_material.albedo_texture = FOOTPRINT
	_footprint_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_footprint_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_footprint_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_footprint_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

