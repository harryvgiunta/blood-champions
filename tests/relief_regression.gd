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
const Geo = preload("res://scripts/geo.gd")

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
	host.queue_free()


## The Briarwood: twice as far across as it was, with its high ground standing on
## it and the run's own fixtures clear of it.
func _check_wood() -> void:
	var stage := StageScript.new()
	stage.name = "ReliefWood"
	stage.position = StageScript.centre_for(0)
	root.add_child(stage)
	stage.build("wilderness", 424242, 0)
	await physics_frame
	await physics_frame
	check(is_equal_approx(stage.radius, 68.0),
		"the wood is twice as far across (%.1f m)" % stage.radius)
	check(not stage._relief_sites.is_empty(),
		"the wood stands its high ground (%d footprints)" % stage._relief_sites.size())
	var origin := Vector2(stage.global_position.x, stage.global_position.z)
	for post in stage.entry_posts(3):
		check(not stage.blocked(Vector2(post.x, post.z) - origin),
			"the party's entry post %s is clear of it" % str(Vector2(post.x, post.z) - origin))
	for slot in 4:
		var at: Vector3 = stage.reward_point(slot, 4, 3.2)
		check(not stage.blocked(Vector2(at.x, at.z) - origin, 1.0),
			"reward slot %d is clear of it" % slot)
	check(not stage.blocked(Vector2.ZERO),
		"the middle a stray body is put back on is clear of it")
	# A wave's post is the one body that arrives anywhere: it must never arrive in
	# a terrace's stone.
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var inside := 0
	for _index in 200:
		var at: Vector3 = stage.random_point(rng, 6.0)
		if stage.blocked(Vector2(at.x, at.z) - origin):
			inside += 1
	check(inside == 0, "no wave post lands inside the relief (%d of 200)" % inside)
	# The ground it stands on, found by dropping rays over the island: a deck, a
	# tower's deck and a plinth are all reachable surfaces where they say they are.
	var space := stage.get_world_3d().direct_space_state
	var deck := 0
	var tower := 0
	var plinth := 0
	for x in range(-66, 67, 2):
		for z in range(-66, 67, 2):
			var at := Vector2(float(x), float(z))
			if at.length() > 66.0:
				continue
			var y := _drop(space, at, stage.global_position.y)
			if absf(y - Relief.DECK_TOP) < 0.05:
				deck += 1
			elif absf(y - Relief.TOWER_TOP) < 0.05:
				tower += 1
			elif absf(y - Relief.HOP_TOP) < 0.05:
				plinth += 1
	check(deck > 10, "the wood has deck underfoot (%d rays)" % deck)
	check(tower > 0, "and a tower above it (%d rays)" % tower)
	check(plinth > 0, "and plinths to hop (%d rays)" % plinth)
	check(not stage._dressing.find_children("Trunk_*", "MultiMeshInstance3D", true, false).is_empty(),
		"and its trees are still planted")
	stage.queue_free()


## The Hollow Beneath: the chamber is four times the plan's area, it stands its
## own high ground out of the cave's rock, and the party lands on floor.
func _check_cave() -> void:
	var stage := StageScript.new()
	stage.name = "ReliefCave"
	stage.position = StageScript.centre_for(1)
	root.add_child(stage)
	stage.build("caves", 424242, 1)
	await physics_frame
	check(stage.is_chamber(), "the demons' island is a chamber of the Hollow")
	var room = stage._cave
	if room == null:
		check(false, "the chamber built")
		stage.queue_free()
		return
	var rect: Rect2 = room._rect
	check(maxf(rect.size.x, rect.size.y) >= 60.0,
		"the chamber is twice as far across as it was (%s)" % str(rect.size))
	check(not room._relief.is_empty(),
		"the chamber stands its high ground (%d footprints)" % room._relief.size())
	# The party lands on floor it can fight from, and no wave arrives inside a
	# terrace's stone.
	for post in room.party_posts(3):
		var plan: Vector2 = Vector2(post.x - room.global_position.x,
			post.z - room.global_position.z) + Vector2(room._offset.x, room._offset.z)
		check(bool(room._clear(plan, [])), "the party's post %s is on a fight" % str(plan))
	var rng := RandomNumberGenerator.new()
	rng.seed = 13
	var off_room := 0
	for _index in 40:
		if not stage.contains(stage.random_point(rng, 4.0)):
			off_room += 1
	check(off_room == 0, "every wave post is in the room (%d out)" % off_room)
	stage.queue_free()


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
