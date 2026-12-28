extends Node3D

const Geo = preload("res://scripts/geo.gd")
const Art = preload("res://scripts/weapon_art.gd")
const MODELS := ["bow_short", "bow_recurve", "bow_long", "xbow_heavy", "xbow_auto", "bow_twig"]
# Human-scale draw fitted to the imported ranger's arm span, shared by all bow shapes.
const BRACE_DISTANCE: float = 0.18
const DRAW_DISTANCE: float = 0.62
const ARROW_SHAFT: float = 0.91
const ARROW_LENGTH: float = 0.98

var bow_kind: int = 1
var bow_length: float = 1.4
var normalized_draw: float = 0.0
var grip: Node3D
var nock: Node3D
var arrow_tip: Node3D
var nocked_arrow: Node3D
var _limbs: MultiMesh
var _limb_buffer := PackedFloat32Array()
var _radial_scales := PackedFloat32Array()
var _strings: Array[MeshInstance3D] = []
var _tip_caps: Array[MeshInstance3D] = []
var _points: PackedVector3Array = PackedVector3Array()
var _ready_built: bool = false
var _has_pose := false
var _rest_lengths := PackedFloat32Array()
var _rest_angles := PackedFloat32Array()
var _string_half_length := 0.0
## `"bow"` or `"crossbow"`. The rig sets this from `Archer.BOW_DATA` before the
## piece enters the tree, and it decides which piece is built at all: a drawn bow
## on a leather grip, or a stocked, winched crossbow with a bolt on a rail.
var style := "bow"
const SEGMENTS: int = 14
## The stock frame: -Z along the rail, +Y up. The support palm sits against
## the wrapped bed, not on the bolt. Both crossbows share this furniture.
const CB_BUTT_Z: float = 0.433
const CB_TRIGGER := Vector3(0.0, -0.070, 0.171)
const CB_FOREND := Vector3(-0.026, -0.071, -0.005)
const CB_TRIGGER_FACE := Vector3(0.0055, -0.088, 0.150)
const CB_BUTT := Vector3(0.0, -0.062, CB_BUTT_Z)
const WRAP_RADIUS := 0.034
const CB_NUT_Z: float = 0.02
const CB_PROD_Z: float = -0.315
const CB_BOLT_LENGTH: float = 0.62
const CB_SEGMENTS: int = 12
## The prod is a chain of rigid segments, the way a bow's limbs are: each joint
## takes a rest bend that grows toward the tip and turns back for the recurve, and
## loading the piece takes some of it back. Nothing is scaled, so the wood cannot
## stretch as it is wound.
const CB_PROD_BEND: float = 0.96
const CB_PROD_RECURVE: float = 0.86
const CB_PROD_LOAD: float = 1.64
## The winch the string winds onto: the heavy's twin drums or the repeater's side
## crank. It is its own node so a rotation about its local X turns it where it
## stands, and `set_draw` drives it off the string's own travel.
var _mechanism: Node3D

func _ready() -> void:
	_build()
	set_draw(normalized_draw)


## The socket fittings and both tip caps are rigid. Only the laminations,
## strings, ammunition and axle have separate motion frames.
func _build() -> void:
	grip = Node3D.new()
	grip.name = "Grip"
	add_child(grip)
	nock = Node3D.new()
	nock.name = "Nock"
	add_child(nock)
	var id: String = MODELS[bow_kind]
	if style == "crossbow":
		grip.position = CB_FOREND
		var body := Node3D.new()
		body.name = "Furniture"
		add_child(body)
		Art.mount(body,id)
		_mechanism = Node3D.new()
		_mechanism.name = "Winch"
		_mechanism.position = Vector3(0.046,0.006,0.090) if bow_kind == 4 else Vector3(0,-0.010,0.245)
		add_child(_mechanism)
		Art.mount(_mechanism,id+"_winch")
		_build_limbs(CB_SEGMENTS,0.93,id)
		nocked_arrow = create_bolt_visual()
	else:
		Art.mount(grip,id)
		_measure_bow()
		_build_limbs(SEGMENTS,0.945,id)
		nocked_arrow = create_arrow_visual()
	for side in 2:
		_strings.append(Geo.mesh_node(self,Art.model("string"),null))
		_tip_caps.append(Geo.mesh_node(self,Art.model(id+"_tip"),null))
	nocked_arrow.name = "NockedArrow"
	add_child(nocked_arrow)
	arrow_tip = nocked_arrow.get_node("ArrowTip") as Node3D
	_ready_built = true


func _measure_bow() -> void:
	_points.resize((SEGMENTS+1)*2)
	_rest_lengths.resize(SEGMENTS)
	_rest_angles.resize(SEGMENTS)
	var previous := Vector2.ZERO
	for index in SEGMENTS:
		var point := _rest_point(float(index + 1) / SEGMENTS)
		var segment := point - previous
		_rest_lengths[index] = segment.length()
		_rest_angles[index] = atan2(segment.y, segment.x)
		previous = point
	_string_half_length = previous.distance_to(Vector2(0, BRACE_DISTANCE))


static func _ammunition(id: String, length: float) -> Node3D:
	var visual := Node3D.new()
	Art.mount(visual,id)
	var tip := Node3D.new()
	tip.name = "ArrowTip"
	tip.position = Vector3.FORWARD * length
	visual.add_child(tip)
	return visual


static func create_bolt_visual() -> Node3D:
	return _ammunition("bolt",CB_BOLT_LENGTH)


static func create_arrow_visual() -> Node3D:
	return _ammunition("arrow",ARROW_LENGTH)


func _build_limbs(count: int, taper: float, id: String) -> void:
	_limbs = MultiMesh.new()
	_limbs.transform_format = MultiMesh.TRANSFORM_3D
	_limbs.mesh = Art.model(id+"_limb")
	_limbs.instance_count = count * 2
	_limb_buffer.resize(_limbs.instance_count * 12)
	_radial_scales.resize(_limbs.instance_count)
	for i in _limbs.instance_count:
		_radial_scales[i] = pow(taper,i % count)
	var batch := MultiMeshInstance3D.new()
	batch.name = "Limbs"
	batch.multimesh = _limbs
	add_child(batch)


## The section is flattened in its bending plane. Keep the same reference
## axis throughout the curve so the strip of contrasting grain never flips.
func _place_limb(index: int, a: Vector3, b: Vector3) -> void:
	var span := b - a
	var up := span.normalized()
	var side := Vector3.UP if style == "crossbow" else Vector3.RIGHT
	var right := side.cross(up).normalized()
	var back := right.cross(up)
	var count := CB_SEGMENTS if style == "crossbow" else SEGMENTS
	if index % count == count-1:
		_tip_caps[0 if index < count else 1].basis = Basis(-back,up,right)
	back *= _radial_scales[index]
	right *= _radial_scales[index]
	var midpoint := (a + b) * 0.5
	var offset := index * 12
	_limb_buffer[offset] = right.x
	_limb_buffer[offset + 1] = span.x
	_limb_buffer[offset + 2] = back.x
	_limb_buffer[offset + 3] = midpoint.x
	_limb_buffer[offset + 4] = right.y
	_limb_buffer[offset + 5] = span.y
	_limb_buffer[offset + 6] = back.y
	_limb_buffer[offset + 7] = midpoint.y
	_limb_buffer[offset + 8] = right.z
	_limb_buffer[offset + 9] = span.z
	_limb_buffer[offset + 10] = back.z
	_limb_buffer[offset + 11] = midpoint.z


func set_draw(value: float) -> void:
	var next_draw := clampf(value, 0.0, 1.0)
	if _has_pose and is_equal_approx(next_draw, normalized_draw):
		return
	normalized_draw = next_draw
	if not _ready_built:
		return
	_has_pose = true
	if style == "crossbow":
		_pose_crossbow()
		return
	nock.position = Vector3(0, 0, lerpf(BRACE_DISTANCE, DRAW_DISTANCE, normalized_draw))
	nocked_arrow.position = nock.position
	# Drawing rotates fixed-length wood segments until the inextensible cord
	# reaches the fingers. Neither the wood nor the string stretches.
	var low := 0.0
	var high := 2.0
	if normalized_draw > 0.0:
		for iteration in 16:
			var candidate := (low + high) * 0.5
			if _tip_at_bend(candidate).distance_to(Vector2(0, nock.position.z)) > _string_half_length:
				low = candidate
			else:
				high = candidate
	else:
		high = 0.0
	var bend := (low + high) * 0.5
	for side in 2:
		var sign_y := -1.0 if side == 0 else 1.0
		var point := Vector2.ZERO
		var base := side * (SEGMENTS + 1)
		_points[base] = Vector3.ZERO
		for index in SEGMENTS:
			var angle := _limb_angle(index,bend)
			point += Vector2(cos(angle), sin(angle)) * _rest_lengths[index]
			_points[base + index + 1] = Vector3(0, point.x * sign_y, point.y)
			_place_limb(side * SEGMENTS + index, _points[base + index], _points[base + index + 1])
		var tip := _points[base + SEGMENTS]
		Geo.place_beam(_strings[side], tip, nock.position)
		_tip_caps[side].position = tip
	_limbs.buffer = _limb_buffer

## The crossbow's own draw. There is no fingers-on-string solve: the latch runs
## on the rail, so what moves is a winch. The latch travels from the prod's line
## back to the nut, the prod's tips load with it, the winch turns on the string's
## own travel, and the bolt rides the latch back to the string. Nothing stretches:
## the prod is a chain of fixed-length segments, and the string is two straight
## lengths from the tips to the latch.
func _pose_crossbow() -> void:
	var tension := normalized_draw
	var latch := Vector3(0.0, 0.0, lerpf(_prod_tip_z(tension), CB_NUT_Z, tension))
	nock.position = latch
	nocked_arrow.position = latch
	for side in 2:
		var sign_x := -1.0 if side == 0 else 1.0
		var point := Vector3(0.0, 0.004, CB_PROD_Z)
		var base := side * CB_SEGMENTS
		for index in CB_SEGMENTS:
			var heading := _prod_angle(index, tension)
			var next := point + Vector3(sign_x * cos(heading), 0.0, -sin(heading)) * _prod_segment()
			_place_limb(base + index, point, next)
			point = next
		Geo.place_beam(_strings[side], point, latch)
		_tip_caps[side].position = point
	_limbs.buffer = _limb_buffer
	if _mechanism != null:
		# A short crank turn on the repeater; two weighted turns on the windlass.
		var revolutions := 1.0 if bow_kind == 4 else 2.0
		var angle := tension * TAU * revolutions
		_mechanism.rotation.x = angle - 0.19 * sin(angle)


## Absolute tangent, not a per-joint turn: changing the number of sections
## must not coil the prod back on itself. A lighter recurve on the repeater.
func _prod_angle(index: int, tension: float) -> float:
	var t := (float(index) + 0.5) / CB_SEGMENTS
	var curve := CB_PROD_RECURVE * smoothstep(0.71,1.0,t)
	return (CB_PROD_BEND-CB_PROD_LOAD*tension)*t - curve*(0.78 if bow_kind == 4 else 1.0)


## Each limb reaches a third of the row's own length: the prod's span is the
## piece's, and a retuned bow_length moves the prod with it.
func _prod_segment() -> float:
	return bow_length * 0.32 / CB_SEGMENTS


## Where the prod's tips end up at this tension: the string's brace line when the
## piece is fired, and the line it leaves from when it is wound.
func _prod_tip_z(tension: float) -> float:
	var z := CB_PROD_Z
	for index in CB_SEGMENTS:
		z -= sin(_prod_angle(index,tension)) * _prod_segment()
	return z


func _rest_point(t: float) -> Vector2:
	var z := 0.105 * t * t
	if bow_kind == 1:
		z = 0.115 * smoothstep(0.08,0.72,t) - 0.169 * pow(t, 5.0)
	elif bow_kind == 2:
		z = 0.165 * t * t
	elif bow_kind == 5:
		z = 0.135 * t * t + 0.014 * sin(t * PI * 2.0)
	return Vector2(bow_length * 0.5 * t, z)

## Keep the section in the grip nearly straight. The outer limb does more
## of the bending, particularly on the short stave.
func _limb_angle(index: int, bend: float) -> float:
	var t := (float(index)+0.5) / SEGMENTS
	return _rest_angles[index] + bend * (0.10 + 1.05*t)

func _tip_at_bend(bend: float) -> Vector2:
	var point := Vector2.ZERO
	for index in SEGMENTS:
		var angle := _limb_angle(index,bend)
		point += Vector2(cos(angle), sin(angle)) * _rest_lengths[index]
	return point

func set_arrow_visible(value: bool) -> void:
	if _ready_built:
		nocked_arrow.visible = value

func get_grip_position() -> Vector3:
	return grip.global_position

func get_support_finger_position() -> Vector3:
	if style == "crossbow":
		return to_global(Vector3(0.040, -0.054, -0.030)) # Front hide band, opposite the palm.
	return grip.to_global(Vector3(WRAP_RADIUS, 0.035, 0))

func get_hook_offset() -> Vector3:
	return nock.global_position.direction_to(_tip_caps[1].global_position)*(0.03*global_basis.y.length())

func get_nock_position() -> Vector3:
	return nock.global_position

func get_arrow_origin() -> Vector3:
	return arrow_tip.global_position

func get_arrow_direction() -> Vector3:
	return -global_basis.z.normalized()
