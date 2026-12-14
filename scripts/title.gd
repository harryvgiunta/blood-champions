extends Control
## Blood Champions' only door into the game: PLAY opens one world and hosts it,
## so a friend can JOIN the same session and spawn in the town beside you.
##
## There are no campaigns to name, list or load. The game is one world on this
## machine: PLAY resumes the world's save when there is one, seeds the first
## band when there is not, and hands the session to `GameFlow`. Everything after
## that happens in the town - the rack, the portal and the levels beyond it.
##
## The menu never changes scene itself. JOIN opens the socket and waits for the
## host's warband; the flow opens the world once it arrives.

const LedgerThemeScript = preload("res://scripts/ui/ledger_theme.gd")
const SettingsScript = preload("res://scripts/ui/settings_menu.gd")
const SfxScript = preload("res://scripts/audio/sfx.gd")
const UPnPHelper = preload("res://scripts/warband/upnp_helper.gd")
const HEARTHSTEAD_PLATE := preload("res://assets/ui/hearthstead_plate.png")
const HOME_KEYS := "Tab  ·  Select      /      Enter  ·  Open      /      Esc  ·  Settings"

const CREAM := Color("eee9db")
const MUTED := Color("a5b6b7")
const GOLD := Color("e9bf76")
const TEAL := Color("72cbb6")
const WARN := Color("e2a06a")

const DEFAULT_NAME := "Ranger"
const DEFAULT_ADDRESS := "127.0.0.1"
const DEFAULT_PORT := 7777
const MIN_PORT := 1024
const MAX_PORT := 65535
const NAME_LENGTH := 16
## The one world this machine plays. A folder of its own under `SaveSlots`, so a
## save written by another build of the engine can never sit in its way.
const WORLD_NAME := "Blood Champions"

var _status: Label
## PLAY: open (or resume) the world and host it for friends.
var play_button: Button
var join_button: Button
var _doors: VBoxContainer
var _settings_button: Button
var _footer_hint: Label
var _focus_ring: StyleBoxFlat

var _join_layer: Control
var _name_input: LineEdit
var _address_input: LineEdit
var _port_input: SpinBox
var _password_input: LineEdit
var _port_draft: String
var _port_edited := false
var _form_error: Label
var _host_name_input: LineEdit
var _host_port_input: SpinBox
var _host_name_edited := false
var _host_port_edited := false

var crash_notice: Panel
## Escape's own window: the menu has no pause to offer, but the mix still needs
## a door, and Escape is the one every screen in the game uses.
var settings
var _crash_report: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build()
	_build_crash_notice()
	_build_settings()
	play_button.grab_focus()
	# A session that ended under the player (the host left, a join never got an
	# answer) comes back to this screen; the reason is the first thing it says.
	var flow := get_node_or_null("/root/GameFlow")
	if flow != null:
		var notice := str(flow.take_notice())
		if not notice.is_empty():
			_set_status(notice, WARN)
		flow.notice_posted.connect(_on_notice_posted)
		flow.title_entry_changed.connect(_on_title_entry_changed)
		if DisplayServer.get_name() != "headless":
			RenderingServer.frame_post_draw.connect(_warm_world, CONNECT_ONE_SHOT | CONNECT_DEFERRED)
	print("BLOOD_CHAMPIONS_MENU_READY")


func _warm_world() -> void:
	if is_visible_in_tree():
		get_node("/root/GameFlow").warm_title_world(self)


func _build() -> void:
	theme = LedgerThemeScript.get_theme()

	_focus_ring = StyleBoxFlat.new()
	_focus_ring.draw_center = false
	_focus_ring.border_color = Color("ffdb9a")
	_focus_ring.set_border_width_all(2)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		_focus_ring.set_expand_margin(side, 2)
	_build_frontispiece()
	_doors = VBoxContainer.new()
	_doors.name = "Doors"
	add_child(_doors)
	_region(_doors, 0.065, 0.14, 0.44, 0.86)
	_doors.alignment = BoxContainer.ALIGNMENT_CENTER
	_doors.add_theme_constant_override("separation", 10)

	var seal := TextureRect.new()
	seal.texture = preload("res://assets/ui/theme/seal.png")
	seal.custom_minimum_size = Vector2(68, 68)
	seal.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	seal.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	seal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_doors.add_child(seal)
	_center_label(_doors, "B L O O D", 30, GOLD)
	var wordmark := _center_label(_doors, "Champions", 104, CREAM)
	wordmark.add_theme_font_override("font", LedgerThemeScript.FONT_DISPLAY)
	var rule := HSeparator.new()
	var hairline := StyleBoxLine.new()
	hairline.color = Color("846c52")
	rule.add_theme_stylebox_override("separator", hairline)
	rule.custom_minimum_size = Vector2(324, 24)
	rule.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_doors.add_child(rule)

	play_button = _plate(_doors, "PLAY", "PrimaryButton", _play)
	play_button.tooltip_text = "Spawn into the town and host a game. Friends join on this machine's UDP port."
	join_button = _plate(_doors, "JOIN GAME", "", _open_join)
	join_button.tooltip_text = "Join a friend's game and spawn in their town."

	var utilities := HBoxContainer.new()
	utilities.alignment = BoxContainer.ALIGNMENT_CENTER
	utilities.add_theme_constant_override("separation", 12)
	_doors.add_child(utilities)
	_settings_button = _plate(utilities, "Settings", "", _open_settings)
	_settings_button.custom_minimum_size = Vector2(156, 42)
	var quit := _plate(utilities, "Quit", "", _quit)
	quit.custom_minimum_size = Vector2(156, 42)

	var host_row := HBoxContainer.new()
	host_row.name = "HostIdentity"
	host_row.alignment = BoxContainer.ALIGNMENT_CENTER
	host_row.add_theme_constant_override("separation", 8)
	_doors.add_child(host_row)
	var cache := get_node_or_null("/root/NetCache")
	_host_name_input = LineEdit.new()
	_host_name_input.name = "HostName"
	_host_name_input.placeholder_text = "Your Name"
	_host_name_input.max_length = NAME_LENGTH
	_host_name_input.text = DEFAULT_NAME if cache == null else str(cache.player_name)
	_host_name_input.custom_minimum_size = Vector2(194, 34)
	_host_name_input.add_theme_font_size_override("font_size", 15)
	_host_name_input.add_theme_stylebox_override("focus", _focus_ring)
	_host_name_input.tooltip_text = "Display name when hosting."
	_host_name_input.text_changed.connect(func(_t: String): _host_name_edited = true)
	host_row.add_child(_host_name_input)
	_host_port_input = SpinBox.new()
	_host_port_input.name = "HostPort"
	_host_port_input.min_value = MIN_PORT
	_host_port_input.max_value = MAX_PORT
	_host_port_input.value = clampi(DEFAULT_PORT if cache == null else int(cache.host_port), MIN_PORT, MAX_PORT)
	_host_port_input.custom_minimum_size = Vector2(122, 34)
	_host_port_input.prefix = "UDP "
	_host_port_input.tooltip_text = "UDP port when hosting."
	var hpe := _host_port_input.get_line_edit()
	hpe.add_theme_font_size_override("font_size", 15)
	hpe.add_theme_stylebox_override("focus", _focus_ring)
	_host_port_input.value_changed.connect(func(_v: float): _host_port_edited = true)
	hpe.text_changed.connect(func(_t: String): _host_port_edited = true)
	host_row.add_child(_host_port_input)

	_status = _center_label(_doors, "", 19, TEAL)
	_status.custom_minimum_size.y = 50
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	_build_join_layer()


## An illustrated ledger spread. All art is static; the two pages share the
## project's stretching canvas and never start a camera or a particle system.
func _build_frontispiece() -> void:
	var heading := _center_label(self, "T H E   B L O O D   L E D G E R", 16, GOLD)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_region(heading, 0.045, 0.031, 0.5, 0.087)
	var folio := _center_label(self, "FRONTISPIECE     /     I", 16, MUTED)
	folio.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_region(folio, 0.5, 0.031, 0.955, 0.087)
	var plate := TextureRect.new()
	plate.name = "Hearthstead"
	plate.texture = HEARTHSTEAD_PLATE
	plate.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	plate.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(plate)
	_region(plate, 0.465, 0.104, 0.959, 0.83)
	var legend := _center_label(self, "Fig. I     ·     The run gate at Hearthstead", 23, CREAM)
	legend.add_theme_font_override("font", LedgerThemeScript.FONT_ITALIC)
	_region(legend, 0.465, 0.832, 0.959, 0.89)
	_footer_hint = _center_label(self, HOME_KEYS, 17, MUTED)
	_footer_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_region(_footer_hint, 0.045, 0.917, 0.955, 0.977)


func _region(control: Control, left: float, top: float, right: float, bottom: float) -> void:
	control.anchor_left = left
	control.anchor_right = right
	control.anchor_top = top
	control.anchor_bottom = bottom
	control.offset_left = 0
	control.offset_right = 0
	control.offset_top = 0
	control.offset_bottom = 0


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("172629"))
	# The dark flyleaf cuts across the plate page like the edge of a binding.
	draw_colored_polygon(PackedVector2Array([Vector2.ZERO, Vector2(size.x * 0.50, 0),
		Vector2(size.x * 0.443, size.y), Vector2(0, size.y)]), Color("141e21"))
	for y in [size.y * 0.09, size.y * 0.91]:
		var left := Vector2(size.x * 0.045, y)
		var right := Vector2(size.x * 0.955, y)
		draw_line(left, right, Color("79634f"), 1, true)
		for at in [left, right]:
			draw_colored_polygon(PackedVector2Array([at + Vector2(-4, 0), at + Vector2(0, -3),
				at + Vector2(4, 0), at + Vector2(0, 3)]), GOLD)


func _quit() -> void:
	_note("quit", {})
	get_node("/root/GameFlow").quit_game()


func _center_label(parent: Node, text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _plate(parent: Node, text: String, variation: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(324, 54)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.add_theme_font_size_override("font_size", 19)
	button.add_theme_stylebox_override("focus", _focus_ring)
	button.add_theme_color_override("font_focus_color",
		LedgerThemeScript.BRASS_TEXT if variation == "PrimaryButton" else LedgerThemeScript.BONE)
	if not variation.is_empty():
		button.theme_type_variation = variation
	button.pressed.connect(action)
	parent.add_child(button)
	return button


## Keep the soundtrack's place as the world opens, and answer the door with a
## blunt take pitched into the floor and sent through the reverb bus.
func _enter_score() -> void:
	SfxScript.play("menu_thud")
	var audio := get_node_or_null("/root/Audio")
	if audio != null:
		audio.start_run_music()


# --- PLAY -------------------------------------------------------------------

## One footer: the world on this machine and a session opened on it. The save
## slot is the game's own - the first launch makes it, every later launch resumes
## it - and the port is the one this machine last hosted on, so a friend who
## joined yesterday can join the same way today.
func _play() -> void:
	if play_button.disabled:
		return
	var flow := get_node_or_null("/root/GameFlow")
	if flow == null:
		_set_status("The game is unavailable.", WARN)
		return
	var slots := get_node_or_null("/root/SaveSlots")
	if slots == null:
		_set_status("The save ledger is unavailable.", WARN)
		return
	var id := str(slots.active)
	if id.is_empty() or slots.find(id) < 0:
		id = str(slots.new_slot(WORLD_NAME))
	if not bool(slots.bind(id)):
		_set_status("The world could not be opened.", WARN)
		return
	var cache := get_node_or_null("/root/NetCache")
	var player_name := DEFAULT_NAME if cache == null else str(cache.player_name)
	var port := DEFAULT_PORT if cache == null else int(cache.host_port)
	if _host_name_edited and _host_name_input != null:
		player_name = _clean_name(_host_name_input.text)
	if _host_port_edited and _host_port_input != null:
		var typed_hp := _host_port_input.get_line_edit().text.strip_edges().trim_prefix("UDP").strip_edges()
		if typed_hp.is_valid_int():
			var hp := int(typed_hp)
			if hp >= MIN_PORT and hp <= MAX_PORT:
				port = hp
	if cache != null:
		cache.remember_host(player_name, port)
	_set_status("Hosting on UDP %d. Friends JOIN on this port." % port)
	print("BLOOD_CHAMPIONS_MENU_PLAY port=%d name=%s slot=%s" % [port, player_name, id])
	_note("menu_play", {"port": port, "name": player_name, "slot": id})
	flow.play(port, player_name)
	if play_button.disabled:
		# Start the score at the hand-off, not while a cancelable door is open.
		tree_exiting.connect(_enter_score, CONNECT_ONE_SHOT)
	else:
		_enter_score()


# --- JOIN GAME --------------------------------------------------------------

func _build_join_layer() -> void:
	_join_layer = Control.new()
	_join_layer.name = "JoinLayer"
	_join_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_join_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	_join_layer.visible = false
	add_child(_join_layer)
	var panel := Panel.new()
	_join_layer.add_child(panel)
	_region(panel, 0.2525, 0.5, 0.2525, 0.5)
	panel.offset_left = -248
	panel.offset_right = 248
	panel.offset_top = -258
	panel.offset_bottom = 258
	panel.add_theme_stylebox_override("panel", LedgerThemeScript.iron_panel())
	_label(panel, "C O - O P", Vector2(32, 24), 16, GOLD)
	var heading := _label(panel, "Join a warband", Vector2(32, 43), 44, CREAM)
	heading.add_theme_font_override("font", LedgerThemeScript.FONT_DISPLAY)
	_label(panel, "Meet your host in Hearthstead.", Vector2(32, 100), 19, MUTED)
	_label(panel, "YOUR NAME", Vector2(32, 146), 15, GOLD)
	_name_input = _field(panel, Vector2(32, 172), 432)
	_name_input.max_length = NAME_LENGTH
	_label(panel, "HOST ADDRESS", Vector2(32, 232), 15, GOLD)
	_address_input = _field(panel, Vector2(32, 258), 282)
	_address_input.placeholder_text = "100.x.x.x or host:port"
	_address_input.focus_exited.connect(_split_pasted_endpoint)
	_label(panel, "UDP PORT", Vector2(332, 232), 15, GOLD)
	_port_input = _port_box(panel, Vector2(332, 258))
	_label(panel, "ROOM PASSWORD (OPTIONAL)", Vector2(32, 316), 14, GOLD)
	_password_input = _field(panel, Vector2(32, 340), 432)
	_password_input.secret = true
	_password_input.placeholder_text = "Leave blank if open"
	var confirm := _button(panel, "JOIN", Vector2(32, 444), Vector2(210, 46))
	confirm.theme_type_variation = "PrimaryButton"
	confirm.pressed.connect(_confirm_join)
	confirm.add_theme_color_override("font_focus_color", LedgerThemeScript.BRASS_TEXT)
	var cancel := _button(panel, "CANCEL", Vector2(254, 444), Vector2(210, 46))
	cancel.pressed.connect(_close_join)
	_form_error = _label(panel, "", Vector2(32, 392), 17, WARN)
	_form_error.size = Vector2(432, 46)
	_form_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _split_pasted_endpoint() -> void:
	if _address_input == null or _port_input == null:
		return
	var parsed := UPnPHelper.parse_endpoint(_address_input.text)
	var parsed_port := int(parsed.get("port", -1))
	if parsed_port >= MIN_PORT and parsed_port <= MAX_PORT:
		_address_input.text = str(parsed.address)
		_set_port(_port_input, parsed_port)


## Fills the form from the cache *now*, every time it opens. Reading it once in
## `_ready` froze the name, address and port at whatever the app started with,
## so a session that joined somewhere else kept offering dead values.
func _open_join() -> void:
	if join_button.disabled:
		return
	var cache := get_node_or_null("/root/NetCache")
	_name_input.text = DEFAULT_NAME if cache == null else str(cache.player_name)
	_address_input.text = DEFAULT_ADDRESS if cache == null else str(cache.address)
	_set_port(_port_input, clampi(DEFAULT_PORT if cache == null else int(cache.port), MIN_PORT, MAX_PORT))
	if _password_input != null:
		_password_input.text = ""
	_form_error.text = ""
	_show_home(false)
	_footer_hint.text = "Tab  ·  Select      /      Esc  ·  Cancel"
	_join_layer.visible = true
	_name_input.grab_focus()
	_name_input.select_all()


func _close_join() -> void:
	_join_layer.visible = false
	_form_error.text = ""
	_show_home(true)
	join_button.grab_focus()


func _show_home(shown: bool) -> void:
	_doors.visible = shown
	if crash_notice != null:
		crash_notice.visible = shown
	if shown:
		_footer_hint.text = HOME_KEYS


## Connects and waits on this screen: the world opens only once the host answers
## with its warband, and a refusal comes back through `notice_posted`.
func _confirm_join() -> void:
	if join_button.disabled:
		return
	var parsed := UPnPHelper.parse_endpoint(_address_input.text)
	var address := str(parsed.get("address", ""))
	if address.is_empty():
		_form_error.text = "Enter the host's address."
		_address_input.grab_focus()
		return
	var embedded_port := int(parsed.get("port", -1))
	if embedded_port >= 0:
		_address_input.text = address
		if embedded_port < MIN_PORT or embedded_port > MAX_PORT:
			_form_error.text = "Choose a UDP port between %d and %d." % [MIN_PORT, MAX_PORT]
			_port_input.get_line_edit().grab_focus()
			return
		_set_port(_port_input, embedded_port)
	var port := _typed_port(_port_input)
	if port < 0:
		_form_error.text = "Choose a UDP port between %d and %d." % [MIN_PORT, MAX_PORT]
		_port_input.get_line_edit().grab_focus()
		if _port_edited:
			_port_input.get_line_edit().text = _port_draft
		return
	_set_port(_port_input, port)
	var player_name := _clean_name(_name_input.text)
	var password := _password_input.text.strip_edges() if _password_input != null else ""
	var cache := get_node_or_null("/root/NetCache")
	if cache != null:
		cache.remember(player_name, address, port)
	_set_status("Joining %s:%d..." % [address, port])
	print("BLOOD_CHAMPIONS_MENU_JOIN address=%s port=%d name=%s" % [address, port, player_name])
	_note("menu_join", {"address": address, "port": port, "name": player_name})
	SfxScript.play("menu_thud")
	_close_join()
	var flow := get_node_or_null("/root/GameFlow")
	if flow == null:
		_set_status("The game is unavailable.", WARN)
		return
	flow.join_campaign(address, port, player_name, password)


# --- shared form pieces -----------------------------------------------------

## A name as the session will seat it: one line, sixteen characters, never blank.
func _clean_name(text: String) -> String:
	var clean := text.strip_edges().replace("\n", " ").replace("\r", " ").replace("\t", " ").left(NAME_LENGTH)
	return DEFAULT_NAME if clean.is_empty() else clean


func _field(parent: Control, at: Vector2, width: float) -> LineEdit:
	var field := LineEdit.new()
	field.position = at
	field.size = Vector2(width, 44)
	field.add_theme_font_size_override("font_size", 19)
	field.add_theme_stylebox_override("focus", _focus_ring)
	parent.add_child(field)
	return field


## Tab or a click can commit (and clamp) a SpinBox before JOIN runs. Keep the
## actual keystrokes through that focus change; never dial a corrected port.
func _typed_port(box: SpinBox) -> int:
	var typed := box.get_line_edit().text.strip_edges()
	if _port_edited:
		typed = _port_draft.strip_edges()
	if not typed.is_valid_int():
		return -1
	var port := int(typed)
	if port < MIN_PORT or port > MAX_PORT:
		return -1
	return port


## Writes the port a form is to show. A SpinBox refreshes its line edit from
## `value` on the next frame, never once the player has typed in it, so the line
## edit is written too: the field must not show one port while holding another.
func _set_port(box: SpinBox, port: int) -> void:
	box.value = port
	box.get_line_edit().text = str(port)
	_port_edited = false


func _port_box(parent: Node, position_at: Vector2) -> SpinBox:
	var box := SpinBox.new()
	box.position = position_at
	box.size = Vector2(132, 44)
	box.min_value = MIN_PORT
	box.max_value = MAX_PORT
	parent.add_child(box)
	var field := box.get_line_edit()
	field.add_theme_font_size_override("font_size", 19)
	field.add_theme_stylebox_override("focus", _focus_ring)
	field.text_changed.connect(func(text: String):
		_port_draft = text
		_port_edited = true)
	field.focus_exited.connect(_finish_port_edit, CONNECT_DEFERRED)
	return box


func _finish_port_edit() -> void:
	if _port_edited and _join_layer.visible:
		_port_input.get_line_edit().text = _port_draft
		_port_edited = false


func _label(parent: Node, text: String, position_at: Vector2, font_size: int, color: Color) -> Label:
	var result := Label.new()
	result.text = text
	result.position = position_at
	result.add_theme_font_size_override("font_size", font_size)
	result.add_theme_color_override("font_color", color)
	parent.add_child(result)
	return result


func _button(parent: Node, text: String, position_at: Vector2, size_at: Vector2) -> Button:
	var result := Button.new()
	result.text = text
	result.position = position_at
	result.size = size_at
	result.add_theme_stylebox_override("focus", _focus_ring)
	result.add_theme_font_size_override("font_size", 17)
	parent.add_child(result)
	return result


# --- settings, crash notice, status -----------------------------------------

## The world uses mouse-only index buttons. Enable tabbing on this title's own
## settings instance, without changing the quick menu or duplicating its pages.
func _build_settings() -> void:
	settings = SettingsScript.new()
	settings.name = "Settings"
	add_child(settings)
	for control: Button in settings.find_children("*", "Button", true, false):
		control.focus_mode = Control.FOCUS_ALL
		control.add_theme_stylebox_override("focus", _focus_ring)
	for first: Control in [settings.sound_button, settings.sound_page.music_mute,
			settings.fullscreen_button, settings.find_child("KeysBack", true, false)]:
		first.visibility_changed.connect(func():
			if first.is_visible_in_tree():
				first.grab_focus())
	settings.closed.connect(func():
		_show_home(true)
		_footer_hint.show()
		_settings_button.grab_focus())


func _open_settings() -> void:
	if play_button.disabled:
		_cancel_entry()
		return
	if settings == null:
		return
	if _join_layer.visible:
		_close_join()
	_show_home(false)
	_footer_hint.hide()
	settings.open()
	settings.sound_button.grab_focus()


## The logger writes a report for the last unclearly-ended session before the
## menu builds. Surface it here so a crashed player can find the file without
## knowing about user://logs; the report is local and never uploaded.
func _build_crash_notice() -> void:
	var log := get_node_or_null("/root/Log")
	if log == null:
		return
	var reports: Array = log.pending_crash_reports()
	if reports.is_empty():
		return
	_crash_report = reports[0]
	crash_notice = Panel.new()
	crash_notice.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	crash_notice.offset_left = -560
	crash_notice.offset_right = -64
	crash_notice.offset_top = -280
	crash_notice.offset_bottom = -90
	crash_notice.add_theme_stylebox_override("panel", LedgerThemeScript.lacquer_panel())
	add_child(crash_notice)
	_label(crash_notice, "PREVIOUS SESSION ENDED UNEXPECTEDLY", Vector2(20, 16), 17, CREAM)
	var detail := _label(crash_notice, "Crash report and session log saved.\nAttach both when reporting the problem.", Vector2(20, 44), 16, CREAM)
	detail.size = Vector2(456, 40)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var file_label := _label(crash_notice, str(_crash_report.get("text_path", "")).get_file(), Vector2(20, 92), 15, CREAM)
	file_label.size = Vector2(456, 24)
	file_label.clip_text = true
	var open_folder := _button(crash_notice, "OPEN CRASH REPORTS", Vector2(20, 124), Vector2(218, 44))
	open_folder.pressed.connect(log.open_crash_folder)
	var open_latest := _button(crash_notice, "OPEN LATEST REPORT", Vector2(250, 124), Vector2(226, 44))
	open_latest.pressed.connect(func(): log.open_report(0))
	_note("menu_crash_notice", {"session_id": str(_crash_report.get("session_id", "")), "reports": reports.size()})


## While the title is the waiting room, neither door can be pressed twice.
## Keep a mouse and a keyboard way out, as well as the normal Quit button.
func _on_title_entry_changed(message: String) -> void:
	var busy := not message.is_empty()
	play_button.disabled = busy
	join_button.disabled = busy
	_settings_button.text = "Cancel" if busy else "Settings"
	_footer_hint.text = "Esc  ·  Cancel" if busy else HOME_KEYS
	if busy:
		_set_status(message)
	elif tree_exiting.is_connected(_enter_score):
		tree_exiting.disconnect(_enter_score)


func _cancel_entry() -> void:
	get_node("/root/GameFlow").leave_warband()
	_set_status("Entry canceled.")
	play_button.grab_focus()


## A join that came to nothing while the title stood. The line is shown here and
## taken from the flow at once, so the next title does not repeat a stale reason.
func _on_notice_posted(text: String) -> void:
	if play_button.disabled:
		_on_title_entry_changed("")
	_set_status(text, WARN)
	if _join_layer.visible:
		_form_error.text = text
	var flow := get_node_or_null("/root/GameFlow")
	if flow != null:
		flow.take_notice()


func _set_status(message: String, color: Color = TEAL) -> void:
	if _status == null:
		return
	_status.text = message
	_status.add_theme_color_override("font_color", color)


func _note(message: String, data: Dictionary = {}) -> void:
	var log := get_node_or_null("/root/Log")
	if log != null:
		log.event("menu", message, data)


## A focused LineEdit normally consumes Escape to end editing. On this form
## Escape is the labelled Cancel action, even on the initially selected name.
func _input(event: InputEvent) -> void:
	if play_button != null and play_button.disabled and event.is_action_pressed("ui_cancel"):
		_cancel_entry()
		get_viewport().set_input_as_handled()
		return
	if _join_layer != null and _join_layer.visible and event.is_action_pressed("ui_cancel"):
		_close_join()
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if settings != null and settings.is_open():
		settings.close()
	elif _join_layer != null and _join_layer.visible:
		_close_join()
	else:
		_open_settings()
	get_viewport().set_input_as_handled()
