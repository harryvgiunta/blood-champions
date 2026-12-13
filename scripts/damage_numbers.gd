extends Label3D
## A world-anchored hit receipt. The victim books the paid amount; an attacker
## that already knows it crit can accent that exact receipt, never a second hit.

const CombatReceipts = preload("res://scripts/warband/combat_receipts.gd")
const FIGURES := preload("res://assets/ui/fonts/PirataOne-Regular.ttf")
const LETTERS := preload("res://assets/ui/fonts/IMFellEnglish-Regular.ttf")
const BONE := Color("ffeccd")
const GOLD := Color("ffcb69")
const AMBER := Color("ffa46a")
const WOUND := Color("ff9586")
const INK := Color("261b22")
const BUDGET := 28
const LANES := [Vector2(0.51, 0.0), Vector2(-0.51, 0.0), Vector2(0.87, 0.54),
	Vector2(-0.87, 0.54), Vector2(1.47, 0.06), Vector2(-1.47, 0.06),
	Vector2(0.38, 1.05), Vector2(-0.67, 1.05)]

static var _active: Array = []
static var _receipts: Dictionary = {}

var _victim_id := 0
var _tick := 0
var _age := 0.0
var _unit := 1.0
var _rest := Vector3.ZERO
var _out := Vector3.RIGHT
var _up := Vector3.UP
var _incoming := false
var _head := false
var _critical := false
var _finish := ""
var _caption: Label3D


## Clear even when the next blow is dodged or absorbed: a crit callback for
## that blow must not take a previous number on the same body and physics tick.
static func begin_hit(victim: Node) -> void:
	_receipts.erase(victim.get_instance_id())


static func critical(victim) -> void:
	if not is_instance_valid(victim) or not victim is Node:
		return
	CombatReceipts.mark_critical(victim)
	var id: int = victim.get_instance_id()
	var figure = _receipts.get(id)
	_receipts.erase(id)
	if is_instance_valid(figure) and figure._tick == Engine.get_physics_frames():
		figure._critical = true
		figure._style()


## Spawn a receipt directly under `parent` (used when a guest receives a hit for
## a target whose node already left the tree or has not streamed in yet).
static func spawn_world(parent: Node3D, at: Vector3, amount: float, incoming := false,
		headshot := false, is_crit := false, finish := "", tick_color := Color.TRANSPARENT) -> void:
	if not is_instance_valid(parent) or not parent.is_inside_tree() or amount <= 0.0 or _active.size() >= BUDGET:
		return
	var camera := parent.get_viewport().get_camera_3d()
	if camera != null and camera.is_position_behind(at):
		return
	var label = new()
	label.name = "DamageNumber"
	label._victim_id = 0
	label._tick = Engine.get_physics_frames()
	label._incoming = incoming
	label._head = headshot
	label._critical = is_crit
	label._finish = finish
	label.text = ("−%d" if incoming else "%d") % ceili(amount)
	label.font = FIGURES
	label.font_size = 72
	label.pixel_size = 0.0063
	label.outline_size = 8
	label.outline_modulate = INK
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.top_level = true
	parent.add_child(label)
	label._style()
	if finish.is_empty() and tick_color.a > 0.0:
		label.modulate = tick_color
		label.text = String.num(amount, 1) if amount >= 0.05 else "<0.1"
		label.font_size = 55
	label._place(at, camera)
	label._pose()
	_active.append(label)


static func spawn(victim: Node3D, at: Vector3, amount: float, incoming := false,
		headshot := false, finish := "") -> void:
	if not victim.is_inside_tree() or amount <= 0.0 or _active.size() >= BUDGET:
		return
	var camera := victim.get_viewport().get_camera_3d()
	if camera != null and camera.is_position_behind(at):
		return
	var label = new()
	label.name = "DamageNumber"
	label._victim_id = victim.get_instance_id()
	label._tick = Engine.get_physics_frames()
	label._incoming = incoming
	label._head = headshot
	label._finish = finish
	label.text = ("−%d" if incoming else "%d") % ceili(amount)
	label.font = FIGURES
	label.font_size = 72
	label.pixel_size = 0.0063
	label.outline_size = 8
	label.outline_modulate = INK
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.top_level = true
	victim.get_parent().add_child(label)
	label._style()
	# Keep fractional ticks distinct from hits and don't obscure a kill.
	if finish.is_empty() and victim.has_meta(&"element_tick"):
		label.modulate = victim.get_meta(&"element_tick")
		label.text = String.num(amount, 1) if amount >= 0.05 else "<0.1"
		label.font_size = 55
	label._place(at, camera)
	label._pose()
	_active.append(label)
	_receipts[label._victim_id] = label


## Compare the projected resting places, not world X: a second body behind
## this one can steal the same pixels, and orbiting reverses left/right.
func _place(at: Vector3, camera: Camera3D) -> void:
	var right := Vector3.RIGHT
	var reserved: Array[Rect2] = []
	var px := 1.0
	if camera != null:
		right = camera.global_basis.x.normalized()
		_up = camera.global_basis.y.normalized()
		_unit = clampf(camera.global_position.distance_to(at) / 11.0, 0.66, 2.8)
		px = camera.unproject_position(at).distance_to(camera.unproject_position(at + right * _unit))
		for other in _active:
			if other.get_viewport() != get_viewport() or camera.is_position_behind(other._rest):
				continue
			var p := camera.unproject_position(other._rest)
			var size_px := p.distance_to(camera.unproject_position(other._rest + right * other._unit))
			reserved.append(other._bounds(p, size_px))
	var best := INF
	for lane: Vector2 in LANES:
		var spot := at + Vector3.UP * 0.53 + (right * lane.x + _up * (0.22 + lane.y)) * _unit
		var overlap := 0.0
		if not reserved.is_empty():
			var rect := _bounds(camera.unproject_position(spot), px)
			for taken in reserved:
				overlap += rect.intersection(taken).get_area()
		if overlap < best:
			best = overlap
			_rest = spot
			_out = right * signf(lane.x)
		if best <= 0.0:
			break


func _bounds(p: Vector2, px: float) -> Rect2:
	var w := maxf(0.93, text.length() * 0.30) * px
	return Rect2(p - Vector2(w * 0.5, 0.51 * px), Vector2(w, 0.80 * px))


func _style() -> void:
	var title := _finish
	if title.is_empty():
		title = "HEADSHOT" if _head else ("CRIT" if _critical else "")
	modulate = WOUND if _incoming else (AMBER if not _finish.is_empty() else (GOLD if _head or _critical else BONE))
	if title.is_empty():
		return
	if _caption == null:
		_caption = Label3D.new()
		_caption.font = LETTERS
		_caption.font_size = 36
		_caption.pixel_size = pixel_size * 0.88
		_caption.billboard = billboard
		_caption.outline_size = 6
		_caption.outline_modulate = INK
		add_child(_caption)
	_caption.text = title
	_caption.position = _up * 0.33
	_caption.modulate = modulate.lerp(Color.WHITE, 0.25)


func _process(delta: float) -> void:
	_age += delta
	_pose()


## Strike, settle, read, then lift away. The ink fades with the face so the
## outline cannot hang in space after the figure is gone.
func _pose() -> void:
	var marked := _caption != null
	var hold := 0.86 if not _finish.is_empty() else (0.73 if marked else 0.42)
	var leave := clampf((_age - hold) / 0.22, 0.0, 1.0)
	if leave >= 1.0:
		queue_free()
		return
	var strike := 1.0 - pow(1.0 - clampf(_age / 0.09, 0.0, 1.0), 3.0)
	var settle := smoothstep(0.09, 0.20, _age)
	var size := 0.80 + 0.37 * strike - 0.17 * settle
	scale = Vector3.ONE * _unit * size * (1.16 if marked else 1.0)
	global_position = _rest + _unit * ((_up * 0.20 + _out * 0.11) * (strike - 1.0)
		+ (_up * 0.25 + _out * 0.05) * leave * leave)
	if leave > 0.0:
		var alpha := 1.0 - smoothstep(0.0, 1.0, leave)
		modulate.a = alpha
		outline_modulate.a = alpha
		if marked:
			_caption.modulate.a = alpha
			_caption.outline_modulate.a = alpha


func _exit_tree() -> void:
	_active.erase(self)
	if _receipts.get(_victim_id) == self:
		_receipts.erase(_victim_id)
