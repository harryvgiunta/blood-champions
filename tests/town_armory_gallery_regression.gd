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
	town = Town.new()
	root.add_child(town)
	await physics_frame
	room = town.armory
	space = town.get_world_3d().direct_space_state
	actor = town.controller.body_for_peer(1)
	check(room != null and is_instance_valid(actor), "the shipped town fields a body and a gallery")
	if room == null or actor == null:
		_finish()
		return
	var second: int = warband.enlist_player("The visitor", [town.controller.player_for_peer(1)])
	other = town.controller.spawn_player(2, second, town.spawn_posts()[1], true)
	check(other != null and other != actor, "the visitor has an independent character")
	ids = Registry.armory_ids()
	check(ids.size() == 3, "starter armory displays exactly the 3 starter kits (%d)" % ids.size())
	for id: String in State.ITEMS:
		if id not in ids:
			check(not room.service_point("armory_item:" + id).is_finite(), "no town stand for non-starter gear: " + id)
	check(not room.service_point("armory_skills").is_finite(), "no town Skill Lectern exists in the starter armory")
	var entrance: Vector3 = room.threshold_point()
	var outward: Vector3 = room.global_basis.z.normalized()
	var approach := entrance + outward * 12.0
	var inside := entrance - outward * 8.0
	var foot: Vector3 = town.service_point("armory_item:bow_twig")
	check(room.contains(foot) and not room.contains(approach) and room.contains(inside), "the open threshold separates the square from the benches")
	check(absf(entrance.y - town.global_position.y) < .15 and town.to_local(approach).length() < town.WALL_RADIUS, "the approach starts within the stockade on the hall's ground level")
	check(town.service_at(entrance).is_empty(), "crossing the doorway has no R action")
	# Stage on the square side of the stakes, then drive normal walking input.
	# The controller still steps every body, gravity, collisions and its camera.
	town.controller.input_enabled = false
	town.controller.camera_rig.yaw = room.global_rotation.y
	actor.global_position = approach + Vector3.UP * .04
	await physics_frame
	await process_frame
	await process_frame
	check(_sees_front(entrance), "the current shoulder camera can see the solid, drawn hall from the square")
	var entered := await _stride(actor, inside)
	check(entered and room.contains(actor.global_position), "the same living body walks from the square through the opening")
	if not entered:
		_finish()
		return
	await process_frame
	await process_frame
	check(room.contains(town.camera.global_position) and town.controller.body_for_peer(1) == actor, "the local shoulder and body both came through the door")
	# Give the normal approach streamer a draw per item. Do not furnish the
	# hall explicitly before measuring what the visitor actually gets.
	for frame in ids.size() + 2:
		await process_frame
	var furnished := get_node_count()
	room.prepare_room()
	check(get_node_count() == furnished, "the approaching eye already furnished the hall; preparing again adds nothing")
	# An independently created planner must yield the same positions even if
	# the first lookup is for the opposite end of the catalog.
	var plan := Gallery.new()
	town.add_child(plan)
	plan.transform = room.transform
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
		var case_box: AABB = room.global_transform.affine_inverse() * box
		check(case_box.size.x <= 1.41 and case_box.size.y <= 2.06 and case_box.size.z <= 1.01, "no specimen overhangs its case: " + id)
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
		var local_at: Vector3 = room.to_local(at)
		var aisle: Vector3 = room.to_global(Vector3(0, 0, local_at.z))
		var turn: Vector3 = room.to_global(Vector3(0, 0, room.to_local(actor.global_position).z))
		check(_walk(turn) and _walk(aisle) and _walk(at), "walk to " + id + " without colliding or crossing a floor gap")
		check(room.can_use(actor, verb), "physical reach, possession and clear R at " + id)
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
	blocker.global_transform = Transform3D(room.global_basis, actor.global_position + room.global_basis * Vector3(0, 1.05, -.75))
	await physics_frame
	await physics_frame
	var blocked: String = room.service_at(actor.global_position)
	check(blocked.begins_with("armory_item:") and not room.use(actor, blocked), "world obstruction defeats R despite unchanged planar reach")
	blocker.queue_free()
	await physics_frame
	await physics_frame
	for dummy_id in ["PracticeHide", "PracticeStraw"]:
		var dummy: Node3D = room.get_node_or_null(dummy_id)
		check(is_instance_valid(dummy), "planted range target " + dummy_id)
		if dummy != null:
			var strike := _ray(dummy.to_global(Vector3(0,1.14,5.3)), dummy.to_global(Vector3(0,1.14,-.45)), 1 | 2)
			check(not strike.is_empty() and (strike.collider == dummy or dummy.is_ancestor_of(strike.collider)), "open lane hits actual effigy " + dummy_id)
			check(room.service_at(dummy.global_position).is_empty(), "range target is not a shop service")
	await _independent_walks(approach)
	_finish()


func _independent_walks(approach: Vector3) -> void:
	if other == null: return
	var aisle: Vector3 = room.to_global(Vector3(0, 0, room.to_local(actor.global_position).z))
	check(await _stride(actor, aisle), "the local visitor walks back to the centre aisle")
	other.global_position = approach + Vector3.UP * .04
	var bay: Vector3 = room.to_global(Vector3(1.6, 0, 14))
	check(await _stride(other, room.to_global(Vector3(0, 0, 14))), "the second visitor walks in independently")
	check(await _stride(other, bay), "the second visitor steps clear of the shared doorway")
	var held := other.global_position
	check(room.contains(held), "the second visitor is standing in the hall")
	check(await _stride(actor, approach), "the local visitor walks back through the opening to the square")
	await process_frame
	await process_frame
	check(not room.contains(actor.global_position) and not room.contains(town.camera.global_position) and _sees_front(room.threshold_point()), "the same shoulder sees the hall from outside again")
	check(town.controller.body_for_peer(2) == other and other.global_position.distance_to(held) < .3, "one visitor leaving never moves the other")
	var floor_hit := _ray(held + Vector3.UP * .4, held - Vector3.UP * .5)
	check(not floor_hit.is_empty() and absf(floor_hit.position.y - room.global_position.y) < .10, "the other visitor is still on the hall floor")
	town.controller.remove_player(2)
	await process_frame
	check(town.controller.body_for_peer(2) == null and not is_instance_valid(other), "disconnect removes the guest and leaves no AI replacement")


func _sees_front(door: Vector3) -> bool:
	var eye: Camera3D = town.get_viewport().get_camera_3d()
	var facade: Vector3 = door + room.global_basis * Vector3(0, 5.4, -.6)
	if eye == null or eye != town.camera or not eye.is_position_in_frustum(facade): return false
	var hit := _ray(eye.global_position, facade)
	if hit.is_empty() or not room.is_ancestor_of(hit.collider): return false
	for mesh: MeshInstance3D in room.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null or not mesh.is_visible_in_tree(): continue
		if mesh.get_aabb().grow(.15).has_point(mesh.to_local(hit.position)): return true
	return false


## The host consumes one ordinary movement frame per physics tick. Observe
## those ticks: arriving on the right side alone would also pass after a warp.
func _stride(walker: WarbandBody, destination: Vector3) -> bool:
	var previous := walker.global_position
	var distance := previous.distance_to(destination)
	var frames := ceili((distance / 3.0 + 1.0) * Engine.physics_ticks_per_second)
	var reached := false
	for frame in frames:
		var delta := destination - walker.global_position
		var planar := Vector2(delta.x, delta.z)
		if planar.length() < .12:
			reached = true
			break
		walker.accept_network_input((planar / .65).limit_length(), false)
		await physics_frame
		var feet := walker.global_position
		if feet.distance_to(previous) > .24 or absf(feet.y - destination.y) > .2: break
		var ground := _ray(feet + Vector3.UP * .15, feet - Vector3.UP * .2)
		if ground.is_empty() or ground.normal.y < .85: break
		if walker == actor and (town.controller.body_for_peer(1) != actor or town.camera.global_position.distance_to(feet) > 8): break
		previous = feet
	walker.accept_network_input(Vector2.ZERO, false)
	await physics_frame
	return reached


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
