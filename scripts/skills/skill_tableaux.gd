extends "res://scripts/skills/skill_forms.gd"
## Large-scale signatures and their reusable casting marks. Footprints are unit
## XZ disks, heights are in metres (except the servant and wall, sized by height).
const FLAME := ["meteor", "fire_tornado", "fire_nova", "flame_wall", "phoenix", "ember_edge", "pyromancer"]
const GRAVE := ["bone_prison", "bone_shrapnel", "raise_dead", "soul_harvest", "corpse_explosion"]
const STONE := ["earthsplitter", "earthquake"]


static func shadow(id: String) -> Color:
	if id in FLAME: return Color("b20921")
	if id == "corpse_explosion": return Color("a1114b")
	if id in GRAVE or id == "ambush": return Color("27135e")
	if id in STONE: return Color("6e2816")
	if id == "grapple_hook": return Color("075c62")
	if id in ["whirling_axe", "throw"]: return Color("813220")
	return Color("072c59")


static func profile(id: String, kind: String) -> String:
	match kind:
		"bolt":
			return id if id in ["meteor", "whirling_axe", "shield_ricochet", "impale", "fan_of_knives",
				"barrage", "bone_shrapnel", "big_arrow", "grapple_hook"] else "throw"
		"slash": return "whirl" if id == "bladestorm" else "sear" if id in FLAME else "cut"
		"tell": return "sigil" if id in GRAVE else "target" if id == "arrow_rain" else "sun"
		"impact":
			if id == "ambush": return "ambush"
			return "flare" if id in FLAME else "shatter" if id in GRAVE or id in STONE else "spark"
		"storm":
			if id in ["arrow_rain", "phoenix", "bone_prison", "fire_tornado", "pyromancer", "fly"]: return id
			if id == "meteor": return "crater"
			return "faults" if id in STONE else "spiral"
		"ring":
			if id in STONE: return "quake"
			if id in FLAME: return "nova"
			if id in GRAVE: return "veil"
	return kind


func build(form: String) -> ArrayMesh:
	match form:
		"spark", "flare", "shatter": _burst(form)
		"ambush": _ambush()
		"cut", "whirl", "sear": _cut(form)
		"beam": _thread()
		"chain": _grapple(false)
		"mortar": _comet()
		"pyromancer": _fire_patch()
		"fly": _wings(false)
		"line": _split()
		"wall": _wall()
		"summon": _servant()
		"target", "sigil", "sun": _tell(form)
		"ring", "veil", "nova", "quake": _wave(form)
		"arrow_rain", "phoenix", "bone_prison", "fire_tornado", "crater", "faults", "spiral":
			_band(SEAL, 0.99, 0.024, 0.72)
			match form:
				"arrow_rain": _rain(false)
				"phoenix":
					_wings()
					_rain(true)
				"bone_prison": _ribs()
				"fire_tornado", "spiral": _vortex(form == "fire_tornado")
				"crater", "faults": _eruption(form == "crater")
		_: _bolt(form)
	return _finish()


## Two tapered cuts flare toward the attacker, clear of the victim's silhouette.
func _ambush() -> void:
	for side: float in [-1.0, 1.0]:
		var cut := Vector3(0.64 * side, 0.84, 0.0)
		var across := cut.cross(Z).normalized()
		var centre := -Z * 0.48
		_pen(BURST, 0.5 + side * 0.25, SOFT)
		_stroke(centre - cut, across * 0.01, 0.0, 0.42, 0.15)
		_stroke(centre, across * 0.19, 0.5, 0.63)
		_stroke(centre + cut, across * 0.01, 1.0, 0.5, 0.1)
		_pen(BURST, 0.2)
		_blade(centre - cut * 0.8, centre + cut, across * 0.041, 1.0, 0.45)


func _band(channel: int, radius: float, width: float, heat: float, lift := 0.0, alpha := 1.0) -> void:
	_pen(channel, 0.0, SOFT)
	for i in 65:
		var u := i / 64.0
		var out := _radial(u * TAU)
		_stroke(out * radius + Y * lift, out * width, u, heat, alpha)


func _tell(form: String) -> void:
	_band(SEAL, 0.975, 0.033, 0.92)
	_band(SEAL, 0.87, 0.12, 0.38, 0.01, 0.61)
	_band(COUNTDOWN, 0.99, 0.05, 0.93, 0.024)
	var count := 4 if form == "target" else 6 if form == "sigil" else 12
	for i in count:
		var dir := _radial(i * TAU / count)
		var edge := dir.cross(Y)
		_pen(SEAL)
		var tip := dir * (0.57 if form == "target" else 0.74)
		for s: float in [-1.0, 1.0]:
			_face(dir * 0.92 + edge * 0.065 * s, dir * 0.82, tip, 0.97)
		if form == "sigil":
			var next := _radial((i + 2) * TAU / count)
			_face(dir * 0.79, next * 0.79, dir * 0.7, 0.75, 0.85)
		elif form == "sun":
			_face(dir * 0.13, dir * 0.26 + edge * 0.04, dir * 0.53 - edge * 0.07, 0.74)
		else:
			_face(dir * 0.33, edge * 0.04, -edge * 0.04, 0.83)


func _wave(form: String) -> void:
	_band(WAVE, 0.98, 0.029, 0.96, 0.045)
	_band(WAVE, 0.88, 0.125, 0.48, 0.025, 0.77)
	if form == "quake": _band(WAVE, 0.71, 0.04, 0.8)
	for i in 32:
		var dir := _radial(i * TAU / 32.0)
		var side := dir.cross(Y)
		var foot := dir * (0.91 + 0.067 * sin(i * 3.5))
		var rise := 0.42 + 0.32 * sin(i * 7.1)
		match form:
			"quake":
				_pen(WAVE, i * 0.24)
				_blade(foot - Y * 0.12, foot + Y * rise - dir * 0.13, side * 0.063, 0.38)
			"nova", "veil":
				_pen(WAVE, i * 0.34, FIRE if form == "nova" else SOFT)
				_stroke(foot, side * 0.13, 0.0, 0.95)
				_stroke(foot + Y * rise * 0.56, side * 0.103, 0.4, 0.72)
				_stroke(foot + Y * (rise + 0.31) + side * 0.07, side * 0.02, 1.0, 0.34, 0.17)
			_:
				_pen(WAVE)
				_face(foot + side * 0.044, foot, foot * 0.81 + Y * rise * 0.29, 0.93)


func _split() -> void:
	# Branch tips and center line all stay inside the billed strip.
	_pen(CRACK, 0.0, SOFT)
	for i in 17:
		var u := i / 16.0
		var center := -Z * u + X * sin(i * PI * 0.75) * 0.17
		_stroke(center, X * 0.29, u, 0.98)
	for i in 9:
		var s := -1.0 if i % 2 == 0 else 1.0
		var start := -Z * (i / 10.0 + 0.04)
		var elbow := start + X * s * 0.51 - Z * 0.088
		_pen(CRACK)
		_face(start, elbow, start + X * s * 0.21, 0.92)
		_face(elbow, elbow - Z * 0.04, start + X * s * 0.98, 0.71)
		var foot := elbow + Z * 0.045
		_blade(foot - Y * 0.14, foot + Y * (0.52 + 0.17 * cos(i)) + X * s * 0.27, X * 0.2 + Z * 0.043, 0.42)


func _wall() -> void:
	for i in 43:
		var u := (i + 0.5) / 43.0
		var phase := i * 2.39
		var foot := -Z * u + X * sin(phase) * 0.19
		var width := (Z * 0.043 + X * cos(phase) * 0.3)
		_pen(WALL, phase, FIRE)
		for j in 7:
			var h := j / 6.0
			var bend := X * (h * 0.21 * cos(phase + h * 6.0))
			_stroke(foot + bend + Y * h, width * (1.0 - h * 0.87), h, 0.96 - h * 0.65, 0.9 - h * 0.32)


func _rain(fire: bool) -> void:
	for i in (30 if fire else 39):
		var seed := fmod(i * 0.618034, 1.0)
		var foot := _radial(i * 2.39996) * sqrt((i + 1) / (30.0 if fire else 39.0))
		_pen(RAIN, seed, FIRE if fire else SOFT)
		var side := Vector3(0.044, 0.0, 0.018).rotated(Y, i * 1.27)
		_stroke(foot, side, 0.0, 0.91)
		_stroke(foot + Y * 0.29, side * 0.77, 0.34, 0.69)
		_stroke(foot + Y * (0.73 if fire else 1.88), side * 0.11, 1.0, 0.35, 0.0)
		_pen(RAIN, seed)
		if fire:
			_face(foot - side * 0.34, foot + side * 0.34, foot + Y * 0.23, 1.0)
		else:
			_face(foot - Y * 0.09, foot + Y * 0.11 + side * 0.56, foot + Y * 0.11 - side * 0.56, 0.98)
			_face(foot + Y * 0.06, foot + Y * 0.94 + side * 0.19, foot + Y * 0.94 - side * 0.19, 0.7)
			for s: float in [-1.0, 1.0]:
				_face(foot + Y * 0.68, foot + Y * 0.96, foot + Y * 0.99 + side * 0.54 * s, 0.93)


func _wings(fire := true) -> void:
	# Fan of sickle feathers hinged above the field; each primary lags the
	# previous on the downstroke. Keep the centre clear of the leaping caster.
	for s: float in [-1.0, 1.0]:
		for j in 11:
			var u := j / 10.0
			var root := X * s * 0.084 + Y * 1.53
			var joint := X * s * 0.34 + Y * (2.49 - u * 0.79)
			var tip := X * s * (0.97 - u * 0.48) + Y * (3.21 - 2.16 * u) + Z * 0.44 * u
			_pen(PLUME if fire else PINION, u, FIRE if fire else SOFT)
			_stroke(root, Y * 0.07, 0.0, 0.96)
			_stroke(joint, Y * 0.21, 0.42, 0.82)
			_stroke(joint.lerp(tip, 0.62) + Y * 0.09, Y * 0.146, 0.77, 0.72)
			_stroke(tip, Y * 0.018, 1.0, 0.47)
			_pen(PLUME if fire else PINION, u)
			_face(joint, joint - Y * 0.051, tip, 0.98)


func _fire_patch() -> void:
	# A glowing coal bed between broken tongues. Keep the perimeter fixed
	# through the burn, even as the tips fold and the sparks drift away.
	_band(SEAL, 0.975, 0.033, 0.89)
	_band(SEAL, 0.49, 0.5, 0.38, 0.008, 0.59)
	for i in 46:
		var phase := i * 2.39996
		var out := _radial(phase)
		var foot := out * (0.91 * sqrt(i / 45.0))
		var side := out.cross(Y)
		var rise := 0.74 + 0.31 * sin(phase * 4.3)
		_pen(CINDER, phase, FIRE)
		for j in 6:
			var u := j * 0.2
			var curl := side * (0.094 * u * sin(phase + u * TAU))
			_stroke(foot + curl + Y * (rise * u - 0.08), side * (0.21 - 0.19 * u), u, 0.96 - u * 0.68, 0.95 - u * u * 0.65)
		_pen(CINDER, phase)
		_face(foot, foot + side * 0.021, foot + Y * (0.08 + 0.06 * cos(phase)), 0.98)


func _vortex(fire: bool) -> void:
	for i in 12:
		_pen(FUNNEL, i * 0.39, FIRE if fire else SOFT)
		for j in 45:
			var t := j / 44.0
			var dir := _radial(t * 7.3 + i * 2.4)
			var radius := 0.15 + 0.58 * t * t + 0.19 * cos(i * 2.25)
			var center := dir * radius + Y * (t * (3.93 + 0.94 * sin(i)))
			var width := (dir * 0.064 + Y * 0.41) * (0.15 + sin(t * PI))
			_stroke(center, width, t, 0.93 - 0.5 * t, 0.85 - 0.5 * t)
	for i in 27:
		_pen(ASH, i * 0.754)
		var foot := _radial(i * 2.4) * (0.41 + 0.28 * sin(i))
		_face(foot, foot + Y * 0.15, foot + X * 0.026 + Z * 0.026, 0.9)


func _ribs() -> void:
	for i in 18:
		var dir := _radial(i * TAU / 18.0)
		var side := dir.cross(Y)
		var foot := dir * 0.99
		var height := 1.84 + 0.42 * sin(i * 2.38)
		_pen(RIB, i * 0.26)
		var joint := foot + Y * height * 0.6 + dir * 0.064
		var tip := dir * 0.78 + Y * height + side * 0.063
		_blade(foot - Y * 0.23, joint + Y * 0.21, side * 0.07, 0.9, 0.33)
		_blade(joint - Y * 0.34, tip, side * 0.063, 0.95, 0.38)
		_blade(joint - Y * 0.23, joint + dir * 0.14 + Y * 0.26, side * 0.035, 0.83)
		_pen(RIB, i * 0.26, SOFT)
		_stroke(foot, side * 0.157, 0.0, 0.87)
		_stroke(joint, side * 0.085, 0.55, 0.69, 0.55)
		_stroke(tip, side * 0.018, 1.0, 0.83, 0.35)
	_band(SEAL, 0.99, 0.026, 0.93, 0.49)


func _eruption(fire: bool) -> void:
	for i in 26:
		_pen(RIB, i * 0.51)
		var dir := _radial(i * TAU / 26.0)
		var foot := dir * (0.52 + 0.19 * sin(i))
		var tip := foot * 1.36 + Y * (0.54 + 0.46 * sin(2.4 * i))
		_blade(foot - Y * 0.17, tip, dir.cross(Y) * 0.112, 0.42)
		_pen(RIB, i * 0.51, FIRE if fire else SOFT)
		_stroke(foot, dir.cross(Y) * 0.132, 0.0, 0.97)
		_stroke(tip + Y * 0.75, dir.cross(Y) * 0.017, 1.0, 0.42, 0.2)


func _servant() -> void:
	# Cowl with a recessed void, high mantle, pinlights, finger talons and
	# torn tails. No legs: the shroud unravels into the floor as it floats.
	_pen(SPIRIT)
	var peak := Y * 0.97 + Z * 0.054
	var chin := Y * 0.704 - Z * 0.068
	var breast := Y * 0.54 - Z * 0.15
	for i in 14:
		var a := _radial(TAU * i / 14.0)
		var b := _radial(TAU * (i + 1) / 14.0)
		var neck := Y * 0.744
		var rim := neck + a * 0.132 + Y * 0.107
		var next := neck + b * 0.132 + Y * 0.107
		_face(peak, rim, next, 0.38 + 0.11 * sin(i))
		_face(rim, next, chin, 0.024 if i in [0, 1, 12, 13] else 0.32)
		var mantle := neck + a * 0.231
		_face(mantle, neck + b * 0.231, chin + Y * 0.08, 0.64)
		var hem := a * 0.137 + Y * (0.08 + 0.08 * cos(i * 1.63)) + Z * 0.16
		_pen(SPIRIT, i * 0.43, SOFT)
		var side := a.cross(Y)
		_stroke(mantle, side * 0.136, 0.0, 0.74, 0.97)
		_stroke(Y * 0.49 + a * 0.134, side * 0.119, 0.44, 0.29, 0.91)
		_stroke(hem, side * 0.012, 1.0, 0.91, 0.13)
		_pen(SPIRIT)
	for s: float in [-1.0, 1.0]:
		var side := X * s
		var eye := Y * 0.808 - Z * 0.132 + side * 0.048
		_face(eye - side * 0.031, eye + side * 0.03 + Y * 0.021, eye - Y * 0.014, 1.0)
		var elbow := side * 0.282 + Y * 0.51
		var claw := side * 0.255 + Y * 0.565 - Z * 0.22
		_blade(breast, side * 0.304 + Y * 0.802, Y * 0.091, 0.78)
		_blade(side * 0.18 + Y * 0.768, elbow, X * 0.059, 0.51)
		_blade(elbow, claw, Y * 0.053, 0.96)
		for j in 3:
			var knuckle := claw + side * (j - 1) * 0.032
			_blade(knuckle + Z * 0.049, knuckle - Z * 0.094 + Y * (j * 0.027), Y * 0.014, 0.93)
	_blade(breast - Y * 0.079, breast + Y * 0.135, X * 0.047, 1.0, 0.67)
