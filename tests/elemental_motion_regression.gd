extends SceneTree
## Hold one clear lane and measure the bodies, not their speed settings. All
## manual ticks run inside a physics frame so move_and_slide has its real delta.
const Devil = preload("res://scripts/devil_mob.gd")
const Watcher = preload("res://scripts/warband/cage_watcher.gd")
const Archer = preload("res://scripts/warband/watcher_archer.gd")
const Caster = preload("res://scripts/warband/watcher_caster.gd")
const Wildkin = preload("res://scripts/roguelite/bestiary_wildkin.gd")
const Flying = preload("res://scripts/flying_mob.gd")
const Ocular = preload("res://scripts/ocular_mob.gd")
const Clone = preload("res://scripts/ranger_clone.gd")
const Spawn = preload("res://scripts/roguelite/blood_spawn.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const Director = preload("res://scripts/roguelite/run_director.gd")
const Conductor = preload("res://scripts/roguelite/elites/elite_conductor.gd")
const DT := 1.0 / 60.0
const MOTION := &"element_motion"
var failures := 0
var field: Node3D
var hero: Body


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("ELEMENTAL_MOTION_FAIL " + message)


func run() -> void:
	field = Node3D.new()
	root.add_child(field)
	var ground := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40, 1, 200)
	collision.shape = box
	ground.add_child(collision)
	ground.position.y = -0.5
	field.add_child(ground)
	hero = Body.new()
	hero.authoritative = true
	field.add_child(hero)
	hero.configure(1, "Quarry", Vector3.FORWARD * 80.0)
	hero.set_physics_process(false)
	await physics_frame
	for script in [Devil, Watcher, Archer, Caster, Wildkin, Flying, Clone, Spawn]:
		_travel(script)
	_travel(Flying, true)
	_airborne()
	_shot()
	_clone_cut()
	_boss_rite()
	_fuse()
	field.free()
	print("ELEMENTAL_MOTION_REGRESSION failures=%d" % failures)
	quit(1 if failures else 0)


func _ticks(mob, count: int) -> float:
	var start: Vector3 = mob.global_position
	for i in count:
		mob._physics_process(DT)
	return (mob.global_position - start).dot(Vector3.FORWARD)


func _travel(script: Script, bat := false) -> void:
	var mob = script.new()
	if script == Wildkin: mob.configure({"species":"cinder_devil"})
	if script == Spawn: mob.configure({"matriarch":true, "seed":17}, 1.0, 1.0, 1.0)
	if bat: mob.mob_id = "screech_bat"
	field.add_child(mob)
	if script == Clone:
		mob.configure(4, 2, true)
		mob.bounds = INF
		mob.wave_pursuit = true
		mob.ability_id = ""
		mob.targets = [hero]
		mob.hunt(hero)
	elif script == Spawn:
		mob.hunt(hero)
	else:
		# The five-frame decision must not randomly replace the chosen lane
		# during this one-frame rehearsal. Strike and motion remain live.
		mob._brain_frame = Engine.get_physics_frames()
		if bat:
			mob.apply_rank(true)
			mob.place_in_flight(Vector3.ZERO)
		if script == Watcher: mob.apply_rank(true)
		mob._move_intent = Vector3.FORWARD
		mob._move_speed = float(mob.profile.run_speed)
	var label := script.resource_path.get_file() + (" bat boss" if bat else "")
	_ticks(mob, 90) # Reach cruise first: slowing acceleration alone must fail.
	var normal := _ticks(mob, 10)
	check(normal > 0.2, label + " travels under its normal controller")
	for rate in [0.75, 0.85]:
		mob.set_meta(MOTION, rate)
		var slowed := _ticks(mob, 10)
		check(absf(slowed - normal * rate) < 0.005, "%s at %s moved %s vs baseline %s" % [label, rate, slowed, normal])
	mob.set_meta(MOTION, 0.0)
	var held: Transform3D = mob.global_transform
	_ticks(mob, 60)
	check(mob.global_transform == held and mob.snapshot().v == Vector3.ZERO, label + " neither drifts nor advertises drift")
	mob.set_meta(MOTION, 0.85)
	check(absf(_ticks(mob, 10) - normal * 0.85) < 0.005, label + " thaws into the remaining cold slow")
	mob.remove_meta(MOTION)
	check(absf(_ticks(mob, 10) - normal) < 0.005, label + " recovers without compounding the slow or repaying frozen time")
	mob.free()


func _airborne() -> void:
	var baby := Ocular.new()
	baby.configure({"species":"ocular_spiderling", "launch":Vector3(0, 6, -5)})
	baby.position.y = 1.5
	field.add_child(baby)
	var normal := _ticks(baby, 3)
	baby.set_meta(MOTION, 0.75)
	check(normal > 0.1 and absf(_ticks(baby, 3) - normal * 0.75) < 0.001, "ocular launch sweep slows in flight")
	var at := baby.position
	baby.set_meta(MOTION, 0.0)
	_ticks(baby, 60)
	check(baby.position == at, "a frozen leap cannot fall, land or slide")
	baby.remove_meta(MOTION)
	check(absf(_ticks(baby, 3) - normal) < 0.001 and baby.position.y > at.y, "thaw retains airborne momentum")
	baby.free()


func _shot() -> void:
	hero.global_position = Vector3.FORWARD * 10.0
	var archer := Archer.new()
	field.add_child(archer)
	archer.stand_watch()
	archer.safe_center = Vector3(10000, 0, 10000)
	archer.wave_pursuit = true
	archer.targets = [hero]
	archer.hunt(hero)
	archer._brain_frame = Engine.get_physics_frames()
	archer._choose_attack()
	archer._enter("WINDUP")
	_ticks(archer, 3)
	archer.set_meta(MOTION, 0.0)
	_ticks(archer, 120)
	check(archer.shots_fired == 0 and archer.state == "WINDUP", "freeze holds an already drawn bow")
	archer.remove_meta(MOTION)
	_ticks(archer, 120)
	check(archer.shots_fired == 1, "the committed arrow leaves exactly once after thaw")
	archer.free()


func _clone_cut() -> void:
	hero.global_position = Vector3.FORWARD
	var clone := Clone.new()
	field.add_child(clone)
	clone.configure(4, 2, true)
	clone._equip_mode("sword")
	clone.wave_pursuit = true
	clone.targets = [hero]
	clone.hunt(hero)
	var hits: Array[float] = []
	clone.attacked.connect(func(_owner, amount, _victim): hits.append(amount))
	clone._blade_step(1.0, Vector3.FORWARD)
	check(clone._swing_pending, "clone actually committed a melee attack")
	clone.set_meta(MOTION, 0.0)
	_ticks(clone, 1)
	clone.rig.advance_animation(1.5)
	check(hits.is_empty(), "the independently ticking clone rig cannot spend a frozen strike")
	clone.remove_meta(MOTION)
	_ticks(clone, 1)
	clone.rig.advance_animation(1.5)
	check(hits.size() == 1 and hits[0] > 0.0, "clone resumes its held swing and contacts once")
	clone.free()


func _fuse() -> void:
	hero.global_position = Vector3.FORWARD * 1.3
	hero.force_update_transform()
	var spawn := Spawn.new()
	spawn.configure({"volatile":true, "seed":7}, 1.0, 1.0, 1.0)
	field.add_child(spawn)
	spawn.hunt(hero)
	_ticks(spawn, 30)
	check(spawn.state == "FUSE", "volatile enters its real countdown")
	spawn.set_meta(MOTION, 0.0)
	_ticks(spawn, 90)
	check(spawn.alive and spawn.state == "FUSE", "frozen volatile cannot detonate")
	spawn.remove_meta(MOTION)
	_ticks(spawn, 60)
	check(not spawn.alive and spawn.state == "BURST", "the fuse finishes after thaw")
	spawn.free()


func _boss_rite() -> void:
	var director := Director.new()
	director.stage = field
	director.run_active = true
	director.wave_active = true
	var rites := Conductor.new(director)
	var boss := Caster.new()
	field.add_child(boss)
	boss.apply_rank(true)
	boss.set_meta(MOTION, 0.0)
	check(rites.begin(boss, hero, "sunspokes") == null, "external boss AI cannot start a frozen cast")
	boss.remove_meta(MOTION)
	var cast := rites.begin(boss, hero, "sunspokes")
	check(cast != null, "unfrozen boss can open its rite")
	if cast != null:
		rites.step(cast.windup * 0.5)
		boss.set_meta(MOTION, 0.0)
		rites.step(cast.windup)
		check(not cast.released, "an external boss windup cannot release while frozen")
		boss.remove_meta(MOTION)
		rites.step(cast.windup * 0.5 + DT)
		check(cast.released and not boss._rite_held, "thaw completes the remaining tell and restores boss control")
	rites.clear()
	boss.free()
	director.free()
