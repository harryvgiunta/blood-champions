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
	check(gear.get("main") == "bow_long" and gear.get("off") == "",
		"the host starts with one bow and an empty off hand")
	check(flow.transitions == 1, "one transition so far")
	check(int(state.credits) > 0, "the purse is the new-game purse, not a previous run's")

	# --- the warband survives the hand-off ----------------------------------
	var live: int = warband.roster.count()
	var reloaded := RosterScript.new()
	reloaded.from_dict(warband.to_dict().get("roster", {}))
	check(reloaded.count() == live, "the saved roster matches the live one")

	# --- the world is on disk ------------------------------------------------
	var body = world.bodies[0]
	warband.save_checkpoint("trail", "trail", body.global_position, "TRAIL")
	check(warband.has_checkpoint(), "the world writes a bookmark")
	warband.save_state()
	check(FileAccess.file_exists(WARBAND_SAVE), "the world is on disk")

	# --- PLAY again resumes the same world ----------------------------------
	# The warband on disk is what a relaunch reads: reset, load, then PLAY.
	# A saved guest must not receive the host's body when PLAY wakes the host.
	var player_id := first
	var other_id: int = warband.enlist_player("Het", [player_id])
	warband.enter_field(other_id)
	warband.grant_gear(other_id, "dagger_iron", 2)
	warband.roster.set_state(player_id, Contracts.HealthState.DOWNED)
	warband.roster.set_health(player_id, 0.0)
	warband.save_state()
	warband.reset_state()
	check(not warband.has_checkpoint(), "a reset forgets the bookmark")
	warband.load_state()
	check(warband.pack_of(other_id).count("dagger_iron") == 2, "The trail checkpoint retains the guest's field pack before returning to town.")
	check(warband.roster.state_of(player_id) == Contracts.HealthState.ALIVE,
		"the load wakes the body the file carried down")
	check(warband.roster.health_of(player_id)
		>= warband.roster.max_health_of(player_id) * 0.5,
		"at half its own pool (%f)" % warband.roster.health_of(player_id))
	flow.play(port, "Kestrel")
	var resumed = await _wait_scene(WORLD, 12.0)
	check(resumed != null, "a second PLAY opens the world")
	if resumed == null:
		_finish()
		return
	check(flow.world_start == "town", "in Hearthstead, not on the bookmark (%s)" % flow.world_start)
	check(warband.has_checkpoint(), "and the bookmark is still on the save")
	check(flow.transitions == 2, "each door is one transition (%d)" % flow.transitions)
	var host_body = resumed.controller.body_for_peer(1)
	check(host_body != null and resumed.bodies == [host_body],
		"the square fields the host, not a disconnected guest")
	check(resumed.controller.player_of(host_body) == player_id and warband.roster.has(other_id),
		"the host resumes the same character without discarding the guest's record")
	check(resumed.hud.body_lines()[0] == "Kestrel" and host_body.display_name == "Kestrel"
		and warband.roster.name_of(other_id) == "Het", "a new PLAY name updates the returning host, not the guest")
	check(warband.is_in_town(other_id) and warband.pack_of(other_id).counts().is_empty() and warband.pack_of(player_id).counts().is_empty(), "PLAY returns the whole campaign to town; a disconnected guest cannot recover field stock by rejoining.")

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
