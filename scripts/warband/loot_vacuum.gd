class_name WarbandLoot
extends Node
## Authoritative physical drops and corpse containers. A deliberate take credits
## only the living character mapped to the collecting peer. Wearable loot swaps
## with the worn copy at the take point; supplies go to the personal pack.
signal booked(item_id: String, collector_peer: int, display_name: String)
## A body became a container. The host's session copies this record to every
## guest the moment it exists, wherever the kill was booked (a camp, the trail,
## the delve or the open wood).
signal corpse_registered(corpse_id: int)
## A body's list of pieces changed, so a co-op guest's copy can be told without
## shipping the whole corpse every time. Fires after the piece has left the body.
signal corpse_changed(corpse_id: int, items: Array)
## Exact physical copy removed, including a scene clearing its drops.
signal drop_taken(drop_id: int)

const PackScript = preload("res://scripts/warband/player_pack.gd")
const State = preload("res://scripts/player_state.gd")
const SfxScript = preload("res://scripts/audio/sfx.gd")
const CombatReceipts = preload("res://scripts/warband/combat_receipts.gd")

## The warband this vacuum feeds. Kept untyped because `Warband` is an autoload
## script with no class name of its own.
var _warband = null
## Host resolver: the character id of the human who accepted this pickup.
var collector_owner := Callable()
var field_point := Callable()
var collect_run_drop := Callable()
## Where drops are parented. Null means the vacuum's own parent or the scene.
var _pickups_root: Node3D = null
## Live drops in spawn order; removals retire their wire identity.
var _spawned: Array[WarbandPickup] = []
## Every id that has passed through this vacuum, in the order it was taken.
var _gathered: Array[String] = []
## Registered bodies, keyed by corpse id: `{id, enemy, items}`. The record is not
## an inventory of its own - `items` is what the enemy answered to `gear_items()`
## when it fell, and a piece leaves it only through a take. An empty
## `items` list means the body is stripped; a freed enemy takes the record with
## it, so a stale position is never reported.
var _corpses: Dictionary = {}
## Corpse ids are never reused: a screen or a running job may still name a body
## that has since been searched empty.
var _next_corpse_id := 1

## Point the vacuum at a warband and, optionally, at the node that hosts the
## drops. Without a pickups root the parent (or the current scene) hosts them.
func setup(warband, pickups_root: Node3D = null) -> void:
	_warband = warband
	if pickups_root != null:
		_pickups_root = pickups_root

## Spawn one lootable copy at the authoritative world point.
func spawn(item_id: String, at: Vector3, label: String = "", kind: String = "gear", payload: Dictionary = {}) -> WarbandPickup:
	if not _on_field(at): return null
	if kind not in ["ability", "mod"] and not State.ITEMS.has(item_id):
		push_warning("WarbandLoot: %s is not a catalog item" % item_id)
		return null
	var host := _pickup_host()
	if host == null:
		push_warning("WarbandLoot: no node can host a drop")
		return null
	var pickup := WarbandPickup.new()
	pickup.drop_id = pickup.get_instance_id()
	pickup.taken.connect(_on_drop_taken)
	# `at` is a world command/replication point, even under a turned stage.
	pickup.top_level = true
	pickup.run_payload = payload
	pickup.setup(item_id, label, kind)
	host.add_child(pickup)
	pickup.global_transform = Transform3D(Basis.IDENTITY, at)
	_spawned.append(pickup)
	return pickup

func _on_drop_taken(pickup: WarbandPickup) -> void:
	_spawned.erase(pickup)
	drop_taken.emit(pickup.drop_id)

## Reach is checked against the controlled body by the world before booking.
func quick_loot(pickup: WarbandPickup, collector_peer: int) -> Dictionary:
	if not is_instance_valid(pickup):
		return _refused("There is no drop to take.", "")
	if pickup.collected or pickup.claiming:
		return _refused("That drop has already been taken.", pickup.item_id)
	if pickup.item_id.is_empty():
		return _refused("That drop holds nothing.", "")
	var item_id := pickup.item_id
	var at := pickup.global_position
	pickup.claiming = true # A synchronous change listener cannot claim it again.
	var result := receive_item(collector_peer, item_id, at, pickup.run_payload)
	if not result.ok:
		pickup.claiming = false
		return result
	pickup.collect()
	if pickup.run_payload.is_empty(): _gathered.append(item_id)
	booked.emit(item_id, collector_peer, pickup.label_text())
	SfxScript.pickup(at)
	CombatReceipts.record_fx("pickup", at)
	result.summary_id = item_id if pickup.run_payload.is_empty() else pickup.label_text()
	return result

## Only authoritative sources supply the item and any rolled armor payload.
## Never mint a pack spare on the way to a worn slot, or consume one instead.
func receive_item(peer: int, item_id: String, at: Vector3, payload: Dictionary = {}) -> Dictionary:
	if not _on_field(at): return _refused("Gear cannot enter town.", item_id)
	var owner := _owner(peer)
	if owner <= 0: return _refused("No eligible collector.", item_id)
	return _receive(owner, peer, item_id, at, payload)

func _receive(owner: int, peer: int, item_id: String, at: Vector3, payload: Dictionary = {}) -> Dictionary:
	var expedition: bool = _warband.roster.find(owner).gear_area == "expedition"
	var result: Dictionary
	if expedition and collect_run_drop.is_valid():
		result = collect_run_drop.call(peer, item_id, payload)
	elif payload.is_empty():
		result = _warband.pickup_gear(owner, item_id)
	else:
		return _refused("That item belongs to a run.", item_id)
	result.item_id = item_id
	if not result.ok: return result
	if result.has("displaced"):
		for slot in result.displaced:
			var drop := spawn(result.displaced[slot], at)
			drop.floor_bound = expedition
	if result.has("armor_drop"):
		var piece: Dictionary = result.armor_drop
		var drop := spawn(piece.item_id, at, piece.name, "run_armor", {"kind":"run_armor", "piece":piece})
		drop.floor_bound = true
	return result

func _owner(peer_id: int) -> int:
	if not is_instance_valid(_warband) or _warband.lent or not collector_owner.is_valid():
		return -1
	var id := int(collector_owner.call(peer_id))
	return id if id > 0 and not _warband.is_in_town(id) and _warband.roster.is_alive(id) else -1

func _on_field(at: Vector3) -> bool:
	return not field_point.is_valid() or bool(field_point.call(at))

# --- corpses ---------------------------------------------------------------

## Turn a fallen enemy into a container. The kit is read once and held on the
## record: a body that has already given its blade cannot answer for a second one,
## and the scene that spawned the body does not have to keep the ids anywhere.
## Answers 0 for a body that carries nothing, and the same id when the same enemy
## is registered twice.
func register_corpse(enemy) -> int:
	if not is_instance_valid(enemy) or not _on_field(enemy.global_position):
		return 0
	_prune_corpses()
	var known := _corpse_id_of_enemy(enemy)
	if known != 0:
		return known
	if not enemy.has_method("gear_items"):
		return 0
	var ids: Array[String] = []
	var gear: Array = enemy.gear_items()
	for entry in gear:
		var item_id := str(entry)
		if State.ITEMS.has(item_id):
			ids.append(item_id)
	if ids.is_empty():
		return 0
	var corpse_id := _next_corpse_id
	_next_corpse_id += 1
	_corpses[corpse_id] = {"id": corpse_id, "enemy": enemy, "items": ids}
	enemy.tree_exiting.connect(forget_corpse.bind(corpse_id), CONNECT_ONE_SHOT)
	corpse_registered.emit(corpse_id)
	return corpse_id

## Remove a corpse record when its owner leaves the battlefield.
func forget_corpse(corpse_id: int) -> void:
	if not _corpses.has(corpse_id):
		return
	_corpses.erase(corpse_id)
	corpse_changed.emit(corpse_id, [])

## Whether the body a corpse id names is registered and still holds something.
## False for a stripped body and for one whose enemy has been freed, so a caller
## that offers loot never offers a finished corpse.
func has_corpse(corpse_id: int) -> bool:
	var record := _corpse_record(corpse_id)
	if record.is_empty():
		return false
	return not (record["items"] as Array).is_empty()

# --- co-op copies -----------------------------------------------------------
#
# A guest's vacuums never register a body of their own: the host owns every kill
# and every booking. These four calls are the host's record arriving over the
# session, so the guest's corpse screen can list a body and then watch pieces
# leave it when somebody else takes them. The id is the host's, which is the one
# every take is named by, so no local id has to be translated.

## Take the host's record for a fallen body: its id, who it was, what it still
## holds, and where it lies. A repeated announcement replaces the record, so a
## guest that joins late and one that saw the death both end up with one row.
func import_corpse(corpse_id: int, body_name: String, label: String,
		items: Array, at: Vector3) -> void:
	if corpse_id <= 0:
		return
	var held: Array[String] = []
	for entry in items:
		var item_id := str(entry)
		if not item_id.is_empty() and State.ITEMS.has(item_id):
			held.append(item_id)
	if held.is_empty():
		drop_corpse(corpse_id)
		return
	_corpses[corpse_id] = {"id": corpse_id, "items": held, "label": label,
		"at": at, "name": body_name, "remote": true}
	_next_corpse_id = maxi(_next_corpse_id, corpse_id + 1)


## The host's answer to a take: this is what the body holds now. An empty list
## is a stripped body, and the row goes.
func set_corpse_items(corpse_id: int, items: Array) -> void:
	var record := _corpse_record(corpse_id)
	if record.is_empty():
		return
	var held: Array[String] = []
	for entry in items:
		var item_id := str(entry)
		if not item_id.is_empty():
			held.append(item_id)
	if held.is_empty():
		drop_corpse(corpse_id)
		return
	record["items"] = held
	_corpses[corpse_id] = record
	corpse_changed.emit(corpse_id, held.duplicate())


## The body is nobody's now: the host has forgotten it, or the last piece left.
func drop_corpse(corpse_id: int) -> void:
	if _corpses.erase(corpse_id):
		corpse_changed.emit(corpse_id, [])


## Who this body was, for a take that has to name it back to the host.
func corpse_name(corpse_id: int) -> String:
	var record := _corpse_record(corpse_id)
	if record.is_empty():
		return ""
	var named := str(record.get("name", ""))
	if not named.is_empty():
		return named
	var enemy = record.get("enemy")
	return str((enemy as Node).name) if is_instance_valid(enemy) else ""


## Searchable corpses in spawn order. A stripped body is no longer offered.
func corpse_ids() -> Array[int]:
	_prune_corpses()
	var out: Array[int] = []
	for corpse_id in _corpses.keys():
		var record: Dictionary = _corpses[corpse_id]
		if (record["items"] as Array).is_empty():
			continue
		out.append(int(corpse_id))
	out.sort()
	return out

## What is still on the body, in the order it was carried. Empty answers for a
## stripped body and for one whose enemy has been freed.
func corpse_items(corpse_id: int) -> Array[String]:
	var record := _corpse_record(corpse_id)
	if record.is_empty():
		return []
	var items: Array[String] = record["items"]
	return items.duplicate()


## The nearest body with something left on it inside `reach`, or 0 for none.
func corpse_at(point: Vector3, reach: float, body_at: Variant = null) -> int:
	var best := 0
	var best_distance := maxf(reach, 0.0)
	# Focus asks every physics frame: no sorted copy of the registry on the
	# hot path. Empty corpses stay records, not interactive targets.
	for corpse_id in _corpses:
		var record: Dictionary = _corpses[corpse_id]
		if (record.items as Array).is_empty():
			continue
		var at: Vector3
		if record.get("remote", false):
			at = record.at
		elif is_instance_valid(record.enemy) and record.enemy.is_inside_tree():
			at = record.enemy.global_position
		else:
			continue
		if body_at is Vector3 and at.distance_to(body_at) > reach:
			continue
		var distance := point.distance_to(at)
		if distance <= best_distance:
			best_distance = distance
			best = corpse_id
	return best

## Where the body lies, or `Vector3.ZERO` once it is gone: a freed enemy is not a
## position, and the record dies with it rather than remembering a stale point.
func corpse_position(corpse_id: int) -> Vector3:
	var record := _corpse_record(corpse_id)
	if record.is_empty():
		return Vector3.ZERO
	# A guest's copy is imported from the host: the body here is the guest's own
	# replica and may be hidden, but where the host says it lies is the truth the
	# loot window opens on.
	if bool(record.get("remote", false)):
		return record.get("at", Vector3.ZERO)
	var enemy = record["enemy"]
	if not (enemy is Node3D):
		return Vector3.ZERO
	return (enemy as Node3D).global_position

## Who the body was, for the corpse screen's title line.
func corpse_label(corpse_id: int) -> String:
	var record := _corpse_record(corpse_id)
	if record.is_empty():
		return ""
	var label := str(record.get("label", ""))
	if not label.is_empty():
		return label
	var enemy = record.get("enemy")
	if not is_instance_valid(enemy):
		return ""
	if enemy.has_method("get_display_name"):
		var named := str(enemy.get_display_name())
		if not named.is_empty():
			return named
	return str(enemy.name)

## Reserve one physical copy before equipment changes notify observers.
func take_from_corpse(corpse_id: int, item_id: String, collector_peer: int) -> Dictionary:
	var record := _corpse_record(corpse_id)
	if record.is_empty():
		return _refused("There is no body left to search.", item_id)
	var items: Array[String] = record["items"]
	if items.is_empty():
		return _refused("There is nothing left on that body.", item_id)
	var index := items.find(item_id)
	if index < 0:
		return _refused("%s is not on that body." % WarbandPickup.item_name(item_id), item_id)
	var owner := _owner(collector_peer)
	var at := corpse_position(corpse_id)
	if owner <= 0 or not _on_field(at):
		return _refused("No eligible collector.", item_id)
	items.remove_at(index)
	var result := _book_piece(owner, item_id, collector_peer, at)
	if not result.ok:
		items.insert(index, item_id)
		return result
	corpse_changed.emit(corpse_id, items.duplicate())
	result.remaining = items.size()
	return result

## A whole corpse is reserved before any pickup notifications fire.
func take_all_from_corpse(corpse_id: int, collector_peer: int) -> Dictionary:
	var ids: Array[String] = []
	var value := 0
	var owner := _owner(collector_peer)
	var at := corpse_position(corpse_id)
	if owner <= 0 or not _on_field(at):
		return {"ok": false, "ids": ids, "count": 0, "value": 0}
	var record := _corpse_record(corpse_id)
	if not record.is_empty():
		var items: Array[String] = record["items"]
		# Detach the whole batch before any booking emits a signal.
		var remaining: Array[String] = []
		record["items"] = remaining
		for item_id in items:
			if not _book_piece(owner, item_id, collector_peer, at).ok:
				remaining.append(item_id)
				continue
			ids.append(item_id)
			value += PackScript.value_of(item_id)
		if not ids.is_empty(): corpse_changed.emit(corpse_id, remaining.duplicate())
	return {"ok": not ids.is_empty(), "ids": ids, "count": ids.size(), "value": value}


## What this vacuum has pulled off the ground so far, valued by the same rule the
## stash sorts with, so a battle report and the stash rows always agree.
func battlefield_value() -> int:
	return _value_of(_gathered)

## One line for the battle log and for tests.
func describe() -> String:
	return "drops=%d gathered=%d value=%d corpses=%d" % [
		_spawned.size(), _gathered.size(), battlefield_value(),
		corpse_ids().size()]

# --- internals -------------------------------------------------------------

func _book_piece(owner: int, item_id: String, collector_peer: int, at: Vector3) -> Dictionary:
	var result := _receive(owner, collector_peer, item_id, at)
	if result.ok:
		_gathered.append(item_id)
		booked.emit(item_id, collector_peer, WarbandPickup.item_name(item_id))
	return result

# --- corpse bookkeeping ----------------------------------------------------

## The record for a corpse id, or an empty dictionary once its enemy is gone. The
## record dies with the body, so a caller can never read a stale position.
func _corpse_record(corpse_id: int) -> Dictionary:
	var record: Dictionary = _corpses.get(corpse_id, {})
	if record.is_empty():
		return {}
	if bool(record.get("remote", false)):
		return record
	if not is_instance_valid(record.get("enemy")):
		_corpses.erase(corpse_id)
		return {}
	return record

## Forget every body whose enemy has left the tree. Cheap: a battlefield holds a
## handful of corpses, and this only runs when somebody asks about them. A copy
## imported from the host has no enemy here at all and lives until the host says
## the body is gone.
func _prune_corpses() -> void:
	for corpse_id in _corpses.keys():
		var record: Dictionary = _corpses[corpse_id]
		if bool(record.get("remote", false)) or is_instance_valid(record.get("enemy")):
			continue
		_corpses.erase(corpse_id)

## The id a registered enemy already holds, or 0. Registration is idempotent, so
## a scene that reports the same death twice cannot make a second record.
func _corpse_id_of_enemy(enemy) -> int:
	if not is_instance_valid(enemy):
		return 0
	for corpse_id in _corpses.keys():
		if (_corpses[corpse_id] as Dictionary).get("enemy") == enemy:
			return int(corpse_id)
	return 0

## The stash's own value rule, applied to a list of ids.
func _value_of(ids: Array[String]) -> int:
	var total := 0
	for item_id in ids:
		total += PackScript.value_of(item_id)
	return total

## The drops a scene can offer to a player right now, in spawn order. Prompts and
## quick-loot both read this instead of walking the tree themselves.
func pickups() -> Array[WarbandPickup]:
	return _spawned # Borrowed for scanning; take a snapshot before collecting.

## The site drops are parented to: the configured root, else the parent when it is
## spatial, else the current scene so a drop is never orphaned.
func _pickup_host() -> Node:
	if is_instance_valid(_pickups_root):
		return _pickups_root
	var parent := get_parent()
	if parent != null:
		return parent
	if is_inside_tree():
		var scene := get_tree().current_scene
		if scene != null:
			return scene
	return null

func _refused(message: String, item_id: String) -> Dictionary:
	return {"ok": false, "message": message, "item_id": item_id}

