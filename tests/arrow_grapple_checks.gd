extends RefCounted
## Run in the attack_stamina field. Keep the normal press, physics space and
## damage pipeline, but step only these casts and the caster's capsule.
const Cast = preload("res://scripts/skills/skill_cast.gd")
const DT := 1.0 / 60.0
const START := Vector3(12, 0, 10)


static func _fire(t, id: String, aim: Vector3, secondary := false) -> Cast:
	if secondary: t.body.skill_f_id = id
	else: t.body.skill_id = id
	t.body.stamina = 100.0
	t.body.combat.set_skill_cooldown(secondary, 0.0)
	t.player.regen_throws(15.0)
	t.check(t.controls.apply_action(t.player_id, "skill_f" if secondary else "throw", aim), id + " accepted")
	var cast: Cast
	for node in t.world.get_children():
		if node is Cast and node.id == id and node.is_physics_processing() and not node.is_queued_for_deletion():
			node.set_physics_process(false)
			if cast != null:
				t.check(false, id + " fired more than once on one press")
				node.free()
			else:
				cast = node
	return cast


static func _reel(body, hook) -> void:
	for i in 72:
		body.accept_network_input(Vector2.ZERO, false)
		body.step(DT, [body])
		if not hook.active or body.velocity.is_zero_approx(): break


static func exercise(t) -> void:
	var primary: String = t.body.skill_id
	var secondary: String = t.body.skill_f_id
	t.equip("sword_short", "shield_buckler")
	var body = t.body
	var hook = body.skill_effects.grapple
	var lane := START + Vector3.RIGHT * 4.0
	# Level shots against the flat flanks of the spawn cylinders: first
	# contact at 4 and 20 metres (0.47 m hurtbox + 0.38 m arrow radius).
	var close = t.throw_enemy(lane + Vector3(0, 0.67, -4.85))
	var far = t.throw_enemy(START + Vector3(0, 0.67, -20.85))
	var perch = t.box(Vector3(1.4, 1.4, 0.04), START + Vector3(8, 3, -9))
	await t.physics_frame
	await t.physics_frame
	t.player.engine.replace_stacks({"level_up_skill": 2})
	for victim in [close, far]:
		body.teleport_to(lane if victim == close else START, 0.0)
		var distance := 4.0 if victim == close else 20.0
		var arrow := _fire(t, "big_arrow", victim.get_aim_position())
		var hp: float = victim.health
		arrow._physics_process((distance - 0.15) / 17.0)
		t.near(victim.health, hp, "Big Arrow takes flight time to reach the cylinder")
		arrow._physics_process(0.02)
		var damage := arrow.weapon_damage * 2.9 * (1.0 + distance / 20.0)
		t.check(absf(hp - victim.health - damage) < 0.1, "rank three Big Arrow scales with swept distance")
		t.check(victim.state == "HIT" and is_equal_approx(victim._hit_seconds, 2.0),
			"Big Arrow extends the ordinary flinch to two seconds")
		arrow.free()

	t.director.elements.clear() # The stun shot's Bleed would amplify the hook.
	var aim: Vector3 = far.get_aim_position()
	var before: float = far.health
	t.player.engine.replace_stacks({"level_up_skill": 2, "double_throw": 10})
	var shot := _fire(t, "grapple_hook", aim)
	shot._physics_process(0.42)
	t.check(far.health == before and hook.advance(body, DT) == null, "no predicted damage or pull in flight")
	shot._physics_process(0.04)
	t.check(absf(before - far.health - shot.weapon_damage * 3.5) < 0.1,
		"one rank three hook hits once despite Double Skill: paid=%s expected=%s origin=%s target=%s anchor=%s attached=%s" % [
		before - far.health, shot.weapon_damage * 3.5, shot.origin, aim, hook.anchor, hook.attached])
	_reel(body, hook)
	t.check(not hook.active and body.global_position.distance_to(far.global_position) < 1.7
		and body.global_position.z > far.global_position.z and body.velocity.is_zero_approx(),
		"reel stops in front of the enemy without hanging: %s vs %s, velocity %s, active %s" % [
		body.global_position, far.global_position, body.velocity, hook.active])
	shot.free()

	body.teleport_to(START, 0.0)
	before = far.health
	shot = _fire(t, "grapple_hook", aim)
	shot._physics_process(0.05)
	var ticket: int = hook.serial
	var miss := _fire(t, "grapple_hook", START + Vector3.UP * 50.0, true)
	miss._physics_process(0.05)
	shot._physics_process(0.8)
	shot.free()
	t.check(far.health == before and hook.serial > ticket and hook.active, "G replaces F; its old shot cannot hit or cancel G")
	miss._physics_process(0.75)
	t.check(not hook.active and hook.advance(body, DT) == null, "missing at 36 m retires the rope")
	miss.free()

	shot = _fire(t, "grapple_hook", aim, true)
	var release_secondary := InputEventKey.new()
	release_secondary.keycode = KEY_G
	release_secondary.pressed = false
	t.controls._input(release_secondary)
	shot._physics_process(0.5)
	var kick: Variant = hook.advance(body, DT)
	var carry: Variant = hook.advance(body, DT)
	t.check(far.health < before and kick is Vector3 and kick.z < -10.0 and carry is Vector3
		and carry.z == kick.z and carry.y < kick.y, "a quick tap still hits, launches and carries under gravity")
	t.check(hook.advance(body, 0.5) == null and not hook.active, "carry hands movement back to ordinary input")
	shot.free()

	var below := START + Vector3.RIGHT * 8.0
	body.teleport_to(below, 0.0)
	body.velocity = Vector3.RIGHT * 5.0
	shot = _fire(t, "grapple_hook", perch.global_position)
	shot._physics_process(0.25)
	var pull: Variant = hook.advance(body, DT)
	if pull is Vector3: body.move_and_collide(pull * DT)
	t.controls.apply_action(t.player_id, "release_hook", false)
	kick = hook.advance(body, DT)
	t.check(kick is Vector3 and kick.x > 3.0 and kick.y > 0.0 and kick.z < -10.0,
		"letting go mid-pull keeps the running swing as well as the reel velocity")
	shot.free()

	body.teleport_to(below, 0.0)
	shot = _fire(t, "grapple_hook", perch.global_position)
	shot._physics_process(0.25)
	t.controls.apply_action(t.player_id, "release_hook", true)
	_reel(body, hook)
	var hang: Variant = hook.advance(body, DT)
	t.check(hang is Vector3 and hang.is_zero_approx() and body.global_position.y > 1.0
		and body.global_position.z > perch.global_position.z, "the matching key alone releases a high object hang")
	var up := InputEventKey.new()
	up.keycode = KEY_F
	up.pressed = false
	t.controls._input(up)
	body.step(DT, [body])
	t.check(body.velocity.y > 0.0 and body.velocity.z > 0.0, "letting go of a wall launches up and away")
	hook.clear()
	t.check(hook.advance(body, DT) == null, "stage reset drops launch momentum")
	shot.free()

	body.teleport_to(lane, 0.0)
	var wall = t.box(Vector3(2, 3, 0.04), lane + Vector3(0, 1.5, -0.40))
	await t.physics_frame
	before = close.health
	t.player.engine.replace_stacks({})
	var blocked := _fire(t, "big_arrow", close.get_aim_position())
	blocked._physics_process(0.5)
	blocked.free()
	shot = _fire(t, "grapple_hook", close.get_aim_position())
	shot._physics_process(0.5)
	hang = hook.advance(body, DT)
	t.check(close.health == before and hang is Vector3 and hang.is_zero_approx(),
		"a thin wall at launch stops both swept shots and holds without pulling through")
	t.check(hook.advance(body, 4.0) == null and not hook.active, "an unreleased wall hang times out")
	shot.free()
	wall.free()
	perch.free()
	t.director.elements.clear()
	for enemy in [close, far]:
		t.director._mobs.erase(enemy)
		t.director._mob_specs.erase(enemy.get_instance_id())
		enemy.free()
	body.skill_id = primary
	body.skill_f_id = secondary
	t.equip("sword_short", "shield_buckler")
