extends RefCounted
## Offline Pen plates. Nock looks down -Z; a missile plate starts at the flying
## point and its wake runs back along +Z. None of these plates selects a target.
const Pen = preload("res://tools/action_direction/ink_pen.gd")

const PEARL := Color("f5fbf2")
const SILVER := Color("9fb6c8")
const GOLD := Color("ffc15d")
const HONEY := Color("ad681e")
const IRON := Color("413c48")
const OXIDE := Color("a73728")
const COAL := Color("342b31")
const FIRE := Color("ff852c")
const JADE := Color("9fe6bd")
const REED := Color("44847b")
const POOL := Color("2cdde6")
const LOAM := Color("8c684d")

static func bake(book: Dictionary) -> void:
	_snap(book)
	_pierce(book)
	_skewer(book)
	_twin(book)
	_fan(book)
	_barrage(book)
	_ash(book)
	_heron(book)
	_belfry(book)

# A conical helix, not a flat circle. Used for both wound metal and moving air.
static func _coil(z0: float, z1: float, r0: float, r1: float, angle: float, turns: float, steps: int) -> PackedVector3Array:
	var pts := PackedVector3Array()
	for i in range(steps + 1):
		var t := float(i) / steps
		var r := lerpf(r0, r1, t)
		var a := angle + turns * TAU * t
		pts.append(Vector3(cos(a) * r, sin(a) * r, lerpf(z0, z1, t)))
	return pts

# Swept, folded lozenge. Two unequal vanes meet at a proud ridge, with a
# narrow keel underneath; keeps its silhouette edge-on to the shoulder camera.
static func _foil(p, root: Vector3, tip: Vector3, sail: Vector3, dark: Color, light: Color) -> void:
	var axis := tip - root
	var wing := sail - axis * sail.dot(axis) / axis.length_squared()
	var shoulder := root + axis * 0.36
	var near_side := shoulder + wing
	var far_side := shoulder + axis * 0.16 - wing * 0.64
	var lift := axis.cross(wing).normalized() * wing.length() * 0.38
	var ridge := shoulder + lift
	var keel := shoulder - lift * 0.75
	p.face(root, near_side, ridge, dark, 0.16)
	p.face(near_side, tip, ridge, light, 0.42)
	p.face(tip, far_side, ridge, dark, 0.24)
	p.face(far_side, root, ridge, light, 0.31)
	p.face(near_side, root, keel, dark, 0.1)
	p.face(tip, near_side, keel, dark, 0.14)
	p.face(far_side, tip, keel, light, 0.22)
	p.face(root, far_side, keel, dark, 0.1)

static func _snap(book: Dictionary) -> void:
	var p = Pen.page(book, "snap_shot/shot", "nock", 0.19)
	# One short travelling kink in the string, its venom return slightly
	# behind the dark, thicker compression. The socket is not a hit.
	for sign_y in [-1.0, 1.0]:
		var s := float(sign_y)
		var line := PackedVector3Array([Vector3.ZERO, Vector3(0.035, s * 0.08, -0.12), Vector3(-0.018, s * 0.21, 0.03), Vector3(0.0, s * 0.44, -0.07)])
		p.motion(Vector3(0, s * 0.045, -0.10), Vector3(0.018, 0, 0), 0, 0.75)
		p.tube(line, 0.022, Color("51d72e"), 0.28)
		p.stroke(line, 0.014, Color("b2ff60"), Vector3.RIGHT, 0.8)
	p.motion(Vector3(0.13, 0.03, -0.12), Vector3(0, 0.07, 0), 0.03, 1)
	p.spark(Vector3(0.012, -0.012, -0.18), Vector3(0.75, 0.65, -0.4), 0.13, 0.024, PEARL)
	p.finish()
	p = Pen.page(book, "snap_shot/flight", "missile", 0.82, true)
	p.shard(Vector3(0, 0, 0.68), Vector3.BACK, 1.38, 0.041, Color("baff51"), 0.88)
	p.motion(Vector3(0, 0.018, 0.22))
	p.tube(_coil(0.39, 1.63, 0.022, 0.118, 0.48, 1.24, 19), 0.014, Color("26bc44"), 0.34)
	p.stroke(_coil(0.85, 1.41, 0.052, 0.097, 3.32, 0.57, 9), 0.021, Color("82ff42"), Vector3.UP, 0.48)
	p.finish()

static func _pierce(book: Dictionary) -> void:
	# Only the little peel of air displaced by the string remains at the
	# rest. The charged winding belongs to the shaft, even on the first tick.
	var p = Pen.page(book, "piercing_shot/shot", "nock", 0.13)
	for sign_y in [-1.0, 1.0]:
		var s := float(sign_y)
		p.motion(Vector3(s * 0.13, s * 0.055, 0.18), Vector3(0, s * 0.035, 0))
		_foil(p, Vector3(s * 0.06, 0, 0), Vector3(s * 0.135, s * 0.24, 0.07), Vector3(0.056, 0, 0.02), HONEY, PEARL)
	p.finish()
	p = Pen.page(book, "piercing_shot/shot@backwash", "chest", 0.67)
	for i in range(3):
		var s := 1.0 if i == 1 else -1.0
		var delay := 0.046 * i
		var base_height := 0.11 - 0.11 * i
		var base_x := 0.47 + 0.11 * i
		p.motion(Vector3(s * 0.21, -0.09, 0.67), Vector3(s * 0.12, 0.14, 0), delay, 0.48 + delay)
		# A rolled sail of displaced air. Both edges curl around the spine
		# on their way aft, entirely outboard of the collar, never across it.
		var lip := PackedVector3Array()
		var fold := PackedVector3Array()
		var edge := PackedVector3Array()
		for j in range(13):
			var t := j / 12.0
			var bow := sin(PI * t)
			var a := 4.65 * t + i * 0.57
			var center := Vector3(s * (base_x + 0.31 * bow + 0.13 * t), base_height + bow * 0.22 - 0.21 * t * t, -0.14 + 1.39 * t)
			var vane := Vector3(s * cos(a), sin(a), -0.075) * (0.015 + 0.128 * bow)
			var ridge := Vector3(-s * sin(a), cos(a), 0) * (0.018 + 0.072 * bow)
			lip.append(center + vane)
			fold.append(center + ridge)
			edge.append(center - vane * 0.73)
			if j > 0:
				p.face(lip[j-1], lip[j], fold[j], Color("cbd6cec5"), 0.18)
				p.face(lip[j-1], fold[j], fold[j-1], Color("cbd6cec5"), 0.18)
				p.face(fold[j-1], fold[j], edge[j], Color("808b929e"), 0.11)
				p.face(fold[j-1], edge[j], edge[j-1], Color("808b929e"), 0.11)
		p.stroke(lip, 0.049, Color("e4ded0d6"), Vector3.UP, 0.4)
		# Free embers are born behind the shoulders as the gust unrolls.
		# They outlast the shaft, but can never detach from it in flight
		# because they are independent, world-fixed release geometry.
		for j in range(2):
			var at := Vector3(s * (0.68 + j * 0.21), base_height + j * 0.17, 0.76 + 0.27 * j + 0.16 * i)
			p.motion(Vector3(s * (0.16 + 0.17 * j), -0.21 - 0.12 * j, 0.47 + 0.09 * i), Vector3(0, 0.14 + 0.10 * j, 0), delay + 0.15 + 0.13 * j, 0.88 + 0.12 * j)
			p.shard(at, Vector3(s * 0.57, 0.39 - j, 1), 0.151 - 0.03 * j, 0.076, GOLD, 0.93)
	p.finish()
	p = Pen.page(book, "piercing_shot/flight", "missile", 0.92, true)
	p.shard(Vector3(0, 0, 1.64), Vector3.BACK, 3.31, 0.117, GOLD, 0.68)
	p.tube(PackedVector3Array([Vector3(0, 0.047, -0.03), Vector3(0, 0.047, 2.32), Vector3(0, 0, 3.42)]), 0.03, PEARL, 1.0)
	# Zero drift relative to the displayed tip: three tight windings fit
	# between point and fletch, in front of the much wider pressure skirts.
	p.tube(_coil(0.047, 0.88, 0.069, 0.139, PI, 3.0, 45), 0.032, HONEY, 0.43)
	p.tube(_coil(0.047, 0.88, 0.087, 0.157, PI, 3.0, 45), 0.021, GOLD, 0.83)
	for i in range(3):
		var z := 0.91 + 0.79 * i
		var r := 0.28 + 0.148 * i
		var depth := 0.40 + 0.08 * i
		var neck := Vector3.BACK * z
		var mouth := neck + Vector3.BACK * depth
		# Continuous flared skin rather than radial spokes: pressure flows
		# out from the rail, breaks over the rim, and turns a darker lip.
		for j in range(18):
			var a := TAU * j / 18.0
			var b := TAU * (j + 1) / 18.0
			var u := Vector3(cos(a), sin(a), 0)
			var v := Vector3(cos(b), sin(b), 0)
			var small := 0.067 + 0.021 * i
			p.face(neck + u * small, neck + v * small, mouth + v * r, Color("d9bc828c"), 0.34)
			p.face(neck + u * small, mouth + v * r, mouth + u * r, Color("d9bc828c"), 0.34)
			var cuff := mouth + Vector3.BACK * (0.07 + 0.02 * i)
			p.face(mouth + u * r, mouth + v * r, cuff + v * (r * 0.88), HONEY, 0.27)
			p.face(mouth + u * r, cuff + v * (r * 0.88), cuff + u * (r * 0.88), HONEY, 0.27)
		p.hoop(mouth, Vector3.FORWARD, r, 0.056, PEARL)
	p.finish()

static func _skewer(book: Dictionary) -> void:
	var p = Pen.page(book, "skewer/shot", "nock", 0.34)
	# Three torn strips peel out radially as the javelin is punched free.
	for i in range(3):
		var a := i * TAU / 3.0 + 0.28
		var radial := Vector3(cos(a), sin(a), 0)
		var tangent := Vector3(-sin(a), cos(a), 0)
		p.motion(radial * 0.22 + Vector3.FORWARD * 0.46, tangent * 0.09, i * 0.028, 0.94)
		var tear := PackedVector3Array([radial * 0.055, radial * 0.15 + Vector3.FORWARD * 0.29, radial * 0.21 + tangent * 0.16 + Vector3.FORWARD * 0.56, radial * 0.31 + tangent * 0.08 + Vector3.FORWARD * 0.68])
		p.stroke(tear, 0.106, OXIDE, tangent, 0.38)
		p.tube(tear, 0.017, FIRE, 0.52)
	p.finish()
	p = Pen.page(book, "skewer/shot@drive", "support", 0.38)
	# The solved support is the lead (left) sole. Throw a low wedge of
	# broken turf forward from its toe before falling back into dry powder.
	for i in range(9):
		var t := float(i) / 8.0
		var at := Vector3(0.11 * sin(4.1 * i), 0.046, -0.04 - 0.19 * t)
		p.motion(Vector3(at.x * 2.1, 0.0, -0.49 - 0.62 * t), Vector3(0, 0.17 + 0.12 * t, 0), 0.045 * t, 0.76 + 0.2 * t)
		p.shard(at, Vector3(at.x, 0.21, -0.8), 0.14 + t * 0.15, 0.086, Color("a88a64"), 0.08)
		if i % 2 == 0:
			p.puff(at + Vector3.UP * 0.086, 0.46 + t * 0.31, Color("c8a47bde"))
	p.finish()
	p = Pen.page(book, "skewer/flight", "missile", 0.84, true)
	# Barbs are hooked facets set into the flight of the screw, not sparks
	# sprinkled around a cylindrical glow. Root and point share the same lead.
	p.tube(_coil(0.08, 1.74, 0.07, 0.205, 0.18, 1.63, 29), 0.053, OXIDE, 0.42)
	p.tube(_coil(0.08, 1.74, 0.098, 0.23, 0.18, 1.63, 29), 0.021, FIRE, 0.69)
	for i in range(6):
		var t := float(i) / 6.0
		var a := 0.18 + TAU * 1.63 * t
		var radial := Vector3(cos(a), sin(a), 0)
		var root := radial * (0.07 + 0.135 * t) + Vector3.BACK * (0.08 + t * 1.66)
		_foil(p, root, root + radial * 0.235 + Vector3.BACK * 0.29, Vector3(-sin(a), cos(a), 0) * 0.12, IRON, Color("db8b66"))
	p.motion(Vector3(0.04, 0, 0.33))
	p.stroke(_coil(1.70, 2.54, 0.206, 0.33, 0.18 + TAU * 1.63, 0.48, 12), 0.10, OXIDE, Vector3.UP, 0.28)
	p.finish()

static func _twin(book: Dictionary) -> void:
	var p = Pen.page(book, "twin_nock/volley", "nock", 0.29)
	# A single two-ply cord unzips into two eyes at the same instant.
	for side in [-1.0, 1.0]:
		var s := float(side)
		var line := PackedVector3Array()
		for i in range(19):
			var t := i / 18.0
			line.append(Vector3(s * (0.066 * cos(TAU * t) + 0.166 * t * t), s * 0.075 * sin(TAU * t), -0.04 - 0.88 * t))
		var pigment := POOL if s < 0 else SILVER
		p.motion(Vector3(s * 0.058, 0, -0.27), Vector3(0, s * 0.034, 0), 0, 0.88)
		p.tube(line, 0.035, pigment, 0.51)
		p.stroke(line, 0.02, PEARL, Vector3.UP, 0.7)
		p.motion(Vector3(s * 0.08, s * 0.02, -0.47), Vector3.ZERO, 0.05, 1)
		p.hoop(line[18], Vector3(s * 0.11, 0.04, -1).normalized(), 0.13, 0.025, pigment)
	p.finish()
	p = Pen.page(book, "twin_nock/flight", "missile", 0.95, true)
	# One candy-twisted strand per actual shaft. The real pair supplies the
	# separation; no decorative third centreline in the gap between shafts.
	p.tube(_coil(0.09, 2.02, 0.044, 0.117, 0, 1.38, 26), 0.033, POOL, 0.61)
	p.tube(_coil(0.09, 2.02, 0.044, 0.117, PI, 1.38, 26), 0.024, PEARL, 0.72)
	p.finish()

static func _fan(book: Dictionary) -> void:
	var p = Pen.page(book, "triple_volley/volley", "left_hand", 0.15, true)
	# One wide solid crescent, curved in depth as well as height. Its three
	# gilded quills take the light on different faces when the chest opens.
	var outer := PackedVector3Array()
	var belly := PackedVector3Array()
	var ridge := PackedVector3Array()
	for i in range(19):
		var t := (i - 9) / 9.0
		var arch := 1.0 - t * t
		outer.append(Vector3(t * 0.86 - 0.09 * arch, t * 0.49 + 0.12 * arch, 0.13 - 0.19 * arch))
		belly.append(outer[i] + Vector3(0.04 * arch, -0.16 * arch, 0.14 * arch))
		ridge.append(outer[i] + Vector3(0, -0.025 * arch, 0.13 * arch))
	p.motion(Vector3(0, 0.012, -0.035), Vector3(0, 0.037, 0))
	for i in range(18):
		# All three rails meet in a point at either tip. Stitch just one
		# triangle per side there, instead of emitting zero-area facets.
		if i > 0:
			p.face(outer[i], ridge[i+1], ridge[i], GOLD, 0.44)
			p.face(ridge[i], belly[i+1], belly[i], HONEY, 0.23)
			p.face(belly[i], outer[i+1], outer[i], HONEY, 0.17)
		if i < 17:
			p.face(outer[i], outer[i+1], ridge[i+1], GOLD, 0.44)
			p.face(ridge[i], ridge[i+1], belly[i+1], HONEY, 0.23)
			p.face(belly[i], belly[i+1], outer[i+1], HONEY, 0.17)
	p.tube(outer, 0.02, PEARL, 0.79)
	for i in range(-1, 2):
		var root := ridge[9 + i * 4]
		_foil(p, root, root + Vector3(i * 0.065, -0.02, -0.17), Vector3(0.043, 0.014, 0), GOLD, PEARL)
	p.finish()
	p = Pen.page(book, "triple_volley/volley@brace", "support", 0.48)
	for i in range(8):
		var s := -1.0 if i % 2 == 0 else 1.0
		var t := floorf(i * 0.5) / 3.0
		var at := Vector3(s * (0.12 + t * 0.18), 0.045, 0.07 * cos(i * 2.6))
		p.motion(Vector3(s * (0.43 + 0.28 * t), -0.018, 0.13 + 0.25 * t), Vector3(0, 0.14 + 0.12 * t, 0), 0.06 * t, 1)
		p.puff(at + Vector3.UP * 0.06, 0.48 + 0.17 * t, Color("c4a381c1"))
		p.shard(at, Vector3(s, 0.35, 0.28), 0.12, 0.051, LOAM, 0.06)
	p.finish()
	p = Pen.page(book, "triple_volley/flight", "missile", 0.89, true)
	# Keep the three real lanes apart. A narrow, upright seam catches the
	# light from either side without filling the gaps as the arrows diverge.
	var pts := PackedVector3Array([Vector3.ZERO, Vector3(0.005, 0.012, 0.22), Vector3(-0.008, 0.039, 0.66), Vector3(0.014, 0.055, 1.25)])
	p.stroke(pts, 0.055, GOLD, Vector3.RIGHT, 0.56)
	p.tube(pts, 0.011, PEARL, 0.65)
	p.finish()

static func _barrage(book: Dictionary) -> void:
	# One physical release, one grip-sized glint. Close the six bronze
	# shutters in two groups: dark teeth, a brief white opening, then soot.
	var p = Pen.page(book, "barrage/shot:0", "left_hand", 0.27, true)
	for i in range(6):
		var a := TAU * i / 6.0 + 0.16
		var radial := Vector3(cos(a), sin(a), 0)
		var tangent := Vector3(-sin(a), cos(a), 0)
		var port := radial * 0.087 + Vector3.FORWARD * 0.035
		p.motion(radial * 0.035, tangent * 0.055, 0, 0.25)
		_foil(p, port, port + radial * 0.12 + tangent * 0.077, tangent * 0.074, IRON, HONEY)
		p.motion(radial * 0.09, tangent * 0.037, 0.25 + 0.02 * (i % 2), 0.49)
		_foil(p, port * 0.30, port + radial * (0.12 + 0.035 * sin(a)) + Vector3.FORWARD * 0.075, tangent * 0.063, GOLD, PEARL)
		p.motion(radial * 0.27 + tangent * 0.13 + Vector3.BACK * 0.14, tangent * 0.14, 0.38 + 0.019 * i, 1)
		_foil(p, port, port + tangent * 0.115 + radial * 0.033, radial * 0.043, IRON, HONEY)
		if i % 2 == 0:
			p.puff(port + radial * 0.047, 0.48, Color("969889a8"))
	p.finish()
	var flight = Pen.page(book, "barrage/flight", "missile", 0.85, true)
	# Each tracer is a pencil with a bright head and a broken tail; the
	# dense overlapping comb comes from six actual, independently aimed shafts.
	flight.shard(Vector3(0, 0, 0.73), Vector3.BACK, 1.51, 0.077, Color("ffde87"), 0.72)
	flight.shard(Vector3(0, 0.018, 1.74), Vector3.BACK, 0.37, 0.036, GOLD, 0.53)
	for i in range(3):
		var a := i * 2.1 + 0.51
		var radial := Vector3(cos(a), sin(a), 0)
		var tangent := Vector3(-sin(a), cos(a), 0)
		var at := radial * (0.04 + 0.047 * i) + Vector3.BACK * (1.59 + 0.35 * i)
		flight.motion(radial * 0.21 + Vector3.BACK * 0.32, tangent * 0.13, 0, 0.44 + i * 0.19)
		_foil(flight, at, at + tangent * 0.12 + Vector3.BACK * 0.18, radial * 0.052, HONEY, GOLD)
	flight.finish()

# Same cracked clinker for the signed arrow socket and the travelling tip.
static func _clinker(p) -> void:
	p.shard(Vector3(0, 0, 0.043), Vector3.FORWARD, 0.32, 0.26, Color("5b3830"), 0.13)
	for i in range(3):
		var a := 0.4 + TAU * i / 3.0
		var radial := Vector3(cos(a), sin(a), 0)
		var shoulder := Vector3(-sin(a), cos(a), 0) * 0.034
		p.tube(PackedVector3Array([Vector3(0, 0, -0.122), radial * 0.088 + shoulder, radial * 0.126 - shoulder + Vector3.BACK * 0.082, radial * 0.043 + Vector3.BACK * 0.182]), 0.033, FIRE, 0.76)

static func _ash(book: Dictionary) -> void:
	# The signed nock socket resolves to the actual arrow origin. No metre
	# of invented shaft ahead of it and no pre-press action. Char stays at
	# the rest for the ignition only; every flying tip gets the same heart.
	var p = Pen.page(book, "rain_of_ash/shot:0", "nock", 0.44)
	p.motion(Vector3.ZERO, Vector3.ZERO, 0, 0.22)
	_clinker(p)
	for i in range(6):
		var a := TAU * i / 6.0 + 0.17
		var radial := Vector3(cos(a), sin(a), 0)
		var tangent := Vector3(-sin(a), cos(a), 0)
		var at := radial * 0.085
		# Flakes peel off at successively longer stations down the launch
		# line. They drift and sink, not eight sparks sitting over one spot.
		p.motion(Vector3.FORWARD * (0.24 + 0.35 * i) + radial * (0.16 + 0.04 * i) + Vector3.DOWN * (0.085 * i), tangent * 0.12 + Vector3.UP * 0.23, 0.055 + 0.029 * i, 0.70 + 0.048 * i)
		_foil(p, at, at + tangent * 0.151 + Vector3.BACK * 0.095, radial * 0.064, COAL, OXIDE)
		if i % 2 == 0:
			p.puff(at + Vector3.UP * 0.12, 0.50 + 0.05 * i, Color("544449cd"))
	p.finish()
	var flight = Pen.page(book, "rain_of_ash/flight", "missile", 1.16, true)
	# Dark crust with a narrow luminous fissure; a decaying comet plume,
	# rising behind the coal then shedding material down through the plume.
	_clinker(flight)
	var tongue := PackedVector3Array([Vector3(0, 0.015, 0.19), Vector3(0.043, 0.027, 0.45), Vector3(-0.048, 0.13, 0.78), Vector3(0.069, 0.21, 1.19), Vector3(0.11, 0.16, 1.58)])
	flight.stroke(tongue, 0.15, OXIDE, Vector3.UP, 0.32)
	flight.tube(tongue, 0.034, FIRE, 0.55)
	for i in range(4):
		var at := tongue[i + 1]
		flight.motion(Vector3(0.10 * sin(2.3 * i), 0.11 + 0.034 * i, 0.31 + i * 0.05))
		flight.puff(at, 0.49 + 0.13 * i, Color("493c3dc9"))
		var station := Vector3(0.12 * sin(1.83 * i), -0.11 * i, 0.39 + 0.69 * i)
		flight.motion(Vector3(0.24 * cos(i * 2.1), -0.40 - 0.12 * i, 0.43), Vector3(0, 0.095, 0), i * 0.011, 0.48 + i * 0.10)
		_foil(flight, station, station + Vector3(0.098 * sin(2.1 * i + 0.47), -0.08, 0.135), Vector3(0.051, 0.026, 0), OXIDE, GOLD if i == 0 else FIRE)
	flight.finish()

# Tapered quill with barbs growing from a convex spine. Snips along both
# vanes and the asymmetrical curved tip still read when the feather rolls.
static func _feather(p, base: Vector3, tip: Vector3, breadth: Vector3) -> void:
	var spine := tip - base
	var line := PackedVector3Array([base, base + spine * 0.39 + breadth * 0.19, base + spine * 0.72 + breadth * 0.11, tip])
	p.tube(line, 0.012, PEARL, 0.49)
	for i in range(5):
		var t := 0.08 + 0.143 * i
		var joint := base + t * spine + breadth * (0.16 * sin(PI * t))
		var width := sin(PI * (t + 0.14))
		for sign_x in [-1.0, 1.0]:
			var s := float(sign_x)
			var wing := breadth * s * width * (1.0 if s > 0 else 0.64)
			_foil(p, joint, joint + spine * (0.27 - 0.08 * t) + wing, spine * 0.056, REED, JADE if s > 0 else PEARL)

static func _heron(book: Dictionary) -> void:
	# Real releases separated by 90 ms: fold up, dip across, open and shed
	# the primaries. These are successive outlines, not a triple volley.
	for i in range(3):
		var key := "heron_flight/shot:%d" % i
		var p = Pen.page(book, key, "nock", 0.26 if i < 2 else 0.44)
		match i:
			0:
				p.motion(Vector3(-0.11, 0.22, -0.26), Vector3(-0.06, 0.055, 0))
				_feather(p, Vector3(0, 0, -0.07), Vector3(-0.26, 0.42, -0.27), Vector3(0.091, 0.018, 0.034))
			1:
				p.motion(Vector3(0.29, -0.10, -0.22), Vector3(0.06, 0.13, 0))
				_feather(p, Vector3(0, 0.05, -0.06), Vector3(0.46, -0.16, -0.21), Vector3(-0.024, 0.137, 0.035))
			2:
				for j in range(-1, 2):
					p.motion(Vector3(j * 0.23, 0.12 + 0.06 * j, 0.32), Vector3(j * 0.055, 0.21, 0), absf(j * 0.04), 1)
					_feather(p, Vector3(j * 0.027, -0.08, -0.09), Vector3(j * 0.29, 0.33 - absf(j * 0.093), 0.27), Vector3(0.096, j * 0.021, -0.01))
		p.finish()
		p = Pen.page(book, key + "@plant", "support", 0.20 + 0.045 * i)
		# Small tangential cuts, one per plant, opening into a feathered heel
		# print on the last; never project a speculative disc through a ledge.
		var phase_angle := -1.12 + 1.86 * i
		for j in range(2 + i):
			var a := phase_angle + j * 1.55
			p.motion(Vector3(cos(a) * 0.11, 0.024, sin(a) * 0.11), Vector3(0, 0.038, 0), j * 0.045, 1)
			p.hoop(Vector3(0, 0.029, 0), Vector3.UP, 0.20 + i * 0.034, 0.019, JADE, a, 1.28)
		p.finish()
	var flight = Pen.page(book, "heron_flight/flight", "missile", 0.98, true)
	flight.tube(_coil(0.04, 1.72, 0.051, 0.19, 0.67, 1.16, 26), 0.037, Color("48e572"), 0.56)
	flight.stroke(_coil(0.08, 1.83, 0.037, 0.211, 1.31, 1.16, 26), 0.051, PEARL, Vector3.UP, 0.67)
	flight.motion(Vector3(0.19, -0.16, 0.48), Vector3(-0.10, 0.16, 0))
	_feather(flight, Vector3(0.10, 0.043, 1.18), Vector3(0.20, 0.12, 1.71), Vector3(0.076, 0.054, 0))
	flight.finish()

static func _belfry(book: Dictionary) -> void:
	# The signed socket is the bolt tip. On the loaded heavy .62 m bolt,
	# the transverse prod sits about .28 m BEHIND it. Smoke and spark start
	# here, not in front of the barrel. The rim tears open in place.
	var p = Pen.page(book, "belfry_bolt/shot", "nock", 0.32)
	var muzzle := Vector3(0, 0, 0.28)
	for i in range(5):
		var a := TAU * i / 5.0 + 0.14
		var radial := Vector3(cos(a), sin(a), 0)
		p.motion(radial * (0.14 + 0.041 * i), Vector3(0, 0.045, 0), 0, 0.33 + 0.018 * i)
		p.tube(_coil(0.27, 0.30, 0.084, 0.126, a, 0.161, 6), 0.025, Color("62bcff"), 0.33)
	for i in range(9):
		var a := TAU * (i + 0.16 * sin(i * 2.3)) / 9.0
		var direction := Vector3(cos(a), sin(a) * 0.77, -0.39 - 0.21 * cos(i * 1.64)).normalized()
		var at := muzzle + Vector3(cos(a) * 0.064, sin(a) * 0.043, 0)
		p.motion(direction * (0.23 + 0.11 * sin(a)) + Vector3.DOWN * 0.096, Vector3.UP * 0.09, i * 0.013, 0.80 + 0.018 * i)
		p.shard(at + direction * 0.043, direction, 0.21 + 0.08 * cos(2.1 * i), 0.069, IRON, 0.09)
		p.spark(at, direction, 0.23 + 0.11 * sin(a), 0.039, Color("76eaff"))
	for i in range(3):
		p.motion(Vector3((i - 1) * 0.24, 0.18 + 0.077 * i, -0.20), Vector3(0, 0.09, 0), 0.016 * i, 1)
		p.puff(muzzle + Vector3((i - 1) * 0.089, 0.033, 0), 0.59 + 0.1 * i, Color("6187accc"))
	p.finish()
	p = Pen.page(book, "belfry_bolt/shot@steel", "nock", 0.32, true)
	# Frosted bearing surfaces on the stock bed stay with its recoil.
	for side in [-1.0, 1.0]:
		var s := float(side)
		p.motion(Vector3(0, 0.019, 0.047), Vector3(0, 0.023, 0), 0.05, 1)
		_foil(p, Vector3(s * 0.045, 0.017, 0.28), Vector3(s * 0.043, 0.031, 0.58), Vector3(s * 0.025, 0.011, 0), Color("285fbb"), Color("59eaff"))
	p.finish()
	p = Pen.page(book, "belfry_bolt/flight", "missile", 0.55, true)
	# Blue steel at the point; a fine crack through the ice sheath and
	# a curling trail of frost behind it.
	p.shard(Vector3(0, 0, 0.105), Vector3.FORWARD, 0.33, 0.165, IRON, 0.12)
	p.shard(Vector3(0, 0, 0.45), Vector3.BACK, 0.85, 0.117, Color("2677d8"), 0.38)
	p.tube(PackedVector3Array([Vector3(0.003, 0.016, -0.06), Vector3(0.074, 0.035, 0.12), Vector3(0.011, 0.066, 0.20), Vector3(-0.033, 0.031, 0.37)]), 0.028, Color("62eaff"), 0.70)
	var smoke := PackedVector3Array()
	for i in range(11):
		var t := i / 10.0
		var a := 7.7 * t + 0.55 * sin(9.2 * t)
		var radius := 0.026 + t * 0.33
		var at := Vector3(cos(a) * radius, sin(a) * radius + 0.39 * t * t, 0.38 + t * 2.34)
		smoke.append(at)
		# Zero onset: a six-tick flight must already see the dark plume.
		p.motion(Vector3(0.13 * sin(a), 0.16 + t * 0.18, 0.24), Vector3(0.07 * cos(a), 0.056, 0))
		p.puff(at, 0.59 + 0.48 * t + 0.14 * sin(i * 1.81), Color("517bb7af"))
	p.motion()
	p.tube(smoke, 0.067, Color("62c4fcdc"), 0.30)
	p.finish()
