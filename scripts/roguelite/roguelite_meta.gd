class_name RogueliteMeta
extends Node
## Autoload `Roguelite`: strictly session-level run ledger.
##
## Tracks runs, best floor, keys, and session stats in memory for the current
## game session only. Nothing is read from or written to disk outside the game.

signal meta_changed
## One line for the HUD: a key earned, a weapon opened, a skill opened.
signal announcement(text: String)

const Weapons = preload("res://scripts/roguelite/weapon_registry.gd")

const SAVE_VERSION := 7
const STARTING_KEYS := 0

var keys := STARTING_KEYS
var unlocked: Array[String] = []
var runs := 0
var best_level := 0
var lifetime_kills := 0
var lifetime_keys := 0
var save_path := ""


func _ready() -> void:
	reset(false)


# --- the ledger ------------------------------------------------------------

func reset(_persist: bool = false) -> void:
	keys = STARTING_KEYS
	unlocked.clear()
	runs = 0
	best_level = 0
	lifetime_kills = 0
	lifetime_keys = 0
	meta_changed.emit()


## Every practice piece the player can select, free or permanently unlocked.
func unlocked_ids() -> Array[String]:
	var out := Weapons.default_ids()
	for id in unlocked:
		if not Weapons.armory_slot(id).is_empty() and not out.has(id):
			out.append(id)
	return out


func is_unlocked(weapon_id: String) -> bool:
	if Weapons.is_default(weapon_id):
		return true
	return unlocked.has(weapon_id) and not Weapons.armory_slot(weapon_id).is_empty()


# --- keys and unlocks ------------------------------------------------------

func award_keys(amount: int, reason: String = "") -> int:
	var gained := maxi(0, amount)
	if gained <= 0:
		return 0
	keys += gained
	lifetime_keys += gained
	meta_changed.emit()
	var line := "+%d KEY%s" % [gained, "" if gained == 1 else "S"]
	if not reason.is_empty():
		line += "  ·  %s" % reason
	announcement.emit(line)
	return gained


func spend_keys(amount: int) -> bool:
	var price := maxi(0, amount)
	if price <= 0:
		return true
	if keys < price:
		return false
	keys -= price
	meta_changed.emit()
	return true


## The weapons that are still locked, cheapest first. A pool that only ever
## offered the dearest piece would make the first keys feel like a tax.
func locked_ids() -> Array[String]:
	var out: Array[String] = []
	for id in Weapons.armory_ids():
		if not is_unlocked(id):
			out.append(id)
	out.sort_custom(func(a: String, b: String) -> bool:
		var cost_a := unlock_cost_of(a)
		var cost_b := unlock_cost_of(b)
		if cost_a == cost_b:
			return a < b
		return cost_a < cost_b)
	return out


## Open one named weapon for this player, at the price on its row. The rack calls
## this for a locked piece; there is no roll and no pool to draw from.
func unlock_cost_of(weapon_id: String) -> int:
	if Weapons.SHIELD_KEYS.has(weapon_id): return Weapons.SHIELD_KEYS[weapon_id]
	return int(Weapons.get_weapon(weapon_id).get("unlock_cost", 0))


func unlock_weapon(weapon_id: String) -> Dictionary:
	if Weapons.armory_slot(weapon_id).is_empty():
		return {"ok": false, "message": "That piece is not in the armory."}
	if is_unlocked(weapon_id):
		return {"ok": false, "message": "%s is already open." % Weapons.display_name(weapon_id)}
	var price := unlock_cost_of(weapon_id)
	if keys < price:
		return {"ok": false, "message": "%s wants %d keys. You carry %d." % [
			Weapons.display_name(weapon_id), price, keys]}
	keys -= price
	unlocked.append(weapon_id)
	meta_changed.emit()
	var text := "%s is open for this session." % Weapons.display_name(weapon_id)
	announcement.emit(text)
	return {"ok": true, "id": weapon_id, "name": Weapons.display_name(weapon_id),
		"message": text}


## Only called for a new purchase whose fitting was expressly refused.
func refund_armory_unlock(id: String) -> bool:
	if not unlocked.has(id) or Weapons.is_default(id):
		return false
	var cost := unlock_cost_of(id)
	unlocked.erase(id)
	keys += cost
	meta_changed.emit()
	return true


## An admin grant opens the weapon for selection; it does not mint a physical item.
func grant_weapon(weapon_id: String) -> Dictionary:
	if Weapons.armory_slot(weapon_id).is_empty():
		return {"ok": false, "message": "That piece is not in the armory."}
	if is_unlocked(weapon_id):
		return {"ok": true, "id": weapon_id, "message": "%s is already open."
			% Weapons.display_name(weapon_id)}
	unlocked.append(weapon_id)
	meta_changed.emit()
	var text := "%s is open  ·  ADMIN" % Weapons.display_name(weapon_id)
	announcement.emit(text)
	return {"ok": true, "id": weapon_id, "message": text}


func note_run(level_reached: int, kills: int = 0) -> void:
	runs += 1
	best_level = maxi(best_level, level_reached)
	lifetime_kills += maxi(0, kills)
	meta_changed.emit()


# --- persistence (disabled: strictly session-level) ------------------------

func save_meta() -> bool:
	return false


func load_meta() -> void:
	reset(false)


func describe() -> String:
	return "%d key%s  ·  %d/%d armory pieces open  ·  best level %d" % [
		keys, "" if keys == 1 else "s", unlocked_ids().size(),
		Weapons.armory_ids().size(), best_level]
