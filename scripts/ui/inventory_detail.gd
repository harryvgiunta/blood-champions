extends PanelContainer
## The sheet owns selection and actions. Reading or scrolling this panel changes neither.
const Ink = preload("res://scripts/ui/inventory_style.gd")
const GearCompare = preload("res://scripts/ui/gear_compare.gd")

var actions := HFlowContainer.new()
var _scroll := ScrollContainer.new()
var _plate := PanelContainer.new()
var _icon := TextureRect.new()
var _title := Label.new()
var _type := Label.new()
var _description := Label.new()
var _numbers := Label.new()
var _compare_panel := PanelContainer.new()
var _compare_box := VBoxContainer.new()
var _compare_popup: GearCompare.ComparePopup
var _status := Label.new()
var _restriction := Label.new()
var _selected := {}
var _text := VBoxContainer.new()
var _compact := false

func _init() -> void:
	name = "ItemDetails"
	custom_minimum_size.x = 244
	size_flags_vertical = SIZE_EXPAND_FILL
	var panel := Ink.box(Ink.SURFACE, 14, 14)
	panel.border_width_left = 2
	panel.border_color = Ink.RULE
	add_theme_stylebox_override("panel", panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	add_child(column)
	_scroll.name = "DetailScroll"
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.accessibility_name = "Item details"
	_scroll.gui_input.connect(_scroll_input)
	var bar := _scroll.get_v_scroll_bar()
	bar.focus_mode = FOCUS_NONE
	bar.visibility_changed.connect(_update_scroll_focus)
	column.add_child(_scroll)
	_text.size_flags_horizontal = SIZE_EXPAND_FILL
	_text.add_theme_constant_override("separation", 9)
	_scroll.add_child(_text)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	_text.add_child(header)
	_plate.custom_minimum_size = Vector2(72, 72)
	_plate.size_flags_vertical = SIZE_SHRINK_CENTER
	header.add_child(_plate)
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.mouse_filter = MOUSE_FILTER_IGNORE
	_plate.add_child(_icon)
	_plate.hide()
	var meta := VBoxContainer.new()
	meta.size_flags_horizontal = SIZE_EXPAND_FILL
	meta.size_flags_vertical = SIZE_SHRINK_CENTER
	meta.add_theme_constant_override("separation", 2)
	header.add_child(meta)
	_add_text(meta, _title, 28, Ink.INK)
	Ink.heading(_title, 28)
	_add_text(meta, _type, 15, Ink.SELECT)
	_title.text = "No item selected"
	_add_text(_text, _description, 18, Ink.INK)
	_add_text(_text, _numbers, 17, Ink.SECONDARY)
	var effects := Ink.box(Ink.EFFECT_SURFACE, 10, 7)
	effects.border_width_left = 2
	effects.border_color = Ink.RULE
	_numbers.add_theme_stylebox_override("normal", effects)
	_compare_panel.name = "CompareBox"
	_compare_panel.mouse_filter = MOUSE_FILTER_IGNORE
	var cmp_style := Ink.box(Ink.EFFECT_SURFACE, 10, 8)
	cmp_style.border_width_left = 2
	cmp_style.border_color = GearCompare.BRASS
	_compare_panel.add_theme_stylebox_override("panel", cmp_style)
	_compare_box.mouse_filter = MOUSE_FILTER_IGNORE
	_compare_box.add_theme_constant_override("separation", 3)
	_compare_panel.add_child(_compare_box)
	_compare_panel.hide()
	_text.add_child(_compare_panel)
	_add_text(_text, _status, 17, Ink.SECONDARY)
	_add_text(_text, _restriction, 16, Ink.SELECT)
	bar.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	_update_scroll_focus()
	actions.name = "Actions"
	actions.add_theme_constant_override("h_separation", 6)
	actions.add_theme_constant_override("v_separation", 6)
	column.add_child(actions)
	_compare_popup = GearCompare.ComparePopup.new()
	_compare_popup.top_level = true
	add_child(_compare_popup)
	visibility_changed.connect(func() -> void:
		if not is_visible_in_tree() and _compare_popup != null:
			_compare_popup.clear())

func _add_text(parent: Container, label: Label, pixels: int, color: Color) -> void:
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	label.visible = label == _title

func set_compact(compact: bool) -> void:
	if compact == _compact: return
	_compact = compact
	_plate.custom_minimum_size = Vector2(44, 44) if compact else Vector2(72, 72)
	_text.add_theme_constant_override("separation", 4 if compact else 9)
	_title.add_theme_font_size_override("font_size", 23 if compact else 28)
	_description.add_theme_font_size_override("font_size", 15 if compact else 18)
	_numbers.add_theme_font_size_override("font_size", 15 if compact else 17)
	_status.add_theme_font_size_override("font_size", 15 if compact else 17)
	_restriction.add_theme_font_size_override("font_size", 14 if compact else 16)
	for label in [_description, _numbers, _status, _restriction]: label.add_theme_constant_override("line_spacing", 0 if compact else 2)
	_apply_compare(_selected.get("compare", {}))

func _update_scroll_focus() -> void:
	_scroll.focus_mode = FOCUS_ALL if _scroll.get_v_scroll_bar().visible else FOCUS_NONE

func _scroll_input(event: InputEvent) -> void:
	if not _scroll.has_focus(): return
	var step := 42
	var target := _scroll.scroll_vertical
	if event.is_action_pressed("ui_down", true): target += step
	elif event.is_action_pressed("ui_up", true): target -= step
	elif event.is_action_pressed("ui_page_down", true): target += maxi(step, int(_scroll.size.y) - step)
	elif event.is_action_pressed("ui_page_up", true): target -= maxi(step, int(_scroll.size.y) - step)
	else: return
	var before := _scroll.scroll_vertical
	_scroll.scroll_vertical = target
	# At the end, let directional navigation continue to the action row or shelves.
	if before != _scroll.scroll_vertical: _scroll.accept_event()

func focus_controls() -> void:
	if _scroll.focus_mode == FOCUS_ALL:
		_scroll.grab_focus()
		return
	for button in actions.get_children():
		if button.is_visible_in_tree() and not button.disabled:
			button.grab_focus()
			return

func present(data: Dictionary) -> void:
	if data == _selected: return
	if data.get("token") != _selected.get("token") or data.get("id") != _selected.get("id"):
		_scroll.scroll_vertical = 0
	_selected = data
	var rarity := str(data.get("rarity", "gear"))
	_icon.texture = data.get("icon")
	_plate.visible = _icon.texture != null
	if _plate.visible: _plate.add_theme_stylebox_override("panel", Ink.slot_paint(rarity, false))
	_title.text = str(data.get("name", "No item selected"))
	_type.text = str(data.get("kind", ""))
	var rank := int(data.get("level", 0))
	if rank > 0:
		_type.text += ("  ·  Level %d" if data.get("source") in ["run_worn", "run_pack"] else "  ·  Rank %d") % rank
	_type.visible = not _type.text.is_empty()
	_type.add_theme_color_override("font_color", Ink.accent(rarity))
	_description.text = str(data.get("detail", ""))
	_status.text = str(data.get("status", ""))
	_status.add_theme_color_override("font_color", data.get("tint", Ink.SECONDARY))
	_status.visible = not _status.text.is_empty()
	_description.visible = not _description.text.is_empty()
	_numbers.text = str(data.get("stats", ""))
	_numbers.visible = not _numbers.text.is_empty()
	_apply_compare(data.get("compare", {}))
	_restriction.text = str(data.get("restriction", ""))
	_restriction.visible = not _restriction.text.is_empty()


func _apply_compare(cmp: Variant) -> void:
	var valid := cmp is Dictionary and not (cmp as Dictionary).is_empty() and not bool((cmp as Dictionary).get("same_item", false))
	if not valid:
		_compare_panel.hide()
		if _compare_popup != null:
			_compare_popup.clear()
		return
	var d := cmp as Dictionary
	if _compact:
		_compare_panel.hide()
		if _compare_popup != null and is_visible_in_tree():
			_compare_popup.show_beside(self, d)
	else:
		if _compare_popup != null:
			_compare_popup.clear()
		GearCompare.populate_inline(_compare_box, d, false)
		_compare_panel.visible = _compare_box.get_child_count() > 0
