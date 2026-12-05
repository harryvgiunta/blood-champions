extends RefCounted
## Local +Y is the line of flight (nose at zero), or the solved face normal.
## Strike art is in units of the solver's radius; none of it owns a hit clock.
const Atelier = preload("res://scripts/vfx/atelier.gd")
const Enamel = preload("res://scripts/vfx/schools/orrery_seed.gdshader")

enum Beat { FLIGHT, GATHER, RELEASE, CONTACT, BURST }
# Binary palette keys survive packed vertex colours on Compatibility.
const BRASS := Color.BLACK
const PEARL := Color.BLUE
const WAKE := Color.GREEN
const SILVER := Color.RED
const GILT := Color.YELLOW
static var _flight_paint: ShaderMaterial


static func dress(node: MeshInstance3D, stage: StringName) -> Array[ShaderMaterial]:
	var driven: Array[ShaderMaterial] = []
	var beat: Beat
	match stage:
		&"gather":
			beat = Beat.GATHER
			node.mesh = Atelier.mesh(&"orrery_seed/cradle", _cradle)
			node.custom_aabb = AABB(Vector3.ONE * -0.90, Vector3.ONE * 1.80)
		&"release":
			beat = Beat.RELEASE
			node.mesh = Atelier.mesh(&"orrery_seed/escape", _escape)
			node.custom_aabb = AABB(Vector3.ONE * -1.0, Vector3.ONE * 2.0)
		&"flight":
			beat = Beat.FLIGHT
			node.mesh = Atelier.mesh(&"orrery_seed/traveller", _traveller)
			node.custom_aabb = AABB(Vector3(-0.60, -2.90, -0.60), Vector3(1.20, 2.91, 1.20))
		&"contact":
			beat = Beat.CONTACT
			node.mesh = Atelier.mesh(&"orrery_seed/pallet", _nick)
			node.custom_aabb = AABB(Vector3(-0.40, -0.05, -0.40), Vector3(0.80, 0.47, 0.80))
		&"burst":
			beat = Beat.BURST
			node.mesh = Atelier.mesh(&"orrery_seed/astrolabe", _rosette)
			node.custom_aabb = AABB(Vector3(-1.0, 0.0, -1.0), Vector3(2.0, 0.30, 2.0))
		_:
			return driven
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if beat == Beat.FLIGHT and _flight_paint != null:
		node.material_override = _flight_paint
		return driven
	var paint := ShaderMaterial.new()
	paint.shader = Enamel
	paint.set_shader_parameter(&"beat", int(beat))
	node.material_override = paint
	if beat == Beat.FLIGHT:
		_flight_paint = paint
	else:
		driven.append(paint)
	return driven


static func _radial(angle: float) -> Vector3:
	return Vector3(cos(angle), 0.0, sin(angle))


# A raised arris above the two lips. Even edge-on these are folded plates, not lines.
static func _fold(mid: Vector3, lip: Vector3, ridge: Vector3) -> PackedVector3Array:
	return PackedVector3Array([mid - lip, mid + ridge, mid + lip, mid - ridge * 0.56])


# Faceted cabochon: wide shoulders, displaced crown, tiny flat tables on both poles.
static func _jewel(pen, centre: Vector3, width: float, height: float, ink: Color, ticket: Vector2) -> void:
	var rings: Array[PackedVector3Array] = []
	for section: Vector2 in [Vector2(-1.0, 0.22), Vector2(-0.69, 0.72), Vector2(-0.14, 1.0),
			Vector2(0.41, 0.93), Vector2(0.84, 0.53), Vector2(1.0, 0.18)]:
		var rim := PackedVector3Array()
		for k in 12:
			var a := TAU * k / 12.0 + 0.12 * section.x
			var shoulder := _radial(a) * width * section.y
			shoulder.z *= 0.90
			rim.append(centre + shoulder + Vector3(0.12 * width, height, 0.0) * section.x)
		rings.append(rim)
	pen.loft(rings, ink, ticket)


# One broken, slotted limb of the armillary. The slit is open air between a heavy
# degree scale and a narrow raised wire; they meet at forged lands at either end.
static func _limb(pen, centre: Vector3, tilt: Basis, radius: float, flatten: float,
		start: float, arc: float, breadth: float, ticket: Vector2, with_pin := true) -> void:
	for rail in 2:
		var rings: Array[PackedVector3Array] = []
		for j in 19:
			var u := j / 18.0
			var a := start + arc * u
			var radial := _radial(a)
			var crown := sin(PI * u)
			var gap := smoothstep(0.0, 0.25, crown)
			var width := breadth * (0.60 + 0.40 * crown) * (1.0 if rail == 0 else 0.39)
			var p := radial * radius
			p.z *= flatten
			p += radial * (0.0 if rail == 0 else breadth * (0.56 + 2.20 * gap))
			p.y += 0.36 * breadth * rail
			rings.append(_fold(centre + tilt * p, tilt * radial * width,
				tilt.y * width * (0.65 if rail == 0 else 0.95)))
		pen.loft(rings, BRASS if rail == 0 else GILT, ticket)
	if with_pin:
		var pin := _radial(start + arc) * radius
		pin.z *= flatten
		_jewel(pen, centre + tilt * pin, breadth * 1.85, breadth * 1.62, GILT, ticket)


static func _cradle(pen) -> void:
	_jewel(pen, Vector3.ZERO, 0.173, 0.203, PEARL, Vector2.ZERO)
	# Three short jaws with separate starts. They cross planes but never form a cage of hoops.
	for k in 3:
		var frame := Basis(Vector3.UP, k * TAU / 3.0) * Basis(Vector3.RIGHT, 0.48 + 0.31 * k)
		_limb(pen, Vector3.ZERO, frame, 0.42 - 0.045 * k, 0.84, -0.87, 2.64 - 0.27 * k,
			0.031, Vector2(k / 3.0, float(k - 1)))


# An escapement pallet seen in profile: narrow heel, overhung shoulder, single
# swept point. Keep the polished face substantial enough to flash at a grazing eye.
static func _pallet(pen, at: Vector3, frame: Basis, size: float, ticket: Vector2) -> void:
	var rings: Array[PackedVector3Array] = []
	# radial station, tangential rake, half width, half height
	for s: Vector4 in [Vector4(0, 0, 0.17, 0.17), Vector4(0.40, 0.02, 0.19, 0.19),
			Vector4(0.49, -0.10, 0.45, 0.24), Vector4(0.72, -0.05, 0.40, 0.20),
			Vector4(1.16, 0.49, 0.055, 0.042)]:
		var mid := at + frame * Vector3(s.x, 0.0, s.y) * size
		rings.append(_fold(mid, frame.z * s.z * size, frame.y * s.w * size))
	pen.loft(rings, BRASS, ticket)


static func _escape(pen) -> void:
	# An asymmetric pair of opposed toothed sectors. The shader unwinds them
	# IN this tilted wheel's plane, then the longer one springs off the axle.
	var cant := Basis(Vector3.RIGHT, 0.78)
	for k in 2:
		var a := -0.51 + k * PI
		var sweep := 1.71 - 0.37 * k
		var radius := 0.28 - 0.054 * k
		var ticket := Vector2(k * 0.50, 1.0 if k == 0 else -1.0)
		_limb(pen, Vector3.ZERO, cant, radius, 1.0, a, sweep, 0.033, ticket)
		for j in 3:
			var b := a + j * sweep / 3.0
			_pallet(pen, cant * _radial(b) * radius, cant * Basis(Vector3.UP, -b),
				0.14 if j == 1 else 0.095, ticket)


static func _traveller(pen) -> void:
	var hub := Vector3.DOWN * 0.34
	_jewel(pen, Vector3.DOWN * 0.24, 0.195, 0.24, PEARL, Vector2.ZERO)
	var ecliptic := Basis(Vector3.RIGHT, 0.53)
	_limb(pen, hub, ecliptic, 0.402, 0.87, -0.51, 4.62, 0.027, Vector2(0.03, 1.0))
	var lunar := Basis(Vector3.UP, 1.84) * Basis(Vector3.RIGHT, 1.03)
	_limb(pen, hub, lunar, 0.30, 0.85, 1.52, 3.56, 0.032, Vector2(0.48, -1.0))
	# Detached moon rides the vacant sector of the degree scale.
	_jewel(pen, hub + ecliptic * _radial(4.69) * 0.455, 0.055, 0.065, GILT, Vector2(0.03, 1.0))
	for k in 2:
		var rings: Array[PackedVector3Array] = []
		for j in 25:
			var t := j / 24.0
			var a := 0.37 + k * 2.94 + (1.55 - k * 0.83) * t
			var lobe := sin(PI * t) + 0.57 * sin(TAU * t - 0.28)
			var arm := _radial(a)
			var mid := arm * (0.075 + (0.255 - 0.045 * k) * lobe)
			mid.y = -0.43 - (2.34 - 0.59 * k) * t
			var w := 0.003 + (0.038 + 0.048 * sin(PI * t)) * (1.0 - t * t)
			rings.append(_fold(mid, arm.rotated(Vector3.UP, 1.13) * w, arm * w * 0.43))
		pen.loft(rings, WAKE, Vector2(0.18 + 0.5 * k, 0.40))


static func _nick(pen) -> void:
	_pallet(pen, Vector3(-0.09, 0.055, 0.0), Basis(Vector3.FORWARD, -0.28), 0.23, Vector2.ZERO)


# Six pierced meridian leaves. Both cheeks join at the hinge and beak; the
# outer cheek has a high ridgeline, the return cheek is restrained and low.
static func _rosette(pen) -> void:
	for k in 6:
		var a := TAU * k / 6.0
		var ticket := Vector2(k / 6.0, float(k % 2))
		var reach := 0.944 if k % 2 == 0 else 0.80
		for rail in 2:
			var rings: Array[PackedVector3Array] = []
			for j in 21:
				var t := j / 20.0
				var bowl := sin(PI * t)
				var arm := _radial(a + 0.38 * (1.0 - t) - 0.11 * bowl)
				var side := arm.cross(Vector3.UP)
				var mid := arm * lerpf(0.09, reach, t) + side * bowl * (0.135 if rail == 0 else -0.074)
				mid.y = 0.033 + bowl * (0.135 if rail == 0 else 0.051)
				var w := 0.006 + bowl * (0.042 if rail == 0 else 0.018)
				rings.append(_fold(mid, side * w, Vector3.UP * (0.006 + w * 0.42)))
			pen.loft(rings, BRASS if rail == 0 else GILT, ticket)
		# Star-seams interlock at the foot; a second fine stroke reaches the
		# space BETWEEN leaves. No underlying disc or decal to cover the hit.
		var arm := _radial(a + PI / 6.0)
		var bed := Vector3.UP * 0.022
		var star := bed + arm * 0.41
		var start := bed + _radial(a) * 0.134
		var end := bed + _radial(a + TAU / 6.0) * 0.134
		pen.ribbon(PackedVector3Array([start, star, end]), PackedFloat32Array([0.014, 0.026, 0.014]),
			Vector3.UP, SILVER, ticket)
		pen.ribbon(PackedVector3Array([star, bed + arm * (reach - 0.13)]), PackedFloat32Array([0.023, 0.003]),
			Vector3.UP, SILVER, ticket)
		_jewel(pen, star + Vector3.UP * 0.018, 0.030, 0.024, PEARL, ticket)
