extends SceneTree
## Real run body constructors and their normal strike/launch/move paths. Run:
## godot --headless --path . --script res://tests/elite_rank_regression.gd
const Watcher = preload("res://scripts/warband/cage_watcher.gd")
const Bowman = preload("res://scripts/warband/watcher_archer.gd")
const Caster = preload("res://scripts/warband/watcher_caster.gd")
const Demon = preload("res://scripts/devil_mob.gd")
const Clone = preload("res://scripts/ranger_clone.gd")
const Arrow = preload("res://scripts/arrow.gd")
const Fire = preload("res://scripts/warband/demon_fire.gd")
const Hitbox = preload("res://scripts/hitbox.gd")

var failures := 0
var strike_amount := 0.0


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func run() -> void:
	await physics_frame
	for species in Demon.PROFILES:
		pair(Demon, species)
	pair(Watcher, "hollow_runt")
	pair(Bowman, "hollow_warden")
	pair(Caster, "hollow_warden")
	pair(Clone, "ranger_clone")
	print("ELITE_RANK_REGRESSION failures=%d" % failures)
	quit(1 if failures else 0)


func spawn(field: Node3D, script: Script, species: String, x: float, remote := false):
	var pen := Node3D.new()
	field.add_child(pen)
	pen.position.x = x
	var mob = script.new()
	mob.name = "RogueTest_02_0004" # same variant roll in separate worlds
	if script != Clone:
		mob.mob_id = species
	pen.add_child(mob)
	if script == Clone:
		mob.configure(4, 2, not remote, "scene")
		mob._equip_mode("sword")
	elif remote:
		mob.mark_replica()
	if script == Watcher:
		mob.arm("club_makeshift")
	return mob


func collision(mob) -> CollisionShape3D:
	return mob._collider if mob is Clone else mob._collision


func reach(mob) -> float:
	return mob.rig.melee_reach("right") if mob is Clone else float(mob.profile.reach)


func blow(mob) -> float:
	return mob._melee_damage() if mob is Clone else mob._strike_damage()


func pair(script: Script, species: String) -> void:
	var field := Node3D.new()
	root.add_child(field)
	var normal = spawn(field, script, species, -12.0)
	var ranked = spawn(field, script, species, 0.0)
	var copy = spawn(field, script, species, 12.0, true)
	var base := collision(normal).shape as CapsuleShape3D
	var height := base.height
	var radius := base.radius
	var base_reach := reach(normal)
	var base_blow := blow(normal)
	var base_zone: Vector2 = normal.head_hit_profile()
	var base_head: Vector3 = normal.to_local(normal.head_hitbox_center())
	var kit: String = ranked.held_weapon_id() if script == Clone else str(ranked.weapon_item) if ranked is Watcher else str(ranked.mob_id)
	ranked.health *= 0.7
	var wounded := float(ranked.health)
	for boss in [false, true]:
		var size := 1.5 if boss else 1.3
		var power := 1.65 if boss else 1.35
		var note := "%s/%s: " % [species, "boss" if boss else "elite"]
		for mob in [ranked, copy]:
			mob.apply_rank(boss)
			mob.apply_rank(boss) # repeated mark / upgraded elite must never stack
			var collider := collision(mob)
			var cap := collider.shape as CapsuleShape3D
			check(cap != base and is_equal_approx(cap.height, height * size) and is_equal_approx(cap.radius, radius * size), note + "wrong instance capsule")
			check(is_equal_approx(collider.position.y, cap.height / 2.0), note + "feet not on the capsule base")
			check(mob.scale.is_equal_approx(Vector3.ONE) and collider.scale.is_equal_approx(Vector3.ONE), note + "scaled a physics transform")
			check(is_equal_approx(reach(mob), base_reach * size), note + "strike reach")
			check(is_equal_approx(blow(mob), base_blow * power), note + "blow")
			var head: Vector3 = mob.head_hitbox_center()
			var zone: Vector2 = mob.head_hit_profile()
			check(mob.to_local(head).y > base_head.y * 1.15 and is_equal_approx(zone.y, base_zone.y * size), note + "unscaled head")
			check(Hitbox.is_headshot(mob, head) and not Hitbox.is_headshot(mob, head + Vector3.UP * (zone.y + 0.05)), note + "head boundary")
			var chest: Vector3 = mob.to_local(mob.get_aim_position())
			check(chest.is_finite() and chest.y > 0.0 and chest.y < cap.height, note + "aim off torso")
			check(mob.rank_tag_height() > maxf(cap.height, mob.to_local(head).y + zone.y), note + "tag overlaps body")
		if ranked is Watcher:
			check(ranked.weapon_item == kit and ranked.variant_signature() == normal.variant_signature(), note + "replaced variant or arm")
			check(is_equal_approx(ranked.body_scale(), normal.body_scale() * size), note + "lost species fit")
		elif ranked is Clone:
			check(ranked.held_weapon_id() == kit and is_equal_approx(ranked.rig.body_scale(), size), note + "replaced clone kit or stride")
		elif ranked._visual.is_fitted():
			check(ranked.mob_id == kit and is_equal_approx(ranked._visual.drawn_height(), normal._visual.drawn_height() * size), note + "lost fitted rig scale")
		else:
			ranked._visual.set_motion(Vector3.RIGHT * 3.0, true)
			check(is_equal_approx(ranked._visual._speed, 3.0 / size), note + "imported clip ignores stride length")
		check(is_equal_approx(ranked.health, wounded), note + "rank healed owner")
		check(is_equal_approx(base.height, height) and is_equal_approx(base.radius, radius) and is_equal_approx(blow(normal), base_blow) and is_equal_approx(reach(normal), base_reach), note + "rank bled into normal sibling")
	var normal_speed := drive(normal)
	check(normal_speed > 0.0 and is_equal_approx(drive(ranked), normal_speed * 1.15), species + ": actual boss travel speed")
	if ranked is Bowman or ranked is Clone:
		var normal_shot := loose(normal, copy)
		check(normal_shot > 0.0 and is_equal_approx(loose(ranked, copy), normal_shot * 1.65), species + ": shaft payload")
	if ranked is Caster:
		ranked._cast_aim = copy.global_position
		ranked._resolve_cast("fireball")
		var missile = ranked._cast_missile
		check(is_instance_valid(missile) and is_equal_approx(float(missile.spell.damage), float(Fire.SPELLS.fireball.damage) * 1.65), species + ": spell payload or shared row mutation")
	elif not ranked is Bowman:
		if ranked is Clone:
			ranked._equip_mode("sword")
		strike(ranked, copy, base_reach * 1.4, base_blow * 1.65)
	plant(ranked, copy)
	field.free()


func drive(mob) -> float:
	# Feed a full-speed intent into the live integrator. Long enough for even
	# the airborne acceleration to reach cruise, without running another brain.
	mob._move_intent = Vector3.RIGHT
	mob.velocity = Vector3.ZERO
	if mob is Clone:
		mob._move_speed = mob._pace(5.8)
		mob._apply_motion(1.0, Vector3.ZERO)
	else:
		mob._move_speed = float(mob.profile.run_speed)
		mob._drive(1.0)
	return mob.velocity.x


func loose(mob, target) -> float:
	var origin: Vector3
	if mob is Clone:
		mob._equip_mode("bow")
		origin = mob.rig.get_arrow_origin()
		mob._on_bow_released(origin, Vector3.FORWARD, 30.0, 1.0)
	else:
		mob._target = target
		mob._resolve_strike()
		origin = mob._bow_origin()
	for child in mob.get_parent().get_children():
		if child is Arrow:
			if mob is Clone or mob._rank_size != 1.0:
				check(child.global_position.distance_to(origin) < 0.15, "shaft did not leave the bow")
			return child.damage
	return 0.0


func strike(mob, target, gap: float, expected: float) -> void:
	strike_amount = 0.0
	mob.attacked.connect(func(_caster, amount, _victim): strike_amount += amount)
	var forward: Vector3 = -mob.rig.global_basis.z.normalized() if mob is Clone else -mob.global_basis.z.normalized()
	target.global_position = mob.global_position + forward * gap
	if mob is Clone:
		mob._swing_victim = target
		mob._resolve_melee()
	else:
		mob._target = target
		mob._resolve_strike()
	check(is_equal_approx(strike_amount, expected), "scaled melee did not contact its extended range")
	target.global_position += forward * 3.0
	if mob is Clone:
		mob._resolve_melee()
	else:
		mob._resolve_strike()
	check(is_equal_approx(strike_amount, expected), "scaled melee reached beyond its weapon")


func plant(mob, copy) -> void:
	mob.state = "CIRCLE"
	mob.velocity = Vector3(3.0, 0.0, 2.0)
	mob.hold_elite_rite(1.0)
	mob._physics_process(1.0 / 60.0)
	check(mob.state in ["CAST", "RITE"] and mob.velocity.x == 0.0 and mob.velocity.z == 0.0 and mob.velocity.y < 0.0, "rite did not plant a falling caster")
	copy.hold_elite_rite(1.0)
	check(copy._rite_left == 0.0, "replica took control of an external action")
	mob.stagger(0.4)
	check(mob.state == "STAGGER", "rite masked the normal stagger")
	mob._physics_process(1.0 / 60.0)
	check(mob.velocity.x == 0.0 and mob.velocity.z == 0.0, "stagger released a still-active cast's feet")
	mob.hold_elite_rite(0.0) # conductor cancels a staggered windup, not its flinch
	check(mob._rite_left == 0.0 and mob.state == "STAGGER", "releasing channel cancelled the stagger")
