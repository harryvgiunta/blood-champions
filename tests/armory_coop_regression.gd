extends "res://tests/warband_coop_campaign_regression.gd"
## Two ENet processes, two sealed ledgers, one lent band:
## Verifies the 3-kit Starter Armory in real multiplayer — independent
## hall movement, zero-key starter kit selection, zero-bonus starter armor
## replication, refusal of stale/remote/retired-lectern/non-starter requests,
## clean floor 1 entry with zero unearned F/G skills, and town medicine trade.

const KIT := "staff_makeshift"
const OTHER := "sword_makeshift"
const STAND := "armory_item:" + KIT
const OTHER_STAND := "armory_item:" + OTHER
const BOW_STAND := "armory_item:bow_twig"
const Campaign = preload("res://scripts/warband/warband_state.gd")


func _guest_ready() -> void:
	_submit({"kind": "gear", "tag": "gear", "player_id": _own_player()})


func _host_run() -> void:
	before_guest_join.connect(_open_before_join, CONNECT_ONE_SHOT)
	await super()


func _open_before_join() -> void:
	var meta = root.get_node("Roguelite")
	meta.reset()
	var actor = world.controller.body_for_peer(1)
	_stage(actor, world.town.armory.service_point(STAND))
	world.controller.possession_changed.connect(_place_arriving_guest, CONNECT_ONE_SHOT)


func _place_arriving_guest(peer: int, _player_id: int) -> void:
	var guest = world.controller.body_for_peer(peer)
	_stage(guest, _outside(world.town.armory))


func _stage(actor, post: Vector3) -> void:
	actor.teleport_to(post + Vector3.UP * 0.04, 0.0)
	world.sync_field_access(actor)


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
	var player_id: int = world.controller.player_for_peer(peer)
	var host = world.controller.body_for_peer(1)
	var meta = root.get_node("Roguelite")
	if not await _probe_guest(peer, "armory_late"): return
	check(hall.can_use(host, STAND) and not hall.contains(guest.global_position),
		"the host is at the Ember Staff pedestal and its new visitor is outside")
	if not await _probe_guest(peer, "armory_remote"): return
	check(warband.roster.equipped_of(player_id).main != KIT,
		"the host at the pedestal cannot lend proximity to a guest on the street")
	if not await _probe_guest(peer, "armory_walk_in"): return
	check(await _wait_until(func(): return hall.contains(guest.global_position), 2.0) and hall.can_use(host, STAND),
		"the host sees the guest walk into the Starter Armory")
	if not await _probe_guest(peer, "armory_walk_out"): return
	check(await _wait_until(func(): return not hall.contains(guest.global_position), 2.0) and hall.can_use(host, STAND),
		"the guest walks back to town while the host stays inside")
	_stage(host, world._grounded_post(TRAIL_POINT))
	if not await _probe_guest(peer, "armory_walk_alone"): return
	check(await _wait_until(func(): return hall.contains(guest.global_position), 2.0) and not hall.contains(host.global_position),
		"the host simulates a visitor even while out on the trail")
	if not await _probe_guest(peer, "armory_pell"): return
	_stage(guest, hall.service_point(OTHER_STAND))
	if not await _probe_guest(peer, "armory_other"): return
	check(warband.roster.equipped_of(player_id).main == OTHER
		and warband.roster.equipped_of(player_id).chest == "armor_starter_sword_chest"
		and is_zero_approx(guest.rig.armor_reduction()) and meta.keys == 0,
		"guest selects Makeshift Sword + zero-bonus Vanguard starter garb with zero keys")
	_stage(guest, hall.service_point(STAND))
	if not await _probe_guest(peer, "armory_stale"): return
	check(warband.roster.equipped_of(player_id).main != KIT,
		"a stale field and invented receipt cannot change guest starter kit")
	if not await _probe_guest(peer, "armory_select"): return
	check(warband.roster.equipped_of(player_id).main == KIT
		and warband.roster.equipped_of(player_id).chest == "armor_starter_staff_chest"
		and is_zero_approx(guest.rig.armor_reduction()) and meta.keys == 0,
		"guest selects Gnarled Staff + zero-bonus Novice starter garb cleanly")
	var carried_copies: int = warband.pack_of(player_id).count(KIT)
	if not await _probe_guest(peer, "armory_repeat"): return
	check(warband.pack_of(player_id).count(KIT) == carried_copies, "repeated press minted no spare copy")
	if not await _probe_guest(peer, "armory_retired"): return
	check(guest.skill_id == "" and guest.skill_f_id == "" and host.skill_id == "" and host.skill_f_id == "",
		"retired lectern, starter rite, offhand, and non-starter requests are all refused")
	var before_run: Vector3 = guest.global_position
	check(world.roguelite.start_run().ok and world.roguelite.players[peer].weapon_id == KIT,
		"floor 1 starts with guest's selected Ember Staff")
	if not await _probe_guest(peer, "armory_run"): return
	check(guest.skill_id == "" and guest.skill_f_id == "" and host.skill_id == "" and host.skill_f_id == "",
		"floor 1 begins with zero unearned F/G active skills for both host and guest")
	check(world.roguelite.admin_goto_town().ok and guest.global_position.is_equal_approx(before_run),
		"returning to town restores the guest's stand position")
	if not await _probe_guest(peer, "armory_return"): return
	_stage(guest, hall.service_point(BOW_STAND))
	if not await _probe_guest(peer, "armory_invalid_slot"): return
	check(warband.roster.equipped_of(player_id).main == KIT and warband.roster.equipped_of(player_id).off.is_empty(),
		"offhand/invalid slots cannot mutate the guest's starter kit")
	var cost: int = State.ITEMS.bandage_linen.price
	warband.award_gold(cost)
	var balance: int = warband.gold()
	var stock: int = warband.supply_count("bandage")
	_stage(guest, world.town.service_point("vendor_orla"))
	if not await _probe_guest(peer, "armory_keeper_medicine"): return
	check(warband.gold() == balance - cost and warband.supply_count("bandage") == stock + 1,
		"guest medicine purchase settles once into shared supplies")
	required_peer = 0
	report.finish.rpc_id(peer)
	check(await _wait_until(func(): return flow.session.peer_count() == 1, 5.0), "Guest closes its real ENet connection")


func _store_report(payload: Dictionary) -> void:
	super(payload)
	if payload.get("tag") == "strike_pell":
		world.town.armory.get_node("PracticeHide").receive_training_hit(Vector3.FORWARD, 80.0)


func _refused_request(stale: bool, forged_receipt: bool, service: String = STAND, slot: String = "main", as_host: bool = false) -> bool:
	var s = flow.session
	var wire = s.armory_wire
	wire.sequence += 1
	var field: Vector2i = Vector2i(17, 3) if stale else wire._field(s)
	var rig = world.controller.body_for_peer(_own_peer()).rig
	wire.pending = {"n": wire.sequence, "service": service, "slot": slot, "main": rig.held_main_id, "off": rig.held_off_id, "player_id": _own_player(), "field": field}
	wire.pending.offered = true
	var request := {"t": "armory_use", "n": wire.sequence, "world": wire.world_tag, "service": service,
		"field": field, "player_id": _own_player(), "slot": slot, "main": rig.held_main_id, "off": rig.held_off_id}
	if as_host: request.player_id = warband.host_player_id
	s.send_roguelite_request(request)
	if forged_receipt:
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
		"armory_keeper_medicine":
			ok = await _wait_until(func(): return world.town.service_at(actor.global_position) == "vendor_orla", 3.0)
			if ok:
				world._try_interact()
				var board = world.town.vendor_menu
				var doses: int = warband.supply_count("bandage")
				ok = board.is_open() and board.buy("bandage_linen").get("pending", false)
				if ok:
					ok = await _wait_until(func(): return warband.supply_count("bandage") == doses + 1 and board.status_text().contains("Bought"), 3.0)
				board.close()
		"armory_invalid_slot":
			ok = await _wait_until(func(): return hall.can_use(actor, BOW_STAND), 3.0)
			if ok: ok = await _refused_request(false, false, BOW_STAND, "off")
			if ok: ok = await _refused_request(false, false, BOW_STAND, "head")
		"armory_late":
			meta.reset()
			ok = await _wait_until(func():
				var host = world.controller.body_for_peer(1)
				return wire.world_tag != 0 and is_instance_valid(host) and hall.service_at(host.global_position) == STAND, 3.0)
			ok = ok and meta.locked_ids().is_empty() and meta.keys == 0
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
		"armory_stale":
			ok = await _wait_until(func(): return hall.can_use(actor, STAND), 2.0)
			if ok: ok = await _refused_request(true, true)
			ok = ok and meta.keys == 0
		"armory_retired":
			for bad_service: String in ["armory_skills", "armory_skill:meteor", "armory_skill:f:fly",
					"armory_starter:staff_fire:fireball", "armory_item:staff_fire", "armory_item:staff_bone",
					"armory_item:hatchet_makeshift", "armory_item:dagger_ironwood", "armory_item:xbow_heavy",
					"armory_item:sword_arming", "armory_item:shield_kite", "armory_item:armor_plate_chest"]:
				if not await _refused_request(false, false, bad_service):
					ok = false
					break
		"armory_return":
			ok = await _wait_until(func(): return not world.roguelite.run_active and hall.can_use(actor, STAND), 3.0)
		"armory_run":
			ok = await _wait_until(func(): return world.roguelite.players.has(_own_peer()) \
				and world.roguelite.players[_own_peer()].weapon_id == KIT \
				and world.roguelite.level == 1 and actor.skill_id == "" and actor.skill_f_id == "" \
				and not hall.contains(actor.global_position), 3.0)
			if ok: ok = await _refused_request(false, false, "field_armory_item:staff_fire")
		_:
			var service := OTHER_STAND if tag == "armory_other" else STAND
			var item := OTHER if tag == "armory_other" else KIT
			ok = await _wait_until(func(): return hall.can_use(actor, service), 2.0)
			var n: int = wire.sequence
			if ok: world._try_interact()
			ok = ok and wire.sequence == n + 1
			if ok: ok = await _wait_until(func(): return wire.pending.is_empty(), 3.0)
			ok = ok and meta.keys == 0 and warband.roster.equipped_of(_own_player()).main == item \
				and is_zero_approx(actor.rig.armor_reduction())
	var answer := {"tag": tag, "ok": ok, "position": actor.global_position, "keys": meta.keys, "hud": world.hud.status_line()}
	if not ok:
		answer.merge({"stand": hall.service_at(actor.global_position, actor), "held": actor.rig.held_main_id,
			"worn": warband.roster.equipped_of(_own_player()).main, "pending": wire.pending})
	_submit(answer)
