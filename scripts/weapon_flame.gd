extends Node3D
## A compact, local-space burning weapon end. The authority owns its lifetime;
## this node only switches the shared flame cards and its own sparks on or off.

const Fire = preload("res://scripts/world/fire_fx.gd")
const Textures = preload("res://scripts/world/texture_library.gd")
const Kit = preload("res://scripts/world/camp_kit.gd")

static var _flame_mesh: ArrayMesh
static var _ember_scene: PackedScene
var _embers: CPUParticles3D


func _ready() -> void:
	if _flame_mesh == null:
		var merged := Kit.Merged.new()
		var rng := RandomNumberGenerator.new()
		rng.seed = 71803
		# The foot overlaps the fuel; the tongue extends away from the grip.
		Fire.flame_cards(merged, Textures.flame_material(), rng, 0.42, -0.075)
		_flame_mesh = merged.commit(self, "Flames", false).mesh as ArrayMesh
	else:
		var flames := MeshInstance3D.new()
		flames.name = "Flames"
		flames.mesh = _flame_mesh
		flames.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(flames)
	if _ember_scene == null:
		_embers = Fire.embers(self, -0.12, 0.09, 8)
		_embers.lifetime = 0.50
		_embers.preprocess = 0.30
		_embers.initial_velocity_min = 0.20
		_embers.initial_velocity_max = 0.65
		_embers.gravity = Vector3(0.02, 0.12, 0.03)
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


func set_active(active: bool) -> void:
	if visible == active:
		return
	visible = active
	_embers.emitting = active
	process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
	if active:
		_embers.restart()
