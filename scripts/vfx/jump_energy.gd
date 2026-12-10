extends Node3D
## A world-space air-jump puff; the movement clock alone decides when it appears.
const Stock = preload("res://scripts/vfx/mesh_vfx_materials.gd")
const INK = preload("res://scripts/vfx/jump_energy.gdshader")
const GROUP := &"jump_energy_clouds"
const SECONDS := 0.46
const LOBES := [Vector3(-0.17, 0.0, -0.08), Vector3(0.17, 0.02, -0.04),
	Vector3(-0.03, 0.015, 0.17), Vector3(0.02, 0.06, -0.15)]

var age := 0.0
var ink: ShaderMaterial

static func spawn(parent: Node3D, feet: Vector3) -> void:
	var puff := new()
	puff.name = "JumpEnergy"
	puff.top_level = true
	puff.ink = ShaderMaterial.new()
	puff.ink.shader = INK
	puff.ink.set_shader_parameter(&"noise_texture", Stock.NOISE)
	parent.add_child(puff)
	puff.global_position = feet + Vector3.DOWN * 0.12
	puff.add_to_group(GROUP)
	for i in LOBES.size():
		var lobe := Stock.node(puff, "impact_dome", puff.ink, "Cloud%d" % i)
		lobe.custom_aabb = AABB(Vector3.ONE * -0.75, Vector3.ONE * 1.5)
		lobe.position = LOBES[i]
		lobe.scale = Vector3(0.60, 0.28, 0.52) * (1.0 - i * 0.07)
		lobe.rotation.y = i * 2.4

func _process(delta: float) -> void:
	age += delta
	if age >= SECONDS:
		queue_free()
		return
	ink.set_shader_parameter(&"phase", age / SECONDS)
