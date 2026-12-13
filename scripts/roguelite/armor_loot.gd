extends RefCounted
## The armour a reward chest offers: a slot, a set the level's ladder can afford,
## and one to three modifiers welded to the piece. A piece is
## never plain: the first row is welded on every roll, and the better the gear -
## the set it is cut from and the promise it came off - the more rows ride it.
## The only body that gets a bare piece is one that has maxed every row its hands
## can still take, where there is nothing left in the pool to weld.
##
## The roll is pure but for the generator it is handed. The director owns the
## run's seed, so the same run and the same chest answer the same piece, and
## nothing here touches a scene or grants an upgrade. Gear packs only the chosen
## piece; only explicitly equipping it activates its welded rows.
##
## Quality is the share of a blow a set stops (`armor_data.gd`). `naked` and
## `cloth` are never rolled - the first is what a body is born in, the second is
## the town's own robe - and a piece never rolls below the set the body already
## wears in that slot, so a chest is always a piece worth the walk to it.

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
## One row is welded on every piece; quality buys the rest. The second is rolled
## from the poorest set a chest pays (makeshift, `QUALITY` index 2) and gains a
## step for each quality rank the piece is worth above it. The third only opens on
## gear worth an island's best - mail, plate, or a lesser set a better promise has
## raised that far - and is likelier the better the piece. `EXTRA_CAP` keeps a
## single piece from ever being a card of its own.
const WELD_RANK := 2
const SECOND_CHANCE := 0.30
const SECOND_STEP := 0.18
const THIRD_RANK := 4
const THIRD_CHANCE := 0.10
const THIRD_STEP := 0.20
const EXTRA_CAP := 0.90
## Steel: the colour of a piece with no tier of its own.
const STEEL := Color(0.74, 0.78, 0.80)
static var _hands: Array[String] = []


## Training unlocks do not gate field loot. The normal slot rules still
## govern equipping a weapon, shield, or focus from its owner's pack.
static func roll_hand_gear(rng: RandomNumberGenerator) -> String:
	if _hands.is_empty():
		for id: String in State.ITEMS:
			var slot := str(State.ITEMS[id].get("slot", ""))
			if slot in ["main", "off"] and State.EquipmentRules.allowed(State.ITEMS[id], slot):
				_hands.append(id)
	return _hands[rng.randi_range(0, _hands.size() - 1)]


## One piece, rolled for a body wearing `worn` (`{slot: set index}`). `exclude`
## is the rows already at their ceiling or already bought this chest, and
## `carrier_tags` is the hand families the body can use, so a piece never welds a
## staff row onto a bow. `floor_add` raises the set floor by that many quality
## ranks: a legendary Gear chest pays a set nobody would find on this island.
static func roll(rng: RandomNumberGenerator, level: int, island: int,
		worn: Dictionary = {}, luck: int = 0, exclude: Array = [],
		carrier_tags: Array = [], floor_add: int = 0, slot: String = "") -> Dictionary:
	if slot.is_empty():
		slot = str(ArmorData.SLOTS[rng.randi_range(0, ArmorData.SLOTS.size() - 1)])
	var set_index := roll_set(rng, island, int(worn.get(slot, ArmorData.NONE)),
		floor_add)
	var item_id := ArmorData.item_id(set_index, slot)
	var item: Dictionary = State.ITEMS.get(item_id, {})
	var piece := {
		"slot": slot,
		"set": set_index,
		"item_id": item_id,
		"name": str(item.get("name", slot.capitalize())),
		"level": maxi(1, level),
		"mods": [],
	}
	var welded: Array[String] = Mods.roll_shelf(rng, Mods.SOURCE_WELD, island,
		modifier_count(rng, weld_rank(set_index, floor_add)), luck, exclude,
		carrier_tags)
	if welded.is_empty():
		# A chest's piece is welded unless the body has spent the whole pool: a
		# body deep enough into a run has maxed every row the weld sells, so the
		# one row it welds comes off the whole pool its hands can still carry -
		# never a row outside the carrier's kit.
		var forced := Mods.pick_legal(rng, exclude, carrier_tags)
		if not forced.is_empty():
			welded.append(forced)
	piece["mods"] = welded
	return piece


## The set a chest rolls, never worse than `floor_set`. The island's row is
## filtered to the sets that clear the floor and rolled by weight; an island
## whose whole row sits below the floor answers the floor itself, so a plate body
## is handed plate rather than a downgrade it would have to refuse.
static func roll_set(rng: RandomNumberGenerator, island: int, floor_set: int,
		floor_add: int = 0) -> int:
	var floor_rank := quality_rank(floor_set) + maxi(0, floor_add)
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


## How good a piece counts for its weld: the rank of the set it is cut from on the
## `QUALITY` ladder, plus the promise's own rank (`floor_add`, already one reason
## the set rolled higher). A piece already floored at the best set is still better
## when a legendary chest paid it.
static func weld_rank(set_index: int, floor_add: int = 0) -> int:
	return maxi(0, quality_rank(set_index) + maxi(0, floor_add))


## How many rows a piece welds: always one, the second on a roll that the piece's
## rank raises, and the third only from `THIRD_RANK` on a roll of its own.
static func modifier_count(rng: RandomNumberGenerator, rank: int) -> int:
	var second := clampf(SECOND_CHANCE + SECOND_STEP * float(rank - WELD_RANK),
		0.0, EXTRA_CAP)
	if rng.randf() >= second:
		return 1
	if rank < THIRD_RANK:
		return 2
	var third := clampf(THIRD_CHANCE + THIRD_STEP * float(rank - THIRD_RANK),
		0.0, EXTRA_CAP)
	return 3 if rng.randf() < third else 2


# --- presentation -----------------------------------------------------------

## The piece's own name, as the catalogue calls the same set on the town's racks.
static func title_of(piece: Dictionary) -> String:
	return str(piece.get("name", "Armour")).to_upper()


## The short line under the pop's name: its item level and, when it has any, how
## many modifiers ride it. The names themselves go in the HUD's line - a world
## label wide enough for three of them would cover the island.
static func detail_of(piece: Dictionary) -> String:
	var line := "LV %d" % maxi(1, int(piece.get("level", 1)))
	var mods := _mods_of(piece)
	if not mods.is_empty():
		line += "  ·  +%d" % mods.size()
	return line


## What the HUD keeps: the piece, its level, and the names of what is welded on.
static func status_line(piece: Dictionary) -> String:
	var line := "%s  ·  %s" % [title_of(piece), detail_of(piece)]
	var mods := _mods_of(piece)
	if mods.is_empty():
		return line
	var names := PackedStringArray()
	for id in mods:
		names.append(str(Mods.name_of(str(id))).to_upper())
	return "%s  %s" % [line, ", ".join(names)]


## Read the actual welded effects before choosing, not just their count.
static func offer_description(piece: Dictionary) -> String:
	var lines := PackedStringArray()
	var slot := str(piece.get("slot", ""))
	if slot in ArmorData.SLOTS:
		lines.append("Stops %s%% %s damage when equipped." % [
			String.num(ArmorData.reduction_for(int(piece.set), slot) * 100.0, 1),
			"head-hit" if slot == "head" else "body-hit"])
	else:
		var item: Dictionary = State.ITEMS.get(str(piece.get("item_id", "")), {})
		lines.append(str(item.get("summary", "")))
		var detail := str(item.get("detail", ""))
		if not detail.is_empty() and detail != lines[0]:
			lines.append(detail)
	for id in _mods_of(piece):
		lines.append("%s: %s" % [Mods.name_of(str(id)), Mods.description_of(str(id))])
	lines.append("Equips on pickup. Replaced gear drops to the ground.")
	return "\n".join(lines)


## The colour a piece is drawn in: the tier of its best modifier, steel when it
## carries none. A common row is common loot, not a signal, so it stays steel.
static func colour_of(piece: Dictionary) -> Color:
	var rank := -1
	for id in _mods_of(piece):
		rank = maxi(rank, Mods.RARITIES.find(Mods.rarity_of(str(id))))
	if rank <= 0:
		return STEEL
	return Mods.RARITY_COLOUR.get(str(Mods.RARITIES[rank]), STEEL)


## The piece's welded modifier ids, whatever a dictionary that came off the wire
## carried in `mods`.
static func _mods_of(piece: Dictionary) -> Array:
	var raw: Variant = piece.get("mods", [])
	return raw if raw is Array else []
