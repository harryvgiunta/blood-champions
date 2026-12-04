extends SceneTree
## Walk a real fielded body down every aisle. Measure the drawn surfaces, their
## support and sight lines in the physical room; no asserted layout metadata.
const Town = preload("res://scripts/warband/town_hub.gd")
const Gallery = preload("res://scripts/warband/town_armory.gd")
const State = preload("res://scripts/player_state.gd")
const Registry = preload("res://scripts/roguelite/weapon_registry.gd")

var failures := 0
var checks := 0
var town
var room
var actor: CharacterBody3D
var other: CharacterBody3D
var space: PhysicsDirectSpaceState3D
var bounds := {}
var solids: Array[AABB] = []
var ids: Array = []

func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("GALLERY_FAIL " + message)


func _run() -> void:
	var state = root.get_node("PlayerState")
	var warband = root.get_node("Warband")
	state.save_path = "user://gallery_purse_test.json"
	state.reset(false)
	warband.save_path = "user://gallery_warband_test.json"
	warband.reset_state()
	warband.seed_starting_band()
	var second: int = warband.add_mercenary("The visitor", {"main": "bow_long"})
	town = Town.new()
	root.add_child(town)
	await physics_frame
	room = town.armory
	space = town.get_world_3d().direct_space_state
	actor = town.controller.active_body(1)
	check(room != null and is_instance_valid(actor), "the shipped town fields a body and a gallery")
	if room == null or actor == null:
		_finish()
		return
	check(town.controller.activate(2, second).ok, "second soul takes its own mercenary")
	other = town.controller.active_body(2)
	ids = State.ITEMS.keys()
	for id in Registry.all_ids():
		if not ids.has(id): ids.append(id)
	ids.sort()
	var entrance: Vector3 = town.service_point("armory_enter")
	var foot: Vector3 = town.service_point("armory_item:bow_long")
	check(room.contains(foot) and not room.contains(entrance), "room address and threshold resolve before furnishing")
	check(room.get_child_count() == 0 and not room.visible, "neither route lookup nor a town frame builds exhibits")
	check(not room.use(actor, "armory_enter"), "cannot open the door from the spawn fire")
	# Move from the square side of the entrance to the real shell's foot point.
	var facade: Node3D = town.get_node("VeyArmoury")
	actor.global_position = entrance - facade.global_basis.z * 1.65 + Vector3.UP*.045
	check(_walk(entrance), "unobstructed physical approach to the exterior door")
	var anchor: Vector3 = actor.get("spawn_point")
	check(room.use(actor, "armory_enter"), "G at the threshold carries the existing actor")
	await physics_frame
	await physics_frame
	check(room.visible and room.contains(actor.global_position) and actor.get("spawn_point") == anchor, "visible local gallery; return/revive post remains on safe ground")
	check(town.camera.global_position.distance_to(actor.global_position) < 12, "carried camera is in the room, not moving through the sky")
	if not room.visible or not room.contains(actor.global_position):
		_finish()
		return
	var count: int = room.get_child_count(true)
	room.prepare_room()
	check(room.get_child_count(true) == count, "preparing the room twice leaves the scene intact")
	# An independently created planner must yield the same positions even if
	# the first lookup is for the opposite end of the catalog.
	var plan := Gallery.new()
	town.add_child(plan)
	plan.setup(town, room.entrance)
	for i in range(ids.size() - 1, -1, -1):
		var verb: String = "armory_item:" + str(ids[i])
		check(plan.service_point(verb).is_equal_approx(room.service_point(verb)), "deterministic foot position: " + verb)
	check(plan.get_child_count() == 0, "planning a route loads no second gallery")
	plan.free()

	var specimens := {}
	for branch in room.find_children("*", "Node3D", true, false):
		if branch.has_meta("item_id") and branch.has_meta("display_bounds"):
			var key := str(branch.get_meta("item_id"))
			check(not specimens.has(key), "only one specimen for " + key)
			specimens[key] = branch
	check(specimens.size() == ids.size(), "physical catalog count %d/%d" % [specimens.size(), ids.size()])
	for id: String in ids:
		if not specimens.has(id):
			check(false, "missing item: " + id)
			continue
		var specimen: Node3D = specimens[id]
		var box := _measure(specimen)
		bounds[id] = box
		check(box.has_volume() and box.get_longest_axis_size() > .045, "visible solid geometry: " + id)
		var pivot: Vector3 = specimen.global_position
		check(absf(box.position.y-pivot.y) < .009 and Vector2(box.get_center().x-pivot.x,box.get_center().z-pivot.z).length() < .015, "centred on real lowest point: " + id)
		check(box.size.x <= 1.41 and box.size.y <= 2.06 and box.size.z <= 1.01, "no specimen overhangs its case: " + id)
		var support := _ray(pivot + Vector3.UP*.055, pivot - Vector3.UP*.09)
		check(not support.is_empty() and absf(support.position.y - box.position.y) < .015, "stands on physical pedestal: " + id)
		for earlier in solids:
			check(not earlier.intersects(box), "specimens do not overlap: " + id)
		solids.append(box)

	# Move under physical collision, never teleport between samples. Stay a few
	# cm over the support so resting CharacterBody skin is not a horizontal wall.
	actor.global_position += Vector3.UP*.045
	for id: String in ids:
		if not bounds.has(id): continue
		var verb := "armory_item:" + id
		var at: Vector3 = room.service_point(verb)
		var aisle := Vector3(room.global_position.x, at.y, at.z)
		check(_walk(Vector3(aisle.x, at.y, actor.global_position.z)) and _walk(aisle) and _walk(at), "walk to " + id + " without colliding or crossing a floor gap")
		check(room.can_use(actor, verb), "physical reach, possession and clear G at " + id)
		check(not room.prompt_line(actor).is_empty(), "nearby selection hint: " + id)
		check(room.service_at(at+Vector3.UP*1.15).is_empty(), "no selection over another floor: " + id)
		var eye := actor.global_position + Vector3.UP * 1.54
		var centre: Vector3 = bounds[id].get_center()
		check(_ray(eye, centre).is_empty(), "sight to real geometry, not just to its service point: " + id)
		for other_id in bounds:
			if other_id != id and (bounds[other_id] as AABB).intersects_segment(eye, centre) != null:
				check(false, "%s hides %s from its visitor" % [other_id, id])
	# Insert a temporary solid between the visitor and the last shelf. Range
	# alone still matches, but the use must be rejected by world geometry.
	var blocker := StaticBody3D.new()
	var panel := BoxShape3D.new()
	panel.size = Vector3(1.65, 2.10, .09)
	var shape := CollisionShape3D.new()
	shape.shape = panel
	blocker.add_child(shape)
	town.add_child(blocker)
	blocker.global_position = actor.global_position + Vector3(0, 1.05, -.75)
	await physics_frame
	await physics_frame
	var blocked: String = room.service_at(actor.global_position)
	check(blocked.begins_with("armory_item:") and not room.use(actor, blocked), "world obstruction defeats G despite unchanged planar reach")
	blocker.queue_free()
	await physics_frame
	await physics_frame
	for dummy_id in ["PracticeHide", "PracticeStraw"]:
		var dummy: Node3D = room.get_node_or_null(dummy_id)
		check(is_instance_valid(dummy), "planted range target " + dummy_id)
		if dummy != null:
			var strike := _ray(dummy.global_position + Vector3(0,1.14,5.3),dummy.global_position + Vector3(0,1.14,-.45), 1 | 2)
			check(not strike.is_empty() and (strike.collider == dummy or dummy.is_ancestor_of(strike.collider)), "open lane hits actual effigy " + dummy_id)
			check(room.service_at(dummy.global_position).is_empty(), "range target is not a shop service")
	await _split_floor(entrance)
	_finish()


func _split_floor(door: Vector3) -> void:
	if other == null: return
	other.global_position = door + Vector3.UP*.04
	check(room.travel(other,"armory_enter"), "second visitor crosses the authority's door")
	var held: Vector3 = other.global_position
	var departure: Vector3 = room.service_point("armory_exit")
	actor.global_position = departure + Vector3.UP*.04
	check(room.use(actor,"armory_exit"), "local visitor leaves through the south door")
	await physics_frame
	await physics_frame
	check(not room.visible and not room.contains(actor.global_position), "render gallery only for inside local eye")
	check(room.contains(other.global_position) and other.global_position.distance_to(held)<.3 and town.controller.active_body(2)==other, "one exit never moves or unseats the other soul")
	var floor_hit := _ray(held+Vector3.UP*.4,held-Vector3.UP*.5)
	check(not floor_hit.is_empty() and absf(floor_hit.position.y - room.global_position.y) < .10, "floor collision persists in hidden room")
	check(town.camera.global_position.distance_to(actor.global_position) < 12, "camera returns with this body's transfer")
	# Simulate a peer leaving the seat while still inside. Its body now belongs
	# to AI, not to anyone else's eye; it must wind up on the square as itself.
	town.controller._release_peer(2, "disconnected")
	await physics_frame
	await physics_frame
	check(not room.contains(other.global_position) and other.global_position.distance_to(door) < 2.1, "abandoned body returned to ground-level door")
	check(town.controller.active_body(1)==actor and not actor.has_meta(&"in_armory") and not other.has_meta(&"in_armory"), "no leaked room ownership after exit and release")


func _measure(specimen: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for part: MeshInstance3D in specimen.find_children("*", "MeshInstance3D", true, false):
		if not part.is_visible_in_tree() or part.mesh == null: continue
		var at := part.global_transform
		for surface in part.mesh.get_surface_count():
			var vertices: PackedVector3Array = part.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			for v in vertices:
				var p := at * v
				box = AABB(p, Vector3.ZERO) if first else box.expand(p)
				first = false
	return box


func _ray(a: Vector3, b: Vector3, mask := 1) -> Dictionary:
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, mask))


func _walk(destination: Vector3) -> bool:
	var start := actor.global_position
	var motion := Vector3(destination.x-start.x, 0, destination.z-start.z)
	var samples := ceili(motion.length() / .65)
	for i in range(1, samples+1):
		var p := start + motion * (float(i)/samples)
		var support := _ray(p + Vector3.UP*.24, p - Vector3.UP*.25)
		if support.is_empty() or support.normal.y < .85 or absf(support.position.y - destination.y) > .16:
			return false
	return motion.is_zero_approx() or actor.move_and_collide(motion) == null


func _finish() -> void:
	town.queue_free()
	print("TOWN_ARMORY_GALLERY_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
