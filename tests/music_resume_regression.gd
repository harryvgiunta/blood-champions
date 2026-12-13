extends SceneTree
## Real Vorbis playback: run with a display and --audio-driver Dummy, not
## --headless, and isolated APPDATA/XDG_DATA_HOME. Seeks cover full-song positions
## without waiting minutes; completing tweens keeps transition tests deterministic.

var audio
var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("MUSIC_RESUME_FAIL " + message)


func _live() -> AudioStreamPlayer:
	return audio._beds[audio._bed_index]


func _tick() -> void:
	await create_timer(0.06).timeout


func _seek(position: float) -> void:
	_live().seek(position)
	await _tick()


func _finish_fade() -> void:
	if audio._fade != null and audio._fade.is_valid():
		audio._fade.custom_step(10.0)


func _expect_position(expected: float, context: String) -> void:
	var bed := _live()
	var actual := bed.get_playback_position()
	check(bed.playing and absf(actual - expected) < 0.35,
		"%s: expected %.3f s, got %.3f s (playing=%s)" % [context, expected, actual, bed.playing])


func run() -> void:
	audio = root.get_node("Audio")
	if not audio.is_available() or AudioServer.get_driver_name() != "Dummy":
		push_error("Run music_resume_regression with a display and --audio-driver Dummy")
		await audio.finish_playback()
		quit(2)
		return
	var deadline := Time.get_ticks_msec() + 5000
	while not audio._loading.is_empty() and Time.get_ticks_msec() < deadline:
		await process_frame
	check(audio._loading.is_empty(), "music did not finish its threaded warmup")
	if not audio._loading.is_empty():
		await audio.finish_playback()
		quit(1)
		return
	# Drive seams explicitly so seeking into the tail cannot race the assertion.
	audio.set_process(false)

	# A market visit resumes the chosen chill track; combat and boss have separate places.
	var chill: String = audio.track_for_scene("res://title.tscn")
	audio.play_music(chill, 0.05)
	_finish_fade()
	await _tick()
	_expect_position(0.0, "first chill playback starts at the beginning")
	await _seek(20.0)
	var main_position := _live().get_playback_position()
	var main_bed := _live()
	var combat: String = audio.play_combat_music(1)
	audio._fade.custom_step(2.5)
	check(main_bed.playing and absf(main_bed.volume_linear - 0.707) < 0.01
		and absf(_live().volume_linear - 0.707) < 0.01, "music dipped or cut at the crossfade midpoint")
	audio._fade.custom_step(2.51)
	check(not main_bed.playing and is_equal_approx(_live().volume_linear, 1.0),
		"the five-second crossfade did not finish at full volume")
	await _tick()
	_expect_position(0.0, "first combat playback starts at the beginning")
	await _seek(40.0)
	var combat_position := _live().get_playback_position()
	audio.play_music(chill, 0.05)
	_finish_fade()
	await _tick()
	_expect_position(main_position, "market resumes beyond the first twenty seconds")
	await _seek(30.0)
	main_position = _live().get_playback_position()
	audio.play_music(audio.BOSS_TRACK, 0.05)
	_finish_fade()
	await _tick()
	_expect_position(0.0, "first boss playback starts at the beginning")
	await _seek(60.0)
	var boss_position := _live().get_playback_position()
	audio.play_music(combat, 0.05)
	_finish_fade()
	await _tick()
	_expect_position(combat_position, "combat resumes its own position")
	audio.play_music(audio.BOSS_TRACK, 0.05)
	_finish_fade()
	await _tick()
	_expect_position(boss_position, "boss resumes its own position")
	audio.start_run_music()
	_finish_fade()
	await _tick()
	_expect_position(main_position, "world handoff resumes the chill song")
	main_position = _live().get_playback_position()
	for _request in 4:
		audio.play_music(chill)
		audio.start_run_music()
	await _tick()
	_expect_position(main_position, "repeated scene requests do not restart music")
	check(_live().get_playback_position() >= main_position, "repeated requests rewound music")

	# Return before fade-out finishes: the same performance keeps advancing.
	await _seek(45.0)
	main_bed = _live()
	audio.play_music(combat)
	await _tick()
	main_position = main_bed.get_playback_position()
	audio.play_music(chill)
	await _tick()
	_expect_position(main_position, "rapid return keeps the outgoing track's place")
	check(_live().get_playback_position() >= main_position, "rapid return rewound the fade-out")
	_finish_fade()

	# A third cue must fade both audible songs rather than cut either one.
	await _seek(55.0)
	main_bed = _live()
	audio.play_music(combat)
	var combat_bed := _live()
	audio._fade.custom_step(2.5)
	main_position = main_bed.get_playback_position()
	audio.play_music(audio.BOSS_TRACK)
	check(main_bed.playing and combat_bed.playing and main_bed.volume_linear > 0.6
		and combat_bed.volume_linear > 0.6, "third cue cut off an audible track")
	_finish_fade()
	check(not main_bed.playing and not combat_bed.playing, "third cue left a faded song playing")
	audio.play_music(chill, 0.05)
	_finish_fade()
	await _tick()
	_expect_position(main_position, "interrupted crossfade remembers the displaced track")

	# A completed fade-out saves its final audible position, not its starting one.
	await _seek(65.0)
	main_bed = _live()
	audio.stop_music(1.0)
	await _tick()
	main_position = main_bed.get_playback_position()
	_finish_fade()
	for bed in audio._beds:
		check(not bed.playing, "stop left a music bed playing")
	await _tick()
	audio.play_music(chill, 0.05)
	_finish_fade()
	await _tick()
	_expect_position(main_position, "stop and resume preserves the final fade-out position")
	check(_live().get_playback_position() >= main_position, "stop saved an earlier position")

	# Cancelling a stop also continues the live performance instead of doubling it.
	await _seek(70.0)
	audio.stop_music()
	await _tick()
	main_position = _live().get_playback_position()
	audio.play_music(chill)
	_finish_fade()
	await _tick()
	_expect_position(main_position, "resume during stop preserves playback")
	check(_live().get_playback_position() >= main_position, "cancelled stop rewound music")

	# The boss theme still loops to itself. Its fading tail must never replace
	# the new head's bookmark, including when a fight interrupts the crossfade.
	audio.play_music(audio.BOSS_TRACK, 0.05)
	_finish_fade()
	var length := _live().stream.get_length()
	await _seek(length - 1.0)
	audio._seam_if_due()
	await _tick()
	_expect_position(0.0, "natural loop starts the head at zero")
	await _seek(8.0)
	boss_position = _live().get_playback_position()
	audio.play_music(combat)
	_finish_fade()
	audio.play_music(audio.BOSS_TRACK, 0.05)
	_finish_fade()
	await _tick()
	_expect_position(boss_position, "interrupted loop resumes the new head")

	# Stop with both copies of the same song playing, in either bed orientation.
	for orientation in 2:
		await _seek(length - 1.0)
		audio._seam_if_due()
		await _seek(10.0 + orientation)
		boss_position = _live().get_playback_position()
		audio.stop_music(0.05)
		_finish_fade()
		audio.play_music(audio.BOSS_TRACK, 0.05)
		_finish_fade()
		await _tick()
		_expect_position(boss_position, "stop mid-loop preserves the head (bed %d)" % orientation)
		if orientation == 0:
			audio._seam()
			_finish_fade()
			await _tick()

	# A missed seam (a stalled frame) recovers from the actual end, not a bookmark.
	await _seek(length - 0.02)
	await create_timer(0.15).timeout
	check(not _live().playing, "end-of-stream fixture did not finish")
	audio._seam_if_due()
	await _tick()
	_expect_position(0.0, "missed seam recovers at the beginning")

	# Finish each playlist on the same floor. A world tick can
	# request its cue again before the manager notices the stream has ended.
	for fighting in [true, false]:
		var first := combat if fighting else chill
		var rotation: Array[String] = audio.COMBAT_ROTATION if fighting else audio.CHILL_ROTATION
		var start := rotation.find(first)
		if fighting:
			audio.play_combat_music(1)
		else:
			audio.play_chill_music(1)
		for offset in range(1, rotation.size()):
			var next := rotation[(start + offset) % rotation.size()]
			_finish_fade()
			await _seek(_live().stream.get_length() - 1.0)
			audio._seam_if_due()
			await _tick()
			if fighting:
				audio.play_combat_music(1)
			else:
				audio.play_chill_music(1)
				check(audio.track_for_scene("res://title.tscn") == next, "scene handoff lost the chill song")
			check(audio.playing_track() == next and _live().stream == audio._stream_for(next),
				"expected %s on playlist step %d" % [next, offset])
			_expect_position(0.0, "%s starts at its intro" % next)
		_finish_fade()
		await _seek(_live().stream.get_length() - 0.02)
		await create_timer(0.15).timeout
		if fighting:
			audio.play_combat_music(1)
		else:
			audio.play_chill_music(1)
		audio._seam_if_due()
		await _tick()
		check(audio.playing_track() == first and _live().stream == audio._stream_for(first),
			"playlist did not wrap to %s after a missed fade" % first)
		_expect_position(0.0, "%s restarts without its finished tail" % first)

	# Sample starts at the end of this isolated process. A fixed seed keeps the
	# coverage reproducible without forcing an opener in the playback test.
	seed(0xF17E)
	var chill_starts := {}
	var fight_starts := {}
	for _sample in 32:
		var session = audio.get_script().new()
		chill_starts[session.track_for_scene("res://title.tscn")] = true
		session.free()
		audio.reset_combat_rotation()
		fight_starts[audio.combat_track_for_floor(1)] = true
		if chill_starts.size() == audio.CHILL_ROTATION.size() and fight_starts.size() == audio.COMBAT_ROTATION.size():
			break
	for track in audio.CHILL_ROTATION:
		check(chill_starts.has(track), "%s never opened a chill session" % track)
	for track in audio.COMBAT_ROTATION:
		check(fight_starts.has(track), "%s never opened a combat run" % track)

	await audio.finish_playback()
	print("MUSIC_RESUME_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)
