extends RefCounted
## Uses the real bodies, controller, field, terrain and stationary live mobs from
## skill_checks. Advance the formation explicitly, not the player's input clock.
const Boys = preload("res://scripts/skills/the_boys.gd")
const Cast = preload("res://scripts/skills/skill_cast.gd")
const Combat = preload("res://scripts/combat.gd")
const NetLimits = preload("res://scripts/net_limits.gd")
const DT := 1.0 / 60.0

static func exercise(t) -> void:
	var hero = t.body
	var old_f: String = hero.skill_f_id
	var old_t: String = hero.skill_id
	var ranks: Dictionary = t.player.ability_levels.duplicate()
	var victim
	for mob in t.director._mobs:
		if is_instance_valid(mob) and mob.alive:
			victim = mob
			break
	t.equip("staff_fire")
	hero.skill_f_id = Boys.ID
	hero.skill_id = "impale"
	hero.combat.set_skill_cooldown(true, 0.0)
	t.player.engine.replace_stacks({"level_up_skill": 1, "double_throw": 10})
	t.player.ability_levels.assign({"fireball": 2})
	t.player.regen_throws(15.0)
	var seats: int = t.controls.bodies().size()
	t.check(t.controls.apply_action(t.player_id, "skill_f", victim.get_aim_position()), "G admits The Boys")
	var crew = hero.get_meta(Boys.KEY) if hero.has_meta(Boys.KEY) else null
	t.check(crew != null and crew.members.size() == 2 and t.controls.bodies().size() == seats,
		"double skill does not multiply the rank-two formation or create player seats")
	if crew != null:
		_exercise_cast(t, crew)
	Boys.clear(hero)
	# Single-source-of-truth guard: Bone Staff copies cast Bone Spear (never Fireball),
	# and rebound Lectern RMB spells are inherited and cast by The Boys identically!
	t.equip("staff_bone")
	hero.rig.starter_choices = {}
	hero.extra_skills["rmb"] = ""
	hero.skill_id = ""
	hero.skill_f_id = Boys.ID
	t.player.ability_levels.clear()
	Boys.summon(t.world, t.world, hero, 2)
	var bone_crew = hero.get_meta(Boys.KEY)
	bone_crew._physics_process(DT)
	for b in bone_crew.members:
		t.check(b.ability.active and b.ability.active_id == "bone_spear",
			"Bone Staff Boys cast Bone Spear, never Fireball (got %s)" % str(b.ability.active_id))
	Boys.clear(hero)
	hero.extra_skills["rmb"] = "bone_shrapnel"
	Boys.summon(t.world, t.world, hero, 1)
	var rmb_crew = hero.get_meta(Boys.KEY)
	rmb_crew._physics_process(DT)
	var rmb_boy = rmb_crew.members[0]
	var saw_shrapnel := false
	for ch in t.world.get_children():
		if ch is Cast and ch.actor == rmb_boy and ch.id == "bone_shrapnel":
			saw_shrapnel = true
			ch.queue_free()
	t.check(rmb_boy.skill_for_slot("rmb") == "bone_shrapnel" and saw_shrapnel,
		"Boys inherit custom Lectern RMB bindings and cast that exact spell")
	hero.extra_skills["rmb"] = ""
	Boys.clear(hero)
	t.player.ability_levels.assign(ranks)
	t.equip("sword_short", "shield_buckler")
	hero.skill_id = Boys.ID
	hero.skill_f_id = Boys.ID
	# Practice has live layer-two enemies but the owner has no RunPlayer.
	hero.roguelite = null
	Boys.summon(t.world, t.world, hero, 1)
	crew = hero.get_meta(Boys.KEY)
	crew._physics_process(DT)
	var boy = crew.members[0]
	t.near(boy.rig.swing_interval("right", "overhead"), hero.rig.swing_interval("right", "overhead"),
		"a copied melee swing matches the owner's exact attack speed")
	t.check(boy.rig.shield_equipped and boy.rig.held_main_id == "sword_short" and boy.velocity.length() > 0.0,
		"a melee copy carries both hands and closes on a real practice foe")
	t.check(not boy.has_meta(Boys.KEY) and boy.combat.skill_cooldown() == 0.0 and boy.combat.skill_cooldown(true) == 0.0,
		"two summon slots never cast a substitute skill or create grandchildren")
	Boys.summon(t.world, t.world, boy, 1)
	t.check(Boys.pack(boy) == null, "a direct nested summon is refused too")
	crew.left = DT * 2.0
	crew._physics_process(DT)
	t.check(Boys.time_left(hero) > 0.0, "formation remains for its last tick")
	crew._physics_process(DT)
	t.check(Boys.pack(hero) == null and not boy.is_in_group(Boys.GROUP), "timeout removes the last damage target")
	hero.roguelite = t.player
	Boys.summon(t.world, t.world, hero, 1)
	crew = hero.get_meta(Boys.KEY)
	t.director._floor_serial += 1
	crew._physics_process(DT)
	t.check(Boys.pack(hero) == null, "same stage node cannot carry a formation to a new floor")
	t.director._floor_serial -= 1
	Boys.summon(t.world, t.world, hero, 1)
	hero.enter_downed(-1)
	t.check(Boys.pack(hero) == null, "owner down clears all summons")
	for weapon in ["bow_short", "xbow_auto", "xbow_heavy"]:
		t.equip(weapon)
		var cycle: float = hero.rig.bow_cycle_rate()
		var draw: float = hero.rig.charge_seconds()
		Boys.summon(t.world, t.world, hero, 1)
		var archer = hero.get_meta(Boys.KEY).members[0]
		t.near(archer.rig.bow_cycle_rate(), cycle, "exact copy bow recovery speed: " + weapon)
		if not archer.rig.is_crossbow(): t.near(archer.rig.charge_seconds(), draw, "exact copy bow draw speed")
		t.near(hero.rig.bow_cycle_rate(), cycle, "summoning leaves the owner's recovery alone")
		Boys.clear(hero)
	t.equip("sword_short", "shield_buckler")
	hero.skill_id = old_t
	hero.skill_f_id = old_f
	hero.combat.set_skill_cooldown(true, 0.0)
	await t.process_frame

static func _exercise_cast(t, crew) -> void:
	var hero = t.body
	t.near(Boys.time_left(hero), 8.0, "eight seconds at release")
	var stamina: float = hero.stamina
	crew._physics_process(DT)
	for boy in crew.members:
		t.check(boy.slot == hero.slot and boy.combat.source_id == hero.slot and boy.peer_id == 0 \
			and boy.roguelite == null and not boy.has_meta(&"ironwood_player") and boy.collision_layer == 4,
			"copies inherit kill credit but not inventory, control or player identity")
		t.check(boy.rig.staff_active and boy.rig.staff_index == hero.rig.staff_index and boy.appearance == hero.appearance,
			"summoned hero wears the casting rig and staff")
		t.check(boy.ability.active_id == "fireball" and boy.combat.skill_cooldown() > 0.0,
			"each boy aims and starts a weapon ability and the other skill on its own")
		t.near(boy.ability.playback_rate, hero.rig.spell_attack_rate() * hero.roguelite.spell_cast_scale(),
			"a copied staff casts at the owner's exact spell speed")
		boy.ability.advance(0.51 / boy.ability.playback_rate)
	var spells := 0
	for spell in t.world.abilities.missiles():
		if spell.shooter not in crew.members: continue
		spells += 1
		t.check(spell.performance_id == "fireball" and spell.source_id == hero.slot and spell.authoritative_damage,
			"the copied weapon ability releases a real spell with owner credit")
		var foe = crew._targets[crew.members.find(spell.shooter)]
		t.check(spell.strike != null and is_equal_approx(spell.strike.factor(foe), 1.0),
			"the copied fireball carries full exact-copy power to contact")
		spell.free()
	t.check(spells == 2, "two independently launched staff spells")
	var strikes := 0
	var primary_hits := 0
	for cast in t.world.get_children():
		if not cast is Cast or cast.actor not in crew.members: continue
		var target = crew._targets[crew.members.find(cast.actor)]
		var before: float = target.health
		for frame in 12:
			if not cast.is_queued_for_deletion(): cast._physics_process(DT)
		t.check(cast.id == "impale" and cast.level == 2 and cast.run == t.player and target.last_hitter == hero.slot,
			"the other skill inherits the owner's RunPlayer bonuses, hits a live enemy and credits the owner")
		if cast.copy_index == 0:
			var base := Combat.throw_damage(hero.rig) / Combat.THROW_DAMAGE
			t.check(before - target.health >= base * 1.90,
				"rank-two Impale deals full exact-copy damage with owner bonuses (got %.2f)" % (before - target.health))
			primary_hits += 1
		strikes += 1
		cast.free()
	t.check(primary_hits == 2 and strikes == 2 * t.player.engine.throw_count(),
		"each boy inherits owner's double_throw echo copies (%d casts for %d copies/boy)" % [strikes, t.player.engine.throw_count()])
	t.near(hero.stamina, stamina, "boy attacks never spend the hero's stamina")
	var guest = hero.get_script().new()
	t.world.add_child(guest)
	Boys.receive(guest, Boys.pack(hero), 1)
	var mirrors = guest.get_meta(Boys.KEY)
	var mirror = mirrors.members[1]
	t.check(Boys.mirror(guest, Boys.tag(crew.members[1])) == mirror,
		"copied spells replay on the right guest rig rather than the owner")
	t.check(not mirror.authoritative and not mirror.combat.damage_enabled and mirror.rig.staff_active \
		and mirror.global_position.distance_to(crew.members[1].global_position) < 0.02, "guest sees a passive staff replica")
	var first = crew.members[0]
	var hp: float = first.health
	first.take_damage(5.0, -1, false, false)
	t.near(hp - first.health, 5.0 * (1.0 - first.rig.damage_reduction(false)), "boys take exact 1.0x copy damage with hero armor")
	first.take_damage(1000.0, -1)
	Boys.receive(guest, Boys.pack(hero), 2)
	t.check(mirrors.members[0] == null and mirrors.members[1] == mirror and not first.is_in_group(Boys.GROUP),
		"a dying boy disappears without reassigning his brother's replica")
	Boys.receive(guest, null, 3)
	t.check(Boys.time_left(guest) == 0.0, "empty snapshot dismisses every guest copy")
	guest.free()
	Boys.summon(t.world, t.world, hero, 11)
	t.check(crew.is_queued_for_deletion() and hero.get_meta(Boys.KEY).members.size() == 11,
		"recasting replaces, not stacks, the previous group")
	t.check(NetLimits.fits([123, [[t.player_id, hero.pack_body_snapshot()]], 1 << 32]),
		"the owner and eleven boys fit a single unreliable snapshot")
