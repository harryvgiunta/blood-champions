extends RefCounted
## Host-authoritative Starter Armory sync in co-op. Every starter kit is free;
## guests request a stand press and the host validates reach and equips both the
## starter weapon and its zero-bonus class garb.

const StarterKits = preload("res://scripts/roguelite/starter_kits.gd")
const QM = preload("res://scripts/warband/armory_quartermaster.gd")
const PRACTICE_TARGETS := ["PracticeHide", "PracticeStraw"]
const ITEM := "armory_item:"
const MOVED := "Stand beside the starter pedestal in your living body."

var sequence := 0
var world_tag := 0
var pending := {}
var seen := {}

func _gallery(s):
	var town = s.world.get("town") if is_instance_valid(s.world) else null
	return town.get("armory") if is_instance_valid(town) else null

func practice_target(s, fixture: String):
	if fixture in PRACTICE_TARGETS:
		var gallery = _gallery(s)
		return gallery.get_node_or_null(fixture) if gallery != null else null
	return null

func _item(service: String) -> String:
	return service.substr(ITEM.length()) if service.begins_with(ITEM) else ""

func _present(s, peer: int, actor, service: String) -> bool:
	if not is_instance_valid(actor) or not is_instance_valid(s.controller) \
			or actor != s.controller.body_for_peer(peer) or actor.peer_id != peer \
			or not actor.alive or actor.downed or actor.health <= 0:
		return false
	var gallery = _gallery(s)
	if gallery == null: return false
	var d = s.world.roguelite
	return service.begins_with(ITEM) and StarterKits.is_starter_weapon(_item(service)) \
		and (d == null or not d.run_active) and gallery.can_use(actor, service)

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

func use(s, actor, service: String, slot: String = "main") -> bool:
	if not is_instance_valid(s.controller): return false
	var peer: int = s.controller.local_peer_id
	if not _present(s, peer, actor, service): return false
	var player_id: int = s.controller.player_of(actor)
	var gear: Dictionary = s.world.warband.roster.find(player_id).equipped
	var error := QM.hand_error(_item(service), slot, gear.main)
	if not error.is_empty():
		_notice(s, error)
		return false
	if s.role() == "client":
		if world_tag == 0 or not _connected(s):
			_notice(s, "The host is not reachable.")
			return true
		if not pending.is_empty():
			_notice(s, "Wait for the previous Armory request to settle.")
			return true
		sequence += 1
		pending = {"n": sequence, "service": service, "slot": "main", "player_id": player_id, "field": _field(s),
			"main": gear.main, "off": gear.off}
		s.send_roguelite_request({"t": "armory_use", "world": world_tag, "n": sequence, "service": service, "slot": "main",
			"player_id": pending.player_id, "field": pending.field, "main": pending.main, "off": pending.off})
	elif s.role() == "host":
		_perform(s, peer, actor, service, "main", 0)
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
	var result: Dictionary = QM.use(town, actor, _item(service), slot) if peer == 1 \
		else QM.use_remote(town, actor, _item(service), peer, slot)
	if result.get("ok", false) and s.shared_warband and s._has_peers():
		s._push_warband()
	_reply(s, peer, n, result.get("ok", false), str(result.get("message", "")))

func request(s, peer: int, packet: Dictionary) -> void:
	if s.role() != "host" or not s._fielded.has(peer) or not is_instance_valid(s.controller): return
	if not packet.get("world") is int or packet.world != s.world.get_instance_id(): return
	var n: int = packet.n if packet.get("n") is int else -1
	if n <= 0: return
	var actor = s.controller.body_for_peer(peer)
	if packet.t == "armory_use":
		if n <= int(seen.get(peer, 0)): return
		seen[peer] = n
		var service: String = packet.service if packet.get("service") is String else ""
		if service.length() > 96 or not packet.get("field") is Vector2i or packet.field != _field(s) \
				or packet.size() != 9 or packet.get("slot") != "main" or not packet.get("player_id") is int \
				or not _present(s, peer, actor, service) or not actor.authoritative or packet.player_id != s.controller.player_of(actor) \
				or not packet.get("main") is String or not packet.get("off") is String \
				or not _same_hands(s, packet):
			_reply(s, peer, n, false, MOVED)
			return
		var item := _item(service)
		if not QM.remote_check(s.world.town, actor, item, peer, "main").ok:
			_reply(s, peer, n, false, MOVED)
			return
		_perform(s, peer, actor, service, "main", n)

func event(s, packet: Dictionary) -> void:
	if s.role() != "client": return
	match packet.t:
		"armory_field":
			world_tag = packet.world
		"armory_result":
			if packet.get("world") != world_tag or pending.is_empty() or pending.n != packet.get("n"): return
			pending = {}
			_notice(s, str(packet.get("message", "")))
		"armory_dummy":
			if packet.get("world") == world_tag:
				var dummy = practice_target(s, str(packet.get("dummy", "")))
				if dummy != null: dummy.apply_practice_receipt(packet)

func send_dummy_meters(s, peer: int) -> void:
	var gallery = _gallery(s)
	if gallery == null: return
	for fixture: String in PRACTICE_TARGETS:
		var dummy = gallery.get_node_or_null(fixture)
		if dummy != null:
			s.send_roguelite_to(peer, dummy.practice_meter_packet(s.world.get_instance_id()))

func field_ready(s, peer: int) -> void:
	var gallery = _gallery(s)
	if gallery == null: return
	s.send_roguelite_to(peer, {"t": "armory_field", "world": s.world.get_instance_id()})
	send_dummy_meters(s, peer)
