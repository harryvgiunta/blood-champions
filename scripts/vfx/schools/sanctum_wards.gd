extends RefCounted
## All three forms are authored in metres about spine_03, not about the feet.
## The worn sculpture and the performed cue are two phases of the SAME material.

const Atelier = preload("res://scripts/vfx/atelier.gd")
const INK = preload("res://scripts/vfx/schools/sanctum_wards_ink.gdshader")
const SHALE = preload("res://scripts/vfx/schools/sanctum_wards_shale.gdshader")
const GLASS = preload("res://scripts/vfx/schools/sanctum_wards_glass.gdshader")
const BEATS := {"focus": 0.52, "stone_skin": 0.46, "energy_shield": 0.59}
const RISE := {"focus": 0.68, "stone_skin": 0.72, "energy_shield": 0.96}
const TAIL := {"focus": 0.64, "stone_skin": 0.49, "energy_shield": 0.37}
const CHEST_HEIGHT := 1.311


## Read the body's actual remaining time. A second ward timer here would
## let an extension or a late snapshot expire the art early.
class Worn extends MeshInstance3D:
	var body: Node
	var paint: ShaderMaterial
	var tail := 0.0
	var spent := 0.0

	func _process(delta: float) -> void:
		var left := float(body.get(&"ward_seconds"))
		if left >= tail and spent <= 0.0:
			return
		var target := clampf(1.0 - left / tail, 0.0, 1.0)
		# Ease snapshot steps, but never keep a mantle beyond the real hide.
		spent = move_toward(spent, target, 2.2 * delta / tail)
		paint.set_shader_parameter(&"spent", spent)


static func cue(parent: Node3D, rig: Node3D, definition: Dictionary, cue_name: String,
		_index: int, _forward: Vector3, _aim: Vector3) -> void:
	var id := str(definition.get("id", ""))
	if cue_name != "ward" or not BEATS.has(id) or not is_instance_valid(rig) or not is_instance_valid(parent):
		return
	var body := rig.get_meta(&"sign_source_rig", rig) as Node3D
	var chest := _socket(body)
	var worn: MeshInstance3D
	if chest != null:
		worn = chest.get_node_or_null(NodePath(id)) as MeshInstance3D
	if is_instance_valid(worn) and worn.is_visible_in_tree():
		_animate(worn, &"phase", BEATS[id])
		return
	# Cue-only lookbook, clone or a remote sample that precedes body state. A
	# brief impression, never a locally started ward. Keep the sampled origin.
	var mat := _material(id)
	mat.set_shader_parameter(&"impression", true)
	var at := rig.global_transform.translated_local(Vector3.UP * CHEST_HEIGHT)
	if chest != null:
		at = rig.global_transform * body.global_transform.affine_inverse() * chest.global_transform
		at.basis = at.basis.scaled(Vector3.ONE * float(body.call(&"body_scale")))
	var stamp := Atelier.flash(parent, at, _mesh(id), mat, BEATS[id])
	stamp.extra_cull_margin = 0.40


## The visibility token stays exactly where EnergyShield installed it. Use the
## rig's already solved quiver/chest socket, including turns, crouch and lean;
## there is no second pose sampler, no guessed upright body on a moving rig.
static func mantle(node: MeshInstance3D, id: String) -> void:
	if not is_instance_valid(node) or not BEATS.has(id):
		return
	var carrier := node.get_parent_node_3d()
	var rig := carrier.get_parent_node_3d() if carrier != null else null
	var chest := _socket(rig)
	var form := node
	if chest != null:
		form = Worn.new()
		form.name = id
		chest.add_child(form)
		node.tree_exiting.connect(form.queue_free, CONNECT_ONE_SHOT)
	else:
		form.position = Vector3.UP * CHEST_HEIGHT
	form.mesh = _mesh(id)
	form.material_override = _material(id)
	if form is Worn:
		var fitted := form as Worn
		fitted.body = rig.get_parent()
		fitted.paint = form.material_override as ShaderMaterial
		fitted.tail = TAIL[id]
	form.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	form.extra_cull_margin = 0.40
	var sync := _sync_visibility.bind(node, form, rig, id)
	node.visibility_changed.connect(sync)
	sync.call()


static func _socket(rig: Node3D) -> Node3D:
	if is_instance_valid(rig) and &"_chest" in rig and rig.has_method(&"body_scale"):
		return rig.get(&"_chest") as Node3D
	return null


static func _sync_visibility(token: MeshInstance3D, form: MeshInstance3D, rig: Node3D, id: String) -> void:
	if not is_instance_valid(form) or form.is_queued_for_deletion(): return
	var active := token.is_visible_in_tree()
	if form != token:
		form.visible = active
	if form is Worn:
		var fitted := form as Worn
		fitted.set_process(active and is_instance_valid(fitted.body) and &"ward_seconds" in fitted.body)
		if active:
			fitted.spent = 0.0
			fitted.paint.set_shader_parameter(&"spent", 0.0)
	if active:
		if form != token:
			form.scale = Vector3.ONE * float(rig.call(&"body_scale"))
		(form.material_override as ShaderMaterial).set_shader_parameter(&"phase", 1.0)
		_animate(form, &"rise", RISE[id])
	else:
		for key: StringName in [&"rise", &"phase"]:
			if form.has_meta(key):
				(form.get_meta(key) as Tween).kill()
				form.remove_meta(key)


static func _animate(form: MeshInstance3D, key: StringName, seconds: float) -> void:
	if form.has_meta(key):
		(form.get_meta(key) as Tween).kill()
	var material := form.material_override as ShaderMaterial
	material.set_shader_parameter(key, 0.0)
	var clock := form.create_tween()
	form.set_meta(key, clock)
	clock.tween_property(material, "shader_parameter/" + String(key), 1.0, seconds)


static func _material(id: String) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	match id:
		"focus": mat.shader = INK
		"stone_skin": mat.shader = SHALE
		"energy_shield": mat.shader = GLASS
	return mat


static func _mesh(id: String) -> ArrayMesh:
	match id:
		"focus": return Atelier.mesh(&"sanctum/bellows", _breath)
		"stone_skin": return Atelier.mesh(&"sanctum/cleavage", _stone)
		"energy_shield": return Atelier.mesh(&"sanctum/vault", _glass)
	return null


## Two folds of vapour meet under the shoulder blades. Each curls *into*
## the ribs, turning from a low, loose fold to a short pinched mouth.
static func _breath(pen: Atelier.Pen) -> void:
	for side: float in [-1.0, 1.0]:
		var rings: Array[PackedVector3Array] = []
		for j in 21:
			var u := j / 20.0
			var a := lerpf(-0.91, 1.35, u) + 0.10 * side
			var radial := Vector3(side * cos(a), 0.0, sin(a))
			var swell := pow(maxf(0.001, sin(PI * u)), 0.68)
			var centre := Vector3(radial.x * (0.31 + 0.05 * swell), -0.29 + 0.29 * u + side * 0.025,
				radial.z * (0.185 + 0.060 * swell))
			var ring := PackedVector3Array()
			for s in 12:
				var phi := TAU * s / 12.0
				var fold := sin(phi)
				ring.append(centre + Vector3.UP * fold * (0.004 + 0.127 * swell)
					+ radial * ((0.003 + 0.061 * swell) * cos(phi) + 0.049 * fold * fold * swell))
			rings.append(ring)
		pen.loft(rings, Color.WHITE, Vector2(0.08 if side > 0 else 0.0, side))


## A single bent cuirass, open on the weapon side. Four overlapping vaults
## share an elliptical envelope; the deep end of each scarf joint sits
## behind its neighbour. Real convex face, inner table and rolled returns.
static func _glass(pen: Atelier.Pen) -> void:
	const PROFILE := [Vector2(0.0, 0.24), Vector2(0.027, 0.85), Vector2(0.13, 1),
		Vector2(0.37, 1), Vector2(0.62, 1), Vector2(0.86, 1), Vector2(0.97, 0.88),
		Vector2(1, 0.42), Vector2(0.974, 0.04), Vector2(0.84, 0), Vector2(0.62, 0),
		Vector2(0.37, 0), Vector2(0.13, 0), Vector2(0.025, 0.03)]
	for section in 4:
		var rings: Array[PackedVector3Array] = []
		for j in 19:
			var u := j / 18.0
			var arch := sin(PI * u)
			var ring := PackedVector3Array()
			for point: Vector2 in PROFILE:
				var h := point.x
				var a := 0.07 + 1.07 * section + 1.22 * u + 0.16 * (h - 0.5)
				var dome := sin(PI * h)
				var foot := -0.49 - 0.09 * arch + 0.045 * cos(a)
				var crest := 0.048 + 0.126 * arch + 0.041 * cos(a)
				var thickness := 0.035 + arch * dome * 0.035
				var depth := 0.078 * dome + 0.058 * (1.0 - u) + point.y * thickness
				ring.append(Vector3(-cos(a) * (0.408 + depth), lerpf(foot, crest, h),
					sin(a) * (0.307 + depth)))
			rings.append(ring)
		var timing := Vector2(0.075 * section, section / 3.0)
		pen.loft(rings, Color.WHITE, timing, false)
		# A centre fan would bridge across this arch's hollow side. Stitch
		# each height on the inside of the return directly to the outer wall.
		var end_ink := Color(1, 1, 1, 0)
		for end in 2:
			var rim := rings[0 if end == 0 else rings.size() - 1]
			for j in 7:
				var a := j if end == 0 else (14 - j) % 14
				var b := j + 1 if end == 0 else 13 - j
				var c := 13 - j if end == 0 else j + 1
				var d := (14 - j) % 14 if end == 0 else j
				if a == d:
					pen.tri(rim[a], rim[b], rim[c], end_ink, timing)
				elif b == c:
					pen.tri(rim[a], rim[b], rim[d], end_ink, timing)
				else:
					pen.quad(rim[a], rim[b], rim[c], rim[d], end_ink, timing)


## Canted bedding planes wrap the deltoids rather than hanging plates on
## a cylinder. Thin slates crop out from UNDER the heavier upper beds. A
## natural ledge has a shallow wedge in section and a broken, untrimmed lip.
static func _stone(pen: Atelier.Pen) -> void:
	const BED := [Vector2(0.0, 0.72), Vector2(0.06, 1.0), Vector2(0.22, 0.86),
		Vector2(0.48, 0.77), Vector2(0.78, 0.62), Vector2(1.0, 0.25),
		Vector2(0.95, -0.23), Vector2(0.48, -0.40), Vector2(0.04, -0.14)]
	for side: float in [-1.0, 1.0]:
		for row in 4:
			for piece in 3:
				var seed := fposmod(0.382 * row + 0.617 * piece + 0.23 * side, 1.0)
				var rings: Array[PackedVector3Array] = []
				for j in 9:
					var u := j / 8.0
					var a := -1.48 + 0.94 * piece + 1.12 * u + 0.09 * sin(1.8 * row + side)
					var rag := 0.5 * sin(6.1 * j + 1.7 * row) + 0.5 * cos(2.46 * j + seed * 5.0)
					var ring := PackedVector3Array()
					for sample: Vector2 in BED:
						var v := sample.x
						var h := row + v * 1.57
						var over := smoothstep(2.7, 4.57, h)
						var crown := 0.027 * sin(PI * (0.11 + 0.76 * u))
						var lip := (sample.y * 0.052 + crown) * (0.74 + 0.32 * seed)
						var x := 0.218 + 0.032 * minf(h, 2.8) - 0.145 * over + lip
						var z := 0.186 + 0.014 * minf(h, 2.8) - 0.045 * over + lip
						var y := -0.253 + 0.091 * h + 0.065 * cos(a) + 0.040 * side * sin(a)
						y += 0.022 * rag * (1.0 - v) + 0.021 * seed - 0.015 * sin(PI * u)
						ring.append(Vector3(side * cos(a) * x, y, sin(a) * z + 0.012))
					rings.append(ring)
				var pigment := Color("39424a").lerp(Color("726b5d"), 0.19 + 0.62 * seed)
				pen.loft(rings, pigment, Vector2(row * 0.11 + piece * 0.021, seed))
