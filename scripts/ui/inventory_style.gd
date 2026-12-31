extends RefCounted
## Shared paint for the inventory only; the combat HUD and vendors keep their own theme.

const DISPLAY: Font = preload("res://assets/ui/fonts/IMFellEnglish-Regular.ttf")
const BODY: Font = preload("res://assets/ui/fonts/Barlow-Regular.ttf")
const INK := Color("ecece4")
const SECONDARY := Color("c7cec8")
const SELECT := Color("ecd29c")
const SURFACE := Color("171d1df5")
const EFFECT_SURFACE := Color("232c2c")
const RULE := Color("81775f")
const EMPTY := Color("161c1c99")
const EMPTY_SELECTED := Color("45473e")
const FACES := {
	"normal": Color("333a39"), "magic": Color("243852"),
	"common": Color("333a39"), "uncommon": Color("2c493b"), "rare": Color("4c4226"),
	"epic": Color("46394d"), "legendary": Color("514534"), "unique": Color("5b3522"),
	"greed": Color("583732"), "ability": Color("33484b"), "gear": Color("3c403e"),
}
const ACCENTS := {
	"normal": Color("e6e2d8"), "magic": Color("74a8ff"),
	"common": Color("c3c9bf"), "uncommon": Color("b1d3af"), "rare": Color("f4d468"),
	"epic": Color("d5bdd9"), "legendary": Color("e6cb91"), "unique": Color("ff7a2e"),
	"greed": Color("e6ac96"), "ability": Color("bad7d3"), "gear": Color("d7c9a9"),
}
static var _theme: Theme
static var _slot_paints := {}
static var _blank := StyleBoxEmpty.new()

static func heading(label: Label, pixels: int) -> void:
	label.add_theme_font_override("font", DISPLAY)
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", INK)

static func box(colour: Color, pad_x: float = 0.0, pad_y: float = 0.0) -> StyleBoxFlat:
	var paint := StyleBoxFlat.new()
	paint.bg_color = colour
	paint.anti_aliasing = false
	paint.content_margin_left = pad_x
	paint.content_margin_right = pad_x
	paint.content_margin_top = pad_y
	paint.content_margin_bottom = pad_y
	return paint

static func face(rarity: String) -> Color:
	return FACES.get(rarity, FACES.gear)

static func accent(rarity: String) -> Color:
	return ACCENTS.get(rarity, ACCENTS.gear)

static func slot_paint(rarity: String, selected: bool) -> StyleBoxFlat:
	var key := rarity + ("+" if selected else "")
	if not _slot_paints.has(key):
		var fill := face(rarity) if not rarity.is_empty() else EMPTY
		if selected: fill = fill.lightened(0.12) if not rarity.is_empty() else EMPTY_SELECTED
		var paint := box(fill, 3.0, 3.0)
		paint.set_border_width_all(1)
		paint.border_color = Color(accent(rarity), 0.30 if not rarity.is_empty() else 0.13)
		if selected:
			paint.set_border_width_all(2)
			paint.border_color = SELECT
		_slot_paints[key] = paint
	return _slot_paints[key]

static func theme() -> Theme:
	if _theme: return _theme
	_theme = Theme.new()
	_theme.default_font = BODY
	_theme.default_font_size = 18
	_theme.set_color("font_color", "Label", INK)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		_theme.set_color(state, "Button", INK)
	_theme.set_color("font_disabled_color", "Button", Color("989c95"))
	_theme.set_stylebox("normal", "Button", box(Color("303836"), 10, 5))
	_theme.set_stylebox("hover", "Button", box(Color("444d47"), 10, 5))
	var selected := box(Color("41463c"), 10, 5)
	selected.border_width_bottom = 2
	selected.border_color = SELECT
	_theme.set_stylebox("pressed", "Button", selected)
	_theme.set_stylebox("hover_pressed", "Button", selected)
	_theme.set_stylebox("disabled", "Button", box(EMPTY, 10, 5))
	var focus := box(Color.TRANSPARENT)
	focus.draw_center = false
	focus.set_border_width_all(2)
	focus.border_color = SELECT
	_theme.set_stylebox("focus", "Button", focus)
	_theme.set_stylebox("focus", "ScrollContainer", focus)
	var track := box(Color("242a29"), 4, 0)
	var handle := box(Color("9a9e8f"), 4, 5)
	_theme.set_stylebox("scroll", "VScrollBar", track)
	for state in ["grabber", "grabber_highlight", "grabber_pressed"]: _theme.set_stylebox(state, "VScrollBar", handle)
	return _theme

static func flat_focus() -> StyleBox:
	return _blank
