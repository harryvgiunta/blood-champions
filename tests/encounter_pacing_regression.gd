extends SceneTree
## The Pit's first duellist arrives *during* play. The three faction-only GTX
## 1080 replays go from zero to one mob: ~2.2 ms P99, 28–29 ms worst. The
## scoped replay peaks at 24.7 ms in roguelite.tick; the 14 rig.pose calls
## under it total just 1.24 ms. Don't try to fix this by slowing the brain.
## Count the primitive parts the real constructor mounts and takes straight
## back out (Geo.bake_parts). Counting the final meshes misses those builds.

const Clone = preload("res://scripts/ranger_clone.gd")
const Spawn = preload("res://scripts/roguelite/blood_spawn.gd")
const Visual = preload("res://scripts/roguelite/blood_spawn_visual.gd")
const DT := 1.0 / 60.0
# Room for several dozen pieces of the issued kit, including the alternate
# hand. Not enough to bake every blade, bow, staff and focus for one fighter.
const MAX_TRANSIENT_PARTS := 64

var failures := 0
var discarded := 0


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		push_error("ENCOUNTER_PACING_FAIL  " + why)


func run() -> void:
	for service in ["PlayerState", "Warband", "Roguelite"]:
		root.get_node(service).save_path = "user://encounter_pacing_%s.save" % service
	root.get_node("PlayerState").reset(false)
	root.get_node("Warband").reset_state()
	root.get_node("Roguelite").reset(false)
	root.get_node("GameFlow").world_start = "town"
	root.get_node("GameFlow").active = false
	var game = load("res://scenes/warband_world.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	var director: RunDirector = game.roguelite
	seed(982451653)
	if director.start_run().get("ok", false):
		director.wave = 2
		director._begin_island("arena")
		director._begin_level()
		check_arrival(director, game.controller.active_body())
		check_first_forms(director)
		for mob in director.live_mobs():
			if mob is Clone:
				await check_displaced_clone(mob, game.controller.active_body())
				break
		check_hollow(director)
		director._close_run()
	else:
		check(false, "could not start the benchmark's solo run")
	game.queue_free()
	await process_frame
	await root.get_node("Audio").finish_playback()
	print("ENCOUNTER_PACING_REGRESSION failures=", failures)
	quit(1 if failures else 0)


## Four different actual constructors, measured separately: no claim that one
## hatch rolls four animals. A loaded texture path is a readiness counter, not
## a stopwatch. Don't require the original PackedScene to survive extraction;
## the immutable rendered mesh should be reusable in a second draw store.
func check_first_forms(director: RunDirector) -> void:
	var cold: Array[String] = []
	var second_store := Node3D.new()
	root.add_child(second_store)
	for i in 4:
		var spec := {"kind": "blood_spawn", "form": i, "seed": 67 + i}
		for path: String in [Visual.ART + "hide.png", Visual.ART + "poses_%d.png" % i]:
			if not ResourceLoader.has_cached(path): cold.append(path.get_file())
		var at: Vector3 = director.stage.floor_point(Vector2(i * 2, -5))
		director._spawn_spec(spec, at)
		var mob := director._mobs.back() as Spawn
		if mob == null or mob.form != i or mob._handle == null or mob._handle._form == null:
			check(false, "first use must deliver form %d, not delay its visual" % i)
			continue
		var batch: MultiMeshInstance3D = mob._handle._form
		check(batch.is_visible_in_tree() and batch.multimesh.visible_instance_count > mob._handle._skin.index
			and mob._handle._skin.index >= 0 and mob._handle._skin.at.origin.is_equal_approx(at),
			"the real body occupies its VAT slot at its birth position")
		var twin := Spawn.new()
		twin.configure(spec, 1, 1, 1)
		second_store.add_child(twin)
		var other: MultiMeshInstance3D = twin._handle._form
		check(other != null and other.multimesh != batch.multimesh and other.multimesh.mesh != null
			and other.multimesh.mesh == batch.multimesh.mesh,
			"form %d rebuilt its immutable mesh for another store; share the art, not the instance slots" % i)
	second_store.free()
	check(cold.is_empty(), "cold paint/pose textures on the spawn path: %s" % str(cold))


func count_discard(node: Node) -> void:
	if node is MeshInstance3D and node.mesh is PrimitiveMesh:
		discarded += 1


func check_arrival(director: RunDirector, hero: CharacterBody3D) -> void:
	var roster := director._queue.duplicate(true)
	if roster.is_empty() or roster[0].get("kind") != "clone":
		check(false, "the seeded Pit owes a real clone")
		return
	# Only step the production queue clock. No draw frames, physics catch-up,
	# island construction, HUD refresh, reward writes or other actors' AI in
	# the sample. Keep the rolled queue, its opening wait and its 1-live cap.
	var peak := 0
	var ticks := 0
	var lead := director.spawn_interval(0)
	node_removed.connect(count_discard)
	while director._spawn_done == 0 and ticks < ceili(lead / DT) + 1:
		discarded = 0
		director._tick_spawn(DT)
		peak = maxi(peak, discarded)
		ticks += 1
	node_removed.disconnect(count_discard)
	var living := director.live_mobs()
	print("PIT_ARRIVAL ticks=", ticks, " live=", living.size(), " peak_discarded_primitive_parts=", peak)
	check(absf(ticks * DT - lead) <= DT + 0.00001 and director._queue == roster.slice(1),
		"the first paid body arrives on its due beat, leaving the same queue behind")
	if living.size() != 1 or not living[0] is Clone:
		check(false, "the due beat must field the duellist, not postpone it")
		return
	var clone: Clone = living[0]
	var receipt: Dictionary = director._mob_events.get(str(clone.name), {})
	check(receipt.get("spec") == roster[0] and clone.authoritative and clone.targets.has(hero)
		and clone.collision_layer != 0 and director.world.guards.has(clone),
		"the same ranked encounter has its collision, quarry and network constructor")
	check(visible_mesh(clone.rig, true), "a visible skinned body on the arrival tick")
	var hand: Node3D = clone.rig.active_bow if clone.rig.weapon == "bow" else clone.rig.blood_weapon_anchor("right")
	check(clone.held_weapon_id() in Clone.DEPTH_KIT[0].main and clone.rig.held_main_id == clone.held_weapon_id()
		and visible_mesh(hand, false), "the clone arrives already wearing its issued weapon")
	check(peak <= MAX_TRANSIENT_PARTS, "one Pit arrival threw away %d primitive parts in one tick (budget %d)" % [peak, MAX_TRANSIENT_PARTS])


## After the timed constructor sample: a shove beyond the wilderness leash,
## draw distance and origin clamp must not park (or snap) the island's duellist.
func check_displaced_clone(clone: Clone, hero: CharacterBody3D) -> void:
	var start := hero.global_position + Vector3.RIGHT * 210.0
	var shelf := StaticBody3D.new()
	var slab := BoxShape3D.new()
	slab.size = Vector3(24, 1, 6)
	var shape := CollisionShape3D.new()
	shape.shape = slab
	shelf.add_child(shape)
	root.add_child(shelf)
	shelf.global_position = start + Vector3.DOWN * 0.5
	clone.global_position = start + Vector3.UP * 0.05
	for _frame in 90:
		await physics_frame
		if start.x - clone.global_position.x > 2.0: break
	var progress := start.x - clone.global_position.x
	check(progress > 2.0 and progress < 3.0 and clone.is_on_floor()
		and -clone.velocity.x >= 0.9 * clone._pace(5.8),
		"the lifted pit clone runs back on its own feet (travel %.2f, velocity %s)" % [progress, clone.velocity])
	shelf.queue_free()


## The first Cave budget can roll exactly four bats and a sac carrier.
## Use the real roll, constructors and clock, without driving their attacks.
func check_hollow(run: RunDirector) -> void:
	check(run.admin_goto_level(11).ok, "enter the first Hollow chamber")
	var dice := RandomNumberGenerator.new()
	var rites := RandomNumberGenerator.new()
	var expected: Array[Dictionary] = []
	for sample in 256:
		dice.seed = sample
		rites.seed = sample ^ run.RITE_SALT
		expected = run._roll_wave(11, "caves", run.wave_budget(), {}, dice, rites)
		if expected.size() >= 5 and expected.back().species == "ocular_spider":
			run._rng.seed = sample
			run._rite_rng.seed = sample ^ run.RITE_SALT
			break
	run._begin_level()
	var opened := run._mobs.size()
	var opened_specs: Array[Dictionary] = []
	for mob in run._mobs:
		opened_specs.append(run._mob_specs[mob.get_instance_id()])
	var expected_opening: Array[Dictionary] = run._opening_pack(expected, "caves")
	var remaining: Array[Dictionary] = expected.duplicate()
	for spec in opened_specs:
		remaining.erase(spec)
	check(run._roster == expected and opened >= 1 and opened < expected.size()
		and opened_specs == expected_opening and run._queue == remaining,
		"opening fraction arrives at entry with remaining bats and spider queued (%d/%d)" % [opened, expected.size()])
	check(run._brood.total == roundi(36 * run._floor_population(11) * 0.65) and not run._brood.beat_due(1.0) and run._brood.beat_due(0.5)
		and not run._brood.beat_due(1.0), "slower initial and repeat nest beats preserve the shortened hatch")
	var loot_state := run._rng.state
	var warn_wait := maxf(0.1, float(run._spawn_clock) - 0.1)
	run._tick_spawn(warn_wait)
	check(run._mobs.size() == opened, "no reinforcement during the opening warning window")
	# No kills. Neither surviving specials nor a low frame budget may stop
	# the next due arrival. Even a long frame releases just one reinforcement.
	run._earned_cap = 1
	var rem := remaining.size()
	for idx in rem:
		var before := run._mobs.size()
		var step := 20.0 if idx == mini(1, rem - 1) else maxf(0.2, float(run._spawn_clock) + 0.1)
		run._tick_spawn(step)
		check(run._mobs.size() == before + 1 and run._mob_specs[run._mobs.back().get_instance_id()] == remaining[idx],
			"one timed arrival in rolled order without waiting for a kill")
	check(run.live_mobs().size() == expected.size() and run._rng.state == loot_state and run._queue.is_empty()
		and run._spawn_done == expected.size(), "all bats and the spider can overlap without affecting loot")
	print("HOLLOW_ARRIVALS total=", run._spawn_done, " alive=", run.live_mobs().size(), " brood=", run._brood.total)
	check(run.admin_goto_level(18).ok, "enter a later Hollow chamber")
	var opening := run.live_mobs().size()
	check(opening > 0 and opening <= run._roster.size() and opening + run._queue.size() == run._roster.size(),
		"opening leaves full roster accounted for")
	var pending := run._queue.size()
	var cleared := run.admin_kill_all()
	check(cleared.ok and cleared.queued >= pending and run._queue.is_empty(), "clearing a room retires its unspent reinforcements")


func visible_mesh(holder: Node3D, require_skin: bool) -> bool:
	if not is_instance_valid(holder):
		return false
	for child in holder.find_children("*", "MeshInstance3D", true, false):
		var part := child as MeshInstance3D
		if part.is_visible_in_tree() and part.mesh != null and (not require_skin or part.skin != null):
			return true
	return false
