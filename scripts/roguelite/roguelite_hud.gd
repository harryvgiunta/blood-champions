class_name RogueliteHud
extends CanvasLayer
## A field ledger for encounter, resources and carried upgrades. Shops use a
## board; a chest's private hand stands in the island itself.
##
## Combat counters read the live run, including changes that don't emit
## state_changed (spawns, revives and gold drain). Each part of the plate
## redraws only when its own inputs change.
##
## Only the shop and recruiter boards hold the pointer. The wipe receipt lives in the
## field ledger's corner; its one button dismisses the local copy, not the run.

const Ledger = preload("res://scripts/ui/ledger_theme.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const Stage = preload("res://scripts/roguelite/roguelite_stage.gd")
const Draft = preload("res://scripts/roguelite/world_draft.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const ChestLocator = preload("res://scripts/roguelite/chest_locator.gd")
const PointerGate = preload("res://scripts/pointer_gate.gd")

const LAYER := 7
## How many carried upgrades the plate lists before it says "and more".
const MOD_ROWS_SHOWN := 12
## Shop/recruit stock is a row of three cards, wrapping onto a second row.
const CARD_COLUMNS := 3
const CARD_GAP := 14
const PANEL_CARDS := 1160.0
const Card = preload("res://scripts/roguelite/reward_card.gd")
const INK := Color(0.94, 0.88, 0.72)
const MUTED := Color(0.70, 0.64, 0.52)
const BRASS := Color(0.85, 0.72, 0.42)

var world = null
var director = null
var _root: Control
var _locator: ChestLocator
var _top: PanelContainer
var _island_label: Label
var _wave_label: Label
var _party_label: Label
var _purse_label: Label
var _luck_label: Label
var _trial_label: Label
var _mods: RichTextLabel
var _downed_label: Label
var _recap: PanelContainer
var _recap_title: Label
var _recap_floor: Label
var _recap_record: Label
var _recap_kills: Label
var _recap_earned: Label
var _recap_bank_caption: Label
var _recap_bank: Label
var _recap_gold: Label
var _recap_guide: Label
var _recap_released_aim := false
var _overlay: Control
var _overlay_title: Label
var _overlay_body: VBoxContainer
var _overlay_hint: Label
var _overlay_serial := 0
var _shop_open := false
var _reading_compacts := false
var _draft: Draft
var _shop_buttons: Array[Button] = []
var _last_biome := ""
var _last_level := -1
var _last_island := -1
var _last_stop := ""
var _last_trial := ""
var _last_double := false
var _last_alive := -1
var _last_hostiles := -1
var _last_mob_slots := -1
var _last_kills := -1
var _last_gold := -1
var _last_keys := -1
var _last_stats: Variant = null
var _last_luck := 0
var _last_physics_frame := -1
@onready var _meta = get_node_or_null("/root/Roguelite")


func setup(world_node: Node3D, director_node) -> void:
	world = world_node
	director = director_node
	layer = LAYER
	_build()
	director.run_started.connect(_on_run_started)
	director.run_wiped.connect(_show_recap)


func _build() -> void:
	_root = Control.new()
	_root.name = "RoguelitePlate"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_locator = ChestLocator.new()
	_root.add_child(_locator)
	_locator.setup(director)

	# Let the ledger shrink as well as grow when a new soul has fewer perks.
	var corner := VBoxContainer.new()
	corner.position = Vector2(14, 14)
	corner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(corner)
	_top = PanelContainer.new()
	_top.name = "RunLedger"
	_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top.visible = false
	_top.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_top.custom_minimum_size.x = 352
	var iron := Ledger.iron_panel()
	iron.content_margin_left = 15
	iron.content_margin_right = 15
	iron.content_margin_top = 8
	iron.content_margin_bottom = 9
	_top.add_theme_stylebox_override("panel", iron)
	corner.add_child(_top)
	var ledger := VBoxContainer.new()
	ledger.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ledger.add_theme_constant_override("separation", 1)
	_top.add_child(ledger)
	var folio := _ledger_row(ledger)
	_wave_label = _ledger_label(folio, 15, BRASS)
	_wave_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_trial_label = _ledger_label(folio, 15, Ledger.BONE_DIM)
	_island_label = _ledger_label(ledger, 29, Ledger.BONE)
	_island_label.add_theme_font_override("font", Ledger.FONT_DISPLAY)
	var rule := ColorRect.new()
	rule.color = Color("786440")
	rule.custom_minimum_size.y = 1
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ledger.add_child(rule)
	var counts := _ledger_row(ledger)
	_party_label = _ledger_label(counts, 17, Ledger.BONE)
	_party_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_purse_label = _ledger_label(counts, 16, BRASS)
	_luck_label = _ledger_label(counts, 16, BRASS)
	_luck_label.hide()
	# Flow carried names as lines of type, not a second tower across the
	# battlefield. Only the modifier version repaints this document.
	_mods = RichTextLabel.new()
	_mods.name = "Upgrades"
	_mods.visible = false
	_mods.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mods.fit_content = true
	_mods.scroll_active = false
	_mods.add_theme_font_override("normal_font", Ledger.FONT_BODY)
	_mods.add_theme_font_size_override("normal_font_size", 16)
	ledger.add_child(_mods)

	_downed_label = Label.new()
	_downed_label.name = "Downed"
	_downed_label.text = "Downed  ·  Spectating until the living clear this floor"
	_downed_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_downed_label.offset_left = -300
	_downed_label.offset_right = 300
	_downed_label.offset_top = -196
	_downed_label.offset_bottom = -160
	_downed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_downed_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_downed_label.add_theme_font_override("font", Ledger.FONT_BODY)
	_downed_label.add_theme_color_override("font_color", Ledger.BONE)
	_downed_label.add_theme_color_override("font_outline_color", Color("271418"))
	_downed_label.add_theme_constant_override("outline_size", 4)
	_downed_label.add_theme_font_size_override("font_size", 22)
	_downed_label.visible = false
	_root.add_child(_downed_label)

	_overlay = Control.new()
	_overlay.name = "Overlay"
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.visible = false
	_root.add_child(_overlay)
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.02, 0.03, 0.68)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.add_child(shade)
	var panel := PanelContainer.new()
	panel.name = "ShopPanel"
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(620, 340)
	panel.offset_left = -310
	panel.offset_right = 310
	panel.offset_top = -170
	panel.offset_bottom = 170
	# The window wears the same rendered iron plate every other panel in the game
	# does; a flat rectangle behind a set of textured cards reads as a debug box.
	panel.add_theme_stylebox_override("panel", _panel_skin())
	_overlay.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	panel.add_child(column)
	_overlay_title = Label.new()
	_overlay_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_title.add_theme_color_override("font_color", BRASS)
	_overlay_title.add_theme_font_size_override("font_size", 24)
	column.add_child(_overlay_title)
	_overlay_body = VBoxContainer.new()
	_overlay_body.add_theme_constant_override("separation", 8)
	column.add_child(_overlay_body)
	_overlay_hint = Label.new()
	_overlay_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_hint.add_theme_color_override("font_color", MUTED)
	_overlay_hint.add_theme_font_size_override("font_size", 15)
	column.add_child(_overlay_hint)
	_build_recap()


## The ledger's iron nine-slice, shared by the shop board and wipe receipt.
func _panel_skin() -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = Ledger.plate_texture("iron", "idle")
	box.texture_margin_left = Ledger.PLATE_MARGIN.x
	box.texture_margin_right = Ledger.PLATE_MARGIN.x
	box.texture_margin_top = Ledger.PLATE_MARGIN.y
	box.texture_margin_bottom = Ledger.PLATE_MARGIN.y
	box.content_margin_left = 22
	box.content_margin_right = 22
	box.content_margin_top = 16
	box.content_margin_bottom = 14
	return box


func _ledger_row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(row)
	return row


func _ledger_label(parent: Control, size: int, colour: Color, text: String = "") -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", Ledger.FONT_BODY)
	label.add_theme_color_override("font_color", colour)
	label.add_theme_font_size_override("font_size", size)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


func _process(_delta: float) -> void:
	# State changes can fire several times during a simulation step. Sample its
	# final values once for presentation; the modal owns the pointer every draw.
	var frame := Engine.get_physics_frames()
	if frame != _last_physics_frame:
		_last_physics_frame = frame
		_refresh()
	if open_panels():
		PointerGate.release()


func _refresh() -> void:
	if _top == null:
		return
	var running := is_instance_valid(director) and bool(director.is_running())
	if _top.visible != running:
		_top.visible = running
		_show_band_purse(not running)
	if not running:
		_locator.clear_target()
		if _downed_label.visible:
			_downed_label.hide()
		return
	_refresh_level()
	var local = _local_player()
	_locator.refresh(world, local, draft_open())
	if _shop_open:
		var stall: Node3D = director.prop_for_serial(_overlay_serial)
		if not is_instance_valid(stall) or not is_instance_valid(local) or not is_instance_valid(local.body) \
				or not local.body.alive or local.body.downed \
				or local.body.global_position.distance_to(stall.global_position) > director.INTERACT_REACH + 0.5:
			close_all()
	var downed := is_instance_valid(local) and bool(director.wave_active) and bool(local.is_downed())
	if _downed_label.visible != downed:
		_downed_label.visible = downed
	var alive := int(director.players.size()) - _downed_count()
	# The director adds on spawn, erases on defeat, and clears on stage change.
	# Preserve its count semantics (notably replica exclusion) without walking
	# the encounter again for a purse, perk or downed-body update.
	var mob_slots: int = director._mobs.size()
	var kills: int = director.total_kills
	var hostiles := _last_hostiles
	if mob_slots != _last_mob_slots or kills != _last_kills:
		_last_mob_slots = mob_slots
		_last_kills = kills
		hostiles = int(director._live_mobs())
	if alive != _last_alive or hostiles != _last_hostiles:
		_last_alive = alive
		_last_hostiles = hostiles
		_party_label.text = "%d %s   ·   %d alive" % [hostiles,
			"hostile" if hostiles == 1 else "hostiles", alive]
	var gold := int(director.gold())
	var keys := _banked_keys()
	if gold != _last_gold or keys != _last_keys:
		_last_gold = gold
		_last_keys = keys
		_purse_label.text = "%d gold   ·   %d %s" % [gold, keys, "key" if keys == 1 else "keys"]
		if _shop_open and director.shop_wares.has(_overlay_serial):
			refresh_shop(_overlay_serial, director.shop_wares[_overlay_serial])
	_refresh_upgrades(local)


func _refresh_level() -> void:
	var biome: String = director.biome_id
	if biome != _last_biome:
		_last_biome = biome
		_island_label.text = str(Stage.biome(biome).name).capitalize()
	var stop := ""
	if director.market_level:
		stop = "Market"
	elif director.shop_level:
		stop = "Boss outfitter"
	elif director.boss_level:
		stop = "Boss defeated" if director.level_cleared else "Boss floor"
	elif director.level_cleared:
		stop = "Cleared"
	var contract: Dictionary = director.active_contract
	var trial := str(contract.get("trial", ""))
	var chest: Variant = contract.get("chest")
	var doubled := chest is Dictionary and int(chest.get("mult", 1)) > 1 and not bool(director.boss_level)
	var level: int = director.level
	var island := int(director.stage_index) + 1
	if level != _last_level or island != _last_island or stop != _last_stop \
			or trial != _last_trial or doubled != _last_double:
		_last_level = level
		_last_island = island
		_last_stop = stop
		_last_trial = trial
		_last_double = doubled
		_wave_label.text = "%s   /   FLOOR %02d / 20" % ["FOREST" if island == 1 else "CAVE", level]
		var tags := PackedStringArray()
		if not stop.is_empty():
			tags.append(stop)
		if not trial.is_empty() and (stop.is_empty() or trial != "open"):
			tags.append(trial.capitalize() + " trial")
		if doubled:
			tags.append("2× reward")
		_trial_label.text = "  ·  ".join(tags)


func _refresh_upgrades(local) -> void:
	var engine = local.engine if is_instance_valid(local) else null
	# stats() returns the same dictionary until add_mod dirties it, including
	# stack-only gains. A newly seated runner has its own engine and dictionary.
	var stats: Variant = engine.stats() if engine != null else null
	if is_same(stats, _last_stats):
		return
	_last_stats = stats
	var luck := int(local.luck()) if engine != null else 0
	if luck != _last_luck:
		_last_luck = luck
		_luck_label.text = "Luck %d" % luck
		_luck_label.visible = luck > 0
	_write_mods(engine.mod_list() if engine != null else [])


## The player's banked unlock keys. They are the ledger's, not the run's: a boss
## banks them the moment it falls, and they are still there after the wipe.
func _banked_keys() -> int:
	return int(_meta.keys) if _meta != null else 0


func _downed_count() -> int:
	if director == null:
		return 0
	var count := 0
	for peer in director.players:
		var run = director.players[peer]
		if run != null and is_instance_valid(run) and run.is_downed():
			count += 1
	return count


func _local_player():
	if director == null:
		return null
	if world != null and world.get("controller") != null:
		return director.players.get(int(world.controller.local_peer_id))
	return director.players.get(1)


func _write_mods(rows: Array) -> void:
	_mods.clear()
	_mods.visible = not rows.is_empty()
	var family := ""
	for index in mini(rows.size(), MOD_ROWS_SHOWN):
		var row: Dictionary = rows[index]
		var held := str(row.get("family", ""))
		if held != family or index == 0:
			family = held
			if index != 0:
				_mods.newline()
			_mods.push_color(BRASS)
			_mods.add_text(str(Mods.FAMILY_LABEL.get(held, "UPGRADE")) + "   ")
			_mods.pop()
		else:
			_mods.add_text("   ·   ")
		_mods.push_color(Mods.RARITY_COLOUR.get(str(row.get("rarity", "common")), INK))
		_mods.add_text(str(row.get("name", row.get("id", ""))))
		var stacks := int(row.get("stacks", 1))
		if stacks > 1:
			_mods.add_text(" ×%d" % stacks)
		_mods.pop()
	if rows.size() > MOD_ROWS_SHOWN:
		_mods.add_text("   +%d more" % (rows.size() - MOD_ROWS_SHOWN))


# --- the last page ----------------------------------------------------------

## Build the last page with the HUD, including its themed button and plate.
## Settling a wipe only fills in the figures and reveals the existing page.
func _build_recap() -> void:
	_recap = PanelContainer.new()
	_recap.name = "RunRecap"
	_recap.hide()
	_recap.position = Vector2(14, 14)
	_recap.custom_minimum_size.x = 424
	_recap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_recap.theme = Ledger.get_theme()
	_recap.add_theme_stylebox_override("panel", _panel_skin())
	_root.add_child(_recap)
	var page := VBoxContainer.new()
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_theme_constant_override("separation", 5)
	_recap.add_child(page)
	_ledger_label(page, 15, BRASS, "HEARTHSTEAD     /     RUN LEDGER")
	_recap_title = _ledger_label(page, 35, Ledger.BONE, "The band has fallen")
	_recap_title.add_theme_font_override("font", Ledger.FONT_DISPLAY)
	_recap_floor = _ledger_label(page, 23, Ledger.BONE)
	_recap_record = _ledger_label(page, 18, BRASS)

	var totals := GridContainer.new()
	totals.columns = 2
	totals.mouse_filter = Control.MOUSE_FILTER_IGNORE
	totals.add_theme_constant_override("h_separation", 18)
	totals.add_theme_constant_override("v_separation", 0)
	page.add_child(HSeparator.new())
	page.add_child(totals)
	_recap_kills = _recap_row(totals, "Hostiles defeated")
	_recap_earned = _recap_row(totals, "Keys earned by the band")
	_recap_bank_caption = _ledger_label(totals, 18, Ledger.BONE_DIM, "Keys in your bank")
	_recap_bank_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_recap_bank = _recap_value(totals)
	_recap_gold = _recap_row(totals, "Gold in the party purse")
	page.add_child(HSeparator.new())
	_ledger_label(page, 17, Ledger.BONE, "Kept: gold, unspent keys and weapon unlocks.")
	_ledger_label(page, 17, Ledger.BONE, "Lost: run upgrades, chest armour and run skills.")
	_recap_guide = _ledger_label(page, 18, BRASS)
	_recap_guide.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var dismiss := Button.new()
	dismiss.name = "Dismiss"
	dismiss.text = "Close ledger   ·   Esc"
	dismiss.theme_type_variation = &"PrimaryButton"
	dismiss.focus_mode = Control.FOCUS_NONE
	# A click re-arms the world's capture. Act on the press, before the pointer
	# can move to the reticle between the down and up events.
	dismiss.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	dismiss.pressed.connect(func() -> void:
		get_viewport().set_input_as_handled()
		_dismiss_recap())
	page.add_child(dismiss)


## The host sent the fight's closing figures, not a request to pay anything.
## This page never joins open_panels(): the warband keeps moving.
func _show_recap(receipt: Dictionary, previous_best: int, banked_keys: int) -> void:
	if director.is_running():
		return
	_refresh() # Retire the combat plate even on a guest between physics ticks.
	_recap_title.text = "Victory — the Cave is conquered" if receipt.get("reason") == "victory" else "The band has fallen"
	var reached := int(receipt.level)
	_recap_floor.text = "Floor %d   ·   %s" % [reached, str(Stage.biome(str(receipt.biome)).name).capitalize()]
	_recap_record.visible = previous_best >= 0
	if previous_best >= 0:
		var record := "Best remains floor %d" % previous_best
		if reached > previous_best:
			record = "New depth record   ·   previously floor %d" % previous_best \
				if previous_best > 0 else "New depth record   ·   first recorded floor"
		elif reached == previous_best:
			record = "Depth record tied   ·   floor %d" % reached
		_recap_record.text = record
	_recap_kills.text = str(int(receipt.kills))
	_recap_earned.text = str(int(receipt.keys_earned))
	_recap_bank_caption.visible = banked_keys >= 0
	_recap_bank.visible = banked_keys >= 0
	_recap_bank.text = str(banked_keys)
	_recap_gold.text = str(int(receipt.gold))
	_recap_guide.text = "Your host can begin the next run at the Start Run Portal." if director.is_client() \
		else "Ready to go again? Press G at the blue waygate."
	_recap.reset_size()
	_recap.show()
	# Offer a cursor once, not every frame. Clicking anywhere else still plays
	# normally; no veil, focus grab or pause, even if the other peer never clicks.
	_recap_released_aim = PointerGate.armed
	PointerGate.armed = false
	PointerGate.release()


func _recap_row(grid: GridContainer, caption: String) -> Label:
	_ledger_label(grid, 18, Ledger.BONE_DIM, caption).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return _recap_value(grid)


func _recap_value(grid: GridContainer) -> Label:
	var amount := _ledger_label(grid, 20, Ledger.BONE)
	amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return amount


func _on_run_started() -> void:
	# If the host starts while this guest is still reading, restore the aim
	# engagement the receipt released. The world's focus/capture policy still
	# decides whether this window may actually take the mouse.
	if _recap_released_aim:
		PointerGate.armed = true
	_dismiss_recap()


func _dismiss_recap() -> void:
	if _recap != null:
		_recap.hide()
	_recap_released_aim = false


# --- the draft and the shop -------------------------------------------------

@warning_ignore("unused_parameter")
func open_draft(serial: int, offers: Array, title: String = "CHOOSE AN UPGRADE",
		hint: String = "The chest offers one upgrade for this run. " +
		"Aim and press G to choose, or Escape to step away.", kind: String = "mod", tier: String = "") -> void:
	if offers.is_empty() or not is_instance_valid(director) or not is_instance_valid(world):
		return
	var chest: Node3D = director.prop_for_serial(serial)
	if Props.prop_kind(chest) != "chest" or not is_instance_valid(world.controller):
		return
	var payload := Props.payload_of(chest)
	var owner := int(payload.get("owner", 0))
	var peer := int(director.local_peer())
	var actor = world.controller.active_body()
	if (owner > 0 and owner != peer) or director._offers_for(serial, peer) != offers \
			or not is_instance_valid(actor) or not actor.alive or actor.downed \
			or actor.global_position.distance_to(chest.global_position) > director.INTERACT_REACH + 1.0:
		return
	if is_instance_valid(_draft) and _draft.serial == serial:
		return # Duplicate G / duplicate delivery must not restart a deal.
	close_all()
	# Retire intentions already held when G was pressed. Merely swallowing
	# their release would leave an automatic bow firing or a shield raised.
	var driver = world.controller
	if driver._drawing or driver._throw_held:
		driver._drawing = false
		driver._throw_held = false
		driver.act("stop")
	if actor.combat.blocking or actor.peek_requested:
		actor.peek_requested = false
		driver.act("block", {"pressed": false, "forward": Vector3.ZERO})
	_draft = Draft.new()
	chest.get_parent().add_child(_draft)
	_draft.selected.connect(_choose_specimen)
	_draft.left.connect(_close_draft)
	_draft.build(director, chest, actor, offers, kind, tier)


## Walkthrough coordinates are local to the playing viewport. An invisible,
## covered, still-rising or spent leaf cannot masquerade as a click target.
func draft_screen_point(index: int) -> Vector2:
	return _draft.screen_point(index) if is_instance_valid(_draft) else Vector2.INF


func draft_highlighted() -> int:
	return _draft.highlighted if is_instance_valid(_draft) else -1


func draft_count() -> int:
	return _draft.exhibits.size() if is_instance_valid(_draft) else 0


func _choose_specimen(index: int) -> void:
	var serial := _draft.serial
	var peer := int(director.local_peer())
	# A row is an ID, not merely a place in an array that may have changed.
	var current: Array = director._offers_for(serial, peer)
	if index >= current.size() or str(current[index]) != _draft.exhibits[index].offer_id:
		draft_refused(serial, current, "The chest's offers have changed.")
		return
	var result: Dictionary = director.choose_draft(peer, serial, index)
	if not bool(result.get("ok", false)):
		draft_refused(serial, result.get("offers", director._offers_for(serial, peer)), str(result.get("message", "")))
	elif not director.is_client():
		draft_accepted(serial)
	# A guest's ok only means *sent*. Keep its hand until the host replies or
	# removes the chest; neither a frame count nor the local inventory is an ack.


func draft_accepted(serial: int) -> void:
	if is_instance_valid(_draft) and _draft.serial == serial and _draft.pending:
		_close_draft(true)


func draft_refused(serial: int, offers: Array, message: String) -> void:
	if not is_instance_valid(_draft) or _draft.serial != serial:
		return
	if not message.is_empty() and is_instance_valid(world.hud):
		world.hud.set_status(message, 2.5)
	_draft.refuse(offers)


func _close_draft(accepted: bool = false) -> void:
	if is_instance_valid(_draft):
		_draft.finish(accepted)
	_draft = null


## Only the two ordinary counter boards use a Control grid.
func _card_grid() -> GridContainer:
	var grid := GridContainer.new()
	grid.name = "Cards"
	grid.columns = CARD_COLUMNS
	grid.add_theme_constant_override("h_separation", CARD_GAP)
	grid.add_theme_constant_override("v_separation", CARD_GAP)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_overlay_body.add_child(grid)
	return grid


func _grid_height(count: int) -> float:
	var rows := maxi(1, ceili(float(count) / float(CARD_COLUMNS)))
	return float(rows) * Card.HEIGHT + float(rows - 1) * CARD_GAP


## The panel grows with its cards instead of clipping them: three is one row,
## and anything past it is another card's height plus the gap.
func _resize_overlay(body_height: float, width: float) -> void:
	var panel = _overlay.get_node_or_null("ShopPanel")
	if panel == null:
		return
	var height := clampf(maxf(330.0, body_height + 172.0), 330.0, 900.0)
	panel.custom_minimum_size = Vector2(width, height)
	panel.offset_left = -width * 0.5
	panel.offset_right = width * 0.5
	panel.offset_top = -height * 0.5
	panel.offset_bottom = height * 0.5


func open_shop(serial: int, wares: Array) -> void:
	_draw_shop(serial, wares, false)


func refresh_shop(serial: int, wares: Array) -> void:
	if _shop_open and _overlay_serial == serial:
		_draw_shop(serial, wares, _reading_compacts)


func _draw_shop(serial: int, wares: Array, compacts: bool) -> void:
	_clear_overlay()
	_overlay_serial = serial
	_shop_open = true
	_reading_compacts = compacts
	var purse := int(director.gold())
	var peer := int(director.local_peer())
	var runner = _local_player()
	var stop := "THE MARKET" if director.market_level else "THE SHOP"
	_overlay_title.text = "%s  ·  %d GOLD" % ["GREED COMPACTS" if compacts else stop, purse]
	var grid := _card_grid()
	var compact_count := 0
	for index in wares.size():
		var ware: Dictionary = wares[index]
		var is_compact := bool(ware.get("compact", false))
		if is_compact:
			compact_count += 1
		if compacts != is_compact:
			continue
		var id := str(ware.id)
		var row := Mods.get_mod(id)
		var price := int(ware.price)
		var owned := int(runner.engine.stacks_of(id)) if is_instance_valid(runner) else 0
		if is_instance_valid(runner) and Array(ware.get("signers", [])).has(int(runner.merc_id)):
			owned = maxi(1, owned)
		var cap := Mods.max_stacks(id)
		var sold := bool(ware.get("sold", false))
		var available := is_instance_valid(runner) and not sold and owned < cap and price <= purse
		var action := "SIGN" if compacts else "BUY"
		if sold:
			action = "SOLD"
		elif owned >= cap:
			action = "AT CAP"
		elif price > purse:
			action = "NEED GOLD"
		var terms := Mods.description_of(id)
		var meta := "%s  ·  %s" % [Mods.family_label_of(id), Mods.rarity_of(id).capitalize()]
		if compacts:
			meta = "GREED  ·  OWN %d/%d" % [owned, cap]
			terms = "Gain: %s\nCost: %s" % [row.benefit, row.cost]
		var card = Card.new()
		card.compose(str(ware.name), meta, terms, Mods.rarity_of(id), Mods.family_of(id),
			"%s  ·  %d GOLD" % [action, price])
		if compacts:
			# Space for two wrapped terms plus the signature price inside the bevel.
			card.custom_minimum_size.y += 48.0
		card.tooltip_text = "%s\n%s" % [terms, "Sold to %s" % ware.get("buyer", "the band") if sold else meta]
		card.set_spent(not available)
		card.pressed.connect(_on_shop_pressed.bind(serial, index, director.shop_quote(ware, peer)))
		grid.add_child(card)
		_shop_buttons.append(card)
	if compact_count > 0:
		var turn := Button.new()
		turn.name = "TurnLedger"
		turn.text = "BACK TO WARES" if compacts else "READ OPTIONAL GREED COMPACTS  (%d)" % compact_count
		turn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		turn.pressed.connect(_draw_shop.bind(serial, wares, not compacts))
		_overlay_body.add_child(turn)
	_resize_overlay(_grid_height(grid.get_child_count()) + (96.0 if compacts else 48.0), PANEL_CARDS)
	_overlay_hint.text = ("Sign one copy for your current body with party gold. Wave and purse terms affect the band. Escape leaves unsigned."
		if compacts else "Buy with party gold, read a bargain, or press Escape to leave without buying.")
	_overlay.visible = true


func _on_shop_pressed(serial: int, index: int, quote: Dictionary) -> void:
	var result: Dictionary = director.buy(serial, index, director.local_peer(), quote)
	if not bool(result.ok):
		_overlay_hint.text = str(result.message)
		return
	close_all()
	director._status(str(result.message), 3.5)


## The recruiter's board: three bodies for sale, one card each. The card carries
## the man's name, his archetype, the kit he is sworn in, the one skill he will
## fire and his price - everything the gold buys, because a hire is not a card the
## player will read twice.
func open_recruiter(serial: int, hires: Array) -> void:
	_clear_overlay()
	_overlay_serial = serial
	_overlay_title.text = "THE RECRUITER  ·  %d GOLD" % int(
		director.gold() if director != null else 0)
	var grid := _card_grid()
	for index in hires.size():
		var offer: Dictionary = hires[index]
		var sold := bool(offer.get("sold", false))
		var rung := int(offer.get("rung", 0))
		var card = Card.new()
		card.compose(str(offer.get("name", "?")).to_upper(),
			"%s  ·  %s" % [str(offer.get("archetype_label", "FIGHTER")),
				str(offer.get("armor_set", "")).to_upper()],
			str(offer.get("body", "")), _hire_rarity(rung),
			"shot" if str(offer.get("archetype", "")) == "ranged" else "hand",
			"SOLD" if sold else "%d GOLD" % int(offer.get("price", 0)))
		card.set_spent(sold)
		card.pressed.connect(_on_recruit_pressed.bind(index))
		grid.add_child(card)
		_shop_buttons.append(card)
	# The party's own recruits stand under the board, each with the press that pays
	# him off: a body bought for a run is the run's to release, and the desk that
	# sold him is where he is released.
	var roster = world.get("warband").roster if world != null and world.get("warband") != null else null
	if roster != null:
		for raw_id in roster.ids():
			var merc_id := int(raw_id)
			if not roster.is_recruit(merc_id):
				continue
			var release := Button.new()
			release.focus_mode = Control.FOCUS_NONE
			release.text = "PAY OFF  ·  %s" % str(roster.name_of(merc_id)).to_upper()
			release.tooltip_text = "Dismiss this recruit for good. His kit is his own and leaves with him; the place he stood is free for the next hire."
			release.pressed.connect(_on_dismiss_pressed.bind(merc_id))
			grid.add_child(release)
			_shop_buttons.append(release)
	_resize_overlay(_grid_height(maxi(hires.size(), 1)), PANEL_CARDS)
	_overlay_hint.text = "A recruit is a body for the run: it fights with the band, it costs no place in the cap, and it does not come back. Its kit is the kit it was sworn in. PAY OFF dismisses one for good."
	_overlay.visible = true


## Pay a recruit off from the board that sold him. The panel closes on the press:
## the board the desk reopens is the party's own, with the man gone from it.
func _on_dismiss_pressed(merc_id: int) -> void:
	if director == null:
		return
	var result: Dictionary = director.dismiss(merc_id)
	if not bool(result.get("ok", true)):
		# A refusal keeps the board up and says why (a soul inside the body, a body
		# that was never a recruit); the run's notice event says the rest.
		_overlay_hint.text = str(result.get("message", ""))
		return
	close_all()


## What a rung reads as on the card's frame: the salvage tier is a plain card, the
## plate-and-greatsword tier is the one worth a legend's frame.
static func _hire_rarity(rung: int) -> String:
	if rung >= 4:
		return Mods.RARITY_LEGENDARY
	if rung >= 2:
		return Mods.RARITY_EPIC
	return Mods.RARITY_COMMON


func _on_recruit_pressed(index: int) -> void:
	if director == null:
		return
	var peer := 1
	if world != null and world.get("controller") != null:
		peer = int(world.controller.local_peer_id)
	director.hire(_overlay_serial, index, peer)
	close_all()


func _clear_overlay() -> void:
	for child in _overlay_body.get_children():
		_overlay_body.remove_child(child)
		child.queue_free()
	_close_draft()
	_shop_buttons.clear()
	_overlay_serial = 0
	_shop_open = false


func open_panels() -> bool:
	return _overlay != null and _overlay.visible


func draft_open() -> bool:
	return is_instance_valid(_draft)


func close_all() -> void:
	_dismiss_recap()
	if _overlay != null:
		_overlay.visible = false
	_clear_overlay()


func clear_plate() -> void:
	_top.visible = false
	_show_band_purse(true)
	_downed_label.visible = false
	close_all()


## The guest's gold mirror belongs beside banked keys while a run is up.
## Outside a run the band header owns that space again.
func _show_band_purse(shown: bool) -> void:
	var band = world.get("hud") if is_instance_valid(world) else null
	if is_instance_valid(band) and band.has_method("show_purse"):
		band.show_purse(shown)


## Escape, from the world's own handler: close the modal before it falls through
## to the game menu. True when it consumed the press.
func close_top() -> bool:
	if draft_open() or open_panels():
		close_all()
		return true
	if _recap != null and _recap.visible:
		_dismiss_recap()
		return true
	return false


func _exit_tree() -> void:
	_close_draft()
