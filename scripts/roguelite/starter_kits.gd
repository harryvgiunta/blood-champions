class_name StarterKits
extends RefCounted
## The exact three Armory starter weapons and their zero-bonus starter outfits:
## 1) Gnarled Staff (melee start, NO free spell, biases Skill Chests toward Caster trees)
## 2) Makeshift Sword (melee start, biases Skill Chests toward Melee trees)
## 3) Twig Bow (ranged start, biases Skill Chests toward Bow / Marksman trees)
##
## Players start as a blank canvas in a general direction; every skill, spell,
## stronger weapon, and real armor piece is earned inside runs.

const ArmorData = preload("res://scripts/armor_data.gd")

const WEAPON_IDS: Array[String] = [
	"staff_makeshift",
	"sword_makeshift",
	"bow_twig",
]

## Visual ArmorData.SET_IDS indices per slot for each starter kit:
##   0 = leather, 1 = mail, 2 = plate, 3 = cloth, 4 = makeshift, 5 = naked
## Every starter armor piece carries `"starter_armor": true` and contributes 0.0
## damage reduction and 0 stat bonuses.
const KITS := {
	"staff_makeshift": {
		"class_key": "staff",
		"class_name": "Apprentice",
		"outfit_name": "Tattered Grey Rags",
		"summary": "Gnarled Staff · Melee start (no free spell) · Higher Caster tree odds",
		"sets": {"head": 3, "chest": 3, "hands": 3, "legs": 3, "feet": 3},
	},
	"sword_makeshift": {
		"class_key": "sword",
		"class_name": "Levy Footman",
		"outfit_name": "Tattered Levy Rags",
		"summary": "Makeshift Sword · Melee start · Higher Melee tree odds",
		"sets": {"head": 1, "chest": 1, "hands": 0, "legs": 1, "feet": 0},
	},
	"bow_twig": {
		"class_key": "bow",
		"class_name": "Briar Scout",
		"outfit_name": "Shaggy Briar Rags",
		"summary": "Twig Bow · Ranged start · Higher Bow & Marksman tree odds",
		"sets": {"head": 5, "chest": 5, "hands": 0, "legs": 4, "feet": 4},
	},
}

const STARTER_ARMOR_PREFIX := "armor_starter_"


static func is_starter_weapon(weapon_id: String) -> bool:
	return KITS.has(weapon_id)


static func is_starter_armor(item_id: String) -> bool:
	return item_id.begins_with(STARTER_ARMOR_PREFIX)


static func kit_for(weapon_id: String) -> Dictionary:
	return KITS.get(weapon_id, KITS["bow_twig"])


static func class_key_for_weapon(weapon_id: String) -> String:
	return str(kit_for(weapon_id).get("class_key", "bow"))


static func armor_id(weapon_id: String, slot: String) -> String:
	return "%s%s_%s" % [STARTER_ARMOR_PREFIX, class_key_for_weapon(weapon_id), slot]


static func armor_for_weapon(weapon_id: String) -> Dictionary:
	var out := {}
	for slot in ArmorData.SLOTS:
		out[slot] = armor_id(weapon_id, slot)
	return out


## Visual set index (into ArmorData.SET_IDS) for an `armor_starter_<class>_<slot>` item.
static func set_for_starter_armor(item_id: String) -> int:
	if not is_starter_armor(item_id):
		return ArmorData.NONE
	var rest := item_id.substr(STARTER_ARMOR_PREFIX.length())
	var sep := rest.rfind("_")
	if sep <= 0:
		return ArmorData.NONE
	var class_key := rest.substr(0, sep)
	var slot := rest.substr(sep + 1)
	for kit: Dictionary in KITS.values():
		if str(kit.get("class_key", "")) == class_key:
			return int((kit.get("sets", {}) as Dictionary).get(slot, ArmorData.NONE))
	return ArmorData.NONE


## 5-bit mask (in ArmorData.SLOTS order) marking slots wearing zero-bonus starter armor.
static func starter_mask_for_equipped(equipped: Dictionary) -> int:
	var mask := 0
	for i in ArmorData.SLOTS.size():
		if is_starter_armor(str(equipped.get(ArmorData.SLOTS[i], ""))):
			mask |= 1 << i
	return mask
