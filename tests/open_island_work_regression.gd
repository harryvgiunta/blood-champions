extends SceneTree
## CPU spans, not frame times. The first wood and pit of the original gate replay
## both stand on lift 0, variation 0. Run on a display to read MultiMesh buffers.
const RUN_SEED := 567321788
## Pass -- --reference on the original Windows Compatibility setup to also
## compare uploaded buffers, grown cull boxes and final RNG to the old export.
const REFERENCE_DIGEST := {"wilderness": 1896292083, "arena": 2105528683}

class TimedIsland extends RogueliteStage:
	var spans := {}
	var wood_end := 0

	func _build_floor(data: Dictionary) -> void:
		var start := Time.get_ticks_usec()
		super._build_floor(data)
		spans.floor = Time.get_ticks_usec() - start

	func _build_boundary(data: Dictionary) -> void:
		var start := Time.get_ticks_usec()
		super._build_boundary(data)
		spans.boundary = Time.get_ticks_usec() - start

	func _build_relief() -> void:
		var start := Time.get_ticks_usec()
		super._build_relief()
		spans.relief = Time.get_ticks_usec() - start

	func _build_wood(data: Dictionary) -> void:
		var start := Time.get_ticks_usec()
		super._build_wood(data)
		wood_end = Time.get_ticks_usec()
		spans.wood = wood_end - start

	func _build_pit(data: Dictionary) -> void:
		var start := Time.get_ticks_usec()
		_props.child_entered_tree.connect(func(_node): spans.amphitheatre = Time.get_ticks_usec() - start, CONNECT_ONE_SHOT)
		super._build_pit(data)
		spans.pit_total = Time.get_ticks_usec() - start

	func _dress_pit() -> void:
		var start := Time.get_ticks_usec()
		super._dress_pit()
		spans.pit_dressing = Time.get_ticks_usec() - start

	func _build_litter(data: Dictionary) -> void:
		var start := Time.get_ticks_usec()
		if wood_end: spans.landmark = start - wood_end
		super._build_litter(data)
		spans.litter = Time.get_ticks_usec() - start

	func _scatter_ground_cover(data: Dictionary) -> void:
		var start := Time.get_ticks_usec()
		super._scatter_ground_cover(data)
		spans.cover = Time.get_ticks_usec() - start

var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		push_error(why)

func _check_plane() -> void:
	# An unrestricted slope accepts every finite point, including a flat lift.
	# Compare the production collector with ordinary slope checks on that plane.
	var calls := [0]
	var ground := func(p: Vector2) -> Vector3:
		calls[0] += 1
		return Vector3(p.x, 620, p.y)
	var cfg := {"count": 4939, "radius": 68.0, "density_falloff": Vector2.ONE}
	var rng := RandomNumberGenerator.new()
	rng.seed = RUN_SEED
	var reference := GrassField._collect(rng, cfg, Vector2.ZERO, ground, Callable(), Callable(), Transform3D.IDENTITY)
	var end_state := rng.state
	cfg.max_slope = 90.0
	calls[0] = 0
	rng.seed = RUN_SEED
	var start := Time.get_ticks_usec()
	var flat := GrassField._collect(rng, cfg, Vector2.ZERO, ground, Callable(), Callable(), Transform3D.IDENTITY)
	print("OPEN_PLANE ", {"collect_us": Time.get_ticks_usec() - start, "probes": calls[0], "accepted": flat.size()})
	_check(flat == reference and flat.size() == cfg.count and rng.state == end_state, "Plane shortcut changed clumps or RNG")
	_check(calls[0] == flat.size(), "Took four redundant slope probes per clump on an unrestricted plane")

	# The old batch sorted globally by X, Z, Y and tint before partitioning.
	# Compare the fast path to that exact order, including per-cell cull bounds.
	var expected := flat.duplicate()
	expected.sort_custom(WorldScatter._instance_before)
	var mesh := BoxMesh.new()
	var a := Node3D.new()
	var b := Node3D.new()
	WorldScatter.batch(a, "Stand", mesh, null, expected, 16.0, {"sort": false})
	start = Time.get_ticks_usec()
	WorldScatter.batch(b, "Stand", mesh, null, flat, 16.0)
	print("OPEN_BATCH ", {"sort_pack_us": Time.get_ticks_usec() - start, "chunks": b.get_child_count()})
	_check(a.get_child_count() == b.get_child_count(), "Changed cell count")
	for i in mini(a.get_child_count(), b.get_child_count()):
		var ref := a.get_child(i) as MultiMeshInstance3D
		var got := b.get_child(i) as MultiMeshInstance3D
		_check(ref.name == got.name and ref.multimesh.buffer == got.multimesh.buffer and
			ref.multimesh.custom_aabb == got.multimesh.custom_aabb, "Changed stand " + str(ref.name))
	a.free()
	b.free()

# Outside the timing sample: the saved surface must still describe the current
# arena radius, not just be a non-empty resource at the expected path.
func _check_shell(saved: ArrayMesh, radius: float) -> void:
	var recipe = load("res://scripts/roguelite/blood_pit_art.gd").new()
	var fresh: ArrayMesh = recipe.make_mesh(radius, RogueliteStage.OUTER_DEPTH)
	_check(saved.get_surface_count() == 1 and saved.get_aabb() == fresh.get_aabb() and
		saved.surface_get_arrays(0) == fresh.surface_get_arrays(0), "Rebake the amphitheatre: geometry differs from its recipe")
	var paint := saved.surface_get_material(0) as ShaderMaterial
	var reference := fresh.surface_get_material(0) as ShaderMaterial
	_check(paint != null and paint.shader == reference.shader and
		paint.get_shader_parameter("grain") == reference.get_shader_parameter("grain"), "Amphitheatre paint or grain changed")

func _run() -> void:
	_check_plane()
	var sky := WorldEnvironmentKit.new()
	root.add_child(sky)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.look_at_from_position(RogueliteStage.centre_for(0) + Vector3(0, 3, 14), RogueliteStage.centre_for(0))
	var windthrow: Mesh
	var trees := {}
	var signatures := {}
	for visit in 2:
		for place in ["wilderness", "arena"]:
			_check(ResourceLoader.has_cached("res://assets/world/skies/%s.png" % ("briarwood" if place == "wilderness" else "blood_pit")),
				"lighting the first gate must not open its panorama on the transition frame")
			var stage := TimedIsland.new()
			root.add_child(stage)
			var start := Time.get_ticks_usec()
			stage.build(place, RUN_SEED, 0, 0)
			var built := Time.get_ticks_usec()
			stage.apply_lighting(sky)
			var lit := Time.get_ticks_usec()
			var signature := PackedInt64Array()
			var grass := 0
			var trunks := 0
			var rebuilt := 0
			for stand: MultiMeshInstance3D in stage.get_node("Dressing").find_children("*", "MultiMeshInstance3D", true, false):
				var mm := stand.multimesh
				signature.append_array(PackedInt64Array([hash(str(stand.name)), mm.instance_count,
					hash(mm.buffer), hash(mm.custom_aabb), hash(stand.visibility_range_end), stand.cast_shadow]))
				if str(stand.name).begins_with("Grass_"): grass += mm.instance_count
				if "Trunk_" in str(stand.name):
					trunks += mm.instance_count
					if trees.has(stand.name) and trees[stand.name] != mm.mesh: rebuilt += 1
					trees[stand.name] = mm.mesh
			var art := stage.get_node_or_null("Props/PaintedAmphitheatre") as MeshInstance3D
			if place == "arena":
				_check(art != null and art.mesh != null and not art.mesh.resource_path.is_empty(), "Gate triangulated the fixed amphitheatre at runtime")
				if visit == 1 and art != null and art.mesh is ArrayMesh and not art.mesh.resource_path.is_empty():
					_check_shell(art.mesh as ArrayMesh, stage.radius)
			else:
				var oak: Mesh = stage.get_node("BriarWindthrow").mesh
				if visit: _check(windthrow == oak, "Rebuilt the run's same windthrow mesh")
				windthrow = oak
			signature.append(stage._rng.state)
			var digest := hash(signature)
			if "--reference" in OS.get_cmdline_user_args():
				_check(digest == REFERENCE_DIGEST[place], "Different scatter buffers, bounds, LOD or RNG from the original " + place)
			print("OPEN_ISLAND ", {"place": place, "visit": visit, "build_us": built - start, "light_us": lit - built,
				"spans_us": stage.spans, "grass": grass, "trunks": trunks, "rebuilt_templates": rebuilt, "digest": digest})
			_check(grass == (181 if place == "arena" else 4939) and trunks == (42 if place == "arena" else 236), "Changed seeded tree/grass population")
			_check(rebuilt == 0, "Rebuilt %d same-run tree templates at %s" % [rebuilt, place])
			if signatures.has(place): _check(signatures[place] == digest, "Repeat changed stand buffers/bounds or stage RNG")
			signatures[place] = digest
			await RenderingServer.frame_post_draw # Let the sky and stand actually render before freeing them.
			stage.free()
	sky.free()
	camera.free()
	await process_frame
	await RenderingServer.frame_post_draw
	await root.get_node("Audio").finish_playback()
	print("OPEN_ISLAND_REGRESSION failures=", failures)
	quit(int(failures != 0))
