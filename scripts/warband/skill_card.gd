class_name WarbandSkillCard
extends PanelContainer
## The hover card for one key of the skill bar: the skill it fires, the family
## that can fire it, what it costs to press and what it does.
##
## It is the same piece of furniture as `WarbandItemCard` - the same vellum, the
## same ink, the same one-number-per-row stats - because a player pointing at a
## key and a player pointing at a piece are asking the same question, and the
## engine's own tooltip popup is sized by the window and drawn in the theme's
## default ink, which this game's palette reads badly on.
##
## Everything on it comes from the definition (`ability_rules.gd`), so a card can
## never disagree with the key that raised it. `compose()` is an instance method
## and the caller instantiates through the preloaded script: a headless run
## against a stale global class cache would not resolve this file's `class_name`.

const AbilityRules = preload("res://scripts/ability_rules.gd")
const Ledger = preload("res://scripts/ui/ledger_theme.gd")

const WIDTH := 268.0
const PAD := 12.0
const CONTENT := WIDTH - PAD * 2.0

const CREAM := Color("e9e0c9")
const DIM := Color("b7ab93")
const FAINT := Color("8f8272")
const GOLD := Color("e9bf76")
const TEAL := Color("7fc8b4")
const BRASS := Color("7c6a45")
const RULE := Color("4a4232")

## Dress this panel as the card for key `index` (`0`-based; the card names it as
## the player counts it). `ability_id` is the skill the key fires, `""` for an
## empty key; `hint` is the page's own line about what a press does.
func compose(index: int, ability_id: String, hint: String = "") -> void:
	var definition: Dictionary = AbilityRules.by_id(ability_id)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	custom_minimum_size = Vector2(WIDTH, 0)
	theme = Ledger.get_theme()
	add_theme_stylebox_override("panel", _panel_style())
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", int(PAD))
	margin.add_theme_constant_override("margin_right", int(PAD))
	margin.add_theme_constant_override("margin_top", int(PAD) - 1)
	margin.add_theme_constant_override("margin_bottom", int(PAD) - 1)
	add_child(margin)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 3)
	column.custom_minimum_size.x = CONTENT
	margin.add_child(column)

	if definition.is_empty():
		# An empty key is still worth pointing at: the card says which key it is
		# and what a press would do with it.
		_text(column, "EMPTY KEY", 21, FAINT, HORIZONTAL_ALIGNMENT_CENTER,
			Ledger.FONT_DISPLAY)
		_text(column, "KEY %d  ·  NOTHING ASSIGNED" % (index + 1), 10, FAINT,
			HORIZONTAL_ALIGNMENT_CENTER)
		_rule(column)
		_stat(column, "FIRES", "nothing")
		_hint(column, hint)
		return

	var name := str(definition.get("name", ability_id)).capitalize()
	_text(column, name, 21, GOLD, HORIZONTAL_ALIGNMENT_CENTER, Ledger.FONT_DISPLAY)
	_text(column, "%s  ·  KEY %d" % [AbilityRules.family_label(definition),
		index + 1], 10, FAINT, HORIZONTAL_ALIGNMENT_CENTER)
	var description := str(definition.get("description", ""))
	if not description.is_empty():
		var line := _text(column, description, 12, CREAM)
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rule(column)
	_stat(column, "HANDS", AbilityRules.requirement_label(definition))
	var cost := float(definition.get("stamina_cost", 0.0))
	if cost > 0.0:
		_stat(column, "STAMINA", "-%d" % roundi(cost))
	var cooldown := float(definition.get("cooldown", 0.0))
	if cooldown > 0.0:
		_stat(column, "COOLDOWN", "%.1f s" % cooldown)
	var duration := float(definition.get("duration", 0.0))
	if duration > 0.0:
		_stat(column, "LENGTH", "%.1f s" % duration)
	if AbilityRules.is_automatic(ability_id):
		_stat(column, "GRANTED", "by the hands")
	_hint(column, hint)


func _hint(parent: Node, hint: String) -> void:
	if hint.is_empty():
		return
	_rule(parent)
	var line := _text(parent, hint, 10, TEAL)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.055, 0.043, 0.032, 0.985)
	style.border_color = BRASS
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.shadow_color = Color(0, 0, 0, 0.55)
	style.shadow_size = 10
	return style


func _text(parent: Node, text: String, font_size: int, color: Color,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, font: Font = null) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = align
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	if font != null:
		label.add_theme_font_override("font", font)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


func _stat(parent: Node, label_text: String, value_text: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(row)
	var key := Label.new()
	key.text = label_text + ":"
	key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	key.add_theme_font_size_override("font_size", 11)
	key.add_theme_color_override("font_color", DIM)
	key.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(key)
	var value := Label.new()
	value.text = value_text
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.add_theme_font_size_override("font_size", 12)
	value.add_theme_color_override("font_color", CREAM)
	value.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(value)


func _rule(parent: Node) -> void:
	var rule := ColorRect.new()
	rule.color = RULE
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(rule)
