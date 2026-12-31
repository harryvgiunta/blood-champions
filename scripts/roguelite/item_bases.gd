class_name ItemBases
extends RefCounted
## Path of Exile-style base item ladder:
## - T0 Starter (nerfed Floor 1 issue)
## - T1 Crude -> T2 Iron -> T3 Steel -> T4 Veteran (extensive middle layer, Floors 1-18)
## - T5 Masterwork -> T6 Pinnacle (today's full weapons, earned at Late Act 4-5 & Loops!)
##
## Every base carries honest base damage, base speed, base crit chance, an ilvl
## drop window, and PoE-style Base Implicits. Visuals map cleanly onto existing
## `PlayerState.ITEMS` meshes with optional tier patina tinting.

const ArmorData = preload("res://scripts/armor_data.gd")

const MAX_BASE_TIER := 6

## Weapon base table: base_id -> definition.
## `arch` matches GearStats archetype ("sword"/"2h"/"mace"/"axe"/"jav"/"dagger"/"bow"/"xbow"/"staff_fire"/"staff_bone").
## `class_group` matches GearStats.class_group ("melee"/"dagger"/"ranged"/"staff").
const WEAPONS := {
	# --- T0: NERFED STARTERS ---
	"starter_sword_makeshift": {
		"name": "Makeshift Sword", "item_id": "sword_makeshift", "class_group": "melee", "arch": "melee",
		"tier": 0, "min_ilvl": 0, "max_ilvl": 0, "base_damage": 10.0, "base_speed": 1.0, "base_crit": 0.05,
		"implicits": [{"key": "crit_chance", "val": 0.02}],
	},
	"starter_bow_twig": {
		"name": "Twig Bow", "item_id": "bow_twig", "class_group": "ranged", "arch": "bow",
		"tier": 0, "min_ilvl": 0, "max_ilvl": 0, "base_damage": 11.0, "base_speed": 0.95, "base_crit": 0.05,
		"implicits": [],
	},
	"starter_staff_gnarled": {
		"name": "Gnarled Staff", "item_id": "staff_makeshift", "class_group": "staff", "arch": "staff",
		"tier": 0, "min_ilvl": 0, "max_ilvl": 0, "base_damage": 10.0, "base_speed": 1.0, "base_crit": 0.05,
		"implicits": [],
	},

	# --- 1H SWORDS (T1 -> T6) ---
	"sword_rusted_short": {
		"name": "Rusted Shortsword", "item_id": "sword_short", "class_group": "melee", "arch": "melee",
		"tier": 1, "min_ilvl": 1, "max_ilvl": 5, "base_damage": 12.0, "base_speed": 1.00, "base_crit": 0.05,
		"implicits": [{"key": "crit_chance", "val": 0.02}],
	},
	"sword_chipped_blade": {
		"name": "Chipped Camp Blade", "item_id": "sword_arming", "class_group": "melee", "arch": "melee",
		"tier": 1, "min_ilvl": 1, "max_ilvl": 5, "base_damage": 13.0, "base_speed": 0.96, "base_crit": 0.05,
		"implicits": [{"key": "melee_damage_mult", "val": 0.03}],
	},
	"sword_iron_short": {
		"name": "Iron Shortsword", "item_id": "sword_short", "class_group": "melee", "arch": "melee",
		"tier": 2, "min_ilvl": 4, "max_ilvl": 9, "base_damage": 16.0, "base_speed": 1.02, "base_crit": 0.055,
		"implicits": [{"key": "crit_chance", "val": 0.03}],
	},
	"sword_iron_arming": {
		"name": "Iron Arming Blade", "item_id": "sword_arming", "class_group": "melee", "arch": "melee",
		"tier": 2, "min_ilvl": 4, "max_ilvl": 9, "base_damage": 18.0, "base_speed": 0.97, "base_crit": 0.055,
		"implicits": [{"key": "melee_damage_mult", "val": 0.04}],
	},
	"sword_steel_short": {
		"name": "Steel Shortsword", "item_id": "sword_short", "class_group": "melee", "arch": "melee",
		"tier": 3, "min_ilvl": 8, "max_ilvl": 14, "base_damage": 21.0, "base_speed": 1.04, "base_crit": 0.06,
		"implicits": [{"key": "crit_chance", "val": 0.04}],
	},
	"sword_steel_arming": {
		"name": "Steel Arming Sword", "item_id": "sword_arming", "class_group": "melee", "arch": "melee",
		"tier": 3, "min_ilvl": 8, "max_ilvl": 14, "base_damage": 23.0, "base_speed": 0.98, "base_crit": 0.06,
		"implicits": [{"key": "melee_damage_mult", "val": 0.05}],
	},
	"sword_veteran_short": {
		"name": "Tempered Gladius", "item_id": "sword_short", "class_group": "melee", "arch": "melee",
		"tier": 4, "min_ilvl": 13, "max_ilvl": 19, "base_damage": 26.0, "base_speed": 1.06, "base_crit": 0.065,
		"implicits": [{"key": "crit_chance", "val": 0.05}],
	},
	"sword_knight_arming": {
		"name": "Knight's Arming Sword", "item_id": "sword_arming", "class_group": "melee", "arch": "melee",
		"tier": 4, "min_ilvl": 13, "max_ilvl": 19, "base_damage": 29.0, "base_speed": 1.00, "base_crit": 0.065,
		"implicits": [{"key": "melee_damage_mult", "val": 0.06}],
	},
	"sword_master_short": {
		"name": "Shortsword", "item_id": "sword_short", "class_group": "melee", "arch": "melee",
		"tier": 5, "min_ilvl": 18, "max_ilvl": 26, "base_damage": 33.0, "base_speed": 1.08, "base_crit": 0.07,
		"implicits": [{"key": "crit_chance", "val": 0.06}],
	},
	"sword_master_arming": {
		"name": "Arming Sword", "item_id": "sword_arming", "class_group": "melee", "arch": "melee",
		"tier": 5, "min_ilvl": 18, "max_ilvl": 26, "base_damage": 37.0, "base_speed": 1.00, "base_crit": 0.07,
		"implicits": [{"key": "melee_damage_mult", "val": 0.08}],
	},
	"sword_runeblade": {
		"name": "Runeblade Gladius", "item_id": "sword_short", "class_group": "melee", "arch": "melee",
		"tier": 6, "min_ilvl": 24, "max_ilvl": 60, "base_damage": 40.0, "base_speed": 1.10, "base_crit": 0.075,
		"implicits": [{"key": "crit_chance", "val": 0.07}],
	},
	"sword_godslayer_1h": {
		"name": "Godslayer Longsword", "item_id": "sword_arming", "class_group": "melee", "arch": "melee",
		"tier": 6, "min_ilvl": 24, "max_ilvl": 60, "base_damage": 44.0, "base_speed": 1.02, "base_crit": 0.075,
		"implicits": [{"key": "melee_damage_mult", "val": 0.10}],
	},

	# --- 2H GREATSWORDS (T1 -> T6) ---
	"gs_notched": {
		"name": "Notched Broadsword", "item_id": "sword_great", "class_group": "melee", "arch": "melee",
		"tier": 1, "min_ilvl": 1, "max_ilvl": 5, "base_damage": 18.0, "base_speed": 0.92, "base_crit": 0.05,
		"implicits": [{"key": "melee_reach", "val": 0.10}],
	},
	"gs_iron_claymore": {
		"name": "Iron Claymore", "item_id": "sword_great", "class_group": "melee", "arch": "melee",
		"tier": 2, "min_ilvl": 4, "max_ilvl": 9, "base_damage": 24.0, "base_speed": 0.94, "base_crit": 0.055,
		"implicits": [{"key": "melee_reach", "val": 0.14}, {"key": "knockback_mult", "val": 0.05}],
	},
	"gs_steel_great": {
		"name": "Steel Greatsword", "item_id": "sword_great", "class_group": "melee", "arch": "melee",
		"tier": 3, "min_ilvl": 8, "max_ilvl": 14, "base_damage": 31.0, "base_speed": 0.96, "base_crit": 0.06,
		"implicits": [{"key": "melee_reach", "val": 0.18}, {"key": "knockback_mult", "val": 0.08}],
	},
	"gs_bastard": {
		"name": "Bastard Greatsword", "item_id": "sword_great", "class_group": "melee", "arch": "melee",
		"tier": 4, "min_ilvl": 13, "max_ilvl": 19, "base_damage": 39.0, "base_speed": 0.98, "base_crit": 0.065,
		"implicits": [{"key": "melee_reach", "val": 0.22}, {"key": "knockback_mult", "val": 0.10}],
	},
	"gs_master": {
		"name": "Greatsword", "item_id": "sword_great", "class_group": "melee", "arch": "melee",
		"tier": 5, "min_ilvl": 18, "max_ilvl": 26, "base_damage": 48.0, "base_speed": 1.00, "base_crit": 0.07,
		"implicits": [{"key": "melee_reach", "val": 0.26}, {"key": "knockback_mult", "val": 0.12}],
	},
	"gs_runeforged": {
		"name": "Runeforged Zweihander", "item_id": "sword_great", "class_group": "melee", "arch": "melee",
		"tier": 6, "min_ilvl": 24, "max_ilvl": 60, "base_damage": 56.0, "base_speed": 1.02, "base_crit": 0.075,
		"implicits": [{"key": "melee_reach", "val": 0.30}, {"key": "knockback_mult", "val": 0.15}],
	},

	# --- 2H MACES & MAULS (T1 -> T6) ---
	"mace_bound_club": {
		"name": "Iron-Bound Club", "item_id": "mace_iron", "class_group": "melee", "arch": "melee",
		"tier": 1, "min_ilvl": 1, "max_ilvl": 5, "base_damage": 16.0, "base_speed": 0.94, "base_crit": 0.05,
		"implicits": [{"key": "knockback_mult", "val": 0.10}],
	},
	"mace_spiked_cudgel": {
		"name": "Spiked Cudgel", "item_id": "mace_iron", "class_group": "melee", "arch": "melee",
		"tier": 2, "min_ilvl": 4, "max_ilvl": 9, "base_damage": 22.0, "base_speed": 0.95, "base_crit": 0.05,
		"implicits": [{"key": "knockback_mult", "val": 0.14}, {"key": "melee_reach", "val": 0.08}],
	},
	"mace_flanged": {
		"name": "Flanged War Mace", "item_id": "mace_iron", "class_group": "melee", "arch": "melee",
		"tier": 3, "min_ilvl": 8, "max_ilvl": 14, "base_damage": 29.0, "base_speed": 0.96, "base_crit": 0.055,
		"implicits": [{"key": "knockback_mult", "val": 0.18}, {"key": "melee_reach", "val": 0.12}],
	},
	"mace_veteran_star": {
		"name": "Iron Morningstar", "item_id": "mace_iron", "class_group": "melee", "arch": "melee",
		"tier": 4, "min_ilvl": 13, "max_ilvl": 19, "base_damage": 36.0, "base_speed": 0.97, "base_crit": 0.055,
		"implicits": [{"key": "knockback_mult", "val": 0.22}, {"key": "melee_reach", "val": 0.16}],
	},
	"mace_master_star": {
		"name": "Spiked Morningstar", "item_id": "mace_iron", "class_group": "melee", "arch": "melee",
		"tier": 5, "min_ilvl": 18, "max_ilvl": 26, "base_damage": 46.0, "base_speed": 1.00, "base_crit": 0.06,
		"implicits": [{"key": "knockback_mult", "val": 0.25}, {"key": "melee_reach", "val": 0.20}],
	},
	"mace_war_maul": {
		"name": "Spiked War Maul", "item_id": "mace_maul", "class_group": "melee", "arch": "melee",
		"tier": 6, "min_ilvl": 24, "max_ilvl": 60, "base_damage": 60.0, "base_speed": 0.96, "base_crit": 0.065,
		"implicits": [{"key": "knockback_mult", "val": 0.35}, {"key": "melee_reach", "val": 0.28}, {"key": "melee_damage_mult", "val": 0.08}],
	},

	# --- 1H AXES (T1 -> T6) ---
	"axe_split": {
		"name": "Split Hatchet", "item_id": "throwing_axe", "class_group": "melee", "arch": "melee",
		"tier": 1, "min_ilvl": 1, "max_ilvl": 5, "base_damage": 9.0, "base_speed": 1.04, "base_crit": 0.05,
		"implicits": [{"key": "axe_throw_chance", "val": 0.05}],
	},
	"axe_woodsman": {
		"name": "Woodsman Axe", "item_id": "throwing_axe", "class_group": "melee", "arch": "melee",
		"tier": 2, "min_ilvl": 4, "max_ilvl": 9, "base_damage": 12.0, "base_speed": 1.06, "base_crit": 0.055,
		"implicits": [{"key": "axe_throw_chance", "val": 0.06}], "grants": {"throw": 1},
	},
	"axe_bearded": {
		"name": "Bearded War Axe", "item_id": "throwing_axe", "class_group": "melee", "arch": "melee",
		"tier": 3, "min_ilvl": 8, "max_ilvl": 14, "base_damage": 15.0, "base_speed": 1.08, "base_crit": 0.055,
		"implicits": [{"key": "axe_throw_chance", "val": 0.07}], "grants": {"throw": 1},
	},
	"axe_raider": {
		"name": "Raider's Cleaver", "item_id": "throwing_axe", "class_group": "melee", "arch": "melee",
		"tier": 4, "min_ilvl": 13, "max_ilvl": 19, "base_damage": 18.0, "base_speed": 1.10, "base_crit": 0.06,
		"implicits": [{"key": "axe_throw_chance", "val": 0.08}], "grants": {"throw": 1},
	},
	"axe_throwing_master": {
		"name": "Throwing Axe", "item_id": "throwing_axe", "class_group": "melee", "arch": "melee",
		"tier": 5, "min_ilvl": 18, "max_ilvl": 26, "base_damage": 21.0, "base_speed": 1.12, "base_crit": 0.065,
		"implicits": [{"key": "axe_throw_chance", "val": 0.10}], "grants": {"throw": 1},
	},
	"axe_stormcleaver": {
		"name": "Stormcleaver Axe", "item_id": "throwing_axe", "class_group": "melee", "arch": "melee",
		"tier": 6, "min_ilvl": 24, "max_ilvl": 60, "base_damage": 25.0, "base_speed": 1.14, "base_crit": 0.07,
		"implicits": [{"key": "axe_throw_chance", "val": 0.12}], "grants": {"throw": 1},
	},

	# --- 2H JAVELINS / SPEARS (T2 -> T6) ---
	"jav_ash": {
		"name": "Ashwood Spear", "item_id": "javelin_iron", "class_group": "melee", "arch": "melee",
		"tier": 2, "min_ilvl": 4, "max_ilvl": 9, "base_damage": 16.0, "base_speed": 0.90, "base_crit": 0.055,
		"implicits": [{"key": "melee_reach", "val": 0.18}], "grants": {"throw": 1},
	},
	"jav_steel": {
		"name": "Steel Pike-Spear", "item_id": "javelin_iron", "class_group": "melee", "arch": "melee",
		"tier": 3, "min_ilvl": 8, "max_ilvl": 14, "base_damage": 21.0, "base_speed": 0.92, "base_crit": 0.06,
		"implicits": [{"key": "melee_reach", "val": 0.24}], "grants": {"throw": 1},
	},
	"jav_war": {
		"name": "War Javelin", "item_id": "javelin_iron", "class_group": "melee", "arch": "melee",
		"tier": 4, "min_ilvl": 13, "max_ilvl": 19, "base_damage": 27.0, "base_speed": 0.94, "base_crit": 0.065,
		"implicits": [{"key": "melee_reach", "val": 0.32}], "grants": {"throw": 1},
	},
	"jav_iron_master": {
		"name": "Iron Javelin", "item_id": "javelin_iron", "class_group": "melee", "arch": "melee",
		"tier": 5, "min_ilvl": 18, "max_ilvl": 26, "base_damage": 34.0, "base_speed": 0.96, "base_crit": 0.07,
		"implicits": [{"key": "melee_reach", "val": 0.38}], "grants": {"throw": 1},
	},
	"jav_wyrmfang": {
		"name": "Wyrmfang Lance", "item_id": "javelin_iron", "class_group": "melee", "arch": "melee",
		"tier": 6, "min_ilvl": 24, "max_ilvl": 60, "base_damage": 42.0, "base_speed": 0.98, "base_crit": 0.075,
		"implicits": [{"key": "melee_reach", "val": 0.45}], "grants": {"throw": 1},
	},

	# --- DAGGERS (T1 -> T6) ---
	"dag_chipped": {
		"name": "Chipped Shiv", "item_id": "dagger_iron", "class_group": "dagger", "arch": "dagger",
		"tier": 1, "min_ilvl": 1, "max_ilvl": 5, "base_damage": 6.0, "base_speed": 1.15, "base_crit": 0.06,
		"implicits": [{"key": "local_crit_chance", "val": 0.04}],
	},
	"dag_iron_dirk": {
		"name": "Iron Dirk", "item_id": "dagger_iron", "class_group": "dagger", "arch": "dagger",
		"tier": 2, "min_ilvl": 4, "max_ilvl": 9, "base_damage": 8.0, "base_speed": 1.18, "base_crit": 0.065,
		"implicits": [{"key": "local_crit_chance", "val": 0.05}, {"key": "move_mult", "val": 0.02}],
	},
	"dag_steel_stiletto": {
		"name": "Steel Stiletto", "item_id": "dagger_iron", "class_group": "dagger", "arch": "dagger",
		"tier": 3, "min_ilvl": 8, "max_ilvl": 14, "base_damage": 10.0, "base_speed": 1.20, "base_crit": 0.07,
		"implicits": [{"key": "local_crit_chance", "val": 0.07}, {"key": "move_mult", "val": 0.03}],
	},
	"dag_assassin": {
		"name": "Assassin's Dirk", "item_id": "dagger_throwing", "class_group": "dagger", "arch": "dagger",
		"tier": 4, "min_ilvl": 13, "max_ilvl": 19, "base_damage": 12.0, "base_speed": 1.24, "base_crit": 0.075,
		"implicits": [{"key": "local_crit_chance", "val": 0.08}, {"key": "move_mult", "val": 0.04}],
	},
	"dag_master_iron": {
		"name": "Iron Dagger", "item_id": "dagger_iron", "class_group": "dagger", "arch": "dagger",
		"tier": 5, "min_ilvl": 18, "max_ilvl": 26, "base_damage": 14.0, "base_speed": 1.26, "base_crit": 0.08,
		"implicits": [{"key": "local_crit_chance", "val": 0.10}, {"key": "move_mult", "val": 0.05}],
	},
	"dag_master_throw": {
		"name": "Throwing Knife", "item_id": "dagger_throwing", "class_group": "dagger", "arch": "dagger",
		"tier": 5, "min_ilvl": 18, "max_ilvl": 26, "base_damage": 13.0, "base_speed": 1.32, "base_crit": 0.08,
		"implicits": [{"key": "local_crit_chance", "val": 0.10}, {"key": "move_mult", "val": 0.05}],
	},
	"dag_voidfang": {
		"name": "Voidfang Dirk", "item_id": "dagger_throwing", "class_group": "dagger", "arch": "dagger",
		"tier": 6, "min_ilvl": 24, "max_ilvl": 60, "base_damage": 17.0, "base_speed": 1.32, "base_crit": 0.085,
		"implicits": [{"key": "local_crit_chance", "val": 0.12}, {"key": "move_mult", "val": 0.06}],
	},

	# --- BOWS (T1 -> T6) ---
	"bow_sapling": {
		"name": "Sapling Shortbow", "item_id": "bow_short", "class_group": "ranged", "arch": "bow",
		"tier": 1, "min_ilvl": 1, "max_ilvl": 5, "base_damage": 13.0, "base_speed": 1.00, "base_crit": 0.05,
		"implicits": [{"key": "projectile_speed_mult", "val": 0.03}],
	},
	"bow_bent_flat": {
		"name": "Bent Flatbow", "item_id": "bow_recurve", "class_group": "ranged", "arch": "bow",
		"tier": 1, "min_ilvl": 1, "max_ilvl": 5, "base_damage": 16.0, "base_speed": 0.92, "base_crit": 0.05,
		"implicits": [{"key": "arrow_damage_mult", "val": 0.03}],
	},
	"bow_ash_short": {
		"name": "Ashwood Shortbow", "item_id": "bow_short", "class_group": "ranged", "arch": "bow",
		"tier": 2, "min_ilvl": 4, "max_ilvl": 9, "base_damage": 18.0, "base_speed": 1.02, "base_crit": 0.055,
		"implicits": [{"key": "projectile_speed_mult", "val": 0.05}],
	},
	"bow_yew_recurve": {
		"name": "Yew Bow", "item_id": "bow_recurve", "class_group": "ranged", "arch": "bow",
		"tier": 2, "min_ilvl": 4, "max_ilvl": 9, "base_damage": 23.0, "base_speed": 0.95, "base_crit": 0.055,
		"implicits": [{"key": "arrow_damage_mult", "val": 0.04}],
	},
	"bow_hunter_recurve": {
		"name": "Hunter's Recurve", "item_id": "bow_recurve", "class_group": "ranged", "arch": "bow",
		"tier": 3, "min_ilvl": 8, "max_ilvl": 14, "base_damage": 24.0, "base_speed": 1.04, "base_crit": 0.06,
		"implicits": [{"key": "bow_draw_mult", "val": 0.05}],
	},
	"bow_ash_war": {
		"name": "Ash Warbow", "item_id": "bow_long", "class_group": "ranged", "arch": "bow",
		"tier": 3, "min_ilvl": 8, "max_ilvl": 14, "base_damage": 32.0, "base_speed": 0.94, "base_crit": 0.06,
		"implicits": [{"key": "arrow_damage_mult", "val": 0.06}],
	},
	"bow_horned_recurve": {
		"name": "Horned Recurve", "item_id": "bow_recurve", "class_group": "ranged", "arch": "bow",
		"tier": 4, "min_ilvl": 13, "max_ilvl": 19, "base_damage": 30.0, "base_speed": 1.06, "base_crit": 0.065,
		"implicits": [{"key": "bow_draw_mult", "val": 0.07}],
	},
	"bow_heartwood": {
		"name": "Heartwood Bow", "item_id": "bow_long", "class_group": "ranged", "arch": "bow",
		"tier": 4, "min_ilvl": 13, "max_ilvl": 19, "base_damage": 42.0, "base_speed": 0.96, "base_crit": 0.065,
		"implicits": [{"key": "arrow_damage_mult", "val": 0.08}],
	},
	"bow_master_short": {
		"name": "Shortbow", "item_id": "bow_short", "class_group": "ranged", "arch": "bow",
		"tier": 5, "min_ilvl": 18, "max_ilvl": 26, "base_damage": 35.0, "base_speed": 1.08, "base_crit": 0.07,
		"implicits": [{"key": "bow_draw_mult", "val": 0.08}],
	},
	"bow_master_recurve": {
		"name": "Recurve", "item_id": "bow_recurve", "class_group": "ranged", "arch": "bow",
		"tier": 5, "min_ilvl": 18, "max_ilvl": 26, "base_damage": 38.0, "base_speed": 1.04, "base_crit": 0.07,
		"implicits": [{"key": "bow_draw_mult", "val": 0.06}, {"key": "crit_chance", "val": 0.04}],
	},
	"bow_master_long": {
		"name": "Longbow", "item_id": "bow_long", "class_group": "ranged", "arch": "bow",
		"tier": 5, "min_ilvl": 18, "max_ilvl": 26, "base_damage": 54.0, "base_speed": 0.98, "base_crit": 0.07,
		"implicits": [{"key": "arrow_damage_mult", "val": 0.10}],
	},
	"bow_tempest_recurve": {
		"name": "Tempest Recurve", "item_id": "bow_recurve", "class_group": "ranged", "arch": "bow",
		"tier": 6, "min_ilvl": 24, "max_ilvl": 60, "base_damage": 44.0, "base_speed": 1.10, "base_crit": 0.075,
		"implicits": [{"key": "bow_draw_mult", "val": 0.10}, {"key": "crit_chance", "val": 0.06}],
	},
	"bow_astral_long": {
		"name": "Astral Greatbow", "item_id": "bow_long", "class_group": "ranged", "arch": "bow",
		"tier": 6, "min_ilvl": 24, "max_ilvl": 60, "base_damage": 68.0, "base_speed": 1.00, "base_crit": 0.075,
		"implicits": [{"key": "arrow_damage_mult", "val": 0.12}, {"key": "damage_far_mult", "val": 0.10}],
	},

	# --- CROSSBOWS (T1 -> T6) ---
	"xbow_ratchet": {
		"name": "Ratchet Arbalest", "item_id": "xbow_heavy", "class_group": "ranged", "arch": "xbow",
		"tier": 1, "min_ilvl": 1, "max_ilvl": 5, "base_damage": 24.0, "base_speed": 0.92, "base_crit": 0.05,
		"implicits": [{"key": "knockback_mult", "val": 0.05}],
	},
	"xbow_crank": {
		"name": "Crank Repeater", "item_id": "xbow_auto", "class_group": "ranged", "arch": "xbow",
		"tier": 1, "min_ilvl": 1, "max_ilvl": 5, "base_damage": 5.0, "base_speed": 1.00, "base_crit": 0.05,
		"implicits": [{"key": "projectile_speed_mult", "val": 0.03}],
	},
	"xbow_iron_prod": {
		"name": "Iron Prod Crossbow", "item_id": "xbow_heavy", "class_group": "ranged", "arch": "xbow",
		"tier": 2, "min_ilvl": 4, "max_ilvl": 9, "base_damage": 34.0, "base_speed": 0.94, "base_crit": 0.055,
		"implicits": [{"key": "knockback_mult", "val": 0.08}],
	},
	"xbow_twin_gear": {
		"name": "Twin-Gear Repeater", "item_id": "xbow_auto", "class_group": "ranged", "arch": "xbow",
		"tier": 2, "min_ilvl": 4, "max_ilvl": 9, "base_damage": 7.0, "base_speed": 1.02, "base_crit": 0.055,
		"implicits": [{"key": "projectile_speed_mult", "val": 0.05}],
	},
	"xbow_steel_windlass": {
		"name": "Steel Windlass", "item_id": "xbow_heavy", "class_group": "ranged", "arch": "xbow",
		"tier": 3, "min_ilvl": 8, "max_ilvl": 14, "base_damage": 46.0, "base_speed": 0.96, "base_crit": 0.06,
		"implicits": [{"key": "knockback_mult", "val": 0.10}],
	},
	"xbow_drum": {
		"name": "Drum Repeater", "item_id": "xbow_auto", "class_group": "ranged", "arch": "xbow",
		"tier": 3, "min_ilvl": 8, "max_ilvl": 14, "base_damage": 9.0, "base_speed": 1.04, "base_crit": 0.06,
		"implicits": [{"key": "projectile_speed_mult", "val": 0.06}],
	},
	"xbow_siege": {
		"name": "Siege Crossbow", "item_id": "xbow_heavy", "class_group": "ranged", "arch": "xbow",
		"tier": 4, "min_ilvl": 13, "max_ilvl": 19, "base_damage": 60.0, "base_speed": 0.98, "base_crit": 0.065,
		"implicits": [{"key": "knockback_mult", "val": 0.12}, {"key": "crit_chance", "val": 0.04}],
	},
	"xbow_clockwork": {
		"name": "Clockwork Repeater", "item_id": "xbow_auto", "class_group": "ranged", "arch": "xbow",
		"tier": 4, "min_ilvl": 13, "max_ilvl": 19, "base_damage": 11.0, "base_speed": 1.06, "base_crit": 0.065,
		"implicits": [{"key": "projectile_speed_mult", "val": 0.08}],
	},
	"xbow_master_heavy": {
		"name": "Heavy Crossbow", "item_id": "xbow_heavy", "class_group": "ranged", "arch": "xbow",
		"tier": 5, "min_ilvl": 18, "max_ilvl": 26, "base_damage": 76.0, "base_speed": 1.00, "base_crit": 0.07,
		"implicits": [{"key": "knockback_mult", "val": 0.15}, {"key": "crit_chance", "val": 0.06}],
	},
	"xbow_master_auto": {
		"name": "Automatic Crossbow", "item_id": "xbow_auto", "class_group": "ranged", "arch": "xbow",
		"tier": 5, "min_ilvl": 18, "max_ilvl": 26, "base_damage": 13.5, "base_speed": 1.08, "base_crit": 0.07,
		"implicits": [{"key": "projectile_speed_mult", "val": 0.10}],
	},
	"xbow_arbiter": {
		"name": "Arbiter Arbalest", "item_id": "xbow_heavy", "class_group": "ranged", "arch": "xbow",
		"tier": 6, "min_ilvl": 24, "max_ilvl": 60, "base_damage": 94.0, "base_speed": 1.02, "base_crit": 0.075,
		"implicits": [{"key": "knockback_mult", "val": 0.20}, {"key": "crit_chance", "val": 0.08}],
	},
	"xbow_godstorm": {
		"name": "Godstorm Repeater", "item_id": "xbow_auto", "class_group": "ranged", "arch": "xbow",
		"tier": 6, "min_ilvl": 24, "max_ilvl": 60, "base_damage": 16.5, "base_speed": 1.12, "base_crit": 0.075,
		"implicits": [{"key": "projectile_speed_mult", "val": 0.12}, {"key": "attack_mult", "val": 0.05}],
	},

	# --- STAVES (FIRE & BONE, T1 -> T6) ---
	"staff_charred_stick": {
		"name": "Charred Stick", "item_id": "staff_fire", "class_group": "staff", "arch": "staff",
		"tier": 1, "min_ilvl": 1, "max_ilvl": 5, "base_damage": 13.0, "base_speed": 1.00, "base_crit": 0.05,
		"implicits": [{"key": "fire_damage_mult", "val": 0.03}], "grants": {"fireball": 1},
	},
	"staff_rib_rod": {
		"name": "Ribbed Rod", "item_id": "staff_bone", "class_group": "staff", "arch": "staff",
		"tier": 1, "min_ilvl": 1, "max_ilvl": 5, "base_damage": 13.0, "base_speed": 1.00, "base_crit": 0.05,
		"implicits": [{"key": "spell_damage_mult", "val": 0.03}], "grants": {"bone_spear": 1},
	},
	"staff_ashwood": {
		"name": "Ashwood Ember Staff", "item_id": "staff_fire", "class_group": "staff", "arch": "staff",
		"tier": 2, "min_ilvl": 4, "max_ilvl": 9, "base_damage": 18.0, "base_speed": 1.02, "base_crit": 0.055,
		"implicits": [{"key": "fire_damage_mult", "val": 0.05}], "grants": {"fireball": 1},
	},
	"staff_marrow": {
		"name": "Marrow Rod", "item_id": "staff_bone", "class_group": "staff", "arch": "staff",
		"tier": 2, "min_ilvl": 4, "max_ilvl": 9, "base_damage": 18.0, "base_speed": 1.02, "base_crit": 0.055,
		"implicits": [{"key": "spell_damage_mult", "val": 0.05}], "grants": {"bone_spear": 1},
	},
	"staff_hearthfire": {
		"name": "Hearthfire Staff", "item_id": "staff_fire", "class_group": "staff", "arch": "staff",
		"tier": 3, "min_ilvl": 8, "max_ilvl": 14, "base_damage": 25.0, "base_speed": 1.04, "base_crit": 0.06,
		"implicits": [{"key": "fire_damage_mult", "val": 0.07}], "grants": {"fireball": 1},
	},
	"staff_charnel": {
		"name": "Charnel Staff", "item_id": "staff_bone", "class_group": "staff", "arch": "staff",
		"tier": 3, "min_ilvl": 8, "max_ilvl": 14, "base_damage": 25.0, "base_speed": 1.04, "base_crit": 0.06,
		"implicits": [{"key": "spell_damage_mult", "val": 0.07}], "grants": {"bone_spear": 1},
	},
	"staff_embercore": {
		"name": "Embercore Spire", "item_id": "staff_fire", "class_group": "staff", "arch": "staff",
		"tier": 4, "min_ilvl": 13, "max_ilvl": 19, "base_damage": 33.0, "base_speed": 1.06, "base_crit": 0.065,
		"implicits": [{"key": "fire_damage_mult", "val": 0.09}], "grants": {"fireball": 1},
	},
	"staff_ossuary": {
		"name": "Ossuary Staff", "item_id": "staff_bone", "class_group": "staff", "arch": "staff",
		"tier": 4, "min_ilvl": 13, "max_ilvl": 19, "base_damage": 33.0, "base_speed": 1.06, "base_crit": 0.065,
		"implicits": [{"key": "spell_damage_mult", "val": 0.09}, {"key": "minion_life_mult", "val": 0.06}], "grants": {"bone_spear": 1},
	},
	"staff_master_fire": {
		"name": "Ember Staff", "item_id": "staff_fire", "class_group": "staff", "arch": "staff",
		"tier": 5, "min_ilvl": 18, "max_ilvl": 26, "base_damage": 42.0, "base_speed": 1.08, "base_crit": 0.07,
		"implicits": [{"key": "fire_damage_mult", "val": 0.11}], "grants": {"fireball": 1},
	},
	"staff_master_bone": {
		"name": "Bone Staff", "item_id": "staff_bone", "class_group": "staff", "arch": "staff",
		"tier": 5, "min_ilvl": 18, "max_ilvl": 26, "base_damage": 42.0, "base_speed": 1.08, "base_crit": 0.07,
		"implicits": [{"key": "spell_damage_mult", "val": 0.11}, {"key": "minion_life_mult", "val": 0.10}], "grants": {"bone_spear": 1, "raise_dead": 1},
	},
	"staff_solaris": {
		"name": "Solaris Greatstaff", "item_id": "staff_fire", "class_group": "staff", "arch": "staff",
		"tier": 6, "min_ilvl": 24, "max_ilvl": 60, "base_damage": 52.0, "base_speed": 1.10, "base_crit": 0.075,
		"implicits": [{"key": "fire_damage_mult", "val": 0.14}, {"key": "ability_radius", "val": 0.06}], "grants": {"fireball": 1},
	},
	"staff_sepulcher": {
		"name": "Sepulcher Archstaff", "item_id": "staff_bone", "class_group": "staff", "arch": "staff",
		"tier": 6, "min_ilvl": 24, "max_ilvl": 60, "base_damage": 52.0, "base_speed": 1.10, "base_crit": 0.075,
		"implicits": [{"key": "spell_damage_mult", "val": 0.14}, {"key": "minion_life_mult", "val": 0.15}], "grants": {"bone_spear": 1, "raise_dead": 1},
	},
}

## Shield bases (T1 -> T6).
const SHIELDS := {
	"shield_tattered_buckler": {
		"name": "Scrap Buckler", "item_id": "shield_buckler", "tier": 1, "min_ilvl": 1, "max_ilvl": 6,
		"implicits": [{"key": "passive_block_chance", "val": 0.06}],
	},
	"shield_plank_kite": {
		"name": "Banded Plank Shield", "item_id": "shield_kite", "tier": 1, "min_ilvl": 1, "max_ilvl": 6,
		"implicits": [{"key": "passive_block_chance", "val": 0.08}],
	},
	"shield_iron_buckler": {
		"name": "Iron Buckler", "item_id": "shield_buckler", "tier": 2, "min_ilvl": 5, "max_ilvl": 11,
		"implicits": [{"key": "passive_block_chance", "val": 0.08}, {"key": "crit_chance", "val": 0.02}],
	},
	"shield_iron_kite": {
		"name": "Iron Kite Shield", "item_id": "shield_kite", "tier": 2, "min_ilvl": 5, "max_ilvl": 11,
		"implicits": [{"key": "passive_block_chance", "val": 0.11}, {"key": "damage_taken_flat", "val": -1.0}],
	},
	"shield_steel_buckler": {
		"name": "Steel Buckler", "item_id": "shield_buckler", "tier": 3, "min_ilvl": 10, "max_ilvl": 17,
		"implicits": [{"key": "passive_block_chance", "val": 0.10}, {"key": "crit_chance", "val": 0.03}],
	},
	"shield_steel_kite": {
		"name": "Steel Kite Shield", "item_id": "shield_kite", "tier": 3, "min_ilvl": 10, "max_ilvl": 17,
		"implicits": [{"key": "passive_block_chance", "val": 0.14}, {"key": "damage_taken_flat", "val": -1.5}],
	},
	"shield_oak_tower": {
		"name": "Oakbound Tower Shield", "item_id": "shield_tower", "tier": 3, "min_ilvl": 10, "max_ilvl": 17,
		"implicits": [{"key": "passive_block_chance", "val": 0.16}, {"key": "max_hp_flat", "val": 12.0}],
	},
	"shield_veteran_kite": {
		"name": "Veteran Kite Shield", "item_id": "shield_kite", "tier": 4, "min_ilvl": 16, "max_ilvl": 23,
		"implicits": [{"key": "passive_block_chance", "val": 0.17}, {"key": "damage_taken_flat", "val": -2.0}],
	},
	"shield_iron_tower": {
		"name": "Bastion Tower Shield", "item_id": "shield_tower", "tier": 4, "min_ilvl": 16, "max_ilvl": 23,
		"implicits": [{"key": "passive_block_chance", "val": 0.20}, {"key": "max_hp_flat", "val": 20.0}, {"key": "damage_taken_flat", "val": -2.0}],
	},
	"shield_master_buckler": {
		"name": "Sunrim Buckler", "item_id": "shield_buckler", "tier": 5, "min_ilvl": 21, "max_ilvl": 60,
		"implicits": [{"key": "passive_block_chance", "val": 0.14}, {"key": "crit_chance", "val": 0.05}],
	},
	"shield_master_kite": {
		"name": "Aether Kite Shield", "item_id": "shield_kite", "tier": 5, "min_ilvl": 21, "max_ilvl": 60,
		"implicits": [{"key": "passive_block_chance", "val": 0.20}, {"key": "damage_taken_flat", "val": -3.0}],
	},
	"shield_master_tower": {
		"name": "Citadel Tower Shield", "item_id": "shield_tower", "tier": 6, "min_ilvl": 24, "max_ilvl": 60,
		"implicits": [{"key": "passive_block_chance", "val": 0.25}, {"key": "max_hp_flat", "val": 30.0}, {"key": "damage_taken_flat", "val": -3.0}],
	},
}

## Ring & Amulet PoE Base Implicits.
const JEWELRY := {
	"ring_iron": {
		"slot": "ring", "name": "Iron Ring", "item_id": "ring_blood", "tier": 1, "min_ilvl": 1, "max_ilvl": 14,
		"implicits": [{"key": "power", "val": 1.0}],
	},
	"ring_coral": {
		"slot": "ring", "name": "Coral Ring", "item_id": "ring_blood", "tier": 1, "min_ilvl": 1, "max_ilvl": 18,
		"implicits": [{"key": "max_hp_flat", "val": 10.0}],
	},
	"ring_paua": {
		"slot": "ring", "name": "Deepwell Ring", "item_id": "ring_blood", "tier": 1, "min_ilvl": 1, "max_ilvl": 18,
		"implicits": [{"key": "stamina", "val": 45.0}],
	},
	"ring_gold": {
		"slot": "ring", "name": "Gilt Ring", "item_id": "ring_blood", "tier": 2, "min_ilvl": 5, "max_ilvl": 25,
		"implicits": [{"key": "currency_mult", "val": 0.06}],
	},
	"ring_ruby": {
		"slot": "ring", "name": "Ember Ring", "item_id": "ring_blood", "tier": 3, "min_ilvl": 8, "max_ilvl": 30,
		"implicits": [{"key": "fire_damage_mult", "val": 0.06}],
	},
	"ring_diamond": {
		"slot": "ring", "name": "Keen Signet", "item_id": "ring_blood", "tier": 4, "min_ilvl": 13, "max_ilvl": 60,
		"implicits": [{"key": "crit_chance", "val": 0.04}],
	},
	"ring_blood_high": {
		"slot": "ring", "name": "Blood Signet", "item_id": "ring_blood", "tier": 5, "min_ilvl": 18, "max_ilvl": 60,
		"implicits": [{"key": "max_hp_flat", "val": 18.0}, {"key": "flat_heal_on_kill", "val": 2.0}],
	},
	"neck_jade": {
		"slot": "neck", "name": "Strider Amulet", "item_id": "neck_ember", "tier": 1, "min_ilvl": 1, "max_ilvl": 18,
		"implicits": [{"key": "move_mult", "val": 0.03}],
	},
	"neck_amber": {
		"slot": "neck", "name": "Vital Talisman", "item_id": "neck_ember", "tier": 1, "min_ilvl": 1, "max_ilvl": 18,
		"implicits": [{"key": "max_hp_flat", "val": 12.0}],
	},
	"neck_lapis": {
		"slot": "neck", "name": "Runic Pendant", "item_id": "neck_ember", "tier": 2, "min_ilvl": 5, "max_ilvl": 28,
		"implicits": [{"key": "spell_damage_mult", "val": 0.06}],
	},
	"neck_onyx": {
		"slot": "neck", "name": "Warden's Torque", "item_id": "neck_ember", "tier": 3, "min_ilvl": 10, "max_ilvl": 35,
		"implicits": [{"key": "power", "val": 2.0}, {"key": "max_hp_flat", "val": 12.0}],
	},
	"neck_citrine": {
		"slot": "neck", "name": "Quicksteel Choker", "item_id": "neck_ember", "tier": 4, "min_ilvl": 14, "max_ilvl": 60,
		"implicits": [{"key": "attack_mult", "val": 0.05}],
	},
	"neck_ember_high": {
		"slot": "neck", "name": "Heartfire Amulet", "item_id": "neck_ember", "tier": 5, "min_ilvl": 20, "max_ilvl": 60,
		"implicits": [{"key": "damage_mult", "val": 0.08}],
	},
}

## Armor base implicits per slot & tier so armor bases scale meaningfully alongside defense sets.
const ARMOR_TIER_NAMES := {
	"head": {1: "Battered Cap", 2: "Iron Cap", 3: "Steel Sallet", 4: "Veteran Helm", 5: "Warden Greathelm", 6: "Runeforged Crown"},
	"chest": {1: "Patched Jerkin", 2: "Riveted Hauberk", 3: "Tempered Cuirass", 4: "Knight's Plate", 5: "Warden Cuirass", 6: "Runeforged Aegis"},
	"hands": {1: "Worn Grips", 2: "Studded Gloves", 3: "Steel Vambraces", 4: "Veteran Gauntlets", 5: "Warden Gauntlets", 6: "Runeforged Fists"},
	"legs": {1: "Scrapped Greaves", 2: "Iron Chausses", 3: "Tempered Greaves", 4: "Knight's Cuisses", 5: "Warden Greaves", 6: "Runeforged Tassets"},
	"feet": {1: "Worn Boots", 2: "Iron-Shod Boots", 3: "Steel Sabatons", 4: "Veteran Striders", 5: "Warden Sabatons", 6: "Runeforged Treads"},
}

const ARMOR_IMPLICITS := {
	"head": {"key": "max_hp_flat", "per_tier": 4.0},
	"chest": {"key": "damage_taken_flat", "per_tier": -0.5},
	"hands": {"key": "power", "per_tier": 0.6},
	"legs": {"key": "stamina", "per_tier": 16.0},
	"feet": {"key": "move_mult", "per_tier": 0.012},
}

## Subtle visual metal/patina tint applied to held weapon meshes by base tier.
const TIER_PATINA := {
	0: Color(0.76, 0.72, 0.66),
	1: Color(0.78, 0.70, 0.64),
	2: Color(0.86, 0.87, 0.89),
	3: Color(0.95, 0.97, 1.00),
	4: Color(1.00, 0.94, 0.80),
	5: Color(1.00, 0.88, 0.66),
	6: Color(0.95, 0.82, 1.00),
}


static func base_tier_for_ilvl(ilvl: int) -> int:
	var lv := maxi(1, ilvl)
	if lv >= 24:
		return 6
	if lv >= 18:
		return 5
	if lv >= 13:
		return 4
	if lv >= 8:
		return 3
	if lv >= 4:
		return 2
	return 1


static func starter_base_for(item_id: String) -> Dictionary:
	for base_id: String in WEAPONS:
		var row: Dictionary = WEAPONS[base_id]
		if int(row.tier) == 0 and str(row.item_id) == item_id:
			var out := row.duplicate(true)
			out["base_id"] = base_id
			return out
	return {}


static func get_weapon(base_id: String) -> Dictionary:
	if WEAPONS.has(base_id):
		var out: Dictionary = (WEAPONS[base_id] as Dictionary).duplicate(true)
		out["base_id"] = base_id
		return out
	return {}


static func get_shield(base_id: String) -> Dictionary:
	if SHIELDS.has(base_id):
		var out: Dictionary = (SHIELDS[base_id] as Dictionary).duplicate(true)
		out["base_id"] = base_id
		return out
	return {}


static func get_jewelry(base_id: String) -> Dictionary:
	if JEWELRY.has(base_id):
		var out: Dictionary = (JEWELRY[base_id] as Dictionary).duplicate(true)
		out["base_id"] = base_id
		return out
	return {}


## Pick an ilvl-appropriate weapon base for `class_group` (or any class if empty),
## optionally filtered to a specific `visual_item_id`.
static func roll_weapon_base(rng: RandomNumberGenerator, ilvl: int, class_group: String = "",
		visual_item_id: String = "") -> Dictionary:
	var lv := maxi(1, ilvl)
	var target_tier := base_tier_for_ilvl(lv)
	var exact: Array[String] = []
	var near: Array[String] = []
	var fallback: Array[String] = []
	for base_id: String in WEAPONS:
		var row: Dictionary = WEAPONS[base_id]
		var t := int(row.tier)
		if t <= 0:
			continue
		if not class_group.is_empty() and str(row.class_group) != class_group:
			continue
		if not visual_item_id.is_empty() and str(row.item_id) != visual_item_id:
			continue
		fallback.append(base_id)
		var lo := int(row.min_ilvl)
		var hi := int(row.max_ilvl)
		if lv >= lo and lv <= hi:
			exact.append(base_id)
		elif lo <= lv and t >= maxi(1, target_tier - 1):
			near.append(base_id)
	var pool: Array[String] = exact if not exact.is_empty() else (near if not near.is_empty() else fallback)
	if pool.is_empty():
		return get_weapon("sword_rusted_short")
	# Weight slightly toward the current target tier while still letting -1 tier drop naturally.
	var total := 0.0
	var weights: Array[float] = []
	for base_id in pool:
		var t := int(WEAPONS[base_id].tier)
		var w := 1.8 if t == target_tier else (1.0 if t == target_tier - 1 else 0.55)
		weights.append(w)
		total += w
	var pick := rng.randf_range(0.0, total)
	for i in pool.size():
		pick -= weights[i]
		if pick <= 0.0:
			return get_weapon(pool[i])
	return get_weapon(pool[pool.size() - 1])


static func roll_shield_base(rng: RandomNumberGenerator, ilvl: int, visual_item_id: String = "") -> Dictionary:
	var lv := maxi(1, ilvl)
	var exact: Array[String] = []
	var fallback: Array[String] = []
	for base_id: String in SHIELDS:
		var row: Dictionary = SHIELDS[base_id]
		if not visual_item_id.is_empty() and str(row.item_id) != visual_item_id:
			continue
		fallback.append(base_id)
		if lv >= int(row.min_ilvl) and lv <= int(row.max_ilvl):
			exact.append(base_id)
	var pool: Array[String] = exact if not exact.is_empty() else fallback
	if pool.is_empty():
		return get_shield("shield_tattered_buckler")
	return get_shield(pool[rng.randi_range(0, pool.size() - 1)])


static func roll_jewelry_base(rng: RandomNumberGenerator, slot: String, ilvl: int) -> Dictionary:
	var lv := maxi(1, ilvl)
	var exact: Array[String] = []
	var fallback: Array[String] = []
	for base_id: String in JEWELRY:
		var row: Dictionary = JEWELRY[base_id]
		if str(row.slot) != slot:
			continue
		fallback.append(base_id)
		if lv >= int(row.min_ilvl) and lv <= int(row.max_ilvl):
			exact.append(base_id)
	var pool: Array[String] = exact if not exact.is_empty() else fallback
	if pool.is_empty():
		return get_jewelry("ring_iron" if slot == "ring" else "neck_jade")
	return get_jewelry(pool[rng.randi_range(0, pool.size() - 1)])


static func armor_base_name(slot: String, ilvl: int) -> String:
	var tier := base_tier_for_ilvl(ilvl)
	var table: Dictionary = ARMOR_TIER_NAMES.get(slot, {})
	return str(table.get(tier, ArmorData.slot_label(slot)))


static func armor_implicits(slot: String, ilvl: int) -> Array[Dictionary]:
	var cfg: Dictionary = ARMOR_IMPLICITS.get(slot, {})
	if cfg.is_empty():
		return []
	var tier := base_tier_for_ilvl(ilvl)
	var key := str(cfg.key)
	var raw := float(cfg.per_tier) * float(tier)
	if key in ["max_hp_flat", "stamina", "power", "damage_taken_flat"]:
		raw = float(roundi(raw))
		if absf(raw) < 1.0:
			raw = -1.0 if float(cfg.per_tier) < 0.0 else 1.0
	else:
		raw = snappedf(raw, 0.005)
	return [{"key": key, "val": raw}]
