class_name ReviveChannel
extends Node
## A human can revive a nearby downed teammate with one uninterrupted hold.

signal complete(reviver_peer: int, target)
signal cancelled(reviver_peer: int, target, reason: String)
signal progressed(reviver_peer: int, target, progress: float)
## A network hold must be identifiable even after either body has left the tree.
## An empty reason means the target was revived.
signal resolved(reviver_peer: int, request_id: int, target_peer: int, reason: String)

const Contracts = preload("res://scripts/warband/warband_contracts.gd")

## Why a channel broke. The scene turns these into one line of feedback.
const REASON_RELEASED := "released"
const REASON_NOT_DOWNED := "not_downed"
const REASON_OUT_OF_REACH := "out_of_reach"
const REASON_DEAD := "dead"
const REASON_REVIVER_DOWNED := "reviver_downed"
const REASON_REVIVER_LOST := "reviver_lost"
const REASON_BLOCKED := "blocked"
const REASON_HURT := "hurt"

## The bodies this channel may inspect. The reviver's own body is found here by
## matching `peer_id`, so a caller never has to hand in two nodes per channel.
var bodies: Array = []
## How close a human must stand; the contract's reach, adjustable for a scene
## that enlarges its bodies.
var reach := Contracts.REVIVE_REACH

var _channels: Dictionary = {}
var _touch_query := PhysicsRayQueryParameters3D.new()

func _init() -> void:
	_touch_query.collision_mask = 1 # World solids, not the participants' capsules.
	_touch_query.hit_from_inside = true

func set_bodies(list: Array) -> void:
	bodies = list

## Open a channel from `reviver_peer` onto `target_actor`. Refused - with no
## channel left behind - when the target is not a downed body, is out of reach or
## is already dead.
func begin(reviver_peer: int, target_actor, request_id: int = 0) -> bool:
	if reviver_peer <= 0:
		# Peer 0 is the router's "nobody": no body answers to it.
		return false
	return _begin(reviver_peer, body_of(reviver_peer), target_actor, request_id)

func _begin(peer: int, actor, target, request_id: int) -> bool:
	var slack := 0.45 if peer > 1 else 0.0
	if not bodies.has(actor) or not bodies.has(target) or not _break_reason(actor, target, slack).is_empty():
		cancel(peer)
		return false
	if actor_of(peer) == actor and target_of(peer) == target and _channels[peer].id == request_id:
		return true
	cancel(peer)
	var hser: Variant = actor.get("_hit_serial")
	_channels[peer] = {"actor": actor, "target": target, "elapsed": 0.0, "health": actor.health,
		"hit_serial": int(hser) if hser != null else 0,
		"id": request_id, "target_peer": target.peer_id}
	return true


## Explain why `reviver_peer` cannot start a revive on `target_actor` right now.
func refuse_reason(reviver_peer: int, target_actor) -> String:
	var actor = body_of(reviver_peer)
	if not bodies.has(actor):
		return REASON_REVIVER_LOST
	if not bodies.has(target_actor):
		return REASON_DEAD
	return _break_reason(actor, target_actor, 0.45 if reviver_peer > 1 else 0.0)

## Button-up for one press cannot interrupt a later hold, even on the same body.
func release(peer: int, request_id: int, target_peer: int) -> bool:
	# Legacy boolean holds have neither a request id nor a named patient.
	if not _channels.has(peer) or _channels[peer].id != request_id \
			or (request_id > 0 and _channels[peer].target_peer != target_peer):
		return false
	cancel(peer)
	return true

## Advance every open channel. Out-of-reach and downed revivers cancel their own
## channel; a completed channel stands the target up through
## `ArenaActor.revive_from_downed()` and emits `complete`.
##
## Returns `{progress: {peer: 0..1}, revived: [target...]}` so a scene can draw
## every ring and swing the camera in one pass.
func tick(delta: float) -> Dictionary:
	var status := {}
	var revived: Array = []
	for peer in _channels.keys():
		if not _channels.has(peer):
			continue
		var channel: Dictionary = _channels[peer]
		var target = channel.target
		var reviver = channel.actor
		var reason := _break_reason(reviver, target)
		if reason.is_empty():
			var cur_hs: Variant = reviver.get("_hit_serial")
			var hs := int(cur_hs) if cur_hs != null else 0
			if int(reviver.peer_id) != int(peer) or target.peer_id != channel.target_peer \
					or not bodies.has(reviver) or not bodies.has(target):
				reason = REASON_REVIVER_LOST
			elif float(reviver.health) < float(channel.health) or hs > int(channel.get("hit_serial", 0)):
				reason = REASON_HURT
			channel.health = reviver.health
			channel.hit_serial = hs
		if reason != "":
			_cancel(peer, channel, reason)
			continue
		channel.elapsed = float(channel.elapsed) + maxf(delta, 0.0)
		var ratio := clampf(float(channel.elapsed) / Contracts.REVIVE_CHANNEL_SECONDS, 0.0, 1.0)
		# A frame-by-frame clock lands a hair either side of the fifth second, so
		# completion is read within a millisecond (`DownedRules.CLOCK_SLACK`).
		# 4.9 seconds is still nowhere near it.
		if float(channel.elapsed) >= Contracts.REVIVE_CHANNEL_SECONDS - DownedRules.CLOCK_SLACK:
			# Drop the channel before standing the body up: a revive that fired a
			# signal back into `begin()` would otherwise find itself still open.
			_channels.erase(peer)
			target.revive_from_downed()
			revived.append(target)
			if channel.id > 0:
				resolved.emit(peer, channel.id, channel.target_peer, "")
			complete.emit(int(peer), target)
			# Cleanly resolve any other concurrent reviver on the same patient
			# instead of failing them next tick with REASON_NOT_DOWNED.
			for other_peer in _channels.keys():
				var other: Dictionary = _channels[other_peer]
				if other.target == target:
					_channels.erase(other_peer)
					if other.id > 0:
						resolved.emit(int(other_peer), other.id, other.target_peer, "")
			continue
		status[int(peer)] = ratio
		progressed.emit(int(peer), target, ratio)
	return {"progress": status, "revived": revived}

## Give up the channel (the key came up, the body was swapped, the scene ended).
func cancel(reviver_peer: int) -> void:
	if not _channels.has(reviver_peer):
		return
	_cancel(reviver_peer, _channels[reviver_peer], REASON_RELEASED)

func _cancel(peer: int, channel: Dictionary, reason: String) -> void:
	_channels.erase(peer)
	if channel.id > 0:
		resolved.emit(peer, channel.id, channel.target_peer, reason)
	cancelled.emit(peer, channel.target, reason)

func cancel_all() -> void:
	for peer in _channels.keys():
		cancel(int(peer))

## 0..1 of the contract's five seconds; 0 for a peer with no channel.
func progress(reviver_peer: int) -> float:
	if not _channels.has(reviver_peer):
		return 0.0
	return clampf(float(_channels[reviver_peer].elapsed) / Contracts.REVIVE_CHANNEL_SECONDS, 0.0, 1.0)

func channeling(reviver_peer: int) -> bool:
	return _channels.has(reviver_peer)

func target_of(reviver_peer: int):
	if not _channels.has(reviver_peer):
		return null
	return _channels[reviver_peer].target

func actor_of(peer: int):
	return _channels[peer].actor if _channels.has(peer) else null

## The body a peer's soul is in, as far as this node's body list knows.
func body_of(peer: int) -> Object:
	for body in bodies:
		if is_instance_valid(body) and int(body.get("peer_id")) == peer:
			return body
	return null

## Whether `reviver` could open a channel on `target` this instant: both alive,
## the target downed, and the two bodies inside `reach`.
func can_revive(reviver, target) -> bool:
	return _break_reason(reviver, target).is_empty()

## Why an open channel must break this tick, or "" while it holds.
func _break_reason(reviver, target, reach_slack: float = 0.0) -> String:
	if not is_instance_valid(reviver) or reviver.get("floor_pending") == true:
		return REASON_REVIVER_LOST
	if not _standing(reviver):
		return REASON_REVIVER_DOWNED
	if not is_instance_valid(target) or not bool(target.get("alive")):
		return REASON_DEAD
	if target.get("floor_pending") == true:
		return REASON_BLOCKED
	if not bool(target.get("downed")):
		return REASON_NOT_DOWNED
	if reviver.global_position.distance_to(target.global_position) > reach + reach_slack:
		return REASON_OUT_OF_REACH
	if not reviver.is_inside_tree() or not target.is_inside_tree() \
			or reviver.get_world_3d() != target.get_world_3d():
		return REASON_BLOCKED
	# Test the actual reach down to a prone body. A tall ray between two standing
	# heads would let hands pass over a low wall without touching the patient.
	_touch_query.from = reviver.global_position + Vector3.UP * 0.95
	_touch_query.to = target.global_position + Vector3.UP * 0.35
	if not reviver.get_world_3d().direct_space_state.intersect_ray(_touch_query).is_empty():
		return REASON_BLOCKED
	return ""

## A body on its feet: alive and not downed.
static func _standing(body) -> bool:
	return is_instance_valid(body) and bool(body.get("alive")) and not bool(body.get("downed"))
