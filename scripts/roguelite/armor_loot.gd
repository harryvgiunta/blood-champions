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
		"stats": {"fire_damage_mult": 0.35, "spell_damage_mult": 0.18, "cast_speed_mult": 0.20, "ability_radius": 0.25, "trigger_meteor_on_crit": 0.20},
		"grants": {"fireball": 2},
		"skill_bonus": {"meteor": 2},
	},
	{
		"id": "ossuary_choir", "name": "Ossuary Choir", "item_id": "staff_bone", "slot": "main",
		"flavor": "When it sings, the dead answer in harmony.",
		"stats": {"spell_damage_mult": 0.32, "minion_damage_mult": 0.35, "minion_duration_mult": 0.30, "minion_life_mult": 0.35, "pierce": 2.0, "cast_speed_mult": 0.14, "flat_heal_on_kill": 3.0, "trigger_corpse_explosion_on_kill": 0.25, "trigger_raise_dead_on_kill": 0.16},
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
]

const QUALITY := ["naked", "cloth", "makeshift", "leather", "mail", "plate"]
const LADDER := [
	{4: 60.0, 0: 40.0},
	{4: 30.0, 0: 45.0, 1: 25.0},
	{4: 15.0, 0: 40.0, 1: 45.0},
	{4: 5.0, 0: 25.0, 1: 45.0, 2: 25.0},
	{0: 15.0, 1: 45.0, 2: 40.0},
]
const STEEL := Color(0.74, 0.78, 0.80)


static func roll_unique_armor(rng: RandomNumberGenerator, level: int) -> Dictionary:
	var candidates: Array[Dictionary] = []
	for u: Dictionary in UNIQUES:
		if str(u.slot) != GearStats.WEAPON_SLOT:
			candidates.append(u)
	if candidates.is_empty():
		return {}
	var picked: Dictionary = candidates[rng.randi_range(0, candidates.size() - 1)]
	var piece := {
		"slot": str(picked.slot),
		"set": int(picked.get("set", ArmorData.NONE)),
		"item_id": str(picked.item_id),
		"name": str(picked.name),
		"base_name": str(picked.name),
		"level": maxi(1, level),
		"tier": clampi(1 + int((level - 1) / 8), 1, 4),
		"rarity": GearStats.RARITY_UNIQUE,
		"unique": true,
		"unique_id": str(picked.id),
		"flavor": str(picked.flavor),
		"stats": (picked.stats as Dictionary).duplicate(),
		"upgrade_level": 0,
	}
	if picked.has("grants"):
		piece["grants"] = (picked.grants as Dictionary).duplicate()
	if picked.has("skill_bonus"):
		piece["skill_bonus"] = (picked.skill_bonus as Dictionary).duplicate()
	return piece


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
	var picked: Dictionary = candidates[rng.randi_range(0, candidates.size() - 1)]
	var piece := {
		"slot": str(picked.slot),
		"set": int(picked.get("set", ArmorData.NONE)),
		"item_id": str(picked.item_id),
		"name": str(picked.name),
		"base_name": str(picked.name),
		"level": maxi(1, level),
		"tier": clampi(1 + int((level - 1) / 8), 1, 4),
		"rarity": GearStats.RARITY_UNIQUE,
		"unique": true,
		"unique_id": str(picked.id),
		"flavor": str(picked.flavor),
		"stats": (picked.stats as Dictionary).duplicate(),
		"upgrade_level": 0,
	}
	if picked.has("grants"):
		piece["grants"] = (picked.grants as Dictionary).duplicate()
	if picked.has("skill_bonus"):
		piece["skill_bonus"] = (picked.skill_bonus as Dictionary).duplicate()
	return piece


static func roll_shield(rng: RandomNumberGenerator, level: int, island: int,
		shield_id: String = "", floor_add: int = 0, luck: int = 0) -> Dictionary:
	var id := shield_id
	if id.is_empty() or not State.ITEMS.has(id):
		var pool: Array = GearStats.SHIELD_IDS
		if island <= 1 and floor_add <= 0 and rng.randf() < 0.72:
			id = "shield_buckler" if rng.randf() < 0.52 else "shield_kite"
		else:
			id = str(pool[rng.randi_range(0, pool.size() - 1)])
	var rank := clampi(island + 1 + floor_add, 2, 6)
	var count := clampi(2 + floor_add, 2, 5)
	if count < 5 and rng.randf() < 0.18 + 0.12 * float(island - 1) + 0.03 * float(luck):
		count += 1
	var implicit := LecternTree.weapon_implicit(id)
	var piece := {
		"slot": GearStats.SHIELD_SLOT,
		"set": ArmorData.NONE,
		"item_id": id,
		"name": str(State.ITEMS[id].name),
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
		worn: Dictionary = {}, luck: int = 0, floor_add: int = 0, slot: String = "") -> Dictionary:
	if slot == GearStats.SHIELD_SLOT:
		return roll_shield(rng, level, island, "", floor_add, luck)
	if slot.is_empty():
		slot = str(ArmorData.SLOTS[rng.randi_range(0, ArmorData.SLOTS.size() - 1)])
	var set_index := ArmorData.NONE
	var rank := clampi(island + 1, 2, 5)
	if slot in ArmorData.SLOTS:
		set_index = roll_set(rng, island, int(worn.get(slot, ArmorData.NONE)), floor_add)
		rank = quality_rank(set_index)
	var count := clampi(2 + floor_add, 2, 5)
	if count < 4 and rng.randf() < 0.14 * float(rank - 2) + 0.04 * float(luck):
		count += 1
	var piece := make_piece(rng, level, slot, set_index, rank + floor_add, count)
	piece["rarity"] = _rarity_for_count(count, floor_add)
	return piece


static func make_piece(rng: RandomNumberGenerator, level: int, slot: String,
		set_index: int, rank: int, count: int) -> Dictionary:
	var item_id: String = GearStats.JEWELRY[slot] if slot in GearStats.JEWELRY else ArmorData.item_id(set_index, slot)
	var piece := {"slot": slot, "set": set_index, "item_id": item_id,
		"name": State.ITEMS[item_id].name, "level": maxi(1, level)}
	GearStats.roll_into(piece, rng, rank, count)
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
	var rank := clampi(island + 1 + floor_add, 2, 6)
	var count := clampi(2 + floor_add, 2, 5)
	if count < 5 and rng.randf() < 0.22 + 0.12 * float(island - 1) + 0.03 * float(luck):
		count += 1
	var implicit := LecternTree.weapon_implicit(id)
	var piece := {
		"slot": GearStats.WEAPON_SLOT,
		"set": ArmorData.NONE,
		"item_id": id,
		"name": str(State.ITEMS[id].name),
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
	if str(piece.get("slot", "")) == GearStats.WEAPON_SLOT:
		lines.insert(0, "%s  ·  TIER %d  ·  Sells for %dg" % [GearStats.archetype_label(str(piece.item_id)), int(piece.get("tier", 1)), GearStats.sell_price(piece)])
	elif piece.slot in ArmorData.SLOTS:
		lines.insert(0, "%s%% %s guard" % [String.num(ArmorData.reduction_for(piece.set, piece.slot) * 100.0, 1),
			"head" if piece.slot == "head" else "body"])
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
