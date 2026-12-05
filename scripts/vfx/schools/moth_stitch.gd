extends RefCounted
## A single wing hinged on the sampled knife edge. Its return is a new
## impression at the second puncture, not a follower or a delayed attack.
const Atelier = preload("res://scripts/vfx/atelier.gd")
const Socket = preload("res://scripts/vfx/weapon_impression.gd")
const Ink = preload("res://scripts/vfx/schools/moth_stitch.gdshader")

# From the hard leading spar to the torn hind lobe. XY in metres, Z in
# blade lengths. The unequal teeth cut the silhouette, not just its colour.
const HEM := [
	Vector3(.023,.026,-.96), Vector3(.19,.155,-.94), Vector3(.36,.232,-.84),
	Vector3(.445,.24,-.71), Vector3(.393,.164,-.63), Vector3(.422,.157,-.57),
	Vector3(.354,.090,-.52), Vector3(.390,.074,-.46), Vector3(.302,.013,-.39),
	Vector3(.338,-.016,-.34), Vector3(.238,-.053,-.30), Vector3(.278,-.103,-.23),
	Vector3(.178,-.097,-.18), Vector3(.197,-.168,-.07), Vector3(.107,-.116,-.10),
	Vector3(.081,-.115,-.06), Vector3(.023,-.022,-.08)]
const RADIAL := 4

static func cue(parent: Node3D, rig: Node3D, definition: Dictionary, cue_name: String,
		index: int, forward: Vector3, _aim: Vector3) -> void:
	if cue_name != "arc" or index not in [0, 1] or not is_instance_valid(parent) or not is_instance_valid(rig):
		return
	var at := Socket.blade_frame(rig, forward)
	var blade := Socket.blade_tip(rig, forward) - at.origin
	if not rig.has_method(&"get_blade_tip") or blade.length_squared() < .0001:
		# A SignPose without a hand reports its feet for *both* sockets.
		at.origin = rig.global_position + at.basis * Vector3(.25, 1.10, -.16)
		if rig.has_method(&"blood_weapon_anchor"):
			var grip := rig.call(&"blood_weapon_anchor") as Node3D
			if is_instance_valid(grip): at.origin = grip.global_position
		blade = -at.basis.z * .32
	var axis := blade.normalized()
	var cheek := at.basis.x.slide(axis)
	if cheek.length_squared() < .04: cheek = at.basis.y.slide(axis)
	cheek = cheek.normalized()
	at.basis = Basis(cheek, cheek.cross(axis), -axis)
	# A short shiv cannot turn into the metre-long fallback edge.
	var length_m := minf(blade.length(), .48)
	var breadth := clampf(length_m / .34, .64, 1.0)
	at = at.scaled_local(Vector3(breadth, breadth, length_m))
	var paint := ShaderMaterial.new()
	paint.shader = Ink
	paint.set_shader_parameter(&"returning", index == 1)
	var life := .24 if index == 0 else .26
	var cues: Array = definition.get("cues", [])
	if index == 0 and cues.size() >= 2:
		life = minf(life, float(cues[1].at) - float(cues[0].at))
	var mark := Atelier.flash(parent, at, Atelier.mesh(&"moth_stitch/membrane", _wing), paint, life)
	mark.extra_cull_margin = .15

static func _point(i: int, s: float) -> Vector3:
	var u := float(i) / (HEM.size() - 1)
	var hinge := Vector3(.011, .006 * sin(TAU * u), lerpf(-.95,-.08,u))
	var cupped := .068 * sin(PI * u) * sin(PI * s)
	return hinge.lerp(HEM[i], s) + Vector3(0, cupped, -.11 * cupped)

static func _wing(pen) -> void:
	var sectors := HEM.size() - 1
	for i in sectors:
		for j in RADIAL:
			var a := float(j) / RADIAL
			var b := float(j + 1) / RADIAL
			# UV2 + local quad UV reconstructs one continuous wing chart.
			pen.quad(_point(i, a), _point(i + 1, a), _point(i + 1, b), _point(i, b),
				Color.WHITE, Vector2(float(i) / sectors, a))
	# A snag of silk at the hindwing; when the membrane folds it draws
	# tight against the seam. Taper the ends instead of a flat cut-off.
	pen.tube(PackedVector3Array([HEM[13], Vector3(.155,-.183,-.045),
		Vector3(.10,-.190,-.055),Vector3(.045,-.171,-.13),Vector3(.026,-.12,-.25),
		Vector3(.035,-.080,-.36),Vector3(.059,-.072,-.38)]),
		PackedFloat32Array([.003,.0055,.0055,.005,.004,.003,.0008]), 6, Color.BLACK)
