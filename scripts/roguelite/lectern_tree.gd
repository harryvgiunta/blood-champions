class_name LecternTree
extends RefCounted
## Enormous 120-node Diablo 2 / Path of Exile unified Skill & Passive Tree.
##
## Features:
## - 5 interconnected branches (Pyromancy, Necromancy, Martial, Marksman, Vitality & Fortune)
## - 4 distinct node silhouettes: minor passives, notables, active skills, and 15 Keystones
## - Tiered gold economy balanced for a 30-floor run (no skill points)
## - Explicit prerequisites with cross-branch synergy links and 70% rank refunds so
##   mid-run weapon pivots (e.g. Hatchet -> Stormstring Bow) feel rewarding & fluid
## - Weapon implicits (Ember Staff -> Lv1 Fireball, Bone Staff -> Lv1 Bone Spear) and
##   `+N to [Skill]` / `+N to all skills` bonuses from worn PoE gear
## - 2D graph coordinates (`pos: Vector2`) driving the interactive panning/zooming node canvas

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

const BRANCHES: Array[String] = ["pyromancy", "necromancy", "martial", "dual_wield", "marksman", "vitality", "peddler", "portals"]
const BRANCH_LABELS := {
	"pyromancy": "PYROMANCY",
	"necromancy": "NECROMANCY",
	"martial": "MARTIAL",
	"dual_wield": "DUAL WIELD",
	"marksman": "MARKSMAN",
	"vitality": "VITALITY",
	"peddler": "PEDDLER",
	"portals": "PORTALS",
}
const BRANCH_COLORS := {
	"pyromancy": Color("ff8844"),
	"necromancy": Color("b98cff"),
	"martial": Color("f0c25c"),
	"dual_wield": Color("ff5c8a"),
	"marksman": Color("67d4ff"),
	"vitality": Color("6be396"),
	"peddler": Color("f5b942"),
	"portals": Color("c46bff"),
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

## Weapons that implicitly grant active skills & class bonuses while equipped.
const WEAPON_IMPLICITS := {
	"staff_fire": {
		"stats": {"fire_damage_mult": 0.10},
		"grants": {"fireball": 1},
		"default_rmb": "fireball",
	},
	"staff_bone": {
		"stats": {"spell_damage_mult": 0.10},
		"grants": {"bone_spear": 1, "raise_dead": 1},
		"default_rmb": "bone_spear",
		"default_f": "raise_dead",
	},
	# Axes: 10% chance on melee hit to throw the axe at a random nearby opponent + Grants Lv1 Throw.
	"hatchet_makeshift": {
		"stats": {"axe_throw_chance": 0.10},
		"grants": {"throw": 1},
		"default_f": "throw",
	},
	"axe_makeshift": {
		"stats": {"axe_throw_chance": 0.10},
		"grants": {"throw": 1},
		"default_f": "throw",
	},
	"throwing_axe": {
		"stats": {"axe_throw_chance": 0.10},
		"grants": {"throw": 1},
		"default_f": "throw",
	},
	# Swords: keen edge crit & melee damage implicits.
	"sword_makeshift": {
		"stats": {"crit_chance": 0.06, "melee_damage_mult": 0.08},
	},
	"sword_short": {
		"stats": {"crit_chance": 0.06, "melee_damage_mult": 0.08},
	},
	"sword_arming": {
		"stats": {"crit_chance": 0.08, "melee_damage_mult": 0.10},
	},
	# Greatsword: extended reach & heavy cleave knockback.
	"sword_great": {
		"stats": {"melee_reach": 0.30, "knockback_mult": 0.15},
	},
	# Daggers: fast stabs (ItemPassives) + lethal local crit & agility.
	"dagger_ironwood": {
		"stats": {"local_crit_chance": 0.10, "move_mult": 0.05},
	},
	"dagger_iron": {
		"stats": {"local_crit_chance": 0.10, "move_mult": 0.05},
	},
	"dagger_throwing": {
		"stats": {"local_crit_chance": 0.10, "move_mult": 0.05},
	},
	# Blunt: staggering force & heavy knockback.
	"club_makeshift": {
		"stats": {"knockback_mult": 0.25},
	},
	"branch_heavy": {
		"stats": {"knockback_mult": 0.25},
	},
	"mace_iron": {
		"stats": {"knockback_mult": 0.25, "melee_reach": 0.20},
	},
	"mace_maul": {
		"stats": {"knockback_mult": 0.35, "melee_reach": 0.30, "melee_damage_mult": 0.10},
	},
	# Javelin: long polearm reach + Grants Lv1 Throw.
	"javelin_iron": {
		"stats": {"melee_reach": 0.40},
		"grants": {"throw": 1},
		"default_f": "throw",
	},
	# Shields: distinct passive block, guard mitigation, and build-defining implicits.
	"shield_wood": {
		"stats": {"passive_block_chance": 0.10},
	},
	"shield_buckler": {
		"stats": {"passive_block_chance": 0.12, "crit_chance": 0.05},
	},
	"shield_kite": {
		"stats": {"passive_block_chance": 0.18, "damage_taken_flat": -2.0},
	},
	"shield_tower": {
		"stats": {"passive_block_chance": 0.25, "damage_taken_flat": -4.0, "max_hp_flat": 35.0},
	},
}

## Node table: id -> dictionary.
## shape: "minor" | "notable" | "skill" | "keystone"
## pos: local branch canvas coordinates (center X = 0, Y rises upward from Tier 0 = 0 to Tier 4 = -720).
const NODES := {
	# =========================================================================
	# PYROMANCY — 25 nodes (Fire spells, ignite/DoT, radius, haste, 3 keystones)
	# =========================================================================
	"fire_power": {
		"branch": "pyromancy", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(0, 0),
		"name": "Pyromancy Mastery", "max_rank": 10, "base_cost": 32, "prereqs": {},
		"per_rank": {"fire_damage_mult": 0.10},
		"text": "+10% fire damage per rank.",
	},
	"pyro_spark": {
		"branch": "pyromancy", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-190, 0),
		"name": "Kindling", "max_rank": 6, "base_cost": 35, "prereqs": {},
		"per_rank": {"crit_chance": 0.03, "fire_damage_mult": 0.04},
		"text": "+3% crit chance & +4% fire damage per rank.",
	},
	"pyro_focus": {
		"branch": "pyromancy", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(190, 0),
		"name": "Stoked Breath", "max_rank": 6, "base_cost": 35, "prereqs": {},
		"per_rank": {"cast_speed_mult": 0.06},
		"text": "+6% cast speed per rank.",
	},
	"fireball": {
		"branch": "pyromancy", "tier": 1, "kind": "skill", "shape": "skill", "skill": "fireball", "pos": Vector2(0, -150),
		"name": "Fireball", "max_rank": 10, "base_cost": 55, "prereqs": {},
		"text": "Exploding fireball at aim point. Default RMB on Ember Staff.",
	},
	"pyro_burn": {
		"branch": "pyromancy", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(-240, -150),
		"name": "Charred Marrow", "max_rank": 6, "base_cost": 50, "prereqs": {"pyro_spark": 1},
		"per_rank": {"dot_damage_mult": 0.12},
		"text": "+12% burn & DoT damage per rank.",
	},
	"ember_edge": {
		"branch": "pyromancy", "tier": 1, "kind": "skill", "shape": "skill", "skill": "ember_edge", "pos": Vector2(-410, -150),
		"name": "Ember Edge", "max_rank": 10, "base_cost": 65, "prereqs": {"pyro_burn": 1},
		"text": "Ignite your weapon attacks for 7s with splash fire damage.",
	},
	"pyro_overheat": {
		"branch": "pyromancy", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(-590, -150),
		"name": "Overheat", "max_rank": 10, "base_cost": 90, "prereqs": {"ember_edge": 1},
		"per_rank": {"overheat_level": 1.0},
		"text": "+5% attack speed per attack while Ember Edge is active (20s/stack). Starts at 5 max stacks (+2 max stacks/rank, 10 ranks). At max stacks, explode: take 10% max life & deal (weapon + Ember fire dmg) x rank in a huge fiery AoE.",
	},
	"pyro_reach": {
		"branch": "pyromancy", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(240, -150),
		"name": "Wide Hearth", "max_rank": 5, "base_cost": 55, "prereqs": {"pyro_focus": 1},
		"per_rank": {"ability_radius": 0.10},
		"text": "+10% spell & blast area radius per rank.",
	},
	"pyro_haste_notable": {
		"branch": "pyromancy", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(410, -150),
		"name": "Thermal Flux", "max_rank": 4, "base_cost": 80, "prereqs": {"pyro_focus": 2},
		"per_rank": {"cast_speed_mult": 0.08, "skill_cd_mult": -0.05},
		"text": "+8% cast speed & -5% skill cooldown per rank.",
	},
	"pyro_velocity": {
		"branch": "pyromancy", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(-120, -245),
		"name": "Blazing Arc", "max_rank": 5, "base_cost": 50, "prereqs": {"fire_power": 1},
		"per_rank": {"projectile_speed_mult": 0.12, "fire_damage_mult": 0.04},
		"text": "+12% projectile speed & +4% fire damage per rank.",
	},
	"pyro_sear": {
		"branch": "pyromancy", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(120, -245),
		"name": "Scorching Brand", "max_rank": 4, "base_cost": 78, "prereqs": {"fire_power": 2},
		"per_rank": {"fire_damage_mult": 0.12, "crit_mult_flat": 0.14},
		"text": "+12% fire damage & +14% crit damage per rank.",
	},
	"fire_nova": {
		"branch": "pyromancy", "tier": 2, "kind": "skill", "shape": "skill", "skill": "fire_nova", "pos": Vector2(-170, -355),
		"name": "Flame Nova", "max_rank": 10, "base_cost": 110, "prereqs": {"fireball": 1},
		"text": "Expanding ring of flame burns and knocks nearby foes back.",
	},
	"fire_ray": {
		"branch": "pyromancy", "tier": 2, "kind": "skill", "shape": "skill", "skill": "fire_ray", "pos": Vector2(170, -355),
		"name": "Fire Ray", "max_rank": 10, "base_cost": 110, "prereqs": {"fireball": 1},
		"text": "Channel a focused fire beam piercing up to 3 foes (+1 pierce every 3 levels).",
	},
	"flame_wall": {
		"branch": "pyromancy", "tier": 2, "kind": "skill", "shape": "skill", "skill": "flame_wall", "pos": Vector2(-380, -355),
		"name": "Flame Wall", "max_rank": 10, "base_cost": 105, "prereqs": {"pyro_burn": 2},
		"text": "Raise a burning barrier that scorches enemies crossing it.",
	},
	"pyro_ignite_blade": {
		"branch": "pyromancy", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(-520, -300),
		"name": "Ignited Steel", "max_rank": 4, "base_cost": 95, "prereqs": {"ember_edge": 1},
		"per_rank": {"fire_damage_mult": 0.10, "melee_damage_mult": 0.10, "trigger_ember_edge_on_crit": 0.10},
		"text": "+10% fire & melee dmg & +10% chance on crit to ignite Ember Edge per rank.",
	},
	"pyro_nova_proc": {
		"branch": "pyromancy", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(-530, -455),
		"name": "Living Furnace", "max_rank": 4, "base_cost": 120, "prereqs": {"pyro_ignite_blade": 1},
		"per_rank": {"trigger_fire_nova_on_hit": 0.07, "fire_damage_mult": 0.06},
		"text": "+7% chance on hit to erupt Flame Nova (scales with skill) & +6% fire dmg per rank.",
	},
	"pyro_cinder_ward": {
		"branch": "pyromancy", "tier": 2, "kind": "passive", "shape": "minor", "pos": Vector2(360, -355),
		"name": "Ashborne Skin", "max_rank": 5, "base_cost": 85, "prereqs": {"pyro_reach": 1},
		"per_rank": {"damage_taken_mult": -0.04, "fire_damage_mult": 0.05},
		"text": "-4% damage taken & +5% fire damage per rank.",
	},
	"pyro_echo": {
		"branch": "pyromancy", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(0, -455),
		"name": "Double Combustion", "max_rank": 5, "base_cost": 125, "prereqs": {"pyro_velocity": 1, "pyro_sear": 1},
		"per_rank": {"fire_damage_mult": 0.10, "spell_damage_mult": 0.08},
		"text": "+10% fire & +8% spell damage per rank.",
	},
	"fire_tornado": {
		"branch": "pyromancy", "tier": 3, "kind": "skill", "shape": "skill", "skill": "fire_tornado", "pos": Vector2(-340, -535),
		"name": "Fire Tornado", "max_rank": 10, "base_cost": 195, "prereqs": {"flame_wall": 1},
		"text": "Send a roaring vortex forward that pulls smaller foes in.",
	},
	"meteor": {
		"branch": "pyromancy", "tier": 3, "kind": "skill", "shape": "skill", "skill": "meteor", "pos": Vector2(0, -565),
		"name": "Meteor", "max_rank": 10, "base_cost": 220, "prereqs": {"fire_nova": 1, "fire_ray": 1},
		"text": "Call down a catastrophic meteor. Requires Flame Nova & Fire Ray.",
	},
	"pyro_solar": {
		"branch": "pyromancy", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(240, -535),
		"name": "Solar Core", "max_rank": 4, "base_cost": 165, "prereqs": {"fire_ray": 1, "pyro_cinder_ward": 1},
		"per_rank": {"fire_damage_mult": 0.16, "ability_radius": 0.12},
		"text": "+16% fire damage & +12% spell radius per rank.",
	},
	"phoenix": {
		"branch": "pyromancy", "tier": 4, "kind": "skill", "shape": "skill", "skill": "phoenix", "pos": Vector2(-210, -700),
		"name": "Phoenix", "max_rank": 10, "base_cost": 280, "prereqs": {"fire_nova": 2, "fire_tornado": 1},
		"text": "Soar upward in fire and rain embers over enemies below.",
	},
	"pyromancer": {
		"branch": "pyromancy", "tier": 4, "kind": "skill", "shape": "skill", "skill": "pyromancer", "pos": Vector2(0, -720),
		"name": "Pyromancer", "max_rank": 10, "base_cost": 310, "prereqs": {"meteor": 1},
		"text": "Root yourself and lob five massive burning mortars.",
	},
	"pyro_magma": {
		"branch": "pyromancy", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(420, -535),
		"name": "Molten Heart", "max_rank": 4, "base_cost": 150, "prereqs": {"pyro_haste_notable": 1},
		"per_rank": {"dot_damage_mult": 0.18, "cast_speed_mult": 0.06},
		"text": "+18% burn/DoT damage & +6% cast speed per rank.",
	},
	"pyro_meteor_proc": {
		"branch": "pyromancy", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(560, -410),
		"name": "Starfall Brand", "max_rank": 3, "base_cost": 185, "prereqs": {"pyro_solar": 1},
		"per_rank": {"trigger_meteor_on_crit": 0.10, "crit_mult_flat": 0.10},
		"text": "+10% chance on crit to call Meteor (scales with skill) & +10% crit dmg per rank.",
	},
	"ks_glass_pyre": {
		"branch": "pyromancy", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(-430, -690),
		"name": "Glass Pyre", "max_rank": 1, "base_cost": 340, "prereqs": {"fire_tornado": 1},
		"per_rank": {"fire_damage_mult": 0.55, "max_hp_mult": -0.20},
		"text": "KEYSTONE: +55% fire damage, -20% maximum life.",
	},
	"ks_twinflame": {
		"branch": "pyromancy", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(210, -700),
		"name": "Twinflame", "max_rank": 1, "base_cost": 360, "prereqs": {"pyro_solar": 1},
		"per_rank": {"cast_speed_mult": 0.30, "skill_cd_mult": -0.18, "damage_taken_mult": 0.12},
		"text": "KEYSTONE: +30% cast speed, -18% skill cooldowns, +12% damage taken.",
	},
	"ks_cinder_pact": {
		"branch": "pyromancy", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(430, -690),
		"name": "Cinder Pact", "max_rank": 1, "base_cost": 380, "prereqs": {"pyro_magma": 1},
		"per_rank": {"fire_damage_mult": 0.35, "dot_damage_mult": 0.45, "stamina_regen": -0.15},
		"text": "KEYSTONE: +35% fire & +45% burn/DoT damage, -15% stamina recovery.",
	},

	# =========================================================================
	# NECROMANCY — 24 nodes (Bone spells, minions, drain, pierce, 3 keystones)
	# =========================================================================
	"bone_power": {
		"branch": "necromancy", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(0, 0),
		"name": "Ossuary Mastery", "max_rank": 10, "base_cost": 32, "prereqs": {},
		"per_rank": {"ossuary_chain_cap": 1.0},
		"text": "Automatically chain-hook tether slain ragdoll corpses to you each level (+1 corpse slot per rank, up to 10). Grants +10% spell & necromancy damage per attached corpse — resets each floor so you must drag corpses behind you for the bonus.",
	},
	"necro_marrow": {
		"branch": "necromancy", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-190, 0),
		"name": "Cold Marrow", "max_rank": 6, "base_cost": 35, "prereqs": {},
		"per_rank": {"crit_mult_flat": 0.12, "spell_damage_mult": 0.04},
		"text": "+12% crit damage & +4% spell damage per rank.",
	},
	"necro_leech": {
		"branch": "necromancy", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(190, 0),
		"name": "Grave Sip", "max_rank": 6, "base_cost": 35, "prereqs": {},
		"per_rank": {"flat_heal_on_kill": 2.0},
		"text": "+2 life on kill per rank.",
	},
	"bone_spear": {
		"branch": "necromancy", "tier": 1, "kind": "skill", "shape": "skill", "skill": "bone_spear", "pos": Vector2(-110, -150),
		"name": "Bone Spear", "max_rank": 10, "base_cost": 55, "prereqs": {},
		"text": "Piercing bone shard (+18% dmg, +1 pierce & -0.14s CD/level). Default RMB on Bone Staff.",
	},
	"bone_shrapnel": {
		"branch": "necromancy", "tier": 1, "kind": "skill", "shape": "skill", "skill": "bone_shrapnel", "pos": Vector2(110, -150),
		"name": "Bone Shrapnel", "max_rank": 10, "base_cost": 55, "prereqs": {},
		"text": "Blast a tight cone of jagged bone shards.",
	},
	"necro_pierce": {
		"branch": "necromancy", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-310, -150),
		"name": "Marrow Pierce", "max_rank": 3, "base_cost": 80, "prereqs": {"bone_spear": 1},
		"per_rank": {"pierce": 1.0, "projectile_speed_mult": 0.08},
		"text": "+1 projectile pierce & +8% speed per rank.",
	},
	"necro_dread_pace": {
		"branch": "necromancy", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(-470, -150),
		"name": "Dread Cadence", "max_rank": 5, "base_cost": 55, "prereqs": {"necro_marrow": 1},
		"per_rank": {"cast_speed_mult": 0.07},
		"text": "+7% cast speed per rank.",
	},
	"necro_corpse_proc": {
		"branch": "necromancy", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(-590, -295),
		"name": "Plague Detonation", "max_rank": 4, "base_cost": 120, "prereqs": {"necro_dread_pace": 1},
		"per_rank": {"trigger_corpse_explosion_on_kill": 0.12, "trigger_bone_spear_on_hit": 0.06},
		"text": "+12% chance on kill to trigger Corpse Explosion & +6% on hit to fire Bone Spear (scales with skills).",
	},
	"necro_grave_proc": {
		"branch": "necromancy", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(560, -355),
		"name": "Grave Tide", "max_rank": 4, "base_cost": 145, "prereqs": {"necro_leech": 2},
		"per_rank": {"trigger_raise_dead_on_kill": 0.10, "minion_damage_mult": 0.12},
		"text": "+10% chance on kill to Raise Dead (scales with skill) & +12% minion damage per rank.",
	},
	"necro_siphon": {
		"branch": "necromancy", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(310, -150),
		"name": "Soul Siphon", "max_rank": 5, "base_cost": 55, "prereqs": {"necro_leech": 1},
		"per_rank": {"stamina_on_kill": 25.0, "flat_heal_on_kill": 1.0},
		"text": "+25 stamina & +1 life on kill per rank.",
	},
	"necro_ward": {
		"branch": "necromancy", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(470, -150),
		"name": "Bone Armor", "max_rank": 6, "base_cost": 55, "prereqs": {"necro_leech": 1},
		"per_rank": {"damage_taken_flat": -1.0, "max_hp_flat": 10.0},
		"text": "-1 damage taken per hit & +10 max life per rank.",
	},
	"necro_wither": {
		"branch": "necromancy", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(0, -250),
		"name": "Withering Hex", "max_rank": 5, "base_cost": 78, "prereqs": {"bone_power": 1},
		"per_rank": {"spell_damage_mult": 0.08, "dot_damage_mult": 0.10},
		"text": "+8% spell & +10% DoT damage per rank.",
	},
	"screaming_meatball": {
		"branch": "necromancy", "tier": 2, "kind": "passive", "shape": "keystone", "pos": Vector2(215, -255),
		"name": "The Screaming Meatball", "max_rank": 1, "base_cost": 165, "prereqs": {"bone_shrapnel": 1},
		"per_rank": {"screaming_meatball": 1.0},
		"text": "KEYSTONE (2H Mace + Gravity/Necro): Swings magnetically pull foes instead of knocking them back. Slain enemies large enough weld onto your mace for 20s (+5% size & +20% blunt dmg each), intercepting enemy projectiles like a writhing meat-shield. Scroll mid-swing to yeet the entire meatball forward like a bowling ball, flattening a line before detonating into bone shrapnel.",
	},
	"bone_prison": {
		"branch": "necromancy", "tier": 2, "kind": "skill", "shape": "skill", "skill": "bone_prison", "pos": Vector2(-290, -355),
		"name": "Bone Prison", "max_rank": 10, "base_cost": 105, "prereqs": {"bone_shrapnel": 1},
		"text": "Trap enemies inside a ring of sharpened ribs.",
	},
	"soul_harvest": {
		"branch": "necromancy", "tier": 2, "kind": "skill", "shape": "skill", "skill": "soul_harvest", "pos": Vector2(-70, -365),
		"name": "Soul Harvest", "max_rank": 10, "base_cost": 115, "prereqs": {"bone_power": 1},
		"text": "Shoot N = level siphon links over 4 s, draining foes and flowing life & stamina back to you.",
	},
	"raise_dead": {
		"branch": "necromancy", "tier": 2, "kind": "skill", "shape": "skill", "skill": "raise_dead", "pos": Vector2(180, -365),
		"name": "Raise Dead", "max_rank": 10, "base_cost": 125, "prereqs": {"bone_power": 2},
		"text": "Raise 2 (+1/level) fallen enemies as armed skeletal allies for 24 s (+2 s/level).",
	},
	"necro_spire": {
		"branch": "necromancy", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(-460, -355),
		"name": "Rattle of Spines", "max_rank": 4, "base_cost": 105, "prereqs": {"necro_pierce": 1},
		"per_rank": {"spell_damage_mult": 0.12, "crit_chance": 0.04},
		"text": "+12% spell damage & +4% crit chance per rank.",
	},
	"necro_grave_tactician": {
		"branch": "necromancy", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(390, -365),
		"name": "Grave Tactician", "max_rank": 4, "base_cost": 115, "prereqs": {"necro_siphon": 1},
		"per_rank": {"skill_cd_mult": -0.06, "spell_damage_mult": 0.08},
		"text": "-6% skill cooldown & +8% spell damage per rank.",
	},
	"necro_rupture": {
		"branch": "necromancy", "tier": 3, "kind": "passive", "shape": "minor", "pos": Vector2(-210, -530),
		"name": "Marrow Burst", "max_rank": 5, "base_cost": 140, "prereqs": {"bone_prison": 1, "necro_wither": 1},
		"per_rank": {"ability_radius": 0.10, "dot_damage_mult": 0.12},
		"text": "+10% spell area & +12% DoT damage per rank.",
	},
	"corpse_explosion": {
		"branch": "necromancy", "tier": 3, "kind": "skill", "shape": "skill", "skill": "corpse_explosion", "pos": Vector2(55, -545),
		"name": "Corpse Explosion", "max_rank": 10, "base_cost": 215, "prereqs": {"soul_harvest": 1, "raise_dead": 1},
		"text": "Detonate fallen corpses for 45% of their former max HP.",
	},
	"necro_lord_banner": {
		"branch": "necromancy", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(310, -535),
		"name": "Pale Legion", "max_rank": 4, "base_cost": 175, "prereqs": {"raise_dead": 1, "necro_grave_tactician": 1},
		"per_rank": {"damage_mult": 0.10, "max_hp_flat": 18.0, "minion_damage_mult": 0.20, "minion_duration_mult": 0.15, "minion_life_mult": 0.25},
		"text": "+20% minion damage, +25% minion life, +15% minion duration, +10% all damage & +18 max life per rank.",
	},
	"necro_crypt_mind": {
		"branch": "necromancy", "tier": 3, "kind": "passive", "shape": "minor", "pos": Vector2(-410, -530),
		"name": "Crypt Mind", "max_rank": 4, "base_cost": 145, "prereqs": {"necro_spire": 1},
		"per_rank": {"cast_speed_mult": 0.08, "damage_far_mult": 0.08},
		"text": "+8% cast speed & +8% far-range damage per rank.",
	},
	"necro_blood_veil": {
		"branch": "necromancy", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(490, -535),
		"name": "Shroud of Ash", "max_rank": 4, "base_cost": 160, "prereqs": {"necro_ward": 2},
		"per_rank": {"dodge_chance": 0.04, "damage_wounded": 0.14},
		"text": "+4% dodge chance & +14% damage below half life per rank.",
	},
	"necro_soul_crown": {
		"branch": "necromancy", "tier": 4, "kind": "passive", "shape": "notable", "pos": Vector2(55, -700),
		"name": "Deathspeaker", "max_rank": 3, "base_cost": 265, "prereqs": {"corpse_explosion": 1},
		"per_rank": {"spell_damage_mult": 0.18, "all_skills": 1.0},
		"text": "+18% spell damage & +1 to all skills per rank.",
	},
	"summon_demon": {
		"branch": "necromancy", "tier": 4, "kind": "skill", "shape": "keystone", "skill": "summon_demon", "pos": Vector2(-155, -700),
		"name": "Summon Demon", "max_rank": 10, "base_cost": 320, "prereqs": {"corpse_explosion": 1},
		"text": "KEYSTONE SKILL: Summon a horned crimson Dreadlord wielding a blazing fire greatsword for 30 s (+4 s, +18% cleave dmg & +15% HP/level).",
	},
	"ks_lich_bargain": {
		"branch": "necromancy", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(-360, -695),
		"name": "Lich's Bargain", "max_rank": 1, "base_cost": 360, "prereqs": {"necro_crypt_mind": 1},
		"per_rank": {"spell_damage_mult": 0.60, "all_skills": 1.0, "max_hp_mult": -0.25},
		"text": "KEYSTONE: +60% spell damage, +1 to all skills, -25% max life.",
	},
	"ks_bone_sovereign": {
		"branch": "necromancy", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(280, -695),
		"name": "Bone Sovereign", "max_rank": 1, "base_cost": 370, "prereqs": {"necro_lord_banner": 1},
		"per_rank": {"spell_damage_mult": 0.35, "minion_damage_mult": 0.40, "minion_life_mult": 0.45, "minion_duration_mult": 0.35, "damage_taken_mult": -0.10, "move_mult": -0.12},
		"text": "KEYSTONE: +40% minion damage, +45% minion life, +35% minion duration, +35% spell damage, -10% damage taken, -12% move speed.",
	},
	"ks_reapers_toll": {
		"branch": "necromancy", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(490, -695),
		"name": "Reaper's Toll", "max_rank": 1, "base_cost": 340, "prereqs": {"necro_blood_veil": 1},
		"per_rank": {"flat_heal_on_kill": 6.0, "damage_wounded": 0.30, "max_hp_mult": -0.15},
		"text": "KEYSTONE: +6 life on kill, +30% damage below half life, -15% max life.",
	},
	"necro_marrow_vessel": {
		"branch": "necromancy", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(360, 0),
		"name": "Undying Vessels", "max_rank": 8, "base_cost": 34, "prereqs": {},
		"per_rank": {"minion_life_mult": 0.18},
		"text": "+18% minion maximum life per rank.",
	},
	"necro_flesh_craft": {
		"branch": "necromancy", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(630, -150),
		"name": "Ossuary Fleshcraft", "max_rank": 5, "base_cost": 68, "prereqs": {"necro_marrow_vessel": 1},
		"per_rank": {"minion_life_mult": 0.25, "minion_duration_mult": 0.10},
		"text": "+25% minion maximum life & +10% minion duration per rank.",
	},
	"immolated_creations": {
		"branch": "necromancy", "tier": 3, "kind": "passive", "shape": "keystone", "pos": Vector2(665, -455),
		"name": "Immolated Creations", "max_rank": 1, "base_cost": 225, "prereqs": {"necro_flesh_craft": 1},
		"per_rank": {"minion_immolation": 0.20},
		"text": "KEYSTONE: Your minions (Demon, The Bois, Skeletons, etc.) blaze with fire, burning nearby enemies for 20% of their max life per second. Scales with Fire Damage, Damage over Time, and AoE Radius.",
	},

	# =========================================================================
	# MARTIAL — 26 nodes (Melee power, speed, crit, reach, flurry, 3 keystones)
	# =========================================================================
	"melee_power": {
		"branch": "martial", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(0, 0),
		"name": "Iron Grip", "max_rank": 10, "base_cost": 32, "prereqs": {},
		"per_rank": {"melee_damage_mult": 0.10},
		"text": "+10% melee damage per rank.",
	},
	"attack_haste": {
		"branch": "martial", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-200, 0),
		"name": "Swift Steel", "max_rank": 10, "base_cost": 35, "prereqs": {},
		"per_rank": {"attack_mult": 0.06},
		"text": "+6% attack speed per rank.",
	},
	"martial_tough": {
		"branch": "martial", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(200, 0),
		"name": "Tempered Back", "max_rank": 6, "base_cost": 32, "prereqs": {},
		"per_rank": {"damage_taken_mult": -0.03, "max_hp_flat": 8.0},
		"text": "-3% damage taken & +8 max life per rank.",
	},
	"throw": {
		"branch": "martial", "tier": 1, "kind": "skill", "shape": "skill", "skill": "throw", "pos": Vector2(-360, -145),
		"name": "Throw Weapon", "max_rank": 10, "base_cost": 55, "prereqs": {},
		"text": "Hurl your main weapon for 200% damage with splash.",
	},
	"extra_swing": {
		"branch": "martial", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-180, -150),
		"name": "Flurry Trigger", "max_rank": 8, "base_cost": 65, "prereqs": {"attack_haste": 1},
		"per_rank": {"extra_attack_chance": 0.08},
		"text": "Chance on hit for a layered fast extra strike (never replaces).",
	},
	"blade_dance": {
		"branch": "martial", "tier": 1, "kind": "skill", "shape": "skill", "skill": "blade_dance", "pos": Vector2(0, -150),
		"name": "Blade Dance", "max_rank": 10, "base_cost": 70, "prereqs": {"melee_power": 1},
		"text": "Advance through three steerable steel cuts.",
	},
	"crit_mastery": {
		"branch": "martial", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(180, -150),
		"name": "Keen Edge", "max_rank": 8, "base_cost": 60, "prereqs": {"melee_power": 1},
		"per_rank": {"crit_chance": 0.04, "crit_mult_flat": 0.12},
		"text": "+4% crit chance & +12% crit damage per rank.",
	},
	"martial_reach": {
		"branch": "martial", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(360, -150),
		"name": "Long Reach", "max_rank": 5, "base_cost": 55, "prereqs": {"martial_tough": 1},
		"per_rank": {"melee_reach": 0.14},
		"text": "+0.14 m melee reach per rank.",
	},
	"martial_momentum": {
		"branch": "martial", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(-490, -150),
		"name": "War Momentum", "max_rank": 5, "base_cost": 55, "prereqs": {"attack_haste": 1},
		"per_rank": {"damage_moving": 0.10, "move_mult": 0.03},
		"text": "+10% damage while moving & +3% move speed per rank.",
	},
	"martial_force": {
		"branch": "martial", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(490, -150),
		"name": "Breaker's Force", "max_rank": 5, "base_cost": 55, "prereqs": {"martial_tough": 1},
		"per_rank": {"knockback_mult": 0.15, "melee_damage_mult": 0.05},
		"text": "+15% knockback & +5% melee damage per rank.",
	},
	"martial_brawler": {
		"branch": "martial", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(-390, -280),
		"name": "Close Quarters", "max_rank": 4, "base_cost": 95, "prereqs": {"martial_momentum": 1},
		"per_rank": {"damage_close_mult": 0.12, "melee_damage_mult": 0.05},
		"text": "+12% close-range damage & +5% melee damage per rank.",
	},
	"whirling_axe": {
		"branch": "martial", "tier": 2, "kind": "skill", "shape": "skill", "skill": "whirling_axe", "pos": Vector2(-240, -355),
		"name": "Whirling Axe", "max_rank": 10, "base_cost": 105, "prereqs": {"throw": 1},
		"text": "Hurl a spinning axe that returns through enemies.",
	},
	"martial_blood": {
		"branch": "martial", "tier": 2, "kind": "passive", "shape": "minor", "pos": Vector2(-80, -355),
		"name": "Bloodletting", "max_rank": 5, "base_cost": 80, "prereqs": {"extra_swing": 1},
		"per_rank": {"flat_heal_on_kill": 2.0, "dot_damage_mult": 0.08},
		"text": "+2 life on kill & +8% bleed/DoT damage per rank.",
	},
	"impale": {
		"branch": "martial", "tier": 2, "kind": "skill", "shape": "skill", "skill": "impale", "pos": Vector2(100, -355),
		"name": "Impale", "max_rank": 10, "base_cost": 115, "prereqs": {"crit_mastery": 1},
		"text": "Drive a piercing spear straight through every enemy in line.",
	},
	"earthsplitter": {
		"branch": "martial", "tier": 2, "kind": "skill", "shape": "skill", "skill": "earthsplitter", "pos": Vector2(290, -355),
		"name": "Earthsplitter", "max_rank": 10, "base_cost": 120, "prereqs": {"melee_power": 2, "martial_reach": 1},
		"text": "Tear a moving seismic fissure along the ground.",
	},
	"martial_sunder": {
		"branch": "martial", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(460, -355),
		"name": "Heavy Cleave", "max_rank": 4, "base_cost": 110, "prereqs": {"martial_force": 1},
		"per_rank": {"melee_splash_pct": 0.25, "melee_damage_mult": 0.12, "knockback_mult": 0.14},
		"text": "Melee hits erupt a cleave shockwave splashing +25% dmg to all nearby foes, +12% melee dmg & +14% knockback per rank.",
	},
	"martial_2h_whirlwind": {
		"branch": "martial", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(580, -235),
		"name": "Tempest Cleaver", "max_rank": 4, "base_cost": 125, "prereqs": {"martial_force": 1},
		"per_rank": {"two_hand_ww_chance": 0.08, "melee_splash_pct": 0.12},
		"text": "2H melee hits have +8% chance/rank to cast Bladestorm (scales with skill) & +12% melee cleave splash.",
	},
	"martial_quake_proc": {
		"branch": "martial", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(540, -530),
		"name": "Tremor Strikes", "max_rank": 4, "base_cost": 165, "prereqs": {"martial_sunder": 1},
		"per_rank": {"trigger_earthquake_on_hit": 0.06, "melee_damage_mult": 0.10},
		"text": "+6% chance on melee hit to unleash Earthquake (scales with skill) & +10% melee dmg per rank.",
	},
	"martial_brutal": {
		"branch": "martial", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(-340, -525),
		"name": "Brutal Force", "max_rank": 4, "base_cost": 155, "prereqs": {"whirling_axe": 1, "martial_brawler": 1},
		"per_rank": {"crit_mult_flat": 0.22, "attack_mult": 0.05},
		"text": "+22% crit damage & +5% attack speed per rank.",
	},
	"bladestorm": {
		"branch": "martial", "tier": 3, "kind": "skill", "shape": "skill", "skill": "bladestorm", "pos": Vector2(-115, -545),
		"name": "Bladestorm", "max_rank": 10, "base_cost": 215, "prereqs": {"blade_dance": 1, "extra_swing": 1},
		"text": "Whirl freely while sweeping steel hits everything around you.",
	},
	"earthquake": {
		"branch": "martial", "tier": 3, "kind": "skill", "shape": "skill", "skill": "earthquake", "pos": Vector2(145, -545),
		"name": "Earthquake", "max_rank": 10, "base_cost": 210, "prereqs": {"earthsplitter": 1},
		"text": "Unleash three expanding shockwaves from your feet.",
	},
	"martial_duelist": {
		"branch": "martial", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(360, -530),
		"name": "Master-at-Arms", "max_rank": 4, "base_cost": 160, "prereqs": {"impale": 1, "martial_sunder": 1},
		"per_rank": {"melee_damage_mult": 0.14, "crit_chance": 0.04, "extra_attack_chance": 0.05},
		"text": "+14% melee damage, +4% crit & +5% extra swing chance per rank.",
	},
	"martial_warlord": {
		"branch": "martial", "tier": 4, "kind": "passive", "shape": "minor", "pos": Vector2(-210, -685),
		"name": "Steel Tempest", "max_rank": 4, "base_cost": 205, "prereqs": {"bladestorm": 1},
		"per_rank": {"attack_mult": 0.08, "damage_on_kill": 0.12},
		"text": "+8% attack speed & +12% damage after a kill per rank.",
	},
	"avatar": {
		"branch": "martial", "tier": 4, "kind": "skill", "shape": "skill", "skill": "avatar", "pos": Vector2(0, -720),
		"name": "Avatar", "max_rank": 10, "base_cost": 310, "prereqs": {"melee_power": 3, "crit_mastery": 2},
		"text": "Turn silver for 8s and LOSE CONTROL as an unstoppable autonomous berserker: +300% damage, +25% attack speed, +35% move speed, stagger immunity, and -50% damage taken.",
	},
	"martial_titan": {
		"branch": "martial", "tier": 4, "kind": "passive", "shape": "notable", "pos": Vector2(210, -685),
		"name": "Cragbreaker", "max_rank": 3, "base_cost": 225, "prereqs": {"earthquake": 1},
		"per_rank": {"ability_radius": 0.15, "melee_damage_mult": 0.15},
		"text": "+15% slam area & +15% melee damage per rank.",
	},
	"ks_berserker": {
		"branch": "martial", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(-430, -695),
		"name": "Berserker's Oath", "max_rank": 1, "base_cost": 350, "prereqs": {"martial_brutal": 1},
		"per_rank": {"melee_damage_mult": 0.48, "attack_mult": 0.22, "damage_taken_mult": 0.22},
		"text": "KEYSTONE: +48% melee dmg, +22% attack speed, +22% damage taken.",
	},
	"ks_executioner": {
		"branch": "martial", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(430, -695),
		"name": "Executioner", "max_rank": 1, "base_cost": 360, "prereqs": {"martial_duelist": 1},
		"per_rank": {"crit_mult_flat": 0.55, "damage_wounded": 0.35, "crit_chance": -0.05},
		"text": "KEYSTONE: +55% crit dmg, +35% dmg below half HP, -5% crit chance.",
	},
	"ks_iron_fortress": {
		"branch": "martial", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(0, -860),
		"name": "Iron Fortress", "max_rank": 1, "base_cost": 380, "prereqs": {"avatar": 1},
		"per_rank": {"damage_taken_mult": -0.18, "max_hp_flat": 55.0, "attack_mult": -0.10},
		"text": "KEYSTONE: -18% damage taken, +55 max life, -10% attack speed.",
	},
	"shield_wall": {
		"branch": "martial", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(365, 0),
		"name": "Bulwark Stance", "max_rank": 6, "base_cost": 35, "prereqs": {},
		"per_rank": {"passive_block_chance": 0.05, "shield_damage_mult": 0.08},
		"text": "+5% passive block chance & +8% damage while wielding a shield per rank.",
	},
	"shield_ricochet": {
		"branch": "martial", "tier": 1, "kind": "skill", "shape": "skill", "skill": "shield_ricochet", "pos": Vector2(655, -105),
		"name": "Shield Ricochet", "max_rank": 10, "base_cost": 60, "prereqs": {"shield_wall": 1},
		"text": "Hurl a rebounding spectral shield that ricochets between foes (scales with melee & shield bonuses).",
	},
	"shield_thorns_notable": {
		"branch": "martial", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(705, -355),
		"name": "Spiked Boss", "max_rank": 4, "base_cost": 110, "prereqs": {"shield_ricochet": 1},
		"per_rank": {"shield_thorns": 22.0, "block_heal_flat": 3.0, "trigger_shield_ricochet_on_block": 0.14},
		"text": "Blocking with a shield erupts +22 thorns dmg, restores +3 life, and grants +14% chance on block to hurl Shield Ricochet per rank.",
	},
	"ks_aegis_juggernaut": {
		"branch": "martial", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(695, -555),
		"name": "Living Fortress", "max_rank": 1, "base_cost": 340, "prereqs": {"shield_thorns_notable": 1},
		"per_rank": {"passive_block_chance": 0.25, "shield_thorns": 45.0, "shield_damage_mult": 0.35, "damage_taken_flat": -4.0, "move_mult": -0.08},
		"text": "KEYSTONE: +25% passive block chance, +45 block thorns, +35% damage with a shield, -4 incoming dmg/hit, -8% move speed.",
	},
	"mace_velocity": {
		"branch": "martial", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-630, -150),
		"name": "Kinetic Swing", "max_rank": 5, "base_cost": 68, "prereqs": {"attack_haste": 1},
		"per_rank": {"attack_mult": 0.08, "knockback_mult": 0.18, "mace_launch_chance": 0.06},
		"text": "2H Mace/Hammer: +8% attack speed, +18% knockback & +6% chance on kill to launch slain foes as frictionless glowing ragdoll corpses (scales knockback with attack speed; collisions deal weapon dmg).",
	},
	"mace_grand_slam": {
		"branch": "martial", "tier": 2, "kind": "passive", "shape": "keystone", "pos": Vector2(-590, -355),
		"name": "Grand Slam", "max_rank": 1, "base_cost": 165, "prereqs": {"mace_velocity": 1},
		"per_rank": {"mace_launch_chance": 0.25, "mace_knockback_build": 1.0, "attack_mult": 0.10},
		"text": "KEYSTONE (2H Mace/Hammer): +25% chance on kill to launch slain enemies as frictionless, slightly glowing ragdoll corpses blown across the arena. More attack speed = massively more knockback & launch speed; flying corpses deal full weapon damage to every enemy they slam into and can chain-launch kills!",
	},

	# =========================================================================
	# DUAL WIELD — 17 nodes (Unlock Dual Wield any two 1H weapons, procs, splash, 3 KS)
	# =========================================================================
	"dual_wield": {
		"branch": "dual_wield", "tier": 0, "kind": "passive", "shape": "notable", "pos": Vector2(0, 0),
		"name": "Dual Wield", "max_rank": 1, "base_cost": 45, "prereqs": {},
		"per_rank": {"dual_wield_unlock": 1.0, "attack_mult": 0.06},
		"text": "UNLOCK: Wield ANY two one-handed weapons (swords, axes, daggers, clubs — no two-handers). +6% attack speed.",
	},
	"dw_tempo": {
		"branch": "dual_wield", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-210, 0),
		"name": "Twin Cadence", "max_rank": 8, "base_cost": 35, "prereqs": {},
		"per_rank": {"attack_mult": 0.08, "move_mult": 0.03},
		"text": "+8% attack speed & +3% move speed per rank.",
	},
	"dw_edge": {
		"branch": "dual_wield", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(210, 0),
		"name": "Matched Steel", "max_rank": 8, "base_cost": 35, "prereqs": {},
		"per_rank": {"melee_damage_mult": 0.10},
		"text": "+10% melee damage per rank.",
	},
	"dw_offhand_power": {
		"branch": "dual_wield", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-340, -155),
		"name": "Ambidextrous", "max_rank": 6, "base_cost": 55, "prereqs": {"dual_wield": 1},
		"per_rank": {"offhand_damage_mult": 0.16, "crit_chance": 0.04},
		"text": "+16% off-hand weapon damage & +4% crit chance per rank.",
	},
	"dw_flurry": {
		"branch": "dual_wield", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-115, -155),
		"name": "Relentless Twins", "max_rank": 6, "base_cost": 60, "prereqs": {"dual_wield": 1},
		"per_rank": {"extra_attack_chance": 0.09, "attack_mult": 0.04},
		"text": "+9% extra swing chance & +4% attack speed per rank.",
	},
	"dw_splash": {
		"branch": "dual_wield", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(115, -155),
		"name": "Cross-Slash Splash", "max_rank": 5, "base_cost": 65, "prereqs": {"dual_wield": 1},
		"per_rank": {"melee_splash_pct": 0.22, "melee_damage_mult": 0.06},
		"text": "Melee hits erupt a cross-slash splashing +22% dmg to all nearby foes & +6% melee dmg per rank.",
	},
	"dw_guard": {
		"branch": "dual_wield", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(340, -155),
		"name": "Twin Riposte", "max_rank": 6, "base_cost": 55, "prereqs": {"dual_wield": 1},
		"per_rank": {"dodge_chance": 0.05, "damage_taken_mult": -0.03},
		"text": "+5% dodge chance & -3% damage taken per rank.",
	},
	"dw_knives_proc": {
		"branch": "dual_wield", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(-420, -345),
		"name": "Dagger Storm", "max_rank": 4, "base_cost": 115, "prereqs": {"dw_offhand_power": 1},
		"per_rank": {"trigger_fan_knives_on_hit": 0.07, "crit_mult_flat": 0.12},
		"text": "+7% chance on hit to burst Fan of Knives (scales with skill) & +12% crit dmg per rank.",
	},
	"dw_whirlwind_proc": {
		"branch": "dual_wield", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(-170, -355),
		"name": "Twin Tempest", "max_rank": 4, "base_cost": 130, "prereqs": {"dw_flurry": 1},
		"per_rank": {"trigger_whirlwind_on_hit": 0.06, "attack_mult": 0.05},
		"text": "+6% chance on melee hit to cast Bladestorm (scales with skill) & +5% attack speed per rank.",
	},
	"dw_axe_proc": {
		"branch": "dual_wield", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(140, -355),
		"name": "Spinning Fang", "max_rank": 4, "base_cost": 120, "prereqs": {"dw_splash": 1},
		"per_rank": {"trigger_whirling_axe_on_hit": 0.08, "melee_damage_mult": 0.08},
		"text": "+8% chance on melee hit to hurl Whirling Axe (scales with skill) & +8% melee dmg per rank.",
	},
	"dw_fire_proc": {
		"branch": "dual_wield", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(400, -345),
		"name": "Blazing Twins", "max_rank": 4, "base_cost": 120, "prereqs": {"dw_guard": 1},
		"per_rank": {"trigger_fire_nova_on_hit": 0.07, "flat_heal_on_kill": 2.0},
		"text": "+7% chance on hit to erupt Flame Nova (scales with skill) & +2 life on kill per rank.",
	},
	"dw_apex_speed": {
		"branch": "dual_wield", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(-260, -535),
		"name": "Blinding Strikes", "max_rank": 4, "base_cost": 165, "prereqs": {"dw_whirlwind_proc": 1},
		"per_rank": {"attack_mult": 0.12, "crit_mult_flat": 0.18},
		"text": "+12% attack speed & +18% crit damage per rank.",
	},
	"dw_rending_cross": {
		"branch": "dual_wield", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(20, -535),
		"name": "Rending Cross", "max_rank": 4, "base_cost": 170, "prereqs": {"dw_whirlwind_proc": 1, "dw_axe_proc": 1},
		"per_rank": {"melee_splash_pct": 0.30, "melee_reach": 0.15},
		"text": "+30% melee cleave splash & +0.15 m melee reach per rank.",
	},
	"dw_blood_dance": {
		"branch": "dual_wield", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(290, -535),
		"name": "Dance of Blades", "max_rank": 4, "base_cost": 160, "prereqs": {"dw_fire_proc": 1},
		"per_rank": {"crit_chance": 0.06, "damage_on_kill": 0.14},
		"text": "+6% crit chance & +14% damage after a kill per rank.",
	},
	"ks_twin_cyclone": {
		"branch": "dual_wield", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(-320, -700),
		"name": "Twin Cyclone", "max_rank": 1, "base_cost": 360, "prereqs": {"dw_apex_speed": 1},
		"per_rank": {"attack_mult": 0.25, "trigger_whirlwind_on_hit": 0.12, "melee_splash_pct": 0.35, "max_hp_mult": -0.15},
		"text": "KEYSTONE: +25% attack speed, +12% Bladestorm on hit, +35% cleave splash, -15% max life.",
	},
	"ks_ambidexterity": {
		"branch": "dual_wield", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(20, -715),
		"name": "Master of Two Blades", "max_rank": 1, "base_cost": 370, "prereqs": {"dw_rending_cross": 1},
		"per_rank": {"offhand_damage_mult": 0.45, "extra_attack_chance": 0.20, "crit_chance": 0.12, "damage_taken_mult": 0.15},
		"text": "KEYSTONE: +45% off-hand dmg, +20% extra swing chance, +12% crit, +15% damage taken.",
	},
	"ks_shadow_twins": {
		"branch": "dual_wield", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(340, -700),
		"name": "Phantom Twins", "max_rank": 1, "base_cost": 350, "prereqs": {"dw_blood_dance": 1},
		"per_rank": {"dodge_chance": 0.15, "move_mult": 0.14, "trigger_fan_knives_on_hit": 0.10, "trigger_ember_edge_on_crit": 0.18, "max_hp_mult": -0.12},
		"text": "KEYSTONE: +15% dodge, +14% move speed, +10% Fan of Knives on hit, +18% Ember Edge on crit, -12% max life.",
	},

	# =========================================================================
	# MARKSMAN — 25 nodes (Bow/Xbow, Extra Jump Lv5 -> Fly, split/pierce, 3 KS)
	# =========================================================================
	"ranged_power": {
		"branch": "marksman", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(0, 0),
		"name": "Deadeye", "max_rank": 10, "base_cost": 32, "prereqs": {},
		"per_rank": {"arrow_damage_mult": 0.10},
		"text": "+10% bow & projectile damage per rank.",
	},
	"extra_jump": {
		"branch": "marksman", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-210, 0),
		"name": "Extra Jump", "max_rank": 5, "base_cost": 40, "prereqs": {},
		"per_rank": {"air_jumps": 1.0},
		"text": "+1 mid-air jump per rank. 5 ranks unlocks Fly!",
	},
	"mark_quickdraw": {
		"branch": "marksman", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(210, 0),
		"name": "Quickdraw", "max_rank": 6, "base_cost": 35, "prereqs": {},
		"per_rank": {"bow_draw_mult": 0.08, "attack_mult": 0.03},
		"text": "+8% bow draw speed & +3% attack speed per rank.",
	},
	"move_haste": {
		"branch": "marksman", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(-340, -150),
		"name": "Windstep", "max_rank": 8, "base_cost": 45, "prereqs": {"extra_jump": 1},
		"per_rank": {"move_mult": 0.06},
		"text": "+6% movement speed per rank.",
	},
	"fan_of_knives": {
		"branch": "marksman", "tier": 1, "kind": "skill", "shape": "skill", "skill": "fan_of_knives", "pos": Vector2(-150, -150),
		"name": "Fan of Knives", "max_rank": 10, "base_cost": 60, "prereqs": {},
		"text": "Launch a circle of high-crit thrown knives.",
	},
	"extra_arrow": {
		"branch": "marksman", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(40, -150),
		"name": "Rapid Trigger", "max_rank": 8, "base_cost": 65, "prereqs": {"ranged_power": 1},
		"per_rank": {"extra_attack_chance": 0.09},
		"text": "Chance on shot for a layered fast follow-up shot (never replaces).",
	},
	"mark_pierce": {
		"branch": "marksman", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(230, -150),
		"name": "Bodkin Pierce", "max_rank": 3, "base_cost": 80, "prereqs": {"mark_quickdraw": 1},
		"per_rank": {"pierce": 1.0, "projectile_speed_mult": 0.08},
		"text": "+1 arrow pierce & +8% projectile speed per rank.",
	},
	"mark_steady": {
		"branch": "marksman", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(420, -150),
		"name": "Steady Aim", "max_rank": 5, "base_cost": 55, "prereqs": {"mark_quickdraw": 1},
		"per_rank": {"damage_planted_mult": 0.10, "crit_chance": 0.03},
		"text": "+10% damage standing still & +3% crit chance per rank.",
	},
	"grapple_hook": {
		"branch": "marksman", "tier": 2, "kind": "skill", "shape": "skill", "skill": "grapple_hook", "pos": Vector2(-460, -340),
		"name": "Grapple Hook", "max_rank": 10, "base_cost": 100, "prereqs": {"move_haste": 1},
		"text": "Skewer an enemy or pull yourself onto scenery.",
	},
	"ambush": {
		"branch": "marksman", "tier": 2, "kind": "skill", "shape": "skill", "skill": "ambush", "pos": Vector2(-280, -355),
		"name": "Ambush", "max_rank": 10, "base_cost": 110, "prereqs": {"move_haste": 2},
		"text": "Turn invisible and strike from behind for 200% damage.",
	},
	"mark_shadow": {
		"branch": "marksman", "tier": 2, "kind": "passive", "shape": "minor", "pos": Vector2(-115, -355),
		"name": "Shadow Stride", "max_rank": 5, "base_cost": 85, "prereqs": {"fan_of_knives": 1},
		"per_rank": {"dodge_chance": 0.05, "move_mult": 0.04},
		"text": "+5% dodge chance & +4% move speed per rank.",
	},
	"barrage": {
		"branch": "marksman", "tier": 2, "kind": "skill", "shape": "skill", "skill": "barrage", "pos": Vector2(60, -355),
		"name": "Barrage", "max_rank": 10, "base_cost": 115, "prereqs": {"ranged_power": 1},
		"text": "Unleash an epic storm of 9+ arrows across 3 fan volleys (+1 arrow & +10% dmg per level).",
	},
	"a10_warthog": {
		"branch": "marksman", "tier": 2, "kind": "passive", "shape": "keystone", "pos": Vector2(145, -255),
		"name": "The Medieval A-10 Warthog", "max_rank": 1, "base_cost": 165, "prereqs": {"extra_arrow": 1},
		"per_rank": {"a10_warthog": 1.0, "fire_damage_mult": 0.15},
		"text": "KEYSTONE (Bow + Recoil/Fire): Every arrow blasts you backward with jet-engine recoil, infuses fiery afterburner damage, and scales damage directly with your movement speed (+12% dmg/m/s + railgun pierce at high speed). Scroll to Full-Auto Mag Dump: cuts gravity to near-zero for 2s and fires 20 arrows in 0.5s!",
	},
	"mark_spellshot": {
		"branch": "marksman", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(-530, -210),
		"name": "Spellshot Quiver", "max_rank": 4, "base_cost": 115, "prereqs": {"ranged_power": 1},
		"per_rank": {"trigger_fireball_on_hit": 0.08, "trigger_bone_spear_on_hit": 0.06},
		"text": "+8% chance on hit to cast Fireball & +6% to cast Bone Spear (scales with skill levels).",
	},
	"mark_rain_proc": {
		"branch": "marksman", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(560, -450),
		"name": "Skyfall Quiver", "max_rank": 4, "base_cost": 160, "prereqs": {"mark_ricochet": 1},
		"per_rank": {"trigger_arrow_rain_on_hit": 0.06, "trigger_fan_knives_on_hit": 0.06},
		"text": "+6% chance on hit to call Arrow Rain & +6% to burst Fan of Knives (scales with skill levels).",
	},
	"arrow_rain": {
		"branch": "marksman", "tier": 2, "kind": "skill", "shape": "skill", "skill": "arrow_rain", "pos": Vector2(245, -355),
		"name": "Arrow Rain", "max_rank": 10, "base_cost": 125, "prereqs": {"ranged_power": 2},
		"text": "Call down repeated volleys over a target zone.",
	},
	"mark_ricochet": {
		"branch": "marksman", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(435, -355),
		"name": "Ricochet Craft", "max_rank": 3, "base_cost": 110, "prereqs": {"mark_pierce": 1},
		"per_rank": {"ricochet": 1.0, "arrow_damage_mult": 0.06},
		"text": "+1 arrow ricochet bounce & +6% arrow damage per rank.",
	},
	"mark_feather": {
		"branch": "marksman", "tier": 2, "kind": "passive", "shape": "minor", "pos": Vector2(-340, -515),
		"name": "Skyborne Grace", "max_rank": 4, "base_cost": 120, "prereqs": {"extra_jump": 3},
		"per_rank": {"move_mult": 0.05, "stamina_regen": 0.08},
		"text": "+5% move speed & +8% stamina recovery per rank.",
	},
	"fly": {
		"branch": "marksman", "tier": 3, "kind": "skill", "shape": "skill", "skill": "fly", "pos": Vector2(-210, -575),
		"name": "Fly", "max_rank": 10, "base_cost": 215, "prereqs": {"extra_jump": 5},
		"text": "Soar freely for 3s. Requires Extra Jump Lv 5.",
	},
	"mark_eagle": {
		"branch": "marksman", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(-10, -535),
		"name": "Eagle Eye", "max_rank": 5, "base_cost": 145, "prereqs": {"barrage": 1},
		"per_rank": {"damage_far_mult": 0.14, "crit_chance": 0.03},
		"text": "+14% far-range damage & +3% crit chance per rank.",
	},
	"big_arrow": {
		"branch": "marksman", "tier": 3, "kind": "skill", "shape": "skill", "skill": "big_arrow", "pos": Vector2(180, -565),
		"name": "Big Arrow", "max_rank": 10, "base_cost": 210, "prereqs": {"barrage": 1, "ranged_power": 2},
		"text": "Massive long-range arrow that stuns and scales with distance.",
	},
	"mark_volley": {
		"branch": "marksman", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(390, -535),
		"name": "Volley Fletcher", "max_rank": 3, "base_cost": 185, "prereqs": {"arrow_rain": 1, "mark_ricochet": 1},
		"per_rank": {"split_shots": 1.0, "arrow_damage_mult": 0.05},
		"text": "+1 additional arrow & +5% arrow damage per rank.",
	},
	"mark_killer": {
		"branch": "marksman", "tier": 3, "kind": "passive", "shape": "minor", "pos": Vector2(-470, -525),
		"name": "Backstabber", "max_rank": 4, "base_cost": 145, "prereqs": {"ambush": 1},
		"per_rank": {"crit_mult_flat": 0.18, "damage_on_kill": 0.10},
		"text": "+18% crit damage & +10% damage after a kill per rank.",
	},
	"mark_galeforce": {
		"branch": "marksman", "tier": 4, "kind": "passive", "shape": "notable", "pos": Vector2(0, -700),
		"name": "Galeforce Strings", "max_rank": 3, "base_cost": 240, "prereqs": {"mark_eagle": 1, "big_arrow": 1},
		"per_rank": {"arrow_damage_mult": 0.16, "projectile_speed_mult": 0.15},
		"text": "+16% arrow damage & +15% projectile speed per rank.",
	},
	"ks_windrider": {
		"branch": "marksman", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(-330, -715),
		"name": "Windrider", "max_rank": 1, "base_cost": 350, "prereqs": {"fly": 1},
		"per_rank": {"air_jumps": 2.0, "move_mult": 0.16, "dodge_chance": 0.12},
		"text": "KEYSTONE: +2 air jumps, +16% move speed, +12% dodge chance.",
	},
	"ks_sniper": {
		"branch": "marksman", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(180, -725),
		"name": "Sniper's Vow", "max_rank": 1, "base_cost": 360, "prereqs": {"big_arrow": 1},
		"per_rank": {"damage_far_mult": 0.50, "crit_mult_flat": 0.35, "damage_close_mult": -0.15},
		"text": "KEYSTONE: +50% far dmg, +35% crit dmg, -15% close-range dmg.",
	},
	"ks_storm_shafts": {
		"branch": "marksman", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(430, -710),
		"name": "Storm of Shafts", "max_rank": 1, "base_cost": 390, "prereqs": {"mark_volley": 1},
		"per_rank": {"split_shots": 2.0, "attack_mult": 0.22, "damage_mult": -0.12},
		"text": "KEYSTONE: +2 additional arrows, +22% attack speed, -12% global dmg.",
	},
	"mark_apex_feather": {
		"branch": "marksman", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(540, -250),
		"name": "Quicksilver Draw", "max_rank": 4, "base_cost": 140, "prereqs": {"mark_steady": 1},
		"per_rank": {"bow_draw_mult": 0.10, "extra_attack_chance": 0.06},
		"text": "+10% bow draw speed & +6% extra shot chance per rank.",
	},

	# =========================================================================
	# VITALITY & FORTUNE — 20 nodes (HP, stamina, gold, luck, chests, The Bois)
	# =========================================================================
	"vitality": {
		"branch": "vitality", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-180, 0),
		"name": "Heartblood", "max_rank": 10, "base_cost": 30, "prereqs": {},
		"per_rank": {"max_hp_flat": 15.0},
		"text": "+15 max life per rank.",
	},
	"endurance": {
		"branch": "vitality", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(0, 0),
		"name": "Iron Lungs", "max_rank": 10, "base_cost": 30, "prereqs": {},
		"per_rank": {"stamina": 120.0, "stamina_regen": 0.08},
		"text": "+120 max stamina & +8% recovery per rank.",
	},
	"cast_haste": {
		"branch": "vitality", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(180, 0),
		"name": "Arcane Cadence", "max_rank": 10, "base_cost": 38, "prereqs": {},
		"per_rank": {"cast_speed_mult": 0.06, "skill_cd_mult": -0.04},
		"text": "+6% cast speed & -4% skill cooldown per rank.",
	},
	"armor_skin": {
		"branch": "vitality", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(-340, -150),
		"name": "Stone Guard", "max_rank": 8, "base_cost": 48, "prereqs": {"vitality": 1},
		"per_rank": {"damage_taken_mult": -0.04},
		"text": "-4% all damage taken per rank.",
	},
	"vit_bloodrush": {
		"branch": "vitality", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-160, -150),
		"name": "Bloodrush", "max_rank": 5, "base_cost": 60, "prereqs": {"vitality": 1},
		"per_rank": {"damage_on_kill": 0.14, "move_mult": 0.03},
		"text": "+14% damage for 4s after a kill & +3% move speed per rank.",
	},
	"vit_second_wind": {
		"branch": "vitality", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(20, -150),
		"name": "Second Wind", "max_rank": 6, "base_cost": 50, "prereqs": {"endurance": 1},
		"per_rank": {"stamina_on_kill": 35.0, "max_stamina_mult": 0.06},
		"text": "+35 stamina on kill & +6% base max stamina per rank.",
	},
	"vit_heavy_purse": {
		"branch": "vitality", "tier": 1, "kind": "passive", "shape": "minor", "pos": Vector2(210, -150),
		"name": "Heavy Purse", "max_rank": 6, "base_cost": 55, "prereqs": {"cast_haste": 1},
		"per_rank": {"currency_mult": 0.10},
		"text": "+10% gold earned per rank.",
	},
	"vit_luck": {
		"branch": "vitality", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(390, -150),
		"name": "Fortune's Favor", "max_rank": 5, "base_cost": 75, "prereqs": {"vit_heavy_purse": 1},
		"per_rank": {"luck": 1.0, "chest_chance": 0.04},
		"text": "+1 luck & +4% extra chest chance per rank.",
	},
	"vit_thick_blood": {
		"branch": "vitality", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(-340, -345),
		"name": "Giant's Blood", "max_rank": 5, "base_cost": 95, "prereqs": {"armor_skin": 1},
		"per_rank": {"max_hp_mult": 0.08, "damage_taken_flat": -1.0},
		"text": "+8% max life & -1 incoming damage per hit per rank.",
	},
	"the_boys": {
		"branch": "vitality", "tier": 2, "kind": "skill", "shape": "skill", "skill": "the_boys", "pos": Vector2(-90, -355),
		"name": "The Bois", "max_rank": 10, "base_cost": 180, "prereqs": {"vitality": 2, "endurance": 2},
		"text": "Summon exact copies of yourself with all active spells, gear, and bonuses. Requires Heartblood & Iron Lungs Lv 2.",
	},
	"temporal_afterimage": {
		"branch": "vitality", "tier": 2, "kind": "skill", "shape": "skill", "skill": "temporal_afterimage", "pos": Vector2(-25, -250),
		"name": "Temporal Afterimage", "max_rank": 10, "base_cost": 95, "prereqs": {"cast_haste": 1},
		"text": "Leave a stationary ghostly clone for 6s (+0.5s/rank). Takes 300% increased damage, deals 25% damage, and fights with your normal attack + 1 random skill.",
	},
	"spectral_orbit": {
		"branch": "vitality", "tier": 2, "kind": "skill", "shape": "skill", "skill": "spectral_orbit", "pos": Vector2(225, -250),
		"name": "Spectral Orbit", "max_rank": 10, "base_cost": 105, "prereqs": {"vit_second_wind": 1},
		"text": "Activate a 12s (+1s/rank) gyroscope aura: every attack, spell, and multishot projectile spawns a piercing spectral weapon on a tilted 3D electron-shell orbital plane shredding ground & aerial foes.",
	},
	"vit_first_light": {
		"branch": "vitality", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(115, -345),
		"name": "First Light", "max_rank": 5, "base_cost": 95, "prereqs": {"vit_second_wind": 1},
		"per_rank": {"damage_fresh": 0.14, "stamina_regen": 0.06},
		"text": "+14% damage at 75%+ stamina & +6% recovery per rank.",
	},
	"vit_prospector": {
		"branch": "vitality", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(330, -345),
		"name": "Prospector", "max_rank": 5, "base_cost": 110, "prereqs": {"vit_luck": 1},
		"per_rank": {"chest_chance": 0.08, "currency_mult": 0.08},
		"text": "+8% extra chest chance & +8% gold earned per rank.",
	},
	"vit_sky_leap": {
		"branch": "vitality", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(520, -245),
		"name": "Windwalker Leap", "max_rank": 4, "base_cost": 115, "prereqs": {"vit_luck": 1},
		"per_rank": {"trigger_fly_on_jump": 0.05, "move_mult": 0.04},
		"text": "+5% chance on jump to trigger Fly & +4% move speed per rank.",
	},
	"vit_last_stand": {
		"branch": "vitality", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(-280, -525),
		"name": "Last Stand", "max_rank": 4, "base_cost": 145, "prereqs": {"vit_thick_blood": 1},
		"per_rank": {"damage_wounded": 0.18, "flat_heal_on_kill": 2.0},
		"text": "+18% damage below half life & +2 life on kill per rank.",
	},
	"vit_omni_power": {
		"branch": "vitality", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(-40, -535),
		"name": "Polymath", "max_rank": 4, "base_cost": 185, "prereqs": {"the_boys": 1},
		"per_rank": {"damage_mult": 0.12, "all_skills": 1.0},
		"text": "+12% all damage & +1 to all skills per rank.",
	},
	"vit_grace": {
		"branch": "vitality", "tier": 3, "kind": "passive", "shape": "minor", "pos": Vector2(180, -525),
		"name": "Fleet Foot", "max_rank": 5, "base_cost": 125, "prereqs": {"vit_first_light": 1},
		"per_rank": {"move_mult": 0.05, "dodge_chance": 0.04},
		"text": "+5% move speed & +4% dodge chance per rank.",
	},
	"vit_gilded_hoard": {
		"branch": "vitality", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(390, -525),
		"name": "Merchant King", "max_rank": 4, "base_cost": 165, "prereqs": {"vit_prospector": 1},
		"per_rank": {"currency_mult": 0.15, "luck": 1.0},
		"text": "+15% gold earned & +1 luck per rank.",
	},
	"vit_ascend": {
		"branch": "vitality", "tier": 4, "kind": "passive", "shape": "notable", "pos": Vector2(-40, -695),
		"name": "Paragon", "max_rank": 3, "base_cost": 270, "prereqs": {"vit_omni_power": 1},
		"per_rank": {"max_hp_mult": 0.10, "damage_mult": 0.12, "crit_chance": 0.04},
		"text": "+10% max life, +12% damage & +4% crit chance per rank.",
	},
	"ks_juggernaut": {
		"branch": "vitality", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(-330, -695),
		"name": "Juggernaut", "max_rank": 1, "base_cost": 360, "prereqs": {"vit_last_stand": 1},
		"per_rank": {"max_hp_flat": 90.0, "damage_taken_mult": -0.14, "move_mult": -0.10},
		"text": "KEYSTONE: +90 max life, -14% damage taken, -10% move speed.",
	},
	"ks_relentless": {
		"branch": "vitality", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(180, -695),
		"name": "Relentless", "max_rank": 1, "base_cost": 350, "prereqs": {"vit_grace": 1},
		"per_rank": {"stamina": 320.0, "stamina_regen": 0.25, "damage_fresh": 0.18, "max_hp_mult": -0.10},
		"text": "KEYSTONE: +320 stamina, +25% regen, +18% dmg fresh, -10% max HP.",
	},
	"ks_midas": {
		"branch": "vitality", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(430, -695),
		"name": "Midas Touch", "max_rank": 1, "base_cost": 340, "prereqs": {"vit_gilded_hoard": 1},
		"per_rank": {"currency_mult": 0.40, "luck": 3.0, "chest_chance": 0.15, "max_hp_mult": -0.15},
		"text": "KEYSTONE: +40% gold, +3 luck, +15% chest chance, -15% max life.",
	},

	# =========================================================================
	# PEDDLER — 16 nodes (Rarer shop stock, more items, cheaper/free rerolls, Forge deals, 3 KS)
	# =========================================================================
	"peddler_haggle": {
		"branch": "peddler", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(0, 0),
		"name": "Silver Tongue", "max_rank": 8, "base_cost": 30, "prereqs": {},
		"per_rank": {"shop_discount": 0.04},
		"text": "4% cheaper Peddler weapons, armor, jewelry, and supplies per rank.",
	},
	"peddler_reroll_cut": {
		"branch": "peddler", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-210, 0),
		"name": "Marked Dice", "max_rank": 6, "base_cost": 35, "prereqs": {},
		"per_rank": {"reroll_discount": 0.08},
		"text": "-8% Peddler reroll cost per rank (stacks up to -70%).",
	},
	"peddler_appraise": {
		"branch": "peddler", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(210, 0),
		"name": "Appraiser's Eye", "max_rank": 6, "base_cost": 35, "prereqs": {},
		"per_rank": {"peddler_rarity_bonus": 0.12, "sell_value_mult": 0.10},
		"text": "+12% chance for rarer Peddler armor & weapons and +10% gear sell gold per rank.",
	},
	"peddler_more_gear": {
		"branch": "peddler", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-340, -165),
		"name": "Wide Pack", "max_rank": 4, "base_cost": 75, "prereqs": {"peddler_reroll_cut": 1},
		"per_rank": {"peddler_extra_gear": 1.0, "peddler_rarity_bonus": 0.06},
		"text": "+1 extra armor/jewelry item stocked at every Peddler & +6% rarer stock per rank.",
	},
	"peddler_more_weapons": {
		"branch": "peddler", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-110, -165),
		"name": "Armory Cart", "max_rank": 4, "base_cost": 75, "prereqs": {"peddler_haggle": 1},
		"per_rank": {"peddler_extra_weapons": 1.0, "peddler_rarity_bonus": 0.06},
		"text": "+1 extra weapon stocked at every Peddler & +6% rarer stock per rank.",
	},
	"peddler_fine_armor": {
		"branch": "peddler", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(115, -165),
		"name": "Gilded Plate", "max_rank": 5, "base_cost": 70, "prereqs": {"peddler_haggle": 1},
		"per_rank": {"peddler_rarity_bonus": 0.18, "luck": 1.0},
		"text": "+18% chance for rarer Peddler armor & weapons and +1 luck per rank.",
	},
	"peddler_forge_deal": {
		"branch": "peddler", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(345, -165),
		"name": "Smith's Patron", "max_rank": 5, "base_cost": 65, "prereqs": {"peddler_appraise": 1},
		"per_rank": {"forge_discount": 0.10},
		"text": "-10% Forge weapon upgrade & reforge gold costs per rank.",
	},
	"peddler_free_roll": {
		"branch": "peddler", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(-320, -345),
		"name": "House Comp", "max_rank": 3, "base_cost": 125, "prereqs": {"peddler_more_gear": 1},
		"per_rank": {"free_rerolls": 1.0, "reroll_discount": 0.06},
		"text": "+1 FREE Peddler reroll on every floor & -6% reroll cost per rank.",
	},
	"peddler_smuggler": {
		"branch": "peddler", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(-80, -345),
		"name": "Black Market", "max_rank": 4, "base_cost": 130, "prereqs": {"peddler_more_weapons": 1},
		"per_rank": {"peddler_unique_chance": 0.10, "peddler_rarity_bonus": 0.10},
		"text": "+10% Chase Unique chance in Peddler stock (weapons & armor) & +10% rarer stock per rank.",
	},
	"peddler_broker": {
		"branch": "peddler", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(145, -345),
		"name": "Broker's Cut", "max_rank": 4, "base_cost": 120, "prereqs": {"peddler_fine_armor": 1},
		"per_rank": {"sell_value_mult": 0.20, "currency_mult": 0.12},
		"text": "+20% gold from selling chest gear & +12% gold earned per rank.",
	},
	"peddler_master_smith": {
		"branch": "peddler", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(360, -345),
		"name": "Master Anvil", "max_rank": 3, "base_cost": 135, "prereqs": {"peddler_forge_deal": 1},
		"per_rank": {"forge_discount": 0.12, "peddler_extra_weapons": 1.0},
		"text": "-12% Forge upgrade/reforge costs & +1 extra weapon stocked at every Peddler per rank.",
	},
	"peddler_caravan": {
		"branch": "peddler", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(-210, -520),
		"name": "Grand Caravan", "max_rank": 3, "base_cost": 185, "prereqs": {"peddler_free_roll": 1, "peddler_smuggler": 1},
		"per_rank": {"peddler_extra_weapons": 1.0, "peddler_extra_gear": 1.0, "reroll_discount": 0.10},
		"text": "+1 extra weapon, +1 extra armor/jewelry & -10% reroll cost at every Peddler per rank.",
	},
	"peddler_collector": {
		"branch": "peddler", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(210, -520),
		"name": "Relic Collector", "max_rank": 3, "base_cost": 190, "prereqs": {"peddler_broker": 1, "peddler_master_smith": 1},
		"per_rank": {"peddler_unique_chance": 0.14, "peddler_rarity_bonus": 0.20, "luck": 2.0},
		"text": "+14% Unique Peddler chance, +20% rarer Peddler stock & +2 luck per rank.",
	},
	"ks_guild_charter": {
		"branch": "peddler", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(-340, -700),
		"name": "Guild Charter", "max_rank": 1, "base_cost": 340, "prereqs": {"peddler_caravan": 1},
		"per_rank": {"free_rerolls": 2.0, "reroll_discount": 0.25, "peddler_extra_weapons": 2.0, "peddler_extra_gear": 2.0},
		"text": "KEYSTONE: +2 FREE rerolls per floor, -25% reroll cost, +2 extra weapons & +2 extra armor/jewelry at every Peddler.",
	},
	"ks_royal_vault": {
		"branch": "peddler", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(0, -700),
		"name": "Royal Vault", "max_rank": 1, "base_cost": 380, "prereqs": {"peddler_caravan": 1, "peddler_collector": 1},
		"per_rank": {"peddler_unique_chance": 1.0, "peddler_rarity_bonus": 0.60, "shop_discount": 0.25},
		"text": "KEYSTONE: Peddler ALWAYS stocks a Chase Unique showcase, +60% rarer armor & weapons, +25% shop discount.",
	},
	"ks_golden_anvil": {
		"branch": "peddler", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(340, -700),
		"name": "Golden Anvil", "max_rank": 1, "base_cost": 350, "prereqs": {"peddler_collector": 1},
		"per_rank": {"forge_discount": 0.35, "sell_value_mult": 0.45, "currency_mult": 0.25},
		"text": "KEYSTONE: -35% Forge upgrade & reforge costs, +45% gear/chest sell gold, +25% gold earned.",
	},

	# =========================================================================
	# PORTALS — 16 nodes (Risk Shrine "2x-5x totem" chance, 3x-5x weights, Blood Arenas, Chest upgrades, 3 KS)
	# =========================================================================
	"portal_totem_call": {
		"branch": "portals", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(-210, 0),
		"name": "Totem Beacon", "max_rank": 6, "base_cost": 32, "prereqs": {},
		"per_rank": {"portal_shrine_chance": 0.12},
		"text": "+12% chance for a 2x/3x/4x/5x Risk Shrine totem to spawn beside exit portals per rank (base 35%).",
	},
	"portal_arena_call": {
		"branch": "portals", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(0, 0),
		"name": "Blood Gate", "max_rank": 6, "base_cost": 32, "prereqs": {},
		"per_rank": {"portal_arena_chance": 0.12},
		"text": "+12% chance for optional Blood Arena bonus portals to spawn beside exit gates per rank (base 25%).",
	},
	"portal_bounty": {
		"branch": "portals", "tier": 0, "kind": "passive", "shape": "minor", "pos": Vector2(210, 0),
		"name": "Wayfarer's Tithe", "max_rank": 6, "base_cost": 35, "prereqs": {},
		"per_rank": {"portal_clear_gold_mult": 0.12, "currency_mult": 0.05},
		"text": "+12% floor clear gold & +5% all gold earned per rank.",
	},
	"portal_escalate": {
		"branch": "portals", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-345, -165),
		"name": "Rift Escalation", "max_rank": 5, "base_cost": 70, "prereqs": {"portal_totem_call": 1},
		"per_rank": {"portal_high_risk_weight": 0.25, "portal_shrine_chance": 0.08},
		"text": "+25% weight for 3x/4x/5x Risk Shrines & +8% Risk Shrine spawn chance per rank.",
	},
	"portal_chest_grade": {
		"branch": "portals", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(-115, -165),
		"name": "Gilded Totems", "max_rank": 5, "base_cost": 70, "prereqs": {"portal_totem_call": 1},
		"per_rank": {"portal_chest_rarity": 0.15, "portal_risk_gold_mult": 0.10},
		"text": "+15% chance to upgrade Risk Shrine Chests +1 rarity tier & +10% kill/clear gold on Risk floors per rank.",
	},
	"portal_arena_spoils": {
		"branch": "portals", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(115, -165),
		"name": "Gladiator's Purse", "max_rank": 5, "base_cost": 70, "prereqs": {"portal_arena_call": 1},
		"per_rank": {"portal_arena_gold_mult": 0.18, "luck": 1.0},
		"text": "+18% Blood Arena bonus gold (kills, clear & hoard) & +1 luck per rank.",
	},
	"portal_wayfarer": {
		"branch": "portals", "tier": 1, "kind": "passive", "shape": "notable", "pos": Vector2(345, -165),
		"name": "Rift Tempered", "max_rank": 5, "base_cost": 65, "prereqs": {"portal_bounty": 1},
		"per_rank": {"portal_risk_dr": 0.05, "portal_risk_move_mult": 0.05},
		"text": "-5% damage taken & +5% move speed while fighting on Risk Shrine or Blood Arena floors per rank.",
	},
	"portal_double_totem": {
		"branch": "portals", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(-345, -345),
		"name": "Totem Convergence", "max_rank": 4, "base_cost": 120, "prereqs": {"portal_escalate": 1},
		"per_rank": {"portal_shrine_chance": 0.15, "portal_risk_gold_mult": 0.15, "portal_high_risk_weight": 0.20},
		"text": "+15% Risk Shrine spawn chance, +15% Risk floor gold & +20% 3x-5x totem weight per rank.",
	},
	"portal_extra_chest": {
		"branch": "portals", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(-115, -345),
		"name": "Rift Plunder", "max_rank": 4, "base_cost": 125, "prereqs": {"portal_chest_grade": 1},
		"per_rank": {"portal_extra_chest_chance": 0.14, "chest_chance": 0.06},
		"text": "+14% chance for a bonus gear chest on EVERY cleared floor & +6% milestone bonus chest chance per rank.",
	},
	"portal_blood_hoard": {
		"branch": "portals", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(115, -345),
		"name": "Pit Challenger", "max_rank": 4, "base_cost": 120, "prereqs": {"portal_arena_spoils": 1},
		"per_rank": {"portal_arena_chance": 0.16, "portal_arena_gold_mult": 0.15, "portal_risk_dr": 0.03},
		"text": "+16% Blood Arena portal chance, +15% Blood Arena gold & -3% juiced-floor damage taken per rank.",
	},
	"portal_boss_tribute": {
		"branch": "portals", "tier": 2, "kind": "passive", "shape": "notable", "pos": Vector2(345, -345),
		"name": "Warden's Tribute", "max_rank": 4, "base_cost": 125, "prereqs": {"portal_wayfarer": 1},
		"per_rank": {"portal_clear_gold_mult": 0.22, "portal_chest_rarity": 0.12, "luck": 1.0},
		"text": "+22% floor clear gold, +12% Risk Chest rarity upgrade chance & +1 luck per rank.",
	},
	"portal_high_rift": {
		"branch": "portals", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(-210, -520),
		"name": "Apex Totems", "max_rank": 3, "base_cost": 185, "prereqs": {"portal_double_totem": 1, "portal_extra_chest": 1},
		"per_rank": {"portal_high_risk_weight": 0.40, "portal_chest_rarity": 0.20, "portal_risk_gold_mult": 0.15},
		"text": "+40% weight for 3x/4x/5x Risk Shrines, +20% Risk Chest upgrade chance & +15% Risk floor gold per rank.",
	},
	"portal_colosseum": {
		"branch": "portals", "tier": 3, "kind": "passive", "shape": "notable", "pos": Vector2(210, -520),
		"name": "Crimson Colosseum", "max_rank": 3, "base_cost": 185, "prereqs": {"portal_blood_hoard": 1, "portal_boss_tribute": 1},
		"per_rank": {"portal_arena_chance": 0.20, "portal_arena_gold_mult": 0.25, "portal_extra_chest_chance": 0.12},
		"text": "+20% Blood Arena portal chance, +25% Blood Arena gold & +12% bonus clear chest chance per rank.",
	},
	"ks_shrine_keeper": {
		"branch": "portals", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(-340, -700),
		"name": "Shrine Keeper", "max_rank": 1, "base_cost": 340, "prereqs": {"portal_high_rift": 1},
		"per_rank": {"portal_shrine_chance": 1.0, "portal_chest_rarity": 0.45, "portal_risk_gold_mult": 0.25},
		"text": "KEYSTONE: Risk Shrines ALWAYS spawn beside exit portals (100%), +45% Risk Chest rarity upgrade chance, +25% Risk floor gold.",
	},
	"ks_rift_overlord": {
		"branch": "portals", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(0, -700),
		"name": "Rift Overlord", "max_rank": 1, "base_cost": 380, "prereqs": {"portal_high_rift": 1, "portal_colosseum": 1},
		"per_rank": {"portal_high_risk_weight": 1.50, "portal_extra_chest_chance": 0.35, "portal_clear_gold_mult": 0.35, "portal_risk_enemy_hp": 0.15},
		"text": "KEYSTONE: +150% weight for 3x/4x/5x Risk Shrines, +35% bonus clear chest chance, +35% clear gold, +15% juiced monster HP.",
	},
	"ks_blood_sovereign": {
		"branch": "portals", "tier": 4, "kind": "passive", "shape": "keystone", "pos": Vector2(340, -700),
		"name": "Blood Sovereign", "max_rank": 1, "base_cost": 350, "prereqs": {"portal_colosseum": 1},
		"per_rank": {"portal_arena_chance": 1.0, "portal_arena_gold_mult": 0.50, "portal_risk_dr": 0.10, "portal_risk_move_mult": 0.10},
		"text": "KEYSTONE: Blood Arena portals ALWAYS spawn on eligible floors (100%), +50% Blood Arena gold, -10% dmg taken & +10% move speed on juiced floors.",
	},
}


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


static func gold_cost(id: String, current_rank: int) -> int:
	if not NODES.has(id):
		return 0
	var node: Dictionary = NODES[id]
	var tier := int(node.get("tier", 0))
	var growth := float(TIER_GROWTH.get(tier, 1.35))
	var base := float(node.base_cost)
	return maxi(1, roundi(base * pow(growth, float(maxi(0, current_rank)))))


static func refund_value(id: String, current_rank: int) -> int:
	if not NODES.has(id) or current_rank <= 0:
		return 0
	var paid := gold_cost(id, current_rank - 1)
	return maxi(1, roundi(float(paid) * REFUND_RATIO))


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


static func can_refund(id: String, ranks: Dictionary, granted: Dictionary = {}, gear_bonus: Dictionary = {}) -> bool:
	var cur := int(ranks.get(id, 0))
	if cur <= 0:
		return false
	var test_ranks := ranks.duplicate()
	test_ranks[id] = cur - 1
	for other_id: String in NODES:
		if int(ranks.get(other_id, 0)) <= 0:
			continue
		var reqs: Dictionary = NODES[other_id].prereqs
		if reqs.has(id):
			var have := int(test_ranks.get(id, 0)) + int(granted.get(id, 0)) + int(gear_bonus.get(id, 0))
			if have < int(reqs[id]):
				return false
	return true


static func missing_prereqs(id: String, ranks: Dictionary, granted: Dictionary = {}, gear_bonus: Dictionary = {}) -> Array[String]:
	var out: Array[String] = []
	if not NODES.has(id):
		return out
	var reqs: Dictionary = NODES[id].prereqs
	for req_id: String in reqs:
		var need := int(reqs[req_id])
		var have := int(ranks.get(req_id, 0)) + int(granted.get(req_id, 0)) + int(gear_bonus.get(req_id, 0))
		if have < need:
			out.append("%s Lv%d" % [str(NODES[req_id].name), need])
	return out


static func can_buy(id: String, ranks: Dictionary, granted: Dictionary = {}, gear_bonus: Dictionary = {}) -> bool:
	if not NODES.has(id):
		return false
	var current := int(ranks.get(id, 0))
	if current >= int(NODES[id].max_rank):
		return false
	return missing_prereqs(id, ranks, granted, gear_bonus).is_empty()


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


## Natural Lectern skill tree branch for the weapon currently held in the player's hands.
static func branch_for_weapon(weapon_id: String) -> String:
	match weapon_id:
		"staff_fire":
			return "pyromancy"
		"staff_bone":
			return "necromancy"
		"bow_twig", "bow_short", "bow_recurve", "bow_long", "xbow_heavy", "xbow_auto", \
				"dagger_ironwood", "dagger_iron", "dagger_throwing":
			return "marksman"
		"sword_makeshift", "sword_short", "sword_arming", "sword_great", \
				"mace_iron", "mace_maul", \
				"hatchet_makeshift", "axe_makeshift", "throwing_axe", "javelin_iron", \
				"club_makeshift", "branch_heavy":
			return "martial"
	if weapon_id.begins_with("staff_"):
		return "pyromancy"
	if weapon_id.begins_with("bow_") or weapon_id.begins_with("xbow_") or weapon_id.begins_with("dagger_"):
		return "marksman"
	if weapon_id.begins_with("sword_") or weapon_id.begins_with("mace_") or weapon_id.begins_with("axe_") or weapon_id.begins_with("hatchet_") \
			or weapon_id.begins_with("throwing_") or weapon_id.begins_with("javelin_"):
		return "martial"
	return "vitality"


## Default highlighted node when opening a branch for `weapon_id`.
static func default_node_for_weapon(weapon_id: String) -> String:
	match branch_for_weapon(weapon_id):
		"pyromancy": return "fireball"
		"necromancy": return "bone_spear"
		"martial": return "throw" if weapon_id in ["hatchet_makeshift", "axe_makeshift", "throwing_axe", "javelin_iron"] else "blade_dance"
		"dual_wield": return "dual_wield"
		"marksman": return "fan_of_knives" if weapon_id.begins_with("dagger_") else "ranged_power"
		_: return "vitality"
