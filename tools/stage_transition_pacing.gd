extends SceneTree
## Real-display companion to stage_transition_pacing_regression.gd. Only boot
## and paying/clearing the last chest are outside the measured route. No fake
## clock, waiting for draws, reducing the crowd or stopping field relics.
## Godot --path . --windowed --resolution 1280x800 --disable-vsync --max-fps 0
##   --script res://tools/stage_transition_pacing.gd -- --no-mouse-capture

const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const Perf = preload("res://scripts/perf_probe.gd")
const WARM_TICKS := 150
const SEED := 982451653
# Seeded replay: opening Forest, two fresh Forest floors, a paid Blood Pit
# contract, then the Forest boss's single Cave transition.
const RUN_SEED := 567321788
const READY_TIMEOUT_US := 30_000_000
var game
var director: RunDirector
var hero: CharacterBody3D
var home := Vector3.ZERO
var failures := 0
var started := -1
var marks: Array = []
var trace := false
var born := PackedStringArray()
var drawing := 0
var drawn := 0

func _born(node: Node) -> void:
	if started < 0 or born.size() >= 24 or not node is GeometryInstance3D: return
	var paint: Material = node.material_override
	var tag := str(node.name)
	if paint is ShaderMaterial and paint.shader != null:
		tag += ":" + paint.shader.resource_path.get_file()
	born.append(tag)

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		push_error(why)

func _mark(label: String) -> void:
	if started >= 0:
		marks.append([label, Time.get_ticks_usec() - started])

func _run() -> void:
	trace = OS.get_environment("BC_FRAME_SCOPES") == "1"
	if trace:
		node_added.connect(_born)
		RenderingServer.frame_pre_draw.connect(func(): drawing = Time.get_ticks_usec())
		RenderingServer.frame_post_draw.connect(func(): drawn = Time.get_ticks_usec())
	if DisplayServer.get_name() == "headless":
		push_error("Use a display for gate/wipe frame times; use the room regression for headless CPU attribution")
		quit(2)
		return
	for service in ["PlayerState", "Warband", "Roguelite"]:
		root.get_node(service).save_path = "user://stage_transition_%s.save" % service
	root.get_node("PlayerState").reset(false)
	root.get_node("Warband").reset_state()
	root.get_node("Roguelite").reset(false)
	var flow = root.get_node("GameFlow")
	var via_play := "--via-play" in OS.get_cmdline_user_args()
	flow.active = via_play
	flow.world_start = "town"
	Body.god_mode = true
	seed(SEED)
	if via_play:
		var profile := OS.get_environment("BC_GATE_PROFILE").replace("\\", "/").simplify_path()
		if profile.is_empty() or not OS.get_user_data_dir().replace("\\", "/").to_lower().begins_with(profile.to_lower() + "/"):
			push_error("Use python tools/benchmark.py --gates --output PATH (requires an isolated profile)")
			quit(2)
			return
		var entry := await preload("replay_entry.gd").play(self)
		if entry.is_empty():
			push_error("Play did not seat a visible world")
			quit(2)
			return
		game = entry.world
	else:
		game = load("res://scenes/warband_world.tscn").instantiate()
		root.add_child(game)
		current_scene = game
	director = game.roguelite
	hero = game.controller.active_body(1)
	if not is_instance_valid(hero) or root.get_camera_3d() == null:
		push_error("Missing seated hero/camera")
		quit(2)
		return
	game.child_entered_tree.connect(func(n: Node) -> void:
		if n is RogueliteStage:
			_mark("stage attached to live world")
		elif n.name.begins_with("Rogue") and n.has_method("apply_snapshot"):
			_mark("actor attached: " + str(n.name)))
	game.town.visibility_changed.connect(func() -> void: _mark("town visibility notification"))
	game.warband.armed.connect(func(_ids: Array) -> void: _mark("warband armed"))
	root.get_node("Roguelite").meta_changed.connect(func() -> void: _mark("meta changed"))
	director.state_changed.connect(func() -> void: _mark("state_changed"))
	director.run_wiped.connect(func(_r, _best, _keys) -> void: _mark("wipe receipt"))
	# Return to the actual start portal, not the default spawn or an exhibit.
	hero.global_position = game.town.service_point("roguelite_portal") + Vector3.RIGHT * 2
	await _settle()
	game.town.forge_panel.open("portal")
	await _measure("start", -1)
	for biome in ["wilderness", "wilderness", "arena", "caves"]:
		if failures: break
		if not director.run_active:
			_check(false, "Lost run before gate " + biome)
			break
		# The measured Cave door must follow a real defeated boss and paid hoard.
		# Jumping to that encounter is fixture setup, never a measured handoff.
		if biome == "caves":
			director.admin_goto_level(10)
		await _settle()
		_clear_and_claim()
		if failures: break
		if biome == "arena":
			# Blood is a seeded optional combat offer, not an arbitrary destination.
			for _roll in 64:
				if _gate_to(biome) != null: break
				director.admin_stand_gates(true)
		var gate := _gate_to(biome)
		if gate == null:
			_check(false, "No paid gate to " + biome)
			break
		var serial := int(gate.get_meta("serial"))
		hero.global_position = gate.global_position + Vector3.RIGHT * 1.5
		await _settle()
		await _measure(biome, serial)
	if director.run_active and not failures:
		await _settle()
		await _measure("wipe", -1)
	game.queue_free()
	await process_frame
	await root.get_node("Audio").finish_playback()
	quit(int(failures != 0))

func _gate_to(biome: String) -> Node3D:
	for prop in director._props:
		if Props.prop_kind(prop) == "portal" and Props.payload_of(prop).get("biome") == biome:
			return prop
	return null

func _clear_and_claim() -> void:
	if director.wave_active:
		# This admin encounter hook damages actual actors, including a boss;
		# it does not forge a cleared flag or manufacture a route.
		director.admin_kill_all()
		director.tick(0.05)
	_check(director.level_cleared or director.shop_level, "Encounter did not settle")
	for serial: int in director._owed_chests.keys():
		var owner := int(director._owed_chests[serial])
		var actor = director.players[owner].body
		actor.global_position = director.prop_for_serial(serial).global_position + Vector3.BACK
		director._open_chest(serial, actor)
		if not director._offers_for(serial, owner).is_empty():
			_check(bool(director.choose_draft(owner, serial, 0, str(director._offers_for(serial, owner)[0])).ok), "Fixture reward claim failed")
	_check(director._owed_chests.is_empty() and director._opened.has("chest"), "Rewards still seal measured gate")

func _settle() -> void:
	for _tick in WARM_TICKS:
		await physics_frame

func _measure(label: String, serial: int) -> void:
	var old_stage_id: int = director.stage.get_instance_id() if is_instance_valid(director.stage) else 0
	var old_shape := director.stage_variation
	var old_level := director.level
	var promised := {}
	if serial >= 0:
		promised = Props.payload_of(director.prop_for_serial(serial)).get("contract", {}).duplicate(true)
	var samples: Array[Dictionary] = []
	marks.clear()
	await process_frame
	var boundary := Time.get_ticks_usec()
	var tick := Engine.get_physics_frames()
	var origin := boundary
	if label == "wipe":
		for runner in director.players.values():
			runner.body.enter_downed(1)
	if trace:
		born.clear()
		Perf.reset()
		Perf.enabled = true
		Perf.tick()
	started = Time.get_ticks_usec()
	var setup_us := started - boundary # includes downing the party in the wipe frame
	match label:
		"start":
			home = hero.global_position
			seed(SEED)
			game.town.forge_panel._start_run() # The actual Enter button's handler, including on previous builds.
		"wipe": director._tick_down_check(0.0) # end receipt, persistence, restore and recap
		_: director.handle_request(director.local_peer(), {"t": "use", "serial": serial})
	var end := Time.get_ticks_usec()
	var call_us := end - started
	var live_at_return := director._mobs.size()
	var owed_at_return := director._queue.size()
	var ready_at := -1
	var ready_frame := -1
	var tail_tick := -1
	var peak_to_ready := 0
	var peak_after := 0
	var receipt := {}
	var next_level := 0 if label == "wipe" else old_level + 1
	var pending := director.level != next_level
	# Read at the first completed activation, not at request acceptance or after
	# waiting a few ticks for a partially delivered wave to fill in.
	while true:
		if not pending and ready_at < 0:
			ready_at = Time.get_ticks_usec()
			ready_frame = samples.size()
			tail_tick = tick + WARM_TICKS
			receipt = _at_readiness(label, old_level, old_stage_id, old_shape)
			if serial >= 0:
				_check(not promised.is_empty() and director.active_contract == promised, "Activated the wrong gate contract: " + label)
			_mark("ready observed")
		if ready_at >= 0 and tick >= tail_tick and samples.size() >= ready_frame + 8:
			break
		await process_frame
		var now := Time.get_ticks_usec()
		var next_tick := Engine.get_physics_frames()
		var elapsed := now - boundary
		pending = director.level != next_level
		var work = director.get("_work") if pending else null
		var reserved = director.get("_primed") if pending else null
		var to_ready := ready_at < 0 or samples.is_empty()
		if to_ready: peak_to_ready = maxi(peak_to_ready, elapsed)
		else: peak_after = maxi(peak_after, elapsed)
		samples.append({"frame": samples.size(), "interval_us": elapsed, "steps": next_tick - tick,
			"preparing_at_end": pending, "eye_distance_m": root.get_camera_3d().global_position.distance_to(hero.global_position),
			"phase_at_end": work.phase if is_instance_valid(work) else ("opening" if pending else "live"),
			"reserved_bodies_at_end": reserved.size() if reserved is Dictionary else 0,
			"relic_survey_present": director.field_relics._survey != null})
		if trace:
			Perf.tick()
			if elapsed > 16000:
				var s: Dictionary = samples.back()
				s["draw_us"] = maxi(drawn - drawing, 0)
				s["since_draw_us"] = now - drawn
				s["geometry_added"] = Array(born)
				if Perf.worst_frames_ago == 0: s["scopes"] = Perf.worst_rows()
			born.clear()
		boundary = now
		tick = next_tick
		if pending and now - origin > READY_TIMEOUT_US:
			_check(false, "Timed out preparing " + label)
			break
	started = -1
	if trace: Perf.enabled = false
	receipt.merge({"route": label, "live_at_return": live_at_return, "owed_at_return": owed_at_return,
		"setup_us": setup_us, "call_us": call_us, "ready_frame": ready_frame,
		"request_to_ready_us": ready_at - (origin + setup_us) if ready_at >= 0 else -1,
		"peak_through_ready_us": peak_to_ready, "peak_after_us": peak_after,
		"markers_since_call_us": marks, "total_frames": samples.size(), "samples": samples})
	print("STAGE_TRANSITION ", JSON.stringify(receipt))

func _at_readiness(label: String, old_level: int, old_stage_id: int, old_shape: int) -> Dictionary:
	var stage := director.stage as RogueliteStage
	var level := director.level
	if label == "wipe":
		_check(not director.run_active and not is_instance_valid(stage) and level == 0
			and hero.global_position.is_equal_approx(home) and game.town.is_visible_in_tree(),
			"Wipe didn't restore the original seat and visible town")
		return {"level": level}
	var biome := "wilderness" if label == "start" else label
	if not is_instance_valid(stage) or level != old_level + 1 or level < 1 or level > RunDirector.FINAL_LEVEL:
		_check(false, "No completed stage for " + label)
		return {"level": level}
	var shape := str(stage.arena_layout.id) if stage.arena_layout != null else "blood_pit"
	_check(director.run_active and director.wave_active and director.biome_id == biome and stage.biome_id == biome
		and director.run_seed == RUN_SEED and stage.seed_value == RUN_SEED
		and stage._variation == director.stage_variation
		and stage.stage_index == int((level - 1) / RunDirector.LEVELS_PER_ISLAND)
		and stage.get_world_3d() == hero.get_world_3d() and stage.contains(hero.global_position)
		and not shape.is_empty(), "Wrong active ground: " + label)
	_check(stage.get_instance_id() != old_stage_id, "Every gate must replace its physical stage: " + label)
	if label == "wilderness":
		_check(director.stage_variation != old_shape, "Consecutive Forest floors repeated their shape")
	# A physics catch-up before this boundary can hatch independent blood spawn.
	# Compare each faction constructor, not the total including those extras.
	var specs: Array = []
	for mob in director._mobs:
		if not mob is RunDirector.BloodSpawn:
			specs.append(director._mob_specs.get(mob.get_instance_id()))
	var rolled := director._roster.size()
	_check(rolled > 0, "Activated stage has no real rolled encounter")
	if biome == "arena":
		_check(specs.is_empty() and director._queue == director._roster, "Pit didn't queue its duel")
	elif biome == "caves":
		var remaining := director._roster.duplicate()
		for spec in specs: remaining.erase(spec)
		_check(not specs.is_empty() and not remaining.is_empty() and specs.size() + remaining.size() == rolled
			and remaining == director._queue, "Incomplete cave opening or reserve: " + label)
	else:
		_check(specs == director._roster and director._queue.is_empty(), "Incomplete crowd at activation: " + label)
	return {"level": level, "seed": director.run_seed, "shape": shape, "variation": director.stage_variation,
		"rolled": rolled, "live_at_ready": specs.size(), "owed_at_ready": director._queue.size(),
		"roster": director._roster.duplicate(true)}
