extends SceneTree
## godot --headless --path . --script res://tests/arena_layout_regression.gd
## Run after tools/bake_arenas.gd. Queries the mounted imported geometry and
## navigation in isolated worlds, never a procedural prediction of the floor.

const SEED := 424242
const RANK_RADIUS := 1.05
const RANK_HEIGHT := 3.05 * 1.50
const MAX_SLOPE := 35.0
const Bolt = preload("res://scripts/spell_projectile.gd")
var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("ARENA_LAYOUT_FAIL " + why)


func _vector(value: Array) -> Vector3:
	return Vector3(float(value[0]), float(value[1]), float(value[2]))


func _textured(material: Material) -> bool:
	if material is BaseMaterial3D:
		return material.albedo_texture != null and material.albedo_texture.get_width() > 1
	if material is ShaderMaterial and material.shader != null:
		for uniform in material.shader.get_shader_uniform_list():
			if int(uniform.usage) & PROPERTY_USAGE_GROUP: continue
			var value: Variant = material.get_shader_parameter(uniform.name)
			if value is Texture2D and value.get_width() > 1: return true
	return false


func _support(stage: RogueliteStage, at: Vector3, tag: String) -> Dictionary:
	check(at.is_finite(), tag + ": nonfinite post")
	if not at.is_finite(): return {}
	var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.5, at + Vector3.DOWN * 1.0, 1)
	var hit := stage.get_world_3d().direct_space_state.intersect_ray(ray)
	check(stage.floor_bodies().has(hit.get("collider")), tag + ": not supported by arena floor at " + str(at))
	if hit.is_empty(): return hit
	check(absf(hit.position.y - at.y) < RANK_RADIUS * tan(deg_to_rad(MAX_SLOPE)) + 0.2,
		tag + ": post floats above or sinks into floor")
	check(hit.normal.y >= cos(deg_to_rad(MAX_SLOPE)) - 0.01, tag + ": unwalkable floor slope")
	return hit


func _capsules(stage: RogueliteStage, posts: Array[Vector3], radius: float, height: float, tag: String) -> void:
	var capsule := CapsuleShape3D.new()
	capsule.radius = radius
	capsule.height = height
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.collision_mask = 1
	var space := stage.get_world_3d().direct_space_state
	for i in posts.size():
		var at := posts[i]
		_support(stage, at, "%s/%d" % [tag, i])
		check(stage.contains(at), tag + ": outside playable ground")
		if not at.is_finite(): continue
		query.transform.origin = at + Vector3.UP * (height * 0.5 + 0.01)
		check(space.intersect_shape(query, 1).is_empty(), tag + ": initial capsule intersects geometry at " + str(at))
		for j in i:
			check(Vector2(at.x - posts[j].x, at.z - posts[j].z).length() >= radius * 2.0 - 0.01,
				tag + ": overlapping capsules")


func _path(stage: RogueliteStage, start: Vector3, target: Vector3, tag: String) -> void:
	var region: NavigationRegion3D = stage.arena_layout.navigation
	var map := region.get_world_3d().navigation_map
	var from := NavigationServer3D.map_get_closest_point(map, start)
	var to := NavigationServer3D.map_get_closest_point(map, target)
	check(from.distance_to(start) < 1.0 and to.distance_to(target) < 1.0,
		tag + ": destination is not on navigation")
	var path := NavigationServer3D.map_get_path(map, from, to, true, region.navigation_layers)
	check(not path.is_empty(), tag + ": empty navigation path")
	if path.is_empty(): return
	check(path[0].distance_to(from) < 0.1 and path[path.size() - 1].distance_to(to) < 0.1,
		tag + ": disconnected path stops before destination")
	var capsule := CapsuleShape3D.new()
	capsule.radius = RANK_RADIUS
	capsule.height = RANK_HEIGHT
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.collision_mask = 1
	var exclusions: Array[RID] = []
	for body in stage.floor_bodies(): exclusions.append(body.get_rid())
	query.exclude = exclusions
	var space := stage.get_world_3d().direct_space_state
	for i in range(1, path.size()):
		var distance := path[i - 1].distance_to(path[i])
		var steps := maxi(1, ceili(distance / 0.75))
		for step in range(steps + 1):
			var at := path[i - 1].lerp(path[i], float(step) / steps)
			var hit := _support(stage, at, tag + " route")
			if hit.is_empty(): continue
			query.transform.origin = hit.position + Vector3.UP * (RANK_HEIGHT * 0.5 + 0.05)
			check(space.intersect_shape(query, 1).is_empty(), tag + ": ranked route crosses wall/roof")


func _mesh_contract(stage: RogueliteStage, tag: String) -> Dictionary:
	var layout = stage.arena_layout
	var floor_signature := PackedStringArray()
	var dressing_signature := PackedStringArray()
	var targets: Array[Vector3] = []
	var roof_count := 0
	var floor_count := 0
	var textured := 0
	check(layout.model.scene_file_path.get_extension().to_lower() == "glb", tag + ": no actual imported GLB instance")
	for mesh: MeshInstance3D in layout.model.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null: continue
		var floor_mesh := str(mesh.name).begins_with("Floor")
		var roof_mesh := str(mesh.name).begins_with("Roof")
		if roof_mesh and mesh.is_visible_in_tree(): roof_count += 1
		if floor_mesh: floor_count += 1
		var has_texture := false
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.get_active_material(surface)
			has_texture = has_texture or _textured(material)
			if not floor_mesh: continue
			var arrays := mesh.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			check(uv.size() == vertices.size(), tag + ": floor is missing UVs")
			if uv.size() != vertices.size(): continue
			for texel in uv:
				check(texel.is_finite(), tag + ": nonfinite UV")
			var count := indices.size() if not indices.is_empty() else vertices.size()
			for i in range(0, count - 2, 3):
				var ia := indices[i] if not indices.is_empty() else i
				var ib := indices[i + 1] if not indices.is_empty() else i + 1
				var ic := indices[i + 2] if not indices.is_empty() else i + 2
				var a: Vector3 = layout.to_local(mesh.to_global(vertices[ia]))
				var b: Vector3 = layout.to_local(mesh.to_global(vertices[ib]))
				var c: Vector3 = layout.to_local(mesh.to_global(vertices[ic]))
				var normal := (c - a).cross(b - a).normalized()
				var corners := PackedStringArray([str(a.snapped(Vector3.ONE * 0.001)), str(b.snapped(Vector3.ONE * 0.001)), str(c.snapped(Vector3.ONE * 0.001))])
				corners.sort()
				floor_signature.append(";".join(corners))
				if normal.y <= 0.01: continue # Floor side/underside faces are not walking surfaces.
				check(normal.y >= cos(deg_to_rad(MAX_SLOPE)) - 0.01, tag + ": authored floor exceeds walking slope")
				check(absf((uv[ib] - uv[ia]).cross(uv[ic] - uv[ia])) > 0.000001, tag + ": collapsed floor UV triangle")
				var centre := (a + b + c) / 3.0
				# Every sufficiently broad floor piece supplies a physical target,
				# independent of the JSON list: an omitted wing/tier cannot hide.
				if layout.ground(Vector2(centre.x, centre.z), 1.5):
					var spaced := true
					for other in targets:
						if other.distance_to(layout.to_global(centre)) < 10.0:
							spaced = false
							break
					if spaced: targets.append(layout.to_global(centre))
		if has_texture: textured += 1
		if floor_mesh: check(has_texture, tag + ": untextured imported floor")
	check(floor_count > 0 and textured > 0, tag + ": no textured authored floor")
	var groups := {}
	for stand: MultiMeshInstance3D in layout.find_children("*", "MultiMeshInstance3D", true, false):
		var mm := stand.multimesh
		if mm == null or mm.mesh == null or mm.instance_count == 0 or not stand.is_visible_in_tree(): continue
		dressing_signature.append(str([hash(mm.mesh.get_faces()), mm.instance_count, mm.mesh.get_aabb(), stand.transform]))
		var kind := str(stand.name).get_slice("_", 0)
		groups[kind] = groups.get(kind, 0) + mm.instance_count
	check(not dressing_signature.is_empty(), tag + ": no visible biome dressing")
	check((roof_count > 0) == stage.is_chamber(), tag + ": chamber roof/open sky distinction lost")
	if stage.is_sanctuary():
		for kind in ["Arch", "Skull", "Brazier", "Throne", "Chains", "Pyre"]:
			check(groups.has(kind), tag + ": missing sanctuary casting " + kind)
		for gap in [Vector2(-18, 22), Vector2(15, 32), Vector2(-19, -24), Vector2(19, -24)]:
			check(not stage.contains(stage.to_global(Vector3(gap.x, 0, gap.y))) and not layout.ground(gap),
				tag + ": magma gap accepted as ground")
		_capsules(stage, stage.entry_posts(17), 0.3, 1.9, tag + " late join")
	elif stage.is_chamber():
		check(groups.has("Shelf") and groups.has("CapCluster") and groups.has("Glowworms"),
			tag + ": missing wall shelves, floor fungi or living ceiling")
		check(groups.has("Bat") and groups.has("Moth") and groups.has("StalactiteRibbed"),
			tag + ": no lit cave life or hanging stone")
	else:
		check(groups.get("Trunks", 0) > layout.metadata.dressing_points.size() and groups.has("Hazel"),
			tag + ": no layered treeline and understory")
		check(groups.get("Grass", 0) > 2000 and groups.has("Flowers") and groups.has("Ferns"),
			tag + ": sparse or incomplete meadow on a lifted floor")
	floor_signature.sort()
	dressing_signature.sort()
	return {"floor": hash(floor_signature), "dressing": hash(dressing_signature), "targets": targets}


func _boundaries(stage: RogueliteStage, tag: String) -> void:
	var layout = stage.arena_layout
	var space := stage.get_world_3d().direct_space_state
	var sphere := SphereShape3D.new()
	sphere.radius = 0.08
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = sphere
	query.collision_mask = 1
	var tested := 0
	for mesh: MeshInstance3D in layout.model.find_children("Boundary*", "MeshInstance3D", true, false):
		var faces := mesh.mesh.get_faces()
		for i in range(0, faces.size() - 2, 3):
			var a := mesh.to_global(faces[i])
			var b := mesh.to_global(faces[i + 1])
			var c := mesh.to_global(faces[i + 2])
			var normal := (c - a).cross(b - a).normalized()
			if absf(normal.y) > 0.3: continue
			var centre := (a + b + c) / 3.0
			var ray := PhysicsRayQueryParameters3D.create(centre + normal * 0.4, centre - normal * 0.4, 1)
			var hit := space.intersect_ray(ray)
			check(not hit.is_empty() and layout.is_ancestor_of(hit.get("collider")) and not stage.floor_bodies().has(hit.get("collider")),
				tag + ": visible wall has no ray collision")
			# One-sided concave triangles reject a sphere centred on their plane.
			# Overlap from the rendered front side, as an approaching body does.
			query.transform.origin = centre + normal * sphere.radius * 0.5
			var hits := space.intersect_shape(query)
			var blocked := false
			for contact in hits:
				blocked = blocked or (layout.is_ancestor_of(contact.collider) and not stage.floor_bodies().has(contact.collider))
			check(blocked, tag + ": visible wall has no body collision")
			tested += 1
			break
	check(tested > 0, tag + ": no boundary wall tested")
	var boundary_points: Array = layout.metadata.get("boundary_points", [])
	check(not boundary_points.is_empty(), tag + ": missing boundary probes")
	for i in boundary_points.size():
		var local_point := _vector(boundary_points[i])
		var centre: Vector3 = layout.to_global(local_point + Vector3.UP)
		var mounted := false
		# Metadata marks the floor rim, not the sloped or mitered wall face.
		# Find that face physically before testing its body contact.
		for axis: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
			var ray := PhysicsRayQueryParameters3D.create(centre + axis * 0.5, centre - axis * 0.5, 1)
			var hit := space.intersect_ray(ray)
			if hit.is_empty() or not layout.is_ancestor_of(hit.get("collider")) or stage.floor_bodies().has(hit.get("collider")):
				continue
			query.transform.origin = hit.position + hit.normal * sphere.radius * 0.5
			for contact in space.intersect_shape(query):
				mounted = mounted or contact.collider == hit.collider
			if mounted: break
		check(mounted, tag + ": authored inner wall has no ray/body collision at " + str(local_point))
		# At the high-jump line rays must still see land on the far side
		# of every lip. The direction reverses on spires and bridge gaps.
		var crown := _vector(layout.metadata.dressing_points[i])
		var out := Vector3(crown.x - local_point.x, 0, crown.z - local_point.z).normalized()
		var high := centre + Vector3.UP * 6.55
		var bank := space.intersect_ray(PhysicsRayQueryParameters3D.create(high - out * 1.6, high + out * 3.0, 1))
		check(not bank.is_empty() and layout.is_ancestor_of(bank.collider), tag + ": open skyline at " + str(local_point))
		check(not stage.crowd_ground(Vector2(local_point.x, local_point.z), RANK_RADIUS), tag + ": boundary accepts an enemy post")
	var safe: Vector3 = layout.to_global(layout.marker("Safe"))
	var overhead := PhysicsRayQueryParameters3D.create(safe + Vector3.UP * 1.9, safe + Vector3.UP * 80.0, 1)
	overhead.hit_back_faces = true
	var roof := space.intersect_ray(overhead)
	check(not roof.is_empty() if stage.is_chamber() else roof.is_empty(), tag + ": cave roof/forest open sky is not physical")


func _sweep_boundary(stage: RogueliteStage, tag: String) -> void:
	var layout = stage.arena_layout
	var actor := CharacterBody3D.new()
	actor.collision_layer = 0
	actor.collision_mask = 1
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.3
	capsule.height = 1.8
	var holder := CollisionShape3D.new()
	holder.shape = capsule
	actor.add_child(holder)
	stage.add_child(actor)
	actor.global_position = stage.middle() + Vector3.UP
	await physics_frame
	await physics_frame
	var space := stage.get_world_3d().direct_space_state
	var clearance := PhysicsShapeQueryParameters3D.new()
	clearance.shape = capsule
	clearance.collision_mask = 1
	var exercised := false
	for value in layout.metadata.boundary_points:
		var centre: Vector3 = layout.to_global(_vector(value) + Vector3.UP)
		for axis: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
			var ray := PhysicsRayQueryParameters3D.create(centre + axis * 0.5, centre - axis * 0.5, 1)
			var hit := space.intersect_ray(ray)
			if hit.is_empty() or not layout.is_ancestor_of(hit.get("collider")) or stage.floor_bodies().has(hit.get("collider")):
				continue
			var inward := Vector3(hit.normal.x, 0.0, hit.normal.z).normalized()
			var start: Vector3 = layout.to_local(hit.position + inward)
			var foot := stage.floor_point(Vector2(start.x, start.z))
			if not foot.is_finite() or not stage.contains(foot): continue
			var from := Transform3D(Basis.IDENTITY, foot + Vector3.UP * capsule.height * 0.5)
			clearance.transform = from
			if not space.intersect_shape(clearance, 1).is_empty(): continue
			var collision := KinematicCollision3D.new()
			var stopped := actor.test_move(from, -inward * 2.0, collision)
			check(stopped and collision.get_collider() == hit.collider
				and collision.get_travel().length() < 1.0 and collision.get_normal().dot(inward) > 0.5,
				tag + ": walking body crossed the actual perimeter from clear floor")
			exercised = true
			break
		if exercised: break
	check(exercised, tag + ": no walkable front-side perimeter sweep exercised")
	if layout.id == "twin_islands":
		_sweep_bridge_corners(stage, actor, tag)
	actor.free()


## The west wall at (-4, 5) used to admit a player under the upper bank.
## Probe both gaps from the island side, then slide onto the middle bridge.
func _sweep_bridge_corners(stage: RogueliteStage, actor: CharacterBody3D, tag: String) -> void:
	var layout := stage.arena_layout
	var scale := float(layout.metadata.layout.get("compact_scale", 1.0))
	var space := stage.get_world_3d().direct_space_state
	actor.floor_snap_length = 0.5
	for side: float in [-1.0, 1.0]:
		for bank: float in [-1.0, 1.0]:
			var out := Vector3.RIGHT * side
			var wall := layout.to_global(Vector3(4.0 * side * scale, 1.0, 5.0 * bank * scale))
			var ray := PhysicsRayQueryParameters3D.create(wall + out, wall - out, 1)
			ray.hit_back_faces = false
			var hit := space.intersect_ray(ray)
			check(not hit.is_empty() and hit.position.distance_to(wall) < 0.01,
				tag + ": missing playable cliff face at " + str(wall))
			actor.global_position = wall + out
			var contact := actor.move_and_collide(-out * 1.5)
			check(contact != null and contact.get_normal().dot(out) > 0.99
				and absf(contact.get_travel().length() - 0.70) < 0.03,
				tag + ": player entered the cliff at " + str(wall))
			for step in 24:
				actor.velocity = Vector3.FORWARD * bank * 7.2 - out + Vector3.DOWN
				actor.move_and_slide()
			check(actor.is_on_floor() and absf(layout.to_local(actor.global_position).z) < 3.0 * scale,
				tag + ": player caught on the bridge corner at " + str(wall))


## The Ring's inner wall used to pinch a capsule between the ledge and the
## floor. A ray still hits that wall; the failure was sliding *along* it.
func _stone_passage(stage: RogueliteStage, tag: String) -> void:
	var layout := stage.arena_layout
	var actor := CharacterBody3D.new()
	actor.collision_layer = 0
	actor.collision_mask = 1
	actor.floor_snap_length = 0.5
	var holder := CollisionShape3D.new()
	actor.add_child(holder)
	stage.add_child(actor)
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = 1
	var space := stage.get_world_3d().direct_space_state
	var stones := layout.model.find_children("Cover*", "MeshInstance3D", true, false)
	for stone: MeshInstance3D in stones:
		# The Bowl's high monoliths straddle the edge of a slope. The
		# downhill heel must reach the visible meadow, not hang above it.
		var bottom := stone.get_aabb().position.y
		var gap := -INF
		for vertex: Vector3 in stone.mesh.get_faces():
			if vertex.y > bottom + 0.001: continue
			var local := layout.to_local(stone.to_global(vertex))
			var floor_y := layout.sample_height(Vector2(local.x, local.z))
			if is_finite(floor_y): gap = maxf(gap, local.y - floor_y)
		check(gap < 0.0, tag + ": daylight under " + str(stone.name))
	for size: Vector2 in [Vector2(0.30, 1.80), Vector2(0.50, 2.20), Vector2(0.40, 0.95)]:
		var capsule := CapsuleShape3D.new()
		capsule.radius = size.x
		capsule.height = size.y
		holder.shape = capsule
		holder.position.y = size.y * 0.5
		query.shape = capsule
		for stone: MeshInstance3D in stones:
			var centre := stone.to_global(stone.get_aabb().get_center())
			var floor_y := layout.sample_height(Vector2(centre.x, centre.z))
			centre.y = layout.global_position.y + (floor_y if is_finite(floor_y) else 0.0) + 0.10 + size.y * 0.5
			query.transform.origin = centre
			var filled := false
			for hit in space.intersect_shape(query):
				if hit.collider.name == str(stone.name) + "Collision": filled = true
			check(filled, "%s: %s admits a %s capsule inside the stone" % [tag, stone.name, size])
			if str(stone.name).begins_with("CoverOuterMonolith"):
				# A visible lane on the bank side must have room to walk out.
				var local := layout.to_local(centre)
				var outward := local.slide(Vector3.UP).normalized()
				var lane := local.slide(Vector3.UP) + outward * (stone.get_aabb().size.x * 0.5 + size.x + 0.1)
				actor.position = lane + Vector3.UP * (layout.sample_height(Vector2(lane.x, lane.z)) + 0.05)
				check(not actor.test_move(actor.global_transform, outward * 0.75 + Vector3.UP * 0.12),
					"%s: %s trapped between %s and the rim" % [tag, size, stone.name])
		if layout.id != "ring": continue
		var radius := float(layout.metadata.layout.central_impassable_apothem_m)
		for side in 8:
			var out := Vector3.RIGHT.rotated(Vector3.UP, side * TAU / 8.0)
			var across := out.cross(Vector3.UP)
			for direction: float in [-1.0, 1.0]:
				actor.position = out * (radius + size.x + 0.6) - across * direction * 3.5 + Vector3.UP * 0.02
				var hit := actor.move_and_collide(-out * 1.2)
				check(hit != null and hit.get_normal().dot(out) > 0.95, tag + ": broken inner face on side " + str(side))
				var start := actor.position
				for step in 56:
					actor.velocity = (across * direction - out * 0.16) * 7.2 + Vector3.DOWN * 0.45
					actor.move_and_slide()
				var travel := (actor.position - start).dot(across) * direction
				check(travel > 6.0 and actor.is_on_floor(), "%s: %s stuck on spire face %d after %.2fm" % [tag, size, side, travel])
	actor.free()


## Exercise the same physical face with a moving body and both factions' spells.
func _blocked_contact(stage: RogueliteStage, hit: Dictionary, tag: String) -> void:
	var outward: Vector3 = hit.normal
	var start: Vector3 = hit.position + outward * 1.2
	var actor := CharacterBody3D.new()
	actor.collision_layer = 0
	actor.collision_mask = 1
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.9
	var shape := CollisionShape3D.new()
	shape.shape = capsule
	actor.add_child(shape)
	stage.add_child(actor)
	var from := Transform3D(Basis.IDENTITY, start)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.transform = from
	query.collision_mask = 1
	check(stage.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty(), tag + ": approach starts obstructed")
	var collision := KinematicCollision3D.new()
	check(actor.test_move(from, -outward * 2.4, collision) and collision.get_collider() == hit.collider,
		tag + ": body walked through solid cover")
	actor.free()
	for mask: int in [1 | 2, 1 | 4]:
		var bolt := Bolt.new()
		stage.add_child(bolt)
		bolt.set_physics_process(false)
		var impacts: Array[Vector3] = []
		bolt.impacted.connect(func(_enemy: bool, at: Vector3): impacts.append(at))
		bolt.launch(start, -outward, 20.0, 10.0, [], mask, true)
		bolt._fly(0.15)
		check(not bolt.flying and impacts.size() == 1 and impacts[0].distance_to(hit.position) < 0.03,
			tag + ": direct spell passed through cover (mask %d)" % mask)
		bolt.free()


func _cover(stage: RogueliteStage, tag: String) -> void:
	var layout := stage.arena_layout
	var tested := 0
	var space := stage.get_world_3d().direct_space_state
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.9
	var approach := PhysicsShapeQueryParameters3D.new()
	approach.shape = capsule
	approach.collision_mask = 1
	for mesh: MeshInstance3D in layout.model.find_children("Cover*", "MeshInstance3D", true, false):
		var box := mesh.get_aabb()
		# Large central spires and terrace risers have their own traversal checks.
		if maxf(box.size.x, box.size.z) > 8.0: continue
		var centre := mesh.to_global(box.get_center())
		var local := layout.to_local(centre)
		var floor_y := layout.sample_height(Vector2(local.x, local.z))
		if not is_finite(floor_y): continue
		centre.y = layout.global_position.y + floor_y + 1.35
		var hit := {}
		# A rock in a cluster can have another rock against one face. Start
		# from an exposed side, not inside its neighbour's collision shape.
		for axis: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
			var reach := maxf(box.size.x, box.size.z) * 0.5 + 2.0
			var candidate := space.intersect_ray(PhysicsRayQueryParameters3D.create(centre + axis * reach, centre, 1))
			if candidate.is_empty() or str(candidate.collider.name) != str(mesh.name) + "Collision": continue
			approach.transform.origin = candidate.position + candidate.normal * 1.2
			if not space.intersect_shape(approach, 1).is_empty(): continue
			hit = candidate
			break
		check(not hit.is_empty(), tag + ": rendered boulder has no solid face reachable from open ground")
		if hit.is_empty(): continue
		_blocked_contact(stage, hit, tag + "/" + str(mesh.name))
		tested += 1
	check(tested > 0, tag + ": no interior cover exercised")


## Cast from the playable side of both wedges at every ramp corner. A
## two-sided ray would still hit a reversed face that the player sees through.
func _ramp_sides(stage: RogueliteStage, tag: String) -> void:
	var layout := stage.arena_layout
	var plan: Dictionary = layout.metadata.layout
	var space := stage.get_world_3d().direct_space_state
	for axis: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		var tier := 0 if axis.x != 0.0 else 1
		var start := float(plan.tier_apothems_m[tier][1])
		var low := float(plan.tier_heights_m[tier])
		var high := float(plan.tier_heights_m[tier + 1])
		for direction: float in [-1.0, 1.0]:
			var side := axis.cross(Vector3.UP) * direction
			var edge := axis + side * tan(PI / 8.0)
			for t: float in [0.25, 0.75]:
				var at := edge * (start + t * float(plan.ramp_run_m))
				at.y = (lerpf(low, high, t) + (low if t < 0.5 else high)) * 0.5
				var offset := side * (0.5 if t < 0.5 else -0.5)
				var ray := PhysicsRayQueryParameters3D.create(layout.to_global(at + offset), layout.to_global(at - offset), 1)
				ray.hit_back_faces = false
				var hit := space.intersect_ray(ray)
				check(not hit.is_empty() and hit.position.distance_to(layout.to_global(at)) < 0.01,
					tag + ": open ramp side at " + str(at))


func _tunnels(stage: RogueliteStage, tag: String) -> void:
	var layout := stage.arena_layout
	var tunnels: Array = layout.metadata.layout.get("tunnels", [])
	check(tunnels.size() >= 2, tag + ": cave has no connected tunnel choices")
	var space := stage.get_world_3d().direct_space_state
	for tunnel: Dictionary in tunnels:
		var start: Vector3 = layout.to_global(_vector(tunnel.start))
		var finish: Vector3 = layout.to_global(_vector(tunnel.end))
		_path(stage, start, finish, tag + " tunnel outward")
		_path(stage, finish, start, tag + " tunnel return")
		var along := start.direction_to(finish)
		var across := Vector3(-along.z, 0, along.x)
		for fraction: float in [0.25, 0.5, 0.75]:
			var at := start.lerp(finish, fraction)
			var roof := space.intersect_ray(PhysicsRayQueryParameters3D.create(
				at + Vector3.UP * 0.2, at + Vector3.UP * 12.0, 1))
			check(not roof.is_empty() and str(roof.collider.name).begins_with("Tunnel")
				and roof.position.y - at.y > RANK_HEIGHT,
				tag + ": passage lacks a physical roof above ranked head height")
		var middle := start.lerp(finish, 0.5) + Vector3.UP * 1.35
		for sign_at: float in [-1.0, 1.0]:
			var side := space.intersect_ray(PhysicsRayQueryParameters3D.create(
				middle, middle + across * sign_at * float(tunnel.width_m), 1))
			check(not side.is_empty() and str(side.collider.name).begins_with("Tunnel"),
				tag + ": passage has no solid side wall")
			if not side.is_empty(): _blocked_contact(stage, side, tag + " tunnel wall")


func _run() -> void:
	var forest_bounds := {}
	var forest_dressing := {}
	for biome: String in ["wilderness", "caves"]:
		var signatures := {}
		var shapes := ArenaLayout.IDS.size() + (1 if biome == "caves" else 0)
		for variation in shapes:
			var tag := "%s/%d" % [biome, variation]
			var viewport := SubViewport.new()
			viewport.world_3d = World3D.new()
			viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
			root.add_child(viewport)
			var stage := RogueliteStage.new()
			viewport.add_child(stage)
			stage.build(biome, SEED, variation + 1, variation)
			await physics_frame
			await physics_frame
			await physics_frame
			var layout = stage.arena_layout
			check(layout != null, tag + ": missing arena")
			if layout == null:
				viewport.free()
				continue
			var appearance := _mesh_contract(stage, tag)
			check(not signatures.has(appearance.floor), tag + ": duplicate playable shape")
			signatures[appearance.floor] = true
			if biome == "wilderness":
				forest_bounds[variation] = layout.walk_box.size
				forest_dressing[variation] = appearance.dressing
			elif not stage.is_sanctuary():
				var forest_size: Vector2 = forest_bounds[variation]
				check(layout.walk_box.size.x < forest_size.x and layout.walk_box.size.y < forest_size.y,
					tag + ": cave is not more compact than the outdoor layout")
				check(layout.walk_box.size.x > forest_size.x * 0.8 and layout.walk_box.size.y > forest_size.y * 0.8,
					tag + ": compact cave lost too much fighting space")
				check(appearance.dressing != forest_dressing.get(variation), tag + ": cave reuses forest dressing")
			var entries := stage.entry_posts(8)
			check(entries.size() == 8, tag + ": missing party posts")
			_capsules(stage, entries, 0.3, 1.9, tag + " entry")
			var rewards: Array[Vector3] = []
			for slot in 8: rewards.append(stage.reward_point(slot, 8, 7.0))
			_capsules(stage, rewards, 0.8, 2.0, tag + " rewards")
			var gates: Array[Vector3] = []
			for slot in 3: gates.append(stage.gate_point(slot, 0.7, 5.0))
			_capsules(stage, gates, 1.05, 4.0, tag + " portals")
			var safe_marker: Vector3 = layout.to_global(layout.marker("Safe"))
			_support(stage, safe_marker, tag + " authored safe marker")
			var safe: Array[Vector3] = [stage.middle()]
			check(Vector2(safe[0].x - safe_marker.x, safe[0].z - safe_marker.z).length() < 0.01,
				tag + ": recovery post ignores the authored safe point")
			_capsules(stage, safe, 0.3, 1.9, tag + " safe")
			var rng := RandomNumberGenerator.new()
			rng.seed = 77
			var enemies := stage.spread_points(rng, 24, entries)
			check(enemies.size() == 24, tag + ": missing encounter posts")
			_capsules(stage, enemies, RANK_RADIUS, RANK_HEIGHT, tag + " ranked enemies")
			for at in enemies:
				for entry in entries:
					check(Vector2(at.x - entry.x, at.z - entry.z).length() >= RANK_RADIUS + 0.3,
						tag + ": enemy overlaps party")
			_boundaries(stage, tag)
			await _sweep_boundary(stage, tag)
			if layout.id == "terraces": _ramp_sides(stage, tag)
			if biome == "wilderness":
				_cover(stage, tag)
				if layout.id in ["ring", "open_bowl"]: _stone_passage(stage, tag)
			var region := layout.navigation as ArenaNavigation
			check(region != null and region.navigation_mesh != null and region.navigation_mesh.get_polygon_count() > 0,
				tag + ": missing baked navigation")
			if region != null and region.navigation_mesh != null and not entries.is_empty():
				var deadline := Time.get_ticks_msec() + 3000
				while not region.synchronized() and Time.get_ticks_msec() < deadline:
					await physics_frame
				check(region.synchronized(), tag + ": navigation never synchronized")
				if not region.synchronized():
					viewport.free()
					continue
				var targets: Array[Vector3] = appearance.targets
				var authored: Array = layout.metadata.get("navigation_test_points", [])
				check(not authored.is_empty(), tag + ": no authored tier/bridge/wing destinations")
				for point in authored: targets.append(layout.to_global(_vector(point)))
				targets.append_array(entries)
				targets.append_array(gates)
				targets.append_array(rewards)
				targets.append_array(safe)
				targets.append_array(enemies)
				for i in targets.size(): _path(stage, entries[0], targets[i], "%s destination %d" % [tag, i])
				if stage.is_chamber(): _tunnels(stage, tag)
			viewport.free()
		check(signatures.size() == shapes, biome + ": distinct playable shapes required")
	print("ARENA_LAYOUT_REGRESSION checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
