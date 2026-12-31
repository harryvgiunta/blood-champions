class_name SpellbookBoard
extends VBoxContainer
## Interactive Spellbook & Hotbar Reorganizer embedded in the player sheet (I / U).
## Shows all 7 active hotbar boxes on top and every unlocked/granted active skill
## below with effortless drag-and-drop (with live drag ghost, swap, and drag-off
## unbind), single-click binding/auto-advance, 1-click slot pills, and right-click
## clearing so managing any number of skills feels instant and fluid.

signal bind_requested(slot_key: String, skill_id: String)

const Ink = preload("res://scripts/ui/inventory_style.gd")
const LecternTree = preload("res://scripts/roguelite/lectern_tree.gd")
const Skills = preload("res://scripts/skills/skill_rules.gd")
const SkillIcons = preload("res://scripts/skills/skill_icons.gd")

const HOTBAR_EMPTY_BORDER := Color("3b4442")
const HOTBAR_FILLED_BORDER := Color("8ca9a5")
const HOTBAR_HOVER_BORDER := Color("bfd8d2")
const HOTBAR_DRAG_READY_BORDER := Color("c9b179")
const HOTBAR_DROP_ACTIVE_BORDER := Color("ffe38a")
const CARD_BOUND_BG := Color("1c2627f5")
const CARD_BOUND_BORDER := Color("c9b179")
const CARD_STORED_BG := Color("171d1df5")
const CARD_STORED_BORDER := Color("435050")
const CARD_HOVER_BG := Color("233032f8")
const CARD_HOVER_BORDER := Color("9dc2bc")
const UNBIND_ZONE_BORDER := Color("e2a85c")
const RANK_INK := Color("9be0a8")
const BADGE_BG := Color("0d1214")
const STORED_BADGE_BG := Color("242e30")

var hotbar_cards: Dictionary = {}
var spell_cards: Dictionary = {}

var _selected_slot := "f"
var _compact := false
var _hotbar_row: HBoxContainer
var _hint_label: Label
var _clear_button: Button
var _tally_label: Label
var _scroll_frame: PanelContainer
var _scroll: ScrollContainer
var _grid: GridContainer
var _empty_panel: PanelContainer
var _bound_by_slot: Dictionary = {}
var _is_staff := false
var _drag_kind := ""
var _drag_from_slot := ""


class SpellbookDropScroll extends ScrollContainer:
	var owner_board

	func _init(board) -> void:
		owner_board = board

	func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
		return owner_board._can_drop_unbind(data)

	func _drop_data(_at_position: Vector2, data: Variant) -> void:
		owner_board._drop_unbind(data)


class HotbarSlot extends PanelContainer:
	var owner_board
	var slot_key := ""
	var skill_id := ""
	var rank := 0
	var selected := false
	var is_staff := false

	var _key_pill: Label
	var _rank_lbl: Label
	var _icon: TextureRect
	var _dash: Label
	var _name_lbl: Label
	var _hovering := false
	var _drop_hover := false
	var _press_active := false
	var _press_pos := Vector2.ZERO

	func _init(board, key: String) -> void:
		owner_board = board
		slot_key = key
		name = "HotbarSlot_" + key
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		custom_minimum_size = Vector2(0, 96)
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 4)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(col)

		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 4)
		top.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(top)

		_key_pill = Label.new()
		_key_pill.text = str(LecternTree.HOTKEY_LABELS[key])
		_key_pill.add_theme_font_override("font", Ink.DISPLAY)
		_key_pill.add_theme_font_size_override("font_size", 12 if key == "rmb" else 13)
		_key_pill.add_theme_color_override("font_color", Ink.SELECT)
		var kp_box := Ink.box(BADGE_BG, 5, 1)
		kp_box.set_border_width_all(1)
		kp_box.border_color = Color(Ink.SELECT, 0.72)
		kp_box.set_corner_radius_all(3)
		_key_pill.add_theme_stylebox_override("normal", kp_box)
		_key_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(_key_pill)

		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(spacer)

		_rank_lbl = Label.new()
		_rank_lbl.add_theme_font_size_override("font_size", 11)
		_rank_lbl.add_theme_color_override("font_color", RANK_INK)
		_rank_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(_rank_lbl)

		var mid := CenterContainer.new()
		mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
		mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(mid)

		_icon = TextureRect.new()
		_icon.custom_minimum_size = Vector2(38, 38)
		_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mid.add_child(_icon)

		_dash = Label.new()
		_dash.text = "—"
		_dash.add_theme_font_size_override("font_size", 18)
		_dash.add_theme_color_override("font_color", Color(Ink.SECONDARY, 0.45))
		_dash.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mid.add_child(_dash)

		_name_lbl = Label.new()
		_name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_name_lbl.add_theme_font_size_override("font_size", 12)
		_name_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
		_name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(_name_lbl)

		mouse_entered.connect(_on_mouse_entered)
		mouse_exited.connect(_on_mouse_exited)

	func _on_mouse_entered() -> void:
		_hovering = true
		_refresh_panel_style()

	func _on_mouse_exited() -> void:
		_hovering = false
		_drop_hover = false
		_refresh_panel_style()

	func refresh_drag_visual(active_drag: bool) -> void:
		if not active_drag:
			_drop_hover = false
		_refresh_panel_style()

	func _refresh_panel_style() -> void:
		var filled := not skill_id.is_empty()
		var dragging_any: bool = not str(owner_board._drag_kind).is_empty()
		var bg := Color("2b3330") if selected else (Color("212b2cf0") if filled else Ink.EMPTY)
		if _drop_hover:
			bg = Color("3a4236f5")
		elif _hovering:
			bg = bg.lightened(0.08)
		var box := Ink.box(bg, 7, 6)
		box.set_corner_radius_all(4)
		if _drop_hover:
			box.set_border_width_all(2)
			box.border_color = HOTBAR_DROP_ACTIVE_BORDER
		elif selected:
			box.set_border_width_all(2)
			box.border_color = Ink.SELECT
		elif dragging_any and str(owner_board._drag_from_slot) != slot_key:
			box.set_border_width_all(2)
			box.border_color = HOTBAR_DRAG_READY_BORDER
		else:
			box.set_border_width_all(1)
			box.border_color = HOTBAR_HOVER_BORDER if _hovering else (HOTBAR_FILLED_BORDER if filled else HOTBAR_EMPTY_BORDER)
		add_theme_stylebox_override("panel", box)

	func apply_state(sk: String, eff_rank: int, is_sel: bool, staff_held: bool, compact: bool) -> void:
		skill_id = sk
		rank = eff_rank
		selected = is_sel
		is_staff = staff_held
		custom_minimum_size.y = 78 if compact else 96
		_icon.custom_minimum_size = Vector2(30, 30) if compact else Vector2(38, 38)
		var filled := not sk.is_empty()
		_icon.visible = filled
		_dash.visible = not filled
		if filled:
			_icon.texture = SkillIcons.icon(sk)
			_name_lbl.text = Skills.title(sk)
			_name_lbl.add_theme_color_override("font_color", Ink.INK)
			_rank_lbl.text = "Lv %d" % eff_rank if eff_rank > 0 else ""
			_rank_lbl.add_theme_color_override("font_color", RANK_INK)
			tooltip_text = "[%s] %s (Lv %d)\nDrag to another box to swap · Drag down into Spellbook or Right-click to clear" % [
				str(LecternTree.HOTKEY_LABELS[slot_key]), Skills.title(sk), maxi(1, eff_rank)]
		else:
			_icon.texture = null
			_name_lbl.text = "Staff Cast" if (slot_key == "rmb" and not staff_held) else "Empty"
			_name_lbl.add_theme_color_override("font_color", Color(Ink.SECONDARY, 0.55))
			_rank_lbl.text = "Staff" if (slot_key == "rmb" and not staff_held) else ""
			_rank_lbl.add_theme_color_override("font_color", Color(Ink.SECONDARY, 0.55))
			if slot_key == "rmb" and not staff_held:
				tooltip_text = "[RMB] Staff Spell slot (fires when holding a staff; melee/bow uses RMB to guard or volley)."
			else:
				tooltip_text = "[%s] Empty hotbar slot. Click to select, then click any spell below — or drag a spell here." % str(LecternTree.HOTKEY_LABELS[slot_key])
		_refresh_panel_style()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
				owner_board._request_clear(slot_key)
				accept_event()
				return
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_press_active = true
					_press_pos = mb.position
				elif _press_active:
					_press_active = false
					var is_dragging := get_viewport() != null and get_viewport().gui_is_dragging()
					if not is_dragging and mb.position.distance_to(_press_pos) < 10.0:
						if mb.shift_pressed and slot_key != owner_board.selected_slot():
							owner_board._swap_slots(owner_board.selected_slot(), slot_key)
						else:
							owner_board.select_slot(slot_key)
						accept_event()

	func _get_drag_data(_at_position: Vector2) -> Variant:
		if skill_id.is_empty():
			return null
		_press_active = false
		if DisplayServer.get_name() != "headless":
			set_drag_preview(owner_board._make_drag_preview(skill_id, str(LecternTree.HOTKEY_LABELS[slot_key])))
		return {"kind": "hotbar_skill", "slot": slot_key, "skill": skill_id}

	func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
		if not (data is Dictionary):
			return false
		var d := data as Dictionary
		var ok := str(d.get("kind", "")) in ["spellbook_skill", "hotbar_skill"] and not str(d.get("skill", "")).is_empty()
		if ok and not _drop_hover:
			_drop_hover = true
			_refresh_panel_style()
		return ok

	func _drop_data(_at_position: Vector2, data: Variant) -> void:
		_drop_hover = false
		_refresh_panel_style()
		if not (data is Dictionary):
			return
		var d := data as Dictionary
		var sk := str(d.get("skill", ""))
		if sk.is_empty():
			return
		if str(d.get("kind", "")) == "hotbar_skill" and str(d.get("slot", "")) == slot_key:
			owner_board.select_slot(slot_key)
			return
		owner_board._select_slot_silent(slot_key)
		owner_board._request_bind(slot_key, sk)


class SpellCard extends PanelContainer:
	var owner_board
	var skill_id := ""
	var bound_slots: Array[String] = []
	var quick_bind_button: Button
	var slot_pills: Dictionary = {}

	var _status_pill: Label
	var _hovering := false
	var _press_active := false
	var _press_pos := Vector2.ZERO

	func _init(board, sk: String, eff_rank: int, cd: float, source_tag: String, bound: Array[String], selected_slot: String) -> void:
		owner_board = board
		skill_id = sk
		bound_slots.assign(bound)
		name = "SpellCard_" + sk
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

		var is_bound := not bound_slots.is_empty()
		_refresh_card_style()

		var root_col := VBoxContainer.new()
		root_col.add_theme_constant_override("separation", 7)
		root_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(root_col)

		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 10)
		top.size_flags_vertical = Control.SIZE_EXPAND_FILL
		top.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root_col.add_child(top)

		var plate := PanelContainer.new()
		plate.custom_minimum_size = Vector2(48, 48)
		plate.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		plate.add_theme_stylebox_override("panel", Ink.slot_paint("legendary" if is_bound else "ability", false))
		plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(plate)

		var icon := TextureRect.new()
		icon.texture = SkillIcons.icon(sk)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		plate.add_child(icon)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 2)
		info.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(info)

		var title_row := HBoxContainer.new()
		title_row.add_theme_constant_override("separation", 8)
		title_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		info.add_child(title_row)

		var title := Label.new()
		title.text = Skills.title(sk)
		Ink.heading(title, 20)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.autowrap_mode = TextServer.AUTOWRAP_OFF
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		title.mouse_filter = Control.MOUSE_FILTER_IGNORE
		title_row.add_child(title)

		_status_pill = Label.new()
		_status_pill.add_theme_font_size_override("font_size", 11)
		_status_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var pill_box := Ink.box(BADGE_BG if is_bound else STORED_BADGE_BG, 6, 2)
		pill_box.set_corner_radius_all(3)
		pill_box.set_border_width_all(1)
		if is_bound:
			var labels := PackedStringArray()
			for s: String in bound_slots:
				labels.append("[%s]" % str(LecternTree.HOTKEY_LABELS[s]))
			_status_pill.text = "HOTBAR " + " ".join(labels)
			_status_pill.add_theme_color_override("font_color", Ink.SELECT)
			pill_box.border_color = Color(Ink.SELECT, 0.72)
		else:
			_status_pill.text = "SPELLBOOK"
			_status_pill.add_theme_color_override("font_color", Ink.SECONDARY)
			pill_box.border_color = Color(Ink.SECONDARY, 0.28)
		_status_pill.add_theme_stylebox_override("normal", pill_box)
		title_row.add_child(_status_pill)

		var meta := Label.new()
		meta.text = "Lv %d  ·  CD %ss  ·  %s" % [maxi(1, eff_rank), String.num(cd, 2), source_tag]
		meta.add_theme_font_size_override("font_size", 13)
		meta.add_theme_color_override("font_color", Ink.SECONDARY)
		meta.autowrap_mode = TextServer.AUTOWRAP_OFF
		meta.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
		info.add_child(meta)

		var desc := Label.new()
		desc.text = Skills.description(sk)
		desc.add_theme_font_size_override("font_size", 13)
		desc.add_theme_color_override("font_color", Ink.INK)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		info.add_child(desc)

		var actions := HBoxContainer.new()
		actions.add_theme_constant_override("separation", 4)
		root_col.add_child(actions)

		quick_bind_button = Button.new()
		quick_bind_button.name = "QuickBind_" + sk
		quick_bind_button.custom_minimum_size = Vector2(114, 28)
		quick_bind_button.add_theme_font_size_override("font_size", 13)
		quick_bind_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		quick_bind_button.pressed.connect(func() -> void: owner_board._click_bind_spell(skill_id))
		actions.add_child(quick_bind_button)

		var gap := Control.new()
		gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		actions.add_child(gap)

		for slot_key: String in LecternTree.HOTKEYS:
			var pill := Button.new()
			pill.name = "Pill_%s_%s" % [sk, slot_key]
			pill.text = str(LecternTree.HOTKEY_LABELS[slot_key])
			pill.toggle_mode = true
			var on_slot := slot_key in bound_slots
			pill.button_pressed = on_slot
			pill.custom_minimum_size = Vector2(42 if slot_key == "rmb" else 28, 28)
			pill.add_theme_font_size_override("font_size", 12)
			pill.tooltip_text = ("Unbind %s from [%s]" if on_slot else "Assign %s to [%s]") % [
				Skills.title(sk), str(LecternTree.HOTKEY_LABELS[slot_key])]
			pill.pressed.connect(_on_pill_pressed.bind(slot_key))
			actions.add_child(pill)
			slot_pills[slot_key] = pill

		refresh_selected_slot(selected_slot)
		tooltip_text = "Click to bind to the selected hotbar box · Drag onto any hotbar box · Right-click to unbind"
		mouse_entered.connect(func() -> void:
			_hovering = true
			_refresh_card_style())
		mouse_exited.connect(func() -> void:
			_hovering = false
			_refresh_card_style())

	func _refresh_card_style() -> void:
		var is_bound := not bound_slots.is_empty()
		var bg := CARD_HOVER_BG if _hovering else (CARD_BOUND_BG if is_bound else CARD_STORED_BG)
		var box := Ink.box(bg, 10, 9)
		box.set_corner_radius_all(4)
		box.set_border_width_all(1)
		box.border_color = CARD_HOVER_BORDER if _hovering else (CARD_BOUND_BORDER if is_bound else CARD_STORED_BORDER)
		add_theme_stylebox_override("panel", box)

	func _on_pill_pressed(slot_key: String) -> void:
		var was_bound := slot_key in bound_slots
		(slot_pills[slot_key] as Button).set_pressed_no_signal(was_bound)
		if was_bound:
			owner_board._request_clear(slot_key)
		else:
			owner_board._select_slot_silent(slot_key)
			owner_board._request_bind(slot_key, skill_id)

	func refresh_selected_slot(selected_slot: String) -> void:
		var lbl := str(LecternTree.HOTKEY_LABELS[selected_slot])
		if selected_slot in bound_slots:
			quick_bind_button.text = "ON [%s]" % lbl
			quick_bind_button.disabled = true
		elif not bound_slots.is_empty():
			quick_bind_button.text = "SWAP -> [%s]" % lbl
			quick_bind_button.disabled = false
		else:
			quick_bind_button.text = "BIND -> [%s]" % lbl
			quick_bind_button.disabled = false

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
				if not bound_slots.is_empty():
					owner_board._request_clear(bound_slots[0])
					accept_event()
				return
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_press_active = true
					_press_pos = mb.position
				elif _press_active:
					_press_active = false
					var is_dragging := get_viewport() != null and get_viewport().gui_is_dragging()
					if not is_dragging and mb.position.distance_to(_press_pos) < 10.0:
						owner_board._click_bind_spell(skill_id)
						accept_event()

	func _get_drag_data(_at_position: Vector2) -> Variant:
		_press_active = false
		if DisplayServer.get_name() != "headless":
			set_drag_preview(owner_board._make_drag_preview(skill_id, ""))
		return {"kind": "spellbook_skill", "skill": skill_id}

	func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
		return owner_board._can_drop_unbind(data)

	func _drop_data(_at_position: Vector2, data: Variant) -> void:
		owner_board._drop_unbind(data)


func _init() -> void:
	name = "SpellbookBoard"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)

	# 1. Active Hotbar section
	var hotbar_head := _section_bar("ACTIVE HOTBAR")
	_clear_button = Button.new()
	_clear_button.name = "ClearSelectedSlot"
	_clear_button.text = "Clear [F]"
	_clear_button.custom_minimum_size = Vector2(104, 28)
	_clear_button.add_theme_font_size_override("font_size", 13)
	_clear_button.pressed.connect(func() -> void: _request_clear(_selected_slot))
	hotbar_head.add_child(_clear_button)
	add_child(hotbar_head)

	_hint_label = Label.new()
	_hint_label.add_theme_font_size_override("font_size", 13)
	_hint_label.add_theme_color_override("font_color", Ink.SECONDARY)
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_hint_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(_hint_label)

	_hotbar_row = HBoxContainer.new()
	_hotbar_row.name = "HotbarSlots"
	_hotbar_row.add_theme_constant_override("separation", 8)
	_hotbar_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_hotbar_row)
	for slot_key: String in LecternTree.HOTKEYS:
		var slot := HotbarSlot.new(self, slot_key)
		_hotbar_row.add_child(slot)
		hotbar_cards[slot_key] = slot

	# 2. Spellbook section (all unlocked & granted active skills)
	var book_head := _section_bar("SPELLBOOK")
	_tally_label = Label.new()
	_tally_label.name = "SpellbookTally"
	_tally_label.add_theme_font_size_override("font_size", 14)
	_tally_label.add_theme_color_override("font_color", Ink.SECONDARY)
	book_head.add_child(_tally_label)
	add_child(book_head)

	_scroll_frame = PanelContainer.new()
	_scroll_frame.name = "SpellbookDropFrame"
	_scroll_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_refresh_scroll_frame(false)
	add_child(_scroll_frame)

	_scroll = SpellbookDropScroll.new(self)
	_scroll.name = "SpellbookScroll"
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll_frame.add_child(_scroll)

	var scroll_body := VBoxContainer.new()
	scroll_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll_body.add_theme_constant_override("separation", 8)
	_scroll.add_child(scroll_body)

	_grid = GridContainer.new()
	_grid.name = "SpellbookGrid"
	_grid.columns = 2
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	scroll_body.add_child(_grid)

	_empty_panel = PanelContainer.new()
	_empty_panel.name = "SpellbookEmpty"
	var ebox := Ink.box(Ink.SURFACE, 16, 14)
	ebox.set_border_width_all(1)
	ebox.border_color = CARD_STORED_BORDER
	_empty_panel.add_theme_stylebox_override("panel", ebox)
	var elbl := Label.new()
	elbl.text = "No active skills unlocked yet.\nClear floors for Skill Points & end-of-level Skill Chests (press T to view your tree), or equip a spell-granting weapon or item."
	elbl.add_theme_font_size_override("font_size", 15)
	elbl.add_theme_color_override("font_color", Ink.SECONDARY)
	elbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	elbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_panel.add_child(elbl)
	_empty_panel.hide()
	scroll_body.add_child(_empty_panel)

	resized.connect(_update_columns)
	_refresh_selection_chrome()


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_BEGIN:
		var vp := get_viewport()
		var data: Variant = vp.gui_get_drag_data() if vp != null else null
		if data is Dictionary:
			var kind := str((data as Dictionary).get("kind", ""))
			if kind in ["spellbook_skill", "hotbar_skill"]:
				_drag_kind = kind
				_drag_from_slot = str((data as Dictionary).get("slot", ""))
				_refresh_drag_chrome()
	elif what == NOTIFICATION_DRAG_END:
		if not _drag_kind.is_empty():
			_drag_kind = ""
			_drag_from_slot = ""
			_refresh_drag_chrome()


func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	return _can_drop_unbind(data)


func _drop_data(_at_position: Vector2, data: Variant) -> void:
	_drop_unbind(data)


func _can_drop_unbind(data: Variant) -> bool:
	if not (data is Dictionary):
		return false
	var d := data as Dictionary
	return str(d.get("kind", "")) == "hotbar_skill" and not str(d.get("slot", "")).is_empty()


func _drop_unbind(data: Variant) -> void:
	if not _can_drop_unbind(data):
		return
	var from_slot := str((data as Dictionary).get("slot", ""))
	if not from_slot.is_empty():
		_request_clear(from_slot)


func _refresh_scroll_frame(highlight_unbind: bool) -> void:
	if _scroll_frame == null:
		return
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.18, 0.14, 0.10, 0.25) if highlight_unbind else Color(0.0, 0.0, 0.0, 0.0)
	box.border_color = UNBIND_ZONE_BORDER if highlight_unbind else Color(0.0, 0.0, 0.0, 0.0)
	box.set_border_width_all(2 if highlight_unbind else 0)
	box.set_corner_radius_all(4)
	box.content_margin_left = 4 if highlight_unbind else 0
	box.content_margin_right = 4 if highlight_unbind else 0
	box.content_margin_top = 4 if highlight_unbind else 0
	box.content_margin_bottom = 4 if highlight_unbind else 0
	_scroll_frame.add_theme_stylebox_override("panel", box)


func _refresh_drag_chrome() -> void:
	var dragging := not _drag_kind.is_empty()
	for slot in hotbar_cards.values():
		(slot as HotbarSlot).refresh_drag_visual(dragging)
	_refresh_scroll_frame(_drag_kind == "hotbar_skill")
	if _drag_kind == "hotbar_skill" and not _drag_from_slot.is_empty():
		var from_lbl := str(LecternTree.HOTKEY_LABELS.get(_drag_from_slot, _drag_from_slot.to_upper()))
		_hint_label.text = "Dragging [%s]  ·  Drop onto another box to swap, or drop down into Spellbook to clear." % from_lbl
		_hint_label.add_theme_color_override("font_color", UNBIND_ZONE_BORDER)
	elif _drag_kind == "spellbook_skill":
		_hint_label.text = "Drop onto any hotbar box above to bind or swap."
		_hint_label.add_theme_color_override("font_color", Ink.SELECT)
	else:
		_hint_label.add_theme_color_override("font_color", Ink.SECONDARY)
		_refresh_selection_chrome()


func _section_bar(words: String) -> HBoxContainer:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 10)
	var label := Label.new()
	label.text = words
	Ink.heading(label, 21)
	bar.add_child(label)
	var line := ColorRect.new()
	line.color = Color(Ink.SECONDARY, 0.25)
	line.custom_minimum_size.y = 1
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(line)
	return bar


func selected_slot() -> String:
	return _selected_slot


func _select_slot_silent(slot_key: String) -> void:
	if slot_key in LecternTree.HOTKEYS:
		_selected_slot = slot_key


func select_slot(slot_key: String) -> void:
	if slot_key not in LecternTree.HOTKEYS:
		return
	_selected_slot = slot_key
	_refresh_selection_chrome()
	for sk_key: String in hotbar_cards:
		var slot: HotbarSlot = hotbar_cards[sk_key]
		slot.apply_state(slot.skill_id, slot.rank, sk_key == _selected_slot, _is_staff, _compact)
	for card in spell_cards.values():
		(card as SpellCard).refresh_selected_slot(_selected_slot)


func set_compact(compact: bool) -> void:
	if _compact == compact:
		return
	_compact = compact
	add_theme_constant_override("separation", 6 if compact else 10)
	_update_columns()
	for sk_key: String in hotbar_cards:
		var slot: HotbarSlot = hotbar_cards[sk_key]
		slot.apply_state(slot.skill_id, slot.rank, sk_key == _selected_slot, _is_staff, _compact)


func _update_columns() -> void:
	if _grid == null:
		return
	_grid.columns = 1 if (_compact or size.x < 860.0) else 2


func _refresh_selection_chrome() -> void:
	var lbl := str(LecternTree.HOTKEY_LABELS[_selected_slot])
	_hint_label.text = "Selected box: [%s]  ·  Click any spell to bind, drag between boxes to swap, or drag down / right-click to clear." % lbl
	_clear_button.text = "Clear [%s]" % lbl
	_clear_button.disabled = str(_bound_by_slot.get(_selected_slot, "")).is_empty()


func _next_empty_slot_after(just_filled: String) -> String:
	var keys: Array = LecternTree.HOTKEYS
	var start := keys.find(just_filled)
	for offset in range(1, keys.size()):
		var k := str(keys[(start + offset) % keys.size()])
		if k == "rmb" and not _is_staff:
			continue
		if str(_bound_by_slot.get(k, "")).is_empty():
			return k
	return ""


func _click_bind_spell(skill_id: String) -> void:
	if skill_id.is_empty():
		return
	if str(_bound_by_slot.get(_selected_slot, "")) == skill_id:
		return
	var was_on_bar := false
	for sk_v in _bound_by_slot.values():
		if str(sk_v) == skill_id:
			was_on_bar = true
			break
	var target_slot := _selected_slot
	if not was_on_bar:
		var next_empty := _next_empty_slot_after(target_slot)
		if not next_empty.is_empty():
			_selected_slot = next_empty
	_request_bind(target_slot, skill_id)


func _swap_slots(slot_a: String, slot_b: String) -> void:
	if slot_a == slot_b or slot_a not in LecternTree.HOTKEYS or slot_b not in LecternTree.HOTKEYS:
		return
	var sk_a := str(_bound_by_slot.get(slot_a, ""))
	var sk_b := str(_bound_by_slot.get(slot_b, ""))
	if not sk_a.is_empty():
		_select_slot_silent(slot_b)
		_request_bind(slot_b, sk_a)
	elif not sk_b.is_empty():
		_select_slot_silent(slot_a)
		_request_bind(slot_a, sk_b)


func _request_bind(slot_key: String, skill_id: String) -> void:
	bind_requested.emit(slot_key, skill_id)


func _request_clear(slot_key: String) -> void:
	if not str(_bound_by_slot.get(slot_key, "")).is_empty():
		bind_requested.emit(slot_key, "")


func _make_drag_preview(skill_id: String, key_tag: String) -> Control:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := Ink.box(Color("222b2cf0"), 8, 6)
	box.set_border_width_all(2)
	box.border_color = Ink.SELECT
	box.set_corner_radius_all(4)
	panel.add_theme_stylebox_override("panel", box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(row)
	var icon := TextureRect.new()
	icon.texture = SkillIcons.icon(skill_id)
	icon.custom_minimum_size = Vector2(36, 36)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(icon)
	var lbl := Label.new()
	lbl.text = ("[%s] " % key_tag if not key_tag.is_empty() else "") + Skills.title(skill_id)
	lbl.add_theme_font_override("font", Ink.DISPLAY)
	lbl.add_theme_font_size_override("font_size", 16)
	lbl.add_theme_color_override("font_color", Ink.INK)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(lbl)
	return panel


func populate(body, run) -> void:
	_bound_by_slot.clear()
	_is_staff = is_instance_valid(body) and is_instance_valid(body.rig) and bool(body.rig.staff_active)
	var slots_of_skill: Dictionary = {}
	var known: Array[String] = []
	if is_instance_valid(run) and run.has_method("unlocked_active_skills"):
		for sk: String in run.unlocked_active_skills():
			if not known.has(sk):
				known.append(sk)
	for slot_key: String in LecternTree.HOTKEYS:
		var sk := ""
		if is_instance_valid(body) and body.has_method("skill_for_slot"):
			sk = str(body.skill_for_slot(slot_key))
		_bound_by_slot[slot_key] = sk
		if not sk.is_empty():
			if not slots_of_skill.has(sk):
				slots_of_skill[sk] = []
			(slots_of_skill[sk] as Array).append(slot_key)
			if not known.has(sk):
				known.append(sk)
		var eff_rank := 0
		if not sk.is_empty():
			eff_rank = maxi(1, int(run.effective_skill_level(sk))) if is_instance_valid(run) else maxi(1, Skills.level(body))
		(hotbar_cards[slot_key] as HotbarSlot).apply_state(sk, eff_rank, slot_key == _selected_slot, _is_staff, _compact)

	var bound_unique := slots_of_skill.size()
	var stored := maxi(0, known.size() - bound_unique)
	_tally_label.text = "%d unlocked  ·  %d on hotbar  ·  %d in spellbook" % [known.size(), bound_unique, stored]
	_tally_label.add_theme_color_override("font_color", Ink.SELECT if stored > 0 else Ink.SECONDARY)
	_refresh_selection_chrome()

	for child in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	spell_cards.clear()

	_empty_panel.visible = known.is_empty()
	_grid.visible = not known.is_empty()
	for sk: String in known:
		var eff_rank := maxi(1, int(run.effective_skill_level(sk))) if is_instance_valid(run) else maxi(1, Skills.level(body))
		var cd := float(run.effective_skill_cooldown(sk, eff_rank)) if (is_instance_valid(run) and run.has_method("effective_skill_cooldown")) else Skills.cooldown(sk, eff_rank)
		var source_tag: String = run.skill_source_label(sk) if (is_instance_valid(run) and run.has_method("skill_source_label")) else "Equipped"
		var bound_list: Array[String] = []
		for s: String in slots_of_skill.get(sk, []):
			bound_list.append(s)
		var card := SpellCard.new(self, sk, eff_rank, cd, source_tag, bound_list, _selected_slot)
		_grid.add_child(card)
		spell_cards[sk] = card
	_update_columns()
