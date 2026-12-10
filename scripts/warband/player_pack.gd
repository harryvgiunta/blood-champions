class_name PlayerPack
extends RefCounted
## Physical, unworn copies owned by one persistent character. Serials stay with
## a piece while it moves between that character's worn slots and pack.

const State = preload("res://scripts/player_state.gd")
const ARMORY_ISSUE := -2 # A loan disappears on removal; it is not saleable stock.

var _copies: Dictionary = {} # item id -> ascending serials
var _next_serial: Dictionary = {}
var read_only := false

func count(item_id: String) -> int:
	return _copies[item_id].size() if _copies.has(item_id) else 0

func owns(item_id: String) -> bool:
	return _copies.has(item_id)

func counts() -> Dictionary:
	var result := {}
	for id in _copies:
		result[id] = _copies[id].size()
	return result

func serials_of(item_id: String) -> Array:
	return _copies[item_id].duplicate() if owns(item_id) else []

func lowest_serial(item_id: String) -> int:
	return int(_copies[item_id][0]) if owns(item_id) else -1

func has_serial(item_id: String, serial: int) -> bool:
	return owns(item_id) and _copies[item_id].has(serial)

func discard_for_town() -> void:
	if read_only:
		return
	_copies.clear()
	_next_serial.clear()
	read_only = true

func mint_serial(item_id: String) -> int:
	if read_only:
		return -1
	var serial := int(_next_serial.get(item_id, 0))
	_next_serial[item_id] = serial + 1
	return serial

func reserve_serial(item_id: String, serial: int) -> void:
	if read_only:
		return
	_next_serial[item_id] = maxi(int(_next_serial.get(item_id, 0)), serial + 1)

## Returns the first added serial, or a negative value if no copy was received.
func add(item_id: String, quantity: int = 1, serial: int = -1) -> int:
	item_id = State.migrate_item_id(item_id)
	if read_only or not State.ITEMS.has(item_id) or quantity <= 0 or serial == ARMORY_ISSUE:
		return -1
	var list: Array = _copies.get_or_add(item_id, [])
	var first := serial
	if serial >= 0:
		reserve_serial(item_id, serial)
		list.insert(list.bsearch(serial), serial)
	else:
		first = mint_serial(item_id)
		list.append(first)
	for index in range(1, quantity):
		list.append(mint_serial(item_id))
	return first

func remove(item_id: String, quantity: int = 1, serial: int = -1) -> bool:
	if read_only or quantity <= 0 or count(item_id) < quantity:
		return false
	var list: Array = _copies[item_id]
	if serial >= 0:
		var index := list.bsearch(serial)
		if index >= list.size() or list[index] != serial:
			return false
		list.remove_at(index)
		quantity -= 1
	if quantity == list.size():
		_copies.erase(item_id)
	elif quantity == 1:
		list.pop_front()
	elif quantity > 1:
		_copies[item_id] = list.slice(quantity)
	return true

static func value_of(item_id: String) -> int:
	return int(State.ITEMS.get(item_id, {}).get("price", 0))

func to_dict() -> Dictionary:
	return {"copies":_copies.duplicate(true), "next_serial":_next_serial.duplicate()}

func from_dict(data: Dictionary) -> void:
	if read_only:
		return
	_copies.clear()
	_next_serial.clear()
	var next: Variant = data.get("next_serial")
	if next is Dictionary:
		for key in next:
			var id := State.migrate_item_id(str(key))
			if State.ITEMS.has(id):
				reserve_serial(id, int(next[key]) - 1)
	# The pre-personal stash used `pooled`: serial arrays or, before v14, counts.
	var saved: Variant = data.get("copies", data.get("pooled"))
	if not saved is Dictionary:
		return
	for key in saved:
		var id := State.migrate_item_id(str(key))
		if not State.ITEMS.has(id):
			continue
		var entry: Variant = saved[key]
		if entry is Array:
			for n in entry:
				var serial := int(n)
				if serial >= 0:
					reserve_serial(id, serial)
					var list: Array = _copies.get_or_add(id, [])
					list.append(serial)
		else:
			add(id, int(entry))
	for id in _copies:
		var list: Array = _copies[id]
		list.sort()
		# Catalog renames may merge two histories. Preserve the quantity and
		# assign the colliding copy a serial above every restored ordinal.
		var previous := -1
		var repaired := false
		for i in list.size():
			var serial := int(list[i])
			if serial == previous:
				list[i] = mint_serial(id)
				repaired = true
			previous = serial
		if repaired:
			list.sort()
