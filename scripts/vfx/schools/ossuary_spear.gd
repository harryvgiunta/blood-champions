extends RefCounted
## Five overlapping ivory leaves. Local +Y is the point in flight and the
## solved surface normal on contact; nothing here owns a hit or a trajectory.
const Atelier = preload("res://scripts/vfx/atelier.gd")
const Lacuna = preload("res://scripts/vfx/schools/ossuary_spear.gdshader")

enum Beat { FLIGHT, GATHER, RELEASE, CONTACT, BURST }
# Vertex pigments: shell, recessed binding, polished barb, fissure and chalk.
const IVORY := Color(1, 0, 0)
const COLLAR := Color(1, 1, 0)
const EDGE := Color(1, 0, 1)
const SPLIT := Color(0, 1, 0)
const POWDER := Color(0, 0, 0)
const TIP_Y := 2.12
# Start / length / half width / keel height. The narrow tongue of each
# section extends under the next socket; the fifth IS the point, not a cap.
const LEAVES := [Vector4(0.0, 0.49, 0.116, 0.083), Vector4(0.32, 0.55, 0.156, 0.110),
	Vector4(0.69, 0.54, 0.185, 0.121), Vector4(1.05, 0.50, 0.172, 0.106),
	Vector4(1.38, TIP_Y - 1.38, 0.165, 0.104)]


static func dress(node: MeshInstance3D, stage: StringName) -> Array[ShaderMaterial]:
	var driven: Array[ShaderMaterial] = []
	var beat: Beat
	match stage:
		&"gather", &"flight":
			beat = Beat.GATHER if stage == &"gather" else Beat.FLIGHT
			node.mesh = Atelier.mesh(&"ossuary_spear/column", _column)
		&"release":
			beat = Beat.RELEASE
			node.mesh = Atelier.mesh(&"ossuary_spear/socket", _socket)
		&"contact":
			beat = Beat.CONTACT
			node.mesh = Atelier.mesh(&"ossuary_spear/collar", _flick)
		&"burst":
			beat = Beat.BURST
			node.mesh = Atelier.mesh(&"ossuary_spear/fracture", _crush)
		_:
			return driven
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Shader offsets include the change of pivot from socket to impact probe.
	node.custom_aabb = AABB(Vector3(-0.68, -2.24, -0.68), Vector3(1.36, 4.47, 1.36))
	var mat := ShaderMaterial.new()
	mat.shader = Lacuna
	mat.set_shader_parameter("beat", int(beat))
	mat.set_shader_parameter(&"tip_y", TIP_Y)
	node.material_override = mat
	if beat == Beat.FLIGHT:
		# Driver intentionally sleeps on missiles. Wind the spring down once,
		# bound to this projectile's life, not a shared repeating TIME cycle.
		if node.is_inside_tree():
			_settle(node, mat)
		else:
			node.tree_entered.connect(_settle.bind(node, mat), CONNECT_ONE_SHOT)
	else:
		driven.append(mat)
	return driven


static func _settle(node: MeshInstance3D, mat: ShaderMaterial) -> void:
	mat.set_shader_parameter(&"phase", 0.0)
	node.create_tween().tween_property(mat, "shader_parameter/phase", 1.0, 0.23)


static func _column(pen) -> void:
	for i in LEAVES.size():
		_leaf(pen, i)


# A shallow S and twisting arris keep the rear view from looking down a pipe.
static func _axis(y: float) -> Vector3:
	var u := clampf(y / TIP_Y, 0.0, 1.0)
	return Vector3(0.095 * sin(TAU * u) * (1.0 - u), y, 0.074 * sin(PI * u))


static func _yaw(i: int) -> float:
	return -0.42 + 0.30 * i


static func _ticket(i: int) -> Vector2:
	return Vector2(LEAVES[i].x, fposmod(0.37 * i + 0.12, 1.0))


static func _leaf(pen, i: int) -> void:
	var leaf: Vector4 = LEAVES[i]
	var rings: Array[PackedVector3Array] = []
	# Offset ridge between two convex cheeks. The swept heel makes a scarf
	# joint across the shaft, never a row of circular end plates.
	const PROFILE := [Vector2(0.0, 0.56), Vector2(0.08, 0.87), Vector2(0.23, 1.0),
		Vector2(0.44, 0.95), Vector2(0.67, 0.81), Vector2(0.84, 0.62), Vector2(1.0, 0.44)]
	for p: Vector2 in PROFILE:
		var ring := PackedVector3Array()
		var radius := p.y
		if i == 4:
			radius *= 1.0 - pow(p.x, 1.5) * 0.987
		elif i == 0:
			radius *= lerpf(0.38, 1.0, smoothstep(0.0, 0.48, p.x))
		for j in 20:
			var a := TAU * j / 20.0
			var c := cos(a)
			var s := sin(a)
			var y := leaf.x + p.x * leaf.y - (0.082 * c + 0.038 * s) * (1.0 - p.x)
			var cheek := (1.0 - 0.45 * absf(c)) * (1.0 + 0.25 * s)
			var v := Vector3(leaf.z * (c + 0.15 * s * s), 0, leaf.w * s * cheek)
			ring.append(_axis(y) + (v * radius).rotated(Vector3.UP, _yaw(i) + 0.13 * p.x))
		rings.append(ring)
	pen.loft(rings, IVORY, _ticket(i))
	if i > 0:
		# Low binding on the tongue, slightly proud only in the socket's notch.
		var binding: Array[PackedVector3Array] = []
		for p: Vector2 in [Vector2(-0.054, 0.55), Vector2(-0.028, 0.71), Vector2(0.021, 0.73)]:
			var ring := PackedVector3Array()
			for j in 16:
				var a := TAU * j / 16.0
				var y := leaf.x + p.x - 0.082 * cos(a) - 0.038 * sin(a)
				var v := Vector3(leaf.z * cos(a), 0, leaf.w * sin(a))
				ring.append(_axis(y) + (v * p.y).rotated(Vector3.UP, _yaw(i)))
			binding.append(ring)
		pen.loft(binding, COLLAR, _ticket(i))
	_barb(pen, i)


static func _barb(pen, i: int) -> void:
	# Raked keel, grown out of the broad cheek. Start buried, run flush
	# along the edge, then peel away into a narrow backwards hook.
	var leaf: Vector4 = LEAVES[i]
	var hand := -1.0 if i % 2 == 0 else 1.0
	var rings: Array[PackedVector3Array] = []
	for row: Vector4 in [Vector4(0.68, 0.31, 0.37, 0.29), Vector4(0.43, 0.69, 0.54, 0.51),
		Vector4(0.19, 0.96, 0.53, 0.47), Vector4(0.04, 1.21, 0.37, 0.35),
		Vector4(-0.09, 1.43, 0.20, 0.18), Vector4(-0.21, 1.51, 0.012, 0.016)]:
		var ring := PackedVector3Array()
		var y := leaf.x + leaf.y * row.x
		for j in 10:
			var a := TAU * j / 10.0
			var v := Vector3(leaf.z * hand * (row.y + row.z * cos(a)),
				0.045 * row.z * cos(a), leaf.w * (0.33 + row.w * sin(a) + 0.32 * row.y))
			ring.append(_axis(y) + v.rotated(Vector3.UP, _yaw(i)))
		rings.append(ring)
	pen.loft(rings, EDGE, _ticket(i))


static func _socket(pen) -> void:
	_leaf(pen, 0)


static func _flick(pen) -> void:
	_barb(pen, 2)


static func _crush(pen) -> void:
	# Reuse the actual forward three leaves, in register on the first frame.
	for i in range(2, 5):
		_leaf(pen, i)
	# Narrow, forked cuts along local XZ; no disc implying a blast radius.
	for i in 3:
		var dir := Vector3(cos(i * 2.33), 0, sin(i * 2.33))
		var side := Vector3.UP.cross(dir)
		var heel := Vector3.UP * (0.013 + 0.003 * i)
		var fork := heel + dir * 0.20 + side * 0.036
		var end := heel + dir * (0.56 - i * 0.085) + side * 0.063
		pen.tube(PackedVector3Array([heel, fork, heel + dir * 0.32, end]),
			PackedFloat32Array([0.029, 0.021, 0.013, 0.002]), 4, SPLIT)
		pen.tube(PackedVector3Array([fork, fork + dir * 0.08 + side * 0.12]),
			PackedFloat32Array([0.013, 0.002]), 4, SPLIT)
	# Angular dust from those cuts, one bounded surface and no emitter.
	for i in 13:
		var angle := TAU * fposmod(i * 0.382, 1.0)
		var dir := Vector3(cos(angle), 0, sin(angle))
		var side := Vector3.UP.cross(dir)
		var size := 0.012 + 0.020 * fposmod(i * 0.73, 1.0)
		var a := dir * size * 1.7
		var b := -dir * size + side * size
		var c := -dir * size - side * size * 0.5
		var d := Vector3.UP * size
		var ticket := Vector2(fposmod(0.14 + i * 0.283, 1.0), angle / TAU)
		pen.tri(a, b, d, POWDER, ticket)
		pen.tri(b, c, d, POWDER, ticket)
		pen.tri(c, a, d, POWDER, ticket)
