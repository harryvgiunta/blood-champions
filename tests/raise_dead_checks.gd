extends RefCounted
## Uses the real bodies, controller, field, terrain and live mobs from
## skill_checks. Steps SkillCast explicitly just like live authority ticks.
const Raised = preload("res://scripts/skills/raised_skeletons.gd")
const Skeleton = preload("res://scripts/skills/raised_skeleton.gd")
const Cast = preload("res://scripts/skills/skill_cast.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const NetLimits = preload("res://scripts/net_limits.gd")
const DT := 1.0 / 60.0


static func _casts(t) -> Array[Cast]:
	var casts: Array[Cast] = []
	for node in t.world.get_children():
		if node is Cast and not node.is_queued_for_deletion():
			node.set_physics_process(false)
			casts.append(node)
	return casts


static func _clear(casts: Array[Cast]) -> void:
	for cast in casts:
		if is_instance_valid(cast):
			cast.free()


static func _step(casts: Array[Cast], frames: int) -> void:
	for _frame in frames:
		for cast in casts:
			if is_instance_valid(cast) and not cast.is_queued_for_deletion():
				cast._physics_process(DT)


static func _make_corpse(t, at: Vector3):
	var body = t.throw_enemy(at)
	body.take_damage(body.health, 1)
	body.max_health = 60.0
	body.add_to_group(&"skill_corpses")
	return body


static func exercise(t) -> void:
	var hero = t.body
	var old_t: String = hero.skill_id
	var old_f: String = hero.skill_f_id
	var old_stacks = t.player.engine._stacks.duplicate() if t.player.engine.get("_stacks") != null else {}
	var foe = t.throw_enemy(Vector3(0, 0, -3.5))
	foe.max_health = 500.0
	foe.health = 500.0
	var corpse_a = _make_corpse(t, Vector3(1.5, 0, -2.2))
	var corpse_b = _make_corpse(t, Vector3(-1.5, 0, -2.2))
	await t.physics_frame
	await t.physics_frame

	# 1. Cast raise_dead with two corpses and verify real skeletal rigs & kits.
	hero.skill_id = "raise_dead"
	hero.combat.throw_cooldown = 0.0
	hero.stamina = 100.0
	t.player.engine.replace_stacks({})
	t.player.regen_throws(15.0)
	t.check(t.controls.apply_action(t.player_id, "throw", foe.get_aim_position()), "raise_dead admits cast")
	var casts := _casts(t)
	t.check(casts.size() == 1, "raise_dead creates one SkillCast")
	_step(casts, 1)
	var crew = hero.get_meta(Raised.KEY) if hero.has_meta(Raised.KEY) else null
	t.check(crew != null and crew.members.size() == 2, "two corpses raise two skeletons")
	t.check(crew != null and crew.left >= 23.5, "raise_dead Lv1 lasts 24 seconds (got %.1f)" % (crew.left if crew else 0.0))
	if crew != null:
		for skel in crew.members:
			var timer_lbl := skel.get_node_or_null("LifeTimer") as Label3D
			t.check(timer_lbl != null and timer_lbl.visible and timer_lbl.text.ends_with("s"),
				"raised skeleton displays a visible overhead countdown timer")
	t.check(not corpse_a.is_in_group(&"skill_corpses") and not corpse_b.is_in_group(&"skill_corpses"),
		"raised corpses are consumed and cannot be claimed again")
	if crew != null and crew.members.size() == 2:
		_verify_rigs_and_kits(t, crew)
		_verify_standing_and_combat(t, casts, crew, foe)
		_verify_wire_and_death(t, crew)

	# 2. Recasting with no corpses keeps the live squad untouched.
	var fresh_a = _make_corpse(t, Vector3(2.0, 0, -2.5))
	var fresh_b = _make_corpse(t, Vector3(-2.0, 0, -2.5))
	await t.physics_frame
	hero.combat.throw_cooldown = 0.0
	hero.stamina = 100.0
	t.player.regen_throws(15.0)
	t.check(t.controls.apply_action(t.player_id, "throw", foe.get_aim_position()), "recast raise_dead")
	casts = _casts(t)
	_step(casts, 1)
	var crew2 = hero.get_meta(Raised.KEY) if hero.has_meta(Raised.KEY) else null
	t.check(crew2 != null and crew2 != crew, "recasting with fresh corpses replaces the old squad")
	var old_serial: int = crew2.serial if crew2 != null else -1
	hero.combat.throw_cooldown = 0.0
	hero.stamina = 100.0
	t.player.regen_throws(15.0)
	t.check(t.controls.apply_action(t.player_id, "throw", foe.get_aim_position()), "empty recast allowed")
	casts = _casts(t)
	_step(casts, 1)
	t.check(hero.has_meta(Raised.KEY) and hero.get_meta(Raised.KEY).serial == old_serial,
		"recasting with zero corpses preserves the living squad")

	# 3. Copies duplicate skeletons without claiming extra corpses.
	var single = _make_corpse(t, Vector3(0.8, 0, -2.2))
	await t.physics_frame
	hero.combat.throw_cooldown = 0.0
	hero.stamina = 100.0
	t.player.engine.replace_stacks({"double_throw": 10})
	t.player.regen_throws(15.0)
	t.check(t.controls.apply_action(t.player_id, "throw", foe.get_aim_position()), "doubled raise_dead cast")
	casts = _casts(t)
	_step(casts, 1)
	var doubled = hero.get_meta(Raised.KEY) if hero.has_meta(Raised.KEY) else null
	t.check(doubled != null and doubled.members.size() == 2 and not single.is_in_group(&"skill_corpses"),
		"double skill duplicates a single corpse into two skeletons without extra claims")

	# 3b. Level scaling: +1 skeleton and +2 s duration per skill level (Lv 3 -> 4 skeletons, 28 s).
	var lv_corpses := []
	for k in 5:
		lv_corpses.append(_make_corpse(t, Vector3(float(k - 2) * 0.9, 0, -2.4)))
	await t.physics_frame
	hero.combat.throw_cooldown = 0.0
	hero.stamina = 100.0
	t.player.engine.replace_stacks({"level_up_skill": 2})
	t.player.regen_throws(15.0)
	t.check(t.controls.apply_action(t.player_id, "throw", foe.get_aim_position()), "Lv3 raise_dead cast")
	casts = _casts(t)
	_step(casts, 1)
	var scaled_crew = hero.get_meta(Raised.KEY) if hero.has_meta(Raised.KEY) else null
	t.check(scaled_crew != null and scaled_crew.members.size() == 4 and scaled_crew.left >= 27.5,
		"raise_dead Lv3 raises 4 skeletons (+1/level) for 28 s (+2 s/level)")
	var base_dmg: float = float(scaled_crew.members[0].damage_scale) if scaled_crew != null and scaled_crew.members[0] != null else 0.0
	var base_hp: float = float(scaled_crew.members[0].max_health) if scaled_crew != null and scaled_crew.members[0] != null else 0.0
	var base_left: float = float(scaled_crew.left) if scaled_crew != null else 0.0
	for lc in lv_corpses:
		if is_instance_valid(lc): lc.free()
	_clear(casts)

	# 3c. Minion modifier pool scales skeleton damage, duration, and life.
	var mod_corpse = _make_corpse(t, Vector3(0.5, 0, -2.2))
	await t.physics_frame
	hero.combat.throw_cooldown = 0.0
	hero.stamina = 100.0
	t.player.engine.replace_stacks({"level_up_skill": 2})
	t.player.engine.set_worn({"neck": {"slot": "neck", "item_id": "neck_ember",
		"stats": {"minion_damage_mult": 0.50, "minion_duration_mult": 0.50, "minion_life_mult": 0.60}}})
	t.player.regen_throws(15.0)
	t.check(t.controls.apply_action(t.player_id, "throw", foe.get_aim_position()), "minion-buffed raise_dead cast")
	casts = _casts(t)
	_step(casts, 1)
	var buffed_crew = hero.get_meta(Raised.KEY) if hero.has_meta(Raised.KEY) else null
	var buffed_skel = buffed_crew.members[0] if buffed_crew != null and not buffed_crew.members.is_empty() else null
	t.check(buffed_crew != null and buffed_skel != null
		and is_equal_approx(float(buffed_skel.damage_scale), base_dmg * 1.5)
		and is_equal_approx(float(buffed_skel.max_health), base_hp * 1.6)
		and absf(float(buffed_crew.left) - base_left * 1.5) < 0.05,
		"minion modifiers scale raised skeleton damage (+50%), life (+60%), and duration (+50%)")
	t.player.engine.set_worn(t.player.worn_all())
	if is_instance_valid(mod_corpse): mod_corpse.free()
	_clear(casts)

	# 4. Lifecycle: owner downed and floor change dismiss skeletons.
	var prev_floor: int = t.director._floor_serial
	t.director._floor_serial += 1
	_step(casts, 1)
	t.check(Raised.pack(hero) == null, "changing floor clears raised skeletons")
	t.director._floor_serial = prev_floor
	_clear(casts)

	var corpse_c = _make_corpse(t, Vector3(1.0, 0, -2.0))
	await t.physics_frame
	hero.combat.throw_cooldown = 0.0
	hero.stamina = 100.0
	t.player.engine.replace_stacks({})
	t.player.regen_throws(15.0)
	t.controls.apply_action(t.player_id, "throw", foe.get_aim_position())
	casts = _casts(t)
	_step(casts, 1)
	t.check(Raised.pack(hero) != null, "fresh skeleton active before owner down")
	hero.enter_downed(-1)
	t.check(Raised.pack(hero) == null, "owner down clears raised skeletons")
	_clear(casts)

	# 5. Direct range discipline check on a bow skeleton (swaps to blade up close & backs off).
	_verify_bow_and_staff_behavior(t, foe)

	for node in [foe, corpse_a, corpse_b, fresh_a, fresh_b, single, corpse_c]:
		if is_instance_valid(node):
			node.free()
	hero.skill_id = old_t
	hero.skill_f_id = old_f
	t.player.engine.replace_stacks(old_stacks)
	hero.combat.throw_cooldown = 0.0
	await t.process_frame


static func _verify_rigs_and_kits(t, crew) -> void:
	var s0 = crew.members[0]
	var s1 = crew.members[1]
	t.check(Skeleton.MELEE_KITS.has(s0.kit_index), "first raised skeleton rolls a melee kit")
	t.check(Skeleton.RANGED_KITS.has(s1.kit_index), "second raised skeleton rolls a bow or bone staff kit")
	for skel in crew.members:
		var meshes: Array[MeshInstance3D] = skel.rig.skin_meshes()
		t.check(meshes.size() == 1 and meshes[0].name == "SkeletonBones", "skeleton wears procedural SkeletonBones mesh")
		if meshes.size() == 1:
			var m := meshes[0]
			t.check(m.mesh != null and m.mesh.get_surface_count() == 3, "skeleton mesh has bone, cavity and soul surfaces")
			t.check(m.skin != null and m.skin.get_bind_count() == skel.rig.skeleton.get_bone_count(),
				"skeleton skin binds cleanly to all 65 rig bones")
		var hidden_ok := true
		for mesh_name in skel.rig.RANGER_BODY_MESHES:
			var shipped = skel.rig._model.find_child(mesh_name, true, false)
			if shipped is MeshInstance3D and shipped.visible:
				hidden_ok = false
		t.check(hidden_ok, "all ranger human body meshes are hidden on skeleton")
		t.check(not skel.ability_id.is_empty(), "skeleton rolls a simple weapon ability")
		if not skel.ability_id.is_empty():
			t.check(AbilityRules.fits_rig(AbilityRules.by_id(skel.ability_id), skel.rig),
				"skeleton ability fits its held weapon: " + skel.ability_id)
		t.check(skel.collision_layer == 4 and skel.is_in_group(Skeleton.GROUP),
			"live authority skeleton occupies ally layer 4 and group")


static func _verify_standing_and_combat(t, casts: Array[Cast], crew, foe) -> void:
	var standing: Array = t.director._standing_bodies()
	for skel in crew.members:
		t.check(standing.has(skel), "run_director exposes live skeletons as enemy targets")
	var before: float = foe.health
	var ability_seen := false
	for _frame in 150:
		_step(casts, 1)
		for skel in crew.members:
			if is_instance_valid(skel) and skel.alive and skel.ability.active:
				ability_seen = true
	t.check(foe.health < before, "raised skeletons fight and damage a live enemy")
	t.check(ability_seen, "at least one skeleton triggers its simple ability during combat")
	t.check(foe.last_hitter == t.body.slot, "skeleton damage credits the casting player")


static func _verify_wire_and_death(t, crew) -> void:
	var hero = t.body
	var payload = Raised.pack(hero)
	t.check(payload != null, "live skeletons pack into snapshot payload")
	t.check(NetLimits.fits([123, [[t.player_id, hero.pack_body_snapshot()]], 1 << 32]),
		"owner snapshot with raised skeletons fits one unreliable datagram")
	var guest = hero.get_script().new()
	t.world.add_child(guest)
	guest.authoritative = false
	guest.alive = true
	guest.downed = false
	guest.floor_pending = false
	Raised.receive(guest, payload, 1)
	var mirrors = guest.get_meta(Raised.KEY) if guest.has_meta(Raised.KEY) else null
	t.check(mirrors != null and mirrors.members[0] != null and mirrors.members[1] != null,
		"guest spawns matching skeleton replicas")
	if mirrors != null and mirrors.members[1] != null:
		var m1 = mirrors.members[1]
		var s1 = crew.members[1]
		var m1_timer := m1.get_node_or_null("LifeTimer") as Label3D
		t.check(m1_timer != null and m1_timer.visible and m1_timer.text.ends_with("s"),
			"guest skeleton replica also displays a visible overhead countdown timer")
		t.check(m1.replica and not m1.authoritative and m1.kit_index == s1.kit_index \
			and m1.global_position.distance_to(s1.global_position) < 0.05,
			"guest replica mirrors kit and position passively")
		t.check(Raised.mirror(guest, Raised.tag(s1)) == m1,
			"sign ticket resolves to the matching guest skeleton")
	# Test guard reaction and death cleanup on skeleton 0.
	var s0 = crew.members[0]
	var hp_before: float = s0.health
	s0.ability.cancel()
	s0.combat.stop()
	s0.rig.abort_melee("right")
	if s0.combat.start_block(-s0.rig.global_basis.z):
		var outcome: int = s0.receive_melee(10.0, 999, s0.global_position - s0.rig.global_basis.z * 1.2)
		t.check(outcome in [s0.Combat.DEFENSE_BLOCK, s0.Combat.DEFENSE_PARRY, s0.Combat.DEFENSE_WEAK_BLOCK],
			"raised skeleton can block or parry incoming melee blows")
	s0.take_damage(9999.0, 999)
	t.check(not s0.alive and not s0.is_in_group(Skeleton.GROUP) and not s0.is_in_group(&"skill_corpses"),
		"killed skeleton leaves active group and never becomes a fresh corpse")
	t.check(s0.health < hp_before, "skeleton health drains from hits")
	Raised.receive(guest, Raised.pack(hero), 2)
	t.check(mirrors.members[0] == null and mirrors.members[1] != null,
		"dead skeleton disappears on guest without shifting its sibling replica")
	Raised.receive(guest, null, 3)
	t.check(Raised.time_left(guest) == 0.0, "empty snapshot dismisses guest skeleton replicas")
	guest.free()


static func _verify_bow_and_staff_behavior(t, foe) -> void:
	# Bow skeleton at 15 m stays on bow; closing to 4 m swaps to backup sword.
	var bow_skel := Skeleton.new()
	t.world.add_child(bow_skel)
	bow_skel.configure(1, 1, 7, true, t.body, null, 80.0, 0.5, Vector3.RIGHT)
	bow_skel.spawn_at(foe.global_position + Vector3(0, 0, 15.0), Vector3.FORWARD)
	bow_skel.set_target(foe)
	bow_skel.step(DT)
	t.check(bow_skel.rig.weapon == "bow", "bow skeleton keeps bow out at long range")
	bow_skel.global_position = foe.global_position + Vector3(0, 0, 4.0)
	bow_skel._cast_wait = 10.0
	bow_skel.step(DT)
	t.check(bow_skel.rig.weapon == "sword", "bow skeleton swaps to blade when foe closes in")
	bow_skel.free()

	# Staff skeleton rolls a bone spell and keeps staff equipped.
	var mage_skel := Skeleton.new()
	t.world.add_child(mage_skel)
	mage_skel.configure(1, 3, 7, true, t.body, null, 80.0, 0.5, Vector3.RIGHT)
	mage_skel.spawn_at(foe.global_position + Vector3(0, 0, 10.0), Vector3.FORWARD)
	t.check(mage_skel.rig.staff_active and mage_skel.ability_id in Skeleton.ABILITY_POOLS.staff,
		"staff skeleton wields bone staff and rolls a bone spell: " + mage_skel.ability_id)
	mage_skel.free()
