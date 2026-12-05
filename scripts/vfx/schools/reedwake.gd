extends RefCounted
## Displaced water on the held shaft: a loaded seam on takeoff, then two
## banks split by the point. The cast supplies heading; no flight or hit proxy.
const Atelier = preload("res://scripts/vfx/atelier.gd")
const Socket = preload("res://scripts/vfx/weapon_impression.gd")
const Water = preload("res://scripts/vfx/schools/reedwake.gdshader")

static func cue(parent: Node3D, rig: Node3D, definition: Dictionary, cue_name: String,
		_index: int, forward: Vector3, _aim: Vector3) -> void:
	if cue_name not in ["dash", "arc"] or not is_instance_valid(parent) or not is_instance_valid(rig):
		return
	var loaded := cue_name == "dash"
	var at := Socket.blade_frame(rig, forward)
	var heading := -at.basis.z
	var blade := Socket.blade_tip(rig, forward) - at.origin
	if not rig.has_method(&"get_blade_tip") or blade.length_squared() < .0001:
		at.origin = rig.global_position + at.basis * Vector3(.25, 1.10, -.16)
		blade = heading * 1.30
	var shaft := blade.normalized()
	var across := at.basis.x.slide(shaft)
	if across.length_squared() < .04: across = at.basis.y.slide(shaft)
	across = across.normalized()
	at.basis = Basis(across, across.cross(shaft), -shaft)
	var span := minf(blade.length(), 1.65)
	var paint := ShaderMaterial.new()
	paint.shader = Water
	paint.set_shader_parameter(&"loaded", loaded)
	paint.set_shader_parameter(&"shaft_length", span)
	paint.set_shader_parameter(&"cast_axis", at.basis.transposed() * heading)
	var wake := Impression.new()
	wake.mesh = Atelier.mesh(&"reedwake/intake" if loaded else &"reedwake/parting", _banks.bind(loaded))
	wake.paint = paint
	wake.material_override = paint
	wake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wake.custom_aabb = AABB(Vector3(-.6,-.57,-span-.43), Vector3(1.2,1.14,span+.63))
	wake.life = clampf(float(definition.get("travel_seconds", .20)), .05, .32) if loaded else .39
	if loaded:
		# Follow actual body displacement only. The proxy is a receipt, not
		# a steel socket to chase on an interpolating replica.
		wake.body = rig.get_meta(&"sign_source_rig", rig) as Node3D
		if is_instance_valid(wake.body): wake.start = wake.body.global_position
	parent.add_child(wake)
	wake.global_transform = at
	wake.origin = at.origin

class Impression extends MeshInstance3D:
	var body: Node3D
	var origin: Vector3
	var start: Vector3
	var paint: ShaderMaterial
	var life: float
	var age := 0.0

	func _process(delta: float) -> void:
		age += delta
		if age >= life:
			queue_free()
			return
		if is_instance_valid(body): global_position = origin + (body.global_position - start)
		paint.set_shader_parameter(&"phase", age / life)

# Model XY is in metres; -Z is a fraction of the fitted shaft. Asymmetric
# crests leave a slit down the steel from both the side and the shoulder.
static func _sheet(t: float, s: float, side: float, loaded: bool) -> Vector3:
	var bow := sin(PI * pow(t, .82))
	var lip := sin(PI * s * .81)
	var x := .021 + bow * (.073 + s * (.128 + .023 * sin(7.0*t + side)))
	var y := -.014 + bow * (.019 + lip * (.121 + .046*side) - .05*s*s)
	if loaded:
		return Vector3(side * x * .69, y * .74, -lerpf(.05,.79,t))
	return Vector3(side * x, y, -lerpf(.035,.992,t))

static func _banks(pen, loaded: bool) -> void:
	const SPANS := 16
	for side: float in [-1.0, 1.0]:
		for i in SPANS:
			var a := float(i) / SPANS
			var b := float(i + 1) / SPANS
			for j in 3:
				var l := float(j) / 3.0
				var r := float(j + 1) / 3.0
				pen.quad(_sheet(a,l,side,loaded), _sheet(b,l,side,loaded),
					_sheet(b,r,side,loaded), _sheet(a,r,side,loaded), Color.WHITE, Vector2(0,l))
		for n in (2 if loaded else 3):
			_reed(pen, side, n, loaded)
		if not loaded:
			# Two arms, not a missile head. Keep a notch of air at the apex.
			var foam := PackedVector3Array([Vector3(.029*side,.036,-.994),
				Vector3(.071*side,.064,-.955),Vector3(.13*side,.10,-.90),
				Vector3(.178*side,.113,-.833),Vector3(.213*side,.095,-.76)])
			pen.ribbon(foam,PackedFloat32Array([.012,.037,.044,.027,.002]),
				Vector3(0,1,.4).normalized(),Color.WHITE,Vector2(3,side))

# Lanceolate leaves with a raised copper midrib. Their staggered free ends
# bend back toward the ferrule, rather than surrounding the shaft in a tube.
static func _reed(pen, side: float, n: int, loaded: bool) -> void:
	var rings: Array[PackedVector3Array] = []
	var spine := PackedVector3Array()
	var radii := PackedFloat32Array()
	var root := .40 + n * .26 + .02 * side
	for i in 9:
		var u := i / 8.0
		var width := .0015 + .033 * sin(PI * pow(u,.83))
		var x := .032 + .033*n + (.077 + .029*n)*u + .101*sin(PI*u*.91)
		var mid := Vector3(side * x, .023 + (.10 + .031*n + .024*side)*u + .059*sin(PI*u),
			-(root - (.31 + .046*n)*u))
		if loaded:
			mid *= Vector3(.69,.70,.84)
		var edge := Vector3(side * width, -.36 * width, .01 * width)
		var keel := Vector3(0, .49 * width, 0)
		rings.append(PackedVector3Array([mid - edge, mid + keel, mid + edge, mid - keel]))
		spine.append(mid + keel)
		radii.append(.0013 + .0055*(1.0-u))
	pen.loft(rings,Color.WHITE,Vector2(1,n))
	pen.tube(spine,radii,5,Color.WHITE,Vector2(2,n))
