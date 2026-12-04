extends SceneTree
## Survey the actual campaign heightfield and a generated Hollow. Controlled
## island geometry then isolates clearance, line of sight and connected decks.
const Posts = preload("res://scripts/roguelite/admin_spawn_posts.gd")
const Director = preload("res://scripts/roguelite/run_director.gd")
const Stage = preload("res://scripts/roguelite/roguelite_stage.gd")
const PREFIX := "user://admin_posts_regression_"

var failures := 0
var checks := 0
var game
var actor: WarbandBody
var director: Director
var stage: Stage


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, detail: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("ADMIN_POSTS_FAIL  " + detail)


func run() -> void:
	var state = root.get_node("PlayerState")
	var band = root.get_node("Warband")
	var meta = root.get_node("Roguelite")
	state.save_path = PREFIX + "player.json"
	band.save_path = PREFIX + "band.json"
	meta.save_path = PREFIX + "meta.json"
	state.reset(false)
	band.reset_state()
	meta.reset(false)
	var flow = root.get_node("GameFlow")
	flow.active = false
	flow.world_start = "town"
	game = load("res://scenes/warband_world.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	for i in 600:
		if game.controller != null and not game.bodies.is_empty():
			break
		await physics_frame
	check(not game.bodies.is_empty(), "campaign has a live player")
	if not game.bodies.is_empty():
		actor = game.bodies[0]
		game.set_physics_process(false)
		actor.set_physics_process(false)
		await sync_space()
		director = game.roguelite
		town()
		# Survey without starting a wave: geometry is independent of difficulty,
		# wave budget, and which species the director will construct afterwards.
		director = Director.new()
		director.world = game
		director.run_active = true
		await island()
		await hollow()
		director.free()
	game.queue_free()
	await process_frame
	for suffix in ["player.json", "band.json", "meta.json"]:
		if FileAccess.file_exists(PREFIX + suffix):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(PREFIX + suffix))
	print("ADMIN_SPAWN_POSTS_REGRESSION checks=", checks, " failures=", failures)
	quit(1 if failures else 0)


func survey(r: float = 0.5, h: float = 1.8, count: int = 8) -> Dictionary:
	var before := actor.global_transform
	var facing: Basis = actor.rig.global_basis
	var result := Posts.plan(director, actor, r, h, count)
	check(actor.global_transform == before and actor.rig.global_basis == facing,
		"a search must never move or turn the selected player")
	var points: Array[Vector3] = result.positions
	check(bool(result.ok) == (not points.is_empty()) and points.size() <= count
		and str(result.message).contains("%d/%d" % [points.size(), count]),
		"partial and empty plans report exact counts: " + str(result.message))
	for i in points.size():
		check(flat(points[i], before.origin) < 10.01 and flat(points[i], before.origin) > r + 1.3,
			"world post is close without touching the target")
		for j in i:
			check(flat(points[i], points[j]) >= 2.0 * r + 0.59, "slot envelopes don't overlap")
	return result


func flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func sync_space() -> void:
	await physics_frame
	await physics_frame


func stand(point: Vector3, yaw := 0.0) -> void:
	actor.teleport_to(point + Vector3.UP * 0.05, yaw)


func town() -> void:
	var portal: Vector3 = game.town.service_point("roguelite_portal")
	stand(portal + Vector3.BACK * 4.6)
	var result := survey()
	check(result.ok, "there is a usable alternate beside the occupied waygate approach: " + str(result.message))
	for p: Vector3 in result.positions:
		var ray := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.4, p + Vector3.DOWN * 0.5, 1)
		var hit := actor.get_world_3d().direct_space_state.intersect_ray(ray)
		check(hit.get("collider") == game.get_node("TerrainBody"), "return contact on the campaign terrain")
		for service: StringName in Posts.SERVICES:
			var reach: float = game.town.SERVICE_REACH + (1.0 if service == &"roguelite_portal" else 0.0)
			check(flat(p, game.town.service_point(service)) >= reach + 0.5, "clear the full service ring: %s" % service)


func add_box(owner: StaticBody3D, centre: Vector3, size: Vector3) -> void:
	var holder := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	holder.shape = box
	holder.position = centre
	owner.add_child(holder)


func solid(id: String) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = id
	stage.add_child(body)
	return body


func island() -> void:
	stage = Stage.new()
	stage.position = Vector3(120, 610, -325)
	stage.radius = 28
	game.add_child(stage)
	director.stage = stage
	add_box(solid("IslandGround"), Vector3.DOWN * 0.5, Vector3(60, 1, 60))
	await sync_space()
	var origin := stage.global_position
	stand(origin, -PI * 0.5)
	var open := survey()
	check(open.positions.size() == 8, "full request fits on an unoccupied, lifted island")
	if open.ok:
		var first: Vector3 = open.positions[0]
		check(first.x > origin.x + 2.0 and absf(first.z - origin.z) < 0.1,
			"the first post follows the rig's world facing, not the body root yaw")
		check(absf(first.y - origin.y) < 0.1, "feet rest on the lifted island, not town ground")
		# Actors newly stood in this command's tick may not yet be in the broadphase.
		var occupant := WarbandBody.new()
		stage.add_child(occupant)
		occupant.global_position = first
		game.bodies.append(occupant)
		var beside := survey()
		game.bodies.erase(occupant)
		check(beside.ok, "another player blocks one slot, not the whole request")
		for p: Vector3 in beside.positions:
			check(flat(first, p) > 1.3, "keep alternate posts off the other player")
		occupant.set_meta("admin_spawn_radius", 2.25)
		game.guards.append(occupant)
		var wide := survey()
		game.guards.erase(occupant)
		check(wide.ok, "the arc can move around an existing giant")
		for p: Vector3 in wide.positions:
			check(flat(first, p) > 2.75, "honour the previous practice giant's full width")
		occupant.free()
		var portal := RogueliteProps.portal(stage, first, "arena", "THE PIT", {})
		director._props.append(portal)
		var aside := survey()
		check(aside.ok, "the island portal leaves other posts available")
		for p: Vector3 in aside.positions:
			check(flat(first, p) >= director.INTERACT_REACH + 0.5, "island portal ring stays open")
		director._props.clear()
		portal.free()
	var deck := solid("ReliefSolids")
	# Only the first strip connects to the target. There's open ground below
	# and a tempting same-height balcony on the far side of a 1.4-metre gap.
	add_box(deck, Vector3(0, 2.45, -1.4), Vector3(2.2, 0.3, 4.8))
	add_box(deck, Vector3(0, 2.45, -7.2), Vector3(2.2, 0.3, 4.0))
	add_box(deck, Vector3(0, 4.85, -2.0), Vector3(3.0, 0.25, 6.0))
	await sync_space()
	stand(origin + Vector3.UP * 2.6)
	var partial := survey(0.6, 1.8)
	check(partial.positions.size() == 1, "one connected deck post; never drop to the floor or hop the gap")
	for p: Vector3 in partial.positions:
		check(absf(p.y - origin.y - 2.6) < 0.10 and p.z >= origin.z - 3.3, "feet stay on the player's deck")
	check(not survey(1.2, 1.8).ok, "a giant cannot balance on a centre ray over two unsupported feet")
	check(not survey(0.6, 3.1).ok, "a tall rank cannot clip the roof on the very same compound RID")
	var shutter := solid("EyeShutter")
	add_box(shutter, Vector3(0, 3.8, -0.75), Vector3(5, 0.36, 0.12))
	await sync_space()
	stand(origin + Vector3.UP * 2.6)
	check(not survey(0.25, 0.6).ok, "an eye-level shutter blocks sight even with a clear hatchling route below it")
	shutter.queue_free()
	await sync_space()
	# A fighter and a small creature fit between these shoulders, but not a
	# wide form. Both are on the same RID as the support beneath the slot.
	for side: float in [-1.0, 1.0]:
		add_box(deck, Vector3(side * 1.45, 3.2, -1.5), Vector3(2.0, 1.2, 0.15))
	await sync_space()
	stand(origin + Vector3.UP * 2.6)
	check(survey(0.25, 1.0, 1).ok, "a narrow approach still admits a small form")
	check(not survey(0.6, 1.8).ok, "a broad rank cannot clear that same approach")
	for side: float in [-1.0, 1.0]:
		add_box(deck, Vector3(side * 0.27, 3.2, -1.5), Vector3(0.38, 1.2, 0.15))
	await sync_space()
	stand(origin + Vector3.UP * 2.6)
	check(not survey(0.25, 1.0).ok, "no visible-through-a-slit placement behind a wall")
	stand(origin + Vector3.UP * 12.0)
	check(not survey().ok, "refuse when there is no actual near ground, not the island datum")
	stage.queue_free()
	await sync_space()


func hollow() -> void:
	stage = Stage.new()
	game.add_child(stage)
	stage.build("caves", 424242, 1, 0)
	director.stage = stage
	await sync_space()
	var legal := 0
	var floor_tiles := stage.get_node("Dressing/CaveChamber/Room/WalkableFloor")
	for entry in stage.entry_posts(3):
		stand(entry, stage.entry_yaw())
		var result := survey(0.45, 1.5, 1)
		for p: Vector3 in result.positions:
			legal += 1
			var ray := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.2, p + Vector3.DOWN * 0.65, 1)
			var hit := actor.get_world_3d().direct_space_state.intersect_ray(ray)
			check(not hit.is_empty() and floor_tiles.is_ancestor_of(hit.collider), "Hollow post stands on a real tile")
	check(legal > 0, "Hollow party entries can reach nearby legal posts")
	stage.queue_free()
