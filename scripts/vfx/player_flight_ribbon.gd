extends RefCounted
## One camera-facing strip per flying skill projectile. The narrow strokes and
## rolling vapour share the same submitted cross-sections and depth test.
const STREAK = preload("res://scripts/vfx/arrow_streak.gdshader")
const ROWS := 16
const WINDOW := 0.13
const AFTERIMAGE := 0.115
const IDLE_CAP := 16
# Allow several overlapping eight-shaft fans and their fading afterimages
# in one container. Overflow sheds only this layer, never a shaft or its skin.
const RACK_CAP := 96
const SMOKE = preload("res://assets/vfx/soft_smoke.res")
const DRAW_DISTANCE := 110.0
enum Style { FAN, SHAFT, SPELL }
# See arrow_streak.gdshader. Width is the available half-width of the air,
# not the solid tracer width; the shader cuts fine strokes out of this strip.
enum Nib { SLIP, BRAID, PENNON, VOLCANIC, AUGER, RAIL, FEATHER, FURNACE, NEEDLES, SPORES, ORBITS, FILAMENT, POWDER }
# Length in metres, half-width in metres, vapour density, brush cut.
const CUTS := {
	"snap_shot": Vector4(4.8, 0.34, 0.48, Nib.SLIP),
	"twin_nock": Vector4(4.9, 0.36, 0.49, Nib.BRAID),
	"triple_volley": Vector4(4.7, 0.31, 0.42, Nib.PENNON),
	"barrage": Vector4(4.4, 0.34, 0.49, Nib.NEEDLES),
	"rain_of_ash": Vector4(4.8, 0.49, 0.92, Nib.VOLCANIC),
	"skewer": Vector4(6.2, 0.50, 0.58, Nib.AUGER),
	"piercing_shot": Vector4(7.0, 0.40, 0.52, Nib.RAIL),
	"heron_flight": Vector4(5.3, 0.43, 0.58, Nib.FEATHER),
	"belfry_bolt": Vector4(5.0, 0.39, 0.88, Nib.POWDER),
	"fireball": Vector4(4.0, 0.49, 0.92, Nib.FURNACE),
	"cinder_lance": Vector4(5.0, 0.080, 0.0, Nib.FILAMENT),
	"bone_spear": Vector4(4.8, 0.28, 0.69, Nib.FEATHER),
	"splinter_bolt": Vector4(4.5, 0.15, 0.36, Nib.NEEDLES),
	"grave_bloom": Vector4(3.1, 0.48, 0.90, Nib.SPORES),
	"orrery_seed": Vector4(4.3, 0.32, 0.54, Nib.ORBITS),
	"thorn_lance": Vector4(6.6, 0.28, 0.44, Nib.AUGER),
	"sporeburst": Vector4(4.0, 0.48, 0.95, Nib.SPORES),
	"frost_shard": Vector4(7.0, 0.31, 0.53, Nib.RAIL),
	"winter_star": Vector4(4.9, 0.44, 0.75, Nib.ORBITS),
	"sun_cinder": Vector4(5.2, 0.42, 0.76, Nib.FURNACE),
	"blood_needle": Vector4(7.0, 0.25, 0.48, Nib.NEEDLES),
	"rime_fan": Vector4(5.0, 0.28, 0.56, Nib.FEATHER),
	"briar_volley": Vector4(4.6, 0.31, 0.44, Nib.BRAID),
}


# The projectile container owns its spent air. A stuck shaft can reparent
# under a running body; a floor can leave with a hundred shafts still aloft.
class Rack extends Node:
	var idle: Array[Streak] = []

	func retire(trail: Streak) -> void:
		if idle.size() < IDLE_CAP:
			idle.append(trail)
		else:
			trail.queue_free()


class Streak extends MeshInstance3D:
	var points := PackedVector3Array()
	var _times := PackedFloat32Array()
	var _arcs := PackedFloat32Array()
	var _vertices := PackedVector3Array()
	var _stream: ArrayMesh
	var _paint: ShaderMaterial
	var _span: float
	var _width: float
	var _strength: float
	var _group: StringName
	var _fade := -1.0
	var _dirty := true
	var _last_eye := Vector3.INF

	func install(stream: ArrayMesh, paint: ShaderMaterial) -> void:
		_stream = stream
		_paint = paint
		mesh = stream
		material_override = paint
		_vertices.resize(ROWS * 2)
		cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		top_level = true
		# Vertices are relative to the newest sample, never the arena origin.
		custom_aabb = AABB(Vector3.ONE * -7.5, Vector3.ONE * 15.0)
		process_priority = 1 # After the staff skin's render interpolation.

	func open(ink: Color, mist: Color, style: Style, index: int, id: String) -> void:
		var cut: Vector4 = CUTS[id]
		var fan := style == Style.FAN
		var vane := float(posmod(index, 3)) - 1.0 if fan else 0.0
		_span = cut.x * (1.0 + 0.065 * vane)
		_width = cut.y * (1.0 + 0.075 * vane)
		_strength = (0.84 + 0.04 * vane) if fan else 0.96
		_group = &"spell_flight_streak" if style == Style.SPELL else &"arrow_flight_streak"
		_paint.set_shader_parameter(&"pigment", ink)
		_paint.set_shader_parameter(&"mist", mist)
		_paint.set_shader_parameter(&"mist_gain", cut.z)
		_paint.set_shader_parameter(&"nib", int(cut.w))
		_paint.set_shader_parameter(&"pattern", float(posmod(index, 8)) * 0.37)
		_paint.set_shader_parameter(&"strength", _strength)
		clear_history()
		_fade = -1.0
		add_to_group(_group)
		set_process(true)

	func clear_history() -> void:
		points.clear()
		_times.clear()
		_arcs.clear()
		hide()
		_dirty = true

	func sample(at: Vector3, age: float) -> void:
		var arc := 0.0
		if not points.is_empty():
			var distance := points[-1].distance_to(at)
			if distance < 0.001: return
			arc = _arcs[-1] + distance
		points.append(at)
		_arcs.append(arc)
		_times.append(age)
		# Clip BETWEEN receipts: a fast shaft does not lose metres in one pop.
		while points.size() > 2 and (points.size() > ROWS or _arcs[1] <= arc - _span or _times[1] <= age - WINDOW):
			points.remove_at(0)
			_arcs.remove_at(0)
			_times.remove_at(0)
		if points.size() > 1:
			var t := maxf((arc - _span - _arcs[0]) / maxf(_arcs[1] - _arcs[0], 0.00001),
				(age - WINDOW - _times[0]) / maxf(_times[1] - _times[0], 0.00001))
			if t > 0.0:
				t = minf(1.0, t)
				points[0] = points[0].lerp(points[1], t)
				_arcs[0] = lerpf(_arcs[0], _arcs[1], t)
				_times[0] = lerpf(_times[0], _times[1], t)
		_dirty = true

	# Staff missiles travel straight between turns. Use the drawn tip (not
	# the next physics position); there is no curve or pre-turn chord to fit.
	func straight_leg(start: Vector3, tip: Vector3, speed: float) -> void:
		var tail := tip.move_toward(start, minf(_span, speed * 0.24))
		if tail.distance_squared_to(tip) < 0.000001:
			clear_history()
			return
		if points.size() == 2 and points[0] == tail and points[1] == tip: return
		if points.size() != 2: points.resize(2)
		points[0] = tail
		points[1] = tip
		_dirty = true

	func finish(linger := true) -> void:
		if not linger: clear_history()
		_fade = AFTERIMAGE # Keep only confirmed spent air, never a new seat pose.

	func _process(delta: float) -> void:
		if _fade >= 0.0:
			_fade -= delta
			if _fade <= 0.0 or points.size() < 2:
				hide()
				set_process(false)
				remove_from_group(_group)
				(get_parent() as Rack).retire(self)
				return
			_paint.set_shader_parameter(&"strength", _strength * smoothstep(0.0, AFTERIMAGE, _fade))
		if points.size() < 2: return
		var eye := get_viewport().get_camera_3d()
		if eye == null or eye.global_position.distance_squared_to(points[-1]) > DRAW_DISTANCE * DRAW_DISTANCE:
			hide()
			return
		if _dirty or not visible or not _last_eye.is_equal_approx(eye.global_position):
			_draw(eye)
			_last_eye = eye.global_position
			_dirty = false
			show()

	func _draw(eye: Camera3D) -> void:
		var last := points.size() - 1
		global_position = points[last]
		var origin := global_position
		var eye_pos := eye.global_position
		var half_width := _width * clampf(eye_pos.distance_to(origin) / 19.0, 0.85, 1.65)
		# Don't open a metre-wide sleeve while the tip is still at the nock.
		var length := _arcs[-1] - _arcs[0] if _arcs.size() == points.size() else points[0].distance_to(origin)
		half_width = minf(half_width, length * 0.28)
		var prior_side := Vector3.ZERO
		var start_row := 0
		# The fixed strip spends its spare rows INSIDE spans, never rounding
		# away a corner. One small vertex upload; no new surface or material.
		for i in last:
			var end_row := roundi(float(i + 1) * (ROWS - 1) / last)
			var chord := points[i + 1] - points[i]
			for row in range(start_row if i == 0 else start_row + 1, end_row + 1):
				var along := float(row - start_row) / (end_row - start_row)
				var centre := points[i] + along * chord
				var tangent := chord
				if row == end_row and i + 1 < last:
					var bisector := chord.normalized() + points[i + 1].direction_to(points[i + 2])
					if not bisector.is_zero_approx(): tangent = bisector
				var side := tangent.cross(eye_pos - centre).normalized()
				if side.is_zero_approx(): side = eye.global_basis.x
				if side.dot(prior_side) < 0.0: side = -side
				prior_side = side
				var u := float(row) / (ROWS - 1)
				# Open in the spent air; taper down to the head so the mounted
				# sculpture leads the shaft instead of sitting in a white cloud.
				var edge := side * half_width * (0.52 + 0.48 * smoothstep(0.0, 0.22, u)) * (1.0 - 0.48 * smoothstep(0.68, 1.0, u))
				_vertices[row * 2] = (centre - origin) - edge
				_vertices[row * 2 + 1] = (centre - origin) + edge
			start_row = end_row
		_stream.surface_update_vertex_region(0, 0, _vertices.to_byte_array())


# Title draws this very layout/program before the first paid cast. Unlike
# the runtime upload this resting swatch has a silhouette in its own right.
static func streak_mesh() -> ArrayMesh:
	var pos := PackedVector3Array()
	var uv := PackedVector2Array()
	for i in ROWS:
		var u := float(i) / (ROWS - 1)
		for lane in 2:
			pos.append(Vector3(u * 1.6 - 0.8, (float(lane) - 0.5) * 0.16, 0.0))
			uv.append(Vector2(lane, u))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_TEX_UV] = uv
	var stream := ArrayMesh.new()
	stream.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLE_STRIP, arrays, [], {}, Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE)
	return stream


static func streak_material() -> ShaderMaterial:
	var paint := ShaderMaterial.new()
	paint.shader = STREAK
	paint.set_shader_parameter(&"smoke", SMOKE)
	return paint


static func take(parent: Node, ink: Color, mist: Color, style: Style, index: int, id: String) -> Streak:
	if DisplayServer.get_name() == "headless" or not parent.is_inside_tree(): return null
	var rack := parent.get_node_or_null(^"FlightRibbonRack") as Rack
	if rack == null:
		rack = Rack.new()
		rack.name = &"FlightRibbonRack"
		parent.add_child(rack)
	var trail: Streak
	if rack.idle.is_empty():
		if rack.get_child_count() >= RACK_CAP: return null
		trail = Streak.new()
		trail.install(streak_mesh(), streak_material())
		rack.add_child(trail)
	else:
		trail = rack.idle.pop_back()
	trail.open(ink, mist, style, index, id)
	return trail
