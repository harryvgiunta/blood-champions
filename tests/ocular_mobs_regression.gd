extends SceneTree
## Scoped real-physics rehearsal: real ocular controllers, imported rigs,
## WarbandBody guards/armour/statuses, and world collision. No visual callback
## books damage. Simulation hooks are stepped at 60 Hz without wall-clock waits.
const Ocular = preload("res://scripts/ocular_mob.gd")
const Art = preload("res://scripts/ocular_attack.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const Combat = preload("res://scripts/combat.gd")
const STEP := 1.0 / 60.0
var checks := 0
var failures := 0
var field: Node3D
var hero: Body
var receipts: Array[Dictionary] = []

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("OCULAR_FAIL " + message)

func run() -> void:
	for rehearsal in [_gaze, _stare, _melee, _leap, _obstructed_leaps, _interruptions, _replica, _broods, _baby, _damage_modifiers]:
		field = Node3D.new()
		root.add_child(field)
		_box(Vector3(0, -0.5, 0), Vector3(70, 1, 70))
		hero = _body(Vector3(0, 0.02, -6))
		await physics_frame
		await rehearsal.call()
		field.queue_free()
		await process_frame
	print("OCULAR_MOBS_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _body(at: Vector3) -> Body:
	var body := Body.new()
	body.authoritative = true
	body.position = at
	field.add_child(body)
	body.configure(2, "Ocular quarry", at)
	body.slot = 2
	body.set_physics_process(false)
	body.rig.set_sword(1)
	body.rig.set_weapon("sword")
	body.rig.global_basis = Basis(Vector3.UP, PI)
	body.ability.roll_sample = func(): return 1.0
	body.force_update_transform()
	return body

func _box(at: Vector3, size: Vector3) -> StaticBody3D:
	var wall := StaticBody3D.new()
	wall.position = at
	wall.collision_layer = 1
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	collision.shape = box
	wall.add_child(collision)
	field.add_child(wall)
	return wall

func _mob(spec: Dictionary = {}, at := Vector3(0, 0.03, 0)):
	var mob := Ocular.new()
	mob.configure(spec)
	mob.position = at
	mob.safe_center = Vector3(10000, 0, 10000)
	mob.targets = [hero]
	mob.player = hero
	field.add_child(mob)
	mob.set_physics_process(false)
	mob._attack_cooldown = 1000.0
	mob.fire_stage.connect(func(event: Dictionary): receipts.append(event.duplicate(true)))
	for tick in 8: mob._advance_motion(STEP)
	return mob

func _ticks(mob, count: int) -> void:
	# These rehearsals advance many steps inside one engine frame. Flush staged
	# teleports first, or the physics server still sees the quarry at its old post.
	hero.force_update_transform()
	mob.force_update_transform()
	for tick in count:
		if not mob.alive or mob.replica or mob.resting or mob.dormant: continue
		mob._advance_strike(STEP)
		mob._advance_motion(STEP)
		mob._advance_presentation()

func _reset(mob, at: Vector3) -> void:
	mob._cancel_cast()
	mob.state = "CIRCLE"
	mob._state_time = 0.0
	mob._cooldowns.clear()
	mob._airborne = false
	hero.position = at
	hero.force_update_transform()
	mob._move_intent = Vector3.ZERO
	mob._move_speed = 0.0
	mob.velocity = Vector3.ZERO
	mob.position = Vector3(0, 0.03, 0)
	mob.rotation.y = 0.0
	mob.force_update_transform()
	for tick in 8: mob._advance_motion(STEP)
	hero.health = hero.max_health
	hero.afflictions.clear()
	hero.combat.stop_for_action()
	hero.combat.stagger_time = 0.0
	hero.rig.finish_recovery()
	hero.rig.set_shield(false)
	hero.rig.set_weapon("sword")
	hero.rig.global_basis = Basis(Vector3.UP, PI)
	hero.stamina = hero.max_stamina
	hero.velocity = Vector3.ZERO
	receipts.clear()

func _start(mob, action: String) -> bool:
	var started: bool = mob.begin_ocular_attack(action, hero)
	check(started, action + " begins through authority, membership and terrain gates")
	return started

func _gaze() -> void:
	var mob = _mob()
	if not _start(mob, "gaze"): return
	var before := hero.health
	var eye_center: Vector3 = mob.global_position + Vector3(0, 1.3, -0.15)
	check(mob._fx._parts[1].global_position.distance_to(eye_center) > 0.65,
		"the gaze tell glow is outside the real opaque eye rather than buried at root aim")
	_ticks(mob, 42)
	check(hero.health == before and hero.afflictions.corrosion_left == 0.0,
		"gaze tell cannot injure or corrode")
	_ticks(mob, 12)
	check(hero.health < before and hero.afflictions.corrosion > 0.0,
		"the real beam injures and applies actual armour corrosion")
	check(not mob._trails.is_empty(), "gaze projects a burning corridor onto the real floor")
	var direction: Vector3 = mob._heading
	hero.position.x += 3.0
	_ticks(mob, 1)
	check(direction.angle_to(mob._heading) <= 0.85 * STEP + 0.001,
		"tracking has a finite readable angular speed, never an instant snap")
	_ticks(mob, 24)
	check(mob._heading.x > direction.x + 0.05, "the held beam follows a moving quarry")
	# A real wall inserted after the tell clips both line damage and trail.
	var wall := _box(Vector3(0, 1.5, -2.5), Vector3(12, 3, 0.3))
	await physics_frame
	before = hero.health
	_ticks(mob, 25)
	check(hero.health == before, "gaze and ground fire cannot injure through new cover")
	check(mob._beam_end.z > -2.5, "the visual endpoint is the near wall surface")
	var contacts: Array[Dictionary] = []
	for event in receipts:
		if event.cue == "contact": contacts.append(event)
	check(not contacts.is_empty(), "tracking emits renderer receipts")
	if not contacts.is_empty():
		var last: Dictionary = contacts.back()
		var mirror := Art.mirror(field, last, 0.05)
		check(mirror.get_child_count() > 0 and not mirror.is_queued_for_deletion(),
			"a late contact alone reconstructs the clipped beam and terrain trail")
		var health := hero.health
		mirror._process(0.1)
		check(hero.health == health, "renderer-only late join cannot book a hit")
		var beam_pose: Transform3D = mirror._parts[2].global_transform
		var stale := last.duplicate(true)
		stale.revision = int(last.revision) - 1
		stale.target = Vector3(100, 100, 100)
		mirror.apply_receipt(stale, 0.0)
		check(mirror._parts[2].global_transform.is_equal_approx(beam_pose),
			"an out-of-order contact cannot redraw the beam through cover")
		var cancelled := last.duplicate(true)
		cancelled.cue = "cancel"
		mirror.apply_receipt(cancelled, 0.0)
		mirror.apply_receipt(last, 0.0)
		check(mirror.is_queued_for_deletion() and not mirror.visible,
			"terminal cancellation cannot be resurrected by a late contact")
		mirror.free()
	wall.free()
	await physics_frame
	# Corrosion changes a subsequent real armour-reduced wound, not just a HUD timer.
	hero.afflictions.clear()
	hero.rig.set_armor(2)
	hero.health = hero.max_health
	hero.take_damage(10.0, 93, false, false)
	var ordinary := hero.max_health - hero.health
	hero.health = hero.max_health
	hero.apply_hostile_status("corrosion", 4.0, 0.35, 93)
	hero.take_damage(10.0, 93, false, false)
	check(hero.max_health - hero.health > ordinary,
		"corrosion actually weakens equipped armour on the next wound")
	_reset(mob, Vector3(0, 0.02, -6))
	if not _start(mob, "gaze"): return
	_ticks(mob, 60)
	var trail: Dictionary = mob._trails.front()
	_ticks(mob, 86)
	hero.position = Vector3(trail.at)
	before = hero.health
	_ticks(mob, 25)
	check(hero.health < before and mob._action == "", "the extinguished beam leaves a briefly burning physical trail")
	mob.stagger(0.3)
	before = hero.health
	_ticks(mob, 80)
	check(hero.health == before, "interruption extinguishes every residual corridor tick")

func _stare() -> void:
	var mob = _mob()
	var away := _body(Vector3(2, 0.02, -5))
	away.rig.global_basis = Basis.IDENTITY
	var behind := _body(Vector3(0, 0.02, 4))
	behind.rig.global_basis = Basis.IDENTITY
	var covered := _body(Vector3(-3, 0.02, -5))
	mob.targets.append(away)
	mob.targets.append(behind)
	mob.targets.append(covered)
	_box(Vector3(-1.8, 1.5, -3), Vector3(1.2, 3, 0.25))
	await physics_frame
	if not _start(mob, "stare"): return
	_ticks(mob, 44)
	check(is_equal_approx(hero.afflictions.petrify_left, 1.25)
		and is_equal_approx(hero.combat.stagger_time, 1.25),
		"the default stare applies only a brief control lock to the real player")
	_reset(mob, Vector3(0, 0.02, -6))
	mob.stare_seconds = -5.0
	if not _start(mob, "stare"): return
	_ticks(mob, 38)
	check(hero.afflictions.petrify_left == 0.0, "stare waits for its visible release")
	_ticks(mob, 6)
	check(is_equal_approx(hero.afflictions.petrify_left, 0.5) and is_equal_approx(hero.combat.stagger_time, 0.5),
		"a short stare sets the same half-second limit on petrification and movement lock")
	check(away.afflictions.petrify_left == 0.0 and behind.afflictions.petrify_left == 0.0
		and covered.afflictions.petrify_left == 0.0, "looking away, behind the cone and cover each defeat stare")
	_reset(mob, Vector3(0, 0.02, -6))
	mob.stare_seconds = 9.0
	if not _start(mob, "stare"): return
	_ticks(mob, 44)
	check(is_equal_approx(hero.afflictions.petrify_left, 3.0), "stare clamps its maximum to three seconds")
	hero.afflictions.advance(hero, 1.25)
	_ticks(mob, 30)
	check(is_equal_approx(hero.afflictions.petrify_left, 1.75), "a single stare cannot reapply on later phase ticks")

func _melee() -> void:
	var mob = _mob()
	for action in ["skewer", "bite"]:
		_reset(mob, Vector3(0, 0.02, -1.3))
		if not _start(mob, action): continue
		_ticks(mob, 32 if action == "skewer" else 15)
		check(hero.health == hero.max_health, action + " tell has no early damage")
		_ticks(mob, 8)
		var wounded := hero.health
		check(wounded < hero.max_health, action + " injures exactly at visible contact")
		_ticks(mob, 80)
		check(hero.health == wounded, action + " cannot wound twice in one strike")
		if action == "bite":
			check(hero.afflictions.poison_left > 0.0, "a successful bite delivers poison")
			hero.afflictions.advance(hero, 1.0)
			check(hero.health < wounded, "poison actually deals its subsequent damage")
		_reset(mob, Vector3(0, 0.02, -1.3))
		if not _start(mob, action): continue
		var wall := _box(Vector3(0, 1.0, -0.85), Vector3(3, 2, 0.1))
		await physics_frame
		_ticks(mob, 90)
		check(hero.health == hero.max_health and hero.afflictions.poison_left == 0.0,
			action + " cannot strike through cover introduced during the tell")
		wall.free()
		await physics_frame
	# The real receiving body decides parry, full block and weak block. A weak
	# block may chip health but must never count as poisoned open flesh.
	for defense in ["parry", "shield", "weak", "dodge", "immune"]:
		_reset(mob, Vector3(0, 0.02, -1.3))
		if defense in ["parry", "shield", "weak"]:
			hero.rig.set_shield(defense == "shield")
			hero.rig.set_weapon("dagger" if defense == "weak" else "sword")
			hero.set_block(true, Vector3.BACK)
			hero.combat.block_time = 0.0 if defense == "parry" else Combat.PARRY_WINDOW + STEP
		if not _start(mob, "bite"): continue
		if defense == "dodge": hero.position.x += 3.0
		if defense == "immune": hero.god_mode = true
		_ticks(mob, 24)
		check(hero.afflictions.poison_left == 0.0, defense + " prevents bite poison")
		if defense == "weak": check(hero.health < hero.max_health, "real weak guard allows chip damage without poison")
		else: check(hero.health == hero.max_health, defense + " avoids the bite injury")
		if defense == "parry": check(mob.state == "STAGGER", "a real parry interrupts the ocular controller")
		hero.god_mode = false
	for distance in [2.1, 2.48]:
		_reset(mob, Vector3(0, 0.02, -distance))
		if not _start(mob, "skewer"): continue
		_ticks(mob, 42)
		check((hero.health < hero.max_health) == (distance < 2.2),
			"skewer follows the authored tips plus real capsule, not its broad attack-start radius")
	_reset(mob, Vector3(0, 0.02, -2.2))
	if _start(mob, "skewer"):
		hero.position = Vector3(2.4, 0.02, -0.2)
		_ticks(mob, 80)
		check(hero.health == hero.max_health, "sidestepping the committed needle line avoids skewer")
	_reset(mob, Vector3(0, 0.02, -1.3))
	if _start(mob, "bite"):
		hero.position.y += 3.0
		_ticks(mob, 50)
		check(hero.health == hero.max_health, "a bite cannot reach a different floor")

func _leap() -> void:
	var mob = _mob()
	_reset(mob, Vector3(0, 0.02, -12))
	if not _start(mob, "leap"): return
	var locked: Vector3 = mob._locked
	_ticks(mob, 18)
	check(not mob._airborne and mob.position.y < 0.1, "leap compresses on its feet throughout the tell")
	var apex := 0.0
	var paid := false
	for tick in 150:
		_ticks(mob, 1)
		apex = maxf(apex, mob.position.y)
		if mob._airborne: check(hero.health == hero.max_health, "airborne leap cannot pay shock damage")
		if mob._landing_time >= 0.0:
			paid = true
			break
	check(paid and mob.is_on_floor(), "only a real floor contact ends the leap")
	check(apex > 3.0 and apex < 4.1 and absf(mob.position.z) >= 8.0,
		"adult leap physically covers long range with a three-to-four metre apex")
	check(mob.position.distance_to(locked) < 1.0 and hero.health < hero.max_health,
		"landing near the locked quarry produces its one shock wound")
	var health := hero.health
	var guest = _mob({}, Vector3(20, 0.03, 20))
	guest.mark_replica()
	guest.apply_snapshot(mob.snapshot(), 1)
	check(guest._visual._clip == "Ocular_Land", "a late join during landing needs no prior airborne receipt")
	guest._physics_process(STEP)
	check(guest._visual._ocular_elapsed > 0.0 and hero.health == health,
		"replica landing advances its authored clip without replaying shock damage")
	guest.free()
	_ticks(mob, 80)
	check(hero.health == health, "grounded recovery cannot repeat the landing wound")
	_reset(mob, Vector3(0, 0.02, -12))
	if not _start(mob, "leap"): return
	locked = mob._locked
	hero.position.x = 6.0
	_ticks(mob, 170)
	check(hero.health == hero.max_health and mob.position.distance_to(locked) < 1.0,
		"a leap never homes after its fixed dodgeable landing telegraph")

func _obstructed_leaps() -> void:
	var mob = _mob()
	for obstacle in ["wall", "ceiling"]:
		_reset(mob, Vector3(0, 0.02, -12))
		if not _start(mob, "leap"): continue
		var wall := _box(Vector3(0, 3, -4), Vector3(8, 6, 0.3)) if obstacle == "wall" \
			else _box(Vector3(0, 2.5, -4), Vector3(12, 0.3, 14))
		await physics_frame
		var apex := 0.0
		for tick in 170:
			_ticks(mob, 1)
			apex = maxf(apex, mob.position.y)
		check(mob.is_on_floor() and hero.health == hero.max_health,
			obstacle + " shortens flight and does not invent shock at the original aim")
		if obstacle == "wall": check(mob.position.z > -3.3, "swept adult capsule cannot tunnel through a wall")
		else: check(apex < 0.6, "low roof physically stops upward capsule motion")
		wall.free()
		await physics_frame

func _interruptions() -> void:
	var mob = _mob({"egg_sac": true})
	var births: Array = []
	mob.brood_released.connect(func(specs): births.append(specs))
	for action in ["gaze", "stare", "leap", "skewer", "bite"]:
		for interrupt in ["stagger", "rest", "dormant"]:
			_reset(mob, Vector3(0, 0.02, -10 if action == "leap" else (-6 if action in ["gaze", "stare"] else -1.3)))
			if not _start(mob, action): continue
			_ticks(mob, 5)
			match interrupt:
				"stagger": mob.stagger(1.0)
				"rest": mob.rest(true)
				"dormant": mob.mob_sleep()
			# Even an explicitly stepped old phase must not resolve a cancelled action.
			mob._advance_strike(4.0)
			check(hero.health == hero.max_health and hero.afflictions.petrify_left == 0.0
				and mob._action == "", action + " is cancelled by " + interrupt)
			mob.mob_wake()
			mob.set_physics_process(false)
	check(births.is_empty(), "rest, dormancy and stagger never rupture a living sac")
	_reset(mob, Vector3(0, 0.02, -12))
	if _start(mob, "leap"):
		_ticks(mob, 30)
		mob.stagger(1.0)
		_ticks(mob, 150)
		check(mob.is_on_floor() and hero.health == hero.max_health,
			"interrupted airborne leap falls physically but never pays landing shock")
	_reset(mob, Vector3(0, 0.02, -6))
	if _start(mob, "gaze"):
		_ticks(mob, 60)
		mob.take_damage(10000.0, 2)
		var health := hero.health
		mob._advance_strike(5.0)
		check(hero.health == health and mob._trails.is_empty(),
			"lethal interruption removes live gaze and ground damage before defeat")
		check(births.size() == 1, "lethal damage, unlike resting, ruptures the adult sac once")

func _replica() -> void:
	var mob = _mob({"egg_sac": true, "brood_count": 50})
	mob.mark_replica()
	var births: Array = []
	mob.brood_released.connect(func(specs): births.append(specs))
	for action in ["gaze", "stare", "leap", "skewer", "bite"]:
		check(not mob.begin_ocular_attack(action, hero), "replica cannot authorize " + action)
		mob._action = action
		mob._action_time = 0.0
		mob._advance_strike(5.0)
	check(hero.health == hero.max_health and hero.afflictions.petrify_left == 0.0,
		"renderer phase advancement never damages or petrifies")
	mob._enter_dead(false)
	check(births.is_empty(), "replica sac death cannot spawn offspring")
	var unregistered := _body(Vector3(0, 0.02, -1.2))
	var host = _mob()
	check(not host.begin_ocular_attack("bite", unregistered), "a nonmember cannot become an ocular damage target")
	host.targets.append(unregistered)
	unregistered.downed = true
	check(not host.begin_ocular_attack("bite", unregistered), "a downed party member cannot be targeted")
	var birth := {"species": "ocular_spiderling", "launch": Vector3(2, 4, 0), "launch_delay": 0.6}
	var hatch = _mob(birth, Vector3(5, 0.03, 0))
	var copy = _mob(birth, Vector3(10, 0.03, 0))
	copy.mark_replica()
	copy.apply_snapshot(hatch.snapshot(), 1)
	check(not copy.visible and not hatch.visible, "registered delayed newborn stays hidden on host and guest")
	var waiting_pose: Vector3 = copy.position
	copy._physics_process(1.0)
	check(not copy.visible and copy.position.is_equal_approx(waiting_pose),
		"a replica cannot expire a birth timer or integrate an independent launch")
	_ticks(hatch, 40)
	copy.apply_snapshot(hatch.snapshot(), 2)
	check(hatch.visible and copy.visible, "only the host launch snapshot reveals the waiting newborn")
	copy.free()
	hatch.free()
	for interrupt in ["rest", "dormant", "stagger"]:
		var waiting = _mob(birth, Vector3(5, 0.03, 0))
		match interrupt:
			"rest": waiting.rest(true)
			"dormant": waiting.mob_sleep()
			"stagger": waiting.stagger(0.2)
		waiting.mob_wake()
		waiting.set_physics_process(false)
		_ticks(waiting, 90)
		check(waiting.visible and waiting.position.y < 0.1,
			interrupt + " cancels a deferred launch instead of leaving a hidden future jump")
		waiting.free()

func _broods() -> void:
	# Room only a little wider than the adult capsule forces exit reuse instead
	# of silently capping a large brood or spawning through the walls.
	_box(Vector3(-0.9, 1.5, 0), Vector3(0.2, 3, 4))
	_box(Vector3(0.9, 1.5, 0), Vector3(0.2, 3, 4))
	_box(Vector3(0, 1.5, 0.9), Vector3(4, 3, 0.2))
	_box(Vector3(0, 1.5, -0.9), Vector3(4, 3, 0.2))
	await physics_frame
	for count in [20, 50]:
		var mob = _mob({"egg_sac": true, "brood_count": count, "seed": 881})
		var batches: Array = []
		var order: Array[String] = []
		mob.brood_released.connect(func(specs): batches.append(specs); order.append("brood"))
		mob.defeated.connect(func(_body, _gold): order.append("defeated"))
		mob.take_damage(10000.0, 2)
		mob.take_damage(10000.0, 2)
		check(batches.size() == 1 and batches[0].size() == count and order == ["brood", "defeated"],
			"sac releases exactly %d once before superclass defeat" % count)
		if batches.is_empty(): continue
		var seeds := {}
		var last_delay := 0.0
		for spec: Dictionary in batches[0]:
			var query := PhysicsShapeQueryParameters3D.new()
			var shape := CapsuleShape3D.new()
			shape.radius = Ocular.BABY_RADIUS
			shape.height = Ocular.BABY_HEIGHT
			query.shape = shape
			query.collision_mask = 1
			query.transform = Transform3D(Basis.IDENTITY, Vector3(spec.at) + Vector3.UP * shape.height * 0.5)
			check(field.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty(),
				"every newborn start has real capsule clearance")
			check(absf(spec.at.x) < 0.8 and absf(spec.at.z) < 0.8,
				"newborn exits remain inside the mother's sealed room")
			check(spec.species == "ocular_spiderling" and not spec.egg_sac and spec.launch.y > 0.0,
				"offspring spec describes an independent nonrecursive physical baby")
			seeds[spec.seed] = true
			last_delay = maxf(last_delay, float(spec.launch_delay))
		check(seeds.size() == count, "brood seeds distinguish every real newborn")
		if count == 50: check(last_delay > 0.0, "confined fifty-brood uses finite staggered exit arcs")
		var baby = _mob(batches[0].back(), batches[0].back().at)
		_ticks(baby, 220)
		check(baby.is_on_floor() and baby.position.y >= -0.03 and absf(baby.position.x) < 0.8,
			"a delayed newborn sweeps its launch and settles without tunnelling or losing the floor")
		baby.free()
		mob.free()
	for spec in [{}, {"species": "ocular_spiderling", "egg_sac": true}]:
		var mob = _mob(spec)
		var births: Array = []
		mob.brood_released.connect(func(rows): births.append(rows))
		mob.take_damage(10000.0, 2)
		check(births.is_empty(), "ordinary adults and all spiderlings never birth recursively")
		mob.free()

func _baby() -> void:
	var mob = _mob({"species": "ocular_spiderling", "seed": 7})
	_reset(mob, Vector3(0, 0.02, -3.5))
	check(mob.scale.is_equal_approx(Vector3.ONE) and mob._collision.shape.radius < 0.2,
		"baby has an explicitly small collider and unscaled CharacterBody root")
	for action in ["gaze", "stare", "skewer"]:
		check(not mob.begin_ocular_attack(action, hero), "baby cannot spam adult " + action)
	if _start(mob, "leap"):
		var apex := 0.0
		for tick in 100:
			_ticks(mob, 1)
			apex = maxf(apex, mob.position.y)
		check(apex > 0.7 and apex < 1.4 and mob.is_on_floor() and hero.health == hero.max_health,
			"baby makes a short physical agile jump without adult landing damage")
	_reset(mob, Vector3(0, 0.02, -0.8))
	if _start(mob, "bite"):
		_ticks(mob, 24)
		check(hero.health < hero.max_health and hero.max_health - hero.health <= 3.1
			and hero.afflictions.poison_left > 0.0, "baby has a genuinely light successful poison bite")

func _damage_modifiers() -> void:
	var mob = _mob()
	var authored := float(Ocular.OCULAR_PROFILES.ocular_spider.damage)
	var ticks := {"bite": 24, "skewer": 42, "gaze": 54, "leap": 130}
	var distances := {"bite": 1.3, "skewer": 1.3, "gaze": 6.0, "leap": 12.0}
	for action in ["bite", "skewer", "gaze", "leap"]:
		var losses: Array[float] = []
		var residue: Array[float] = []
		for factor in [1.0, 2.0]:
			_reset(mob, Vector3(0, 0.02, -float(distances[action])))
			mob.profile.damage = authored * factor
			if not _start(mob, action): return
			_ticks(mob, int(ticks[action]))
			losses.append(hero.max_health - hero.health)
			if action == "bite":
				var before := hero.health
				hero.afflictions.advance(hero, 1.0)
				residue.append(before - hero.health)
			elif action == "gaze":
				_ticks(mob, 100)
				check(not mob._trails.is_empty(), "modifier rehearsal retains a real burning strip")
				if mob._trails.is_empty(): return
				hero.position = Vector3(mob._trails.front().at)
				var before := hero.health
				_ticks(mob, 25)
				residue.append(before - hero.health)
		check(losses[0] > 0.0 and is_equal_approx(losses[1], losses[0] * 2.0),
			action + " pays the director's enemy-damage modifier through actual health loss")
		if not residue.is_empty():
			check(residue[0] > 0.0 and is_equal_approx(residue[1], residue[0] * 2.0),
				action + " residual poison/ground damage respects the same enemy-damage modifier")
	_reset(mob, Vector3(0, 0.02, -6))
	if not _start(mob, "gaze"): return
	_box(Vector3(0, 1.5, -0.73), Vector3(3, 3, 0.1))
	await physics_frame
	_ticks(mob, 60)
	check(hero.health == hero.max_health and mob._eye_muzzle().z > -0.68,
		"cover between chest and protruding pupil clips the muzzle and prevents a beam through the wall")
