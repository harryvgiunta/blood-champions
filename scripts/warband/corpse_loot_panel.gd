class_name CorpseLootPanel
extends WarbandPaperdoll
## The same sheet inspects player gear or takes the contents of a nearby corpse.
## On a guest the host owns the corpse record and confirms every take.

const PointerGate = preload("res://scripts/pointer_gate.gd")

var _pointer_before := Input.MOUSE_MODE_CAPTURED
var _pointer_taken := false
## If another player takes a piece, remove it from the open sheet too.
var _watched_loot = null

## Open on the body `corpse_id` names in `loot`. Answers false - and opens
## nothing - when there is no such body or it has already been stripped, so a key
## press that found no corpse in reach is never answered with an empty screen.
func open_corpse(loot, corpse_id: int) -> bool:
	if loot == null or not is_instance_valid(loot):
		return false
	if not loot.has_method("corpse_items"):
		return false
	var ids: Array[String] = loot.corpse_items(corpse_id)
	if ids.is_empty():
		return false
	_watch_loot(loot)
	corpse_loot = loot
	_take_pointer()
	show_corpse(corpse_id, ids)
	return true

## Host and guest repaint from the same corpse record. Taking its last piece
## closes the sheet after the current interaction finishes.
func _on_corpse_changed(changed_id: int, _items: Array) -> void:
	if not showing_corpse() or changed_id != corpse_id:
		return
	if corpse_loot == null or not is_instance_valid(corpse_loot):
		close()
		return
	var ids: Array = corpse_loot.corpse_items(corpse_id)
	if ids.is_empty():
		# Deferred: this can fire inside the very take that emptied the body, and
		# the take still has its own status line and repaint to finish first.
		_close_if_stripped.call_deferred(changed_id)
		return
	refresh_corpse()

func _close_if_stripped(id: int) -> void:
	if corpse_id == id and is_instance_valid(corpse_loot) and corpse_loot.corpse_items(id).is_empty(): close()

func _watch_loot(loot) -> void:
	_unwatch()
	if loot == null or not is_instance_valid(loot) or not loot.has_signal("corpse_changed"):
		return
	if loot.corpse_changed.is_connected(_on_corpse_changed):
		return
	_watched_loot = loot
	loot.corpse_changed.connect(_on_corpse_changed)

func _unwatch() -> void:
	if _watched_loot != null and is_instance_valid(_watched_loot) \
			and _watched_loot.has_signal("corpse_changed") \
			and _watched_loot.corpse_changed.is_connected(_on_corpse_changed):
		_watched_loot.corpse_changed.disconnect(_on_corpse_changed)
	_watched_loot = null

func close() -> void:
	super()
	clear_corpse()
	corpse_loot = null
	_unwatch()
	_release_pointer()

func _exit_tree() -> void:
	_release_pointer()
	super()

func _take_pointer() -> void:
	if _pointer_taken:
		return
	_pointer_before = Input.mouse_mode
	_pointer_taken = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _release_pointer() -> void:
	if not _pointer_taken:
		return
	_pointer_taken = false
	# The screen gives the pointer back the way it found it, but only the gate
	# may actually capture it: a background window keeps the visible cursor.
	if _pointer_before == Input.MOUSE_MODE_CAPTURED:
		PointerGate.capture()
	else:
		PointerGate.release()
