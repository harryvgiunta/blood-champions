extends RefCounted
## The edge pushes a finite pocket of dusty air, rather than leaving a copy
## of the blade. The cached section is convected along the performed sector.

const Atelier = preload("res://scripts/vfx/atelier.gd")
const WAKE = preload("res://scripts/vfx/schools/saber_calligraphy.gdshader")

enum Cut { NICK, FORE, BACK, CLEAVER, SCOOP }
const SECONDS := [0.24, 0.50, 0.38, 0.36, 0.37]
# Cubic guides in (signed half-sector, distance in blade lengths past the
# grip, height from the grip). Both Double Slash receipts use the right hand.
const GUIDES := [
	[Vector3(.61,.53,.12), Vector3(.45,.94,.11), Vector3(-.28,1.06,-.04), Vector3(-.53,.87,-.16)],
	[Vector3(.85,.60,.33), Vector3(.56,1.26,.27), Vector3(-.77,1.34,-.40), Vector3(-.80,.71,-.28)],
	[Vector3(-.82,.66,-.29), Vector3(-.70,1.32,-.20), Vector3(.58,1.26,.42), Vector3(.83,.79,.33)],
	[Vector3(.84,.70,.26), Vector3(.60,1.40,.19), Vector3(-.62,1.44,-.29), Vector3(-.82,.98,-.33)],
	[Vector3(.68,.52,-.55), Vector3(.60,1.34,-.41), Vector3(-.53,1.40,.59), Vector3(-.60,.76,.47)],
]
const CONTROL_NAMES := [&"start", &"bend_a", &"bend_b", &"finish"]
# Cross-sections in metres: height, outward breadth, twist, section of
# the guide occupied at full extension. The return turns its belly over.
const SECTIONS := [Vector4(.080,.105,-.40,.58), Vector4(.108,.150,1.72,.56),
	Vector4(.092,.165,-2.10,.55), Vector4(.183,.230,-.52,.49), Vector4(.120,.130,1.67,.62)]
const DUST_SECTION := [Vector2(-.84,-.68), Vector2(-.34,-1.03), Vector2(.36,-.86),
	Vector2(.61,-.35), Vector2(.46,-.05), Vector2(.93,.35), Vector2(.81,.73),
	Vector2(.21,1.0), Vector2(-.29,.78), Vector2(-.46,.22), Vector2(-.76,-.10)]
const FACET_SECTION := [Vector2(-.52,-.80), Vector2(.36,-1.0), Vector2(.93,-.28),
	Vector2(.45,.88), Vector2(-.30,1.0), Vector2(-.78,.24)]
static var _packets: Dictionary[int, ArrayMesh] = {}


static func cue(parent: Node3D, rig: Node3D, definition: Dictionary, cue_name: String,
		index: int, forward: Vector3, _aim: Vector3) -> void:
	if cue_name != "arc" or not is_instance_valid(rig) or not is_instance_valid(parent):
		return
	var cut: int
	match str(definition.get("id", "")):
		"quick_cut": cut = Cut.NICK
		"double_slash": cut = Cut.FORE if index % 2 == 0 else Cut.BACK
		"butchers_cut": cut = Cut.CLEAVER
		"gut_hook": cut = Cut.SCOOP
		_: return
	var effect: Dictionary = definition.get("effect", {})
	var radius := float(effect.get("radius", 0.0))
	var arc := deg_to_rad(float(effect.get("arc_degrees", 0.0)))
	if radius <= 0.0 or arc <= 0.0:
		return
	var heading := forward.slide(Vector3.UP)
	if heading.length_squared() < 0.0001:
		heading = (-rig.global_basis.z).slide(Vector3.UP)
	if heading.length_squared() < 0.0001:
		heading = Vector3.FORWARD
	heading = heading.normalized()
	var foot := rig.global_position
	var right := heading.cross(Vector3.UP)
	var length_m := 0.78
	var grip := foot + right * 0.24 + heading * 0.18 + Vector3.UP * 1.14
	var blade := heading
	if rig.has_method("get_blade_base") and rig.has_method("get_blade_tip"):
		grip = rig.call("get_blade_base", "right")
		var point: Vector3 = rig.call("get_blade_tip", "right")
		if grip.distance_squared_to(point) > 0.0001:
			length_m = clampf(grip.distance_to(point), 0.36, radius)
			blade = grip.direction_to(point)
	# The tip influences the guide but cannot rotate it out of the solved
	# foot-centred cone. Place every control inside that convex sector.
	var bearing := clampf(atan2(blade.dot(right), blade.dot(heading)), -0.6, 0.6)
	var wrist := Vector2((grip - foot).dot(right), (grip - foot).dot(-heading))
	var frame := Basis(right, Vector3.UP, -heading)
	var mat := ShaderMaterial.new()
	mat.shader = WAKE
	for i in 4:
		var guide: Vector3 = GUIDES[cut][i]
		var angle := clampf(guide.x * arc * 0.5 + bearing * 0.12, -arc * 0.46, arc * 0.46)
		var ray := Vector2(sin(angle), -cos(angle))
		var distance := clampf(wrist.dot(ray) + guide.y * length_m, 0.28, radius * 0.86)
		var height := guide.z + blade.y * guide.y * 0.10
		if cut == Cut.SCOOP:
			height = maxf(height, 0.25 - (grip.y - foot.y))
		var p := ray * distance - wrist
		mat.set_shader_parameter(CONTROL_NAMES[i], Vector3(p.x, height, p.y))
	mat.set_shader_parameter(&"trail", SECTIONS[cut].w)
	mat.set_shader_parameter(&"weight", 1.0 if cut == Cut.CLEAVER else (0.0 if cut == Cut.NICK else 0.42))
	if cut == Cut.CLEAVER:
		mat.set_shader_parameter(&"silt", Color("74635c"))
		mat.set_shader_parameter(&"chaff", Color("c2a180"))
	if not _packets.has(cut):
		_packets[cut] = _packet(cut)
	var node := Atelier.flash(parent, Transform3D(frame, grip), _packets[cut], mat, SECONDS[cut])
	var span := radius + wrist.length() + 0.50
	node.custom_aabb = AABB(Vector3.ONE * -span, Vector3.ONE * (2.0 * span))


## Bake a crimped section: two shoulders, a shallow crease on top and a
## turned underbelly. The fronts are blunt folds, not arrowheads. Material
## IDs in UV2.y: packed silt, loose wake, exposed facets respectively.
static func _fold(pen: Atelier.Pen, cut: int, layer: int, span: Vector2, offset: Vector2,
		size: Vector2, lag: float) -> void:
	var section: Vector4 = SECTIONS[cut]
	var profile: Array = FACET_SECTION if layer == 2 else DUST_SECTION
	var rings: Array[PackedVector3Array] = []
	var slices := 5 if layer == 2 else 14
	for i in slices + 1:
		var t := float(i) / slices
		var x := lerpf(span.x, span.y, t)
		# A whittled tail opens slowly onto a scooped face, which shuts much
		# more abruptly. The butcher keeps its full weight behind the face.
		var swell := (0.025 + 0.975 * smoothstep(0.0, 0.55 if cut == Cut.CLEAVER else 0.74, t)) * (1.0 - 0.94 * smoothstep(0.78, 1.0, t))
		var roll := section.z * (smoothstep(0.08, 0.96, x) - 0.38)
		var ring := PackedVector3Array()
		for point: Vector2 in profile:
			var yz := offset + point * size * swell
			yz.y += 0.18 * sin(PI * x) - 0.16 * x
			yz.x += 0.13 * sin(x * 6.0 + point.y) * swell
			if cut == Cut.CLEAVER:
				# A bank of silt shoves sideways into a flattened apron.
				# The top rolls over the heel, rather than coming to a point.
				yz.x = minf(yz.x, 0.54 * swell + offset.x)
				yz.y += 0.30 * smoothstep(0.38, 0.85, x) * swell * (1.0 - point.x)
			elif cut == Cut.SCOOP:
				# Gather dust in the hollow of the rising bend; at its lip the
				# cross section turns inward instead of trailing a second barb.
				yz.y += 0.41 * sin(PI * x) - 0.42 * smoothstep(0.63, 1.0, x)
			elif cut == Cut.NICK:
				yz.x -= 0.37 * yz.y
			yz = (yz * Vector2(section.x, section.y)).rotated(roll)
			# The radial shoulder slips under the lip; the front breaks on
			# the diagonal instead of closing all round like a sausage end.
			var scallop := 0.038 * point.y * size.y * swell
			ring.append(Vector3(x + scallop, yz.x, yz.y))
		rings.append(ring)
	pen.loft(rings, Color.WHITE, Vector2(lag, float(layer)))


static func _packet(cut: int) -> ArrayMesh:
	var pen := Atelier.Pen.new()
	# Dense dust is gathered under the folded outer lip. Only small separated
	# planes are exposed to the key; no painted line connects the highlights.
	_fold(pen, cut, 0, Vector2(.29,.95), Vector2(-.17,.14), Vector2(.66,.75), .035)
	_fold(pen, cut, 2, Vector2(.44,.65), Vector2(.22,.74), Vector2(.21,.27), .018)
	_fold(pen, cut, 2, Vector2(.72,.93), Vector2(-.12,.80), Vector2(.29,.32), .0)
	_fold(pen, cut, 1, Vector2(.02,.99), Vector2.ZERO, Vector2.ONE, .0)
	if cut != Cut.NICK:
		# One exhausted fold doubles under the pressure pocket. It shares
		# its course, stays low and lags; it isn't a second sweep.
		_fold(pen, cut, 1, Vector2(.0,.64), Vector2(-.32,-.48), Vector2(.53,.58), .13)
	return pen.finish()
