class_name StarterKits
extends RefCounted
## The exact six Armory starter archetypes and their zero-bonus starter armor sets.
## Every starter weapon is free in town and dresses the player in a distinct class
## silhouette with 0% armor reduction and 0 stat bonuses until replaced by real
## gear found in chests or bought from the Peddler during a run.

const ArmorData = preload("res://scripts/armor_data.gd")

const WEAPON_IDS: Array[String] = [
	"staff_fire",
	"staff_bone",
	"hatchet_makeshift",
	"sword_makeshift",
	"dagger_ironwood",
	"bow_twig",
]

## Visual ArmorData.SET_IDS indices per slot for each starter class:
##   0 = leather, 1 = mail, 2 = plate, 3 = cloth, 4 = makeshift, 5 = naked
## Every starter armor piece carries `"starter_armor": true` and contributes 0.0
## damage reduction and 0 stat bonuses.
const KITS := {
	"staff_fire": {
		"class_key": "ember",
		"class_name": "Pyromancer",
		"outfit_name": "Cinder Novitiate Rags",
		"summary": "Ember Staff · Casts Fireball (RMB) · Zero-bonus novitiate robes",
		"sets": {"head": 3, "chest": 3, "hands": 3, "legs": 3, "feet": 3},
	},
	"staff_bone": {
		"class_key": "bone",
		"class_name": "Necromancer",
		"outfit_name": "Ossuary Shroud",
		"summary": "Bone Staff · Bone Spear (RMB) & Raise Dead (F) · Zero-bonus bone-bound shroud",
		"sets": {"head": 3, "chest": 3, "hands": 4, "legs": 4, "feet": 4},
	},
	"hatchet_makeshift": {
		"class_key": "hatchet",
		"class_name": "Woodsman",
		"outfit_name": "Briar-Hide Trappings",
		"summary": "Makeshift Hatchet · Fast starter axe · Zero-bonus briar-hide trappings",
		"sets": {"head": 5, "chest": 4, "hands": 4, "legs": 4, "feet": 4},
	},
	"sword_makeshift": {
		"class_key": "sword",
		"class_name": "Levy Footman",
		"outfit_name": "Salvage Levy Garb",
		"summary": "Makeshift Sword · Crude scrap blade · Zero-bonus rusted levy garb",
		"sets": {"head": 1, "chest": 1, "hands": 0, "legs": 1, "feet": 0},
	},
	"dagger_ironwood": {
		"class_key": "dagger",
		"class_name": "Cutthroat",
		"outfit_name": "Alley-Cat Tatters",
		"summary": "Ironwood Shiv · Quick starter stab · Zero-bonus hooded street tatters",
		"sets": {"head": 3, "chest": 5, "hands": 3, "legs": 0, "feet": 3},
	},
	"bow_twig": {
		"class_key": "bow",
		"class_name": "Briar Scout",
		"outfit_name": "Twigsman's Garb",
		"summary": "Twig Bow · Crude sapling bow · Zero-bonus homespun scout garb",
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
