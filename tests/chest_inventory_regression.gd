extends SceneTree
## Follow an actual first-floor chest through the host choice, sheet, HUD and town return.

const World = preload("res://scenes/warband_world.tscn")
const Rules = preload("res://scripts/ability_rules.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
var game
var checks := 0
var failures := 0
var paths: Array[String] = []

func _initialize() -> void:
	call_deferred("_execute")

func check(ok: bool, message: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		push_error("CHEST_INVENTORY_FAIL  " + message)
	return ok

func _execute() -> void:
	for singleton in ["PlayerState", "Warband", "Roguelite"]:
		var store = root.get_node(singleton)
		var path := "user://chest_inventory_%d_%s.json" % [OS.get_process_id(), singleton]
		paths.append(path)
		store.save_path = path
		if singleton == "Warband": store.reset_state()
		else: store.reset(false)
	var flow = root.get_node("GameFlow")
	flow.active = false
	flow.world_start = "town"
	game = World.instantiate()
	root.add_child(game)
	current_scene = game
	for frame in 100:
		if is_instance_valid(game.controller) and is_instance_valid(game.controller.active_body()): break
		await physics_frame
	if check(is_instance_valid(game.controller.active_body()) and game.roguelite.start_run().ok, "the local champion entered the island"):
		await _spend_chest()
	game.queue_free()
	await process_frame
	for path in paths:
		if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("CHEST_INVENTORY_REGRESSION checks=", checks, " failures=", failures)
	quit(int(failures != 0))

func _spend_chest() -> void:
	var director = game.roguelite
	var run = director.player_of_peer(1)
	var body = run.body
	director.admin_kill_all()
	director.tick(0.2)
	check(director._owed_chests.size() == 1 and not director._opened.has("chest"),
		"clearing floor 1 stands one unified personal reward chest sealing the gate")
	director.admin_goto_level(5)
	director.admin_kill_all()
	director.tick(0.2)
	var chest: Node3D
	for prop in director._props:
		var payload := Props.payload_of(prop)
		if Props.prop_kind(prop) == "chest" and int(payload.get("owner", 0)) == 1 and bool(payload.get("unified", false)):
			chest = prop
			break
	if not check(is_instance_valid(chest), "clearing milestone floor 5 stands one unified personal chest"): return
	var serial := int(chest.get_meta("serial"))
	var gold_before := int(director.gold())
	body.global_position = chest.global_position + Vector3.BACK
	director._open_chest(serial, body)
	check(int(director.gold()) > gold_before and game.roguelite_hud.draft_open(),
		"opening the boss unified chest pays gold and opens Slide 1 (Skill Path)")
	# Claim Slide 1 (Skill Path) -> advances smoothly into Slide 2 (PoE Gear Drop)!
	var skill_offers: Array = director._offers_for(serial, 1)
	if not check(not skill_offers.is_empty(), "Slide 1 offers Skill Path choices"): return
	var sk_res: Dictionary = director.choose_draft(1, serial, 0, str(skill_offers[0]))
	if not check(sk_res.get("ok", false) and sk_res.has("next_slide"), "claiming Slide 1 advances to Slide 2 (Gear Drop)"): return
	var payload := Props.payload_of(chest)
	var offers: Array = director.offers_of(payload, 1)
	var gear_map: Dictionary = payload.get("gear", {})
	if not check(offers.size() == 3 and gear_map.size() == 3, "Slide 2 offers three rolled PoE pieces"): return
	var pick_idx := -1
	var pick_id := ""
	for i in offers.size():
		var uid := str(offers[i])
		var piece: Dictionary = gear_map.get(uid, {})
		if str(piece.get("slot", "")) != "main":
			pick_idx = i
			pick_id = uid
			break
	if not check(pick_idx >= 0 and not pick_id.is_empty(), "the gear slide contains an equippable armor or jewelry offer"): return
	var chosen_piece: Dictionary = gear_map[pick_id]
	var result: Dictionary = director.choose_draft(1, serial, pick_idx, pick_id)
	game.roguelite_hud.close_all()
	if not check(result.get("ok", false) and director.prop_for_serial(serial) == null, "a real accepted final slide spends its unified chest"): return
	check(run.armor_piece(str(chosen_piece.slot)) == chosen_piece, "the claimed PoE piece is equipped in its slot")
	var duplicate: Dictionary = director.choose_draft(1, serial, pick_idx, pick_id)
	check(not duplicate.get("ok", false), "stale choice cannot spend the chest twice")
	game.paperdoll.open(run.player_id)
	check(game.paperdoll.is_open(), "paperdoll opens cleanly with run PoE gear worn")
	game.paperdoll.close()
	var owner := int(run.player_id)
	var practice := str(game.warband.practice_weapon_of(owner))
	check(not game.warband.is_in_town(owner) and director.admin_give_weapon(1, "staff_fire").ok
		and game.warband.grant_gear(owner, "shield_wood").ok, "field gear can be fitted and carried inside the expedition")
	var visitor := int(game.warband.enlist_player("Departed"))
	const VISITOR_PEER := 901
	game.spawn_peer(VISITOR_PEER, visitor)
	director.peer_field_ready(VISITOR_PEER)
	check(game.warband.grant_gear(visitor, "focus_tome").ok, "a late visitor has a personal field pack")
	game.remove_peer(VISITOR_PEER)
	director.peer_departed(VISITOR_PEER)
	check(game.warband.is_in_town(visitor) and game.warband.pack_of(visitor).counts().is_empty(),
		"disconnecting cannot smuggle a field item into the visitor's town seat")
	if not check(director.admin_goto_town().ok, "return to town closes the run"): return
	check(game.warband.is_in_town(owner) and game.warband.pack_of(owner).counts().is_empty()
		and body.rig.held_main_id == practice, "returning discards worn and carried field items, restoring the practice weapon")

func _emblem(id: String):
	for tile in game.hud.passive_tiles():
		if tile.id == id: return tile
	return null
