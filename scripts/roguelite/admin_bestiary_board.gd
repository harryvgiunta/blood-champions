extends VBoxContainer
## Bestiary controls share the console's filter, scrolling catalogue and receipt.
## The board holds choices, never spawn positions, rank rules or creature scenes.

signal outcome(answer: Dictionary)

const Ledger = preload("res://scripts/ui/ledger_theme.gd")

var _controller
var _director
var _families: Dictionary = {}
var _choice: Dictionary = {}
var _search_box: LineEdit
var _listed_query := ""
var _body := OptionButton.new()
var _rank := OptionButton.new()
var _count := OptionButton.new()
var _field: Label
var _specimen: Label
var _description: Label
var _preview: Label
var _spawn: Button
var _dismiss: Button
var _targets: Dictionary = {} # peer id -> current living body's label
var _first_target := true


func setup(controller, director, search: LineEdit) -> void:
	_controller = controller
	_director = director
	_search_box = search
	name = "Bestiary"
	add_theme_constant_override("separation", 4)
	for row: Dictionary in _director.admin_mob_catalog():
		var family := str(row.group)
		if not _families.has(family):
			_families[family] = []
		_families[family].append(row)

	_field = _label(self, "", 15, Ledger.TEAL)
	_label(self, "TARGET BODY", 13, Ledger.INK_MUTED)
	_picker(self, _body, "Target", "Current living host and guest bodies")
	var controls := HBoxContainer.new()
	add_child(controls)
	for title in ["Rank", "Count"]:
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		controls.add_child(col)
		_label(col, title.to_upper(), 13, Ledger.INK_MUTED)
		_picker(col, _rank if title == "Rank" else _count, title, title)
	for n in range(1, 9):
		_count.add_item(str(n), n)
	_label(self, "SPECIMEN PREVIEW", 13, Ledger.INK_MUTED)
	_specimen = _label(self, "", 20, Ledger.INK)
	_description = _label(self, "", 15, Ledger.INK)
	_preview = _label(self, "", 14, Ledger.TEAL)
	_spawn = _action("SPAWN PRACTICE THREATS", "PrimaryButton", _on_spawn)
	_dismiss = _action("DISMISS PRACTICE THREATS", "DangerButton", _on_dismiss)
	refresh_field()


func groups() -> Array:
	var result := _families.keys()
	result.sort()
	return result


func fill_list(parent: VBoxContainer, add_row: Callable, query: String, family: String) -> void:
	_listed_query = query
	var needle := query.strip_edges().to_lower()
	var radio := ButtonGroup.new()
	var selection: Button
	var selected_row := {}
	for group_name in groups():
		if family != "ALL" and family != group_name:
			continue
		var needs_heading := true
		for row: Dictionary in _families[group_name]:
			var haystack := "%s %s %s %s %s" % [row.name, row.id, group_name, row.description,
				", ".join(row.ranks)]
			if not needle.is_empty() and not haystack.to_lower().contains(needle):
				continue
			if needs_heading:
				_label(parent, str(group_name).to_upper(), 14, Ledger.TEAL)
				needs_heading = false
			var button: Button = add_row.call(str(row.name), Ledger.INK, _select_row.bind(row))
			button.tooltip_text = "%s · %s\n%s" % [row.name, ", ".join(row.ranks), row.description]
			button.set_meta("mob_id", row.id)
			button.toggle_mode = true
			button.button_group = radio
			if not selection or row.id == _choice.get("id", ""):
				selection = button
				selected_row = row
	# Hidden selections are not spawnable. What the operator sees highlighted
	# is always the call the spawn key will make.
	if selection:
		selection.set_pressed_no_signal(true)
	_select_row(selected_row)


func _select_row(row: Dictionary) -> void:
	var previous := _selected_rank()
	_choice = row
	_rank.clear()
	for key in row.get("ranks", []):
		_rank.add_item(str(key).capitalize())
		_rank.set_item_metadata(_rank.item_count - 1, key)
		if key == previous:
			_rank.select(_rank.item_count - 1)
	_specimen.text = str(row.get("name", "No specimen selected"))
	_description.text = str(row.get("description", "Try another search or group."))
	_refresh_preview()


func _selected_rank() -> String:
	if _rank.selected < 0 or _rank.selected >= _rank.item_count:
		return ""
	return str(_rank.get_item_metadata(_rank.selected))


func refresh_field() -> void:
	# Do not rebuild an open picker, reset focus or lose a guest selection on the
	# readout tick. A departed target is invalid, never silently retargeted.
	var live := {}
	if is_instance_valid(_controller):
		for peer: int in _controller.possessing_peers():
			var actor = _controller.body_for_peer(peer)
			if is_instance_valid(actor) and not actor.is_queued_for_deletion() and actor.alive and not actor.downed:
				var seat := "Host" if peer == 1 else "Guest %d" % peer
				live[peer] = "%s · %s" % [actor.display_name, seat]
	if live != _targets or _first_target:
		var previous := _body.get_selected_id()
		_targets = live
		_body.clear()
		_body.add_item("No living bodies" if live.is_empty() else "Choose a living body", 0)
		_body.set_item_disabled(0, true)
		for peer in live:
			_body.add_item(live[peer], peer)
		var next := _body.get_item_index(previous) if live.has(previous) else 0
		if _first_target and not live.is_empty():
			next = _body.get_item_index(1) if live.has(1) else 1
		_body.select(next)
		_body.disabled = live.is_empty()
		_first_target = false
	var guest := bool(_director.is_client())
	var location := "Floor %d" % int(_director.level) if _director.is_running() else "Hearthstead"
	_field.text = "%s  ·  %d practice threats%s" % [location, int(_director.admin_spawned_count()),
		"  ·  Read only" if guest else ""]
	_dismiss.disabled = guest
	_refresh_preview()


func _refresh_preview(_index := -1) -> void:
	var peer := _body.get_selected_id()
	var rank := _selected_rank()
	_spawn.disabled = _director.is_client() or not _targets.has(peer) or _choice.is_empty() \
		or not _choice.get("ranks", []).has(rank) or _search_box.text != _listed_query
	if _choice.is_empty():
		_preview.text = "Choose a specimen to preview the encounter."
	elif not _targets.has(peer):
		_preview.text = "Select a living, player-controlled body."
	else:
		_preview.text = "%d × %s %s near %s. Practice only; no rewards." % [
			_count.get_selected_id(), rank.capitalize(), _choice.name, _targets[peer]]


func _on_spawn() -> void:
	# LineEdit can defer its change notification. Never act on yesterday's
	# filtered list if the text already shows a new query.
	_refresh_preview()
	if _spawn.disabled:
		return
	# The service rechecks live possession and walkable space on the host.
	outcome.emit(_director.admin_spawn_mob(str(_choice.id), _selected_rank(),
		_body.get_selected_id(), _count.get_selected_id()))


func _on_dismiss() -> void:
	if not _dismiss.disabled:
		outcome.emit(_director.admin_clear_spawned())


func _label(parent: Control, text: String, font_size: int, ink: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", ink)
	parent.add_child(label)
	return label


func _picker(parent: Control, box: OptionButton, id: String, hint: String) -> void:
	box.name = id
	box.tooltip_text = hint
	box.fit_to_longest_item = false
	box.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	box.add_theme_font_size_override("font_size", 15)
	box.item_selected.connect(_refresh_preview)
	parent.add_child(box)


func _action(title: String, variation: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size.y = 36
	button.theme_type_variation = variation
	button.pressed.connect(callback)
	add_child(button)
	return button
