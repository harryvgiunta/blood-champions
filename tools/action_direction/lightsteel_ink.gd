extends RefCounted

const Pen = preload("res://tools/action_direction/ink_pen.gd")

const SILVER := Color("c6deec")
const WHITE := Color("fff8e5")
const TEMPER := Color("42627c")
const AMBER := Color("ee9a47")
const GOLD := Color("ffd494")
const OXBLOOD := Color("782235")
const CRIMSON := Color("da4250")
const ZERO := Vector3.ZERO


static func bake(book: Dictionary) -> void:
	_quick(book)
	_cross(book)
	_double(book)
	_silk(book)
	_lunge(book)
	_butcher(book)
	_hook(book)
	_three(book)


static func _curve(a: Vector3, b: Vector3, c: Vector3, d: Vector3, steps: int = 14) -> PackedVector3Array:
	var points := PackedVector3Array()
	for i in range(steps + 1):
		points.append(a.bezier_interpolate(b, c, d, float(i) / steps))
	return points


# A forged section, not a camera-facing strip. Four edges: cutting lip,
# crowned face, rolled spine and underside. The last arguments control the
# twist of the section and the time it takes to lay it down head to tail.
static func _foil(p, path: PackedVector3Array, normal: Vector3, half_width: float, crown: float, lip: Color, flank: Color, roll: float, draw: float, until: float = 1.0, segment_life: float = 1.0) -> void:
	var prev := PackedVector3Array()
	for i in path.size():
		var t := float(i) / (path.size() - 1)
		var tangent := (path[mini(i + 1, path.size() - 1)] - path[maxi(i - 1, 0)]).normalized()
		var side := normal.cross(tangent).normalized().rotated(tangent, roll * sin(PI * (t - 0.25)))
		var roof := tangent.cross(side)
		var falloff := 0.025 + pow(maxf(sin(PI * t), 0.0), 0.72)
		var v := path[i]
		var w := side * falloff * half_width
		var h := roof * falloff * crown
		var ring := PackedVector3Array([v - w, v - w * 0.46 + h, v + w, v + w * 0.24 - h * 0.65])
		if i > 0:
			var onset := draw * float(i - 1) / (path.size() - 1)
			p.motion(ZERO, ZERO, onset, minf(until, onset + segment_life))
			for j in 4:
				var k := (j + 1) % 4
				var pigment := lip if j == 0 or j == 3 else flank
				var hot := 0.77 if j == 0 else (0.39 if j == 3 else 0.16)
				p.face(prev[j], prev[k], ring[k], pigment, hot)
				p.face(prev[j], ring[k], ring[j], pigment, hot)
		prev = ring
	p.motion()


# Splinters have mass: opaque flakes tumble off the same line as the thinner
# luminous scratches. Irrational increments de-correlate length and spread.
static func _fan(p, root: Vector3, axis: Vector3, spread: float, reach: float, count: int, pigment: Color, start: float = 0.0) -> void:
	var along := axis.normalized()
	var across := along.cross(Vector3.BACK if absf(along.y) > 0.85 else Vector3.UP).normalized()
	var other := along.cross(across)
	for i in count:
		var k := float(i + 1)
		var f := fposmod(k * 0.618034, 1.0)
		var dir := (along + spread * (across * cos(k * 2.40) + other * sin(k * 2.40)) * sqrt(f)).normalized()
		var run := reach * (0.38 + 0.62 * fposmod(k * 0.75488, 1.0))
		var origin := root + dir * (0.018 + 0.07 * f)
		p.motion(dir * run - Vector3.UP * run * 0.22, Vector3.UP * run * 0.14, start + 0.07 * f, 0.85 + 0.15 * f)
		if i % 3 == 0:
			p.shard(origin, dir, 0.044 + 0.072 * f, 0.014 + 0.012 * f, pigment, 0.47)
		else:
			p.spark(origin, dir, 0.065 + run * 0.24, 0.012 + 0.007 * f, pigment)
	p.motion()


static func _quick(book: Dictionary) -> void:
	var p = Pen.page(book, "quick_cut/load", "tip", 0.30, true)
	# A glint runs out of the low guard, rather than a charge halo.
	p.motion(Vector3(0, 0, -0.36), ZERO, 0.12, 1.0)
	p.shard(Vector3(0, 0.025, 0.43), Vector3.FORWARD, 0.23, 0.040, SILVER, 0.55)
	p.finish()
	p = Pen.page(book, "quick_cut/arc", "edge", 0.19)
	var cut := _curve(Vector3(0.60,-0.42,0.19), Vector3(0.27,-0.22,-0.05), Vector3(-0.24,0.10,-0.18), Vector3(-0.66,0.46,0.01))
	_foil(p, cut, Vector3.BACK, 0.095, 0.039, WHITE, TEMPER, -0.36, 0.18)
	p.motion(Vector3(-0.025,0.025,0), ZERO, 0.16, 0.84)
	p.stroke(cut, 0.030, SILVER, Vector3.BACK, 1.0)
	_fan(p, cut[-1], Vector3(-1,0.56,0.14), 0.44, 0.40, 9, SILVER, 0.25)
	p.finish()
	p = Pen.page(book, "quick_cut/arc@arrest", "tip", 0.15, true)
	p.motion(ZERO, ZERO, 0.40, 0.97)
	p.shard(ZERO, Vector3(0.98,0.21,-0.12), 0.35, 0.056, WHITE, 1.0)
	p.shard(ZERO, Vector3(0.05,0.31,-0.95), 0.18, 0.030, SILVER, 0.76)
	p.finish()


static func _cross(book: Dictionary) -> void:
	var p = Pen.page(book, "crosscut/load", "blade", 0.195, true)
	for side in [-1.0, 1.0]:
		p.motion(Vector3(-0.029 * side,0,-0.17))
		p.shard(Vector3(0.055 * side,0,-0.30), Vector3(0.15 * side,0,1), 0.32, 0.028, Color("80bff1"), 0.43)
	p.finish()
	# Cant the cut plane in depth: an X confined to the chest's XY plane
	# collapses into two near-vertical edges in the side-on duel camera.
	var span := Vector3(0.76,0,-0.65).normalized()
	var normal := span.cross(Vector3.UP)
	for beat in 2:
		var side := 1.0 if beat == 0 else -1.0
		var center := Vector3(0,0.14,0.10)
		var crossing_key := "crosscut/arc:0" if beat == 0 else "crosscut/arc:1@crossing"
		p = Pen.page(book, crossing_key, "edge" if beat == 0 else "crossing", 0.48 if beat == 0 else 0.29)
		var cut := PackedVector3Array()
		for i in 25:
			var u := float(i) / 12.0 - 1.0
			# Lay each stroke upwards. Both pass through exactly center when
			# u=0; the trailing wrist end tapers away instead of pooling low.
			var reach := (1.13 if beat == 0 else 1.06) * u
			var rise := (0.68 if beat == 0 else 0.76) * u
			cut.append(center + span * side * reach + Vector3.UP * rise + normal * (0.095 * u * u))
		_foil(p, cut, normal, 0.113 if beat == 0 else 0.128, 0.052, Color("99deff") if beat == 0 else Color("fff0bd"), Color("226c9d") if beat == 0 else Color("d17c22"), side * 0.29, 0.20)
		if beat == 1:
			# The hot scratch meets first; two separated glass rims break out
			# of the seam afterwards. Saturated rims rather than a white disk.
			var lens := center + normal * 0.04
			p.motion(normal * 0.035, ZERO, 0.15, 0.60)
			p.hoop(lens, normal, 0.216, 0.043, Color("27a5b5"), -0.57, PI * 1.50)
			p.motion(normal * 0.065 + span * 0.05, ZERO, 0.32, 0.86)
			p.hoop(lens + normal * 0.03, normal, 0.311, 0.038, Color("d98b32"), 2.29, PI * 1.30)
			_fan(p, center, -span + Vector3.UP * 0.82, 0.89, 0.53, 8, GOLD, 0.12)
			_fan(p, center, span - Vector3.UP * 0.42, 0.62, 0.42, 5, Color("86d4df"), 0.14)
		p.finish()
		p = Pen.page(book, "crosscut/arc:0@lip" if beat == 0 else "crosscut/arc:1", "tip", 0.13, true)
		p.shard(Vector3(0,0,0.065), Vector3.FORWARD, 0.23, 0.036, SILVER if beat == 0 else GOLD, 0.69)
		p.finish()


static func _double(book: Dictionary) -> void:
	var p = Pen.page(book, "double_slash/load", "blade", 0.26, true)
	# Broadening band of bronze sliding up a torqued blade.
	for i in 3:
		p.motion(Vector3(0,0,-0.12 - 0.04 * i), ZERO, 0.13 * i, 1.0)
		p.hoop(Vector3(0,0,-0.22 - i * 0.10), Vector3(0.40,-0.22,1), 0.051 + i * 0.008, 0.016, AMBER, i * 0.55, PI * 1.48)
	p.finish()
	for beat in 2:
		var side := 1.0 if beat == 0 else -1.0
		var sweep := PackedVector3Array()
		var gust := PackedVector3Array()
		for i in 21:
			var t := float(i) / 20.0
			# Oldest part banks back around the flank. Newest part ends on
			# the moving point; the hilt is inside the empty arc, not on it.
			var a := lerpf(1.36 + 0.15 * beat,0.0,t)
			var v := Vector3(side * sin(a) * (0.94 + 0.15 * beat), side * 0.43 * sin(a) + 0.080 * sin(PI * t), -0.90 * cos(a))
			sweep.append(v)
			gust.append(v + Vector3(0.08 * cos(a), -0.17 + 0.10 * sin(3.0 * a), 0.12 + 0.075 * cos(4.0 * a)))
		p = Pen.page(book, "double_slash/arc:%d" % beat, "blade", 0.23 + 0.035 * beat, true)
		_foil(p, sweep, Vector3.UP, 0.139 + 0.032 * beat, 0.063, Color("edaa63") if beat == 0 else Color("ffe0ac"), Color("95552f") if beat == 0 else Color("c97d46"), side * 0.85, 0.55, 0.99, 0.43)
		if beat == 0:
			_fan(p, sweep[15], Vector3(1,0.29,0.54), 0.88, 0.61, 8, AMBER, 0.25)
		else:
			_foil(p, gust, Vector3.UP, 0.062, 0.033, Color("b1cfdbb8"), Color("607d9184"), -1.24, 0.58, 0.98, 0.35)
		p.finish()
	p = Pen.page(book, "double_slash/arc:0@dust", "support", 0.34)
	# A curl on the outside of the first transfer, not a circle at the feet.
	for i in 7:
		var t := float(i) / 6.0
		var dir := Vector3(-cos(1.55 * t),0,-sin(1.55 * t))
		var origin := Vector3(0.49 - 0.94 * t,0.067,-0.23 - sin(t * PI) * 0.30)
		p.motion(dir * 0.47 + Vector3.UP * 0.13, Vector3.UP * 0.17, t * 0.29, 0.97)
		p.puff(origin, 0.22 + 0.13 * t, Color("a08162ba"))
		var spit := (dir + Vector3(0,0.9 + 0.4 * sin(i * 2.4),0.24)).normalized()
		p.motion(spit * (0.42 + t * 0.20), Vector3.UP * 0.14, t * 0.31 + 0.06, 0.96)
		p.shard(origin + Vector3.UP * 0.052, spit, 0.12 - 0.04 * t, 0.040, AMBER, 0.67)
	p.finish()
	p = Pen.page(book, "double_slash/impact", "contact", 0.21)
	# Contact normal is +Y. Fractured pressure shell bulges out of the
	# contacted surface; no world-space target decal in the gesture pages.
	for j in 3:
		var buckle := PackedVector3Array()
		for i in 10:
			var t := float(i) / 9.0
			var a := j * TAU / 3.0 + 1.82 * t
			buckle.append(Vector3(cos(a) * 0.27,0.06 + sin(t * PI) * 0.15,sin(a) * 0.27))
		p.motion(Vector3(cos(j * TAU / 3.0 + 0.9),0.67,sin(j * TAU / 3.0 + 0.9)) * 0.28)
		p.tube(buckle, 0.026, Color("9ac1cdce"), 0.27)
	p.finish()


# A wind-petal is a folded almond, one curled lobe lifted further than the
# other. Both sides have a keel, so it still reads when it turns edge-on.
static func _petal(p, at: Vector3, long_axis: Vector3, span: Vector3, color: Color) -> void:
	var rib := long_axis.cross(span).normalized() * span.length() * 0.64
	var tail := at - long_axis * 0.60 + rib * 0.52
	var nose := at + long_axis * 0.40
	var l := at - span + rib * 0.36
	var r := at + span - long_axis * 0.17 + rib * 0.90
	var fold := at - rib
	p.face(tail, l, fold, color.darkened(0.22))
	p.face(l, nose, fold, color, 0.35)
	p.face(nose, r, fold, color.lightened(0.18), 0.44)
	p.face(r, tail, fold, color)
	p.face(tail, r, nose, color.darkened(0.14))
	p.face(tail, nose, l, color)


static func _silk(book: Dictionary) -> void:
	var p = Pen.page(book, "silk_reprise/load", "tip", 0.20, true)
	var thread := _curve(Vector3(0,0,0.42), Vector3(0.13,-0.025,0.33), Vector3(-0.07,0.09,0.16), ZERO)
	p.motion(Vector3(0,0,-0.04), Vector3(0.035,0.02,0))
	p.tube(thread, 0.014, Color("f6cebead"), 0.46)
	p.finish()
	p = Pen.page(book, "silk_reprise/wave:0", "tip", 0.14, true)
	var whisper := _curve(Vector3(-0.12,0.044,0.31), Vector3(-0.02,0.13,0.22), Vector3(0.11,-0.041,0.15), ZERO)
	_foil(p, whisper, Vector3.UP, 0.026, 0.013, Color("e2f3f2ac"), Color("92b7c693"), 1.2, 0.23, 0.92, 0.66)
	for i in 5:
		var f := fposmod(i * 0.618 + 0.1, 1.0)
		p.motion(Vector3(-0.09,0.15 * f,-0.04), Vector3(0,0.063,0), 0.12 + f * 0.17, 0.9)
		p.shard(whisper[2 + 2 * i] + Vector3(0,0.046 + f * 0.043,0), Vector3(0.21,0.85,f), 0.054, 0.019, WHITE, 0.77)
	p.finish()
	# The cloth is sewn to the actual cutting edge. Its silk selvage
	# rolls over the red face instead of drawing a second parallel stripe.
	p = Pen.page(book, "silk_reprise/wave:1", "blade", 0.20, true)
	var sash := _curve(Vector3(-0.43,0.22,-0.31), Vector3(-0.71,0.24,-0.61), Vector3(0.07,-0.13,-0.76), Vector3(0.015,0.025,-1.12), 18)
	_foil(p, sash, Vector3.UP, 0.15, 0.059, Color("f3cfb4"), Color("a91f41"), 1.38, 0.36, 0.97, 0.60)
	p.finish()
	# Once torn loose these pieces no longer orbit the retracting blade.
	p = Pen.page(book, "silk_reprise/wave:1@petals", "edge", 0.26)
	for i in 12:
		var f := fposmod(i * 0.75488 + 0.2, 1.0)
		var a := float(i) * 2.40
		var dir := Vector3(0.42 + 0.41 * cos(a),0.11 + 0.68 * sin(a),0.86 - 0.28 * f).normalized()
		var start := Vector3(-0.16 + f * 0.24,0.09 - 0.22 * f,0.13 + 0.22 * f)
		p.motion(dir * (0.57 + f * 0.47), Vector3(-0.10 * cos(a),0.23,0.17), 0.035 + f * 0.24, 0.86 + 0.14 * f)
		var breadth := dir.cross(Vector3.UP).rotated(dir, 0.88 * sin(a)) * (0.053 + 0.032 * f)
		_petal(p, start, dir * (0.18 + 0.13 * f), breadth, Color("b52c48") if i % 3 != 0 else Color("edd0a4"))
	p.finish()
	p = Pen.page(book, "silk_reprise/heel", "tip", 0.13, true)
	p.shard(Vector3(0,0,0.06), Vector3(0.94,0.22,-0.15), 0.41, 0.045, WHITE, 0.93)
	p.shard(Vector3(0,0,0.12), Vector3.FORWARD, 0.43, 0.049, SILVER, 0.75)
	p.finish()


static func _lunge(book: Dictionary) -> void:
	# Starts on dash at 0 s; the 0.24 s lane is movement, not a projectile.
	# Soil stays behind at the rear boot. Optical spindle moves with the tip.
	var p = Pen.page(book, "lunge_thrust/dash", "support", 0.36)
	for i in 15:
		var f := fposmod(0.61803 * (i + 1), 1.0)
		var dx := sin(2.40 * i)
		var root := Vector3(dx * 0.075,0.04,f * 0.12)
		p.motion(Vector3(dx * (0.19 + f * 0.25),0,0.33 + f * 0.65), Vector3.UP * (0.12 + f * 0.31), 0.13 + f * 0.14, 1.0)
		p.shard(root, Vector3(dx,0.53,0.85), 0.064 + 0.086 * f, 0.034 + 0.023 * f, Color("605244") if i % 3 != 0 else Color("a19075"), 0.03)
		if i % 3 == 0:
			p.puff(root, 0.18 + f * 0.15, Color("b29a799e"))
	p.finish()
	p = Pen.page(book, "lunge_thrust/dash@spindle", "tip", 0.33, true)
	p.motion(ZERO, ZERO, 0.22, 0.95)
	p.shard(Vector3(0,0,-0.49), Vector3.FORWARD, 1.18, 0.080, Color("adbfd2"), 0.67)
	p.shard(Vector3(0,0.016,-0.49), Vector3.FORWARD, 1.28, 0.032, WHITE, 1.0)
	for i in 4:
		var f := float(i) / 3.0
		p.motion(Vector3(0,0,0.15 + f * 0.09), ZERO, 0.25 + 0.055 * i, 0.95)
		p.hoop(Vector3(0,0,-0.07 - 0.76 * f), Vector3.FORWARD, 0.235 - 0.144 * f, 0.023 - 0.006 * f, SILVER)
		p.hoop(Vector3(0,0,-0.10 - 0.76 * f), Vector3.FORWARD, 0.220 - 0.144 * f, 0.012, Color("8cabbf9d"), 0.55 * i, PI * 1.23)
	p.finish()
	p = Pen.page(book, "lunge_thrust/dash@brake", "edge", 0.34, true)
	for i in 9:
		var f := fposmod(float(i + 1) * 0.61803, 1.0)
		var a := i * 2.40
		var start := Vector3(cos(a) * (0.055 + 0.07 * f),sin(a) * 0.07,-0.42 + 0.19 * f)
		var dir := Vector3(cos(a) * 0.12,sin(a) * 0.13,1).normalized()
		p.motion(dir * (0.31 + 0.29 * f), ZERO, 0.68 + f * 0.04, 1.0)
		p.spark(start, dir, 0.15 + 0.25 * f, 0.017, WHITE)
	p.finish()
	p = Pen.page(book, "lunge_thrust/arc", "tip", 0.19, true)
	# At terminal extension the spindle pinches back into steel during withdrawal.
	p.motion(Vector3(0,0,0.28))
	p.shard(Vector3(0,0,-0.18), Vector3.FORWARD, 0.61, 0.063, WHITE, 0.84)
	for side in [-1.0, 1.0]:
		p.motion(Vector3(-0.058 * side,0,0.20))
		p.tube(_curve(Vector3(0,0,-0.46), Vector3(0.079 * side,0,-0.24), Vector3(0.095 * side,0,0.06), Vector3(0.04 * side,0,0.22)), 0.016, SILVER, 0.61)
	p.finish()


static func _butcher(book: Dictionary) -> void:
	var p = Pen.page(book, "butchers_cut/load", "blade", 0.30, true)
	# Teeth gather against the steel as the elbow cocks, pointing back toward the grip.
	for i in 4:
		p.motion(Vector3(-0.035,0,0.09), ZERO, 0.07 * i, 1.0)
		p.shard(Vector3(0.061,0,-0.38 - 0.09 * i), Vector3(-0.52,0.18,1), 0.136, 0.041, Color("a44033"), 0.38)
	p.finish()
	p = Pen.page(book, "butchers_cut/arc", "edge", 0.235)
	# Snapshot the paid outer edge, then run the cut BACK from that point
	# around the sword hip. Depth along aim becomes the long silhouette
	# in the duel view; the teeth drop below the spine, not behind it.
	var pull := _curve(Vector3(0.02,0.07,-0.14), Vector3(0.41,0.21,0.03), Vector3(0.70,-0.02,1.02), Vector3(0.38,-0.16,1.66), 24)
	var near := Vector3(0.94,0,-0.34).normalized()
	var back := PackedVector3Array()
	var lip := PackedVector3Array()
	var fold := PackedVector3Array()
	for i in pull.size():
		var t := float(i) / 24.0
		var belly := (0.024 + 0.19 * t) * (1.0 - 0.85 * smoothstep(0.89,1.0,t))
		back.append(pull[i] + Vector3.UP * belly)
		lip.append(pull[i] - Vector3.UP * belly * 0.48)
		fold.append(pull[i] + near * (0.014 + 0.38 * belly))
		if i == 0:
			continue
		var j := i - 1
		p.motion(ZERO, ZERO, 0.48 * t, 0.54 + 0.45 * t)
		p.face(back[j], fold[j], fold[i], Color("8d2a36"), 0.25)
		p.face(back[j], fold[i], back[i], Color("8d2a36"), 0.25)
		p.face(fold[j], lip[j], lip[i], Color("ce4238"), 0.43)
		p.face(fold[j], lip[i], fold[i], Color("ce4238"), 0.43)
		p.face(back[j], back[i], lip[i], Color("632633"), 0.16)
		p.face(back[j], lip[i], lip[j], Color("632633"), 0.16)
	# Five separate gullets leave air between their hooked, hot bevels.
	for j in 5:
		var k := 3 + 4 * j
		var f := float(j) / 4.0
		var dir := (lip[k + 1] - lip[k - 1]).normalized()
		var point := lip[k] + dir * (0.045 + f * 0.085) + Vector3.DOWN * (0.105 + f * 0.15)
		var bevel := lip[k] + near * (0.027 + 0.039 * f) + Vector3.DOWN * 0.040
		p.motion(ZERO, ZERO, 0.48 * k / 24.0, 0.54 + 0.45 * k / 24.0)
		p.face(lip[k - 1], bevel, point, Color("9a2934"), 0.32)
		p.face(bevel, lip[k + 1], point, Color("ed815b"), 0.59)
		p.face(lip[k + 1], lip[k - 1], point, Color("662234"), 0.19)
		if j >= 2:
			p.motion(dir * (0.26 + 0.20 * f) + near * 0.09, Vector3.UP * 0.14, 0.44 + 0.09 * f, 1.0)
			p.spark(fold[k] + near * 0.015, dir + Vector3.UP * 0.37, 0.12 + 0.05 * f, 0.021, Color("ffe9cd"))
	p.finish()
	p = Pen.page(book, "butchers_cut/arc@steel", "tip", 0.13, true)
	p.motion(Vector3(0,0,0.10))
	p.shard(Vector3(0,0.023,0.075), Vector3.FORWARD, 0.23, 0.042, Color("ffb17e"), 0.59)
	p.finish()
	p = Pen.page(book, "butchers_cut/arc@arrest", "support", 0.34)
	# At p=.667 (~.10 s past cue) the belt hand stops. A low, curved
	# compression front peels away from the boot toward the outside rear.
	var skid := Vector3(-0.70,0,0.71).normalized()
	var across := Vector3.UP.cross(skid)
	var foot := Vector3(-0.15,0.073,-0.19)
	for j in 2:
		var ridge := PackedVector3Array()
		for i in 15:
			var u := float(i) / 7.0 - 1.0
			ridge.append(foot + across * (u * 0.49) + skid * (0.19 - 0.37 * u * u - j * 0.19) + Vector3.UP * (0.04 + 0.10 * (1.0 - u * u)))
		p.motion(skid * (1.15 - j * 0.19), Vector3.UP * 0.068, 0.27 + j * 0.09, 0.94)
		p.tube(ridge, 0.040 - j * 0.013, Color("dbaf85d5") if j == 0 else Color("896a65b0"), 0.23)
	for i in 17:
		var f := fposmod(0.618 * (i + 1), 1.0)
		var u := 2.0 * f - 1.0
		var dir := (skid + across * (u * 0.63) + Vector3.UP * (0.08 + f * 0.11)).normalized()
		var origin := foot + across * (0.24 * u) + Vector3.UP * 0.042
		p.motion(dir * (0.64 + f * 0.73), Vector3.UP * (0.07 + 0.22 * f), 0.27 + 0.13 * f, 0.91 + 0.08 * f)
		p.spark(origin, dir, 0.11 + 0.15 * f, 0.024, Color("f6a052"))
		if i % 2 == 0:
			p.motion(dir * (0.39 + f * 0.54), Vector3.UP * (0.12 + f * 0.11), 0.31 + f * 0.18, 1.0)
			p.puff(origin, 0.22 + 0.18 * f, Color("513836cc"))
	p.finish()


static func _hook(book: Dictionary) -> void:
	var p = Pen.page(book, "gut_hook/load", "blade", 0.34, true)
	p.motion(Vector3(0,0,0.21), ZERO, 0.06, 0.94)
	p.shard(Vector3(0.021,0.025,-0.50), Vector3.FORWARD, 0.43, 0.060, OXBLOOD, 0.31)
	p.finish()
	p = Pen.page(book, "gut_hook/load@hilt_drop", "support", 0.34)
	# One compressed dust shock as the squat bottoms at p=.325.
	for i in 8:
		var a := -1.35 + 0.38 * i
		var dir := Vector3(cos(a),0,sin(a))
		var f := fposmod(0.61803 * (i + 1), 1.0)
		p.motion(dir * (0.27 + f * 0.24), Vector3.UP * (0.10 + 0.10 * f), 0.61 + 0.035 * f, 1.0)
		p.puff(dir * 0.11 + Vector3.UP * 0.065, 0.15 + 0.13 * f, Color("b39779aa"))
		p.shard(dir * 0.12 + Vector3.UP * 0.036, dir + Vector3.UP * 0.31, 0.077, 0.033, Color("67574a"), 0.05)
	p.finish()
	p = Pen.page(book, "gut_hook/arc", "edge", 0.29)
	var horn := PackedVector3Array()
	var lip := PackedVector3Array()
	var wake := PackedVector3Array()
	for i in 21:
		var t := float(i) / 20.0
		var angle := lerpf(-1.23,1.57,t)
		# True vertical sickle in depth. Bank it across X as well so the
		# underside and the hollow stay visible downrange and in profile.
		var bow := 1.0 - cos(angle)
		var v := Vector3(0.37 * bow - 0.21 * sin(angle),0.84 * sin(angle),0.69 * bow - 0.12)
		horn.append(v)
		lip.append(v + Vector3(0.041 * cos(angle),0.045 * sin(angle),-0.059 * cos(angle)))
		wake.append(v + Vector3(0.11,0.011,0.105 + 0.06 * sin(4.5 * t)))
	_foil(p, horn, Vector3(0.85,0,0.45), 0.156, 0.063, CRIMSON, OXBLOOD, 0.67, 0.20)
	_foil(p, lip, Vector3(0.85,0,0.45), 0.046, 0.032, GOLD, AMBER, 0.43, 0.21)
	p.motion(Vector3(0.10,0.27,0.08), Vector3(0.04,0,-0.07), 0.20, 0.94)
	p.stroke(wake, 0.054, Color("e4c9ad96"), Vector3.RIGHT, 0.35)
	for i in 10:
		var f := fposmod(0.75488 * i + 0.13, 1.0)
		var dir := Vector3(0.21 * sin(i * 2.40),1,0.25 * cos(i * 2.40)).normalized()
		p.motion(dir * (0.29 + 0.39 * f), Vector3(0.08 * cos(i),0.04,0), 0.14 + 0.016 * i, 1.0)
		p.shard(lip[2 * i], dir, 0.06 + 0.11 * f, 0.027 + f * 0.017, GOLD if i % 3 == 0 else CRIMSON, 0.64)
	p.finish()
	p = Pen.page(book, "gut_hook/arc@shoulder", "tip", 0.22, true)
	_fan(p, ZERO, Vector3(0.15,0.25,-1), 0.88, 0.40, 10, GOLD, 0.35)
	p.finish()


static func _three(book: Dictionary) -> void:
	var p = Pen.page(book, "three_strike/load", "tip", 0.16, true)
	p.motion(Vector3(0,0,-0.20))
	p.shard(Vector3(0,0.02,0.21), Vector3.FORWARD, 0.27, 0.046, SILVER, 0.61)
	p.finish()
	p = Pen.page(book, "three_strike/load@left", "left_tip", 0.16, true)
	p.motion(Vector3(0,0,0.16))
	p.shard(Vector3(0,0.02,0.12), Vector3.FORWARD, 0.19, 0.033, AMBER, 0.32)
	p.finish()
	for beat in 2:
		var side := 1.0 if beat == 0 else -1.0
		var cut := _curve(Vector3(0.54 * side,0.23,0.23), Vector3(0.30 * side,0.19,-0.10), Vector3(-0.28 * side,-0.17,-0.28), Vector3(-0.59 * side,-0.19,0.12))
		p = Pen.page(book, "three_strike/wave:%d" % beat, "edge" if beat == 0 else "left_edge", 0.19 + 0.03 * beat)
		_foil(p, cut, Vector3.UP, 0.089 + 0.031 * beat, 0.049, WHITE if beat == 0 else GOLD, TEMPER if beat == 0 else Color("ab6137"), 0.70 * side, 0.24)
		# A second inlaid line floats off the darker face; the colours
		# trade dominance when the opposite wrist takes over.
		var inlay := PackedVector3Array()
		for i in cut.size():
			var t := float(i) / (cut.size() - 1)
			inlay.append(cut[i] + Vector3(0,0.05 + 0.035 * sin(PI * t),0.062))
		p.motion(Vector3(-side * 0.07,0.035,0.02), ZERO, 0.18, 0.91)
		p.stroke(inlay, 0.036, AMBER if beat == 0 else SILVER, Vector3.UP, 0.63)
		p.finish()
	# One instantaneous figure at the real two-blade midpoint, not three
	# flashes at different sockets. Split the metal from its longer-lived ejecta.
	p = Pen.page(book, "three_strike/wave:2", "scissor", 0.095)
	var seam := Vector3(0.032,0.085,0.013)
	var lateral := Vector3(0.23,0,0.97).normalized()
	var normal := lateral.cross(Vector3.UP)
	for jaw in 2:
		var side := 1.0 if jaw == 0 else -1.0
		var path := PackedVector3Array()
		for i in 19:
			# Both longer prongs point back across the near attacking edges;
			# the two shortened prongs still meet them at the EXACT same vertex.
			var u := float(i - 7) / 11.0
			path.append(seam + lateral * (0.91 * u) + Vector3.UP * (side * 0.64 * u) + normal * (0.055 * u * u))
		_foil(p, path, normal, 0.084, 0.048, Color("dbf2ff") if jaw == 0 else Color("ffc76e"), Color("567b9b") if jaw == 0 else Color("bd651f"), 0.34 * side, 0.0)
	p.motion(ZERO, ZERO, 0.0, 0.72)
	p.shard(seam, lateral + Vector3.UP * 0.65, 0.24, 0.106, Color("fff9ea"), 1.04)
	for j in 4:
		var a := j * TAU * 0.25
		var dir := lateral * cos(a + 0.57) + Vector3.UP * sin(a + 0.57)
		var shell := PackedVector3Array()
		for i in 8:
			var t := float(i) / 7.0
			var phi := a + 1.15 * t
			shell.append(seam + (lateral * cos(phi) + Vector3.UP * sin(phi)) * 0.23 + normal * (0.105 * sin(t * PI)))
		p.motion(dir * 0.18 + normal * 0.06, ZERO, 0.12, 0.98)
		p.tube(shell, 0.023, Color("b7b9a9ba"), 0.36)
	p.finish()
	p = Pen.page(book, "three_strike/wave:2@sparks", "scissor", 0.22)
	_fan(p, seam, lateral + Vector3.UP * 0.56, 0.94, 1.14, 14, AMBER, 0.13)
	_fan(p, seam, -lateral + Vector3.DOWN * 0.36, 0.89, 1.01, 13, SILVER, 0.14)
	p.finish()
