extends RefCounted
## A stand press has two authorities: the host owns the actual body and kit;
## the visiting player's machine owns its sealed, permanent key ledger. Neither
## lends its ledger. Only a single use is outstanding per soul. Reliable RPC
## sender attribution, not fields in the request, chooses the host-side seat.

const Weapons = preload("res://scripts/roguelite/weapon_registry.gd")
const Save = preload("res://scripts/save_file.gd")
const QM = preload("res://scripts/warband/armory_quartermaster.gd")
const PRACTICE_TARGETS := ["PracticeHide", "PracticeStraw"]
const ITEM := "armory_item:"
const STARTER := "armory_starter:"
const SKILL := "armory_skill:"
const MOVED := "Stand beside the exhibit in your living body."

var sequence := 0
var world_tag := 0 # delivered by the host after field_ready on this world
var pending := {} # guest: its own deliberate R, never a command to buy from the host
var offers := {} # host: peer -> one unspent, unpredictable stand challenge
var seen := {} # high-water mark, not an ever-growing receipt book

func _gallery(s):
	var town = s.world.get("town") if is_instance_valid(s.world) else null
	return town.get("armory") if is_instance_valid(town) else null

func _market_dummy(s):
	var director = s.world.get("roguelite") if is_instance_valid(s.world) else null
	return director.market_dummy if is_instance_valid(director) else null

## Only authored targets may receive a meter or a resting projectile. The
## market name includes its floor serial so late hits cannot move a new target.
func practice_target(s, fixture: String):
	if fixture in PRACTICE_TARGETS:
		var gallery = _gallery(s)
		return gallery.get_node_or_null(fixture) if gallery != null else null
	var dummy = _market_dummy(s)
	return dummy if is_instance_valid(dummy) and dummy.name == fixture else null

func _item(service: String) -> String:
	if service.begins_with(ITEM): return service.substr(ITEM.length())
	if service.begins_with(STARTER): return service.get_slice(":", 1)
	return ""

func _present(s, peer: int, actor, service: String) -> bool:
	if not is_instance_valid(actor) or not is_instance_valid(s.controller) \
			or actor != s.controller.body_for_peer(peer) or actor.peer_id != peer \
			or not actor.alive or actor.downed or actor.health <= 0:
		return false
	var gallery = _gallery(s)
	if gallery == null: return false
	var d = s.world.roguelite
	return (service.begins_with(ITEM) or service.begins_with(STARTER) or service.begins_with(SKILL)) \
		and (d == null or not d.run_active) and gallery.can_use(actor, service)

## A pose snapshot can arrive after a newer gear receipt. Purchases describe
## the fitted item copies, not the hands the renderer happened to draw last.
func _same_hands(s, order: Dictionary) -> bool:
	var player: Dictionary = s.world.warband.roster.find(order.player_id)
	return not player.is_empty() and player.equipped.main == order.main and player.equipped.off == order.off

func _field(s) -> Vector2i:
	var d = s.world.roguelite
	return Vector2i(d.run_seed, d._floor_serial) if d != null and d.run_active else Vector2i(-1, -1)

func _notice(s, message: String) -> void:
	if is_instance_valid(s.world) and is_instance_valid(s.world.get("hud")):
		s.world.hud.set_status(message, 3.2)

func _connected(s) -> bool:
	return s._has_peers() and s.multiplayer.get_peers().has(1) and s._peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED

func use(s, actor, service: String, slot: String) -> bool:
	if not is_instance_valid(s.controller): return false
	var peer: int = s.controller.local_peer_id
	if not _present(s, peer, actor, service): return false
	var player_id: int = s.controller.player_of(actor)
	var gear: Dictionary = s.world.warband.roster.find(player_id).equipped
	if service.begins_with(ITEM):
		var error := QM.hand_error(_item(service), slot, gear.main)
		if not error.is_empty():
			_notice(s, error)
			return false
	elif slot != "main":
		return false
	if s.role() == "client":
		if world_tag == 0 or not _connected(s):
			_notice(s, "The host is not reachable.")
			return true
		if not pending.is_empty():
			_notice(s, "Wait for the previous Armory request to settle.")
			return true
		sequence += 1
		pending = {"n": sequence, "service": service, "slot": slot, "player_id": player_id, "field": _field(s),
			"main": gear.main, "off": gear.off}
		s.send_roguelite_request({"t": "armory_use", "world": world_tag, "n": sequence, "service": service, "slot": slot,
			"player_id": pending.player_id, "field": pending.field, "main": pending.main, "off": pending.off})
	elif s.role() == "host":
		_perform(s, peer, actor, service, slot, 0)
	else:
		return false
	return true

func _reply(s, peer: int, n: int, ok: bool, message: String) -> void:
	if peer == 1:
		_notice(s, message)
	else:
		s.send_roguelite_to(peer, {"t": "armory_result", "world": s.world.get_instance_id(), "n": n, "ok": ok, "message": message})

func _perform(s, peer: int, actor, service: String, slot: String, n: int) -> void:
	var town = s.world.town
	var result: Dictionary
	if service.begins_with(SKILL):
		result = town.armory.choose_skill(actor, service)
	elif service.begins_with(STARTER):
		result = town.armory.choose_starter(actor, service)
	elif peer == 1:
		result = QM.use(town, actor, _item(service), slot)
	else:
		result = QM.use_remote(town, actor, _item(service), peer, slot)
	if result.get("ok", false) and s.shared_warband and s._has_peers():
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
		offers.erase(peer)
		var service: String = packet.service if packet.get("service") is String else ""
		if service.length() > 96 or not packet.get("field") is Vector2i or packet.field != _field(s) \
				or packet.size() != 9 or packet.get("slot") not in ["main", "off"] or not packet.get("player_id") is int \
				or not _present(s, peer, actor, service) or not actor.authoritative or packet.player_id != s.controller.player_of(actor) \
				or not packet.get("main") is String or not packet.get("off") is String \
				or not _same_hands(s, packet):
			_reply(s, peer, n, false, MOVED)
			return
		var slot: String = packet.slot
		# Free bindings are never item offers. The gallery validated both the
		# exact catalog ID and the sender's real reach at the lectern above.
		if service.begins_with(SKILL):
			if slot != "main":
				_reply(s, peer, n, false, MOVED)
				return
			_perform(s, peer, actor, service, slot, n)
			return
		var item := _item(service)
		if service.begins_with(STARTER):
			if slot != "main":
				_reply(s, peer, n, false, MOVED)
				return
		elif not QM.remote_check(s.world.town, actor, item, peer, slot).ok:
			_reply(s, peer, n, false, MOVED)
			return
		if Weapons.is_default(item):
			_perform(s, peer, actor, service, slot, n)
			return
		var ticket := {"n": n, "peer": peer, "player_id": packet.player_id, "service": service,
			"world": s.world.get_instance_id(), "field": _field(s), "slot": slot, "main": packet.main, "off": packet.off,
			"salt": Crypto.new().generate_random_bytes(20)}
		offers[peer] = ticket
		s.send_roguelite_to(peer, {"t": "armory_offer", "ticket": ticket})
	elif packet.t == "armory_receipt":
		var ticket: Dictionary = offers.get(peer, {})
		if ticket.is_empty() or ticket.n != n: return
		offers.erase(peer) # consume before any callbacks, even on refusal
		if ticket.field != _field(s) or not _present(s, peer, actor, ticket.service) \
				or not actor.authoritative or s.controller.player_of(actor) != ticket.player_id \
				or not _same_hands(s, ticket) \
				or not packet.get("proof") is PackedByteArray or packet.proof.size() != Save.TAG_BYTES \
				or packet.proof != _seal(ticket):
			_reply(s, peer, n, false, MOVED)
			return
		_perform(s, peer, actor, ticket.service, ticket.slot, n)

## Scoped proof of an existing durable unlock, not a client-supplied item,
## balance or grant. Same integrity boundary as SaveFile (a peer-hosted game,
## not anti-cheat against reverse engineering the distributed executable).
func _seal(ticket: Dictionary) -> PackedByteArray:
	var facts := ["BC/armory/owned/5", ticket.world, ticket.peer, ticket.n, ticket.player_id, ticket.service, ticket.slot,
		ticket.main, ticket.off, ticket.field, ticket.salt]
	return Crypto.new().hmac_digest(HashingContext.HASH_SHA256, Save.MAC_KEY_HEX.hex_decode(), var_to_bytes(facts))

func _offer(s, ticket: Dictionary) -> void:
	if ticket.get("world") != world_tag or pending.is_empty() or pending.has("offered") or not is_instance_valid(s.controller): return
	if not _connected(s) or pending.service.begins_with(SKILL): return
	var peer: int = s.controller.local_peer_id
	if ticket.get("peer") != peer or ticket.get("n") != pending.n or ticket.get("service") != pending.service \
			or ticket.get("field") != pending.field or ticket.get("player_id") != pending.player_id or ticket.get("slot") != pending.slot \
			or ticket.get("main") != pending.main or ticket.get("off") != pending.off: return
	pending.offered = true
	var actor = s.controller.body_for_peer(peer)
	var item := _item(pending.service)
	var proof := PackedByteArray()
	var meta = s.get_node("/root/Roguelite")
	if _field(s) == pending.field and _present(s, peer, actor, pending.service) and s.controller.player_of(actor) == pending.player_id \
			and _same_hands(s, pending):
		# A starter offer can attest to an existing right, never purchase one.
		if not pending.service.begins_with(STARTER) and not meta.is_unlocked(item):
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
			_notice(s, str(order.get("reason", packet.message)))
		"armory_dummy":
			if packet.get("world") == world_tag:
				var dummy = practice_target(s, str(packet.get("dummy", "")))
				if dummy != null: dummy.apply_practice_receipt(packet)

## A field-ready guest sees the current meters without a fake impact. Normal
## reliable hit/expiry receipts carry the same revision and absolute value.
func send_dummy_meters(s, peer: int) -> void:
	var gallery = _gallery(s)
	if gallery == null: return
	for fixture: String in PRACTICE_TARGETS:
		var dummy = gallery.get_node_or_null(fixture)
		if dummy != null:
			s.send_roguelite_to(peer, dummy.practice_meter_packet(s.world.get_instance_id()))
	var market = _market_dummy(s)
	if is_instance_valid(market):
		s.send_roguelite_to(peer, market.practice_meter_packet(s.world.get_instance_id()))

func field_ready(s, peer: int) -> void:
	var gallery = _gallery(s)
	if gallery == null: return
	s.send_roguelite_to(peer, {"t": "armory_field", "world": s.world.get_instance_id()})
	send_dummy_meters(s, peer)
