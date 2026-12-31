class_name RogueliteModCatalog
extends RefCounted
## The upgrade pool and the ladder that decides which tier a surface may offer.
##
## Every row is data. The proc engine reads `stats` and `flags`, so a new mod is
## one dictionary here for ordinary stats - no per-mod class. Values are per stack
## unless the engine keeps a cap, radius or duration at its largest
## (`ProcEngine.MAX_KEYS`). Crescent Wave's chance stays fixed and its active
## duration stacks linearly; other proc chances use `ProcEngine.HYPERBOLIC`.
##
## The tier is not power. It is where the row arrives: a reward chest carries
## commons, a boss's hoard and the stall carry legendaries.
## The ladder is the part of a loot system a player learns by playing, so it lives
## here, next to the rows it prices.
##
## The design this implements is `docs/upgrade-pool.md`. `ready: false` marks a row
## whose keys are still pending (e.g. storm, hex, roll or parry): the row is in the
## pool and in the design record, and it is never offered until its keys are read.

const Kit = preload("res://scripts/weapon_classes.gd")
const MAX_STACKS := 10  # Signed compacts are the only one-time purchases.

const RARITY_COMMON := "common"
const RARITY_UNCOMMON := "uncommon"
const RARITY_RARE := "rare"
const RARITY_EPIC := "epic"
const RARITY_LEGENDARY := "legendary"
const RARITY_GREED := "greed"
const STANDARD_TIERS := [RARITY_COMMON, RARITY_UNCOMMON, RARITY_RARE, RARITY_EPIC, RARITY_LEGENDARY]
const RARITIES := [RARITY_COMMON, RARITY_UNCOMMON, RARITY_RARE, RARITY_EPIC, RARITY_LEGENDARY, RARITY_GREED]

const RARITY_COLOUR := {
	RARITY_COMMON: Color("cfd8c4"),
	RARITY_UNCOMMON: Color("8cdb91"),
	RARITY_RARE: Color("67d6e6"),
	RARITY_EPIC: Color("9fd0ff"),
	RARITY_LEGENDARY: Color("f2c862"),
	RARITY_GREED: Color("e0624f"),
}

## The families, in the order the plate and the card list them. The source's
## Weapon / Ability / Melee / Perk / Relic shape, re-cut to our verbs: a shot, a
## swing, an automatic attack technique, a body-wide passive and a rule.
const FAMILY_SHOT := "shot"
const FAMILY_HAND := "hand"
const FAMILY_ABILITY := "ability"
const FAMILY_PERK := "perk"
const FAMILY_RELIC := "relic"
const FAMILIES := [FAMILY_SHOT, FAMILY_HAND, FAMILY_ABILITY, FAMILY_PERK, FAMILY_RELIC]
const FAMILY_LABEL := {
	FAMILY_SHOT: "SHOT", FAMILY_HAND: "HAND", FAMILY_ABILITY: "ABILITY",
	FAMILY_PERK: "PERK", FAMILY_RELIC: "RELIC",
}

## A carried item has one inventory section. Chest surfaces remain independent:
## a Luck chest can award an ability that grants extra attacks.
const INVENTORY_DAMAGE := "damage"
const INVENTORY_ABILITY := "ability"
const INVENTORY_UPGRADE := "upgrade"

## What a gate promises: a **chest surface** — the category — and a tier. The
## source system's surfaces table, re-cut to our keys. A surface is a tag set, not
## a family: a row belongs to every surface it benefits, so a damaging slide
## benefits both Damage and Speed. A drawback alone never qualifies a row.
##
## Eight surfaces hold mod cards; Ability and Gear lay out three physical offers.
## Only Key pays on opening without a draft. Key is boss loot only.
## A gate's tier is absolute: the chest lays out the tier on the label, or the
## gate does not make the promise.
const CHEST_WEAPONS := "weapons"
const CHEST_DAMAGE := "damage"
const CHEST_HEALTH := "health"
const CHEST_STAMINA := "stamina"
const CHEST_SPEED := "speed"
const CHEST_LUCK := "luck"
const CHEST_CRITICAL := "critical"
const CHEST_ABILITY := "ability"
const CHEST_ATTACK := "attack"
const CHEST_KEY := "key"
const CHEST_GEAR := "gear"
## The eight that own a shelf of **mod** cards: every row-bearing rule reads
## these. `ability` is not one of them any more - an ABILITY chest pays skills
## out of `ability_rules.gd`, not rows out of this pool.
const CARD_SURFACES := [CHEST_WEAPONS, CHEST_DAMAGE, CHEST_HEALTH,
	CHEST_STAMINA, CHEST_SPEED, CHEST_LUCK, CHEST_CRITICAL, CHEST_ATTACK]
## Surfaces that pay equipment or currency rather than catalog rows or skills.
const PAYOUT_SURFACES := [CHEST_KEY, CHEST_GEAR]
## The one that pays something other than this catalog's rows: a player's skill.
const SKILL_SURFACES := [CHEST_ABILITY]
const GATE_SURFACES := [CHEST_WEAPONS, CHEST_DAMAGE, CHEST_HEALTH,
	CHEST_STAMINA, CHEST_SPEED, CHEST_LUCK, CHEST_CRITICAL, CHEST_ABILITY,
	CHEST_ATTACK, CHEST_GEAR]
const CHEST_SURFACES := GATE_SURFACES + [CHEST_KEY]
const CHEST_SURFACE_LABEL := {
	CHEST_WEAPONS: "WEAPONS", CHEST_DAMAGE: "DAMAGE", CHEST_HEALTH: "HEALTH",
	CHEST_STAMINA: "STAMINA", CHEST_SPEED: "SPEED", CHEST_LUCK: "LUCK",
	CHEST_CRITICAL: "CRITICAL", CHEST_ABILITY: "ABILITY", CHEST_ATTACK: "ATTACK",
	CHEST_KEY: "KEY", CHEST_GEAR: "GEAR",
}

## A chest's payout: what a surface pays, and the two chests that carry no
## surface at all - a cache that auto-rolls one row, and a boss's hoard.
const PAYOUT_CARDS := "cards"
const PAYOUT_KEYS := "keys"
const PAYOUT_GEAR := "gear"
const PAYOUT_ROLL := "roll"
const PAYOUT_HOARD := "hoard"
## A skill, permanently, for one player: the ABILITY chest's own payout. The
## chest lays out three and the soul keeps one.
const PAYOUT_SKILLS := "skills"
const CHEST_SURFACE_PAYOUT := {
	CHEST_WEAPONS: PAYOUT_CARDS, CHEST_DAMAGE: PAYOUT_CARDS,
	CHEST_HEALTH: PAYOUT_CARDS, CHEST_STAMINA: PAYOUT_CARDS,
	CHEST_SPEED: PAYOUT_CARDS, CHEST_LUCK: PAYOUT_CARDS,
	CHEST_CRITICAL: PAYOUT_CARDS, CHEST_ABILITY: PAYOUT_SKILLS,
	CHEST_ATTACK: PAYOUT_CARDS, CHEST_KEY: PAYOUT_KEYS, CHEST_GEAR: PAYOUT_GEAR,
}
## Ability has the same weight as other categories on ordinary rolls.
const CHEST_SURFACE_WEIGHT := {CHEST_GEAR: 0.8}

## Keys paid by tier; Gear uses this rank for quality, never grant count.
const PAYOUT_BY_TIER := {
	RARITY_COMMON: 1, RARITY_EPIC: 2, RARITY_LEGENDARY: 3,
}

## The weapon families a Weapons chest reads: the tags the ability kit rows carry.
const WEAPON_TAGS := ["bow", "staff", "sword", "two_hand", "dagger", "shield",
	"melee", "projectile"]

## The keys each stat surface reads, exactly as `proc_engine.stats()` names them.
## A row is on the surface when one of these keys improves its effect.
const CHEST_KEYS := {
	CHEST_DAMAGE: ["damage_mult", "compact_damage_factor", "slide_damage", "melee_damage_mult", "flat_damage",
		"wave_damage", "spell_damage_mult", "skill_level", "throw_damage_mult", "throw_cold", "throw_fire", "throw_nature",
		"dot_damage_mult", "physical_damage_mult", "fire_damage_mult", "nature_damage_mult", "ice_damage_mult",
		"rend_chance", "poison_chance", "burn_chance", "cold_chance",
		"ability_damage_mult", "arrow_damage_mult", "damage_high_hp_mult", "damage_planted_mult",
		"damage_close_mult", "damage_far_mult", "damage_per_hp",
		"damage_per_gold", "damage_per_kill", "damage_per_island",
		"damage_per_stack", "damage_per_mark", "damage_on_kill", "aura_damage",
		"splash_frac", "explode_on_kill", "shock_on_hurt",
		"minion_damage_mult",
		"fire_burst_fraction", "ice_burst_damage", "nature_burst_damage"],
	CHEST_HEALTH: ["max_hp_mult", "max_hp_flat", "max_hp_flat_on_hit",
		"heal_on_kill", "heal_on_clear", "heal_on_hit", "melee_lifesteal",
		"flat_heal_on_kill", "flat_heal_on_hit",
		"regen_hp_per_s", "regen_window", "damage_taken_mult",
		"mark_damage_taken_mult", "dodge_chance", "passive_block_chance",
		"minion_life_mult", "minion_duration_mult",
		"guard_cost_mult"],
	# Capacity, refunds and savings, not movement distance or spell power.
	CHEST_STAMINA: ["max_stamina_mult", "stamina_on_kill",
		"guard_cost_mult", "parry_refund", "attack_stamina_reduction", "ability_stamina_reduction",
		"skill_stamina_flat"],
	# Speed covers movement, casting and skill cooldown, not projectile travel.
	CHEST_SPEED: ["move_mult", "roll_distance", "roll_speed", "roll_charges",
		"roll_regen", "slide_speed", "slide_duration", "air_jumps", "slide_damage",
		"spell_cast_mult", "throw_cooldown_reduction"],
	CHEST_LUCK: ["luck", "drop_chance", "chest_chance",
		"double_throw_chance", "triple_throw_chance", "melee_throw_chance",
		"chest_offers", "chest_mods", "keep_offer", "extra_chest_kills",
		"extra_chest_islands", "shop_offers", "shop_discount", "currency_mult",
		"gold_on_hit", "levelup_per_island", "echo_one_chance",
		"echo_two_chance", "echo_three_chance", "relic_card_chance", "mob_card_chance", "relic_extra"],
	CHEST_CRITICAL: ["crit_chance", "crit_mult_flat", "mega_crit_chance",
		"mega_crit_mult", "crit_burst", "crit_burst_radius"],
	CHEST_ATTACK: ["attack_mult", "compact_rate_factor", "melee_attack_mult", "attack_on_kill",
		"attack_per_island", "proc_coeff_mult", "ability_recast_chance", "melee_reach",
		"ability_cleave", "ability_pierce", "ability_speed_mult", "ability_radius",
		"knockback_mult", "shot_size", "projectile_speed_mult", "drop_mult",
		"projectile_bounce", "split_shots", "pierce", "pierce_growth",
		"ricochet", "homing", "arrow_split", "arrow_homing",
		"extra_arrow_chance", "bow_draw_mult", "bow_no_nock", "bow_spiral",
		"windup_per_shot", "windup_cap", "streak_per_hit", "streak_cap",
		"bleed_chance", "chain_chance", "arc_chance", "nova_chance",
		"scatter_chance", "mace_chance", "spike_chance", "double_chance",
		"bomb_chance", "whirlwind_chance"],
}
## Prefix rows: every mark a shaft or a claw applies is a basic attack's business.
const CHEST_PREFIX_KEYS := {CHEST_ATTACK: ["mark_", "death_mark_"]}
## Tag rows: a row carries the tag, the surface reads it.
const CHEST_TAG_KEYS := {CHEST_WEAPONS: WEAPON_TAGS}
## Shot and hand rows modify attacks. Ability-family rows qualify by their
## effects instead: a spell's pierce modifies an attack, a shield's passive
## block improves Health. ABILITY chests grant skills from `AbilityRules`.
const CHEST_FAMILY_KEYS := {
	CHEST_ATTACK: [FAMILY_SHOT, FAMILY_HAND],
}

## Most stats are additive benefits above zero. These costs improve below zero;
## compact factors multiply a baseline of one rather than adding to zero.
const LOWER_IS_BETTER := ["damage_taken_mult", "mark_damage_taken_mult",
	"guard_cost_mult", "drop_mult"]
const FACTOR_KEYS := ["compact_damage_factor", "compact_rate_factor"]

## The surfaces a row belongs to, most specific first. Computed once with the
## catalog, so a chest never has to scan the whole pool to ask a question.
static func chest_surfaces_of(mod_id: String) -> Array[String]:
	_ensure()
	var cached: Variant = _surfaces.get(mod_id)
	if cached is Array:
		return cached
	return []


## One row's surfaces, from the three rules that define them: a family, a tag,
## or a beneficial key it writes. Costs never justify a stat category.
static func _surfaces_for(row: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var family := str(row.get("family", ""))
	var row_tags: Array = row.get("tags", [])
	var stats: Dictionary = row.get("stats", {})
	for surface in CARD_SURFACES:
		if surface == CHEST_WEAPONS and int(row.get("weapon_classes", 0)) in [Kit.MELEE, Kit.RANGED, Kit.STAFF, Kit.PROJECTILE]:
			out.append(surface)
			continue
		if (CHEST_FAMILY_KEYS.get(surface, []) as Array).has(family):
			out.append(surface)
			continue
		var matched := false
		for tag in CHEST_TAG_KEYS.get(surface, []):
			if row_tags.has(str(tag)):
				matched = true
				break
		if not matched:
			for key in stats:
				var name := str(key)
				var value := float(stats[key])
				if name in LOWER_IS_BETTER:
					if value >= 0.0:
						continue
				elif value <= (1.0 if name in FACTOR_KEYS else 0.0):
					continue
				if (CHEST_KEYS.get(surface, []) as Array).has(name):
					matched = true
					break
				for prefix in CHEST_PREFIX_KEYS.get(surface, []):
					if name.begins_with(str(prefix)):
						matched = true
						break
				if matched:
					break
		if matched:
			out.append(surface)
	return out


## Whether a row is one a surface may lay out. An empty surface is the
## surfaceless cache, which takes whatever the ladder gives it.
static func in_chest_surface(mod_id: String, surface: String) -> bool:
	if surface.is_empty():
		return true
	return chest_surfaces_of(mod_id).has(surface)


# --- the shelf --------------------------------------------------------------

## The rows a surface holds at one tier that one hand can still take.
## `carrier_tags` narrows the shelf to the rows the body's hands fit and `taken`
## drops the rows it has already spent, because a chest deals its cards per body.
## Empty arguments ask the catalog's own question: the whole surface.
static func shelf(surface: String, tier: String,
		carrier_tags: Array = [], taken: Array = []) -> Array[String]:
	_ensure()
	var out: Array[String] = []
	for row in _automatic_rows:
		var id := str(row.id)
		if str(row.rarity) != tier:
			continue
		if taken.has(id):
			continue
		if not in_chest_surface(id, surface):
			continue
		if not row_fits_carrier(id, carrier_tags):
			continue
		out.append(id)
	return out


## A promise is a whole hand, not a card with a gate in front of it: a surface is
## only promised at a tier where it can lay out this many cards.
const SURFACE_MIN_ROWS := 3


# --- promises ---------------------------------------------------------------

## A gate's promise: a surface and the one tier the chest lays out. The pair is
## absolute - nothing downstream rolls the tier again - and the label the player
## reads is built from it.
static func promise(surface: String, tier: String) -> Dictionary:
	return {"surface": surface, "tier": tier}


## Whether a promise can be kept: it names a surface that holds a shelf at all,
## and every hand the chest is dealt to can still lay out a whole hand of it.
## `hands` is one `{"tags": ..., "taken": ...}` per body; empty asks the
## party-wide question. A party-wide row count once promised an Ability chest to a
## dagger body whose own epic shelf was bare, and a shelf a body had spent to its
## ceiling was promised just as blindly: both stood a chest with nothing in it.
static func keeps_promise(pr: Dictionary, hands: Array = []) -> bool:
	var surface := str(pr.get("surface", ""))
	var tier := str(pr.get("tier", ""))
	# Skill and payout chests still sell only their original three grades.
	if not CARD_SURFACES.has(surface):
		return CHEST_SURFACES.has(surface) and PAYOUT_BY_TIER.has(tier)
	if not STANDARD_TIERS.has(tier):
		return false
	if hands.is_empty():
		return shelf(surface, tier).size() >= SURFACE_MIN_ROWS
	for hand in hands:
		var spec: Dictionary = hand
		if shelf(surface, tier, spec.get("tags", []),
				spec.get("taken", [])).size() < SURFACE_MIN_ROWS:
			return false
	return true


## The promise a gate rolls: the island's own tier, the rung an elite trial buys,
## and then the surface that can still keep it for every body in the party. The
## raise happens here and nowhere else, so the shelf a surface is checked against
## and the tier its chest lays out cannot drift apart.
##
## Greed is never a promise - it is the boss's hoard and the stall's bargain - and
## `taken` surfaces are only repeated once the rest of the board is spent.
static func roll_promise(rng: RandomNumberGenerator, island: int, luck: int,
		hands: Array = [], elite: bool = false,
		taken: Array = [], skills_available := true) -> Dictionary:
	var tier := _roll_tier(rng, tier_weights(STANDARD_TIERS, luck, island))
	if tier.is_empty():
		tier = RARITY_COMMON
	if elite:
		tier = raise_tier(tier)
	var surface := _roll_surface(rng, tier, hands, taken, skills_available)
	if surface.is_empty() or taken.has(surface):
		# A narrow grade may have only the Luck shelf. Carry its parent band
		# to another door rather than standing two identical Luck promises.
		var fallback := RARITY_EPIC if elite or tier in [RARITY_RARE, RARITY_EPIC] else RARITY_COMMON
		var alternative := _roll_surface(rng, fallback, hands, taken, skills_available)
		if not alternative.is_empty() and (surface.is_empty() or not taken.has(alternative)):
			surface = alternative
			tier = fallback
	return promise(surface, tier)


## Elite premiums keep the old common -> epic and epic -> legendary promises.
static func raise_tier(tier: String) -> String:
	if tier == RARITY_UNCOMMON:
		return RARITY_RARE
	if tier == RARITY_RARE:
		return RARITY_EPIC
	return RARITY_EPIC if tier == RARITY_COMMON else RARITY_LEGENDARY


## Which surface a gate promises at a tier: every surface that can keep that
## promise, weighted, and never one the board already carries while another is
## left. A repeat beats a promise the chest cannot keep.
static func _roll_surface(rng: RandomNumberGenerator, tier: String,
		hands: Array, taken: Array, skills_available: bool) -> String:
	var pool: Array[String] = []
	var weights: Array[float] = []
	for surface in GATE_SURFACES:
		if surface == CHEST_ABILITY and not skills_available:
			continue
		if taken.has(surface) or not keeps_promise(promise(surface, tier), hands):
			continue
		pool.append(surface)
		weights.append(float(CHEST_SURFACE_WEIGHT.get(surface, 1.0)))
	if pool.is_empty():
		for surface in GATE_SURFACES:
			if surface == CHEST_ABILITY and not skills_available:
				continue
			if keeps_promise(promise(surface, tier), hands):
				pool.append(surface)
				weights.append(float(CHEST_SURFACE_WEIGHT.get(surface, 1.0)))
	if pool.is_empty():
		return ""
	var total := 0.0
	for weight in weights:
		total += weight
	var roll := rng.randf_range(0.0, total)
	var walked := 0.0
	for index in pool.size():
		walked += weights[index]
		if roll <= walked:
			return str(pool[index])
	return str(pool[pool.size() - 1])


## A typed chest keeps both its category and tier for the recipient's current
## kit. A depleted shelf deals fewer cards, or none; it never borrows another
## category. Untyped caches, hoards and stalls use their own selection APIs.
static func deal(rng: RandomNumberGenerator, pr: Dictionary, count: int = 3,
		exclude: Array = [], carrier_tags: Array = []) -> Array[String]:
	var tier := str(pr.get("tier", ""))
	var surface := str(pr.get("surface", ""))
	if not CARD_SURFACES.has(surface) or not STANDARD_TIERS.has(tier) or count <= 0:
		return []
	var taken: Dictionary = {}
	for id in exclude:
		taken[str(id)] = true
	return _take_rows(rng, surface, tier, count, taken, carrier_tags)


## The key count paid on opening; equipment is always a choice of one.
static func payout_count(tier: String) -> int:
	return maxi(1, int(PAYOUT_BY_TIER.get(tier, 1)))


## A higher promise raises the Gear set floor and the chest's gold purse.
static func tier_rank(tier: String) -> int:
	var index := [RARITY_COMMON, RARITY_EPIC, RARITY_LEGENDARY].find(tier)
	return maxi(0, index)


static func surface_label(surface: String) -> String:
	return str(CHEST_SURFACE_LABEL.get(surface, surface.to_upper()))


static func surface_payout(surface: String) -> String:
	return str(CHEST_SURFACE_PAYOUT.get(surface, ""))


## The ability family is not the active ability catalog: its rows are run upgrades
## to kit actions and weapon families. Live skill upgrades keep their original
## save IDs and stat keys. Only pending throw-specific designs use the old verb.
const VERB_TAGS := {
	"level_up_skill": "skill", "heavy_throw": "skill", "quick_throw": "skill", "efficient_skill": "skill",
	"double_throw": "skill", "triple_throw": "skill", "melee_throw": "skill",
	"cold_throw": "skill", "fire_throw": "skill", "nature_throw": "skill",
	"fleet_roll": "roll", "braced_guard": "guard",
	"sticky_throw": "throw", "wide_burst": "throw",
	"throw_shove": "throw", "throw_burst": "throw", "throw_ring": "throw",
	"grenadier": "throw", "layered_throw": "throw",
	"repulsion": "roll", "black_hole": "throw", "ability_ring": "throw",
	"ammo_ring": "throw", "dagger_dash": "roll", "parry_master": "parry",
	"spinning_blade": "throw", "homing_blades": "throw",
}
## The verbs in display order.
const VERB_ORDER := ["skill", "roll", "guard", "parry", "throw"]

## A class match is necessary but not sufficient: a staff carries melee and
## spell classes, but not sword/dagger/bow/shield tags. Some upgrades also need
## a particular acquired proc before they can benefit the carrier.
static func row_fits_carrier(mod_id: String, carrier_tags: Array) -> bool:
	var row := get_mod(mod_id)
	if row.is_empty() or not bool(row.get("ready", true)):
		return false
	var classes := int(row.get("weapon_classes", 0))
	var held := 0
	for tag in carrier_tags:
		held |= Kit.for_family(str(tag))
	if not Kit.fits(classes, held) and not (held == 0 and classes == Kit.ALL):
		return false
	var requirement := str(row.get("requires", ""))
	if requirement == "armed" and held == 0:
		return false
	if not requirement.is_empty() and requirement != "armed" and not carrier_tags.has(requirement):
		return false
	var tags: Array = row.get("tags", [])
	if tags.is_empty() or tags.has("any"):
		return true
	for tag in tags:
		if carrier_tags.has(tag):
			return true
	return false


## The unpromised sources: where a row nobody promised comes from. Each one's
## tier list is the only thing that decides whether a tier can appear at all,
## which is what stops luck from opening a tier the source does not sell. A
## source is not a surface - a surface is what a gate promises.
const SOURCE_CACHE := "cache"
const SOURCE_HOARD := "hoard"
const SOURCE_STALL := "stall"

## The tier roll by island: `common / epic / legendary` out of 100, before luck.
## Island 5 and beyond holds the fifth row, so a run that never leaves the first
## island still sees a legendary once it earns one.
const LADDER := [
	{"common": 78.0, "epic": 22.0, "legendary": 0.0},
	{"common": 62.0, "epic": 34.0, "legendary": 4.0},
	{"common": 52.0, "epic": 38.0, "legendary": 10.0},
	{"common": 44.0, "epic": 40.0, "legendary": 16.0},
	{"common": 38.0, "epic": 40.0, "legendary": 22.0},
]
## One stack of luck moves six points from common into epic and four from epic
## into legendary. Legendary is floored at zero and capped, because a run that
## takes Streamer Loot four times must still see commons.
const LUCK_COMMON_TO_EPIC := 6.0
const LUCK_EPIC_TO_LEGENDARY := 4.0
const LUCK_LEGENDARY_CAP := 35.0
## The greed share a surface that carries greed carves out of the roll, from
## island 2 on: the boss's hoard and the stall are the two surfaces that sell it,
## so greed is a bargain the party buys and never a gate's promise.
const GREED_SHARE := 6.0

## A grade has one list price across gear, upgrades and first lessons.
const BASE_PRICE := {
	RARITY_COMMON: 80, RARITY_UNCOMMON: 160, RARITY_RARE: 320,
	RARITY_EPIC: 600, RARITY_LEGENDARY: 960, RARITY_GREED: 760,
}

## The whole pool. Rows are grouped by family, then tier, then the order the
## design table lists them.
const MODS := [
	# --- shot: the ranged hand ----------------------------------------------
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_DAMAGE,
		"id": "broadhead", "name": "Broadhead", "family": FAMILY_SHOT,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+1 base damage per stack on bow and crossbow shots, before all multipliers including critical hits.",
		"stats": {"flat_damage": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "steady_draw", "name": "Steady Draw", "family": FAMILY_SHOT,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+12% damage per stack while standing still, before shared diminishing returns.",
		"stats": {"damage_planted_mult": 0.12}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_DAMAGE,
		"id": "big_shot", "name": "Big Shot", "family": FAMILY_SHOT,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+20% arrow size, +10% damage and -6% projectile speed per stack.",
		"stats": {"shot_size": 0.2, "damage_mult": 0.1, "projectile_speed_mult": -0.06}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_DAMAGE,
		"id": "blind_fire", "name": "Blind Fire", "family": FAMILY_SHOT,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+14% damage and +3 degrees of spread per stack.",
		"stats": {"damage_mult": 0.14, "spread_add": 3.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_DAMAGE,
		"id": "wind_up", "name": "Wind Up", "family": FAMILY_SHOT,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+1% shot damage per stack for each shot fired in the last 2 seconds, up to 15 shots including this one.",
		"stats": {"windup_per_shot": 0.01, "windup_cap": 15.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_DAMAGE,
		"id": "streak", "name": "Hot Streak", "family": FAMILY_SHOT,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+1.25% shot damage per stack for each consecutive hit, up to 12 hits. A miss or 2 seconds without a hit resets the streak.",
		"stats": {"streak_per_hit": 0.0125, "streak_cap": 12.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_UPGRADE,
		"id": "ricochet", "name": "Ricochet", "family": FAMILY_SHOT,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Arrows bounce to 1 more enemy per stack within 12 m. Each bounce retains 70% damage.",
		"stats": {"ricochet": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_UPGRADE,
		"id": "fast_shot", "name": "Fast Shot", "family": FAMILY_SHOT,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+12% arrow speed and 9% less drop per stack.",
		"stats": {"projectile_speed_mult": 0.12, "drop_mult": -0.09}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_UPGRADE,
		"id": "rapid_fire", "name": "Berserk Rate", "family": FAMILY_SHOT,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+6% attack rate per stack for all weapons and spells.",
		"stats": {"attack_mult": 0.06}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "heavy_caliber", "name": "Heavy Caliber", "family": FAMILY_SHOT,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+16% weapon damage and +15% knockback, but -3% attack rate per stack.",
		"stats": {"damage_mult": 0.16, "knockback_mult": 0.15, "attack_mult": -0.03},
		"flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_DAMAGE,
		"id": "bleed_shot", "name": "Sanguine Shot", "family": FAMILY_SHOT,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Bow hits gain a 10% chance per rank to add Bleed: 16% of the hit over 4s and +3% physical damage taken per Bleed stack.",
		"stats": {"rend_chance": 0.10}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL, "requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "burn_shot", "name": "Cinder Oil", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+10% Fire damage and +10% chance per rank for any hit to add Burn (32% of hit over 4s).",
		"stats": {"burn_chance": 0.10, "fire_damage_mult": 0.10}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL, "requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "chill_shot", "name": "Rime Oil", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Per rank: +10% Ice damage and +10% chance on hit to add Cold. For 4s, Cold slows by 15% and adds 4% damage taken per stack. At 3+ stacks, freeze for 1s (4s cooldown).",
		"stats": {"cold_chance": 0.10, "ice_damage_mult": 0.10}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL, "requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "venom_oil", "name": "Venom Oil", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+10% Nature damage and +10% chance per rank for any hit to add Poison (12% of hit over 4s, slows 25%).",
		"stats": {"poison_chance": 0.10, "nature_damage_mult": 0.10}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_DAMAGE,
		"id": "storm_shot", "name": "Wardens' Shot", "family": FAMILY_SHOT,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS, "ready": false,
		"description": "Arrow hits apply 10 Storm.",
		"stats": {"mark_stacks.storm": 10.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_DAMAGE,
		"id": "hex_shot", "name": "Hexed Shot", "family": FAMILY_SHOT,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS, "ready": false,
		"description": "Arrow hits apply 10 Hex.",
		"stats": {"mark_stacks.hex": 10.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_ABILITY,
		"id": "dagger_arc", "name": "Hatchet Arc", "family": FAMILY_SHOT,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Hits have a 13.75% chance to launch a homing blade at the target for 140% of the hit’s damage. Stacks raise the chance; crits double it.",
		"stats": {"arc_chance": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_ABILITY,
		"id": "arrow_nova", "name": "Thorn Nova", "family": FAMILY_SHOT,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Hits have a 13.75% chance to fire 8 splinters for 55% of the hit’s damage each. Stacks raise the chance; crits double it. Kills always trigger a burst.",
		"stats": {"nova_chance": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_DAMAGE,
		"id": "aura_shot", "name": "Aura Shot", "family": FAMILY_SHOT,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Non-melee hits leave a 2.5 m field for 3s. It deals 12% of the hit’s damage as Nature damage per second per stack.",
		"stats": {"shot_aura_damage": 0.12, "shot_aura_duration": 3.0},
		"flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_DAMAGE,
		"id": "chain_lightning", "name": "Blood Arc", "family": FAMILY_SHOT,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Hits have a 17.5% chance to arc to 4 other enemies for 40% of the hit as Ice damage each. Each extra stack adds 1 target and raises the chance. Crits double it.",
		"stats": {"chain_chance": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_ABILITY,
		"id": "scatter_shot", "name": "Scatter Burst", "family": FAMILY_SHOT,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Shots have about a 17% chance to fire 2 extra arrows at 40% damage each. Stacks raise the chance; crits double it.",
		"stats": {"scatter_chance": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_DAMAGE,
		"id": "piercing_wave", "name": "Piercing Wave", "family": FAMILY_SHOT,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Arrows pierce one more enemy per stack. Each pierce increases the arrow’s damage by 5%, regardless of rank.",
		"stats": {"pierce": 1.0, "pierce_growth": 0.05}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_DAMAGE,
		"id": "mace_shot", "name": "Mace Shot", "family": FAMILY_SHOT,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Hits have a 13.75% chance to deal 120% of the hit’s damage to other enemies within 1.8 m. Stacks raise the chance; crits double it.",
		"stats": {"mace_chance": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_UPGRADE,
		"id": "money_shot", "name": "Coin Shot", "family": FAMILY_SHOT,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Gain 0.25 gold per stack on each damaging hit. Fractions carry over.",
		"stats": {"gold_on_hit": 0.25}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_UPGRADE,
		"id": "health_shot", "name": "Leech Shot", "family": FAMILY_SHOT,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Restore 2 HP per stack on hit. Triggers at most once per second.",
		"stats": {"heal_on_hit": 2.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_UPGRADE,
		"id": "homing_bolts", "name": "Homing Bolts", "family": FAMILY_SHOT,
		"rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "Arrows seek the nearest enemy within 30 m. Each stack makes them turn more sharply.",
		"stats": {"homing": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_DAMAGE,
		"id": "sticky_charge", "name": "Blood Charge", "family": FAMILY_SHOT,
		"rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "Hits have a 15% chance to plant a charge. After 1.2s it deals 120% of the hit as Fire damage within 3 m. Stacks raise the chance; crits double it.",
		"stats": {"bomb_chance": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_ABILITY,
		"id": "split_shot", "name": "Arc Split", "family": FAMILY_SHOT,
		"rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "+1 arrow at half damage (up to three extra). Every stack also adds 5% weapon damage.",
		"stats": {"split_shots": 1.0, "damage_mult": 0.05}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_DAMAGE,
		"id": "splash_shot", "name": "Splash Damage", "family": FAMILY_SHOT,
		"rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "Hits deal 15% of their damage per stack to other enemies within 2.5 m.",
		"stats": {"splash_frac": 0.15, "splash_radius": 2.5}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_DAMAGE,
		"id": "spike_strike", "name": "Spike Strike", "family": FAMILY_SHOT,
		"rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "Hits have a 14% chance to erupt in spikes, dealing 70% of the hit’s damage to other enemies within 3 m. Stacks raise the chance; crits double it.",
		"stats": {"spike_chance": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_ABILITY,
		"id": "double_tap", "name": "Double Tap", "family": FAMILY_SHOT,
		"rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "Hits have an 8% chance to queue a full attack at 5x speed. Stacks raise the chance; crits double it. Bonus attacks can chain.",
		"stats": {"double_chance": 1.0}, "flags": {},
	},

	# --- hand: the melee hand ------------------------------------------------
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "grim_harvest", "name": "Grim Harvest", "family": FAMILY_HAND,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Heal 2 HP per kill, plus 1 HP per extra stack. Dismembering the enemy doubles the healing.",
		"stats": {"heal_on_kill": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_UPGRADE,
		"id": "blender", "name": "Blender", "family": FAMILY_HAND,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+9% melee attack rate per stack. Does not speed up spells.",
		"stats": {"melee_attack_mult": 0.09}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_DAMAGE,
		"id": "sharp_claws", "name": "Sharp Claws", "family": FAMILY_HAND,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+10% melee damage per stack.",
		"stats": {"melee_damage_mult": 0.1}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_DAMAGE,
		"id": "iron_claws", "name": "Iron Claws", "family": FAMILY_HAND,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+20% melee damage and -3% melee attack rate per stack.",
		"stats": {"melee_damage_mult": 0.2, "melee_attack_mult": -0.03},
		"flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_UPGRADE,
		"id": "big_claws", "name": "Big Claws", "family": FAMILY_HAND,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+0.15 m of melee reach per stack.",
		"stats": {"melee_reach": 0.15}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_DAMAGE,
		"id": "time_claws", "name": "Slow Cut", "family": FAMILY_HAND,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+16% melee damage per stack. The bonus damage is dealt as a wound over 1.2 seconds.",
		"stats": {"melee_damage_mult": 0.16, "melee_delay": 1.2}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_DAMAGE,
		"id": "bleed_claws", "name": "Flaying Edge", "family": FAMILY_HAND,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Melee hits gain a 10% chance per rank to add Bleed: 16% of the hit over 4s and +3% physical damage taken per Bleed stack.",
		"stats": {"rend_chance": 0.10}, "flags": {}, "scope": "melee",
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_DAMAGE,
		"id": "storm_claws", "name": "Storm Edge", "family": FAMILY_HAND,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS, "ready": false,
		"description": "Melee hits apply 18 Storm.",
		"stats": {"mark_stacks.storm": 18.0}, "flags": {}, "scope": "melee",
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_ABILITY,
		"id": "melee_shockwave", "name": "Crescent Wave", "family": FAMILY_HAND,
		"rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "Melee hits have a 10% chance to make each swing launch a piercing wave for 5s per stack. Waves deal 27 base damage (+9 per extra stack), scaled by weapon. Waves can’t trigger this effect.",
		"stats": {"wave_damage": 0.45, "wave_step": 0.15,
			"wave_chance": 0.10, "wave_duration": 5.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_DAMAGE,
		"id": "brawler", "name": "Brawler", "family": FAMILY_HAND,
		"rarity": RARITY_GREED, "max_stacks": MAX_STACKS,
		"description": "+30% melee damage but -12% damage with all weapons per stack. Net melee bonus: +18% per stack.",
		"stats": {"melee_damage_mult": 0.3, "damage_mult": -0.12}, "flags": {},
	},

	# --- kit: equipped skill, guard, roll and parry --------------------------
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "fleet_roll", "name": "Fleet Roll", "family": FAMILY_ABILITY,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS, "ready": false,
		"description": "+1 roll charge. Recover a charge every 1.6 seconds.",
		"stats": {"roll_charges": 1.0, "roll_regen": 1.6}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL, "requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "heavy_throw", "name": "Heavy Skill", "family": FAMILY_ABILITY,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+100% skill damage and +20% of the base skill cooldown per rank.",
		"stats": {"throw_damage_mult": 1.0, "throw_cooldown_reduction": -0.20}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_DAMAGE,
		"id": "sticky_throw", "name": "Sticky Throw", "family": FAMILY_ABILITY,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS, "ready": false,
		"description": "Throws deal 45% more damage, delayed until 0.6 seconds after impact.",
		"stats": {"throw_damage_mult": 0.45, "throw_delay": 0.6}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_UPGRADE,
		"id": "wide_burst", "name": "Wide Burst", "family": FAMILY_ABILITY,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS, "ready": false,
		"description": "+0.7 m blast radius for throws and their explosions.",
		"stats": {"blast_radius": 0.7}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE, "requires": "shield",
		"inventory": INVENTORY_UPGRADE,
		"id": "braced_guard", "name": "Braced Guard", "family": FAMILY_ABILITY,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS, "ready": false,
		"description": "Guarding costs 25% less stamina per second.",
		"stats": {"guard_cost_mult": -0.25}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_UPGRADE,
		"id": "throw_shove", "name": "Throw Shove", "family": FAMILY_ABILITY,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS, "ready": false,
		"description": "Throws gain 40% knockback and stagger each enemy hit for 0.25 seconds.",
		"stats": {"knockback_mult": 0.4, "throw_stagger": 0.25}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_ABILITY,
		"id": "throw_burst", "name": "Burst Throw", "family": FAMILY_ABILITY,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS, "ready": false,
		"description": "On impact, throws release a ring of 8 splinters, each dealing 55% weapon damage.",
		"stats": {"throw_burst_chance": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_ABILITY,
		"id": "throw_ring", "name": "Ring of Daggers", "family": FAMILY_ABILITY,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS, "ready": false,
		"description": "Throws split into a forward fan of 6 blades, each dealing 70% weapon damage.",
		"stats": {"throw_fan": 6.0, "throw_fan_scale": 0.7}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_UPGRADE,
		"id": "grenadier", "name": "Grenadier", "family": FAMILY_ABILITY,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS, "ready": false,
		"description": "+2 throw charges.",
		"stats": {"throw_charges_flat": 2.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL, "requires": "armed",
		"inventory": INVENTORY_ABILITY,
		"id": "triple_throw", "name": "Triple Skill", "family": FAMILY_ABILITY,
		"rarity": RARITY_RARE, "max_stacks": MAX_STACKS,
		"description": "5% chance per rank to use your equipped skill three times for one cost. Rolls before Double Skill.",
		"stats": {"triple_throw_chance": 0.05}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_ABILITY,
		"id": "layered_throw", "name": "Layered Throw", "family": FAMILY_ABILITY,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS, "ready": false,
		"description": "Thrown explosives have a 13.75% chance to explode again for half damage. Stacks raise the chance.",
		"stats": {"double_burst_chance": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "repulsion", "name": "Repulsion", "family": FAMILY_ABILITY,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS, "ready": false,
		"description": "Rolling deflects enemy arrows within 3 m.",
		"stats": {"roll_repel": 3.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_DAMAGE,
		"id": "black_hole", "name": "Black Hole", "family": FAMILY_ABILITY,
		"rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS, "ready": false,
		"description": "Throws create a 2.5 m vortex for 1.2s. It pulls enemies in and deals 30% weapon damage every 0.25s.",
		"stats": {"throw_void": 0.3, "throw_void_radius": 2.5}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_UPGRADE,
		"id": "ability_ring", "name": "Ability Ring", "family": FAMILY_ABILITY,
		"rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS, "ready": false,
		"description": "Throw charges recharge 40% faster.",
		"stats": {"throw_regen_mult": 0.4}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_UPGRADE,
		"id": "ammo_ring", "name": "Ammo Ring", "family": FAMILY_ABILITY,
		"rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS, "ready": false,
		"description": "Each roll restores 1 throw charge.",
		"stats": {"roll_refund_throw": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_ABILITY,
		"id": "dagger_dash", "name": "Dagger Dash", "family": FAMILY_ABILITY,
		"rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS, "ready": false,
		"description": "Rolling launches 5 blades in a fan where you aim. Each deals 60% weapon damage.",
		"stats": {"roll_blades": 5.0, "roll_blade_scale": 0.6}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_UPGRADE,
		"id": "parry_master", "name": "Parry Master", "family": FAMILY_ABILITY,
		"rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS, "ready": false,
		"description": "+0.06 seconds to the parry window. Each parry restores 1 throw charge and 15 stamina.",
		"stats": {"parry_window_add": 0.06, "parry_refund": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_DAMAGE,
		"id": "spinning_blade", "name": "Spinning Blade", "family": FAMILY_ABILITY,
		"rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS, "ready": false,
		"description": "Thrown blades spin in place for 3s, dealing 45% weapon damage per second to enemies within 2 m.",
		"stats": {"throw_spin": 0.45, "throw_spin_radius": 2.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_DAMAGE,
		"id": "homing_blades", "name": "Homing Blades", "family": FAMILY_ABILITY,
		"rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS, "ready": false,
		"description": "Throws curve toward the nearest enemy and deal 30% more damage.",
		"stats": {"throw_homing": 1.0, "throw_damage_mult": 0.3}, "flags": {},
	},

	# --- ability: the weapon-family upgrades --------------------------------
	# Every row here writes a key the ability runtime reads. `tags` says which
	# ability family carries it; a group tag - melee, ranged - is the shared
	# reading between its families. None of these is a passive body perk.
	{
		"weapon_classes": Kit.ALL, "requires": "attack_proc",
		"inventory": INVENTORY_ABILITY,
		"id": "echo_cast", "name": "Echo Cast", "family": FAMILY_ABILITY,
		"tags": ["any"], "rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Attack abilities have an 8% chance to queue a full attack at 5x speed. Stacks raise the chance with diminishing returns. Bonus attacks can chain.",
		"stats": {"ability_recast_chance": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL, "requires": "attack_proc",
		"inventory": INVENTORY_DAMAGE,
		"id": "focused_force", "name": "Focused Force", "family": FAMILY_ABILITY,
		"tags": ["any"], "rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "About 9% more ability damage alone; further power adds less. Basic attacks and your equipped skill are unchanged.",
		"stats": {"ability_damage_mult": 0.1}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE, "requires": "sweep",
		"inventory": INVENTORY_UPGRADE,
		"id": "broad_arc", "name": "Broad Arc", "family": FAMILY_ABILITY,
		"tags": ["melee"], "rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Melee abilities cleave 1 more enemy per stack on the opening strike (up to 3 extra). Ability damage rises by about 4% at first, then less per stack.",
		"stats": {"ability_cleave": 1.0, "ability_damage_mult": 0.04}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_DAMAGE,
		"id": "bloodletting", "name": "Bloodletting", "family": FAMILY_ABILITY,
		"tags": ["melee"], "rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Melee hits have about a 4.5% chance to add Bleed for 20% of the hit’s damage over 3s. Stacks raise the chance; crits double it up to 50%.",
		"stats": {"bleed_chance": 0.05}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_DAMAGE,
		"id": "serrated_edge", "name": "Serrated Edge", "family": FAMILY_ABILITY,
		"tags": ["sword"], "rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Sword hits have about a 4.5% chance to add Bleed for 20% of the hit’s damage over 3s. Stacks raise the chance; crits double it up to 50%.",
		"stats": {"bleed_chance": 0.05}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_DAMAGE,
		"id": "opening_vein", "name": "Opening Vein", "family": FAMILY_ABILITY,
		"tags": ["dagger"], "rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Dagger hits have about a 4.5% chance to add Bleed for 20% of the hit’s damage over 3s. Stacks raise the chance; crits double it up to 50%.",
		"stats": {"bleed_chance": 0.05}, "flags": {},
	},
	{
		"weapon_classes": Kit.STAFF,
		"inventory": INVENTORY_DAMAGE,
		"id": "arcane_focus", "name": "Arcane Focus", "family": FAMILY_ABILITY,
		"tags": ["staff"], "rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "About 9% more spell damage alone. Spell and ability power share diminishing returns.",
		"stats": {"spell_damage_mult": 0.1}, "flags": {},
	},
	{
		"weapon_classes": Kit.STAFF,
		"inventory": INVENTORY_UPGRADE,
		"id": "spell_cast", "name": "Spell Cast", "family": FAMILY_ABILITY,
		"tags": ["staff"], "rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Spell casting speed increased by 7% per stack. Shortens wind-up and recovery, not projectile travel.",
		"stats": {"spell_cast_mult": 0.07}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_UPGRADE,
		"id": "guardians_instinct", "name": "Guardian's Instinct",
		"family": FAMILY_ABILITY, "tags": ["shield"], "rarity": RARITY_COMMON,
		"max_stacks": MAX_STACKS,
		"description": "With your shield lowered, gain about a 4.5% chance to block a hit. Block bonuses stack with diminishing returns toward 75%.",
		"stats": {"passive_block_chance": 0.05}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_ABILITY,
		"id": "double_nock", "name": "Double Nock", "family": FAMILY_ABILITY,
		"tags": ["bow"], "rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Once per draw or bow ability, gain about an 8.5% chance to queue a full attack at 5x speed. Stacks raise the chance; bonus attacks can chain.",
		"stats": {"extra_arrow_chance": 0.1}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED, "requires": "string_bow",
		"inventory": INVENTORY_UPGRADE,
		"id": "quick_draw", "name": "Quick Draw", "family": FAMILY_ABILITY,
		"tags": ["bow"], "rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Draw a bow about 9% faster with one copy, 37.5% faster with ten.",
		"stats": {"bow_draw_mult": 0.1}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_UPGRADE,
		"id": "piercing_points", "name": "Piercing Points", "family": FAMILY_ABILITY,
		"tags": ["bow"], "rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Arrows pierce 1 extra enemy per stack (up to 2 extra). Arrow damage rises by about 4% at first, then less per stack.",
		"stats": {"ability_pierce": 1.0, "arrow_damage_mult": 0.04}, "flags": {},
	},
	{
		"weapon_classes": Kit.PROJECTILE,
		"inventory": INVENTORY_UPGRADE,
		"id": "long_flight", "name": "Long Flight", "family": FAMILY_ABILITY,
		"tags": ["projectile"], "rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Arrows and spell projectiles travel about 12% faster at rank 1 and 45% faster at rank 10.",
		"stats": {"ability_speed_mult": 0.15}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_ABILITY,
		"id": "whirling_fury", "name": "Whirling Fury", "family": FAMILY_ABILITY,
		"tags": ["two_hand"], "rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Two-handed hits have about a 4.4% chance to hit other enemies within 2.5 m for 80% damage. Stacks raise the chance; crits double it up to 35%.",
		"stats": {"whirlwind_chance": 0.05}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE, "requires": "sweep:sword",
		"inventory": INVENTORY_UPGRADE,
		"id": "cleaving_steel", "name": "Cleaving Steel", "family": FAMILY_ABILITY,
		"tags": ["sword"], "rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Sword abilities cleave 1 more enemy per stack on the opening strike (up to 3 extra). Ability damage rises by about 7.4% at first, then less per stack.",
		"stats": {"ability_cleave": 1.0, "ability_damage_mult": 0.08}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE, "requires": "sweep:two_hand",
		"inventory": INVENTORY_UPGRADE,
		"id": "heavy_arc", "name": "Heavy Arc", "family": FAMILY_ABILITY,
		"tags": ["two_hand"], "rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Two-handed abilities cleave 1 more enemy per stack on the opening strike (up to 3 extra). Ability damage rises by about 7.4% at first, then less per stack.",
		"stats": {"ability_cleave": 1.0, "ability_damage_mult": 0.08}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_DAMAGE,
		"id": "momentum", "name": "Momentum", "family": FAMILY_ABILITY,
		"tags": ["two_hand"], "rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "About 15% more two-handed ability damage alone. Additional power adds less.",
		"stats": {"ability_damage_mult": 0.18}, "flags": {},
	},
	{
		"weapon_classes": Kit.STAFF,
		"inventory": INVENTORY_DAMAGE,
		"id": "heavy_robes", "name": "Heavy Robes", "family": FAMILY_ABILITY,
		"tags": ["staff"], "rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "About 17% more spell damage alone, with diminishing returns. Each robe slows movement by 3%.",
		"stats": {"move_mult": -0.03, "spell_damage_mult": 0.2},
		"flags": {},
	},
	{
		"weapon_classes": Kit.STAFF,
		"inventory": INVENTORY_ABILITY,
		"id": "spell_siphon", "name": "Spell Siphon", "family": FAMILY_ABILITY,
		"tags": ["staff"], "rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Attack spells have an 8% chance to queue a full cast at 5x speed. Shares a roll with Echo Cast. Stacks raise the chance; bonus attacks can chain.",
		"stats": {"ability_recast_chance": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.STAFF,
		"inventory": INVENTORY_UPGRADE,
		"id": "piercing_hex", "name": "Piercing Hex", "family": FAMILY_ABILITY,
		"tags": ["staff"], "rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Spell projectiles pierce 1 extra enemy per stack (up to 2 extra). Spell damage rises by about 7.4% at first, then less per stack.",
		"stats": {"ability_pierce": 1.0, "spell_damage_mult": 0.08}, "flags": {},
	},
	{
		"weapon_classes": Kit.STAFF, "requires": "spell_radius",
		"inventory": INVENTORY_UPGRADE,
		"id": "ember_spread", "name": "Ember Spread", "family": FAMILY_ABILITY,
		"tags": ["staff"], "rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Widen spell blasts and beams by up to 0.25 m at rank 1. Extra stacks add less. The bonus stays below half the original radius.",
		"stats": {"ability_radius": 0.35}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_UPGRADE,
		"id": "bulwark", "name": "Bulwark", "family": FAMILY_ABILITY,
		"tags": ["shield"], "rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "With your shield lowered, gain about a 4.5% chance to block a hit. Block bonuses stack with diminishing returns toward 75%.",
		"stats": {"passive_block_chance": 0.05}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE, "requires": "shield_proc",
		"inventory": INVENTORY_DAMAGE,
		"id": "shield_force", "name": "Shield Force", "family": FAMILY_ABILITY,
		"tags": ["shield"], "rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "About 13% more shield ability damage alone. Additional power adds less.",
		"stats": {"ability_damage_mult": 0.15}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_DAMAGE,
		"id": "spiral_shot", "name": "Spiral Shot", "family": FAMILY_ABILITY,
		"tags": ["bow"], "rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Normal arrows and bow ability shots fly in a spiral. Arrow damage rises by about 13% at first, then less per stack.",
		"stats": {"bow_spiral": 1.0, "arrow_damage_mult": 0.15}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_ABILITY,
		"id": "split_fletching", "name": "Split Fletching", "family": FAMILY_ABILITY,
		"tags": ["bow"], "rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Draws and bow abilities fire 1 extra arrow per stack at 25% damage (up to 2 extra). Arrow damage rises by about 5.7% at first, then less per stack.",
		"stats": {"arrow_split": 1.0, "arrow_damage_mult": 0.06}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_UPGRADE,
		"id": "bouncing_arrows", "name": "Bouncing Arrows", "family": FAMILY_ABILITY,
		"tags": ["bow"], "rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Arrows bounce once more per stack (up to 3 extra), retaining 70% damage per bounce. Arrow damage rises by about 5.7% at first, then less per stack.",
		"stats": {"projectile_bounce": 1.0, "arrow_damage_mult": 0.06}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_UPGRADE,
		"id": "homing_fletching", "name": "Homing Fletching", "family": FAMILY_ABILITY,
		"tags": ["bow"], "rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Normal arrows and bow ability shots seek the nearest enemy within 30 m. Each stack adds less steering than the last.",
		"stats": {"arrow_homing": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.PROJECTILE,
		"inventory": INVENTORY_UPGRADE,
		"id": "ricochet_rounds", "name": "Ricochet Rounds", "family": FAMILY_ABILITY,
		"tags": ["projectile"], "rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Arrows and spell projectiles gain 1 bounce per stack (up to 3 extra) at 70% damage per bounce. Speed rises by about 8.7% at first, then less per stack.",
		"stats": {"projectile_bounce": 1.0, "ability_speed_mult": 0.1}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL, "requires": "attack_proc",
		"inventory": INVENTORY_DAMAGE,
		"id": "overcharge", "name": "Overcharge", "family": FAMILY_ABILITY,
		"tags": ["any"], "rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "About 23% more ability damage alone. Shares the same curve as other ability power.",
		"stats": {"ability_damage_mult": 0.3}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL, "requires": "attack_proc",
		"inventory": INVENTORY_ABILITY,
		"id": "chain_cast", "name": "Chain Cast", "family": FAMILY_ABILITY,
		"tags": ["any"], "rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "Attack abilities have an 8% chance to queue a full attack at 5x speed. Shares a roll with Echo Cast. Stacks raise the chance; bonus attacks can chain.",
		"stats": {"ability_recast_chance": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.STAFF,
		"inventory": INVENTORY_DAMAGE,
		"id": "arcane_surge", "name": "Arcane Surge", "family": FAMILY_ABILITY,
		"tags": ["staff"], "rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "About 18% more spell damage alone. Spell and ability power share diminishing returns.",
		"stats": {"spell_damage_mult": 0.22}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_UPGRADE,
		"id": "shield_wall", "name": "Shield Wall", "family": FAMILY_ABILITY,
		"tags": ["shield"], "rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "With your shield lowered, gain about a 4.5% chance to block a hit. Block bonuses stack with diminishing returns toward 75%.",
		"stats": {"passive_block_chance": 0.05}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_ABILITY,
		"id": "whirlwind_edge", "name": "Whirlwind Edge", "family": FAMILY_ABILITY,
		"tags": ["two_hand"], "rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "Two-handed hits have about a 4.4% chance to hit other enemies within 2.5 m for 80% damage. Stacks raise the chance; crits double it up to 35%.",
		"stats": {"whirlwind_chance": 0.05}, "flags": {},
	},
	{
		"weapon_classes": Kit.RANGED, "requires": "string_bow",
		"inventory": INVENTORY_UPGRADE,
		"id": "magical_nock", "name": "Magical Nock", "family": FAMILY_ABILITY,
		"tags": ["bow"], "rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "Arrows nock automatically with a 0.3s base recovery. Draw speed rises by about 7% at first, then less per stack.",
		"stats": {"bow_no_nock": 1.0, "bow_draw_mult": 0.08}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_ABILITY,
		"id": "bloodstorm", "name": "Bloodstorm", "family": FAMILY_ABILITY,
		"tags": ["melee"], "rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "Melee hits roll separately for Bleed (20% of hit over 3s) and a whirlwind (80% to other enemies within 2.5 m). Chances start near 4.5% and 4.4%, rise with stacks and double on crits up to 50% and 35%.",
		"stats": {"bleed_chance": 0.05, "whirlwind_chance": 0.05}, "flags": {},
	},
	{
		"weapon_classes": Kit.STAFF,
		"inventory": INVENTORY_ABILITY,
		"id": "spellstorm", "name": "Spellstorm", "family": FAMILY_ABILITY,
		"tags": ["staff"], "rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "About +13% spell damage and an 8% chance on attack spells to queue a full cast at 5x speed. Both stack with diminishing returns. Bonus attacks can chain.",
		"stats": {"ability_recast_chance": 1.0, "spell_damage_mult": 0.15},
		"flags": {},
	},
	{
		"weapon_classes": Kit.RANGED,
		"inventory": INVENTORY_ABILITY,
		"id": "hunters_focus", "name": "Hunter's Focus", "family": FAMILY_ABILITY,
		"tags": ["bow"], "rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "Draws and bow abilities gain 1 extra arrow per stack at 25% damage (up to 2 extra) and a rising chance to chain a full attack at 5x speed, starting at about 8.5%.",
		"stats": {"arrow_split": 1.0, "extra_arrow_chance": 0.1}, "flags": {},
	},

	# --- perk: the body ------------------------------------------------------
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "stamina_on_kill", "name": "Stamina on Kill", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Restore 20 stamina per credited kill per stack, up to 200 at 10 stacks. Cannot exceed maximum stamina or restore stamina while dead or downed.",
		"stats": {"stamina_on_kill": 20.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "efficient_attacks", "name": "Efficient Attacks", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Weapon attacks use 5% less stamina per stack, up to 50% less. Spells and triggers use Efficient Abilities instead.",
		"stats": {"attack_stamina_reduction": 0.05}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "efficient_abilities", "name": "Efficient Abilities", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Spells and triggered abilities use 5% less stamina per stack, up to 50% less.",
		"stats": {"ability_stamina_reduction": 0.05}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "heal_on_kill", "name": "Heal on Kill", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Restore 2 HP per kill per stack, up to maximum health.",
		"stats": {"flat_heal_on_kill": 2.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "heal_on_hit", "name": "Heal on Hit", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Restore 1 HP per damaging hit per stack, up to maximum health. No cooldown.",
		"stats": {"flat_heal_on_hit": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "vitality", "name": "Vitality", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+10 maximum HP per stack.",
		"stats": {"max_hp_flat": 10.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "thick_blood", "name": "Thick Blood", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+8% base maximum HP per stack.",
		"stats": {"max_hp_mult": 0.08}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "fortified_plate", "name": "Fortified Plate", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Per stack: +6 maximum HP and restore 3% of maximum HP on each combat clear.",
		"stats": {"max_hp_flat": 6.0, "heal_on_clear": 0.03}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "field_dressing", "name": "Field Dressing", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Restore 6% of maximum HP per stack on each combat clear.",
		"stats": {"heal_on_clear": 0.06}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "blood_high", "name": "Blood High", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+20% damage per stack at 75% health or higher, before shared diminishing returns.",
		"stats": {"damage_high_hp_mult": 0.2}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "regenerator", "name": "Regenerator", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Regenerate 0.4 HP per second per stack for the first 60 seconds of each wave.",
		"stats": {"regen_hp_per_s": 0.4, "regen_window": 60.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "hard_target", "name": "Hard Target", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Take 5% less damage per stack. Combined damage reduction from upgrades caps at 75%.",
		"stats": {"damage_taken_mult": -0.05}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "speed_demon", "name": "Speed Demon", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+5% movement speed per stack.",
		"stats": {"move_mult": 0.05}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "crit_sharpshooter", "name": "Critical Sharpshooter",
		"family": FAMILY_PERK, "rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+4 percentage points of critical hit chance and +0.05 to the critical damage multiplier per stack.",
		"stats": {"crit_chance": 0.04, "crit_mult_flat": 0.05}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "lucky_charm", "name": "Lucky Charm", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+5 percentage points of critical hit chance per stack. " +
"Adds to other critical chance bonuses, up to the overall 85% cap.",
		"stats": {"crit_chance": 0.05}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "anti_crit", "name": "Anti Crit", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+13% damage and -5 percentage points of critical hit chance per stack.",
		"stats": {"damage_mult": 0.13, "crit_chance": -0.05}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "power_punch", "name": "Power Punch", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+0.20 to the critical damage multiplier per stack, starting from 2x.",
		"stats": {"crit_mult_flat": 0.2}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "collectors_bounty", "name": "Collector's Bounty",
		"family": FAMILY_PERK, "rarity": RARITY_UNCOMMON, "max_stacks": MAX_STACKS,
		"description": "+15% earned gold per stack from hits, kills, chests and clears. Clears use the party average.",
		"stats": {"currency_mult": 0.15}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "special_delivery", "name": "Special Delivery", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "One extra half-price item per stack at every stall, including this one. Favors upgrades you already own.",
		"stats": {"shop_offers": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "streamer_loot", "name": "Streamer Loot", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+1 luck per stack. Higher luck shifts reward rolls toward rarer tiers without unlocking new tiers.",
		"stats": {"luck": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "danger_close", "name": "Danger Close", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+15% damage per stack against enemies 6 m away or closer.",
		"stats": {"damage_close_mult": 0.15, "close_range": 6.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.PROJECTILE,
		"inventory": INVENTORY_DAMAGE,
		"id": "eagle_eye", "name": "Eagle Eye", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+12% damage per stack against enemies at least 12 m away.",
		"stats": {"damage_far_mult": 0.12, "far_range": 12.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL, "requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "mark_expert", "name": "Elemental Expert", "family": FAMILY_PERK,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "+4% hit damage per rank for each different status already on the target: Poison, Burn, Cold and Bleed.",
		"stats": {"damage_per_mark": 0.04}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL, "requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "lingering_pain", "name": "Lingering Pain", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+15% damage over time per rank. Strengthens Poison, Burn, Bleed, wounds and damaging fields, not the initial hit.",
		"stats": {"dot_damage_mult": 0.15}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL, "requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "cold_steel", "name": "Honed Steel", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+10% Physical damage per rank. Improves basic attacks, physical techniques and the Bleeds they inflict.",
		"stats": {"physical_damage_mult": 0.10}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL, "requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "fire_mastery", "name": "Fire Mastery", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+15% Fire damage per rank. Also strengthens Burn.",
		"stats": {"fire_damage_mult": 0.15}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL, "requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "ice_mastery", "name": "Ice Mastery", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+15% Ice damage per rank. Cold and freeze duration stay the same.",
		"stats": {"ice_damage_mult": 0.15}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL, "requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "nature_mastery", "name": "Nature Mastery", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+15% Nature damage per rank. Also strengthens Poison.",
		"stats": {"nature_damage_mult": 0.15}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL, "requires": "armed",
		"inventory": INVENTORY_ABILITY,
		"id": "flashover", "name": "Flashover", "family": FAMILY_PERK,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Kill a burning enemy for a 20% chance to ignite enemies within 3 m and deal 20% of the victim’s maximum HP per rank as Fire damage.",
		"stats": {"fire_burst_fraction": 0.20, "element_burst_chance": 0.20}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL, "requires": "armed",
		"inventory": INVENTORY_ABILITY,
		"id": "cold_snap", "name": "Cold Snap", "family": FAMILY_PERK,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Killing an enemy affected by Cold has a 20% chance to deal 5 Ice damage per rank and apply Cold to enemies within 3 m.",
		"stats": {"ice_burst_damage": 5.0, "element_burst_chance": 0.20}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL, "requires": "armed",
		"inventory": INVENTORY_ABILITY,
		"id": "rootburst", "name": "Rootburst", "family": FAMILY_PERK,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Killing a poisoned enemy has a 20% chance to unleash tree tendrils, dealing 20 Nature damage per rank and spreading Poison within 3 m.",
		"stats": {"nature_burst_damage": 20.0, "element_burst_chance": 0.20}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "featherstep", "name": "Featherstep", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Chance to dodge incoming hits. 12% at rank 1, about 43% at rank 10.",
		"stats": {"dodge_chance": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "health_is_power", "name": "Health Is Power", "family": FAMILY_PERK,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Each stack adds 1% damage per 10 current HP, before shared diminishing returns.",
		"stats": {"damage_per_hp": 0.01}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "money_is_power", "name": "Money Is Power", "family": FAMILY_PERK,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "+2% damage per 100 unspent gold per stack, before shared diminishing returns.",
		"stats": {"damage_per_gold": 0.02}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "checklist", "name": "Checklist", "family": FAMILY_PERK,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Each stack adds 1% damage per 20 kills this run, before shared diminishing returns.",
		"stats": {"damage_per_kill": 0.01}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "gemstone", "name": "Gemstone", "family": FAMILY_PERK,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Each stack adds 10% damage per combat floor cleared this run, before shared diminishing returns.",
		"stats": {"damage_per_island": 0.1}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "collector", "name": "Collector", "family": FAMILY_PERK,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Each stack adds 2% damage per active upgrade stack, including Collector itself, before shared diminishing returns.",
		"stats": {"damage_per_stack": 0.02}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_DAMAGE,
		"id": "damage_aura", "name": "Damage Aura", "family": FAMILY_PERK,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Enemies within 3.5 m take 4 Nature damage per second per stack.",
		"stats": {"aura_damage": 4.0, "aura_radius": 3.5}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "shockwave", "name": "Shockwave", "family": FAMILY_PERK,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "When hurt, return 30% of the damage per stack to enemies within 4 m.",
		"stats": {"shock_on_hurt": 0.3, "shock_radius": 4.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_DAMAGE,
		"id": "exploding_enemies", "name": "Exploding Enemies",
		"family": FAMILY_PERK, "rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Kills explode for 8% of the victim's maximum HP per stack in a 3 m circle.",
		"stats": {"explode_on_kill": 0.08, "explode_radius": 3.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "big_chests", "name": "Big Chests", "family": FAMILY_PERK,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Choose from 1 more upgrade card per stack in chest drafts (up to 2 extra). Every stack adds 4% earned gold.",
		"stats": {"chest_offers": 1.0, "currency_mult": 0.04}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "crit_blast", "name": "Critical Blast", "family": FAMILY_PERK,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Critical hits deal 20% of their damage per stack to other enemies within 2.5 m.",
		"stats": {"crit_burst": 0.2, "crit_burst_radius": 2.5}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "mega_crit", "name": "Mega Crit", "family": FAMILY_PERK,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Critical hits can deal an extra 1× base damage. The chance rises from 13.75% at rank 1 to about 42% at rank 10.",
		"stats": {"mega_crit_chance": 1.0, "mega_crit_mult": 3.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "bonus_chest", "name": "Buried Cache", "family": FAMILY_PERK,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "On combat clear, roll for an extra cache: about 19% at rank 1 and 58% at rank 10. Only the party’s best chance counts.",
		"stats": {"chest_chance": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "rolling_start", "name": "Rolling Start", "family": FAMILY_PERK,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "+6% roll speed per stack. Faster rolls carry you further.",
		"stats": {"roll_speed": 0.06}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "hunter_pace", "name": "Hunter's Pace", "family": FAMILY_PERK,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "+7% movement speed per stack, for walking and sprinting.",
		"stats": {"move_mult": 0.07}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "low_slide", "name": "Low Slide", "family": FAMILY_PERK,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Slides last 7% longer per stack.",
		"stats": {"slide_duration": 0.07}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "slipstream", "name": "Slipstream", "family": FAMILY_PERK,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "+6% slide speed per stack.",
		"stats": {"slide_speed": 0.06}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "rare_treasure", "name": "Rare Treasure", "family": FAMILY_PERK,
		"rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "Kills can leave a card. 2.4% chance at rank 1, about 8.6% at rank 10.",
		"stats": {"drop_chance": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "level_up", "name": "Level Up", "family": FAMILY_PERK,
		"rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "Each combat clear has a 10% chance per stack to raise a random eligible ability or other non-Greed upgrade by 1 rank.",
		"stats": {"levelup_per_island": 0.1}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "bonus_chests", "name": "Bonus Chests", "family": FAMILY_PERK,
		"rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "Each kill adds 1% per stack toward a bonus chest. Blood Spawn and spiderlings don’t count. Only the party’s highest rank applies.",
		"stats": {"extra_chest_kills": 0.01}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "care_package", "name": "Care Package", "family": FAMILY_PERK,
		"rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "+5% chance per stack of an extra cache on combat clear. Adds to Hoarder and Faulty Chests. Buried Cache rolls separately.",
		"stats": {"extra_chest_islands": 0.05}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "faulty_chests", "name": "Faulty Chests", "family": FAMILY_PERK,
		"rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "After a chest draft, collect 1 unchosen card per stack (up to 2). Each stack also adds 3% to the chance of an extra cache on combat clear.",
		"stats": {"keep_offer": 1.0, "extra_chest_islands": 0.03}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_DAMAGE,
		"id": "conducting_bodies", "name": "Conducting Bodies",
		"family": FAMILY_PERK, "rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"ready": false,
		"description": "Kills apply 25 Storm to enemies within 5 m.",
		"stats": {"death_marks.storm": 25.0, "death_mark_radius": 5.0},
		"flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "long_roll", "name": "Long Roll", "family": FAMILY_PERK,
		"rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "+0.5 m of roll distance per stack, without changing roll time.",
		"stats": {"roll_distance": 0.5}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "thoroughbred", "name": "Thoroughbred", "family": FAMILY_PERK,
		"rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "+9% movement speed per stack.",
		"stats": {"move_mult": 0.09}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "ground_skimmer", "name": "Ground Skimmer", "family": FAMILY_PERK,
		"rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "+8% slide speed and duration per stack.",
		"stats": {"slide_speed": 0.08, "slide_duration": 0.08}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "glass_cannon", "name": "Glass Cannon", "family": FAMILY_PERK,
		"rarity": RARITY_GREED, "max_stacks": MAX_STACKS,
		"description": "+25% damage and -8% maximum HP per stack.",
		"stats": {"damage_mult": 0.25, "max_hp_mult": -0.08}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "rising_star", "name": "Rising Star", "family": FAMILY_PERK,
		"rarity": RARITY_GREED, "max_stacks": MAX_STACKS,
		"description": "Per stack: +25% earned gold, but the party faces larger waves (+10% enemy budget).",
		"stats": {"currency_mult": 0.25, "enemy_count_mult": 0.1}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "juggernaut", "name": "Juggernaut", "family": FAMILY_PERK,
		"rarity": RARITY_GREED, "max_stacks": MAX_STACKS,
		"description": "Per stack: +15% maximum HP, but the party faces larger waves (+10% enemy budget).",
		"stats": {"max_hp_mult": 0.15, "enemy_count_mult": 0.1}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "up_the_ante", "name": "Up The Ante", "family": FAMILY_PERK,
		"rarity": RARITY_GREED, "max_stacks": MAX_STACKS,
		"description": "Per stack: +25% damage, but waves grow larger (+12% enemy budget) and enemies move 5% faster.",
		"stats": {"damage_mult": 0.25, "enemy_count_mult": 0.12, "enemy_speed_mult": 0.05}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "double_trouble", "name": "Double Trouble", "family": FAMILY_PERK,
		"rarity": RARITY_GREED, "max_stacks": MAX_STACKS,
		"description": "+18% maximum HP and +12% enemy HP per stack.",
		"stats": {"max_hp_mult": 0.18, "enemy_health_mult": 0.12}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "bribe", "name": "Bribe", "family": FAMILY_PERK,
		"rarity": RARITY_GREED, "max_stacks": MAX_STACKS,
		"description": "+20% maximum HP per stack. Each hit taken costs the party 4 gold per stack.",
		"stats": {"max_hp_mult": 0.2, "gold_on_hit_taken": 4.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "damage_seeker", "name": "Damage Seeker", "family": FAMILY_PERK,
		"rarity": RARITY_GREED, "max_stacks": MAX_STACKS,
		"description": "+30% damage per stack. Each hit taken costs 1 maximum HP per stack for this run, down to 25% of base HP or 25 HP, whichever is higher.",
		"stats": {"damage_mult": 0.3, "max_hp_flat_on_hit": -1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "brute_force", "name": "Brute Force", "family": FAMILY_PERK,
		"rarity": RARITY_GREED, "max_stacks": MAX_STACKS,
		"description": "+25% outgoing damage and +12% incoming damage per stack.",
		"stats": {"damage_mult": 0.25, "damage_taken_mult": 0.12}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "slippery_slope", "name": "Slippery Slope", "family": FAMILY_PERK,
		"rarity": RARITY_GREED, "max_stacks": MAX_STACKS,
		"description": "Per stack: +35% earned gold, but standing still in combat drains 1% of maximum HP per second. Minimum drain: 1 HP every 0.25s.",
		"stats": {"currency_mult": 0.35, "standing_drain": 0.01}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "hoarder", "name": "Hoarder", "family": FAMILY_PERK,
		"rarity": RARITY_GREED, "max_stacks": MAX_STACKS,
		"description": "+10% chance per stack of an extra cache on combat clear, but 1 fewer card per stack in chest drafts (up to 2 fewer).",
		"stats": {"extra_chest_islands": 0.1, "chest_offers": -1.0},
		"flags": {},
	},
	{
		"weapon_classes": Kit.MELEE,
		"inventory": INVENTORY_UPGRADE,
		"id": "bloodthirst", "name": "Bloodthirst", "family": FAMILY_PERK,
		"rarity": RARITY_GREED, "max_stacks": MAX_STACKS,
		"description": "Heal for 3% of melee damage per stack. You can’t use medicine, regenerate HP or receive healing from upgrades on clear.",
		"stats": {"melee_lifesteal": 0.03}, "flags": {"bloodthirst": true},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "cursed_arsenal", "name": "Cursed Arsenal", "family": FAMILY_PERK,
		"rarity": RARITY_GREED, "max_stacks": MAX_STACKS,
		"description": "+32% weapon damage at the cost of 6% maximum HP per stack.",
		"stats": {"damage_mult": 0.32, "proc_coeff_mult": 0.1, "max_hp_mult": -0.06}, "flags": {},
	},

	# --- relic: one unique rule each -----------------------------------------
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "coral_amulet", "name": "Coral Amulet", "family": FAMILY_RELIC,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+10% chance per stack of one extra upgrade from a cache or boss hoard. Does not add choices.",
		"stats": {"chest_mods": 0.1}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_UPGRADE,
		"id": "adrenaline_amulet", "name": "Adrenaline Amulet",
		"family": FAMILY_RELIC, "rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+10% attack rate per stack for 4 seconds after a kill. Further kills refresh the timer.",
		"stats": {"attack_on_kill": 0.1}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "ring_of_defense", "name": "Ring Of Defense", "family": FAMILY_RELIC,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "Take 6% less damage per stack. Combined damage reduction from upgrades caps at 75%.",
		"stats": {"damage_taken_mult": -0.06}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_UPGRADE,
		"id": "turbo_ring", "name": "Turbo Ring", "family": FAMILY_RELIC,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "+3% attack rate per stack for each combat floor cleared this run, with diminishing returns toward +75%.",
		"stats": {"attack_per_island": 0.03}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "ring_of_fury", "name": "Ring Of Fury", "family": FAMILY_RELIC,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "+15% damage per stack for 4 seconds after a kill. Further kills refresh the timer.",
		"stats": {"damage_on_kill": 0.15}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "ring_of_precision", "name": "Ring Of Precision",
		"family": FAMILY_RELIC, "rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "+0.25 to the critical damage multiplier per stack.",
		"stats": {"crit_mult_flat": 0.25}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_DAMAGE,
		"id": "fire_ring", "name": "Fire Ring", "family": FAMILY_RELIC,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS, "ready": false,
		"description": "+150% Burn potency, but you can no longer apply Chill.",
		"stats": {"mark_potency.burn": 1.5, "mark_lockout.chill": 1.0},
		"flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "ring_of_value", "name": "Ring Of Value", "family": FAMILY_RELIC,
		"rarity": RARITY_EPIC, "max_stacks": MAX_STACKS,
		"description": "4% off wares and training per stack, up to 40%. Stacks with half-price deliveries. Greed prices are fixed.",
		"stats": {"shop_discount": 0.04}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "ring_of_protection", "name": "Ring Of Protection",
		"family": FAMILY_RELIC, "rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"ready": false,
		"description": "Take 75% less damage from marks.",
		"stats": {"mark_damage_taken_mult": -0.75}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "ring_of_swiftness", "name": "Ring Of Swiftness",
		"family": FAMILY_RELIC, "rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "+6% movement speed and +0.3 m roll distance per stack.",
		"stats": {"move_mult": 0.06, "roll_distance": 0.3}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "ring_of_luck", "name": "Ring Of Luck", "family": FAMILY_RELIC,
		"rarity": RARITY_LEGENDARY, "max_stacks": MAX_STACKS,
		"description": "+1 luck per stack. Reward rolls favor rarer tiers.",
		"stats": {"luck": 1.0, "proc_coeff_mult": 0.1}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "ring_of_tankiness", "name": "Ring Of Tankiness",
		"family": FAMILY_RELIC, "rarity": RARITY_GREED, "max_stacks": MAX_STACKS,
		"description": "+20% maximum HP and -4% movement speed per stack.",
		"stats": {"max_hp_mult": 0.2, "move_mult": -0.04}, "flags": {},
	},

	# Travel and fortune: these cards fit any carrier.
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "double_jump", "name": "Double Jump", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+1 air jump per stack (up to five extra). Every stack adds 2% movement speed. Landing restores all jumps.",
		"stats": {"air_jumps": 1.0, "move_mult": 0.02}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_DAMAGE,
		"id": "damage_slide", "name": "Damage Slide", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "A grounded slide deals 12 damage per stack to each enemy you slide into, once per slide.",
		"stats": {"slide_damage": 12.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_ABILITY,
		"id": "lucky_single", "name": "Lucky Single", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Nonlethal direct hits have a 3% chance per stack to queue a full attack at 5x speed. Higher tiers roll first. Bonuses can chain.",
		"stats": {"echo_one_chance": 0.03}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_ABILITY,
		"id": "lucky_pair", "name": "Lucky Pair", "family": FAMILY_PERK,
		"rarity": RARITY_UNCOMMON, "max_stacks": MAX_STACKS,
		"description": "Nonlethal direct hits have a 1.8% chance per stack to queue 2 full attacks at 5x speed. Triples roll first. Bonuses can chain.",
		"stats": {"echo_two_chance": 0.018}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_ABILITY,
		"id": "lucky_triple", "name": "Lucky Triple", "family": FAMILY_PERK,
		"rarity": RARITY_RARE, "max_stacks": MAX_STACKS,
		"description": "Nonlethal direct hits have a 1.2% chance per stack to queue 3 full attacks at 5x speed instead of singles or pairs. Bonuses can chain.",
		"stats": {"echo_three_chance": 0.012}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "salvagers_luck", "name": "Salvager's Luck", "family": FAMILY_PERK,
		"rarity": RARITY_UNCOMMON, "max_stacks": MAX_STACKS,
		"description": "+5% chance per stack to find a personal upgrade card in a relic you break.",
		"stats": {"relic_card_chance": 0.05}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "hunters_luck", "name": "Hunter's Luck", "family": FAMILY_PERK,
		"rarity": RARITY_RARE, "max_stacks": MAX_STACKS,
		"description": "Your kills have a 1% chance per stack to drop a personal upgrade card (5% for large foes, elites and bosses). Spiderlings and self-destructing Blood Spawn don’t count.",
		"stats": {"mob_card_chance": 0.01}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "rich_ground", "name": "Rich Ground", "family": FAMILY_RELIC,
		"rarity": RARITY_RARE, "max_stacks": MAX_STACKS,
		"description": "One extra breakable relic per stack on future combat floors. Only the party's strongest Rich Ground counts.",
		"stats": {"relic_extra": 1.0}, "flags": {},
	},

	{
		"weapon_classes": Kit.ALL, "requires": "armed", "inventory": INVENTORY_ABILITY,
		"id": "double_throw", "name": "Double Skill", "family": FAMILY_ABILITY,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "10% chance per rank to use your equipped skill twice. No extra stamina or charges.",
		"stats": {"double_throw_chance": 0.10}, "flags": {},
	},
	{
		"weapon_classes": Kit.MELEE, "inventory": INVENTORY_ABILITY,
		"id": "melee_throw", "name": "Melee Reflex", "family": FAMILY_ABILITY,
		"rarity": RARITY_UNCOMMON, "max_stacks": MAX_STACKS,
		"description": "Melee hits have a 5% chance per rank to use F (or G if F isn't ready) on the farthest other enemy within 12 m, or the victim if alone. Normal cost and cooldown.",
		"stats": {"melee_throw_chance": 0.05}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL, "requires": "armed", "inventory": INVENTORY_DAMAGE,
		"id": "cold_throw", "name": "Cold Skill", "family": FAMILY_ABILITY,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Each hit from your equipped skill inflicts one stack of Cold per rank. Three stacks freeze the enemy.",
		"stats": {"throw_cold": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL, "requires": "armed", "inventory": INVENTORY_DAMAGE,
		"id": "fire_throw", "name": "Fire Skill", "family": FAMILY_ABILITY,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Each hit from your equipped skill inflicts one stack of Burn per rank.",
		"stats": {"throw_fire": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL, "requires": "armed", "inventory": INVENTORY_DAMAGE,
		"id": "nature_throw", "name": "Nature Skill", "family": FAMILY_ABILITY,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Each hit from your equipped skill inflicts one stack of Poison per rank.",
		"stats": {"throw_nature": 1.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL, "requires": "armed", "inventory": INVENTORY_UPGRADE,
		"id": "quick_throw", "name": "Quick Skill", "family": FAMILY_ABILITY,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Cuts your equipped skill’s base cooldown by 10% per rank, down to 0.25 seconds.",
		"stats": {"throw_cooldown_reduction": 0.10}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL, "inventory": INVENTORY_DAMAGE,
		"id": "level_up_skill", "name": "Level Up Skill", "family": FAMILY_ABILITY,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+1 level to both F and G skills, up to level 11. Each skill gains its own bonus. Levels carry over when you switch skills.",
		"stats": {"skill_level": 1.0}, "flags": {},
	},

	# Explicit bargains. The separate terms price the stall and compose the
	# ordinary card description, so its warning is the one in the inventory.
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "red_ledger", "name": "Red Ledger", "family": FAMILY_RELIC,
		"rarity": RARITY_GREED, "manual_offer": true, "max_stacks": 1,
		"benefit": "+35% outgoing damage", "cost": "+35% damage taken",
		"stats": {"compact_damage_factor": 1.35, "damage_taken_mult": 0.35}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "lead_lining", "name": "Lead Lining", "family": FAMILY_RELIC,
		"rarity": RARITY_GREED, "manual_offer": true, "max_stacks": 1,
		"benefit": "+50% max HP", "cost": "−25% movement speed",
		"stats": {"max_hp_mult": 0.50, "move_mult": -0.25}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "banquet_bell", "name": "Banquet Bell", "family": FAMILY_RELIC,
		"rarity": RARITY_GREED, "manual_offer": true, "max_stacks": 1,
		"benefit": "+25% max HP", "cost": "Larger waves (+30% enemy budget)",
		"stats": {"max_hp_mult": 0.25, "enemy_count_mult": 0.30}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "riot_oath", "name": "Riot Oath", "family": FAMILY_RELIC,
		"rarity": RARITY_GREED, "manual_offer": true, "max_stacks": 1,
		"benefit": "+30% outgoing damage", "cost": "Larger waves (+30% enemy budget)",
		"stats": {"compact_damage_factor": 1.30, "enemy_count_mult": 0.30}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_DAMAGE,
		"id": "slow_hammer", "name": "Slow Hammer", "family": FAMILY_RELIC,
		"rarity": RARITY_GREED, "manual_offer": true, "max_stacks": 1,
		"benefit": "1.5× damage", "cost": "0.5× attack rate",
		"stats": {"compact_damage_factor": 1.5, "compact_rate_factor": 0.5}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_UPGRADE,
		"id": "glass_springs", "name": "Glass Springs", "family": FAMILY_RELIC,
		"rarity": RARITY_GREED, "manual_offer": true, "max_stacks": 1,
		"benefit": "1.5× attack rate", "cost": "0.5× damage",
		"stats": {"compact_rate_factor": 1.5, "compact_damage_factor": 0.5}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "misers_tithe", "name": "Miser's Tithe", "family": FAMILY_RELIC,
		"rarity": RARITY_GREED, "manual_offer": true, "max_stacks": 1,
		"benefit": "+50% earned gold", "cost": "The party loses 12 gold per hit you take",
		"stats": {"currency_mult": 0.50, "gold_on_hit_taken": 12.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"requires": "armed",
		"inventory": INVENTORY_UPGRADE,
		"id": "hollow_crown", "name": "Hollow Crown", "family": FAMILY_RELIC,
		"rarity": RARITY_GREED, "manual_offer": true, "max_stacks": 1,
		"benefit": "+50% attack rate", "cost": "−45% max HP",
		"stats": {"attack_mult": 0.50, "max_hp_mult": -0.45}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "copper_lungs", "name": "Copper Lungs", "family": FAMILY_RELIC,
		"rarity": RARITY_GREED, "manual_offer": true, "max_stacks": 1,
		"benefit": "+25% movement speed", "cost": "+50% damage taken",
		"stats": {"move_mult": 0.25, "damage_taken_mult": 0.50}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "black_contract", "name": "Black Contract", "family": FAMILY_RELIC,
		"rarity": RARITY_GREED, "manual_offer": true, "max_stacks": 1,
		"benefit": "No benefit", "cost": "−50% earned gold; enemies gain 40% HP",
		"stats": {"currency_mult": -0.50, "enemy_health_mult": 0.40}, "flags": {},
	},

	# Percentage stamina perks.
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "deep_reserves", "name": "Deep Reserves", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "+10% base maximum stamina per stack, up to +100%. Increasing the maximum does not refill stamina.",
		"stats": {"max_stamina_mult": 0.10}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL,
		"inventory": INVENTORY_UPGRADE,
		"id": "victors_breath", "name": "Victor's Breath", "family": FAMILY_PERK,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Restore 20 stamina per credited kill per stack, up to 200 at 10 stacks. Stacks with Stamina on Kill. No effect while dead or downed.",
		"stats": {"stamina_on_kill": 20.0}, "flags": {},
	},
	{
		"weapon_classes": Kit.ALL, "inventory": INVENTORY_UPGRADE,
		"id": "efficient_skill", "name": "Efficient Skill", "family": FAMILY_ABILITY,
		"rarity": RARITY_COMMON, "max_stacks": MAX_STACKS,
		"description": "Both skills cost 8 less stamina per rank after other discounts, down to zero.",
		"stats": {"skill_stamina_flat": 8.0}, "flags": {},
	},
]

static var _by_id: Dictionary = {}
static var _all_rows: Array[Dictionary] = []
static var _automatic_rows: Array[Dictionary] = []
static var _compact_ids: Array[String] = []
static var _live_rows: Array[Dictionary] = []
static var _surfaces: Dictionary = {}   # mod id -> Array[String] of chest surfaces
static var _built := false


static func _ensure() -> void:
	if _built:
		return
	_built = true
	_by_id.clear()
	_surfaces.clear()
	for template in MODS:
		var row: Dictionary = template
		var manual := bool(row.get("manual_offer", false))
		if manual:
			row = row.duplicate()
			row["description"] = "%s. Cost: %s." % [row.benefit, row.cost]
			row.make_read_only()
		_all_rows.append(row)
		var id := str(row.id)
		_by_id[id] = row
		_surfaces[id] = _surfaces_for(row)
		if ready_of(id):
			_live_rows.append(row)
			if manual:
				_compact_ids.append(id)
			else:
				_automatic_rows.append(row)
	_all_rows.make_read_only()
	_automatic_rows.make_read_only()
	_compact_ids.make_read_only()
	_live_rows.make_read_only()


static func all() -> Array:
	_ensure()
	return _all_rows


## Ready bargains for explicit merchant/admin choice; never a random grant.
static func compact_ids() -> Array[String]:
	_ensure()
	return _compact_ids


## The player-facing pool before tier, surface, hand and stack restrictions.
## `all()` still includes pending designs for saved IDs and the admin console.
static func live_rows() -> Array[Dictionary]:
	_ensure()
	return _live_rows


static func get_mod(mod_id: String) -> Dictionary:
	_ensure()
	return _by_id.get(mod_id, {})


static func has(mod_id: String) -> bool:
	_ensure()
	return _by_id.has(mod_id)


## Rows whose keys have no gameplay consumer stay off every reward surface.
static func ready_of(mod_id: String) -> bool:
	var row := get_mod(mod_id)
	return int(row.get("weapon_classes", 0)) > 0 and bool(row.get("ready", true))


static func family_of(mod_id: String) -> String:
	return str(get_mod(mod_id).get("family", FAMILY_PERK))


static func inventory_group_of(mod_id: String) -> String:
	return str(get_mod(mod_id).get("inventory", ""))


## The verb a kit row upgrades - skill, roll, guard, parry - or "" for a row in
## another family. The active ability catalog is `ability_rules.gd`; this is the
## category its kit upgrades belong to.
static func verb_of(mod_id: String) -> String:
	if family_of(mod_id) != FAMILY_ABILITY:
		return ""
	return str(VERB_TAGS.get(mod_id, ""))


## The ability-family tags a row applies to: bow, sword, two_hand, dagger,
## staff, shield, any, melee or ranged. Kit actions use verb_of instead.
## Rows outside the ability family have no tags and are not carrier-specific.
static func tags_of(mod_id: String) -> Array[String]:
	var out: Array[String] = []
	var raw: Variant = get_mod(mod_id).get("tags", [])
	if raw is Array:
		for tag in raw:
			out.append(str(tag))
	return out


static func family_label_of(mod_id: String) -> String:
	var family := family_of(mod_id)
	var label := str(FAMILY_LABEL.get(family, "PERK"))
	if family != FAMILY_ABILITY:
		return label
	var verb := verb_of(mod_id)
	if not verb.is_empty():
		return "%s  ·  %s" % [label, verb.to_upper()]
	var tags := tags_of(mod_id)
	if not tags.is_empty():
		var shown := PackedStringArray()
		for tag in tags:
			shown.append(tag.to_upper())
		return "%s  ·  %s" % [label, " / ".join(shown)]
	return label


static func rarity_of(mod_id: String) -> String:
	return str(get_mod(mod_id).get("rarity", RARITY_COMMON))


static func name_of(mod_id: String) -> String:
	return str(get_mod(mod_id).get("name", mod_id))


## A legacy or admin-granted stack can be inspected even when it isn't a
## reward. Don't present its design text as a working effect on a held card.
static func description_of(mod_id: String) -> String:
	if not ready_of(mod_id):
		return "Unavailable in the upgrade pool."
	return str(get_mod(mod_id).get("description", ""))


static func max_stacks(mod_id: String) -> int:
	return maxi(1, int(get_mod(mod_id).get("max_stacks", 1)))


# --- the ladder -------------------------------------------------------------

## The tier roll an island stands on, before luck or a source's own gate.
static func ladder_for(island: int) -> Dictionary:
	return LADDER[clampi(island, 1, LADDER.size()) - 1]


## Which tiers a cache, stall or hoard can sell, regardless of luck.
##
## A source is not a surface: a surface is what a gate promises, a source is where
## an unpromised row comes from.
static func source_tiers(source: String, island: int) -> Array[String]:
	var out: Array[String] = []
	match source:
		SOURCE_STALL:
			out.append_array([RARITY_COMMON, RARITY_UNCOMMON, RARITY_RARE])
			out.append(RARITY_EPIC)
			if island >= 2:
				out.append(RARITY_LEGENDARY)
				out.append(RARITY_GREED)
			return out
		SOURCE_HOARD:
			out.append(RARITY_EPIC)
			out.append(RARITY_LEGENDARY)
			if island >= 2:
				out.append(RARITY_GREED)
			return out
		_:
			# The cache: commons and epics always, a legendary from island 4, greed
			# from island 2. A gate's chest never rolls this - it promises one
			# surface at one tier and lays out exactly that.
			out.append_array([RARITY_COMMON, RARITY_UNCOMMON, RARITY_RARE])
			out.append(RARITY_EPIC)
			if island >= 4:
				out.append(RARITY_LEGENDARY)
			if island >= 2:
				out.append(RARITY_GREED)
			return out


## The weights one source's roll uses inside the tiers it sells: the island's
## ladder row, bent by luck. Mass the ladder puts outside the band is never
## invented, and a band the ladder cannot price at all is priced evenly rather
## than left empty - that empty band was what stood a legendary chest on island
## one with nothing in it. The result sums to 100.
static func tier_weights(tiers: Array, luck: int, island: int,
		greedy: bool = false) -> Dictionary:
	var row := ladder_for(island)
	var shift := float(maxi(0, luck))
	var common := maxf(0.0, float(row.common) - LUCK_COMMON_TO_EPIC * shift)
	var epic := maxf(0.0, float(row.epic) + LUCK_COMMON_TO_EPIC * shift
		- LUCK_EPIC_TO_LEGENDARY * shift)
	var unluck := float(row.legendary) + LUCK_EPIC_TO_LEGENDARY * shift
	var legendary := clampf(unluck, 0.0, LUCK_LEGENDARY_CAP)
	# A source that quarters the legendary's weight gives the difference back to
	# the epics: the design's 4% is a share of a hundred, not of eighty-eight.
	epic += maxf(0.0, unluck - legendary)
	# The greed share is carved out of the commons and epics, never out of the
	# legendary: the chest's 4% is the design's own figure and it stays 4%.
	if greedy and common + epic > 0.0:
		var take := minf(GREED_SHARE, common + epic)
		var pool := common + epic
		common -= take * (common / pool)
		epic -= take * (epic / pool)
	# Split weight only where these grades are actually sold. Thus a
	# hoard keeps its old odds, and neither Greed nor the ceiling is diluted.
	var uncommon := common * 0.25 if tiers.has(RARITY_UNCOMMON) else 0.0
	var rare := epic / 3.0 if tiers.has(RARITY_RARE) else 0.0
	var raw := {
		RARITY_COMMON: common - uncommon,
		RARITY_UNCOMMON: uncommon,
		RARITY_RARE: rare,
		RARITY_EPIC: epic - rare,
		RARITY_LEGENDARY: legendary,
		RARITY_GREED: GREED_SHARE if greedy else 0.0,
	}
	var out: Dictionary = {}
	for tier in tiers:
		var weight := float(raw.get(str(tier), 0.0))
		if weight > 0.0:
			out[str(tier)] = weight
	if out.is_empty():
		for tier in tiers:
			out[str(tier)] = 100.0 / float(maxi(1, tiers.size()))
		return out
	out = _normalise(out)
	# The cap is a share of the finished roll, so it is applied after the roll is
	# a hundred: four stacks of luck must still leave commons to find. The mass it
	# frees goes to another tier the band actually sells - a band of the ceiling
	# alone has nowhere to put it, and the promise is the ceiling.
	var held := float(out.get(RARITY_LEGENDARY, 0.0))
	if held > LUCK_LEGENDARY_CAP:
		for other in [RARITY_EPIC, RARITY_RARE, RARITY_UNCOMMON, RARITY_COMMON, RARITY_GREED]:
			if out.has(other):
				out[RARITY_LEGENDARY] = LUCK_LEGENDARY_CAP
				out[other] = float(out[other]) + held - LUCK_LEGENDARY_CAP
				break
	return out


static func _normalise(weights: Dictionary) -> Dictionary:
	var total := 0.0
	for tier in weights:
		total += float(weights[tier])
	if total <= 0.0:
		return {}
	var out: Dictionary = {}
	for tier in weights:
		out[str(tier)] = float(weights[tier]) * 100.0 / total
	return out


## Soft cap: a slow opening, half the 360-gold bonus by the Forest boss,
## then diminishing increases in the Cave. The bonus is in quarter-price units.
static func level_bonus(level: int) -> int:
	var depth := maxf(0.0, level - 1.0) / 9.0
	return roundi(360.0 * depth * depth / (1.0 + depth * depth))


static func stall_price(tier: String, level: int) -> int:
	return int(BASE_PRICE[tier]) + 4 * level_bonus(level)


## Even a half-price delivery with the full 40% discount costs 30% of list.
static func sell_price(tier: String, level: int) -> int:
	match tier:
		"normal":
			tier = RARITY_COMMON
		"magic":
			tier = RARITY_UNCOMMON
		"unique":
			return int(stall_price(RARITY_LEGENDARY, level) * 1.4 / 4.0)
	if tier not in STANDARD_TIERS: return 0
	return int(stall_price(tier, level) / 4)


# --- one unpromised shelf ---------------------------------------------------

## `count` distinct rows off a source nobody promised, for one body: the island's
## ladder picks the tier among the ones the source sells, luck bends the weights,
## and `exclude` drops the rows the body has spent. This is the cache, the stall,
## and the hoard - every roll that is *not* a promise.
##
## A gate's chest never comes through here: its tier is settled on the label.
static func roll_shelf(rng: RandomNumberGenerator, source: String, island: int,
		count: int = 3, luck: int = 0, exclude: Array = [],
		carrier_tags: Array = []) -> Array[String]:
	_ensure()
	var allowed := source_tiers(source, island)
	var out: Array[String] = []
	if allowed.is_empty() or count <= 0:
		return out
	var weights := tier_weights(allowed, luck, island, allowed.has(RARITY_GREED))
	var taken: Dictionary = {}
	for id in exclude:
		taken[str(id)] = true
	while out.size() < count and not weights.is_empty():
		var tier := _roll_tier(rng, weights)
		if tier.is_empty():
			break
		var id := _pick_in_tier(rng, tier, taken, carrier_tags)
		if id.is_empty():
			# That tier has nothing left to offer this body: drop it and roll the
			# rest rather than spend the count on a dead card.
			weights.erase(tier)
			weights = _normalise(weights)
			continue
		out.append(id)
		taken[id] = true
	return out


## `count` distinct rows of one tier and one surface off a fixed `taken` set: the
## only way a card chest deals. A fixed tier is a promise, so no ladder is read.
static func _take_rows(rng: RandomNumberGenerator, surface: String, tier: String,
		count: int, taken: Dictionary, carrier_tags: Array = []) -> Array[String]:
	var out: Array[String] = []
	while out.size() < count:
		var id := _pick_in_tier(rng, tier, taken, carrier_tags, surface)
		if id.is_empty():
			break
		out.append(id)
		taken[id] = true
	return out


static func _roll_tier(rng: RandomNumberGenerator, weights: Dictionary) -> String:
	var total := 0.0
	for tier in weights:
		total += float(weights[tier])
	if total <= 0.0:
		return ""
	var roll := rng.randf_range(0.0, total)
	var walked := 0.0
	var last := ""
	for tier in weights:
		last = str(tier)
		walked += float(weights[tier])
		if roll <= walked:
			return str(tier)
	return last


static func _pick_in_tier(rng: RandomNumberGenerator, tier: String,
		taken: Dictionary, carrier_tags: Array = [],
		chest_surface: String = "") -> String:
	_ensure()
	var pool: Array[String] = []
	for row in _automatic_rows:
		var id := str(row.id)
		if str(row.rarity) != tier or taken.has(id):
			continue
		if not in_chest_surface(id, chest_surface):
			continue
		if not row_fits_carrier(id, carrier_tags):
			continue
		pool.append(id)
	if pool.is_empty():
		return ""
	return pool[rng.randi_range(0, pool.size() - 1)]


## A boss's hoard: `count` mods with one legendary guaranteed. The guarantee is
## not a roll - the ladder prices the rest, the boss pays the ceiling. So the
## ladder rolls `count - 1` and the legendary is the row that is written down.
static func hoard(rng: RandomNumberGenerator, count: int, luck: int, island: int,
		exclude: Array = [], carrier_tags: Array = []) -> Array[String]:
	var out := roll_shelf(rng, SOURCE_HOARD, island, maxi(0, count - 1), luck,
		exclude, carrier_tags)
	var taken: Array = exclude.duplicate()
	for id in out:
		taken.append(id)
	var forced := pick_of_tier(rng, RARITY_LEGENDARY, taken, carrier_tags)
	if not forced.is_empty():
		out.append(forced)
	return out


## One ready row of a named tier, for the surfaces that guarantee one: a boss's
## hoard always carries a legendary, and that guarantee is not a roll.
static func pick_of_tier(rng: RandomNumberGenerator, tier: String,
		taken: Array = [], carrier_tags: Array = []) -> String:
	_ensure()
	var exclude: Dictionary = {}
	for id in taken:
		exclude[str(id)] = true
	return _pick_in_tier(rng, tier, exclude, carrier_tags)
