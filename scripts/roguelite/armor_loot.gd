extends RefCounted
## Host-seeded, instance-bound field gear. The set controls the armour mesh
## and guard. Each roll owns its stat values even when another roll looks alike.
const GearStats = preload("res://scripts/roguelite/gear_stats.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const ArmorData = preload("res://scripts/armor_data.gd")
const State = preload("res://scripts/player_state.gd")

## Worst to best, by the figure the set stops. Makeshift and leather share a
## body figure, so leather ranks above it only as the better-made of the two.
const QUALITY := ["naked", "cloth", "makeshift", "leather", "mail", "plate"]
## The sets a chest rolls off, by island (1-based): every island's row is a
## weight per *set index* in `ArmorData.SET_IDS`. The last row carries every
## island past it, so an endless run still rides one ladder.
const LADDER := [
	{4: 60.0, 0: 40.0},
	{4: 30.0, 0: 45.0, 1: 25.0},
	{4: 15.0, 0: 40.0, 1: 45.0},
	{4: 5.0, 0: 25.0, 1: 45.0, 2: 25.0},
	{0: 15.0, 1: 45.0, 2: 40.0},
]
const STEEL := Color(0.74, 0.78, 0.80)


## Caches and hoards roll armour. A Gear chest supplies the exact slot, including
## one jewel that scales with island depth rather than a physical armour set.
static func roll(rng: RandomNumberGenerator, level: int, island: int,
		worn: Dictionary = {}, luck: int = 0, floor_add: int = 0, slot: String = "") -> Dictionary:
	if slot.is_empty():
		slot = str(ArmorData.SLOTS[rng.randi_range(0, ArmorData.SLOTS.size() - 1)])
	var set_index := ArmorData.NONE
	var rank := clampi(island + 1, 2, 5)
	if slot in ArmorData.SLOTS:
		set_index = roll_set(rng, island, int(worn.get(slot, ArmorData.NONE)), floor_add)
		rank = quality_rank(set_index)
	var count := clampi(2 + floor_add, 2, 4)
	if count < 4 and rng.randf() < 0.12 * (rank - 2) + 0.03 * luck:
		count += 1
	return make_piece(rng, level, slot, set_index, rank + floor_add, count)


## Shops use the same stats with their own fixed materials and grades.
static func make_piece(rng: RandomNumberGenerator, level: int, slot: String,
		set_index: int, rank: int, count: int) -> Dictionary:
	var item_id: String = GearStats.JEWELRY[slot] if slot in GearStats.JEWELRY else ArmorData.item_id(set_index, slot)
	var piece := {"slot":slot, "set":set_index, "item_id":item_id,
		"name":State.ITEMS[item_id].name, "level":maxi(1, level)}
	GearStats.roll_into(piece, rng, rank, count)
	return piece


## The set a chest rolls, never worse than `floor_set`. The island's row is
## filtered to the sets that clear the floor and rolled by weight; an island
## whose whole row sits below the floor answers the floor itself, so a plate body
## is handed plate rather than a downgrade it would have to refuse.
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
		# An island whose whole row sits under the floor answers the floor itself,
		# which is the one piece this island could never have paid.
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


## The set that sits at one quality rank, clamped to the best there is.
static func _set_at_rank(rank: int) -> int:
	var best := 0
	var best_rank := -2
	for index in ArmorData.SET_IDS.size():
		var held := quality_rank(index)
		if held <= rank and held > best_rank:
			best = index
			best_rank = held
	return best


## How good a set is, worst to best. `ArmorData.NONE` and anything outside the
## table answer -1, which every row clears: a body wearing nothing is floored by
## nothing.
static func quality_rank(set_index: int) -> int:
	if set_index < 0 or set_index >= ArmorData.SET_IDS.size():
		return -1
	return QUALITY.find(str(ArmorData.SET_IDS[set_index]))


## A short receipt for armour placed in the pack rather than chosen off a lid.
static func status_line(piece: Dictionary) -> String:
	return "%s  ·  LV %d  ·  %s" % [piece.name, piece.level, ", ".join(GearStats.lines(piece.stats))]


static func offer_description(piece: Dictionary) -> String:
	var lines := GearStats.lines(piece.stats)
	if piece.slot in ArmorData.SLOTS:
		lines.insert(0, "%s%% %s guard" % [String.num(ArmorData.reduction_for(piece.set, piece.slot) * 100.0, 1),
			"head" if piece.slot == "head" else "body"])
	lines.append("Equips now. Replaced gear drops.")
	return "\n".join(lines)


## A named chest or shelf grade wins over a lucky extra stat. Untyped cache
## rolls use the same stat-count bands as their loot flash.
static func rarity_of(piece: Dictionary) -> String:
	if piece.has("rarity"): return piece.rarity
	if piece.is_empty(): return Mods.RARITY_COMMON
	match piece.stats.size():
		4: return Mods.RARITY_LEGENDARY
		3: return Mods.RARITY_EPIC
	return Mods.RARITY_COMMON


static func colour_of(piece: Dictionary) -> Color:
	var rarity := rarity_of(piece)
	return STEEL if rarity == Mods.RARITY_COMMON else Mods.RARITY_COLOUR[rarity]
