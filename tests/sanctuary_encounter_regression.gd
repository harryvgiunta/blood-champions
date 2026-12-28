extends SceneTree
## Real final-floor constructors and colliders. Hold the rest of the escort still
## while a ranger answers each attack. IRONWOOD_SANCTUARY_PROOF saves these beats.
const Body := preload("res://scripts/warband/warband_body.gd")
const Art := preload("res://scripts/sanctuary_mob_visual.gd")
const Ember := preload("res://scripts/sanctuary_ember.gd")
const Mirror := preload("res://scripts/roguelite/infernal_mirror.gd")
const DT := 1.0 / 60.0
var game
var run: RunDirector
var hero: Body
var centre: Vector3
var remote := Node3D.new()
var mirror := Mirror.new()
var eye: Camera3D
var folder := ""
var hits := 0
var checks := 0
var failures := 0

func _initialize() -> void:
	play.call_deferred()

func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("SANCTUARY: " + why)

func frames(n: int) -> void:
	for _i in n: await physics_frame

func capture(label: String, focus: Vector3, offset: Vector3) -> void:
	if not eye: return
	eye.global_position = focus + offset
	eye.look_at(focus)
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_jpg(folder.path_join(label + ".jpg"), 0.96) == OK, label)

func play() -> void:
	for key in ["PlayerState", "Warband", "Roguelite"]:
		root.get_node(key).save_path = "user://sanctuary_%s.save" % key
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
	Body.god_mode = false
	seed(41777)
	if not run.start_run().ok or not run.admin_goto_level(RunDirector.FINAL_LEVEL).ok:
		check(false, "the Sanctuary boss stage opens")
		quit(1); return
	game.set_physics_process(false)
	game.controller.input_enabled = false
	centre = run.stage.global_position
	var view := SubViewport.new()
	view.world_3d = World3D.new()
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(view)
	view.add_child(remote)
	folder = OS.get_environment("IRONWOOD_SANCTUARY_PROOF")
	if not folder.is_empty() and DisplayServer.get_name() != "headless":
		DirAccess.make_dir_recursive_absolute(folder)
		for hud in game.find_children("*", "CanvasLayer", true, false): hud.hide()
		eye = Camera3D.new()
		eye.fov = 48
		game.add_child(eye)
		eye.current = true
	var subjects := {}
	var swarm := 0
	var boss
	for mob in run.live_mobs():
		mob.set_physics_process(false)
		mob.hide()
		var spec: Dictionary = run._mob_specs[mob.get_instance_id()]
		if spec.get("boss", false):
			boss = mob
			continue
		check(Art.MODELS.has(spec.species), "only the Caldera Brood escorts the boss")
		if spec.species == "magma_salamander":
			swarm += 1
			check(mob.state == "ERUPT" and not run.stage.contains(mob.global_position)
				and mob.global_position.y < centre.y - 4 and run.stage.contains(mob.home),
				"swarm starts in the sea with an on-stone landing")
		if not subjects.has(spec.species):
			subjects[spec.species] = mob
			check_art_and_replica(mob)
	check(run.stage.is_sanctuary() and is_instance_valid(boss) and swarm >= 3 and subjects.size() == 3,
		"the solo budget buys the boss, heavy, air and a full clutch")
	await frames(3)
	if subjects.size() == 3:
		await salamander(subjects.magma_salamander)
		await charge(subjects.brimstone_ram)
		await rain(subjects.ashen_gargoyle)
		boss.take_damage(1.0e7, hero.slot)
		run.tick(DT)
		await frames(2)
		check(run.level_cleared and run.live_mobs().is_empty() and run._fire_live.is_empty()
			and run._owed_chests.values().has(1), "boss stands the Warden's Hoard and dismisses the escort and its live fire")
	mirror.clear()
	run._close_run()
	view.queue_free()
	game.queue_free()
	await process_frame
	await root.get_node("Audio").finish_playback()
	print("SANCTUARY_ENCOUNTER_REGRESSION checks=", checks, " failures=", failures)
	quit(int(failures > 0))

func check_art_and_replica(mob) -> void:
	var id: String = mob.mob_id
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Art.MODELS[id].get_basename() + ".json"))
	var art = mob._visual
	check(art._skeleton.get_bone_count() == int(data.bone_count) and art._head_bone >= 0, id + " has a skinned head")
	for key in data.clips:
		var take: Dictionary = data.clips[key]
		var clip: Animation = art._player.get_animation(take.name)
		check(clip != null and absf(clip.length - float(take.duration)) < 0.03
			and (clip.loop_mode == Animation.LOOP_LINEAR) == take.loop, id + ": " + key)
	var event: Dictionary = run._mob_events[str(mob.name)].duplicate(true)
	event.snapshot = mob.snapshot()
	var copy = run._build_replica(bytes_to_var(var_to_bytes(event)), remote)
	var health: float = copy.health
	copy.take_damage(30, hero.slot)
	check(copy.replica and copy.mob_id == id and copy.state == mob.state and copy.health == health
		and copy.global_position.distance_to(mob.global_position) < 0.02, id + " replays without local combat")

func salamander(mob) -> void:
	mob.show()
	mob.set_physics_process(true)
	hero.global_position = mob.home + Vector3.BACK * 3.0
	var peak := -INF
	var saw_leap := false
	for _i in 180:
		await physics_frame
		peak = maxf(peak, mob.global_position.y)
		if not saw_leap and peak > centre.y + 1.0:
			saw_leap = true
			await capture("eruption", mob.global_position, Vector3(-3.8, 1.3, 3.7))
		if mob.state != "ERUPT": break
	check(peak > centre.y + 1.0 and mob.collision_layer == 2 and mob.global_position.distance_to(mob.home) < 0.2,
		"salamander clears the coping, then becomes a grounded fighter")
	mob.stagger(4.0)
	var pool = mob._hazard
	check(is_instance_valid(pool) and absf(pool.global_position.y - centre.y) < 0.08, "touchdown marks the stone")
	await capture("pool", mob.home + Vector3.UP * 0.22, Vector3(2.5, 2.3, 2.5))
	var hp := hero.health
	await frames(40)
	check(hero.health == hp, "the pool does not burn outside the glow")
	hero.global_position = mob.home
	await frames(40)
	check(hero.health < hp, "standing on the landing burns through the real damage path")
	await frames(110)
	hp = hero.health
	await frames(38)
	check(not is_instance_valid(pool) and hero.health == hp, "the mark expires and stops dealing damage")
	hero.global_position = centre
	for _i in 160:
		await physics_frame
		if is_instance_valid(mob._hazard): break
	check(is_instance_valid(mob._hazard) and mob._pool_at.distance_to(mob.home) > 3.0, "travel sheds another pool, not a permanent spawn trap")
	mob.take_damage(1.0e6, hero.slot)
	check(run._fire_live.is_empty(), "death retires the last burning footprint")

func charge(mob) -> void:
	hero.health = hero.max_health
	hero.global_position = centre + Vector3(0, 0.02, 4)
	hero.velocity = Vector3.ZERO
	mob.global_position = centre + Vector3(0, 0.05, -6)
	mob.rotation.y = PI
	mob._attack_cooldown = 0.0
	mob.attacked.connect(func(_attacker, _amount, _victim): hits += 1)
	mob.show()
	mob.set_physics_process(true)
	for _i in 100:
		await physics_frame
		hero.step(DT, [hero])
		if mob.state == "WINDUP": break
	check(mob.state == "WINDUP" and is_instance_valid(mob._hazard), "a full lane is lit before the ram moves")
	if not is_instance_valid(mob._hazard): return
	var lane: Transform3D = mob._hazard.global_transform
	var from: Vector3 = mob.global_position
	var hp := hero.health
	for i in 50:
		await physics_frame
		if i == 15:
			hero.move_direction = Vector2.RIGHT
			hero.press_jump(true)
			hero.move_direction = Vector2.ZERO
		hero.step(DT, [hero])
		if i == 37: await capture("wake", centre, Vector3(7.7, 9.0, 10.8))
	check(mob.state == "WINDUP" and mob._hazard.global_transform == lane and mob.global_position.distance_to(from) < 0.05
		and absf(hero.global_position.x - from.x) > 2.5 and hero.health == hp, "roll clears a committed, harmless warning")
	for i in 130:
		await physics_frame
		hero.step(DT, [hero])
		if i == 26: await capture("rush", mob.global_position + Vector3.UP, Vector3(3.8, 1.5, 4.5))
		if mob.state == "RECOVER": break
	check(mob.state == "RECOVER" and hits == 0 and absf(mob.global_position.x - from.x) < 0.10
		and mob.global_position.z > hero.global_position.z + 3.0, "a dodged charge runs straight through the old position")
	hero.global_position = centre
	for _i in 360:
		await physics_frame
		if hits > 0 and mob.state == "RECOVER": break
	check(hits == 1 and hero.health < hp and run.stage.contains(mob.global_position), "remaining in the lane takes one guarded melee contact, not one per tick")
	mob.set_physics_process(false)
	mob.hide()

func rain(mob) -> void:
	hero.health = hero.max_health
	hero.global_position = centre + Vector3.BACK * 4.0
	mob.place_in_flight(centre + Vector3.FORWARD * 7.0)
	mob.rotation.y = PI
	mob._attack_cooldown = 0.0
	mob.show()
	mob.set_physics_process(true)
	for _i in 120:
		await physics_frame
		if not mob._volleys.is_empty(): break
	check(mob._volleys.size() == 2 and absf(mob.global_position.x) > 0.4 and mob.global_position.y > centre.y + 1.0,
		"gargoyle flanks in flight while throwing a pair")
	if mob._volleys.is_empty(): return
	var shot: Ember = mob._volleys.values()[0]
	var from := shot.global_position
	var yaw := shot.heading
	var key := "%s/%d" % [mob.name, shot._serial]
	var release: Dictionary = run._fire_live[key][0]
	mirror.receive(remote, bytes_to_var(var_to_bytes(release)))
	await frames(30)
	check(shot.global_position.y > from.y + 2.8 and is_equal_approx(shot.heading, yaw), "embers launch upward before steering")
	await capture("loft", mob.global_position + Vector3.UP * 2.4, Vector3(5.2, 1.2, 7.0))
	var hp := hero.health
	hero.global_position += Vector3.RIGHT * 7.5
	await frames(30)
	var turn := absf(angle_difference(shot.heading, yaw))
	check(shot.global_position.y < from.y + 3.0 and turn > 0.04 and turn <= Ember.TURN * 0.52,
		"falling coal banks toward the new position without snapping onto the player")
	var update: Dictionary = run._fire_live[key][0]
	mirror.receive(remote, bytes_to_var(var_to_bytes(update)))
	mirror.receive(remote, release)
	var echo = mirror._mobs[release.mob].casts[release.cast].node
	check(echo.caster == null and echo.elapsed >= 0.60, "an older launch cannot rewind a visible-only guest correction")
	await frames(134)
	check(hero.health == hp and mob._volleys.is_empty(), "a lateral escape makes the rain hit stone and retire")
	hero.global_position = centre
	mob._attack_cooldown = 0.0
	for _i in 240:
		await physics_frame
		if hero.health < hp: break
	check(hero.health < hp, "a stationary player is struck by the falling embers")
	for _i in 300:
		await physics_frame
		if not mob._volleys.is_empty(): break
	check(not mob._volleys.is_empty(), "a live flight is present when the boss dies")
