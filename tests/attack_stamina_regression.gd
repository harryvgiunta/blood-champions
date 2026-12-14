extends SceneTree
## Real weapon admission, controller holds, and projectile releases at pool boundaries.
## --capture-dir=PATH renders the actual three-arrow draw and released fan.
const Body = preload("res://scripts/warband/warband_body.gd")
const Controller = preload("res://scripts/warband/possession_controller.gd")
const State = preload("res://scripts/player_state.gd")
const Player = preload("res://scripts/roguelite/run_player.gd")
const Director = preload("res://scripts/roguelite/run_director.gd")
const Archer = preload("res://scripts/archer.gd")
const Combat = preload("res://scripts/combat.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const Stamina = preload("res://scripts/stamina.gd")
const Weapons = preload("res://scripts/roguelite/weapon_registry.gd")
const Thrown = preload("res://scripts/thrown_weapon.gd")
const Spawn = preload("res://scripts/roguelite/blood_spawn.gd")
const Elements = preload("res://scripts/elements.gd")
const Card = preload("res://scripts/warband/skill_card.gd")
const Traits = preload("res://scripts/attack_traits.gd")

class Field extends "res://scripts/warband/world_scene.gd":
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
		set_process_input(false)
		set_process_unhandled_input(false)
	func contains(at: Vector3) -> bool:
		return at.length_squared() < 1600.0
	func _grounded_post(at: Vector3) -> Vector3:
		return Vector3(at.x, 0.0, at.z) # Same plane as the fixture's collision floor.

var world := Field.new()
var controls := Controller.new()
var director := Director.new()
var player := Player.new()
var body: Body
var camera: Camera3D
var player_id := -1
var swings: Array[String] = []
var arrows: Array[Vector3] = []
var throws := 0
var rolls := 0
var failures := 0
var checks := 0
var capture_dir := ""

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("ATTACK_STAMINA_FAIL " + message)

func near(actual: float, expected: float, message: String) -> void:
	check(is_equal_approx(actual, expected), "%s: %.6f expected %.6f" % [message, actual, expected])

func clear_arrows() -> void:
	for arrow in world.projectiles:
		if is_instance_valid(arrow): arrow.free()
	world.projectiles.clear()

func equip(main: String, off := "", discount := 0) -> void:
	controls._end_attacks(body)
	body.revive()
	body.teleport_to(Vector3.ZERO, 0.0)
	body.rig.apply_loadout(State.build_loadout(main, off, {}))
	player.engine.replace_stacks({"efficient_attacks": discount} if discount > 0 else {})
	player.set_weapon(main)
	player.apply_stats()
	body.ability.roll_sample = func() -> float:
		rolls += 1
		return 1.0
	body.combat.set_motion(Vector3.ZERO, false, true)
	body.combat.set_aim(Vector3(0, 1.3, -20))
	body.stamina = 100.0
	clear_arrows()
	swings.clear()
	arrows.clear()
	throws = 0
	rolls = 0

func advance(seconds: float, held := false) -> void:
	var remaining := seconds
	while remaining > 0.000001:
		var dt := minf(remaining, 1.0 / 120.0)
		body.rig.advance_animation(dt)
		body.ability.advance(dt)
		body.combat.advance(dt)
		if held:
			controls._step_attack(body)
			controls._step_attack(body, false, "left")
		remaining -= dt

func press(right: bool, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT if right else MOUSE_BUTTON_LEFT
	event.pressed = down
	if down: controls._mouse_press(event)
	else: controls._mouse_release(event)

func capture(label: String, released := false) -> void:
	if capture_dir.is_empty(): return
	camera.fov = 42.0
	camera.global_position = Vector3(1.8, 1.9, -1.8) if not released else Vector3(2.5, 2.0, 0.5)
	camera.look_at(Vector3(0, 1.1, -0.5 if not released else -2.0))
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(capture_dir.path_join(label + ".png")) == OK,
		"saved real volley image " + label)

func box(size: Vector3, at: Vector3) -> StaticBody3D:
	var wall := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	wall.add_child(collider)
	wall.position = at
	world.add_child(wall)
	return wall

func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="): capture_dir = arg.trim_prefix("--capture-dir=")
	if not capture_dir.is_empty():
		check(DisplayServer.get_name() != "headless", "captures require a renderer")
		DirAccess.make_dir_recursive_absolute(capture_dir)
	root.add_child(world)
	current_scene = world
	box(Vector3(80, 1, 80), Vector3(0, -0.5, 0))
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(80, 80)
	ground.mesh = plane
	world.add_child(ground)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, 20, 0)
	world.add_child(light)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("283941")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_energy = 0.6
	world.add_child(environment)
	camera = Camera3D.new()
	world.add_child(camera)
	var band = root.get_node("Warband")
	band.save_path = "user://attack_stamina_regression.json"
	band.reset_state()
	player_id = band.ensure_host_player()
	world.add_child(controls)
	controls.setup(band, camera, world)
	controls.auto_simulate = false
	world.controller = controls
	world._build_abilities()
	controls.camera_rig.set_process(false)
	world.warband = band
	body = controls.spawn_player(1, player_id, Vector3.ZERO, true)
	body.set_physics_process(false)
	body.set_process(false)
	body.rig.set_physics_process(false)
	world._wire_projectiles(body)
	body.rig.melee_started.connect(func(hand: String): swings.append(hand))
	body.combat.shot.connect(func(_at, direction, _speed, _charge): arrows.append(direction))
	body.combat.thrown.connect(func(_at, _direction, _speed, _charge, _weapon, _index): throws += 1)
	world.child_entered_tree.connect(func(node):
		if node is RigidBody3D or node.get_script() == preload("res://scripts/arrow.gd"):
			node.set_physics_process(false))
	body.add_child(player)
	player.set_physics_process(false)
	director.world = world
	director.stage = world
	director.run_active = true
	director.run_seed = 123
	director.players[1] = player
	player.bind(body, director, 1, player_id, "sword_arming")
	controls.camera_rig.yaw = 0.0
	controls.camera_rig.pitch = -0.04
	for i in 20: controls.camera_rig.update(0.05)
	await physics_frame
	await physics_frame
	melee_families()
	dual_hands()
	bows_and_throws()
	await throw_arsenal()
	await throw_upgrades()
	await preload("res://tests/skill_checks.gd").exercise(self)
	await volley()
	held_exhaustion()
	earned_repeats()
	replica_and_ai()
	await cover_release()
	wearable_stamina()
	wearable_power()
	controls._end_attacks(body)
	player.unbind()
	director.free()
	clear_arrows()
	world.queue_free()
	await process_frame
	await process_frame
	await root.get_node("Audio").finish_playback()
	if FileAccess.file_exists(band.save_path): DirAccess.remove_absolute(ProjectSettings.globalize_path(band.save_path))
	print("ATTACK_STAMINA_REGRESSION checks=", checks, " failures=", failures)
	quit(int(failures != 0))

func wearable_stamina() -> void:
	equip("sword_short", "focus_skull_death")
	var kit := State.build_loadout("sword_short", "focus_skull_death", {})
	kit["gear_stats"] = {"power": 6, "stamina": 40, "stamina_regen": 0.10,
		"attack_speed": 0.5, "move_speed": 0.5, "stamina_on_kill": 99}
	body.stamina = 37.0
	body.rig.apply_loadout(kit)
	body.rig.apply_loadout(kit)
	player.apply_stats()
	near(body.stamina, 37.0, "re-dressing gives no free stamina")
	near(body.max_stamina, Stamina.MAX + 40.0, "re-dressing adds capacity only once")
	near(body.rig.move_scale(), 1.0, "run movement isn't applied again by the rig")
	near(body.trinket_stats.attack_speed, 0.0, "run rate isn't a trinket bonus")
	near(body.trinket_stats.stamina_on_kill, 150.0, "worn skull keeps its own effect")
	# A reused sum, a focus refresh and a hand snapshot must not change the pool.
	kit.gear_stats.clear()
	body.apply_trinkets({"off": "focus_skull_life"})
	near(body.trinket_stats.heal_on_kill, 15.0, "focus changes independently of gear")
	body.stamina = Stamina.MAX + 5.0
	Body.SeatLoadout.restore_hands(body.rig, Body.SeatLoadout.pack_hands("sword_arming", "", -1))
	near(body.rig.melee_damage("right"), 38.0 + 6.0, "hand refresh retains gear power once")
	body._resolve_motion(0.5, 1, Vector3.ZERO)
	near(body.stamina, Stamina.MAX + 5.0 + 0.5 * Stamina.REGEN_PER_SECOND * 1.10,
		"live idle recovery uses fractional regen above the old cap")
	body.rig.apply_loadout(State.build_loadout("sword_arming", "", {}))
	near(body.max_stamina, Stamina.MAX, "plain dress removes capacity")
	near(body.stamina, Stamina.MAX, "removal immediately clamps the current pool")
	near(body.rig.melee_damage("right"), 38.0, "plain dress removes power")
	body.stamina = 10.0
	body._resolve_motion(0.5, 2, Vector3.ZERO)
	near(body.stamina, 10.0 + 0.5 * Stamina.REGEN_PER_SECOND, "plain dress restores normal recovery")

func wearable_power() -> void:
	equip("sword_short", "dagger_iron")
	var rig: Archer = body.rig
	var kit := State.build_loadout("sword_short", "dagger_iron", {})
	kit["gear_stats"] = {"power": 5.0}
	rig.apply_loadout(kit)
	rig.trinket_stats.melee_damage = 0.25
	near(rig.swing_damage("right"), (30.0 + 5.0) * 1.25, "power joins the main blade base")
	near(rig.swing_damage("left"), (14.0 + 5.0) * 1.25, "off hand gets its own powered base")
	near(Combat.throw_damage(rig), 2.0 * (30.0 + 5.0) * 1.25, "throw doubles one powered main hit")
	near(Rules.damage_for(Rules.by_id("quick_cut"), rig), (30.0 + 5.0) * 1.25 * 0.8,
		"melee skill shares include power before scaling")
	kit = State.build_loadout("bow_short", "", {})
	kit["gear_stats"] = {"power": 5.0}
	rig.apply_loadout(kit)
	near(Combat.bow_damage(rig, 0.5, 3.0), (35.0 + 5.0 + 3.0) * 0.5, "draw scales gear and shot bonus together")
	near(Rules.damage_for(Rules.by_id("barrage"), rig), (30.0 + 5.0) * 0.5, "each barrage arrow gets its share")
	kit = State.build_loadout("xbow_heavy", "", {})
	kit["gear_stats"] = {"power": 5.0}
	rig.apply_loadout(kit)
	near(Combat.bow_damage(rig, 0.0), 90.0 + 5.0, "crossbow gets full power without a draw")
	near(Combat.throw_damage(rig), 2.0 * (90.0 + 5.0), "thrown crossbow doubles its powered shot")

	equip("staff_fire")
	kit = State.build_loadout("staff_fire", "", {})
	kit["gear_stats"] = {"power": 5.0}
	rig.apply_loadout(kit)
	rig.trinket_stats.spell_damage = 0.2
	near(rig.melee_damage("right"), (20.0 + 5.0) * Archer.STAFF_MELEE_WEIGHT, "physical staff keeps its melee share")
	near(Rules.damage_for(Rules.by_id("fire_ray"), rig), (50.0 + 5.0) * 1.2, "beam scales powered DPS")
	near(Rules.damage_for(Rules.by_id("ember_ward"), rig), 0.0, "power does not turn a ward into a strike")
	world.abilities.bind_body(body)
	player.ability_levels["fireball"] = 2
	check(body.combat.begin_staff(), "powered staff begins its starter")
	var expected: float = (50.0 + 5.0) * 1.2 * 0.72 * Rules.proc_power("fireball", 2) * player.active_profile().damage_mult
	body.ability.advance(0.51 / body.ability.playback_rate)
	var bolts: Array = world.abilities.missiles()
	check(bolts.size() == 1, "starter releases one live projectile")
	for bolt in bolts:
		near(bolt.damage, expected, "fireball gets power once before share, rank and run profile")
		bolt.free()
	body.ability.reset()

func melee_families() -> void:
	for row in [["dagger_iron", 8.0], ["dagger_ironwood", 8.0], ["dagger_throwing", 8.0],
		["sword_arming", 14.0], ["sword_short", 14.0], ["sword_makeshift", 14.0],
		["hatchet_makeshift", 14.0], ["club_makeshift", 14.0], ["sword_great", 24.0],
		["branch_heavy", 24.0], ["staff_fire", 24.0], ["staff_bone", 24.0]]:
		for variant: String in ["diagonal_right", "diagonal_left", "overhead", "stab", "rising_return", "hewing_cut"]:
			equip(row[0])
			if not body.rig.accepts_melee_variant("right", variant): continue
			for margin: float in [-0.01, 0.0, 5.0]:
				equip(row[0])
				body.stamina = row[1] + margin
				var accepted: bool = body.combat.begin_melee("right", variant)
				var label := "%s/%s/%s" % [row[0], variant, margin]
				check(accepted == (margin >= 0.0), label + " admits only affordable swings")
				near(body.stamina, margin if accepted else row[1] + margin, label + " pays exactly once")
				if not accepted:
					check(swings.is_empty() and rolls == 0 and not body.ability.active and body.rig.phase == "READY",
						label + " denied attack has no contact/proc/recovery")
				else:
					var pool: float = body.stamina
					check(not body.combat.begin_melee("right", variant), label + " cannot skip recovery")
					advance(2.5)
					near(body.stamina, pool, label + " cues and refusal do not recharge")
					check(swings == ["right"], label + " emits one physical swing")
	for row in [["dagger_iron", 4.0], ["sword_arming", 7.0], ["sword_great", 12.0], ["staff_fire", 12.0]]:
		equip(row[0], "", 10)
		body.stamina = row[1]
		check(body.combat.begin_melee("right", "diagonal_right"), row[0] + " accepts exact half-price stamina")
		near(body.stamina, 0.0, row[0] + " receives attack-cost discount")
	equip("sword_arming")
	body.combat.stagger_time = 0.5
	check(not body.combat.begin_melee(), "stagger denies admission")
	near(body.stamina, 100.0, "stagger is free")
	body.combat.stagger_time = 0.0
	check(not body.combat.begin_melee("right", "not_a_variant"), "invalid variant is rejected")
	near(body.stamina, 100.0, "invalid variant is free")
	body.stamina = 14.0
	body.ability.roll_sample = func() -> float: return 0.0
	check(body.combat.begin_melee("right", "diagonal_right") and body.rig.is_melee() and not body.ability.active,
		"unaffordable replacement retains the paid basic swing")
	near(body.stamina, 0.0, "basic attack is paid before a replacement roll")

func dual_hands() -> void:
	for kit in [["sword_arming", "dagger_iron", 14.0, 8.0], ["dagger_iron", "sword_short", 8.0, 14.0],
		["dagger_iron", "dagger_throwing", 8.0, 8.0], ["sword_arming", "sword_short", 14.0, 14.0]]:
		for hand: String in ["right", "left"]:
			var cost: float = kit[2] if hand == "right" else kit[3]
			for margin: float in [-0.01, 0.0, 3.0]:
				equip(kit[0], kit[1])
				body.stamina = cost + margin
				check(body.combat.begin_melee(hand, "diagonal_right") == (margin >= 0.0), "%s %s checks its own hand cost" % [kit, hand])
				near(body.stamina, margin if margin >= 0.0 else cost + margin, "dual hand exact debit/refusal")
		equip(kit[0], kit[1])
		body.stamina = kit[2] + kit[3]
		check(body.combat.begin_melee("right", "diagonal_right") and body.combat.begin_melee("left", "diagonal_left"),
			"dual hands can overlap when both are affordable")
		near(body.stamina, 0.0, "overlapping hands pay separately")

func bows_and_throws() -> void:
	for item: String in ["bow_short", "bow_recurve", "bow_long", "xbow_heavy", "xbow_auto"]:
		for margin: float in [-0.01, 0.0, 5.0]:
			equip(item)
			if body.rig.is_crossbow():
				body.stamina = 12.0 + margin
				check(body.combat.begin_draw() == (margin >= 0.0), item + " pays on press")
			else:
				check(body.combat.begin_draw(), item + " begins unpaid draw")
				near(body.stamina, 100.0, "drawing itself is free")
				advance(body.rig.charge_seconds())
				body.stamina = 12.0 + margin
				body.combat.release_draw()
			check(arrows.size() == (1 if margin >= 0.0 else 0), item + " rechecks affordability at release")
			near(body.stamina, margin if margin >= 0.0 else 12.0 + margin, item + " release debit")
			body.combat.release_draw()
			near(body.stamina, margin if margin >= 0.0 else 12.0 + margin, "duplicate release cannot debit")
			if margin < 0.0: check(body.rig.phase == "READY" and rolls == 0, "unpaid release has no proc or recovery")
		equip(item)
		if body.rig.is_crossbow():
			check(body.combat.begin_draw() and arrows.size() == 1, item + " tap fires immediately")
			body.combat.stop_for_action()
			check(not body.combat.begin_draw() and arrows.size() == 1, "stopping cannot skip reload")
			near(body.stamina, 88.0, "stopping does not refund or charge twice")
			continue
		check(body.combat.begin_draw(), "cancellable draw starts")
		advance(body.rig.charge_seconds() * 0.5)
		body.combat.stop_for_action()
		body.combat.release_draw()
		near(body.stamina, 100.0, item + " cancellation is free")
		check(arrows.is_empty() and body.rig.phase == "READY", "cancelled draw has no arrow or recovery")
	for row in [["dagger_iron", 8.0], ["sword_arming", 14.0], ["sword_great", 24.0],
		["staff_fire", 24.0], ["bow_recurve", 12.0], ["xbow_auto", 12.0]]:
		for margin: float in [-0.01, 0.0, 4.0]:
			equip(row[0])
			body.stamina = row[1] + margin
			check(body.combat.begin_throw() == (margin >= 0.0), row[0] + " press checks throw cost")
			check(throws == (1 if margin >= 0.0 else 0), row[0] + " launches immediately if affordable")
			near(body.stamina, margin if margin >= 0.0 else row[1] + margin, "throw debits once")
			if margin >= 0.0: body.combat.advance(5.0)
			else: check(body.combat.can_throw(), "unpaid throw does not start cooldown")

## Compare the real basic hit with a T tap, including both sorts of flat bonus,
## weapon-specific and conditional upgrades, crit rolls and the profile scale.
func throw_arsenal() -> void:
	world.roguelite = director
	var key := InputEventKey.new()
	key.keycode = KEY_T
	for id in Weapons.all_ids():
		equip(id, "sword_short" if id == "dagger_throwing" else "")
		var rig = body.rig
		var bow: bool = rig.weapon == "bow"
		var mods := {"heavy_caliber": 1, "blood_high": 2, "lucky_charm": 10}
		if bow: mods.merge({"spiral_shot": 2, "broadhead": 3, "split_shot": 1})
		else: mods.merge({"sharp_claws": 2, "time_claws": 1})
		player.engine.replace_stacks(mods)
		player.apply_stats()
		rig.trinket_stats = {"flat_ranged": 4.0, "ranged_damage": 0.15, "flat_melee": 3.0, "melee_damage": 0.25}
		var rng_state: int = player.engine.rng.state
		var expected: float
		var critical: bool
		if bow:
			check(body.combat.begin_draw(), id + " starts a normal shot")
			rig.advance_animation(rig.charge_seconds() + 0.01)
			body.combat.release_draw()
			expected = world.projectiles[0].damage
			critical = world.projectiles[0].crit
			clear_arrows()
		else:
			check(body.combat.begin_melee("right", "diagonal_right"), id + " starts a normal cut")
			var swing: Dictionary = body.combat._swing_state("right")
			expected = swing.damage
			critical = swing.crit
		rig.advance_animation(4.0)
		body.combat.advance(4.0)
		player.engine.rng.state = rng_state
		var held: Node3D = rig.main_hand_prop()
		key.pressed = true
		controls._command(key)
		check(rig.phase == "T_RELEASE" and throws == 1 and world.projectiles.size() == 1, id + " launches on T down")
		key.pressed = false
		controls._input(key)
		check(throws == 1 and world.projectiles.size() == 1 and world.projectiles[0] is Thrown,
			id + " tap releases just the weapon, no extra arrows or spells")
		if world.projectiles.is_empty(): continue
		var shot: Thrown = world.projectiles[0]
		check(shot.weapon == State.ITEMS[id].kind and shot.weapon_index == State.ITEMS[id].index
			and shot._visual.get_script() == held.get_script() and not held.visible, id + " keeps the equipped model")
		var base := 24.0 if shot.weapon in ["bow", "staff"] else float(rig.profile_for_hand("right").throw_speed)
		near(shot.velocity.length(), base * 2.0, id + " launches at full speed")
		near(shot.damage, expected * 2.0, id + " doubles the modified basic attack")
		check(shot.crit == critical and expected > 0, id + " uses one normal crit roll")
		if not capture_dir.is_empty() and id in ["staff_bone", "bow_long", "xbow_heavy"]:
			shot.set_physics_process(false)
			shot._fly(0.045)
			await capture(id + "-flight", true)
			rig.advance_animation(0.52)
			await capture(id + "-return")
		body.combat.advance(5.0)
	world.roguelite = null
	equip("throwing_axe")
	check(body.combat.begin_throw(), "first throw available")
	var after := body.stamina
	body.rig.advance_animation(2.0)
	body.combat.advance(2.0)
	check(not body.combat.begin_throw(), "returned weapon cannot bypass cooldown")
	near(body.stamina, after, "blocked throw is free")
	equip("bow_short")
	check(body.combat.begin_draw(), "cooldown does not block ordinary attacks")
	body.combat.stop_for_action()
	body.combat.advance(2.99)
	check(not body.combat.begin_throw(), "weapon swap cannot bypass five seconds")
	body.combat.advance(0.01)
	check(body.combat.begin_throw(), "throw available exactly five seconds after release")
	body.combat.stop_for_action()
	check(not body.combat.can_throw(), "stopping cannot refund an instant throw")
	body.combat.advance(5.0)

func throw_enemy(at: Vector3) -> Spawn:
	var enemy := Spawn.new()
	enemy.configure({"form": 0}, 10.0, 1.0, 1.0)
	enemy.position = at
	world.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.max_health = 10000.0
	enemy.health = enemy.max_health
	director._mobs.append(enemy)
	director._mob_specs[enemy.get_instance_id()] = {"kind": "blood_spawn"}
	return enemy

func throw_upgrades() -> void:
	world.roguelite = director
	equip("sword_short")
	var rng := RandomNumberGenerator.new()
	for id in ["heavy_throw", "cold_throw", "fire_throw", "nature_throw", "quick_throw", "double_throw", "triple_throw", "melee_throw"]:
		check(player.take_mod(id).ok, "armed player can take " + id)
		var card := Card.mod_entry(id, 1, player.engine, "sword")
		check(card.icon != null and card.active and not card.stats.is_empty(), id + " shows its effect in inventory")
	near(player.engine.stat("melee_throw_chance"), 0.05, "one Reflex Throw rank rolls 5%")
	var enemy := throw_enemy(Vector3(2, 0, 0))
	await physics_frame
	await physics_frame
	var normal: float = body.rig.melee_damage("right") * player.active_profile().damage_mult
	for count in [1, 2, 3]:
		# One ordinary crit roll, then triples first, otherwise doubles.
		for roll in 4096:
			rng.seed = roll
			rng.randf()
			var outcome := 3 if rng.randf() < 0.05 else (2 if rng.randf() < 0.10 else 1)
			if outcome == count:
				player.engine.rng.seed = roll
				break
		var before := body.stamina
		check(controls.apply_action(player_id, "throw", {"aim": Vector3(0, 1, -15), "shot_seq": 40 + count}), "host accepts throw press")
		check(world.projectiles.size() == count and player.throw_charges == 0, "one charge for %d simultaneous items" % count)
		near(body.stamina, before - 14.0, "one stamina cost per volley")
		var cooldown: float = 5.0 * (1.0 + 0.20 * count - 0.10)
		near(body.combat.throw_cooldown, cooldown, "each Heavy Skill adds 20% of base; Quick Skill subtracts 10%")
		var headings: Array[Vector3] = []
		for shot in world.projectiles:
			near(shot.damage, normal * 2.0 * (count + 1), "Heavy Throw adds 100% per rank to every item")
			check(shot.shot_seq == (40 + count if headings.is_empty() else 0), "only the aimed projectile reconciles a guest prediction")
			check(not headings.has(shot.velocity), "extra items spread apart")
			headings.append(shot.velocity)
		if count == 3 and not world.projectiles.is_empty():
			var primary: Thrown = world.projectiles[0]
			primary._apply_body_hit(enemy, enemy.get_aim_position(), false)
			var marks := int(enemy.get_meta(Elements.MARKS, 0))
			for element in [Elements.ICE, Elements.FIRE, Elements.NATURE, Elements.PHYSICAL]:
				check(Elements.count(marks, element) == 1, "throw applies " + element)
			director.elements.clear()
			primary._splash(enemy.get_aim_position(), -1)
			marks = int(enemy.get_meta(Elements.MARKS, 0))
			for element in [Elements.ICE, Elements.FIRE, Elements.NATURE]:
				check(Elements.count(marks, element) == 1, "shockwave applies " + element)
			director.elements.clear()
			if not capture_dir.is_empty():
				var panel := Card.new()
				panel.compose(Card.mod_entry("quick_throw", 1, player.engine, "sword"))
				world.add_child(panel)
				for shot in world.projectiles:
					shot.set_physics_process(false)
					shot._fly(0.05)
				await capture("triple-throw", true)
				panel.free()
		if count < 3: player.take_mod("heavy_throw")
		clear_arrows()
		advance(cooldown)
		director._tick_throw_regen(cooldown)
	player.engine.replace_stacks({"quick_throw": 10, "melee_throw": 1, "double_throw": 10})
	body.stamina = 100.0
	check(body.combat.begin_throw(), "maximum Quick Throw starts")
	near(body.combat.throw_cooldown, 0.25, "cooldown cannot go below a quarter second")
	advance(0.24)
	director._tick_throw_regen(0.24)
	check(not body.combat.begin_throw(), "quarter-second floor blocks early presses")
	advance(0.01)
	director._tick_throw_regen(0.01)
	check(body.combat.begin_throw(), "one-charge weapon can actually rethrow at 0.25s during follow-through")
	clear_arrows()
	advance(1.5)
	director._tick_throw_regen(1.5)
	check(body.combat.begin_melee(), "a real swing owns the hands")
	near(body.combat._swing_state("right").damage, normal, "Throw bonuses do not affect ordinary swings")
	for roll in 4096:
		rng.seed = roll
		if rng.randf() < 0.05:
			player.engine.rng.seed = roll
			break
	var state: int = player.engine.rng.state
	var aim: Vector3 = body.combat.aim_point
	body.note_attack_landed(enemy, "right", 0.0, false, Traits.Hit.MELEE)
	player.hit_hook().call(enemy, enemy.get_aim_position(), 10.0, false, 1.0)
	check(world.projectiles.is_empty() and player.engine.rng.state == state, "blocked and projectile hits cannot trigger throws")
	body.combat.throw_cooldown = 0.1
	body.note_attack_landed(enemy, "right", 10.0, true, Traits.Hit.MELEE)
	check(world.projectiles.is_empty() and player.engine.rng.state == state, "cooldown prevents the melee roll")
	body.combat.throw_cooldown = 0.0
	var stamina := body.stamina
	enemy.position.x = 15.0
	body.note_attack_landed(enemy, "right", 10.0, true, Traits.Hit.MELEE)
	check(world.projectiles.is_empty() and body.stamina == stamina and body.combat.throw_cooldown == 0.0, "no nearby enemy costs nothing")
	enemy.position.x = 2.0
	var closer := throw_enemy(Vector3(0, 0, 1.5))
	var farthest := throw_enemy(Vector3(-12, 0, 0))
	player.engine.rng.state = state
	body.note_attack_landed(enemy, "right", 10.0, true, Traits.Hit.MELEE)
	check(world.projectiles.size() == 2 and body.rig.is_melee() and body.combat.aim_point == aim, "Reflex Throw uses volley upgrades without cancelling or turning the swing")
	near(body.stamina, stamina - 14.0, "triggered throw pays once")
	near(body.combat.throw_cooldown, 0.25, "triggered throw starts the shared cooldown")
	if not world.projectiles.is_empty():
		var first: Thrown = world.projectiles[0]
		check(first.velocity.normalized().dot(first.global_position.direction_to(farthest.get_aim_position())) > 0.999,
			"Reflex Throw aims at the farthest other enemy, including one exactly 12 m away")
	farthest.alive = false
	check(director.reflex_throw_target(body.global_position, enemy) == closer,
		"a nearer enemy still beats the original victim when the distant one dies")
	closer.replica = true
	check(director.reflex_throw_target(body.global_position, enemy) == enemy,
		"Reflex Throw ignores replicas and falls back to the live melee victim")
	clear_arrows()
	director.elements.clear()
	director._mobs.clear()
	director._mob_specs.clear()
	farthest.free()
	closer.free()
	enemy.free()
	advance(1.5)
	world.roguelite = null

func volley() -> void:
	for discount in [0, 1, 5, 10]:
		equip("bow_short", "", discount)
		var cost: float = 36.0 * (1.0 - 0.05 * discount)
		body.stamina = cost
		body.ability.roll_sample = func() -> float:
			rolls += 1
			return 0.0
		press(true, true)
		check(body.rig.nock_arrows() == 3 and body.rig.phase == "DRAWING", "RMB starts exactly three visible nocks")
		check(not controls.apply_action(player_id, "nock", 1) and body.rig.nock_arrows() == 3,
			"wheel cannot enlarge RMB's exact triple volley")
		near(body.stamina, cost, "RMB draw reserves no stamina")
		advance(body.rig.charge_seconds() + 0.01)
		if discount == 0: await capture("rmb-three-nocked")
		controls._step_attack(body, false, "left")
		check(arrows.size() == 3 and world.projectiles.size() == 3 and rolls == 0 and not body.ability.active,
			"RMB guarantees three actual basic projectiles, not a replacement proc")
		near(body.stamina, 0.0, "triple volley costs three discounted single shots")
		check(is_equal_approx(body.rig.last_arrow_damage_scale, 0.8), "triple keeps existing 80 percent per-arrow damage")
		if arrows.size() == 3:
			check(absf(rad_to_deg(arrows[0].angle_to(arrows[1])) - 3.0) < 0.01
				and absf(rad_to_deg(arrows[1].angle_to(arrows[2])) - 3.0) < 0.01, "triple uses existing symmetric fan")
		if discount == 0:
			for arrow in world.projectiles: arrow._physics_process(0.035)
			await capture("rmb-three-released", true)
		advance(2.0, true)
		check(arrows.size() == 3 and body.rig.phase == "READY", "exhausted RMB cannot start another volley")
		body.stamina = cost
		controls._step_attack(body, false, "left")
		advance(body.rig.charge_seconds() + 0.01, true)
		check(arrows.size() == 6, "held RMB resumes with one full volley when stamina recovers")
		near(body.stamina, 0.0, "resumed volley is paid again")
		press(true, false)
	equip("bow_short")
	body.stamina = 35.99
	press(true, true)
	check(body.rig.phase == "READY" and arrows.is_empty(), "triple preflight refuses a pool below 36")
	press(true, false)
	near(body.stamina, 35.99, "refused volley costs nothing")
	equip("bow_short")
	press(false, true)
	press(true, true)
	advance(body.rig.charge_seconds() + 0.01, true)
	check(arrows.size() == 3, "both pressed share one bow stream with RMB priority")
	near(body.stamina, 64.0, "both pressed do not double-charge")
	press(true, false)
	advance(body.rig.release_seconds() + body.rig.recover_seconds() + 0.02, true)
	check(body.rig.nock_arrows() == 1 and body.rig.phase == "DRAWING", "RMB up resumes still-held LMB without stale triple mode")
	advance(body.rig.charge_seconds() + 0.01, true)
	check(arrows.size() == 4, "resumed LMB releases only one arrow")
	near(body.stamina, 52.0, "resumed LMB pays only one arrow")
	press(false, false)

func held_exhaustion() -> void:
	equip("dagger_iron")
	body.stamina = 16.0
	press(false, true)
	advance(3.0, true)
	check(swings.size() == 2 and body.rig.phase == "READY", "held melee stops at exhaustion after its two paid swings")
	near(body.stamina, 0.0, "held retries never drive stamina negative")
	body.stamina = 7.99
	advance(0.1, true)
	check(swings.size() == 2, "partial recovery cannot buy another swing")
	body.stamina = 8.0
	controls._step_attack(body)
	check(swings.size() == 3, "held melee resumes at exact recovered affordability")
	near(body.stamina, 0.0, "resumed melee pays again")
	press(false, false)
	advance(2.0, true)
	check(swings.size() == 3, "release does not restart the exhausted stream")

func earned_repeats() -> void:
	for row in [["dagger_iron", 8.0], ["sword_arming", 14.0], ["sword_great", 24.0], ["staff_fire", 24.0], ["bow_short", 12.0]]:
		equip(row[0])
		body.combat.staff_melee = body.rig.staff_active
		body.stamina = 0.0
		player.queue_extra_attacks(1)
		player.extra_attacks.advance(player, 0.0)
		check(swings.is_empty() and arrows.is_empty() and not player.extra_attacks.active and player.extra_attacks.pending == 1,
			row[0] + " earned repeat waits for affordable admission")
		body.stamina = row[1]
		player.extra_attacks.advance(player, 0.0)
		if body.rig.weapon == "bow":
			advance(body.rig.charge_seconds() + 0.01)
			player.extra_attacks.advance(player, 0.0)
		check(arrows.size() + swings.size() == 1, row[0] + " earned repeat uses normal paid attack path")
		near(body.stamina, 0.0, row[0] + " earned repeat spends its own cost")
		advance(2.0)
		player.extra_attacks.advance(player, 0.0)
		check(player.extra_attacks.pending == 0 and not player.extra_attacks.active, "paid repeat finishes without another debit")

func replica_and_ai() -> void:
	equip("sword_arming")
	body.authoritative = false
	check(not body.combat.begin_melee(), "replica refuses melee admission")
	check(not controls.apply_action(player_id, "volley_down", {"aim": Vector3.FORWARD * 20, "variant": ""}), "remote path rejects non-authoritative body")
	near(body.stamina, 100.0, "replica does not spend")
	body.authoritative = true
	equip("bow_short")
	check(controls.apply_action(player_id, "volley_down", {"aim": Vector3(0, 1.3, -20), "variant": ""}), "host accepts remote volley edge")
	check(controls.apply_action(player_id, "volley_down", {"aim": Vector3(0, 1.3, -20), "variant": ""}), "duplicate remote edge is idempotent")
	advance(body.rig.charge_seconds() + 0.01, true)
	check(arrows.size() == 3, "duplicate remote edge makes one triple volley")
	near(body.stamina, 64.0, "remote volley pays exactly once on host")
	controls.apply_action(player_id, "volley_up", Vector3(0, 1.3, -20))
	advance(2.0, true)
	check(arrows.size() == 3, "remote up ends repeated fire")
	equip("bow_short")
	body.authoritative = false
	check(not body.combat.begin_draw(), "replica refuses bow admission")
	body.rig.begin_draw() # A snapshot may already show a draw, but cannot authorize its release.
	body.combat.release_draw()
	check(arrows.is_empty() and body.rig.phase == "READY", "replica's presented draw cannot release a projectile")
	near(body.stamina, 100.0, "replica bow never pays")
	body.authoritative = true
	equip("dagger_iron")
	body.authoritative = false
	check(not body.combat.begin_throw(), "replica refuses thrown admission")
	check(throws == 0 and body.rig.phase == "READY", "replica cannot launch a throw")
	near(body.stamina, 100.0, "replica thrown weapon never pays")
	body.authoritative = true
	check(body.combat.begin_throw(), "authority can throw on press")
	body.combat.stop_for_action()
	near(body.stamina, 92.0, "stopping after launch cannot refund the throw")
	check(throws == 1, "stopping after launch cannot repeat the throw")
	var ai_rig := Archer.new()
	world.add_child(ai_rig)
	ai_rig.set_physics_process(false)
	var ai_combat := Combat.new()
	world.add_child(ai_combat)
	ai_combat.setup(ai_rig, Vector3(0, 1.3, -20))
	ai_rig.apply_loadout(State.build_loadout("sword_arming", "", {}))
	check(ai_combat.begin_melee(), "shared nonhuman rig still swings without a player stamina pool")
	ai_combat.stop_for_action()
	ai_rig.apply_loadout(State.build_loadout("bow_short", "", {}))
	var ai_shots: Array[float] = []
	ai_combat.shot.connect(func(_at, _dir, _speed, charge): ai_shots.append(charge))
	check(ai_combat.begin_draw(), "shared nonhuman bow still draws without stamina")
	ai_combat.release_draw()
	check(ai_shots.size() == 1, "shared nonhuman bow still releases")
	ai_combat.free()
	ai_rig.free()

func cover_drive(frames: int) -> void:
	for i in frames:
		await physics_frame
		body.input_age = 0.0
		body.step(1.0 / 60.0, [body])
		body.rig.advance_animation(1.0 / 60.0)

func cover_release() -> void:
	equip("bow_short")
	var wall := box(Vector3(4, 1.0, 1.5), Vector3(0, 0.5, 0))
	body.teleport_to(Vector3(0, 0, 1.7), 0.0)
	await cover_drive(30)
	# Enter upright and draw immediately; this case owns payment/aim confirmation,
	# while cover_movement_regression owns crouch-to-peek collision transitions.
	check(body.cover.try_enter(Vector3.FORWARD), "cover cost fixture attaches to real low wall")
	check(body.combat.begin_draw(), "cover draw starts without paying")
	await cover_drive(24)
	advance(body.rig.charge_seconds())
	check(body.combat._cover_shaft_clear(), "cover cost fixture has an unobstructed drawn shaft")
	check(body.cover.peeking, "cover shot physically exposes before payment (active=%s, low=%s, phase=%s, grounded=%s, exposure=%s, crouch=%.2f)" % [
		body.cover.active, body.cover.low, body.rig.phase, body.combat.grounded,
		body.combat.wants_cover_exposure(), body.cover.crouch_amount])
	body.combat.cover_aim_ready = false
	var before: float = body.stamina
	body.combat.release_draw()
	body.combat.release_draw()
	check(body.combat._release_pending and arrows.is_empty(), "pending cover shot waits for confirmed aim")
	near(body.stamina, before, "pending cover release has not spent")
	body.combat.cover_aim_ready = true
	body.combat._try_cover_release(0.0)
	check(arrows.size() == 1, "exposed confirmed cover shot releases once")
	near(body.stamina, before - 12.0, "pending cover shot pays at actual release")
	body.combat._try_cover_release(1.0)
	body.combat.release_draw()
	near(body.stamina, before - 12.0, "completed cover shot cannot charge twice")
	advance(2.0)
	check(body.combat.begin_draw(), "second cover draw starts")
	advance(body.rig.charge_seconds())
	var obstruction := box(Vector3(0.15, 0.15, 0.15), body.rig.active_bow.get_nock_position())
	await physics_frame
	await physics_frame
	before = body.stamina
	var count := arrows.size()
	body.combat.release_draw()
	body.combat._try_cover_release(0.2)
	check(arrows.size() == count and not body.combat._release_pending, "blocked shaft cancels pending shot without emission")
	near(body.stamina, before, "blocked geometry costs no stamina")
	obstruction.free()
	wall.free()
