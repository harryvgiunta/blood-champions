extends RefCounted
## Each paid cut leaves one piece of cloth in world space, not a trail attached
## to the wrist. The second cut turns the nap over and snaps the slack out.
const Atelier := preload("res://scripts/vfx/atelier.gd")
const Impression := preload("res://scripts/vfx/weapon_impression.gd")
const SATIN := preload("res://scripts/vfx/schools/silk_reprise.gdshader")

static func cue(parent: Node3D, rig: Node3D, definition: Dictionary, cue_name: String,
		index: int, forward: Vector3, _aim: Vector3) -> void:
	if cue_name != "wave" or index < 0 or index > 1 or definition.get("id") != "silk_reprise":
		return
	var effect: Dictionary = definition["effect"]
	var reach := float(effect["radius"])
	var half_angle := deg_to_rad(float(effect["arc_degrees"]) * 0.5)
	var grip := Impression.blade_frame(rig, forward)
	var edge := grip.origin.lerp(Impression.blade_tip(rig, forward), 0.65)
	var root := Transform3D(grip.basis, rig.global_position)
	var edge_local := root.affine_inverse() * edge
	# wave_sides names the entry side, not a second sword: both receipts
	# sample the same fitted blade. Stand-in rigs keep the authored handedness.
	var sides: Array = effect.get("wave_sides", [])
	var side := 1.0 if index == 0 else -1.0
	if index < sides.size() and not is_zero_approx(float(sides[index])):
		side = signf(float(sides[index]))
	var paint := ShaderMaterial.new()
	paint.shader = SATIN
	paint.set_shader_parameter(&"needle", edge_local)
	paint.set_shader_parameter(&"reach", reach)
	paint.set_shader_parameter(&"sector", half_angle)
	paint.set_shader_parameter(&"entry_side", side)
	paint.set_shader_parameter(&"reverse_face", index == 1)
	var heavy := index == 1
	var mesh := Atelier.mesh(&"silk_reprise/reverse" if heavy else &"silk_reprise/bight", _cut.bind(heavy))
	var life := 0.34 if heavy else 0.29
	var cues: Array = definition.get("cues", [])
	if index + 1 < cues.size():
		life = minf(life, float(cues[index + 1]["at"]) - float(cues[index]["at"]))
	var cloth := Atelier.flash(parent, root, mesh, paint, life)
	cloth.extra_cull_margin = edge_local.length() + reach + 0.5

static func _cut(pen: Atelier.Pen, heavy: bool) -> void:
	_panel(pen, heavy, false)
	if not heavy:
		_panel(pen, false, true)

## Closed, creased cross section: width in Y, crown/thickness in Z. X is
## the pattern coordinate around the strike. One surface includes both tails.
static func _panel(pen: Atelier.Pen, heavy: bool, fork: bool) -> void:
	var rings: Array[PackedVector3Array] = []
	var half_width := 0.13 if heavy else (0.046 if fork else 0.077)
	for i in 49:
		var u := float(i) / 48.0
		var t := lerpf(0.12 if fork else 0.0, 0.96 if fork else 1.0, u)
		var waist := 0.26 + 0.74 * sin(PI * pow(u, 0.90))
		var width := half_width * waist
		var crest := width * (0.48 if heavy else 0.18)
		var hem := 0.006 * waist
		# The off-centre crown makes two different satin faces. On the
		# reverse the short face folds back sharply at the pale bound edge.
		var crown := width * (0.48 if heavy else -0.18)
		rings.append(PackedVector3Array([Vector3(t, -width, 0), Vector3(t, crown, crest),
			Vector3(t, width, -hem), Vector3(t, width, -2.0 * hem),
			Vector3(t, crown, crest - hem), Vector3(t, -width, -hem)]))
	pen.loft(rings, Color.WHITE, Vector2(float(fork), 0.0))
