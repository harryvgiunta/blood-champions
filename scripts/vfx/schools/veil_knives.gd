extends RefCounted
## Knife air is squeezed off the weapon, not painted at the end of its reach.
## The blink takes a shoulder fitting at each paid endpoint, never a body print.

const Atelier = preload("res://scripts/vfx/atelier.gd")
const Ink = preload("res://scripts/vfx/schools/veil_knives.gdshader")
const PUNCTURE := 0
const PLEAT := 1
const DEPART := 2
const ARRIVE := 3

static func cue(parent: Node3D, rig: Node3D, definition: Dictionary, cue_name: String,
		index: int, forward: Vector3, _aim: Vector3) -> void:
	if not is_instance_valid(parent) or not is_instance_valid(rig): return
	var id := str(definition.get("id", ""))
	if id == "backstab" and cue_name in ["blink", "reentry"]:
		var opening := cue_name == "reentry"
		var mesh := Atelier.mesh(&"veil_knives/peel" if opening else &"veil_knives/gather",
			_mantle.bind(opening))
		_impress(parent, _fitting(rig), mesh, ARRIVE if opening else DEPART, 0.33 if opening else 0.26)
		return
	if not ((id in ["quick_stab", "knife_work"] and cue_name == "arc") or (id == "backstab" and cue_name == "stab")):
		return
	var at := _weapon_frame(rig, forward)
	if id == "knife_work":
		# A pickup, a rolled-under return and a flatter final beat. Only the
		# performed stroke is made; no persistent triplet at a guessed contact.
		const ROLL := [-0.58, 0.81, -0.14]
		var beat := clampi(index, 0, 2)
		at.basis *= Basis(Vector3.BACK, ROLL[beat])
		_impress(parent, at, Atelier.mesh(&"veil_knives/bellows", _bellows), PLEAT, 0.18 if beat < 2 else 0.22)
	else:
		if id == "backstab":
			at.basis *= Basis(Vector3.BACK, -0.68)
			at = at.scaled_local(Vector3(0.86, 0.84, 0.79))
		_impress(parent, at, Atelier.mesh(&"veil_knives/intake", _intake), PUNCTURE, 0.23)

static func _impress(parent: Node3D, at: Transform3D, mesh: Mesh, motif: int, life: float) -> void:
	var ink := ShaderMaterial.new()
	ink.shader = Ink
	ink.set_shader_parameter(&"motif", motif)
	var cloth := Atelier.flash(parent, at, mesh, ink, life)
	cloth.extra_cull_margin = 0.9 if motif >= DEPART else 0.25

# Local -Z follows the sampled steel, +X the outside of the guard. A blade
# pointed nearly straight up or across the body still gets an open channel.
static func _weapon_frame(rig: Node3D, forward: Vector3) -> Transform3D:
	var axis := forward.normalized()
	if axis.is_zero_approx(): axis = -rig.global_basis.z.normalized()
	var grip := rig.to_global(Vector3(0.24, 1.03, -0.20))
	var sampled := false
	if rig.has_method(&"get_blade_base") and rig.has_method(&"get_blade_tip"):
		var base: Vector3 = rig.call(&"get_blade_base", "right")
		var tip: Vector3 = rig.call(&"get_blade_tip", "right")
		if base.distance_squared_to(tip) > 0.0001:
			axis = base.direction_to(tip)
			grip = base
			sampled = true
	if not sampled and rig.has_method(&"blood_weapon_anchor"):
		var held := rig.call(&"blood_weapon_anchor") as Node3D
		if is_instance_valid(held): grip = held.global_position
	var side := rig.global_basis.x.slide(axis)
	if side.length_squared() < 0.06: side = rig.global_basis.y.slide(axis)
	side = side.normalized()
	return Transform3D(Basis(side, side.cross(axis), -axis), grip)

# A received pose is the endpoint; the local performer's shoulder/hip
# relation may supply its fit but may not replace it with a delayed position.
static func _fitting(rig: Node3D) -> Transform3D:
	var source := rig
	if rig.has_meta(&"sign_source_rig"):
		var live := rig.get_meta(&"sign_source_rig") as Node3D
		if is_instance_valid(live): source = live
	var form := Transform3D(Basis.IDENTITY, Vector3(0.0, 1.44, 0.0))
	if source.has_method(&"get_joint_positions"):
		var joints: Dictionary = source.call(&"get_joint_positions")
		var right := source.to_local(joints.right_shoulder)
		var left := source.to_local(joints.left_shoulder)
		var hip := source.to_local((Vector3(joints.right_hip) + Vector3(joints.left_hip)) * 0.5)
		form.origin = (right + left) * 0.5
		var up := hip.direction_to(form.origin)
		var side := (right - left).slide(up).normalized()
		if not side.is_zero_approx() and not up.is_zero_approx():
			if side.cross(up).z < 0: side = -side
			var size := clampf(right.distance_to(left) / 0.39, 0.74, 1.42)
			form.basis = Basis(side, up, side.cross(up)).scaled(Vector3.ONE * size)
	return rig.global_transform * form

# Cross sections with a dimple pressed into the return cheek, rolled about
# their spines; even in axial view there is a thick curled lip and a cavity.
static func _pocket(pen, root: Vector3, run: Vector3, bow: Vector3, breadth: float,
		depth: float, twist: float, lag: float, dye: float) -> void:
	var rings: Array[PackedVector3Array] = []
	for i in 17:
		var t := i / 16.0
		var bulge := pow(maxf(0.0, sin(PI * t)), 0.57)
		var radius := 0.022 + 0.978 * bulge
		var centre := root + t * run + sin(PI * t) * bow
		var roll := twist * (t - 0.32) + 0.36 * sin(TAU * t)
		var ring := PackedVector3Array()
		for j in 20:
			var a := TAU * j / 20.0
			var c := cos(a)
			var s := sin(a)
			var cross_cut := Vector2(breadth * (c + 0.23 * cos(2.0 * a)),
				depth * (s + 0.75 * c * c - 0.42 + 0.17 * sin(3.0 * a)))
			cross_cut = cross_cut.rotated(roll) * radius
			ring.append(centre + Vector3(cross_cut.x, cross_cut.y, 0))
		rings.append(ring)
	pen.loft(rings, Color.WHITE, Vector2(lag, dye))

static func _intake(pen) -> void:
	# One scooped, axial pressure pocket with a shorter folded-back cheek.
	_pocket(pen, Vector3(0.22, 0.03, 0.17), Vector3(-0.075, -0.08, -0.57),
		Vector3(0.09, 0.08, 0.01), 0.124, 0.092, 2.5, 0.08, 0.39)
	_pocket(pen, Vector3(0.24, -0.01, 0.11), Vector3(-0.085, -0.085, -0.37),
		Vector3(0.017, -0.07, 0.02), 0.105, 0.058, -1.76, 0.71, 0.72)

static func _bellows(pen) -> void:
	# Short bias-cut tucks fanning away from one pinch, not blade copies.
	_pocket(pen, Vector3(0.16, 0.0, -0.18), Vector3(0.14, 0.14, 0.32),
		Vector3(0.055, 0.07, 0), 0.115, 0.079, -2.05, 0.16, 0.69)
	_pocket(pen, Vector3(0.18, -0.01, -0.15), Vector3(0.19, -0.08, 0.26),
		Vector3(0.056, 0.001, 0), 0.097, 0.068, 2.25, 0.52, 0.25)
	_pocket(pen, Vector3(0.17, -0.025, -0.13), Vector3(0.075, -0.17, 0.22),
		Vector3(0.044, -0.028, 0), 0.081, 0.053, 1.2, 0.78, 0.48)

static func _mantle(pen, opening: bool) -> void:
	# No head, limbs or front bib: an overlapping back and two fluted gores.
	# The arrival is already unbuttoned on the knife side and rolls off the back.
	_gore(pen, -0.45 if opening else -0.19, 1.36, 0.98, 0.27, 0.15, 0.44)
	_gore(pen, -1.29 if opening else -1.12, 0.90, 0.76, 0.32, 0.65, 0.81)
	_gore(pen, 0.63 if opening else 0.90, 0.70, 0.60, 0.34, 0.43, 0.29)

static func _gore(pen, bearing: float, sweep: float, length: float, stand: float, lag: float, dye: float) -> void:
	var rings: Array[PackedVector3Array] = []
	const HALF := 18
	for i in 17:
		var t := i / 16.0 # fitted yoke to the free hem
		var drape := smoothstep(0.0, 0.47, t)
		var ring := PackedVector3Array()
		for j in 2 * HALF:
			var phi := PI * j / HALF
			var u := cos(phi)
			var a := bearing + u * sweep * lerpf(0.72, 1.0, drape) - 0.30 * t * t
			var pleat := cos(u * 6.7 + lag * 2.6 + 1.55 * t - 0.4 * sin(t * PI))
			var lip := 0.018 + 0.022 * sin(t * PI) + 0.016 * t * t
			var radius := lerpf(stand * 0.79, stand + 0.095 * t, drape)
			radius += pleat * (0.023 + 0.067 * drape) + lip * sin(phi)
			var hem := 0.14 * u + 0.07 * pleat + 0.09 * u * u
			var h := 0.017 - 0.096 * u * u - t * length + t * t * hem
			ring.append(Vector3(sin(a) * radius, h, cos(a) * radius + 0.095 * t * t))
		rings.append(ring)
	var weave := Vector2(lag, dye)
	pen.loft(rings, Color.WHITE, weave, false)
	# Close across the actual corrugation. A centre fan would bridge its valleys.
	for end in 2:
		var r := rings[0 if end == 0 else rings.size() - 1]
		for j in HALF:
			var n := j + 1
			var b := (2 * HALF - j) % (2 * HALF)
			var c := 2 * HALF - n
			if j < HALF - 1:
				pen.tri(r[j], r[c] if end == 0 else r[n], r[n] if end == 0 else r[c], Color.WHITE, weave)
			if j > 0:
				pen.tri(r[j], r[b] if end == 0 else r[c], r[c] if end == 0 else r[b], Color.WHITE, weave)
