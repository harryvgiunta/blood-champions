class_name PossessionSync
extends Node
## Numbered movement frames and reliable action intents for the sender's character.
const NetReplication = preload("res://scripts/net_replication.gd")

## Untyped so the controller and this script do not preload each other.
var controller

## The high-frequency uplink: what this soul sends to the host, held for the
## simulated link when one was asked for (`NetReplication.requested_link`).
var _link = NetReplication.LagQueue.new()
## Simulated jitter can reorder due times before packets even reach ENet.
## A reliable action still has to leave in order (not button-up, then down).
var _reliable_actions: Array[Callable] = []

func setup(possession_controller) -> void:
	controller = possession_controller
	# One direction of a simulated link: this peer's intents take `lag` seconds to
	# leave, and the host's answers take it to come back, which is a round trip.
	var asked := NetReplication.requested_link()
	_reliable_actions.clear()
	_link.configure(asked.x, asked.y, asked.z, NetReplication.requested_burst())


## The simulated link's own clock. A deferred packet lands on the physics frame
## the link would have delivered it on, so the 60 Hz intents keep their cadence.
func _physics_process(_delta: float) -> void:
	if _link.active():
		_link.drain()

## 1 is the host in ENet, and an offline game is its own host.
func is_host() -> bool:
	return multiplayer == null or multiplayer.get_unique_id() == 1

# --- intents ---------------------------------------------------------------

# Bound by WarbandSession. Capture before simulated lag, never at delivery.
var field_token: Callable

func _shoulder() -> int:
	return controller.camera_rig.side if controller.camera_rig != null else 1

## Client -> host movement frame for the body that peer is inside. The frame's
## number, the tick its owner was drawing and the three frames behind it ride
## along, so the host simulates exactly the intents that peer recorded.
@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func move_input(player_id: int, direction: Vector2, running: bool, point: Variant,
		origin: Variant, seq: int, view: int, history: Array, jump: int, shoulder: int, field: int, strafing: bool) -> void:
	if not is_host() or not _owns_player(player_id) or seq < 0 or field != field_token.call():
		return
	controller.apply_move(player_id, direction, running, point, origin, seq, view, history, jump, shoulder, strafing)

## Client -> host combat verb. Only the host resolves damage, parry or stamina,
## so a guest can never invent its own hit - and `view` is the tick that guest
## was drawing, which is the frame the host resolves the blow against.
@rpc("any_peer", "call_remote", "reliable", 0)
func action_input(player_id: int, action: String, value: Variant, origin: Variant,
		view: int, shoulder: int, field: int) -> void:
	if not is_host() or action == "jump" or not _owns_player(player_id) or field != field_token.call():
		return
	var ok: bool = controller.apply_action(player_id, action, value, origin, view, shoulder)
	if action == "loot_stuck":
		var flow = get_node("/root/GameFlow")
		if flow.session != null:
			flow.session.send_interaction_reply(multiplayer.get_remote_sender_id(), {"kind": "loot_stuck", "ok": ok})

## This peer's own frame, on its way to the host.
func send_move(player_id: int, direction: Vector2, running: bool, point: Variant,
		origin: Variant, seq: int, view: int, history: Array, jump: int, strafing: bool) -> void:
	if is_host() or multiplayer == null or not multiplayer.has_multiplayer_peer():
		return
	var shoulder := _shoulder()
	var field: int = field_token.call()
	# A move frame travels `unreliable_ordered`, so a real link may lose it and the
	# simulated one may too; a combat verb below is `reliable` and never is.
	var guarded := func():
		# Held past the handshake: the socket may be gone by the time it is due.
		if multiplayer == null or not multiplayer.has_multiplayer_peer() \
				or multiplayer.get_peers().is_empty():
			return
		move_input.rpc_id(1, player_id, direction, running, point, origin, seq, view, history, jump, shoulder, field, strafing)
	_link.defer(guarded, true, 1, 1)

func send_action(player_id: int, action: String, value: Variant, origin: Variant,
		view: int) -> void:
	if is_host() or multiplayer == null or not multiplayer.has_multiplayer_peer():
		return
	var shoulder := _shoulder()
	var field: int = field_token.call()
	var guarded := func():
		if multiplayer == null or not multiplayer.has_multiplayer_peer() \
				or multiplayer.get_peers().is_empty():
			return
		action_input.rpc_id(1, player_id, action, value, origin, view, shoulder, field)
	if _link.active():
		_reliable_actions.append(guarded)
		_link.defer(_send_next_action, false, 1, 0)
	else:
		guarded.call()

func _send_next_action() -> void:
	var send: Callable = _reliable_actions.pop_front()
	send.call()

func _owns_player(player_id: int) -> bool:
	return player_id > 0 and controller != null \
		and controller.player_for_peer(multiplayer.get_remote_sender_id()) == player_id
