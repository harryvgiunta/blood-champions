extends RefCounted
## A stock-mounted bell struck once. Only the split pressure shoes travel,
## and those ride the displayed quarrel, not the collision tip or an aim ray.
const Atelier = preload("res://scripts/vfx/atelier.gd")
const BRONZE = preload("res://scripts/vfx/schools/belfry_bolt.gdshader")
const SOOT := Color("242827")
const IRON := Color("46504b")
const PATINA := Color("397a73")
const BRASS := Color("b5834b")
const CUT := Color("f0d399")
const STOCK_LIFE := 0.46
const WAKE_LIFE := 0.78
const RECEIPT := &"belfry_wake_attached"

class Shoes extends MeshInstance3D:
	func stop() -> void:
		hide()
		queue_free()


static func cue(parent: Node3D, rig: Node3D, definition: Dictionary, cue_name: String,
		index: int, forward: Vector3, aim: Vector3) -> void:
	if definition.get("id") != "belfry_bolt" or cue_name != "shot" or index != 0: return
	if not is_instance_valid(parent) or not is_instance_valid(rig): return
	var line := forward.normalized()
	if not line.is_finite() or line.is_zero_approx(): line = -rig.global_basis.z.normalized()
	var tip := rig.global_position + Vector3.UP * 1.30 + line * 0.52
	if rig.has_method(&"get_arrow_origin"): tip = rig.call(&"get_arrow_origin")
	var seat := tip
	# The live stock and the sampled replica expose the same two endpoints.
	var bow := rig.get(&"active_bow") as Node3D
	if is_instance_valid(bow) and bow.has_method(&"get_nock_position"):
		seat = bow.call(&"get_nock_position")
	elif rig.has_method(&"get_nock_position"):
		seat = rig.call(&"get_nock_position")
	if aim.is_finite() and tip.distance_squared_to(aim) > 0.0001:
		line = tip.direction_to(aim)
	var up := Vector3.BACK if absf(line.y) > 0.99 else Vector3.UP
	var pose := Transform3D(Basis.looking_at(line, up), seat.lerp(tip, 0.26))
	var mark := Atelier.flash(parent, pose, Atelier.mesh(&"belfry_bolt/mouth", _mouth), _paint(), STOCK_LIFE)
	mark.custom_aabb = mark.mesh.get_aabb().grow(0.28)


static func flight(arrow: Node3D, id: String, index: int) -> void:
	if id != "belfry_bolt" or not is_instance_valid(arrow): return
	if arrow.has_meta(RECEIPT) or arrow.is_queued_for_deletion() or not arrow.get(&"flying"): return
	var tip := arrow.find_child("ArrowTip", true, false) as Node3D
	if tip == null:
		if not arrow.is_node_ready():
			var attach := flight.bind(arrow, id, index)
			if not arrow.ready.is_connected(attach): arrow.ready.connect(attach, CONNECT_ONE_SHOT)
		return
	arrow.set_meta(RECEIPT, true)
	var shoes := Shoes.new()
	shoes.name = &"BelfryCompressionShoes"
	shoes.mesh = Atelier.mesh(&"belfry_bolt/shoes", _shoes)
	shoes.custom_aabb = shoes.mesh.get_aabb().grow(0.16)
	shoes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := _paint()
	shoes.material_override = mat
	# The visual root is the nock. This follows the reconciled visual start
	# as well as the shaft's pitch, leaving its entire negative-Z length free.
	tip.get_parent().add_child(shoes)
	arrow.connect(&"flight_stopped", shoes.stop, CONNECT_ONE_SHOT)
	var clock := shoes.create_tween()
	clock.tween_property(mat, "shader_parameter/phase", 1.0, WAKE_LIFE)
	clock.tween_callback(shoes.stop)


static func _paint() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = BRONZE
	mat.set_shader_parameter(&"phase", 0.0)
	return mat


static func _polar(a: float, radius: float, z: float) -> Vector3:
	return Vector3(cos(a) * radius, sin(a) * radius, z)


# A foundry stave swept through two chords, not a lathed disc. Walk the
# section from heel down the exterior, across the bright lip, then up the
# recessed bore. The filed end at either side exposes the full section.
static func _stave(pen: Atelier.Pen, mid: float, half_width: float, profile: Array[Vector2],
		inks: Array[Color], skew: float, part: float) -> void:
	var tag := Vector2(part, mid)
	var left := PackedVector3Array()
	var ridge := PackedVector3Array()
	var right := PackedVector3Array()
	for p in profile:
		left.append(_polar(mid - half_width, p.x, p.y + skew))
		ridge.append(_polar(mid, p.x * 1.025, p.y))
		right.append(_polar(mid + half_width, p.x, p.y - skew))
	for k in profile.size():
		var n := (k + 1) % profile.size()
		pen.quad(left[k], left[n], ridge[n], ridge[k], inks[k], tag)
		pen.quad(ridge[k], ridge[n], right[n], right[k], inks[k].darkened(0.085), tag)
	# The section can be concave: join paired outer/inner stations rather
	# than fan triangles across the hollow under the turned lip.
	for k in range(profile.size() / 2 - 1):
		var j := profile.size() - 1 - k
		pen.quad(left[k], left[j], left[j - 1], left[k + 1], CUT, tag)
		pen.quad(right[k], right[k + 1], right[j - 1], right[j], PATINA, tag)


static func _mouth(pen: Atelier.Pen) -> void:
	# Bottom stave missing: a rail keyway rather than a halo. The square
	# mounting lugs sit athwart the stock, behind the outward-swinging mouth.
	for i in 8:
		if i == 6: continue
		var a := i * TAU / 8.0
		var nick := 0.014 if i % 2 == 0 else -0.009
		var profile: Array[Vector2] = [Vector2(0.110, 0.11), Vector2(0.126, 0.012),
			Vector2(0.190 + nick, -0.102), Vector2(0.204 + nick, -0.118),
			Vector2(0.167 + nick, -0.130), Vector2(0.153 + nick, -0.099),
			Vector2(0.097, 0.012), Vector2(0.080, 0.11)]
		var inks: Array[Color] = [PATINA, BRASS if i % 2 == 0 else CUT.darkened(0.13), BRASS, CUT,
			PATINA, BRASS.darkened(0.22), SOOT, CUT]
		_stave(pen, a, 0.349 - 0.013 * (i % 3), profile, inks, nick, 1.0)
	for side in [-1.0, 1.0]:
		var rings: Array[PackedVector3Array] = []
		for p: Vector3 in [Vector3(0.07, 0.065, 0.061), Vector3(0.23, 0.048, 0.049),
				Vector3(0.26, 0.030, 0.035)]:
			var c := Vector3(side * p.x, -0.046, 0.080)
			rings.append(PackedVector3Array([c + Vector3(0, p.y, 0), c + Vector3(0, 0, -p.z),
				c - Vector3(0, p.y, 0), c + Vector3(0, 0, p.z)]))
		pen.loft(rings, BRASS.darkened(0.25))
	_clapper(pen)


static func _clapper(pen: Atelier.Pen) -> void:
	# Alternating raised lands and deep flutes. A short blunt octagonal head
	# steps back to a narrow shank; the bore can be seen around it from either end.
	var stations := [Vector2(0.029, 0.144), Vector2(0.034, 0.020), Vector2(0.074, -0.051),
		Vector2(0.069, -0.092), Vector2(0.043, -0.114)]
	var tag := Vector2(2.0, 0.0)
	for i in 16:
		var a := float(i) * TAU / 16.0
		var b := float(i + 1) * TAU / 16.0
		var ra := 1.0 if i % 2 == 0 else 0.72
		var rb := 1.72 - ra
		for j in range(stations.size() - 1):
			var p: Vector2 = stations[j]
			var q: Vector2 = stations[j + 1]
			var land := IRON if j != 2 else PATINA.darkened(0.27)
			pen.quad(_polar(a, ra*p.x, p.y), _polar(a, ra*q.x, q.y), _polar(b, rb*q.x, q.y),
				_polar(b, rb*p.x, p.y), land if i % 2 == 0 else SOOT, tag)
		for end in [0, stations.size() - 1]:
			var p: Vector2 = stations[end]
			var va := _polar(a, ra*p.x, p.y)
			var vb := _polar(b, rb*p.x, p.y)
			pen.tri(Vector3.BACK * p.y, va if end == 0 else vb, vb if end == 0 else va, IRON, tag)


static func _shoes(pen: Atelier.Pen) -> void:
	# Three broken, flattened-square dies. The leading one is tight on the
	# nock, the last is already coming apart. Saw cuts leave four sight gaps.
	for row in 3:
		var r := 0.079 + row * 0.042
		var z := 0.050 + row * 0.208
		for i in 4:
			var a := PI * (0.25 + 0.50 * i) + 0.085 * row
			var profile: Array[Vector2] = [Vector2(r - 0.005, z + 0.051), Vector2(r + 0.027, z + 0.012),
				Vector2(r + 0.020, z - 0.019), Vector2(r - 0.006, z - 0.022),
				Vector2(r - 0.012, z + 0.014), Vector2(r - 0.017, z + 0.052)]
			# The wake points aft (+Z), so wear catches on the rear land.
			var inks: Array[Color] = [CUT if i % 2 == 0 else BRASS, PATINA, CUT, SOOT, IRON, BRASS]
			_stave(pen, a, 0.57 - 0.065 * row, profile, inks, 0.011, 3.0 + row)
