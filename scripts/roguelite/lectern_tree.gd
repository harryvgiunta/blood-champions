class_name LecternTree
extends RefCounted
## Unified, deduplicated, RNG-gated radial Skill & Passive Constellation.
##
## All 8 thematic sectors (Pyromancy, Necromancy, Marksman, Dual Wield, Martial,
## Vitality, Peddler, Portals) are fused into ONE connected star-map with
## cross-branch combo bridges and zero duplicate stat-set fillers.
##
## Fog of War & Progression Rules:
## - Clearing floors stands a Skill Chest (+1 SP per chest; Boss floors stand 2
##   chests including an extra Boss Ascension upgrade box for +2 SP total).
## - Players can also buy extra Skill Points from the Peddler (100g, doubling each purchase).
## - Floor 1's first Skill Chest guarantees 3 usable active skills weighted by your
##   starter weapon's direction; later Skill Chests roll 3 RNG cards biased by weapon
##   archetype and Attunement:
##     0) Starter node on a random constellation
##     1) Already known (but not maxed) node to rank up
##     2) A new tree/fork (including cross-branch combo unlocks)
## - Only discovered (owned / weapon-granted / gear-granted) nodes are revealed;
##   1-hop adjacent unowned nodes appear shrouded as "?" and deeper nodes stay hidden.

const Skills = preload("res://scripts/skills/skill_rules.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")

const HOTKEYS: Array[String] = ["rmb", "f", "g", "1", "2", "3", "4"]
const HOTKEY_LABELS := {
	"rmb": "RMB",
	"f": "F",
	"g": "G",
	"1": "1",
	"2": "2",
	"3": "3",
	"4": "4",
}

const PRACTICE_BRANCHES: Array[String] = ["pyromancy", "necromancy", "martial", "dual_wield", "marksman", "assassin", "vitality", "peddler", "portals"]
const BRANCHES: Array[String] = ["pyromancy", "necromancy", "martial", "dual_wield", "marksman", "assassin", "vitality", "peddler", "portals", "attunement"]
const BRANCH_LABELS := {
	"pyromancy": "PYROMANCY",
	"necromancy": "NECROMANCY",
	"martial": "MARTIAL",
	"dual_wield": "DUAL WIELD",
	"marksman": "MARKSMAN",
	"assassin": "ASSASSIN",
	"vitality": "VITALITY",
	"peddler": "PEDDLER",
	"portals": "PORTALS",
	"attunement": "ATTUNEMENT",
}
const BRANCH_COLORS := {
	"pyromancy": Color("ff8844"),
	"necromancy": Color("b98cff"),
	"martial": Color("f0c25c"),
	"dual_wield": Color("ff5c8a"),
	"marksman": Color("67d4ff"),
	"assassin": Color("38e8d4"),
	"vitality": Color("6be396"),
	"peddler": Color("f5b942"),
	"portals": Color("c46bff"),
	"attunement": Color("ff80df"),
}

const REFUND_RATIO := 0.70

## Tier-based growth keeps horizontal exploration rewarding while high ranks stay aspirational.
const TIER_GROWTH := {
	0: 1.32,
	1: 1.35,
	2: 1.38,
	3: 1.40,
	4: 1.42,
}

## Minimum points invested in a node's branch (or combined branches for Combo nodes)
## before higher tiers unlock. Prevents rushing straight to Keystones on early floors!
const TIER_BRANCH_MIN := {
	0: 0,
	1: 0,
	2: 3,
	3: 6,
	4: 9,
}

## Weapons that implicitly grant active skills & class bonuses while equipped.
const WEAPON_IMPLICITS := {
	"staff_fire": {
		"stats": {"fire_damage_mult": 0.05},
		"grants": {"fireball": 1},
		"default_rmb": "fireball",
	},
	"staff_bone": {
		"stats": {"spell_damage_mult": 0.05},
		"grants": {"bone_spear": 1, "raise_dead": 1},
		"default_rmb": "bone_spear",
		"default_f": "raise_dead",
	},
	# Axes: 6% chance on melee hit to throw the axe at a random nearby opponent + Grants Lv1 Throw.
	"hatchet_makeshift": {
		"stats": {"axe_throw_chance": 0.06},
		"grants": {"throw": 1},
		"default_f": "throw",
	},
	"axe_makeshift": {
		"stats": {"axe_throw_chance": 0.06},
		"grants": {"throw": 1},
		"default_f": "throw",
	},
	"throwing_axe": {
		"stats": {"axe_throw_chance": 0.06},
		"grants": {"throw": 1},
		"default_f": "throw",
	},
	# Swords: modest keen edge crit implicits (ItemBases owns tiered implicits).
	"sword_makeshift": {
		"stats": {"crit_chance": 0.02},
	},
	"sword_short": {
		"stats": {"crit_chance": 0.03},
	},
	"sword_arming": {
		"stats": {"crit_chance": 0.04},
	},
	# Greatsword: extended reach & modest cleave knockback.
	"sword_great": {
		"stats": {"melee_reach": 0.16, "knockback_mult": 0.08},
	},
	# Daggers: fast stabs (ItemPassives) + local crit & slight agility.
	"dagger_ironwood": {
		"stats": {"local_crit_chance": 0.05, "move_mult": 0.02},
	},
	"dagger_iron": {
		"stats": {"local_crit_chance": 0.05, "move_mult": 0.02},
	},
	"dagger_throwing": {
		"stats": {"local_crit_chance": 0.05, "move_mult": 0.02},
	},
	# Blunt: staggering force & knockback.
	"club_makeshift": {
		"stats": {"knockback_mult": 0.12},
	},
	"branch_heavy": {
		"stats": {"knockback_mult": 0.12},
	},
	"mace_iron": {
		"stats": {"knockback_mult": 0.14, "melee_reach": 0.10},
	},
	"mace_maul": {
		"stats": {"knockback_mult": 0.18, "melee_reach": 0.14},
	},
	# Javelin: long polearm reach + Grants Lv1 Throw.
	"javelin_iron": {
		"stats": {"melee_reach": 0.24},
		"grants": {"throw": 1},
		"default_f": "throw",
	},
	# Shields: distinct passive block & guard mitigation.
	"shield_wood": {
		"stats": {"passive_block_chance": 0.06},
	},
	"shield_buckler": {
		"stats": {"passive_block_chance": 0.08, "crit_chance": 0.02},
	},
	"shield_kite": {
		"stats": {"passive_block_chance": 0.12, "damage_taken_flat": -1.0},
	},
	"shield_tower": {
		"stats": {"passive_block_chance": 0.16, "damage_taken_flat": -2.0, "max_hp_flat": 18.0},
	},
}

## Node table: id -> dictionary.
## shape: "minor" | "notable" | "skill" | "keystone"
## pos: local branch canvas coordinates (center X = 0, Y rises upward from Tier 0 = 0 to Tier 4 = -720).
const NODES := {
	# =========================================================================
	# PYROMANCY — 32 nodes
	# =========================================================================
	"pyro_spark": {
		"branch": "pyromancy", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(18, -330),
		"name": "Kindling", "max_rank": 6, "base_cost": 35, "prereqs": {},
		"per_rank": {"crit_chance": 0.015, "fire_damage_mult": 0.025},
		"text": "+1.5% crit chance & +2.5% fire damage per rank.",
	},
	"fire_power": {
		"branch": "pyromancy", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-84, -282),
		"name": "Pyromancy Mastery", "max_rank": 10, "base_cost": 32, "prereqs": {},
		"per_rank": {"fire_damage_mult": 0.04},
		"text": "+4% fire damage per rank.",
	},
	"pyro_tinder": {
		"branch": "pyromancy", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(115, -285),
		"name": "Dry Tinder", "max_rank": 6, "base_cost": 30, "prereqs": {},
		"per_rank": {"fire_damage_mult": 0.025, "dot_damage_mult": 0.03},
		"text": "+2.5% fire damage & +3% burn/DoT damage per rank.",
	},
	"pyro_embers": {
		"branch": "pyromancy", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-175, -365),
		"name": "Warm Coals", "max_rank": 6, "base_cost": 30, "prereqs": {},
		"per_rank": {"max_hp_flat": 5.0, "fire_damage_mult": 0.025},
		"text": "+5 max life & +2.5% fire damage per rank.",
	},
	"pyro_burn": {
		"branch": "pyromancy", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(2, -514),
		"name": "Charred Marrow", "max_rank": 6, "base_cost": 50, "prereqs": {"pyro_spark": 1},
		"per_rank": {"dot_damage_mult": 0.05},
		"text": "+5% burn & DoT damage per rank.",
	},
	"pyro_smoke": {
		"branch": "pyromancy", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(-240, -490),
		"name": "Cinder Veil", "max_rank": 5, "base_cost": 48, "prereqs": {"pyro_embers": 1},
		"per_rank": {"dodge_chance": 0.02, "fire_damage_mult": 0.03},
		"text": "+2% dodge chance & +3% fire damage per rank.",
	},
	"pyro_flare": {
		"branch": "pyromancy", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(232, -460),
		"name": "Quick Spark", "max_rank": 5, "base_cost": 48, "prereqs": {"pyro_tinder": 1},
		"per_rank": {"projectile_speed_mult": 0.04, "skill_cd_mult": -0.02},
		"text": "+4% projectile speed & -2% skill cooldown per rank.",
	},
	"pyro_ash_step": {
		"branch": "pyromancy", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(-265, -625),
		"name": "Ash Stride", "max_rank": 5, "base_cost": 50, "prereqs": {"fire_power": 1},
		"per_rank": {"move_mult": 0.025, "fire_damage_mult": 0.03},
		"text": "+2.5% move speed & +3% fire damage per rank.",
	},
	"ember_edge": {
		"branch": "pyromancy", "tier": 1, "kind": "skill", "shape": "skill", "skill": "ember_edge", "pos": Vector2(-138, -535),
		"name": "Ember Edge", "max_rank": 10, "base_cost": 65, "prereqs": {},
		"text": "Ignite your weapon attacks for 7s with splash fire damage.",
	},
	"fireball": {
		"branch": "pyromancy", "tier": 1, "kind": "skill", "shape": "skill", "skill": "fireball", "pos": Vector2(-57, -613),
		"name": "Fireball", "max_rank": 10, "base_cost": 55, "prereqs": {},
		"text": "Exploding fireball at aim point. Default RMB on Ember Staff.",
	},
	"pyro_sear": {
		"branch": "pyromancy", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(138, -511),
		"name": "Scorching Brand", "max_rank": 4, "base_cost": 78, "prereqs": {"fire_power": 2},
		"per_rank": {"fire_damage_mult": 0.05, "crit_mult_flat": 0.06},
		"text": "+5% fire damage & +6% crit damage per rank.",
	},
	"pyro_reach": {
		"branch": "pyromancy", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(76, -605),
		"name": "Wide Hearth", "max_rank": 5, "base_cost": 55, "prereqs": {"fire_power": 1},
		"per_rank": {"ability_radius": 0.05, "projectile_speed_mult": 0.04},
		"text": "+5% spell & blast area radius & +4% projectile speed per rank.",
	},
	"pyro_cinder_ward": {
		"branch": "pyromancy", "tier": 2, "kind": "passive", "shape": "minor", "pos": Vector2(184, -714),
		"name": "Ashborne Skin", "max_rank": 5, "base_cost": 85, "prereqs": {"pyro_reach": 1},
		"per_rank": {"damage_taken_mult": -0.02, "fire_damage_mult": 0.03},
		"text": "-2% damage taken & +3% fire damage per rank.",
	},
	"pyro_crucible": {
		"branch": "pyromancy", "tier": 2, "kind": "passive", "shape": "minor", "pos": Vector2(288, -685),
		"name": "Crucible Heat", "max_rank": 5, "base_cost": 88, "prereqs": {"pyro_sear": 1},
		"per_rank": {"crit_mult_flat": 0.05, "fire_damage_mult": 0.04},
		"text": "+5% crit damage & +4% fire damage per rank.",
	},
	"pyro_wildfire": {
		"branch": "pyromancy", "tier": 2, "kind": "passive", "shape": "minor", "pos": Vector2(-315, -755),
		"name": "Wildfire Reach", "max_rank": 5, "base_cost": 88, "prereqs": {"pyro_burn": 1},
		"per_rank": {"ability_radius": 0.05, "dot_damage_mult": 0.05},
		"text": "+5% AoE radius & +5% burn/DoT damage per rank.",
	},
	"fire_ray": {
		"branch": "pyromancy", "tier": 2, "kind": "skill", "shape": "skill", "skill": "fire_ray", "pos": Vector2(-62, -735),
		"name": "Fire Ray", "max_rank": 10, "base_cost": 110, "prereqs": {"fireball": 1},
		"text": "Channel a focused fire beam piercing up to 3 foes (+1 pierce every 3 levels).",
	},
	"fire_nova": {
		"branch": "pyromancy", "tier": 2, "kind": "skill", "shape": "skill", "skill": "fire_nova", "pos": Vector2(-184, -714),
		"name": "Flame Nova", "max_rank": 10, "base_cost": 110, "prereqs": {"fireball": 1},
		"text": "Expanding ring of flame burns and knocks nearby foes back.",
	},
	"flame_wall": {
		"branch": "pyromancy", "tier": 2, "kind": "skill", "shape": "skill", "skill": "flame_wall", "pos": Vector2(62, -735),
		"name": "Flame Wall", "max_rank": 10, "base_cost": 105, "prereqs": {"pyro_burn": 2},
		"text": "Raise a burning barrier that scorches enemies crossing it.",
	},
	"pyro_ignite_blade": {
		"branch": "pyromancy", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(-225, -818),
		"name": "Ignited Steel", "max_rank": 4, "base_cost": 95, "prereqs": {"ember_edge": 1, "melee_power": 1},
		"per_rank": {"fire_damage_mult": 0.04, "melee_damage_mult": 0.04, "trigger_ember_edge_on_crit": 0.04},
		"text": "+4% fire & melee dmg & +4% chance on crit to ignite Ember Edge per rank.",
	},
	"pyro_nova_proc": {
		"branch": "pyromancy", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(0, -848),
		"name": "Living Furnace", "max_rank": 4, "base_cost": 120, "prereqs": {"pyro_ignite_blade": 2},
		"per_rank": {"trigger_fire_nova_on_hit": 0.03, "fire_damage_mult": 0.03},
		"text": "+3% chance on hit to erupt Flame Nova (scales with skill) & +3% fire dmg per rank.",
	},
	"pyro_overheat": {
		"branch": "pyromancy", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(225, -818),
		"name": "Overheat", "max_rank": 10, "base_cost": 90, "prereqs": {"ember_edge": 1},
		"per_rank": {"overheat_level": 1.0},
		"text": "+3% attack speed per attack while Ember Edge is active (20s/stack). Starts at 5 max stacks (+2 max stacks/rank, 10 ranks). At max stacks, explode: take 10% max life & deal (weapon + Ember fire dmg) x rank in a huge fiery AoE.",
	},
	"fire_tornado": {
		"branch": "pyromancy", "tier": 3, "kind": "skill", "shape": "skill", "skill": "fire_tornado", "pos": Vector2(-274, -993),
		"name": "Fire Tornado", "max_rank": 10, "base_cost": 195, "prereqs": {"flame_wall": 1},
		"text": "Send a roaring vortex forward that pulls smaller foes in.",
	},
	"meteor": {
		"branch": "pyromancy", "tier": 3, "kind": "skill", "shape": "skill", "skill": "meteor", "pos": Vector2(-142, -1048),
		"name": "Meteor", "max_rank": 10, "base_cost": 220, "prereqs": {"fire_nova": 1, "fire_ray": 1},
		"text": "Call down a catastrophic meteor. Requires Flame Nova & Fire Ray.",
	},
	"pyro_magma": {
		"branch": "pyromancy", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(0, -1030),
		"name": "Molten Heart", "max_rank": 4, "base_cost": 150, "prereqs": {"pyro_sear": 1, "pyro_burn": 2},
		"per_rank": {"dot_damage_mult": 0.08, "skill_cd_mult": -0.025},
		"text": "+8% burn/DoT damage & -2.5% skill & spell cooldown per rank.",
	},
	"pyro_solar": {
		"branch": "pyromancy", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(253, -1003),
		"name": "Solar Core", "max_rank": 4, "base_cost": 165, "prereqs": {"fire_ray": 1, "pyro_cinder_ward": 1},
		"per_rank": {"fire_damage_mult": 0.07, "ability_radius": 0.05},
		"text": "+7% fire damage & +5% spell radius per rank.",
	},
	"pyro_sunforge": {
		"branch": "pyromancy", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(355, -960),
		"name": "Sunforge Temper", "max_rank": 4, "base_cost": 155, "prereqs": {"pyro_crucible": 1},
		"per_rank": {"fire_damage_mult": 0.05, "crit_chance": 0.02, "max_hp_flat": 6.0},
		"text": "+5% fire damage, +2% crit chance & +6 max life per rank.",
	},
	"pyro_meteor_proc": {
		"branch": "pyromancy", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(142, -1048),
		"name": "Starfall Brand", "max_rank": 3, "base_cost": 185, "prereqs": {"pyro_solar": 1},
		"per_rank": {"trigger_meteor_on_crit": 0.04, "crit_mult_flat": 0.05},
		"text": "+4% chance on crit to call Meteor (scales with skill) & +5% crit dmg per rank.",
	},
	"ks_cinder_pact": {
		"branch": "pyromancy", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(-338, -1224),
		"name": "Cinder Pact", "max_rank": 1, "base_cost": 380, "prereqs": {"pyro_magma": 2},
		"per_rank": {"fire_damage_mult": 0.18, "dot_damage_mult": 0.22, "stamina_regen": -0.15},
		"text": "KEYSTONE: +18% fire & +22% burn/DoT damage, -15% stamina recovery.",
	},
	"ks_glass_pyre": {
		"branch": "pyromancy", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(-174, -1286),
		"name": "Glass Pyre", "max_rank": 1, "base_cost": 340, "prereqs": {"fire_tornado": 2},
		"per_rank": {"fire_damage_mult": 0.26, "max_hp_mult": -0.20},
		"text": "KEYSTONE: +26% fire damage, -20% maximum life.",
	},
	"phoenix": {
		"branch": "pyromancy", "tier": 4, "kind": "skill", "shape": "skill", "skill": "phoenix", "pos": Vector2(174, -1286),
		"name": "Phoenix", "max_rank": 10, "base_cost": 280, "prereqs": {"fire_nova": 2, "fire_tornado": 1},
		"text": "Soar upward in fire and rain embers over enemies below.",
	},
	"pyromancer": {
		"branch": "pyromancy", "tier": 4, "kind": "skill", "shape": "skill", "skill": "pyromancer", "pos": Vector2(338, -1224),
		"name": "Pyromancer", "max_rank": 10, "base_cost": 310, "prereqs": {"meteor": 2},
		"text": "Root yourself and lob five massive burning mortars.",
	},
	"ks_twinflame": {
		"branch": "pyromancy", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(0, -1270),
		"name": "Twinflame", "max_rank": 1, "base_cost": 360, "prereqs": {"pyro_solar": 2},
		"per_rank": {"skill_cd_mult": -0.16, "damage_taken_mult": 0.14},
		"text": "KEYSTONE: -16% skill & spell cooldowns, +14% damage taken.",
	},
	# =========================================================================
	# NECROMANCY — 34 nodes
	# =========================================================================
	"necro_marrow": {
		"branch": "necromancy", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(169, -170),
		"name": "Cold Marrow", "max_rank": 6, "base_cost": 35, "prereqs": {},
		"per_rank": {"crit_mult_flat": 0.05, "spell_damage_mult": 0.025},
		"text": "+5% crit damage & +2.5% spell damage per rank.",
	},
	"necro_leech": {
		"branch": "necromancy", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(228, -299),
		"name": "Grave Sip", "max_rank": 6, "base_cost": 35, "prereqs": {},
		"per_rank": {"flat_heal_on_kill": 1.0},
		"text": "+1 life on kill per rank.",
	},
	"bone_power": {
		"branch": "necromancy", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(109, -265),
		"name": "Ossuary Mastery", "max_rank": 10, "base_cost": 32, "prereqs": {},
		"per_rank": {"ossuary_chain_cap": 1.0},
		"text": "Automatically chain-hook tether slain ragdoll corpses to you each level (+1 corpse slot per rank, up to 10). Grants +5% spell & necromancy damage per attached corpse — resets each floor so you must drag corpses behind you for the bonus.",
	},
	"necro_marrow_vessel": {
		"branch": "necromancy", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(305, -217),
		"name": "Undying Vessels", "max_rank": 8, "base_cost": 34, "prereqs": {},
		"per_rank": {"minion_life_mult": 0.10, "minion_duration_mult": 0.05},
		"text": "+10% minion maximum life & +5% minion duration per rank.",
	},
	"necro_dust": {
		"branch": "necromancy", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(275, -110),
		"name": "Grave Dust", "max_rank": 6, "base_cost": 30, "prereqs": {},
		"per_rank": {"spell_damage_mult": 0.025, "dot_damage_mult": 0.03},
		"text": "+2.5% spell damage & +3% DoT damage per rank.",
	},
	"necro_sinew": {
		"branch": "necromancy", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(150, -375),
		"name": "Bound Sinew", "max_rank": 6, "base_cost": 30, "prereqs": {},
		"per_rank": {"minion_life_mult": 0.08, "minion_duration_mult": 0.04},
		"text": "+8% minion life & +4% minion duration per rank.",
	},
	"bone_shrapnel": {
		"branch": "necromancy", "tier": 1, "kind": "skill", "shape": "skill", "skill": "bone_shrapnel", "pos": Vector2(248, -488),
		"name": "Bone Shrapnel", "max_rank": 10, "base_cost": 55, "prereqs": {},
		"text": "Blast a tight cone of jagged bone shards.",
	},
	"bone_spear": {
		"branch": "necromancy", "tier": 1, "kind": "skill", "shape": "skill", "skill": "bone_spear", "pos": Vector2(350, -417),
		"name": "Bone Spear", "max_rank": 10, "base_cost": 55, "prereqs": {},
		"text": "Piercing bone shard (+9% dmg, +1 pierce & -0.14s CD/level). Default RMB on Bone Staff.",
	},
	"necro_wither": {
		"branch": "necromancy", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(437, -328),
		"name": "Withering Hex", "max_rank": 5, "base_cost": 78, "prereqs": {"bone_power": 1},
		"per_rank": {"spell_damage_mult": 0.04, "dot_damage_mult": 0.05},
		"text": "+4% spell & +5% DoT damage per rank.",
	},
	"necro_chill": {
		"branch": "necromancy", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(530, -355),
		"name": "Crypt Chill", "max_rank": 5, "base_cost": 50, "prereqs": {"necro_dust": 1},
		"per_rank": {"crit_mult_flat": 0.04, "projectile_speed_mult": 0.04},
		"text": "+4% crit damage & +4% projectile speed per rank.",
	},
	"necro_reap": {
		"branch": "necromancy", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(215, -590),
		"name": "Bone Scythe", "max_rank": 5, "base_cost": 50, "prereqs": {"necro_leech": 1},
		"per_rank": {"flat_heal_on_kill": 1.0, "spell_damage_mult": 0.03},
		"text": "+1 life on kill & +3% spell damage per rank.",
	},
	"necro_husk": {
		"branch": "necromancy", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(390, -230),
		"name": "Hollow Husk", "max_rank": 5, "base_cost": 50, "prereqs": {"necro_sinew": 1},
		"per_rank": {"max_hp_flat": 6.0, "minion_life_mult": 0.06},
		"text": "+6 max life & +6% minion life per rank.",
	},
	"bone_prison": {
		"branch": "necromancy", "tier": 2, "kind": "skill", "shape": "skill", "skill": "bone_prison", "pos": Vector2(319, -665),
		"name": "Bone Prison", "max_rank": 10, "base_cost": 105, "prereqs": {"bone_shrapnel": 1},
		"text": "Trap enemies inside a ring of sharpened ribs.",
	},
	"necro_grave_tactician": {
		"branch": "necromancy", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(520, -524),
		"name": "Grave Tactician", "max_rank": 4, "base_cost": 115, "prereqs": {"necro_wither": 1},
		"per_rank": {"skill_cd_mult": -0.03, "spell_damage_mult": 0.04},
		"text": "-3% skill cooldown & +4% spell damage per rank.",
	},
	"necro_dirge": {
		"branch": "necromancy", "tier": 2, "kind": "passive", "shape": "minor", "pos": Vector2(615, -565),
		"name": "Funeral Dirge", "max_rank": 5, "base_cost": 90, "prereqs": {"necro_chill": 1},
		"per_rank": {"skill_cd_mult": -0.025, "dot_damage_mult": 0.04},
		"text": "-2.5% skill cooldown & +4% DoT damage per rank.",
	},
	"necro_legion_stride": {
		"branch": "necromancy", "tier": 2, "kind": "passive", "shape": "minor", "pos": Vector2(465, -735),
		"name": "Ossuary March", "max_rank": 5, "base_cost": 90, "prereqs": {"necro_husk": 1},
		"per_rank": {"move_mult": 0.025, "minion_damage_mult": 0.06},
		"text": "+2.5% move speed & +6% minion damage per rank.",
	},
	"necro_corpse_proc": {
		"branch": "necromancy", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(425, -603),
		"name": "Plague Detonation", "max_rank": 4, "base_cost": 120, "prereqs": {"necro_marrow": 2},
		"per_rank": {"trigger_corpse_explosion_on_kill": 0.05, "trigger_bone_spear_on_hit": 0.03},
		"text": "+5% chance on kill to trigger Corpse Explosion & +3% on hit to fire Bone Spear (scales with skills).",
	},
	"raise_dead": {
		"branch": "necromancy", "tier": 2, "kind": "skill", "shape": "skill", "skill": "raise_dead", "pos": Vector2(353, -772),
		"name": "Raise Dead", "max_rank": 10, "base_cost": 125, "prereqs": {"bone_power": 2},
		"text": "Raise 2 (+1/level) fallen enemies as armed skeletal allies for 24 s (+2 s/level).",
	},
	"necro_spire": {
		"branch": "necromancy", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(600, -429),
		"name": "Rattle of Spines", "max_rank": 4, "base_cost": 105, "prereqs": {"bone_spear": 1},
		"per_rank": {"spell_damage_mult": 0.05, "crit_chance": 0.02},
		"text": "+5% spell damage & +2% crit chance per rank.",
	},
	"soul_harvest": {
		"branch": "necromancy", "tier": 2, "kind": "skill", "shape": "skill", "skill": "soul_harvest", "pos": Vector2(698, -481),
		"name": "Soul Harvest", "max_rank": 10, "base_cost": 115, "prereqs": {"bone_power": 1},
		"text": "Shoot N = level siphon links over 4 s, draining foes and flowing life & stamina back to you.",
	},
	"screaming_meatball": {
		"branch": "necromancy", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(545, -650),
		"name": "The Screaming Meatball", "max_rank": 1, "base_cost": 280, "prereqs": {"bone_shrapnel": 2, "mace_velocity": 2},
		"per_rank": {"screaming_meatball": 1.0},
		"text": "KEYSTONE (2H Mace + Gravity/Necro): Swings magnetically pull foes instead of knocking them back. Slain enemies weld onto your mace for 20s (+5% size & +20% blunt dmg each), intercepting projectiles. Scroll mid-swing to yeet the meatball forward like a bowling ball!",
	},
	"corpse_explosion": {
		"branch": "necromancy", "tier": 3, "kind": "skill", "shape": "skill", "skill": "corpse_explosion", "pos": Vector2(430, -872),
		"name": "Corpse Explosion", "max_rank": 10, "base_cost": 215, "prereqs": {"soul_harvest": 1, "raise_dead": 1},
		"text": "Detonate fallen corpses for 25% of their former max HP.",
	},
	"combo_pyro_plague": {
		"branch": "necromancy", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(355, -955),
		"name": "Cremation Pact", "max_rank": 3, "base_cost": 160, "prereqs": {"corpse_explosion": 1, "pyro_burn": 2},
		"per_rank": {"dot_damage_mult": 0.08, "trigger_corpse_explosion_on_kill": 0.06, "ability_radius": 0.05},
		"combo": true, "branches": ["pyromancy", "necromancy"],
		"text": "COMBO (Pyromancy + Necromancy): +8% DoT damage, +6% Corpse Explosion on kill & +5% blast radius per rank.",
	},
	"necro_grave_proc": {
		"branch": "necromancy", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(461, -992),
		"name": "Grave Tide", "max_rank": 4, "base_cost": 145, "prereqs": {"necro_leech": 2},
		"per_rank": {"trigger_raise_dead_on_kill": 0.04, "minion_damage_mult": 0.06},
		"text": "+4% chance on kill to Raise Dead (scales with skill) & +6% minion damage per rank.",
	},
	"immolated_creations": {
		"branch": "necromancy", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(628, -748),
		"name": "Immolated Creations", "max_rank": 1, "base_cost": 280, "prereqs": {"necro_marrow_vessel": 2, "pyro_burn": 2},
		"per_rank": {"minion_immolation": 0.12},
		"text": "KEYSTONE: Your minions (Demon, The Bois, Skeletons, etc.) blaze with fire, burning nearby enemies for 12% of their max life per second. Scales with Fire Damage, Damage over Time, and AoE Radius.",
	},
	"necro_rupture": {
		"branch": "necromancy", "tier": 3, "kind": "passive", "shape": "minor", "pos": Vector2(897, -622),
		"name": "Marrow Burst", "max_rank": 5, "base_cost": 140, "prereqs": {"bone_prison": 1, "necro_wither": 1},
		"per_rank": {"ability_radius": 0.05, "dot_damage_mult": 0.05},
		"text": "+5% spell area & +5% DoT damage per rank.",
	},
	"necro_catacomb": {
		"branch": "necromancy", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(835, -735),
		"name": "Catacomb Ward", "max_rank": 4, "base_cost": 155, "prereqs": {"necro_dirge": 1},
		"per_rank": {"damage_taken_mult": -0.02, "spell_damage_mult": 0.05, "minion_life_mult": 0.08},
		"text": "-2% damage taken, +5% spell damage & +8% minion life per rank.",
	},
	"necro_lord_banner": {
		"branch": "necromancy", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(700, -834),
		"name": "Pale Legion", "max_rank": 4, "base_cost": 175, "prereqs": {"raise_dead": 1, "necro_grave_tactician": 1},
		"per_rank": {"damage_mult": 0.04, "max_hp_flat": 10.0, "minion_damage_mult": 0.09, "minion_duration_mult": 0.07, "minion_life_mult": 0.10},
		"text": "+9% minion damage, +10% minion life, +7% minion duration, +4% all damage & +10 max life per rank.",
	},
	"necro_blood_veil": {
		"branch": "necromancy", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(790, -572),
		"name": "Shroud of Ash", "max_rank": 4, "base_cost": 160, "prereqs": {"necro_leech": 2},
		"per_rank": {"dodge_chance": 0.02, "damage_wounded": 0.06},
		"text": "+2% dodge chance & +6% damage below half life per rank.",
	},
	"ks_bone_sovereign": {
		"branch": "necromancy", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(528, -1155),
		"name": "Bone Sovereign", "max_rank": 1, "base_cost": 370, "prereqs": {"necro_lord_banner": 2},
		"per_rank": {"spell_damage_mult": 0.18, "minion_damage_mult": 0.20, "minion_life_mult": 0.22, "minion_duration_mult": 0.18, "damage_taken_mult": -0.06, "move_mult": -0.12},
		"text": "KEYSTONE: +20% minion damage, +22% minion life, +18% minion duration, +18% spell damage, -6% damage taken, -12% move speed.",
	},
	"necro_soul_crown": {
		"branch": "necromancy", "tier": 4, "kind": "passive", "shape": "notable", "pos": Vector2(960, -873),
		"name": "Deathspeaker", "max_rank": 2, "base_cost": 265, "prereqs": {"corpse_explosion": 2},
		"per_rank": {"spell_damage_mult": 0.08, "all_skills": 1.0},
		"text": "+8% spell damage & +1 to all skills per rank.",
	},
	"ks_lich_bargain": {
		"branch": "necromancy", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(693, -1097),
		"name": "Lich's Bargain", "max_rank": 1, "base_cost": 360, "prereqs": {"necro_spire": 2},
		"per_rank": {"spell_damage_mult": 0.28, "all_skills": 1.0, "max_hp_mult": -0.25},
		"text": "KEYSTONE: +28% spell damage, +1 to all skills, -25% max life.",
	},
	"ks_reapers_toll": {
		"branch": "necromancy", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(816, -973),
		"name": "Reaper's Toll", "max_rank": 1, "base_cost": 340, "prereqs": {"necro_blood_veil": 2},
		"per_rank": {"flat_heal_on_kill": 3.0, "damage_wounded": 0.16, "max_hp_mult": -0.15},
		"text": "KEYSTONE: +3 life on kill, +16% damage below half life, -15% max life.",
	},
	"summon_demon": {
		"branch": "necromancy", "tier": 4, "kind": "skill", "shape": "keystone", "skill": "summon_demon", "pos": Vector2(1046, -721),
		"name": "Summon Demon", "max_rank": 10, "base_cost": 320, "prereqs": {"corpse_explosion": 2},
		"text": "KEYSTONE SKILL: Summon a horned crimson Dreadlord wielding a blazing fire greatsword for 30 s (+4 s, +16% cleave dmg & +12% HP/level).",
	},
	# =========================================================================
	# MARKSMAN & ASSASSIN — 40 nodes
	# =========================================================================
	"ranged_power": {
		"branch": "marksman", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(285, 45),
		"name": "Deadeye", "max_rank": 10, "base_cost": 32, "prereqs": {},
		"per_rank": {"arrow_damage_mult": 0.04},
		"text": "+4% bow & projectile damage per rank.",
	},
	"extra_jump": {
		"branch": "marksman", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(265, -113),
		"name": "Extra Jump", "max_rank": 5, "base_cost": 40, "prereqs": {},
		"per_rank": {"air_jumps": 1.0},
		"text": "+1 mid-air jump per rank. 5 ranks unlocks Fly!",
	},
	"mark_quickdraw": {
		"branch": "marksman", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(353, -44),
		"name": "Quickdraw", "max_rank": 6, "base_cost": 35, "prereqs": {},
		"per_rank": {"bow_draw_mult": 0.04, "attack_mult": 0.015},
		"text": "+4% bow draw speed & +1.5% attack speed per rank.",
	},
	"mark_fletch": {
		"branch": "marksman", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(390, 65),
		"name": "Fletched Shafts", "max_rank": 6, "base_cost": 30, "prereqs": {},
		"per_rank": {"projectile_speed_mult": 0.05, "arrow_damage_mult": 0.025},
		"text": "+5% projectile speed & +2.5% arrow damage per rank.",
	},
	"mark_keen": {
		"branch": "marksman", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(455, -110),
		"name": "Hunter's Sight", "max_rank": 6, "base_cost": 30, "prereqs": {},
		"per_rank": {"crit_chance": 0.015, "damage_far_mult": 0.04},
		"text": "+1.5% crit chance & +4% far-range damage per rank.",
	},
	"assassin_poise": {
		"branch": "assassin", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(400, -150),
		"name": "Silent Fang", "max_rank": 6, "base_cost": 35, "prereqs": {},
		"per_rank": {"damage_close_mult": 0.04, "crit_chance": 0.015},
		"text": "+4% close-range damage & +1.5% crit chance per rank.",
	},
	"asn_step": {
		"branch": "assassin", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(450, -35),
		"name": "Soft Soles", "max_rank": 6, "base_cost": 30, "prereqs": {},
		"per_rank": {"move_mult": 0.025, "dodge_chance": 0.015},
		"text": "+2.5% move speed & +1.5% dodge chance per rank.",
	},
	"asn_nick": {
		"branch": "assassin", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(525, -115),
		"name": "Poisoned Nick", "max_rank": 6, "base_cost": 30, "prereqs": {},
		"per_rank": {"dot_damage_mult": 0.04, "crit_chance": 0.015},
		"text": "+4% bleed/DoT damage & +1.5% crit chance per rank.",
	},
	"fan_of_knives": {
		"branch": "assassin", "tier": 1, "kind": "skill", "shape": "skill", "skill": "fan_of_knives", "pos": Vector2(490, -229),
		"name": "Fan of Knives", "max_rank": 10, "base_cost": 60, "prereqs": {},
		"text": "Launch a circle of high-crit thrown knives.",
	},
	"asn_feint": {
		"branch": "assassin", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(610, -260),
		"name": "Feint Footwork", "max_rank": 5, "base_cost": 50, "prereqs": {"asn_step": 1},
		"per_rank": {"dodge_chance": 0.025, "damage_close_mult": 0.04},
		"text": "+2.5% dodge chance & +4% close-range damage per rank.",
	},
	"asn_wrist": {
		"branch": "assassin", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(620, -145),
		"name": "Flick of the Wrist", "max_rank": 5, "base_cost": 50, "prereqs": {"asn_nick": 1},
		"per_rank": {"attack_mult": 0.025, "crit_mult_flat": 0.04},
		"text": "+2.5% attack speed & +4% crit damage per rank.",
	},
	"mark_pierce": {
		"branch": "marksman", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(570, -151),
		"name": "Piercing Velocity", "max_rank": 3, "base_cost": 80, "prereqs": {"mark_quickdraw": 1},
		"per_rank": {"pierce": 1.0, "projectile_speed_mult": 0.05},
		"text": "+1 projectile pierce & +5% projectile speed per rank.",
	},
	"mark_steady": {
		"branch": "marksman", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(532, -46),
		"name": "Steady Aim", "max_rank": 5, "base_cost": 55, "prereqs": {"mark_quickdraw": 1},
		"per_rank": {"damage_planted_mult": 0.05, "crit_chance": 0.015},
		"text": "+5% damage standing still & +1.5% crit chance per rank.",
	},
	"mark_brace": {
		"branch": "marksman", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(565, -260),
		"name": "Bowstring Wax", "max_rank": 5, "base_cost": 50, "prereqs": {"mark_keen": 1},
		"per_rank": {"bow_draw_mult": 0.04, "stamina_regen": 0.03},
		"text": "+4% bow draw speed & +3% stamina recovery per rank.",
	},
	"mark_footwork": {
		"branch": "marksman", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(490, 130),
		"name": "Scout Footwork", "max_rank": 5, "base_cost": 50, "prereqs": {"mark_fletch": 1},
		"per_rank": {"move_mult": 0.025, "damage_moving": 0.04},
		"text": "+2.5% move speed & +4% damage while moving per rank.",
	},
	"mark_barbed": {
		"branch": "marksman", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(655, 135),
		"name": "Barbed Broadheads", "max_rank": 5, "base_cost": 52, "prereqs": {"ranged_power": 1},
		"per_rank": {"dot_damage_mult": 0.05, "arrow_damage_mult": 0.03},
		"text": "+5% bleed/DoT damage & +3% arrow damage per rank.",
	},
	"move_haste": {
		"branch": "marksman", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(580, 55),
		"name": "Windstep", "max_rank": 8, "base_cost": 45, "prereqs": {"extra_jump": 1},
		"per_rank": {"move_mult": 0.03},
		"text": "+3% movement speed per rank.",
	},
	"ambush": {
		"branch": "assassin", "tier": 2, "kind": "skill", "shape": "skill", "skill": "ambush", "pos": Vector2(712, -189),
		"name": "Ambush", "max_rank": 10, "base_cost": 110, "prereqs": {"fan_of_knives": 1},
		"text": "Turn invisible and strike from behind for 200% damage.",
	},
	"asn_cloak": {
		"branch": "assassin", "tier": 2, "kind": "passive", "shape": "minor", "pos": Vector2(880, -310),
		"name": "Dusk Cloak", "max_rank": 5, "base_cost": 88, "prereqs": {"asn_feint": 1},
		"per_rank": {"dodge_chance": 0.025, "damage_taken_mult": -0.02},
		"text": "+2.5% dodge chance & -2% damage taken per rank.",
	},
	"asn_artery": {
		"branch": "assassin", "tier": 2, "kind": "passive", "shape": "minor", "pos": Vector2(945, -185),
		"name": "Arterial Cut", "max_rank": 5, "base_cost": 88, "prereqs": {"asn_wrist": 1},
		"per_rank": {"dot_damage_mult": 0.05, "damage_close_mult": 0.05},
		"text": "+5% bleed/DoT damage & +5% close-range damage per rank.",
	},
	"asn_viper": {
		"branch": "assassin", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(1015, -310),
		"name": "Viper Reflex", "max_rank": 4, "base_cost": 150, "prereqs": {"asn_artery": 1, "asn_cloak": 1},
		"per_rank": {"crit_chance": 0.025, "crit_mult_flat": 0.06, "move_mult": 0.025},
		"text": "+2.5% crit chance, +6% crit damage & +2.5% move speed per rank.",
	},
	"arrow_rain": {
		"branch": "marksman", "tier": 1, "kind": "skill", "shape": "skill", "skill": "arrow_rain", "pos": Vector2(734, -67),
		"name": "Arrow Rain", "max_rank": 10, "base_cost": 125, "prereqs": {},
		"text": "Call down repeated volleys over a target zone.",
	},
	"barrage": {
		"branch": "marksman", "tier": 1, "kind": "skill", "shape": "skill", "skill": "barrage", "pos": Vector2(735, 57),
		"name": "Barrage", "max_rank": 10, "base_cost": 115, "prereqs": {},
		"text": "Fire a bow machine gun of 10+ rapid arrows with tight spread at 26% dmg (+1 arrow & +3% weapon dmg per level).",
	},
	"grapple_hook": {
		"branch": "assassin", "tier": 2, "kind": "skill", "shape": "skill", "skill": "grapple_hook", "pos": Vector2(766, -364),
		"name": "Grapple Hook", "max_rank": 10, "base_cost": 100, "prereqs": {"move_haste": 1},
		"text": "Skewer an enemy or pull yourself onto scenery.",
	},
	"mark_ricochet": {
		"branch": "marksman", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(820, -221),
		"name": "Ricochet Craft", "max_rank": 3, "base_cost": 110, "prereqs": {"mark_pierce": 1},
		"per_rank": {"ricochet": 1.0, "arrow_damage_mult": 0.03},
		"text": "+1 arrow ricochet bounce & +3% arrow damage per rank.",
	},
	"mark_quiver": {
		"branch": "marksman", "tier": 2, "kind": "passive", "shape": "minor", "pos": Vector2(815, 195),
		"name": "Deep Quiver", "max_rank": 5, "base_cost": 88, "prereqs": {"mark_barbed": 1},
		"per_rank": {"attack_mult": 0.025, "arrow_damage_mult": 0.04},
		"text": "+2.5% attack speed & +4% arrow damage per rank.",
	},
	"mark_breeze": {
		"branch": "marksman", "tier": 2, "kind": "passive", "shape": "minor", "pos": Vector2(775, -345),
		"name": "Tailwind Aim", "max_rank": 5, "base_cost": 88, "prereqs": {"mark_brace": 1},
		"per_rank": {"projectile_speed_mult": 0.06, "crit_mult_flat": 0.05},
		"text": "+6% projectile speed & +5% crit damage per rank.",
	},
	"mark_shadow": {
		"branch": "assassin", "tier": 2, "kind": "passive", "shape": "minor", "pos": Vector2(846, -72),
		"name": "Shadow Stride", "max_rank": 5, "base_cost": 85, "prereqs": {"fan_of_knives": 1},
		"per_rank": {"dodge_chance": 0.025, "move_mult": 0.02},
		"text": "+2.5% dodge chance & +2% move speed per rank.",
	},
	"mark_spellshot": {
		"branch": "marksman", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(845, 80),
		"name": "Spellshot Quiver", "max_rank": 4, "base_cost": 115, "prereqs": {"ranged_power": 2, "cast_haste": 2},
		"per_rank": {"trigger_fireball_on_hit": 0.035, "trigger_bone_spear_on_hit": 0.03},
		"text": "+3.5% chance on hit to cast Fireball & +3% to cast Bone Spear (scales with skill levels).",
	},
	"a10_warthog": {
		"branch": "marksman", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(672, -305),
		"name": "The Medieval A-10 Warthog", "max_rank": 1, "base_cost": 280, "prereqs": {"mark_quickdraw": 2, "pyro_spark": 2},
		"per_rank": {"a10_warthog": 1.0, "fire_damage_mult": 0.08},
		"text": "KEYSTONE (Bow + Recoil/Fire): Every arrow blasts you backward with jet-engine recoil, infuses fiery afterburner damage, and scales damage with movement speed. Scroll to Full-Auto Mag Dump!",
	},
	"big_arrow": {
		"branch": "marksman", "tier": 3, "kind": "skill", "shape": "skill", "skill": "big_arrow", "pos": Vector2(890, -399),
		"name": "Big Arrow", "max_rank": 10, "base_cost": 210, "prereqs": {"barrage": 1, "ranged_power": 2},
		"text": "Massive long-range arrow that stuns and scales with distance.",
	},
	"mark_eagle": {
		"branch": "marksman", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(987, -465),
		"name": "Eagle Eye", "max_rank": 5, "base_cost": 145, "prereqs": {"barrage": 1},
		"per_rank": {"damage_far_mult": 0.06, "crit_chance": 0.015},
		"text": "+6% far-range damage & +1.5% crit chance per rank.",
	},
	"mark_hawk": {
		"branch": "marksman", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(1070, -320),
		"name": "Hawk's Perch", "max_rank": 4, "base_cost": 150, "prereqs": {"mark_breeze": 1},
		"per_rank": {"damage_far_mult": 0.06, "crit_chance": 0.02, "bow_draw_mult": 0.04},
		"text": "+6% far-range damage, +2% crit chance & +4% bow draw speed per rank.",
	},
	"fly": {
		"branch": "marksman", "tier": 3, "kind": "skill", "shape": "skill", "skill": "fly", "pos": Vector2(962, -170),
		"name": "Fly", "max_rank": 10, "base_cost": 215, "prereqs": {"extra_jump": 5},
		"text": "Soar freely for 3 s (+1 s per rank). Hold Space while flying to ascend. Requires Extra Jump Lv 5.",
	},
	"combo_shadow_reaper": {
		"branch": "assassin", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(884, -511),
		"name": "Grave Ambush", "max_rank": 3, "base_cost": 165, "prereqs": {"ambush": 1, "necro_leech": 2},
		"per_rank": {"crit_mult_flat": 0.09, "trigger_bone_spear_on_hit": 0.04, "flat_heal_on_kill": 1.5},
		"combo": true, "branches": ["assassin", "necromancy"],
		"text": "COMBO (Assassin + Necromancy): +9% crit damage, +4% Bone Spear on hit & +1.5 life on kill per rank.",
	},
	"ks_nightblade": {
		"branch": "assassin", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(1140, -390),
		"name": "Nightblade's Vow", "max_rank": 1, "base_cost": 360, "prereqs": {"mark_shadow": 2},
		"per_rank": {"damage_close_mult": 0.22, "crit_mult_flat": 0.18, "dodge_chance": 0.08, "max_hp_mult": -0.15},
		"text": "KEYSTONE: +22% close-range dmg, +18% crit dmg, +8% dodge chance, -15% max life.",
	},
	"mark_apex_feather": {
		"branch": "marksman", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(971, 64),
		"name": "Quicksilver Draw", "max_rank": 4, "base_cost": 140, "prereqs": {"mark_steady": 2},
		"per_rank": {"bow_draw_mult": 0.05, "extra_attack_chance": 0.03},
		"text": "+5% bow draw speed & +3% extra shot chance per rank.",
	},
	"mark_rain_proc": {
		"branch": "marksman", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(1072, -189),
		"name": "Skyfall Quiver", "max_rank": 4, "base_cost": 160, "prereqs": {"mark_ricochet": 1},
		"per_rank": {"trigger_arrow_rain_on_hit": 0.03, "trigger_fan_knives_on_hit": 0.03},
		"text": "+3% chance on hit to call Arrow Rain & +3% to burst Fan of Knives (scales with skill levels).",
	},
	"mark_volley": {
		"branch": "marksman", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(1090, 97),
		"name": "Volley Fletcher", "max_rank": 2, "base_cost": 185, "prereqs": {"arrow_rain": 1, "mark_ricochet": 1},
		"per_rank": {"split_shots": 1.0, "arrow_damage_mult": 0.025},
		"text": "+1 additional arrow & +2.5% arrow damage per rank.",
	},
	"ks_sniper": {
		"branch": "marksman", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(1147, -545),
		"name": "Sniper's Vow", "max_rank": 1, "base_cost": 360, "prereqs": {"big_arrow": 2},
		"per_rank": {"damage_far_mult": 0.24, "crit_mult_flat": 0.18, "damage_close_mult": -0.15},
		"text": "KEYSTONE: +24% far dmg, +18% crit dmg, -15% close-range dmg.",
	},
	"ks_storm_shafts": {
		"branch": "marksman", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(1251, -221),
		"name": "Storm of Shafts", "max_rank": 1, "base_cost": 390, "prereqs": {"mark_volley": 1},
		"per_rank": {"split_shots": 1.0, "attack_mult": 0.10, "damage_mult": -0.14},
		"text": "KEYSTONE: +1 additional arrow, +10% attack speed, -14% global dmg.",
	},
	"ks_windrider": {
		"branch": "marksman", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(1264, 120),
		"name": "Windrider", "max_rank": 1, "base_cost": 350, "prereqs": {"fly": 1},
		"per_rank": {"air_jumps": 1.0, "move_mult": 0.10, "dodge_chance": 0.07},
		"text": "KEYSTONE: +1 air jump, +10% move speed, +7% dodge chance.",
	},
	# =========================================================================
	# DUAL_WIELD — 20 nodes
	# =========================================================================
	"dual_wield": {
		"branch": "dual_wield", "tier": 0, "kind": "passive", "shape": "notable", "pos": Vector2(267, 155),
		"name": "Dual Wield", "max_rank": 1, "base_cost": 45, "prereqs": {},
		"per_rank": {"dual_wield_unlock": 1.0, "attack_mult": 0.03},
		"text": "UNLOCK: Wield ANY two one-handed weapons (swords, axes, daggers, clubs — no two-handers). +3% attack speed.",
	},
	"dw_grip": {
		"branch": "dual_wield", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(365, 220),
		"name": "Balanced Hilts", "max_rank": 6, "base_cost": 32, "prereqs": {},
		"per_rank": {"attack_mult": 0.02, "offhand_damage_mult": 0.04},
		"text": "+2% attack speed & +4% off-hand damage per rank.",
	},
	"dw_offhand_power": {
		"branch": "dual_wield", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(472, 272),
		"name": "Ambidextrous", "max_rank": 6, "base_cost": 55, "prereqs": {"dual_wield": 1},
		"per_rank": {"offhand_damage_mult": 0.08, "crit_chance": 0.02},
		"text": "+8% off-hand weapon damage & +2% crit chance per rank.",
	},
	"dw_splash": {
		"branch": "dual_wield", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(416, 377),
		"name": "Cross-Slash Splash", "max_rank": 5, "base_cost": 65, "prereqs": {"dual_wield": 1},
		"per_rank": {"melee_splash_pct": 0.10, "melee_damage_mult": 0.03},
		"text": "Melee hits erupt a cross-slash splashing +10% dmg to nearby foes & +3% melee dmg per rank.",
	},
	"dw_flurry": {
		"branch": "dual_wield", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(523, 151),
		"name": "Relentless Twins", "max_rank": 6, "base_cost": 60, "prereqs": {"dual_wield": 1},
		"per_rank": {"extra_attack_chance": 0.04, "attack_mult": 0.02},
		"text": "+4% extra swing chance & +2% attack speed per rank.",
	},
	"dw_parry": {
		"branch": "dual_wield", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(575, 290),
		"name": "Crossed Guard", "max_rank": 5, "base_cost": 50, "prereqs": {"dw_grip": 1},
		"per_rank": {"damage_taken_mult": -0.02, "attack_mult": 0.025},
		"text": "-2% damage taken & +2.5% attack speed per rank.",
	},
	"dw_tempo": {
		"branch": "dual_wield", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(510, 420),
		"name": "Twin Cadence", "max_rank": 5, "base_cost": 50, "prereqs": {"dw_grip": 1},
		"per_rank": {"move_mult": 0.025, "offhand_damage_mult": 0.04},
		"text": "+2.5% move speed & +4% off-hand damage per rank.",
	},
	"dw_shears": {
		"branch": "dual_wield", "tier": 2, "kind": "passive", "shape": "minor", "pos": Vector2(855, 360),
		"name": "Scissor Cut", "max_rank": 5, "base_cost": 90, "prereqs": {"dw_parry": 1},
		"per_rank": {"melee_damage_mult": 0.04, "crit_mult_flat": 0.05},
		"text": "+4% melee damage & +5% crit damage per rank.",
	},
	"dw_momentum": {
		"branch": "dual_wield", "tier": 2, "kind": "passive", "shape": "minor", "pos": Vector2(745, 535),
		"name": "Whirl Momentum", "max_rank": 5, "base_cost": 90, "prereqs": {"dw_tempo": 1},
		"per_rank": {"damage_moving": 0.05, "attack_mult": 0.025},
		"text": "+5% damage while moving & +2.5% attack speed per rank.",
	},
	"dw_fire_proc": {
		"branch": "dual_wield", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(742, 344),
		"name": "Blazing Twins", "max_rank": 4, "base_cost": 120, "prereqs": {"dual_wield": 1, "pyro_spark": 2},
		"per_rank": {"trigger_fire_nova_on_hit": 0.03, "flat_heal_on_kill": 1.0},
		"text": "+3% chance on hit to erupt Flame Nova (scales with skill) & +1 life on kill per rank.",
	},
	"dw_knives_proc": {
		"branch": "dual_wield", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(646, 455),
		"name": "Dagger Storm", "max_rank": 4, "base_cost": 115, "prereqs": {"dw_offhand_power": 2, "fan_of_knives": 1},
		"per_rank": {"trigger_fan_knives_on_hit": 0.03, "crit_mult_flat": 0.05},
		"text": "+3% chance on hit to burst Fan of Knives (scales with skill) & +5% crit dmg per rank.",
	},
	"dw_axe_proc": {
		"branch": "dual_wield", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(765, 199),
		"name": "Spinning Fang", "max_rank": 4, "base_cost": 120, "prereqs": {"dw_splash": 2},
		"per_rank": {"trigger_whirling_axe_on_hit": 0.035, "melee_damage_mult": 0.04},
		"text": "+3.5% chance on melee hit to hurl Whirling Axe (scales with skill) & +4% melee dmg per rank.",
	},
	"dw_whirlwind_proc": {
		"branch": "dual_wield", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(574, 583),
		"name": "Twin Tempest", "max_rank": 4, "base_cost": 130, "prereqs": {"dw_flurry": 2},
		"per_rank": {"trigger_whirlwind_on_hit": 0.025, "attack_mult": 0.025},
		"text": "+2.5% chance on melee hit to cast Bladestorm (scales with skill) & +2.5% attack speed per rank.",
	},
	"dw_frenzy": {
		"branch": "dual_wield", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(915, 515),
		"name": "Twin Edge Mastery", "max_rank": 4, "base_cost": 150, "prereqs": {"dw_shears": 1, "dw_momentum": 1},
		"per_rank": {"offhand_damage_mult": 0.06, "crit_chance": 0.02, "extra_attack_chance": 0.03},
		"text": "+6% off-hand damage, +2% crit chance & +3% extra swing chance per rank.",
	},
	"combo_tempest_volley": {
		"branch": "dual_wield", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(1005, 171),
		"name": "Cyclone Quiver", "max_rank": 2, "base_cost": 185, "prereqs": {"extra_swing": 2, "mark_ricochet": 1},
		"per_rank": {"trigger_arrow_rain_on_hit": 0.035, "trigger_whirling_axe_on_hit": 0.04, "split_shots": 1.0},
		"combo": true, "branches": ["dual_wield", "marksman"],
		"text": "COMBO (Dual Wield + Marksman): +3.5% Arrow Rain on hit, +4% Whirling Axe on hit & +1 arrow per rank.",
	},
	"dw_blood_dance": {
		"branch": "dual_wield", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(995, 282),
		"name": "Dance of Blades", "max_rank": 4, "base_cost": 160, "prereqs": {"dw_fire_proc": 1},
		"per_rank": {"crit_chance": 0.03, "damage_on_kill": 0.06},
		"text": "+3% crit chance & +6% damage after a kill per rank.",
	},
	"dw_rending_cross": {
		"branch": "dual_wield", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(723, 734),
		"name": "Rending Cross", "max_rank": 4, "base_cost": 170, "prereqs": {"dw_whirlwind_proc": 1, "dw_axe_proc": 1},
		"per_rank": {"melee_splash_pct": 0.14, "melee_reach": 0.07},
		"text": "+14% melee cleave splash & +0.07 m melee reach per rank.",
	},
	"ks_ambidexterity": {
		"branch": "dual_wield", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(1229, 320),
		"name": "Master of Two Blades", "max_rank": 1, "base_cost": 370, "prereqs": {"dw_rending_cross": 2},
		"per_rank": {"offhand_damage_mult": 0.22, "extra_attack_chance": 0.08, "crit_chance": 0.06, "damage_taken_mult": 0.15},
		"text": "KEYSTONE: +22% off-hand dmg, +8% extra swing chance, +6% crit, +15% damage taken.",
	},
	"ks_shadow_twins": {
		"branch": "dual_wield", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(1100, 635),
		"name": "Phantom Twins", "max_rank": 1, "base_cost": 350, "prereqs": {"dw_blood_dance": 2},
		"per_rank": {"dodge_chance": 0.08, "move_mult": 0.08, "trigger_fan_knives_on_hit": 0.05, "trigger_ember_edge_on_crit": 0.08, "max_hp_mult": -0.12},
		"text": "KEYSTONE: +8% dodge, +8% move speed, +5% Fan of Knives on hit, +8% Ember Edge on crit, -12% max life.",
	},
	"ks_twin_cyclone": {
		"branch": "dual_wield", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(891, 905),
		"name": "Twin Cyclone", "max_rank": 1, "base_cost": 360, "prereqs": {"dw_whirlwind_proc": 2},
		"per_rank": {"attack_mult": 0.12, "trigger_whirlwind_on_hit": 0.05, "melee_splash_pct": 0.18, "max_hp_mult": -0.15},
		"text": "KEYSTONE: +12% attack speed, +5% Bladestorm on hit, +18% cleave splash, -15% max life.",
	},
	# =========================================================================
	# MARTIAL — 39 nodes
	# =========================================================================
	"shield_wall": {
		"branch": "martial", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(42, 366),
		"name": "Bulwark Stance", "max_rank": 6, "base_cost": 35, "prereqs": {},
		"per_rank": {"passive_block_chance": 0.025, "shield_damage_mult": 0.04},
		"text": "Requires a shield: +2.5% passive block chance & +4% damage per rank.",
	},
	"melee_power": {
		"branch": "martial", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(73, 223),
		"name": "Iron Grip", "max_rank": 10, "base_cost": 32, "prereqs": {},
		"per_rank": {"melee_damage_mult": 0.04},
		"text": "+4% melee damage per rank.",
	},
	"attack_haste": {
		"branch": "martial", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(185, 232),
		"name": "Swift Steel", "max_rank": 10, "base_cost": 35, "prereqs": {},
		"per_rank": {"attack_mult": 0.03},
		"text": "+3% attack speed per rank.",
	},
	"martial_tough": {
		"branch": "martial", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(150, 338),
		"name": "Tempered Back", "max_rank": 6, "base_cost": 32, "prereqs": {},
		"per_rank": {"damage_taken_mult": -0.015, "max_hp_flat": 5.0},
		"text": "-1.5% damage taken & +5 max life per rank.",
	},
	"mar_grit": {
		"branch": "martial", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-50, 355),
		"name": "Soldier's Grit", "max_rank": 6, "base_cost": 30, "prereqs": {},
		"per_rank": {"max_hp_flat": 6.0, "melee_damage_mult": 0.025},
		"text": "+6 max life & +2.5% melee damage per rank.",
	},
	"mar_heft": {
		"branch": "martial", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(260, 295),
		"name": "Weapon Heft", "max_rank": 6, "base_cost": 30, "prereqs": {},
		"per_rank": {"knockback_mult": 0.06, "melee_damage_mult": 0.025},
		"text": "+6% knockback & +2.5% melee damage per rank.",
	},
	"blade_dance": {
		"branch": "martial", "tier": 1, "kind": "skill", "shape": "skill", "skill": "blade_dance", "pos": Vector2(304, 370),
		"name": "Blade Dance", "max_rank": 10, "base_cost": 70, "prereqs": {},
		"text": "Advance through three steerable steel cuts.",
	},
	"extra_swing": {
		"branch": "martial", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(120, 489),
		"name": "Flurry Trigger", "max_rank": 8, "base_cost": 65, "prereqs": {"attack_haste": 1},
		"per_rank": {"extra_attack_chance": 0.03},
		"text": "+3% chance on hit or shot for a layered fast extra strike/arrow per rank.",
	},
	"crit_mastery": {
		"branch": "martial", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(225, 450),
		"name": "Keen Edge", "max_rank": 8, "base_cost": 60, "prereqs": {"melee_power": 1},
		"per_rank": {"crit_chance": 0.02, "crit_mult_flat": 0.06},
		"text": "+2% crit chance & +6% crit damage per rank.",
	},
	"mace_velocity": {
		"branch": "martial", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(9, 473),
		"name": "Kinetic Swing", "max_rank": 5, "base_cost": 68, "prereqs": {"attack_haste": 1},
		"per_rank": {"attack_mult": 0.03, "knockback_mult": 0.10, "mace_launch_chance": 0.04},
		"text": "2H Mace/Hammer: +3% attack speed, +10% knockback & +4% chance on kill to launch slain foes as frictionless glowing ragdoll corpses.",
	},
	"martial_reach": {
		"branch": "martial", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(263, 555),
		"name": "Long Reach", "max_rank": 5, "base_cost": 55, "prereqs": {"martial_tough": 1},
		"per_rank": {"melee_reach": 0.07},
		"text": "+0.07 m melee reach per rank.",
	},
	"mar_footing": {
		"branch": "martial", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(-80, 505),
		"name": "Iron Footing", "max_rank": 5, "base_cost": 48, "prereqs": {"mar_grit": 1},
		"per_rank": {"stagger_resist": 0.10, "max_hp_flat": 6.0},
		"text": "+10% stagger resistance & +6 max life per rank.",
	},
	"mar_pommel": {
		"branch": "martial", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(435, 455),
		"name": "Pommel Strike", "max_rank": 5, "base_cost": 48, "prereqs": {"mar_heft": 1},
		"per_rank": {"crit_mult_flat": 0.04, "knockback_mult": 0.05},
		"text": "+4% crit damage & +5% knockback per rank.",
	},
	"mar_shield_rim": {
		"branch": "martial", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(-50, 620),
		"name": "Banded Rim", "max_rank": 5, "base_cost": 50, "prereqs": {"shield_wall": 1},
		"per_rank": {"passive_block_chance": 0.025, "shield_thorns": 5.0},
		"text": "Requires a shield: +2.5% passive block chance & +5 block thorns per rank.",
	},
	"shield_ricochet": {
		"branch": "martial", "tier": 1, "kind": "skill", "shape": "skill", "skill": "shield_ricochet", "pos": Vector2(158, 594),
		"name": "Shield Ricochet", "max_rank": 10, "base_cost": 60, "prereqs": {"shield_wall": 1},
		"text": "Hurl a rebounding spectral shield that ricochets between foes (scales with melee & shield bonuses).",
	},
	"throw": {
		"branch": "martial", "tier": 1, "kind": "skill", "shape": "skill", "skill": "throw", "pos": Vector2(47, 606),
		"name": "Throw Weapon", "max_rank": 10, "base_cost": 55, "prereqs": {},
		"text": "Hurl your main weapon for 200% damage with splash.",
	},
	"martial_momentum": {
		"branch": "martial", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(354, 490),
		"name": "War Momentum", "max_rank": 5, "base_cost": 55, "prereqs": {"attack_haste": 1},
		"per_rank": {"damage_moving": 0.05, "move_mult": 0.02},
		"text": "+5% damage while moving & +2% move speed per rank.",
	},
	"martial_blood": {
		"branch": "martial", "tier": 2, "kind": "passive", "shape": "minor", "pos": Vector2(492, 692),
		"name": "Bloodletting", "max_rank": 5, "base_cost": 80, "prereqs": {"extra_swing": 1},
		"per_rank": {"flat_heal_on_kill": 1.0, "dot_damage_mult": 0.04},
		"text": "+1 life on kill & +4% bleed/DoT damage per rank.",
	},
	"mar_vanguard": {
		"branch": "martial", "tier": 2, "kind": "passive", "shape": "minor", "pos": Vector2(-45, 765),
		"name": "Vanguard Stride", "max_rank": 5, "base_cost": 88, "prereqs": {"mar_footing": 1},
		"per_rank": {"move_mult": 0.025, "damage_taken_mult": -0.02},
		"text": "+2.5% move speed & -2% damage taken per rank.",
	},
	"mar_cleave_arc": {
		"branch": "martial", "tier": 2, "kind": "passive", "shape": "minor", "pos": Vector2(540, 575),
		"name": "Wide Sweep", "max_rank": 5, "base_cost": 88, "prereqs": {"mar_pommel": 1},
		"per_rank": {"melee_reach": 0.06, "melee_damage_mult": 0.04},
		"text": "+0.06 m melee reach & +4% melee damage per rank.",
	},
	"earthsplitter": {
		"branch": "martial", "tier": 2, "kind": "skill", "shape": "skill", "skill": "earthsplitter", "pos": Vector2(416, 608),
		"name": "Earthsplitter", "max_rank": 10, "base_cost": 120, "prereqs": {"melee_power": 2, "martial_reach": 1},
		"text": "Tear a moving seismic fissure along the ground.",
	},
	"mace_grand_slam": {
		"branch": "martial", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(193, 711),
		"name": "Grand Slam", "max_rank": 1, "base_cost": 280, "prereqs": {"mace_velocity": 2},
		"per_rank": {"mace_launch_chance": 0.16, "mace_knockback_build": 1.0, "attack_mult": 0.05},
		"text": "KEYSTONE (2H Mace/Hammer): +16% chance on kill to launch slain enemies as frictionless glowing ragdoll corpses across the arena. More attack speed = more knockback & launch speed; flying corpses deal full weapon damage!",
	},
	"martial_sunder": {
		"branch": "martial", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(360, 769),
		"name": "Heavy Cleave", "max_rank": 4, "base_cost": 110, "prereqs": {"melee_power": 2},
		"per_rank": {"melee_splash_pct": 0.12, "melee_damage_mult": 0.05, "knockback_mult": 0.07},
		"text": "Melee hits erupt a cleave shockwave splashing +12% dmg to nearby foes, +5% melee dmg & +7% knockback per rank.",
	},
	"impale": {
		"branch": "martial", "tier": 2, "kind": "skill", "shape": "skill", "skill": "impale", "pos": Vector2(310, 669),
		"name": "Impale", "max_rank": 10, "base_cost": 115, "prereqs": {"crit_mastery": 1},
		"text": "Drive a piercing spear straight through every enemy in line.",
	},
	"shield_thorns_notable": {
		"branch": "martial", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(217, 821),
		"name": "Spiked Boss", "max_rank": 4, "base_cost": 110, "prereqs": {"shield_ricochet": 1},
		"per_rank": {"shield_thorns": 10.0, "block_heal_flat": 1.5, "trigger_shield_ricochet_on_block": 0.06},
		"text": "Blocking with a shield erupts +10 thorns dmg, restores +1.5 life, and grants +6% chance on block to hurl Shield Ricochet per rank.",
	},
	"martial_2h_whirlwind": {
		"branch": "martial", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(71, 730),
		"name": "Tempest Cleaver", "max_rank": 4, "base_cost": 125, "prereqs": {"martial_sunder": 2},
		"per_rank": {"two_hand_ww_chance": 0.035, "melee_splash_pct": 0.06},
		"text": "2H melee hits have +3.5% chance/rank to cast Bladestorm (scales with skill) & +6% melee cleave splash.",
	},
	"whirling_axe": {
		"branch": "martial", "tier": 1, "kind": "skill", "shape": "skill", "skill": "whirling_axe", "pos": Vector2(95, 839),
		"name": "Whirling Axe", "max_rank": 10, "base_cost": 105, "prereqs": {},
		"text": "Hurl a spinning axe that returns through enemies.",
	},
	"bladestorm": {
		"branch": "martial", "tier": 3, "kind": "skill", "shape": "skill", "skill": "bladestorm", "pos": Vector2(597, 839),
		"name": "Bladestorm", "max_rank": 10, "base_cost": 215, "prereqs": {"blade_dance": 1, "extra_swing": 2},
		"text": "Whirl freely while sweeping steel hits everything around you.",
	},
	"martial_brutal": {
		"branch": "martial", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(352, 968),
		"name": "Brutal Force", "max_rank": 4, "base_cost": 155, "prereqs": {"whirling_axe": 1, "martial_momentum": 1},
		"per_rank": {"crit_mult_flat": 0.10, "attack_mult": 0.025},
		"text": "+10% crit damage & +2.5% attack speed per rank.",
	},
	"mar_warlord": {
		"branch": "martial", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(655, 960),
		"name": "Warlord's Poise", "max_rank": 4, "base_cost": 155, "prereqs": {"mar_cleave_arc": 1, "mar_vanguard": 1},
		"per_rank": {"melee_damage_mult": 0.05, "max_hp_flat": 10.0, "stagger_resist": 0.10},
		"text": "+5% melee damage, +10 max life & +10% stagger resistance per rank.",
	},
	"earthquake": {
		"branch": "martial", "tier": 3, "kind": "skill", "shape": "skill", "skill": "earthquake", "pos": Vector2(492, 937),
		"name": "Earthquake", "max_rank": 10, "base_cost": 210, "prereqs": {"earthsplitter": 1},
		"text": "Unleash three expanding shockwaves from your feet.",
	},
	"martial_duelist": {
		"branch": "martial", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(225, 1034),
		"name": "Master-at-Arms", "max_rank": 4, "base_cost": 160, "prereqs": {"impale": 1, "martial_sunder": 1},
		"per_rank": {"melee_damage_mult": 0.06, "crit_chance": 0.02, "extra_attack_chance": 0.025},
		"text": "+6% melee damage, +2% crit & +2.5% extra swing chance per rank.",
	},
	"combo_battle_mage": {
		"branch": "martial", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(-1, 897),
		"name": "Spellblade's Oath", "max_rank": 3, "base_cost": 175, "prereqs": {"blade_dance": 1, "cast_haste": 2},
		"per_rank": {"melee_damage_mult": 0.05, "spell_damage_mult": 0.05, "trigger_fireball_on_crit": 0.06},
		"combo": true, "branches": ["martial", "vitality"],
		"text": "COMBO (Martial + Vitality): +5% melee & spell dmg & +6% Fireball on crit per rank.",
	},
	"martial_quake_proc": {
		"branch": "martial", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(83, 1026),
		"name": "Tremor Strikes", "max_rank": 4, "base_cost": 165, "prereqs": {"martial_sunder": 2},
		"per_rank": {"trigger_earthquake_on_hit": 0.025, "melee_damage_mult": 0.04},
		"text": "+2.5% chance on melee hit to unleash Earthquake (scales with skill) & +4% melee dmg per rank.",
	},
	"avatar": {
		"branch": "martial", "tier": 4, "kind": "skill", "shape": "skill", "skill": "avatar", "pos": Vector2(736, 1035),
		"name": "Avatar", "max_rank": 10, "base_cost": 310, "prereqs": {"melee_power": 3, "crit_mastery": 2},
		"text": "Turn silver for 8s and LOSE CONTROL as an unstoppable autonomous berserker: +90% damage, +15% attack speed, +20% move speed, stagger immunity, and -25% damage taken.",
	},
	"ks_berserker": {
		"branch": "martial", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(434, 1193),
		"name": "Berserker's Oath", "max_rank": 1, "base_cost": 350, "prereqs": {"martial_brutal": 2},
		"per_rank": {"melee_damage_mult": 0.24, "attack_mult": 0.10, "damage_taken_mult": 0.20},
		"text": "KEYSTONE: +24% melee dmg, +10% attack speed, +20% damage taken.",
	},
	"ks_executioner": {
		"branch": "martial", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(276, 1268),
		"name": "Executioner", "max_rank": 1, "base_cost": 360, "prereqs": {"martial_duelist": 2},
		"per_rank": {"crit_mult_flat": 0.28, "damage_wounded": 0.18, "crit_chance": -0.05},
		"text": "KEYSTONE: +28% crit dmg, +18% dmg below half HP, -5% crit chance.",
	},
	"ks_iron_fortress": {
		"branch": "martial", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(101, 1266),
		"name": "Iron Fortress", "max_rank": 1, "base_cost": 380, "prereqs": {"avatar": 1},
		"per_rank": {"damage_taken_mult": -0.10, "max_hp_flat": 32.0, "attack_mult": -0.10},
		"text": "KEYSTONE: -10% damage taken, +32 max life, -10% attack speed.",
	},
	"ks_aegis_juggernaut": {
		"branch": "martial", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(604, 1149),
		"name": "Living Fortress", "max_rank": 1, "base_cost": 340, "prereqs": {"shield_thorns_notable": 2},
		"per_rank": {"passive_block_chance": 0.14, "shield_thorns": 20.0, "shield_damage_mult": 0.18, "damage_taken_flat": -2.0, "move_mult": -0.08},
		"text": "KEYSTONE (requires a shield for block/thorns/damage): +14% passive block chance, +20 block thorns, +18% damage, -2 incoming dmg/hit, -8% move speed.",
	},
	# =========================================================================
	# VITALITY — 27 nodes
	# =========================================================================
	"cast_haste": {
		"branch": "vitality", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-25, 277),
		"name": "Arcane Cadence", "max_rank": 10, "base_cost": 38, "prereqs": {},
		"per_rank": {"skill_cd_mult": -0.03},
		"text": "-3% skill & spell cooldown per rank.",
	},
	"vitality": {
		"branch": "vitality", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-147, 224),
		"name": "Heartblood", "max_rank": 10, "base_cost": 30, "prereqs": {},
		"per_rank": {"max_hp_flat": 8.0},
		"text": "+8 max life per rank.",
	},
	"endurance": {
		"branch": "vitality", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-121, 335),
		"name": "Iron Lungs", "max_rank": 10, "base_cost": 30, "prereqs": {},
		"per_rank": {"stamina": 60.0, "stamina_regen": 0.04},
		"text": "+60 max stamina & +4% recovery per rank.",
	},
	"vit_marrow": {
		"branch": "vitality", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-235, 315),
		"name": "Stout Frame", "max_rank": 6, "base_cost": 30, "prereqs": {},
		"per_rank": {"max_hp_flat": 7.0, "stagger_resist": 0.05},
		"text": "+7 max life & +5% stagger resistance per rank.",
	},
	"vit_breath": {
		"branch": "vitality", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-10, 405),
		"name": "Steady Breath", "max_rank": 6, "base_cost": 30, "prereqs": {},
		"per_rank": {"stamina": 35.0, "stamina_regen": 0.03},
		"text": "+35 max stamina & +3% stamina recovery per rank.",
	},
	"vit_bloodrush": {
		"branch": "vitality", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-169, 575),
		"name": "Bloodrush", "max_rank": 5, "base_cost": 60, "prereqs": {"vitality": 1},
		"per_rank": {"damage_on_kill": 0.06, "move_mult": 0.015},
		"text": "+6% damage for 4s after a kill & +1.5% move speed per rank.",
	},
	"vit_luck": {
		"branch": "vitality", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-226, 479),
		"name": "Fortune's Favor", "max_rank": 5, "base_cost": 75, "prereqs": {"cast_haste": 1},
		"per_rank": {"luck": 1.0, "chest_chance": 0.025},
		"text": "+1 luck & +2.5% bonus gear-slide chance per rank.",
	},
	"vit_second_wind": {
		"branch": "vitality", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(-338, 474),
		"name": "Second Wind", "max_rank": 6, "base_cost": 50, "prereqs": {"endurance": 1},
		"per_rank": {"stamina_on_kill": 18.0, "max_stamina_mult": 0.03},
		"text": "+18 stamina on kill & +3% base max stamina per rank.",
	},
	"vit_briar": {
		"branch": "vitality", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(-390, 380),
		"name": "Briar Hide", "max_rank": 5, "base_cost": 48, "prereqs": {"vit_marrow": 1},
		"per_rank": {"thorns_flat": 4.0, "max_hp_flat": 5.0},
		"text": "Reflect +4 thorns damage to attackers & +5 max life per rank.",
	},
	"vit_vigil": {
		"branch": "vitality", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(-115, 465),
		"name": "Watchman's Vigil", "max_rank": 5, "base_cost": 48, "prereqs": {"vit_breath": 1},
		"per_rank": {"standing_regen": 1.0, "max_hp_flat": 6.0},
		"text": "+1.0 life/s while standing still & +6 max life per rank.",
	},
	"armor_skin": {
		"branch": "vitality", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(-57, 564),
		"name": "Stone Guard", "max_rank": 8, "base_cost": 48, "prereqs": {"vitality": 1},
		"per_rank": {"damage_taken_mult": -0.02},
		"text": "-2% all damage taken per rank.",
	},
	"vit_first_light": {
		"branch": "vitality", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(-416, 608),
		"name": "First Light", "max_rank": 5, "base_cost": 95, "prereqs": {"vit_second_wind": 1},
		"per_rank": {"damage_fresh": 0.06, "stamina_regen": 0.03},
		"text": "+6% damage at 75%+ stamina & +3% recovery per rank.",
	},
	"vit_thick_blood": {
		"branch": "vitality", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(-492, 692),
		"name": "Giant's Blood", "max_rank": 5, "base_cost": 95, "prereqs": {"armor_skin": 1},
		"per_rank": {"max_hp_mult": 0.04, "damage_taken_flat": -0.5},
		"text": "+4% max life & -0.5 incoming damage per hit per rank.",
	},
	"vit_resilience": {
		"branch": "vitality", "tier": 2, "kind": "passive", "shape": "minor", "pos": Vector2(-565, 580),
		"name": "Hardened Sinew", "max_rank": 5, "base_cost": 88, "prereqs": {"vit_briar": 1},
		"per_rank": {"damage_taken_mult": -0.02, "stagger_resist": 0.10},
		"text": "-2% damage taken & +10% stagger resistance per rank.",
	},
	"vit_vigor": {
		"branch": "vitality", "tier": 2, "kind": "passive", "shape": "minor", "pos": Vector2(-395, 865),
		"name": "Combat Vigor", "max_rank": 5, "base_cost": 88, "prereqs": {"vit_vigil": 1},
		"per_rank": {"max_hp_mult": 0.04, "stamina_regen": 0.03},
		"text": "+4% max life & +3% stamina recovery per rank.",
	},
	"vit_prospector": {
		"branch": "vitality", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(-95, 837),
		"name": "Prospector", "max_rank": 5, "base_cost": 110, "prereqs": {"vit_luck": 1},
		"per_rank": {"chest_chance": 0.04, "currency_mult": 0.04},
		"text": "+4% bonus gear-slide chance & +4% gold earned per rank.",
	},
	"spectral_orbit": {
		"branch": "vitality", "tier": 2, "kind": "skill", "shape": "skill", "skill": "spectral_orbit", "pos": Vector2(-71, 727),
		"name": "Spectral Orbit", "max_rank": 10, "base_cost": 105, "prereqs": {"vit_second_wind": 1},
		"text": "Activate a 12s (+1s/rank) gyroscope aura: every attack, spell, and multishot projectile spawns a piercing spectral weapon on a tilted 3D electron-shell orbital plane shredding ground & aerial foes.",
	},
	"temporal_afterimage": {
		"branch": "vitality", "tier": 2, "kind": "skill", "shape": "skill", "skill": "temporal_afterimage", "pos": Vector2(-193, 712),
		"name": "Temporal Afterimage", "max_rank": 10, "base_cost": 95, "prereqs": {"cast_haste": 1},
		"text": "Leave a stationary ghostly clone for 6s (+0.5s/rank). Takes 300% increased damage, deals 25% damage, and fights with your normal attack + 1 random skill.",
	},
	"the_boys": {
		"branch": "vitality", "tier": 2, "kind": "skill", "shape": "skill", "skill": "the_boys", "pos": Vector2(-310, 670),
		"name": "The Bois", "max_rank": 10, "base_cost": 180, "prereqs": {"vitality": 2, "endurance": 2},
		"text": "Summon exact copies of yourself with all active spells, gear, and bonuses. Requires Heartblood & Iron Lungs Lv 2.",
	},
	"vit_sky_leap": {
		"branch": "vitality", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(-290, 797),
		"name": "Windwalker Leap", "max_rank": 4, "base_cost": 115, "prereqs": {"vit_luck": 1, "extra_jump": 2},
		"per_rank": {"trigger_fly_on_jump": 0.03, "move_mult": 0.02},
		"text": "+3% chance on jump to trigger Fly & +2% move speed per rank.",
	},
	"combo_bulwark_titan": {
		"branch": "vitality", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(0, 1102),
		"name": "Bastion of Blood", "max_rank": 3, "base_cost": 170, "prereqs": {"shield_wall": 2, "vit_thick_blood": 1},
		"per_rank": {"passive_block_chance": 0.04, "shield_thorns": 10.0, "max_hp_mult": 0.05},
		"combo": true, "branches": ["martial", "vitality"],
		"text": "COMBO (Martial + Vitality): +5% max life per rank. Requires a shield: +4% passive block chance & +10 block thorns per rank.",
	},
	"vit_last_stand": {
		"branch": "vitality", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(-83, 1026),
		"name": "Last Stand", "max_rank": 4, "base_cost": 145, "prereqs": {"vit_thick_blood": 1},
		"per_rank": {"damage_wounded": 0.08, "flat_heal_on_kill": 1.0},
		"text": "+8% damage below half life & +1 life on kill per rank.",
	},
	"vit_bastion": {
		"branch": "vitality", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(-270, 995),
		"name": "Unyielding Pulse", "max_rank": 4, "base_cost": 150, "prereqs": {"vit_resilience": 1, "vit_vigor": 1},
		"per_rank": {"max_hp_flat": 14.0, "standing_regen": 1.5, "damage_taken_mult": -0.02},
		"text": "+14 max life, +1.5 life/s standing still & -2% damage taken per rank.",
	},
	"vit_omni_power": {
		"branch": "vitality", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(-597, 839),
		"name": "Polymath", "max_rank": 2, "base_cost": 185, "prereqs": {"the_boys": 1},
		"per_rank": {"damage_mult": 0.05, "all_skills": 1.0},
		"text": "+5% all damage & +1 to all skills per rank.",
	},
	"ks_juggernaut": {
		"branch": "vitality", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(-101, 1266),
		"name": "Juggernaut", "max_rank": 1, "base_cost": 360, "prereqs": {"vit_last_stand": 2},
		"per_rank": {"max_hp_flat": 50.0, "damage_taken_mult": -0.08, "move_mult": -0.10},
		"text": "KEYSTONE: +50 max life, -8% damage taken, -10% move speed.",
	},
	"ks_midas": {
		"branch": "vitality", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(-434, 1193),
		"name": "Midas Touch", "max_rank": 1, "base_cost": 340, "prereqs": {"vit_prospector": 2},
		"per_rank": {"currency_mult": 0.22, "luck": 2.0, "chest_chance": 0.08, "max_hp_mult": -0.15},
		"text": "KEYSTONE: +22% gold, +2 luck, +8% bonus gear-slide chance, -15% max life.",
	},
	"ks_relentless": {
		"branch": "vitality", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(-736, 1035),
		"name": "Relentless", "max_rank": 1, "base_cost": 350, "prereqs": {"vit_first_light": 2},
		"per_rank": {"stamina": 160.0, "stamina_regen": 0.14, "damage_fresh": 0.10, "max_hp_mult": -0.10},
		"text": "KEYSTONE: +160 stamina, +14% regen, +10% dmg fresh, -10% max HP.",
	},
	# =========================================================================
	# PEDDLER — 16 nodes
	# =========================================================================
	"peddler_appraise": {
		"branch": "peddler", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-263, 234),
		"name": "Appraiser's Eye", "max_rank": 6, "base_cost": 35, "prereqs": {},
		"per_rank": {"peddler_rarity_bonus": 0.10, "sell_value_mult": 0.08},
		"text": "+10% rarer Peddler weapons & armor and +8% gear sell gold per rank.",
	},
	"peddler_reroll_cut": {
		"branch": "peddler", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-339, 85),
		"name": "Marked Dice", "max_rank": 6, "base_cost": 35, "prereqs": {},
		"per_rank": {"reroll_discount": 0.05},
		"text": "-5% Peddler reroll cost per rank (stacks up to -65%).",
	},
	"peddler_haggle": {
		"branch": "peddler", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-231, 127),
		"name": "Silver Tongue", "max_rank": 8, "base_cost": 30, "prereqs": {},
		"per_rank": {"shop_discount": 0.025},
		"text": "2.5% cheaper Peddler weapons, armor, jewelry, and supplies per rank.",
	},
	"ped_coin": {
		"branch": "peddler", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-370, 200),
		"name": "Coin Pouch", "max_rank": 6, "base_cost": 30, "prereqs": {},
		"per_rank": {"currency_mult": 0.04, "gold_on_kill_flat": 2.0},
		"text": "+4% gold earned & +2 gold per elite/boss kill per rank.",
	},
	"peddler_more_weapons": {
		"branch": "peddler", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-522, 158),
		"name": "Armory Cart", "max_rank": 3, "base_cost": 75, "prereqs": {"peddler_haggle": 1},
		"per_rank": {"peddler_extra_weapons": 1.0},
		"text": "+1 extra weapon stocked at every Peddler per rank.",
	},
	"peddler_forge_deal": {
		"branch": "peddler", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-393, 376),
		"name": "Smith's Patron", "max_rank": 5, "base_cost": 65, "prereqs": {"peddler_appraise": 1},
		"per_rank": {"forge_discount": 0.06},
		"text": "-6% Forge tier-upgrade & reforge gold costs per rank.",
	},
	"peddler_more_gear": {
		"branch": "peddler", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-472, 273),
		"name": "Wide Pack", "max_rank": 3, "base_cost": 75, "prereqs": {"peddler_reroll_cut": 1},
		"per_rank": {"peddler_extra_gear": 1.0},
		"text": "+1 extra armor or jewelry item stocked at every Peddler per rank.",
	},
	"ped_scale": {
		"branch": "peddler", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(-590, 260),
		"name": "Merchant Scales", "max_rank": 5, "base_cost": 48, "prereqs": {"ped_coin": 1},
		"per_rank": {"sell_value_mult": 0.06, "shop_discount": 0.02},
		"text": "+6% sell value & 2% Peddler discount per rank.",
	},
	"ped_tongs": {
		"branch": "peddler", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(-505, 425),
		"name": "Forge Tongs", "max_rank": 5, "base_cost": 48, "prereqs": {"peddler_forge_deal": 1},
		"per_rank": {"forge_discount": 0.04, "currency_mult": 0.04},
		"text": "-4% Forge costs & +4% gold earned per rank.",
	},
	"ped_ledger": {
		"branch": "peddler", "tier": 2, "kind": "passive", "shape": "minor", "pos": Vector2(-690, 415),
		"name": "Guild Ledger", "max_rank": 5, "base_cost": 88, "prereqs": {"ped_scale": 1},
		"per_rank": {"reroll_discount": 0.04, "sell_value_mult": 0.05},
		"text": "-4% Peddler reroll cost & +5% sell value per rank.",
	},
	"peddler_smuggler": {
		"branch": "peddler", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(-760, 224),
		"name": "Black Market", "max_rank": 4, "base_cost": 130, "prereqs": {"peddler_more_weapons": 1, "vit_luck": 1},
		"per_rank": {"peddler_ilvl_bonus": 1.0, "peddler_rarity_bonus": 0.12},
		"text": "+1 item level & +12% Rare stock weight at every Peddler per rank (Uniques remain chest-only).",
	},
	"peddler_free_roll": {
		"branch": "peddler", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(-555, 563),
		"name": "House Comp", "max_rank": 2, "base_cost": 125, "prereqs": {"peddler_more_gear": 1},
		"per_rank": {"free_rerolls": 1.0},
		"text": "+1 FREE Peddler reroll on every floor per rank.",
	},
	"ped_broker": {
		"branch": "peddler", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(-870, 505),
		"name": "Master Broker", "max_rank": 3, "base_cost": 155, "prereqs": {"ped_ledger": 1, "ped_tongs": 1},
		"per_rank": {"peddler_ilvl_bonus": 1.0, "peddler_rarity_bonus": 0.08, "shop_discount": 0.03},
		"text": "+1 Peddler item level, +8% Rare stock weight & 3% Peddler discount per rank.",
	},
	"ks_golden_anvil": {
		"branch": "peddler", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(-891, 905),
		"name": "Golden Anvil", "max_rank": 1, "base_cost": 350, "prereqs": {"peddler_forge_deal": 2, "ped_tongs": 1},
		"per_rank": {"forge_discount": 0.18, "sell_value_mult": 0.22, "currency_mult": 0.14},
		"text": "KEYSTONE: -18% Forge tier-upgrade & reforge costs, +22% sell gold, +14% gold earned.",
	},
	"ks_guild_charter": {
		"branch": "peddler", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(-1100, 635),
		"name": "Guild Charter", "max_rank": 1, "base_cost": 340, "prereqs": {"peddler_free_roll": 1, "ped_broker": 1},
		"per_rank": {"free_rerolls": 1.0, "reroll_discount": 0.15, "peddler_extra_weapons": 1.0, "peddler_extra_gear": 1.0},
		"text": "KEYSTONE: +1 FREE reroll per floor, -15% reroll cost, +1 extra weapon & +1 extra gear at every Peddler.",
	},
	"ks_royal_vault": {
		"branch": "peddler", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(-1229, 320),
		"name": "Royal Vault", "max_rank": 1, "base_cost": 380, "prereqs": {"peddler_smuggler": 2},
		"per_rank": {"peddler_ilvl_bonus": 2.0, "peddler_rarity_bonus": 0.35, "shop_discount": 0.12},
		"text": "KEYSTONE: +2 Peddler item level, +35% Rare stock weight & +12% shop discount (Uniques remain chest-only).",
	},
	# =========================================================================
	# PORTALS — 17 nodes
	# =========================================================================
	"portal_arena_call": {
		"branch": "portals", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-252, 14),
		"name": "Blood Gate", "max_rank": 6, "base_cost": 32, "prereqs": {},
		"per_rank": {"portal_arena_chance": 0.06},
		"text": "+6% chance for optional Blood Arena bonus portals to spawn beside exit gates per rank.",
	},
	"portal_totem_call": {
		"branch": "portals", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-248, -137),
		"name": "Totem Beacon", "max_rank": 6, "base_cost": 32, "prereqs": {},
		"per_rank": {"portal_shrine_chance": 0.06},
		"text": "+6% chance for a Risk Shrine totem to spawn beside exit portals per rank.",
	},
	"portal_bounty": {
		"branch": "portals", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-333, -64),
		"name": "Wayfarer's Tithe", "max_rank": 6, "base_cost": 35, "prereqs": {},
		"per_rank": {"portal_clear_gold_mult": 0.08},
		"text": "+8% floor clear gold per rank.",
	},
	"por_compass": {
		"branch": "portals", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-365, -165),
		"name": "Rift Dust", "max_rank": 6, "base_cost": 30, "prereqs": {},
		"per_rank": {"portal_clear_gold_mult": 0.05, "portal_shrine_chance": 0.04},
		"text": "+5% floor clear gold & +4% Risk Shrine chance per rank.",
	},
	"portal_chest_grade": {
		"branch": "portals", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-591, -52),
		"name": "Gilded Totems", "max_rank": 5, "base_cost": 70, "prereqs": {"portal_totem_call": 1},
		"per_rank": {"portal_chest_rarity": 0.08, "portal_risk_gold_mult": 0.06},
		"text": "+8% Rare gear-slide weight & +6% Risk floor gold per rank.",
	},
	"portal_arena_spoils": {
		"branch": "portals", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-539, 47),
		"name": "Gladiator's Purse", "max_rank": 5, "base_cost": 70, "prereqs": {"portal_arena_call": 1},
		"per_rank": {"portal_arena_gold_mult": 0.12},
		"text": "+12% Blood Arena bonus gold per rank.",
	},
	"portal_escalate": {
		"branch": "portals", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-512, -131),
		"name": "Rift Escalation", "max_rank": 5, "base_cost": 70, "prereqs": {"portal_totem_call": 1},
		"per_rank": {"portal_high_risk_weight": 0.18, "portal_shrine_chance": 0.025},
		"text": "+18% weight for higher Risk Shrines & +2.5% Risk Shrine spawn chance per rank.",
	},
	"portal_wayfarer": {
		"branch": "portals", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-537, -240),
		"name": "Rift Tempered", "max_rank": 5, "base_cost": 65, "prereqs": {"portal_bounty": 1, "armor_skin": 1},
		"per_rank": {"portal_risk_dr": 0.025, "portal_risk_move_mult": 0.025},
		"text": "-2.5% damage taken & +2.5% move speed on Risk Shrine or Blood Arena floors per rank.",
	},
	"por_stride": {
		"branch": "portals", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(-645, 55),
		"name": "Portal Stride", "max_rank": 5, "base_cost": 48, "prereqs": {"portal_arena_call": 1},
		"per_rank": {"portal_risk_move_mult": 0.03, "portal_arena_gold_mult": 0.05},
		"text": "+3% Risk/Arena move speed & +5% Blood Arena gold per rank.",
	},
	"por_ward": {
		"branch": "portals", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(-650, -255),
		"name": "Threshold Ward", "max_rank": 5, "base_cost": 48, "prereqs": {"por_compass": 1},
		"per_rank": {"portal_risk_dr": 0.02, "portal_clear_gold_mult": 0.06},
		"text": "-2% Risk/Arena damage taken & +6% floor clear gold per rank.",
	},
	"combo_gilded_warlord": {
		"branch": "portals", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(-783, 112),
		"name": "Plunderer's Tithe", "max_rank": 3, "base_cost": 145, "prereqs": {"peddler_appraise": 1, "portal_bounty": 1},
		"per_rank": {"currency_mult": 0.08, "sell_value_mult": 0.06, "luck": 1.0},
		"combo": true, "branches": ["peddler", "portals"],
		"text": "COMBO (Peddler + Portals): +8% gold earned, +6% sell value & +1 luck per rank.",
	},
	"portal_extra_chest": {
		"branch": "portals", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(-778, -137),
		"name": "Rift Plunder", "max_rank": 4, "base_cost": 125, "prereqs": {"portal_chest_grade": 1},
		"per_rank": {"portal_extra_chest_chance": 0.08, "portal_chest_rarity": 0.08},
		"text": "+8% chance for a bonus Gear Drop slide inside your floor chest & +8% Rare gear weight per rank.",
	},
	"por_spoils": {
		"branch": "portals", "tier": 2, "kind": "passive", "shape": "minor", "pos": Vector2(-815, -280),
		"name": "Rift Salvage", "max_rank": 5, "base_cost": 88, "prereqs": {"por_ward": 1},
		"per_rank": {"portal_risk_gold_mult": 0.06, "portal_chest_rarity": 0.05},
		"text": "+6% Risk floor gold & +5% Rare gear-slide weight per rank.",
	},
	"por_mastery": {
		"branch": "portals", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(-975, -180),
		"name": "Rift Warden", "max_rank": 4, "base_cost": 155, "prereqs": {"por_spoils": 1, "por_stride": 1},
		"per_rank": {"portal_risk_dr": 0.03, "portal_clear_gold_mult": 0.08, "portal_extra_chest_chance": 0.06},
		"text": "-3% Risk/Arena damage taken, +8% clear gold & +6% bonus Gear Drop slide chance per rank.",
	},
	"ks_blood_sovereign": {
		"branch": "portals", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(-1264, 120),
		"name": "Blood Sovereign", "max_rank": 1, "base_cost": 350, "prereqs": {"portal_arena_spoils": 2},
		"per_rank": {"portal_arena_chance": 0.40, "portal_arena_gold_mult": 0.25, "portal_risk_dr": 0.06, "portal_risk_move_mult": 0.06},
		"text": "KEYSTONE: +40% Blood Arena portal chance, +25% Blood Arena gold, -6% dmg taken & +6% move speed on juiced floors.",
	},
	"ks_rift_overlord": {
		"branch": "portals", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(-1251, -221),
		"name": "Rift Overlord", "max_rank": 1, "base_cost": 380, "prereqs": {"portal_extra_chest": 2, "por_mastery": 1},
		"per_rank": {"portal_high_risk_weight": 0.75, "portal_extra_chest_chance": 0.20, "portal_clear_gold_mult": 0.18, "portal_risk_enemy_hp": 0.15},
		"text": "KEYSTONE: +75% weight for 3x-5x Risk Shrines, +20% bonus Gear Drop slide chance, +18% clear gold, +15% juiced monster HP.",
	},
	"ks_shrine_keeper": {
		"branch": "portals", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(-1147, -545),
		"name": "Shrine Keeper", "max_rank": 1, "base_cost": 340, "prereqs": {"portal_escalate": 2},
		"per_rank": {"portal_shrine_chance": 0.45, "portal_chest_rarity": 0.22, "portal_risk_gold_mult": 0.15},
		"text": "KEYSTONE: +45% Risk Shrine spawn chance, +22% Risk gear-slide rarity weight, +15% Risk floor gold.",
	},
	# =========================================================================
	# ATTUNEMENT — 14 nodes
	# =========================================================================
	"fate_compass": {
		"branch": "attunement", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-187, -231),
		"name": "Attunement Compass", "max_rank": 5, "base_cost": 40, "prereqs": {},
		"per_rank": {"attune_flex": 0.10},
		"text": "Unlocks Practice Attunements. +10% higher odds of Fork & Combo choices per rank in Skill Chests.",
	},
	"att_clarity": {
		"branch": "attunement", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-280, -255),
		"name": "Fatespun Thread", "max_rank": 5, "base_cost": 32, "prereqs": {},
		"per_rank": {"attune_flex": 0.06, "luck": 1.0},
		"text": "+6% Fork/Combo roll odds & +1 luck per rank.",
	},
	"att_focus": {
		"branch": "attunement", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(-600, -405),
		"name": "Astral Focus", "max_rank": 5, "base_cost": 50, "prereqs": {"att_clarity": 1},
		"per_rank": {"attune_flex": 0.08, "currency_mult": 0.03},
		"text": "+8% Fork/Combo roll odds & +3% gold earned per rank.",
	},
	"att_nexus": {
		"branch": "attunement", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(-425, -605),
		"name": "Starlight Nexus", "max_rank": 4, "base_cost": 95, "prereqs": {"att_focus": 1, "fate_compass": 1},
		"per_rank": {"attune_flex": 0.10, "luck": 1.0},
		"text": "+10% Fork/Combo roll odds & +1 luck per rank.",
	},
	"attune_dual_wield": {
		"branch": "attunement", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-425, -246),
		"name": "Attune: Dual Wield", "max_rank": 5, "base_cost": 55, "prereqs": {"fate_compass": 1},
		"per_rank": {"bias_dual_wield": 1.0},
		"attune_practice": "dual_wield",
		"text": "Toggle FAVOR (+55% weight/rank) or SUPPRESS (less likely/rank) for DUAL WIELD in Skill Chests.",
	},
	"attune_marksman": {
		"branch": "attunement", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-365, -341),
		"name": "Attune: Marksman", "max_rank": 5, "base_cost": 55, "prereqs": {"fate_compass": 1},
		"per_rank": {"bias_marksman": 1.0},
		"attune_practice": "marksman",
		"text": "Toggle FAVOR (+55% weight/rank) or SUPPRESS (less likely/rank) for MARKSMAN in Skill Chests.",
	},
	"attune_assassin": {
		"branch": "attunement", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-540, -490),
		"name": "Attune: Assassin", "max_rank": 5, "base_cost": 55, "prereqs": {"fate_compass": 1},
		"per_rank": {"bias_assassin": 1.0},
		"attune_practice": "assassin",
		"text": "Toggle FAVOR (+55% weight/rank) or SUPPRESS (less likely/rank) for ASSASSIN in Skill Chests.",
	},
	"attune_martial": {
		"branch": "attunement", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-285, -419),
		"name": "Attune: Martial", "max_rank": 5, "base_cost": 55, "prereqs": {"fate_compass": 1},
		"per_rank": {"bias_martial": 1.0},
		"attune_practice": "martial",
		"text": "Toggle FAVOR (+55% weight/rank) or SUPPRESS (less likely/rank) for MARTIAL in Skill Chests.",
	},
	"attune_necromancy": {
		"branch": "attunement", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-173, -429),
		"name": "Attune: Necromancy", "max_rank": 5, "base_cost": 55, "prereqs": {"fate_compass": 1},
		"per_rank": {"bias_necromancy": 1.0},
		"attune_practice": "necromancy",
		"text": "Toggle FAVOR (+55% weight/rank) or SUPPRESS (less likely/rank) for NECROMANCY in Skill Chests.",
	},
	"attune_peddler": {
		"branch": "attunement", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-503, -347),
		"name": "Attune: Peddler", "max_rank": 5, "base_cost": 55, "prereqs": {"fate_compass": 1},
		"per_rank": {"bias_peddler": 1.0},
		"attune_practice": "peddler",
		"text": "Toggle FAVOR (+55% weight/rank) or SUPPRESS (less likely/rank) for PEDDLER in Skill Chests.",
	},
	"attune_portals": {
		"branch": "attunement", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-431, -432),
		"name": "Attune: Portals", "max_rank": 5, "base_cost": 55, "prereqs": {"fate_compass": 1},
		"per_rank": {"bias_portals": 1.0},
		"attune_practice": "portals",
		"text": "Toggle FAVOR (+55% weight/rank) or SUPPRESS (less likely/rank) for PORTALS in Skill Chests.",
	},
	"attune_pyromancy": {
		"branch": "attunement", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-351, -510),
		"name": "Attune: Pyromancy", "max_rank": 5, "base_cost": 55, "prereqs": {"fate_compass": 1},
		"per_rank": {"bias_pyromancy": 1.0},
		"attune_practice": "pyromancy",
		"text": "Toggle FAVOR (+55% weight/rank) or SUPPRESS (less likely/rank) for PYROMANCY in Skill Chests.",
	},
	"attune_vitality": {
		"branch": "attunement", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-248, -555),
		"name": "Attune: Vitality", "max_rank": 5, "base_cost": 55, "prereqs": {"fate_compass": 1},
		"per_rank": {"bias_vitality": 1.0},
		"attune_practice": "vitality",
		"text": "Toggle FAVOR (+55% weight/rank) or SUPPRESS (less likely/rank) for VITALITY in Skill Chests.",
	},
	"ks_fate_weaver": {
		"branch": "attunement", "tier": 3, "kind": "passive", "shape": "keystone", "pos": Vector2(-535, -660),
		"name": "Fate Weaver", "max_rank": 1, "base_cost": 260, "prereqs": {"fate_compass": 2, "att_nexus": 1},
		"per_rank": {"attune_amp": 1.0},
		"text": "KEYSTONE: Doubles the strength of every FAVOR and SUPPRESS Practice Attunement in Skill Chests.",
	},
}

const SECTOR_ORDER: Array[String] = ["pyromancy", "necromancy", "marksman", "assassin", "dual_wield", "martial", "vitality", "peddler", "portals", "attunement"]
const SECTOR_ANGLES := {"pyromancy": -1.570796, "necromancy": -0.942478, "marksman": -0.314159, "assassin": 0.314159, "dual_wield": 0.942478, "martial": 1.570796, "vitality": 2.199115, "peddler": 2.827433, "portals": 3.455752, "attunement": 4.084070}

const OFFER_STARTER := "starter"
const OFFER_KNOWN := "known"
const OFFER_FORK := "fork"
const OFFER_FIRST_SKILL := "first_skill"
const OFFER_BOSS_UPGRADE := "boss_upgrade"

const CHEST_STANDARD := "standard"
const CHEST_FIRST_SKILL := "first_skill"
const CHEST_BOSS_UPGRADE := "boss_upgrade"


static func has_node(id: String) -> bool:
	return NODES.has(id)


static func node_count() -> int:
	return NODES.size()


static func keystone_count() -> int:
	var n := 0
	for id: String in NODES:
		if str(NODES[id].get("shape", "")) == "keystone":
			n += 1
	return n


static func is_combo_node(id: String) -> bool:
	if not NODES.has(id):
		return false
	var node: Dictionary = NODES[id]
	if bool(node.get("combo", false)):
		return true
	var own_branch := str(node.get("branch", ""))
	var reqs: Dictionary = node.get("prereqs", {})
	for req_id: String in reqs:
		if NODES.has(req_id) and str(NODES[req_id].get("branch", "")) != own_branch:
			return true
	return false


static func node_branches(id: String) -> Array[String]:
	var out: Array[String] = []
	if not NODES.has(id):
		return out
	var node: Dictionary = NODES[id]
	if node.has("branches") and node.branches is Array:
		for b in node.branches:
			var sb := str(b)
			if not out.has(sb):
				out.append(sb)
	var own := str(node.get("branch", ""))
	if not own.is_empty() and not out.has(own):
		out.append(own)
	var reqs: Dictionary = node.get("prereqs", {})
	for req_id: String in reqs:
		if NODES.has(req_id):
			var rb := str(NODES[req_id].get("branch", ""))
			if not rb.is_empty() and not out.has(rb):
				out.append(rb)
	return out


static func cross_branch_count() -> int:
	var n := 0
	for id: String in NODES:
		if is_combo_node(id):
			n += 1
	return n


static func nodes_in_branch(branch: String) -> Array[String]:
	var out: Array[String] = []
	for id: String in NODES:
		if str(NODES[id].branch) == branch:
			out.append(id)
	out.sort_custom(func(a: String, b: String) -> bool:
		var ta := int(NODES[a].tier)
		var tb := int(NODES[b].tier)
		if ta != tb:
			return ta < tb
		return str(NODES[a].name) < str(NODES[b].name))
	return out


## Legacy gold helper kept at 0 so gold can never price or purchase skill points.
static func gold_cost(_id: String, _current_rank: int) -> int:
	return 0


static func refund_value(_id: String, _current_rank: int) -> int:
	return 0


static func dependents_of(id: String, ranks: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var cur := int(ranks.get(id, 0))
	for other_id: String in NODES:
		if int(ranks.get(other_id, 0)) <= 0:
			continue
		var reqs: Dictionary = NODES[other_id].prereqs
		if reqs.has(id) and (cur - 1) < int(reqs[id]):
			out.append(str(NODES[other_id].name))
	return out


static func can_refund(_id: String, _ranks: Dictionary, _granted: Dictionary = {}, _gear_bonus: Dictionary = {}) -> bool:
	return false


static func branch_points(branch: String, ranks: Dictionary, granted: Dictionary = {}, gear_bonus: Dictionary = {}) -> int:
	var total := 0
	for nid: String in NODES:
		var n: Dictionary = NODES[nid]
		if str(n.get("branch", "")) != branch:
			continue
		var r := int(ranks.get(nid, 0))
		if r > 0:
			total += r
		elif str(n.get("kind", "")) == "skill":
			var sk := str(n.get("skill", nid))
			if int(granted.get(sk, 0)) > 0 or int(gear_bonus.get(sk, 0)) > 0:
				total += 1
	return total


static func missing_prereqs(id: String, ranks: Dictionary, granted: Dictionary = {}, gear_bonus: Dictionary = {}) -> Array[String]:
	var out: Array[String] = []
	if not NODES.has(id):
		return out
	var node: Dictionary = NODES[id]
	var reqs: Dictionary = node.prereqs
	for req_id: String in reqs:
		var need := int(reqs[req_id])
		var req_node: Dictionary = NODES[req_id]
		var req_sk := str(req_node.get("skill", req_id))
		var have := int(ranks.get(req_id, 0)) + int(granted.get(req_sk, 0)) + int(gear_bonus.get(req_sk, 0))
		if have < need:
			out.append("%s Lv%d" % [str(req_node.name), need])
	var tier := int(node.get("tier", 0))
	var need_pts := int(TIER_BRANCH_MIN.get(tier, 0))
	if need_pts > 0:
		var have_pts := 0
		if is_combo_node(id):
			var brs := node_branches(id)
			for b: String in brs:
				have_pts += branch_points(b, ranks, granted, gear_bonus)
			if have_pts < need_pts:
				var labels: PackedStringArray = []
				for b: String in brs:
					labels.append(str(BRANCH_LABELS.get(b, b.to_upper())))
				out.append("%d/%d pts in %s" % [have_pts, need_pts, " + ".join(labels)])
		else:
			var own_br := str(node.get("branch", ""))
			have_pts = branch_points(own_br, ranks, granted, gear_bonus)
			if have_pts < need_pts:
				out.append("%d/%d pts in %s" % [have_pts, need_pts, str(BRANCH_LABELS.get(own_br, own_br.to_upper()))])
	return out


static func can_buy(id: String, ranks: Dictionary, granted: Dictionary = {}, gear_bonus: Dictionary = {}) -> bool:
	if not NODES.has(id):
		return false
	var current := int(ranks.get(id, 0))
	if current >= int(NODES[id].max_rank):
		return false
	return missing_prereqs(id, ranks, granted, gear_bonus).is_empty()


## True when a node is revealed on the player's obscured constellation (either
## invested with ranks, granted by an equipped weapon implicit, or granted via
## worn gear `+N to [Skill]`).
static func is_discovered(id: String, ranks: Dictionary, granted: Dictionary = {}, gear_bonus: Dictionary = {}) -> bool:
	if not NODES.has(id):
		return false
	if int(ranks.get(id, 0)) > 0:
		return true
	var node: Dictionary = NODES[id]
	if str(node.get("kind", "")) == "skill":
		var sk := str(node.get("skill", id))
		if int(granted.get(sk, 0)) > 0 or int(gear_bonus.get(sk, 0)) > 0:
			return true
	return false


## True when an unowned node directly borders at least one discovered node.
## Frontier nodes render as shrouded "?" silhouettes with zero leaked info.
static func is_frontier(id: String, ranks: Dictionary, granted: Dictionary = {}, gear_bonus: Dictionary = {}) -> bool:
	if not NODES.has(id) or is_discovered(id, ranks, granted, gear_bonus):
		return false
	var reqs: Dictionary = NODES[id].get("prereqs", {})
	for req_id: String in reqs:
		if is_discovered(req_id, ranks, granted, gear_bonus):
			return true
	return false


## Every active skill node currently granted or bonused by worn gear/weapons.
static func item_granted_nodes(granted: Dictionary = {}, gear_bonus: Dictionary = {}) -> Array[String]:
	var out: Array[String] = []
	for id: String in NODES:
		var node: Dictionary = NODES[id]
		if str(node.get("kind", "")) != "skill":
			continue
		var sk := str(node.get("skill", id))
		if int(granted.get(sk, 0)) > 0 or int(gear_bonus.get(sk, 0)) > 0:
			out.append(id)
	return out


## Walk prerequisites backward from every item-granted/bonused skill so any
## missing prerequisite nodes before it are unfogged at rank 0 and receive
## boosted roll odds in end-of-level Skill Chests.
## Returns: ancestor_id -> Array[String] of dependent item-granted skill names.
static func item_prereq_chain(ranks: Dictionary, granted: Dictionary = {}, gear_bonus: Dictionary = {}) -> Dictionary:
	var result: Dictionary = {}
	for tip_id: String in item_granted_nodes(granted, gear_bonus):
		var tip_name := str(NODES[tip_id].name)
		var stack: Array[String] = []
		var seen: Dictionary = {}
		for req_id: String in (NODES[tip_id].prereqs as Dictionary):
			stack.append(req_id)
		while not stack.is_empty():
			var cur_id: String = stack.pop_back()
			if seen.has(cur_id) or not NODES.has(cur_id):
				continue
			seen[cur_id] = true
			if int(ranks.get(cur_id, 0)) <= 0:
				var list: Array = result.get(cur_id, [])
				if not (tip_name in list):
					list.append(tip_name)
					result[cur_id] = list
			for next_req: String in (NODES[cur_id].prereqs as Dictionary):
				if not seen.has(next_req):
					stack.append(next_req)
	return result


static func visibility_state(id: String, ranks: Dictionary, granted: Dictionary = {}, gear_bonus: Dictionary = {}) -> String:
	if is_discovered(id, ranks, granted, gear_bonus):
		return "discovered"
	if item_prereq_chain(ranks, granted, gear_bonus).has(id):
		return "prereq"
	if is_frontier(id, ranks, granted, gear_bonus):
		return "frontier"
	return "hidden"


static func is_unfogged(id: String, ranks: Dictionary, granted: Dictionary = {}, gear_bonus: Dictionary = {}) -> bool:
	var v := visibility_state(id, ranks, granted, gear_bonus)
	return v == "discovered" or v == "prereq"


static func discovered_branches(ranks: Dictionary, granted: Dictionary = {}, gear_bonus: Dictionary = {}) -> Dictionary:
	var out := {}
	var prereqs := item_prereq_chain(ranks, granted, gear_bonus)
	for id: String in NODES:
		if is_discovered(id, ranks, granted, gear_bonus) or prereqs.has(id):
			out[str(NODES[id].branch)] = true
	return out


## Every discovered (or item-revealed prereq) node that has NO unfogged parent
## anchors directly to the central Origin sigil so nothing floats disconnected.
static func origin_roots(ranks: Dictionary, granted: Dictionary = {}, gear_bonus: Dictionary = {}) -> Array[String]:
	var roots: Array[String] = []
	var prereq_map := item_prereq_chain(ranks, granted, gear_bonus)
	var shown := {}
	for id: String in NODES:
		if is_discovered(id, ranks, granted, gear_bonus) or prereq_map.has(id):
			shown[id] = true
	for id: String in shown:
		var prereqs: Dictionary = NODES[id].prereqs
		var has_parent := false
		for req_id: String in prereqs:
			if shown.has(req_id):
				has_parent = true
				break
		if not has_parent:
			roots.append(id)
	return roots


## Organic auto-built radial constellation layout for the player's personal tree.
## Every visible node grows outward from ORIGIN (0, 0) in clean rings along branch
## directions, with zero floating gaps, zero sparse empty voids, and automatic
## prereq-chain unfogging for item-granted skills.
static func compute_organic_layout(ranks: Dictionary, granted: Dictionary = {}, gear_bonus: Dictionary = {}) -> Dictionary:
	var prereq_for := item_prereq_chain(ranks, granted, gear_bonus)
	var vis := {}
	var core_ids: Array[String] = []
	for id: String in NODES:
		if is_discovered(id, ranks, granted, gear_bonus):
			vis[id] = "discovered"
			core_ids.append(id)
		elif prereq_for.has(id):
			vis[id] = "prereq"
			core_ids.append(id)
		elif is_frontier(id, ranks, granted, gear_bonus):
			vis[id] = "frontier"
	core_ids.sort()
	var parents: Dictionary = {}
	var children: Dictionary = {}
	var edges: Array[Dictionary] = []
	for id: String in vis:
		var p_list: Array[String] = []
		for req_id: String in (NODES[id].prereqs as Dictionary):
			if vis.has(req_id) and str(vis[req_id]) != "frontier":
				p_list.append(req_id)
				var c_list: Array = children.get(req_id, [])
				c_list.append(id)
				children[req_id] = c_list
				edges.append({"from": req_id, "to": id, "to_vis": str(vis[id]), "combo": is_combo_node(id)})
		parents[id] = p_list
	var roots: Array[String] = []
	for id: String in core_ids:
		if (parents[id] as Array).is_empty():
			roots.append(id)
	# Assign ring depth via topological BFS so parents always sit closer to Origin than children.
	var depth: Dictionary = {}
	for r_id: String in roots:
		depth[r_id] = 1
	var changed := true
	var guard := 0
	while changed and guard < 12:
		changed = false
		guard += 1
		for id: String in vis:
			var p_list: Array = parents.get(id, [])
			if p_list.is_empty():
				continue
			var best := 0
			for p_id: String in p_list:
				if depth.has(p_id):
					best = maxi(best, int(depth[p_id]) + 1)
			if best > 0 and best > int(depth.get(id, 0)):
				depth[id] = best
				changed = true
	for id: String in vis:
		if not depth.has(id):
			depth[id] = 1
	# Assign initial radial angles grouped by branch so sectors fan out organically in distinct directions.
	var angles: Dictionary = {}
	var roots_by_br: Dictionary = {}
	for r_id: String in roots:
		var br := str(NODES[r_id].branch)
		var arr: Array = roots_by_br.get(br, [])
		arr.append(r_id)
		roots_by_br[br] = arr
	for br: String in roots_by_br:
		var base_ang := float(SECTOR_ANGLES.get(br, -PI * 0.5))
		var list: Array = roots_by_br[br]
		list.sort()
		var n := list.size()
		for i in n:
			var offset := (float(i) - float(n - 1) * 0.5) * 0.36
			angles[str(list[i])] = base_ang + offset
	# Propagate angles outward from Origin depth ring by depth ring.
	var max_d := 1
	for id: String in depth:
		max_d = maxi(max_d, int(depth[id]))
	for d in range(2, max_d + 1):
		var at_d: Array[String] = []
		for id: String in vis:
			if int(depth[id]) == d:
				at_d.append(id)
		at_d.sort()
		for id: String in at_d:
			var p_list: Array = parents.get(id, [])
			if p_list.is_empty():
				angles[id] = float(SECTOR_ANGLES.get(str(NODES[id].branch), -PI * 0.5))
				continue
			var vec := Vector2.ZERO
			for p_id: String in p_list:
				var pa := float(angles.get(p_id, 0.0))
				vec += Vector2(cos(pa), sin(pa))
			var base_a := vec.angle() if vec.length_squared() > 0.001 else float(SECTOR_ANGLES.get(str(NODES[id].branch), 0.0))
			if p_list.size() == 1:
				var p0 := str(p_list[0])
				var sibs: Array = children.get(p0, [])
				sibs.sort()
				var idx := sibs.find(id)
				var cnt := sibs.size()
				if idx >= 0 and cnt > 1:
					var spread := minf(0.38, 1.35 / float(cnt))
					base_a += (float(idx) - float(cnt - 1) * 0.5) * spread
			angles[id] = base_a
	# Convert (depth, angle) into compact radial world coordinates.
	var target_r: Dictionary = {}
	var positions: Dictionary = {}
	for id: String in vis:
		var d := int(depth[id])
		var rad := 195.0 + float(d - 1) * 175.0
		if str(vis[id]) == "frontier":
			rad -= 48.0
		var ang := float(angles.get(id, 0.0))
		target_r[id] = rad
		positions[id] = Vector2(cos(ang), sin(ang)) * rad
	# Deterministic repulsion + ring pull so labels never collide while staying tight and organic.
	var all_ids: Array[String] = []
	for id: String in vis:
		all_ids.append(id)
	all_ids.sort()
	for _it in 18:
		for i in all_ids.size():
			var id_a := all_ids[i]
			var pa: Vector2 = positions[id_a]
			var fa := str(vis[id_a]) == "frontier"
			for j in range(i + 1, all_ids.size()):
				var id_b := all_ids[j]
				var pb: Vector2 = positions[id_b]
				var fb := str(vis[id_b]) == "frontier"
				var min_sep := 98.0 if (fa or fb) else 136.0
				var diff := pb - pa
				var dist := diff.length()
				if dist < min_sep:
					var push_dir := diff / dist if dist > 0.01 else Vector2(cos(float(i + j)), sin(float(i + j)))
					var shift := push_dir * (min_sep - dist) * 0.5
					pa -= shift
					pb += shift
					positions[id_b] = pb
			positions[id_a] = pa
		for id: String in all_ids:
			var p: Vector2 = positions[id]
			var len := p.length()
			if len > 1.0:
				var want := float(target_r[id])
				positions[id] = p.normalized() * lerpf(len, want, 0.24)
			else:
				positions[id] = Vector2(0.0, -float(target_r[id]))
	return {
		"vis": vis,
		"positions": positions,
		"edges": edges,
		"roots": roots,
		"prereq_for": prereq_for,
		"depth": depth,
	}


const SHIELD_ONLY_STATS := [
	"passive_block_chance", "shield_damage_mult", "shield_thorns",
	"block_heal_flat", "trigger_shield_ricochet_on_block",
]

const BONUS_STAT_META := {
	"max_hp_flat": {"label": "max life", "flat": true},
	"max_hp_mult": {"label": "max life"},
	"damage_taken_flat": {"label": "incoming dmg/hit", "flat": true},
	"damage_taken_mult": {"label": "damage taken"},
	"stamina": {"label": "max stamina", "flat": true},
	"max_stamina_mult": {"label": "max stamina"},
	"stamina_regen": {"label": "stamina recovery"},
	"stamina_on_kill": {"label": "stamina on kill", "flat": true},
	"flat_heal_on_kill": {"label": "life on kill", "flat": true},
	"move_mult": {"label": "move speed"},
	"dodge_chance": {"label": "dodge chance"},
	"air_jumps": {"label": "air jump", "flat": true},
	"currency_mult": {"label": "gold earned"},
	"luck": {"label": "luck", "flat": true},
	"chest_chance": {"label": "extra chest chance"},
	"power": {"label": "base damage", "flat": true},
	"attack_mult": {"label": "attack speed"},
	"crit_chance": {"label": "crit chance"},
	"crit_mult_flat": {"label": "crit damage"},
	"damage_mult": {"label": "damage"},
	"damage_moving": {"label": "damage while moving"},
	"damage_fresh": {"label": "damage at 75%+ stamina"},
	"damage_wounded": {"label": "damage below half life"},
	"damage_on_kill": {"label": "damage after kill"},
	"damage_far_mult": {"label": "far-range damage"},
	"damage_close_mult": {"label": "close-range damage"},
	"damage_planted_mult": {"label": "damage while standing"},
	"bow_draw_mult": {"label": "bow draw speed"},
	"projectile_speed_mult": {"label": "projectile speed"},
	"split_shots": {"label": "extra arrow", "flat": true},
	"pierce": {"label": "pierce", "flat": true},
	"ricochet": {"label": "ricochet", "flat": true},
	"ability_radius": {"label": "AoE radius"},
	"dot_damage_mult": {"label": "burn/bleed/DoT dmg"},
	"melee_reach": {"label": "melee reach (m)", "scale": true},
	"knockback_mult": {"label": "knockback"},
	"skill_cd_mult": {"label": "skill & spell cooldown"},
	"fire_damage_mult": {"label": "fire damage"},
	"spell_damage_mult": {"label": "spell damage"},
	"melee_damage_mult": {"label": "melee damage"},
	"arrow_damage_mult": {"label": "projectile damage"},
	"cast_speed_mult": {"label": "cooldown reduction"},
	"extra_attack_chance": {"label": "extra swing/shot"},
	"minion_damage_mult": {"label": "minion damage"},
	"minion_duration_mult": {"label": "minion duration"},
	"minion_life_mult": {"label": "minion life"},
	"melee_splash_pct": {"label": "melee cleave splash"},
	"offhand_damage_mult": {"label": "off-hand damage"},
	"passive_block_chance": {"label": "passive block (shield)"},
	"shield_thorns": {"label": "block thorns (shield)", "flat": true},
	"block_heal_flat": {"label": "life on block (shield)", "flat": true},
	"shield_damage_mult": {"label": "damage (shield)"},
	"trigger_shield_ricochet_on_block": {"label": "Shield Ricochet on block (shield)"},
	"shop_discount": {"label": "Peddler discount"},
	"forge_discount": {"label": "Forge discount"},
	"reroll_discount": {"label": "reroll discount"},
	"sell_value_mult": {"label": "sell value"},
	"peddler_extra_gear": {"label": "Peddler gear slot", "flat": true},
	"peddler_extra_weapons": {"label": "Peddler weapon slot", "flat": true},
	"peddler_rarity_bonus": {"label": "Peddler rarity bonus"},
	"peddler_ilvl_bonus": {"label": "Peddler item level", "flat": true},
	"peddler_unique_chance": {"label": "Peddler Unique chance"},
	"peddler_free_rerolls": {"label": "free reroll/floor", "flat": true},
	"thorns_flat": {"label": "thorns reflected", "flat": true},
	"stagger_resist": {"label": "stagger resistance"},
	"standing_regen": {"label": "life/s standing still", "scale": true},
	"gold_on_kill_flat": {"label": "gold on elite kill", "flat": true},
	"portal_shrine_chance": {"label": "Risk Shrine spawn chance"},
	"portal_arena_chance": {"label": "Blood Arena portal chance"},
	"portal_clear_gold_mult": {"label": "floor clear gold"},
	"portal_chest_rarity": {"label": "Risk Chest rarity upgrade"},
	"portal_risk_gold_mult": {"label": "Risk floor gold"},
	"portal_arena_gold_mult": {"label": "Blood Arena gold"},
	"portal_high_risk_weight": {"label": "3x-5x Risk weight"},
	"portal_risk_dr": {"label": "Risk/Arena damage taken"},
	"portal_risk_move_mult": {"label": "Risk/Arena move speed"},
	"portal_extra_chest_chance": {"label": "bonus clear chest chance"},
	"portal_risk_enemy_hp": {"label": "juiced enemy HP"},
	"attune_flex": {"label": "Fork/Combo roll odds"},
}


static func _fmt_bonus_val(key: String, val: float) -> String:
	var row: Dictionary = BONUS_STAT_META.get(key, {})
	if bool(row.get("scale", false)):
		return "%+.2f" % val
	if bool(row.get("flat", false)):
		return "%+d" % roundi(val)
	return "%+d%%" % roundi(val * 100.0)


## Exact stat-by-stat transition preview shown on Skill Chest cards and the Tree Viewer inspector.
static func rank_bonus_summary(id: String, current_rank: int, ranks: Dictionary = {}, practice_bias: Dictionary = {}) -> PackedStringArray:
	var out := PackedStringArray()
	if not NODES.has(id):
		return out
	var node: Dictionary = NODES[id]
	var max_r := int(node.get("max_rank", 1))
	var next_r := mini(max_r, current_rank + 1)
	if node.has("attune_practice"):
		var ap := str(node.attune_practice)
		var amp := 2.0 if int(ranks.get("ks_fate_weaver", 0)) > 0 else 1.0
		var fav_cur := clampf(1.0 + 0.55 * float(current_rank) * amp, 0.08, 8.0) if current_rank > 0 else 1.0
		var fav_nxt := clampf(1.0 + 0.55 * float(next_r) * amp, 0.08, 8.0)
		var sup_cur := clampf(1.0 / (1.0 + 0.75 * float(current_rank) * amp), 0.08, 8.0) if current_rank > 0 else 1.0
		var sup_nxt := clampf(1.0 / (1.0 + 0.75 * float(next_r) * amp), 0.08, 8.0)
		if current_rank <= 0:
			out.append("Favor %s: %.2f× roll weight" % [ap.capitalize(), fav_nxt])
			out.append("Suppress %s: %.2f× roll weight" % [ap.capitalize(), sup_nxt])
		else:
			out.append("Favor: %.2f× → %.2f×" % [fav_cur, fav_nxt])
			out.append("Suppress: %.2f× → %.2f×" % [sup_cur, sup_nxt])
		return out
	if str(node.get("kind", "")) == "skill":
		var sk := str(node.get("skill", id))
		if current_rank <= 0:
			var cd1 := Skills.cooldown(sk, 1)
			if cd1 > 0.0:
				out.append("Unlocks active skill · CD %.2fs" % cd1)
		else:
			var cd_cur := Skills.cooldown(sk, current_rank)
			var cd_nxt := Skills.cooldown(sk, next_r)
			if cd_cur > 0.0 and absf(cd_cur - cd_nxt) >= 0.01:
				out.append("Cooldown: %.2fs → %.2fs" % [cd_cur, cd_nxt])
		var g := Skills.growth(sk)
		if not g.is_empty():
			out.append("Upgrade: %s" % g)
		return out
	var per: Dictionary = node.get("per_rank", {})
	for key_v in per:
		var key := str(key_v)
		var step := float(per[key])
		var row: Dictionary = BONUS_STAT_META.get(key, {})
		var lbl := str(row.get("label", key.replace("_", " ")))
		if key in ["minion_immolation", "liar_growth", "screaming_meatball", "a10_warthog", "mace_knockback_build", "dual_wield_unlock"]:
			continue
		if current_rank <= 0 or next_r <= current_rank:
			out.append("%s %s" % [_fmt_bonus_val(key, step * float(maxi(1, current_rank if current_rank > 0 else 1))), lbl])
		else:
			var cur_val := step * float(current_rank)
			var nxt_val := step * float(next_r)
			out.append("%s → %s %s (%s)" % [
				_fmt_bonus_val(key, cur_val),
				_fmt_bonus_val(key, nxt_val),
				lbl,
				_fmt_bonus_val(key, step),
			])
	return out


## True when a bonus Skill Point (from bosses, gear, or skipping a chest) may be
## spent directly on `id` inside the Tree Viewer: only ALREADY discovered,
## non-maxed nodes may be ranked up so players cannot bypass chest RNG.
static func can_spend_point(id: String, ranks: Dictionary, granted: Dictionary = {}, gear_bonus: Dictionary = {}) -> bool:
	if not NODES.has(id):
		return false
	if not is_discovered(id, ranks, granted, gear_bonus):
		return false
	return int(ranks.get(id, 0)) < int(NODES[id].max_rank)


## Count how many nodes in the entire tree are currently discovered.
static func discovered_count(ranks: Dictionary, granted: Dictionary = {}, gear_bonus: Dictionary = {}) -> int:
	var n := 0
	for id: String in NODES:
		if is_discovered(id, ranks, granted, gear_bonus):
			n += 1
	return n


## Multiplier applied to a node's Skill Chest roll weight based on the player's
## ATTUNEMENT constellation ranks and Favor (+1) / Neutral (0) / Suppress (-1) toggles.
static func practice_weight_mult(id: String, ranks: Dictionary, practice_bias: Dictionary = {}) -> float:
	if not NODES.has(id):
		return 1.0
	var own_br := str(NODES[id].branch)
	if own_br == "attunement":
		return 1.0
	var amp := 2.0 if int(ranks.get("ks_fate_weaver", 0)) > 0 else 1.0
	var mult := 1.0
	for br: String in node_branches(id):
		if br == "attunement":
			continue
		var att_id := "attune_" + br
		var rk := int(ranks.get(att_id, 0))
		if rk <= 0:
			continue
		var dir := int(practice_bias.get(br, 1))
		if dir > 0:
			mult *= 1.0 + 0.55 * float(rk) * amp
		elif dir < 0:
			mult /= 1.0 + 0.75 * float(rk) * amp
	return clampf(mult, 0.08, 8.0)


static func practice_bias_label(practice: String, ranks: Dictionary, practice_bias: Dictionary = {}) -> String:
	var att_id := "attune_" + practice
	var rk := int(ranks.get(att_id, 0))
	if rk <= 0:
		return "LOCKED (1.00×)"
	var dir := int(practice_bias.get(practice, 1))
	var amp := 2.0 if int(ranks.get("ks_fate_weaver", 0)) > 0 else 1.0
	if dir > 0:
		return "FAVOR (%.2f×)" % clampf(1.0 + 0.55 * float(rk) * amp, 0.08, 8.0)
	if dir < 0:
		return "SUPPRESS (%.2f×)" % clampf(1.0 / (1.0 + 0.75 * float(rk) * amp), 0.08, 8.0)
	return "NEUTRAL (1.00×)"


## Weighted pick from an Array of Dictionaries containing `"weight"`.
static func _weighted_pick(rng: RandomNumberGenerator, entries: Array[Dictionary]) -> Dictionary:
	if entries.is_empty():
		return {}
	var total := 0.0
	for e in entries:
		total += maxf(0.01, float(e.get("weight", 1.0)))
	var roll := rng.randf_range(0.0, total)
	for e in entries:
		roll -= maxf(0.01, float(e.get("weight", 1.0)))
		if roll <= 0.0:
			return e
	return entries[entries.size() - 1]


## Starter/held weapon directional bias: players start in a general direction
## (Staff -> Caster trees, Sword/Melee -> Melee trees, Bow -> Bow/Marksman tree)
## while every other constellation stays in the RNG pool for organic builds.
static func weapon_bias_branches(weapon_id: String) -> Array[String]:
	if weapon_id.is_empty():
		return []
	if weapon_id.begins_with("staff_"):
		return ["pyromancy", "necromancy"]
	if weapon_id.begins_with("bow_") or weapon_id.begins_with("xbow_"):
		return ["marksman"]
	if weapon_id.begins_with("dagger_"):
		return ["assassin", "dual_wield"]
	if weapon_id.begins_with("sword_") or weapon_id.begins_with("mace_") or weapon_id.begins_with("axe_") \
			or weapon_id.begins_with("hatchet_") \
			or weapon_id.begins_with("throwing_") or weapon_id.begins_with("javelin_") \
			or weapon_id in ["club_makeshift", "branch_heavy"]:
		return ["martial", "dual_wield"]
	return []


static func weapon_bias_mult(id: String, weapon_id: String) -> float:
	if weapon_id.is_empty() or not NODES.has(id):
		return 1.0
	var fav := weapon_bias_branches(weapon_id)
	if fav.is_empty():
		return 1.0
	var own := str(NODES[id].branch)
	if own in fav:
		return 3.0 if fav.size() == 1 else 2.6
	for br: String in node_branches(id):
		if br in fav:
			return 2.0
	return 1.0


## Floor 1 First Chest: guarantees all 3 choices are immediately usable active
## skills (`kind == "skill"`, prereqs met), strongly biased toward the player's
## starting weapon direction while still tempting them with an exciting wild pick.
static func roll_first_chest_offers(rng: RandomNumberGenerator, ranks: Dictionary,
		granted: Dictionary = {}, gear_bonus: Dictionary = {}, weapon_id: String = "",
		practice_bias: Dictionary = {}) -> Array[Dictionary]:
	var offers: Array[Dictionary] = []
	var used := {}
	var fav := weapon_bias_branches(weapon_id)
	var on_dir: Array[Dictionary] = []
	var wild: Array[Dictionary] = []
	for id: String in NODES:
		var node: Dictionary = NODES[id]
		if str(node.get("kind", "")) != "skill":
			continue
		if int(ranks.get(id, 0)) > 0 or is_discovered(id, ranks, granted, gear_bonus):
			continue
		if not missing_prereqs(id, ranks, granted, gear_bonus).is_empty():
			continue
		var pw := practice_weight_mult(id, ranks, practice_bias)
		var br := str(node.branch)
		if br in fav:
			on_dir.append({"id": id, "weight": pw})
		else:
			wild.append({"id": id, "weight": pw})
	# Slot 0: guaranteed usable active skill in the player's chosen weapon direction (when available).
	var p0 := _weighted_pick(rng, on_dir if not on_dir.is_empty() else wild)
	if not p0.is_empty():
		var id0 := str(p0.id)
		used[id0] = true
		var br0 := str(NODES[id0].branch)
		offers.append({
			"id": id0,
			"slot_kind": OFFER_FIRST_SKILL,
			"tag": "FIRST SKILL  ·  %s" % str(BRANCH_LABELS.get(br0, br0.to_upper())),
		})
	# Slot 1: strongly favors a second on-direction active skill (3.5x), with slight wild chance.
	var pool1: Array[Dictionary] = []
	for e in on_dir:
		if not used.has(str(e.id)):
			pool1.append({"id": e.id, "weight": float(e.weight) * 3.5})
	for e in wild:
		if not used.has(str(e.id)):
			pool1.append({"id": e.id, "weight": float(e.weight)})
	var p1 := _weighted_pick(rng, pool1)
	if not p1.is_empty():
		var id1 := str(p1.id)
		used[id1] = true
		var br1 := str(NODES[id1].branch)
		offers.append({
			"id": id1,
			"slot_kind": OFFER_FIRST_SKILL,
			"tag": "FIRST SKILL  ·  %s" % str(BRANCH_LABELS.get(br1, br1.to_upper())),
		})
	# Slot 2: wild active skill pick (encourages unexpected hybrid runs!) or remaining on-dir skill.
	var pool2: Array[Dictionary] = []
	for e in wild:
		if not used.has(str(e.id)):
			pool2.append({"id": e.id, "weight": float(e.weight) * 2.2})
	for e in on_dir:
		if not used.has(str(e.id)):
			pool2.append({"id": e.id, "weight": float(e.weight)})
	var p2 := _weighted_pick(rng, pool2)
	if not p2.is_empty():
		var id2 := str(p2.id)
		used[id2] = true
		var br2 := str(NODES[id2].branch)
		offers.append({
			"id": id2,
			"slot_kind": OFFER_FIRST_SKILL,
			"tag": "WILD SKILL  ·  %s" % str(BRANCH_LABELS.get(br2, br2.to_upper())) if not (br2 in fav) else "FIRST SKILL  ·  %s" % str(BRANCH_LABELS.get(br2, br2.to_upper())),
		})
	if offers.size() < 3:
		var extra := roll_skill_chest_offers(rng, ranks, granted, gear_bonus, weapon_id, practice_bias, CHEST_STANDARD)
		for row in extra:
			if offers.size() >= 3:
				break
			if not used.has(str(row.id)):
				used[str(row.id)] = true
				offers.append(row)
	return offers


## Extra Boss Ascension Chest: all 3 choices try to be NEXT-TIER upgrades
## (advancing into higher tiers T1->T2->T3->T4 Keystones & cross-branch Combos,
## falling back to highest-tier known upgrades only if fewer than 3 next-tier unlocks exist).
static func roll_boss_upgrade_offers(rng: RandomNumberGenerator, ranks: Dictionary,
		granted: Dictionary = {}, gear_bonus: Dictionary = {}, weapon_id: String = "",
		practice_bias: Dictionary = {}) -> Array[Dictionary]:
	var offers: Array[Dictionary] = []
	var used := {}
	var prereq_targets := item_prereq_chain(ranks, granted, gear_bonus)
	var branch_top_tier := {}
	for id: String in NODES:
		if is_discovered(id, ranks, granted, gear_bonus):
			var br := str(NODES[id].branch)
			branch_top_tier[br] = maxi(int(branch_top_tier.get(br, -1)), int(NODES[id].tier))

	# Priority 1: Unowned next-tier nodes (tier >= 1) with met prereqs.
	var next_tier_pool: Array[Dictionary] = []
	for id: String in NODES:
		var node: Dictionary = NODES[id]
		var t := int(node.tier)
		if t < 1:
			continue
		if int(ranks.get(id, 0)) > 0 or is_discovered(id, ranks, granted, gear_bonus):
			continue
		if not missing_prereqs(id, ranks, granted, gear_bonus).is_empty():
			continue
		var br := str(node.branch)
		var top_t := int(branch_top_tier.get(br, -1))
		var w := (1.0 + 0.65 * float(t)) * practice_weight_mult(id, ranks, practice_bias) * weapon_bias_mult(id, weapon_id)
		if top_t >= 0 and t >= top_t + 1:
			w *= 4.0 # Directly promotes a discovered branch to the next tier!
		elif not (node.prereqs as Dictionary).is_empty():
			w *= 2.2
		if str(node.shape) == "keystone":
			w *= 2.8
		elif str(node.kind) == "skill":
			w *= 1.65
		if is_combo_node(id):
			w *= 2.4
		if prereq_targets.has(id):
			w *= 5.0
		next_tier_pool.append({"id": id, "weight": w})

	while offers.size() < 3 and not next_tier_pool.is_empty():
		var pick := _weighted_pick(rng, next_tier_pool)
		var pid := str(pick.id)
		next_tier_pool = next_tier_pool.filter(func(e): return str(e.id) != pid)
		used[pid] = true
		var node: Dictionary = NODES[pid]
		var br := str(node.branch)
		var b_lbl := str(BRANCH_LABELS.get(br, br.to_upper()))
		var tag: String
		if str(node.shape) == "keystone":
			tag = "KEYSTONE ASCENSION  ·  %s" % b_lbl
		elif is_combo_node(pid):
			tag = "COMBO ASCENSION  ·  %s" % " + ".join(node_branches(pid).map(func(b): return str(BRANCH_LABELS.get(b, b.to_upper()))))
		else:
			tag = "TIER %d ASCENSION  ·  %s" % [int(node.tier), b_lbl]
		offers.append({
			"id": pid,
			"slot_kind": OFFER_BOSS_UPGRADE,
			"prereq_for": prereq_targets.get(pid, []),
			"tag": tag,
		})

	# Priority 2 fallback (if < 3 next-tier unlocks exist): highest-tier known upgrades,
	# then any remaining buyable node.
	if offers.size() < 3:
		var fallback: Array[Dictionary] = []
		for id: String in NODES:
			if used.has(id) or not can_buy(id, ranks, granted, gear_bonus):
				continue
			var node: Dictionary = NODES[id]
			var t := int(node.tier)
			var known := int(ranks.get(id, 0)) > 0 or is_discovered(id, ranks, granted, gear_bonus)
			var w := (2.2 if known else 1.0) * (1.0 + 0.55 * float(t)) * practice_weight_mult(id, ranks, practice_bias) * weapon_bias_mult(id, weapon_id)
			if str(node.kind) == "skill":
				w *= 1.5
			fallback.append({"id": id, "weight": w})
		while offers.size() < 3 and not fallback.is_empty():
			var pf := _weighted_pick(rng, fallback)
			var fid := str(pf.id)
			fallback = fallback.filter(func(e): return str(e.id) != fid)
			used[fid] = true
			var node: Dictionary = NODES[fid]
			var br := str(node.branch)
			offers.append({
				"id": fid,
				"slot_kind": OFFER_BOSS_UPGRADE,
				"tag": "TIER %d UPGRADE  ·  %s" % [int(node.tier), str(BRANCH_LABELS.get(br, br.to_upper()))],
			})
	return offers


## Roll the 3 RNG options shown in the end-of-level Skill Chest:
##   - `CHEST_FIRST_SKILL`: 3 usable active skills (Floor 1 guarantee)
##   - `CHEST_BOSS_UPGRADE`: 3 next-tier ascension upgrades (extra Boss box)
##   - `CHEST_STANDARD`:
##       0) Starter node on a random skill constellation (prefers undiscovered sectors)
##       1) Already known (but not maxed) node to rank up
##       2) A new tree/fork (unowned T1-T4 node with met prereqs; boosts combo nodes!)
## Always returns distinct node IDs whenever >= 3 valid candidates exist.
static func roll_skill_chest_offers(rng: RandomNumberGenerator, ranks: Dictionary,
		granted: Dictionary = {}, gear_bonus: Dictionary = {}, weapon_id: String = "",
		practice_bias: Dictionary = {}, chest_mode: String = CHEST_STANDARD) -> Array[Dictionary]:
	if chest_mode == CHEST_FIRST_SKILL:
		return roll_first_chest_offers(rng, ranks, granted, gear_bonus, weapon_id, practice_bias)
	if chest_mode == CHEST_BOSS_UPGRADE:
		return roll_boss_upgrade_offers(rng, ranks, granted, gear_bonus, weapon_id, practice_bias)
	var offers: Array[Dictionary] = []
	var used := {}
	var known_branches := discovered_branches(ranks, granted, gear_bonus)
	var prereq_targets := item_prereq_chain(ranks, granted, gear_bonus)

	# --- Option 0: Starter node on a random skill tree (strongly favors weapon direction & item prereqs) ---
	var s_unexplored: Array[Dictionary] = []
	var s_unowned: Array[Dictionary] = []
	var s_any: Array[Dictionary] = []
	for id: String in NODES:
		var node: Dictionary = NODES[id]
		if int(node.tier) != 0 or not (node.prereqs as Dictionary).is_empty():
			continue
		var r := int(ranks.get(id, 0))
		if r >= int(node.max_rank):
			continue
		var b := str(node.branch)
		var prereq_boost := 5.0 if prereq_targets.has(id) else 1.0
		var entry := {"id": id, "weight": practice_weight_mult(id, ranks, practice_bias) * weapon_bias_mult(id, weapon_id) * prereq_boost}
		s_any.append(entry)
		if r == 0 and not is_discovered(id, ranks, granted, gear_bonus):
			s_unowned.append(entry)
			if not known_branches.has(b) or prereq_targets.has(id):
				s_unexplored.append(entry)
	var pick0 := _weighted_pick(rng, s_unexplored if not s_unexplored.is_empty() else (s_unowned if not s_unowned.is_empty() else s_any))
	if not pick0.is_empty():
		var id0 := str(pick0.id)
		used[id0] = true
		var br0 := str(NODES[id0].branch)
		var tag0 := "PREREQ FOR %s  ·  %s" % [str((prereq_targets[id0] as Array)[0]).to_upper(), str(BRANCH_LABELS.get(br0, br0.to_upper()))] \
			if prereq_targets.has(id0) else "RANDOM STARTER  ·  %s" % str(BRANCH_LABELS.get(br0, br0.to_upper()))
		offers.append({
			"id": id0,
			"slot_kind": OFFER_STARTER,
			"prereq_for": prereq_targets.get(id0, []),
			"tag": tag0,
		})

	# --- Option 1: Already known (but not maxed) node ---
	var k_paid: Array[Dictionary] = []
	var k_granted: Array[Dictionary] = []
	for id: String in NODES:
		if used.has(id):
			continue
		var node: Dictionary = NODES[id]
		var r := int(ranks.get(id, 0))
		if r >= int(node.max_rank):
			continue
		if r > 0:
			var w := 1.0
			if is_combo_node(id):
				w = 1.35
			elif str(node.kind) == "skill":
				w = 1.25
			k_paid.append({"id": id, "weight": w * practice_weight_mult(id, ranks, practice_bias) * weapon_bias_mult(id, weapon_id)})
		elif is_discovered(id, ranks, granted, gear_bonus) and missing_prereqs(id, ranks, granted, gear_bonus).is_empty():
			k_granted.append({"id": id, "weight": 1.25 * practice_weight_mult(id, ranks, practice_bias) * weapon_bias_mult(id, weapon_id)})
	var pick1 := _weighted_pick(rng, k_paid if not k_paid.is_empty() else k_granted)
	if not pick1.is_empty():
		var id1 := str(pick1.id)
		used[id1] = true
		var br1 := str(NODES[id1].branch)
		offers.append({
			"id": id1,
			"slot_kind": OFFER_KNOWN,
			"tag": "KNOWN UPGRADE  ·  %s" % str(BRANCH_LABELS.get(br1, br1.to_upper())),
		})
	else:
		# Fallback (no owned ranks yet): offer a distinct starter favoring weapon direction.
		var fb_starters: Array[Dictionary] = []
		for id: String in NODES:
			if used.has(id):
				continue
			var node: Dictionary = NODES[id]
			if int(node.tier) != 0 or not (node.prereqs as Dictionary).is_empty():
				continue
			if int(ranks.get(id, 0)) >= int(node.max_rank):
				continue
			var prereq_fb := 5.0 if prereq_targets.has(id) else 1.0
			var w := weapon_bias_mult(id, weapon_id) * practice_weight_mult(id, ranks, practice_bias) * prereq_fb
			fb_starters.append({"id": id, "weight": w})
		var pfb := _weighted_pick(rng, fb_starters)
		if not pfb.is_empty():
			var id1f := str(pfb.id)
			used[id1f] = true
			var br1f := str(NODES[id1f].branch)
			offers.append({
				"id": id1f,
				"slot_kind": OFFER_STARTER,
				"tag": "STARTER  ·  %s" % str(BRANCH_LABELS.get(br1f, br1f.to_upper())),
			})

	# --- Option 2: A new tree/fork (unowned T1-T4 node with met prereqs, boosting combo unlocks!) ---
	var f_combo: Array[Dictionary] = []
	var f_deep: Array[Dictionary] = []
	var f_tier1: Array[Dictionary] = []
	for id: String in NODES:
		if used.has(id):
			continue
		var node: Dictionary = NODES[id]
		if int(node.tier) < 1:
			continue
		if int(ranks.get(id, 0)) > 0 or is_discovered(id, ranks, granted, gear_bonus):
			continue
		if not missing_prereqs(id, ranks, granted, gear_bonus).is_empty():
			continue
		var t := int(node.tier)
		var compass_mult := 1.0 + 0.10 * float(int(ranks.get("fate_compass", 0)))
		var prereq_f := 5.0 if prereq_targets.has(id) else 1.0
		var w := (1.0 + 0.08 * float(t)) * practice_weight_mult(id, ranks, practice_bias) * weapon_bias_mult(id, weapon_id) * compass_mult * prereq_f
		if str(node.shape) == "keystone":
			w *= 2.4
		elif str(node.kind) == "skill":
			w *= 1.15
		if is_combo_node(id):
			f_combo.append({"id": id, "weight": w * 1.15})
		elif not (node.prereqs as Dictionary).is_empty() or prereq_targets.has(id):
			f_deep.append({"id": id, "weight": w})
		else:
			f_tier1.append({"id": id, "weight": w})
	var fork_pool: Array[Dictionary] = []
	fork_pool.append_array(f_combo)
	fork_pool.append_array(f_deep)
	if fork_pool.is_empty() or (f_deep.size() + f_combo.size() < 2 and not f_tier1.is_empty()):
		fork_pool.append_array(f_tier1)
	var pick2 := _weighted_pick(rng, fork_pool)
	if not pick2.is_empty():
		var id2 := str(pick2.id)
		used[id2] = true
		var br2 := str(NODES[id2].branch)
		var tag2 := "PREREQ FOR %s  ·  %s" % [str((prereq_targets[id2] as Array)[0]).to_upper(), str(BRANCH_LABELS.get(br2, br2.to_upper()))] \
			if prereq_targets.has(id2) \
			else ("COMBO FORK  ·  %s" % " + ".join(node_branches(id2).map(func(b): return str(BRANCH_LABELS.get(b, b.to_upper())))) \
				if is_combo_node(id2) else "NEW FORK  ·  %s" % str(BRANCH_LABELS.get(br2, br2.to_upper())))
		offers.append({
			"id": id2,
			"slot_kind": OFFER_FORK,
			"prereq_for": prereq_targets.get(id2, []),
			"tag": tag2,
		})

	# Final guarantee: top up to 3 distinct valid options if any slot ran dry late-run.
	if offers.size() < 3:
		var leftovers: Array[Dictionary] = []
		for id: String in NODES:
			if used.has(id):
				continue
			if can_buy(id, ranks, granted, gear_bonus):
				var w := (1.5 if int(ranks.get(id, 0)) > 0 else 1.0) * practice_weight_mult(id, ranks, practice_bias) * weapon_bias_mult(id, weapon_id)
				leftovers.append({"id": id, "weight": w})
		while offers.size() < 3 and not leftovers.is_empty():
			var pl := _weighted_pick(rng, leftovers)
			var lid := str(pl.id)
			leftovers = leftovers.filter(func(e): return str(e.id) != lid)
			used[lid] = true
			var lbr := str(NODES[lid].branch)
			var skind := OFFER_KNOWN if int(ranks.get(lid, 0)) > 0 else (OFFER_STARTER if int(NODES[lid].tier) == 0 else OFFER_FORK)
			offers.append({
				"id": lid,
				"slot_kind": skind,
				"tag": "%s  ·  %s" % ["KNOWN UPGRADE" if skind == OFFER_KNOWN else ("RANDOM STARTER" if skind == OFFER_STARTER else "NEW FORK"), str(BRANCH_LABELS.get(lbr, lbr.to_upper()))],
			})
	return offers


static func effective_skill_rank(skill_id: String, ranks: Dictionary, granted: Dictionary = {}, gear_bonus: Dictionary = {}) -> int:
	var base := int(ranks.get(skill_id, 0))
	var free := int(granted.get(skill_id, 0))
	var spec_bonus := int(gear_bonus.get(skill_id, 0))
	if base <= 0 and free <= 0 and spec_bonus <= 0:
		return 0
	var total := (maxi(base, free) if base == 0 else base + free) + spec_bonus
	var all_plus := int(gear_bonus.get("all_skills", 0))
	return clampi(total + all_plus, 1, Skills.MAX_LEVEL + 8)


static func is_skill_unlocked(skill_id: String, ranks: Dictionary, granted: Dictionary = {}, gear_bonus: Dictionary = {}) -> bool:
	return int(ranks.get(skill_id, 0)) > 0 or int(granted.get(skill_id, 0)) > 0 or int(gear_bonus.get(skill_id, 0)) > 0


static func stat_totals(ranks: Dictionary) -> Dictionary:
	var out := {}
	for id: String in ranks:
		var node: Dictionary = NODES.get(id, {})
		if node.is_empty() or str(node.kind) != "passive":
			continue
		var rank := int(ranks[id])
		if rank <= 0:
			continue
		var per: Dictionary = node.get("per_rank", {})
		for stat_key: String in per:
			out[stat_key] = float(out.get(stat_key, 0.0)) + float(per[stat_key]) * float(rank)
	return out


static func weapon_implicit(weapon_id: String) -> Dictionary:
	return WEAPON_IMPLICITS.get(weapon_id, {})


static func weapon_grants(weapon_id: String) -> Dictionary:
	var row: Dictionary = WEAPON_IMPLICITS.get(weapon_id, {})
	return (row.get("grants", {}) as Dictionary).duplicate()


static func weapon_default_rmb(weapon_id: String) -> String:
	if AbilityRules.STARTER_BY_ITEM.has(weapon_id):
		return str(AbilityRules.STARTER_BY_ITEM[weapon_id])
	var row: Dictionary = WEAPON_IMPLICITS.get(weapon_id, {})
	return str(row.get("default_rmb", ""))


static func weapon_default_f(weapon_id: String) -> String:
	var row: Dictionary = WEAPON_IMPLICITS.get(weapon_id, {})
	return str(row.get("default_f", ""))


## Natural constellation for the weapon currently held in the player's hands.
static func branch_for_weapon(weapon_id: String) -> String:
	match weapon_id:
		"staff_fire":
			return "pyromancy"
		"staff_bone":
			return "necromancy"
		"bow_twig", "bow_short", "bow_recurve", "bow_long", "xbow_heavy", "xbow_auto":
			return "marksman"
		"dagger_ironwood", "dagger_iron", "dagger_throwing":
			return "assassin"
		"sword_makeshift", "sword_short", "sword_arming", "sword_great", \
				"mace_iron", "mace_maul", \
				"hatchet_makeshift", "axe_makeshift", "throwing_axe", "javelin_iron", \
				"club_makeshift", "branch_heavy":
			return "martial"
	if weapon_id.begins_with("staff_"):
		return "pyromancy"
	if weapon_id.begins_with("bow_") or weapon_id.begins_with("xbow_"):
		return "marksman"
	if weapon_id.begins_with("dagger_"):
		return "assassin"
	if weapon_id.begins_with("sword_") or weapon_id.begins_with("mace_") or weapon_id.begins_with("axe_") or weapon_id.begins_with("hatchet_") \
			or weapon_id.begins_with("throwing_") or weapon_id.begins_with("javelin_"):
		return "martial"
	return "vitality"


## Default highlighted node for `weapon_id`.
static func default_node_for_weapon(weapon_id: String) -> String:
	match branch_for_weapon(weapon_id):
		"pyromancy": return "fireball"
		"necromancy": return "bone_spear"
		"martial": return "throw" if weapon_id in ["hatchet_makeshift", "axe_makeshift", "throwing_axe", "javelin_iron"] else "blade_dance"
		"dual_wield": return "dual_wield"
		"marksman": return "ranged_power"
		"assassin": return "fan_of_knives"
		_: return "vitality"
