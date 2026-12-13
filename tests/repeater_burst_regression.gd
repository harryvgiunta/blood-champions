extends SceneTree
## One physical press in the possessed body's world. The world owns the 60 Hz
## retry, animation, shot and projectile clocks; the witness only reads them.
const World = preload("res://scenes/warband_world.tscn")
const Archer = preload("res://scripts/archer.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const Bow = preload("res://scripts/bow.gd")
const Arrow = preload("res://scripts/arrow.gd")
const Skills = preload("res://scripts/ability_rules.gd")
const STATE := "user://repeater_burst_state.json"
const BAND := "user://repeater_burst_warband.json"
const OUT := "res://.runtime/repeater-burst"

var world
var controller
var host: Body
var rig: Archer
var observer: Archer
var studio: SubViewport
var player_id: int
var scale_y: float
var bolt_ticks: Array[int] = []
var ability_bolts: Array[String] = []
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("REPEATER_FAIL " + message)

func clear_saves() -> void:
	for path: String in [STATE, BAND]:
		if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func run() -> void:
	clear_saves()
	var state = root.get_node("PlayerState")
	state.save_path = STATE
	state.reset(false)
	var band = root.get_node("Warband")
	band.save_path = BAND
	band.reset_state()
	var flow = root.get_node("GameFlow")
	flow.active = false
	flow.world_start = "town"
	world = World.instantiate()
	root.add_child(world)
	current_scene = world
	for tick in 600:
		await physics_frame
		if world.controller != null and world.controller.body_for_peer(1) != null: break
	controller = world.controller
	if controller != null: host = controller.body_for_peer(1)
	check(host != null, "town spawned its local player")
	if host != null:
		player_id = controller.player_of(host)
		host.ability.roll_sample = func(): return 1.0
		rig = host.rig
		scale_y = host.body_scale()
		stage()
		if OS.get_cmdline_user_args().has("--capture"):
			check(DisplayServer.get_name() != "headless", "--capture needs a renderer")
			if DisplayServer.get_name() != "headless": make_studio()
		if equip("xbow_auto"):
			await frames(260) # Spawn/equip blend and the three-second quiet carry.
			check(host.is_on_floor() and rig.is_automatic(), "grounded repeater, not another bow")
			check(low(), "unpressed repeater starts out of the pocket")
			capture("00_quiet")
			await burst()
			await restart_and_swap()
			await windlass()
			await skill()
	if observer != null: observer.free()
	if studio != null: studio.free()
	world.free()
	clear_saves()
	print("REPEATER_BURST_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))

func stage() -> void:
	# Keep the reticle clear of scenery and actors, both at rest and when
	# elevating the shot during the drum cycle.
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20, 1, 20)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0, 39.5, 0)
	world.add_child(floor_body)
	host.teleport_to(Vector3(0, 40.05, 0), 0.0)
	world.sync_field_access(host)
	controller.camera_rig.yaw = 0.0
	controller.camera_rig.pitch = -0.12
	node_added.connect(_projectile_added)
	observer = Archer.new()
	observer.appearance = host.appearance
	observer.visible = false
	root.add_child(observer)
	observer.set_physics_process(false)
	observer.set_bow(4)
	observer.set_locomotion(Vector3.ZERO, true)
	observer.set_ground_sampler(func(_p: Vector3) -> float: return 40.0)
	observer.global_position = Vector3(0, 40, 0)
	observer.advance_animation(0.4)

func _projectile_added(node: Node) -> void:
	if node is Arrow and node.shooter == host:
		if node.ability_id.is_empty(): bolt_ticks.append(controller.sim_tick())
		else: ability_bolts.append(node.ability_id)

func equip(item: String) -> bool:
	var band = root.get_node("Warband")
	band.grant_gear(player_id, item)
	var result: Dictionary = band.equip_player(player_id, "main", item)
	var ok: bool = result.get("ok", false) and controller.refresh_gear(player_id)
	check(ok, "equip %s on the field: %s" % [item, result])
	if ok:
		var index := 4 if item == "xbow_auto" else 3
		observer.set_bow(index)
		check(rig.bow_index == index and rig.is_crossbow() and rig.is_automatic(),
			"compacted catalog preserves %s identity and trigger behavior" % item)
	return ok

func button(down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	if down: controller._mouse_press(event)
	else: controller._mouse_release(event)

func frame() -> void:
	await physics_frame
	# With --fixed-fps 60 this is the same one physics pose, rendered. Never
	# wait for a GPU signal in the headless path.
	if studio != null: await RenderingServer.frame_post_draw

func frames(n: int) -> void:
	for i in n: await frame()

func measure(actor: Archer) -> Dictionary:
	var j := actor.get_joint_positions()
	var butt := actor.active_bow.to_global(Bow.CB_BUTT)
	var rail := actor.active_bow.get_arrow_direction()
	# Independent of the last point Combat accepted. Freezing both the gun
	# and Combat's cached aim during a reload must not pass the sight check.
	var sight := actor.get_arrow_origin().direction_to(controller.aim_sample().point)
	var error := rad_to_deg(rail.angle_to(sight))
	# Facing in sight coordinates: changing the crosshair is not a torso snap.
	var chest := actor.get_stance_forward().slide(Vector3.UP)
	var model := actor.skeleton.global_basis.z.slide(Vector3.UP)
	var flat := sight.slide(Vector3.UP)
	return {"seat": butt.distance_to(j.right_shoulder) / scale_y,
		"height": (butt.y - j.right_shoulder.y) / scale_y, "axis": rail, "error": error,
		"yaw_error": absf(rad_to_deg(rail.slide(Vector3.UP).signed_angle_to(flat, Vector3.UP))),
		"chest": rad_to_deg(flat.signed_angle_to(chest, Vector3.UP)),
		"model": rad_to_deg(flat.signed_angle_to(model, Vector3.UP))}

func turn(a: float, b: float) -> float:
	return absf(wrapf(a - b, -180.0, 180.0))

func low() -> bool:
	var p := measure(rig)
	# The relaxed crossbody carry and the earlier alert low-ready are both
	# legitimate exits. Neither leaves the rail down the live crosshair.
	return p.error > 17.0 and (p.height < -0.018 or p.seat > 0.12)

func witness_peer(label: String, p: Dictionary) -> void:
	# No local trigger history and no local reacquisition time. Decode the pose
	# slot of the actual serialized body snapshot and measure the same sockets.
	observer.global_position = rig.global_position
	var state := Body.unpack_body_snapshot(bytes_to_var(var_to_bytes(host.pack_body_snapshot())))
	observer.apply_animation_state(state.animation)
	var seen := measure(observer)
	var diff := rad_to_deg((seen.axis as Vector3).angle_to(p.axis))
	check(diff < 4.0 and absf(seen.height - p.height) < 0.055 and turn(seen.model, p.model) < 5.0,
		"%s snapshot: rail delta %.1f deg, shoulder height %.3f vs %.3f, model %.1f vs %.1f" %
		[label, diff, seen.height, p.height, seen.model, p.model])
	print("REPEATER_OBSERVER %s rail_delta_deg=%.2f pocket_height=%.3f" % [label, diff, seen.height])

func burst() -> void:
	var braced := {}
	var previous := ""
	var previous_pose := {}
	var seen_restarts := 0
	var turned_release := false
	var turned_feed := false
	var feed_snapshot := false
	var start_tick: int = controller.sim_tick()
	button(true)
	check(bolt_ticks == [start_tick], "first press launches without a draw tick")
	for i in 240:
		await frame()
		var phase := rig.phase
		var p := measure(rig)
		if braced.is_empty() and phase == "RELEASE": braced = p
		if not braced.is_empty():
			# Recoil is a pitch kick, not a side swing. The more generous release
			# cone does not apply to the feed or to the next raise.
			var label := "bolt %d %s tick %d" % [bolt_ticks.size(), phase, i]
			check(p.seat < 0.14 and p.height > -0.08, "%s butt outside pocket: %s" % [label, p])
			check(p.error < (14.0 if phase == "RELEASE" else 4.0) and p.yaw_error < 3.0,
				"%s rail left reticle: %.1f deg (yaw %.1f)" % [label, p.error, p.yaw_error])
			check(turn(p.model, braced.model) < 6.0 and turn(p.chest, braced.chest) < 12.0,
				"%s body unwound: root %.1f/%.1f chest %.1f/%.1f" % [label, p.model, braced.model, p.chest, braced.chest])
			if phase != previous:
				print("REPEATER_BOUNDARY tick=%d bolts=%d %s->%s pocket=%.3f aim_deg=%.2f model_yaw=%.2f chest_yaw=%.2f" %
					[controller.sim_tick(), bolt_ticks.size(), previous, phase, p.seat, p.error, p.model, p.chest])
				if previous == "READY" and phase == "RELEASE":
					seen_restarts += 1
					var rail_step := rad_to_deg((previous_pose.axis as Vector3).angle_to(p.axis))
					check(rail_step < 3.0 and absf(previous_pose.height - p.height) < 0.035
						and turn(previous_pose.model, p.model) < 3.0 and turn(previous_pose.chest, p.chest) < 5.0,
						"%s feed restart changed physical stance: %s -> %s" % [label, previous_pose, p])
				if bolt_ticks.size() in [1, 2, 3]: capture("bolt_%02d_%s" % [bolt_ticks.size(), phase.to_lower()])
			if phase == "RELEASE" and not turned_release:
				controller.camera_rig.rotate_view(0.16, -0.09)
				turned_release = true
			if phase == "RECOVER" and not turned_feed:
				controller.camera_rig.rotate_view(-0.22, 0.05)
				turned_feed = true
			if phase == "RECOVER" and rig._phase_time > 0.045 and not feed_snapshot:
				witness_peer("mid_feed", p)
				feed_snapshot = true
		previous = phase
		previous_pose = p
		if bolt_ticks.size() >= 4 and phase == "RECOVER": break
	check(not braced.is_empty() and feed_snapshot and turned_release and turned_feed,
		"observed full acquisition, retargets and feeding snapshot")
	check(bolt_ticks.size() >= 4 and seen_restarts >= 3 and previous == "RECOVER",
		"one trigger produced four physical bolts and three READY-to-RELEASE boundaries: %s / %d" % [bolt_ticks, seen_restarts])
	var cycle := rig.release_seconds() + rig.recover_seconds()
	for i in range(1, bolt_ticks.size()):
		var elapsed := float(bolt_ticks[i] - bolt_ticks[i-1]) / Engine.physics_ticks_per_second
		check(absf(elapsed - cycle) < 0.09, "physical bolts %d/%d: %.3f s vs %.3f s cycle" % [i, i+1, elapsed, cycle])
	print("REPEATER_HELD elapsed_ticks=%d shots=%s restarts=%d" % [controller.sim_tick() - start_tick, bolt_ticks, seen_restarts])
	var stopped := bolt_ticks.size()
	button(false) # Already in feed: not a request for another shot.
	var previous_drop := 0.0
	var partial := false
	for i in 94:
		await frame()
		var p := measure(rig)
		if braced.is_empty(): continue
		var drop := turn(p.model, braced.model)
		if i < 30:
			check(drop + 2.0 >= previous_drop, "released stance raised again: root yaw %.1f -> %.1f" % [previous_drop, drop])
		if not partial and drop > 3.0 and drop < 23.0:
			witness_peer("mid_settle", p)
			capture("release_settling")
			partial = true
		previous_drop = drop
	check(partial and low() and rig.phase == "READY" and stopped == bolt_ticks.size(),
		"release passes through a settle, lowers the stock and ends fire (%d -> %d)" % [stopped, bolt_ticks.size()])
	capture("released")

func restart_and_swap() -> void:
	var stopped := bolt_ticks.size()
	button(true)
	check(rig.phase == "RELEASE" and bolt_ticks.size() == stopped + 1, "short press fires immediately")
	button(false)
	await frames(60)
	stopped += 1
	check(rig.phase == "READY" and low() and bolt_ticks.size() == stopped,
		"button-up neither cancels nor duplicates the paid bolt")
	button(true)
	for i in 100:
		await frame()
		if bolt_ticks.size() > stopped and rig.phase == "RECOVER": break
	var p := measure(rig)
	check(bolt_ticks.size() == stopped + 1 and p.seat < 0.14 and p.error < 4.0,
		"re-press reacquires rail and pocket, and fires a real bolt")
	capture("reacquired")
	stopped = bolt_ticks.size()
	# Same weapon mode, different piece. Do not lift the button for the swap:
	# otherwise the input latch, rather than the gear change, stops the burst.
	if not equip("xbow_heavy"): return
	await frames(200)
	check(rig.is_automatic() and rig.phase == "READY" and low() and stopped == bolt_ticks.size(),
		"new windlass lowered; no draw or bolt inherited from a held repeater")
	button(false)
	check(stopped == bolt_ticks.size(), "releasing the stale press did not loose a windlass bolt")

func windlass() -> void:
	var before := bolt_ticks.size()
	button(true)
	check(rig.phase == "RELEASE" and bolt_ticks.size() == before + 1, "heavy fires on press")
	await frames(60)
	check(rig.phase == "RECOVER" and not rig.active_bow.nocked_arrow.visible, "heavy reload starts with an empty rail")
	witness_peer("heavy_reload", measure(rig))
	capture("heavy_reload")
	await frames(120)
	check(bolt_ticks.size() == before + 1 and rig.active_bow.nocked_arrow.visible, "heavy feeds the bolt before it can fire again")
	await frames(12)
	check(bolt_ticks.size() == before + 2, "heavy repeats only after reloading")
	capture("heavy_repeat")
	button(false)
	await frames(190)
	check(rig.phase == "READY" and low() and bolt_ticks.size() == before + 2, "button-up during heavy recovery stops repetition without an extra bolt")

func skill() -> void:
	if not equip("xbow_auto"): return
	await frames(24)
	check(Skills.primary_starter(rig) == "snap_shot", "repeater carries Snap Shot")
	host.ability.roll_sample = func(): return 0.0
	var before := bolt_ticks.size()
	button(true)
	for i in 100:
		await frame()
		if not ability_bolts.is_empty(): break
	button(false)
	await frames(100)
	check(ability_bolts.count("snap_shot") == 1 and bolt_ticks.size() == before and rig.phase == "READY" and low(),
		"Snap Shot fires exactly its own shaft and leaves no trigger stance: %s" % [ability_bolts])

func make_studio() -> void:
	check(DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT)) == OK, "create capture directory")
	studio = SubViewport.new()
	studio.size = Vector2i(800, 640)
	studio.world_3d = host.get_world_3d()
	studio.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(studio)
	var eye := Camera3D.new()
	studio.add_child(eye)
	var focus := host.global_position + Vector3(0, 1.18 * scale_y, -0.18)
	eye.look_at_from_position(focus + Vector3(2.7, 0.40, -1.0), focus)
	eye.fov = 36.0
	eye.make_current()

func capture(label: String) -> void:
	if studio == null: return
	var image := studio.get_texture().get_image()
	var path := OUT.path_join(label + ".png")
	check(image != null and not image.is_empty() and image.save_png(path) == OK, "write " + path)
