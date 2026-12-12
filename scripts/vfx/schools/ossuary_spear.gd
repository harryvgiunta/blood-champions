extends RefCounted
## Five scarf-jointed leaves under one lancet point. Two peeled laminae
## stream back from the cheeks; the projectile root is the point, not the heel.
const Atelier = preload("res://scripts/vfx/atelier.gd")
const Lacuna = preload("res://scripts/vfx/schools/ossuary_spear.gdshader")

enum Beat { FLIGHT, GATHER, RELEASE, CONTACT, BURST }
# Vertex inks distinguish the cortex, polished hooks, thin laminae, cuts and dust.
const IVORY := Color(1, 0, 0)
const EDGE := Color(1, 0, 1)
const LAMINA := Color(1, 1, 0)
const SPLIT := Color(0, 1, 0)
const POWDER := Color(0, 0, 0)
const TIP_Y := 2.12
# Heel, length, half breadth, keel. Short, oblique seats beneath a long point.
const LEAVES := [Vector4(0.0, 0.45, 0.062, 0.042), Vector4(0.28, 0.53, 0.090, 0.058),
	Vector4(0.64, 0.53, 0.127, 0.074), Vector4(0.99, 0.52, 0.173, 0.090),
	Vector4(1.32, TIP_Y - 1.32, 0.242, 0.136)]
# Root, length, radial reach, half breadth. The two trails differ in reach
# and handedness so there is daylight between them from the shoulder too.
const LONG_VANE := Vector4(1.23, 1.88, 0.42, 0.063)
const SHORT_VANE := Vector4(0.96, 1.38, 0.32, 0.049)
const HOOK := Vector4(0.93, 0.42, 0.235, 0.046)
static var _flight_paint: ShaderMaterial
static var _ice_flight: ShaderMaterial


static func dress(node: MeshInstance3D, stage: StringName, frozen := false) -> Array[ShaderMaterial]:
	var driven: Array[ShaderMaterial] = []
	var beat: Beat
	match stage:
		&"gather", &"flight":
			beat = Beat.GATHER if stage == &"gather" else Beat.FLIGHT
			node.mesh = Atelier.mesh(&"ossuary_spear/column")
		&"release":
			beat = Beat.RELEASE
			node.mesh = Atelier.mesh(&"ossuary_spear/socket")
		&"contact":
			beat = Beat.CONTACT
			node.mesh = Atelier.mesh(&"ossuary_spear/collar")
		&"burst":
			beat = Beat.BURST
			node.mesh = Atelier.mesh(&"ossuary_spear/fracture")
		_:
			return driven
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The GPU changes pivot but not the solved transform. Bound each sign,
	# including the deployed tail, instead of culling at the rest mesh.
	match beat:
		Beat.FLIGHT: node.custom_aabb = AABB(Vector3(-0.60, -2.85, -0.60), Vector3(1.20, 2.87, 1.20))
		Beat.GATHER: node.custom_aabb = AABB(Vector3(-0.76, -0.85, -0.76), Vector3(1.52, 1.1, 1.52))
		Beat.RELEASE, Beat.CONTACT: node.custom_aabb = AABB(Vector3(-0.65, -0.65, -0.65), Vector3.ONE * 1.3)
		Beat.BURST: node.custom_aabb = AABB(Vector3(-1.0, -0.18, -1.0), Vector3(2.0, 1.85, 2.0))
	if beat == Beat.FLIGHT:
		# Also used by the 55 ms Fortune spur. It must read on frame one;
		# neither flight consumer runs a school clock or needs private paint.
		if frozen:
			if _ice_flight == null: _ice_flight = _paint(beat, true)
			node.material_override = _ice_flight
		else:
			if _flight_paint == null: _flight_paint = _paint(beat, false)
			node.material_override = _flight_paint
	else:
		var paint := _paint(beat, frozen)
		node.material_override = paint
		driven.append(paint)
	return driven


static func _paint(beat: Beat, frozen := false) -> ShaderMaterial:
	var paint := ShaderMaterial.new()
	paint.shader = Lacuna
	paint.set_shader_parameter(&"beat", int(beat))
	paint.set_shader_parameter(&"tip_y", TIP_Y)
	if frozen:
		paint.set_shader_parameter(&"shell", Color("43bfff"))
		paint.set_shader_parameter(&"edge", Color("d8fcff"))
		paint.set_shader_parameter(&"hollow", Color("12459c"))
		paint.set_shader_parameter(&"amber", Color("36ecff"))
	return paint


static func _column(pen) -> void:
	for i in LEAVES.size():
		_leaf(pen, i)
	_quill(pen, LONG_VANE, -0.87, 0.73, LAMINA)
	_quill(pen, SHORT_VANE, 2.74, -0.54, LAMINA)


# The seats arch up behind the point: even looking along +Y their stepped
# heels form a spine, rather than five pale caps on the same screen pixel.
static func _axis(y: float) -> Vector3:
	var u := clampf(y / TIP_Y, 0.0, 1.0)
	return Vector3(0.12 * sin(TAU * u) * (1.0 - u), y, 0.215 * sin(PI * u))


# Broad cheek, raised arris, undercut and opposing cutting edges. Six
# corners suffice; the oblique heel, not an extra bevel, defines the joint.
const SECTION := [Vector2(1.0, 0.02), Vector2(0.22, 1.0), Vector2(-0.72, 0.54),
	Vector2(-1.0, 0.02), Vector2(-0.23, -0.73), Vector2(0.69, -0.38)]

static func _leaf(pen, i: int) -> void:
	var leaf: Vector4 = LEAVES[i]
	var rings: Array[PackedVector3Array] = []
	var yaw := -0.54 + i * 0.39
	for p: Vector2 in [Vector2(0.0, 0.54), Vector2(0.16, 1.0),
			Vector2(0.55, 0.84), Vector2(1.0, 0.34)]:
		var ring := PackedVector3Array()
		var radius := p.y
		if i == LEAVES.size() - 1:
			radius *= 1.0 - 0.995 * pow(p.x, 1.26)
		elif i == 0:
			radius *= lerpf(0.24, 1.0, smoothstep(0.0, 0.55, p.x))
		for s: Vector2 in SECTION:
			var y := leaf.x + p.x * leaf.y - (0.105 * s.x + 0.036 * s.y) * (1.0 - p.x)
			var offset := Vector3(leaf.z * s.x, 0.0, leaf.w * s.y) * radius
			ring.append(_axis(y) + offset.rotated(Vector3.UP, yaw + 0.18 * p.x))
		rings.append(ring)
	# UV2: forward hinge and fracture bearing. All vertices of a leaf agree.
	pen.loft(rings, IVORY, Vector2(leaf.x + leaf.y, fposmod(0.37 * i + 0.12, 1.0)))
	if i == 2:
		_quill(pen, HOOK, 1.82, -0.64, EDGE)
	elif i == 4:
		_quill(pen, Vector4(1.60, 0.43, 0.24, 0.046), -1.34, 0.53, EDGE)


# A whole stroke from buried root to hairline end. Four vertices describe a
# folded strip in section; it has thickness and no camera-facing cards.
static func _quill(pen, shape: Vector4, bearing: float, curl: float, ink: Color) -> void:
	var rings: Array[PackedVector3Array] = []
	var root := _axis(shape.x)
	# Keep the curl in the long trailing strips. A hook only needs four spans.
	var spans := 6 if shape.y > 1.0 else 4
	for j in spans + 1:
		var t := float(j) / spans
		var angle := bearing + curl * t * t
		var radial := Vector3(cos(angle), 0.0, sin(angle))
		var side := Vector3(-radial.z, 0.0, radial.x)
		var mid := root - Vector3.UP * shape.y * t + radial * shape.z * sin(t * 2.18)
		var breadth := shape.w * (0.16 + 0.84 * sin(PI * pow(t, 0.66))) * (1.0 - 0.97 * t * t)
		var lip := side * breadth
		var keel := radial * breadth * 0.40
		rings.append(PackedVector3Array([mid + lip, mid + keel, mid - lip, mid - keel * 0.56]))
	pen.loft(rings, ink, Vector2(shape.x, fposmod(bearing / TAU, 1.0)))


static func _socket(pen) -> void:
	# Empty husk at the staff head, peeling away from the launched point.
	_quill(pen, Vector4(0.08, 0.42, 0.16, 0.055), -0.72, 1.26, LAMINA)
	_quill(pen, Vector4(0.04, 0.32, 0.13, 0.046), 2.55, -0.93, LAMINA)


static func _flick(pen) -> void:
	# One splinter rebased at the entry, with enough cheek to flash end-on.
	_quill(pen, Vector4(0.0, HOOK.y, HOOK.z, 0.080), 1.82, -0.64, EDGE)


static func _crush(pen) -> void:
	# Only the lancet stays planted. The outer cortex splits into two
	# curled shavings, hinging from near the point instead of piling up.
	_leaf(pen, 4)
	_quill(pen, Vector4(1.96, 0.78, 0.16, 0.055), -0.72, 1.26, LAMINA)
	_quill(pen, Vector4(1.87, 0.59, 0.14, 0.048), 2.55, -0.93, LAMINA)
	# Narrow, forked cuts along local XZ; no disc implying a blast radius.
	for i in 2:
		var dir := Vector3(cos(i * 2.55), 0.0, sin(i * 2.55))
		var side := Vector3.UP.cross(dir)
		var heel := Vector3.UP * (0.013 + 0.003 * i)
		var fork := heel + dir * 0.19 + side * 0.032
		var end := heel + dir * (0.88 - i * 0.34) - side * 0.068
		var timing := Vector2(i * 0.075, 0.0)
		pen.ribbon(PackedVector3Array([heel, fork, heel + dir * 0.33 - side * 0.02, end]),
			PackedFloat32Array([0.043, 0.030, 0.018, 0.002]), Vector3.UP, SPLIT, timing)
		pen.ribbon(PackedVector3Array([fork, fork + dir * 0.14 + side * 0.11]),
			PackedFloat32Array([0.017, 0.002]), Vector3.UP, SPLIT, timing)
	# Angular dust from those cuts, one bounded surface and no emitter.
	for i in 3:
		var angle := TAU * fposmod(i * 0.382, 1.0)
		var dir := Vector3(cos(angle), 0, sin(angle))
		var side := Vector3.UP.cross(dir)
		var size := 0.024 + 0.017 * fposmod(i * 0.73, 1.0)
		var a := dir * size * 2.8
		var b := -dir * size + side * size
		var c := -dir * size - side * size * 0.5
		var d := Vector3.UP * size
		var ticket := Vector2(fposmod(0.14 + i * 0.283, 1.0), angle / TAU)
		pen.tri(a, b, d, POWDER, ticket)
		pen.tri(b, c, d, POWDER, ticket)
		pen.tri(c, a, d, POWDER, ticket)
		pen.tri(a, c, b, POWDER, ticket)
