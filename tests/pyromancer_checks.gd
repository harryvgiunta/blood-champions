extends RefCounted
## Live attack_stamina field. The director's element clock stays still: damage
## after the explosion must come from standing in fire, not a Burn DoT.
const Cast = preload("res://scripts/skills/skill_cast.gd")
const Elements = preload("res://scripts/elements.gd")
const DT := 1.0 / 60.0


static func exercise(t) -> void:
	t.equip("sword_short")
	t.body.skill_id = "pyromancer"
	t.body.combat.throw_cooldown = 0.0
	t.player.engine.replace_stacks({"level_up_skill": 2})
	t.player.regen_throws(15.0)
	var first = t.throw_enemy(Vector3(31, 0, 0))
	var entrant = t.throw_enemy(Vector3(31, 0, 6))
	var second = t.throw_enemy(Vector3(0, 0, 14))
	var front = t.throw_enemy(Vector3(-20.5, 0, 0))
	var behind = t.throw_enemy(Vector3(-23.5, 0, 0))
	var under = t.throw_enemy(Vector3(3, 0, 5))
	var beyond = t.throw_enemy(Vector3(12, 0, 20))
	var last = t.throw_enemy(Vector3(0, 0, 38))
	# The first shell must clear low cover; the third and fourth must not
	# cross a thin tall wall or a roof that misses the straight sightline.
	var low = t.box(Vector3(0.08, 2, 4), Vector3(15, 1, 0))
	var wall = t.box(Vector3(0.08, 12, 4), Vector3(-22, 6, 0))
	var roof = t.box(Vector3(9, 0.08, 14), Vector3(6, 6.1, 9))
	await t.physics_frame
	await t.physics_frame
	t.check(t.controls.apply_action(t.player_id, "throw", first.get_aim_position()), "Pyromancer accepts a distant aim")
	var volley: Cast
	for node in t.world.get_children():
		if node is Cast and node.id == "pyromancer" and not node.is_queued_for_deletion():
			volley = node
			volley.set_physics_process(false)
	var base: float = t.body.rig.melee_damage("right") * t.player.active_profile().damage_mult
	var before_final_tick := 0.0
	var expired := 0.0
	for frame in range(1, 366):
		# Turn before even the first physics tick, then just after each launch.
		match frame:
			1: t.body.combat.set_aim(second.get_aim_position())
			34: t.body.combat.set_aim(behind.get_aim_position())
			67: t.body.combat.set_aim(beyond.get_aim_position())
			100: t.body.combat.set_aim(Vector3(0, 0, 70))
			133: t.body.combat.set_aim(Vector3(8, 0, 0))
		if frame <= 150:
			t.body.accept_network_input(Vector2.RIGHT, false)
			t.body.step(DT, [t.body])
		if is_instance_valid(volley) and not volley.is_queued_for_deletion():
			volley._physics_process(DT)
		match frame:
			46: t.near(first.health, first.max_health, "mortars cannot hit before their descent")
			49:
				t.near(first.max_health - first.health, base * 1.64, "rank three reaches the release aim beyond 24 m over cover")
				t.check(Elements.count(int(first.get_meta(Elements.MARKS, 0)), Elements.FIRE) == 1,
					"the impact applies one Burn before any patch tick")
				t.near(entrant.health, entrant.max_health, "the future entrant was outside the blast")
				entrant.global_position = first.global_position + Vector3.BACK
				await t.physics_frame
			79:
				t.check(entrant.health < entrant.max_health, "walking into the first patch after impact burns a new target")
				t.near(second.health, second.max_health, "the next lane stays safe during the second arc")
			83: t.check(second.health < second.max_health, "second mortar lands on its own aim after 0.55 + 0.8 seconds")
			143:
				t.check(t.body.skill_effects.root_left > 0.0 and absf(t.body.global_position.x) < 0.01,
					"holding strafe cannot move the channeling caster")
			150:
				t.check(t.body.skill_effects.root_left == 0.0 and t.body.global_position.x > 0.01,
					"strafe resumes after 2.4 seconds while the last shot is still flying")
			178: t.near(last.health, last.max_health, "the fifth shell does not detonate on root expiry")
			182: t.check(last.health < last.max_health, "the fifth shell lands at the 40 m limit")
			226: before_final_tick = entrant.health
			230:
				expired = entrant.health
				t.check(expired < before_final_tick, "the patch is still burning at the three-second mark")
	t.check(front.health < front.max_health and behind.health == behind.max_health,
		"a thin wall stops both the shell and its splash")
	t.check(under.health < under.max_health and beyond.health == beyond.max_health,
		"the roof intercepts the high arc and fire falls beneath the contact")
	t.near(entrant.health, expired, "the first patch expires independently after three seconds")
	if is_instance_valid(volley): volley.free()
	for obstacle in [low, wall, roof]: obstacle.free()
	t.director.elements.clear()
	for enemy in [first, entrant, second, front, behind, under, beyond, last]:
		t.director._mobs.erase(enemy)
		t.director._mob_specs.erase(enemy.get_instance_id())
		enemy.free()
	t.body.skill_id = "throw"
	t.body.combat.throw_cooldown = 0.0
	t.equip("sword_short", "shield_buckler")
	t.player.regen_throws(15.0)
