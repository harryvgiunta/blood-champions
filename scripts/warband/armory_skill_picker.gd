extends CanvasLayer
## One shared catalogue, one local reader. Browsing never changes a binding;
## even a click on the highlighted row only previews that skill.

signal dismissed
signal equipped(id: String, secondary: bool)

const Skills = preload("res://scripts/skills/skill_rules.gd")
const Icons = preload("res://scripts/skills/skill_icons.gd")
const Ledger = preload("res://scripts/ui/ledger_theme.gd")
const Frame = preload("res://scripts/ui/ledger_frame.gd")

var _frame: Frame
var _list: ScrollContainer
var _grid: GridContainer
var _buttons: Array[Button] = []
var _binding: Label
var _title: Label
var _timing: Label
var _picture: TextureRect
var _details: ScrollContainer
var _description: Label
var _growth: Label
var _equip: Button
var _equip_secondary: Button
var _selected := -1
var _current := ""
var _current_secondary := ""
var _reveal: Tween


func _ready() -> void:
	layer = 14
	hide()
	var veil := ColorRect.new()
	veil.color = Color(.025, .018, .012, .72)
	veil.theme = Ledger.get_theme()
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	veil.mouse_force_pass_scroll_events = false
	add_child(veil)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_frame = Frame.new()
	_frame.configure("Skill Lectern", "scroll", "F/G")
	veil.add_child(_frame)
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 12)
	_frame.body.add_child(page)
	var header := HBoxContainer.new()
	page.add_child(header)
	_label(header, "ARMORY   /   %d SKILLS" % Skills.lectern_ids.size(), 18, Ledger.INK_MUTED)
	_binding = _label(header, "", 21, Ledger.TEAL)
	_binding.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_binding.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var spread := HBoxContainer.new()
	spread.add_theme_constant_override("separation", 22)
	spread.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(spread)
	_list = _scroll(spread)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.size_flags_stretch_ratio = 1.24
	_grid = GridContainer.new()
	_grid.add_theme_constant_override("h_separation", 4)
	_grid.add_theme_constant_override("v_separation", 2)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_child(_grid)
	for index in Skills.lectern_ids.size():
		var id: String = Skills.lectern_ids[index]
		var option := Button.new()
		option.name = id
		option.icon = Icons.icon(id)
		option.expand_icon = true
		option.alignment = HORIZONTAL_ALIGNMENT_LEFT
		option.custom_minimum_size = Vector2(0, 43)
		option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		option.add_theme_constant_override("h_separation", 9)
		option.add_theme_font_size_override("font_size", 18)
		option.pressed.connect(_preview.bind(index))
		_grid.add_child(option)
		_buttons.append(option)
	_build_detail(spread)
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	page.add_child(footer)
	var hint := _label(footer, "Arrows to browse   ·   Enter equips F", 18, Ledger.INK_MUTED)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var cancel := Button.new()
	cancel.text = "Close   [Esc]"
	cancel.custom_minimum_size = Vector2(144, 49)
	cancel.add_theme_font_size_override("font_size", 18)
	cancel.pressed.connect(dismissed.emit)
	footer.add_child(cancel)
	_equip = _equip_button(footer, false)
	_equip_secondary = _equip_button(footer, true)
	get_viewport().size_changed.connect(_fit)


func _equip_button(parent: Control, secondary: bool) -> Button:
	var button := Button.new()
	button.theme_type_variation = &"PrimaryButton"
	button.custom_minimum_size = Vector2(166, 49)
	button.add_theme_font_size_override("font_size", 20)
	button.pressed.connect(_confirm.bind(secondary))
	parent.add_child(button)
	return button


func _build_detail(parent: Control) -> void:
	var inset := PanelContainer.new()
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(inset)
	var sheet := VBoxContainer.new()
	sheet.add_theme_constant_override("separation", 14)
	inset.add_child(sheet)
	var crest := PanelContainer.new()
	crest.add_theme_stylebox_override("panel", Ledger.iron_panel())
	sheet.add_child(crest)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	crest.add_child(row)
	_picture = TextureRect.new()
	_picture.custom_minimum_size = Vector2(106, 116)
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	row.add_child(_picture)
	var heading := VBoxContainer.new()
	heading.alignment = BoxContainer.ALIGNMENT_CENTER
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(heading)
	_title = _label(heading, "", 32, Ledger.BONE)
	_title.add_theme_font_override("font", Ledger.FONT_DISPLAY)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_timing = _label(heading, "", 18, Ledger.BONE)
	_details = _scroll(sheet)
	var copy := VBoxContainer.new()
	copy.add_theme_constant_override("separation", 9)
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_details.add_child(copy)
	_label(copy, "ON CAST   /   PRESS F OR G", 16, Ledger.BLOOD)
	_description = _label(copy, "", 22, Ledger.INK)
	_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label(copy, "LEVEL UP SKILL   /   MAX. %d" % Skills.MAX_LEVEL, 16, Ledger.BLOOD)
	_growth = _label(copy, "", 21, Ledger.INK)
	_growth.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var note := _label(sheet, "Works with any weapon. Your starter stays equipped.", 19, Ledger.TEAL)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_override("font", Ledger.FONT_ITALIC)


static func _label(parent: Control, text: String, points: int, ink: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", points)
	label.add_theme_color_override("font_color", ink)
	parent.add_child(label)
	return label


static func _scroll(parent: Control) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(scroll)
	return scroll


func _fit() -> void:
	var screen := get_viewport().get_visible_rect().size
	var bounds := (screen - Vector2(60, 40)).clamp(Vector2(920, 684), Vector2(1220, 860))
	_grid.columns = 2 if bounds.x >= 1110 else 1
	_frame.size = bounds
	var factor := minf(1.0, minf(screen.x / bounds.x, screen.y / bounds.y))
	_frame.scale = Vector2.ONE * factor
	_frame.position = ((screen - bounds * factor) * .5).round()
	if visible:
		_scroll_to_preview.call_deferred()


static func binding_text(current: String, secondary_id: String) -> String:
	return "F: %s   ·   G: %s" % [_bound_title(current), _bound_title(secondary_id)]


static func _bound_title(id: String) -> String:
	return Skills.title(id) + ("" if Skills.lectern_ids.has(id) else " (retired)")


func sync_binding(current: String, secondary_id: String) -> void:
	if current == _current and secondary_id == _current_secondary: return
	_current = current
	_current_secondary = secondary_id
	_binding.text = "Equipped    " + binding_text(current, secondary_id)
	for i in _buttons.size():
		var id: String = Skills.lectern_ids[i]
		var tag := ""
		if id == current: tag = "   [F/G]" if id == secondary_id else "   [F]"
		elif id == secondary_id: tag = "   [G]"
		_buttons[i].text = Skills.title(id) + tag
	if visible: _preview(_selected)


func open(current: String, secondary_id: String) -> void:
	sync_binding(current, secondary_id)
	show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_fit()
	_preview(Skills.lectern_ids.find(current))


func _scroll_to_preview() -> void:
	if visible:
		_list.ensure_control_visible(_buttons[_selected])


func _preview(index: int) -> void:
	if _selected >= 0:
		_buttons[_selected].theme_type_variation = &""
	_selected = clampi(index, 0, _buttons.size() - 1)
	var button := _buttons[_selected]
	button.theme_type_variation = &"PrimaryButton"
	button.grab_focus()
	_scroll_to_preview()
	var id: String = Skills.lectern_ids[_selected]
	_title.text = Skills.title(id)
	_title.add_theme_color_override("font_color", Skills.color(id))
	_picture.texture = button.icon
	_timing.text = str(Skills.cooldown(id)) + " s base cooldown"
	_description.text = Skills.description(id)
	_growth.text = Skills.growth(id)
	_details.scroll_vertical = 0
	_equip.disabled = id == _current
	_equip.text = "Equipped on F" if _equip.disabled else "Equip on F"
	_equip_secondary.disabled = id == _current_secondary
	_equip_secondary.text = "Equipped on G" if _equip_secondary.disabled else "Equip on G"
	if _reveal != null: _reveal.kill()
	_picture.modulate.a = .45
	_reveal = create_tween()
	_reveal.tween_property(_picture, "modulate:a", 1.0, .15).set_trans(Tween.TRANS_SINE)


func _confirm(secondary: bool) -> void:
	if visible and not (_equip_secondary if secondary else _equip).disabled:
		equipped.emit(Skills.lectern_ids[_selected], secondary)


func _input(event: InputEvent) -> void:
	# Own keyboard events before the world's R/revive handler. Leave pointer
	# events to the full-screen Control and its scrollable children.
	if not visible or not event is InputEventKey: return
	get_viewport().set_input_as_handled()
	if not event.pressed: return
	match event.keycode:
		KEY_ESCAPE:
			if not event.echo: dismissed.emit()
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_F, KEY_G:
			if not event.echo: _confirm(event.keycode == KEY_G)
		KEY_RIGHT: _preview(_selected + 1)
		KEY_LEFT: _preview(_selected - 1)
		KEY_UP: _preview(_selected - _grid.columns)
		KEY_DOWN: _preview(_selected + _grid.columns)
		KEY_TAB: _preview(wrapi(_selected + (-1 if event.shift_pressed else 1), 0, _buttons.size()))
		KEY_HOME: _preview(0)
		KEY_END: _preview(_buttons.size() - 1)
		KEY_PAGEUP: _details.scroll_vertical -= 130
		KEY_PAGEDOWN: _details.scroll_vertical += 130
