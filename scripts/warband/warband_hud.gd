class_name WarbandHud
extends CanvasLayer
## Local champion's combat vitals, carried passives and contextual notices.

const Ledger = preload("res://scripts/ui/ledger_theme.gd")
const Contracts = preload("res://scripts/warband/warband_contracts.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const AbilitySlotScript = preload("res://scripts/ability_slot.gd")
const Skills = preload("res://scripts/skills/skill_rules.gd")
const SkillIcons = preload("res://scripts/skills/skill_icons.gd")
const PassiveCard = preload("res://scripts/warband/skill_card.gd")
const CharacterPreview = preload("res://scripts/character_preview.gd")
const Looks = preload("res://scripts/warband/warband_looks.gd")
const State = preload("res://scripts/player_state.gd")
const ArmorData = preload("res://scripts/armor_data.gd")
const Perf = preload("res://scripts/perf_probe.gd")
const PointerGate = preload("res://scripts/pointer_gate.gd")
const GearCompare = preload("res://scripts/ui/gear_compare.gd")

const LAYER := 6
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
const ALIVE_INK := Color("7fd7c4")
const DOWNED_INK := Color("e08a3c")
const DEAD_INK := Color("8a827a")
const HEALTH_FILL := Color("ae4640")
const STAMINA_FILL := Color("459082")
const METER_BACK := Color("14181a")
const METER_EDGE := Color("46443f")
const SOUL_WIDTH := 330.0
const MAX_EMBLEMS := 8
const DEFENSE_SECONDS := 0.75
const BLOCK_INK := Color("a9f6e5")
const PARRY_INK := Color("ffda84")
## Nothing in the warband is clicked while the pointer is captured, so the
## reticle is the only thing that says where the soul is aiming. It is drawn by
## `Reticle` below, which carries its own measurements.

var _warband = null
var _body = null
var _player_id := -1
var _player_name := ""
## Who the soul is watching while it has no body of its own (see `set_watching`).
var _watching_name := ""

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
var _portrait_player := -1
var _portrait_gear: Dictionary = {}
var _portrait_source = null
var _portrait_pending := false
## The health state the bust was last tinted for (`_tint_portrait`).
var _portrait_state := -2
var _identity: GridContainer
var _emblems: GridContainer
var _skill_panel: VBoxContainer
var _skill_slots: Array[SkillIndicator] = []
var _passive_skill := ""
var _passive_skill_f := ""
var _detail: Label
var _overflow: Label
var _starter := ""
var _shield_equipped := false
var _levels := {}
var _stats: Variant
var _painted_state := -2
var _chip_styles := {}
var _health_readout := Vector2(-1, -1)
var _stamina_readout := Vector2(-1, -1)
var _last_physics_frame := -1
var _purse_label: Label
var _prompt_label: Label
var _ground_compare: GearCompare.ComparePopup
var _status_label: Label
var _status_seconds := 0.0
var _defense_label: Label
var _defense_left := 0.0
## A pad can inspect the world hand without an OS mouse capture.
var draft_aiming := false
var _reticle: Reticle
var _coop_world: Node = null
var _party_panel: PanelContainer
var _party_list: VBoxContainer
var _party_rows: Dictionary = {}
var _link_warn: Label
var _vote_panel: PanelContainer
var _vote_label: Label
var _downed_arrows: DownedArrows
var _party_clock := 0.0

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


func configure_coop(world_ref: Node) -> void:
	_coop_world = world_ref


func set_gate_vote(state: Dictionary) -> void:
	if _vote_panel == null or _vote_label == null:
		return
	if state.is_empty() or not bool(state.get("active", false)):
		_vote_panel.visible = false
		return
	var dest := str(state.get("label", "NEXT FLOOR")).to_upper()
	var left := ceili(maxf(0.0, float(state.get("left", 0.0))))
	var ready_n := int(state.get("ready_count", 0))
	var total_n := int(state.get("total", 1))
	var line := "%s IN %ds  ·  READY %d/%d  ·  R READY  /  X CANCEL" % [dest, left, ready_n, total_n]
	_vote_label.text = line
	_vote_panel.visible = true


## The purse moved or a piece of kit did: the rail and the bust both read the
## warband, and the bust re-dresses only if what it shows actually changed.
func _on_warband_changed() -> void:
	_refresh_purse()
	_refresh_portrait()

func set_body(body, player_name: String = "", player_id: int = -1) -> void:
	if _body != body:
		if is_instance_valid(_body): _body.defense_confirmed.disconnect(_show_defense)
		if is_instance_valid(body): body.defense_confirmed.connect(_show_defense)
		_defense_left = 0.0
		if _defense_label != null: _defense_label.hide()
	_body = body
	var source = body.get("rig") if is_instance_valid(body) and DisplayServer.get_name() != "headless" else null
	if source != _portrait_source:
		if is_instance_valid(_portrait_source):
			_portrait_source.loadout_changed.disconnect(_queue_run_portrait)
		_portrait_source = source if is_instance_valid(source) and source.has_signal("loadout_changed") else null
		if _portrait_source != null:
			_portrait_source.loadout_changed.connect(_queue_run_portrait)
	_player_id = player_id
	_player_name = player_name
	if _player_id >= 0 and player_name.is_empty() and _warband != null:
		_player_name = _warband.roster.name_of(_player_id)
	# Paint now: a tutorial card pauses the tree before `_process` ever runs, and
	# a body panel that reads "No body" behind it is a lie.
	_refresh_body(true)
	_refresh_portrait()

func set_watching(player_name: String, holder: String = "") -> void:
	_watching_name = player_name if holder.is_empty() else "%s (%s)" % [player_name, holder]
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


## Highlighted ground drop or Town Armory exhibit comparison against worn gear.
func set_ground_compare(cmp: Dictionary) -> void:
	if _ground_compare == null:
		return
	if cmp.is_empty():
		_ground_compare.clear()
	else:
		_ground_compare.show_ground(cmp)


func ground_compare_text() -> String:
	return _ground_compare.summary_text() if _ground_compare != null else ""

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

## The latest defense replaces the previous one without covering the prompt
## or overwriting the guard-break banner on a last-stamina block.
func _show_defense(parried: bool) -> void:
	_defense_left = DEFENSE_SECONDS
	_defense_label.text = "Parry!" if parried else "Blocked!"
	_defense_label.add_theme_color_override("font_color", PARRY_INK if parried else BLOCK_INK)
	_defense_label.show()
	_update_defense(0.0)

func _update_defense(delta: float) -> void:
	_defense_left = maxf(0.0, _defense_left - delta)
	if _defense_left == 0.0 or not is_instance_valid(_body) or not _body.alive or _body.downed:
		_defense_left = 0.0
		_defense_label.hide()
		return
	_defense_label.scale = Vector2.ONE * (1.0 + 0.16 * smoothstep(DEFENSE_SECONDS - 0.12, DEFENSE_SECONDS, _defense_left))
	_defense_label.modulate.a = smoothstep(0.0, 0.30, _defense_left)

func _process(delta: float) -> void:
	Perf.begin("hud")
	# One optical centre for the possessed eye, the live draft and capture tools.
	if _reticle != null:
		_reticle.visible = (draft_aiming or PointerGate.aiming()) and is_instance_valid(_body)
		_reticle.advance_hit(delta)
	if _defense_left > 0.0:
		_update_defense(delta)
	if _status_seconds > 0.0:
		_status_seconds -= delta
		if _status_seconds < 0.38:
			_status_label.modulate.a = smoothstep(0.0, 0.38, _status_seconds)
		if _status_seconds <= 0.0:
			_status_label.visible = false
	var frame := Engine.get_physics_frames()
	if frame != _last_physics_frame:
		_last_physics_frame = frame
		_refresh_body()
	_party_clock += delta
	if _party_clock >= 0.12:
		_party_clock = 0.0
		_refresh_coop_hud()
	if _downed_arrows != null and _downed_arrows.visible:
		_downed_arrows.queue_redraw()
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

	_defense_label = _notice(root_control, "DefenseNotice", 30, BLOCK_INK)
	_defense_label.add_theme_font_override("font", Ledger.FONT_DISPLAY)
	_defense_label.set_anchors_preset(Control.PRESET_CENTER)
	_defense_label.offset_left = -90
	_defense_label.offset_right = 90
	_defense_label.offset_top = -80
	_defense_label.offset_bottom = -32
	_defense_label.pivot_offset = Vector2(90, 24)

	_build_soul_plate(root_control)
	_build_skill(root_control)
	_purse_label = _notice(root_control, "Purse", 18, BRASS)
	_purse_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_purse_label.offset_left = -200
	_purse_label.offset_right = -MARGIN
	_purse_label.offset_top = MARGIN
	_purse_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_purse_label.show()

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
	_ground_compare = GearCompare.ComparePopup.new()
	_ground_compare.name = "GroundGearCompare"
	_ground_compare.anchor_left = 1.0
	_ground_compare.anchor_right = 1.0
	_ground_compare.anchor_top = 0.0
	_ground_compare.anchor_bottom = 0.0
	_ground_compare.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_ground_compare.grow_vertical = Control.GROW_DIRECTION_END
	_ground_compare.offset_left = -324.0
	_ground_compare.offset_right = -MARGIN
	_ground_compare.offset_top = 56.0
	_ground_compare.offset_bottom = 56.0
	root_control.add_child(_ground_compare)
	_build_coop_widgets(root_control)


func _build_coop_widgets(parent: Control) -> void:
	_downed_arrows = DownedArrows.new()
	_downed_arrows.name = "DownedArrows"
	_downed_arrows.set_anchors_preset(Control.PRESET_FULL_RECT)
	_downed_arrows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_downed_arrows.visible = false
	parent.add_child(_downed_arrows)

	_party_panel = PanelContainer.new()
	_party_panel.name = "PartyRoster"
	_party_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_party_panel.offset_left = MARGIN
	_party_panel.offset_top = MARGIN
	_party_panel.custom_minimum_size = Vector2(218, 0)
	_party_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pstyle := _plate_style()
	pstyle.content_margin_left = 8
	pstyle.content_margin_right = 8
	pstyle.content_margin_top = 6
	pstyle.content_margin_bottom = 6
	_party_panel.add_theme_stylebox_override("panel", pstyle)
	_party_panel.visible = false
	parent.add_child(_party_panel)
	_party_list = VBoxContainer.new()
	_party_list.add_theme_constant_override("separation", 5)
	_party_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_party_panel.add_child(_party_list)

	_link_warn = _notice(parent, "LinkWarning", 15, DOWNED_INK)
	_link_warn.anchor_left = 0.28
	_link_warn.anchor_right = 0.72
	_link_warn.offset_top = MARGIN + 32

	_vote_panel = PanelContainer.new()
	_vote_panel.name = "GateVote"
	_vote_panel.anchor_left = 0.24
	_vote_panel.anchor_right = 0.76
	_vote_panel.anchor_top = 0.0
	_vote_panel.anchor_bottom = 0.0
	_vote_panel.offset_top = MARGIN + 56
	_vote_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vstyle := StyleBoxFlat.new()
	vstyle.bg_color = Color(0.06, 0.08, 0.09, 0.90)
	vstyle.border_color = BRASS
	vstyle.set_border_width_all(1)
	vstyle.set_corner_radius_all(3)
	vstyle.content_margin_left = 12
	vstyle.content_margin_right = 12
	vstyle.content_margin_top = 5
	vstyle.content_margin_bottom = 5
	_vote_panel.add_theme_stylebox_override("panel", vstyle)
	_vote_panel.visible = false
	parent.add_child(_vote_panel)
	_vote_label = _text(_vote_panel, "", 15, BRASS)
	_vote_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _refresh_coop_hud() -> void:
	if not is_instance_valid(_coop_world) or _party_panel == null:
		return
	var flow = _coop_world.get("flow")
	var session = flow.get("session") if flow != null else null
	if _link_warn != null:
		if session != null and str(session.role()) == "client":
			var stats: Dictionary = session.link_stats()
			if bool(stats.get("stalled", false)):
				_link_warn.text = "CONNECTION STALLED — WAITING FOR HOST (%.0fs)" % float(stats.get("silent_s", 0.0))
				_link_warn.visible = true
			elif float(stats.get("loss_pct", 0.0)) >= 5.0:
				_link_warn.text = "HIGH PACKET LOSS (%.0f%%)" % float(stats.get("loss_pct", 0.0))
				_link_warn.visible = true
			else:
				_link_warn.visible = false
		else:
			_link_warn.visible = false

	var world_bodies: Variant = _coop_world.get("bodies")
	if not world_bodies is Array:
		_party_panel.visible = false
		if _downed_arrows != null: _downed_arrows.visible = false
		return
	var allies: Array = []
	var downed_allies: Array = []
	for b in world_bodies:
		if not is_instance_valid(b) or b == _body:
			continue
		allies.append(b)
		if bool(b.get("alive")) and bool(b.get("downed")):
			downed_allies.append(b)
	_party_panel.visible = not allies.is_empty()
	if _party_panel.visible:
		var seen: Dictionary = {}
		for ally in allies:
			var aid := (ally as Node).get_instance_id()
			seen[aid] = true
			var row: Dictionary = _party_rows.get(aid, {})
			if row.is_empty():
				row = _make_party_row()
				_party_rows[aid] = row
			_update_party_row(row, ally)
		for aid in _party_rows.keys():
			if not seen.has(aid):
				var old: Dictionary = _party_rows[aid]
				if is_instance_valid(old.root):
					(old.root as Node).queue_free()
				_party_rows.erase(aid)
	if _downed_arrows != null:
		var cam: Camera3D = _coop_world.get("camera") as Camera3D
		_downed_arrows.targets = downed_allies
		_downed_arrows.camera = cam
		_downed_arrows.visible = not downed_allies.is_empty() and is_instance_valid(cam)


func _make_party_row() -> Dictionary:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_party_list.add_child(box)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(top)
	var name_lbl := _text(top, "", 14, BONE)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.clip_text = true
	var state_lbl := _text(top, "", 12, ALIVE_INK)
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(198, 7)
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.value = 1.0
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("background", _meter_trough())
	bar.add_theme_stylebox_override("fill", _meter_fill(HEALTH_FILL))
	box.add_child(bar)
	return {"root": box, "name": name_lbl, "state": state_lbl, "bar": bar}


func _update_party_row(row: Dictionary, ally) -> void:
	var name_lbl: Label = row.name
	var state_lbl: Label = row.state
	var bar: ProgressBar = row.bar
	var who := str(ally.get("display_name"))
	if who.is_empty():
		who = "Ally"
	name_lbl.text = who
	var is_alive := bool(ally.get("alive"))
	var is_downed := is_alive and bool(ally.get("downed"))
	var is_loading := bool(ally.get("floor_pending"))
	var hp := maxf(0.0, float(ally.get("health")))
	var max_hp := maxf(1.0, float(ally.get("max_health")))
	if not is_alive:
		state_lbl.text = "DEAD"
		state_lbl.add_theme_color_override("font_color", DEAD_INK)
		bar.value = 0.0
	elif is_loading:
		state_lbl.text = "LOADING"
		state_lbl.add_theme_color_override("font_color", BRASS)
		bar.value = clampf(hp / max_hp, 0.0, 1.0)
	elif is_downed:
		var elapsed := float(ally.get("downed_seconds"))
		var rem := maxf(0.0, Contracts.DOWNED_BLEED_SECONDS - elapsed)
		state_lbl.text = "DOWN %.0fs" % rem if rem > 0.5 else "DOWNED"
		state_lbl.add_theme_color_override("font_color", DOWNED_INK)
		bar.value = clampf(rem / maxf(Contracts.DOWNED_BLEED_SECONDS, 1.0), 0.0, 1.0)
	else:
		state_lbl.text = "%d/%d" % [ceili(hp), ceili(max_hp)]
		state_lbl.add_theme_color_override("font_color", ALIVE_INK)
		bar.value = clampf(hp / max_hp, 0.0, 1.0)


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

## Bottom left keeps the live health and stamina meters beside the champion's portrait.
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

	_emblems = GridContainer.new()
	_emblems.name = "Passives"
	_emblems.columns = 4
	_emblems.size_flags_horizontal = Control.SIZE_EXPAND | Control.SIZE_SHRINK_BEGIN
	_emblems.add_theme_constant_override("h_separation", 3)
	_emblems.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_emblems)
	_overflow = _text(column, "", 14, BONE_DIM)
	_overflow.hide()
	_detail = _text(column, "", 16, BONE)
	_detail.custom_minimum_size.x = SOUL_WIDTH
	_detail.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.add_theme_color_override("font_outline_color", Color.BLACK)
	_detail.add_theme_constant_override("outline_size", 4)
	_detail.hide()


## Stack both plates within the 168px strip to the right of the session badge.
func _build_skill(parent: Control) -> void:
	_skill_panel = VBoxContainer.new()
	_skill_panel.name = "EquippedSkills"
	_skill_panel.add_theme_constant_override("separation", 5)
	_skill_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_skill_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_skill_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_skill_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_skill_panel.offset_left = -MARGIN - 148
	_skill_panel.offset_right = -MARGIN
	_skill_panel.offset_top = -MARGIN
	_skill_panel.offset_bottom = -MARGIN
	parent.add_child(_skill_panel)
	_build_indicator("F", false)
	_build_indicator("G", true)


func _build_indicator(binding: String, secondary: bool) -> void:
	var slot := SkillIndicator.new()
	slot.name = "Skill" + binding
	slot.secondary = secondary
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel := _plate_style()
	panel.content_margin_left = 7
	panel.content_margin_right = 7
	slot.add_theme_stylebox_override("panel", panel)
	_skill_panel.add_child(slot)
	_skill_slots.append(slot)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 2)
	slot.add_child(column)
	slot.title = _text(column, "", 18, BONE)
	slot.title.add_theme_font_override("font", Ledger.FONT_DISPLAY)
	slot.title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	slot.title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	column.add_child(row)
	slot.art = TextureRect.new()
	slot.art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	slot.art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	slot.art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	slot.art.custom_minimum_size = Vector2(56, 56)
	slot.art.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slot.art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(slot.art)
	slot.sweep = SkillSweep.new()
	slot.sweep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.art.add_child(slot.sweep)
	slot.sweep.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# The gold sash measures the live effect, separately from the recharge dial.
	slot.active = _text(slot.art, "", 14, METER_BACK)
	slot.active.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	slot.active.add_theme_stylebox_override("normal", _meter_fill(PARRY_INK))
	slot.active.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	slot.active.grow_vertical = Control.GROW_DIRECTION_BEGIN
	slot.active.hide()
	var caption := VBoxContainer.new()
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(caption)
	var keys := HBoxContainer.new()
	keys.alignment = BoxContainer.ALIGNMENT_CENTER
	keys.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.add_child(keys)
	var key := _text(keys, binding, 16, METER_BACK)
	key.name = "Key"
	key.custom_minimum_size.x = 22
	key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	key.add_theme_stylebox_override("normal", _meter_fill(BRASS))
	slot.level = _text(keys, "", 15, BRASS)
	slot.timer = _text(caption, "", 17, BONE)
	slot.timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _refresh_skill() -> void:
	_skill_panel.visible = _painted_state == Contracts.HealthState.ALIVE and _body.rig.weapon != "none"
	if not _skill_panel.visible: return
	var rank := Skills.level(_body)
	var run = _body.roguelite
	for slot in _skill_slots:
		slot.refresh(_body, rank, not is_instance_valid(run) or run.has_throw(slot.secondary))


class SkillIndicator extends PanelContainer:
	var secondary: bool
	var title: Label
	var art: TextureRect
	var sweep: SkillSweep
	var level: Label
	var timer: Label
	var active: Label
	var _id := ""
	var _rank := 0
	var _tenths := -1
	var _charged := true
	var _active_tenths := 0

	func refresh(body, rank: int, charged: bool) -> void:
		var id: String = body.skill_for(secondary)
		if id.is_empty():
			visible = false
			_id = ""
			return
		visible = true
		if id != _id:
			_id = id
			art.texture = SkillIcons.icon(id)
			title.text = Skills.title(id)
			title.add_theme_color_override("font_color", Skills.color(id))
		if rank != _rank:
			_rank = rank
			level.text = "Lv %d" % rank
		# Read the replicated clocks, not tweens: refunds, pauses and late joins
		# can change either slot independently, even with the same skill in both.
		var left: float = body.combat.skill_cooldown(secondary)
		sweep.remaining = minf(1.0, left / body.combat.skill_interval(secondary)) if left > 0.0 else 0.0
		var tenths := maxi(1, ceili((left - 0.000001) * 10.0)) if left > 0.0 else 0
		if tenths != _tenths or charged != _charged:
			_tenths = tenths
			_charged = charged
			timer.text = "%.1fs" % (tenths * 0.1) if tenths > 0 else ("READY" if charged else "Refilling")
			timer.add_theme_color_override("font_color", ALIVE_INK if tenths == 0 and charged else BONE)
		var duration: float = body.active_skill_time(id)
		var effect := -1 if duration < 0.0 else ceili(duration * 10.0)
		if effect != _active_tenths:
			_active_tenths = effect
			active.visible = effect != 0
			active.text = "HIDDEN" if effect < 0 else "On %.1fs" % (effect * 0.1)


## A translucent shutter clears clockwise from twelve. Its leading glint and
## thin ring carry progress independently of the tenths readout.
class SkillSweep extends Control:
	var remaining := 0.0:
		set(value):
			if remaining == value: return
			remaining = value
			queue_redraw()

	func _draw() -> void:
		if remaining <= 0.0: return
		var center := size * 0.5
		var radius := center.x - 3.0
		var end := TAU * 0.75
		var angle := end - TAU * remaining
		draw_arc(center, radius * 0.5, angle, end, 48, Color("070914ac"), radius, true)
		draw_arc(center, radius, angle, end, 48, Color("f1bc6f"), 2.0, true)
		draw_circle(center + Vector2.from_angle(angle) * radius, 2.3, Color("fff7ce"), true, -1, true)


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

func passive_tiles() -> Array:
	return _emblems.get_children()

func refresh_inventory() -> void:
	if is_instance_valid(_body) and _emblems != null:
		_refresh_skill()
		_refresh_passives()

func _refresh_body(force: bool = false) -> void:
	if _name_label == null:
		return
	if not is_instance_valid(_body):
		var last := -1
		if _watching_name.is_empty() and _warband != null and _player_id >= 0:
			last = int(_warband.roster.state_of(_player_id))
		if not force and _health_readout.x < 0 and last == _painted_state:
			return
		if not _watching_name.is_empty():
			_name_label.text = "WATCHING  %s" % _watching_name
			_state_label.text = "Spectating"
			_paint_state(-1)
		else:
			_name_label.text = _player_name if not _player_name.is_empty() else "No body"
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
		_skill_panel.hide()
		_clear_passives()
		_tint_portrait(-1)
		return
	var health: float = float(_body.get("health"))
	var max_health: float = maxf(1.0, float(_body.get("max_health")))
	var downed: bool = bool(_body.get("downed"))
	var state := Contracts.HealthState.DOWNED if downed else (
		Contracts.HealthState.ALIVE if bool(_body.get("alive")) else Contracts.HealthState.DEAD)
	var title := _player_name if not _player_name.is_empty() else str(_body.get("display_name"))
	if _name_label.text != title:
		_name_label.text = title
	if force or state != _painted_state or _health_readout.x < 0:
		_state_label.text = Contracts.state_name(state).to_upper()
		_paint_state(state)
	_health_readout = _update_meter(_health_bar, _health_label, _health_readout,
		Vector2(health, max_health))
	_stamina_readout = _update_meter(_stamina_bar, _stamina_label, _stamina_readout,
		Vector2(float(_body.stamina), maxf(1.0, float(_body.max_stamina))))
	_refresh_skill()
	_refresh_passives(force)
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

func _clear_passives() -> void:
	for child in _emblems.get_children():
		_emblems.remove_child(child)
		child.queue_free()
	_detail.hide()
	_overflow.hide()

func _refresh_passives(force: bool = false) -> void:
	var rig = _body.rig
	if not is_instance_valid(rig): return
	_reticle.set_sights(_painted_state == Contracts.HealthState.ALIVE and (
		rig.weapon == "bow" or rig.staff_active or rig.phase in ["T_DRAW", "T_HOLD"]))
	var starter := AbilityRules.primary_starter(rig)
	var shield_equipped := bool(rig.shield_equipped)
	var run = _body.get("roguelite")
	var levels: Dictionary = run.ability_levels if is_instance_valid(run) else {}
	var stats: Variant = run.engine.stats() if is_instance_valid(run) else null
	# Skill upgrades quote both equipped names and their individual growth.
	if not force and starter == _starter and shield_equipped == _shield_equipped and levels == _levels \
			and is_same(stats, _stats) and _body.skill_id == _passive_skill and _body.skill_f_id == _passive_skill_f: return
	_passive_skill = _body.skill_id
	_passive_skill_f = _body.skill_f_id
	_shield_equipped = shield_equipped
	_starter = starter
	_levels = levels.duplicate()
	_stats = stats
	_clear_passives()
	var entries := PassiveCard.carried(_body).filter(func(entry): return entry.active)
	for i in mini(MAX_EMBLEMS, entries.size()):
		var tile = AbilitySlotScript.new()
		tile.configure(entries[i], 46.0)
		tile.mouse_entered.connect(_inspect.bind(tile))
		tile.focus_entered.connect(_inspect.bind(tile))
		tile.focus_exited.connect(_detail.hide)
		tile.mouse_exited.connect(_detail.hide)
		_emblems.add_child(tile)
	if entries.size() > MAX_EMBLEMS:
		_overflow.text = "+%d more" % (entries.size() - MAX_EMBLEMS)
		_overflow.show()

func _inspect(tile: Button) -> void:
	_detail.text = tile.tooltip_text
	_detail.show()
# --- the bust --------------------------------------------------------------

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
	var dress: bool = is_instance_valid(_body) and _player_id > 0 \
		and _warband != null and _warband.roster.has(_player_id) \
		and DisplayServer.get_name() != "headless"
	if not dress:
		_portrait.visible = false
		_portrait_player = -1
		_portrait_state = -2
		if _portrait_eye != null:
			_portrait_eye.visible = true
		return
	_portrait.visible = true
	if _portrait_eye != null:
		_portrait_eye.visible = false
	var gear: Dictionary = _warband.roster.equipped_of(_player_id)
	var run = _body.get("roguelite")
	if is_instance_valid(run) and is_instance_valid(_portrait_source):
		gear["main"] = run.weapon_id
		if not preload("res://scripts/equipment_rules.gd").off_allowed(State.ITEMS.get(run.weapon_id, {}), State.ITEMS.get(gear.get("off", ""), {})):
			gear["off"] = ""
		for slot in run.armor:
			gear[slot] = run.armor[slot].get("item_id", "")
	if _portrait_player == _player_id and _portrait_gear == gear:
		return
	_portrait_player = _player_id
	_portrait_gear = gear
	var armor := {}
	for slot in ArmorData.SLOTS:
		armor[slot] = ArmorData.set_of_item(str(gear.get(slot, "")))
	var loadout := State.build_loadout(str(gear.get("main", "")), str(gear.get("off", "")), armor)
	_portrait.present(Looks.profile_for(_player_id), loadout)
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


## The purse on the band's header rail. Arrows are unlimited, so gold is the only
## wallet on the strip; the run's gold and keys have their own line.
func _refresh_purse() -> void:
	if _purse_label == null:
		return
	if _warband == null:
		_purse_label.text = ""
		return
	_purse_label.text = "%d gold" % _warband.gold()



func show_hitmarker(headshot: bool = false, crit: bool = false, kill: bool = false) -> void:
	if _reticle != null:
		_reticle.pulse_hit(headshot, crit, kill)

func hitmarker_count() -> int:
	return _reticle.hit_count if _reticle != null else 0

func last_hitmarker_kind() -> String:
	return _reticle.last_kind if _reticle != null else ""

## Ranged hands get open sights; melee keeps just the aim bead so a blade's
## target and a lootable corpse are still addressable. In both cases the
## centre is exactly the projection used by the possession camera.
class Reticle extends Control:
	const INK := Color("181614c8")
	const IVORY := Color("f3ebd7")
	const GOLD := Color("ffcb69")
	const KILL := Color("ff7860")
	var _sights := false
	var _hit_left := 0.0
	var _hit_total := 0.18
	var _hit_color := IVORY
	var _hit_kill := false
	var hit_count := 0
	var last_kind := ""

	func set_sights(ranged: bool) -> void:
		if ranged != _sights:
			_sights = ranged
			queue_redraw()

	func pulse_hit(headshot: bool, crit: bool, kill: bool) -> void:
		hit_count += 1
		_hit_kill = kill
		_hit_total = 0.26 if kill else (0.22 if headshot or crit else 0.17)
		_hit_left = _hit_total
		if kill:
			_hit_color = KILL
			last_kind = "kill"
		elif headshot:
			_hit_color = GOLD
			last_kind = "headshot"
		elif crit:
			_hit_color = GOLD
			last_kind = "crit"
		else:
			_hit_color = IVORY
			last_kind = "hit"
		queue_redraw()

	func advance_hit(delta: float) -> void:
		if _hit_left <= 0.0:
			return
		_hit_left = maxf(0.0, _hit_left - delta)
		queue_redraw()

	func _draw() -> void:
		var centre := size * 0.5
		if _sights:
			for axis: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
				draw_line(centre + axis * 5, centre + axis * 12, INK, 3.0, true)
				draw_line(centre + axis * 5, centre + axis * 12, IVORY, 1.2, true)
		if _hit_left > 0.0:
			var t := _hit_left / maxf(_hit_total, 0.001)
			var alpha := smoothstep(0.0, 0.35, t)
			var punch := (1.0 - smoothstep(0.0, 0.25, 1.0 - t)) * (4.0 if _hit_kill else 2.2)
			var inner := 4.5 + punch
			var outer := (13.0 if _hit_kill else 10.5) + punch
			var ink := Color(INK.r, INK.g, INK.b, INK.a * alpha)
			var fill := Color(_hit_color.r, _hit_color.g, _hit_color.b, alpha)
			var width := 2.2 if _hit_kill else 1.6
			for diag: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
				var dir := diag.normalized()
				draw_line(centre + dir * inner, centre + dir * outer, ink, width + 2.0, true)
				draw_line(centre + dir * inner, centre + dir * outer, fill, width, true)
		draw_circle(centre, 2.8, INK, true, -1.0, true)
		draw_circle(centre, 1.5, IVORY, true, -1.0, true)


## Off-screen directional arrows and on-screen markers for downed teammates.
class DownedArrows extends Control:
	const AMBER := Color("f09a42")
	const DARK := Color("161210d8")
	var targets: Array = []
	var camera: Camera3D = null

	func _draw() -> void:
		if not is_instance_valid(camera) or targets.is_empty():
			return
		var view_size := size
		if view_size.x < 10.0 or view_size.y < 10.0:
			return
		var pad := 44.0
		var centre := view_size * 0.5
		var pulse := 0.78 + 0.22 * sin(Time.get_ticks_msec() * 0.008)
		var fill := Color(AMBER.r, AMBER.g, AMBER.b, pulse)
		var font := Ledger.FONT_BODY
		for ally in targets:
			if not is_instance_valid(ally) or not ally is Node3D:
				continue
			var pos: Vector3 = (ally as Node3D).global_position + Vector3.UP * 1.15
			var dist := camera.global_position.distance_to(pos)
			var behind := camera.is_position_behind(pos)
			var screen := camera.unproject_position(pos)
			var on_screen := not behind and screen.x >= pad and screen.x <= view_size.x - pad \
				and screen.y >= pad and screen.y <= view_size.y - pad
			var label := "%s DOWN %.0fm" % [str(ally.get("display_name")).left(10), dist]
			if on_screen:
				if dist < 5.5:
					continue
				var pts := PackedVector2Array([
					screen + Vector2(0, -10), screen + Vector2(8, 0),
					screen + Vector2(0, 10), screen + Vector2(-8, 0)])
				draw_colored_polygon(pts, fill)
				draw_string(font, screen + Vector2(-46, -14), label, HORIZONTAL_ALIGNMENT_CENTER, 92, 12, fill)
			else:
				var dir := (screen - centre)
				if behind:
					dir = -dir
				if dir.length_squared() < 0.001:
					dir = Vector2.DOWN
				dir = dir.normalized()
				var half_w := view_size.x * 0.5 - pad
				var half_h := view_size.y * 0.5 - pad
				var scale_x := half_w / maxf(absf(dir.x), 0.001)
				var scale_y := half_h / maxf(absf(dir.y), 0.001)
				var edge := centre + dir * minf(scale_x, scale_y)
				var perp := Vector2(-dir.y, dir.x)
				var tip := edge + dir * 13.0
				var base_l := edge - dir * 8.0 + perp * 9.0
				var base_r := edge - dir * 8.0 - perp * 9.0
				draw_colored_polygon(PackedVector2Array([tip, base_l, base_r]), fill)
				draw_polyline(PackedVector2Array([tip, base_l, base_r, tip]), DARK, 1.5, true)
				var txt_at := edge - dir * 24.0 + Vector2(-52, 4)
				draw_string(font, txt_at, label, HORIZONTAL_ALIGNMENT_CENTER, 104, 12, fill)
