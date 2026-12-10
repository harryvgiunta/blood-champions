extends RefCounted
## Ember Ward (V2 release build): fiery feathered wings on gather, vest and worn.
const Atelier = preload("res://scripts/vfx/atelier.gd")
const ENAMEL := preload("res://scripts/vfx/schools/ember_mantle.gdshader")
enum Beat { GATHER, RELEASE, VEST, WORN }
const PAGES := {
	Beat.GATHER: &"ember/gather",
	Beat.VEST: &"ember/vest",
	Beat.WORN: &"ember/worn",
}
static var _worn: ShaderMaterial


static func dress(node: MeshInstance3D, stage: StringName) -> Array[ShaderMaterial]:
	var driven: Array[ShaderMaterial] = []
	var beat: int
	match stage:
		&"gather": beat = Beat.GATHER
		&"release": beat = Beat.RELEASE
		&"vest": beat = Beat.VEST
		_: return driven
	var paint := _material(beat)
	_install(node, beat, paint)
	driven.append(paint)
	return driven


static func mantle(node: MeshInstance3D) -> void:
	if _worn == null:
		_worn = _material(Beat.WORN)
	_install(node, Beat.WORN, _worn)


static func _material(beat: int) -> ShaderMaterial:
	var paint := ShaderMaterial.new()
	paint.shader = ENAMEL
	paint.set_shader_parameter("beat", beat)
	return paint


static func _install(node: MeshInstance3D, beat: int, paint: ShaderMaterial) -> void:
	var shape := Beat.GATHER if beat == Beat.RELEASE else beat
	node.mesh = Atelier.mesh(PAGES[shape])
	node.material_override = paint
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func _build(shape: int) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base := 0
	for side: float in [-1.0, 1.0]:
		if shape == Beat.GATHER:
			base = _staff_fan(surface, side, base)
		else:
			base = _pauldrons(surface, side, shape == Beat.VEST, base)
	var plated := surface.commit()
	if shape == Beat.GATHER:
		plated.custom_aabb = AABB(Vector3(-0.85, -0.75, -0.85), Vector3(1.7, 1.6, 1.7))
	elif shape == Beat.VEST:
		plated.custom_aabb = AABB(Vector3(-2.2, 0.4, -2.2), Vector3(4.4, 2.8, 4.4))
	else:
		plated.custom_aabb = plated.get_aabb().grow(0.05)
	return plated


static func _staff_fan(surface: SurfaceTool, side: float, base: int) -> int:
	for i in 4:
		var f := float(i) / 3.0
		var axis := Vector3(side * cos(1.45 * f - 0.64), 0.0, sin(1.45 * f - 0.64))
		var a := axis * 0.043 + Vector3.DOWN * 0.08
		var b := axis * (0.12 + 0.1 * f) + Vector3.UP * 0.055
		var c := axis * (0.25 + 0.08 * f) + Vector3.UP * 0.19
		var d := axis * (0.1 + 0.14 * f) + Vector3.UP * (0.39 - 0.18 * f)
		base = _feather(surface, a, b, c, d, axis, side, 0.076, f, i == 1 or i == 3, base)
	return base


static func _pauldrons(surface: SurfaceTool, side: float, vest: bool, base: int) -> int:
	for tier in 2:
		var count := 5 if tier == 0 else 4
		for i in count:
			var f := (float(i) + 0.5 * tier) / 4.0
			var phi := lerpf(-1.0, 1.37, f)
			var radial := Vector3(side * cos(phi), 0.0, sin(phi))
			var reach := (0.37 if tier == 0 else 0.25) + (0.075 if vest else 0.0)
			var drop := (0.26 + 0.26 * f if tier == 0 else 0.13 + 0.1 * f) + (0.07 if vest else 0.0)
			var a := Vector3(side * (0.185 + 0.012 * tier), 1.49 + 0.057 * tier, 0.025 + 0.12 * (f - 0.5))
			if vest:
				a += radial * 0.046 + Vector3.UP * 0.052
			var b := a + radial * 0.18 + Vector3.UP * 0.12
			var c := a + radial * (reach + 0.09) + Vector3.DOWN * (drop * 0.52)
			var d := a + radial * reach + Vector3(0.0, -drop, 0.055 + 0.08 * f)
			base = _feather(surface, a, b, c, d, radial, side, 0.093 if tier == 0 else 0.085,
				f * 0.76 + 0.18 * tier + (0.05 if side > 0.0 else 0.0), tier == 0 and i % 2 == 1, base)
	return base


static func _feather(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		radial: Vector3, side: float, width: float, order: float, coil: bool, base: int) -> int:
	const ROWS := 20
	const COLS := 5
	var stride := COLS + (2 if coil else 0)
	var enamel := Color(0.0, 0.0 if side < 0.0 else 1.0, 0.0)
	var fire := Color(1.0, enamel.g, 0.0)
	var stamp := Vector2(0.1 * order, fposmod(order * 2.31 + side * 0.13, 1.0))
	for row in ROWS + 1:
		var u := float(row) / ROWS
		var q := a.bezier_interpolate(b, c, d, u)
		var along := a.bezier_derivative(b, c, d, u).normalized()
		var frame := (Vector3.UP + radial * (0.15 + 2.0 * u)).normalized()
		if d.y > a.y:
			frame = radial
		var across := along.cross(frame).normalized()
		var crown := across.cross(along).normalized()
		var bell := sin(PI * pow(u, 0.78))
		var half_span := width * (0.023 + 0.96 * bell + 0.16 * (1.0 - u))
		for col in COLS:
			var v := float(col) / (COLS - 1)
			var h := 2.0 * v - 1.0
			var notch := 0.4 if (row == 11 or row == 15) and h * side > 0.5 else 0.0
			if row == 13 and h * side < -0.5:
				notch = 0.29
			var pos := q + across * (h * (1.0 - notch) * half_span) + crown * (1.0 - absf(h)) * 0.32 * half_span
			_point(surface, pos, (crown + across * (h * 0.48)).normalized(), Vector2(u, v), stamp, enamel)
		if coil:
			var angle := side * (u * TAU * 1.12 - 0.63)
			var curl := across * cos(angle) + crown * sin(angle)
			var band := q + across * cos(angle) * half_span * 1.17 + crown * sin(angle) * (0.018 + 0.65 * half_span)
			var tangent := (crown * cos(angle) - across * sin(angle)) * (0.001 + 0.019 * bell)
			_point(surface, band - tangent, curl, Vector2(u, 0.0), stamp, fire)
			_point(surface, band + tangent, curl, Vector2(u, 1.0), stamp, fire)
	for row in ROWS:
		var row_base := base + row * stride
		for col in COLS - 1:
			_quad(surface, row_base + col, stride)
		if coil:
			_quad(surface, row_base + COLS, stride)
	return base + (ROWS + 1) * stride


static func _point(surface: SurfaceTool, pos: Vector3, normal: Vector3, uv: Vector2, stamp: Vector2, code: Color) -> void:
	surface.set_uv(uv)
	surface.set_uv2(stamp)
	surface.set_color(code)
	surface.set_normal(normal)
	surface.add_vertex(pos)


static func _quad(surface: SurfaceTool, start: int, stride: int) -> void:
	surface.add_index(start)
	surface.add_index(start + stride)
	surface.add_index(start + stride + 1)
	surface.add_index(start)
	surface.add_index(start + stride + 1)
	surface.add_index(start + 1)
