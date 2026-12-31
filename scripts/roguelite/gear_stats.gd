extends RefCounted
## Path of Exile-style item modifier engine for weapons, armor, and jewelry.
##
## Rules:
## - Local weapon modifiers (`local_phys_flat`, `local_phys_pct`,
##   `local_attack_speed`, `local_crit_chance`) live ON the weapon only and are
##   excluded from `total()` so they scale that weapon's own base.
## - Global modifiers (`fire_damage_mult`, `spell_damage_mult`, `luck`,
##   `currency_mult`, `chest_chance`, `split_shots`, `pierce`, `ricochet`,
##   `air_jumps`, etc.) sum across every worn slot.
## - Weapons roll archetype-smart affix pools (staves never roll dead bow/melee
##   filler; bows roll arrow/projectile/marksman mods; melee rolls local phys,
##   attack speed, crit, and martial mods).
## - Chase Uniques carry hand-crafted build-defining modifiers & skill grants.
## - Any weapon can be upgraded at the Peddler's Forge (`+1`..`+5`) and reforged
##   (rerolling random affixes while preserving `+level` and implicits).

const LecternTree = preload("res://scripts/roguelite/lectern_tree.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")

const JEWELRY := {"ring": "ring_blood", "neck": "neck_ember"}
const WEAPON_SLOT := "main"
const SHIELD_SLOT := "off"
const SHIELD_IDS := ["shield_buckler", "shield_kite", "shield_tower"]
const MAX_UPGRADE := 5
const MAX_GEAR_LEVEL := 60
const MAX_GEAR_TIER := 10
const TIER_NAMES := [
	"", "Initiate", "Ironbound", "Veteran", "Warden", "Sanctified",
	"Ascendant", "Runeforged", "Dreadnought", "Mythic", "Godslayer",
]
const TIER_PREFIXES := {
	5: ["Sanctified", "Reliquary", "Hallowed", "Sunborn", "Gilded"],
	6: ["Ascendant", "Astral", "Stormbound", "Dawnforged", "Valor"],
	7: ["Runeforged", "Voidtouched", "Aether", "Riftborn", "Soulfire"],
	8: ["Dreadnought", "Abyssal", "Sovereign", "Worldbreaker", "Bloodlord's"],
	9: ["Mythic", "Eternal", "Empyrean", "Cataclysm", "Titanborn"],
	10: ["Godslayer", "Celestial", "Apotheosis", "Immortal", "Omniscient"],
}
const TIER_SUFFIXES := {
	5: ["of the Warden", "of Ash", "of Vigor", "of Precision", "of Iron"],
	6: ["of the Sky", "of Ruin", "of Storms", "of the Phoenix", "of Valor"],
	7: ["of the Rift", "of the Ossuary", "of Runes", "of Annihilation", "of Wrath"],
	8: ["of Dominion", "of the Abyss", "of Blood", "of the Colossus", "of Conquest"],
	9: ["of Eternity", "of the Pantheon", "of Cataclysm", "of Starlight", "of Kings"],
	10: ["of Heaven's Edge", "of the Final Dawn", "of Oblivion", "of Ascension", "of Gods"],
}
const NO_SCALE_KEYS := [
	"liar_growth", "screaming_meatball", "a10_warthog", "mace_knockback_build",
	"dual_wield_unlock", "minion_immolation", "overheat_level", "ossuary_chain_cap",
	"axe_throw_chance", "all_skills", "air_jumps", "trigger_fly_on_jump",
]

## Skill-Tier x Item-Level rules for `+N to [Random Skill]` rolls on weapons & gear.
## Higher-tier skills unlock at higher item levels and grant fewer raw +levels than
## Tier 1 skills on the same item level; higher-level weapons push +levels up smoothly.
const SKILL_TIER_MIN_LEVEL := {1: 1, 2: 5, 3: 12, 4: 22}
const SKILL_TIER_LEVEL_STEP := {1: 11, 2: 13, 3: 16, 4: 20}
const SKILL_TIER_WEAPON_CAP := {1: 6, 2: 5, 3: 4, 4: 3}
const SKILL_TIER_ARMOR_CAP := {1: 4, 2: 3, 3: 3, 4: 2}
const SKILL_TIER_WEIGHT := {1: 1.00, 2: 0.85, 3: 0.65, 4: 0.42}
const UPGRADE_COSTS := [45, 75, 120, 185, 275]
const REFORGE_BASE := 45
const REFORGE_PER_LEVEL := 15
const REFORGE_GROWTH := 1.45

const RARITY_UNIQUE := "unique"
const UNIQUE_COLOR := Color("ff7a2e")

## Archetype classification for smart affix rolling and pivot detection.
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

## Archetype-specific affix & skill-bonus pools (zero dead cross-archetype rolls!).
const WEAPON_POOL_BY_ARCH := {
	"staff": {
		"specialties": ["fire_damage_mult", "spell_damage_mult", "skill_cd_mult", "ability_radius", "dot_damage_mult",
			"local_phys_flat", "local_phys_pct", "local_attack_speed"],
		"bone_specialties": ["spell_damage_mult", "minion_damage_mult", "minion_duration_mult", "minion_life_mult", "skill_cd_mult", "dot_damage_mult",
			"local_phys_flat", "local_phys_pct", "local_attack_speed"],
		"extras": ["fire_damage_mult", "spell_damage_mult", "local_phys_flat", "local_phys_pct", "local_attack_speed", "attack_mult",
			"crit_chance", "crit_mult_flat",
			"ability_radius", "dot_damage_mult", "skill_cd_mult", "stamina_regen",
			"trigger_fireball_on_crit", "trigger_meteor_on_crit", "trigger_bone_spear_on_hit",
			"trigger_fire_nova_on_hit", "trigger_corpse_explosion_on_kill", "trigger_raise_dead_on_kill",
			"minion_damage_mult", "minion_duration_mult", "minion_life_mult", "luck", "currency_mult", "chest_chance"],
		"skills": ["fireball", "ember_edge", "fire_ray", "fire_nova", "flame_wall", "meteor", "fire_tornado", "phoenix", "pyromancer",
			"bone_spear", "bone_shrapnel", "bone_prison", "soul_harvest", "raise_dead", "corpse_explosion", "summon_demon"],
		"fire_skills": ["fireball", "ember_edge", "fire_ray", "fire_nova", "flame_wall", "meteor", "fire_tornado", "phoenix", "pyromancer"],
		"bone_skills": ["bone_spear", "bone_shrapnel", "bone_prison", "soul_harvest", "raise_dead", "corpse_explosion", "summon_demon"],
	},
	"bow": {
		"specialties": ["local_phys_flat", "local_phys_pct", "local_attack_speed", "local_crit_chance", "arrow_damage_mult"],
		"extras": ["local_phys_flat", "local_phys_pct", "local_attack_speed", "local_crit_chance",
			"arrow_damage_mult", "bow_draw_mult", "crit_mult_flat", "damage_far_mult", "extra_attack_chance",
			"trigger_fireball_on_hit", "trigger_fireball_on_crit", "trigger_bone_spear_on_hit",
			"trigger_arrow_rain_on_hit", "trigger_fan_knives_on_hit", "trigger_meteor_on_crit",
			"projectile_speed_mult", "move_mult", "luck", "currency_mult"],
		"skills": ["barrage", "arrow_rain", "big_arrow", "fly"],
	},
	"xbow": {
		"specialties": ["local_phys_flat", "local_phys_pct", "local_attack_speed", "local_crit_chance", "arrow_damage_mult"],
		"extras": ["local_phys_flat", "local_phys_pct", "local_attack_speed", "local_crit_chance",
			"arrow_damage_mult", "crit_mult_flat", "damage_far_mult", "extra_attack_chance",
			"trigger_fireball_on_hit", "trigger_fireball_on_crit", "trigger_bone_spear_on_hit",
			"trigger_arrow_rain_on_hit", "projectile_speed_mult", "knockback_mult", "luck", "currency_mult"],
		"skills": ["barrage", "arrow_rain", "big_arrow", "fly"],
	},
	"melee": {
		"specialties": ["local_phys_flat", "local_phys_pct", "local_attack_speed", "local_crit_chance", "melee_damage_mult"],
		"extras": ["local_phys_flat", "local_phys_pct", "local_attack_speed", "local_crit_chance",
			"melee_damage_mult", "melee_splash_pct", "offhand_damage_mult", "crit_mult_flat",
			"extra_attack_chance", "melee_reach", "knockback_mult",
			"trigger_whirlwind_on_hit", "trigger_whirling_axe_on_hit", "trigger_earthquake_on_hit",
			"trigger_fire_nova_on_hit", "trigger_ember_edge_on_crit", "trigger_fireball_on_crit",
			"flat_heal_on_kill", "damage_wounded", "damage_moving", "luck", "currency_mult"],
		"skills": ["throw", "blade_dance", "whirling_axe", "impale", "earthsplitter", "bladestorm", "earthquake", "ember_edge", "avatar"],
	},
	"dagger": {
		"specialties": ["local_phys_flat", "local_phys_pct", "local_attack_speed", "local_crit_chance", "melee_damage_mult"],
		"extras": ["local_phys_flat", "local_phys_pct", "local_attack_speed", "local_crit_chance",
			"melee_damage_mult", "melee_splash_pct", "offhand_damage_mult", "crit_mult_flat",
			"extra_attack_chance", "move_mult", "damage_on_kill",
			"trigger_fan_knives_on_hit", "trigger_whirlwind_on_hit", "trigger_ember_edge_on_crit",
			"trigger_bone_spear_on_hit", "flat_heal_on_kill", "dot_damage_mult", "luck", "currency_mult"],
		"skills": ["fan_of_knives", "blade_dance", "throw", "ember_edge", "ambush", "grapple_hook", "fly", "bladestorm"],
	},
}

## Each armor/jewelry slot has a dependable base and distinct specialties.
const BASE := {
	"head": "max_hp_flat", "chest": "damage_taken_flat", "hands": "power",
	"legs": "stamina", "feet": "move_mult", "ring": "power", "neck": "crit_chance",
}
const SHIELD_BASE := "passive_block_chance"
const SPECIALTIES := {
	"head": ["damage_taken_mult", "stamina_regen", "stamina", "flat_heal_on_kill", "max_stamina_mult", "minion_life_mult", "luck"],
	"chest": ["max_hp_flat", "damage_taken_mult", "stamina", "flat_heal_on_kill", "max_stamina_mult", "max_hp_mult", "minion_life_mult"],
	"hands": ["attack_mult", "crit_chance", "damage_fresh", "damage_on_kill", "melee_damage_mult", "melee_splash_pct", "offhand_damage_mult", "skill_cd_mult", "minion_damage_mult", "trigger_fan_knives_on_hit"],
	"legs": ["damage_moving", "damage_fresh", "power", "damage_wounded", "arrow_damage_mult", "dodge_chance", "trigger_earthquake_on_hit"],
	"feet": ["stamina_regen", "stamina_on_kill", "stamina", "damage_taken_mult", "luck", "air_jumps", "trigger_fly_on_jump"],
	"ring": ["damage_wounded", "damage_on_kill", "crit_chance", "attack_mult", "fire_damage_mult", "dot_damage_mult", "minion_damage_mult", "minion_life_mult", "trigger_fireball_on_crit", "trigger_corpse_explosion_on_kill", "luck", "chest_chance"],
	"neck": ["crit_mult_flat", "damage_fresh", "damage_wounded", "damage_mult", "spell_damage_mult", "ability_radius", "minion_duration_mult", "minion_life_mult", "trigger_meteor_on_crit", "trigger_fire_nova_on_hit", "luck", "currency_mult"],
	"off": ["shield_thorns", "damage_taken_flat", "damage_taken_mult", "max_hp_flat", "max_hp_mult", "shield_damage_mult", "block_heal_flat", "trigger_shield_ricochet_on_block"],
}
const SHIELD_EXTRA := ["max_hp_flat", "max_hp_mult", "damage_taken_flat", "damage_taken_mult",
	"shield_thorns", "block_heal_flat", "shield_damage_mult", "trigger_shield_ricochet_on_block",
	"melee_damage_mult", "knockback_mult", "stamina", "stamina_regen", "flat_heal_on_kill", "luck"]
const SHIELD_SKILL_POOL := ["shield_ricochet", "throw", "blade_dance", "earthsplitter", "impale", "earthquake", "bladestorm", "avatar"]
const EXTRA := ["max_hp_flat", "stamina", "move_mult", "stamina_regen", "damage_taken_mult",
	"stamina_on_kill", "currency_mult", "max_stamina_mult", "luck", "chest_chance",
	"fire_damage_mult", "spell_damage_mult", "melee_damage_mult", "arrow_damage_mult",
	"dot_damage_mult", "ability_radius",
	"minion_damage_mult", "minion_duration_mult", "minion_life_mult",
	"extra_attack_chance", "flat_heal_on_kill", "dodge_chance", "skill_cd_mult"]

const ARMOR_SKILL_POOL := [
	"fireball", "ember_edge", "fire_ray", "fire_nova", "flame_wall", "fire_tornado", "meteor", "phoenix", "pyromancer",
	"bone_spear", "bone_shrapnel", "bone_prison", "raise_dead", "soul_harvest", "corpse_explosion", "summon_demon",
	"throw", "whirling_axe", "blade_dance", "shield_ricochet", "earthsplitter", "impale", "bladestorm", "earthquake", "avatar",
	"barrage", "arrow_rain", "fan_of_knives", "ambush", "grapple_hook", "big_arrow", "fly",
	"the_boys", "temporal_afterimage", "spectral_orbit",
]

## Complete stat catalog (values stored in combat units: points for flat, signed fractions for %).
const STATS := {
	"max_hp_flat": {"label": "max life", "low": 8, "high": 24, "flat": true, "title": "Oakheart"},
	"max_hp_mult": {"label": "max life", "low": 6, "high": 16, "title": "Titan's"},
	"damage_taken_flat": {"label": "incoming damage per hit", "low": -1, "high": -4, "flat": true, "title": "Bastion"},
	"damage_taken_mult": {"label": "all damage taken", "low": -3, "high": -7, "title": "Ironbark"},
	"stamina": {"label": "max stamina", "low": 80, "high": 220, "step": 10, "flat": true, "title": "Deepwell"},
	"max_stamina_mult": {"label": "base max stamina", "low": 6, "high": 16, "title": "Tireless"},
	"stamina_regen": {"label": "stamina recovery", "low": 6, "high": 18, "title": "Windwoven"},
	"stamina_on_kill": {"label": "stamina on kill", "low": 20, "high": 70, "step": 10, "flat": true, "title": "Second Wind"},
	"flat_heal_on_kill": {"label": "life on kill", "low": 1, "high": 4, "flat": true, "title": "Lifedrinker"},
	"move_mult": {"label": "move speed", "low": 4, "high": 10, "title": "Strider's"},
	"dodge_chance": {"label": "dodge chance", "low": 3, "high": 9, "title": "Mistveil"},
	"air_jumps": {"label": "air jump", "low": 1, "high": 1, "flat": true, "title": "Skybound"},
	"currency_mult": {"label": "gold earned", "low": 6, "high": 18, "title": "Gilt"},
	"luck": {"label": "luck", "low": 1, "high": 4, "flat": true, "title": "Gilded"},
	"chest_chance": {"label": "extra chest chance", "low": 5, "high": 16, "title": "Prospector's"},
	"power": {"label": "base damage", "low": 2, "high": 6, "flat": true, "title": "Warforged"},
	"attack_mult": {"label": "attack speed", "low": 5, "high": 14, "title": "Quicksteel"},
	"crit_chance": {"label": "crit chance", "low": 3, "high": 10, "title": "Hawkeye"},
	"crit_mult_flat": {"label": "crit damage", "low": 14, "high": 38, "title": "Shatterstar"},
	"damage_mult": {"label": "damage", "low": 6, "high": 16, "title": "Wrathful"},
	"damage_moving": {"label": "damage while moving", "low": 10, "high": 22, "title": "Stampede"},
	"damage_fresh": {"label": "damage at 75%+ stamina", "low": 10, "high": 22, "title": "First Light"},
	"damage_wounded": {"label": "damage below half life", "low": 14, "high": 30, "title": "Last Stand"},
	"damage_on_kill": {"label": "damage for 4s after a kill", "low": 8, "high": 20, "title": "Bloodrush"},
	"damage_far_mult": {"label": "far-range damage", "low": 10, "high": 26, "title": "Eagle-Eye"},
	"damage_close_mult": {"label": "close-range damage", "low": 10, "high": 24, "title": "Brawler's"},
	"damage_planted_mult": {"label": "damage while standing", "low": 10, "high": 24, "title": "Bastion"},
	"bow_draw_mult": {"label": "bow draw speed", "low": 6, "high": 18, "title": "Quickdraw"},
	"projectile_speed_mult": {"label": "projectile speed", "low": 10, "high": 28, "title": "Zephyr"},
	"split_shots": {"label": "additional arrow", "low": 1, "high": 2, "flat": true, "title": "Volley"},
	"pierce": {"label": "pierce", "low": 1, "high": 2, "flat": true, "title": "Skewer"},
	"ricochet": {"label": "ricochet", "low": 1, "high": 2, "flat": true, "title": "Trickshot"},
	"ability_radius": {"label": "spell area radius", "low": 8, "high": 24, "title": "Tempest"},
	"dot_damage_mult": {"label": "burn/bleed/dot damage", "low": 10, "high": 28, "title": "Searing"},
	"melee_reach": {"label": "melee reach (m)", "low": 20, "high": 50, "scale": 0.01, "title": "Longarm"},
	"knockback_mult": {"label": "knockback", "low": 12, "high": 32, "title": "Breaker's"},
	"skill_cd_mult": {"label": "skill & spell cooldown", "low": -5, "high": -14, "title": "Hasty"},
	"all_skills": {"label": "to all skills", "low": 1, "high": 1, "flat": true, "title": "Archmage's"},
	# PoE-style local weapon modifiers (scale this weapon's own base).
	"local_phys_flat": {"label": "physical damage", "low": 3, "high": 14, "flat": true, "local": true, "title": "Tempered"},
	"local_phys_pct": {"label": "physical damage", "low": 12, "high": 48, "local": true, "title": "Cruel"},
	"local_attack_speed": {"label": "attack speed", "low": 5, "high": 20, "local": true, "title": "Vicious"},
	"local_crit_chance": {"label": "crit chance", "low": 6, "high": 26, "local": true, "title": "Precise"},
	# PoE-style global elemental & archetype modifiers.
	"fire_damage_mult": {"label": "fire damage", "low": 10, "high": 28, "title": "Ashen"},
	"spell_damage_mult": {"label": "spell damage", "low": 10, "high": 28, "title": "Runic"},
	"melee_damage_mult": {"label": "melee damage", "low": 10, "high": 28, "title": "Brutal"},
	"arrow_damage_mult": {"label": "projectile damage", "low": 10, "high": 28, "title": "Fletcher's"},
	"cast_speed_mult": {"label": "cooldown reduction", "low": 7, "high": 20, "title": "Arcane"},
	"extra_attack_chance": {"label": "extra swing/shot chance", "low": 5, "high": 14, "title": "Twin-Edge"},
	# Minion modifiers (apply to Raise Dead skeletons, The Boys, and summoned allies).
	"minion_damage_mult": {"label": "minion damage", "format": "Minions deal %s more damage", "low": 14, "high": 38, "title": "Commander's"},
	"minion_duration_mult": {"label": "minion duration", "format": "Minions last %s longer", "low": 15, "high": 40, "title": "Undying"},
	"minion_life_mult": {"label": "minion life", "format": "Minions have %s more life", "low": 16, "high": 45, "title": "Ossuary"},
	"minion_immolation": {"label": "minion immolation", "format": "Minions burn nearby foes for %s of max life/sec", "low": 20, "high": 20, "title": "Immolated"},
	# Weapon class implicit & Dual Wield / Cleave Splash / Trigger-Skill modifiers.
	"axe_throw_chance": {"label": "axe throw proc", "format": "%s chance on hit to throw axe at a random nearby foe", "low": 10, "high": 10, "title": "Hurler's"},
	"melee_splash_pct": {"label": "melee cleave splash", "format": "Melee hits splash %s damage to nearby foes", "low": 25, "high": 65, "title": "Cleaving"},
	"offhand_damage_mult": {"label": "off-hand weapon damage", "low": 12, "high": 28, "title": "Twin-Handed"},
	"dual_wield_unlock": {"label": "dual wield", "format": "Unlocks Dual Wielding any two 1H weapons", "low": 1, "high": 1, "flat": true, "title": "Ambidextrous"},
	"two_hand_ww_chance": {"label": "2H whirlwind proc", "format": "%s chance on 2H melee hit to cast Bladestorm (scales with skill)", "low": 8, "high": 18, "title": "Tempest"},
	"trigger_fireball_on_hit": {"label": "Fireball on hit", "format": "%s chance on hit to cast Fireball (scales with skill)", "low": 8, "high": 18, "title": "Cinder-Cast"},
	"trigger_fireball_on_crit": {"label": "Fireball on crit", "format": "%s chance on crit to cast Fireball (scales with skill)", "low": 14, "high": 32, "title": "Pyre-Crit"},
	"trigger_bone_spear_on_hit": {"label": "Bone Spear on hit", "format": "%s chance on hit to cast Bone Spear (scales with skill)", "low": 8, "high": 18, "title": "Marrow-Shot"},
	"trigger_meteor_on_crit": {"label": "Meteor on crit", "format": "%s chance on crit to call Meteor (scales with skill)", "low": 10, "high": 24, "title": "Starfall"},
	"trigger_fire_nova_on_hit": {"label": "Flame Nova on hit", "format": "%s chance on hit to erupt Flame Nova (scales with skill)", "low": 8, "high": 18, "title": "Supernova"},
	"trigger_whirlwind_on_hit": {"label": "Bladestorm on hit", "format": "%s chance on melee hit to cast Bladestorm (scales with skill)", "low": 6, "high": 15, "title": "Whirling"},
	"trigger_whirling_axe_on_hit": {"label": "Whirling Axe on hit", "format": "%s chance on melee hit to hurl Whirling Axe (scales with skill)", "low": 8, "high": 18, "title": "Cyclone"},
	"trigger_earthquake_on_hit": {"label": "Earthquake on hit", "format": "%s chance on melee hit to trigger Earthquake (scales with skill)", "low": 6, "high": 14, "title": "Seismic"},
	"trigger_arrow_rain_on_hit": {"label": "Arrow Rain on hit", "format": "%s chance on hit to call Arrow Rain (scales with skill)", "low": 6, "high": 14, "title": "Skyfall"},
	"trigger_fan_knives_on_hit": {"label": "Fan of Knives on hit", "format": "%s chance on hit to burst Fan of Knives (scales with skill)", "low": 8, "high": 18, "title": "Razorfan"},
	"trigger_corpse_explosion_on_kill": {"label": "Corpse Explosion on kill", "format": "%s chance on kill to trigger Corpse Explosion (scales with skill)", "low": 12, "high": 26, "title": "Blightburst"},
	"trigger_raise_dead_on_kill": {"label": "Raise Dead on kill", "format": "%s chance on kill to Raise Dead (scales with skill)", "low": 10, "high": 22, "title": "Gravelord's"},
	"trigger_ember_edge_on_crit": {"label": "Ember Edge on crit", "format": "%s chance on crit to ignite Ember Edge (scales with skill)", "low": 15, "high": 32, "title": "Kindled"},
	"trigger_fly_on_jump": {"label": "Fly on jump", "format": "%s chance on jump to trigger Fly", "low": 5, "high": 10, "title": "Skyborn"},
	# Shield / Bulwark modifiers (active while wielding a shield in Off-Hand).
	"passive_block_chance": {"label": "passive block chance", "format": "%s passive block chance (with shield)", "low": 5, "high": 15, "title": "Bulwark"},
	"shield_thorns": {"label": "block thorns", "format": "Blocking erupts %s thorns damage to nearby foes", "low": 14, "high": 38, "flat": true, "title": "Spiked"},
	"block_heal_flat": {"label": "life on block", "format": "Restore %s life when blocking with a shield", "low": 2, "high": 7, "flat": true, "title": "Aegis"},
	"shield_damage_mult": {"label": "damage with shield", "format": "%s damage while wielding a shield", "low": 10, "high": 26, "title": "Vanguard's"},
	"trigger_shield_ricochet_on_block": {"label": "Shield Ricochet on block", "format": "%s chance on block to hurl Shield Ricochet (scales with skill)", "low": 15, "high": 35, "title": "Rebounding"},
	"overheat_level": {"label": "Overheat rank", "format": "Overheat rank %s (+5%% atk spd/stack while Ember Edge active; explodes at max stacks)", "low": 1, "high": 1, "flat": true, "title": "Overheated"},
	"screaming_meatball": {"label": "Screaming Meatball", "format": "2H Mace swings magnetically weld slain foes onto the head (+5%% size & +20%% blunt dmg/body, 20s meat-shield; scroll mid-swing to yeet into bone shrapnel)", "low": 1, "high": 1, "flat": true, "title": "Gravemaw"},
	"a10_warthog": {"label": "A-10 Warthog", "format": "Bow shots blast massive backward recoil, infuse fire & scale damage directly with movement speed; scroll for Full-Auto Mag Dump (20 arrows/0.5s + 2s near-zero gravity)", "low": 1, "high": 1, "flat": true, "title": "Afterburner"},
	"ossuary_chain_cap": {"label": "Ossuary corpse chains", "format": "Chain-hook up to %s slain ragdoll corpses (+10%% spell & necromancy dmg each while tethered)", "low": 1, "high": 1, "flat": true, "title": "Ossuary"},
	"mace_launch_chance": {"label": "2H Mace ragdoll launch chance", "format": "%s chance on 2H Mace kill to launch slain foes as frictionless glowing ragdoll corpses (collisions deal weapon dmg)", "low": 6, "high": 30, "title": "Kinetic"},
	"mace_knockback_build": {"label": "Grand Slam", "format": "2H Mace attack speed massively multiplies knockback & frictionless glowing ragdoll launch speed; flying corpses slam other foes for weapon dmg", "low": 1, "high": 1, "flat": true, "title": "Cometbreaker"},
	"liar_growth": {"label": "Uncapped Blade Growth", "format": "Uncapped Blade Growth: Every consecutive hit adds +3%% weapon length, +3%% bleed, and +3%% cleave force for the rest of the wave (no cap)", "low": 1, "high": 1, "flat": true, "title": "The Liar"},
}


static func archetype_of(item_id: String) -> String:
	return str(ITEM_ARCHETYPE.get(item_id, "melee"))


static func archetype_label(item_id: String) -> String:
	return str(ARCHETYPE_LABELS.get(archetype_of(item_id), "WEAPON"))


static func is_local(key: String) -> bool:
	return bool(STATS.get(key, {}).get("local", false))


const CLASS_OFF_STATS := {
	"staff": [
		"arrow_damage_mult", "bow_draw_mult", "melee_damage_mult", "melee_splash_pct",
		"offhand_damage_mult", "passive_block_chance", "shield_thorns", "block_heal_flat",
		"shield_damage_mult", "trigger_earthquake_on_hit", "trigger_fan_knives_on_hit",
		"trigger_whirlwind_on_hit", "trigger_whirling_axe_on_hit", "trigger_shield_ricochet_on_block",
	],
	"ranged": [
		"melee_damage_mult", "melee_splash_pct", "offhand_damage_mult", "spell_damage_mult",
		"minion_damage_mult", "minion_duration_mult", "minion_life_mult",
		"passive_block_chance", "shield_thorns", "block_heal_flat", "shield_damage_mult",
		"trigger_earthquake_on_hit", "trigger_whirlwind_on_hit", "trigger_whirling_axe_on_hit",
		"trigger_corpse_explosion_on_kill", "trigger_raise_dead_on_kill", "trigger_shield_ricochet_on_block",
	],
	"melee": [
		"arrow_damage_mult", "bow_draw_mult", "spell_damage_mult",
		"minion_damage_mult", "minion_duration_mult", "minion_life_mult",
		"trigger_corpse_explosion_on_kill", "trigger_raise_dead_on_kill",
	],
	"dagger": [
		"arrow_damage_mult", "bow_draw_mult", "spell_damage_mult",
		"minion_damage_mult", "minion_duration_mult", "minion_life_mult",
		"trigger_corpse_explosion_on_kill", "trigger_raise_dead_on_kill",
	],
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


static func filter_stats_for_class(pool: Array, class_grp: String) -> Array:
	if class_grp.is_empty() or not CLASS_OFF_STATS.has(class_grp):
		return pool
	var banned: Array = CLASS_OFF_STATS[class_grp]
	var out: Array = []
	for entry in pool:
		if not (str(entry) in banned):
			out.append(entry)
	return out if not out.is_empty() else pool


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
	return clampi(1 + int((clampi(level, 1, MAX_GEAR_LEVEL) - 1) / 6), 1, MAX_GEAR_TIER)


static func tier_name(tier: int) -> String:
	return str(TIER_NAMES[clampi(tier, 1, MAX_GEAR_TIER)])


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
	return 1


## Exact [min, max] `+N` skill-level roll for `skill_id` on an item of `item_level`.
## Returns Vector2i.ZERO if the item's level is below the skill tier's unlock threshold.
static func skill_bonus_range(skill_id: String, item_level: int, is_weapon: bool,
		affix_count: int = 3) -> Vector2i:
	var lv := clampi(item_level, 1, MAX_GEAR_LEVEL)
	var st := skill_tier(skill_id)
	var min_lv := int(SKILL_TIER_MIN_LEVEL.get(st, 1))
	if lv < min_lv:
		return Vector2i.ZERO
	var step := int(SKILL_TIER_LEVEL_STEP.get(st, 11))
	var excess := maxi(0, lv - min_lv)
	var cap := int((SKILL_TIER_WEAPON_CAP if is_weapon else SKILL_TIER_ARMOR_CAP).get(st, 3))
	var weapon_max := 1 + int(excess / step)
	var rare_bump := 0
	if st == 1 and affix_count >= 4 and lv >= min_lv + 4:
		rare_bump = 1
	elif st == 2 and affix_count >= 5 and lv >= min_lv + 6:
		rare_bump = 1
	elif st == 3 and affix_count >= 5 and lv >= min_lv + 10:
		rare_bump = 1
	elif st == 4 and affix_count >= 5 and lv >= 48:
		rare_bump = 1
	var max_bonus := mini(cap, weapon_max + rare_bump) if is_weapon else mini(cap, maxi(1, weapon_max + rare_bump - 1))
	var min_bonus := maxi(1, max_bonus - (2 if max_bonus >= 4 else 1))
	return Vector2i(min_bonus, max_bonus)


## Roll 1..N distinct random `+levels to [Skill]` bonuses gated by skill tier & item level.
static func roll_random_skill_bonuses(rng: RandomNumberGenerator, pool: Array, item_level: int,
		is_weapon: bool, affix_count: int, roll_slots: int) -> Dictionary:
	var out := {}
	if pool.is_empty() or roll_slots <= 0:
		return out
	var lv := clampi(item_level, 1, MAX_GEAR_LEVEL)
	var max_st := max_skill_tier_for_level(lv)
	var eligible: Array[String] = []
	for raw in pool:
		var sk := str(raw)
		if skill_tier(sk) <= max_st and not (sk in eligible):
			eligible.append(sk)
	if eligible.is_empty():
		for raw in pool:
			var sk := str(raw)
			if not (sk in eligible):
				eligible.append(sk)
	var remaining := eligible.duplicate()
	for _slot in mini(roll_slots, remaining.size()):
		var total_w := 0.0
		var weights: Array[float] = []
		for sk in remaining:
			var st := skill_tier(sk)
			var w := float(SKILL_TIER_WEIGHT.get(st, 0.7))
			# Deep endgame gear softens the tier rarity curve so T3/T4 skills show up more often.
			if lv >= 32 and st >= 3:
				w = minf(1.0, w + 0.18)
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
		var amt := 1 if rng_bounds.y <= 1 else rng.randi_range(rng_bounds.x, rng_bounds.y)
		out[chosen_sk] = amt
	return out


## Smooth continuous stat scaling past Tier 1 (LV 1-6 = 1.00x) all the way up to Level 60!
static func flat_scale_for_level(level: int) -> float:
	var over := clampf(float(maxi(1, mini(level, MAX_GEAR_LEVEL)) - 6) / 54.0, 0.0, 1.0)
	return 1.0 + over * 2.60


static func pct_scale_for_level(level: int) -> float:
	var over := clampf(float(maxi(1, mini(level, MAX_GEAR_LEVEL)) - 6) / 54.0, 0.0, 1.0)
	return 1.0 + over * 1.15


static func _clamp_scaled_stat(key: String, value: float) -> float:
	match key:
		"damage_taken_mult": return maxf(-0.22, value)
		"skill_cd_mult": return maxf(-0.30, value)
		"dodge_chance": return minf(0.18, value)
		"passive_block_chance": return minf(0.36, value)
		"trigger_shield_ricochet_on_block": return minf(0.65, value)
		"crit_chance": return minf(0.28, value)
		"local_crit_chance": return minf(0.42, value)
		"extra_attack_chance": return minf(0.35, value)
		"move_mult": return minf(0.28, value)
		"melee_splash_pct": return minf(1.25, value)
		"two_hand_ww_chance": return minf(0.40, value)
		"mace_launch_chance": return minf(0.60, value)
		"chest_chance": return minf(0.45, value)
	if key.begins_with("trigger_"):
		return minf(0.45, value)
	return value


static func scale_unique_stats(base_stats: Dictionary, level: int) -> Dictionary:
	var lv := maxi(1, mini(level, MAX_GEAR_LEVEL))
	if lv <= 6:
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
		if row == null or val < 0.0 and key in ["max_hp_mult", "damage_taken_mult", "skill_cd_mult"]:
			out[key] = _clamp_scaled_stat(key, val * (1.0 + (p_scale - 1.0) * 0.45)) if key in ["damage_taken_mult", "skill_cd_mult"] else val
			continue
		if row.has("scale"):
			out[key] = float(roundi(val * (1.0 + (p_scale - 1.0) * 0.55) * 100.0)) / 100.0
		elif row.get("flat", false):
			if key in ["split_shots", "pierce", "ricochet"]:
				out[key] = float(mini(5, roundi(val) + (1 if lv >= 30 else 0) + (1 if lv >= 48 else 0)))
			elif key == "luck":
				out[key] = float(roundi(val * (1.0 + (p_scale - 1.0) * 0.70)))
			else:
				out[key] = float(roundi(val * f_scale))
		else:
			out[key] = _clamp_scaled_stat(key, float(roundi(val * p_scale * 100.0)) / 100.0)
	return out


static func roll_into(piece: Dictionary, rng: RandomNumberGenerator, rank: int, count: int,
		class_grp: String = "") -> void:
	var weapon := str(piece.slot) == WEAPON_SLOT
	var item_id := str(piece.get("item_id", ""))
	var arch := archetype_of(item_id)
	var arch_cfg: Dictionary = WEAPON_POOL_BY_ARCH.get(arch, WEAPON_POOL_BY_ARCH["melee"])
	var options: Array = arch_cfg.bone_specialties if (weapon and item_id == "staff_bone" and arch_cfg.has("bone_specialties")) \
		else (arch_cfg.specialties if weapon else filter_stats_for_class(SPECIALTIES[piece.slot], class_grp))
	var signature: String = str(options[rng.randi_range(0, options.size() - 1)])
	var base_key: String = SHIELD_BASE if str(piece.slot) == SHIELD_SLOT else str(BASE.get(piece.slot, "max_hp_flat"))
	var keys: Array = [signature] if weapon else [base_key, signature]
	# Legendary boots can roll the signature Fly-on-jump proc; 2H melee rolls 2H Whirlwind procs.
	if not weapon and str(piece.slot) == "feet" and count >= 5 and not keys.has("trigger_fly_on_jump"):
		keys.append("trigger_fly_on_jump")
	if count > keys.size():
		var is_shield := str(piece.slot) == SHIELD_SLOT
		var pool: Array = (arch_cfg.extras if weapon else (SHIELD_EXTRA if is_shield else filter_stats_for_class(EXTRA, class_grp))).duplicate()
		if weapon and item_id in ["sword_great", "branch_heavy", "javelin_iron", "mace_iron", "mace_maul"]:
			pool.append("two_hand_ww_chance")
		for key in keys:
			pool.erase(key)
		while keys.size() < count and not pool.is_empty():
			keys.append(pool.pop_at(rng.randi_range(0, pool.size() - 1)))
	var lv := maxi(1, int(piece.level))
	var tier := tier_for_level(lv)
	# Level and quality smoothly push rolls upward all the way from Level 1 to Level 60 (Tiers 1-10).
	var strength := clampf((rank - 2) * 0.10 + (mini(lv, MAX_GEAR_LEVEL) - 1) * 0.022, 0.0, 1.0)
	var f_scale := flat_scale_for_level(lv)
	var p_scale := pct_scale_for_level(lv)
	var stats := {}
	for key_v in keys:
		var key := str(key_v)
		var row: Dictionary = STATS[key]
		var step := int(row.get("step", 1))
		var roll := lerpf(float(row.low), float(row.high), clampf(strength + rng.randf() * 0.28, 0.0, 1.0))
		if not (key in NO_SCALE_KEYS) and lv > 6:
			if row.has("scale"):
				roll *= 1.0 + (p_scale - 1.0) * 0.55
			elif row.get("flat", false):
				if key in ["split_shots", "pierce", "ricochet"]:
					roll += (1.0 if lv >= 30 else 0.0) + (1.0 if lv >= 48 else 0.0)
				elif key == "luck":
					roll *= 1.0 + (p_scale - 1.0) * 0.70
				else:
					roll *= f_scale
			else:
				roll *= p_scale
		var points := roundi(roll / float(step)) * step
		if row.has("scale"):
			stats[key] = float(points) * float(row.scale)
		elif row.get("flat", false):
			stats[key] = float(points)
		else:
			stats[key] = _clamp_scaled_stat(key, float(points) / 100.0)
	_apply_implicits(piece, stats)
	# Roll `+N to [Random Skill]` bonuses scaled by skill tier & item level (replaces flat +Skill Points).
	var is_skill_slot := not weapon and str(piece.slot) in ["head", "neck", "ring"]
	var skill_chance := 0.0
	if weapon:
		skill_chance = 0.92 if count >= 5 else (0.78 if count == 4 else (0.55 if count == 3 else 0.25))
	elif count >= 3:
		skill_chance = 0.70 if count >= 5 else (0.50 if count == 4 else 0.28)
		if is_skill_slot:
			skill_chance = minf(0.90, skill_chance * 1.35)
	if tier >= 6 and skill_chance > 0.0:
		skill_chance = minf(0.96, skill_chance + 0.10)
	if skill_chance > 0.0 and rng.randf() < skill_chance:
		var s_pool: Array = arch_cfg.skills if weapon else (SHIELD_SKILL_POOL if str(piece.slot) == SHIELD_SLOT else filter_skills_for_class(ARMOR_SKILL_POOL, class_grp))
		if weapon and item_id == "staff_fire":
			s_pool = arch_cfg.fire_skills
		elif weapon and item_id == "staff_bone":
			s_pool = arch_cfg.bone_skills
		var bonus_slots := 1
		if weapon:
			if count >= 5 and rng.randf() < 0.55:
				bonus_slots += 1
				if lv >= 36 and rng.randf() < 0.25:
					bonus_slots += 1
			elif count == 4 and rng.randf() < 0.30:
				bonus_slots += 1
		else:
			var second_chance := (0.45 if count >= 5 else (0.25 if count == 4 else 0.0)) * (1.30 if is_skill_slot else 1.0)
			if second_chance > 0.0 and rng.randf() < minf(0.70, second_chance):
				bonus_slots += 1
		var rolled_skills := roll_random_skill_bonuses(rng, s_pool, lv, weapon, count, bonus_slots)
		if not rolled_skills.is_empty():
			piece["skill_bonus"] = rolled_skills
	piece.erase("skill_points")
	piece["base_name"] = str(piece.get("base_name", piece.name))
	if tier >= 5 and TIER_PREFIXES.has(tier):
		var prefs: Array = TIER_PREFIXES[tier]
		var sufs: Array = TIER_SUFFIXES[tier]
		piece["name"] = "%s %s %s" % [
			str(prefs[rng.randi_range(0, prefs.size() - 1)]),
			str(piece["base_name"]),
			str(sufs[rng.randi_range(0, sufs.size() - 1)]),
		]
	else:
		piece["name"] = "%s %s" % [str(STATS[signature].get("title", "Forged")), str(piece["base_name"])]
	piece["stats"] = stats
	piece["tier"] = tier


static func _apply_implicits(piece: Dictionary, stats: Dictionary) -> void:
	if piece.has("implicit_stats") and piece.implicit_stats is Dictionary:
		for ikey: String in piece.implicit_stats:
			stats[ikey] = float(stats.get(ikey, 0.0)) + float(piece.implicit_stats[ikey])


## Upgrade a weapon's Forge level (`+0` -> `+5`), improving archetype-appropriate base stats.
static func upgrade_level(piece: Dictionary) -> int:
	return clampi(int(piece.get("upgrade_level", 0)), 0, MAX_UPGRADE)


static func upgrade_cost(piece: Dictionary) -> int:
	if piece.is_empty() or str(piece.get("slot", "")) != WEAPON_SLOT:
		return -1
	var lv := upgrade_level(piece)
	if lv >= MAX_UPGRADE:
		return -1
	return int(UPGRADE_COSTS[lv])


static func upgrade_preview(piece: Dictionary) -> Dictionary:
	var arch := archetype_of(str(piece.get("item_id", "")))
	var f_scale := flat_scale_for_level(int(piece.get("level", 1)))
	var p_scale := pct_scale_for_level(int(piece.get("level", 1)))
	if arch == "staff":
		var out := {
			"spell_damage_mult": snappedf(0.10 * p_scale, 0.01),
			"skill_cd_mult": -snappedf(0.03 * minf(1.5, p_scale), 0.01),
			"local_phys_flat": float(roundi(2.0 * f_scale)),
			"local_attack_speed": snappedf(0.03 * minf(1.5, p_scale), 0.01),
		}
		if str(piece.get("item_id", "")) == "staff_fire":
			out["fire_damage_mult"] = snappedf(0.08 * p_scale, 0.01)
		return out
	return {
		"local_phys_flat": float(roundi(3.0 * f_scale)),
		"local_phys_pct": snappedf(0.10 * p_scale, 0.01),
		"local_attack_speed": snappedf(0.03 * minf(1.6, p_scale), 0.01),
	}


static func upgrade_weapon(piece: Dictionary) -> bool:
	if piece.is_empty() or str(piece.get("slot", "")) != WEAPON_SLOT:
		return false
	var lv := upgrade_level(piece)
	if lv >= MAX_UPGRADE:
		return false
	var delta := upgrade_preview(piece)
	var stats: Dictionary = piece.get("stats", {}).duplicate()
	for k: String in delta:
		stats[k] = float(stats.get(k, 0.0)) + float(delta[k])
	piece["stats"] = stats
	piece["upgrade_level"] = lv + 1
	return true


static func reforge_cost(piece: Dictionary, floor_level: int = 1) -> int:
	if piece.is_empty() or str(piece.get("slot", "")) != WEAPON_SLOT:
		return -1
	var lv := maxi(1, maxi(floor_level, int(piece.get("level", 1))))
	var count := int(piece.get("reforge_count", 0))
	var base := float(REFORGE_BASE + REFORGE_PER_LEVEL * (lv - 1))
	var raw := base * pow(REFORGE_GROWTH, float(count)) + float(count * (15 + 5 * lv))
	return maxi(1, int(roundi(raw / 5.0)) * 5)


## Reroll a weapon's random affixes while preserving its Forge `+level`, rarity & implicits.
static func reforge_weapon(piece: Dictionary, rng: RandomNumberGenerator) -> bool:
	if piece.is_empty() or str(piece.get("slot", "")) != WEAPON_SLOT or bool(piece.get("unique", false)):
		return false
	var saved_up := upgrade_level(piece)
	var saved_reforges := int(piece.get("reforge_count", 0))
	var saved_rarity := str(piece.get("rarity", "common"))
	var stat_count := clampi(int((piece.get("stats", {}) as Dictionary).size()), 2, 5)
	piece.erase("skill_bonus")
	piece.erase("skill_points")
	var rank_map := {"common": 2, "uncommon": 3, "rare": 4, "epic": 5, "legendary": 6}
	var rank := int(rank_map.get(saved_rarity, 3))
	roll_into(piece, rng, rank, clampi(stat_count, 2, 5))
	piece["upgrade_level"] = 0
	for _i in saved_up:
		upgrade_weapon(piece)
	piece["reforge_count"] = saved_reforges + 1
	piece["rarity"] = saved_rarity
	return true


static func display_name(piece: Dictionary) -> String:
	var base := str(piece.get("name", "Item"))
	var up := upgrade_level(piece)
	if up > 0:
		base += " +%d" % up
	return base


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


## Compute base & local-modified physical weapon damage for display across UI cards.
static func weapon_phys_damage(item_id: String, piece: Dictionary = {}) -> Dictionary:
	var base := float(AbilityRules.ITEM_DAMAGE.get(item_id, 0.0))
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
	if eff != base:
		return "Physical Damage: %d  (base %d)" % [eff, base]
	return "Physical Damage: %d" % base


## Extract local weapon modifiers from a single weapon piece dictionary.
static func local_stats(piece: Dictionary) -> Dictionary:
	var out := {}
	var stats: Dictionary = piece.get("stats", {})
	for key in stats:
		if is_local(str(key)):
			out[key] = float(stats[key])
	return out


## Sum `+N to [Skill]` bonuses across worn armor, jewelry, and weapon.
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


## Sum `Grants Level N [Skill]` implicits across worn pieces.
static func granted_skills(worn: Dictionary) -> Dictionary:
	var out := {}
	for slot in worn:
		var piece: Dictionary = worn[slot]
		var grants: Variant = piece.get("grants", {})
		if grants is Dictionary:
			for sk: String in grants:
				out[sk] = maxi(int(out.get(sk, 0)), int(grants[sk]))
	return out


## Instant sell value in gold for chest quick-selling (scales with rarity, depth & +level).
static func sell_price(piece: Dictionary) -> int:
	if piece.is_empty():
		return 0
	var count := int((piece.get("stats", {}) as Dictionary).size())
	var lv := maxi(1, int(piece.get("level", 1)))
	var up := upgrade_level(piece)
	var rar_bonus := 0
	match str(piece.get("rarity", "common")):
		"uncommon": rar_bonus = 12
		"rare": rar_bonus = 28
		"epic": rar_bonus = 50
		"legendary": rar_bonus = 82
		RARITY_UNIQUE: rar_bonus = 135
	var bonus := 0
	var sb_raw: Variant = piece.get("skill_bonus", {})
	if sb_raw is Dictionary and not (sb_raw as Dictionary).is_empty():
		var lv_sum := 0
		for sk_v in sb_raw:
			lv_sum += maxi(0, int(sb_raw[sk_v]))
		bonus = 12 + lv_sum * 10
	var weapon_bonus := 14 if str(piece.get("slot", "")) == WEAPON_SLOT else 0
	var tier_bonus := maxi(0, int(piece.get("tier", tier_for_level(lv))) - 1) * 18
	return maxi(14, 14 + count * 8 + lv * 4 + rar_bonus + bonus + weapon_bonus + tier_bonus + up * 22)


## Chest inscriptions, Peddler cards, Forge preview and tooltips quote the same roll.
static func lines(stats: Dictionary, piece: Dictionary = {}) -> PackedStringArray:
	var out := PackedStringArray()
	if piece.has("flavor") and not str(piece.flavor).is_empty():
		out.append("\"%s\"" % str(piece.flavor))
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
	for key in stats:
		if str(key) == "skill_points":
			continue
		var row: Variant = STATS.get(key)
		if row == null:
			out.append("%s: %s" % [str(key).capitalize(), stats[key]])
			continue
		var value := float(stats[key])
		var number := ""
		if row.has("scale"):
			number = "%+.2f" % value
		elif row.get("flat", false):
			number = "%+d" % roundi(value)
		else:
			number = "%+d%%" % roundi(value * 100.0)
		var tag := " (local)" if row.get("local", false) else ""
		if row.has("format"):
			var fmt := str(row.format)
			out.append((fmt % [number]) if "%s" in fmt else fmt.replace("%%", "%"))
		else:
			out.append("%s %s%s" % [number, row.label, tag])
	return out
