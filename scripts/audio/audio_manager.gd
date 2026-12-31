extends Node
## One audio authority: four buses, music beds and the one-shot pool.
##
## Scenes open on the chill rotation. Active run floors switch to the combat
## rotation or the boss theme. Each track resumes where it stopped, unless it
## played to the end.
##
## Track changes and song endings use the same crossfade. Only the boss theme
## loops back to itself.
##
## Volume lives on the buses, never on the voices. The effects slider owns
## both the dry world and the flat UI bus; Reverb returns into SFX. A click
## does not go through the combat path even when both share the same slider.
##
## Tracks are warmed in the background on boot and kept resident for the session
## so transitions between town, combat, relief, market and boss never stall a
## frame. Nothing here touches the display: a headless run keeps every setting,
## every bus and every event testable with no device to play into.

const SfxLibraryScript = preload("res://scripts/audio/sfx_library.gd")
const VoiceLibraryScript = preload("res://scripts/audio/voice_library.gd")
const Perf = preload("res://scripts/perf_probe.gd")

const BUS_MUSIC := "Music"
const BUS_SFX := "SFX"
const BUS_UI := "UI"
const BUS_REVERB := "Reverb"
const BUS_WORLD := "World"
const BUS_AMBIENT := "Ambient"
const DEFAULT_SAVE_PATH := "user://audio_settings.json"
const SAVE_VERSION := 1
const MAIN_TRACK := "main"
const BOSS_TRACK := "boss"
const TRACKS := {
	"main": "res://assets/audio/music/main_theme.ogg",
	"boss": "res://assets/audio/music/boss_theme.ogg",
	"combat_01": "res://assets/audio/music/combat_01.ogg",
	"combat_02": "res://assets/audio/music/combat_02.ogg",
	"combat_03": "res://assets/audio/music/combat_03.ogg",
	"liquid_blade": "res://assets/audio/music/liquid_blade.ogg",
	"iron_and_mist": "res://assets/audio/music/iron_and_mist.ogg",
	"medieval_jungle": "res://assets/audio/music/medieval_jungle.ogg",
	"iron_and_shimmer": "res://assets/audio/music/iron_and_shimmer.ogg",
}
## After a random opener, songs follow playlist order across floors and at song end.
const CHILL_ROTATION: Array[String] = [MAIN_TRACK, "liquid_blade"]
const COMBAT_ROTATION: Array[String] = [
	"combat_01",
	"combat_02",
	"combat_03",
	"iron_and_mist",
	"medieval_jungle",
	"iron_and_shimmer",
]
const FADE_SECONDS := 5.0
const VOICES_3D := 12
const VOICES_2D := 6
## Footfalls have their own pool. A walk in a fight produces two steps a second
## per body, and a footfall must never be the sound that gets cut when a blow
## needs the next voice.
const VOICES_STEP := 6
## Spoken lines have their own pool for the same reason, the other way round: a
## growl or a shout is over a second long, so one line would sit on a combat
## voice for the whole fight and a blow landing under it would be cut instead.
## Four places and four flat lines is a camp of fighters, not a crowd.
const VOICES_VOICE := 4
## The 3D shape a spoken line gets when its row does not ask for another: the
## widest in the mix, because a growl has to carry from the far side of a
## clearing and a shout does not need muffling.
const AMBIENT_TRACKS := {
	"pale_gorge": "res://assets/audio/sfx/ambient/amb_pale_gorge.ogg",
	"drowned_causeway": "res://assets/audio/sfx/ambient/amb_drowned_causeway.ogg",
	"wilderness": "res://assets/audio/sfx/ambient/amb_wilderness.ogg",
	"caves": "res://assets/audio/sfx/ambient/amb_caves.ogg",
	"sanctuary": "res://assets/audio/sfx/ambient/amb_sanctuary.ogg",
	"arena": "res://assets/audio/sfx/ambient/amb_arena.ogg",
	"town": "res://assets/audio/sfx/ambient/amb_town.ogg",
}
## Per-biome spatial acoustics: warmth low-pass, subtle room reverb, seamless
## ambient bed level, and distant 3D spatial environmental one-shot cues.
const BIOME_ACOUSTICS := {
	"pale_gorge": {
		"lowpass": 7800.0, "room": 0.72, "damp": 0.56, "wet": 0.24, "dry": 0.96, "predelay": 24.0,
		"amb_db": -18.5, "env_cues": ["glacier_creak", "chasm_gust", "crystal_shift"],
		"env_gap": [6.0, 12.5],
	},
	"drowned_causeway": {
		"lowpass": 7200.0, "room": 0.64, "damp": 0.64, "wet": 0.22, "dry": 0.96, "predelay": 20.0,
		"amb_db": -18.0, "env_cues": ["tide_lap", "hull_creak", "harbor_chain"],
		"env_gap": [5.5, 11.5],
	},
	"wilderness": {
		"lowpass": 9000.0, "room": 0.34, "damp": 0.80, "wet": 0.10, "dry": 0.99, "predelay": 12.0,
		"amb_db": -20.0, "env_cues": ["timber_creak", "briar_rustle", "wood_call"],
		"env_gap": [6.5, 13.5],
	},
	"caves": {
		"lowpass": 6200.0, "room": 0.82, "damp": 0.50, "wet": 0.30, "dry": 0.94, "predelay": 28.0,
		"amb_db": -19.0, "env_cues": ["cave_drip", "rock_tumble", "cave_moan"],
		"env_gap": [4.8, 10.5],
	},
	"sanctuary": {
		"lowpass": 7400.0, "room": 0.88, "damp": 0.46, "wet": 0.32, "dry": 0.94, "predelay": 32.0,
		"amb_db": -18.0, "env_cues": ["magma_bubble", "obsidian_crack", "sanctuary_toll"],
		"env_gap": [5.5, 11.5],
	},
	"arena": {
		"lowpass": 8400.0, "room": 0.50, "damp": 0.66, "wet": 0.16, "dry": 0.97, "predelay": 16.0,
		"amb_db": -20.5, "env_cues": ["chain_rattle", "pit_draft", "brazier_pop"],
		"env_gap": [6.0, 12.5],
	},
	"town": {
		"lowpass": 10500.0, "room": 0.28, "damp": 0.84, "wet": 0.06, "dry": 1.0, "predelay": 10.0,
		"amb_db": -23.0, "env_cues": [], "env_gap": [10.0, 18.0],
	},
}
const AMBIENT_FADE_SECONDS := 2.4
const LINE_UNIT_SIZE := 6.0
const LINE_MAX_DISTANCE := 48.0
const LINE_CUTOFF := 4600.0
## The 3D shape a voice gets when its event does not ask for another: spatially
## distinct with natural air muffling across distance.
const VOICE_UNIT_SIZE := 5.5
const VOICE_MAX_DISTANCE := 64.0
const VOICE_CUTOFF := 4400.0
const VOICE_FILTER_DB := -18.0
const VOICE_PANNING := 1.18
const VOICE_ATTENUATION := AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
## Two identical one-shots from the same place inside this window are one
## contact reported twice (an attacker and a defender both noticing the blow),
## not two blows.
const DUPLICATE_WINDOW := 0.02

## Where the mix is remembered. A regression points this at its own file, the
## same way the state autoloads do.
var save_path := DEFAULT_SAVE_PATH

var music_volume := 0.8
var sfx_volume := 0.8
var music_muted := false
var sfx_muted := false
## The track this manager wants playing (a key in `TRACKS`, or "" for silence).
## State, not a side effect: it is set even when there is no device.
var music_track := ""
var _combat_floor := -1
var _combat_track := ""
var _chill_floor := -1
var _chill_track := _next_track(CHILL_ROTATION)
## The last one-shot asked for and where, kept for the log and for a headless run
## that has no device to hear it. Never read by the mixer.
var last_event := ""
var last_event_position: Variant = null
## Active spatial acoustics profile ("town", "wilderness", "caves", "sanctuary",
## "drowned_causeway", "pale_gorge", "arena").
var biome_acoustics := "town"

var _beds: Array[AudioStreamPlayer] = []
var _amb_beds: Array[AudioStreamPlayer] = []
var _amb_index := 0
var _amb_streams: Dictionary = {}
var _amb_fade: Tween
var _env_timer := 4.5
var _world_lowpass: AudioEffectLowPassFilter
var _world_reverb: AudioEffectReverb
var _bed_index := 0
## A completed tail no longer owns a bookmark, even while it is fading out.
var _bed_tracks: Array[String] = []
## Per-track bookmarks last for this session, advancing only while a bed plays.
var _track_positions: Dictionary = {}
var _streams: Dictionary = {}
## Tracks whose stream is in memory for the session. The score is a 49 minute
## master - 61 MB in one file - and `load()` on it is a synchronous read that
## froze the frame it happened on (a second or two on a slow disk). It was paid
## every time the party stepped out of the square, because `stop_music` purged the
## stream the bed had let go of and the next `play_music` loaded it again.
## So: asked for once, in the background, the moment the manager is up; kept for
## the session; and a track that is not in yet starts on the frame it lands.
var _resident: Dictionary = {}
## Tracks with a threaded load in flight.
var _loading: Dictionary = {}
var _voices_3d: Array[AudioStreamPlayer3D] = []
var _voices_step: Array[AudioStreamPlayer3D] = []
var _voices_line: Array[AudioStreamPlayer3D] = []
var _voices_2d: Array[AudioStreamPlayer] = []
var _voices_flat_line: Array[AudioStreamPlayer] = []
var _voice_3d := 0
var _voice_step := 0
var _voice_line := 0
var _voice_2d := 0
var _voice_flat_line := 0
var _last_variant: Dictionary = {}
var _recent: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _fade: Tween
var _scene_id := 0
var _closing_device := false


func _ready() -> void:
	# A tutorial card pauses the tree. The beds already run through it, so the
	# manager's own seam and scene watch have to as well - otherwise a card read
	# over the last seconds of the score leaves a non-looping stream stopped.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.seed = 20261028
	# A headless run is not the player's session: it must never read or write the
	# mix a person set on this machine.
	if DisplayServer.get_name() == "headless" and OS.get_cmdline_args().has("--script"):
		save_path = "user://audio_settings_test.json"
	_ensure_buses()
	_bed_index = _idle_bed()
	_build_voices()
	_build_ambient_beds()
	_apply_biome_profile(biome_acoustics, true)
	_load_settings()
	_apply_buses()
	set_process(true)
	# A scene that is already up when the manager comes online still gets its
	# track, without waiting for the next scene change.
	_scene_id = 0
	_sync_scene_music()
	_warm_tracks()
	# Paid before the title can accept input, even on an immediate PLAY. Only
	# the small, finite one-shot catalog belongs here; the scores stay threaded.
	if is_available():
		VoiceLibraryScript.ensure()
		SfxLibraryScript.prepare_bank()


func _process(delta: float) -> void:
	Perf.begin("audio")
	_sync_scene_music()
	_seam_if_due()
	_deliver_tracks()
	_tick_biome_ambience(delta)
	Perf.end()


## Ask for every track now, in the background, so no frame ever pays for a
## sixty-one megabyte read. A headless run has no device: it never asks.
func _warm_tracks() -> void:
	if not is_available():
		return
	for track in TRACKS:
		_request_track(str(track))


## Start a threaded load for one track (once).
func _request_track(track: String) -> void:
	if _resident.has(track) or _loading.has(track) or not TRACKS.has(track):
		return
	if ResourceLoader.load_threaded_request(str(TRACKS[track])) == OK:
		_loading[track] = true


## The frame a track arrives: keep it for the session and, if it is the one the
## manager wants, put it on a bed now - the score simply starts a moment later
## instead of the game stopping while it reads.
func _deliver_tracks() -> void:
	if _loading.is_empty():
		return
	for track in _loading.keys():
		var path := str(TRACKS[track])
		if ResourceLoader.load_threaded_get_status(path) != ResourceLoader.THREAD_LOAD_LOADED:
			continue
		_loading.erase(track)
		var loaded := ResourceLoader.load_threaded_get(path) as AudioStream
		if loaded == null:
			continue
		if loaded is AudioStreamOggVorbis:
			(loaded as AudioStreamOggVorbis).loop = false
		_streams[track] = loaded
		_resident[track] = true
		if music_track == track and _beds[_bed_index].stream != loaded:
			_arm_track(track, FADE_SECONDS)


## AudioServer retires a stopped Ogg playback on the mixer thread, not in
## AudioStreamPlayer.stop(). Keep the tree alive until those references leave
## the mixer, without making an unplugged/stalled device hold the game open.
func finish_playback() -> void:
	_closing_device = true
	set_process(false)
	if _fade != null and _fade.is_valid():
		_fade.kill()
	if _amb_fade != null and _amb_fade.is_valid():
		_amb_fade.kill()
	var draining: Array[WeakRef] = []
	for player in get_children():
		if not (player is AudioStreamPlayer or player is AudioStreamPlayer3D):
			continue
		if player.has_stream_playback():
			draining.append(weakref(player.get_stream_playback()))
		player.stop()
		player.stream = null
	# Finish any outstanding background reads while the resource loader is up.
	for track in _loading:
		ResourceLoader.load_threaded_get(str(TRACKS[track]))
	_loading.clear()
	_streams.clear()
	_resident.clear()
	var deadline := Time.get_ticks_msec() + 400
	while not draining.is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		for i in range(draining.size() - 1, -1, -1):
			if draining[i].get_ref() == null:
				draining.remove_at(i)


## Whether this session can play into a device. Mixer settings and the name of
## the desired track remain available without playback.
func is_available() -> bool:
	return not _closing_device and DisplayServer.get_name() != "headless"


# --- volume and mutes ------------------------------------------------------

func set_music_volume(value: float) -> void:
	music_volume = clampf(value, 0.0, 1.0)
	_apply_buses()
	_save_settings()


func set_sfx_volume(value: float) -> void:
	sfx_volume = clampf(value, 0.0, 1.0)
	_apply_buses()
	_save_settings()


func set_music_muted(muted: bool) -> void:
	music_muted = muted
	_apply_buses()
	_save_settings()


func set_sfx_muted(muted: bool) -> void:
	sfx_muted = muted
	_apply_buses()
	_save_settings()


func toggle_music_muted() -> bool:
	set_music_muted(not music_muted)
	return music_muted


func toggle_sfx_muted() -> bool:
	set_sfx_muted(not sfx_muted)
	return sfx_muted


## The dB a bus is actually set to, after the linear slider value.
func music_db() -> float:
	return linear_to_db(maxf(music_volume, 0.0001))


func sfx_db() -> float:
	return linear_to_db(maxf(sfx_volume, 0.0001))


# --- music -----------------------------------------------------------------

## A scene handoff continues the current chill song instead of replaying the opener.
func track_for_scene(_path: String) -> String:
	return _chill_track


## Whether `track` belongs to the standard fighting rotation.
func is_combat_track(track: String) -> bool:
	return track in COMBAT_ROTATION


## Draw once when a rotation starts; subsequent requests advance in order.
func _next_track(rotation: Array[String], previous: String = "") -> String:
	if previous.is_empty():
		return rotation.pick_random()
	return rotation[(rotation.find(previous) + 1) % rotation.size()]


## Advance once per new fighting floor, not once per world tick.
func combat_track_for_floor(floor_key: int = -1) -> String:
	if floor_key < 0 or floor_key != _combat_floor or _combat_track.is_empty():
		_combat_floor = floor_key
		_combat_track = _next_track(COMBAT_ROTATION, _combat_track)
	return _combat_track


## Play the fighting rotation track for `floor_key` and return the chosen id.
func play_combat_music(floor_key: int = -1, fade: float = FADE_SECONDS) -> String:
	var track := combat_track_for_floor(floor_key)
	play_music(track, fade)
	return track


## Clear floor-locked combat selection between runs so a fresh run starts clean.
func reset_combat_rotation() -> void:
	if _combat_track.is_empty():
		return
	_combat_floor = -1
	_combat_track = ""


## Town continues the chill song. Successive relief and shop floors rotate it.
func play_chill_music(floor_key: int = -1) -> void:
	if floor_key != _chill_floor:
		if floor_key >= 0 and _chill_floor >= 0:
			_chill_track = _next_track(CHILL_ROTATION, _chill_track)
		_chill_floor = floor_key
	play_music(_chill_track)


## Resume a track, crossfading from whatever bed is up. Idempotent: asking for
## the track that is already playing is a no-op, so a scene can call it freely.
## A track still loading arms itself the frame it lands (`_deliver_tracks`).
func play_music(track: String, fade: float = FADE_SECONDS) -> void:
	if not TRACKS.has(track):
		return
	if music_track == track:
		return
	music_track = track
	_note("music", {"track": track, "available": is_available()})
	if not is_available():
		return
	if not _resident.has(track) and not _streams.has(track):
		_request_track(track)
		return
	_arm_track(track, fade)


## Reuse a track still fading out, or resume its bookmark on the other bed.
func _arm_track(track: String, fade: float) -> void:
	if not is_available() or not TRACKS.has(track):
		return
	_bed_index = _bed_tracks.find(track)
	if _bed_index < 0:
		_bed_index = _idle_bed()
	var to := _beds[_bed_index]
	if not to.playing:
		_remember_bed(_bed_index)
		to.stream = _stream_for(track)
		to.volume_linear = 0.0
		to.play(float(_track_positions.get(track, 0.0)))
		_bed_tracks[_bed_index] = track
	_fade_to(to, fade)


## Sine in and cosine out on linear gain keep both songs audible at halfway.
## A straight dB ramp would put both songs near silence there.
func _fade_to(target: AudioStreamPlayer, fade: float) -> void:
	if _fade != null and _fade.is_valid():
		_fade.kill()
	if _amb_fade != null and _amb_fade.is_valid():
		_amb_fade.kill()
	var seconds := clampf(fade, 0.05, 8.0)
	_fade = create_tween().set_parallel().set_trans(Tween.TRANS_SINE)
	_fade.set_ignore_time_scale(true)
	for bed in _beds:
		if bed == target:
			_fade.tween_property(bed, "volume_linear", 1.0, seconds).set_ease(Tween.EASE_OUT)
		elif bed.playing:
			_fade.tween_property(bed, "volume_linear", 0.0, seconds).set_ease(Tween.EASE_IN)
	_fade.chain().tween_callback(_retire_others.bind(target))


## Carry the current chill song across the title-to-world handoff.
func start_run_music() -> void:
	play_chill_music()


## Whether the soundtrack's managed seam is due for a bed at `position` on a
## `length`-second stream. Pure, so the headless regression can prove the window
## without a device.
func seam_due(position: float, length: float) -> bool:
	if length <= FADE_SECONDS * 2.0:
		return false
	return position >= length - FADE_SECONDS


## A stalled frame can miss the whole fade window. A stopped live bed still
## advances the queue; a deliberate stop already cleared `music_track`.
func _seam_if_due() -> void:
	if not is_available() or music_track.is_empty():
		return
	var live := _beds[_bed_index]
	if _bed_tracks[_bed_index] != music_track or live.stream == null:
		return
	if live.playing and not seam_due(live.get_playback_position(), live.stream.get_length()):
		return
	_seam()


func _seam() -> void:
	var finished := _bed_tracks[_bed_index]
	if is_combat_track(finished):
		_combat_track = _next_track(COMBAT_ROTATION, finished)
		music_track = _combat_track
	elif finished in CHILL_ROTATION:
		_chill_track = _next_track(CHILL_ROTATION, finished)
		music_track = _chill_track
	# The tail can still be audible, but neither a rapid switch nor its later
	# retirement should restore the last seconds of a completed song.
	_track_positions.erase(finished)
	_bed_tracks[_bed_index] = ""
	_arm_track(music_track, FADE_SECONDS)
	_note("music", {"track": music_track, "seam": true})


func stop_music(fade: float = FADE_SECONDS) -> void:
	music_track = ""
	_note("music", {"track": "", "available": is_available()})
	if is_available():
		_fade_to(null, fade)


## The bed this manager is actually playing into ("" when silent). Tests and the
## settings panel read it to say what is up without asking the mixer.
func playing_track() -> String:
	if not is_available():
		return music_track
	return music_track if _beds[_bed_index].playing else ""


# --- one-shots -------------------------------------------------------------

## Play one event from `SfxLibrary`. `at` places it in the world; without it the
## take is played flat, which is right for anything on the player's own body.
func play_event(event: String, at: Variant = null) -> void:
	if not SfxLibraryScript.has(event):
		return
	if event == "ui_click":
		at = null # Even a generic play_event call must not take a combat voice.
	last_event = event
	last_event_position = at
	if not is_available():
		return
	var row := SfxLibraryScript.entry(event)
	var key := event
	if at is Vector3:
		var point: Vector3 = at
		key = "%s@%.1f,%.1f,%.1f" % [event, point.x, point.y, point.z]
	var now := Time.get_ticks_msec() / 1000.0
	if _recent.has(key) and now - float(_recent[key]) < DUPLICATE_WINDOW:
		return
	_recent[key] = now
	if _recent.size() > 96:
		_prune_recent(now)
	var stream := SfxLibraryScript.stream(event, _variant_for(event, int(row.get("count", 1))))
	if stream == null:
		return
	var spread: Array = row.get("pitch", [1.0, 1.0])
	var pitch := _rng.randf_range(float(spread[0]), float(spread[1]))
	var level := float(row.get("db", 0.0))
	# Reset the bus on every play: 3D world events without an explicit bus route
	# through `World` (biome spatial reverb + gentle air-warmth filter -> SFX),
	# while flat 2D & UI events stay crisp on their own buses.
	var has_explicit_bus := row.has("bus")
	var bus_name := str(row.get("bus", BUS_WORLD if at is Vector3 else BUS_SFX))
	var pool := str(row.get("pool", "world"))
	if at is Vector3:
		var voice: AudioStreamPlayer3D
		if pool == "step":
			voice = _voices_step[_voice_step]
			_voice_step = (_voice_step + 1) % _voices_step.size()
		elif pool == "voice":
			voice = _voices_line[_voice_line]
			_voice_line = (_voice_line + 1) % _voices_line.size()
		else:
			voice = _voices_3d[_voice_3d]
			_voice_3d = (_voice_3d + 1) % _voices_3d.size()
		voice.global_position = at
		voice.bus = bus_name if has_explicit_bus else BUS_WORLD
		voice.volume_db = level + _rng.randf_range(-0.9, 0.9)
		voice.pitch_scale = pitch
		voice.stream = stream
		_shape(voice, row)
		voice.play()
		return
	var flat := _voices_2d[_voice_2d] if pool != "voice" else _voices_flat_line[_voice_flat_line]
	if pool == "voice":
		_voice_flat_line = (_voice_flat_line + 1) % _voices_flat_line.size()
	else:
		_voice_2d = (_voice_2d + 1) % _voices_2d.size()
	flat.bus = bus_name
	flat.volume_db = level
	flat.pitch_scale = pitch
	flat.stream = stream
	flat.play()


# --- internals -------------------------------------------------------------

func _ensure_buses() -> void:
	for bus_name in [BUS_MUSIC, BUS_SFX, BUS_UI, BUS_REVERB, BUS_WORLD, BUS_AMBIENT]:
		if AudioServer.get_bus_index(bus_name) >= 0:
			continue
		var index := AudioServer.bus_count
		AudioServer.add_bus(index)
		AudioServer.set_bus_name(index, bus_name)
		AudioServer.set_bus_send(index, "Master")
	# The reverb bus returns *into* the effects bus rather than into Master: its
	# tail then passes through the SFX slider like everything else, and muting
	# the effects mutes the reverb with them.
	var reverb_bus := AudioServer.get_bus_index(BUS_REVERB)
	if reverb_bus >= 0:
		AudioServer.set_bus_send(reverb_bus, BUS_SFX)
		if AudioServer.get_bus_effect_count(reverb_bus) == 0:
			AudioServer.add_bus_effect(reverb_bus, _make_reverb())
	# World spatial bus: gentle biome-tailored air absorption + canyon/cavern reverb,
	# returning into SFX so the effects slider and mute button own everything.
	var world_bus := AudioServer.get_bus_index(BUS_WORLD)
	if world_bus >= 0:
		AudioServer.set_bus_send(world_bus, BUS_SFX)
		if AudioServer.get_bus_effect_count(world_bus) == 0:
			_world_lowpass = AudioEffectLowPassFilter.new()
			_world_lowpass.cutoff_hz = 9500.0
			_world_lowpass.resonance = 0.5
			_world_reverb = AudioEffectReverb.new()
			_world_reverb.room_size = 0.34
			_world_reverb.damping = 0.78
			_world_reverb.spread = 0.85
			_world_reverb.dry = 0.98
			_world_reverb.wet = 0.08
			_world_reverb.predelay_msec = 14.0
			AudioServer.add_bus_effect(world_bus, _world_lowpass)
			AudioServer.add_bus_effect(world_bus, _world_reverb)
		else:
			if AudioServer.get_bus_effect_count(world_bus) >= 1 and AudioServer.get_bus_effect(world_bus, 0) is AudioEffectLowPassFilter:
				_world_lowpass = AudioServer.get_bus_effect(world_bus, 0) as AudioEffectLowPassFilter
			if AudioServer.get_bus_effect_count(world_bus) >= 2 and AudioServer.get_bus_effect(world_bus, 1) is AudioEffectReverb:
				_world_reverb = AudioServer.get_bus_effect(world_bus, 1) as AudioEffectReverb
	var amb_bus := AudioServer.get_bus_index(BUS_AMBIENT)
	if amb_bus >= 0:
		AudioServer.set_bus_send(amb_bus, BUS_SFX)


## Switch biome spatial acoustics (reverb, air warmth, looping ambient bed, and
## 3D environmental one-shots). Idempotent so scenes can call it every tick.
func set_biome_acoustics(biome_id: String) -> void:
	var key := biome_id if BIOME_ACOUSTICS.has(biome_id) else "town"
	if biome_acoustics == key:
		return
	biome_acoustics = key
	_apply_biome_profile(key, false)


func _apply_biome_profile(key: String, immediate: bool) -> void:
	var cfg: Dictionary = BIOME_ACOUSTICS.get(key, BIOME_ACOUSTICS["town"])
	if _world_lowpass != null:
		_world_lowpass.cutoff_hz = float(cfg.get("lowpass", 9500.0))
	if _world_reverb != null:
		_world_reverb.room_size = float(cfg.get("room", 0.34))
		_world_reverb.damping = float(cfg.get("damp", 0.78))
		_world_reverb.wet = float(cfg.get("wet", 0.10))
		_world_reverb.dry = float(cfg.get("dry", 0.98))
		_world_reverb.predelay_msec = float(cfg.get("predelay", 14.0))
	var gap: Array = cfg.get("env_gap", [6.0, 12.0])
	_env_timer = _rng.randf_range(float(gap[0]) * 0.45, float(gap[1]) * 0.75)
	if not is_available() or _amb_beds.is_empty():
		return
	_crossfade_ambient(key, float(cfg.get("amb_db", -20.0)), 0.05 if immediate else AMBIENT_FADE_SECONDS)


func _build_ambient_beds() -> void:
	if not _amb_beds.is_empty():
		return
	for i in 2:
		var bed := AudioStreamPlayer.new()
		bed.name = "AmbientBed%d" % i
		bed.bus = BUS_AMBIENT
		bed.volume_linear = 0.0
		bed.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(bed)
		_amb_beds.append(bed)


func _ambient_stream_for(key: String) -> AudioStream:
	if _amb_streams.has(key):
		return _amb_streams[key] as AudioStream
	var path := str(AMBIENT_TRACKS.get(key, ""))
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	var loaded := load(path) as AudioStream
	if loaded is AudioStreamOggVorbis:
		(loaded as AudioStreamOggVorbis).loop = true
	_amb_streams[key] = loaded
	return loaded


func _crossfade_ambient(key: String, target_db: float, fade_s: float) -> void:
	var stream := _ambient_stream_for(key)
	var next_idx := (_amb_index + 1) % _amb_beds.size()
	var incoming := _amb_beds[next_idx]
	var outgoing := _amb_beds[_amb_index]
	if stream != null:
		incoming.stream = stream
		incoming.volume_linear = 0.0
		incoming.play(_rng.randf_range(0.0, 4.0))
	_amb_index = next_idx
	if _amb_fade != null and _amb_fade.is_valid():
		_amb_fade.kill()
	var target_lin := db_to_linear(target_db) if stream != null else 0.0
	_amb_fade = create_tween().set_parallel().set_trans(Tween.TRANS_SINE)
	_amb_fade.set_ignore_time_scale(true)
	if stream != null:
		_amb_fade.tween_property(incoming, "volume_linear", target_lin, maxf(0.05, fade_s)).set_ease(Tween.EASE_OUT)
	if outgoing.playing:
		_amb_fade.tween_property(outgoing, "volume_linear", 0.0, maxf(0.05, fade_s)).set_ease(Tween.EASE_IN)
		_amb_fade.chain().tween_callback(outgoing.stop)


func _tick_biome_ambience(delta: float) -> void:
	if not is_available() or delta <= 0.0:
		return
	var cfg: Dictionary = BIOME_ACOUSTICS.get(biome_acoustics, {})
	var cues: Array = cfg.get("env_cues", [])
	if cues.is_empty():
		return
	_env_timer -= delta
	if _env_timer > 0.0:
		return
	var gap: Array = cfg.get("env_gap", [6.0, 12.5])
	_env_timer = _rng.randf_range(float(gap[0]), float(gap[1]))
	var vp := get_viewport()
	var cam := vp.get_camera_3d() if vp != null else null
	if cam == null or not is_instance_valid(cam):
		return
	var cue := str(cues[_rng.randi_range(0, cues.size() - 1)])
	var angle := _rng.randf_range(0.0, TAU)
	var dist := _rng.randf_range(13.0, 26.0)
	var at := cam.global_position + Vector3(cos(angle) * dist, _rng.randf_range(0.8, 5.5), sin(angle) * dist)
	play_event(cue, at)


## A short, dark tail for the menu door, mostly dry to preserve its attack.
func _make_reverb() -> AudioEffectReverb:
	var reverb := AudioEffectReverb.new()
	reverb.room_size = 0.58
	reverb.damping = 0.62
	reverb.spread = 0.7
	reverb.dry = 0.92
	reverb.wet = 0.34
	reverb.predelay_msec = 18.0
	return reverb


## Normally two beds suffice. A third cue during a crossfade must not steal
## either audible bed; reuse the extra player once its song fades out.
func _idle_bed() -> int:
	for index in _beds.size():
		if not _beds[index].playing:
			return index
	var bed := AudioStreamPlayer.new()
	bed.name = "MusicBed%d" % _beds.size()
	bed.bus = BUS_MUSIC
	bed.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(bed)
	_beds.append(bed)
	_bed_tracks.append("")
	return _beds.size() - 1


func _build_voices() -> void:
	for index in VOICES_3D:
		var voice := AudioStreamPlayer3D.new()
		voice.name = "Voice3D%d" % index
		voice.bus = BUS_SFX
		voice.unit_size = VOICE_UNIT_SIZE
		voice.max_db = 3.0
		voice.max_distance = VOICE_MAX_DISTANCE
		voice.attenuation_filter_cutoff_hz = VOICE_CUTOFF
		voice.panning_strength = 1.0
		add_child(voice)
		_voices_3d.append(voice)
	for index in VOICES_STEP:
		var step := AudioStreamPlayer3D.new()
		step.name = "VoiceStep%d" % index
		step.bus = BUS_SFX
		# Feet are close-range: a smaller unit size and no far field at all.
		step.unit_size = 4.0
		step.max_db = 0.0
		step.max_distance = 34.0
		step.attenuation_filter_cutoff_hz = 6000.0
		step.panning_strength = 1.0
		add_child(step)
		_voices_step.append(step)
	# Spoken lines: the widest shape in the mix, because a growl has to carry
	# from the far side of a clearing and a shout does not need muffling.
	for index in VOICES_VOICE:
		var line := AudioStreamPlayer3D.new()
		line.name = "VoiceLine%d" % index
		line.bus = BUS_SFX
		line.unit_size = LINE_UNIT_SIZE
		line.max_db = 3.0
		line.max_distance = LINE_MAX_DISTANCE
		line.attenuation_filter_cutoff_hz = LINE_CUTOFF
		line.panning_strength = 1.0
		add_child(line)
		_voices_line.append(line)
		var flat_line := AudioStreamPlayer.new()
		flat_line.name = "VoiceFlatLine%d" % index
		flat_line.bus = BUS_SFX
		add_child(flat_line)
		_voices_flat_line.append(flat_line)
	for index in VOICES_2D:
		var flat := AudioStreamPlayer.new()
		flat.name = "Voice2D%d" % index
		flat.bus = BUS_SFX
		add_child(flat)
		_voices_2d.append(flat)


func _sync_scene_music() -> void:
	var tree := get_tree()
	if tree == null:
		return
	var scene := tree.current_scene
	if scene == null:
		return
	var id := scene.get_instance_id()
	if id == _scene_id:
		return
	_scene_id = id
	var path := scene.scene_file_path
	if path.is_empty():
		return
	play_music(track_for_scene(path))



func _stream_for(track: String) -> AudioStream:
	if _streams.has(track):
		return _streams[track]
	var loaded := load(str(TRACKS[track])) as AudioStream
	if loaded is AudioStreamOggVorbis:
		# Every track uses the managed crossfade seam (`_seam_if_due`) instead
		# of a hard Ogg loop boundary.
		(loaded as AudioStreamOggVorbis).loop = false
	_streams[track] = loaded
	return loaded


## Only interrupted songs resume; a completed tail has no track id here.
func _remember_bed(index: int) -> void:
	var track := _bed_tracks[index]
	if track.is_empty():
		return
	var bed := _beds[index]
	var position := bed.get_playback_position() if bed.playing else 0.0
	_track_positions[track] = fposmod(position, bed.stream.get_length())


## Bookmark the last audible position, then stop the silent players.
func _retire_others(target: AudioStreamPlayer) -> void:
	for index in _beds.size():
		var bed := _beds[index]
		if bed == target or bed.stream == null:
			continue
		_remember_bed(index)
		bed.stop()
		bed.stream = null
		_bed_tracks[index] = ""
	_purge_streams()


## Every stream a live bed still holds stays; everything else is memory the game
## does not need until the next track.
func _purge_streams() -> void:
	for track in _streams.keys():
		# A warmed track is kept for the session: dropping it would put the
		# sixty-one megabyte read back on the frame the party leaves the square.
		if _resident.has(track):
			continue
		var held := false
		for bed in _beds:
			if bed.playing and bed.stream == _streams[track]:
				held = true
				break
		if not held:
			_streams.erase(track)


## Per-event 3D shape. The same pool serves the local player's boots (close, full
## range) and another body's (small, dull, gone by ten metres), so every entry
## that overrides one of these must be able to override all four. A spoken line
## defaults to the line shape rather than the world one.
func _shape(voice: AudioStreamPlayer3D, row: Dictionary) -> void:
	var line := str(row.get("pool", "world")) == "voice"
	voice.unit_size = float(row.get("unit_size", LINE_UNIT_SIZE if line else VOICE_UNIT_SIZE))
	voice.max_distance = float(row.get("max_distance", LINE_MAX_DISTANCE if line else VOICE_MAX_DISTANCE))
	voice.attenuation_filter_cutoff_hz = float(row.get("cutoff", LINE_CUTOFF if line else VOICE_CUTOFF))
	voice.attenuation_filter_db = float(row.get("filter_db", VOICE_FILTER_DB))
	voice.panning_strength = float(row.get("pan", VOICE_PANNING))
	voice.attenuation_model = int(row.get("attenuation", VOICE_ATTENUATION))


func _variant_for(event: String, count: int) -> int:
	if count <= 1:
		return 0
	var index := _rng.randi_range(0, count - 1)
	if index == int(_last_variant.get(event, -1)):
		# Never the same take twice running: a repeated hit reads as a loop.
		index = (index + 1 + _rng.randi_range(0, count - 2)) % count
	_last_variant[event] = index
	return index


func _prune_recent(now: float) -> void:
	for key in _recent.keys():
		if now - float(_recent[key]) > 1.0:
			_recent.erase(key)


func _apply_buses() -> void:
	_set_bus(BUS_MUSIC, music_volume, music_muted)
	_set_bus(BUS_SFX, sfx_volume, sfx_muted)
	_set_bus(BUS_UI, sfx_volume, sfx_muted)


func _set_bus(bus_name: String, volume: float, muted: bool) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index < 0:
		return
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(volume, 0.0001)))
	AudioServer.set_bus_mute(index, muted)


func _load_settings() -> void:
	if not FileAccess.file_exists(save_path):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(save_path))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("Ignoring unreadable audio settings at %s" % save_path)
		return
	var data: Dictionary = parsed
	music_volume = clampf(float(data.get("music_volume", music_volume)), 0.0, 1.0)
	sfx_volume = clampf(float(data.get("sfx_volume", sfx_volume)), 0.0, 1.0)
	music_muted = bool(data.get("music_muted", music_muted))
	sfx_muted = bool(data.get("sfx_muted", sfx_muted))


func _save_settings() -> void:
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		push_warning("Could not write audio settings to %s" % save_path)
		return
	file.store_string(JSON.stringify({
		"version": SAVE_VERSION,
		"music_volume": music_volume,
		"sfx_volume": sfx_volume,
		"music_muted": music_muted,
		"sfx_muted": sfx_muted,
	}))
	file.close()


func _note(message: String, data: Dictionary = {}) -> void:
	var log := get_node_or_null("/root/Log")
	if log != null:
		log.event("audio", message, data)
