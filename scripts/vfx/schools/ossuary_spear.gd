extends RefCounted
## Each vertebra has a load-bearing centrum and a vaulted neural arch. The
## flight mesh is tip-anchored; the socket never stands in for a projectile.
const Atelier = preload("res://scripts/vfx/atelier.gd")
const Lacuna = preload("res://scripts/vfx/schools/ossuary_spear.gdshader")

enum Beat { FLIGHT, GATHER, RELEASE, CONTACT, BURST }
# Pigment, not baked light: cortex / soft disc / exposed cut, respectively.
const IVORY := Color(0.86, 0, 0)
const DISC := Color(0.20, 1, 0)
const BLADE := Color(1, 0, 0.76)
const TIP_Y := 1.64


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
	node.custom_aabb = AABB(Vector3(-0.75, -2.0, -0.75), Vector3(1.5, 3.85, 1.5))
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
	# Wider basin at the socket; the two haunches fade into shorter ribs
	# toward the blade. Adjacent arches roof the following disc.
	var seats := PackedFloat32Array([0.105, 0.395, 0.631, 0.834, 1.008])
	var weights := PackedFloat32Array([1.29, 1.05, 0.93, 0.80, 0.66])
	for i in seats.size():
		var y := seats[i]
		var w := weights[i]
		var yaw := 0.29 + 0.19 * i
		var ticket := Vector2(y, fposmod(0.11 + 0.196 * i, 1.0))
		_centrum(pen, y, w, yaw, ticket, false)
		_arch(pen, y, w, yaw, ticket)
		_centrum(pen, y, w, yaw, ticket, true)
	_head(pen)


static func _oval(at: Vector3, wide: Vector3, thick: Vector3, sides: int = 12) -> PackedVector3Array:
	var ring := PackedVector3Array()
	for k in sides:
		var t := TAU * k / sides
		ring.append(at + wide * cos(t) + thick * sin(t))
	return ring


static func _centrum(pen, y: float, w: float, yaw: float, ticket: Vector2, disc: bool) -> void:
	# Saddle-shaped articular surfaces, waisted ventral body. The soft disc
	# rolls out over the inferior lip, not over the open lumen of the arch.
	var profile := PackedVector2Array([Vector2(-0.135, 0.63), Vector2(-0.121, 0.94),
		Vector2(-0.081, 1.02), Vector2(-0.002, 0.78), Vector2(0.075, 0.93),
		Vector2(0.108, 0.96), Vector2(0.124, 0.70)])
	if disc:
		profile = PackedVector2Array([Vector2(0.086, 0.71), Vector2(0.106, 0.92),
			Vector2(0.143, 0.90), Vector2(0.171, 0.68)])
	var rings: Array[PackedVector3Array] = []
	for p in profile:
		var ring := PackedVector3Array()
		for k in 16:
			var t := TAU * k / 16.0
			var c := cos(t)
			var s := sin(t)
			var v := Vector3(0.148 * c * (1.0 - 0.20 * s) * p.y,
				p.x + 0.022 * cos(2.0 * t) - 0.016 * c,
				-0.066 + (0.103 * s + 0.030 * c * c) * p.y)
			ring.append(Vector3.UP * y + (v * w).rotated(Vector3.UP, yaw))
		rings.append(ring)
	pen.loft(rings, DISC if disc else IVORY, ticket)


static func _arch(pen, y: float, w: float, yaw: float, ticket: Vector2) -> void:
	# A single bowed bridge from one side of the centrum to the other.
	# Thick feet and an overhanging dorsal crest leave an actual window
	# between them. Longitudinal tilt exposes the window from the shoulder.
	var rings: Array[PackedVector3Array] = []
	for k in 13:
		var t := -0.18 + (PI + 0.36) * k / 12.0
		var s := sin(t)
		var c := cos(t)
		var flank := 1.0 - absf(s)
		var crest := pow(maxf(0.0, s), 8)
		var radial := Vector3(c, 0, s)
		var at := Vector3(0.147 * c + 0.052 * sin(2.0 * t),
			0.035 - 0.13 * s + 0.044 * c, -0.031 + 0.215 * s)
		var plate := radial * (0.032 + 0.039 * flank + 0.031 * crest)
		var lip := Vector3.UP * (0.061 + 0.041 * flank + 0.053 * crest) - radial * 0.026
		var ring := _oval(at, plate, lip)
		for j in ring.size():
			ring[j] = Vector3.UP * y + (ring[j] * w).rotated(Vector3.UP, yaw)
		rings.append(ring)
	pen.loft(rings, IVORY, ticket)


static func _head(pen) -> void:
	# Two hollow-ground faces per cheek. Grooves actually interrupt the
	# changing normal; the heavier arris sits off-centre on the long edge.
	const SECTION := [Vector2(-1.0, 0), Vector2(-0.91, 0.27), Vector2(-0.65, 0.50),
		Vector2(-0.36, 0.32), Vector2(-0.21, 0.38), Vector2(0.10, 1.0),
		Vector2(0.20, 0.95), Vector2(0.45, 0.38), Vector2(0.67, 0.31),
		Vector2(0.95, 0.26), Vector2(1.0, 0), Vector2(0.92, -0.24),
		Vector2(0.50, -0.35), Vector2(0.12, -0.89), Vector2(-0.10, -0.97),
		Vector2(-0.51, -0.34), Vector2(-0.85, -0.38)]
	var rings: Array[PackedVector3Array] = []
	# Station, left & right radii, keel height. Stagger the broad shoulders.
	for row: Vector4 in [Vector4(0.94, 0.064, 0.093, 0.073), Vector4(1.04, 0.135, 0.17, 0.092),
		Vector4(1.105, 0.231, 0.153, 0.104), Vector4(1.18, 0.226, 0.206, 0.101),
		Vector4(1.27, 0.168, 0.185, 0.091), Vector4(1.44, 0.093, 0.103, 0.063),
		Vector4(1.56, 0.036, 0.048, 0.030), Vector4(TIP_Y, 0.002, 0.002, 0.002)]:
		var ring := PackedVector3Array()
		for p: Vector2 in SECTION:
			var width := row.y if p.x < 0.0 else row.z
			var v := Vector3(width * p.x, row.x, row.w * p.y)
			ring.append(v.rotated(Vector3.UP, 0.54 + (row.x - 0.94) * 0.58))
		rings.append(ring)
	pen.loft(rings, BLADE, Vector2(1.16, 0.91))


static func _socket(pen) -> void:
	# A hollow proximal vertebra remains for the first recoil beat; not a
	# second flying point. Its arch flexes back while the saddle retracts.
	_centrum(pen, 0.09, 1.15, 0.29, Vector2(0.09, 0.12), false)
	_arch(pen, 0.12, 1.15, 0.29, Vector2(0.12, 0.63))


static func _lip(pen, angle: float, sweep: float, size_factor: float, ticket: Vector2, ink: Color) -> void:
	# A crescent cut from an endplate, with a worn bevel and unequal ends.
	var rings: Array[PackedVector3Array] = []
	for i in 8:
		var u := i / 7.0
		var a := angle + sweep * u
		var radial := Vector3(cos(a), 0, sin(a))
		var belly := 0.24 + 0.76 * sin(PI * pow(u, 0.80))
		var at := radial * 0.091 + Vector3.UP * (0.062 + 0.037 * u)
		rings.append(_oval(at * size_factor, radial * (0.037 * belly * size_factor),
			(Vector3.UP * 0.046 + radial * 0.015) * belly * size_factor, 8))
	pen.loft(rings, ink, ticket)


static func _flick(pen) -> void:
	_lip(pen, -0.4, 3.96, 1.0, Vector2(0.70, 0.19), DISC)
	_lip(pen, 3.72, 1.83, 1.04, Vector2(0.36, 0.75), IVORY)


static func _crush(pen) -> void:
	# A buckled articular cup pushes back into the struck surface. Three
	# split lobes rebound outside the cup; none represents an area attack.
	_centrum(pen, 0.175, 1.10, -0.7, Vector2(0, 0), false)
	_arch(pen, 0.20, 1.05, -0.7, Vector2.ZERO)
	_lip(pen, -0.4, 2.59, 1.45, Vector2(0.91, 0.12), IVORY)
	_lip(pen, 2.7, 1.73, 1.12, Vector2(0.59, 0.56), BLADE)
	_lip(pen, 4.72, 1.37, 0.88, Vector2(0.4, 0.84), DISC)
