class_name WeaponUnlockRegistry
extends RefCounted
## The roguelite armory: stats, hand and permanent unlock price for every weapon.
##
## The catalog of *pieces* is `PlayerState.ITEMS` (`bow_short`, `sword_great`,
## `axe_makeshift`, ...), and it stays the one source of names, prices and
## inventory behaviour. This file is the layer above it: what each piece does in
## the arena loop, expressed in numbers the proc engine and the firing controllers
## actually read - a damage multiplier over the rig's own base, a rate multiplier,
## a proc coefficient, a pierce budget, a spread, and any throw charges.
##
## Everything already in the repo is registered automatically (`_derive`), so a
## weapon added to the catalog tomorrow appears in the pool without a second list
## maintain. The authored rows below override the derived defaults for the
## pieces whose roguelite identity is specific: the free pieces, the two
## crossbows, the throwing steel, and the makeshift axe's charges.

const State = preload("res://scripts/player_state.gd")
const Archer = preload("res://scripts/archer.gd")
const Gear = preload("res://scripts/equipment_rules.gd")
const StarterKits = preload("res://scripts/roguelite/starter_kits.gd")

const RANGED := "ranged"
const MELEE := "melee"
const STAFF := "staff"
const STARTER_RANGED := "bow_twig"
const STARTER_SWORD := "sword_makeshift"
const STARTER_STAFF := "staff_makeshift"
## The Town Armory only offers the three starter weapons (Gnarled Staff,
## Makeshift Sword, Twig Bow); every stronger weapon is earned inside runs.
const DEV_UNLOCK_ALL := false
const FREE_IDS: Array[String] = StarterKits.WEAPON_IDS
const SHIELD_KEYS: Dictionary[String, int] = {}

const RARITY_COMMON := "common"
const RARITY_EPIC := "epic"
const RARITY_LEGENDARY := "legendary"



## The authored rows. A row here replaces the derived defaults wholesale, because
## a piece whose whole purpose is a firing profile should be read in one place.
const AUTHORED := {
	STARTER_RANGED: {
		"weapon_class": RANGED, "item_kind": "bow", "item_index": 5, "archetype": "starter_bow",
		"damage_mult": 0.90, "attack_mult": 0.95, "proc": 0.90, "pierce": 0,
		"spread": 0.0, "projectile": "arrow", "homing": 0.0, "ricochet": 0,
		"knockback": 0.85, "gore": 0.85, "throw_charges": 0, "throw_regen": 0.0,
		"rarity": RARITY_COMMON, "unlock_cost": 0,
		"description": "A bent forest sapling strung with raw sinew. Weak starter bow.",
	},
	"bow_long": {
		"weapon_class": RANGED, "item_kind": "bow", "item_index": 2, "archetype": "war_bow",
		"damage_mult": 1.36, "attack_mult": 1.0, "proc": 1.2, "pierce": 0,
		"spread": 0.0, "projectile": "arrow", "homing": 0.0, "ricochet": 0,
		"knockback": 1.0, "gore": 1.0, "throw_charges": 0, "throw_regen": 0.0,
		"rarity": RARITY_EPIC, "unlock_cost": 4,
		"description": "Heavy heartwood war bow found in chests and Peddler shops.",
	},
	STARTER_SWORD: {
		"weapon_class": MELEE, "item_kind": "sword", "item_index": 7, "archetype": "starter_sword",
		"damage_mult": 1.0, "attack_mult": 1.0, "proc": 0.95, "pierce": 0,
		"spread": 0.0, "projectile": "", "homing": 0.0, "ricochet": 0,
		"knockback": 0.95, "gore": 1.0, "throw_charges": 1, "throw_regen": 1.4,
		"rarity": RARITY_COMMON, "unlock_cost": 0,
		"description": "A hammered scrap-iron blade lashed to a rough oak hilt.",
	},
	STARTER_STAFF: {
		"weapon_class": STAFF, "item_kind": "staff", "item_index": 2, "archetype": "starter_staff",
		"damage_mult": 1.0, "attack_mult": 1.0, "proc": 0.95, "pierce": 0,
		"spread": 0.0, "projectile": "", "homing": 0.0, "ricochet": 0,
		"knockback": 0.95, "gore": 0.90, "throw_charges": 0, "throw_regen": 0.0,
		"rarity": RARITY_COMMON, "unlock_cost": 0,
		"description": "A crooked forest stave. Swings in melee with no innate spell — unlocks spells via Skill Chests and biases rolls toward Caster trees.",
	},
	"staff_fire": {
		"weapon_class": STAFF, "item_kind": "staff", "item_index": 0, "archetype": "staff",
		"damage_mult": 1.0, "attack_mult": 1.0, "proc": 1.1, "pierce": 0,
		"spread": 0.0, "projectile": "spell", "homing": 0.0, "ricochet": 0,
		"knockback": 1.0, "gore": 1.0, "throw_charges": 0, "throw_regen": 0.0,
		"rarity": RARITY_COMMON, "unlock_cost": 3,
		"description": "Charred oak ember staff found in runs. Casts Fireball on RMB.",
	},
	"staff_bone": {
		"weapon_class": STAFF, "item_kind": "staff", "item_index": 1, "archetype": "staff",
		"damage_mult": 1.0, "attack_mult": 1.0, "proc": 1.1, "pierce": 0,
		"spread": 0.0, "projectile": "spell", "homing": 0.0, "ricochet": 0,
		"knockback": 1.0, "gore": 1.0, "throw_charges": 0, "throw_regen": 0.0,
		"rarity": RARITY_COMMON, "unlock_cost": 3,
		"description": "Lashed bone staff found in runs. Casts Bone Spear on RMB.",
	},
	"hatchet_makeshift": {
		"weapon_class": MELEE, "item_kind": "sword", "item_index": 5, "archetype": "hatchet",
		"damage_mult": 1.05, "attack_mult": 1.35, "proc": 1.0, "pierce": 0,
		"spread": 0.0, "projectile": "", "homing": 0.0, "ricochet": 0,
		"knockback": 1.1, "gore": 1.4, "throw_charges": 2, "throw_regen": 1.1,
		"rarity": RARITY_COMMON, "unlock_cost": 2,
		"description": "Fast close-quarters cuts and a quick secondary, and every " +
"landed cut rolls the melee proc chain.",
	},
	"xbow_heavy": {
		"weapon_class": RANGED, "item_kind": "bow", "item_index": 3, "archetype": "heavy_crossbow",
		"damage_mult": 1.15, "attack_mult": 1.0, "proc": 1.5, "pierce": 1,
		"spread": 0.0, "projectile": "bolt", "homing": 0.0, "ricochet": 0,
		"knockback": 1.4, "gore": 1.6, "throw_charges": 0, "throw_regen": 0.0,
		"rarity": RARITY_EPIC, "unlock_cost": 4,
		"description": "Fires a fast, heavy bolt instantly. Hold to repeat after a crisp windlass reload. " +
"Pierces one body. 1.5x proc coefficient.",
	},
	"xbow_auto": {
		"weapon_class": RANGED, "item_kind": "bow", "item_index": 4, "archetype": "repeater",
		"damage_mult": 0.55, "attack_mult": 1.0, "proc": 0.5, "pierce": 0,
		"spread": 5.0, "projectile": "bolt", "homing": 0.0, "ricochet": 0,
		"knockback": 0.7, "gore": 0.8, "throw_charges": 0, "throw_regen": 0.0,
		"rarity": RARITY_EPIC, "unlock_cost": 4,
		"description": "A crank-fed repeater: light bolts, wide spread, and the " +
"fastest trigger in the armory - hold the button and the drum feeds bolt after " +
"bolt. Built to feed On-Hit chains. 0.5x proc.",
	},
	"axe_makeshift": {
		"weapon_class": MELEE, "item_kind": "sword", "item_index": 5, "archetype": "throwing_axe",
		"damage_mult": 1.1, "attack_mult": 1.0, "proc": 1.1, "pierce": 0,
		"spread": 0.0, "projectile": "", "homing": 0.0, "ricochet": 0,
		"knockback": 1.5, "gore": 2.0, "throw_charges": 3, "throw_regen": 1.1,
		"rarity": RARITY_COMMON, "unlock_cost": 2,
		"description": "A hafted head balanced to throw, with a heavy arc and high gore.",
	},
	"throwing_axe": {
		"weapon_class": MELEE, "item_kind": "sword", "item_index": 5, "archetype": "throwing_axe",
		"damage_mult": 1.2, "attack_mult": 1.0, "proc": 1.15, "pierce": 0,
		"spread": 0.0, "projectile": "", "homing": 0.0, "ricochet": 0,
		"knockback": 1.6, "gore": 2.2, "throw_charges": 3, "throw_regen": 1.0,
		"rarity": RARITY_EPIC, "unlock_cost": 4,
		"description": "The arena's own throwing axe: a heavy arc, a gore " +
"multiplier that opens a body, and enough stagger to stop a charge.",
	},
	"mace_iron": {
		"weapon_class": MELEE, "item_kind": "sword", "item_index": 8, "archetype": "mace",
		"damage_mult": 1.12, "attack_mult": 1.0, "proc": 1.15, "pierce": 0,
		"spread": 0.0, "projectile": "", "homing": 0.0, "ricochet": 0,
		"knockback": 1.7, "gore": 2.1, "throw_charges": 1, "throw_regen": 2.0,
		"rarity": RARITY_COMMON, "unlock_cost": 3,
		"description": "A heavy two-handed spiked morningstar: crushing blunt stagger and wide sweep.",
	},
	"mace_maul": {
		"weapon_class": MELEE, "item_kind": "sword", "item_index": 9, "archetype": "mace",
		"damage_mult": 1.24, "attack_mult": 0.96, "proc": 1.25, "pierce": 0,
		"spread": 0.0, "projectile": "", "homing": 0.0, "ricochet": 0,
		"knockback": 2.0, "gore": 2.6, "throw_charges": 1, "throw_regen": 2.2,
		"rarity": RARITY_EPIC, "unlock_cost": 5,
		"description": "A colossal spiked two-handed war maul built to pulp crowds and smash armor.",
	},
	"dagger_throwing": {
		"weapon_class": MELEE, "item_kind": "dagger", "item_index": 2, "archetype": "throwing_knife",
		"damage_mult": 0.9, "attack_mult": 1.4, "proc": 1.3, "pierce": 0,
		"spread": 0.0, "projectile": "", "homing": 0.0, "ricochet": 0,
		"knockback": 0.8, "gore": 1.1, "throw_charges": 5, "throw_regen": 0.45,
		"rarity": RARITY_COMMON, "unlock_cost": 2,
		"description": "A fast, balanced knife with the best proc coefficient on the makeshift tier.",
	},
	"javelin_iron": {
		"weapon_class": MELEE, "item_kind": "sword", "item_index": 6, "archetype": "javelin",
		"damage_mult": 1.5, "attack_mult": 0.75, "proc": 1.2, "pierce": 1,
		"spread": 0.0, "projectile": "", "homing": 0.0, "ricochet": 0,
		"knockback": 1.8, "gore": 2.4, "throw_charges": 2, "throw_regen": 2.2,
		"rarity": RARITY_LEGENDARY, "unlock_cost": 6,
		"description": "A whole iron-headed shaft, thrown for stagger and " +
"dismemberment.",
	},
	"dagger_ironwood": {
		"weapon_class": MELEE, "item_kind": "dagger", "item_index": 1, "archetype": "shiv",
		"damage_mult": 1.0, "attack_mult": 1.25, "proc": 1.0, "pierce": 0,
		"spread": 0.0, "projectile": "", "homing": 0.0, "ricochet": 0,
		"knockback": 0.8, "gore": 0.9, "throw_charges": 4, "throw_regen": 0.6,
		"rarity": RARITY_COMMON, "unlock_cost": 2,
		"description": "The wood's own shiv, quick in the hand and quicker out " +
"of it.",
	},
}

static var _defs: Dictionary = {}
static var _built := false


# --- the table -------------------------------------------------------------

static func _ensure() -> void:
	if _built:
		return
	_built = true
	_defs.clear()
	# The catalog is the floor: every bow, blade and staff in `PlayerState.ITEMS`
	# is a piece the arena can field.
	for item_id in State.ITEMS:
		var id := str(item_id)
		var item: Dictionary = State.ITEMS[item_id]
		var weapon_class := _class_for_kind(str(item.get("kind", "")))
		if weapon_class.is_empty():
			continue
		_defs[id] = _derive(id, item, weapon_class)
	# The authored rows sit on top, including the pieces whose catalog ids are
	# also carried by an existing item (the makeshift axe).
	for id in AUTHORED:
		var base: Dictionary = _defs.get(id, _default_definition(str(id)))
		base.merge(AUTHORED[id], true)
		base["id"] = str(id)
		var item: Dictionary = State.ITEMS.get(id, {})
		base["name"] = str(item.get("name", base.get("name", id)))
		_defs[str(id)] = base
	# A free piece is priced by nothing. `is_default` is the ownership, so a row
	# that still spelled out its catalog price - the staff's derived four, say -
	# would be selling what every player already fields from level one.
	for id in FREE_IDS:
		var free: Dictionary = _defs.get(id, {})
		if not free.is_empty():
			free["unlock_cost"] = 0


static func definitions() -> Dictionary:
	_ensure()
	return _defs


static func all_ids() -> Array[String]:
	_ensure()
	var out: Array[String] = []
	for id in _defs:
		out.append(str(id))
	out.sort()
	return out


static func armory_ids() -> Array[String]:
	return StarterKits.WEAPON_IDS.duplicate()


static func armory_slot(id: String) -> String:
	return "main" if StarterKits.is_starter_weapon(id) else ""


static func armory_fits_slot(id: String, slot: String) -> bool:
	return slot == "main" and StarterKits.is_starter_weapon(id)



static func has(weapon_id: String) -> bool:
	_ensure()
	return _defs.has(weapon_id)


static func get_weapon(weapon_id: String) -> Dictionary:
	_ensure()
	return _defs.get(weapon_id, {})


static func display_name(weapon_id: String) -> String:
	return str(State.ITEMS.get(weapon_id, {}).get("name", weapon_id))


static func class_of(weapon_id: String) -> String:
	return str(get_weapon(weapon_id).get("weapon_class", ""))


## Whether the player fields the piece from level one whatever their ledger says.
static func is_default(weapon_id: String) -> bool:
	return StarterKits.is_starter_weapon(weapon_id)


static func default_ids() -> Array[String]:
	return StarterKits.WEAPON_IDS.duplicate()


## No weapon in the starter armory is locked behind town keys; every non-starter
## weapon is earned via chests and Peddlers inside runs.
static func unlock_pool() -> Array[String]:
	var out: Array[String] = []
	for id in armory_ids():
		if not is_default(id):
			out.append(id)
	return out


# --- derivation ------------------------------------------------------------

static func _class_for_kind(kind: String) -> String:
	match kind:
		"staff": return STAFF
		"bow": return RANGED
		"sword", "dagger":
			return MELEE
	return ""


## Defaults read off the piece's own catalog row: a bow's draw time and a blade's
## swing time are already authored in `Archer`, so the registry does not restate
## them - it names the multiplier the arena loop layers over them.
static func _derive(id: String, item: Dictionary, weapon_class: String) -> Dictionary:
	var def := _default_definition(id)
	def["weapon_class"] = weapon_class
	def["item_kind"] = str(item.get("kind", "sword"))
	def["item_index"] = int(item.get("index", 0))
	def["name"] = str(item.get("name", id))
	def["unlock_cost"] = int(item.get("price", 0))
	var index := int(def["item_index"])
	match str(def["item_kind"]):
		"bow":
			def["archetype"] = "bow"
			def["projectile"] = "arrow"
			# A war bow hits harder than a scout bow and draws slower; the rig
			# already owns both numbers, so the registry only names the edge.
			def["damage_mult"] = 1.0 + 0.18 * float(index)
			def["proc"] = 1.0 + 0.1 * float(index)
			def["rarity"] = RARITY_EPIC if index >= 2 else RARITY_COMMON
			def["unlock_cost"] = 4 if index >= 2 else 2
		"staff":
			def["archetype"] = "staff"
			def["projectile"] = "spell"
			def["damage_mult"] = 1.0
			def["proc"] = 1.15
			def["rarity"] = RARITY_EPIC
			def["unlock_cost"] = 4
		"sword":
			var data: Dictionary = Archer.SWORD_DATA[clampi(index, 0,
				Archer.SWORD_DATA.size() - 1)]
			def["archetype"] = "axe" if index == 5 else ("branch" if index == 4 else "blade")
			def["damage_mult"] = 1.0
			def["attack_mult"] = 1.0
			def["proc"] = 1.0
			def["gore"] = 1.6 if index == 5 else (1.35 if index == 4 else 1.0)
			def["knockback"] = 1.3 if bool(data.get("two_handed", false)) else 1.0
			def["throw_charges"] = 1
			def["throw_regen"] = 1.5
			def["rarity"] = RARITY_EPIC if float(data.get("damage", 0.0)) >= 38.0 else RARITY_COMMON
			def["unlock_cost"] = 4 if def["rarity"] == RARITY_EPIC else 2
		"dagger":
			def["archetype"] = "shiv" if index == 1 else "knife"
			def["damage_mult"] = 1.0
			def["attack_mult"] = 1.15
			def["proc"] = 1.1
			def["gore"] = 0.9
			def["throw_charges"] = 2
			def["throw_regen"] = 1.0
			def["rarity"] = RARITY_COMMON
			def["unlock_cost"] = 2
	return def


static func _default_definition(id: String) -> Dictionary:
	return {
		"id": id, "name": id, "weapon_class": MELEE, "item_kind": "sword", "item_index": 0,
		"element": "physical", "archetype": "blade", "damage_mult": 1.0, "attack_mult": 1.0, "proc": 1.0,
		"pierce": 0, "spread": 0.0, "projectile": "", "homing": 0.0, "ricochet": 0,
		"knockback": 1.0, "gore": 1.0, "throw_charges": 1, "throw_regen": 1.5,
		"rarity": RARITY_COMMON, "unlock_cost": 2,
		"description": "",
	}
