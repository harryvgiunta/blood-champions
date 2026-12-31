extends RefCounted
## Starter Armory issuer: equips one of the three free starter kits (Gnarled
## Staff, Makeshift Sword, or Twig Bow plus zero-bonus starter garb). Only the host fits gear to a body.

const State = preload("res://scripts/player_state.gd")
const Weapons = preload("res://scripts/roguelite/weapon_registry.gd")
const StarterKits = preload("res://scripts/roguelite/starter_kits.gd")

static func use(town, actor, item_id: String, slot: String = "main") -> Dictionary:
	return _transact(town, actor, item_id, 0, slot)

static func caption(town, actor, item_id: String) -> String:
	var plan := _quote(town, actor, item_id, 0, "main")
	var item: Dictionary = State.ITEMS.get(item_id, {})
	var kit := StarterKits.kit_for(item_id)
	var name := str(item.get("name", item_id))
	return "R - %s (%s · %s) · %s" % [name, str(kit.class_name), str(kit.outfit_name), plan.message]

static func remote_check(town, actor, item_id: String, peer_id: int, slot: String = "main") -> Dictionary:
	if not _remote_peer(town, peer_id):
		return _no("No guest at this stand.")
	return _quote(town, actor, item_id, peer_id, slot)

static func use_remote(town, actor, item_id: String, peer_id: int, slot: String = "main") -> Dictionary:
	if not _remote_peer(town, peer_id):
		return _no("No guest at this stand.")
	return _transact(town, actor, item_id, peer_id, slot)

static func _remote_peer(town, peer_id: int) -> bool:
	return peer_id > 1 and town != null and town.host != null and town.host.controller != null \
		and not town.host.warband.lent and peer_id != int(town.host.controller.local_peer_id)

static func _no(line: String) -> Dictionary:
	return {"ok": false, "message": line}

static func hand_error(id: String, slot: String, _main_id: String = "") -> String:
	if slot != "main" or not StarterKits.is_starter_weapon(id):
		return "Only the three starter weapons can be chosen in the Armory."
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
	if not error.is_empty():
		return _no(error)
	var director = town.host.roguelite if town.host != null else null
	if director != null and director.is_running():
		return _no("The Starter Armory is only available in town.")
	if town.armory == null or not town.armory.can_use(actor, "armory_item:" + id):
		return _no("Approach this starter pedestal.")
	return {
		"ok": true, "player_id": player_id, "slot": "main", "keys": 0,
		"message": "Equipped starter kit" if gear.main == id else "Equip starter kit",
	}

static func _transact(town, actor, id: String, peer: int, slot: String) -> Dictionary:
	var plan := _quote(town, actor, id, peer, slot)
	if not plan.ok:
		return plan
	var band = town.warband
	if band.lent or not actor.authoritative:
		return _no("This choice needs confirmation from the host.")
	var result: Dictionary = band.fit_armory(plan.player_id, "main", id, true)
	if not result.ok:
		return result
	var kit := StarterKits.kit_for(id)
	result.message = "%s kit equipped  ·  %s + %s" % [str(kit.class_name), str(State.ITEMS[id].name), str(kit.outfit_name)]
	result["keys"] = 0
	return result
