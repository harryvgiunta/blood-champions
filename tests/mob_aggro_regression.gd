extends SceneTree

## Aggression and sight for every wilderness mob.
##
## Owns the contract the feature was asked for: a mob only hunts what it can
## actually see (forward cone, capped range, scenery blocks it), a ranger can
## stand behind it safely, a landed blow makes it turn on its attacker and
## pulls the neighbours in, and losing sight never resets aggression before
## `MEMORY_SECONDS` (15 s) have passed.

const DevilMob = preload("res://scripts/devil_mob.gd")
const ForestMob = preload("res://scripts/forest_mob.gd")
const Arrow = preload("res://scripts/arrow.gd")
const MobSenses = preload("res://scripts/mob_senses.gd")
const Backstab = preload("res://scripts/backstab_ability.gd")
const Watcher = preload("res://scripts/warband/cage_watcher.gd")
const Wildkin = preload("res://scripts/roguelite/bestiary_wildkin.gd")
const BloodSpawn = preload("res://scripts/roguelite/blood_spawn.gd")

## Far outside the town's safe ring: these mobs are free to hunt.
const SAFE_OFFSET := Vector3(1000.0, 0.0, 1000.0)

var failures := 0
var checks := 0
var world_root: Node3D


func _initialize() -> void:
	call_deferred("run")


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)


func run() -> void:
	world_root = Node3D.new()
	world_root.name = "AggroTestWorld"
	root.add_child(world_root)
	_build_floor()
	var player := _player(Vector3(0.0, 0.0, 0.0))
	check(MobSenses.MEMORY_SECONDS >= 15.0,
		"pursuit memory honours the required 15 s floor (%.2f)" % MobSenses.MEMORY_SECONDS)
	await _check_blind_spot(player, "hell_goat")
	await _check_blind_spot(player, "ossuary_stalker")
	await _check_sight_range(player)
	await _check_blocked_sight(player)
	await _check_memory_floor(player)
	await _check_pursuit_after_lost_sight(player)
	await _check_pack_alarm(player)
	await _check_wake_on_sight(player)
	await _check_hit_from_anywhere(player)
	await _check_backstab_from_behind(player)
	await _check_safe_ring(player)
	_clear(player)
	await _frames(2)
	var quarry := WarbandBody.new()
	world_root.add_child(quarry)
	quarry.configure(1, "Quarry", Vector3(0, 0, -6))
	await _check_ambush(quarry)
	await _check_wolf_trunk_pursuit(quarry)
	await _check_watcher_low_flowstone_pursuit(quarry)
	await _check_blood_spire_edge_pursuit(quarry)
	await _check_pocket_escape(quarry)
	await _check_pit_escape(quarry)
	print("MOB_AGGRO_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)


# --- the requested behaviours ----------------------------------------------

## Behind a mob is blind; in front of it is not. The two mob families share
## the same rule, so both are driven here.
func _check_blind_spot(player: CharacterBody3D, mob_id: String) -> void:
	var mob = _spawn(mob_id, Vector3(0.0, 0.05, 0.0), player)
	# `_ready` faces the ranger, so put the ranger back behind the mob.
	mob.rotation.y = 0.0
	player.global_position = Vector3(0.0, 0.0, 3.0)
	await _frames(45)
	check(not bool(mob._senses.seen), mob_id + " does not see a ranger standing behind it")
	check(not bool(mob._senses.aggressive()), mob_id + " stays calm with a ranger behind it")
	check(str(mob.state) in ["IDLE", "RETURN"], mob_id + " stays home while it cannot see")
	check(is_equal_approx(mob.health, mob.max_health), mob_id + " never strikes an unseen ranger")
	# Step around into the cone: sight alone is enough to start the fight.
	player.global_position = Vector3(0.0, 0.0, -5.0)
	await _frames(20)
	check(bool(mob._senses.seen), mob_id + " sees the ranger in front of it")
	check(bool(mob._senses.aggressive()), mob_id + " turns aggressive on sight alone")
	check(str(mob.state) in ["CIRCLE", "WINDUP"], mob_id + " engages once it sees the ranger")
	_clear(mob)


## Sight is capped: just inside the profile range is a sighting, just outside
## is not, however clear the view.
func _check_sight_range(player: CharacterBody3D) -> void:
	var sight := float(DevilMob.PROFILES["hell_goat"]["sight"])
	var mob = _spawn("hell_goat", Vector3(0.0, 0.05, 0.0), player)
	mob.rotation.y = 0.0
	player.global_position = Vector3(0.0, 0.0, -(sight + 4.0))
	await _frames(20)
	check(not bool(mob._senses.seen), "a ranger beyond the sight range is not seen")
	check(not bool(mob._senses.aggressive()), "distance alone never builds aggression")
	player.global_position = Vector3(0.0, 0.0, -(sight - 3.0))
	await _frames(20)
	check(bool(mob._senses.seen), "a ranger inside the sight range is seen")
	_clear(mob)


## Terrain and props break the line of sight, not just distance or facing.
func _check_blocked_sight(player: CharacterBody3D) -> void:
	var mob = _spawn("hell_goat", Vector3(0.0, 0.05, 0.0), player)
	mob.rotation.y = 0.0
	player.global_position = Vector3(0.0, 0.0, -8.0)
	await _frames(10)
	check(bool(mob._senses.seen), "a clear line of sight sees the ranger")
	var wall := _wall(Vector3(0.0, 1.5, -4.0), Vector3(4.0, 3.0, 0.4))
	await _frames(10)
	check(not bool(mob._senses.seen), "a wall between them blocks the sighting")
	# The mob now hunts from memory instead of dropping the fight.
	check(bool(mob._senses.aggressive()), "blocked sight does not clear aggression")
	_clear(mob)
	_clear(wall)


## The countdown itself: the pursuit lasts the full memory, then stops. Driven
## on a frozen mob so the measurement is exact simulated seconds.
func _check_memory_floor(player: CharacterBody3D) -> void:
	var mob = _spawn("hell_goat", Vector3(0.0, 0.05, 0.0), player)
	mob.rotation.y = 0.0
	player.global_position = Vector3(0.0, 0.0, -6.0)
	await _frames(6)
	check(bool(mob._senses.aggressive()), "the ranger in the cone starts a pursuit")
	mob.set_physics_process(false)
	var hidden := [player]
	# The ranger leaves the cone entirely; only the memory is left.
	player.global_position = Vector3(0.0, 0.0, 60.0)
	for tick in 29:
		mob._senses.step(mob, hidden, 0.5, 30.0, 1.7, Callable(mob, "_is_hostile"))
	check(bool(mob._senses.aggressive()), "the pursuit survives 14.5 s without sight")
	mob._senses.step(mob, hidden, 0.5, 30.0, 1.7, Callable(mob, "_is_hostile"))
	check(not bool(mob._senses.aggressive()),
		"the pursuit ends after the 15 s memory, never earlier")
	_clear(mob)


## Losing the view mid-chase keeps the mob running at the last known spot for
## as long as the memory allows.
func _check_pursuit_after_lost_sight(player: CharacterBody3D) -> void:
	var mob = _spawn("hell_goat", Vector3(0.0, 0.05, 0.0), player)
	mob.rotation.y = 0.0
	player.global_position = Vector3(0.0, 0.0, -9.0)
	await _frames(12)
	check(bool(mob._senses.seen), "the chase starts from a clear sighting")
	var wall := _wall(Vector3(0.0, 1.5, -4.5), Vector3(5.0, 3.0, 0.4))
	await _frames(90)
	check(str(mob.state) != "RETURN", "a mob that lost sight keeps hunting instead of going home")
	check(bool(mob._senses.aggressive()), "aggression survives 1.5 s of blocked sight")
	check(mob.global_position.z < -1.0,
		"the mob runs at the last known position (z=%.2f)" % mob.global_position.z)
	_clear(mob)
	_clear(wall)


## A bow hit from behind: the struck mob turns on the archer and the neighbours
## within earshot come with it.
func _check_pack_alarm(player: CharacterBody3D) -> void:
	var struck = _spawn("hell_goat", Vector3(0.0, 0.05, 0.0), player)
	var neighbour = _spawn("hell_goat", Vector3(6.0, 0.05, 0.0), player)
	var distant = _spawn("hell_goat", Vector3(0.0, 0.05, 60.0), player)
	struck.rotation.y = 0.0
	neighbour.rotation.y = 0.0
	distant.rotation.y = 0.0
	player.global_position = Vector3(0.0, 0.0, 10.0)
	await _frames(20)
	check(not bool(struck._senses.aggressive()) and not bool(neighbour._senses.aggressive()),
		"the pack is calm before the shot")
	# A real arrow from the archer's hands, hitting the mob in the back.
	var origin := Vector3(0.0, 1.35, 10.0)
	var direction: Vector3 = struck.get_aim_position() - origin
	var arrow := Arrow.new()
	arrow.hit_mask = 1 | 2
	arrow.shooter = player
	arrow.source_id = 0
	world_root.add_child(arrow)
	arrow.launch(origin, direction.normalized(), 30.0, 8.0, [] as Array[RID], origin)
	var landed := false
	for frame in 90:
		await physics_frame
		if not is_instance_valid(arrow) or not bool(arrow.flying):
			landed = true
			break
	check(landed, "the arrow reaches the mob")
	check(struck.health < struck.max_health, "the arrow damages the mob")
	await _frames(10)
	check(bool(struck._senses.aggressive()), "a mob hit by an arrow turns aggressive")
	check(struck._senses.target == player, "a mob hit by an arrow targets its archer")
	check(bool(neighbour._senses.aggressive()), "the neighbour hears the cry and joins the hunt")
	check(neighbour._senses.target == player, "the alerted neighbour hunts the same archer")
	check(not bool(distant._senses.aggressive()),
		"a mob out of earshot is not pulled into the fight")
	_clear(struck)
	_clear(neighbour)
	_clear(distant)
	_clear(arrow)
	await _frames(2) # Let the preceding alarm's bodies leave the physics space.


## A mob that sights a ranger wakes its neighbours inside `SHOUT_RADIUS`, so a
## pack opens the fight together instead of watching one of its own die.
func _check_wake_on_sight(player: CharacterBody3D) -> void:
	var looker = _spawn("hell_goat", Vector3(0.0, 0.05, 0.0), player)
	var neighbour = _spawn("hell_goat", Vector3(4.0, 0.05, 0.0), player)
	var distant = _spawn("hell_goat", Vector3(0.0, 0.05, 40.0), player)
	# Everybody faces away from the ranger, so nobody can sight it yet.
	looker.rotation.y = PI
	neighbour.rotation.y = PI
	distant.rotation.y = PI
	player.global_position = Vector3(0.0, 0.0, -6.0)
	await _frames(10)
	check(not bool(looker._senses.aggressive()), "the pack is calm while nobody faces the ranger")
	check(not bool(neighbour._senses.aggressive()), "a neighbour facing away is calm too")
	# Turn one of them onto the ranger: sight alone must wake the neighbour.
	looker.rotation.y = 0.0
	await _frames(3)
	check(bool(looker._senses.seen), "the mob facing the ranger sees it")
	check(bool(neighbour._senses.aggressive()), "a neighbour inside earshot wakes with the sighting")
	check(neighbour._senses.target == player, "the woken neighbour hunts the same ranger")
	check(not bool(distant._senses.aggressive()), "a mob outside earshot stays calm")
	_clear(looker)
	_clear(neighbour)
	_clear(distant)
	await _frames(2)


## Shot from behind a barrier, far outside the sight range: the mob knows who
## hit it, walks the whole way there and goes around what is in the way.
func _check_hit_from_anywhere(player: CharacterBody3D) -> void:
	var mob = _spawn("hell_goat", Vector3(0.0, 0.05, 0.0), player)
	mob.rotation.y = PI
	var wall := _wall(Vector3(0.0, 1.5, -4.0), Vector3(7.0, 3.0, 0.5))
	player.global_position = Vector3(0.0, 0.0, -14.0)
	await _frames(10)
	check(not bool(mob._senses.seen), "the barrier hides the ranger from this mob")
	check(not bool(mob._senses.aggressive()), "an unseen ranger starts nothing on its own")
	# A landed blow, named exactly like `combat.gd` names it.
	mob.note_attacker(player)
	mob.take_damage(6.0, 0)
	await _frames(4)
	check(bool(mob._senses.aggressive()), "a landed blow starts the fight from any distance")
	check(mob._senses.hunt > 0.0, "a struck mob carries an enraged pursuit, not a sighting memory")
	var reached := false
	var detoured := false
	var deadline := Time.get_ticks_msec() + 14000
	while Time.get_ticks_msec() < deadline:
		await physics_frame
		if absf(mob.global_position.x) > 3.6:
			detoured = true
		if mob.global_position.distance_to(player.global_position) < 2.6:
			reached = true
			break
	check(detoured, "the mob walks around the barrier instead of grinding into it")
	check(reached, "a struck mob crosses the whole distance and reaches the ranger")
	_clear(mob)
	_clear(wall)
	await _frames(2)


## Sneaking: unseen from behind, the dagger lands for full effect; the wound
## then gives the mob the fight.
func _check_backstab_from_behind(player: CharacterBody3D) -> void:
	var mob = _spawn("hell_goat", Vector3(0.0, 0.05, 0.0), player)
	mob.rotation.y = 0.0
	player.global_position = Vector3(0.0, 0.0, 1.2)
	await _frames(20)
	check(not bool(mob._senses.seen), "a ranger behind the mob stays unseen while sneaking")
	check(str(mob.state) in ["IDLE", "RETURN"], "the mob does not react to the approach")
	var before: float = mob.health
	var applied: float = Backstab.strike(player, mob, 20.0, 0)
	check(is_equal_approx(applied, 20.0), "the unseen backstab lands its damage")
	check(is_equal_approx(mob.health, before - 20.0), "the dagger removes the health")
	check(str(mob.state) == "STAGGER", "the stab staggers the mob")
	await _frames(40)
	check(bool(mob._senses.aggressive()), "the stabbed mob turns on the ranger that stabbed it")
	check(mob._senses.target == player, "the stabbed mob locks onto its attacker")
	_clear(mob)


## Town peace: nothing inside the safe ring is hunted, however it was provoked.
func _check_safe_ring(player: CharacterBody3D) -> void:
	var mob = _spawn("hell_goat", Vector3(0.0, 0.05, 0.0), player)
	mob.safe_center = Vector3(0.0, 0.0, 0.0)
	mob.rotation.y = 0.0
	player.global_position = Vector3(0.0, 0.0, -5.0)
	await _frames(20)
	check(not bool(mob._senses.aggressive()), "a ranger inside the safe ring is never hunted")
	check(str(mob.state) in ["IDLE", "RETURN"], "the mob stays peaceful in town")
	_clear(mob)


## Unlike cover, Ambush breaks pursuit. A hidden nearest body cannot mask
## the other ranger, but is still physically present for incidental hits.
func _check_ambush(quarry: WarbandBody) -> void:
	var mob = _spawn("hell_goat", Vector3(0, 0.05, 0), quarry)
	mob.hunt(quarry)
	await _frames(8)
	check(mob.hunting() and mob._target == quarry, "a visible quarry starts a real chase")
	quarry.skill_effects.activate(quarry, "ambush")
	mob.hunt(quarry)
	mob.hear_alert(quarry, quarry.global_position)
	await _frames(10)
	check(not mob.hunting() and mob._target == null and not mob._senses.aggressive(),
		"Ambush breaks sight, orders and pursuit memory despite a pack alarm")
	mob.rotation.y = 0.0 # Face down the lane again after the idle patrol.
	var other := _player(Vector3(1, 0, -9))
	mob.targets.append(other)
	await _frames(10)
	check(mob._target == other and mob._senses.seen, "the other visible ranger is still hunted")
	check(mob.fire_targets().has(quarry), "an ambushing ranger remains exposed to fire in the area")
	quarry.skill_effects.reveal(quarry)
	await _frames(10)
	check(mob._target == quarry and mob._senses.seen, "sight reacquires the nearer ranger after reveal")
	_clear(other)
	_clear(mob)
	await _frames(2)


## One seeded ironoak from the woodland kit, including its actual flared footprint.
func _check_wolf_trunk_pursuit(quarry: WarbandBody) -> void:
	var variants := TreeKit.build_variants(WorldStyle.frontier().species_by_id("ironoak"), 4242, 1)
	var bark := _pursuit_solid()
	TreeKit.add_trunk_solids(bark, Vector3.ZERO, variants[0], 1.2)
	var wolf := Wildkin.new()
	wolf.configure({"species": "wolf"})
	wolf.safe_center = SAFE_OFFSET
	await _walk_around("wildkin / head-on ironoak", wolf, bark, quarry)


## CaveDressing._wall_piece's solid flowstone: at size 1 its top is 0.8 m,
## below the 2.20 m warden profile's old 0.99 m centre probe, but not its knees.
func _check_watcher_low_flowstone_pursuit(quarry: WarbandBody) -> void:
	var rock := _pursuit_solid()
	VillageKit.add_post_collider(rock, Transform3D.IDENTITY, 0.55, 0.8, Vector3.ZERO)
	var watcher := Watcher.new()
	watcher.name = "PursuitWatcher3"
	watcher.mob_id = Watcher.WARDEN_ID
	watcher.safe_center = SAFE_OFFSET
	await _walk_around("watcher / low flowstone", watcher, rock, quarry)


## CaveDressing._floor_rock's solid StalagmiteTall at size 1. The spire misses
## the centre line by 0.12 m, well inside this spawn's 0.47 m cylinder. Blood
## has its own CHASE/_pursuit, not the devil family's charge state machine.
func _check_blood_spire_edge_pursuit(quarry: WarbandBody) -> void:
	var rock := _pursuit_solid()
	VillageKit.add_post_collider(rock, Transform3D.IDENTITY, 0.32, 2.2, Vector3(0.44, 0, 0))
	var blood := BloodSpawn.new()
	blood.configure({"form": 0, "seed": 17}, 1.0, 1.0, 1.0)
	await _walk_around("blood spawn / grazing stalagmite", blood, rock, quarry)


## The open end faces *away* from the ranger. A short ray back towards the
## ranger clears long before the mob has actually passed the lip of the U.
func _check_pocket_escape(quarry: WarbandBody) -> void:
	var back := _wall(Vector3(0, 1.5, -2), Vector3(7.5, 3, 0.5))
	var left := _wall(Vector3(-3.5, 1.5, 2.5), Vector3(0.5, 3, 9))
	var right := _wall(Vector3(3.5, 1.5, 2.5), Vector3(0.5, 3, 9))
	var wolf := Wildkin.new()
	wolf.configure({"species": "wolf"})
	wolf.safe_center = SAFE_OFFSET
	wolf.wave_pursuit = true
	wolf.targets.append(quarry)
	wolf.position = Vector3(0, 0.03, 0)
	world_root.add_child(wolf)
	wolf.hunt(quarry)
	var cleared_lip := false
	var reached := false
	for tick in 16 * Engine.physics_ticks_per_second:
		await physics_frame
		cleared_lip = cleared_lip or wolf.position.z > 7.0
		if wolf.position.distance_to(quarry.position) < 2.0:
			reached = true
			break
	check(cleared_lip and reached,
		"a wave hunter runs out of a dead end and returns around the wall to the ranger (ended at %s)" % wolf.position)
	for body in [wolf, left, right, back]:
		_clear(body)
	await _frames(2)


## No ramp or horizontal exit: the hunter has to clear the lip with its own
## physics body. The landing is a metre above the well's floor.
func _check_pit_escape(quarry: WarbandBody) -> void:
	var top := _wall(Vector3(0, 0.5, -5), Vector3(12, 1, 7.8))
	var back := _wall(Vector3(0, 0.5, 3), Vector3(12, 1, 3.8))
	var left := _wall(Vector3(-3, 0.5, 0), Vector3(3.8, 1, 2.2))
	var right := _wall(Vector3(3, 0.5, 0), Vector3(3.8, 1, 2.2))
	quarry.global_position = Vector3(0, 1.04, -6)
	var wolf := Wildkin.new()
	wolf.configure({"species": "wolf"})
	wolf.wave_pursuit = true
	wolf.targets.append(quarry)
	wolf.safe_center = SAFE_OFFSET
	wolf.position = Vector3.UP * 0.03
	world_root.add_child(wolf)
	wolf.hunt(quarry)
	var reached := false
	for tick in 8 * Engine.physics_ticks_per_second:
		await physics_frame
		if wolf.is_on_floor() and wolf.position.y > 0.96 and wolf.position.distance_to(quarry.position) < 2.0:
			reached = true
			break
	check(reached, "a hunter trapped below a walkable lip climbs out and reaches the quarry (ended at %s)" % wolf.position)
	for body in [wolf, left, right, top, back]:
		_clear(body)
	await _frames(2)


func _pursuit_solid() -> StaticBody3D:
	var solid := StaticBody3D.new()
	solid.collision_layer = 1
	solid.collision_mask = 0
	world_root.add_child(solid)
	return solid


## Let the wave's hunt order drive the actual body. No prescribed velocity,
## per-tick retarget, teleport, or synthetic calls to steer/move_and_slide.
func _walk_around(label: String, mob, solid: StaticBody3D, quarry: WarbandBody) -> void:
	mob.position = Vector3(0, 0.03, 4.5)
	world_root.add_child(mob)
	mob.hunt(quarry)
	var holder := solid.get_child(0) as CollisionShape3D
	var cylinder := holder.shape as CylinderShape3D
	var center := Vector2(holder.global_position.x, holder.global_position.z)
	var body_shape: Shape3D = mob.shape_owner_get_shape(mob.get_shape_owners()[0], 0)
	var radius := cylinder.radius + float(body_shape.get("radius"))
	# On this straight approach z=0 is the obstacle plane. A body driving
	# straight into it first touches at this z, even on the off-axis course.
	var first_contact_z := center.y + sqrt(radius * radius - center.x * center.x)
	var early_detour := false
	var nearest_gap := INF
	var max_foot_error := 0.0
	var reached := false
	for tick in 8 * Engine.physics_ticks_per_second:
		await physics_frame
		var at: Vector3 = mob.global_position
		var flat := Vector2(at.x, at.z)
		nearest_gap = minf(nearest_gap, flat.distance_to(center) - radius)
		max_foot_error = maxf(max_foot_error, absf(at.y))
		if at.z > first_contact_z + 0.05 and absf(at.x) > 0.04:
			early_detour = true
		if at.distance_to(quarry.global_position) < 2.25:
			reached = true
			break
	check(early_detour, label + ": the body takes a side before physics can push it off the obstacle")
	check(nearest_gap >= -0.025 and max_foot_error < 0.15,
		"%s: the shell clears the solid without climbing or falling (gap %.3f m, foot error %.3f m)" % [label, nearest_gap, max_foot_error])
	check(reached, "%s: passes the far side and closes on the quarry within 8 s (ended at %s)" % [label, mob.global_position])
	_clear(mob)
	_clear(solid)
	await _frames(2)


# --- helpers ---------------------------------------------------------------

func _build_floor() -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var box := BoxShape3D.new()
	box.size = Vector3(400.0, 1.0, 400.0)
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.position = Vector3(0.0, -0.5, 0.0)
	body.add_child(shape)
	world_root.add_child(body)


func _player(at: Vector3) -> CharacterBody3D:
	var body := CharacterBody3D.new()
	body.collision_layer = 4
	body.collision_mask = 0
	body.position = at
	world_root.add_child(body)
	return body


func _wall(at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var box := BoxShape3D.new()
	box.size = size
	var shape := CollisionShape3D.new()
	shape.shape = box
	body.add_child(shape)
	body.position = at
	world_root.add_child(body)
	return body


## Spawns a devil or forest mob (`ossuary_stalker` and friends) in the test world.
func _spawn(mob_id: String, at: Vector3, player: Node3D):
	var mob
	if ForestMob.FOREST_PROFILES.has(mob_id):
		mob = ForestMob.new()
	else:
		mob = DevilMob.new()
	mob.mob_id = mob_id
	mob.player = player
	mob.safe_center = SAFE_OFFSET
	mob.position = at
	world_root.add_child(mob)
	return mob


func _clear(node: Node) -> void:
	if is_instance_valid(node):
		node.queue_free()


func _frames(count: int) -> void:
	for frame in count:
		await physics_frame
