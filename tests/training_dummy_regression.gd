extends SceneTree
## A real clip, shafts sweeping the actual sections and a staff contact. Keep
## the same rooted target for the whole exercise, including after heavy blows.

const Dummy = preload("res://scripts/warband/training_dummy.gd")
const Actor = preload("res://scripts/warband/warband_body.gd")
const Arrow = preload("res://scripts/arrow.gd")
const Spell = preload("res://scripts/spell_projectile.gd")
const Thrown = preload("res://scripts/thrown_weapon.gd")
const STEP := 1.0 / 60.0
var failures := 0
var enemy_receipts := 0
var paid_receipts := 0
var world := Node3D.new()
var target: Dummy
var second: Dummy
var actor


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("TRAINING_DUMMY_FAIL " + message)


func settle() -> void:
	for _i in 180:
		if not target.is_physics_processing():
			break
		target._physics_process(STEP)
	check(not target.is_physics_processing() and target._pivot.basis.is_equal_approx(Basis.IDENTITY),
		"the stuffing comes to rest, with no idle tick")
	check(label(target) == "0.0 DPS", "expired hits leave no residual reading")


func label(dummy: Dummy) -> String:
	return (dummy.get_node("DpsMeter") as Label3D).text


func check_windows() -> void:
	var replica := Dummy.new()
	replica.position = target.position + Vector3.RIGHT * 20.0
	world.add_child(replica)
	replica.set_multiplayer_authority(2, false)
	# Concurrent targets and simultaneous hits. Fractional damage is summed
	# before rounding the reading, never divided by an invented first-hit age.
	target.receive_training_hit(Vector3.DOWN, 40.25)
	target.receive_training_hit(Vector3.DOWN, 39.75)
	second.receive_training_hit(Vector3.DOWN, 12.5)
	check(label(target) == "40.0 DPS" and label(second) == "6.3 DPS", "independent simultaneous windows")
	var seed := target.practice_meter_packet(1)
	replica.apply_practice_receipt(seed)
	check(label(replica) == label(target) and not replica.is_physics_processing(), "a late join sees the meter without a fake impact")
	for _i in Engine.physics_ticks_per_second:
		target._physics_process(STEP)
		second._physics_process(STEP)
	target.receive_training_hit(Vector3.LEFT, 20.0)
	var hit := target.practice_meter_packet(1)
	hit.direction = Vector3.LEFT
	hit.strength = 0.5
	replica.apply_practice_receipt(hit)
	var kick := replica._speed
	replica.apply_practice_receipt(hit)
	replica.apply_practice_receipt(seed)
	check(label(replica) == "50.0 DPS" and label(replica) == label(target) and not kick.is_zero_approx() and replica._speed == kick,
		"only the new confirmed receipt can move the replica or change its meter")
	for _i in Engine.physics_ticks_per_second - 1:
		target._physics_process(STEP)
		second._physics_process(STEP)
	check(label(second) == "6.3 DPS" and label(target) == "50.0 DPS", "hits last through the last in-window tick")
	target._physics_process(STEP)
	second._physics_process(STEP)
	replica.apply_practice_receipt(target.practice_meter_packet(1))
	check(label(second) == "0.0 DPS" and label(target) == "10.0 DPS" and label(replica) == label(target),
		"only the expired tick falls out, on both host and replica")
	settle()
	replica.apply_practice_receipt(target.practice_meter_packet(1))
	replica.apply_practice_receipt(hit)
	check(label(replica) == "0.0 DPS", "late old hit cannot resurrect an idle reading")
	replica.free()


func shot(at: Vector3, dir: Vector3, live: bool = true) -> Arrow:
	var shaft := Arrow.new()
	shaft.shooter = actor
	shaft.authoritative_damage = live
	shaft.damage_filter = func(_at): return 1.25
	shaft.heal_on_hit = 20
	shaft.pierce = 4
	shaft.on_hit = func(_victim, _at, _paid, _crit, _proc): paid_receipts += 1
	shaft.impacted.connect(func(enemy, _at): enemy_receipts += int(enemy))
	world.add_child(shaft)
	shaft.launch(at - dir * 2.0, dir, 32, 80, [actor.get_rid()], Vector3.INF, 4)
	shaft._fly(.10)
	return shaft


func bolt(at: Vector3, radius: float, live: bool = true) -> void:
	var missile := Spell.new()
	world.add_child(missile)
	missile.shooter = actor
	missile.on_hit = func(_victim, _at, _paid, _crit, _proc): paid_receipts += 1
	missile.impacted.connect(func(enemy, _at): enemy_receipts += int(enemy))
	if live and radius > 0.0:
		missile.detonated.connect(func(centre, _dir): actor.combat.ability_blast(centre, radius, 80))
	var start := at + Vector3.BACK * 2.0
	missile.launch(start, Vector3.FORWARD, 32.0, 80.0, [actor.get_rid()], 1 | 2, live, start, radius)
	missile._fly(.10)
	check(not missile.flying, "a staff bolt stops on the surface")


func resources() -> Array:
	var band = root.get_node("Warband")
	return [root.get_node("PlayerState").credits, root.get_node("Roguelite").keys,
		band.pack_of(band.host_player_id).counts(), band.roster.equipped_of(band.host_player_id),
		actor.health, actor.stamina, actor.weapon_blood]


func run() -> void:
	root.get_node("Warband").ensure_host_player()
	root.add_child(world)
	target = Dummy.new()
	target.name = "PracticeHide"
	target.position = Vector3(0,256,0)
	world.add_child(target)
	second = Dummy.new()
	second.name = "PracticeStraw"
	second.style = 1
	second.position = target.position + Vector3.RIGHT * 6.0
	world.add_child(second)
	actor = Actor.new()
	actor.slot = 0
	actor.authoritative = true
	world.add_child(actor)
	actor.configure(1,"Sparring",target.position + Vector3.BACK * 1.15)
	actor.ability.roll_sample = func() -> float: return 1.0
	actor.rig.set_physics_process(false)
	actor.rig.set_sword(0)
	actor.rig.set_weapon("sword")
	actor.combat.target_mask = 2
	actor.combat.set_motion(Vector3.ZERO,false,true)
	actor.health = 20.0
	actor.stamina = 30.0
	var purse_before := resources()
	var aim := target.get_aim_position()
	var foot := target.global_transform
	var plinth := target.get_node("Foot") as MeshInstance3D
	var planted := plinth.global_transform
	actor.combat.set_aim(aim)
	await physics_frame
	await physics_frame
	check(target.collision_layer == 2 and second.collision_layer == 2 and
		not target.has_method("take_damage") and not target.is_physics_processing(),
		"both are scenery receivers, not sleeping enemies")
	var miss := shot(target.global_position + Vector3(.38,.62,0), Vector3.FORWARD)
	check(miss.flying and not target.is_physics_processing(), "daylight beside the spindle is really empty")
	miss.free()
	check(actor.combat.begin_melee("right", "diagonal_right"), "a ready sword starts its authored cut")
	# The swing itself legitimately pays its attack stamina; hitting the dummy
	# must never refund or reward stamina, health, weapon blood, gold, or loot.
	purse_before[5] = actor.stamina
	var sword_damage: float = actor.rig.swing_damage("right")
	actor.rig.advance_animation(1.0)
	actor.combat.advance(1.0)
	check(target.is_physics_processing(), "a real frontal cut rocks the pell")
	check(label(target) == "%.1f DPS" % (roundi(sword_damage * 5.0) * 0.1), "the confirmed cut is counted once")
	settle()
	for i in 80:
		check(actor.combat.ability_strike(2.0, 360, 5000, 0, true) == 1,
			"a lethal-strength strike still has exactly one solid contact")
		target._physics_process(STEP)
	check(label(target) == "200000.0 DPS", "80 heavy strikes use actual damage, not capped kick strength")
	check(target.global_transform == foot and target.get_aim_position() == aim and plinth.global_transform == planted,
		"the buried footing and aim never migrate under a barrage")
	settle()
	for dir in [Vector3.LEFT, Vector3.RIGHT]:
		var arrow := shot(aim, dir)
		check(not arrow.flying and arrow.visible and arrow.get_parent() == target._pivot,
			"even a piercing shaft sticks without opening a wound")
		check(label(target) == "50.0 DPS", "one filtered 100-point piercing arrow, one contribution")
		var before := arrow.global_position
		target._physics_process(STEP)
		check((arrow.global_position - before).dot(dir) > .002, "the captured shaft rides the pad away from the blow")
		check(plinth.global_transform == planted, "the base does not tip with the shoulder")
		arrow._fly(11.0)
		check(arrow.is_queued_for_deletion(), "practice never accumulates permanent arrows")
		settle()
	var guest := shot(aim, Vector3.FORWARD, false)
	check(not target.is_physics_processing(), "a non-authoritative flight cannot kick the joint")
	guest.free()
	bolt(aim, 0.0, false)
	check(not target.is_physics_processing(), "replica spell cannot shake the target")
	target.set_multiplayer_authority(2, false)
	target.receive_training_hit(Vector3.LEFT, 80)
	check(not target.is_physics_processing(), "even a direct guest contact cannot act as authority")
	target.show_practice_hit(Vector3.LEFT, 0.6)
	check(target.is_physics_processing(), "the scoped host receipt can present on a non-authority")
	settle()
	target.set_multiplayer_authority(1, false)
	for radius in [0.0, 2.0]:
		bolt(aim, radius)
		check(target.is_physics_processing(), "point and bursting spells rock the same standing torso")
		check(label(target) == "40.0 DPS", "80-point bolt counted once, never as both point hit and blast")
		settle()
	var spear := Thrown.new()
	spear.weapon_index = 6
	spear.blade_length = actor.rig.SWORD_DATA[6].length
	spear.gravity_scale = 0.0
	spear.damage_filter = func(_at): return 0.5
	world.add_child(spear)
	spear.launch(aim + Vector3.BACK, Vector3.FORWARD, 20, 30, [actor.get_rid()])
	for _i in 8:
		spear._fly(STEP)
		if not spear.flying: break
	check(not spear.flying and label(target) == "7.5 DPS", "a lodged throw contributes its filtered 15 damage just once")
	settle()
	check(not second.is_physics_processing(), "a miss and distant hits leave the other lane idle")
	var head := shot(second.global_position + Vector3.UP * 1.82, Vector3.FORWARD)
	check(not head.flying and second.is_physics_processing() and head.visible, "straw hood physically catches the next shot")
	check(enemy_receipts == 0 and paid_receipts == 0 and resources() == purse_before,
		"no creature hit, proc, lifesteal, weapon blood, gold, key, stamina or loot reward")
	for _i in 180:
		if not second.is_physics_processing(): break
		second._physics_process(STEP)
	check_windows()
	world.queue_free()
	await process_frame
	print("TRAINING_DUMMY_REGRESSION failures=", failures)
	quit(1 if failures else 0)
