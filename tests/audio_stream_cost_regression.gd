extends SceneTree
## Standalone, fresh process + isolated APPDATA/XDG_DATA_HOME. Use a real display
## with --audio-driver Dummy, NOT --headless: headless Audio records event names
## but never selects a take or touches a player. Do not run after audio_regression
## in the same process (its library audit explicitly loads every take).
##
## Budget unit: a one-shot placed on a real voice whose imported resource was
## not resident on entry to the performed cue. No stopwatch, OS page-cache
## assumptions, synthetic loader, or peek into the manager's cache. This is a
## readiness test, not a measurement of Vorbis mixer time or disk latency.
const StaffInk = preload("res://scripts/staff_ink.gd")
const Shaft = preload("res://scripts/arrow.gd")
const Sounds = preload("res://scripts/audio/sfx_library.gd")
const Lines = preload("res://scripts/audio/voice_library.gd")
const Mouth = preload("res://scripts/audio/voice_emitter.gd")

var audio: Node
var failures := 0
var cold: Array[String] = []
var heard := {} # Paths only. The test must not keep a stream alive between shots.
var reloads: Array[String] = []


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("AUDIO_STREAM_COST_FAIL " + message)


func takes(event: String) -> PackedStringArray:
	var paths := PackedStringArray()
	for index in int(Sounds.entry(event).count):
		paths.append(Sounds.path(event, index))
	return paths


func perform(event: String, at: Vector3, paths: PackedStringArray, cue: Callable) -> String:
	var ready := {}
	for path in paths:
		ready[path] = ResourceLoader.has_cached(path)
	cue.call()
	# Each contact has a distinct position. An old voice or last_event alone
	# cannot pass; the correct take must be playing (or queued for the mixer)
	# by the time the consumer returns, not silently dropped on a cache miss.
	for child in audio.get_children():
		var voice := child as AudioStreamPlayer3D
		if voice == null or not voice.playing or not voice.global_position.is_equal_approx(at):
			continue
		if voice.stream == null:
			continue
		var path := voice.stream.resource_path
		check(ready.has(path), "%s received the wrong take: %s" % [event, path])
		if not ready.has(path):
			return ""
		var row := Sounds.entry(event)
		check(voice.bus == StringName(row.get("bus", "SFX")) and is_equal_approx(voice.volume_db, row.db),
			"%s lost its bus or authored gain" % event)
		check(voice.pitch_scale >= row.pitch[0] and voice.pitch_scale <= row.pitch[1],
			"%s lost its pitch range" % event)
		if not ready[path]:
			cold.append(path)
			if heard.has(path):
				reloads.append(path)
		heard[path] = true
		return path
	check(false, "%s did not immediately arm a world voice at %s" % [event, at])
	return ""


func run() -> void:
	audio = root.get_node("Audio")
	if not audio.is_available() or AudioServer.get_driver_name() != "Dummy":
		push_error("Run audio_stream_cost_regression with a display and --audio-driver Dummy")
		await audio.finish_playback()
		quit(2)
		return
	# No artificial cache reset, idle-title allowance, or exhaustive library
	# warmup. Exercise the performed release and the solved terminal contact,
	# not a guessed event name emitted from the test into Audio.play_event.
	var field := Node3D.new()
	root.add_child(field)
	var ear := AudioListener3D.new()
	field.add_child(ear)
	ear.make_current()
	var origin := Vector3(0, 1, -1)
	var hit := Vector3(0, 1, -5)
	perform("cinder_loose", origin, takes("cinder_loose"),
		StaffInk.release.bind(field, field, "fireball", origin, Vector3.FORWARD))
	perform("cinder_land", hit, takes("cinder_land"),
		StaffInk.contact.bind(field, "fireball", hit, Vector3.UP, 2.0, false))

	# The first wolf death goes through the real one-time voice catalog build.
	# Do not query Lines.has/takes to prepare this check: that would move its
	# work out of the player's call. A death is a guaranteed line, not a roll.
	var wolf := Mouth.create("wolf", field, false)
	var death_paths := PackedStringArray()
	var death: Dictionary = Lines.VOICES.wolf.death
	for i in int(death.count):
		death_paths.append(Lines.take_path("wolf", death.stem, i))
	perform("voice_wolf_death", field.global_position + Vector3.UP * 1.35, death_paths, wolf.say.bind("death"))

	# More shafts than world voices. Fresh positions bypass duplicate-contact
	# suppression without sleeps; each arrow can die right after the loose.
	var previous := ""
	var arrow_takes := takes("arrow")
	var excluded: Array[RID] = []
	for shot in 24:
		var at := Vector3(shot * 0.25, 1, -2)
		var arrow := Shaft.new()
		field.add_child(arrow)
		var played := perform("arrow", at, arrow_takes,
			arrow.launch.bind(at, Vector3.FORWARD, 20.0, 1.0, excluded))
		check(played != previous, "consecutive bow releases lost take variation")
		previous = played
		arrow.free()

	check(reloads.is_empty(), "a previously played take went cold again: %s" % str(reloads))
	check(cold.is_empty(), "expected zero cold takes on performed cues; got %d: %s" % [cold.size(), str(cold)])
	field.free()
	await audio.finish_playback()
	print("AUDIO_STREAM_COST_REGRESSION cold=", cold.size(), " reloads=", reloads.size(), " failures=", failures)
	quit(0 if failures == 0 else 1)
