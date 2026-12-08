extends RefCounted

const Pen = preload("res://tools/action_direction/ink_pen.gd")
const SILVER := Color("d1e4eb")
const WHITE := Color("fffbea")
const CYAN := Color("35cddf")
const GOLD := Color("f3dc9b")
const LILAC := Color("c09be4")
const INK := Color("201b32")
const COAL := Color("2b121f")


static func bake(book: Dictionary) -> void:
	_quick(book)
	_rush(book)
	_knife_work(book)
	_moth(book)
	_backstab(book)


# A long four-bevel point, broadest at the shoulder rather than at midspan.
# Built around the blade axis. The shoulder can be offset to bank the facets.
static func _quill(p, root: Vector3, shoulder: Vector3, point: Vector3, w: float, h: float, steel: Color, bevel: Color) -> void:
	var rim := PackedVector3Array([shoulder + Vector3.RIGHT*w, shoulder + Vector3.UP*h,
		shoulder + Vector3.LEFT*w, shoulder + Vector3.DOWN*h])
	for i in 4:
		var a := rim[i]
		var b := rim[(i+1)%4]
		var tone := bevel if i == 0 or i == 2 else steel
		p.face(root, b, a, steel, 0.16)
		p.face(a, b, point, tone, 0.55)


# Individual sectors can close inward, something a whole translating hoop can't do.
static func _iris(p, z: float, radius: float, pigment: Color) -> void:
	for i in 8:
		var a := TAU*i/8.0
		var b := a + TAU/8.0
		var palm := Vector3(cos((a+b)*0.5), sin((a+b)*0.5), 0)
		var pts := PackedVector3Array()
		for j in 4:
			var t := lerpf(a, b, j/3.0)
			pts.append(Vector3(radius*cos(t), radius*sin(t), z))
		p.motion(-palm*radius*0.87 + Vector3.BACK*0.026, Vector3.ZERO, 0.15, 0.99)
		p.tube(pts, 0.007, pigment, 0.57)


static func _quick(book: Dictionary) -> void:
	# A whetted ridge drawing up from the ricasso on the low belt tuck.
	var p = Pen.page(book, "quick_stab/load", "tip", 0.22, true)
	for side in [-1, 1]:
		p.motion(Vector3(-side*0.012, 0, -0.09), Vector3.ZERO, 0.12, 1.0)
		p.shard(Vector3(side*0.015, 0.008, 0.15), Vector3.FORWARD, 0.14, 0.011, SILVER)
	p.finish()

	# No slash or world hit decal: all the light pinches onto the point.
	p = Pen.page(book, "quick_stab/arc", "tip", 0.13, true)
	p.motion(Vector3.FORWARD*0.045, Vector3.ZERO, 0.0, 0.57)
	_quill(p, Vector3.BACK*0.18, Vector3.FORWARD*0.025, Vector3.FORWARD*0.55,
		0.021, 0.016, Color("608b99"), WHITE)
	for i in 5:
		var a := TAU*i/5.0 + 0.4
		var off := Vector3(cos(a), sin(a), 0)*0.059
		p.motion(-off*0.89 + Vector3.FORWARD*0.11, Vector3.ZERO, 0.06, 0.67)
		p.spark(off, (Vector3.FORWARD*0.13-off).normalized(), 0.092, 0.01, WHITE)
	_iris(p, -0.11, 0.085, SILVER)
	p.finish()


static func _rush(book: Dictionary) -> void:
	# Streamlines wrap in at the hip, long untwisted tails streaming behind.
	var p = Pen.page(book, "needle_rush/load", "chest", 0.22, true)
	for i in 5:
		var s := -1.0 if i%2 == 0 else 1.0
		var h := -0.13 - 0.094*i
		var tail := 0.66 + 0.16*(i%3)
		var rail := PackedVector3Array([Vector3(s*0.18, h, -0.16), Vector3(s*0.265, h-0.02, 0.03),
			Vector3(s*0.29, h+0.035, tail*0.48), Vector3(s*0.36, h+0.07, tail)])
		p.motion(Vector3(-s*0.08, -0.055, -0.13), Vector3.ZERO, i*0.035, 1.0)
		p.stroke(rail, 0.021 if i%2 == 0 else 0.013, Color("7bbbbd"), Vector3.RIGHT, 0.36)
	p.finish()

	p = Pen.page(book, "needle_rush/load@skid", "support", 0.22, true)
	for side in [-1, 1]:
		var x := 0.12*float(side)
		p.motion(Vector3(side*0.044, 0.032, 0.19), Vector3.ZERO, 0.07, 1.0)
		p.stroke(PackedVector3Array([Vector3(x, 0.025, 0.05), Vector3(x*1.16, 0.032, 0.27),
			Vector3(x*1.4, 0.056, 0.65 + x)]), 0.035, Color("ad9079"), Vector3.UP, 0.0)
	p.finish()

	# The blade is low and can be rolled under the guard at contact. Seat the
	# flutes on the actual steel; sight the pressured air down the solved thrust
	# at its midpoint. The outer point is already fully extended on the paid cue.
	p = Pen.page(book, "needle_rush/arc", "edge", 0.069)
	var neck := Vector3.FORWARD*0.18
	var middle := Vector3.FORWARD*0.61
	var end := Vector3.FORWARD*1.30
	p.motion(Vector3.ZERO, Vector3.ZERO, 0, 0.59)
	_quill(p, neck, middle, end, 0.065, 0.048, Color("087a99"), Color("a6ffff"))
	p.spark(Vector3.FORWARD*0.85, Vector3.FORWARD, 0.50, 0.045, Color("edffff"))
	p.motion(Vector3.ZERO, Vector3.ZERO, 0, 0.84)
	_quill(p, Vector3.BACK*0.06, neck, middle, 0.081, 0.057, Color("0e5d76"), CYAN)
	p.finish()

	p = Pen.page(book, "needle_rush/arc@flutes", "tip", 0.078, true)
	for i in 4:
		var a := PI*0.25 + i*PI*0.5
		var vane := Vector3(cos(a), sin(a), 0)
		var lip := vane*0.108 + Vector3.BACK*0.20
		p.motion(-vane*0.049+Vector3.FORWARD*0.035, Vector3.ZERO, 0.0, 1.0)
		p.shard(lip.lerp(vane*0.04, 0.45), (vane*0.04-lip).normalized(), 0.23, 0.045, Color("087089"), 0.46)
		p.tube(PackedVector3Array([lip, vane*0.080+Vector3.BACK*0.08, vane*0.033+Vector3.FORWARD*0.12]), 0.013, Color("afffff"), 0.8)
	p.finish()

	# Cue coincides with the lead plant. This scatter stays on that support sample.
	p = Pen.page(book, "needle_rush/arc@brake", "support", 0.31)
	# Weight hits the sole first; torn flakes skim out in a low backward fan.
	# Dark stone with a fresh pale break remains distinct from the sand and dust.
	for i in 27:
		var f := fmod(i*0.618, 1.0)
		var g := fmod(i*0.414+0.27, 1.0)
		var yaw := lerpf(-1.04, 1.08, i/26.0)
		var ray := Vector3(sin(yaw), 0, cos(yaw))
		var base := ray*(0.05+g*0.14)+Vector3.UP*(0.035+g*0.026)
		var kick := ray*(0.61+f*0.69)
		var spine := (ray+Vector3.UP*(0.26+g*0.51)).normalized()
		var len_chip := 0.076+g*0.095
		p.motion(kick, Vector3.UP*(0.072+f*0.135), f*0.072, 0.75+g*0.24)
		p.shard(base, spine, len_chip, 0.049+f*0.037, Color("504653"), 0.03)
		p.shard(base+spine*len_chip*0.25+Vector3.UP*0.008, spine, len_chip*0.59, 0.035+f*0.019, Color("c4aa92"), 0.07)
	# Powder rolls behind the moving chips, not a vertical puff over the boot.
	for i in 9:
		var f := i/8.0
		var g := fmod(i*0.618, 1.0)
		var yaw := lerpf(-0.94, 0.94, f)
		var ray := Vector3(sin(yaw), 0, cos(yaw))
		p.motion(ray*(0.37+g*0.53)+Vector3.UP*0.06, Vector3.UP*(0.04+g*0.08), g*0.12, 1.0)
		p.puff(ray*(0.06+g*0.19)+Vector3.UP*0.077, 0.23+g*0.17,
			Color("ac907bb2") if i%3 else Color("806958bb"))
	p.finish()


static func _knife_work(book: Dictionary) -> void:
	var p = Pen.page(book, "knife_work/load", "tip", 0.10, true)
	# Three chips on the cutting ridge like a ratchet wound to the first tooth.
	for i in 3:
		p.motion(Vector3.FORWARD*0.035, Vector3.ZERO, 0.10*i, 1.0)
		p.shard(Vector3(0.017, 0, 0.08+i*0.043), Vector3(0.30, 0.28, -0.91), 0.045, 0.015, Color("b9ab93"))
	p.finish()

	# Ride the wrist through the return rather than freezing a blade-length streak
	# in the guard. Only the swarf stays behind in the solved jab frame.
	for beat in 3:
		var key := "knife_work/arc:%d" % beat
		var high := beat == 1
		var stop := beat == 2
		var radius := 0.108 if beat == 0 else (0.081 if high else 0.12)
		p = Pen.page(book, key, "tip", 0.048 if stop else 0.043, true)
		# Dark shoulder and an exposed porcelain-white point: one axial glint,
		# with no coincident surfaces or warm ribbon to blend into leather.
		var join := Vector3.FORWARD*(0.09 if high else 0.075)
		var lip := join + Vector3.BACK*0.03
		_quill(p, Vector3.BACK*0.095, lip, join+Vector3.FORWARD*0.025,
			0.055 if stop else 0.045, 0.038, Color("281834"), Color("68385e"))
		p.spark(join, Vector3.FORWARD, 0.155 if high else 0.13, 0.041, Color.WHITE)
		# Cant the collar out of the blade plane. It intersects the point, but
		# presents a visible ellipse beside the gauntlet instead of an edge-on line.
		var normal := Vector3(-0.81 if high else 0.86, -0.38 if stop else 0.36, -0.70).normalized()
		var center := Vector3(0.034 if not high else -0.022, 0.018, 0.015)
		var pieces := beat+1
		for k in pieces:
			p.hoop(center, normal, radius, 0.019 if stop else 0.017, Color("f3dbad"),
				0.21+TAU*k/pieces, (TAU-0.36*beat)/pieces)
		p.finish()

		p = Pen.page(book, key+"@swarf", "tip", 0.077 if stop else 0.068)
		# Throw filings away from the guard on both flanks. First jab lifts a
		# crown, second skives sideways, third spits a lower, heavier fork.
		for i in 4:
			var side := -1.0 if i%2 == 0 else 1.0
			var outer := i >= 2
			var lift := (0.32 if outer else 1.05) if beat == 0 else (-0.48 if outer else 0.29)
			if stop:
				lift = 0.39 if outer else -0.91
			var d := Vector3(side*(1.0 if outer else 0.58), lift, 0.66 if outer else 0.32).normalized()
			var at := center+d*radius
			p.motion(d*(0.14 if outer else 0.10), Vector3.ZERO, 0, 0.93 if outer else 1.0)
			p.shard(at+d*0.024, d, 0.09, 0.035, Color("884765"), 0.22)
			p.spark(at+d*0.058, d, 0.10 if outer else 0.075, 0.024, Color("ffe0ab"))
		p.finish()


# Ridged, cupped scales. A bent leading vein catches gold against a violet belly.
static func _scale(p, root: Vector3, long_axis: Vector3, span: Vector3, wing: Color, vein: Color) -> void:
	var l := root + long_axis*0.60 - span
	var r := root + long_axis*0.70 + span
	var crest := root + long_axis*0.55 + span.cross(long_axis).normalized()*span.length()*0.68
	var tip := root + long_axis
	p.face(root, l, crest, wing, 0.28)
	p.face(crest, l, tip, wing.darkened(0.24), 0.18)
	p.face(crest, tip, r, vein, 0.38)
	p.face(root, crest, r, wing, 0.25)


static func _moth(book: Dictionary) -> void:
	var p = Pen.page(book, "moth_stitch/load", "tip", 0.12, true)
	# Lay silk down the knife like loose turns on a bobbin.
	var turns := PackedVector3Array()
	for i in 30:
		var t := i/29.0
		turns.append(Vector3(0.034*cos(t*TAU*1.7), 0.027*sin(t*TAU*1.7), 0.245*(1.0-t)))
	p.tube(turns, 0.009, GOLD, 0.54)
	p.finish()

	# Snapshot beside the temple on the first high jab. The head slips OUT of it.
	p = Pen.page(book, "moth_stitch/arc:0@slip", "head", 0.24)
	for i in 12:
		var s := -1.0 if i >= 7 else 1.0
		var f := (i%7)/6.0
		var g := fmod(i*0.618+0.15, 1.0)
		var at := Vector3(s*(0.13+0.13*f), 0.105-0.22*f, 0.07+g*0.076)
		p.motion(Vector3(s*(0.065+f*0.13), -0.06*f, 0.085+f*0.08), Vector3.UP*0.045, 0.05*g, 0.80+0.20*f)
		_scale(p, at, Vector3(s*(0.055+0.085*g), 0.07-0.15*f, 0.055), Vector3(-s*0.014, 0.015, -0.015),
			LILAC if i%3 else GOLD, GOLD if i%3 else LILAC)
	p.finish()

	for beat in 2:
		var s := 1.0 if beat == 0 else -1.0
		p = Pen.page(book, "moth_stitch/arc:%d" % beat, "tip", 0.21 if beat == 0 else 0.16)
		# Loose eye at the high pass; slim, nearly closed return eye below it.
		var eye := PackedVector3Array()
		var piping := PackedVector3Array()
		for i in 19:
			var f := i/18.0
			var a := TAU*f
			var q := Vector3(s*(0.04 if beat == 0 else 0.02)*sin(a), s*0.044*sin(a)+0.009*sin(2.0*a),
				-0.078+0.185*cos(a))
			eye.append(q)
			piping.append(q+Vector3(0.009*cos(2.0*a), 0.009*sin(2.0*a), 0))
		p.motion(Vector3.BACK*0.05, Vector3.ZERO, 0, 0.91)
		p.tube(eye, 0.013, GOLD, 0.57)
		p.tube(piping, 0.007, LILAC, 0.45)
		for i in 6:
			var a := i*2.4
			var d := Vector3(cos(a), s*sin(a)*0.8, -0.35).normalized()
			p.motion(d*(0.09+i*0.012), Vector3.UP*0.022, 0.03*i, 1.0)
			_scale(p, Vector3.FORWARD*0.14+d*0.021, d*(0.065+i*0.005), d.cross(Vector3.BACK)*0.022, LILAC, GOLD)
		p.finish()
	_moth_seam(book)


static func _moth_seam(book: Dictionary) -> void:
	# Local -Z is the second-to-first TIP chord, not the direction of either jab.
	# Endpoints stay pinned. The doubled slack silk pulls through the eye into a
	# single bright seam, leaving a couple of loose violet scales behind.
	var p = Pen.page(book, "moth_stitch/arc:1@seam", "stitch", 0.17)
	for stage in 3:
		var bow := 0.088 if stage == 0 else (0.041 if stage == 1 else 0.005)
		var start := 0.0 if stage == 0 else (0.21 if stage == 1 else 0.44)
		var stop := 0.28 if stage == 0 else (0.51 if stage == 1 else 1.0)
		p.motion(Vector3.ZERO, Vector3.ZERO, start, stop)
		for ply in 2:
			var silk := PackedVector3Array()
			var s := -1.0 if ply == 0 else 1.0
			for j in 19:
				var t := j/18.0
				var slack := sin(PI*t)*bow
				silk.append(Vector3(slack*(0.62+s*0.42*cos(t*TAU)), slack*(0.7*sin(t*TAU)+s*0.40), -t))
			p.tube(silk, 0.009 if ply == 0 else 0.007, GOLD if ply == 0 else LILAC, 0.65)
	for i in 3:
		var s := 1.0 if i%2 == 0 else -1.0
		p.motion(Vector3(s*0.068, -0.045, 0.02), Vector3.UP*0.03, 0.43+i*0.055, 1.0)
		_scale(p, Vector3(0, 0, -0.19-i*0.28), Vector3(s*0.046, 0.033, -0.045), Vector3(-0.009, s*0.01, 0.014), LILAC, GOLD)
	p.finish()


static func _backstab(book: Dictionary) -> void:
	# The near half of a cloak winds in over the shoulder BEFORE the blink.
	var p = Pen.page(book, "backstab/load", "chest", 0.20, true)
	for i in 6:
		var f := i/5.0
		var at := Vector3(0.24-0.045*f, 0.17-0.21*f, 0.04)
		p.motion(Vector3(-0.13, 0.06, -0.10), Vector3.UP*0.035, f*0.12, 1.0)
		_scale(p, at, Vector3(0.10-0.26*f, -0.31-0.18*f, 0.28), Vector3(0.048, 0.023, -0.032), INK, Color("554366"))
	p.finish()

	# A standing corkscrew cut from wet ink; separate facets fold inward.
	# World snapshot at the DEPARTURE chest, never attached across a transform snap.
	p = Pen.page(book, "backstab/blink", "chest", 0.26)
	for band in 3:
		for i in 12:
			var t := i/12.0
			var a := TAU*(t*0.91+band/3.0)
			var b := a+TAU*0.91/12.0
			var n := Vector3(cos(a), 0, sin(a))
			var m := Vector3(cos(b), 0, sin(b))
			var r := 0.20+0.18*sin(PI*t)
			var q := n*r + Vector3.UP*(-0.66+t*1.02)
			var e := m*(0.20+0.18*sin(PI*(t+1.0/12.0))) + Vector3.UP*(-0.66+(t+1.0/12.0)*1.02)
			var fold := (q+e)*0.5+n*0.059+Vector3.DOWN*0.087
			p.motion(-n*r*0.84+Vector3.UP*(0.29-0.48*t), Vector3.ZERO, 0, 0.86+0.13*t)
			p.face(q, e, fold, Color("48314f"), 0.20)
			p.face(q, fold, q-n*0.073+Vector3.DOWN*0.17, INK, 0.10)
			if i%3 == 1:
				p.puff(q, 0.21+0.10*t, Color("292237c8"))
				p.shard(fold, (e-q).normalized(), 0.10, 0.027, Color("aa67c7"), 0.61)
	p.finish()

	# Two broken pressure fronts roll off the arrival shoulder, not a floor portal.
	p = Pen.page(book, "backstab/reentry", "chest", 0.25)
	var axis := Vector3(0.67, 0.23, -0.70).normalized()
	for i in 7:
		var a := TAU*i/7.0
		var arm := Vector3.UP.cross(axis).normalized()*cos(a) + axis.cross(Vector3.UP.cross(axis).normalized())*sin(a)
		var q := arm*0.21 + Vector3.UP*0.08
		p.motion(arm*0.19+axis*0.07, Vector3.ZERO, 0.015*i, 0.90)
		_scale(p, q, axis.cross(arm)*0.21-arm*0.046, axis*0.038, Color("465474"), Color("a3bace"))
	p.motion(-axis*0.08, Vector3.ZERO, 0, 0.72)
	p.hoop(Vector3.UP*0.08, axis, 0.265, 0.014, Color("8ba5c1"), -0.2, 4.3)
	p.finish()

	# Four sheared lips of the same puncture. Only the initial glints meet at
	# the tip; the fragments peel forward and apart, leaving the steel exposed.
	p = Pen.page(book, "backstab/stab", "tip", 0.235)
	for i in 4:
		var a := 0.68+i*PI*0.5
		var radial := Vector3(cos(a), sin(a), 0)
		var tangent := Vector3(-radial.y, radial.x, 0)
		var deep := i%2 == 1
		var drive := (radial*(0.52 if deep else 0.92)+Vector3.FORWARD*(0.84 if deep else 0.39)).normalized()
		p.motion(drive*0.035, Vector3.ZERO, 0, 0.16)
		p.spark(Vector3.FORWARD*0.024+radial*0.016, drive, 0.16 if deep else 0.21, 0.029, Color("ffb599"))
		# A split, hooked piece of volcanic glass. Two shoulders, a keel and a
		# hollow inside; the far blades turn into depth rather than a second X.
		var heel := radial*0.052+Vector3.FORWARD*0.038
		var knuckle := heel+drive*(0.14 if deep else 0.17)
		var left := knuckle-tangent*0.062
		var right := knuckle+tangent*0.085+Vector3.FORWARD*0.047
		var belly := knuckle+radial*0.062+Vector3.BACK*0.027
		var hollow := knuckle-radial*0.039+Vector3.FORWARD*0.029
		var hook := heel+drive*(0.30 if deep else 0.34)+tangent*(0.092 if deep else -0.049)+Vector3.FORWARD*0.08
		p.motion(drive*(0.30 if deep else 0.39)+tangent*0.045, radial*0.053, 0.015*i, 0.82+0.04*i)
		p.face(heel, left, belly, Color("3c1528"), 0.18)
		p.face(left, hook, belly, Color("241622"), 0.12)
		p.face(hook, right, belly, COAL, 0.10)
		p.face(right, heel, belly, Color("6e1934"), 0.23)
		p.face(left, heel, hollow, Color("6c233b"), 0.21)
		p.face(hollow, hook, left, Color("941639"), 0.28)
		p.face(right, hook, hollow, Color("51172e"), 0.18)
		p.face(heel, right, hollow, Color("291823"), 0.14)
		p.tube(PackedVector3Array([heel, left, hook]), 0.012, Color("ed2646"), 0.74)
		p.tube(PackedVector3Array([right, hook]), 0.008, Color("bd2043"), 0.46)

	# Broken pressure shell wraps in depth beyond the point. Each sector races
	# along its OWN normal, so the dark rim opens, splits and leaves the centre.
	for i in 9:
		var a := TAU*i/9.0+0.22
		var radial := Vector3(cos(a), sin(a), 0)
		var tangent := Vector3(-radial.y, radial.x, 0)
		var delay := 0.055+0.028*(i%3)
		var q := radial*0.16+Vector3.FORWARD*(0.14+0.054*sin(a))
		var l := q-tangent*0.055-radial*0.009
		var r := q+tangent*0.052-radial*0.009
		var lip := q+radial*0.040+Vector3.FORWARD*0.045
		var wake := q-radial*0.045+Vector3.BACK*0.039
		p.motion(radial*(0.32+0.06*cos(a))+Vector3.FORWARD*(0.15+0.08*sin(a)),
			radial*0.049+Vector3.BACK*0.052, delay, 0.87+0.05*(i%3))
		p.face(l, wake, lip, Color("371427"), 0.16)
		p.face(lip, wake, r, Color("73182e"), 0.26)
		p.tube(PackedVector3Array([l, lip, r]), 0.014, Color("861c38"), 0.44)
		p.tube(PackedVector3Array([l, lip]), 0.007, Color("e73650"), 0.56)
	p.finish()
