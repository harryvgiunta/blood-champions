extends SceneTree
## Exercise the public commands on shipped physics terrain. No generated spawn
## specs, fake constructors or manual stand-ins for the mobs used by the game.
const WORLD := "res://scenes/warband_world.tscn"
const Codex = preload("res://scripts/roguelite/admin_mob_catalog.gd")
const Blood = preload("res://scripts/roguelite/blood_spawn.gd")
const Posts = preload("res://scripts/roguelite/admin_spawn_posts.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const Director = preload("res://scripts/roguelite/run_director.gd")
var world
var d
var actor
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("exercise")

func check(ok: bool, detail: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("ADMIN_SPAWN_FAIL " + detail)

func exercise() -> void:
	var paths := []
	for autoload: String in ["Warband", "PlayerState", "Roguelite"]:
		var book = root.get_node(autoload)
		book.save_path = "user://practice_%s_%d.json" % [autoload, OS.get_process_id()]
		paths.append(book.save_path)
		if autoload == "Warband": book.reset_state()
		else: book.reset(false)
	var flow = root.get_node("GameFlow")
	flow.active = false
	flow.world_start = "town"
	world = load(WORLD).instantiate()
	root.add_child(world)
	current_scene = world
	for frame in 600:
		await physics_frame
		if world.controller != null and world.controller.body_for_peer(1) != null: break
	d = world.roguelite
	actor = world.controller.body_for_peer(1)
	check(is_instance_valid(actor), "World seated a living host")
	if is_instance_valid(actor):
		Body.god_mode = true
		await physics_frame
		await physics_frame
		await town()
		await island()
		Body.god_mode = false
	world.queue_free()
	await process_frame
	await root.get_node("Audio").finish_playback()
	var files = preload("res://scripts/devil_mob_visual.gd").CrowdFiles
	if not files.active.is_empty(): files.take(files.active, "Resource")
	for path in paths:
		if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("ADMIN_SPAWN_REGRESSION checks=", checks, " failures=", failures)
	quit(int(failures > 0))

func town() -> void:
	for bad: Array in [["wild_wolf", "normal", 17, 1], ["unknown", "normal", 1, 1], ["wild_wolf", "other", 1, 1],
		["wild_wolf", "normal", 1, 0], ["wild_wolf", "normal", 1, 9], ["wild_wolf", "normal", 1 << 31, 1]]:
		check(not d.admin_spawn_mob(bad[0], bad[1], bad[2], bad[3]).ok, "Reject invalid request " + str(bad))
	check(not d.run_active and d.stage == null and d.admin_spawned_count() == 0, "Refusal started no session or run")
	# The trainer calls from the square's own entry, not an empty test map.
	var feet: Vector3 = actor.global_position
	var answer: Dictionary = d.admin_spawn_mob("watcher_ash_whelp", "elite", 1)
	check(answer.ok and actor.global_position == feet, "A living ranked Whelp appears without moving its host: " + answer.message)
	if answer.ok:
		var mob = d.practice._replicas[answer.names[0]]
		check(mob.global_position.distance_to(feet) <= 10.4 and mob.hunting() and not d.run_active, "A town actor hunts on the actual square")
		actor.skill_effects.activate(actor, "ambush")
		for frame in 10: await physics_frame
		check(d.practice.rites_open() and not mob.hunting() and mob._target == null,
			"The trainer loses a hidden player without dismissing the training field")
		actor.skill_effects.reveal(actor)
		d.practice.step(0.76) # Cross the practice retarget poll before the first elite rite.
		check(mob.hunting() and mob._target == actor, "Practice reacquires the player on reveal")
		await check_contact(mob)
		var crew: Dictionary = d.practice.elite_rites._members[mob]
		check(crew.faction == "watchers" and crew.ids.size() == 3, "Town elite has its normal three learned rites")
		var cast = d.practice.elite_rites.begin(mob, actor, crew.ids[0])
		check(is_instance_valid(cast) and d.practice.stage.is_ancestor_of(cast), "Rite opens outside a wave on the training field")
		var epoch: int = d.practice._floor_serial
		# A flight can outlive its caster but never its training field. Receive
		# the visual-only wire packet just as a late spectator would.
		var packet := {"clone": str(mob.name), "player_id": -5, "seq": 24, "id": "fireball", "beat": "flight",
			"practice_epoch": epoch, "at": feet + Vector3.UP * 2, "velocity": Vector3.FORWARD * 8}
		world.abilities.apply_staff_fx(packet)
		var missiles: Array = world.abilities._staff_mirrors.values()
		check(missiles.size() == 1 and missiles[0].get_parent() == d.practice.stage and missiles[0].visual_only
			and missiles[0].damage == 0.0 and missiles[0].hit_mask == 0, "a replicated practice flight is harmless field-local art")
		d.admin_clear_spawned()
		check(d.practice.epoch_root(epoch) == null and d.practice.elite_rites._live.is_empty() and not world.guards.has(mob),
			"Dismiss synchronously cuts strike, cast, guard and field receipts")
		await process_frame
		check(not is_instance_valid(cast) and not is_instance_valid(mob), "No pending hazard survived dismissal")
		world.abilities.apply_staff_fx(packet)
		check(world.abilities._staff_mirrors.is_empty(), "a delayed launch cannot fly through Hearthstead after dismiss")
	answer = d.admin_spawn_mob("blood_gullet_hatchling", "normal", 1)
	check(answer.ok, "Placed standalone grounded mini in town")
	check(d.start_run().ok and d.admin_spawned_count() == 0 and not d.practice.rites_open(), "Opening a real run retires the previous town field")

func island() -> void:
	if not d.run_active: return
	d.admin_goto_level(6)
	# A full catalogue includes a fifteen-metre wingspan. Use the shipped open
	# pit for this census, not a forest post surveyed for the former largest mob.
	d._begin_island("arena")
	d._begin_level()
	await physics_frame
	await physics_frame
	# The arena field does not have to open its gate to admit a training
	# request. Use normal field cleanup to prevent unrelated brood arrivals.
	d.admin_kill_all()
	await physics_frame
	var golden: int = d.gold()
	var killed: int = d.total_kills
	var ordinary: int = d._live_mobs()
	var brood: int = d._blood_live()
	var keys: int = d.keys_earned
	var serial: int = d._mob_serial
	var rng_state: int = d._rng.state
	var largest := {"radius": 0.0, "height": 0.0}
	for entry: Dictionary in d.admin_mob_catalog():
		for rank: String in entry.ranks:
			var shape := Codex.spec_for(entry.id, rank)
			largest.radius = maxf(largest.radius, shape.radius)
			largest.height = maxf(largest.height, shape.height)
	var found := false
	# Survey the authored island; don't assume the market, bridge, or a
	# random prop can't occupy the chosen point for this run seed.
	for x in range(-16, 17, 4):
		for z in range(-16, 17, 4):
			var at: Vector3 = d.stage.floor_point(Vector2(x, z))
			if not at.is_finite(): continue # Authored holes are not survey posts.
			actor.teleport_to(at + Vector3.UP * 0.07, 0.0)
			var mini := Codex.spec_for("blood_gullet_hatchling", "normal")
			if Posts.plan(d, actor, mini.radius, mini.height, 8).positions.size() < 8: continue
			if Posts.plan(d, actor, largest.radius, largest.height, 1).ok:
				found = true
				break
		if found: break
	check(found, "Market has surveyed physical ground large enough for the catalogue")
	if not found: return
	var stand: Vector3 = actor.global_position
	await brood_on_market(stand)
	for row: Dictionary in d.admin_mob_catalog():
		for rank: String in row.ranks:
			actor.teleport_to(stand, 0.0)
			var result: Dictionary = d.admin_spawn_mob(row.id, rank, 1)
			check(result.ok, "%s/%s on the real floor: %s" % [row.id, rank, result.message])
			if not result.ok: continue
			var mob = d.practice._replicas[result.names[0]]
			var spec := Codex.spec_for(row.id, rank)
			check(mob.has_meta(&"admin_practice") and mob.alive and not mob.replica and mob.collision_layer != 0 \
				and world.guards.has(mob) and not d._mobs.has(mob),
				"Combat-capable field body for " + row.id)
			if mob is Blood:
				check(mob.form == spec.form and mob.fast == spec.fast and mob.volatile_body == spec.volatile \
					and is_equal_approx(mob.body_size, Blood.size_for_spec(spec)), "Exact brood phenotype " + row.id)
			elif spec.kind == "clone":
				check(mob.depth == spec.depth and mob.held_weapon_id() == spec.main and (spec.ai_tier < 0 or mob.ai_tier == spec.ai_tier), "Selected clone's actual outfit and brain")
			elif spec.kind == "watcher":
				check(mob.variant.name == row.name and mob.mob_id == spec.species, "Selected watcher rig and variant " + row.id)
			elif spec.kind == "native":
				check(mob.mob_id == spec.species and (not spec.has("weapon") or mob.weapon == spec.weapon), "Native loadout " + row.id)
			if rank != "normal" and not mob is Blood and spec.kind not in ["flying", "lich", "tideborn", "frostbound"]:
				check(d.practice.elite_rites._members[mob].faction == spec.school, "Off-biome school " + row.id)
			mob.take_damage(1.0e7, actor.slot)
			if spec.get("egg_sac", false):
				check(d.admin_spawned_count() >= 20 and d.admin_spawned_count() <= 50 and not world.guards.has(mob),
					"A practice sac releases its whole registered brood without a run reward")
			else:
				check(d.admin_spawned_count() == 0 and not world.guards.has(mob), "Only the practice terminal was consumed")
			d.admin_clear_spawned()
			await process_frame
	check(d.total_kills == killed and d.gold() == golden and d.keys_earned == keys and d._mob_serial == serial \
		and d._live_mobs() == ordinary and d._blood_live() == brood and d._rng.state == rng_state,
		"All variants fell without spending a wave slot, a loot roll, a key or a record")
	actor.teleport_to(stand, 0.0)
	var batch: Dictionary = d.admin_spawn_mob("blood_gullet_hatchling", "normal", 1, 8)
	check(batch.ok and batch.count == 8, "An open field supports eight distinct bodies: " + batch.message)
	# Exhaust the session's capacity, not just the neighbourhood's safe posts.
	for x in range(-18, 19, 6):
		for z in range(-18, 19, 6):
			var at: Vector3 = d.stage.floor_point(Vector2(x, z))
			if not at.is_finite(): continue
			actor.teleport_to(at + Vector3.UP * 0.07, 0.0)
			d.admin_spawn_mob("blood_gullet_hatchling", "normal", 1, 8)
			if d.admin_spawned_count() == d.practice.MAX_LIVE: break
		if d.admin_spawned_count() == d.practice.MAX_LIVE: break
	check(d.admin_spawned_count() == d.practice.MAX_LIVE and not d.admin_spawn_mob("wild_wolf", "normal", 1).ok,
		"Attempts at different locations cannot overfill the field")
	d.admin_goto_level(7)
	check(not d.practice.rites_open() and d.admin_spawned_count() == 0, "A transition dismisses practice, not the new wave")

func brood_on_market(stand: Vector3) -> void:
	var result: Dictionary = d.admin_spawn_mob("maw_matriarch", "elite", 1)
	check(result.ok, "A Matriarch can be rehearsed between waves: " + result.message)
	if not result.ok: return
	var mother = d.practice._replicas[result.names[0]]
	var field: int = d.practice._floor_serial
	var count_before: int = d._blood_live()
	for frame in 500:
		await physics_frame
		if d.admin_spawned_count() >= 2: break
	check(d.admin_spawned_count() >= 2 and d._blood_live() == count_before, "A real open-jaw birth belongs to the market practice session only")
	for child in d.practice._replicas.values():
		if child != mother and is_instance_valid(child):
			check(child.hatchling and child.has_meta(&"admin_practice") and child.get_parent() == mother.get_parent(), "The actual newborn occupies a practice slot")
	d.admin_clear_spawned()
	# End-of-frame removal is deferred. Even if a queued mother emits in that
	# interval, it must not put a child in a replacement field.
	actor.teleport_to(stand, 0.0)
	var next: Dictionary = d.admin_spawn_mob("blood_gullet_hatchling", "normal", 1)
	check(next.ok, "Can open a fresh finite session after dismiss")
	if next.ok:
		mother.hatchling_born.emit({"kind": "blood_spawn", "hatchling": true}, mother.global_position)
		check(d.admin_spawned_count() == 1 and d.practice.epoch_root(field) == null, "Previous-field birth cannot spend a current slot")
	d.admin_clear_spawned()
	await physics_frame

func check_contact(mob) -> void:
	# A new wall between a committed swing and its contact must still block it.
	mob.set_physics_process(false)
	var wall := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var block := BoxShape3D.new()
	block.size = Vector3(1.1, 3.0, 1.1)
	collider.shape = block
	wall.add_child(collider)
	world.add_child(wall)
	wall.global_position = Blood.Blast.aim_of(mob).lerp(Blood.Blast.aim_of(actor), 0.5)
	await physics_frame
	await physics_frame
	Body.god_mode = false
	var before: float = actor.health
	mob.attacked.emit(mob, 7.0, actor)
	check(is_equal_approx(before, actor.health), "A practice strike cannot pay through layer-one cover")
	wall.queue_free()
	await physics_frame
	await physics_frame
	mob.attacked.emit(mob, 7.0, actor)
	check(actor.health < before, "An unblocked training strike pays the live town body's defense path")
	Body.god_mode = true
	mob.set_physics_process(true)
	await physics_frame
