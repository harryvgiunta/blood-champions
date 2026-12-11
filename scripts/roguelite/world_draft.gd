extends Node3D
## The local peer's hand of offers. Built under the chest's stage, not under a
## camera or a CanvasLayer. A spent chest can disappear while its pick lifts.

signal selected(index: int)
signal left

const Offer = preload("res://scripts/roguelite/world_draft_offer.gd")
const Chest = preload("res://scripts/roguelite/chest_visual.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const PointerGate = preload("res://scripts/pointer_gate.gd")
const REVEAL := 0.42
const STAGGER := 0.046
const COLUMNS := 3
const STEP := Vector2(1.72, 1.30)
const CAPTION_HEIGHT := 1.43
const DISPLAY_SCALE := 0.86
const PAD_TURN_RATE := 2.3 # radians/second at full deflection
const PAD_DEADZONE := 0.17
const SIGHT_POINTS := [Vector2.ZERO, Vector2(-0.38, 0.32), Vector2(0.38, 0.32), Vector2(0.38, -0.32), Vector2(-0.38, -0.32)]

var serial: int
var exhibits: Array[Offer] = []
var highlighted := -1
var pending := false
var _source: Node3D
var _actor: Node3D
var _director
var _age := 0.0
var _lid_height := 0.0
var _pressed := -1
var _closing := false
var _pressed_with := &""
var _stand := Transform3D.IDENTITY
var _stick := Vector2.ZERO
var _pad := -1
var _chosen := -1
var _caption := Transform3D.IDENTITY
var _kind: String
var _tier: String
var _cover := PhysicsRayQueryParameters3D.new()


func build(director, source: Node3D, actor: Node3D, offers: Array, kind: String, tier: String) -> void:
	_director = director
	serial = int(source.get_meta("serial"))
	_source = source
	_actor = actor
	_kind = kind
	_tier = tier
	_cover.collision_mask = 1 | 2 | 4 # scenery and bodies; no triggers or prop colliders
	var model := source.get_node_or_null("Model") as Chest
	_lid_height = float(Chest.TOPS.get(Props.payload_of(source).get("style", "chest"), 0.91))
	if model != null:
		model.show_draft(true)
	# Lay out the hand ONCE, across the far rim as seen by its opener. Leaving
	# the centre beyond the rim matters at point blank: the shoulder ray orbits
	# the body, and can never point straight through its own pivot.
	var toward := actor.global_position - source.global_position
	toward.y = 0.0
	if toward.length_squared() < 0.01:
		toward = -director.world.controller.view_forward()
	toward = toward.normalized()
	_stand = Transform3D(Basis(Vector3.UP.cross(toward), Vector3.UP, toward),
		source.global_position - toward * 1.0 + Vector3.UP * (_lid_height + 1.48))
	var pads := Input.get_connected_joypads()
	if not pads.is_empty():
		_pad = pads[0]
		_stick = Vector2(Input.get_joy_axis(_pad, JOY_AXIS_RIGHT_X), Input.get_joy_axis(_pad, JOY_AXIS_RIGHT_Y))
	Input.joy_connection_changed.connect(_pad_connection_changed)
	get_window().focus_exited.connect(_focus_lost)
	_deal(offers)
	_director.state_changed.connect(_revalidate)
	_layout(0.0)


func _deal(offers: Array) -> void:
	_set_highlight(-1)
	for exhibit in exhibits:
		exhibit.hide()
		exhibit.queue_free()
	exhibits.clear()
	for id in offers:
		var exhibit := Offer.new()
		var run = _actor.get("roguelite")
		var rank := 1
		if _kind != "gear" and is_instance_valid(run):
			rank += int(run.ability_level(str(id))) if _kind == "skill" else int(run.engine.stacks_of(str(id)))
		var rig = _actor.get("rig")
		var staff_starter := _kind == "skill" and is_instance_valid(rig) and bool(rig.staff_active) and str(id) == preload("res://scripts/ability_rules.gd").primary_starter(rig)
		var piece: Dictionary = Props.payload_of(_source).get("gear", {}).get(str(id), {}) if _kind == "gear" else {}
		exhibit.build(str(id), _kind, _tier, exhibits.size(), offers.size(), rank, staff_starter, piece)
		add_child(exhibit)
		exhibits.append(exhibit)
	_pressed_with = &""
	_chosen = -1
	_pressed = -1


## Inventory receipts and live gear changes invalidate the open hand as well
## as its eventual claim. Do not rebuild unchanged meshes on every state tick.
func _revalidate() -> void:
	if _closing or pending or not is_instance_valid(_source):
		return
	var offers: Array = _director._offers_for(serial, _director.local_peer())
	var changed := offers.size() != exhibits.size()
	if not changed:
		var run = _actor.get("roguelite")
		var rig = _actor.get("rig")
		var starter := preload("res://scripts/ability_rules.gd").primary_starter(rig) if is_instance_valid(rig) and bool(rig.staff_active) else ""
		for index in offers.size():
			var rank := 1
			if _kind != "gear":
				rank += int(run.ability_level(str(offers[index]))) if _kind == "skill" else int(run.engine.stacks_of(str(offers[index])))
			if str(offers[index]) != exhibits[index].offer_id or rank != exhibits[index].rank \
					or (_kind == "skill" and str(offers[index]) == starter) != exhibits[index].staff_starter:
				changed = true
				break
	if changed:
		refuse(offers)


func refuse(offers: Array) -> void:
	pending = false
	if offers.is_empty() or not _in_reach():
		left.emit()
		return
	_deal(offers)
	_layout(0.0) # Same open box, no replay of the reveal.


func _in_reach() -> bool:
	if not is_instance_valid(_director) or not is_instance_valid(_source) \
			or _source.is_queued_for_deletion() or not is_instance_valid(_actor):
		return false
	var world = _director.world
	return is_instance_valid(world) and is_instance_valid(world.controller) \
		and not world._panel_open() \
		and _director.prop_for_serial(serial) == _source and world.controller.active_body() == _actor \
		and bool(_actor.get("alive")) and not bool(_actor.get("downed")) \
		and _actor.global_position.distance_to(_source.global_position) <= _director.INTERACT_REACH + 1.0


func _process(delta: float) -> void:
	if not _in_reach():
		left.emit()
		return
	var strength := _stick.length()
	if strength > PAD_DEADZONE:
		var turn := _stick.normalized() * remap(minf(strength, 1.0), PAD_DEADZONE, 1.0, 0.0, 1.0) * PAD_TURN_RATE * delta
		_director.world.controller.camera_rig.rotate_view(-turn.x, turn.y)
	_age += delta
	_layout(delta)


func _layout(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if not is_instance_valid(cam) or exhibits.is_empty():
		_set_highlight(-1)
		hide()
		return
	var mouth := _source.global_position + Vector3.UP * _lid_height
	show()
	var centre := _stand.origin
	var face := cam.get_camera_transform().basis
	var cols := mini(COLUMNS, exhibits.size())
	var rows := ceili(float(exhibits.size()) / cols)
	var models_y := CAPTION_HEIGHT * 0.5
	_caption = Transform3D(face.scaled(Vector3.ONE * DISPLAY_SCALE),
		centre + Vector3.UP * (models_y - rows * STEP.y * 0.5 - 0.28) * DISPLAY_SCALE)
	for i in exhibits.size():
		var exhibit := exhibits[i]
		var row := floori(float(i) / cols)
		var row_count := mini(cols, exhibits.size() - row * cols)
		var lane := float(i % cols) - (row_count - 1.0) * 0.5
		var amount := clampf((_age - _delay(i)) / REVEAL, 0.0, 1.0)
		var lifted := 1.0 - pow(1.0 - amount, 3.0)
		exhibit.focus = lerpf(exhibit.focus, float(i == highlighted), 1.0 - exp(-delta * 16.0))
		var up := models_y + (float(rows - 1) * 0.5 - row) * STEP.y + absf(lane) * 0.08
		var leaf := centre + (_stand.basis.x * lane * STEP.x + Vector3.UP * up) * DISPLAY_SCALE
		exhibit.global_position = mouth.lerp(leaf, lifted)
		var cant := -lane * lerpf(0.30, 0.035, lifted)
		var basis_3d := face.rotated(face.z, cant)
		# A slow turn shows the relief of a shield or the edge of a blade. The
		# picking box turns with its object; the inscription still faces the eye.
		basis_3d = basis_3d.rotated(face.y, 0.24 * sin(_age * 0.85 + i))
		exhibit.global_basis = basis_3d.scaled(Vector3.ONE * DISPLAY_SCALE * lerpf(0.03, 1.0, lifted) * (1.0 + exhibit.focus * 0.08))
		exhibit.visible = amount > 0.001
	# Cover, camera motion or a redeal can change the object under the reticle.
	_refresh_focus()


func _delay(index: int) -> float:
	return mini(index, 5) * STAGGER


func _ready_to_pick(index: int) -> bool:
	return not _closing and not pending and visible and index >= 0 and index < exhibits.size() \
		and _age >= REVEAL + _delay(index)


## Local viewport pixels on this specimen, never its inscription. Prefer
## its centre but allow an exposed edge if the shoulder covers the middle.
func screen_point(index: int) -> Vector2:
	if not _ready_to_pick(index):
		return Vector2.INF
	var cam := get_viewport().get_camera_3d()
	if not is_instance_valid(cam):
		return Vector2.INF
	var exhibit := exhibits[index]
	var box := exhibit.pick_box
	for spot: Vector2 in SIGHT_POINTS:
		var at := exhibit.to_global(box.get_center() + Vector3(spot.x * box.size.x, spot.y * box.size.y, 0))
		if cam.is_position_in_frustum(at):
			var point := cam.unproject_position(at)
			if _pick(point) == index:
				return point
	return Vector2.INF


func _pick(point: Vector2) -> int:
	var cam := get_viewport().get_camera_3d()
	if not point.is_finite() or not is_instance_valid(cam) or not get_viewport().get_visible_rect().has_point(point):
		return -1
	var start := cam.project_ray_origin(point)
	var ray := cam.project_ray_normal(point)
	return _ray_hit(cam, start, ray)


func _ray_hit(cam: Camera3D, start: Vector3, ray: Vector3) -> int:
	var nearest := INF
	var best := -1
	for i in exhibits.size():
		if not _ready_to_pick(i):
			continue
		var exhibit := exhibits[i]
		var local_ray := exhibit.global_basis.inverse() * ray
		var hit: Variant = exhibit.pick_box.intersects_ray(exhibit.to_local(start), local_ray)
		if hit == null:
			continue
		var at := exhibit.to_global(hit)
		var distance := (at - start).dot(ray)
		if distance > cam.near and distance < nearest and cam.is_position_in_frustum(at):
			nearest = distance
			best = i
	if best >= 0:
		_cover.from = start
		_cover.to = start + ray * (nearest - 0.01)
		if not get_world_3d().direct_space_state.intersect_ray(_cover).is_empty():
			return -1
	return best


func _input(event: InputEvent) -> void:
	if _closing:
		return
	if event is InputEventMouseMotion:
		# Use the same relative look as possession, never event.position. The
		# rig's aim_ray flushes even an orbit changed in this very input batch.
		_director.world.controller.mouse_look(event)
		if _pressed >= 0:
			_refresh_focus()
	elif event is InputEventKey:
		if not event.echo:
			match event.keycode:
				KEY_G:
					_confirm_edge(&"interact", event.pressed)
				KEY_ESCAPE, KEY_TAB:
					if event.pressed:
						left.emit()
				KEY_X:
					return # The normal shoulder-swap key.
				KEY_I, KEY_F9:
					if event.pressed:
						left.emit()
					return # The world opens its usual pointer-operated panel.
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and PointerGate.enabled and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				# A previously unengaged window may take the mouse only after
				# this click. Engagement is not a vote for a reward.
				PointerGate.handle_input(event)
				PointerGate.capture()
				_pressed = -1
			else:
				_confirm_edge(&"mouse", event.pressed)
	elif event is InputEventJoypadButton:
		if event.button_index == JOY_BUTTON_A:
			_confirm_edge(&"pad", event.pressed)
		elif event.button_index == JOY_BUTTON_B and event.pressed:
			left.emit()
	elif event is InputEventJoypadMotion:
		if event.axis == JOY_AXIS_RIGHT_X or event.axis == JOY_AXIS_RIGHT_Y:
			if event.device != _pad:
				_stick = Vector2.ZERO
			_pad = event.device
			if event.axis == JOY_AXIS_RIGHT_X:
				_stick.x = event.axis_value
			else:
				_stick.y = event.axis_value
	else:
		return
	get_viewport().set_input_as_handled()


func _pad_connection_changed(device: int, connected: bool) -> void:
	if not connected and device == _pad:
		_stick = Vector2.ZERO
		_pressed = -1


func _focus_lost() -> void:
	if not _closing:
		left.emit()


func _refresh_focus() -> void:
	var cam := get_viewport().get_camera_3d()
	if pending or _closing or not is_instance_valid(cam):
		_set_highlight(-1)
		return
	var ray: Dictionary = _director.world.controller.camera_rig.aim_ray()
	_set_highlight(_ray_hit(cam, ray.origin, ray.direction))


func _set_highlight(index: int) -> void:
	if highlighted != index:
		if highlighted >= 0:
			exhibits[highlighted].detail.hide()
			exhibits[highlighted].focus_ring.hide()
		highlighted = index
		_pressed = -1
		if index >= 0:
			exhibits[index].detail.show()
			exhibits[index].focus_ring.show()
	if index >= 0:
		exhibits[index].detail.global_transform = _caption


func _confirm_edge(binding: StringName, down: bool) -> void:
	_refresh_focus()
	if down:
		_pressed = highlighted
		_pressed_with = binding
	elif _pressed_with == binding:
		var index := _pressed
		_pressed = -1
		_pressed_with = &""
		if index >= 0 and index == highlighted:
			_choose(index)


func _choose(index: int) -> void:
	if not _ready_to_pick(index):
		return
	if not _in_reach():
		left.emit()
		return
	pending = true
	_chosen = index
	_set_highlight(-1)
	selected.emit(index)


func finish(accepted: bool) -> void:
	_closing = true
	_set_highlight(-1)
	set_process(false)
	set_process_input(false)
	_restore_chest()
	if not accepted or not is_inside_tree():
		hide()
		queue_free()
		return
	# The grant has already happened; this beat has NO gameplay callback.
	var motion := create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	for i in exhibits.size():
		var exhibit := exhibits[i]
		var target := exhibit.position + (Vector3.UP * 0.55 if i == _chosen else Vector3.DOWN * 0.25)
		motion.tween_property(exhibit, "position", target, 0.24)
		motion.tween_property(exhibit, "scale", Vector3.ONE * 0.015, 0.24 if i == _chosen else 0.16)
	motion.chain().tween_callback(queue_free)


func _restore_chest() -> void:
	if is_instance_valid(_source) and not _source.is_queued_for_deletion() and _source.is_inside_tree():
		var model := _source.get_node_or_null("Model") as Chest
		if model != null:
			model.show_draft(false)
	_source = null


func _exit_tree() -> void:
	_restore_chest()
