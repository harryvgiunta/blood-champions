class_name ReviveChannel
extends Node
## GHOST OF THE WARBAND: one revive channel per human peer and one for the squad.
##
## A downed body stands up after exactly `WarbandContracts.REVIVE_CHANNEL_SECONDS`
## of continuous channel by the same body standing inside `REVIVE_REACH`, with
## a clear line to the patient. Losing reach, taking damage, falling or changing bodies
## throws the clock away and starts again at zero, so a five second save cannot
## be assembled out of short visits.
##
## Two kinds of hands can open a channel. A human's are keyed by its peer id and
## opened with `begin()`; the squad's own are keyed by `ALLY_PEER` and opened with
## `begin_ally()`. A bot body is still refused as a *peer* - peer `0` is the
## router's "nobody" - because a soul has to be the one holding a key, but an ally
## is allowed to pick a body up. SquadDrive chooses when to leave the fight;
## neither kind of rescuer gets to skip any part of the physical channel.
##
## The node holds only the channels: `begin()` opens one, `tick(delta)` advances
## every open channel and reports, `progress()` reads one back for a ring or a
## bar. Whoever owns the scene calls `tick` from its own clock.

signal complete(reviver_peer: int, target)
signal cancelled(reviver_peer: int, target, reason: String)
signal progressed(reviver_peer: int, target, progress: float)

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

## The channel the squad's own hands open. It sits outside the peer ids so a soul
## can never collide with it: `0` stays "nobody inside".
const ALLY_PEER := -1

## Each channel binds both bodies at the start. Neither a peer swapping seats nor
## a second merc arriving can inherit the time held by the first pair.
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
func begin(reviver_peer: int, target_actor) -> bool:
	if reviver_peer <= 0:
		# Peer 0 is the router's "nobody": no body answers to it.
		return false
	return _begin(reviver_peer, body_of(reviver_peer), target_actor)

## Open a channel for the squad's own hands: `rescuer_actor` standing over a downed
## squadmate. A human-controlled body cannot double as the squad's hands.
func begin_ally(rescuer_actor, target_actor) -> bool:
	if not is_instance_valid(rescuer_actor) or int(rescuer_actor.peer_id) != 0:
		return false
	return _begin(ALLY_PEER, rescuer_actor, target_actor)

func _begin(peer: int, actor, target) -> bool:
	if not bodies.has(actor) or not bodies.has(target) or not can_revive(actor, target):
		cancel(peer)
		return false
	if actor_of(peer) == actor and target_of(peer) == target:
		return true
	cancel(peer)
	_channels[peer] = {"actor": actor, "target": target, "elapsed": 0.0, "health": actor.health}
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
		var channel: Dictionary = _channels[peer]
		var target = channel.target
		var reviver = channel.actor
		var reason := _break_reason(reviver, target)
		if reason.is_empty():
			var owner := 0 if int(peer) == ALLY_PEER else int(peer)
			if int(reviver.peer_id) != owner or not bodies.has(reviver) or not bodies.has(target):
				reason = REASON_REVIVER_LOST
			elif float(reviver.health) < float(channel.health):
				reason = REASON_HURT
			channel.health = reviver.health
		if reason != "":
			_channels.erase(peer)
			cancelled.emit(int(peer), target, reason)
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
			complete.emit(int(peer), target)
			continue
		status[int(peer)] = ratio
		progressed.emit(int(peer), target, ratio)
	return {"progress": status, "revived": revived}

## Give up the channel (the key came up, the body was swapped, the scene ended).
func cancel(reviver_peer: int) -> void:
	if not _channels.has(reviver_peer):
		return
	var target = _channels[reviver_peer].target
	_channels.erase(reviver_peer)
	cancelled.emit(reviver_peer, target, REASON_RELEASED)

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
func _break_reason(reviver, target) -> String:
	if not is_instance_valid(reviver):
		return REASON_REVIVER_LOST
	if not _standing(reviver):
		return REASON_REVIVER_DOWNED
	if not is_instance_valid(target) or not bool(target.get("alive")):
		return REASON_DEAD
	if not bool(target.get("downed")):
		return REASON_NOT_DOWNED
	if reviver.global_position.distance_to(target.global_position) > reach:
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
