extends RefCounted
## Fireball (V2 release build): spinning fiery crescent gather and solar kiln burst.
const Atelier = preload("res://scripts/vfx/atelier.gd")
const Paint := preload("res://scripts/vfx/schools/solar_furnace.gdshader")
const Gas = preload("res://scripts/vfx/schools/solar_gas.gdshader")
const FIRE_ATLAS = preload("res://assets/vfx/flame_8x1.png")
const SMOKE_ATLAS = preload("res://assets/vfx/smoke_8x1.png")
enum Beat { GATHER, RELEASE, FLIGHT, CONTACT, BURST }
const BEATS := {&"gather": Beat.GATHER, &"release": Beat.RELEASE, &"flight": Beat.FLIGHT,
	&"contact": Beat.CONTACT, &"burst": Beat.BURST}
const PAGES := [&"furnace/0", &"furnace/1", &"furnace/2", &"furnace/3", &"furnace/4"]
static var _flight_paint: ShaderMaterial


static func dress(node: MeshInstance3D, stage: StringName) -> Array[ShaderMaterial]:
	var driven: Array[ShaderMaterial] = []
	if not BEATS.has(stage):
		return driven
	var beat: int = BEATS[stage]
	node.mesh = Atelier.mesh(PAGES[beat])
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if beat == Beat.FLIGHT and _flight_paint != null:
		node.material_override = _flight_paint
		return driven
	var mat := ShaderMaterial.new()
	mat.shader = Paint
	mat.set_shader_parameter("beat", beat)
	node.material_override = mat
	if beat == Beat.FLIGHT:
		_flight_paint = mat
	else:
		driven.append(mat)
	if beat == Beat.BURST:
		var halo := MeshInstance3D.new()
		halo.name = "SolarGasHalo"
		halo.mesh = Atelier.mesh(&"furnace/gas")
		halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var gas := ShaderMaterial.new()
		gas.shader = Gas
		gas.set_shader_parameter(&"flame", FIRE_ATLAS)
		gas.set_shader_parameter(&"soot", SMOKE_ATLAS)
		halo.material_override = gas
		node.add_child(halo)
		driven.append(gas)
	return driven


static func _build_gas() -> ArrayMesh:
	var cards := SurfaceTool.new()
	cards.begin(Mesh.PRIMITIVE_TRIANGLES)
	var first := 0
	for medium in 2:
		var count := 10 if medium == 0 else 17
		for i in count:
			var season := fposmod(0.29 + i * 0.618034 + medium * 0.19, 1.0)
			var bearing := i * 2.39996 + sin(i * 1.7) * 0.25
			var reach := 0.73 * sqrt(float(i) / count)
			var at := Vector3(reach * cos(bearing), 0.06 + season * 0.09, reach * sin(bearing))
			for corner: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]:
				cards.set_uv(corner)
				cards.set_uv2(Vector2(medium, season))
				cards.add_vertex(at)
			for index in [0, 1, 2, 0, 2, 3]:
				cards.add_index(first + index)
			first += 4
	var made := cards.commit()
	made.custom_aabb = AABB(Vector3(-1.65, -0.65, -1.65), Vector3(3.3, 3.0, 3.3))
	return made


class KilnMesh:
	var points := PackedVector3Array()
	var uv := PackedVector2Array()
	var recipe := PackedVector2Array()
	var indices := PackedInt32Array()

	func bake(beat: int) -> ArrayMesh:
		match beat:
			Beat.GATHER, Beat.FLIGHT:
				_coal()
				if beat == Beat.FLIGHT:
					_wake()
				else:
					for i in 3:
						_sheet(i * 2.21, 2.3 - 0.34 * i, Vector2(0.13, 0.06), Vector2(0.21, -0.15),
							Vector2(0.51, 0.15), Vector2(0.58 - i * 0.06, -0.16), 0.16, i * 0.43)
			Beat.RELEASE:
				_sheet(0.4, 0.53, Vector2(0.02, 0.0), Vector2(0.05, 0.26), Vector2(0.01, 0.53), Vector2(0.11, 0.76), 0.22, 0.28)
				_sheet(3.5, -1.25, Vector2(0.11, 0.17), Vector2(0.32, 0.12), Vector2(0.36, -0.11), Vector2(0.25, -0.3), 0.13, 0.84)
				_clot(Vector2(0.04, -0.04), Vector3(0.13, 0.21, 0.14), 0.36, 4.0)
				_clot(Vector2(-0.16, 0.08), Vector3(0.12, 0.11, 0.13), 0.72, 2.0)
				_slivers(4, 0.38)
			Beat.CONTACT:
				for i in 5:
					_sheet(1.41 * i, 0.22, Vector2(0.012, 0.012), Vector2(0.016, 0.24), Vector2(0.17, 0.3),
						Vector2(0.24 + 0.045 * (i % 3), 0.12), 0.108, fmod(i * 0.382, 1.0))
			Beat.BURST:
				_blast()
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = points
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_TEX_UV2] = recipe
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.custom_aabb = mesh.get_aabb().grow(0.65)
		if beat == Beat.BURST:
			mesh.custom_aabb = AABB(Vector3(-1.25, -0.28, -1.25), Vector3(2.5, 1.75, 2.5))
		return mesh

	func _v(p: Vector3, u: float, v: float, kind: float, load_value: float) -> int:
		var idx := points.size()
		points.append(p)
		uv.append(Vector2(u, v))
		recipe.append(Vector2(kind, load_value))
		return idx

	func _quad(a: int, b: int, c: int, d: int) -> void:
		indices.append_array(PackedInt32Array([a, b, c, a, c, d]))

	func _coal() -> void:
		var fore := PackedVector3Array()
		var aft := PackedVector3Array()
		for i in 5:
			var a := i * TAU / 5.0
			fore.append(Vector3(0.264 * cos(a), 0.13 + 0.041 * sin(2.0 * a), 0.21 * sin(a)))
			a += 0.44
			aft.append(Vector3(0.238 * cos(a) - 0.022, -0.133 + 0.046 * cos(a), 0.246 * sin(a)))
		for i in 5:
			var j := (i + 1) % 5
			var s := fmod(i * 0.382, 1.0)
			_plate([fore[i], fore[j], Vector3(0.052, 0.268, -0.042)], s)
			_plate([aft[j], aft[i], Vector3(-0.063, -0.242, 0.056)], 1.0 - s)
			if i % 2 == 0:
				_plate([aft[i], aft[j], fore[j]], s + 0.04)
				_plate([aft[i], fore[j], fore[i]], 0.65 - 0.4 * s)
			else:
				_plate([aft[i], aft[j], fore[j], fore[i]], s)

	func _plate(corners: Array, load_value: float) -> void:
		var centre := Vector3.ZERO
		for corner: Vector3 in corners:
			centre += corner
		centre /= float(corners.size())
		var lift := centre.normalized() * (0.024 + load_value * 0.021)
		var apex := _v(centre + 1.15 * lift, 0.0, 0.0, 0.0, load_value)
		var first := points.size()
		for i in corners.size():
			var corner: Vector3 = corners[i]
			_v(centre.lerp(corner, 0.77) + lift, 0.0, 0.77, 0.0, load_value)
			_v(corner, 0.0, 1.0, 0.0, load_value)
		for i in corners.size():
			var k := first + 2 * i
			var j := first + 2 * ((i + 1) % corners.size())
			indices.append_array(PackedInt32Array([apex, k, j]))
			_quad(k, k + 1, j + 1, j)

	func _wake() -> void:
		_sheet(0.34, 2.47, Vector2(0.19, 0.14), Vector2(0.53, -0.16), Vector2(0.14, -1.04), Vector2(0.22, -1.81), 0.33, 0.18, 0.49)
		_sheet(2.47, -1.45, Vector2(0.16, 0.12), Vector2(0.43, -0.3), Vector2(0.24, -0.64), Vector2(0.31, -1.33), 0.26, 0.66, 0.24)
		_sheet(4.7, 2.03, Vector2(0.22, 0.07), Vector2(0.42, -0.24), Vector2(0.11, -0.9), Vector2(0.36, -1.12), 0.23, 0.42, 0.37)

	func _blast() -> void:
		_clot(Vector2(0.02, -0.02), Vector3(0.16, 0.1, 0.15), 0.43, 4.0)
		_slivers(13, 1.0)

	func _slivers(count: int, reach: float) -> void:
		for i in count:
			var s := fmod(0.16 + i * 0.382, 1.0)
			var a := i * 2.37 + 0.51 * sin(i * 1.41)
			var r := reach * (0.63 + 0.34 * s)
			var size := 0.016 + 0.022 * (1.0 - s)
			_clot(Vector2(cos(a), sin(a)) * r, Vector3(size, 1.9 * size, size * 0.65), s, 3.0)

	func _clot(at: Vector2, size: Vector3, seed: float, kind: float) -> void:
		var slag := kind == 3.0
		var belts := 3 if slag else 8
		var sides := 4 if slag else 13
		var first := points.size()
		for row in belts + 1:
			var lat := PI * (float(row) / belts - 0.5)
			for col in sides:
				var a := TAU * col / sides + 0.17 * sin(lat * 2.5 + seed * 9.0)
				var n := Vector3(cos(lat) * cos(a), sin(lat), cos(lat) * sin(a))
				var fold := cos(3.0 * a + 1.8 * n.y + seed * 8.3) * cos(lat)
				var bump := 0.18 * fold + 0.12 * sin(n.dot(Vector3(4.0, -5.3, 2.1)) + seed * 6.0)
				var lobe := n * (1.0 + bump)
				lobe.x += 0.3 * n.y * n.y + 0.15 * n.z
				_v(lobe * size, at.x, at.y, kind, seed)
		for row in belts:
			for col in sides:
				var k := first + row * sides + col
				var j := first + row * sides + (col + 1) % sides
				_quad(k, j, j + sides, k + sides)

	func _sheet(yaw: float, roll: float, heel: Vector2, knuckle: Vector2, curl: Vector2, point: Vector2,
			width: float, load_value: float, lift := 0.0) -> void:
		const STEPS := 16
		const LANES := 4
		var first := points.size()
		for i in STEPS + 1:
			var t := float(i) / STEPS
			var a := yaw + t * roll + 0.16 * sin(5.4 * t + load_value * 3.0)
			var radial := Vector3(cos(a), 0.0, sin(a))
			var side := Vector3(-radial.z, 0.0, radial.x)
			var path := heel.bezier_interpolate(knuckle, curl, point, t)
			var mid := radial * path.x + Vector3.UP * path.y + Vector3.BACK * t * lift
			var w := width * (0.018 + pow(sin(PI * clampf(0.1 + 0.9 * t, 0.0, 1.0)), 0.76))
			for lane in LANES + 1:
				var v := float(lane) / LANES
				var crosswise := 2.0 * v - 1.0
				var fold := (1.0 - absf(crosswise - 0.17)) * w * 0.34
				_v(mid + side * w * crosswise * 0.5 + radial * fold, t, v, 1.0, load_value)
		for i in STEPS:
			for j in LANES:
				var k := first + i * (LANES + 1) + j
				_quad(k, k + 1, k + LANES + 2, k + LANES + 1)
