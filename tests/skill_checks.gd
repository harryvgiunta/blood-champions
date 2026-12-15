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

static func _step(casts: Array[Cast], frames: int) -> void:
	for frame in frames:
		for cast in casts:
			if not cast.is_queued_for_deletion(): cast._physics_process(1.0 / 60.0)

static func _clear(casts: Array[Cast]) -> void:
	for cast in casts: cast.free()

static func exercise(t) -> void:
	t.world.roguelite = t.director
	t.director._floor_serial = 10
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
			_step(casts, 88)
			t.near(victim.health, before, "Meteor's warning is harmless")
		_step(casts, 128)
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
		_clear(casts)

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
	preload("res://tests/skill_effects_checks.gd").exercise(t, victim)
	await preload("res://tests/the_boys_checks.gd").exercise(t)
	await preload("res://tests/pyromancer_checks.gd").exercise(t)
	await preload("res://tests/arrow_grapple_checks.gd").exercise(t)
	t.director._mobs.clear()
	t.director._mob_specs.clear()
	for enemy in [victim, gap, far, spirit]: enemy.free()
	t.advance(5.0)
	t.world.roguelite = null
