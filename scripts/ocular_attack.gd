extends Node3D
## Renderer-only ocular receipts. No collision, callbacks, targets or damage live here.
## Shared meshes/materials keep fifty newborns from manufacturing fifty VFX kits.

const IDS := ["gaze", "stare", "leap", "skewer", "bite", "death"]
const MAX_TRAILS := 64
static var _disc: QuadMesh
static var _shaft: CylinderMesh
static var _orb: SphereMesh
static var _ink: ShaderMaterial
var tail := false
var _revision := -1
var _rank := 0
var _left := 0.0
var _parts: Array[MeshInstance3D] = []
var _trail_draw: MultiMeshInstance3D

static func mirror(parent: Node3D, event: Dictionary, age_seconds: float = 0.0) -> Node3D:
	var effect = load("res://scripts/ocular_attack.gd").new()
	parent.add_child(effect)
	effect.apply_receipt(event, age_seconds)
	return effect

static func _resources() -> void:
	if _disc != null: return
	_disc = QuadMesh.new()
	_disc.size = Vector2.ONE * 2.0
	_shaft = CylinderMesh.new()
	_shaft.top_radius = 1.0
	_shaft.bottom_radius = 1.0
	_shaft.height = 1.0
	_shaft.radial_segments = 12
	_orb = SphereMesh.new()
	_orb.radius = 1.0
	_orb.height = 2.0
	_orb.radial_segments = 16
	_orb.rings = 8
	_ink = ShaderMaterial.new()
	_ink.shader = preload("res://scripts/vfx/ocular_ink.gdshader")

func _ready() -> void:
	_resources()
	for mesh in [_disc, _orb, _shaft, _shaft, _shaft]:
		_parts.append(_piece(mesh))

func _piece(mesh: Mesh) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	piece.mesh = mesh
	piece.material_override = _ink
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	piece.visible = false
	add_child(piece)
	return piece

func apply_receipt(event: Dictionary, age_seconds: float = 0.0) -> void:
	var cue := str(event.get("cue", ""))
	var rank := int({"begin": 1, "release": 2, "contact": 3, "end": 4, "cancel": 5}.get(cue, 0))
	var revision := int(event.get("revision", 0))
	if rank < _rank or (rank == 3 and revision <= _revision): return
	_rank = rank
	_revision = revision
	if rank >= 4:
		hide()
		queue_free()
		return
	_left = maxf(0.0, float(event.get("life", 0.4)) - age_seconds)
	if _left <= 0.0:
		hide()
		queue_free()
		return
	var action := str(event.get("spell", "")).trim_prefix("ocular_")
	var at: Vector3 = event.get("at", Vector3.ZERO)
	var target: Vector3 = event.get("target", at)
	var forward: Vector3 = event.get("forward", Vector3.FORWARD)
	var feet: Vector3 = event.get("feet", at)
	var size := float(event.get("size", 1.0))
	for part in _parts: part.hide()
	if _trail_draw != null: _trail_draw.hide()
	tail = cue == "contact"
	if cue == "begin":
		_surface(_parts[0], target if action == "leap" else feet, Vector3.UP,
			float(event.get("radius", 1.0)), 3.0 if action == "stare" else 0.0)
		_parts[0].set_instance_shader_parameter("heading", atan2(-forward.x, -forward.z))
		_ball(_parts[1], at, (0.18 if action == "bite" else 0.32) * size)
	elif action == "gaze":
		if bool(event.get("beam_active", true)):
			_line(_parts[2], at, target, 0.10, 1.0)
			_line(_parts[3], at, target, 0.22, 2.0)
			_ball(_parts[1], target, 0.28)
	elif action == "stare":
		_surface(_parts[0], feet, Vector3.UP, 8.0, 3.0)
		_parts[0].set_instance_shader_parameter("heading", atan2(-forward.x, -forward.z))
		_ball(_parts[1], at, 0.75)
	elif action == "skewer":
		var needles: PackedVector3Array = event.get("needles", PackedVector3Array())
		if needles.size() == 4:
			_line(_parts[2], needles[0], needles[1], 0.055, 1.0)
			_line(_parts[3], needles[2], needles[3], 0.055, 1.0)
	elif action == "leap":
		_surface(_parts[0], target, event.get("normal", Vector3.UP), float(event.get("radius", 2.2)), 0.0)
	elif action == "death":
		var style := 4.0 if event.get("sac", false) else 2.0
		_surface(_parts[0], feet, Vector3.UP, 2.0 * size, style)
		_ball(_parts[1], at, 1.1 * size)
		_parts[1].set_instance_shader_parameter("style", style)
	else:
		_ball(_parts[1], target, 0.3 * size)
	var trails: Array = event.get("trails", [])
	if not trails.is_empty():
		if _trail_draw == null:
			_trail_draw = MultiMeshInstance3D.new()
			_trail_draw.multimesh = MultiMesh.new()
			_trail_draw.multimesh.transform_format = MultiMesh.TRANSFORM_3D
			_trail_draw.multimesh.mesh = _disc
			_trail_draw.multimesh.instance_count = MAX_TRAILS
			_trail_draw.material_override = _ink
			_trail_draw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(_trail_draw)
			_trail_draw.set_instance_shader_parameter("style", 2.0)
		var inverse := _trail_draw.global_transform.affine_inverse()
		var count := 0
		for row: Dictionary in trails:
			if float(row.get("left", 0.0)) <= age_seconds: continue
			if count >= MAX_TRAILS: break
			_trail_draw.multimesh.set_instance_transform(count, inverse * _surface_frame(row.at, row.normal, 0.66))
			count += 1
		_trail_draw.multimesh.visible_instance_count = count
		_trail_draw.visible = count > 0

func _surface_frame(at: Vector3, normal: Vector3, radius: float) -> Transform3D:
	var up := normal.normalized()
	var tangent := up.cross(Vector3.FORWARD)
	if tangent.length_squared() < 0.01: tangent = up.cross(Vector3.RIGHT)
	tangent = tangent.normalized()
	return Transform3D(Basis(tangent, up.cross(tangent), up).scaled(Vector3.ONE * radius), at + up * 0.025)

func _surface(piece: MeshInstance3D, at: Vector3, normal: Vector3, radius: float, style: float) -> void:
	piece.global_transform = _surface_frame(at, normal, radius)
	piece.set_instance_shader_parameter("style", style)
	piece.show()

func _ball(piece: MeshInstance3D, at: Vector3, radius: float) -> void:
	piece.global_transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * radius), at)
	piece.set_instance_shader_parameter("style", 1.0)
	piece.show()

func _line(piece: MeshInstance3D, from: Vector3, to: Vector3, radius: float, style: float) -> void:
	var line := to - from
	if line.length_squared() < 0.0001: return
	var up := line.normalized()
	var right := up.cross(Vector3.FORWARD)
	if right.length_squared() < 0.01: right = up.cross(Vector3.RIGHT)
	right = right.normalized()
	piece.global_transform = Transform3D(Basis(right, up, right.cross(up)).scaled_local(Vector3(radius, line.length(), radius)), (from + to) * 0.5)
	piece.set_instance_shader_parameter("style", style)
	piece.show()

func _process(delta: float) -> void:
	_left -= delta
	if _left <= 0.0: queue_free()
