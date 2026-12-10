class_name CrawlToSafety
extends Node
## The host moves a downed player's capsule using that player's movement input.
## Remote views receive the resulting pose in the normal character snapshot.

const Contracts = preload("res://scripts/warband/warband_contracts.gd")

## The body being dragged. Set through `attach()`; null when detached.
var actor = null
## Contract pace; the crawl never runs faster than this.
var speed := Contracts.DOWNED_CRAWL_SPEED
## True: the body keeps its head toward where it is going and drags itself
## backwards. False: it turns and crawls forwards along the same bearing.
var reverse := true

## Start dragging `body` (a `WarbandBody`). Returns whether the body can be
## crawled at all, so a caller can report "that one is past help".
func attach(body) -> bool:
	actor = body
	return is_instance_valid(actor)

## Stop dragging. The body keeps whatever ground it covered and its horizontal
## velocity is cleared, so a detached crawl does not slide on afterwards.
func detach() -> void:
	if is_instance_valid(actor):
		actor.velocity.x = 0.0
		actor.velocity.z = 0.0
	actor = null

func attached() -> bool:
	return is_instance_valid(actor)

func _physics_process(delta: float) -> void:
	if not is_instance_valid(actor) or not bool(actor.downed) or not bool(actor.alive):
		return
	var intent: Vector2 = actor.move_direction
	if intent.length() < 0.05:
		actor.crawl_step(actor.global_position, 0.0, delta)
		return
	var here: Vector3 = actor.global_position
	var travel := Vector3(intent.x, 0.0, intent.y).normalized()
	actor.crawl_step(here + travel * 2.0, speed, delta)
	_face(travel)


## Point the model along the crawl. The rig's forward is `-basis.z`, which is
## the same `atan2` the locomotion code feeds `Basis(UP, yaw)`.
func _face(travel: Vector3) -> void:
	if not is_instance_valid(actor.rig):
		return
	var yaw := atan2(-travel.x, -travel.z)
	if reverse:
		# Dragging backwards: the head stays on the killer, the body moves away.
		yaw += PI
	actor.rig.global_rotation.y = yaw
