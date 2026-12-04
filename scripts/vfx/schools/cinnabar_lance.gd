extends RefCounted
## Pulled glass in the driver's +Y shot / struck-normal frame. Only BURST is
## in radius units. CONTACT and WALL must stay small even on a distant wall.
const Atelier = preload("res://scripts/vfx/atelier.gd")
const Glass = preload("res://scripts/world/shaders/cinnabar_lance.gdshader")

enum Beat { GATHER, RELEASE, FLIGHT, CONTACT, WALL, BURST }
const BEATS := {&"gather": Beat.GATHER, &"release": Beat.RELEASE, &"flight": Beat.FLIGHT,
	&"contact": Beat.CONTACT, &"wall": Beat.WALL, &"burst": Beat.BURST}

# Forming stations along the pull: axial station, half breadth, half depth,
# lateral sweep. The broken-off heel is round, not a second spear point.
const STATIONS := [
	Vector4(-1.25, .024, .022, -.106), Vector4(-1.22, .067, .061, -.100),
	Vector4(-1.15, .104, .089, -.085), Vector4(-1.07, .112, .096, -.061),
	Vector4(-.98, .092, .079, -.025), Vector4(-.89, .128, .103, .000),
	Vector4(-.80, .191, .143, .025), Vector4(-.69, .221, .163, .042),
	Vector4(-.57, .224, .152, .041), Vector4(-.44, .201, .123, .028),
	Vector4(-.29, .167, .099, .016), Vector4(-.14, .126, .073, .008),
	Vector4(.00, .081, .048, .006), Vector4(.11, .045, .027, .009),
	Vector4(.22, .017, .010, .006), Vector4(.275, .002, .002, .000)]
const MANTLE := 0.05
const FOLD := 0.30
const CUT := 0.58
const MELT := 0.92


static func dress(node: MeshInstance3D, stage: StringName) -> Array[ShaderMaterial]:
	var driven: Array[ShaderMaterial] = []
	if not BEATS.has(stage):
		return driven
	var beat: int = BEATS[stage]
	var motif := &"body" if beat == Beat.GATHER or beat == Beat.FLIGHT else stage
	node.mesh = Atelier.mesh(StringName("cinnabar_lance/" + String(motif)), _draw.bind(beat))
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The released heel is baked behind the origin, then drawn back to it.
	node.extra_cull_margin = 1.28 if beat == Beat.RELEASE else (1.0 if beat == Beat.BURST else .65)
	var material := ShaderMaterial.new()
	material.shader = Glass
	material.set_shader_parameter("beat", beat)
	node.material_override = material
	if beat == Beat.FLIGHT:
		# The body itself travels ballistically. Only the initial unwinding needs
		# a private clock. No global TIME discontinuity or new tip at the staff.
		if node.is_inside_tree():
			_unwind(node, material)
		else:
			node.ready.connect(_unwind.bind(node, material), CONNECT_ONE_SHOT)
	else:
		driven.append(material)
	return driven


static func _unwind(node: MeshInstance3D, material: ShaderMaterial) -> void:
	material.set_shader_parameter(&"phase", 0.0)
	node.create_tween().tween_property(material, ^"shader_parameter/phase", 1.0, 0.36)


# Cross-sections share the same bent, twisted centreline. Mantle and fold
# sink into the melt; their bevels expose two unequal concave-sided windows
# onto ONE continuous core. The pinched heel and sag behind it are in the
# profile, not beads following a helix.
static func _skin(station: Vector4, angle: float, radius: float) -> Vector3:
	var u := (station.x + 1.25) / 1.525
	var roll := -0.90 + 1.50 * smoothstep(0.0, 0.85, u)
	var swell := 1.0 + 0.09 * cos(3.0 * angle - 1.8 * u) + 0.045 * sin(2.0 * angle + 7.0 * u)
	var xz := Vector2(cos(angle) * station.y, sin(angle) * station.z) * radius * swell
	xz += Vector2(station.w, -0.028 * sin(TAU * u))
	xz = xz.rotated(roll)
	# Tilt the cooled shoulder back on one side; even a view straight into
	# the pontil sees the lip, recessed amber and a plane of broken glass.
	return Vector3(xz.x, station.x + station.z * 0.37 * sin(angle + 0.4) * radius, xz.y)


static func _section(station: Vector4, skin: float, port: float) -> PackedVector3Array:
	var loop := PackedVector3Array()
	var u := (station.x + 1.25) / 1.525
	if skin == MELT:
		for i in 20:
			loop.append(_skin(station, TAU * i / 20.0, .82))
	else:
		# The folded tongue tapers UNDER the surface at either end. Its two
		# hot channels reunite well before the pulled, single point.
		var tongue := skin == FOLD
		var start := (4.97 + .20 * sin(u * 5.4)) if tongue else (.46 - .35 * sin(PI * u))
		var span := (.23 + .62 * sin(PI * u)) if tongue else (3.58 + .49 * sin(u * 7.0))
		var radius := (.76 + .26 * port) if tongue else (.81 + .19 * port)
		var steps := 6 if tongue else 16
		loop.append(_skin(station, start - .075, .69))
		for j in steps + 1:
			var t := float(j) / steps
			var crown := sin(PI * t)
			loop.append(_skin(station, start + t * span, radius - .055 * (1.0 - crown)))
		loop.append(_skin(station, start + span + .075, .69))
		# Return within the body; do not bridge the mouth with a visible cap.
		loop.append(_skin(station, start + span * .50, .57))
	return loop


static func _pull(pen, heel_only: bool) -> void:
	for finish: float in [MELT, MANTLE, FOLD]:
		var rings: Array[PackedVector3Array] = []
		for i in (6 if heel_only else STATIONS.size()):
			var station: Vector4 = STATIONS[i]
			# Bury the mantle's end faces in the core rather than drawing
			# three coplanar caps over the heel or the tip.
			if finish != MELT:
				if i == 0 or i == STATIONS.size() - 1:
					continue
				if heel_only and i == 5:
					station.x -= .016
			var t := float(i) / (STATIONS.size() - 1)
			var port := smoothstep(.02, .28, t) * (1.0 - smoothstep(.69, .94, t))
			rings.append(_section(station, finish, port))
		pen.loft(rings, Color.WHITE, Vector2(0.0, finish))


# A cleaved hunk: one rounded oxidised back, a stepped bevel on a fresh
# interior and a blunt foot. Coordinates in the tangent plane of the strike.
static func _spall(pen, id: int, wide: float, long_side: float, thick: float) -> void:
	var outline := [Vector2(-.78, -.82), Vector2(.44, -1.0), Vector2(.94, -.44),
		Vector2(.70, .22), Vector2(.28, 1.05), Vector2(-.52, .66), Vector2(-.92, .02)]
	var lower := PackedVector3Array()
	var lip := PackedVector3Array()
	var upper := PackedVector3Array()
	for p: Vector2 in outline:
		var xz := Vector2(p.x * wide, p.y * long_side).rotated(.38 + 1.76 * id)
		lower.append(Vector3(xz.x * .83, -.72 * thick, xz.y * .83))
		lip.append(Vector3(xz.x, thick * (.16 + .31 * p.x), xz.y))
		upper.append(Vector3(xz.x * .75, thick * (.78 - .31 * p.y), xz.y * .73))
	var crown := Vector3(-.09 * wide, thick * 1.27, .09 * long_side)
	var sole := Vector3.DOWN * thick * .73
	for i in outline.size():
		var j := (i + 1) % outline.size()
		pen.tri(crown, upper[j], upper[i], Color.WHITE, Vector2(id, MANTLE))
		pen.quad(lip[i], upper[i], upper[j], lip[j], Color.WHITE, Vector2(id, FOLD if i > 2 else CUT))
		pen.quad(lower[i], lip[i], lip[j], lower[j], Color.WHITE, Vector2(id, MELT if i < 3 else CUT))
		pen.tri(sole, lower[i], lower[j], Color.WHITE, Vector2(id, CUT))


static func _draw(pen, beat: int) -> void:
	match beat:
		Beat.GATHER, Beat.FLIGHT, Beat.RELEASE:
			_pull(pen, beat == Beat.RELEASE)
		Beat.CONTACT:
			_spall(pen, 1, .021, .062, .016)
			_spall(pen, 2, .017, .043, .012)
		Beat.WALL, Beat.BURST:
			# Not evenly spaced rays or an area decal. The heavy heel wedges;
			# fracture throws the faster, smaller siblings to its broken side.
			var size := 1.32 if beat == Beat.BURST else 1.0
			_spall(pen, 0, .093 * size, .138 * size, .046 * size)
			_spall(pen, 1, .064 * size, .108 * size, .041 * size)
			_spall(pen, 2, .040 * size, .092 * size, .032 * size)
			_spall(pen, 3, .048 * size, .068 * size, .031 * size)
			_spall(pen, 4, .029 * size, .080 * size, .023 * size)
