extends "res://tools/armory_rehearsal.gd"
## Archive-only wrapper: real equipped Combat inputs, never a VFX factory.
## The Python launcher freezes this wrapper AND its existing fixture outside the project.
var archive_draw := -1
var archive_case := {}
var archive_events: Array[Dictionary] = []
var archive_press := -1

func _initialize() -> void:
	RenderingServer.frame_post_draw.connect(func(): archive_draw += 1)
	call_deferred("_run")

func _run() -> void:
	var sandbox := OS.get_environment("ARMORY_PROFILE").replace("\\", "/").simplify_path().to_lower()
	out = OS.get_environment("ARMORY_OUT")
	if DisplayServer.get_name() == "headless" or sandbox.is_empty() or out.is_empty() or not OS.get_user_data_dir().replace("\\", "/").simplify_path().to_lower().begins_with(sandbox + "/"):
		push_error("Use player_catalog.py capture with an isolated rendered profile")
		quit(2)
		return
	var input := FileAccess.get_file_as_string(OS.get_environment("IRONWOOD_ATTACK_PLAN"))
	var decoded: Variant = JSON.parse_string(input)
	if not decoded is Array or decoded.is_empty():
		push_error("Empty or invalid attack plan")
		quit(2)
		return
	var selected := OS.get_environment("IRONWOOD_ATTACK_IDS").split(",", false)
	var found := {}
	for item: Dictionary in decoded:
		if selected.is_empty() or str(item.id) in selected:
			plan.append(item)
			found[item.id] = true
	for id in selected:
		if not found.has(id):
			push_error("Unknown attack: " + id)
			quit(2)
			return
	rendered = true
	seed(38171)
	root.get_node("PerfOverlay").set_open(false)
	var audio := root.get_node_or_null("Audio")
	if audio != null: audio.set_music_muted(true)
	_make_stage()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	portraits.append(Looks.profile_for(1))
	report = {"fps": 60, "seed": 38171, "takes": [], "frame_convention": "zero-based inclusive; encoded offset resolved by launcher"}
	for item in plan:
		archive_case = item
		print("PLAYER_ATTACK_BEGIN ", item.id, " draw=", archive_draw)
		await _rehearse(item)
		report.takes.append(row)
		print("PLAYER_ATTACK_END ", item.id, " draw=", archive_draw, " errors=", row.errors)
		await _clear_take()
		if not row.errors.is_empty(): break
	var file := FileAccess.open(out.path_join("manifest.json"), FileAccess.WRITE)
	if file == null:
		push_error("Cannot write attack manifest")
		quit(2)
		return
	file.store_string(JSON.stringify(report, "\t"))
	file.close()
	stage.queue_free()
	await process_frame
	if audio != null and audio.has_method("finish_playback"): await audio.finish_playback()
	print("PLAYER_ATTACK_OK" if bad == 0 else "PLAYER_ATTACK_FAILED")
	quit(0 if bad == 0 else 1)

func _make_stage() -> void:
	super()
	# Retain the replica's actual snapshot consumer, but render only the owner lane.
	# The inherited fixture's fixed 480px panels are diagnostic, not review framing.
	var replica_panel := lanes[1].get_parent().get_parent() as SubViewportContainer
	replica_panel.hide()
	(lanes[1].get_parent() as SubViewport).render_target_update_mode = SubViewport.UPDATE_DISABLED
	labels[1].hide()
	root.content_scale_size = Vector2i.ZERO
	root.content_scale_factor = 1.0
	root.size_changed.connect(_fit_view)
	_fit_view()

func _fit_view() -> void:
	stage.size = Vector2(root.size)
	var viewport := lanes[0].get_parent() as SubViewport
	var panel := viewport.get_parent() as SubViewportContainer
	panel.position = Vector2.ZERO
	panel.size = Vector2(root.size)
	panel.stretch = true
	labels[0].position = Vector2(22, 18)

func _record(beat: String, details := {}) -> void:
	var event := {"beat": beat, "draw": archive_draw + 1, "tick": tick}
	event.merge(details)
	archive_events.append(event)

func _born(node: Node) -> void:
	if not (node is Arrow or node is Spell or node is Thrown) or tick < 0: return
	projectile = node
	birth = tick
	_record("release", {"projectile": node.get_script().resource_path})
	node.connect("impacted", _contact)

func _contact(unit: bool, at: Vector3) -> void:
	impact = tick
	_record("contact", {"unit": unit, "position": _xyz(at)})

func _paid_hit(source: int, amount: float) -> void:
	if tick < 0: return
	paid = tick
	_record("paid_hit", {"source": source, "damage": amount})

func _start() -> bool:
	var actor = actors[0]
	match action:
		"shoot": return actor.combat.begin_draw()
		"throw": return actor.combat.begin_throw()
		"strike", "combo": return actor.combat.begin_melee(hand, str(archive_case.variant))
		"guard":
			actor.set_block(true, Vector3.FORWARD)
			return actor.combat.blocking
		"block", "parry", "clash":
			if action == "block":
				actor.set_block(true, Vector3.FORWARD)
				if not actor.combat.blocking: return false
			if action == "clash" and not actor.combat.begin_melee(hand, "overhead"): return false
			return victim.combat.begin_melee("right", "overhead")
	return false

func _clear_take() -> void:
	for take_root in take_roots: take_root.queue_free()
	take_roots.clear()
	for node in lanes[0].projectiles:
		if is_instance_valid(node): node.queue_free()
	lanes[0].projectiles.clear()
	actors.clear()
	await process_frame

func _measure_thrust_tip() -> Vector3:
	var actor = actors[0]
	var rig = actor.rig
	actor.combat.target_mask = 0
	for warm in 24: await _advance()
	if not actor.combat.begin_melee(hand, "stab"): return Vector3.INF
	var measured := Vector3.INF
	var nearest_height := INF
	for frame in 600:
		await _advance()
		if rig.in_strike_window(hand):
			var point: Vector3 = rig.get_blade_tip(hand)
			var height_error := absf(point.y - aim.y)
			if height_error < nearest_height:
				nearest_height = height_error
				measured = point
		if not rig.has_melee(hand): break
	return measured

func _advance() -> void:
	await physics_frame
	_step(true)
	victim.combat.set_aim(actors[0].global_position + Vector3.UP * 1.15)
	victim.step(DT, [], Engine.get_physics_frames())
	victim.rig.advance_animation(DT)
	await RenderingServer.frame_post_draw

func _rehearse(item: Dictionary) -> void:
	var curtain := ColorRect.new()
	root.add_child(curtain)
	curtain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	curtain.color = Color.BLACK
	seed(38171)
	_setup(item)
	# Measure the selected hand's actual live tip before rebuilding a fresh take.
	# Registry reach cannot describe different authored meshes sharing one profile.
	if str(item.get("variant", "")) == "stab":
		var measured_aim := aim
		var tip: Vector3 = await _measure_thrust_tip()
		if not tip.is_finite():
			_fail("native thrust produced no live blade sample")
			bad += 1
			curtain.queue_free()
			return
		await _clear_take()
		seed(38171)
		_setup(item)
		victim.global_position = Vector3(tip.x, victim.global_position.y, tip.z)
		aim = measured_aim
		row["native_thrust_tip"] = _xyz(tip)
	row["target_position"] = _xyz(victim.global_position)
	archive_events = []
	row["id"] = item.id
	row["catalog_key"] = item.catalog_key
	row["view"] = "full_frame_three_quarter"
	row["events"] = archive_events
	victim.visible = true
	victim.max_health = 10000.0
	victim.health = victim.max_health
	victim.rig.apply_loadout(State.build_loadout("sword_arming", "", {}))
	victim.rig.global_rotation.y = PI
	victim.combat.target_mask = actors[0].collision_layer
	actors[0].max_health = 10000.0
	actors[0].health = 10000.0
	victim.combat.defense_resolved.connect(func(_slot: int, point: Vector3, parried: bool): _record("parry" if parried else "block", {"position": _xyz(point)}))
	actors[0].combat.clash.connect(func(point: Vector3): _record("clash", {"position": _xyz(point)}))
	for side in 2:
		var eye := lanes[side].get_node("Eye") as Camera3D
		var ranged := action in ["shoot", "throw"]
		var centre := Vector3(0, 1.1, -2.0 if ranged else -0.5)
		var offset := Vector3(5.0, 3.0, 5.8) if ranged else Vector3(4.4, 2.3, 3.0)
		eye.look_at_from_position(centre + offset, centre, Vector3.UP)
		labels[side].text = "%s / %s" % [item.main, item.id]
	for lead in 6: await RenderingServer.frame_post_draw
	curtain.queue_free()
	row["start_draw"] = archive_draw + 1
	for warm in 24: await _advance()
	tick = 0
	row["press_draw"] = archive_draw + 1
	if not _start():
		_fail("actual gameplay action refused")
		bad += 1
		return
	_record("press", {"action": action, "variant": item.get("variant", ""), "hand": hand})
	var release_requested := false
	var parry_started := false
	var recovered := false
	var strike_seen := false
	var stacked := int(item.get("nock", 1)) == 1
	var combo_started := false
	for frame in 600:
		tick = frame
		var actor = actors[0]
		if action == "shoot" and not stacked and actor.rig.phase in ["DRAWING", "HOLDING"]:
			var count: int = actor.stack_nock(1)
			_record("nock_input", {"shafts": count})
			stacked = count == int(item.nock)
		if action in ["shoot", "throw"] and stacked and not release_requested and actor.rig.draw_amount >= float(item.get("charge", 0.98)):
			if action == "shoot": actor.combat.release_draw()
			else: actor.combat.release_throw()
			release_requested = true
			_record("release_input")
		# A fixed wind-up fraction can exhaust the parry clock before a slow blow lands.
		if action == "parry" and not parry_started and victim.rig.in_strike_window("right"):
			actor.set_block(true, Vector3.FORWARD)
			parry_started = actor.combat.blocking
			_record("guard_input")
		if action in ["guard", "block", "parry"] and frame == 150:
			actor.set_block(false, Vector3.FORWARD)
			_record("guard_release")
		if action in ["strike", "combo", "clash"] and actor.rig.in_strike_window(hand) and not strike_seen:
			strike_seen = true
			_record("strike_window")
		await _advance()
		var settled: bool = actor.rig.phase == "READY" and not victim.rig.is_melee()
		if action in ["guard", "block", "parry"]: settled = settled and frame > 150
		if action in ["shoot", "throw"]: settled = settled and impact >= 0
		if action == "combo" and settled and not combo_started:
			combo_started = actor.combat.begin_melee(hand, "diagonal_right")
			if not combo_started:
				_fail("second ordinary combo input refused")
				break
			_record("second_cut_input")
			settled = false
		if frame > 3 and settled:
			row["action_end_draw"] = archive_draw
			_record("recovered")
			recovered = true
			break
	if not recovered: _fail("action did not recover or projectile missed witness")
	if action in ["strike", "combo", "shoot", "throw"] and paid < 0: _fail("no actual paid contact")
	if action in ["block", "parry", "clash"]:
		var observed := false
		for event in archive_events:
			if event.beat == action: observed = true
		if not observed: _fail("requested defense was not observed")
	for tail in 45: await _advance()
	row["end_draw"] = archive_draw
	row["end_tick"] = tick
	if not row.errors.is_empty(): bad += 1
