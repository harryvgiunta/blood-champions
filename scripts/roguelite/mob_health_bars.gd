class_name MobHealthBars
extends CanvasLayer
## One thin bar over every hostile that has actually been hurt.
##
## A single Control keeps the draw commands for the last visible bars. Discover
## the wounded once per simulation step and project them on every drawn frame;
## replace the commands only when the visible result changes.

## Under the run's own plate (layer 7) and over the world.
const LAYER := 6
## How far a bar is drawn at all. Past this the body is a few pixels and the
## number would be unreadable anyway.
const MAX_DISTANCE := 70.0
const BAR_WIDTH := 34.0
const BAR_HEIGHT := 3.0
## The bar floats this far over the body's own chest point.
const HEAD_LIFT := 0.46
const FONT_SIZE := 11

const BACK := Color("241a20db")
const FRAME := Color("1b161bd9")
const FILL := Color("ce6552")
const ELITE := Color("ebbc70")
const INK := Color("eee2c9")
const OUTLINE := Color("23191ee8")

## Slots follow draw order, not mob identity. Reuse them as bodies leave the
## screen; nothing here can keep a dead or streamed-out body on the canvas.
class Bar:
	var at: Vector2
	var pair: Vector2
	var elite: bool
	var numbers: Vector2i
	var text: String
	var half_text_width := 0.0

var world = null
var director = null
var _canvas: Control
var _font: Font
var _bars: Array[Bar] = []
var _count := 0
var _wounded: Array[Node3D] = []
var _last_physics_frame := -1


func setup(world_node: Node3D, director_node) -> void:
	world = world_node
	director = director_node
	layer = LAYER
	# Sample after the world's idle camera and replica presentation, including
	# panel/camera transitions when the simulation itself is paused.
	process_priority = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	_font = ThemeDB.fallback_font
	_canvas = Control.new()
	_canvas.name = "HostileBars"
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_bars)
	add_child(_canvas)


func _process(_delta: float) -> void:
	if _canvas == null:
		return
	if not visible or not _canvas.is_visible_in_tree() or not is_instance_valid(world) \
			or world.guards.is_empty() or _panels_open():
		_clear_bars()
		return
	var camera := _camera()
	if camera == null:
		_clear_bars()
		return
	_sync_bars(camera)


func _clear_bars() -> void:
	_last_physics_frame = -1
	if _count > 0:
		_count = 0
		_canvas.queue_redraw()


func _sync_bars(camera: Camera3D) -> void:
	var count := 0
	var changed := false
	var eye := camera.global_position
	var screen := _canvas.get_viewport_rect().size
	var frame := Engine.get_physics_frames()
	var discover := frame != _last_physics_frame
	_last_physics_frame = frame
	var wounded := 0
	# The live combat index includes training opponents without putting them
	# in the wave count. Only project wounded bodies between physics steps.
	var candidates: Array = world.guards if discover else _wounded
	for mob in candidates:
		# A body this peer is not drawing gets no plate: a replica the host has
		# stopped naming, or one the culler has parked, keeps its last pose and its
		# last pool, and a bar over nothing is read as a mob that is still there.
		if not is_instance_valid(mob) or not mob is Node3D or mob.is_queued_for_deletion():
			continue
		var pair := _health_pair(mob)
		if pair.y <= 0.0 or pair.x >= pair.y:
			continue
		if discover:
			if wounded == _wounded.size():
				_wounded.append(mob)
			else:
				_wounded[wounded] = mob
			wounded += 1
		if not mob.is_visible_in_tree():
			continue
		var head := _head_point(mob)
		if camera.is_position_behind(head):
			continue
		if eye.distance_squared_to(head) > MAX_DISTANCE * MAX_DISTANCE:
			continue
		var at := camera.unproject_position(head)
		if at.x < BAR_WIDTH * 0.5 + 2.0 or at.x > screen.x - BAR_WIDTH * 0.5 - 2.0 \
				or at.y < FONT_SIZE + 7.0 or at.y > screen.y - BAR_HEIGHT - 2.0:
			continue
		if count == _bars.size():
			_bars.append(Bar.new())
		var bar := _bars[count]
		var elite := _elite(mob)
		if bar.at != at or bar.pair != pair or bar.elite != elite:
			changed = true
			bar.at = at
			bar.elite = elite
			if bar.pair != pair:
				bar.pair = pair
				var numbers := Vector2i(ceili(pair.x), ceili(pair.y))
				if bar.numbers != numbers:
					bar.numbers = numbers
					bar.text = "%d/%d" % [numbers.x, numbers.y]
					bar.half_text_width = 0.5 * _font.get_string_size(bar.text,
						HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
		count += 1
	if discover and wounded < _wounded.size():
		_wounded.resize(wounded)
	if changed or count != _count:
		_count = count
		_canvas.queue_redraw()


func _draw_bars() -> void:
	for index in _count:
		var bar := _bars[index]
		_draw_one(bar)


func _draw_one(bar: Bar) -> void:
	var half_width := bar.half_text_width
	if bar.at.x - half_width < 3.0 or bar.at.x + half_width > _canvas.get_viewport_rect().size.x - 3.0:
		return
	var left := bar.at.x - BAR_WIDTH * 0.5
	var top := bar.at.y
	_canvas.draw_rect(Rect2(left - 1.0, top - 1.0, BAR_WIDTH + 2.0, BAR_HEIGHT + 2.0), FRAME)
	_canvas.draw_rect(Rect2(left, top, BAR_WIDTH, BAR_HEIGHT), BACK)
	var share := clampf(bar.pair.x / bar.pair.y, 0.0, 1.0)
	_canvas.draw_rect(Rect2(left, top, BAR_WIDTH * share, BAR_HEIGHT),
		ELITE if bar.elite else FILL)
	# Centre even a boss's wider numbers on the wound instead of starting the
	# text box halfway across the bar (or clipping it to the bar's width).
	var baseline := Vector2(bar.at.x - half_width, top - 4.0)
	_canvas.draw_string_outline(_font, baseline, bar.text, HORIZONTAL_ALIGNMENT_LEFT,
		-1, FONT_SIZE, 2, OUTLINE)
	_canvas.draw_string(_font, baseline, bar.text, HORIZONTAL_ALIGNMENT_LEFT,
		-1, FONT_SIZE, INK)


## A body's pool as it stands. A mob of a family this plate does not know answers
## zero and is never drawn, instead of being guessed at.
func _health_pair(mob) -> Vector2:
	if mob.get("alive") == false:
		return Vector2.ZERO
	var current: Variant = mob.get("health")
	var pool: Variant = mob.get("max_health")
	if typeof(current) != TYPE_FLOAT and typeof(current) != TYPE_INT:
		return Vector2.ZERO
	if typeof(pool) != TYPE_FLOAT and typeof(pool) != TYPE_INT:
		return Vector2.ZERO
	return Vector2(maxf(0.0, float(current)), float(pool))


func _head_point(mob) -> Vector3:
	if mob.has_method("get_aim_position"):
		return (mob as Node3D).call("get_aim_position") + Vector3.UP * HEAD_LIFT
	return (mob as Node3D).global_position + Vector3(0.0, 2.2, 0.0)


func _elite(mob) -> bool:
	return mob.get("elite") == true or mob.get("boss") == true


func _panels_open() -> bool:
	var hud = world.get("roguelite_hud") if world != null else null
	if hud != null and hud.has_method("open_panels"):
		return bool(hud.call("open_panels"))
	return false


func _camera() -> Camera3D:
	var viewport := _canvas.get_viewport()
	if viewport == null:
		return null
	return viewport.get_camera_3d()
