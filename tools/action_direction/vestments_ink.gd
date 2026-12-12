extends RefCounted
## Offline pages. Metres, +Y up, -Z downrange. No placement queries or clocks here.
const Pen = preload("res://tools/action_direction/ink_pen.gd")

const HONEY := Color("ffd689")
const PEARL := Color("fff3c9")
const WATER := Color("50ece9")
const BRASS := Color("e9ad51")
const COAL := Color("77332a")
const LAVA := Color("ff8c37")
const SLATE := Color("434751")
const GRANITE := Color("938c81")
const LOAM := Color("74513a")
const SILT := Color("bf9367ac")


static func bake(book: Dictionary) -> void:
	_focus(book)
	_force_wall(book)
	_hearth(book)
	_stone(book)
	_binding(book)
	_cordial(book)
	_charge(book)
	_dash(book)


# A fluted strip has a back as well as a face; its ridge twists with the path.
# widths are HALF widths. Thin glints on the ridge don't carry its silhouette.
static func _fold(p, path: PackedVector3Array, across: Vector3, widths: PackedFloat32Array, depth: float, pigment: Color, ridge: Color, heat: float) -> void:
	var last := PackedVector3Array()
	var spine := PackedVector3Array()
	for i in path.size():
		var tangent := (path[mini(i + 1, path.size() - 1)] - path[maxi(0, i - 1)]).normalized()
		var side := across.slide(tangent).normalized()
		var rise := tangent.cross(side) * depth * widths[i]
		var pos := path[i]
		var ring := PackedVector3Array([pos - side * widths[i], pos + rise, pos + side * widths[i], pos - rise * 0.65])
		spine.append(ring[1])
		if i == 0:
			p.face(ring[0], ring[1], ring[2], pigment, heat)
			p.face(ring[0], ring[2], ring[3], pigment, heat)
		else:
			for j in 4:
				var k := (j + 1) % 4
				var tone := pigment.lightened(0.12) if j == 1 else pigment
				p.face(last[j], ring[j], ring[k], tone, heat)
				p.face(last[j], ring[k], last[k], tone, heat)
			if i == path.size() - 1:
				p.face(ring[0], ring[2], ring[1], pigment, heat)
				p.face(ring[0], ring[3], ring[2], pigment, heat)
		last = ring
	p.tube(spine, minf(0.010, widths[1] * 0.16), ridge, heat + 0.18)


static func _focus(book: Dictionary) -> void:
	var p = Pen.page(book, "focus/load", "chest", 0.20, true)
	var heart := Vector3(0, 0.03, -0.19)
	# A few long crossings, not a spherical particle explosion played backwards.
	for i in 21:
		var a := i * 2.39996
		var arm := Vector3(cos(a) * (0.93 + 0.16 * (i % 3)), sin(a) * 0.69, sin(2.0 * a) * 0.78)
		var bend := Vector3(-arm.y, arm.x, 0) * 0.12
		p.motion(-arm * 0.96, bend, 0.022 * (i % 4), 1.0)
		p.shard(heart + arm, -arm.normalized(), 0.068 if i % 3 else 0.125, 0.025, HONEY if i % 3 else PEARL, 0.52)
		if i % 4 == 0:
			p.stroke(PackedVector3Array([heart + arm, heart + arm * 0.91 + bend * 0.12, heart + arm * 0.76 + bend * 0.15]), 0.025, Color("e5c58bba"), Vector3.BACK, 0.42)
	p.finish()

	p = Pen.page(book, "focus/ward", "chest", 0.32, true)
	# The exhale opens like the two sides of a bellows; the middle stays clear.
	for s in [-1.0, 1.0]:
		var v := float(s)
		p.motion(Vector3(v * 0.23, 0.035, -0.17), Vector3.UP * 0.045)
		_fold(p, PackedVector3Array([heart, Vector3(v * 0.13, 0.10, -0.205), Vector3(v * 0.22, 0.11, -0.12), Vector3(v * 0.31, 0.065, -0.025)]), Vector3.UP, PackedFloat32Array([0.003, 0.035, 0.022, 0.002]), 0.57, HONEY, PEARL, 0.54)
	p.finish()
	p = Pen.page(book, "focus/ward@steel", "blade", 0.29, true)
	# Only this page uses fitted blade depth: -Z=1 is the real point. The
	# small pressure front stays on the steel even as the wielder turns it.
	for i in 3:
		var z := -0.052 - i * 0.018
		p.motion(Vector3.FORWARD * (0.902 - i * 0.018), Vector3.ZERO, 0.08 + 0.095 * i, 0.81 + 0.083 * i)
		p.tube(PackedVector3Array([Vector3(-0.055, 0.018, z + 0.035), Vector3(0, 0.038, z - 0.010), Vector3(0.055, 0.018, z + 0.035)]), 0.012 - 0.002 * i, HONEY, 0.78)
	p.finish()
	p = Pen.page(book, "focus/ward@point", "tip", 0.32, true)
	p.motion(Vector3.FORWARD * 0.095, Vector3.ZERO, 0.54, 1.0)
	p.shard(Vector3(0, 0.018, 0.10), Vector3(1, 0.35, -0.20), 0.255, 0.022, PEARL, 1.0)
	p.shard(Vector3(0, 0.02, 0.11), Vector3(0.1, 0.25, -1), 0.15, 0.019, HONEY, 0.8)
	p.finish()
	p = Pen.page(book, "focus/vest", "chest", 4.0, true)
	# A small, open almond-shaped gold clasp. No defensive bubble.
	for s in [-1.0, 1.0]:
		var v := float(s)
		_fold(p, PackedVector3Array([heart + Vector3.UP * 0.115, heart + Vector3(v * 0.06, 0.032, -0.024), heart + Vector3(v * 0.048, -0.042, -0.014), heart - Vector3.UP * 0.11]), Vector3.RIGHT, PackedFloat32Array([0.003, 0.020, 0.016, 0.002]), 0.75, BRASS, HONEY, 0.22)
	p.finish()


# Point-top honeycomb, with a thick edge and a convex polished front, not a decal.
static func _lens(p, center: Vector3, r: float, deep: float, rim: Color, glass: Color) -> void:
	var lip := PackedVector3Array()
	var toe := PackedVector3Array()
	for i in 6:
		var a := PI * 0.5 + i * TAU / 6.0
		var radial := Vector3(cos(a), sin(a), 0) * r
		lip.append(center + radial)
		toe.append(center + radial * 0.85 + Vector3.BACK * deep)
	for i in 6:
		var j := (i + 1) % 6
		p.face(lip[i], lip[j], center + Vector3.FORWARD * deep * 0.38, glass.lightened(i % 3 * 0.11), 0.23)
		p.face(toe[i], lip[j], lip[i], rim, 0.28)
		p.face(toe[i], toe[j], lip[j], rim.darkened(0.2), 0.18)
		p.face(toe[j], toe[i], center + Vector3.BACK * deep, glass, 0.08)
	lip.append(lip[0])
	p.tube(lip, r * 0.065, rim, 0.57)


static func _force_wall(book: Dictionary) -> void:
	var p = Pen.page(book, "energy_shield/load", "left_hand", 0.42, true)
	for i in 6:
		var a := PI * 0.5 + TAU * i / 6
		var arm := Vector3(cos(a), sin(a), 0)
		p.motion(-arm * 0.09 + Vector3.FORWARD * 0.08, Vector3.ZERO, i % 2 * 0.15, 1.0)
		p.tube(PackedVector3Array([arm * 0.21, arm * 0.175 + Vector3.FORWARD * 0.04, arm * 0.14 + Vector3.FORWARD * 0.05]), 0.014, WATER if i % 2 else BRASS, 0.68)
	p.motion(Vector3.FORWARD * 0.034, Vector3.ZERO, 0.27, 1)
	_lens(p, Vector3.FORWARD * 0.045, 0.085, 0.035, BRASS, Color("3464775c"))
	p.finish()
	p = Pen.page(book, "energy_shield/ward", "left_hand", 0.48, false)
	# Rings of cells snap out from the palm, edges lag. Depth bows away from
	# the centreline so the thickness is legible even in profile.
	for q in range(-2, 3):
		for row in range(-2, 3):
			var shell := maxi(absi(q), maxi(absi(row), absi(q + row)))
			if shell > 2: continue
			var uv := Vector2(1.73205 * (q + 0.5 * row), 1.5 * row) * 0.218
			var c := Vector3(uv.x, uv.y, -0.17 + 0.16 * uv.length_squared())
			p.motion(Vector3.FORWARD * (0.36 - 0.07 * shell), Vector3.FORWARD * 0.055, 0.145 * shell, 0.86 + 0.07 * shell)
			_lens(p, c, 0.209, 0.092, Color("cbf4ff") if shell == 0 else Color("56c7ff"), Color("2779d838") if shell % 2 else Color("3057743c"))
			if shell == 2 and (q - row) % 3 == 0:
				var out := Vector3(uv.x, uv.y, -0.14).normalized()
				p.motion(out * 0.22, Vector3.UP * 0.04, 0.32, 0.94)
				p.spark(c + out * 0.18, out, 0.14, 0.023, PEARL)
	p.finish()
	p = Pen.page(book, "energy_shield/ward@footing", "support", 0.40)
	for i in 6:
		var a := TAU * i / 6
		var v := Vector3(-sin(a + 0.445), 0, -cos(a + 0.445))
		p.motion(v * 0.17, Vector3.ZERO, 0.12 + i % 2 * 0.07, 1)
		p.hoop(Vector3.UP * 0.023, Vector3.UP, 0.45, 0.018, WATER, a, 0.89)
	p.finish()
	p = Pen.page(book, "energy_shield/vest", "chest", 9.0, true)
	for i in 7:
		var a := TAU * i / 6.0
		var c := Vector3(0, -0.025, -0.48)
		if i < 6: c += Vector3(cos(a) * 0.268, sin(a) * 0.268, 0.055)
		_lens(p, c, 0.149, 0.052, Color("58bfff") if i < 6 else Color("b7f4ff"), Color("2e79cb35"))
	p.finish()


# Draped across back and sides, open over the breast and neck. Narrow at
# the yoke; fluted hem grows wider and leans away from the shoulder blades.
static func _drape(a: float, drop: float) -> Vector3:
	var width := 0.32 + 0.16 * drop + 0.045 * cos(a * 8.0) * drop
	return Vector3(width * sin(a), 0.21 - 0.66 * drop - 0.04 * absf(sin(a)), (0.16 + 0.17 * drop) * cos(a) + 0.045 * drop)


static func _hearth(book: Dictionary) -> void:
	var p = Pen.page(book, "ember_ward/load", "chest", 0.30, true)
	for i in 3:
		var path := PackedVector3Array()
		for j in 10:
			var t := float(j) / 9
			var a := lerpf(1.38, -1.94, t) + 0.07 * i
			path.append(Vector3(0.36 * sin(a), -0.14 + 0.33 * t + 0.050 * i + 0.036 * sin(t * TAU), -0.27 * cos(a)))
		# The strands cross the breast in order, travel round the left shoulder
		# and hand off to the first cinders on that side of the mantle.
		for j in 3:
			p.motion(Vector3(-0.07, 0.053, 0.048), Vector3.UP * 0.041, i * 0.057 + j * 0.14, 0.77 + j * 0.11)
			_fold(p, path.slice(j * 3, j * 3 + 4), Vector3.UP, PackedFloat32Array([0.012, 0.050 - i * 0.005, 0.042 - i * 0.004, 0.010]), 0.56, Color("c8431d"), Color("ffb45d"), 0.67)
	p.finish()
	p = Pen.page(book, "ember_ward/load@palm", "left_hand", 0.30, true)
	# A short loose end against open air, not a fireball held in the fingers.
	p.motion(Vector3(-0.078, 0.055, 0.043), Vector3.UP * 0.032, 0.41, 1.0)
	_fold(p, PackedVector3Array([Vector3(0.12, -0.048, 0.018), Vector3(0.057, -0.018, -0.037), Vector3(-0.014, 0.045, -0.058), Vector3(-0.081, 0.087, -0.048)]), Vector3.UP, PackedFloat32Array([0.004, 0.028, 0.036, 0.005]), 0.55, Color("d74c24"), HONEY, 0.64)
	p.finish()
	p = Pen.page(book, "ember_ward/ward", "chest", 0.54, true)
	# An inverted fan of fire: big overlapping tongues open behind the arms.
	for i in 11:
		var a := lerpf(-1.90, 1.90, i / 10.0)
		var tail := _drape(a, 0.94 - 0.17 * sin(i * 1.37))
		var out := Vector3(sin(a), 0, cos(a))
		var width_axis := Vector3(cos(a), 0, -sin(a))
		p.motion(out * (0.13 + 0.10 * absf(sin(a))) + Vector3.DOWN * 0.08, out * 0.18 + Vector3.UP * 0.12, 0.045 + i * 0.026, 1.0)
		_fold(p, PackedVector3Array([_drape(a, 0), _drape(a + 0.06, 0.21), _drape(a - 0.08, 0.48), tail, tail + out * 0.05 + Vector3.DOWN * (0.10 + 0.04 * (i % 3))]), width_axis, PackedFloat32Array([0.026, 0.083, 0.092, 0.05, 0.002]), 0.4, Color("ae3926") if i % 2 else Color("ef682e"), LAVA, 0.57)
		p.motion(out * 0.24 + Vector3.UP * (0.34 + 0.09 * (i % 3)), out * 0.07, 0.21 + 0.036 * (i % 4), 1)
		p.shard(_drape(a, 0.5), out + Vector3.UP * 2.0, 0.082, 0.033, HONEY if i % 3 == 0 else LAVA, 0.85)
		if i % 2 == 0:
			p.motion(out * 0.09 + Vector3.UP * 0.37, out * 0.08, 0.23 + 0.017 * i, 1)
			p.puff(_drape(a, 0.01) + out * 0.17, 0.30, Color("cf97696f"))
	p.finish()
	p = Pen.page(book, "ember_ward/vest", "chest", 6.0, true)
	# Six-sided clinker scales set into a continuous drape; each clinker has
	# a dull crust split by a raised incandescent seam, not a cyan wall tile.
	for row in 3:
		var n := 10 if row % 2 else 11
		for i in n:
			var a := (float(i) - (n - 1.0) / 2.0) * 0.36
			var t := 0.12 + row * 0.30
			var c := _drape(a, t)
			var out := Vector3(sin(a), 0, cos(a))
			var edge := PackedVector3Array()
			for j in 6:
				var theta := j * TAU / 6 + PI * 0.5
				edge.append(_drape(a + 0.207 * cos(theta), t + 0.20 * sin(theta)))
			var crown := c + out * 0.040
			for j in 6:
				p.face(edge[j], edge[(j + 1) % 6], crown, COAL.lightened(0.055 * ((i + j + row) % 4)), 0.23)
			p.tube(PackedVector3Array([edge[5], edge[0], edge[1]]), 0.008, LAVA, 0.52)
			if row == 2:
				var hem := _drape(a + 0.045, 1.01 + 0.11 * (i % 2))
				p.face(edge[0], edge[1], hem, Color("c65228"), 0.37)
				p.face(hem, edge[5], edge[0], COAL, 0.23)
			if (i + row) % 3 == 0:
				# A single slow breath travelling up the seams. Most of the
				# crust remains dark, including while the worn state loops.
				p.motion(out * 0.004, Vector3.ZERO, 0.09 + (2 - row) * 0.13, 0.70 + (2 - row) * 0.13)
				p.tube(PackedVector3Array([edge[5], crown, edge[2]]), 0.011, Color("ffad57"), 0.71)
				p.motion()
	p.finish()


# Cleaved pentagonal stone, broad top with stepped broken edge. The vein is
# pegged to the very same facet ridge: it does not float off the armour.
static func _slab(p, c: Vector3, x: Vector3, y: Vector3, thick: Vector3, salt: int) -> void:
	var lip := PackedVector3Array([c - x * 0.94 - y * 0.19, c - x * 0.54 + y * 0.82, c + x * 0.41 + y, c + x, c + x * 0.29 - y * 0.96, c - x * 0.46 - y * 0.73])
	var crown := c + thick + x * 0.15
	for i in 6:
		var j := (i + 1) % 6
		var col := SLATE.lerp(GRANITE, ((i + salt) % 5) * 0.15)
		p.face(lip[i], lip[j], crown, col, 0.04)
		p.face(lip[j], lip[i], c - thick * 0.45, col.darkened(0.20), 0.02)
	p.tube(PackedVector3Array([lip[1], crown, crown.lerp(lip[4], 0.48), lip[4]]), clampf(x.length() * 0.055, 0.003, 0.011), Color("e9a861"), 0.38)
	p.tube(PackedVector3Array([crown, crown.lerp(lip[3], 0.70)]), clampf(x.length() * 0.031, 0.002, 0.007), Color("cf9663"), 0.19)


static func _stone(book: Dictionary) -> void:
	# Chips gather along the two curled gauntlets, independently rig-mounted.
	for i in 2:
		var p = Pen.page(book, "stone_skin/load" if i == 0 else "stone_skin/load@left", "hand" if i == 0 else "left_hand", 0.20, true)
		var s := 1.0 if i == 0 else -1.0
		for k in 3:
			var c := Vector3(s * (0.10 + 0.02 * k), 0.048 * k - 0.08, 0.045 * k)
			p.motion(Vector3(-s * 0.072, 0.034, -0.032), Vector3.UP * 0.045, 0.16 + k * 0.13, 1.0)
			_slab(p, c, Vector3(0, 0.010, 0.042), Vector3(s * 0.017, 0.046, -0.010), Vector3(s * 0.024, 0, 0), k)
		p.finish()
	for vest in [false, true]:
		var p = Pen.page(book, "stone_skin/vest" if vest else "stone_skin/ward", "chest", 5.0 if vest else 0.45, true)
		for side in 2:
			var s := -1.0 if side == 0 else 1.0
			for j in 5:
				var a := -1.02 + j * 0.47
				var c := Vector3(s * (0.16 + 0.17 * cos(a)), 0.16 - absf(a) * 0.10, 0.26 * sin(a))
				var normal := Vector3(s * cos(a), 0.9, sin(a)).normalized()
				# The worn plate is the narrow foundation. Large, displaced outer
				# leaves don't come up in front of the curl until the weight lands.
				var span := 0.82 if vest else 1.16
				if not vest:
					c -= normal * 0.067
					p.motion(normal * 0.092, normal * (0.15 - j * 0.012), 0.21 + j * 0.048, 1.0)
				_slab(p, c, Vector3(-s * sin(a), 0.005, cos(a)) * 0.113 * span, Vector3(-s * cos(a), 0.98, -sin(a)) * 0.13 * span, normal * 0.078 * span, j + side)
				if not vest:
					p.motion(normal * 0.29 + Vector3.DOWN * 0.78, normal * 0.19 + Vector3.UP * 0.17, 0.29 + 0.037 * j, 1)
					p.shard(c + normal * 0.13, normal, 0.106, 0.077, GRANITE.lightened(0.13 * (j % 2)), 0.03)
					if j % 2 == 0:
						p.motion(normal * 0.27 + Vector3.DOWN * 0.18, Vector3.UP * 0.19, 0.25 + 0.037 * j, 1)
						p.puff(c + normal * 0.14, 0.32, Color("cfbd9ab8"))
		p.finish()
	var fault = Pen.page(book, "stone_skin/ward@fault", "support", 0.43)
	for i in 13:
		var a := i * TAU / 13
		var radial := Vector3(cos(a), 0, sin(a))
		var tangent := Vector3(-sin(a), 0, cos(a))
		var c := radial * (0.52 + 0.034 * sin(i * 3.9)) + Vector3.UP * 0.018
		fault.motion(radial * 0.13, Vector3.UP * (0.032 + 0.02 * (i % 2)), 0.18 + (i % 3) * 0.035, 1.0)
		_slab(fault, c, tangent * 0.136, radial * 0.065, Vector3.UP * 0.025, i)
		fault.tube(PackedVector3Array([c - radial * 0.22 - tangent * 0.03, c - radial * 0.13 + tangent * 0.05, c - radial * 0.04]), 0.011, Color("5f493c"), 0.04)
	fault.finish()


# The roll and wrap are actual props. This is the strip between turns: its
# root stays at the cinch while the free selvage lifts, draws out and folds.
static func _linen_pull(p, root: Vector3, end: Vector3, bow: Vector3, start: float, stop: float, amber: bool) -> void:
	var mid := root.lerp(end, 0.46) + bow
	var bend := root.lerp(end, 0.75) + bow * 0.48
	var cloth := Color("d4b891") if not amber else Color("cb9b62")
	p.motion(Vector3.ZERO, Vector3.ZERO, start, stop)
	_fold(p, PackedVector3Array([root, root.lerp(mid, 0.4), mid, bend, end]), Vector3.UP, PackedFloat32Array([0.011, 0.022, 0.023, 0.018, 0.012]), 0.34, cloth, Color("b4956b"), 0.04)
	var outward := (end - bend).normalized()
	for side in 2:
		var hem := Vector3.UP * (-0.011 if side == 0 else 0.011)
		var tuft := end + hem * 0.8
		var wick := outward * (0.045 if side == 0 else 0.031)
		# Narrow layers overlap the end of the strip even at maximum loft.
		p.motion(Vector3.DOWN * 0.005, hem * (1.0 if amber else 1.6), start, stop)
		_fold(p, PackedVector3Array([bend + hem * 0.62, tuft, tuft + wick * 0.7 + hem, tuft + wick]), Vector3.UP, PackedFloat32Array([0.005, 0.009, 0.005, 0.002]), 0.28, cloth, Color("c5a072"), 0.05)
		p.tube(PackedVector3Array([tuft, tuft + wick * 0.52 - hem * 0.65, tuft + wick * 0.90 - hem]), 0.0027, Color("b69269"), 0.03)
	if amber:
		p.motion(Vector3.ZERO, Vector3.ZERO, 0.813, 0.880)
		p.tube(PackedVector3Array([root + Vector3.UP * 0.014, mid + Vector3.UP * 0.023, bend + Vector3.UP * 0.018]), 0.008, Color("ee9238"), 0.32)


static func _binding(book: Dictionary) -> void:
	# Both pages use the receiving wrap frame, not the hand holding the roll.
	# Real linen stays visible. Wind little fibre tags into the last few turns.
	var p = Pen.page(book, "bandage/load", "left_hand", 3.0, true)
	var seam := Vector3(0.053, 0.018, 0.025)
	_linen_pull(p, seam, Vector3(0.136, 0.074, 0.127), Vector3(0.036, 0.044, -0.009), 0.18, 0.43, false)
	_linen_pull(p, seam, Vector3(0.137, -0.044, 0.133), Vector3(-0.020, -0.046, 0.042), 0.43, 0.71, false)
	_linen_pull(p, seam, Vector3(0.192, 0.036, 0.139), Vector3(0.006, -0.009, 0.006), 0.71, 0.90, true)
	_linen_pull(p, seam, Vector3(0.095, -0.046, 0.070), Vector3(0.025, 0.010, 0.017), 0.89, 1.0, false)
	for i in 12:
		var a := 1.05 + 0.82 * i
		var radial := Vector3(cos(a), 0, sin(a))
		var tangent := Vector3(-sin(a), 0, cos(a))
		var c := radial * 0.075 + Vector3.UP * (i / 11.0 * 0.081 - 0.041)
		var fray := PackedVector3Array([c, c + tangent * 0.024 + radial * 0.009, c + tangent * 0.045 + Vector3.UP * 0.013])
		p.motion(-tangent * 0.027 - radial * 0.01, Vector3.UP * 0.014, 0.18 + 0.050 * i, 0.34 + 0.050 * i)
		p.tube(fray, 0.0029, Color("ead9b7"), 0.07)
	# The snap frees a few irregular tow fibres into the profile gap, not a
	# spray around the whole wrist. They curl rather than light up like sparks.
	for i in 9:
		var u := float(i) / 8.0
		var c := seam + Vector3(0.115 * u, 0.018 + 0.012 * sin(i * 2.4), 0.095 * u)
		var d := Vector3(0.054 + u * 0.096, -0.010 - 0.021 * (i % 3), 0.051 * cos(i * 2.4))
		p.motion(d, Vector3.UP * (0.040 + 0.016 * (i % 4)), 0.816 + 0.006 * i, 0.949 + 0.005 * i)
		p.tube(PackedVector3Array([c, c + Vector3(0.009, 0.008, 0.001), c + Vector3(0.020 + u * 0.010, 0.005, 0.005)]), 0.0038, Color("ddc297"), 0.07)
	p.finish()
	p = Pen.page(book, "bandage/complete", "left_hand", 0.56, true)
	var knot := Vector3(0.064, 0.048, 0.005)
	_fold(p, PackedVector3Array([knot + Vector3(0,-0.025,0.018), knot, knot + Vector3(0.006,0.010,-0.016), knot + Vector3(0,0.035,-0.024)]), Vector3.BACK, PackedFloat32Array([0.003, 0.016, 0.010, 0.004]), 0.36, Color("bc9a6a"), Color("f5d9aa"), 0.11)
	for i in 17:
		var a := 2.40 * i
		var v := Vector3(cos(a) * 0.15 + 0.037, sin(a) * 0.045 + 0.051, sin(1.7 * a) * 0.079)
		p.motion(v * (1.0 + 0.18 * (i % 3)), Vector3.UP * (0.048 + 0.018 * (i % 3)), 0.04 + i % 5 * 0.035, 0.74 + i % 4 * 0.07)
		p.shard(knot + v * 0.13, v.normalized(), 0.017 + i % 4 * 0.004, 0.0055, Color("ddbf92") if i % 5 == 0 else Color("bea27a"), 0.07)
	p.finish()


static func _cordial(book: Dictionary) -> void:
	# Dress the existing 36 mm-radius bottle from its base; +Y points up its
	# actual neck. The shoulders carry the swig, not an invented second vial.
	var p = Pen.page(book, "healing_potion/load", "hand", 0.50, true)
	# Blow the glass out BELOW the gripping fingers. Neck and stopper keep
	# their native dimensions at the lips. An asymmetric facet catches light
	# as the wrist rolls, without a star or sprite floating over the face.
	var profile := PackedVector2Array([Vector2(0.017, -0.111), Vector2(0.046, -0.100), Vector2(0.061, -0.065), Vector2(0.058, -0.031), Vector2(0.041, 0.012), Vector2(0.036, 0.068), Vector2(0.031, 0.110), Vector2(0.017, 0.129)])
	for i in 10:
		var a := TAU * i / 10
		var b := TAU * (i + 1) / 10
		var r := Vector3(cos(a), 0, sin(a))
		var s := Vector3(cos(b), 0, sin(b))
		p.motion(Vector3.ZERO, Vector3.ZERO, 0.03, 1.0)
		p.face(Vector3.UP * -0.113, r * profile[0].x + Vector3.UP * profile[0].y, s * profile[0].x + Vector3.UP * profile[0].y, Color("198746"), 0.38)
		for j in profile.size() - 1:
			var low := profile[j]
			var high := profile[j + 1]
			var a0 := r * low.x + Vector3.UP * low.y
			var b0 := s * low.x + Vector3.UP * low.y
			var a1 := r * high.x + Vector3.UP * high.y
			var b1 := s * high.x + Vector3.UP * high.y
			var glaze := Color("219348").lerp(Color("93eb58"), 0.10 * ((i + j / 2) % 4)) if j < 4 else Color("55b872b0")
			p.face(a0, b0, b1, glaze, 0.46)
			p.face(a0, b1, a1, glaze.darkened(0.06), 0.43)
		if i % 4 == 1:
			p.motion(Vector3.UP * 0.006, Vector3.ZERO, 0.36, 0.91)
			p.tube(PackedVector3Array([r * 0.051 + Vector3.UP * -0.093, r * 0.063 + Vector3.UP * -0.065, r * 0.061 + Vector3.UP * -0.041]), 0.006, Color("ffcc94"), 0.67)
	p.motion(Vector3.UP * 0.015, Vector3.ZERO, 0.41, 0.88)
	p.hoop(Vector3.UP * 0.111, Vector3.UP, 0.028, 0.005, Color("fcac81"))
	p.finish()
	p = Pen.page(book, "healing_potion/complete", "chest", 0.52, true)
	# A heavy drop rises first, then splits at the collarbones. The ripple
	# turns the shoulder in depth, leaving scattered pearls rather than fog.
	for side in 2:
		var s := -1.0 if side == 0 else 1.0
		for j in 3:
			var h := j * 0.034
			var path := PackedVector3Array([Vector3(s * 0.027, -0.16 + h, -0.20), Vector3(s * 0.091, -0.065 + h, -0.23), Vector3(s * 0.18, 0.036 + h, -0.18), Vector3(s * 0.28, 0.08 + h, -0.09), Vector3(s * 0.33, 0.084 + h, 0.05)])
			p.motion(Vector3(s * 0.03, 0.105, 0.018), Vector3.UP * 0.037, 0.06 + j * 0.15 + side * 0.03, 0.65 + j * 0.15)
			_fold(p, path, Vector3.UP, PackedFloat32Array([0.002, 0.020, 0.031, 0.021, 0.003]), 0.42, Color("45e774") if j % 2 == 0 else Color("9aef56"), Color("dcffc5"), 0.53)
		for i in 11:
			var t := float(i) / 10
			var c := Vector3(s * (0.045 + 0.28 * t), -0.15 + t * 0.24 + sin(2.4 * i) * 0.036, -0.23 + t * t * 0.18)
			var v := Vector3(s * (0.064 + 0.046 * t), 0.16 + 0.055 * sin(i), 0.024)
			p.motion(v, Vector3.UP * 0.041, 0.12 + t * 0.32, 0.74 + t * 0.25)
			p.shard(c, v.normalized(), 0.047 - t * 0.014, 0.025 - t * 0.009, Color("aeff6a") if i % 3 else Color("52c581"), 0.60)
	p.finish()


static func _charge(book: Dictionary) -> void:
	var p = Pen.page(book, "charge/dash", "chest", 1.0, true)
	# Split compression cone: a hard nose either side of the lowered clavicles,
	# widening into a staggered pair of rolled, scalloped mouths down the back.
	for side in 2:
		var s := -1.0 if side == 0 else 1.0
		for j in 4:
			var path := PackedVector3Array()
			for k in 9:
				var t := float(k) / 8
				var a := lerpf(-0.93, 1.68, t) + 0.35 * j
				path.append(Vector3(s * (0.31 + cos(a) * (0.082 + 0.35 * t)), 0.09 + sin(a) * (0.085 + 0.28 * t), -0.21 + 0.94 * t + 0.21 * t * t + 0.07 * j))
			p.motion(Vector3.BACK * (0.16 + 0.035 * j), Vector3.UP * 0.026, j * 0.045, 0.90 + j * 0.03)
			_fold(p, path, Vector3.RIGHT, PackedFloat32Array([0.004, 0.023, 0.044, 0.058, 0.061, 0.059, 0.044, 0.024, 0.003]), 0.54, Color("98aaa8a4"), Color("e3dfc8ce"), 0.17)
			if j == 1:
				p.tube(path.slice(3), 0.025, Color("dedac1df"), 0.37)
	p.finish()
	p = Pen.page(book, "charge/step", "support", 0.40)
	# Each page is one solved tread: a dark broken heel print throwing a
	# pale backlit comb of fines well up and back from the contact patch.
	p.stroke(PackedVector3Array([Vector3(0.018, 0.012, -0.12), Vector3(0.005, 0.017, 0.04), Vector3(-0.026, 0.017, 0.34)]), 0.15, Color("493b33df"), Vector3.UP, 0.025)
	for i in 12:
		var a := i * 2.4
		var v := Vector3(0.19 * cos(a), 0.04, 0.38 + 0.23 * sin(a))
		var c := Vector3(v.x * 0.29, 0.048, v.z * 0.17)
		p.motion(v, Vector3.UP * (0.16 + 0.074 * (i % 3)), i % 3 * 0.04, 0.85 + i % 3 * 0.07)
		p.shard(c, Vector3(v.x, 0.08, v.z), 0.125, 0.077, Color("57443b") if i % 2 else Color("d1ad78"), 0.035)
		if i % 3 == 0: p.puff(c + Vector3.UP * 0.04, 0.36, Color("dfbd91c9"))
		if i % 4 == 1: p.spark(c, v.normalized() + Vector3.UP * 0.55, 0.13, 0.022, HONEY)
	p.finish()
	p = Pen.page(book, "charge/brake", "support", 0.64)
	# Once at EACH planted boot (~.81), never a synthetic pair from one
	# foot. A split earth roll turns up along the cut, then collapses in lumps.
	var cut := PackedVector3Array([Vector3(0, 0.017, -0.15), Vector3(0.007, 0.023, 0.08), Vector3(-0.013, 0.021, 0.39), Vector3(-0.025, 0.016, 0.74), Vector3(0.010, 0.019, 1.14)])
	p.stroke(cut, 0.180, Color("392e27ee"), Vector3.UP, 0.02)
	for i in 7:
		var t := float(i) / 6.0
		var crest := 1.0 - t
		var c := Vector3(0, 0.042, 1.08 * t)
		for side in 2:
			var s := -1.0 if side == 0 else 1.0
			var bank := c + Vector3(s * (0.073 + 0.025 * sin(i * 2.4)), 0.0, side * 0.047)
			p.motion(Vector3(s * (0.036 + 0.08 * crest), 0, -0.09), Vector3.UP * (0.05 + 0.14 * crest), crest * 0.19, 1.0)
			p.shard(bank, Vector3(s * 0.31, 0.17, 0.94), 0.198 + 0.11 * crest, 0.091 + 0.06 * crest, Color("554035"), 0.03)
			p.shard(bank + Vector3.UP * 0.042, Vector3(s * 0.41, 0.1, 0.83), 0.13 + crest * 0.08, 0.059, Color("c7a06a"), 0.03)
		if i % 2 == 0:
			p.motion(Vector3(0.08 * sin(i), 0.09 + crest * 0.08, 0.18), Vector3.UP * (0.15 + 0.16 * crest), crest * 0.21, 1)
			p.puff(c + Vector3.UP * 0.04, 0.36 + crest * 0.27, Color("d6b994cd"))
	p.finish()


static func _dash(book: Dictionary) -> void:
	var p = Pen.page(book, "dash/dash", "chest", 0.51, true)
	# Draw the wake as a long opening stride, not the charger's wind collar.
	# Staggered negative spaces describe shoulder, bent elbow and flying hem.
	for i in 3:
		var z := 0.13 + i * 0.25
		var s := -1.0 if i % 2 == 0 else 1.0
		var tint := Color("a8dbe58a").darkened(0.10 * i)
		p.motion(Vector3.BACK * (0.48 + i * 0.15), Vector3.UP * 0.025, 0.075 * i, 1.0 - i * 0.075)
		_fold(p, PackedVector3Array([Vector3(-s * 0.23, 0.14, z), Vector3(-s * 0.09, 0.18, z + 0.015), Vector3(s * 0.22, 0.12, z + 0.12), Vector3(s * 0.33, -0.11, z + 0.30), Vector3(s * 0.29, -0.22, z + 0.18)]), Vector3.BACK, PackedFloat32Array([0.004, 0.064, 0.086, 0.048, 0.004]), 0.63, tint, Color("bfe9efb0"), 0.18)
		_fold(p, PackedVector3Array([Vector3(s * 0.14, -0.10, z), Vector3(s * 0.16, -0.33, z + 0.15), Vector3(s * 0.18, -0.46, z + 0.29), Vector3(s * 0.20, -0.69, z + 0.60)]), Vector3.RIGHT, PackedFloat32Array([0.005, 0.072, 0.049, 0.003]), 0.38, tint, Color("a6d1d9a0"), 0.14)
	for j in 8:
		var a := j * 2.4
		var c := Vector3(cos(a) * 0.41, 0.035 + sin(a) * 0.31, -0.21 + sin(a * 2.1) * 0.14)
		var end := c + Vector3(0.024 * cos(a), 0.046, 0.83 + 0.18 * (j % 3))
		p.motion(Vector3.BACK * 0.67, Vector3.ZERO, j % 3 * 0.065, 0.69 + j % 3 * 0.07)
		p.stroke(PackedVector3Array([c, c.lerp(end, 0.41) + Vector3.UP * 0.011, end]), 0.031 - 0.004 * (j % 3), Color("d5f3f3d0"), Vector3.UP, 0.51)
	p.finish()
	p = Pen.page(book, "dash/dash@burr", "tip", 1.0, true)
	# Negative Z goes past the point of the trailing sword, away from the
	# glove. A scatter becomes a narrow orange seam through the heel catch.
	for j in 15:
		var v := Vector3(sin(2.4 * j) * 0.10, cos(1.17 * j) * 0.056, -0.22 - (j % 3) * 0.078)
		var start := j * 0.053
		p.motion(v, Vector3.UP * 0.032, start, start + 0.23)
		p.spark(Vector3(0.012 * sin(j), 0.008, -0.012), v.normalized(), 0.15 + 0.026 * (j % 3), 0.021, HONEY if j % 3 else PEARL)
	for j in 3:
		var c := Vector3(j * 0.012 - 0.012, 0.008, -0.012)
		p.motion(Vector3(0.036 * j, 0, -0.065), Vector3.ZERO, 0.60 + 0.073 * j, 0.995)
		_fold(p, PackedVector3Array([c, c + Vector3(0.004 * j, 0.008, -0.08), c + Vector3(0.026 * j, 0.014, -0.26), c + Vector3(0.033 * j, 0.012, -0.41 + 0.057 * j)]), Vector3.RIGHT, PackedFloat32Array([0.006, 0.020, 0.012, 0.002]), 0.41, Color("df842c"), HONEY, 0.65)
	p.finish()
	p = Pen.page(book, "dash/heel", "support", 0.32)
	# Fast, one-sided heel cut: cold boot edge, fan of dry sand, no trenches.
	for j in 12:
		var t := float(j) / 11.0
		var dir := Vector3(lerpf(-0.18, 0.69, t), 0.10 + sin(t * PI) * 0.30, 0.42 + 0.37 * (1.0 - t))
		var c := Vector3(0.033 * sin(j), 0.042, 0.087 * t)
		p.motion(Vector3(dir.x, 0.015, dir.z) * 0.83, Vector3.UP * dir.y, 0.045 * (j % 3), 0.84 + 0.07 * (j % 3))
		p.shard(c, dir.normalized(), 0.147 - 0.031 * t, 0.042 - 0.012 * t, Color("dcbb8d"), 0.13)
		if j % 3 == 1: p.puff(c, 0.27 + t * 0.09, Color("caaa85bb"))
		if j % 2 == 0:
			p.motion(Vector3(dir.x * 0.72, 0.012, dir.z), Vector3.UP * (0.04 + 0.06 * t), j * 0.012, 0.71 + t * 0.23)
			p.spark(c, Vector3(dir.x, dir.y * 0.31, dir.z).normalized(), 0.19 + 0.13 * t, 0.024, Color("ffbd61"))
	p.finish()
