class_name LecternPanel
extends Control
## Enormous Path of Exile / Diablo 2 interactive Visual Skill Tree Canvas.
##
## Displays all 120 nodes across 5 branches (single-branch focus OR full
## constellation overview), with glowing prerequisite edges, pan/zoom controls,
## 4 distinct node silhouettes (minor, notable, active skill, keystone),
## clickable prerequisite navigation, 70% gold refunds, and bottom hotkey bar.

const Ledger = preload("res://scripts/ui/ledger_theme.gd")
const LecternTree = preload("res://scripts/roguelite/lectern_tree.gd")
const GearStats = preload("res://scripts/roguelite/gear_stats.gd")
const SkillIcons = preload("res://scripts/skills/skill_icons.gd")
const PointerGate = preload("res://scripts/pointer_gate.gd")

const INK := Color(0.95, 0.90, 0.76)
const MUTED := Color(0.68, 0.62, 0.50)
const BRASS := Color(0.88, 0.73, 0.40)
const LOCKED_RED := Color(0.94, 0.45, 0.40)
const OK_GREEN := Color(0.54, 0.90, 0.62)
const KEYSTONE_GOLD := Color(1.0, 0.78, 0.28)

const BRANCH_OFFSETS := {
	"pyromancy": Vector2(0, 0),
	"necromancy": Vector2(1380, 0),
	"martial": Vector2(2760, 0),
	"dual_wield": Vector2(4140, 0),
	"marksman": Vector2(0, 1180),
	"vitality": Vector2(1380, 1180),
	"peddler": Vector2(2760, 1180),
	"portals": Vector2(4140, 1180),
}

var director = null
var _branch := "pyromancy"
var _selected_id := "fireball"
var _selected_slot := "f"
var _canvas: TreeCanvas
var _title_label: Label
var _status_label: Label
var _tab_buttons: Dictionary = {}
var _slot_buttons: Dictionary = {}
var _clear_slot_button: Button
var _inspector_box: VBoxContainer
var _node_count_label: Label


class TreeCanvas extends Control:
	var owner_panel
	var pan := Vector2.ZERO
	var zoom := 0.88
	var dragging := false
	var drag_start := Vector2.ZERO
	var pan_start := Vector2.ZERO
	var hovered_id := ""
	var visible_nodes: Array[String] = []
	var positions: Dictionary = {}  # id -> world Vector2
	var _icon_cache: Dictionary = {}

	func _init() -> void:
		clip_contents = true
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_CLICK

	func _world_to_screen(p: Vector2) -> Vector2:
		return size * 0.5 + (p + pan) * zoom

	func _screen_to_world(p: Vector2) -> Vector2:
		return (p - size * 0.5) / zoom - pan

	func rebuild_layout(branch_filter: String) -> void:
		visible_nodes.clear()
		positions.clear()
		for id: String in LecternTree.NODES:
			var node: Dictionary = LecternTree.NODES[id]
			var b := str(node.branch)
			if branch_filter != "all" and b != branch_filter:
				continue
			visible_nodes.append(id)
			var local_pos: Vector2 = node.pos
			if branch_filter == "all":
				positions[id] = local_pos + BRANCH_OFFSETS.get(b, Vector2.ZERO)
			else:
				positions[id] = local_pos
		center_view(branch_filter)
		queue_redraw()

	func center_view(branch_filter: String) -> void:
		if branch_filter == "all":
			zoom = 0.165
			pan = Vector2(-2070.0, -240.0)
		else:
			zoom = 0.72 if size.x < 900.0 else 0.78
			pan = Vector2(0.0, 365.0)
		queue_redraw()

	func focus_node(id: String) -> void:
		if positions.has(id):
			pan = -Vector2(positions[id])
			queue_redraw()

	func _node_radius(shape: String) -> float:
		match shape:
			"keystone": return 34.0
			"skill": return 28.0
			"notable": return 24.0
			_: return 18.0

	func _pick_node(screen_pos: Vector2) -> String:
		var world := _screen_to_world(screen_pos)
		var best := ""
		var best_d := INF
		for id: String in visible_nodes:
			var r := _node_radius(str(LecternTree.NODES[id].get("shape", "minor"))) + 8.0
			var d := world.distance_to(positions[id])
			if d <= r and d < best_d:
				best_d = d
				best = id
		return best

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
				zoom = clampf(zoom * 1.12, 0.20, 1.45)
				queue_redraw()
				accept_event()
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
				zoom = clampf(zoom / 1.12, 0.20, 1.45)
				queue_redraw()
				accept_event()
			elif mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					dragging = true
					drag_start = mb.position
					pan_start = pan
				else:
					if dragging and mb.position.distance_to(drag_start) < 6.0:
						var hit := _pick_node(mb.position)
						if not hit.is_empty():
							owner_panel._select_node(hit)
					dragging = false
				accept_event()
		elif event is InputEventMouseMotion:
			var mm := event as InputEventMouseMotion
			if dragging:
				pan = pan_start + (mm.position - drag_start) / zoom
				queue_redraw()
			else:
				var prev := hovered_id
				hovered_id = _pick_node(mm.position)
				if hovered_id != prev:
					queue_redraw()

	func _get_icon(skill_id: String) -> Texture2D:
		if not _icon_cache.has(skill_id):
			_icon_cache[skill_id] = SkillIcons.icon(skill_id)
		return _icon_cache[skill_id]

	func _draw() -> void:
		# Deep slate constellation background with subtle tier guide bands.
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.045, 0.048, 0.068, 0.98))
		var grid_col := Color(0.14, 0.16, 0.22, 0.28)
		var step := 140.0 * zoom
		if step >= 18.0:
			var ox := fmod(size.x * 0.5 + pan.x * zoom, step)
			var oy := fmod(size.y * 0.5 + pan.y * zoom, step)
			var x := ox
			while x < size.x:
				draw_line(Vector2(x, 0), Vector2(x, size.y), grid_col, 1.0)
				x += step
			var y := oy
			while y < size.y:
				draw_line(Vector2(0, y), Vector2(size.x, y), grid_col, 1.0)
				y += step

		var data: Dictionary = owner_panel._tree_state()
		var ranks: Dictionary = data.ranks
		var granted: Dictionary = data.granted
		var bonuses: Dictionary = data.bonuses
		var bound_slots: Dictionary = data.get("bound_slots", {})
		var purse := int(data.purse)
		var selected: String = owner_panel._selected_id
		var font := Ledger.FONT_BODY
		var dfont := Ledger.FONT_DISPLAY

		# Branch headers in full constellation view.
		if owner_panel._branch == "all":
			for b_id: String in LecternTree.BRANCHES:
				var center: Vector2 = _world_to_screen(BRANCH_OFFSETS[b_id] + Vector2(0, 120))
				var bcol: Color = LecternTree.BRANCH_COLORS[b_id]
				draw_string(dfont, center + Vector2(-110, 0), str(LecternTree.BRANCH_LABELS[b_id]),
					HORIZONTAL_ALIGNMENT_CENTER, 220, 18, bcol.lightened(0.2))

		# 1. Prerequisite edges behind nodes.
		for id: String in visible_nodes:
			var node: Dictionary = LecternTree.NODES[id]
			var to_pos := _world_to_screen(positions[id])
			var child_rank := int(ranks.get(id, 0)) + int(granted.get(str(node.get("skill", "")), 0))
			var branch_col: Color = LecternTree.BRANCH_COLORS.get(str(node.branch), BRASS)
			var prereqs: Dictionary = node.prereqs
			for req_id: String in prereqs:
				if not positions.has(req_id):
					continue
				var from_pos := _world_to_screen(positions[req_id])
				var req_node: Dictionary = LecternTree.NODES[req_id]
				var req_have := int(ranks.get(req_id, 0)) + int(granted.get(str(req_node.get("skill", "")), 0))
				var met := req_have >= int(prereqs[req_id])
				var col := Color(0.26, 0.28, 0.34, 0.55)
				var thick := 2.0
				if child_rank > 0 and met:
					col = branch_col.lightened(0.15)
					thick = 4.0
				elif met:
					col = Color(0.95, 0.80, 0.42, 0.78)
					thick = 3.0
				elif req_have > 0:
					col = branch_col.darkened(0.35)
					thick = 2.4
				draw_line(from_pos, to_pos, col, maxf(1.5, thick * zoom))

		# 2. Nodes (minor circle, notable diamond, skill square frame, keystone star).
		for id: String in visible_nodes:
			var node: Dictionary = LecternTree.NODES[id]
			var shape := str(node.get("shape", "minor"))
			var p := _world_to_screen(positions[id])
			var r := maxf(6.0, _node_radius(shape) * zoom)
			var branch_col: Color = LecternTree.BRANCH_COLORS.get(str(node.branch), BRASS)
			var rank := int(ranks.get(id, 0))
			var max_rank := int(node.max_rank)
			var is_skill := str(node.kind) == "skill"
			var sk := str(node.get("skill", ""))
			var g_free := int(granted.get(sk, 0)) if is_skill else 0
			var eff := LecternTree.effective_skill_rank(sk, ranks, granted, bonuses) if is_skill else rank
			var owned := rank > 0 or (is_skill and eff > 0)
			var missing := LecternTree.missing_prereqs(id, ranks, granted, bonuses)
			var cost := LecternTree.gold_cost(id, rank)
			var reachable := missing.is_empty() and rank < max_rank
			var affordable := reachable and purse >= cost

			var fill := Color(0.10, 0.11, 0.15, 0.96)
			var rim := Color(0.32, 0.34, 0.40, 0.90)
			if owned:
				fill = branch_col.darkened(0.62)
				rim = branch_col.lightened(0.25)
			elif affordable:
				fill = Color(0.17, 0.15, 0.11, 0.96)
				rim = BRASS.lightened(0.15)
			elif reachable:
				fill = Color(0.12, 0.11, 0.13, 0.95)
				rim = branch_col.darkened(0.25)
			if shape == "keystone" and owned:
				rim = KEYSTONE_GOLD

			if id == selected or id == hovered_id:
				draw_circle(p, r + 6.0 * zoom, Color(rim.r, rim.g, rim.b, 0.28))

			if shape == "keystone":
				_draw_star(p, r * 1.08, r * 0.62, 8, fill, rim, maxf(1.8, 3.0 * zoom))
				if is_skill:
					var ktex := _get_icon(sk)
					if ktex != null:
						var kr := r * 0.64
						var krect := Rect2(p - Vector2(kr, kr), Vector2(kr * 2.0, kr * 2.0))
						var ktint := Color.WHITE if owned or reachable else Color(0.45, 0.45, 0.50, 0.85)
						draw_texture_rect(ktex, krect, false, ktint)
					if bound_slots.has(sk) and zoom >= 0.42:
						var khk := str(bound_slots[sk])
						var khk_sz := clampi(roundi(11.0 * zoom / 0.78), 9, 13)
						var kbw := maxf(18.0, float(khk.length()) * float(khk_sz) * 0.68 + 8.0)
						var kbh := float(khk_sz) + 5.0
						var kbrect := Rect2(p - Vector2(r, r) + Vector2(-2.0, -2.0), Vector2(kbw, kbh))
						draw_rect(kbrect, Color(0.05, 0.06, 0.09, 0.96), true)
						draw_rect(kbrect, KEYSTONE_GOLD, false, 1.2)
						draw_string(dfont, Vector2(kbrect.position.x, kbrect.position.y + float(khk_sz) + 1.0), khk,
							HORIZONTAL_ALIGNMENT_CENTER, kbw, khk_sz, Color(1.0, 0.96, 0.84))
			elif shape == "notable":
				_draw_diamond(p, r * 1.05, fill, rim, maxf(1.5, 2.5 * zoom))
			elif shape == "skill":
				var rect := Rect2(p - Vector2(r, r), Vector2(r * 2.0, r * 2.0))
				draw_rect(rect, fill, true)
				draw_rect(rect, rim, false, maxf(1.6, 2.6 * zoom))
				var tex := _get_icon(sk)
				if tex != null:
					var pad := r * 0.18
					var tint := Color.WHITE if owned or reachable else Color(0.45, 0.45, 0.50, 0.85)
					draw_texture_rect(tex, rect.grow(-pad), false, tint)
				if bound_slots.has(sk) and zoom >= 0.42:
					var hk_lbl := str(bound_slots[sk])
					var hk_size := clampi(roundi(11.0 * zoom / 0.78), 9, 13)
					var bw := maxf(18.0, float(hk_lbl.length()) * float(hk_size) * 0.68 + 8.0)
					var bh := float(hk_size) + 5.0
					var brect := Rect2(rect.position + Vector2(-2.0, -2.0), Vector2(bw, bh))
					draw_rect(brect, Color(0.05, 0.06, 0.09, 0.96), true)
					draw_rect(brect, Color(0.92, 0.78, 0.44, 0.96), false, 1.2)
					draw_string(dfont, Vector2(brect.position.x, brect.position.y + float(hk_size) + 1.0), hk_lbl,
						HORIZONTAL_ALIGNMENT_CENTER, bw, hk_size, Color(1.0, 0.96, 0.84))
			else:
				draw_circle(p, r, fill)
				draw_arc(p, r, 0.0, TAU, 24, rim, maxf(1.4, 2.2 * zoom))

			if zoom >= 0.48:
				var fsize := clampi(roundi(12.0 * zoom / 0.78), 9, 14)
				var lbl := str(node.name)
				var tw := maxf(76.0, float(lbl.length()) * fsize * 0.60 + 14.0)
				var box_y := p.y + r + 3.0
				var box_h := float(fsize) * 2.25 + 6.0
				draw_rect(Rect2(p.x - tw * 0.5, box_y, tw, box_h), Color(0.035, 0.038, 0.055, 0.84), true)
				draw_string(font, Vector2(p.x - tw * 0.5, box_y + fsize + 1.0), lbl,
					HORIZONTAL_ALIGNMENT_CENTER, tw, fsize,
					KEYSTONE_GOLD if shape == "keystone" else (INK if owned or reachable else MUTED))
				var rank_str := "%d/%d" % [rank, max_rank]
				if is_skill and eff > rank:
					rank_str += "+%d" % (eff - rank)
				draw_string(font, Vector2(p.x - 45.0, box_y + fsize * 2.0 + 3.0), rank_str,
					HORIZONTAL_ALIGNMENT_CENTER, 90.0, maxi(9, fsize - 1),
					OK_GREEN if owned else (BRASS if affordable else MUTED))

	func _draw_diamond(center: Vector2, r: float, fill: Color, rim: Color, thick: float) -> void:
		var pts := PackedVector2Array([
			center + Vector2(0, -r), center + Vector2(r, 0),
			center + Vector2(0, r), center + Vector2(-r, 0),
		])
		draw_colored_polygon(pts, fill)
		pts.append(pts[0])
		draw_polyline(pts, rim, thick)

	func _draw_star(center: Vector2, outer: float, inner: float, spikes: int, fill: Color, rim: Color, thick: float) -> void:
		var pts := PackedVector2Array()
		for i in spikes * 2:
			var ang := -PI * 0.5 + float(i) * PI / float(spikes)
			var rad := outer if (i % 2 == 0) else inner
			pts.append(center + Vector2(cos(ang), sin(ang)) * rad)
		draw_colored_polygon(pts, fill)
		pts.append(pts[0])
		draw_polyline(pts, rim, thick)


func setup(director_node) -> void:
	director = director_node
	name = "LecternPanelOverlay"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	hide()
	_build()


func _panel_skin(border_col := Color(0.32, 0.28, 0.22, 0.9)) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.065, 0.068, 0.095, 0.97)
	box.border_color = border_col
	box.set_border_width_all(2)
	box.set_corner_radius_all(6)
	box.content_margin_left = 14
	box.content_margin_right = 14
	box.content_margin_top = 12
	box.content_margin_bottom = 12
	return box


func _build() -> void:
	var shade := ColorRect.new()
	shade.color = Color(0.015, 0.015, 0.03, 0.80)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(shade)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	add_child(margin)

	var frame := PanelContainer.new()
	frame.name = "LecternFrame"
	frame.theme = Ledger.get_theme()
	frame.add_theme_stylebox_override("panel", _panel_skin(BRASS.darkened(0.22)))
	margin.add_child(frame)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	frame.add_child(col)

	# Header
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	col.add_child(header)
	_title_label = Label.new()
	_title_label.add_theme_font_override("font", Ledger.FONT_DISPLAY)
	_title_label.add_theme_font_size_override("font_size", 28)
	_title_label.add_theme_color_override("font_color", BRASS)
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title_label)

	_node_count_label = Label.new()
	_node_count_label.add_theme_font_size_override("font_size", 14)
	_node_count_label.add_theme_color_override("font_color", MUTED)
	header.add_child(_node_count_label)

	var z_out := Button.new()
	z_out.text = "−"
	z_out.custom_minimum_size.x = 34
	z_out.pressed.connect(func() -> void: _canvas.zoom = clampf(_canvas.zoom / 1.18, 0.20, 1.45); _canvas.queue_redraw())
	header.add_child(z_out)
	var z_reset := Button.new()
	z_reset.text = "FIT"
	z_reset.pressed.connect(func() -> void: _canvas.center_view(_branch))
	header.add_child(z_reset)
	var z_in := Button.new()
	z_in.text = "+"
	z_in.custom_minimum_size.x = 34
	z_in.pressed.connect(func() -> void: _canvas.zoom = clampf(_canvas.zoom * 1.18, 0.20, 1.45); _canvas.queue_redraw())
	header.add_child(z_in)

	var close_btn := Button.new()
	close_btn.name = "CloseLectern"
	close_btn.text = "CLOSE · ESC"
	close_btn.pressed.connect(hide)
	header.add_child(close_btn)

	# Branch tabs (8 branches + ALL Constellation overview)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	col.add_child(tabs)
	for branch_id: String in LecternTree.BRANCHES:
		var btn := Button.new()
		btn.name = "Tab_" + branch_id
		btn.text = str(LecternTree.BRANCH_LABELS[branch_id])
		btn.add_theme_font_size_override("font_size", 13)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(_select_branch.bind(branch_id))
		tabs.add_child(btn)
		_tab_buttons[branch_id] = btn
	var all_btn := Button.new()
	all_btn.name = "Tab_all"
	all_btn.text = "ALL (%d)" % LecternTree.node_count()
	all_btn.add_theme_font_size_override("font_size", 13)
	all_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	all_btn.pressed.connect(_select_branch.bind("all"))
	tabs.add_child(all_btn)
	_tab_buttons["all"] = all_btn

	# Main split: Interactive Tree Canvas (left) + Inspector (right)
	var main_row := HBoxContainer.new()
	main_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_row.add_theme_constant_override("separation", 10)
	col.add_child(main_row)

	var canvas_frame := PanelContainer.new()
	canvas_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var cbox := StyleBoxFlat.new()
	cbox.bg_color = Color(0.04, 0.042, 0.06, 1.0)
	cbox.border_color = Color(0.28, 0.25, 0.20, 0.9)
	cbox.set_border_width_all(1)
	cbox.set_corner_radius_all(4)
	canvas_frame.add_theme_stylebox_override("panel", cbox)
	main_row.add_child(canvas_frame)

	_canvas = TreeCanvas.new()
	_canvas.owner_panel = self
	_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas_frame.add_child(_canvas)

	var inspector := PanelContainer.new()
	inspector.name = "NodeInspector"
	inspector.custom_minimum_size = Vector2(315, 0)
	inspector.add_theme_stylebox_override("panel", _panel_skin(Color(0.38, 0.32, 0.22, 0.95)))
	main_row.add_child(inspector)
	_inspector_box = VBoxContainer.new()
	_inspector_box.add_theme_constant_override("separation", 8)
	inspector.add_child(_inspector_box)

	# Bottom hotkey bar
	var hk_row := HBoxContainer.new()
	hk_row.add_theme_constant_override("separation", 6)
	col.add_child(hk_row)
	for slot_key: String in LecternTree.HOTKEYS:
		var sbtn := Button.new()
		sbtn.name = "Hotkey_" + slot_key
		sbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sbtn.custom_minimum_size.y = 40
		sbtn.tooltip_text = "Left-click to select [%s] · Right-click to clear" % str(LecternTree.HOTKEY_LABELS[slot_key])
		sbtn.pressed.connect(_select_slot.bind(slot_key))
		sbtn.gui_input.connect(_on_slot_gui_input.bind(slot_key))
		hk_row.add_child(sbtn)
		_slot_buttons[slot_key] = sbtn
	_clear_slot_button = Button.new()
	_clear_slot_button.name = "Hotkey_clear"
	_clear_slot_button.text = "CLEAR"
	_clear_slot_button.custom_minimum_size = Vector2(88, 40)
	_clear_slot_button.tooltip_text = "Clear the selected hotbar slot (press U anytime to organize your Spellbook)."
	_clear_slot_button.pressed.connect(func() -> void: _on_clear_slot(_selected_slot))
	hk_row.add_child(_clear_slot_button)

	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", 14)
	_status_label.add_theme_color_override("font_color", INK)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_status_label)


func open_panel() -> void:
	var weapon_id := ""
	var run = _run_player()
	if is_instance_valid(run):
		weapon_id = str(run.weapon_id)
		if weapon_id.is_empty() and is_instance_valid(run.body) and is_instance_valid(run.body.rig):
			weapon_id = str(run.body.rig.held_main_id)
	_branch = LecternTree.branch_for_weapon(weapon_id)
	var default_node := LecternTree.default_node_for_weapon(weapon_id)
	if LecternTree.NODES.has(default_node):
		_selected_id = default_node
	show()
	PointerGate.release()
	if _canvas != null:
		_canvas.rebuild_layout(_branch)
	refresh()


func _select_branch(branch_id: String) -> void:
	_branch = branch_id
	if _branch != "all" and (not LecternTree.NODES.has(_selected_id) or str(LecternTree.NODES[_selected_id].branch) != _branch):
		var first := LecternTree.nodes_in_branch(_branch)
		if not first.is_empty():
			_selected_id = first[0]
	if _canvas != null:
		_canvas.rebuild_layout(_branch)
	refresh()


func _select_node(id: String) -> void:
	if not LecternTree.NODES.has(id):
		return
	_selected_id = id
	var nb := str(LecternTree.NODES[id].branch)
	if _branch != "all" and _branch != nb:
		_branch = nb
		_canvas.rebuild_layout(_branch)
	_canvas.queue_redraw()
	refresh()


func _select_slot(slot_key: String) -> void:
	_selected_slot = slot_key
	refresh()


func _run_player():
	if not is_instance_valid(director):
		return null
	return director.players.get(int(director.local_peer()))


func _tree_state() -> Dictionary:
	var run = _run_player()
	var ranks: Dictionary = run.lectern_ranks if is_instance_valid(run) else {}
	var worn: Dictionary = run.worn_all() if is_instance_valid(run) else {}
	var granted: Dictionary = run._granted_skills() if is_instance_valid(run) else GearStats.granted_skills(worn)
	var bonuses: Dictionary = GearStats.skill_bonuses(worn)
	if is_instance_valid(run) and run.engine != null:
		bonuses["all_skills"] = int(round(float(run.engine.stat("all_skills"))))
	var bound_slots := {}
	var body = run.body if is_instance_valid(run) else null
	if is_instance_valid(body) and body.has_method("skill_for_slot"):
		for slot_key: String in LecternTree.HOTKEYS:
			var bound := str(body.skill_for_slot(slot_key))
			if not bound.is_empty() and not bound_slots.has(bound):
				bound_slots[bound] = str(LecternTree.HOTKEY_LABELS[slot_key])
	return {
		"run": run, "ranks": ranks, "granted": granted, "bonuses": bonuses,
		"bound_slots": bound_slots,
		"purse": int(director.gold()) if is_instance_valid(director) else 0,
	}


func refresh() -> void:
	if not visible or not is_instance_valid(director):
		return
	var state := _tree_state()
	var run = state.run
	var ranks: Dictionary = state.ranks
	var granted: Dictionary = state.granted
	var bonuses: Dictionary = state.bonuses
	var purse := int(state.purse)
	var invested := 0
	for id: String in ranks:
		invested += int(ranks[id])
	_title_label.text = "ARCANE LECTERN  ·  %d GOLD" % purse
	_node_count_label.text = "%d / %d ranks invested  ·  Drag to pan · Wheel to zoom" % [invested, LecternTree.node_count()]

	for b_id: String in _tab_buttons:
		var btn: Button = _tab_buttons[b_id]
		var col: Color = BRASS if b_id == "all" else LecternTree.BRANCH_COLORS[b_id]
		btn.modulate = col.lightened(0.22) if b_id == _branch else Color(0.75, 0.75, 0.80)

	_rebuild_inspector(ranks, granted, bonuses, purse)

	var body = run.body if is_instance_valid(run) else null
	var selected_bound := ""
	for slot_key: String in LecternTree.HOTKEYS:
		var sbtn: Button = _slot_buttons[slot_key]
		var bound := str(body.skill_for_slot(slot_key)) if (is_instance_valid(body) and body.has_method("skill_for_slot")) else ""
		if slot_key == _selected_slot:
			selected_bound = bound
		var lbl := str(LecternTree.HOTKEY_LABELS[slot_key])
		sbtn.text = "[%s]\n%s" % [lbl, bound.replace("_", " ").capitalize() if not bound.is_empty() else "— Empty —"]
		sbtn.modulate = Color(1.0, 0.92, 0.60) if slot_key == _selected_slot else Color(0.84, 0.84, 0.88)
	if _clear_slot_button != null:
		_clear_slot_button.text = "CLEAR\n[%s]" % str(LecternTree.HOTKEY_LABELS[_selected_slot])
		_clear_slot_button.disabled = selected_bound.is_empty()
	if _status_label != null and _status_label.text.is_empty():
		_status_label.text = "Click a hotbar box to bind · Right-click a box to clear · Press U anytime for your Spellbook."

	if _canvas != null:
		_canvas.queue_redraw()


func _rebuild_inspector(ranks: Dictionary, granted: Dictionary, bonuses: Dictionary, purse: int) -> void:
	for child in _inspector_box.get_children():
		_inspector_box.remove_child(child)
		child.queue_free()
	if not LecternTree.NODES.has(_selected_id):
		return
	var id := _selected_id
	var node: Dictionary = LecternTree.NODES[id]
	var shape := str(node.get("shape", "minor"))
	var branch := str(node.branch)
	var accent: Color = KEYSTONE_GOLD if shape == "keystone" else LecternTree.BRANCH_COLORS.get(branch, BRASS)
	var is_skill := str(node.kind) == "skill"
	var sk := str(node.get("skill", ""))
	var rank := int(ranks.get(id, 0))
	var max_rank := int(node.max_rank)
	var eff := LecternTree.effective_skill_rank(sk, ranks, granted, bonuses) if is_skill else rank
	var g_bonus := eff - rank if is_skill else 0
	var missing := LecternTree.missing_prereqs(id, ranks, granted, bonuses)
	var cost := LecternTree.gold_cost(id, rank)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	_inspector_box.add_child(top)
	if is_skill and not sk.is_empty():
		var tex := SkillIcons.icon(sk)
		if tex != null:
			var icon := TextureRect.new()
			icon.texture = tex
			icon.custom_minimum_size = Vector2(44, 44)
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			top.add_child(icon)
	var title_col := VBoxContainer.new()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title_col)
	var title := Label.new()
	title.text = str(node.name)
	title.add_theme_font_override("font", Ledger.FONT_DISPLAY)
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", accent.lightened(0.18))
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_col.add_child(title)
	var badge := Label.new()
	var s_lbl: String = str({"minor": "MINOR PASSIVE", "notable": "NOTABLE", "skill": "ACTIVE SKILL", "keystone": "KEYSTONE"}.get(shape, "NODE"))
	badge.text = "%s  ·  %s  ·  T%d" % [str(s_lbl), str(LecternTree.BRANCH_LABELS[branch]), int(node.tier)]
	badge.add_theme_font_size_override("font_size", 12)
	badge.add_theme_color_override("font_color", MUTED)
	badge.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_col.add_child(badge)

	_inspector_box.add_child(HSeparator.new())

	var r_lbl := Label.new()
	r_lbl.text = "RANK  %d / %d" % [rank, max_rank] + ("   (+%d gear/tree)" % g_bonus if g_bonus > 0 else "")
	r_lbl.add_theme_font_size_override("font_size", 16)
	r_lbl.add_theme_color_override("font_color", OK_GREEN if (rank > 0 or g_bonus > 0) else INK)
	r_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_inspector_box.add_child(r_lbl)

	var desc := Label.new()
	desc.text = str(node.text)
	desc.add_theme_font_size_override("font_size", 14)
	desc.add_theme_color_override("font_color", INK)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inspector_box.add_child(desc)

	# Prerequisites (clickable!)
	var prereqs: Dictionary = node.prereqs
	if not prereqs.is_empty():
		_inspector_box.add_child(HSeparator.new())
		var phead := Label.new()
		phead.text = "PREREQUISITES (click to jump)"
		phead.add_theme_font_size_override("font_size", 12)
		phead.add_theme_color_override("font_color", MUTED)
		_inspector_box.add_child(phead)
		for req_id: String in prereqs:
			var req_node: Dictionary = LecternTree.NODES[req_id]
			var need := int(prereqs[req_id])
			var req_sk := str(req_node.get("skill", ""))
			var have := int(ranks.get(req_id, 0)) + int(granted.get(req_sk, 0)) + int(bonuses.get(req_sk, 0))
			var met := have >= need
			var pbtn := Button.new()
			pbtn.text = "%s  %s  (%d/%d)" % ["✓" if met else "✕", str(req_node.name), have, need]
			pbtn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			pbtn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			pbtn.modulate = OK_GREEN if met else LOCKED_RED
			pbtn.pressed.connect(_select_node.bind(req_id))
			_inspector_box.add_child(pbtn)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_inspector_box.add_child(spacer)

	# Primary Buy / Upgrade button
	var buy_btn := Button.new()
	buy_btn.name = "Buy_" + id
	buy_btn.custom_minimum_size.y = 42
	buy_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if rank >= max_rank:
		buy_btn.text = "MAXED"
		buy_btn.disabled = true
	elif not missing.is_empty():
		buy_btn.text = "LOCKED · %dG" % cost
		buy_btn.disabled = true
	elif rank == 0:
		buy_btn.text = "UNLOCK · %dG" % cost
		buy_btn.disabled = purse < cost
		if purse >= cost: buy_btn.theme_type_variation = &"PrimaryButton"
	else:
		buy_btn.text = "UPGRADE · %dG" % cost
		buy_btn.disabled = purse < cost
		if purse >= cost: buy_btn.theme_type_variation = &"PrimaryButton"
	buy_btn.pressed.connect(_on_buy.bind(id))
	_inspector_box.add_child(buy_btn)

	# Bind hotkey button for unlocked active skills (including item-granted +N spells!)
	if is_skill and eff > 0:
		var bind_btn := Button.new()
		bind_btn.name = "Bind_" + id
		bind_btn.text = "BIND TO [%s]" % str(LecternTree.HOTKEY_LABELS[_selected_slot])
		bind_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		bind_btn.pressed.connect(_on_bind.bind(sk))
		_inspector_box.add_child(bind_btn)

	# 70% Refund button so mid-run build pivots stay joyful!
	if rank > 0:
		var ref_val := LecternTree.refund_value(id, rank)
		var can_ref := LecternTree.can_refund(id, ranks, granted, bonuses)
		var ref_btn := Button.new()
		ref_btn.name = "Refund_" + id
		ref_btn.text = "REFUND 1 RANK · +%dG" % ref_val if can_ref else "REQUIRED BY CHILD NODE"
		ref_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ref_btn.disabled = not can_ref
		ref_btn.pressed.connect(_on_refund.bind(id))
		_inspector_box.add_child(ref_btn)


func _on_buy(node_id: String) -> void:
	if not is_instance_valid(director):
		return
	var res: Dictionary = director.lectern_buy(int(director.local_peer()), node_id)
	_status_label.text = str(res.get("message", ""))
	refresh()


func _on_refund(node_id: String) -> void:
	if not is_instance_valid(director):
		return
	var res: Dictionary = director.lectern_refund(int(director.local_peer()), node_id)
	_status_label.text = str(res.get("message", ""))
	refresh()


func _on_bind(skill_id: String) -> void:
	if not is_instance_valid(director):
		return
	var res: Dictionary = director.lectern_bind(int(director.local_peer()), _selected_slot, skill_id)
	_status_label.text = str(res.get("message", ""))
	refresh()


func _on_clear_slot(slot_key: String) -> void:
	if not is_instance_valid(director):
		return
	var res: Dictionary = director.lectern_bind(int(director.local_peer()), slot_key, "")
	_status_label.text = str(res.get("message", ""))
	refresh()


func _on_slot_gui_input(event: InputEvent, slot_key: String) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			_on_clear_slot(slot_key)
			(_slot_buttons[slot_key] as Control).accept_event()
