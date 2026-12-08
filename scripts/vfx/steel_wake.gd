extends MeshInstance3D
## One mutable strip per fitted hand. Pose substeps write the ring; the render
## clock uploads it once, even when several contact substeps fell in this frame.
const PROGRAM = preload("res://scripts/vfx/steel_wake.gdshader")
const ROWS := 24
const MAX_DRAWS := 24
const DRAW_RANGE := 80.0
const AIR := Color("90adb6")
const STEEL := Color("e2f1f3")
const GOLD := Color("ffd99a")
const BRONZE := Color("c67e46")
static var _submitted := 0

var sample_count := 0
var action := ""
var beat := -1
var _last := -1
var _clock := -1.0
var _pose_tick := -1
var _piece: Node3D
var _root_at := Vector3.ZERO
var _facing := Vector3.FORWARD
var _inner := Vector3.ZERO
var _tip := Vector3.ZERO
var _inner_rows := PackedVector3Array()
var _tip_rows := PackedVector3Array()
var _times := PackedFloat32Array()
var _vertices := PackedVector3Array()
var _paint: ShaderMaterial
var _stream: ArrayMesh
var _life := 0.16
var _gain := 0.68
var _silent := 0.0
var _fresh := false
var _heat := 0.0
var _wash := AIR
var _tint := Color.TRANSPARENT
var _tint_until := 0
var _drawing := false

static func wake_mesh() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var uv := PackedVector2Array()
	for row in ROWS:
		var u := float(row) / (ROWS - 1)
		for lane in 2:
			vertices.append(Vector3(u * 1.6 - 0.8, (lane - 0.5) * 0.24, 0.0))
			uv.append(Vector2(lane, u))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uv
	var stream := ArrayMesh.new()
	stream.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLE_STRIP, arrays, [], {}, Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE)
	return stream

static func wake_material() -> ShaderMaterial:
	var paint := ShaderMaterial.new()
	paint.shader = PROGRAM
	return paint

func _ready() -> void:
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	global_transform = Transform3D.IDENTITY
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3.ONE * -5, Vector3.ONE * 10)
	process_priority = 2
	_vertices.resize(ROWS * 2)
	_times.resize(ROWS)
	_tip_rows.resize(ROWS)
	_inner_rows.resize(ROWS)
	_stream = wake_mesh()
	_paint = wake_material()
	mesh = _stream
	material_override = _paint
	stop()

func _exit_tree() -> void:
	stop()

func stop() -> void:
	if _drawing:
		_submitted -= 1
		_drawing = false
	hide()
	set_process(false)
	sample_count = 0
	_last = -1
	_clock = -1.0
	_fresh = false
	_heat = 0.0
	beat = -1
	_piece = null

func accent() -> void:
	if _piece != null and beat >= 0: _heat = 0.09

func tint(color: Color, seconds: float) -> void:
	_tint = color
	_tint_until = Time.get_ticks_msec() + roundi(seconds * 1000.0)
	_paint.set_shader_parameter(&"wash", _wash.lerp(color, 0.45))

func _style(skill: String, wood: bool, heavy: bool) -> void:
	var body := AIR if not wood else Color("967e69")
	var edge := STEEL if not wood else Color("dbc8ab")
	var powered := not skill.is_empty()
	if powered:
		body = BRONZE
		edge = GOLD
		match skill:
			"meridian_fall":
				body = Color("439895")
				edge = Color("ffe0aa")
			"silk_reprise", "double_slash", "crosscut", "quick_cut":
				body = Color("538fa7")
				edge = Color("f6eeda")
			"moth_stitch", "backstab", "quick_stab", "needle_rush", "knife_work":
				body = Color("937ba8")
				edge = Color("fcddbd")
			"reedwake", "lunge_thrust", "spin_slash", "three_strike":
				body = Color("4d9c99")
				edge = Color("c4f8e4")
			"butchers_cut", "gut_hook":
				body = Color("ae5350")
				edge = Color("ffe0b2")
			"cairn_choir":
				body = Color("897d93")
				edge = Color("ffdaa2")
	_wash = body
	_paint.set_shader_parameter(&"wash", body.lerp(_tint, 0.45) if _tint_until > Time.get_ticks_msec() else body)
	_paint.set_shader_parameter(&"edge", edge)
	_paint.set_shader_parameter(&"charge", float(powered))
	_life = (0.215 if heavy else 0.16) if powered else (0.19 if heavy else 0.115)
	_gain = 0.95 if powered else (0.68 if heavy else 0.57)

func _append(inner: Vector3, tip: Vector3, time: float) -> void:
	_last = (_last + 1) % ROWS
	_inner_rows[_last] = inner
	_tip_rows[_last] = tip
	_times[_last] = time
	sample_count = mini(sample_count + 1, ROWS)

func sample(piece: Node3D, key: String, cut: int, time: float, inner: Vector3, tip: Vector3,
		root_at: Vector3, skill: String, wood: bool, heavy: bool) -> void:
	if not tip.is_finite() or not inner.is_finite() or not root_at.is_finite():
		stop()
		return
	var tick := Engine.get_physics_frames()
	var stale := tick - _pose_tick > 6
	_pose_tick = tick
	var dt := time - _clock
	var travel := root_at - _root_at
	var facing := (get_parent() as Node3D).global_basis.z.normalized()
	var moved := maxf((tip - _tip - travel).length(), (inner - _inner - travel).length())
	# A second writer (aim or a duplicate receipt) at this exact key is not an
	# extra sample. If it moved the sockets appreciably it was a correction.
	if not stale and key == action and cut == beat and piece == _piece and absf(dt) < 0.00001 \
			and moved < 0.065 and travel.length() < 0.12 and facing.dot(_facing) > 0.97:
		return
	var broken := stale or key != action or cut != beat or piece != _piece or dt <= 0.0 or dt > 0.09 \
		or travel.length() > minf(0.65, 0.10 + 14.0 * dt) or moved > 1.6 or facing.dot(_facing) < 0.85
	if broken:
		stop()
		_style(skill, wood, heavy)
	elif moved > 0.65 * dt:
		# Only the movement of the piece relative to the wielder can open a
		# wake. An already-extended blade riding a moving capsule cannot.
		if sample_count == 0 or _times[_last] < _clock - 0.0001:
			_last = -1
			sample_count = 0
			_append(_inner, _tip, _clock)
		_append(inner, tip, time)
		_silent = 0.0
		_fresh = true
		set_process(true)
	_clock = time
	_root_at = root_at
	_facing = facing
	_inner = inner
	_tip = tip
	_piece = piece
	action = key
	beat = cut

func _process(delta: float) -> void:
	var rig := get_parent() as Node3D
	if not is_instance_valid(_piece) or not _piece.is_visible_in_tree() or not rig.is_visible_in_tree() \
		or rig.global_position.distance_squared_to(_root_at) > 0.7 * 0.7:
		stop()
		return
	if not _fresh: _silent += delta
	_fresh = false
	if _silent >= _life or sample_count < 2:
		stop()
		return
	var eye := get_viewport().get_camera_3d()
	if eye == null or eye.global_position.distance_squared_to(_tip) > DRAW_RANGE * DRAW_RANGE \
		or (not _drawing and _submitted >= MAX_DRAWS):
		stop()
		return
	if not _drawing:
		_submitted += 1
		_drawing = true
	var head := _times[_last]
	var oldest := posmod(_last + 1 - sample_count, ROWS)
	var start := maxf(_times[oldest], head + _silent - _life)
	var a := oldest
	var b := (a + 1) % ROWS
	global_position = _tip_rows[_last]
	for row in ROWS:
		var u := float(row) / (ROWS - 1)
		var at := lerpf(start, head, u)
		while b != _last and at > _times[b]:
			a = b
			b = (b + 1) % ROWS
		var t := clampf((at - _times[a]) / maxf(0.000001, _times[b] - _times[a]), 0.0, 1.0)
		var tip := _tip_rows[a].lerp(_tip_rows[b], t) - global_position
		var inner := _inner_rows[a].lerp(_inner_rows[b], t) - global_position
		_vertices[row * 2] = tip.lerp(inner, lerpf(0.05, 1.0, smoothstep(0.0, 0.85, u)))
		_vertices[row * 2 + 1] = tip
	_stream.surface_update_vertex_region(0, 0, _vertices.to_byte_array())
	_paint.set_shader_parameter(&"strength", _gain * (1.0 - smoothstep(0.0, _life, _silent)))
	_paint.set_shader_parameter(&"contact", _heat / 0.09)
	_heat = maxf(0.0, _heat - delta)
	if _tint_until != 0 and Time.get_ticks_msec() >= _tint_until:
		_tint_until = 0
		_paint.set_shader_parameter(&"wash", _wash)
	show()
