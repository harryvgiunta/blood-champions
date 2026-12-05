class_name TownForgePanel
extends Control
## The waygate's expedition board and the armory's ability book. In town,
## weapons live on physical plinths; only a run's full field shop offers a
## compact weapon list. A doorway cannot trade on another counter's behalf.

const Weapons = preload("res://scripts/roguelite/weapon_registry.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const AbilityIndex = preload("res://scripts/roguelite/ability_index.gd")
const State = preload("res://scripts/player_state.gd")
const Ledger = preload("res://scripts/ui/ledger_theme.gd")
const Frame = preload("res://scripts/ui/ledger_frame.gd")
const ROUTE: Texture2D = preload("res://assets/ui/briar_route.svg")

const INK := Ledger.INK
const MUTED := Ledger.INK_MUTED
const BRASS := Ledger.EMBER
const GOOD := Ledger.TEAL
const BLOOD := Ledger.BLOOD
const LOCKED := Ledger.INK_SOFT

var town = null
var mode := "portal"
var _frame: LedgerFrame
var _scroll: ScrollContainer
var _pages: Dictionary = {}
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
	var nav := HBoxContainer.new()
	nav.alignment = BoxContainer.ALIGNMENT_CENTER
	nav.add_theme_constant_override("separation", 8)
	column.add_child(nav)
	for page in [["rack", "FIELD ARMORER"], ["abilities", "ABILITY BOOK"],
			["portal", "START RUN"]]:
		var page_button := Button.new()
		page_button.text = str(page[1])
		page_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		page_button.custom_minimum_size = Vector2(0, 28)
		page_button.add_theme_font_size_override("font_size", 14)
		page_button.pressed.connect(open.bind(str(page[0])))
		nav.add_child(page_button)
		_pages[str(page[0])] = page_button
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


func open(next_mode: String = "portal") -> void:
	var world = town.get("host") if is_instance_valid(town) else null
	var run = world.get("roguelite") if is_instance_valid(world) else null
	var field: bool = is_instance_valid(run) and run.is_running() and run.shop_level and not run.market_level
	if next_mode == "rack" and not field:
		return
	mode = next_mode
	for page: String in _pages:
		_pages[page].visible = (page in ["rack", "abilities"]) if field else page == mode
	visible = true
	_message.text = ""
	_refresh()
	_scroll.scroll_vertical = 0
	if mode != "portal" and _pages.has(mode):
		(_pages[mode] as Button).grab_focus()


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
	for page: String in _pages:
		(_pages[page] as Button).theme_type_variation = &"PrimaryButton" if mode == page else &"Button"
	match mode:
		"portal":
			_frame.configure("The Waygate", "banner")
			_subtitle.text = "Set out from Hearthstead"
			_portal_rows(meta)
		"abilities":
			_frame.configure("The Ability Book", "scroll")
			_subtitle.text = "Find skills in ability chests. Equip them on a fighter whose weapon fits."
			_ability_rows()
		_:
			_frame.configure("The Field Armorer", "blade")
			_subtitle.text = "%d banked keys  ·  Choose a weapon to wear it, or unlock a new one for its listed price." % int(meta.keys)
			_rack_rows(meta)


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


func _button(text: String, colour: Color, callback: Callable, disabled: bool = false) -> Button:
	var button := Button.new()
	button.text = text
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.add_theme_color_override("font_color", Ledger.BONE_DIM if colour == LOCKED else Ledger.BONE)
	button.add_theme_font_size_override("font_size", 17)
	button.custom_minimum_size = Vector2(0, 42)
	button.disabled = disabled
	button.pressed.connect(callback)
	_body.add_child(button)
	return button


## The pair a body is carrying, read straight out of the inventory: the same
## `Weapons.hand_pair` the run itself uses, so the rack, the character page and
## the island can never name three different weapons.
func _carried(context: Dictionary) -> Dictionary:
	var warband = context.get("warband")
	if warband == null:
		return {"ranged": "", "melee": ""}
	return Weapons.hand_pair(warband.roster, int(context.get("merc", -1)))


func _rack_rows(meta) -> void:
	var context := _ability_context()
	if context.is_empty():
		_row("No body stands on the rack ground.", MUTED, 28)
		return
	var pair := _carried(context)
	var ranged_id := str(pair.get("ranged", ""))
	var melee_id := str(pair.get("melee", ""))
	var ranged_def: Dictionary = Weapons.get_weapon(ranged_id)
	var melee_def: Dictionary = Weapons.get_weapon(melee_id)
	_row("BODY  ·  %s" % str(context["name"]), BRASS, 26)
	_row("RANGED  ·  %s" % str(ranged_def.get("name", "empty hand")), BRASS, 24)
	_row(str(ranged_def.get("description", "")) if not ranged_def.is_empty() \
		else "No bow or staff in this body's kit: the rack hands one over.", MUTED, 30)
	_row("MELEE  ·  %s" % str(melee_def.get("name", "empty hand")), BRASS, 24)
	_row(str(melee_def.get("description", "")) if not melee_def.is_empty() \
		else "No blade in this body's kit: the rack hands one over.", MUTED, 30)
	_row("THE RANGED RACK", MUTED, 24)
	for id in Weapons.ids_for_slot(Weapons.RANGED):
		_rack_row(meta, Weapons.RANGED, str(id), ranged_id)
	_row("THE MELEE RACK", MUTED, 24)
	for id in Weapons.ids_for_slot(Weapons.MELEE):
		_rack_row(meta, Weapons.MELEE, str(id), melee_id)


## One piece on the rack: open and equipped, open, or locked with its price. The
## locked rows are buttons too - that is the whole unlock.
func _rack_row(meta, slot: String, weapon_id: String, equipped_id: String) -> void:
	var weapon: Dictionary = Weapons.get_weapon(weapon_id)
	var weapon_name := str(weapon.get("name", weapon_id))
	var archetype := str(weapon.get("archetype", ""))
	var open: bool = bool(meta.is_unlocked(weapon_id))
	if weapon_id == equipped_id:
		_row("  %s  ·  %s   [IN HAND]" % [weapon_name, archetype], GOOD, 30)
		return
	if open:
		_button("  %s  ·  %s" % [weapon_name, archetype], INK,
			_bind.bind(slot, weapon_id))
	else:
		var price: int = int(meta.unlock_cost_of(weapon_id))
		var affordable: bool = int(meta.keys) >= price
		_button("  %s  ·  %s   [LOCKED  ·  %d KEYS]" % [weapon_name, archetype, price],
			BRASS if affordable else LOCKED, _unlock_and_bind.bind(slot, weapon_id))


## The same transaction decides both a row's price and whether it can be worn.
func _unlock_and_bind(slot: String, weapon_id: String) -> void:
	_bind(slot, weapon_id)


## Re-check the field stand on every press: a panel left open after the body
## moved is not an armory. Guest purchases use the session's personal receipt.
func _bind(slot: String, weapon_id: String) -> void:
	var world = town.host if town != null else null
	var actor = world.controller.active_body() if world != null and world.controller != null else null
	var result := {"ok": false, "message": "Approach the field armorer."}
	if Weapons.slot_of(weapon_id) == slot and world != null and world.roguelite != null \
			and world.roguelite.at_field_armorer(actor):
		if world.warband.lent:
			var session = world.flow.session if world.flow != null else null
			if session != null and session.armory_use(actor, "field_armory_item:" + weapon_id):
				result = {"ok": true, "message": "Waiting for the host."}
		else:
			result = preload("res://scripts/warband/armory_quartermaster.gd").use(town, actor, weapon_id)
	_say(str(result.get("message", "")), bool(result.get("ok", false)))
	_refresh()


func _say(text: String, good: bool) -> void:
	_message.text = text
	_message.add_theme_color_override("font_color", GOOD if good else BLOOD)


## The body whose hands decide what can be equipped. The rack is opened from the
## square, so the controlled mercenary is the one the page works; a lent warband
## goes through the same state verbs and sends the equip to its host.
func _ability_context() -> Dictionary:
	var world = town.get("host") if town != null else null
	var warband = world.get("warband") if world != null else null
	if warband == null:
		return {}
	var controller = world.get("controller")
	var actor = controller.get("active_actor") if controller != null else null
	var merc := -1
	if controller != null and actor != null and controller.has_method("merc_of"):
		merc = int(controller.merc_of(actor))
	if merc <= 0:
		var ids: Array = warband.roster.ids()
		if not ids.is_empty():
			merc = int(ids[0])
	if merc <= 0:
		return {}
	var gear: Dictionary = warband.roster.equipped_of(merc)
	return {"warband": warband, "merc": merc,
		"name": str(warband.roster.name_of(merc)), "gear": gear}


func _ability_rows() -> void:
	var context := _ability_context()
	if context.is_empty():
		_row("No body stands on the rack ground.", MUTED, 28)
		return
	var warband = context["warband"]
	var merc := int(context["merc"])
	var gear: Dictionary = context["gear"]
	var book: Array = warband.ability_book(merc)
	var order := {"any": 0, "unarmed": 1, "bow": 2, "sword": 3, "two_hand": 4,
		"dagger": 5, "staff": 6, "shield": 7}
	book.sort_custom(func(a, b):
		var rank_a := int(order.get(str(a.get("type", "any")), 8))
		var rank_b := int(order.get(str(b.get("type", "any")), 8))
		if rank_a != rank_b:
			return rank_a < rank_b
		return str(a.get("name", "")) < str(b.get("name", "")))
	var equipped := 0
	for entry in book:
		if bool(entry.get("equipped", false)) and not bool(entry.get("automatic", false)):
			equipped += 1
	_row("BODY  ·  %s  ·  %s" % [str(context["name"]),
		_hand_summary(gear)], BRASS, 28)
	_row("%d / %d keys taken  ·  the five keys hold the family starters and these; medicine has its own two keys." % [
		equipped, AbilityRules.SLOT_COUNT], MUTED, 30)
	var index := AbilityIndex.counts()
	_row("%d active skills in this book  ·  %d ability upgrades live in the pool, not here." % [
		int(index.active), int(index.live_upgrade)], MUTED, 28)
	_row("An ABILITY chest stands three skills and keeps one; the first chest of "
		+ "every island is one. A skill is the run's: the island takes it back when "
		+ "the band leaves, and no key buys one.", MUTED, 28)
	var op: Array[String] = warband.run_skill_ids(merc)
	if op.is_empty():
		_row("No skill is open: nothing but the family starters, and the island holds "
			+ "the rest.", LOCKED, 28)
	for entry in book:
		var id := str(entry.get("id", ""))
		var definition := AbilityRules.by_id(id)
		var display := str(entry.get("name", id)).capitalize()
		var types: Variant = entry.get("types", [])
		var family := AbilityRules.family_labels(types if types is Array \
			else [str(entry.get("type", "any"))])
		var requirement := AbilityRules.requirement_label(definition)
		var description := str(entry.get("description", ""))
		if bool(entry.get("automatic", false)):
			var automatic := "STARTER" if AbilityRules.is_starter(id) else "UNARMED"
			if bool(entry.get("study", false)):
				automatic += "  ·  CHOSEN" if entry.equipped else "  ·  CHOOSE AT STARTER RITES"
			elif not bool(entry.get("fits", false)):
				# Combat tags are deliberately broader than study membership. Give
				# one real piece as an example, not a misleading "NEEDS SWORD".
				var example: Dictionary = State.ITEMS.get(AbilityRules.base_item_of(definition), {})
				if AbilityRules.is_valid_item_starter(example, id):
					automatic += "  ·  OTHER KIT (e.g. %s)" % example.name
				else:
					automatic += "  ·  NEEDS " + requirement
			var label := _row("  %s  ·  %s  ·  %s" % [display, family, automatic], MUTED, 28)
			label.tooltip_text = description
			continue
		if not bool(entry.get("open", false)):
			# No key price any more: a skill is opened by an ABILITY chest and is
			# the run's, so a row this run has not paid is a row the rack does not
			# sell and cannot set.
			var locked := _row("  %s  ·  %s   [NOT OPENED THIS RUN  ·  AN ABILITY CHEST PAYS IT]" % [
				display, family], LOCKED, 28)
			locked.tooltip_text = description
			continue
		if bool(entry.get("equipped", false)):
			var take_off := _button("  %s  ·  %s   [EQUIPPED%s]" % [display, family,
				"" if bool(entry.get("fits", false)) else "  ·  WAITING FOR " + requirement],
				GOOD, _toggle_ability.bind(merc, id))
			take_off.tooltip_text = description + "\nClick to take it off the bar."
			continue
		var fits := bool(entry.get("fits", false))
		var equip := _button("  %s  ·  %s   %s" % [display, family,
			"EQUIP" if fits else "[HOLD A %s]" % requirement], INK if fits else LOCKED,
			_toggle_ability.bind(merc, id), not fits)
		equip.tooltip_text = description


func _hand_summary(gear: Dictionary) -> String:
	var main := str(gear.get("main", ""))
	var off := str(gear.get("off", ""))
	var parts: Array[String] = []
	parts.append(str((State.ITEMS.get(main, {}) as Dictionary).get("name", "empty hand")) if main else "empty hand")
	if not off.is_empty():
		parts.append("off: %s" % str((State.ITEMS.get(off, {}) as Dictionary).get("name", off)))
	return "  +  ".join(PackedStringArray(parts))


func _toggle_ability(merc_id: int, ability_id: String) -> void:
	var context := _ability_context()
	if context.is_empty():
		return
	var result: Dictionary = context["warband"].toggle_ability(merc_id, ability_id)
	_message.text = str(result.get("message", ""))
	_message.add_theme_color_override("font_color",
		GOOD if bool(result.get("ok", false)) else BLOOD)
	_refresh()


func _portal_rows(meta) -> void:
	var context := _ability_context()
	var pair := _carried(context) if not context.is_empty() else {"ranged": "", "melee": ""}
	var ranged_def: Dictionary = Weapons.get_weapon(str(pair.get("ranged", "")))
	var melee_def: Dictionary = Weapons.get_weapon(str(pair.get("melee", "")))
	var route := TextureRect.new()
	route.name = "DepartureWoodcut"
	route.texture = ROUTE
	route.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	route.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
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
	_row("Your kit   /   %s   ·   %s" % [str(ranged_def.get("name", "No ranged weapon")),
		str(melee_def.get("name", "No melee weapon"))], INK, 32)
	_row("Clear the wave. Open your chest, then choose one of three gates. Defeat a boss every tenth floor to earn armory keys.", MUTED, 52)
	var record := "First expedition" if int(meta.runs) == 0 else "Best floor %d" % int(meta.best_level)
	_row("%s   ·   %d banked keys" % [record, int(meta.keys)], GOOD, 28)
	var world = town.get("host") if town != null else null
	var director = world.get("roguelite") if world != null else null
	var loading := director != null and bool(director.is_preparing())
	var busy := loading or (director != null and bool(director.is_running()))
	var depart := _button("Opening the gate…" if loading else "Enter the Briarwood", BRASS, _start_run, busy)
	depart.name = "Depart"
	depart.alignment = HORIZONTAL_ALIGNMENT_CENTER
	depart.theme_type_variation = &"PrimaryButton"
	depart.remove_theme_color_override("font_color")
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
