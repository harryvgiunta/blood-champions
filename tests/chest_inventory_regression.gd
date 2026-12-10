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
	var starter := Rules.primary_starter(body.rig)
	director.admin_kill_all()
	director.tick(0.2)
	var chest: Node3D
	for prop in director._props:
		var payload := Props.payload_of(prop)
		if Props.prop_kind(prop) == "chest" and int(payload.get("owner", 0)) == 1 and payload.get("offer_kind") == "skill":
			chest = prop
			break
	if not check(is_instance_valid(chest), "clearing the first wave stands a private ability chest"): return
	var serial := int(chest.get_meta("serial"))
	var offers: Array = director.offers_of(Props.payload_of(chest), 1)
	var id := ""
	for raw in offers:
		var offer := str(raw)
		check(run.can_gain_ability(offer), "offered ability fits the wielded weapon: " + offer)
		if id.is_empty() or (id == starter and offer != starter): id = offer
	if not check(not id.is_empty(), "the actual chest has a selectable ability"): return
	body.global_position = chest.global_position + Vector3.BACK
	director._open_chest(serial, body)
	var before: int = run.ability_level(id)
	var result: Dictionary = director.choose_draft(1, serial, offers.find(id), id)
	game.roguelite_hud.close_all()
	if not check(result.get("ok", false) and director.prop_for_serial(serial) == null, "a real accepted choice spends its chest"): return
	check(run.ability_level(id) == before + 1, "exactly one rank is granted")
	var duplicate: Dictionary = director.choose_draft(1, serial, offers.find(id), id)
	check(not duplicate.get("ok", false) and run.ability_level(id) == before + 1, "stale choice cannot pay the same rank twice")
	var hud = _emblem(id)
	if not check(hud != null and hud.is_visible_in_tree(), "the awarded passive appears on the combat HUD"): return
	check(hud.level == before + 1 and hud.icon == Rules.icon_texture(id), "HUD shows the paid ability's exact rank and icon")
	game.paperdoll.open(run.player_id)
	if not check(game.paperdoll.ability_rows.has(id), "the earned attack is on the unified inventory"): return
	var tile = game.paperdoll.ability_rows[id]
	check(tile.is_visible_in_tree() and tile.level == hud.level and tile.tooltip_text == hud.tooltip_text,
		"HUD and inventory agree on the paid ability's rank and effect")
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
	var remaining = _emblem(id)
	check(remaining == null if id != starter else remaining != null and remaining.level == 1, "returning to town releases awarded ranks")

func _emblem(id: String):
	for tile in game.hud.passive_tiles():
		if tile.id == id: return tile
	return null
