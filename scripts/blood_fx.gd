extends RefCounted
## Blood presentation shared by the frontier, arena and delve.
##
## The project renders with the GL Compatibility backend, which does not draw
## `Decal` nodes. Ground blood is therefore a small mesh patch conformed to the
## surface by physics rays, while body and weapon blood are bone- or
## weapon-parented wet blotches. A per-scene `BloodField` owns the 60-second
## spatter lifetime, the five-minute death pools, the fade and the render
## budget. Damage authority never changes: every call here is cosmetic and safe
## to skip on a peer that did not apply the damage.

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
## Resolved at field construction to avoid a preload cycle with blood_field.gd.
const FIELD_PATH := "res://scripts/blood_field.gd"

static var _patch_materials: Array[StandardMaterial3D] = []
static var _soak_materials: Array[StandardMaterial3D] = []
static var _pool_material: StandardMaterial3D
static var _footprint_material: StandardMaterial3D
static var _blot_material: StandardMaterial3D
static var _blot_mesh: SphereMesh
static var _drop_mesh: SphereMesh
static var _drop_material: StandardMaterial3D
static var _prepared := false

# --- public entry points ---------------------------------------------------

static func impact(parent: Node, at: Vector3, direction: Vector3, amount: float,
		headshot: bool = false) -> void:
	if amount <= 0.0:
		return
	var field := field_for(parent)
	if field != null:
		field.impact(at, direction, amount, headshot)

static func wound(parent: Node, rig: Node3D, at: Vector3, amount: float,
		headshot: bool = false, lethal: bool = false, scale: float = 1.0) -> void:
	if amount <= 0.0 and not lethal:
		return
	var field := field_for(parent)
	if field != null:
		field.wound(rig, at, amount, headshot, lethal, scale)

## A decapitation: the neck's fountain, with the floor around it soaked. Used
## once when a head leaves and again by the spurts that follow it.
static func arterial(parent: Node, at: Vector3, direction: Vector3,
		amount: float, scale: float = 1.0) -> void:
	if amount <= 0.0:
		return
	var field := field_for(parent)
	if field != null:
		field.arterial(at, direction, amount, scale)

## Blood from someone else landing on this body: the limb of a clawed or fanged
## attacker, with no second floor decal under it.
static func bloodied(parent: Node, rig: Node3D, at: Vector3, amount: float,
		scale: float = 1.0) -> void:
	if amount <= 0.0:
		return
	var field := field_for(parent)
	if field != null:
		field.bloodied(rig, at, amount, scale)

## A melee kill throws the victim's blood back over the killer: chest and face
## are doused, scaled by how close the blow landed. Only a real melee kill calls
## this — a distant arrow or throw leaves the shooter clean.
static func spatter_kill(attacker: Node3D, rig: Node3D, contact: Vector3,
		amount: float) -> void:
	if not is_instance_valid(attacker) or not is_instance_valid(rig) \
			or amount <= 0.0:
		return
	var field := field_for(attacker)
	if field == null:
		return
	var offset := contact - attacker.global_position
	offset.y = 0.0
	var distance := offset.length()
	var forward := offset / distance if distance > 0.001 \
		else -attacker.global_basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.0001:
		forward = Vector3.FORWARD
	forward = forward.normalized()
	var reach := clampf(1.7 / maxf(distance, 0.35), 0.5, 1.0)
	var scale := 1.0
	if attacker.has_method("blood_scale"):
		scale = float(attacker.blood_scale())
	var chest: Vector3 = attacker.global_position + Vector3.UP * 1.15 \
		+ forward * 0.22
	var face: Vector3 = attacker.global_position + Vector3.UP * 1.62 \
		+ forward * 0.14
	field.bloodied(rig, chest, amount * reach, scale)
	field.bloodied(rig, face, amount * reach * 0.65, scale)

## The mob that landed the blow wears the result. A held blade takes a coating
## through `blood_weapon_anchor`; a natural weapon takes a soak on the claw,
## paw or muzzle that struck.
static func stain_attacker(attacker: Node, amount: float) -> void:
	if not is_instance_valid(attacker) or amount <= 0.0:
		return
	var scale := 1.0
	if attacker.has_method("blood_scale"):
		scale = float(attacker.blood_scale())
	if attacker.has_method("blood_weapon_anchor"):
		var weapon: Node3D = attacker.blood_weapon_anchor()
		if is_instance_valid(weapon):
			stain_weapon_node(weapon, amount, scale)
			return
	if not attacker.has_method("blood_rig") \
			or not attacker.has_method("blood_strike_point"):
		return
	var rig = attacker.blood_rig()
	if not is_instance_valid(rig):
		return
	bloodied(attacker, rig, attacker.blood_strike_point(), amount * 0.85, scale)

static func stain_weapon(rig: Node, amount: float, hand: String = "") -> void:
	if not is_instance_valid(rig) or amount <= 0.0:
		return
	if not rig.has_method("blood_weapon_anchor"):
		return
	var anchor: Node3D = rig.blood_weapon_anchor(hand)
	if not is_instance_valid(anchor):
		return
	var scale := 0.8
	if rig.has_method("blood_scale"):
		scale = float(rig.blood_scale())
	stain_weapon_node(anchor, amount, scale)

static func stain_weapon_node(anchor: Node3D, amount: float, scale: float = 1.0) -> void:
	if not is_instance_valid(anchor) or amount <= 0.0 or not anchor.is_inside_tree():
		return
	var field := field_for(anchor)
	if field != null:
		field.stain_weapon(anchor, amount, clampf(scale, 0.3, 2.5))

static func stain_projectile(node: Node3D, amount: float) -> void:
	if not is_instance_valid(node) or amount <= 0.0 or not node.is_inside_tree():
		return
	var field := field_for(node)
	if field != null:
		field.stain_projectile(node, amount)

## Finds the per-scene blood owner, creating it under the current scene root on
## the first wound. Called only from real damage events.
static func field_for(parent: Node) -> Node:
	if not is_instance_valid(parent):
		return null
	var tree := parent.get_tree()
	if tree == null:
		return null
	var root := tree.current_scene
	if root == null:
		root = tree.root
	if root == null:
		return null
	var existing := root.get_node_or_null("BloodField")
	if existing != null:
		return existing
	var script := load(FIELD_PATH)
	if script == null:
		return null
	var field: Node = script.new()
	field.name = "BloodField"
	root.add_child(field)
	return field

# --- shared art ------------------------------------------------------------

static func splat_texture(variant: int = -1) -> Texture2D:
	if variant < 0:
		variant = randi() % SPLAT_VARIANTS
	return SPLATS[clampi(variant, 0, SPLAT_VARIANTS - 1)]

static func pool_texture() -> Texture2D:
	return POOL

static func patch_material(variant: int = -1) -> StandardMaterial3D:
	_prepare()
	if variant < 0:
		variant = randi() % SPLAT_VARIANTS
	return _patch_materials[clampi(variant, 0, _patch_materials.size() - 1)]

## Blood soaked into cloth or hide: a flat unshaded dye with a crisp rim, so a
## stain reads as colour on the garment instead of a lit blob sitting on top of
## it.
static func soak_material(variant: int = -1) -> StandardMaterial3D:
	_prepare()
	if variant < 0:
		variant = randi() % SPLAT_VARIANTS
	return _soak_materials[clampi(variant, 0, _soak_materials.size() - 1)]

static func pool_material() -> StandardMaterial3D:
	_prepare()
	return _pool_material

## Solid unshaded blood for footprints: the patch geometry is the foot shape,
## so a flat colour (not a circular splat texture) is what makes it read as a
## foot instead of a blob.
static func footprint_material() -> StandardMaterial3D:
	_prepare()
	return _footprint_material

static func blot_material() -> StandardMaterial3D:
	_prepare()
	return _blot_material

static func blot_mesh() -> SphereMesh:
	_prepare()
	return _blot_mesh

static func drop_mesh() -> SphereMesh:
	_prepare()
	return _drop_mesh

static func drop_material() -> StandardMaterial3D:
	_prepare()
	return _drop_material

# --- share art -------------------------------------------------------------

## Prepare the small shared material palette before combat. Its mipmapped stain
## textures ship pre-baked by tools/bake_blood.gd; entry never walks their pixels.
static func prewarm() -> void:
	_prepare()

static func _prepare() -> void:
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

