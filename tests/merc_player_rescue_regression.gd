extends SceneTree
## Exercise the production scene clock, soul router and AI. Nobody presses G,
## writes movement intent, teleports the medic or advances a channel by hand.

const Contracts = preload("res://scripts/warband/warband_contracts.gd")
const PREFIX := "user://merc_player_rescue_"
const PEER := 7
var game
var failures := 0
var completions: Array = []

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("MERC_PLAYER_RESCUE_FAIL  " + message)

func run() -> void:
	var state = root.get_node("PlayerState")
	var band = root.get_node("Warband")
	var meta = root.get_node("Roguelite")
	state.save_path = PREFIX + "player.json"
	band.save_path = PREFIX + "band.json"
	meta.save_path = PREFIX + "meta.json"
	state.reset(false)
	band.reset_state()
	meta.reset(false)
	var host_id: int = band.add_mercenary("Host")
	var guest_id: int = band.add_mercenary("Guest")
	var medic_id: int = band.add_mercenary("Medic")
	band.save_checkpoint("trail_start", "trail", Vector3(6, 0, -90), "RESCUE")
	var flow = root.get_node("GameFlow")
	flow.active = false
	flow.world_start = "checkpoint"
	game = load("res://scenes/warband_world.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	var controller = game.controller
	var host = controller.body_of(host_id)
	var guest = controller.body_of(guest_id)
	var medic = controller.body_of(medic_id)
	var seated: bool = host != null and guest != null and medic != null \
		and controller.active_body() == host and controller.activate(PEER, guest_id).ok
	check(seated, "campaign fields a possessed host and remote peer, and a free medic")
	if seated:
		game.revive.complete.connect(func(peer: int, patient): completions.append([peer, patient]))
		var post: Vector3 = medic.global_position
		check(post.distance_to(host.global_position) > Contracts.REVIVE_REACH,
			"the trail posts put the medic outside revive reach")
		host.take_damage(1000.0, -1)
		check(host.downed and not host.home_ground and not host.expendable,
			"the living host falls on campaign ground, still occupied")
		await expect_rescue(host, medic)
		check(Vector2(post.x, post.z).distance_to(Vector2(medic.position.x, medic.position.z)) > 0.3,
			"the medic covered the gap under its own AI and body physics")
		check(controller.active_body() == host, "campaign rescue leaves the host in their body")
		if failures == 0:
			await check_run(host, guest, medic)
	game.queue_free()
	await process_frame
	for suffix in ["player.json", "band.json", "meta.json"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PREFIX + suffix))
	print("MERC_PLAYER_RESCUE_REGRESSION failures=", failures)
	quit(1 if failures else 0)

func check_run(host, guest, medic) -> void:
	var director = game.roguelite
	# Use the actual populated market stop; no chest, clear or transition may
	# supply the stand-up. Its perimeter threats need not be killed to rescue.
	var started: bool = director.start_run().ok and director.admin_goto_level(6).ok
	check(started and director.shop_level, "the party fields on the live market floor")
	if not started:
		return
	guest.take_damage(1000.0, -1)
	check(guest.downed and guest.roguelite_hold_downed and not guest.expendable,
		"the run holds the occupied guest on the ground")
	await expect_rescue(guest, medic, host)
	check(director.is_running() and director.level == 6 and game.controller.active_body(PEER) == guest,
		"the merc saved a remote-owned body without changing level, seat or chest state")
	# During that hold the host also fell. The director must have left the merc
	# time to work when no human stood, but still wipe when even the medic falls.
	check(host.downed, "the other occupied patient did not inherit the guest channel")
	guest.enter_downed(-1)
	medic.enter_downed(-1)
	for frame in 5:
		await physics_frame
	check(not director.is_running(), "with no standing human or hireling the run wipes")

func expect_rescue(patient, medic, other = null) -> void:
	var began := -1
	var held := ceili(Contracts.REVIVE_CHANNEL_SECONDS * Engine.physics_ticks_per_second)
	var before := completions.size()
	for frame in held + 240:
		await physics_frame
		if not patient.downed:
			check(began >= 0 and frame - began >= held - 1, "no stand-up before the full channel")
			break
		if began < 0 and game.revive.target_of(ReviveChannel.ALLY_PEER) == patient:
			began = frame
			check(game.revive.actor_of(ReviveChannel.ALLY_PEER) == medic,
				"the actual medic, never a standing player, holds the channel")
			if other != null:
				other.enter_downed(-1)
	check(completions.size() == before + 1 and completions.back() == [ReviveChannel.ALLY_PEER, patient],
		"the squad's one channel completed on the fallen player")
	check(patient.alive and not patient.downed and is_equal_approx(patient.health,
		patient.max_health * Contracts.REVIVE_HEALTH_FRACTION), "the patient stands at revive health")
