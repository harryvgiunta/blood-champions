class_name SonarFront
extends Node3D
## Presentation only: closed acoustic wavefronts, local -Z travel, +Z wake.
## INSTANCE_CUSTOM keeps one immutable material shared on Compatibility too.
const RING = preload("res://assets/vfx/sonar/sonar_ring.glb")
const WAVE = preload("res://scripts/vfx/sonar_wave.gdshader")
const FRONT_COUNT := 3
const LAGS := [0.0, 0.11, 0.26]
const STRENGTHS := [1.0, 0.43, 0.17]
static var _mesh: Mesh
static var _material: ShaderMaterial
var _fronts: MultiMesh
var _draw: MultiMeshInstance3D
var _radius := 0.35
var _energy := 1.0
var _progress := 0.0
var _echo := false
var _phase := 0.0

func _ready() -> void:
	if _mesh == null:
		var imported := RING.instantiate()
		var pieces := imported.find_children("*", "MeshInstance3D", true, false)
		assert(pieces.size() == 1, "Sonar requires its single authored tubular ring")
		_mesh = (pieces[0] as MeshInstance3D).mesh
		imported.free()
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = WAVE
	_fronts = MultiMesh.new()
	_fronts.transform_format = MultiMesh.TRANSFORM_3D
	_fronts.use_custom_data = true
	_fronts.mesh = _mesh
	_fronts.instance_count = FRONT_COUNT
	_draw = MultiMeshInstance3D.new()
	_draw.name = "AcousticWavefronts"
	_draw.multimesh = _fronts
	_draw.material_override = _material
	_draw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_draw)
	_update_fronts()

func set_wave(front_radius: float, energy: float, progress: float, is_echo: bool, phase: float = 0.0) -> void:
	_radius = maxf(front_radius, 0.001)
	_energy = clampf(energy, 0.0, 1.0)
	_progress = clampf(progress, 0.0, 1.0)
	_echo = is_echo
	_phase = phase
	if _fronts != null:
		_update_fronts()

func _update_fronts() -> void:
	_draw.visible = _energy > 0.001 and _progress < 1.0
	# Wave displacement is bounded by 1.043*r in XY, 0.014*r in Z,
	# plus the tubular section (at most 0.045m) and the final trailing offset.
	var extent := _radius * 1.06 + 0.06
	var axial := _radius * 0.014 + 0.06
	var wake := 0.26 * (0.65 + _radius * 0.28)
	_fronts.custom_aabb = AABB(Vector3(-extent, -extent, -axial), Vector3(extent * 2.0, extent * 2.0, axial * 2.0 + wake))
	for index in FRONT_COUNT:
		var lag: float = LAGS[index]
		var radius := maxf(0.001, _radius * (1.0 - lag))
		var offset := lag * (0.65 + _radius * 0.28)
		_fronts.set_instance_transform(index, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, offset)))
		# Signed progress packs call/echo without per-instance shader uniforms.
		var mode := (1.0 + _progress) * (-1.0 if _echo else 1.0)
		_fronts.set_instance_custom_data(index, Color(radius, _energy * STRENGTHS[index], mode, _phase - lag * 0.7))
