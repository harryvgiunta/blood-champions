extends RefCounted
## Elemental techniques. Socket metres: downrange is -Z; +Y is the solved
## receiving normal for contacts. Only a missile page can turn with a carrier.
const Pen = preload("res://tools/action_direction/ink_pen.gd")
const Staff = preload("res://tools/action_direction/staffworks_ink.gd")
const Fletch = preload("res://tools/action_direction/fletchers_ink.gd")
const BARK := Color("17462a")
const VINE := Color("13ba42")
const LIME := Color("93ff25")
const POLLEN := Color("e4ff61")
const DEEP := Color("144eb3")
const ICE := Color("22bdff")
const SNOW := Color("c9faff")
const COAL := Color("9a2211")
const FIRE := Color("ff4d09")
const SUN := Color("ffb520")
const HOT := Color("fff393")
const WINE := Color("700421")
const RED := Color("fb0323")
const STEEL := Color("ffe3cd")

static func bake(book: Dictionary) -> void:
	_thorn(book)
	_spore(book)
	_frost(book)
	_star(book)
	_sun(book)
	_needle(book)
	_rime(book)
	_briar(book)
	_sear(book)
	_glacier(book)
	_viper(book)
	_guard(book)

static func _wheel(a: float) -> Vector3:
	return Vector3(cos(a), sin(a), 0)

static func _floor(a: float) -> Vector3:
	return Vector3(sin(a), 0, -cos(a))

# Folded, hooked blade of a leaf with a luminous midrib. Its bend, breadth
# and vein follow the same motion ticket, so it never separates in flight.
static func _leaf(p, root: Vector3, tip: Vector3, lip: Vector3, face := VINE) -> void:
	var rib := (tip - root).cross(lip).normalized() * lip.length() * 0.54
	var mid := root.lerp(tip, 0.42) + rib + lip * 0.23
	Staff._keel(p, root, mid, tip, lip, rib, face, LIME, 0.34)
	p.tube(PackedVector3Array([root, mid + rib, tip]), lip.length() * 0.105, POLLEN, 0.78)

# Hexagonal prism with an oblique cleave at one end and a long point at
# the other. Alternate glass value on adjacent faces to preserve the arris.
static func _crystal(p, root: Vector3, tip: Vector3, radius: float) -> void:
	var axis := (tip - root).normalized()
	var x := Pen._ortho(axis) * radius
	var y := axis.cross(x)
	var collar := root.lerp(tip, 0.58)
	for i in 6:
		var a := i * TAU / 6.0
		var b := (i + 1) * TAU / 6.0
		var v := x * cos(a) + y * sin(a)
		var w := x * cos(b) + y * sin(b)
		var heel := root + v * 0.67 + axis * radius * (1.0 + sin(a))
		var next := root + w * 0.67 + axis * radius * (1.0 + sin(b))
		var side := ICE if i % 2 else DEEP
		p.face(root, next, heel, DEEP)
		p.face(heel, next, collar + w, side, 0.19)
		p.face(heel, collar + w, collar + v, ICE if i == 2 else side, 0.46)
		p.face(collar + v, collar + w, tip, SNOW if i % 3 == 0 else ICE, 0.83)
	p.tube(PackedVector3Array([root + x * 0.67 + axis * radius, collar + x, tip]), radius * 0.10, SNOW, 1.12)

# Chasing curved gashes. One stroke has depth at grazing angles and a much
# broader, hot-edged shoulder when viewed from above.
static func _crescent(p, center: Vector3, normal: Vector3, start: Vector3,
		sweep: float, width: float, dye: Color, lip: Color) -> void:
	var line := PackedVector3Array()
	for i in 15:
		line.append(center + start.rotated(normal, sweep * i / 14.0))
	p.stroke(line, width, dye, normal, 0.53)
	p.tube(line, 0.115 * width, lip, 0.98)

static func _thorn(book: Dictionary) -> void:
	# A tightening tendril into which three ranks of recurved spines seat.
	var p = Pen.page(book, "thorn_lance/load", "staff", 0.45, true)
	for i in 3:
		var a := i * TAU / 3.0
		var gap := _wheel(a) * 0.27
		p.motion(-gap, _wheel(a + 1.5) * 0.19, 0.045 * i, 1.0)
		var vine := Fletch._coil(-0.37, 0.28, 0.02, 0.13, a, 0.41, 12)
		for j in vine.size(): vine[j] += gap
		p.tube(vine, 0.024, VINE, 0.34)
		_leaf(p, vine[6], vine[9] + _wheel(a + 1.2) * 0.20, _wheel(a + 2.8) * 0.056)
	p.finish()
	p = Pen.page(book, "thorn_lance/cast", "staff", 0.33)
	for i in 6:
		var a := i * TAU / 6.0
		var d := _wheel(a)
		p.motion(d * 0.24 + Vector3.BACK * 0.17, _wheel(a + 1.5) * 0.22, i * 0.023, 1.0)
		_leaf(p, d * 0.06, d * 0.29 + Vector3.BACK * 0.26, _wheel(a + 1.5) * 0.086)
		p.spark(d * 0.20, d + Vector3.FORWARD, 0.19, 0.026, LIME)
	p.finish()
	p = Pen.page(book, "thorn_lance/flight", "missile", 0.45, true)
	p.roll = 7.8
	Staff._keel(p, Vector3.ZERO, Vector3.BACK * 0.61, Vector3.BACK * 1.74, Vector3.RIGHT * 0.095, Vector3.UP * 0.12, BARK, LIME, 0.40)
	for i in 3:
		var a := i * TAU / 3.0
		var vine := Fletch._coil(0.10, 1.56, 0.018, 0.11, a, 0.46, 16)
		p.motion()
		p.tube(vine, 0.028, VINE, 0.55)
		for j in 3:
			var d := _wheel(a + 0.66 + j * 0.74)
			var at := vine[4 + j * 4]
			Staff._keel(p, at, at + d * 0.15 + Vector3.BACK * 0.21, at + d * 0.23 + Vector3.BACK * 0.26,
				Vector3.BACK * 0.074, d.cross(Vector3.BACK) * 0.045, VINE, LIME, 0.49)
		p.motion(Vector3.BACK * 0.54, _wheel(a) * 0.13, 0.09 * i, 1.0)
		_leaf(p, vine[15], vine[15] + Vector3.BACK * 0.35, _wheel(a) * 0.072)
	p.finish()
	p = Pen.page(book, "thorn_lance/pass", "contact", 0.23)
	for side: float in [-1.0, 1.0]:
		p.motion(Vector3(side * 0.29, 0.17, 0), Vector3.UP * 0.13)
		_leaf(p, Vector3.ZERO, Vector3(side * 0.16, 0.15, 0.08), Vector3.BACK * 0.061)
	p.finish()
	p = Pen.page(book, "thorn_lance/impact", "contact", 0.51)
	for i in 7:
		var a := i * 2.4
		var d := _floor(a)
		var side := _floor(a + PI / 2)
		p.motion(d * 0.25, Vector3.UP * 0.16, 0.019 * i, 1.0)
		var crook := d * 0.24 + Vector3.UP * (0.33 + 0.14 * sin(i))
		Staff._keel(p, d * 0.035, crook, crook + Vector3.UP * 0.22 - d * 0.13, d * 0.08, side * 0.06, BARK, LIME, 0.37)
		_leaf(p, crook * 0.45, crook + d * 0.23, side * 0.085)
	p.finish()

# Ribbed lime bladder; the narrow lip reads as a spot of yellow pollen
# among darker olive scales even at the far end of the shot.
static func _bladder(p, at: Vector3, radius: float) -> void:
	for i in 8:
		var d := _wheel(i * PI / 4)
		var e := _wheel((i + 1) * PI / 4)
		var root := at + Vector3.FORWARD * radius
		var heel := at + Vector3.BACK * radius
		var belly := at + d * radius
		p.face(root, belly, at + e * radius, LIME, 0.54)
		p.face(heel, belly, at + e * radius, Color("79b516") if i % 2 else VINE, 0.24)
		p.tube(PackedVector3Array([root, belly, heel]), radius * 0.062, POLLEN, 0.83)
		p.shard(belly, d, radius * 0.41, radius * 0.30, POLLEN, 0.63)

static func _spore(book: Dictionary) -> void:
	var p = Pen.page(book, "sporeburst/load", "staff", 0.51, true)
	_bladder(p, Vector3.ZERO, 0.135)
	for i in 5:
		var d := _floor(TAU * i / 5)
		p.motion(-d * 0.13 + Vector3.UP * 0.07, d * 0.11, i * 0.02, 1.0)
		_leaf(p, Vector3.DOWN * 0.29, d * 0.31 + Vector3.UP * 0.025, d.cross(Vector3.UP) * 0.105)
	for i in 7:
		var d := _wheel(i * 2.4)
		var offset := d * 0.32 + Vector3.DOWN * 0.16
		p.motion(-offset * 0.74, Vector3.UP * 0.22, 0.035 * i, 1.0)
		_bladder(p, offset, 0.045 + 0.012 * (i % 3))
	p.finish()
	p = Pen.page(book, "sporeburst/cast", "staff", 0.48)
	for i in 14:
		var d := _wheel(i * 2.4)
		p.motion(d * (0.24 + 0.065 * (i % 4)) + Vector3.DOWN * 0.26, Vector3.UP * 0.17, i * 0.011, 1.0)
		p.shard(d * 0.13, Vector3.UP, 0.15, 0.094, LIME, 0.55)
		p.puff(d * 0.11, 0.37, Color("95d515a3"))
	p.finish()
	p = Pen.page(book, "sporeburst/flight", "missile", 0.58, true)
	p.roll = -2.7
	_bladder(p, Vector3.BACK * 0.30, 0.30)
	for i in 8:
		var d := _wheel(i * 2.4)
		var at := d * 0.17 + Vector3.BACK * (0.46 + i * 0.079)
		p.motion(d * 0.25 + Vector3.BACK * 0.74, -d * 0.12, (i % 4) * 0.11, 1.0)
		_bladder(p, at, 0.052 + 0.01 * (i % 3))
		p.puff(at, 0.36, Color("9ac708ab"))
	p.finish()
	p = Pen.page(book, "sporeburst/pass", "contact", 0.31)
	for i in 3:
		p.motion(_floor(i * 2.4) * 0.17 + Vector3.UP * 0.25, Vector3.UP * 0.10, 0.03 * i, 1.0)
		_bladder(p, Vector3.UP * 0.06, 0.055)
	p.finish()
	p = Pen.page(book, "sporeburst/impact", "contact", 0.96)
	# First the sac bursts; then the little yellow spores crest above a
	# rolling, broken bank of poison, landing just inside the 3.6 m edge.
	for i in 15:
		var a := TAU * i / 15.0
		var d := _floor(a)
		var side := _floor(a + PI / 2)
		p.motion(d * 1.98, Vector3.UP * 0.56, 0, 0.70)
		_crescent(p, Vector3.UP * 0.17, Vector3.UP, d * 0.93, 0.39, 0.20, VINE, LIME)
		for j in 3:
			var reach := 1.31 + 0.81 * j + 0.27 * sin(i * 7.1)
			var at := d * 0.17 + Vector3.UP * 0.21
			p.motion(d * reach + side * (0.36 - 0.26 * j), Vector3.UP * (1.55 - 0.29 * j + 0.26 * cos(i)), 0.052 * j, 0.88 + 0.05 * j)
			p.shard(at, d, 0.27 - 0.04 * j, 0.17 - 0.02 * j, POLLEN if j else LIME, 0.71)
			if j != 1: p.puff(at - Vector3.UP * 0.08, 1.17 + 0.21 * sin(i), Color("9ac81cd6") if j else Color("477a17b8"))
	p.finish()

static func _frost(book: Dictionary) -> void:
	var p = Pen.page(book, "frost_shard/load", "staff", 0.32, true)
	# Opposed facets zip in from above and below, building out to the tip.
	for i in 5:
		var d := Vector3.UP if i % 2 else Vector3.DOWN
		var heel := d * 0.30 + Vector3.BACK * (0.25 - i * 0.12)
		p.motion(-d * 0.31, Vector3.RIGHT * sin(i) * 0.08, 0.046 * i, 1.0)
		_crystal(p, heel, heel + Vector3.FORWARD * 0.30 - d * 0.10, 0.070)
	p.finish()
	p = Pen.page(book, "frost_shard/cast", "staff", 0.26)
	for i in 2:
		var d := Vector3.RIGHT if i else Vector3.LEFT
		p.motion(d * 0.35 + Vector3.BACK * 0.18, Vector3.UP * 0.06)
		_crystal(p, d * 0.12 + Vector3.UP * 0.22, d * 0.07 + Vector3.DOWN * 0.24, 0.115)
		for j in 4:
			p.motion(d * (0.22 + 0.07 * j) + Vector3.FORWARD * 0.48, Vector3.UP * sin(j) * 0.14, 0.033 * j, 1.0)
			p.spark(d * 0.07 + Vector3.UP * (j - 1.5) * 0.078, Vector3.FORWARD, 0.29, 0.027, SNOW)
	p.finish()
	p = Pen.page(book, "frost_shard/flight", "missile", 0.37, true)
	p.roll = 4.4
	_crystal(p, Vector3.BACK * 1.21, Vector3.ZERO, 0.155)
	for i in 3:
		var d := _wheel(i * TAU / 3)
		p.motion()
		_crystal(p, d * 0.21 + Vector3.BACK * 1.34, d * 0.09 + Vector3.BACK * 0.57, 0.062)
		for j in 3:
			p.motion(Vector3.BACK * 0.81 + d * 0.14, -d * 0.055, 0.08 * j, 1.0)
			p.shard(d * 0.21 + Vector3.BACK * (1.15 + 0.23 * j), Vector3.FORWARD, 0.28, 0.08, SNOW, 0.67)
	p.finish()
	p = Pen.page(book, "frost_shard/pass", "contact", 0.22)
	for i in 4:
		var d := _floor(i * 1.57)
		p.motion(d * 0.20, Vector3.UP * 0.18)
		_crystal(p, Vector3.UP * 0.04, d * 0.17 + Vector3.UP * 0.11, 0.037)
	p.finish()
	p = Pen.page(book, "frost_shard/impact", "contact", 0.47)
	for i in 9:
		var d := _floor(2.4 * i)
		p.motion(d * 0.16, Vector3.UP * 0.05, i * 0.02, 1.0)
		_crystal(p, d * 0.055, d * 0.26 + Vector3.UP * (0.62 + 0.26 * sin(i)), 0.078)
		p.motion(d * 0.49 + Vector3.UP * 0.32, Vector3.UP * 0.15, 0.07, 0.91)
		p.puff(d * 0.08, 0.39, Color("73caffac"))
	p.finish()

# One branched snowflake arm. Split chevrons distinguish it from a sharp
# projectile at distance; the swept tips also read from a side camera.
static func _dendrite(p, at: Vector3, axis: Vector3, crosswise: Vector3, size: float) -> void:
	var d := axis * size
	var s := crosswise * size
	_crystal(p, at, at + d, size * 0.106)
	for h: float in [-1.0, 1.0]:
		for j in 2:
			var branch := at + d * (0.29 + j * 0.26)
			var tip := branch + d * 0.21 + s * h * (0.25 - j * 0.084)
			p.tube(PackedVector3Array([branch, tip]), size * 0.035, SNOW, 0.85)
			p.shard(tip, tip - branch, size * 0.19, size * 0.10, ICE, 0.91)

static func _star(book: Dictionary) -> void:
	var p = Pen.page(book, "winter_star/load", "staff", 0.56, true)
	for i in 6:
		var a := TAU * i / 6
		var d := _wheel(a)
		var side := _wheel(a + PI / 2)
		p.motion(-d * 0.25, side * 0.27, 0.04 * i, 1.0)
		_dendrite(p, d * 0.25, d + Vector3.BACK * 0.28, side, 0.27)
	p.finish()
	p = Pen.page(book, "winter_star/cast", "staff", 0.45)
	for i in 6:
		var d := _wheel(TAU * i / 6)
		p.motion(d * 0.31, Vector3.BACK * 0.23, i * 0.015, 0.93)
		_crescent(p, Vector3.ZERO, Vector3.BACK, d * 0.25, 0.99, 0.098, DEEP, ICE)
		p.spark(d * 0.24, d, 0.18, 0.055, SNOW)
		p.puff(d * 0.18, 0.40, Color("4bafffb6"))
	p.finish()
	p = Pen.page(book, "winter_star/flight", "missile", 0.66, true)
	p.roll = -6.4
	var hub := Vector3.BACK * 0.25
	_crystal(p, hub * 2.4, Vector3.ZERO, 0.148)
	for i in 6:
		var a := TAU * i / 6
		var d := _wheel(a)
		p.motion()
		_dendrite(p, hub, d + Vector3.BACK * (0.64 if i % 2 else 0.14), _wheel(a + PI / 2), 0.43)
		p.motion(Vector3.BACK * 0.87, d * 0.12, i * 0.041, 1.0)
		p.spark(hub + d * 0.35 + Vector3.BACK * 0.24, Vector3.BACK, 0.22, 0.052, ICE)
	p.finish()
	p = Pen.page(book, "winter_star/pass", "contact", 0.30)
	p.motion(Vector3.UP * 0.33, Vector3.RIGHT * 0.11)
	_dendrite(p, Vector3.UP * 0.06, Vector3.LEFT, Vector3.BACK, 0.24)
	p.finish()
	p = Pen.page(book, "winter_star/impact", "contact", 0.85)
	for i in 6:
		var a := TAU * i / 6
		var d := _floor(a)
		var side := _floor(a + PI / 2)
		p.motion(d * 1.60, Vector3.UP * 0.54, 0.0, 0.82)
		_dendrite(p, Vector3.UP * 0.16, d + Vector3.UP * 0.19, side, 1.34)
		for j in 4:
			var v := _floor(a + j * PI / 12)
			p.motion(v * 2.54, Vector3.UP * 0.29, 0.03 * j, 0.72)
			_crescent(p, Vector3.UP * 0.08 - v * 2.54, Vector3.UP, v.rotated(Vector3.UP, PI / 24) * 2.95, -PI / 12, 0.13, DEEP, SNOW)
			p.motion(v * 1.76 + Vector3.UP * 0.30, Vector3.UP * (0.77 + 0.44 * sin(i + j)), 0.072 * j, 1.0)
			p.shard(v * 0.20, v, 0.41, 0.17, ICE, 0.82)
			p.puff(v * 0.22, 0.78, Color("9bdeffab"))
	p.finish()

static func _sun(book: Dictionary) -> void:
	# A miniature eclipse. Three curls wind tight, then whip away from a
	# bright corona. Its moving body is a pinwheel, not another fireball.
	var p = Pen.page(book, "sun_cinder/load", "staff", 0.39, true)
	Staff._sun(p, Vector3.ZERO, 0.12, FIRE)
	for i in 3:
		var a := TAU * i / 3
		var d := _wheel(a)
		p.motion(-d * 0.23, _wheel(a + 1.5) * 0.19, i * 0.053, 1.0)
		_crescent(p, d * 0.23, Vector3.BACK, d * 0.16, 1.85, 0.12, FIRE, SUN)
	p.finish()
	p = Pen.page(book, "sun_cinder/cast", "staff", 0.40)
	for i in 9:
		var a := TAU * i / 9
		var d := _wheel(a)
		var side := _wheel(a + PI / 2)
		p.motion(side * 0.30 + d * 0.18, Vector3.FORWARD * 0.21, i * 0.013, 0.89)
		Staff._keel(p, d * 0.14, d * 0.25 + side * 0.11, side * 0.39, Vector3.BACK * 0.07, d * 0.078, FIRE, HOT, 0.93)
		p.motion(d * 0.42 + Vector3.UP * 0.26, side * 0.10, 0.08, 1.0)
		p.spark(d * 0.16, side, 0.21, 0.037, SUN)
		p.puff(d * 0.21, 0.31, Color("ce49099c"))
	p.finish()
	p = Pen.page(book, "sun_cinder/flight", "missile", 0.38, true)
	var hub := Vector3.BACK * 0.24
	Staff._sun(p, hub, 0.23, FIRE)
	for i in 8:
		var a := i * PI / 4
		var d := _wheel(a)
		p.motion()
		Staff._keel(p, Vector3.BACK * 0.04, hub + d * 0.23, hub + Vector3.BACK * 0.21,
			_wheel(a + PI / 2) * 0.092, d * 0.048, COAL, FIRE, 0.36)
		p.motion(Vector3.BACK * 0.52 + d * 0.07, d * 0.06, 0.09 * (i % 3), 1.0)
		p.spark(hub + d * 0.19, Vector3.BACK, 0.19, 0.039, FIRE)
	p.finish()
	p = Pen.page(book, "sun_cinder/flight@corona", "missile", 0.38, true)
	p.roll = 9.7
	for i in 5:
		var a := TAU * i / 5
		var d := _wheel(a)
		var side := _wheel(a + PI / 2)
		p.motion()
		var tail := Fletch._coil(0.16, 1.15, 0.16, 0.39, a, -0.46, 13)
		p.tube(tail, 0.034, FIRE, 0.90)
		p.stroke(tail, 0.17, SUN, side, 0.84)
		Staff._keel(p, hub, hub + d * 0.33, hub + d * 0.34 - side * 0.29, side * 0.13, Vector3.BACK * 0.09, FIRE, SUN, 0.90)
		p.motion(Vector3.BACK * 0.65 + side * 0.17, d * 0.07, i * 0.042, 1.0)
		p.spark(tail[12], Vector3.BACK, 0.25, 0.057, HOT)
	p.finish()
	p = Pen.page(book, "sun_cinder/pass", "contact", 0.21)
	for i in 5:
		var d := _floor(i * 2.4)
		p.motion(d * 0.19, Vector3.UP * 0.22)
		p.spark(Vector3.UP * 0.12, d + Vector3.UP, 0.15, 0.055, SUN)
		_crescent(p, Vector3.UP * 0.07, Vector3.UP, d * 0.18, -0.92, 0.088, FIRE, SUN)
	p.finish()
	p = Pen.page(book, "sun_cinder/impact", "contact", 0.76)
	Staff._sun(p, Vector3.UP * 0.32, 0.29, FIRE)
	for i in 13:
		var a := TAU * i / 13
		var d := _floor(a)
		var side := _floor(a + PI / 2)
		p.motion(d * 1.41, Vector3.UP * 0.24 + side * 0.29, 0, 0.69)
		_crescent(p, Vector3.UP * 0.10, Vector3.UP, d * 0.62, -0.49, 0.32, FIRE, HOT)
		p.motion(d * 1.09 + side * 0.28, Vector3.UP * (0.48 + 0.26 * sin(i)), 0.03 + (i % 3) * 0.05, 0.91)
		Staff._keel(p, d * 0.12, d * 0.38 + Vector3.UP * 0.38, d * 0.69 + Vector3.UP * 0.81 - side * 0.34,
			side * 0.21, d * 0.11, FIRE, SUN, 0.93)
		p.puff(d * 0.34 + Vector3.UP * 0.18, 0.68, Color("f4601398"))
		p.motion(d * 1.82, Vector3.UP * (1.07 + 0.29 * cos(i)), i * 0.011, 1.0)
		p.spark(d * 0.11, d, 0.24, 0.05, HOT)
	p.finish()

static func _needle(book: Dictionary) -> void:
	var p = Pen.page(book, "blood_needle/load", "staff", 0.26, true)
	for i in 8:
		var d := _wheel(i * 2.4)
		var at := Vector3.BACK * (0.25 - 0.072 * i)
		p.motion(-d * 0.22, Vector3.UP * 0.08, i * 0.018, 1.0)
		p.shard(at + d * 0.22, d, 0.24, 0.102, RED, 0.58)
		p.spark(at + d * 0.21, -d, 0.13, 0.022, STEEL)
	p.motion(Vector3.FORWARD * 0.15, Vector3.ZERO, 0.23, 1.0)
	p.shard(Vector3.ZERO, Vector3.FORWARD, 0.84, 0.067, RED, 1.02)
	p.finish()
	p = Pen.page(book, "blood_needle/cast", "staff", 0.28)
	for h: float in [-1.0, 1.0]:
		p.motion(Vector3(0.35 * h, 0, -0.28), Vector3.UP * 0.15 * h)
		p.stroke(PackedVector3Array([Vector3(-0.08 * h, -0.31, 0), Vector3.ZERO, Vector3(0.09 * h, 0.40, -0.10)]), 0.113, RED, Vector3.BACK, 0.54)
		p.tube(Fletch._coil(-0.12, 0.19, 0.055, 0.14, h * PI / 2, 0.43, 9), 0.021, WINE, 0.51)
	p.finish()
	p = Pen.page(book, "blood_needle/flight", "missile", 0.36, true)
	# Polished eye, bare steel point, a long double thread with two loosened ends.
	Staff._keel(p, Vector3.ZERO, Vector3.BACK * 0.78, Vector3.BACK * 1.49, Vector3.RIGHT * 0.057, Vector3.UP * 0.060, RED, STEEL, 0.59)
	p.hoop(Vector3.BACK * 1.34, Vector3.RIGHT, 0.104, 0.044, STEEL)
	for h: float in [-1.0, 1.0]:
		p.motion()
		var thread := Fletch._coil(0.63, 2.24, 0.06, 0.19, h * PI / 2, 1.0, 19)
		p.tube(thread, 0.032, RED, 0.87)
		p.motion(Vector3.BACK * 0.63, Vector3.UP * 0.30 * h)
		p.stroke(thread.slice(9), 0.083, RED, Vector3.UP, 0.23)
		p.shard(thread[18], Vector3.BACK, 0.26, 0.095, WINE, 0.36)
	p.finish()
	p = Pen.page(book, "blood_needle/pass", "contact", 0.18)
	p.motion(Vector3.UP * 0.17, Vector3.RIGHT * 0.12)
	p.shard(Vector3.UP * 0.05, Vector3(1, 0.2, 1), 0.61, 0.069, RED, 0.86)
	p.hoop(Vector3.UP * 0.07, Vector3.UP, 0.116, 0.018, RED)
	p.finish()
	p = Pen.page(book, "blood_needle/impact", "contact", 0.47)
	for i in 11:
		var d := _floor(i * 2.4)
		var length := 0.29 + 0.17 * sin(i)
		p.motion(d * length, Vector3.UP * (0.33 + 0.15 * cos(i)), 0.01 * i, 1.0)
		p.shard(Vector3.UP * 0.14 + d * 0.11, d + Vector3.UP * 0.26, length, 0.084, RED if i % 3 else WINE, 0.36)
		p.spark(Vector3.UP * 0.11, d, length * 0.56, 0.024, STEEL)
	p.finish()

static func _rime(book: Dictionary) -> void:
	# A single string receipt, with a three-tined ice comb shearing clear.
	var p = Pen.page(book, "rime_fan/volley", "nock", 0.30)
	for i in range(-1, 2):
		var d := Vector3(i * 0.31, 0, -1)
		p.motion(d * 0.35, Vector3.UP * 0.11, absf(i) * 0.04, 1.0)
		_crystal(p, Vector3.RIGHT * 0.062 * i, d * 0.36, 0.063)
		for h: float in [-1.0, 1.0]:
			p.motion(Vector3(0.19 * i, 0.20 * h, 0.14), Vector3.UP * 0.056, 0, 0.94)
			p.spark(d * 0.16, Vector3(i, h, 0), 0.21, 0.042, ICE)
			p.puff(d * 0.13, 0.28, Color("739dfca2"))
	p.finish()
	p = Pen.page(book, "rime_fan/flight", "missile", 0.42, true)
	p.roll = 5.4
	_crystal(p, Vector3.BACK * 0.44, Vector3.ZERO, 0.084)
	for i in 3:
		var d := _wheel(i * TAU / 3)
		p.motion()
		_dendrite(p, Vector3.BACK * 0.27, d * 0.52 + Vector3.BACK, d.cross(Vector3.BACK), 0.35)
		p.motion(Vector3.BACK * 0.45 + d * 0.11, -d * 0.06, i * 0.07, 1.0)
		p.shard(Vector3.BACK * 0.65 + d * 0.10, Vector3.BACK, 0.32, 0.047, SNOW, 0.71)
	p.finish()
	# The centreline has no side vanes. Extra shafts fall back to the
	# unnumbered page rather than simulating another three-arrow fan.
	p = Pen.page(book, "rime_fan/flight:1", "missile", 0.40, true)
	_crystal(p, Vector3.BACK * 0.83, Vector3.ZERO, 0.068)
	p.tube(PackedVector3Array([Vector3.BACK * 0.25, Vector3.BACK * 1.43]), 0.024, ICE, 0.98)
	for i in 5:
		var d := _wheel(i * 2.4)
		p.motion(d * 0.10 + Vector3.BACK * 0.38, -d * 0.05, i * 0.044, 1.0)
		p.shard(Vector3.BACK * (0.44 + 0.18 * i), Vector3.BACK, 0.16, 0.047, SNOW, 0.85)
	p.finish()
	p = Pen.page(book, "rime_fan/impact", "contact", 0.33)
	for i in 5:
		var d := _floor(i * 2.4)
		p.motion(d * 0.20, Vector3.UP * 0.17, 0.018 * i, 1.0)
		_crystal(p, Vector3.UP * 0.042, d * 0.27 + Vector3.UP * 0.23, 0.061)
		p.puff(d * 0.10, 0.26, Color("aadaff8c"))
	p.finish()

static func _briar(book: Dictionary) -> void:
	var p = Pen.page(book, "briar_volley/volley", "nock", 0.37)
	for h: float in [-1.0, 1.0]:
		var sprig := PackedVector3Array()
		p.motion(Vector3(0.18 * h, 0, -0.23), Vector3.UP * 0.085)
		for i in 7:
			var at := Vector3(h * (0.036 + sin(i * 0.47) * 0.13), 0.069 * i - 0.20, -0.031 * i)
			sprig.append(at)
			if i % 2: _leaf(p, at, at + Vector3(0.21 * h, 0.16, 0.05), Vector3.UP * 0.062)
		p.tube(sprig, 0.025, VINE, 0.52)
	p.finish()
	p = Pen.page(book, "briar_volley/flight", "missile", 0.48, true)
	p.roll = -5.6
	for i in 2:
		var a := i * PI
		p.motion()
		var shoot := Fletch._coil(0.04, 1.27, 0.014, 0.14, a, 0.76, 15)
		p.tube(shoot, 0.023, VINE, 0.53)
		for j in [3, 7, 11]:
			var d := _wheel(a + j * 0.32)
			_leaf(p, shoot[j], shoot[j] + d * 0.14 + Vector3.BACK * 0.25, d.cross(Vector3.BACK) * 0.061)
		p.motion(Vector3.BACK * 0.51, _wheel(a) * 0.15)
		p.spark(shoot[12], Vector3.BACK, 0.26, 0.052, POLLEN)
	p.finish()
	p = Pen.page(book, "briar_volley/impact", "contact", 0.40)
	for i in 6:
		var d := _floor(i * 2.4)
		p.motion(d * 0.24, Vector3.UP * 0.24, i * 0.026, 1.0)
		_leaf(p, Vector3.UP * 0.05, d * 0.26 + Vector3.UP * 0.19, d.cross(Vector3.UP) * 0.081)
		p.shard(d * 0.15, d, 0.125, 0.067, LIME, 0.79)
	p.finish()

static func _sear(book: Dictionary) -> void:
	var p = Pen.page(book, "searing_arc/load", "tip", 0.38, true)
	for i in 8:
		var d := _wheel(i * 2.4)
		p.motion(-d * 0.12 + Vector3.FORWARD * 0.28, Vector3.UP * 0.09, 0.02 * i, 1.0)
		p.shard(d * 0.16 + Vector3.BACK * i * 0.078, Vector3.FORWARD, 0.23, 0.069, FIRE if i % 2 else SUN, 0.79)
	p.finish()
	# One unbroken bright edge, then a moving front of hooked tongues.
	p = Pen.page(book, "searing_arc/arc", "body", 0.42)
	var center := Vector3.UP * 1.05
	var tilt := Basis(Vector3.FORWARD, 0.15)
	var sweep := deg_to_rad(160.0)
	var axis := tilt * Vector3.UP
	p.motion(Vector3.UP * 0.08, Vector3.ZERO, 0.0, 0.49)
	_crescent(p, center, axis, tilt * _floor(-sweep * 0.5) * 1.72, -sweep, 0.33, FIRE, HOT)
	for i in 19:
		var a := sweep * (i / 18.0 - 0.5)
		var d := tilt * _floor(a)
		var side := tilt * _floor(a + PI / 2)
		var edge := center + d * 1.64
		p.motion(d * 0.26 + side * 0.19, Vector3.UP * 0.18, i * 0.017, 0.61 + i * 0.021)
		Staff._keel(p, edge - side * 0.25, edge + axis * 0.15, edge + axis * (0.41 + 0.12 * cos(i * 2.4)) - side * 0.27,
			side * 0.22, d * 0.086, FIRE if i % 3 else COAL, SUN, 0.73)
		p.spark(edge, side + axis * 0.46, 0.32, 0.045, HOT)
	p.finish()
	p = Pen.page(book, "searing_arc/impact", "contact", 0.34)
	for i in 9:
		var d := Vector3(1.0, 0.7 + 0.4 * sin(i), 0.14 * i - 0.56)
		p.motion(d * (0.31 + 0.12 * sin(i)), Vector3.UP * 0.19, i * 0.014, 1.0)
		p.spark(Vector3.RIGHT * (i - 4) * 0.043, d, 0.24, 0.045, FIRE if i % 2 else SUN)
	p.finish()

static func _glacier(book: Dictionary) -> void:
	var p = Pen.page(book, "glacier_crash/load", "blade", 0.61, true)
	for i in 7:
		var d := _wheel(i * 2.4)
		p.motion(-d * 0.15, Vector3.FORWARD * 0.22, i * 0.052, 1.0)
		_crystal(p, d * 0.25 + Vector3.BACK * 0.09, d * 0.18 + Vector3.FORWARD * (0.68 + 0.17 * sin(i)), 0.092)
	p.finish()
	p = Pen.page(book, "glacier_crash/ring", "edge", 0.34)
	for i in 7:
		var d := _floor(i * 2.4)
		p.motion(Vector3.DOWN * 0.61 + d * 0.23, d * 0.09, i * 0.018, 1.0)
		_crystal(p, d * 0.18 + Vector3.UP * 0.30, d * 0.24 + Vector3.DOWN * 0.25, 0.092)
	p.finish()
	# Concentric fractures over real support, then offset teeth rising along
	# the outer fissure. The ring page is not replayed for each victim.
	p = Pen.page(book, "glacier_crash/ring@terrain", "support", 0.89)
	for i in 17:
		var a := TAU * i / 17
		var d := _floor(a)
		var side := _floor(a + PI / 2)
		var seam := PackedVector3Array([d * 0.23, d * 0.91 + side * 0.27, d * 1.46 - side * 0.16, d * 2.59])
		p.motion(Vector3.UP * 0.03, Vector3.ZERO, i % 3 * 0.024, 0.61)
		p.stroke(seam, 0.16, DEEP, Vector3.UP, 0.68)
		p.tube(seam, 0.029, ICE, 0.86)
		p.motion(d * 1.93, Vector3.UP * 0.21, 0, 0.61)
		_crescent(p, Vector3.UP * 0.07 - d * 1.93, Vector3.UP, _floor(a - 0.185) * 2.61, -0.37, 0.25, DEEP, SNOW)
		var heel := d * (1.57 + 0.28 * sin(i * 2.4))
		p.motion(d * 0.34, Vector3.UP * 0.15, 0.14 + i % 4 * 0.041, 1.0)
		_crystal(p, heel, heel + d * 0.37 + Vector3.UP * (0.85 + 0.39 * cos(i)), 0.20)
		p.motion(d * 0.55, Vector3.UP * 0.48, 0.18, 0.86)
		p.shard(heel, d + Vector3.UP, 0.33, 0.155, ICE, 0.59)
		p.puff(heel + Vector3.UP * 0.07, 0.93, Color("95d4ffbc"))
	p.finish()
	p = Pen.page(book, "glacier_crash/impact", "contact", 0.31)
	for i in 6:
		var d := _floor(i * 2.4)
		p.motion(d * 0.26, Vector3.UP * 0.25, 0.02 * i, 1.0)
		p.shard(Vector3.UP * 0.12, d + Vector3.UP, 0.27, 0.13, SNOW if i % 2 else ICE, 0.48)
	p.finish()

static func _viper(book: Dictionary) -> void:
	var p = Pen.page(book, "viper_fangs/load", "tip", 0.21, true)
	for h: float in [-1.0, 1.0]:
		p.motion(Vector3(-h * 0.11, 0, -0.10), Vector3.UP * 0.037)
		p.tube(Fletch._coil(-0.08, 0.34, 0.061, 0.14, h * PI / 2, 0.8, 14), 0.023, LIME, 0.56)
	p.finish()
	# High right puncture, low return. The first wound does not anticipate
	# or depend on the second one: both require their own paid receipt.
	for i in 2:
		var h := 1.0 if i == 0 else -1.0
		p = Pen.page(book, "viper_fangs/arc:%d" % i, "edge", 0.15)
		var at := Vector3(0.03 * h, 0.055 * h, 0)
		var tip := at + Vector3(-0.11 * h, -0.08 * h, -0.63)
		p.motion(Vector3(-0.08 * h, 0, -0.31), Vector3.UP * h * 0.08)
		Staff._keel(p, at, at + Vector3(0.05 * h, 0.12 * h, -0.24), tip, Vector3.UP * 0.074, Vector3.RIGHT * 0.06, VINE, POLLEN, 0.75)
		p.tube(PackedVector3Array([at, at + Vector3.UP * 0.11 * h + Vector3.FORWARD * 0.23, tip]), 0.019, LIME, 1.0)
		p.motion(Vector3(0.11 * h, -0.22, -0.33), Vector3.UP * 0.056, 0.21, 1.0)
		p.shard(tip, Vector3.DOWN, 0.105, 0.075, POLLEN, 0.68)
		for j in 5:
			var d := _wheel(j * 2.4) * h
			p.motion(d * 0.16 + Vector3.FORWARD * 0.34, Vector3.DOWN * 0.06, j * 0.043, 1.0)
			p.shard(at + d * 0.08, Vector3.FORWARD, 0.21, 0.055, LIME if j % 2 else VINE, 0.65)
		p.finish()
	p = Pen.page(book, "viper_fangs/impact", "contact", 0.29)
	for i in 7:
		var d := _floor(i * 2.4)
		p.motion(d * (0.14 + 0.09 * sin(i)), Vector3.UP * 0.26, i * 0.014, 1.0)
		p.shard(Vector3.UP * 0.079, d + Vector3.UP, 0.14, 0.08, LIME if i % 2 else VINE, 0.62)
	p.finish()

static func _guard(book: Dictionary) -> void:
	var p = Pen.page(book, "cinder_guard/load", "shield", 0.44, true)
	for i in 8:
		var d := _wheel(i * PI / 4)
		p.motion(-d * 0.26, Vector3.FORWARD * 0.08, i * 0.019, 1.0)
		_crescent(p, Vector3.FORWARD * 0.04, Vector3.BACK, d * 0.45, 0.67, 0.091, COAL, SUN)
		p.spark(d * 0.44, -d, 0.17, 0.041, FIRE)
	p.finish()
	p = Pen.page(book, "cinder_guard/ring", "shield", 0.41)
	# A punched boss opens like a furnace door. Cast the plates away from
	# the actual face; hot filings fly forward rather than through the rig.
	for i in 8:
		var d := _wheel(i * PI / 4)
		p.motion(d * 0.43 + Vector3.FORWARD * 0.47, d.cross(Vector3.BACK) * 0.16, 0, 0.83)
		Staff._keel(p, Vector3.FORWARD * 0.11, d * 0.22, d * 0.37 + Vector3.FORWARD * 0.13,
			d.cross(Vector3.BACK) * 0.10, Vector3.FORWARD * 0.07, COAL, SUN, 0.65)
		p.motion(Vector3.FORWARD * 0.79 + d * 0.28, Vector3.UP * 0.15, 0.09, 1.0)
		p.spark(d * 0.26, Vector3.FORWARD, 0.32, 0.042, HOT)
	p.finish()
	p = Pen.page(book, "cinder_guard/ring@terrain", "support", 0.64)
	for i in 16:
		var a := TAU * i / 16
		var d := _floor(a)
		var side := _floor(a + PI / 2)
		p.motion(d * 1.73, Vector3.UP * 0.16, 0, 0.82)
		_crescent(p, Vector3.UP * 0.09 - d * 1.73, Vector3.UP, _floor(a - PI / 16) * 2.24, -PI / 8, 0.28, FIRE, SUN)
		p.motion(d * 1.39 + side * 0.12, Vector3.UP * 0.34, 0.04 * (i % 3), 1.0)
		var root := d * 0.55
		var wick := root + Vector3.UP * (0.53 + 0.21 * cos(i)) + side * 0.26
		Staff._keel(p, root, root + Vector3.UP * 0.23, wick, side * 0.16, d * 0.081, FIRE, SUN, 0.83)
		p.puff(root + Vector3.UP * 0.26, 0.42, Color("dd570dae"))
	p.finish()
	p = Pen.page(book, "cinder_guard/impact", "contact", 0.38)
	for i in 8:
		var d := _floor(i * 2.4)
		p.motion(d * 0.35, Vector3.UP * 0.22, i * 0.012, 1.0)
		p.shard(Vector3.UP * 0.095, d, 0.21, 0.13, COAL, 0.42)
		p.spark(Vector3.UP * 0.14, d, 0.21, 0.058, SUN)
	p.finish()
