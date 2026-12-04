class_name WarbandGearDrop
extends RefCounted
## What a fallen enemy lets go of, and the one kit a death takes off the books.
##
## A warband body keeps its gear: a mercenary who goes down or dies wears what he
## wore, the roster is the ground truth for it, and nothing of his ever lies in
## the dirt (`WorldScene._on_body_killed`). The one kit that leaves with a body is
## a bought recruit's, which was sold locked to him (`strip_kit`).
##
## Enemies answer the other question through `take_weapon_item()`, which strips the
## model's own hand at the same time, so what a player sees is what a blade on the
## dirt is worth.

## Everything the roster can dress a body in, in the order a recruit gives it up:
## the steel first, then the worn plates. A recruit's kit was sold with the body,
## so the reap that erases his name must find nothing to book into the shared
## stash.
const KIT_SLOTS := ["off", "main", "head", "chest", "hands", "legs", "feet"]
## How far off the body a dropped piece lands. Far enough not to be inside the
## capsule the corpse leaves behind, close enough to read as "beside it".
const DROP_OFFSET := 0.55

## Empty everything a recruit is dressed in and answer the pieces. Nothing is put
## in the world and nothing reaches the stash: his kit was the price of the body,
## and it is the grave's.
static func strip_kit(warband, merc_id: int) -> Array[String]:
	var out: Array[String] = []
	if warband == null or not is_instance_valid(warband) or merc_id <= 0:
		return out
	for slot in KIT_SLOTS:
		var item_id: String = warband.roster.unequip(merc_id, slot)
		if not item_id.is_empty():
			out.append(item_id)
	return out

## The catalog pieces in a mob's hands, taken out of it - the off hand first.
## Answers "" entries for a body with empty hands, for one that is already gone,
## and for a kind of body that does not carry catalog gear at all.
static func strip_enemy_hand(enemy, off: bool) -> String:
	if not is_instance_valid(enemy):
		return ""
	var verb := "take_off_item" if off else "take_weapon_item"
	if not enemy.has_method(verb):
		return ""
	return str(enemy.call(verb))

## Where a dropped piece lands: in front of the body and on the body's own
## ground, so the drop's origin is the floor the corpse lies on.
static func drop_point(body: Vector3, facing: Vector3, offset: float = DROP_OFFSET) -> Vector3:
	var flat := Vector3(facing.x, 0.0, facing.z)
	if flat.length_squared() <= 0.0001:
		return body
	flat = flat.normalized() * offset
	return Vector3(body.x + flat.x, body.y, body.z + flat.z)

## A body's own forward (-Z in Godot), flattened, or ZERO for a body with no
## transform.
static func forward_of(body) -> Vector3:
	if not (body is Node3D):
		return Vector3.ZERO
	return -(body as Node3D).global_transform.basis.z
