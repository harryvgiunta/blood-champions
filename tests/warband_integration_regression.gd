extends SceneTree
## The world's wiring: the pieces that are not a walk and not a fight, but that a
## campaign still cannot open without.
##
## Phase A's unit tests prove each module on its own. This one proves the place
## they are bolted into: the campaign scene opens on a real trail bookmark, seats
## its bodies, and then
##
##   1. builds the one `WarbandAbilities` scene and binds every seated body to it,
##      so a looted weapon's cue can actually spawn its arrow;
##   2. paints the HUD with the host's stamina pool and equipped starter passive;
##   3. opens and closes the campaign menu from a real Escape key without pausing
##      the tree;
##   4. fields the connected host without spawning saved, disconnected guests.

const WorldScene := "res://scenes/warband_world.tscn"
const AbilityRules = preload("res://scripts/ability_rules.gd")
const TEST_SAVE := "user://warband_integration_player.json"
const WARBAND_SAVE := "user://warband_integration_warband.json"
## The bookmark the world opens on: on the trail, past the cages, so the opening
## lesson and its pause card are behind the warband.
const TRAIL_POINT := Vector3(0.0, 0.0, -90.0)
## How long the world gets to build, seat and settle before the checks read it.
const SETTLE_SECONDS := 1.0
## A hang is a failure, not a test that never ends.
const WATCHDOG_SECONDS := 25.0

var state
var warband
var flow
var game
var checks := 0
var failures := 0
var _done := false


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("INTEGRATION_FAIL  ", message)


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
	flow = root.get_node("GameFlow")
	state.save_path = TEST_SAVE
	state.reset(false)
	warband.save_path = WARBAND_SAVE
	warband.reset_state()
	flow.active = false

	var host_id: int = warband.ensure_host_player()
	warband.enlist_player("Bram", [host_id])
	warband.save_checkpoint("trail_start", "trail", TRAIL_POINT,
		"THE CAMP IS BEHIND YOU")
	flow.world_start = "checkpoint"

	var watchdog := Timer.new()
	watchdog.name = "Watchdog"
	watchdog.wait_time = WATCHDOG_SECONDS
	watchdog.one_shot = true
	watchdog.timeout.connect(_on_watchdog)
	root.add_child(watchdog)
	watchdog.start()

	game = load(WorldScene).instantiate()
	root.add_child(game)
	if not game.has_method("stats"):
		check(false, "the world scene loaded without its script")
		_finish()
		return
	current_scene = game
	# A start that ever raises the opening's tips must not leave a panel over the
	# world: this run reads the world, not the lesson.
	if game.tips != null and is_instance_valid(game.tips):
		game.tips.hide()

	await create_timer(SETTLE_SECONDS).timeout
	check_world_pieces()
	await check_menu()
	check_player_ownership(host_id)
	_finish()


func _on_watchdog() -> void:
	check(false, "the world did not settle inside %.0f s" % WATCHDOG_SECONDS)
	_finish()


# --- the pieces the world builds ------------------------------------------

func check_world_pieces() -> void:
	# The one ability scene, and one binding per seated body. A body whose cue is
	# not wired starts a skill clock that fires into nothing.
	check(game.abilities != null, "the world builds the ability scene")
	var bound: Array = game.abilities.bound_bodies() if game.abilities != null else []
	check(game.bodies.size() > 0, "the bookmark fielded a warband (%d bodies)" % game.bodies.size())
	check(bound.size() == game.bodies.size(),
		"every seated body is bound to the abilities (%d of %d)"
		% [bound.size(), game.bodies.size()])

	# The HUD is painted against a living body, not idling at zero.
	var bar: ProgressBar = game.hud.stamina_bar()
	check(bar != null, "the HUD carries a stamina bar")
	if bar != null:
		check(bar.max_value > 0.0, "the stamina bar has a real maximum (%.1f)" % bar.max_value)
		var host = game.controller.body_for_peer(1)
		check(host != null and is_equal_approx(bar.max_value, host.max_stamina),
			"the stamina maximum belongs to the local player")
		if host != null:
			var tiles: Array = game.hud.passive_tiles()
			check(tiles.size() == 1 and tiles[0].id == AbilityRules.primary_starter(host.rig)
				and tiles[0].level == 1, "the HUD shows the local weapon's starter at its initial rank")


# --- the menu --------------------------------------------------------------

## Escape as the player sends it: a real key event through the input pipeline, so
## this proves the world's binding and not just the private method behind it.
func _press_escape() -> void:
	_press_key(KEY_ESCAPE)


## One real key event through the input pipeline, so a binding is proved and not
## just the private method behind it.
func _press_key(keycode: int) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = keycode
	event.pressed = true
	Input.parse_input_event(event)


func check_menu() -> void:
	check(game.menu != null, "the world builds the campaign menu")
	if game.menu == null:
		return
	_press_escape()
	await process_frame
	await process_frame
	check(game.menu.is_open(), "Escape opens the pause menu")
	check(paused, "opening the pause menu in solo pauses the world")

	_press_escape()
	await process_frame
	await process_frame
	check(not game.menu.is_open(), "a second Escape closes the pause menu")
	check(not paused, "closing the pause menu resumes the world")

	_press_key(KEY_P)
	await process_frame
	await process_frame
	check(game.menu.is_open() and paused, "P pauses the world and opens the pause menu")
	_press_key(KEY_P)
	await process_frame
	await process_frame
	check(not game.menu.is_open() and not paused, "a second P resumes the world")


func check_player_ownership(host_id: int) -> void:
	var host = game.controller.active_body()
	check(host != null and game.controller.body_for_peer(1) == host,
		"the host controls the body assigned to its peer")
	check(game.controller.player_of(host) == host_id, "the host keeps its saved character id")
	check(warband.roster.count() == 2 and game.bodies == [host],
		"a saved guest without a connection is not spawned as another fighter")


# --- done ------------------------------------------------------------------

func _finish() -> void:
	if _done:
		return
	_done = true
	if is_instance_valid(game):
		game.queue_free()
	await process_frame
	if flow != null:
		flow.active = false
		flow.world_start = "camp"
	_remove(TEST_SAVE)
	_remove(WARBAND_SAVE)
	print("WARBAND_INTEGRATION_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)
