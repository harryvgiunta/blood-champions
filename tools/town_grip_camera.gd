extends SceneTree
## External SceneTree: all game resources (including .gd -> .gdc and .tscn ->
## .scn remaps in an export) are resolved in the running project, never preloaded
## from the tool checkout. Drive gameplay inputs, not rig IK targets or clip seeks.
const DT := 1.0 / 60.0
const Attack = preload("proc_rehearsal.gd")
const AT := Vector3(-4, 0.08, -4)
const VIEWS := {"reported": Vector3(0.14, 1.38, -1.55), "front": Vector3(0, 0.08, -1),
	"top": Vector3(0, 1, -0.12), "left": Vector3(-1, 0.12, -0.2), "right": Vector3(1, 0.12, -0.2)}
const SKILLS := {"sword_great": "spin_slash", "staff_fire": "fireball", "sword_short": "double_slash",
	"dagger_iron": "knife_work", "sword_arming": "shield_bash", "bow_short": "barrage"}
var town
var camera: Camera3D
var actors: Array
var seat
var armor
var out: String
var prefix: String
var metrics: FileAccess
var tick := 0
var bad := {}
var surface_probe
var look_id := 0

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var sandbox := OS.get_environment("GRIP_PROFILE").replace("\\", "/").simplify_path().to_lower()
	out = OS.get_environment("GRIP_OUT")
	if sandbox.is_empty() or out.is_empty() or not OS.get_user_data_dir().replace("\\", "/").simplify_path().to_lower().begins_with(sandbox + "/"):
		push_error("Use tools/town_grip_camera.py (isolated profile required)")
		quit(2)
		return
	seat = load("res://scripts/seat_loadout.gd")
	armor = load("res://scripts/armor_data.gd")
	surface_probe = load(get_script().resource_path.get_base_dir().path_join("town_grip_skin.gd"))
	var looks = load("res://scripts/warband/warband_looks.gd")
	var body_script = load("res://scripts/warband/warband_body.gd")
	town = load("res://scenes/town_hub.tscn").instantiate()
	root.add_child(town)
	town.set_physics_process(false)
	root.canvas_cull_mask = 0 # No unrelated roster HUD across the fingertips.
	root.get_node("PerfOverlay").set_open(false)
	camera = Camera3D.new()
	town.add_child(camera)
	camera.make_current()
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	metrics = FileAccess.open(out.path_join("frames.jsonl"), FileAccess.WRITE)
	for height in OS.get_environment("GRIP_HEIGHTS").split(",", false):
		var look: Dictionary = looks.profile_for(1)
		if height != "reported":
			var wanted := float(height) if height.is_valid_float() else float(looks.HEIGHT_MIN if height == "min" else looks.HEIGHT_MAX)
			for id in range(1, 4097, 8): # keep the first player's outfit and skin
				look = looks.profile_for(id)
				if is_equal_approx(look.height, wanted): break
			if not is_equal_approx(look.height, wanted):
				push_error("No roster height " + height)
				quit(2)
				return
		look_id = int(look.player_id)
		for side in 2:
			var actor = body_script.new()
			actor.authoritative = side == 0
			actor.is_local = side == 0
			actor.appearance = look
			town.add_child(actor)
			actor.configure(1, "", AT)
			actor._label.visible = false
			actor.set_process(false) # packet playout clocks must not run during still capture
			actor.rig.set_physics_process(false)
			actors.append(actor)
		var pairs := [["sword_great", ""]]
		var focus := OS.get_environment("GRIP_FOCUS")
		if OS.get_environment("GRIP_FAMILIES") == "1" or not focus.is_empty():
			pairs += [["sword_arming", "shield_kite"], ["dagger_iron", ""], ["sword_short", ""],
				["staff_fire", ""], ["bow_short", ""], ["xbow_heavy", ""], ["throwing_axe", ""],
				["javelin_iron", ""], ["branch_heavy", ""], ["club_makeshift", ""]]
		if not focus.is_empty():
			pairs = pairs.filter(func(pair): return pair[0] == focus)
			if pairs.is_empty():
				push_error("Unknown diagnostics family: " + focus)
				quit(2)
				return
		for kit in pairs:
			prefix = "%s-%s%s" % [height, kit[0], ("-" + kit[1]) if kit[1] else ""]
			var pieces := {}
			for slot in armor.SLOTS: pieces[slot] = armor.SET_IDS.find("naked")
			for actor in actors:
				seat.apply(actor.rig, {"main": kit[0], "off": kit[1], "armor": armor.pack(pieces)})
				if actor.authoritative: Attack.prepare(actor, "", kit[0], look_id)
			await sequence(kit)
			if SKILLS.has(kit[0]) and (OS.get_environment("GRIP_FAMILIES") == "1" or not focus.is_empty()):
				await skill_beat(SKILLS[kit[0]])
		for actor in actors: actor.queue_free()
		actors.clear()
		await process_frame
	metrics.close()
	print("GRIP_CAPTURED ", out, " defect groups: ", bad.size())
	var summary := FileAccess.open(out.path_join("defects.json"), FileAccess.WRITE)
	summary.store_string(JSON.stringify(bad, "\t"))
	summary.close()
	town.queue_free()
	await process_frame
	await root.get_node("Audio").finish_playback()
	quit(1 if not bad.is_empty() and OS.get_environment("GRIP_RECORD_DEFECTS") != "1" else 0)

func skill_beat(id: String) -> void:
	var actor = actors[0]
	var rules = load("res://scripts/ability_rules.gd")
	Attack.prepare(actor, id, actor.rig.held_main_id, look_id)
	if actor.rig.weapon == "bow":
		if not actor.combat.begin_draw():
			bad[prefix] = "Refused bow draw"
			return
		await beat(id + "_draw", ceili(actor.rig.charge_seconds() / DT) + 2)
	if not Attack.perform(actor, id) or actor.ability.active_id != id:
		bad[prefix] = "Refused technique: " + id
		return
	var def: Dictionary = rules.by_id(id)
	var time := maxi(2, ceili(float(def.duration) / (actor.ability.playback_rate * DT)))
	await beat(id + "_load", maxi(1, time / 3))
	await beat(id + "_effect", maxi(1, time / 3))
	await beat(id + "_settle", time + 12)

func sequence(kit: Array) -> void:
	var actor = actors[0]
	await beat("idle", 36)
	# Travel along the paving. Reverse for the jog so the next kit stays on it.
	var start: Vector3 = actor.global_position
	actor.move_direction = Vector2(0.35, -0.55)
	await beat("walk", 15)
	actor.run_requested = true
	actor.move_direction = -actor.move_direction
	await beat("jog", 15)
	if actor.global_position.distance_to(start) < 0.01: push_error("No town travel: " + prefix)
	actor.run_requested = false
	actor.move_direction = Vector2.ZERO
	if actor.rig.weapon in ["sword", "dagger"]:
		actor.set_block(true, Vector3.FORWARD)
		await beat("guard", 24)
		if not actor.rig.is_blocking() or not actors[1].rig.is_blocking(): push_error("Guard refused: " + prefix)
		actor.set_block(false, Vector3.FORWARD)
		await beat("lower", 18)
	if actor.rig.weapon == "bow":
		if not actor.combat.begin_draw(): push_error("refused draw: " + prefix)
		if not actor.rig.is_crossbow():
			await beat("aim", 180)
			if actor.rig.draw_amount < 0.7: push_error("Bow did not reach aim: " + prefix)
			actor.combat.release_draw()
		await beat("release", 12)
	elif actor.rig.staff_active:
		if not actor.combat.begin_staff(): bad[prefix] = "Refused staff primary"
		await beat("staff_cast", 30)
	else:
		if not actor.combat.begin_melee("right", "stab" if actor.rig.weapon == "dagger" else "diagonal_right"): push_error("refused cut: " + prefix)
		var seconds := float(actor.rig.melee_seconds("right"))
		await beat("wind", maxi(1, roundi(seconds * 0.26 / DT)))
		await beat("cut", maxi(1, roundi(seconds * 0.30 / DT)))
	await beat("recovery", 110)
	if kit[0] in ["throwing_axe", "javelin_iron"]:
		if not actor.combat.begin_throw(): push_error("refused throw: " + prefix)
		await beat("throw_aim", 130)
		if actor.rig.draw_amount < 0.7: push_error("Throw did not reach aim: " + prefix)
		actor.combat.release_throw()
		await beat("throw_release", 4)
		await beat("throw_settle", 120)

func beat(label: String, frames: int) -> void:
	var actor = actors[0]
	var guest = actors[1]
	for frame in frames:
		await physics_frame
		tick += 1
		actor.input_age = 0.0
		actor.combat.set_aim(actor.global_position + Vector3(0.0, 1.3, -5.0))
		actor.step(DT, [], tick)
		actor.rig.advance_animation(DT)
		if tick % 3 == 1: guest.apply_snapshot(actor.snapshot(), tick)
		else: guest.rig.advance_animation(DT)
		guest._process(DT) # real snapshot delay buffer, once per simulated tick
		for side in 2:
			var observation := measure(actors[side].rig)
			observation.merge({"tick": tick, "role": side, "beat": label, "kit": prefix, "frame": frame, "player_id": look_id})
			if frame == frames - 1 or frame % 6 == 0:
				var skin: Dictionary = surface_probe.sample(actors[side].rig)
				observation.skin = skin
				if skin.is_empty(): push_error("Missing skinned sample")
				elif skin.piercing_tris_lr[0] > 0 or skin.piercing_tris_lr[1] > 0:
					defect(observation, "skin_piercing")
			metrics.store_line(JSON.stringify(observation))
			if observation.forearm_distance_m / observation.scale < 0.024:
				defect(observation, "forearm_axes")
			if maxf(observation.left_fold_deg, observation.right_fold_deg) > 110:
				defect(observation, "wrist_fold")
		if frame == frames - 1 and label != "lower":
			for side in 2:
				for view in VIEWS:
					if view != "reported" and label not in ["guard", "idle", "aim", "cut"]: continue
					await capture(side, view, label)
		if OS.get_environment("GRIP_MOTION") == "1" and tick % 3 == 0:
			for side in 2: await capture(side, "reported", "sequence-%05d" % tick)

func defect(m: Dictionary, kind: String) -> void:
	var key := "%s/%s/%s/%s" % [m.kit, m.beat, ["owner", "guest"][m.role], kind]
	if not bad.has(key): bad[key] = {"first_tick": tick, "sample_count": 0}
	bad[key].sample_count += 1

func measure(rig) -> Dictionary:
	var j: Dictionary = rig.get_joint_positions()
	var closest := Geometry3D.get_closest_points_between_segments(j.left_elbow, j.left_wrist, j.right_elbow, j.right_wrist)
	var transverse: Vector3 = (j.right_shoulder - j.left_shoulder).normalized()
	var m := {"phase": rig.phase, "blocking": rig.is_blocking(), "scale": rig.body_scale(),
		"forearm_distance_m": closest[0].distance_to(closest[1]),
		"wrist_order_m": transverse.dot(j.right_wrist - j.left_wrist),
		"elbow_order_m": transverse.dot(j.right_elbow - j.left_elbow)}
	m.travel_mps = rig._velocity.length()
	m.draw = rig.draw_amount
	if rig.weapon == "sword" and rig.active_sword.visible:
		var b: Basis = rig.active_sword.global_basis.orthonormalized()
		m.blade_flat_normal = [b.y.x, b.y.y, b.y.z]
		m.edge_axis = [b.x.x, b.x.y, b.x.z]
	for side in ["left", "right"]:
		var w: Vector3 = j[side + "_wrist"]
		var e: Vector3 = j[side + "_elbow"]
		var s := "_l" if side == "left" else "_r"
		var middle: Vector3 = rig._bone_world(rig.skeleton.find_bone("middle_01" + s)).origin
		m[side + "_fold_deg"] = rad_to_deg((w - e).angle_to(middle - w))
		if rig.weapon == "sword" and rig.active_sword.visible:
			var p: Vector3 = rig.active_sword.to_local(middle)
			m[side + "_middle_root_in_sword_m"] = [p.x, p.y, p.z]
	return m

func capture(side: int, view: String, label: String) -> void:
	actors[side].visible = true
	actors[1-side].visible = false
	var actor = actors[side]
	var rig = actor.rig
	var j: Dictionary = rig.get_joint_positions()
	var size := float(rig.body_scale())
	var centre: Vector3 = (j.right_wrist + j.left_wrist) * 0.5
	var ray: Vector3 = VIEWS[view].normalized()
	if view == "reported":
		centre = actor.global_position + Vector3(0, 0.99, -0.12) * size
		camera.fov = 35
	else: camera.fov = 27
	camera.look_at_from_position(centre + rig.global_basis.orthonormalized() * ray * size * (2.38 if view == "reported" else 1.18), centre, Vector3.UP)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var name := "%s-%s-%s-%s.png" % [prefix, ["owner", "guest"][side], label, view]
	if not image or image.save_png(out.path_join(name)) != OK: push_error("Lost frame: " + name)
	actors[0].visible = true
	actors[1].visible = true
