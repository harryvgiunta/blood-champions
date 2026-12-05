extends RefCounted
## A folding sluice struck from the painted shield, not its passive collider.
const Atelier = preload("res://scripts/vfx/atelier.gd")
const Glaze = preload("res://scripts/vfx/schools/tidegate.gdshader")
const BOARD_RADIUS := 0.36
const HALF_FAN := 1.05 # Rest mesh; the shader fits this to the booked arc.
const RIB := Color(0.52, 0.27, 0.098)
const BEVEL := Color(0.87, 0.60, 0.25)
const RECESS := Color(0.23, 0.15, 0.095)
const SEA := Color(0.055, 0.62, 0.58)
const DEEP := Color(0.025, 0.20, 0.25)
const CHINA := Color(0.85, 0.94, 0.88)
const SPUME := Color(0.97, 0.96, 0.86)

enum Part { SHUTTER, SURF, FOAM, PIN }

static func cue(parent: Node3D, rig: Node3D, definition: Dictionary, cue_name: String,
		index: int, forward: Vector3, _aim: Vector3) -> void:
	if cue_name != "arc" or index != 0 or definition.get("id") != "tidegate": return
	var heading := Vector3(forward.x, 0.0, forward.z)
	if heading.is_zero_approx(): heading = (-rig.global_basis.z).slide(Vector3.UP)
	if heading.is_zero_approx(): heading = Vector3.FORWARD
	var booked := Basis.looking_at(heading.normalized(), Vector3.UP)
	var radius := BOARD_RADIUS
	var face := Transform3D(booked, rig.global_position + booked * Vector3(-0.32, 1.10, -0.43))
	var board := rig.get_node_or_null(^"Shield") as Node3D
	if board != null and board.is_visible_in_tree():
		# SignBoard is already the sampled Visual; its SignPose can disappear
		# on this frame. Never chase an interpolated guest hand after release.
		var visual := board.get_node_or_null(^"Visual") as Node3D
		face = (visual if visual != null else board).global_transform.orthonormalized()
		if board.has_method(&"radius"): radius = float(board.call(&"radius"))
	var hinge := face * Vector3(0.0, -0.38 * radius, -0.15 * radius)
	var turn := (booked.inverse() * face.basis).get_rotation_quaternion()
	if turn.w < 0.0: turn = -turn
	var hub := booked.inverse() * (rig.global_position - hinge)
	var effect: Dictionary = definition.get("effect", {})
	var reach := clampf(float(effect.get("radius", 2.1)), 0.55, 4.0)
	var material := ShaderMaterial.new()
	material.shader = Glaze
	material.set_shader_parameter(&"board_turn", Vector4(turn.x, turn.y, turn.z, turn.w))
	material.set_shader_parameter(&"board_fit", radius / BOARD_RADIUS)
	material.set_shader_parameter(&"hub", Vector2(hub.x, hub.z))
	material.set_shader_parameter(&"reach", reach)
	material.set_shader_parameter(&"half_arc", deg_to_rad(clampf(float(effect.get("arc_degrees", 130.0)), 24.0, 156.0)) * 0.5)
	var mark := Atelier.flash(parent, Transform3D(booked, hinge), Atelier.mesh(&"tidegate/sluice", _gate), material, 0.58)
	mark.extra_cull_margin = reach + radius

# Radius 1 on the construction drawing is the booked front, not one metre.
static func _point(a: float, r: float, y: float, side := 0.0) -> Vector3:
	return Vector3(r * sin(a) + side * cos(a), y, -r * cos(a) + side * sin(a))

static func _gate(p: Atelier.Pen) -> void:
	# The octagonal thrust bearing stays at the joint as the leaves spread.
	var collars: Array[PackedVector3Array] = []
	for ry: Vector2 in [Vector2(0.059,-0.086), Vector2(0.078,-0.069), Vector2(0.078,-0.051),
			Vector2(0.053,-0.041), Vector2(0.053,0.035), Vector2(0.082,0.043),
			Vector2(0.082,0.067), Vector2(0.060,0.078)]:
		var ring := PackedVector3Array()
		for i in 10:
			var angle := TAU * i / 10.0
			ring.append(Vector3(ry.x*cos(angle), ry.y, -0.038 + ry.x*sin(angle)))
		collars.append(ring)
	p.loft(collars, BEVEL, Vector2(0.0, Part.PIN))
	for i in 7:
		var u := (i + 0.24) / 6.48
		_shutter(p, lerpf(-HALF_FAN, HALF_FAN, u), u)
	_breaker(p)
	_hinge_foam(p)

# Side elevation of a pierced cast lever. The inner contour is a through-hole,
# not dark paint. Its bevel catches light even with empty air behind the gate.
static func _shutter(p: Atelier.Pen, a: float, u: float) -> void:
	var outer := PackedVector2Array([Vector2(0.035,-0.036),Vector2(0.52,-0.11),Vector2(0.86,-0.053),
		Vector2(0.91,0.048),Vector2(0.73,0.134),Vector2(0.45,0.048),Vector2(0.055,0.031)])
	var eye := PackedVector2Array([Vector2(0.26,-0.031),Vector2(0.52,-0.068),Vector2(0.77,-0.035),
		Vector2(0.81,0.018),Vector2(0.72,0.072),Vector2(0.46,0.010),Vector2(0.30,-0.015)])
	var loops: Array[PackedVector3Array] = []
	for k in 6:
		var ring := PackedVector3Array()
		for j in outer.size():
			var cross_section := outer[j]
			if k == 1 or k == 4: cross_section = outer[j].lerp(eye[j], 0.19)
			elif k == 2 or k == 3: cross_section = eye[j]
			var side: float = [0.014, 0.027, 0.021, -0.021, -0.027, -0.014][k]
			ring.append(_point(a, cross_section.x, cross_section.y - 0.058*cross_section.x, side))
		loops.append(ring)
	for k in 6:
		var ink := RIB if k == 1 or k == 3 else (RECESS if k == 2 else BEVEL)
		for j in outer.size():
			var n := (j + 1) % outer.size()
			var q := (k + 1) % 6
			p.quad(loops[k][j], loops[k][n], loops[q][n], loops[q][j], ink, Vector2(u, Part.SHUTTER))

# A section through a plunging breaker: long climbing back, rounded porcelain
# nose and an undercut returning tongue. Both ends pinch out, leaving the roll
# open beneath. The high shoulder arrives well AFTER the middle of the fan.
static func _breaker(p: Atelier.Pen) -> void:
	var section := PackedVector2Array([Vector2(0.60,-0.08), Vector2(0.73,-0.004), Vector2(0.82,0.12),
		Vector2(0.85,0.29), Vector2(0.89,0.415), Vector2(0.942,0.474), Vector2(0.983,0.454),
		Vector2(1.0,0.397), Vector2(0.994,0.327), Vector2(0.969,0.295), Vector2(0.950,0.322),
		Vector2(0.964,0.36), Vector2(0.949,0.391), Vector2(0.912,0.362), Vector2(0.893,0.239),
		Vector2(0.890,0.078), Vector2(0.852,-0.053), Vector2(0.72,-0.098)])
	var prev := PackedVector3Array()
	const STATIONS := 40
	for i in STATIONS + 1:
		var u := float(i) / STATIONS
		var a := lerpf(-HALF_FAN, HALF_FAN, u)
		var taper := pow(maxf(0.0, 4.0*u*(1.0-u)), 0.66)
		var shoulder := exp(-pow((u-0.74)*5.2, 2.0))
		var scallop := 0.5 + 0.5*cos(TAU*(3.8*u + 0.22*u*u))
		var ring := PackedVector3Array()
		for ry in section:
			var top := maxf(ry.y, 0.0)
			var r := 0.85 + (ry.x-0.85)*taper + top*0.064*scallop
			var y := -0.09 + taper*(ry.y+0.09)*(0.50 + 0.93*shoulder + 0.21*scallop)
			ring.append(_point(a + top*taper*0.17, r, y))
		if i > 0:
			for j in section.size():
				var n := (j + 1) % section.size()
				var ink := SEA if j < 4 else (CHINA if j < 10 else DEEP)
				if i == 1: p.tri(prev[0], ring[j], ring[n], ink, Vector2(0, Part.SURF))
				elif i == STATIONS: p.tri(prev[j], ring[0], prev[n], ink, Vector2(0, Part.SURF))
				else: p.quad(prev[j], ring[j], ring[n], prev[n], ink, Vector2(0, Part.SURF))
		prev = ring

static func _hinge_foam(p: Atelier.Pen) -> void:
	# One broken-water stroke: runs back over a leaf, then hooks around the
	# thrust bearing and turns up. Taper both ends rather than capping a pipe.
	var path := PackedVector3Array()
	var widths := PackedFloat32Array()
	for i in 25:
		var t := i / 24.0
		var a := -0.72 + 2.88*t*t
		var r := 0.067 + 0.48*pow(1.0-t, 1.65)
		path.append(_point(a, r, 0.025 + 0.052*sin(PI*t) + 0.092*t*t))
		widths.append(0.001 + 0.028*pow(maxf(0.0, sin(PI*t)), 0.69))
	p.tube(path, widths, 8, SPUME, Vector2(0, Part.FOAM))
