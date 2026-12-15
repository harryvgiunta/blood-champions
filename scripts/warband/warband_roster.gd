class_name WarbandRoster
extends RefCounted
## Persistent character records. Network peers and live bodies belong to the scene.

const Contracts = preload("res://scripts/warband/warband_contracts.gd")
const EquipmentRules = preload("res://scripts/equipment_rules.gd")
const State = preload("res://scripts/player_state.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const Skills = preload("res://scripts/skills/skill_rules.gd")

const KEY_STARTER_PICKS := "starter_picks"
const DEFAULT_HOST_NAME := "Aldous"
var _players: Dictionary = {}
# Separate from the public records returned by find(), records() and to_dict().
var _guest_identities: Dictionary = {} # player_id -> SHA-256 digest
static var _digest_pattern := RegEx.create_from_string("\\A[0-9a-f]{64}\\z")
var _next_id := 1

static func empty_equipment() -> Dictionary:
	return {"main":"", "off":"", "head":"", "chest":"", "hands":"", "legs":"", "feet":""}

static func _equipment(value: Variant) -> Dictionary:
	var gear := empty_equipment()
	if value is Dictionary:
		for slot in gear:
			var item_id := State.migrate_item_id(str(value.get(slot, "")))
			if EquipmentRules.allowed(State.ITEMS.get(item_id, {}), slot):
				gear[slot] = item_id
		if not EquipmentRules.off_allowed(State.ITEMS.get(gear.main, {}), State.ITEMS.get(gear.off, {})):
			gear.off = ""
	return gear

static func sanitise_starter_picks(value: Variant) -> Dictionary:
	var picks := {}
	if value is Dictionary:
		for key in value:
			if not key is String or not value[key] is String:
				continue
			var item_id := State.migrate_item_id(key)
			if item_id != key and value.has(item_id):
				continue
			var item: Dictionary = State.ITEMS.get(item_id, {})
			# Keep a dual lesson while the second weapon is stowed. Dressing checks the live grip.
			var pick: String = value[key]
			if AbilityRules.is_valid_item_starter(item, pick, pick == AbilityRules.DUAL_STARTER) \
					and pick != AbilityRules.STARTER_BY_FAMILY[AbilityRules.starter_family_for_item(item)]:
				picks[item_id] = pick
	return picks

func clear() -> void:
	_players.clear()
	_guest_identities.clear()
	_next_id = 1

func count() -> int:
	return _players.size()

func is_empty() -> bool:
	return _players.is_empty()

func ids() -> Array[int]:
	var result: Array[int] = []
	result.assign(_players.keys())
	return result

func records() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	result.assign(_players.values())
	return result

func has(player_id: int) -> bool:
	return _players.has(player_id)

func find(player_id: int) -> Dictionary:
	return _players.get(player_id, {})

func name_of(player_id: int) -> String:
	return str(find(player_id).get("name", "Player"))

func create(player_name: String) -> int:
	var id := _next_id
	_restore(id, {"name":player_name})
	return id

## A binding outranks any display name. A legacy name can be adopted only
## when exactly one available, unbound guest matches it.
func enlist_guest(player_name: String, host_id: int, excluded_ids: Array, identity: String) -> int:
	if not identity.is_empty() and _digest_pattern.search(identity) == null:
		return -1
	var bound_id := -1
	var legacy_id := -1
	for id: int in _players:
		if id == host_id or excluded_ids.has(id):
			continue
		if _guest_identities.has(id):
			if _guest_identities[id] == identity:
				# Two simultaneous instances on one install can share a token.
				if name_of(id).nocasecmp_to(player_name) == 0:
					return id
				if bound_id < 0:
					bound_id = id
		elif name_of(id).nocasecmp_to(player_name) == 0:
			legacy_id = id if legacy_id < 0 else 0 # Zero stays ambiguous.
	if bound_id > 0:
		if not player_name.strip_edges().is_empty() and name_of(bound_id) != player_name.strip_edges():
			rename(bound_id, player_name)
		return bound_id
	var player_id := legacy_id if legacy_id > 0 else create(player_name)
	if not identity.is_empty():
		_guest_identities[player_id] = identity
	return player_id

func rename(player_id: int, player_name: String) -> bool:
	if not has(player_id) or player_name.strip_edges().is_empty():
		return false
	_players[player_id].name = player_name.strip_edges()
	return true

func state_of(player_id: int) -> int:
	return int(find(player_id).get("state", Contracts.HealthState.DEAD))

func health_of(player_id: int) -> float:
	return float(find(player_id).get("health", 0.0))

func max_health_of(player_id: int) -> float:
	return float(find(player_id).get("max_health", Contracts.BASE_MAX_HEALTH))

func is_alive(player_id: int) -> bool:
	return state_of(player_id) == Contracts.HealthState.ALIVE

func is_downed(player_id: int) -> bool:
	return state_of(player_id) == Contracts.HealthState.DOWNED

func is_dead(player_id: int) -> bool:
	return state_of(player_id) == Contracts.HealthState.DEAD

func alive_ids() -> Array[int]:
	var result: Array[int] = []
	for id in _players:
		if is_alive(id):
			result.append(id)
	return result

func alive_count() -> int:
	var alive := 0
	for id in _players:
		if is_alive(id):
			alive += 1
	return alive

func set_health(player_id: int, hp: float) -> void:
	if has(player_id):
		_players[player_id].health = clampf(hp, 0.0, max_health_of(player_id))

func set_state(player_id: int, state: int) -> void:
	if not has(player_id):
		return
	var record := find(player_id)
	record.state = state
	if state != Contracts.HealthState.DOWNED:
		record.downed_seconds = 0.0
	if state != Contracts.HealthState.ALIVE:
		record.health = 0.0

func revive(player_id: int, fraction: float = Contracts.REVIVE_HEALTH_FRACTION) -> bool:
	if not is_downed(player_id):
		return false
	set_state(player_id, Contracts.HealthState.ALIVE)
	set_health(player_id, maxf(1.0, max_health_of(player_id) * fraction))
	return true

func restore_all() -> void:
	for record in _players.values():
		record.state = Contracts.HealthState.ALIVE
		record.health = record.max_health
		record.downed_seconds = 0.0

func equipped_of(player_id: int) -> Dictionary:
	if not has(player_id):
		return empty_equipment()
	return _players[player_id].equipped.duplicate()

func starter_picks_of(player_id: int) -> Dictionary:
	if not has(player_id):
		return {}
	return _players[player_id].starter_picks.duplicate()

func worn_entries(player_id: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if has(player_id):
		var gear: Dictionary = _players[player_id].equipped
		for slot in gear:
			if not str(gear[slot]).is_empty():
				result.append({"slot":slot, "item":gear[slot]})
	return result

## Return every displaced slot so the owner can pack it or put it on the ground.
func equip(player_id: int, slot: String, item_id: String, pickup: bool = false) -> Dictionary:
	if not has(player_id):
		return {"ok":false, "message":"Unknown player.", "displaced":{}}
	var item: Dictionary = State.ITEMS.get(item_id, {})
	if not EquipmentRules.allowed(item, slot):
		return {"ok":false, "message":"That item cannot go in this slot.", "displaced":{}}
	var gear: Dictionary = _players[player_id].equipped
	var displaced := {}
	if slot == "off" and not EquipmentRules.off_allowed(State.ITEMS.get(gear.main, {}), item):
		if not pickup or item.category == "1h":
			var reason := "Equip a one-handed main weapon first." if item.category == "1h" else "Your weapon requires both hands."
			return {"ok":false, "message":reason, "displaced":{}}
		displaced.main = gear.main
		gear.main = ""
	if gear[slot] != "" and (pickup or gear[slot] != item_id):
		displaced[slot] = gear[slot]
	if slot == "main" and EquipmentRules.two_handed(item) and gear.off != "":
		displaced.off = gear.off
		gear.off = ""
	gear[slot] = item_id
	return {"ok":true, "message":"Equipped %s." % item.name, "displaced":displaced}

## Removing the main hand also releases any blade that depended on its grip.
func unequip(player_id: int, slot: String) -> Dictionary:
	if not has(player_id) or not slot in EquipmentRules.SLOTS:
		return {}
	var gear: Dictionary = _players[player_id].equipped
	if gear[slot] == "": return {}
	var removed := {}
	removed[slot] = gear[slot]
	gear[slot] = ""
	if slot == "main" and State.ITEMS.get(gear.off, {}).get("category") == "1h":
		removed.off = gear.off
		gear.off = ""
	return removed

func to_dict(include_identities: bool = false) -> Dictionary:
	var players := _players.values().duplicate(true)
	if include_identities and not _guest_identities.is_empty():
		for player in players:
			if _guest_identities.has(player.player_id):
				player.identity_hash = _guest_identities[player.player_id]
	return {"next_id":_next_id, "players":players}

## Legacy campaigns seeded Aldous first and did not persist host ownership.
## Guest records have an explicit player flag. An unmarked, renamed or missing
## starter cannot be distinguished from a companion; create a fresh host on load.
static func legacy_host(entry: Dictionary) -> bool:
	return int(entry.get("id", 0)) == 1 and entry.get("name") == DEFAULT_HOST_NAME and not bool(entry.get("player", false))

static func saved_records(data: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var legacy := not data.has("players")
	var entries: Variant = data.get("mercenaries" if legacy else "players", [])
	if entries is Array:
		for entry in entries:
			if not entry is Dictionary:
				continue
			if legacy and (bool(entry.get("recruit", false)) or bool(entry.get("kit_locked", false)) or (not bool(entry.get("player", false)) and not legacy_host(entry))):
				continue
			result.append(entry)
	return result

func from_dict(data: Dictionary, allow_identities: bool = true) -> void:
	clear()
	var key := "player_id" if data.has("players") else "id"
	for entry in saved_records(data):
		var id := int(entry.get(key, 0))
		if id > 0 and not has(id):
			_restore(id, entry)
			if allow_identities and entry.get("identity_hash") is String and _digest_pattern.search(entry.identity_hash) != null:
				_guest_identities[id] = entry.identity_hash
	_next_id = maxi(_next_id, int(data.get("next_id", 1)))

## Only the Ember Staff ever granted this lesson. An explicit new choice
## (including a deliberate return to Throw) always outranks the old lesson.
static func _saved_skill(source: Dictionary) -> String:
	if not source.has("skill_id"):
		var picks: Variant = source.get(KEY_STARTER_PICKS)
		if picks is Dictionary and picks.get("staff_fire") == "ember_edge":
			return "ember_edge"
	var id: Variant = source.get("skill_id")
	return id if id is String and Skills.valid(id) else "throw"

func _restore(id: int, source: Dictionary) -> void:
	var max_hp := maxf(1.0, float(source.get("max_health", Contracts.BASE_MAX_HEALTH)))
	var state := clampi(int(source.get("state", Contracts.HealthState.ALIVE)), Contracts.HealthState.ALIVE, Contracts.HealthState.DEAD)
	var skill_f: Variant = source.get("skill_f_id")
	_players[id] = {
		"player_id":id, "name":str(source.get("name", "Player")),
		"health":clampf(float(source.get("health", max_hp)), 0.0, max_hp) if state == Contracts.HealthState.ALIVE else 0.0,
		"max_health":max_hp, "state":state,
		"downed_seconds":maxf(0.0, float(source.get("downed_seconds", 0.0))) if state == Contracts.HealthState.DOWNED else 0.0,
		"equipped":_equipment(source.get("equipped")),
		"gear_area":"town", "practice_weapon":"", "practice_offhand":"",
		"starter_picks":sanitise_starter_picks(source.get(KEY_STARTER_PICKS)),
		"skill_id":_saved_skill(source),
		"skill_f_id":skill_f if skill_f is String and Skills.valid(skill_f) else Skills.DEFAULT_F,
	}
	_next_id = maxi(_next_id, id + 1)
