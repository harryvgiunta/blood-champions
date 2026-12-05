class_name WarbandHud
extends CanvasLayer
## The in-battle readout for a possession game: the soul you are inside, the band
## you can jump into, the purse, and the one prompt that matters right now.
##
## It owns no gameplay state. Possession and campaign changes reconcile the
## plates; combat meters sample live values without rebuilding those plates.
## The tactical screen (O) is `WarbandScreen`.
##
## ## Where it sits
##
## The body and its numbered loadout share the bottom left. The roster and
## its dispositions sit opposite them. During a run, the encounter ledger
## carries the purse; in town, it rides the band header. The middle is for
## aiming and real interaction prompts, not a second account of the floor.

const Ledger = preload("res://scripts/ui/ledger_theme.gd")
const Contracts = preload("res://scripts/warband/warband_contracts.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const AbilitySlotScript = preload("res://scripts/ability_slot.gd")
const CharacterPreview = preload("res://scripts/character_preview.gd")
const Looks = preload("res://scripts/warband/warband_looks.gd")
const State = preload("res://scripts/player_state.gd")
const ArmorData = preload("res://scripts/armor_data.gd")
const Perf = preload("res://scripts/perf_probe.gd")
const PointerGate = preload("res://scripts/pointer_gate.gd")

const LAYER := 6
const PANEL_WIDTH := 244.0  # The band, not the wider vitals and skill dock.
const MARGIN := 14.0
const PANEL_PAD := 10
## The bust: portrait proportions, framed by `clamp.png` nine-sliced at 14 px. It
## is a face for a corner, not a character sheet.
const PORTRAIT_SIZE := Vector2(66, 82)
const METER_HEIGHT := 10.0
## The colours the Blood Ledger already uses, read from the one theme so the HUD
## and the screens cannot drift apart.
const BONE := Ledger.BONE
const BONE_DIM := Ledger.BONE_DIM
const BRASS := Color("d9b877")
const MUTED := Color("9c8a6a")
## The disposition word under a band row: brass, but quiet enough to sit under a
## name it is not competing with.
const DISPOSITION_INK := Color("b79a68")
const ALIVE_INK := Color("7fd7c4")
const DOWNED_INK := Color("e08a3c")
const DEAD_INK := Color("8a827a")
const HEALTH_FILL := Color("ae4640")
const STAMINA_FILL := Color("459082")
const METER_BACK := Color("14181a")
const METER_EDGE := Color("46443f")
## How a disposition reads on the band rows: the small medallion of the ledger's
## icon set, and the word under the name.
const DISPOSITION_BADGE := {
	Contracts.DISPOSITION_TANK: "shield",
	Contracts.DISPOSITION_MELEE: "blade",
	Contracts.DISPOSITION_BOW: "bow",
}
## How long a break-off (or an ally coming back) is said in the banner, and how
## long that merc is kept quiet after it: the standing line carries the state, the
## banner is only the moment.
const AGGRO_BANNER_SECONDS := 3.5
const AGGRO_REPEAT_SECONDS := 6.0
## A starter hand and its vitals share the same rim. Additional purchased
## slots extend only the keys, not the length of the health meter.
const TILE_GAP := 3
const TILE_SIZE := 58.0
const SOUL_WIDTH := (TILE_SIZE + TILE_GAP) * AbilityRules.SLOT_COUNT - TILE_GAP + PANEL_PAD * 2
## Nothing in the warband is clicked while the pointer is captured, so the
## reticle is the only thing that says where the soul is aiming. It is drawn by
## `Reticle` below, which carries its own measurements.

var _warband = null
var _body = null
var _merc_id := -1
var _merc_name := ""
## Who the soul is watching while it has no body of its own (see `set_watching`).
var _watching_name := ""
var _watching_holder := ""

var _name_label: Label
var _state_label: Label
var _health_label: Label
var _health_bar: ProgressBar
var _stamina_label: Label
var _stamina_bar: ProgressBar
## The bust: a second rig on its own SubViewport, drawn only when the body or its
## kit changes. Keep the kit copy returned by the roster, not a formatted key.
var _portrait = null
var _portrait_eye: TextureRect
var _portrait_merc := -1
var _portrait_gear: Dictionary = {}
var _portrait_source = null
var _portrait_pending := false
## The health state the bust was last tinted for (`_tint_portrait`).
var _portrait_state := -2
var _identity: GridContainer
var _hotbar: PanelContainer
var _ability_tiles: Array = []
var _painted_state := -2
var _chip_styles := {}
var _health_readout := Vector2(-1, -1)
var _stamina_readout := Vector2(-1, -1)
var _live_tiles := 0
var _grant_states: Array = []
var _grant_loadout: Array = []
var _grant_starters: Dictionary = {}
var _grant_weapon := ""
var _grant_hands := Vector4i.ZERO
var _grant_slots := -1
var _grant_stats: Variant
var _last_physics_frame := -1
var _squad_box: VBoxContainer
## One row per mercenary on the field, keyed by id and kept across frames: the
## rows carry textures now, so a repaint updates them where they stand instead of
## freeing and rebuilding the band every time somebody takes a hit.
var _rows: Dictionary = {}
var _party_label: Label
## The band's own fights: a standing line under the roster while an AI ally is in
## one (`set_aggro`), and the ids it named last frame so a break-off is announced
## once. `_aggro_mute` holds a merc's cooldown after that line, because a body
## pacing in and out of `engage_radius` is one break-off, not five.
var _aggro_box: VBoxContainer
var _aggro_label: Label
var _aggro_ids: Array[int] = []
var _aggro_report: Array = []
var _aggro_names: Dictionary = {}   # merc_id -> the name last reported
var _aggro_mute: Dictionary = {}    # merc_id -> seconds of quiet left
var _purse_label: Label
var _prompt_label: Label
var _status_label: Label
var _status_seconds := 0.0
## The aim reticle, drawn at the screen centre while the mouse is captured.
var _reticle: Reticle

func _ready() -> void:
	layer = LAYER
	_build()
	_on_warband_changed()
	_refresh_body(true)

func configure(warband) -> void:
	if is_instance_valid(_warband) and _warband.changed.is_connected(_on_warband_changed):
		_warband.changed.disconnect(_on_warband_changed)
	_warband = warband
	if _warband != null and not _warband.changed.is_connected(_on_warband_changed):
		_warband.changed.connect(_on_warband_changed)
	_on_warband_changed()


## The purse moved or a piece of kit did: the rail and the bust both read the
## warband, and the bust re-dresses only if what it shows actually changed.
func _on_warband_changed() -> void:
	_refresh_purse()
	_refresh_squad()
	_refresh_portrait()

## The body the local soul is inside. `merc_name` is the roster name; a null
## body means the soul is between bodies (spectating a wipe).
func set_body(body, merc_name: String = "", merc_id: int = -1) -> void:
	_body = body
	var source = body.get("rig") if is_instance_valid(body) and DisplayServer.get_name() != "headless" else null
	if source != _portrait_source:
		if is_instance_valid(_portrait_source):
			_portrait_source.loadout_changed.disconnect(_queue_run_portrait)
		_portrait_source = source if is_instance_valid(source) and source.has_signal("loadout_changed") else null
		if _portrait_source != null:
			_portrait_source.loadout_changed.connect(_queue_run_portrait)
	_merc_id = merc_id
	_merc_name = merc_name
	if body != null and merc_id < 0:
		_merc_id = _roster_id_for(body)
	if _merc_id >= 0 and merc_name.is_empty() and _warband != null:
		_merc_name = _warband.roster.name_of(_merc_id)
	# Paint now: a tutorial card pauses the tree before `_process` ever runs, and
	# a body panel that reads "No body" behind it is a lie.
	_refresh_body(true)
	_refresh_squad()
	_refresh_portrait()

## The body the soul watches while every living body is taken: `merc_name` is
## the mercenary, `holder` the player inside him ("" for none). The body panel
## says so instead of "No body", so a player whose last body fell knows they are
## watching a friend, not looking at a frozen camera. `""` puts it away.
func set_watching(merc_name: String, holder: String = "") -> void:
	_watching_name = merc_name
	_watching_holder = holder
	_refresh_body(true)

## The two body-panel lines, for tests that must not read a private label.
func body_lines() -> Array[String]:
	var out: Array[String] = []
	if _name_label != null:
		out.append(_name_label.text)
	if _state_label != null:
		out.append(_state_label.text)
	return out

## One contextual action under the aim point: revive, loot, use a gate, etc.
func set_prompt(text: String) -> void:
	if _prompt_label != null and _prompt_label.text != text:
		_prompt_label.text = text
		_prompt_label.visible = not text.is_empty()

## The purse strip's text: the band's gold.
func purse_line() -> String:
	return str(_purse_label.text) if _purse_label != null else ""


func show_purse(shown: bool) -> void:
	if _purse_label != null:
		_purse_label.visible = shown


## The temporary banner's current text, for a test that must not read a private
## label.
func status_line() -> String:
	return str(_status_label.text) if _status_label != null else ""


## A temporary banner ("Reviving...", "Dorn is down").
func set_status(text: String, seconds: float = 2.5) -> void:
	if _status_label == null:
		return
	_status_label.text = text
	_status_label.visible = not text.is_empty()
	_status_seconds = maxf(0.0, seconds)
	_status_label.modulate.a = 1.0

func _process(delta: float) -> void:
	Perf.begin("hud")
	# The reticle belongs to the aiming body, so it is up exactly while the player
	# holds the pointer: a panel opens, the cursor comes back, the crosshair goes
	# away. A capture tool sets `PointerGate.preview_aim` to frame that look
	# without taking the desktop's cursor for it.
	if _reticle != null:
		_reticle.visible = PointerGate.aiming() and is_instance_valid(_body)
	if _status_seconds > 0.0:
		_status_seconds -= delta
		if _status_seconds < 0.38:
			_status_label.modulate.a = smoothstep(0.0, 0.38, _status_seconds)
		if _status_seconds <= 0.0:
			_status_label.visible = false
	# A merc's quiet window after its break-off line. Counted here rather than in
	# `set_aggro` so it runs on the HUD's own clock whatever the world does.
	if not _aggro_mute.is_empty():
		for merc_id in _aggro_mute.keys():
			var left := float(_aggro_mute[merc_id]) - delta
			if left <= 0.0:
				_aggro_mute.erase(merc_id)
			else:
				_aggro_mute[merc_id] = left
	var frame := Engine.get_physics_frames()
	if frame != _last_physics_frame:
		_last_physics_frame = frame
		_refresh_body()
		for merc_id in _rows:
			_update_row_vitals(_rows[merc_id])
	Perf.end()

func _build() -> void:
	var root_control := Control.new()
	root_control.name = "Root"
	root_control.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root_control)

	_reticle = Reticle.new()
	_reticle.name = "Crosshair"
	_reticle.set_anchors_preset(Control.PRESET_FULL_RECT)
	_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_control.add_child(_reticle)

	_build_soul_plate(root_control)
	_build_band_plate(root_control)

	_prompt_label = _notice(root_control, "Prompt", 21, BONE)
	_prompt_label.anchor_left = 0.27
	_prompt_label.anchor_right = 0.73
	_prompt_label.anchor_top = 0.65
	_prompt_label.anchor_bottom = 0.65
	_prompt_label.offset_left = 0
	_prompt_label.offset_right = 0
	_prompt_label.offset_top = 0
	_prompt_label.offset_bottom = 0
	_status_label = _notice(root_control, "Status", 20, BONE_DIM)
	_status_label.anchor_left = 0.32
	_status_label.anchor_right = 0.68
	_status_label.offset_left = 0
	_status_label.offset_right = 0
	_status_label.offset_top = MARGIN + 3


func _notice(parent: Control, id: String, font_size: int, ink: Color) -> Label:
	var label := _text(parent, "", font_size, ink)
	label.name = id
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_outline_color", Color("211b17"))
	label.add_theme_constant_override("outline_size", 4)
	label.visible = false
	return label


# --- the soul's plate ------------------------------------------------------

## The bottom left: the body the soul is inside, as one plate, with the hotbar
## under it. The bust in the ledger's iron clamp, the name and its state, health
## over stamina - all of it in the same object, so the eye never has to cross the
## screen to read the body it is driving. The hotbar is a separate plate below,
## because ten compact keys are wider than the body plate and the two measures
## should not fight.
func _build_soul_plate(parent: Control) -> void:
	var column := VBoxContainer.new()
	column.name = "SoulColumn"
	column.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	column.grow_vertical = Control.GROW_DIRECTION_BEGIN
	column.offset_left = MARGIN
	column.offset_right = MARGIN + SOUL_WIDTH
	column.offset_top = -MARGIN
	column.offset_bottom = -MARGIN
	column.add_theme_constant_override("separation", 1)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(column)

	var plate := PanelContainer.new()
	plate.name = "SoulPanel"
	plate.add_theme_stylebox_override("panel", _plate_style())
	plate.custom_minimum_size = Vector2(SOUL_WIDTH, 0)
	plate.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(plate)
	var body := VBoxContainer.new()
	body.name = "Body"
	body.add_theme_constant_override("separation", 6)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_child(body)

	var head := HBoxContainer.new()
	head.name = "Head"
	head.add_theme_constant_override("separation", 8)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(head)
	head.add_child(_build_portrait())

	var vitals := VBoxContainer.new()
	vitals.name = "Vitals"
	vitals.add_theme_constant_override("separation", 2)
	vitals.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vitals.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vitals.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(vitals)

	_identity = GridContainer.new()
	_identity.columns = 2
	_identity.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_identity.add_theme_constant_override("h_separation", 6)
	_identity.add_theme_constant_override("v_separation", 0)
	vitals.add_child(_identity)
	_name_label = Label.new()
	_name_label.name = "Name"
	_name_label.text = "No body"
	_name_label.add_theme_font_override("font", Ledger.FONT_DISPLAY)
	_name_label.add_theme_font_size_override("font_size", 23)
	_name_label.add_theme_color_override("font_color", BONE)
	_name_label.clip_text = true
	_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_identity.add_child(_name_label)

	# The state line carries two different things: the one word a living, downed
	# or dead body is (on the ledger's own chip), or the sentence a soul with no
	# body has to say. Same label, no chip in the second case.
	_state_label = Label.new()
	_state_label.name = "State"
	_state_label.add_theme_font_override("font", Ledger.FONT_BODY)
	_state_label.add_theme_font_size_override("font_size", 13)
	_state_label.add_theme_color_override("font_color", ALIVE_INK)
	_state_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_state_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_identity.add_child(_state_label)

	# Health over stamina: the two bars are the same widget in two colours, each
	# with the number it is spent down to.
	var health := _meter_row(vitals, "Health", HEALTH_FILL)
	_health_bar = health[0]
	_health_label = health[1]
	_health_bar.name = "Health"
	var stamina := _meter_row(vitals, "Stamina", STAMINA_FILL)
	_stamina_bar = stamina[0]
	_stamina_label = stamina[1]
	_stamina_bar.name = "Stamina"

	_build_hotbar(column)


## The hotbar keys, under the soul's plate. One tile per key the body's bar can
## have - five, or more once a run's upgrade buys them - built up to
## `AbilityRules.MAX_SLOT_COUNT` and hidden past the live row, so a key the run
## bought mid-fight appears without rebuilding the plate and a five-key bar still
## reads as five frames.
func _build_hotbar(parent: Node) -> void:
	var panel := PanelContainer.new()
	_hotbar = panel
	panel.name = "Hotbar"
	panel.add_theme_stylebox_override("panel", _plate_style())
	panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(panel)
	var stack := VBoxContainer.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_theme_constant_override("separation", 2)
	panel.add_child(stack)
	var caption := HBoxContainer.new()
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(caption)
	var title := _text(caption, "Skills  /  stamina cost", 15, BRASS)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text(caption, "Tab  ·  Swap hands", 15, BONE_DIM)
	var row := HBoxContainer.new()
	row.name = "Abilities"
	row.add_theme_constant_override("separation", TILE_GAP)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(row)
	_ability_tiles.clear()
	for index in AbilityRules.MAX_SLOT_COUNT:
		var tile = AbilitySlotScript.new()
		tile.name = "Ability%d" % (index + 1)
		tile.configure(index, TILE_SIZE)
		row.add_child(tile)
		_ability_tiles.append(tile)


## The bust: the body in the iron clamp the menus are built out of. It renders
## only when the body or its kit changes (`_refresh_portrait`), so a static
## portrait costs nothing a frame.
func _build_portrait() -> Control:
	var frame := Panel.new()
	frame.name = "Portrait"
	frame.custom_minimum_size = PORTRAIT_SIZE
	frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.052, 0.060, 0.062, 0.97)
	back.set_corner_radius_all(3)
	frame.add_theme_stylebox_override("panel", back)

	_portrait = CharacterPreview.new()
	_portrait.name = "Bust"
	_portrait.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_portrait.offset_left = 4
	_portrait.offset_top = 4
	_portrait.offset_right = -4
	_portrait.offset_bottom = -4
	_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait.visible = false
	_portrait.set_bust(true)
	frame.add_child(_portrait)

	# No body to show: the theme's own eye, since a soul watching a friend is
	# the one state that is not a portrait of anybody.
	_portrait_eye = TextureRect.new()
	_portrait_eye.name = "NoBody"
	_portrait_eye.texture = Ledger.icon_large("eye")
	_portrait_eye.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait_eye.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait_eye.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_portrait_eye.offset_left = 14
	_portrait_eye.offset_top = 20
	_portrait_eye.offset_right = -14
	_portrait_eye.offset_bottom = -20
	_portrait_eye.modulate = Color(1.0, 1.0, 1.0, 0.5)
	_portrait_eye.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(_portrait_eye)

	var clamp := NinePatchRect.new()
	clamp.name = "Clamp"
	clamp.texture = load(Ledger.DIR + "clamp.png")
	clamp.patch_margin_left = 14
	clamp.patch_margin_right = 14
	clamp.patch_margin_top = 14
	clamp.patch_margin_bottom = 14
	clamp.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	clamp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(clamp)
	return frame


## One labelled meter: a caps caption, the bar and the number, so health and
## stamina read apart at a glance instead of by colour alone. The three columns
## are as narrow as the widest string each carries ("STAMINA", "1000 / 1000").
func _meter_row(parent: Node, caption: String, fill: Color) -> Array:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(row)
	var cap := _text(row, caption, 15, BONE_DIM)
	cap.custom_minimum_size = Vector2(51, 0)
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(52, METER_HEIGHT)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.value = 1.0
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("background", _meter_trough())
	bar.add_theme_stylebox_override("fill", _meter_fill(fill))
	row.add_child(bar)
	var value := _text(row, "", 16, BONE)
	value.custom_minimum_size = Vector2(83, 0)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return [bar, value]


# --- the band's plate ------------------------------------------------------

## The top right: the purse on a rail, then a row per mercenary on the field and
## how he fights. The campaign ledger is its own smaller plate under it.
func _build_band_plate(parent: Control) -> void:
	var column := VBoxContainer.new()
	column.name = "BandColumn"
	column.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	column.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	column.offset_left = -MARGIN - PANEL_WIDTH
	column.offset_right = -MARGIN
	column.offset_top = MARGIN
	column.offset_bottom = MARGIN
	column.add_theme_constant_override("separation", 6)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(column)

	var plate := PanelContainer.new()
	plate.name = "BandPanel"
	plate.add_theme_stylebox_override("panel", _plate_style())
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(plate)
	var body := VBoxContainer.new()
	body.name = "Body"
	body.add_theme_constant_override("separation", 4)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_child(body)

	# Town keeps the purse here. The run ledger shows it alongside banked keys.
	var rail := PanelContainer.new()
	rail.name = "PurseRail"
	rail.add_theme_stylebox_override("panel", _rail_style())
	rail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(rail)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rail.add_child(head)
	var title := _text(head, "The Warband", 20, BONE)
	title.add_theme_font_override("font", Ledger.FONT_DISPLAY)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_purse_label = _text(head, "", 16, BRASS)
	_purse_label.name = "Purse"
	_purse_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	# One row per mercenary on the field. `_refresh_squad` keeps these nodes and
	# updates them in place: the rows carry textures, and a body taking a hit must
	# not rebuild the band.
	_squad_box = VBoxContainer.new()
	_squad_box.name = "Squad"
	_squad_box.add_theme_constant_override("separation", 3)
	_squad_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(_squad_box)

	# How the band picks its fights. It is a state, not a key line: the O screen
	# is where it is changed.
	_party_label = _text(body, "", 13, BONE_DIM)
	_party_label.name = "PartyMode"
	_party_label.visible = false

	# The band's fights, outside the roster's own repaint, written by `set_aggro`
	# alone and hidden while the band is whole.
	_aggro_box = VBoxContainer.new()
	_aggro_box.name = "Aggro"
	_aggro_box.add_theme_constant_override("separation", 1)
	_aggro_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(_aggro_box)
	_aggro_label = Label.new()
	_aggro_label.name = "AggroLine"
	_aggro_label.add_theme_font_override("font", Ledger.FONT_BODY)
	_aggro_label.add_theme_font_size_override("font_size", 15)
	_aggro_label.add_theme_color_override("font_color", BRASS)
	_aggro_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_aggro_label.custom_minimum_size = Vector2(PANEL_WIDTH - 2 * PANEL_PAD, 0)
	_aggro_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_aggro_label.visible = false
	_aggro_box.add_child(_aggro_label)


# --- the ledger's materials ------------------------------------------------

## A plate: the menus' planished iron slab, with its nine-slice margins turned
## into the padding the HUD's content sits inside.
func _plate_style() -> StyleBoxTexture:
	var box := Ledger.iron_panel()
	box.content_margin_left = PANEL_PAD
	box.content_margin_right = PANEL_PAD
	box.content_margin_top = PANEL_PAD - 2
	box.content_margin_bottom = PANEL_PAD - 2
	return box


## The header band: the same rail every window is titled on.
func _rail_style() -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = load(Ledger.DIR + "rail.png")
	box.texture_margin_left = 12
	box.texture_margin_right = 12
	box.texture_margin_top = 0
	box.texture_margin_bottom = 0
	box.content_margin_left = 8
	box.content_margin_right = 8
	box.content_margin_top = 1
	box.content_margin_bottom = 2
	return box


func _meter_trough() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = METER_BACK
	box.border_color = METER_EDGE
	box.set_border_width_all(1)
	box.set_corner_radius_all(2)
	return box


func _meter_fill(fill: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.set_corner_radius_all(2)
	return box


func _text(parent: Node, text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", Ledger.FONT_BODY)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label

## The stamina bar, for tests and for any scene that wants to highlight it.
func stamina_bar() -> ProgressBar:
	return _stamina_bar

## One tile per key up to `AbilityRules.MAX_SLOT_COUNT`, in key order (1..5, then
## 6..0 for the keys a run's upgrade buys). Tiles past the live row are hidden.
func ability_tiles() -> Array:
	return _ability_tiles.duplicate()

func _refresh_body(force: bool = false) -> void:
	if _name_label == null:
		return
	if not is_instance_valid(_body):
		var last := -1
		if _watching_name.is_empty() and _warband != null and _merc_id >= 0:
			last = int(_warband.roster.state_of(_merc_id))
		if not force and _health_readout.x < 0 and last == _painted_state:
			return
		if not _watching_name.is_empty():
			_name_label.text = "WATCHING  %s" % _watching_name
			_state_label.text = ("%s is inside  ·  no body is free" % _watching_holder) \
				if not _watching_holder.is_empty() else "No body is free"
			_paint_state(-1)
		else:
			_name_label.text = _merc_name if not _merc_name.is_empty() else "No body"
			if last >= 0:
				_state_label.text = Contracts.state_name(last).to_upper()
				_paint_state(last)
			else:
				_state_label.text = "The warband is down"
				_paint_state(-1)
		_health_readout = Vector2(-1, -1)
		_stamina_readout = Vector2(-1, -1)
		_health_bar.value = 0.0
		_health_label.text = ""
		_stamina_bar.value = 0.0
		_stamina_label.text = ""
		_resize_hotbar(0)
		_grant_slots = -1
		_tint_portrait(-1)
		return
	var health: float = float(_body.get("health"))
	var max_health: float = maxf(1.0, float(_body.get("max_health")))
	var downed: bool = bool(_body.get("downed"))
	var state := Contracts.HealthState.DOWNED if downed else (
		Contracts.HealthState.ALIVE if bool(_body.get("alive")) else Contracts.HealthState.DEAD)
	var title := _merc_name if not _merc_name.is_empty() else str(_body.get("display_name"))
	if _name_label.text != title:
		_name_label.text = title
	if force or state != _painted_state or _health_readout.x < 0:
		_state_label.text = Contracts.state_name(state).to_upper()
		_paint_state(state)
	_health_readout = _update_meter(_health_bar, _health_label, _health_readout,
		Vector2(health, max_health))
	_stamina_readout = _update_meter(_stamina_bar, _stamina_label, _stamina_readout,
		Vector2(float(_body.stamina), maxf(1.0, float(_body.max_stamina))))
	_refresh_skills(force)
	_tint_portrait(state)


func _update_meter(bar: ProgressBar, label: Label, previous: Vector2, current: Vector2) -> Vector2:
	if previous != current:
		if previous.y != current.y:
			bar.max_value = current.y
		bar.value = current.x
		if previous.round() != current.round():
			label.text = "%d / %d" % [roundi(current.x), roundi(current.y)]
	return current


## The state line: the ledger's own chip for a body that is alive, downed or
## dead, and plain type for the sentence a soul with no body has to read.
## `-1` is neither: "no body" is not a health state.
func _paint_state(state: int) -> void:
	if state == _painted_state:
		return
	_painted_state = state
	# A free soul has a sentence, not a one-word chip. Give the watched
	# mercenary and the name of their holder separate lines in that case.
	_identity.columns = 1 if state < 0 else 2
	if state < 0:
		if not _chip_styles.has(state):
			_chip_styles[state] = StyleBoxEmpty.new()
		_state_label.add_theme_stylebox_override("normal", _chip_styles[state])
		_state_label.add_theme_color_override("font_color", MUTED)
		return
	var ink := ALIVE_INK
	var chip := "alive"
	match state:
		Contracts.HealthState.DOWNED:
			ink = DOWNED_INK
			chip = "downed"
		Contracts.HealthState.DEAD:
			ink = DEAD_INK
			chip = "dead"
	_state_label.add_theme_color_override("font_color", ink)
	if not _chip_styles.has(state):
		_chip_styles[state] = _chip_style(chip)
	_state_label.add_theme_stylebox_override("normal", _chip_styles[state])

## Resolve the runner's grant/cost snapshot on a kit, assignment, width or run
## modifier change. In between, only occupied keys have a combat readout.
func _refresh_skills(force: bool = false) -> void:
	var runner = _body.get("ability")
	var rig = runner.rig if is_instance_valid(runner) else null
	if not is_instance_valid(rig):
		_reticle.set_sights(false)
		if force or _grant_slots != -1 or _live_tiles == 0:
			_grant_slots = -1
			_paint_grants([])
		return
	var slots := AbilityRules.slots_for(rig)
	var weapon := str(rig.weapon)
	# Use the hand we already sampled, never a second aim ray. Only a change
	# of sight queues a draw; a running bow/throw clock never does.
	_reticle.set_sights(_painted_state == Contracts.HealthState.ALIVE and
		(weapon == "bow" or rig.staff_active or rig.phase == "T_DRAW" or rig.phase == "T_HOLD"))
	var hands: Vector4i = runner.grant_hand_key()
	var assigned: Array = rig.ability_loadout
	var starters: Dictionary = rig.starter_choices
	var run = _body.get("roguelite")
	# ProcEngine replaces its aggregate only when stacks change. The runner,
	# not the HUD, resolves the new per-family stamina costs in that case.
	var stats: Variant = run.engine.stats() if is_instance_valid(run) and run.engine != null else null
	if force or slots != _grant_slots or weapon != _grant_weapon or hands != _grant_hands \
			or assigned != _grant_loadout or starters != _grant_starters or not is_same(stats, _grant_stats):
		_grant_slots = slots
		_grant_weapon = weapon
		_grant_hands = hands
		_grant_loadout = assigned.duplicate()
		_grant_starters = starters.duplicate()
		_grant_stats = stats
		_paint_grants(runner.hud_states())
		return
	var stamina := float(_body.stamina)
	var cooldowns: PackedFloat32Array = runner.cooldowns
	for index in _grant_states.size():
		var grant: Dictionary = _grant_states[index]
		if not grant.is_empty():
			var remaining := cooldowns[index] if index < cooldowns.size() else 0.0
			_ability_tiles[index].update_combat(runner.active and grant.id == runner.active_id, remaining,
				stamina >= float(grant.stamina_cost))


func _paint_grants(states: Array) -> void:
	_grant_states = states
	_resize_hotbar(maxi(states.size(), AbilityRules.SLOT_COUNT))
	for index in _live_tiles:
		_ability_tiles[index].update_state(states[index] if index < states.size() else {})


func _resize_hotbar(count: int) -> void:
	_hotbar.visible = count > 0
	for index in range(count, _live_tiles):
		_ability_tiles[index].visible = false
	_live_tiles = count

func _refresh_squad() -> void:
	if _squad_box == null:
		return
	# Reconcile membership/order only on a campaign or possession change. Keep
	# live references for health mirroring (it doesn't emit Warband.changed).
	var ids: Array[int] = []
	if _warband != null:
		for record in _warband.roster.records():
			if not bool(record.get("reserve", false)):
				ids.append(int(record.id))
	# A body that left the field (or was finished) loses its row at once; the
	# rest are kept and painted where they stand. The rows carry textures now, so
	# a band taking hits must not rebuild them frame after frame.
	for merc_id in _rows.keys():
		if ids.has(int(merc_id)):
			continue
		var stale: Dictionary = _rows[merc_id]
		_squad_box.remove_child(stale["root"])
		(stale["root"] as Node).queue_free()
		_rows.erase(merc_id)
	for index in ids.size():
		var merc_id := ids[index]
		if not _rows.has(merc_id):
			_rows[merc_id] = _make_row(merc_id)
		var row: Dictionary = _rows[merc_id]
		if row.root.get_index() != index:
			_squad_box.move_child(row.root, index)
		row.record = _warband.roster.find(merc_id)
		_apply_row_identity(row, merc_id)
		_update_row_vitals(row)
	# How the band picks its fights - the state, not the key: O is where it moves.
	var mode := str(_warband.party_mode) if _warband != null else ""
	if _party_label != null:
		_party_label.text = ("Stance   ·   " + mode.capitalize()) if not mode.is_empty() else ""
		_party_label.visible = not mode.is_empty()


## One mercenary's row: the badge for how he fights, his name over that word, his
## health and his state. Built once per body, then updated in place.
func _make_row(merc_id: int) -> Dictionary:
	var root := HBoxContainer.new()
	root.name = "Mercenary%d" % merc_id
	root.add_theme_constant_override("separation", 5)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_squad_box.add_child(root)

	var badge := TextureRect.new()
	badge.name = "Badge"
	badge.custom_minimum_size = Vector2(24, 24)
	badge.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	badge.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(badge)

	var cell := VBoxContainer.new()
	cell.name = "Identity"
	cell.add_theme_constant_override("separation", 0)
	cell.custom_minimum_size = Vector2(54, 0)
	cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(cell)
	var name_label := _text(cell, "", 18, BONE)
	name_label.name = "Title"
	name_label.add_theme_font_override("font", Ledger.FONT_DISPLAY)
	var style_label := _text(cell, "", 13, DISPOSITION_INK)
	style_label.name = "Disposition"

	var bar := ProgressBar.new()
	bar.name = "Health"
	bar.custom_minimum_size = Vector2(28, 8)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.value = 1.0
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("background", _meter_trough())
	bar.add_theme_stylebox_override("fill", _meter_fill(HEALTH_FILL))
	root.add_child(bar)

	var state := _text(root, "", 14, BONE_DIM)
	state.name = "State"
	state.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	state.custom_minimum_size = Vector2(38, 0)
	return {"root": root, "badge": badge, "name": name_label, "style": style_label,
		"bar": bar, "state": state, "health_state": -1, "percent": -1}


func _apply_row_identity(row: Dictionary, merc_id: int) -> void:
	var record: Dictionary = row.record
	var name_label: Label = row.name
	name_label.text = str(record.get("name", "?"))
	var active := merc_id == _merc_id
	var badge: TextureRect = row.badge
	if row.get("active") != active:
		row.active = active
		name_label.add_theme_color_override("font_color", BRASS if active else BONE)
		badge.modulate = Color.WHITE if active else Color(0.86, 0.84, 0.80, 0.86)
	var style := Contracts.disposition_id(record.get("disposition", ""))
	if row.get("disposition") != style:
		row.disposition = style
		(row.style as Label).text = Contracts.disposition_label(style)
		badge.texture = Ledger.icon_small(str(DISPOSITION_BADGE.get(style, "blade")))


func _update_row_vitals(row: Dictionary) -> void:
	var record: Dictionary = row.record
	var state := int(record.get("state", Contracts.HealthState.DEAD))
	var max_hp := maxf(1.0, float(record.get("max_health", 1.0)))
	var health := clampf(float(record.get("health", 0.0)), 0.0, max_hp)
	var state_label: Label = row.state
	if state != row.health_state:
		row.health_state = state
		row.percent = -1
		match state:
			Contracts.HealthState.DOWNED:
				state_label.text = "DOWNED"
				state_label.add_theme_color_override("font_color", DOWNED_INK)
			Contracts.HealthState.DEAD:
				state_label.text = "DEAD"
				state_label.add_theme_color_override("font_color", DEAD_INK)
			_:
				state_label.add_theme_color_override("font_color", BONE_DIM)
	var bar: ProgressBar = row.bar
	if state == Contracts.HealthState.ALIVE:
		var percent := roundi(health / max_hp * 100.0)
		if percent != row.percent:
			row.percent = percent
			state_label.text = "%d%%" % percent
	if bar.max_value != max_hp:
		bar.max_value = max_hp
	if bar.value != health:
		bar.value = health


# --- the bust --------------------------------------------------------------

## A run can swap hands or fit an island piece without changing the wardrobe.
## A dress emits several setter signals before the run commits its active hand;
## sample the finished kit once, never paint the intermediate poses.
func _queue_run_portrait() -> void:
	if not _portrait_pending and is_instance_valid(_body) and is_instance_valid(_body.get("roguelite")):
		_portrait_pending = true
		_finish_run_portrait.call_deferred()

func _finish_run_portrait() -> void:
	_portrait_pending = false
	_refresh_portrait()


## Dress the bust, or put it away when the soul has no body to show.
##
## The portrait is a second `Archer` in its own SubViewport, so it is built for
## the body currently inside the soul and re-dressed only when that body or its
## kit changes, not when a campaign notification just moved the purse.
func _refresh_portrait() -> void:
	if _portrait == null:
		return
	var dress: bool = _body != null and is_instance_valid(_body) and _merc_id > 0 \
		and _warband != null and _warband.roster.has(_merc_id) \
		and DisplayServer.get_name() != "headless"
	if not dress:
		_portrait.visible = false
		_portrait_merc = -1
		_portrait_state = -2
		if _portrait_eye != null:
			_portrait_eye.visible = true
		return
	_portrait.visible = true
	if _portrait_eye != null:
		_portrait_eye.visible = false
	var gear: Dictionary = _warband.roster.equipped_of(_merc_id)
	var run = _body.get("roguelite")
	if is_instance_valid(run) and is_instance_valid(_portrait_source):
		gear["main"] = run.melee_id if run._active_slot == "melee" else run.ranged_id
		gear["off"] = _portrait_source.trinkets.get("off", "")
		for slot in run.armor:
			gear[slot] = run.armor[slot].get("item_id", "")
	if _portrait_merc == _merc_id and _portrait_gear == gear:
		return
	_portrait_merc = _merc_id
	_portrait_gear = gear
	var armor := {}
	for slot in ArmorData.SLOTS:
		armor[slot] = ArmorData.set_of_item(str(gear.get(slot, "")))
	# The held focus shares its off-hand id with the standing stage.
	var worn := {"off": str(gear.get("off", ""))}
	var loadout := State.build_loadout(str(gear.get("main", "")), str(gear.get("off", "")),
		armor, worn)
	_portrait.present(Looks.profile_for(_merc_id), loadout)
	_portrait.flash()


## The bust goes grey with the body it shows: a downed man is not a portrait of
## an able one. Cheap enough for the frame because it only writes on a change.
##
## The lit tint is over white: the preview's own lights are set for a stage, and a
## face at 96 px on an iron plate needs a little more of it to read.
func _tint_portrait(state: int) -> void:
	if _portrait == null or state == _portrait_state:
		return
	_portrait_state = state
	_portrait.modulate = Color(1.16, 1.13, 1.08) if state == Contracts.HealthState.ALIVE \
		else Color(0.58, 0.56, 0.54)


func _chip_style(key: String) -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = load(Ledger.DIR + "chip_%s.png" % key)
	box.texture_margin_left = 12
	box.texture_margin_right = 12
	box.texture_margin_top = 8
	box.texture_margin_bottom = 8
	box.content_margin_left = 10
	box.content_margin_right = 10
	box.content_margin_top = 3
	box.content_margin_bottom = 3
	return box


# --- the band's fights ------------------------------------------------------

## The band's own fights, as `SquadDrive.engaged_allies()` reports them.
##
## An AI ally that broke off used to be something the player found out by turning
## round: the squad's only cue was `voice_aggro()`, and that row rolls its line at
## one engagement in a hundred, so most break-offs were silent and the rest were a
## voice heard once at the body. Now the break-off is said in the banner once, and
## the state of it stands under the roster while the fight lasts -
## `IN THE FIGHT  ·  Sorn, Dorn  ·  34 m back-left` - so a squad left behind is a
## fact on the screen, not a thing to walk into.
##
## Called every frame by the world. Only the *set* of engaged allies is compared,
## so the standing line follows a walking distance without re-announcing it, and a
## merc's own quiet window keeps a body pacing in and out of `engage_radius` from
## spamming the banner.
func set_aggro(entries: Array) -> void:
	if _aggro_label == null:
		return
	# The world may report the same standing fight for many simulation steps.
	# The text (including its rounded distance) and the banner are unchanged.
	if entries == _aggro_report:
		return
	_aggro_report = entries.duplicate(true)
	var engaged: Array[int] = []
	var named: Dictionary = {}
	for entry in entries:
		if not (entry is Dictionary):
			continue
		var merc_id := int((entry as Dictionary).get("merc_id", 0))
		if merc_id <= 0 or engaged.has(merc_id):
			continue
		engaged.append(merc_id)
		named[merc_id] = str((entry as Dictionary).get("name", "a body"))
	var entered: Array[int] = []
	for merc_id in engaged:
		if _aggro_ids.has(merc_id):
			continue
		# Still inside its quiet window: this body was just announced, and a
		# fight that flickers at the edge of reach is one break-off, not five.
		if float(_aggro_mute.get(merc_id, 0.0)) > 0.0:
			continue
		entered.append(merc_id)
	var left: Array[int] = []
	for merc_id in _aggro_ids:
		if not engaged.has(merc_id):
			left.append(merc_id)
	var was_named := _aggro_names
	_aggro_ids = engaged
	_aggro_names = named
	_aggro_label.text = _aggro_text(entries, engaged, named)
	_aggro_label.visible = not _aggro_label.text.is_empty()
	if not entered.is_empty():
		for merc_id in entered:
			_aggro_mute[merc_id] = AGGRO_REPEAT_SECONDS
		var nearest := _nearest_engaged(entries, entered)
		var back := _bearing_suffix(nearest)
		if entered.size() == 1:
			var who := str(named.get(entered[0], "A squadmate"))
			var what := str(nearest.get("threat", ""))
			set_status("%s breaks off%s." % [who, back] if what.is_empty() else
				"%s breaks off: %s%s." % [who, what, back], AGGRO_BANNER_SECONDS)
		else:
			var what := str(nearest.get("threat", ""))
			var line := "%d of the warband break off" % entered.size()
			if not what.is_empty():
				line += ": " + what
			set_status(line + back + ".", AGGRO_BANNER_SECONDS)
		return
	if not left.is_empty():
		# The other half of the notifier: a fight that ended has to end on the
		# screen too, or the last thing the player read is a band under attack.
		if left.size() == 1:
			set_status("%s is back with the band." % str(was_named.get(left[0], "A squadmate")),
				AGGRO_BANNER_SECONDS)
		else:
			set_status("%d are back with the band." % left.size(), AGGRO_BANNER_SECONDS)


## The standing line, for the world and for a test that must not read a private
## label.
func aggro_line() -> String:
	return str(_aggro_label.text) if _aggro_label != null else ""


## `IN THE FIGHT  ·  who  ·  what  ·  how far and which way`. The threat is named
## only when one ally is in it: a scrum of three is three fights, and the line is
## about where the band is, not what it found.
func _aggro_text(entries: Array, engaged: Array[int], named: Dictionary) -> String:
	if engaged.is_empty():
		return ""
	var nearest := _nearest_engaged(entries, engaged)
	var back := _bearing_suffix(nearest)
	if engaged.size() == 1:
		var what := str(nearest.get("threat", ""))
		if what.is_empty():
			return "IN THE FIGHT  ·  %s%s" % [str(named.get(engaged[0], "a body")), back]
		return "IN THE FIGHT  ·  %s  ·  %s%s" % [str(named.get(engaged[0], "a body")), what, back]
	var shown: Array[String] = []
	for index in mini(engaged.size(), 2):
		shown.append(str(named.get(engaged[index], "a body")))
	var more := "" if engaged.size() <= 2 else " +%d" % (engaged.size() - 2)
	return "IN THE FIGHT  ·  %s%s%s" % [", ".join(shown), more, back]


## `  ·  34 m back-left`, or nothing when the report carried no distance. The
## separator is the HUD's own, so the line reads as one strip.
func _bearing_suffix(entry: Dictionary) -> String:
	if entry.is_empty():
		return ""
	return "  ·  %d m %s" % [int(entry.get("distance", 0)),
		str(entry.get("bearing", "away"))]


## The closest of `ids` in a report: the banner quotes the nearest fight, because
## that is the one a body would turn round for.
func _nearest_engaged(entries: Array, ids: Array) -> Dictionary:
	var best := {}
	for entry in entries:
		if not (entry is Dictionary):
			continue
		if not ids.has(int((entry as Dictionary).get("merc_id", 0))):
			continue
		if best.is_empty() \
				or int((entry as Dictionary).get("distance", 0)) < int(best.get("distance", 0)):
			best = entry
	return best

## The purse on the band's header rail. Arrows are unlimited, so gold is the only
## wallet on the strip; the run's gold and keys have their own line.
func _refresh_purse() -> void:
	if _purse_label == null:
		return
	if _warband == null:
		_purse_label.text = ""
		return
	_purse_label.text = "%d gold" % _warband.gold()

func _roster_id_for(body) -> int:
	if _warband == null or body == null:
		return -1
	for body_id in _warband.souls.body_ids():
		if _warband.souls.body_node(body_id) == body:
			return int(body_id)
	return -1


## Ranged hands get open sights; melee keeps just the aim bead so a blade's
## target and a lootable corpse are still addressable. In both cases the
## centre is exactly the projection used by the possession camera.
class Reticle extends Control:
	const INK := Color("181614c8")
	const IVORY := Color("f3ebd7")
	var _sights := false

	func set_sights(ranged: bool) -> void:
		if ranged != _sights:
			_sights = ranged
			queue_redraw()

	func _draw() -> void:
		var centre := size * 0.5
		if _sights:
			for axis: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
				draw_line(centre + axis * 5, centre + axis * 12, INK, 3.0, true)
				draw_line(centre + axis * 5, centre + axis * 12, IVORY, 1.2, true)
		draw_circle(centre, 2.8, INK, true, -1.0, true)
		draw_circle(centre, 1.5, IVORY, true, -1.0, true)
