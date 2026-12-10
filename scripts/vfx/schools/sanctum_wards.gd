extends RefCounted
## All three forms are authored in metres about spine_03, not about the feet.
## The worn sculpture and the performed cue are two phases of the SAME material.

const Atelier = preload("res://scripts/vfx/atelier.gd")
const INK = preload("res://scripts/vfx/schools/sanctum_wards_ink.gdshader")
const SHALE = preload("res://scripts/vfx/schools/sanctum_wards_shale.gdshader")
const GLASS = preload("res://scripts/vfx/schools/sanctum_wards_glass.gdshader")
const ActionInk = preload("res://scripts/vfx/action_ink.gd")
const BEATS := {"focus": 0.52, "stone_skin": 0.46, "energy_shield": 0.59}
const RISE := {"focus": 0.68, "stone_skin": 0.72, "energy_shield": 0.96}
const TAIL := {"focus": 0.64, "stone_skin": 0.49, "energy_shield": 0.37, "ember_ward": 0.58}
const CHEST_HEIGHT := 1.311


## Read the body's actual remaining time. A second ward timer here would
## let an extension or a late snapshot expire the art early.
class Worn extends MeshInstance3D:
	var body: Node
	var paint: ShaderMaterial
	var tail := 0.0
	var spent := 0.0
	var wake: Timer
	var school := ""
	var chest_offset := Vector3.ZERO
	var vest_seat: Node3D

	func watch(source: Node, seconds: float) -> void:
		set_process(false)
		if not is_instance_valid(source) or not (&"ward_seconds" in source): return
		body = source
		tail = seconds
		wake = Timer.new()
		wake.one_shot = true
		add_child(wake)
		wake.timeout.connect(_sample)

	func set_awake(active: bool) -> void:
		set_process(false)
		if active and vest_seat == null:
			# The fitted form converts the import to local +Y up, -Z forward.
			# Keep this origin on the spine, but draw the page in absolute metres:
			# the palm-forward wall offset is IN the page, not a second socket.
			vest_seat = Node3D.new()
			vest_seat.name = &"WardInkSeat"
			vest_seat.position = chest_offset
			vest_seat.set_disable_scale(true)
			add_child(vest_seat)
			ActionInk.mount(vest_seat, school, "vest")
		if wake == null: return
		wake.stop()
		if active:
			_sample(INF) # A newly visible replica may already be in its last beat.

	func refresh() -> void:
		if wake != null:
			_sample(INF)

	func _process(delta: float) -> void:
		_sample(delta)

	func _sample(delta := 0.0) -> void:
		var left := float(body.get(&"ward_seconds"))
		var target := clampf(1.0 - left / tail, 0.0, 1.0)
		var next := move_toward(spent, target, 2.2 * delta / tail) if target > spent else target
		if spent != next:
			spent = next
			paint.set_shader_parameter(&"spent", spent)
		if left > tail + 0.025:
			# No render-frame callbacks while settled. Sample often enough for
			# a shortened snapshot; never use this wake-up to expire a ward.
			set_process(false)
			wake.start(minf(left - tail, 0.20))
		elif not is_processing():
			set_process(true)


## BoneAttachment3D listens to every skeleton solve even when hidden. Keep
## a rigid, owned mount but subscribe only while its token can be drawn.
class FittedJoint extends Node3D:
	var sk: Skeleton3D
	var bone_idx: int

	func _enter_tree() -> void:
		visibility_changed.connect(_sync)
		_sync()

	func _exit_tree() -> void:
		visibility_changed.disconnect(_sync)
		if is_instance_valid(sk) and sk.skeleton_updated.is_connected(_pose):
			sk.skeleton_updated.disconnect(_pose)

	func _sync() -> void:
		if not is_instance_valid(sk): return
		if is_visible_in_tree():
			if not sk.skeleton_updated.is_connected(_pose):
				sk.skeleton_updated.connect(_pose)
			_pose() # Seat at the current elbow/chest before the next draw.
		elif sk.skeleton_updated.is_connected(_pose):
			sk.skeleton_updated.disconnect(_pose)

	func _pose() -> void:
		global_transform = sk.global_transform * sk.get_bone_global_pose(bone_idx)


static func cue(parent: Node3D, rig: Node3D, definition: Dictionary, cue_name: String,
		_index: int, _forward: Vector3, _aim: Vector3) -> void:
	var id := str(definition.get("id", ""))
	if cue_name != "ward" or not BEATS.has(id) or not is_instance_valid(rig) or not is_instance_valid(parent):
		return
	if id == "focus":
		var focus_mat := _material("focus")
		focus_mat.set_shader_parameter(&"casting", true)
		var focus_stamp := Atelier.flash(parent, rig.global_transform, Atelier.mesh(&"sanctum_wards/focus/intake"), focus_mat, float(BEATS["focus"]))
		focus_stamp.extra_cull_margin = 1.0
		return
	var body := rig.get_meta(&"sign_source_rig", rig) as Node3D
	if is_instance_valid(body) and not body.is_visible_in_tree(): return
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
	var anchor := parent
	if chest != null:
		at = rig.global_transform * body.global_transform.affine_inverse() * chest.global_transform
		at.basis = at.basis.scaled(Vector3.ONE * float(body.call(&"body_scale")))
		anchor = chest
	elif is_instance_valid(body) and (rig.has_meta(&"sign_source_rig") or &"_ward" in body):
		anchor = body
	# Follow a real wearer at its sampled offset. A receiver with no live rig
	# only has a one-frame SignPose; leave that impression at the world sample.
	var stamp := Atelier.flash(anchor, at, _mesh(id), mat, BEATS[id])
	if anchor == chest or anchor == body:
		stamp.set_meta(&"sanctum_impression", id)
	stamp.extra_cull_margin = 0.40


## Pose comes from the skeleton, but every draw remains a descendant of the
## actual state token. Replacing/hiding the ward hides the whole fitted form.
static func mantle(node: MeshInstance3D, id: String) -> void:
	if not is_instance_valid(node) or not BEATS.has(id):
		return
	if id == "focus":
		node.mesh = Atelier.mesh(&"sanctum_wards/focus/breath")
		node.material_override = _material("focus")
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.extra_cull_margin = 0.08
		return
	var carrier := node.get_parent_node_3d()
	var rig := carrier.get_parent_node_3d() if carrier != null else null
	var form := Worn.new()
	form.school = id
	fit_chest(node, rig, form)
	node.set_meta(&"ward_form", form)
	form.mesh = _mesh(id)
	form.material_override = _material(id)
	form.paint = form.material_override as ShaderMaterial
	form.watch(rig.get_parent() if rig != null else null, TAIL[id])
	form.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	form.extra_cull_margin = 0.40
	var sync := _sync_visibility.bind(node, form, rig, id)
	node.visibility_changed.connect(sync)
	if node.is_node_ready(): sync.call()
	else: node.ready.connect(sync, CONNECT_ONE_SHOT)


## An external bone attachment follows the native solve without moving the
## visual outside its visibility/ownership subtree (including on a replica).
static func joint(token: Node3D, rig: Node3D, bone: StringName) -> FittedJoint:
	var sk := rig.get(&"skeleton") as Skeleton3D if is_instance_valid(rig) and &"skeleton" in rig else null
	var idx := sk.find_bone(bone) if sk != null else -1
	if idx < 0:
		return null
	var mount := FittedJoint.new()
	mount.name = bone
	mount.sk = sk
	mount.bone_idx = idx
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


static func _sync_visibility(token: MeshInstance3D, form: Worn, rig: Node3D, id: String) -> void:
	var active := token.is_visible_in_tree()
	form.set_awake(active)
	if active:
		# State can arrive during an earlier cue's finite impression. Hand off
		# only that wearer's matching paint, never a clone or another school.
		var anchor := _socket(rig)
		if anchor == null: anchor = rig
		if is_instance_valid(anchor):
			for child in anchor.get_children():
				if child.get_meta(&"sanctum_impression", "") == id:
					child.queue_free()
					(child as MeshInstance3D).hide()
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
		"focus": return Atelier.mesh(&"sanctum/bellows")
		"stone_skin": return Atelier.mesh(&"sanctum/cleavage")
		"energy_shield": return Atelier.mesh(&"sanctum/vault")
	return null


## Focus (V2 release build): swirling teal ink ribbons.
static func _ink_v2(pen: Atelier.Pen, casting: bool) -> void:
	for stroke in 3:
		var angle := -0.32 + float(stroke) * TAU / 3.0
		var radial := Vector3(cos(angle), 0, sin(angle))
		var tangent := Vector3(-radial.z, 0, radial.x)
		var timing := Vector2(0.07 * stroke, float(stroke) / 3.0)
		for bristle in 2:
			var line := PackedVector3Array()
			var widths := PackedFloat32Array()
			for k in 25:
				var u := float(k) / 24.0
				var t := u if bristle == 0 else 0.09 + 0.7 * u
				var bell := sin(PI * t)
				var r := lerpf(1.09 if casting else 0.52, 0.25, t) + 0.11 * sin(TAU * t - 0.4)
				var h := lerpf(0.18 if casting else 0.58, 1.19, t) - 0.12 * bell
				var sweep := 0.26 * sin(TAU * (t - 0.15)) * (1.0 - 0.48 * t)
				var nib := pow(maxf(0.0, sin(PI * u)), 0.66) * (0.42 + 0.82 * u)
				line.append(radial * r + Vector3.UP * (h + 0.09 * bristle * bell + 0.04 * stroke) + tangent * sweep)
				widths.append(0.0015 + nib * (0.099 if bristle == 0 else 0.023))
			pen.ribbon(line, widths, tangent, Color("49c5ac") if bristle == 0 else Color("a1dec9"), timing)


## Two folds of vapour meet under the shoulder blades. Each curls *into*
## the ribs, turning from a low, loose fold to a short pinched mouth.
static func _breath(pen: Atelier.Pen) -> void:
	for side: float in [-1.0, 1.0]:
		var rings: Array[PackedVector3Array] = []
		for j in 15:
			var u := j / 14.0
			var a := lerpf(-0.49, 1.51, u) + 0.05 * side
			var radial := Vector3(side * cos(a), 0.0, sin(a))
			var swell := pow(maxf(0.001, sin(PI * u)), 0.68)
			# Swept, narrowing mouths return towards the middle of the back,
			# not two equal bright patches hung from the shoulder blades.
			var centre := Vector3(radial.x * (0.315 + 0.045 * swell), -0.33 + 0.39 * u + side * 0.025,
				radial.z * (0.275 + 0.067 * swell))
			var ring := PackedVector3Array()
			for s in 8:
				var phi := TAU * s / 8.0
				var fold := sin(phi)
				ring.append(centre + Vector3.UP * fold * (0.004 + 0.096 * swell)
					+ radial * ((0.003 + 0.061 * swell) * cos(phi) + 0.049 * fold * fold * swell))
			rings.append(ring)
		pen.loft(rings, Color.WHITE, Vector2(0.08 if side > 0 else 0.0, side))


## A single bent cuirass with no breastplate. Three overlapping vaults
## share an elliptical envelope; the deep end of each scarf joint sits
## behind its neighbour. Real convex face, inner table and rolled returns.
static func _glass(pen: Atelier.Pen) -> void:
	const PROFILE := [Vector2(0, 0.24), Vector2(0.045, 0.95), Vector2(0.40, 1),
		Vector2(0.73, 1), Vector2(0.96, 0.88), Vector2(1, 0.42), Vector2(0.95, 0.04),
		Vector2(0.73, 0), Vector2(0.40, 0), Vector2(0.045, 0.03)]
	for section in 3:
		var rings: Array[PackedVector3Array] = []
		for j in 11:
			var u := j / 10.0
			var arch := sin(PI * u)
			var ring := PackedVector3Array()
			for point: Vector2 in PROFILE:
				var h := point.x
				# Bias the opening towards the sternum, not across the back.
				var a := -0.28 + 1.20 * section + 1.27 * u + 0.22 * (h - 0.5)
				var dome := sin(PI * h)
				var foot := -0.37 - 0.057 * arch + 0.029 * cos(a)
				var crest := 0.006 + 0.19 * arch + 0.045 * cos(a)
				var thickness := 0.020 + arch * dome * 0.025
				var depth := 0.053 * dome + 0.029 * (1.0 - u) + point.y * thickness
				ring.append(Vector3(-cos(a) * (0.402 + depth), lerpf(foot, crest, h),
					sin(a) * (0.302 + depth)))
			rings.append(ring)
		var timing := Vector2(0.10 * section, section / 2.0)
		pen.loft(rings, Color.WHITE, timing, false)
		# A centre fan would bridge across this arch's hollow side. Stitch
		# each height on the inside of the return directly to the outer wall.
		var end_ink := Color(1, 1, 1, 0)
		for end in 2:
			var rim := rings[0 if end == 0 else rings.size() - 1]
			var n := rim.size()
			for j in range(n >> 1):
				var a := j if end == 0 else (n - j) % n
				var b := j + 1 if end == 0 else n - 1 - j
				var c := n - 1 - j if end == 0 else j + 1
				var d := (n - j) % n if end == 0 else j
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
	const BED := [Vector2(0, 0.75), Vector2(0.11, 1), Vector2(0.48, 0.79),
		Vector2(1, 0.25), Vector2(0.91, -0.24), Vector2(0.06, -0.20)]
	for side: float in [-1.0, 1.0]:
		for row in 3:
			for piece in 3:
				var seed := fposmod(0.382 * row + 0.617 * piece + 0.23 * side, 1.0)
				var rings: Array[PackedVector3Array] = []
				for j in 6:
					var u := j / 5.0
					# Fractures offset each row by half a chip. Short pieces with
					# chipped-off corners expose the recessed ledge underneath.
					var stagger := 0.28 * sin(2.2 * row + side)
					var a := -0.72 + 0.71 * piece + (0.68 + 0.12 * seed) * u + 0.64 * stagger
					var rag := 0.50 * sin(2.02 * j + 1.7 * row) + 0.50 * cos(1.26 * j + seed * 5.0)
					var ring := PackedVector3Array()
					for sample: Vector2 in BED:
						var v := sample.x
						var corner := maxf(0, 1.0 - 4.7 * minf(u, 1.0 - u))
						var h := 1.32 * row + v * 1.38 + corner * (0.37 - 0.62 * v)
						var over := smoothstep(2.48, 4.09, h)
						var crown := 0.027 * sin(PI * (0.11 + 0.76 * u))
						var lip := (sample.y * 0.075 + crown) * (0.77 + 0.36 * seed) - 0.030 * corner
						var x := 0.229 + 0.042 * minf(h, 2.6) - 0.155 * over + lip
						var z := 0.210 + 0.021 * minf(h, 2.6) - 0.068 * over + lip
						var y := -0.23 + 0.103 * h + 0.065 * cos(a) + (0.052 + 0.025 * seed) * side * sin(a)
						y += 0.032 * rag * (1.0 - v) + 0.029 * seed - 0.021 * sin(PI * u)
						ring.append(Vector3(side * cos(a) * x, y, sin(a) * z + 0.012))
					rings.append(ring)
				var pigment := Color("293840").lerp(Color("7f7666"), 0.10 + 0.80 * seed)
				pen.loft(rings, pigment, Vector2(row * 0.11 + piece * 0.021, seed))
