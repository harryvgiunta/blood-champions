class_name MobArchetypes
extends RefCounted
## Specialist champion mob types alongside classic ELITE and BOSS:
##   - RAMPAGING:    +42% movement speed, +40% attack cadence, +25% attack damage
##   - VIBRANT:      ~3.9x total HP pool + 4.5% max HP/s continuous regeneration
##   - SPELLTWISTER: learns all 5 faction boss rites and pops off spells rapidly like a boss
##   - ARMORED:      55% flat damage reduction on all incoming hits + hefty armor pool

const RAMPAGING := "rampaging"
const VIBRANT := "vibrant"
const SPELLTWISTER := "spelltwister"
const ARMORED := "armored"

const IDS: Array[String] = [RAMPAGING, VIBRANT, SPELLTWISTER, ARMORED]

const CATALOG := {
	RAMPAGING: {
		"label": "RAMPAGING",
		"color": Color("ff4422"),
		"light": Color("ff3b1a"),
		"bar": Color("ff5233"),
		"life_mult": 1.05,
		"speed_mult": 1.42,
		"rate_mult": 1.40,
		"damage_mult": 1.25,
		"regen_pct": 0.0,
		"armor_dr": 0.0,
		"spelltwister": false,
		"weight": 17,
	},
	VIBRANT: {
		"label": "VIBRANT",
		"color": Color("38f27a"),
		"light": Color("28e86b"),
		"bar": Color("3ce67c"),
		"life_mult": 1.85,
		"speed_mult": 1.0,
		"rate_mult": 1.0,
		"damage_mult": 1.0,
		"regen_pct": 0.045,
		"armor_dr": 0.0,
		"spelltwister": false,
		"weight": 17,
	},
	SPELLTWISTER: {
		"label": "SPELLTWISTER",
		"color": Color("c45cff"),
		"light": Color("b644ff"),
		"bar": Color("c766ff"),
		"life_mult": 1.10,
		"speed_mult": 1.05,
		"rate_mult": 1.15,
		"damage_mult": 1.0,
		"regen_pct": 0.0,
		"armor_dr": 0.0,
		"spelltwister": true,
		"weight": 17,
	},
	ARMORED: {
		"label": "ARMORED",
		"color": Color("78c4ff"),
		"light": Color("58b4ff"),
		"bar": Color("7cc8ff"),
		"life_mult": 1.15,
		"speed_mult": 0.94,
		"rate_mult": 1.0,
		"damage_mult": 1.05,
		"regen_pct": 0.0,
		"armor_dr": 0.55,
		"spelltwister": false,
		"weight": 17,
	},
}

## Classic golden ELITE stays in the pool alongside the four specialist types.
const CLASSIC_ELITE_WEIGHT := 32


static func valid(id: String) -> bool:
	return CATALOG.has(id)


static func get_row(id: String) -> Dictionary:
	return CATALOG.get(id, {})


static func label_of(id: String) -> String:
	return str(CATALOG.get(id, {}).get("label", "ELITE"))


static func color_of(id: String) -> Color:
	return CATALOG.get(id, {}).get("color", Color(1.0, 0.78, 0.35))


static func light_of(id: String) -> Color:
	return CATALOG.get(id, {}).get("light", Color(1.0, 0.4, 0.2))


static func bar_color_of(id: String) -> Color:
	return CATALOG.get(id, {}).get("bar", Color("ebbc70"))


## Roll either classic ELITE ("") or one of the four specialist champion archetypes.
## Early floors ease players in before introducing specialist tags — especially in
## Blood Arena, where full-kit red clones are already lethal on Floors 2-5:
##   - Loop 1+:        88%+ specialist tagged champions on EVERY floor (including Floor 1 & Blood Arena).
##   - Blood Arena:    Floors 1-5 -> classic ELITE only; Floors 6-8 -> 30% tagged; Floor 9+ -> full 68%.
##   - Regular biomes: Floors 1-2 -> classic ELITE only; Floor 3 -> 30%; Floor 4 -> 50%; Floor 5+ -> full 68%.
static func roll_for_elite(dice: RandomNumberGenerator, at_level: int = 10,
		is_blood_arena: bool = false, loop_count: int = 0) -> String:
	var specialist_chance := 0.68
	if loop_count >= 1:
		specialist_chance = minf(0.98, 0.88 + 0.04 * float(loop_count - 1))
	elif is_blood_arena:
		if at_level <= 5:
			return ""
		elif at_level <= 8:
			specialist_chance = 0.30
	else:
		if at_level <= 2:
			return ""
		elif at_level == 3:
			specialist_chance = 0.30
		elif at_level == 4:
			specialist_chance = 0.50
	if dice.randf() >= specialist_chance:
		return ""
	return roll_tagged(dice)


## Guaranteed weighted roll of one of the four specialist champion archetypes.
static func roll_tagged(dice: RandomNumberGenerator) -> String:
	var total := 0
	for id: String in IDS:
		total += int(CATALOG[id].weight)
	var pick := dice.randi_range(0, maxi(0, total - 1))
	for id: String in IDS:
		pick -= int(CATALOG[id].weight)
		if pick < 0:
			return id
	return IDS[0]


## Apply universal incoming damage reduction if the mob carries `armor_dr` metadata (ARMORED archetype).
static func filter_damage(mob: Object, amount: float) -> float:
	if mob == null or amount <= 0.0 or not mob.has_meta(&"armor_dr"):
		return amount
	var dr := clampf(float(mob.get_meta(&"armor_dr", 0.0)), 0.0, 0.85)
	return amount * (1.0 - dr)
