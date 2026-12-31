class_name WarbandGearDrop
extends RefCounted
## Battlefield gear and explicit transfers between a person's pack and worn kit.
const State = preload("res://scripts/player_state.gd")
## How far off the body a dropped piece lands. Far enough not to be inside the
## capsule the corpse leaves behind, close enough to read as "beside it".
const DROP_OFFSET := 0.55
## Caller resolves player_id from a living, controlled actor; the model still
## checks ownership and the expected item before consuming any physical copy.
static func personal_action(band, player_id: int, verb: String, kind: String, key: String, expected: String = "", overlays: Dictionary = {}) -> Dictionary:
	var refused := {"ok":false, "message":"That item is not available."}
	if band.lent or not band.roster.has(player_id):
		return refused
	if band.is_in_town(player_id) and not (verb == "unequip" and kind == "worn" and key == "off" and band.is_armory_issue(player_id, key)):
		return refused
	if verb == "drop":
		return band.take_player_drop(player_id, kind, key, expected)
	var worn: Dictionary = band.roster.equipped_of(player_id)
	if kind == "worn" and verb == "unequip" and not expected.is_empty() and worn.get(key) == expected:
		return {"ok":not band.unequip_player(player_id, key).is_empty()}
	if kind == "pack" and verb in ["equip", "equip_off"] and band.pack_of(player_id).owns(key):
		var item: Dictionary = State.ITEMS[key]
		if verb == "equip_off" and item.category != "1h": return refused
		var slot := "off" if verb == "equip_off" else State.EquipmentRules.auto_slot(item, worn)
		var showing := str(overlays.get(slot, {}).get("uid", worn.get(slot, "")))
		var is_starter_mirror := bool(overlays.get(slot, {}).get("starter", false))
		if expected != showing and not (is_starter_mirror and expected == str(worn.get(slot, ""))):
			return {"ok":false, "message":"The equipped piece has changed."}
		var result: Dictionary = band.equip_player(player_id, slot, key)
		result["slot"] = slot
		return result
	return refused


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
