extends SceneTree
## Real controller button edges and weapon clocks, including late host snapshots.
## --capture-dir=PATH also renders the equipped attacks without capturing the mouse.
const Controller = preload("res://scripts/warband/possession_controller.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const State = preload("res://scripts/player_state.gd")
const Effects = preload("res://scripts/warband/warband_abilities.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const Player = preload("res://scripts/roguelite/run_player.gd")
const Weapons = preload("res://scripts/roguelite/weapon_registry.gd")
const HZ := 60.0

class Link extends Node:
	var host: Controller
	var messages: Array[Dictionary] = []
	func send_action(id: int, action: String, value: Variant, origin: Variant, view: int) -> void:
		messages.append(bytes_to_var(var_to_bytes({"id": id, "action": action, "value": value, "origin": origin, "view": view})))
	func deliver() -> void:
		for event in messages:
			host.apply_action(event.id, event.action, event.value, event.origin, event.view)

class Pell extends StaticBody3D:
	var hits: Array[float] = []
	func receive_training_hit(_force: Vector3, damage: float) -> void:
		hits.append(damage)

var world := Node3D.new()
var controller := Controller.new()
var effects := Effects.new()
var actor: Body
var remote: Body
var remote_id := -1
var feed_remote := true
var band
var shots: Array[Dictionary] = []
var swings: Array[Dictionary] = []
var casts: Array[Dictionary] = []
var failures := 0
var checks := 0
var capture_dir := ""

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("HELD_ATTACK_FAIL " + message)

func frames(count: int) -> void:
	for _i in count:
		if is_instance_valid(remote) and feed_remote:
			controller.apply_move(remote_id, Vector2.ZERO, false, remote.global_position + Vector3(4, 1.3, -20), null,
				Engine.get_physics_frames(), maxi(0, controller.sim_tick() - 6))
		await physics_frame

func button(down: bool, shift := false, target: Controller = null, mouse := MOUSE_BUTTON_LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = mouse
	event.pressed = down
	event.shift_pressed = shift
	if target == null:
		root.push_input(event, true)
	elif down: target._mouse_press(event)
	else: target._mouse_release(event)

func equip(item: String, off := "") -> void:
	controller.cancel_attack()
	actor.revive()
	actor.teleport_to(Vector3.ZERO, 0.0)
	actor.rig.apply_loadout(State.build_loadout(item, off, {}))
	actor.ability.roll_sample = func(): return 1.0
	controller.camera_rig.yaw = 0.0
	controller.camera_rig.pitch = -0.04
	await frames(4)
	shots.clear()
	swings.clear()
	casts.clear()

func capture(label: String) -> void:
	if capture_dir.is_empty(): return
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(capture_dir.path_join(label + ".png")) == OK, "saved " + label)

func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="): capture_dir = arg.trim_prefix("--capture-dir=")
	if not capture_dir.is_empty():
		check(DisplayServer.get_name() != "headless", "visual proof requires a renderer")
		DirAccess.make_dir_recursive_absolute(capture_dir)
	root.add_child(world)
	current_scene = world
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 1, 80)
	shape.shape = box
	shape.position.y = -0.5
	floor_body.add_child(shape)
	world.add_child(floor_body)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(80, 80)
	floor_mesh.mesh = plane
	world.add_child(floor_mesh)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, 20, 0)
	world.add_child(light)
	var air := WorldEnvironment.new()
	air.environment = Environment.new()
	air.environment.background_mode = Environment.BG_COLOR
	air.environment.background_color = Color("283941")
	air.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	air.environment.ambient_light_energy = 0.5
	world.add_child(air)
	var camera := Camera3D.new()
	world.add_child(camera)
	band = root.get_node("Warband")
	band.save_path = "user://held_attack_regression.json"
	band.reset_state()
	var id: int = band.ensure_host_player()
	band.fit_armory(id, "main", "sword_arming", true)
	world.add_child(controller)
	controller.setup(band, camera, world)
	actor = controller.spawn_player(1, id, Vector3.ZERO, true)
	actor.fired.connect(func(_slot, at, direction, speed, charge):
		shots.append({"tick": controller.sim_tick(), "charge": charge, "at": at, "direction": direction, "speed": speed}))
	actor.rig.melee_started.connect(func(hand: String):
		swings.append({"hand": hand, "tick": controller.sim_tick(), "variant": actor.rig.melee_variant(hand), "seconds": actor.rig.melee_seconds(hand)}))
	actor.ability.activated.connect(func(key: String, _definition: Dictionary):
		casts.append({"tick": controller.sim_tick(), "id": key}))
	world.add_child(effects)
	effects.setup(world, controller)
	effects.bind_body(actor)
	await frames(6)
	await shortsword_hold(false, false)
	await shortsword_hold(true, false)
	await shortsword_hold(true, true)
	for item: String in ["sword_arming", "dagger_iron", "sword_great", "staff_fire", "staff_bone"]: await melee(item)
	await melee("sword_arming", true)
	await paired()
	for item: String in ["bow_short", "bow_recurve", "bow_long", "xbow_heavy", "xbow_auto"]:
		await ranged(item)
	await spell()
	await interruptions()
	await remote_hold()
	controller.cancel_attack()
	world.queue_free()
	await process_frame
	await process_frame
	await root.get_node("Audio").finish_playback()
	if FileAccess.file_exists(band.save_path): DirAccess.remove_absolute(ProjectSettings.globalize_path(band.save_path))
	print("HELD_ATTACK_REGRESSION checks=", checks, " failures=", failures)
	quit(int(failures != 0))

func melee(item: String, technique := false) -> void:
	await equip(item)
	button(true, technique)
	for _tick in 360:
		await frames(1)
		if swings.size() >= 3: break
	button(false)
	check(swings.size() == 3, item + ": one hold starts three attacks")
	if item == "dagger_iron" and not technique:
		for swing in swings:
			check(is_equal_approx(swing.seconds, 0.525), "iron dagger's actual ordinary cuts are twenty percent slower outside a run")
	for i in range(1, swings.size()):
		var elapsed := float(swings[i].tick - swings[i-1].tick) / HZ
		check(elapsed >= float(swings[i-1].seconds) - 0.04 and elapsed <= float(swings[i-1].seconds) + 0.08,
			item + ": repeats on the existing recovery, not a new click timer")
		check(swings[i].variant == actor.rig.player_technique() if technique else swings[i].variant != swings[i-1].variant,
			item + ": holds technique or alternates ordinary cut sides")
	await capture(item + ("_technique" if technique else "_held"))
	await frames(150)
	check(swings.size() == 3 and not actor.rig.is_melee(), item + ": release finishes the paid swing but starts no next one")

func movement_key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func shortsword_hold(shift: bool, moving: bool) -> void:
	await equip("sword_short")
	var label := "sprinting" if moving else ("stationary Shift" if shift else "plain")
	var mask: int = actor.combat.target_mask
	var pell: Pell
	if not moving:
		pell = Pell.new()
		pell.collision_layer = 2
		var shape := CollisionShape3D.new()
		var sphere := SphereShape3D.new()
		sphere.radius = 0.2
		shape.shape = sphere
		pell.add_child(shape)
		pell.position = actor.global_position + Vector3(0, 1.15, -1.0)
		world.add_child(pell)
		actor.combat.target_mask = 2
	if shift: movement_key(KEY_SHIFT, true)
	if moving: movement_key(KEY_W, true)
	await frames(6)
	if moving:
		check(actor.velocity.z < -0.1, "sprinting shortsword input is exercised in motion")
	var aim := {"aim": actor.global_position + Vector3.FORWARD, "variant": "rising_return"}
	check(not controller.apply_action(controller.player_of(actor), "attack_down", aim),
		"the authority rejects a shortsword return even when a client requests it")
	button(true, shift)
	check(swings.size() == 1 and swings[0].variant == "diagonal_right",
		label + " shortsword press starts the right cut")
	for _tick in 50:
		await frames(1)
		if swings.size() >= 2: break
	button(false, shift)
	check(swings.size() == 2 and swings[1].variant == "diagonal_left",
		label + " shortsword hold follows with the left cut")
	if pell != null:
		check(pell.hits.size() == 1 and is_equal_approx(pell.hits[0], 30.0),
			label + " first shortsword cut damages the target once")
	if moving: movement_key(KEY_W, false)
	if shift: movement_key(KEY_SHIFT, false)
	await frames(45)
	check(swings.size() == 2 and not actor.rig.is_melee(), label + " release finishes only the second cut")
	if pell != null:
		check(pell.hits.size() == 2 and is_equal_approx(pell.hits[1], 30.0),
			label + " return-side diagonal damages the same target once")
		pell.free()
	actor.combat.target_mask = mask

func paired() -> void:
	await equip("hatchet_makeshift", "dagger_throwing")
	var run := Player.new()
	actor.add_child(run)
	run.bind(actor, null, 1, controller.player_of(actor), "hatchet_makeshift")
	var pell := Pell.new()
	pell.collision_layer = 2
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	pell.add_child(shape)
	world.add_child(pell)
	pell.position = actor.global_position + Vector3(0.0, 1.0, -0.95)
	var mask: int = actor.combat.target_mask
	actor.combat.target_mask = 2
	await frames(2)
	actor.ability.roll_sample = func(): return 0.0
	button(true, false, null, MOUSE_BUTTON_RIGHT)
	check(swings.size() == 1 and swings[0].hand == "left" and casts.is_empty() and not actor.combat.blocking,
		"right mouse swings the equipped offhand, not the guard or the main-hand starter")
	for tick in 48:
		await frames(1)
		if not pell.hits.is_empty(): break
	var profile := Weapons.get_weapon("dagger_throwing")
	var knife_damage: float = actor.rig.melee_base_damage("left") * float(profile.damage_mult)
	check(pell.hits.size() == 1 and is_equal_approx(pell.hits[0], knife_damage),
		"the offhand knife hits once at its own run damage, not the hatchet's: %s" % [pell.hits])
	actor.ability.roll_sample = func(): return 1.0
	button(true)
	check(actor.rig.has_melee("right") and actor.rig.has_melee("left"), "both held hands can swing together")
	await capture("paired_hands")
	button(false, false, null, MOUSE_BUTTON_RIGHT)
	var off_count := swings.filter(func(s): return s.hand == "left").size()
	var count := swings.size()
	await frames(110)
	check(swings.size() > count and swings.filter(func(s): return s.hand == "left").size() == off_count,
		"lifting right mouse stops only the offhand; the main weapon keeps swinging")
	button(false)
	button(true, false, null, MOUSE_BUTTON_RIGHT)
	controller.input_enabled = false
	controller.input_enabled = true
	count = swings.size()
	await frames(90)
	check(swings.size() == count, "opening a menu cancels an offhand-only hold")
	run.unbind()
	run.free()
	pell.free()
	actor.combat.target_mask = mask

func ranged(item: String) -> void:
	await equip(item)
	var draw: float = actor.rig.charge_seconds()
	var cycle: float = draw + actor.rig.release_seconds() + actor.rig.recover_seconds()
	var expected: Dictionary = {
		"bow_short": [1.0 / 3.0, 1.755 / 3.0],
		"bow_recurve": [2.0 / 2.25, 3.23 / 2.25],
		"bow_long": [2.0, 4.23 / 1.5],
		"xbow_heavy": [0.0, 3.11],
		"xbow_auto": [0.0, 0.46],
	}
	check(is_equal_approx(draw, expected[item][0]) and is_equal_approx(cycle, expected[item][1]),
		item + ": outside-run draw, release and recovery use the balanced cadence")
	button(true)
	var fetched := false
	var redrawn := false
	var rig = actor.rig
	for _tick in ceili((draw + cycle + 0.25) * HZ):
		await frames(1)
		if shots.size() >= 2: break
		if shots.is_empty() or rig.is_crossbow(): continue
		var bow = rig.active_bow
		var shoulder: Vector3 = rig.get_joint_positions().left_shoulder
		check(bow.get_grip_position().y > shoulder.y-0.14*rig.body_scale(), item + ": bow dropped between shots")
		check(bow.get_arrow_direction().dot(Vector3.FORWARD) > 0.93,item + ": lost aim between shots")
		var shaft := rig._quiver.get_node_or_null("QuiverArrow") as Node3D
		if shaft != null and shaft.is_visible_in_tree():
			check(not bow.nocked_arrow.visible,item + ": duplicate arrow during retrieval")
			var hand: Vector3 = rig.string_hand.global_position
			var mouth: Vector3 = rig._quiver.to_global(Vector3(0,0.31,0))
			if hand.distance_to(mouth) < 0.095*rig.body_scale(): fetched = true
		if rig.phase == "DRAWING" and not redrawn:
			redrawn = true
			check(bow.nocked_arrow.is_visible_in_tree() and rig.string_hand.global_position.distance_to(
				bow.get_nock_position()) < 0.025*rig.body_scale(),item + ": next draw starts on the string")
	if not rig.is_crossbow():
		check(fetched and redrawn,item + ": held cycle reaches the quiver and draws again")
	check(shots.size() == 2, item + ": one hold releases two arrows")
	for shot in shots: check(is_equal_approx(shot.charge, 1.0), item + ": automatic shot is exactly full charge")
	if shots.size() == 2:
		check(absf(float(shots[1].tick - shots[0].tick) / HZ - cycle) < 0.08,
			item + ": full draw plus existing release and nock recovery sets cadence")
	if item == "bow_short": await capture("bow_full_release")
	button(false)
	var count := shots.size()
	await frames(ceili((cycle + 0.1) * HZ))
	check(shots.size() == count and actor.rig.phase == "READY", item + ": up during recovery cannot invent a shot")
	shots.clear()
	button(true)
	if rig.is_crossbow():
		check(shots.size() == 1 and rig.phase == "RELEASE", item + ": one physical bolt on button-down")
		if not shots.is_empty():
			check(shots[0].charge == 1.0 and is_equal_approx(shots[0].speed, 200.0 if item == "xbow_heavy" else 70.0),
				item + ": a tap has full power and full bolt speed")
		button(false)
		await frames(12)
		button(true)
		button(false)
		await frames(ceili(cycle * HZ))
		check(shots.size() == 1 and rig.phase == "READY", item + ": tapping during reload cannot queue a second shot")
		return
	await frames(maxi(2, floori(draw * HZ * 0.35)))
	if item == "bow_short": await capture("bow_partial_draw")
	var fraction: float = actor.rig.draw_amount
	check(shots.is_empty() and fraction > 0.0 and fraction < 1.0, item + ": a partial draw remains cancellable by release")
	button(false)
	check(shots.size() == 1 and is_equal_approx(shots[0].charge, fraction), item + ": early release uses the current draw fraction")
	button(false)
	await frames(ceili((cycle + 0.1) * HZ))
	check(shots.size() == 1, item + ": repeated up and idle cannot duplicate a partial shot")

func spell() -> void:
	await equip("staff_fire")
	var before := effects.missiles().size()
	button(true, false, null, MOUSE_BUTTON_RIGHT)
	for _tick in 280:
		await frames(1)
		if casts.size() >= 3: break
	button(false, false, null, MOUSE_BUTTON_RIGHT)
	check(casts.size() == 3 and swings.is_empty(), "staff: holding right mouse repeats its spell without swinging")
	await frames(34)
	await capture("staff_last_committed_cast")
	await frames(86)
	check(casts.size() == 3 and not actor.ability.active and effects.missiles().size() > before,
		"staff: release lets the last paid cast finish, launches its real missiles, and stops repetition")
	await equip("staff_fire")
	button(true)
	button(true, false, null, MOUSE_BUTTON_RIGHT)
	for tick in 160:
		await frames(1)
		if not casts.is_empty(): break
	check(swings.size() == 1 and casts.size() == 1, "held right click casts after the paid melee swing instead of starving behind left click")
	button(false, false, null, MOUSE_BUTTON_RIGHT)
	for tick in 120:
		await frames(1)
		if swings.size() > 1: break
	check(swings.size() == 2 and casts.size() == 1, "releasing right click resumes the still-held staff swing")
	button(false)
	controller.cancel_attack()

func interruptions() -> void:
	await equip("bow_short")
	button(true)
	await frames(12)
	actor.combat.stop_for_action()
	actor.rig.set_roll(0.2, Vector3.FORWARD)
	await frames(6)
	check(shots.is_empty(), "rolling cancels the current draw without firing")
	actor.rig.set_roll(-1.0, Vector3.FORWARD)
	await frames(8)
	check(actor.rig.phase == "DRAWING", "holding resumes the bow after an interruption")
	controller.input_enabled = false
	button(false)
	controller.input_enabled = true
	await frames(90)
	check(shots.is_empty() and actor.rig.phase == "READY", "a disabled-input release cannot rekindle a cancelled hold")
	button(true)
	await frames(8)
	controller._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	await frames(80)
	check(shots.is_empty(), "lost focus cancels charge without an early shot")
	button(false)
	button(true)
	await frames(8)
	actor.rig.apply_loadout(State.build_loadout("staff_fire", "", {}))
	button(false)
	await frames(90)
	check(shots.is_empty() and casts.is_empty(), "gear replacement never inherits the old held press or its release")
	await equip("sword_arming")
	actor.set_block(true, Vector3.FORWARD)
	check(actor.combat.blocking, "guard is raised before a deliberate attack press")
	button(true)
	check(swings.size() == 1 and not actor.combat.blocking, "a fresh attack press can still lower the guard to swing")
	actor.combat.stagger(0.2)
	await frames(6)
	check(swings.size() == 1, "a held attack cannot skip stagger")
	for _tick in 90:
		await frames(1)
		if swings.size() >= 2: break
	check(swings.size() == 2, "holding resumes melee when stagger and recovery allow it")
	button(false)
	await frames(90)
	actor.ability.roll_sample = func(): return 0.0
	casts.clear()
	button(true)
	for _tick in 180:
		await frames(1)
		if casts.size() >= 2: break
	button(false)
	await frames(90)
	check(casts.size() == 2, "proc-replaced melee repeats once per committed attack, not per cue or button retry")
	await equip("staff_fire")
	button(true, false, null, MOUSE_BUTTON_RIGHT)
	actor.enter_downed()
	await frames(3)
	actor.revive()
	await frames(100)
	check(casts.size() == 1, "revival does not resume a press from before being downed")
	button(false, false, null, MOUSE_BUTTON_RIGHT)

func remote_hold() -> void:
	await equip("sword_arming")
	remote_id = band.enlist_player("Held guest", [controller.player_of(actor)])
	band.fit_armory(remote_id, "main", "bow_short", true)
	remote = controller.spawn_player(2, remote_id, Vector3(8, 0, 0), true)
	remote.ability.roll_sample = func(): return 1.0
	var emitted: Array[float] = []
	remote.fired.connect(func(_slot, _at, _direction, _speed, charge): emitted.append(charge))
	var guest := Controller.new()
	guest.auto_simulate = false
	world.add_child(guest)
	guest.set_process_input(false)
	guest.set_process_unhandled_input(false)
	var replica := Body.new()
	world.add_child(replica)
	replica.rig.apply_loadout(State.build_loadout("bow_short", "", {}))
	guest.active_actor = replica
	guest._body_players[replica] = remote_id
	var link := Link.new()
	world.add_child(link)
	link.host = controller
	guest.sync = link
	button(true, false, guest)
	await frames(6)
	check(emitted.is_empty() and replica.rig.phase == "READY", "guest press never predicts combat before the host receives it")
	var replica_stamina: float = replica.stamina
	link.deliver()
	link.deliver() # A duplicate press cannot restart or shorten the current draw.
	for _tick in 240:
		await frames(1)
		if emitted.size() == 2: break
	check(emitted.size() == 2 and emitted[0] == 1.0 and emitted[1] == 1.0,
		"the host repeats full-charge shots without waiting for guest pose snapshots")
	check(is_equal_approx(replica.stamina, replica_stamina), "guest held fire never spends replica stamina")
	check(link.messages.size() == 1, "a held guest sends one reliable press, not a stream of shot requests")
	button(false, false, guest)
	check(link.messages.size() == 2 and link.messages[1].action == "attack_up", "guest sends one matching release")
	link.messages.remove_at(0)
	link.deliver()
	var stopped := emitted.size()
	await frames(120)
	check(emitted.size() == stopped, "host release ends repeated fire without a replay from stale snapshots")
	check(not controller.apply_action(remote_id, "attack_down", {"aim": Vector3.INF, "variant": ""}), "invalid aim cannot arm a remote hold")
	# Use a draw longer than the input timeout: the faster scout can now finish
	# a legitimate shot before the authority knows its movement stream stopped.
	remote.rig.apply_loadout(State.build_loadout("bow_long", "", {}))
	controller.apply_action(remote_id, "attack_down", {"aim": remote.global_position + Vector3.FORWARD * 20, "variant": ""})
	feed_remote = false
	await frames(110)
	check(emitted.size() == stopped, "missing remote movement/input clears a held bow before full charge")
	feed_remote = true
	var kit := State.build_loadout("sword_short", "dagger_iron", {})
	remote.rig.apply_loadout(kit)
	replica.rig.apply_loadout(kit)
	await frames(2) # Resume the input stream after the deliberate timeout above.
	var hands: Array[String] = []
	remote.rig.melee_started.connect(func(hand: String): hands.append(hand))
	link.messages.clear()
	button(true, false, guest, MOUSE_BUTTON_RIGHT)
	check(hands.is_empty() and not replica.rig.is_melee(), "guest offhand waits for the host")
	link.deliver()
	link.deliver()
	check(hands == ["left"], "one reliable offhand press commits one host swing even if delivered twice")
	link.messages.clear()
	button(false, false, guest, MOUSE_BUTTON_RIGHT)
	link.deliver()
	await frames(75)
	check(hands == ["left"], "the guest's offhand release prevents another host swing")
	remote.rig.apply_loadout(State.build_loadout("sword_short", "shield_wood", {}))
	check(not controller.apply_action(remote_id, "off_attack_down", {"aim": remote.get_aim_position() + Vector3.FORWARD, "variant": "diagonal_left"}),
		"a stale offhand attack cannot swing a shield")
	var staff_kit := State.build_loadout("staff_fire", "", {})
	remote.rig.apply_loadout(staff_kit)
	replica.rig.apply_loadout(staff_kit)
	var staff_casts: Array[String] = []
	remote.ability.activated.connect(func(id: String, _definition: Dictionary): staff_casts.append(id))
	link.messages.clear()
	button(true, false, guest, MOUSE_BUTTON_RIGHT)
	check(not replica.ability.active and staff_casts.is_empty(), "guest right click waits for authoritative staff casting")
	link.deliver()
	link.deliver()
	check(staff_casts == [Rules.primary_starter(remote.rig)] and not remote.rig.is_melee(), "duplicate cast edge starts only one host spell")
	link.messages.clear()
	button(false, false, guest, MOUSE_BUTTON_RIGHT)
	link.deliver()
	await frames(90)
	check(staff_casts.size() == 1 and not remote.ability.active, "guest right release stops repeated staff casts")
	hands.clear()
	link.messages.clear()
	button(true, false, guest)
	link.deliver()
	link.deliver()
	check(hands == ["right"] and not replica.rig.is_melee(), "guest left click commits one physical host staff swing")
	link.messages.clear()
	button(false, false, guest)
	link.deliver()
	await frames(150)
	check(hands == ["right"], "guest release finishes but does not repeat the staff swing")
	controller.remove_player(2)
	await frames(2)
	guest.free()
	replica.free()
	link.free()
