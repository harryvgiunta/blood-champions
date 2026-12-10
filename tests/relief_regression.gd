extends SceneTree
## Legacy campaign relief pieces keep their physical crossing/pursuit coverage.
## Run arenas use authored floors; their fixture contacts must match the mesh.

const Relief = preload("res://scripts/world/stage_relief.gd")
const StageScript = preload("res://scripts/roguelite/roguelite_stage.gd")
const Geo = preload("res://scripts/geo.gd")
const Wildkin = preload("res://scripts/roguelite/bestiary_wildkin.gd")

var checks := 0
var failures := 0


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("RELIEF_FAIL  ", message)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await _check_pieces()
	await _check_new_pieces()
	for biome in ["wilderness", "caves"]:
		await _check_authored_floor(biome)
	await _check_pit()
	print("RELIEF_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)


func _site(host: Node3D, solids: StaticBody3D) -> Relief.Site:
	var site := Relief.Site.new()
	site.host = host
	site.solids = solids
	site.ground = func(_x: float, _z: float) -> float: return 0.0
	site.within = func(_point: Vector2) -> bool: return true
	site.rng = RandomNumberGenerator.new()
	site.rng.seed = 1234
	var stone := Geo.material(Color(0.5, 0.5, 0.5))
	site.mass = stone
	site.walk = stone
	site.frame = stone
	return site


## The surface a ray finds under `at`, read from `base` up `top` metres.
func _drop(space: PhysicsDirectSpaceState3D, at: Vector2, base: float = 0.0,
		top: float = 14.0) -> float:
	var query := PhysicsRayQueryParameters3D.create(
		Vector3(at.x, base + top, at.y), Vector3(at.x, base - 6.0, at.y))
	var hit := space.intersect_ray(query)
	return float(hit.position.y - base) if not hit.is_empty() else -999.0


## One crossing built on its own, and measured: the decks and the span at
## `DECK_TOP`, the ramp a walkable grade from the deck's edge to the floor. This is
## the piece the fight is played on, so it is measured on the physics world the
## game would collide with and not on the numbers it was built from.
func _check_pieces() -> void:
	check(Relief.HOP_TOP < Relief.JUMP_REACH,
		"a plinth is one jump (%.2f under a %.2f m jump)" % [Relief.HOP_TOP, Relief.JUMP_REACH])
	check(Relief.HOP_TOP + Relief.TREAD * 2.0 <= Relief.DECK_TOP + 0.01,
		"the plinths climb to a deck's height")
	check(Relief.DECK_TOP > Relief.JUMP_REACH,
		"a deck is past one jump and needs its ramp (%.2f m)" % Relief.DECK_TOP)
	var host := Node3D.new()
	root.add_child(host)
	var solids := StaticBody3D.new()
	solids.collision_layer = 1
	solids.collision_mask = 0
	host.add_child(solids)
	var site := _site(host, solids)
	Relief.crossing(site, Vector2.ZERO, Vector2.RIGHT)
	await physics_frame
	await physics_frame
	var space := host.get_world_3d().direct_space_state
	var deck_at := Relief.DECK_LONG * 0.5 + Relief.GAP * 0.5
	var deck_a := _drop(space, Vector2(-deck_at, 0.0))
	var deck_b := _drop(space, Vector2(deck_at, 0.0))
	var span := _drop(space, Vector2.ZERO)
	check(absf(deck_a - Relief.DECK_TOP) < 0.03,
		"the west deck is at DECK_TOP (%.2f)" % deck_a)
	check(absf(deck_b - Relief.DECK_TOP) < 0.03,
		"the east deck is at DECK_TOP (%.2f)" % deck_b)
	check(absf(span - Relief.DECK_TOP) < 0.03,
		"the span crosses at DECK_TOP (%.2f)" % span)
	# The ramp off the west deck, walked a metre at a time: it falls away, at a
	# grade inside the 45 degrees every body's floor angle allows, and reaches the
	# floor instead of stopping short of it.
	var edge := -deck_at - Relief.DECK_LONG * 0.5
	var last := _drop(space, Vector2(edge, 0.0))
	var steepest := 0.0
	var foot := last
	for step in 12:
		var y := _drop(space, Vector2(edge - 1.0 - float(step), 0.0))
		if y < -100.0:
			break
		steepest = maxf(steepest, last - y)
		last = y
		foot = y
	check(steepest > 0.05, "the ramp falls away from the deck (%.2f m a metre)" % steepest)
	check(steepest < 0.72, "at a grade a body walks (%.2f m a metre, 36 degrees at most)"
		% steepest)
	check(foot < 0.35, "and reaches the floor (%.2f)" % foot)
	check(site.claims.size() == 3,
		"the crossing names its three footprints (%d)" % site.claims.size())
	await _check_bridge_pursuit(host, solids)
	host.queue_free()


func _check_bridge_pursuit(host: Node3D, solids: StaticBody3D) -> void:
	VillageKit.add_collider(solids, Transform3D.IDENTITY, Vector3(80, 1, 80), Vector3.DOWN * 0.5)
	var quarry := WarbandBody.new()
	host.add_child(quarry)
	quarry.configure(1, "Bridge quarry", Vector3.UP * (Relief.DECK_TOP + 0.03))
	var wolf := Wildkin.new()
	wolf.configure({"species": "wolf"})
	wolf.wave_pursuit = true
	wolf.targets.append(quarry)
	wolf.safe_center = Vector3.INF
	wolf.position = Vector3.UP * 0.03 # directly under the quarry, with open floor below the bridge
	host.add_child(wolf)
	wolf.hunt(quarry)
	var climbed := false
	var descended := false
	for up in [true, false]:
		if not up:
			quarry.global_position = Vector3(0, 0.03, 2.0)
		var used_ramp := false
		for tick in 20 * Engine.physics_ticks_per_second:
			await physics_frame
			if absf(wolf.position.x) > Relief.GAP * 0.5 + Relief.DECK_LONG \
					and wolf.position.y > 0.4 and wolf.position.y < Relief.DECK_TOP - 0.4:
				used_ramp = true
			if used_ramp and absf(wolf.position.y - quarry.position.y) < 0.25 \
					and wolf.position.distance_to(quarry.position) < 1.8:
				if up: climbed = true
				else: descended = true
				break
		check(climbed if up else descended,
			"hunter takes the ramp %s to the quarry, not its X/Z on the wrong storey (ended at %s)" % ["up" if up else "down", wolf.position])


## The two pieces the variations lean on: the mound a body climbs a jump at a
## time, and the twin decks a body crosses at height on. Measured on the built
## colliders like the crossing, at the heights the plan promises.
func _check_new_pieces() -> void:
	var host := Node3D.new()
	root.add_child(host)
	var solids := StaticBody3D.new()
	solids.collision_layer = 1
	solids.collision_mask = 0
	host.add_child(solids)
	var site := _site(host, solids)
	Relief.mound(site, Vector2.ZERO, Vector2.RIGHT)
	Relief.twins(site, Vector2(40.0, 0.0), Vector2.RIGHT)
	await physics_frame
	await physics_frame
	var space := host.get_world_3d().direct_space_state
	# The mound: three terraces, a metre each, and the top one over the middle.
	var crown := _drop(space, Vector2.ZERO, 0.0, 12.0)
	check(absf(crown - Relief.MOUND_RISE * float(Relief.MOUND_STEPS)) < 0.05,
		"the mound's top terrace is %.1f m up (%.2f)"
		% [Relief.MOUND_RISE * float(Relief.MOUND_STEPS), crown])
	var ledge := _drop(space, Vector2(5.6, 0.0), 0.0, 12.0)
	check(absf(ledge - Relief.MOUND_RISE) < 0.05,
		"its first terrace is one jump up (%.2f)" % ledge)
	check(Relief.MOUND_RISE < Relief.JUMP_REACH,
		"and a jump from the floor takes it (%.2f of %.2f)"
		% [Relief.MOUND_RISE, Relief.JUMP_REACH])
	check(_drop(space, Vector2(9.0, 0.0), 0.0, 12.0) < 0.3,
		"the ground outside it is still the ground")
	# The ramp onto the first terrace: away from the mound, one metre up and then
	# into the ground.
	var steepest := 0.0
	var last := _drop(space, Vector2(Relief.MOUND_WIDE * 0.5, 0.0), 0.0, 12.0)
	for step in 6:
		var y := _drop(space, Vector2(Relief.MOUND_WIDE * 0.5 + float(step + 1), 0.0),
			0.0, 12.0)
		if y < -100.0:
			break
		steepest = maxf(steepest, last - y)
		last = y
	check(steepest > 0.05 and steepest < 0.72,
		"the mound's ramp is a walk (%.2f m a metre)" % steepest)
	# The twins: a deck each side and a span between them, both at TOWER_TOP, with
	# the ground under the span still open.
	var span := Relief.TWINS_GAP * 0.5 + Relief.TWIN_DECK * 0.5
	var west := _drop(space, Vector2(40.0 - span, 0.0), 0.0, 14.0)
	var east := _drop(space, Vector2(40.0 + span, 0.0), 0.0, 14.0)
	var air := _drop(space, Vector2(40.0, 0.0), 0.0, 14.0)
	check(absf(west - Relief.TOWER_TOP) < 0.05,
		"the west tower's deck is TOWER_TOP up (%.2f)" % west)
	check(absf(east - Relief.TOWER_TOP) < 0.05,
		"and the east's (%.2f)" % east)
	check(absf(air - Relief.TOWER_TOP) < 0.05, "with a span between them (%.2f)" % air)
	check(_drop(space, Vector2(40.0, 0.0), -12.0, 6.0) < 0.3,
		"and the ground under the span left open")
	host.queue_free()


## Probe rendered floor facets, not a procedural height prediction. Raised
## decks and bridge surfaces must be supported by their own lifted colliders.
func _check_authored_floor(biome: String) -> void:
	for variation in 5:
		var stage := StageScript.new()
		root.add_child(stage)
		stage.build(biome, 424242, 1, variation)
		await physics_frame
		await physics_frame
		var tag := "%s/%d" % [biome, variation]
		var floors := stage.floor_bodies()
		check(not floors.is_empty() and stage.arena_layout != null, tag + ": missing authored floor")
		if stage.arena_layout == null:
			stage.free()
			continue
		var query := PhysicsRayQueryParameters3D.new()
		query.collision_mask = 1
		var exclusions: Array[RID] = []
		for body: StaticBody3D in stage.find_children("*", "StaticBody3D", true, false):
			if not floors.has(body):
				exclusions.append(body.get_rid())
		query.exclude = exclusions
		var space := stage.get_world_3d().direct_space_state
		var sampled := 0
		for mesh: MeshInstance3D in stage.arena_layout.model.find_children("Floor*", "MeshInstance3D", true, false):
			var faces := mesh.mesh.get_faces()
			var stride := maxi(1, floori(float(faces.size()) / 72.0)) * 3
			for i in range(0, faces.size() - 2, stride):
				var a := mesh.to_global(faces[i])
				var b := mesh.to_global(faces[i + 1])
				var c := mesh.to_global(faces[i + 2])
				var normal := (c - a).cross(b - a).normalized()
				if normal.y < cos(deg_to_rad(35.0)):
					continue
				var point := (a + b + c) / 3.0
				query.from = point + Vector3.UP * 0.35
				query.to = point - Vector3.UP * 0.35
				var hit := space.intersect_ray(query)
				check(floors.has(hit.get("collider")) and absf(hit.position.y - point.y) < 0.006,
					tag + ": rendered floor has no matching contact at " + str(point))
				sampled += 1
		check(sampled > 0, tag + ": no walkable rendered faces exercised")
		for post in stage.entry_posts(8):
			check(stage.contains(post), tag + ": party post outside authored floor")
		var rng := RandomNumberGenerator.new()
		rng.seed = 77
		for post in stage.spread_points(rng, 24, stage.entry_posts(8)):
			check(stage.contains(post), tag + ": wave post outside authored floor")
		stage.free()


## The Blood Pit: the arena's ground is the arena's, and nothing here went near it.
func _check_pit() -> void:
	var stage := StageScript.new()
	stage.name = "ReliefPit"
	stage.position = StageScript.centre_for(2)
	root.add_child(stage)
	stage.build("arena", 424242, 2)
	await physics_frame
	check(is_equal_approx(stage.radius, 31.0), "the pit is where it was (%.1f m)" % stage.radius)
	check(stage.arena_layout == null, "and keeps its original ground")
	check(stage.find_children("Relief_*", "", true, false).is_empty(),
		"and draws none of it")
	check(stage.find_child("PitPillars", true, false) != null, "and keeps its colonnade")
	stage.queue_free()
