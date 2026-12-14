extends Node3D
## The flame rises along local +Y. A wick, when present, burns back down -Y
## along the steel. The rigid core stays on the weapon, sparks leave its wake.

const Fire = preload("res://scripts/world/fire_fx.gd")
const Textures = preload("res://scripts/world/texture_library.gd")
const Kit = preload("res://scripts/world/camp_kit.gd")

static var _flame_mesh: ArrayMesh
static var _wick_mesh: ArrayMesh
static var _halo_mesh: QuadMesh
static var _ember_scene: PackedScene
var wick := 0.0
var _embers: CPUParticles3D


func _ready() -> void:
	if _flame_mesh == null:
		var merged := Kit.Merged.new()
		var rng := RandomNumberGenerator.new()
		rng.seed = 71803
		# The foot overlaps the fuel; the tongue extends away from the grip.
		# Slightly hotter and faster than a campfire. Keep the world atlas and
		# leave the shared camp material untouched.
		var paint := Textures.flame_material().duplicate() as ShaderMaterial
		paint.set_shader_parameter("glow", 1.8)
		paint.set_shader_parameter("rise_speed", 1.3)
		paint.set_shader_parameter("frame_rate", 9.0)
		Fire.flame_cards(merged, paint, rng, 0.39, -0.085)
		_flame_mesh = merged.commit(self, "Flames", false).mesh as ArrayMesh
	else:
		var flames := MeshInstance3D.new()
		flames.name = "Flames"
		flames.mesh = _flame_mesh
		flames.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(flames)
	if wick > 0.0: _add_wick()
	_add_halo()
	if _ember_scene == null:
		_embers = Fire.embers(self, -0.12, 0.065, 12)
		_embers.local_coords = false
		_embers.lifetime = 0.32
		_embers.preprocess = 0.0
		_embers.initial_velocity_min = 0.28
		_embers.initial_velocity_max = 0.94
		_embers.gravity = Vector3(0.02, 0.86, 0.03)
		_embers.scale_amount_min = 1.25
		_embers.scale_amount_max = 2.3
		_embers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_embers.emitting = false
		# Pack once: each end has independent particle simulation, while meshes,
		# materials and the cooling gradient remain shared immutable resources.
		_ember_scene = PackedScene.new()
		_ember_scene.pack(_embers)
	else:
		_embers = _ember_scene.instantiate() as CPUParticles3D
		add_child(_embers)
	visible = false
	process_mode = Node.PROCESS_MODE_DISABLED
	visibility_changed.connect(_sync_sparks)


## Alternating faces leave the sculpture readable through the moving sill of
## fire. One shared draw for the whole length, independent of swing speed.
func _add_wick() -> void:
	var strip: MeshInstance3D
	if _wick_mesh == null:
		var merged := Kit.Merged.new()
		var material := _flame_mesh.surface_get_material(0)
		for i in 24:
			var t := float(i) / 24.0
			var phase := fmod(0.618 * i, 1.0)
			var yaw := Basis(Vector3.UP, float(i) * 2.4)
			var foot := yaw * Vector3(0.0, t - 1.0, 0.02)
			var tilt := Basis(Vector3.RIGHT, 0.28 + 0.54 * phase)
			var size := Vector2(0.12 + t * 0.065, 0.17 + 0.14 * phase)
			merged.add(Fire.card_mesh(size, phase), Transform3D(yaw * tilt, foot), material)
		strip = merged.commit(self, "Edge", false)
		_wick_mesh = strip.mesh as ArrayMesh
	else:
		strip = MeshInstance3D.new()
		strip.name = "Edge"
		strip.mesh = _wick_mesh
		strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(strip)
	strip.scale.y = wick


## A soft additive corona remains visible end-on, without a moving light for
## each socket or an opaque outer shell that would hide the model.
func _add_halo() -> void:
	if _halo_mesh == null:
		var paint := StandardMaterial3D.new()
		paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		paint.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		paint.billboard_keep_scale = true
		paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		paint.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		paint.albedo_texture = Fire.soft_texture()
		paint.albedo_color = Color(1.0, 0.35, 0.045, 0.66)
		_halo_mesh = QuadMesh.new()
		_halo_mesh.size = Vector2(0.64, 0.64)
		_halo_mesh.material = paint
	var halo := MeshInstance3D.new()
	halo.mesh = _halo_mesh
	halo.position.y = 0.04
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(halo)


func set_active(active: bool) -> void:
	visible = active


func _sync_sparks() -> void:
	var active := is_visible_in_tree()
	process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
	_embers.emitting = active
	if active: _embers.restart()
