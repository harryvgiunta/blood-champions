class_name GearCompare
extends RefCounted
## Unified "compare highlighted gear vs currently wearing" engine and UI widgets.
## Used by Peddler Shop, Reward Chest Draft, Ground Loot HUD, Town Armory stands,
## Inventory / Corpse Paperdoll, and Item Hover Cards.

const State = preload("res://scripts/player_state.gd")
const ArmorData = preload("res://scripts/armor_data.gd")
const GearStats = preload("res://scripts/roguelite/gear_stats.gd")
const ArmorLoot = preload("res://scripts/roguelite/armor_loot.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const Rules = preload("res://scripts/equipment_rules.gd")
const TrinketStats = preload("res://scripts/trinket_stats.gd")
const ItemPassives = preload("res://scripts/item_passives.gd")
const Ledger = preload("res://scripts/ui/ledger_theme.gd")

const UP_COLOR := Color("7fe89e")
const DOWN_COLOR := Color("f07a72")
const NEUTRAL_COLOR := Color("8cd8ff")
const INK := Color(0.95, 0.91, 0.83)
const MUTED := Color(0.75, 0.69, 0.59)
const BRASS := Color(0.84, 0.70, 0.42)
const RULE := Color(0.36, 0.30, 0.22, 0.85)


## Returns the equipment slot for an item/piece, or "" if it is not equippable gear.
static func slot_of(item_id: String, piece: Dictionary = {}) -> String:
	var p_slot := str(piece.get("slot", ""))
	if p_slot == "weapon":
		return GearStats.WEAPON_SLOT
	if not p_slot.is_empty():
		return p_slot
	var item: Dictionary = State.ITEMS.get(item_id, {})
	if item.is_empty():
		return ""
	match str(item.get("category", "")):
		"armor", "jewelry":
			return str(item.get("slot", ""))
		"bow", "2h", "staff", "1h":
			return GearStats.WEAPON_SLOT
		"shield", "focus":
			return "off"
	return ""


## Resolves what the player is currently wearing in `slot` across run & town states.
static func equipped_for_slot(slot: String, runner, warband, player_id: int) -> Dictionary:
	if slot.is_empty():
		return {"item_id": "", "piece": {}}
	if is_instance_valid(runner):
		if slot == GearStats.WEAPON_SLOT:
			var wp: Dictionary = runner.ensure_weapon_piece() if runner.has_method("ensure_weapon_piece") else runner.get("weapon_piece")
			var wid := str(wp.get("item_id", runner.get("weapon_id")))
			return {"item_id": wid, "piece": wp if wp is Dictionary else {}}
		if slot == GearStats.SHIELD_SLOT:
			var op: Variant = runner.get("off_weapon_piece")
			if op is Dictionary and not (op as Dictionary).is_empty():
				return {"item_id": str((op as Dictionary).get("item_id", "")), "piece": op}
			return {"item_id": "", "piece": {}}
		var run_armor: Variant = runner.get("armor")
		if run_armor is Dictionary and (run_armor as Dictionary).has(slot):
			var ap: Dictionary = (run_armor as Dictionary)[slot]
			return {"item_id": str(ap.get("item_id", "")), "piece": ap}
	if is_instance_valid(warband) and warband.roster != null and player_id > 0 and warband.roster.has(player_id):
		var eq: Dictionary = warband.roster.equipped_of(player_id)
		var wid := str(eq.get(slot, ""))
		if wid.is_empty() or Rules.bare_garment(wid):
			return {"item_id": "", "piece": {}}
		return {"item_id": wid, "piece": {}}
	return {"item_id": "", "piece": {}}


static func for_actor(cand_id: String, cand_piece: Dictionary, runner, warband, player_id: int) -> Dictionary:
	var slot := slot_of(cand_id, cand_piece)
	if slot.is_empty():
		return {}
	var worn := equipped_for_slot(slot, runner, warband, player_id)
	return build(cand_id, cand_piece, str(worn.item_id), worn.piece as Dictionary)


static func build(cand_id: String, cand_piece: Dictionary, worn_id: String, worn_piece: Dictionary) -> Dictionary:
	var slot := slot_of(cand_id, cand_piece)
	if slot.is_empty():
		return {}
	var worn_clean_id := "" if (worn_id.is_empty() or (worn_piece.is_empty() and Rules.bare_garment(worn_id))) else worn_id
	var worn_empty := worn_clean_id.is_empty() and worn_piece.is_empty()
	var same_item := false
	if not worn_empty:
		var c_uid := str(cand_piece.get("uid", ""))
		var w_uid := str(worn_piece.get("uid", ""))
		if not c_uid.is_empty() and c_uid == w_uid:
			same_item = true
		elif cand_piece.is_empty() and worn_piece.is_empty() and cand_id == worn_clean_id:
			same_item = true

	var cand_info := _describe_piece(cand_id, cand_piece, slot)
	var worn_info := _describe_piece(worn_clean_id, worn_piece, slot) if not worn_empty else {
		"name": "Nothing Equipped",
		"rarity": "common",
		"meta": Rules.slot_label(slot).to_upper() + "  ·  EMPTY SLOT",
		"lines": PackedStringArray(),
	}

	var deltas: Array[Dictionary] = []
	if not same_item:
		_collect_deltas(deltas, slot, cand_id, cand_piece, worn_clean_id, worn_piece, worn_empty)

	return {
		"slot": slot,
		"slot_label": Rules.slot_label(slot),
		"same_item": same_item,
		"worn_empty": worn_empty,
		"cand_id": cand_id,
		"cand_name": str(cand_info.name),
		"cand_rarity": str(cand_info.rarity),
		"cand_meta": str(cand_info.meta),
		"cand_lines": cand_info.lines,
		"worn_id": worn_clean_id,
		"worn_name": str(worn_info.name),
		"worn_rarity": str(worn_info.rarity),
		"worn_meta": str(worn_info.meta),
		"worn_lines": worn_info.lines,
		"deltas": deltas,
		"key": "%s|%s|%s|%s|%s|%d|%s|%d" % [
			cand_id, str(cand_piece.get("uid", "")),
			worn_clean_id, str(worn_piece.get("uid", "")),
			str(cand_piece.get("rarity", "")), GearStats.explicit_mod_count(cand_piece),
			str(worn_piece.get("rarity", "")), GearStats.explicit_mod_count(worn_piece)],
	}


static func _describe_piece(item_id: String, piece: Dictionary, slot: String) -> Dictionary:
	var item: Dictionary = State.ITEMS.get(item_id, {})
	var is_wep := slot == GearStats.WEAPON_SLOT
	var rarity := GearStats.normalize_rarity(str(piece.get("rarity", GearStats.RARITY_NORMAL))) if not piece.is_empty() else GearStats.RARITY_NORMAL
	var display := GearStats.display_name(piece) if not piece.is_empty() else str(item.get("name", item_id))
	var meta_parts := PackedStringArray()
	if not piece.is_empty():
		meta_parts.append(GearStats.rarity_label(rarity).to_upper())
	meta_parts.append(GearStats.archetype_label(item_id) if is_wep else Rules.slot_label(slot).to_upper())
	var ilvl := int(piece.get("ilvl", piece.get("level", 0)))
	if ilvl > 0:
		meta_parts.append("iLvl %d" % ilvl)
	if not piece.is_empty() and rarity != GearStats.RARITY_UNIQUE:
		meta_parts.append("%d mods" % GearStats.explicit_mod_count(piece))
	var lines := PackedStringArray()
	if is_wep:
		var phys_line := GearStats.weapon_phys_line(item_id, piece)
		if not phys_line.is_empty():
			lines.append(phys_line)
	elif slot in ArmorData.SLOTS:
		var s_idx := int(item.get("set", piece.get("set", ArmorData.NONE)))
		var g := ArmorData.reduction_for(s_idx, slot) * 100.0
		if g > 0.0:
			lines.append("%s%% %s guard" % [String.num(g, 1), "head" if slot == "head" else "body"])
	if not piece.is_empty():
		for ln in GearStats.lines(piece.get("stats", {}), piece):
			lines.append(ln)
	elif not item.is_empty():
		var swung := ItemPassives.class_of(item)
		if not swung.is_empty():
			for row: Dictionary in ItemPassives.effect_rows(swung):
				lines.append("%s: %s" % [str(row.get("label", "")).capitalize(), str(row.get("value", ""))])
		if str(item.get("category", "")) in ["jewelry", "focus"]:
			for row: Dictionary in TrinketStats.effect_rows(item_id):
				lines.append("%s: %s" % [str(row.get("label", "")).capitalize(), str(row.get("value", ""))])
	return {"name": display, "rarity": rarity, "meta": "  ·  ".join(meta_parts), "lines": lines}


static func _collect_deltas(deltas: Array[Dictionary], slot: String,
		cand_id: String, cand_piece: Dictionary,
		worn_id: String, worn_piece: Dictionary, worn_empty: bool) -> void:
	# 1. Weapon base damage & archetype pivot
	if slot == GearStats.WEAPON_SLOT:
		var c_arch := GearStats.archetype_label(cand_id)
		var w_arch := GearStats.archetype_label(worn_id) if not worn_empty else ""
		if not w_arch.is_empty() and c_arch != w_arch:
			deltas.append({"text": "⇄ %s -> %s" % [w_arch, c_arch], "good": 0})
		var c_dmg := GearStats.weapon_phys_damage(cand_id, cand_piece)
		var w_dmg := {} if worn_empty else GearStats.weapon_phys_damage(worn_id, worn_piece)
		var c_eff := float(c_dmg.get("effective", 0.0))
		var w_eff := float(w_dmg.get("effective", 0.0))
		var dd := c_eff - w_eff
		if absf(dd) >= 0.5:
			deltas.append({
				"text": "%s %+d physical damage" % ["▲" if dd > 0.0 else "▼", roundi(dd)],
				"good": 1 if dd > 0.0 else -1,
			})

	# 2. Armor guard reduction delta
	if slot in ArmorData.SLOTS:
		var c_set := int(State.ITEMS.get(cand_id, {}).get("set", cand_piece.get("set", ArmorData.NONE)))
		var w_set := ArmorData.NONE if worn_empty else int(State.ITEMS.get(worn_id, {}).get("set", worn_piece.get("set", ArmorData.NONE)))
		var c_guard := ArmorData.reduction_for(c_set, slot) * 100.0
		var w_guard := ArmorData.reduction_for(w_set, slot) * 100.0
		var dg := c_guard - w_guard
		if absf(dg) >= 0.05:
			deltas.append({
				"text": "%s %+.1f%% %s guard" % ["▲" if dg > 0.0 else "▼", dg, "head" if slot == "head" else "body"],
				"good": 1 if dg > 0.0 else -1,
			})

	# 3. Rolled PoE stats union (candidate first, then worn-only losses)
	var c_stats: Dictionary = cand_piece.get("stats", {})
	var w_stats: Dictionary = {} if worn_empty else worn_piece.get("stats", {})
	var keys: Array[String] = []
	for k in c_stats:
		var ks := str(k)
		if not keys.has(ks): keys.append(ks)
	for k in w_stats:
		var ks := str(k)
		if not keys.has(ks): keys.append(ks)
	for key in keys:
		var cv := float(c_stats.get(key, 0.0))
		var wv := float(w_stats.get(key, 0.0))
		var diff := cv - wv
		if absf(diff) < 0.0001:
			continue
		var row: Variant = GearStats.STATS.get(key)
		var lower_better := row is Dictionary and float(row.get("high", 1.0)) < float(row.get("low", 0.0))
		var good := (-1 if diff > 0.0 else 1) if lower_better else (1 if diff > 0.0 else -1)
		var number := ""
		var label := key.capitalize()
		var tag := ""
		if row is Dictionary:
			label = str(row.get("label", label))
			if row.has("scale"):
				number = "%+.2f" % diff
			elif row.get("flat", false):
				number = "%+d" % roundi(diff)
			else:
				number = "%+d%%" % roundi(diff * 100.0)
			if row.get("local", false):
				tag = " (local)"
		else:
			number = "%+.2f" % diff
		deltas.append({
			"text": "%s %s %s%s" % ["▲" if good > 0 else "▼", number, label, tag],
			"good": good,
		})

	# 4. Off-hand focus / trinket catalog stats
	if cand_piece.is_empty() or worn_piece.is_empty():
		var ct: Dictionary = TrinketStats.definition(cand_id)
		var wt: Dictionary = {} if worn_empty else TrinketStats.definition(worn_id)
		var t_keys: Array[String] = []
		for k in ct:
			if not t_keys.has(str(k)): t_keys.append(str(k))
		for k in wt:
			if not t_keys.has(str(k)): t_keys.append(str(k))
		for key in t_keys:
			var diff := float(ct.get(key, 0.0)) - float(wt.get(key, 0.0))
			if absf(diff) < 0.0001: continue
			var pretty := key.replace("_", " ").capitalize()
			var num := "%+d" % roundi(diff) if key in ["health", "stamina", "heal_on_kill", "stamina_on_kill", "flat_melee", "flat_ranged", "flat_spell"] else "%+d%%" % roundi(diff * 100.0)
			deltas.append({"text": "%s %s %s" % ["▲" if diff > 0.0 else "▼", num, pretty], "good": 1 if diff > 0.0 else -1})

	# 5. Granted skills & +N skill bonuses
	var c_grants: Dictionary = cand_piece.get("grants", {}) if cand_piece.get("grants") is Dictionary else {}
	var w_grants: Dictionary = ({} if worn_empty else worn_piece.get("grants", {})) if worn_piece.get("grants") is Dictionary else {}
	var g_keys: Array[String] = []
	for sk in c_grants:
		if not g_keys.has(str(sk)): g_keys.append(str(sk))
	for sk in w_grants:
		if not g_keys.has(str(sk)): g_keys.append(str(sk))
	for sk in g_keys:
		var cl := int(c_grants.get(sk, 0))
		var wl := int(w_grants.get(sk, 0))
		if cl == wl: continue
		var pretty := GearStats.skill_display_name(sk)
		if wl == 0:
			deltas.append({"text": "▲ +Grants Lv%d %s" % [cl, pretty], "good": 1})
		elif cl == 0:
			deltas.append({"text": "▼ -Loses Lv%d %s" % [wl, pretty], "good": -1})
		else:
			var dl := cl - wl
			deltas.append({"text": "%s %+d Lv to %s grant" % ["▲" if dl > 0 else "▼", dl, pretty], "good": 1 if dl > 0 else -1})

	var c_sb: Dictionary = cand_piece.get("skill_bonus", {}) if cand_piece.get("skill_bonus") is Dictionary else {}
	var w_sb: Dictionary = ({} if worn_empty else worn_piece.get("skill_bonus", {})) if worn_piece.get("skill_bonus") is Dictionary else {}
	var s_keys: Array[String] = []
	for sk in c_sb:
		if not s_keys.has(str(sk)): s_keys.append(str(sk))
	for sk in w_sb:
		if not s_keys.has(str(sk)): s_keys.append(str(sk))
	for sk in s_keys:
		var cb := int(c_sb.get(sk, 0))
		var wb := int(w_sb.get(sk, 0))
		var db := cb - wb
		if db == 0: continue
		var pretty := GearStats.skill_display_name(sk)
		deltas.append({"text": "%s %+d to %s" % ["▲" if db > 0 else "▼", db, pretty], "good": 1 if db > 0 else -1})


static func rarity_color(rarity: String) -> Color:
	var norm := GearStats.normalize_rarity(rarity)
	if norm in [GearStats.RARITY_NORMAL, GearStats.RARITY_MAGIC, GearStats.RARITY_RARE, GearStats.RARITY_UNIQUE]:
		return GearStats.rarity_color(norm)
	return ArmorLoot.Mods.RARITY_COLOUR.get(rarity, INK)


static func _make_label(parent: Node, text: String, size_px: int, color: Color, font: Font = null) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", size_px)
	lbl.add_theme_color_override("font_color", color)
	if font != null:
		lbl.add_theme_font_override("font", font)
	parent.add_child(lbl)
	return lbl


static func _make_rule(parent: Node) -> void:
	var rule := ColorRect.new()
	rule.color = RULE
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(rule)


## Populates an inline VBoxContainer (used by InventoryDetail & WarbandItemCard).
static func populate_inline(box: VBoxContainer, cmp: Dictionary, compact: bool = false) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()
	if cmp.is_empty() or bool(cmp.get("same_item", false)):
		return
	var head_sz := 13 if compact else 14
	var name_sz := 16 if compact else 18
	var body_sz := 13 if compact else 14
	_make_label(box, "VS CURRENTLY WEARING  ·  %s" % str(cmp.slot_label).to_upper(), head_sz, BRASS)
	_make_label(box, str(cmp.worn_name), name_sz,
		MUTED if bool(cmp.worn_empty) else rarity_color(str(cmp.worn_rarity)), Ledger.FONT_DISPLAY)
	var worn_lines: PackedStringArray = cmp.worn_lines
	if not worn_lines.is_empty():
		_make_label(box, "  ·  ".join(worn_lines), body_sz - 1, MUTED)
	var deltas: Array = cmp.deltas
	if not deltas.is_empty():
		_make_rule(box)
		for row: Dictionary in deltas:
			var g := int(row.get("good", 0))
			var col := UP_COLOR if g > 0 else (DOWN_COLOR if g < 0 else NEUTRAL_COLOR)
			_make_label(box, str(row.text), body_sz, col)
	else:
		_make_label(box, "Same stats as currently equipped.", body_sz, MUTED)


## Reusable floating comparison panel for Peddler, Chest Draft, Ground Loot & Armory.
class ComparePopup extends PanelContainer:
	var _col := VBoxContainer.new()
	var _last_key := ""
	var _ground_mode := false
	var _anchor: Control = null

	func _init() -> void:
		name = "GearComparePopup"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		z_index = 45
		visible = false
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.055, 0.048, 0.042, 0.965)
		style.border_color = BRASS
		style.set_border_width_all(2)
		style.set_corner_radius_all(4)
		style.content_margin_left = 12
		style.content_margin_right = 12
		style.content_margin_top = 10
		style.content_margin_bottom = 10
		style.shadow_color = Color(0.0, 0.0, 0.0, 0.65)
		style.shadow_size = 12
		add_theme_stylebox_override("panel", style)
		_col.name = "CompareRows"
		_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_col.add_theme_constant_override("separation", 4)
		add_child(_col)

	func clear() -> void:
		_last_key = ""
		_anchor = null
		visible = false

	func anchor_is(ctrl: Control) -> bool:
		return _anchor == ctrl

	func _process(_delta: float) -> void:
		if not visible or _ground_mode:
			return
		if not is_instance_valid(_anchor) or not _anchor.is_visible_in_tree():
			clear()
			return
		_position_beside()

	func _position_beside() -> void:
		if not is_instance_valid(_anchor) or not is_inside_tree():
			return
		var vp := get_viewport_rect().size
		if vp.x <= 1.0 or vp.y <= 1.0:
			return
		var a_rect := _anchor.get_global_rect()
		if a_rect.size.x <= 1.0 and a_rect.size.y <= 1.0:
			return
		var pop_sz := get_combined_minimum_size()
		pop_sz.x = maxf(pop_sz.x, 288.0)
		var gap := 12.0
		var x := a_rect.end.x + gap
		if x + pop_sz.x > vp.x - 12.0:
			x = a_rect.position.x - pop_sz.x - gap
		x = clampf(x, 12.0, maxf(12.0, vp.x - pop_sz.x - 12.0))
		var y := clampf(a_rect.position.y, 12.0, maxf(12.0, vp.y - pop_sz.y - 12.0))
		position = Vector2(x, y)
		size = pop_sz

	func summary_text() -> String:
		if not visible:
			return ""
		var out := PackedStringArray()
		for child in _col.get_children():
			if child is Label:
				out.append((child as Label).text)
		return "\n".join(out)

	func _add_label(text: String, size_px: int, color: Color, font: Font = null) -> Label:
		var lbl := Label.new()
		lbl.text = text
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lbl.add_theme_font_size_override("font_size", size_px)
		lbl.add_theme_color_override("font_color", color)
		if font != null:
			lbl.add_theme_font_override("font", font)
		_col.add_child(lbl)
		return lbl

	func _add_rule() -> void:
		var rule := ColorRect.new()
		rule.color = RULE
		rule.custom_minimum_size = Vector2(0, 1)
		rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_col.add_child(rule)

	func _rarity_color(rarity: String) -> Color:
		if rarity == GearStats.RARITY_UNIQUE:
			return GearStats.UNIQUE_COLOR
		return ArmorLoot.Mods.RARITY_COLOUR.get(rarity, INK)

	func _rebuild(cmp: Dictionary, include_candidate: bool) -> void:
		for child in _col.get_children():
			_col.remove_child(child)
			child.queue_free()
		if include_candidate:
			_add_label("HIGHLIGHTED  ·  %s" % str(cmp.slot_label).to_upper(), 11, BRASS)
			_add_label(str(cmp.cand_name), 19, _rarity_color(str(cmp.cand_rarity)), Ledger.FONT_DISPLAY)
			if not str(cmp.cand_meta).is_empty():
				_add_label(str(cmp.cand_meta), 12, MUTED)
			for ln: String in cmp.cand_lines:
				_add_label(ln, 13, INK)
			_add_rule()

		_add_label("CURRENTLY WEARING  ·  %s" % str(cmp.slot_label).to_upper(), 11, BRASS)
		if bool(cmp.same_item):
			_add_label(str(cmp.worn_name) + "  (EQUIPPED)", 18, NEUTRAL_COLOR, Ledger.FONT_DISPLAY)
		else:
			_add_label(str(cmp.worn_name), 18,
				MUTED if bool(cmp.worn_empty) else _rarity_color(str(cmp.worn_rarity)), Ledger.FONT_DISPLAY)
			if not bool(cmp.worn_empty) and not str(cmp.worn_meta).is_empty():
				_add_label(str(cmp.worn_meta), 12, MUTED)
			for ln: String in cmp.worn_lines:
				_add_label(ln, 13, MUTED)
			_add_rule()
			_add_label("VS EQUIPPED", 11, BRASS)
			var deltas: Array = cmp.deltas
			if deltas.is_empty():
				_add_label("No stat difference.", 13, MUTED)
			else:
				for row: Dictionary in deltas:
					var g := int(row.get("good", 0))
					var col := UP_COLOR if g > 0 else (DOWN_COLOR if g < 0 else NEUTRAL_COLOR)
					_add_label(str(row.text), 13, col)

	## Floating overlay beside a hovered Peddler or Chest card (never shifts modal layout).
	func show_beside(anchor: Control, cmp: Dictionary) -> void:
		if cmp.is_empty() or not is_instance_valid(anchor) or not is_inside_tree():
			clear()
			return
		_ground_mode = false
		_anchor = anchor
		var key := "B:" + str(cmp.key)
		custom_minimum_size = Vector2(288.0, 0.0)
		if key != _last_key or not visible:
			_last_key = key
			_rebuild(cmp, false)
		visible = true
		reset_size()
		_position_beside()

	## HUD card for ground pickups and Town Armory exhibits.
	func show_ground(cmp: Dictionary) -> void:
		if cmp.is_empty():
			clear()
			return
		_ground_mode = true
		_anchor = null
		var key := "G:" + str(cmp.key)
		custom_minimum_size = Vector2(300.0, 0.0)
		if key != _last_key or not visible:
			_last_key = key
			_rebuild(cmp, true)
		visible = true
		reset_size()
