class_name AdminConsole
extends CanvasLayer
## The host's debug door into the loop (`F9`): the arena's switches, the
## catalogues the run is built from, and a way to stand on any floor or back in
## Hearthstead.
##
## The console owns the window and nothing else. Every press is a `admin_*` call
## on the director or a warband call the game already makes, so what it produces
## is what the loop produces: a granted row is the row a chest pays, a re-stood
## gate is the gate `_spawn_gates` builds, a rolled chest is a promise from the
## same ladder. It writes the player's weapon ledger through
## `Roguelite.grant_weapon`, which exists for this window alone; a skill it hands
## out is the run's, and it opens with `RunDirector.admin_give_ability`.
##
## It is the host's, because the host owns the level, the mobs and the rolls. On
## a guest every arena press is refused with that line rather than half-applied
## on a machine that does not own the state.

const Ledger = preload("res://scripts/ui/ledger_theme.gd")
const LedgerFrameScript = preload("res://scripts/ui/ledger_frame.gd")
const BestiaryBoard = preload("res://scripts/roguelite/admin_bestiary_board.gd")
const PointerGate = preload("res://scripts/pointer_gate.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const Weapons = preload("res://scripts/roguelite/weapon_registry.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const AbilityCopy = preload("res://scripts/ui/ability_copy.gd")
const InventoryArt = preload("res://scripts/ui/inventory_art.gd")
const State = preload("res://scripts/player_state.gd")
const GearRules = preload("res://scripts/equipment_rules.gd")
const ArmorData = preload("res://scripts/armor_data.gd")
const CharacterPreview = preload("res://scripts/character_preview.gd")
const BodyScript = preload("res://scripts/warband/warband_body.gd")

## Above the plate (7) and the town's counters (9): the console is the last word
## on the screen while it is up.
const LAYER := 11
const PANEL := Vector2(1260.0, 812.0)
const LEFT_COLUMN := 320.0
## How often the readout re-reads the director while the window is up. The plate
## is text; a quarter second is faster than anybody reads it and cheaper than a
## frame's worth of `state()` calls.
const READOUT_PERIOD := 0.25

const INK := Ledger.INK
const MUTED := Ledger.INK_MUTED
const BLOOD := Ledger.BLOOD
const TEAL := Ledger.TEAL
## Rarity is the card's metal in the world, where the plate is iron; on the
## ledger's vellum the six tiers need inks that read on paper.
const RARITY_INK := {
	Mods.RARITY_COMMON: Color("4a321d"),
	Mods.RARITY_UNCOMMON: Color("315d30"),
	Mods.RARITY_RARE: Color("21567a"),
	Mods.RARITY_EPIC: Color("644378"),
	Mods.RARITY_LEGENDARY: Color("7a4f06"),
	Mods.RARITY_GREED: Color("761819"),
}

const TABS := [
	{"id": "arena", "label": "THE ARENA"},
	{"id": "upgrades", "label": "UPGRADES"},
	{"id": "weapons", "label": "WEAPONS"},
	{"id": "gear", "label": "GEAR"},
	{"id": "abilities", "label": "ABILITIES"},
	{"id": "travel", "label": "TRAVEL"},
	{"id": "bestiary", "label": "BESTIARY"},
]

var world = null
var director = null

var _built := false
var _open := false
var _tab := "arena"
var _search := ""
var _group := "ALL"
var _readout_clock := 0.0

var _shell: Control
var _frame
var _tab_buttons: Dictionary = {}   # tab id -> Button
var _left: VBoxContainer
var _right: VBoxContainer
var _filter: HBoxContainer
var _search_box: LineEdit
var _group_select: OptionButton
var _scroll: ScrollContainer
var _list: VBoxContainer
var _row_styles: Dictionary = {}
var _spot: Label
var _spot_scroll: ScrollContainer
var _bestiary: BestiaryBoard
var _gear_preview: CharacterPreview
var _status: Label


func setup(world_node: Node3D, director_node) -> void:
	world = world_node
	director = director_node
	layer = LAYER
	visible = false


# --- the window ------------------------------------------------------------

func is_open() -> bool:
	return _open


func open() -> void:
	if not _built:
		_build()
	_open = true
	visible = true
	_rebuild()
	(_tab_buttons[_tab] as Button).grab_focus()
	PointerGate.release()


func close() -> void:
	_open = false
	visible = false


func toggle() -> void:
	if _open:
		close()
	else:
		open()


## Escape, from the world's own handler: shut the window and say so, so the press
## never falls through to the game menu behind it.
func close_top() -> bool:
	if not _open:
		return false
	close()
	return true


## A focused text or number field consumes Escape before the world's unhandled
## hotkeys. The open console still owns its two close keys.
func _input(event: InputEvent) -> void:
	if not _open or not event is InputEventKey or not event.pressed:
		return
	if event.keycode in [KEY_ESCAPE, KEY_F9] and not event.echo:
		close()
		get_viewport().set_input_as_handled()
	elif event.keycode in [KEY_PAGEUP, KEY_PAGEDOWN] and _scroll.visible:
		var focus := get_viewport().gui_get_focus_owner()
		if focus == _search_box or (focus != null and _list.is_ancestor_of(focus)):
			var direction := 1 if event.keycode == KEY_PAGEDOWN else -1
			_scroll.scroll_vertical += direction * maxi(1, int(_scroll.size.y) - 32)
			if focus != _search_box:
				# Keep Enter on a visible row after paging the focused list.
				for row in _list.get_children():
					if row is Button and not row.disabled and row.position.y >= _scroll.scroll_vertical:
						row.grab_focus()
						break
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not _open:
		return
	# A window on screen is a window that owns the cursor, exactly as the run's
	# own plate does while a chest's draft is up.
	PointerGate.release()
	_readout_clock += delta
	if _readout_clock >= READOUT_PERIOD:
		_readout_clock = 0.0
		_tick_readout()


# --- construction ----------------------------------------------------------

func _build() -> void:
	if _built:
		return
	_built = true
	_shell = Control.new()
	_shell.name = "Shell"
	_shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shell.theme = Ledger.get_theme()
	add_child(_shell)
	var dim := ColorRect.new()
	dim.name = "Shade"
	dim.color = Color(0.02, 0.015, 0.01, 0.62)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_shell.add_child(dim)

	_frame = LedgerFrameScript.new()
	_frame.name = "Frame"
	_frame.configure("Admin Console", "gear", "ADM")
	_frame.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_shell.add_child(_frame)
	_shell.resized.connect(_fit_frame)
	_fit_frame()

	var column := VBoxContainer.new()
	column.name = "Column"
	column.add_theme_constant_override("separation", 8)
	_frame.body.add_child(column)

	var tabs := HBoxContainer.new()
	tabs.name = "Tabs"
	tabs.add_theme_constant_override("separation", 6)
	column.add_child(tabs)
	var group := ButtonGroup.new()
	for entry in TABS:
		var id := str(entry["id"])
		var button := Button.new()
		button.text = str(entry["label"])
		button.toggle_mode = true
		button.button_group = group
		button.custom_minimum_size = Vector2(0, 34)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", 14)
		button.pressed.connect(_on_tab.bind(id))
		tabs.add_child(button)
		_tab_buttons[id] = button

	var content := HBoxContainer.new()
	content.name = "Content"
	content.add_theme_constant_override("separation", 16)
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(content)

	var switches_scroll := ScrollContainer.new()
	switches_scroll.custom_minimum_size.x = LEFT_COLUMN
	switches_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	switches_scroll.follow_focus = true
	content.add_child(switches_scroll)
	_left = VBoxContainer.new()
	_left.name = "Switches"
	_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left.add_theme_constant_override("separation", 6)
	switches_scroll.add_child(_left)

	_right = VBoxContainer.new()
	_right.name = "Board"
	_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right.add_theme_constant_override("separation", 6)
	content.add_child(_right)

	_filter = HBoxContainer.new()
	_filter.name = "Filter"
	_filter.add_theme_constant_override("separation", 8)
	_right.add_child(_filter)
	_search_box = LineEdit.new()
	_search_box.name = "Search"
	_search_box.placeholder_text = "filter by name"
	_search_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_box.add_theme_font_size_override("font_size", 14)
	_search_box.text_changed.connect(_on_search_changed)
	_filter.add_child(_search_box)
	_group_select = OptionButton.new()
	_group_select.name = "Group"
	_group_select.custom_minimum_size = Vector2(190, 0)
	_group_select.fit_to_longest_item = false
	_group_select.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_group_select.item_selected.connect(_on_group_selected)
	_filter.add_child(_group_select)

	_scroll = ScrollContainer.new()
	_scroll.name = "Scroll"
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_right.add_child(_scroll)
	_list = VBoxContainer.new()
	_list.name = "Rows"
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 2)
	_scroll.add_child(_list)
	# The readout is the arena's and the travel board's whole right side, and the
	# catalogues' filter and list take the same room: one of the two is on screen,
	# never both, so neither squeezes the other.
	_spot = Label.new()
	_spot.name = "Readout"
	_spot.add_theme_font_size_override("font_size", 16)
	_spot.add_theme_color_override("font_color", INK)
	_spot.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_spot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_spot.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_spot_scroll = ScrollContainer.new()
	_spot_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_spot_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_right.add_child(_spot_scroll)
	_spot_scroll.add_child(_spot)

	var footer := HBoxContainer.new()
	footer.name = "Footer"
	footer.add_theme_constant_override("separation", 10)
	column.add_child(footer)
	_status = Label.new()
	_status.name = "Status"
	_status.text = "F9 or Escape closes. The console writes through the run's own calls."
	_status.add_theme_font_size_override("font_size", 14)
	_status.add_theme_color_override("font_color", TEAL)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	footer.add_child(_status)
	var shut := Button.new()
	shut.text = "CLOSE"
	shut.custom_minimum_size = Vector2(120, 32)
	shut.pressed.connect(close)
	footer.add_child(shut)


func _fit_frame() -> void:
	var room := (_shell.size - Vector2(16, 16)).max(Vector2.ONE)
	var page := room.clamp(Vector2(920, 560), PANEL)
	var factor := minf(1.0, minf(room.x / page.x, room.y / page.y))
	_frame.size = page
	_frame.scale = Vector2.ONE * factor
	_frame.position = ((_shell.size - page * factor) * 0.5).round()


# --- the boards ------------------------------------------------------------

func _on_tab(id: String) -> void:
	if id == _tab and _open:
		# Pressing the lit tab again is not a press on anything: keep the board.
		if _tab_buttons.has(id):
			(_tab_buttons[id] as Button).set_pressed_no_signal(true)
		return
	_tab = id
	_group = "ALL"
	_search = ""
	if _search_box != null:
		_search_box.text = ""
	_rebuild()


func _rebuild() -> void:
	if not _built:
		return
	if _tab_buttons.has(_tab):
		var lit: Button = _tab_buttons[_tab]
		if not lit.button_pressed:
			lit.set_pressed_no_signal(true)
	_bestiary = null
	_gear_preview = null
	_clear(_left)
	_clear(_list)
	var catalog := _is_catalog()
	_filter.visible = catalog
	_search_box.placeholder_text = "Search name, rank or trait" if _tab == "bestiary" else "Filter by name"
	_search_box.clear_button_enabled = true
	_scroll.visible = catalog
	_spot_scroll.visible = not catalog
	_scroll.scroll_vertical = 0
	_build_switches()
	if catalog:
		_build_groups()
		_build_list()
	if _read_only():
		_status.text = "READ ONLY  ·  Only the host can change the field."
		_status.add_theme_color_override("font_color", BLOOD)
	_tick_readout()


func _is_catalog() -> bool:
	return _tab in ["upgrades", "weapons", "gear", "abilities", "bestiary"]


func _build_switches() -> void:
	match _tab:
		"bestiary":
			_bestiary = BestiaryBoard.new()
			_left.add_child(_bestiary)
			_bestiary.setup(world.controller, director, _search_box)
			_bestiary.outcome.connect(_say)
		"arena":
			_head(_left, "THE ARENA")
			var kill := _button(_left, "KILL EVERYTHING", "DangerButton", _on_kill)
			kill.tooltip_text = "Kills every hostile on the field and empties the inbound queue."
			var god := _button(_left, _god_label(), "PrimaryButton", _on_god)
			god.tooltip_text = "A body in god mode takes no blow: no downing, no bleed, no bounds price."
			_head(_left, "GATES")
			_button(_left, "RE-SPAWN GATES", "Button", _on_respawn_gates.bind(false))
			_button(_left, "ROLL GATES", "Button", _on_respawn_gates.bind(true))
			_head(_left, "CHEST")
			_button(_left, "RE-SPAWN CHEST", "Button", _on_respawn_chests.bind(false))
			_button(_left, "ROLL CHEST", "Button", _on_respawn_chests.bind(true))
			_note(_left, "A cleared level stands its own gates and boxes; the loop's "
				+ "own calls stand them again here.")
		"travel":
			_head(_left, "THE RUN")
			_button(_left, "TO HEARTHSTEAD", "DangerButton", _on_town)
			_button(_left, "NEXT LEVEL  ·  PORTAL", "PrimaryButton", _on_next_level)
			_button(_left, "VISIT MARKET", "Button", _on_market)
			_button(_left, "NEXT BOSS", "Button", _on_next_boss)
			_head(_left, "FLOOR")
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 6)
			_left.add_child(row)
			var floor_box := SpinBox.new()
			floor_box.name = "Floor"
			floor_box.min_value = 1
			floor_box.max_value = RunDirector.FINAL_LEVEL
			floor_box.step = 1
			floor_box.value = _level() if _level() > 0 else 1
			floor_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			# The spin box is the one field the ledger theme does not skin, and its
			# own field is dark ink on a dark plate: the number is set to the ink
			# every other counter on the page uses.
			floor_box.get_line_edit().add_theme_color_override("font_color", Ledger.BONE)
			row.add_child(floor_box)
			var go := Button.new()
			go.text = "GO"
			go.custom_minimum_size = Vector2(72, 0)
			go.pressed.connect(_on_go_floor.bind(floor_box))
			go.disabled = _read_only()
			floor_box.editable = not _read_only()
			row.add_child(go)
			_note(_left, "Forest 1–10  ·  Cave 11–20  ·  Black Sanctuary 21–30")
		"upgrades":
			_head(_left, "EVERY UPGRADE")
			var run = _local_run()
			var carried := "No run is live: a grant waits for a body to land on."
			if run != null:
				carried = "%d stacks ride this body." % int(run.engine.total_stacks())
			_note(_left, "%d rows in the pool, %d of them live. %s" % [
				Mods.all().size(), _ready_rows(), carried])
			_note(_left, "Click a row for one stack, Shift-click to fill it to its cap.")
		"weapons":
			_head(_left, "EVERY WEAPON")
			_note(_left, "%d pieces in the armory, %d open to this player. A click opens "
				% [Weapons.all_ids().size(), _open_weapons()] + "the piece and wears it in "
				+ "the hand its class belongs to.")
		"gear":
			_build_fitting_room()
		"abilities":
			_head(_left, "EVERY ABILITY")
			_note(_left, "%d abilities acquired this run. Eligible choices grant one rank." % _open_abilities())


func _build_fitting_room() -> void:
	_head(_left, "YOUR GEAR")
	_note(_left, "Click a piece to equip it without unlocking it. To pair two one-handed weapons, choose Off-Hand for the second.")
	var row := HBoxContainer.new()
	_left.add_child(row)
	var sets := OptionButton.new()
	sets.name = "ArmorSet"
	sets.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for id in ArmorData.SET_IDS:
		sets.add_item("Basic clothing" if id == "naked" else str(id).capitalize())
	row.add_child(sets)
	_button(row, "EQUIP SET", "PrimaryButton", _equip_set.bind(sets))
	_gear_preview = CharacterPreview.new()
	_gear_preview.custom_minimum_size.y = 190
	_gear_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left.add_child(_gear_preview)
	_gear_preview.mouse_filter = Control.MOUSE_FILTER_STOP
	_gear_preview.mouse_default_cursor_shape = Control.CURSOR_DRAG
	_gear_preview.gui_input.connect(_turn_preview)
	_gear_preview.resized.connect(_gear_preview.flash)
	_show_gear()
	_note(_left, "Drag the figure to turn it.").horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _show_gear() -> void:
	var body = world.controller.body_for_peer(_peer())
	_gear_preview.visible = is_instance_valid(body)
	if _gear_preview.visible:
		var rig = body.rig
		_gear_preview.present(body.appearance, State.build_loadout(rig.held_main_id, rig.held_off_id, rig.armor_pieces))
		_gear_preview.flash()


func _turn_preview(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_gear_preview.rig.rotate_y(event.relative.x * 0.015)
		_gear_preview.flash()


func _build_groups() -> void:
	_group_select.clear()
	_group_select.add_item("ALL")
	var seen: Array[String] = []
	match _tab:
		"bestiary":
			seen.assign(_bestiary.groups())
		"upgrades":
			for family in Mods.FAMILIES:
				seen.append(str(Mods.FAMILY_LABEL.get(family, family)))
		"gear":
			for slot in GearRules.SLOTS:
				seen.append(GearRules.slot_label(slot))
		"weapons":
			seen.append("RANGED")
			seen.append("MELEE")
			seen.append("STAFF")
		"abilities":
			for id in AbilityRules.catalog_ids():
				var definition: Dictionary = AbilityRules.by_id(id)
				if definition.is_empty():
					continue
				var label := AbilityRules.type_label(AbilityRules.type_of(definition))
				if not seen.has(label):
					seen.append(label)
	for label in seen:
		_group_select.add_item(label)
	_group_select.selected = maxi(0, seen.find(_group) + 1)


func _build_list() -> void:
	_clear(_list)
	match _tab:
		"bestiary":
			_bestiary.fill_list(_list, _list_button, _search, _group)
		"upgrades":
			_build_upgrades()
		"weapons":
			_build_weapons()
		"gear":
			_build_gear()
		"abilities":
			_build_abilities()
	if _list.get_child_count() == 0:
		_note(_list, "Nothing on this board matches the filter.")


func _build_upgrades() -> void:
	var run = _local_run()
	var tags: Array = run.carrier_tags() if run != null else []
	var needle := _search.strip_edges().to_lower()
	for raw in Mods.all():
		var row: Dictionary = raw
		var id := str(row.get("id", ""))
		var name := str(row.get("name", id))
		if not _grouped(str(Mods.FAMILY_LABEL.get(Mods.family_of(id), ""))):
			continue
		if not needle.is_empty() and not name.to_lower().contains(needle) \
				and not id.contains(needle):
			continue
		var cap := Mods.max_stacks(id)
		var stacks := int(run.engine.stacks_of(id)) if run != null else 0
		var line := "%s   ·   %s   ·   %s   ·   %d/%d" % [name,
			Mods.rarity_of(id).to_upper(), Mods.family_label_of(id), stacks, cap]
		if not Mods.ready_of(id):
			line += "   ·   INERT"
		var button := _list_button(line, _rarity_ink(Mods.rarity_of(id)),
			_grant_upgrade.bind(id))
		_catalogue_icon(button, InventoryArt.mod_icon(id), 30)
		button.tooltip_text = Mods.description_of(id)
		button.disabled = button.disabled or run == null or stacks >= cap or not Mods.ready_of(id) or not Mods.row_fits_carrier(id, tags)


func _build_weapons() -> void:
	var warband = _warband()
	var player_id := _player_id()
	var run = _local_run()
	var equipped := str(run.weapon_id) if run != null else str(warband.roster.equipped_of(player_id).get("main", "")) if warband != null and player_id > 0 else ""
	var meta = _meta()
	var needle := _search.strip_edges().to_lower()
	for id in Weapons.all_ids():
		var def: Dictionary = Weapons.get_weapon(id)
		var weapon_class := str(def.get("weapon_class", "")).to_upper()
		if not _grouped(weapon_class):
			continue
		var name := Weapons.display_name(id)
		if not needle.is_empty() and not name.to_lower().contains(needle) \
				and not id.contains(needle):
			continue
		var open := meta != null and bool(meta.is_unlocked(id))
		var state := "OPEN"
		if not open:
			state = "%d KEYS" % int(def.get("unlock_cost", 3))
		var line := "%s   ·   %s   ·   %s   ·   %s" % [name, weapon_class,
			str(def.get("rarity", "common")).to_upper(), state]
		if equipped == id:
			line += "   ·   EQUIPPED"
		_list_button(line, _rarity_ink(str(def.get("rarity", "common"))),
			_give_weapon.bind(id))


func _build_gear() -> void:
	var worn: Dictionary = _warband().roster.equipped_of(_player_id())
	var run = _local_run()
	var needle := _search.strip_edges().to_lower()
	var off_hand := _group == GearRules.slot_label("off")
	for id: String in State.ITEMS:
		var item: Dictionary = State.ITEMS[id]
		# The Off-Hand filter also lets one-handers go in the second hand.
		var slot := "off" if off_hand else str(item.slot)
		if not GearRules.allowed(item, slot) or not _grouped(GearRules.slot_label(slot)):
			continue
		var line := "%s   ·   %s" % [item.name, GearRules.slot_label(slot)]
		if not needle.is_empty() and not line.to_lower().contains(needle) and not id.contains(needle):
			continue
		var equipped: bool = worn[slot] == id and (run == null or not run.armor.has(slot))
		if equipped:
			line += "   ·   EQUIPPED"
		var button := _list_button(line, TEAL if equipped else INK, _equip_gear.bind(id, slot))
		_catalogue_icon(button, InventoryArt.item_icon(id), 36)
		button.tooltip_text = "%s\n%s" % [line, item.summary]


func _build_abilities() -> void:
	var run = _local_run()
	var cast := AbilityRules.staff_cast(run.body.rig) if run != null and is_instance_valid(run.body) else ""
	var needle := _search.strip_edges().to_lower()
	for id in AbilityRules.catalog_ids():
		var definition: Dictionary = AbilityRules.by_id(id)
		if definition.is_empty():
			continue
		if not _grouped(AbilityRules.type_label(AbilityRules.type_of(definition))):
			continue
		var name := str(definition.get("name", id)).capitalize()
		if not needle.is_empty() and not name.to_lower().contains(needle) \
				and not id.contains(needle):
			continue
		var rank := int(run.ability_level(id)) if run != null else 0
		var line := "%s   ·   %s   ·   Rank %d/%d" % [name,
			AbilityRules.family_label(definition), rank, AbilityRules.MAX_PROC_LEVEL]
		var eligible := run != null and bool(run.can_gain_ability(id))
		var copy := AbilityCopy.new(definition, maxi(1, rank), cast == id or (rank == 0 and AbilityRules.is_starter(id)))
		line += "\n" + ("Rank 1: " if rank == 0 else "") + copy.description()
		# Use a darker version of the elemental ink on the ledger's pale page.
		var ink := TEAL if rank > 0 else INK
		if not copy.element.is_empty(): ink = copy.tint.darkened(0.63)
		var button := _list_button(line, ink, _give_ability.bind(id))
		_catalogue_icon(button, AbilityRules.icon_texture(id), 48)
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		button.tooltip_text = ""
		button.disabled = button.disabled or not eligible
		button.add_theme_color_override("font_disabled_color", ink.lerp(MUTED, 0.4))


func _on_search_changed(text: String) -> void:
	_search = text
	_scroll.scroll_vertical = 0
	_build_list()
	_tick_readout()


func _on_group_selected(index: int) -> void:
	_group = _group_select.get_item_text(index)
	_scroll.scroll_vertical = 0
	_build_list()


## One row belongs to the group named by its own key: a weapon's class, an
## upgrade's family, an ability's first hand.
func _grouped(key: String) -> bool:
	return _group == "ALL" or _group.is_empty() or key == _group


# --- the presses -----------------------------------------------------------

func _on_kill() -> void:
	_say(_call("admin_kill_all"))


func _on_god() -> void:
	if _read_only():
		return
	BodyScript.god_mode = not BodyScript.god_mode
	_rebuild()


func _on_respawn_gates(roll: bool) -> void:
	_say(_call("admin_stand_gates", [roll]))


func _on_respawn_chests(roll: bool) -> void:
	_say(_call("admin_stand_chests", [roll]))


func _on_town() -> void:
	_say(_call("admin_goto_town"))


func _on_next_level() -> void:
	_say(_call("admin_goto_level", [_level() + 1]))


func _on_market() -> void:
	_say(_call("admin_goto_market"))


func _on_next_boss() -> void:
	var next_boss := (int(floor(float(_level()) / 10.0)) + 1) * 10
	_say(_call("admin_goto_level", [maxi(10, next_boss)]))


func _on_go_floor(box: SpinBox) -> void:
	_say(_call("admin_goto_level", [int(box.value)]))


func _grant_upgrade(mod_id: String) -> void:
	var want := Mods.max_stacks(mod_id) if Input.is_key_pressed(KEY_SHIFT) else 1
	_say(_call("admin_grant_mod", [_peer(), mod_id, want]))
	_build_list()


func _give_weapon(weapon_id: String) -> void:
	_say(_call("admin_give_weapon", [_peer(), weapon_id]))
	_build_list()


func _equip_gear(item_id: String, slot: String) -> void:
	_after_fitting(_call("admin_equip_gear", [item_id, slot]))


func _equip_set(sets: OptionButton) -> void:
	_after_fitting(_call("admin_equip_armor_set", [ArmorData.SET_IDS[sets.selected]]))


func _after_fitting(answer: Dictionary) -> void:
	_say(answer)
	if answer.ok:
		_show_gear()
		_build_list()


func _give_ability(ability_id: String) -> void:
	_say(_call("admin_give_ability", [_peer(), ability_id]))
	_build_list()


## One console press, whatever the director answers. A missing method is a build
## whose director predates the console, and it says so rather than failing open.
func _call(method: String, args: Array = []) -> Dictionary:
	if director == null or not is_instance_valid(director):
		return {"ok": false, "message": "There is no run director in this world."}
	if _read_only():
		return {"ok": false, "message": "Only the host can change the field."}
	if not director.has_method(method):
		return {"ok": false, "message": "This build's director has no %s." % method}
	var answer: Variant = director.callv(method, args)
	return answer if answer is Dictionary else {"ok": true, "message": ""}


# --- the readout -----------------------------------------------------------

func _tick_readout() -> void:
	if _spot == null or not is_instance_valid(_spot):
		return
	if _bestiary != null:
		_bestiary.refresh_field()
	elif _spot_scroll.visible:
		_spot.text = _readout_text()


func _readout_text() -> String:
	if director == null or not is_instance_valid(director):
		return "No director in this world."
	if bool(director.is_client()):
		return "A GUEST  ·  the arena is the host's; this window reads only."
	if not bool(director.is_running()):
		return "NO RUN  ·  the wood is quiet.\nThe portal in Hearthstead opens one; " \
			+ "try on gear or select a weapon here in town."
	var state: Dictionary = director.state()
	var lines: PackedStringArray = []
	lines.append("LEVEL %d  ·  ISLAND %d  ·  %s" % [int(state.get("level", 0)),
		int(state.get("island", 0)), str(state.get("biome_name", "")).to_upper()])
	var kind := str(state.get("kind", "combat")).to_upper()
	if bool(state.get("market_level", false)):
		kind = "MARKET"
	elif bool(state.get("shop_level", false)):
		kind = "SHOP"
	elif bool(state.get("boss_level", false)):
		kind = "BOSS"
	lines.append("KIND        %s%s" % [kind, "   ·   CLEAR" if bool(
		state.get("cleared", false)) else "   ·   WAVE LIVE" if bool(
		state.get("wave_active", false)) else ""])
	lines.append("BODIES      %d alive   ·   %d in the level   ·   %d inbound" % [
		int(state.get("living", 0)), int(state.get("roster", 0)),
		int(state.get("queue", 0))])
	var contract: Variant = state.get("contract", {})
	if contract is Dictionary and not (contract as Dictionary).is_empty():
		var params: Dictionary = contract.get("trial_params", {})
		var trial := "2X · " + str(params.label).to_upper() if params.has("label") else str(contract.get("trial", "open")).to_upper()
		var chest: Variant = (contract as Dictionary).get("chest", {})
		var promise := "—"
		if chest is Dictionary and not (chest as Dictionary).is_empty():
			var surface := str((chest as Dictionary).get("surface", ""))
			var tier := str((chest as Dictionary).get("tier", ""))
			promise = str((chest as Dictionary).get("payout", "")).to_upper()
			if not surface.is_empty():
				promise = "%s  ·  %s" % [Mods.surface_label(surface), tier.to_upper()]
		lines.append("CONTRACT    %s   ·   %s" % [trial, promise])
	lines.append("PURSE       %d gold   ·   %d keys" % [int(state.get("gold", 0)),
		_banked_keys()])
	lines.append("PLAYERS     %d" % director.players.size())
	lines.append("GOD MODE    %s" % ("ON" if BodyScript.god_mode else "off"))
	lines.append("")
	lines.append("A guest cannot press this window: the host owns the level, the "
		+ "mobs and the rolls.")
	return "\n".join(lines)


# --- small pieces ----------------------------------------------------------

func _head(parent: Node, text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", MUTED)
	parent.add_child(label)
	return label


func _note(parent: Node, text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", MUTED)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(label)
	return label


func _button(parent: Node, text: String, variation: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	if variation != "Button":
		button.theme_type_variation = variation
	button.custom_minimum_size = Vector2(0, 34)
	button.disabled = _read_only()
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(action)
	parent.add_child(button)
	return button


## A catalogue row is a line written on the ledger's page, not a forged slab: a
## hundred and seventy iron plates stacked on vellum read as a wall, and the ink
## the rest of the page uses is what a list of names wants.
static func _catalogue_icon(button: Button, portrait: Texture2D, size_px: int) -> void:
	button.icon = portrait
	button.add_theme_constant_override("icon_max_width", size_px)
	button.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

func _list_button(text: String, colour: Color, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.tooltip_text = text
	button.disabled = _tab != "bestiary" and _read_only()
	button.custom_minimum_size = Vector2(0, 31)
	button.add_theme_font_size_override("font_size", 15)
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		button.add_theme_stylebox_override(state, _row_style(state))
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color",
			"font_hover_pressed_color"]:
		button.add_theme_color_override(key, colour)
	button.add_theme_color_override("font_disabled_color",
		Color(colour.r, colour.g, colour.b, 0.42))
	button.pressed.connect(action)
	_list.add_child(button)
	return button


func _row_style(state: String) -> StyleBoxFlat:
	if _row_styles.has(state):
		return _row_styles[state]
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0, 0, 0, 0)
	match state:
		"hover":
			box.bg_color = Color(0.42, 0.30, 0.14, 0.14)
		"pressed":
			box.bg_color = Color(0.42, 0.30, 0.14, 0.26)
		"focus":
			box.border_color = TEAL
			box.set_border_width_all(2)
	box.content_margin_left = 10
	box.content_margin_right = 10
	box.content_margin_top = 2
	box.content_margin_bottom = 2
	_row_styles[state] = box
	return box


func _clear(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


func _say(answer: Dictionary) -> void:
	var text := str(answer.get("message", ""))
	if text.is_empty():
		text = "done" if bool(answer.get("ok", true)) else "refused"
	if _status != null:
		_status.text = "ADMIN  ·  " + text
		_status.add_theme_color_override("font_color",
			TEAL if bool(answer.get("ok", true)) else BLOOD)
	_tick_readout()


func _read_only() -> bool:
	return not is_instance_valid(director) or bool(director.is_client())


func _god_label() -> String:
	return "GOD MODE  ·  ON" if BodyScript.god_mode else "GOD MODE  ·  OFF"


func _rarity_ink(rarity: String) -> Color:
	return RARITY_INK.get(rarity, INK)


func _ready_rows() -> int:
	var live := 0
	for row in Mods.all():
		if bool((row as Dictionary).get("ready", true)):
			live += 1
	return live


func _open_weapons() -> int:
	var meta = _meta()
	if meta == null:
		return 0
	var open := 0
	for id in Weapons.all_ids():
		if bool(meta.is_unlocked(id)):
			open += 1
	return open


func _open_abilities() -> int:
	var run = _local_run()
	return run.ability_levels.size() if run != null else 0


func _banked_keys() -> int:
	var meta = _meta()
	return int(meta.keys) if meta != null else 0


func _level() -> int:
	if director == null or not is_instance_valid(director):
		return 0
	return int(director.get("level"))


func _peer() -> int:
	if world != null and world.get("controller") != null:
		return int(world.controller.local_peer_id)
	return 1


func _player_id() -> int:
	if world == null or world.get("controller") == null:
		return -1
	return int(world.controller.player_for_peer(_peer()))


func _warband():
	return world.get("warband") if world != null else null


func _meta():
	return get_node_or_null("/root/Roguelite")


func _local_run():
	if director == null or not is_instance_valid(director):
		return null
	var run = director.players.get(_peer())
	return run if run != null and is_instance_valid(run) else null
