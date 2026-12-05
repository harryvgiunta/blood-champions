extends RefCounted
## Pulled glass in the driver's +Y shot / struck-normal frame. Only BURST is
## in radius units. CONTACT and WALL must stay small even on a distant wall.
const Atelier = preload("res://scripts/vfx/atelier.gd")
const Glass = preload("res://scripts/world/shaders/cinnabar_lance.gdshader")

enum Beat { GATHER, RELEASE, FLIGHT, CONTACT, WALL, BURST }
const BEATS := {&"gather": Beat.GATHER, &"release": Beat.RELEASE, &"flight": Beat.FLIGHT,
	&"contact": Beat.CONTACT, &"wall": Beat.WALL, &"burst": Beat.BURST}
const PAGES := [&"cinnabar_lance/body", &"cinnabar_lance/release", &"cinnabar_lance/body",
	&"cinnabar_lance/contact", &"cinnabar_lance/wall", &"cinnabar_lance/burst"]

# Sweep the shoulder to one side of the solved point: from the nock the
# two don't eclipse one another. The raised cheek is part of the same nib.
const STATIONS := [
	Vector4(-1.12, .010, .008, .13), Vector4(-.91, .047, .031, .15),
	Vector4(-.64, .17, .096, .20), Vector4(-.51, .186, .102, .215),
	Vector4(-.24, .118, .064, .139), Vector4(.03, .060, .034, .055),
	Vector4(.275, .001, .001, .0)]
const SIDES := 8
static var _flight_glass: ShaderMaterial


static func dress(node: MeshInstance3D, stage: StringName) -> Array[ShaderMaterial]:
	var driven: Array[ShaderMaterial] = []
	if not BEATS.has(stage):
		return driven
	var beat: int = BEATS[stage]
	node.mesh = Atelier.mesh(PAGES[beat])
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Only the drawn threads stir on TIME. Never give the driver a shared
	# material to mutate, or move the point off the projectile's solve.
	node.extra_cull_margin = .32
	if beat == Beat.FLIGHT:
		if _flight_glass == null:
			_flight_glass = _glass(beat)
		node.material_override = _flight_glass
	else:
		var material := _glass(beat)
		node.material_override = material
		driven.append(material)
	return driven


static func _glass(beat: int) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = Glass
	material.set_shader_parameter(&"beat", beat)
	return material


# One closed cross-section. The near cheek climbs gently up to a raised lip,
# then cuts steeply back into the glass. A smaller counter-bevel on the far
# face catches light when the main cut turns away. Neither is a second blade.
static func _section(station: Vector4) -> PackedVector3Array:
	var loop := PackedVector3Array()
	var u := (station.x + 1.25) / 1.525
	var shoulder := smoothstep(.19, .39, u) * (1.0 - smoothstep(.52, .78, u))
	var roll := -.82 + 1.62 * smoothstep(.07, .85, u)
	for i in SIDES:
		var v := float(i) / SIDES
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


static func _body(pen) -> void:
	var rings: Array[PackedVector3Array] = []
	for station: Vector4 in STATIONS:
		rings.append(_section(station))
	pen.loft(rings, Color.WHITE)
	var heel := Vector3.ZERO
	for corner in rings[1]:
		heel += corner
	heel /= SIDES
	for id in 2:
		var path := PackedVector3Array()
		var widths := PackedFloat32Array()
		var sign_x := 1.0 if id == 0 else -1.0
		# Both fibres pull from the heel toward different rear quadrants,
		# not across the point. One stays short, leaving an open notch.
		for j in 7:
			var u := float(j) / 6.0
			var flare := sin(1.85 * u)
			path.append(Vector3(heel.x + sign_x * (.21 if id == 0 else .14) * flare,
				lerpf(heel.y, -1.80 if id == 0 else -1.54, u), heel.z + sign_x * .22 * flare))
			widths.append(lerpf(.040 if id == 0 else .030, .002, u))
		pen.tube(path, widths, 4, Color.WHITE, Vector2(id, 1.0))


# Pontil strings recoil at the socket; no second projectile is left there.
static func _release(pen) -> void:
	for id in 2:
		var path := PackedVector3Array()
		var radii := PackedFloat32Array()
		var angle := 1.2 + 2.65 * id
		for j in 7:
			var u := float(j) / 6.0
			var bow := sin(PI * u)
			var offset := Vector2.from_angle(angle + .85 * u) * (.025 + .135 * bow)
			path.append(Vector3(offset.x, -.13 + (.94 - .22 * id) * u, offset.y))
			radii.append((.010 + .027 * bow) * (1.0 - .97 * u))
		pen.tube(path, radii, 4, Color.WHITE, Vector2(id, 1.0))


# Conchoidal cuts, not a pile of ejected rocks. A narrow raised ridge
# between two thin cheeks catches the light as the cut peels toward its tip.
static func _cut(pen, id: int, bearing: float, bend: float, reach: float,
		rise: float, width: float) -> void:
	var rings: Array[PackedVector3Array] = []
	# The nick is only a few pixels long; reserve the full curve for a stop.
	var spans := 3 if reach < .25 else 6
	for j in spans + 1:
		var u := float(j) / spans
		var bow := sin(PI * u)
		var radial := Vector3(cos(bearing + bend * u), 0, sin(bearing + bend * u))
		var side := Vector3(-radial.z, 0, radial.x)
		var centre := radial * (reach * u) + Vector3.UP * (.006 + rise * (.68 * bow + .35 * u))
		var w := width * (.012 + bow * (1.26 - .60 * u))
		rings.append(PackedVector3Array([centre - side * w, centre + Vector3.UP * w * .62,
			centre + side * w * .73, centre - Vector3.UP * w * .15]))
	pen.loft(rings, Color.WHITE, Vector2(id, 0.0), false)


static func _draw(pen, beat: int) -> void:
	match beat:
		Beat.RELEASE:
			_release(pen)
		Beat.CONTACT:
			# A single fleck of hot glass where the tip nicked the surface.
			_cut(pen, 0, -.48, .42, .22, .085, .045)
		Beat.WALL:
			_cut(pen, 0, .25, -.56, .40, .19, .041)
			_cut(pen, 1, 2.06, .88, .32, .12, .029)
			_cut(pen, 2, 4.0, .63, .21, .10, .020)
		Beat.BURST:
			# Reach is in receipt-radius units. Long cuts mark the limit;
			# unequal shorter cuts keep plenty of the ground visible.
			_cut(pen, 0, .25, -.49, .99, .18, .047)
			_cut(pen, 1, 1.68, .82, .73, .13, .037)
			_cut(pen, 2, 2.96, -.61, .96, .22, .041)
			_cut(pen, 3, 4.30, .50, .87, .15, .036)
			_cut(pen, 4, 5.45, -.25, .58, .09, .025)
