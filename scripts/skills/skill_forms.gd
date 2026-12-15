extends RefCounted
## Indexed brushwork, generated once per distinct silhouette. Each form packs
## hard facets and soft strokes in the same surface. UV along/across a stroke,
## UV2 animation channel/phase, COLOR heat/brush/reserved/opacity.
const X := Vector3.RIGHT
const Y := Vector3.UP
const Z := Vector3.BACK
const HARD := 0.0
const SOFT := 0.5
const FIRE := 1.0
# Animation IDs match skill_ink.gdshader.
enum { BODY, SPIN, WAKE, BURST, CUT, WHIRL, CRACK, THREAD, SEAL, COUNTDOWN,
	WAVE, RAIN, FUNNEL, RIB, WALL, SPIRIT, PLUME, ASH, TUMBLE,
	CHAIN, REEL, LATCH, COMET, CINDER, PINION }
var _points := PackedVector3Array()
var _uv := PackedVector2Array()
var _motion := PackedVector2Array()
var _paint := PackedColorArray()
var _indices := PackedInt32Array()
var _channel: int = BODY
var _phase := 0.0
var _brush := HARD
var _last_pair := 0


func _pen(channel: int, phase := 0.0, brush := HARD) -> void:
	_channel = channel
	_phase = phase
	_brush = brush


func _vertex(p: Vector3, u: float, v: float, heat: float, alpha: float) -> void:
	_points.append(p)
	_uv.append(Vector2(u, v))
	_motion.append(Vector2(_channel, _phase))
	_paint.append(Color(heat, _brush, 0.0, alpha))


func _face(a: Vector3, b: Vector3, c: Vector3, heat: float, alpha := 1.0) -> void:
	var i := _points.size()
	_indices.append_array(PackedInt32Array([i, i + 1, i + 2]))
	_vertex(a, 0.0, -1.0, heat, alpha)
	_vertex(b, 0.0, 1.0, heat * 0.8, alpha)
	_vertex(c, 1.0, 0.0, minf(heat + 0.18, 1.0), alpha)


## Advance an indexed strip. u starts at zero for each fresh stroke.
func _stroke(center: Vector3, half_width: Vector3, u: float, heat: float, alpha := 1.0) -> void:
	var i := _points.size()
	if u > 0.0:
		_indices.append_array(PackedInt32Array([_last_pair, _last_pair + 1, i, i, _last_pair + 1, i + 1]))
	_last_pair = i
	_vertex(center - half_width, u, -1.0, heat, alpha)
	_vertex(center + half_width, u, 1.0, heat, alpha)


## Faceted tapered section, split along the spine for a glinting bevel.
func _blade(a: Vector3, b: Vector3, side: Vector3, heat := 0.65, bulge := 0.36) -> void:
	var middle := a.lerp(b, bulge)
	var ridge := side.cross((b - a).normalized()) * 0.55
	for sign_value in [-1.0, 1.0]:
		var edge: Vector3 = middle + side * sign_value
		_face(a, edge, middle + ridge, heat * 0.42)
		_face(middle + ridge, edge, b, heat)
		_face(a, middle - ridge, edge, heat * 0.32)
		_face(edge, middle - ridge, b, heat * 0.72)


func _finish() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _points
	arrays[Mesh.ARRAY_INDEX] = _indices
	arrays[Mesh.ARRAY_TEX_UV] = _uv
	arrays[Mesh.ARRAY_TEX_UV2] = _motion
	arrays[Mesh.ARRAY_COLOR] = _paint
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _radial(angle: float) -> Vector3:
	return Vector3(sin(angle), 0.0, -cos(angle))


func _bolt(form: String) -> void:
	# Heads point down local -Z. The wake grows back towards +Z, clipped at birth.
	_pen(BODY)
	match form:
		"whirling_axe": _axe()
		"shield_ricochet": _shield()
		"meteor": _meteor()
		"big_arrow":
			_big_arrow()
			return
		"grapple_hook":
			_grapple(true)
			return
		"bone_shrapnel":
			_pen(TUMBLE)
			_blade(Z * 1.9, -Z * 2.9, X * 0.67, 0.95)
			for s: float in [-1.0, 1.0]:
				var knot := X * s * 0.72 + Z * 1.55
				_blade(-Z * 1.3, knot, Y * 0.48, 0.84, 0.78)
				_blade(knot, X * s * 0.85 + Z * 2.1, Y * 0.38, 1.0)
		"impale", "barrage":
			var spear := form == "impale"
			var shaft := 6.8 if spear else 5.1
			_blade(Z * shaft, -Z * 3.1, X * 0.26, 0.74, 0.56)
			_blade(Z * 0.4, -Z * 3.4, X * 0.78, 0.92)
			for i in 3:
				var fin := X.rotated(Z, TAU * i / 3.0)
				var barb := fin * 0.88 + Z * 0.7
				_face(-Z * 1.8, barb, Z * 0.12, 0.8)
				_face(Z * (shaft - 2.3), fin * 0.85 + Z * shaft, Z * (shaft - 0.3), 0.68)
				if spear:
					_blade(Z * 1.6, fin - Z * 1.1, fin.cross(Z) * 0.23, 0.99)
		"fan_of_knives":
			# Kukri silhouette with a hooked point and an upswept crossguard.
			_pen(TUMBLE)
			_blade(Z * 2.8, -Z * 0.8, X * 0.32, 0.54)
			_blade(Z * 0.86 - X * 1.1, Z * 0.3 + X, Y * 0.3, 0.93)
			var tip := -Z * 3.55 + X * 0.85
			var ridge := -Z * 1.7 + Y * 0.3
			for s: float in [-1.0, 1.0]:
				var heel := Z * 0.62 + X * 0.42 * s
				var belly := -Z * 1.5 + X * 0.91 * s
				_face(heel, belly, ridge, 0.38 + s * 0.17)
				_face(belly, tip, ridge, 0.76 + s * 0.2)
				_face(heel, Z * 0.8, ridge, 0.64)
		_:
			# Heavy thrown star with four recurved vanes.
			_pen(TUMBLE)
			_blade(Z * 1.85, -Z * 2.2, X * 0.61, 0.95)
			for i in 4:
				var radial := X.rotated(Z, PI * 0.5 * i)
				_blade(Z * 1.1, radial - Z, radial.cross(Z) * 0.44, 0.77)
	var fire := form == "meteor"
	for i in (8 if fire else 3):
		var side := X.rotated(Z, i * 2.4)
		_pen(WAKE, i * 0.37, FIRE if fire else SOFT)
		for j in 11:
			var u := j * 0.1
			var spin := side.rotated(Z, u * 2.45)
			var center := spin * (0.0 if i == 0 else 0.46) * (1.0 - u) + Z * u
			var width := (1.18 if i == 0 else 0.45) * (1.0 - u * 0.95)
			_stroke(center, spin.cross(Z) * width, u, 0.91 - u * 0.56, 0.92 - u * 0.91)


func _big_arrow() -> void:
	# The point leads by one hit radius. Twin chevrons on each flight and
	# long, straight luminous rails keep the shaft legible from the rear.
	var point := -Z
	var nock := Z * 8.8
	for i in 4:
		var out := X.rotated(Z, i * PI * 0.5)
		var side := out.cross(Z)
		var barb := out * 0.98 + Z * 1.94
		var ridge := Z * 0.91 + out * 0.29
		_pen(BODY)
		_face(point, barb, ridge, 0.43 + i * 0.12)
		_face(ridge, barb, Z * 1.33, 0.27)
		_blade(point, barb, side * 0.067, 0.99, 0.76)
		_stroke(Z * 1.05 + out * 0.13, side * 0.13, 0.0, 0.33)
		_stroke(nock + out * 0.11, side * 0.11, 1.0, 0.56)
		_blade(Z * 1.33 + out * 0.15, nock + out * 0.12, side * 0.041, 1.0)
		for j in 2:
			var root := Z * (5.7 + j * 1.19)
			var quill := root + out * 0.86 + Z * 0.91
			var tip := quill + Z * 1.07
			_face(root, quill, tip, 0.94)
			_face(root, root + Z * 1.06, tip, 0.45)
		_pen(WAKE, i * 1.7, SOFT)
		_stroke(out * 0.91 + Z * 0.22, side * 0.16, 0.0, 0.96, 0.84)
		_stroke(out * 0.57 + Z * 0.54, side * 0.09, 0.45, 0.74, 0.53)
		_stroke(out * 0.36 + Z, side * 0.016, 1.0, 0.66, 0.0)
	_pen(BODY)
	_blade(nock - Z, nock + Z * 0.36, X * 0.23, 1.0, 0.72)


func _grapple(flying: bool) -> void:
	# One surface, even at the full 36 m reach. Phase is distance from the
	# anchor in link radii (8 * 0.045 m pitch). Alternate the planes of the eyes.
	for i in 100:
		var side := X.rotated(Z, PI * (0.25 + 0.5 * (i % 2)))
		_pen(REEL if flying else CHAIN, 4.0 + i * 8.0)
		for j in 9:
			var angle := TAU * j / 8.0
			var rim := side * cos(angle) + Z * sin(angle)
			var loop := side * (1.69 * cos(angle)) + Z * (4.84 * sin(angle))
			_stroke(loop, rim * 0.56, j / 8.0, 0.62 + 0.35 * cos(angle + i))
	_pen(BODY if flying else LATCH)
	_blade(Z * 2.47, -Z * 1.08, X * 0.54, 0.86, 0.68)
	for i in 3:
		var out := X.rotated(Z, i * TAU / 3.0)
		var side := out.cross(Z)
		var jaw := out * 1.31 - Z * 0.03
		var heel := out * 1.48 + Z * 0.87
		var talon := out * 0.69 + Z * 1.78
		_blade(-Z * 0.88, jaw, side * 0.33, 0.73, 0.61)
		_blade(jaw - Z * 0.27, heel + Z * 0.16, side * 0.27, 0.86)
		_blade(heel - Z * 0.21, talon, side * 0.34, 1.0)
		_face(jaw, heel, jaw + Z * 0.64 - out * 0.23, 0.37)
		_face(talon, heel, heel - out * 0.64 - Z * 0.26, 0.79)
		_blade(Z * 2.49, Z * 1.62 + out * 0.4, side * 0.29, 0.97)


func _comet() -> void:
	# Swept curls of pearl smoke around a shorter, hotter fire train. The
	# shader maps each station back onto the launch arc by its UV.x lag.
	for i in 10:
		var smoke := i < 5
		var phase := i * 2.39996
		_pen(COMET, phase, SOFT if smoke else FIRE)
		for j in 25:
			var u := j / 24.0
			var side := X.rotated(Z, phase + u * 2.7)
			var swell := sin(phase + u * 27.0)
			var center := side * (0.47 + u * (0.71 + swell * 0.34) if smoke else 0.59 * (1.0 - u))
			var width := 0.73 + u * (0.76 + swell * 0.42) if smoke else 1.16 - u
			var heat := 0.82 + 0.07 * swell if smoke else 0.94 - 0.61 * u
			_stroke(center, side.cross(Z) * width, u, heat, (0.53 if smoke else 1.0) * (1.0 - u * u))
	_pen(COMET)
	for i in 12:
		var a := X.rotated(Z, TAU * i / 12.0)
		var b := X.rotated(Z, TAU * (i + 1) / 12.0)
		_face(-Z, a, b, 0.97)
		_face(Z, a, b, 0.93)
		_blade(-Z * 0.91 + a * 0.33, Z * 0.83 + b * 0.59, a * 0.66, 0.68, 0.48)


func _axe() -> void:
	_pen(SPIN)
	_blade(Z, -Z * 0.83, X * 0.10, 0.64, 0.61)
	_blade(Z * 1.12, Z * 0.61, X * 0.17, 0.94)
	for s: float in [-1.0, 1.0]:
		var socket := -Z * 0.48
		var prev := Vector3.ZERO
		for i in 11:
			var u := i / 10.0
			var edge := socket + X * s * (0.78 - 0.22 * cos(u * PI)) + Z * (u - 0.48) * 0.94
			if i > 0:
				_face(socket + Y * 0.13, prev, edge, 0.27 + u * 0.4)
				_face(socket - Y * 0.13, edge, prev, 0.36 + u * 0.2)
			_stroke(edge, X * 0.053, u, 0.97)
			prev = edge
	_pen(SPIN, 0.0, SOFT)
	for j in 2:
		for i in 21:
			var u := i / 20.0
			var outward := _radial(j * PI + u * 2.53)
			_stroke(outward * 0.92, outward * (0.22 - u * 0.19), u, 0.88, 0.9 - u * 0.88)


func _shield() -> void:
	_pen(SPIN)
	for i in 32:
		var a := _radial(TAU * i / 32.0)
		var b := _radial(TAU * (i + 1) / 32.0)
		_face(a, b, Y * 0.22, 0.22 + 0.14 * (i % 2), 0.89)
		if i % 4 == 0:
			_blade(Y * 0.24, a * 0.96, a.cross(Y) * 0.14, 0.87)
			_face(a * 0.74 + Y * 0.12, b + Y * 0.06, b * 0.68 + Y * 0.12, 0.88)
	for i in 33:
		var a := _radial(TAU * i / 32.0)
		_stroke(a * 0.97 + Y * 0.038, a * 0.055 + Y * 0.055, i / 32.0, 0.95)
	_blade(-Y * 0.14, Y * 0.43, X * 0.3, 0.97, 0.63)


func _meteor() -> void:
	_pen(TUMBLE)
	for i in 11:
		var a := X.rotated(Z, TAU * i / 11.0)
		var b := X.rotated(Z, TAU * (i + 1) / 11.0)
		var lip := a * (0.83 + 0.13 * sin(i * 25.7))
		_face(-Z * 1.04, a, b, 0.97)
		_face(Z, a, b, 0.82)
		_blade(-Z + lip * 0.44, Z * 0.76 + a * 0.9, a.cross(Z) * 0.24, 0.21, 0.72)
		_face(lip + a * 0.12, (a + b) * 0.57, a * 0.62 - Z * 0.68, 0.08 + 0.09 * (i % 3))


func _cut(form: String) -> void:
	var full := form == "whirl"
	var hot := form == "sear"
	for wing in (2 if full else 1):
		for j in 4:
			_pen(WHIRL if full else CUT, wing * PI, FIRE if hot else SOFT)
			for i in 37:
				var u := i / 36.0
				var side := _radial((u - 0.5) * 2.71 + j * 0.065)
				var taper := maxf(0.015, sin(u * PI))
				var offset := side * (0.99 - j * 0.083) + Y * ((j - 1.5) * 0.035 + 0.08 * sin(u * TAU))
				var width := (0.031 if j == 0 else 0.13 if j == 1 else 0.019)
				_stroke(offset, (side + Y * 0.43) * taper * width, u, 1.0 - j * 0.19, taper)
		if full:
			_pen(WHIRL, wing * PI)
			_blade(-Z * 0.33, X * 0.59 - Z * 0.8, X * 0.085, 0.98)


func _burst(form: String) -> void:
	for i in 22:
		var angle := i * 2.39996
		var side := X.rotated(Z, angle)
		var ray := (side - Z * (0.42 + sin(7.3 * i))).normalized()
		var length := 0.48 + 0.49 * absf(cos(i * 3.7))
		var solid := i % 3 == 0
		_pen(BURST, i * 0.134, HARD if solid else FIRE if form == "flare" else SOFT)
		if solid:
			_blade(ray * length * 0.39, ray * length, side.cross(Z) * (0.09 if form == "shatter" else 0.042), 0.86)
		else:
			var width := 0.17 if form == "flare" else 0.067
			_stroke(ray * 0.03, side.cross(Z) * width, 0.0, 1.0)
			_stroke(ray * length * 0.41, side.cross(Z) * width * 0.54, 0.45, 0.84)
			_stroke(ray * length, side.cross(Z) * 0.007, 1.0, 0.52, 0.1)


func _thread() -> void:
	for i in 5:
		_pen(THREAD, i * TAU / 5.0, SOFT)
		for j in 33:
			var u := j / 32.0
			var side := X.rotated(Z, 7.0 * u + i * TAU / 5.0)
			var curve := side * (sin(u * PI) * (2.0 + sin(i * 3.4 + u * 8.4)))
			_stroke(curve - Z * u, side.cross(Z) * (1.05 if i == 0 else 0.67), u, 0.66)
