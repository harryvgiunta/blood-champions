extends RefCounted
## Host-authored personal stock. Seeded separately from the next encounter and
## chest. Buying or removing an economy perk never rerolls an existing offer.

const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const Skills = preload("res://scripts/ability_rules.gd")
const MARKET_INVESTMENTS := ["collectors_bounty", "special_delivery"]
const TRAINING_STEP := 12


static func _dice(run, level: int, slot: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([run.engine.run_seed, run.player_id, level, slot])
	return rng


static func _ware(id: String, level: int) -> Dictionary:
	var tier := Mods.rarity_of(id)
	var price := Mods.stall_price(tier, level)
	return {"id": id, "name": Mods.name_of(id), "rarity": tier,
		"list_price": price, "price": price}


static func deal(run, level: int, island: int, count: int, market: bool) -> Array[Dictionary]:
	var stock: Array[Dictionary] = []
	var tags: Array = run.carrier_tags()
	var taken: Array = run.maxed_mods()
	# A player can commit to the economy at the first market even without
	# seeing a Luck gate. A capped investment frees its slot for a new roll.
	if market:
		for id in MARKET_INVESTMENTS:
			if not taken.has(id) and Mods.row_fits_carrier(id, tags):
				stock.append(_ware(id, level))
				taken.append(id)
	for id in Mods.roll_shelf(_dice(run, level, 0), Mods.SOURCE_STALL, island,
			count - stock.size(), run.luck(), taken, tags):
		stock.append(_ware(id, level))
	update(run, stock, level, island)
	return stock


static func _price(ware: Dictionary, discount: float) -> int:
	var scale := 0.5 if ware.get("bargain", false) else 1.0
	if ware.rarity != Mods.RARITY_GREED:
		scale *= 1.0 - discount
	return maxi(1, roundi(ware.list_price * scale))


## First try to restock an eligible item the buyer uses. Fall back to normal
## stock, never a duplicate, compact, or discounted Greed obligation.
static func _delivery(run, stock: Array, slot: int, level: int, island: int) -> String:
	var rng := _dice(run, level, slot)
	var tags: Array = run.carrier_tags()
	var taken: Array = run.maxed_mods()
	for ware in stock:
		taken.append(ware.id)
	var tiers := Mods.source_tiers(Mods.SOURCE_STALL, island)
	var owned: Array[String] = []
	for id in run.engine.stacks:
		var tier := Mods.rarity_of(id)
		if tier != Mods.RARITY_GREED and tiers.has(tier) and not taken.has(id) and Mods.row_fits_carrier(id, tags):
			owned.append(id)
	if not owned.is_empty():
		return owned[rng.randi_range(0, owned.size() - 1)]
	for row in Mods.live_rows():
		if row.rarity == Mods.RARITY_GREED:
			taken.append(row.id)
	var ids := Mods.roll_shelf(rng, Mods.SOURCE_STALL, island, 1, run.luck(), taken, tags)
	return ids[0] if not ids.is_empty() else ""


static func update(run, stock: Array, level: int, island: int) -> bool:
	var changed := false
	var discount := float(run.engine.stat("shop_discount"))
	var delivered := 0
	for ware in stock:
		delivered = maxi(delivered, int(ware.get("delivery", 0)))
		if not ware.has("list_price") or ware.get("sold", false):
			continue
		var cost := _price(ware, discount)
		if cost != ware.price:
			ware.price = cost
			changed = true
	for slot in range(delivered + 1, roundi(run.engine.stat("shop_offers")) + 1):
		var id := _delivery(run, stock, slot, level, island)
		if id.is_empty():
			break
		var ware := _ware(id, level)
		ware.bargain = true
		ware.delivery = slot
		ware.price = _price(ware, discount)
		stock.append(ware)
		changed = true
	return changed


## A lesson is one more rank, not a new unlock. Rebuild these quotes from
## the current kit on both display and purchase, including implicit starters.
static func training(run, level: int) -> Array[Dictionary]:
	var offers: Array[Dictionary] = []
	var tags: Array = run.carrier_tags()
	var discount := float(run.engine.stat("shop_discount"))
	for id in run.trainable_abilities():
		offers.append({"id": id, "name": str(Skills.by_id(id).name).capitalize(),
			"kind": "ability", "rank": run.ability_level(id), "rarity": Mods.RARITY_COMMON})
	for row in run.engine.mod_list():
		var id: String = row.id
		if row.stacks >= Mods.max_stacks(id) or not Mods.row_fits_carrier(id, tags):
			continue
		offers.append({"id": id, "name": row.name, "kind": "mod", "rank": row.stacks, "rarity": row.rarity})
	for ware in offers:
		ware.list_price = Mods.stall_price(ware.rarity, level) + TRAINING_STEP * (ware.rank - 1)
		ware.price = _price(ware, discount)
	return offers
