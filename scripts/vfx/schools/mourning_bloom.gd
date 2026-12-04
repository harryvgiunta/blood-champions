extends RefCounted
## A night-blooming capsule. One indexed, opaque surface per cue; the opened
## and furled solids carry their own positions AND normals for the GPU morph.
const HUSK_SHADER := preload("res://scripts/vfx/schools/mourning_bloom.gdshader")
const STAGES := [&"gather", &"release", &"flight", &"contact", &"burst"]
enum Part { COROLLA, SEPAL, KERNEL, ROOT, STAMEN, POLLEN }
static var _meshes: Dictionary = {}
static var _flight_skin: ShaderMaterial


static func dress(node: MeshInstance3D, stage: StringName) -> Array[ShaderMaterial]:
	var driven: Array[ShaderMaterial] = []
	var mode := STAGES.find(stage)
	if mode < 0:
		return driven
	var key := &"flight" if stage == &"gather" else stage
	if not _meshes.has(key):
		_meshes[key] = _build(key)
	node.mesh = _meshes[key]
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Local bounds include recoil, lagging bracts and gravity on wall impacts.
	node.custom_aabb = AABB(Vector3(-1.05, -0.24, -1.05), Vector3(2.1, 1.16, 2.1)) if stage == &"burst" else AABB(Vector3(-0.66, -0.63, -0.66), Vector3(1.32, 1.44, 1.32))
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

	func solid(open: PackedVector3Array, folded: PackedVector3Array, sides: int, part: int, k: float) -> void:
		var start := count
		var rows := floori(float(open.size()) / sides)
		var morph := not folded.is_empty()
		for r in rows:
			for c in sides:
				var i := r * sides + c
				var n := _normal(open, r, c, rows, sides)
				var nf := _normal(folded, r, c, rows, sides) if morph else n
				var f := folded[i] if morph else open[i]
				var angle := TAU * c / sides
				st.set_uv(Vector2(float(r) / (rows - 1), cos(angle)))
				st.set_uv2(Vector2(k, part))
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
			for i in 8: _sepal(loom, i, stage)
		&"release":
			for i in range(5, 8): _sepal(loom, i, stage)
		&"contact":
			# Only a pinched pair of scales left in the puncture, no blast footprint.
			for i in 2: _sepal(loom, i, stage)
		&"burst":
			for i in 6: _root(loom, i)
			_kernel(loom, true)
			for i in 8: _sepal(loom, i, stage)
			for i in 5: _corolla(loom, i)
			for i in 7: _stamen(loom, i)
	return loom.st.commit()


# A bilaterally crooked stone inside the fleshy valves. A conspicuous heel on
# one side and the pale attachment scar on the blunt end read during its roll.
static func _kernel(loom: Loom, planted: bool) -> void:
	var flesh := PackedVector3Array()
	var folded := PackedVector3Array()
	for j in 13:
		var t := j / 12.0
		var waist := pow(maxf(0.0, sin(PI * pow(t, 0.81))), 0.61)
		for c in 20:
			var a := TAU * c / 20.0
			var rad := (0.007 + (0.173 + 0.037 * cos(a + 0.6) + 0.024 * cos(a * 3.0 - t * 1.5)) * waist)
			var p := _ray(a) * rad + Vector3(0.11 * t * t - 0.045, -0.21 + 0.61 * t, -0.035 * waist)
			if planted:
				folded.append(p * 0.30 + Vector3.UP * 0.06)
				p = Vector3(p.x * 0.83, (p.y + 0.21) * 0.25, p.z * 0.83)
			flesh.append(p)
	loom.solid(flesh, folded, 20, Part.KERNEL, 0.30)


# Waxy sepals spiral over the seed's belly. A long spoon on one flank and a
# short opposing clasp break the symmetry when seen down the flight axis.
static func _sepal(loom: Loom, i: int, stage: StringName) -> void:
	var flesh := PackedVector3Array()
	var folded := PackedVector3Array()
	var k := fposmod(0.26 + i * 0.618, 1.0)
	var bearing := i * 1.254 + 0.16 * sin(i * 2.3) + 0.47
	var outer := i >= 5
	if outer: bearing = (i - 5) * TAU / 3.0 + 0.83
	for j in 13:
		var t := j / 12.0
		var swell := pow(maxf(0.0, sin(PI * t)), 0.7)
		for c in 12:
			var q := TAU * c / 12.0
			var s := cos(q)
			var a := bearing + 0.78 * t + s * (0.06 + 0.76 * swell)
			var rib := sin(q) * (0.006 + 0.033 * swell)
			var r := 0.06 + (0.14 + 0.045 * k) * swell + 0.064 * t - rib
			var h := -0.235 + (0.43 + k * 0.17) * t + 0.045 * s * swell
			var pod := _ray(a) * r + Vector3(0.075 * t * t - 0.043, h, -0.047 * swell)
			if outer:
				# A squat second row cups the heel below the long spiralled clasps.
				pod += _ray(a) * (0.012 + 0.035 * swell + 0.037 * t)
				pod.y = -0.246 + (h + 0.235) * 0.59
			var p := pod
			match stage:
				&"release":
					folded.append(pod)
					var tilt := Vector2(0.26 + 0.09*PI*cos(PI*t), -0.20 - 0.10*k + 0.075*PI*cos(PI*t)).normalized()
					p = _ray(a - 0.40*t) * (0.12 + 0.26*t + 0.09*swell - rib*tilt.y)
					p.y = 0.05 - (0.20 + 0.10*k)*t + 0.075*swell + rib*tilt.x
				&"contact", &"burst":
					var pierce := stage == &"contact"
					folded.append(pod * (0.48 if pierce else 0.31) + Vector3.UP * (0.085 if pierce else 0.064))
					var tilt := Vector2(0.31 + 0.09*k, 0.17 + (0.22 + 0.07*k)*PI*cos(PI*t)).normalized()
					p = _ray(a - 0.6*t) * (0.055 + (0.31 + 0.09*k)*t - rib*tilt.y)
					p.y = 0.02 + (0.22 + 0.07*k)*swell + 0.17*t + rib*tilt.x + 0.036*s*s*swell
					if outer: p *= Vector3(0.71, 0.65, 0.71)
					if pierce: p *= Vector3(0.52, 1.25, 0.52)
			flesh.append(p)
	loom.solid(flesh, folded, 12, Part.SEPAL, k)


# Each lobe is a thick sector of the trumpet. The bowl is almost vertical at
# its foot, bends out at the mouth and rolls back and DOWN under the lip.
# Angular overlap follows the narrowing claw instead of stacking flat fans.
static func _corolla(loom: Loom, i: int) -> void:
	var flesh := PackedVector3Array()
	var folded := PackedVector3Array()
	var k := fposmod(0.12 + i * 0.618, 1.0)
	var bearing := i * TAU / 5.0 + 0.14 * sin(i * 2.25)
	var frilled := i == 1 or i == 3
	var sides := 32 if frilled else 20
	var spans := 23 if frilled else 18
	for j in spans + 1:
		var t := float(j) / spans
		var waist := sin(PI*t)
		var bowl := 0.075 + (0.65 + 0.10*k) * pow(t, 1.71)
		var crest := 0.058 + (0.63 + 0.14*k) * sin(t * PI * 0.736)
		# Section normal swings from inward at the throat to outward at the turned hem.
		var slope := lerpf(-1.47, 1.03, smoothstep(0.21, 0.99, t))
		for c in sides:
			var q := TAU * c / sides
			var s := cos(q)
			var flank := sin(q)
			# One shoulder rolls before the other; the lip keeps a blunt bitten
			# end instead of drawing every blade to the same pinched point.
			var roll := smoothstep(0.69 + 0.08*k - 0.08*s*cos(i+0.3), 1.0, t)
			var radius := bowl - (0.105 + 0.14*k + 0.042*s)*roll*roll
			var height := crest - (0.080 + 0.15*k - 0.044*s)*roll
			var a := bearing + 0.39*t + 0.22*t*t + s * (0.74 + 0.10*waist - 0.65*roll)
			var thick := flank * (0.011 + 0.022*waist + 0.011*sin(PI*roll))
			var lip := smoothstep(0.28, 0.76, t)
			var r := radius + thick * sin(slope) + s * (0.014 + 0.036*lip)
			var h := height + thick * cos(slope) + lip * (0.080*s*s + 0.044*s*sin(i+0.7))
			# The outer two falls carry a puckered frill. Displace the flesh on
			# both faces together so the bites appear in the silhouette, not ink.
			if frilled:
				var hem := smoothstep(0.51, 0.91, t) * (0.26 + 0.74*absf(s))
				var fold := sin(10.6*s + 7.0*t + i + 0.85*sin(4.8*s - 8.0*t))
				var scallop := hem * (0.036*fold + 0.011*sin(21.2*s + 11.4*t + k))
				h += scallop
				r += 0.71*scallop
			var pleat := exp(-16.0*pow(s - 0.22*sin(2.9*t+i), 2.0)) * (0.030+0.013*k)*waist
			h += pleat*cos(slope)
			r += pleat*sin(slope)
			flesh.append(_ray(a)*r + Vector3(0.056*t, h, -0.034*t*t))
			var furled := _ray(bearing + t*0.91 + s*(0.23+0.51*waist)) * (0.022 + waist*0.041 + 0.007*t + s*0.003 - flank*0.009)
			furled.y = 0.033 + (0.155 + 0.021*k)*t + 0.006*s*waist
			folded.append(furled)
	loom.solid(flesh, folded, sides, Part.COROLLA, k)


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
			flesh.append(path[j] + widths[j] * (right*cos(a) + up*depth*sin(a)))
	loom.solid(flesh, PackedVector3Array(), sides, part, k)


static func _root(loom: Loom, i: int) -> void:
	var path := PackedVector3Array()
	var widths := PackedFloat32Array()
	var k := fposmod(0.10 + i*0.618, 1.0)
	var bearing := i * TAU/6.0 + 0.22*sin(3.9*i + 0.5)
	var reach := 1.0 if i == 0 or i == 3 else 0.81 + 0.18*k
	for j in 11:
		var t := j / 10.0
		var a := bearing + 0.30*sin(PI*t*2.0 + k)*t
		var p := _ray(a) * lerpf(0.022, reach, t)
		p.y = 0.015 + 0.06*(1.0-t) + 0.055*pow(sin(PI*t), 2.0) - 0.015*t*t
		path.append(p)
		widths.append(0.006 + (0.105 + 0.024*sin(2.5*PI*t))*(1.0-t))
	_limb(loom, path, widths, 0.59, Part.ROOT, k, 8)
	var heel := path[5]
	var spur := _ray(bearing - 0.75)
	var tip := heel + spur * (0.15 + 0.12*k)
	tip.y = 0.0
	_limb(loom, PackedVector3Array([heel, heel + spur*0.095, tip]), PackedFloat32Array([0.046, 0.037, 0.004]), 0.68, Part.ROOT, k, 7)


static func _stamen(loom: Loom, i: int) -> void:
	var k := fposmod(0.28 + 0.618*i, 1.0)
	var d := _ray(i*2.4 + 0.24)
	var toe := Vector3.UP * 0.11 + d*0.043
	var neck := Vector3.UP * (0.30 + 0.16*k) + d*(0.081 + 0.055*k) + Vector3.RIGHT*0.021
	var tip := neck + d*0.048 + Vector3.UP*0.077
	var path := PackedVector3Array([toe, toe.lerp(neck, 0.48) - d*0.018, neck, neck.lerp(tip, 0.28), neck.lerp(tip, 0.73), tip])
	_limb(loom, path, PackedFloat32Array([0.023, 0.014, 0.016, 0.039, 0.034, 0.009]), 0.69, Part.STAMEN, k, 9)
	if i % 2 == 0:
		# Ripe grains initially hang just below the sacs; release under world gravity.
		var bead := tip + d*0.016 - Vector3.UP*0.047
		_limb(loom, PackedVector3Array([bead, bead + Vector3.UP*0.018, bead + Vector3.UP*0.043]), PackedFloat32Array([0.003, 0.014, 0.006]), 0.82, Part.POLLEN, k, 8)
