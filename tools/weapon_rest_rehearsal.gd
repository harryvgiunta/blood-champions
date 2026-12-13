extends SceneTree
## External probe: project resources always come from the running project/PCK.
## No calls to animation advance/seek/IK, no writes to the pose or rest clock.
const FPS := 30
const PAIRS := [["sword_arming", "shield_kite", "shield"], ["sword_short", "focus_tome", "focus"],
	["sword_short", "torch_hand", "torch"], ["", "", "empty"]]
var game
var body
var rig
var rack
var catalog: Dictionary
var geo
var terrain
var eye: Camera3D
var eye_ray: Vector3
var player_id: int
var field_mark: Vector3
var out: String
var prior: bool
var row: Dictionary
var filmed := {}
var report := {"takes": [], "errors": [], "fps": FPS}

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var sandbox := OS.get_environment("REST_PROFILE").replace("\\", "/").simplify_path().to_lower()
	var profile := OS.get_user_data_dir().replace("\\", "/").simplify_path().to_lower()
	out = OS.get_environment("REST_OUT")
	if sandbox.is_empty() or not profile.begins_with(sandbox + "/") or out.is_empty() or DisplayServer.get_name() == "headless":
		push_error("Rendered, sandboxed launch via tools/weapon_rest_rehearsal.py required")
		quit(2)
		return
	prior = OS.get_environment("REST_PRIOR") == "1"
	var tools: String = get_script().resource_path.get_base_dir()
	geo = load(tools.path_join("weapon_rest_geometry.gd"))
	terrain = load("res://scripts/warband/terrain.gd")
	rack = load("res://scripts/roguelite/weapon_registry.gd")
	catalog = root.get_node("PlayerState").ITEMS
	root.get_node("Audio").set_music_muted(true)
	seed(7411)
	var entry: Dictionary = await load(tools.path_join("replay_entry.gd")).play(self)
	game = entry.get("world")
	if not is_instance_valid(game):
		push_error("Play failed to deliver a seated world")
		quit(2)
		return
	entry.erase("world")
	body = game.controller.active_body(1)
	player_id = game.controller.player_for_peer(1)
	body.ability.roll_sample = func(): return 1.0
	rig = body.rig
	if not body.authoritative or not game.town.in_square(body):
		push_error("Play did not seat the local authority inside Hearthstead")
		quit(2)
		return
	field_mark = terrain.grounded(game.town.global_position + Vector3(-4, 0, 32)) + Vector3.UP * 0.03
	body.teleport_to(field_mark, 0.0)
	for frame in 3: await physics_frame
	var dropped = game.spawn_pickup("staff_fire", body.global_position + Vector3.FORWARD * 0.4)
	key(KEY_K, true)
	key(KEY_K, false)
	if not dropped.collected or rig.staff_active or not game.warband.equip_player(player_id, "main", "staff_fire").ok:
		push_error("The field staff must be collected first and then explicitly equipped")
		quit(1)
		return
	entry.merge({"scene": game.scene_file_path, "player_id": player_id, "location": "field", "user_dir": profile})
	report.entry = entry
	report.catalog = rack.all_ids()
	report.prior_control = prior
	var plan := []
	for id in report.catalog:
		plan.append([id, "", family(id)])
	plan.append_array(PAIRS)
	var selected := Array(OS.get_environment("REST_ONLY").split(",", false))
	report.selected = selected
	for pick in selected:
		if not plan.any(func(kit): return pick in kit): report.errors.append("unknown selection: " + pick)
	if not selected.is_empty():
		plan = plan.filter(func(kit): return selected.any(func(pick): return pick in kit))
	root.canvas_cull_mask = 0
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.get_node("PerfOverlay").set_open(false)
	load("res://scripts/pointer_gate.gd").preview_aim = true
	body._label.hide()
	eye = Camera3D.new()
	game.add_child(eye)
	eye.fov = 37
	eye.far = 100
	eye.make_current() # The soul's separate shoulder camera still supplies aim_ray().
	game.controller.camera_rig.yaw = 0.0
	for kit in plan:
		await take(kit)
		report.takes.append(row)
		print("REST_TAKE ", row.key, " ", row.errors)
	var file := FileAccess.open(out.path_join("receipt.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "\t"))
	file.close()
	RenderingServer.render_loop_enabled = true
	root.get_node("GameFlow").leave_warband()
	game.queue_free()
	await process_frame
	await root.get_node("Audio").finish_playback()
	print("REST_CAPTURED ", plan.size())
	quit(0)

func family(id: String) -> String:
	if id.begins_with("xbow_"): return "crossbow"
	if id.begins_with("javelin"): return "javelin"
	if id.contains("axe") or id.contains("hatchet"): return "axe"
	if id.begins_with("club"): return "club"
	if id.begins_with("branch"): return "branch"
	if id == "sword_great": return "greatsword"
	return str(catalog.get(id, {}).get("kind", "unknown"))

func fail(reason: String) -> void:
	if not row.errors.has(reason): row.errors.append(reason)

func key(code: Key, pressed: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = pressed
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func click(pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.position = root.get_visible_rect().get_center()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	root.push_input(e, true)

func frames(n: int, film := false) -> void:
	for i in n:
		await process_frame
		if row.get("track_idle", false):
			var clock := float(rig._motion_time)
			if not row.has("still_clock") and Vector2(body.velocity.x, body.velocity.z).length() < 0.04:
				row.still_clock = clock
			if row.has("still_clock") and "_rest_weight" in rig:
				var w := float(rig.get("_rest_weight"))
				if w > 0.001 and not row.has("onset_s"): row.onset_s = clock - float(row.still_clock)
				if w >= 0.98 and not row.has("settled_s"): row.settled_s = clock - float(row.still_clock)
		# Never add a tick to the measured schedule for the sake of a photo.
		if film and row.film and i % 3 == 0 and i + 1 < n:
			frame_eye()
			RenderingServer.render_loop_enabled = true
			await RenderingServer.frame_post_draw
			var tick := Engine.get_physics_frames()
			var path := "%s-motion-%d.png" % [row.key, tick]
			if root.get_texture().get_image().save_png(out.path_join(path)) != OK: fail("lost motion frame")
			row.sequence.append({"tick": tick, "png": path})
			RenderingServer.render_loop_enabled = false

func dress() -> void:
	var roster = game.warband.roster
	for slot in ["off", "main"]: game.warband.unequip_player(player_id, slot)
	for slot in ["main", "off"]:
		var id := str(row[slot])
		if id.is_empty(): continue
		if not game.warband.pack_of(player_id).owns(id): game.warband.grant_gear(player_id, id)
		if not game.warband.equip_player(player_id, slot, id).ok: fail("rejected " + slot)
	if not game.controller.refresh_gear(player_id): fail("refresh failed")
	var worn: Dictionary = roster.equipped_of(player_id)
	if worn.main != row.main or worn.off != row.off: fail("wrong roster kit")

func take(kit: Array) -> void:
	row = {"main": kit[0], "off": kit[1], "family": kit[2], "errors": [], "beats": {},
		"key": (kit[0] + ("-" + kit[1] if kit[1] else "")) if kit[0] else "empty"}
	row.film = not filmed.has(row.family)
	filmed[row.family] = true
	row.sequence = []
	# The same field mark for each take, outside the settlement's gear boundary.
	body.teleport_to(field_mark, 0.0)
	dress()
	eye_ray = Vector3(0.6, 0.12, -1).normalized()
	frame_eye()
	RenderingServer.render_loop_enabled = false # skip duplicate renders, not simulation ticks
	key(KEY_W, true)
	await frames(12)
	if body.velocity.length() < 0.3: fail("warm-up walk did not register")
	key(KEY_W, false)
	row.track_idle = true
	await frames(18)
	eye_ray = rig.global_basis.orthonormalized() * Vector3(0.6, 0.12, -1).normalized()
	await shot("ready")
	var ready: Dictionary = row.beats.ready
	var period := float(rig._clip_length(ready.clip))
	if period <= 0.0:
		fail("missing ready clip period")
		return
	# Wait an integer number of *prior weapon READY* loops. Its natural
	# keyframe/breath phase is identical in these two exposures, even if the
	# new rest uses a different clip. No clock is reset for the comparison.
	var cycles := ceili(4.2 / period)
	# Sword_Block_Loop is 119 physics ticks: an odd loop ends between
	# 30-fps exposures. Wait for the next coincident exposure, don't relax
	# the phase tolerance or round a half frame to a different pose.
	while absf(cycles * period * FPS - roundf(cycles * period * FPS)) > 0.001:
		cycles += 1
		if cycles * period > 20.0:
			fail("no matching exposure on the prior clip clock")
			return
	var rest_frames := roundi(cycles * period * FPS)
	await frames(48)
	await shot("before_delay")
	await frames(34, true)
	await shot("settling")
	await frames(rest_frames - 82, true)
	await shot("rest")
	row.track_idle = false
	if row.main and not prior and (row.get("onset_s", -1.0) < 2.8 or row.get("onset_s", INF) > 3.3): fail("rest onset outside stationary window")
	var rest: Dictionary = row.beats.rest
	var dt := float(rest.clock) - float(ready.clock)
	row.ready_clip_period_s = period
	row.phase_error_s = absf(dt - roundf(dt / period) * period)
	if dt < 4 or row.phase_error_s > 0.003: fail("idle clocks not phase matched")
	if ready.phase != "READY" or rest.phase != "READY" or ready.speed > 0.04 or rest.speed > 0.04: fail("pair not stationary READY")
	if not prior and row.main != "":
		if float(ready.weight) > 0.01 or absf(row.beats.before_delay.weight) > 0.01: fail("premature rest")
		if rest.weight < 0.96: fail("rest not reached")
	compare_poses(ready, rest, "idle_delta", row.main != "" and not prior)
	# One press: check acceptance immediately, then the actual drawn limb and
	# piece during the live action.
	if row.main == "": key(KEY_SPACE, true)
	else: click(true)
	var bow: bool = rig.weapon == "bow"
	var hand := "right"
	row.input = "jump" if not row.main else ("draw" if bow else ("spell" if rig.staff_active else "cut"))
	var attacking: bool = rig.phase in ["DRAWING", "HOLDING"] if bow else (body.ability.active if rig.staff_active else rig.has_melee(hand))
	if bow and rig.is_crossbow():
		row.input = "shoot"
		attacking = rig.phase == "RELEASE"
	if row.main and not attacking: fail("first LMB lost")
	if rig.staff_active and (rig.has_melee("right") or body.ability.active_id != load("res://scripts/ability_rules.gd").primary_starter(rig)):
		fail("staff click did not cast the selected starter")
	await frames(1)
	await shot("press")
	if not row.main: key(KEY_SPACE, false)
	var live := 10 if bow or rig.staff_active or not row.main else maxi(2, roundi(float(rig._melee_window(hand).x) * FPS))
	await frames(live, true)
	await shot("action")
	if row.main:
		compare_poses(rest, row.beats.action, "action_delta", true)
		click(false)
		if bow and rig.phase not in ["RELEASE", "RECOVER"]: fail("first release lost")
	elif body.is_on_floor(): fail("empty hand jump lost")
	if not prior and row.main and row.beats.action.weight > 0.05: fail("rest still owns combat pose")
	# Separate handoff, starting from rest again (not a walk during recovery).
	for i in 150:
		if rig.phase == "READY" and body.is_on_floor(): break
		await process_frame
	await frames(135)
	await shot("rest_again")
	if row.main and not prior and row.beats.rest_again.weight < 0.96: fail("second rest not reached")
	var start: Vector3 = body.global_position
	key(KEY_W, true)
	await frames(2)
	await shot("step")
	await frames(12, true)
	await shot("moving")
	key(KEY_W, false)
	row.travel_m = body.global_position.distance_to(start)
	if row.travel_m < 0.15 or row.beats.moving.speed < 0.3: fail("walk input lost")
	if not prior and row.main and row.beats.moving.weight > 0.15: fail("rest still owns moving pose")
	if row.main: compare_poses(row.beats.rest_again, row.beats.moving, "walk_delta", not prior)

func frame_eye() -> void:
	var scale_m := float(rig.body_scale())
	# Leave headroom for a working shaft standing upright. Keep the same
	# camera on both exposures, regardless of the observed pose.
	var long_frame: bool = row.family == "javelin"
	# The short wall beside the paving hides the end of the lowered
	# greatsword from the long lens. Bring this eye inside the wall and
	# widen the lens; don't move the pose, blade, or any town geometry.
	var close_frame: bool = row.family == "greatsword"
	eye.fov = 56.0 if close_frame else 37.0
	var centre: Vector3 = body.global_position + Vector3.UP * (1.24 if long_frame else 1.03) * scale_m
	var distance := 3.35 if close_frame else (4.85 if long_frame else 4.35)
	eye.look_at_from_position(centre + eye_ray * distance * scale_m, centre, Vector3.UP)

func shot(label: String) -> void:
	frame_eye()
	RenderingServer.render_loop_enabled = true
	await RenderingServer.frame_post_draw
	var m := measure(label)
	row.beats[label] = m
	var image := root.get_texture().get_image()
	m.png = row.key + "-" + label + ".png"
	if not image or image.save_png(out.path_join(m.png)) != OK: fail("missing image: " + label)
	if row.film: row.sequence.append({"tick": Engine.get_physics_frames(), "png": m.png, "beat": label})
	RenderingServer.render_loop_enabled = false

func arr(v: Vector3) -> Array:
	return [v.x, v.y, v.z]

func vec(v: Array) -> Vector3:
	return Vector3(v[0], v[1], v[2])

func measure(label: String) -> Dictionary:
	var j: Dictionary = rig.get_joint_positions()
	var size := float(rig.body_scale())
	var m := {"phase": rig.phase, "clip": rig._display_clip, "clock": rig._motion_time,
		"tick": game.controller.sim_tick(), "speed": Vector2(body.velocity.x, body.velocity.z).length(),
		"weight": float(rig.get("_rest_weight")) if "_rest_weight" in rig else -1.0,
		"scale": size, "tools": {}, "hands": {}, "position": arr(body.global_position)}
	var basis: Basis = rig.global_basis.orthonormalized().inverse()
	var centre: Vector3 = 0.5 * (j.right_shoulder + j.left_shoulder)
	var floor_y := float(terrain.height_at(body.global_position.x, body.global_position.z))
	if absf(size - float(body.appearance.height)) > 0.001: fail("wrong body scale")
	if not rig.skeleton.is_visible_in_tree(): fail("hidden player skeleton")
	if not game.is_field_point(body.global_position) or game.controller.active_body(1) != body or root.get_camera_3d() != eye: fail("lost field subject or camera")
	if label in ["ready", "rest"]:
		var ray := PhysicsRayQueryParameters3D.create(eye.global_position, centre, 1)
		var hit: Dictionary = body.get_world_3d().direct_space_state.intersect_ray(ray)
		if not hit.is_empty(): fail("scenery obscures the seated body")
	for hand in ["left", "right"]:
		var wrist: Vector3 = j[hand + "_wrist"]
		m.hands[hand] = arr(basis * (wrist - centre) / size)
		if not eye.is_position_in_frustum(wrist) or not eye.is_position_in_frustum(j[hand + "_foot"]): fail("body cropped: " + label)
	m.boot_clearance_m = [j.left_foot.y - floor_y, j.right_foot.y - floor_y]
	if label in ["ready", "rest"] and (minf(m.boot_clearance_m[0], m.boot_clearance_m[1]) < -0.07 or maxf(m.boot_clearance_m[0], m.boot_clearance_m[1]) > 0.12): fail("feet off flagstones: " + label)
	var bow: bool = rig.weapon == "bow"
	var held := {}
	if row.main:
		var item: Dictionary = catalog[row.main]
		var node: Node3D
		match str(item.kind):
			"bow":
				node = rig.active_bow
				if not bow or rig.bow_index != item.index: fail("wrong bow")
			"staff":
				node = rig.active_staff
				if not rig.staff_active or rig.staff_index != item.index: fail("wrong staff")
			"dagger":
				node = rig.active_dagger
				if rig.weapon != "dagger" or rig.dagger_index != item.index: fail("wrong dagger")
			"sword":
				node = rig.active_sword
				if rig.weapon != "sword" or rig.sword_index != item.index or (row.main == "sword_makeshift" and rig.sword_skin != "makeshift"): fail("wrong blade")
			_: fail("unsupported catalog kind")
		held.main = node
	elif rig.weapon not in ["none", ""] or not rig.held_weapon_nodes().is_empty() or (rig.active_bow and rig.active_bow.visible): fail("empty hands drew a weapon")
	match str(row.family):
		"shield":
			held.off = rig.active_shield
			if not rig.shield_equipped or rig.shield_variant != catalog[row.off].index: fail("wrong shield")
		"focus":
			held.off = rig.active_focus
			if rig.focus_kind != catalog[row.off].focus: fail("wrong focus")
		"torch":
			var brand = body.get_node_or_null("HandTorch")
			held.off = brand.flame if brand and brand.lit() else null
	for slot in held:
		var node: Node3D = held[slot]
		if not is_instance_valid(node) or not node.is_visible_in_tree():
			fail("missing visible " + slot + ": " + label)
			continue
		var left: bool = slot == "off" or bow
		var palm: Vector3 = rig.bow_hand.global_position if left else rig.string_hand.global_position
		var t: Dictionary = geo.bounds(node, floor_y, palm)
		if t.is_empty():
			fail("no visible mesh on " + slot)
			continue
		m.tools[slot] = t
		# Boards and flame cards have independent authored dimensions. The
		# other pieces follow a scaled bone; shrinking a prop is not a pose.
		var want := 1.0 if slot == "off" and row.family in ["shield", "torch"] else size
		for axis in t.mesh_scale:
			if absf(absf(axis) - want) > 0.07: fail(slot + " wrong physical scale: " + label)
		var anchor := node.global_position
		var distal := anchor
		if bow and slot == "main":
			anchor = rig.active_bow.grip.global_position
			distal = rig.active_bow._tip_caps[0].global_position
			if rig.is_crossbow():
				var stock = rig.active_bow
				var butt: Vector3 = stock.to_global(stock.CB_BUTT)
				t.butt_to_shoulder_m = butt.distance_to(j.right_shoulder)
				if label == "action" and t.butt_to_shoulder_m / size > 0.24: fail("unseated stock on draw")
				t.trigger_m = stock.to_global(stock.CB_TRIGGER).distance_to(rig.string_hand.global_position)
				if t.trigger_m / size > 0.12: fail("lost stock trigger: " + label)
			t.grip_m = anchor.distance_to(palm)
			if t.grip_m / size > 0.08: fail("lost bow grip: " + label)
		elif slot == "main":
			distal = rig.get_blade_tip("left" if left else "right")
			if rig.staff_active:
				var heel: Vector3 = rig.get_blade_base("right")
				for side in ["left", "right"]:
					var p: Vector3 = rig.bow_hand.global_position if side == "left" else palm
					t[side + "_shaft_m"] = p.distance_to(Geometry3D.get_closest_point_to_segment(p, heel, distal))
					if label in ["rest", "rest_again"] and t[side + "_shaft_m"] / size > 0.12: fail("lost " + side + " staff contact")
		else:
			distal = node.to_global(Vector3.UP * t.span_local_m * 0.4)
		t.anchor = arr(basis * (anchor - centre) / size)
		t.distal = arr(basis * (distal - centre) / size)
		if label in ["ready", "rest", "rest_again", "moving"]:
			if t.floor_m < -0.035 * size: fail(slot + " intersects paving: " + label)
			if t.span_local_m < 0.07 or t.span_local_m > 3.4: fail(slot + " implausible mesh length")
			if not rig.staff_active and t.nearest_vertex_to_palm_m > (0.25 if row.family in ["shield", "torch"] else 0.19) * size: fail(slot + " off hand: " + label)
			if not eye.is_position_in_frustum(distal): fail("piece cropped: " + label)
	return m

func compare_poses(a: Dictionary, b: Dictionary, field: String, required: bool) -> void:
	var hand := "left" if rig.weapon == "bow" else "right"
	var slot := "main"
	var wrist := vec(a.hands[hand]).distance_to(vec(b.hands[hand]))
	var prop := 0.0
	if a.tools.has(slot) and b.tools.has(slot):
		for point in ["anchor", "distal"]:
			prop = maxf(prop, vec(a.tools[slot][point]).distance_to(vec(b.tools[slot][point])))
	row[field] = {"wrist": hand, "wrist_m_at_unit_scale": wrist, "weapon_m_at_unit_scale": prop}
	if required and (wrist < 0.035 or prop < 0.055): fail("no meaningful hand AND piece travel: " + field)
