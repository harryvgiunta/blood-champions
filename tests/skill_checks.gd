extends RefCounted
## Uses the live controller, bodies, terrain and run engine of attack_stamina.
## Step only the casts so their exact contact frames can be checked without
## changing the weapon animation clock, enemy positions or stamina pool.
const Cast = preload("res://scripts/skills/skill_cast.gd")
const Rules = preload("res://scripts/skills/skill_rules.gd")
const Elements = preload("res://scripts/elements.gd")
const Receipts = preload("res://scripts/warband/combat_receipts.gd")
const Traits = preload("res://scripts/attack_traits.gd")

static func _ready_cast(t, id: String, mods := {}) -> void:
	t.body.skill_id = id
	t.body.combat.throw_cooldown = 0.0
	t.body.stamina = 100.0
	t.player.engine.replace_stacks(mods)
	t.player.regen_throws(15.0)
	t.director.elements.clear()

static func _casts(t) -> Array[Cast]:
	var casts: Array[Cast] = []
	for node in t.world.get_children():
		if node is Cast and not node.is_queued_for_deletion():
			node.set_physics_process(false)
			casts.append(node)
	return casts

const SpellProjectile = preload("res://scripts/spell_projectile.gd")
const FireRay = preload("res://scripts/fire_ray.gd")

static func _step(casts: Array[Cast], frames: int, t = null) -> void:
	for frame in frames:
		for cast in casts:
			if is_instance_valid(cast) and not cast.is_queued_for_deletion():
				cast._physics_process(1.0 / 60.0)
		if t != null and is_instance_valid(t.world) and is_instance_valid(t.world.abilities):
			for m in t.world.abilities.missiles():
				if is_instance_valid(m) and not m.is_queued_for_deletion():
					m.set_physics_process(false)
					m._physics_process(1.0 / 60.0)
			for b in t.world.abilities.beams():
				if is_instance_valid(b) and not b.is_queued_for_deletion():
					b.set_physics_process(false)
					b._physics_process(1.0 / 60.0)

static func _clear(casts: Array[Cast], t = null) -> void:
	for cast in casts:
		if is_instance_valid(cast): cast.free()
	if t != null and is_instance_valid(t.world) and is_instance_valid(t.world.abilities):
		for m in t.world.abilities.missiles():
			if is_instance_valid(m): m.free()
		for b in t.world.abilities.beams():
			if is_instance_valid(b): b.free()

static func exercise(t) -> void:
	t.world.roguelite = t.director
	t.director._floor_serial = 10
	var saved_mask: int = t.body.combat.target_mask
	t.body.combat.target_mask = 2
	t.equip("sword_short", "shield_buckler")
	var victim = t.throw_enemy(Vector3(0, 0, -2))
	var gap = t.throw_enemy(Vector3(0, 0, -3).rotated(Vector3.UP, deg_to_rad(18)))
	var far = t.throw_enemy(Vector3(0, 0, -4))
	var spirit = t.throw_enemy(Vector3(1, 0, -2))
	spirit.take_damage(spirit.health, 1)
	spirit.max_health = 30.0
	await t.physics_frame
	await t.physics_frame
	var aim: Vector3 = victim.get_aim_position()
	for id: String in Rules.IDS:
		# These have separate release, state, movement or projectile checks below.
		if id in ["throw", "ember_edge", "the_boys", "ambush", "fly", "avatar", "big_arrow", "pyromancer", "grapple_hook"]: continue
		_ready_cast(t, id)
		if id in ["raise_dead", "corpse_explosion"]: spirit.add_to_group(&"skill_corpses")
		var before: float = victim.health
		if id == "soul_harvest": t.body.health = t.body.max_health * 0.5
		var health: float = t.body.health
		t.check(t.controls.apply_action(t.player_id, "throw", aim), id + " usable with sword and shield")
		t.near(t.body.stamina, 86.0, id + " pays for one attack")
		t.check(not t.body.combat.begin_throw(), id + " cannot bypass cooldown")
		var casts := _casts(t)
		t.check(casts.size() == 1 and t.world.projectiles.is_empty(), id + " replaces the thrown sword")
		if id == "meteor":
			_step(casts, 88, t)
			t.near(victim.health, before, "Meteor's warning is harmless")
		_step(casts, 128, t)
		t.check(victim.health < before, id + " actually damages a live target")
		match id:
			"fan_of_knives":
				t.check(before - victim.health in [6.0, 12.0], "one narrow fan contact at base or critical power")
				t.check(gap.health == gap.max_health and far.health == far.max_health,
					"a knife leaves real gaps, does not splash, and stops on the first body")
			"impale": t.check(far.health < far.max_health, "a spear crosses the first target")
			"phoenix":
				t.check(t.body.velocity.y > 0.0, "Phoenix launches the player")
				t.body.velocity = Vector3.ZERO
				t.body.air.grounded = true
			"soul_harvest": t.check(t.body.health > health, "a real drain restores missing health")
			"raise_dead", "corpse_explosion":
				t.check(not spirit.is_in_group(&"skill_corpses"), "a spent corpse cannot be claimed twice")
			"fire_tornado", "fire_nova", "flame_wall", "meteor":
				t.check(Elements.count(int(victim.get_meta(Elements.MARKS, 0)), Elements.FIRE) > 0,
					id + " pays Burn on a surviving target")
		_clear(casts, t)

	# A weapon starter and F remain independent even while holding a staff cast.
	t.equip("staff_fire")
	_ready_cast(t, "fan_of_knives", {"level_up_skill": 1, "heavy_throw": 1, "quick_throw": 1,
		"double_throw": 10, "cold_throw": 1, "fire_throw": 1, "nature_throw": 1, "efficient_skill": 1})
	t.check(t.body.combat.begin_staff(), "begin normal RMB staff action")
	var before_t: float = t.body.stamina
	var before_hit: float = victim.health
	Receipts.recording = true
	Receipts.drain()
	t.check(t.body.combat.begin_throw() and t.body.ability.active, "a staff user can fan without losing the current cast")
	t.near(before_t - t.body.stamina, 16.0, "a doubled skill pays the discounted price once")
	t.near(t.body.combat.throw_cooldown, 5.5, "Heavy and Quick both affect a non-Throw skill")
	var fans := _casts(t)
	_step(fans, 30)
	var knives := 0
	for packet in Receipts.drain():
		if packet[0] == Receipts.Kind.FX and packet[1] == "skill" and packet[3][1] == "bolt": knives += 1
	Receipts.recording = false
	t.check(knives == 24, "Double Skill with Level Up Skill emits two twelve-knife fans for guests")
	t.check(victim.health <= before_hit - 24.0, "Heavy Skill applies to both fans")
	for element in [Elements.ICE, Elements.FIRE, Elements.NATURE]:
		t.check(Elements.count(int(victim.get_meta(Elements.MARKS, 0)), element) == 2, "each fan hit applies " + element)
	_clear(fans)
	t.body.combat.stop()
	# A thin obstruction on the leading spoke must stop the knife even at
	# high speed. Neither touching scenery nor a nearby body deals splash.
	var cover = t.box(Vector3(0.6, 2.0, 0.04), Vector3(0.0, 1.0, -1.0))
	await t.physics_frame
	_ready_cast(t, "fan_of_knives")
	before_hit = victim.health
	t.check(t.body.combat.begin_throw(), "the player may release a fan beside cover")
	fans = _casts(t)
	_step(fans, 22)
	t.near(victim.health, before_hit, "narrow knives cannot tunnel through a thin wall")
	_clear(fans)
	cover.free()
	# The top rank grants three radial waves. A triple roll adds two single
	# waves, not two more storms. Count the outbound heads before they turn.
	_ready_cast(t, "fan_of_knives", {"level_up_skill": 10, "triple_throw": 10})
	var rolls := RandomNumberGenerator.new()
	for seed_value in 128:
		rolls.seed = seed_value
		if rolls.randf() < 0.5:
			t.player.engine.rng.seed = seed_value
			break
	Receipts.recording = true
	Receipts.drain()
	t.check(t.body.combat.begin_throw(), "maximum level skill accepted")
	fans = _casts(t)
	_step(fans, 20)
	knives = 0
	for packet in Receipts.drain():
		if packet[0] == Receipts.Kind.FX and packet[1] == "skill" and packet[3][1] == "bolt" \
				and packet[2].distance_to(t.body.global_position + Vector3.UP * 0.7) < 0.001:
			knives += 1
	Receipts.recording = false
	t.check(knives == 150, "Triple Skill plus Knife Storm sends exactly five thirty-knife waves")
	_clear(fans)
	t.equip("bow_short")
	_ready_cast(t, "meteor", {"heavy_throw": 1, "efficient_skill": 1})
	t.body.stamina = 3.99
	t.check(not t.body.combat.begin_throw() and t.body.combat.throw_cooldown == 0.0,
		"an unaffordable F cannot begin a cast or start its cooldown")
	t.body.stamina = 4.0
	t.check(t.controls.apply_action(t.player_id, "throw", aim), "bow accepts Meteor at its discounted price")
	t.near(t.body.stamina, 0.0, "Meteor costs eight less than a bow shot")
	t.near(t.body.combat.throw_cooldown, 10.8, "Heavy Skill increases Meteor's nine-second cooldown by 20%")
	var pending := _casts(t)
	_step(pending, 12)
	before_hit = victim.health
	t.director._floor_serial += 1
	_step(pending, 120)
	t.check(victim.health == before_hit and _casts(t).is_empty(), "a delayed strike cannot cross floors")
	_clear(pending)
	t.equip("sword_short", "shield_buckler")
	_ready_cast(t, "ember_edge", {"melee_throw": 10, "efficient_skill": 1})
	t.body.stamina = 6.0
	var rng := RandomNumberGenerator.new()
	for seed_value in 128:
		rng.seed = seed_value
		if rng.randf() < 0.5:
			t.player.engine.rng.seed = seed_value
			break
	t.body.note_attack_landed(victim, "right", 5.0, false, Traits.Hit.MELEE)
	t.check(t.body.ember_edge.left > 0.0 and t.world.projectiles.is_empty(), "Melee Reflex invokes the selected imbue, not Throw")
	t.near(t.body.stamina, 0.0, "Reflex can trigger with only the discounted stamina available")
	t.equip("dagger_iron")
	_ready_cast(t, "throw", {"efficient_skill": 1})
	t.body.stamina = 0.0
	t.check(t.body.combat.begin_throw() and t.body.stamina == 0.0 and not t.body.combat.begin_throw(),
		"a free dagger throw still uses its cooldown and never refunds stamina")
	t.clear_arrows()
	t.advance(5.0)
	t.equip("sword_short", "shield_buckler")
	_ready_cast(t, "throw", {"level_up_skill": 3})
	t.check(t.body.combat.begin_throw() and t.world.projectiles.size() == 1, "reselecting Throw restores the physical weapon")
	if t.world.projectiles.size() == 1:
		t.near(t.world.projectiles[0].damage, t.body.rig.melee_damage("right") * 2.6, "Level Up Skill increases Throw's direct and splash base")
	t.clear_arrows()
	t.director.elements.clear()
	# Fan of Knives: enlarged hit radius & ground sweep hit tiny 0.42m critters on the floor.
	var OcularMob = preload("res://scripts/ocular_mob.gd")
	var BloodSpawn = preload("res://scripts/roguelite/blood_spawn.gd")
	var spider = OcularMob.new()
	spider.configure({"species": "ocular_spiderling", "seed": 5})
	t.world.add_child(spider)
	spider.global_position = Vector3(0.0, 0.0, -2.2).rotated(Vector3.UP, deg_to_rad(72.0))
	spider.set_physics_process(false); spider.max_health = 500.0; spider.health = 500.0
	t.director._mobs.append(spider); t.director._mob_specs[spider.get_instance_id()] = {"kind": "ocular", "species": "ocular_spiderling"}
	var mini_spawn = BloodSpawn.new()
	mini_spawn.configure({"form": 0, "mini": true}, 1.0, 1.0, 1.0)
	t.world.add_child(mini_spawn)
	mini_spawn.global_position = Vector3(0.0, 0.0, -2.2).rotated(Vector3.UP, deg_to_rad(-72.0))
	mini_spawn.set_physics_process(false); mini_spawn.max_health = 500.0; mini_spawn.health = 500.0
	t.director._mobs.append(mini_spawn); t.director._mob_specs[mini_spawn.get_instance_id()] = {"kind": "blood_spawn"}
	var wide_spoke := Vector3(0.0, 0.0, -1.0).rotated(Vector3.UP, deg_to_rad(144.0))
	var wide_perp := wide_spoke.cross(Vector3.UP).normalized()
	var off_spider = OcularMob.new()
	off_spider.configure({"species": "ocular_spiderling", "seed": 8})
	t.world.add_child(off_spider)
	off_spider.global_position = wide_spoke * 2.5 + wide_perp * 0.36
	off_spider.set_physics_process(false); off_spider.max_health = 500.0; off_spider.health = 500.0
	t.director._mobs.append(off_spider); t.director._mob_specs[off_spider.get_instance_id()] = {"kind": "ocular", "species": "ocular_spiderling"}
	await t.physics_frame
	_ready_cast(t, "fan_of_knives")
	t.check(t.controls.apply_action(t.player_id, "throw", aim), "fan_of_knives launches against small ground targets")
	var fok_casts := _casts(t)
	_step(fok_casts, 24, t)
	t.check(spider.health < 500.0 and mini_spawn.health < 500.0,
		"fan_of_knives hits tiny 0.42m spiderlings and mini blood spawn on the ground")
	t.check(off_spider.health < 500.0,
		"fan_of_knives enlarged 0.45m hit radius catches off-axis small ground targets")
	_clear(fok_casts, t)
	for extra_mob in [spider, mini_spawn, off_spider]:
		t.director._mobs.erase(extra_mob)
		t.director._mob_specs.erase(extra_mob.get_instance_id())
		extra_mob.free()
	await t.physics_frame
	# Soul Harvest: shoots N = skill level siphon links over 4 s, flowing life AND stamina back.
	var sh_targets: Array = [victim, gap, far]
	for foe in sh_targets: foe.health = foe.max_health
	_ready_cast(t, "soul_harvest")
	t.body.health = t.body.max_health * 0.4
	t.body.stamina = 40.0
	var hp1: float = t.body.health
	var st1: float = t.body.stamina
	t.check(t.controls.apply_action(t.player_id, "throw", aim), "soul_harvest Lv1 launches")
	var sh1 := _casts(t)
	_step(sh1, 60, t)
	var hit_count_lv1 := 0
	for foe in sh_targets:
		if foe.health < foe.max_health: hit_count_lv1 += 1
	t.check(hit_count_lv1 == 1, "soul_harvest Lv1 links exactly 1 enemy (got %d)" % hit_count_lv1)
	t.check(t.body.health > hp1 and t.body.stamina > st1,
		"soul_harvest Lv1 siphons both life and stamina back into the caster")
	_clear(sh1, t)
	for foe in sh_targets: foe.health = foe.max_health
	_ready_cast(t, "soul_harvest", {"level_up_skill": 2})
	t.body.health = t.body.max_health * 0.4
	t.body.stamina = 40.0
	var hp3: float = t.body.health
	var st3: float = t.body.stamina
	t.check(t.controls.apply_action(t.player_id, "throw", aim), "soul_harvest Lv3 launches")
	var sh3 := _casts(t)
	_step(sh3, 60, t)
	var hit_count_lv3 := 0
	for foe in sh_targets:
		if foe.health < foe.max_health: hit_count_lv3 += 1
	t.check(hit_count_lv3 == 3, "soul_harvest Lv3 links exactly 3 enemies (N = level, got %d)" % hit_count_lv3)
	t.check(t.body.health > hp3 and t.body.stamina > st3,
		"soul_harvest Lv3 continuously siphons life and stamina across all 3 links")
	_clear(sh3, t)
	preload("res://tests/skill_effects_checks.gd").exercise(t, victim)
	await preload("res://tests/the_boys_checks.gd").exercise(t)
	await preload("res://tests/raise_dead_checks.gd").exercise(t)
	await preload("res://tests/pyromancer_checks.gd").exercise(t)
	await preload("res://tests/arrow_grapple_checks.gd").exercise(t)
	t.director._mobs.clear()
	t.director._mob_specs.clear()
	for enemy in [victim, gap, far, spirit]: enemy.free()
	t.advance(5.0)
	t.body.combat.target_mask = saved_mask
	t.world.roguelite = null
