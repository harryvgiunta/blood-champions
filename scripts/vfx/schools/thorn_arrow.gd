extends RefCounted
## Short-lived bow impressions; the only art that travels is on the physical shaft.
const Atelier = preload("res://scripts/vfx/atelier.gd")
const Lacquer = preload("res://scripts/vfx/schools/thorn_arrow.gdshader")
const Air = preload("res://scripts/vfx/schools/thorn_arrow_air.gdshader")

const IDS := ["snap_shot", "piercing_shot", "skewer"]
const STRING_KEYS := [&"thorn_arrow/snap_shot/string", &"thorn_arrow/piercing_shot/string", &"thorn_arrow/skewer/string"]
const SHAFT_KEYS := [&"thorn_arrow/snap_shot/shaft", &"thorn_arrow/piercing_shot/shaft", &"thorn_arrow/skewer/shaft"]
const LIVES := [0.32, 0.29, 0.45]
const UNWIND := [0.15, 0.19, 0.28]

static func cue(parent: Node3D, rig: Node3D, definition: Dictionary, cue_name: String,
		_index: int, forward: Vector3, aim: Vector3) -> void:
	var kind := IDS.find(str(definition.get("id", "")))
	if kind < 0 or cue_name != "shot" or not is_instance_valid(parent) or not is_instance_valid(rig):
		return
	var dir := forward.normalized()
	if dir.is_zero_approx():
		dir = -rig.global_basis.z.normalized()
	var origin := rig.global_position + Vector3.UP * 1.29 + dir * 0.41
	if rig.has_method("get_arrow_origin"):
		origin = rig.call("get_arrow_origin")
	if aim.is_finite() and origin.distance_squared_to(aim) > 0.001:
		dir = origin.direction_to(aim)
	var up := Vector3.UP if absf(dir.y) < 0.99 else Vector3.BACK
	var at := Transform3D(Basis.looking_at(dir, up), origin)
	var mark := Atelier.flash(parent, at, _mesh(kind, false), _ink(kind, false), LIVES[kind])
	mark.custom_aabb = mark.mesh.get_aabb().grow(0.72)


static func flight(node: Node3D, id: String, index: int) -> void:
	var kind := IDS.find(id)
	if kind < 0 or not is_instance_valid(node):
		return
	if not node.is_node_ready():
		node.ready.connect(flight.bind(node, id, index), CONNECT_ONE_SHOT)
		return
	# arrow.gd solves collision at its origin facing -Z. The mesh nock sits
	# +ARROW_LENGTH behind it; ArrowTip inherits the 120 ms visual-start blend.
	var anchor := node.find_child("ArrowTip", true, false) as Node3D
	if anchor == null:
		anchor = node
	if anchor.has_node("ThornWake"):
		return
	var wax := MeshInstance3D.new()
	wax.name = &"ThornWake"
	wax.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wax.mesh = _mesh(kind, true)
	wax.custom_aabb = wax.mesh.get_aabb().grow(0.38 if kind == 2 else 0.23)
	var pigment := _ink(kind, true)
	wax.material_override = pigment
	anchor.add_child(wax)
	# Launch bends the free ends, not the contact point. Stop writing once settled.
	wax.create_tween().tween_property(pigment, "shader_parameter/phase", 1.0, UNWIND[kind])
	if node.has_signal(&"flight_stopped"):
		node.connect(&"flight_stopped", wax.queue_free, CONNECT_ONE_SHOT)




static func _ink(kind: int, persistent: bool) -> ShaderMaterial:
	var ink := ShaderMaterial.new()
	ink.shader = Lacquer if persistent or kind == 2 else Air
	ink.set_shader_parameter(&"phase", 0.0)
	ink.set_shader_parameter(&"kind", kind)
	if ink.shader == Lacquer:
		ink.set_shader_parameter(&"on_shaft", persistent)
	return ink


static func _mesh(kind: int, persistent: bool) -> ArrayMesh:
	return Atelier.mesh(SHAFT_KEYS[kind] if persistent else STRING_KEYS[kind])


# Axial sections are in ArrowTip space (+Z towards the nock). Pigment is
# vertex-local; UV2.y names the surface finish: raw wood, quill, bark, steel.
static func _draw(pen, kind: int, shaft: bool) -> void:
	if not shaft:
		match kind:
			0:
				_puff(pen, 0.2, 1.0)
				_puff(pen, 2.93, 0.68)
			1:
				for j in 3:
					_pressure_cheek(pen, 0.58 + j * TAU / 3.0, 1.0 - 0.075 * j)
			2:
				for j in 3:
					_slough(pen, 0.3 + j * 2.17, 1.0 - 0.16 * j)
		return
	match kind:
		0: _fletch(pen)
		1: _flechette(pen)
		2: _thorn(pen)


static func _rad(a: float) -> Vector3:
	return Vector3(cos(a), sin(a), 0.0)


# Section is (depth, distance of bed from shaft, height of crown, half-width).
# A cambered crest, bevel and undercut on every section, not a sheet with a vein drawn on.
static func _shingle(pen, a: float, twist: float, sections: Array, tint: Color, finish: float) -> void:
	var rings: Array[PackedVector3Array] = []
	for j in sections.size():
		var s: Vector4 = sections[j]
		var t := float(j) / (sections.size() - 1)
		var r := _rad(a + twist * t * t)
		var w := Vector3(-r.y, r.x, 0) * s.w
		var c := Vector3.BACK * s.x + r * s.y
		var h := r * s.z
		rings.append(PackedVector3Array([c - 0.45*w, c + h*0.39 - w, c + h*0.67 - w*0.95,
			c + h, c + h*0.61 + w*0.82, c + h*0.43 + w*0.92, c + w*0.48]))
	pen.loft(rings, tint, Vector2(a, finish))


# Polygonal bed with narrow bevels on its arrises. The closing end sits inside
# the socket mouth; the rear lip actually turns back down into a darker bore.
static func _core(pen, profile: Array, sides: int, roll: float, tint: Color, finish: float) -> void:
	var rings: Array[PackedVector3Array] = []
	for row: Vector2 in profile:
		var ring := PackedVector3Array()
		for j in sides:
			var a := roll + j * TAU / sides
			var corner := _rad(a)
			for offset in [-1, 1]:
				var p := corner.lerp(_rad(a + offset * TAU / sides), 0.075)
				ring.append(Vector3.BACK * row.x + p * row.y)
		rings.append(ring)
	pen.loft(rings, tint, Vector2(0, finish))


static func _socket(pen, z: float, radius: float, length_z: float, tint: Color, finish: float) -> void:
	var end := Vector3.BACK * (z + length_z)
	for j in 6:
		var a := _rad(0.2 + j * TAU / 6.0) * radius
		var b := _rad(0.2 + (j + 1) * TAU / 6.0) * radius
		var start := Vector3.BACK * z
		var heel := end - Vector3.BACK * length_z * 0.18
		var bore := end - Vector3.BACK * length_z * 0.40
		var tag := Vector2(0.0, finish)
		pen.quad(start+a*0.81, start+b*0.81, heel+b, heel+a, tint, tag)
		pen.quad(heel+a, heel+b, end+b*0.87, end+a*0.87, tint.lightened(0.13), tag)
		pen.quad(end+a*0.87, end+b*0.87, end+b*0.59, end+a*0.59, tint, tag)
		pen.quad(end+a*0.59, end+b*0.59, bore+b*0.43, bore+a*0.43, Color("383637"), tag)


static func _fletch(pen) -> void:
	# The nock end carries three swept planes carved from split ash. Each has a
	# long sloping entry and a cropped scalloped heel, anchored to a russet foot.
	_core(pen, [Vector2(0.57,0.012), Vector2(0.65,0.032), Vector2(0.87,0.041), Vector2(0.97,0.018)],
		6, 0.18, Color("90603f"), 0.0)
	for j in 3:
		var a := 0.28 + j * TAU / 3.0
		_shingle(pen, a, 0.41, [Vector4(0.59,0.008,0.021,0.012), Vector4(0.69,0.009,0.087,0.044),
			Vector4(0.79,0.011,0.156,0.055), Vector4(0.855,0.014,0.166,0.047),
			Vector4(0.89,0.015,0.132,0.041), Vector4(0.915,0.014,0.137,0.033),
			Vector4(0.95,0.014,0.066,0.013)],
			[Color("c49c64"),Color("8c694c"),Color("a78a54")][j], 1.0)
	_socket(pen, 0.555, 0.034, 0.062, Color("5b4740"), 0.0)


static func _flechette(pen) -> void:
	_core(pen, [Vector2(0.0,0.002), Vector2(0.09,0.045), Vector2(0.31,0.092),
		Vector2(0.40,0.060), Vector2(0.485,0.021)], 3, 0.5, Color("62757a"), 3.0)
	for j in 3:
		var a := 0.50 + j * TAU / 3.0
		# Each laminate is bedded in the previous face. The thicker distal lip
		# lifts clear at the heel and exposes the blue-black lap beneath.
		_shingle(pen, a, 0.09, [Vector4(0.046,0.010,0.009,0.008), Vector4(0.16,0.030,0.037,0.045),
			Vector4(0.29,0.054,0.075,0.082), Vector4(0.37,0.073,0.084,0.086),
			Vector4(0.425,0.107,0.046,0.057)], Color("748991"), 3.0)
		_shingle(pen, a - 0.11, 0.21, [Vector4(0.148,0.043,0.017,0.023), Vector4(0.24,0.067,0.051,0.043),
			Vector4(0.322,0.097,0.068,0.053), Vector4(0.362,0.131,0.045,0.046)], Color("b6b09b"), 3.0)
	_socket(pen, 0.395, 0.076, 0.092, Color("514e49"), 3.0)


static func _thorn(pen) -> void:
	_core(pen, [Vector2(0.0,0.002),Vector2(0.11,0.054),Vector2(0.25,0.111),
		Vector2(0.35,0.098),Vector2(0.43,0.050),Vector2(0.52,0.025)], 5, 0.32, Color("865538"), 0.0)
	for j in 3:
		var a := 0.32 + j * TAU / 3.0
		var dz := 0.016 * j
		# Wide root and knife-like return. Daylight behind each hook, not a
		# second point on axis. The sapwood shows through the lifted outer rind.
		_shingle(pen, a, 0.29, [Vector4(0.048,0.012,0.015,0.010),Vector4(0.14,0.024,0.062,0.055),
			Vector4(0.23,0.044,0.103,0.088),Vector4(0.30,0.067,0.119,0.078),
			Vector4(0.37+dz,0.134,0.077,0.047),Vector4(0.475+dz,0.211,0.009,0.006)],
			Color("bb8757") if j != 1 else Color("99704c"), 0.0)
		_shingle(pen, a + 0.09, 0.29, [Vector4(0.16,0.071,0.020,0.029),Vector4(0.23,0.106,0.054,0.066),
			Vector4(0.30,0.132,0.070,0.064),Vector4(0.35,0.176,0.051,0.042),
			Vector4(0.40+dz,0.216,0.022,0.025)], Color("69473e"), 2.0)
		if j != 1:
			# A blunt scale starts flush with the rind. Only these two lift off
			# under acceleration; the swept hooks and their dark beds stay put.
			_shingle(pen, a + 0.19, 0.14, [Vector4(0.258,0.152,0.012,0.027),
				Vector4(0.292,0.169,0.036,0.053), Vector4(0.343,0.195,0.029,0.041),
				Vector4(0.365,0.211,0.015,0.028)], Color("966b4e"), 4.0)
	_socket(pen, 0.399, 0.072, 0.124, Color("584644"), 2.0)


# Soft material: a pinched comma of displaced air rolls back on itself. The
# section changes from a wide pressure face into a small, irregular cuff.
static func _puff(pen, a: float, size: float) -> void:
	var rings: Array[PackedVector3Array] = []
	for j in 17:
		var t := j / 16.0
		var b := a + 2.78*t
		var r := _rad(b)
		var c := r * (0.064 + 0.25*sin(t*1.98)) + Vector3.BACK * (0.08 - 0.25*sin(PI*t) + 0.15*t)
		var lobe := 0.10 + 0.90 * pow(maxf(0.0,sin(PI*t)), 0.73)
		var ring := PackedVector3Array()
		for k in 10:
			var v := k * TAU / 10.0
			var pleat := 1.0 + 0.14*cos(3.0*v + 6.7*t)
			ring.append((c + lobe * pleat * (r * cos(v)*0.123 + Vector3.BACK * sin(v)*0.158)) * size)
		rings.append(ring)
	pen.loft(rings, Color("bead8b"), Vector2(a,0.0))


# A truncated, split cone: three wide shear cheeks, each with real wall
# thickness. The central escape stays open even when seen straight downrange.
static func _pressure_cheek(pen, a: float, size: float) -> void:
	var rings: Array[PackedVector3Array] = []
	for j in 12:
		var t := j / 11.0
		var span := 0.49 + 0.43*t
		var ring := PackedVector3Array()
		for k in 14:
			var v := TAU*k/14.0
			var r := _rad(a + cos(v)*span + 0.18*t)
			var thickness := (0.027 + 0.055*sin(t*PI))*sin(v)
			var crown := 1.0 - cos(v)*cos(v)
			ring.append(size*(r * (0.105 + 0.29*t + thickness) + Vector3.BACK*(0.02 + 0.32*t + 0.09*crown*t)))
		rings.append(ring)
	pen.loft(rings, Color("a7b6b0"), Vector2(a,0.0))


# Only the rind is left at the string. Broad flakes buckle across the grain
# and fold back at their blunt ends; there is no nose, shaft or target mark.
static func _slough(pen, a: float, size: float) -> void:
	var rings: Array[PackedVector3Array] = []
	var seam: Array[PackedVector3Array] = []
	for j in 11:
		var t := j/10.0
		var r := _rad(a + 0.64*t*t)
		var side := Vector3(-r.y,r.x,0)
		var belly := 0.23 + 0.77*sin(PI*pow(t,0.82))
		var c := r*(0.04 + 0.31*t) + Vector3.BACK*(0.01 - 0.11*sin(PI*t) + 0.18*t*t)
		var ring := PackedVector3Array()
		var inner := PackedVector3Array()
		for k in 8:
			var b := TAU*k/8.0
			var p := side * (sin(b)*0.097) + Vector3.BACK*(0.033*cos(b) + 0.025*sin(b)*sin(b))
			ring.append((c + p*belly)*size)
			inner.append((c + (p*0.67 - Vector3.BACK*0.018 + side*0.022)*belly)*size)
		rings.append(ring)
		seam.append(inner)
	pen.loft(rings, Color("735449"), Vector2(a,2.0))
	pen.loft(seam, Color("bd9669"), Vector2(a,0.0))
