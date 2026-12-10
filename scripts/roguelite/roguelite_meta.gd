class_name RogueliteMeta
extends Node
## Autoload `Roguelite`: the player's ledger of unlocks.
##
## Unlocking is a player's, not a run's: the weapons a player has opened and the
## keys they were bought with live here, in one file of their own
## (`user://roguelite_meta.json`, a sealed container - `scripts/save_file.gd` - so
## a key count is not a number in a text file), so progression survives a wipe.
## Equipped gear belongs to the player's roster record. Proc ability levels belong
## to the current run only and are never written to this ledger.
## An unlock selects a non-transferable practice weapon or shield; field gear is never banked here.
##
## The file is versioned and read defensively: an id this build no longer has is
## dropped, and a newer file is left alone instead of being half-read.
##
## Nothing is lent. Every player unlocks on their own machine.

signal meta_changed
## One line for the HUD: a key earned, a weapon opened, a skill opened.
signal announcement(text: String)

const Weapons = preload("res://scripts/roguelite/weapon_registry.gd")
## The sealed save container: AES-256 over a binary payload with an HMAC tail.
const SaveFileScript = preload("res://scripts/save_file.gd")

## Older ledgers retain their keys and unlocks; forge stamps are not transferable items.
const SAVE_VERSION := 7
const DEFAULT_SAVE_PATH := "user://roguelite_meta.json"
## Keys start empty. Development access is supplied by the weapon registry;
## it never spends keys or replaces the player's durable purchased rights.
const STARTING_KEYS := 0

var keys := STARTING_KEYS
var unlocked: Array[String] = []
var runs := 0
var best_level := 0
var lifetime_kills := 0
var lifetime_keys := 0
var save_path := DEFAULT_SAVE_PATH


func _ready() -> void:
	# Script regressions must never read or overwrite a player's ledger.
	if DisplayServer.get_name() == "headless" and OS.get_cmdline_args().has("--script"):
		save_path = "user://roguelite_meta_test.json"
	load_meta()


# --- the ledger ------------------------------------------------------------

func reset(persist: bool = true) -> void:
	keys = STARTING_KEYS
	unlocked.clear()
	runs = 0
	best_level = 0
	lifetime_kills = 0
	lifetime_keys = 0
	if persist:
		save_meta()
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
	save_meta()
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
	save_meta()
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
	# Debit and entitlement are one durable record; listeners must never see
	# an intermediate balance. Refuse the purchase if it cannot be persisted.
	keys -= price
	unlocked.append(weapon_id)
	if not save_meta():
		keys += price
		unlocked.erase(weapon_id)
		return {"ok": false, "message": "Could not save the unlock. No keys spent."}
	meta_changed.emit()
	var text := "%s is permanently open." % Weapons.display_name(weapon_id)
	announcement.emit(text)
	return {"ok": true, "id": weapon_id, "name": Weapons.display_name(weapon_id),
		"message": text}


## Only called for a new purchase whose fitting was expressly refused. Prior
## rights and repeated confirmations must never trigger a refund.
func refund_armory_unlock(id: String) -> bool:
	if not unlocked.has(id) or Weapons.is_default(id):
		return false
	var cost := unlock_cost_of(id)
	unlocked.erase(id)
	keys += cost
	if not save_meta():
		keys -= cost
		unlocked.append(id)
		return false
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
	save_meta()
	meta_changed.emit()
	var text := "%s is open  ·  ADMIN" % Weapons.display_name(weapon_id)
	announcement.emit(text)
	return {"ok": true, "id": weapon_id, "message": text}


func note_run(level_reached: int, kills: int = 0) -> void:
	runs += 1
	best_level = maxi(best_level, level_reached)
	lifetime_kills += maxi(0, kills)
	save_meta()
	meta_changed.emit()


# --- persistence -----------------------------------------------------------

func save_meta() -> bool:
	if not SaveFileScript.write(save_path, {
		"version": SAVE_VERSION,
		"keys": keys,
		"unlocked": unlocked,
		"runs": runs,
		"best_level": best_level,
		"lifetime_kills": lifetime_kills,
		"lifetime_keys": lifetime_keys,
	}):
		push_warning("Roguelite: cannot write %s" % save_path)
		return false
	return true


func load_meta() -> void:
	var opened: Dictionary = SaveFileScript.inspect(save_path)
	if not bool(opened.get("ok", false)):
		var problem := str(opened.get("problem", ""))
		if problem != "missing":
			push_warning("Roguelite: ignoring %s ledger at %s" % [problem, save_path])
		# A new local profile may have no file yet. Never leave another
		# profile's balance or entitlements in memory on this branch.
		reset(false)
		return
	var data: Dictionary = opened.get("data", {})
	if int(data.get("version", 0)) > SAVE_VERSION:
		# A ledger from a newer build is left as it stands; reading half of it
		# would quietly spend a player's keys on a weapon this build cannot hold.
		reset(false)
		return
	keys = maxi(0, int(data.get("keys", 0)))
	runs = maxi(0, int(data.get("runs", 0)))
	best_level = maxi(0, int(data.get("best_level", data.get("best_stage", 0))))
	lifetime_kills = maxi(0, int(data.get("lifetime_kills", 0)))
	lifetime_keys = maxi(0, int(data.get("lifetime_keys", 0)))
	unlocked.clear()
	var raw_unlocked: Variant = data.get("unlocked", [])
	if raw_unlocked is Array:
		for entry in raw_unlocked:
			var id := str(entry)
			if not Weapons.armory_slot(id).is_empty() and not unlocked.has(id):
				unlocked.append(id)
	meta_changed.emit() # Mounted weapon seals follow the newly read personal file.


func describe() -> String:
	return "%d key%s  ·  %d/%d armory pieces open  ·  best level %d" % [
		keys, "" if keys == 1 else "s", unlocked_ids().size(),
		Weapons.armory_ids().size(), best_level]
