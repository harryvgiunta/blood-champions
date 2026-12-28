extends ScrollContainer
## The left column of the inventory. The selected tile survives reordering by identity,
## not by index; inspecting or traversing a tile never changes ownership.

signal inspected(entry: Dictionary)
signal inspect_controls_requested
signal drop_requested(entry: Dictionary)

const Slot = preload("res://scripts/ui/inventory_slot.gd")
const Ink = preload("res://scripts/ui/inventory_style.gd")
const ORDER := ["damage", "ability", "upgrade", "worn", "pack"]
const PASSIVES := {"damage":"DAMAGE MODS", "ability":"ABILITIES", "upgrade":"UPGRADES"}
const GAP := 6

var cells := {}
var selected: Slot
var _identity := ""
var _grids := {}
var _sections := {}
var _tallies := {}
var _gear_heading: HBoxContainer
var _board := VBoxContainer.new()
var _edge := 64
var _columns := 7
var _syncing := false
var _pointer := true

func _init() -> void:
	name = "InventoryBoard"
	horizontal_scroll_mode = SCROLL_MODE_DISABLED
	vertical_scroll_mode = SCROLL_MODE_RESERVE
	follow_focus = true
	size_flags_horizontal = SIZE_EXPAND_FILL
	size_flags_vertical = SIZE_EXPAND_FILL
	_board.name = "Sections"
	_board.size_flags_horizontal = SIZE_EXPAND_FILL
	_board.add_theme_constant_override("separation", 12)
	add_child(_board)
	for group: String in ORDER:
		if group == "worn": _gear_heading = _heading(_board, "GEAR", 23)
		var section := VBoxContainer.new()
		section.name = group.capitalize()
		section.add_theme_constant_override("separation", 5)
		_board.add_child(section)
		_sections[group] = section
		var heading := str(PASSIVES[group]) if PASSIVES.has(group) else ("Equipped" if group == "worn" else "Carried")
		var bar := _heading(section, heading, 23 if PASSIVES.has(group) else 17)
		var tally := Label.new()
		tally.add_theme_font_size_override("font_size", 15)
		tally.add_theme_color_override("font_color", Ink.SECONDARY)
		bar.add_child(tally)
		_tallies[group] = tally
		var grid := GridContainer.new()
		grid.name = group.capitalize() + "Grid"
		grid.columns = _columns
		grid.size_flags_horizontal = SIZE_SHRINK_BEGIN
		grid.add_theme_constant_override("h_separation", GAP)
		grid.add_theme_constant_override("v_separation", GAP)
		section.add_child(grid)
		_grids[group] = grid

func _heading(parent: Node, words: String, pixels: int) -> HBoxContainer:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 10)
	parent.add_child(bar)
	var label := Label.new()
	label.text = words
	Ink.heading(label, pixels)
	bar.add_child(label)
	var line := ColorRect.new()
	line.color = Color(Ink.SECONDARY, 0.25)
	line.custom_minimum_size.y = 1
	line.size_flags_horizontal = SIZE_EXPAND_FILL
	line.size_flags_vertical = SIZE_SHRINK_CENTER
	line.mouse_filter = MOUSE_FILTER_IGNORE
	bar.add_child(line)
	return bar

func set_metrics(edge: int, columns: int) -> void:
	if _edge == edge and _columns == columns: return
	_edge = edge
	_columns = columns
	for group: String in ORDER:
		var grid: GridContainer = _grids[group]
		grid.columns = columns
		for child in grid.get_children(): _tile(child).set_extent(edge)
	_link_rows()
	_keep_focus_visible.call_deferred()

func display(groups: Dictionary, corpse: bool, prefer: String = "") -> void:
	var focus := get_viewport().gui_get_focus_owner() as Slot
	var was_focused := focus != null and is_ancestor_of(focus)
	var focus_key := str(focus.entry.get("token", "")) if was_focused else ""
	_syncing = true
	if is_instance_valid(selected): selected.mark(false)
	selected = null
	cells.clear()
	_gear_heading.visible = not corpse
	for group: String in ORDER:
		var grid: GridContainer = _grids[group]
		var section: VBoxContainer = _sections[group]
		section.visible = not corpse or group == "pack"
		var rows: Array = groups.get(group, [])
		var filled := rows.size()
		var count := filled if filled > 0 or not section.visible else 1
		while grid.get_child_count() > count:
			var old := grid.get_child(-1)
			grid.remove_child(old)
			old.queue_free()
		var occupied := 0
		for j in count:
			var tile: Slot = _tile(grid.get_child(j)) if j < grid.get_child_count() else _create_cell(grid, group == "worn")
			var data: Dictionary = rows[j] if j < filled else {}
			if data != tile.entry or not tile.has_meta("bound"):
				tile.configure(data, _edge)
				tile.set_meta("bound", true)
				tile.focus_mode = FOCUS_NONE if data.is_empty() else FOCUS_ALL
				tile.mouse_filter = MOUSE_FILTER_STOP
				if group == "worn": (tile.get_parent().get_child(1) as Label).text = str(data.get("caption", ""))
			if not data.is_empty():
				cells[data.token] = tile
				if not tile.id.is_empty(): occupied += 1
		var tally: Label = _tallies[group]
		tally.text = "%d / %d" % [occupied, filled] if group == "worn" else str(occupied)
	_syncing = false
	var first: Slot = cells.get(_identity, cells.get(prefer))
	if first == null and not cells.is_empty(): first = cells.values()[0]
	_inspect(first)
	if was_focused:
		var target: Slot = cells.get(focus_key, first)
		if target != null: target.grab_focus()
	_link_rows()
	_keep_focus_visible.call_deferred()

func _create_cell(grid: GridContainer, caption: bool) -> Slot:
	var tile := Slot.new()
	if caption:
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", 2)
		grid.add_child(cell)
		cell.add_child(tile)
		var text := Label.new()
		text.add_theme_font_size_override("font_size", 13)
		text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		text.add_theme_color_override("font_color", Ink.SECONDARY)
		text.mouse_filter = MOUSE_FILTER_IGNORE
		cell.add_child(text)
	else: grid.add_child(tile)
	tile.mouse_entered.connect(_hover.bind(tile))
	tile.gui_input.connect(_tile_input.bind(tile))
	tile.focus_entered.connect(_inspect.bind(tile))
	tile.pressed.connect(_activate.bind(tile))
	return tile

func _tile(cell: Node) -> Slot:
	return cell as Slot if cell is Slot else cell.get_child(0) as Slot

func _activate(tile: Slot) -> void:
	_inspect(tile)
	if not _pointer: inspect_controls_requested.emit()

func _inspect(tile: Slot) -> void:
	if _syncing: return
	if tile != null and tile.entry.is_empty(): tile = null
	if is_instance_valid(selected) and selected != tile: selected.mark(false)
	selected = tile
	_identity = str(tile.entry.token) if tile != null else ""
	if tile != null: tile.mark(true)
	inspected.emit(tile.entry if tile != null else {})

func focus_selection() -> void:
	if is_instance_valid(selected):
		selected.grab_focus()
		_keep_focus_visible.call_deferred()

func _keep_focus_visible() -> void:
	if not is_visible_in_tree(): return
	var focus := get_viewport().gui_get_focus_owner()
	if focus != null and is_ancestor_of(focus): ensure_control_visible(focus)

func _hover(tile: Slot) -> void:
	if _pointer: _inspect(tile)

func _tile_input(event: InputEvent, tile: Slot) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		tile.accept_event()
		if event.pressed and tile.entry.get("can_drop", false): drop_requested.emit(tile.entry)
		return
	if event is InputEventMouseMotion and event.relative != Vector2.ZERO and selected != tile: _inspect(tile)

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree(): return
	if event is InputEventMouseMotion and event.relative != Vector2.ZERO or event is InputEventMouseButton:
		_pointer = true
	elif event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion:
		_pointer = false

func _link_rows() -> void:
	var previous: Array[Slot] = []
	for group: String in ORDER:
		if not _sections[group].visible: continue
		var grid: GridContainer = _grids[group]
		for start in range(0, grid.get_child_count(), _columns):
			var row: Array[Slot] = []
			for j in range(start, mini(start + _columns, grid.get_child_count())):
				var tile := _tile(grid.get_child(j))
				if tile.focus_mode == FOCUS_NONE: continue
				tile.focus_neighbor_top = NodePath()
				tile.focus_neighbor_bottom = NodePath()
				row.append(tile)
			if row.is_empty(): continue
			for j in previous.size(): previous[j].focus_neighbor_bottom = previous[j].get_path_to(row[mini(j, row.size() - 1)])
			if not previous.is_empty():
				for j in row.size(): row[j].focus_neighbor_top = row[j].get_path_to(previous[mini(j, previous.size() - 1)])
			previous = row
