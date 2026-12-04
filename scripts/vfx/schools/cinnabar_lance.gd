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
	Vector4(-.80, .162, .137, .024), Vector4(-.69, .191, .155, .036),
	Vector4(-.57, .207, .155, .043), Vector4(-.44, .193, .128, .035),
	Vector4(-.29, .164, .104, .022), Vector4(-.14, .126, .077, .011),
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
		# One finite optical clock, independent even for simultaneous casts.
		# The projectile (not this clock) owns its transform and expiry.
		if node.is_inside_tree():
			_unwind(node, material)
		else:
			node.ready.connect(_unwind.bind(node, material), CONNECT_ONE_SHOT)
	else:
		driven.append(material)
	return driven


static func _unwind(node: MeshInstance3D, material: ShaderMaterial) -> void:
	# Five seconds is the projectile's outer lifetime. Its initial .36 s is
	# the draw; afterwards the skin is still but the interior keeps flowing.
	material.set_shader_parameter(&"flight_seconds", 0.0)
	node.create_tween().tween_property(material, ^"shader_parameter/flight_seconds", 5.0, 5.0)


# One closed cross-section. The near cheek climbs gently up to a raised lip,
# then cuts steeply back into the glass. A smaller counter-bevel on the far
# face catches light when the main cut turns away. Neither is a second blade.
static func _section(station: Vector4) -> PackedVector3Array:
	var loop := PackedVector3Array()
	var u := (station.x + 1.25) / 1.525
	var shoulder := smoothstep(.19, .39, u) * (1.0 - smoothstep(.52, .78, u))
	var roll := -.82 + 1.62 * smoothstep(.07, .85, u)
	for i in 24:
		var v := i / 24.0
		var angle := TAU * v
		var lip := smoothstep(.035, .25, v) * (1.0 - smoothstep(.25, .33, v))
		var counter := smoothstep(.56, .71, v) * (1.0 - smoothstep(.71, .80, v))
		var radius := .95 + .075 * cos(3.0 * angle - 1.8 * u)
		radius += shoulder * (.43 * lip + .19 * counter)
		var xz := Vector2(cos(angle) * station.y, sin(angle) * station.z) * radius
		xz += Vector2(station.w, -.028 * sin(TAU * u))
		xz = xz.rotated(roll)
		var rake := station.z * .33 * sin(angle + .4) - .084 * shoulder * lip
		loop.append(Vector3(xz.x, station.x + rake, xz.y))
	return loop


static func _pull(pen, heel_only: bool) -> void:
	var rings: Array[PackedVector3Array] = []
	for i in (6 if heel_only else STATIONS.size()):
		rings.append(_section(STATIONS[i]))
	pen.loft(rings, Color.WHITE)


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
