extends RefCounted
## Host-authored Peddler stock available at the start of every floor.
## 4 clean tabs in the UI: WEAPONS (archetype-diverse rolls + occasional teasing
## high-tier Unique you have to save for!), GEAR (PoE-style armor & jewelry with
## luck + skill bonuses), FORGE (upgrade equipped weapon +1..+5 & reforge affixes),
## and SUPPLIES (bandages, potions, paid field triage replacing free fountains).

const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const Armor = preload("res://scripts/armor_data.gd")
const ArmorLoot = preload("res://scripts/roguelite/armor_loot.gd")
const GearStats = preload("res://scripts/roguelite/gear_stats.gd")

const ARCHETYPE_SHELVES := [
	["staff_fire", "staff_bone"],
	["bow_short", "bow_recurve", "bow_long", "xbow_heavy", "xbow_auto"],
	["sword_short", "sword_arming", "throwing_axe", "javelin_iron", "mace_iron"],
	["sword_great", "mace_iron", "mace_maul", "dagger_iron", "dagger_throwing"],
]


static func _dice(run, level: int, slot: int, roll: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([run.engine.run_seed, run.player_id, level, slot, roll])
	return rng


static func _price(ware: Dictionary, discount: float) -> int:
	var scale := clampf(1.0 - discount, 0.25, 1.0)
	return maxi(5, roundi(float(ware.list_price) * scale))


static func _skill_bonus_price(piece: Dictionary, base_bonus: int, per_level: int) -> int:
	var sb: Variant = piece.get("skill_bonus", {})
	if not (sb is Dictionary) or (sb as Dictionary).is_empty():
		return 0
	var levels := 0
	for sk_v in sb:
		levels += maxi(0, int(sb[sk_v]))
	return base_bonus + levels * per_level


static func _weapon_list_price(piece: Dictionary, level: int) -> int:
	var rar := GearStats.normalize_rarity(str(piece.get("rarity", GearStats.RARITY_NORMAL)))
	var base := 64
	match rar:
		GearStats.RARITY_MAGIC: base = 112
		GearStats.RARITY_RARE: base = 186
		GearStats.RARITY_UNIQUE: base = 360
	var ilvl := maxi(1, int(piece.get("ilvl", level)))
	var bonus := _skill_bonus_price(piece, 18, 12)
	return maxi(45, base + maxi(0, ilvl - 1) * 4 + bonus)


static func _gear_list_price(piece: Dictionary, level: int) -> int:
	var rar := GearStats.normalize_rarity(str(piece.get("rarity", GearStats.RARITY_NORMAL)))
	var base := 44
	match rar:
		GearStats.RARITY_MAGIC: base = 78
		GearStats.RARITY_RARE: base = 136
		GearStats.RARITY_UNIQUE: base = 310
	var ilvl := maxi(1, int(piece.get("ilvl", level)))
	var bonus := _skill_bonus_price(piece, 14, 10)
	return maxi(32, base + maxi(0, ilvl - 1) * 3 + bonus)


## Rolled PoE-style weapons spanning staves, bows/xbows, blades, axes, javelins & daggers.
## Peddler NEVER stocks Uniques (chest-only!) — instead sells ilvl-appropriate
## Normal, Magic, and rare high-tier bases players can upgrade/reforge with gold.
static func _floor_boost(rng: RandomNumberGenerator, island: int, base_chance: float, luck: int, rarity_bonus: float) -> int:
	var boost := 1 if (island >= 3 and rng.randf() < clampf(base_chance + 0.03 * float(luck) + rarity_bonus, 0.0, 0.85)) else 0
	if rarity_bonus > 0.0 and rng.randf() < clampf(rarity_bonus * 0.60, 0.0, 0.75):
		boost += 1
	return mini(2, boost)


static func weapons(run, level: int, island: int, field: int, roll: int) -> Array[Dictionary]:
	var stock: Array[Dictionary] = []
	var rng := _dice(run, level, -2, roll)
	var discount := float(run.engine.stat("shop_discount"))
	var luck := int(run.luck())
	var rarity_bonus := maxf(0.0, float(run.engine.stat("peddler_rarity_bonus")))
	var ilvl_bonus := clampi(int(round(float(run.engine.stat("peddler_ilvl_bonus")))), 0, 4)
	var stock_ilvl := maxi(1, level + ilvl_bonus)
	var extra_weapons := clampi(int(round(float(run.engine.stat("peddler_extra_weapons")))), 0, 2)
	var eff_luck := luck + int(round(rarity_bonus * 4.0))
	var cur_weapon := str(run.weapon_id)
	var class_pool := ArmorLoot.class_weapons(cur_weapon)
	# Focused, class-relevant selection (2 core bases + 1 higher-grade base; ZERO Uniques).
	for i in 2:
		var w_id := str(class_pool[rng.randi_range(0, class_pool.size() - 1)])
		var floor_add := _floor_boost(rng, island, 0.18, luck, rarity_bonus)
		var piece := ArmorLoot.roll_weapon(rng, stock_ilvl, island, w_id, floor_add, false, eff_luck, "", true)
		piece["uid"] = "wep:%d:%d:%d:%d:%d" % [run.engine.run_seed, field, run.player_id, roll, i]
		var rarity := ArmorLoot.rarity_of(piece)
		piece["rarity"] = rarity
		var ware := {
			"id": piece.uid, "name": piece.name, "kind": "weapon", "tab": "weapons",
			"piece": piece, "rarity": rarity, "list_price": _weapon_list_price(piece, stock_ilvl),
		}
		ware["price"] = _price(ware, discount)
		stock.append(ware)
	# Showcase slot: higher-grade Normal/Magic/Rare weapon base (NEVER Unique).
	var showcase_floor := _floor_boost(rng, island, 0.35, luck, rarity_bonus + 0.15)
	var extra_piece: Dictionary = ArmorLoot.roll_class_weapon(rng, stock_ilvl + 1, island, cur_weapon, showcase_floor, false, eff_luck, true)
	extra_piece["uid"] = "wep:%d:%d:%d:%d:extra" % [run.engine.run_seed, field, run.player_id, roll]
	var extra_rarity := ArmorLoot.rarity_of(extra_piece)
	extra_piece["rarity"] = extra_rarity
	var extra_ware := {
		"id": extra_piece.uid, "name": extra_piece.name, "kind": "weapon", "tab": "weapons",
		"piece": extra_piece, "rarity": extra_rarity, "list_price": _weapon_list_price(extra_piece, stock_ilvl + 1),
	}
	extra_ware["price"] = _price(extra_ware, discount)
	stock.append(extra_ware)
	# Extra class-relevant weapons unlocked by the Peddler tree (NEVER Unique).
	for e_idx in extra_weapons:
		var w_id := str(class_pool[rng.randi_range(0, class_pool.size() - 1)])
		var b_floor := _floor_boost(rng, island, 0.25, luck, rarity_bonus)
		var b_piece: Dictionary = ArmorLoot.roll_weapon(rng, stock_ilvl, island, w_id, b_floor, false, eff_luck, "", true)
		b_piece["uid"] = "wep:%d:%d:%d:%d:bonus_%d" % [run.engine.run_seed, field, run.player_id, roll, e_idx]
		var b_rar := ArmorLoot.rarity_of(b_piece)
		b_piece["rarity"] = b_rar
		var b_ware := {
			"id": b_piece.uid, "name": b_piece.name, "kind": "weapon", "tab": "weapons",
			"piece": b_piece, "rarity": b_rar, "list_price": _weapon_list_price(b_piece, stock_ilvl),
		}
		b_ware["price"] = _price(b_ware, discount)
		stock.append(b_ware)
	return stock


## Rolled PoE-style armor & jewelry (focused 3-piece class-relevant selection + Peddler extras; ZERO Uniques).
static func gear(run, level: int, field: int, roll: int, island: int = 1, _biome_id: String = "") -> Array[Dictionary]:
	var stock: Array[Dictionary] = []
	var rng := _dice(run, level, -1, roll)
	var discount := float(run.engine.stat("shop_discount"))
	var luck := int(run.luck())
	var rarity_bonus := maxf(0.0, float(run.engine.stat("peddler_rarity_bonus")))
	var ilvl_bonus := clampi(int(round(float(run.engine.stat("peddler_ilvl_bonus")))), 0, 4)
	var stock_ilvl := maxi(1, level + ilvl_bonus)
	var extra_gear := clampi(int(round(float(run.engine.stat("peddler_extra_gear")))), 0, 2)
	var eff_luck := luck + int(round(rarity_bonus * 4.0))
	var cur_weapon := str(run.weapon_id)
	var class_grp := GearStats.class_group(cur_weapon)
	var armor_slots: Array = Armor.SLOTS.duplicate()
	for i in range(armor_slots.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = armor_slots[i]
		armor_slots[i] = armor_slots[j]
		armor_slots[j] = tmp
	var picked_slots: Array[String] = [str(armor_slots[0]), str(armor_slots[1])]
	if GearStats.slot_allowed_for_class("off", cur_weapon):
		picked_slots.append("off")
		picked_slots.append("ring" if rng.randf() < 0.5 else "neck")
	else:
		picked_slots.append("ring")
		picked_slots.append("neck")
	var all_slots: Array = Armor.SLOTS.duplicate()
	all_slots.append_array(["ring", "neck"])
	if GearStats.slot_allowed_for_class("off", cur_weapon):
		all_slots.append("off")
	for slot in picked_slots:
		var floor_add := _floor_boost(rng, island, 0.22, luck, rarity_bonus)
		var piece := ArmorLoot.roll(rng, stock_ilvl, island, {}, eff_luck, floor_add, slot, class_grp, true)
		piece["uid"] = "shop:%d:%d:%d:%d:%s" % [run.engine.run_seed, field, run.player_id, roll, slot]
		var rarity := ArmorLoot.rarity_of(piece)
		piece["rarity"] = rarity
		var ware := {
			"id": piece.uid, "name": piece.name, "kind": "gear", "tab": "gear",
			"piece": piece, "rarity": rarity, "list_price": _gear_list_price(piece, stock_ilvl),
		}
		ware["price"] = _price(ware, discount)
		stock.append(ware)
	# Extra class-relevant armor/jewelry slots from Peddler tree (NEVER Unique).
	for e_idx in extra_gear:
		var slot := str(all_slots[rng.randi_range(0, all_slots.size() - 1)])
		var floor_add := _floor_boost(rng, island, 0.30, luck, rarity_bonus)
		var piece := ArmorLoot.roll(rng, stock_ilvl, island, {}, eff_luck, floor_add, slot, class_grp, true)
		piece["uid"] = "shop:%d:%d:%d:%d:extra_%d" % [run.engine.run_seed, field, run.player_id, roll, e_idx]
		var rarity := ArmorLoot.rarity_of(piece)
		piece["rarity"] = rarity
		var ware := {
			"id": piece.uid, "name": piece.name, "kind": "gear", "tab": "gear",
			"piece": piece, "rarity": rarity, "list_price": _gear_list_price(piece, stock_ilvl),
		}
		ware["price"] = _price(ware, discount)
		stock.append(ware)
	return stock


## Consumables and paid field healing (Skill Points are strictly earned 1/floor from chests).
static func supplies(run, level: int) -> Array[Dictionary]:
	var discount := float(run.engine.stat("shop_discount"))
	var bandage := {
		"id": "supply:bandage", "name": "Bandage", "kind": "supply", "tab": "supplies",
		"supply": "bandage", "rarity": GearStats.RARITY_NORMAL,
		"description": "Quick field wrap. Restores health over time (key Z).",
		"list_price": 16 + maxi(0, level - 1) * 1,
	}
	var potion := {
		"id": "supply:potion", "name": "Healing Potion", "kind": "supply", "tab": "supplies",
		"supply": "potion", "rarity": GearStats.RARITY_MAGIC,
		"description": "Instant restorative draught (key V).",
		"list_price": 30 + maxi(0, level - 1) * 2,
	}
	var triage := {
		"id": "supply:heal_full", "name": "Field Triage", "kind": "supply", "tab": "supplies",
		"supply": "heal_full", "rarity": GearStats.RARITY_RARE,
		"description": "Restore 60% of maximum health right now.",
		"list_price": 38 + maxi(0, level - 1) * 3,
	}
	var out: Array[Dictionary] = [bandage, potion, triage]
	for ware in out:
		ware["price"] = _price(ware, discount)
	return out
