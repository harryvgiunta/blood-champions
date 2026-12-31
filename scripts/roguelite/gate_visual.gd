class_name RogueliteGateVisual
extends Node3D
## A gate out of a cleared level: an authored doorway with the biome's sheet
## standing in its opening.
##
## `assets/props/gates/ironwood_gates.glb` carries all three doors - the wood's
## coursed granite, the devils' basalt hung with bone, the clones' turned-out
## body - each a single mesh with its own Cycles-baked surfaces. This node keeps
## the one the biome asked for, lays the promise's sheet in the opening and sets
## the lamp that spills out of it.
##
## The larger floating casting names the reward; the smaller names the route.
## Neither shares the depth plane of the storm behind it.

const SCENE := preload("res://assets/props/gates/ironwood_gates.glb")
const SHEET := preload("res://scripts/roguelite/portal_sheet.gdshader")
const Seal := preload("res://scripts/roguelite/portal_seal.gd")
const TEMPEST := preload("res://assets/props/gates/portal_tempest.png")
const VARIANTS := {
	"wilderness": "Gate_Watchers", "caves": "Gate_Demons", "arena": "Gate_Clones",
	"drowned_causeway": "Gate_Causeway", "pale_gorge": "Gate_Glacier",
}
## The opening the sheet fills, in metres, and where the lamp sits in front of it.
const OPENING := Vector2(2.0, 2.9)
const CENTRE := Vector3(0.0, 1.60, 0.02)
const LAMP := Vector3(0.0, 1.70, 0.62)
const PULSE_HZ := 0.35

var biome := "wilderness"
var glow := Color(0.48, 0.78, 0.52)
var _light: OmniLight3D
var _clock := 0.0


func setup(biome_id: String, colour: Color, reward: String, kind: String) -> void:
	biome = biome_id
	glow = colour
	var instance: Node = SCENE.instantiate()
	# Both infernal destinations use the horned arch and its matching seal.
	var frame := "caves" if biome == "sanctuary" else biome
	if not VARIANTS.has(frame):
		frame = "wilderness"
	var wanted := str(VARIANTS[frame])
	var chosen: Node3D = null
	for child in instance.get_children():
		if str(child.name) == wanted:
			chosen = child
	for child in instance.get_children():
		if child != chosen:
			instance.remove_child(child)
			child.free()
	if chosen == null:
		if instance.get_child_count() == 0:
			instance.free()
			return
		chosen = instance.get_child(0) as Node3D
	instance.remove_child(chosen)
	instance.free()
	# The GLB lays its three variants out along +x so the bake sheet can render
	# them side by side. The one kept stands on the prop's own origin, so the
	# sheet and the lamp below sit in its opening.
	chosen.position = Vector3.ZERO
	add_child(chosen)
	var sheet := ShaderMaterial.new()
	sheet.shader = SHEET
	sheet.set_shader_parameter("tempest", TEMPEST)
	sheet.set_shader_parameter("pigment", glow)
	sheet.set_shader_parameter("phase", float(posmod(reward.hash(), 628)) * 0.01)
	var quad := QuadMesh.new()
	quad.size = OPENING
	var mouth := MeshInstance3D.new()
	mouth.name = "Sheet"
	mouth.mesh = quad
	mouth.material_override = sheet
	mouth.position = CENTRE
	mouth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mouth)
	var route := kind if kind in ["market", "shop", "boss"] else frame
	Seal.new().mount(self, "Reward", reward, CENTRE + Vector3.UP * 0.11, 1.19, glow)
	Seal.new().mount(self, "Route", route, CENTRE - Vector3.UP * 0.95, 0.48, glow)
	_light = OmniLight3D.new()
	_light.name = "GateGlow"
	_light.light_color = glow
	_light.light_energy = 5.0
	_light.omni_range = 12.0
	_light.position = LAMP
	add_child(_light)


func _process(delta: float) -> void:
	if _light == null:
		return
	_clock = fmod(_clock + delta * TAU * PULSE_HZ, TAU)
	var breathe := 0.5 + 0.5 * sin(_clock)
	_light.light_energy = 4.6 + 1.1 * breathe
