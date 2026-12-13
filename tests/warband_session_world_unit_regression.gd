extends SceneTree
## One process, no socket: the world half of `WarbandSession` driven directly.
##
## The world scene is faked down to the four lists the session reads (`guards`,
## `bodies`, `pickups`, `projectiles`), so the checks are about the wire contract
## alone: which mobs are encoded, that an encoded batch fits one datagram, that a
## state names a guard or is dropped, and that a repeated announcement is booked
## once. The lent warband a co-op guest plays from is checked against two temp
## saves, and `GameFlow`'s campaign doors against one.
##
## The acceptance line is the last one printed:
##   WARBAND_SESSION_WORLD_UNIT_REGRESSION checks=N failures=M

const SessionScript = preload("res://scripts/warband/warband_session.gd")
const NetLimits = preload("res://scripts/net_limits.gd")
const NetReplication = preload("res://scripts/net_replication.gd")
const GameFlowScript = preload("res://scripts/warband/game_flow.gd")
const WarbandStateScript = preload("res://scripts/warband/warband_state.gd")
const State = preload("res://scripts/player_state.gd")
const DirectorScript = preload("res://scripts/roguelite/run_director.gd")

const WARBAND_SAVE := "user://warband_session_world_unit_warband.json"
const PLAYER_SAVE := "user://warband_session_world_unit_player.json"
const MOB_TICK := 9

var checks := 0
var failures := 0

# --- fakes -----------------------------------------------------------------

## A mob with the full surface: health, the replica switch, the snapshot pair the
## session actually calls, and the stream switch every real mob family answers
## (`set_streamed`) - a body the host stops naming is put down where it stands.
class FakeGuard:
	extends Node3D
	signal defeated(enemy: Node3D, reward: int)

	var alive := true
	var health := 50.0
	var max_health := 50.0
	var replica := false
	var applied_tick := -1
	## The stream tick the host last put this copy down at, and whether it is
	## drawn right now. The real classes keep the same two facts.
	var left_at := -1
	var drawn := true

	func snapshot() -> Dictionary:
		return {
			"p": global_position, "y": 0.0, "v": Vector3.ZERO, "g": true,
			"s": "IDLE", "t": 0.0, "h": health, "a": alive, "x": Vector4.ZERO,
		}

	func set_streamed(value: bool, tick: int = -1) -> void:
		if value:
			drawn = true
			return
		left_at = maxi(left_at, tick)
		drawn = false
		visible = false

	func apply_snapshot(state: Dictionary, tick: int = -1) -> void:
		if tick >= 0 and tick <= left_at:
			return
		health = float(state.get("h", health))
		applied_tick = tick
		drawn = true
		visible = true


## A guard the session cannot encode: no snapshot, no apply. It must be skipped
## by the host and invisible to a state batch, never crash either.
class PlainGuard:
	extends Node3D
	var alive := true


class FakeMissile:
	extends Node3D
	var velocity := Vector3(0.0, 0.0, -24.0)


## Capture the actual authority envelope after a Variant wire round trip. The
## guest below still uses its normal reliable queue, playout, and body lookup.
class ShaftHost extends SessionScript:
	var packets: Array[Dictionary] = []

	func _has_peers() -> bool:
		return true

	func send_roguelite_event(event: Dictionary) -> void:
		packets.append(bytes_to_var(var_to_bytes(event)))

	func send_roguelite_to(_peer_id: int, event: Dictionary) -> void:
		send_roguelite_event(event)


class FakeRunReceiver:
	extends RefCounted
	var sink: Dictionary

	func _init(target: Dictionary) -> void:
		sink = target

	func apply_event(event: Dictionary) -> void:
		sink["event"] = event


class FakeWorld:
	extends Node3D
	var guards: Array = []
	var bodies: Array = []
	var pickups: Array = []
	var projectiles: Array = []
	## The world's own fallen, for a frontier that never erases them. A run keeps
	## its dead on the director below instead.
	var corpses: Array = []
	## The run's director, which is where an island's corpses actually live: it
	## takes a kill off `guards` the frame it falls.
	var roguelite = null
	var hud = null
	## Every `spawn_pickup` this peer was asked for, so a repeat is countable.
	var spawned: Array = []

	func spawn_pickup(item_id: String, at: Vector3, announced: bool = false, label: String = "", kind: String = "gear") -> WarbandPickup:
		var pickup := WarbandPickup.new()
		pickup.setup(item_id, label, kind)
		add_child(pickup)
		pickup.global_position = at
		spawned.append([item_id, at, announced, pickup])
		return pickup


# --- harness ---------------------------------------------------------------

func _initialize() -> void:
	call_deferred("run")

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("WARBAND_SESSION_WORLD_UNIT_FAIL  ", message)

func _remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## The mob names an entry list carries, in order.
func _names_of(entries: Array) -> Array:
	var out: Array = []
	for entry in entries:
		if typeof(entry) == TYPE_ARRAY and not (entry as Array).is_empty():
			out.append(str(entry[0]))
	return out

func _shaft_packets(world: FakeWorld, guest: SessionScript, other: Node3D) -> void:
	var actor := SessionScript.Body.new()
	world.add_child(actor)
	var seats := PossessionController.new()
	world.add_child(seats)
	seats._player_bodies[47] = actor
	seats._body_players[actor] = 47
	var sender := ShaftHost.new()
	root.add_child(sender)
	sender.controller = seats
	sender._role = "host"
	sender.attach_world(world)
	sender.collect_new_missiles() # The fixture's unrelated missile is already in flight.
	guest.controller = seats
	guest._role = "client"
	var tip := Transform3D(Basis(Vector3.RIGHT, 0.3).scaled(Vector3.ONE * 0.95), Vector3(0.02, 0.04, -0.06))
	for mode in ["short", "scanned", "special"]:
		sender.packets.clear()
		var shaft := SessionScript.ArrowScript.new()
		shaft.bolt = mode != "special" # A short quarrel with or without the lossy birth.
		if mode == "special": shaft.ability_id = "skewer"
		world.add_child(shaft)
		var at := Vector3(0, 1.2, -1)
		shaft.launch(at, Vector3.FORWARD, 24.0, 0.0, [])
		var key := -shaft.get_instance_id()
		var flight: Node3D
		if mode == "special":
			check(sender.packets.size() == 1 and sender.packets[0].beat == "launch", "special launch uses its existing stream")
			if not sender.packets.is_empty():
				key = int(sender.packets[0].seq)
				guest.receive_roguelite(sender.packets[0])
				guest._flush_signs()
				flight = guest._shaft_mirrors.get(key)
		elif mode == "scanned":
			world.projectiles.append(shaft)
			var births := sender.collect_new_missiles()
			check(births.size() == 1 and births[0][3] == key, "the ordinary scan carries the contact's unique key")
			if not births.is_empty():
				guest.receive_arrow.callv(births[0])
				flight = guest._shaft_mirrors.get(key)
			world.projectiles.erase(shaft)
		sender.packets.clear()
		shaft.age = 2.25
		shaft.flying = false
		shaft.body_embedded.emit(actor, &"spine_02", tip)
		shaft.impacted.emit(true, at)
		check(sender.packets.size() == 1, "%s hit publishes precisely one terminal" % mode)
		if not sender.packets.is_empty():
			var terminal := sender.packets[0]
			check(terminal.seq == key and terminal.get("player_id") == 47 and NetLimits.fits([terminal]),
				"%s terminal names the shaft and victim and fits one datagram" % mode)
			guest.receive_roguelite(terminal)
			if mode == "short": guest.receive_arrow(at, Vector3.FORWARD, 24, key)
			guest._flush_signs()
			var mirror: Variant = guest._shaft_mirrors.get(key)
			check(is_instance_valid(mirror) and not mirror.flying and mirror.hit_mask == 0 and not mirror.authoritative_damage,
				"%s terminal seats one harmless mirror, even without its birth" % mode)
			if is_instance_valid(mirror):
				check(mirror._visual.get_node("Model").mesh == shaft._visual.get_node("Model").mesh
					and mirror._visual.get_node("ArrowTip").global_position.distance_to(mirror.global_position) < .001,
					"%s retains the correct shaft and puts its visible point on the receipt" % mode)
				check((mode == "short" or flight == mirror) and other.get("flying"),
					"%s seats only its own flight, not an identical neighbour" % mode)
				check(actor.is_ancestor_of(mirror) and mirror.get_parent().bone_name == &"spine_02"
					and mirror.transform.is_equal_approx(tip) and is_equal_approx(mirror.age, 2.25),
					"%s preserves wearer, bone, scaled local transform, and time spent flying" % mode)
				sender.packets.clear()
				shaft.age = 7.5
				sender._send_retained_embeds(2)
				check(sender.packets.size() == 1 and is_equal_approx(sender.packets[0].left, 2.5),
					"late join gets only the remaining life")
				if not sender.packets.is_empty(): guest.receive_roguelite(sender.packets[0])
				guest._flush_signs()
				guest.receive_arrow(at, Vector3.FORWARD, 24, key)
				check(guest._shaft_mirrors.get(key) == mirror and is_equal_approx(mirror.age, 2.25),
					"a repeated terminal or delayed birth cannot replace or renew the seat")
		sender.packets.clear()
		shaft.free() # Cap eviction before natural expiry.
		if not sender.packets.is_empty(): guest.receive_roguelite(sender.packets[0])
		guest._flush_signs()
		var retired: Node3D = guest._shaft_mirrors.get(key)
		check(not is_instance_valid(retired) or (retired.is_queued_for_deletion() and not retired.visible),
			"%s early host eviction retires its guest seat" % mode)
	sender.detach_scene()
	sender.free()
	guest._role = "offline"
	guest.controller = null
	seats.free()
	actor.free()


func run() -> void:
	_remove(WARBAND_SAVE)
	_remove(PLAYER_SAVE)

	var session: Variant = SessionScript.new()
	session.name = "WorldSession"
	root.add_child(session)

	var world := FakeWorld.new()
	world.name = "FakeWorld"
	root.add_child(world)

	var body := Node3D.new()
	body.name = "Body"
	world.add_child(body)
	body.global_position = Vector3.ZERO
	world.bodies = [body]

	var guard := FakeGuard.new()
	guard.name = "CampWatcher1"
	world.add_child(guard)
	guard.global_position = Vector3(0.0, 0.0, 10.0)
	world.guards.append(guard)

	var plain := PlainGuard.new()
	plain.name = "Prop"
	world.add_child(plain)
	plain.global_position = Vector3(0.0, 0.0, 5.0)
	world.guards.append(plain)

	var pickup := WarbandPickup.new()
	pickup.setup("sword_arming")
	pickup.name = "Drop"
	world.add_child(pickup)
	pickup.global_position = Vector3(3.0, 0.0, -2.0)
	world.pickups.append(pickup)

	var missile := FakeMissile.new()
	missile.name = "Shaft"
	world.add_child(missile)
	missile.global_position = Vector3(0.0, 1.2, -1.0)
	world.projectiles.append(missile)

	# Attaching with no multiplayer peer must be a plain graph operation.
	session.attach_world(world)
	check(session.role() == "offline", "a session with no socket stays offline")
	check(session.world == world, "the session remembers the world it replicates")

	# --- what the host encodes ---------------------------------------------
	guard.set_meta(&"element_stacks", 0x13012) # Frozen, three Cold, one Poison, two Bleed.
	var entries: Array = session.collect_mob_entries(70.0)
	check(entries.size() == 1, "only the guard with a snapshot is encoded (%d)" % entries.size())
	if entries.size() == 1:
		var entry: Array = entries[0]
		check(str(entry[0]) == "CampWatcher1", "the entry is keyed by the guard's name")
		check(typeof(entry[1]) == TYPE_DICTIONARY, "the entry carries the guard's snapshot")
		check(entry[1].get("elm", 0) == 0x13012, "the visible wound counts travel with health")
		check(NetLimits.size(entry) <= NetLimits.PAYLOAD,
			"one encoded mob fits NetLimits.PAYLOAD (%d)" % NetLimits.size(entry))
	var batches: Array = NetLimits.batches(entries, [MOB_TICK])
	check(not batches.is_empty(), "the encoded mobs split into at least one batch")
	for batch in batches:
		check(NetLimits.fits([MOB_TICK, batch]),
			"a mob batch plus its tick fits one datagram (%d)" % NetLimits.message_size([MOB_TICK, batch]))
	check(session.collect_mob_entries(1.0).is_empty(),
		"a mob outside the reach is never sent")

	# --- what the guest applies --------------------------------------------
	guard.remove_meta(&"element_stacks")
	session.apply_mob_states(MOB_TICK, [
		["CampWatcher1", {"h": 12.0, "elm": 0x13012}],
		["NoSuchGuard", {"h": 1.0}],
	])
	check(guard.replica, "applying a state stops the guard's local AI")
	check(guard.get_meta(&"element_stacks", 0) == 0x13012 and not guard.has_meta(&"element_motion"),
		"the replica shows Frozen without owning an AI clock")
	check(is_equal_approx(guard.health, 12.0), "applying a state writes its health (%f)" % guard.health)
	check(guard.applied_tick == MOB_TICK, "the batch tick reaches the snapshot")
	check(world.guards.size() == 2, "an unknown name invents no guard")

	session.receive_mobs(MOB_TICK + 1, [["CampWatcher1", {"h": 4.0}]])
	check(is_equal_approx(guard.health, 4.0), "the mob RPC applies the same batch")
	check(guard.applied_tick == MOB_TICK + 1, "the mob RPC carries its own tick")
	check(not guard.has_meta(&"element_stacks"), "a fresh snapshot removes expired effects")

	# --- the host's one-shot announcements ---------------------------------
	var loot: Array = session.collect_new_loot()
	check(loot.size() == 1, "the host announces the new pickup once (%d)" % loot.size())
	if loot.size() == 1:
		check(str(loot[0][0]) == "sword_arming", "the announcement carries the catalog id")
	check(session.collect_new_loot().is_empty(), "a sent pickup id never repeats")

	var missiles: Array = session.collect_new_missiles()
	check(missiles.size() == 1, "the host announces the new missile once (%d)" % missiles.size())
	if missiles.size() == 1:
		check(is_equal_approx(float(missiles[0][2]), 24.0), "the announcement carries the speed")
	check(session.collect_new_missiles().is_empty(), "a sent missile id never repeats")

	# --- a body the run has already taken off the hostile list --------------
	# The run's director pulls a kill out of `guards` the frame it falls and keeps
	# it in its own corpse list. A collector that only asked `guards` therefore
	# announced no death at all on an island: the guest kept a living copy of a
	# corpse, its health bar standing over a body the host had already buried.
	var director: Variant = DirectorScript.new()
	director.name = "FakeRun"
	world.add_child(director)
	world.roguelite = director
	var fallen := FakeGuard.new()
	fallen.name = "FallenWatcher"
	world.add_child(fallen)
	fallen.global_position = Vector3(0.0, 0.0, 4.0)
	fallen.alive = false
	fallen.health = 0.0
	director.corpses.append(fallen)
	var at_body := PackedVector3Array([Vector3.ZERO])
	var deaths: Array = session._collect_death_states(at_body)
	check(deaths.size() == 1, "a corpse off the hostile list is still announced (%d)"
		% deaths.size())
	if deaths.size() == 1:
		check(str(deaths[0][0]) == "FallenWatcher", "the death names the body")
		var fallen_state: Variant = deaths[0][1]
		check(typeof(fallen_state) == TYPE_DICTIONARY
			and not bool((fallen_state as Dictionary).get("a", true)),
			"and carries it as dead")
	check(session._collect_death_states(at_body).is_empty(), "a death is announced once")
	check(session._collect_death_states(PackedVector3Array([Vector3(0.0, 0.0, 400.0)])).is_empty(),
		"a corpse across the field is not news to this peer")
	# The frontier keeps its fallen on the one list the world already has, and a
	# world that keeps a corpse list of its own is read the same way.
	world.corpses.append(fallen)
	director.corpses.clear()
	check(session._collect_death_states(at_body).is_empty(),
		"a corpse already announced is not announced again")
	var second := FakeGuard.new()
	second.name = "FallenWarden"
	world.add_child(second)
	second.global_position = Vector3(0.0, 0.0, -4.0)
	second.alive = false
	second.health = 0.0
	world.corpses.append(second)
	check(session._collect_death_states(at_body).size() == 1,
		"and a world that keeps its own fallen is still read")

	# --- the guest's handlers ----------------------------------------------
	var spot := Vector3(3.0, 0.0, -2.0)
	session.receive_loot("sword_short", spot, 71)
	check(world.spawned.size() == 1, "a loot announcement spawns one drop")
	check(world.spawned.size() == 1 and bool(world.spawned[0][2]),
		"the drop is spawned as the host's announcement, the one kind a guest's ground takes")
	session.receive_loot("sword_short", spot, 71)
	check(world.spawned.size() == 1, "a repeated loot announcement is ignored")
	session.receive_loot("sword_short", spot, 72)
	check(world.spawned.size() == 2, "identical drops at one point are two physical copies")
	session.receive_drop_taken(72)
	session.receive_drop_taken(72)
	check(world.spawned[1][3].collected and not world.spawned[0][3].collected,
		"a repeated removal never collects the surviving twin")
	session.receive_loot("sword_short", spot, 73)
	check(world.spawned.size() == 3 and not world.spawned[2][3].collected,
		"a fresh drop at the same spot is not suppressed by a stale receipt")

	var before := world.get_child_count()
	var key := -missile.get_instance_id()
	session.receive_arrow(Vector3(0.0, 1.2, -1.0), Vector3.FORWARD, 24.0, key)
	check(world.get_child_count() == before + 1, "an arrow announcement spawns one missile")
	var arrow: Variant = world.get_child(world.get_child_count() - 1)
	check(arrow != null and not bool(arrow.authoritative_damage),
		"the guest's arrow can never resolve damage")
	check(arrow != null and int(arrow.hit_mask) == 0, "the guest's arrow has no hit mask")
	session.receive_arrow(Vector3(0.0, 1.2, -1.0), Vector3.FORWARD, 24.0, key)
	check(world.get_child_count() == before + 1, "a repeated arrow announcement is ignored")
	_shaft_packets(world, session, arrow)

	# --- the lent warband --------------------------------------------------
	# A co-op guest plays the host's warband and must come out of the session with
	# its own campaign exactly as it went in: the file is never written or read
	# while the loan lasts, the purse shown is the host's, and every gear and purse
	# verb is the host's to make.
	var player: Variant = root.get_node("PlayerState")
	player.save_path = PLAYER_SAVE
	player.reset(false)
	var flow: Variant = root.get_node("GameFlow")
	var warband: Variant = root.get_node("Warband")
	warband.save_path = WARBAND_SAVE
	warband.reset_state()
	warband.ensure_host_player()
	warband.save_state()

	# The host's warband, as its session sends it: a warband's own `to_dict()`.
	var lender: Variant = WarbandStateScript.new()
	lender.ensure_host_player()
	var host_id: int = lender.enlist_player("Host Second")
	lender.enter_field(host_id)
	for id in ["sword_arming", "bow_short", "ichor_vial"]:
		lender.grant_gear(host_id, id)
	var host_dict: Dictionary = lender.to_dict()
	lender.free()
	warband.lend(host_dict, 444)
	check(warband.lent, "a guest's warband is lent for the session")
	check(warband.roster.count() == 2 and warband.roster.name_of(host_id) == "Host Second",
		"the lent roster is the host's (%d, %s)" % [warband.roster.count(), warband.roster.name_of(host_id)])
	check(warband.gold() == 444, "the purse shown is the host's (%d)" % warband.gold())
	check(not warband.spend_gold(10), "a lent purse is never spent on the guest")
	var equipped: Dictionary = warband.equip_player(host_id, "main", "sword_arming")
	check(not bool(equipped.get("ok", true)), "Lent gear cannot change locally without a host")
	check(warband.pack_of(host_id).count("sword_arming") == 1, "Refused local equip cannot consume the host's piece")
	check(str(warband.roster.equipped_of(host_id).get("main", "")) != "sword_arming",
		"and the lent copy is still not the guest's to write")
	# --- the mob stream only carries news -------------------------------
	# Thirty calm bodies in a hall are the traffic that turns a walk through it
	# into a stutter: an unchanged body costs no packet, and a refresh repeats
	# everything so a lost delta cannot freeze a mob for good.
	var first_pass: Array = session.changed_mob_entries(
		[["wolf", {"pos": [1.0, 0.0, 0.0]}], ["rat", {"pos": [2.0, 0.0, 0.0]}]], false)
	check(first_pass.size() == 2, "a first pass sends every mob (%d)" % first_pass.size())
	var repeated: Array = session.changed_mob_entries(
		[["wolf", {"pos": [1.0, 0.0, 0.0]}], ["rat", {"pos": [2.0, 0.0, 0.0]}]], false)
	check(repeated.is_empty(), "an unchanged mob costs no packet (%d)" % repeated.size())
	var moved: Array = session.changed_mob_entries(
		[["wolf", {"pos": [5.0, 0.0, 0.0]}], ["rat", {"pos": [2.0, 0.0, 0.0]}]], false)
	check(moved.size() == 1 and str(moved[0][0]) == "wolf",
		"the body that moved is the one sent (%s)" % str(moved))
	var refreshed: Array = session.changed_mob_entries(
		[["wolf", {"pos": [5.0, 0.0, 0.0]}], ["rat", {"pos": [2.0, 0.0, 0.0]}]], true)
	check(refreshed.size() == 2, "a refresh repeats every mob (%d)" % refreshed.size())

	# --- a guest is told about its own ground, not the party's -------------
	# The whole of the party's fight used to ride one broadcast: a soul two
	# hundred metres away was sent every mob near the rest of the band - mobs it
	# could not see, drawn and animated on its machine, and enough extra datagrams
	# to lose the ones it could. The reach is measured from the body being told.
	var near_body := Node3D.new()
	near_body.name = "NearBody"
	world.add_child(near_body)
	near_body.global_position = Vector3.ZERO
	var far_body := Node3D.new()
	far_body.name = "FarBody"
	world.add_child(far_body)
	far_body.global_position = Vector3(0.0, 0.0, 200.0)
	var far_guard := FakeGuard.new()
	far_guard.name = "FarWatcher"
	world.add_child(far_guard)
	far_guard.global_position = Vector3(0.0, 0.0, 195.0)
	world.guards.append(far_guard)
	var near_names := _names_of(session.collect_mob_entries(70.0, [near_body]))
	check(not near_names.has("FarWatcher"),
		"a mob near another soul's body is not in this guest's stream (%s)" % str(near_names))
	var far_names := _names_of(session.collect_mob_entries(70.0, [far_body]))
	check(far_names.has("FarWatcher"), "and it is in the stream of the guest standing there")
	check(not far_names.has("CampWatcher1"),
		"who is not told about the mob standing beside the host's body (%s)" % str(far_names))

	# The band that stops a mob flapping at the edge of a reach: in the stream it
	# waits for a movement, out of it a mob is named once.
	far_guard.global_position = Vector3(0.0, 0.0, 85.0)
	check(not _names_of(session.collect_mob_entries(70.0, [near_body])).has("FarWatcher"),
		"past the reach a mob is not sent to a guest that never had it")
	var kept_names := _names_of(
		session.collect_mob_entries(70.0, [near_body], {"FarWatcher": true}))
	check(kept_names.has("FarWatcher"),
		"and is kept while it is already in that stream, inside the release band (%s)"
			% str(kept_names))
	far_guard.global_position = Vector3(0.0, 0.0, session.MOB_RELEASE_METRES + 6.0)
	check(not _names_of(session.collect_mob_entries(70.0, [near_body],
		{"FarWatcher": true})).has("FarWatcher"),
		"past the release band even a streamed body leaves it")
	far_guard.global_position = Vector3(0.0, 0.0, 195.0)

	# What leaves a stream is named once, and the name is the whole message.
	var leaving: Array = session.mob_leaves({"FarWatcher": true, "CampWatcher1": true},
		{"CampWatcher1": true})
	check(leaving.size() == 1 and str(leaving[0]) == "FarWatcher",
		"the mob that left the stream is the one named (%s)" % str(leaving))
	check(session.mob_leaves({"CampWatcher1": true}, {"CampWatcher1": true}).is_empty(),
		"a body still in the stream is never named as gone")

	# The guest's half of that: the copy is put down here, at once - not a second
	# later through the stale clock - and a datagram still in flight from before
	# the leave cannot put it back.
	session.apply_mob_states(MOB_TICK + 5, [["CampWatcher1", {"h": 30.0}]])
	check(guard.drawn, "a mob the host names is drawn")
	session.receive_mob_leaves(MOB_TICK + 6, ["CampWatcher1"])
	check(not guard.drawn and not guard.visible, "a mob the host stops naming is put down at once")
	session.apply_mob_states(MOB_TICK + 5, [["CampWatcher1", {"h": 3.0}]])
	check(is_equal_approx(guard.health, 30.0),
		"a state from before the leave is not news (%f)" % guard.health)
	check(not guard.drawn, "and it puts nothing back on the screen")
	session.apply_mob_states(MOB_TICK + 7, [["CampWatcher1", {"h": 7.0}]])
	check(is_equal_approx(guard.health, 7.0),
		"a state from after the leave is (%f)" % guard.health)
	check(guard.drawn, "and the body is back on the screen")
	session.receive_mob_leaves(MOB_TICK + 6, ["CampWatcher1"])
	check(guard.drawn, "a delayed leave cannot hide a mob that already re-entered the stream")
	session.receive_mob_deaths(MOB_TICK + 9, [["CampWatcher1", {"h": 0.0}]])
	session.receive_mobs(MOB_TICK + 8, [["CampWatcher1", {"h": 20.0}]])
	check(is_zero_approx(guard.health), "a late live state cannot undo a reliable death")

	# --- the send clock is the physics clock --------------------------------
	# Every stream fires on a stride of the simulation tick, never on a rendered
	# frame: the cadence is exact on a 144 Hz client and on a 21 fps host alike,
	# and a packet's tick label is always the step that produced its pose. Each
	# stride has to divide the clock, or the rate stops being the rate it claims
	# and every second lands on a different phase.
	# The engine's own rate and the wire's rate are one number, or nothing below
	# means anything: a project at 90 physics ticks would make every stride 1.5x
	# the rate it says it is, on every machine, silently.
	var engine_hz := float(ProjectSettings.get_setting("physics/common/physics_ticks_per_second", 0))
	check(is_equal_approx(engine_hz, float(session.TICK_HZ)),
		"the project's physics rate is the wire's tick rate (%s vs %s)"
			% [str(engine_hz), str(session.TICK_HZ)])
	check(is_equal_approx(float(session.MOB_SEND_TICKS) / float(session.TICK_HZ),
			float(NetReplication.MOB_INTERVAL_SECONDS)),
		"the sender's mob stride is the interval a replica renders at (%.4f s)"
			% (float(session.MOB_SEND_TICKS) / float(session.TICK_HZ)))
	var strides: Dictionary = session.CADENCE
	for stream in strides:
		var stride := int(strides[stream])
		check(stride > 0 and int(session.TICK_HZ) % stride == 0,
			"the %s stride divides the clock (%d ticks of %d)"
				% [stream, stride, int(session.TICK_HZ)])
	check(int(strides["snapshot"]) == 3 and int(strides["mob"]) == 4,
		"bodies go at 20 Hz and mobs at 15 Hz (%d, %d)"
			% [strides["snapshot"], strides["mob"]])
	check(session.TICK_HZ / int(strides["snapshot"]) == 20.0
			and session.TICK_HZ / int(strides["mob"]) == 15.0
			and session.TICK_HZ / int(strides["loot"]) == 5.0,
		"and the rates the docs name are the ones the strides give")

	# --- the campaign doors ------------------------------------------------
	warband.reset_state()
	warband.save_state()
	flow.active = true
	flow.host_campaign(0, "Host")
	check(flow.world_start == "town", "HOST GAME's new game opens in the square (%s)" % flow.world_start)
	check(str(flow.warband_intent.get("scene", "")) == GameFlowScript.WORLD_SCENE,
		"the host door asks for the world scene")
	check(str(flow.warband_intent.get("mode", "")) == "host", "the host door carries the host mode")

	var roster_before: int = warband.roster.count()
	warband.enlist_player("Test")
	warband.save_state()
	check(warband.roster.count() == roster_before + 1, "the temp save holds a roster (%d)"
		% warband.roster.count())
	flow.host_campaign(0, "Host", GameFlowScript.HOST_CHECKPOINT)
	check(flow.world_start == "town",
		"hosting from a save with no checkpoint opens at the town (%s)" % flow.world_start)
	check(warband.roster.count() == roster_before + 1,
		"hosting from the checkpoint keeps the saved roster (%d)" % warband.roster.count())
	flow.host_campaign(0, "Host", GameFlowScript.HOST_NEW)
	check(flow.world_start == "town" and warband.roster.count() == 1,
		"hosting a new game throws the saved warband away for a fresh one (%d)" % warband.roster.count())

	# JOIN connects from the title and opens nothing until the host answers.
	var probe := PacketPeerUDP.new()
	probe.bind(0)
	var silent_port := probe.get_local_port()
	probe.close()
	var scene_changes: int = flow.transitions
	flow.join_campaign("127.0.0.1", silent_port, "Guest")
	check(str(flow.warband_intent.get("mode", "")) == "join", "the join door carries the join mode")
	check(str(flow.warband_role()) == "client", "JOIN GAME opens its socket on the title")
	check(flow.transitions == scene_changes, "no world opens before the host has answered")
	check(not warband.lent, "nothing is lent before the host's warband arrives")
	flow.leave_warband()
	check(str(flow.warband_role()) == "offline" and flow.warband_intent.is_empty(),
		"leaving a join that never landed drops the socket and the intent")

	# --- MTU-safe reliable chunking & late-roster seating ------------------
	var chunk_host: Variant = SessionScript.new()
	chunk_host.name = "ChunkHost"
	root.add_child(chunk_host)
	var chunk_guest: Variant = SessionScript.new()
	chunk_guest.name = "ChunkGuest"
	root.add_child(chunk_guest)
	chunk_guest._role = "client"
	chunk_guest.warband = warband
	chunk_guest.world = world

	var big_warband_state: Variant = WarbandStateScript.new()
	big_warband_state.save_path = WARBAND_SAVE
	big_warband_state.reset_state()
	for idx in 8:
		var pid: int = big_warband_state.enlist_player("Champion_%d" % idx)
		big_warband_state.grant_gear(pid, "iron_sword", 6)
	var big_json := JSON.stringify(big_warband_state.to_dict())
	var big_campaign := {
		"warband": big_json,
		"gold": 4321,
		"players": {1: 1},
		"positions": {1: Vector3(3.0, 0.5, -12.0)},
		"layout": {"start": "town"},
	}
	check(not NetLimits.fits([big_campaign]),
		"oversized campaign fixture exceeds a single NetLimits datagram (%d bytes)"
			% NetLimits.message_size([big_campaign]))
	var campaign_frames: Array = chunk_host.pack_chunks("campaign", big_campaign)
	check(not campaign_frames.is_empty(), "oversized campaign packs into chunks")
	var all_campaign_fit := true
	for frame: Array in campaign_frames:
		if not NetLimits.fits(frame):
			all_campaign_fit = false
	check(all_campaign_fit, "every campaign chunk fits inside NetLimits.PAYLOAD")
	var got_campaign := {"payload": {}}
	chunk_guest.campaign_received.connect(func(p: Dictionary) -> void: got_campaign["payload"] = p)
	# Feed chunks including a duplicate index to confirm deduplication.
	for frame: Array in campaign_frames:
		chunk_guest.receive_chunk(frame[0], frame[1], frame[2], frame[3], frame[4])
		if int(frame[2]) == 0 and campaign_frames.size() > 1:
			chunk_guest.receive_chunk(frame[0], frame[1], frame[2], frame[3], frame[4])
	check(int(got_campaign["payload"].get("gold", -1)) == 4321
			and str(got_campaign["payload"].get("warband", "")) == big_json,
		"chunked campaign round-trips intact through receive_chunk")

	# Oversized roguelite sync dictionary also stays under NetLimits.PAYLOAD per chunk.
	var big_entries: Array = []
	for i in 60:
		big_entries.append({"id": i, "name": "island_prop_%02d" % i, "at": Vector3(i, 0, -i)})
	var big_run := {"t": "sync", "props": big_entries}
	check(not NetLimits.fits([big_run]), "oversized roguelite sync exceeds a single datagram")
	var run_frames: Array = chunk_host.pack_chunks("roguelite", big_run)
	var all_run_fit := true
	for frame: Array in run_frames:
		if not NetLimits.fits(frame):
			all_run_fit = false
	check(all_run_fit, "every roguelite chunk fits inside NetLimits.PAYLOAD")
	var received_run := {"event": {}}
	var fake_run := FakeRunReceiver.new(received_run)
	world.roguelite = fake_run
	for frame: Array in run_frames:
		chunk_guest.receive_chunk(frame[0], frame[1], frame[2], frame[3], frame[4])
	check(str(received_run["event"].get("t", "")) == "sync"
			and (received_run["event"].get("props", []) as Array).size() == 60,
		"chunked roguelite sync round-trips intact through receive_chunk")
	world.roguelite = null

	# Out-of-order receive_ownership before chunked receive_warband still seats the guest body.
	var seat_warband: Variant = WarbandStateScript.new()
	seat_warband.save_path = WARBAND_SAVE
	seat_warband.reset_state()
	var host_only_dict: Dictionary = seat_warband.to_dict()
	var late_id: int = seat_warband.enlist_player("LateBuddy")
	var with_guest_json := JSON.stringify(seat_warband.to_dict())
	var lent_copy: Variant = WarbandStateScript.new()
	lent_copy.save_path = WARBAND_SAVE
	lent_copy.reset_state()
	lent_copy.lend(host_only_dict, 50)
	var seat_ctrl := PossessionController.new()
	world.add_child(seat_ctrl)
	var seat_cam := Camera3D.new()
	world.add_child(seat_cam)
	seat_ctrl.setup(lent_copy, seat_cam, world)
	seat_ctrl.local_peer_id = 42
	chunk_guest.controller = seat_ctrl
	chunk_guest.warband = lent_copy
	chunk_guest.world = null
	# Ownership arrives before warband has `late_id`: guest cannot spawn yet.
	chunk_guest.receive_ownership({42: late_id}, {42: "LateBuddy"}, {42: Vector3(4.0, 0.0, -5.0)})
	check(seat_ctrl.body_for_peer(42) == null,
		"ownership before warband update skips missing roster entry without error")
	# Chunked warband update arrives next and immediately seats the pending peer.
	var wb_frames: Array = chunk_host.pack_chunks("warband", [with_guest_json, 777])
	var all_wb_fit := true
	for frame: Array in wb_frames:
		if not NetLimits.fits(frame):
			all_wb_fit = false
	check(all_wb_fit, "every warband chunk fits inside NetLimits.PAYLOAD")
	for frame: Array in wb_frames:
		chunk_guest.receive_chunk(frame[0], frame[1], frame[2], frame[3], frame[4])
	var seated_body = seat_ctrl.body_for_peer(42)
	check(seated_body != null and seat_ctrl.player_for_peer(42) == late_id
			and lent_copy.gold() == 777,
		"chunked receive_warband seats a peer whose ownership arrived earlier")
	if seated_body != null:
		check(seated_body.spawn_point.distance_to(Vector3(4.0, 0.0, -5.0)) < 0.01,
			"late-seated peer uses cached ownership position")
	chunk_guest.controller = null
	chunk_guest.warband = null
	seat_ctrl.queue_free()
	seat_cam.queue_free()
	chunk_host.queue_free()
	chunk_guest.queue_free()
	big_warband_state.free()
	seat_warband.free()
	lent_copy.free()

	# --- cleanup -----------------------------------------------------------
	flow.active = false
	flow.leave_warband()
	session.leave()
	# Campaign-door assertions queued a real scene change. Let that ticket seat
	# before teardown rather than constructing Hearthstead inside engine shutdown.
	await process_frame
	await process_frame
	if current_scene != null: current_scene.queue_free()
	world.queue_free()
	session.queue_free()
	await process_frame
	await root.get_node("Audio").finish_playback()
	var files = preload("res://scripts/devil_mob_visual.gd").CrowdFiles
	if not files.active.is_empty(): files.take(files.active, "Resource")
	_remove(WARBAND_SAVE)
	_remove(PLAYER_SAVE)
	print("WARBAND_SESSION_WORLD_UNIT_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
