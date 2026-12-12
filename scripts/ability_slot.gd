extends Button
## A passive emblem, with its owned rank instead of an activation binding.

const Card = preload("res://scripts/warband/skill_card.gd")
const Ledger = preload("res://scripts/ui/ledger_theme.gd")

var id: String
var level: int
var entry: Dictionary

func configure(data: Dictionary, extent: float = 54.0) -> void:
	entry = data
	id = data.id
	level = data.level
	icon = data.icon
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	tooltip_text = Card.tip(data)
	custom_minimum_size = Vector2(extent, extent)
	expand_icon = true
	icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_theme_constant_override("icon_max_width", int(extent) - 10)
	var rank := Label.new()
	rank.text = "R%d" % level
	rank.add_theme_font_override("font", Ledger.FONT_BODY)
	rank.add_theme_font_size_override("font_size", 13)
	rank.add_theme_color_override("font_color", Ledger.BONE)
	rank.add_theme_color_override("font_outline_color", Color.BLACK)
	rank.add_theme_constant_override("outline_size", 5)
	rank.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rank)
	rank.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	rank.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	rank.grow_vertical = Control.GROW_DIRECTION_BEGIN
	rank.offset_right = -4
	rank.offset_bottom = -2

func _make_custom_tooltip(_for_text: String) -> Object:
	var card = Card.new()
	card.compose(entry)
	return card
