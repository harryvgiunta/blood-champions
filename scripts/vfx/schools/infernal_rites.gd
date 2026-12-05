extends RefCounted
## The Hollow's sulphur kiln. Cache the geometry, not the time or extinction
## of an individual cloud. Local +Y is out of a struck face, not world up.

const Atelier := preload("res://scripts/vfx/atelier.gd")
const PAINT := preload("res://scripts/vfx/schools/infernal_rites.gdshader")
const EARTH := preload("res://scripts/vfx/schools/infernal_rites_floor.gdshader")
const FUME := preload("res://scripts/vfx/schools/infernal_rites_fume.gdshader")
# Each pair holds the core and its separate fume skin. The slag gouge stands alone.
const PAGES := {
	"projectile": [&"infernal/tell/projectile", &"infernal/tell/projectile/fume"],
	"hazard": [&"infernal/tell/hazard", &"infernal/tell/hazard/fume"],
	"cone": [&"infernal/tell/cone", &"infernal/tell/cone/fume"],
	"beam": [&"infernal/tell/beam", &"infernal/tell/beam/fume"],
	"flight": [&"infernal/flight", &"infernal/flight/fume"],
	"shaft": [&"infernal/shaft", &"infernal/shaft/fume"],
	"contact": [&"infernal/contact"],
	"rain": [&"infernal/rain", &"infernal/rain/fume"],
	"impact": [&"infernal/impact", &"infernal/impact/fume"],
}
# Full aperture in degrees, as booked by DemonFire.SPELLS on host and mirror.
const BREATH_PAGES := {50: [&"infernal/breath/50", &"infernal/breath/50/fume"]}
static var _canvas: PlaneMesh
static var _steady: Dictionary = {}

# UV2: per-form seed / motion. COLOR: packed anchor XZ, inner heat, reserved.
enum KilnPart { SAC, DROP, ASH, JET, SURGE, SLAG, BORE, THROAT, ROLL, STEAM }


static func _ink(at: Vector3, heat: float) -> Color:
	return Color(0.5 + at.x * 0.5, 0.5 + at.z * 0.5, heat, 1.0)


# A pressure sac, full at the toe and gathered towards a small, leaning neck.
# Three unequal swelling folds turn into broad flutes on the windward side.
# The frame vectors include their spans: a coal seed, an ash shred and an
# expanding cushion of gas have quite different aspect ratios and attitudes.
static func _sac(b: Atelier.Pen, toe: Vector3, spine: Vector3, wide: Vector3,
		deep: Vector3, lean: Vector3, seed: float, heat: float, skin: KilnPart = KilnPart.SAC) -> void:
	var rings: Array[PackedVector3Array] = []
	var small := wide.length_squared() < 0.017
	var steps := 4 if small else 8
	var sides := 8 if small else 12
	for j in steps + 1:
		var t := float(j) / steps
		var belly := pow(maxf(sin(PI * pow(t, 0.78)), 0.0), 0.62) * (1.13 - 0.45 * t)
		belly = maxf(0.025, belly)
		var at := toe + spine * t + lean * (0.15 * sin(TAU * t) + t * t)
		var ring := PackedVector3Array()
		for k in sides:
			var a := TAU * k / sides
			var curl := a + 1.2 * t + seed * 7.3
			var lobe := 1.0 + 0.19 * cos(3.0 * curl + 0.7 * sin(a - t * 5.0)) + 0.11 * cos(2.0 * a - t * 6.2 + seed)
			var shoulder := belly * (0.07 * sin(2.0 * curl) + 0.035 * sin(5.0 * curl))
			ring.append(at + (wide * cos(a) + deep * sin(a)) * belly * lobe + spine * shoulder)
		rings.append(ring)
	b.loft(rings, _ink(toe, heat), Vector2(seed, skin))


static func _pod(b: Atelier.Pen, key: String, fume: bool) -> void:
	var flying := key == "flight"
	var toe := Vector3.UP * (0.34 if flying else -0.33)
	var spine := Vector3.DOWN * (1.03 if flying else -0.70)
	if fume:
		_sac(b, toe - spine * 0.015, spine * 1.18, Vector3.RIGHT * 0.34, Vector3.BACK * 0.29,
			Vector3(0.16, 0.02, -0.11), 0.34, 0.38)
		if flying:
			for i in 3:
				var seed := 0.21 + 0.33 * i
				var at := Vector3(0.07 * sin(i * 3.5), -0.45 - 0.23 * i, 0.06 * cos(i * 2.1))
				_cloud(b, at, Vector3(0.18 - 0.026 * i, 0.26, 0.19 - 0.024 * i), seed, 0.32, KilnPart.SAC)
		return
	_sac(b, toe, spine, Vector3.RIGHT * 0.25, Vector3.BACK * 0.24, Vector3(0.09, 0, -0.11), 0.43, 0.88)
	# The ash mantle engulfs one shoulder rather than uniformly icing the coal.
	_sac(b, toe + spine * 0.11 + Vector3.LEFT * 0.11, spine * 0.67, Vector3.RIGHT * 0.18,
		Vector3.BACK * 0.23, Vector3(0.09, 0.06, 0.12), 0.14, 0.31)


static func _gather(b: Atelier.Pen, key: String, fume: bool) -> void:
	if key == "projectile" or key == "flight":
		_pod(b, key, fume)
		return
	var swell := 1.29 if fume else 1.0
	if key == "hazard":
		# Pendant blisters underneath one overhanging shelf, not rising sparks.
		_sac(b, Vector3(-0.31, 0.26, 0), Vector3(0.70, 0.12, 0.03), Vector3.UP * 0.18 * swell,
			Vector3.BACK * 0.25 * swell, Vector3(0, 0.05, -0.09), 0.26, 0.48)
		if not fume:
			for i in 3:
				var toe := Vector3(i * 0.19 - 0.19, -0.11 - 0.16 * sin(i), sin(i * 3.7) * 0.11)
				_sac(b, toe, Vector3.UP * (0.40 + 0.11 * sin(i)), Vector3.RIGHT * 0.12,
					Vector3.BACK * 0.14, Vector3.LEFT * 0.04, 0.15 + i * 0.24, 0.8)
	elif key == "cone":
		# Inhalation: two cheeks swell to either side of the breath socket.
		for sign_x: float in [-1.0, 1.0]:
			var cheek := Vector3(sign_x * 0.15, -0.07, 0.11)
			_sac(b, cheek, Vector3(0, 0.10, -0.46), Vector3.RIGHT * 0.14 * swell,
				Vector3.UP * 0.17 * swell, Vector3(-sign_x * 0.09, 0.06, -0.09), 0.5 + sign_x * 0.23, 0.69)
	else:
		_sac(b, Vector3.DOWN * 0.24, Vector3.UP * 0.57, Vector3.RIGHT * 0.21 * swell,
			Vector3.BACK * 0.19 * swell, Vector3(-0.05, 0.02, 0.08), 0.35, 0.85)


# Rounded parcels, not flames tapered to a point. The two rings at the poles
# are tiny rather than singular so the loft has useful normals at every view.
static func _cloud(b: Atelier.Pen, centre: Vector3, span: Vector3, seed: float, heat: float, part: KilnPart) -> void:
	var rings: Array[PackedVector3Array] = []
	var steps := 4 if part == KilnPart.STEAM else 6
	var sides := 8 if part == KilnPart.STEAM else 10
	for j in steps + 1:
		var lat := lerpf(-1.55, 1.55, float(j) / steps)
		var ring := PackedVector3Array()
		for k in sides:
			var a := k * TAU / sides
			var n := Vector3(cos(lat) * cos(a), sin(lat), cos(lat) * sin(a))
			var fold := 1.0 + 0.12 * sin(n.x * 4.2 + seed * 12.0) * cos(n.y * 4.8 - n.z * 2.3)
			ring.append(centre + n * span * fold)
		rings.append(ring)
	b.loft(rings, _ink(centre, heat), Vector2(seed, part))


static func _entrained(b: Atelier.Pen, half_arc: float) -> void:
	# The farthest stations get the broadest rolls. Keep their lateral room
	# proportional to aperture and leave the terrain outside the cone clear.
	const STATIONS := 9
	for i in STATIONS:
		var seed := fposmod(0.17 + i * 0.618034, 1.0)
		var reach := 0.12 + 0.75 * (i + 0.5) / STATIONS
		var room := sin(half_arc) * reach
		var centre := Vector3(room * (seed - 0.5) * 0.96, lerpf(1.11, 0.73, reach), -reach)
		_cloud(b, centre, Vector3(room * 0.38, 0.14 + 0.36 * reach, 0.07 + 0.06 * reach),
			seed, 0.39 + 0.26 * seed, KilnPart.ROLL)


# Continuous hot throat inside the separate rolls of advected smoke.
static func _jet(b: Atelier.Pen, half_arc: float) -> void:
	var rings: Array[PackedVector3Array] = []
	var seed := 0.4
	for j in 19:
		var t := j / 18.0
		var r := 0.021 + 0.95 * t
		var z_height := lerpf(1.12, 0.47, smoothstep(0.10, 0.85, t))
		var body := 0.18 + 0.81 * pow(maxf(0.0, sin(PI * t)), 0.53)
		var ring := PackedVector3Array()
		for k in 12:
			var a := TAU * k / 12.0
			var roll := 1.0 + 0.18 * cos(a * 3.0 + 7.8 * t + seed) + 0.12 * sin(t * 25.0 - 1.8 * sin(a) + seed * 7.0)
			var angle := (sin(a) * 0.42 * body * roll + 0.06 * sin(t * 6.0)) * half_arc
			angle = clampf(angle, -half_arc, half_arc)
			var h := z_height + cos(a) * (0.12 + 0.24 * t) * body * roll
			ring.append(Vector3(r * sin(angle), h, -r * cos(angle)))
		rings.append(ring)
	b.loft(rings, _ink(Vector3.ZERO, 0.85), Vector2(seed, KilnPart.JET))


static func _rain(b: Atelier.Pen, fume: bool) -> void:
	const COLUMNS := 12
	for i in COLUMNS:
		var seed := fposmod(0.13 + i * 0.618034, 1.0)
		var rad := Vector3(cos(i * 2.40), 0, sin(i * 2.40))
		var tangent := Vector3(-rad.z, 0, rad.x)
		var station := rad * (sqrt((i + 0.42) / COLUMNS) * 0.85)
		var size := 0.035 + seed * 0.025
		if fume:
			# Short exhalation of steam at the same station and on the same
			# clock as its pellet. Nothing smokes there before touchdown.
			_cloud(b, station + Vector3.UP * 0.17, Vector3(size * 1.8, 0.14, size * 1.6),
				seed, 0.44, KilnPart.STEAM)
		else:
			_sac(b, station, Vector3.UP * (0.19 + 0.09 * seed), rad * size,
				tangent * size * 0.84, Vector3.ZERO, seed, 0.97, KilnPart.DROP)
			_sac(b, station + Vector3.UP * 0.08, Vector3.UP * (0.34 + seed * 0.19),
				rad * size * 0.52, tangent * size * 0.48, tangent * 0.014, seed, 0.61, KilnPart.ASH)


static func _surge(b: Atelier.Pen, fume: bool) -> void:
	# A blister boils off a single contact, with one dense upwind shoulder
	# and smaller eddies. There is no crown of evenly spaced radial spikes.
	var count := 8 if fume else 5
	for i in count:
		var seed := fposmod(0.19 + i * 0.618034 + (0.27 if fume else 0.0), 1.0)
		var angle := i * 2.40 + (1.7 if fume else 0.0)
		var radius := sqrt(i / float(count)) * (0.62 if fume else 0.44)
		var centre := Vector3(cos(angle) * radius, 0.26 + 0.18 * seed, sin(angle) * radius)
		var broad := 0.23 + 0.13 * seed
		_cloud(b, centre, Vector3(broad, centre.y * 0.83, broad * (0.76 + 0.18 * seed)),
			seed, 0.50 if fume else 0.89, KilnPart.SURGE)


static func _ray_skin(b: Atelier.Pen, fume: bool) -> void:
	var rings: Array[PackedVector3Array] = []
	for j in 25:
		var t := j / 24.0
		var ring := PackedVector3Array()
		var size := (0.24 + 0.08 * smoothstep(0.0, 0.18, t) + 0.033 * sin(t * 22.0)) * (1.21 if fume else 0.47)
		size *= 1.0 - 0.70 * smoothstep(0.95, 1.0, t)
		for k in 12:
			var a := TAU * k / 12.0
			var folds := 0.90 + 0.18 * cos(3.0 * a - 7.3 * t) + 0.12 * sin(2.0 * a + t * 22.0)
			ring.append(Vector3(size * cos(a) * folds + 0.04 * sin(t * 18.0), t,
				size * 0.79 * sin(a) * folds + 0.055 * sin(t * 13.0)))
		rings.append(ring)
	b.loft(rings, _ink(Vector3.ZERO, 0.86), Vector2(0.35, KilnPart.BORE))


static func _gouge(b: Atelier.Pen) -> void:
	# Cross-section of a furrow cut in rock: two broken, upthrust banks,
	# a recessed glassy gutter and a buried underside, not a disc on the wall.
	var section := [Vector2(-1, -0.03), Vector2(-0.79, 0.045), Vector2(-0.55, 0.14),
		Vector2(-0.38, 0.063), Vector2(-0.20, 0.025), Vector2(0.26, 0.027),
		Vector2(0.47, 0.13), Vector2(0.70, 0.082), Vector2(1.0, -0.015), Vector2(0, -0.05)]
	var rings: Array[PackedVector3Array] = []
	for i in 15:
		var t := i / 14.0
		var cut := 0.08 + 0.92 * pow(maxf(0.0, sin(PI * t)), 0.65)
		var ring := PackedVector3Array()
		for v: Vector2 in section:
			var chip := 1.0 + 0.23 * sin(i * 2.37 + v.x * 1.7)
			ring.append(Vector3(0.39 * v.x * cut * chip + 0.052 * sin(t * 5.0),
				v.y * cut * chip, (t - 0.5) * 1.08))
		rings.append(ring)
	b.loft(rings, _ink(Vector3.ZERO, 0.22), Vector2(0.15, KilnPart.SLAG))
	_sac(b, Vector3(0.023, 0.037, -0.42), Vector3(0, 0.0, 0.81), Vector3.RIGHT * 0.122,
		Vector3.UP * 0.059, Vector3(0.03, 0.013, 0.011), 0.32, 1.0, KilnPart.SLAG)


static func _page(key: String, fume := false, half_arc := 0.0) -> ArrayMesh:
	if key == "breath":
		return Atelier.mesh(BREATH_PAGES[roundi(rad_to_deg(half_arc) * 2.0)][int(fume)])
	return Atelier.mesh(PAGES[key][int(fume)])


static func _draw(b: Atelier.Pen, key: String, fume: bool, half_arc: float) -> void:
	match key:
		"breath":
			# A compact, dark cuff of entrained grit stays at the mouth while
			# the hot centre outruns it. Its root sits inside the foot slack.
			var girth := 0.024 if fume else 0.019
			_sac(b, Vector3(0, 1.09, -0.006), Vector3(0, 0.06, -0.106), Vector3.RIGHT * girth,
				Vector3.UP * (girth * 8.0), Vector3(0.004, 0.033, -0.016), 0.17, 0.46, KilnPart.THROAT)
			if fume:
				_entrained(b, half_arc)
			else:
				_jet(b, half_arc)
		"rain": _rain(b, fume)
		"impact": _surge(b, fume)
		"shaft": _ray_skin(b, fume)
		"contact": _gouge(b)
		_: _gather(b, key, fume)


static func _paint(shader: Shader) -> ShaderMaterial:
	var paint := ShaderMaterial.new()
	paint.shader = shader
	# Set explicit values before tween_property: headless authority has no
	# renderer to reflect the shader's default uniforms into the material.
	paint.set_shader_parameter(&"phase", 0.0)
	paint.set_shader_parameter(&"strength", 1.0)
	return paint


static func _lay(parent: Node3D, title: String, page: Mesh, paint: ShaderMaterial) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = title
	node.mesh = page
	node.material_override = paint
	node.custom_aabb = page.get_aabb().grow(0.24)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	return node


static func _axis(direction: Vector3) -> Basis:
	return Basis(Quaternion(Vector3.UP, direction.normalized())) if direction.length_squared() > 0.000001 else Basis.IDENTITY


static func _flat(direction: Vector3) -> Basis:
	var d := Vector3(direction.x, 0, direction.z)
	return Basis.looking_at(d.normalized(), Vector3.UP) if d.length_squared() > 0.000001 else Basis.IDENTITY


static func _still(shader: Shader, stage: StringName, outer := false) -> ShaderMaterial:
	if not _steady.has(stage):
		var paint := _paint(shader)
		paint.set_shader_parameter("mantle", outer)
		_steady[stage] = paint
	return _steady[stage]


static func missile(parent: Node3D, velocity: Vector3) -> void:
	var coal := _lay(parent, "HangingCoal", _page("flight"), _still(PAINT, &"coal"))
	_lay(coal, "SulphurVapour", _page("flight", true), _still(FUME, &"coal_wake", true))
	coal.global_basis = _axis(velocity)


# Local +Y spans exactly [0,1]; the existing line owner sizes it to the clip
# and scales its cross-section by radius / 0.55. No contact on an open ray.
static func ray(parent: Node3D) -> MeshInstance3D:
	var core := _lay(parent, "BrimstoneBore", _page("shaft"), _still(FUME, &"plasma"))
	_lay(core, "IonSheath", _page("shaft", true), _still(FUME, &"plasma_sheath", true))
	core.visible = false
	return core


static func ray_contact(parent: Node3D) -> MeshInstance3D:
	return _lay(parent, "SlagFurrow", _page("contact"), _still(PAINT, &"slag"))


# The shared two-triangle canvas is cropped to the shape's local metre bounds.
# Paint gets the same coordinates as the transform, so it never draws a halo
# on the safe side. All floor paint sorts below the fire and above opaque rock.
static func _canvas_mesh() -> PlaneMesh:
	if _canvas == null:
		_canvas = PlaneMesh.new()
		_canvas.size = Vector2(2, 2)
	return _canvas


static func _floor(parent: Node3D, at: Vector3, basis: Basis, radius: float, paint: ShaderMaterial, arc := -1.0) -> void:
	var extent := Vector2.ONE * radius
	var centre_z := 0.0
	if arc >= 0.0:
		var slack := minf(radius, 0.35) # in_cone includes the caster's feet.
		var rear := maxf(slack, -radius * cos(arc))
		extent = Vector2(maxf(slack, radius * sin(minf(PI * 0.5, arc))), (radius + rear) * 0.5)
		centre_z = rear - extent.y
		paint.set_shader_parameter("sector", true)
		paint.set_shader_parameter("side_normal", Vector2(cos(arc), sin(arc)))
	paint.set_shader_parameter("extent", extent)
	paint.set_shader_parameter("centre_z", centre_z)
	paint.set_shader_parameter("radius", radius)
	var ground := _lay(parent, "VfxDecal", _canvas_mesh(), paint)
	var frame := basis * Basis.from_scale(Vector3(extent.x, 1, extent.y))
	ground.global_transform = Transform3D(frame, at + basis.z * centre_z + Vector3.UP * 0.043)


# A begin receipt has a locked target, NOT the release socket or solved wall
# contact. Only project the present socket's world-clipped line. One physics
# read (also safe for network receipts outside a physics tick), no live aim,
# hit effects, damage callback or ownership of the actual beam.
class BeamStencil extends MeshInstance3D:
	var socket: Vector3
	var endpoint: Vector3
	var floor_y: float
	var half_width: float

	func _physics_process(_delta: float) -> void:
		set_physics_process(false)
		var query := PhysicsRayQueryParameters3D.create(socket, endpoint, 1)
		query.hit_from_inside = true
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		var stop: Vector3 = hit.get("position", endpoint)
		var along := Vector3(stop.x - socket.x, 0.0, stop.z - socket.z)
		var half_length := along.length() * 0.5
		if half_length < 0.001: return
		var paint := material_override as ShaderMaterial
		paint.set_shader_parameter("extent", Vector2(half_width, half_length))
		var frame := Basis.looking_at(along.normalized(), Vector3.UP) * Basis.from_scale(Vector3(half_width, 1, half_length))
		global_transform = Transform3D(frame, Vector3(socket.x, floor_y + 0.043, socket.z) + along * 0.5)
		visible = true


static func _beam_floor(root: Node3D, feet: Vector3, target: Vector3, row: Dictionary, paint: ShaderMaterial) -> void:
	var socket := root.global_position
	if not target.is_finite() or socket.is_equal_approx(target): return
	var guide := BeamStencil.new()
	guide.name = "VfxDecal"
	guide.mesh = _canvas_mesh()
	guide.material_override = paint
	guide.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	guide.socket = socket
	guide.endpoint = socket + socket.direction_to(target) * float(row.range)
	guide.floor_y = feet.y
	# The wound checks body centres against the beam plus 0.5 m of flesh
	# (DemonFire.LINE_BODY_SLACK); chalk marks where a *body* can leave.
	guide.half_width = float(row.radius) + 0.5
	guide.visible = false
	paint.set_shader_parameter("lane", true)
	root.add_child(guide)


static func _phase(tween: Tween, paint: ShaderMaterial, seconds: float) -> void:
	tween.tween_property(paint, "shader_parameter/phase", 1.0, seconds).from(0.0)


static func tell(root: Node3D, row: Dictionary, seconds: float, feet: Vector3, forward: Vector3, target: Vector3, age: float = 0.0) -> void:
	var shape := str(row.get("shape", "projectile"))
	var wash := _paint(PAINT)
	var haze := _paint(FUME)
	haze.set_shader_parameter("mantle", true)
	for layer: ShaderMaterial in [wash, haze]: layer.set_shader_parameter("gather", true)
	var hand := _lay(root, "GatheringBrimstone", _page(shape), wash)
	_lay(hand, "Murk", _page(shape, true), haze)
	if shape == "cone": hand.global_basis = _flat(forward)
	elif shape == "beam": hand.global_basis = _axis(forward)
	else: hand.global_basis = Basis.IDENTITY # Rain and the hanging pod weigh downwards.
	# A single coal light makes the paint spill on the hand and armour, without
	# a billboard flare over the body. No shadows or repeated sound emitters.
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(0.74, 0.67, 0.31)
	lamp.light_energy = 0.18
	lamp.omni_range = 3.4
	root.add_child(lamp)
	var ash := _paint(EARTH)
	ash.set_shader_parameter("tell", true)
	ash.render_priority = -1 # Charging marks remain readable over a live bed.
	var radius := float(row.get("radius", 1.0))
	if shape == "beam":
		if feet.is_finite(): _beam_floor(root, feet, target, row, ash)
	elif shape == "cone":
		if feet.is_finite():
			var arc := -1.0 # No flat heading: in_cone covers the full disc.
			if Vector2(forward.x, forward.z).length_squared() >= 0.000001:
				arc = deg_to_rad(clampf(float(row.get("arc_degrees", 50.0)), 0.0, 360.0)) * 0.5
			_floor(root, feet, _flat(forward), radius, ash, arc)
	elif target.is_finite():
		_floor(root, target, Basis.IDENTITY, radius, ash)
	var t := root.create_tween().set_parallel(true)
	_phase(t, wash, seconds)
	_phase(t, haze, seconds)
	_phase(t, ash, seconds)
	t.tween_property(lamp, "light_energy", 0.85, seconds).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.chain().tween_callback(root.queue_free)
	if age > 0.0:
		t.custom_step(age)


static func _field(root: Node3D, at: Vector3, basis: Basis, radius: float, key: String, half_arc: float = 0.0) -> Array[ShaderMaterial]:
	var paints: Array[ShaderMaterial] = []
	for fume: bool in [false, true]:
		var gas := fume or key != "rain"
		var paint := _paint(FUME if gas else PAINT)
		paint.set_shader_parameter("mantle", fume)
		if key == "breath": paint.set_shader_parameter("spread_slope", tan(half_arc))
		if key == "rain": paint.set_shader_parameter("column_offset", fposmod(at.x * 0.37 + at.z * 0.13, 1.0))
		paint.set_shader_parameter("reference_width", 7.0 if key == "breath" else (2.6 if key == "rain" else 1.6))
		paints.append(paint)
		var skin := _lay(root, "DriftingSulphur" if fume else "IncandescentCore", _page(key, fume, half_arc), paint)
		skin.global_transform = Transform3D(basis * Basis.from_scale(Vector3(radius, 1, radius)), at)
		skin.custom_aabb = AABB(Vector3(-1.04, -0.1, -1.04), Vector3(2.08, 4.20, 2.08))
	if key == "rain":
		# First tick is immediate: the hot bed is live even before drops land.
		var earth := _paint(EARTH)
		earth.render_priority = -2
		_floor(root, at, basis, radius, earth)
		paints.append(earth)
	return paints


static func patch(root: Node3D, radius: float) -> Array[ShaderMaterial]:
	var paints := _field(root, root.global_position, Basis.IDENTITY, radius, "rain")
	# Let only newly born drops into the first shower, not a whole sky of
	# partially fallen rain. After one cycle there is no CPU weather clock.
	var opening := root.create_tween().set_parallel(true)
	for i in 2:
		paints[i].set_shader_parameter("first_shower", 0.0)
		opening.tween_property(paints[i], "shader_parameter/first_shower", 1.0, 1.5).from(0.0)
	return paints


## A breath spreads down its heading; an impact spreads across its contact plane (+Y out).
static func release(parent: Node3D, at: Vector3, axis: Vector3, radius: float, arc_degrees: float = 0.0, age: float = 0.0) -> Node3D:
	var seconds := 0.58 if arc_degrees > 0.0 else 0.52
	if age >= seconds:
		return null
	var root := Node3D.new()
	parent.add_child(root)
	root.global_position = at
	var cone := arc_degrees > 0.0
	var basis := _flat(axis) if cone else _axis(axis)
	var paints := _field(root, at, basis, radius, "breath" if cone else "impact", deg_to_rad(arc_degrees) * 0.5)
	var t := root.create_tween().set_parallel(true)
	for ink in paints:
		_phase(t, ink, seconds)
	t.chain().tween_callback(root.queue_free)
	if age > 0.0:
		t.custom_step(age)
	return root
