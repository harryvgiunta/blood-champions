extends RefCounted
## Host-seeded, instance-bound field gear, Chase Uniques, and the Carrot-on-a-Stick
## pity loot director. Finding a wild Unique bow while holding a hatchet should be
## an unforgettable moment that tempts an immediate build pivot.

const GearStats = preload("res://scripts/roguelite/gear_stats.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const LecternTree = preload("res://scripts/roguelite/lectern_tree.gd")
const ArmorData = preload("res://scripts/armor_data.gd")
const State = preload("res://scripts/player_state.gd")

## Lootable weapons in chests and Peddler shops (excludes makeshift starter junk).
const WEAPON_POOL := [
	"staff_fire", "staff_bone", "bow_short", "bow_recurve", "bow_long",
	"xbow_heavy", "xbow_auto", "sword_short", "sword_arming", "sword_great",
	"mace_iron", "mace_maul", "throwing_axe", "javelin_iron",
	"dagger_iron", "dagger_throwing",
]

const WEAPON_BY_ARCH := {
	"staff": ["staff_fire", "staff_bone"],
	"bow": ["bow_short", "bow_recurve", "bow_long"],
	"xbow": ["xbow_heavy", "xbow_auto"],
	"melee": ["sword_short", "sword_arming", "sword_great", "mace_iron", "mace_maul", "throwing_axe", "javelin_iron"],
	"dagger": ["dagger_iron", "dagger_throwing"],
}

## Class-restricted weapon pools so chests and shops offer gear usable by the player's build.
const CLASS_WEAPONS := {
	"staff": ["staff_fire", "staff_bone"],
	"ranged": ["bow_short", "bow_recurve", "bow_long", "xbow_heavy", "xbow_auto"],
	"melee": ["sword_short", "sword_arming", "sword_great", "mace_iron", "mace_maul", "throwing_axe", "javelin_iron"],
	"dagger": ["dagger_iron", "dagger_throwing"],
}

## 15 hand-crafted, build-defining Chase Uniques ("Carrot on a Stick" drops!).
const UNIQUES := [
	{
		"id": "stormstring", "name": "Stormstring", "item_id": "bow_recurve", "slot": "main",
		"flavor": "Every draw hums like a gathering gale.",
		"stats": {"local_phys_pct": 0.38, "local_attack_speed": 0.14, "split_shots": 2.0, "pierce": 2.0, "arrow_damage_mult": 0.22, "trigger_arrow_rain_on_hit": 0.12},
		"grants": {"barrage": 2},
		"skill_bonus": {"arrow_rain": 2},
	},
	{
		"id": "emberdraw", "name": "Emberdraw", "item_id": "bow_recurve", "slot": "main",
		"flavor": "Strung with furnace wire — every arrow carries a cinder core.",
		"stats": {"local_phys_pct": 0.34, "local_attack_speed": 0.12, "split_shots": 1.0, "trigger_fireball_on_hit": 0.18, "trigger_meteor_on_crit": 0.16, "fire_damage_mult": 0.20},
		"grants": {"fireball": 1},
		"skill_bonus": {"fireball": 2, "barrage": 1},
	},
	{
		"id": "sunflare_spire", "name": "Sunflare Spire", "item_id": "staff_fire", "slot": "main",
		"flavor": "A sliver of noon trapped in blackened oak.",
		"stats": {"fire_damage_mult": 0.35, "spell_damage_mult": 0.18, "skill_cd_mult": -0.16, "ability_radius": 0.25, "trigger_meteor_on_crit": 0.20},
		"grants": {"fireball": 2},
		"skill_bonus": {"meteor": 2},
	},
	{
		"id": "ossuary_choir", "name": "Ossuary Choir", "item_id": "staff_bone", "slot": "main",
		"flavor": "When it sings, the dead answer in harmony.",
		"stats": {"spell_damage_mult": 0.32, "minion_damage_mult": 0.35, "minion_duration_mult": 0.30, "minion_life_mult": 0.35, "pierce": 2.0, "skill_cd_mult": -0.12, "flat_heal_on_kill": 3.0, "trigger_corpse_explosion_on_kill": 0.25, "trigger_raise_dead_on_kill": 0.16},
		"grants": {"bone_spear": 2},
		"skill_bonus": {"raise_dead": 2, "corpse_explosion": 2},
	},
	{
		"id": "worldsplitter", "name": "Worldsplitter", "item_id": "sword_great", "slot": "main",
		"flavor": "Too heavy to parry, too hungry to rest.",
		"stats": {"local_phys_flat": 14.0, "local_phys_pct": 0.45, "melee_damage_mult": 0.28, "melee_splash_pct": 0.55, "trigger_earthquake_on_hit": 0.14, "melee_reach": 0.60, "knockback_mult": 0.40},
		"skill_bonus": {"earthquake": 2},
	},
	{
		"id": "cyclone_cleaver", "name": "Cyclone Cleaver", "item_id": "sword_great", "slot": "main",
		"flavor": "Once it begins to turn, nothing standing nearby stays whole.",
		"stats": {"local_phys_flat": 16.0, "local_phys_pct": 0.42, "melee_splash_pct": 0.65, "two_hand_ww_chance": 0.22, "attack_mult": 0.14},
		"grants": {"bladestorm": 1},
		"skill_bonus": {"bladestorm": 2},
	},
	{
		"id": "twinfang_repeater", "name": "Twinfang Repeater", "item_id": "xbow_auto", "slot": "main",
		"flavor": "Twice the gears, none of the mercy.",
		"stats": {"local_attack_speed": 0.25, "local_crit_chance": 0.12, "extra_attack_chance": 0.20, "ricochet": 2.0, "arrow_damage_mult": 0.15, "trigger_bone_spear_on_hit": 0.14},
		"skill_bonus": {"big_arrow": 2},
	},
	{
		"id": "widowmaker_bolt", "name": "Widowmaker", "item_id": "xbow_heavy", "slot": "main",
		"flavor": "One quarrel ends the argument across the valley.",
		"stats": {"local_phys_flat": 22.0, "local_phys_pct": 0.50, "local_crit_chance": 0.22, "pierce": 2.0, "crit_mult_flat": 0.45, "damage_far_mult": 0.25, "trigger_fireball_on_crit": 0.30},
		"skill_bonus": {"barrage": 2},
	},
	{
		"id": "nightfang_shiv", "name": "Nightfang", "item_id": "dagger_throwing", "slot": "main",
		"flavor": "You only notice the cut when the lantern goes out.",
		"stats": {"local_crit_chance": 0.20, "local_attack_speed": 0.18, "crit_mult_flat": 0.55, "move_mult": 0.16, "flat_heal_on_kill": 3.0, "trigger_fan_knives_on_hit": 0.18},
		"skill_bonus": {"fan_of_knives": 2, "ambush": 1},
	},
	{
		"id": "the_liar", "name": "The Liar", "item_id": "dagger_iron", "slot": "main",
		"flavor": "Every time it cuts, it swears it was always this long.",
		"stats": {"local_phys_flat": 8.0, "local_phys_pct": 0.34, "local_attack_speed": 0.22, "local_crit_chance": 0.12, "dot_damage_mult": 0.25, "liar_growth": 1.0},
		"skill_bonus": {"blade_dance": 2},
	},
	{
		"id": "tempest_hatchet", "name": "Tempest Hatchet", "item_id": "throwing_axe", "slot": "main",
		"flavor": "It never quite stops spinning.",
		"stats": {"local_phys_flat": 12.0, "local_phys_pct": 0.38, "extra_attack_chance": 0.18, "attack_mult": 0.15, "axe_throw_chance": 0.10, "trigger_whirling_axe_on_hit": 0.18},
		"grants": {"throw": 1},
		"skill_bonus": {"whirling_axe": 2, "bladestorm": 1},
	},
	{
		"id": "skyvault_bow", "name": "Skyvault", "item_id": "bow_long", "slot": "main",
		"flavor": "Carved from a bough that never touched the ground.",
		"stats": {"local_phys_pct": 0.48, "bow_draw_mult": 0.18, "damage_far_mult": 0.35, "air_jumps": 2.0, "move_mult": 0.12, "trigger_fireball_on_hit": 0.15},
		"skill_bonus": {"big_arrow": 2, "fly": 1},
	},
	{
		"id": "dawnbreaker_blade", "name": "Dawnbreaker", "item_id": "sword_arming", "slot": "main",
		"flavor": "Tempered in hearthfire and warden ash.",
		"stats": {"local_phys_flat": 10.0, "local_phys_pct": 0.34, "fire_damage_mult": 0.22, "flat_heal_on_kill": 4.0, "trigger_fire_nova_on_hit": 0.16, "trigger_ember_edge_on_crit": 0.25},
		"skill_bonus": {"ember_edge": 2, "blade_dance": 2},
	},
	{
		"id": "ironwyrm_javelin", "name": "Ironwyrm", "item_id": "javelin_iron", "slot": "main",
		"flavor": "Driven once through a dragon's gullet.",
		"stats": {"local_phys_flat": 18.0, "local_phys_pct": 0.42, "pierce": 2.0, "melee_reach": 0.70, "dot_damage_mult": 0.25, "two_hand_ww_chance": 0.14},
		"grants": {"throw": 1},
		"skill_bonus": {"impale": 2},
	},
	{
		"id": "gravemaw_maul", "name": "The Gravemaw", "item_id": "mace_maul", "slot": "main",
		"flavor": "Forged from a collapsed charnel bell; the dead cling to its spikes and scream as it swings.",
		"stats": {"local_phys_flat": 20.0, "local_phys_pct": 0.45, "melee_damage_mult": 0.24, "melee_reach": 0.35, "ability_radius": 0.20, "screaming_meatball": 1.0},
		"grants": {"bone_shrapnel": 2},
		"skill_bonus": {"bone_shrapnel": 2},
	},
	{
		"id": "comet_maul", "name": "Cometbreaker", "item_id": "mace_maul", "slot": "main",
		"flavor": "Balanced like a pendulum of star-iron; swing fast enough and enemies skip across the county like flat stones.",
		"stats": {"local_phys_flat": 18.0, "local_phys_pct": 0.42, "local_attack_speed": 0.22, "attack_mult": 0.16, "knockback_mult": 0.45, "mace_launch_chance": 0.35, "mace_knockback_build": 1.0},
		"skill_bonus": {"earthquake": 2},
	},
	{
		"id": "warthog_bow", "name": "Afterburner", "item_id": "bow_short", "slot": "main",
		"flavor": "Riveted brass limbs bolted to an alchemist's bellows — don't shoot unless you want to fly backwards.",
		"stats": {"local_phys_pct": 0.36, "local_attack_speed": 0.24, "split_shots": 1.0, "extra_attack_chance": 0.16, "fire_damage_mult": 0.25, "a10_warthog": 1.0},
		"grants": {"barrage": 1},
		"skill_bonus": {"barrage": 2},
	},
	{
		"id": "skyborn_striders", "name": "Skyborn Striders", "item_id": "armor_leather_feet", "slot": "feet", "set": 0,
		"flavor": "Stitched with hawk-down and storm thread; every leap begs for the sky.",
		"stats": {"move_mult": 0.18, "air_jumps": 2.0, "dodge_chance": 0.08, "trigger_fly_on_jump": 0.10},
		"grants": {"fly": 1},
	},
	{
		"id": "avarice_signet", "name": "Avarice Signet", "item_id": "ring_blood", "slot": "ring",
		"flavor": "Fortune favors the greedy — briefly.",
		"stats": {"luck": 4.0, "currency_mult": 0.28, "chest_chance": 0.18, "all_skills": 1.0, "max_hp_mult": -0.12},
	},
	{
		"id": "aegis_of_embers", "name": "Aegis of Embers", "item_id": "armor_plate_chest", "slot": "chest", "set": 2,
		"flavor": "Forged in the Sanctuary hearth; strikes against it wake the flame.",
		"stats": {"max_hp_flat": 45.0, "damage_taken_mult": -0.10, "trigger_ember_edge_on_crit": 0.25, "melee_splash_pct": 0.35},
		"grants": {"ember_edge": 1},
	},
	{
		"id": "pyre_reliquary", "name": "Pyre Reliquary", "item_id": "neck_ember", "slot": "neck",
		"flavor": "Bound in furnace iron; every summoned soul burns like a beacon.",
		"stats": {"minion_life_mult": 0.65, "fire_damage_mult": 0.25, "dot_damage_mult": 0.25, "ability_radius": 0.20},
		"skill_bonus": {"raise_dead": 2, "summon_demon": 1},
	},
	{
		"id": "aegis_bastion", "name": "Bastion of Ironwood", "item_id": "shield_tower", "slot": "off",
		"flavor": "A gatehouse door hammered round an iron spine — hits only wake its wrath.",
		"stats": {"passive_block_chance": 0.30, "max_hp_flat": 65.0, "damage_taken_flat": -5.0, "shield_thorns": 42.0, "block_heal_flat": 6.0, "trigger_shield_ricochet_on_block": 0.45},
		"grants": {"shield_ricochet": 2},
		"skill_bonus": {"shield_ricochet": 2},
	},
	{
		"id": "ricochet_buckler", "name": "Stormrim Buckler", "item_id": "shield_buckler", "slot": "off",
		"flavor": "Balanced to spin off three helms and still catch the next blow.",
		"stats": {"passive_block_chance": 0.22, "crit_chance": 0.10, "attack_mult": 0.14, "shield_damage_mult": 0.28, "trigger_shield_ricochet_on_block": 0.55},
		"grants": {"shield_ricochet": 1},
		"skill_bonus": {"shield_ricochet": 3},
	},
	# --- High-Tier Chase Uniques (Levels 20 - 60, Tiers 4 - 10) ---
	{
		"id": "cinder_sovereign", "name": "Cinder Sovereign", "item_id": "staff_fire", "slot": "main", "min_level": 22,
		"flavor": "Crowned with the heart-ember of a slain pyromancer king.",
		"stats": {"fire_damage_mult": 0.42, "spell_damage_mult": 0.26, "dot_damage_mult": 0.30, "skill_cd_mult": -0.18, "ability_radius": 0.28, "trigger_fire_nova_on_hit": 0.22},
		"grants": {"fire_tornado": 1},
		"skill_bonus": {"fire_tornado": 2, "meteor": 2},
	},
	{
		"id": "solaris_crown_staff", "name": "Solaris Greatstaff", "item_id": "staff_fire", "slot": "main", "min_level": 34,
		"flavor": "Light bends inward around its blazing halo.",
		"stats": {"fire_damage_mult": 0.50, "spell_damage_mult": 0.32, "crit_chance": 0.12, "crit_mult_flat": 0.45, "ability_radius": 0.32, "trigger_meteor_on_crit": 0.28, "all_skills": 1.0},
		"grants": {"phoenix": 1},
		"skill_bonus": {"phoenix": 2, "fire_ray": 3},
	},
	{
		"id": "cataclysm_spire", "name": "Cataclysm Spire", "item_id": "staff_fire", "slot": "main", "min_level": 50,
		"flavor": "A single word whispered through its core burns a valley flat.",
		"stats": {"fire_damage_mult": 0.62, "spell_damage_mult": 0.44, "dot_damage_mult": 0.40, "skill_cd_mult": -0.22, "ability_radius": 0.38, "trigger_meteor_on_crit": 0.35, "trigger_fire_nova_on_hit": 0.26, "all_skills": 2.0},
		"grants": {"meteor": 3, "phoenix": 2},
		"skill_bonus": {"meteor": 4, "fire_tornado": 3},
	},
	{
		"id": "lich_choir_rod", "name": "Sepulcher Choir", "item_id": "staff_bone", "slot": "main", "min_level": 24,
		"flavor": "Bound in rib-iron; its dead march without rest.",
		"stats": {"spell_damage_mult": 0.38, "minion_damage_mult": 0.42, "minion_life_mult": 0.48, "minion_duration_mult": 0.38, "pierce": 2.0, "trigger_raise_dead_on_kill": 0.22},
		"grants": {"soul_harvest": 1},
		"skill_bonus": {"raise_dead": 3, "soul_harvest": 2},
	},
	{
		"id": "ossuary_monolith", "name": "Ossuary Monolith", "item_id": "staff_bone", "slot": "main", "min_level": 38,
		"flavor": "A fractured tombstone set atop a blackened ash shaft.",
		"stats": {"spell_damage_mult": 0.48, "minion_damage_mult": 0.52, "minion_life_mult": 0.60, "dot_damage_mult": 0.35, "trigger_corpse_explosion_on_kill": 0.34, "trigger_bone_spear_on_hit": 0.20, "all_skills": 1.0},
		"grants": {"summon_demon": 1},
		"skill_bonus": {"summon_demon": 2, "corpse_explosion": 3},
	},
	{
		"id": "crown_of_the_undying_rod", "name": "Pale Sovereign's Staff", "item_id": "staff_bone", "slot": "main", "min_level": 52,
		"flavor": "Wielded by the architect of the Black Sanctuary itself.",
		"stats": {"spell_damage_mult": 0.62, "minion_damage_mult": 0.68, "minion_life_mult": 0.78, "minion_duration_mult": 0.55, "skill_cd_mult": -0.20, "flat_heal_on_kill": 8.0, "trigger_corpse_explosion_on_kill": 0.40, "trigger_raise_dead_on_kill": 0.30, "all_skills": 2.0},
		"grants": {"summon_demon": 2, "bone_spear": 3},
		"skill_bonus": {"summon_demon": 3, "raise_dead": 4},
	},
	{
		"id": "tempest_greatbow", "name": "Tempest Greatbow", "item_id": "bow_long", "slot": "main", "min_level": 22,
		"flavor": "Its yew limbs groan like mainsails in a hurricane.",
		"stats": {"local_phys_flat": 14.0, "local_phys_pct": 0.48, "local_attack_speed": 0.16, "split_shots": 2.0, "pierce": 2.0, "damage_far_mult": 0.35, "trigger_arrow_rain_on_hit": 0.16},
		"grants": {"arrow_rain": 1},
		"skill_bonus": {"arrow_rain": 2, "barrage": 2},
	},
	{
		"id": "starfall_recurve", "name": "Starfall Recurve", "item_id": "bow_recurve", "slot": "main", "min_level": 36,
		"flavor": "Every loose tears open a streak of meteoric fire.",
		"stats": {"local_phys_flat": 18.0, "local_phys_pct": 0.58, "local_attack_speed": 0.22, "local_crit_chance": 0.16, "split_shots": 2.0, "arrow_damage_mult": 0.34, "trigger_meteor_on_crit": 0.28, "trigger_fireball_on_hit": 0.22},
		"grants": {"big_arrow": 2},
		"skill_bonus": {"big_arrow": 3, "arrow_rain": 2},
	},
	{
		"id": "godshot_longbow", "name": "Astral Godbow", "item_id": "bow_long", "slot": "main", "min_level": 50,
		"flavor": "Carved from a comet's frozen tail. The volley never truly lands.",
		"stats": {"local_phys_flat": 24.0, "local_phys_pct": 0.72, "local_attack_speed": 0.26, "local_crit_chance": 0.20, "crit_mult_flat": 0.65, "split_shots": 3.0, "pierce": 3.0, "arrow_damage_mult": 0.42, "trigger_arrow_rain_on_hit": 0.24},
		"grants": {"barrage": 3, "arrow_rain": 2},
		"skill_bonus": {"barrage": 4, "big_arrow": 3},
	},
	{
		"id": "ironstorm_repeater", "name": "Ironstorm Repeater", "item_id": "xbow_auto", "slot": "main", "min_level": 26,
		"flavor": "Spits quarrels fast enough to saw a portcullis in half.",
		"stats": {"local_phys_flat": 14.0, "local_attack_speed": 0.32, "local_crit_chance": 0.14, "extra_attack_chance": 0.24, "ricochet": 2.0, "arrow_damage_mult": 0.26, "trigger_fan_knives_on_hit": 0.18},
		"skill_bonus": {"barrage": 2, "big_arrow": 2},
	},
	{
		"id": "siegebreaker_xbow", "name": "Siegebreaker", "item_id": "xbow_heavy", "slot": "main", "min_level": 40,
		"flavor": "Fires iron railroad spikes through stone, shield, and sternum.",
		"stats": {"local_phys_flat": 28.0, "local_phys_pct": 0.64, "local_crit_chance": 0.24, "pierce": 3.0, "crit_mult_flat": 0.60, "knockback_mult": 0.50, "trigger_fireball_on_crit": 0.34},
		"skill_bonus": {"big_arrow": 3, "barrage": 2},
	},
	{
		"id": "oblivion_arbiter", "name": "Arbiter of Oblivion", "item_id": "xbow_heavy", "slot": "main", "min_level": 54,
		"flavor": "One trigger pull echoes across all three realms.",
		"stats": {"local_phys_flat": 34.0, "local_phys_pct": 0.78, "local_attack_speed": 0.28, "local_crit_chance": 0.26, "pierce": 4.0, "ricochet": 3.0, "crit_mult_flat": 0.80, "arrow_damage_mult": 0.44, "trigger_meteor_on_crit": 0.36},
		"skill_bonus": {"big_arrow": 4, "barrage": 3},
	},
	{
		"id": "titan_greatsword", "name": "Titan's Zweihander", "item_id": "sword_great", "slot": "main", "min_level": 24,
		"flavor": "Cleaves armor, shield, and courage in a single arc.",
		"stats": {"local_phys_flat": 20.0, "local_phys_pct": 0.52, "melee_damage_mult": 0.32, "melee_splash_pct": 0.65, "melee_reach": 0.65, "two_hand_ww_chance": 0.24},
		"skill_bonus": {"bladestorm": 2, "earthquake": 2},
	},
	{
		"id": "dawnrend_claymore", "name": "Dawnrend Claymore", "item_id": "sword_great", "slot": "main", "min_level": 38,
		"flavor": "White-hot steel quenched in volcanic glass.",
		"stats": {"local_phys_flat": 26.0, "local_phys_pct": 0.62, "local_attack_speed": 0.18, "fire_damage_mult": 0.34, "melee_splash_pct": 0.75, "trigger_fire_nova_on_hit": 0.22, "trigger_earthquake_on_hit": 0.20},
		"grants": {"ember_edge": 2},
		"skill_bonus": {"bladestorm": 3, "ember_edge": 2},
	},
	{
		"id": "godslayer_blade", "name": "Godslayer Claymore", "item_id": "sword_great", "slot": "main", "min_level": 54,
		"flavor": "Carries the weight of every crown it has shattered.",
		"stats": {"local_phys_flat": 36.0, "local_phys_pct": 0.78, "local_attack_speed": 0.24, "local_crit_chance": 0.18, "crit_mult_flat": 0.70, "melee_damage_mult": 0.48, "melee_splash_pct": 0.90, "melee_reach": 0.85, "trigger_earthquake_on_hit": 0.28, "two_hand_ww_chance": 0.32},
		"grants": {"avatar": 2, "bladestorm": 3},
		"skill_bonus": {"bladestorm": 4, "earthquake": 3},
	},
	{
		"id": "starfall_maul", "name": "Starfall Maul", "item_id": "mace_maul", "slot": "main", "min_level": 28,
		"flavor": "Hammered from fallen iron; every impact rattles the bones of the dead.",
		"stats": {"local_phys_flat": 24.0, "local_phys_pct": 0.56, "knockback_mult": 0.50, "melee_damage_mult": 0.34, "mace_launch_chance": 0.38, "trigger_earthquake_on_hit": 0.22},
		"grants": {"earthquake": 2},
		"skill_bonus": {"earthquake": 3, "earthsplitter": 2},
	},
	{
		"id": "worldender_hammer", "name": "Worldender", "item_id": "mace_maul", "slot": "main", "min_level": 46,
		"flavor": "Even its resting shadow cracks flagstones.",
		"stats": {"local_phys_flat": 34.0, "local_phys_pct": 0.72, "local_attack_speed": 0.22, "melee_damage_mult": 0.46, "knockback_mult": 0.65, "ability_radius": 0.32, "mace_launch_chance": 0.48, "mace_knockback_build": 1.0, "trigger_earthquake_on_hit": 0.30},
		"skill_bonus": {"earthquake": 4, "earthsplitter": 3},
	},
	{
		"id": "valkyrie_javelin", "name": "Valkyrie Sky-Spear", "item_id": "javelin_iron", "slot": "main", "min_level": 32,
		"flavor": "Strikes like judgment falling straight through cloud cover.",
		"stats": {"local_phys_flat": 22.0, "local_phys_pct": 0.58, "pierce": 3.0, "melee_reach": 0.80, "crit_chance": 0.14, "move_mult": 0.14, "trigger_whirling_axe_on_hit": 0.22},
		"grants": {"impale": 2},
		"skill_bonus": {"impale": 3, "throw": 2},
	},
	{
		"id": "stormlord_axe", "name": "Stormlord's Cleaver", "item_id": "throwing_axe", "slot": "main", "min_level": 42,
		"flavor": "Hums in your grip and answers every swing with a spinning twin.",
		"stats": {"local_phys_flat": 24.0, "local_phys_pct": 0.60, "local_attack_speed": 0.26, "extra_attack_chance": 0.26, "axe_throw_chance": 0.20, "trigger_whirling_axe_on_hit": 0.28},
		"grants": {"whirling_axe": 2},
		"skill_bonus": {"whirling_axe": 3, "bladestorm": 2},
	},
	{
		"id": "bloodmoon_dirk", "name": "Bloodmoon Dirk", "item_id": "dagger_iron", "slot": "main", "min_level": 26,
		"flavor": "Serrated crescent edge that drinks twice as deep in the dark.",
		"stats": {"local_phys_flat": 12.0, "local_phys_pct": 0.46, "local_attack_speed": 0.26, "local_crit_chance": 0.18, "dot_damage_mult": 0.34, "flat_heal_on_kill": 6.0, "trigger_fan_knives_on_hit": 0.22},
		"grants": {"ambush": 1},
		"skill_bonus": {"ambush": 2, "blade_dance": 2},
	},
	{
		"id": "riftfang_shiv", "name": "Riftfang", "item_id": "dagger_throwing", "slot": "main", "min_level": 40,
		"flavor": "Vanishes mid-flight and reappears behind the collar.",
		"stats": {"local_phys_flat": 16.0, "local_phys_pct": 0.58, "local_attack_speed": 0.30, "local_crit_chance": 0.24, "crit_mult_flat": 0.68, "move_mult": 0.20, "trigger_fan_knives_on_hit": 0.28},
		"skill_bonus": {"fan_of_knives": 3, "ambush": 3},
	},
	{
		"id": "godwhisper_blade", "name": "Godwhisper", "item_id": "dagger_iron", "slot": "main", "min_level": 54,
		"flavor": "So keen it parts steel without waking the smith.",
		"stats": {"local_phys_flat": 22.0, "local_phys_pct": 0.72, "local_attack_speed": 0.34, "local_crit_chance": 0.28, "crit_mult_flat": 0.85, "dot_damage_mult": 0.45, "liar_growth": 1.0, "trigger_fan_knives_on_hit": 0.32},
		"skill_bonus": {"blade_dance": 4, "fan_of_knives": 3},
	},
	{
		"id": "citadel_bulwark", "name": "Citadel Wall", "item_id": "shield_tower", "slot": "off", "min_level": 26,
		"flavor": "An entire keep's iron portcullis hammered into a warrior's grip.",
		"stats": {"passive_block_chance": 0.32, "max_hp_flat": 110.0, "damage_taken_flat": -8.0, "damage_taken_mult": -0.10, "shield_thorns": 68.0, "block_heal_flat": 10.0},
		"skill_bonus": {"shield_ricochet": 2, "avatar": 1},
	},
	{
		"id": "immortal_aegis", "name": "Immortal Aegis", "item_id": "shield_tower", "slot": "off", "min_level": 46,
		"flavor": "Arrows break, spells scatter, and the bearer simply steps forward.",
		"stats": {"passive_block_chance": 0.36, "max_hp_flat": 180.0, "max_hp_mult": 0.16, "damage_taken_flat": -12.0, "damage_taken_mult": -0.14, "shield_thorns": 110.0, "block_heal_flat": 16.0, "trigger_shield_ricochet_on_block": 0.55},
		"grants": {"shield_ricochet": 3},
		"skill_bonus": {"shield_ricochet": 3, "avatar": 2},
	},
	{
		"id": "warden_crown", "name": "Crown of the Warden", "item_id": "armor_plate_head", "slot": "head", "set": 2, "min_level": 22,
		"flavor": "Forged for the keepers who outlived three dynasties.",
		"stats": {"max_hp_flat": 75.0, "damage_taken_mult": -0.08, "all_skills": 1.0, "luck": 3.0},
		"random_skill_slots": 1,
	},
	{
		"id": "crown_of_ascension", "name": "Crown of Ascension", "item_id": "armor_plate_head", "slot": "head", "set": 2, "min_level": 46,
		"flavor": "A diadem blazing with the memory of every conquered floor.",
		"stats": {"max_hp_flat": 140.0, "max_hp_mult": 0.14, "damage_taken_mult": -0.12, "all_skills": 2.0, "luck": 5.0},
		"random_skill_slots": 1,
	},
	{
		"id": "starplate_cuirass", "name": "Starplate Cuirass", "item_id": "armor_plate_chest", "slot": "chest", "set": 2, "min_level": 30,
		"flavor": "Riveted meteoric plates that sing when struck.",
		"stats": {"max_hp_flat": 120.0, "max_hp_mult": 0.15, "damage_taken_flat": -9.0, "damage_taken_mult": -0.12, "flat_heal_on_kill": 6.0},
		"random_skill_slots": 1,
	},
	{
		"id": "godforge_mail", "name": "Godforge Plate", "item_id": "armor_plate_chest", "slot": "chest", "set": 2, "min_level": 52,
		"flavor": "Poured in celestial fire; wears lighter than linen, turns giants aside.",
		"stats": {"max_hp_flat": 220.0, "max_hp_mult": 0.22, "damage_taken_flat": -14.0, "damage_taken_mult": -0.16, "damage_mult": 0.18},
		"random_skill_slots": 2,
	},
	{
		"id": "gloves_of_ruin", "name": "Gauntlets of Ruin", "item_id": "armor_plate_hands", "slot": "hands", "set": 2, "min_level": 28,
		"flavor": "Every clenched fist rings like a war bell.",
		"stats": {"power": 12.0, "attack_mult": 0.18, "crit_chance": 0.12, "crit_mult_flat": 0.36, "melee_splash_pct": 0.45},
	},
	{
		"id": "abyssal_greaves", "name": "Abyssal Greaves", "item_id": "armor_mail_legs", "slot": "legs", "set": 1, "min_level": 34,
		"flavor": "Strapped in shadow-iron; never falters on blood-slick stone.",
		"stats": {"max_hp_flat": 95.0, "stamina": 260.0, "move_mult": 0.16, "dodge_chance": 0.10, "damage_moving": 0.28},
	},
	{
		"id": "astral_striders", "name": "Astral Striders", "item_id": "armor_leather_feet", "slot": "feet", "set": 0, "min_level": 42,
		"flavor": "Every footfall leaves faint starlight fading into stone.",
		"stats": {"move_mult": 0.24, "air_jumps": 3.0, "dodge_chance": 0.14, "stamina_regen": 0.28, "trigger_fly_on_jump": 0.18},
		"grants": {"fly": 2},
	},
	{
		"id": "ring_of_dominion", "name": "Band of Dominion", "item_id": "ring_blood", "slot": "ring", "min_level": 30,
		"flavor": "Its crimson bezel glows brighter with every fallen champion.",
		"stats": {"damage_mult": 0.20, "crit_chance": 0.10, "crit_mult_flat": 0.38, "currency_mult": 0.32, "all_skills": 1.0},
		"random_skill_slots": 1,
	},
	{
		"id": "signet_of_eternity", "name": "Signet of Eternity", "item_id": "ring_blood", "slot": "ring", "min_level": 50,
		"flavor": "A circle closed outside of time.",
		"stats": {"damage_mult": 0.28, "skill_cd_mult": -0.14, "luck": 6.0, "all_skills": 2.0, "max_hp_mult": 0.10},
		"random_skill_slots": 1,
	},
	{
		"id": "amulet_of_the_rift", "name": "Riftstone Heart", "item_id": "neck_ember", "slot": "neck", "min_level": 36,
		"flavor": "A sliver of portal-glass humming against the chest.",
		"stats": {"spell_damage_mult": 0.26, "melee_damage_mult": 0.26, "arrow_damage_mult": 0.26, "ability_radius": 0.25, "chest_chance": 0.24},
		"random_skill_slots": 2,
	},
	{
		"id": "heart_of_the_pantheon", "name": "Heart of the Pantheon", "item_id": "neck_ember", "slot": "neck", "min_level": 56,
		"flavor": "Beats once per floor; every skill you know answers the pulse.",
		"stats": {"damage_mult": 0.34, "crit_mult_flat": 0.55, "max_hp_mult": 0.18, "all_skills": 2.0, "luck": 6.0},
		"random_skill_slots": 2,
	},
	# --- Biome-Geared Unique Armor Sets (5 Biomes x 5 Slots = 25 Uniques, Levels 20 - 60) ---
	# 1. The Briarwood (wilderness) — Thornwarden's Vestments (set 6)
	{
		"id": "briar_crown_of_the_stag", "name": "Thornwarden's Antler Crown", "item_id": "armor_briarwood_head", "slot": "head", "set": 6, "biome": "wilderness", "min_level": 28,
		"flavor": "Woven of bleached stag bone and living ironoak; the forest's dead bow to its shadowed brow.",
		"stats": {"max_hp_flat": 85.0, "damage_taken_mult": -0.09, "spell_damage_mult": 0.22, "minion_life_mult": 0.40, "dot_damage_mult": 0.26, "trigger_raise_dead_on_kill": 0.22, "all_skills": 1.0},
		"grants": {"bone_prison": 1},
		"skill_bonus": {"raise_dead": 2, "soul_harvest": 2},
		"random_skill_slots": 1,
	},
	{
		"id": "briar_heartwood_cuirass", "name": "Heartwood Bark-Cuirass", "item_id": "armor_briarwood_chest", "slot": "chest", "set": 6, "biome": "wilderness", "min_level": 36,
		"flavor": "Layered ironoak plates knotted with lich-bone and mossy velvet; blades snag on its briars and bleed dry.",
		"stats": {"max_hp_flat": 135.0, "max_hp_mult": 0.14, "damage_taken_flat": -8.0, "damage_taken_mult": -0.11, "flat_heal_on_kill": 6.0, "minion_damage_mult": 0.34, "trigger_corpse_explosion_on_kill": 0.26},
		"grants": {"corpse_explosion": 1},
		"skill_bonus": {"corpse_explosion": 2, "bone_shrapnel": 2},
		"random_skill_slots": 1,
	},
	{
		"id": "briar_thornvine_grips", "name": "Thornvine Vambraces", "item_id": "armor_briarwood_hands", "slot": "hands", "set": 6, "biome": "wilderness", "min_level": 24,
		"flavor": "Verdigris briar-claws laced over dark bark-hide; every loose or slash drags barbed thorns behind it.",
		"stats": {"power": 10.0, "attack_mult": 0.16, "crit_chance": 0.11, "crit_mult_flat": 0.34, "dot_damage_mult": 0.30, "arrow_damage_mult": 0.22, "trigger_fan_knives_on_hit": 0.18},
		"grants": {"fan_of_knives": 1},
		"skill_bonus": {"fan_of_knives": 2, "barrage": 2},
	},
	{
		"id": "briar_rootbound_greaves", "name": "Rootbound Watcher Tassets", "item_id": "armor_briarwood_legs", "slot": "legs", "set": 6, "biome": "wilderness", "min_level": 44,
		"flavor": "Split grave-moss panels over ironoak cuisses; marrow splinters leap from every stride.",
		"stats": {"max_hp_flat": 105.0, "stamina": 240.0, "dodge_chance": 0.11, "damage_moving": 0.28, "pierce": 2.0, "skill_cd_mult": -0.12, "trigger_bone_spear_on_hit": 0.18},
		"grants": {"bone_spear": 2},
		"skill_bonus": {"bone_spear": 3, "ambush": 2},
		"random_skill_slots": 1,
	},
	{
		"id": "briar_mossstep_sabatons", "name": "Moss-Strider Sabatons", "item_id": "armor_briarwood_feet", "slot": "feet", "set": 6, "biome": "wilderness", "min_level": 20,
		"flavor": "Ironoak-shod boots bound in verdigris spurs that leave no track upon the forest loam.",
		"stats": {"move_mult": 0.20, "dodge_chance": 0.10, "stamina_regen": 0.24, "stamina_on_kill": 50.0, "air_jumps": 1.0, "bow_draw_mult": 0.18, "trigger_arrow_rain_on_hit": 0.12},
		"grants": {"ambush": 1},
		"skill_bonus": {"ambush": 2, "arrow_rain": 1},
	},
	# 2. The Hollow Beneath (caves) — Devilbone Harness (set 7)
	{
		"id": "hollow_devilbone_crown", "name": "Devilbone Horned Crown", "item_id": "armor_hollow_head", "slot": "head", "set": 7, "biome": "caves", "min_level": 36,
		"flavor": "Horned in cavern basalt and ossuary bone; the screech of the deep answers every fallen foe.",
		"stats": {"max_hp_flat": 95.0, "damage_taken_mult": -0.09, "minion_life_mult": 0.42, "flat_heal_on_kill": 5.0, "trigger_raise_dead_on_kill": 0.22, "all_skills": 1.0},
		"grants": {"summon_demon": 1},
		"skill_bonus": {"summon_demon": 2, "raise_dead": 2},
		"random_skill_slots": 1,
	},
	{
		"id": "hollow_abyssal_harness", "name": "Abyssal Devilbone Cuirass", "item_id": "armor_hollow_chest", "slot": "chest", "set": 7, "biome": "caves", "min_level": 52,
		"flavor": "Ribbed volcanic basalt laced with ossuary bone around a pulsing cavern-crystal heart.",
		"stats": {"max_hp_flat": 175.0, "max_hp_mult": 0.16, "damage_taken_flat": -11.0, "damage_taken_mult": -0.14, "minion_damage_mult": 0.45, "dot_damage_mult": 0.34, "trigger_corpse_explosion_on_kill": 0.30},
		"grants": {"corpse_explosion": 2},
		"skill_bonus": {"corpse_explosion": 3, "soul_harvest": 2},
		"random_skill_slots": 1,
	},
	{
		"id": "hollow_gargoyle_claws", "name": "Gargoyle Claw Gauntlets", "item_id": "armor_hollow_hands", "slot": "hands", "set": 7, "biome": "caves", "min_level": 28,
		"flavor": "Basalt vambraces and pale knuckle talons that rend marrow and wake splintered bone.",
		"stats": {"power": 11.0, "crit_chance": 0.12, "crit_mult_flat": 0.40, "melee_splash_pct": 0.50, "dot_damage_mult": 0.26, "flat_heal_on_kill": 5.0, "trigger_bone_spear_on_hit": 0.16},
		"skill_bonus": {"bone_spear": 2, "bone_shrapnel": 2},
	},
	{
		"id": "hollow_charnel_greaves", "name": "Charnel Basalt Greaves", "item_id": "armor_hollow_legs", "slot": "legs", "set": 7, "biome": "caves", "min_level": 42,
		"flavor": "Layered in oxblood demon-hide and veined cavern stone; every stride rattles the ossuary floor.",
		"stats": {"max_hp_flat": 115.0, "stamina": 240.0, "damage_wounded": 0.30, "minion_duration_mult": 0.38, "skill_cd_mult": -0.12, "ability_radius": 0.24, "trigger_corpse_explosion_on_kill": 0.24},
		"skill_bonus": {"bone_prison": 2, "corpse_explosion": 2},
	},
	{
		"id": "hollow_cavern_sabatons", "name": "Spurred Cavern Sabatons", "item_id": "armor_hollow_feet", "slot": "feet", "set": 7, "biome": "caves", "min_level": 24,
		"flavor": "Bone-spurred basalt treads that bite wet stone and never yield an inch in the dark.",
		"stats": {"move_mult": 0.16, "stamina_regen": 0.22, "stamina_on_kill": 60.0, "flat_heal_on_kill": 4.0, "damage_on_kill": 0.22, "dodge_chance": 0.08},
		"skill_bonus": {"soul_harvest": 2},
	},
	# 3. Black Sanctuary (sanctuary) — Caldera Sovereign Regalia (set 8)
	{
		"id": "caldera_sovereign_crown", "name": "Diadem of the Black Cathedral", "item_id": "armor_sanctuary_head", "slot": "head", "set": 8, "biome": "sanctuary", "min_level": 48,
		"flavor": "Crowned in volcanic spire-gold; every prayer uttered beneath its visor calls down skyfire.",
		"stats": {"max_hp_flat": 145.0, "damage_taken_mult": -0.12, "fire_damage_mult": 0.34, "ability_radius": 0.28, "trigger_meteor_on_crit": 0.28, "all_skills": 2.0},
		"grants": {"meteor": 2},
		"skill_bonus": {"meteor": 3, "phoenix": 2},
		"random_skill_slots": 1,
	},
	{
		"id": "caldera_sovereign_cuirass", "name": "Mantle of the Caldera Sovereign", "item_id": "armor_sanctuary_chest", "slot": "chest", "set": 8, "biome": "sanctuary", "min_level": 56,
		"flavor": "Fluted from quenched magma-obsidian and sealed with a living hearth-ruby that answers every blow with eruption.",
		"stats": {"max_hp_flat": 240.0, "max_hp_mult": 0.22, "damage_taken_flat": -15.0, "damage_taken_mult": -0.16, "fire_damage_mult": 0.38, "trigger_fire_nova_on_hit": 0.26, "all_skills": 1.0},
		"grants": {"fire_nova": 2},
		"skill_bonus": {"fire_nova": 3, "flame_wall": 2},
		"random_skill_slots": 2,
	},
	{
		"id": "caldera_sovereign_gauntlets", "name": "Crucible-Gilt Gauntlets", "item_id": "armor_sanctuary_hands", "slot": "hands", "set": 8, "biome": "sanctuary", "min_level": 38,
		"flavor": "Articulated obsidian fingers scored with molten channels; steel gripped within ignites on contact.",
		"stats": {"power": 16.0, "attack_mult": 0.18, "crit_chance": 0.12, "fire_damage_mult": 0.28, "melee_splash_pct": 0.50, "trigger_ember_edge_on_crit": 0.34},
		"grants": {"ember_edge": 2},
		"skill_bonus": {"ember_edge": 3, "fireball": 2},
	},
	{
		"id": "caldera_sovereign_greaves", "name": "Liturgical Caldera Greaves", "item_id": "armor_sanctuary_legs", "slot": "legs", "set": 8, "biome": "sanctuary", "min_level": 42,
		"flavor": "Draped in choir-crimson velvet over volcanic plate; the cathedral floor cracks beneath each stride.",
		"stats": {"max_hp_flat": 125.0, "damage_taken_flat": -9.0, "stamina": 260.0, "dot_damage_mult": 0.34, "ability_radius": 0.24, "trigger_earthquake_on_hit": 0.20},
		"skill_bonus": {"earthquake": 2, "fire_tornado": 2},
		"random_skill_slots": 1,
	},
	{
		"id": "caldera_sovereign_sabatons", "name": "Cinder-Choir Sabatons", "item_id": "armor_sanctuary_feet", "slot": "feet", "set": 8, "biome": "sanctuary", "min_level": 30,
		"flavor": "Pointed cathedral-steel sabatons inlaid with glowing furnace filigree; they stride unburned across liquid basalt.",
		"stats": {"move_mult": 0.20, "max_hp_flat": 85.0, "damage_taken_mult": -0.08, "stamina_regen": 0.24, "fire_damage_mult": 0.22, "trigger_fire_nova_on_hit": 0.16},
		"skill_bonus": {"flame_wall": 2, "ember_edge": 1},
	},
	# 4. The Drowned Causeway (drowned_causeway) — Tideborn Corsair Plate (set 9)
	{
		"id": "tideborn_deck_boots", "name": "Undertow Deck Boots", "item_id": "armor_causeway_feet", "slot": "feet", "set": 9, "biome": "drowned_causeway", "min_level": 26,
		"flavor": "Iron-shod sea-captain boots weighted with ballast lead; neither storm-surge nor warhammer can budge the footing.",
		"stats": {"move_mult": 0.18, "dodge_chance": 0.10, "knockback_mult": 0.35, "stamina_regen": 0.22, "damage_moving": 0.24},
		"skill_bonus": {"blade_dance": 2},
	},
	{
		"id": "harpooner_gauntlets", "name": "Harpooner's Broadside Grips", "item_id": "armor_causeway_hands", "slot": "hands", "set": 9, "biome": "drowned_causeway", "min_level": 32,
		"flavor": "Salt-stiffened oilskin bolted with diving brass; every cast drives clean through gale-force spray and buckler alike.",
		"stats": {"power": 11.0, "attack_mult": 0.16, "projectile_speed_mult": 0.32, "pierce": 2.0, "ricochet": 2.0, "knockback_mult": 0.30},
		"grants": {"grapple_hook": 2},
		"skill_bonus": {"grapple_hook": 2, "throw": 2},
	},
	{
		"id": "corsair_squall_greaves", "name": "Squallbreaker Coat-Greaves", "item_id": "armor_causeway_legs", "slot": "legs", "set": 9, "biome": "drowned_causeway", "min_level": 38,
		"flavor": "Waxed storm-tarpaulin tails lashed over barnacle-crusted iron; built to sprint across pitching decks under grapeshot.",
		"stats": {"max_hp_flat": 105.0, "stamina": 240.0, "move_mult": 0.16, "dodge_chance": 0.12, "damage_moving": 0.34, "currency_mult": 0.26},
		"skill_bonus": {"fan_of_knives": 2, "whirling_axe": 2},
		"random_skill_slots": 1,
	},
	{
		"id": "vane_storm_tricorne", "name": "Vane's Barnacle Tricorne", "item_id": "armor_causeway_head", "slot": "head", "set": 9, "biome": "drowned_causeway", "min_level": 44,
		"flavor": "Hammered from the iron helm of the Drowned Causeway's captain; every buried chest on the tide glints before you round the pier.",
		"stats": {"max_hp_flat": 115.0, "damage_taken_mult": -0.10, "luck": 5.0, "currency_mult": 0.36, "chest_chance": 0.26, "ricochet": 2.0, "all_skills": 1.0},
		"grants": {"the_boys": 1},
		"skill_bonus": {"barrage": 3, "the_boys": 2},
		"random_skill_slots": 1,
	},
	{
		"id": "dreadnought_corsair_coat", "name": "Dreadnought Boarding Plate", "item_id": "armor_causeway_chest", "slot": "chest", "set": 9, "biome": "drowned_causeway", "min_level": 54,
		"flavor": "Hull-iron bolted over abyssal oilskin and glowing reef-coral; cannonade and boarding pike break against it like surf on a sea-fort.",
		"stats": {"max_hp_flat": 195.0, "max_hp_mult": 0.18, "damage_taken_flat": -12.0, "damage_taken_mult": -0.14, "passive_block_chance": 0.22, "shield_thorns": 75.0, "knockback_mult": 0.45, "trigger_shield_ricochet_on_block": 0.42},
		"grants": {"shield_ricochet": 2},
		"skill_bonus": {"shield_ricochet": 3, "bladestorm": 2},
		"random_skill_slots": 2,
	},
	# 5. The Pale Gorge (pale_gorge) — Glacier Valkyrie Aegis (set 10)
	{
		"id": "gorge_valkyrie_diadem", "name": "Glacier Valkyrie Diadem", "item_id": "armor_gorge_head", "slot": "head", "set": 10, "biome": "pale_gorge", "min_level": 36,
		"flavor": "Winged in living sapphire; the summit gale whispers every flaw in the foe's guard.",
		"stats": {"max_hp_flat": 105.0, "crit_chance": 0.12, "crit_mult_flat": 0.42, "skill_cd_mult": -0.14, "dodge_chance": 0.08, "all_skills": 1.0},
		"skill_bonus": {"spectral_orbit": 2},
		"random_skill_slots": 1,
	},
	{
		"id": "gorge_sovereign_aegis", "name": "Glacier Sovereign Aegis", "item_id": "armor_gorge_chest", "slot": "chest", "set": 10, "biome": "pale_gorge", "min_level": 44,
		"flavor": "Clad in alpine wolf-pelt and prism-core crystal; blows shatter against it like hail off a cliff face.",
		"stats": {"max_hp_flat": 155.0, "max_hp_mult": 0.14, "damage_taken_flat": -10.0, "damage_taken_mult": -0.12, "stamina_regen": 0.22, "trigger_arrow_rain_on_hit": 0.14},
		"grants": {"spectral_orbit": 2},
		"skill_bonus": {"arrow_rain": 2},
		"random_skill_slots": 1,
	},
	{
		"id": "gorge_rimeblade_gauntlets", "name": "Rimeblade Vambraces", "item_id": "armor_gorge_hands", "slot": "hands", "set": 10, "biome": "pale_gorge", "min_level": 28,
		"flavor": "Razor-edged frost crystal fins cleave the wind with every draw and swing.",
		"stats": {"power": 10.0, "attack_mult": 0.18, "crit_chance": 0.10, "crit_mult_flat": 0.34, "extra_attack_chance": 0.12, "trigger_whirling_axe_on_hit": 0.16},
		"grants": {"whirling_axe": 1},
		"skill_bonus": {"whirling_axe": 2},
	},
	{
		"id": "gorge_driftstrider_greaves", "name": "Driftstrider Greaves", "item_id": "armor_gorge_legs", "slot": "legs", "set": 10, "biome": "pale_gorge", "min_level": 32,
		"flavor": "Crystalline knee-shards shear snowdrifts apart; the faster you glide, the deadlier the strike.",
		"stats": {"stamina": 240.0, "stamina_regen": 0.20, "move_mult": 0.16, "dodge_chance": 0.11, "damage_moving": 0.30, "skill_cd_mult": -0.09},
		"skill_bonus": {"temporal_afterimage": 2},
	},
	{
		"id": "gorge_skyshard_sabatons", "name": "Skyshard Valkyrie Sabatons", "item_id": "armor_gorge_feet", "slot": "feet", "set": 10, "biome": "pale_gorge", "min_level": 52,
		"flavor": "Cramponed in mirror-silver and feather-light glacial glass; one bound carries you above the gorge.",
		"stats": {"move_mult": 0.22, "air_jumps": 2.0, "dodge_chance": 0.13, "stamina_regen": 0.26, "damage_moving": 0.22, "trigger_fly_on_jump": 0.16},
		"grants": {"fly": 2},
		"skill_bonus": {"fly": 2, "impale": 2},
	},
]

## Tiered base-name evolutions for Levels 25-60 (Tiers 5-10) so higher floors
## drop genuinely distinct, escalating gear names across every slot & weapon.
const HIGH_TIER_BASES := {
	"staff_fire": {5: "Embercore Spire", 6: "Solaris Greatstaff", 7: "Aetherpyre Rod", 8: "Hellfire Scepter", 9: "Phoenix Archstaff", 10: "Godflame Spire"},
	"staff_bone": {5: "Charnel Spire", 6: "Sepulcher Rod", 7: "Soulcage Staff", 8: "Cryptlord Archstaff", 9: "Ossuary Greatrod", 10: "Necropolis Spire"},
	"bow_short": {5: "Ashwood Bow", 6: "Gale Recurve", 7: "Runecord Bow", 8: "Riftwing Bow", 9: "Stormfeather Bow", 10: "Skygod Bow"},
	"bow_recurve": {5: "Warborn Recurve", 6: "Tempest Recurve", 7: "Starlight Recurve", 8: "Dragonbone Recurve", 9: "Sunfire Recurve", 10: "Godstring Recurve"},
	"bow_long": {5: "Warden Longbow", 6: "Skyrender Longbow", 7: "Runebound Greatbow", 8: "Stormlord Longbow", 9: "Starstring Greatbow", 10: "Astral Godbow"},
	"xbow_heavy": {5: "Ironwall Arbalest", 6: "Rampart Crossbow", 7: "Siege Arbalest", 8: "Thunderbolt Arbalest", 9: "Titan Arbalest", 10: "Oblivion Arbiter"},
	"xbow_auto": {5: "Clockwork Repeater", 6: "Ironhail Repeater", 7: "Aether Repeater", 8: "Bloodgear Repeater", 9: "Tempest Repeater", 10: "Godstorm Repeater"},
	"sword_short": {5: "Warden Gladius", 6: "Dawnsteel Blade", 7: "Runic Shortsword", 8: "Bloodiron Blade", 9: "Starforged Dirk", 10: "Godedge Blade"},
	"sword_arming": {5: "Runeblade", 6: "Sunsteel Longsword", 7: "Aetherblade", 8: "Dreadblade", 9: "Empyrean Sword", 10: "Godslayer Longsword"},
	"sword_great": {5: "Runeblade Greatsword", 6: "Sunsteel Claymore", 7: "Riftcleaver Greatsword", 8: "Dreadnought Zweihander", 9: "Mythic Worldblade", 10: "Godslayer Greatsword"},
	"mace_iron": {5: "Warden Morningstar", 6: "Suniron Mace", 7: "Runehead Flanged Mace", 8: "Skullcrusher Mace", 9: "Titan Mace", 10: "Godbreaker Mace"},
	"mace_maul": {5: "Bastion Maul", 6: "Starfall Greatmaul", 7: "Runequake Hammer", 8: "Worldbreaker Maul", 9: "Colossus Hammer", 10: "Godhammer Maul"},
	"throwing_axe": {5: "Riftsteel Tomahawk", 6: "Gale Cleaver", 7: "Runehatchet", 8: "Bloodreaver Axe", 9: "Skyrend Axe", 10: "Godcleaver Axe"},
	"javelin_iron": {5: "Warden War-Spear", 6: "Skybolt Javelin", 7: "Runespear", 8: "Wyrmfang Lance", 9: "Valkyrie Spear", 10: "Godlance"},
	"dagger_iron": {5: "Warden Stiletto", 6: "Nightsteel Dirk", 7: "Voidshiv", 8: "Bloodfang Dagger", 9: "Mythic Kris", 10: "Godwhisper Dirk"},
	"dagger_throwing": {5: "Razorwing Knife", 6: "Stormdart Blade", 7: "Runeshiv", 8: "Shadowfang Knife", 9: "Starshard Blade", 10: "Voidfang Knife"},
	"shield_buckler": {5: "Warden Buckler", 6: "Sunrim Buckler", 7: "Runeshield", 8: "Bloodrim Buckler", 9: "Starlight Buckler", 10: "Godguard Buckler"},
	"shield_kite": {5: "Bastion Kite", 6: "Dawnwall Kite", 7: "Aether Kite", 8: "Dreadwall Shield", 9: "Mythic Kite", 10: "Celestial Shield"},
	"shield_tower": {5: "Citadel Tower", 6: "Ironkeep Wall", 7: "Riftward Bulwark", 8: "Dreadnought Wall", 9: "Titan Bulwark", 10: "Immortal Aegis"},
	"ring_blood": {5: "Warden Signet", 6: "Solstice Band", 7: "Runestone Ring", 8: "Bloodlord Signet", 9: "Eternal Ring", 10: "Pantheon Signet"},
	"neck_ember": {5: "Reliquary Amulet", 6: "Sunheart Pendant", 7: "Riftstone Torque", 8: "Abyssal Talisman", 9: "Mythic Medallion", 10: "Godheart Amulet"},
	"head": {5: "Warden Greathelm", 6: "Crownhelm", 7: "Runevisor", 8: "Dreadhelm", 9: "Mythic Diadem", 10: "Godcrown"},
	"chest": {5: "Warden Cuirass", 6: "Sunplate Hauberk", 7: "Runeforged Armor", 8: "Dreadplate", 9: "Mythic Aegis", 10: "Godforge Plate"},
	"hands": {5: "Warden Gauntlets", 6: "Valor Grips", 7: "Runegauntlets", 8: "Dreadfists", 9: "Mythic Vambraces", 10: "Godhand Gauntlets"},
	"legs": {5: "Warden Greaves", 6: "Skyplate Chausses", 7: "Runegreaves", 8: "Dreadgreaves", 9: "Mythic Tassets", 10: "Godstrider Greaves"},
	"feet": {5: "Warden Sabatons", 6: "Windrunner Boots", 7: "Runesabatons", 8: "Dreadboots", 9: "Mythic Striders", 10: "Godwalk Sabatons"},
}

const QUALITY := ["naked", "cloth", "makeshift", "leather", "mail", "plate",
	"briarwood", "hollow", "causeway", "gorge", "sanctuary"]
const BIOME_ARMOR_SET := {
	"wilderness": "briarwood",
	"caves": "hollow",
	"sanctuary": "sanctuary",
	"drowned_causeway": "causeway",
	"pale_gorge": "gorge",
}
const LADDER := [
	{4: 60.0, 0: 40.0},
	{4: 30.0, 0: 45.0, 1: 25.0},
	{4: 15.0, 0: 40.0, 1: 45.0},
	{4: 5.0, 0: 25.0, 1: 45.0, 2: 25.0},
	{0: 15.0, 1: 45.0, 2: 40.0},
	{0: 8.0, 1: 37.0, 2: 55.0},
	{1: 28.0, 2: 72.0},
	{1: 18.0, 2: 82.0},
	{1: 10.0, 2: 90.0},
	{2: 100.0},
]
const STEEL := Color(0.74, 0.78, 0.80)


static func class_weapons(current_weapon_id: String) -> Array:
	var grp := GearStats.class_group(current_weapon_id)
	return CLASS_WEAPONS.get(grp, WEAPON_POOL)


static func _tiered_base_name(item_id: String, slot: String, level: int) -> String:
	var tier := GearStats.tier_for_level(level)
	if tier >= 5:
		if HIGH_TIER_BASES.has(item_id) and (HIGH_TIER_BASES[item_id] as Dictionary).has(tier):
			return str(HIGH_TIER_BASES[item_id][tier])
		if HIGH_TIER_BASES.has(slot) and (HIGH_TIER_BASES[slot] as Dictionary).has(tier):
			return str(HIGH_TIER_BASES[slot][tier])
	return str(State.ITEMS[item_id].name)


static func _pick_unique(rng: RandomNumberGenerator, candidates: Array[Dictionary], level: int,
		biome_id: String = "") -> Dictionary:
	var eligible: Array[Dictionary] = []
	for u: Dictionary in candidates:
		if int(u.get("min_level", 1)) <= maxi(1, level):
			eligible.append(u)
	var pool: Array[Dictionary] = eligible if not eligible.is_empty() else candidates
	var total := 0.0
	var weights: Array[float] = []
	for u: Dictionary in pool:
		var ml := int(u.get("min_level", 1))
		var w := 2.6 if (level >= 24 and ml >= 18) else 1.0
		if level >= 42 and ml >= 34:
			w = 3.4
		if not biome_id.is_empty() and str(u.get("biome", "")) == biome_id:
			w *= 4.5
		weights.append(w)
		total += w
	var roll := rng.randf_range(0.0, total)
	for i in pool.size():
		roll -= weights[i]
		if roll <= 0.0:
			return pool[i]
	return pool[pool.size() - 1]


static func _build_unique_piece(picked: Dictionary, level: int, rng: RandomNumberGenerator = null,
		current_weapon_id: String = "") -> Dictionary:
	var lv := maxi(1, level)
	var tier := GearStats.tier_for_level(lv)
	var is_weapon := str(picked.slot) == GearStats.WEAPON_SLOT
	var piece := {
		"slot": str(picked.slot),
		"set": int(picked.get("set", ArmorData.NONE)),
		"item_id": str(picked.item_id),
		"name": str(picked.name),
		"base_name": str(picked.name),
		"level": lv,
		"tier": tier,
		"rarity": GearStats.RARITY_UNIQUE,
		"unique": true,
		"unique_id": str(picked.id),
		"flavor": str(picked.flavor),
		"stats": GearStats.scale_unique_stats(picked.stats as Dictionary, lv),
		"upgrade_level": 0,
	}
	if picked.has("grants"):
		piece["grants"] = (picked.grants as Dictionary).duplicate()
	var sb: Dictionary = {}
	if picked.has("skill_bonus"):
		for sk_v in (picked.skill_bonus as Dictionary):
			var sk := str(sk_v)
			var base_lv := int(picked.skill_bonus[sk_v])
			var bounds := GearStats.skill_bonus_range(sk, lv, is_weapon, 5)
			var st := GearStats.skill_tier(sk)
			var cap := int((GearStats.SKILL_TIER_WEAPON_CAP if is_weapon else GearStats.SKILL_TIER_ARMOR_CAP).get(st, 3)) + 1
			sb[sk] = mini(cap, maxi(base_lv, bounds.y))
	var rand_slots := int(picked.get("random_skill_slots", 0))
	if rand_slots > 0 and rng != null:
		var cls_grp := "" if current_weapon_id.is_empty() else GearStats.class_group(current_weapon_id)
		var pool := GearStats.filter_skills_for_class(GearStats.ARMOR_SKILL_POOL, cls_grp)
		var rolled := GearStats.roll_random_skill_bonuses(rng, pool, lv, is_weapon, 5, rand_slots)
		for sk_v in rolled:
			var sk := str(sk_v)
			if not sb.has(sk):
				sb[sk] = int(rolled[sk_v])
	if not sb.is_empty():
		piece["skill_bonus"] = sb
	return piece


static func roll_class_unique(rng: RandomNumberGenerator, level: int,
		current_weapon_id: String, weapon_only: bool = true) -> Dictionary:
	var grp := GearStats.class_group(current_weapon_id)
	var allowed_weapons: Array = CLASS_WEAPONS.get(grp, WEAPON_POOL)
	var candidates: Array[Dictionary] = []
	for u: Dictionary in UNIQUES:
		var slot := str(u.slot)
		if weapon_only and slot != GearStats.WEAPON_SLOT:
			continue
		if slot == GearStats.WEAPON_SLOT:
			if not (str(u.item_id) in allowed_weapons):
				continue
		elif not GearStats.slot_allowed_for_class(slot, current_weapon_id):
			continue
		candidates.append(u)
	if candidates.is_empty():
		return roll_unique(rng, level, "", weapon_only)
	return _build_unique_piece(_pick_unique(rng, candidates, level), level, rng, current_weapon_id)


static func roll_class_weapon(rng: RandomNumberGenerator, level: int, island: int,
		current_weapon_id: String, floor_add: int = 0, allow_unique: bool = false, luck: int = 0) -> Dictionary:
	if allow_unique:
		var u_chance := clampf(0.05 + 0.04 * float(island - 1) + 0.02 * float(floor_add) + 0.015 * float(luck), 0.0, 0.38)
		if rng.randf() < u_chance:
			return roll_class_unique(rng, level, current_weapon_id, true)
	var pool := class_weapons(current_weapon_id)
	var w_id := str(pool[rng.randi_range(0, pool.size() - 1)])
	return roll_weapon(rng, level, island, w_id, floor_add, false, luck)


static func roll_unique_armor(rng: RandomNumberGenerator, level: int, current_weapon_id: String = "",
		biome_id: String = "") -> Dictionary:
	var candidates: Array[Dictionary] = []
	var biome_matches: Array[Dictionary] = []
	for u: Dictionary in UNIQUES:
		var slot := str(u.slot)
		if slot == GearStats.WEAPON_SLOT:
			continue
		if not current_weapon_id.is_empty() and not GearStats.slot_allowed_for_class(slot, current_weapon_id):
			continue
		candidates.append(u)
		if not biome_id.is_empty() and str(u.get("biome", "")) == biome_id \
				and int(u.get("min_level", 1)) <= maxi(1, level):
			biome_matches.append(u)
	if candidates.is_empty():
		return {}
	if not biome_matches.is_empty() and rng.randf() < 0.70:
		return _build_unique_piece(_pick_unique(rng, biome_matches, level, biome_id), level, rng, current_weapon_id)
	return _build_unique_piece(_pick_unique(rng, candidates, level, biome_id), level, rng, current_weapon_id)


static func biome_unique_armor_set(biome_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for u: Dictionary in UNIQUES:
		if str(u.get("biome", "")) == biome_id:
			out.append(u)
	return out


static func roll_unique(rng: RandomNumberGenerator, level: int, avoid_arch: String = "", weapon_only: bool = true) -> Dictionary:
	var candidates: Array[Dictionary] = []
	for u: Dictionary in UNIQUES:
		if weapon_only and str(u.slot) != GearStats.WEAPON_SLOT:
			continue
		if not avoid_arch.is_empty() and str(u.slot) == GearStats.WEAPON_SLOT \
				and GearStats.archetype_of(str(u.item_id)) == avoid_arch:
			continue
		candidates.append(u)
	if candidates.is_empty():
		for u: Dictionary in UNIQUES:
			if not weapon_only or str(u.slot) == GearStats.WEAPON_SLOT:
				candidates.append(u)
	return _build_unique_piece(_pick_unique(rng, candidates, level), level, rng)


static func roll_shield(rng: RandomNumberGenerator, level: int, island: int,
		shield_id: String = "", floor_add: int = 0, luck: int = 0) -> Dictionary:
	var id := shield_id
	if id.is_empty() or not State.ITEMS.has(id):
		var pool: Array = GearStats.SHIELD_IDS
		if island <= 1 and floor_add <= 0 and rng.randf() < 0.72:
			id = "shield_buckler" if rng.randf() < 0.52 else "shield_kite"
		else:
			id = str(pool[rng.randi_range(0, pool.size() - 1)])
	var rank := clampi(island + 1 + floor_add, 2, 10)
	var count := clampi(2 + floor_add, 2, 5)
	if count < 5 and rng.randf() < 0.18 + 0.12 * float(island - 1) + 0.03 * float(luck):
		count += 1
	var implicit := LecternTree.weapon_implicit(id)
	var piece := {
		"slot": GearStats.SHIELD_SLOT,
		"set": ArmorData.NONE,
		"item_id": id,
		"name": _tiered_base_name(id, GearStats.SHIELD_SLOT, level),
		"level": maxi(1, level),
	}
	if not implicit.is_empty():
		if implicit.has("stats"):
			piece["implicit_stats"] = (implicit.stats as Dictionary).duplicate()
		if implicit.has("grants"):
			piece["grants"] = (implicit.grants as Dictionary).duplicate()
	GearStats.roll_into(piece, rng, rank, count)
	piece["rarity"] = _rarity_for_count(count, floor_add)
	return piece


static func roll(rng: RandomNumberGenerator, level: int, island: int,
		worn: Dictionary = {}, luck: int = 0, floor_add: int = 0, slot: String = "",
		class_grp: String = "") -> Dictionary:
	if slot == GearStats.SHIELD_SLOT:
		return roll_shield(rng, level, island, "", floor_add, luck)
	if slot.is_empty():
		slot = str(ArmorData.SLOTS[rng.randi_range(0, ArmorData.SLOTS.size() - 1)])
	var set_index := ArmorData.NONE
	var rank := clampi(island + 1, 2, 10)
	if slot in ArmorData.SLOTS:
		set_index = roll_set(rng, island, int(worn.get(slot, ArmorData.NONE)), floor_add)
		rank = maxi(quality_rank(set_index), clampi(island + 1, 2, 10))
	var count := clampi(2 + floor_add, 2, 5)
	if count < 4 and rng.randf() < 0.14 * float(rank - 2) + 0.04 * float(luck):
		count += 1
	var piece := make_piece(rng, level, slot, set_index, rank + floor_add, count, class_grp)
	piece["rarity"] = _rarity_for_count(count, floor_add)
	return piece


static func make_piece(rng: RandomNumberGenerator, level: int, slot: String,
		set_index: int, rank: int, count: int, class_grp: String = "") -> Dictionary:
	var item_id: String = GearStats.JEWELRY[slot] if slot in GearStats.JEWELRY else ArmorData.item_id(set_index, slot)
	var piece := {"slot": slot, "set": set_index, "item_id": item_id,
		"name": _tiered_base_name(item_id, slot, level), "level": maxi(1, level)}
	GearStats.roll_into(piece, rng, rank, count, class_grp)
	return piece


static func _rarity_for_count(count: int, floor_add: int = 0) -> String:
	if count >= 5 or (count >= 4 and floor_add >= 2):
		return Mods.RARITY_LEGENDARY
	if count >= 4:
		return Mods.RARITY_EPIC
	if count == 3 and floor_add >= 1:
		return Mods.RARITY_RARE
	if count == 3:
		return Mods.RARITY_UNCOMMON
	return Mods.RARITY_COMMON


## Roll a PoE-style weapon piece with archetype-smart affixes, implicits, and optional Unique chase roll.
static func roll_weapon(rng: RandomNumberGenerator, level: int, island: int,
		weapon_id: String = "", floor_add: int = 0, allow_unique: bool = false, luck: int = 0) -> Dictionary:
	if allow_unique and weapon_id.is_empty():
		var u_chance := clampf(0.05 + 0.04 * float(island - 1) + 0.02 * float(floor_add) + 0.015 * float(luck), 0.0, 0.38)
		if rng.randf() < u_chance:
			return roll_unique(rng, level, "", true)
	var id := weapon_id
	if id.is_empty() or not State.ITEMS.has(id):
		id = WEAPON_POOL[rng.randi_range(0, WEAPON_POOL.size() - 1)]
	var rank := clampi(island + 1 + floor_add, 2, 10)
	var count := clampi(2 + floor_add, 2, 5)
	if count < 5 and rng.randf() < 0.22 + 0.12 * float(island - 1) + 0.03 * float(luck):
		count += 1
	var implicit := LecternTree.weapon_implicit(id)
	var piece := {
		"slot": GearStats.WEAPON_SLOT,
		"set": ArmorData.NONE,
		"item_id": id,
		"name": _tiered_base_name(id, GearStats.WEAPON_SLOT, level),
		"level": maxi(1, level),
		"upgrade_level": 0,
	}
	if not implicit.is_empty():
		if implicit.has("stats"):
			piece["implicit_stats"] = (implicit.stats as Dictionary).duplicate()
		if implicit.has("grants"):
			piece["grants"] = (implicit.grants as Dictionary).duplicate()
	GearStats.roll_into(piece, rng, rank, count)
	piece["rarity"] = _rarity_for_count(count, floor_add)
	return piece


## Roll a weapon specifically from a DIFFERENT archetype than `current_weapon_id`
## so chests tempt exciting mid-run build pivots (e.g. Hatchet -> Stormstring Bow!).
static func roll_pivot_weapon(rng: RandomNumberGenerator, level: int, island: int,
		current_weapon_id: String, force_high: bool = false, luck: int = 0) -> Dictionary:
	var cur_arch := GearStats.archetype_of(current_weapon_id)
	var other_arches: Array[String] = []
	for a: String in WEAPON_BY_ARCH:
		if a != cur_arch:
			other_arches.append(a)
	if force_high and rng.randf() < clampf(0.32 + 0.08 * float(island) + 0.02 * float(luck), 0.30, 0.72):
		return roll_unique(rng, level, cur_arch, true)
	var pick_arch: String = other_arches[rng.randi_range(0, other_arches.size() - 1)]
	var group: Array = WEAPON_BY_ARCH[pick_arch]
	var w_id := str(group[rng.randi_range(0, group.size() - 1)])
	var floor_add := 2 if force_high else (1 if rng.randf() < 0.45 else 0)
	var piece := roll_weapon(rng, level, island, w_id, floor_add, false, luck)
	if force_high and str(piece.rarity) in [Mods.RARITY_COMMON, Mods.RARITY_UNCOMMON]:
		piece["rarity"] = Mods.RARITY_EPIC
	return piece


static func roll_set(rng: RandomNumberGenerator, island: int, floor_set: int,
		floor_add: int = 0) -> int:
	var floor_rank := maxi(QUALITY.find("makeshift"), quality_rank(floor_set)) + maxi(0, floor_add)
	var row: Dictionary = LADDER[clampi(island, 1, LADDER.size()) - 1]
	var weights: Dictionary = {}
	var total := 0.0
	for key in row:
		if quality_rank(int(key)) < floor_rank:
			continue
		weights[int(key)] = float(row[key])
		total += float(row[key])
	if weights.is_empty():
		return _set_at_rank(floor_rank) if floor_add > 0 \
			else clampi(floor_set, 0, ArmorData.SET_IDS.size() - 1)
	var pick := rng.randf_range(0.0, total)
	var walked := 0.0
	var last := 0
	for key in weights:
		last = int(key)
		walked += float(weights[key])
		if pick <= walked:
			return last
	return last


static func _set_at_rank(rank: int) -> int:
	var best := 0
	var best_rank := -2
	for index in ArmorData.SET_IDS.size():
		var held := quality_rank(index)
		if held <= rank and held > best_rank:
			best = index
			best_rank = held
	return best


static func quality_rank(set_index: int) -> int:
	if set_index < 0 or set_index >= ArmorData.SET_IDS.size():
		return -1
	return QUALITY.find(str(ArmorData.SET_IDS[set_index]))


static func status_line(piece: Dictionary) -> String:
	return "%s  ·  LV %d  ·  %s" % [GearStats.display_name(piece), piece.level, ", ".join(GearStats.lines(piece.stats, piece))]


static func offer_description(piece: Dictionary) -> String:
	var lines := GearStats.lines(piece.stats, piece)
	var t := int(piece.get("tier", GearStats.tier_for_level(int(piece.get("level", 1)))))
	var t_lbl := "TIER %d %s" % [t, GearStats.tier_name(t).to_upper()]
	if str(piece.get("slot", "")) == GearStats.WEAPON_SLOT:
		lines.insert(0, "%s  ·  %s  ·  Sells for %dg" % [GearStats.archetype_label(str(piece.item_id)), t_lbl, GearStats.sell_price(piece)])
	elif piece.slot in ArmorData.SLOTS:
		lines.insert(0, "%s  ·  %s%% %s guard" % [t_lbl, String.num(ArmorData.reduction_for(piece.set, piece.slot) * 100.0, 1),
			"head" if piece.slot == "head" else "body"])
	else:
		lines.insert(0, "%s  ·  LV %d" % [t_lbl, int(piece.get("level", 1))])
	lines.append("Equip now (or sell for %d gold)." % GearStats.sell_price(piece))
	return "\n".join(lines)


static func rarity_of(piece: Dictionary) -> String:
	if piece.has("rarity"):
		return str(piece.rarity)
	if piece.is_empty():
		return Mods.RARITY_COMMON
	if bool(piece.get("unique", false)):
		return GearStats.RARITY_UNIQUE
	var count := int((piece.get("stats", {}) as Dictionary).size())
	if count >= 4:
		return Mods.RARITY_LEGENDARY
	if count == 3:
		return Mods.RARITY_RARE
	if count == 2:
		return Mods.RARITY_UNCOMMON
	return Mods.RARITY_COMMON


static func colour_of(piece: Dictionary) -> Color:
	var rarity := rarity_of(piece)
	if rarity == GearStats.RARITY_UNIQUE:
		return GearStats.UNIQUE_COLOR
	return STEEL if rarity == Mods.RARITY_COMMON else Mods.RARITY_COLOUR.get(rarity, STEEL)
