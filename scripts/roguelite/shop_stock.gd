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


static func _weapon_list_price(piece: Dictionary, level: int) -> int:
	var rar := str(piece.get("rarity", "common"))
	var base := 92
	match rar:
		"uncommon": base = 132
		"rare": base = 182
		"epic": base = 248
		"legendary": base = 345
		GearStats.RARITY_UNIQUE: base = 465
	var count := int((piece.get("stats", {}) as Dictionary).size())
	var bonus := 28 if piece.has("skill_bonus") else 0
	return maxi(70, base + count * 10 + maxi(0, level - 1) * 7 + bonus)


static func _gear_list_price(piece: Dictionary, level: int) -> int:
	var rar := str(piece.get("rarity", "common"))
	var base := 58
	match rar:
		"uncommon": base = 88
		"rare": base = 128
		"epic": base = 180
		"legendary": base = 255
		GearStats.RARITY_UNIQUE: base = 390
	var count := int((piece.get("stats", {}) as Dictionary).size())
	var bonus := 22 if piece.has("skill_bonus") else 0
	return maxi(45, base + count * 8 + maxi(0, level - 1) * 6 + bonus)


## Rolled PoE-style weapons spanning staves, bows/xbows, blades, axes, javelins & daggers.
## Occasionally stocks a gleaming Chase Unique as a deliberate carrot-on-a-stick goal!
static func _floor_boost(rng: RandomNumberGenerator, island: int, base_chance: float, luck: int, rarity_bonus: float) -> int:
	var boost := 1 if (island >= 2 or rng.randf() < clampf(base_chance + 0.04 * float(luck) + rarity_bonus, 0.0, 1.0)) else 0
	if rarity_bonus > 0.0 and rng.randf() < clampf(rarity_bonus * 0.75, 0.0, 0.90):
		boost += 1
	return mini(3, boost)


static func weapons(run, level: int, island: int, field: int, roll: int) -> Array[Dictionary]:
	var stock: Array[Dictionary] = []
	var rng := _dice(run, level, -2, roll)
	var discount := float(run.engine.stat("shop_discount"))
	var luck := int(run.luck())
	var rarity_bonus := maxf(0.0, float(run.engine.stat("peddler_rarity_bonus")))
	var unique_bonus := maxf(0.0, float(run.engine.stat("peddler_unique_chance")))
	var extra_weapons := clampi(int(round(float(run.engine.stat("peddler_extra_weapons")))), 0, 8)
	var eff_luck := luck + int(round(rarity_bonus * 6.0))
	for i in ARCHETYPE_SHELVES.size():
		var group: Array = ARCHETYPE_SHELVES[i]
		var w_id: String = str(group[rng.randi_range(0, group.size() - 1)])
		var floor_add := _floor_boost(rng, island, 0.28, luck, rarity_bonus)
		var piece := ArmorLoot.roll_weapon(rng, level, island, w_id, floor_add, false, eff_luck)
		piece["uid"] = "wep:%d:%d:%d:%d:%d" % [run.engine.run_seed, field, run.player_id, roll, i]
		var rarity := ArmorLoot.rarity_of(piece)
		piece["rarity"] = rarity
		if GearStats.archetype_of(str(piece.item_id)) != GearStats.archetype_of(str(run.weapon_id)):
			piece["pivot"] = true
		var ware := {
			"id": piece.uid, "name": piece.name, "kind": "weapon", "tab": "weapons",
			"piece": piece, "rarity": rarity, "list_price": _weapon_list_price(piece, level),
		}
		ware["price"] = _price(ware, discount)
		stock.append(ware)
	# Wildcard showcase slot: escalating chance for a high-tier Unique tease!
	var unique_chance := clampf(0.10 + 0.06 * float(island - 1) + 0.02 * float(luck) + unique_bonus, 0.10, 1.0)
	var unique_roll := rng.randf() < unique_chance
	var showcase_floor := _floor_boost(rng, island, 0.45, luck, rarity_bonus)
	var extra_piece: Dictionary = ArmorLoot.roll_unique(rng, level, "", true) if unique_roll \
		else ArmorLoot.roll_weapon(rng, level, island, "", showcase_floor, false, eff_luck)
	extra_piece["uid"] = "wep:%d:%d:%d:%d:extra" % [run.engine.run_seed, field, run.player_id, roll]
	var extra_rarity := ArmorLoot.rarity_of(extra_piece)
	extra_piece["rarity"] = extra_rarity
	if GearStats.archetype_of(str(extra_piece.item_id)) != GearStats.archetype_of(str(run.weapon_id)):
		extra_piece["pivot"] = true
	var extra_ware := {
		"id": extra_piece.uid, "name": extra_piece.name, "kind": "weapon", "tab": "weapons",
		"piece": extra_piece, "rarity": extra_rarity, "list_price": _weapon_list_price(extra_piece, level),
	}
	extra_ware["price"] = _price(extra_ware, discount)
	stock.append(extra_ware)
	# Extra weapons unlocked by the Peddler tree (Armory Cart / Master Anvil / Caravan / Guild Charter).
	for e_idx in extra_weapons:
		var group: Array = ARCHETYPE_SHELVES[e_idx % ARCHETYPE_SHELVES.size()]
		var w_id: String = str(group[rng.randi_range(0, group.size() - 1)])
		var b_unique := unique_bonus > 0.0 and rng.randf() < clampf(unique_bonus * 0.35, 0.0, 0.55)
		var b_floor := _floor_boost(rng, island, 0.35, luck, rarity_bonus)
		var b_piece: Dictionary = ArmorLoot.roll_unique(rng, level, "", true) if b_unique \
			else ArmorLoot.roll_weapon(rng, level, island, w_id, b_floor, false, eff_luck)
		b_piece["uid"] = "wep:%d:%d:%d:%d:bonus_%d" % [run.engine.run_seed, field, run.player_id, roll, e_idx]
		var b_rar := ArmorLoot.rarity_of(b_piece)
		b_piece["rarity"] = b_rar
		if GearStats.archetype_of(str(b_piece.item_id)) != GearStats.archetype_of(str(run.weapon_id)):
			b_piece["pivot"] = true
		var b_ware := {
			"id": b_piece.uid, "name": b_piece.name, "kind": "weapon", "tab": "weapons",
			"piece": b_piece, "rarity": b_rar, "list_price": _weapon_list_price(b_piece, level),
		}
		b_ware["price"] = _price(b_ware, discount)
		stock.append(b_ware)
	return stock


## Rolled PoE-style armor & jewelry (one per slot + extra slots & rarer rolls from Peddler tree).
static func gear(run, level: int, field: int, roll: int, island: int = 1) -> Array[Dictionary]:
	var stock: Array[Dictionary] = []
	var rng := _dice(run, level, -1, roll)
	var discount := float(run.engine.stat("shop_discount"))
	var luck := int(run.luck())
	var rarity_bonus := maxf(0.0, float(run.engine.stat("peddler_rarity_bonus")))
	var unique_bonus := maxf(0.0, float(run.engine.stat("peddler_unique_chance")))
	var extra_gear := clampi(int(round(float(run.engine.stat("peddler_extra_gear")))), 0, 10)
	var eff_luck := luck + int(round(rarity_bonus * 6.0))
	var all_slots: Array = Armor.SLOTS.duplicate()
	all_slots.append_array(["off", "ring", "neck"])
	for slot_var in all_slots:
		var slot := str(slot_var)
		var floor_add := _floor_boost(rng, island, 0.30, luck, rarity_bonus)
		var piece := ArmorLoot.roll(rng, level, island, {}, eff_luck, floor_add, slot)
		piece["uid"] = "shop:%d:%d:%d:%d:%s" % [run.engine.run_seed, field, run.player_id, roll, slot]
		var rarity := ArmorLoot.rarity_of(piece)
		piece["rarity"] = rarity
		var ware := {
			"id": piece.uid, "name": piece.name, "kind": "gear", "tab": "gear",
			"piece": piece, "rarity": rarity, "list_price": _gear_list_price(piece, level),
		}
		ware["price"] = _price(ware, discount)
		stock.append(ware)
	# Extra armor/jewelry slots from Peddler tree (Wide Pack / Grand Caravan / Guild Charter).
	for e_idx in extra_gear:
		var slot := str(all_slots[rng.randi_range(0, all_slots.size() - 1)])
		var floor_add := _floor_boost(rng, island, 0.40, luck, rarity_bonus)
		var u_roll := unique_bonus > 0.0 and e_idx == 0 and rng.randf() < clampf(unique_bonus * 0.65, 0.0, 0.90)
		var piece: Dictionary = ArmorLoot.roll_unique_armor(rng, level) if u_roll else {}
		if piece.is_empty():
			piece = ArmorLoot.roll(rng, level, island, {}, eff_luck, floor_add, slot)
		piece["uid"] = "shop:%d:%d:%d:%d:extra_%d" % [run.engine.run_seed, field, run.player_id, roll, e_idx]
		var rarity := ArmorLoot.rarity_of(piece)
		piece["rarity"] = rarity
		var ware := {
			"id": piece.uid, "name": piece.name, "kind": "gear", "tab": "gear",
			"piece": piece, "rarity": rarity, "list_price": _gear_list_price(piece, level),
		}
		ware["price"] = _price(ware, discount)
		stock.append(ware)
	return stock


## Consumables and paid field healing (replacing free fountains).
static func supplies(run, level: int) -> Array[Dictionary]:
	var discount := float(run.engine.stat("shop_discount"))
	var bandage := {
		"id": "supply:bandage", "name": "Bandage", "kind": "supply", "tab": "supplies",
		"supply": "bandage", "rarity": Mods.RARITY_COMMON,
		"description": "Quick field wrap. Restores health over time (key Z).",
		"list_price": 20 + maxi(0, level - 1) * 2,
	}
	var potion := {
		"id": "supply:potion", "name": "Healing Potion", "kind": "supply", "tab": "supplies",
		"supply": "potion", "rarity": Mods.RARITY_UNCOMMON,
		"description": "Instant restorative draught (key V).",
		"list_price": 36 + maxi(0, level - 1) * 3,
	}
	var triage := {
		"id": "supply:heal_full", "name": "Field Triage", "kind": "supply", "tab": "supplies",
		"supply": "heal_full", "rarity": Mods.RARITY_EPIC,
		"description": "Restore 60% of maximum health right now.",
		"list_price": 42 + maxi(0, level - 1) * 5,
	}
	var out: Array[Dictionary] = [bandage, potion, triage]
	for ware in out:
		ware["price"] = _price(ware, discount)
	return out
