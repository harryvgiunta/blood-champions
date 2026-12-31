extends SceneTree
## Worst-Case Crowded Battle Stress Benchmark (Real GTX 1080 Display):
##   - Level 50 (Loop 1, Floor 20) dense combat wave (40+ mobs + elites)
##   - 3 Players decked out in Level 50 proc/elemental/trigger gear
##   - 10 Raised Skeletons (with Immolated Creations burn auras)
##   - 10 The Boys (exact full-gear player clones casting hotbar spells + attacks)
##   - Active sustained combat with Fireball, Bone Spear, Barrage, Fire Nova,
##     Spectral Orbit, Chain Lightning, and Burning/Bleeding procs!
##
## Run on a real display:
##   godot --path . --rendering-driver opengl3 --windowed --resolution 1280x800 --disable-vsync --max-fps 0 --script tools/stress_l50_benchmark.gd

const WORLD := "res://scenes/warband_world.tscn"
const Body := preload("res://scripts/warband/warband_body.gd")
const TheBoys := preload("res://scripts/skills/the_boys.gd")
const RaisedSkeletons := preload("res://scripts/skills/raised_skeletons.gd")
const SkillCast := preload("res://scripts/skills/skill_cast.gd")
const SkillRunner := preload("res://scripts/skills/skill_runner.gd")
const GearStats := preload("res://scripts/roguelite/gear_stats.gd")
const Stats := preload("res://scripts/frame_distribution.gd")
const Perf := preload("res://scripts/perf_probe.gd")

const SAMPLE_SECONDS := 6.0
const WARM_SECONDS := 1.5

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var out_path := OS.get_environment("BC_STRESS_REPORT")
	if out_path.is_empty():
		out_path = ProjectSettings.globalize_path("res://.runtime/stress_l50_report.json")
	var flow = root.get_node("GameFlow")
	flow.world_start = "town"
	flow.active = false
	var sandbox := ProjectSettings.globalize_path("res://.runtime/stress_sandbox")
	DirAccess.make_dir_recursive_absolute(sandbox)
	root.get_node("PlayerState").save_path = sandbox.path_join("player.save")
	root.get_node("Warband").save_path = sandbox.path_join("warband.save")
	root.get_node("Roguelite").save_path = sandbox.path_join("meta.save")
	root.get_node("PlayerState").reset(false)
	root.get_node("Warband").reset_state()
	root.get_node("Roguelite").reset(false)
	seed(2026050)

	var game = load(WORLD).instantiate()
	root.add_child(game)
	await process_frame
	await physics_frame

	Body.god_mode = true
	var d = game.roguelite
	var p1_id: int = game.controller.player_for_peer(1)
	game.warband.fit_armory(p1_id, "main", "staff_makeshift", true)
	game.controller.refresh_gear(p1_id)

	# Enlist & spawn 2 additional allies on the field (3 players total!)
	var p2_id: int = game.warband.roster.create("Decked Ranger")
	game.warband._issue_starting_weapon(p2_id, false)
	var p3_id: int = game.warband.roster.create("Decked Berserker")
	game.warband._issue_starting_weapon(p3_id, false)
	game.warband.roster.equip(p2_id, "main", "bow_recurve")
	game.warband.roster.equip(p3_id, "main", "sword_short")
	var p1_pos: Vector3 = game.controller.body_for_peer(1).global_position
	var b2 = game.controller.spawn_player(2, p2_id, p1_pos + Vector3(-2.0, 0.0, 0.0), true)
	var b3 = game.controller.spawn_player(3, p3_id, p1_pos + Vector3(2.0, 0.0, 0.0), true)
	if is_instance_valid(b2):
		game.bodies.append(b2)
		game._adopt_body(b2)
		game.controller.refresh_gear(p2_id)
	if is_instance_valid(b3):
		game.bodies.append(b3)
		game._adopt_body(b3)
		game.controller.refresh_gear(p3_id)
	await physics_frame
	await physics_frame

	# Start a Level 50 run (Loop 1, Floor 20 => effective level 50!)
	d.start_run()
	d._enter_level(20, 1, "wilderness", {}, null)
	if is_instance_valid(b2):
		d.peer_field_ready(2)
	if is_instance_valid(b3):
		d.peer_field_ready(3)
	await physics_frame
	await physics_frame

	var run = d.players[1]
	var body = run.body
	var center: Vector3 = d.stage.floor_point(Vector2.ZERO) if d.stage.has_method("floor_point") else body.global_position
	body.global_position = center + Vector3(0.0, 0.2, 6.0)
	body.alive = true
	body.downed = false
	body.floor_pending = false
	body.combat.damage_enabled = true

	# Deck out Player 1 with endgame Level 50 proc/elemental/trigger/multishot gear & lectern ranks!
	run.equip_weapon_piece({
		"uid": "stress_wep", "slot": GearStats.WEAPON_SLOT, "item_id": "staff_fire",
		"name": "Sunflare Spire", "rarity": "unique", "level": 50,
		"grants": {"fireball": 5, "fire_nova": 4, "barrage": 5},
		"stats": {
			"local_phys_flat": 120.0, "attack_speed": 0.45, "crit_chance": 0.45,
			"trigger_fireball_on_hit": 0.35, "trigger_bone_spear_on_hit": 0.30,
			"chain_lightning_chance": 0.40, "split_shots": 3.0, "burn_chance": 0.65,
		},
	}, false)
	run.lectern_ranks = {
		"fireball": 10, "fire_nova": 8, "bone_spear": 8, "barrage": 8, "bladestorm": 8,
		"spectral_orbit": 6, "the_boys": 10, "raise_dead": 10, "immolated_creations": 5,
		"attack_haste": 10, "cast_haste": 10, "mark_spellshot": 4, "minion_damage": 5,
	}
	run.apply_stats()
	body.bind_skill_slot("rmb", "fireball")
	body.bind_skill_slot("f", "fire_nova")
	body.bind_skill_slot("g", "barrage")
	body.bind_skill_slot("1", "bone_spear")
	body.bind_skill_slot("2", "bladestorm")
	body.bind_skill_slot("3", "spectral_orbit")

	# Position Players 2 & 3 right beside Player 1 so all 3 players are on camera!
	var extra_players: Array = []
	var idx_p := 0
	for b in game.bodies:
		if is_instance_valid(b) and b != body:
			b.global_position = center + Vector3(-2.8 + float(idx_p) * 5.6, 0.2, 5.5)
			b.alive = true
			b.downed = false
			b.floor_pending = false
			extra_players.append(b)
			idx_p += 1

	# Ensure dense Level 50 crowd (at least 42 live enemies right in the brawl!)
	var want_mobs := 42
	var live_now: Array = d.live_mobs()
	var add_need := maxi(0, want_mobs - live_now.size())
	for i in add_need:
		var ang := TAU * float(i) / float(maxi(1, add_need))
		var rad := 7.0 + float(i % 4) * 2.6
		var pos := center + Vector3(cos(ang) * rad, 0.2, sin(ang) * rad - 3.0)
		var sp := {"kind": "watcher", "species": "hollow_warden" if i % 3 == 0 else "hollow_runt", "cost": 2.0}
		if i % 5 == 0:
			sp = {"kind": "devil", "species": "hell_goat", "cost": 3.0}
		elif i % 7 == 0:
			sp = {"kind": "devil", "species": "succubus", "cost": 3.0}
		d._spawn_spec(sp, pos)
	for m in d.live_mobs():
		m.max_health = maxf(float(m.max_health), 12000.0)
		m.health = m.max_health
		var dpos: Vector3 = m.global_position - center
		if Vector2(dpos.x, dpos.z).length() > 18.0:
			var a := randf() * TAU
			m.global_position = center + Vector3(cos(a) * 11.0, 0.2, sin(a) * 11.0 - 2.0)

	# Summon 10 The Boys (full exact decked-out player clones!)
	TheBoys.summon(game, d.stage, body, 10)
	var boys_crew = body.get_meta(&"the_boys", null)
	if is_instance_valid(boys_crew):
		boys_crew.left = 30.0

	# Summon 10 Raised Skeletons (armed warriors/archers/mages + Immolated Creations!)
	var fake_corpses: Array[Node3D] = []
	for k in 10:
		var n := Node3D.new()
		var a := TAU * float(k) / 10.0
		n.position = center + Vector3(cos(a) * 4.5, 0.2, sin(a) * 4.5 + 1.5)
		d.stage.add_child(n)
		fake_corpses.append(n)
	var skel_cast := SkillCast.new()
	skel_cast.name = "StressSkelCast"
	d.stage.add_child(skel_cast)
	skel_cast.setup(game, body, "raise_dead", RefCounted.new(), body.global_position, center, 10, 0, 1, false, null)
	skel_cast.set_physics_process(false)
	var skel_crew = RaisedSkeletons.deploy(skel_cast, fake_corpses, 30.0)
	for n in fake_corpses:
		n.queue_free()

	# Activate Spectral Orbit too for true endgame bullet-hell load!
	SkillRunner.trigger_skill(game, body, "spectral_orbit", center, 6)

	# Aim camera over the entire crowded brawl!
	game.controller.camera_rig.follow(body, true)
	game.controller.camera_rig.yaw = 0.0
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)

	# Warm up briefly so combat engages immediately
	var warm_start := Time.get_ticks_usec()
	while (Time.get_ticks_usec() - warm_start) / 1e6 < WARM_SECONDS:
		await process_frame

	# Measure real-time crowded Level 50 battle!
	var us := PackedInt64Array()
	var draws := 0.0
	var prims := 0.0
	var gpu := 0.0
	var cpu := 0.0
	var rid := root.get_viewport_rid()
	Perf.reset()
	Perf.enabled = true
	Perf.tick()

	var measure_start := Time.get_ticks_usec()
	var last := measure_start
	var next_cast := 0.0
	var cast_idx := 0
	var cast_cycle := ["fireball", "barrage", "fire_nova", "bone_spear", "bladestorm"]
	while (Time.get_ticks_usec() - measure_start) / 1e6 < SAMPLE_SECONDS:
		await process_frame
		var now := Time.get_ticks_usec()
		us.append(now - last)
		last = now
		draws += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		prims += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(rid)
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(rid)
		Perf.tick()
		var elapsed := float(now - measure_start) / 1e6
		game.controller.camera_rig.yaw = 0.45 * sin(elapsed * 0.9)
		if elapsed >= next_cast:
			next_cast = elapsed + 0.55
			var sk: String = cast_cycle[cast_idx % cast_cycle.size()]
			cast_idx += 1
			var aim_pt := center + Vector3(sin(elapsed) * 4.0, 1.0, -4.0)
			SkillRunner.trigger_skill(game, body, sk, aim_pt, 8)
		# Keep mobs alive & boys/skeletons active for steady worst-case load
		for m in d.live_mobs():
			if m.health < 4000.0:
				m.health = m.max_health

	Perf.enabled = false
	var summary := Stats.summarize(us)
	var live_boys := 0
	if is_instance_valid(boys_crew):
		for m in boys_crew.members:
			if is_instance_valid(m) and m.get("alive") == true:
				live_boys += 1
	var live_skels := 0
	if is_instance_valid(skel_crew):
		for m in skel_crew.members:
			if is_instance_valid(m) and m.get("alive") == true:
				live_skels += 1
	var light_nodes := root.find_children("*", "OmniLight3D", true, false)
	var lights := 0
	var light_names: Dictionary = {}
	for ln in light_nodes:
		var ol := ln as OmniLight3D
		if ol == null or not ol.is_visible_in_tree():
			continue
		lights += 1
		var k := str(ol.get_parent().name) + "/" + str(ol.name) if ol.get_parent() != null else str(ol.name)
		light_names[k] = int(light_names.get(k, 0)) + 1
	var shadow_meshes := 0
	var vis_meshes := 0
	for mn in root.find_children("*", "MeshInstance3D", true, false):
		var mi := mn as MeshInstance3D
		if mi != null and mi.is_visible_in_tree():
			vis_meshes += 1
			if mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				shadow_meshes += 1
	var total_nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var physics_ms := float(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0
	var process_ms := float(Performance.get_monitor(Performance.TIME_PROCESS)) * 1000.0
	var min_fps := 1000.0 / maxf(0.01, float(summary.get("p99_ms", 1000.0)))
	var report := {
		"gpu": RenderingServer.get_video_adapter_name(),
		"cpu": OS.get_processor_name(),
		"players": 1 + extra_players.size(),
		"live_boys": live_boys,
		"live_skeletons": live_skels,
		"live_mobs": d.live_mobs().size(),
		"fps": float(summary.get("fps", 0.0)),
		"p99_fps": min_fps,
		"p50_ms": float(summary.get("p50_ms", 0.0)),
		"p95_ms": float(summary.get("p95_ms", 0.0)),
		"p99_ms": float(summary.get("p99_ms", 0.0)),
		"worst_ms": float(summary.get("worst_ms", 0.0)),
		"frames": int(summary.get("frames", 0)),
		"draws": draws / maxf(1.0, float(us.size())),
		"primitives": prims / maxf(1.0, float(us.size())),
		"render_gpu_ms": gpu / maxf(1.0, float(us.size())),
		"render_cpu_ms": cpu / maxf(1.0, float(us.size())),
		"physics_ms": physics_ms,
		"process_ms": process_ms,
		"omnilights": lights,
		"nodes": total_nodes,
		"scope_totals": Perf.rows(),
	}
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "\t"))
		f.close()
	print("STRESS_L50 fps=%.1f p99_fps=%.1f p50=%.2fms p95=%.2fms p99=%.2fms worst=%.2fms draws=%.0f prims=%.0f gpu=%.2fms cpu=%.2fms phys=%.2fms proc=%.2fms lights=%d vis_mi=%d shad_mi=%d nodes=%d (P=%d Boys=%d Skels=%d Mobs=%d)" % [
		report.fps, report.p99_fps, report.p50_ms, report.p95_ms, report.p99_ms, report.worst_ms,
		report.draws, report.primitives, report.render_gpu_ms, report.render_cpu_ms,
		report.physics_ms, report.process_ms, report.omnilights, vis_meshes, shadow_meshes, report.nodes,
		report.players, report.live_boys, report.live_skeletons, report.live_mobs])
	print("LIGHTS_BREAKDOWN ", JSON.stringify(light_names))
	game.queue_free()
	await process_frame
	quit(0)
