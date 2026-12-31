class_name TownForgePanel
extends Control
## The waygate's expedition board shows the kit the player will take.

const State = preload("res://scripts/player_state.gd")
const StarterKits = preload("res://scripts/roguelite/starter_kits.gd")
const Ledger = preload("res://scripts/ui/ledger_theme.gd")
const Frame = preload("res://scripts/ui/ledger_frame.gd")
const ROUTE: Texture2D = preload("res://assets/ui/briar_route.png")

const INK := Ledger.INK
const MUTED := Ledger.INK_MUTED
const GOOD := Ledger.TEAL
const BLOOD := Ledger.BLOOD

var town = null
var _frame: LedgerFrame
var _scroll: ScrollContainer
var _subtitle: Label
var _body: VBoxContainer
var _message: Label


func configure(town_node) -> void:
	town = town_node
	theme = Ledger.get_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build()


func _build() -> void:
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.02, 0.03, 0.62)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(shade)
	_frame = Frame.new()
	_frame.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_frame.offset_left = -432
	_frame.offset_right = 432
	_frame.offset_top = -344
	_frame.offset_bottom = 344
	add_child(_frame)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	_frame.body.add_child(column)
	_subtitle = Label.new()
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle.add_theme_color_override("font_color", MUTED)
	_subtitle.add_theme_font_size_override("font_size", 16)
	_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_subtitle)
	var rule := HSeparator.new()
	column.add_child(rule)
	_scroll = ScrollContainer.new()
	_scroll.follow_focus = true
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(_scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 4)
	_scroll.add_child(_body)
	_message = Label.new()
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.add_theme_color_override("font_color", GOOD)
	_message.add_theme_font_size_override("font_size", 16)
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_message)
	var close := Button.new()
	close.text = "Close  ·  Esc"
	close.pressed.connect(close_panel)
	column.add_child(close)


func open() -> void:
	visible = true
	_message.text = ""
	_refresh()
	_scroll.scroll_vertical = 0


func close_panel() -> void:
	visible = false


func is_open() -> bool:
	return visible


func _meta():
	return get_node_or_null("/root/Roguelite")


func _refresh() -> void:
	if not visible:
		return
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	var meta = _meta()
	if meta == null:
		_frame.configure("Ledger unavailable", "scroll")
		return
	_frame.configure("The Waygate", "banner")
	_subtitle.text = "Set out from Hearthstead"
	_portal_rows(meta)


func _row(text: String, colour: Color, height: float = 26.0) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", colour)
	label.add_theme_font_size_override("font_size", 17)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(0, height)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.add_child(label)
	return label


func _button(text: String, callback: Callable, disabled: bool = false) -> Button:
	var button := Button.new()
	button.text = text
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.add_theme_font_size_override("font_size", 17)
	button.custom_minimum_size = Vector2(0, 42)
	button.disabled = disabled
	button.pressed.connect(callback)
	_body.add_child(button)
	return button


func _portal_rows(meta) -> void:
	var label := "Unarmed"
	var starter_note := ""
	if town != null and town.controller != null:
		var player_id: int = town.controller.player_for_peer(town.controller.local_peer_id)
		var equipped: Dictionary = town.warband.roster.equipped_of(player_id)
		var main_id := str(equipped.get("main", ""))
		label = str(State.ITEMS.get(main_id, {}).get("name", label))
		if StarterKits.is_starter_weapon(main_id):
			var kit := StarterKits.kit_for(main_id)
			label = "%s  ·  %s (%s)" % [str(kit.class_name), label, str(kit.outfit_name)]
			starter_note = str(kit.summary)
	var route := TextureRect.new()
	route.name = "DepartureVision"
	route.texture = ROUTE
	route.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	route.stretch_mode = TextureRect.STRETCH_SCALE
	route.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	route.custom_minimum_size.y = 112
	route.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.add_child(route)
	var place := VBoxContainer.new()
	place.position = Vector2(24, 21)
	place.add_theme_constant_override("separation", 0)
	place.mouse_filter = Control.MOUSE_FILTER_IGNORE
	route.add_child(place)
	var stage_label := Label.new()
	stage_label.text = "FIRST FLOOR   /   WATCHERS"
	stage_label.add_theme_font_size_override("font_size", 15)
	stage_label.add_theme_color_override("font_color", Color("e1c190"))
	place.add_child(stage_label)
	var biome := Label.new()
	biome.text = "The Briarwood"
	biome.add_theme_font_override("font", Ledger.FONT_DISPLAY)
	biome.add_theme_font_size_override("font_size", 36)
	biome.add_theme_color_override("font_color", Ledger.BONE)
	place.add_child(biome)
	_row("Starter kit   /   %s" % label, INK, 32)
	if not starter_note.is_empty():
		_row(starter_note, GOOD, 24)
	_row("Short, intense floors. Floor 1's First Skill Chest guarantees an active skill; your starter weapon nudges your build direction while RNG charts the tree (T). Bosses drop 2 Skill Chests (including a Boss Ascension Box). Buy extra SP at the Peddler (100g, doubling each buy).", MUTED, 68)
	var record := "First expedition" if int(meta.runs) == 0 else "Best floor %d" % int(meta.best_level)
	_row("%s   ·   Defeat The Lich on floor 10" % record, GOOD, 28)
	var world = town.get("host") if town != null else null
	var director = world.get("roguelite") if world != null else null
	var loading := director != null and bool(director.is_preparing())
	var busy := loading or (director != null and bool(director.is_running()))
	var depart := _button("Opening the gate…" if loading else "Enter the Briarwood", _start_run, busy)
	depart.name = "Depart"
	depart.alignment = HORIZONTAL_ALIGNMENT_CENTER
	depart.theme_type_variation = &"PrimaryButton"
	if not busy:
		depart.grab_focus()
	if busy and not loading:
		_row("A run is already live.", BLOOD, 24)


func _start_run() -> void:
	var world = town.get("host") if town != null else null
	if world == null:
		return
	var director = world.get("roguelite")
	if director == null:
		return
	var result: Dictionary = director.request_start_run()
	_message.text = str(result.get("message", ""))
	_message.add_theme_color_override("font_color",
		GOOD if bool(result.get("ok", false)) else BLOOD)
	if bool(result.get("ok", false)):
		close_panel()
