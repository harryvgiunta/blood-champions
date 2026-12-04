extends Node3D
## The local peer's hand of offers. Built under the chest's stage, not under a
## camera or a CanvasLayer. A spent chest can disappear while its pick lifts.

signal selected(index: int)
signal left

const Plaque = preload("res://scripts/roguelite/world_draft_plaque.gd")
const Chest = preload("res://scripts/roguelite/chest_visual.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const REVEAL := 0.42
const STAGGER := 0.046
const COLUMNS := 3
const STEP := Vector2(2.76, 1.18)

var serial: int
var cards: Array[Plaque] = []
var highlighted := 0
var pending := false
var _source: Node3D
var _actor: Node3D
var _director
var _age := 0.0
var _lid_height := 0.0
var _pressed := -1
var _closing := false
var _owned_signs: Array[Node3D] = []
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
	# Whose box this is already did its job at approach. Its old always-on-top
	# nameplates mustn't paint over the actual, depth-tested signs in the fan.
	for child in source.get_children():
		if child is Node3D and child != model and child.visible and child.get_child_count() > 0 \
				and child.get_child(0) is Sprite3D:
			_owned_signs.append(child)
			child.hide()
	_deal(offers)
	_layout(0.0)


func _deal(offers: Array) -> void:
	for card in cards:
		card.hide()
		card.queue_free()
	cards.clear()
	for id in offers:
		var card := Plaque.new()
		card.build(str(id), _kind, _tier, cards.size(), offers.size())
		add_child(card)
		cards.append(card)
	highlighted = 0
	_pressed = -1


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
		and _director.prop_for_serial(serial) == _source and world.controller.active_body() == _actor \
		and bool(_actor.get("alive")) and not bool(_actor.get("downed")) \
		and _actor.global_position.distance_to(_source.global_position) <= _director.INTERACT_REACH + 1.0


func _process(delta: float) -> void:
	if not _in_reach():
		left.emit()
		return
	_age += delta
	_layout(delta)


func _layout(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if not is_instance_valid(cam) or cards.is_empty():
		hide()
		return
	var mouth := _source.global_position + Vector3.UP * _lid_height
	var origin := mouth + Vector3.UP * 1.48
	visible = not cam.is_position_behind(origin)
	if not visible:
		return
	var eye := cam.get_camera_transform()
	var depth := -cam.to_local(origin).z
	var rect := get_viewport().get_visible_rect()
	var cols := mini(COLUMNS, cards.size())
	var rows := ceili(float(cards.size()) / cols)
	# Fit an asymmetrical hand near the shoulder-view edge by growing INWARD,
	# not by pinning a sign to a screen coordinate. The metre-scale cap also
	# prevents distant signs following the camera or becoming enormous.
	var projected := cam.unproject_position(origin)
	var metre := cam.unproject_position(origin + eye.basis.x).distance_to(projected)
	var hand_size := Vector2(cols * STEP.x, rows * STEP.y + 0.30)
	var s := minf(1.12, minf(rect.size.x * 0.82 / hand_size.x,
		rect.size.y * 0.43 / hand_size.y) / maxf(1.0, metre))
	var half_hand := hand_size * (0.5 * metre * s)
	var low := rect.position + rect.size * Vector2(0.04, 0.09) + half_hand
	var high := rect.end - rect.size * Vector2(0.04, 0.21) - half_hand
	var safe := projected.clamp(low, high)
	# Only make room for the outer leaves. An off-camera chest stays off-camera.
	var shift := (safe - projected).limit_length(half_hand.length())
	var centre := cam.project_position(projected + shift, maxf(cam.near, depth))
	for i in cards.size():
		var card := cards[i]
		var row := floori(float(i) / cols)
		var row_count := mini(cols, cards.size() - row * cols)
		var lane := float(i % cols) - (row_count - 1.0) * 0.5
		var amount := clampf((_age - _delay(i)) / REVEAL, 0.0, 1.0)
		var lifted := 1.0 - pow(1.0 - amount, 3.0)
		var focus := lerpf(card.focus, float(i == highlighted), 1.0 - exp(-delta * 16.0))
		var up := (float(rows - 1) * 0.5 - row) * STEP.y + absf(lane) * 0.14 + focus * 0.06
		var leaf := centre + eye.basis.x * (lane * STEP.x * s) + eye.basis.y * (up * s)
		card.global_position = mouth.lerp(leaf, lifted) + eye.basis.z * (focus * 0.07 * s)
		var cant := -lane * lerpf(0.30, 0.035, lifted)
		var basis_3d := eye.basis.rotated(eye.basis.z, cant)
		card.global_basis = basis_3d.scaled(Vector3.ONE * s * lerpf(0.03, 1.0, lifted) * (1.0 + focus * 0.025))
		card.visible = amount > 0.001
		card.light(focus, i == highlighted)


func _delay(index: int) -> float:
	return mini(index, 5) * STAGGER


func _ready_to_pick(index: int) -> bool:
	return not _closing and not pending and visible and index >= 0 and index < cards.size() \
		and _age >= REVEAL + _delay(index)


## Local viewport pixels; INF if the sign isn't pickable. Prefer its face
## centre, then the other readable parts of that SAME face if shoulder cover
## clips the centre. Not an alternate way to select a reward.
func screen_point(index: int) -> Vector2:
	if not _ready_to_pick(index):
		return Vector2.INF
	var cam := get_viewport().get_camera_3d()
	if not is_instance_valid(cam):
		return Vector2.INF
	for spot: Vector2 in [Vector2.ZERO, Vector2(-0.8, 0.2), Vector2(0.8, 0.2), Vector2(0.7, -0.3), Vector2(-0.7, -0.3)]:
		var at := cards[index].to_global(Vector3(spot.x, spot.y, 0))
		if cam.is_position_in_frustum(at):
			var point := cam.unproject_position(at)
			if _pick(point) == index:
				return point
	return Vector2.INF


func _pick(point: Vector2) -> int:
	var cam := get_viewport().get_camera_3d()
	if not is_instance_valid(cam) or not get_viewport().get_visible_rect().has_point(point):
		return -1
	var start := cam.project_ray_origin(point)
	var ray := cam.project_ray_normal(point)
	var nearest := INF
	var best := -1
	for i in cards.size():
		if not _ready_to_pick(i):
			continue
		var card := cards[i]
		var normal := card.global_basis.z.normalized()
		var denom := ray.dot(normal)
		if denom >= -0.001:
			continue
		var distance := (card.global_position - start).dot(normal) / denom
		if distance <= cam.near or distance >= nearest:
			continue
		var local_hit := card.to_local(start + ray * distance)
		# Inside the engraved rails (the transparent margins aren't buttons).
		if absf(local_hit.x) < Plaque.SIZE.x * 0.456 and absf(local_hit.y) < Plaque.SIZE.y * 0.458:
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
		var i := _pick(event.position)
		if i >= 0:
			highlighted = i
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			var i := _pick(event.position)
			if event.pressed:
				_pressed = i
				if i >= 0:
					highlighted = i
			elif i >= 0 and i == _pressed:
				_pressed = -1
				_choose(i)
			else:
				_pressed = -1
	elif event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_UP, JOY_BUTTON_LEFT_SHOULDER:
				_cycle(-1)
			JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_RIGHT_SHOULDER:
				_cycle(1)
			JOY_BUTTON_A:
				_confirm()
			JOY_BUTTON_B:
				left.emit()
	elif event is InputEventKey:
		if event.is_action_pressed("ui_cancel"):
			left.emit()
		elif event.is_action_pressed("ui_left") or event.is_action_pressed("ui_up"):
			_cycle(-1)
		elif event.is_action_pressed("ui_right") or event.is_action_pressed("ui_down"):
			_cycle(1)
		elif event.is_action_pressed("ui_accept"):
			_confirm()
		elif event.keycode == KEY_X:
			return # The same signs can be inspected from either shoulder.
	else:
		return
	get_viewport().set_input_as_handled()


func _cycle(step: int) -> void:
	if not pending:
		highlighted = posmod(highlighted + step, cards.size())


func _confirm() -> void:
	if screen_point(highlighted).is_finite():
		_choose(highlighted)


func _choose(index: int) -> void:
	if not _ready_to_pick(index):
		return
	if not _in_reach():
		left.emit()
		return
	pending = true
	highlighted = index
	selected.emit(index)


func finish(accepted: bool) -> void:
	_closing = true
	set_process(false)
	set_process_input(false)
	_restore_chest()
	if not accepted or not is_inside_tree():
		hide()
		queue_free()
		return
	# The grant has already happened; this beat has NO gameplay callback.
	var motion := create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	for i in cards.size():
		var card := cards[i]
		var target := card.position + (Vector3.UP * 0.55 if i == highlighted else Vector3.DOWN * 0.25)
		motion.tween_property(card, "position", target, 0.24)
		motion.tween_property(card, "scale", Vector3.ONE * 0.015, 0.24 if i == highlighted else 0.16)
	motion.chain().tween_callback(queue_free)


func _restore_chest() -> void:
	if is_instance_valid(_source) and not _source.is_queued_for_deletion() and _source.is_inside_tree():
		var model := _source.get_node_or_null("Model") as Chest
		if model != null:
			model.show_draft(false)
	for label in _owned_signs:
		if is_instance_valid(label):
			label.show()
	_owned_signs.clear()
	_source = null


func _exit_tree() -> void:
	_restore_chest()
