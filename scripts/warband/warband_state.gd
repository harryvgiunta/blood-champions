extends Node
## Campaign characters and inventory. The scene owns live bodies and peer bindings;
## PlayerState owns the local purse. A borrowed campaign is a read-only mirror.

signal changed
signal armed(player_ids: Array)

const SaveFileScript = preload("res://scripts/save_file.gd")
const RosterScript = preload("res://scripts/warband/warband_roster.gd")
const PackScript = preload("res://scripts/warband/player_pack.gd")
const State = preload("res://scripts/player_state.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const EquipmentRules = preload("res://scripts/equipment_rules.gd")
const Weapons = preload("res://scripts/roguelite/weapon_registry.gd")
const Skills = preload("res://scripts/skills/skill_rules.gd")
const SAVE_VERSION := 28
const DEFAULT_SAVE_PATH := "user://warband_state.json"
const CHECKPOINT_AREAS := ["trail", "town"]
const WAKE_HEALTH_FRACTION := 0.5
const STARTING_WEAPON := "bow_long"
const LENT_MESSAGE := "Only the host can change campaign gear and gold."

var roster: WarbandRoster = RosterScript.new()
var _packs: Dictionary = {} # Persistent character id -> PlayerPack
var host_player_id := -1
var worn_copies: Dictionary = {} # player_id:slot -> {item, ordinal}
var checkpoint: Dictionary = {}
var supplies := {"bandage":0, "potion":0}
var save_path := DEFAULT_SAVE_PATH
var lent := false
var _lent_gold := 0
var _local_books: Dictionary = {}

func _ready() -> void:
	var slots := get_node_or_null("/root/SaveSlots")
	if slots != null and not str(slots.active).is_empty():
		save_path = slots.warband_path(slots.active)

func gold() -> int:
	if lent:
		return _lent_gold
	var state := get_node_or_null("/root/PlayerState") if is_inside_tree() else null
	return int(state.credits) if state != null else 0

func reset_gold() -> void:
	if lent or not is_inside_tree():
		return
	get_node("/root/PlayerState").reset()
	changed.emit()

func spend_gold(amount: int, combat_receipt: bool = false) -> bool:
	if lent:
		return false
	if amount <= 0:
		return true
	if gold() < amount:
		return false
	get_node("/root/PlayerState").add_credits(-amount, combat_receipt)
	return true

func award_gold(amount: int, combat_receipt: bool = false) -> void:
	if amount != 0 and not lent and is_inside_tree():
		var state := get_node_or_null("/root/PlayerState")
		if state != null:
			state.add_credits(amount, combat_receipt)

func _flush_owned_purse() -> bool:
	if not is_inside_tree() or self != get_node_or_null("/root/Warband"):
		return true
	var state := get_node_or_null("/root/PlayerState")
	return state == null or state.flush_purse()

func lend(data: Dictionary, gold_amount: int) -> void:
	if not lent:
		_flush_owned_purse()
		# Preserve live gear AND our host-only bindings while borrowing a campaign.
		_local_books = _snapshot(false, true)
	lent = true
	_lent_gold = maxi(0, gold_amount)
	from_dict(data, true)

func lend_purse(amount: int) -> void:
	if lent and _lent_gold != maxi(0, amount):
		_lent_gold = maxi(0, amount)
		changed.emit()

func end_loan() -> void:
	if not lent:
		return
	lent = false
	_lent_gold = 0
	var local := _local_books
	_local_books = {}
	# Joining from the title may predate loading the local save into memory.
	if not local.roster.players.is_empty() or not load_state():
		from_dict(local, true)

func _refuse(reason: String) -> Dictionary:
	return {"ok":false, "message":reason}

func pack_of(player_id: int) -> PackScript:
	return _packs.get(player_id)

func ensure_host_player() -> int:
	if roster.has(host_player_id) or lent:
		return host_player_id
	host_player_id = roster.create(RosterScript.DEFAULT_HOST_NAME)
	_issue_starting_weapon(host_player_id)
	return host_player_id

## The host supplies a digest, never the guest's raw token. Local callers
## without an identity can still resume an unambiguous unbound guest.
func enlist_player(player_name: String, excluded_ids: Array = [], identity: String = "") -> int:
	if lent:
		return -1
	ensure_host_player()
	var named := player_name.strip_edges()
	if named.is_empty():
		named = "Guest"
	var id := roster.enlist_guest(named, host_player_id, excluded_ids, identity)
	if id > 0 and not _packs.has(id):
		_issue_starting_weapon(id)
	return id

## A starter is issued on character creation, never inferred from acquired gear.
func _issue_starting_weapon(player_id: int, notify: bool = true) -> void:
	_packs[player_id] = PackScript.new()
	roster.find(player_id).practice_weapon = STARTING_WEAPON
	_restore_town_kit(player_id)
	if notify:
		armed.emit([player_id])
		changed.emit()

func practice_weapon_of(player_id: int) -> String:
	return str(roster.find(player_id).get("practice_weapon", ""))

func is_in_town(player_id: int) -> bool:
	return roster.find(player_id).get("gear_area", "town") == "town"

func enter_field(player_id: int, expedition: bool = false) -> void:
	var player := roster.find(player_id)
	var area := "expedition" if expedition else "trail"
	if lent or player.is_empty() or player.gear_area == area:
		return
	player.gear_area = area
	pack_of(player_id).read_only = false
	changed.emit()

func enter_town(player_id: int) -> void:
	if lent or is_in_town(player_id):
		return
	_restore_town_kit(player_id)
	armed.emit([player_id])
	changed.emit()

func _restore_town_kit(player_id: int) -> void:
	var player := roster.find(player_id)
	pack_of(player_id).discard_for_town()
	_set_practice_kit(player, worn_copies)

static func _set_practice_kit(player: Dictionary, claims: Dictionary) -> void:
	player.gear_area = "town"
	player.equipped = RosterScript.empty_equipment()
	player.equipped.main = player.practice_weapon
	player.equipped.off = player.practice_offhand
	_claim_town_kit(player, claims)

static func _claim_town_kit(player: Dictionary, claims: Dictionary) -> void:
	for slot in EquipmentRules.SLOTS:
		var key := _copy_key(player.player_id, slot)
		var id: String = player.equipped[slot]
		if id.is_empty(): claims.erase(key)
		else: claims[key] = {"item":id, "ordinal":PackScript.ARMORY_ISSUE}

func player_ids() -> Array[int]:
	return roster.ids()

func wake_downed() -> Array[int]:
	var result: Array[int] = []
	for id in roster.ids():
		if roster.revive(id, WAKE_HEALTH_FRACTION):
			result.append(id)
	return result

# Equipment moves are single transactions: validate the destination before
# taking a copy, then return each displaced item under its existing serial.
func equip_player(player_id: int, slot: String, item_id: String) -> Dictionary:
	if lent:
		return _refuse(LENT_MESSAGE)
	if is_in_town(player_id):
		return _refuse("Field gear cannot be equipped in town.")
	if not roster.has(player_id) or not EquipmentRules.allowed(State.ITEMS.get(item_id, {}), slot):
		return _refuse("That gear cannot be fitted here.")
	var pack := pack_of(player_id)
	if roster.find(player_id).equipped[slot] == item_id:
		if not is_armory_issue(player_id, slot) or not pack.owns(item_id):
			return {"ok":true, "message":"Already equipped.", "displaced":{}}
	var serial := pack.lowest_serial(item_id)
	if serial < 0:
		return _refuse("There is no spare copy in your pack.")
	var result := roster.equip(player_id, slot, item_id)
	if not result.ok:
		return result
	pack.remove(item_id, 1, serial)
	for old_slot in result.displaced:
		_return_piece(player_id, old_slot, result.displaced[old_slot])
	worn_copies[_copy_key(player_id, slot)] = {"item":item_id, "ordinal":serial}
	armed.emit([player_id])
	changed.emit()
	return result

## A pickup owns a new physical copy even if the pack or the worn slot already
## contains the same catalog id. Only owned equipment can become loose loot.
func pickup_gear(player_id: int, item_id: String) -> Dictionary:
	if lent or is_in_town(player_id) or not roster.is_alive(player_id):
		return _refuse("Cannot collect gear now.")
	var slot := EquipmentRules.auto_slot(State.ITEMS.get(item_id, {}), roster.find(player_id).equipped)
	if slot.is_empty() or EquipmentRules.bare_garment(item_id):
		return grant_gear(player_id, item_id)
	var result := roster.equip(player_id, slot, item_id, true)
	if not result.ok: return result
	for old_slot: String in result.displaced.keys():
		if is_armory_issue(player_id, old_slot) or EquipmentRules.bare_garment(result.displaced[old_slot]):
			result.displaced.erase(old_slot)
		worn_copies.erase(_copy_key(player_id, old_slot))
	worn_copies[_copy_key(player_id, slot)] = {"item":item_id, "ordinal":pack_of(player_id).mint_serial(item_id)}
	armed.emit([player_id])
	changed.emit()
	return result

## The authenticated counter selects a practice issue, never a physical copy.
func fit_armory(player_id: int, slot: String, item_id: String, issue: bool) -> Dictionary:
	if lent or not roster.has(player_id) or not is_in_town(player_id) or not issue or not Weapons.armory_fits_slot(item_id, slot):
		return _refuse("Choose practice gear for this hand at the town armory.")
	var player := roster.find(player_id)
	var practice: String = player.practice_weapon if slot == "main" else player.practice_offhand
	if player.equipped[slot] != item_id or practice != item_id:
		var result := _fit_issue(player_id, slot, item_id)
		if not result.ok: return result
		player.practice_weapon = player.equipped.main
		player.practice_offhand = player.equipped.off if Weapons.armory_fits_slot(player.equipped.off, "off") else ""
		armed.emit([player_id])
		changed.emit()
	return {"ok":true, "item_id":item_id, "message":"Practice gear selected."}

## F9 loans change the live kit, not the chosen practice kit or the player's
## unlocks. The director supplies one piece or a complete, validated armor set.
func fit_admin_gear(player_id: int, pieces: Dictionary) -> Dictionary:
	if lent:
		return _refuse(LENT_MESSAGE)
	for slot: String in pieces:
		var result := _fit_issue(player_id, slot, pieces[slot])
		if not result.ok: return result
	armed.emit([player_id])
	changed.emit()
	return {"ok":true}

func _fit_issue(player_id: int, slot: String, item_id: String) -> Dictionary:
	# An identical owned piece must keep its serial, even under a run overlay.
	if roster.find(player_id).equipped[slot] == item_id:
		return {"ok":true}
	var result := roster.equip(player_id, slot, item_id)
	if result.ok:
		for displaced in result.displaced:
			_return_piece(player_id, displaced, result.displaced[displaced])
		worn_copies[_copy_key(player_id, slot)] = {"item":item_id, "ordinal":PackScript.ARMORY_ISSUE}
	return result

func unequip_player(player_id: int, slot: String) -> String:
	if lent:
		return ""
	var taken := _remove_worn(player_id, slot, false)
	if not taken.is_empty():
		armed.emit([player_id])
		changed.emit()
	return taken

## Only the explicitly dropped piece leaves the owner's inventory. A dependent
## offhand returns to its pack under its own serial, or retires if issued.
func _remove_worn(player_id: int, slot: String, drop: bool) -> String:
	var removed := roster.unequip(player_id, slot)
	if removed.is_empty(): return ""
	var town := is_in_town(player_id)
	if town:
		var player := roster.find(player_id)
		if removed.has("main"): player.practice_weapon = ""
		if removed.has("off"): player.practice_offhand = ""
	for hand: String in removed:
		if town or (drop and hand == slot):
			worn_copies.erase(_copy_key(player_id, hand))
		else:
			_return_piece(player_id, hand, removed[hand])
	return removed[slot]

static func _copy_key(player_id: int, slot: String) -> String:
	return "%d:%s" % [player_id, slot]

func _return_piece(player_id: int, slot: String, item_id: String) -> void:
	var key := _copy_key(player_id, slot)
	var claim: Dictionary = worn_copies.get(key, {})
	worn_copies.erase(key)
	pack_of(player_id).add(item_id, 1, int(claim.get("ordinal", -1)) if claim.get("item") == item_id else -1)

func is_armory_issue(player_id: int, slot: String) -> bool:
	return worn_copies.get(_copy_key(player_id, slot), {}).get("ordinal") == PackScript.ARMORY_ISSUE

## A receipt, not an unlock: duplicates are physical copies and always count.
func grant_gear(player_id: int, item_id: String, count: int = 1) -> Dictionary:
	var pack := pack_of(player_id)
	if lent or is_in_town(player_id) or pack == null or pack.add(item_id, count) < 0:
		return _refuse("Cannot grant that piece.")
	changed.emit()
	return {"ok":true, "item_id":State.migrate_item_id(item_id), "count":count, "message":"Added to your pack."}

## The world validates the caller and spawns the pickup only after this succeeds.
func take_player_drop(player_id: int, kind: String, key: String, expected: String = "") -> Dictionary:
	if lent or is_in_town(player_id) or not roster.is_alive(player_id):
		return _refuse("Cannot drop gear now.")
	var item_id := key
	match kind:
		"pack":
			if not pack_of(player_id).remove(item_id):
				return _refuse("That piece is no longer in your pack.")
		"worn":
			item_id = expected
			if item_id.is_empty() or roster.find(player_id).equipped.get(key) != item_id:
				return _refuse("That piece is no longer worn.")
			if is_armory_issue(player_id, key):
				return _refuse("Issued gear cannot be dropped.")
			_remove_worn(player_id, key, true)
			armed.emit([player_id])
		_:
			return _refuse("Unknown gear slot.")
	changed.emit()
	return {"ok":true, "item_id":item_id, "count":1, "message":"Dropped."}

## Both bindings belong to the character, independent of the weapon starter.
func skill_for(player_id: int, secondary: bool = false) -> String:
	var player := roster.find(player_id)
	return player.get("skill_f_id", Skills.DEFAULT_F) if secondary else player.get("skill_id", "throw")

func choose_skill(player_id: int, id: String, secondary: bool = false) -> Dictionary:
	if lent or not is_in_town(player_id) or not roster.is_alive(player_id) or roster.health_of(player_id) <= 0:
		return _refuse("Choose a skill on your living character in town.")
	if not Skills.lectern_ids.has(id):
		return _refuse("That skill is not offered at the lectern.")
	var previous := skill_for(player_id, secondary)
	if id != previous:
		var player := roster.find(player_id)
		var key := "skill_f_id" if secondary else "skill_id"
		player[key] = id
		if not save_state():
			player[key] = previous
			return _refuse("Could not save your skill. Your previous choice is still equipped.")
		armed.emit([player_id])
		changed.emit()
	return {"ok":true, "skill_id":id, "message":"Equipped on %s: %s." % ["G" if secondary else "F", Skills.title(id)]}

func starter_choices(player_id: int, main_id: String) -> Dictionary:
	var picks := roster.starter_picks_of(player_id)
	if not picks.has(main_id): return {}
	var family := AbilityRules.starter_family_for_item(State.ITEMS.get(main_id, {}))
	return {} if family.is_empty() else {family: picks[main_id]}

func choose_starter(player_id: int, weapon_id: String, ability_id: String) -> Dictionary:
	if lent or not is_in_town(player_id) or not roster.is_alive(player_id):
		return _refuse("Choose a starter on your living character in town.")
	var gear := roster.equipped_of(player_id)
	var item: Dictionary = State.ITEMS.get(weapon_id, {})
	var dual: bool = State.ITEMS.get(gear.off, {}).get("category") == "1h"
	if weapon_id != gear.main or not AbilityRules.is_valid_item_starter(item, ability_id, dual):
		return _refuse("That starter does not belong to the held weapon.")
	var picks: Dictionary = roster.find(player_id).starter_picks
	var normal: String = AbilityRules.STARTER_BY_FAMILY[AbilityRules.starter_family_for_item(item)]
	if picks.get(weapon_id, normal) != ability_id:
		if ability_id == normal:
			picks.erase(weapon_id)
		else:
			picks[weapon_id] = ability_id
		save_state()
		armed.emit([player_id])
		changed.emit()
	return {"ok":true, "weapon":weapon_id, "ability":ability_id, "message":"Starter: %s." % AbilityRules.by_id(ability_id).name}

static func supply_kind_of(item_id: String) -> String:
	return str(State.ITEMS.get(item_id, {}).get("supply", ""))

func supply_count(kind: String) -> int:
	return int(supplies.get(kind, 0))

func has_supply(kind: String) -> bool:
	return supply_count(kind) > 0

func add_supply(kind: String, count: int = 1) -> int:
	if not lent and supplies.has(kind) and count > 0:
		supplies[kind] += count
		changed.emit()
	return supply_count(kind)

func take_supply(kind: String) -> bool:
	if lent or not has_supply(kind):
		return false
	supplies[kind] -= 1
	changed.emit()
	return true

func buy_gear(item_id: String) -> Dictionary:
	var kind := supply_kind_of(item_id)
	if lent or kind.is_empty():
		return _refuse("Only the host can buy stocked medicine.")
	var count := State.item_bundle(item_id)
	var item: Dictionary = State.ITEMS[item_id]
	var cost := int(item.price) * count
	if not spend_gold(cost):
		return _refuse("You need %d gold; you have %d." % [cost, gold()])
	var held := add_supply(kind, count)
	return {"ok":true, "item_id":item_id, "supply":kind, "count":count, "cost":cost, "held":held,
		"message":"Bought %s for %d gold. You carry %d." % [item.name, cost, held]}

func reset_state() -> void:
	if lent:
		return
	from_dict({})

## Only trail gear can be restored at a trail checkpoint. Island gear rides
## live co-op snapshots, never an unrelated bookmark on disk.
func to_dict(for_disk: bool = false) -> Dictionary:
	return _snapshot(for_disk, for_disk)

func _snapshot(for_disk: bool, include_identities: bool) -> Dictionary:
	var saved := roster.to_dict(include_identities)
	var claims := worn_copies.duplicate(true)
	var trail := checkpoint_area() == "trail"
	for player in saved.players:
		var id := int(player.player_id)
		if player.gear_area == "town" and not for_disk:
			continue
		if not for_disk or (trail and player.gear_area == "trail"):
			player["pack"] = pack_of(id).to_dict()
		else:
			_set_practice_kit(player, claims)
	return {"version":SAVE_VERSION, "roster":saved, "host_player_id":host_player_id,
		"worn_copies":claims, "checkpoint":checkpoint.duplicate(true), "supplies":supplies.duplicate()}

func from_dict(data: Dictionary, live: bool = false, force_town: bool = false) -> void:
	checkpoint = sanitise_checkpoint(data.get("checkpoint"))
	var trail := not force_town and checkpoint_area() == "trail"
	var saved: Dictionary = data.get("roster", {}) if data.get("roster") is Dictionary else {}
	roster.from_dict(saved, not lent)
	host_player_id = int(data.get("host_player_id", -1)) if saved.has("players") else -1
	if not roster.has(host_player_id):
		host_player_id = -1
	_packs.clear()
	worn_copies.clear()
	var claims: Dictionary = data.worn_copies if data.get("worn_copies") is Dictionary else {}
	var seen := {}
	var legacy := not saved.has("players")
	var records := RosterScript.saved_records(saved)
	for entry in records:
		var id := int(entry.get("id" if legacy else "player_id", 0))
		if not roster.has(id) or seen.has(id):
			continue
		seen[id] = true
		if legacy and RosterScript.legacy_host(entry):
			host_player_id = id
		var player := roster.find(id)
		var practice := ""
		if entry.has("practice_weapon"):
			practice = State.migrate_item_id(str(entry.practice_weapon))
		else:
			# Old saves recorded an armory choice only while its loan was worn.
			var key := _copy_key(id, "main")
			var hand := "%s:%d" % [key, clampi(int(entry.get("active_set", 0)), 0, 1)] if legacy else key
			var claim: Variant = claims.get(hand, claims.get(key))
			if claim is Dictionary and int(claim.get("ordinal", -1)) == PackScript.ARMORY_ISSUE and State.migrate_item_id(str(claim.get("item", ""))) == player.equipped.main:
				practice = str(player.equipped.main)
		player.practice_weapon = practice if Weapons.armory_fits_slot(practice, "main") else ""
		var off := State.migrate_item_id(str(entry.get("practice_offhand", "")))
		if not entry.has("practice_offhand"):
			var old_shield := str(entry.get("practice_shield", ""))
			if State.ITEMS.get(old_shield, {}).get("category") == "shield": off = old_shield
		if Weapons.armory_fits_slot(off, "off") and EquipmentRules.off_allowed(State.ITEMS.get(player.practice_weapon, {}), State.ITEMS[off]):
			player.practice_offhand = off
		var area := str(entry.get("gear_area", "trail" if trail else "town"))
		if not force_town and ((live and area in ["trail", "expedition"]) or (trail and area == "trail")):
			player.gear_area = area
		var pack := PackScript.new()
		_packs[id] = pack
		if not is_in_town(id) and entry.get("pack") is Dictionary:
			pack.from_dict(entry.pack)
	# Collective stock predates personal packs. Only a real field checkpoint
	# may adopt it; a town has no physical gear to recover.
	if int(data.get("version", 0)) < 23 and data.get("stash") is Dictionary:
		if host_player_id < 0:
			host_player_id = roster.create(RosterScript.DEFAULT_HOST_NAME)
			_issue_starting_weapon(host_player_id, false)
			if trail:
				roster.find(host_player_id).gear_area = "trail"
				pack_of(host_player_id).read_only = false
		if not is_in_town(host_player_id):
			pack_of(host_player_id).from_dict(data.stash)
	for entry in records:
		var id := int(entry.get("id" if legacy else "player_id", 0))
		if seen.erase(id):
			if not is_in_town(id):
				_restore_gear(id, entry, claims, legacy)
			elif live and not force_town:
				# Mirror the actual issued outfit, including the host's F9 choices.
				pack_of(id).discard_for_town()
				_claim_town_kit(roster.find(id), worn_copies)
			else:
				_restore_town_kit(id)
	if lent:
		for id in _packs:
			pack_of(id).read_only = true
	var stock: Dictionary = data.supplies if data.get("supplies") is Dictionary else {}
	for kind in supplies:
		supplies[kind] = maxi(0, int(stock.get(kind, 0)))
	changed.emit()

## Only the raised `equipped` dictionary can dress a player. Old spare hands and
## now-illegal worn gear go to inventory once, unless they were personal loans.
func _restore_gear(id: int, source: Dictionary, claims: Dictionary, legacy: bool) -> void:
	var pack := pack_of(id)
	var worn_serials := {}
	var equipped: Dictionary = source.equipped if source.get("equipped") is Dictionary else {}
	var gear := roster.equipped_of(id)
	var raised := clampi(int(source.get("active_set", 0)), 0, 1) if legacy else 0
	for slot in EquipmentRules.SLOTS:
		var item_id := State.migrate_item_id(str(equipped.get(slot, "")))
		if not State.ITEMS.has(item_id):
			continue
		var key := _copy_key(id, slot)
		var lookup := "%s:%d" % [key, raised] if legacy and slot in ["main", "off"] else key
		var serial := _restore_serial(pack, item_id, claims.get(lookup, claims.get(key)), worn_serials)
		if gear[slot] == item_id:
			if serial >= 0:
				worn_serials.get_or_add(item_id, {})[serial] = true
			worn_copies[key] = {"item":item_id, "ordinal":serial}
		else:
			pack.add(item_id, 1, serial)
	if not legacy:
		return
	var old_hands: Variant = source.get("weapon_sets")
	if not old_hands is Array or old_hands.size() != 2 or not old_hands[1 - raised] is Dictionary:
		return
	var spare: Dictionary = old_hands[1 - raised]
	for slot in ["main", "off"]:
		var item_id := State.migrate_item_id(str(spare.get(slot, "")))
		if State.ITEMS.has(item_id):
			var key := _copy_key(id, slot)
			var claim: Variant = claims.get("%s:%d" % [key, 1 - raised])
			if claim == null and item_id != State.migrate_item_id(str(equipped.get(slot, ""))):
				claim = claims.get(key)
			pack.add(item_id, 1, _restore_serial(pack, item_id, claim, worn_serials))

func _restore_serial(pack: PackScript, item_id: String, claim: Variant, worn_serials: Dictionary) -> int:
	var serial := -1
	if claim is Dictionary and State.migrate_item_id(str(claim.get("item", ""))) == item_id:
		serial = int(claim.get("ordinal", -1))
	if serial == PackScript.ARMORY_ISSUE:
		return serial
	if serial < 0 or pack.has_serial(item_id, serial) or worn_serials.get(item_id, {}).has(serial):
		return pack.mint_serial(item_id)
	pack.reserve_serial(item_id, serial)
	return serial

func save_state() -> bool:
	if lent or not _flush_owned_purse():
		return false
	return SaveFileScript.write(save_path, to_dict(true))

func load_state(force_town: bool = false) -> bool:
	if lent or not _flush_owned_purse():
		return false
	var opened: Dictionary = SaveFileScript.inspect(save_path)
	if not opened.get("ok", false):
		if opened.get("problem") != "missing":
			push_warning("Warband: cannot open %s (%s)" % [save_path, opened.get("problem")])
		return false
	var data: Dictionary = opened.data
	if int(data.get("version", 0)) > SAVE_VERSION:
		push_warning("Warband: %s is from a newer build" % save_path)
		return false
	from_dict(data, false, force_town)
	if not (data.get("roster") is Dictionary and data.roster.has("players")):
		ensure_host_player()
	wake_downed()
	armed.emit(roster.ids())
	return true

static func peek_save(path: String) -> Dictionary:
	var out := {"exists":SaveFileScript.exists(path), "roster":0, "checkpoint":{}}
	if out.exists:
		var opened: Dictionary = SaveFileScript.inspect(path)
		if opened.get("ok", false):
			var data: Dictionary = opened.data
			if data.get("roster") is Dictionary:
				out.roster = RosterScript.saved_records(data.roster).size()
			out.checkpoint = sanitise_checkpoint(data.get("checkpoint"))
	return out

func has_checkpoint() -> bool:
	return not checkpoint.is_empty()

func checkpoint_id() -> String:
	return str(checkpoint.get("id", ""))

func checkpoint_area() -> String:
	return str(checkpoint.get("area", ""))

func checkpoint_label() -> String:
	return str(checkpoint.get("label", ""))

func checkpoint_at() -> int:
	return int(checkpoint.get("at", 0))

func checkpoint_position() -> Vector3:
	return checkpoint_vector(checkpoint)

func checkpoint_standing() -> int:
	return int(host_player_id > 0 and not roster.is_dead(host_player_id))

func save_checkpoint(id: String, area: String, position: Vector3, label: String = "") -> Dictionary:
	if lent or not position.is_finite():
		return {}
	area = area if area in CHECKPOINT_AREAS else "town"
	checkpoint = {"id":id.strip_edges() if not id.strip_edges().is_empty() else area,
		"area":area, "position":[position.x,position.y,position.z], "label":label,
		"at":int(Time.get_unix_time_from_system())}
	save_state()
	changed.emit()
	return checkpoint.duplicate(true)

func clear_checkpoint() -> void:
	if not lent and not checkpoint.is_empty():
		checkpoint.clear()
		changed.emit()

static func sanitise_checkpoint(value: Variant) -> Dictionary:
	if not value is Dictionary or not value.get("area") in CHECKPOINT_AREAS or str(value.get("id", "")).strip_edges().is_empty() or not is_standable(value.get("position")):
		return {}
	return {"id":str(value.id).strip_edges(), "area":str(value.area), "position":value.position.duplicate(),
		"label":str(value.get("label", "")), "at":int(value.get("at", 0))}

static func checkpoint_vector(record: Dictionary) -> Vector3:
	var p: Variant = record.get("position")
	return Vector3(p[0], p[1], p[2]) if is_standable(p) else Vector3.ZERO

static func is_standable(p: Variant) -> bool:
	if not p is Array or p.size() != 3:
		return false
	for n in p:
		if typeof(n) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(n)):
			return false
	return true

func describe() -> String:
	return "players=%d gold=%d checkpoint=%s" % [roster.count(), gold(), checkpoint_id()]
