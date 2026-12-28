extends "res://tests/warband_coop_campaign_regression.gd"
## Real ENet late join: the host has already earned two ranks before the guest
## opens the world. Replaying the full state must never award those ranks again.

const HOST_WEAPON := "sword_short"
const ABILITY := "lunge_thrust"
const MOD := "vitality"
const Spell = preload("res://scripts/spell_projectile.gd")
const STARTER := "fireball"
const LAYER := "cinder_lance"

var cast_ids: Array[String] = []
var flight_ids: Array[String] = []
var mirror_keys: Array[Vector2i] = []
var rolls := 0
var return_inputs_cleared := false

func _observe_runner(runner) -> void:
	runner.activated.connect(func(id: String, _definition: Dictionary): cast_ids.append(id))

func _observe_flight(node: Node) -> void:
	if not node is Spell:
		return
	flight_ids.append(node.performance_id)
	# launch() and the wire registry are populated immediately after add_child.
	_read_launch.call_deferred(node)

func _read_launch(shot: Spell) -> void:
	if world._client:
		var key: Variant = world.abilities._staff_mirrors.find_key(shot)
		check(key is Vector2i and key.x == _own_player() and key.y > 0 and not mirror_keys.has(key),
			"Guest flight has a unique host serial belonging to its player")
		if key is Vector2i:
			mirror_keys.append(key)
		check(shot.visual_only and not shot.authoritative_damage and shot.hit_mask == 0
			and shot.damage == 0.0 and not shot.on_hit.is_valid(), "Guest renders a harmless " + shot.performance_id)
	else:
		check(shot.shooter == world.controller.body_for_peer(required_peer) and shot.authoritative_damage
			and shot.damage > 0.0 and shot.hit_mask != 0, "Authoritative projectile belongs to the attacking guest")

func _watch_cast(actor, sample: float) -> void:
	actor.ability.roll_sample = func():
		rolls += 1
		return sample
	_observe_runner(actor.ability)
	actor.ability.layer_started.connect(_observe_runner)
	world.abilities.child_entered_tree.connect(_observe_flight)

func _one_of_each(ids: Array) -> bool:
	return ids.size() == 2 and ids.count(STARTER) == 1 and ids.count(LAYER) == 1

func _host_run() -> void:
	before_guest_join.connect(_start_before_join, CONNECT_ONE_SHOT)
	await super()

func _start_before_join() -> void:
	var director = world.roguelite
	check(director.admin_give_weapon(1, HOST_WEAPON).ok, "Host equips one shortsword")
	check(director.start_run().ok, "Host starts the island alone")
	check(director.admin_give_ability(1, ABILITY).ok and director.admin_give_ability(1, ABILITY).ok,
		"Host earns two ranks of a compatible attack")
	check(director.admin_grant_mod(1, MOD, 2).ok, "Host earns two passive stacks before the guest exists")
	director.admin_kill_all()
	director.tick(0.2)
	var player = director.players[1]
	for step_i in 3:
		var box = director._stand_reward_chest(Mods.promise(Mods.CHEST_GEAR, Mods.RARITY_EPIC),
			1, player.body.global_position + Vector3.BACK)
		var serial := int(box.get_meta("serial"))
		var offers: Array = director._offers_for(serial, 1)
		var gear_map: Dictionary = Props.payload_of(box).gear
		var before := int(player.packed_armor.size())
		director._open_chest(serial, player.body)
		check(offers.size() == 3 and player.packed_armor.size() == before,
			"Host Gear chest opens three choices without granting armor")
		if offers.size() != 3: return
		# Pick non-weapon pieces so host keeps HOST_WEAPON while packing 1 armor and wearing 2 distinct slots.
		var pick := 1
		if step_i == 2:
			for idx in offers.size():
				var sl := str(gear_map[offers[idx]].slot)
				if sl in ["neck", "ring"] and not player.armor.has(sl):
					pick = idx
					break
			if str(gear_map[offers[pick]].slot) == "main" or player.armor.has(str(gear_map[offers[pick]].slot)):
				for idx in offers.size():
					var sl := str(gear_map[offers[idx]].slot)
					if sl != "main" and not player.armor.has(sl):
						pick = idx
						break
		var chosen: Dictionary = gear_map[offers[pick]]
		check(director.choose_draft(1, serial, pick, str(offers[pick])).ok, "Host claims only the selected gear")
		world.roguelite_hud.close_all()
		if step_i == 2:
			check(chosen.slot != "main" and player.armor_piece(chosen.slot) == chosen
				and player.weapon_id == HOST_WEAPON, "Host wears the second piece without changing hands")
		elif before == 0:
			check(world.inventory_action("unequip", "run_worn", chosen.slot, chosen.uid).ok, "Host puts away the first auto-equipped piece")
			check(not world.inventory_action("equip", "run_pack", chosen.uid, "stale").ok and player.packed_armor.has(chosen.uid),
				"a stale Replace cannot change the current slot")
	check(player.packed_armor.size() == 1 and player.armor.size() == 2, "Host carries one piece and wears armor and jewelry before the join")
	check(director.admin_grant_mod(1, MOD).ok and world.inventory_action("drop", "mod", MOD).ok,
		"Host drops one earned rank on the island before the join")


func _ground_ranks() -> Array:
	var ids := []
	for drop in world.pickups:
		if is_instance_valid(drop) and not drop.collected and drop.item_id == MOD and drop.label_text() == Mods.name_of(MOD):
			ids.append(drop.drop_id)
	return ids

func _inventory(peer: int) -> Dictionary:
	var body = world.controller.body_for_peer(peer)
	if not is_instance_valid(body) or not is_instance_valid(body.roguelite):
		return {}
	var run = body.roguelite
	return {"player": run.player_id, "weapon": run.weapon_id,
		"field": not world.warband.is_in_town(run.player_id), "pack": world.warband.pack_of(run.player_id).counts().duplicate(),
		"rank": int(run.ability_levels.get(ABILITY, 0)), "stacks": run.engine.stacks_of(MOD),
		"effects": run.engine.gear_stats.duplicate(), "packed": run.packed_armor.duplicate(true), "worn": run.armor.duplicate(true)}

func _guest_ready() -> void:
	var synced := await _wait_until(func():
		var host := _inventory(1)
		var guest := _inventory(_own_peer())
		return (host.get("worn", {}).size() == 2 and not host.get("packed", {}).is_empty() and guest.get("field", false)
			and not _ground_ranks().is_empty()), 10.0)
	check(synced, "A late guest receives the already running island and both inventories")
	world.roguelite.state_changed.connect(func():
		if not world.roguelite.is_running():
			var actor = world.controller.body_for_peer(_own_peer())
			return_inputs_cleared = actor._prediction.records.is_empty() and actor.move_direction == Vector2.ZERO)
	world.paperdoll.open(_own_player())
	_publish_pair("initial")

func _publish_pair(tag: String) -> void:
	var sheet = world.paperdoll
	var skill = sheet.ability_rows.get(ABILITY)
	var modifier = sheet.mod_rows.get(MOD)
	var view := {"inventory_open": sheet.is_open(), "rank": int(skill.level) if is_instance_valid(skill) else 0,
		"stacks": int(modifier.level) if is_instance_valid(modifier) else 0, "weapon": str(sheet.slot_rows.main.item_id)}
	if tag != "initial": sheet.close()
	_submit({"tag": tag, "host": _inventory(1), "guest": _inventory(_own_peer()), "sheet": view,
		"ground": _ground_ranks(), "count": world.bodies.size()})

func _on_probe(tag: String) -> void:
	if tag == "repeat":
		_publish_pair(tag)
	elif tag == "sell":
		var ids := _ground_ranks()
		var before := int(world.roguelite.gold())
		if not ids.is_empty():
			for attempt in 2:
				world.controller.act("loot", {"kind":"sell", "id":ids[0], "price":99999})
		var settled := await _wait_until(func(): return _ground_ranks().is_empty() and world.roguelite.gold() > before, 3.0)
		_submit({"tag":tag, "settled":settled, "gold":world.roguelite.gold()})
	elif tag == "staff_attack":
		var actor = world.controller.body_for_peer(_own_peer())
		var equipped := await _wait_until(func(): return (actor.rig.staff_active and actor.roguelite != null
			and actor.roguelite.ability_levels.get(LAYER, 0) == 1), 4.0)
		check(equipped, "Guest receives the staff and its compatible spell before attacking")
		_submit({"tag": "attack_input", "equipped": equipped, "position": actor.global_position,
			"weapon": actor.roguelite.weapon_id, "ranks": actor.roguelite.ability_levels, "phase": actor.rig.phase})
		if not equipped:
			return
		_watch_cast(actor, 1.0) # A mistaken guest roll would fail and omit the layer.
		check(world.controller.act("staff", actor.global_position + Vector3(0, 15, -25)), "Guest sends one ordinary staff attack")
	elif tag == "staff_fence":
		await _wait_until(func(): return mirror_keys.size() >= 2, 3.0)
		_submit({"tag": tag, "ids": flight_ids, "keys": mirror_keys, "rolls": rolls, "local_casts": cast_ids})
	elif tag == "campaign_ground":
		var actor = world.controller.body_for_peer(_own_peer())
		var settled := await _wait_until(func(): return (not world.roguelite.is_running()
			and _ground_ranks().is_empty() and actor.global_position.distance_to(world._grounded_post(TRAIL_POINT)) < 5.0), 5.0)
		_submit({"tag": tag, "settled": settled, "position": actor.global_position, "reset": return_inputs_cleared})
	else:
		await super(tag)

func _play_with_guest(peer: int, _roster: Array[int]) -> void:
	var director = world.roguelite
	if not await _wait_until(func(): return reports.has("initial"), 15.0):
		check(false, "Late guest never received its character")
		return
	var first: Dictionary = reports.initial
	check(not director.players[peer].body.floor_pending and director._standing_bodies().has(director.players[peer].body),
		"Late join becomes a live target on a synchronously mounted floor")
	check(first.host == _inventory(1) and first.host.weapon == HOST_WEAPON and first.host.rank == 2 and first.host.stacks == 2,
		"Late guest mirrors the host's exact worn and packed rolls, weapon, proc rank and passive stacks")
	check(first.host.worn.size() == 2 and first.host.packed.size() == 1 and first.ground == _ground_ranks()
		and first.ground.size() == 1, "Late join draws exactly the host's one dropped upgrade")
	check(first.guest == _inventory(peer) and first.guest.player != first.host.player and first.guest.rank == 0
		and first.guest.stacks == 0 and first.count == 2 and first.failures == 0, "The joining character inherits no host upgrades")
	check(first.sheet == {"inventory_open": true, "weapon": first.guest.weapon, "rank": 0, "stacks": 0},
		"The joining player sees their own gear and upgrades, not the host's")
	check(director.admin_give_weapon(peer, "sword_arming").ok, "Guest receives a distinct weapon")
	check(director.admin_give_ability(peer, ABILITY).ok and director.admin_grant_mod(peer, MOD).ok,
		"Host awards the guest one proc rank and one passive")
	director.handle_request(peer, {"t": "sync"})
	director.handle_request(peer, {"t": "sync"})
	report.probe.rpc_id(peer, "repeat")
	if not await _wait_until(func(): return reports.has("repeat"), 8.0):
		check(false, "Guest never answered the repeated full sync")
		return
	var replay: Dictionary = reports.repeat
	check(replay.host == first.host and replay.guest == _inventory(peer) and replay.guest.weapon == "sword_arming"
		and replay.guest.rank == 1 and replay.guest.stacks == 1, "Replay preserves the per-character grants exactly once")
	check(replay.ground == first.ground, "repeated sync keeps the same single physical drop")
	check(replay.sheet == {"inventory_open": true, "weapon": "sword_arming", "rank": 1, "stacks": 1},
		"The open guest sheet updates its ability and modifier once and shows the replacement weapon")
	var guest = world.controller.body_for_peer(peer)
	var host = world.controller.body_for_peer(1)
	check(guest.global_position.distance_to(host.global_position) > 0.7, "Late guest stands on a separate island entry post")
	check(director.admin_give_weapon(peer, "staff_fire").ok and director.admin_give_ability(peer, LAYER).ok,
		"Host fits the attacking guest with a staff and one compatible layered projectile")
	_watch_cast(guest, 0.0)
	report.probe.rpc_id(peer, "staff_attack")
	var finished := await _wait_until(func(): return flight_ids.size() >= 2 and not guest.ability.active, 8.0)
	check(finished and rolls == 1 and _one_of_each(cast_ids) and _one_of_each(flight_ids),
		"Single guest attack: host casts=%s flights=%s pose=%s rig=%s starter=%s phase=%s guest=%s" % [cast_ids,
			flight_ids, guest.global_position, guest.rig.staff_active, Skills.primary_starter(guest.rig), guest.rig.phase, reports.get("attack_input", {})])
	report.probe.rpc_id(peer, "staff_fence") # After all reliable releases for the finished attack.
	if not await _wait_until(func(): return reports.has("staff_fence"), 6.0):
		check(false, "Guest did not answer the staff receipt fence")
		return
	var fx: Dictionary = reports.staff_fence
	check(fx.failures == 0 and fx.rolls == 0 and fx.local_casts.is_empty() and _one_of_each(fx.ids)
		and fx["keys"].size() == 2, "Guest draws both releases without activating or rerolling: %s" % fx)
	var price := Mods.sell_price(Mods.rarity_of(MOD), director.level)
	var purse := int(director.gold())
	for drop in world.pickups:
		if drop.item_id == MOD:
			guest.teleport_to(drop.global_position, 0.0)
			break
	report.probe.rpc_id(peer, "sell")
	check(await _wait_until(func(): return reports.has("sell"), 5.0) and reports.sell.settled
		and _ground_ranks().is_empty() and director.gold() == purse + price and reports.sell.gold == director.gold(),
		"a guest sale removes one physical rank and pays the host quote once despite a forged price and replay")
	var visitor := int(director.players[peer].player_id)
	var trail_pack: Dictionary = world.warband.pack_of(visitor).counts().duplicate()
	check(not trail_pack.is_empty(), "the visitor carries a displaced field weapon before leaving")
	guest.accept_network_input(Vector2.RIGHT, true)
	guest.accept_network_input(Vector2.RIGHT, true)
	check(director.admin_goto_town().ok and guest.global_position.distance_to(world._grounded_post(TRAIL_POINT)) < 5.0,
		"A late joiner returns to real checkpoint ground, not the vanished island")
	check(guest.queued_input_count() == 0 and guest.frame_driven and guest.velocity == Vector3.ZERO,
		"The host cannot replay island movement after returning to campaign ground")
	check(not world.warband.is_in_town(visitor) and world.warband.pack_of(visitor).counts() == trail_pack
		and world.warband.roster.equipped_of(visitor).main == "staff_fire", "returning to trail preserves physical field equipment")
	report.probe.rpc_id(peer, "campaign_ground")
	check(await _wait_until(func(): return reports.has("campaign_ground"), 7.0)
		and reports.campaign_ground.settled and reports.campaign_ground.reset
		and guest.global_position.distance_to(reports.campaign_ground.position) < 1.0,
		"Host and guest agree on the late joiner's campaign return position")
	# Keep the disconnect assertion on a live island after testing the campaign return.
	# During a campaign reload the guest seat exists before field_ready.
	flow.session._fielded.erase(peer)
	check(director.start_run().ok and director.admin_grant_mod(1, MOD).ok, "The host starts another equipped run")
	check(guest.floor_pending and guest.collision_layer == 0 and not director._standing_bodies().has(guest),
		"A returning seat is protected even before its campaign is ready")
	flow.session._fielded[peer] = true
	director.peer_field_ready(peer)
	check(guest.floor_pending, "Campaign readiness alone does not expose an unmounted guest")
	director.handle_request(peer, {"t": "sync"})
	check(await _wait_until(func(): return not guest.floor_pending, 6.0), "A matching mount releases the returning seat")
	var remaining := _inventory(1)
	required_peer = 0
	report.finish.rpc_id(peer)
	check(await _wait_until(func(): return flow.session.peer_count() == 1 and world.bodies.size() == 1, 5.0),
		"Disconnect removes the guest's body from an ongoing run")
	check(director.players.size() == 1 and not director.players.has(peer) and _inventory(1) == remaining,
		"Disconnect retires only the guest's run inventory")
