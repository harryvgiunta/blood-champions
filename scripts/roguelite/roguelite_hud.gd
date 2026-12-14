class_name RogueliteHud
extends CanvasLayer
## A field ledger for encounter, resources and carried upgrades. Shops use a
## board; a chest's private hand stands in the island itself.
##
## Combat counters read the live run, including changes that don't emit
## state_changed (spawns, revives and gold drain). Each part of the plate
## redraws only when its own inputs change.
##
## Only the shop holds the pointer. The wipe receipt lives in the
## field ledger's corner; its one button dismisses the local copy, not the run.

const Ledger = preload("res://scripts/ui/ledger_theme.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const AbilityCopy = preload("res://scripts/ui/ability_copy.gd")
const InventoryArt = preload("res://scripts/ui/inventory_art.gd")
const Armor = preload("res://scripts/armor_data.gd")
const GearStats = preload("res://scripts/roguelite/gear_stats.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const Draft = preload("res://scripts/roguelite/world_draft.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const ChestLocator = preload("res://scripts/roguelite/chest_locator.gd")
const PointerGate = preload("res://scripts/pointer_gate.gd")

const LAYER := 7
## How many carried upgrades the plate lists before it says "and more".
const MOD_ROWS_SHOWN := 12
enum ShopPage { WARES, TRAINING, COMPACTS, GEAR }
const CARD_COLUMNS := 3
const CARD_GAP := 14
const SHOP_CARD_WIDTH := 380.0
## Panel margins and room for a vertical scrollbar, even before it appears.
const SHOP_GUTTER := 44.0 + 24.0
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
var _hostile_label: Label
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
var _gear_only := false
var _shop_page := ShopPage.WARES
var _shop_wares: Array = []
var _shop_heading := ""
var _shop_gold := 0
var _shop_scroll: ScrollContainer
var _training_button: Button
var _gear_button: Button
var _reroll_button: Button
var _reroll_quote := {}
var _close_shop: Button
var _draft: Draft
var _shop_buttons: Array[Button] = []
var _last_biome := ""
var _last_level := -1
var _last_island := -1
var _last_stop := ""
var _last_trial := ""
var _last_double := false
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
	director.state_changed.connect(world.hud.refresh_inventory)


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
	_hostile_label = _ledger_label(counts, 17, Ledger.BONE)
	_hostile_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_purse_label = _ledger_label(counts, 16, BRASS)
	_luck_label = _ledger_label(counts, 16, BRASS)
	_luck_label.hide()
	# Flow carried names as lines of type, not a second tower across the
	# battlefield. Only the modifier version repaints this document.
	_mods = RichTextLabel.new()
	_mods.name = "Upgrades"
	_mods.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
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
	panel.theme = Ledger.get_theme()
	# The window wears the same rendered iron plate every other panel in the game
	# does; a flat rectangle behind a set of textured cards reads as a debug box.
	panel.add_theme_stylebox_override("panel", _panel_skin())
	_overlay.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	panel.add_child(column)
	var header := _ledger_row(column)
	_overlay_title = _ledger_label(header, 25, BRASS)
	_overlay_title.name = "ShopTitle"
	_overlay_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_overlay_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_overlay_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_close_shop = Button.new()
	_close_shop.name = "CloseShop"
	_close_shop.text = "LEAVE SHOP"
	_close_shop.pressed.connect(close_all)
	header.add_child(_close_shop)
	var shelves := _ledger_row(column)
	_gear_button = Button.new()
	_gear_button.name = "GearShop"
	_gear_button.pressed.connect(_turn_gear)
	_training_button = Button.new()
	_training_button.name = "Training"
	_training_button.pressed.connect(_turn_training)
	_reroll_button = Button.new()
	_reroll_button.name = "Reroll"
	_reroll_button.theme_type_variation = &"PrimaryButton"
	_reroll_button.tooltip_text = "Refresh this shelf. The price doubles until the next stop."
	_reroll_button.pressed.connect(_on_reroll_pressed)
	for button in [_gear_button, _training_button, _reroll_button]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		shelves.add_child(button)

	_shop_scroll = ScrollContainer.new()
	_shop_scroll.name = "ShopScroll"
	_shop_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_shop_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_shop_scroll.follow_focus = true
	column.add_child(_shop_scroll)
	_overlay_body = VBoxContainer.new()
	_overlay_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_overlay_body.add_theme_constant_override("separation", 8)
	_shop_scroll.add_child(_overlay_body)
	_overlay.resized.connect(_size_shop)
	_overlay_hint = Label.new()
	_overlay_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_hint.add_theme_color_override("font_color", MUTED)
	_overlay_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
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
	# The director adds on spawn, erases on defeat, and clears on stage change.
	# Preserve its count semantics (notably replica exclusion) without walking
	# the encounter again for a purse, perk or downed-body update.
	var mob_slots: int = director._mobs.size()
	var kills: int = director.total_kills
	var hostiles := _last_hostiles
	if director.is_client() or mob_slots != _last_mob_slots or kills != _last_kills:
		_last_mob_slots = mob_slots
		_last_kills = kills
		hostiles = int(director.live_hostile_count()) if director.has_method("live_hostile_count") else int(director._live_mobs())
	if hostiles != _last_hostiles:
		_last_hostiles = hostiles
		_hostile_label.text = "%d %s" % [hostiles, "hostile" if hostiles == 1 else "hostiles"]
	var gold := int(director.gold())
	var keys := _banked_keys()
	if gold != _last_gold or keys != _last_keys:
		_last_gold = gold
		_last_keys = keys
		_purse_label.text = "%d gold   ·   %d %s" % [gold, keys, "key" if keys == 1 else "keys"]
	# Shared payouts and other shoppers change affordability, not these
	# offers. Leave the exact quotes, scroll and any held button in place.
	if _shop_open and gold != _shop_gold:
		_show_shop_gold(gold)
	_refresh_upgrades(local)


func _refresh_level() -> void:
	var biome: String = director.biome_id
	if biome != _last_biome or director.level != _last_level:
		_last_biome = biome
		_island_label.text = RunDirector.floor_name(biome, director.level).capitalize()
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
	var params: Dictionary = contract.get("trial_params", {})
	var trial := str(params.get("label", contract.get("trial", "")))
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
			tags.append(trial if doubled else trial.capitalize() + " trial")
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


## The ledger keeps the keys banked from boss chests even after a wipe.
func _banked_keys() -> int:
	return int(_meta.keys) if _meta != null else 0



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
			_mods.add_text("   ")
		_mods.add_image(InventoryArt.mod_icon(row.id), 18, 18)
		_mods.add_text(" ")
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
	_recap_gold = _recap_row(totals, "Gold (resets next run)")
	page.add_child(HSeparator.new())
	_ledger_label(page, 17, Ledger.BONE, "Kept: unspent keys and weapon unlocks.")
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
	_recap_floor.text = "Floor %d   ·   %s" % [reached, RunDirector.floor_name(str(receipt.biome), reached).capitalize()]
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
	_recap_guide.text = "Ready to go again? Press G at the blue waygate."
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
	driver.cancel_attack()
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
	var result: Dictionary = director.choose_draft(peer, serial, index, _draft.exhibits[index].offer_id)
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


## The frame never grows with the stock. Only its shelves scroll, leaving the
## purse, training allowance, exit and the director's reply in view.
func _size_shop() -> void:
	if not _shop_open:
		return
	var width := minf(_overlay.size.x - 32.0, SHOP_GUTTER + CARD_COLUMNS * SHOP_CARD_WIDTH + (CARD_COLUMNS - 1) * CARD_GAP)
	var height := minf(_overlay.size.y - 32.0, 840.0)
	var grid: GridContainer = _overlay_body.get_node("Cards")
	grid.columns = clampi(floori((width - SHOP_GUTTER + CARD_GAP) / (SHOP_CARD_WIDTH + CARD_GAP)), 1, CARD_COLUMNS)
	var panel: PanelContainer = _overlay.get_node("ShopPanel")
	panel.offset_left = -width * 0.5
	panel.offset_right = width * 0.5
	panel.offset_top = -height * 0.5
	panel.offset_bottom = height * 0.5
	_link_shop_focus(grid)


func open_shop(serial: int, wares: Array) -> void:
	_close_draft()
	_overlay_serial = serial
	_shop_open = true
	_shop_wares = wares
	_gear_only = Props.prop_kind(director.prop_for_serial(serial)) == Props.GEAR_STALL
	_gear_button.visible = not _gear_only
	_training_button.visible = not _gear_only
	_draw_shop(ShopPage.GEAR if _gear_only else ShopPage.WARES)


func refresh_shop(serial: int, wares: Array) -> void:
	if _shop_open and _overlay_serial == serial:
		_shop_wares = wares
		_draw_shop(_shop_page, true)


func show_shop_notice(text: String) -> void:
	if _shop_open and is_instance_valid(_overlay_hint) and not text.is_empty():
		_overlay_hint.text = text


func _show_shop_gold(gold: int) -> void:
	_shop_gold = gold
	_overlay_title.text = "%s  ·  %d GOLD" % [_shop_heading, gold]
	_reroll_button.disabled = _reroll_quote.is_empty() or gold < int(_reroll_quote.price)
	for button in _shop_buttons:
		if button is Card:
			button.show_price(gold)


func _turn_gear() -> void:
	if _shop_open:
		_draw_shop(ShopPage.WARES if _shop_page == ShopPage.GEAR else ShopPage.GEAR)


func _on_reroll_pressed() -> void:
	if not _shop_open or _reroll_button.disabled or _reroll_quote.is_empty(): return
	var result: Dictionary = director.reroll(_overlay_serial, director.local_peer(), _reroll_quote)
	_overlay_hint.text = result.message
	if result.ok: _shop_scroll.scroll_vertical = 0


func _turn_training() -> void:
	if _shop_open:
		_draw_shop(ShopPage.WARES if _shop_page == ShopPage.TRAINING else ShopPage.TRAINING)


func _turn_ledger(turn: Button) -> void:
	if turn.is_inside_tree():
		_draw_shop(ShopPage.WARES if _shop_page == ShopPage.COMPACTS else ShopPage.COMPACTS)


func _draw_shop(page: ShopPage, refreshing: bool = false) -> void:
	var focused := get_viewport().gui_get_focus_owner()
	var previous := focused.name if refreshing and focused != null else &""
	_clear_shelves()
	var peer := int(director.local_peer())
	var runner = _local_player()
	var left := int(director.training_left(peer))
	var training := page == ShopPage.TRAINING
	var gear := page == ShopPage.GEAR
	var rows: Array = _shop_wares
	if training:
		rows = director.training_wares_for(peer)
	elif gear and not _gear_only:
		rows = director.gear_wares_for(_overlay_serial, peer)
	var compact_count := 0
	var in_stock := 0
	if not training:
		for ware: Dictionary in rows:
			if ware.get("compact", false):
				compact_count += 1
			elif not ware.get("sold", false):
				in_stock += 1
		if page == ShopPage.COMPACTS and compact_count == 0:
			page = ShopPage.WARES
	_shop_page = page
	var compacts := page == ShopPage.COMPACTS
	_shop_heading = "THE MARKET" if director.market_level else "THE SHOP"
	if training:
		_shop_heading = "TRAINING  ·  %d LEFT" % left
	elif compacts:
		_shop_heading = "GREED COMPACTS"
	else:
		if gear: _shop_heading = "GEAR STALL" if _gear_only else "GEAR SHOP"
		_shop_heading += "  ·  %d IN STOCK" % in_stock
	_gear_button.text = "BACK TO WARES" if gear else "GEAR SHOP"
	_training_button.text = "BACK TO WARES" if training else "TRAINING  ·  %d LEFT" % left
	_reroll_quote = {} if training or compacts else director.reroll_quote(_overlay_serial, peer, gear)
	_reroll_button.visible = not _reroll_quote.is_empty()
	if _reroll_button.visible:
		_reroll_button.text = "RE-ROLL  ·  %d GOLD" % _reroll_quote.price

	var turn: Button
	if compact_count > 0:
		turn = Button.new()
		turn.name = "TurnLedger"
		turn.text = "BACK TO WARES" if compacts else "READ OPTIONAL GREED COMPACTS  (%d)" % compact_count
		turn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		turn.pressed.connect(_turn_ledger.bind(turn))
		_overlay_body.add_child(turn)
	var grid := GridContainer.new()
	grid.name = "Cards"
	grid.add_theme_constant_override("h_separation", CARD_GAP)
	grid.add_theme_constant_override("v_separation", CARD_GAP)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_overlay_body.add_child(grid)
	for index in rows.size():
		var ware: Dictionary = rows[index]
		if bool(ware.get("compact", false)) != compacts:
			continue
		var card := _shop_card(ware, runner, left)
		if not training:
			card.name = ("Gear_%d" if gear else "Ware_%d") % index
		# A shelf index is not a purchase index. Keep the director's original
		# position and the quote for this exact rendering, never a fresh quote
		# for whatever might be in that slot when the button is released.
		card.pressed.connect(_on_shop_pressed.bind(card, _overlay_serial, peer, index, director.shop_quote(ware, peer)))
		grid.add_child(card)
		_shop_buttons.append(card)
	if turn != null:
		_shop_buttons.append(turn)
	if grid.get_child_count() == 0:
		var empty := _ledger_label(_overlay_body, 20, INK)
		empty.text = "No owned skills or items can gain a rank." if training else "No wares available."
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_show_shop_gold(int(director.gold()))
	_size_shop()
	_overlay.show()
	if not refreshing:
		_shop_scroll.scroll_vertical = 0
		_overlay_hint.text = "Shared gold  ·  Personal stock  ·  Re-rolls double in price until the next stop."
		if gear:
			_overlay_hint.text = "Purchases equip immediately. Replaced gear drops at your feet."
		elif compacts:
			_overlay_hint.text = "Read the cost before signing. Compacts cannot be re-rolled."
		elif training:
			_overlay_hint.text = "Raise one owned skill or item by one rank." if left > 0 else "Training spent. You can still browse your upgrades."
	# Replacing the grid may happen inside buy/train, before this frame's
	# layout pass. Don't scroll to a new card's temporary origin on refresh.
	_shop_scroll.follow_focus = not refreshing
	var target := _close_shop if _gear_only else _training_button
	if refreshing:
		for button: Button in [_gear_button, _reroll_button, _close_shop]:
			if button.name == previous and button.visible and not button.disabled:
				target = button
		for button in _shop_buttons:
			if button.name == previous:
				target = button
				break
	elif compacts:
		target = turn # Reading is not an invitation to sign on a second press.
	elif grid.get_child_count() > 0:
		target = _shop_buttons[0]
	target.grab_focus()
	_shop_scroll.follow_focus = true


## Make off-screen rows reachable by D-pad as well as Tab. The scroll view
## follows focus even when an entire row is sold out or training is spent.
func _link_shop_focus(grid: GridContainer) -> void:
	var turn: Button = _overlay_body.get_node_or_null("TurnLedger")
	var count := grid.get_child_count()
	var controls: Array[Button] = []
	for button: Button in [_gear_button, _training_button, _reroll_button]:
		if button.visible: controls.append(button)
	var primary := controls[0] if not controls.is_empty() else _close_shop
	var first := _shop_buttons[0] if count > 0 else primary
	var above := turn if turn != null else primary
	var entry := turn if turn != null else first
	_close_shop.focus_neighbor_bottom = _close_shop.get_path_to(entry if primary == _close_shop else primary)
	for i in controls.size():
		var button := controls[i]
		button.focus_neighbor_top = button.get_path_to(_close_shop)
		button.focus_neighbor_bottom = button.get_path_to(entry)
		button.focus_neighbor_left = button.get_path_to(controls[maxi(0, i - 1)])
		button.focus_neighbor_right = button.get_path_to(controls[mini(i + 1, controls.size() - 1)])
	if turn != null:
		turn.focus_neighbor_top = turn.get_path_to(_gear_button)
		turn.focus_neighbor_bottom = turn.get_path_to(first)
	for i in count:
		var card := _shop_buttons[i]
		var up := _shop_buttons[i - grid.columns] if i >= grid.columns else above
		var down := _shop_buttons[i + grid.columns] if i + grid.columns < count else (_close_shop if _gear_only else _training_button)
		card.focus_neighbor_top = card.get_path_to(up)
		card.focus_neighbor_bottom = card.get_path_to(down)
		card.focus_neighbor_left = card.get_path_to(_shop_buttons[maxi(0, i - 1)])
		card.focus_neighbor_right = card.get_path_to(_shop_buttons[mini(count - 1, i + 1)])
	# The tree order already runs header -> optional ledger -> cards.
	var last := _shop_buttons[count - 1] if count > 0 else (turn if turn != null else primary)
	last.focus_next = last.get_path_to(_close_shop)
	_close_shop.focus_previous = _close_shop.get_path_to(last)
	_close_shop.focus_neighbor_top = _close_shop.focus_previous


func _gear_card(ware: Dictionary, runner) -> Card:
	var piece: Dictionary = ware.piece
	var guard := String.num(Armor.reduction_for(piece.set, piece.slot) * 100.0, 1)
	var meta := "%s  ·  %s  ·  LV %d\n%s%% %s guard" % [str(ware.rarity).capitalize(),
		Armor.slot_label(piece.slot), piece.level, guard, "head" if piece.slot == "head" else "body"]
	var terms := "\n".join(GearStats.lines(piece.stats))
	var card := Card.new()
	card.compose(piece.name, meta, terms, ware.rarity, InventoryArt.item_icon(piece.item_id))
	var sold := bool(ware.get("sold", false))
	return _price_card(card, ware, "SOLD" if sold else "BUY & EQUIP", sold or not is_instance_valid(runner))


func _shop_card(ware: Dictionary, runner, left: int) -> Card:
	if _shop_page == ShopPage.GEAR: return _gear_card(ware, runner)
	var training := _shop_page == ShopPage.TRAINING
	var compacts := _shop_page == ShopPage.COMPACTS
	var skill := training and str(ware.kind) == "ability"
	var id := str(ware.id)
	var rank := 0
	if training:
		rank = int(ware.rank)
	elif is_instance_valid(runner):
		rank = int(runner.engine.stacks_of(id))
	var cap := AbilityRules.MAX_PROC_LEVEL if skill else Mods.max_stacks(id)
	var rarity := str(ware.rarity) if training else Mods.rarity_of(id)
	var meta: String
	var terms: String
	var icon := AbilityRules.icon_texture(id) if skill else InventoryArt.mod_icon(id)
	var copy: AbilityCopy
	if skill:
		var definition := AbilityRules.by_id(id)
		meta = "SKILL  ·  %s" % AbilityRules.family_label(definition)
		var manual := is_instance_valid(runner) and is_instance_valid(runner.body) and AbilityRules.staff_cast(runner.body.rig) == id
		copy = AbilityCopy.new(definition, mini(rank + 1, cap), manual)
		terms = ("Next: " if rank < cap else "") + copy.compact()
	elif compacts:
		var row := Mods.get_mod(id)
		meta = "GREED  ·  OWN %d/%d" % [rank, cap]
		terms = "Gain: %s\nCost: %s" % [row.benefit, row.cost]
	else:
		meta = "%s  ·  %s" % [Mods.family_label_of(id), rarity.capitalize()]
		terms = Mods.description_of(id)
	var sold := bool(ware.get("sold", false))
	if not compacts:
		meta += "\nRank %d/%d" % [rank, cap]
		if not sold and rank < cap:
			meta += "  ·  Next %d/%d" % [rank + 1, cap]
	var action := "TRAIN" if training else ("SIGN" if compacts else "BUY")
	var unavailable := ""
	if sold:
		unavailable = "SOLD"
	elif rank >= cap:
		unavailable = "AT CAP"
	elif training and left <= 0:
		unavailable = "SPENT"
	if not unavailable.is_empty():
		action = unavailable
	var card := Card.new()
	if training:
		card.name = ("TrainAbility_" if skill else "TrainMod_") + id
	card.compose(str(ware.name), meta, terms, rarity, icon)
	if skill:
		card.set_status(copy.status, copy.tint)
	return _price_card(card, ware, action, not is_instance_valid(runner) or not unavailable.is_empty())


func _price_card(card: Card, ware: Dictionary, action: String, locked: bool) -> Card:
	var price := int(ware.price)
	card.set_offer(action, price, locked)
	card.custom_minimum_size.x = SHOP_CARD_WIDTH
	card.size_flags_vertical = Control.SIZE_FILL
	var deal := "Special Delivery  ·  Half price" if ware.get("bargain", false) else ""
	var list_price := int(ware.get("list_price", price))
	if list_price > price:
		if not deal.is_empty():
			deal += "  ·  "
		deal += "Was %d gold" % list_price
	if not deal.is_empty():
		card.set_deal(deal)
	return card


func _on_shop_pressed(card: Button, serial: int, peer: int, index: int, quote: Dictionary) -> void:
	if not card.is_inside_tree() or card.disabled or peer != director.local_peer():
		return
	var result: Dictionary
	if _shop_page == ShopPage.TRAINING:
		result = director.train(serial, peer, quote)
	else:
		result = director.buy(serial, index, peer, quote)
	# A client's ok means sent, not sold. Only inventory/stock refreshes
	# change the cards, ranks, purse or training allowance.
	if _shop_open and serial == _overlay_serial:
		_overlay_hint.text = str(result.message)
		_show_shop_gold(int(director.gold()))
	if result.ok:
		if is_instance_valid(world) and world.get("hud") != null and world.hud.has_method("set_status"):
			world.hud.set_status(str(result.message), 3.5)
		else:
			director._status(str(result.message), 3.5)


func _unhandled_input(event: InputEvent) -> void:
	if _shop_open and event is InputEventJoypadButton and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		close_all()


func _clear_shelves() -> void:
	for child in _overlay_body.get_children():
		_overlay_body.remove_child(child)
		child.queue_free()
	_shop_buttons.clear()


func _clear_overlay() -> void:
	_clear_shelves()
	_close_draft()
	_shop_wares = []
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
