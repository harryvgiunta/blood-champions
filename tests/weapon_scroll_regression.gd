extends SceneTree
## Weapon-wheel edges through the real host, rig, projectile and spell paths.
## --capture-dir=PATH renders the live poses and the controls sheet.
const Controller = preload("res://scripts/warband/possession_controller.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const Archer = preload("res://scripts/archer.gd")
const Combat = preload("res://scripts/combat.gd")
const State = preload("res://scripts/player_state.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const Effects = preload("res://scripts/warband/warband_abilities.gd")
const Director = preload("res://scripts/roguelite/run_director.gd")
const Player = preload("res://scripts/roguelite/run_player.gd")
const Keybinds = preload("res://scripts/ui/keybind_page.gd")
const SkillCard = preload("res://scripts/warband/skill_card.gd")

class Field extends "res://scripts/warband/world_scene.gd":
	func _ready() -> void:
		# Keep the actual projectile handlers, without generating a town or mobs.
		set_process(false)
		set_physics_process(false)
		set_process_input(false)
		set_process_unhandled_input(false)

var world := Field.new()
var controls := Controller.new()
var effects := Effects.new()
var director := Director.new()
var player: Player
var body: Body
var observer := Archer.new()
var player_id := -1
var capture_dir := ""
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("WEAPON_SCROLL_FAIL " + message)

func button(index: MouseButton, pressed := true, ctrl := false) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = index
	event.pressed = pressed
	event.ctrl_pressed = ctrl
	if pressed: controls._unhandled_input(event)
	else: controls._input(event)

func equip(main: String, off := "") -> void:
	controls.cancel_attack()
	body.revive()
	body.rig.apply_loadout(State.build_loadout(main, off, {}))
	body.ability.roll_sample = func(): return 1.0
	body.rig.set_locomotion(Vector3.ZERO, true)
	body.rig.advance_animation(0.4)
	body.combat.set_motion(Vector3.ZERO, false, true)
	if player != null:
		player.set_weapon(main)

func clock(seconds: float) -> void:
	body.rig.advance_animation(seconds)
	body.ability.advance(seconds)
	body.combat.advance(seconds)

func clear_arrows() -> void:
	for arrow in world.projectiles:
		if is_instance_valid(arrow): arrow.free()
	world.projectiles.clear()

func capture(label: String) -> void:
	if capture_dir.is_empty(): return
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(capture_dir.path_join(label + ".png")) == OK,
		"rendered " + label)

func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="): capture_dir = arg.trim_prefix("--capture-dir=")
	if not capture_dir.is_empty():
		check(DisplayServer.get_name() != "headless", "captures use a real renderer")
		DirAccess.make_dir_recursive_absolute(capture_dir)
	root.add_child(world)
	current_scene = world
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, 25, 0)
	world.add_child(light)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("283941")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_energy = 0.6
	world.add_child(environment)
	var ground := MeshInstance3D.new()
	ground.mesh = PlaneMesh.new()
	ground.scale = Vector3(30, 1, 30)
	world.add_child(ground)
	var camera := Camera3D.new()
	world.add_child(camera)
	var band = root.get_node("Warband")
	band.save_path = "user://weapon_scroll_regression.json"
	band.reset_state()
	player_id = band.ensure_host_player()
	world.add_child(controls)
	controls.setup(band, camera, world)
	controls.auto_simulate = false
	world.controller = controls
	body = controls.spawn_player(1, player_id, Vector3.ZERO, true)
	body.set_physics_process(false)
	body.rig.set_physics_process(false)
	world._wire_projectiles(body)
	world.add_child(effects)
	effects.setup(world, controls)
	effects.bind_body(body)
	effects.set_physics_process(false)
	world.add_child(observer)
	observer.set_physics_process(false)
	observer.hide()
	controls.camera_rig.yaw = 0.0
	controls.camera_rig.pitch = -0.04
	for i in 20: controls.camera_rig.update(0.05)
	await process_frame
	await bows(false)
	player = Player.new()
	body.add_child(player)
	director.world = world
	director.stage = world
	director.run_active = true
	director.players[1] = player
	player.bind(body, director, 1, player_id, "bow_short")
	world.roguelite = director
	await bows(true)
	player.unbind()
	player.free()
	player = null
	world.roguelite = null
	director.players.clear()
	await dagger_shanks()
	await dual_guard()
	await staff_controls()
	await two_handed()
	await control_sheet()
	controls.cancel_attack()
	clear_arrows()
	director.free()
	world.queue_free()
	await process_frame
	await process_frame
	await root.get_node("Audio").finish_playback()
	if FileAccess.file_exists(band.save_path): DirAccess.remove_absolute(ProjectSettings.globalize_path(band.save_path))
	print("WEAPON_SCROLL_REGRESSION checks=", checks, " failures=", failures)
	quit(int(failures != 0))

func bows(in_run: bool) -> void:
	for fraction: float in [0.35, 1.0]:
		for extras in 4:
			equip("bow_short")
			clear_arrows()
			button(MOUSE_BUTTON_LEFT)
			clock(body.rig.charge_seconds() * fraction)
			for i in extras: button(MOUSE_BUTTON_WHEEL_UP)
			if extras == 3:
				button(MOUSE_BUTTON_WHEEL_UP)
				check(body.rig.nock_arrows() == 4, "four-arrow cap survives another notch")
			var zoom: float = controls.camera_rig.zoom
			button(MOUSE_BUTTON_WHEEL_UP, true, true)
			check(controls.camera_rig.zoom < zoom and body.rig.nock_arrows() == extras + 1,
				"Ctrl-wheel zooms without changing the drawn bundle")
			controls.camera_rig.zoom = zoom
			observer.apply_loadout(State.build_loadout("bow_short", "", {}))
			observer.apply_animation_state(body.rig.pack_animation_state(body.rig.get_animation_state()))
			check(observer.nock_arrows() == extras + 1, "packed snapshot shows every nocked arrow")
			if not in_run and extras == 3 and fraction == 1.0: await capture("bow-four-nocked")
			var draw: float = body.rig.draw_amount
			var speed: float = body.rig.BOW_DATA[body.rig.bow_index].speed * lerpf(0.45, 1.0, draw)
			var stamina: float = body.stamina
			var damage: float = Combat.damage_for(body.rig.bow_index, draw,
				body.rig.ranged_scale(), body.rig.flat_bonus("flat_ranged")) * (1.0 - 0.1 * extras)
			if in_run: damage *= float(player.active_profile().damage_mult)
			body.pending_shot_seq = 777
			button(MOUSE_BUTTON_LEFT, false)
			check(world.projectiles.size() == extras + 1, "one real projectile per nocked shaft")
			check(is_equal_approx(body.stamina, stamina - 12.0 * (extras + 1)), "wheel volley pays once for every explicit nock")
			var average := Vector3.ZERO
			var previous := Vector3.ZERO
			var shaft_index := 0
			for arrow in world.projectiles:
				check(arrow.shot_seq == 777 and arrow.shot_index == shaft_index and arrow.shooter_peer == body.peer_id,
					"Each shaft carries its release and ordinal, both in town and on the island")
				shaft_index += 1
				arrow.set_physics_process(false)
				check(is_equal_approx(arrow.damage, damage),
					"%s %d arrows at %.2f draw: damage %.4f == %.4f" % ["run" if in_run else "town", extras + 1, draw, arrow.damage, damage])
				check(is_equal_approx(arrow.velocity.length(), speed), "nocking does not reduce charge or launch speed")
				var direction: Vector3 = arrow.velocity.normalized()
				average += direction
				if not previous.is_zero_approx():
					check(absf(rad_to_deg(previous.angle_to(direction)) - 3.0) < 0.01, "fan has distinct evenly-spaced directions")
				previous = direction
			check(average.normalized().dot(body.combat.launch_direction) > 0.9999, "volley arc stays centered on the crosshair")
			check(body.rig.nock_arrows() == 1, "release spends every extra nock")
			observer.apply_animation_state(body.rig.pack_animation_state(body.rig.get_animation_state()))
			check(observer.nock_arrows() == 1, "release snapshot clears the guest's extra shafts")
			clock(body.rig.release_seconds() + body.rig.recover_seconds() + 0.01)
			clear_arrows()
			button(MOUSE_BUTTON_LEFT)
			clock(body.rig.charge_seconds())
			button(MOUSE_BUTTON_LEFT, false)
			check(world.projectiles.size() == 1, "next shot needs fresh scrolling for a volley")
			var full: float = Combat.damage_for(body.rig.bow_index, 1.0, body.rig.ranged_scale(), body.rig.flat_bonus("flat_ranged"))
			if in_run: full *= float(player.active_profile().damage_mult)
			check(world.projectiles.size() == 1 and is_equal_approx(world.projectiles[0].damage, full), "next single arrow restores full damage")
	equip("bow_short")
	button(MOUSE_BUTTON_LEFT)
	button(MOUSE_BUTTON_WHEEL_UP)
	button(MOUSE_BUTTON_WHEEL_DOWN)
	button(MOUSE_BUTTON_WHEEL_DOWN)
	check(body.rig.nock_arrows() == 1, "removing extras cannot remove the ordinary arrow")
	button(MOUSE_BUTTON_WHEEL_UP)
	controls.cancel_attack()
	check(body.rig.nock_arrows() == 1, "cancelled draw discards its extra arrows")

func dagger_shanks() -> void:
	for kit: Array in [["dagger_iron", "", 0.5], ["dagger_iron", "dagger_ironwood", 0.5],
			["dagger_ironwood", "sword_short", 0.55], ["dagger_throwing", "dagger_iron", 0.45]]:
		var main: String = kit[0]
		var off: String = kit[1]
		var seconds: float = kit[2] / 3.0
		equip(main, off)
		var stamina: float = body.stamina
		button(MOUSE_BUTTON_WHEEL_UP)
		check(body.rig.has_melee("right") and body.rig.melee_variant("right") == "stab" and not body.combat.blocking,
			main + " + " + off + ": wheel-up stabs with the main dagger instead of guarding")
		check(is_equal_approx(body.rig.melee_seconds("right"), seconds) and is_equal_approx(body.stamina, stamina - Combat.DAGGER_STAMINA),
			main + ": Prison shank triples stab speed and costs one dagger attack")
		clock(seconds * 0.6)
		await capture(main + "-shank-" + off)
		clock(seconds * 0.4 + 0.001)
		check(not body.rig.is_melee(), main + ": a single notch finishes on the fast stab clock")
		button(MOUSE_BUTTON_WHEEL_DOWN)
		if off.is_empty():
			check(body.rig.has_melee("right") and body.rig.melee_variant("right") == "overhead", "solo dagger keeps its wheel-down overhead")
		else:
			check(body.combat.blocking and not body.rig.is_melee(), main + ": dual wheel-down still guards")

func dual_guard() -> void:
	for wheel: MouseButton in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		equip("sword_arming", "dagger_iron")
		observer.apply_loadout(State.build_loadout("sword_arming", "dagger_iron", {}))
		button(MOUSE_BUTTON_LEFT)
		button(wheel)
		check(body.combat.blocking and body.rig.is_blocking() and not body.rig.is_melee(), "dual wheel interrupts the cut with a visible guard")
		observer.apply_animation_state(body.rig.pack_animation_state(body.rig.get_animation_state()))
		check(observer.is_blocking(), "guest renders the dual guard")
		var hp: float = body.health
		var stamina: float = body.stamina
		var defense := body.receive_melee(8.0, 91, body.position + Vector3.FORWARD * 2.0)
		check(defense == Combat.DEFENSE_BLOCK and body.health == hp and is_equal_approx(body.stamina, stamina - Combat.BLOCK_STAMINA), "timed guard stops a front hit and pays stamina")
		check(body.combat.resolve_melee_defense(body.position + Vector3.BACK * 2.0) == Combat.DEFENSE_NONE, "timed guard does not block behind the player")
		clock(0.4)
		button(wheel)
		clock(0.599)
		check(body.combat.blocking, "guard lasts through 0.999 seconds")
		await capture("dual-guard-" + str(wheel))
		clock(0.001)
		check(not body.combat.blocking and not body.rig.is_blocking(), "guard ends at one second; extra notches do not restart it")
		observer.apply_animation_state(body.rig.pack_animation_state(body.rig.get_animation_state()))
		check(not observer.is_blocking(), "guest lowers the expired guard")
		button(MOUSE_BUTTON_LEFT, false)
		clock(2.0)
		button(MOUSE_BUTTON_RIGHT)
		check(body.rig.has_melee("left") and not body.combat.blocking, "RMB still starts the offhand cut")
		button(MOUSE_BUTTON_RIGHT, false)
	equip("sword_arming", "dagger_iron")
	body.stamina = 0.0
	button(MOUSE_BUTTON_WHEEL_UP)
	check(not body.combat.blocking, "an empty stamina pool cannot buy a timed guard")
	body.stamina = body.max_stamina
	check(not controls.apply_action(player_id, "dual_block", Vector3.INF), "host rejects a non-finite guard direction")
	check(controls.apply_action(player_id, "dual_block", Vector3.FORWARD) and body.combat.blocking, "network action uses the same timed guard")
	clock(1.0)
	check(not body.combat.blocking, "network guard has the same one-second limit")

func staff_controls() -> void:
	for item: String in ["staff_fire", "staff_bone"]:
		for wheel: MouseButton in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			equip(item)
			observer.apply_loadout(State.build_loadout(item, "", {}))
			var count := effects.missiles().size()
			var zoom: float = controls.camera_rig.zoom
			button(wheel, true, true)
			check(controls.camera_rig.zoom != zoom and not body.rig.is_melee() and not body.ability.active,
				"staff Ctrl-wheel only zooms")
			controls.camera_rig.zoom = zoom
			button(wheel)
			check(body.rig.has_melee("right") and body.rig.melee_variant("right") == "overhead" and not body.ability.active,
				item + ": either wheel direction swings overhead rather than casting")
			clock(body.rig.melee_seconds("right") * 0.35)
			var progress: float = body.rig.melee_progress_for("right")
			button(wheel)
			check(is_equal_approx(body.rig.melee_progress_for("right"), progress), "wheel cannot restart a busy staff swing")
			observer.apply_animation_state(body.rig.pack_animation_state(body.rig.get_animation_state()))
			check(observer.has_melee("right") and observer.melee_variant("right") == "overhead", "guest renders the staff overhead")
			await capture(item + "-wheel-" + str(wheel))
			clock(body.rig.melee_seconds("right") + 0.01)
			check(effects.missiles().size() == count and not controls._held_attacks.has(body), "missed spell rolls leave an unlatched physical overhead")
			body.combat.stagger_time = 0.5
			button(wheel)
			check(not body.rig.is_melee() and not body.ability.active, "staff wheel cannot bypass stagger")
		equip(item)
		button(MOUSE_BUTTON_LEFT)
		check(body.rig.is_diagonal_swing("right") and not body.ability.active, item + ": left click swings the staff")
		clock(body.rig.melee_seconds("right") * 0.45)
		await capture(item + "-left-swing")
		button(MOUSE_BUTTON_LEFT, false)
		clock(body.rig.melee_seconds("right") + 0.01)
		button(MOUSE_BUTTON_RIGHT)
		check(body.ability.casting_spell and body.ability.active_id == Rules.primary_starter(body.rig)
			and not body.rig.is_melee() and not body.combat.blocking, item + ": right click casts instead of guarding")
		var count := effects.missiles().size()
		clock(body.ability.duration * 0.55 / body.ability.playback_rate)
		await capture(item + "-right-cast")
		button(MOUSE_BUTTON_RIGHT, false)
		clock(body.ability.duration / body.ability.playback_rate + 0.01)
		check(effects.missiles().size() == count + 1 and not controls._held_offhands.has(body), "right-click release finishes one real spell and clears its hold")
		check(not controls.apply_action(player_id, "melee", {"aim": Vector3(0, 1.2, -20), "variant": "stab"}), "staff cannot forge a quick stab")
	equip("sword_arming")
	check(not controls.apply_action(player_id, "cast_down", {"aim": Vector3(0, 1.2, -20), "variant": ""}), "nonstaff cannot forge a held cast")
	if not capture_dir.is_empty():
		equip("staff_bone")
		var hybrid := Player.new()
		body.add_child(hybrid)
		hybrid.bind(body, null, 1, player_id, "staff_bone")
		hybrid.ability_levels = {"spin_slash": 2, "cinder_lance": 1}
		body.ability.roll_sample = func(): return 0.0
		button(MOUSE_BUTTON_LEFT)
		check(body.ability.active_id == "spin_slash", "staff renders its learned two-handed technique")
		clock(body.ability.duration * 0.5 / body.ability.playback_rate)
		await capture("staff-two-hand-spell-procs")
		button(MOUSE_BUTTON_LEFT, false)
		body.combat.stop()
		hybrid.unbind()
		hybrid.free()

func two_handed() -> void:
	for item: String in ["sword_great", "branch_heavy"]:
		for wheel: MouseButton in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			equip(item)
			var base: float = body.rig.melee_damage("right")
			button(wheel)
			check(body.rig.is_melee() and body.rig.melee_variant("right") == "overhead", item + ": both scroll directions commit the overhead")
			check(is_equal_approx(body.combat._swing_state("right").damage, base * 2.0), item + ": committed overhead deals 100% extra damage")
			clock(body.rig.melee_seconds("right") * 0.4)
			await capture(item + "-overhead-" + str(wheel))
			clock(body.rig.melee_seconds("right") + 0.01)
			var request := {"aim": Vector3(0, 1.2, -20), "variant": "stab"}
			check(not controls.apply_action(player_id, "melee", request), item + ": host refuses a forged quick stab")
			check(not controls.apply_action(player_id, "attack_down", request), item + ": held attacks cannot reintroduce quick stab")
			button(MOUSE_BUTTON_LEFT)
			check(body.rig.is_diagonal_swing("right") and is_equal_approx(body.combat._swing_state("right").damage, base), item + ": normal click cuts keep their damage")
			button(MOUSE_BUTTON_LEFT, false)
	# Spears (iron javelin): scroll up thrusts forward, scroll down swings 2x overhead.
	equip("javelin_iron")
	observer.apply_loadout(State.build_loadout("javelin_iron", "", {}))
	var spear_base: float = body.rig.melee_damage("right")
	button(MOUSE_BUTTON_WHEEL_UP)
	check(body.rig.is_melee() and body.rig.melee_variant("right") == "stab", "javelin_iron: wheel-up commits forward thrust")
	check(is_equal_approx(body.combat._swing_state("right").damage, spear_base), "javelin_iron: forward thrust keeps base damage")
	observer.apply_animation_state(body.rig.pack_animation_state(body.rig.get_animation_state()))
	check(observer.has_melee("right") and observer.melee_variant("right") == "stab", "guest renders the spear forward thrust")
	clock(body.rig.melee_seconds("right") * 0.4)
	await capture("javelin_iron-thrust-up")
	clock(body.rig.melee_seconds("right") + 0.01)
	button(MOUSE_BUTTON_WHEEL_DOWN)
	check(body.rig.is_melee() and body.rig.melee_variant("right") == "overhead", "javelin_iron: wheel-down commits overhead")
	check(is_equal_approx(body.combat._swing_state("right").damage, spear_base * 2.0), "javelin_iron: overhead deals 100% extra damage")
	clock(body.rig.melee_seconds("right") * 0.4)
	await capture("javelin_iron-overhead-down")
	clock(body.rig.melee_seconds("right") + 0.01)
	button(MOUSE_BUTTON_LEFT)
	check(body.rig.is_diagonal_swing("right") and is_equal_approx(body.combat._swing_state("right").damage, spear_base), "javelin_iron: normal click cuts keep their damage")
	button(MOUSE_BUTTON_LEFT, false)
	equip("sword_arming")
	button(MOUSE_BUTTON_WHEEL_UP)
	check(body.rig.melee_variant("right") == "stab" and body.rig.is_melee(), "one-handed wheel-up still stabs")

func control_sheet() -> void:
	if capture_dir.is_empty(): return
	var page := Keybinds.new()
	root.add_child(page)
	for width: float in [1100.0, 700.0]:
		page.position = Vector2(20, 20)
		page.size = Vector2(width, 640)
		await process_frame
		check(page._foot.get_minimum_size().x <= page.size.x, "weapon wheel instructions fit the controls page")
		await capture("controls-" + str(int(width)))
	page.free()
	if not capture_dir.is_empty():
		var card := SkillCard.new()
		root.add_child(card)
		card.position = Vector2(30, 30)
		card.compose(SkillCard.ability_entry("fireball", 1, true, true))
		await capture("staff-starter-chances")
		card.free()
