extends Node3D

const Geo = preload("res://scripts/geo.gd")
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
static var _arrow_mesh: Mesh
var _strings: Array[MeshInstance3D] = []
var _tip_caps: Array[MeshInstance3D] = []
var _points: PackedVector3Array = PackedVector3Array()
var _ready_built: bool = false
var _has_pose := false
var _rest_lengths := PackedFloat32Array()
var _rest_angles := PackedFloat32Array()
var _string_half_length := 0.0
## where the hand leaves them visible, and glowing harder with each.
## `"bow"` or `"crossbow"`. The rig sets this from `Archer.BOW_DATA` before the
## piece enters the tree, and it decides which piece is built at all: a drawn bow
## on a leather grip, or a stocked, winched crossbow with a bolt on a rail.
var style := "bow"
const SEGMENTS: int = 9
## The stock frame: -Z along the rail, +Y up. The support palm sits against
## the wrapped bed, not on the bolt. Both crossbows share this furniture.
const CB_BUTT_Z: float = 0.433
const CB_TRIGGER := Vector3(0.0, -0.070, 0.171)
const CB_FOREND := Vector3(-0.026, -0.071, -0.005)
const CB_TRIGGER_FACE := Vector3(0.0055, -0.088, 0.150)
const CB_BUTT := Vector3(0.0, -0.062, CB_BUTT_Z)
const WRAP_RADIUS := 0.034
const TWIG_WRAP_RADIUS := 0.026
const CB_NUT_Z: float = 0.02
const CB_PROD_Z: float = -0.315
const CB_BOLT_LENGTH: float = 0.62
const CB_SEGMENTS: int = 8
## The prod is a chain of rigid segments, the way a bow's limbs are: each joint
## takes a rest bend that grows toward the tip and turns back for the recurve, and
## loading the piece takes some of it back. Nothing is scaled, so the wood cannot
## stretch as it is wound.
const CB_PROD_BEND: float = 0.95
const CB_PROD_RECURVE: float = 1.25
const CB_PROD_LOAD: float = 0.42
## The winch the string winds onto: the heavy's twin drums or the repeater's side
## crank. It is its own node so a rotation about its local X turns it where it
## stands, and `set_draw` drives it off the string's own travel.
var _mechanism: Node3D

func _ready() -> void:
	_build()
	set_draw(normalized_draw)


## The altar's record of this copy. The limbs are rebuilt for the draw solve, so
## the marks live in their own node and are refilled without touching them.
func _build() -> void:
	grip = Node3D.new()
	grip.name = "Grip"
	add_child(grip)
	nock = Node3D.new()
	nock.name = "Nock"
	add_child(nock)
	if style == "crossbow":
		_build_crossbow()
	else:
		_build_bow()
	_ready_built = true


## A drawn bow: two limbs on a leather grip, the string between their tips and
## the shaft the fingers draw.
func _build_bow() -> void:
	var wood: StandardMaterial3D
	if bow_kind == 0:
		wood = Geo.material(Color("b98449"))
	elif bow_kind == 1:
		wood = Geo.material(Color("315e64"), 0.12)
	elif bow_kind == 3:
		# The twig bow is green wood: pale sap under bark the hand has worn off.
		wood = Geo.material(Color("6c7442"), 0.0, 0.92)
	else:
		wood = Geo.material(Color("553528"))
	var edge := Geo.material(Color("d3aa63"), 0.48, 0.38)
	var leather := Geo.material(Color("30251e"))
	var cord := Geo.material(Color("e9dfbd"), 0.0, 0.95)
	var twig := bow_kind >= 3
	# A sapling has no leather grip and no collars: the hand holds the wood and a
	# single cord wrap keeps it from sliding.
	if twig:
		for i in range(4):
			Geo.cylinder(grip, TWIG_WRAP_RADIUS, TWIG_WRAP_RADIUS, 0.010, Vector3(0, -0.036 + i * 0.024, 0), cord, 10)
	else:
		Geo.cylinder(grip, 0.032, 0.032, 0.19, Vector3.ZERO, leather, 10)
		for i in range(8):
			Geo.cylinder(grip, WRAP_RADIUS, WRAP_RADIUS, 0.009, Vector3(0, -0.081 + i * 0.023, 0), edge, 10)
	Geo.box(grip, Vector3(0.065, 0.016, 0.047), Vector3(0.017, -0.018, -0.025), edge)
	_points.resize((SEGMENTS + 1) * 2)
	_build_limbs(SEGMENTS, 0.019 if twig else 0.032, 0.009 if twig else 0.013, 0.9, wood)
	for side in range(2):
		_strings.append(Geo.cylinder(self, 0.0026, 0.0026, 1.0, Vector3.ZERO, cord, 5))
		_tip_caps.append(Geo.sphere(self, 0.021, Vector3.ZERO, edge, Vector3(0.8, 1.4, 0.8)))
		var collar_y: float = (-1.0 if side == 0 else 1.0) * 0.115
		if not twig:
			Geo.cylinder(grip, 0.039, 0.036, 0.045, Vector3(0, collar_y, 0), edge, 8)
	if bow_kind == 1:
		for side in [-1.0, 1.0]:
			Geo.box(grip, Vector3(0.052, 0.16, 0.018), Vector3(0, side * 0.19, -0.027), edge)
	elif bow_kind == 2:
		for side in [-1.0, 1.0]:
			Geo.sphere(grip, 0.035, Vector3(0, side * 0.13, -0.025), edge, Vector3(0.8, 1.4, 0.55))
	Geo.bake_parts(grip)
	nocked_arrow = create_arrow_visual()
	nocked_arrow.name = "NockedArrow"
	add_child(nocked_arrow)
	arrow_tip = nocked_arrow.get_node("ArrowTip") as Node3D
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


## The two crossbows. They share a gun's furniture - a breech rail the bolt
## rides, a pistol grip under the trigger with a guard loop, a comb and a butt
## that goes in the shoulder - and differ in the machine: the heavy is a
## windlass, twin drums on brass spokes with an iron-and-horn prod; the repeater
## is blued steel with a box magazine over the receiver, a crank on its side and
## a short recurve prod that winds itself.
##
## The firing palm seats on CB_TRIGGER, the index pad touches CB_TRIGGER_FACE,
## and the shoulder takes the butt plate. Only the prod, string, winch and bolt
## move within that frame; the rest bakes into one instance per material.
func _build_crossbow() -> void:
	var auto := bow_kind == 5
	grip.position = CB_FOREND
	var body := Node3D.new()
	body.name = "Furniture"
	var iron := Geo.material(Color("2c3238") if auto else Color("3a4249"), 0.80, 0.30)
	var steel := Geo.material(Color("96a0a6"), 0.85, 0.24)
	var brass := Geo.material(Color("b58c4c"), 0.70, 0.32)
	var oak := Geo.material(Color("6a4830") if auto else Color("503522"), 0.0, 0.70)
	var hide := Geo.material(Color("31261e"), 0.0, 0.80)
	var horn := Geo.material(Color("cdc19f"), 0.03, 0.44)
	var cord := Geo.material(Color("e6dcbc"), 0.0, 0.92)
	# The bed is the wood the hands hold - its origin is the support hand on the
	# fore-end - and the rail the bolt rides lies on top of it and stops with it,
	# so nothing sticks out of the muzzle like a blade.
	Geo.box(body, Vector3(0.074, 0.056, 0.54), Vector3(0.0, -0.040, -0.13), oak)
	Geo.box(body, Vector3(0.058, 0.038, 0.06), Vector3(0.0, -0.032, -0.430), oak)
	Geo.box(body, Vector3(0.040, 0.014, 0.64), Vector3(0.0, -0.010, -0.12), steel)
	Geo.box(body, Vector3(0.086, 0.030, 0.014), Vector3(0.0, -0.036, -0.360), iron)
	Geo.box(body, Vector3(0.086, 0.030, 0.014), Vector3(0.0, -0.036, -0.160), iron)
	Geo.box(body, Vector3(0.092, 0.040, 0.016), Vector3(0.0, -0.036, 0.100), iron)
	for index in 3:
		Geo.box(body, Vector3(0.080, 0.062, 0.015), Vector3(0.0, -0.040, -0.030 + index * 0.025), hide)
	# Breech, grip, trigger and its guard: the gun's control group, in the one
	# place both hands can reach it.
	Geo.box(body, Vector3(0.072, 0.062, 0.13), Vector3(0.0, -0.030, 0.145), iron)
	Geo.beam(body, Vector3(0.0, -0.048, 0.160), Vector3(0.0, -0.150, 0.210), 0.022, hide)
	Geo.box(body, Vector3(0.011, 0.038, 0.010), CB_TRIGGER_FACE - Vector3(0.0055, 0, 0), steel)
	for span in [[Vector3(0.024, -0.060, 0.108), Vector3(0.030, -0.116, 0.168)],
			[Vector3(0.030, -0.116, 0.168), Vector3(-0.030, -0.116, 0.168)],
			[Vector3(-0.030, -0.116, 0.168), Vector3(-0.024, -0.060, 0.108)]]:
		Geo.beam(body, span[0], span[1], 0.0055, steel, 6)
	Geo.box(body, Vector3(0.078, 0.086, 0.20), Vector3(0.0, -0.040, 0.325), oak)
	# The heel drops under the comb, so the rear reads as a shoulder stock and
	# not as the end of a plank.
	Geo.box(body, Vector3(0.072, 0.062, 0.11), Vector3(0.0, -0.086, 0.368), oak)
	Geo.box(body, Vector3(0.064, 0.026, 0.10), Vector3(0.0, -0.002, 0.345), oak)
	Geo.box(body, Vector3(0.086, 0.126, 0.020), CB_BUTT, iron)
	Geo.box(body, Vector3(0.020, 0.016, 0.012), Vector3(0.0, 0.020, 0.085), steel)
	Geo.box(body, Vector3(0.010, 0.028, 0.008), Vector3(0.0, 0.026, -0.425), steel)
	if auto:
		# A repeater's prod is a short spring leaf: steel on a steel shoe, cord
		# bound at the root, and nothing on the stock for a winder because the
		# piece winds itself.
		Geo.box(body, Vector3(0.104, 0.050, 0.040), Vector3(0.0, -0.014, CB_PROD_Z), iron)
		Geo.box(body, Vector3(0.056, 0.034, 0.014), Vector3(0.0, 0.008, CB_PROD_Z - 0.016), brass)
		var band := Geo.cylinder(body, 0.024, 0.024, 0.062, Vector3(0.0, 0.004, CB_PROD_Z), hide, 8)
		band.rotation.z = PI / 2.0
		# A box magazine over the receiver, its stack of quarrels showing at the
		# top and a brass band holding the box together.
		Geo.box(body, Vector3(0.046, 0.056, 0.170), Vector3(0.0, 0.038, 0.075), iron)
		Geo.box(body, Vector3(0.050, 0.010, 0.050), Vector3(0.0, 0.062, 0.020), brass)
		for index in 4:
			Geo.box(body, Vector3(0.012, 0.026, 0.010),
				Vector3(-0.014 + index * 0.0095, 0.052, -0.006), horn)
	else:
		# The windlass: the prod sits in an iron shoe with a horn facing, the drums
		# ride the stock's rear, and an iron strap carries their axle across it.
		Geo.box(body, Vector3(0.116, 0.056, 0.044), Vector3(0.0, -0.014, CB_PROD_Z), iron)
		Geo.box(body, Vector3(0.132, 0.020, 0.020), Vector3(0.0, 0.010, CB_PROD_Z), horn)
		var boss := Geo.cylinder(body, 0.028, 0.024, 0.050, Vector3(0.0, -0.014, CB_PROD_Z), brass, 10)
		boss.rotation.x = PI / 2.0
		Geo.box(body, Vector3(0.160, 0.014, 0.014), Vector3(0.0, -0.010, 0.245), iron)
	# The moving parts. The winch is a node on its own axle, so a rotation about
	# its local X turns its drums where they stand instead of swinging them round
	# the piece.
	_mechanism = Node3D.new()
	_mechanism.name = "Winch"
	_mechanism.position = Vector3(0.046, 0.006, 0.090) if auto else Vector3(0.0, -0.010, 0.245)
	add_child(_mechanism)
	if auto:
		# The side crank the drum is wound off: a spoked wheel and its handle, so
		# the arm that would pull a string works a crank instead.
		var wheel := Geo.cylinder(_mechanism, 0.036, 0.036, 0.013, Vector3.ZERO, iron, 16)
		wheel.rotation.z = PI / 2.0
		var rim := Geo.cylinder(_mechanism, 0.039, 0.039, 0.006, Vector3.ZERO, brass, 16)
		rim.rotation.z = PI / 2.0
		for index in 4:
			var angle := TAU * float(index) / 4.0
			Geo.beam(_mechanism, Vector3(0.0, cos(angle) * 0.034, sin(angle) * 0.034),
				Vector3(0.0, -cos(angle) * 0.034, -sin(angle) * 0.034), 0.005, brass, 5)
		Geo.beam(_mechanism, Vector3(0.008, 0.0, 0.0), Vector3(0.008, -0.030, 0.0), 0.006, brass, 6)
		Geo.sphere(_mechanism, 0.010, Vector3(0.008, -0.036, 0.0), hide)
	else:
		for side in [-1.0, 1.0]:
			var wheel := Geo.cylinder(_mechanism, 0.042, 0.042, 0.013, Vector3(side * 0.070, 0.0, 0.0), iron, 16)
			wheel.rotation.z = PI / 2.0
			for spoke in 3:
				var angle := TAU * float(spoke) / 3.0
				Geo.beam(_mechanism, Vector3(side * 0.070, cos(angle) * 0.036, sin(angle) * 0.036),
					Vector3(side * 0.070, -cos(angle) * 0.036, -sin(angle) * 0.036), 0.006, brass, 5)
		Geo.beam(_mechanism, Vector3(0.078, 0.0, 0.0), Vector3(0.078, 0.048, 0.0), 0.007, brass, 6)
		Geo.sphere(_mechanism, 0.011, Vector3(0.078, 0.054, 0.0), hide)
	Geo.bake_parts(_mechanism)
	var prod := steel if auto else Geo.material(Color("5d6a73"), 0.80, 0.34)
	var tip := brass if auto else horn
	_build_limbs(CB_SEGMENTS, 0.014 if auto else 0.024, 0.008 if auto else 0.013, 0.92, prod)
	for side in 2:
		_strings.append(Geo.cylinder(self, 0.0028, 0.0028, 1.0, Vector3.ZERO, cord, 5))
		_tip_caps.append(Geo.sphere(self, 0.013 if auto else 0.017, Vector3.ZERO, tip,
			Vector3(1.0, 1.0, 1.5)))
	Geo.bake_parts(body)
	add_child(body)
	nocked_arrow = create_bolt_visual()
	nocked_arrow.name = "NockedArrow"
	add_child(nocked_arrow)
	arrow_tip = nocked_arrow.get_node("ArrowTip") as Node3D


## The crossbow's shot: a short, thick quarrel with two vanes and a chisel point,
## pale-shafted so it reads on the rail it rides. It is not the arrow a bow's
## draw throws - the rail throws the bolt, and a metre of fletched shaft lying in
## a groove is a bow pretending to be a gun.
static func create_bolt_visual() -> Node3D:
	var visual := Node3D.new()
	var iron := Geo.material(Color("8d979d"), 0.85, 0.26)
	var shaft := Geo.material(Color("cbb387"))
	var vane := Geo.material(Color("a83c2c"))
	var vane_pale := Geo.material(Color("efe3c6"))
	Geo.beam(visual, Vector3.ZERO, Vector3(0, 0, -(CB_BOLT_LENGTH - 0.07)), 0.0095, shaft, 6)
	var point := Geo.cylinder(visual, 0.017, 0.0, 0.085, Vector3(0, 0, -(CB_BOLT_LENGTH - 0.048)), iron, 4)
	point.rotation.x = -PI / 2.0
	Geo.cylinder(visual, 0.011, 0.011, 0.014, Vector3(0, 0, -0.020), iron, 8)
	for side in 2:
		Geo.box(visual, Vector3(0.002, 0.032, 0.080),
			Vector3(0.0, 0.019 if side == 0 else -0.019, -0.062), vane if side == 0 else vane_pale)
	Geo.bake_parts(visual)
	var tip := Node3D.new()
	tip.name = "ArrowTip"
	tip.position = Vector3(0, 0, -CB_BOLT_LENGTH)
	visual.add_child(tip)
	return visual

static func create_arrow_visual() -> Node3D:
	var visual := Node3D.new()
	if _arrow_mesh == null:
		_arrow_mesh = _build_arrow_model(visual)
	else:
		Geo.mesh_node(visual, _arrow_mesh, null)
	var tip := Node3D.new()
	tip.name = "ArrowTip"
	tip.position = Vector3(0, 0, -ARROW_LENGTH)
	visual.add_child(tip)
	return visual


static func _build_arrow_model(visual: Node3D) -> Mesh:
	var metal := Geo.material(Color("d3aa63"), 0.48, 0.38)
	var shaft := Geo.material(Color("dfc89a"))
	var feather := Geo.material(Color("e8d5a9"))
	var feather_dark := Geo.material(Color("b85e39"))
	Geo.beam(visual, Vector3.ZERO, Vector3(0, 0, -ARROW_SHAFT), 0.005, shaft, 6)
	var point := Geo.cylinder(visual, 0.020, 0.0, 0.07, Vector3(0, 0, -0.945), metal, 4)
	point.rotation.x = -PI / 2.0
	for i in range(3):
		var vane := Node3D.new()
		vane.rotation.z = i * TAU / 3.0
		visual.add_child(vane)
		Geo.box(vane, Vector3(0.003, 0.038, 0.09), Vector3(0, 0.019, -0.075), feather if i != 1 else feather_dark)
	return Geo.bake_parts(visual).mesh

## Both sides of a bow (or prod) share one tapered six-sided section. Only its
## radius varies down the limb; its posed length and frame come from the solve.
func _build_limbs(count: int, root_radius: float, tip_radius: float, taper: float, material: Material) -> void:
	var section := CylinderMesh.new()
	section.bottom_radius = root_radius
	section.top_radius = root_radius * taper
	section.height = 1.0
	section.radial_segments = 6
	section.rings = 0
	section.material = material
	_limbs = MultiMesh.new()
	_limbs.transform_format = MultiMesh.TRANSFORM_3D
	_limbs.mesh = section
	_limbs.instance_count = count * 2
	_limb_buffer.resize(_limbs.instance_count * 12)
	_radial_scales.resize(_limbs.instance_count)
	for i in _limbs.instance_count:
		_radial_scales[i] = lerpf(root_radius, tip_radius, float(i % count) / count) / root_radius
	var batch := MultiMeshInstance3D.new()
	batch.name = "Limbs"
	batch.multimesh = _limbs
	add_child(batch)


## Pack the same cylinder frame as Geo.place_beam, with its authored radius
## on X/Z. The full chain goes to the renderer in one buffer write per draw pose.
func _place_limb(index: int, a: Vector3, b: Vector3) -> void:
	var span := b - a
	var up := span.normalized()
	var side := Vector3.FORWARD if absf(up.x) > 0.95 else Vector3.RIGHT
	var right := side.cross(up).normalized()
	var back := right.cross(up).normalized() * _radial_scales[index]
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
			var angle := _rest_angles[index] + bend * (0.4 + 0.6 * (float(index) + 0.5) / SEGMENTS)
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
		var heading := 0.0
		var base := side * CB_SEGMENTS
		for index in CB_SEGMENTS:
			heading += _prod_angle(index, tension)
			var next := point + Vector3(sign_x * cos(heading), 0.0, -sin(heading)) * _prod_segment()
			_place_limb(base + index, point, next)
			point = next
		Geo.place_beam(_strings[side], point, latch)
		_tip_caps[side].position = point
	_limbs.buffer = _limb_buffer
	if _mechanism != null:
		_mechanism.rotation.x = tension * TAU * 2.0


## One joint of a prod, in radians off the rail's own axis: positive bows the
## prod away from the shooter. The rest shape grows toward the tip and turns back
## over the last quarter for the recurve; winding the piece takes some of it back,
## which is the tip swinging toward the stock.
func _prod_angle(index: int, tension: float) -> float:
	var t := (float(index) + 0.5) / CB_SEGMENTS
	var rest := CB_PROD_BEND * t - CB_PROD_RECURVE * maxf(0.0, (t - 0.72) / 0.28)
	return rest - CB_PROD_LOAD * tension * t


## Each limb reaches a third of the row's own length: the prod's span is the
## piece's, and a retuned bow_length moves the prod with it.
func _prod_segment() -> float:
	return bow_length * 0.32 / CB_SEGMENTS


## Where the prod's tips end up at this tension: the string's brace line when the
## piece is fired, and the line it leaves from when it is wound.
func _prod_tip_z(tension: float) -> float:
	var z := CB_PROD_Z
	var heading := 0.0
	for index in CB_SEGMENTS:
		heading += _prod_angle(index, tension)
		z -= sin(heading) * _prod_segment()
	return z


func _rest_point(t: float) -> Vector2:
	var z := 0.105 * t * t
	if bow_kind == 1:
		z = 0.13 * sin(t * PI * 0.95) - 0.095 * pow(t, 5.0)
	elif bow_kind == 2:
		z = 0.165 * t * t
	return Vector2(bow_length * 0.5 * t, z)

func _tip_at_bend(bend: float) -> Vector2:
	var point := Vector2.ZERO
	for index in SEGMENTS:
		var angle := _rest_angles[index] + bend * (0.4 + 0.6 * (float(index) + 0.5) / SEGMENTS)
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
	return grip.to_global(Vector3(TWIG_WRAP_RADIUS if bow_kind == 3 else WRAP_RADIUS, 0.035, 0))

func get_hook_offset() -> Vector3:
	return nock.global_position.direction_to(_tip_caps[1].global_position)*(0.03*global_basis.y.length())

func get_nock_position() -> Vector3:
	return nock.global_position

func get_arrow_origin() -> Vector3:
	return arrow_tip.global_position

func get_arrow_direction() -> Vector3:
	return -global_basis.z.normalized()
