extends SceneTree
## The F12 performance overlay, in the real campaign world: the key opens it and
## closes it again - over the campaign menu too - and while it is up it measures
## real frames and times the world's major functions by name, with every scope
## balanced. Closed, the profiler is off. The profiler's own arithmetic (own time
## against total time, one row per parent, a lost `end` reported) is checked
## first, because every number on the overlay is read off it.

const Perf = preload("res://scripts/perf_probe.gd")
const FrameDistribution = preload("res://scripts/frame_distribution.gd")

const WORLD := "res://scenes/warband_world.tscn"
const TEST_SAVE := "user://perf_overlay_player.json"
const WARBAND_SAVE := "user://perf_overlay_warband.json"
## The world's own frame, named: the physics tick, the soul's step over the
## bodies, a body's step, the rigs every body wears, and the HUD. A readout
## without these is not measuring the game.
const WORLD_SCOPES := ["world.physics", "soul.step", "body.step", "rig.anim", "hud"]
## Long enough for several of the overlay's quarter-second windows.
const MEASURE_SECONDS := 1.5

var state
var warband
var game
var checks := 0
var failures := 0


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("PERF_OVERLAY_FAIL  ", message)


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
	state.save_path = TEST_SAVE
	state.reset(false)
	warband.save_path = WARBAND_SAVE
	warband.reset_state()

	var watch := Timer.new()
	watch.wait_time = 60.0
	watch.one_shot = true
	watch.timeout.connect(func() -> void:
		check(false, "the overlay test did not finish inside its watchdog")
		_finish())
	root.add_child(watch)
	watch.start()

	_check_distribution()
	_check_profiler()
	_check_rolling_hitches()
	await _check_overlay()
	_finish()


# --- shared frame statistics -------------------------------------------------

func _check_distribution() -> void:
	var empty := FrameDistribution.summarize(PackedInt64Array())
	for key in ["frames", "over_16_67", "over_33_33"]:
		check(typeof(empty.get(key)) == TYPE_INT and empty[key] == 0, "empty count: " + key)
	for key in ["mean_ms", "fps", "p50_ms", "p95_ms", "p99_ms", "worst_ms"]:
		check(typeof(empty.get(key)) == TYPE_FLOAT and empty[key] == 0.0, "empty statistic: " + key)
	var single := FrameDistribution.summarize(PackedInt64Array([12345]))
	check(single["frames"] == 1 and single["p50_ms"] == 12.345 and single["p95_ms"] == 12.345
		and single["p99_ms"] == 12.345 and single["worst_ms"] == 12.345, "singleton ranks")
	var zero := FrameDistribution.summarize(PackedInt64Array([0]))
	check(zero["frames"] == 1 and zero["fps"] == 0.0, "no elapsed time gives no measured fps")

	var durations := PackedInt64Array([33334, 16666, 33333, 16667])
	var original := durations.duplicate()
	var bounds := FrameDistribution.summarize(durations)
	check(durations == original, "summarizing preserves the caller's frame order")
	check(bounds["over_16_67"] == 3 and bounds["over_33_33"] == 1,
		"over-budget counts straddle exact 60 and 30 Hz boundaries, not rounded ms")
	check(bounds["p50_ms"] == 16.667 and bounds["p95_ms"] == 33.334 and bounds["p99_ms"] == 33.334,
		"a fractional rank rounds up to the next observed frame, without interpolation")
	check(absf(bounds["mean_ms"] - 25.0) < 1e-10 and absf(bounds["fps"] - 40.0) < 1e-10,
		"throughput divides the frame count by total elapsed time, not mean instantaneous fps")

	# Exact rank boundaries catch a floor(p*n) zero-based index (one too high).
	durations.clear()
	for i in range(100, 0, -1):
		durations.append(i)
	var ranks := FrameDistribution.summarize(durations)
	check(ranks["frames"] == 100 and ranks["p50_ms"] == 0.050 and ranks["p95_ms"] == 0.095
		and ranks["p99_ms"] == 0.099 and ranks["worst_ms"] == 0.100, "nearest-rank percentiles")
	check(absf(ranks["mean_ms"] - 0.0505) < 1e-12
		and absf(ranks["fps"] - 100000000.0 / 5050.0) < 1e-9, "results retain sub-ms precision")


# --- the profiler ----------------------------------------------------------

func _check_profiler() -> void:
	check(not Perf.enabled, "the profiler is off until the overlay opens it")
	Perf.enabled = true
	Perf.reset()
	Perf.tick()
	Perf.begin("test.outer")
	Perf.begin("test.inner")
	OS.delay_usec(3000)
	Perf.end()
	Perf.end()
	Perf.begin("test.inner")
	Perf.end()
	Perf.tick()
	var outer := _row(Perf.rows(), "test.outer", 0)
	var nested := _row(Perf.rows(), "test.inner", 1)
	var root_inner := _row(Perf.rows(), "test.inner", 0)
	check(not outer.is_empty() and not nested.is_empty() and not root_inner.is_empty(),
		"the same name under two parents is two rows (%s)" % str(Perf.rows()))
	if not outer.is_empty() and not nested.is_empty() and not root_inner.is_empty():
		check(int(nested["total_us"]) >= 3000, "a scope's total covers its body (%d us)" % nested["total_us"])
		check(int(outer["total_us"]) >= int(nested["total_us"]), "a parent's total covers its child")
		check(int(outer["own_us"]) == int(outer["total_us"]) - int(nested["total_us"]),
			"own time is the total less the child scopes")
		check(int(nested["calls"]) == 1 and int(root_inner["calls"]) == 1,
			"each row counts only its own calls")
		check(Perf.scoped_us() == int(outer["total_us"]) + int(root_inner["total_us"]),
			"scoped time counts nested time once")
		var order := Perf.rows()
		var at := order.find(outer)
		check(at >= 0 and at + 1 < order.size() and order[at + 1] == nested,
			"a child is listed right under its parent")
	check(Perf.imbalanced == 0, "balanced pairs report no lost end")
	Perf.begin("test.lost")
	Perf.tick()
	check(Perf.imbalanced == 1, "a frame that closes with a scope open is reported")
	Perf.begin("test.after")
	Perf.end()
	check(not _row(Perf.rows(), "test.after", 0).is_empty(),
		"after a lost end the next scope is a root again, not a child of the lost one")
	Perf.enabled = false
	Perf.reset()


## Supply exactly what end() would have booked and close the frame on a synthetic
## microsecond clock. This exercises the real tick and refresh arithmetic without
## asking the scheduler to produce hitches, exact ties or 240 drawn frames.
func _fake_frame(wall: int, slot: int = -1, us: int = 0, calls: int = 0) -> void:
	if slot >= 0:
		Perf._total[slot] += us
		Perf._calls[slot] += calls
	Perf._tick_at(Perf._last_tick + wall)


func _check_hitch(wall: int, age: int, name: String, us: int, calls: int) -> void:
	var rows := Perf.worst_rows()
	check(Perf.worst_frame_us == wall and Perf.worst_frames_ago == age,
		"expected %d us, %d frames ago; got %d us, %d ago" % [wall, age, Perf.worst_frame_us, Perf.worst_frames_ago])
	check(rows.size() == 1 and rows[0]["name"] == name and rows[0]["us"] == us and rows[0]["calls"] == calls,
		"expected only %s at %d us x%d on that frame; got %s" % [name, us, calls, rows])


func _check_rolling_hitches() -> void:
	Perf.enabled = true
	Perf.reset()
	check(Perf._tick_at(1000) == 0, "the first idle boundary is not a measured frame")
	var first := Perf._add("hitch.first", -1)
	_fake_frame(100, first, 7, 1)
	_fake_frame(1000, first, 811, 9)
	Perf.restart()
	_check_hitch(1000, 0, "hitch.first", 811, 9)

	# The tied runners-up straddle the wrap: the older one has the larger
	# ring index. A scan in physical rather than chronological order loses it.
	var second := Perf._add("hitch.second", -1)
	for _i in range(Perf.WINDOW_FRAMES - 3):
		_fake_frame(100)
	_fake_frame(700, second, 531, 6)
	_fake_frame(700, second, 402, 3)
	_check_hitch(1000, Perf.WINDOW_FRAMES - 1, "hitch.first", 811, 9)
	Perf.restart()
	_fake_frame(100, first, 11, 1)
	_check_hitch(700, 2, "hitch.second", 531, 6)
	for _i in range(Perf.WINDOW_FRAMES - 3):
		_fake_frame(100)
	_check_hitch(700, Perf.WINDOW_FRAMES - 1, "hitch.second", 531, 6)
	_fake_frame(100)
	_check_hitch(700, Perf.WINDOW_FRAMES - 1, "hitch.second", 402, 3)

	Perf.reset()
	check(Perf.worst_frame_us == 0 and Perf.worst_frames_ago == 0 and Perf.worst_rows().is_empty(),
		"a reset discards the rolling history, unlike a table refresh")
	check(Perf._tick_at(2000) == 0, "reset also discards the frame clock")
	_fake_frame(100, first, 15, 1)
	_check_hitch(100, 0, "hitch.first", 15, 1)
	_fake_frame(100, second, 28, 2)
	_check_hitch(100, 1, "hitch.first", 15, 1)
	Perf.enabled = false
	check(Perf.worst_rows().is_empty() and Perf._us_history.is_empty() and Perf._call_history.is_empty(),
		"closing the profiler releases the per-scope frame history")


func _row(rows: Array[Dictionary], name: String, depth: int) -> Dictionary:
	for row in rows:
		if str(row["name"]) == name and int(row["depth"]) == depth:
			return row
	return {}


# --- the overlay in the world -----------------------------------------------

func _check_overlay() -> void:
	var overlay = root.get_node_or_null("PerfOverlay")
	check(overlay != null, "the PerfOverlay autoload exists")
	if overlay == null:
		return
	check(not overlay.is_open(), "the overlay starts closed")
	game = load(WORLD).instantiate()
	root.add_child(game)
	await create_timer(2.0).timeout
	check(game.controller != null and game.controller.active_body(1) != null,
		"the world is up with the soul in a body")

	_press(KEY_F12)
	await process_frame
	check(overlay.is_open(), "F12 opens the overlay")
	check(Perf.enabled, "an open overlay switches the profiler on")
	# Every window is read: a lost `end` anywhere in the world's frame shows in
	# the window it happened in, and the next window starts clean.
	var lost := 0
	var completed_window := false
	var windows_aligned := true
	var saw_slow_frame := false
	var until := Time.get_ticks_msec() + int(MEASURE_SECONDS * 1000.0)
	while Time.get_ticks_msec() < until:
		await process_frame
		lost = maxi(lost, Perf.imbalanced)
		windows_aligned = windows_aligned and overlay._samples == Perf.frames
		if Perf.frames == 0 and not overlay.text().begins_with("measuring"):
			completed_window = true
			windows_aligned = windows_aligned and overlay._steps == 0 and overlay._sum.count(0.0) == overlay._sum.size()
			saw_slow_frame = saw_slow_frame or _line_starting(overlay.text(), "slow frame ").contains(" x")
	check(completed_window and windows_aligned, "scope totals, monitor sums, samples and steps restart together")
	check(saw_slow_frame, "a recent slow frame names a measured scope and its call count")
	check(lost == 0, "no scope in the world's frame loses its end (%d frames)" % lost)

	var text: String = overlay.text()
	var headline := text.get_slice("\n", 0)
	check(headline.contains("fps") and float(headline.strip_edges().get_slice(" ", 0)) > 0.0,
		"the headline is a measured frame rate (%s)" % headline)
	var frame_line := _line_starting(text, "frame ")
	check(frame_line.contains("worst") and frame_line.contains("P50") and frame_line.contains("P95")
		and frame_line.contains("P99") and frame_line.contains("1% low (from P99)"),
		"the readout lists worst, pacing percentiles and the FPS equivalent of P99")
	var pacing_line := _line_starting(text, "pacing ")
	check(pacing_line.contains("frames") and pacing_line.contains("over 60 Hz") and pacing_line.contains("over 30 Hz"),
		"the rolling distribution lists its sample count and both budget exceedance counts")
	check(_line_starting(text, "render ").contains("draws"), "the renderer's time and counters are listed")
	var physics_line := _line_starting(text, "physics ")
	check(physics_line.contains("steps/frame") and physics_line.contains("pairs") and not physics_line.contains("other"),
		"physics reports measured steps and counters, not a residual time (%s)" % physics_line)
	check(_line_starting(text, "world ").contains("bodies"),
		"the world contributes its own line (%s)" % _line_starting(text, "world "))
	for scope: String in WORLD_SCOPES:
		var line := _scope_line(text, scope)
		check(not line.is_empty(), "the readout times %s" % scope)
		if line.is_empty():
			continue
		# name, ms/frame, self, calls/frame, share
		var fields := line.strip_edges().split(" ", false)
		check(fields.size() == 5 and fields[4].ends_with("%")
				and float(fields[1]) >= float(fields[2]) and float(fields[2]) >= 0.0
				and float(fields[3]) > 0.0,
			"%s reads total >= self >= 0, a call count and a share (%s)" % [scope, line])

	# Over the campaign menu: the menu owns Escape and the pointer, not F12.
	_press(KEY_ESCAPE)
	await process_frame
	await process_frame
	check(game.menu != null and game.menu.is_open(), "Escape opens the campaign menu")
	_press(KEY_F12)
	await process_frame
	check(not overlay.is_open(), "F12 closes the overlay with the menu up")
	check(not Perf.enabled and not overlay.is_processing(), "closed, neither scopes nor frame sampling run")
	check(game.menu != null and game.menu.is_open(), "and the menu stays where it was")
	_press(KEY_F12)
	await process_frame
	check(overlay.is_open(), "F12 opens it again over the menu")
	overlay.set_open(false)
	if game.menu != null and game.menu.is_open():
		game.menu.close()


## The scope row for `name`, at any depth: rows are the name indented by its
## depth and then the numbers.
func _scope_line(text: String, name: String) -> String:
	for line in text.split("\n"):
		if line.strip_edges().begins_with(name + " "):
			return line
	return ""


func _line_starting(text: String, prefix: String) -> String:
	for line in text.split("\n"):
		if line.begins_with(prefix):
			return line
	return ""


## One real key press and release through the input pipeline, so the binding is
## proved and not just the method behind it.
func _press(keycode: int) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.physical_keycode = keycode
		event.pressed = down
		Input.parse_input_event(event)
	Input.flush_buffered_events()


func _finish() -> void:
	if is_instance_valid(game):
		game.queue_free()
	await process_frame
	_remove(TEST_SAVE)
	_remove(WARBAND_SAVE)
	print("PERF_OVERLAY_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)
