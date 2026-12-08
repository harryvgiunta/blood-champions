extends RefCounted
## A stand sells a right (personal keys), a physical piece (band gold), or a
## dose (band stock). Only the checked host mutates the roster. A guest's key
## receipt is verified by the session; never resolve its price on the host.

const State = preload("res://scripts/player_state.gd")
const Gear = preload("res://scripts/equipment_rules.gd")
const Weapons = preload("res://scripts/roguelite/weapon_registry.gd")

static func use(town, actor, item_id: String) -> Dictionary:
	return _transact(town, actor, item_id, 0)

static func caption(town, actor, item_id: String) -> String:
	var plan := _quote(town, actor, item_id, 0)
	return "G - %s · %s" % [str(State.ITEMS.get(item_id, {}).get("name", item_id)), plan.message]

## Session-only host entry points. A request cannot provide an actor, price,
## target set, entitlement flag or merc id to either end of the transaction.
static func remote_check(town, actor, item_id: String, peer_id: int) -> Dictionary:
	if not _remote_peer(town, peer_id):
		return _no("No guest at this stand.")
	return _quote(town, actor, item_id, peer_id)

static func use_remote(town, actor, item_id: String, peer_id: int) -> Dictionary:
	if not _remote_peer(town, peer_id):
		return _no("No guest at this stand.")
	return _transact(town, actor, item_id, peer_id)

static func _remote_peer(town, peer_id: int) -> bool:
	return peer_id > 1 and town != null and town.host != null and town.host.controller != null \
		and not town.host.warband.lent and peer_id != int(town.host.controller.local_peer_id)

static func _no(line: String) -> Dictionary:
	return {"ok": false, "message": line}

static func _quote(town, actor, id: String, peer: int) -> Dictionary:
	var world = town.host if town != null else null
	if world == null or world.controller == null or not is_instance_valid(actor) \
			or world.controller.active_body(peer) != actor or not actor.alive or actor.downed:
		return _no("Only the living body at the stand can choose.")
	var band = world.warband
	var merc := int(world.controller.merc_of(actor))
	if band == null or not band.roster.is_alive(merc) or band.roster.is_reserve(merc):
		return _no("No active mercenary.")
	var item: Dictionary = State.ITEMS.get(id, {})
	if item.is_empty():
		return _no("No such exhibit.")
	var director = world.roguelite
	var runner = null
	if director != null and director.is_running():
		if not Weapons.has(id) or not director.at_field_armorer(actor):
			return _no("Approach the field armorer.")
		runner = director.player_for(actor)
		if runner == null or runner.hands_locked_now():
			return _no("The hands are locked for this run.")
	elif town.armory == null or town.armory.service_at(actor.global_position) != "armory_item:" + id:
		return _no("Approach this stand.")
	var supply := str(item.get("supply", ""))
	var price := int(item.get("price", 0))
	var plan := {"ok": true, "merc": merc, "gold": 0, "keys": 0, "issue": false}
	if not supply.is_empty():
		var count := State.item_bundle(id)
		plan.gold = price * count
		plan["action"] = "supply"
		plan["message"] = "Buy %d for %d gold · %d in pack" % [count, plan.gold, band.supply_count(supply)]
	elif not item.get("category", "") in Gear.EQUIPPABLE:
		plan["action"] = "inspect"
		plan["message"] = "Inspect only · %s" % item.get("detail", "Not worn or sold.")
	else:
		if band.is_gear_locked(merc):
			return _no("%s's kit is locked." % band.roster.name_of(merc))
		var worn: Dictionary = band.roster.equipped_of(merc)
		var slot := Gear.auto_slot(item, worn)
		if not Gear.allowed(item, slot):
			return _no("No fitting slot.")
		# TAB in a run is local to the runner; the roster can still mirror the
		# set the mercenary left town wearing. Fit the set actually in hand.
		var target := int(runner.active_set) if runner != null else int(band.roster.active_weapon_set(merc))
		var weapon := Weapons.has(id)
		if not weapon and slot == "off" and Gear.two_handed(State.ITEMS.get(worn.main, {})):
			# A shield should not evict a bow. Take up the other set when it
			# has a free forearm; refuse before charging when neither does.
			target = 1 - target
			var other: Dictionary = band.roster.weapon_set_pair(merc, target)
			if Gear.two_handed(State.ITEMS.get(other.main, {})):
				return _no("Both sets need two hands. Free an off-hand first.")
		var pair: Dictionary = band.roster.weapon_set_pair(merc, target)
		var fitted := str(pair.get(slot, worn.get(slot, ""))) == id
		plan["action"] = "fit"
		plan["slot"] = slot
		plan["target"] = target
		plan.issue = weapon
		plan["message"] = "Equipped" if fitted else ("Equip in Set %d · no cost" % (target + 1) if weapon else "Equip · no cost")
		if weapon and peer == 0:
			var ledger = town.get_node_or_null("/root/Roguelite")
			if ledger == null:
				return _no("Personal ledger unavailable.")
			if not ledger.is_unlocked(id):
				plan.keys = ledger.unlock_cost_of(id)
				plan.message = "Unlock & equip · %d keys" % plan.keys
				if int(ledger.keys) < int(plan.keys):
					return _no("Need %d keys · you have %d" % [plan.keys, ledger.keys])
		elif not plan.issue and not fitted and band.stash.pooled_count(id) == 0 \
				and band._worn_donor(merc, id, true).is_empty():
			if band.stash.owns(id, band.roster):
				return _no("Already worn by another fighter; no spare available.")
			if price <= 0:
				return _no("Not for sale.")
			plan.gold = price
			plan.message = "Buy & equip · %d gold" % price
	if int(plan.gold) > int(band.gold()):
		return _no("%s · only %d gold available" % [plan.message, band.gold()])
	return plan

static func _transact(town, actor, id: String, peer: int) -> Dictionary:
	var plan := _quote(town, actor, id, peer)
	if not plan.ok or plan.action == "inspect":
		return plan
	var world = town.host
	var band = world.warband
	if band.lent or not actor.authoritative:
		return _no("This choice needs confirmation from the host.")
	if plan.action == "supply":
		return band.buy_gear(id)
	var ledger = town.get_node_or_null("/root/Roguelite") if peer == 0 and Weapons.has(id) else null
	if int(plan.keys) > 0:
		var unlocked: Dictionary = ledger.unlock_weapon(id)
		if not unlocked.ok:
			return unlocked
	var bought := -1
	if int(plan.gold) > 0:
		if not band.spend_gold(plan.gold):
			return _no("The purse cannot cover that piece.")
		bought = band.stash.add(id)
	var result: Dictionary = band.fit_armory(plan.merc, plan.target, plan.slot, id, plan.issue)
	if not result.ok:
		if bought >= 0 and band.stash.remove(id, 1, bought):
			band.award_gold(plan.gold)
		if int(plan.keys) > 0:
			ledger.refund_armory_unlock(id)
		return result
	if ledger != null and ledger.needs_forge(id):
		ledger.mark_forged(id)
	if world.roguelite != null and world.roguelite.is_running():
		world.roguelite.show_armory_hand(actor, id)
	result.message = "%s equipped." % State.ITEMS[id].name
	result["keys"] = plan.keys
	result["gold"] = plan.gold
	return result
