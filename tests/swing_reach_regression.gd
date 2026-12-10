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
const STEP := 1.0 / 240.0
const START_HEALTH := 500.0
var failures := 0
var checks := 0
var world: Node3D
var attacker
var targets: Array = []

# Small physical contacts: unlike a two-metre mob capsule they distinguish
# the shaft the player sees from a body-height sector at the same bearing.
class StaffMark extends StaticBody3D:
	var paid := 0.0
	func _ready() -> void:
		collision_layer = 2
		collision_mask = 0
		var sphere := SphereShape3D.new()
		sphere.radius = 0.025
		var shape := CollisionShape3D.new()
		shape.shape = sphere
		add_child(shape)
	func receive_training_hit(_force: Vector3, damage: float) -> void:
		paid += damage
	func get_aim_position() -> Vector3:
		return global_position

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

func staff_mark(at: Vector3) -> StaffMark:
	var mark := StaffMark.new()
	world.add_child(mark)
	mark.global_position = at
	return mark

## Sample the *drawn mesh*, not get_blade_tip or a combat length. Put one
## marker in the crown and a second just past it for one live physics sample.
func check_staff_contacts(id: String, damage: float) -> void:
	var staff: Node3D = attacker.rig.active_staff
	var bounds := (staff.get_node("Model") as MeshInstance3D).get_aabb()
	for variant in ["diagonal_right","diagonal_left","overhead","stab"]:
		reset_swing()
		step(0.3)
		check(attacker.combat.begin_melee("right",variant),"%s starts %s" % [id,variant])
		var live: Vector2 = attacker.rig._melee_window("right")
		step(lerpf(live.x,live.y,0.7))
		var head := staff.to_global(Vector3(0,0,bounds.position.z+0.025))
		for palm in [attacker.rig.string_hand,attacker.rig.bow_hand]:
			var clasp := staff.to_local(palm.global_position)
			check(Vector2(clasp.x,clasp.y).length() < 0.04 and clasp.z > bounds.position.z and clasp.z < bounds.end.z,
				"%s %s: both palms meet the finite shaft at contact" % [id,variant])
		var mark := staff_mark(head)
		var beyond := staff_mark(staff.to_global(Vector3(0,0,bounds.position.z-0.17)))
		var beside := staff_mark(head+staff.global_basis.x.normalized()*0.45)
		# Same station from the heel for both pieces, between the two crowns.
		var edge: StaffMark
		if variant == "stab":
			edge = staff_mark(staff.to_global(Vector3(0,0,-1.89)))
		await settle()
		step(STEP)
		check(is_equal_approx(mark.paid,damage) and beyond.paid == 0.0 and beside.paid == 0.0,
			"%s %s touches its actual crown, not air beside or beyond it" % [id,variant])
		if edge != null:
			check(is_equal_approx(edge.paid,damage if id == "staff_fire" else 0.0),
				"Only the longer ember crown reaches the far thrust station")
			edge.free()
		mark.free()
		beyond.free()
		beside.free()
		step(2.0)

## A near, thin wall across the thrust: the crown itself stops on this side,
## not just the victim's damage receipt. Measure the unblocked control first
## so an attack that never extended would not pass.
func check_staff_wall() -> void:
	reset_swing()
	step(0.4)
	var staff: Node3D = attacker.rig.active_staff
	var tip_z := (staff.get_node("Model") as MeshInstance3D).get_aabb().position.z
	var crown := Vector3(0,0,tip_z)
	var carry_z := staff.to_global(crown).z
	attacker.combat.begin_melee("right","stab")
	step(attacker.rig._melee_window("right").y)
	var extended := staff.to_global(crown)
	var wall_z := lerpf(carry_z,extended.z,0.65)
	check(extended.z < carry_z-0.4,"The reference thrust extends toward the wall lane")
	step(2.0)
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	var box := BoxShape3D.new()
	box.size = Vector3(6,6,0.02)
	var collider := CollisionShape3D.new()
	collider.shape = box
	wall.add_child(collider)
	world.add_child(wall)
	wall.global_position = Vector3(extended.x,extended.y,wall_z)
	var behind := staff_mark(extended)
	await settle()
	attacker.combat.begin_melee("right","stab")
	var lowest_z := INF
	var furthest_step := 0.0
	var previous := staff.to_global(crown)
	for tick in 120:
		step(1.0/60.0)
		var current := staff.to_global(crown)
		lowest_z = minf(lowest_z,current.z)
		furthest_step = maxf(furthest_step,current.distance_to(previous))
		previous = current
	check(lowest_z >= wall_z and lowest_z < wall_z+0.25 and behind.paid == 0.0,
		"A thrust approaches and stops at a thin wall; neither crown nor damage passes through")
	check(furthest_step < 0.25,"The blocked shaft retracts without popping back to the carry")
	check(attacker.combat.begin_melee("right","stab"),"Wall contact spends exactly the staff's full clock")
	reset_swing()
	wall.free()
	behind.free()

func rewind_targets(bodies: Array) -> void:
	var history := LagCompensation.new()
	history.record(1,bodies)
	attacker.combat.lag_rewind = history
	attacker.combat.lag_tick = 2
	attacker.combat.lag_ticks = 1
	for index in bodies.size():
		bodies[index].global_position = attacker.global_position+Vector3(0,0,-30.0-index*3.0)
	await settle()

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
	attacker.rig.apply_loadout(State.build_loadout("sword_short","dagger_iron",{},{}))
	var defender = fighter(1,attacker.global_position+Vector3(0,0,-0.8))
	defender.rig.set_weapon("sword")
	defender.rig.set_sword(0)
	defender.stamina = Stamina.MAX
	defender.combat.start_block(Vector3.BACK)
	defender.combat.advance(Combat.PARRY_WINDOW+0.1)
	var behind = target_on_arc(1.5,0)
	await rewind_targets([defender,behind])
	reset_swing()
	check(attacker.combat.begin_melee("right","diagonal_right")
		and attacker.combat.begin_melee("left","diagonal_left"),"Both hands own overlapping guest cuts")
	# One coarse right-hand sample isolates ownership; the left clock has not
	# reached contact and must survive the right hand's blocked sweep.
	attacker.rig._right_melee_time = attacker.rig.melee_seconds("right")*0.65
	attacker.combat._on_melee_sweep("right",Vector3.ZERO,Vector3.ZERO,Vector3.ZERO,Vector3.ZERO,0.04)
	check(defender.health == 100.0 and defender.stamina == Stamina.MAX-Combat.BLOCK_STAMINA
		and behind.health == START_HEALTH,"A rewound guard stops the cut before the next body")
	check(not attacker.rig.has_melee("right") and attacker.rig.has_melee("left"),
		"A blocked rewound cut aborts only its own hand")
	defender.free()
	await clear_targets()
	attacker.combat.lag_ticks = 0
	attacker.combat.lag_rewind = null
	attacker.combat.target_mask = 2
	attacker.rig.apply_loadout(State.build_loadout("sword_short","",{},{}))
	reset_swing()

func run() -> void:
	world = Node3D.new()
	root.add_child(world)
	# Elevated world origin catches absolute-world-height cut and hit bands.
	attacker = fighter(0,Vector3(0,6,0))
	attacker.combat.target_mask = 2
	attacker.rig.set_sword(0)
	attacker.rig.set_weapon("sword")
	await check_rewound_cleaves()
	if OS.get_cmdline_user_args().has("--cleave-rewind-only"):
		world.queue_free()
		await process_frame
		print("CLEAVE_REWIND_REGRESSION checks=",checks," failures=",failures)
		quit(0 if failures == 0 else 1)
		return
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

	# Middle grip: neither sweeping head reaches as far as a thrust from the heel.
	var staff_near = target_on_arc(1.0,0)
	var staff_edge = target_on_arc(target_radius + 1.55,0)
	var staff_far = target_on_arc(target_radius + 1.88,0)
	await settle()
	for id in ["staff_fire", "staff_bone"]:
		attacker.rig.apply_loadout(State.build_loadout(id, "", {}, {}))
		var damage := 12.0 if id == "staff_fire" else 30.0
		reset_swing()
		check(attacker.combat.begin_melee("right","diagonal_right"), "%s sweeps" % id)
		step(0.59)
		check(staff_near.health == START_HEALTH, "%s cannot hit before its 0.60 s windup" % id)
		step(1.40)
		check(is_equal_approx(staff_near.health, START_HEALTH-damage), "%s lands %.0f once" % [id,damage])
		check(staff_edge.health == START_HEALTH,"The middle-gripped sweep cannot hit at end-grip reach")
		check(staff_far.health == START_HEALTH,"Staff length does not grant unlimited cleave reach")
		check(not attacker.combat.begin_melee("right","diagonal_left"), "%s still recovering at 1.99 s" % id)
		step(0.01)
		check(attacker.combat.begin_melee("right","diagonal_left"), "%s takes the next cut at 2.00 s" % id)
		step(2.0)
		check(is_equal_approx(staff_near.health, START_HEALTH-2.0*damage), "%s hits again on the return" % id)

	# A boosted Bone staff: formerly (50 * 1.2 + 5) = 65 in 1.5 s;
	# now 39 in 1.0 s. The guest does not own the host's rate modifiers.
	attacker.rig.trinket_stats["melee_damage"] = 0.2
	attacker.rig.trinket_stats["flat_melee"] = 5.0
	attacker.rig.run_rate_scale = 2.0
	reset_swing()
	check(attacker.combat.begin_melee("right", "diagonal_right"), "Boosted Bone staff starts")
	step(0.20)
	var replica := Actor.new()
	world.add_child(replica)
	replica.configure(1, "Guest view", attacker.global_position)
	replica.rig.set_physics_process(false)
	replica.combat.target_mask = 2
	replica.apply_snapshot(attacker.snapshot())
	check(replica.rig.staff_active and replica.rig.staff_index == 1 and
		is_equal_approx(replica.rig.melee_seconds("right"), 1.0) and
		is_equal_approx(replica.rig.melee_progress_for("right"), 0.20),
		"Guest draws the equipped Bone staff at the host's committed rate and phase")
	replica.rig.advance_animation(0.80)
	check(staff_near.health == START_HEALTH, "The replicated cut does not deal the host's hit")
	replica.free()
	step(0.80)
	check(is_equal_approx(staff_near.health, START_HEALTH-39.0), "Boosts preserve the staff's hit ratio")
	check(attacker.combat.begin_melee("right", "stab"), "Boosted staff can thrust again at 1.0 s")
	reset_swing()
	attacker.rig.run_rate_scale = 1.0
	attacker.rig.apply_trinkets({})
	attacker.rig.set_staff(0,false)
	await clear_targets()
	for id in ["staff_fire","staff_bone"]:
		attacker.rig.apply_loadout(State.build_loadout(id,"",{},{}))
		await check_staff_contacts(id,12.0 if id == "staff_fire" else 30.0)
	await check_staff_wall()
	attacker.rig.set_staff(0,false)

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
	# shortsword or a club one body, a greatsword, a heavy branch or a staff two.
	for index in 40:
		target_on_arc(0.8+0.1*(index%4),-65.0+130.0*index/39.0)
	await settle()
	for kit in [{"sword":0, "cap":1}, {"sword":3, "cap":1}, {"sword":2, "cap":2},
			{"sword":4, "cap":2}, {"sword":0, "staff":true, "cap":2}]:
		attacker.rig.set_sword(int(kit["sword"]))
		attacker.rig.set_staff(0,bool(kit.get("staff",false)))
		reset_swing()
		check(attacker.combat.begin_melee("right","diagonal_right"),"%s starts a diagonal" % str(kit))
		step(1.2)
		var blow: float = 12.0 if kit.get("staff",false) else START_HEALTH-float(targets[39].health)
		var single := blow > 0.0
		for enemy in targets:
			if enemy.health < START_HEALTH and not is_equal_approx(enemy.health,START_HEALTH-blow):
				single = false
		check(struck(targets) == int(kit["cap"]) and single,
			"%s strikes exactly %d bodies of a dense crowd from the loaded flank, once each (got %d)"
			% [str(kit),int(kit["cap"]),struck(targets)])
	attacker.rig.set_staff(0,false)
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
	attacker.rig.set_staff(false,0)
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
	# A staff and a sword are two different pieces even though both use the
	# sword input. Freeze the defender's steel in contact and land a thrust:
	# this is a hit, not a sword clash launching both capsules backwards.
	attacker.rig.apply_loadout(State.build_loadout("staff_fire","",{},{}))
	reset_swing()
	defender.combat.target_mask = 0
	defender.combat.set_aim(attacker.global_position+Vector3.UP)
	defender.combat.begin_melee("right","overhead")
	defender.rig.advance_animation(defender.rig._melee_window("right").x+STEP)
	attacker.combat.begin_melee("right","stab")
	step(2.0)
	check(defender.health < 100.0 and attacker.velocity.slide(Vector3.UP).is_zero_approx()
		and defender.velocity.slide(Vector3.UP).is_zero_approx(),
		"A staff thrust into a swinging opponent lands without the sword-clash shove")
	defender.combat.abort_melee_to_neutral()
	defender.combat.target_mask = 4
	defender.combat.stagger_time = 0.0
	defender.rig.set_hit_react(0.0)
	defender.health = 100.0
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
