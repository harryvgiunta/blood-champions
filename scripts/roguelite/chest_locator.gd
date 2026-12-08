extends Control
## A pocket compass, not another reticle. Every locally collectible chest gets
## a pip; the brass needle and distance take the soul to the nearest one. The
## actual in-reach verb still belongs to the world's G resolver (revive, stall
## and another player's chest can all take precedence).

const Ledger = preload("res://scripts/ui/ledger_theme.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const BRASS := Color("e2bb72")
const RIM := Color("96805b")
const DIAL := Vector2(34, 31)
const RADIUS := 18.0
const SECTORS := ["Ahead", "Ahead-right", "Right", "Behind-right", "Behind", "Behind-left", "Left", "Ahead-left"]

var _director
var _tracked: Array[Node3D] = []
var _plate := Ledger.iron_panel()
var _pips := PackedVector2Array()
var _count := 0
var _nearest := 0
var _bearing := ""
var metres := 0
var target_serial := 0


func setup(director) -> void:
	_director = director
	name = "ChestLocator"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	offset_left = -109
	offset_right = 109
	# Leave the top-center rail to the floor announcement (including a wrap).
	offset_top = 84
	offset_bottom = 146
	hide()
	director.chest_stood.connect(_track)
	# Normally the HUD is mounted in town. Also support mounting it in a
	# populated field without ever searching the scene tree for a chest.
	for prop in director._props:
		if Props.prop_kind(prop) == "chest":
			_track(prop)


func _track(prop: Node3D) -> void:
	_tracked.append(prop)
	_pips.resize(_tracked.size())
	prop.tree_exiting.connect(_forget.bind(prop), CONNECT_ONE_SHOT)


func _forget(prop: Node3D) -> void:
	_tracked.erase(prop)
	if _tracked.is_empty():
		clear_target()


func clear_target() -> void:
	target_serial = 0
	_count = 0
	hide()


func refresh(world, run, drafting: bool) -> void:
	if _tracked.is_empty():
		return
	if drafting or _director.is_preparing() or not is_instance_valid(_director.stage) or _director.stage.is_queued_for_deletion():
		clear_target()
		return
	if not is_instance_valid(world) or not is_instance_valid(world.controller) \
			or not world.controller.input_enabled or world._panel_open():
		clear_target()
		return
	var camera := get_viewport().get_camera_3d()
	if not is_instance_valid(camera) or not is_instance_valid(run) or not is_instance_valid(run.body) \
			or world.controller.active_body() != run.body or not run.body.alive or run.body.downed:
		clear_target()
		return
	locate(run.body.global_position, camera.global_basis, _director.local_peer())


func locate(at: Vector3, view: Basis, peer: int) -> void:
	# Use the camera's yaw, but the body's position, so a shoulder swap or
	# looking straight down doesn't flip the route behind the player.
	var right := Vector3(view.x.x, 0, view.x.z).normalized()
	var back := right.cross(Vector3.UP)
	var closest_sq := INF
	var nearest_delta := Vector3.ZERO
	var nearest_index := 0
	var serial := 0
	var count := 0
	var changed := false
	for prop in _tracked:
		if not _director.chest_available(prop, peer):
			continue
		var delta := prop.global_position - at
		var pip := Vector2(delta.dot(right), delta.dot(back))
		pip = pip.normalized().snapped(Vector2.ONE * 0.02) if pip.length_squared() > 0.0625 else Vector2.ZERO
		if _pips[count] != pip:
			_pips[count] = pip
			changed = true
		var squared := delta.length_squared()
		if squared < closest_sq:
			closest_sq = squared
			nearest_delta = delta
			nearest_index = count
			serial = int(prop.get_meta("serial"))
		count += 1
	if count == 0:
		clear_target()
		return
	var direction := _pips[nearest_index]
	var bearing := "Here"
	if direction != Vector2.ZERO:
		bearing = SECTORS[posmod(roundi(atan2(direction.x, -direction.y) / (PI / 4.0)), 8)]
	elif absf(nearest_delta.y) > 1.0:
		bearing = "Above" if nearest_delta.y > 0.0 else "Below"
	var distance := roundi(sqrt(closest_sq))
	if changed or not visible or count != _count or nearest_index != _nearest or distance != metres or bearing != _bearing:
		_count = count
		_nearest = nearest_index
		_bearing = bearing
		metres = distance
		queue_redraw()
	target_serial = serial
	show()


func _draw() -> void:
	if _count == 0:
		return
	draw_style_box(_plate, Rect2(Vector2.ZERO, size))
	draw_arc(DIAL, RADIUS, 0, TAU, 48, RIM, 1.5, true)
	draw_line(DIAL + Vector2.UP * (RADIUS + 2), DIAL + Vector2.UP * (RADIUS - 3), Ledger.BONE, 2, true)
	for i in _count:
		if i != _nearest:
			draw_circle(DIAL + _pips[i] * (RADIUS - 4), 2.5, Ledger.BONE_DIM, true, -1, true)
	var dir := _pips[_nearest]
	var tip := DIAL + dir * (RADIUS - 2)
	var wing := dir.orthogonal() * 4.0
	draw_line(DIAL, tip, BRASS, 2.5, true)
	draw_line(tip, tip - dir * 7 + wing, BRASS, 2.5, true)
	draw_line(tip, tip - dir * 7 - wing, BRASS, 2.5, true)
	draw_circle(DIAL, 2.5, BRASS, true, -1, true)
	var title := "Reward chest" if _count == 1 else "Nearest of %d chests" % _count
	draw_string(Ledger.FONT_DISPLAY, Vector2(62, 30), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Ledger.BONE)
	draw_string(Ledger.FONT_BODY, Vector2(62, 49), "%s  ·  %d m" % [_bearing, metres], HORIZONTAL_ALIGNMENT_LEFT, -1, 17, BRASS)
