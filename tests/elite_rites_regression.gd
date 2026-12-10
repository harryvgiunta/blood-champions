extends SceneTree
## The real director's constructors, learned hands, hit callbacks and floor
## wire. Optional IRONWOOD_ELITE_PROOF saves frames from the very same casts.
const Conductor = preload("res://scripts/roguelite/elites/elite_conductor.gd")
const Director = preload("res://scripts/roguelite/run_director.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const DT := 1.0 / 60.0
var game
var run
var hero: Body
var caster: Node3D
var feet: Vector3
var eye: Camera3D
var checks := 0
var failures := 0
var folder := ""

func _initialize() -> void:
	call_deferred("play")

func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("ELITE_FAIL  " + why)

func play() -> void:
	for key in ["PlayerState", "Warband", "Roguelite"]:
		root.get_node(key).save_path = "user://elite_encounter_test_%s.save" % key
	root.get_node("PlayerState").reset(false)
	root.get_node("Warband").reset_state()
	root.get_node("Roguelite").reset(false)
	root.get_node("GameFlow").world_start = "town"
	root.get_node("GameFlow").active = false
	game = load("res://scenes/warband_world.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	run = game.roguelite
	hero = game.controller.active_body(1)
	seed(183917)
	if not run.start_run().ok:
		check(false, "the playable world must enter an island")
		quit(1); return
	run.wave = 3
	run._begin_island("arena")
	run._begin_level()
	# The scenario advances the director's physics exactly once below. Take
	# the normal encounter off this floor; the default game does not do this.
	game.set_physics_process(false)
	run.queue_clear()
	run._free_mobs()
	run.field_relics.clear_floor()
	await physics_frame
	await physics_frame
	feet = run.stage.floor_point(Vector2(0, 2))
	folder = OS.get_environment("IRONWOOD_ELITE_PROOF")
	if not folder.is_empty() and DisplayServer.get_name() != "headless":
		DirAccess.make_dir_recursive_absolute(folder)
		for hud in game.find_children("*", "CanvasLayer", true, false): hud.hide()
		eye = Camera3D.new()
		eye.fov = 56
		game.add_child(eye)
		eye.current = true
	Body.god_mode = false
	hero.health = 100.0
	for school in ["watchers", "demons", "clones"]:
		var spec := {"kind":"watcher", "species":"hollow_warden", "elite":true}
		if school == "demons": spec = {"kind":"devil", "species":"hell_goat", "elite":true}
		elif school == "clones": spec = {"kind":"clone", "elite":true, "ai_tier":0, "slot":2}
		run._spawn_spec(spec, feet)
		caster = run._mobs.back()
		# Test the earned rarity, not a prop whose script just paints a pattern.
		check(caster.scale.is_equal_approx(Vector3.ONE) and run.elite_rites._members.has(caster), "ranked actor joins the field")
		caster.set_physics_process(false) # no unrelated sword strikes during the footwork rehearsal
		var book: Dictionary = Conductor.SCHOOLS[school].BOOK
		for id: String in book:
			await rehearse(id)
			hero.health = hero.max_health
		if school == "watchers":
			await replica_receipts()
			await dodge_and_cover()
		else:
			await fight_through("black_bells" if school == "demons" else "gambler_tiles")
		run._free_mobs()
		await physics_frame
	await native_rotation()
	run._close_run()
	game.queue_free()
	await process_frame
	await root.get_node("Audio").finish_playback()
	# The field prefetches the next crowd. Join only its outstanding ticket;
	# quitting while a worker owns it leaks the loader's RefCounted, not a rite.
	var files = preload("res://scripts/devil_mob_visual.gd").CrowdFiles
	if not files.active.is_empty(): files.take(files.active, "Resource")
	print("ELITE_RITES_REGRESSION checks=", checks, " failures=", failures)
	quit(1 if failures else 0)

func prepare() -> void:
	caster.global_position = feet
	caster.global_basis = Basis.IDENTITY
	hero.global_position = feet + Vector3.FORWARD * 7.22
	hero.velocity = Vector3.ZERO
	hero.health = hero.max_health
	run.elite_rites._next_cast = INF

func rehearse(id: String) -> void:
	prepare()
	var cast = run.elite_rites.begin(caster, hero, id)
	check(is_instance_valid(cast), "%s opens a real cast" % id)
	if not is_instance_valid(cast): return
	var pivot := feet + Vector3.FORWARD * 3.6 + Vector3.UP
	if eye != null:
		eye.global_position = pivot + Vector3(8.4, 6.6, 6.5) * (1.3 if id in ["sunspokes", "counterwheels", "scissor_gates"] else 1.0)
		eye.look_at(pivot)
	# Stand on the first paid bank or a blade's launch line, rather than in
	# the firestorm's safe eye or between the marked curving wheel tracks.
	if id == "cinder_tempest":
		hero.global_position = feet + Vector3.FORWARD.rotated(Vector3.UP, (cast.seed_value % 181) * 0.005) * 2.65
	elif id == "counterwheels":
		hero.global_position = feet + Vector3.FORWARD * 1.15
	var before := hero.health
	var warn := false
	var strike := false
	var peak: float = {"rime_javelins":0.23,"vitriol_cloud":0.34,"comet_steps":0.85,"thorn_stair":0.76,
		"cinder_tempest":0.77,"gambler_tiles":0.86,"returning_falx":0.92,"black_bells":0.62}.get(id, 0.46)
	var leaks := false
	var released_at := -1.0
	var elapsed := 0.0
	for frame in 370:
		await physics_frame
		run.elite_rites.step(DT)
		elapsed = (frame + 1) * DT
		if cast.released and released_at < 0.0:
			released_at = elapsed
			check(caster.get("state") == "CIRCLE", id + " hands back the actor on the release tick")
		if cast.is_queued_for_deletion(): break
		if not cast.released and hero.health < before: leaks = true
		if not warn and not cast.released and cast.age >= -cast.windup * 0.30:
			warn = true
			await capture(id + "_warning")
		if not strike and cast.age >= peak:
			strike = true
			await capture(id + "_active")
	check(warn and strike and not leaks, id + " has a real, harmless reaction window")
	check(released_at >= 0.4 and released_at <= 0.67, "%s actually released after %.3f s" % [id, released_at])
	var designed: float = Conductor.school_for(id).BOOK[id].duration
	check(absf(elapsed - released_at - designed) <= DT + 0.0001,
		"%s stayed live %.3f s after release (designed %.3f)" % [id, elapsed - released_at, designed])
	check(run.elite_rites._live.is_empty() and hero.health < before and hero.alive,
		"%s wounds the player on its paid route and retires (%.1f -> %.1f)" % [id, before, hero.health])
	if id in ["sunspokes","rime_javelins","returning_falx","counterwheels"]:
		check(before - hero.health <= 17.01, id + " cannot shotgun one victim with overlapping spokes or shard tips")

func capture(slug: String) -> void:
	if eye == null: return
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_jpg(folder.path_join(slug+".jpg"),0.93) == OK, "saved "+slug)
	print("ELITE_FRAME ", slug, " ", Engine.get_process_frames())

func dodge_and_cover() -> void:
	prepare()
	var cast = run.elite_rites.begin(caster, hero, "rime_javelins")
	hero.global_position.x += 0.9 # moves DURING the tell, while aim can still lock
	while not cast.released:
		await physics_frame
		run.elite_rites.step(DT)
	check(cast.target.is_equal_approx(hero.global_position), "ice locks the foot point at release, not at key-up")
	hero.global_position.x += 4.0
	while not run.elite_rites._live.is_empty():
		await physics_frame
		run.elite_rites.step(DT)
	check(hero.health == hero.max_health, "the charged ice volley misses the player who leaves its line")
	prepare()
	var wall := StaticBody3D.new()
	var solid := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(5,4,0.3)
	solid.shape = box
	wall.add_child(solid)
	run.stage.add_child(wall)
	wall.global_position = feet + Vector3(0,1.8,-3.0)
	await physics_frame
	await physics_frame
	run.elite_rites.begin(caster, hero, "sunspokes")
	while not run.elite_rites._live.is_empty():
		await physics_frame
		run.elite_rites.step(DT)
	check(hero.health == hero.max_health, "solid cover clips radial fire before it reaches a player")
	wall.queue_free()
	await physics_frame
	prepare()
	var removed = run.elite_rites.begin(caster, hero, "comet_steps")
	check(run.elite_rites.begin(caster, hero, "sunspokes") == null, "one planting actor cannot open two warnings")
	removed.free()
	check(run.elite_rites._live.is_empty() and caster.get("state") == "CIRCLE", "removing a warning releases its actor")
	var loading = run.elite_rites.begin(caster, hero, "comet_steps")
	caster.stagger(0.8)
	run.elite_rites.step(DT)
	check(loading.is_queued_for_deletion() and run.elite_rites._live.is_empty() and hero.health == hero.max_health and caster.get("state") == "STAGGER",
		"stagger cancels a committed warning without a comet landing")
	check(loading.find_children("MeshImpact", "Node3D", true, false).is_empty(),
		"cancelled warning creates no impact assembly")

func replica_receipts() -> void:
	prepare()
	var guest := Director.new()
	guest._client = true
	guest.run_active = true
	guest.wave_active = true
	guest.run_seed = run.run_seed
	guest._floor_serial = run._floor_serial
	guest.stage = run.stage
	guest.world = game
	guest._replicas[str(caster.name)] = caster
	guest.elite_rites = Conductor.new(guest)
	var cast = run.elite_rites.begin(caster, hero, "vitriol_cloud")
	guest.apply_event(run.elite_rites._packet(cast, "begin"))
	guest.elite_rites.step(cast.windup + 0.2)
	check(not guest.elite_rites._live[cast.serial].released, "guest waits at the end of the short tell for authority")
	run.elite_rites.step(cast.windup)
	guest.apply_event(run.elite_rites._packet(cast, "release"))
	check(guest.elite_rites._live[cast.serial].released, "guest releases on the host cue")
	guest.elite_rites.clear() # late interest: reconstruct from only the host's current sample
	run.elite_rites.step(0.25)
	var event: Dictionary = run.elite_rites._packet(cast, "sync")
	guest.apply_event(event)
	guest.apply_event(event)
	check(guest.elite_rites._live.size() == 1 and is_equal_approx(guest.elite_rites._live[cast.serial].age, cast.age),
		"an active spell sync reconstructs the cloud at age without duplicating it")
	var rebuilt = guest.elite_rites._live[cast.serial]
	var muzzle = rebuilt.get_node_or_null("MeshCast")
	check(muzzle == null or muzzle.flash == null,
		"aged elite reconstruction does not replay the release star")
	guest.elite_rites.step(0.95)
	check(hero.health == hero.max_health, "a guest may render acid rain but cannot spend a dose")
	var terminal := event.duplicate(); terminal.op = "end"
	guest.apply_event(terminal)
	guest.apply_event(event)
	check(guest.elite_rites._live.is_empty(), "spent cast does not resurrect after interest or sync")
	guest.elite_rites.clear()
	guest._floor_serial += 1
	guest.apply_event(event)
	check(guest.elite_rites._live.is_empty(), "stale floor receipt cannot recreate a spell")
	guest.free()
	run.elite_rites.forget(caster)

## Step both production physics paths once per tick. No manual movement,
## forced STRIKE or synthetic attack signal. The rune remains on the ground
## while the hunter closes and books a separate weapon contact on the hero.
func fight_through(id: String) -> void:
	prepare()
	hero.global_position = feet + Vector3.FORWARD * 4.6
	caster.hunt(hero)
	caster.set_physics_process(false)
	var cast = run.elite_rites.begin(caster, hero, id)
	if not is_instance_valid(cast):
		check(false, "could not begin " + id)
		return
	var mark: Transform3D = cast.global_transform
	var hits: Array[float] = []
	var on_blow := func(source, damage, victim):
		if source == caster and victim == hero and damage > 0.0: hits.append(cast.age)
	caster.attacked.connect(on_blow)
	var planted := true
	var anchored := true
	var close_by := 0.0
	var first_move := -1.0
	var field_hit := false
	for frame in 260:
		await physics_frame
		run.elite_rites.step(DT)
		if cast.is_queued_for_deletion(): break
		caster._physics_process(DT)
		var advance := (caster.global_position - feet).dot(Vector3.FORWARD)
		if not cast.released:
			planted = planted and absf(advance) < 0.05
		else:
			anchored = anchored and cast.global_transform.is_equal_approx(mark)
			close_by = maxf(close_by, advance)
			if first_move < 0.0 and advance > 0.05: first_move = cast.age
			for victims: Dictionary in cast._receipts.values():
				if victims.has(hero): field_hit = true
			if not hits.is_empty() and field_hit: break
	caster.attacked.disconnect(on_blow)
	check(planted and anchored and first_move >= 0.0 and first_move < 0.4 and close_by > 0.65,
		"%s stayed anchored; ordinary AI closed %.2f m, first motion at +%.3f s" % [id, close_by, first_move])
	check(field_hit and not hits.is_empty() and hits[0] >= 0.0 and hits[0] < cast.duration,
		"%s damaged its marked ground and its caster landed ordinary melee at ages %s" % [id, hits])
	print("ELITE_FIGHT ", id, " first_move_s=", first_move, " advance_m=", close_by, " melee_at_s=", hits, " field_hit=", field_hit)
	if not cast.is_queued_for_deletion() and cast.age + DT < cast.duration:
		caster.stagger(0.8)
		var after_strike: float = cast.age
		run.elite_rites.step(DT)
		check(run.elite_rites._live.has(cast.serial) and cast.age > after_strike, "a flinch after release does not cancel " + id)
	hero.health = hero.max_health

func native_rotation() -> void:
	run.biome_id = "arena"
	run._spawn_spec({"kind":"clone","elite":true}, feet)
	var champ = run._mobs.back()
	hero.global_position = feet + Vector3.FORWARD * 5.0
	var fired := false
	for i in 480:
		await physics_frame
		run.tick(DT)
		if not run.elite_rites._live.is_empty():
			var cast = run.elite_rites._live.values()[0]
			check(cast.caster == champ and cast.rite in Conductor.Mirror.BOOK, "a living clone performs its own dealt rite")
			var started: float = run.elite_rites._clock
			var rule: Dictionary = Conductor.Mirror.BOOK[cast.rite]
			check(is_equal_approx(run.elite_rites._members[champ].ready - started, rule.windup + rule.duration + 6.0)
				and is_equal_approx(run.elite_rites._next_cast - started, maxf(1.5, rule.windup + 0.6)),
				"shorter commitment does not shorten the mob or field cooldown")
			# Kill during the paid field, not before the first release.
			run.elite_rites.step(cast.windup)
			fired = cast.released and run.elite_rites._live.has(cast.serial)
			break
	check(fired, "a naturally engaged elite chooses special attacks as well as its normal weapon")
	run.admin_kill_all()
	run.tick(DT)
	check(run.level_cleared and run.elite_rites._live.is_empty(), "the dead caster leaves neither a hazard nor a blocked floor")
