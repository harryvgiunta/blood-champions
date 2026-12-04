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
	# Look up the token, not a chest decoration that may have outlived it.
	var carrier := body.get(&"_ward") as Node3D if is_instance_valid(body) and &"_ward" in body else null
	if carrier != null:
		var token := carrier.get_node_or_null(NodePath(id.to_pascal_case()))
		if token != null and token.has_meta(&"ward_form"):
			worn = token.get_meta(&"ward_form") as MeshInstance3D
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


## Pose comes from the skeleton, but every draw remains a descendant of the
## actual state token. Replacing/hiding the ward hides the whole fitted form.
static func mantle(node: MeshInstance3D, id: String) -> void:
	if not is_instance_valid(node) or not BEATS.has(id):
		return
	var carrier := node.get_parent_node_3d()
	var rig := carrier.get_parent_node_3d() if carrier != null else null
	var form := Worn.new()
	fit_chest(node, rig, form)
	node.set_meta(&"ward_form", form)
	form.mesh = _mesh(id)
	form.material_override = _material(id)
	form.body = rig.get_parent() if rig != null else null
	form.paint = form.material_override as ShaderMaterial
	form.tail = TAIL[id]
	form.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	form.extra_cull_margin = 0.40
	var sync := _sync_visibility.bind(node, form, id)
	node.visibility_changed.connect(sync)
	sync.call()


## An external bone attachment follows the native solve without moving the
## visual outside its visibility/ownership subtree (including on a replica).
static func joint(token: Node3D, rig: Node3D, bone: StringName) -> BoneAttachment3D:
	var sk := rig.get(&"skeleton") as Skeleton3D if is_instance_valid(rig) and &"skeleton" in rig else null
	if sk == null or sk.find_bone(bone) < 0:
		return null
	var mount := BoneAttachment3D.new()
	mount.name = bone
	mount.bone_name = bone
	mount.use_external_skeleton = true
	mount.external_skeleton = NodePath("../" + str(token.get_path_to(sk)))
	mount.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	token.add_child(mount)
	return mount


static func fit_chest(token: Node3D, rig: Node3D, form: Node3D) -> void:
	var mount := joint(token, rig, &"spine_03")
	if mount == null:
		token.add_child(form)
		form.position.y = CHEST_HEIGHT
		return
	mount.add_child(form)
	var sk := rig.get(&"skeleton") as Skeleton3D
	# Pigment and meshes face -Z; the imported rest ranger faces +Z.
	form.basis = sk.get_bone_global_rest(mount.bone_idx).basis.inverse() * Basis(Vector3.UP, PI)


static func _socket(rig: Node3D) -> Node3D:
	if is_instance_valid(rig) and &"_chest" in rig and rig.has_method(&"body_scale"):
		return rig.get(&"_chest") as Node3D
	return null


static func _sync_visibility(token: MeshInstance3D, form: Worn, id: String) -> void:
	var active := token.is_visible_in_tree()
	form.set_process(active and is_instance_valid(form.body) and &"ward_seconds" in form.body)
	if active:
		form.spent = 0.0
		form.paint.set_shader_parameter(&"spent", 0.0)
		form.paint.set_shader_parameter(&"phase", 1.0)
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
			var a := lerpf(-0.88, 1.46, u) + 0.075 * side
			var radial := Vector3(side * cos(a), 0.0, sin(a))
			var swell := pow(maxf(0.001, sin(PI * u)), 0.68)
			# Swept, narrowing mouths return towards the middle of the back,
			# not two equal bright patches hung from the shoulder blades.
			var centre := Vector3(radial.x * (0.307 + 0.055 * swell), -0.285 + 0.21 * u + side * 0.021,
				radial.z * (0.21 + 0.081 * swell))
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
				# Bias the opening towards the sternum, not across the back.
				var a := -0.45 + 0.99 * section + 1.10 * u + 0.13 * (h - 0.5)
				var dome := sin(PI * h)
				var foot := -0.415 - 0.078 * arch + 0.029 * cos(a)
				var crest := 0.004 + 0.17 * arch + 0.045 * cos(a)
				var thickness := 0.020 + arch * dome * 0.025
				var depth := 0.053 * dome + 0.029 * (1.0 - u) + point.y * thickness
				ring.append(Vector3(-cos(a) * (0.402 + depth), lerpf(foot, crest, h),
					sin(a) * (0.302 + depth)))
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
					# Fractures offset each row by half a chip. Short pieces with
					# chipped-off corners expose the recessed ledge underneath.
					var stagger := 0.28 * sin(2.2 * row + side)
					var a := -1.04 + 0.82 * piece + (0.84 + 0.14 * seed) * u + stagger * (0.35 if piece == 0 else 1.0)
					var rag := 0.50 * sin(2.02 * j + 1.7 * row) + 0.50 * cos(1.26 * j + seed * 5.0)
					var ring := PackedVector3Array()
					for sample: Vector2 in BED:
						var v := sample.x
						var corner := maxf(0, 1.0 - 4.7 * minf(u, 1.0 - u))
						var h := row + v * 1.35 + corner * (0.37 - 0.62 * v)
						var over := smoothstep(2.7, 4.57, h)
						var crown := 0.027 * sin(PI * (0.11 + 0.76 * u))
						var lip := (sample.y * 0.075 + crown) * (0.77 + 0.36 * seed) - 0.030 * corner
						var x := 0.229 + 0.042 * minf(h, 2.6) - 0.155 * over + lip
						var z := 0.210 + 0.021 * minf(h, 2.6) - 0.068 * over + lip
						var y := -0.215 + 0.089 * h + 0.052 * cos(a) + (0.042 + 0.025 * seed) * side * sin(a)
						y += 0.032 * rag * (1.0 - v) + 0.029 * seed - 0.021 * sin(PI * u)
						ring.append(Vector3(side * cos(a) * x, y, sin(a) * z + 0.012))
					rings.append(ring)
				var pigment := Color("293840").lerp(Color("7f7666"), 0.10 + 0.80 * seed)
				pen.loft(rings, pigment, Vector2(row * 0.11 + piece * 0.021, seed))
