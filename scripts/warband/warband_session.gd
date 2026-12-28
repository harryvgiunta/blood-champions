class_name WarbandSession
extends Node
## The socket of a warband battle: one ENet peer, the host as the authority, and
## the bodies of `PossessionController` as the replicated state.
##
## A reliable map assigns one persistent character to each connected human.
## Inputs identify the sender's character; 20 Hz poses never assign ownership.
## Campaign books and run receipts are authoritative. Guests only predict their
## own locomotion and render combat outcomes chosen on the host.

const NetLimits = preload("res://scripts/net_limits.gd")
const Elements = preload("res://scripts/elements.gd")
const NetReplication = preload("res://scripts/net_replication.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const GearStats = preload("res://scripts/roguelite/gear_stats.gd")
const WarbandState = preload("res://scripts/warband/warband_state.gd")
const ArrowScript = preload("res://scripts/arrow.gd")
const ThrownScript = preload("res://scripts/thrown_weapon.gd")
const TrainingDummy = preload("res://scripts/warband/training_dummy.gd")
const Perf = preload("res://scripts/perf_probe.gd")
const Sounds = preload("res://scripts/audio/sfx.gd")
const SkillFeedback = preload("res://scripts/skills/skill_feedback.gd")
const ArmoryWire = preload("res://scripts/warband/armory_session.gd")
const EnemyAbilityVfx = preload("res://scripts/vfx/enemy_ability_vfx.gd")
const CombatReceipts = preload("res://scripts/warband/combat_receipts.gd")
const DamageNumbers = preload("res://scripts/damage_numbers.gd")
const BloodFx = preload("res://scripts/blood_fx.gd")
const BladeTrail = preload("res://scripts/blade_trail.gd")
const HitFeedback = preload("res://scripts/vfx/hit_feedback.gd")
const CombatScript = preload("res://scripts/combat.gd")
const ProcFx = preload("res://scripts/roguelite/proc_fx.gd")

## Every stream below is keyed on the **physics tick**, one per frame at 60 Hz,
## and every rate is an exact divisor of that clock: 3 ticks is 20 Hz, 4 is 15,
## 12 is 5, 15 is 4, 30 is 2. Nothing is counted in rendered frames and nothing is
## banked, so a 144 Hz client and a 21 fps host send on the same ticks forever -
## and the tick a packet is labelled with is always the step that produced the
## pose inside it.
const SNAPSHOT_TICKS := 3
## The world's mobs. 15 Hz is enough for a replica that interpolates between two
## poses, and a fourth of the body rate keeps the datagrams from doubling.
const MOB_SEND_TICKS := 4
## Measure mob visibility from each guest's own character. A distant guest
## should not receive snapshots for enemies only the host can see.
const MOB_REACH_METRES := 70.0
## How far past the reach a body already in a peer's stream stays in it. Without
## a band the mob standing on the boundary flaps in and out of the stream as a
## player walks, and every flap is a body that vanishes from a screen.
const MOB_RELEASE_METRES := 92.0
## How often the mob stream repeats an unchanged body anyway: one second of ticks,
## so a lost delta cannot freeze a mob for good.
const MOB_REFRESH_TICKS := 60
## Loot is a one-shot announcement, so it is polled slowly; a missile's visual
## start must look immediate, so it is polled every third tick.
const LOOT_SEND_TICKS := 12
const MISSILE_SEND_TICKS := 3
## The number of physics ticks in a second: the clock every stride in this file
## divides. It is the netcode primitive's figure, not a second copy of it.
const TICK_HZ := NetReplication.WIRE_TICK_HZ
## The group every wilderness mob joins; a late spawn must be a replica too.
const WILD_MOB_GROUP := "wild_mobs"
## How many payload keys the client remembers. An announcement is rare, and the
## book is capped so a long campaign cannot grow it forever.
const DELIVERY_BOOK_CAP := 512
## ENet slots. A field is three bodies, so a peer past the third watches rather
## than rides: the slots stay eight because a spectator costs nothing.
const MAX_CLIENTS := 8
## The longest the host lets warband changes pile up before the next copy goes
## out. The first change after a quiet spell leaves on the next tick, so a TAB a
## guest asked for is back on its screen within a round trip.
const MIRROR_TICKS := 15
## ENet peer timeouts raised above the default 5 s floor once connected so a
## guest compiling shaders or constructing `WarbandWorld` synchronously on its
## main thread is not dropped before it can send `field_ready`.
const PEER_TIMEOUT_LIMIT := 32
const PEER_TIMEOUT_MIN_MS := 30000
const PEER_TIMEOUT_MAX_MS := 60000
## Maximum raw byte slice in a single reliable chunk RPC so each wire datagram
## stays safely below `NetLimits.MTU` (1200 bytes, under IPv6/Tailscale 1280-byte
## links) and avoids ENet fragmentation blackholes.
const CHUNK_BYTES := 900
## Upper bound on reassembled reliable payloads to prevent unbounded buffering.
const MAX_CHUNK_BYTES := 1024 * 1024
## How often an unseated guest retries `field_ready` if its body has not arrived
## yet (e.g. if the host was mid-reload when the first call landed).
const FIELD_READY_RETRY_MS := 1500
const FIELD_READY_MAX_RETRIES := 5
## Wire protocol version verified on `announce`. Bump whenever an RPC signature
## or wire layout changes so mismatched clients receive a clear error message.
const PROTOCOL_VERSION := 5
## The guest renders host rolls locally. A matching body field count alone
## says nothing about which bonuses it can describe or apply.
static var _wire_schema := hash([Body.BODY_WIRE_KEYS, GearStats.STATS])
## Explicit ENet transfer channels to eliminate Head-of-Line blocking across
## unrelated traffic classes:
##   0 = lifecycle, ownership, chunks, inventory, revives, run state
##   1 = combat receipts, mob deaths/leaves, projectile terminations
##   2 = time-critical enemy spell/boss/elite telegraphs
##   3 = cosmetic VFX, special/ordinary missile launches
##   4 = unreliable high-frequency pose/mob/course/proc/sound/heartbeat streams
const CH_LIFECYCLE := 0
const CH_COMBAT := 1
const CH_TELEGRAPH := 2
const CH_FX := 3
const CH_STREAM := 4
## Host heartbeat stride (2 Hz) and client stall detection threshold.
const HEARTBEAT_TICKS := 30
const LINK_STALL_SECONDS := 4.0

## Every stream and the stride it fires on, by name - the cadence contract in one
## place. Each stride divides `TICK_HZ` exactly, or a rate stops being the rate it
## says it is (a 7-tick stride is 8.57 Hz, and the second it lands on slides). The
## unit regression reads this: the cadence is only exact because every figure here
## is a divisor of the clock.
const CADENCE := {
	"snapshot": SNAPSHOT_TICKS,
	"mob": MOB_SEND_TICKS,
	"missile": MISSILE_SEND_TICKS,
	"loot": LOOT_SEND_TICKS,
	"mirror": MIRROR_TICKS,
}

signal role_changed(role: String)
signal peer_joined(peer_id: int)
signal peer_left(peer_id: int)
## A gear change this guest asked the host for was refused; nothing moved, and
## `message` is the host's own words ("Aldous is not with the party.").
signal gear_refused(message: String)
## The host's campaign reached this guest: `{warband, gold, bodies, focus,
## layout}`. Sent once when the guest announces itself and again whenever the
## host's world opens anew (a checkpoint reload, the host's LOAD row).
signal campaign_received(payload: Dictionary)
## The socket closed under this peer for a reason it did not choose: the words
## are what a player is told ("The host left.", "Could not join.").
signal session_ended(reason: String)

var controller: PossessionController
var warband: WarbandState

var _role := "offline"
var _player_name := ""
## peer_id -> player name, mirrored from the host with every ownership map.
var _names: Dictionary = {}
# Host-only. The reliable ownership map publishes names and seats, not reconnect identities.
var _identities: Dictionary = {}
## The host's fielded peer -> player record map, retained across scene reloads.
var _players: Dictionary = {}
var _peer: ENetMultiplayerPeer
var _signals_wired := false
var armory_wire := ArmoryWire.new()
## The simulation tick this peer last beat on: one heartbeat per tick, whoever
## calls it, so a scene that also drives the session cannot double-send.
var _beat_tick := -1
## The high-frequency downlink: every pose this host sends, held for the simulated
## link when one was asked for (`NetReplication.requested_link`). Control traffic
## - ownership, the campaign, loot, gear - never comes through here: a delayed
## handshake is a broken handshake, not a slow one.
var _link = NetReplication.LagQueue.new()
## The host may be out of earshot. Bound the wire independently of the
## host's listener and of each guest's final distance/voice budget.
var _field_sound_budget := Sounds.Chorus.new(6, 120)

## Send one high-frequency stream, through the simulated link when one is
## configured. `peer_id` 0 is the whole party.
##
## `lossy` mirrors the channel the packet really travels on: the pose streams are
## `unreliable` and may be thrown away by a bad link, while a death, a leave or an
## intent is `reliable` and must never be - a harness that dropped those would be
## failing the game, not measuring it.
##
## A link outlives the peer it was carrying: a packet still held when a guest
## leaves must be dropped, not sent into a socket that no longer names it, or a
## session's last second is a page of `unknown peer ID`. The guard is inside the
## deferred call for that reason, and an ordinary link never builds one.
func _stream(send: Callable, peer_id: int = 0, lossy: bool = false, channel: int = CH_STREAM) -> void:
	if not _link.active():
		send.call()
		return
	var guarded := func():
		if not _has_peers():
			return
		if peer_id != 0 and not multiplayer.get_peers().has(peer_id):
			return
		send.call()
	_link.defer(guarded, lossy, peer_id, channel)
## Campaign guests share the host's save. Arena bouts use independent saves.
var shared_warband := false
## Optional room password (empty = open) and host join-lock toggle.
var room_password := ""
var allow_joins := true
## The socket survives a campaign reload; the controller's tick and floor counter do not.
var _world_generation := 0
## Host only: guests whose world is ready for their character.
var _fielded: Dictionary = {}
## Client only: last ownership positions received, so a subsequent warband sync
## can seat any peer whose roster record arrived late.
var _last_positions: Dictionary = {}
## Client only: whether `report_fielded()` was called for the current world and
## when to retry if the host has not explicitly acknowledged this generation.
var _field_reported := false
var _field_acked_generation := -1
var _field_retry_msec := 0
var _field_retries := 0
## Client only: last packet timestamp from host for degraded-link detection, plus
## explicit rejection reason if the host refused or kicked us.
var _last_host_rx_msec := 0
var _reject_reason := ""
## Host-side peers currently completing graceful ENet `peer_disconnect_later()`
## after a rejection or kick, excluded from broadcasts so ENet never sends to a
## DISCONNECTING peer (`max channels: 0`).
var _closing_peers: Dictionary = {}
## Reliable chunk framing sequence (host) and reassembly inbox (client).
var _chunk_seq := 0
var _chunk_inbox: Dictionary = {}
var _mirror_dirty := false
var _purse_dirty := false
## The tick the last campaign copy went out on (`MIRROR_TICKS` since then).
var _mirror_tick := -10 ** 9

# --- the world beyond the bodies -------------------------------------------
#
# The campaign is one world: the mobs, the loot on the ground and the missiles
# in flight are the host's alone. The guest is told about them on the same peer,
# never allowed to run a mob's brain, and never trusted with a hit.
## The `WarbandWorld` this session replicates, or null between worlds.
var world: Node3D
## Pickup/projectile instance ids the host has already announced.
var _sent_loot: Dictionary = {}
var _sent_missiles: Dictionary = {}
## Mob names whose final (dead) state was already sent, per peer. A living guard
## is sent every tick; a corpse is sent exactly once to each guest that was
## being told about it, so a replica can fall.
var _dead_sent: Dictionary = {}
## The last state sent for each mob, so a calm body is not re-sent 15 times a
## second. Bounded by the mob count and cleared with the scene, as the one book a
## peer with no entry of its own reads (`changed_mob_entries`).
var _mob_sent: Dictionary = {}
## Host only, per peer: the mob names that peer is being told about right now.
## A body leaving this set is named once so the guest can put its copy down
## without waiting out a timeout.
var _mob_live: Dictionary = {}
## Host only, per peer: that peer's own copy of `_mob_sent`. A shared book is
## wrong once each guest is told about a different ground - a body near the
## host's body would look "already sent" to the guest that was never sent it.
var _mob_sent_by_peer: Dictionary = {}
## Guard name -> guard for the stream tick being applied. A hall holds three
## hundred bodies, and the state batch names them one at a time.
var _guards_by_name: Dictionary = {}
var _corpses_by_name: Dictionary = {}
var _guards_stamp := -1
var _corpses_stamp := -1
## The last campaign copy sent, text and purse, so an unchanged one is skipped.
var _mirror_sent := false
var _mirror_text := ""
var _mirror_gold := -1
## Payload keys a client already spawned, so a repeated announcement is a no-op.
var _delivered_loot: Dictionary = {}
var _delivered_arrows: Dictionary = {}
var _throw_mirrors := {} # Host instance ID -> cosmetic blade, flying or at rest.
var _ended_throws := {} # Bounded tombstones: reliable ends can overtake lossy births.
## Host launch order and guest deduplication (local launches bypass playout).
var _shaft_seq := 0
var _shaft_launches := NetReplication.ReceiptWindow.new()
## Positive keys are special launch serials; negative keys are ordinary host
## instance IDs. No coordinate matching, even for two identical launch lines.
var _shaft_mirrors: Dictionary = {}
var _homing_shafts: Dictionary = {} # host: only curves needing course samples
var _retained_embeds: Dictionary = {} # host: live Arrow -> its terminal packet
var _delivered_embeds: Dictionary = {} # sparse terminal receipts outlive their mirrors
var _shaft_contacts: Dictionary = {} # shaft/contact pairs, bounded like retained receipts
var _pending_signs: Array[Dictionary] = []
var _pending_ends: Dictionary = {} # shaft serial -> known terminal tick
## Only this guest predicts: (release sequence, nock index) for arrows, sequence for throws.
var _predicted_arrows: Dictionary = {}
var _predicted_throws: Dictionary = {}
var _world_watch := false

## Bind scene ownership and replication. The controller handles input RPCs.
func setup(possession_controller: PossessionController, warband_node: WarbandState) -> void:
	controller = possession_controller
	warband = warband_node
	if controller == null:
		push_error("WarbandSession needs a PossessionController")
		return
	controller.sync.field_token = _pose_field
	if not controller.shot_rejected.is_connected(_on_shot_rejected):
		controller.shot_rejected.connect(_on_shot_rejected)
	var asked := NetReplication.requested_link()
	_link.configure(asked.x, asked.y, asked.z, NetReplication.requested_burst())
	# A world opened under a socket that already has a guest on it keeps the
	# rewind history from its first frame, not from the next connection.
	controller.lag_tracking = _role == "host" and peer_count() > 1
	_sync_receipt_mode()
	if warband != null and not warband.changed.is_connected(_on_warband_changed):
		warband.changed.connect(_on_warband_changed)
	var purse := get_node_or_null("/root/PlayerState")
	if purse != null and purse.has_signal("changed") \
			and not purse.changed.is_connected(_on_purse_changed):
		purse.changed.connect(_on_purse_changed)

## The scene that fielded the bodies is going away while the socket stays open:
## a checkpoint reload, the host's LOAD row, a guest following the host into its
## new world. Nothing on the wire may touch a body that is about to be freed, and
## each connected player gets their own character in the next scene.
func detach_scene() -> void:
	if _role == "host":
		_world_generation += 1
	controller = null
	_detach_world()
	_fielded.clear()
	_last_positions.clear()
	_field_reported = false
	_field_acked_generation = -1
	_field_retry_msec = 0
	_field_retries = 0
	# A new scene's mobs are new bodies: the delta book and the one-shot books
	# belong to the wood that is going away.
	_mob_sent.clear()
	_dead_sent.clear()
	_sent_loot.clear()

## "offline", "host" or "client".
func role() -> String:
	return _role

## Connected peer IDs, including the local peer, in ascending order.
func connected_peers() -> Array[int]:
	var out: Array[int] = []
	if _peer == null or multiplayer == null:
		return out
	if _peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return out
	var self_id := multiplayer.get_unique_id()
	if self_id <= 0:
		return out
	out.append(self_id)
	for peer_id in multiplayer.get_peers():
		var pid := int(peer_id)
		if not _closing_peers.has(pid):
			out.append(pid)
	out.sort()
	return out

func peer_count() -> int:
	return connected_peers().size()

func player_name() -> String:
	return _player_name

func name_of(peer_id: int) -> String:
	return str(_names.get(peer_id, ""))

func ownership() -> Dictionary:
	return _players.duplicate()

# --- opening and closing ---------------------------------------------------

func host(port: int, host_name: String, password: String = "") -> bool:
	if controller == null:
		return false
	if _role != "offline":
		leave()
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(port, MAX_CLIENTS) != OK:
		return false
	multiplayer.multiplayer_peer = peer
	_peer = peer
	_player_name = host_name.strip_edges()
	room_password = password.strip_edges()
	allow_joins = true
	_names = {1: _player_name}
	_players = {1: controller.player_for_peer(1)}
	_beat_tick = -1
	controller.local_peer_id = 1
	_role = "host"
	_wire_signals()
	_log_net("host_open", {"port": port, "name": _player_name, "protected": not room_password.is_empty()})
	role_changed.emit(_role)
	return true

## Open the socket to a host. The scene is not needed for this: a campaign guest
## connects from the title, is sent the host's warband, and only then opens the
## world that fields it (`setup` binds the controller when it exists).
func join(address: String, port: int, guest_name: String, password: String = "") -> bool:
	if _role != "offline":
		leave()
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(address.strip_edges(), port) != OK:
		return false
	multiplayer.multiplayer_peer = peer
	_peer = peer
	_player_name = guest_name.strip_edges()
	room_password = password.strip_edges()
	_names = {}
	_players.clear()
	_beat_tick = -1
	_role = "client"
	# The world scene, when it fielded the bodies, already handed this session
	# its mobs; a guest never runs their AI, so they become replicas now.
	_mark_world_replicas()
	_wire_signals()
	_log_net("client_join", {"address": address.strip_edges(), "port": port, "name": _player_name})
	role_changed.emit(_role)
	return true

## Same R handler for both roles. The room owns the offline path.
func armory_use(actor, service: String, slot: String) -> bool:
	return armory_wire.use(self, actor, service, slot)

## Give the body back and drop the socket. Safe to call in any role.
func leave() -> void:
	var was := _role
	_role = "offline"
	for peer_id: int in _players:
		if was == "client" or peer_id != 1:
			_remove_peer(peer_id)
	_teardown()
	_players.clear()
	if was != "offline":
		role_changed.emit(_role)

## Link health metrics for HUD/F12 overlay (reads ENetPacketPeer directly).
func link_silent_seconds() -> float:
	if _role != "client" or _last_host_rx_msec <= 0:
		return 0.0
	return maxf(0.0, float(Time.get_ticks_msec() - _last_host_rx_msec) * 0.001)

func link_stalled() -> bool:
	return _role == "client" and _has_peers() and link_silent_seconds() >= LINK_STALL_SECONDS

func link_stats(peer_id: int = 1) -> Dictionary:
	var out := {"rtt_ms": 0.0, "jitter_ms": 0.0, "loss_pct": 0.0,
		"stalled": link_stalled(), "silent_s": link_silent_seconds()}
	if _peer == null or _role == "offline":
		return out
	var target := peer_id if _role == "host" else 1
	if _role == "host":
		if target <= 1:
			target = 0
			for pid in connected_peers():
				if pid > 1:
					target = pid
					break
		if target <= 1 or not multiplayer.get_peers().has(target):
			return out
	elif _peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return out
	var packet_peer := _peer.get_peer(target)
	if packet_peer != null:
		out["rtt_ms"] = packet_peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)
		out["jitter_ms"] = packet_peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME_VARIANCE)
		# ENet stores packet loss as fixed-point out of 65536 (ENET_PEER_PACKET_LOSS_SCALE).
		out["loss_pct"] = packet_peer.get_statistic(ENetPacketPeer.PEER_PACKET_LOSS) * 100.0 / 65536.0
	if _link.active():
		out["rtt_ms"] += _link.lag * 2000.0
		out["jitter_ms"] += _link.jitter * 1000.0
		out["loss_pct"] = maxf(float(out["loss_pct"]), _link.drop * 100.0)
	return out


## Per-guest telemetry rows for the host pause menu (name, RTT, loss, kick handle).
func peer_stats_list() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if _role != "host" or _peer == null:
		return rows
	for pid in connected_peers():
		if pid <= 1:
			continue
		var stats := link_stats(pid)
		rows.append({
			"peer_id": pid,
			"name": name_of(pid),
			"rtt_ms": float(stats.rtt_ms),
			"loss_pct": float(stats.loss_pct),
		})
	return rows

func _note_host_rx() -> void:
	if _role == "client":
		_last_host_rx_msec = Time.get_ticks_msec()

func _disconnect_peer_deferred(peer_id: int) -> void:
	if _role != "host" or _peer == null or peer_id <= 1 or not multiplayer.get_peers().has(peer_id):
		return
	var packet_peer := _peer.get_peer(peer_id)
	if packet_peer != null:
		packet_peer.peer_disconnect_later()
	# Safety net: if a rejected/kicked peer never ACKs ENet's graceful DISCONNECT
	# (e.g. crashed or vanished), force-clear the slot after 6.0s — long enough for
	# ENet reliable retransmission of receive_reject under WAN burst packet loss.
	if is_inside_tree():
		var captured := _peer
		get_tree().create_timer(6.0).timeout.connect(func() -> void:
			if is_instance_valid(self) and _role == "host" and _peer == captured \
					and _peer != null and multiplayer.get_peers().has(peer_id):
				_peer.disconnect_peer(peer_id, true))


func _reject_and_close(peer_id: int, reason: String) -> void:
	_closing_peers[peer_id] = true
	_fielded.erase(peer_id)
	receive_reject.rpc_id(peer_id, reason)
	call_deferred("_disconnect_peer_deferred", peer_id)


## Host-side kick: send an explicit reason and close the peer cleanly.
func kick_peer(peer_id: int, reason: String = "Removed from the party by the host.") -> bool:
	if _role != "host" or peer_id <= 1 or _peer == null or not multiplayer.get_peers().has(peer_id):
		return false
	_log_net("host_kick", {"peer": peer_id, "reason": reason}, true)
	_reject_and_close(peer_id, reason)
	return true

## Host -> rejected guest: clear reason why the connection was refused or closed.
@rpc("authority", "call_remote", "reliable", 0)
func receive_reject(reason: String) -> void:
	if _role != "client":
		return
	var msg := reason.strip_edges()
	if msg.is_empty():
		msg = "Connection rejected by host."
	_reject_reason = msg
	_log_net("client_rejected", {"reason": msg}, true)
	# Allow ENet's graceful DISCONNECT / DISCONNECT_ACK handshake (sent right
	# after this RPC by the host) to finish cleanly in 1 RTT so the host frees
	# the peer immediately. Arm a 1.0s fallback in case the disconnect drops.
	if is_inside_tree():
		var captured := _peer
		get_tree().create_timer(1.0).timeout.connect(func() -> void:
			if is_instance_valid(self) and _role == "client" and _peer == captured:
				_end(msg))
	else:
		_end(msg)

## Guest handshake: verify protocol/schema/password, then send campaign & ownership.
@rpc("any_peer", "call_remote", "reliable", 0)
func announce(guest_name: String, guest_id: String, protocol: int = 0,
		schema: int = 0, password: String = "") -> void:
	if _role != "host":
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender <= 1 or _names.has(sender) or _closing_peers.has(sender):
		return
	if protocol != PROTOCOL_VERSION or schema != _wire_schema:
		_log_net("host_reject_version", {"peer": sender, "protocol": protocol,
			"expected_protocol": PROTOCOL_VERSION, "schema": schema,
			"expected_schema": _wire_schema}, true)
		_reject_and_close(sender, "Version mismatch. Update both games to the same Blood Champions build.")
		return
	if not allow_joins:
		_log_net("host_reject_closed", {"peer": sender}, true)
		_reject_and_close(sender, "This game is currently set to Solo / closed to joins.")
		return
	if not room_password.is_empty() and password != room_password:
		_log_net("host_reject_password", {"peer": sender}, true)
		_reject_and_close(sender, "Incorrect room password.")
		return
	if guest_id.length() != 64 or not guest_id.is_valid_hex_number():
		_log_net("host_reject_malformed", {"peer": sender}, true)
		_reject_and_close(sender, "Invalid player handshake.")
		return
	_identities[sender] = guest_id.sha256_text()
	_names[sender] = guest_name.strip_edges().left(64)
	if str(_names[sender]).is_empty():
		_names[sender] = "Guest"
	_log_net("host_announce", {"peer": sender, "name": _names[sender],
		"shared": shared_warband, "controller_ready": controller != null})
	if shared_warband and controller != null:
		_send_campaign(campaign_payload(), sender)
	_broadcast_ownership()

## Host -> everyone: the occupancy map plus the names that go with it.
@rpc("authority", "call_remote", "reliable", 0)
func receive_ownership(assignments: Dictionary, names: Dictionary, positions: Dictionary) -> void:
	_note_host_rx()
	_names = names.duplicate()
	_players = assignments
	_last_positions = positions.duplicate()
	_sync_players(positions)

## Host -> joining guest: confirm `field_ready` was accepted for `generation`.
@rpc("authority", "call_remote", "reliable", 0)
func receive_field_ack(generation: int) -> void:
	_note_host_rx()
	if _role != "client":
		return
	if generation >= _world_generation:
		_field_acked_generation = generation
		_field_reported = false

## A ready world can receive reliable character and run receipts in order.
@rpc("any_peer", "call_remote", "reliable", 0)
func field_ready(generation: int) -> void:
	if _role != "host" or controller == null or generation != _world_generation:
		return
	var sender := multiplayer.get_remote_sender_id()
	if not _names.has(sender) or not multiplayer.get_peers().has(sender):
		return
	# One announcement per join: a client that repeats it (a retry, a modified
	# build) must not be able to re-announce every corpse and drop on every peer's
	# channel at will. A guest whose world genuinely rebuilt says so through
	# `receive_campaign`, which is the host's own call.
	if _fielded.has(sender):
		receive_field_ack.rpc_id(sender, _world_generation)
		return
	_fielded[sender] = true
	var player_id := int(_players.get(sender, -1))
	if player_id <= 0:
		player_id = warband.enlist_player(name_of(sender), _players.values(), _identities[sender])
		_players[sender] = player_id
	_log_net("host_field_ready", {"peer": sender, "player_id": player_id, "name": name_of(sender)})
	_spawn_peer(sender, player_id)
	var seated_body := controller.body_for_peer(sender)
	if is_instance_valid(seated_body):
		seated_body.floor_pending = false
	if shared_warband:
		_push_warband(true)
	var director = world.get("roguelite") if is_instance_valid(world) else null
	if director != null:
		director.peer_field_ready(sender)
	# The director may have moved the joining player hundreds of metres to an
	# island. Publish that position before the guest can issue its first input.
	_broadcast_ownership()
	receive_field_ack.rpc_id(sender, _world_generation)
	if director != null:
		director.handle_request(sender, {"t": "sync"})
	armory_wire.field_ready(self, sender)
	_mirror_dirty = true
	# Only reset and replay world corpses/drops for the JOINING peer — never
	# clear other connected peers' death/loot books or re-broadcast to them!
	_dead_sent.erase(sender)
	_send_loot_to(sender)
	_send_corpses_to(sender)
	_send_retained_embeds(sender)


func _send_retained_embeds(peer_id: int) -> void:
	for shaft: ArrowScript in _retained_embeds:
		if not shaft.is_queued_for_deletion() and shaft.age < ArrowScript.STUCK_LIFETIME:
			var event: Dictionary = _retained_embeds[shaft].duplicate()
			event.tick = controller.sim_tick()
			event.left = ArrowScript.STUCK_LIFETIME - shaft.age
			send_roguelite_to(peer_id, event)


## Host -> one guest (or every guest if peer_id <= 0): every body still holding something.
func _send_corpses_to(peer_id: int = 0) -> void:
	if _role != "host" or world == null or not _has_peers():
		return
	var vacuum = world.get("loot")
	if vacuum == null or not vacuum.has_method("corpse_ids"):
		return
	for corpse_id in vacuum.call("corpse_ids"):
		report_corpse(int(corpse_id), peer_id)

func _send_corpses() -> void:
	_send_corpses_to(0)

## Host -> one late-joining guest: every open pickup already on the ground.
func _send_loot_to(peer_id: int) -> void:
	if _role != "host" or world == null or peer_id <= 1 or not _has_peers():
		return
	var pickups: Variant = world.get("pickups")
	if not pickups is Array:
		return
	for pickup in pickups:
		if not is_instance_valid(pickup) or not pickup is Node3D or bool(pickup.get("collected")):
			continue
		var item_id := str(pickup.get("item_id"))
		if item_id.is_empty():
			continue
		var key: int = (pickup as Node).get_instance_id()
		_sent_loot[key] = true
		receive_loot.rpc_id(peer_id, item_id, (pickup as Node3D).global_position,
			key, pickup.label_text(), pickup.pickup_kind, pickup.rarity)

## The guest's half of `field_ready`.
func report_fielded() -> void:
	if _role != "client":
		return
	_field_reported = true
	_field_acked_generation = -1
	_field_retries = 0
	_field_retry_msec = Time.get_ticks_msec() + FIELD_READY_RETRY_MS
	if _has_peers():
		_log_net("client_field_ready_sent", {"peer": multiplayer.get_unique_id(), "gen": _world_generation})
		field_ready.rpc_id(1, _world_generation)

## Host -> one guest (or every guest): the campaign it is about to play.
@rpc("authority", "call_remote", "reliable", 0)
func receive_campaign(payload: Dictionary) -> void:
	_note_host_rx()
	if _role != "client" or payload.generation < _world_generation:
		return
	_world_generation = payload.generation
	_field_acked_generation = -1
	_log_net("client_campaign_received", {
		"players": payload.get("players", {}).size() if payload.get("players") is Dictionary else 0,
		"warband_bytes": str(payload.get("warband", "")).length(),
	})
	campaign_received.emit(payload)

## Host -> every guest: the warband as it stands now. A guest's lent copy is
## replaced whole, and a body whose kit moved is re-dressed from it.
@rpc("authority", "call_remote", "reliable", 0)
func receive_warband(text: String, gold_amount: int, gear_tick: int = -1) -> void:
	_note_host_rx()
	var target: WarbandState = warband if warband != null else get_node_or_null("/root/Warband")
	if _role != "client" or target == null or not target.lent:
		return
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		return
	var worn := _worn_signatures(target)
	target.lend(parsed, gold_amount)
	_redress(target, worn, gear_tick)
	if controller != null and not _players.is_empty():
		_sync_players(_last_positions)

## Reliable chunked carrier for campaign/warband/roguelite payloads that exceed
## `NetLimits.PAYLOAD`. Rides the same reliable channel 0 as the direct RPCs so
## delivery stays strictly ordered with `receive_ownership`.
@rpc("authority", "call_remote", "reliable", 0)
func receive_chunk(kind: String, seq: int, index: int, total: int, part: PackedByteArray) -> void:
	_note_host_rx()
	if _role != "client" or total <= 0 or index < 0 or index >= total:
		return
	if part.is_empty() or part.size() > CHUNK_BYTES \
			or total > ceili(float(MAX_CHUNK_BYTES) / float(CHUNK_BYTES)) + 2:
		return
	if not _chunk_inbox.has(seq):
		if _chunk_inbox.size() >= 32:
			_chunk_inbox.clear()
		var fresh: Array = []
		fresh.resize(total)
		_chunk_inbox[seq] = {"kind": kind, "total": total, "received": 0, "parts": fresh, "bytes": 0}
	var entry: Dictionary = _chunk_inbox[seq]
	if str(entry.kind) != kind or int(entry.total) != total:
		_chunk_inbox.erase(seq)
		return
	var slots: Array = entry.parts
	if slots[index] is PackedByteArray and not (slots[index] as PackedByteArray).is_empty():
		return
	entry.bytes = int(entry.bytes) + part.size()
	if int(entry.bytes) > MAX_CHUNK_BYTES:
		_chunk_inbox.erase(seq)
		return
	slots[index] = part
	entry.received = int(entry.received) + 1
	if int(entry.received) < total:
		return
	_chunk_inbox.erase(seq)
	var combined := PackedByteArray()
	for slice in slots:
		if slice is PackedByteArray:
			combined.append_array(slice)
	var raw := combined.decompress_dynamic(MAX_CHUNK_BYTES, FileAccess.COMPRESSION_DEFLATE)
	if raw.is_empty():
		_log_net("chunk_decompress_failed", {"kind": kind, "seq": seq, "bytes": combined.size()}, true)
		return
	_log_net("chunk_received", {"kind": kind, "seq": seq, "chunks": total,
		"packed_bytes": combined.size(), "raw_bytes": raw.size()})
	var decoded: Variant = bytes_to_var(raw)
	_dispatch_chunk(kind, decoded)

func _dispatch_chunk(kind: String, decoded: Variant) -> void:
	match kind:
		"campaign":
			if decoded is Dictionary:
				receive_campaign(decoded)
		"warband":
			if decoded is Array and (decoded as Array).size() >= 2:
				var gear_tick := int(decoded[2]) if (decoded as Array).size() >= 3 else -1
				receive_warband(str(decoded[0]), int(decoded[1]), gear_tick)
		"roguelite", "telegraph", "fx":
			if decoded is Dictionary:
				receive_roguelite(decoded)

## Pack a large reliable payload into DEFLATE-compressed `receive_chunk` frames
## that each satisfy `NetLimits.fits(...)`.
func pack_chunks(kind: String, payload: Variant) -> Array:
	var raw := var_to_bytes(payload)
	var packed := raw.compress(FileAccess.COMPRESSION_DEFLATE)
	if packed.is_empty():
		return []
	_chunk_seq += 1
	var seq := _chunk_seq
	var total := maxi(1, ceili(float(packed.size()) / float(CHUNK_BYTES)))
	var frames: Array = []
	for index in total:
		var start := index * CHUNK_BYTES
		var stop := mini(packed.size(), start + CHUNK_BYTES)
		frames.append([kind, seq, index, total, packed.slice(start, stop)])
	return frames

func _send_chunked(kind: String, payload: Variant, peer_id: int = 0) -> void:
	var frames := pack_chunks(kind, payload)
	if frames.is_empty():
		return
	var packed_bytes := 0
	for frame: Array in frames:
		packed_bytes += (frame[4] as PackedByteArray).size()
	_log_net("chunk_send", {"kind": kind, "seq": frames[0][1], "chunks": frames.size(),
		"packed_bytes": packed_bytes, "peer": peer_id})
	for frame: Array in frames:
		if peer_id > 0:
			receive_chunk.rpc_id(peer_id, frame[0], frame[1], frame[2], frame[3], frame[4])
		else:
			receive_chunk.rpc(frame[0], frame[1], frame[2], frame[3], frame[4])

func _send_campaign(payload: Dictionary, peer_id: int = 0) -> void:
	if NetLimits.fits([payload]):
		if peer_id > 0:
			receive_campaign.rpc_id(peer_id, payload)
		else:
			receive_campaign.rpc(payload)
		return
	_send_chunked("campaign", payload, peer_id)

func _send_warband(text: String, gold_amount: int, peer_id: int = 0) -> void:
	var gear_tick := (int(controller.sim_tick()) + 1) if controller != null else -1
	if NetLimits.fits([text, gold_amount, gear_tick]):
		if peer_id > 0:
			receive_warband.rpc_id(peer_id, text, gold_amount, gear_tick)
		else:
			receive_warband.rpc(text, gold_amount, gear_tick)
		return
	_send_chunked("warband", [text, gold_amount, gear_tick], peer_id)

func _send_roguelite(event: Dictionary, peer_id: int) -> void:
	var kind := str(event.get("t", ""))
	if kind == "proc_motion":
		_stream(func(): receive_proc_motion.rpc_id(peer_id, event), peer_id, true, CH_STREAM)
		return
	if kind in ["elite_rite", "infernal", "trial_blast", "sonar_echo", "boss_tell"]:
		_stream(func():
			if NetLimits.fits([event]):
				receive_telegraph.rpc_id(peer_id, event)
			else:
				_send_chunked("telegraph", event, peer_id), peer_id, false, CH_TELEGRAPH)
		return
	if kind in ["sign_fx", "shaft_fx", "staff_fx", "gaze_trail"]:
		_stream(func():
			if NetLimits.fits([event]):
				receive_fx.rpc_id(peer_id, event)
			else:
				_send_chunked("fx", event, peer_id), peer_id, false, CH_FX)
		return
	# Ch 0 lifecycle control traffic stays ordered directly with receive_warband,
	# receive_ownership, receive_loot and receive_corpse on ENet Ch 0.
	if NetLimits.fits([event]):
		receive_roguelite.rpc_id(peer_id, event)
	else:
		_send_chunked("roguelite", event, peer_id)

## Host -> every guest: the host's purse, when it moved and the books did not.
@rpc("authority", "call_remote", "reliable", 0)
func receive_purse(gold_amount: int) -> void:
	_note_host_rx()
	if _role != "client":
		return
	var target: WarbandState = warband if warband != null else get_node_or_null("/root/Warband")
	if target == null or not target.lent:
		return
	target.lend_purse(gold_amount)

## Host -> every guest: one piece the warband booked, so a guest's looted list is
## the same list. The booking itself stays on the host (`WarbandLoot.booked`).
func announce_booked(item_id: String, collector_peer: int, display_name: String) -> void:
	if _role != "host" or not shared_warband or not _has_peers():
		return
	if item_id.is_empty():
		return
	var who := name_of(int(collector_peer))
	if who.is_empty():
		who = "the host" if int(collector_peer) == 1 else "another player"
	receive_booked.rpc(item_id, collector_peer, who, display_name)

## Replicate a pickup to each guest with the collecting player's name.
@rpc("authority", "call_remote", "reliable", 0)
func receive_booked(item_id: String, collector_peer: int, collector_name: String, display_name: String) -> void:
	_note_host_rx()
	if _role != "client" or world == null:
		return
	if not world.has_method("note_booked"):
		return
	var mine := multiplayer != null and multiplayer.get_unique_id() == collector_peer
	world.call("note_booked", item_id, "" if mine else collector_name, display_name)

func send_interaction_reply(peer: int, event: Dictionary) -> void:
	if is_fielded_guest(peer):
		receive_interaction_reply.rpc_id(peer, event)

@rpc("authority", "call_remote", "reliable", 0)
func receive_interaction_reply(event: Dictionary) -> void:
	_note_host_rx()
	if _role == "client" and is_instance_valid(world):
		world.interaction_reply(event)

func send_inventory_action(verb: String, kind: String, key: String, expected: String) -> bool:
	if _role != "client" or not shared_warband or not _has_peers():
		return false
	inventory_request.rpc_id(1, verb, kind, key, expected)
	return true

## The wire never supplies a player, peer, payload, quantity or world position.
@rpc("any_peer", "call_remote", "reliable", 0)
func inventory_request(verb: String, kind: String, key: String, expected: String) -> void:
	if _role != "host" or not shared_warband or world == null:
		return
	var sender := multiplayer.get_remote_sender_id()
	if not _fielded.has(sender):
		return
	var actor := controller.body_for_peer(sender)
	if actor != null and actor.floor_pending:
		receive_gear_refusal.rpc_id(sender, "Wait for the floor to load.")
		return
	var result: Dictionary = world.inventory_for_peer(sender, verb, kind, key, expected)
	if not result.ok:
		receive_gear_refusal.rpc_id(sender, result.get("message", "Item unavailable."))

## Host -> the one guest whose gear change was refused. Nothing moved on the
## host's books, so this line is the whole of the answer.
@rpc("authority", "call_remote", "reliable", 0)
func receive_gear_refusal(message: String) -> void:
	_note_host_rx()
	gear_refused.emit(message)

## The host's world opened anew under a session that stays up: every guest is
## sent the campaign again and rebuilds its own world on it.
func broadcast_campaign() -> void:
	if _role != "host" or not shared_warband or controller == null or not _has_peers():
		return
	_fielded.clear()
	# Old seat numbers belong to the previous roster. Build a fresh assignment
	# so nobody (including the visitor being resolved) excludes a valid id.
	var previous := _players
	_players = {1: controller.player_for_peer(1)}
	for peer_id: int in previous:
		if peer_id != 1:
			_players[peer_id] = warband.enlist_player(name_of(peer_id), _players.values(), _identities[peer_id])
			_spawn_peer(peer_id, _players[peer_id])
			# Keep reloading guests protected until they confirm `field_ready`.
			var guest_body := controller.body_for_peer(peer_id)
			if is_instance_valid(guest_body):
				guest_body.floor_pending = true
	_send_campaign(campaign_payload())

## Initial campaign state, peer-to-character assignments and world layout for a guest.
func campaign_payload() -> Dictionary:
	var layout := {}
	if world != null and world.has_method("guest_layout"):
		world.sync_field_inventories()
		layout = world.call("guest_layout")
	return {
		"generation": _world_generation,
		"warband": JSON.stringify(warband.to_dict()),
		"gold": warband.gold(),
		"players": ownership(),
		"positions": _player_positions(),
		"layout": layout,
	}

# --- snapshots -------------------------------------------------------------

## Host -> everyone. Unreliable: the next snapshot supersedes this one, and the
## entries were already split to fit a single datagram each.
@rpc("authority", "call_remote", "unreliable", 4)
func receive_snapshot(tick: int, entries: Array, field: int) -> void:
	_note_host_rx()
	# This datagram can overtake the reliable door receipt, or arrive late
	# after a wipe. The next 20 Hz sample replaces it on the matching ground.
	if controller == null or field != _pose_field():
		return
	_sync_local_peer()
	# The guest's playout clock: every arrival names a tick of the host's
	# simulation, and the render tick it settles on is what its own actions are
	# judged against.
	controller.ingest_snapshot(tick)
	for entry in entries:
		if typeof(entry) != TYPE_ARRAY:
			continue
		var pair: Array = entry
		if pair.size() < 2:
			continue
		var player_id := int(pair[0])
		var state: Variant = pair[1]
		var actor := controller.body_of(player_id)
		if state is Array:
			state = Body.unpack_body_snapshot(state)
		if actor == null or not state is Dictionary or not state.has("peer") or not state.has("position"):
			continue
		# Late poses from a disconnected peer cannot overwrite the new session's acknowledgements.
		if int(state.peer) == actor.peer_id:
			actor.apply_snapshot(state, tick)

# --- the world beyond the bodies -------------------------------------------
#
# Everything below is additive to the body replication above: the host owns the
# world's mobs, the loot and the missiles, and a guest receives them. A guest
# never runs a mob's brain and never trusts its own hits, which is why the mob
# classes' existing `replica` flag is the whole switching mechanism.

## Bind a `WarbandWorld` to this session. Called by `GameFlow` the moment the
## scene that fields the bodies binds, so it is also the moment the guards exist.
## Idempotent: re-attaching the same world only re-wires it.
func attach_world(world_node: Node3D) -> void:
	if world_node == null:
		return
	var same := world == world_node
	world = world_node
	if not same:
		_reset_world_trackers()
	_watch_world_tree()
	_wire_world_guards()
	_wire_world_loot()
	if _role == "host" and not is_in_group(Sounds.FIELD_SOUND_SENDERS):
		add_to_group(Sounds.FIELD_SOUND_SENDERS)
	if _role == "client":
		_mark_world_replicas()
	_sync_receipt_mode()

## Every living mob in `world.guards` within `limit_metres` of any body in
## `bodies_in` (the whole field when it is empty), as `[name, snapshot]`. A name
## that is in `keep` - the mobs this peer is already being told about - stays in
## the answer out to `MOB_RELEASE_METRES`, so a body on the boundary cannot flap
## in and out of the stream. Bodies without a snapshot are skipped instead of
## being sent as an entry a client could never read.
func collect_mob_entries(limit_metres: float, bodies_in: Array = [],
		keep: Dictionary = {}) -> Array:
	var entries: Array = []
	if world == null:
		return entries
	var body_list: Array = bodies_in
	if body_list.is_empty():
		var bodies: Variant = world.get("bodies")
		if bodies is Array:
			body_list = bodies
	var release := maxf(limit_metres, MOB_RELEASE_METRES)
	for guard in _world_guards():
		if not is_instance_valid(guard) or not _mob_living(guard):
			continue
		if not guard is Node3D or not guard.has_method("snapshot"):
			continue
		var at: Vector3 = (guard as Node3D).global_position
		if not _near_any_body(at, body_list, limit_metres):
			var held := not keep.is_empty() and keep.has(str((guard as Node).name))
			if not held or not _near_any_body(at, body_list, release):
				continue
		entries.append([str((guard as Node).name), _mob_state(guard)])
	return entries


## Fold the four visible counters into the existing interest/delta stream.
## No extra reliable messages per hit; missed changes heal on the next refresh.
static func _mob_state(guard: Node) -> Variant:
	var state: Variant = guard.call("snapshot")
	if state is Dictionary and guard.has_meta(Elements.MARKS):
		state["elm"] = guard.get_meta(Elements.MARKS)
	return state

## Apply a batch of mob states to the guards with those names. A name this peer
## does not own is dropped before it reaches a node: the wire can never invent a
## mob, exactly as it can never invent a body. Public so the unit regression can
## drive it without a socket.
func apply_mob_states(tick: int, states: Array) -> void:
	if world == null:
		return
	for entry in states:
		if typeof(entry) != TYPE_ARRAY:
			continue
		var pair: Array = entry
		if pair.size() < 2:
			continue
		var guard = _guard_named(str(pair[0]), tick)
		if not is_instance_valid(guard) or not guard.has_method("apply_snapshot"):
			continue
		var state: Variant = pair[1]
		if typeof(state) != TYPE_DICTIONARY or not _accept_mob_tick(guard, tick):
			continue
		# The switch the mob classes already honour: no AI, no local authority,
		# and `apply_snapshot` becomes the only writer of pose and health. A class
		# that can hide a copy the host never fielded is asked to do so first.
		if guard.has_method("mark_replica"):
			guard.call("mark_replica")
		else:
			guard.set("replica", true)
			if guard is Node3D:
				guard.visible = true
		Elements.present(guard, int(state.get("elm", 0)))
		guard.call("apply_snapshot", state, tick)
		if guard.get("alive") == false:
			var run = world.get("roguelite")
			if is_instance_valid(run) and run.has_method("note_replica_dead"):
				run.call("note_replica_dead", guard)

## Poses, reliable deaths and interest leaves share the host's tick, but not
## delivery order. Reject the whole stale update, not just its translation:
## it mustn't restore health or hide a mob that already came back into reach.
static func _accept_mob_tick(guard: Node, tick: int) -> bool:
	if tick < 0:
		return true
	if tick <= int(guard.get_meta(&"warband_stream_tick", -1)):
		return false
	guard.set_meta(&"warband_stream_tick", tick)
	return true

## Unannounced physical copies as [catalog id, immutable command point, host id].
func collect_new_loot() -> Array:
	var out: Array = []
	if world == null:
		return out
	var pickups: Variant = world.get("pickups")
	if not pickups is Array:
		return out
	var pickup_list: Array = pickups
	for pickup in pickup_list:
		if not is_instance_valid(pickup) or not pickup is Node3D:
			continue
		if bool(pickup.get("collected")):
			continue
		var key: int = (pickup as Node).get_instance_id()
		if _sent_loot.has(key):
			continue
		var item_id := str(pickup.get("item_id"))
		if item_id.is_empty():
			continue
		_sent_loot[key] = true
		out.append([item_id, (pickup as Node3D).global_position, key, pickup.label_text(), pickup.pickup_kind, pickup.rarity])
	return out

## New shaft flights as `[origin, direction, speed, key, optional bolt]` or a throw record.
## A guest only draws them; the host is the only place a hit is resolved.
func collect_new_missiles() -> Array:
	var out: Array = []
	if world == null:
		return out
	var missiles: Variant = world.get("projectiles")
	if not missiles is Array:
		return out
	var missile_list: Array = missiles
	for missile in missile_list:
		if not is_instance_valid(missile) or not missile is Node3D:
			continue
		if missile.is_queued_for_deletion() or missile.get("flying") == false:
			continue
		if missile is ArrowScript and (not missile.ability_id.is_empty() or missile.has_meta(&"practice_epoch")):
			continue # Already carried by the reliable special shaft stream.
		var key: int = (missile as Node).get_instance_id()
		if _sent_missiles.has(key):
			continue
		var velocity: Variant = missile.get("velocity")
		if typeof(velocity) != TYPE_VECTOR3:
			continue
		var speed := (velocity as Vector3).length()
		if speed <= 0.05:
			continue
		_sent_missiles[key] = true
		var entry := [(missile as Node3D).global_position,(velocity as Vector3)/speed,speed]
		if missile is ThrownScript:
			missile.tree_exiting.connect(_sent_throw_exiting.bind(missile, key), CONNECT_ONE_SHOT)
			# The first sighting can be a few ticks after birth. Send the
			# current attitude and flight age so its spin continues, not restarts.
			entry.append_array([key,missile.weapon,missile.weapon_index,missile.blade_length,
				missile.gravity_scale,missile.age,missile.global_basis,missile._release_rotation,missile._release_scale])
			if not missile.sword_skin.is_empty():
				entry.append(missile.sword_skin)
			var thrown_seq: int = int(missile.shot_seq) if "shot_seq" in missile else int(missile.get_meta(&"shot_seq", 0))
			if thrown_seq > 0:
				var thrown_peer: int = int(missile.shooter_peer) if "shooter_peer" in missile else int(missile.get_meta(&"shooter_peer", 0))
				if entry.size() == 12:
					entry.append("")
				entry.append({"seq": thrown_seq, "peer": thrown_peer})
		else:
			var arrow_key := -key
			entry.append(arrow_key)
			var is_bolt: bool = missile is ArrowScript and bool(missile.bolt)
			var meta := {}
			if missile is ArrowScript:
				if absf(missile.gravity_scale - 1.0) > 0.001:
					meta["g"] = missile.gravity_scale
				if absf(missile.scale.x - 1.0) > 0.001:
					meta["sc"] = missile.scale.x
				if absf(missile.spiral) > 0.001:
					meta["sp"] = missile.spiral
				if missile.homing > 0.0:
					_homing_shafts[arrow_key] = missile
				var arrow_seq: int = int(missile.shot_seq) if "shot_seq" in missile else int(missile.get_meta(&"shot_seq", 0))
				if arrow_seq > 0:
					meta["seq"] = arrow_seq
					meta["index"] = missile.shot_index
					meta["peer"] = int(missile.shooter_peer) if "shooter_peer" in missile else int(missile.get_meta(&"shooter_peer", 0))
			if is_bolt or not meta.is_empty():
				entry.append(is_bolt)
			if not meta.is_empty():
				entry.append(meta)
		out.append(entry)
	return out

## Nearby mob snapshots are unreliable: the next batch supersedes this one.
@rpc("authority", "call_remote", "unreliable", 4)
func receive_mobs(tick: int, states: Array, field: int) -> void:
	_note_host_rx()
	if field == _pose_field():
		if controller != null and controller.has_method("ingest_mob_snapshot"):
			controller.ingest_mob_snapshot(tick)
		apply_mob_states(tick, states)

## Host -> one guest: the mobs this guest is no longer being told about at stream
## tick `tick`, because they left its reach. Reliable, and a copy is put down here
## rather than left for a timeout - a body that left the stream used to stand
## frozen wherever it was when it left, for as long as the stale clock took to
## notice. The tick rides along because it is the host's stream clock that the
## states are numbered on, and a state from before the leave is a datagram still
## in flight rather than news.
@rpc("authority", "call_remote", "reliable", 1)
func receive_mob_leaves(tick: int, names: Array, field: int) -> void:
	_note_host_rx()
	if world == null or field != _pose_field():
		return
	for raw in names:
		var guard = _guard_named(str(raw))
		if not is_instance_valid(guard) or not _accept_mob_tick(guard, tick):
			continue
		if guard.has_method("set_streamed"):
			guard.call("set_streamed", false, tick)
		elif guard is Node3D:
			# A mob class this build does not know how to put down still must not
			# stand there: hiding it is the one answer every body shares.
			(guard as Node3D).visible = false

## Host -> everyone: a piece of loot hit the ground. Reliable, because a drop
## that is missed is a piece the guest can never see or take.
@rpc("authority", "call_remote", "reliable", 0)
func receive_loot(item_id: String, at: Vector3, drop_id: int, label: String = "", kind: String = "gear", rarity: String = "common") -> void:
	_note_host_rx()
	if world == null or drop_id <= 0 or _delivered_loot.has(drop_id):
		return
	if _delivered_loot.size() >= DELIVERY_BOOK_CAP:
		var stale_drops: Array = []
		for existing_id in _delivered_loot:
			if not is_instance_valid(_delivered_loot[existing_id]):
				stale_drops.append(existing_id)
		for existing_id in stale_drops:
			_delivered_loot.erase(existing_id)
		while _delivered_loot.size() >= DELIVERY_BOOK_CAP:
			for oldest_id in _delivered_loot:
				_delivered_loot.erase(oldest_id)
				break
	# Replicate the grade for the preview, never the collectible payload.
	var pickup = world.spawn_pickup(item_id, at, true, label, kind, {"rarity": rarity})
	if is_instance_valid(pickup):
		pickup.drop_id = drop_id
		_delivered_loot[drop_id] = pickup

## A physical shaft contact or demon spell beat with no matching simulated
## object on guests. No persistent receipts, loopback or gameplay callbacks.
func report_field_sound(event: String, at: Vector3) -> void:
	if _role != "host" or not is_instance_valid(world) or not _has_peers() or not at.is_finite():
		return
	if _field_sound_budget.admit(event, at, Time.get_ticks_msec()):
		_stream(func(): receive_field_sound.rpc(event, at), 0, true, CH_STREAM)

@rpc("authority", "call_remote", "unreliable", 4)
func receive_field_sound(event: String, at: Vector3) -> void:
	_note_host_rx()
	if _role == "client" and is_instance_valid(world):
		Sounds.field_sound(event, at) # Finite point + explicit material allowlist; never re-send.


## Host -> everyone (2 Hz unreliable): keeps link health telemetry alive even
## during calm screens or loading pauses where poses pause.
@rpc("authority", "call_remote", "unreliable", 4)
func receive_heartbeat(_server_tick: int) -> void:
	_note_host_rx()


## Host -> everyone (60 Hz flushed reliable on Ch 1): authoritative combat hits,
## damage numbers, crits/headshots, directional blood, melee/defense audio, kill
## quips and hit confirmations so guests have identical hit feel to Player 1.
@rpc("authority", "call_remote", "reliable", 1)
func receive_combat_receipts(mob_tick: int, body_tick: int, field: int, batch: Array) -> void:
	_note_host_rx()
	if _role != "client" or not is_instance_valid(world) or field != _pose_field():
		return
	for entry in batch:
		if entry is Array and not entry.is_empty():
			var body_hit: bool = entry.size() >= 2 and entry[0] == CombatReceipts.Kind.HIT \
				and entry[1] == CombatReceipts.TargetKind.BODY
			_apply_combat_receipt(body_tick if body_hit else mob_tick, entry)


func _sync_receipt_mode() -> void:
	CombatReceipts.recording = _role == "host" and _has_peers()
	CombatReceipts.client_receipt_driven = _role == "client" and is_instance_valid(world)
	if not CombatReceipts.recording:
		CombatReceipts.drain()


func _flush_combat_receipts(tick: int) -> void:
	CombatReceipts.recording = _role == "host" and _has_peers()
	if not CombatReceipts.recording:
		return
	var receipts := CombatReceipts.drain()
	if receipts.is_empty():
		return
	# The body clock starts when this world is seated; the mob clock includes
	# the title and past worlds. Compare receipt HP only with its own stream.
	var body_tick := controller.sim_tick()
	var field := _pose_field()
	for batch in NetLimits.batches(receipts, [tick, body_tick, field]):
		if _closing_peers.is_empty():
			_stream(func(): receive_combat_receipts.rpc(tick, body_tick, field, batch), 0, false, CH_COMBAT)
		else:
			for pid in connected_peers():
				if pid > 1:
					_stream(func(): receive_combat_receipts.rpc_id(pid, tick, body_tick, field, batch), pid, false, CH_COMBAT)


func _body_for_slot(slot_id: int):
	if controller == null or slot_id < 0:
		return null
	for body in controller.bodies():
		if is_instance_valid(body) and int(body.slot) == slot_id:
			return body
	return null


func _guard_or_corpse_named(guard_name: String, tick: int = -1):
	var found = _guard_named(guard_name, tick)
	if is_instance_valid(found):
		return found
	var stamp := tick if tick >= 0 else Engine.get_physics_frames()
	if stamp != _corpses_stamp:
		_corpses_stamp = stamp
		_corpses_by_name.clear()
		for source in _world_dead_lists():
			for guard in source:
				if is_instance_valid(guard) and guard is Node:
					_corpses_by_name[str((guard as Node).name)] = guard
	var cached = _corpses_by_name.get(guard_name, null)
	return cached if is_instance_valid(cached) else null


func _fx_stage() -> Node3D:
	if not is_instance_valid(world):
		return null
	var run = world.get("roguelite")
	if is_instance_valid(run):
		var stage = run.get("stage")
		if is_instance_valid(stage) and stage is Node3D:
			return stage as Node3D
	return world


func _apply_combat_receipt(tick: int, entry: Array) -> void:
	var kind := int(entry[0])
	var local_actor = controller.active_actor if controller != null else null
	var local_slot := int(local_actor.slot) if is_instance_valid(local_actor) else -999
	match kind:
		CombatReceipts.Kind.HIT:
			if entry.size() < 9:
				return
			CombatReceipts.received_hits += 1
			var target_kind := int(entry[1])
			var target_key = entry[2]
			var at: Vector3 = entry[3]
			var amount := float(entry[4])
			var flags := int(entry[5])
			var source_id := int(entry[6])
			var after_hp := float(entry[7])
			var extra: Variant = entry[8]
			var headshot := (flags & CombatReceipts.FLAG_HEADSHOT) != 0
			var is_crit := (flags & CombatReceipts.FLAG_CRIT) != 0
			var lethal := (flags & CombatReceipts.FLAG_LETHAL) != 0
			var downed_only := (flags & CombatReceipts.FLAG_DOWNED_ONLY) != 0
			var is_elem_tick := (flags & CombatReceipts.FLAG_ELEMENT_TICK) != 0
			var impact_blood := (flags & CombatReceipts.FLAG_IMPACT_BLOOD) != 0
			var kill_spatter := (flags & CombatReceipts.FLAG_KILL_SPATTER) != 0
			var blade_landed := (flags & CombatReceipts.FLAG_BLADE_LANDED) != 0
			var left_hand := (flags & CombatReceipts.FLAG_LEFT_HAND) != 0
			var no_wound := (flags & CombatReceipts.FLAG_NO_WOUND) != 0
			var finish := ("DOWN" if downed_only else "SLAIN") if lethal else ""
			var tick_color := Color.TRANSPARENT
			if is_elem_tick and extra is Dictionary and extra.get("ec") is Color:
				tick_color = extra.ec
			var victim = _body_for_slot(int(target_key)) if target_kind == CombatReceipts.TargetKind.BODY \
				else _guard_or_corpse_named(str(target_key), tick)
			var incoming := target_kind == CombatReceipts.TargetKind.BODY and int(target_key) == local_slot
			if is_instance_valid(victim) and victim is Node3D and victim.is_inside_tree():
				# A reliable hit may arrive after a newer healing/revive pose.
				# Still play its feedback, but never undo the newer health.
				var pose_tick: int = victim._last_snapshot_tick if victim is Body else int(victim.get_meta(&"warband_stream_tick", -1))
				if after_hp >= 0.0 and tick >= int(victim.get_meta(&"receipt_hp_tick", -1)):
					victim.set_meta(&"receipt_hp_tick", tick)
					if tick > pose_tick:
						victim.set("health", after_hp)
				var number_at: Vector3 = at if at.is_finite() else ((victim as Object).call("get_aim_position") if victim.has_method("get_aim_position") else (victim as Node3D).global_position)
				if is_elem_tick and tick_color.a > 0.0:
					victim.set_meta(&"element_tick", tick_color)
				DamageNumbers.spawn(victim as Node3D, number_at, amount, incoming, headshot, finish)
				if is_elem_tick:
					victim.remove_meta(&"element_tick")
				if is_crit:
					DamageNumbers.critical(victim)
				# Advance `_hit_serial` from the receipt so the delayed 15-20 Hz
				# snapshot carrying the same serial does not double-pulse HitFeedback.
				if extra is Dictionary:
					if extra.has("hs"):
						var cur_hs: Variant = victim.get("_hit_serial")
						if cur_hs != null:
							victim.set("_hit_serial", maxi(int(cur_hs), int(extra.hs)))
					if extra.has("elm"):
						Elements.present(victim, int(extra.elm))
				if victim.has_method("pulse_receipt_hit"):
					victim.call("pulse_receipt_hit")
				else:
					var hit_rig = victim.blood_rig() if victim.has_method("blood_rig") else victim.get("rig")
					if is_instance_valid(hit_rig):
						HitFeedback.pulse(victim, hit_rig)
				if not no_wound:
					var wound_rig = victim.blood_rig() if victim.has_method("blood_rig") else victim.get("rig")
					var bscale := float(victim.blood_scale()) if victim.has_method("blood_scale") else 1.0
					if is_instance_valid(wound_rig):
						BloodFx.wound(victim, wound_rig, number_at, amount, headshot, lethal, bscale)
				if target_kind == CombatReceipts.TargetKind.BODY and not lethal:
					var voice = victim.get("_voice")
					if voice != null:
						voice.damage(amount / maxf(float(victim.max_health), 1.0))
			elif at.is_finite():
				DamageNumbers.spawn_world(world, at, amount, incoming, headshot, is_crit, finish, tick_color)
			var dir: Vector3 = extra.d if extra is Dictionary and extra.get("d") is Vector3 else Vector3.UP
			if impact_blood and at.is_finite():
				BloodFx.impact(world, at, dir, amount, headshot)
			var attacker = _body_for_slot(source_id)
			if is_instance_valid(attacker) and is_instance_valid(attacker.rig):
				if blade_landed:
					BladeTrail.landed(attacker.rig, "left" if left_hand else "right")
				if kill_spatter and at.is_finite():
					BloodFx.spatter_kill(attacker, attacker.rig, at, amount)
			if extra is Dictionary:
				var foley := str(extra.get("s", ""))
				if not foley.is_empty() and at.is_finite():
					Sounds.play(foley, at)
			if source_id >= 0 and not incoming and not is_elem_tick:
				CombatReceipts.notify_local_hit(source_id, headshot, is_crit, lethal)
		CombatReceipts.Kind.DEFENSE:
			if entry.size() < 6:
				return
			CombatReceipts.received_defenses += 1
			var def_kind := int(entry[1])
			var at: Vector3 = entry[2]
			var sfx_event := str(entry[3])
			var defender_slot := int(entry[4])
			if not sfx_event.is_empty() and at.is_finite():
				Sounds.play(sfx_event, at)
			if at.is_finite() and def_kind in [CombatReceipts.DefenseKind.BLOCK,
					CombatReceipts.DefenseKind.PARRY, CombatReceipts.DefenseKind.WEAK_BLOCK,
					CombatReceipts.DefenseKind.CLASH]:
				CombatScript.spawn_impact(world, at, "parry" if def_kind in [
					CombatReceipts.DefenseKind.PARRY, CombatReceipts.DefenseKind.CLASH] else "block")
			if defender_slot >= 0:
				var defender = _body_for_slot(defender_slot)
				if is_instance_valid(defender):
					if def_kind == CombatReceipts.DefenseKind.GUARD_BROKEN:
						defender.combat.break_guard()
						defender.guard_broken.emit(defender.slot)
					elif def_kind in [CombatReceipts.DefenseKind.BLOCK, CombatReceipts.DefenseKind.PARRY] \
							and defender.alive and not defender.downed:
						defender.note_defense_receipt(def_kind == CombatReceipts.DefenseKind.PARRY)
		CombatReceipts.Kind.FX:
			if entry.size() < 4:
				return
			CombatReceipts.received_fx += 1
			var fx_name := str(entry[1])
			var at: Vector3 = entry[2]
			var extra: Variant = entry[3]
			match fx_name:
				"skill":
					if extra is Array and extra.size() == 5 and at.is_finite():
						SkillFeedback.play(_fx_stage(), at, extra[0], extra[1], extra[2], extra[3], extra[4])
				"swing":
					if extra is Array and (extra as Array).size() >= 2:
						var swing_slot := int(extra[1])
						if swing_slot != local_slot and at.is_finite():
							Sounds.play(str(extra[0]), at)
				"pickup":
					if at.is_finite():
						Sounds.pickup(at)
				"slide":
					if int(extra) != local_slot and at.is_finite():
						Sounds.play("body", at)
				"kill_quip":
					var killer = _body_for_slot(int(extra))
					if is_instance_valid(killer):
						killer.voice_kill_quip()
				"kill_pop":
					if extra is Array and (extra as Array).size() >= 2 and at.is_finite():
						ProcFx.kill_pop(_fx_stage(), at, extra[0], float(extra[1]))
				"flare":
					if extra is Array and (extra as Array).size() >= 2 and at.is_finite():
						ProcFx.flare(_fx_stage(), at, extra[0], float(extra[1]))
				"contact":
					if extra is Dictionary and at.is_finite():
						if bool(extra.get("b", false)):
							BloodFx.impact(world, at, extra.get("d", Vector3.UP), 12.0, false)
						var sfx := str(extra.get("s", ""))
						if not sfx.is_empty():
							Sounds.play(sfx, at)
				"grace":
					if at.is_finite():
						ProcFx.ring(_fx_stage(), at, Color("ffd966"), 2.2)
						Sounds.play("block", at)
					if int(extra) == local_slot and is_instance_valid(world):
						var hud = world.get("hud")
						if is_instance_valid(hud) and hud.has_method("set_status"):
							hud.call("set_status", "SECOND CHANCE  ·  1 HP GRACE!", 1.6)
				"world_ping":
					if extra is Array and (extra as Array).size() >= 3 and at.is_finite() and is_instance_valid(world):
						if world.has_method("show_world_ping"):
							world.call("show_world_ping", at, int(extra[0]), str(extra[2]), false)
		CombatReceipts.Kind.PING:
			if entry.size() < 4:
				return
			var ping_slot := int(entry[1])
			var ping_flags := int(entry[3])
			CombatReceipts.notify_local_hit(ping_slot, false, false,
				(ping_flags & CombatReceipts.FLAG_LETHAL) != 0)

# A close contact may precede the launch scan, and the lossy launch may
# never arrive. The reliable terminal must also identify the owner's copy.
static func _retire_prediction(book: Dictionary, key: Variant) -> void:
	var copy: Node3D = book.get(key)
	book.erase(key)
	if not is_instance_valid(copy):
		return
	copy.hide()
	copy.set_physics_process(false)
	copy.queue_free()

func _on_shot_rejected(peer: int, seq: int) -> void:
	send_roguelite_to(peer, {"t": "shot_rejected", "seq": seq, "field": _pose_field()})

func _retire_nock(seq: int) -> void:
	for index in Body.Archer.MAX_NOCK_STACK + 1:
		_retire_prediction(_predicted_arrows, Vector2i(seq, index))

func clear_predictions() -> void:
	for key in _predicted_arrows.keys():
		_retire_prediction(_predicted_arrows, key)
	for seq in _predicted_throws.keys():
		_retire_prediction(_predicted_throws, seq)

func register_predicted_arrow(shot_seq: int, arrow: ArrowScript) -> void:
	if shot_seq <= 0 or not is_instance_valid(arrow):
		return
	var key := Vector2i(shot_seq, arrow.shot_index)
	_predicted_arrows[key] = arrow
	arrow.tree_exiting.connect(func():
		if _predicted_arrows.get(key) == arrow:
			_predicted_arrows.erase(key), CONNECT_ONE_SHOT)


func register_predicted_throw(shot_seq: int, blade: ThrownScript) -> void:
	if shot_seq <= 0 or not is_instance_valid(blade):
		return
	_predicted_throws[shot_seq] = blade
	blade.tree_exiting.connect(func():
		if _predicted_throws.get(shot_seq) == blade:
			_predicted_throws.erase(shot_seq), CONNECT_ONE_SHOT)


## Host -> everyone: a shot. Reliable on Ch 3 (FX lane) so teammate arrows
## never vanish on lossy WAN links while never blocking lifecycle or combat.
@rpc("authority", "call_remote", "reliable", 3)
func receive_arrow(origin: Vector3, direction: Vector3, speed: float, key: int,
		bolt := false, meta: Dictionary = {}) -> void:
	_note_host_rx()
	if world == null or speed <= 0.0 or key >= 0:
		return
	var heading := direction.normalized()
	if heading.is_zero_approx():
		return
	if _delivered_arrows.has(key) or _shaft_mirrors.has(key) or _delivered_embeds.has(key):
		return
	_remember(_delivered_arrows, key)
	# Adjacent players (and split arrows) can share an origin and direction.
	# Only the numbered shaft from our own release can adopt a prediction.
	if controller != null and int(meta.get("peer", 0)) == controller.local_peer_id:
		var shot := Vector2i(int(meta.get("seq", 0)), int(meta.get("index", 0)))
		var predicted: ArrowScript = _predicted_arrows.get(shot)
		if is_instance_valid(predicted) and not predicted.is_queued_for_deletion():
			_predicted_arrows.erase(shot)
			var one_way: float = controller.active_actor.prediction_one_way_seconds() if is_instance_valid(controller.active_actor) else 0.0
			predicted.adopt_authoritative(origin, heading, speed, meta, one_way)
			_track_shaft(key, predicted)
			return
	var arrow := ArrowScript.new()
	arrow.bolt = bolt
	arrow.authoritative_damage = false
	arrow.hit_mask = 0
	if meta.has("g"):
		arrow.gravity_scale = float(meta.g)
	if meta.has("sp"):
		arrow.spiral = float(meta.sp)
	world.add_child(arrow)
	if meta.has("sc"):
		var s := float(meta.sc)
		if s > 0.05:
			arrow.scale = Vector3.ONE * s
	arrow.launch(origin, heading, speed, 0.0, [])
	_track_shaft(key, arrow)

## The host's sampled throw, drawn with the same mesh, gravity and tumble.
## Reliable on Ch 3 (FX lane) so thrown weapons never disappear on lossy links.
@rpc("authority", "call_remote", "reliable", 3)
func receive_throw(entry: Array) -> void:
	_note_host_rx()
	if world == null or entry.size() not in [12, 13, 14] or str(entry[4]) not in ["sword","dagger","staff","bow"]:
		return
	var id := int(entry[3])
	var key := "throw:%s" % id
	if _delivered_arrows.has(key) or _throw_mirrors.has(id) or _ended_throws.has(id):
		return
	_remember(_delivered_arrows, key)
	var tmatched := 0
	var local_peer := controller.local_peer_id if controller != null else 0
	if entry.size() == 14 and entry[13] is Dictionary:
		var tmeta: Dictionary = entry[13]
		var tseq := int(tmeta.get("seq", 0))
		if tseq > 0 and int(tmeta.get("peer", 0)) == local_peer and _predicted_throws.has(tseq):
			tmatched = tseq
	if tmatched > 0:
		var pblade: ThrownScript = _predicted_throws.get(tmatched)
		_predicted_throws.erase(tmatched)
		if is_instance_valid(pblade) and not pblade.is_queued_for_deletion():
			var one_way: float = controller.active_actor.prediction_one_way_seconds() if controller != null and is_instance_valid(controller.active_actor) else 0.0
			pblade.adopt_authoritative(entry[0], entry[1], float(entry[2]), float(entry[7]), one_way)
			_track_throw(id, pblade)
			return
	var copy := ThrownScript.new()
	copy.weapon = str(entry[4])
	copy.weapon_index = int(entry[5])
	if entry.size() >= 13 and not str(entry[12]).is_empty(): copy.sword_skin = str(entry[12])
	copy.blade_length = float(entry[6])
	copy.gravity_scale = float(entry[7])
	copy.authoritative_damage = false
	copy.hit_mask = 0
	world.add_child(copy)
	copy.launch(entry[0],entry[1],float(entry[2]),0.0,[])
	copy.age = float(entry[8])
	copy.global_basis = entry[9]
	copy._release_rotation = entry[10]
	copy._release_scale = entry[11]
	copy._pose_flight()
	_track_throw(id, copy)


func _track_throw(id: int, copy: ThrownScript) -> void:
	_throw_mirrors[id] = copy
	var forget := _forget_throw.bind(id, copy)
	if not copy.tree_exiting.is_connected(forget):
		copy.tree_exiting.connect(forget, CONNECT_ONE_SHOT)


func _forget_throw(id: int, copy: ThrownScript) -> void:
	if _throw_mirrors.get(id) == copy:
		_throw_mirrors.erase(id)


func _throw_impact(_enemy: bool, _at: Vector3, blade: ThrownScript) -> void:
	if _role != "host" or not _has_peers() or not is_instance_valid(world) or not world.is_ancestor_of(blade):
		return
	var key := blade.get_instance_id()
	var rest := _throw_rest(blade)
	_stream(func(): receive_throw_end.rpc(key, rest), 0, false, CH_COMBAT)


## Self-contained: the first physics tick may land before the birth scanner.
## A hit can have a shockwave but no resting model. Never replicate a pickup.
func _throw_rest(blade: ThrownScript) -> Dictionary:
	var end := {}
	if blade.shot_seq > 0:
		end["release"] = Vector2i(blade.shooter_peer, blade.shot_seq)
	if blade.splash_at.is_finite(): end["splash"] = blade.splash_at
	if blade.lodged or not blade.visible:
		return end
	var anchor := blade.get_parent() as Node3D
	var dummy := anchor as TrainingDummy
	if dummy == null:
		dummy = anchor.get_parent() as TrainingDummy
	var pose := blade._visual.global_transform
	var fixture := ""
	var moving := false
	if dummy != null and armory_wire.practice_target(self, str(dummy.name)) == dummy:
		fixture = str(dummy.name)
		moving = anchor != dummy
		pose = anchor.global_transform.affine_inverse() * pose
	end.merge({"weapon": blade.weapon, "index": blade.weapon_index, "length": blade.blade_length,
		"skin": blade.sword_skin, "fixture": fixture, "moving": moving, "pose": pose,
		"age": blade.age, "tick": controller.sim_tick() if controller != null else 0})
	return end


## Reparenting a landed blade only retires the host's birth tracker. A cap
## evicting a still-flying blade has no impact signal: retire its mirror here.
func _sent_throw_exiting(blade: ThrownScript, key: int) -> void:
	if _sent_missiles.erase(key) and blade.flying and _role == "host" and _has_peers():
		var end := {"release": Vector2i(blade.shooter_peer, blade.shot_seq)} if blade.shot_seq > 0 else {}
		_stream(func(): receive_throw_end.rpc(key, end), 0, false, CH_COMBAT)


@rpc("authority", "call_remote", "reliable", 1)
func receive_throw_end(key: int, rest: Dictionary) -> void:
	_note_host_rx()
	if not is_instance_valid(world) or _ended_throws.has(key):
		return
	if _ended_throws.size() >= DELIVERY_BOOK_CAP:
		for oldest in _ended_throws:
			_ended_throws.erase(oldest)
			break
	_ended_throws[key] = true
	var release: Vector2i = rest.get("release", Vector2i.ZERO)
	if controller != null and release.x == controller.local_peer_id:
		_retire_prediction(_predicted_throws, release.y)
	var copy: ThrownScript = _throw_mirrors.get(key)
	var anchor := world
	# The terminal receipt is reliable and deduplicated, even before birth.
	# A body hit can show the burst without leaving a recoverable copy.
	if rest.has("splash"):
		ThrownScript.show_splash(world, rest.splash)
	if rest.get("fixture", "") != "":
		var dummy := armory_wire.practice_target(self, str(rest.fixture)) as TrainingDummy
		anchor = dummy
		if dummy != null and rest.moving: anchor = dummy._pivot
	var late := maxi(0, controller.view_tick() - int(rest.get("tick", 0))) if controller != null else 0
	var age := float(rest.get("age", 0.0)) + float(late) / TICK_HZ
	if not rest.has("pose") or anchor == null or age >= ThrownScript.REST_EXPIRY:
		if copy != null:
			copy.flying = false
			copy.hide()
			copy.queue_free()
		return
	if copy == null:
		copy = ThrownScript.new()
		copy.weapon = str(rest.weapon)
		copy.weapon_index = int(rest.index)
		copy.blade_length = float(rest.length)
		copy.sword_skin = str(rest.skin)
		copy.hit_mask = 0
		copy.authoritative_damage = false
		copy.flying = false
		anchor.add_child(copy) # No launch sound for an end without a birth.
	elif copy.get_parent() != anchor:
		copy.reparent(anchor, false)
	copy.flying = false
	copy.age = age
	copy._visual.transform = Transform3D.IDENTITY
	if anchor == world:
		copy.global_transform = rest.pose
	else:
		copy.transform = rest.pose
	_track_throw(key, copy)


## Publish the launch itself, never rediscover a tagged shaft by looking at a
## scene list later. Identical split/recast copies still get distinct serials.
func _on_special_launch(shaft: ArrowScript) -> void:
	if _role != "host" or controller == null or not shaft.flying or shaft.is_queued_for_deletion():
		return
	_shaft_seq += 1
	var key := _shaft_seq
	shaft.body_embedded.connect(_shaft_embedded.bind(shaft, key), CONNECT_ONE_SHOT)
	if not _has_peers():
		return # A retained shaft is still available to a later guest at field_ready.
	var event := {"t": "shaft_fx", "beat": "launch", "seq": key,
		"id": shaft.ability_id, "index": shaft.ability_index, "at": shaft.global_position,
		"velocity": shaft.velocity, "gravity": shaft.gravity_scale, "spiral": shaft.spiral,
		"tick": controller.sim_tick()}
	event["hostile"] = shaft.hostile_visuals
	if shaft.bolt: event["bolt"] = true
	if is_instance_valid(shaft.shooter) and shaft.shooter is Body:
		var shooter_pid := controller.player_of(shaft.shooter)
		if shooter_pid > 0:
			event["player_id"] = shooter_pid
	var shaft_seq: int = int(shaft.shot_seq) if "shot_seq" in shaft else int(shaft.get_meta(&"shot_seq", 0))
	if shaft_seq > 0:
		event["shot_seq"] = shaft_seq
	if shaft.has_meta(&"practice_epoch"):
		event["practice_epoch"] = shaft.get_meta(&"practice_epoch")
	send_roguelite_event(event)
	if shaft.homing > 0.0:
		_homing_shafts[key] = shaft
	shaft.impacted.connect(_shaft_impact.bind(shaft, key))
	shaft.ink_contact.connect(_shaft_contact.bind(shaft, key))
	shaft.tree_exiting.connect(_shaft_exit.bind(shaft, key), CONNECT_ONE_SHOT)


## Only a real retained embed emits this, before impacted. It *is* the
## special's end (not another FX event); an ordinary birth may never arrive.
func _shaft_embedded(body: Node3D, bone: StringName, local_tip: Transform3D,
		shaft: ArrowScript, key: int) -> void:
	if _role != "host" or controller == null or not body is Body or not is_instance_valid(world) \
			or not world.is_ancestor_of(body):
		return
	var player_id := controller.player_of(body)
	if player_id <= 0:
		return
	_homing_shafts.erase(key)
	var event := {"t": "shaft_fx", "beat": "end", "seq": key, "tick": controller.sim_tick(),
		"player_id": player_id, "bone": bone, "local_tip": local_tip, "left": ArrowScript.STUCK_LIFETIME - shaft.age,
		"id": shaft.ability_id, "index": shaft.ability_index, "dmg": shaft.damage}
	event["hostile"] = shaft.hostile_visuals
	if shaft.bolt: event["bolt"] = true
	if shaft.has_meta(&"practice_epoch"):
		event["practice_epoch"] = shaft.get_meta(&"practice_epoch")
	_stamp_release(event, shaft)
	_retained_embeds[shaft] = event
	shaft.tree_exiting.connect(_release_embed.bind(shaft, key), CONNECT_ONE_SHOT)
	send_roguelite_event(event)


func _release_embed(shaft: ArrowScript, key: int) -> void:
	if _retained_embeds.erase(shaft) and shaft.age < ArrowScript.STUCK_LIFETIME and controller != null:
		_end_shaft(key, shaft) # Host cap, field or body removed before natural expiry.


func _shaft_contact(at: Vector3, normal: Vector3, terrain: bool, shaft: ArrowScript, key: int) -> void:
	var contact := int(shaft.get_meta(&"ink_contact_serial", 0)) + 1
	shaft.set_meta(&"ink_contact_serial", contact)
	var event := {"t": "shaft_fx", "beat": "contact", "seq": key, "contact": contact,
		"hostile": shaft.hostile_visuals, "id": shaft.ability_id, "at": at, "normal": normal, "terrain": terrain,
		"tick": controller.sim_tick() if controller != null else 0}
	if shaft.has_meta(&"practice_epoch"): event["practice_epoch"] = shaft.get_meta(&"practice_epoch")
	send_roguelite_event(event)


func _shaft_impact(_enemy: bool, _at: Vector3, shaft: ArrowScript, key: int) -> void:
	if shaft.flying:
		# Only the host knows the outgoing line after a pierce or bounce.
		send_roguelite_event({"t": "shaft_fx", "beat": "redirect", "seq": key,
			"at": shaft.global_position, "velocity": shaft.velocity,
			"tick": controller.sim_tick() if controller != null else 0})
	elif not _retained_embeds.has(shaft):
		_end_shaft(key, shaft)


func _shaft_exit(shaft: ArrowScript, key: int) -> void:
	if key < 0:
		_sent_missiles.erase(-key) # Ordinary wire keys are negated instance IDs.
	if shaft.flying: # timeout/cap/unload, not a contact
		_end_shaft(key, shaft)


static func _stamp_release(event: Dictionary, shaft: ArrowScript) -> void:
	if int(event.seq) < 0 and shaft.shot_seq > 0:
		event["release"] = Vector3i(shaft.shooter_peer, shaft.shot_seq, shaft.shot_index)


func _end_shaft(key: int, shaft: ArrowScript) -> void:
	_homing_shafts.erase(key)
	var event := {"t": "shaft_fx", "beat": "end", "seq": key,
		"tick": controller.sim_tick() if controller != null else 0}
	_stamp_release(event, shaft)
	send_roguelite_event(event)


func _apply_shaft(event: Dictionary) -> void:
	var key := int(event.seq)
	var arrow: ArrowScript = _shaft_mirrors.get(key)
	match str(event.beat):
		"launch":
			if not _shaft_launches.accept(key):
				return
			var parent: Node3D = world.effect_root(event) if event.has("practice_epoch") else world
			if not is_instance_valid(parent):
				return
			var special_seq := int(event.get("shot_seq", 0))
			if special_seq > 0 and controller != null and not event.get("hostile", false) \
					and int(event.get("player_id", -1)) == controller.player_for_peer(controller.local_peer_id):
				# A technique replaces the entire ordinary nock, not just its first arrow.
				_retire_nock(special_seq)
			if _pending_ends.has(key):
				var view := controller.view_tick() if controller != null else 0
				if view <= 0 or int(_pending_ends[key]) <= view:
					return # The whole flight passed before the guest could draw it.
			var v: Vector3 = event.velocity
			arrow = ArrowScript.new()
			arrow.bolt = bool(event.get("bolt", false))
			arrow.ability_id = str(event.id)
			arrow.ability_index = int(event.index)
			arrow.hostile_visuals = bool(event.get("hostile", false))
			arrow.hit_mask = 0
			arrow.authoritative_damage = false
			arrow.gravity_scale = float(event.gravity)
			arrow.spiral = float(event.spiral)
			parent.add_child(arrow)
			arrow.launch(event.at, v.normalized(), v.length(), 0.0, [])
			_track_shaft(key, arrow)
			arrow.set_meta("course_tick", int(event.tick))
		"redirect":
			_apply_course(key, int(event.tick), event.at, event.velocity)
		"contact":
			var stamp := Vector2i(key, int(event.get("contact", 0)))
			if _shaft_contacts.has(stamp): return
			_remember(_shaft_contacts, stamp)
			var late := controller.view_tick() - int(event.tick) if controller != null else 0
			if late > TICK_HZ: return
			var parent: Node3D = world.effect_root(event) if event.has("practice_epoch") else world
			if is_instance_valid(parent):
				if bool(event.get("hostile", false)):
					ArrowScript.ArrowPlumage.hostile_contact(parent, str(event.id), event.at, event.normal, bool(event.get("terrain", false)))
				else:
					ArrowScript.ArrowPlumage.contact(parent, str(event.id), event.at, event.normal, bool(event.get("terrain", false)))
		"end":
			_shaft_launches.accept(key) # Tombstone a positive end even without a launch.
			_pending_ends.erase(key)
			if key < 0 and not _delivered_arrows.has(key):
				_remember(_delivered_arrows, key) # Tombstone for a delayed lossy birth.
				var release: Vector3i = event.get("release", Vector3i.ZERO)
				if controller != null and release.x == controller.local_peer_id:
					_retire_prediction(_predicted_arrows, Vector2i(release.y, release.z))
			if event.has("player_id"):
				if _delivered_embeds.has(key):
					return
				if _seat_shaft(key, arrow, event):
					_remember(_delivered_embeds, key)
					return
			if is_instance_valid(arrow):
				arrow.hide()
				arrow.set_physics_process(false)
				arrow.queue_free()


## A terminal is self-contained: late join, loss, or a hit between two birth
## scans can all leave us with no flying copy. Never launch a replacement.
func _seat_shaft(key: int, arrow: ArrowScript, event: Dictionary) -> bool:
	var parent: Node3D = world.effect_root(event) if event.has("practice_epoch") else world
	var body := controller.body_of(int(event.player_id)) if controller != null else null
	if not is_instance_valid(parent) or not is_instance_valid(body) or not world.is_ancestor_of(body):
		return false
	if is_instance_valid(arrow) and not arrow.flying and not arrow.is_queued_for_deletion():
		return true # A field-ready replay never doubles a seat or renews its life.
	var late_ticks := maxi(0, controller.view_tick() - int(event.tick))
	var left := float(event.left) - float(late_ticks) / TICK_HZ
	if left <= 0.0:
		return false
	if not is_instance_valid(arrow) or arrow.is_queued_for_deletion():
		arrow = ArrowScript.new()
		arrow.bolt = bool(event.get("bolt", false))
		arrow.ability_id = str(event.id)
		arrow.ability_index = int(event.index)
		arrow.hostile_visuals = bool(event.get("hostile", false))
		arrow.hit_mask = 0
		arrow.authoritative_damage = false
		parent.add_child(arrow)
	if not arrow.seat_mirrored(body, event.bone, event.local_tip, left, float(event.get("dmg", 0.0))):
		arrow.hide()
		arrow.queue_free()
		return false
	_track_shaft(key, arrow) # Seating may reparent and thus leave/re-enter the tree.
	if parent != world and not parent.is_ancestor_of(arrow):
		parent.tree_exiting.connect(arrow.queue_free, CONNECT_ONE_SHOT)
	return true


func _track_shaft(key: int, shaft: ArrowScript) -> void:
	_shaft_mirrors[key] = shaft
	var forget := _forget_shaft.bind(key, shaft)
	if not shaft.tree_exiting.is_connected(forget):
		shaft.tree_exiting.connect(forget, CONNECT_ONE_SHOT)


func _forget_shaft(key: int, shaft: ArrowScript) -> void:
	if _shaft_mirrors.get(key) == shaft:
		_shaft_mirrors.erase(key)


## Steering is host-only. Sample a homing shaft's real course instead of
## looking for a target on this machine. A late sample starts nothing.
@rpc("authority", "call_remote", "unreliable", 4)
func receive_shaft_course(key: int, tick: int, at: Vector3, v: Vector3) -> void:
	_note_host_rx()
	if _role == "client":
		_apply_course(key, tick, at, v)


func _apply_course(key: int, tick: int, at: Vector3, v: Vector3) -> void:
	var arrow: ArrowScript = _shaft_mirrors.get(key)
	if not is_instance_valid(arrow) or arrow.is_queued_for_deletion() \
			or tick < int(arrow.get_meta("course_tick", -1)):
		return
	# Revive if a close-range cosmetic stop beat the host's pierce/ricochet redirect.
	if not arrow.flying:
		arrow.flying = true
		arrow.visible = true
	arrow.set_meta("course_tick", tick)
	arrow.global_position = at
	arrow.velocity = v
	arrow._face(v)
	arrow._place_visual()


## Host -> everyone: a shaft left the party quiver. Mirrored for the same reason a
## kill's gold is: the quiver is one ledger, and a guest whose copy never lost a
## shaft would shoot free. Reliable, because an arrow is a real spend.
@rpc("authority", "call_remote", "reliable", 0)
func receive_ammo_spent(count: int) -> void:
	_note_host_rx()
	if count <= 0:
		return
	var warband := get_node_or_null("/root/Warband")
	if warband != null and warband.has_method("take_arrows"):
		warband.call("take_arrows", count)

## The host's own half of a spend it just booked locally: tell the peers. A guest
## that called this has nobody to tell - the host already sent its copy.
func report_ammo_spent(count: int) -> void:
	if _role != "host" or count <= 0 or not _has_peers():
		return
	receive_ammo_spent.rpc(count)

# --- the shared ground ------------------------------------------------------
#
# Looting is host-authoritative like every other booking: the warband's pool,
# the corpse records and the drop nodes are the host's, so a guest's press is an
# intent and never a local take. The guest still needs to see what it is
# searching, which is why the host copies the corpse records and every take back
# down the same peer. Nothing here trusts the guest with an id it could invent:
# `loot_for_peer` validates the body, the reach and the item on the host.

## Host -> everyone: a fallen body this session may search. Sent once when the
## body is registered, with what it still holds, and the id is the host's own, so
## the guest's screen and the host's takes name the same row.
## Host -> everyone: one arena event. State, props, spawns, drafts, keys and
## flashes all ride the same envelope, because they are all one director's
## decisions and a guest applies them in the order the host made them.
@rpc("authority", "call_remote", "reliable", 0)
func receive_roguelite(event: Dictionary) -> void:
	_note_host_rx()
	if typeof(event) != TYPE_DICTIONARY:
		return
	if world == null:
		return
	_apply_roguelite_event(event)


## Host -> guest (reliable Ch 2): time-critical enemy spell/boss/elite telegraphs
## isolated from Ch 0 chunks/spawns and Ch 3 cosmetic VFX bursts.
@rpc("authority", "call_remote", "reliable", 2)
func receive_telegraph(event: Dictionary) -> void:
	_note_host_rx()
	if typeof(event) == TYPE_DICTIONARY and world != null:
		_apply_roguelite_event(event)


## Host -> guest (reliable Ch 3): cosmetic signs, special shaft FX, and trails.
@rpc("authority", "call_remote", "reliable", 3)
func receive_fx(event: Dictionary) -> void:
	_note_host_rx()
	if typeof(event) == TYPE_DICTIONARY and world != null:
		_apply_roguelite_event(event)


## Host -> guest (unreliable Ch 4): high-frequency homing proc-dagger poses.
@rpc("authority", "call_remote", "unreliable", 4)
func receive_proc_motion(event: Dictionary) -> void:
	_note_host_rx()
	if typeof(event) == TYPE_DICTIONARY and world != null:
		_apply_roguelite_event(event)


func _apply_roguelite_event(event: Dictionary) -> void:
	if world == null:
		return
	if event.get("t") == "shot_rejected":
		if _role == "client" and event.field == _pose_field():
			_retire_nock(event.seq)
			_retire_prediction(_predicted_throws, event.seq)
		return
	if event.get("t") in ["sign_fx", "shaft_fx"]:
		if _role == "client":
			# Ordinary flights draw immediately, not on the special playout clock.
			# Parking their contact behind a sign would let them fly past the wearer.
			if event.t == "shaft_fx" and int(event.seq) < 0:
				_apply_shaft(event)
				return
			# Never park the local guest's OWN signs/ability shafts 120–250 ms
			# behind `view_tick`: the local predicted body is in present time!
			var local_pid := controller.player_for_peer(controller.local_peer_id) if controller != null else -1
			if local_pid > 0 and int(event.get("player_id", -1)) == local_pid \
					and not bool(event.get("hostile", false)):
				if event.t == "shaft_fx" and event.beat == "end":
					_pending_ends[int(event.seq)] = int(event.tick)
				_draw_sign(event)
				return
			# One reliable batch can contain both launch and terminal. Remember
			# the terminal before playout so a late batch can't resurrect a shaft.
			if event.t == "shaft_fx" and event.beat == "end":
				_pending_ends[int(event.seq)] = int(event.tick)
			event["deadline"] = Engine.get_physics_frames() + TICK_HZ / 4
			_pending_signs.append(event)
		return
	var run = world.get("roguelite")
	if run != null and run.has_method("apply_event"):
		run.apply_event(event)


func _flush_signs() -> void:
	if _pending_signs.is_empty():
		return
	var view := controller.view_tick() if controller != null else 0
	var now := Engine.get_physics_frames()
	while not _pending_signs.is_empty():
		var first := _pending_signs[0]
		if view > 0 and int(first.tick) > view and now < int(first.deadline):
			break
		_pending_signs.pop_front()
		_draw_sign(first)


func _draw_sign(event: Dictionary) -> void:
	if event.t == "shaft_fx":
		_apply_shaft(event)
	elif is_instance_valid(world.get("abilities")):
		world.abilities.apply_sign(event)


func send_roguelite_event(event: Dictionary) -> void:
	if _role != "host":
		return
	for peer_id in _guest_ids():
		_send_roguelite(event, peer_id)


## An answer to one player's world-space plaque selection; never hand a private
## redraw or choice receipt to another player looking at their own chest.
func send_roguelite_to(peer_id: int, event: Dictionary) -> void:
	if _role == "host" and _guest_ids().has(peer_id):
		_send_roguelite(event, peer_id)


func send_roguelite_request(request: Dictionary) -> void:
	if _role != "client":
		return
	roguelite_request.rpc_id(1, request)


## Guest -> host: one arena request, attributed on arrival by the sender's own
## id. The wire never lets a guest name another body as the doer.
@rpc("any_peer", "call_remote", "reliable", 0)
func roguelite_request(request: Dictionary) -> void:
	if _role != "host" or typeof(request) != TYPE_DICTIONARY:
		return
	var sender := multiplayer.get_remote_sender_id()
	if not _fielded.has(sender):
		return
	if world == null:
		return
	var run = world.get("roguelite")
	if run == null or not run.has_method("handle_request"):
		return
	if str(request.get("t", "")) == "sync":
		run.handle_request(sender, {"t": "sync"})
		return
	run.handle_request(sender, request)


@rpc("authority", "call_remote", "reliable", 0)
func receive_corpse(corpse_id: int, body_name: String, label: String, items: Array, at: Vector3) -> void:
	_note_host_rx()
	var vacuum = world.get("loot") if world != null else null
	if vacuum == null or not vacuum.has_method("import_corpse"):
		return
	vacuum.call("import_corpse", corpse_id, body_name, label, items, at)

## Host -> everyone: what that body holds now. An empty list is a stripped body.
@rpc("authority", "call_remote", "reliable", 0)
func receive_corpse_items(corpse_id: int, items: Array) -> void:
	_note_host_rx()
	var vacuum = world.get("loot") if world != null else null
	if vacuum == null or not vacuum.has_method("set_corpse_items"):
		return
	vacuum.call("set_corpse_items", corpse_id, items)

## Reliable and ordered with the spawn. Never guess which twin left the pile.
@rpc("authority", "call_remote", "reliable", 0)
func receive_drop_taken(drop_id: int) -> void:
	_note_host_rx()
	var pickup = _delivered_loot.get(drop_id)
	_delivered_loot.erase(drop_id)
	if is_instance_valid(pickup):
		pickup.collect()

## Tell the peers (or one late-joining peer) about a body the scene registered.
func report_corpse(corpse_id: int, peer_id: int = 0) -> void:
	if _role != "host" or corpse_id <= 0 or world == null:
		return
	var vacuum = world.get("loot")
	if vacuum == null or not vacuum.has_method("corpse_items"):
		return
	var items: Array = vacuum.call("corpse_items", corpse_id)
	if items.is_empty():
		return
	if not _has_peers():
		return
	if peer_id > 1:
		receive_corpse.rpc_id(peer_id, corpse_id, str(vacuum.call("corpse_name", corpse_id)),
			str(vacuum.call("corpse_label", corpse_id)), items,
			vacuum.call("corpse_position", corpse_id))
	else:
		receive_corpse.rpc(corpse_id, str(vacuum.call("corpse_name", corpse_id)),
			str(vacuum.call("corpse_label", corpse_id)), items,
			vacuum.call("corpse_position", corpse_id))

## Host: a body's record moved under the loot window. Only the host's copy emits
## this for a real take; a guest's copy is written by the RPC above and would
## otherwise echo the change back into the wire.
func _on_loot_corpse_changed(corpse_id: int, items: Array) -> void:
	if _role != "host" or not _has_peers():
		return
	# An empty list is `forget_corpse`; it travels as a take to nothing, and the
	# guest's row goes with it.
	receive_corpse_items.rpc(corpse_id, items)

## Host: any drop taken, by any player, leaves every screen at the same time. The
## guest that took it has already had its press answered; this is the removal.
func _on_loot_drop_taken(drop_id: int) -> void:
	_sent_loot.erase(drop_id)
	if _role == "host" and _has_peers():
		receive_drop_taken.rpc(drop_id)

## Bind the world's one vacuum to this peer. The guest only receives; the host
## only sends, so the same signal cannot bounce twice.
func _wire_world_loot() -> void:
	if world == null:
		return
	var vacuum = world.get("loot")
	if vacuum == null or not vacuum.has_signal("corpse_changed"):
		return
	if vacuum.has_signal("corpse_registered") \
			and not vacuum.corpse_registered.is_connected(report_corpse):
		vacuum.corpse_registered.connect(report_corpse)
	if not vacuum.corpse_changed.is_connected(_on_loot_corpse_changed):
		vacuum.corpse_changed.connect(_on_loot_corpse_changed)
	if vacuum.has_signal("drop_taken") and not vacuum.drop_taken.is_connected(_on_loot_drop_taken):
		vacuum.drop_taken.connect(_on_loot_drop_taken)

# --- internals: the host ---------------------------------------------------

func _broadcast_ownership() -> void:
	if _role != "host" or not _has_peers():
		return
	# A scene reload temporarily clears the controller. Wait for the new scene
	# before publishing ownership instead of erasing the guests' assignments.
	if controller == null or warband == null:
		return
	var own := ownership()
	var pos := _player_positions()
	if _closing_peers.is_empty():
		receive_ownership.rpc(own, _names, pos)
	else:
		for pid in connected_peers():
			if pid > 1:
				receive_ownership.rpc_id(pid, own, _names, pos)

func _player_positions() -> Dictionary:
	var positions := {}
	for peer_id: int in _players:
		var body = controller.body_for_peer(peer_id)
		if is_instance_valid(body):
			positions[peer_id] = body.global_position
	return positions

func _has_peers() -> bool:
	if _peer == null or multiplayer == null:
		return false
	if _closing_peers.is_empty():
		return not multiplayer.get_peers().is_empty()
	for pid in multiplayer.get_peers():
		if not _closing_peers.has(int(pid)):
			return true
	return false

func _spawn_peer(peer_id: int, player_id: int, at: Variant = null) -> void:
	if is_instance_valid(world) and world.has_method("spawn_peer"):
		world.spawn_peer(peer_id, player_id, at)
	else:
		controller.spawn_player(peer_id, player_id, at if at != null else Vector3.ZERO, _role != "client")


func _remove_peer(peer_id: int) -> void:
	if not is_instance_valid(controller) or controller.body_for_peer(peer_id) == null:
		return
	if is_instance_valid(world) and world.has_method("remove_peer"):
		world.remove_peer(peer_id)
	else:
		controller.remove_player(peer_id)
	var director = world.get("roguelite") if is_instance_valid(world) else null
	if director != null:
		director.peer_departed(peer_id)


func _sync_players(positions: Dictionary) -> void:
	if controller == null or warband == null or _role != "client":
		return
	_sync_local_peer()
	for peer_id in controller.possessing_peers():
		if not _players.has(peer_id):
			_remove_peer(peer_id)
	for peer_id: int in _players:
		var player_id: int = _players[peer_id]
		if controller.player_for_peer(peer_id) == player_id or not warband.roster.has(player_id):
			continue
		_spawn_peer(peer_id, player_id, positions.get(peer_id))
		var director = world.get("roguelite") if is_instance_valid(world) else null
		if director != null:
			director.peer_field_ready(peer_id)

## Refresh the guest's ENet ID after the handshake, before applying the ownership map.
func _sync_local_peer() -> void:
	if controller == null or _role != "client" or multiplayer == null:
		return
	var id := multiplayer.get_unique_id()
	if id > 0 and controller.local_peer_id != id:
		controller.local_peer_id = id

# --- internals: the wire ---------------------------------------------------

## The wire's heartbeat: one beat per simulation tick, on the physics clock.
##
## It used to ride the rendered frame with three float accumulators, and that is
## the seam this replaced. A send clock on the render frame is quantised to the
## frame: a 47 fps host produced 2-and-3-frame gaps for a 3-tick interval, fed
## every receiver's jitter estimator a wobble it then paid for in playout delay,
## and could not hold 20 Hz at all below 20 fps. Keyed on the tick number instead,
## the cadence is exact on every machine - and because the tick label is the step
## that produced the pose beside it, a hitch can no longer put a stale pose under
## a fresh number. A tick that never ran is a tick that was never sent; there is
## nothing to bank and nothing to replay.
func _physics_process(_delta: float) -> void:
	if _link.active():
		_link.drain()
	if _role == "client":
		_flush_signs()
		# Guests predict their own movement and receive host snapshots.
		_sync_local_peer()
		_tick_field_ready_retry()
		return
	if _role != "host" or controller == null or warband == null:
		return
	# The engine's physics frame, not the controller's simulation tick: the two
	# advance together (one per physics step), but the controller's counter only
	# runs while it has bodies spawned, and a host between worlds still has to
	# seat a guest and mirror a purse. The body stream is labelled with the
	# controller's tick because that is the number the rewind history is keyed on;
	# the mobs are labelled with this one. A combat batch carries both clocks
	# so receivers compare a health update only to the matching stream.
	var tick := Engine.get_physics_frames()
	if tick == _beat_tick:
		return
	_beat_tick = tick
	Perf.begin("net.session")
	_tick_session(tick)
	Perf.end()

func _tick_session(tick: int) -> void:
	if not _has_peers():
		return
	if shared_warband:
		Perf.begin("net.mirror")
		_tick_mirror(tick)
		Perf.end()
	if tick % SNAPSHOT_TICKS == 0:
		Perf.begin("net.snapshot")
		_send_snapshots()
		Perf.end()
	if tick % HEARTBEAT_TICKS == 0:
		if _closing_peers.is_empty():
			_stream(func(): receive_heartbeat.rpc(tick), 0, true, CH_STREAM)
		else:
			for pid in connected_peers():
				if pid > 1:
					_stream(func(): receive_heartbeat.rpc_id(pid, tick), pid, true, CH_STREAM)
	Perf.begin("net.world")
	_tick_world(tick)
	_flush_combat_receipts(tick)
	Perf.end()

# --- internals: the shared warband -------------------------------------------

func _on_warband_changed() -> void:
	if _role == "host" and shared_warband:
		_mirror_dirty = true

func _on_purse_changed() -> void:
	if _role == "host" and shared_warband:
		_purse_dirty = true

## Send the warband on the first change after a quiet spell, and at most every
## `MIRROR_TICKS` while it keeps changing. Pure gold ticks bypass full JSON
## serialization so loot/kill drops never serialize the whole warband 4x/sec.
func _tick_mirror(tick: int) -> void:
	if not _mirror_dirty and not _purse_dirty:
		return
	if tick - _mirror_tick < MIRROR_TICKS:
		return
	if not _mirror_dirty and _purse_dirty and _mirror_sent:
		_purse_dirty = false
		_mirror_tick = _beat_tick
		if warband != null:
			var gold_amount := warband.gold()
			if gold_amount != _mirror_gold:
				_mirror_gold = gold_amount
				receive_purse.rpc(gold_amount)
		return
	_push_warband()

## Send changed character records reliably before broadcasting the ownership map.
func _push_warband(force: bool = false) -> void:
	_mirror_dirty = false
	_purse_dirty = false
	_mirror_tick = _beat_tick
	if warband == null:
		return
	if is_instance_valid(world) and world.has_method("sync_field_inventories"): world.sync_field_inventories()
	var text := JSON.stringify(warband.to_dict())
	var gold_amount := warband.gold()
	# A change that does not change the books is not worth re-sending the whole
	# campaign: every guest would decode and rebuild it (`lend` -> `from_dict`),
	# which is a jump in the frame time for nothing. A guest arriving needs the
	# copy regardless, so the seat paths force it.
	if not force and _mirror_sent and text == _mirror_text:
		# The books are the same as the copy every guest already has; only the
		# purse moved (a kill, a sale), and one number is not a whole campaign
		# reload on every guest's screen.
		if gold_amount != _mirror_gold:
			_mirror_gold = gold_amount
			receive_purse.rpc(gold_amount)
		return
	_mirror_sent = true
	_mirror_text = text
	_mirror_gold = gold_amount
	_send_warband(text, gold_amount)

## Redress only for changed equipment, starter choices or either skill binding.
func _worn_signatures(target: WarbandState) -> Dictionary:
	var out := {}
	if controller == null:
		return out
	for actor in controller.bodies():
		var player_id := controller.player_of(actor)
		if player_id > 0 and target.roster.has(player_id):
			out[player_id] = _dressing_signature(target, player_id)
	return out

func _dressing_signature(target: WarbandState, player_id: int) -> String:
	return "%s|%s|%s|%s" % [str(target.roster.equipped_of(player_id)), str(target.roster.starter_picks_of(player_id)),
		target.skill_for(player_id), target.skill_for(player_id, true)]

func _redress(target: WarbandState, before: Dictionary, gear_tick: int = -1) -> void:
	if controller == null:
		return
	for key in before:
		var player_id := int(key)
		if target.roster.has(player_id) \
				and _dressing_signature(target, player_id) != str(before[key]):
			controller.refresh_gear(player_id)
			if gear_tick > 0:
				var actor = controller.body_of(player_id)
				if is_instance_valid(actor):
					actor.set_meta(&"gear_sync_tick", maxi(int(actor.get_meta(&"gear_sync_tick", -1)), gear_tick))

## Both directions use the same token, including campaign ground (floor zero).
func _pose_field() -> int:
	var run = world.get("roguelite") if is_instance_valid(world) else null
	return (_world_generation << 32) | (run.pose_field() if run != null else 0)

## Every body, named by the simulation tick it was stepped on - the number a
## guest's action names back and the host rewinds to (`arm_lag`).
func _send_snapshots() -> void:
	var tick := int(controller.sim_tick())
	var entries: Array = []
	for actor in controller.bodies():
		entries.append([controller.player_of(actor), actor.pack_body_snapshot()])
	if entries.is_empty():
		return
	var field := _pose_field()
	for batch in NetLimits.batches(entries, [tick, field]):
		if _closing_peers.is_empty():
			_stream(func(): receive_snapshot.rpc(tick, batch, field), 0, true, CH_STREAM)
		else:
			for pid in connected_peers():
				if pid > 1:
					_stream(func(): receive_snapshot.rpc_id(pid, tick, batch, field), pid, true, CH_STREAM)

# --- internals: the world --------------------------------------------------

## The world's clocks. Mobs and missiles are polled, not event-driven: a mob's
## pose only means "now", and a missile that was announced on the frame it was
## fired would arrive before the host's own first physics step moved it.
func _tick_world(tick: int) -> void:
	if world == null:
		return
	if tick % MOB_SEND_TICKS == 0:
		_send_mobs(tick)
	if tick % LOOT_SEND_TICKS == 0:
		_send_loot()
	# Flush newly launched missiles immediately on every physics tick (zero 50ms poll lag).
	_send_missiles()

func _send_mobs(tick: int) -> void:
	var peers := _guest_ids()
	if peers.is_empty():
		return
	# One snapshot of every living guard, taken once and shared by every peer.
	# The stream used to call `snapshot()` (a ten-key dictionary, two Vector4s)
	# once per guard *per guest*, then hash it twice per guest and encode it once
	# per guest to size the batch and again in the RPC. Two peers was two copies
	# of the same authority state; eight was eight.
	# Every guest body, once: a guard outside every player's release band is not in
	# any stream this tick, so its snapshot is not built at all.
	var points := PackedVector3Array()
	for peer_id in peers:
		points.append_array(_positions_of(_peer_bodies(peer_id)))
	var candidates := _mob_candidates(points)
	# A death is a one-shot fact. Left in the unreliable batch, one lost datagram
	# leaves the guest with a living copy of a body the host buried; the reliable
	# channel makes the corpse appear on every screen even across a hitch. Every
	# stream is per guest, because every guest is only told about its own ground.
	for peer_id in peers:
		_stream_mobs_to(peer_id, tick, candidates)

## Every living guard's state and position, once per send tick. `stamp` is the
## change detector (a state hash, computed once instead of once per peer) and
## `size` is the encoded bytes of `[name, state]`, measured once so a peer's
## batches can be cut without re-encoding.
func _mob_candidates(points: PackedVector3Array) -> Array:
	var out: Array = []
	for guard in _world_guards():
		if not is_instance_valid(guard) or not guard is Node3D or not _mob_living(guard):
			continue
		if not guard.has_method("snapshot"):
			continue
		var at: Vector3 = (guard as Node3D).global_position
		if not _near_points(at, points, MOB_RELEASE_METRES):
			continue
		var state: Variant = _mob_state(guard)
		if typeof(state) != TYPE_DICTIONARY:
			continue
		var mob_name := str((guard as Node).name)
		out.append({
			"name": mob_name,
			"pos": at,
			"state": state,
			"stamp": state.hash(),
			"size": NetLimits.size([mob_name, state]),
		})
	return out

## The entries worth sending to this peer: one that changed since its last copy,
## or all of them on a refresh. `book` is the peer's own last-stamp table, so a
## calm body costs one integer compare instead of a recursive dictionary hash.
## Returns `{entries, sizes}`: the `[name, state]` pairs and the encoded size each
## candidate already measured.
func _changed_candidates(candidates: Array, refresh: bool, book: Dictionary) -> Dictionary:
	var changed: Array = []
	var sizes := PackedInt32Array()
	for candidate in candidates:
		var mob_name := str(candidate.name)
		var stamp := int(candidate.stamp)
		if not refresh and book.has(mob_name) and int(book[mob_name]) == stamp:
			continue
		book[mob_name] = stamp
		changed.append([mob_name, candidate.state])
		sizes.append(int(candidate.size))
	return {"entries": changed, "sizes": sizes}

## One guest's mob stream: the bodies within `MOB_REACH_METRES` of *that peer's*
## own body, everything it is already being told about out to
## `MOB_RELEASE_METRES`, the changes since its last batch, and a reliable name for
## every body that just left it.
func _stream_mobs_to(peer_id: int, tick: int, candidates: Array) -> void:
	var book: Dictionary = _mob_sent_by_peer.get(peer_id, {})
	if not book is Dictionary:
		book = {}
	_mob_sent_by_peer[peer_id] = book
	var known: Dictionary = _mob_live.get(peer_id, {})
	if not known is Dictionary:
		known = {}
	var bodies := _peer_bodies(peer_id)
	var points := _positions_of(bodies)
	var field := _pose_field()
	var deaths := _collect_death_states(points, _dead_book(peer_id), known)
	# Death replaces the last live state. A leave on the same tick would
	# immediately hide that corpse, or beat its death packet to the guest.
	for entry in deaths:
		known.erase(entry[0])
		book.erase(entry[0])
	for batch in NetLimits.batches(deaths, [tick, field]):
		_stream(func(): receive_mob_deaths.rpc_id(peer_id, tick, batch, field), peer_id, false, CH_COMBAT)
	var live := {}
	var streamed: Array = []
	for candidate in candidates:
		var mob_name := str(candidate.name)
		if not _near_points(candidate.pos, points, MOB_REACH_METRES):
			# A body on the release band stays until it leaves it: no flapping at
			# the edge of a reach.
			if not known.has(mob_name) or not _near_points(candidate.pos, points,
					MOB_RELEASE_METRES):
				continue
		live[mob_name] = true
		streamed.append(candidate)
	var left := mob_leaves(known, live)
	for mob_name in left:
		# Forgotten with the announcement: a body that walks back into reach must
		# be sent again even if it has not moved a millimetre since.
		book.erase(mob_name)
	if not left.is_empty():
		for batch in NetLimits.batches(left, [tick, field]):
			_stream(func(): receive_mob_leaves.rpc_id(peer_id, tick, batch, field), peer_id, false, CH_COMBAT)
	_mob_live[peer_id] = live
	if streamed.is_empty():
		return
	# A crowded hall is thirty calm bodies twice over; re-sending each one's whole
	# state fifteen times a second is the traffic that turns walking through it
	# into a stutter. Only what changed goes out, with a full copy once a second so
	# a lost delta cannot leave a mob frozen for good.
	var delta := _changed_candidates(streamed, tick % MOB_REFRESH_TICKS == 0, book)
	var changed: Array = delta.entries
	if changed.is_empty():
		return
	for batch in NetLimits.batches(changed, [tick, field], delta.sizes):
		_stream(func(): receive_mobs.rpc_id(peer_id, tick, batch, field), peer_id, true, CH_STREAM)

## The names in a peer's stream that the live set no longer names: what that
## guest is told to put down. Pure, so the wire contract is driveable without a
## socket.
static func mob_leaves(known: Dictionary, live: Dictionary) -> Array:
	var out: Array = []
	for mob_name in known:
		if not live.has(mob_name):
			out.append(mob_name)
	return out

## A guest may receive transient run events only after its world exists.
func _guest_ids() -> Array:
	return _fielded.keys()

## Reloads allocate seats before the guests have finished rebuilding their worlds.
func is_seated_guest(peer: int) -> bool:
	return _role == "host" and peer > 1 and _players.has(peer)

func is_fielded_guest(peer: int) -> bool:
	return _role == "host" and _fielded.has(peer)

## A dead player watches a living teammate. Stream the party's ground until
## that player can move again, not just the ground around their corpse.
func _peer_bodies(peer_id: int) -> Array:
	var bodies: Array = []
	if controller != null:
		var actor: Variant = controller.body_for_peer(peer_id)
		if is_instance_valid(actor) and actor.alive:
			bodies.append(actor)
	if bodies.is_empty() and world != null:
		var listed: Variant = world.get("bodies")
		if listed is Array:
			return listed
	return bodies

## The corpse book of one peer, made on first use.
func _dead_book(peer_id: int) -> Dictionary:
	var book: Variant = _dead_sent.get(peer_id, null)
	if book is Dictionary:
		return book
	var fresh := {}
	_dead_sent[peer_id] = fresh
	return fresh

## The entries worth sending: one that changed since the last copy, or all of
## them on a refresh. `book` is the peer's own last-copy table; `null` means the
## shared one, for a caller with no peer behind it. Public so the unit regression
## can drive the rule without a socket.
func changed_mob_entries(entries: Array, refresh: bool, book: Variant = null) -> Array:
	var memo: Dictionary = _mob_sent if book == null else book
	var changed: Array = []
	for entry in entries:
		if typeof(entry) != TYPE_ARRAY or (entry as Array).size() < 2:
			continue
		var mob_name := str(entry[0])
		var state: Variant = entry[1]
		if not refresh:
			var previous: Variant = memo.get(mob_name, null)
			if previous is Dictionary and state is Dictionary \
					and previous.hash() == state.hash():
				continue
		memo[mob_name] = state
		changed.append(entry)
	return changed

## Host -> everyone: bodies that stopped being alive. Reliable on Ch 1 so a
## dropped pose or Ch 0 chunk transfer can never leave a ghost standing.
@rpc("authority", "call_remote", "reliable", 1)
func receive_mob_deaths(tick: int, states: Array, field: int) -> void:
	_note_host_rx()
	if field == _pose_field():
		apply_mob_states(tick, states)

## A guard that has died is no longer "living", so the collector above stops
## naming it - but a replica still has to see it fall. Any mob already in the
## peer's `known` live set ALWAYS receives its death regardless of distance so
## fast-moving players never leave behind orphaned living ghosts; corpses the
## peer never saw alive are marked `silent` so approaching an old battlefield
## settles them without playing phantom death screams.
func _collect_death_states(points: PackedVector3Array, sent: Variant = null,
		known: Dictionary = {}) -> Array:
	var out: Array = []
	if world == null:
		return out
	var book: Dictionary = _dead_sent if sent == null else sent
	for source in _world_dead_lists():
		for guard in source:
			if not is_instance_valid(guard) or not guard is Node3D:
				continue
			if not guard.has_method("snapshot") or _mob_living(guard):
				continue
			var guard_name := str((guard as Node).name)
			var was_known := not known.is_empty() and known.has(guard_name)
			var at: Vector3 = (guard as Node3D).global_position
			if not was_known and not _near_points(at, points, MOB_REACH_METRES):
				continue
			# A new run reuses wave names. Only this exact corpse was sent.
			var instance: int = guard.get_instance_id()
			if book.get(guard_name) == instance:
				continue
			book[guard_name] = instance
			var snap: Variant = guard.call("snapshot")
			if not was_known and not known.is_empty() and snap is Dictionary:
				snap = (snap as Dictionary).duplicate()
				snap["silent"] = true
			out.append([guard_name, snap])
	return out


## Every list a lost body can be on this level: the world's hostiles, and the
## corpses kept beside them - the frontier's own, and the run director's, which is
## where a body that has been taken off `guards` actually is. The lists are handed
## back by reference: the hostile list holds a hall's worth of bodies and this runs
## once a mob tick for every peer.
func _world_dead_lists() -> Array:
	var lists: Array = [_world_guards()]
	if world == null:
		return lists
	_push_corpse_list(lists, world)
	var run = world.get("roguelite")
	if run != null and run != world:
		_push_corpse_list(lists, run)
	return lists


func _push_corpse_list(lists: Array, owner) -> void:
	var corpses: Variant = owner.get("corpses")
	if corpses is Array and not (corpses as Array).is_empty():
		lists.append(corpses)

func _send_loot() -> void:
	for entry in collect_new_loot():
		receive_loot.rpc(str(entry[0]), entry[1], int(entry[2]), str(entry[3]), str(entry[4]), str(entry[5]))

func _send_missiles() -> void:
	for entry in collect_new_missiles():
		var origin: Vector3 = entry[0]
		var heading: Vector3 = entry[1]
		var speed := float(entry[2])
		var key := int(entry[3])
		if key > 0:
			_stream(func(): receive_throw.rpc(entry), 0, false, CH_FX)
		else:
			var bolt: bool = entry.size() >= 5 and bool(entry[4])
			var meta: Dictionary = entry[5] if entry.size() >= 6 and entry[5] is Dictionary else {}
			if meta.is_empty():
				_stream(func(): receive_arrow.rpc(origin, heading, speed, key, bolt), 0, false, CH_FX)
			else:
				_stream(func(): receive_arrow.rpc(origin, heading, speed, key, bolt, meta), 0, false, CH_FX)
	if not _homing_shafts.is_empty() and Engine.get_physics_frames() % (2 * MISSILE_SEND_TICKS) == 0:
		var tick := controller.sim_tick()
		var stale_keys: Array = []
		for key: int in _homing_shafts:
			var shaft: ArrowScript = _homing_shafts[key]
			if not is_instance_valid(shaft) or not shaft.flying:
				stale_keys.append(key)
				continue
			var at := shaft.global_position
			var v := shaft.velocity
			_stream(func(): receive_shaft_course.rpc(key, tick, at, v), 0, true, CH_STREAM)
		for key in stale_keys:
			_homing_shafts.erase(key)

func _world_guards() -> Array:
	if world == null:
		return []
	var guards: Variant = world.get("guards")
	if guards is Array:
		return guards
	return []

## `tick` names the stream tick an apply is running for, so one build of the
## name table serves a whole batch: a hall holds three hundred guards and a batch
## names sixty of them, and a scan per name is sixty scans of the same list.
func _guard_named(guard_name: String, tick: int = -1):
	if guard_name.is_empty():
		return null
	if tick >= 0:
		return _guards_for(tick).get(guard_name, null)
	for guard in _world_guards():
		if not is_instance_valid(guard) or not guard is Node:
			continue
		if str((guard as Node).name) == guard_name:
			return guard
	return null

## Name -> guard for one stream tick.
func _guards_for(tick: int) -> Dictionary:
	if tick == _guards_stamp:
		return _guards_by_name
	_guards_stamp = tick
	_guards_by_name.clear()
	for guard in _world_guards():
		if is_instance_valid(guard) and guard is Node:
			_guards_by_name[str((guard as Node).name)] = guard
	return _guards_by_name

## A guard with no `alive` property is still treated as living: the wire must not
## silently hide a class this build does not recognise, and the regression's
## snapshot-less guard is skipped for the right reason (no snapshot), not this one.
func _mob_living(guard) -> bool:
	if guard == null or not is_instance_valid(guard):
		return false
	var alive: Variant = guard.get("alive")
	return alive == null or bool(alive)

func _near_any_body(point: Vector3, bodies: Array, limit_metres: float) -> bool:
	if bodies.is_empty():
		return false
	var reach := maxf(limit_metres, 0.0)
	reach *= reach
	for body in bodies:
		if not is_instance_valid(body) or not body is Node3D:
			continue
		if (body as Node3D).global_position.distance_squared_to(point) <= reach:
			return true
	return false

## The body positions a peer's reach is measured from, read once per send tick.
## A guard is 200 points against 8 bodies; asking each point for each body's
## `global_position` again was the send tick's dominant term.
static func _positions_of(bodies: Array) -> PackedVector3Array:
	var points := PackedVector3Array()
	points.resize(bodies.size())
	for index in bodies.size():
		var body = bodies[index]
		if is_instance_valid(body) and body is Node3D:
			points[index] = (body as Node3D).global_position
		else:
			points[index] = Vector3.INF
	return points

## Whether `point` is within `limit_metres` of any of the peer's bodies. Pure
## floating point over a packed array: no node, no array, no call per body.
static func _near_points(point: Vector3, points: PackedVector3Array,
		limit_metres: float) -> bool:
	var reach := maxf(limit_metres, 0.0)
	reach *= reach
	for other in points:
		if other.distance_squared_to(point) <= reach:
			return true
	return false

## Mark the guards that already exist as replicas on a guest: the host owns
## every mob's brain and every kill.
func _wire_world_guards() -> void:
	if _role != "client":
		return
	for guard in _world_guards():
		_mark_replica(guard)

## A mob the world adds after the hand-off - a ring that wakes, a wave that
## spawns - still has to be a replica on a guest.
func _on_world_node_added(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if _role == "host" and node is ThrownScript and node.flying and node.authoritative_damage \
			and is_instance_valid(world) and world.is_ancestor_of(node):
		node.impacted.connect(_throw_impact.bind(node), CONNECT_ONE_SHOT)
	if _role == "host" and node is ArrowScript and node.flying and node.authoritative_damage \
			and is_instance_valid(world) and world.is_ancestor_of(node):
		if is_instance_valid(node.shooter) and node.shooter.has_meta(&"admin_practice"):
			node.set_meta(&"practice_epoch", world.roguelite.practice.run_seed)
		if not node.ability_id.is_empty() or node.has_meta(&"practice_epoch"):
			node.special_launched.connect(_on_special_launch.bind(node), CONNECT_ONE_SHOT)
		else:
			# Observe at birth: a close-range hit can precede the first scan,
			# and ordinary hits on walls/mobs/shields/pierces/bounces must end
			# or redirect the guest mirror instead of flying through walls for 8s.
			var ordinary_key := -node.get_instance_id()
			node.body_embedded.connect(_shaft_embedded.bind(node, ordinary_key), CONNECT_ONE_SHOT)
			node.impacted.connect(_shaft_impact.bind(node, ordinary_key))
			node.tree_exiting.connect(_shaft_exit.bind(node, ordinary_key), CONNECT_ONE_SHOT)
	if _role != "client":
		return
	# `node_added` fires before `_ready`, so the group may not be joined yet; the
	# snapshot surface is the same contract and is present from construction.
	if node.has_method("apply_snapshot") or node.is_in_group(WILD_MOB_GROUP):
		_mark_replica(node)

func _mark_world_replicas() -> void:
	for guard in _world_guards():
		_mark_replica(guard)

func _mark_replica(guard) -> void:
	if guard == null or not is_instance_valid(guard) or not guard is Node:
		return
	# The one switch every wilderness mob already honours: its physics frame
	# returns before any AI, and `apply_snapshot` is the sole writer of pose.
	# `mark_replica` also hides the copy until the host proves it exists here,
	# which is what keeps a guest from seeing a mob the host already killed.
	if guard.has_method("mark_replica"):
		guard.call("mark_replica")
	else:
		(guard as Node).set("replica", true)

func _watch_world_tree() -> void:
	if _world_watch or not is_inside_tree():
		return
	var tree := get_tree()
	if tree == null:
		return
	if not tree.node_added.is_connected(_on_world_node_added):
		tree.node_added.connect(_on_world_node_added)
	_world_watch = true

func _unwatch_world_tree() -> void:
	if not _world_watch:
		return
	_world_watch = false
	if not is_inside_tree():
		return
	var tree := get_tree()
	if tree != null and tree.node_added.is_connected(_on_world_node_added):
		tree.node_added.disconnect(_on_world_node_added)

func _detach_world() -> void:
	_unwatch_world_tree()
	if is_in_group(Sounds.FIELD_SOUND_SENDERS):
		remove_from_group(Sounds.FIELD_SOUND_SENDERS)
	world = null
	_reset_world_trackers()
	_sync_receipt_mode()

func _reset_world_trackers() -> void:
	armory_wire = ArmoryWire.new()
	_sent_loot.clear()
	_sent_missiles.clear()
	_dead_sent.clear()
	_delivered_loot.clear()
	_delivered_arrows.clear()
	for copy in _throw_mirrors.values():
		if is_instance_valid(copy):
			copy.queue_free()
	_throw_mirrors.clear()
	_ended_throws.clear()
	_shaft_launches = NetReplication.ReceiptWindow.new()
	for mirror in _shaft_mirrors.values():
		if is_instance_valid(mirror):
			mirror.queue_free()
	_shaft_mirrors.clear()
	_homing_shafts.clear()
	_retained_embeds.clear()
	_delivered_embeds.clear()
	_shaft_contacts.clear()
	_pending_signs.clear()
	_pending_ends.clear()
	clear_predictions()
	_mob_live.clear()
	_mob_sent_by_peer.clear()
	_mob_sent.clear()
	_guards_by_name.clear()
	_corpses_by_name.clear()
	_guards_stamp = -1
	_corpses_stamp = -1

## Book a payload that has been spawned, evicting only the oldest key (FIFO)
## when full so recent deduplication history is never wiped all at once.
func _remember(book: Dictionary, key: Variant) -> void:
	if book.has(key):
		return
	while book.size() >= DELIVERY_BOOK_CAP:
		for oldest in book:
			book.erase(oldest)
			break
	book[key] = true

func _wire_signals() -> void:
	if _signals_wired or multiplayer == null:
		return
	_signals_wired = true
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

func _unwire_signals() -> void:
	if not _signals_wired or multiplayer == null:
		return
	_signals_wired = false
	if multiplayer.peer_connected.is_connected(_on_peer_connected):
		multiplayer.peer_connected.disconnect(_on_peer_connected)
	if multiplayer.peer_disconnected.is_connected(_on_peer_disconnected):
		multiplayer.peer_disconnected.disconnect(_on_peer_disconnected)
	if multiplayer.connected_to_server.is_connected(_on_connected):
		multiplayer.connected_to_server.disconnect(_on_connected)
	if multiplayer.connection_failed.is_connected(_on_connection_failed):
		multiplayer.connection_failed.disconnect(_on_connection_failed)
	if multiplayer.server_disconnected.is_connected(_on_server_disconnected):
		multiplayer.server_disconnected.disconnect(_on_server_disconnected)

func _teardown() -> void:
	_unwire_signals()
	_detach_world()
	if controller != null and is_instance_valid(controller):
		controller.lag_tracking = false
		controller.clear_lag_history()
	if _peer != null:
		_peer.close()
		_peer = null
	if multiplayer != null:
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_names.clear()
	_identities.clear()
	_world_generation = 0
	_fielded.clear()
	_last_positions.clear()
	_field_reported = false
	_field_acked_generation = -1
	_field_retry_msec = 0
	_field_retries = 0
	_last_host_rx_msec = 0
	_reject_reason = ""
	_closing_peers.clear()
	_chunk_inbox.clear()
	_mob_sent.clear()
	_mirror_sent = false
	_mirror_dirty = false
	_purse_dirty = false
	_mirror_text = ""
	_mirror_gold = -1
	_mirror_tick = -10 ** 9
	_beat_tick = -1
	_sync_receipt_mode()

func _configure_peer_timeout(peer_id: int) -> void:
	if _peer == null or peer_id <= 0:
		return
	var packet_peer := _peer.get_peer(peer_id)
	if packet_peer != null:
		packet_peer.set_timeout(PEER_TIMEOUT_LIMIT, PEER_TIMEOUT_MIN_MS, PEER_TIMEOUT_MAX_MS)

func _tick_field_ready_retry() -> void:
	if not _field_reported or controller == null or not _has_peers():
		return
	if _field_acked_generation == _world_generation:
		_field_reported = false
		return
	if _field_retries >= FIELD_READY_MAX_RETRIES:
		_field_reported = false
		_log_net("client_field_ready_exhausted", {"peer": controller.local_peer_id, "gen": _world_generation}, true)
		_end("Could not synchronize with the host world. Please rejoin.")
		return
	var now := Time.get_ticks_msec()
	if now < _field_retry_msec:
		return
	_field_retries += 1
	_field_retry_msec = now + FIELD_READY_RETRY_MS
	_log_net("client_field_ready_retry", {"peer": controller.local_peer_id, "attempt": _field_retries, "gen": _world_generation})
	field_ready.rpc_id(1, _world_generation)

func _log_net(event_name: String, data: Dictionary = {}, warn: bool = false) -> void:
	if not is_inside_tree():
		return
	var logger := get_node_or_null("/root/Log")
	if logger == null or not logger.has_method("event"):
		return
	logger.event("net", event_name, data, logger.LEVEL_WARN if warn else logger.LEVEL_INFO)

func _on_connected() -> void:
	_configure_peer_timeout(1)
	_sync_local_peer()
	_note_host_rx()
	_reject_reason = ""
	_log_net("client_connected", {"peer": multiplayer.get_unique_id()})
	var identity: String = get_node("/root/NetCache").guest_identity()
	announce.rpc_id(1, _player_name, identity.sha256_text(),
		PROTOCOL_VERSION, _wire_schema, room_password)

func _on_peer_connected(peer_id: int) -> void:
	_configure_peer_timeout(peer_id)
	_log_net("peer_connected", {"role": _role, "peer": peer_id})
	# Somebody can now send us an action, so the host starts keeping the frames it
	# would be rewound into. A solo party keeps none.
	if _role == "host" and controller != null and not controller.lag_tracking:
		controller.clear_lag_history()
		controller.lag_tracking = true
	_sync_receipt_mode()
	peer_joined.emit(peer_id)

func _on_peer_disconnected(peer_id: int) -> void:
	_closing_peers.erase(peer_id)
	var was_fielded := _fielded.has(peer_id)
	_log_net("peer_disconnected", {"role": _role, "peer": peer_id, "was_fielded": was_fielded}, true)
	armory_wire.seen.erase(peer_id)
	_fielded.erase(peer_id)
	_players.erase(peer_id)
	_remove_peer(peer_id)
	if _role == "host" and controller != null and connected_peers().size() <= 1:
		controller.lag_tracking = false
	_names.erase(peer_id)
	_identities.erase(peer_id)
	# A later connection must not inherit the departed peer's replication history.
	_mob_live.erase(peer_id)
	_mob_sent_by_peer.erase(peer_id)
	_dead_sent.erase(peer_id)
	if _role == "host":
		_broadcast_ownership()
	_sync_receipt_mode()
	peer_left.emit(peer_id)

func _on_connection_failed() -> void:
	_log_net("connection_failed", {"role": _role}, true)
	_end("Could not join.")

func _on_server_disconnected() -> void:
	_log_net("server_disconnected", {"role": _role}, true)
	if _role == "offline":
		return
	_end(_reject_reason if not _reject_reason.is_empty() else "The host left.")

func _end(reason: String) -> void:
	var was := _role
	_role = "offline"
	for peer_id: int in _players:
		_remove_peer(peer_id)
	_teardown()
	_players.clear()
	if was != "offline":
		role_changed.emit(_role)
		session_ended.emit(reason)
