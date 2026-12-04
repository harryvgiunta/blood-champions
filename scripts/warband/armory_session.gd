extends RefCounted
## A stand press has two authorities: the host owns the actual body and kit;
## the visiting player's machine owns its sealed, permanent key ledger. Neither
## lends its ledger. Only a single use is outstanding per soul. Reliable RPC
## sender attribution, not fields in the request, chooses the host-side seat.

const Weapons = preload("res://scripts/roguelite/weapon_registry.gd")
const Save = preload("res://scripts/save_file.gd")
const QM = preload("res://scripts/warband/armory_quartermaster.gd")
const ITEM := "armory_item:"
const FIELD := "field_armory_item:"
const MOVED := "Stand beside the exhibit in your living body."

var sequence := 0
var world_tag := 0 # delivered by the host after field_ready on this world
var pending := {} # guest: its own deliberate G, never a command to buy from the host
var visits := {} # host: peer -> one unspent, unpredictable stand challenge
var seen := {} # high-water mark, not an ever-growing receipt book
var cut := {} # merc -> host tick; a delayed pre-door snapshot cannot undo a door
var room_ready := false

func _gallery(s):
	var town = s.world.get("town") if is_instance_valid(s.world) else null
	return town.get("armory") if is_instance_valid(town) else null

func _item(service: String) -> String:
	if service.begins_with(ITEM): return service.substr(ITEM.length())
	if service.begins_with(FIELD): return service.substr(FIELD.length())
	return ""

func _present(s, peer: int, actor, service: String) -> bool:
	if not is_instance_valid(actor) or not is_instance_valid(s.controller) \
			or actor != s.controller.body_for_peer(peer) or actor.peer_id != peer \
			or not actor.alive or actor.downed or actor.health <= 0:
		return false
	var gallery = _gallery(s)
	if gallery == null: return false
	var d = s.world.roguelite
	if service.begins_with(FIELD):
		return Weapons.has(_item(service)) and d != null and d.run_active and d.at_field_armorer(actor)
	return not service.is_empty() and (d == null or not d.run_active) \
		and gallery.can_use(actor, service)

func _field(s) -> Vector2i:
	var d = s.world.roguelite
	return Vector2i(d.run_seed, d._floor_serial) if d != null and d.run_active else Vector2i(-1, -1)

func _notice(s, message: String) -> void:
	if is_instance_valid(s.world) and is_instance_valid(s.world.get("hud")):
		s.world.hud.set_status(message, 3.2)

func _connected(s) -> bool:
	return s._has_peers() and s.multiplayer.get_peers().has(1) and s._peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED

func use(s, actor, service: String) -> bool:
	if not is_instance_valid(s.controller): return false
	var peer: int = s.controller.local_peer_id
	if not _present(s, peer, actor, service): return false
	if s.role() == "client":
		if world_tag == 0 or not _connected(s):
			_notice(s, "The host is not reachable.")
			return true
		if not pending.is_empty(): return true
		sequence += 1
		pending = {"n": sequence, "service": service, "merc": s.controller.merc_of(actor), "field": _field(s)}
		s.send_roguelite_request({"t": "armory_use", "world": world_tag, "n": sequence, "service": service,
			"merc": pending.merc, "field": pending.field})
	elif s.role() == "host":
		_perform(s, peer, actor, service, 0)
	else:
		return false
	return true

func _reply(s, peer: int, n: int, ok: bool, message: String) -> void:
	if peer == 1:
		_notice(s, message)
	else:
		s.send_roguelite_to(peer, {"t": "armory_result", "world": s.world.get_instance_id(), "n": n, "ok": ok, "message": message})

func _perform(s, peer: int, actor, service: String, n: int) -> void:
	var gallery = _gallery(s)
	var town = s.world.town
	var result: Dictionary
	match service:
		"armory_enter", "armory_exit":
			if not gallery.travel(actor, service):
				_reply(s, peer, n, false, MOVED)
				return
			s.send_roguelite_event(_arrival(s, actor))
			_reply(s, peer, n, true, "Entered the Armory." if service == "armory_enter" else "Left the Armory.")
		"armory_book":
			if peer == 1: town._open_forge("abilities")
			_reply(s, peer, n, true, "The Ability Book.")
		_:
			var item := _item(service)
			if item.is_empty():
				_reply(s, peer, n, false, MOVED)
				return
			if peer == 1:
				result = QM.use(town, actor, item)
			else:
				result = QM.use_remote(town, actor, item, peer)
			if result.get("ok", false) and s.shared_warband and s._has_peers():
				# Gear precedes a subsequent reliable floor-one event even when the
				# ordinary campaign mirror would coalesce these two physics ticks.
				s._push_warband()
			_reply(s, peer, n, result.get("ok", false), str(result.get("message", "")))

## The host derives the candidate item from the real stand. A matching string
## is a stale-input guard, never a licence for the guest to name its own loot.
func request(s, peer: int, packet: Dictionary) -> void:
	if s.role() != "host" or not s._fielded.has(peer) or not is_instance_valid(s.controller): return
	if not packet.get("world") is int or packet.world != s.world.get_instance_id(): return
	var n: int = packet.n if packet.get("n") is int else -1
	if n <= 0: return
	var actor = s.controller.body_for_peer(peer)
	if packet.t == "armory_use":
		if n <= int(seen.get(peer, 0)): return
		seen[peer] = n
		visits.erase(peer)
		var service: String = packet.service if packet.get("service") is String else ""
		if service.length() > 96 or not packet.get("field") is Vector2i or packet.field != _field(s) \
				or not packet.get("merc") is int or not _present(s, peer, actor, service) \
				or not actor.authoritative or packet.merc != s.controller.merc_of(actor):
			_reply(s, peer, n, false, MOVED)
			return
		var item := _item(service)
		if not Weapons.has(item) or Weapons.is_default(item):
			_perform(s, peer, actor, service, n)
			return
		# The stand, living possession, affordability of shared kit etc. are
		# checked before the guest is ever invited to touch its keys.
		var allowed: Dictionary = QM.remote_check(s.world.town, actor, item, peer)
		if not allowed.get("ok", false):
			_reply(s, peer, n, false, str(allowed.get("message", MOVED)))
			return
		var ticket := {"n": n, "peer": peer, "merc": s.controller.merc_of(actor), "service": service,
			"world": s.world.get_instance_id(), "field": _field(s), "salt": Crypto.new().generate_random_bytes(20)}
		visits[peer] = ticket
		s.send_roguelite_to(peer, {"t": "armory_offer", "ticket": ticket})
	elif packet.t == "armory_receipt":
		var ticket: Dictionary = visits.get(peer, {})
		if ticket.is_empty() or ticket.n != n: return
		visits.erase(peer) # consume before any callbacks, even on refusal
		if ticket.field != _field(s) or not _present(s, peer, actor, ticket.service) \
				or not actor.authoritative or s.controller.merc_of(actor) != ticket.merc \
				or not packet.get("proof") is PackedByteArray or packet.proof.size() != Save.TAG_BYTES \
				or packet.proof != _seal(ticket):
			_reply(s, peer, n, false, MOVED)
			return
		_perform(s, peer, actor, ticket.service, n)

## Scoped proof of an existing durable unlock, not a client-supplied item,
## balance or grant. Same integrity boundary as SaveFile (a peer-hosted game,
## not anti-cheat against reverse engineering the distributed executable).
func _seal(ticket: Dictionary) -> PackedByteArray:
	var facts := ["BC/armory/owned/1", ticket.world, ticket.peer, ticket.n, ticket.merc, ticket.service, ticket.field, ticket.salt]
	return Crypto.new().hmac_digest(HashingContext.HASH_SHA256, Save.MAC_KEY_HEX.hex_decode(), var_to_bytes(facts))

func _offer(s, ticket: Dictionary) -> void:
	if ticket.get("world") != world_tag or pending.is_empty() or pending.has("offered") or not is_instance_valid(s.controller): return
	if not _connected(s): return
	var peer: int = s.controller.local_peer_id
	if ticket.get("peer") != peer or ticket.get("n") != pending.n or ticket.get("service") != pending.service \
			or ticket.get("field") != pending.field or ticket.get("merc") != pending.merc: return
	pending.offered = true
	var actor = s.controller.body_for_peer(peer)
	var item := _item(pending.service)
	var proof := PackedByteArray()
	var meta = s.get_node("/root/Roguelite")
	if _field(s) == pending.field and _present(s, peer, actor, pending.service) and s.controller.merc_of(actor) == pending.merc:
		if not meta.is_unlocked(item):
			var opened: Dictionary = meta.unlock_weapon(item)
			if opened.get("ok", false): pending.bought = item
			else: pending.reason = opened.get("message", "The ledger refused the purchase.")
		# Verify the sealed disk ledger, not a flag from an incoming message.
		var ledger := Save.inspect(meta.save_path)
		if ledger.ok and ledger.format == Save.PLAIN and meta.is_unlocked(item) and item in ledger.data.get("unlocked", []):
			# Legacy personal saves migrate locally. The host sees neither
			# the sealed file nor keys or any unrelated unlocks.
			if meta.save_meta(): ledger = Save.inspect(meta.save_path)
		if ledger.ok and ledger.format == Save.SEALED and item in ledger.data.get("unlocked", []) and meta.is_unlocked(item):
			proof = _seal(ticket)
	if not _connected(s):
		if pending.has("bought"): meta.refund_armory_unlock(item)
		pending = {}
		return
	# After submission, a lost link cannot distinguish a lost answer from
	# a completed fit. The paid unlock is already durable and costs nothing
	# on its next use, even in a different host's world. Only a correlated
	# explicit refusal can roll back this purchase, never an older unlock.
	s.send_roguelite_request({"t": "armory_receipt", "world": world_tag, "n": pending.n, "proof": proof})

func event(s, packet: Dictionary) -> void:
	if s.role() != "client": return
	match packet.t:
		"armory_field":
			world_tag = packet.world
		"armory_offer":
			_offer(s, packet.ticket)
		"armory_result":
			if packet.get("world") != world_tag or pending.is_empty() or pending.n != packet.get("n"): return
			var order := pending
			pending = {}
			if not packet.ok and order.has("bought"):
				s.get_node("/root/Roguelite").refund_armory_unlock(order.bought)
			if packet.ok and order.service == "armory_book" and s.controller != null \
					and _present(s, s.controller.local_peer_id, s.controller.active_body(), order.service):
				s.world.town._open_forge("abilities")
			_notice(s, str(order.get("reason", packet.message)))
		"armory_arrival":
			var gallery = _gallery(s)
			if packet.get("world") != world_tag or gallery == null or s.controller == null or s.world.roguelite.run_active: return
			if gallery.contains(packet.at):
				gallery.prepare_room()
				room_ready = true
			var actor = s.controller.body_of(int(packet.merc))
			if actor != null:
				cut[packet.merc] = packet.tick
				gallery.sync_arrival(actor, packet.at, packet.yaw)
		"armory_dummy":
			var gallery = _gallery(s)
			if sees_room(s, s.controller.local_peer_id) and packet.get("dummy") in ["PracticeHide", "PracticeStraw"]:
				var dummy = gallery.get_node_or_null(str(packet.dummy))
				if dummy != null: dummy.show_practice_hit(packet.direction, packet.strength)

func _arrival(s, actor) -> Dictionary:
	return {"t": "armory_arrival", "world": s.world.get_instance_id(), "merc": s.controller.merc_of(actor),
		"at": actor.global_position, "yaw": actor.rig.global_rotation.y, "tick": Engine.get_physics_frames()}

func sees_room(s, peer: int) -> bool:
	if s.controller == null: return false
	var actor = s.controller.body_for_peer(peer)
	var gallery = _gallery(s)
	return is_instance_valid(actor) and gallery != null and gallery.contains(actor.global_position)

func field_ready(s, peer: int) -> void:
	var gallery = _gallery(s)
	if gallery == null: return
	s.send_roguelite_to(peer, {"t": "armory_field", "world": s.world.get_instance_id()})
	for actor in s.controller.bodies():
		if is_instance_valid(actor) and gallery.contains(actor.global_position):
			s.send_roguelite_to(peer, _arrival(s, actor))

## Field-ready and travel RPCs are reliable; snapshots are not ordered with
## them. Even the *first* interior pose of a late join has physical ground.
func accept_pose(s, merc: int, tick: int, point: Vector3) -> bool:
	if tick <= int(cut.get(merc, -1)): return false
	if not room_ready:
		var gallery = _gallery(s)
		if gallery != null and gallery.contains(point):
			gallery.prepare_room()
			room_ready = true
	return true
