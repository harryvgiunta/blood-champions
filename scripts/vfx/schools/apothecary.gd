extends RefCounted
## Only the completed dose dresses the patient. The channel's roll and bottle
## stay in Archer's right-hand socket; neither is instantiated here.

const Atelier := preload("res://scripts/vfx/atelier.gd")
const SURFACE := preload("res://scripts/vfx/schools/apothecary.gdshader")
const Armor := preload("res://scripts/armor_data.gd")
const WIND := 2.42 * TAU


static func cue(parent: Node3D, rig: Node3D, definition: Dictionary, cue_name: String,
		_index: int, _forward: Vector3, _aim: Vector3) -> void:
	if cue_name != "complete" or not is_instance_valid(parent) or not is_instance_valid(rig):
		return
	var id := str(definition.get("id", ""))
	if id != "bandage" and id != "healing_potion":
		return
	var piece := Dressing.new()
	piece.linen = id == "bandage"
	piece.name = "CinchLinen" if piece.linen else "LastSwallow"
	piece.rig = rig
	piece.mesh = Atelier.mesh(&"apothecary/linen" if piece.linen else &"apothecary/cordial")
	piece.ink = ShaderMaterial.new()
	piece.ink.shader = SURFACE
	piece.material_override = piece.ink
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	piece.custom_aabb = AABB(Vector3(-0.15, -0.13, -0.15), Vector3(0.30, 0.26, 0.30))
	parent.add_child(piece)
	piece.attach()


## One continuous strip with a closed cross-section. More than half the width
## laps the preceding turn. A raised return on each selvedge, an asymmetric
## compression crease and the cut end all have side walls, even edge-on.
static func _binding() -> ArrayMesh:
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	const STATIONS := 112
	const WIDTH := [-1.0, -0.97, -0.88, -0.72, -0.35, 0.0, 0.42, 0.77, 0.90, 0.97, 1.0]
	const HEM := [0.0005, 0.0028, 0.0040, 0.0016, 0.0019, 0.0027, 0.0023, 0.0012, 0.0034, 0.0026, 0.0004]
	var count := WIDTH.size()
	var stride := count * 2
	for i in STATIONS + 1:
		var u := float(i) / STATIONS
		var theta := u * WIND - 1.17
		for j in stride:
			var k := j if j < count else stride - j - 1
			var v := float(WIDTH[k])
			var edge := smoothstep(0.83, 1.0, u)
			var angle := theta - edge * (0.17 * v + 0.025 * sin(9.0 * v))
			var y := -0.050 + 0.101 * u + 0.008 * sin(theta + 0.52) + v * (0.042 - edge * 0.006)
			var bed := 0.047 - 0.111 * y + 0.016 * u
			var tuck := 0.0022 * sin(angle * 2.0 + v * 2.5) * (1.0 - v * v)
			var r := bed + tuck + (float(HEM[k]) if j < count else -0.0013)
			s.set_uv(Vector2(u, 0.5 + 0.5 * v))
			s.set_uv2(Vector2(1.0 if j >= count else 0.0, bed))
			s.add_vertex(Vector3(r * cos(angle), y, r * sin(angle)))
			if i < STATIONS:
				var a := i * stride + j
				var b := i * stride + (j + 1) % stride
				_quad(s, a, a + stride, b + stride, b)
	# Hem to lining, not a triangle fan through the cinched fold.
	for k in count - 1:
		var end := STATIONS * stride
		_quad(s, k, k + 1, stride - k - 2, stride - k - 1)
		_quad(s, end + k, end + stride - k - 1, end + stride - k - 2, end + k + 1)
	s.generate_normals()
	return s.commit()


static func _quad(s: SurfaceTool, a: int, b: int, c: int, d: int) -> void:
	s.add_index(a)
	s.add_index(b)
	s.add_index(c)
	s.add_index(a)
	s.add_index(c)
	s.add_index(d)


## A shallow, lopsided spoon of cordial: rolled contact lip, concave surface
## and heavier hanging belly. The 17 mm lip matches HealingPotion's neck.
static func _last_sip() -> ArrayMesh:
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	const PROFILE := [Vector2(0.000, -0.011), Vector2(0.006, -0.010), Vector2(0.014, -0.006),
		Vector2(0.017, 0.001), Vector2(0.0165, 0.004), Vector2(0.012, 0.0023), Vector2(0.006, 0.001), Vector2(0.000, 0.001)]
	const SECTORS := 24
	for k in PROFILE.size():
		var section: Vector2 = PROFILE[k]
		for i in SECTORS:
			var a := TAU * i / SECTORS
			var t := section.x / 0.017
			var x := cos(a) * section.x
			s.set_uv(Vector2(x / 0.034 + 0.5, 0.5 + 0.5 * t * sin(a)))
			s.set_uv2(Vector2(0.0, float(k) / (PROFILE.size() - 1)))
			s.add_vertex(Vector3(x + section.y * 0.28, section.y - x * 0.14, 0.73 * sin(a) * section.x))
			if k < PROFILE.size() - 1:
				var a0 := k * SECTORS + i
				var b0 := k * SECTORS + (i + 1) % SECTORS
				if k > 0:
					s.add_index(a0)
					s.add_index(b0)
					s.add_index(b0 + SECTORS)
				if k < PROFILE.size() - 2:
					s.add_index(a0)
					s.add_index(b0 + SECTORS)
					s.add_index(a0 + SECTORS)
	s.generate_normals()
	return s.commit()


class Dressing extends MeshInstance3D:
	var linen: bool
	var rig: Node3D
	var ink: ShaderMaterial
	var bones: Skeleton3D
	var elbow := -1
	var wrist := -1
	var left := -1
	var right := -1
	var head := -1
	var height := 1.0
	var age := 0.0
	var sleeve := 1.0
	var warmth: OmniLight3D

	func attach() -> void:
		if rig.has_method(&"body_scale"):
			height = float(rig.call(&"body_scale"))
		if &"skeleton" in rig:
			bones = rig.get(&"skeleton") as Skeleton3D
		if bones != null:
			elbow = bones.find_bone(&"lowerarm_l")
			wrist = bones.find_bone(&"hand_l")
			left = bones.find_bone(&"upperarm_l")
			right = bones.find_bone(&"upperarm_r")
			head = bones.find_bone(&"Head")
		ink.set_shader_parameter(&"linen", linen)
		if linen:
			ink.set_shader_parameter(&"wind", WIND)
			# Seat the wrap against the layer actually worn. The cloth tunic
			# bells out much further than the bare arm or a leather bracer.
			if rig.has_method(&"armor_piece"):
				var chest := int(rig.call(&"armor_piece", "chest"))
				var hands := int(rig.call(&"armor_piece", "hands"))
				if chest == Armor.SET_IDS.find("cloth"):
					sleeve = 2.06
				elif hands == Armor.SET_IDS.find("leather") or chest in [Armor.SET_IDS.find("mail"), Armor.SET_IDS.find("plate"),
						Armor.SET_IDS.find("briarwood"), Armor.SET_IDS.find("hollow"),
						Armor.SET_IDS.find("sanctuary"), Armor.SET_IDS.find("causeway"), Armor.SET_IDS.find("gorge")]:
					sleeve = 1.30
				elif hands == Armor.SET_IDS.find("makeshift"):
					sleeve = 1.18
		else:
			# Actual diffuse bounce on the existing shoulders/neck, not a decal
			# pasted over the armour. One breath; no shadow map or standing aura.
			warmth = OmniLight3D.new()
			warmth.shadow_enabled = false
			warmth.light_color = Color("ffc186")
			warmth.light_specular = 0.09
			warmth.light_energy = 0.0
			warmth.omni_attenuation = 1.7
			add_child(warmth)
		_pose()

	func _process(delta: float) -> void:
		age += delta
		var phase := age / (1.10 if linen else 0.84)
		if phase >= 1.0 or not is_instance_valid(rig) or not rig.is_inside_tree():
			queue_free()
			return
		ink.set_shader_parameter(&"phase", phase)
		_pose()

	func _bone(index: int) -> Transform3D:
		return bones.global_transform * bones.get_bone_global_pose(index)

	func _pose() -> void:
		var body := rig.global_basis.orthonormalized()
		var up := body.y
		var side := -body.x
		var front := -body.z
		if linen:
			# Wrap the middle of the receiving arm, never the palm with the roll.
			var joint := rig.global_position + (side * 0.32 + up * 1.12) * height
			var hand := joint + (up * 0.06 - body.z * 0.24) * height
			var guide := side
			if is_instance_valid(bones) and elbow >= 0 and wrist >= 0:
				var lower := _bone(elbow)
				joint = lower.origin
				hand = _bone(wrist).origin
				guide = lower.basis.x.normalized()
			var along := (hand - joint).normalized()
			if along.length_squared() < 0.5:
				along = -body.z
			if absf(guide.dot(along)) > 0.95:
				guide = body.y if absf(up.dot(along)) < 0.9 else body.x
			var radial := guide.slide(along).normalized()
			var axes := Basis(radial, along, radial.cross(along))
			var fit := Vector3(0.97 * sleeve, 1.0, sleeve) * height
			var base := joint.lerp(hand, 0.48) + radial * 0.006 * height
			global_transform = Transform3D(axes.scaled_local(fit), base)
		else:
			var lip := rig.global_position + (up * 1.65 + front * 0.10) * height
			var shoulders := rig.global_position + up * 1.44 * height
			if is_instance_valid(bones):
				if head >= 0:
					# Head-local lip, below the Ranger's nose; not the centre of
					# the hit zone or the stale hand of a now-hidden bottle.
					lip = _bone(head) * Vector3(0.013, 0.018, 0.098)
				if left >= 0 and right >= 0:
					var l := _bone(left).origin
					var r := _bone(right).origin
					shoulders = r.lerp(l, 0.57)
					var span := (l - r).slide(up)
					if not span.is_zero_approx():
						side = span.normalized()
						front = side.cross(up).normalized()
			global_transform = Transform3D(Basis(side, up, front).scaled_local(Vector3.ONE * height), lip)
			var p := clampf(age / 0.84, 0.0, 1.0)
			var inhale := smoothstep(0.025, 0.34, p)
			var release := 1.0 - smoothstep(0.34, 1.0, p)
			warmth.global_position = shoulders + (up * (0.085 + 0.045 * inhale) + front * (0.145 - 0.04 * inhale)) * height
			warmth.light_energy = 0.62 * inhale * release
			warmth.omni_range = height * (0.28 + 0.29 * smoothstep(0.03, 0.72, p))
