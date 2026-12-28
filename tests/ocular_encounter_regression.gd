extends SceneTree
const Director = preload("res://scripts/roguelite/run_director.gd")
const Ocular = preload("res://scripts/ocular_mob.gd")
const Field = preload("res://tools/creature_rehearsal_field.gd")
const Mirror = preload("res://scripts/roguelite/infernal_mirror.gd")
const Limits = preload("res://scripts/net_limits.gd")
var checks := 0
var failures := 0

func _initialize() -> void: call_deferred("run")

func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("OCULAR_ENCOUNTER: " + why)

func pools() -> void:
	var director := Director.new()
	var dice := RandomNumberGenerator.new()
	var rites := RandomNumberGenerator.new()
	var seen := {}
	for biome in ["wilderness", "caves", "arena"]:
		for level in [1, 3, 4, 7, 11, 18]:
			for sample in 24:
				dice.seed = sample + 5001
				rites.seed = sample + 9001
				var roster := director._roll_wave(level, biome, 45.0, {}, dice, rites)
				for spec in roster:
					if spec.kind != "ocular": continue
					check(biome != "arena" and level >= 4, "spiders stay out of the opening floors and Blood Pit")
					check(not spec.get("egg_sac", false) or level >= 7, "sac-carriers begin after the ordinary spider introduction")
					check(spec.species == "ocular_spider" and spec.has("seed") and not spec.get("elite", false),
						"the medium threat has an authoritative variant and seed, not a random guest or elite reroll")
					seen[biome + str(spec.egg_sac)] = true
				dice.seed = sample + 5001
				rites.seed = sample + 9001
				check(roster == director._roll_wave(level, biome, 45.0, {}, dice, rites), "private and committed wave rolls agree")
	for biome in ["wilderness", "caves"]:
		for carrier in [false, true]: check(seen.has(biome + str(carrier)), "both ocular variants are reachable in " + biome)
	director.free()

func replay(parent: Node3D) -> void:
	var receiver := Mirror.new()
	var begin := {"mob": "Eye", "cast": 1, "spell": "ocular_gaze", "cue": "begin", "revision": 0,
		"at": Vector3(0, 1.3, 0), "feet": Vector3.ZERO, "target": Vector3(0, 1, -8), "life": 0.8}
	var release := begin.merged({"cue": "release", "revision": 1, "life": 1.6}, true)
	var contact := release.merged({"cue": "contact", "revision": 2, "target": Vector3(2, 1, -8),
		"trails": [{"at": Vector3(2, 0, -8), "normal": Vector3.UP, "left": 2.0}]}, true)
	receiver.receive(parent, contact)
	var node = receiver._mobs.Eye.casts[1].node
	check(is_instance_valid(node) and node._trail_draw != null and node._trail_draw.visible
		and node._trail_draw.multimesh.visible_instance_count == 1,
		"contact-first replay reconstructs both tracked beam and burning ground")
	var shaft: Transform3D = node._parts[2].global_transform
	check((shaft * Vector3(0, -0.5, 0)).distance_to(contact.at) < 0.01
		and (shaft * Vector3(0, 0.5, 0)).distance_to(contact.target) < 0.01,
		"the rendered cylinder ends at the authoritative muzzle and impact, not a world-axis stretch")
	receiver.receive(parent, begin)
	receiver.receive(parent, release)
	receiver.receive(parent, contact)
	check(receiver._mobs.Eye.casts[1].node == node and node._revision == 2, "duplicate and reordered tell/release cannot rewind the tracked effect")
	var ended := contact.merged({"cue": "end", "revision": 3}, true)
	receiver.receive(parent, ended)
	receiver.receive(parent, contact.merged({"revision": 99}, true))
	check(node.is_queued_for_deletion() and not receiver._mobs.Eye.casts[1].has("node"), "terminal receipt cannot be overtaken by a late tracking update")
	receiver.receive(parent, contact.merged({"cast": 2}, true), 10.0)
	check(receiver._mobs.Eye.casts[2].node.is_queued_for_deletion(), "late join does not replay an expired flash or beam")
	receiver.clear()

func practice_brood() -> void:
	var band = root.get_node("Warband")
	band.save_path = "user://ocular_encounter_band.json"
	band.reset_state()
	var player: int = band.ensure_host_player()
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.size = Vector2i(320, 240)
	root.add_child(viewport)
	var guest := Field.new()
	guest._client = true
	guest.player_id = player
	viewport.add_child(guest)
	var host := Field.new()
	host.player_id = player
	root.add_child(host)
	host.link(guest)
	host.quarry.god_mode = true
	await physics_frame
	await physics_frame
	for count in [20, 50]:
		var reply: Dictionary = host.roguelite.admin_spawn_mob("ocular_spider_sac", "normal", 1)
		check(reply.ok, "a real surveyed practice post accepts a sac-carrier")
		if not reply.ok: continue
		var mother = host.subject(reply.names[0])
		mother.brood_count = count
		var copy = guest.subject(reply.names[0])
		check(copy is Ocular and copy.egg_sac and copy.replica, "the guest constructs the same white-sac variant before receiving a pose")
		await physics_frame
		var kills: int = host.roguelite.total_kills
		mother.take_damage(1.0e7, host.quarry.slot)
		check(host.roguelite.admin_spawned_count() == count and guest.roguelite.admin_spawned_count() == count,
			"the complete %d-child burst becomes registered bodies on both peers" % count)
		check(host.roguelite.total_kills == kills, "practice births and death cannot pay run kills")
		for label in host.roguelite.practice._events:
			var child = host.subject(label)
			var twin = guest.subject(label)
			check(child is Ocular and child.mob_id == "ocular_spiderling" and not child.egg_sac
				and twin is Ocular and twin.replica and twin.ocular_seed == child.ocular_seed,
				"every emitted child has the correct authoritative and replicated controller")
		for batch in Limits.batches(host.stream.collect_mob_entries(70.0, host.bodies), [100]):
			check(Limits.message_size([100, batch]) <= Limits.PAYLOAD, "the full live brood is split into valid mob datagrams")
		var again: int = host.roguelite.practice.count()
		mother.brood_released.emit([])
		check(host.roguelite.practice.count() == again, "a spent mother cannot register another burst")
		host.roguelite.admin_clear_spawned()
		await process_frame
		check(host.guards.is_empty() and guest.guards.is_empty() and not host.roguelite.practice.rites_open(),
			"dismiss removes the entire brood and its guest field without triggering more births")
	replay(host)
	host.other = null
	host.queue_free()
	viewport.queue_free()
	await process_frame
	await process_frame

func live_floor() -> void:
	for service in ["PlayerState", "Warband", "Roguelite"]:
		root.get_node(service).save_path = "user://ocular_floor_" + service + ".json"
	root.get_node("PlayerState").reset(false)
	root.get_node("Warband").reset_state()
	root.get_node("Roguelite").reset(false)
	root.get_node("GameFlow").world_start = "town"
	root.get_node("GameFlow").active = false
	var world = load("res://scenes/warband_world.tscn").instantiate()
	root.add_child(world)
	current_scene = world
	var run = world.roguelite
	var hero = world.controller.active_body()
	hero.god_mode = true
	check(run.start_run().ok and run.admin_goto_level(7).ok, "the ordinary Forest encounter can be entered")
	run._free_mobs()
	run.queue_clear()
	run._brood = null
	var dice := RandomNumberGenerator.new()
	dice.seed = 71
	var posts: Array[Vector3] = run.stage.spread_points(dice, 1, run._party_ground())
	check(not posts.is_empty(), "the level has a real clear landing for its spider")
	if not posts.is_empty():
		run._spawn_spec({"kind": "ocular", "species": "ocular_spider", "egg_sac": true, "seed": 8191, "brood_count": 20}, posts[0])
		var mother = run._mobs.back()
		check(mother.stare_seconds == 0.5, "Forest spiders use the short stare")
		await physics_frame
		await physics_frame
		mother.take_damage(1.0e7, hero.slot)
		check(run.live_mobs().size() == 20 and not run.level_cleared, "a Forest sac releases its full brood (no 0.25 throttle) that still counts toward the clear")
		for baby in run.live_mobs():
			check(baby is Ocular and run._mob_events.has(str(baby.name)) and world.guards.has(baby),
				"run births participate in targeting, kill accounting and network construction")
			baby.take_damage(1.0e7, hero.slot)
		run.tick(0.1)
		check(run.live_mobs().is_empty() and run.level_cleared, "killing the non-recursive brood completes the real floor")
		check(run.admin_goto_level(11).ok, "enter the Cave")
		run._spawn_spec({"kind": "ocular", "species": "ocular_spider", "egg_sac": true, "brood_count": 20}, run.stage.middle())
		var cave_spider = run._mobs.back()
		check(cave_spider.stare_seconds == 1.25 and cave_spider.brood_scale == 1.0,
			"the Cave keeps the full stare and brood")
	run._close_run()
	world.queue_free()
	await process_frame
	await root.get_node("Audio").finish_playback()

func run() -> void:
	pools()
	await practice_brood()
	await live_floor()
	print("OCULAR_ENCOUNTER_REGRESSION checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
