extends RefCounted
## Bake-only carpentry for the fixed Hearthstead plots. All cuts are in metres;
## +Z faces the viewer in a wall frame, or the sky in a roof frame.
const Kit = preload("res://scripts/world/village_kit.gd")
const Textures = preload("res://scripts/world/texture_library.gd")
const CREAM := Color("fff6d1")
const OAK := Color("e6a461")
const HEART := Color("995838")
const LEAD := Color("37383b")
const COPPER := Color("d98c50")
const GILT := Color("f3bc5e")
const ARCH_STEPS := 12
# Shingle field, painted joinery. Keep the signwriter's colours concentrated
# at the entrance, with quieter, broader fields high on the skyline.
const LIVERIES := {
	"OrlaStore": [Color("36888c"), Color("3d9b79")],
	"BrannSmithy": [Color("42637b"), Color("e9664c")],
	"VeyArmoury": [Color("cd6743"), Color("237991")],
	"QuartermasterHall": [Color("246e89"), Color("f3ad39")],
	"NorthDwelling": [Color("da8050"), Color("338780")],
	"SouthDwelling": [Color("39779a"), Color("e96952")],
	"MarketStall": [Color("398890"), Color("f7b847")],
}

var _kit := Kit.materials()
var _stone := Textures.building_material("stone")
var _paint := Textures.building_material("plaster").duplicate() as StandardMaterial3D
var _metal := StandardMaterial3D.new()
var _glass := StandardMaterial3D.new()
var _m: Kit.Structure
var _rng := RandomNumberGenerator.new()
var _slate: Color
var _trim: Color


func _init() -> void:
	# Only the local copy gets vertex pigment. The plaster's fine lime grain
	# breaks up both whitewash and painted surfaces without painted-in shadows.
	for mat: StandardMaterial3D in [_paint, _metal, _glass]:
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
	_metal.metallic = 0.54
	_metal.roughness = 0.38
	_glass.roughness = 0.24
	_glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	_glass.emission_enabled = true
	_glass.emission = Color("ffae53")
	_glass.emission_energy_multiplier = 0.19


func build(row: Dictionary, solids: StaticBody3D) -> ArrayMesh:
	_m = Kit.Structure.new()
	_rng.seed = row.seed
	_slate = LIVERIES[row.name][0]
	_trim = LIVERIES[row.name][1]
	match row.kind:
		"keeper":
			# Read the seeded roof line from its actual pitched collider; don't
			# shadow the kit's RNG sequence or approximate the eaves by eye.
			for plane: CollisionShape3D in solids.get_children():
				if plane.basis.x.y > 0.0:
					var rise := -plane.position.x * plane.basis.x.y / plane.basis.x.x
					_hall(row.name, plane.position.y - rise, plane.position.y + rise)
					break
		"wattle": _roundhouse(row.name == "SouthDwelling")
		"frame": _market()
	# The stock panels and beams still go through the kit's charted palette.
	# Three hand-cut finishes share its other-material path, one draw each.
	for finish in [_paint, _metal, _glass]:
		if _m.surfaces.has(finish):
			(_m.surfaces[finish] as SurfaceTool).index()
	return _m.build_mesh()


func _frame(at: Vector3, yaw := 0.0, pitch := 0.0, roll := 0.0) -> Transform3D:
	return _m.push(Transform3D(Basis.from_euler(Vector3(pitch, yaw, roll)), at))


# Flat convex cut, points in mathematical positive winding. Reverse for Godot.
func _face(points: PackedVector3Array, tint: Color, finish: Material = null) -> void:
	if finish == null:
		finish = _paint
	var pen: SurfaceTool = _m.surfaces.get(finish)
	if pen == null:
		pen = SurfaceTool.new()
		pen.begin(Mesh.PRIMITIVE_TRIANGLES)
		_m.surfaces[finish] = pen
	var n := (points[1] - points[0]).cross(points[2] - points[0]).normalized()
	pen.set_normal(_m.group.basis * n)
	pen.set_color(tint)
	var anchor := _m.group * points[0]
	for i in range(2, points.size()):
		pen.add_vertex(anchor)
		pen.add_vertex(_m.group * points[i])
		pen.add_vertex(_m.group * points[i - 1])


func _cut(outline: PackedVector3Array, depth: float, tint: Color, finish: Material = null) -> void:
	_face(outline, tint, finish)
	var back := Vector3.FORWARD * depth
	var reverse := PackedVector3Array()
	for i in outline.size():
		var a := outline[i - 1]
		var b := outline[i]
		_face([a, a + back, b + back, b], tint, finish)
		reverse.append(b + back)
	reverse.reverse()
	_face(reverse, tint, finish)


func _board(at: Vector3, size: Vector3, tint: Color, finish: Material = null) -> void:
	var p := at + Vector3(-size.x, -size.y, size.z) * 0.5
	var w := Vector3.RIGHT * size.x
	var h := Vector3.UP * size.y
	_cut([p, p + w, p + w + h, p + h], size.z, tint, finish)


func _rail(a: Vector3, b: Vector3, width: float, depth: float, tint: Color) -> void:
	var span := b - a
	var saved := _frame((a + b) * 0.5, 0.0, 0.0, atan2(span.y, span.x))
	_board(Vector3.ZERO, Vector3(span.length(), width, depth), tint)
	_m.group = saved


# Continuous elliptic moulding. A dormer's rear edge follows the slope
# instead of leaving the ends of the barrel hanging through the ceiling.
func _arc(p: Vector3, rx: float, ry: float, width: float, depth: float,
		tint: Color, finish: Material = null, roof_grade := 0.0) -> void:
	var a := p + Vector3.RIGHT * rx
	var b := a + Vector3.RIGHT * width
	var tail := Vector3.FORWARD * depth
	var back_a := a + tail
	var back_b := b + tail
	_face([a, back_a, back_b, b], tint, finish)
	for i in ARCH_STEPS:
		var angle := PI * (i + 1) / ARCH_STEPS
		var v := Vector3(cos(angle), sin(angle), 0)
		var d := p + v * Vector3(rx, ry, 0)
		var c := d + v * width
		var back_c := c + tail
		var back_d := d + tail
		if roof_grade > 0.0:
			back_c.z -= (c.y - p.y) / roof_grade
			back_d.z -= (d.y - p.y) / roof_grade
		_face([a, b, c, d], tint, finish)
		_face([b, back_b, back_c, c], tint, finish)
		_face([d, back_d, back_a, a], tint, finish)
		_face([back_d, back_c, back_b, back_a], tint, finish)
		a = d
		b = c
		back_a = back_d
		back_b = back_c
	_face([b, back_b, back_a, a], tint, finish)


# Sill is local zero. Both the opening and the fanlight are through cuts;
# the leaded panes sit well behind the painted arch, visible from indoors too.
func _light(r: float, h: float, bow: float) -> void:
	var center := Vector3(0, h, 0)
	var amber := Color("f5b257")
	var straw := Color("ffdc8b")
	var lights := 3 if r > 0.43 else 2
	for i in lights:
		var x := -r + 2.0 * r * i / lights
		var end_x := x + 2.0 * r / lights
		for j in 2:
			var y := h * j * 0.5
			var top := y + h * 0.5
			_face([Vector3(x, y, 0), Vector3(end_x, y, 0), Vector3(end_x, top, 0),
				Vector3(x, top, 0)], amber.lerp(straw, _rng.randf_range(0.1, 0.36) + j * 0.35), _glass)
		if i > 0:
			_board(Vector3(x, h * 0.5, 0), Vector3(0.043, h, 0.08), LEAD)
	for i in ARCH_STEPS:
		var a := PI * i / ARCH_STEPS
		var b := PI * (i + 1) / ARCH_STEPS
		var p := center + Vector3(cos(a) * r, sin(a) * bow, 0)
		var q := center + Vector3(cos(b) * r, sin(b) * bow, 0)
		_face([center, p, q], straw, _glass)
		if i == 4 or i == 8:
			_rail(center, p, 0.032, 0.07, LEAD)
		# Spandrel above the arch fills the rectangular rough opening.
		var f := p + Vector3.BACK * 0.13
		var g := q + Vector3.BACK * 0.13
		_cut([f, Vector3(f.x, h + bow + 0.10, f.z), Vector3(g.x, h + bow + 0.10, g.z), g],
			0.26, HEART)
	for y: float in [h * 0.5, h]:
		_board(Vector3(0, y, 0), Vector3(2 * r, 0.045, 0.092), LEAD)
	for side in Kit.SIDES:
		Kit.add_box(_m, Vector3(0.085, h, 0.31), Vector3(side * (r + 0.03), h * 0.5, 0), _kit.daub)
		_board(Vector3(side * (r + 0.042), h * 0.5, 0.185), Vector3(0.09, h, 0.085), CREAM)
	_arc(center + Vector3.BACK * 0.23, r, bow, 0.09, 0.105, CREAM)
	_arc(center + Vector3.BACK * 0.205, r + 0.09, bow + 0.09, 0.048, 0.08, _trim)
	Kit.add_box(_m, Vector3(2 * r + 0.39, 0.108, 0.48), Vector3(0, -0.042, 0.058), _kit.bone)
	_board(Vector3(0, -0.114, 0.1), Vector3(2 * r + 0.21, 0.058, 0.28), _trim)


func _infill(x: float, width: float, top: float, window: bool, small := false) -> void:
	var saved := _frame(Vector3.RIGHT * x)
	var r := 0.31 if small else 0.55
	var h := 0.79 if small else 1.04
	var bow := 0.27 if small else 0.38
	var sill := 0.86 if small else 1.04
	var head := sill + h + bow + 0.10
	Kit.add_box(_m, Vector3(width, 0.55, 0.31), Vector3(0, 0.185, 0), _stone)
	Kit.add_box(_m, Vector3(width, 0.115, 0.32), Vector3(0, 0.48, 0), _kit.log_dark)
	if window:
		var pier := width * 0.5 - r
		for side in Kit.SIDES:
			_board(Vector3(side * (r + pier * 0.5), (head + sill) * 0.5, 0),
				Vector3(pier, head - sill, 0.26), Color.WHITE)
		_board(Vector3(0, (top + head) * 0.5, 0), Vector3(width, top - head, 0.26), Color.WHITE)
		var wall := _frame(Vector3.UP * sill)
		_light(r, h, bow)
		_m.group = wall
	else:
		sill = top
	_board(Vector3(0, (sill + 0.5) * 0.5, 0), Vector3(width, sill - 0.5, 0.26), Color.WHITE)
	_m.group = saved


func _entrance(top: float) -> void:
	# The separate painted board is 1.88 m wide at y=3.20, z=-3.44.
	# Seat its 32 cm stock in this lintel without crossing its painted face.
	_board(Vector3(0, (top + 2.6) * 0.5, 0), Vector3(1.8, top - 2.6, 0.26), Color.WHITE)
	Kit.add_box(_m, Vector3(2.36, 0.18, 0.52), Vector3(0, 2.69, 0.054), _kit.log_dark)
	for side in Kit.SIDES:
		var x := side * 1.01
		_board(Vector3(x, 1.31, 0), Vector3(0.22, 2.62, 0.43), HEART)
		_board(Vector3(x, 1.42, 0.23), Vector3(0.105, 2.31, 0.056), _trim)
		Kit.add_box(_m, Vector3(0.26, 0.42, 0.51), Vector3(side * 1.03, 0.17, 0), _stone)
		_board(Vector3(x, 2.49, 0), Vector3(0.27, 0.14, 0.54), OAK)
		_rail(Vector3(x, 2.42, 0.19), Vector3(side * 1.54, 3.05, 0.19), 0.112, 0.17, HEART)
	_board(Vector3(0, 2.61, 0.315), Vector3(2.43, 0.065, 0.08), GILT, _metal)


func _hall(label: String, eave: float, ridge: float) -> void:
	var loft := label == "OrlaStore" or label == "QuartermasterHall"
	var plate := eave + 0.2
	for side in Kit.SIDES:
		var saved := _frame(Vector3(0, 0, side * 3.0), PI if side < 0 else 0.0)
		for s in Kit.SIDES:
			_infill(s * 2.2, 2.6, plate, true)
			if side < 0 and loft:
				for hand in Kit.SIDES:
					var x := s * 2.2 + hand * 0.84
					_board(Vector3(x, 1.57, 0.17), Vector3(0.34, 1.16, 0.067), _trim)
					for y: float in [1.18, 1.95]:
						_board(Vector3(x, y, 0.216), Vector3(0.35, 0.063, 0.04), OAK)
		if side < 0:
			_entrance(plate)
		else:
			_infill(0, 1.8, plate, false)
		_gable(plate, ridge, loft and side < 0)
		_m.group = saved
		saved = _frame(Vector3(side * 3.5, 0, 0), side * PI * 0.5)
		for s in Kit.SIDES:
			_infill(s * 1.5, 3.0, plate, true)
		Kit.add_box(_m, Vector3(0.16, plate, 0.36), Vector3(0, plate * 0.5, 0), _kit.log_dark)
		Kit.add_box(_m, Vector3(6.1, 0.18, 0.38), Vector3(0, plate - 0.22, 0), _kit.log)
		for s in Kit.SIDES:
			var at := Vector3(s * 3.0, plate * 0.5, 0)
			_board(at, Vector3(0.384, plate, 0.38), HEART)
			Kit.add_box(_m, Vector3(0.43, 0.6, 0.43), Vector3(s * 3.0, 0.24, 0), _stone)
			_rail(Vector3(s * 2.94, plate - 1.1, 0.165), Vector3(s * 2.12, plate - 0.23, 0.165),
				0.113, 0.13, HEART)
		_m.group = saved
	_pitched(3.95, 3.56, eave, ridge)
	if loft:
		var hand := 1.0 if label == "QuartermasterHall" else -1.0
		_dormer(hand, eave, ridge)
		if hand > 0:
			_dormer(-hand, eave, ridge)
	else:
		_stack(label == "BrannSmithy", eave, ridge)


func _gable(plate: float, ridge: float, loft: bool) -> void:
	var apex := Vector3(0, ridge, 0.13)
	var foot := Vector3(3.5, plate, 0.13)
	var middle := 0.48 if loft else 0.0
	for side in Kit.SIDES:
		var a := Vector3(middle * side, plate, 0.13)
		var b := Vector3(foot.x * side, plate, 0.13)
		var c := apex.lerp(b, middle / foot.x)
		_cut([a, b, c] if side > 0 else [b, a, c], 0.26, Color.WHITE)
		_rail(Vector3(side * 2.64, plate, 0.17), Vector3(side * 1.15, ridge - 0.7, 0.17), 0.15, 0.16, HEART)
		_rail(Vector3(side * 3.5, plate - 0.06, 0.18), Vector3(0, ridge - 0.075, 0.18), 0.18, 0.19, OAK)
	Kit.add_box(_m, Vector3(7.2, 0.20, 0.39), Vector3(0, plate - 0.06, 0), _kit.log_dark)
	if loft:
		var y := 4.04
		var h := 0.46
		var bow := 0.32
		var head := y + h + bow + 0.1
		var shoulder := apex.lerp(foot, middle / foot.x)
		_board(Vector3(0, (plate + y) * 0.5, 0), Vector3(2 * middle, y - plate, 0.26), Color.WHITE)
		_board(Vector3(0, (head + shoulder.y) * 0.5, 0), Vector3(2 * middle, shoulder.y - head, 0.26), Color.WHITE)
		_cut([Vector3(-middle, shoulder.y, 0.13), shoulder, apex], 0.26, Color.WHITE)
		var saved := _frame(Vector3.UP * y)
		_light(middle, h, bow)
		_m.group = saved
	else:
		_board(Vector3(0, (plate + ridge) * 0.5, 0.15), Vector3(0.20, ridge - plate, 0.17), HEART)
		for side in Kit.SIDES:
			_rail(Vector3(0, plate + 0.38, 0.21), Vector3(side * 1.19, ridge - 0.8, 0.21), 0.104, 0.13, _trim)


# A single overlapping scale. Only the nose and long edges need a return;
# the top cut is buried under the next course. The roof deck closes the back.
func _tile(a: Vector3, b: Vector3, c: Vector3, d: Vector3, drop: float) -> void:
	var normal := (b - a).cross(d - a).normalized()
	var down := (a + b - c - d).normalized()
	var lip := normal * _rng.randf_range(0.070, 0.081)
	var heel := normal * 0.014
	var edge := PackedVector3Array([d + heel, a + lip, a.lerp(b, 0.18) + lip + down * drop * 0.76,
		a.lerp(b, 0.5) + lip + down * drop, a.lerp(b, 0.82) + lip + down * drop * 0.76, b + lip, c + heel])
	var tint := _slate.lerp(CREAM, _rng.randf_range(0.0, 0.115))
	_face(edge, tint)
	for i in range(1, edge.size()):
		var p := edge[i - 1]
		var q := edge[i]
		_face([p, p - lip, q - lip, q], tint.darkened(0.22))


func _pitched(run: float, half: float, eave: float, ridge: float) -> void:
	var rise := ridge - eave
	var length := Vector2(run, rise).length()
	var pitch := atan2(rise, run)
	var rows := roundi(length / 0.34)
	var step := length / rows
	var count := roundi(half * 2 / 0.46)
	var width := 2 * half / count
	for side in Kit.SIDES:
		var saved := _frame(Vector3(side * run, eave, 0), side * PI * 0.5, pitch - PI * 0.5)
		# Reed insulation, its dark bound edge and open timber soffit remain
		# legible from below, including from the walkable hall interior.
		Kit.add_box(_m, Vector3(2 * half, length, 0.166), Vector3(0, length * 0.5, 0), _kit.thatch)
		Kit.add_box(_m, Vector3(2 * half, 0.22, 0.18), Vector3(0, 0.11, 0), _kit.thatch_dark)
		for j in 5:
			Kit.add_box(_m, Vector3(0.14, length, 0.17),
				Vector3((j - 2) * (half - 0.3) * 0.5, length * 0.5, -0.123), _kit.log_dark)
		for row in rows:
			var y := step * row
			var offset := (row % 2) * 0.5
			for j in count + row % 2:
				var x0 := maxf(-half, (j - offset) * width - half) + 0.004
				var x1 := minf(half, (j + 1 - offset) * width - half) - 0.004
				var heel := minf(length + 0.04, y + step + 0.14)
				_tile(Vector3(x0, y, 0.087), Vector3(x1, y, 0.087), Vector3(x1, heel, 0.087),
					Vector3(x0, heel, 0.087), minf(0.104, (x1 - x0) * 0.28))
		_board(Vector3(0, -0.025, -0.04), Vector3(half * 2, 0.12, 0.245), HEART)
		_board(Vector3(0, -0.09, 0.03), Vector3(half * 2, 0.033, 0.085), COPPER, _metal)
		for s in Kit.SIDES:
			_board(Vector3(s * half, length * 0.5, -0.025), Vector3(0.14, length + 0.2, 0.33), _trim)
			_board(Vector3(s * (half + 0.071), length * 0.5, -0.08), Vector3(0.046, length + 0.22, 0.072), CREAM)
			_board(Vector3(s * half, length * 0.5, 0.164), Vector3(0.21, length + 0.22, 0.05), COPPER, _metal)
		_m.group = saved
	# Rolled ridge, lapped at broad intervals and closed by turned end caps.
	var saved := _frame(Vector3.UP * (ridge + 0.052))
	_arc(Vector3.BACK * (half + 0.16), 0.204, 0.19, 0.041, 2 * half + 0.32, COPPER, _metal)
	for i in 7:
		var z := (i - 3) * (half + 0.13) / 3
		_arc(Vector3.BACK * (z + 0.04), 0.235, 0.22, 0.031, 0.08, GILT, _metal)
	for side in Kit.SIDES:
		Kit.add_beam(_m, Vector3(0, 0, side * half), Vector3(0, 0, side * (half + 0.174)), 0.224, _kit.clay, 14)
	_m.group = saved


func _dormer(side: float, eave: float, ridge: float) -> void:
	var grade := (ridge - eave) / 3.95
	var foot := ridge - 2.83 * grade
	var saved := _frame(Vector3(side * 2.83, foot + 0.29, -1.12), side * PI * 0.5)
	# Cheeks and the barrel return die into the slope, not into the hall.
	for s in Kit.SIDES:
		_board(Vector3(s * 0.54, 0.13, -0.74), Vector3(0.16, 1.0, 1.74), _trim)
	_board(Vector3(0, -0.18, 0.012), Vector3(1.16, 0.36, 0.24), HEART)
	_light(0.46, 0.52, 0.31)
	_arc(Vector3(0, 0.53, 0.27), 0.59, 0.448, 0.112, 0.27 + 0.77 / grade, _slate, null, grade)
	_arc(Vector3(0, 0.53, 0.29), 0.599, 0.46, 0.065, 0.1, COPPER, _metal)
	_m.group = saved


func _stack(twin: bool, eave: float, ridge: float) -> void:
	var side := 1.0 if twin else -1.0
	var base := ridge - 1.39 * (ridge - eave) / 3.95
	var saved := _frame(Vector3(side * 1.39, base, 1.44))
	var height := 2.05 if twin else 1.41
	var width := 1.0 if twin else 0.64
	Kit.add_box(_m, Vector3(0.65, height + 0.34, width), Vector3(0, (height - 0.34) * 0.5, 0), _stone)
	var flashing := _frame(Vector3.UP * 0.19, 0, 0, -side * atan2(ridge - eave, 3.95))
	_board(Vector3.ZERO, Vector3(1.06, 0.125, width + 0.28), COPPER, _metal)
	_m.group = flashing
	Kit.add_box(_m, Vector3(0.76, 0.116, width + 0.12), Vector3.UP * (height - 0.22), _kit.clay)
	_board(Vector3.UP * height, Vector3(0.85, 0.14, width + 0.2), CREAM)
	var pots := 2 if twin else 1
	for i in pots:
		var p := Vector3(0, height, (i - (pots - 1) * 0.5) * 0.49)
		Kit.add_cone(_m, 0.205, 0.47, p + Vector3.UP * 0.26, _kit.clay, 10, 0.74)
		Kit.add_ring(_m, p + Vector3.UP * 0.49, 0, 0.13, 0.206, _kit.clay_dark, 0, 12, 5)
		Kit.add_cone(_m, 0.132, 0.02, p + Vector3.UP * 0.496, _kit.char, 12, 1.0)
	_m.group = saved


# A swept bell, not stacked straight cones. Each course loses scales as the
# circumference falls. Keep broad tails down at eye level and a narrow neck.
func _radius(t: float) -> float:
	return 0.31 + 2.34 * pow(1.0 - t, 1.32)


func _radial(angle: float, radius: float, y: float) -> Vector3:
	return Vector3(sin(angle) * radius, y, cos(angle) * radius)


func _roundhouse(tall: bool) -> void:
	for i in 12:
		var a := TAU * i / 12
		var saved := _frame(_radial(a, 2.15, 0), a)
		if i != 0:
			_infill(0, 1.17, 2.45, i % 3 == 1 or i == 11, true)
		var x := 2.15 * tan(PI / 12)
		_board(Vector3(x, 1.23, 0), Vector3(0.15, 2.46, 0.38), HEART)
		if i == 0:
			_board(Vector3(0, 2.35, 0), Vector3(1.22, 0.18, 0.33), _trim)
			_arc(Vector3(0, 1.96, 0.22), 0.52, 0.30, 0.09, 0.38, OAK)
		Kit.add_box(_m, Vector3(1.23, 0.14, 0.38), Vector3(0, 2.4, 0), _kit.log_dark)
		_m.group = saved
	var height := 3.31 if tall else 2.74
	var rows := 10 if tall else 9
	var spring := 2.46
	for j in rows:
		var t := float(j) / rows
		var next := float(j + 1) / rows
		var r := _radius(t)
		var r2 := _radius(next)
		var y := spring + height * t
		var y2 := spring + height * next
		var n := maxi(8, roundi(TAU * r / 0.43))
		Kit.add_cone(_m, r, y2 - y, Vector3.UP * (y + y2) * 0.5,
			_kit.thatch_dark if j > 0 else _kit.thatch, 32, r2 / r)
		var lap := 0.39 if j < rows - 1 else 0.0
		var tip := lerpf(r, r2, 1 + lap) + 0.035
		for k in n:
			var a := TAU * (k + (j % 2) * 0.5) / n
			var b := a + TAU / n
			var top := lerpf(y, y2, 1 + lap)
			_tile(_radial(a + 0.003, r + 0.042, y), _radial(b - 0.003, r + 0.042, y),
				_radial(b - 0.003, tip, top), _radial(a + 0.003, tip, top), 0.099)
	Kit.add_ring(_m, Vector3.UP * spring, 0, 2.49, 2.68, _kit.log, 0, 36, 6)
	var peak := Vector3.UP * (spring + height)
	Kit.add_cone(_m, 0.43, 0.26, peak + Vector3.UP * 0.07, _kit.clay, 18, 0.78)
	Kit.add_cone(_m, 0.31, 0.32, peak + Vector3.UP * 0.31, _kit.char, 16, 1.0)
	for i in 6:
		var p := peak + _radial(TAU * i / 6, 0.325, 0.18)
		Kit.add_beam(_m, p, p + Vector3.UP * 0.32, 0.04, _kit.log, 6)
	Kit.add_cone(_m, 0.51, 0.42, peak + Vector3.UP * 0.65, _kit.clay, 18, 0.12)
	Kit.add_ball(_m, 0.095, peak + Vector3.UP * 0.89, _kit.bone)


func _market() -> void:
	# Keep the entire span between the four original posts open to walk through.
	for side in Kit.SIDES:
		var saved := _frame(Vector3(0, 0, side * 1.5), PI if side < 0 else 0.0)
		for s in Kit.SIDES:
			var p := Vector3.RIGHT * (s * 2.0)
			Kit.add_box(_m, Vector3(0.31, 0.4, 0.31), p + Vector3.UP * 0.16, _stone)
			_board(p + Vector3.UP * 1.6, Vector3(0.214, 2.81, 0.214), HEART)
			_board(p + Vector3.UP * 2.75, Vector3(0.31, 0.15, 0.31), _trim)
			_rail(p + Vector3.UP * 2.21, Vector3(s * 1.24, 2.92, 0), 0.13, 0.13, OAK)
			_rail(Vector3(0, 3.01, 0), Vector3(s * 1.19, 3.39, 0), 0.11, 0.13, _trim)
		Kit.add_box(_m, Vector3(4.53, 0.18, 0.26), Vector3(0, 2.94, 0), _kit.log_dark)
		_board(Vector3(0, 3.34, 0), Vector3(0.12, 0.82, 0.14), OAK)
		_board(Vector3(0, 3.03, 0.16), Vector3(4.48, 0.09, 0.25), HEART)
		for i in 10:
			var p := Vector3((i - 4.5) * 0.44, 2.99, 0.26)
			_cut([p + Vector3(-0.22, -0.16, 0), p + Vector3(0, -0.29, 0), p + Vector3(0.22, -0.16, 0),
				p + Vector3(0.22, 0.05, 0), p + Vector3(-0.22, 0.05, 0)], 0.045, _trim if i % 2 else CREAM)
		_m.group = saved
	_pitched(2.25, 1.83, 3.02, 3.95)
