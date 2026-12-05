extends RefCounted
## One seed with trailing arils; a continuing puncture leaves husk, not a flower.
## On a terminal the caller scales this local tangent plane by the solved radius.
const Atelier := preload("res://scripts/vfx/atelier.gd")
const HUSK_SHADER := preload("res://scripts/vfx/schools/mourning_bloom.gdshader")
const STAGES := [&"gather", &"release", &"flight", &"contact", &"burst"]
enum Part { COROLLA, SEPAL, KERNEL, ROOT, STAMEN, POLLEN, NECTARY, SILK }
const VALVES := [0, 2, 3, 5, 6]
const PAGES := {&"flight": &"bloom/flight", &"release": &"bloom/release",
	&"contact": &"bloom/contact", &"burst": &"bloom/burst"}
static var _flight_skin: ShaderMaterial


static func dress(node: MeshInstance3D, stage: StringName) -> Array[ShaderMaterial]:
	var driven: Array[ShaderMaterial] = []
	var mode := STAGES.find(stage)
	if mode < 0:
		return driven
	var key := &"flight" if stage == &"gather" else stage
	node.mesh = Atelier.mesh(PAGES[key])
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Include the shader's roll and the full arils behind the flight axis.
	match stage:
		&"flight", &"gather": node.custom_aabb = AABB(Vector3(-1.0, -2.25, -1.0), Vector3(2.0, 3.15, 2.0))
		&"release": node.custom_aabb = AABB(Vector3(-0.65, -0.40, -0.65), Vector3(1.30, 1.96, 1.30))
		&"burst": node.custom_aabb = AABB(Vector3(-1.05, -0.24, -1.05), Vector3(2.1, 1.40, 2.1))
		&"contact": node.custom_aabb = AABB(Vector3(-0.4, -0.1, -0.4), Vector3(0.8, 0.49, 0.8))
	var skin: ShaderMaterial
	if stage == &"flight" and _flight_skin != null:
		skin = _flight_skin
	else:
		skin = ShaderMaterial.new()
		skin.shader = HUSK_SHADER
		skin.set_shader_parameter("stage_id", mode)
		if stage == &"flight":
			_flight_skin = skin
		else:
			driven.append(skin)
	node.material_override = skin
	return driven


# Ring order: clockwise seen from the growing tip. The perimeter is periodic
# (no split seam); end rings are capped, including the petal's rolled ends.
class Loom:
	var st := SurfaceTool.new()
	var count := 0

	func _init() -> void:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)
		st.set_custom_format(1, SurfaceTool.CUSTOM_RGBA_FLOAT)

	func _normal(points: PackedVector3Array, r: int, c: int, rows: int, sides: int) -> Vector3:
		var along := points[mini(rows - 1, r + 1) * sides + c] - points[maxi(0, r - 1) * sides + c]
		var around := points[r * sides + (c + 1) % sides] - points[r * sides + (c + sides - 1) % sides]
		return along.cross(around).normalized()

	func solid(open: PackedVector3Array, folded: PackedVector3Array, sides: int, part: int, k: float, bearing := 0.0, spine := PackedVector3Array()) -> void:
		var start := count
		var rows := floori(float(open.size()) / sides)
		var morph := not folded.is_empty()
		# For a corolla these channels are joint centres, not a second pose.
		var claw := Vector3.ZERO
		var knuckle := Vector3.ZERO
		if part == Part.COROLLA:
			for c in sides:
				claw += open[c]
				knuckle += open[roundi((rows - 1) * 0.625) * sides + c]
			claw /= sides
			knuckle /= sides
		for r in rows:
			for c in sides:
				var i := r * sides + c
				var n := _normal(open, r, c, rows, sides)
				var nf := _normal(folded, r, c, rows, sides) if morph else n
				var f := folded[i] if morph else open[i]
				var angle := TAU * c / sides
				st.set_uv(Vector2(float(r) / (rows - 1), cos(angle)))
				st.set_uv2(Vector2(k, part))
				if part == Part.COROLLA:
					st.set_custom(0, Color(claw.x, claw.y, claw.z, sin(angle)))
					st.set_custom(1, Color(knuckle.x, knuckle.y, knuckle.z, bearing))
				elif not spine.is_empty():
					# A station can narrow right down to its own fibre as growth
					# passes; it needn't travel into/out of the flower's centre.
					var mid := spine[r]
					st.set_custom(0, Color(mid.x, mid.y, mid.z, sin(angle)))
					st.set_custom(1, Color(0, 0, 0, 0))
				else:
					st.set_custom(0, Color(f.x, f.y, f.z, sin(angle)))
					st.set_custom(1, Color(nf.x, nf.y, nf.z, 0.0))
				st.set_normal(n)
				st.add_vertex(open[i])
				if r < rows - 1:
					var a := start + i
					var b := start + r * sides + (c + 1) % sides
					_tri(a, b, a + sides)
					_tri(b, b + sides, a + sides)
		count += open.size()
		for c in range(1, sides - 1):
			_tri(start, start + c + 1, start + c)
			_tri(count - sides, count - sides + c, count - sides + c + 1)

	func _tri(a: int, b: int, c: int) -> void:
		st.add_index(a)
		st.add_index(b)
		st.add_index(c)


static func _ray(a: float) -> Vector3:
	return Vector3(cos(a), 0.0, sin(a))


static func _build(stage: StringName) -> ArrayMesh:
	var loom := Loom.new()
	match stage:
		&"flight":
			_kernel(loom, false)
			for i in VALVES: _sepal(loom, i, stage)
			for i in 3: _silk(loom, i, false)
		&"release":
			for i in 2: _silk(loom, i, true)
		&"contact":
			# Only a pinched pair of scales left in the puncture, no blast footprint.
			for i in 2: _sepal(loom, i, stage)
		&"burst":
			for i in 6: _root(loom, i)
			_kernel(loom, true)
			for i in VALVES: _sepal(loom, i, stage)
			_nectary(loom)
			for i in 5: _corolla(loom, i)
			for i in 5: _stamen(loom, i)
	return loom.st.commit()


# A bilaterally crooked stone inside the fleshy valves. A conspicuous heel on
# one side and the pale attachment scar on the blunt end read during its roll.
static func _kernel(loom: Loom, planted: bool) -> void:
	var flesh := PackedVector3Array()
	var folded := PackedVector3Array()
	for j in 9:
		var t := j / 8.0
		var waist := pow(maxf(0.0, sin(PI * t)), 0.69) * (1.15 - 0.73*t)
		for c in 10:
			var a := TAU * c / 10.0
			var rad := (0.007 + (0.173 + 0.037 * cos(a + 0.6) + 0.024 * cos(a * 3.0 - t * 1.5)) * waist)
			var p := _ray(a) * rad + Vector3(0.095*t*t - 0.032, -0.205 + 0.86*t, -0.032*waist)
			# Blunt shoulder and crooked heel, not an axial spear point.
			p *= Vector3(1.38, 0.88, 1.38)
			if planted:
				folded.append(p * 0.48 + Vector3.UP * 0.09)
				p = Vector3(p.x * 0.83, (p.y + 0.21) * 0.15, p.z * 0.83)
			flesh.append(p)
	loom.solid(flesh, folded, 10, Part.KERNEL, 0.30)


# Waxy sepals spiral over the seed's belly. A long spoon on one flank and a
# short opposing clasp break the symmetry when seen down the flight axis.
static func _sepal(loom: Loom, i: int, stage: StringName) -> void:
	var flesh := PackedVector3Array()
	var folded := PackedVector3Array()
	var k := fposmod(0.26 + i * 0.618, 1.0)
	var bearing := i * 1.254 + 0.16 * sin(i * 2.3) + 0.47
	var outer := i >= 5
	if outer: bearing = (i - 5) * TAU / 3.0 + 0.83
	for j in 9:
		var t := j / 8.0
		var swell := pow(maxf(0.0, sin(PI * t)), 0.7)
		for c in 8:
			var q := TAU * c / 8.0
			var s := cos(q)
			var a := bearing + 0.92*t + s*(0.016 + 0.53*swell)
			var rib := sin(q) * (0.006 + 0.033 * swell)
			var r := 0.065 + (0.11 + 0.032*k)*swell + 0.028*t - rib
			var h := -0.215 + (0.55 + k*0.15)*t + 0.031*s*swell
			var pod := _ray(a) * r + Vector3(0.075 * t * t - 0.043, h, -0.047 * swell)
			if outer:
				# A squat second row cups the heel below the long spiralled clasps.
				pod += _ray(a) * (0.012 + 0.035 * swell + 0.037 * t)
				pod.y = -0.246 + (h + 0.235) * 0.59
			pod *= Vector3(1.38, 0.88, 1.38)
			var p := pod
			if stage == &"contact" or stage == &"burst":
				var pierce := stage == &"contact"
				folded.append(pod * (0.53 if pierce else 0.49) + Vector3.UP * 0.108)
				var tilt := Vector2(0.36 + 0.09*k, 0.055 + (0.11 + 0.035*k)*PI*cos(PI*t)).normalized()
				var span := 0.22 if pierce else 0.46
				p = _ray(bearing + 0.23*t + s*(0.012+span*swell)) * (0.048 + (0.36+0.09*k)*t - rib*tilt.y)
				p.y = 0.022 + (0.11+0.035*k)*swell + 0.055*t + rib*tilt.x + 0.018*s*s*swell
				if outer: p *= Vector3(0.71, 0.65, 0.71)
				if pierce: p *= Vector3(0.66, 0.84, 0.66)
			flesh.append(p)
	loom.solid(flesh, folded, 8, Part.SEPAL, k)


# A continuous fluted tube, not a disc painted on the flower. Travel up its
# exterior, over the notched rim and back DOWN to the narrow nectar well.
static func _nectary(loom: Loom) -> void:
	var flesh := PackedVector3Array()
	var profile := PackedVector2Array([Vector2(0.083,0.045), Vector2(0.13,0.17),
		Vector2(0.18,0.26), Vector2(0.208,0.292), Vector2(0.202,0.30),
		Vector2(0.184,0.282), Vector2(0.148,0.235), Vector2(0.09,0.14), Vector2(0.040,0.112)])
	for station in profile:
		var lip := smoothstep(0.15, 0.30, station.y)
		for c in 20:
			var a := TAU * c / 20.0
			var fold := cos(5.0*a + 0.8*lip + 0.47*sin(2.0*a))
			var p := _ray(a) * station.x * (1.0 + lip*(0.066*fold + 0.042*cos(a)))
			p.y = station.y + lip * (0.039*sin(a) + 0.016*fold - 0.029*pow(maxf(0.0,-fold),4.0))
			flesh.append(p)
	loom.solid(flesh, PackedVector3Array(), 20, Part.NECTARY, 0.5)


# Two taller standards, two reflexed wings and a low apron leave windows
# between the blades. Their ribs and hems are geometry on both faces.
static func _corolla(loom: Loom, i: int) -> void:
	var flesh := PackedVector3Array()
	var k := fposmod(0.12 + i * 0.618, 1.0)
	var bearing: float = [-0.13, 0.93, 2.12, 3.37, 4.77][i]
	var standard := i == 1 or i == 2
	var radial := _ray(bearing)
	var side := radial.cross(Vector3.UP)
	var rise := 0.43 if standard else (0.18 if i == 4 else 0.28)
	var reach := 0.55 + 0.10*k + (0.12 if i == 4 else 0.0)
	# Keep the 5/8 knuckle station for the rolled lip, not sixteen micro-spans.
	for j in 9:
		var t := j / 8.0
		var belly := pow(maxf(0.0, sin(PI*pow(t, 1.11))), 0.79)
		var turn := maxf(0.0, (t - 0.64) / 0.36)
		var r := 0.087 + reach*t - (0.042 + 0.045*k)*turn*turn
		var h := 0.081 + rise*sin(2.34*t) + (0.076 if standard else 0.0)*t - 0.106*turn*turn
		var dr := reach - (0.084 + 0.09*k)*turn/0.36
		var dh := rise*2.34*cos(2.34*t) + (0.076 if standard else 0.0) - 0.212*turn/0.36
		var face := (Vector3.UP*dr - radial*dh).normalized()
		var mid := radial*r + Vector3.UP*h + side*(0.042 + 0.031*k)*t*t
		var width := 0.006 + (0.135 + 0.043*k)*belly + 0.011*(1.0-t)
		for c in 12:
			var q := TAU*c/12.0
			var s := cos(q)
			var ridge := (0.038*s*s + 0.026*s*sin(3.4*t+i) - 0.018*exp(-18.0*s*s))*belly
			var hem := 0.014*sin(7.1*s + 4.3*t + i)*smoothstep(0.49,0.87,t)*s*s
			var thickness := 0.0035 + 0.017*(1.0-t)*belly
			flesh.append(mid + side*(s*width) + face*(ridge + hem + thickness*sin(q)))
	loom.solid(flesh, PackedVector3Array(), 12, Part.COROLLA, k, bearing)


# Frame-transported solid used for flattened soil buttresses and the crowned
# filaments. Non-circular sections keep root shoulders low to the hit plane.
static func _limb(loom: Loom, path: PackedVector3Array, widths: PackedFloat32Array, depth: float, part: int, k: float, sides: int) -> void:
	var flesh := PackedVector3Array()
	var right := (path[1] - path[0]).cross(Vector3.UP).normalized()
	if right.is_zero_approx(): right = Vector3.RIGHT
	for j in path.size():
		var tangent := (path[mini(j+1, path.size()-1)] - path[maxi(j-1, 0)]).normalized()
		right = right.slide(tangent).normalized()
		var up := right.cross(tangent)
		for c in sides:
			var a := TAU*c/sides
			var point := path[j] + widths[j] * (right*cos(a) + up*depth*sin(a))
			if part == Part.ROOT:
				var footprint := Vector2(point.x, point.z).limit_length(1.0)
				point.x = footprint.x
				point.z = footprint.y
			flesh.append(point)
	if part == Part.SILK or part == Part.ROOT:
		loom.solid(flesh, PackedVector3Array(), sides, part, k, 0.0, path)
	else:
		loom.solid(flesh, PackedVector3Array(), sides, part, k)


# The aril is a single leaf-thin, two-sided solid from heel to whisker. Three
# unequal lengths leave daylight between the flights even viewed end-on.
static func _silk(loom: Loom, i: int, shed: bool) -> void:
	var path := PackedVector3Array()
	var widths := PackedFloat32Array()
	var k := float(i) * 0.46
	var bearing := 0.64 + i*(3.32 if shed else 2.16)
	for j in 11:
		var t := j/10.0
		var bow := sin(PI*t)
		var reach := (0.11 + 0.26*bow + 0.02*t) if shed else (0.044 + (0.30+0.08*k)*bow + 0.21*t)
		var p := _ray(bearing + (0.96+1.3*k)*t + 0.66*bow) * reach
		p.y = (-0.09 + (1.42-0.81*k)*t) if shed else (-0.142 - (1.94-1.12*k)*t)
		if not shed: p += Vector3(-0.032, 0.0, -0.012)*(1.0-t)
		path.append(p)
		widths.append(0.002 + (1.0-t)*(0.027 + (0.12-0.033*k)*bow))
	_limb(loom, path, widths, 0.22, Part.SILK, k, 6)


static func _root(loom: Loom, i: int) -> void:
	var path := PackedVector3Array()
	var widths := PackedFloat32Array()
	var k := fposmod(0.10 + i*0.618, 1.0)
	var bearing := i * TAU/6.0 + 0.22*sin(3.9*i + 0.5)
	var reach := 1.0 if i == 0 or i == 3 else 0.81 + 0.18*k
	for j in 7:
		var t := j / 6.0
		var a := bearing + 0.14*sin(PI*t*2.0 + k)*t
		var p := _ray(a) * lerpf(0.022, reach, t)
		p.y = 0.005 + 0.047*(1.0-t) + 0.016*sin(PI*t)
		path.append(p)
		widths.append(0.003 + (0.076 + 0.016*cos(2.5*PI*t))*(1.0-t))
	_limb(loom, path, widths, 0.54, Part.ROOT, k, 6)
	var heel := path[3]
	var spur := _ray(bearing - 0.75)
	var tip := heel + spur * (0.15 + 0.12*k)
	tip.y = 0.0
	_limb(loom, PackedVector3Array([heel, heel + spur*0.095 - Vector3.UP*0.009, tip]), PackedFloat32Array([0.031, 0.018, 0.002]), 0.50, Part.ROOT, k, 4)


static func _stamen(loom: Loom, i: int) -> void:
	var k := fposmod(0.28 + 0.618*i, 1.0)
	var d := _ray(i*TAU/5.0 + 0.22)
	var toe := Vector3.UP*0.112 + d*0.034
	var neck := Vector3.UP*(0.28 + 0.10*k) + d*(0.08 + 0.032*k)
	var tip := neck + d*0.055 + d.cross(Vector3.UP)*0.031 + Vector3.UP*0.017
	var path := PackedVector3Array([toe, toe.lerp(neck, 0.48) - d*0.017, neck, neck.lerp(tip, 0.17), neck.lerp(tip, 0.52) + Vector3.UP*0.007, neck.lerp(tip, 0.83), tip])
	_limb(loom, path, PackedFloat32Array([0.010, 0.008, 0.007, 0.016, 0.022, 0.016, 0.005]), 0.83, Part.STAMEN, k, 6)
	if i % 2 == 0:
		var bead := tip - Vector3.UP*0.012
		_limb(loom, PackedVector3Array([bead, bead + Vector3.UP*0.007, bead + Vector3.UP*0.016]), PackedFloat32Array([0.002, 0.008, 0.003]), 0.84, Part.POLLEN, k, 4)
