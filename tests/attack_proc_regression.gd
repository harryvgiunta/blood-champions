extends SceneTree
## Drive the same admission, performance, collision and missile paths as a host.
const Body = preload("res://scripts/warband/warband_body.gd")
const Effects = preload("res://scripts/warband/warband_abilities.gd")
const Player = preload("res://scripts/roguelite/run_player.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const State = preload("res://scripts/player_state.gd")
const Controller = preload("res://scripts/warband/possession_controller.gd")

class Target extends StaticBody3D:
	var blows: Array[float] = []
	func receive_training_hit(_force: Vector3, damage: float) -> void:
		blows.append(damage)

var world := Node3D.new()
var body := Body.new()
var effects := Effects.new()
var run_player := Player.new()
var target: Target
var failures := 0
var rolls := 0
var basic_swings := 0
var basic_shots := 0
var die := 0.0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func sample() -> float:
	rolls += 1
	return die

func equip(id: String) -> void:
	body.revive()
	body.position = Vector3.ZERO
	body.rig.apply_loadout(State.build_loadout(id, "", {}))
	run_player.set_weapon(id)
	run_player.ability_levels.clear()
	body.rig.run_rate_scale = 1.0
	body.rig.run_compact_rate = 1.0
	body.combat.set_aim(Vector3(0.0, 1.0, -15.0))
	target.blows.clear()
	rolls = 0
	die = 0.0
	basic_shots = 0
	basic_swings = 0

func clock(seconds: float) -> void:
	body.ability.advance(seconds)
	body.rig.advance_animation(seconds)
	body.combat.advance(seconds)

func add_target(at: Vector3) -> Target:
	var recipient := Target.new()
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	recipient.add_child(shape)
	recipient.collision_layer = 2
	recipient.position = at
	world.add_child(recipient)
	return recipient

func run() -> void:
	root.add_child(world)
	current_scene = world
	body.authoritative = true
	world.add_child(body)
	body.configure(1, "Host", Vector3.ZERO)
	body.set_physics_process(false)
	body.rig.set_physics_process(false)
	body.combat.target_mask = 2
	body.ability.roll_sample = sample
	body.rig.melee_started.connect(func(_hand): basic_swings += 1)
	body.fired.connect(func(_slot, _origin, _direction, _speed, _charge): basic_shots += 1)
	body.add_child(run_player)
	run_player.bind(body, null, 1, 7, "sword_short")
	world.add_child(effects)
	effects.setup(world, null)
	effects.bind_body(body)
	target = add_target(Vector3(0.0, 0.95, -1.0))
	var side := add_target(Vector3(1.4, 0.95, 0.0))
	var dash_length := float(Rules.by_id("lunge_thrust").effect.dash_distance)
	var thrust_target := add_target(Vector3(0.0, 0.95, -dash_length - 2.1))
	var thrust_decoy := add_target(Vector3(2.1, 0.95, -dash_length))
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	var floor_box := BoxShape3D.new()
	floor_box.size = Vector3(40.0, 1.0, 40.0)
	floor_shape.shape = floor_box
	floor_body.add_child(floor_shape)
	floor_body.position.y = -0.5
	world.add_child(floor_body)
	await physics_frame
	await physics_frame
	melee()
	committed_melee(side)
	shield()
	travel(thrust_target, thrust_decoy)
	ranged()
	staff()
	authority()
	for weapon: String in ["bow_short", "xbow_auto", "staff_fire"]:
		var normal := ranged_window(weapon, 1.0)
		var hasted := ranged_window(weapon, 2.0)
		check(normal.x > 0 and hasted.x > normal.x and hasted.y > normal.y, "%s: haste increased rolls and performed shots (%s to %s)" % [weapon, normal, hasted])
	world.free()
	print("ATTACK_PROC_REGRESSION failures=", failures)
	quit(int(failures != 0))

func melee() -> void:
	equip("sword_short")
	run_player.ability_levels = {"lunge_thrust": 2, "double_slash": 2, "fireball": 5}
	body.stamina = 0
	for variant: String in ["diagonal_right", "overhead"]:
		var prev := rolls
		check(body.combat.begin_melee("right", variant), "both light and heavy intentions are accepted")
		check(body.ability.active_id == "double_slash" and body.rig.ability_id == "double_slash", "catalog order resolves equal-rank successes to one visible replacement")
		check(rolls == prev + 3 and basic_swings == 0, "one roll per compatible candidate, no basic swing")
		check(not body.combat.begin_melee("right", variant) and rolls == prev + 3, "a busy attack cannot reroll")
		var rate: float = body.ability.playback_rate
		clock(0.25 / rate)
		check(target.blows.is_empty(), "no hitbox before authored contact")
		clock(0.28 / rate)
		var expected := Rules.damage_for(Rules.by_id("double_slash"), body.rig) * Rules.proc_power("double_slash", 2) * float(run_player.active_profile().damage_mult)
		check(target.blows.size() == 2 and is_equal_approx(target.blows[0], expected) and is_equal_approx(target.blows[1], expected), "both authored beats deal rank-scaled damage")
		clock(0.48 / rate)
		check(not body.ability.active and body.rig.phase == "READY" and rolls == prev + 3, "hit and recovery cues do not roll again")
		target.blows.clear()
	die = 1.0
	check(body.combat.begin_melee("right", "stab") and basic_swings == 1 and not body.ability.active, "all misses retain the basic attack")
	var slow := swings_in_window(1.0)
	var fast := swings_in_window(2.0)
	check(slow >= 2 and fast >= slow * 2 - 1, "haste buys more accepted attacks and rolls in the same time (%d/%d)" % [slow, fast])

func committed_melee(side: Target) -> void:
	for id: String in ["double_slash", "three_strike"]:
		equip("sword_short")
		side.blows.clear()
		run_player.ability_levels[id] = 2
		body.rig.global_basis = Basis.IDENTITY
		body.combat.set_aim(side.global_position)
		check(body.combat.begin_melee() and body.ability.active_id == id, "%s replaced the swing" % id)
		body.combat.set_aim(target.global_position)
		check((-body.rig.global_basis.z).dot(Vector3.RIGHT) > 0.99, "%s faces the crosshair it committed to" % id)
		var definition := Rules.by_id(id)
		clock(float(definition.duration) / body.ability.playback_rate)
		check(side.blows.size() == definition.cues.size() and target.blows.is_empty(),
			"%s hits the committed target on every beat and misses the new aim line" % id)

func shield() -> void:
	equip("sword_short")
	var kit := State.build_loadout("sword_short", "shield_buckler", {})
	kit.starter_choices = {"shield": "rim_hook"}
	body.rig.apply_loadout(kit)
	body.set_block(true, Vector3.FORWARD)
	var at := body.get_aim_position()
	check(body.block_ranged(Vector3.BACK, -1, null, at) and rolls == 0 and body.combat.blocking,
		"an untrained shield blocks for stamina without rolling a technique")
	body.set_block(false, Vector3.ZERO)
	check(body.rig.starter_choices.is_empty() and body.combat.begin_melee("right", "overhead") and rolls == 1
		and body.ability.active_id == "quick_cut", "a stale shield lesson adds no roll to the sword starter")
	equip("sword_short")
	body.rig.apply_loadout(kit)
	check(run_player.gain_ability("rim_hook"), "Rim Hook can be learned with a shield equipped")
	die = 1.0
	check(body.combat.begin_melee("right", "overhead") and rolls == 1 and basic_swings == 1,
		"even an earned shield technique cannot replace the sword attack")
	body.set_block(true, Vector3.FORWARD)
	run_player.ability_levels.shield_shove = 1
	run_player.ability_levels.rim_hook = 3
	check(rolls == 1 and body.combat.blocking, "raising guard cannot roll any technique")
	check(not body.block_ranged(Vector3.FORWARD, -1, null, at) and rolls == 1, "a rear shot cannot counter")
	check(body.receive_melee(5.0, -1, Vector3.FORWARD) == Body.Combat.DEFENSE_BLOCK and rolls == 3
		and not body.ability.active and body.combat.blocking, "missed rolls still stop the blow and retain guard")
	die = 0.0
	var hp := body.health
	check(body.receive_melee(5.0, -1, Vector3.FORWARD) == Body.Combat.DEFENSE_BLOCK and body.health == hp
		and rolls == 5 and body.ability.active_id == "rim_hook", "only the best successful shield rank counters")
	var rate: float = body.ability.playback_rate
	check(not body.combat.blocking and target.blows.is_empty(), "a counter spends the guard without an instant hit")
	clock(0.24 / rate)
	check(target.blows.size() == 1 and rolls == 5, "contact lands on the authored beat without rerolling")
	clock(0.42 / rate)
	check(body.combat.blocking and body.rig.is_blocking(), "a held guard returns after its counter")
	check(body.block_ranged(Vector3.BACK, -1, null, at) and rolls == 7 and body.ability.active_id == "rim_hook",
		"a shielded missile rolls the learned counters once")
	body.set_block(false, Vector3.ZERO)
	clock(0.66 / body.ability.playback_rate)
	check(not body.combat.blocking and not body.rig.is_blocking(), "release during a counter leaves the guard down")
	body.rig.apply_loadout(State.build_loadout("", "shield_buckler", {}))
	run_player.set_weapon("")
	check(not body.combat.begin_melee(), "a shield alone does not open a main-hand attack")
	body.set_block(true, Vector3.FORWARD)
	check(body.block_ranged(Vector3.BACK, -1, null, at) and body.ability.active_id == "rim_hook",
		"a shield-only defender can still perform a previously earned technique")
	equip("sword_arming")
	run_player.ability_levels.shield_shove = 3
	body.set_block(true, Vector3.FORWARD)
	check(body.receive_melee(5.0, -1, Vector3.FORWARD) == Body.Combat.DEFENSE_PARRY and rolls == 0,
		"a sword parry cannot trigger a shield technique")
	body.combat.advance(Body.Combat.PARRY_WINDOW + 0.01)
	check(body.receive_melee(5.0, -1, Vector3.FORWARD) == Body.Combat.DEFENSE_BLOCK and rolls == 0,
		"a sword block cannot trigger a shield technique")

func swings_in_window(rate: float) -> int:
	equip("sword_short")
	body.rig.run_rate_scale = rate
	for i in 48:
		body.combat.begin_melee("right", "overhead")
		clock(0.05)
	return rolls

func travel(thrust_target: Target, thrust_decoy: Target) -> void:
	equip("sword_arming")
	run_player.ability_levels = {"lunge_thrust": 3, "double_slash": 1}
	body.frame_driven = true
	check(body.combat.begin_melee("right", "diagonal_right") and body.ability.active_id == "lunge_thrust", "higher rank wins even when a lower one appeared first")
	body.combat.set_aim(thrust_decoy.global_position + Vector3.RIGHT * 12.0)
	var length := float(Rules.by_id("lunge_thrust").effect.dash_distance)
	for i in 65:
		body.step(1.0 / 60.0, [], i)
		body.rig.advance_animation(1.0 / 60.0)
	check(-body.position.z > length * 0.85, "committed travel does not wait for continuous guest input")
	check(target.blows.size() == 1 and rolls == 3, "swept lane pays once per body without rolling another proc")
	check(thrust_target.blows.size() == 1 and thrust_decoy.blows.is_empty(),
		"closing thrust hits beyond the swept lane and misses the new aim line")
	body.frame_driven = false

func ranged() -> void:
	equip("bow_short")
	var before := effects.missiles().size()
	check(body.combat.begin_draw() and rolls == 0, "starting a draw is not an attack roll")
	body.rig.advance_animation(body.rig.charge_seconds() * 0.5)
	body.rig.stack_nock(1)
	var draw: float = body.rig.draw_amount
	body.combat.release_draw()
	body.combat.release_draw()
	var shots := effects.missiles()
	check(rolls == 1 and basic_shots == 0 and shots.size() == before + 1, "one release replaces the nock stack, not one proc per shaft")
	if shots.size() > before:
		var expected := Rules.damage_for(Rules.by_id("snap_shot"), body.rig) * draw * float(run_player.active_profile().damage_mult)
		check(is_equal_approx(shots.back().damage, expected), "replacement missile retains partial draw damage")
	check(not body.combat.begin_draw(), "release recovery is paid by a bow replacement")
	clock(body.rig.release_seconds() + body.rig.recover_seconds() + 0.01)
	check(body.combat.begin_draw(), "replacement finishes on the bow's actual nock clock")
	body.combat.ammo_gate = func(): return false
	body.combat.release_draw()
	check(rolls == 1 and not body.ability.active and basic_shots == 0, "an empty quiver at release is not an accepted attack")
	body.combat.ammo_gate = Callable()
	equip("xbow_auto")
	var controller := Controller.new()
	controller._perform(body, "attack_down", {"aim": body.combat.aim_point, "variant": ""})
	for i in 3:
		check(body.rig.phase == "DRAWING" and rolls == i, "repeater feed is not a shot")
		body.rig.advance_animation(body.rig.charge_seconds() + 0.001)
		check(controller._step_attack(body) and rolls == i + 1 and body.ability.active_id == "snap_shot", "each paid repeater bolt gets one override")
		clock(body.rig.release_seconds() + body.rig.recover_seconds() + 0.01)
		if i < 2: controller._step_attack(body)
	controller._perform(body, "attack_up", body.combat.aim_point)
	controller.free()

## Count actual additions, not the live missile list (which has a cap).
func ranged_window(weapon: String, rate: float) -> Vector2i:
	equip(weapon)
	body.rig.run_rate_scale = rate
	var spells: bool = body.rig.staff_active
	if spells: run_player.ability_levels = {"cinder_lance": 1}
	var released := [0]
	var launch := func(node: Node):
		if node is Effects.Arrow or node is Effects.SpellProjectile: released[0] += 1
	effects.child_entered_tree.connect(launch)
	var controller := Controller.new()
	controller._perform(body, "attack_down", {"aim": body.combat.aim_point, "variant": ""})
	for i in 150:
		controller._step_attack(body)
		clock(1.0 / 30.0)
	controller._perform(body, "attack_up", body.combat.aim_point)
	controller.free()
	effects.child_entered_tree.disconnect(launch)
	return Vector2i(rolls, released[0])

func staff() -> void:
	equip("staff_fire")
	body.rig.starter_choices = {"staff": "splinter_bolt"}
	run_player.ability_levels = {"fire_ray": 1, "cinder_lance": 3, "double_slash": 4, "splinter_bolt": 2, "ember_ward": 2}
	var n := effects.missiles().size()
	check(not body.combat.begin_melee() and not body.combat.begin_throw() and rolls == 0, "staff never physically swings or throws")
	check(body.combat.begin_staff() and not body.combat.begin_staff(), "staff starter is guaranteed, reentry is refused")
	check(body.ability.active_id == "splinter_bolt" and body.rig.ability_id == "splinter_bolt" and rolls == 3, "only additional compatible spells roll; none takes the primary pose")
	check(effects.beams().size() == 1, "layer's held ray opens on its authored zero cue")
	var ray = effects.beams().front() if not effects.beams().is_empty() else null
	var ward := Rules.ward(Rules.by_id("ember_ward"))
	check(is_equal_approx(body.ward_seconds, float(ward.seconds) * Rules.proc_power("ember_ward", 2)) and body._absorb_with_ward(10.0) < 10.0, "a leveled layered ward actually protects the caster for its scaled lifetime")
	clock(0.31)
	var launches := effects.missiles().slice(n)
	var ids: Array = []
	for shot in launches:
		ids.append(shot.performance_id)
		var rank := int(run_player.ability_levels[shot.performance_id])
		var expected := Rules.damage_for(Rules.by_id(shot.performance_id), body.rig) * Rules.proc_power(shot.performance_id, rank) * float(run_player.active_profile().damage_mult)
		check(is_equal_approx(shot.damage, expected), "rank reaches the actual %s missile" % shot.performance_id)
	check(ids.size() == 2 and ids.has("cinder_lance") and ids.has("splinter_bolt") and rolls == 3, "primary and extra missile both fire, with no recursive roll")
	clock(0.40)
	check(not body.ability.active and body.rig.phase == "READY" and is_instance_valid(ray) and ray._held(), "longer ray layer does not extend starter recovery or lose its own clock")
	die = 1.0
	check(body.combat.begin_staff() and body.ability.active_id == "splinter_bolt" and effects.beams().size() == 1, "missed additional spells never suppress the next primary")
	body.combat.stagger(0.5)
	check(not body.ability.active and is_instance_valid(ray) and ray._stopped, "interruption closes independently owned rays without firing another cue")

func authority() -> void:
	equip("staff_fire")
	body.authoritative = false
	var n := effects.missiles().size()
	check(not body.combat.begin_staff() and rolls == 0 and effects.missiles().size() == n, "replica cannot decide or emit staff gameplay")
	body.authoritative = true
	body.enter_downed()
	check(not body.combat.begin_staff() and rolls == 0, "downed host cannot cast")
