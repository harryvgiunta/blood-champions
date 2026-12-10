extends RefCounted
## One host-side F9 request. All positions (including the returned feet) are in
## World3D space. Nothing is registered, ticked, moved, or saved by a survey.

const MAX_COUNT := 8
const RINGS := [0.0, 2.15, 4.6]
const ARC_STEPS := 8  # centre, then eight left/right pairs per ring: 51 attempts total
const SLOT_GAP := 0.6
const SKIN := 0.04
const MAX_REACH := 10.0
const SERVICES := [&"quartermaster", &"vendor_orla", &"vendor_brann",
	&"vendor_vey", &"roguelite_portal"]


## `radius` and `height` are the actual resolved rank/form envelope, not a taxon
## or difficulty guess. A partial result is usable; a refusal never supplies a
## default point. Director owns peer/possession validation and mob construction.
static func plan(director, actor: Node3D, radius: float, height: float, count: int) -> Dictionary:
	var empty: Array[Vector3] = []
	if count < 1 or count > MAX_COUNT or not is_finite(radius) or not is_finite(height) \
			or radius <= 0.0 or height <= 0.0:
		return _result(empty, count, "Invalid count or creature size.")
	if not is_instance_valid(director) or director._client:
		return _result(empty, count, "Only the host can place practice creatures.")
	if not is_instance_valid(actor) or not actor.is_inside_tree() or actor.is_queued_for_deletion() \
			or actor.get("alive") == false or actor.get("downed") == true:
		return _result(empty, count, "The selected player is not standing in this world.")
	var survey := Survey.new()
	var reason := survey.prepare(director, actor, radius, height)
	if not reason.is_empty():
		return _result(empty, count, reason)
	var posts := survey.search(count)
	return _result(posts, count, "Not enough clear, visible ground near the selected player."
		if posts.size() < count else "Clear ground near the selected player.")


static func _result(posts: Array[Vector3], requested: int, reason: String) -> Dictionary:
	return {"ok": not posts.is_empty(), "positions": posts, "requested": requested,
		"message": "%d/%d safe posts. %s" % [posts.size(), requested, reason]}


class Survey:
	var space: PhysicsDirectSpaceState3D
	var ray := PhysicsRayQueryParameters3D.new()
	var corridor := PhysicsShapeQueryParameters3D.new()
	var hull := PhysicsShapeQueryParameters3D.new()
	var approach := PhysicsShapeQueryParameters3D.new()
	var stage: RogueliteStage
	# The cave floor is tiled and its bridges share a compound with walls.
	# Never exclude a support RID from occupancy or a wall on it disappears too.
	var floor_root: Node
	var authored_floors: Array[StaticBody3D] = []
	var deck_root: Node
	var deck := false
	var ground := Vector3.INF
	var eye: Vector3
	var forward: Vector3
	var radius: float
	var height: float
	var reach_limit: float
	# (world x, y, z, horizontal reservation radius). Includes fixtures with
	# no physics and actors whose new/airborne shapes aren't at the feet yet.
	var reserved: Array[Vector4] = []
	var posts: Array[Vector3] = []

	func prepare(director, actor: Node3D, r: float, h: float) -> String:
		var world = director.world
		if not is_instance_valid(world) or not world.is_inside_tree() \
				or world.get_world_3d() != actor.get_world_3d():
			return "No active physics world for this player."
		radius = r
		height = h
		reach_limit = maxf(MAX_REACH, radius + 2.3 + float(RINGS.back()))
		space = actor.get_world_3d().direct_space_state
		if director.run_active:
			stage = director.stage as RogueliteStage
			if not is_instance_valid(stage) or not stage.is_inside_tree() or stage.is_queued_for_deletion():
				return "The island is not ready."
			authored_floors = stage.floor_bodies()
			deck_root = stage.get_node_or_null(^"ReliefSolids")
		else:
			floor_root = world.get_node_or_null(^"TerrainBody")
		if authored_floors.is_empty() and not floor_root and not deck_root:
			return "No registered walkable ground for this field."
		ray.collision_mask = 1
		ray.hit_from_inside = true
		var feet := actor.global_position
		if not feet.is_finite():
			return "No world position for the selected player."
		var anchor := probe(feet, 0.20, 3.0)
		if anchor.is_empty():
			return "No walkable ground under the selected player."
		ground = anchor.position
		deck = belongs(anchor.collider, deck_root)
		if not deck and not on_floor(anchor.collider):
			return "The selected player is not over the field's floor or a deck."
		if stage and not stage.contains(ground):
			return "The selected player is outside the island."
		var rig := actor.get("rig") as Node3D
		forward = -rig.global_basis.z if is_instance_valid(rig) else -actor.global_basis.z
		forward.y = 0.0
		if not forward.is_finite() or forward.length_squared() < 0.0001:
			return "Cannot resolve the selected player's facing."
		forward = forward.normalized()
		eye = feet + Vector3.UP * 1.45
		var shoulder := SphereShape3D.new()
		shoulder.radius = 0.28
		corridor.shape = shoulder
		corridor.collision_mask = 1
		# A line can see through a crack the fighter cannot walk through.
		# cast_motion alone ignores shapes already overlapping its start.
		corridor.transform.origin = ground + Vector3.UP * 0.65
		if not space.intersect_shape(corridor, 1).is_empty():
			return "No clear approach from the selected player."
		var cylinder := CylinderShape3D.new()
		cylinder.height = height + 2.0 * SKIN
		cylinder.radius = radius + SKIN
		hull.shape = cylinder
		hull.collide_with_areas = true
		hull.collision_mask = 1 | 2 | 4
		# The reverse sweep checks the creature's width and overhead clearance
		# all the way into fighting range. Leave the bottom few cm to the
		# support probes; a walkable bump in the cave is not a wall.
		var shoulders := CylinderShape3D.new()
		shoulders.height = cylinder.height - minf(0.22, height * 0.2)
		shoulders.radius = cylinder.radius
		approach.shape = shoulders
		approach.collision_mask = 1
		for body in world.bodies:
			reserve_node(body, 0.85)
		for guard in world.guards:
			if is_instance_valid(guard):
				reserve_node(guard, maxf(0.85, float(guard.get_meta("admin_spawn_radius", 0.85))))
		if stage:
			for prop in director._props:
				reserve_node(prop, director.INTERACT_REACH)
		else:
			var town = world.get("town")
			if is_instance_valid(town):
				for id: StringName in SERVICES:
					var extra := 1.0 if id == &"roguelite_portal" else 0.0
					reserve(town.service_point(id), town.SERVICE_REACH + extra)
				# Keep the passage free; it is a physical doorway, not a service.
				reserve(town.armory.threshold_point(), town.SERVICE_REACH)
		return ""

	func reserve_node(node, gap: float) -> void:
		if is_instance_valid(node) and node is Node3D and node.is_inside_tree() and not node.is_queued_for_deletion():
			reserve(node.global_position, gap)

	func reserve(p: Vector3, gap: float) -> void:
		if flat_gap(ground, p) <= reach_limit + radius + gap + SLOT_GAP:
			reserved.append(Vector4(p.x, p.y, p.z, gap))

	func search(count: int) -> Array[Vector3]:
		for offset: float in RINGS:
			var reach := radius + 2.3 + offset
			if reach > reach_limit:
				break
			for i in range(1 + 2 * ARC_STEPS):
				var side := ceilf(float(i) * 0.5) * (1.0 if i % 2 == 1 else -1.0)
				var dir := forward.rotated(Vector3.UP, side * (PI * 0.5 / ARC_STEPS))
				var p := ground + dir * reach
				if conflicts(p):
					continue
				var at := place(p)
				if not at.is_finite():
					continue
				posts.append(at)
				reserve(at, radius)
				if posts.size() == count:
					return posts
		return posts

	func conflicts(p: Vector3) -> bool:
		for keep in reserved:
			if absf(keep.y - p.y) <= maxf(height, 3.0) + 1.5 \
					and Vector2(keep.x - p.x, keep.z - p.z).length_squared() < pow(radius + keep.w + SLOT_GAP, 2):
				return true
		return false

	func place(p: Vector3) -> Vector3:
		# Starting on a deck must not mean a ray from above can pick another
		# deck, or that a missed rim drops all the way down to the ground floor.
		var at := surface(p, 1.25)
		if not at.is_finite():
			return Vector3.INF
		ray.from = eye
		ray.to = at + Vector3.UP * minf(height * 0.7, 1.3)
		if not space.intersect_ray(ray).is_empty():
			return Vector3.INF
		corridor.motion = at - ground
		if space.cast_motion(corridor)[0] < 1.0:
			return Vector3.INF
		# Verify connected footing across the arc: two clear endpoints and a
		# clear view are not enough to post on a neighbouring balcony over air.
		var steps := ceili(flat_gap(ground, at) / 0.65)
		var last := ground
		for i in range(1, steps):
			var along := ground.lerp(at, float(i) / steps)
			along.y = last.y
			last = surface(along, 0.46)
			if not last.is_finite():
				return Vector3.INF
		if absf(at.y - last.y) > 0.46:
			return Vector3.INF
		# Check the whole stance on the physical mesh, not just the centre
		# ray (which alone would accept the very tip of a platform). Lift to
		# its highest supporting contact; the monster settles under gravity.
		var high := at.y
		var relief := minf(0.45, radius * 0.6 + SKIN)
		for side in 8:
			var rim := at + Vector3.RIGHT.rotated(Vector3.UP, side * TAU / 8.0) * radius
			var edge := surface(rim, relief)
			if not edge.is_finite():
				return Vector3.INF
			high = maxf(high, edge.y)
		var to_player := ground - at
		at.y = high + SKIN
		hull.transform.origin = at + Vector3.UP * (height * 0.5 + SKIN)
		if not space.intersect_shape(hull, 1).is_empty():
			return Vector3.INF
		var shoulders := approach.shape as CylinderShape3D
		approach.transform.origin = at + Vector3.UP * (height + 2.0 * SKIN - shoulders.height * 0.5)
		var distance := flat_gap(ground, at)
		approach.motion = to_player * (1.0 - (radius + 0.65) / distance)
		if space.cast_motion(approach)[0] < 1.0:
			return Vector3.INF
		return at

	func probe(p: Vector3, up: float, down: float) -> Dictionary:
		ray.from = p + Vector3.UP * up
		ray.to = p - Vector3.UP * down
		var hit := space.intersect_ray(ray)
		if hit.is_empty() or hit.normal.y < 0.82 or not hit.collider is StaticBody3D:
			return {}
		return hit

	func surface(point: Vector3, band: float) -> Vector3:
		var hit := probe(point, band, band)
		if hit.is_empty() or not (belongs(hit.collider, deck_root) if deck else on_floor(hit.collider)):
			return Vector3.INF
		var at: Vector3 = hit.position
		if stage and not stage.contains(at):
			return Vector3.INF
		return at

	func on_floor(body: Node) -> bool:
		return authored_floors.has(body) or belongs(body, floor_root)

	func belongs(body: Node, support: Node) -> bool:
		return support != null and (body == support or support.is_ancestor_of(body))

	func flat_gap(a: Vector3, b: Vector3) -> float:
		return Vector2(a.x - b.x, a.z - b.z).length()
