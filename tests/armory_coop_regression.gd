extends "res://tests/warband_coop_campaign_regression.gd"
## Two ENet processes, two sealed ledgers, one lent band. Crossings use the
## guest's normal walking input. Only the setup marks between scenarios are
## shortened, on the authority; ordinary body snapshots carry those marks.

const KIT := "xbow_auto"
const OTHER := "xbow_heavy"
const STAND := "armory_item:" + KIT
const OTHER_STAND := "armory_item:" + OTHER
const PICK := "armory_starter:" + KIT + ":belfry_bolt"
const HOST_PICK := "armory_starter:dagger_ironwood:moth_stitch"
const FREE_PICK := "armory_starter:bow_long:heron_flight"
const STAFF_STAND := "armory_item:staff_fire"
const SHIELD := "shield_kite"
const SHIELD_STAND := "armory_item:" + SHIELD
const BLADE := "sword_arming"
const BLADE_STAND := "armory_item:" + BLADE
const DUAL_PICK := "armory_starter:" + BLADE + ":three_strike"
const LECTERN := "armory_skills"
const SKILL_ORDER := "armory_skill:meteor"
const SKILL_F_ORDER := "armory_skill:f:fly"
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
	# Include the visitor's exterior starting point in the reliable ownership map.
	# A late join must not depend on reconciling a post-join test teleport first.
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
		"the host is at the exhibit and its new visitor is outside")
	if not await _probe_guest(peer, "armory_remote"): return
	check(not flow.session.armory_wire.offers.has(peer) and warband.roster.equipped_of(player_id).main != KIT,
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
	_stage(guest, hall.service_point(OTHER_STAND))
	if not await _probe_guest(peer, "armory_other"): return
	check(warband.roster.equipped_of(player_id).main == OTHER and meta.keys == 0, "A zero-key guest selects a formerly locked weapon without charging the host")
	_stage(guest, hall.service_point(STAND))
	if not await _probe_guest(peer, "armory_stale"): return
	check(warband.roster.equipped_of(player_id).main != KIT and not flow.session.armory_wire.offers.has(peer),
		"A stale field and an invented receipt cannot change equipment")
	if not await _probe_guest(peer, "armory_select"): return
	check(warband.roster.equipped_of(player_id).main == KIT and meta.keys == 0 and not flow.session.armory_wire.offers.has(peer),
		"The default-unlocked guest weapon settles without keys or a purchase challenge")
	var carried_copies: int = warband.pack_of(player_id).count(KIT)
	if not await _probe_guest(peer, "armory_repeat"): return
	check(warband.pack_of(player_id).count(KIT) == carried_copies, "A repeated press minted no spare copy")
	_stage(host, hall.service_point("armory_item:dagger_ironwood"))
	world._try_interact()
	_stage(host, hall.service_point(HOST_PICK))
	world._try_interact()
	check(Skills.primary_starter(host.rig) == "moth_stitch", "Host chooses its held dagger's starter")
	_stage(host, hall.service_point("armory_item:dagger_ironwood"))
	if not await _probe_guest(peer, "armory_wrong_pick"): return
	_stage(guest, hall.service_point(PICK))
	if not await _probe_guest(peer, "armory_choose_pick"): return
	check(Skills.primary_starter(guest.rig) == "belfry_bolt" and Skills.primary_starter(host.rig) == "moth_stitch" and meta.keys == 0,
		"Guest and host keep independent live disciplines with the whole armory open")
	if not await _probe_guest(peer, "armory_skill_remote"): return
	_stage(guest, hall.service_point(LECTERN))
	if not await _probe_guest(peer, "armory_skill_invalid"): return
	check(guest.skill_id == "throw" and host.skill_id == "throw" and guest.skill_f_id == "fan_of_knives" \
		and host.skill_f_id == "fan_of_knives" and not flow.session.armory_wire.offers.has(peer),
		"No distant, forged, unknown or wrong-slot skill request can alter either visitor")
	if not await _probe_guest(peer, "armory_skill_choose"): return
	check(warband.skill_for(player_id) == "meteor" and guest.skill_id == "meteor" and host.skill_id == "throw" \
		and Skills.primary_starter(guest.rig) == "belfry_bolt" and not flow.session.armory_wire.offers.has(peer),
		"The authenticated choice affects only the visiting character and leaves its weapon lesson intact")
	if not await _probe_guest(peer, "armory_skill_f_choose"): return
	check(guest.skill_id == "meteor" and guest.skill_f_id == "fly" and host.skill_f_id == "fan_of_knives" \
		and Skills.primary_starter(guest.rig) == "belfry_bolt" and not flow.session.armory_wire.offers.has(peer),
		"The guest's second binding changes independently without a purchase or a weapon change")
	var saved := Campaign.new()
	saved.save_path = host_save
	check(saved.load_state() and saved.skill_for(player_id) == "meteor" and saved.skill_for(player_id, true) == "fly" \
		and saved.skill_for(saved.host_player_id, true) == "fan_of_knives", "The host saved both personal choices at the lectern")
	saved.free()
	_stage(guest, hall.service_point(STAFF_STAND))
	if not await _probe_guest(peer, "armory_staff"): return
	check(warband.roster.equipped_of(player_id).main == "staff_fire" and warband.roster.equipped_of(player_id).off.is_empty(),
		"the guest's staff replaces its crossbow on the host")
	_stage(guest, hall.service_point(STAND))
	var before_run: Vector3 = guest.global_position
	check(world.roguelite.start_run().ok and world.roguelite.players[peer].weapon_id == "staff_fire",
		"floor one starts on the visiting player's raised staff")
	if not await _probe_guest(peer, "armory_run"): return
	check(guest.skill_id == "meteor" and guest.skill_f_id == "fly" and host.skill_id == "throw" and host.skill_f_id == "fan_of_knives",
		"Separate F and G skills survive a guest weapon swap and entry to the run")
	var carried: String = world.roguelite.players[peer].weapon_id
	check(world.roguelite.admin_goto_level(9).ok, "guest reaches the full shop")
	_stage(guest, world.roguelite.stage.reward_point(1, 4, 3.2))
	if not await _probe_guest(peer, "armory_no_field"): return
	check(world.roguelite.players[peer].weapon_id == carried and not flow.session.armory_wire.offers.has(peer),
		"removed field purchase requests cannot replace the guest weapon")
	check(world.roguelite.admin_goto_town().ok and guest.global_position.is_equal_approx(before_run),
		"The visitor returns to its own exhibit, not a shared doorway")
	if not await _probe_guest(peer, "armory_return"): return
	check(warband.fit_armory(player_id, "main", "bow_long", true).ok, "Visitor takes the free longbow")
	_stage(guest, hall.service_point(FREE_PICK))
	if not await _probe_guest(peer, "armory_free_pick"): return
	_stage(guest, hall.service_point("armory_item:dagger_ironwood"))
	if not await _probe_guest(peer, "armory_invalid_slot"): return
	check(warband.roster.equipped_of(player_id).main == "bow_long" and warband.roster.equipped_of(player_id).off.is_empty(),
		"neither an unknown slot nor an offhand beside a longbow changes the guest's kit")
	if not await _probe_guest(peer, "armory_retired_stand"): return
	check(warband.pack_of(player_id).counts().is_empty() and warband.roster.equipped_of(player_id).off.is_empty(), "retired guest requests cannot acquire gear")
	check(warband.fit_armory(player_id, "main", "dagger_ironwood", true).ok, "Guest frees its shield hand")
	_stage(guest, hall.service_point(SHIELD_STAND))
	if not await _probe_guest(peer, "armory_shield_select"): return
	check(guest.rig.held_off_id == SHIELD and warband.is_armory_issue(player_id, "off") and meta.keys == 0 and not warband.pack_of(player_id).owns(SHIELD),
		"the default-unlocked shield is a practice issue, never a charged or transferable copy")
	_stage(guest, hall.service_point(BLADE_STAND))
	if not await _probe_guest(peer, "armory_blade_off"): return
	check(guest.rig.held_main_id == "dagger_ironwood" and guest.rig.held_off_id == BLADE and warband.is_armory_issue(player_id, "off"),
		"the host fits the visitor's unlocked blade in the requested hand")
	if not await _probe_guest(peer, "armory_blade_both"): return
	check(guest.rig.held_main_id == BLADE and guest.rig.held_off_id == BLADE and meta.keys == 0 and not warband.pack_of(player_id).owns(BLADE),
		"a guest can practice with two identical blades without spending keys or minting another copy")
	_stage(guest, hall.service_point(DUAL_PICK))
	if not await _probe_guest(peer, "armory_dual_pick"): return
	check(Skills.primary_starter(guest.rig) == "three_strike" and Skills.primary_starter(host.rig) == "moth_stitch",
		"a guest can take the dual lesson while the host keeps a single-weapon discipline")
	var cost: int = State.ITEMS.bandage_linen.price
	warband.award_gold(cost)
	var balance: int = warband.gold()
	var stock: int = warband.supply_count("bandage")
	_stage(guest, world.town.service_point("vendor_orla"))
	if not await _probe_guest(peer, "armory_keeper_medicine"): return
	check(warband.gold() == balance - cost and warband.supply_count("bandage") == stock + 1,
		"a guest's medicine purchase settles once into shared supplies")
	required_peer = 0
	report.finish.rpc_id(peer)
	check(await _wait_until(func(): return flow.session.peer_count() == 1, 5.0), "Guest closes its real ENet connection")

func _store_report(payload: Dictionary) -> void:
	super(payload)
	if payload.get("tag") == "strike_pell":
		world.town.armory.get_node("PracticeHide").receive_training_hit(Vector3.FORWARD, 80.0)
	elif payload.get("tag") == "strike_market":
		world.roguelite.market_dummy.receive_training_hit(Vector3.FORWARD, 80.0)


## Bypass the local R guard, not the host. Keep a correlated caller waiting
## for the actual refusal: no offer/answer must time out, never pass as a no.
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
		"armory_retired_stand":
			ok = await _refused_request(false, false, "armory_item:armor_plate_chest")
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
			var service := "armory_item:dagger_ironwood"
			ok = await _wait_until(func(): return hall.can_use(actor, service), 3.0)
			if ok:
				var n: int = wire.sequence
				world._try_interact(true)
				ok = n == wire.sequence and actor.rig.held_off_id.is_empty()
			if ok: ok = await _refused_request(false, false, service, "off")
			if ok: ok = await _refused_request(false, false, service, "head")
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
			ok = ok and meta.is_unlocked(KIT) and meta.keys == 0
		"armory_wrong_pick":
			# Standing at the weapon exhibit, not its separate starter station.
			ok = await _refused_request(false, false, PICK)
		"armory_skill_remote":
			ok = await _refused_request(false, false, SKILL_ORDER)
			if ok: ok = await _refused_request(false, false, SKILL_F_ORDER)
		"armory_skill_invalid":
			ok = await _wait_until(func(): return hall.can_use(actor, LECTERN), 3.0)
			if ok: ok = await _refused_request(false, false, "armory_skill:meteor:extra")
			if ok: ok = await _refused_request(false, false, "armory_skill:arrow_rain")
			if ok: ok = await _refused_request(false, false, SKILL_ORDER, "off")
			if ok: ok = await _refused_request(false, false, SKILL_ORDER, "main", true)
			if ok: ok = await _refused_request(false, false, "armory_skill:f:arrow_rain")
			if ok: ok = await _refused_request(false, false, "armory_skill:f:fly:extra")
			if ok: ok = await _refused_request(false, false, SKILL_F_ORDER, "off")
			if ok: ok = await _refused_request(false, false, SKILL_F_ORDER, "main", true)
			ok = ok and not warband.choose_skill(_own_player(), "meteor").ok and not warband.choose_skill(_own_player(), "fly", true).ok \
				and actor.skill_id == "throw" and actor.skill_f_id == "fan_of_knives"
		"armory_skill_choose", "armory_skill_f_choose":
			var secondary := tag == "armory_skill_f_choose"
			var pick := "fly" if secondary else "meteor"
			world._try_interact()
			ok = hall.picking_skill() and wire.pending.is_empty()
			if ok:
				var picker = hall.skill_picker
				picker.find_child(pick, true, false).pressed.emit()
				var equip: Button = picker._equip_secondary if secondary else picker._equip
				equip.pressed.emit()
				ok = wire.pending.get("service") == (SKILL_F_ORDER if secondary else SKILL_ORDER) \
					and actor.skill_for(secondary) == ("fan_of_knives" if secondary else "throw")
			if ok:
				ok = await _wait_until(func(): return wire.pending.is_empty() and warband.skill_for(_own_player(), secondary) == pick \
					and actor.skill_for(secondary) == pick, 3.0)
			ok = ok and actor.skill_id == "meteor" and actor.skill_f_id == ("fly" if secondary else "fan_of_knives")
		"armory_free_pick", "armory_dual_pick":
			var pick := DUAL_PICK if tag == "armory_dual_pick" else FREE_PICK
			ok = await _wait_until(func(): return hall.can_use(actor, pick), 3.0)
			if ok:
				world._try_interact()
				ok = wire.pending.get("service") == pick
				if ok:
					# Don't answer an offer: free kit must settle on the press alone.
					wire.pending.offered = true
					ok = await _wait_until(func(): return wire.pending.is_empty(), 3.0)
			ok = ok and warband.roster.starter_picks_of(_own_player()).get(pick.get_slice(":", 1)) == pick.get_slice(":", 2) \
				and Skills.primary_starter(actor.rig) == pick.get_slice(":", 2)
		"armory_choose_pick":
			ok = await _wait_until(func(): return warband.roster.equipped_of(_own_player()).main == KIT \
				and hall.can_use(actor, PICK) and hall.prompt_line(actor).contains(Skills.by_id("belfry_bolt").name), 3.0)
			if ok:
				var n: int = wire.sequence
				world._try_interact()
				ok = wire.sequence == n + 1
				if ok: ok = await _wait_until(func(): return wire.pending.is_empty(), 3.0)
			if ok: ok = await _wait_until(func(): return warband.roster.starter_picks_of(_own_player()).get(KIT) == "belfry_bolt" \
				and Skills.primary_starter(actor.rig) == "belfry_bolt", 2.0)
			ok = ok and meta.is_unlocked(KIT) and meta.keys == 0
		"armory_shield_select":
			ok = await _wait_until(func(): return actor.rig.held_main_id == "dagger_ironwood" and hall.can_use(actor, SHIELD_STAND), 3.0)
			if ok:
				world._try_interact()
				ok = await _wait_until(func(): return wire.pending.is_empty() and actor.rig.held_off_id == SHIELD, 3.0)
			meta.load_meta()
			ok = ok and meta.is_unlocked(SHIELD) and meta.keys == 0 and warband.is_armory_issue(_own_player(), "off")
		"armory_blade_off", "armory_blade_both":
			ok = await _wait_until(func(): return actor.rig.held_main_id == "dagger_ironwood" and hall.can_use(actor, BLADE_STAND), 3.0)
			if ok:
				world._try_interact(tag != "armory_blade_both")
				var main := BLADE if tag == "armory_blade_both" else "dagger_ironwood"
				var off := BLADE
				ok = await _wait_until(func():
					var worn: Dictionary = warband.roster.find(_own_player()).equipped
					return wire.pending.is_empty() and worn.main == main and worn.off == off \
						and actor.rig.held_main_id == main and actor.rig.held_off_id == off, 3.0)
			meta.load_meta()
			ok = ok and meta.is_unlocked(BLADE) and meta.keys == 0 and warband.is_armory_issue(_own_player(), "off")
		"armory_staff":
			ok = await _wait_until(func(): return hall.can_use(actor, STAFF_STAND), 3.0)
			if ok:
				world._try_interact()
				ok = await _wait_until(func(): return actor.rig.staff_active and wire.pending.is_empty(), 3.0)
		"armory_return":
			ok = await _wait_until(func(): return not world.roguelite.run_active and hall.can_use(actor, STAND), 3.0)
		"armory_run":
			ok = await _wait_until(func(): return world.roguelite.players.has(_own_peer()) and world.roguelite.players[_own_peer()].weapon_id == "staff_fire" \
				and world.roguelite.level == 1 and actor.skill_id == "meteor" and actor.skill_f_id == "fly" and not hall.contains(actor.global_position), 3.0)
		"armory_no_field":
			ok = await _wait_until(func(): return world.roguelite.level == 9 \
				and actor.global_position.distance_to(world.roguelite.stage.reward_point(1, 4, 3.2)) < 0.75, 3.0)
			var keys: int = meta.keys
			if ok: ok = await _refused_request(false, false, "field_armory_item:staff_fire")
			if ok: ok = await _refused_request(false, false, "armory_skill:throw")
			if ok: ok = await _refused_request(false, false, "armory_skill:f:throw")
			ok = ok and actor.skill_id == "meteor" and actor.skill_f_id == "fly"
			ok = ok and meta.keys == keys
			if ok:
				_submit({"tag":"strike_market"})
				ok = await _wait_until(func():
					var target = world.roguelite.market_dummy
					return is_instance_valid(target) and target.get_node("DpsMeter").text == "40.0 DPS", 3.0)
		_:
			var service := OTHER_STAND if tag == "armory_other" else STAND
			var item := OTHER if tag == "armory_other" else KIT
			ok = await _wait_until(func(): return hall.can_use(actor, service), 2.0)
			var n: int = wire.sequence
			if ok: world._try_interact()
			ok = ok and wire.sequence == n + 1
			if ok: ok = await _wait_until(func(): return wire.pending.is_empty(), 3.0)
			meta.load_meta()
			ok = ok and meta.keys == 0 and meta.is_unlocked(item) and warband.roster.equipped_of(_own_player()).main == item
	var answer := {"tag": tag, "ok": ok, "position": actor.global_position, "keys": meta.keys, "hud": world.hud.status_line()}
	if not ok:
		answer.merge({"stand": hall.service_at(actor.global_position, actor), "held": actor.rig.held_main_id,
			"worn": warband.roster.equipped_of(_own_player()).main, "starter": Skills.primary_starter(actor.rig),
			"picks": warband.roster.starter_picks_of(_own_player()), "pending": wire.pending})
	_submit(answer)
