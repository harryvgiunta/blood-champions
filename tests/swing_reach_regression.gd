extends SceneTree
## Standard cuts sweep the front from the loaded side without depending on target
## height or needle-thin blade contact, and one swing strikes only as many bodies
## as its weapon allows: one for a one-hander or a dagger, two for a two-hander.
## Precision attacks have separate blade regressions.
const Actor = preload("res://scripts/warband/warband_body.gd")
const Mob = preload("res://scripts/devil_mob.gd")
const Combat = preload("res://scripts/combat.gd")
const Stamina = preload("res://scripts/stamina.gd")
const State = preload("res://scripts/player_state.gd")
const LagCompensation = preload("res://scripts/lag_compensation.gd")
const BloodSpawn = preload("res://scripts/roguelite/blood_spawn.gd")
const STEP := 1.0 / 240.0
const START_HEALTH := 500.0
var failures := 0
var checks := 0
var world: Node3D
var attacker
var targets: Array = []

func _initialize() -> void:
	call_deferred("run")

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)

func fighter(index: int, at: Vector3):
	var actor := Actor.new()
	actor.slot = index
	actor.authoritative = true
	world.add_child(actor)
	actor.configure(index+1,"Cleave",at)
	actor.ability.roll_sample = func(): return 1.0
	actor.rig.set_physics_process(false)
	actor.combat.set_motion(Vector3.ZERO,false,true)
	return actor

func target_at(offset: Vector3):
	var enemy := Mob.new()
	enemy.mob_id = "hell_goat"
	enemy.position = attacker.global_position+offset
	world.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.max_health = START_HEALTH
	enemy.health = START_HEALTH
	targets.append(enemy)
	return enemy

func target_on_arc(distance: float, angle: float):
	var radians := deg_to_rad(angle)
	return target_at(Vector3(sin(radians),0,-cos(radians))*distance)

func step(delta: float) -> void:
	attacker.rig.advance_animation(delta)
	attacker.combat.advance(delta)

func advance(seconds: float) -> void:
	var remaining := seconds
	while remaining > 0.000001:
		var delta := minf(STEP,remaining)
		step(delta)
		remaining -= delta

func reset_swing() -> void:
	attacker.combat.abort_melee_to_neutral()
	attacker.refill_stamina()
	attacker.combat.stagger_time = 0.0
	attacker.rig.set_hit_react(0.0)
	attacker.combat.set_aim(attacker.global_position+Vector3(0,1.2,-20))
	for enemy in targets:
		enemy.health = START_HEALTH

func clear_targets() -> void:
	for enemy in targets:
		enemy.queue_free()
	targets.clear()
	await process_frame
	await physics_frame

func settle() -> void:
	await physics_frame
	await physics_frame

## How many of `bodies` the last swing struck.
func struck(bodies: Array) -> int:
	var count := 0
	for enemy in bodies:
		if enemy.health < START_HEALTH:
			count += 1
	return count

func rewind_targets(bodies: Array) -> void:
	var history := LagCompensation.new()
	history.record(1,bodies)
	attacker.combat.lag_rewind = history
	attacker.combat.lag_tick = 2
	attacker.combat.lag_ticks = 1
	for index in bodies.size():
		bodies[index].global_position = attacker.global_position+Vector3(0,0,-30.0-index*3.0)
	await settle()

## Both the local and guest swing must hit the part of the hurtbox that enters
## the arc, even when its centre is behind the flank or the body has an offset.
func check_swept_shapes() -> void:
	var body = target_at(Vector3.ZERO)
	var hurtbox: CollisionShape3D = body._collision
	var rest := hurtbox.position
	var origin: Vector3 = attacker.global_position
	for side in [-1.0, 1.0]:
		var variant := "diagonal_left" if side < 0 else "diagonal_right"
		for rewound in [false, true]:
			for sample in [
				[Vector3(side*1.3,0,0.2), Vector3.ZERO, true], # capsule crosses the flank
				[Vector3(side*1.3,0,0.6), Vector3.ZERO, false], # all of it behind
				[Vector3(0,0,1.0), Vector3(0,0,-2.2), true], # only the collider is in front
				[Vector3(0,0,-1.0), Vector3(0,0,2.2), false], # only the root is in front
			]:
				body.global_position = origin + sample[0]
				hurtbox.position = rest + sample[1]
				if rewound:
					await rewind_targets([body])
				else:
					attacker.combat.lag_ticks = 0
					await settle()
				reset_swing()
				attacker.combat.begin_melee("right", variant)
				step(1.0)
				check(is_equal_approx(body.health, START_HEALTH - (30.0 if sample[2] else 0.0)),
					"%s rewind=%s: damage follows hurtbox at %s + %s" % [variant, rewound, sample[0], sample[1]])
	# Stepping into the arc after the guest's frame cannot spend the swing.
	hurtbox.position = rest
	body.global_position = origin + Vector3.BACK * 2.0
	await rewind_targets([body])
	body.global_position = origin + Vector3.FORWARD
	await settle()
	reset_swing()
	attacker.combat.begin_melee("right", "diagonal_right")
	step(1.0)
	check(body.health == START_HEALTH, "A guest does not hit a body that only entered the arc on the host")
	attacker.combat.lag_ticks = 0
	attacker.combat.lag_rewind = null
	await clear_targets()

func check_rewound_cleaves() -> void:
	# The first emitted sample already advanced the curve. Rewind must retain
	# the loaded flank between the previous cut boundary and that first sample.
	for variant in ["diagonal_right","diagonal_left"]:
		var flank = target_on_arc(1.0,78.0 if variant == "diagonal_right" else -78.0)
		await rewind_targets([flank])
		for coarse in [false,true]:
			reset_swing()
			check(attacker.combat.begin_melee("right",variant),"A guest starts its diagonal")
			if coarse:
				step(1.0)
			else:
				advance(1.0)
			check(is_equal_approx(flank.health,START_HEALTH-30.0),
				"%s coarse=%s reaches the rewound loaded flank exactly once" % [variant,coarse])
		reset_swing()
		attacker.combat.damage_enabled = false
		attacker.combat.begin_melee("right",variant)
		step(1.0)
		check(flank.health == START_HEALTH,"A replica cannot spend a rewound cleave")
		attacker.combat.damage_enabled = true
		await clear_targets()

	# Same angular bucket: history must compete with live contacts by range,
	# rather than spending the one-body cap only after the present world.
	var historical = target_on_arc(0.7,65)
	var present = target_on_arc(1.5,65)
	await rewind_targets([historical])
	reset_swing()
	attacker.combat.begin_melee("right","diagonal_right")
	step(1.0)
	check(historical.health == START_HEALTH-30.0 and present.health == START_HEALTH,
		"The nearest crossed body wins a shared present/rewound one-hand cap")
	await clear_targets()

	attacker.rig.set_sword(2)
	var near = target_on_arc(0.7,65)
	var next = target_on_arc(1.4,65)
	var later = target_on_arc(1.0,-65)
	await rewind_targets([later,next,near])
	reset_swing()
	attacker.combat.begin_melee("right","diagonal_right")
	step(1.2)
	check(near.health == START_HEALTH-50.0 and next.health == START_HEALTH-50.0
		and later.health == START_HEALTH,
		"Rewound two-hand cuts use sweep order and nearest-first, not history insertion order")
	await clear_targets()

	# The history also contains allies and bodies on other floors. None may
	# consume a cap or be hit just because its horizontal bearing is in front.
	attacker.rig.set_sword(0)
	var ally = target_on_arc(0.7,70)
	ally.collision_layer = 4
	var above = target_at(Vector3(0,4,-0.7))
	var below = target_at(Vector3(0,-4,-0.7))
	var far = target_on_arc(4.0,0)
	var rear = target_at(Vector3(0,0,1.0))
	var covered = target_on_arc(1.4,0)
	var open = target_on_arc(1.0,-65)
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.4,3.0,0.02)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	wall.add_child(collider)
	world.add_child(wall)
	wall.global_position = attacker.global_position+Vector3(0,1.0,-0.8)
	await rewind_targets([ally,above,below,far,rear,covered,open])
	reset_swing()
	attacker.combat.begin_melee("right","diagonal_right")
	step(1.0)
	check(open.health == START_HEALTH-30.0 and struck(targets) == 1,
		"Rewind preserves target layers, vertical band, reach, facing and per-target world cover")
	wall.free()
	await clear_targets()

	# A held guard aborts the contacting hand. Clearing its victim dictionary
	# must not let the same rewind query resume into a second body afterwards.
	attacker.combat.target_mask = 2|4
	attacker.rig.apply_loadout(State.build_loadout("sword_short","",{}))
	var defender = fighter(1,attacker.global_position+Vector3(0,0,-0.8))
	defender.rig.set_weapon("sword")
	defender.rig.set_sword(0)
	defender.stamina = Stamina.MAX
	defender.combat.start_block(Vector3.BACK)
	defender.combat.advance(Combat.PARRY_WINDOW+0.1)
	var behind = target_on_arc(1.5,0)
	await rewind_targets([defender,behind])
	reset_swing()
	check(not attacker.combat.begin_melee("left","diagonal_left"),"The guest has no off-hand attack")
	check(attacker.combat.begin_melee("right","diagonal_right"),"The guest starts its main-hand cut")
	step(attacker.rig._melee_window("right").y)
	check(defender.health == 100.0 and defender.stamina == Stamina.MAX-Combat.BLOCK_STAMINA
		and behind.health == START_HEALTH,"A rewound guard stops the cut before the next body")
	check(not attacker.rig.is_melee(), "A blocked rewound cut ends before the second victim")
	defender.free()
	await clear_targets()
	attacker.combat.lag_ticks = 0
	attacker.combat.lag_rewind = null
	attacker.combat.target_mask = 2
	reset_swing()

func staff_blob(offset: Vector3, hatchling: bool):
	var unit := BloodSpawn.new()
	unit.configure({"form": 0, "hatchling": hatchling, "seed": 53}, 1.0, 1.0, 1.0)
	unit.position = attacker.global_position + offset
	world.add_child(unit)
	unit.set_physics_process(false)
	unit.max_health = START_HEALTH
	unit.health = START_HEALTH
	targets.append(unit)
	return unit

func check_staff_low_targets() -> void:
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(8.0, 0.2, 8.0)
	floor_shape.shape = box
	floor_body.add_child(floor_shape)
	floor_body.position = attacker.global_position - Vector3.UP * 0.1
	world.add_child(floor_body)
	for item: String in ["staff_fire", "staff_bone"]:
		attacker.rig.apply_loadout(State.build_loadout(item, "", {}))
		var damage: float = attacker.rig.melee_damage("right")
		for hatchling: bool in [false, true]:
			for distance in [0.55, 1.2]:
				var unit = staff_blob(Vector3.FORWARD * distance, hatchling)
				await settle()
				unit.velocity = Vector3.DOWN
				unit.move_and_slide()
				check(unit.is_on_floor(), item + ": low target stands on real elevated floor")
				for variant: String in ["diagonal_right", "diagonal_left"]:
					reset_swing() # Keep level aim: the player need not aim into the floor.
					var serial: int = unit._hit_serial
					check(attacker.combat.begin_melee("right", variant), item + ": admit low-target " + variant)
					advance(attacker.rig.melee_seconds("right") + STEP)
					check(is_equal_approx(unit.health, START_HEALTH - damage) and unit._hit_serial == serial + 1,
						"%s %s: normal=%s distance=%.2f blob takes one physical blow" % [item, variant, not hatchling, distance])
				await clear_targets()
		# Historical floor-level cylinders use the same sector as live ones.
		for variant: String in ["diagonal_right", "diagonal_left"]:
			var unit = staff_blob(Vector3.FORWARD * 1.2, true)
			await settle()
			await rewind_targets([unit])
			reset_swing()
			check(attacker.combat.begin_melee("right", variant), item + ": admit rewound low cut")
			advance(attacker.rig.melee_seconds("right") + STEP)
			check(is_equal_approx(unit.health, START_HEALTH - damage) and unit._hit_serial == 1,
				item + ": guest's recorded hatchling receives one blow after moving away")
			attacker.combat.lag_ticks = 0
			attacker.combat.lag_rewind = null
			await clear_targets()
		for offset: Vector3 in [Vector3(0, 0, 1.2), Vector3(0, 0, -3.0), Vector3(0, 3.0, -1.2), Vector3(0, -3.0, -1.2)]:
			staff_blob(offset, true)
		await settle()
		for variant: String in ["diagonal_right", "diagonal_left"]:
			reset_swing()
			attacker.combat.begin_melee("right", variant)
			advance(attacker.rig.melee_seconds("right") + STEP)
			check(struck(targets) == 0, item + ": low-target coverage cannot hit behind, beyond reach or another floor")
		await clear_targets()
		for x in [-0.55, 0.0, 0.55]: staff_blob(Vector3(x, 0, -1.15), true)
		await settle()
		for variant: String in ["diagonal_right", "diagonal_left"]:
			reset_swing()
			attacker.combat.begin_melee("right", variant)
			advance(attacker.rig.melee_seconds("right") + STEP)
			check(struck(targets) == Combat.TWO_HAND_MAX_VICTIMS, item + ": low crowd keeps the two-handed victim cap")
		await clear_targets()
		var wall := StaticBody3D.new()
		var wall_shape := CollisionShape3D.new()
		var panel := BoxShape3D.new()
		panel.size = Vector3(2.4, 2.5, 0.12)
		wall_shape.shape = panel
		wall.add_child(wall_shape)
		wall.position = attacker.global_position + Vector3(0, 1.25, -0.65)
		world.add_child(wall)
		var hidden = staff_blob(Vector3.FORWARD * 1.25, true)
		await settle()
		for variant: String in ["diagonal_right", "diagonal_left"]:
			reset_swing()
			attacker.combat.begin_melee("right", variant)
			advance(attacker.rig.melee_seconds("right") + STEP)
			check(hidden.health == START_HEALTH and hidden._hit_serial == 0, item + ": scenery still shields a floor blob")
		wall.free()
		await clear_targets()
	floor_body.free()
	attacker.rig.apply_loadout(State.build_loadout("sword_short", "", {}))
	reset_swing()

func run() -> void:
	world = Node3D.new()
	root.add_child(world)
	# Elevated world origin catches absolute-world-height cut and hit bands.
	attacker = fighter(0,Vector3(0,6,0))
	attacker.combat.target_mask = 2
	attacker.rig.set_sword(0)
	attacker.rig.set_weapon("sword")
	await check_swept_shapes()
	await check_rewound_cleaves()
	if OS.get_cmdline_user_args().has("--cleave-rewind-only"):
		world.queue_free()
		await process_frame
		print("CLEAVE_REWIND_REGRESSION checks=",checks," failures=",failures)
		quit(0 if failures == 0 else 1)
		return
	await check_staff_low_targets()
	var offsets: Array[Vector3] = []
	for distance in [0.65,1.15,1.75]:
		for angle in [-65.0,0.0,65.0]:
			var radians := deg_to_rad(angle)
			offsets.append(Vector3(sin(radians),0,-cos(radians))*distance)
	offsets.append(Vector3(0,0,-0.25))
	offsets.append(Vector3(0.6,0,-1.0))

	# Every frontal place a cut covers - point-blank, both flanks, the far edge of
	# the reach - is reached by both diagonals, one body at a time.
	var solo = target_at(offsets[0])
	for offset in offsets:
		solo.position = attacker.global_position+offset
		await settle()
		for variant in ["diagonal_right","diagonal_left"]:
			reset_swing()
			attacker.combat.begin_melee("right",variant)
			step(1.0)
			check(is_equal_approx(solo.health,START_HEALTH-30.0),
				"%s hits a lone frontal target exactly once at %s" % [variant,offset])
	await clear_targets()

	var crowd: Array = []
	for offset in offsets:
		crowd.append(target_at(offset))
	var rear = target_at(Vector3(0,0,1.0))
	var far = target_at(Vector3(0,0,-2.30))
	var above = target_at(Vector3(0,3.0,-1.0))
	var below = target_at(Vector3(0,-3.0,-1.0))
	await settle()
	# A one-handed cut strikes one body of a crowd: the first it crosses, from the
	# side the diagonal was loaded on - the nearest body on that flank's line -
	# however coarse the frame that carried the sweep.
	for variant in ["diagonal_right","diagonal_left"]:
		var first = crowd[2] if variant == "diagonal_right" else crowd[0]
		var last = crowd[0] if variant == "diagonal_right" else crowd[2]
		for coarse in [false,true]:
			reset_swing()
			check(attacker.combat.begin_melee("right",variant),"A ready sword starts either diagonal direction")
			if coarse:
				step(1.0)
			else:
				var window: Vector2 = attacker.rig._melee_window("right")
				advance(window.x*0.8)
				for enemy in crowd:
					check(enemy.health == START_HEALTH,"Diagonal windup cannot damage a future target")
				var early_time := window.x+(window.y-window.x)*0.15
				advance(early_time-window.x*0.8)
				check(first.health == START_HEALTH-30.0 and last.health == START_HEALTH,
					"Contact travels from the loaded side instead of hitting the whole sector at once")
				advance(1.0-early_time)
			check(is_equal_approx(first.health,START_HEALTH-30.0),
				"%s coarse=%s strikes the loaded flank's nearest body exactly once" % [variant,coarse])
			check(struck(crowd) == 1,
				"%s coarse=%s: a one-hander strikes one body of the crowd, got %d" % [variant,coarse,struck(crowd)])
			check(rear.health == START_HEALTH,"A diagonal does not damage a target behind the attacker")
			check(far.health == START_HEALTH,"Shortsword reach ends before a 2.3 m target")
			check(above.health == START_HEALTH and below.health == START_HEALTH,"A frontal cut cannot hit another floor")
			# A second swing may hit the same body, but the prior recovery may not.
			advance(0.3)
			check(first.health == START_HEALTH-30.0,"Finished recovery cannot repeat a hit")
			check(attacker.combat.begin_melee("right",variant),"Recovery permits a fresh cut")
			step(1.0)
			check(first.health == START_HEALTH-60.0,"A new cut clears the per-swing victim set")

	# Camera aiming checks projectile lanes against actors as well as scenery.
	# That query must never make the next melee sight check reject its victim: a
	# greatsword spends its two bodies on the flank's line, the second standing
	# right behind the first.
	attacker.rig.set_sword(2)
	reset_swing()
	attacker.combat.set_camera_ray(attacker.global_position+Vector3(0,1.2,4),Vector3.FORWARD)
	attacker.combat.begin_melee("right","diagonal_right")
	step(1.2)
	check(crowd[2].health == START_HEALTH-50.0 and crowd[5].health == START_HEALTH-50.0
		and struck(crowd) == 2,
		"Camera aiming cannot turn a cleave victim or nearby fighter into world cover")
	attacker.rig.set_sword(0)

	reset_swing()
	attacker.combat.begin_melee("right","diagonal_right")
	advance(attacker.rig._melee_window("right").x*0.5)
	attacker.combat.stop()
	advance(1.0)
	for enemy in crowd:
		check(enemy.health == START_HEALTH,"Canceling windup prevents all crowd damage")
	reset_swing()
	attacker.combat.damage_enabled = false
	attacker.combat.begin_melee("right","diagonal_right")
	step(1.0)
	check(struck(crowd) == 0,"A replica never applies cleave damage")
	attacker.combat.damage_enabled = true
	reset_swing()
	attacker.combat.begin_melee("right","diagonal_right")
	advance(attacker.rig._melee_window("right").x*0.5)
	attacker.rig.set_weapon("bow")
	advance(1.0)
	check(struck(crowd) == 0,"Changing equipment cancels later cleave contacts")
	attacker.rig.set_weapon("sword")
	await clear_targets()

	# Reach grows with weapon size, including both off-centre flanks, and the
	# weapon decides how many of the bodies it reaches it strikes: the arming
	# sword the first of them, the greatsword the first two.
	var middle: Array = []
	var outer: Array = []
	# A cut meets the capsule surface, not its centre. Measure stable surface
	# distances between the three weapons' 1.8 / 2.1 / 2.5 m reaches.
	var target_radius := float(Mob.PROFILES.hell_goat.radius)
	for angle in [-60.0,0.0,60.0]:
		middle.append(target_on_arc(target_radius + 1.95,angle))
		outer.append(target_on_arc(target_radius + 2.30,angle))
	await settle()
	for size in 3:
		attacker.rig.set_sword(size)
		for variant in ["diagonal_right","diagonal_left"]:
			reset_swing()
			attacker.combat.begin_melee("right",variant)
			step(1.2)
			var flank := 2 if variant == "diagonal_right" else 0
			check((middle[flank].health < START_HEALTH) == (size >= 1),"Only arming/greatsword reach a body 1.95 m from the blade's origin")
			check((outer[flank].health < START_HEALTH) == (size == 2),"Only the greatsword reaches the outer body at 2.30 m")
			check(struck(middle)+struck(outer) == [0,1,2][size],
				"Sword %d %s strikes %d of the ringed bodies, got %d"
				% [size,variant,[0,1,2][size],struck(middle)+struck(outer)])
	await clear_targets()

	# Staff swings pay physical contact; explicit casts never add a shaft hit.
	var staff_near = target_on_arc(1.0,0)
	await settle()
	for id in ["staff_fire", "staff_bone"]:
		attacker.rig.apply_loadout(State.build_loadout(id, "", {}))
		reset_swing()
		for variant in ["diagonal_right", "diagonal_left", "overhead"]:
			reset_swing()
			check(attacker.combat.begin_melee("right", variant), "%s admits its physical %s" % [id, variant])
			advance(attacker.rig.melee_seconds("right") + STEP)
			check(staff_near.health < START_HEALTH, "%s %s damages the nearby body with the shaft" % [id, variant])
		reset_swing()
		check(not attacker.combat.begin_melee("right","stab"), "%s rejects a physical thrust" % id)
		check(attacker.combat.begin_staff() and attacker.ability.active, "%s starts its spell" % id)
		check(not attacker.combat.begin_staff(), "A second press cannot restart an active cast")
		var replica := Actor.new()
		world.add_child(replica)
		replica.authoritative = false
		replica.apply_snapshot(attacker.snapshot())
		check(replica.rig.staff_active and replica.rig.staff_index == attacker.rig.staff_index
			and not replica.combat.begin_staff(), "The replica shows the equipped staff but cannot cast")
		replica.free()
		var duration: float = attacker.ability.duration / attacker.ability.playback_rate
		attacker.ability.advance_with_lift(duration + STEP)
		step(duration + STEP)
		check(not attacker.rig.is_melee() and staff_near.health == START_HEALTH,
			"%s casting cannot also land a shaft contact" % id)
	attacker.rig.set_staff(0,false)
	await clear_targets()

	# The dagger's reach first, alone, so no nearer body can spend its one strike.
	attacker.rig.set_weapon("dagger")
	var dagger_far = target_on_arc(1.9,0)
	await settle()
	for variant in ["diagonal_right","diagonal_left"]:
		reset_swing()
		attacker.combat.begin_melee("right",variant)
		step(0.7)
		check(dagger_far.health == START_HEALTH,"Dagger cleaves remain shorter than sword cleaves")
	var dagger_front: Array = []
	for angle in [-60.0,0.0,60.0]:
		dagger_front.append(target_on_arc(1.2,angle))
	await settle()
	for variant in ["diagonal_right","diagonal_left"]:
		reset_swing()
		attacker.combat.begin_melee("right",variant)
		step(0.7)
		var loaded = dagger_front[2] if variant == "diagonal_right" else dagger_front[0]
		check(loaded.health == START_HEALTH-14.0 and struck(dagger_front) == 1,
			"A dagger slice strikes one body of the close frontal arc, the loaded flank's, once")
	await clear_targets()

	# Scenery occludes each body, not the cut: a wall in the middle lane shields
	# the body behind it and nothing else, so a greatsword's two strikes land on
	# both open flanks.
	attacker.rig.set_sword(2)
	attacker.rig.set_weapon("sword")
	var covered = target_on_arc(1.4,0)
	var open_left = target_on_arc(1.4,-65)
	var open_right = target_on_arc(1.4,65)
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.5,3.0,0.02)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	wall.add_child(collision)
	world.add_child(wall)
	wall.position = attacker.position+Vector3(0,1.0,-0.8)
	await settle()
	for variant in ["diagonal_right","diagonal_left"]:
		reset_swing()
		attacker.combat.begin_melee("right",variant)
		step(1.2)
		check(covered.health == START_HEALTH,"Thin world geometry occludes the target behind it")
		check(open_left.health == START_HEALTH-50.0 and open_right.health == START_HEALTH-50.0,
			"A wall in one lane does not swallow either open flank of the cleave")
	wall.queue_free()
	await clear_targets()

	# A dense crowd - more than the old blade query's 32 contacts - loses exactly
	# what the weapon allows, from the loaded flank, and no body twice: a
	# shortsword or a club one body, a greatsword or a heavy branch two.
	for index in 40:
		target_on_arc(0.8+0.1*(index%4),-65.0+130.0*index/39.0)
	await settle()
	for kit in [{"sword":0, "cap":1}, {"sword":3, "cap":1}, {"sword":2, "cap":2},
			{"sword":4, "cap":2}]:
		attacker.rig.set_sword(int(kit["sword"]))
		reset_swing()
		check(attacker.combat.begin_melee("right","diagonal_right"),"%s starts a diagonal" % str(kit))
		step(1.2)
		var blow: float = START_HEALTH-float(targets[39].health)
		var single := blow > 0.0
		for enemy in targets:
			if enemy.health < START_HEALTH and not is_equal_approx(enemy.health,START_HEALTH-blow):
				single = false
		check(struck(targets) == int(kit["cap"]) and single,
			"%s strikes exactly %d bodies of a dense crowd from the loaded flank, once each (got %d)"
			% [str(kit),int(kit["cap"]),struck(targets)])
	attacker.rig.set_sword(0)
	await clear_targets()

	# An item skill is an attack too: one activation strikes at most ten bodies,
	# the nearest first - however many beats its ring takes, and a blast as well.
	var ring: Array = []
	for index in 14:
		ring.append(target_on_arc(1.0+0.1*index,360.0*index/14.0))
	await settle()
	reset_swing()
	var shared: Dictionary = {}
	var ringed: int = attacker.combat.ability_strike(2.9,360.0,20.0,0.0,true,false,shared)
	ringed += attacker.combat.ability_strike(2.9,360.0,20.0,0.0,true,false,shared)
	check(ringed == Combat.ABILITY_MAX_VICTIMS and struck(ring) == Combat.ABILITY_MAX_VICTIMS,
		"A whirlwind's beats strike at most ten bodies between them (%d)" % struck(ring))
	var nearest := true
	for index in ring.size():
		if (ring[index].health < START_HEALTH) != (index < Combat.ABILITY_MAX_VICTIMS):
			nearest = false
	check(nearest,"The ten bodies a ring strikes are the nearest ten")
	reset_swing()
	var blasted: int = attacker.combat.ability_blast(attacker.global_position+Vector3.UP*0.95,2.9,20.0)
	check(blasted == Combat.ABILITY_MAX_VICTIMS and struck(ring) == Combat.ABILITY_MAX_VICTIMS,
		"One blast strikes at most ten bodies (%d)" % struck(ring))
	await clear_targets()

	# A guard pressed in the middle of a cut takes the hands: the cut ends there and
	# the blows it was still owed are never delivered. A press that was ignored until
	# the swing finished is the one that let a crowd walk in behind it.
	attacker.rig.set_weapon("sword")
	attacker.rig.set_sword(0)
	attacker.rig.set_staff(0,false)
	var cancelled = target_at(Vector3(0,0,-1.4))
	await settle()
	reset_swing()
	check(attacker.combat.begin_melee("right","diagonal_right"),"A cut starts")
	advance(attacker.rig._melee_window("right").x*0.6)
	attacker.stamina = Stamina.MAX
	attacker.set_block(true,Vector3.BACK)
	check(attacker.combat.blocking,"A guard press takes the hands mid-cut")
	check(not attacker.rig.is_melee(),"and the cut is over")
	advance(1.2)
	check(cancelled.health == START_HEALTH,"The interrupted cut delivers nothing")
	attacker.set_block(false,Vector3.ZERO)
	await clear_targets()

	attacker.combat.target_mask = 4
	var defender = fighter(1,attacker.position+Vector3(0,0,-1.2))
	defender.rig.set_sword(0)
	defender.rig.set_weapon("sword")
	await settle()
	attacker.rig.set_sword(0)
	reset_swing()
	defender.stamina = Stamina.MAX
	defender.combat.start_block(Vector3.BACK)
	defender.combat.advance(0.4)
	attacker.combat.begin_melee("right","diagonal_right")
	advance(1.0)
	check(defender.health == 100.0 and defender.stamina == Stamina.MAX-Combat.BLOCK_STAMINA,
		"A diagonal cleave honors a raised guard and spends stamina once")
	# The guard is held, not spent. A crowd is stood off by the blade the player is
	# holding, and each blow it stops is charged to the pool instead: an arm that
	# came down between blows was what made a crowd lethal.
	check(defender.combat.blocking,"A landed block leaves the guard up")
	for blow in 3:
		reset_swing()
		attacker.combat.begin_melee("right","diagonal_right" if blow%2==0 else "diagonal_left")
		advance(1.0)
		check(defender.health == 100.0 and defender.combat.blocking,
			"The held guard stops the crowd's next blow too (%d landed)" % (blow+2))
		check(is_equal_approx(defender.stamina,Stamina.MAX-Combat.BLOCK_STAMINA*(2.0+blow)),
			"and every stopped blow is charged to the pool (%.1f)"
				% (Stamina.MAX-defender.stamina))
	# A shield used to be the exception to all of this and is now the same rule for
	# less: the board holds and pays its own cheaper price.
	defender.rig.set_shield(true)
	check(defender.rig.shield_equipped,"The defender takes a shield for the block test")
	defender.stamina = Stamina.MAX
	defender.combat.stop_block()
	defender.combat.start_block(Vector3.BACK)
	reset_swing()
	attacker.combat.begin_melee("right","diagonal_right")
	advance(1.0)
	check(defender.health == 100.0 and defender.combat.blocking
			and is_equal_approx(defender.stamina,Stamina.MAX-Combat.SHIELD_BLOCK_STAMINA),
		"A shield block spends its stamina and keeps the guard up (%.1f)"
			% (Stamina.MAX-defender.stamina))
	reset_swing()
	attacker.combat.begin_melee("right","diagonal_left")
	advance(1.0)
	check(defender.health == 100.0 and defender.combat.blocking
			and is_equal_approx(defender.stamina,
				Stamina.MAX-Combat.SHIELD_BLOCK_STAMINA*2.0),
		"and the same raised shield stops the next blow (%.1f)"
			% (Stamina.MAX-defender.stamina))
	defender.rig.set_shield(false)
	var guarded_health: float = defender.health
	# A fresh pool and no reaction, so the parry below is the only thing deciding
	# the outcome. Only the attacker's clock is advanced in this harness, so the
	# reaction is cleared by hand.
	defender.combat.stagger_time = 0.0
	defender.rig.set_hit_react(0.0)
	defender.stamina = 100.0
	defender.combat.stop_block()
	attacker.combat.begin_melee("right","diagonal_left")
	advance(attacker.rig._melee_window("right").x)
	defender.combat.start_block(Vector3.BACK)
	advance(0.15)
	check(defender.health == guarded_health and attacker.combat.stagger_time > 0.0,
		"A timely guard parries and cancels an assisted diagonal hit")
	# Holding a guard drains the pool: guarding is a timed trade, not a resting
	# stance. Nothing else touches the body here, so the only movement in the bar
	# is the guard's own drain.
	defender.stamina = Stamina.MAX
	defender.combat.start_block(Vector3.BACK)
	for tick in 5:
		defender.step(0.1,[defender])
	check(defender.combat.blocking and is_equal_approx(defender.stamina,
			Stamina.MAX - Stamina.GUARD_DRAIN_PER_SECOND * 0.5),
		"Half a second of guard drains the pool at the guard's own rate (%.1f)"
			% (Stamina.MAX - defender.stamina))
	# An empty pool is the one thing that takes a held guard: the arm comes down by
	# itself and stays down until the pool is back over the floor.
	defender.stamina = 0.0
	defender.step(1.0/60.0,[defender])
	check(not defender.combat.blocking,"An empty pool takes a held guard down")
	# A spent body cannot raise one at all, so a drop cannot be clicked away.
	defender.combat.stop_block()
	defender.stamina = Stamina.GUARD_MIN - 1.0
	defender.set_block(true,Vector3.BACK)
	check(not defender.combat.blocking,"A body under the guard floor cannot raise an arm")
	defender.stamina = Stamina.MAX
	# A blow the guard stops is paid as a step backwards, and that step is
	# displacement, not a walk: the body must not turn onto it. A rig that did
	# ended every bare-blade block facing away from the attacker it had just
	# stopped, and its next guard cone pointed at the wall behind it.
	defender.combat.stagger_time = 0.0
	defender.rig.set_hit_react(0.0)
	defender.health = 100.0
	defender.combat.set_motion(Vector3.ZERO,false,true)
	defender.combat.start_block(Vector3.BACK)
	defender.combat.advance(Combat.PARRY_WINDOW+0.1)
	var faced: Vector3 = (-defender.rig.global_basis.z).normalized()
	var stopped: int = defender.receive_melee(12.0,77,defender.global_position+Vector3(0,0,1.0))
	check(stopped == Combat.DEFENSE_BLOCK,"a guard held past the parry window stops the blow")
	# The step the blow was paid in outlives the guard, so the facing rule is
	# measured with the arm already down - that is the frame the old bug turned the
	# body onto the ground it had just been shoved across.
	defender.combat.stop_block()
	defender.step(1.0/60.0,[defender])
	var kept: Vector3 = (-defender.rig.global_basis.z).normalized()
	check(faced.dot(kept) > 0.9,
		"A stopped blow does not turn the body away from it (%.2f)" % faced.dot(kept))
	# The body's own walk still owns its facing: the guard's facing is withheld
	# travel, not a facing the body has lost.
	defender.move_direction = Vector2(-1.0,0.0)
	for tick in 8:
		defender.step(1.0/60.0,[defender])
	check((-defender.rig.global_basis.z).normalized().dot(Vector3.LEFT) > 0.9,
		"A walk still turns the body onto its own direction")
	defender.move_direction = Vector2.ZERO

	world.queue_free()
	await process_frame
	print("SWING_REACH_REGRESSION checks=",checks," failures=",failures)
	quit(0 if failures == 0 else 1)
