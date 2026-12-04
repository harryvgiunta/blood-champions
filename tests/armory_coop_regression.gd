extends "res://tests/warband_coop_campaign_regression.gd"
## Two processes, two actual sealed ledgers, one lent band. Room entry and
## purchase go through the same world G handler a player uses. Only walking
## between aisles is shortened; the host chooses all fixture positions.

const KIT := "xbow_auto"
const OTHER := "xbow_heavy"
const STAND := "armory_item:" + KIT
const OTHER_STAND := "armory_item:" + OTHER

func _host_run() -> void:
	before_guest_join.connect(_open_before_join, CONNECT_ONE_SHOT)
	await super()

func _open_before_join() -> void:
	var meta = root.get_node("Roguelite")
	meta.reset()
	meta.grant_weapon(OTHER)
	var actor = world.controller.body_for_peer(1)
	actor.teleport_to(world.town.armory.service_point("armory_enter"), 0.0)
	world._try_interact()
	check(world.town.armory.contains(actor.global_position), "Host walked through its own door before a guest connected")

func _stage(actor, post: Vector3) -> void:
	# Advance the authoritative fixture and its replica to the same starting
	# mark, without confounding a door crossing with an old prediction frame.
	world.town.armory.sync_arrival(actor, post + Vector3.UP * 0.04, 0.0)
	flow.session.send_roguelite_event(flow.session.armory_wire._arrival(flow.session, actor))

func _probe_guest(peer: int, tag: String) -> bool:
	report.probe.rpc_id(peer, tag)
	var got := await _wait_until(func(): return reports.has(tag), 7.0)
	check(got, "Guest answered " + tag)
	if not got: return false
	var answer: Dictionary = reports[tag]
	check(bool(answer.get("ok", false)) and int(answer.get("failures", -1)) == 0, "%s: %s" % [tag, answer])
	return bool(answer.get("ok", false))

func _play_with_guest(peer: int, _roster: Array[int]) -> void:
	if not await _wait_until(func(): return reports.has("gear"), 16.0):
		check(false, "Late guest never seated in its own body")
		return
	var hall = world.town.armory
	var guest = world.controller.body_for_peer(peer)
	var merc: int = world.controller.merc_for_peer(peer)
	var host = world.controller.body_for_peer(1)
	var meta = root.get_node("Roguelite")
	if not await _probe_guest(peer, "armory_late"): return
	# Same XZ, wrong floor. Neither the alleged sender, position, paid flag nor
	# arbitrary item may make an authoritative request come from upstairs.
	var below: Vector3 = hall.service_point(STAND)
	_stage(guest, world._grounded_post(below))
	if not await _probe_guest(peer, "armory_floor"): return
	check(not flow.session.armory_wire.visits.has(peer) and warband.roster.weapon_set_pair(merc, 0).main != KIT,
		"An exterior body cannot obtain an interior offer even at the exact exhibit XZ")
	_stage(guest, hall.service_point("armory_enter"))
	if not await _probe_guest(peer, "armory_enter"): return
	check(hall.contains(guest.global_position) and hall.contains(host.global_position), "Both independent bodies now stand inside")
	_stage(guest, hall.service_point(OTHER_STAND))
	if not await _probe_guest(peer, "armory_refuse"): return
	check(warband.roster.weapon_set_pair(merc, 0).main != OTHER, "The host's own unlock did not travel to its guest")
	_stage(guest, hall.service_point(STAND))
	if not await _probe_guest(peer, "armory_unpaid"): return
	check(warband.roster.weapon_set_pair(merc, 0).main != KIT and not flow.session.armory_wire.visits.has(peer),
		"Correct stand, invented receipt: no equipment")
	if not await _probe_guest(peer, "armory_cancel"): return
	check(warband.roster.weapon_set_pair(merc, 0).main != KIT, "Leaving the stand between offer and settlement refused the fitting")
	_stage(guest, hall.service_point(STAND))
	if not await _probe_guest(peer, "armory_buy"): return
	check(warband.roster.weapon_set_pair(merc, 0).main == KIT and not meta.is_unlocked(KIT) and meta.keys == 0,
		"Only the guest's ledger paid for the armory weapon in the authoritative shared kit")
	var pooled: int = warband.stash.pooled_count(KIT)
	if not await _probe_guest(peer, "armory_repeat"): return
	check(warband.stash.pooled_count(KIT) == pooled, "A repeated press minted no spare copy")
	_stage(guest, hall.service_point("armory_exit"))
	if not await _probe_guest(peer, "armory_exit"): return
	check(not hall.contains(guest.global_position) and hall.contains(host.global_position), "Guest can leave without taking the host")
	check(world.roguelite.start_run().ok and world.roguelite.players[peer].ranged_id == KIT,
		"The authoritative floor-one runner carries the visiting player's selection")
	if not await _probe_guest(peer, "armory_run"): return
	required_peer = 0
	report.finish.rpc_id(peer)
	check(await _wait_until(func(): return flow.session.peer_count() == 1, 5.0), "Guest closes its real ENet connection")

func _store_report(payload: Dictionary) -> void:
	super(payload)
	if payload.get("tag") == "move_before_receipt":
		_stage(world.controller.body_for_peer(required_peer), world.town.armory.service_point("armory_exit"))

func _on_probe(tag: String) -> void:
	if not tag.begins_with("armory_"):
		await super(tag)
		return
	var s = flow.session
	var wire = s.armory_wire
	var meta = root.get_node("Roguelite")
	var hall = world.town.armory
	var actor = world.controller.body_for_peer(_own_peer())
	var ok := true
	match tag:
		"armory_late":
			meta.reset()
			ok = await _wait_until(func(): return wire.world_tag != 0 and hall._built and hall.contains(world.controller.body_for_peer(1).global_position), 3.0)
			ok = ok and not hall.contains(actor.global_position) and not hall.visible and not meta.is_unlocked(OTHER)
		"armory_floor", "armory_unpaid":
			wire.sequence += 1
			s.send_roguelite_request({"t": "armory_use", "n": wire.sequence, "world": wire.world_tag, "service": STAND,
				"field": Vector2i(-1, -1), "merc": _own_merc(), "peer": 1, "at": hall.service_point(STAND), "unlocked": true})
			s.send_roguelite_request({"t": "armory_receipt", "n": wire.sequence, "world": wire.world_tag, "proof": PackedByteArray([1])})
			ok = not meta.is_unlocked(KIT) and meta.keys == 0
		"armory_run":
			ok = await _wait_until(func(): return world.roguelite.players.has(_own_peer()) and world.roguelite.players[_own_peer()].ranged_id == KIT, 3.0)
			ok = ok and world.roguelite.level == 1 and not hall.contains(actor.global_position)
		_:
			var service := STAND
			if tag in ["armory_enter", "armory_exit"]: service = tag
			if tag == "armory_refuse": service = OTHER_STAND
			if tag == "armory_cancel":
				meta.award_keys(meta.unlock_cost_of(KIT), "fixture")
				# Both requests ride ordered ENet. Move the real authoritative body
				# after the guest's debit but before its receipt reaches the host.
				meta.meta_changed.connect(func(): _submit({"tag": "move_before_receipt"}), CONNECT_ONE_SHOT)
			ok = await _wait_until(func(): return hall.can_use(actor, service), 2.0)
			var n: int = wire.sequence
			world._try_interact()
			ok = ok and wire.sequence == n + 1
			if ok: ok = await _wait_until(func(): return wire.pending.is_empty(), 3.0)
			if tag in ["armory_enter", "armory_exit"]:
				var inside := tag == "armory_enter"
				ok = ok and hall.contains(actor.global_position) == inside and hall.visible == inside \
					and absf(world.controller.camera_rig.camera.global_position.y - actor.global_position.y) < 20.0
			elif tag == "armory_refuse":
				ok = ok and not meta.is_unlocked(OTHER) and meta.keys == 0 and warband.roster.weapon_set_pair(_own_merc(), 0).main != OTHER
			elif tag == "armory_cancel":
				meta.load_meta()
				ok = ok and not meta.is_unlocked(KIT) and meta.keys == meta.unlock_cost_of(KIT)
			else:
				meta.load_meta() # persistence from the sealed personal file, not a lent unlock
				ok = ok and meta.keys == 0 and meta.is_unlocked(KIT) and warband.roster.weapon_set_pair(_own_merc(), 0).main == KIT
	_submit({"tag": tag, "ok": ok, "position": actor.global_position, "keys": meta.keys, "hud": world.hud.status_line()})
