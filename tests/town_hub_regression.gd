extends SceneTree
## One local character can reach the town services and manage a personal pack.
##
## The town is not a scene of its own; it is loaded here by asking the world to
## put the warband down at its town end, which is exactly what a
## resumed save does.

const VoiceLibrary = preload("res://scripts/audio/voice_library.gd")

const TEST_SAVE := "user://town_hub_state.json"
const WARBAND_SAVE := "user://town_hub_warband.json"
const WORLD := "res://scenes/warband_world.tscn"

var game
var state
var warband
var checks := 0
var failures := 0

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("TOWN_FAIL  ", message)

func _initialize() -> void:
	call_deferred("run")

func _remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func run() -> void:
	_remove(TEST_SAVE)
	_remove(WARBAND_SAVE)
	state = root.get_node("PlayerState")
	warband = root.get_node("Warband")
	state.save_path = TEST_SAVE
	state.reset(false)
	warband.save_path = WARBAND_SAVE
	warband.reset_state()
	var flow = root.get_node("GameFlow")
	flow.active = false
	flow.world_start = "town"

	game = load(WORLD).instantiate()
	if game == null:
		check(false, "the world scene loads")
		print("TOWN_HUB_REGRESSION checks=", checks, " failures=", failures)
		quit(1)
		return
	root.add_child(game)
	await create_timer(0.6).timeout

	check_square()
	await check_inventory()

	if game != null and is_instance_valid(game):
		game.queue_free()
	await process_frame
	root.get_node("GameFlow").world_start = "town"
	_remove(TEST_SAVE)
	_remove(WARBAND_SAVE)
	print("TOWN_HUB_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)

# --- the square ------------------------------------------------------------

func check_square() -> void:
	check(game.start_area == "town", "the world put the warband down at the town end (%s)" % game.start_area)
	check(warband.roster.count() == 1 and game.bodies.size() == 1,
		"a solo visit fields exactly one human character")
	var actor = game.controller.body_for_peer(1)
	check(actor != null and is_instance_valid(actor), "the player is inside a body")
	if actor != null and is_instance_valid(actor):
		check(bool(actor.get("alive")) and not bool(actor.get("downed")),
			"the body the player is inside is living")
		check(actor.global_position.distance_to(game.town.global_position) < 8.0,
			"the body starts in the square (%.1f m from the fire)"
			% actor.global_position.distance_to(game.town.global_position))
	var player_id: int = game.controller.player_for_peer(1)
	check(player_id > 0 and game.controller.player_of(actor) == player_id,
		"the host controls its own character")
	check(game.hud != null and game.paperdoll != null, "the HUD and character sheet exist")

	# The services are the merged objects, not town-local copies.
	check(game.town.service_at(game.town.to_global(Vector3(-8, 0, 4))).is_empty(),
		"the former chest plot no longer offers a service")
	check(game.town.service_at(game.town.to_global(Vector3(-8, 0, -6))).is_empty(),
		"the former hiring plot has no interaction")
	check(is_instance_valid(game.signpost), "the signpost stands in the square")
	check(game.service_point("altar") == Vector3.ZERO, "the annoint altar is not in this game")
	check(game.fire_light is OmniLight3D and game.fire_light.light_energy > 0.0,
		"the campfire casts light")
	check(game.flame is MeshInstance3D and game.flame.mesh != null, "the campfire has a flame mesh")

	# Point resolution: every ring names one service each, and the fire names
	# none of them.
	for service in ["quartermaster", "armory_item:bow_long", "roguelite_portal"]:
		var point: Vector3 = game.service_point(service)
		var named: String = game.service_at(point)
		check(named == service, "the %s ring resolves to itself (got '%s')" % [service, named])
	check(game.service_at(game.town.global_position) == "", "the fire is not a service")

	# The counters that can speak: every stall keeper and the quartermaster has a
	# voice the library knows, and each one stands inside its own ring - a counter
	# whose point fell outside its reach would greet nobody and never be heard.
	for service in game.town.KEEPER_VOICES.keys():
		var voice := str(game.town.KEEPER_VOICES[service])
		check(VoiceLibrary.VOICES.has(voice), "the %s counter speaks with an unknown voice" % service)
		check(game.service_at(game.service_point(service)) == service,
			"the %s counter is not reachable from its own point" % service)
	for service in game.town.VENDOR_SERVICES:
		check(game.town.KEEPER_VOICES.has(service), "the %s stall has no keeper voice" % service)

func check_inventory() -> void:
	var player_id: int = game.controller.player_for_peer(1)
	var original: String = warband.practice_weapon_of(player_id)
	check(not warband.grant_gear(player_id, "sword_short").ok, "town does not accept a physical gear receipt")
	var key := InputEventKey.new()
	key.keycode = KEY_I
	key.pressed = true
	game._unhandled_input(key)
	await process_frame
	var sheet = game.paperdoll
	check(sheet.is_open() and sheet.selected_player == player_id, "I opens this player's inventory at the fire")
	check(sheet.pack_rows.is_empty() and warband.pack_of(player_id).counts().is_empty(), "the town sheet contains no field gear")
	check(not game.inventory_action("drop", "worn", "main", original).ok and warband.practice_weapon_of(player_id) == original,
		"practice equipment cannot be released onto town ground")

