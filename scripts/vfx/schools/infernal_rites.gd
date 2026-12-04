extends RefCounted
## The Hollow's sulphur kiln. Closed skins and cooling clinker are cached;
## the warning, expansion and extinction clocks belong to the performed rite.

const Atelier := preload("res://scripts/vfx/atelier.gd")
const PAINT := preload("res://scripts/vfx/schools/infernal_rites.gdshader")
const EARTH := preload("res://scripts/vfx/schools/infernal_rites_floor.gdshader")
const FUME := preload("res://scripts/vfx/schools/infernal_rites_fume.gdshader")
static var _pages: Dictionary = {}
static var _canvas: PlaneMesh
static var _steady: Dictionary = {}

# UV2: per-form seed / motion. COLOR: packed anchor XZ, inner heat, reserved.
enum KilnPart { SAC, DROP, ASH, JET, SURGE, SLAG, BORE, THROAT }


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
	var steps := 7 if small else 12
	var sides := 10 if small else 16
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


# A contiguous jet of entrained soot. Work in angular coordinates so even
# the sides of a roll stop inside the solved aperture. Height stays in metres.
static func _jet(b: Atelier.Pen, half_arc: float, lane: float, fume: bool) -> void:
	var rings: Array[PackedVector3Array] = []
	var seed := 0.4 + 0.36 * lane
	var side := absf(lane)
	for j in 29:
		var t := j / 28.0
		var r := (0.021 + 0.95 * t) * (1.0 - 0.09 * side)
		var z_height := lerpf(1.12, 0.47 + side * 0.17, smoothstep(0.10, 0.85, t))
		var body := 0.18 + 0.81 * pow(maxf(0.0, sin(PI * t)), 0.53)
		var ring := PackedVector3Array()
		for k in 16:
			var a := TAU * k / 16.0
			var roll := 1.0 + 0.18 * cos(a * 3.0 + 7.8 * t + seed) + 0.12 * sin(t * 25.0 - 1.8 * sin(a) + seed * 7.0)
			var spread := (0.58 if fume else 0.42) * body
			var angle := (lane * 0.57 + sin(a) * spread * roll + 0.06 * sin(t * 6.0)) * half_arc
			angle = clampf(angle, -half_arc, half_arc)
			var h := z_height + cos(a) * (0.12 + 0.24 * t) * body * roll * (1.27 if fume else 1.0)
			ring.append(Vector3(r * sin(angle), h, -r * cos(angle)))
		rings.append(ring)
	b.loft(rings, _ink(Vector3.ZERO, 0.85 - side * 0.37), Vector2(seed, KilnPart.JET))


static func _rain(b: Atelier.Pen, fume: bool) -> void:
	for i in 11:
		var seed := fposmod(0.12 + i * 0.382, 1.0)
		var rad := Vector3(cos(i * 2.40), 0, sin(i * 2.40))
		var tangent := Vector3(-rad.z, 0, rad.x)
		var station := rad * (sqrt((i + 0.42) / 11.0) * 0.82)
		var size := 0.074 + seed * 0.052
		if fume:
			# A lingering updraft at a few stations, never a veil over the field.
			if i % 2 == 0:
				_sac(b, station + Vector3.UP * 0.04, Vector3.UP * (0.65 + seed * 0.44), tangent * size * 1.3,
					rad * size, tangent * 0.063 + rad * 0.051, seed, 0.54)
			continue
		_sac(b, station, Vector3.UP * (0.22 + seed * 0.22), rad * size, tangent * size * 0.91,
			tangent * 0.034, seed, 0.77)
		# A hot inner pellet and its tall ash rat-tail share one descent clock.
		_sac(b, station + Vector3.UP * 0.02, Vector3.UP * 0.30, rad * size * 0.63,
			tangent * size * 0.71, tangent * 0.011, seed, 0.95, KilnPart.DROP)
		_sac(b, station + rad * 0.019 + Vector3.UP * 0.11, Vector3.UP * (0.45 + seed * 0.29),
			rad * size * 0.44, tangent * size * 0.42, tangent * 0.020, seed, 0.32, KilnPart.ASH)


static func _surge(b: Atelier.Pen, fume: bool) -> void:
	# A pressure blister collapses outwards; its vented side lifts later.
	for i in (3 if fume else 6):
		var a := i * 2.40
		var rad := Vector3(cos(a), 0, sin(a))
		var tangent := Vector3(-rad.z, 0, rad.x)
		var seed := fposmod(i * 0.38 + 0.18, 1.0)
		var toe := rad * (0.19 + 0.1 * seed) + Vector3.UP * 0.14
		_sac(b, toe, rad * (0.49 + 0.13 * seed) + Vector3.UP * (0.46 + seed * 0.39),
			tangent * (0.30 if fume else 0.23), Vector3.UP * (0.36 if fume else 0.27),
			tangent * 0.11 + Vector3.UP * 0.19, seed, 0.82 - 0.30 * seed, KilnPart.SURGE)


static func _ray_skin(b: Atelier.Pen, fume: bool) -> void:
	var rings: Array[PackedVector3Array] = []
	for j in 49:
		var t := j / 48.0
		var ring := PackedVector3Array()
		var size := (0.20 + 0.12 * smoothstep(0.0, 0.18, t) + 0.033 * sin(t * 22.0)) * (1.27 if fume else 1.0)
		size *= 1.0 - 0.83 * smoothstep(0.93, 1.0, t)
		for k in 16:
			var a := TAU * k / 16.0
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
	var cache_key := "%s/%s/%s" % [key, fume, half_arc]
	if not _pages.has(cache_key):
		var b := Atelier.Pen.new()
		match key:
			"breath":
				# A compact, dark cuff of entrained grit stays at the mouth while
				# the hot centre outruns it. Its root sits inside the foot slack.
				var girth := 0.024 if fume else 0.019
				_sac(b, Vector3(0, 1.09, -0.006), Vector3(0, 0.06, -0.106), Vector3.RIGHT * girth,
					Vector3.UP * (girth * 8.0), Vector3(0.004, 0.033, -0.016), 0.17, 0.46, KilnPart.THROAT)
				if not fume: _jet(b, half_arc, 0, false)
				_jet(b, half_arc, -0.84, fume)
				_jet(b, half_arc, 0.9, fume)
			"rain": _rain(b, fume)
			"impact": _surge(b, fume)
			"shaft": _ray_skin(b, fume)
			"contact": _gouge(b)
			_: _gather(b, key, fume)
		_pages[cache_key] = b.finish()
	return _pages[cache_key]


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


static func _still(shader: Shader) -> ShaderMaterial:
	if not _steady.has(shader): _steady[shader] = _paint(shader)
	return _steady[shader]


static func _steady_skin(parent: Node3D, key: String, title: String) -> MeshInstance3D:
	var core := _lay(parent, title, _page(key), _still(PAINT))
	_lay(core, "SulphurVapour", _page(key, true), _still(FUME))
	return core


static func missile(parent: Node3D, velocity: Vector3) -> void:
	_steady_skin(parent, "flight", "HangingCoal").global_basis = _axis(velocity)


# Local +Y spans exactly [0,1]; the existing line owner sizes it to the clip
# and scales its cross-section by radius / 0.55. No contact on an open ray.
static func ray(parent: Node3D) -> MeshInstance3D:
	var core := _steady_skin(parent, "shaft", "BrimstoneBore")
	core.visible = false
	return core


static func ray_contact(parent: Node3D) -> MeshInstance3D:
	return _lay(parent, "SlagFurrow", _page("contact"), _still(PAINT))


static func _floor(parent: Node3D, at: Vector3, basis: Basis, radius: float, paint: ShaderMaterial) -> void:
	if _canvas == null:
		_canvas = PlaneMesh.new()
		_canvas.size = Vector2(2, 2)
	var ground := _lay(parent, "VfxDecal", _canvas, paint)
	ground.global_transform = Transform3D(basis.scaled(Vector3(radius, 1, radius)), at + Vector3.UP * 0.043)


static func _phase(tween: Tween, paint: ShaderMaterial, seconds: float) -> void:
	tween.tween_property(paint, "shader_parameter/phase", 1.0, seconds).from(0.0)


static func tell(root: Node3D, row: Dictionary, seconds: float, feet: Vector3, forward: Vector3, target: Vector3, age: float = 0.0) -> void:
	var shape := str(row.get("shape", "projectile"))
	var wash := _paint(PAINT)
	var haze := _paint(FUME)
	for layer: ShaderMaterial in [wash, haze]: layer.set_shader_parameter("gather", true)
	var hand := _lay(root, "GatheringBrimstone", _page(shape), wash)
	_lay(hand, "Murk", _page(shape, true), haze)
	if shape == "cone": hand.global_basis = _flat(forward)
	elif shape == "beam": hand.global_basis = _axis(forward)
	else: hand.global_basis = Basis.IDENTITY # Rain and the hanging pod weigh downwards.
	# A single coal light makes the paint spill on the hand and armour, without
	# a billboard flare over the body. No shadows or repeated sound emitters.
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.54, 0.16)
	lamp.light_energy = 0.42
	lamp.omni_range = 3.4
	root.add_child(lamp)
	var ash := _paint(EARTH)
	ash.set_shader_parameter("tell", true)
	var radius := float(row.get("radius", 1.0))
	var mark := feet if shape in ["cone", "beam"] else target
	if shape == "cone":
		ash.set_shader_parameter("sector", true)
		ash.set_shader_parameter("half_arc", deg_to_rad(float(row.get("arc_degrees", 50.0))) * 0.5)
		ash.set_shader_parameter("foot_slack", 0.35 / maxf(radius, 0.001))
	if mark.is_finite():
		# Mark the beam's source only, never guess where its terrain clip lies.
		_floor(root, mark, _flat(forward), radius, ash)
	var t := root.create_tween().set_parallel(true)
	_phase(t, wash, seconds)
	_phase(t, haze, seconds)
	_phase(t, ash, seconds)
	t.tween_property(lamp, "light_energy", 1.9, seconds).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.chain().tween_callback(root.queue_free)
	if age > 0.0:
		t.custom_step(age)


static func _field(root: Node3D, at: Vector3, basis: Basis, radius: float, key: String, half_arc: float = 0.0) -> Array[ShaderMaterial]:
	var paints: Array[ShaderMaterial] = []
	for fume: bool in [false, true]:
		var paint := _paint(FUME if fume else PAINT)
		paint.set_shader_parameter("reference_width", 7.0 if key == "breath" else (2.6 if key == "rain" else 1.6))
		paints.append(paint)
		var skin := _lay(root, "DriftingSulphur" if fume else "IncandescentCore", _page(key, fume, half_arc), paint)
		skin.global_transform = Transform3D(basis * Basis.from_scale(Vector3(radius, 1, radius)), at)
		skin.custom_aabb = AABB(Vector3(-1.04, -0.1, -1.04), Vector3(2.08, 3.45, 2.08))
	if key == "rain":
		# Feet can still leave this live patch: retain a subdued, exact limit.
		var earth := _paint(EARTH)
		_floor(root, at, basis, radius, earth)
		paints.append(earth)
	return paints


static func patch(root: Node3D, radius: float) -> Array[ShaderMaterial]:
	return _field(root, root.global_position, Basis.IDENTITY, radius, "rain")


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
