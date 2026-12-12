extends RefCounted
## Shared immutable Blender tubes follow confirmed world-space projectile paths.
const Stock = preload("res://scripts/vfx/mesh_vfx_materials.gd")
const STREAK = Stock.TRAIL
const ROWS := 16
const WINDOW := 0.13
const AFTERIMAGE := 0.115
const IDLE_CAP := 16
# Overflow sheds only this layer, never a shaft or its skin.
const RACK_CAP := 96
const DRAW_DISTANCE := 110.0
enum Style { FAN, SHAFT, SPELL }
# Length and head half-width in metres. The shared shader sharpens the tail.
const CUTS := {
	"snap_shot": Vector2(4.8, 0.34),
	"twin_nock": Vector2(4.9, 0.36),
	"triple_volley": Vector2(4.7, 0.31),
	"barrage": Vector2(4.4, 0.34),
	"rain_of_ash": Vector2(4.8, 0.49),
	"skewer": Vector2(6.2, 0.50),
	"piercing_shot": Vector2(7.0, 0.40),
	"heron_flight": Vector2(5.3, 0.43),
	"belfry_bolt": Vector2(5.0, 0.39),
	"fireball": Vector2(4.0, 0.10),
	"cinder_lance": Vector2(5.0, 0.080),
	"bone_spear": Vector2(4.8, 0.090),
	"splinter_bolt": Vector2(4.5, 0.080),
	"grave_bloom": Vector2(3.1, 0.070),
	"orrery_seed": Vector2(4.3, 0.060),
	"thorn_lance": Vector2(6.6, 0.080), "sporeburst": Vector2(4.0, 0.11),
	"frost_shard": Vector2(7.0, 0.075), "winter_star": Vector2(4.9, 0.095),
	"sun_cinder": Vector2(5.2, 0.105), "blood_needle": Vector2(7.0, 0.065),
	"rime_fan": Vector2(5.0, 0.24), "briar_volley": Vector2(4.6, 0.25),
	"charge": Vector2(2.8, 0.22), "dash": Vector2(3.2, 0.19),
	"shield_charge": Vector2(2.8, 0.22), "silk_reprise": Vector2(2.4, 0.16),
	"lunge_thrust": Vector2(2.4, 0.14), "needle_rush": Vector2(2.0, 0.12),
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
	var _path := PackedVector3Array()
	var _paint: ShaderMaterial
	var _span: float
	var _width: float
	var _group: StringName
	var _fade := -1.0
	var _dirty := true

	func install(stock: ArrayMesh, paint: ShaderMaterial) -> void:
		_paint = paint
		mesh = stock
		material_override = paint
		_path.resize(ROWS)
		cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		top_level = true
		visibility_range_end = DRAW_DISTANCE
		process_priority = 1 # After the staff skin's render interpolation.
		hide()

	func open(ink: Color, mist: Color, style: Style, index: int, id: String) -> void:
		var cut: Vector2 = CUTS[id]
		var fan := style == Style.FAN
		var vane := float(posmod(index, 3)) - 1.0 if fan else 0.0
		_span = cut.x * (1.0 + 0.065 * vane)
		_width = cut.y * (1.0 + 0.075 * vane)
		_group = &"spell_flight_streak" if style == Style.SPELL else &"arrow_flight_streak"
		_paint.set_shader_parameter(&"mid_color", ink)
		_paint.set_shader_parameter(&"edge_color", mist.darkened(0.78))
		_paint.set_shader_parameter(&"energy_strength", (0.84 + 0.04 * vane) if fan else 0.96)
		_paint.set_shader_parameter(&"dissolve_progress", 0.0)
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
		if _fade >= 0.0: return
		if not linger: clear_history()
		_fade = AFTERIMAGE # Only confirmed spent air, never a new seat pose.

	func _process(delta: float) -> void:
		if _fade >= 0.0:
			_fade = maxf(0.0, _fade - delta)
			var elapsed := 1.0 - _fade / AFTERIMAGE
			_paint.set_shader_parameter(&"dissolve_progress", elapsed * elapsed * (3.0 - 2.0 * elapsed))
			if _fade <= 0.0 or points.size() < 2:
				hide()
				set_process(false)
				remove_from_group(_group)
				(get_parent() as Rack).retire(self)
				return
		if points.size() < 2 or not _dirty: return
		_upload_path()
		_dirty = false
		show()

	func _upload_path() -> void:
		var count := points.size()
		global_position = points[count - 1]
		var bounds := AABB(Vector3.ZERO, Vector3.ZERO)
		var length := 0.0
		for i in count:
			_path[i] = points[i] - global_position
			bounds = bounds.expand(_path[i])
			if i > 0: length += points[i - 1].distance_to(points[i])
		# Do not open a broad sleeve before the tip has left the hand.
		var half_width := minf(_width, length * 0.28)
		custom_aabb = bounds.grow(half_width)
		_paint.set_shader_parameter(&"path_points", _path)
		_paint.set_shader_parameter(&"path_count", count)
		_paint.set_shader_parameter(&"half_width", half_width)


# Title warms the same immutable tube and path program as a live projectile.
static func streak_mesh() -> ArrayMesh:
	return Stock.mesh("trail_tube")


static func streak_material() -> ShaderMaterial:
	var paint := Stock.material(Color("f29e43"), Stock.TRAIL)
	var path := PackedVector3Array()
	path.resize(ROWS)
	path[0] = Vector3(-0.8, 0.0, 0.0)
	path[1] = Vector3(0.8, 0.0, 0.0)
	paint.set_shader_parameter(&"path_points", path)
	paint.set_shader_parameter(&"path_count", 2)
	paint.set_shader_parameter(&"half_width", 0.17)
	paint.set_shader_parameter(&"tail_erosion", 0.65)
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
