extends Panel
## One HUD ability slot: icon, keybind, stamina cost, active state and cooldown.
##
## The granted skill follows the held item, so the slot starts empty and takes
## its icon, name and key from the first state update. Every mode places the
## same control, so a new item skill only needs a definition and an icon.
##
## Compact keys keep two distinct zones: the skill/state above and the bound
## key and stamina price below. Both the HUD and paperdoll use the same keys.

const AbilityRules = preload("res://scripts/ability_rules.gd")
const Ledger = preload("res://scripts/ui/ledger_theme.gd")
const CREAM := Ledger.BONE
const MUTED := Ledger.BONE_DIM
const GOLD := Color("dcb879")
const READY_EDGE := Color("847354")
const ERROR := Color("d97a68")

var _definition: Dictionary = {}
var _style: StyleBoxFlat
var _icon: TextureRect
var _cooldown: Label
var _key: Label
var _name: Label
var _cost: Label
var _slot := 0
var _compact := false

enum Ink { READY, ACTIVE, COOLING, LOW }
var _ink := -1
var _clock_digit := -1
var _shown_cost := -1
var _empty_painted := false

## The square the tile is built at when the caller asks for none: one arena tile.
const TILE := 96.0
## The paperdoll uses 50 px keys; the battle loadout gives them more room.
const COMPACT := 60.0


## Lay the tile out at `extent` pixels square. Neither size takes the mouse:
## the character sheet's Button underneath still owns hover and assignment.
func configure(slot: int, extent: float = TILE) -> void:
	_slot = slot
	var box := maxf(24.0, extent)
	_compact = box <= COMPACT
	custom_minimum_size = Vector2(box, box)
	size = Vector2(box, box)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style = StyleBoxFlat.new()
	_style.bg_color = Color("191a1bed")
	_style.border_color = READY_EDGE
	_style.set_border_width_all(1)
	_style.set_corner_radius_all(3 if _compact else 8)
	add_theme_stylebox_override("panel",_style)
	_icon = TextureRect.new()
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_icon)
	if _compact:
		var mark := floorf(box * 0.62)
		var foot := box - mark - 2.0
		_icon.position = Vector2(floorf((box - mark) * 0.5), 2)
		_icon.size = Vector2(mark, mark)
		_key = _label(Vector2(4, box - foot - 1), Vector2(box * 0.32, foot),
			maxi(11, roundi(box * 0.30)), CREAM)
		_cooldown = _label(Vector2(0, 2), Vector2(box, mark),
			maxi(13, roundi(box * 0.32)), CREAM)
		_cooldown.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_cooldown.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_cooldown.visible = false
		# A welded skill can exist before its art does. The name's initials are
		# the glyph that keeps such a tile from reading as an empty slot.
		_name = _label(Vector2(1, 2), Vector2(box - 2, mark),
			maxi(9, roundi(box * 0.28)), GOLD)
		_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_name.clip_text = true
		_name.visible = false
		_cost = _label(Vector2(box * 0.30, box - foot - 1), Vector2(box * 0.70 - 4, foot),
			maxi(11, roundi(box * 0.26)), GOLD)
		_cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_cost.visible = false
	else:
		var k := box / TILE
		_icon.position = Vector2(22,8) * k
		_icon.size = Vector2(52,52) * k
		_cooldown = _label(Vector2(20,10) * k,Vector2(56,48) * k,maxi(11,roundi(20.0 * k)),CREAM)
		_cooldown.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_cooldown.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_cooldown.visible = false
		_key = _label(Vector2(6,64) * k,Vector2(84,13) * k,maxi(8,roundi(10.0 * k)),MUTED)
		# The name owns the bottom row so a long skill name is not clipped; the
		# cost rides the icon's top-right corner instead.
		_name = _label(Vector2(6,78) * k,Vector2(88,14) * k,maxi(8,roundi(10.0 * k)),GOLD)
		_cost = _label(Vector2(66,8) * k,Vector2(26,12) * k,maxi(8,roundi(9.0 * k)),GOLD)
		_cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	visible = false


func update_state(state: Dictionary) -> void:
	if _icon == null:
		return
	if state.is_empty():
		visible = _compact
		if _empty_painted:
			return
		_empty_painted = true
		# A compact tile is a hotbar key: an empty slot keeps its frame and its
		# number, so the row reads as ten slots and a new grant fills one. The
		# full card has no empty state - it hides instead of advertising nothing.
		_definition = {}
		_icon.texture = null
		_cooldown.visible = false
		_cost.visible = false
		_name.visible = false
		_icon.modulate = Color.WHITE
		_style.border_color = Color("46423b")
		_key.modulate = Color("a49a89")
		_ink = -1
		_shown_cost = -1
		if _compact:
			_key.text = str((_slot + 1) % 10)
		return
	_empty_painted = false
	var id := str(state.get("id", ""))
	if id != str(_definition.get("id", "")):
		_definition = AbilityRules.by_id(id)
		if _definition.is_empty():
			# A replica without the definition table cannot draw a meaningful
			# tile; hide instead of showing a stale skill.
			visible = false
			return
		var texture := AbilityRules.icon_texture(id)
		_icon.texture = texture
		_name.text = _acronym(str(_definition.get("name", ""))) if _compact \
			else str(_definition.get("name", ""))
		if _compact:
			_key.text = str((_slot + 1) % 10)
			_name.visible = texture == null and (_ink == Ink.READY or _ink < 0)
		else:
			_key.text = str(_definition.get("key", ""))
			_name.visible = true
		_cost.visible = true
		_key.modulate = Color.WHITE
	visible = true
	var cost := int(float(state.get("stamina_cost", _definition.get("stamina_cost", 0.0))))
	if cost != _shown_cost:
		_shown_cost = cost
		_cost.text = "−%d" % cost
	update_combat(bool(state.get("active", false)), float(state.get("cooldown", 0.0)),
		bool(state.get("affordable", true)))


## A running clock changes the number, not the icon, theme or layout. Nothing
## is written between the seconds (tenths on a full card) the player can see.
func update_combat(active: bool, cooldown: float, affordable: bool) -> void:
	var ink := Ink.ACTIVE if active else (Ink.COOLING if cooldown > 0.05 else (
		Ink.READY if affordable else Ink.LOW))
	if ink != _ink:
		_ink = ink
		_clock_digit = -1
		_style.border_color = GOLD if active else (ERROR if ink == Ink.LOW else READY_EDGE)
		_cooldown.visible = ink != Ink.READY
		match ink:
			Ink.ACTIVE:
				_cooldown.text = "ON"
				_cooldown.add_theme_color_override("font_color", GOLD)
				_icon.modulate = Color(0.65, 0.61, 0.50)
			Ink.COOLING:
				_cooldown.add_theme_color_override("font_color", CREAM)
				_icon.modulate = Color(0.45, 0.52, 0.54, 0.9)
			Ink.LOW:
				_cooldown.text = "LOW"
				_cooldown.add_theme_color_override("font_color", ERROR)
				_icon.modulate = Color(0.55, 0.55, 0.55, 0.9)
			_:
				_icon.modulate = Color.WHITE
		if _compact and _icon.texture == null:
			_name.visible = ink == Ink.READY
	if ink == Ink.COOLING:
		var digit := ceili(cooldown) if _compact else roundi(cooldown * 10.0)
		if digit != _clock_digit:
			_clock_digit = digit
			_cooldown.text = str(digit) if _compact else "%.1f" % (digit * 0.1)


## "TFV" for Triple Fan Volley, "BAR" for a one-word name: the stand-in glyph a
## tile with no icon texture draws.
func _acronym(text: String) -> String:
	var words := text.replace("'", "").split(" ", false)
	if words.size() == 1:
		return words[0].substr(0, 3).to_upper()
	var out := ""
	for word in words:
		out += word.substr(0, 1)
		if out.length() >= 3:
			break
	return out.to_upper()


func _label(at: Vector2, extent: Vector2, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.position = at
	label.size = extent
	label.add_theme_font_override("font", Ledger.FONT_BODY)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_outline_color", Color("171310"))
	label.add_theme_constant_override("outline_size", 2)
	label.add_theme_font_size_override("font_size",font_size)
	label.add_theme_color_override("font_color",color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	return label
