extends "res://tests/warband_coop_campaign_regression.gd"
## Two ENet processes, two sealed ledgers, one lent band. Crossings use the
## guest's normal walking input. Only the setup marks between scenarios are
## shortened, on the authority; ordinary body snapshots carry those marks.

const KIT := "xbow_auto"
const OTHER := "xbow_heavy"
const STAND := "armory_item:" + KIT
const OTHER_STAND := "armory_item:" + OTHER
const PICK := "armory_starter:" + KIT + ":belfry_bolt"
const LOCKED_PICK := "armory_starter:" + OTHER + ":belfry_bolt"
const HOST_PICK := "armory_starter:dagger_ironwood:moth_stitch"
const FREE_PICK := "armory_starter:bow_long:heron_flight"
const STAFF_STAND := "armory_item:staff_fire"

func _host_run() -> void:
	before_guest_join.connect(_open_before_join, CONNECT_ONE_SHOT)
	await super()

func _open_before_join() -> void:
	var meta = root.get_node("Roguelite")
	meta.reset()
	meta.grant_weapon(OTHER)
	var actor = world.controller.body_for_peer(1)
	_stage(actor, world.town.armory.service_point(STAND))

func _stage(actor, post: Vector3) -> void:
	actor.teleport_to(post + Vector3.UP * 0.04, 0.0)

func _outside(hall) -> Vector3:
	return hall.threshold_point() + hall.global_basis.z * 2.5

func _forward(down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_W
	event.physical_keycode = KEY_W
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _walk_through(actor, hall, inward: bool) -> bool:
	var direction: Vector3 = -hall.global_basis.z if inward else hall.global_basis.z
	var threshold: Vector3 = hall.threshold_point()
	if direction.dot(actor.global_position - threshold) >= -1.0: return false
	world.controller.camera_rig.yaw = atan2(-direction.x, -direction.z)
	_forward(true)
	var crossed := await _wait_until(func(): return direction.dot(actor.global_position - threshold) > 2.0, 4.0)
	_forward(false)
	return crossed and hall.contains(actor.global_position) == inward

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
	_stage(guest, _outside(hall))
	if not await _probe_guest(peer, "armory_remote"): return
	check(not flow.session.armory_wire.offers.has(peer) and warband.roster.weapon_set_pair(merc, 0).main != KIT,
		"The host at the exhibit cannot lend its proximity to a guest on the street")
	if not await _probe_guest(peer, "armory_walk_in"): return
	check(await _wait_until(func(): return hall.contains(guest.global_position), 2.0) and hall.can_use(host, STAND),
		"The host sees the guest walk in without moving the first visitor")
	if not await _probe_guest(peer, "armory_walk_out"): return
	check(await _wait_until(func(): return not hall.contains(guest.global_position), 2.0) and hall.can_use(host, STAND),
		"The guest walks back to town while the host stays at its stand")
	_stage(host, world._grounded_post(TRAIL_POINT))
	if not await _probe_guest(peer, "armory_walk_alone"): return
	check(await _wait_until(func(): return hall.contains(guest.global_position), 2.0) and not hall.contains(host.global_position),
		"The host simulates a visitor even while its own eye is out on the trail")
	if not await _probe_guest(peer, "armory_pell"): return
	_stage(guest, hall.service_point("armory_book"))
	if not await _probe_guest(peer, "armory_read"): return
	check(not world.town.forge_panel.is_open(), "The visitor opens its own book, not the host's page")
	_stage(guest, hall.service_point(OTHER_STAND))
	if not await _probe_guest(peer, "armory_refuse"): return
	check(warband.roster.weapon_set_pair(merc, 0).main != OTHER, "The host's own unlock did not travel to its guest")
	_stage(guest, hall.service_point(STAND))
	if not await _probe_guest(peer, "armory_stale"): return
	if not await _probe_guest(peer, "armory_unpaid"): return
	check(warband.roster.weapon_set_pair(merc, 0).main != KIT and not flow.session.armory_wire.offers.has(peer),
		"Correct stand, invented receipt: no equipment")
	if not await _probe_guest(peer, "armory_cancel"): return
	check(warband.roster.weapon_set_pair(merc, 0).main != KIT, "Leaving the stand between offer and settlement refused the fitting")
	_stage(guest, hall.service_point(STAND))
	if not await _probe_guest(peer, "armory_changed_set"): return
	check(warband.roster.weapon_set_pair(merc, 0).main != KIT and warband.roster.weapon_set_pair(merc, 1).main != KIT,
		"switching sets during payment cannot replace the newly raised weapon")
	# Shared steel is not personal ownership. Give the visitor the host's
	# unlocked crossbow while its refunded keys could actually buy that right.
	check(warband.fit_armory(merc, 0, "main", OTHER, true).ok, "Guest holds the borrowed crossbow")
	_stage(guest, hall.service_point(LOCKED_PICK))
	if not await _probe_guest(peer, "armory_locked_pick"): return
	check(not warband.roster.starter_picks_of(merc).has(OTHER), "The host's ledger cannot authorize a guest's starter")
	_stage(guest, hall.service_point(STAND))
	if not await _probe_guest(peer, "armory_buy"): return
	check(warband.roster.weapon_set_pair(merc, 0).main == KIT and not meta.is_unlocked(KIT) and meta.keys == 0,
		"Only the guest's ledger paid for the armory weapon in the authoritative shared kit")
	var pooled: int = warband.stash.pooled_count(KIT)
	if not await _probe_guest(peer, "armory_repeat"): return
	check(warband.stash.pooled_count(KIT) == pooled, "A repeated press minted no spare copy")
	_stage(host, hall.service_point("armory_item:dagger_ironwood"))
	world._try_interact()
	_stage(host, hall.service_point(HOST_PICK))
	world._try_interact()
	check(_on_bar(host, "moth_stitch"), "Host chooses from its held dagger's row")
	_stage(host, hall.service_point("armory_item:dagger_ironwood"))
	if not await _probe_guest(peer, "armory_wrong_pick"): return
	_stage(guest, hall.service_point(PICK))
	if not await _probe_guest(peer, "armory_swap_pick"): return
	check(not warband.roster.starter_picks_of(merc).has(KIT), "Changing hands invalidated the outstanding starter offer")
	check(world._swap_set_on(guest), "Guest takes its crossbow back up")
	if not await _probe_guest(peer, "armory_choose_pick"): return
	check(_on_bar(guest, "belfry_bolt") and _on_bar(host, "moth_stitch") and not meta.is_unlocked(KIT),
		"Guest and host carry different live disciplines without sharing unlocks")
	_stage(guest, hall.service_point(STAFF_STAND))
	if not await _probe_guest(peer, "armory_second_set"): return
	check(warband.roster.weapon_set_pair(merc, 0).main == KIT and warband.roster.weapon_set_pair(merc, 1).main == "staff_fire",
		"the guest's staff is fitted beside its crossbow on the host")
	_stage(guest, hall.service_point(STAND))
	var before_run: Vector3 = guest.global_position
	check(world.roguelite.start_run().ok and world.roguelite.players[peer].active_weapon_id() == "staff_fire",
		"floor one starts on the visiting player's raised staff")
	if not await _probe_guest(peer, "armory_run"): return
	var carried: Array = world.roguelite.players[peer].weapon_ids.duplicate()
	check(world.roguelite.admin_goto_level(9).ok, "guest reaches the full shop")
	_stage(guest, world.roguelite.stage.reward_point(1, 4, 3.2))
	if not await _probe_guest(peer, "armory_no_field"): return
	check(world.roguelite.players[peer].weapon_ids == carried and not flow.session.armory_wire.offers.has(peer),
		"removed field purchase requests cannot replace either guest weapon")
	check(world.roguelite.admin_goto_town().ok and guest.global_position.is_equal_approx(before_run),
		"The visitor returns to its own exhibit, not a shared doorway")
	if not await _probe_guest(peer, "armory_return"): return
	check(warband.fit_armory(merc, 0, "main", "bow_long", true).ok, "Visitor takes the free longbow")
	_stage(guest, hall.service_point(FREE_PICK))
	if not await _probe_guest(peer, "armory_free_pick"): return
	_stage(guest, hall.service_point("armory_item:hatchet_makeshift"))
	if not await _probe_guest(peer, "armory_dual_main"): return
	_stage(guest, hall.service_point("armory_item:dagger_ironwood"))
	if not await _probe_guest(peer, "armory_dual_free"): return
	check(warband.roster.equipped_of(merc).main == "hatchet_makeshift" \
		and warband.roster.equipped_of(merc).off == "dagger_ironwood" and guest.rig.weapon == "dual",
		"the host fits the visiting player's chosen offhand without changing its main")
	_stage(guest, hall.service_point("armory_item:sword_arming"))
	if not await _probe_guest(peer, "armory_dual_buy"): return
	check(warband.roster.equipped_of(merc).main == "hatchet_makeshift" \
		and warband.roster.equipped_of(merc).off == "sword_arming" and not meta.is_unlocked("sword_arming"),
		"the guest's sealed purchase authorizes only its chosen offhand")
	if not await _probe_guest(peer, "armory_dual_repeat"): return
	if not await _probe_guest(peer, "armory_dual_invalid"): return
	required_peer = 0
	report.finish.rpc_id(peer)
	check(await _wait_until(func(): return flow.session.peer_count() == 1, 5.0), "Guest closes its real ENet connection")

func _store_report(payload: Dictionary) -> void:
	super(payload)
	if payload.get("tag") == "move_before_receipt":
		_stage(world.controller.body_for_peer(required_peer), _outside(world.town.armory))
	elif payload.get("tag") == "swap_before_item_receipt":
		world._swap_set_on(world.controller.body_for_peer(required_peer))
	elif payload.get("tag") == "swap_before_starter_receipt":
		var offer: Dictionary = flow.session.armory_wire.offers.get(required_peer, {})
		check(offer.get("service") == PICK, "Swap occurs after host validation, before receipt")
		check(world._swap_set_on(world.controller.body_for_peer(required_peer)), "Guest puts its crossbow away")
	elif payload.get("tag") == "strike_pell":
		world.town.armory.get_node("PracticeHide").receive_training_hit(Vector3.FORWARD, 80.0)

func _on_bar(actor, id: String) -> bool:
	for slot in Skills.slots_for(actor.rig):
		if actor.ability.definition(slot).get("id") == id: return true
	return false

## Bypass the local G guard, not the host. Keep a correlated caller waiting
## for the actual refusal: no offer/answer must time out, never pass as a no.
func _refused_request(stale: bool, unpaid: bool, service: String = STAND, answer_offer: bool = false, slot: String = "") -> bool:
	var s = flow.session
	var wire = s.armory_wire
	wire.sequence += 1
	var field: Vector2i = Vector2i(17, 3) if stale else wire._field(s)
	wire.pending = {"n": wire.sequence, "service": service, "merc": _own_merc(), "field": field, "slot": slot}
	if not answer_offer: wire.pending.offered = true
	s.send_roguelite_request({"t": "armory_use", "n": wire.sequence, "world": wire.world_tag, "service": service,
		"field": field, "merc": _own_merc(), "slot": slot, "peer": 1, "at": world.town.armory.service_point(service), "unlocked": true})
	if unpaid:
		s.send_roguelite_request({"t": "armory_receipt", "n": wire.sequence, "world": wire.world_tag, "proof": PackedByteArray([1])})
	return await _wait_until(func(): return wire.pending.is_empty() and world.hud.status_line() == wire.MOVED, 3.0)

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
		"armory_dual_main", "armory_dual_free", "armory_dual_buy", "armory_dual_repeat", "armory_dual_invalid":
			var item := "hatchet_makeshift" if tag == "armory_dual_main" else ("dagger_ironwood" if tag == "armory_dual_free" else "sword_arming")
			var service := "armory_item:" + item
			ok = await _wait_until(func(): return hall.can_use(actor, service), 3.0)
			if tag == "armory_dual_invalid":
				if ok: ok = await _refused_request(false, false, service, false, "head")
			else:
				if tag == "armory_dual_buy": meta.award_keys(meta.unlock_cost_of(item), "fixture")
				var before: int = warband.stash.pooled_count(item)
				if ok:
					world._try_interact(tag != "armory_dual_main")
					ok = wire.pending.get("slot") == ("" if tag == "armory_dual_main" else "off")
					if ok: ok = await _wait_until(func(): return wire.pending.is_empty(), 3.0)
				meta.load_meta()
				ok = ok and meta.keys == 0 and meta.is_unlocked(item) and actor.rig.held_main_id == "hatchet_makeshift"
				if tag != "armory_dual_main":
					ok = ok and actor.rig.weapon == "dual" and actor.rig.held_off_id == item
				if tag == "armory_dual_repeat": ok = ok and warband.stash.pooled_count(item) == before
		"armory_late":
			meta.reset()
			ok = await _wait_until(func():
				var host = world.controller.body_for_peer(1)
				return wire.world_tag != 0 and is_instance_valid(host) and hall.service_at(host.global_position) == STAND, 3.0)
			ok = ok and not meta.is_unlocked(OTHER)
		"armory_remote":
			ok = await _wait_until(func(): return actor.global_position.distance_to(_outside(hall)) < 0.75, 3.0)
			if ok: ok = await _refused_request(false, false)
		"armory_walk_in", "armory_walk_out", "armory_walk_alone":
			if tag == "armory_walk_alone":
				ok = await _wait_until(func(): return not hall.contains(world.controller.body_for_peer(1).global_position), 2.0)
			var n: int = wire.sequence
			if ok: ok = await _walk_through(actor, hall, tag != "armory_walk_out")
			ok = ok and wire.sequence == n
		"armory_pell":
			var pin: Node3D = hall.get_node("PracticeHide/SocketPin")
			var before := pin.transform
			_submit({"tag": "strike_pell"})
			ok = await _wait_until(func(): return not pin.transform.is_equal_approx(before), 2.0)
		"armory_stale", "armory_unpaid":
			ok = await _wait_until(func(): return hall.can_use(actor, STAND), 2.0)
			if ok: ok = await _refused_request(tag == "armory_stale", tag == "armory_unpaid")
			ok = ok and not meta.is_unlocked(KIT) and meta.keys == 0
		"armory_locked_pick":
			ok = await _wait_until(func(): return warband.roster.equipped_of(_own_merc()).main == OTHER \
				and actor.global_position.distance_to(hall.service_point(LOCKED_PICK)) < 0.75, 2.0)
			var keys: int = meta.keys
			ok = ok and keys >= meta.unlock_cost_of(OTHER) and not meta.is_unlocked(OTHER) \
				and not hall.starter_rows(actor).any(func(row): return row.weapon == OTHER)
			# Let the real guest answer the challenge, even though its G prompt
			# hid this row. No debit (even a subsequently refunded one) is legal.
			var writes: Array = []
			var record_write := func(): writes.append(true)
			meta.meta_changed.connect(record_write)
			if ok: ok = await _refused_request(false, false, LOCKED_PICK, true)
			meta.meta_changed.disconnect(record_write)
			meta.load_meta()
			ok = ok and writes.is_empty() and not meta.is_unlocked(OTHER) and meta.keys == keys
		"armory_wrong_pick":
			# Standing at the weapon exhibit, not its separate starter station.
			ok = await _refused_request(false, false, PICK)
		"armory_free_pick":
			ok = await _wait_until(func(): return hall.can_use(actor, FREE_PICK), 3.0)
			if ok:
				world._try_interact()
				ok = wire.pending.get("service") == FREE_PICK
				if ok:
					# Don't answer an offer: free kit must settle on the press alone.
					wire.pending.offered = true
					ok = await _wait_until(func(): return wire.pending.is_empty(), 3.0)
			ok = ok and warband.roster.starter_picks_of(_own_merc()).get("bow_long") == "heron_flight" \
				and _on_bar(actor, "heron_flight") and not _on_bar(actor, "belfry_bolt")
		"armory_swap_pick", "armory_choose_pick":
			ok = await _wait_until(func(): return hall.can_use(actor, PICK), 3.0)
			if ok:
				var n: int = wire.sequence
				world._try_interact()
				ok = wire.sequence == n + 1
				if tag == "armory_swap_pick": _submit({"tag": "swap_before_starter_receipt"})
				if ok: ok = await _wait_until(func(): return wire.pending.is_empty(), 3.0)
			if tag == "armory_choose_pick":
				ok = ok and warband.roster.starter_picks_of(_own_merc()).get(KIT) == "belfry_bolt" \
					and _on_bar(actor, "belfry_bolt") and not _on_bar(actor, "snap_shot")
			else:
				ok = ok and not warband.roster.starter_picks_of(_own_merc()).has(KIT)
			ok = ok and meta.is_unlocked(KIT) and meta.keys == 0
		"armory_changed_set":
			ok = await _wait_until(func(): return hall.can_use(actor, STAND), 3.0)
			if ok:
				meta.meta_changed.connect(func(): _submit({"tag": "swap_before_item_receipt"}), CONNECT_ONE_SHOT)
				world._try_interact()
				ok = await _wait_until(func(): return wire.pending.is_empty() and warband.roster.active_weapon_set(_own_merc()) == 1, 3.0)
			meta.load_meta()
			ok = ok and not meta.is_unlocked(KIT) and meta.keys == meta.unlock_cost_of(KIT)
		"armory_second_set":
			ok = await _wait_until(func(): return hall.can_use(actor, STAFF_STAND), 3.0)
			if ok:
				world._swap_weapon_set()
				ok = await _wait_until(func(): return warband.roster.active_weapon_set(_own_merc()) == 1, 3.0)
			if ok:
				world._try_interact()
				ok = await _wait_until(func(): return actor.rig.staff_active and wire.pending.is_empty(), 3.0)
		"armory_return":
			ok = await _wait_until(func(): return not world.roguelite.run_active and hall.can_use(actor, STAND), 3.0)
		"armory_run":
			ok = await _wait_until(func(): return world.roguelite.players.has(_own_peer()) and world.roguelite.players[_own_peer()].active_weapon_id() == "staff_fire" \
				and world.roguelite.level == 1 and not hall.contains(actor.global_position), 3.0)
			if ok:
				world._swap_weapon_set()
				ok = await _wait_until(func(): return actor.rig.held_main_id == KIT and _on_bar(actor, "belfry_bolt"), 3.0)
		"armory_no_field":
			ok = await _wait_until(func(): return world.roguelite.level == 9 \
				and actor.global_position.distance_to(world.roguelite.stage.reward_point(1, 4, 3.2)) < 0.75, 3.0)
			var keys: int = meta.keys
			if ok: ok = await _refused_request(false, false, "field_armory_item:staff_fire")
			ok = ok and meta.keys == keys
		_:
			var service := STAND
			if tag == "armory_read": service = "armory_book"
			if tag == "armory_refuse": service = OTHER_STAND
			if tag == "armory_cancel":
				meta.award_keys(meta.unlock_cost_of(KIT), "fixture")
				# Both requests ride ordered ENet. Move the real authoritative body
				# after the guest's debit but before its receipt reaches the host.
				meta.meta_changed.connect(func(): _submit({"tag": "move_before_receipt"}), CONNECT_ONE_SHOT)
			ok = await _wait_until(func(): return hall.can_use(actor, service), 2.0)
			var n: int = wire.sequence
			if ok: world._try_interact()
			ok = ok and wire.sequence == n + 1
			if ok: ok = await _wait_until(func(): return wire.pending.is_empty(), 3.0)
			if tag == "armory_read":
				var panel = world.town.forge_panel
				ok = ok and panel.is_open() and panel.mode == "abilities"
				panel.close_panel()
			elif tag == "armory_refuse":
				ok = ok and not meta.is_unlocked(OTHER) and meta.keys == 0 and warband.roster.weapon_set_pair(_own_merc(), 0).main != OTHER
			elif tag == "armory_cancel":
				meta.load_meta()
				ok = ok and not meta.is_unlocked(KIT) and meta.keys == meta.unlock_cost_of(KIT)
			else:
				meta.load_meta() # persistence from the sealed personal file, not a lent unlock
				ok = ok and meta.keys == 0 and meta.is_unlocked(KIT) and warband.roster.weapon_set_pair(_own_merc(), 0).main == KIT
	_submit({"tag": tag, "ok": ok, "position": actor.global_position, "keys": meta.keys, "hud": world.hud.status_line()})
