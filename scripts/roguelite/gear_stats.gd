extends RefCounted
## Run gear rolls numbers, never upgrade IDs. Values on a piece are already in
## combat units: points for flat stats, signed fractions for percentages.

const JEWELRY := {"ring": "ring_blood", "neck": "neck_ember"}

## Each slot has a dependable base and one specialty. The specialty names the
## piece, so even two copies of the same set are distinguishable in the pack.
const BASE := {
	"head": "max_hp_flat", "chest": "damage_taken_flat", "hands": "power",
	"legs": "stamina", "feet": "move_mult", "ring": "power", "neck": "crit_chance",
}
const SPECIALTIES := {
	"head": ["damage_taken_mult", "stamina_regen", "stamina", "flat_heal_on_kill", "max_stamina_mult"],
	"chest": ["max_hp_flat", "damage_taken_mult", "stamina", "flat_heal_on_kill", "max_stamina_mult"],
	"hands": ["attack_mult", "crit_chance", "damage_fresh", "damage_on_kill"],
	"legs": ["damage_moving", "damage_fresh", "power", "damage_wounded"],
	"feet": ["stamina_regen", "stamina_on_kill", "stamina", "damage_taken_mult"],
	"ring": ["damage_wounded", "damage_on_kill", "crit_chance", "attack_mult"],
	"neck": ["crit_mult_flat", "damage_fresh", "damage_wounded", "damage_mult"],
}
const EXTRA := ["max_hp_flat", "stamina", "move_mult", "stamina_regen",
	"damage_taken_mult", "stamina_on_kill", "currency_mult", "max_stamina_mult"]

## Roll whole displayed units. Bounds run from weakest to strongest, including
## reductions. Never offer a weapon-specific stat a different kit cannot use.
const STATS := {
	"max_hp_flat": {"label":"max life", "low":7, "high":18, "flat":true, "title":"Oakheart"},
	"damage_taken_flat": {"label":"incoming damage per hit", "low":-1, "high":-3, "flat":true},
	"damage_taken_mult": {"label":"all damage taken", "low":-2, "high":-5, "title":"Ironbark"},
	"stamina": {"label":"max stamina", "low":80, "high":200, "step":10, "flat":true, "title":"Deepwell"},
	"max_stamina_mult": {"label":"base max stamina", "low":5, "high":12, "title":"Tireless"},
	"stamina_regen": {"label":"stamina recovery", "low":5, "high":14, "title":"Windwoven"},
	"stamina_on_kill": {"label":"stamina on kill", "low":20, "high":60, "step":10, "flat":true, "title":"Second Wind"},
	"flat_heal_on_kill": {"label":"life on kill", "low":1, "high":3, "flat":true, "title":"Lifedrinker"},
	"move_mult": {"label":"move speed", "low":3, "high":8},
	"currency_mult": {"label":"gold earned", "low":4, "high":11},
	"power": {"label":"base damage", "low":1, "high":4, "flat":true, "title":"Warforged"},
	"attack_mult": {"label":"attack speed", "low":4, "high":11, "title":"Quicksteel"},
	"crit_chance": {"label":"crit chance", "low":3, "high":8, "title":"Hawkeye"},
	"crit_mult_flat": {"label":"crit damage", "low":12, "high":32, "title":"Shatterstar"},
	"damage_mult": {"label":"damage", "low":5, "high":12, "title":"Wrathful"},
	"damage_moving": {"label":"damage while moving", "low":8, "high":18, "title":"Stampede"},
	"damage_fresh": {"label":"damage at 75%+ stamina", "low":8, "high":18, "title":"First Light"},
	"damage_wounded": {"label":"damage below half life", "low":12, "high":26, "title":"Last Stand"},
	"damage_on_kill": {"label":"damage for 4s after a kill", "low":7, "high":16, "title":"Bloodrush"},
}


static func roll_into(piece: Dictionary, rng: RandomNumberGenerator, rank: int, count: int) -> void:
	var options: Array = SPECIALTIES[piece.slot]
	var signature: String = options[rng.randi_range(0, options.size() - 1)]
	var keys := [BASE[piece.slot], signature]
	if count > keys.size():
		var pool := EXTRA.duplicate()
		for key in keys: pool.erase(key)
		while keys.size() < count:
			keys.append(pool.pop_at(rng.randi_range(0, pool.size() - 1)))
	# Level and quality raise the floor without scaling forever in endless runs.
	var strength := clampf((rank - 2) * 0.10 + (int(piece.level) - 1) * 0.02, 0.0, 0.75)
	var stats := {}
	for key: String in keys:
		var row: Dictionary = STATS[key]
		var step := int(row.get("step", 1))
		var roll := lerpf(row.low, row.high, strength + rng.randf() * 0.25)
		var points := roundi(roll / step) * step
		stats[key] = points if row.get("flat", false) else points / 100.0
	piece.name = "%s %s" % [STATS[signature].title, piece.name]
	piece.stats = stats


## Called on swaps and absolute inventory restores, never in the attack loop.
static func total(worn: Dictionary) -> Dictionary:
	var out := {}
	for slot in worn:
		var stats: Dictionary = worn[slot].stats
		for key in stats:
			out[key] = float(out.get(key, 0.0)) + float(stats[key])
	return out


## Chest inscriptions, shop cards, tooltips and the inspector quote the same roll.
static func lines(stats: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for key in stats:
		var row: Variant = STATS.get(key)
		if row == null:
			# Preserve the rest of the host's roll without guessing this bonus's units.
			out.append("%s: %s" % [str(key).capitalize(), stats[key]])
			continue
		var value := float(stats[key])
		var number := "%+d" % roundi(value) if row.get("flat", false) else "%+d%%" % roundi(value * 100.0)
		out.append("%s %s" % [number, row.label])
	return out
