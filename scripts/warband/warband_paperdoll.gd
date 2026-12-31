class_name WarbandPaperdoll
extends CanvasLayer
## One inventory for the local player. Selection is presentation; only an explicit
## action sends an ownership transaction to the world.

signal changed

const Ink = preload("res://scripts/ui/inventory_style.gd")
const Shelves = preload("res://scripts/ui/inventory_shelves.gd")
const Details = preload("res://scripts/ui/inventory_detail.gd")
const Spellbook = preload("res://scripts/ui/spellbook_board.gd")
const Art = preload("res://scripts/ui/inventory_art.gd")
const Field = preload("res://assets/ui/inventory/field.png")
const Rules = preload("res://scripts/equipment_rules.gd")
const State = preload("res://scripts/player_state.gd")
const Contracts = preload("res://scripts/warband/warband_contracts.gd")
const Ability = preload("res://scripts/ability_rules.gd")
const Elements = preload("res://scripts/elements.gd")
const ItemCard = preload("res://scripts/warband/item_card.gd")
const Passive = preload("res://scripts/warband/skill_card.gd")
const Skills = preload("res://scripts/skills/skill_rules.gd")
const Combat = preload("res://scripts/combat.gd")
const SkillIcons = preload("res://scripts/skills/skill_icons.gd")
const GearStats = preload("res://scripts/roguelite/gear_stats.gd")
const GearCompare = preload("res://scripts/ui/gear_compare.gd")
const ArmorLoot = preload("res://scripts/roguelite/armor_loot.gd")
const LecternTree = preload("res://scripts/roguelite/lectern_tree.gd")
const DROP_HINT := "Right-click an owned item to drop it. Hold X near the drop to sell."
const VERBS := {"equip":"Equip", "equip_off":"Off Hand", "unequip":"Unequip", "drop":"Drop", "take":"Take", "take_all":"Take all"}

var selected_player := -1
var slot_rows := {}
var pack_rows := {}
var run_pack_rows := {}
var mod_rows := {}
var ability_rows := {}
var upgrade_rows := {}
var action_buttons := {}
var skill_bind_buttons := {}
var spellbook_board: Spellbook
var corpse_rows: Array[Dictionary] = []
var corpse_id := 0
var corpse_request: Callable
var inventory_request: Callable
var corpse_loot
var title_label: Label
var _warband
var _controller
var _director
var _shell: Control
var _column: VBoxContainer
var _shelves: Shelves
var _detail: Details
var _view_tabs: HBoxContainer
var _tab_inventory: Button
var _tab_spellbook: Button
var _view := "inventory"
var _unlocked_skill_count := 0
var _identity: Label
var _status: Label
var _hint: Label
var _row: HBoxContainer
var _selected := {}
var _snapshot: Array = []
var _corpse_ids: Array[String] = []
var _prefer := ""

func _ready() -> void:
	layer = 25
	hide()

func configure(warband, controller = null, director = null) -> void:
	_disconnect_sources()
	_warband = warband
	_controller = controller
	_director = director
	if is_instance_valid(_warband): _warband.changed.connect(refresh_if_open)
	if is_instance_valid(_director): _director.state_changed.connect(refresh_if_open)
	_snapshot.clear()
	refresh_if_open()

func _disconnect_sources() -> void:
	if is_instance_valid(_warband) and _warband.changed.is_connected(refresh_if_open): _warband.changed.disconnect(refresh_if_open)
	if is_instance_valid(_director) and _director.state_changed.is_connected(refresh_if_open): _director.state_changed.disconnect(refresh_if_open)

func _exit_tree() -> void:
	_disconnect_sources()

func _peer() -> int:
	return int(_controller.local_peer_id) if is_instance_valid(_controller) else 1

func is_open() -> bool:
	return visible and _shell != null

func is_spellbook_open() -> bool:
	return is_open() and not showing_corpse() and _view == "spellbook"

func open(player_id: int = -1) -> void:
	_build()
	clear_corpse(false)
	_view = "inventory"
	if is_instance_valid(_controller): player_id = _controller.player_for_peer(_peer())
	elif player_id < 0 and is_instance_valid(_warband): player_id = _warband.host_player_id
	selected_player = player_id
	_snapshot.clear()
	show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_status("")
	refresh()
	_shelves.focus_selection()

func open_spellbook(player_id: int = -1) -> void:
	_build()
	clear_corpse(false)
	_view = "spellbook"
	if is_instance_valid(_controller): player_id = _controller.player_for_peer(_peer())
	elif player_id < 0 and is_instance_valid(_warband): player_id = _warband.host_player_id
	selected_player = player_id
	_snapshot.clear()
	show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_status("")
	refresh()

func set_view(view: String) -> void:
	var next := "spellbook" if (view == "spellbook" and not showing_corpse()) else "inventory"
	if _view == next:
		_sync_view_tabs(_unlocked_skill_count)
		return
	_view = next
	_snapshot.clear()
	refresh()
	if _view == "inventory" and _shelves != null:
		_shelves.focus_selection()

func follow_controlled(player_id: int) -> void:
	if selected_player == player_id: return
	selected_player = player_id
	refresh_if_open()

func close() -> void:
	hide()
	clear_corpse(false)
	_snapshot.clear()

func refresh_if_open() -> void:
	if is_open(): refresh()

func refresh() -> void:
	if not is_open(): return
	if showing_corpse():
		refresh_corpse()
		return
	if not is_instance_valid(_warband) or not _warband.roster.has(selected_player): return
	var gear: Dictionary = _warband.roster.equipped_of(selected_player)
	var pack: Dictionary = _warband.pack_of(selected_player).counts()
	var body = _controller.body_for_peer(_peer()) if is_instance_valid(_controller) else null
	var run = _director.run_of_player(selected_player) if is_instance_valid(_director) else null
	var armor: Dictionary = run.armor if is_instance_valid(run) else {}
	var spares: Dictionary = run.packed_armor if is_instance_valid(run) else {}
	var weapon_piece: Dictionary = run.weapon_piece if is_instance_valid(run) else {}
	var off_weapon_piece: Dictionary = run.off_weapon_piece if is_instance_valid(run) else {}
	if is_instance_valid(run):
		gear.main = run.weapon_id if State.ITEMS.has(run.weapon_id) else ""
		if run.has_active_offhand() and State.ITEMS.has(run.off_weapon_id):
			gear.off = run.off_weapon_id
		elif not Rules.off_allowed(State.ITEMS.get(gear.main, {}), State.ITEMS.get(gear.off, {})):
			gear.off = ""
	for slot: String in armor: gear[slot] = armor[slot].item_id
	var name_of_owner := str(_warband.roster.name_of(selected_player))
	var in_town: bool = _warband.is_in_town(selected_player)
	var extra_skills: Dictionary = body.extra_skills.duplicate() if (is_instance_valid(body) and body.get("extra_skills") is Dictionary) else {}
	var unlocked_skills: Array[String] = []
	if is_instance_valid(run) and run.has_method("unlocked_active_skills"):
		unlocked_skills = run.unlocked_active_skills()
	var key := [_view, selected_player, name_of_owner, in_town, gear, pack, armor, spares, weapon_piece, off_weapon_piece, extra_skills, unlocked_skills, _warband.worn_copies]
	var skill_id: String = body.skill_id if is_instance_valid(body) else _warband.skill_for(selected_player)
	var skill_f_id: String = body.skill_f_id if is_instance_valid(body) else _warband.skill_for(selected_player, true)
	var skill_level := Skills.level(body)
	var interval: float = body.combat.skill_interval() if is_instance_valid(body) else Skills.cooldown(skill_id)
	var interval_f: float = body.combat.skill_interval(true) if is_instance_valid(body) else Skills.cooldown(skill_f_id)
	var price := ""
	if is_instance_valid(body) and body.rig.weapon != "none":
		price = "  ·  Stamina: " + String.num(Combat.skill_stamina(body), 2)
	key.append_array([skill_id, skill_f_id, skill_level, interval, interval_f, price])
	if is_instance_valid(body) and is_instance_valid(body.rig):
		key.append(Ability.primary_starter(body.rig))
		key.append(bool(body.rig.staff_active))
		key.append(str(body.rig.held_main_id))
	if is_instance_valid(run):
		key.append(run.ability_levels)
		key.append(run.ability_tiers)
		key.append(run.lectern_ranks)
		key.append(_director.level)
		key.append(run.engine.stacks)
	if key == _snapshot: return
	_snapshot = key.duplicate(true)
	_unlocked_skill_count = unlocked_skills.size()
	_sync_view_tabs(_unlocked_skill_count)
	_row.visible = _view == "inventory"
	spellbook_board.visible = _view == "spellbook"
	_identity.text = "%s  ·  %s" % [name_of_owner, "Town" if in_town else "Field"]
	if _view == "spellbook":
		title_label.text = "Spellbook"
		spellbook_board.populate(body, run)
		_hint.text = "Press U to toggle Spellbook anytime. Click spells to bind, drag between boxes to swap, or drag down / right-click to clear."
		return
	title_label.text = "Inventory"
	var groups := {"damage":[], "ability":[], "upgrade":[], "worn":[], "pack":[]}
	var bound_seen := {}
	var rmb_sk := str(extra_skills.get("rmb", ""))
	if rmb_sk.is_empty() and is_instance_valid(run) and is_instance_valid(body) and body.has_method("skill_for_slot"):
		rmb_sk = str(body.skill_for_slot("rmb"))
	if not rmb_sk.is_empty():
		var rmb_lv := int(run.effective_skill_level(rmb_sk)) if is_instance_valid(run) else skill_level
		var rmb_cd := float(run.effective_skill_cooldown(rmb_sk, maxi(1, rmb_lv))) if is_instance_valid(run) else Skills.cooldown(rmb_sk, maxi(1, rmb_lv))
		groups.ability.append(_skill_entry("RMB", "rmb", rmb_sk, maxi(1, rmb_lv), rmb_cd, price))
		bound_seen[rmb_sk] = true
	if not skill_id.is_empty():
		var f_lv := int(run.effective_skill_level(skill_id)) if is_instance_valid(run) else skill_level
		var f_cd := float(run.effective_skill_cooldown(skill_id, maxi(1, f_lv))) if is_instance_valid(run) else interval
		groups.ability.append(_skill_entry("F", "f", skill_id, maxi(1, f_lv), f_cd, price))
		bound_seen[skill_id] = true
	if not skill_f_id.is_empty():
		var g_lv := int(run.effective_skill_level(skill_f_id)) if is_instance_valid(run) else skill_level
		var g_cd := float(run.effective_skill_cooldown(skill_f_id, maxi(1, g_lv))) if is_instance_valid(run) else interval_f
		groups.ability.append(_skill_entry("G", "g", skill_f_id, maxi(1, g_lv), g_cd, price))
		bound_seen[skill_f_id] = true
	for extra_slot: String in ["1", "2", "3", "4"]:
		var esk := str(extra_skills.get(extra_slot, ""))
		if not esk.is_empty():
			var elv := int(run.effective_skill_level(esk)) if is_instance_valid(run) else skill_level
			var ecd := float(run.effective_skill_cooldown(esk, maxi(1, elv))) if is_instance_valid(run) else Skills.cooldown(esk, maxi(1, elv))
			groups.ability.append(_skill_entry(extra_slot, extra_slot, esk, maxi(1, elv), ecd, price))
			bound_seen[esk] = true
	if is_instance_valid(run):
		for sk: String in unlocked_skills:
			if bound_seen.has(sk):
				continue
			var slv := maxi(1, int(run.effective_skill_level(sk)))
			var scd := float(run.effective_skill_cooldown(sk, slv))
			var src_lbl: String = run.skill_source_label(sk) if run.has_method("skill_source_label") else "Spellbook"
			groups.ability.append(_spellbook_entry(sk, slv, scd, price, src_lbl))
	for data: Dictionary in Passive.carried(body):
		var source := str(data.source)
		data.key = data.id
		data.token = source + ":" + str(data.id)
		data.can_drop = is_instance_valid(run) and run.can_drop_upgrade(source, data.id)
		if data.can_drop: data.sale_tier = run.upgrade_rarity(source, data.id)
		if not data.can_drop and str(data.get("restriction", "")).is_empty():
			if data.rarity == "greed": data.restriction = "Bound for this run."
			elif source == "ability": data.restriction = "Granted by equipped gear."
		groups[data.group].append(data)
	var slots: Array[String] = []
	for code in Contracts.SLOT_ORDER: slots.append(Contracts.slot_id(code))
	if is_instance_valid(run): slots.append_array(GearStats.JEWELRY.keys())
	for slot in slots:
		var item_id := str(gear.get(slot, ""))
		var piece: Dictionary = {}
		if slot == GearStats.WEAPON_SLOT and is_instance_valid(run) \
				and not weapon_piece.is_empty() and str(weapon_piece.get("item_id", "")) == item_id:
			piece = weapon_piece
		elif slot == "off" and is_instance_valid(run) \
				and not off_weapon_piece.is_empty() and str(off_weapon_piece.get("item_id", "")) == item_id:
			piece = off_weapon_piece
		else:
			piece = armor.get(slot, {})
		var is_run_rolled := not piece.is_empty() and (not bool(piece.get("starter", false)) or GearStats.explicit_mod_count(piece) > 0) \
			and ((slot != GearStats.WEAPON_SLOT and slot != "off") or not str(piece.get("uid", "")).is_empty())
		var source := "run_worn" if is_run_rolled else "worn"
		var data := _gear_entry(item_id, piece, source, slot)
		data.caption = Rules.slot_label(slot)
		data.expected = str(piece.get("uid", item_id)) if source == "run_worn" else item_id
		var is_only_starter_main: bool = slot == "main" and bool(piece.get("starter", false)) \
			and _warband.is_armory_issue(selected_player, slot) \
			and (not is_instance_valid(run) or run.off_weapon_piece.is_empty() or not bool(run.is_one_hand_melee_id(run.off_weapon_id)))
		data.can_unequip = not item_id.is_empty() and not Rules.bare_garment(item_id) and (not in_town or slot == "off") and not is_only_starter_main
		data.can_drop = data.can_unequip and (source == "run_worn" or not _warband.is_armory_issue(selected_player, slot))
		if is_only_starter_main: data.restriction = "Starting weapon. Equip or buy another weapon to stash or off-hand it."
		elif data.can_unequip and not data.can_drop: data.restriction = "Armory issue. Unequipping returns it to the armory."
		elif in_town and slot == "main" and not item_id.is_empty(): data.restriction = "Starting weapon. Armory issues cannot be dropped."
		groups.worn.append(data)
	var ids := pack.keys()
	ids.sort()
	for id: String in ids:
		var data := _gear_entry(id, {}, "pack", id, int(pack[id]))
		_offer_equip(data, gear, armor, weapon_piece, run)
		groups.pack.append(data)
	for uid: String in spares:
		var piece: Dictionary = spares[uid]
		var data := _gear_entry(str(piece.item_id), piece, "run_pack", uid)
		_offer_equip(data, gear, armor, weapon_piece, run)
		groups.pack.append(data)
	var prefer := _prefer if not _prefer.is_empty() else "worn:main"
	_prefer = ""
	_shelves.display(groups, false, prefer)
	_index_tiles()

func _skill_entry(binding: String, slot_key: String, id: String, level: int, interval: float, price: String) -> Dictionary:
	return {"source":"skill", "token":"skill:" + binding, "id":id, "bound_slot":slot_key,
		"name":Skills.title(id), "icon":SkillIcons.icon(id), "badge":binding, "rarity":"legendary",
		"kind":"[%s] Equipped skill" % binding, "level":level, "detail":Skills.description(id),
		"stats":"Cooldown: %ss%s\n%s" % [String.num(interval, 2), price, Skills.growth(id)],
		"restriction":"Reorganize hotbar boxes anytime in your Spellbook (U) or below."}

func _spellbook_entry(id: String, level: int, interval: float, price: String, source_tag: String) -> Dictionary:
	return {"source":"skill", "token":"spellbook:" + id, "id":id, "bound_slot":"",
		"name":Skills.title(id), "icon":SkillIcons.icon(id), "badge":"BOOK", "rarity":"ability",
		"kind":"Spellbook · %s" % source_tag, "level":level, "detail":Skills.description(id),
		"stats":"Cooldown: %ss%s\n%s" % [String.num(interval, 2), price, Skills.growth(id)],
		"restriction":"Not on your hotbar yet. Assign a slot below or open Spellbook (U)."}

func _offer_equip(data: Dictionary, gear: Dictionary, armor: Dictionary, weapon_piece: Dictionary = {}, run = null) -> void:
	data.can_drop = true
	var slot := str(data.slot)
	if slot.is_empty(): return
	var item: Dictionary = State.ITEMS[data.id]
	if data.source == "pack" and item.category == "1h" and Rules.off_allowed(State.ITEMS.get(gear.main, {}), item):
		if gear.off != data.id or _warband.is_armory_issue(selected_player, "off"):
			data.expected_off = gear.off
			if gear.off != "": data.stats = _line(data.stats, "Off Hand replaces: " + _item_name(gear.off))
	elif data.source == "run_pack" and item.category == "1h" and is_instance_valid(run) and run.can_dual_wield() \
			and Rules.off_allowed(State.ITEMS.get(gear.main, {}), item):
		var cur_off_piece: Dictionary = run.off_weapon_piece
		data.expected_off = str(cur_off_piece.get("uid", gear.off))
		if not cur_off_piece.is_empty():
			data.stats = _line(data.stats, "Off Hand replaces: " + GearStats.display_name(cur_off_piece))
		elif gear.off != "":
			data.stats = _line(data.stats, "Off Hand replaces: " + _item_name(gear.off))
	var worn := str(gear.get(slot, ""))
	var current: Dictionary = {}
	if slot == GearStats.WEAPON_SLOT and not weapon_piece.is_empty():
		current = weapon_piece
	elif slot == GearStats.SHIELD_SLOT and is_instance_valid(run) and not run.off_weapon_piece.is_empty():
		current = run.off_weapon_piece
	else:
		current = armor.get(slot, {})
	data["compare"] = GearCompare.build(str(data.id), data.get("piece", {}), worn, current)
	if slot == "off" and not Rules.off_allowed(State.ITEMS.get(gear.main, {}), item):
		data.restriction = "Requires a free off hand."
		return
	if worn == data.id and data.source == "pack" and current.is_empty() and not _warband.is_armory_issue(selected_player, slot): return
	data.can_equip = true
	data.expected = str(current.get("uid", worn))
	if worn.is_empty() or Rules.bare_garment(worn): return
	data.replace = true
	var label := "Main Hand replaces: " if data.has("expected_off") else "Replaces: "
	data.stats = _line(data.stats, label + (GearStats.display_name(current) if not current.is_empty() else _item_name(worn)))
	if not current.is_empty():
		data.stats = _line(data.stats, "  ·  ".join(GearStats.lines(current.get("stats", {}), current)))

func _gear_entry(id: String, piece: Dictionary, source: String, key: String, count: int = 1) -> Dictionary:
	var slot := key if source in ["worn", "run_worn"] else ""
	if id.is_empty():
		return {"id":"", "source":source, "key":key, "token":source + ":" + key, "name":Rules.slot_label(slot),
			"kind":"Equipment slot", "detail":"Nothing equipped.", "rarity":"gear", "slot":slot}
	var item: Dictionary = State.ITEMS[id]
	if slot.is_empty(): slot = str(piece.slot) if not piece.is_empty() else Rules.auto_slot(item, {})
	var words := str(item.get("summary", ""))
	var extra := str(item.get("detail", ""))
	if not extra.is_empty() and extra != words: words = _line(words, extra)
	if not piece.is_empty() and not str(piece.get("flavor", "")).is_empty():
		words = _line(words, "\"%s\"" % str(piece.flavor))
	if item.get("category") == "bow":
		words = _line(words, "Basic shots deal Physical damage. Bleed requires bleed upgrades or skills.")
	elif item.get("category") == "staff":
		words = _line(words, "Basic staff hits deal Physical damage. Bleed requires bleed upgrades or skills.")
	elif item.get("category") in ["1h", "2h"]:
		words = _line(words, Elements.summary(Elements.PHYSICAL) + " Skills use their own element.")
	var facts := PackedStringArray()
	for fact: Dictionary in ItemCard.detail_rows(id, item, piece): facts.append("%s: %s" % [str(fact.label).capitalize(), fact.value])
	if count > 1: facts.append("Quantity: %d" % count)
	var name_of_piece := GearStats.display_name(piece) if not piece.is_empty() else _item_name(id)
	var piece_rarity := ArmorLoot.rarity_of(piece) if not piece.is_empty() else ""
	var display_rarity := piece_rarity if not piece_rarity.is_empty() and piece_rarity != "common" else "gear"
	var up_lv := GearStats.upgrade_level(piece) if not piece.is_empty() else 0
	var badge := str(count) if count > 1 else ("+%d" % up_lv if up_lv > 0 else (str(piece.get("level", "")) if not piece.is_empty() else ""))
	var data := {"id":id, "name":name_of_piece, "source":source, "key":key, "token":source + ":" + key, "slot":slot,
		"icon":Art.item_icon(id), "kind":ItemCard.type_line(id, item).capitalize(), "rarity":display_rarity, "count":count,
		"level":int(piece.get("level", 0)), "slot_caption":true, "piece":piece, "detail":words, "stats":"\n".join(facts),
		"badge":badge}
	data.sale_tier = ArmorLoot.rarity_of(piece)
	if not piece.is_empty():
		var rolled_lines := GearStats.lines(piece.get("stats", {}), piece)
		if not rolled_lines.is_empty():
			data.status = "\n".join(rolled_lines)
		data.tint = Ink.accent(display_rarity)
		if source in ["run_worn", "run_pack"]:
			data.restriction = "Run gear. Lasts until this expedition ends."
	elif source in ["worn", "pack"] and not Rules.bare_garment(id): data.restriction = "Field gear. Not kept in town."
	return data

func _index_tiles() -> void:
	slot_rows.clear()
	pack_rows.clear()
	run_pack_rows.clear()
	ability_rows.clear()
	mod_rows.clear()
	upgrade_rows.clear()
	corpse_rows.clear()
	for tile in _shelves.cells.values():
		var data: Dictionary = tile.entry
		match str(data.source):
			"pack": pack_rows[data.key] = tile
			"run_pack": run_pack_rows[data.key] = tile
			"worn", "run_worn": slot_rows[data.key] = {"item_id":data.id, "button":tile, "run_piece":data.get("piece", {})}
			"ability":
				ability_rows[data.id] = tile
				upgrade_rows[data.id] = tile
			"mod":
				mod_rows[data.id] = tile
				upgrade_rows[data.id] = tile
			"corpse": corpse_rows.append({"item_id":data.id, "name":data.name, "count":data.count, "value":int(State.ITEMS[data.id].get("price", 0)) * int(data.count), "button":tile})

func _inspect(data: Dictionary) -> void:
	_selected = data
	_detail.present(data)
	action_buttons.equip.text = "Replace" if data.get("replace", false) else "Equip"
	action_buttons.equip_off.visible = data.has("expected_off")
	if action_buttons.equip_off.visible: action_buttons.equip.text = "Main Hand"
	action_buttons.equip.visible = data.get("can_equip", false)
	action_buttons.unequip.visible = data.get("can_unequip", false)
	action_buttons.drop.visible = data.get("can_drop", false)
	var can_rebind_skill: bool = data.get("source") == "skill" and is_instance_valid(_director) and _director.is_running()
	var bound_slot := str(data.get("bound_slot", ""))
	for slot_key: String in LecternTree.HOTKEYS:
		var sbtn: Button = skill_bind_buttons[slot_key]
		sbtn.visible = can_rebind_skill
		sbtn.button_pressed = can_rebind_skill and bound_slot == slot_key
	(skill_bind_buttons["clear"] as Button).visible = can_rebind_skill and not bound_slot.is_empty()
	(skill_bind_buttons["spellbook"] as Button).visible = can_rebind_skill
	_hint.text = DROP_HINT
	if data.get("source") == "skill":
		if bound_slot.is_empty():
			_hint.text = "%s is stored in your Spellbook. Click a hotbar slot below or open Spellbook (U)." % data.name
		else:
			_hint.text = "Press %s to use %s." % [data.badge, data.name]
	if action_buttons.drop.visible and is_instance_valid(_director):
		_hint.text = "Right-click to drop. Hold X near the drop to sell for %d gold (%s)." % [
			_director.sale_price(data.sale_tier), str(data.sale_tier).capitalize()]
	action_buttons.take.visible = data.get("source") == "corpse"
	action_buttons.take_all.visible = action_buttons.take.visible
	_detail.actions.visible = action_buttons.equip.visible or action_buttons.equip_off.visible or action_buttons.unequip.visible or action_buttons.drop.visible or action_buttons.take.visible or can_rebind_skill

func _bind_skill(slot_key: String, skill_id: String) -> void:
	if is_instance_valid(_director) and _director.is_running():
		var res: Dictionary = _director.lectern_bind(_peer(), slot_key, skill_id)
		set_status(str(res.get("message", "")))
		if bool(res.get("ok", false)):
			if _view == "inventory":
				_prefer = ("skill:" + str(LecternTree.HOTKEY_LABELS[slot_key])) if not skill_id.is_empty() else ""
			_snapshot.clear()
			changed.emit()
			refresh()
		return
	var body = _controller.body_for_peer(_peer()) if is_instance_valid(_controller) else null
	if is_instance_valid(body) and body.has_method("swap_or_bind_skill_slot"):
		body.swap_or_bind_skill_slot(slot_key, skill_id)
		_snapshot.clear()
		changed.emit()
		refresh()

func _bind_selected_skill(slot_key: String) -> void:
	if _selected.get("source") != "skill": return
	var sk := str(_selected.get("id", ""))
	if sk.is_empty(): return
	if str(_selected.get("bound_slot", "")) == slot_key:
		_bind_skill(slot_key, "")
	else:
		_bind_skill(slot_key, sk)

func _clear_selected_skill() -> void:
	if _selected.get("source") != "skill": return
	var bound_slot := str(_selected.get("bound_slot", ""))
	if not bound_slot.is_empty():
		_bind_skill(bound_slot, "")

func _sync_view_tabs(unlocked_count: int) -> void:
	if _view_tabs == null: return
	_view_tabs.visible = not showing_corpse()
	if not _view_tabs.visible: return
	_tab_inventory.set_pressed_no_signal(_view == "inventory")
	_tab_spellbook.set_pressed_no_signal(_view == "spellbook")
	_tab_spellbook.text = "SPELLBOOK (%d)" % unlocked_count if unlocked_count > 0 else "SPELLBOOK"

func _drop_tile(data: Dictionary) -> void:
	if not data.get("can_drop", false): return
	_inspect(data)
	_perform("drop")

func _perform(verb: String) -> void:
	if _selected.is_empty() or not action_buttons[verb].is_visible_in_tree(): return
	if verb == "take":
		take_piece(_selected.key)
		return
	if verb == "take_all":
		take_all()
		return
	if not inventory_request.is_valid(): return
	var data := _selected
	if verb == "equip": _prefer = ("run_worn:" if data.source == "run_pack" else "worn:") + str(data.slot)
	elif verb == "equip_off": _prefer = "run_worn:off" if data.source == "run_pack" else "worn:off"
	elif verb == "unequip": _prefer = "run_pack:" + str(data.expected) if data.source == "run_worn" else "pack:" + str(data.id)
	var expected := str(data.expected_off) if verb == "equip_off" else str(data.get("expected", ""))
	var result: Dictionary = inventory_request.call(verb, str(data.source), str(data.key), expected)
	set_status(str(result.get("message", "")))
	if result.get("ok", false) and not result.get("pending", false):
		changed.emit()
		refresh()
	if not result.get("pending", false): _prefer = ""
	if get_viewport().gui_get_focus_owner() == null: _shelves.focus_selection()

func show_corpse(id: int, ids: Array[String]) -> void:
	_build()
	_view = "inventory"
	corpse_id = id
	_corpse_ids = ids.duplicate()
	_snapshot.clear()
	show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_status("")
	refresh_corpse()
	_shelves.focus_selection()

func clear_corpse(repaint := true) -> void:
	if not showing_corpse(): return
	corpse_id = 0
	_corpse_ids.clear()
	corpse_rows.clear()
	_snapshot.clear()
	if repaint: refresh_if_open()

func showing_corpse() -> bool:
	return corpse_id != 0

func refresh_corpse() -> void:
	if not showing_corpse(): return
	if _view_tabs != null: _view_tabs.hide()
	if _row != null: _row.show()
	if spellbook_board != null: spellbook_board.hide()
	if is_instance_valid(corpse_loot): _corpse_ids = corpse_loot.corpse_items(corpse_id)
	var label := str(corpse_loot.corpse_label(corpse_id)) if is_instance_valid(corpse_loot) else ""
	title_label.text = "Corpse loot"
	_identity.text = label
	var key := [corpse_id, _corpse_ids, label]
	if key == _snapshot: return
	_snapshot = key.duplicate(true)
	var counts := {}
	for id: String in _corpse_ids: counts[id] = int(counts.get(id, 0)) + 1
	var run = _director.run_of_player(selected_player) if is_instance_valid(_director) else null
	var items: Array[Dictionary] = []
	for id: String in counts:
		var entry := _gear_entry(id, {}, "corpse", id, int(counts[id]))
		var cmp := GearCompare.for_actor(id, {}, run, _warband, selected_player)
		if not cmp.is_empty():
			entry["compare"] = cmp
		items.append(entry)
	_shelves.display({"pack":items}, true)
	_index_tiles()

func take_piece(id: String) -> Dictionary:
	if not showing_corpse() or not _corpse_ids.has(id): return {"ok":false}
	if corpse_request.is_valid():
		return corpse_request.call(corpse_id, id, false)
	if not is_instance_valid(corpse_loot): return {"ok":false}
	var result: Dictionary = corpse_loot.take_from_corpse(corpse_id, id, _peer())
	set_status(str(result.get("message", "")))
	refresh_corpse()
	if result.get("ok", false): changed.emit()
	return result

func take_all() -> Dictionary:
	if not showing_corpse(): return {"ok":false, "count":0}
	if corpse_request.is_valid():
		return corpse_request.call(corpse_id, "", true)
	if not is_instance_valid(corpse_loot): return {"ok":false, "count":0}
	var result: Dictionary = corpse_loot.take_all_from_corpse(corpse_id, _peer())
	refresh_corpse()
	if int(result.count) > 0:
		set_status("Collected %d pieces." % result.count)
		changed.emit()
	return result

func set_status(message: String) -> void:
	if _status != null:
		_status.text = message

func status_text() -> String:
	return _status.text if _status != null else ""

func _build() -> void:
	if _shell != null: return
	_shell = Control.new()
	_shell.name = "Inventory"
	_shell.theme = Ink.theme()
	add_child(_shell)
	_shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var field := TextureRect.new()
	field.texture = Field
	field.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	field.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	field.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shell.add_child(field)
	field.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_column = VBoxContainer.new()
	_column.add_theme_constant_override("separation", 12)
	_shell.add_child(_column)
	_column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 18)
	_column.add_child(header)
	title_label = Label.new()
	Ink.heading(title_label, 39)
	header.add_child(title_label)
	_identity = Label.new()
	_identity.add_theme_color_override("font_color", Ink.SECONDARY)
	_identity.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_identity.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_identity)
	_view_tabs = HBoxContainer.new()
	_view_tabs.name = "ViewTabs"
	_view_tabs.add_theme_constant_override("separation", 6)
	_view_tabs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_view_tabs)
	_tab_inventory = Button.new()
	_tab_inventory.name = "TabInventory"
	_tab_inventory.text = "INVENTORY"
	_tab_inventory.toggle_mode = true
	_tab_inventory.button_pressed = true
	_tab_inventory.custom_minimum_size = Vector2(118, 34)
	_tab_inventory.add_theme_font_size_override("font_size", 15)
	_tab_inventory.pressed.connect(set_view.bind("inventory"))
	_view_tabs.add_child(_tab_inventory)
	_tab_spellbook = Button.new()
	_tab_spellbook.name = "TabSpellbook"
	_tab_spellbook.text = "SPELLBOOK"
	_tab_spellbook.toggle_mode = true
	_tab_spellbook.custom_minimum_size = Vector2(154, 34)
	_tab_spellbook.add_theme_font_size_override("font_size", 15)
	_tab_spellbook.tooltip_text = "Organize your hotbar and equip skills from your Spellbook (shortcut: U)."
	_tab_spellbook.pressed.connect(set_view.bind("spellbook"))
	_view_tabs.add_child(_tab_spellbook)
	_status = Label.new()
	_status.add_theme_color_override("font_color", Ink.SELECT)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status.autowrap_mode = TextServer.AUTOWRAP_OFF
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header.add_child(_status)
	var close_button := Button.new()
	close_button.text = "×"
	close_button.accessibility_name = "Close inventory"
	close_button.tooltip_text = "Close inventory"
	close_button.custom_minimum_size = Vector2(40, 36)
	close_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	close_button.pressed.connect(close)
	header.add_child(close_button)
	_row = HBoxContainer.new()
	_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_column.add_child(_row)
	_shelves = Shelves.new()
	_row.add_child(_shelves)
	_detail = Details.new()
	_detail.size_flags_horizontal = Control.SIZE_FILL
	_row.add_child(_detail)
	for verb: String in VERBS:
		var button := Button.new()
		button.text = VERBS[verb]
		button.hide()
		_detail.actions.add_child(button)
		button.pressed.connect(_perform.bind(verb))
		action_buttons[verb] = button
	for slot_key: String in LecternTree.HOTKEYS:
		var sbtn := Button.new()
		sbtn.name = "BindSlot_" + slot_key
		sbtn.text = str(LecternTree.HOTKEY_LABELS[slot_key])
		sbtn.toggle_mode = true
		sbtn.custom_minimum_size = Vector2(46 if slot_key == "rmb" else 34, 30)
		sbtn.add_theme_font_size_override("font_size", 13)
		sbtn.tooltip_text = "Bind or unbind this skill on [%s]" % str(LecternTree.HOTKEY_LABELS[slot_key])
		sbtn.hide()
		_detail.actions.add_child(sbtn)
		sbtn.pressed.connect(_bind_selected_skill.bind(slot_key))
		skill_bind_buttons[slot_key] = sbtn
	var clear_btn := Button.new()
	clear_btn.name = "BindSlotClear"
	clear_btn.text = "Clear"
	clear_btn.add_theme_font_size_override("font_size", 13)
	clear_btn.hide()
	_detail.actions.add_child(clear_btn)
	clear_btn.pressed.connect(_clear_selected_skill)
	skill_bind_buttons["clear"] = clear_btn
	var book_btn := Button.new()
	book_btn.name = "OpenSpellbook"
	book_btn.text = "Spellbook (U)"
	book_btn.add_theme_font_size_override("font_size", 13)
	book_btn.hide()
	_detail.actions.add_child(book_btn)
	book_btn.pressed.connect(set_view.bind("spellbook"))
	skill_bind_buttons["spellbook"] = book_btn
	spellbook_board = Spellbook.new()
	spellbook_board.hide()
	spellbook_board.bind_requested.connect(_bind_skill)
	_column.add_child(spellbook_board)
	_hint = Label.new()
	_hint.text = DROP_HINT
	_hint.add_theme_font_size_override("font_size", 13)
	_hint.add_theme_color_override("font_color", Ink.SECONDARY)
	_hint.autowrap_mode = TextServer.AUTOWRAP_OFF
	_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_column.add_child(_hint)
	_shelves.inspected.connect(_inspect)
	_shelves.inspect_controls_requested.connect(_detail.focus_controls)
	_shelves.drop_requested.connect(_drop_tile)
	_shell.resized.connect(_fit_contents)
	_fit_contents()

func _fit_contents() -> void:
	var screen := _shell.size
	var mx := floorf(maxf((screen.x - 1344.0) * 0.5, clampf(screen.x * 0.043, 10.0, 54.0)))
	var my := floorf(clampf(screen.y * 0.033, 8.0, 35.0))
	var width := screen.x - 2.0 * mx
	var gap := clampi(roundi(width * 0.025), 12, 32)
	var compact := screen.y < 620.0
	var detail_px := clampi(roundi(width * (0.55 if compact else 0.40)), 244, 510)
	_detail.set_compact(compact)
	if spellbook_board != null:
		spellbook_board.set_compact(compact)
	if _tab_inventory != null:
		_tab_inventory.add_theme_font_size_override("font_size", 13 if compact else 15)
		_tab_inventory.custom_minimum_size = Vector2(96 if compact else 118, 28 if compact else 34)
	if _tab_spellbook != null:
		_tab_spellbook.add_theme_font_size_override("font_size", 13 if compact else 15)
		_tab_spellbook.custom_minimum_size = Vector2(126 if compact else 154, 28 if compact else 34)
	title_label.add_theme_font_size_override("font_size", 29 if compact else 39)
	_column.add_theme_constant_override("separation", 7 if compact else 12)
	var room := maxi(1, floori(width - detail_px - gap - 12))
	var columns := clampi(floori(float(room + Shelves.GAP) / (64 + Shelves.GAP)), 1, 9)
	var edge := clampi(floori(float(room - (columns - 1) * Shelves.GAP) / columns), 25, 88)
	_shelves.set_metrics(edge, columns)
	_detail.custom_minimum_size.x = detail_px
	_row.add_theme_constant_override("separation", gap)
	_column.offset_left = mx
	_column.offset_right = -mx
	_column.offset_top = my
	_column.offset_bottom = -my

static func _line(first: String, second: String) -> String:
	return second if first.is_empty() else first + "\n" + second

static func _item_name(id: String) -> String:
	return str(State.ITEMS.get(id, {}).get("name", id))
