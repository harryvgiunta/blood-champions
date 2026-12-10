extends SceneTree
## Blood Spawn teeth and claws use the same paid guard as other hostile melee;
## only their rupture bypasses it. Drive the real contact clocks for every form.
const Spawn = preload("res://scripts/roguelite/blood_spawn.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const Combat = preload("res://scripts/combat.gd")
const STEP := 1.0 / 60.0
var failures := 0
var checks := 0
var field: Node3D
var hero: Body
var attacker_seen: Node3D

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("MOB_BLOCKING_FAIL " + message)

func reset_guard(direction := Vector3.BACK, weapon := "sword", shield := false) -> void:
	hero.combat.stop_for_action()
	hero.combat.stagger_time = 0.0
	hero.rig.finish_recovery()
	hero.rig.set_shield(shield)
	hero.rig.set_weapon(weapon)
	hero.health = hero.max_health
	hero.stamina = hero.max_stamina
	hero.velocity = Vector3.ZERO
	if hero.has_meta(&"_brood_react_after"):
		hero.remove_meta(&"_brood_react_after")
	hero.set_block(true, direction)
	hero.combat.block_time = Combat.PARRY_WINDOW + STEP
	check(hero.combat.blocking, "The requested guard is raised before contact")

func make_spawn(form: int, swift: bool) -> Spawn:
	var mob := Spawn.new()
	mob.configure({"form": form, "fast": swift, "seed": 73 + form}, 1.0, 1.0, 1.0)
	mob.position = Vector3(0, 0.02, 0)
	field.add_child(mob)
	mob.set_physics_process(false)
	mob.targets = [hero]
	mob.hunt(hero)
	return mob

func contact_pair(form: int, swift: bool) -> void:
	hero.position = Vector3(0, 0.02, -1.02)
	reset_guard()
	var mob := make_spawn(form, swift)
	await physics_frame
	for attack in ["BITE", "STROKE"]:
		var before := hero.stamina
		var health := hero.health
		var connected := false
		for tick in 240:
			var was_snapped := mob._snapped
			mob._physics_process(STEP)
			if mob.state == attack and mob._snapped and not was_snapped:
				connected = true
				break
		var label := "form=%d fast=%s %s" % [form, swift, attack]
		check(connected, label + " reaches its authored contact tick")
		check(is_equal_approx(before - hero.stamina, hero.combat.block_stamina_cost()),
			label + " spends exactly one block cost through real tooth/claw contact")
		check(hero.health == health and hero.combat.blocking,
			label + " leaves health intact and the paid guard raised")
		check(attacker_seen == mob, label + " reports the actual attacker on a blocked hit")
		check(not hero.has_meta(&"_brood_react_after"), label + " does not consume the flinch window")
		for tick in 8:
			mob._physics_process(STEP)
		check(is_equal_approx(before - hero.stamina, hero.combat.block_stamina_cost()),
			label + " cannot charge the same contact twice")
	mob.free()

func defense_edges(mob: Spawn) -> void:
	hero.position = Vector3(0, 0.02, -1.02)
	mob.position = Vector3(0, 0.02, 0)
	mob._damage = 10.0
	reset_guard()
	hero.combat.block_time = 0.0
	mob._enter("BITE")
	mob._melee_hit(hero)
	check(hero.health == hero.max_health and hero.stamina == hero.max_stamina,
		"A fresh sword parry stops the bite without charging block stamina")
	check(mob.state == "HIT" and mob._hit_seconds >= Combat.PARRY_STAGGER,
		"A parried Blood Spawn recoils for the shared parry duration")

	reset_guard(Vector3.BACK, "sword", true)
	hero.combat.block_time = 0.0
	mob._enter("BITE")
	mob._melee_hit(hero)
	check(hero.health == hero.max_health and is_equal_approx(hero.max_stamina - hero.stamina, Combat.SHIELD_BLOCK_STAMINA)
		and mob.state == "BITE", "A shield blocks instead of parrying even on the opening frame")

	reset_guard(Vector3.BACK, "dagger")
	var expected: float = mob._damage * Combat.WEAK_BLOCK_DAMAGE_SCALE * (1.0 - hero.rig.damage_reduction(false))
	mob._melee_hit(hero)
	check(is_equal_approx(hero.max_health - hero.health, expected)
		and is_equal_approx(hero.max_stamina - hero.stamina, Combat.DAGGER_BLOCK_STAMINA),
		"A dagger pays its usual stamina cost and only halves the physical hit")
	check(hero.combat.blocking and not hero.has_meta(&"_brood_react_after"),
		"A weak block keeps its guard and does not spend a flinch it never caused")

	for direction in [Vector3.FORWARD, Vector3.UP]:
		reset_guard(direction)
		expected = mob._damage * (1.0 - hero.rig.damage_reduction(false))
		mob._melee_hit(hero)
		check(is_equal_approx(hero.max_health - hero.health, expected) and hero.stamina == hero.max_stamina,
			"A backward or fully raised guard does not grant blanket protection from a front body hit")

	reset_guard()
	hero.set_block(false, Vector3.ZERO)
	mob._damage = hero.max_health * 0.60 / (1.0 - hero.rig.damage_reduction(false))
	mob._melee_hit(hero)
	check(hero.combat.stagger_time > 0.0 and hero.has_meta(&"_brood_react_after"),
		"An unguarded heavy bite still deals damage and starts the brood flinch grace")
	var deadline: int = hero.get_meta(&"_brood_react_after")
	hero.combat.stagger_time = 0.0
	hero.health = hero.max_health
	mob._melee_hit(hero)
	check(hero.health < hero.max_health and hero.combat.stagger_time == 0.0
		and int(hero.get_meta(&"_brood_react_after")) == deadline,
		"A second bite inside grace still wounds but cannot restart the stagger")

	reset_guard()
	await physics_frame
	Spawn.Blast.resolve(mob, mob.get_aim_position(), Spawn.BLAST_RADIUS, 10.0,
		func(_at: Vector3) -> bool: return false)
	check(hero.health < hero.max_health and hero.stamina == hero.max_stamina,
		"A volatile rupture still bypasses melee guard")

func run() -> void:
	field = Node3D.new()
	root.add_child(field)
	var ground := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(12, 1, 12)
	collider.shape = box
	collider.position.y = -0.5
	ground.add_child(collider)
	field.add_child(ground)
	hero = Body.new()
	hero.authoritative = true
	field.add_child(hero)
	hero.configure(1, "Guard witness", Vector3(0, 0.02, -1.02))
	hero.set_physics_process(false)
	hero.rig.set_physics_process(false)
	hero.rig.set_sword(1)
	hero.struck_by.connect(func(attacker: Node3D) -> void: attacker_seen = attacker)
	for form in 4:
		for swift in [false, true]:
			await contact_pair(form, swift)
	var mob := make_spawn(0, false)
	await defense_edges(mob)
	field.queue_free()
	await process_frame
	print("MOB_BLOCKING_REGRESSION checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
