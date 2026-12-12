extends RefCounted
## Offline board performances. -Z is out from the board; +Y is the surface
## normal on terrain/contact pages. Keep the space above the sword hand clear.
const Pen = preload("res://tools/action_direction/ink_pen.gd")

const AIR := Color("bde6e9bc")
const GLASS := Color("84c5d35a")
const BRASS := Color("e9ad51")
const GOLD := Color("fff0ae")
const IRON := Color("627582")
const IRON_HOT := Color("ff8550")
const DUST := Color("b59b77b0")
const ROCK := Color("776a5d")
const FOAM := Color("d9f4e6df")
const GREEN := Color("549e9fb0")

static func bake(book: Dictionary) -> void:
	_shove(book)
	_bash(book)
	_charge(book)
	_slam(book)
	_hook(book)
	_tidegate(book)
	_rebuke(book)

# Tangent/normal bases are explicit: no dependence on the hoop's starting angle.
static func _xy(a: float) -> Vector3:
	return Vector3(cos(a), sin(a), 0)

static func _floor_ray(a: float) -> Vector3:
	return Vector3(sin(a), 0, -cos(a))

static func _shove(book: Dictionary) -> void:
	var p = Pen.page(book, "shield_shove/load", "shield", 0.30, true)
	# Wide air pads squash in against the FACE, not against the boss alone.
	for i in 8:
		var n := _xy(TAU * i / 8.0)
		var t := _xy(TAU * i / 8.0 + PI / 2.0)
		var heel := n * 0.245 + Vector3.FORWARD * 0.12
		p.motion(-n * 0.035 + Vector3.BACK * 0.05, Vector3.ZERO, 0.05, 1.0)
		p.tube(PackedVector3Array([heel - t * 0.081, heel + n * 0.023, heel + t * 0.081]), 0.014, AIR, 0.18)
	p.finish()
	p = Pen.page(book, "shield_shove/arc", "shield", 0.32)
	# A buckled lens: the flattened centre presses ahead; the broad lip vents
	# sideways. Separated facets keep the actual wood readable through the air.
	for i in 12:
		var a := TAU * i / 12.0
		var n := _xy(a)
		var l := _xy(a - 0.24)
		var r := _xy(a + 0.24)
		var mid := n * 0.12 + Vector3.FORWARD * 0.26
		var lip := n * 0.31 + Vector3.FORWARD * 0.07
		p.motion(Vector3.FORWARD * 0.51 + n * 0.20, n * 0.045, 0.0, 0.91)
		p.face(mid, l * 0.29 + Vector3.FORWARD * 0.085, lip, GLASS, 0.08)
		p.face(mid, lip, r * 0.29 + Vector3.FORWARD * 0.085, GLASS, 0.08)
		p.stroke(PackedVector3Array([l * 0.29 + Vector3.FORWARD * 0.085, lip, r * 0.29 + Vector3.FORWARD * 0.085]), 0.044, AIR, Vector3.BACK, 0.35)
		if i % 2 == 0:
			p.tube(PackedVector3Array([n * 0.05 + Vector3.FORWARD * 0.265, mid, n * 0.22 + Vector3.FORWARD * 0.195, lip]), 0.012, AIR)
		p.motion(n * (0.20 + 0.04 * cos(3.0 * a)), Vector3.FORWARD * 0.05, 0.02, 0.56)
		p.spark(n * 0.255 + Vector3.FORWARD * 0.045, n + Vector3.FORWARD * 0.32, 0.095, 0.014, BRASS)
	p.finish()
	p = Pen.page(book, "shield_shove/arc@drive", "support", 0.37)
	for i in 7:
		var d := _floor_ray((i - 3.0) * 0.20)
		var spread := 0.68 - 0.07 * absf(i - 3.0)
		var start := d * 0.12 + Vector3.UP * 0.045
		p.motion(d * spread, Vector3.UP * 0.10, 0.025 * absf(i - 3.0), 1.0)
		p.puff(start, 0.13 + spread * 0.09, DUST)
		p.shard(start + d * 0.07, d, 0.07, 0.026, ROCK)
	p.finish()

static func _bash(book: Dictionary) -> void:
	var p = Pen.page(book, "shield_bash/load", "shield", 0.26, true)
	var boss := Vector3.FORWARD * 0.09 # ~8 cm proud on the buckler
	for i in 4:
		var n := _xy(PI * (0.25 + i * 0.5))
		p.motion(-n * 0.10, Vector3.ZERO, 0.0, 0.98)
		p.shard(boss + n * 0.17, n, 0.11, 0.035, IRON)
		p.spark(boss + n * 0.135, -n, 0.06, 0.014, GOLD)
	p.finish()
	p = Pen.page(book, "shield_bash/arc", "shield", 0.245)
	# A punch die: one thick axial flash and its squat teeth, then the collar
	# of compressed air blowing out. Not the shove's moving plate.
	p.motion(Vector3.FORWARD * 0.10, Vector3.ZERO, 0.0, 0.46)
	p.shard(boss + Vector3.FORWARD * 0.12, Vector3.FORWARD, 0.38, 0.102, GOLD, 1.05)
	for i in 8:
		var n := _xy(TAU * i / 8.0 + 0.15)
		var d := (n + Vector3.FORWARD * 0.5).normalized()
		var extent := 0.26 if i % 2 == 0 else 0.135
		p.motion(n * 0.064, Vector3.ZERO, 0.0, 0.47)
		p.shard(boss + d * extent * 0.50, d, extent, 0.047, Color("fffadc"), 0.98)
		p.motion(n * 0.195 + Vector3.FORWARD * 0.26, Vector3.ZERO, 0.03, 0.96)
		var lip := PackedVector3Array()
		for j in 5:
			lip.append(boss + _xy(TAU * (i + j / 4.0) / 8.0) * 0.125)
		p.tube(lip, 0.032, AIR, 0.32)
		p.motion(n * (0.29 + 0.06 * sin(float(i))) + Vector3.FORWARD * 0.105, Vector3.UP * 0.07, 0.05, 0.85)
		p.shard(boss + n * 0.12, d, 0.123, 0.027, IRON, 0.24)
		p.spark(boss + n * 0.157, d, 0.10, 0.014, IRON_HOT)
	p.finish()

# Streamlines peel away from a kite's spine, wrap the real radius, then
# unfurl behind the board. Roll the delivery between left and right contacts.
static func _keel(p, roll: float, trail: float, pressing: bool) -> void:
	for side in [-1.0, 1.0]:
		for row in 3:
			var h := (row - 1.0) * 0.17
			var path := PackedVector3Array()
			for j in 13:
				var u := j / 12.0
				var w := sin(0.67 * PI * u)
				var pt := Vector3(side * (0.03 + w * (0.44 - absf(h) * 0.35) + u * u * 0.13), h * (0.57 + u) + 0.06 * w, -0.265 + 0.18 * u + trail * u * u)
				path.append(pt.rotated(Vector3.BACK, roll + side * u * 0.21))
			p.motion(Vector3.BACK * (0.07 if pressing else 0.19), Vector3(side * 0.025, 0.02, 0), row * 0.045, 1.0)
			p.stroke(path, 0.091 if row == 1 else 0.051, AIR if row != 1 else BRASS, Vector3.UP, 0.31)
			if row == 1:
				p.tube(path, 0.019, GOLD, 0.57)

static func _charge(book: Dictionary) -> void:
	var p = Pen.page(book, "shield_charge/load", "shield", 0.34, true)
	_keel(p, -0.16, 0.61, true)
	p.finish()
	# Wind sheds at each paid board pose, never swings back with the rig.
	p = Pen.page(book, "shield_charge/arc:0", "shield", 0.20)
	_keel(p, -0.31, 0.96, false)
	# First weight: the nose cleaves; two pressure chines drop outward.
	for side in [-1.0, 1.0]:
		var d := Vector3(side * 0.30, -0.17, -0.21)
		p.motion(d, Vector3.UP * 0.045, 0.0, 0.86)
		p.shard(Vector3(side * 0.20, -0.115, -0.22), Vector3(side, -0.32, 0.75), 0.47, 0.084, AIR, 0.36)
	p.finish()
	p = Pen.page(book, "shield_charge/arc:1", "shield", 0.20)
	# Second weight: the far shoulder rolls up, spilling a breaker over the top.
	_keel(p, 0.37, 0.72, false)
	for side in [-1.0,1.0]:
		p.motion(Vector3(side * 0.20,0.11,0.18), Vector3.UP * 0.08, 0.06, 0.91)
		p.stroke(PackedVector3Array([Vector3(0,0.16,-0.23),Vector3(side * 0.24,0.26,-0.14),Vector3(side * 0.40,0.31,0.04),Vector3(side * 0.48,0.20,0.22)]), 0.074, AIR, Vector3.UP, 0.28)
	p.finish()
	for beat in 2:
		p = Pen.page(book, "shield_charge/hit:%d" % beat, "contact", 0.31 + beat * 0.06)
		# Out from the solved contact plane. First is a low split spray; second
		# is an oblique plume of longer filings thrown off the rolling shoulder.
		# A stationary pressure collar at the solved contact, separate from the
		# trailing wind. First splits in two low jaws; second vents a round bell.
		for k in 10:
			var angle := TAU * k / 10.0
			var out := _floor_ray(angle)
			var squash := 0.46 if beat == 0 else 1.00
			var collar := PackedVector3Array()
			for j in 5:
				var ray := _floor_ray(angle + (j * 0.25 - 0.50) * 0.74)
				collar.append(Vector3(ray.x * 0.31,0.14,ray.z * 0.31 * squash))
			p.motion(Vector3(out.x,0.23,out.z * squash) * (0.26 + beat * 0.10), Vector3.UP * 0.075, 0.014 * (k % 2), 0.90)
			p.tube(collar, 0.043 if beat == 0 else 0.053, Color("efb670") if beat == 0 else Color("d2e8e7"), 0.48)
		for i in 11:
			var a := TAU * i / 11.0
			var d := Vector3(cos(a), 0.34 + 0.20 * sin(2.0 * a), 0.32 * sin(a)).normalized()
			if beat == 1:
				d = Vector3(0.33 + 0.48 * cos(a), 0.72 + 0.37 * sin(a), -0.47 + 0.52 * sin(2.0 * a)).normalized()
			var len_m := 0.17 + 0.11 * absf(sin(a * 1.5)) + 0.05 * beat
			p.motion(d * (0.46 + len_m), Vector3.UP * 0.21, 0.014 * (i % 4), 0.97)
			p.shard(d * 0.13, d, len_m, 0.052, Color("ba663c"))
			p.spark(d * 0.18, d, len_m * 0.80, 0.030, GOLD)
		p.finish()
	p = Pen.page(book, "shield_charge/brake", "support", 0.46)
	# The braking shoe plows gravel into two shoulders of a furrow; its long
	# dust tail hangs BEHIND the toe. One grounded impression, not a trail loop.
	for side in [-1.0, 1.0]:
		for i in 8:
			var u := i / 7.0
			var start := Vector3(side * (0.04 + u * 0.17), 0.045, 0.015 + u * 1.17)
			var scatter := Vector3(side * (0.28 + u * 0.09), 0.055, 0.16 + u * 0.31)
			# The furrow runs from the planted heel, then two staggered ridges
			# lift and roll back in its tracks. Leave the centre groove exposed.
			p.motion(Vector3.ZERO, Vector3.ZERO, 0.17 * u, 0.96)
			p.shard(start, Vector3(side * 0.14,0.15,1), 0.28, 0.14 - u * 0.05, Color("776349"))
			p.motion(scatter, Vector3.UP * (0.27 + 0.13 * sin(i * 2.4)), u * 0.20, 0.88)
			p.shard(start + Vector3.UP * 0.045, Vector3(side,0.58,u - 0.3), 0.17 - 0.04 * u, 0.09, Color("b09a79"))
			p.motion(scatter * 1.16, Vector3.UP * (0.15 + u * 0.16), 0.05 + u * 0.24, 1.0)
			p.puff(start, 0.35 + u * 0.21, Color("c6a174d9"))
	p.finish()

static func _slam(book: Dictionary) -> void:
	var p = Pen.page(book, "shield_slam/load", "shield", 0.50, true)
	# Amber weight gathers on the tower's two iron bands. Only on the final
	# downstroke does the gold strip upward from the elevated board.
	for band in [-0.253, 0.253]:
		for side in [-1.0, 1.0]:
			p.motion(Vector3(0, -0.048, 0), Vector3.UP * 0.024, 0.10, 0.84)
			p.shard(Vector3(side * 0.19, band, -0.103), Vector3.RIGHT, 0.31, 0.049, BRASS, 0.39)
	p.finish()
	# Cue cancellation cuts this page at .50s. Reserve the shader's natural
	# fade for AFTER that point: lip stripes ignite at .30s and stay on the
	# falling edge until contact. Rim socket is .384 m above tower centre.
	p = Pen.page(book, "shield_slam/load@fall", "rim", 0.69, true)
	for i in 5:
		var x := (i - 2.0) * 0.205
		var lip := Vector3(x, sqrt(0.48 * 0.48 - x * x) - 0.384, -0.05)
		var length_m := 0.54 + 0.29 * absf(x) / 0.41 + 0.08 * sin(i * 2.0)
		var strand := PackedVector3Array([lip, lip + Vector3(0,0.11,-0.055), lip + Vector3(x * 0.18,length_m * 0.61,-0.11), lip + Vector3(x * 0.36,length_m,-0.08)])
		p.motion(Vector3.ZERO, Vector3.ZERO, (0.30 + 0.007 * (i % 3)) / 0.69, 1.0)
		p.stroke(strand, 0.125, Color("ffad26"), Vector3.BACK, 0.74)
		# Round hot metal core also reads when the board turns edge-on.
		p.tube(strand, 0.025, GOLD, 0.94)
	p.finish()
	p = Pen.page(book, "shield_slam/ring", "shield", 0.17, true)
	for i in 5:
		var at := Vector3((i - 2.0) * 0.156, 0.33, -0.10)
		p.motion(Vector3.DOWN * 0.22, Vector3.ZERO, 0.0, 0.83)
		p.spark(at, Vector3.UP, 0.24 + 0.06 * (i % 2), 0.031, GOLD)
	p.finish()
	p = Pen.page(book, "shield_slam/ring@terrain", "support", 0.70)
	# Fractured basin: dark fresh cuts, lifted bevels and broken radial seams.
	for i in 17:
		var a := TAU * i / 17.0
		var b := TAU * (i + 1) / 17.0
		var n := _floor_ray(a)
		var m := _floor_ray(b)
		var cut := n * (0.59 + 0.096 * sin(i * 2.31)) + Vector3.UP * 0.022
		var ridge := n * (0.87 + 0.095 * sin(i * 2.31)) + Vector3.UP * (0.105 + 0.04 * cos(i * 3.13))
		var next := m * (0.59 + 0.096 * sin((i + 1) * 2.31)) + Vector3.UP * 0.022
		p.motion(Vector3.ZERO, Vector3.ZERO, 0.0, 1.0)
		p.face(Vector3.UP * 0.016, cut, next, Color("4e4037bc"), 0.03)
		p.face(cut, ridge, next, ROCK, 0.05)
		p.face(ridge, m * 0.95 + Vector3.UP * 0.018, next, Color("8a7760"), 0.04)
		p.stroke(PackedVector3Array([cut * 0.84 + Vector3.UP * 0.018, ridge, n * 1.11 + m * 0.14 + Vector3.UP * 0.023, n * (1.30 + 0.27 * absf(sin(i))) + Vector3.UP * 0.02]), 0.045, Color("473b32"), Vector3.UP, 0.02)
		# Fine chips at the torn lip only. The larger stones clear the surface
		# as a separate volley below, away from the contact silhouette.
		if i % 2 == 0:
			p.motion(n * 0.65, Vector3.UP * 0.38, 0.012 * (i % 4), 0.73)
			p.shard(cut + Vector3.UP * 0.105, n + Vector3.UP * cos(a), 0.19, 0.105, ROCK)
	# Two pressure fronts at different radii and speeds. Each sector has its
	# own radial flight so both collars actually travel instead of just fading.
	for wave in 2:
		for i in 24:
			var a := TAU * (i + 0.5) / 24.0
			var r := 1.02 + wave * 0.27
			var path := PackedVector3Array()
			for j in 5:
				path.append(_floor_ray(a + (j / 4.0 - 0.5) * TAU / 24.0) * r + Vector3.UP * (0.09 - 0.036 * wave))
			p.motion(_floor_ray(a) * (0.76 + wave * 0.73), Vector3.UP * 0.04, 0.05 + wave * 0.13, 0.71 + wave * 0.23)
			p.tube(path, 0.047 - wave * 0.013, Color("d4af80ce") if wave == 0 else AIR, 0.18)
	# Dust blows through a vent on the downrange side, not straight between
	# the board and the camera. A dense ochre throat, staggered sand billows,
	# then chalky rolling shoulders at the crown. Negative space on caster side.
	var vent := Vector3(-0.43, 0.11, -0.77)
	for tier in 4:
		for lobe in 4:
			var a := lobe * PI * 0.5 + 0.91 * tier
			var curl := _floor_ray(a)
			var u := tier / 3.0
			var root := vent + Vector3(-0.09,0.16,-0.12) * tier + curl * (0.08 + u * 0.14)
			var rise := Vector3(-0.13,0.52 + 0.67 * u,-0.22) + curl * (0.10 + 0.12 * u)
			var onset := 0.016 * lobe + 0.025 * tier
			p.motion(rise, Vector3.UP * 0.29, onset, 0.81 + 0.058 * tier)
			p.puff(root, 0.74 + 0.24 * u, Color("aa753eff").lerp(Color("f3d79bfa"), u))
	# Slabs flip through their apex, exposing a pale cleavage face on the
	# way down. The up/down poses meet at the same apex; short overlapping
	# envelopes trade the dark flying profile for the broad broken face.
	for i in 8:
		var a := -1.76 + i * 0.50
		var n := _floor_ray(a)
		var roll := 0.5 + 0.5 * sin(i * 2.39)
		var base := n * (0.63 + roll * 0.20) + Vector3.UP * 0.19
		var apex := base + n * (0.30 + roll * 0.22) + Vector3.UP * (0.64 + roll * 0.59)
		var onset := 0.026 * (i % 3)
		var crest := 0.35 + 0.08 * roll
		var long_axis := n.rotated(Vector3.UP, 0.39) + Vector3.UP * (0.9 - roll)
		var width := 0.20 + 0.097 * roll
		var span := 0.30 + 0.15 * roll
		p.motion(apex - base, Vector3.UP * 0.10, onset, crest + 0.12)
		p.shard(base, long_axis, span, width, Color("786d63"))
		p.shard(base + long_axis.normalized() * 0.06 + Vector3.UP * 0.035, n, span * 0.70, width * 0.85, Color("ad9171"))
		p.motion(n * 0.39 + Vector3.DOWN * (apex.y - 0.17), Vector3.UP * 0.23, crest, 0.91 + 0.01 * i)
		var flank := n.cross(Vector3.UP)
		p.shard(apex, flank + Vector3.DOWN * 0.38, span, width, Color("ad9171"))
		p.shard(apex + flank * 0.068 - Vector3.UP * 0.038, n, span * 0.72, width * 0.85, Color("786d63"))
	p.finish()

static func _hook(book: Dictionary) -> void:
	var p = Pen.page(book, "rim_hook/load", "rim", 0.22, true)
	# A cocked, open jaw on the rim, pointing across the body before the yank.
	var tooth := PackedVector3Array([Vector3(-0.13,-0.045,-0.03), Vector3(-0.02,0.016,-0.06), Vector3(0.10,0.025,-0.11), Vector3(0.14,-0.01,-0.14), Vector3(0.11,-0.075,-0.12)])
	p.motion(Vector3.RIGHT * 0.044, Vector3.UP * 0.018, 0.02, 0.98)
	p.tube(tooth, 0.022, IRON, 0.23)
	p.shard(tooth[-1], Vector3(-0.35,-0.9,0.22), 0.09, 0.031, BRASS)
	p.finish()
	p = Pen.page(book, "rim_hook/arc", "rim", 0.28)
	for i in 5:
		var d := Vector3(0.48 + 0.32 * i, 0.68 - i * 0.27, -0.30).normalized()
		p.motion(d * 0.145, Vector3.ZERO, 0.0, 0.43)
		p.spark(Vector3.FORWARD * 0.055, d, 0.15, 0.024, GOLD)
	p.finish()
	p = Pen.page(book, "rim_hook/arc@lash", "rim_aim", 0.31)
	# Seen side-on the lash dips below the crossed steel, doubles back and
	# rises. Seen downrange it opens a broad bow to the left of the board.
	var whip := PackedVector3Array([Vector3(0.01,0,-0.02), Vector3(0.09,-0.065,-0.09), Vector3(0.015,-0.175,-0.12), Vector3(-0.18,-0.25,-0.09), Vector3(-0.42,-0.30,0.09), Vector3(-0.66,-0.24,0.34), Vector3(-0.82,-0.055,0.56), Vector3(-0.86,0.18,0.72)])
	for i in range(whip.size() - 1):
		var d := (whip[i + 1] - whip[i]).normalized()
		var mid := whip[i].lerp(whip[i + 1], 0.5) + Vector3.UP * 0.012
		var strand := PackedVector3Array([whip[i], mid, whip[i + 1]])
		p.motion(Vector3(-0.11,0.03,0.08), Vector3.DOWN * 0.045, 0.025 + i * 0.062, 0.68 + i * 0.05)
		p.tube(strand, 0.032 - i * 0.0034, Color("71adba"), 0.17)
		p.stroke(strand, 0.12 - i * 0.013, Color("bddadbca"), Vector3.BACK, 0.23)
		for j in 2:
			var fling := (d + Vector3(0,(0.35 if j == 0 else -0.49),0.21)).normalized()
			p.motion(fling * (0.26 + 0.035 * i), Vector3.UP * 0.075, 0.04 + i * 0.065 + j * 0.03, 0.76 + i * 0.038)
			var lip := mid + Vector3(0,0.046 - j * 0.084,0.015 * i)
			p.shard(lip, fling, 0.16 + i * 0.011, 0.047 - j * 0.007, Color("bd4c28"), 0.28)
			p.spark(lip + fling * 0.088, fling, 0.11 + i * 0.012, 0.026, IRON_HOT)
	p.finish()

# A section through the curling gale wall. Foot, belly and rolled crest sit
# at different depths; the long open ends follow the sideways swing of the kite.
static func _swell(u: float, level: float) -> Vector3:
	# A single gate opens from a narrow hinge into a broad sideways sheet.
	# Offset fore and aft as well as laterally, so even an edge view has depth.
	var fan := sin(u * PI * 0.63)
	var fold := sin(level * PI) * (0.035 + fan * 0.17)
	return Vector3(-0.09 - 1.60 * u - fold, -0.24 - 0.27 * fan + level * (0.17 + fan * 0.73), -0.07 - 0.68 * sin(u * PI) + 0.37 * u * u - fold + 0.09 * level * level)

static func _tidegate(book: Dictionary) -> void:
	var p = Pen.page(book, "tidegate/load", "shield", 0.26, true)
	# Air catches on the inboard rail as the heavy gate begins to open.
	for i in 4:
		var y := (i - 1.5) * 0.132
		p.motion(Vector3(-0.075,0.014,-0.045), Vector3.RIGHT * 0.025, i * 0.07, 1.0)
		p.stroke(PackedVector3Array([Vector3(0.43,y - 0.05,0.25), Vector3(0.365,y,0.065), Vector3(0.282,y + 0.027,-0.075), Vector3(0.15,y + 0.061,-0.14)]), 0.065, FOAM, Vector3.UP, 0.29)
	p.finish()
	p = Pen.page(book, "tidegate/arc", "rim_aim", 0.34)
	for i in 16:
		var u := i / 16.0
		var v := (i + 1.0) / 16.0
		var m := (u + v) * 0.5
		var n := _floor_ray(-0.35 - 1.16 * m)
		p.motion(n * (0.17 + 0.24 * u) + Vector3.LEFT * (0.08 + 0.22 * u), Vector3.UP * 0.065, 0.02 + 0.39 * u, 0.70 + 0.30 * u)
		for row in 3:
			var y := row / 3.0
			var z := (row + 1.0) / 3.0
			var a := _swell(u, y)
			var b := _swell(v, y)
			var c := _swell(v, z)
			var d := _swell(u, z)
			# Leave wind windows under the crest; shade the bowed thickness with
			# raised flutes and a foam lip instead of painting a fan on the floor.
			if i >= 2 and (i + row * 2) % 5 != 2:
				p.face(a,b,c,Color("247bc88b"),0.11)
				p.face(a,c,d,Color("83daff84"),0.14)
			p.tube(PackedVector3Array([a, _swell(m,y) + n * 0.02, b]), 0.013 + 0.005 * row, Color("4cbfffc8"))
		p.tube(PackedVector3Array([_swell(u,1.0), _swell(m,1.0) + Vector3.UP * 0.021, _swell(v,1.0)]), 0.039, FOAM, 0.38)
		if i >= 3 and i % 4 == 0:
			var curl := PackedVector3Array()
			var eye := _swell(m, 0.83) - n * 0.082
			for j in 13:
				var f := j / 12.0
				var a := f * TAU * 1.13
				curl.append(eye + (n * cos(a) + Vector3.UP * sin(a)) * (0.21 - 0.15 * f) + Vector3.LEFT * 0.25 * f)
			p.motion(n * 0.36 + Vector3.LEFT * 0.28, Vector3.UP * 0.16, 0.20 + u * 0.32, 1.0)
			p.tube(curl, 0.017, FOAM, 0.32)
			p.puff(eye, 0.127, Color("d0c4a394"))
	p.finish()
	p = Pen.page(book, "tidegate/arc@hold", "support", 0.37)
	# A low bowing ridge of compressed dust rolls away from the planted boot.
	# Sectors overlap as they translate out: no dotted line of static marks.
	for i in 18:
		var a := 0.64 - 2.12 * i / 17.0
		var n := _floor_ray(a)
		var front := PackedVector3Array()
		for j in 5:
			front.append(_floor_ray(a + (j * 0.25 - 0.50) * 0.31) * 0.64 + Vector3.UP * 0.052)
		p.motion(n * 0.87, Vector3.UP * 0.039, 0.19 + 0.003 * i, 0.97)
		p.tube(front, 0.041, Color("77ceffcb"), 0.21)
		if i % 3 == 1:
			p.motion(n * 0.74, Vector3.UP * 0.10, 0.23 + 0.003 * i, 1.0)
			p.puff(n * 0.66 + Vector3.UP * 0.052, 0.22, Color("cbb188b0"))
	p.finish()

static func _rebuke(book: Dictionary) -> void:
	var p = Pen.page(book, "rebuke/load", "rim", 0.32, true)
	# A dipped edge picks up a thin seam of gold; no hemisphere around caster.
	for side in [-1.0, 1.0]:
		p.motion(Vector3(-side * 0.045,0.024,0), Vector3.DOWN * 0.035, 0.17, 1.0)
		p.tube(PackedVector3Array([Vector3(side * 0.19,-0.09,-0.042), Vector3(side * 0.13,-0.027,-0.055), Vector3(side * 0.062,0,-0.058)]), 0.017, BRASS, 0.35)
	p.finish()
	p = Pen.page(book, "rebuke/arc", "rim", 0.26)
	var seat := Vector3(0, 0.02, -0.058)
	# Tall heraldic star rising from one point on the rim. The sideways arms
	# are short; the lifted point and canted circlet read above the silhouette.
	p.motion(Vector3.UP * 0.09, Vector3.ZERO, 0.0, 0.59)
	for d in [Vector3.UP * 0.51,Vector3.RIGHT * 0.22,Vector3.DOWN * 0.12,Vector3.LEFT * 0.22,Vector3.FORWARD * 0.23]:
		p.shard(seat + d * 0.46, d.normalized(), d.length(), 0.056, GOLD, 1.10)
	p.shard(seat, Vector3.UP, 0.15, 0.079, Color("ffffe7"), 1.12)
	p.motion(Vector3(0,0.13,-0.09), Vector3.ZERO, 0.025, 0.77)
	p.hoop(seat, Vector3(0,0.69,0.72).normalized(), 0.263, 0.020, GOLD)
	for i in 9:
		var a := lerpf(-0.96, 0.82, i / 8.0)
		var d := Vector3(sin(a),cos(a),-0.15 - 0.20 * sin(2.0 * i)).normalized()
		p.motion(d * (0.32 + 0.09 * cos(i * 2.14)), Vector3.UP * 0.078, (i % 3) * 0.021, 0.90 + 0.031 * (i % 3))
		p.spark(seat + d * 0.085, d, 0.12 + 0.066 * cos(i), 0.023, GOLD)
	# Brief shimmer barrier: three nested bowed slivers, retreating UP from
	# the pop, with clear air between them. No blocked-hit or extra attack tick.
	for i in 3:
		var arch := PackedVector3Array()
		for j in 11:
			var a := PI * j / 10.0
			arch.append(seat + Vector3(0.31 * cos(a), 0.17 * sin(a) + i * 0.049, -0.11 * sin(a) + i * 0.04))
		p.motion(Vector3(0,0.14,0.045), Vector3.ZERO, 0.06 + i * 0.065, 0.85 + i * 0.075)
		p.stroke(arch, 0.034, Color("f6d89591"), Vector3.BACK, 0.31)
	p.finish()
