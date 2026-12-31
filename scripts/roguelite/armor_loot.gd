extends RefCounted
## Host-seeded, instance-bound PoE gear rolling and Chest-Only Uniques.
##
## Rules:
## - All weapons, shields, armor, and jewelry roll from `ItemBases` gated by Item Level (`ilvl`),
##   so Floor 1-18 traverses an extensive middle layer before reaching today's peak weapons (T5-T6).
## - Rarity ladder is PoE's 4 tiers: Normal (2 mods) -> Magic (4 mods) -> Rare (6 mods) -> Unique.
## - Uniques can ONLY appear in chests (never in Peddler stock!).
## - 8 heavily nerfed early/mid "lottery" Uniques (1 per build archetype, min_ilvl 3-10)
##   give extremely lucky players an exciting early twist without breaking balance.
## - All existing Chase Uniques arrive late (min_ilvl 18-56) and are rebalanced to stand
##   alongside 6-mod Rares rather than trivializing Acts 1-5.

const GearStats = preload("res://scripts/roguelite/gear_stats.gd")
const ItemBases = preload("res://scripts/roguelite/item_bases.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const LecternTree = preload("res://scripts/roguelite/lectern_tree.gd")
const ArmorData = preload("res://scripts/armor_data.gd")
const State = preload("res://scripts/player_state.gd")

const WEAPON_POOL := [
	"staff_fire", "staff_bone", "bow_short", "bow_recurve", "bow_long",
	"xbow_heavy", "xbow_auto", "sword_short", "sword_arming", "sword_great",
	"mace_iron", "mace_maul", "throwing_axe", "javelin_iron",
	"dagger_iron", "dagger_throwing",
]

const CLASS_WEAPONS := {
	"staff": ["staff_fire", "staff_bone"],
	"ranged": ["bow_short", "bow_recurve", "bow_long", "xbow_heavy", "xbow_auto"],
	"melee": ["sword_short", "sword_arming", "sword_great", "mace_iron", "mace_maul", "throwing_axe", "javelin_iron"],
	"dagger": ["dagger_iron", "dagger_throwing"],
}

## Chest-Only Uniques:
## 1) 8 heavily nerfed Early/Mid Lottery Uniques (1 per build archetype, min_level 3-10, early_lottery=true).
## 2) Rebalanced Late/Endgame Chase Uniques (min_level 18-56, preserving every iconic mechanic!).
const UNIQUES := [
	# --- 8 HEAVILY NERFED EARLY/MID LOTTERY UNIQUES (1 PER ARCHETYPE, CHEST-ONLY!) ---
	{
		"id": "lottery_cinderstick", "name": "Cinderstick", "item_id": "staff_fire", "slot": "main",
		"min_level": 3, "early_lottery": true, "base_damage": 15.0, "base_speed": 1.00, "base_crit": 0.055,
		"flavor": "A charred fencepost that refuses to go cold.",
		"stats": {"fire_damage_mult": 0.12, "dot_damage_mult": 0.10, "max_hp_mult": -0.10},
		"grants": {"fireball": 1},
		"skill_bonus": {"fireball": 1},
	},
	{
		"id": "lottery_marrow_crook", "name": "Marrow Crook", "item_id": "staff_bone", "slot": "main",
		"min_level": 3, "early_lottery": true, "base_damage": 15.0, "base_speed": 1.00, "base_crit": 0.055,
		"flavor": "Shepherd's rib-wood; the dead answer, if weakly.",
		"stats": {"minion_life_mult": 0.18, "minion_duration_mult": 0.18, "damage_mult": -0.12},
		"grants": {"bone_spear": 1, "raise_dead": 1},
	},
	{
		"id": "lottery_wispstring", "name": "Wispstring", "item_id": "bow_short", "slot": "main",
		"min_level": 3, "early_lottery": true, "base_damage": 12.0, "base_speed": 1.15, "base_crit": 0.055,
		"flavor": "Fast as a startled finch, light as a reed.",
		"stats": {"local_attack_speed": 0.18, "pierce": 1.0, "local_phys_pct": -0.20},
	},
	{
		"id": "lottery_scrap_arbalest", "name": "Scrap Arbalest", "item_id": "xbow_heavy", "slot": "main",
		"min_level": 4, "early_lottery": true, "base_damage": 28.0, "base_speed": 0.88, "base_crit": 0.065,
		"flavor": "Wound from cart-springs; kicks like a mule.",
		"stats": {"local_crit_chance": 0.12, "knockback_mult": 0.22, "local_attack_speed": -0.14},
	},
	{
		"id": "lottery_levy_blade", "name": "Levy's Resolve", "item_id": "sword_short", "slot": "main",
		"min_level": 3, "early_lottery": true, "base_damage": 14.0, "base_speed": 1.02, "base_crit": 0.06,
		"flavor": "Bent twice at the wall, straightened twice on a rock.",
		"stats": {"local_phys_flat": 2.0, "passive_block_chance": 0.08, "shield_thorns": 10.0, "move_mult": -0.06},
	},
	{
		"id": "lottery_rustcleaver", "name": "Rustcleaver", "item_id": "sword_great", "slot": "main",
		"min_level": 4, "early_lottery": true, "base_damage": 22.0, "base_speed": 0.88, "base_crit": 0.055,
		"flavor": "The edge is pitted, so the cut never closes cleanly.",
		"stats": {"dot_damage_mult": 0.22, "melee_splash_pct": 0.18, "local_attack_speed": -0.14},
	},
	{
		"id": "lottery_gutterfang", "name": "Gutterfang", "item_id": "dagger_iron", "slot": "main",
		"min_level": 3, "early_lottery": true, "base_damage": 8.0, "base_speed": 1.22, "base_crit": 0.075,
		"flavor": "Worn narrow from ten thousand back-alley sharpenings.",
		"stats": {"local_crit_chance": 0.10, "move_mult": 0.08, "max_hp_mult": -0.12},
	},
	{
		"id": "lottery_splithaft", "name": "Split-Haft Hatchet", "item_id": "throwing_axe", "slot": "main",
		"min_level": 3, "early_lottery": true, "base_damage": 11.0, "base_speed": 1.08, "base_crit": 0.055,
		"flavor": "Cracked down the grain, balanced purely by spite.",
		"stats": {"axe_throw_chance": 0.12, "offhand_damage_mult": 0.14, "local_crit_chance": -0.05},
		"grants": {"throw": 1},
	},

	# --- LATE / ENDGAME CHASE UNIQUES (min_level 18 - 56, NERFED & CHEST-ONLY!) ---
	{
		"id": "stormstring", "name": "Stormstring", "item_id": "bow_recurve", "slot": "main",
		"min_level": 18, "base_damage": 32.0, "base_speed": 1.06, "base_crit": 0.07,
		"flavor": "Every draw hums like a gathering gale.",
		"stats": {"local_phys_pct": 0.22, "local_attack_speed": 0.10, "split_shots": 1.0, "pierce": 1.0, "arrow_damage_mult": 0.12, "trigger_arrow_rain_on_hit": 0.06},
		"grants": {"barrage": 1},
		"skill_bonus": {"arrow_rain": 1},
	},
	{
		"id": "emberdraw", "name": "Emberdraw", "item_id": "bow_recurve", "slot": "main",
		"min_level": 18, "base_damage": 31.0, "base_speed": 1.04, "base_crit": 0.07,
		"flavor": "Strung with furnace wire — every arrow carries a cinder core.",
		"stats": {"local_phys_pct": 0.20, "local_attack_speed": 0.08, "split_shots": 1.0, "trigger_fireball_on_hit": 0.08, "trigger_meteor_on_crit": 0.07, "fire_damage_mult": 0.12},
		"grants": {"fireball": 1},
		"skill_bonus": {"fireball": 1},
	},
	{
		"id": "sunflare_spire", "name": "Sunflare Spire", "item_id": "staff_fire", "slot": "main",
		"min_level": 18, "base_damage": 36.0, "base_speed": 1.06, "base_crit": 0.07,
		"flavor": "A sliver of noon trapped in blackened oak.",
		"stats": {"fire_damage_mult": 0.22, "spell_damage_mult": 0.12, "skill_cd_mult": -0.09, "ability_radius": 0.14, "trigger_meteor_on_crit": 0.09},
		"grants": {"fireball": 1},
		"skill_bonus": {"meteor": 1},
	},
	{
		"id": "ossuary_choir", "name": "Ossuary Choir", "item_id": "staff_bone", "slot": "main",
		"min_level": 18, "base_damage": 36.0, "base_speed": 1.06, "base_crit": 0.07,
		"flavor": "When it sings, the dead answer in harmony.",
		"stats": {"spell_damage_mult": 0.20, "minion_damage_mult": 0.22, "minion_duration_mult": 0.18, "minion_life_mult": 0.22, "pierce": 1.0, "skill_cd_mult": -0.07, "flat_heal_on_kill": 2.0, "trigger_corpse_explosion_on_kill": 0.12, "trigger_raise_dead_on_kill": 0.08},
		"grants": {"bone_spear": 1},
		"skill_bonus": {"raise_dead": 1, "corpse_explosion": 1},
	},
	{
		"id": "worldsplitter", "name": "Worldsplitter", "item_id": "sword_great", "slot": "main",
		"min_level": 18, "base_damage": 42.0, "base_speed": 0.96, "base_crit": 0.065,
		"flavor": "Too heavy to parry, too hungry to rest.",
		"stats": {"local_phys_flat": 8.0, "local_phys_pct": 0.28, "melee_damage_mult": 0.16, "melee_splash_pct": 0.30, "trigger_earthquake_on_hit": 0.07, "melee_reach": 0.35, "knockback_mult": 0.22},
		"skill_bonus": {"earthquake": 1},
	},
	{
		"id": "cyclone_cleaver", "name": "Cyclone Cleaver", "item_id": "sword_great", "slot": "main",
		"min_level": 19, "base_damage": 41.0, "base_speed": 1.00, "base_crit": 0.065,
		"flavor": "Once it begins to turn, nothing standing nearby stays whole.",
		"stats": {"local_phys_flat": 8.0, "local_phys_pct": 0.25, "melee_splash_pct": 0.35, "two_hand_ww_chance": 0.11, "attack_mult": 0.08},
		"grants": {"bladestorm": 1},
		"skill_bonus": {"bladestorm": 1},
	},
	{
		"id": "twinfang_repeater", "name": "Twinfang Repeater", "item_id": "xbow_auto", "slot": "main",
		"min_level": 18, "base_damage": 12.0, "base_speed": 1.08, "base_crit": 0.07,
		"flavor": "Twice the gears, none of the mercy.",
		"stats": {"local_attack_speed": 0.15, "local_crit_chance": 0.08, "extra_attack_chance": 0.10, "ricochet": 1.0, "arrow_damage_mult": 0.10, "trigger_bone_spear_on_hit": 0.07},
		"skill_bonus": {"big_arrow": 1},
	},
	{
		"id": "widowmaker_bolt", "name": "Widowmaker", "item_id": "xbow_heavy", "slot": "main",
		"min_level": 20, "base_damage": 70.0, "base_speed": 0.96, "base_crit": 0.075,
		"flavor": "One quarrel ends the argument across the valley.",
		"stats": {"local_phys_flat": 12.0, "local_phys_pct": 0.30, "local_crit_chance": 0.14, "pierce": 1.0, "crit_mult_flat": 0.26, "damage_far_mult": 0.15, "trigger_fireball_on_crit": 0.14},
		"skill_bonus": {"barrage": 1},
	},
	{
		"id": "nightfang_shiv", "name": "Nightfang", "item_id": "dagger_throwing", "slot": "main",
		"min_level": 18, "base_damage": 12.5, "base_speed": 1.26, "base_crit": 0.085,
		"flavor": "You only notice the cut when the lantern goes out.",
		"stats": {"local_crit_chance": 0.14, "local_attack_speed": 0.12, "crit_mult_flat": 0.30, "move_mult": 0.10, "flat_heal_on_kill": 2.0, "trigger_fan_knives_on_hit": 0.09},
		"skill_bonus": {"fan_of_knives": 1, "ambush": 1},
	},
	{
		"id": "the_liar", "name": "The Liar", "item_id": "dagger_iron", "slot": "main",
		"min_level": 20, "base_damage": 13.0, "base_speed": 1.24, "base_crit": 0.08,
		"flavor": "Every time it cuts, it swears it was always this long.",
		"stats": {"local_phys_flat": 4.0, "local_phys_pct": 0.22, "local_attack_speed": 0.14, "local_crit_chance": 0.09, "dot_damage_mult": 0.16, "liar_growth": 1.0},
		"skill_bonus": {"blade_dance": 1},
	},
	{
		"id": "tempest_hatchet", "name": "Tempest Hatchet", "item_id": "throwing_axe", "slot": "main",
		"min_level": 18, "base_damage": 19.0, "base_speed": 1.12, "base_crit": 0.065,
		"flavor": "It never quite stops spinning.",
		"stats": {"local_phys_flat": 6.0, "local_phys_pct": 0.24, "extra_attack_chance": 0.10, "attack_mult": 0.09, "axe_throw_chance": 0.10, "trigger_whirling_axe_on_hit": 0.09},
		"grants": {"throw": 1},
		"skill_bonus": {"whirling_axe": 1},
	},
	{
		"id": "skyvault_bow", "name": "Skyvault", "item_id": "bow_long", "slot": "main",
		"min_level": 20, "base_damage": 48.0, "base_speed": 0.98, "base_crit": 0.07,
		"flavor": "Carved from a bough that never touched the ground.",
		"stats": {"local_phys_pct": 0.30, "bow_draw_mult": 0.12, "damage_far_mult": 0.20, "air_jumps": 1.0, "move_mult": 0.08, "trigger_fireball_on_hit": 0.08},
		"skill_bonus": {"big_arrow": 1, "fly": 1},
	},
	{
		"id": "dawnbreaker_blade", "name": "Dawnbreaker", "item_id": "sword_arming", "slot": "main",
		"min_level": 18, "base_damage": 33.0, "base_speed": 1.02, "base_crit": 0.07,
		"flavor": "Tempered in hearthfire and warden ash.",
		"stats": {"local_phys_flat": 6.0, "local_phys_pct": 0.22, "fire_damage_mult": 0.14, "flat_heal_on_kill": 2.0, "trigger_fire_nova_on_hit": 0.08, "trigger_ember_edge_on_crit": 0.12},
		"skill_bonus": {"ember_edge": 1, "blade_dance": 1},
	},
	{
		"id": "ironwyrm_javelin", "name": "Ironwyrm", "item_id": "javelin_iron", "slot": "main",
		"min_level": 19, "base_damage": 32.0, "base_speed": 0.96, "base_crit": 0.07,
		"flavor": "Driven once through a dragon's gullet.",
		"stats": {"local_phys_flat": 9.0, "local_phys_pct": 0.26, "pierce": 1.0, "melee_reach": 0.45, "dot_damage_mult": 0.16, "two_hand_ww_chance": 0.08},
		"grants": {"throw": 1},
		"skill_bonus": {"impale": 1},
	},
	{
		"id": "gravemaw_maul", "name": "The Gravemaw", "item_id": "mace_maul", "slot": "main",
		"min_level": 21, "base_damage": 52.0, "base_speed": 0.95, "base_crit": 0.065,
		"flavor": "Forged from a collapsed charnel bell; the dead cling to its spikes and scream as it swings.",
		"stats": {"local_phys_flat": 10.0, "local_phys_pct": 0.28, "melee_damage_mult": 0.15, "melee_reach": 0.25, "ability_radius": 0.12, "screaming_meatball": 1.0},
		"grants": {"bone_shrapnel": 1},
		"skill_bonus": {"bone_shrapnel": 1},
	},
	{
		"id": "comet_maul", "name": "Cometbreaker", "item_id": "mace_maul", "slot": "main",
		"min_level": 21, "base_damage": 52.0, "base_speed": 0.98, "base_crit": 0.065,
		"flavor": "Balanced like a pendulum of star-iron; swing fast enough and enemies skip like flat stones.",
		"stats": {"local_phys_flat": 10.0, "local_phys_pct": 0.26, "local_attack_speed": 0.14, "attack_mult": 0.09, "knockback_mult": 0.28, "mace_launch_chance": 0.22, "mace_knockback_build": 1.0},
		"skill_bonus": {"earthquake": 1},
	},
	{
		"id": "warthog_bow", "name": "Afterburner", "item_id": "bow_short", "slot": "main",
		"min_level": 20, "base_damage": 30.0, "base_speed": 1.08, "base_crit": 0.07,
		"flavor": "Riveted brass limbs bolted to an alchemist's bellows — don't shoot unless you want to fly backwards.",
		"stats": {"local_phys_pct": 0.22, "local_attack_speed": 0.14, "split_shots": 1.0, "extra_attack_chance": 0.09, "fire_damage_mult": 0.14, "a10_warthog": 1.0},
		"grants": {"barrage": 1},
		"skill_bonus": {"barrage": 1},
	},
	{
		"id": "skyborn_striders", "name": "Skyborn Striders", "item_id": "armor_leather_feet", "slot": "feet", "set": 0, "min_level": 18,
		"flavor": "Stitched with hawk-down and storm thread; every leap begs for the sky.",
		"stats": {"move_mult": 0.12, "air_jumps": 1.0, "dodge_chance": 0.05, "trigger_fly_on_jump": 0.06},
		"grants": {"fly": 1},
	},
	{
		"id": "avarice_signet", "name": "Avarice Signet", "item_id": "ring_blood", "slot": "ring", "min_level": 16,
		"flavor": "Fortune favors the greedy — briefly.",
		"stats": {"luck": 3.0, "currency_mult": 0.18, "all_skills": 1.0, "max_hp_mult": -0.14},
	},
	{
		"id": "aegis_of_embers", "name": "Aegis of Embers", "item_id": "armor_plate_chest", "slot": "chest", "set": 2, "min_level": 18,
		"flavor": "Forged in the Sanctuary hearth; strikes against it wake the flame.",
		"stats": {"max_hp_flat": 28.0, "damage_taken_mult": -0.06, "trigger_ember_edge_on_crit": 0.12, "melee_splash_pct": 0.20},
		"grants": {"ember_edge": 1},
	},
	{
		"id": "pyre_reliquary", "name": "Pyre Reliquary", "item_id": "neck_ember", "slot": "neck", "min_level": 18,
		"flavor": "Bound in furnace iron; every summoned soul burns like a beacon.",
		"stats": {"minion_life_mult": 0.35, "fire_damage_mult": 0.16, "dot_damage_mult": 0.16, "ability_radius": 0.12},
		"skill_bonus": {"raise_dead": 1, "summon_demon": 1},
	},
	{
		"id": "aegis_bastion", "name": "Bastion of Ironwood", "item_id": "shield_tower", "slot": "off", "min_level": 18,
		"flavor": "A gatehouse door hammered round an iron spine — hits only wake its wrath.",
		"stats": {"passive_block_chance": 0.22, "max_hp_flat": 38.0, "damage_taken_flat": -3.0, "shield_thorns": 24.0, "block_heal_flat": 4.0, "trigger_shield_ricochet_on_block": 0.24},
		"grants": {"shield_ricochet": 1},
		"skill_bonus": {"shield_ricochet": 1},
	},
	{
		"id": "ricochet_buckler", "name": "Stormrim Buckler", "item_id": "shield_buckler", "slot": "off", "min_level": 18,
		"flavor": "Balanced to spin off three helms and still catch the next blow.",
		"stats": {"passive_block_chance": 0.16, "crit_chance": 0.06, "attack_mult": 0.08, "shield_damage_mult": 0.18, "trigger_shield_ricochet_on_block": 0.30},
		"grants": {"shield_ricochet": 1},
		"skill_bonus": {"shield_ricochet": 2},
	},
	# --- Deep Endgame & Loop Chase Uniques (Levels 24 - 56) ---
	{
		"id": "cinder_sovereign", "name": "Cinder Sovereign", "item_id": "staff_fire", "slot": "main",
		"min_level": 24, "base_damage": 46.0, "base_speed": 1.08, "base_crit": 0.075,
		"flavor": "Crowned with the heart-ember of a slain pyromancer king.",
		"stats": {"fire_damage_mult": 0.28, "spell_damage_mult": 0.18, "dot_damage_mult": 0.18, "skill_cd_mult": -0.10, "ability_radius": 0.16, "trigger_fire_nova_on_hit": 0.10},
		"grants": {"fire_tornado": 1},
		"skill_bonus": {"fire_tornado": 1, "meteor": 1},
	},
	{
		"id": "cataclysm_spire", "name": "Cataclysm Spire", "item_id": "staff_fire", "slot": "main",
		"min_level": 40, "base_damage": 54.0, "base_speed": 1.10, "base_crit": 0.08,
		"flavor": "A single word whispered through its core burns a valley flat.",
		"stats": {"fire_damage_mult": 0.38, "spell_damage_mult": 0.26, "dot_damage_mult": 0.24, "skill_cd_mult": -0.13, "ability_radius": 0.22, "trigger_meteor_on_crit": 0.15, "all_skills": 1.0},
		"grants": {"meteor": 2, "phoenix": 1},
		"skill_bonus": {"meteor": 2, "fire_tornado": 2},
	},
	{
		"id": "ossuary_monolith", "name": "Ossuary Monolith", "item_id": "staff_bone", "slot": "main",
		"min_level": 28, "base_damage": 48.0, "base_speed": 1.08, "base_crit": 0.075,
		"flavor": "A fractured tombstone set atop a blackened ash shaft.",
		"stats": {"spell_damage_mult": 0.28, "minion_damage_mult": 0.32, "minion_life_mult": 0.36, "dot_damage_mult": 0.20, "trigger_corpse_explosion_on_kill": 0.16, "trigger_bone_spear_on_hit": 0.10, "all_skills": 1.0},
		"grants": {"summon_demon": 1},
		"skill_bonus": {"summon_demon": 1, "corpse_explosion": 2},
	},
	{
		"id": "godshot_longbow", "name": "Astral Godbow", "item_id": "bow_long", "slot": "main",
		"min_level": 36, "base_damage": 66.0, "base_speed": 1.02, "base_crit": 0.08,
		"flavor": "Carved from a comet's frozen tail. The volley never truly lands.",
		"stats": {"local_phys_flat": 14.0, "local_phys_pct": 0.42, "local_attack_speed": 0.16, "local_crit_chance": 0.14, "crit_mult_flat": 0.36, "split_shots": 2.0, "pierce": 2.0, "arrow_damage_mult": 0.22, "trigger_arrow_rain_on_hit": 0.12},
		"grants": {"barrage": 2, "arrow_rain": 1},
		"skill_bonus": {"barrage": 2, "big_arrow": 2},
	},
	{
		"id": "oblivion_arbiter", "name": "Arbiter of Oblivion", "item_id": "xbow_heavy", "slot": "main",
		"min_level": 38, "base_damage": 92.0, "base_speed": 1.02, "base_crit": 0.085,
		"flavor": "One trigger pull echoes across all three realms.",
		"stats": {"local_phys_flat": 18.0, "local_phys_pct": 0.46, "local_attack_speed": 0.16, "local_crit_chance": 0.18, "pierce": 2.0, "ricochet": 2.0, "crit_mult_flat": 0.42, "arrow_damage_mult": 0.24, "trigger_meteor_on_crit": 0.16},
		"skill_bonus": {"big_arrow": 2, "barrage": 2},
	},
	{
		"id": "godslayer_blade", "name": "Godslayer Claymore", "item_id": "sword_great", "slot": "main",
		"min_level": 38, "base_damage": 56.0, "base_speed": 1.02, "base_crit": 0.08,
		"flavor": "Carries the weight of every crown it has shattered.",
		"stats": {"local_phys_flat": 18.0, "local_phys_pct": 0.46, "local_attack_speed": 0.14, "local_crit_chance": 0.12, "crit_mult_flat": 0.38, "melee_damage_mult": 0.26, "melee_splash_pct": 0.50, "melee_reach": 0.55, "trigger_earthquake_on_hit": 0.14, "two_hand_ww_chance": 0.16},
		"grants": {"avatar": 1, "bladestorm": 2},
		"skill_bonus": {"bladestorm": 2, "earthquake": 2},
	},
	{
		"id": "worldender_hammer", "name": "Worldender", "item_id": "mace_maul", "slot": "main",
		"min_level": 36, "base_damage": 60.0, "base_speed": 0.98, "base_crit": 0.075,
		"flavor": "Even its resting shadow cracks flagstones.",
		"stats": {"local_phys_flat": 18.0, "local_phys_pct": 0.44, "local_attack_speed": 0.14, "melee_damage_mult": 0.24, "knockback_mult": 0.40, "ability_radius": 0.18, "mace_launch_chance": 0.28, "mace_knockback_build": 1.0, "trigger_earthquake_on_hit": 0.14},
		"skill_bonus": {"earthquake": 2, "earthsplitter": 2},
	},
	{
		"id": "godwhisper_blade", "name": "Godwhisper", "item_id": "dagger_iron", "slot": "main",
		"min_level": 38, "base_damage": 17.0, "base_speed": 1.32, "base_crit": 0.09,
		"flavor": "So keen it parts steel without waking the smith.",
		"stats": {"local_phys_flat": 11.0, "local_phys_pct": 0.44, "local_attack_speed": 0.20, "local_crit_chance": 0.18, "crit_mult_flat": 0.45, "dot_damage_mult": 0.24, "liar_growth": 1.0, "trigger_fan_knives_on_hit": 0.15},
		"skill_bonus": {"blade_dance": 2, "fan_of_knives": 2},
	},
	# --- Biome-Geared Endgame Unique Armor Sets (min_level 20 - 52, nerfed & chest-only!) ---
	{
		"id": "briar_crown_of_the_stag", "name": "Thornwarden's Antler Crown", "item_id": "armor_briarwood_head", "slot": "head", "set": 6, "biome": "wilderness", "min_level": 22,
		"flavor": "Woven of bleached stag bone and living ironoak.",
		"stats": {"max_hp_flat": 42.0, "damage_taken_mult": -0.05, "spell_damage_mult": 0.12, "minion_life_mult": 0.22, "dot_damage_mult": 0.14, "trigger_raise_dead_on_kill": 0.10, "all_skills": 1.0},
		"grants": {"bone_prison": 1},
		"skill_bonus": {"raise_dead": 1},
	},
	{
		"id": "briar_heartwood_cuirass", "name": "Heartwood Bark-Cuirass", "item_id": "armor_briarwood_chest", "slot": "chest", "set": 6, "biome": "wilderness", "min_level": 26,
		"flavor": "Layered ironoak plates knotted with lich-bone and mossy velvet.",
		"stats": {"max_hp_flat": 65.0, "max_hp_mult": 0.08, "damage_taken_flat": -4.0, "damage_taken_mult": -0.06, "flat_heal_on_kill": 3.0, "minion_damage_mult": 0.18, "trigger_corpse_explosion_on_kill": 0.12},
		"grants": {"corpse_explosion": 1},
		"skill_bonus": {"corpse_explosion": 1},
	},
	{
		"id": "briar_thornvine_grips", "name": "Thornvine Vambraces", "item_id": "armor_briarwood_hands", "slot": "hands", "set": 6, "biome": "wilderness", "min_level": 20,
		"flavor": "Verdigris briar-claws laced over dark bark-hide.",
		"stats": {"power": 5.0, "attack_mult": 0.09, "crit_chance": 0.06, "crit_mult_flat": 0.18, "dot_damage_mult": 0.16, "arrow_damage_mult": 0.12, "trigger_fan_knives_on_hit": 0.08},
		"grants": {"fan_of_knives": 1},
		"skill_bonus": {"fan_of_knives": 1},
	},
	{
		"id": "briar_rootbound_greaves", "name": "Rootbound Watcher Tassets", "item_id": "armor_briarwood_legs", "slot": "legs", "set": 6, "biome": "wilderness", "min_level": 28,
		"flavor": "Split grave-moss panels over ironoak cuisses.",
		"stats": {"max_hp_flat": 52.0, "stamina": 120.0, "dodge_chance": 0.06, "damage_moving": 0.15, "pierce": 1.0, "skill_cd_mult": -0.07, "trigger_bone_spear_on_hit": 0.08},
		"grants": {"bone_spear": 1},
		"skill_bonus": {"bone_spear": 1},
	},
	{
		"id": "briar_mossstep_sabatons", "name": "Moss-Strider Sabatons", "item_id": "armor_briarwood_feet", "slot": "feet", "set": 6, "biome": "wilderness", "min_level": 20,
		"flavor": "Ironoak-shod boots bound in verdigris spurs.",
		"stats": {"move_mult": 0.12, "dodge_chance": 0.05, "stamina_regen": 0.12, "stamina_on_kill": 25.0, "air_jumps": 1.0, "bow_draw_mult": 0.10, "trigger_arrow_rain_on_hit": 0.06},
		"grants": {"ambush": 1},
		"skill_bonus": {"ambush": 1},
	},
	{
		"id": "hollow_devilbone_crown", "name": "Devilbone Horned Crown", "item_id": "armor_hollow_head", "slot": "head", "set": 7, "biome": "caves", "min_level": 24,
		"flavor": "Horned in cavern basalt and ossuary bone.",
		"stats": {"max_hp_flat": 48.0, "damage_taken_mult": -0.05, "minion_life_mult": 0.24, "flat_heal_on_kill": 3.0, "trigger_raise_dead_on_kill": 0.10, "all_skills": 1.0},
		"grants": {"summon_demon": 1},
		"skill_bonus": {"summon_demon": 1},
	},
	{
		"id": "hollow_abyssal_harness", "name": "Abyssal Devilbone Cuirass", "item_id": "armor_hollow_chest", "slot": "chest", "set": 7, "biome": "caves", "min_level": 32,
		"flavor": "Ribbed volcanic basalt laced with ossuary bone.",
		"stats": {"max_hp_flat": 82.0, "max_hp_mult": 0.09, "damage_taken_flat": -5.0, "damage_taken_mult": -0.08, "minion_damage_mult": 0.24, "dot_damage_mult": 0.18, "trigger_corpse_explosion_on_kill": 0.14},
		"grants": {"corpse_explosion": 1},
		"skill_bonus": {"corpse_explosion": 2},
	},
	{
		"id": "hollow_gargoyle_claws", "name": "Gargoyle Claw Gauntlets", "item_id": "armor_hollow_hands", "slot": "hands", "set": 7, "biome": "caves", "min_level": 22,
		"flavor": "Basalt vambraces and pale knuckle talons.",
		"stats": {"power": 6.0, "crit_chance": 0.06, "crit_mult_flat": 0.22, "melee_splash_pct": 0.26, "dot_damage_mult": 0.14, "flat_heal_on_kill": 3.0, "trigger_bone_spear_on_hit": 0.08},
		"skill_bonus": {"bone_spear": 1, "bone_shrapnel": 1},
	},
	{
		"id": "hollow_charnel_greaves", "name": "Charnel Basalt Greaves", "item_id": "armor_hollow_legs", "slot": "legs", "set": 7, "biome": "caves", "min_level": 26,
		"flavor": "Layered in oxblood demon-hide and veined cavern stone.",
		"stats": {"max_hp_flat": 58.0, "stamina": 120.0, "damage_wounded": 0.16, "minion_duration_mult": 0.20, "skill_cd_mult": -0.07, "ability_radius": 0.14, "trigger_corpse_explosion_on_kill": 0.11},
		"skill_bonus": {"bone_prison": 1},
	},
	{
		"id": "hollow_cavern_sabatons", "name": "Spurred Cavern Sabatons", "item_id": "armor_hollow_feet", "slot": "feet", "set": 7, "biome": "caves", "min_level": 20,
		"flavor": "Bone-spurred basalt treads that bite wet stone.",
		"stats": {"move_mult": 0.10, "stamina_regen": 0.12, "stamina_on_kill": 28.0, "flat_heal_on_kill": 2.0, "damage_on_kill": 0.12, "dodge_chance": 0.05},
		"skill_bonus": {"soul_harvest": 1},
	},
	{
		"id": "caldera_sovereign_crown", "name": "Diadem of the Black Cathedral", "item_id": "armor_sanctuary_head", "slot": "head", "set": 8, "biome": "sanctuary", "min_level": 30,
		"flavor": "Crowned in volcanic spire-gold.",
		"stats": {"max_hp_flat": 70.0, "damage_taken_mult": -0.07, "fire_damage_mult": 0.20, "ability_radius": 0.16, "trigger_meteor_on_crit": 0.12, "all_skills": 1.0},
		"grants": {"meteor": 1},
		"skill_bonus": {"meteor": 2},
	},
	{
		"id": "caldera_sovereign_cuirass", "name": "Mantle of the Caldera Sovereign", "item_id": "armor_sanctuary_chest", "slot": "chest", "set": 8, "biome": "sanctuary", "min_level": 34,
		"flavor": "Fluted from quenched magma-obsidian.",
		"stats": {"max_hp_flat": 105.0, "max_hp_mult": 0.12, "damage_taken_flat": -6.0, "damage_taken_mult": -0.09, "fire_damage_mult": 0.22, "trigger_fire_nova_on_hit": 0.12, "all_skills": 1.0},
		"grants": {"fire_nova": 1},
		"skill_bonus": {"fire_nova": 2},
	},
	{
		"id": "caldera_sovereign_gauntlets", "name": "Crucible-Gilt Gauntlets", "item_id": "armor_sanctuary_hands", "slot": "hands", "set": 8, "biome": "sanctuary", "min_level": 24,
		"flavor": "Articulated obsidian fingers scored with molten channels.",
		"stats": {"power": 8.0, "attack_mult": 0.10, "crit_chance": 0.07, "fire_damage_mult": 0.16, "melee_splash_pct": 0.28, "trigger_ember_edge_on_crit": 0.15},
		"grants": {"ember_edge": 1},
		"skill_bonus": {"ember_edge": 1},
	},
	{
		"id": "caldera_sovereign_greaves", "name": "Liturgical Caldera Greaves", "item_id": "armor_sanctuary_legs", "slot": "legs", "set": 8, "biome": "sanctuary", "min_level": 28,
		"flavor": "Draped in choir-crimson velvet over volcanic plate.",
		"stats": {"max_hp_flat": 65.0, "damage_taken_flat": -4.0, "stamina": 130.0, "dot_damage_mult": 0.18, "ability_radius": 0.14, "trigger_earthquake_on_hit": 0.09},
		"skill_bonus": {"earthquake": 1, "fire_tornado": 1},
	},
	{
		"id": "caldera_sovereign_sabatons", "name": "Cinder-Choir Sabatons", "item_id": "armor_sanctuary_feet", "slot": "feet", "set": 8, "biome": "sanctuary", "min_level": 22,
		"flavor": "Pointed cathedral-steel sabatons inlaid with furnace filigree.",
		"stats": {"move_mult": 0.12, "max_hp_flat": 44.0, "damage_taken_mult": -0.05, "stamina_regen": 0.14, "fire_damage_mult": 0.13, "trigger_fire_nova_on_hit": 0.08},
		"skill_bonus": {"flame_wall": 1},
	},
	{
		"id": "tideborn_deck_boots", "name": "Undertow Deck Boots", "item_id": "armor_causeway_feet", "slot": "feet", "set": 9, "biome": "drowned_causeway", "min_level": 20,
		"flavor": "Iron-shod sea-captain boots weighted with ballast lead.",
		"stats": {"move_mult": 0.11, "dodge_chance": 0.06, "knockback_mult": 0.20, "stamina_regen": 0.12, "damage_moving": 0.14},
		"skill_bonus": {"blade_dance": 1},
	},
	{
		"id": "harpooner_gauntlets", "name": "Harpooner's Broadside Grips", "item_id": "armor_causeway_hands", "slot": "hands", "set": 9, "biome": "drowned_causeway", "min_level": 24,
		"flavor": "Salt-stiffened oilskin bolted with diving brass.",
		"stats": {"power": 6.0, "attack_mult": 0.09, "projectile_speed_mult": 0.18, "pierce": 1.0, "ricochet": 1.0, "knockback_mult": 0.18},
		"grants": {"grapple_hook": 1},
		"skill_bonus": {"grapple_hook": 1},
	},
	{
		"id": "corsair_squall_greaves", "name": "Squallbreaker Coat-Greaves", "item_id": "armor_causeway_legs", "slot": "legs", "set": 9, "biome": "drowned_causeway", "min_level": 26,
		"flavor": "Waxed storm-tarpaulin tails lashed over barnacle-crusted iron.",
		"stats": {"max_hp_flat": 54.0, "stamina": 120.0, "move_mult": 0.10, "dodge_chance": 0.07, "damage_moving": 0.18, "currency_mult": 0.14},
		"skill_bonus": {"fan_of_knives": 1},
	},
	{
		"id": "vane_storm_tricorne", "name": "Vane's Barnacle Tricorne", "item_id": "armor_causeway_head", "slot": "head", "set": 9, "biome": "drowned_causeway", "min_level": 28,
		"flavor": "Hammered from the iron helm of the Drowned Causeway's captain.",
		"stats": {"max_hp_flat": 60.0, "damage_taken_mult": -0.06, "luck": 3.0, "currency_mult": 0.20, "ricochet": 1.0, "all_skills": 1.0},
		"grants": {"the_boys": 1},
		"skill_bonus": {"barrage": 1},
	},
	{
		"id": "dreadnought_corsair_coat", "name": "Dreadnought Boarding Plate", "item_id": "armor_causeway_chest", "slot": "chest", "set": 9, "biome": "drowned_causeway", "min_level": 32,
		"flavor": "Hull-iron bolted over abyssal oilskin and reef-coral.",
		"stats": {"max_hp_flat": 92.0, "max_hp_mult": 0.10, "damage_taken_flat": -6.0, "damage_taken_mult": -0.08, "passive_block_chance": 0.14, "shield_thorns": 40.0, "knockback_mult": 0.24, "trigger_shield_ricochet_on_block": 0.22},
		"grants": {"shield_ricochet": 1},
		"skill_bonus": {"shield_ricochet": 2},
	},
	{
		"id": "gorge_valkyrie_diadem", "name": "Glacier Valkyrie Diadem", "item_id": "armor_gorge_head", "slot": "head", "set": 10, "biome": "pale_gorge", "min_level": 24,
		"flavor": "Winged in living sapphire.",
		"stats": {"max_hp_flat": 54.0, "crit_chance": 0.07, "crit_mult_flat": 0.24, "skill_cd_mult": -0.08, "dodge_chance": 0.05, "all_skills": 1.0},
		"skill_bonus": {"spectral_orbit": 1},
	},
	{
		"id": "gorge_sovereign_aegis", "name": "Glacier Sovereign Aegis", "item_id": "armor_gorge_chest", "slot": "chest", "set": 10, "biome": "pale_gorge", "min_level": 28,
		"flavor": "Clad in alpine wolf-pelt and prism-core crystal.",
		"stats": {"max_hp_flat": 78.0, "max_hp_mult": 0.09, "damage_taken_flat": -5.0, "damage_taken_mult": -0.07, "stamina_regen": 0.12, "trigger_arrow_rain_on_hit": 0.07},
		"grants": {"spectral_orbit": 1},
		"skill_bonus": {"arrow_rain": 1},
	},
	{
		"id": "gorge_rimeblade_gauntlets", "name": "Rimeblade Vambraces", "item_id": "armor_gorge_hands", "slot": "hands", "set": 10, "biome": "pale_gorge", "min_level": 22,
		"flavor": "Razor-edged frost crystal fins cleave the wind.",
		"stats": {"power": 5.0, "attack_mult": 0.10, "crit_chance": 0.06, "crit_mult_flat": 0.18, "extra_attack_chance": 0.07, "trigger_whirling_axe_on_hit": 0.08},
		"grants": {"whirling_axe": 1},
		"skill_bonus": {"whirling_axe": 1},
	},
	{
		"id": "gorge_driftstrider_greaves", "name": "Driftstrider Greaves", "item_id": "armor_gorge_legs", "slot": "legs", "set": 10, "biome": "pale_gorge", "min_level": 24,
		"flavor": "Crystalline knee-shards shear snowdrifts apart.",
		"stats": {"stamina": 120.0, "stamina_regen": 0.12, "move_mult": 0.10, "dodge_chance": 0.06, "damage_moving": 0.16, "skill_cd_mult": -0.06},
		"skill_bonus": {"temporal_afterimage": 1},
	},
	{
		"id": "gorge_skyshard_sabatons", "name": "Skyshard Valkyrie Sabatons", "item_id": "armor_gorge_feet", "slot": "feet", "set": 10, "biome": "pale_gorge", "min_level": 32,
		"flavor": "Cramponed in mirror-silver and glacial glass.",
		"stats": {"move_mult": 0.13, "air_jumps": 1.0, "dodge_chance": 0.08, "stamina_regen": 0.14, "damage_moving": 0.12, "trigger_fly_on_jump": 0.09},
		"grants": {"fly": 1},
		"skill_bonus": {"fly": 1, "impale": 1},
	},
]

const QUALITY := ["naked", "cloth", "makeshift", "leather", "mail", "plate",
	"briarwood", "hollow", "causeway", "gorge", "sanctuary"]
const LADDER := [
	{4: 70.0, 0: 30.0},
	{4: 45.0, 0: 45.0, 1: 10.0},
	{4: 20.0, 0: 45.0, 1: 35.0},
	{0: 30.0, 1: 50.0, 2: 20.0},
	{0: 15.0, 1: 45.0, 2: 40.0},
	{1: 30.0, 2: 70.0},
]
const STEEL := Color(0.74, 0.78, 0.80)


static func class_weapons(current_weapon_id: String) -> Array:
	var grp := GearStats.class_group(current_weapon_id)
	return CLASS_WEAPONS.get(grp, WEAPON_POOL)


## Roll a PoE rarity (normal / magic / rare) scaled cleanly by floor depth, luck & floor_add.
## Early floors mostly drop Normal (2 mods) and Magic (4 mods); Rare (6 mods) becomes common in mid/late acts.
static func roll_poe_rarity(rng: RandomNumberGenerator, ilvl: int, floor_add: int = 0,
		luck: int = 0, is_shop: bool = false) -> String:
	if floor_add >= 2:
		return GearStats.RARITY_RARE
	var lv := maxi(1, ilvl)
	var rare_w := clampf(float(maxi(0, lv - 4)) * (1.8 if is_shop else 2.8) + float(luck) * 2.5 + float(floor_add) * 26.0, 0.0, 52.0 if is_shop else 66.0)
	if is_shop and lv < 6:
		rare_w = 0.0
	var magic_w := clampf(18.0 + float(lv) * 2.2 + float(luck) * 3.0 + float(floor_add) * 32.0, 15.0, 62.0)
	var normal_w := maxf(10.0, 100.0 - rare_w - magic_w)
	var total := normal_w + magic_w + rare_w
	var roll := rng.randf_range(0.0, total)
	if roll < rare_w:
		return GearStats.RARITY_RARE
	if roll < rare_w + magic_w:
		return GearStats.RARITY_MAGIC
	return GearStats.RARITY_NORMAL


static func _pick_unique(rng: RandomNumberGenerator, candidates: Array[Dictionary], level: int,
		biome_id: String = "") -> Dictionary:
	var lv := maxi(1, level)
	var eligible: Array[Dictionary] = []
	for u: Dictionary in candidates:
		if int(u.get("min_level", 1)) <= lv:
			eligible.append(u)
	if eligible.is_empty():
		return {}
	# Late game strongly prefers true endgame Uniques over early lottery sticks.
	var total := 0.0
	var weights: Array[float] = []
	for u: Dictionary in eligible:
		var ml := int(u.get("min_level", 1))
		var is_early := bool(u.get("early_lottery", false))
		var w := 0.35 if (lv >= 18 and is_early) else (2.5 if (lv >= 20 and ml >= 18) else 1.0)
		if lv >= 34 and ml >= 30:
			w = 3.2
		if not biome_id.is_empty() and str(u.get("biome", "")) == biome_id:
			w *= 4.0
		weights.append(w)
		total += w
	var roll := rng.randf_range(0.0, total)
	for i in eligible.size():
		roll -= weights[i]
		if roll <= 0.0:
			return eligible[i]
	return eligible[eligible.size() - 1]


static func _build_unique_piece(picked: Dictionary, level: int, _rng: RandomNumberGenerator = null,
		_current_weapon_id: String = "") -> Dictionary:
	if picked.is_empty():
		return {}
	var lv := maxi(1, level)
	var tier := ItemBases.base_tier_for_ilvl(lv)
	var is_weapon := str(picked.slot) == GearStats.WEAPON_SLOT
	var piece := {
		"slot": str(picked.slot),
		"set": int(picked.get("set", ArmorData.NONE)),
		"item_id": str(picked.item_id),
		"base_id": "unique_" + str(picked.id),
		"name": str(picked.name),
		"base_name": str(picked.name),
		"ilvl": lv,
		"level": lv,
		"tier": tier,
		"rarity": GearStats.RARITY_UNIQUE,
		"unique": true,
		"unique_id": str(picked.id),
		"flavor": str(picked.flavor),
		"stats": GearStats.scale_unique_stats(picked.stats as Dictionary, lv),
		"upgrade_level": 0,
	}
	if is_weapon:
		if picked.has("base_damage"):
			piece["base_damage"] = float(picked.base_damage)
		if picked.has("base_speed"):
			piece["base_speed"] = float(picked.base_speed)
		if picked.has("base_crit"):
			piece["base_crit"] = float(picked.base_crit)
	if picked.has("grants"):
		piece["grants"] = (picked.grants as Dictionary).duplicate()
	if picked.has("skill_bonus"):
		piece["skill_bonus"] = (picked.skill_bonus as Dictionary).duplicate()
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
	var picked := _pick_unique(rng, candidates, level)
	return _build_unique_piece(picked, level, rng, current_weapon_id)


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
	return _build_unique_piece(_pick_unique(rng, candidates, level), level, rng)


## Chest-only Unique chance:
## - Floors 3-17: ~1.5% (+0.3% per luck) for the 8 heavily nerfed early-mid lottery Uniques!
## - Floors 18+:  ~2.5%-10% for Late/Endgame Chase Uniques (genuinely rare!).
static func chest_unique_chance(ilvl: int, floor_add: int = 0, luck: int = 0) -> float:
	if ilvl < 3:
		return 0.0
	if ilvl < 18:
		return clampf(0.015 + 0.003 * float(luck) + 0.005 * float(floor_add), 0.0, 0.045)
	return clampf(0.025 + 0.002 * float(ilvl - 18) + 0.008 * float(floor_add) + 0.004 * float(luck), 0.02, 0.10)


static func roll_weapon(rng: RandomNumberGenerator, level: int, _island: int,
		weapon_id: String = "", floor_add: int = 0, allow_unique: bool = false,
		luck: int = 0, class_grp: String = "", is_shop: bool = false, forced_rarity: String = "") -> Dictionary:
	var ilvl := maxi(1, level)
	if allow_unique and not is_shop:
		if rng.randf() < chest_unique_chance(ilvl, floor_add, luck):
			var u := roll_class_unique(rng, ilvl, weapon_id if not weapon_id.is_empty() else "sword_short", true) \
				if not weapon_id.is_empty() else roll_unique(rng, ilvl, "", true)
			if not u.is_empty():
				return u
	var base := ItemBases.roll_weapon_base(rng, ilvl, class_grp, weapon_id)
	var id := weapon_id if (not weapon_id.is_empty() and State.ITEMS.has(weapon_id)) else str(base.get("item_id", "sword_short"))
	var rar := forced_rarity if not forced_rarity.is_empty() else roll_poe_rarity(rng, ilvl, floor_add, luck, is_shop)
	var imps: Array = (base.get("implicits", []) as Array).duplicate(true) if str(base.get("item_id", "")) == id else []
	var w_imp := LecternTree.weapon_implicit(id)
	if not w_imp.is_empty() and w_imp.has("stats"):
		var seen_imp := {}
		for ie in imps:
			if ie is Dictionary and ie.has("key"):
				seen_imp[str(ie.key)] = true
		for ik: String in w_imp.stats:
			if not seen_imp.has(ik):
				imps.append({"key": ik, "val": float(w_imp.stats[ik])})
	var base_nm := str(base.get("name", State.ITEMS.get(id, {}).get("name", id))) if str(base.get("item_id", "")) == id \
		else str(State.ITEMS.get(id, {}).get("name", id))
	var piece := {
		"slot": GearStats.WEAPON_SLOT,
		"set": ArmorData.NONE,
		"base_id": str(base.get("base_id", "")),
		"item_id": id,
		"name": base_nm,
		"base_name": base_nm,
		"ilvl": ilvl,
		"level": ilvl,
		"tier": int(base.get("tier", ItemBases.base_tier_for_ilvl(ilvl))),
		"base_damage": float(base.get("base_damage", 12.0)),
		"base_speed": float(base.get("base_speed", 1.0)),
		"base_crit": float(base.get("base_crit", 0.05)),
		"implicits": imps,
		"rarity": rar,
	}
	if base.has("grants") and base.grants is Dictionary and str(base.get("item_id", "")) == id:
		piece["grants"] = (base.grants as Dictionary).duplicate()
	if not w_imp.is_empty() and w_imp.has("grants"):
		var g: Dictionary = (piece.get("grants", {}) as Dictionary).duplicate()
		for gk: String in w_imp.grants:
			g[gk] = maxi(int(g.get(gk, 0)), int(w_imp.grants[gk]))
		piece["grants"] = g
	GearStats.roll_into(piece, rng, 2, 2, class_grp, rar)
	return piece


static func roll_class_weapon(rng: RandomNumberGenerator, level: int, island: int,
		current_weapon_id: String, floor_add: int = 0, allow_unique: bool = false,
		luck: int = 0, is_shop: bool = false, forced_rarity: String = "") -> Dictionary:
	var ilvl := maxi(1, level)
	if allow_unique and not is_shop:
		if rng.randf() < chest_unique_chance(ilvl, floor_add, luck):
			var u := roll_class_unique(rng, ilvl, current_weapon_id, true)
			if not u.is_empty():
				return u
	var grp := GearStats.class_group(current_weapon_id)
	return roll_weapon(rng, ilvl, island, "", floor_add, false, luck, grp, is_shop, forced_rarity)


static func roll_shield(rng: RandomNumberGenerator, level: int, _island: int,
		shield_id: String = "", floor_add: int = 0, luck: int = 0, is_shop: bool = false,
		forced_rarity: String = "") -> Dictionary:
	var ilvl := maxi(1, level)
	var base := ItemBases.roll_shield_base(rng, ilvl, shield_id)
	var id := str(base.get("item_id", "shield_buckler"))
	var rar := forced_rarity if not forced_rarity.is_empty() else roll_poe_rarity(rng, ilvl, floor_add, luck, is_shop)
	var piece := {
		"slot": GearStats.SHIELD_SLOT,
		"set": ArmorData.NONE,
		"base_id": str(base.get("base_id", "")),
		"item_id": id,
		"name": str(base.get("name", State.ITEMS.get(id, {}).get("name", id))),
		"base_name": str(base.get("name", State.ITEMS.get(id, {}).get("name", id))),
		"ilvl": ilvl,
		"level": ilvl,
		"tier": int(base.get("tier", ItemBases.base_tier_for_ilvl(ilvl))),
		"implicits": (base.get("implicits", []) as Array).duplicate(true),
		"rarity": rar,
	}
	GearStats.roll_into(piece, rng, 2, 2, "melee", rar)
	return piece


static func roll(rng: RandomNumberGenerator, level: int, island: int,
		worn: Dictionary = {}, luck: int = 0, floor_add: int = 0, slot: String = "",
		class_grp: String = "", is_shop: bool = false, forced_rarity: String = "") -> Dictionary:
	var ilvl := maxi(1, level)
	if slot == GearStats.SHIELD_SLOT:
		return roll_shield(rng, ilvl, island, "", floor_add, luck, is_shop, forced_rarity)
	if slot.is_empty():
		slot = str(ArmorData.SLOTS[rng.randi_range(0, ArmorData.SLOTS.size() - 1)])
	var rar := forced_rarity if not forced_rarity.is_empty() else roll_poe_rarity(rng, ilvl, floor_add, luck, is_shop)
	if slot in GearStats.JEWELRY:
		var jbase := ItemBases.roll_jewelry_base(rng, slot, ilvl)
		var jid := str(jbase.get("item_id", GearStats.JEWELRY[slot]))
		var jpiece := {
			"slot": slot,
			"set": ArmorData.NONE,
			"base_id": str(jbase.get("base_id", "")),
			"item_id": jid,
			"name": str(jbase.get("name", State.ITEMS[jid].name)),
			"base_name": str(jbase.get("name", State.ITEMS[jid].name)),
			"ilvl": ilvl,
			"level": ilvl,
			"tier": int(jbase.get("tier", ItemBases.base_tier_for_ilvl(ilvl))),
			"implicits": (jbase.get("implicits", []) as Array).duplicate(true),
			"rarity": rar,
		}
		GearStats.roll_into(jpiece, rng, 2, 2, class_grp, rar)
		return jpiece
	var set_index := roll_set(rng, island, int(worn.get(slot, ArmorData.NONE)), floor_add)
	var item_id := ArmorData.item_id(set_index, slot)
	var base_nm := ItemBases.armor_base_name(slot, ilvl)
	var piece := {
		"slot": slot,
		"set": set_index,
		"base_id": "armor_%s_t%d" % [slot, ItemBases.base_tier_for_ilvl(ilvl)],
		"item_id": item_id,
		"name": base_nm,
		"base_name": base_nm,
		"ilvl": ilvl,
		"level": ilvl,
		"tier": ItemBases.base_tier_for_ilvl(ilvl),
		"implicits": ItemBases.armor_implicits(slot, ilvl),
		"rarity": rar,
	}
	GearStats.roll_into(piece, rng, 2, 2, class_grp, rar)
	return piece


static func make_piece(rng: RandomNumberGenerator, level: int, slot: String,
		set_index: int, _rank: int, count: int, class_grp: String = "") -> Dictionary:
	var ilvl := maxi(1, level)
	var rar := GearStats.RARITY_RARE if count >= 5 else (GearStats.RARITY_MAGIC if count >= 3 else GearStats.RARITY_NORMAL)
	if slot in GearStats.JEWELRY:
		return roll(rng, ilvl, 1, {}, 0, 0, slot, class_grp, false, rar)
	var item_id := ArmorData.item_id(set_index, slot)
	var base_nm := ItemBases.armor_base_name(slot, ilvl)
	var piece := {
		"slot": slot,
		"set": set_index,
		"item_id": item_id,
		"name": base_nm,
		"base_name": base_nm,
		"ilvl": ilvl,
		"level": ilvl,
		"tier": ItemBases.base_tier_for_ilvl(ilvl),
		"implicits": ItemBases.armor_implicits(slot, ilvl),
		"rarity": rar,
	}
	GearStats.roll_into(piece, rng, 2, count, class_grp, rar)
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
	return "%s  ·  iLvl %d  ·  %s" % [GearStats.display_name(piece), int(piece.get("ilvl", piece.get("level", 1))), ", ".join(GearStats.lines(piece.get("stats", {}), piece))]


static func offer_description(piece: Dictionary) -> String:
	var lines := GearStats.lines(piece.get("stats", {}), piece)
	var ilvl := int(piece.get("ilvl", piece.get("level", 1)))
	var rar_lbl := GearStats.rarity_label(rarity_of(piece)).to_upper()
	var t := int(piece.get("tier", ItemBases.base_tier_for_ilvl(ilvl)))
	var t_lbl := "%s · iLvl %d · T%d %s" % [rar_lbl, ilvl, t, GearStats.tier_name(t).to_upper()]
	if str(piece.get("slot", "")) == GearStats.WEAPON_SLOT:
		var phys := GearStats.weapon_phys_line(str(piece.item_id), piece)
		if not phys.is_empty():
			lines.insert(0, phys)
		lines.insert(0, "%s  ·  %s  ·  Sells for %dg" % [GearStats.archetype_label(str(piece.item_id)), t_lbl, GearStats.sell_price(piece)])
	elif piece.slot in ArmorData.SLOTS:
		lines.insert(0, "%s  ·  %s%% %s guard" % [t_lbl, String.num(ArmorData.reduction_for(piece.set, piece.slot) * 100.0, 1),
			"head" if piece.slot == "head" else "body"])
	else:
		lines.insert(0, t_lbl)
	lines.append("Equip now (or sell for %d gold)." % GearStats.sell_price(piece))
	return "\n".join(lines)


static func rarity_of(piece: Dictionary) -> String:
	if piece.is_empty():
		return GearStats.RARITY_NORMAL
	if bool(piece.get("unique", false)):
		return GearStats.RARITY_UNIQUE
	if piece.has("rarity"):
		return GearStats.normalize_rarity(str(piece.rarity))
	var count := GearStats.explicit_mod_count(piece)
	if count >= 5:
		return GearStats.RARITY_RARE
	if count >= 3:
		return GearStats.RARITY_MAGIC
	return GearStats.RARITY_NORMAL


static func colour_of(piece: Dictionary) -> Color:
	return GearStats.rarity_color(rarity_of(piece))
