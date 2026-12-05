extends RefCounted
## Great-weapon ground response. Local -Z is the booked attack heading. The
## rest mesh is a patch of material, not an outline of the damage footprint.

const Atelier = preload("res://scripts/vfx/atelier.gd")
const QUARRY = preload("res://scripts/vfx/schools/hammer_quarry.gdshader")
const SILT = preload("res://scripts/vfx/schools/hammer_quarry_silt.gdshader")

enum { WHEEL, FAULT, SWEEP, CLEFT }


static func cue(parent: Node3D, rig: Node3D, definition: Dictionary, cue_name: String,
		_index: int, forward: Vector3, _aim: Vector3) -> void:
	if not is_instance_valid(parent) or not is_instance_valid(rig):
		return
	var id := str(definition.get("signature", definition.id))
	if cue_name != ("ring" if id == "ground_breaker" else "arc"):
		return
	var heading := Vector3(forward.x, 0.0, forward.z)
	if heading.is_zero_approx():
		heading = -rig.global_basis.z
		heading.y = 0.0
	if heading.is_zero_approx():
		heading = Vector3.FORWARD
	var at := Transform3D(Basis.looking_at(heading.normalized(), Vector3.UP), rig.global_position)
	# The downward blows may land to one side of the feet. Use the booked
	# blade sample (SignPose supplies this on replicas), not the recovery pose.
	if id == "executioner" or id == "ground_breaker":
		at.basis = at.basis.rotated(Vector3.UP, _strike_yaw(rig, at, 0.16 if id == "executioner" else 0.44))
	var effect: Dictionary = definition.get("effect", {})
	# Preserve the booked footprint in plan, even on an elevated, tilted stage.
	# The ground axes lie on the sampled floor; lift is along its normal.
	var up := _floor_up(rig).normalized()
	at.basis.x.y = -up.dot(at.basis.x) / up.y
	at.basis.z.y = -up.dot(at.basis.z) / up.y
	at.basis.y = up
	match id:
		"heavy_swing":
			at = _reach(at, effect, 1.9)
			_blow(parent, at, &"quarry/wheel", _wheel, _kick_dust, WHEEL, 0.52)
		"ground_breaker":
			at = _reach(at, effect, 3.0)
			_blow(parent, at, &"quarry/fault", _fault, _fault_dust, FAULT, 0.84)
		"wide_sweep":
			at = _reach(at, effect, 2.7)
			_blow(parent, at, &"quarry/sweep", _swept_grit, _pressure, SWEEP, 0.66)
		"executioner":
			at = _reach(at, effect, 2.2)
			_blow(parent, at, &"quarry/cleft", _cleft, _vent, CLEFT, 0.78)


static func _reach(at: Transform3D, effect: Dictionary, standard: float) -> Transform3D:
	var factor := maxf(0.01, float(effect.get("radius", standard))) / standard
	return at.scaled_local(Vector3(factor, 1.0, factor))


static func _floor_up(rig: Node3D) -> Vector3:
	if rig.has_meta(&"sign_floor_up"):
		var sampled: Vector3 = rig.get_meta(&"sign_floor_up")
		return sampled if sampled.is_finite() and sampled.y > 0.48 else Vector3.UP
	var node: Node = rig
	while node != null:
		if node is CharacterBody3D:
			var body := node as CharacterBody3D
			if body.is_on_floor():
				var normal := body.get_floor_normal()
				if normal.y > 0.48:
					return normal
			break
		node = node.get_parent()
	return Vector3.UP

static func _strike_yaw(rig: Node3D, at: Transform3D, limit: float) -> float:
	if rig.has_method("swing_weapon_class") and rig.has_method("get_blade_tip"):
		for hand in ["right", "left"]:
			if str(rig.call("swing_weapon_class", hand)).is_empty(): continue
			var tip: Vector3 = rig.call("get_blade_tip", hand)
			var local := at.affine_inverse() * tip
			if local.is_finite() and local.z < -0.15:
				return clampf(atan2(-local.x, -local.z), -limit, limit)
	return 0.0



static func _blow(parent: Node3D, at: Transform3D, key: StringName, rock: Callable,
		dust: Callable, kind: int, seconds: float) -> void:
	for skin in 2:
		var mat := ShaderMaterial.new()
		mat.shader = QUARRY if skin == 0 else SILT
		mat.set_shader_parameter(&"kind", kind)
		var mesh := Atelier.mesh(key, rock) if skin == 0 else Atelier.mesh(StringName(str(key) + "/silt"), dust)
		var mark := Atelier.flash(parent, at, mesh, mat, seconds)
		# Shader-displaced bounds, in the same floor frame as the sculpture.
		var radius := 3.1 if kind == FAULT or kind == SWEEP else 2.45
		mark.custom_aabb = AABB(Vector3(-radius, -0.7, -radius), Vector3(radius * 2.0, 2.1, radius * 2.0))


static func _ray(angle: float) -> Vector3:
	return Vector3(sin(angle), 0.0, -cos(angle))


static func _v(i: int, salt: int) -> float:
	return fposmod(sin(float(i * 61 + salt * 337 + 9)) * 9372.714, 1.0)


# A fractured stone rather than a point: bruised foot, freshly split face,
# rounded-off edge, lopsided cap. UV2 fixes the pivot for rigid-body motion.
# RGB is launch mass, delay, moving-vs-keyed; alpha is the exposed lithology.
static func _stone(pen, hub: Vector3, yaw: float, span: float, depth: float, height: float,
		seed_id: int, delay: float, loose: bool) -> void:
	var axis := _ray(yaw)
	var crosswise := _ray(yaw + PI * 0.5)
	var pivot := Vector2(hub.x, hub.z)
	var mass := clampf((span + depth + height) * 0.68, 0.025, 0.97)
	var ink := Color(mass, delay, 0.5 if loose else 0.0, 0.0)
	var n := 5 + seed_id % 3
	var foot := PackedVector3Array()
	var edge := PackedVector3Array()
	var crown := PackedVector3Array()
	var crown_center := hub + axis * (depth * 0.16) + Vector3.UP * height
	for j in n:
		var a := TAU * (j + 0.29 * _v(seed_id, j + 1)) / n
		var arm := (crosswise * span * cos(a) + axis * depth * sin(a)) * lerpf(0.76, 1.13, _v(seed_id, 11 + j))
		var ledge := height * (0.43 + 0.22 * sin(a) + 0.25 * _v(seed_id, j + 21))
		foot.append(hub + arm * 0.86 - axis * depth * 0.11 - Vector3.UP * minf(0.05, height * 0.18))
		edge.append(hub + arm + Vector3.UP * ledge)
		crown.append(hub + arm * lerpf(0.72, 0.91, _v(seed_id, j + 31)) + axis * depth * 0.08 + Vector3.UP * (ledge + height * 0.19))
	for j in n:
		var k := (j + 1) % n
		ink.a = 0.10 + 0.16 * _v(seed_id, j)
		pen.quad(foot[j], foot[k], edge[k], edge[j], ink, pivot)
		ink.a = 0.49 + 0.34 * _v(seed_id, j + 23)
		pen.quad(edge[j], edge[k], crown[k], crown[j], ink, pivot)
		ink.a = 0.47 + 0.19 * _v(seed_id, j + 8)
		pen.tri(crown_center, crown[j], crown[k], ink, pivot)
		ink.a = 0.04
		pen.tri(hub - Vector3.UP * minf(0.05, height * 0.18), foot[k], foot[j], ink, pivot)


static func _wheel(pen) -> void:
	# A short oblique gouge ending in a heavy toe, not a paved sector.
	var heel := Vector3(-0.48, 0, -0.89)
	var toe := Vector3(0.54, 0, -1.31)
	for i in 5:
		var t := float(i) / 4.0
		var at := heel.lerp(toe, t) + Vector3.FORWARD * (0.09 * _v(i, 8))
		_stone(pen, at, 1.12, 0.12 + 0.14 * t, 0.13 + 0.06 * _v(i, 9),
				0.12 + 0.22 * t, i, 0.12 * t, false)
	for i in 17:
		var t := _v(i, 61)
		var at := heel.lerp(toe, t) + Vector3.FORWARD * (0.25 * _v(i, 7))
		_pebble(pen, at, 1.12, i + 30, t * 0.14, 0.10)


static func _pebble(pen, hub: Vector3, angle: float, i: int, delay: float, max_size: float) -> void:
	var size := 0.026 + max_size * pow(_v(i, 81), 2.2)
	_stone(pen, hub, angle + 1.8 * _v(i, 84), size, size * (0.63 + 0.41 * _v(i, 1)),
			size * (0.62 + 0.76 * _v(i, 2)), i, delay + _v(i, 17) * 0.038, true)


static func _fault(pen) -> void:
	# Three torn shelves of one travelling front. The gaps show the hit body;
	# the rear half never visits the caster's heels.
	_fault_shelf(pen, -1.76, -0.38, 10)
	_fault_shelf(pen, -0.31, 0.41, 31)
	_fault_shelf(pen, 0.50, 1.57, 49)
	for i in 28:
		var a := lerpf(-1.66, 1.54, _v(i, 11))
		var t := _v(i, 51)
		_pebble(pen, _ray(a) * (1.04 + 1.42 * t), a, i + 171, t * 0.44, 0.11)


static func _fault_shelf(pen, first: float, last: float, seed_id: int) -> void:
	# In section: undercut sole, raw face, chipped rim, weathered backslope.
	# The camera sees the exposed face on the INSIDE of the moving bow.
	var previous := PackedVector3Array()
	var faces := PackedFloat32Array([0.09, 0.35, 0.64, 0.93, 0.80])
	for i in 13:
		var t := float(i) / 12.0
		var ray := _ray(lerpf(first, last, t))
		var taper := pow(maxf(0.0, sin(PI * t)), 0.58)
		var h := (0.38 + 0.16 * _v(i, seed_id)) * taper
		var width := (0.21 + 0.10 * _v(i + 1, seed_id)) * taper
		var base := ray * (1.14 + 0.10 * sin(t * 7.0 + seed_id) + 0.05 * _v(i, seed_id))
		var section := PackedVector3Array([base - ray * width * 0.61,
			base - ray * width * 0.69 + Vector3.UP * h * 0.29,
			base - ray * width + Vector3.UP * h * 0.81,
			base - ray * width * 0.72 + Vector3.UP * h,
			base + ray * width * 0.12 + Vector3.UP * h * 0.83,
			base + ray * width])
		if i > 0:
			for j in faces.size():
				pen.quad(previous[j], section[j], section[j + 1], previous[j + 1],
						Color(1, 0, 1, faces[j]), Vector2(seed_id, 0))
		previous = section


static func _swept_grit(pen) -> void:
	for i in 35:
		var t := float(i) / 34.0
		var a := lerpf(-1.55, 1.49, t)
		var at := _ray(a) * (1.57 + 0.57 * _v(i, 37))
		_pebble(pen, at, a, 241 + i, t * 0.49, 0.078)


static func _cleft(pen) -> void:
	# A closed saddle in section. The almost-black sole is visible *between*
	# the two broken ironstone shoulders; nothing stamps a blade into the sky.
	var last := PackedVector3Array()
	var faces := PackedFloat32Array([0.04, 0.14, 0.55, 0.73, 0.29, 0.02, 0.22, 0.64, 0.45, 0.12])
	for i in 15:
		var t := float(i) / 14.0
		var z := -0.64 - 1.51 * t
		var axis := 0.13 * t + 0.044 * sin(t * 10.0)
		var profile := 0.055 + 0.945 * pow(maxf(0.0, sin(t * PI)), 0.68)
		var l := profile * (0.24 + 0.12 * _v(i, 53))
		var r := profile * (0.19 + 0.12 * _v(i, 12))
		var h := profile * (0.20 + 0.13 * _v(i, 8))
		var section := PackedVector2Array([Vector2(-l, -0.05), Vector2(r, -0.05),
			Vector2(r, 0.028), Vector2(r * 0.63, h * 0.90), Vector2(r * 0.37, h * 0.81),
			Vector2(r * 0.17, 0.025), Vector2(-l * 0.15, 0.024), Vector2(-l * 0.35, h * 1.10),
			Vector2(-l * 0.55, h * 1.06), Vector2(-l, 0.034)])
		var ring := PackedVector3Array()
		for p in section:
			ring.append(Vector3(axis + p.x, p.y, z))
		for j in ring.size():
			var k := (j + 1) % ring.size()
			var ink := Color(1, 0, 1, faces[j])
			if i > 0:
				pen.quad(last[j], ring[j], ring[k], last[k], ink)
		# Caps at the pointed ends are split across the floor (nonconvex profile).
		if i == 0 or i == 14:
			var cap := Color(1, 0, 1, 0.2)
			for j in range(2, 9):
				var low_a := Vector3(ring[j].x, -0.05, z)
				var low_b := Vector3(ring[j + 1].x, -0.05, z)
				if i == 0: pen.quad(low_a, ring[j], ring[j + 1], low_b, cap)
				else: pen.quad(low_b, ring[j + 1], ring[j], low_a, cap)
		last = ring
	for i in 14:
		var t := _v(i, 35)
		var flank := 1.0 if i % 2 == 0 else -1.0
		_pebble(pen, Vector3(flank * (0.15 + 0.22 * _v(i, 1)), 0, -0.78 - t * 1.16),
				flank, i + 308, 0.08 + 0.11 * t, 0.10)


# Irregular, closed rollers of silt. The nose of each cross-section barrels
# over its undercut foot. Ends shrink to a pin; there is no sheet behind them.
static func _roller(pen, start: Vector3, end: Vector3, bow: float, width: float,
		height: float, seed_id: int, tone: Color) -> void:
	var along := (end - start).normalized()
	var across := along.cross(Vector3.UP).normalized()
	var rings: Array[PackedVector3Array] = []
	for i in 16:
		var t := float(i) / 15.0
		var env := 0.03 + 0.97 * pow(maxf(0.0, sin(PI * t)), 0.70)
		var center := start.lerp(end, t) + across * (bow * sin(PI * t))
		var ring := PackedVector3Array()
		for j in 10:
			var a := TAU * j / 10.0
			var fold := 1.0 + 0.17 * sin(17.0 * t + 2.0 * a + seed_id) + 0.10 * sin(26.0 * t - 3.0 * a)
			var y := 0.5 + 0.5 * sin(a)
			ring.append(center + across * width * env * (cos(a) * fold + 0.48 * y * y)
					+ Vector3.UP * (0.016 + height * env * y * fold))
		rings.append(ring)
	pen.loft(rings, tone, Vector2(0.0, float(seed_id) * 0.061))


static func _kick_dust(pen) -> void:
	_roller(pen, Vector3(-0.56,0,-0.91), Vector3(0.67,0,-1.38), 0.08, 0.17, 0.31, 1, Color(0.65,0.49,0.31))
	_roller(pen, Vector3(0.18,0,-1.11), Vector3(0.72,0,-1.32), -0.09, 0.18, 0.23, 3, Color(0.50,0.39,0.28))


static func _fault_dust(pen) -> void:
	# Fines boil off just behind the exposed face, in discontinuous handfuls.
	for i in 10:
		var a := lerpf(-1.69, 1.53, (float(i) + 0.46) / 10.0)
		var extent := 0.11 + 0.07 * _v(i, 23)
		var r := 0.95 + 0.11 * _v(i, 10)
		_roller(pen, _ray(a - extent) * r, _ray(a + extent) * r, 0.07,
				0.10 + 0.09 * _v(i, 15), 0.21 + 0.17 * _v(i, 6), i + 2,
				Color(0.68, 0.54, 0.38).lerp(Color(0.53, 0.46, 0.40), _v(i, 9)))


static func _pressure(pen) -> void:
	# One curled pressure head and its two shorter returning toes, not 220
	# degrees of still air. The shader advects this whole head along the cut.
	_roller(pen, Vector3(-0.87,0,-1.67), Vector3(0.89,0,-1.69), -0.28, 0.28, 0.32, 4, Color(0.70,0.61,0.48))
	_roller(pen, Vector3(-1.03,0,-1.41), Vector3(0.29,0,-1.77), -0.16, 0.20, 0.23, 6, Color(0.47,0.42,0.33))
	_roller(pen, Vector3(0.35,0,-1.74), Vector3(1.02,0,-1.62), 0.12, 0.15, 0.19, 7, Color(0.68,0.59,0.46))


static func _vent(pen) -> void:
	_roller(pen, Vector3(-0.08,0,-0.80), Vector3(-0.21,0,-1.48), 0.04, 0.09, 0.28, 1, Color(0.50,0.42,0.36))
	_roller(pen, Vector3(0.16,0,-1.32), Vector3(0.21,0,-1.98), -0.04, 0.10, 0.23, 5, Color(0.41,0.36,0.32))
