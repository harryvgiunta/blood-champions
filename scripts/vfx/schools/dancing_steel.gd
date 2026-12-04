extends RefCounted
## Momentary condensation on the pressure side of a stroke. Geometry is shared;
## the material, sockets and clock belong to the single performed beat.
const Atelier := preload("res://scripts/vfx/atelier.gd")
const AIR := preload("res://scripts/vfx/schools/dancing_steel.gdshader")

static func cue(parent: Node3D, rig: Node3D, definition: Dictionary, cue_name: String,
		index: int, forward: Vector3, _aim: Vector3) -> void:
	var cues: Array = definition["cues"]
	if index < 0 or index >= cues.size() or cues[index]["cue"] != cue_name:
		return
	var stop := float(cues[index + 1]["at"]) if index + 1 < cues.size() else float(definition["duration"])
	var span := stop - float(cues[index]["at"])
	var effect: Dictionary = definition["effect"]
	var reach := float(effect["radius"])
	var at := Transform3D(Basis.looking_at(forward, Vector3.UP), rig.global_position)
	var joints: Dictionary = rig.call("get_joint_positions") if rig.has_method("get_joint_positions") else {}
	var right := _grip(rig, "right", joints, at)
	var mat := ShaderMaterial.new()
	mat.shader = AIR
	var surface: ArrayMesh
	match str(definition["id"]):
		"lunge_thrust":
			if cue_name == "dash":
				var shoulders := at.affine_inverse()
				var high := clampf((shoulders * right).y + 0.28, 1.23, 1.53)
				mat.set_shader_parameter(&"first_socket", shoulders * Vector3(joints.get("right_shoulder", at * Vector3(0.20, high, 0))))
				mat.set_shader_parameter(&"second_socket", shoulders * Vector3(joints.get("left_shoulder", at * Vector3(-0.20, high, 0))))
				var wake := Drift.new()
				wake.source = rig
				wake.travel_time = float(definition["travel_seconds"])
				wake.ink = mat
				wake.mesh = Atelier.mesh(&"dancing_steel/shoulder_banks", _banks)
				wake.material_override = mat
				wake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				wake.extra_cull_margin = float(effect["dash_distance"]) + 1.6
				parent.add_child(wake)
				wake.global_transform = at
				return
			if cue_name == "arc":
				var blade := _tip(rig, "right", right, forward) - right
				if blade.length_squared() > 0.001:
					var up := at.basis.x if absf(blade.normalized().y) > 0.96 else Vector3.UP
					at.basis = Basis.looking_at(blade.normalized(), up)
				at.origin = right + blade * 0.28
				mat.set_shader_parameter(&"stroke", 1)
				mat.set_shader_parameter(&"fall_axis", at.basis.inverse() * Vector3.DOWN)
				surface = Atelier.mesh(&"dancing_steel/thrust_spill", _spill)
				span = minf(span, 0.29)
		"spin_slash":
			var tip := _tip(rig, "right", right, forward)
			if joints.has("left_foot") and joints.has("right_foot"):
				at.origin = Vector3(joints.left_foot).lerp(joints.right_foot, 0.5)
			var spoke := (tip - at.origin).slide(Vector3.UP)
			if spoke.length_squared() > 0.001:
				at.basis = Basis.looking_at(spoke.normalized(), Vector3.UP)
			at.origin.y = lerpf(right.y, tip.y, 0.56)
			at.basis = at.basis.scaled_local(Vector3(reach / 2.9, 1, reach / 2.9))
			mat.set_shader_parameter(&"stroke", 2)
			if cue_name == "wind":
				surface = Atelier.mesh(&"dancing_steel/loaded_lip", _roller.bind(true))
			elif cue_name == "ring":
				surface = Atelier.mesh(&"dancing_steel/breaker", _roller.bind(false))
				span += 0.11 # Free spin-down of displaced dust, not another sector hit.
		"three_strike":
			if cue_name == "wave":
				var side := signi(int(effect["wave_sides"][index]))
				var left := _grip(rig, "left", joints, at)
				var right_lead := right.lerp(_tip(rig, "right", right, forward), 0.34)
				var left_lead := left.lerp(_tip(rig, "left", left, forward), 0.34)
				var local := at.affine_inverse()
				var entry := left_lead if side < 0 else right_lead
				mat.set_shader_parameter(&"first_socket", local * entry)
				mat.set_shader_parameter(&"second_socket", local * (left_lead if side == 0 else entry))
				mat.set_shader_parameter(&"stroke", 3)
				mat.set_shader_parameter(&"reach", reach / 2.4)
				mat.set_shader_parameter(&"sector", deg_to_rad(float(effect["arc_degrees"]) * 0.5))
				surface = Atelier.mesh(StringName("dancing_steel/fold_%d" % index),
					_fold.bind(index, side, float(effect["wave_scales"][index])))
	if surface != null:
		var mark := Atelier.flash(parent, at, surface, mat, span)
		mark.extra_cull_margin = reach + 0.6

static func _armed(rig: Node3D, hand: String) -> bool:
	return not rig.has_method("swing_weapon_class") or not str(rig.call("swing_weapon_class", hand)).is_empty()

static func _grip(rig: Node3D, hand: String, joints: Dictionary, at: Transform3D) -> Vector3:
	if rig.has_method("get_blade_base") and _armed(rig, hand):
		return rig.call("get_blade_base", hand)
	return joints.get(hand + "_wrist", at * Vector3(0.22 if hand == "right" else -0.22, 1.18, -0.17))

static func _tip(rig: Node3D, hand: String, grip: Vector3, forward: Vector3) -> Vector3:
	if rig.has_method("get_blade_tip") and _armed(rig, hand):
		return rig.call("get_blade_tip", hand)
	return grip + forward * 0.3

## Sample displacement, never prescribed speed. On a wall stop (or the travel
## deadline), leave the parcel behind in the sampled world frame, even as the
## owner turns, vanishes, or begins the next animation. No retained pose cache.
class Drift extends MeshInstance3D:
	var source: Node3D
	var ink: ShaderMaterial
	var travel_time: float
	var elapsed := 0.0
	var still := 0.0
	var released := false
	var delta_from_start := Vector3.ZERO

	func _process(delta: float) -> void:
		elapsed += delta
		if released:
			ink.set_shader_parameter(&"shed", minf(elapsed / 0.34, 1.0))
			if elapsed >= 0.34:
				queue_free()
			return
		if is_instance_valid(source) and source.is_inside_tree():
			var current := to_local(source.global_position)
			still = still + delta if current.distance_squared_to(delta_from_start) < 0.000001 else 0.0
			delta_from_start = current
			ink.set_shader_parameter(&"travel", current)
		else:
			released = true
		ink.set_shader_parameter(&"phase", minf(elapsed / maxf(travel_time, 0.016), 1.0))
		if released or elapsed >= travel_time or (elapsed > 0.085 and still > 0.065):
			released = true
			elapsed = 0.0

# A crescent in SECTION, not in plan: the pressure side is convex, the inner
# face scoops air, and a narrow bead turns back under the crest. The radius,
# camber, thickness and amount of overturn all change along a single skin.
static func _section(center: Vector3, across: Vector3, up: Vector3, width: float,
		thick: float, roll: float) -> PackedVector3Array:
	var ring := PackedVector3Array()
	for j in 20:
		var phi := TAU * float(j) / 20.0
		var q := 0.5 + 0.5 * cos(phi)
		var a := q * roll - 0.45
		var dx := width * (sin(a) + sin(0.45)) / roll
		var dy := width * (cos(0.45) - cos(a)) / roll
		var skin := thick * sin(phi) * (0.62 + 0.65 * q)
		ring.append(center + across * (dx - skin * sin(a)) + up * (dy + skin * cos(a)))
	return ring

static func _banks(pen) -> void:
	for side in [-1.0, 1.0]:
		var s := float(side)
		var rings: Array[PackedVector3Array] = []
		for j in 31:
			var u := float(j) / 30.0 # nose to tail
			var fill := pow(maxf(0, sin(PI * u)), 0.70) * (1.40 - 0.89 * u)
			var c := Vector3(s * (0.025 + 0.43 * u + 0.055 * sin(5.2 * u)),
				-0.09 - u * u * (0.83 if s < 0 else 0.56), -0.18 + 0.45 * u)
			rings.append(_section(c, Vector3.RIGHT * s, Vector3.UP, 0.48 * fill,
				0.112 * fill, 1.4 + 2.1 * sin(PI * u)))
		# Tips pinch closed: no planar cap UVs to stretch during release.
		pen.loft(rings, Color.WHITE, Vector2(0, 1 if s < 0 else 0), false)

static func _spill(pen) -> void:
	# One short sheet stripped off the moving forte, rising sideways then
	# flattening into the air beside the thrust. No duplicate blade or point.
	var rings: Array[PackedVector3Array] = []
	for j in 29:
		var u := float(j) / 28.0
		var fill := maxf(0, sin(PI * u)) * (1.5 - 0.8 * u)
		var c := Vector3(0.065 + 0.32 * sin(PI * u), 0.13 - 0.29 * u * u, 0.22 - 1.09 * u)
		rings.append(_section(c, Vector3.RIGHT, Vector3.UP, 0.46 * fill, 0.095 * fill, 0.8 + 2.8 * u))
	pen.loft(rings, Color.WHITE, Vector2.ZERO, false)

static func _roller(pen, loaded: bool) -> void:
	var rings: Array[PackedVector3Array] = []
	for j in 57:
		var u := float(j) / 56.0
		var swell := pow(maxf(sin(PI * u), 0), 0.68)
		var crest := exp(-pow((u - 0.35) / 0.12, 2.0)) + 0.8 * exp(-pow((u - 0.70) / 0.10, 2.0))
		var a := lerpf(1.28, 0.03, u) if loaded else lerpf(3.12, -0.28, u)
		var radial := Vector3(sin(a), 0, -cos(a))
		var r := lerpf(0.55, 1.02, u) if loaded else 0.83 + 1.03 * u + 0.24 * swell
		var lift := lerpf(-0.18, 0.05, u) if loaded else lerpf(-0.48, 0.25, u) + 0.12 * crest
		var width := swell * (0.65 + 0.48 * crest) * (0.52 if loaded else 1.0)
		rings.append(_section(radial * r + Vector3.UP * lift, radial, Vector3.UP, width,
			width * (0.09 + 0.05 * crest), 1.35 + 2.35 * crest + 0.42 * u))
	pen.loft(rings, Color.WHITE, Vector2.ZERO, false)

static func _fold(pen, beat: int, side: int, weight: float) -> void:
	# One cut, one cambered volume. A knee in the wake records the change
	# of blade velocity. The paired finish feeds the two wrists into ONE pleat.
	var rings: Array[PackedVector3Array] = []
	var s := 1.0 if side >= 0 else -1.0
	for j in 25:
		var u := float(j) / 24.0
		var knee := 1.0 - absf(u - 0.59) / (0.59 if u < 0.59 else 0.41)
		var across := lerpf(0.87, -0.88, u) * s
		var c := Vector3(across * (0.88 + 0.10 * beat),
			1.30 + (0.32 - 0.66 * u) * s + 0.19 * knee,
			-0.70 - 0.60 * u - 0.41 * knee - 0.20 * beat)
		if side == 0:
			c.y = 1.01 + 0.38 * knee + 0.13 * u
			c.z = -1.16 - 0.86 * knee - 0.15 * u
		var w := (0.40 + 0.18 * weight) * maxf(knee, 0)
		rings.append(_section(c, Vector3.FORWARD, Vector3.UP, w, w * 0.26, 1.2 + 1.1 * knee))
	pen.loft(rings, Color.WHITE, Vector2.ZERO, false)
