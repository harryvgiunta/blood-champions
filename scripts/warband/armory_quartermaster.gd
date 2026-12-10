extends RefCounted
## Keys buy a personal practice issue, never a physical copy. Only the host
## fits a weapon or shield to the visitor's kit.

const State = preload("res://scripts/player_state.gd")
const Weapons = preload("res://scripts/roguelite/weapon_registry.gd")
const Gear = preload("res://scripts/equipment_rules.gd")

static func use(town, actor, item_id: String, slot: String) -> Dictionary:
	return _transact(town, actor, item_id, 0, slot)

static func caption(town, actor, item_id: String) -> String:
	var slot := Weapons.armory_slot(item_id)
	var plan := _quote(town, actor, item_id, 0, slot)
	var item: Dictionary = State.ITEMS.get(item_id, {})
	var name := str(item.get("name", item_id))
	if slot == "main" and is_instance_valid(actor) and is_instance_valid(actor.rig) \
			and hand_error(item_id, "off", actor.rig.held_main_id).is_empty():
		return "G - %s (main hand) · Shift+G - Off hand · %s" % [name, plan.message]
	return "G - %s · %s" % [name, plan.message]

## A guest chooses a hand, never the actor, price or entitlement.
static func remote_check(town, actor, item_id: String, peer_id: int, slot: String) -> Dictionary:
	if not _remote_peer(town, peer_id):
		return _no("No guest at this stand.")
	return _quote(town, actor, item_id, peer_id, slot)

static func use_remote(town, actor, item_id: String, peer_id: int, slot: String) -> Dictionary:
	if not _remote_peer(town, peer_id):
		return _no("No guest at this stand.")
	return _transact(town, actor, item_id, peer_id, slot)

static func _remote_peer(town, peer_id: int) -> bool:
	return peer_id > 1 and town != null and town.host != null and town.host.controller != null \
		and not town.host.warband.lent and peer_id != int(town.host.controller.local_peer_id)

static func _no(line: String) -> Dictionary:
	return {"ok": false, "message": line}

static func hand_error(id: String, slot: String, main_id: String) -> String:
	if not Weapons.armory_fits_slot(id, slot):
		return "That piece cannot be issued to that hand."
	if slot == "off" and not Gear.off_allowed(State.ITEMS.get(main_id, {}), State.ITEMS[id]):
		return "Select a one-handed main weapon first." if Weapons.has(id) else "Your weapon needs both hands. Put it down or select a one-hander first."
	return ""

static func _quote(town, actor, id: String, peer: int, slot: String) -> Dictionary:
	if not is_instance_valid(town) or town.controller == null or not is_instance_valid(actor):
		return _no("Only the living player at the stand can choose.")
	var owner: int = peer if peer > 0 else town.controller.local_peer_id
	if town.controller.body_for_peer(owner) != actor or not actor.alive or actor.downed:
		return _no("Only the living player at the stand can choose.")
	var band = town.warband
	var player_id: int = town.controller.player_for_peer(owner)
	if band == null or not band.roster.has(player_id):
		return _no("No active player.")
	var gear: Dictionary = band.roster.find(player_id).equipped
	var error := hand_error(id, slot, gear.main)
	if not error.is_empty(): return _no(error)
	var director = town.host.roguelite if town.host != null else null
	if director != null and director.is_running():
		return _no("The Armory is only available in town.")
	if town.armory == null or not town.armory.can_use(actor, "armory_item:" + id):
		return _no("Approach this stand.")
	var plan := {"ok": true, "player_id": player_id, "slot": slot, "keys": 0,
		"message": "Selected for practice" if gear[slot] == id else "Select for practice"}
	if peer == 0:
		var ledger = town.get_node("/root/Roguelite")
		if not ledger.is_unlocked(id):
			plan.keys = ledger.unlock_cost_of(id)
			plan.message = "Unlock and select · %d keys" % plan.keys
			if int(ledger.keys) < int(plan.keys):
				return _no("Need %d keys · you have %d" % [plan.keys, ledger.keys])
	return plan

static func _transact(town, actor, id: String, peer: int, slot: String) -> Dictionary:
	var plan := _quote(town, actor, id, peer, slot)
	if not plan.ok:
		return plan
	var band = town.warband
	if band.lent or not actor.authoritative:
		return _no("This choice needs confirmation from the host.")
	var ledger = town.get_node("/root/Roguelite") if peer == 0 else null
	if int(plan.keys) > 0:
		var unlocked: Dictionary = ledger.unlock_weapon(id)
		if not unlocked.ok:
			return unlocked
	var result: Dictionary = band.fit_armory(plan.player_id, plan.slot, id, true)
	if not result.ok:
		if int(plan.keys) > 0:
			ledger.refund_armory_unlock(id)
		return result
	result.message = "%s selected for practice (%s)." % [State.ITEMS[id].name, Gear.slot_label(slot)]
	result["keys"] = plan.keys
	return result
