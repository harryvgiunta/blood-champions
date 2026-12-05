extends SceneTree
## Rendered, real-time replay (tools/benchmark.py owns the isolated user directory).
## Frames are timed at consecutive idle boundaries. Nothing waits on a GPU readback,
## prints, sorts, or writes a screenshot inside a measured interval.

const Stats = preload("res://scripts/frame_distribution.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const Perf = preload("res://scripts/perf_probe.gd")
const Entry = preload("replay_entry.gd")
const WORLD := "res://scenes/warband_world.tscn"
const SEED := 982451653
const WARM_TICKS := 150
const SAMPLE_TICKS := 480
const AREAS := ["town", "wilderness", "caves", "arena"]

var game
var body
var start_tick := -1
var entry_yaw := 0.0
var casts := 0
var capture_dir := ""
var profile := false
var workload := "game"
var samples := {}
var activation := {}
var boundaries_us := PackedInt64Array()
var hitch_us := 0

# Start the synchronous build on an idle boundary. Stamp this boundary too:
# interval zero must span the first render, not start *after* it. Only the
# optional diagnostic replay aligns transitions; historical pacing is unchanged.
func _align_activation() -> void:
	boundaries_us = PackedInt64Array()
	process_frame.connect(_stamp_boundary)
	await process_frame

func _stamp_boundary() -> void:
	boundaries_us.append(Time.get_ticks_usec())

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if DisplayServer.get_name() == "headless" or not OS.has_environment("BC_FRAME_REPORT"):
		push_error("Run python tools/benchmark.py with a real display and an isolated profile")
		quit(2)
		return
	capture_dir = OS.get_environment("BC_FRAME_CAPTURES")
	profile = OS.get_environment("BC_FRAME_SCOPES") == "1"
	hitch_us = roundi(OS.get_environment("BC_FRAME_HITCH_MS").to_float() * 1000.0)
	workload = OS.get_environment("BC_FRAME_WORKLOAD")
	if workload.is_empty(): workload = "game"
	if workload not in ["game", "faction"]:
		push_error("Unknown benchmark workload: " + workload)
		quit(2)
		return
	root.get_node("PerfOverlay").set_process_input(false) # one owner of the frame clock
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var flow = root.get_node("GameFlow")
	flow.world_start = "town"
	flow.active = false
	var sandbox := OS.get_environment("BC_FRAME_REPORT").get_base_dir()
	var state = root.get_node("PlayerState")
	var warband = root.get_node("Warband")
	var meta = root.get_node("Roguelite")
	state.save_path = sandbox.path_join("player.save")
	warband.save_path = sandbox.path_join("warband.save")
	meta.save_path = sandbox.path_join("meta.save")
	state.reset(false)
	warband.reset_state()
	meta.reset(false)
	var record_activation := OS.get_environment("BC_FRAME_ACTIVATION") == "1" and capture_dir.is_empty()
	if record_activation:
		await _align_activation()
	seed(SEED)
	var build_start_us := Time.get_ticks_usec()
	var via_play := OS.get_environment("BC_FRAME_PLAY") == "1"
	var door_receipt := {}
	if via_play:
		door_receipt = await Entry.play(self)
		game = door_receipt.get("world")
		if game == null:
			push_error("Play did not deliver the benchmark world")
			quit(1)
			return
		door_receipt.erase("world")
	else:
		game = load(WORLD).instantiate()
		root.add_child(game)
	var build_end_us := Time.get_ticks_usec()
	body = game.controller.active_body(1)
	if not is_instance_valid(body) or root.get_camera_3d() == null:
		push_error("Benchmark world did not seat a player and camera")
		quit(1)
		return
	Body.god_mode = true # keep the same soul on screen for all four camera paths
	var merc: int = game.controller.merc_for_peer(1)
	# Seat exactly the same staff as the baseline. Town transactions now
	# distinguish personal issues from the collective inventory; the fixture
	# supplies its one physical copy before the warm-up, not during sampling.
	game.warband.stash.add("staff_fire", 1)
	var worn: Dictionary = game.warband.equip_hand(merc, "ranged", "staff_fire")
	if not worn.get("ok", false):
		push_error("Could not equip benchmark staff: %s" % worn)
		quit(1)
		return
	game.controller.refresh_gear(merc)
	physics_frame.connect(_drive)
	var director = game.roguelite
	# Timestamp queries and renderer synchronization belong to a diagnostic
	# pass. The scored pass measures the same path that plays with F12 closed.
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), profile)
	for area: String in AREAS:
		if record_activation and area != "town":
			await _align_activation()
		match area:
			"town": entry_yaw = game.controller.camera_rig.yaw
			"wilderness":
				seed(SEED) # start_run rolls its seed from the global generator
				build_start_us = Time.get_ticks_usec()
				var opened: Dictionary = director.start_run() # includes the Briarwood build
				build_end_us = Time.get_ticks_usec()
				if not opened.ok:
					push_error("Benchmark run did not open")
					quit(1)
					return
			_:
				director.wave = 2
				build_start_us = Time.get_ticks_usec()
				director._begin_island(area)
				director._begin_level()
				build_end_us = Time.get_ticks_usec()
		if area != "town":
			# Only the benchmark may reconstruct the pre-horde encounter. The
			# normal game and default replay keep every actor and destructible.
			# Remove only the new, independent scheduled arrivals, before a tick.
			if workload == "faction":
				director._brood = null
				director.field_relics.clear_floor()
			entry_yaw = director.stage.entry_yaw()
		game.controller.camera_rig.yaw = entry_yaw
		for tick in WARM_TICKS:
			await physics_frame
		# This entire process is unscored when saving screenshots.
		if not capture_dir.is_empty():
			await RenderingServer.frame_post_draw
			if root.get_texture().get_image().save_png(capture_dir.path_join(area + ".png")) != OK:
				push_error("Could not save " + area)
				quit(1)
				return
			continue
		for frame in 8:
			await process_frame
		if record_activation:
			process_frame.disconnect(_stamp_boundary)
			activation[area] = {"build_us": build_end_us - build_start_us,
				"build_end_to_next_frame_us": boundaries_us[1] - build_end_us,
				"boundaries_us": boundaries_us}
		samples[area] = await _measure()
		print("FRAME_SAMPLE ", area, " ", samples[area].fps, " fps, p99 ", samples[area].p99_ms, " ms")
	physics_frame.disconnect(_drive)
	if via_play:
		flow.leave_warband()
	if not capture_dir.is_empty():
		print("FRAME_CAPTURES_OK")
		game.queue_free()
		await process_frame
		await root.get_node("Audio").finish_playback()
		quit()
		return
	var report := {"version": 2, "engine": Engine.get_version_info().string,
		"workload": workload,
		"gpu": RenderingServer.get_video_adapter_name(), "cpu": OS.get_processor_name(),
		"renderer": RenderingServer.get_current_rendering_method(), "display": DisplayServer.get_name(),
		"size": [root.size.x, root.size.y], "msaa_3d": root.msaa_3d, "scale_3d": root.scaling_3d_scale,
		"vsync": DisplayServer.window_get_vsync_mode(), "max_fps": Engine.max_fps,
		"physics_hz": Engine.physics_ticks_per_second, "seed": director.run_seed,
		"warm_ticks": WARM_TICKS, "sample_ticks": SAMPLE_TICKS, "scopes": profile, "areas": samples}
	if via_play:
		report["play_to_world"] = door_receipt
	if hitch_us > 0:
		report["hitch_budget_us"] = hitch_us
	if record_activation:
		# Reduce only after all warm and scored intervals. Keep ordered raw deltas
		# so a late first-use spike is visible even when p99 misses it.
		for entry: Dictionary in activation.values():
			var marks: PackedInt64Array = entry.boundaries_us
			var intervals := PackedInt64Array()
			intervals.resize(marks.size() - 1)
			for i in intervals.size():
				intervals[i] = marks[i + 1] - marks[i]
			entry.erase("boundaries_us")
			entry["frame_intervals_us"] = Array(intervals)
			entry["warmup_tail"] = Stats.summarize(intervals.slice(1))
		report["activation"] = activation
	var file := FileAccess.open(OS.get_environment("BC_FRAME_REPORT"), FileAccess.WRITE)
	if file == null:
		push_error("Could not write frame report")
		quit(1)
		return
	file.store_string(JSON.stringify(report, "\t"))
	file.close()
	game.queue_free()
	await process_frame
	await root.get_node("Audio").finish_playback()
	quit()

func _drive() -> void:
	if start_tick < 0:
		return
	var tick := Engine.get_physics_frames() - start_tick
	if tick > SAMPLE_TICKS:
		return
	# The same shoulder-camera pan and casts at the same simulation ticks,
	# irrespective of how many rendered frames the GPU can deliver in between.
	game.controller.camera_rig.yaw = entry_yaw + 0.85 * sin(TAU * tick / float(SAMPLE_TICKS))
	if tick == 45 or tick == 345:
		for slot in 5:
			if body.ability.definition(slot).get("id", "") == "fireball":
				if body.try_ability(slot).get("ok", false):
					casts += 1
				break

func _measure() -> Dictionary:
	var us := PackedInt64Array()
	var draws := 0.0
	var prims := 0.0
	var gpu := 0.0
	var cpu := 0.0
	var rid := root.get_viewport_rid()
	var bodies: Array = game.roguelite.live_mobs()
	var crowd := bodies.size()
	var brood := _brood_count(bodies)
	var spikes: Array[Dictionary] = []
	casts = 0
	Perf.reset()
	Perf.enabled = profile
	if profile:
		Perf.tick()
	start_tick = Engine.get_physics_frames()
	var last := Time.get_ticks_usec()
	while Engine.get_physics_frames() - start_tick < SAMPLE_TICKS:
		await process_frame
		var now := Time.get_ticks_usec()
		us.append(now - last)
		last = now
		draws += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		prims += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		if profile:
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(rid)
			cpu += RenderingServer.viewport_get_measured_render_time_cpu(rid)
			Perf.tick()
		if hitch_us > 0 and us[-1] > hitch_us:
			var row := {"tick": Engine.get_physics_frames() - start_tick, "frame_us": us[-1],
				"casts": casts, "ability": body.ability.active_id, "guards": game.guards.size()}
			if profile and Perf.worst_frames_ago == 0:
				row["scopes"] = Perf.worst_rows()
			spikes.append(row)
	var ran := Engine.get_physics_frames() - start_tick
	start_tick = -1
	Perf.enabled = false
	var result := Stats.summarize(us)
	result.merge({"draws": draws / us.size(), "primitives": prims / us.size(),
		"physics_ticks": ran, "casts": casts, "mobs_at_start": crowd,
		"mobs_at_end": game.roguelite.live_mobs().size(), "brood_at_start": brood,
		"brood_at_end": _brood_count(game.roguelite.live_mobs())})
	if hitch_us > 0:
		result["hitches"] = spikes
	if profile:
		result["render_gpu_ms"] = gpu / us.size()
		result["render_cpu_ms"] = cpu / us.size()
		result["scope_totals"] = Perf.rows()
	return result

func _brood_count(bodies: Array) -> int:
	var count := 0
	for mob in bodies:
		if mob.get_script().resource_path == "res://scripts/roguelite/blood_spawn.gd":
			count += 1
	return count
