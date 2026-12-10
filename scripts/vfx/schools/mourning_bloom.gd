extends RefCounted
## Grave Bloom (V2 release build): unfolding purple mourning lotus on impact.
const Atelier = preload("res://scripts/vfx/atelier.gd")
const HUSK_SHADER := preload("res://scripts/vfx/schools/mourning_bloom.gdshader")
const STAGES := [&"gather", &"release", &"flight", &"contact", &"burst"]
const PAGES := {
	&"burst": &"bloom/burst",
	&"contact": &"bloom/contact",
	&"release": &"bloom/release",
	&"flight": &"bloom/flight",
}
enum Part { FALL, STANDARD, HUSK, PENDANT, ROOT, ANTHER, EARTH }
static var _flight_skin: ShaderMaterial


static func dress(node: MeshInstance3D, stage: StringName) -> Array[ShaderMaterial]:
	var driven: Array[ShaderMaterial] = []
	var mode := STAGES.find(stage)
	if mode < 0:
		return driven
	var key := &"flight" if stage == &"gather" else stage
	node.mesh = Atelier.mesh(PAGES[key])
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.extra_cull_margin = 1.0
	var skin: ShaderMaterial
	if stage == &"flight" and _flight_skin != null:
		skin = _flight_skin
	else:
		skin = ShaderMaterial.new()
		skin.shader = HUSK_SHADER
		skin.set_shader_parameter("stage_id", mode)
		if stage == &"flight":
			_flight_skin = skin
		else:
			driven.append(skin)
	node.material_override = skin
	return driven


class Loom:
	var st := SurfaceTool.new()
	var count := 0

	func _init() -> void:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)

	func stitch(open: Vector3, shut: Vector3, t: float, v: float, variation: float, part: int) -> void:
		st.set_uv(Vector2(t, v))
		st.set_uv2(Vector2(variation, float(part)))
		st.set_custom(0, Color(shut.x, shut.y, shut.z, 1.0))
		st.add_vertex(open)
		count += 1

	func sew(start: int, rows: int, cols: int, reverse := false) -> void:
		for row in rows:
			for col in cols:
				var a := start + row * (cols + 1) + col
				var b := a + cols + 1
				var c := b + 1
				var d := a + 1
				st.add_index(a)
				st.add_index(d if reverse else b)
				st.add_index(c)
				st.add_index(a)
				st.add_index(c)
				st.add_index(b if reverse else d)


static func _build(stage: StringName) -> ArrayMesh:
	var loom := Loom.new()
	match stage:
		&"burst":
			_rootstock(loom, 1.0)
			for i in 6:
				_petal(loom, Part.FALL, i, i * TAU / 6.0 + 0.11 * sin(i * 2.7))
			for i in 4:
				_petal(loom, Part.STANDARD, i, 0.57 + i * TAU / 4.0 + 0.18 * sin(i * 3.8))
			_crown(loom)
		&"contact":
			_rootstock(loom, 0.44)
			for i in 3:
				_seed_leaf(loom, Part.HUSK, i, 3, true)
		&"release":
			for i in 5:
				_seed_leaf(loom, Part.PENDANT, i, 5, true)
		&"flight":
			for i in 6:
				_seed_leaf(loom, Part.HUSK, i, 6, false)
			for i in 5:
				_seed_leaf(loom, Part.PENDANT, i, 5, false)
	loom.st.generate_normals()
	return loom.st.commit()


static func _ray(a: float) -> Vector3:
	return Vector3(cos(a), 0.0, sin(a))


static func _petal(loom: Loom, part: int, i: int, bearing: float) -> void:
	var start := loom.count
	var inner := part == Part.STANDARD
	var k := fposmod(0.23 + 0.618 * i + 0.18 * float(inner), 1.0)
	var sweep := -0.37 + 0.16 * sin(i * 4.1) if inner else 0.42 - 0.22 * cos(i * 1.9)
	for row in 16:
		var t := row / 15.0
		var dir := _ray(bearing + sweep * t * t)
		var side := Vector3(-dir.z, 0.0, dir.x)
		var belly := pow(maxf(0.0, sin(PI * pow(t, 1.48))), 0.62)
		var width := (0.016 + belly * (0.205 if inner else 0.32)) * (0.91 + k * 0.16)
		for col in 11:
			var v := col / 10.0
			var s := 2.0 * v - 1.0
			var fleck := sin(t * 25.0 + s * 4.0 + k * TAU)
			var margin := s * s * belly
			var dist := 0.031 + t * (0.46 if inner else 0.86) * (0.9 + k * 0.12)
			dist += 0.034 * t * t * sin(v * TAU * 1.5 + k) - s * s * 0.033 * t
			var h := 0.13 + 0.23 * sin(t * PI * 0.95) + (0.29 + k * 0.11 if inner else -0.05 + k * 0.12) * t
			h += margin * (0.075 + 0.023 * fleck) + s * t * (0.065 * sin(i + 1.0))
			var open := dir * dist + side * s * width + Vector3.UP * h
			var angle := bearing + 0.28 * t + s * (0.16 + 0.48 * belly)
			var shut := _ray(angle) * (0.028 + 0.11 * sin(t * PI) + t * (0.007 if inner else 0.018))
			shut.y = 0.12 + t * (0.36 + k * 0.04) + 0.014 * margin
			loom.stitch(open, shut, t, v, k, part)
	loom.sew(start, 15, 10)


static func _seed_leaf(loom: Loom, part: int, i: int, n: int, shed: bool) -> void:
	var start := loom.count
	var shell := part == Part.HUSK
	var k := fposmod(i * 0.618 + (0.1 if shell else 0.47), 1.0)
	var bearing := TAU * i / n + (0.0 if shell else 0.43)
	for row in 12:
		var t := row / 11.0
		var belly := pow(maxf(0.0, sin(PI * t)), 0.75)
		for col in 9:
			var v := col / 8.0
			var s := 2.0 * v - 1.0
			var r: float
			var y: float
			var a: float
			if shell:
				a = bearing + t * 0.76 + s * (PI / n * 1.06)
				r = (0.011 + 0.169 * belly * (1.2 - 0.42 * t)) * (1.0 - 0.075 * s * s)
				y = -0.11 + t * 0.51 + 0.01 * belly * s
			else:
				a = bearing - t * (0.38 + k * 0.33) + s * (0.07 + 0.46 * belly)
				r = 0.114 + 0.088 * sin(t * PI * 0.92) + 0.046 * t * k - 0.022 * s * s * belly
				y = 0.06 - t * (0.39 + 0.21 * k) + 0.044 * s * belly
			var shut := _ray(a) * r + Vector3.UP * y
			var open := shut
			if shed:
				open += _ray(a - 0.28 * t) * (0.07 + t * (0.27 + 0.13 * k))
				open.y = y * 0.42 + 0.11 * belly
			loom.stitch(open, shut, t, v, k, part)
	loom.sew(start, 11, 8, shell)


static func _limb(loom: Loom, path: PackedVector3Array, radii: PackedFloat32Array, k: float, part: int, sides: int) -> void:
	var start := loom.count
	for row in path.size():
		var t := float(row) / (path.size() - 1)
		var tangent := (path[mini(row + 1, path.size() - 1)] - path[maxi(0, row - 1)]).normalized()
		var pole := Vector3.FORWARD if absf(tangent.y) > 0.89 else Vector3.UP
		var across := tangent.cross(pole).normalized()
		var vertical := tangent.cross(across)
		for col in sides + 1:
			var v := float(col) / sides
			var a := TAU * v + 0.3 * t
			var roll := across * cos(a) + vertical * sin(a) * (0.83 if part == Part.ROOT else 1.0)
			var pos := path[row] + roll * radii[row] * (1.0 + 0.08 * sin(3.0 * a + 5.0 * t + k))
			loom.stitch(pos, pos, t, v, k, part)
	loom.sew(start, path.size() - 1, sides)


static func _rootstock(loom: Loom, size: float) -> void:
	for i in 5:
		var k := fposmod(0.12 + i * 0.618, 1.0)
		var bearing := 0.43 + i * TAU / 5.0 + 0.21 * sin(1.4 + i * 4.1)
		var path := PackedVector3Array()
		var radii := PackedFloat32Array()
		for j in 13:
			var t := j / 12.0
			var a := bearing + 0.41 * sin(t * TAU - 0.4) * (0.56 + k)
			var p := _ray(a) * (0.025 + t * (0.68 + k * 0.25))
			p.y = 0.13 * (1.0 - t) + 0.21 * sin(t * PI * 1.33) - 0.105 * sin(t * TAU)
			path.append(p * size)
			radii.append((0.004 + (1.0 - t) * (0.105 + 0.038 * sin(t * PI * 2.2))) * size)
		_limb(loom, path, radii, k, Part.ROOT, 8)
		var crook := path[6]
		var fork_dir := _ray(bearing + 0.79)
		var end := crook + size * (fork_dir * 0.28 + Vector3.DOWN * 0.28)
		_limb(loom, PackedVector3Array([crook, crook + fork_dir * 0.11 * size, end + Vector3.UP * 0.12 * size, end]),
			PackedFloat32Array([0.051 * size, 0.043 * size, 0.018 * size, 0.002 * size]), k, Part.ROOT, 7)
		var chip := path[8] + Vector3.UP * 0.04 * size
		_limb(loom, PackedVector3Array([chip - fork_dir * 0.064 * size, chip, chip + fork_dir * 0.072 * size]),
			PackedFloat32Array([0.002 * size, (0.038 + k * 0.021) * size, 0.003 * size]), k, Part.EARTH, 5)


static func _crown(loom: Loom) -> void:
	for i in 9:
		var k := fposmod(i * 0.618 + 0.07, 1.0)
		var d := _ray(i * 2.4)
		var base := Vector3.UP * 0.12 + d * 0.024
		var lip := Vector3.UP * (0.25 + 0.091 * k) + d * (0.026 + 0.083 * k)
		_limb(loom, PackedVector3Array([base, base.lerp(lip, 0.46), lip, lip + Vector3.UP * 0.03, lip + Vector3.UP * 0.055]),
			PackedFloat32Array([0.016, 0.012, 0.029, 0.022, 0.002]), k, Part.ANTHER, 7)
