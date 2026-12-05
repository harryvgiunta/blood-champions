extends RefCounted
## A pressure wave rings *through* beds of slate: each packet has a planted
## sole, a heeling tablet and a diagonal quartz parting. No travel or debris.
const Atelier = preload("res://scripts/vfx/atelier.gd")
const Pose = preload("res://scripts/vfx/weapon_impression.gd")
const SLATE = preload("res://scripts/vfx/schools/cairn_choir.gdshader")
const BOOKED_RADIUS := 2.15
# Groups answer like stops on an organ. Angle (deg), radius (m), weight,
# orientation error (deg); dark rests in the rows are as important as slabs.
const ROWS := [
	Vector4(32,.58,.88,-12), Vector4(-14,.69,1.07,15), Vector4(-65,.61,.72,-23),
	Vector4(120,.68,.80,9), Vector4(-157,.71,.69,20),
	Vector4(-98,1.15,.80,-22), Vector4(-76,1.23,1.04,-8), Vector4(-44,1.09,.86,13),
	Vector4(-26,1.16,.69,24), Vector4(7,1.17,1.17,16), Vector4(48,1.09,.91,-28),
	Vector4(70,1.22,.82,-18), Vector4(119,1.17,.86,12), Vector4(151,1.22,.69,-19),
	Vector4(-148,1.18,.76,10),
	Vector4(-83,1.84,.85,-8), Vector4(-67,1.77,1.09,15), Vector4(-48,1.87,1.01,4),
	Vector4(-11,1.85,.98,-26), Vector4(5,1.79,1.21,-14), Vector4(22,1.86,.84,18),
	Vector4(53,1.74,1.15,-24), Vector4(73,1.85,.79,-7), Vector4(104,1.79,.85,20),
	Vector4(142,1.84,.85,18), Vector4(163,1.76,.63,4), Vector4(-132,1.84,.78,-10),
	Vector4(-116,1.81,.71,14)]
# An irregular riven tablet, not an extruded regular polygon.
const PERIMETER := [Vector2(-.90,-.46), Vector2(-.58,-.96), Vector2(.54,-.85),
	Vector2(1.0,-.26), Vector2(.88,.67), Vector2(.32,.95), Vector2(-.68,.84)]

static func cue(parent: Node3D, rig: Node3D, definition: Dictionary, cue_name: String,
		index: int, forward: Vector3, _aim: Vector3) -> void:
	if cue_name != "ring" or index < 0 or index > 1 or not is_instance_valid(parent) or not is_instance_valid(rig):
		return
	var effect: Dictionary = definition.get("effect", {})
	var radius := float(effect.get("radius", 0.0))
	if radius <= 0.0: return
	var mat := ShaderMaterial.new()
	mat.shader = SLATE
	mat.set_shader_parameter(&"deep", index == 1)
	if not _supported(rig):
		# An airborne blow can still be performed. A short cluster of struck
		# quartz tongues stays at the received hand; no imaginary floor mark.
		mat.set_shader_parameter(&"grip_only", true)
		var at := Pose.blade_frame(rig, forward)
		var accent := Atelier.flash(parent, at, Atelier.mesh(&"cairn_choir/clapper", _clapper), mat,
			.23 if index == 0 else .36)
		accent.custom_aabb = AABB(Vector3(-.52,-.40,-.62), Vector3(1.04,.98,1.12))
		return
	var at := Pose.floor_frame(rig, forward)
	var scale_xz := radius / BOOKED_RADIUS
	at = at.scaled_local(Vector3(scale_xz, 1.0, scale_xz))
	var bed := Atelier.flash(parent, at, Atelier.mesh(&"cairn_choir/slate_rows", _rows), mat,
		.25 if index == 0 else .58)
	bed.custom_aabb = AABB(Vector3(-2.22,-.68,-2.22), Vector3(4.44,1.58,4.44))

static func _supported(rig: Node3D) -> bool:
	if rig.has_meta(&"sign_floor_up"):
		var stamped: Vector3 = rig.get_meta(&"sign_floor_up")
		return stamped.is_finite() and stamped.y > .5
	if rig.has_meta(&"sign_source_rig"):
		return false
	var node: Node = rig
	while node != null:
		if node is CharacterBody3D:
			var walker := node as CharacterBody3D
			return walker.is_on_floor() and walker.get_floor_normal().y > .5
		node = node.get_parent()
	return false

static func _variation(i: int, salt: int) -> float:
	return fposmod(sin(float(71 * i + 147 * salt + 13)) * 7554.37, 1.0)

# A single slab has a low battered foot, a flaking shoulder, a fissure that
# climbs diagonally between two strata and an off-centre, chipped lid.
# UV2 retains the common hinge of a whole cairn; colour is mineral, grain
# seed, face variation. Relief is independent of combat radius.
static func _slab(p: Atelier.Pen, hub: Vector3, pivot: Vector2, bearing: float,
		half_width: float, half_depth: float, h: float, lean: float, seed_id: int, quartz: bool) -> void:
	var axis := Vector3(sin(bearing), 0.0, -cos(bearing))
	var across := Vector3(-axis.z, 0.0, axis.x)
	var seed_value := _variation(seed_id, 9)
	var old := PackedVector3Array()
	for band in 5:
		var section := PackedVector3Array()
		for j in PERIMETER.size():
			var uv: Vector2 = PERIMETER[j]
			var fissure := .43 + .21 * uv.x - .09 * uv.y + .035 * _variation(seed_id, j)
			var cap := .89 + .13 * uv.x + .15 * _variation(seed_id + j, 11)
			var elev := 0.0
			var breadth := .77
			match band:
				1:
					elev = fissure
					breadth = .99
				2:
					elev = fissure + .074
					breadth = 1.02
				3:
					elev = cap - .15
					breadth = 1.0
				4:
					elev = cap
					breadth = .77
			var arm := across * (half_width * uv.x) + axis * (half_depth * uv.y)
			var chip := .90 + .14 * _variation(seed_id * 5 + j, 4)
			section.append(hub + arm * breadth * chip + axis * (elev * lean) + Vector3.UP * (elev * h))
		if band > 0:
			for j in section.size():
				var k := (j + 1) % section.size()
				var finish := 0.0
				if band == 2: finish = .68 if quartz else .31
				elif band == 4: finish = 1.0 if _variation(j + seed_id, 3) > .74 else .32
				p.quad(old[j], old[k], section[k], section[j], Color(finish, seed_value, _variation(j + seed_id, band)), pivot)
		if band == 4 or band == 0:
			var centre := hub + axis * (lean * .95) + Vector3.UP * h if band == 4 else hub
			for j in section.size():
				var k := (j + 1) % section.size()
				var cap_finish := .31 if j % 3 != 0 else 1.0
				var ink := Color(cap_finish if band == 4 else 0.0, seed_value, _variation(j, seed_id))
				p.tri(centre, section[j if band == 4 else k], section[k if band == 4 else j], ink, pivot)
		old = section

static func _rows(p: Atelier.Pen) -> void:
	for i in ROWS.size():
		var score: Vector4 = ROWS[i]
		var a := deg_to_rad(score.x)
		var radial := Vector3(sin(a), 0.0, -cos(a))
		var hub := radial * score.y
		var pivot := Vector2(hub.x, hub.z)
		var bearing := a + deg_to_rad(score.w)
		var w := score.z
		var bass := .13 * w
		_slab(p, hub - Vector3.UP * .025, pivot, bearing - .18, .26*w, .144*w, bass, .04, 2*i, i % 3 == 0)
		var top := hub + Vector3.UP * (bass * .66) - radial * (.023*w)
		var h := (.24 + .18 * _variation(i, 1)) * w
		_slab(p, top, pivot, bearing, .18*w, .066*w, h, .065*w, 2*i+1, true)
		if i % 5 == 2:
			# Some stops are twins. A short, leaning splint makes the ridge
			# stepped, with a silhouette gap between it and the high tongue.
			var side := Vector3(-radial.z,0.0,radial.x)
			_slab(p, hub + side*.17*w, pivot, bearing + .32, .075*w, .056*w, h*.72, -.048*w, i+94, true)

static func _clapper(p: Atelier.Pen) -> void:
	# A small split lithophone at the hand. It compresses and answers;
	# its three notes never translate out to suggest an airborne impact.
	for i in 3:
		var hub := Vector3((i - 1) * .082, -.06 + .039 * i, -.14 - .027 * i)
		_slab(p, hub, Vector2(hub.x, hub.z), .23 - .44 * i, .067, .050,
			.18 + .055 * i, .070 + .042 * i, 31 + 5 * i, true)
