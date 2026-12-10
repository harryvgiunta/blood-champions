extends "spell_rehearsal.gd"
## Real-time counterpart of the screenshot rehearsal. The launcher copies both
## scripts beside one another so even an older imported game/PCK gets this take.
## Adapted from pacing-proof/first_cast.gd: a post-draw anchor *before* the press,
## not a timer that starts after the attack already built the gather.

const IDLE_TICKS := 150
const TAIL_TICKS := 60 # a full second after BOTH last wound and end of cast
const Entry = preload("replay_entry.gd")
const TIMEOUT_TICKS := 480
var skill := ""
var contact := false
var game
var entry_us := 0
var entry_draws := 0
var diagnose := false
var physics_at := 0
var idle_at := 0
var render_at := 0
var cue_start := 0
var cue_us := 0

func _initialize() -> void:
	# Don't install the rehearsal's capture hooks or Movie Maker clock.
	diagnose = OS.get_environment("BC_CAST_PHASES") == "1"
	if diagnose:
		physics_frame.connect(func():
			if physics_at == 0: physics_at = Time.get_ticks_usec())
		process_frame.connect(func(): idle_at = Time.get_ticks_usec())
		RenderingServer.frame_pre_draw.connect(func(): render_at = Time.get_ticks_usec())
	call_deferred("_run")

func _run() -> void:
	var sandbox := OS.get_environment("BC_CAST_PROFILE").replace("\\", "/").simplify_path()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").simplify_path()
	skill = OS.get_environment("BC_CAST_ID")
	if DisplayServer.get_name() == "headless" or sandbox.is_empty() or not user_dir.to_lower().begins_with(sandbox.to_lower() + "/"):
		push_error("Use tools/cast_hitch.py with a rendered window and isolated profile")
		quit(2)
		return
	root.get_node("PerfOverlay").set_open(false)
	root.get_node("PerfOverlay").set_process_input(false)
	root.get_node("PlayerState").save_path = sandbox.path_join("purse.json")
	root.get_node("Warband").save_path = sandbox.path_join("band.json")
	root.get_node("Roguelite").save_path = sandbox.path_join("run.json")
	# Open the actual player-facing door. Forcing the title out of the tree here
	# would bypass its loading contract (and charge the cast for a discarded load).
	var title_draws := OS.get_environment("BC_CAST_TITLE_DRAWS").to_int()
	var entry := await Entry.play(self, title_draws)
	if entry.is_empty():
		push_error("Play did not deliver a seated player")
		quit(1)
		return
	game = entry.world
	entry_us = entry.usec
	entry_draws = entry.draws
	var definition := Rules.by_id(skill)
	if definition.is_empty():
		push_error("Unknown skill: " + skill)
		quit(2)
		return
	_build_lane(definition)
	for i in 24:
		await physics_frame
	var actor := take.caster
	if not Rules.fits_rig(definition, actor.rig) or not actor.is_on_floor() or not take.other.is_on_floor() or root.get_camera_3d() != orbit.camera:
		push_error("Missing eligible kit, grounded actor/partner, or shoulder camera: " + skill)
		await _finish(1)
		return
	var idle := await _idle_reference()
	var casts := []
	for attempt in 2:
		# The same actors, caches and receiver; repeat only after the real action ends.
		var deadline := Time.get_ticks_msec() + 30000
		while actor.ability.active and Time.get_ticks_msec() < deadline:
			await physics_frame
		if actor.rig.weapon == "bow" and not await _draw_shot(actor):
			push_error("Could not reach full draw before timed release")
			await _finish(1)
			return
		take.other.health = take.other.max_health
		casts.append(await _measure_cast(definition))
		if not error.is_empty():
			push_error("%s cast %d: %s" % [skill, attempt + 1, error])
			await _finish(1)
			return
	var report := {"skill": skill, "weapon": actor.rig.held_main_id, "seed": SEED,
		"title_draws": title_draws, "play_to_world_us": entry_us, "play_to_world_draws": entry_draws,
		"tail_ticks": TAIL_TICKS, "idle_intervals_us": Array(idle),
		"casts": casts, "engine": Engine.get_version_info().string, "cpu": OS.get_processor_name(),
		"gpu": RenderingServer.get_video_adapter_name(), "renderer": RenderingServer.get_current_rendering_method(),
		"display": DisplayServer.get_name(), "size": [root.size.x, root.size.y], "max_fps": Engine.max_fps,
		"vsync": DisplayServer.window_get_vsync_mode(), "physics_hz": Engine.physics_ticks_per_second}
	# One result, after the final tail boundary; no formatting or I/O while scoring.
	print("CAST_HITCH_JSON ", JSON.stringify(report))
	root.get_node("GameFlow").leave_warband()
	await _finish(0)

func _build_lane(definition: Dictionary) -> void:
	seed(SEED)
	game.add_child(world) # The live game owns the session, blood field and renderer.
	world.add_child(stage)
	stage.build("arena", SEED, 0)
	game.town.hide() # Same presentation switch as the actual town -> island portal.
	stage.apply_lighting(game.atmosphere)
	world.add_child(orbit)
	world.add_child(side_eye) # base fixture owns its lifetime
	take = Take.new()
	take.process_physics_priority = -10
	take.pack = root.get_node("Warband")
	take.orbit = orbit
	world.add_child(take)
	# Place a damageable target in the lane before the Pit pier. A ray also
	# engraves the masonry beyond it; a fireball hits the partner, not a fake wall.
	var start := stage.floor_point(Vector2(0, -15.0))
	take.caster = _spawn(start, 0)
	var actor := take.caster
	var main := str(definition.item)
	var off := ""
	if Rules.type_of(definition) == Rules.TYPE_SHIELD:
		off = main
		main = "sword_arming"
	actor.rig.apply_loadout(State.build_loadout(main, off, ARMOUR))
	Attack.prepare(actor, skill, main)
	_watch_ability(actor.ability)
	actor.rig.global_rotation.y = 0.0
	var distance := 1.15 if Rules.is_melee(definition) else 8.0
	take.other = _spawn(start + Vector3.FORWARD * distance, 1)
	take.other.rig.apply_loadout(State.build_loadout("sword_arming", "", OTHER_ARMOUR))
	take.other.rig.global_rotation.y = PI
	Body.god_mode = false
	take.other.max_health = 250.0 # survive the entire channel; normal damage/FX still apply
	take.other.health = take.other.max_health
	take.aim = take.other.get_aim_position()
	receiver = Receiver.new()
	take.add_child(receiver)
	receiver.setup(take, null)
	if diagnose:
		actor.ability.cue.connect(func(_id, _cue, _index): cue_start = Time.get_ticks_usec())
	receiver.bind_body(actor)
	if diagnose:
		actor.ability.cue.connect(func(_id, _cue, _index): cue_us += Time.get_ticks_usec() - cue_start)
	receiver.child_entered_tree.connect(_on_missile)
	actor.ability.cue.connect(_on_cue)
	orbit.yaw = 0.0
	orbit.pitch = 0.10
	orbit.follow(actor, true)
	orbit.camera.make_current()

func _idle_reference() -> PackedInt64Array:
	var frames := PackedInt64Array()
	await RenderingServer.frame_post_draw
	var last := Time.get_ticks_usec()
	var start := Engine.get_physics_frames()
	while Engine.get_physics_frames() - start < IDLE_TICKS:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		frames.append(now - last)
		last = now
	return frames

func _on_contact(unit: bool, point: Vector3) -> void:
	if unit and not contact:
		contact = true
		_event("partner_contact", {"position": [point.x, point.y, point.z]})

func _measure_cast(definition: Dictionary) -> Dictionary:
	var actor := take.caster
	var old_health := take.other.health
	var initial_health := old_health
	var kind := str(definition.effect.kind)
	var bow := Rules.type_of(definition) == Rules.TYPE_BOW
	var missile := kind == "projectile" or bow
	var frames := PackedInt64Array()
	var phases := PackedStringArray()
	var segments: Array = []
	var wounds := 0
	var end_tick := -1
	var last_wound := -1
	var release_seen := false
	var saw_flight := false
	var saw_beam := false
	var finished := false
	first_born = -1
	flight = null
	contact = false
	frame_no = 0 # cue events use the index of the interval in progress
	row = {"id": skill, "events": []}
	seed(SEED)
	await RenderingServer.frame_post_draw
	var anchor := Time.get_ticks_usec()
	var last := anchor
	physics_at = 0
	cue_us = 0
	await process_frame
	at_press = Engine.get_physics_frames()
	var press := Time.get_ticks_usec()
	var accepted := Attack.perform(actor, skill)
	var returned := Time.get_ticks_usec()
	if not accepted or not is_instance_valid(observed_runner) or observed_runner.active_id != skill:
		error = "Combat action did not perform " + skill
		return {}
	while true:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		frames.append(now - last)
		if diagnose:
			segments.append({"before_work": (physics_at if physics_at > 0 else idle_at) - last,
				"physics": idle_at - physics_at if physics_at > 0 else 0, "idle": render_at - idle_at,
				"draw": now - render_at, "cue_call": cue_us})
			physics_at = 0
			cue_us = 0
		last = now
		var tick := Engine.get_physics_frames() - at_press
		var phase := "windup"
		if first_born >= 0:
			if kind == "beam":
				saw_beam = saw_beam or (is_instance_valid(flight) and (flight as Ray).beam_length > 0.0)
				phase = "channel"
			else:
				saw_flight = saw_flight or (is_instance_valid(flight) and flight.get("flying") == true)
				phase = "flight"
		if wounds > 0 and kind != "beam": phase = "recovery"
		if (not is_instance_valid(observed_runner) or not observed_runner.active) and end_tick < 0: end_tick = tick
		if end_tick >= 0 and wounds > 0: phase = "tail"
		if first_born >= 0 and not release_seen:
			release_seen = true
			phase = "release/" + phase
		if take.other.health < old_health:
			wounds += 1
			last_wound = tick
			phase = "impact/" + phase
			_event("wound", {"health": take.other.health})
		old_health = take.other.health
		if frame_no == 0: phase = "activation/" + phase
		phases.append(phase)
		frame_no += 1
		if end_tick >= 0 and last_wound >= 0 and tick >= maxi(end_tick, last_wound) + TAIL_TICKS:
			finished = true
			break
		if tick >= TIMEOUT_TICKS: break
	if not finished or row.get("cue_count", 0) != definition.cues.size() or wounds == 0 or not take.other.alive or take.other.downed:
		error = "Missing cue, surviving wound, completed cast or tail: %s" % str(row)
	elif missile and (not saw_flight or not contact):
		error = "No drawn flight and authoritative body impact: %s" % str(row)
	elif kind == "beam" and (not saw_beam or wounds < 2):
		error = "No drawn held ray with repeated wound ticks: %s" % str(row)
	row.merge({"draw_intervals_us": Array(frames), "phases": Array(phases), "press_after_anchor_us": press-anchor,
		"press_call_us": returned-press, "damage": initial_health-take.other.health, "wound_frames": wounds,
		"end_tick": end_tick, "last_wound_tick": last_wound, "tail_end_tick": Engine.get_physics_frames()-at_press})
	if diagnose: row["segments_us"] = segments
	return row
