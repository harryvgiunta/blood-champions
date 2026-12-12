extends SceneTree
## godot --path . --script res://tests/staged_geometry_regression.gd
## A real renderer additionally compares uploaded MultiMesh transforms and colors;
## the dummy renderer still exposes the per-cell counts and authored cull boxes.

const RUN_SEED := 567321788
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		push_error(why)


func _viewport() -> SubViewport:
	var viewport := SubViewport.new()
	viewport.world_3d = World3D.new()
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(viewport)
	return viewport


func _stage(viewport: SubViewport, index: int) -> RogueliteStage:
	var stage := RogueliteStage.new()
	stage.position = RogueliteStage.centre_for(index)
	viewport.add_child(stage)
	return stage


# Count only the arrival of actual geometry beneath this stage while its public
# build call is outstanding. Yielding before or after a synchronous build, or
# just creating the empty Props/Dressing containers, cannot pass this check.
func _on_mount(node: Node, stage: RogueliteStage, frames: Dictionary) -> void:
	if not stage.is_ancestor_of(node):
		return
	if ((node is MeshInstance3D and node.mesh != null)
			or (node is MultiMeshInstance3D and node.multimesh != null and node.multimesh.instance_count > 0)
			or (node is CollisionShape3D and node.shape != null)):
		var frame := Engine.get_process_frames()
		frames[frame] = int(frames.get(frame, 0)) + 1


# Compare parameters, not identities: the per-island shader duplicates and
# ground-light images are deliberately separate resources in the two worlds.
func _paint(material: Material, cache: Dictionary) -> Array:
	if material == null:
		return []
	if not cache.has(material):
		var data := [material.get_class(), material.resource_path]
		if material is ShaderMaterial and material.shader != null:
			data.append(material.shader.resource_path)
			for uniform in material.shader.get_shader_uniform_list():
				if int(uniform.usage) & PROPERTY_USAGE_GROUP:
					continue
				var value: Variant = material.get_shader_parameter(uniform.name)
				data.append([uniform.name, _texture(value, cache) if value is Texture2D else value])
		elif material is BaseMaterial3D:
			data.append_array([material.albedo_color, material.roughness, material.metallic,
				_texture(material.albedo_texture, cache), _texture(material.normal_texture, cache),
				_texture(material.ao_texture, cache), material.shading_mode, material.cull_mode])
		cache[material] = data
	return cache[material]


func _texture(texture: Texture2D, cache: Dictionary) -> Array:
	if texture == null:
		return []
	if not cache.has(texture):
		var data := [texture.resource_path, texture.get_size()]
		if texture.resource_path.is_empty() and texture is ImageTexture and DisplayServer.get_name() != "headless":
			var image := texture.get_image()
			if image != null:
				data.append(hash(image.get_data()))
		cache[texture] = data
	return cache[texture]


func _mesh(mesh: Mesh, cache: Dictionary) -> Array:
	if mesh == null:
		return []
	if not cache.has(mesh):
		var data := [mesh.get_class(), mesh.get_aabb()]
		for surface in mesh.get_surface_count():
			# Includes topology, UVs, normals and per-vertex floor/wear colors.
			data.append(hash(mesh.surface_get_arrays(surface)))
			data.append(_paint(mesh.surface_get_material(surface), cache))
		cache[mesh] = data
	return cache[mesh]


# No RIDs, resource instance IDs or engine-assigned @Node@123 names in the
# comparison. Named siblings may mount in a different order across slices.
func _geometry(node: Node, path: String, rows: Dictionary, cache: Dictionary) -> void:
	var row := [node.get_class()]
	if node is Node3D:
		row.append(node.transform)
	if node is GeometryInstance3D:
		row.append(_paint(node.material_override, cache))
	if node is MeshInstance3D:
		row.append(_mesh(node.mesh, cache))
	elif node is MultiMeshInstance3D:
		var mm: MultiMesh = node.multimesh
		if mm != null:
			var buffer := mm.buffer
			if DisplayServer.get_name() != "headless":
				_check(not buffer.is_empty() or mm.instance_count == 0, path + ": missing instance buffer")
			row.append([_mesh(mm.mesh, cache), mm.instance_count, mm.visible_instance_count,
				mm.custom_aabb, mm.transform_format, mm.use_colors, mm.use_custom_data, hash(buffer),
				node.visibility_range_end, node.visibility_range_end_margin, node.cast_shadow])
	elif node is CollisionObject3D:
		row.append([node.collision_layer, node.collision_mask])
	elif node is CollisionShape3D:
		var shape: Shape3D = node.shape
		if shape != null:
			row.append([node.disabled, shape.get_class(), shape.margin,
				hash(PhysicsServer3D.shape_get_data(shape.get_rid()))])
	rows[path] = row
	var anonymous := {}
	for child in node.get_children():
		var label := str(child.name)
		if label.begins_with("@"):
			var kind := child.get_class()
			var ordinal := int(anonymous.get(kind, 0))
			anonymous[kind] = ordinal + 1
			label = "@%s[%d]" % [kind, ordinal]
		_geometry(child, path + "/" + label, rows, cache)


func _check_floor(stage: RogueliteStage, posts: Array[Vector3], label: String) -> void:
	var floors := stage.floor_bodies()
	_check(not floors.is_empty() and posts.size() == 3, label + ": missing floor or party line")
	if floors.is_empty():
		return
	var space := stage.get_world_3d().direct_space_state
	for post in posts:
		_check(stage.contains(post), "%s: entry outside stage at %s" % [label, post])
		var ray := PhysicsRayQueryParameters3D.create(post + Vector3.UP, post + Vector3.DOWN * 2.0, 1)
		var hit := space.intersect_ray(ray)
		var owner: Node = hit.get("collider")
		_check(floors.has(owner)
			and absf(hit.position.y - post.y) < 0.6 and hit.normal.y > 0.25,
			"%s: no mounted walkable floor supporting entry %s" % [label, post])


# Probe one obstruction other than the ground. A shape node with the right
# dimensions but the wrong parent, lift or collision layer is not a blocker.
func _check_blocker(stage: RogueliteStage, biome: String, label: String) -> void:
	var body: Node3D
	var point: Vector3
	if biome == "arena":
		body = stage.get_node_or_null("PitPillars")
		point = stage.to_global(Vector3(stage.radius - 3.0, 2.4, 0.0))
	else:
		body = stage.arena_layout
		var boundary := body.find_child("Boundary*", true, false) as MeshInstance3D
		_check(boundary != null and boundary.mesh != null, label + ": missing boundary geometry")
		if boundary == null or boundary.mesh == null:
			return
		var faces := boundary.mesh.get_faces()
		_check(faces.size() >= 3, label + ": empty boundary geometry")
		if faces.size() < 3:
			return
		point = boundary.to_global((faces[0] + faces[1] + faces[2]) / 3.0)
		# Concave collision is one-sided; start just in front of its actual facet.
		var normal := (faces[2] - faces[0]).cross(faces[1] - faces[0]).normalized()
		point += boundary.global_basis * normal * 0.03
	var probe := SphereShape3D.new()
	probe.radius = 0.06
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = probe
	query.transform = Transform3D(Basis.IDENTITY, point)
	query.collision_mask = 1
	for hit in stage.get_world_3d().direct_space_state.intersect_shape(query):
		if body != null and (hit.collider == body or body.is_ancestor_of(hit.collider)):
			return
	_check(false, "%s: no mounted blocker at %s" % [label, point])


func _snapshot(stage: RogueliteStage, biome: String, index: int, label: String) -> Dictionary:
	var rows := {}
	_geometry(stage, ".", rows, {})
	_check(stage.global_position == RogueliteStage.centre_for(index) and stage.biome_id == biome
		and stage.is_chamber() == (biome == "caves" and not stage.is_sanctuary()), label + ": wrong biome/lift")
	var layout := [stage.seed_value, stage.stage_index, stage.variation_name(), stage.room_label(),
		stage.play_radius(), stage.crowd_box(4.0), stage._rng.state]
	if biome == "arena":
		_check(stage.has_node("Props/PaintedAmphitheatre") and stage.has_node("PitPillars"), label + ": missing pit")
		var space := stage.get_world_3d().direct_space_state
		# Sample between the old box chords as well as through them. The
		# physical stop has to be in front of the last visible strip of floor.
		for i in 192:
			var dir := Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 192.0)
			var edge := stage.to_global(dir * (stage.radius + stage.OUTER_DEPTH) + Vector3.UP * 2.0)
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(edge - dir * 1.7, edge, 1))
			_check(not hit.is_empty(), label + ": hole at the end of the pit band " + str(i))
	else:
		_check(stage.arena_layout != null and stage.arena_layout.model != null, label + ": missing authored arena")
		if stage.arena_layout != null:
			layout.append([stage.arena_layout.id, stage.arena_layout.metadata])
	var posts := stage.entry_posts(3)
	_check_floor(stage, posts, label)
	_check_blocker(stage, biome, label)
	var rng := RandomNumberGenerator.new()
	rng.seed = 911
	layout.append([posts, stage.entry_yaw(), stage.spread_points(rng, 12, posts), rng.state])
	for slot in 3:
		layout.append([stage.reward_point(slot), stage.gate_point(slot, 0.7, 5.0), stage.gate_yaw(slot)])
	rows["layout and RNG"] = layout
	return rows


func _compare(biome: String, expected: Dictionary, actual: Dictionary) -> void:
	_check(expected.size() == actual.size(), "%s: sync has %d rows, staged has %d" % [biome, expected.size(), actual.size()])
	for path in expected:
		if actual.get(path) != expected[path]:
			_check(false, "%s: staged output differs at %s: sync=%s staged=%s" % [biome, path, expected[path], actual.get(path)])
			return


func _case(biome: String, run_seed: int, index: int, variation: int) -> void:
	# Build staged first so a synchronous reference cannot warm its seed-specific caches.
	var viewport := _viewport()
	var stage := _stage(viewport, index)
	var frames := {}
	var observer := _on_mount.bind(stage, frames)
	await process_frame
	node_added.connect(observer)
	await stage.build_staged(biome, run_seed, index, variation)
	node_added.disconnect(observer)
	_check(frames.size() >= 2, "%s: geometry mounted on just %d process frames: %s" % [biome, frames.size(), frames])
	await physics_frame
	await physics_frame
	var actual := _snapshot(stage, biome, index, biome + " staged")
	# The same colliders must leave the private world and enter the live one.
	var posts := stage.entry_posts(3)
	var ray := PhysicsRayQueryParameters3D.create(posts[0] + Vector3.UP, posts[0] + Vector3.DOWN * 2.0, 1)
	_check(root.find_world_3d().direct_space_state.intersect_ray(ray).is_empty(), biome + ": private floor leaked into live physics")
	var private_world := viewport.world_3d
	var identity := stage.get_instance_id()
	stage.reparent(root, true)
	await physics_frame
	await physics_frame
	_check(stage.get_instance_id() == identity and stage.get_world_3d() == root.find_world_3d(), biome + ": publication replaced the staged instance")
	_check(private_world.direct_space_state.intersect_ray(ray).is_empty(), biome + ": published floor remained in private physics")
	_check_floor(stage, posts, biome + " published")
	_check_blocker(stage, biome, biome + " published")
	stage.free()
	viewport.free()
	viewport = _viewport()
	stage = _stage(viewport, index)
	stage.build(biome, run_seed, index, variation)
	await physics_frame
	await physics_frame
	_compare(biome, _snapshot(stage, biome, index, biome + " sync"), actual)
	viewport.free()
	print("STAGED_GEOMETRY ", biome, " mount_frames=", frames.size(), " output_rows=", actual.size())


class TeardownErrors extends Logger:
	var messages := PackedStringArray()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor: bool, type: int, _traces: Array[ScriptBacktrace]) -> void:
		if type != Logger.ERROR_TYPE_WARNING:
			messages.append("%s:%d %s: %s %s" % [file, line, function, code, rationale])


func _publish_when_ready(stage: RogueliteStage, published: Array) -> void:
	await stage.build_staged("wilderness", RUN_SEED, 2, 1)
	published.append(true)


func _cancel() -> void:
	var viewport := _viewport()
	var stage := _stage(viewport, 2)
	var frames := {}
	var observer := _on_mount.bind(stage, frames)
	var published := []
	await process_frame
	node_added.connect(observer)
	_publish_when_ready(stage, published) # Do not await a continuation we intend to destroy.
	var deadline := Time.get_ticks_msec() + 30000 # Stalled coroutine guard, not a pacing threshold.
	while frames.is_empty() and published.is_empty() and Time.get_ticks_msec() < deadline:
		await process_frame
	node_added.disconnect(observer)
	_check(not frames.is_empty() and published.is_empty(), "cancellation did not intercept a partial build")
	var errors := TeardownErrors.new()
	OS.add_logger(errors)
	var stage_id := stage.get_instance_id()
	viewport.free() # Between slices, not reentrantly from inside add_child().
	for tick in 4:
		await process_frame
	OS.remove_logger(errors)
	_check(not is_instance_id_valid(stage_id) and published.is_empty(), "destroyed stage reached its caller's publish path")
	_check(errors.messages.is_empty(), "staged viewport teardown: " + "; ".join(errors.messages))


func _run() -> void:
	await _case("wilderness", RUN_SEED, 2, 1)
	await _case("caves", RUN_SEED, 3, 2)
	await _case("caves", RUN_SEED, 1, ArenaLayout.SANCTUARY)
	await _case("arena", RUN_SEED + 1, 4, 0)
	await _cancel()
	print("STAGED_GEOMETRY_REGRESSION failures=", failures)
	quit(int(failures != 0))
