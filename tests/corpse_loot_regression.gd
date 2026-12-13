extends SceneTree
## Corpse looting regression for Ghost of the Warband: a fallen enemy as a
## container instead of a pile on the floor, the single booking path into the
## collector's kit, a second player's claim, a freed body that reports
## empty instead of crashing, and the corpse screen itself - open, list, take,
## strip, and refuse a piece that is already gone.

const StateScript = preload("res://scripts/player_state.gd")
const Pack = preload("res://scripts/warband/player_pack.gd")
const LootScript = preload("res://scripts/warband/loot_vacuum.gd")
const PanelScript = preload("res://scripts/warband/corpse_loot_panel.gd")

const TEST_SAVE := "user://corpse_loot_state.json"

## Each scenario uses its own item ids.
const BLADE := "sword_makeshift"
const RAG := "armor_makeshift_chest"
const SHIV := "dagger_ironwood"
const HOOD := "armor_leather_head"
const CLUB := "club_makeshift"
const SHIELD := "shield_wood"
const BRANCH := "branch_heavy"
const PANEL_BOW := "bow_short"
const PANEL_HELM := "armor_cloth_head"
const PANEL_SHIRT := "armor_naked_chest"

## A body that answers `gear_items()` the way an enemy does. `reads` proves the
## corpse record takes the kit once instead of asking a stripped body again.
class DummyCorpse extends Node3D:
	var carried: Array[String] = []
	var reads := 0

	func gear_items() -> Array[String]:
		reads += 1
		return carried.duplicate()

	func get_display_name() -> String:
		return "Camp Watcher"

var checks := 0
var failures := 0

var _warband = null
var _field: Node3D = null
var _host_id := -1
var _guest_id := -1
var _loot: WarbandLoot = null
## The body `check_single_take()` and `check_claim()` share.
var _single_corpse := 0
var _single_body: DummyCorpse = null

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("CORPSE_LOOT_FAIL  ", message)

func _initialize() -> void:
	call_deferred("run")

func _remove_test_save() -> void:
	if FileAccess.file_exists(TEST_SAVE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))

func run() -> void:
	_remove_test_save()
	var state = root.get_node("PlayerState")
	var warband = root.get_node("Warband")
	state.save_path = TEST_SAVE
	state.reset(false)
	warband.save_path = TEST_SAVE
	warband.reset_state()
	_host_id = warband.ensure_host_player()
	_guest_id = warband.enlist_player("Visiting looter", [_host_id])
	warband.enter_field(_host_id)
	warband.enter_field(_guest_id)
	_warband = warband

	_field = Node3D.new()
	_field.name = "Battlefield"
	root.add_child(_field)
	_loot = LootScript.new()
	_loot.name = "Loot"
	root.add_child(_loot)
	_loot.setup(warband, _field)
	_loot.collector_owner = func(peer: int) -> int: return _host_id if peer == 1 else (_guest_id if peer == 117 else -1)

	check_registration()
	check_single_take()
	check_claim()
	await check_freed_body()
	check_panel()

	_remove_test_save()
	print("CORPSE_LOOT_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)

# --- helpers ---------------------------------------------------------------

func _body(kit: Array[String], at: Vector3, tag: String) -> DummyCorpse:
	var body := DummyCorpse.new()
	body.name = tag
	body.carried = kit
	root.add_child(body)
	body.global_position = at
	return body

func _host_count(item_id: String) -> int:
	return int(_warband.pack_of(_host_id).count(item_id)) + _warband.roster.equipped_of(_host_id).values().count(item_id)

func _ids(items: Array) -> String:
	return str(items)

# --- registration ----------------------------------------------------------

func check_registration() -> void:
	var kit: Array[String] = [BLADE, RAG]
	var body := _body(kit, Vector3(3.0, 0.0, 2.0), "WatcherA")
	var corpse := _loot.register_corpse(body)
	check(corpse > 0, "a body carrying gear registers")
	check(body.reads == 1, "the kit is read once, got %d reads" % body.reads)
	check(_loot.has_corpse(corpse), "the corpse is there to search")
	check(_loot.corpse_items(corpse) == kit,
		"the corpse carries the body's kit, got %s" % _ids(_loot.corpse_items(corpse)))
	check(_loot.corpse_label(corpse) == "Camp Watcher",
		"the corpse names who fell, got %s" % _loot.corpse_label(corpse))
	check(_loot.corpse_position(corpse).distance_to(Vector3(3.0, 0.0, 2.0)) < 0.001,
		"the corpse reports where it lies")
	check(_loot.corpse_at(Vector3(3.4, 0.0, 2.2), 1.0) == corpse,
		"a body inside reach is found")
	check(_loot.corpse_at(Vector3(40.0, 0.0, 40.0), 2.0) == 0,
		"a body across the field is not in reach")
	check(_loot.corpse_ids().has(corpse), "the corpse is listed for looting")

	check(_loot.register_corpse(body) == corpse, "registering the same body twice keeps one record")
	check(body.reads == 1, "a second registration does not re-read a stripped body")
	check(_loot.corpse_ids().size() == 1, "one body, one corpse")

	var none: Array[String] = []
	var empty := _body(none, Vector3.ZERO, "WatcherEmpty")
	check(_loot.register_corpse(empty) == 0, "a body carrying nothing gets no corpse id")
	check(_loot.corpse_ids().size() == 1, "an empty body adds no corpse")

	# The first corpse is left with its kit for the next check.
	_single_corpse = corpse
	_single_body = body

# --- one piece at a time ---------------------------------------------------

func check_single_take() -> void:
	check(_host_count(BLADE) == 0, "the host does not carry the blade")
	var taken := _loot.take_from_corpse(_single_corpse, BLADE, 1)
	check(bool(taken.get("ok", false)), "a piece can be taken off a body")
	check(str(taken.get("item_id", "")) == BLADE, "the take names the piece")
	check(taken.message.contains("Equipped") and _warband.roster.equipped_of(_host_id).main == BLADE
		and _host_count(BLADE) == 1, "the single take equips the host and reports it")
	check(int(taken.get("remaining", -1)) == 1, "the take counts what is left")
	check(_loot.corpse_items(_single_corpse).size() == 1
		and _loot.corpse_items(_single_corpse)[0] == RAG,
		"the body no longer lists the piece, got %s" % _ids(_loot.corpse_items(_single_corpse)))

	var again := _loot.take_from_corpse(_single_corpse, BLADE, 117)
	check(not bool(again.get("ok", true)), "the same piece cannot be taken twice")
	check(str(again.get("message", "")).contains("not on that body"),
		"the refusal explains itself, got %s" % str(again.get("message", "")))
	check(_host_count(BLADE) == 1, "a refused take pays nothing")

	var stranger := _loot.take_from_corpse(_single_corpse, CLUB, 1)
	check(not bool(stranger.get("ok", true)), "a piece the body never carried is refused")
	check(_host_count(CLUB) == 0, "the pack has no spurious club")

# --- a guest's claim -------------------------------------------------------

func check_claim() -> void:
	var claimed := _loot.take_all_from_corpse(_single_corpse, 117)
	check(bool(claimed.get("ok", false)), "the guest takes all remaining gear")
	check(int(claimed.get("count", -1)) == 1, "the claim counts one piece")
	check((claimed.get("ids", []) as Array).has(RAG), "the claim names the piece")
	check(int(claimed.get("value", -1)) == Pack.value_of(RAG),
		"the claim values the piece by its catalog price")
	check(_warband.roster.equipped_of(_guest_id).chest == RAG and _host_count(RAG) == 0, "the guest alone wears the rag")
	check(_loot.corpse_items(_single_corpse).is_empty(), "an empty corpse reports empty")
	check(not _loot.corpse_ids().has(_single_corpse), "a stripped body drops out of the loot list")
	check(_loot.corpse_at(_single_body.global_position, 5.0) == 0,
		"a stripped body is no longer lootable")

	var again := _loot.take_all_from_corpse(_single_corpse, 1)
	check(not bool(again.get("ok", true)), "a second claim reports empty")
	check(int(again.get("count", -1)) == 0, "a second claim takes nothing")
	check(not _warband.pack_of(_guest_id).owns(RAG) and _warband.roster.equipped_of(_guest_id).chest == RAG
		and _host_count(RAG) == 0, "a second claim cannot duplicate a piece")
	check(not _loot.has_corpse(_single_corpse), "a stripped body is no longer offered")

	var late := _loot.take_from_corpse(_single_corpse, RAG, 117)
	check(not bool(late.get("ok", true)), "a stripped body refuses a piece")
	check(str(late.get("message", "")).contains("nothing left"),
		"the empty body says so, got %s" % str(late.get("message", "")))

	var club_kit: Array[String] = [CLUB]
	var club_body := _body(club_kit, Vector3(-4.0, 0.0, 1.0), "WatcherClub")
	var club_corpse := _loot.register_corpse(club_body)
	check(club_corpse > 0, "the club carrier registers")
	check(club_corpse != _single_corpse, "every body gets its own stable id")
	var claimed_club := _loot.take_all_from_corpse(club_corpse, 1)
	check(int(claimed_club.get("count", -1)) == 1, "take all collects only the chosen corpse's kit")
	check(_warband.roster.equipped_of(_host_id).main == CLUB and _loot.pickups().size() == 1
		and _loot.pickups()[0].item_id == BLADE, "taking a replacement leaves the old blade on the ground")
	check(int(_loot.take_all_from_corpse(club_corpse, 117).get("count", -1)) == 0,
		"the same id cannot claim twice")
	check(_host_count(CLUB) == 1, "the club is still one copy")

	check(_loot.battlefield_value()
		== Pack.value_of(BLADE) + Pack.value_of(RAG)
		+ Pack.value_of(CLUB),
		"every corpse take is in the battle ledger, got %d" % _loot.battlefield_value())

# --- the body that is gone -------------------------------------------------

func check_freed_body() -> void:
	var kit: Array[String] = [SHIELD, BRANCH]
	var body := _body(kit, Vector3(9.0, 0.0, 9.0), "WatcherFreed")
	var corpse := _loot.register_corpse(body)
	check(corpse > 0, "the doomed body registers")
	var taken := _loot.take_from_corpse(corpse, SHIELD, 1)
	check(bool(taken.get("ok", false)), "the shield comes off before the body goes")
	check(_host_count(SHIELD) == 1, "the host carries the shield")

	body.queue_free()
	await process_frame
	check(_loot.corpse_items(corpse).is_empty(), "a freed body reports empty, not stale")
	check(not _loot.has_corpse(corpse), "a freed body is forgotten")
	check(not _loot.corpse_ids().has(corpse), "a freed body is not offered to players")
	check(_loot.corpse_position(corpse) == Vector3.ZERO, "a freed body has no position")
	check(_loot.corpse_at(Vector3(9.0, 0.0, 9.0), 5.0) == 0, "a freed body cannot be found")

	var after := _loot.take_from_corpse(corpse, BRANCH, 117)
	check(not bool(after.get("ok", true)), "taking from a freed body is refused")
	check(_host_count(BRANCH) == 0, "a freed body's piece is not credited")
	check(int(_loot.take_all_from_corpse(corpse, 117).get("count", -1)) == 0,
		"claiming a freed body reports empty instead of crashing")

# --- the corpse screen -----------------------------------------------------

func check_panel() -> void:
	var kit: Array[String] = [PANEL_BOW, PANEL_HELM]
	var body := _body(kit, Vector3(8.0, 0.0, 8.0), "WatcherPanel")
	var corpse := _loot.register_corpse(body)
	check(corpse > 0, "the screen's body registers")

	var panel = PanelScript.new()
	panel.name = "CorpseScreen"
	root.add_child(panel)
	panel.configure(_warband)
	check(not panel.is_open(), "the corpse screen starts closed")
	check(not panel.open_corpse(_loot, 0), "there is no body at corpse id 0")
	check(not panel.open_corpse(null, corpse), "a screen with no vacuum opens nothing")
	check(not panel.is_open(), "a refused open shows nothing")

	check(panel.open_corpse(_loot, corpse), "the screen opens on a body holding gear")
	check(panel.is_open() and panel.showing_corpse(), "the screen is open on the corpse")
	check(panel._identity.text == "Camp Watcher", "the corpse view identifies the owner of the contents")
	check(panel.corpse_rows.size() == 2,
		"the screen lists every carried piece, got %d" % panel.corpse_rows.size())
	check(str(panel.corpse_rows[0]["item_id"]) == PANEL_BOW, "the list keeps the carry order")
	check(str(panel.corpse_rows[0]["name"]) == str(StateScript.ITEMS[PANEL_BOW]["name"]),
		"a row wears the catalog name, got %s" % str(panel.corpse_rows[0]["name"]))
	check(int(panel.corpse_rows[0]["value"]) == Pack.value_of(PANEL_BOW),
		"a row carries the catalog value")
	panel.corpse_rows[1].button.pressed.emit()
	check(_host_count(PANEL_HELM) == 0 and _loot.corpse_items(corpse).has(PANEL_HELM),
		"inspecting a helm leaves it on the body")
	panel.action_buttons.take.pressed.emit()
	check(_host_count(PANEL_HELM) == 1, "Take transfers the selected helm to its collector")
	check(panel.corpse_rows.size() == 1, "the taken piece leaves the list")
	check(_loot.corpse_items(corpse).size() == 1, "the taken piece leaves the body")

	var taken: Dictionary = panel.take_piece(PANEL_BOW)
	check(bool(taken.get("ok", false)), "the last piece can be taken on demand")
	check(_host_count(PANEL_BOW) == 1 and _warband.roster.equipped_of(_host_id).main == PANEL_BOW,
		"the last piece is worn by the host")
	check(panel.corpse_rows.is_empty(), "a stripped body lists nothing")

	var stale: Dictionary = panel.take_piece(PANEL_BOW)
	check(not bool(stale.get("ok", true)), "a row whose piece is gone is refused")
	check(_host_count(PANEL_BOW) == 1, "a stale click cannot duplicate a piece")

	var all: Dictionary = panel.take_all()
	check(not bool(all.get("ok", true)), "TAKE ALL on an empty body reports empty")
	check(int(all.get("count", -1)) == 0, "TAKE ALL on an empty body takes nothing")
	check(_host_count(PANEL_BOW) == 1 and _host_count(PANEL_HELM) == 1,
		"the host carries one copy of each piece")

	panel.close()
	check(not panel.is_open(), "close() closes the screen")
	check(not panel.showing_corpse(), "close() leaves the corpse")
	check(not panel.open_corpse(_loot, corpse), "a stripped body opens no screen")

	# One screen, both jobs: the same node still dresses the warband.
	panel.open(_host_id)
	check(panel.is_open() and not panel.showing_corpse(),
		"the same screen opens the warband's gear")
	check(panel.selected_player == _host_id and panel.slot_rows["main"]["item_id"] == PANEL_BOW,
		"the host's own bow replaces the corpse's emptied main-hand row")
	panel.close()

	var shirt_kit: Array[String] = [PANEL_SHIRT]
	var shirt_body := _body(shirt_kit, Vector3(12.0, 0.0, 0.0), "WatcherShirt")
	var shirt_corpse := _loot.register_corpse(shirt_body)
	check(panel.open_corpse(_loot, shirt_corpse), "the screen opens on a second body")
	check(panel.corpse_rows.size() == 1, "the second body lists its own kit")
	check(str(panel.corpse_rows[0]["item_id"]) == PANEL_SHIRT,
		"the second body's row is its own piece")
	panel.close()

	var controller := preload("res://scripts/warband/possession_controller.gd").new()
	_field.add_child(controller)
	controller.setup(_warband, null, _field)
	controller.spawn_player(1, _host_id, Vector3.ZERO, true)
	controller.spawn_player(117, _guest_id, shirt_body.global_position, true)
	_loot.collector_owner = controller.player_for_peer
	var host_kit: Dictionary = _warband.roster.equipped_of(_host_id)
	var guest_take := _loot.take_from_corpse(shirt_corpse, PANEL_SHIRT, 117)
	check(guest_take.ok and _warband.pack_of(_guest_id).count(PANEL_SHIRT) == 1,
		"selected corpse gear goes in the pack of the guest mapped to the ENet peer")
	check(_warband.roster.equipped_of(_host_id) == host_kit and _host_count(PANEL_SHIRT) == 0,
		"the host neither wears nor carries the guest's piece")
