extends RefCounted
## The Blood Pit's burnt amphitheatre. All stone, bronze, cloth and floor paint
## share one opaque surface. Coordinates are metres in the stage's own frame;
## the backdrop starts beyond the hard wall. Nothing here owns physics or light.

const PAINT := preload("res://scripts/roguelite/blood_pit_paint.gdshader")
const GRAIN := preload("res://assets/world/textures/terrain_noise.png")
const BASALT := Color("50414a")
const SLATE := Color("725865")
const STONE := Color("ad877a")
const LIP := Color("d3aa88")
const BLOOD := Color("aa393c")
const OXBLOOD := Color("6e303c")
const BRONZE := Color("b57c4d")
const INK := Color("40333b")
const NO_CLOTH := Vector2(-1, -1)
const PIERS := 16
const ARCH_STONES := 11
const INLAY_OFFSETS := [0.0, 0.18, 0.71]
const INLAY_WIDTHS := [0.12, 0.48, 0.14]

static var _meshes: Dictionary = {}
var _st := SurfaceTool.new()
var _frame := Transform3D.IDENTITY


func build(host: Node3D, radius: float, outer_depth: float) -> void:
	var key := Vector2(radius, outer_depth)
	if not _meshes.has(key):
		_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var spacing := TAU / PIERS
		var reach := radius - 3.0
		for i in PIERS:
			var angle := spacing * i
			# The existing contact boxes are axis-aligned, even on the diagonals.
			_frame = Transform3D(Basis.IDENTITY, _polar(angle, reach))
			_pier(i)
			if i % 2 == 0:
				_frame = _toward_ring(angle + spacing * 0.5, reach * cos(spacing * 0.5))
				_rib(reach * sin(spacing * 0.5), i / 2)
			if i % 4 == 0:
				_frame = _toward_ring(angle + 0.14, radius - 5.4)
				_cresset()
		_frame = Transform3D.IDENTITY
		_seating(radius + outer_depth + 2.4)
		_inlay(radius - 8.4)
		_frame = _toward_ring(-PI * 0.5 - 0.14, radius + outer_depth + 13.0)
		_votive_blade()
		var mat := ShaderMaterial.new()
		mat.shader = PAINT
		mat.set_shader_parameter("grain", GRAIN)
		_st.set_material(mat)
		_st.index()
		_meshes[key] = _st.commit()
	var node := MeshInstance3D.new()
	node.name = "PaintedAmphitheatre"
	node.mesh = _meshes[key]
	# The arch stones take the parent's key, but do not add a stadium-sized
	# caster to every shadow cascade and brazier lamp.
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	host.add_child(node)


static func _polar(a: float, r: float, y: float = 0.0) -> Vector3:
	return Vector3(cos(a) * r, y, sin(a) * r)


static func _toward_ring(a: float, r: float) -> Transform3D:
	var front := -_polar(a, 1.0)
	return Transform3D(Basis(Vector3.UP.cross(front), Vector3.UP, front), _polar(a, r))


# Faces are specified counter-clockwise from their lit side; Godot's index
# order is clockwise. Cloth alone supplies UVs, shared with its reverse face.
func _tri(a: Vector3, b: Vector3, c: Vector3, ink: Color, ua := NO_CLOTH,
		ub := NO_CLOTH, uc := NO_CLOTH) -> void:
	var normal := _frame.basis * (b - a).cross(c - a).normalized()
	_st.set_normal(normal)
	_st.set_color(ink)
	_st.set_uv(ua)
	_st.add_vertex(_frame * a)
	_st.set_uv(uc)
	_st.add_vertex(_frame * c)
	_st.set_uv(ub)
	_st.add_vertex(_frame * b)


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, ink: Color) -> void:
	_tri(a, b, c, ink)
	_tri(a, c, d, ink)


# A convex cut stone in the vertical plane, its thickness along local Z.
func _cut(outline: PackedVector2Array, depth: float, ink: Color, z := 0.0) -> void:
	var front := Vector3.BACK * (depth * 0.5)
	var back := -front
	var v0 := Vector3(outline[0].x, outline[0].y, z)
	for i in outline.size():
		var u := outline[i]
		var v := outline[(i + 1) % outline.size()]
		var p := Vector3(u.x, u.y, z)
		var q := Vector3(v.x, v.y, z)
		_quad(p + back, q + back, q + front, p + front, ink.darkened(0.13))
		if i > 0 and i + 1 < outline.size():
			_tri(v0 + front, p + front, q + front, ink)
			_tri(v0 + back, q + back, p + back, ink)


# Polygonal courses, flared or undercut without buying separate primitives.
# Quarter-turned squares use half-diagonal radii to match the solid piers.
func _course(y: float, h: float, bottom: float, top: float, sides: int, ink: Color) -> void:
	for i in sides:
		var a := TAU * (i + 0.5) / sides
		var b := TAU * (i + 1.5) / sides
		var lo := _polar(a, bottom, y)
		var hi := _polar(a, top, y + h)
		_quad(lo, hi, _polar(b, top, y + h), _polar(b, bottom, y), ink)
		_tri(Vector3.UP * (y + h), _polar(b, top, y + h), hi, ink)


func _pier(i: int) -> void:
	_course(0, 0.42, 1.03, 1.03, 4, SLATE)
	_course(0.42, 0.26, 1.03, 0.86, 4, LIP)
	_course(0.68, 2.38, 0.86, 0.85, 4, STONE if i % 3 == 0 else SLATE)
	_course(3.06, 0.30, 0.89, 0.89, 4, OXBLOOD)
	_course(3.36, 1.04, 0.85, 0.88, 4, STONE)
	_course(4.4, 0.35, 0.88, 1.28, 4, BRONZE)
	_course(4.75, 0.23, 1.28, 1.28, 4, LIP)


func _rib(span: float, bay: int) -> void:
	# Alternating intact bays and shattered springers leave sky between ribs.
	var broken := bay in [1, 4, 7]
	for i in ARCH_STONES:
		if broken and i >= 3 - bay % 2 and i < ARCH_STONES - 2:
			continue
		var a := PI * i / ARCH_STONES + 0.003
		var b := PI * (i + 1) / ARCH_STONES - 0.003
		var key := i == ARCH_STONES / 2
		var outer := Vector2(span + (0.87 if key else 0.61), 4.0 if key else 3.67)
		var inner := Vector2(span - 0.59, 2.52)
		var foot := Vector2(0.0, 4.88)
		var sa := Vector2.from_angle(a)
		var sb := Vector2.from_angle(b)
		_cut([foot + sa * inner, foot + sa * outer, foot + sb * outer,
			foot + sb * inner], 1.18 if key else 0.98,
			BRONZE if key else (LIP if (bay + i) % 4 == 0 else STONE))
	if not broken:
		_banner(8.42, 0.69, 1.85 if bay % 3 else 2.25, 3.45 if bay % 2 else 4.15)


func _banner(y: float, z: float, width: float, length: float) -> void:
	# Fold and tear the silhouette itself; no alpha cutout or transparent sort.
	var hems := PackedFloat32Array([0.89, 1.06, 0.78, 0.96, 0.70, 0.92])
	for i in hems.size() - 1:
		var u := float(i) / (hems.size() - 1)
		var v := float(i + 1) / (hems.size() - 1)
		var a := Vector3((u - 0.5) * width, y, z)
		var b := Vector3((v - 0.5) * width, y, z)
		var c := b + Vector3(0.12, -length * hems[i + 1], 0.26 + 0.20 * sin(v * 11.0))
		var d := a + Vector3(0.12, -length * hems[i], 0.26 + 0.20 * sin(u * 11.0))
		var ua := Vector2(u, 0.0)
		var ub := Vector2(v, 0.0)
		var uc := Vector2(v, hems[i + 1])
		var ud := Vector2(u, hems[i])
		_tri(a, d, c, BLOOD, ua, ud, uc)
		_tri(a, c, b, BLOOD, ua, uc, ub)
		_tri(a, b, c, OXBLOOD, ua, ub, uc)
		_tri(a, c, d, OXBLOOD, ua, uc, ud)


func _cresset() -> void:
	_course(0.0, 0.29, 0.66, 0.55, 8, SLATE)
	_course(0.29, 0.76, 0.38, 0.26, 8, INK)
	_course(1.05, 0.46, 0.29, 0.88, 10, BRONZE)
	_course(1.51, 0.13, 0.90, 0.91, 10, LIP)
	_course(1.64, 0.03, 0.81, 0.78, 10, OXBLOOD)


func _seating(start: float) -> void:
	# Radial aisles divide banks of sloping terraces. Rows erode from the ends
	# inward, so the skyline changes height instead of tracing a second cylinder.
	for bay in 8:
		var rows := 4 + (bay + 1) % 3
		for row in rows:
			for seat in 5:
				if row > 1 and ((seat == 0 and row + bay % 3 >= rows - 1) or
						(seat == 4 and row + bay % 2 >= rows - 2)):
					continue
				var step := TAU / 8.0
				var a := step * (bay + 0.055 + 0.178 * seat) + 0.001
				var b := a + step * 0.178 - 0.002
				var r := start + 1.31 * row
				var y := 1.2 + row * 1.12
				var p := _polar(a, r, y)
				var q := _polar(b, r, y)
				var s := _polar(a, r + 1.30, y + 0.22)
				var t := _polar(b, r + 1.30, y + 0.22)
				var ink := SLATE if (seat + bay + row) % 3 else OXBLOOD
				_quad(_polar(a, r, -1.7), _polar(b, r, -1.7), q, p, ink)
				_quad(p, q, t, s, LIP if row % 3 == 2 else STONE)
				_quad(_polar(a, r + 1.30, -1.7), _polar(a, r, -1.7), p, s, BASALT)
				_quad(_polar(b, r, -1.7), _polar(b, r + 1.30, -1.7), t, q, BASALT)


func _inlay(reach: float) -> void:
	# A chipped tooth-and-double-filament border in the sand. Only this flat
	# pigment crosses into the open floor; the centre stays quiet under combat.
	for i in 96:
		var a := TAU * i / 96.0 + 0.001
		var b := TAU * (i + 1) / 96.0 - 0.001
		var lip := BRONZE if i % 4 else LIP
		for band in 3:
			var r := reach + float(INLAY_OFFSETS[band])
			var w := float(INLAY_WIDTHS[band])
			_quad(_polar(a, r, 0.016), _polar(b, r, 0.016), _polar(b, r + w, 0.016),
				_polar(a, r + w, 0.016), OXBLOOD if band == 1 else lip)
		if i % 3 == 0:
			_tri(_polar(a, reach, 0.018), _polar(0.5 * (a + b), reach - 0.89, 0.018),
				_polar(b, reach, 0.018), lip)


func _votive_blade() -> void:
	# A monumental blade driven into the north gallery, framed by a split
	# aureole. The grip, flared quillons and cold central ridge read from spawn.
	_course(-1.5, 7.5, 5.3, 3.5, 8, BASALT)
	_course(6.0, 0.64, 3.5, 3.8, 8, BRONZE)
	_course(6.64, 1.4, 3.8, 2.8, 8, STONE)
	var tip := Vector3(0, 6.72, 0.0)
	var left := Vector3(-1.65, 16, 0.0)
	var right := Vector3(1.65, 16, 0.0)
	var ridge := Vector3(0, 16.8, 0.68)
	_tri(tip, ridge, left, LIP)
	_tri(tip, right, ridge, SLATE)
	for side in [-1, 1]:
		var guard := PackedVector2Array([Vector2(0, 16.25), Vector2(3.1, 15.6),
			Vector2(4.6, 16.65), Vector2(5.15, 18.8), Vector2(0, 17.6)])
		if side < 0:
			for i in guard.size():
				guard[i] = Vector2(-guard[i].x, guard[i].y)
			guard.reverse()
		_cut(guard, 1.18, BRONZE)
	_course(16.6, 3.35, 0.65, 0.50, 8, OXBLOOD)
	_course(19.95, 1.09, 0.56, 1.18, 6, LIP)
	_course(21.04, 1.42, 1.18, 0.07, 6, BRONZE)
	for i in 22:
		if i in [4, 5, 6, 7]:
			continue
		var a := TAU * i / 22.0 + 0.003
		var b := TAU * (i + 1) / 22.0 - 0.003
		var centre := Vector2(0, 14.1)
		var u := Vector2.from_angle(a)
		var v := Vector2.from_angle(b)
		_cut([centre + u * 6.8, centre + u * 7.48, centre + v * 7.48,
			centre + v * 6.8], 0.84, STONE if i % 3 else BRONZE, -1.3)
