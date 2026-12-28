extends SceneTree
## BLOOD CHAMPIONS: the two doors on the title, through the real `GameFlow` and
## the real world scene.
##
## PLAY opens the one world in Hearthstead, outfits the host on the first
## press and hosts it; the next PLAY resumes the same world on its save; the
## warband, roster and purse survive every hand-off; and leaving the world never
## strands the flow. The world's own content is proven by its own regression -
## this one proves the loop is wired.

const Contracts = preload("res://scripts/warband/warband_contracts.gd")
const RosterScript = preload("res://scripts/warband/warband_roster.gd")

const TEST_SAVE := "user://game_flow_state.json"
const WARBAND_SAVE := "user://game_flow_warband.json"
## The campaign is one world: the wood, the trail and the town are the same scene.
const WORLD := "res://scenes/warband_world.tscn"

var flow
var warband
var state
var checks := 0
var failures := 0

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("FLOW_FAIL  ", message)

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

	# --- PLAY: Hearthstead, a fresh warband and a fresh purse -----------------
	check(int(state.credits) > 0, "the purse starts with the new-game credits")
	var old_host: int = warband.ensure_host_player()
	warband.enlist_player("Survivor", [old_host])
	var stale: int = warband.roster.count()
	check(stale == 2, "a warband stands before PLAY opens the world (%d)" % stale)
	_remove(WARBAND_SAVE) # PLAY with no campaign on disk must discard stale live records.

	flow.active = true
	var port := _free_udp_port()
	flow.play(port, "Rowan")
	var world = await _wait_scene(WORLD, 12.0)
	check(world != null, "PLAY opens the world")
	if world == null:
		_finish()
		return
	check(flow.world_start == "town", "at Hearthstead, which is where a game starts")
	check(world.bodies.size() == 1 and warband.roster.count() == 1,
		"a new solo campaign fields and records only its host")
	var first: int = world.controller.player_for_peer(1)
	check(world.hud.body_lines()[0] == "Rowan", "a new host's portrait shows the name entered for PLAY")
	var gear: Dictionary = warband.roster.equipped_of(first)
	check(gear.get("main") == "bow_twig" and gear.get("off") == ""
		and gear.get("chest") == "armor_starter_bow_chest",
		"the host starts with the Twig Bow, an empty off hand, and Forest Scout starter garb")
	check(flow.transitions == 1, "one transition so far")
	check(int(state.credits) > 0, "the purse is the new-game purse, not a previous run's")

	# --- the warband stays strictly in-memory (no disk persistence) ---------
	var live: int = warband.roster.count()
	var reloaded := RosterScript.new()
	reloaded.from_dict(warband.to_dict().get("roster", {}))
	check(reloaded.count() == live, "the replicated roster snapshot matches the live one")
	warband.add_supply("bandage", 4)
	warband.add_supply("potion", 3)
	state.add_credits(777)
	check(not warband.save_state() and not state.save_state(), "gameplay state refuses writing to disk")
	check(not FileAccess.file_exists(WARBAND_SAVE) and not FileAccess.file_exists(TEST_SAVE),
		"no warband or purse save files are written to disk")

	# --- PLAY again starts a completely fresh session -----------------------
	var other_id: int = warband.enlist_player("Het", [first])
	warband.enter_field(other_id)
	warband.grant_gear(other_id, "dagger_iron", 2)
	flow.play(port, "Kestrel")
	var resumed = await _wait_scene(WORLD, 12.0)
	check(resumed != null, "a second PLAY opens the world")
	if resumed == null:
		_finish()
		return
	check(flow.world_start == "town", "in Hearthstead (%s)" % flow.world_start)
	check(flow.transitions == 2, "each door is one transition (%d)" % flow.transitions)
	var host_body = resumed.controller.body_for_peer(1)
	check(host_body != null and resumed.bodies == [host_body] and warband.roster.count() == 1,
		"a fresh PLAY session starts cleanly with only the host (no persisted guests)")
	check(resumed.hud.body_lines()[0] == "Kestrel" and host_body.display_name == "Kestrel",
		"the new PLAY name is applied to the fresh host")
	check(warband.supply_count("bandage") == 0 and warband.supply_count("potion") == 0,
		"bandages and potions reset to 0 on a new session")
	check(int(state.credits) == state.STARTING_CREDITS,
		"gold resets to starting session amount on a new session (%d)" % int(state.credits))
	check(not FileAccess.file_exists(WARBAND_SAVE) and not FileAccess.file_exists(TEST_SAVE),
		"still no gameplay save files exist on disk")

	# --- EXIT TO TITLE leaves the flow usable -------------------------------
	flow.active = false
	check(flow.last_scene == WORLD, "the flow remembers the scene it opened (%s)" % flow.last_scene)

	_finish()

func _free_udp_port() -> int:
	var socket := PacketPeerUDP.new()
	check(socket.bind(0) == OK, "the test finds a free UDP port")
	var free_port := socket.get_local_port()
	socket.close()
	return free_port


func _finish() -> void:
	flow.leave_warband()
	flow.active = false
	_remove(TEST_SAVE)
	_remove(WARBAND_SAVE)
	if current_scene != null:
		current_scene.queue_free()
		await process_frame
	print("GAME_FLOW_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)

func _wait_scene(path: String, timeout: float) -> Node:
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await create_timer(0.1).timeout
		var scene := current_scene
		if scene != null and scene.scene_file_path == path:
			# One more beat so the scene's `_ready` (bodies, HUD) has run.
			await create_timer(0.4).timeout
			scene = current_scene
			if scene != null and scene.scene_file_path == path:
				return scene
	return null
