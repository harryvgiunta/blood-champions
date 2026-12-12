extends Button
## One square, its actual icon and an optional bottom-right quantity. The parent
## owns selection, so keyboard and pointer cannot light two different slots.
const Ink = preload("res://scripts/ui/inventory_style.gd")
const Card = preload("res://scripts/warband/skill_card.gd")

var entry := {}
var id := ""
var level := 0
var _edge := 0
var _selected := false
var _badge: Label
var _rarity := ""

func configure(data: Dictionary, edge: int) -> void:
	entry = data
	id = str(data.get("id", ""))
	level = int(data.get("level", 0))
	_rarity = str(data.get("rarity", "")) if not id.is_empty() else ""
	focus_mode = Control.FOCUS_ALL
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	expand_icon = true
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	icon = data.get("icon")
	self_modulate = Color.WHITE if data.get("active", true) else Color(0.74, 0.8, 0.84)
	var caption := str(data.get("name", "Empty slot"))
	tooltip_text = Card.tip(data) if data.has("kind") and level > 0 and not data.has("slot_caption") else str(data.get("detail", caption))
	accessibility_name = caption
	accessibility_description = tooltip_text
	set_extent(edge)
	var number := str(data.get("badge", str(level) if level > 0 else ""))
	if not number.is_empty() and _badge == null:
		_badge = Label.new()
		_badge.name = "Rank"
		_badge.add_theme_font_override("font", Ink.BODY)
		_badge.add_theme_font_size_override("font_size", 16)
		_badge.add_theme_constant_override("outline_size", 3)
		_badge.add_theme_color_override("font_outline_color", Color("151a1a"))
		_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_badge.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		add_child(_badge)
		_badge.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_badge.offset_right = -5
		_badge.offset_bottom = -1
	if _badge != null:
		_badge.text = number
		_badge.visible = not number.is_empty()
	_paint()

func set_extent(edge: int) -> void:
	if edge == _edge: return
	_edge = edge
	custom_minimum_size = Vector2(edge, edge)
	add_theme_constant_override("icon_max_width", maxi(1, edge - 10))

func mark(selected: bool) -> void:
	if _selected == selected: return
	_selected = selected
	_paint()

func _paint() -> void:
	var paint := Ink.slot_paint(_rarity, _selected)
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]: add_theme_stylebox_override(state, paint)
	add_theme_stylebox_override("focus", Ink.flat_focus())

func _get_tooltip(_position: Vector2) -> String:
	# The full description stays in the inspector for pointer and controller alike.
	return ""
