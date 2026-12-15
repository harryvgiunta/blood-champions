extends SceneTree
## godot --headless --path . --script res://tests/run_spawn_placement_regression.gd
## Positions and finished rank capsules are captured at construction, before any
## pursuit step. Query the mounted stage after physics has registered its shapes.
const SEED := 424242
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		push_error("RUN_SPAWN_PLACEMENT_FAIL  " + why)


func _run() -> void:
	for service in ["PlayerState", "Warband", "Roguelite"]:
		root.get_node(service).save_path = "user://spawn_placement_%s.save" % service
	root.get_node("PlayerState").reset(false)
	root.get_node("Warband").reset_state()
	root.get_node("Roguelite").reset(false)
	root.get_node("GameFlow").world_start = "town"
	root.get_node("GameFlow").active = false
	var game = load("res://scenes/warband_world.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	var run: RunDirector = game.roguelite
	seed(SEED)
	if not run.start_run().get("ok", false):
		check(false, "could not start run")
	else:
		for biome: String in ["wilderness", "caves", "arena"]:
			run.run_seed = SEED
			run._rng.seed = SEED
			run._rite_rng.seed = SEED ^ run.RITE_SALT
			run.stage_index = 1 if biome == "caves" else 0
			run.wave = run.BOSS_EVERY
			run._begin_island(biome)
			run._begin_level()
			if biome == "arena": run._spawn_next()
			if biome == "caves":
				check(run.live_mobs().size() <= 3 and not run._queue.is_empty(), "caves: hold back the boss escort")
				# Issue the entire escort on its timer before pursuit moves any
				# capsule. Check its landings as well as the initial formation.
				for arrival in run._queue.size(): run._tick_spawn(run._spawn_clock)
			await check_floor(run)
		run._close_run()
	game.queue_free()
	await process_frame
	await root.get_node("Audio").finish_playback()
	print("RUN_SPAWN_PLACEMENT_REGRESSION failures=", failures)
	quit(1 if failures else 0)


func check_floor(run: RunDirector) -> void:
	var stage := run.stage as RogueliteStage
	var tag := stage.biome_id
	var bodies := run.live_mobs()
	check(bodies.size() == (1 if tag == "arena" else run._roster.size()), tag + ": missing paid members")
	var queries: Array[PhysicsShapeQueryParameters3D] = []
	var occupied: Array[Vector2] = []
	var radii: Array[float] = []
	var bosses := 0
	var flyers := 0
	for mob in bodies:
		var spec: Dictionary = run._mob_specs[mob.get_instance_id()]
		if spec.get("boss", false): bosses += 1
		if spec.kind == "flying":
			check(mob is RunDirector.FlyingScript and mob.mob_id == spec.species, tag + ": real flying controller and species")
			if not spec.get("boss", false): flyers += 1
		var foot: Vector3 = mob.global_position
		check(run._mob_events[str(mob.name)].at == foot and stage.contains(foot), tag + ": constructor position")
		var found := false
		for child in mob.get_children():
			if not child is CollisionShape3D or not child.shape is CapsuleShape3D: continue
			var capsule := child.shape as CapsuleShape3D
			var q := PhysicsShapeQueryParameters3D.new()
			q.collision_mask = 1
			q.shape = capsule
			q.transform = child.global_transform
			queries.append(q)
			var centre := Vector2(q.transform.origin.x, q.transform.origin.z)
			for i in occupied.size():
				check(centre.distance_to(occupied[i]) >= capsule.radius + radii[i], tag + ": overlapping members")
			for player_at in run._party_ground():
				check(centre.distance_to(Vector2(player_at.x, player_at.z)) >= capsule.radius + 0.3,
					tag + ": overlaps party")
			occupied.append(centre)
			radii.append(capsule.radius)
			found = true
			break
		check(found, tag + ": no finished encounter capsule")
	check(bosses == 1, tag + ": missing ranked boss")
	check(flyers == 0 if tag == "arena" else flyers > 0, tag + ": ordinary flying group is on the actual level")
	var skip := stage.entry_posts(3)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var posts := stage.spread_points(rng, 24, skip)
	rng.seed = 77
	check(posts.size() == 24 and posts == stage.spread_points(rng, 24, skip), tag + ": seeded distribution")
	# Force a timed candidate to be occupied rather than depending on the odds.
	rng.seed = 31
	var first := stage.random_point(rng, 6.0)
	skip.append(first)
	rng.seed = 31
	var next := stage.random_point(rng, 6.0, skip)
	check(first.is_finite() and next.is_finite() and Vector2(first.x - next.x, first.z - next.z).length() >= 3.2,
		tag + ": timed spawn ignored a live reservation")
	# Independent of the stage's own predicate: sweep a boss-sized contact
	# volume at every seeded post, including the alternate timed landing.
	var envelope := CapsuleShape3D.new()
	envelope.radius = 1.05
	envelope.height = 3.05 * 1.50
	if next.is_finite(): posts.append(next)
	for post in posts:
		var q := PhysicsShapeQueryParameters3D.new()
		q.collision_mask = 1
		q.shape = envelope
		q.transform.origin = post + Vector3.UP * envelope.height * 0.5
		queries.append(q)
	await physics_frame
	await physics_frame
	var space := stage.get_world_3d().direct_space_state
	for q in queries:
		var hits := space.intersect_shape(q, 1)
		check(hits.is_empty(), "%s: initial ranked capsule intersects stage at %s: %s" % [tag, q.transform.origin, hits])
	if tag == "arena":
		# Saturate the actual usable disc with reservations, including its rim.
		# Neither the random fallback nor crowd overflow may invent an unsafe foot.
		var full: Array[Vector3] = []
		for x in range(-32, 33, 4):
			for z in range(-32, 33, 4): full.append(stage.floor_point(Vector2(x, z)))
		check(stage.spread_points(rng, 3, full).is_empty() and not stage.random_point(rng, 6.0, full).is_finite(),
			tag + ": exhausted floor issued an unchecked post")
		check_retry(run, stage)
		return
	# Negative control against a rendered boundary face, not the placement
	# index: a ranked capsule touching solid geometry may never be posted there.
	var exercised := 0
	for mesh: MeshInstance3D in stage.arena_layout.model.find_children("Boundary*", "MeshInstance3D", true, false):
		var faces := mesh.mesh.get_faces()
		if faces.size() < 3: continue
		var point := stage.to_local(mesh.to_global((faces[0] + faces[1] + faces[2]) / 3.0))
		var edge := Vector2(point.x, point.z)
		check(not stage.crowd_ground(edge, 2.0), "%s: boss allowed against rendered boundary %s" % [tag, point])
		exercised += 1
	check(exercised > 0, tag + ": no physical boundary exercised")


func check_retry(run: RunDirector, stage: RogueliteStage) -> void:
	# Exercise the fast path: the first duellist is gone, but the remaining
	# queue has nowhere to stand. Register a real stage-sized obstacle.
	run._free_mobs()
	if run._queue.is_empty(): run._queue.append(run._roster.back())
	var owed := run._queue.duplicate(true)
	var dice := run._rng.state
	var original := stage._spawn_solids.cells.duplicate(true)
	var body := StaticBody3D.new()
	stage.add_child(body)
	var slab := BoxShape3D.new()
	slab.size = Vector3(stage.radius * 2.0, 4.0, stage.radius * 2.0)
	var holder := CollisionShape3D.new()
	holder.shape = slab
	body.add_child(holder)
	stage._spawn_solids.add_shape(holder)
	run._tick_spawn(0.01)
	check(run._queue == owed and run._rng.state == dice and run._placement_retry > 0.0,
		"failed arrival must preserve roster and dice and arm backoff")
	body.free()
	stage._spawn_solids.cells = original
	run._tick_spawn(run.PLACEMENT_RETRY_SECONDS * 0.5)
	check(run._queue == owed and run._mobs.is_empty(), "empty field bypassed retry delay")
	run._tick_spawn(run.PLACEMENT_RETRY_SECONDS * 0.5)
	check(run._queue == owed.slice(1) and run._mobs.size() == 1, "did not pay the original arrival after backoff")
