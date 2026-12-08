extends RefCounted
## Offline fit of ONE freshly evaluated Ranger pose. All positions, additive turns
## and errors below are in Skeleton3D space (+X left, +Y up, +Z forward).

const SIDES := ["l", "r"]
const CHANNELS := {"hip": 3, "twist": 5, "lf": 4, "rf": 4, "lh": 3, "rh": 3,
	"left_rot": 3, "right_rot": 3}
const EPS := 0.000001 # metres; comparison tolerance, not an extension margin

var max_foot_error: float = 0.0
var max_hand_error: float = 0.0
var _skel: Skeleton3D
var _bone := {}
var _legs: Array[Vector3i] = []
var _arms: Array[Vector3i] = []
var _lateral: Array[Vector3] = [] # lateral tread axes, in ankle-local coordinates

func _fail(reason: String) -> bool:
	push_error("Performance fit: " + reason)
	return false

func setup(skel: Skeleton3D) -> bool:
	_skel = null
	_bone.clear()
	_legs.clear()
	_arms.clear()
	_lateral.clear()
	if not is_instance_valid(skel):
		return _fail("setup needs the sampled Ranger Skeleton3D")
	var parents := {"root": "", "pelvis": "root", "spine_01": "pelvis", "spine_02": "spine_01",
		"spine_03": "spine_02", "neck_01": "spine_03", "Head": "neck_01"}
	for side: String in SIDES:
		var s := "_" + side
		parents["clavicle" + s] = "spine_03"
		parents["upperarm" + s] = "clavicle" + s
		parents["lowerarm" + s] = "upperarm" + s
		parents["hand" + s] = "lowerarm" + s
		parents["thigh" + s] = "pelvis"
		parents["calf" + s] = "thigh" + s
		parents["foot" + s] = "calf" + s
		parents["ball" + s] = "foot" + s
		parents["ball_leaf" + s] = "ball" + s
	for label: String in parents:
		var id := skel.find_bone(label)
		if id < 0:
			return _fail("missing Ranger bone '%s'" % label)
		var parent := skel.get_bone_parent(id)
		var actual := "" if parent < 0 else String(skel.get_bone_name(parent))
		if actual != parents[label]:
			return _fail("'%s' needs parent '%s', found '%s'" % [label, parents[label], actual])
		_bone[label] = id
	for side: String in SIDES:
		var s := "_" + side
		var leg := Vector3i(_bone["thigh" + s], _bone["calf" + s], _bone["foot" + s])
		_legs.append(leg)
		_arms.append(Vector3i(_bone["upperarm" + s], _bone["lowerarm" + s], _bone["hand" + s]))
		var ankle := skel.get_bone_global_rest(leg.z)
		var toe := skel.get_bone_global_rest(_bone["ball" + s])
		var across := Vector3.UP.cross(toe.origin - ankle.origin)
		if not across.is_finite() or across.length() < EPS or not ankle.basis.is_finite() or ankle.basis.determinant() <= 0.0:
			return _fail("cannot measure %s boot lateral axis from foot/ball rest transforms" % side)
		_lateral.append(ankle.basis.inverse() * across.normalized())
	_skel = skel
	return true

func _pose(id: int) -> Transform3D:
	return _skel.get_bone_global_pose(id)

func _pos(id: int) -> Vector3:
	return _pose(id).origin

# Write only the requested channel. In particular, no global-pose setter may
# decompose a solved transform back into a slightly different link length/scale.
func _orient(id: int, global_rot: Quaternion) -> void:
	var parent := _pose(_skel.get_bone_parent(id)).basis.get_rotation_quaternion()
	_skel.set_bone_pose_rotation(id, (parent.inverse() * global_rot).normalized())

func _turn(id: int, delta: Quaternion) -> void:
	if delta != Quaternion.IDENTITY:
		_orient(id, delta * _pose(id).basis.get_rotation_quaternion())

func _shift_pelvis(offset: Vector3) -> void:
	if offset != Vector3.ZERO:
		var parent := _pose(_bone.root).basis
		_skel.set_bone_pose_position(_bone.pelvis, _skel.get_bone_pose_position(_bone.pelvis) + parent.inverse() * offset)

func _xyz(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])

func _rotation(yaw: float, pitch: float, bank: float) -> Quaternion:
	return Quaternion(Vector3.UP, deg_to_rad(yaw)) * Quaternion(Vector3.RIGHT, deg_to_rad(pitch)) * Quaternion(Vector3.BACK, deg_to_rad(bank))

func _body(hip: Vector3, twist: Array) -> void:
	_shift_pelvis(hip)
	_turn(_bone.pelvis, _rotation(twist[0], 0, 0))
	# Fractional powers of one skeleton-space swing compose to exactly the
	# requested chest delta, regardless of the source's local spine frames.
	var chest := _rotation(twist[1], twist[2], twist[3])
	for i in 3:
		var id: int = [_bone.spine_01, _bone.spine_02, _bone.spine_03][i]
		_turn(id, Quaternion.IDENTITY.slerp(chest, [0.25, 0.33, 0.42][i]))
	var head := _rotation(float(twist[4]) * 0.5, 0, 0)
	_turn(_bone.neck_01, head)
	_turn(_bone.Head, head)

func _boot_target(i: int, a: Array) -> Transform3D:
	var foot := _pose(_legs[i].z)
	var target := foot.translated(_xyz(a))
	if float(a[3]) == 0.0:
		return target
	var rock := Basis((foot.basis * _lateral[i]).normalized(), deg_to_rad(a[3]))
	target.basis = rock * foot.basis
	var side: String = SIDES[i]
	var sign_x := 1.0 if i == 0 else -1.0
	var ball := _pose(_bone["ball_" + side])
	var tip := _pose(_bone["ball_leaf_" + side])
	# Same five skin landmarks as Archer._boot_low_point. Keep the original
	# lowest height + keyed lift (not y=0), even for an airborne or turning shoe.
	var points: Array[Vector3] = [foot * Vector3(-0.026 * sign_x, 0.029, 0.086),
		foot * Vector3(0.042 * sign_x, 0.079, 0.060), foot * Vector3(-0.033 * sign_x, 0.092, 0.054),
		ball * Vector3(-0.062 * sign_x, 0.048, -0.018), tip * Vector3(-0.007 * sign_x, 0.034, -0.003)]
	var before := INF
	var after := INF
	for point in points:
		var v := point - foot.origin
		before = minf(before, v.y)
		after = minf(after, (rock * v).y)
	target.origin.y += before - after
	return target

func _reach(chain: Vector3i) -> Vector2:
	var mid := _pos(chain.y)
	var a := mid.distance_to(_pos(chain.x))
	var b := mid.distance_to(_pos(chain.z))
	return _shell(a, b, _pos(chain.x).distance_to(_pos(chain.z)))

func _shell(a: float, b: float, sampled: float) -> Vector2:
	# Stay just inside straight/folded singularities. Never contract a source
	# pose already closer to a boundary: zero requested travel remains feasible.
	return Vector2(minf(absf(a-b) + 0.0003, sampled), maxf(a+b - 0.0006, sampled))

func _inside(point: Vector3, center: Vector3, radii: Vector2) -> bool:
	var r := point.distance_to(center)
	return r >= radii.x - EPS and r <= radii.y + EPS

func _perpendicular(axis: Vector3) -> Vector3:
	return (Vector3.UP if absf(axis.y) < 0.8 else Vector3.RIGHT).slide(axis).normalized()

# Closest common translation inside BOTH measured reach shells. A closest point
# is the request itself, its projection onto one boundary, or a point on the
# intersection circle of two boundaries. Also try pure vertical correction first
# for legs, so a long step normally seats the hips without shifting the stance.
func _common(want: Vector3, c: Array[Vector3], r: Array[Vector2], seat: bool) -> Vector3:
	if _inside(want, c[0], r[0]) and _inside(want, c[1], r[1]):
		return want
	var choices: Array[Vector3] = []
	if seat:
		for i in 2:
			var horizontal_sq := c[i].x * c[i].x + c[i].z * c[i].z
			for radius: float in [r[i].x, r[i].y]:
				var h_sq := radius * radius - horizontal_sq
				if h_sq >= 0.0:
					var h := sqrt(h_sq)
					choices.append(Vector3.UP * (c[i].y - h))
					choices.append(Vector3.UP * (c[i].y + h))
		var vertical := _nearest(choices, want, c, r)
		if vertical.is_finite():
			return vertical
		choices.clear()
	for i in 2:
		var dir := (want - c[i]).normalized()
		if dir == Vector3.ZERO:
			dir = (c[1-i] - c[i]).normalized()
			if dir == Vector3.ZERO:
				dir = Vector3.RIGHT
		choices.append(c[i] + dir * r[i].x)
		choices.append(c[i] + dir * r[i].y)
	var separation := c[0].distance_to(c[1])
	if separation > EPS:
		var axis := (c[1] - c[0]) / separation
		var radial := (want - c[0]).slide(axis)
		radial = radial.normalized() if radial.length() > EPS else _perpendicular(axis)
		for a: float in [r[0].x, r[0].y]:
			for b: float in [r[1].x, r[1].y]:
				if separation > a+b+EPS or separation < absf(a-b)-EPS:
					continue
				var along := (a*a - b*b + separation*separation) / (2.0 * separation)
				choices.append(c[0] + axis*along + radial*sqrt(maxf(0.0, a*a - along*along)))
	# With carried arms the unmodified sample is always a feasible witness.
	choices.append(Vector3.ZERO)
	return _nearest(choices, want, c, r)

func _nearest(choices: Array[Vector3], want: Vector3, c: Array[Vector3], r: Array[Vector2]) -> Vector3:
	var best := Vector3.INF
	var cost := INF
	for p in choices:
		var d := p.distance_squared_to(want)
		if d < cost and _inside(p, c[0], r[0]) and _inside(p, c[1], r[1]):
			best = p
			cost = d
	return best

# Shortest swing; the pole resolves the half-turn ambiguity without relying
# on the engine's arbitrary antiparallel axis. Unit vectors in, unit quat out.
func _swing(start: Vector3, end: Vector3, pole: Vector3) -> Quaternion:
	var axis := start.cross(end)
	var sine := axis.length()
	var cosine := clampf(start.dot(end), -1.0, 1.0)
	if sine > EPS:
		return Quaternion(axis / sine, atan2(sine, cosine))
	if cosine >= 0.0:
		return Quaternion.IDENTITY
	var hinge := pole.slide(start)
	return Quaternion(hinge.normalized() if hinge.length() > EPS else _perpendicular(start), PI)

func _solve(chain: Vector3i, target: Vector3, orientation: Quaternion) -> bool:
	var base := _pose(chain.x)
	var mid := _pose(chain.y)
	var end := _pose(chain.z)
	var upper := mid.origin - base.origin
	var lower := end.origin - mid.origin
	var a := upper.length()
	var b := lower.length()
	if minf(a, b) < EPS or not target.is_finite():
		return _fail("invalid target or zero-length link at %s; inspect sampled translations" % _skel.get_bone_name(chain.x))
	if end.origin.distance_to(target) > EPS:
		var old_line := end.origin - base.origin
		var line := target - base.origin
		var old_axis := old_line.normalized() if old_line.length() > EPS else _perpendicular(upper.normalized())
		var axis := line.normalized() if line.length() > EPS else old_axis
		var shell := _shell(a, b, old_line.length())
		var d := clampf(line.length(), shell.x, shell.y)
		var pole := upper.slide(old_axis)
		var bend_height := pole.length()
		if bend_height < 0.005:
			# A sub-mm elbow bend does not define a reliable plane. Blend the
			# source pole with the transported anatomical hint before aiming;
			# never depend on solve order or the preceding frame.
			var rest := _skel.get_bone_global_rest(chain.x)
			var rest_axis := (_skel.get_bone_global_rest(chain.z).origin - rest.origin).normalized()
			var rest_bend := (_skel.get_bone_global_rest(chain.y).origin - rest.origin).slide(rest_axis)
			var hint := (base.basis * (rest.basis.inverse() * rest_bend)).slide(old_axis)
			if hint.length() < EPS:
				hint = (base.basis * _perpendicular((base.basis.inverse() * old_axis).normalized())).slide(old_axis)
			hint = hint.normalized()
			if bend_height > EPS:
				var angle := hint.signed_angle_to(pole.normalized(), old_axis)
				pole = hint.rotated(old_axis, angle * smoothstep(0.0005, 0.005, bend_height))
			else:
				pole = hint
		pole = pole.normalized()
		var transport := _swing(old_axis, axis, pole)
		var bend := (transport * pole).slide(axis).normalized()
		var along := (a*a - b*b + d*d) / (2.0*d) if d > EPS else 0.0
		var top := axis*along + bend*sqrt(maxf(0.0, a*a - along*along))
		var bottom := axis*d - top
		# Move the sampled bend plane as a whole, then flex inside it. Aim each
		# measured segment from its own sampled basis, keeping its axial twist.
		var hinge := axis.cross(bend)
		_orient(chain.x, _swing(transport * (upper/a), top.normalized(), hinge) * transport * base.basis.get_rotation_quaternion())
		_orient(chain.y, _swing(transport * (lower/b), bottom.normalized(), hinge) * transport * mid.basis.get_rotation_quaternion())
		var residual := _pos(chain.z).distance_to(base.origin + axis*d)
		if not is_finite(residual) or residual > 0.0001:
			return _fail("%s two-link fit missed its feasible target by %.6f m; inspect sampled scale and link geometry" % [_skel.get_bone_name(chain.z), residual])
		_orient(chain.z, orientation)
	elif not end.basis.get_rotation_quaternion().is_equal_approx(orientation):
		_orient(chain.z, orientation)
	return true

func apply(key: Dictionary) -> bool:
	max_foot_error = 0.0
	max_hand_error = 0.0
	if not is_instance_valid(_skel):
		return _fail("call setup successfully before apply")
	var identity := true
	for label: String in CHANNELS:
		if not key.has(label) and label in ["left_rot", "right_rot"]:
			continue
		var channel: Variant = key.get(label)
		if not channel is Array or channel.size() != CHANNELS[label]:
			return _fail("'%s' needs an Array of %d numbers" % [label, CHANNELS[label]])
		for v: Variant in channel:
			if typeof(v) not in [TYPE_FLOAT, TYPE_INT] or not is_finite(float(v)):
				return _fail("'%s' contains a non-finite or non-numeric component" % label)
			if float(v) != 0.0:
				identity = false
	if identity:
		return true # Bit-exact source, including extended limbs and untouched local TRS.
	for id: int in _bone.values():
		var pose := _pose(id)
		if not pose.is_finite() or pose.basis.determinant() <= 0.0:
			return _fail("invalid sampled transform for '%s'; inspect the source clip" % _skel.get_bone_name(id))
	var boots: Array[Transform3D] = [_boot_target(0, key.lf), _boot_target(1, key.rf)]
	_body(_xyz(key.hip), key.twist)
	var centers: Array[Vector3] = []
	var radii: Array[Vector2] = []
	for i in 2:
		centers.append(boots[i].origin - _pos(_legs[i].x))
		radii.append(_reach(_legs[i]))
	var seat := _common(Vector3.ZERO, centers, radii, true)
	if not seat.is_finite():
		return _fail("no common pelvis position reaches both boots; reduce foot separation or pelvis yaw (thigh-relative targets %s, reaches %s m)" % [centers, radii])
	_shift_pelvis(seat)
	for i in 2:
		if not _solve(_legs[i], boots[i].origin, boots[i].basis.get_rotation_quaternion()):
			return false
		max_foot_error = maxf(max_foot_error, _pos(_legs[i].z).distance_to(boots[i].origin))

	# Sample wrists AFTER the torso and seating: zero hand offsets carry the
	# unmodified grip and socket orientations rigidly with the chest.
	var offsets: Array[Vector3] = [_xyz(key.lh), _xyz(key.rh)]
	var coupled := offsets[0] == offsets[1]
	var shared := offsets[0]
	if coupled and shared != Vector3.ZERO:
		for i in 2:
			centers[i] = _pos(_arms[i].x) - _pos(_arms[i].z)
			radii[i] = _reach(_arms[i])
		shared = _common(shared, centers, radii, false)
		if not shared.is_finite():
			return _fail("cannot preserve the two-hand grip; inspect sampled shoulder/elbow/wrist transforms")
	for i in 2:
		var wrist := _pose(_arms[i].z)
		var rot := _xyz(key.get("left_rot" if i == 0 else "right_rot", [0, 0, 0]))
		var orientation := _rotation(rot.x, rot.y, rot.z) * wrist.basis.get_rotation_quaternion()
		var desired := wrist.origin + offsets[i]
		if not _solve(_arms[i], wrist.origin + shared if coupled else desired, orientation):
			return false
		# Report distance to AUTHORED target, not the already reachable projection.
		max_hand_error = maxf(max_hand_error, _pos(_arms[i].z).distance_to(desired))
	return true
