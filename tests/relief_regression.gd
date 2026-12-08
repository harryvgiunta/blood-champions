extends SceneTree
## The run's raised fight ground: a level is not one plane any more.
##
## Both open biomes stand a handful of assemblies on their floor
## (`scripts/world/stage_relief.gd`) - two decks with a span across the ground
## between them, a tower, the plinths a body hops up, an arch, a broken wall - out
## of the biome's own stone and timber. Three things about them are contracts the
## fight rests on, and none of them is visible in the code:
##
## 1. **A deck is where the mesh is.** The span crosses at `DECK_TOP`, the ramp
##    falls away from the deck's edge and reaches the floor at a grade a body
##    walks - the numbers this file measures by dropping rays on the built
##    colliders rather than by trusting the constants. (It caught a ramp sunk the
##    wrong way: 34 degrees where the plan said 26.6.)
## 2. **Nothing that stands a body is put inside a footprint.** A wave's post, a
##    tree, a party's post, a chest or a gate keeps out of the ground the relief
##    stands on, which is what the footprint list is for.
## 3. **The arena is not touched.** The pit is its own island with its own
##    dressing, and the raised ground belongs to the two open grounds only.
##
## The islands are built by `RogueliteStage.build` as the run builds them, from a
## fixed seed, so this is the level a party actually lands on.

const Relief = preload("res://scripts/world/stage_relief.gd")
const StageScript = preload("res://scripts/roguelite/roguelite_stage.gd")
const CaveRoomScript = preload("res://scripts/roguelite/cave_room.gd")
const CaveLayout = preload("res://scripts/world/cave_plan.gd")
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
	await _check_wood()
	await _check_cave()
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


## The wood in each of its four variations: its own pieces, and the run's own
## fixtures still clear of all of them.
func _check_wood() -> void:
	var signatures := {}
	for variation in 4:
		var stage := StageScript.new()
		stage.name = "ReliefWood%d" % variation
		stage.position = StageScript.centre_for(0)
		root.add_child(stage)
		stage.build("wilderness", 424242, 0, variation)
		await physics_frame
		await physics_frame
		var tag := "%s (%d)" % [stage.variation_name(), variation]
		check(is_equal_approx(stage.radius, 68.0),
			"the wood is twice as far across (%.1f m)" % stage.radius)
		check(not stage._relief_sites.is_empty(),
			"%s stands its high ground (%d footprints)"
			% [tag, stage._relief_sites.size()])
		var origin := Vector2(stage.global_position.x, stage.global_position.z)
		for post in stage.entry_posts(3):
			check(not stage.blocked(Vector2(post.x, post.z) - origin),
				"%s: the entry post is clear of it" % tag)
		for slot in 4:
			var at: Vector3 = stage.reward_point(slot, 4, 3.2)
			check(not stage.blocked(Vector2(at.x, at.z) - origin, 1.0),
				"%s: reward slot %d is clear of it" % [tag, slot])
		check(not stage.blocked(Vector2.ZERO),
			"%s: the middle a stray is put back on is clear" % tag)
		# A wave's post arrives anywhere: it must never arrive in a terrace's stone.
		var rng := RandomNumberGenerator.new()
		rng.seed = 77
		var inside := 0
		for _index in 120:
			var at: Vector3 = stage.random_point(rng, 6.0)
			if stage.blocked(Vector2(at.x, at.z) - origin):
				inside += 1
		check(inside == 0, "%s: no wave post inside the relief (%d)" % [tag, inside])
		# What stood here, by the names of the pieces: the four variations are four
		# different grounds, not one ground with four seeds.
		var pieces: Array[String] = []
		for node in stage.find_children("Relief_*", "MeshInstance3D", true, false):
			pieces.append(str(node.name).split("_")[1])
		pieces.sort()
		signatures[str(pieces)] = variation
		stage.queue_free()
		await physics_frame
	check(signatures.size() == 4,
		"the four Briarwood levels stand four different grounds (%s)" % str(signatures.keys()))


## The Hollow in each of its four variations: a chamber of that variation's own
## pool, with its own high ground, and the party on a fight in every one.
func _check_cave() -> void:
	var rooms := {}
	for variation in 4:
		var stage := StageScript.new()
		stage.name = "ReliefCave%d" % variation
		stage.position = StageScript.centre_for(1)
		root.add_child(stage)
		stage.build("caves", 424242, 1, variation)
		await physics_frame
		check(stage.is_chamber(), "the demons' island is a chamber of the Hollow")
		var room = stage._cave
		if room == null:
			check(false, "the chamber built")
			stage.queue_free()
			continue
		var rect: Rect2 = room._rect
		var tag := "%s (%d)" % [stage.variation_name(), variation]
		rooms[str(room.room_id)] = variation
		# The chamber is the plan's room, built at `SCALE`: four times the area the
		# plan draws, which is the ground this run fights on.
		var authored: Rect2 = CaveLayout.AUTHORED_ROOMS[room.index]["rect"]
		check(rect.size.is_equal_approx(authored.size * CaveLayout.SCALE),
			"%s: %s is built at SCALE %d (%s of %s)" % [tag, room.room_id,
				int(CaveLayout.SCALE), str(rect.size), str(authored.size)])
		check(minf(rect.size.x, rect.size.y) >= CaveRoomScript.MIN_SIDE,
			"%s: and holds the party's own line (%s)" % [tag, str(rect.size)])
		check(not room._relief.is_empty(),
			"%s: the chamber stands its high ground (%d footprints)"
			% [tag, room._relief.size()])
		_check_floor_contacts(room, tag)
		for post in room.party_posts(3):
			var plan: Vector2 = Vector2(post.x - room.global_position.x,
				post.z - room.global_position.z) + Vector2(room._offset.x, room._offset.z)
			check(bool(room._clear(plan, [])), "%s: the party's post is on a fight" % tag)
		var rng := RandomNumberGenerator.new()
		rng.seed = 13
		var off_room := 0
		for _index in 20:
			if not stage.contains(stage.random_point(rng, 4.0)):
				off_room += 1
		check(off_room == 0, "%s: every wave post is in the room (%d out)" % [tag, off_room])
		stage.queue_free()
		await physics_frame
	check(rooms.size() == 4,
		"the four Hollow levels are four different chambers (%s)" % str(rooms.keys()))


## Probe the floor alone in the actual lifted stage. A deck or a boulder above
## the sampled facet is neither a floor hit nor a reason to skip that sample.
func _check_floor_contacts(room, tag: String) -> void:
	var shell := room._node.get_node("Shell") as MeshInstance3D
	var arrays := shell.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var floor_root := room._node.get_node("WalkableFloor") as Node3D
	var exclude: Array[RID] = []
	for body: StaticBody3D in room._node.find_children("*", "StaticBody3D", true, false):
		if not floor_root.is_ancestor_of(body):
			exclude.append(body.get_rid())
	var query := PhysicsRayQueryParameters3D.new()
	query.collision_mask = 1
	query.exclude = exclude
	var cells_z := ceili(room._rect.size.y / CaveRoomScript.Floor.STEP)
	var total := indices.size() / 6
	var cells: Array[int] = [0, total - 1]
	for i in 24:
		cells.append((i * 1031 + 17) % total)
	var samples := PackedVector3Array()
	var seam := CaveRoomScript.Floor.CONTACT_CELLS
	# Four cells belonging to four bodies, plus rays exactly on their common
	# corner and each seam. Use the render indices, not a resampled height.
	if seam < cells_z and seam < total / cells_z:
		for x in range(seam - 1, seam + 1):
			for z in range(seam - 1, seam + 1):
				cells.append(x * cells_z + z)
		var start := (seam * cells_z + seam) * 6
		var corner := vertices[indices[start]]
		samples.append(corner)
		samples.append(corner.lerp(vertices[indices[start + 1]], 0.5))
		samples.append(corner.lerp(vertices[indices[start + 5]], 0.5))
	for cell in cells:
		for face in 2:
			var a := cell * 6 + face * 3
			samples.append((vertices[indices[a]] + vertices[indices[a + 1]] + vertices[indices[a + 2]]) / 3.0)
	var space := shell.get_world_3d().direct_space_state
	var owners := {}
	for local_point in samples:
		var point := shell.to_global(local_point)
		query.from = point + Vector3.UP * 0.35
		query.to = point - Vector3.UP * 0.35
		var hit := space.intersect_ray(query)
		var body := hit.get("collider") as StaticBody3D
		var on_floor := body != null and body.get_parent() == floor_root
		check(on_floor and absf(hit.position.y - point.y) < 0.006,
			"%s: floor ray at %s expected y=%.4f, hit %s" % [tag, local_point, point.y, hit.get("position")])
		if on_floor:
			owners[body] = true
	check(owners.size() > 1, "%s: floor sweeps reach independent static bodies" % tag)


## The Blood Pit: the arena's ground is the arena's, and nothing here went near it.
func _check_pit() -> void:
	var stage := StageScript.new()
	stage.name = "ReliefPit"
	stage.position = StageScript.centre_for(2)
	root.add_child(stage)
	stage.build("arena", 424242, 2)
	await physics_frame
	check(is_equal_approx(stage.radius, 31.0), "the pit is where it was (%.1f m)" % stage.radius)
	check(stage._relief_sites.is_empty(), "and stands no raised ground")
	check(stage.find_children("Relief_*", "", true, false).is_empty(),
		"and draws none of it")
	check(stage.find_child("PitPillars", true, false) != null, "and keeps its colonnade")
	stage.queue_free()
