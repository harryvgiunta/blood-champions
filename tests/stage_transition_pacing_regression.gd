extends SceneTree
## Cold + repeat cost of one real sealed chamber. No world/armory, mobs or GPU
## frame clock. Pass the room id printed by tools/stage_transition_pacing.gd
## after `--` to isolate that entry. Times are inclusive wall microseconds.

class TimedRoom extends CaveRoom:
	var spans := {}
	var props_done := 0

	func _build_shell() -> void:
		var start := Time.get_ticks_usec()
		super._build_shell()
		spans.shell = Time.get_ticks_usec() - start

	func _build_props() -> void:
		var start := Time.get_ticks_usec()
		super._build_props()
		props_done = Time.get_ticks_usec()
		spans.props = props_done - start

	func _build_relief() -> void:
		var start := Time.get_ticks_usec()
		# In CaveRoom.build the only work between these two hooks is
		# FormationStand.plant(_node) and release of its packing list.
		spans.plant_and_release = start - props_done
		super._build_relief()
		spans.relief = Time.get_ticks_usec() - start

var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		push_error(why)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var id := args[0] if not args.is_empty() else "den"
	if id not in CaveRoom.room_ids():
		push_error("Not a selectable chamber: " + id)
		quit(2)
		return
	var layout: String = RogueliteStage.Relief.VARIATIONS["caves"][CaveRoom._pool_of(id)]
	var previous := {} # keep resources, not old nodes, alive for identity comparison
	var first_post := Vector3.INF
	for visit in ["cold", "repeat"]:
		var room := TimedRoom.new()
		root.add_child(room)
		var start := Time.get_ticks_usec()
		room.build(id, CaveRoom.SEED, layout)
		var build_us := Time.get_ticks_usec() - start
		var post_start := Time.get_ticks_usec()
		var post := room.party_posts(1)[0]
		var post_us := Time.get_ticks_usec() - post_start
		var walkable := room.get_node("Room/WalkableFloor")
		var patches := walkable.get_child_count()
		var formations := room.get_node("Room/Formations")
		var cells := {}
		var rebuilt := 0
		var vertices := 0
		for child in formations.get_children():
			var view := child as MeshInstance3D
			if view == null or not view.name.begins_with("Atlas_"):
				continue
			var mesh := view.mesh as ArrayMesh
			if mesh == null:
				continue
			cells[view.name] = mesh
			var count := mesh.surface_get_array_len(0)
			vertices += count
			if visit == "repeat" and mesh.resource_path.is_empty() and previous.get(view.name) != mesh:
				rebuilt += count
		print("STAGE_ROOM ", {"id": id, "visit": visit, "build_us": build_us,
			"spans_us": room.spans, "party_post_us": post_us, "floor_patches": patches,
			"atlas_cells": cells.size(), "atlas_vertices": vertices, "rebuilt_vertices": rebuilt})
		_check(patches > 0 and post.is_finite() and vertices > 0,
			"missing floor, entry post or sparse atlas geometry in " + id)
		# Outside all CPU samples: registering a shape is not the same as a
		# party post actually having walkable contact under it.
		await physics_frame
		await physics_frame
		var ray := PhysicsRayQueryParameters3D.create(post + Vector3.UP, post + Vector3.DOWN * 3.0, 1)
		var hit := room.get_world_3d().direct_space_state.intersect_ray(ray)
		_check(not hit.is_empty() and walkable.is_ancestor_of(hit.collider),
			"entry post not supported by the mounted floor in " + id)
		if visit == "repeat":
			_check(post.is_equal_approx(first_post) and cells.size() == previous.size(),
				"repeat did not mount the same selected chamber")
			_check(rebuilt == 0, "%s: revisiting unchanged sealed stone transformed/reindexed %d vertices again" % [id, rebuilt])
		first_post = post
		previous = cells
		room.free()
	print("STAGE_TRANSITION_PACING_REGRESSION failures=", failures)
	quit(int(failures != 0))
