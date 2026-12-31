extends RefCounted
## Path of Exile-style item modifier & tier-crafting engine for weapons, armor, shields, and jewelry.
##
## Rules:
## - 4 PoE Rarities:
##     * Normal (White): 2 explicit modifiers (1 Prefix + 1 Suffix)
##     * Magic  (Blue):  4 explicit modifiers (2 Prefixes + 2 Suffixes)
##     * Rare   (Yellow, top crafted tier): 6 explicit modifiers (3 Prefixes + 3 Suffixes)
##     * Unique (Orange, chest-only): Fixed handcrafted build-defining items (cannot be upgraded/reforged)
## - Modifiers roll from weighted Prefix/Suffix pools gated by Item Level (`ilvl`),
##   with discrete Affix Tiers (T6 -> T1). Higher `ilvl` unlocks stronger ceiling tiers
##   WITHOUT removing low tiers (T6/T5) or the dedicated Junk/Dilution affix pool,
##   so hitting a clean 6-mod Rare feels like Path of Exile.
## - Local weapon modifiers (`local_phys_flat`, `local_phys_pct`, `local_attack_speed`,
##   `local_crit_chance`) live ON the weapon only and are excluded from `total()`.
## - Gold-paid Peddler upgrades advance Normal (2) -> Magic (4) -> Rare (6),
##   adding +1 random Prefix & +1 random Suffix rolled from the item's `ilvl` pool.

const LecternTree = preload("res://scripts/roguelite/lectern_tree.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const ItemBases = preload("res://scripts/roguelite/item_bases.gd")

const JEWELRY := {"ring": "ring_blood", "neck": "neck_ember"}
const WEAPON_SLOT := "main"
const SHIELD_SLOT := "off"
const SHIELD_IDS := ["shield_buckler", "shield_kite", "shield_tower"]
const MAX_UPGRADE := 2  # 0 = Normal (2 mods), 1 = Magic (4 mods), 2 = Rare (6 mods)
const MAX_GEAR_LEVEL := 60
const MAX_GEAR_TIER := 6

const RARITY_NORMAL := "normal"
const RARITY_MAGIC := "magic"
const RARITY_RARE := "rare"
const RARITY_UNIQUE := "unique"

const NORMAL_COLOR := Color("e6e2d8")
const MAGIC_COLOR := Color("74a8ff")
const RARE_COLOR := Color("f4d468")
const UNIQUE_COLOR := Color("ff7a2e")

const RARITY_COLORS := {
	RARITY_NORMAL: NORMAL_COLOR,
	"common": NORMAL_COLOR,
	RARITY_MAGIC: MAGIC_COLOR,
	"uncommon": MAGIC_COLOR,
	RARITY_RARE: RARE_COLOR,
	"epic": RARE_COLOR,
	"legendary": RARE_COLOR,
	RARITY_UNIQUE: UNIQUE_COLOR,
}

const TIER_NAMES := [
	"Starter", "Crude", "Iron", "Steel", "Veteran", "Masterwork", "Pinnacle",
]

const RARE_NAME_FIRST := [
	"Blight", "Doom", "Grim", "Woe", "Rift", "Cinder", "Gloom", "Dread", "Viper",
	"Blood", "Storm", "Dire", "Foe", "Brimstone", "Ash", "Hollow", "Spite", "Bone",
	"Frost", "Rune", "Vex", "Soul", "Wrath", "Iron", "Carrion", "Havoc", "Oath", "Gale",
]
const RARE_NAME_SECOND := {
	"weapon": ["Fang", "Edge", "Bane", "Spire", "Rend", "Sting", "Cleaver", "Scourge", "Thirst", "Bite", "Song", "Roar"],
	"armor": ["Shell", "Ward", "Carapace", "Mantle", "Shroud", "Hide", "Pelt", "Bulwark", "Veil", "Guard", "Plate"],
	"shield": ["Wall", "Bastion", "Aegis", "Rampart", "Crest", "Guard", "Tower"],
	"jewelry": ["Loop", "Band", "Knot", "Hold", "Spark", "Heart", "Coil", "Eye", "Seal", "Noose"],
}

const NO_SCALE_KEYS := [
	"liar_growth", "screaming_meatball", "a10_warthog", "mace_knockback_build",
	"dual_wield_unlock", "minion_immolation", "overheat_level", "ossuary_chain_cap",
	"axe_throw_chance", "all_skills", "air_jumps", "trigger_fly_on_jump",
]

## Skill-Tier x Item-Level rules for `+N to [Random Skill]` rolls on weapons & gear.
## Strictly gated out of early floors so +skill levels feel like a real PoE chase roll.
const SKILL_TIER_MIN_LEVEL := {1: 8, 2: 14, 3: 22, 4: 32}
const SKILL_TIER_LEVEL_STEP := {1: 12, 2: 15, 3: 18, 4: 22}
const SKILL_TIER_WEAPON_CAP := {1: 3, 2: 3, 3: 2, 4: 2}
const SKILL_TIER_ARMOR_CAP := {1: 2, 2: 2, 3: 1, 4: 1}
const SKILL_TIER_WEIGHT := {1: 1.00, 2: 0.72, 3: 0.45, 4: 0.25}

const UPGRADE_COSTS := [60, 145]  # Base costs for Normal->Magic and Magic->Rare (+ ilvl scaling)
const REFORGE_BASE := 40
const REFORGE_PER_LEVEL := 9
const REFORGE_GROWTH := 1.55

const ITEM_ARCHETYPE := {
	"staff_fire": "staff",
	"staff_bone": "staff",
	"staff_makeshift": "staff",
	"bow_twig": "bow",
	"bow_short": "bow",
	"bow_recurve": "bow",
	"bow_long": "bow",
	"xbow_heavy": "xbow",
	"xbow_auto": "xbow",
	"sword_makeshift": "melee",
	"sword_short": "melee",
	"sword_arming": "melee",
	"sword_great": "melee",
	"mace_iron": "melee",
	"mace_maul": "melee",
	"hatchet_makeshift": "melee",
	"axe_makeshift": "melee",
	"club_makeshift": "melee",
	"branch_heavy": "melee",
	"throwing_axe": "melee",
	"javelin_iron": "melee",
	"dagger_iron": "dagger",
	"dagger_ironwood": "dagger",
	"dagger_throwing": "dagger",
	"shield_wood": "shield",
	"shield_buckler": "shield",
	"shield_kite": "shield",
	"shield_tower": "shield",
}

const ARCHETYPE_LABELS := {
	"staff": "STAFF",
	"bow": "BOW",
	"xbow": "CROSSBOW",
	"melee": "MELEE",
	"dagger": "DAGGER",
	"shield": "SHIELD",
}

const BASE := {
	"head": "max_hp_flat", "chest": "damage_taken_flat", "hands": "power",
	"legs": "stamina", "feet": "move_mult", "ring": "power", "neck": "crit_chance",
}

const ARMOR_SKILL_POOL := [
	"fireball", "ember_edge", "fire_ray", "fire_nova", "flame_wall", "fire_tornado", "meteor", "phoenix", "pyromancer",
	"bone_spear", "bone_shrapnel", "bone_prison", "raise_dead", "soul_harvest", "corpse_explosion", "summon_demon",
	"throw", "whirling_axe", "blade_dance", "shield_ricochet", "earthsplitter", "impale", "bladestorm", "earthquake", "avatar",
	"barrage", "arrow_rain", "fan_of_knives", "ambush", "grapple_hook", "big_arrow", "fly",
	"the_boys", "temporal_afterimage", "spectral_orbit",
]

const WEAPON_SKILLS_BY_ARCH := {
	"staff": ["fireball", "ember_edge", "fire_ray", "fire_nova", "flame_wall", "meteor", "fire_tornado", "phoenix", "pyromancer",
		"bone_spear", "bone_shrapnel", "bone_prison", "soul_harvest", "raise_dead", "corpse_explosion", "summon_demon"],
	"staff_fire": ["fireball", "ember_edge", "fire_ray", "fire_nova", "flame_wall", "meteor", "fire_tornado", "phoenix", "pyromancer"],
	"staff_bone": ["bone_spear", "bone_shrapnel", "bone_prison", "soul_harvest", "raise_dead", "corpse_explosion", "summon_demon"],
	"bow": ["barrage", "arrow_rain", "big_arrow", "fly"],
	"xbow": ["barrage", "arrow_rain", "big_arrow", "fly"],
	"melee": ["throw", "blade_dance", "whirling_axe", "impale", "earthsplitter", "bladestorm", "earthquake", "ember_edge", "avatar"],
	"dagger": ["fan_of_knives", "blade_dance", "throw", "ember_edge", "ambush", "grapple_hook", "fly", "bladestorm"],
	"shield": ["shield_ricochet", "throw", "blade_dance", "earthsplitter", "impale", "earthquake", "bladestorm", "avatar"],
}

const CLASS_ARMOR_SKILLS := {
	"staff": ["fireball", "ember_edge", "fire_ray", "fire_nova", "flame_wall", "fire_tornado", "meteor", "phoenix", "pyromancer",
		"bone_spear", "bone_shrapnel", "bone_prison", "raise_dead", "soul_harvest", "corpse_explosion", "summon_demon",
		"fly", "the_boys", "temporal_afterimage", "spectral_orbit"],
	"ranged": ["barrage", "arrow_rain", "big_arrow", "fly",
		"the_boys", "temporal_afterimage", "spectral_orbit"],
	"melee": ["throw", "whirling_axe", "blade_dance", "shield_ricochet", "ember_edge", "earthsplitter", "impale",
		"bladestorm", "earthquake", "avatar", "fly", "the_boys", "temporal_afterimage", "spectral_orbit"],
	"dagger": ["fan_of_knives", "blade_dance", "throw", "whirling_axe", "ember_edge", "ambush", "grapple_hook",
		"shield_ricochet", "bladestorm", "fly", "the_boys", "temporal_afterimage", "spectral_orbit"],
}

## Complete stat display & metadata catalog.
const STATS := {
	"max_hp_flat": {"label": "max life", "low": 4, "high": 28, "flat": true, "title": "Oakheart"},
	"max_hp_mult": {"label": "max life", "low": 3, "high": 12, "title": "Titan's"},
	"damage_taken_flat": {"label": "incoming damage per hit", "low": -1, "high": -4, "flat": true, "title": "Bastion"},
	"damage_taken_mult": {"label": "all damage taken", "low": -1, "high": -6, "title": "Ironbark"},
	"stamina": {"label": "max stamina", "low": 20, "high": 160, "step": 5, "flat": true, "title": "Deepwell"},
	"max_stamina_mult": {"label": "base max stamina", "low": 3, "high": 12, "title": "Tireless"},
	"stamina_regen": {"label": "stamina recovery", "low": 3, "high": 14, "title": "Windwoven"},
	"stamina_on_kill": {"label": "stamina on kill", "low": 6, "high": 45, "step": 2, "flat": true, "title": "Second Wind"},
	"flat_heal_on_kill": {"label": "life on kill", "low": 1, "high": 4, "flat": true, "title": "Lifedrinker"},
	"move_mult": {"label": "move speed", "low": 2, "high": 9, "title": "Strider's"},
	"dodge_chance": {"label": "dodge chance", "low": 2, "high": 7, "title": "Mistveil"},
	"air_jumps": {"label": "air jump", "low": 1, "high": 1, "flat": true, "title": "Skybound"},
	"currency_mult": {"label": "gold earned", "low": 3, "high": 16, "title": "Gilt"},
	"luck": {"label": "luck", "low": 1, "high": 3, "flat": true, "title": "Gilded"},
	"chest_chance": {"label": "extra chest chance", "low": 2, "high": 8, "title": "Prospector's"},
	"power": {"label": "base damage", "low": 1, "high": 6, "flat": true, "title": "Warforged"},
	"attack_mult": {"label": "attack speed", "low": 2, "high": 11, "title": "Quicksteel"},
	"crit_chance": {"label": "crit chance", "low": 2, "high": 9, "title": "Hawkeye"},
	"crit_mult_flat": {"label": "crit damage", "low": 6, "high": 30, "title": "Shatterstar"},
	"damage_mult": {"label": "damage", "low": 3, "high": 14, "title": "Wrathful"},
	"damage_moving": {"label": "damage while moving", "low": 3, "high": 16, "title": "Stampede"},
	"damage_fresh": {"label": "damage at 75%+ stamina", "low": 3, "high": 16, "title": "First Light"},
	"damage_wounded": {"label": "damage below half life", "low": 4, "high": 20, "title": "Last Stand"},
	"damage_on_kill": {"label": "damage for 4s after a kill", "low": 3, "high": 16, "title": "Bloodrush"},
	"damage_far_mult": {"label": "far-range damage", "low": 4, "high": 20, "title": "Eagle-Eye"},
	"damage_close_mult": {"label": "close-range damage", "low": 4, "high": 18, "title": "Brawler's"},
	"damage_planted_mult": {"label": "damage while standing", "low": 3, "high": 16, "title": "Bastion"},
	"bow_draw_mult": {"label": "bow draw speed", "low": 3, "high": 14, "title": "Quickdraw"},
	"projectile_speed_mult": {"label": "projectile speed", "low": 4, "high": 22, "title": "Zephyr"},
	"split_shots": {"label": "additional arrow", "low": 1, "high": 2, "flat": true, "title": "Volley"},
	"pierce": {"label": "pierce", "low": 1, "high": 2, "flat": true, "title": "Skewer"},
	"ricochet": {"label": "ricochet", "low": 1, "high": 2, "flat": true, "title": "Trickshot"},
	"ability_radius": {"label": "spell area radius", "low": 3, "high": 18, "title": "Tempest"},
	"dot_damage_mult": {"label": "burn/bleed/dot damage", "low": 4, "high": 22, "title": "Searing"},
	"melee_reach": {"label": "melee reach (m)", "low": 4, "high": 35, "scale": 0.01, "title": "Longarm"},
	"knockback_mult": {"label": "knockback", "low": 4, "high": 24, "title": "Breaker's"},
	"skill_cd_mult": {"label": "skill & spell cooldown", "low": -2, "high": -11, "title": "Hasty"},
	"all_skills": {"label": "to all skills", "low": 1, "high": 1, "flat": true, "title": "Archmage's"},
	# PoE-style local weapon modifiers (scale this weapon's own base).
	"local_phys_flat": {"label": "physical damage", "low": 1, "high": 17, "flat": true, "local": true, "title": "Tempered"},
	"local_phys_pct": {"label": "physical damage", "low": 6, "high": 68, "local": true, "title": "Cruel"},
	"local_attack_speed": {"label": "attack speed", "low": 2, "high": 21, "local": true, "title": "Vicious"},
	"local_crit_chance": {"label": "crit chance", "low": 3, "high": 25, "local": true, "title": "Precise"},
	# PoE-style global elemental & archetype modifiers.
	"fire_damage_mult": {"label": "fire damage", "low": 3, "high": 22, "title": "Ashen"},
	"spell_damage_mult": {"label": "spell damage", "low": 3, "high": 22, "title": "Runic"},
	"melee_damage_mult": {"label": "melee damage", "low": 3, "high": 22, "title": "Brutal"},
	"arrow_damage_mult": {"label": "projectile damage", "low": 3, "high": 22, "title": "Fletcher's"},
	"cast_speed_mult": {"label": "cooldown reduction", "low": 3, "high": 14, "title": "Arcane"},
	"extra_attack_chance": {"label": "extra swing/shot chance", "low": 2, "high": 10, "title": "Twin-Edge"},
	# Minion modifiers.
	"minion_damage_mult": {"label": "minion damage", "format": "Minions deal %s more damage", "low": 4, "high": 26, "title": "Commander's"},
	"minion_duration_mult": {"label": "minion duration", "format": "Minions last %s longer", "low": 5, "high": 28, "title": "Undying"},
	"minion_life_mult": {"label": "minion life", "format": "Minions have %s more life", "low": 5, "high": 32, "title": "Ossuary"},
	"minion_immolation": {"label": "minion immolation", "format": "Minions burn nearby foes for %s of max life/sec", "low": 15, "high": 15, "title": "Immolated"},
	# PoE-style Junk & Dilution Modifiers (authentic low-impact / niche / thorns / utility rolls).
	"thorns_flat": {"label": "melee thorns", "format": "Reflects %s melee damage to attackers", "low": 2, "high": 14, "flat": true, "title": "Brambled"},
	"stagger_resist": {"label": "stagger duration", "format": "%s stagger duration suffered", "low": -3, "high": -14, "title": "Steadfast"},
	"standing_regen": {"label": "life regen while still", "format": "Regenerate %s life/s while standing still", "low": 4, "high": 22, "scale": 0.1, "title": "Patient"},
	"gold_on_kill_flat": {"label": "gold on elite kill", "format": "+%s bonus gold from elites & bosses", "low": 1, "high": 4, "flat": true, "title": "Scavenger's"},
	# Weapon class implicit & Dual Wield / Cleave Splash / Trigger-Skill modifiers.
	"axe_throw_chance": {"label": "axe throw proc", "format": "%s chance on hit to throw axe at a random nearby foe", "low": 5, "high": 12, "title": "Hurler's"},
	"melee_splash_pct": {"label": "melee cleave splash", "format": "Melee hits splash %s damage to nearby foes", "low": 10, "high": 42, "title": "Cleaving"},
	"offhand_damage_mult": {"label": "off-hand weapon damage", "low": 4, "high": 20, "title": "Twin-Handed"},
	"dual_wield_unlock": {"label": "dual wield", "format": "Unlocks Dual Wielding any two 1H weapons", "low": 1, "high": 1, "flat": true, "title": "Ambidextrous"},
	"two_hand_ww_chance": {"label": "2H whirlwind proc", "format": "%s chance on 2H melee hit to cast Bladestorm (scales with skill)", "low": 3, "high": 12, "title": "Tempest"},
	"trigger_fireball_on_hit": {"label": "Fireball on hit", "format": "%s chance on hit to cast Fireball (scales with skill)", "low": 3, "high": 13, "title": "Cinder-Cast"},
	"trigger_fireball_on_crit": {"label": "Fireball on crit", "format": "%s chance on crit to cast Fireball (scales with skill)", "low": 4, "high": 16, "title": "Pyre-Crit"},
	"trigger_bone_spear_on_hit": {"label": "Bone Spear on hit", "format": "%s chance on hit to cast Bone Spear (scales with skill)", "low": 3, "high": 13, "title": "Marrow-Shot"},
	"trigger_meteor_on_crit": {"label": "Meteor on crit", "format": "%s chance on crit to call Meteor (scales with skill)", "low": 3, "high": 14, "title": "Starfall"},
	"trigger_fire_nova_on_hit": {"label": "Flame Nova on hit", "format": "%s chance on hit to erupt Flame Nova (scales with skill)", "low": 3, "high": 12, "title": "Supernova"},
	"trigger_whirlwind_on_hit": {"label": "Bladestorm on hit", "format": "%s chance on melee hit to cast Bladestorm (scales with skill)", "low": 3, "high": 10, "title": "Whirling"},
	"trigger_whirling_axe_on_hit": {"label": "Whirling Axe on hit", "format": "%s chance on melee hit to hurl Whirling Axe (scales with skill)", "low": 3, "high": 12, "title": "Cyclone"},
	"trigger_earthquake_on_hit": {"label": "Earthquake on hit", "format": "%s chance on melee hit to trigger Earthquake (scales with skill)", "low": 3, "high": 10, "title": "Seismic"},
	"trigger_arrow_rain_on_hit": {"label": "Arrow Rain on hit", "format": "%s chance on hit to call Arrow Rain (scales with skill)", "low": 3, "high": 10, "title": "Skyfall"},
	"trigger_fan_knives_on_hit": {"label": "Fan of Knives on hit", "format": "%s chance on hit to burst Fan of Knives (scales with skill)", "low": 3, "high": 12, "title": "Razorfan"},
	"trigger_corpse_explosion_on_kill": {"label": "Corpse Explosion on kill", "format": "%s chance on kill to trigger Corpse Explosion (scales with skill)", "low": 4, "high": 16, "title": "Blightburst"},
	"trigger_raise_dead_on_kill": {"label": "Raise Dead on kill", "format": "%s chance on kill to Raise Dead (scales with skill)", "low": 4, "high": 14, "title": "Gravelord's"},
	"trigger_ember_edge_on_crit": {"label": "Ember Edge on crit", "format": "%s chance on crit to ignite Ember Edge (scales with skill)", "low": 5, "high": 18, "title": "Kindled"},
	"trigger_fly_on_jump": {"label": "Fly on jump", "format": "%s chance on jump to trigger Fly", "low": 3, "high": 8, "title": "Skyborn"},
	# Shield / Bulwark modifiers.
	"passive_block_chance": {"label": "passive block chance", "format": "%s passive block chance (with shield)", "low": 2, "high": 12, "title": "Bulwark"},
	"shield_thorns": {"label": "block thorns", "format": "Blocking erupts %s thorns damage to nearby foes", "low": 6, "high": 28, "flat": true, "title": "Spiked"},
	"block_heal_flat": {"label": "life on block", "format": "Restore %s life when blocking with a shield", "low": 1, "high": 5, "flat": true, "title": "Aegis"},
	"shield_damage_mult": {"label": "damage with shield", "format": "%s damage while wielding a shield", "low": 4, "high": 18, "title": "Vanguard's"},
	"trigger_shield_ricochet_on_block": {"label": "Shield Ricochet on block", "format": "%s chance on block to hurl Shield Ricochet (scales with skill)", "low": 6, "high": 20, "title": "Rebounding"},
	"overheat_level": {"label": "Overheat rank", "format": "Overheat rank %s (+3%% atk spd/stack while Ember Edge active; explodes at max stacks)", "low": 1, "high": 1, "flat": true, "title": "Overheated"},
	"screaming_meatball": {"label": "Screaming Meatball", "format": "2H Mace swings magnetically weld slain foes onto the head (+5%% size & +12%% blunt dmg/body, 20s meat-shield; scroll mid-swing to yeet into bone shrapnel)", "low": 1, "high": 1, "flat": true, "title": "Gravemaw"},
	"a10_warthog": {"label": "A-10 Warthog", "format": "Bow shots blast backward recoil, infuse fire & scale damage with movement speed; scroll for Full-Auto Mag Dump", "low": 1, "high": 1, "flat": true, "title": "Afterburner"},
	"ossuary_chain_cap": {"label": "Ossuary corpse chains", "format": "Chain-hook up to %s slain ragdoll corpses (+5%% spell & necromancy dmg each while tethered)", "low": 1, "high": 1, "flat": true, "title": "Ossuary"},
	"mace_launch_chance": {"label": "2H Mace ragdoll launch chance", "format": "%s chance on 2H Mace kill to launch slain foes as frictionless glowing ragdoll corpses (collisions deal weapon dmg)", "low": 5, "high": 24, "title": "Kinetic"},
	"mace_knockback_build": {"label": "Grand Slam", "format": "2H Mace attack speed multiplies knockback & glowing ragdoll launch speed; flying corpses slam other foes for weapon dmg", "low": 1, "high": 1, "flat": true, "title": "Cometbreaker"},
	"liar_growth": {"label": "Uncapped Blade Growth", "format": "Uncapped Blade Growth: Consecutive hits add +1.5%% weapon length, +1.5%% bleed, and +1.5%% cleave force for the wave", "low": 1, "high": 1, "flat": true, "title": "The Liar"},
}

## Weighted PoE Affix Groups (Prefixes & Suffixes) with discrete T6 -> T1 tiers.
## High ilvl opens better tiers WITHOUT removing T6/T5; higher tiers carry lower weights.
## Junk & off-stat dilution groups carry ~35-40% combined roll weight so clean items are exciting!
static var _mod_groups: Array[Dictionary] = []


static func _t(tier: int, min_ilvl: int, lo: float, hi: float, w: float) -> Dictionary:
	return {"t": tier, "ilvl": min_ilvl, "lo": lo, "hi": hi, "w": w}


static func _ensure_mod_groups() -> void:
	if not _mod_groups.is_empty():
		return
	_mod_groups = [
		# ==================== WEAPON PREFIXES (CORE) ====================
		{"id": "wep_local_phys_pct", "kind": "prefix", "stat": "local_phys_pct", "slots": ["melee", "dagger", "bow", "xbow", "staff"], "weight": 85.0, "junk": false, "tiers": [
			_t(6, 1, 0.06, 0.11, 100), _t(5, 5, 0.12, 0.19, 82), _t(4, 10, 0.20, 0.29, 62),
			_t(3, 16, 0.30, 0.40, 42), _t(2, 22, 0.41, 0.52, 22), _t(1, 30, 0.53, 0.68, 10),
		]},
		{"id": "wep_local_phys_flat", "kind": "prefix", "stat": "local_phys_flat", "slots": ["melee", "dagger", "bow", "xbow", "staff"], "weight": 85.0, "junk": false, "tiers": [
			_t(6, 1, 1, 2, 100), _t(5, 5, 2, 4, 82), _t(4, 10, 4, 6, 62),
			_t(3, 16, 6, 9, 42), _t(2, 22, 9, 12, 22), _t(1, 30, 13, 17, 10),
		]},
		{"id": "wep_melee_dmg", "kind": "prefix", "stat": "melee_damage_mult", "slots": ["melee", "dagger"], "weight": 62.0, "junk": false, "tiers": [
			_t(6, 1, 0.03, 0.06, 100), _t(5, 6, 0.07, 0.10, 80), _t(4, 12, 0.11, 0.15, 58),
			_t(3, 18, 0.16, 0.20, 38), _t(2, 24, 0.21, 0.25, 20), _t(1, 32, 0.26, 0.32, 10),
		]},
		{"id": "wep_arrow_dmg", "kind": "prefix", "stat": "arrow_damage_mult", "slots": ["bow", "xbow"], "weight": 68.0, "junk": false, "tiers": [
			_t(6, 1, 0.03, 0.06, 100), _t(5, 6, 0.07, 0.10, 80), _t(4, 12, 0.11, 0.15, 58),
			_t(3, 18, 0.16, 0.20, 38), _t(2, 24, 0.21, 0.25, 20), _t(1, 32, 0.26, 0.32, 10),
		]},
		{"id": "wep_spell_dmg", "kind": "prefix", "stat": "spell_damage_mult", "slots": ["staff"], "weight": 82.0, "junk": false, "tiers": [
			_t(6, 1, 0.04, 0.07, 100), _t(5, 6, 0.08, 0.12, 82), _t(4, 12, 0.13, 0.18, 60),
			_t(3, 18, 0.19, 0.24, 40), _t(2, 24, 0.25, 0.31, 22), _t(1, 32, 0.32, 0.40, 10),
		]},
		{"id": "wep_fire_dmg", "kind": "prefix", "stat": "fire_damage_mult", "slots": ["staff"], "weight": 64.0, "junk": false, "tiers": [
			_t(6, 1, 0.04, 0.07, 100), _t(5, 6, 0.08, 0.12, 80), _t(4, 12, 0.13, 0.18, 58),
			_t(3, 18, 0.19, 0.24, 38), _t(2, 24, 0.25, 0.31, 20), _t(1, 32, 0.32, 0.40, 10),
		]},
		{"id": "wep_minion_dmg", "kind": "prefix", "stat": "minion_damage_mult", "slots": ["staff"], "weight": 54.0, "junk": false, "tiers": [
			_t(6, 1, 0.04, 0.08, 100), _t(5, 6, 0.09, 0.14, 78), _t(4, 12, 0.15, 0.20, 56),
			_t(3, 18, 0.21, 0.27, 36), _t(2, 25, 0.28, 0.34, 18), _t(1, 34, 0.35, 0.44, 9),
		]},
		{"id": "wep_dot_dmg", "kind": "prefix", "stat": "dot_damage_mult", "slots": ["staff", "dagger", "melee", "bow"], "weight": 44.0, "junk": false, "tiers": [
			_t(6, 1, 0.04, 0.07, 100), _t(5, 6, 0.08, 0.12, 78), _t(4, 12, 0.13, 0.17, 56),
			_t(3, 18, 0.18, 0.23, 36), _t(2, 25, 0.24, 0.29, 18), _t(1, 34, 0.30, 0.36, 9),
		]},
		{"id": "wep_melee_splash", "kind": "prefix", "stat": "melee_splash_pct", "slots": ["melee", "dagger"], "weight": 34.0, "junk": false, "tiers": [
			_t(4, 10, 0.10, 0.16, 80), _t(3, 16, 0.17, 0.24, 52), _t(2, 23, 0.25, 0.33, 28), _t(1, 32, 0.34, 0.44, 12),
		]},
		{"id": "wep_offhand_dmg", "kind": "prefix", "stat": "offhand_damage_mult", "slots": ["melee", "dagger"], "weight": 32.0, "junk": false, "tiers": [
			_t(5, 6, 0.04, 0.08, 90), _t(4, 12, 0.09, 0.13, 62), _t(3, 19, 0.14, 0.19, 36), _t(2, 27, 0.20, 0.26, 16),
		]},
		{"id": "wep_ability_radius", "kind": "prefix", "stat": "ability_radius", "slots": ["staff"], "weight": 42.0, "junk": false, "tiers": [
			_t(5, 5, 0.03, 0.06, 92), _t(4, 11, 0.07, 0.10, 64), _t(3, 18, 0.11, 0.15, 38), _t(2, 26, 0.16, 0.21, 18),
		]},
		{"id": "wep_split_shots", "kind": "prefix", "stat": "split_shots", "slots": ["bow", "xbow"], "weight": 14.0, "junk": false, "tiers": [
			_t(2, 16, 1, 1, 75), _t(1, 34, 2, 2, 16),
		]},
		{"id": "wep_all_skills", "kind": "prefix", "stat": "all_skills", "slots": ["staff", "neck", "head"], "weight": 10.0, "junk": false, "tiers": [
			_t(1, 22, 1, 1, 100),
		]},
		# High-ilvl Trigger Prefixes (locked until ilvl 14!)
		{"id": "wep_trig_fireball_hit", "kind": "prefix", "stat": "trigger_fireball_on_hit", "slots": ["bow", "xbow", "staff"], "weight": 16.0, "junk": false, "tiers": [
			_t(3, 14, 0.03, 0.05, 80), _t(2, 22, 0.06, 0.09, 40), _t(1, 32, 0.10, 0.13, 14),
		]},
		{"id": "wep_trig_bone_hit", "kind": "prefix", "stat": "trigger_bone_spear_on_hit", "slots": ["staff", "bow", "xbow", "dagger"], "weight": 16.0, "junk": false, "tiers": [
			_t(3, 14, 0.03, 0.05, 80), _t(2, 22, 0.06, 0.09, 40), _t(1, 32, 0.10, 0.13, 14),
		]},
		{"id": "wep_trig_nova_hit", "kind": "prefix", "stat": "trigger_fire_nova_on_hit", "slots": ["staff", "melee"], "weight": 15.0, "junk": false, "tiers": [
			_t(3, 14, 0.03, 0.05, 80), _t(2, 22, 0.06, 0.08, 40), _t(1, 32, 0.09, 0.12, 14),
		]},
		{"id": "wep_trig_quake_hit", "kind": "prefix", "stat": "trigger_earthquake_on_hit", "slots": ["melee"], "weight": 15.0, "junk": false, "tiers": [
			_t(3, 14, 0.03, 0.04, 80), _t(2, 22, 0.05, 0.07, 40), _t(1, 32, 0.08, 0.10, 14),
		]},
		{"id": "wep_trig_ww_hit", "kind": "prefix", "stat": "trigger_whirlwind_on_hit", "slots": ["melee", "dagger"], "weight": 15.0, "junk": false, "tiers": [
			_t(3, 14, 0.03, 0.04, 80), _t(2, 22, 0.05, 0.07, 40), _t(1, 32, 0.08, 0.10, 14),
		]},
		{"id": "wep_trig_rain_hit", "kind": "prefix", "stat": "trigger_arrow_rain_on_hit", "slots": ["bow", "xbow"], "weight": 14.0, "junk": false, "tiers": [
			_t(3, 14, 0.03, 0.04, 80), _t(2, 22, 0.05, 0.07, 40), _t(1, 32, 0.08, 0.10, 14),
		]},
		{"id": "wep_trig_knives_hit", "kind": "prefix", "stat": "trigger_fan_knives_on_hit", "slots": ["dagger", "bow"], "weight": 15.0, "junk": false, "tiers": [
			_t(3, 14, 0.03, 0.05, 80), _t(2, 22, 0.06, 0.08, 40), _t(1, 32, 0.09, 0.12, 14),
		]},

		# ==================== WEAPON SUFFIXES (CORE) ====================
		{"id": "wep_local_as", "kind": "suffix", "stat": "local_attack_speed", "slots": ["melee", "dagger", "bow", "xbow", "staff"], "weight": 78.0, "junk": false, "tiers": [
			_t(6, 1, 0.02, 0.04, 100), _t(5, 5, 0.05, 0.07, 82), _t(4, 10, 0.08, 0.10, 62),
			_t(3, 16, 0.11, 0.14, 42), _t(2, 22, 0.15, 0.17, 22), _t(1, 30, 0.18, 0.21, 10),
		]},
		{"id": "wep_local_crit", "kind": "suffix", "stat": "local_crit_chance", "slots": ["melee", "dagger", "bow", "xbow"], "weight": 76.0, "junk": false, "tiers": [
			_t(6, 1, 0.03, 0.05, 100), _t(5, 5, 0.06, 0.08, 82), _t(4, 10, 0.09, 0.12, 62),
			_t(3, 16, 0.13, 0.16, 42), _t(2, 22, 0.17, 0.20, 22), _t(1, 30, 0.21, 0.25, 10),
		]},
		{"id": "wep_crit_mult", "kind": "suffix", "stat": "crit_mult_flat", "slots": ["melee", "dagger", "bow", "xbow", "staff"], "weight": 58.0, "junk": false, "tiers": [
			_t(6, 1, 0.05, 0.09, 100), _t(5, 6, 0.10, 0.14, 80), _t(4, 12, 0.15, 0.20, 58),
			_t(3, 18, 0.21, 0.26, 38), _t(2, 25, 0.27, 0.33, 20), _t(1, 34, 0.34, 0.42, 10),
		]},
		{"id": "wep_skill_cd", "kind": "suffix", "stat": "skill_cd_mult", "slots": ["staff", "dagger"], "weight": 58.0, "junk": false, "tiers": [
			_t(6, 1, -0.02, -0.03, 100), _t(5, 6, -0.04, -0.05, 80), _t(4, 12, -0.06, -0.08, 56),
			_t(3, 19, -0.09, -0.11, 34), _t(2, 28, -0.12, -0.14, 16),
		]},
		{"id": "wep_bow_draw", "kind": "suffix", "stat": "bow_draw_mult", "slots": ["bow"], "weight": 56.0, "junk": false, "tiers": [
			_t(6, 1, 0.03, 0.05, 100), _t(5, 6, 0.06, 0.08, 80), _t(4, 12, 0.09, 0.12, 56),
			_t(3, 19, 0.13, 0.16, 34), _t(2, 28, 0.17, 0.21, 16),
		]},
		{"id": "wep_extra_atk", "kind": "suffix", "stat": "extra_attack_chance", "slots": ["melee", "dagger", "bow", "xbow"], "weight": 26.0, "junk": false, "tiers": [
			_t(4, 11, 0.02, 0.04, 85), _t(3, 18, 0.05, 0.07, 48), _t(2, 26, 0.08, 0.10, 22), _t(1, 36, 0.11, 0.14, 10),
		]},
		{"id": "wep_pierce", "kind": "suffix", "stat": "pierce", "slots": ["bow", "xbow", "staff"], "weight": 24.0, "junk": false, "tiers": [
			_t(2, 12, 1, 1, 80), _t(1, 28, 2, 2, 18),
		]},
		{"id": "wep_ricochet", "kind": "suffix", "stat": "ricochet", "slots": ["bow", "xbow"], "weight": 18.0, "junk": false, "tiers": [
			_t(2, 16, 1, 1, 78), _t(1, 34, 2, 2, 16),
		]},
		{"id": "wep_heal_kill", "kind": "suffix", "stat": "flat_heal_on_kill", "slots": ["melee", "dagger", "staff"], "weight": 42.0, "junk": false, "tiers": [
			_t(5, 1, 1, 1, 100), _t(4, 10, 2, 2, 65), _t(3, 20, 3, 4, 30), _t(2, 32, 5, 6, 12),
		]},
		{"id": "wep_trig_meteor_crit", "kind": "suffix", "stat": "trigger_meteor_on_crit", "slots": ["staff", "bow", "xbow"], "weight": 13.0, "junk": false, "tiers": [
			_t(3, 15, 0.03, 0.05, 80), _t(2, 23, 0.06, 0.09, 38), _t(1, 34, 0.10, 0.14, 12),
		]},
		{"id": "wep_trig_fb_crit", "kind": "suffix", "stat": "trigger_fireball_on_crit", "slots": ["staff", "bow", "xbow", "melee"], "weight": 14.0, "junk": false, "tiers": [
			_t(3, 14, 0.04, 0.06, 80), _t(2, 22, 0.07, 0.11, 38), _t(1, 32, 0.12, 0.16, 14),
		]},
		{"id": "wep_trig_ce_kill", "kind": "suffix", "stat": "trigger_corpse_explosion_on_kill", "slots": ["staff"], "weight": 15.0, "junk": false, "tiers": [
			_t(3, 14, 0.04, 0.07, 80), _t(2, 22, 0.08, 0.12, 38), _t(1, 32, 0.13, 0.17, 14),
		]},

		# ==================== ARMOR / SHIELD / JEWELRY PREFIXES ====================
		{"id": "arm_hp_flat", "kind": "prefix", "stat": "max_hp_flat", "slots": ["head", "chest", "hands", "legs", "feet", "shield", "ring", "neck"], "weight": 90.0, "junk": false, "tiers": [
			_t(6, 1, 4, 8, 100), _t(5, 5, 9, 14, 82), _t(4, 10, 15, 22, 62),
			_t(3, 16, 23, 32, 42), _t(2, 22, 33, 45, 22), _t(1, 30, 46, 62, 10),
		]},
		{"id": "arm_hp_mult", "kind": "prefix", "stat": "max_hp_mult", "slots": ["chest", "head", "shield", "neck"], "weight": 54.0, "junk": false, "tiers": [
			_t(5, 5, 0.03, 0.05, 90), _t(4, 12, 0.06, 0.08, 62), _t(3, 19, 0.09, 0.12, 36), _t(2, 28, 0.13, 0.16, 16),
		]},
		{"id": "arm_dr_flat", "kind": "prefix", "stat": "damage_taken_flat", "slots": ["chest", "shield", "head", "legs"], "weight": 62.0, "junk": false, "tiers": [
			_t(5, 1, -1, -1, 100), _t(4, 9, -2, -2, 68), _t(3, 18, -3, -4, 34), _t(2, 28, -5, -6, 14),
		]},
		{"id": "arm_dr_mult", "kind": "prefix", "stat": "damage_taken_mult", "slots": ["head", "chest", "feet", "shield"], "weight": 56.0, "junk": false, "tiers": [
			_t(6, 1, -0.01, -0.02, 100), _t(5, 7, -0.02, -0.03, 76), _t(4, 14, -0.04, -0.05, 50),
			_t(3, 22, -0.06, -0.07, 26), _t(2, 32, -0.08, -0.09, 12),
		]},
		{"id": "arm_power", "kind": "prefix", "stat": "power", "slots": ["hands", "ring", "neck", "legs"], "weight": 64.0, "junk": false, "tiers": [
			_t(6, 1, 1, 1, 100), _t(5, 6, 2, 2, 78), _t(4, 12, 3, 4, 54),
			_t(3, 19, 5, 6, 32), _t(2, 27, 7, 9, 16),
		]},
		{"id": "arm_dmg_mult", "kind": "prefix", "stat": "damage_mult", "slots": ["neck", "ring", "hands"], "weight": 50.0, "junk": false, "tiers": [
			_t(6, 1, 0.03, 0.05, 100), _t(5, 7, 0.06, 0.09, 76), _t(4, 14, 0.10, 0.13, 50),
			_t(3, 22, 0.14, 0.18, 28), _t(2, 32, 0.19, 0.24, 12),
		]},
		{"id": "arm_block", "kind": "prefix", "stat": "passive_block_chance", "slots": ["shield"], "weight": 85.0, "junk": false, "tiers": [
			_t(6, 1, 0.02, 0.04, 100), _t(5, 6, 0.05, 0.07, 78), _t(4, 13, 0.08, 0.10, 52),
			_t(3, 21, 0.11, 0.14, 28), _t(2, 30, 0.15, 0.18, 12),
		]},
		{"id": "arm_shield_thorns", "kind": "prefix", "stat": "shield_thorns", "slots": ["shield"], "weight": 56.0, "junk": false, "tiers": [
			_t(6, 1, 5, 9, 100), _t(5, 7, 10, 16, 76), _t(4, 14, 17, 25, 50), _t(3, 23, 26, 38, 24),
		]},
		{"id": "arm_shield_dmg", "kind": "prefix", "stat": "shield_damage_mult", "slots": ["shield"], "weight": 52.0, "junk": false, "tiers": [
			_t(5, 5, 0.04, 0.08, 90), _t(4, 12, 0.09, 0.14, 58), _t(3, 20, 0.15, 0.22, 28),
		]},
		{"id": "arm_block_heal", "kind": "prefix", "stat": "block_heal_flat", "slots": ["shield"], "weight": 48.0, "junk": false, "tiers": [
			_t(5, 1, 1, 2, 95), _t(4, 11, 2, 3, 60), _t(3, 22, 4, 6, 26),
		]},
		{"id": "arm_move_speed", "kind": "prefix", "stat": "move_mult", "slots": ["feet", "legs"], "weight": 76.0, "junk": false, "tiers": [
			_t(6, 1, 0.02, 0.04, 100), _t(5, 6, 0.05, 0.07, 78), _t(4, 13, 0.08, 0.10, 52),
			_t(3, 21, 0.11, 0.14, 26), _t(2, 30, 0.15, 0.18, 12),
		]},
		{"id": "arm_air_jump", "kind": "prefix", "stat": "air_jumps", "slots": ["feet"], "weight": 14.0, "junk": false, "tiers": [
			_t(1, 18, 1, 1, 100),
		]},

		# ==================== ARMOR / SHIELD / JEWELRY SUFFIXES ====================
		{"id": "arm_attack_spd", "kind": "suffix", "stat": "attack_mult", "slots": ["hands", "ring", "neck"], "weight": 62.0, "junk": false, "tiers": [
			_t(6, 1, 0.02, 0.04, 100), _t(5, 6, 0.05, 0.07, 78), _t(4, 13, 0.08, 0.11, 52),
			_t(3, 21, 0.12, 0.15, 28), _t(2, 30, 0.16, 0.20, 12),
		]},
		{"id": "arm_crit_chance", "kind": "suffix", "stat": "crit_chance", "slots": ["hands", "ring", "neck", "head"], "weight": 62.0, "junk": false, "tiers": [
			_t(6, 1, 0.02, 0.03, 100), _t(5, 6, 0.04, 0.05, 78), _t(4, 13, 0.06, 0.08, 52),
			_t(3, 21, 0.09, 0.11, 28), _t(2, 30, 0.12, 0.14, 12),
		]},
		{"id": "arm_crit_mult", "kind": "suffix", "stat": "crit_mult_flat", "slots": ["neck", "ring", "hands"], "weight": 54.0, "junk": false, "tiers": [
			_t(6, 1, 0.05, 0.09, 100), _t(5, 7, 0.10, 0.15, 76), _t(4, 14, 0.16, 0.22, 48),
			_t(3, 22, 0.23, 0.30, 24),
		]},
		{"id": "arm_dodge", "kind": "suffix", "stat": "dodge_chance", "slots": ["feet", "legs", "chest"], "weight": 48.0, "junk": false, "tiers": [
			_t(6, 1, 0.01, 0.03, 100), _t(5, 8, 0.03, 0.05, 72), _t(4, 16, 0.05, 0.07, 42), _t(3, 26, 0.08, 0.10, 18),
		]},
		{"id": "arm_cdr", "kind": "suffix", "stat": "skill_cd_mult", "slots": ["head", "hands", "neck", "feet"], "weight": 46.0, "junk": false, "tiers": [
			_t(6, 1, -0.02, -0.03, 100), _t(5, 8, -0.04, -0.05, 72), _t(4, 16, -0.06, -0.08, 42), _t(3, 26, -0.09, -0.11, 18),
		]},
		{"id": "arm_luck", "kind": "suffix", "stat": "luck", "slots": ["head", "feet", "ring", "neck"], "weight": 34.0, "junk": false, "tiers": [
			_t(5, 1, 1, 1, 100), _t(4, 12, 2, 2, 48), _t(3, 24, 3, 3, 18),
		]},
		{"id": "arm_heal_kill", "kind": "suffix", "stat": "flat_heal_on_kill", "slots": ["head", "chest", "ring", "shield"], "weight": 48.0, "junk": false, "tiers": [
			_t(5, 1, 1, 1, 100), _t(4, 11, 2, 2, 60), _t(3, 22, 3, 4, 24),
		]},

		# ==================== POE JUNK & DILUTION POOL (~35-42% WEIGHT!) ====================
		# Real low-impact, niche, thorns, regen-while-still, stamina-scrap, and mild
		# cross-archetype pollution so crafting & rolling has authentic PoE friction!
		{"id": "junk_thorns", "kind": "prefix", "stat": "thorns_flat", "slots": ["all"], "weight": 32.0, "junk": true, "tiers": [
			_t(6, 1, 2, 4, 100), _t(5, 7, 5, 7, 75), _t(4, 15, 8, 11, 45), _t(3, 25, 12, 16, 20),
		]},
		{"id": "junk_standing_regen", "kind": "prefix", "stat": "standing_regen", "slots": ["all"], "weight": 30.0, "junk": true, "tiers": [
			_t(6, 1, 0.4, 0.7, 100), _t(5, 8, 0.8, 1.2, 75), _t(4, 16, 1.3, 1.8, 45), _t(3, 26, 1.9, 2.5, 20),
		]},
		{"id": "junk_stamina_flat", "kind": "prefix", "stat": "stamina", "slots": ["all"], "weight": 34.0, "junk": true, "tiers": [
			_t(6, 1, 20, 40, 100), _t(5, 7, 45, 75, 78), _t(4, 15, 80, 115, 48), _t(3, 24, 120, 165, 22),
		]},
		{"id": "junk_cond_planted", "kind": "prefix", "stat": "damage_planted_mult", "slots": ["all"], "weight": 26.0, "junk": true, "tiers": [
			_t(6, 1, 0.03, 0.06, 100), _t(5, 8, 0.07, 0.10, 74), _t(4, 16, 0.11, 0.15, 44),
		]},
		{"id": "junk_cond_fresh", "kind": "prefix", "stat": "damage_fresh", "slots": ["all"], "weight": 24.0, "junk": true, "tiers": [
			_t(6, 1, 0.03, 0.06, 100), _t(5, 8, 0.07, 0.10, 74), _t(4, 16, 0.11, 0.15, 44),
		]},
		{"id": "junk_minion_dur", "kind": "prefix", "stat": "minion_duration_mult", "slots": ["all"], "weight": 22.0, "junk": true, "tiers": [
			_t(6, 1, 0.05, 0.09, 100), _t(5, 9, 0.10, 0.16, 72), _t(4, 18, 0.17, 0.24, 40),
		]},
		{"id": "junk_off_fire", "kind": "prefix", "stat": "fire_damage_mult", "slots": ["melee", "dagger", "bow", "xbow", "ring", "neck", "hands"], "weight": 18.0, "junk": true, "tiers": [
			_t(6, 1, 0.03, 0.06, 100), _t(5, 8, 0.07, 0.10, 72), _t(4, 16, 0.11, 0.15, 42),
		]},
		{"id": "junk_off_spell", "kind": "prefix", "stat": "spell_damage_mult", "slots": ["melee", "dagger", "bow", "xbow", "ring", "neck", "head"], "weight": 18.0, "junk": true, "tiers": [
			_t(6, 1, 0.03, 0.06, 100), _t(5, 8, 0.07, 0.10, 72), _t(4, 16, 0.11, 0.15, 42),
		]},
		{"id": "junk_stagger_res", "kind": "suffix", "stat": "stagger_resist", "slots": ["all"], "weight": 32.0, "junk": true, "tiers": [
			_t(6, 1, -0.03, -0.05, 100), _t(5, 7, -0.06, -0.08, 76), _t(4, 15, -0.09, -0.12, 46), _t(3, 24, -0.13, -0.16, 20),
		]},
		{"id": "junk_knockback", "kind": "suffix", "stat": "knockback_mult", "slots": ["all"], "weight": 30.0, "junk": true, "tiers": [
			_t(6, 1, 0.04, 0.08, 100), _t(5, 8, 0.09, 0.14, 74), _t(4, 16, 0.15, 0.21, 44),
		]},
		{"id": "junk_stamina_kill", "kind": "suffix", "stat": "stamina_on_kill", "slots": ["all"], "weight": 30.0, "junk": true, "tiers": [
			_t(6, 1, 6, 14, 100), _t(5, 8, 16, 26, 74), _t(4, 16, 28, 42, 44),
		]},
		{"id": "junk_stamina_regen", "kind": "suffix", "stat": "stamina_regen", "slots": ["all"], "weight": 26.0, "junk": true, "tiers": [
			_t(6, 1, 0.03, 0.05, 100), _t(5, 8, 0.06, 0.09, 74), _t(4, 16, 0.10, 0.14, 44),
		]},
		{"id": "junk_gold_find", "kind": "suffix", "stat": "currency_mult", "slots": ["all"], "weight": 26.0, "junk": true, "tiers": [
			_t(6, 1, 0.03, 0.06, 100), _t(5, 8, 0.07, 0.11, 74), _t(4, 16, 0.12, 0.16, 44),
		]},
		{"id": "junk_elite_gold", "kind": "suffix", "stat": "gold_on_kill_flat", "slots": ["all"], "weight": 24.0, "junk": true, "tiers": [
			_t(6, 1, 1, 1, 100), _t(5, 10, 2, 2, 65), _t(4, 20, 3, 4, 30),
		]},
		{"id": "junk_proj_spd", "kind": "suffix", "stat": "projectile_speed_mult", "slots": ["all"], "weight": 22.0, "junk": true, "tiers": [
			_t(6, 1, 0.04, 0.08, 100), _t(5, 8, 0.09, 0.14, 72), _t(4, 16, 0.15, 0.22, 42),
		]},
		{"id": "junk_melee_reach", "kind": "suffix", "stat": "melee_reach", "slots": ["all"], "weight": 20.0, "junk": true, "tiers": [
			_t(6, 1, 0.04, 0.08, 100), _t(5, 9, 0.09, 0.15, 72), _t(4, 18, 0.16, 0.24, 40),
		]},
		{"id": "junk_cond_wounded", "kind": "suffix", "stat": "damage_wounded", "slots": ["all"], "weight": 22.0, "junk": true, "tiers": [
			_t(6, 1, 0.04, 0.08, 100), _t(5, 9, 0.09, 0.14, 72), _t(4, 18, 0.15, 0.20, 42),
		]},
		{"id": "junk_cond_moving", "kind": "suffix", "stat": "damage_moving", "slots": ["all"], "weight": 20.0, "junk": true, "tiers": [
			_t(6, 1, 0.03, 0.06, 100), _t(5, 9, 0.07, 0.11, 72), _t(4, 18, 0.12, 0.16, 42),
		]},
		{"id": "junk_minion_life", "kind": "suffix", "stat": "minion_life_mult", "slots": ["all"], "weight": 20.0, "junk": true, "tiers": [
			_t(6, 1, 0.05, 0.10, 100), _t(5, 9, 0.11, 0.18, 72), _t(4, 18, 0.19, 0.28, 40),
		]},
	]


# --- helpers & classification ----------------------------------------------

static func normalize_rarity(rarity: String) -> String:
	match rarity.to_lower():
		RARITY_UNIQUE:
			return RARITY_UNIQUE
		RARITY_RARE, "epic", "legendary":
			return RARITY_RARE
		RARITY_MAGIC, "uncommon":
			return RARITY_MAGIC
		_:
			return RARITY_NORMAL


static func rarity_color(rarity: String) -> Color:
	return RARITY_COLORS.get(rarity.to_lower(), NORMAL_COLOR)


static func rarity_label(rarity: String) -> String:
	return normalize_rarity(rarity).capitalize()


## Exact PoE modifier slot counts: Normal = 2 (1P+1S), Magic = 4 (2P+2S), Rare = 6 (3P+3S).
static func mod_counts_for_rarity(rarity: String) -> Vector2i:
	match normalize_rarity(rarity):
		RARITY_RARE:
			return Vector2i(3, 3)
		RARITY_MAGIC:
			return Vector2i(2, 2)
		_:
			return Vector2i(1, 1)


static func next_craft_rarity(rarity: String) -> String:
	match normalize_rarity(rarity):
		RARITY_NORMAL:
			return RARITY_MAGIC
		RARITY_MAGIC:
			return RARITY_RARE
		_:
			return ""


static func archetype_of(item_id: String) -> String:
	return str(ITEM_ARCHETYPE.get(item_id, "melee"))


static func archetype_label(item_id: String) -> String:
	return str(ARCHETYPE_LABELS.get(archetype_of(item_id), "WEAPON"))


static func is_local(key: String) -> bool:
	return bool(STATS.get(key, {}).get("local", false))


static func class_group(weapon_id: String) -> String:
	var arch := archetype_of(weapon_id)
	if arch == "staff":
		return "staff"
	if arch in ["bow", "xbow"]:
		return "ranged"
	if arch == "dagger":
		return "dagger"
	return "melee"


static func slot_allowed_for_class(slot: String, weapon_id: String) -> bool:
	if slot == SHIELD_SLOT:
		return class_group(weapon_id) in ["melee", "dagger"]
	return true


static func filter_skills_for_class(pool: Array, class_grp: String) -> Array:
	if class_grp.is_empty() or not CLASS_ARMOR_SKILLS.has(class_grp):
		return pool
	var allowed: Array = CLASS_ARMOR_SKILLS[class_grp]
	var out: Array = []
	for entry in pool:
		if str(entry) in allowed:
			out.append(entry)
	return out if not out.is_empty() else pool


static func tier_for_level(level: int) -> int:
	return ItemBases.base_tier_for_ilvl(level)


static func tier_name(tier: int) -> String:
	return str(TIER_NAMES[clampi(tier, 0, MAX_GEAR_TIER)])


static func skill_tier(skill_id: String) -> int:
	if LecternTree.NODES.has(skill_id):
		return clampi(int(LecternTree.NODES[skill_id].get("tier", 1)), 1, 4)
	return 1


static func skill_display_name(skill_id: String) -> String:
	if LecternTree.NODES.has(skill_id):
		return str(LecternTree.NODES[skill_id].get("name", skill_id.replace("_", " ").capitalize()))
	return skill_id.replace("_", " ").capitalize()


static func max_skill_tier_for_level(item_level: int) -> int:
	var lv := maxi(1, item_level)
	if lv >= int(SKILL_TIER_MIN_LEVEL[4]):
		return 4
	if lv >= int(SKILL_TIER_MIN_LEVEL[3]):
		return 3
	if lv >= int(SKILL_TIER_MIN_LEVEL[2]):
		return 2
	if lv >= int(SKILL_TIER_MIN_LEVEL[1]):
		return 1
	return 0


static func skill_bonus_range(skill_id: String, item_level: int, is_weapon: bool,
		affix_count: int = 4) -> Vector2i:
	var lv := clampi(item_level, 1, MAX_GEAR_LEVEL)
	var st := skill_tier(skill_id)
	var min_lv := int(SKILL_TIER_MIN_LEVEL.get(st, 8))
	if lv < min_lv:
		return Vector2i.ZERO
	var step := int(SKILL_TIER_LEVEL_STEP.get(st, 12))
	var excess := maxi(0, lv - min_lv)
	var cap := int((SKILL_TIER_WEAPON_CAP if is_weapon else SKILL_TIER_ARMOR_CAP).get(st, 2))
	var raw_max := 1 + int(excess / step)
	var rare_bump := 1 if (affix_count >= 6 and lv >= min_lv + 10) else 0
	var max_bonus := mini(cap, raw_max + rare_bump) if is_weapon else mini(cap, maxi(1, raw_max))
	var min_bonus := maxi(1, max_bonus - 1)
	return Vector2i(min_bonus, max_bonus)


static func roll_random_skill_bonuses(rng: RandomNumberGenerator, pool: Array, item_level: int,
		is_weapon: bool, affix_count: int, roll_slots: int) -> Dictionary:
	var out := {}
	if pool.is_empty() or roll_slots <= 0:
		return out
	var lv := clampi(item_level, 1, MAX_GEAR_LEVEL)
	var max_st := max_skill_tier_for_level(lv)
	if max_st <= 0:
		return out
	var eligible: Array[String] = []
	for raw in pool:
		var sk := str(raw)
		if skill_tier(sk) <= max_st and not (sk in eligible):
			eligible.append(sk)
	if eligible.is_empty():
		return out
	var remaining := eligible.duplicate()
	for _slot in mini(roll_slots, remaining.size()):
		var total_w := 0.0
		var weights: Array[float] = []
		for sk in remaining:
			var st := skill_tier(sk)
			var w := float(SKILL_TIER_WEIGHT.get(st, 0.6))
			weights.append(w)
			total_w += w
		var pick := rng.randf_range(0.0, total_w)
		var chosen_idx := remaining.size() - 1
		for i in remaining.size():
			pick -= weights[i]
			if pick <= 0.0:
				chosen_idx = i
				break
		var chosen_sk: String = remaining.pop_at(chosen_idx)
		var rng_bounds := skill_bonus_range(chosen_sk, lv, is_weapon, affix_count)
		if rng_bounds.y <= 0:
			continue
		var amt := 1 if rng_bounds.y <= 1 else rng.randi_range(rng_bounds.x, rng_bounds.y)
		out[chosen_sk] = amt
	return out


## Gentle scaling for high-ilvl Uniques past their unlock floor (heavily reined in vs old 3.6x).
static func flat_scale_for_level(level: int) -> float:
	var over := clampf(float(maxi(1, mini(level, MAX_GEAR_LEVEL)) - 18) / 42.0, 0.0, 1.0)
	return 1.0 + over * 0.85


static func pct_scale_for_level(level: int) -> float:
	var over := clampf(float(maxi(1, mini(level, MAX_GEAR_LEVEL)) - 18) / 42.0, 0.0, 1.0)
	return 1.0 + over * 0.40


static func _clamp_scaled_stat(key: String, value: float) -> float:
	match key:
		"damage_taken_mult": return maxf(-0.16, value)
		"skill_cd_mult": return maxf(-0.20, value)
		"dodge_chance": return minf(0.14, value)
		"passive_block_chance": return minf(0.30, value)
		"trigger_shield_ricochet_on_block": return minf(0.45, value)
		"crit_chance": return minf(0.20, value)
		"local_crit_chance": return minf(0.30, value)
		"extra_attack_chance": return minf(0.20, value)
		"move_mult": return minf(0.22, value)
		"melee_splash_pct": return minf(0.75, value)
		"two_hand_ww_chance": return minf(0.25, value)
		"mace_launch_chance": return minf(0.40, value)
		"chest_chance": return minf(0.25, value)
	if key.begins_with("trigger_"):
		return minf(0.24, value)
	return value


static func scale_unique_stats(base_stats: Dictionary, level: int) -> Dictionary:
	var lv := maxi(1, mini(level, MAX_GEAR_LEVEL))
	if lv <= 18:
		return base_stats.duplicate()
	var f_scale := flat_scale_for_level(lv)
	var p_scale := pct_scale_for_level(lv)
	var out := {}
	for key_v in base_stats:
		var key := str(key_v)
		var val := float(base_stats[key])
		if key in NO_SCALE_KEYS:
			out[key] = val
			continue
		var row: Variant = STATS.get(key)
		if row == null or val < 0.0:
			out[key] = _clamp_scaled_stat(key, val * (1.0 + (p_scale - 1.0) * 0.35)) if key in ["damage_taken_mult", "skill_cd_mult"] else val
			continue
		if row.has("scale"):
			out[key] = snappedf(val * (1.0 + (p_scale - 1.0) * 0.40), 0.01)
		elif row.get("flat", false):
			if key in ["split_shots", "pierce", "ricochet"]:
				out[key] = val
			elif key == "luck":
				out[key] = float(roundi(val * (1.0 + (p_scale - 1.0) * 0.45)))
			else:
				out[key] = float(roundi(val * f_scale))
		else:
			out[key] = _clamp_scaled_stat(key, snappedf(val * p_scale, 0.01))
	return out


# --- PoE Prefix / Suffix rolling -------------------------------------------

static func _slot_tag(piece: Dictionary) -> String:
	var slot := str(piece.get("slot", ""))
	if slot == WEAPON_SLOT:
		return archetype_of(str(piece.get("item_id", "")))
	if slot == SHIELD_SLOT:
		return "shield"
	return slot


static func _eligible_groups(piece: Dictionary, kind: String, ilvl: int, used_stats: Dictionary) -> Array[Dictionary]:
	_ensure_mod_groups()
	var tag := _slot_tag(piece)
	var out: Array[Dictionary] = []
	for grp: Dictionary in _mod_groups:
		if str(grp.kind) != kind:
			continue
		var stat_key := str(grp.stat)
		if used_stats.has(stat_key):
			continue
		var slots: Array = grp.slots
		if not ("all" in slots or tag in slots):
			continue
		# Ensure at least one tier is unlocked at `ilvl`.
		var has_tier := false
		for td: Dictionary in grp.tiers:
			if ilvl >= int(td.ilvl):
				has_tier = true
				break
		if has_tier:
			out.append(grp)
	return out


static func _roll_one_mod(rng: RandomNumberGenerator, piece: Dictionary, kind: String,
		ilvl: int, used_stats: Dictionary) -> Dictionary:
	var groups := _eligible_groups(piece, kind, ilvl, used_stats)
	if groups.is_empty():
		return {}
	var total_w := 0.0
	for grp in groups:
		total_w += float(grp.weight)
	var pick := rng.randf_range(0.0, total_w)
	var chosen: Dictionary = groups[groups.size() - 1]
	for grp in groups:
		pick -= float(grp.weight)
		if pick <= 0.0:
			chosen = grp
			break
	# Roll discrete tier from all unlocked tiers (T6/T5 NEVER disappear at high ilvl!).
	var unlocked: Array[Dictionary] = []
	var tier_total := 0.0
	for td: Dictionary in chosen.tiers:
		if ilvl >= int(td.ilvl):
			var tw := float(td.w)
			# Small gentle nudge toward better unlocked tiers on deep floors (ilvl >= 18).
			if ilvl >= 18 and int(td.t) <= 3:
				tw *= 1.22
			unlocked.append({"td": td, "w": tw})
			tier_total += tw
	var t_pick := rng.randf_range(0.0, tier_total)
	var chosen_tier: Dictionary = unlocked[0].td
	for entry in unlocked:
		t_pick -= float(entry.w)
		if t_pick <= 0.0:
			chosen_tier = entry.td
			break
	var stat_key := str(chosen.stat)
	var meta: Dictionary = STATS.get(stat_key, {})
	var raw := lerpf(float(chosen_tier.lo), float(chosen_tier.hi), rng.randf())
	var val: float
	if meta.has("scale"):
		var sc := float(meta.scale)
		val = float(roundi(raw / sc)) * sc
	elif meta.get("flat", false):
		var step := int(meta.get("step", 1))
		val = float(roundi(raw / float(step)) * step)
		if is_zero_approx(val):
			val = -1.0 if float(chosen_tier.hi) < 0.0 else 1.0
	else:
		val = snappedf(raw, 0.01)
		if is_zero_approx(val):
			val = -0.01 if float(chosen_tier.hi) < 0.0 else 0.01
	return {
		"group": str(chosen.id),
		"key": stat_key,
		"kind": kind,
		"tier": int(chosen_tier.t),
		"val": val,
		"junk": bool(chosen.get("junk", false)),
	}


static func _rare_name(rng: RandomNumberGenerator, piece: Dictionary) -> String:
	var slot := str(piece.get("slot", ""))
	var cat := "weapon" if slot == WEAPON_SLOT else ("shield" if slot == SHIELD_SLOT else ("jewelry" if slot in ["ring", "neck"] else "armor"))
	var seconds: Array = RARE_NAME_SECOND.get(cat, RARE_NAME_SECOND["weapon"])
	var w1 := str(RARE_NAME_FIRST[rng.randi_range(0, RARE_NAME_FIRST.size() - 1)])
	var w2 := str(seconds[rng.randi_range(0, seconds.size() - 1)])
	return "%s %s" % [w1, w2]


static func _apply_rarity_name(rng: RandomNumberGenerator, piece: Dictionary) -> void:
	var base_name := str(piece.get("base_name", piece.get("name", "Item")))
	piece["base_name"] = base_name
	var rar := normalize_rarity(str(piece.get("rarity", RARITY_NORMAL)))
	if rar == RARITY_UNIQUE:
		return
	if rar == RARITY_RARE:
		piece["name"] = _rare_name(rng, piece)
		return
	if rar == RARITY_MAGIC:
		var prefixes: Array = piece.get("prefixes", [])
		var title := ""
		if not prefixes.is_empty():
			var pk := str((prefixes[0] as Dictionary).get("key", ""))
			title = str(STATS.get(pk, {}).get("title", "Tempered"))
		piece["name"] = "%s %s" % [title, base_name] if not title.is_empty() else base_name
		return
	piece["name"] = base_name


## Rebuild flat `stats` dictionary from implicits + prefixes + suffixes for fast engine reads.
static func rebuild_stats(piece: Dictionary) -> Dictionary:
	var stats := {}
	var imps: Variant = piece.get("implicits", [])
	if imps is Array:
		for entry in imps:
			if entry is Dictionary and entry.has("key"):
				var k := str(entry.key)
				stats[k] = float(stats.get(k, 0.0)) + float(entry.get("val", 0.0))
	elif piece.has("implicit_stats") and piece.implicit_stats is Dictionary:
		for k: String in piece.implicit_stats:
			stats[k] = float(stats.get(k, 0.0)) + float(piece.implicit_stats[k])
	for arr_key in ["prefixes", "suffixes"]:
		var arr: Variant = piece.get(arr_key, [])
		if arr is Array:
			for m in arr:
				if m is Dictionary and m.has("key"):
					var mk := str(m.key)
					stats[mk] = float(stats.get(mk, 0.0)) + float(m.get("val", 0.0))
	piece["stats"] = stats
	return stats


## Roll a complete PoE item (Normal=2 mods, Magic=4 mods, Rare=6 mods) into `piece`.
## Legacy `count` argument maps cleanly: <=2 -> normal(2), 3..4 -> magic(4), >=5 -> rare(6).
static func roll_into(piece: Dictionary, rng: RandomNumberGenerator, _rank: int = 2,
		count: int = 2, class_grp: String = "", forced_rarity: String = "") -> void:
	var rar: String
	if not forced_rarity.is_empty():
		rar = normalize_rarity(forced_rarity)
	elif piece.has("rarity") and str(piece.rarity) in [RARITY_NORMAL, RARITY_MAGIC, RARITY_RARE]:
		rar = str(piece.rarity)
	elif count >= 5:
		rar = RARITY_RARE
	elif count >= 3:
		rar = RARITY_MAGIC
	else:
		rar = RARITY_NORMAL
	var ilvl := clampi(int(piece.get("ilvl", piece.get("level", 1))), 1, MAX_GEAR_LEVEL)
	piece["ilvl"] = ilvl
	piece["level"] = ilvl
	piece["rarity"] = rar
	piece["tier"] = ItemBases.base_tier_for_ilvl(ilvl)
	piece["upgrade_level"] = upgrade_level(piece)
	var counts := mod_counts_for_rarity(rar)
	var prefixes: Array[Dictionary] = []
	var suffixes: Array[Dictionary] = []
	var used := {}
	for _i in counts.x:
		var m := _roll_one_mod(rng, piece, "prefix", ilvl, used)
		if not m.is_empty():
			used[str(m.key)] = true
			prefixes.append(m)
	for _i in counts.y:
		var m := _roll_one_mod(rng, piece, "suffix", ilvl, used)
		if not m.is_empty():
			used[str(m.key)] = true
			suffixes.append(m)
	piece["prefixes"] = prefixes
	piece["suffixes"] = suffixes
	rebuild_stats(piece)
	# Rare +N to [Skill] roll gated strictly by ilvl >= 8.
	piece.erase("skill_bonus")
	piece.erase("skill_points")
	if ilvl >= int(SKILL_TIER_MIN_LEVEL[1]):
		var is_wep := str(piece.get("slot", "")) == WEAPON_SLOT
		var is_skill_slot := is_wep or str(piece.get("slot", "")) in ["head", "neck", "ring"]
		var chance := 0.24 if (rar == RARITY_RARE and is_skill_slot) else (0.11 if (rar == RARITY_MAGIC and is_skill_slot) else 0.0)
		if chance > 0.0 and rng.randf() < chance:
			var item_id := str(piece.get("item_id", ""))
			var arch := archetype_of(item_id)
			var s_pool: Array
			if is_wep:
				if item_id == "staff_fire":
					s_pool = WEAPON_SKILLS_BY_ARCH["staff_fire"]
				elif item_id == "staff_bone":
					s_pool = WEAPON_SKILLS_BY_ARCH["staff_bone"]
				else:
					s_pool = WEAPON_SKILLS_BY_ARCH.get(arch, WEAPON_SKILLS_BY_ARCH["melee"])
			elif str(piece.get("slot", "")) == SHIELD_SLOT:
				s_pool = WEAPON_SKILLS_BY_ARCH["shield"]
			else:
				s_pool = filter_skills_for_class(ARMOR_SKILL_POOL, class_grp)
			var rolled_sk := roll_random_skill_bonuses(rng, s_pool, ilvl, is_wep, counts.x + counts.y, 1)
			if not rolled_sk.is_empty():
				piece["skill_bonus"] = rolled_sk
	_apply_rarity_name(rng, piece)


# --- Gold-paid Peddler Tier Upgrades & Reforging ---------------------------

## Returns 0 for Normal (2 mods), 1 for Magic (4 mods), 2 for Rare (6 mods).
static func upgrade_level(piece: Dictionary) -> int:
	if piece.is_empty():
		return 0
	match normalize_rarity(str(piece.get("rarity", RARITY_NORMAL))):
		RARITY_RARE:
			return 2
		RARITY_MAGIC:
			return 1
		_:
			return 0


static func is_unique_piece(piece: Dictionary) -> bool:
	if piece.is_empty():
		return false
	return bool(piece.get("unique", false)) or normalize_rarity(str(piece.get("rarity", ""))) == RARITY_UNIQUE


static func can_reforge_piece(piece: Dictionary) -> bool:
	return not piece.is_empty() and not is_unique_piece(piece)


static func can_upgrade_piece(piece: Dictionary) -> bool:
	if piece.is_empty() or is_unique_piece(piece):
		return false
	return not next_craft_rarity(str(piece.get("rarity", RARITY_NORMAL))).is_empty()


static func upgrade_cost(piece: Dictionary) -> int:
	if not can_upgrade_piece(piece):
		return -1
	var lv := upgrade_level(piece)
	var ilvl := maxi(1, int(piece.get("ilvl", piece.get("level", 1))))
	var base := int(UPGRADE_COSTS[clampi(lv, 0, UPGRADE_COSTS.size() - 1)])
	var per_lv := 8 if lv == 0 else 16
	var raw := base + per_lv * maxi(0, ilvl - 1)
	return maxi(10, roundi(float(raw) / 5.0) * 5)


static func upgrade_preview(piece: Dictionary) -> Dictionary:
	if not can_upgrade_piece(piece):
		return {}
	var next_rar := next_craft_rarity(str(piece.get("rarity", RARITY_NORMAL)))
	var next_cnt := mod_counts_for_rarity(next_rar)
	return {
		"next_rarity": next_rar,
		"next_total_mods": next_cnt.x + next_cnt.y,
		"adds_prefixes": 1,
		"adds_suffixes": 1,
		"ilvl": maxi(1, int(piece.get("ilvl", piece.get("level", 1)))),
	}


## Upgrade any non-Unique gear piece to the next PoE tier (Normal 2 -> Magic 4 -> Rare 6),
## keeping existing modifiers and slamming +1 random Prefix + 1 random Suffix from its `ilvl` pool!
static func upgrade_tier(piece: Dictionary, rng: RandomNumberGenerator = null) -> Dictionary:
	if not can_upgrade_piece(piece):
		return {"ok": false, "message": "Already at max crafted tier (Rare) or Unique."}
	var dice := rng
	if dice == null:
		dice = RandomNumberGenerator.new()
		dice.randomize()
	var next_rar := next_craft_rarity(str(piece.get("rarity", RARITY_NORMAL)))
	var ilvl := clampi(int(piece.get("ilvl", piece.get("level", 1))), 1, MAX_GEAR_LEVEL)
	piece["ilvl"] = ilvl
	piece["level"] = ilvl
	# Ensure existing pieces (e.g. T0 starters) have structured arrays before slamming new mods.
	var prefixes: Array = (piece.get("prefixes", []) as Array).duplicate(true)
	var suffixes: Array = (piece.get("suffixes", []) as Array).duplicate(true)
	var used := {}
	for m in prefixes:
		if m is Dictionary and m.has("key"): used[str(m.key)] = true
	for m in suffixes:
		if m is Dictionary and m.has("key"): used[str(m.key)] = true
	var target := mod_counts_for_rarity(next_rar)
	var added: Array[Dictionary] = []
	while prefixes.size() < target.x:
		var mp := _roll_one_mod(dice, piece, "prefix", ilvl, used)
		if mp.is_empty(): break
		used[str(mp.key)] = true
		prefixes.append(mp)
		added.append(mp)
	while suffixes.size() < target.y:
		var ms := _roll_one_mod(dice, piece, "suffix", ilvl, used)
		if ms.is_empty(): break
		used[str(ms.key)] = true
		suffixes.append(ms)
		added.append(ms)
	piece["prefixes"] = prefixes
	piece["suffixes"] = suffixes
	piece["rarity"] = next_rar
	piece["upgrade_level"] = upgrade_level(piece)
	rebuild_stats(piece)
	_apply_rarity_name(dice, piece)
	return {"ok": true, "rarity": next_rar, "added": added}


## Wrapper for legacy callers upgrading a weapon piece directly.
static func upgrade_weapon(piece: Dictionary, rng: RandomNumberGenerator = null) -> bool:
	return bool(upgrade_tier(piece, rng).get("ok", false))


static func reforge_cost(piece: Dictionary, floor_level: int = 1) -> int:
	if piece.is_empty() or bool(piece.get("unique", false)):
		return -1
	var lv := maxi(1, maxi(floor_level, int(piece.get("ilvl", piece.get("level", 1)))))
	var count := int(piece.get("reforge_count", 0))
	var rar := normalize_rarity(str(piece.get("rarity", RARITY_NORMAL)))
	var rar_mult := 1.40 if rar == RARITY_RARE else (1.0 if rar == RARITY_MAGIC else 0.70)
	var base := float(REFORGE_BASE + REFORGE_PER_LEVEL * (lv - 1)) * rar_mult
	var raw := base * pow(REFORGE_GROWTH, float(count)) + float(count * (12 + 4 * lv))
	return maxi(10, int(roundi(raw / 5.0)) * 5)


## Reroll ALL explicit modifiers on any non-Unique item at its ilvl, preserving its Base,
## Rarity tier (2 / 4 / 6 mods), and Implicits!
static func reforge_item(piece: Dictionary, rng: RandomNumberGenerator) -> bool:
	if piece.is_empty() or bool(piece.get("unique", false)):
		return false
	var saved_reforges := int(piece.get("reforge_count", 0))
	var saved_rarity := normalize_rarity(str(piece.get("rarity", RARITY_NORMAL)))
	roll_into(piece, rng, 2, 2, "", saved_rarity)
	piece["reforge_count"] = saved_reforges + 1
	return true


static func reforge_weapon(piece: Dictionary, rng: RandomNumberGenerator) -> bool:
	return reforge_item(piece, rng)


static func display_name(piece: Dictionary) -> String:
	return str(piece.get("name", "Item"))


static func explicit_mod_count(piece: Dictionary) -> int:
	if piece.has("prefixes") or piece.has("suffixes"):
		var p: Variant = piece.get("prefixes", [])
		var s: Variant = piece.get("suffixes", [])
		return (p.size() if p is Array else 0) + (s.size() if s is Array else 0)
	return int((piece.get("stats", {}) as Dictionary).size())


## Aggregate global modifiers from all worn pieces (local weapon mods stay on the weapon).
static func total(worn: Dictionary) -> Dictionary:
	var out := {}
	for slot in worn:
		var piece: Dictionary = worn[slot]
		var stats: Dictionary = piece.get("stats", {})
		for key in stats:
			if is_local(str(key)) or str(key) == "skill_points":
				continue
			out[key] = float(out.get(key, 0.0)) + float(stats[key])
	return out


## Compute base & local-modified physical weapon damage from the item's true Base Type!
static func weapon_phys_damage(item_id: String, piece: Dictionary = {}) -> Dictionary:
	var base := float(piece.get("base_damage", 0.0))
	if base <= 0.0:
		var starter_base := ItemBases.starter_base_for(item_id)
		if not starter_base.is_empty():
			base = float(starter_base.base_damage)
		else:
			base = float(AbilityRules.ITEM_DAMAGE.get(item_id, 0.0))
	if base <= 0.0:
		return {}
	var local := local_stats(piece)
	var flat := float(local.get("local_phys_flat", 0.0))
	var pct := float(local.get("local_phys_pct", 0.0))
	var eff := (base + flat) * (1.0 + pct)
	return {"base": base, "effective": eff, "flat": flat, "pct": pct}


static func weapon_phys_line(item_id: String, piece: Dictionary = {}) -> String:
	var dmg := weapon_phys_damage(item_id, piece)
	if dmg.is_empty():
		return ""
	var eff := roundi(float(dmg.effective))
	var base := roundi(float(dmg.base))
	var is_staff := archetype_of(item_id) == "staff"
	var label := "Spell/Base Damage" if is_staff else "Physical Damage"
	if eff != base:
		return "%s: %d  (base %d)" % [label, eff, base]
	return "%s: %d" % [label, base]


static func local_stats(piece: Dictionary) -> Dictionary:
	var out := {}
	var stats: Dictionary = piece.get("stats", {})
	for key in stats:
		if is_local(str(key)):
			out[key] = float(stats[key])
	return out


static func skill_bonuses(worn: Dictionary) -> Dictionary:
	var out := {}
	for slot in worn:
		var piece: Dictionary = worn[slot]
		var stats: Dictionary = piece.get("stats", {})
		if stats.has("all_skills"):
			out["all_skills"] = int(out.get("all_skills", 0)) + roundi(float(stats["all_skills"]))
		var bonus: Variant = piece.get("skill_bonus", {})
		if bonus is Dictionary:
			for sk: String in bonus:
				out[sk] = int(out.get(sk, 0)) + int(bonus[sk])
	return out


static func granted_skills(worn: Dictionary) -> Dictionary:
	var out := {}
	for slot in worn:
		var piece: Dictionary = worn[slot]
		var grants: Variant = piece.get("grants", {})
		if grants is Dictionary:
			for sk: String in grants:
				out[sk] = maxi(int(out.get(sk, 0)), int(grants[sk]))
	return out


## Modest PoE vendor sell price (deflated vs old gold firehose).
static func sell_price(piece: Dictionary) -> int:
	if piece.is_empty():
		return 0
	var ilvl := maxi(1, int(piece.get("ilvl", piece.get("level", 1))))
	var rar := normalize_rarity(str(piece.get("rarity", RARITY_NORMAL)))
	var rar_base := 10
	match rar:
		RARITY_MAGIC: rar_base = 22
		RARITY_RARE: rar_base = 42
		RARITY_UNIQUE: rar_base = 80
	var weapon_bonus := 6 if str(piece.get("slot", "")) == WEAPON_SLOT else 0
	return maxi(8, rar_base + ilvl * 2 + weapon_bonus)


static func _format_stat_line(key: String, value: float, prefix_tag: String = "") -> String:
	var row: Variant = STATS.get(key)
	if row == null:
		return "%s%s: %s" % [prefix_tag, key.capitalize(), str(value)]
	var number := ""
	if row.has("scale"):
		number = "%+.2f" % value if float(row.scale) < 0.05 else "%+.1f" % value
	elif row.get("flat", false):
		number = "%+d" % roundi(value)
	else:
		number = "%+d%%" % roundi(value * 100.0)
	var tag := " (local)" if row.get("local", false) else ""
	if row.has("format"):
		var fmt := str(row.format)
		var body := (fmt % [number]) if "%s" in fmt else fmt.replace("%%", "%")
		return prefix_tag + body
	return "%s%s %s%s" % [prefix_tag, number, row.label, tag]


## PoE-structured item lines: Flavor, Base subtitle, Implicits, Granted/Skill bonuses,
## then explicit Prefixes [P·T#] & Suffixes [S·T#] (or flat fallback for Uniques/legacy).
static func lines(stats: Dictionary, piece: Dictionary = {}) -> PackedStringArray:
	var out := PackedStringArray()
	if piece.has("flavor") and not str(piece.flavor).is_empty():
		out.append("\"%s\"" % str(piece.flavor))
	var base_nm := str(piece.get("base_name", ""))
	if not base_nm.is_empty() and base_nm != str(piece.get("name", "")):
		out.append(base_nm)
	var has_structured := (piece.get("prefixes") is Array and not (piece.prefixes as Array).is_empty()) \
		or (piece.get("suffixes") is Array and not (piece.suffixes as Array).is_empty())
	var imps: Variant = piece.get("implicits", [])
	if imps is Array and not (imps as Array).is_empty():
		for imp in imps:
			if imp is Dictionary and imp.has("key"):
				out.append(_format_stat_line(str(imp.key), float(imp.get("val", 0.0)), "[Implicit] "))
		out.append("──────────")
	if piece.has("grants") and piece.grants is Dictionary:
		for sk: String in piece.grants:
			out.append("Grants Lv%d %s" % [int(piece.grants[sk]), skill_display_name(sk)])
	if piece.has("skill_bonus") and piece.skill_bonus is Dictionary:
		var sb_keys: Array[String] = []
		for sk in piece.skill_bonus:
			sb_keys.append(str(sk))
		sb_keys.sort_custom(func(a: String, b: String) -> bool:
			var va := int(piece.skill_bonus[a])
			var vb := int(piece.skill_bonus[b])
			return va > vb if va != vb else skill_display_name(a) < skill_display_name(b))
		for sk: String in sb_keys:
			out.append("+%d to %s" % [int(piece.skill_bonus[sk]), skill_display_name(sk)])
	if has_structured:
		for m in (piece.get("prefixes", []) as Array):
			if m is Dictionary and m.has("key"):
				out.append(_format_stat_line(str(m.key), float(m.get("val", 0.0)), "[P·T%d] " % int(m.get("tier", 6))))
		for m in (piece.get("suffixes", []) as Array):
			if m is Dictionary and m.has("key"):
				out.append(_format_stat_line(str(m.key), float(m.get("val", 0.0)), "[S·T%d] " % int(m.get("tier", 6))))
		return out
	for key in stats:
		if str(key) == "skill_points":
			continue
		out.append(_format_stat_line(str(key), float(stats[key])))
	return out
