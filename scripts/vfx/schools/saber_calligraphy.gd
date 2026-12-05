extends RefCounted
## The edge pushes a finite pocket of dusty air, rather than leaving a copy
## of the blade. The cached section is convected along the performed sector.

const Atelier = preload("res://scripts/vfx/atelier.gd")
const WAKE = preload("res://scripts/vfx/schools/saber_calligraphy.gdshader")

enum Cut { NICK, FORE, BACK, CLEAVER, SCOOP }
# First pass has vacated the space before the 0.52 s return receipt.
const SECONDS := [0.19, 0.25, 0.30, 0.32, 0.31]
# Working backwards from the sampled edge: angular offset in half-sectors,
# radial offset in blade lengths, vertical offset in metres. The two passes
# have opposite travel in actor space, regardless of which way the tip points.
const GUIDES := [
	[Vector3(.80,-.14,.13), Vector3(.51,.03,.10), Vector3(.20,.04,.03)],
	[Vector3(1.20,-.19,.39), Vector3(.91,.19,.32), Vector3(.35,.13,.04)],
	[Vector3(-1.18,-.22,-.37), Vector3(-.90,.12,-.33), Vector3(-.27,.17,-.05)],
	[Vector3(1.22,-.20,.43), Vector3(.81,.18,.31), Vector3(.28,.11,.08)],
	[Vector3(.92,-.13,-.71), Vector3(.80,.25,-.49), Vector3(.18,.21,-.09)],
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
	match str(definition.get("signature", definition.id)):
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
		var base: Vector3 = rig.call("get_blade_base", "right")
		var point: Vector3 = rig.call("get_blade_tip", "right")
		if base.distance_squared_to(point) > 0.0001:
			grip = base
			length_m = minf(grip.distance_to(point), radius)
			blade = grip.direction_to(point)
	# The dense front belongs at the outer third of the *received* blade. Don't
	# restart a whole swing on the far side of the body after a cross-body cut.
	var frame := Basis(right, Vector3.UP, -heading)
	var wrist := frame.transposed() * (grip - foot)
	var edge := wrist + frame.transposed() * blade * (length_m * 0.79)
	var spread := minf(arc * 0.5, PI * 0.48)
	var reach := Vector2(edge.x, edge.z).length()
	var bearing := clampf(atan2(edge.x, -edge.z), -spread, spread) if reach > .0001 else 0.0
	var mat := ShaderMaterial.new()
	mat.shader = WAKE
	for i in 4:
		var guide: Vector3 = GUIDES[cut][i] if i < 3 else Vector3.ZERO
		var angle := clampf(bearing + guide.x * spread, -spread, spread)
		var distance := clampf(reach + guide.y * length_m, minf(.52, radius * .75), radius * .91)
		var p := Vector3(sin(angle) * distance, maxf(.26, edge.y + guide.z), -cos(angle) * distance)
		mat.set_shader_parameter(CONTROL_NAMES[i], p - wrist)
	mat.set_shader_parameter(&"trail", SECTIONS[cut].w)
	mat.set_shader_parameter(&"weight", 1.0 if cut == Cut.CLEAVER else (0.0 if cut == Cut.NICK else 0.42))
	if not _packets.has(cut):
		_packets[cut] = _packet(cut)
	var node := Atelier.flash(parent, Transform3D(frame, grip), _packets[cut], mat, SECONDS[cut])
	var span := radius + wrist.length() + 0.50
	node.custom_aabb = AABB(Vector3.ONE * -span, Vector3.ONE * (2.0 * span))

## Bake a closed, crimped section. UV2.y identifies the compressed lip, the
## air skin and the turned-back selvage, all in one cached surface.
static func _fold(pen: Atelier.Pen, cut: int, layer: int, span: Vector2, offset: Vector2,
		size: Vector2, lag: float) -> void:
	var section: Vector4 = SECTIONS[cut]
	var profile: Array = FACET_SECTION if layer == 2 else DUST_SECTION
	var rings: Array[PackedVector3Array] = []
	var slices := 5 if layer == 2 else 14
	for i in slices + 1:
		var t := float(i) / slices
		var x := lerpf(span.x, span.y, t)
		# Slow taper behind a short, abrupt compression face.
		var swell := (0.018 + 0.982 * smoothstep(0.0, 0.85 if layer == 1 else 0.60, t)) * (1.0 - 0.90 * smoothstep(0.80, 1.0, t))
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
			if layer == 2:
				# The returning edge traps a whorl. Its tip rolls under the air
				# skin rather than ending as another straight piece of steel.
				var curl := (1.0 - t) * 3.9
				yz += Vector2(1.0 - cos(curl), sin(curl)) * Vector2(.49,.67)
			yz = (yz * Vector2(section.x, section.y)).rotated(roll)
			# The radial shoulder slips under the lip; the front breaks on
			# the diagonal instead of closing all round like a sausage end.
			var scallop := 0.038 * point.y * size.y * swell
			ring.append(Vector3(x + scallop, yz.x, yz.y))
		rings.append(ring)
	pen.loft(rings, Color.WHITE, Vector2(lag, float(layer)))


static func _packet(cut: int) -> ArrayMesh:
	var pen := Atelier.Pen.new()
	# One blunt nick jammed into the nose of a much longer, thin wake.
	_fold(pen, cut, 0, Vector2(.68,1.0), Vector2(.04,.16), Vector2(.81,.87), 0.0)
	_fold(pen, cut, 1, Vector2(.01,.93), Vector2(-.06,-.08), Vector2(.82,.95), .025)
	if cut == Cut.FORE or cut == Cut.BACK or cut == Cut.SCOOP:
		_fold(pen, cut, 2, Vector2(.02,.77), Vector2(-.22,-.34), Vector2(.39,.58), .14)
	return pen.finish()
