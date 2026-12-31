extends SubViewport
## One chosen island. The caller takes the completed stage by reparenting it;
## everything else (including the warm eye and its air) belongs to this viewport.

const FAMILY_CHUNK := 32 # also spread first submissions of distinct meshes sharing a material
const MAX_SURFACE_DRAWS := 24
const WARM_WIDTH := 384
const CROWD_LAYER := 1 << 19 # only the private eye sees these submissions
const CROWD_BATCH := 6 # A single outfit can introduce several different lit material programs.
signal _work_frame

var stage: RogueliteStage
var phase: String = "Reading"
var _held: Array[Resource] = []
var _saved_layers: Dictionary[GeometryInstance3D, int] = {}
var _crowd_seen := {}
var _lamp_layers: Dictionary[Light3D, int] = {}


## A threaded request has no cancel verb. Keep its *ticket*, not the viewport or
## the stage, alive across a scene change. Submit at most one cold read at once;
## even a texture's first upload gets to see render frames before we collect it.
class ChosenReads extends Node:
	signal finished
	var gate: SubViewport
	var files: PackedStringArray
	var held: Array[Resource]
	var _next := 0
	var _pending := ""

	func _process(_delta: float) -> void:
		if not _pending.is_empty():
			var status := ResourceLoader.load_threaded_get_status(_pending)
			if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				return
			if status != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
				var result := ResourceLoader.load_threaded_get(_pending)
				if result != null:
					held.append(result)
			_pending = ""
		if not is_instance_valid(gate) or not gate.is_inside_tree() or gate.is_queued_for_deletion():
			queue_free()
			return
		while _next < files.size():
			var path := files[_next]
			_next += 1
			if ResourceLoader.has_cached(path):
				held.append(ResourceLoader.get_cached_ref(path))
			elif ResourceLoader.load_threaded_request(path) == OK:
				_pending = path
				return
			# On failure the normal stage loader still owns the diagnostic/fallback.
		set_process(false)
		finished.emit()
		queue_free()

	func _exit_tree() -> void:
		# Only engine shutdown removes this node with a ticket still in flight.
		# On gate cancellation it continues polling, never joining a busy load.
		if not _pending.is_empty():
			ResourceLoader.load_threaded_get(_pending)


func _init() -> void:
	world_3d = World3D.new() # own_world_3d can duplicate an assigned world
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	gui_disable_input = true
	size = Vector2i(WARM_WIDTH, 240)


func prepare(biome: String, run_seed: int, index: int, variation: int, floor_number: int, target_loop: int = 0) -> void:
	var tree := get_tree()
	# The caller may have attached us while its scene was still entering tree.
	await _next_frame()
	if not _live():
		return
	var reads := ChosenReads.new()
	reads.process_mode = Node.PROCESS_MODE_ALWAYS
	reads.gate = self
	reads.files = _chosen_files(biome, variation, target_loop)
	reads.held = _held
	tree.root.add_child(reads)
	await reads.finished
	await _next_frame()
	if not _live():
		return
	phase = "Raising"
	stage = RogueliteStage.new()
	stage.name = "RogueliteIsland"
	stage.floor_number = floor_number
	stage.position = RogueliteStage.centre_for(index)
	add_child(stage)
	await stage.build_staged(biome, run_seed, index, variation)
	if not _live():
		return
	phase = "Lighting"
	await _next_frame()
	if not _live():
		return
	if _drawable():
		await _warm_entry()
	if not _live():
		return
	phase = "Ready"


func _chosen_files(biome: String, variation: int, target_loop: int = 0) -> PackedStringArray:
	var files := PackedStringArray()
	if biome != "arena":
		var id := ArenaLayout.asset_id(biome, variation)
		files.append(ArenaLayout.DIR + id + ".glb")
		files.append(ArenaLayout.DIR + id + "_navigation.res")
	var layers := PackedStringArray(["terrain_noise"])
	# Loop 1+ mixes cross-biome invasions and roaming bosses across all 5 realms:
	# preload every native faction's character models cleanly so zero hitch occurs.
	if target_loop >= 1:
		const LoopSanctuaryArt := preload("res://scripts/sanctuary_mob_visual.gd")
		const LoopTidebornArt := preload("res://scripts/tideborn_mob_visual.gd")
		const LoopFrostboundArt := preload("res://scripts/frostbound_mob_visual.gd")
		for path: String in LoopSanctuaryArt.MODELS.values():
			if not files.has(path): files.append(path)
		for path: String in LoopTidebornArt.MODELS.values():
			if not files.has(path): files.append(path)
		for path: String in LoopFrostboundArt.MODELS.values():
			if not files.has(path): files.append(path)
	if biome == "sanctuary":
		const SanctuaryArt := preload("res://scripts/sanctuary_mob_visual.gd")
		for path: String in SanctuaryArt.MODELS.values(): files.append(path)
		for key in ArenaLayout.Sanctuary.MAPS:
			files.append(ArenaLayout.Sanctuary.DIR + key + ".png")
		for channel in ["albedo", "normal", "orh"]:
			files.append(CaveKit.DIR + "textures/cave_basalt_" + channel + ".png")
		layers.append_array(PackedStringArray(["rock", "rock_n", "granite", "granite_n", "flame",
			"stone_blocks", "bone", "bone_n"]))
	elif biome == "drowned_causeway":
		const TidebornArt := preload("res://scripts/tideborn_mob_visual.gd")
		for path: String in TidebornArt.MODELS.values(): files.append(path)
		for key in ArenaLayout.Causeway.MAPS:
			files.append(ArenaLayout.Causeway.DIR + key + ".png")
		files.append(ArenaLayout.Causeway.SKY_PATH)
		layers.append_array(PackedStringArray(["water_normal", "rock", "granite", "granite_n", "flame"]))
	elif biome == "pale_gorge":
		const FrostboundArt := preload("res://scripts/frostbound_mob_visual.gd")
		for path: String in FrostboundArt.MODELS.values(): files.append(path)
		for stem in ["snow_ice", "glacier_wall", "chasm_rock", "monolith"]:
			for ch in ["albedo", "normal", "orm"]:
				files.append(ArenaLayout.Gorge.DIR + stem + "_" + ch + ".png")
		files.append(ArenaLayout.Gorge.DIR + "ice_scratches.png")
		files.append(ArenaLayout.Gorge.SKY_PATH)
	elif biome != "caves":
		# The title's threaded world load normally already holds these panoramas.
		var sky: Texture2D = WorldEnvironmentKit.OUTDOORS[biome].sky
		files.append(sky.resource_path)
		layers.append_array(PackedStringArray(["terrain_dirt", "terrain_rock"]))
		if biome == "wilderness":
			layers.append_array(PackedStringArray(["terrain_dirt_n", "terrain_rock_n",
				"terrain_grass", "terrain_grass_n", "terrain_litter", "terrain_litter_n",
				"granite", "granite_n", "flowers", "fern", "grass_meadow", "bark_birch",
				"bark_birch_n", "leaves_birch", "leaves_amber", "bark_oak", "bark_oak_n",
				"bark_pine", "bark_pine_n", "bark_dead", "bark_dead_n", "leaves_broadleaf", "needles_pine"]))
	for layer in layers:
		files.append(TextureLibrary.TEXTURE_DIR + layer + ".png")
	if biome == "arena":
		files.append(RogueliteStage.PIT_SHELL)
	# Biome dressing loads only the shared kit and materials this shape uses.
	return files


# The tree outlives an abandoned door. Resume on our own signal so freeing
# the viewport also drops the continuation, even on the first reading frame.
func _next_frame() -> void:
	get_tree().process_frame.connect(_resume_frame, CONNECT_ONE_SHOT)
	await _work_frame


func _resume_frame() -> void:
	if _live():
		_work_frame.emit()


func _live() -> bool:
	var owner_node: Node = self
	while owner_node != null:
		if owner_node.is_queued_for_deletion():
			return false
		owner_node = owner_node.get_parent()
	return is_inside_tree()


func _drawable() -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	var window := get_window()
	return is_instance_valid(window) and window.can_draw()


func _set_view() -> Camera3D:
	var source := get_parent().get_viewport()
	var extent := source.get_visible_rect().size
	if extent.x > 0 and extent.y > 0:
		size.y = clampi(roundi(WARM_WIDTH * extent.y / extent.x), 2, WARM_WIDTH)
		# Keep the live mesh choice despite rasterizing into a smaller target.
		mesh_lod_threshold = source.mesh_lod_threshold * float(size.y) / extent.y
	msaa_3d = source.msaa_3d
	var eye := Camera3D.new()
	eye.name = "View"
	var live_eye := source.get_camera_3d()
	if live_eye != null:
		eye.fov = live_eye.fov
		eye.near = live_eye.near
		eye.far = live_eye.far
		eye.cull_mask = live_eye.cull_mask
	add_child(eye)
	eye.global_position = stage.entry_posts(1)[0] + Vector3.UP * PossessionCamera.EYE_HEIGHT
	eye.rotation = Vector3(-PossessionCamera.FOLLOW_PITCH, stage.entry_yaw(), 0)
	eye.make_current()
	var air := WorldEnvironmentKit.new()
	air.initial_place = "" # no town panorama in the private world
	add_child(air)
	stage.apply_lighting(air)
	return eye


func _warm_entry() -> void:
	# Keep setup (including the scene-server work it queues) in an undrawn
	# interval. The frame trace can then distinguish it from the first submit.
	phase = "Setting the view"
	var eye := _set_view()
	var entry_layers := eye.cull_mask
	await _next_frame()
	if not _drawable(): return
	phase = "Lighting the sky"
	eye.cull_mask = 0
	await _draw_once()
	eye.cull_mask = entry_layers
	if not _drawable(): return
	phase = "Grouping surfaces"
	var families := {}
	var planes := eye.get_frustum()
	var slice := Time.get_ticks_usec()
	for item in stage.find_children("*", "GeometryInstance3D", true, false):
		var piece := item as GeometryInstance3D
		if (piece.layers & entry_layers) != 0 and piece.is_visible_in_tree() and _in_view(piece, planes):
			var key := _surface_key(piece)
			if not families.has(key): families[key] = []
			families[key].append(piece)
			_saved_layers[piece] = piece.layers
			piece.layers = 0 # doesn't hide child lamps/geometry or change visibility flags
		if Time.get_ticks_usec() - slice >= 2000:
			await _next_frame()
			if not _drawable():
				_restore_layers()
				return
			slice = Time.get_ticks_usec()
	var chunks := 0
	for pieces: Array in families.values():
		chunks += ceili(float(pieces.size()) / FAMILY_CHUNK)
	var per_draw := maxi(2, ceili(float(chunks) / MAX_SURFACE_DRAWS))
	var submitted := 0
	await _next_frame()
	for pieces: Array in families.values():
		for first in range(0, pieces.size(), FAMILY_CHUNK):
			if not _drawable():
				_restore_layers()
				return
			for i in range(first, mini(first + FAMILY_CHUNK, pieces.size())):
				var piece: GeometryInstance3D = pieces[i]
				piece.layers = _saved_layers[piece]
				_saved_layers.erase(piece)
			submitted += 1
			if submitted % per_draw == 0 or submitted == chunks:
				phase = "Lighting surfaces %d/%d" % [ceili(float(submitted) / per_draw), ceili(float(chunks) / per_draw)]
				await _draw_once()
	# Finally draw the actual entry together, unmodified. No partial stage is
	# handed off, even if a window stopped presenting partway through warmup.
	if _drawable():
		phase = "Lighting the entry"
		await _draw_once()


func _draw_once() -> void:
	render_target_update_mode = SubViewport.UPDATE_ONCE
	# Never fence the GPU, read pixels back, or wait on a minimized window's
	# frame_post_draw. A missed presentation cannot stall the chosen gate.
	await _next_frame()
	render_target_update_mode = SubViewport.UPDATE_DISABLED


## Conservative frustum test using only already-authored bounds. In particular,
## don't call MultiMesh.get_aabb() or fetch its GPU buffer to survey a stand.
func _in_view(piece: GeometryInstance3D, planes: Array[Plane]) -> bool:
	var box := piece.custom_aabb
	if box == AABB():
		if piece is MeshInstance3D and piece.mesh != null:
			box = piece.mesh.get_aabb()
		elif piece is MultiMeshInstance3D and piece.multimesh != null:
			box = piece.multimesh.custom_aabb
	if box == AABB(): return true
	box = piece.global_transform * box.grow(piece.extra_cull_margin)
	var centre := box.get_center()
	var half := box.size * 0.5
	for plane in planes:
		if plane.distance_to(centre) > plane.normal.abs().dot(half): return false
	return true


## Use effective surfaces, not node names: even the same shader on a stand
## and on a single mesh can select different renderer programs. Multi-surface
## scenery is indivisible; reveal its real materials together, never proxies.
func _surface_key(piece: GeometryInstance3D) -> Array:
	var key := [piece.get_class(), piece.material_overlay]
	var mesh: Mesh
	if piece is MultiMeshInstance3D and piece.multimesh != null:
		mesh = piece.multimesh.mesh
		key.append(piece.multimesh.use_colors)
		key.append(piece.multimesh.use_custom_data)
	elif piece is MeshInstance3D:
		mesh = piece.mesh
	if piece.material_override != null:
		key.append(piece.material_override)
	elif mesh != null:
		for s in mesh.get_surface_count():
			key.append(piece.get_active_material(s) if piece is MeshInstance3D else mesh.surface_get_material(s))
	return key


## Borrow the node-owned renderer instances, not copies of the dressed actor.
## EXIT_WORLD unsets their scenario and skeleton; their mesh, surface overrides,
## instance uniforms, shadow mode and blend shapes remain on those very RIDs.
## A seated body instead stays in its live world: only a mesh-instance shell
## with its exact material bindings and SkinReference visits its destination.
func _draw_reserved(mob: Node3D, seat: Vector3 = Vector3.INF) -> void:
	var eye := get_camera_3d()
	var pieces: Array[MeshInstance3D] = []
	var poses: Array[Transform3D] = []
	var skins: Array[SkinReference] = []
	var origin := mob.global_position
	var shown := mob.is_visible_in_tree()
	var seated := seat != Vector3.INF
	var framing_needed := seated
	if eye != null and _drawable() and (shown or not seated):
		var frustum := eye.get_frustum()
		for piece: MeshInstance3D in mob.find_children("*", "MeshInstance3D", true, false):
			if piece.mesh == null or (piece.layers & eye.cull_mask) == 0:
				continue
			# A guest can have its entire replica hidden pending its first pose.
			# Respect the dress inside it, without showing or waking that root.
			var branch: Node3D = piece
			while branch != null and branch != mob and branch.visible and not branch.is_queued_for_deletion():
				branch = branch.get_parent_node_3d()
			if branch != mob:
				continue
			var skin_ref := piece.get_skin_reference()
			var key := _surface_key(piece)
			key.append_array([piece.mesh, skin_ref.get_skin() if skin_ref else null, piece.cast_shadow])
			if _crowd_seen.has(key): continue
			_crowd_seen[key] = true
			var pose := piece.global_transform
			if seated:
				pose.origin += seat - origin
				var shell := MeshInstance3D.new()
				shell.skeleton = NodePath()
				shell.mesh = piece.mesh
				shell.material_override = piece.material_override
				shell.material_overlay = piece.material_overlay
				shell.cast_shadow = piece.cast_shadow
				shell.custom_aabb = piece.custom_aabb
				shell.layers = piece.layers
				shell.transparency = piece.transparency
				for s in piece.get_surface_override_material_count():
					shell.set_surface_override_material(s, piece.get_surface_override_material(s))
				for b in piece.get_blend_shape_count():
					shell.set_blend_shape_value(b, piece.get_blend_shape_value(b))
				for param in RenderingServer.instance_geometry_get_shader_parameter_list(piece.get_instance()):
					shell.set_instance_shader_parameter(param.name, piece.get_instance_shader_parameter(param.name))
				shell.transform = pose
				shell.hide() # draw only the current batch via the server
				add_child(shell) # viewport owns pending shells on every exit path
				pieces.append(shell)
			else:
				# Keep the entry view when it already sees this dress. Otherwise
				# frame the unseen family once, not on the player's first turn.
				framing_needed = framing_needed or not _in_view(piece, frustum)
				pieces.append(piece)
			poses.append(pose)
			skins.append(skin_ref)
	if not seated: stage.remove_child(mob) # before ANY wait, even for duplicates
	if pieces.is_empty():
		if not seated: await _next_frame()
		return
	# A fitted rig's construction and its first lit submission fit separately,
	# not together. The actor is already detached; keep its actual buffers.
	await _next_frame()
	var mask := eye.cull_mask
	var view := eye.global_transform
	if _lamp_layers.is_empty():
		# The camera mask culls lights as well as meshes. light_cull_mask
		# controls what a lamp lights; layers controls whether the eye sees it.
		# Without both, the warm skin draws use a different GL program from
		# the first live hero/guard under these actual lamps.
		for lamp: Light3D in find_children("*", "Light3D", true, false):
			if lamp.is_visible_in_tree() and lamp.layers & mask:
				_lamp_layers[lamp] = lamp.layers
				lamp.layers |= CROWD_LAYER
		if not _lamp_layers.is_empty():
			stage.tree_exiting.connect(_restore_lamps, CONNECT_ONE_SHOT)
	# Look at each real post, at entry distance (not a close-up of a distant
	# skin). Keep its poses and its actual local-light intersections intact.
	var target := (seat if seated else origin) + Vector3.UP
	var distance := maxf(6.0, view.origin.distance_to(target))
	for first in range(0, pieces.size(), CROWD_BATCH):
		if not _drawable(): break
		var end := mini(first + CROWD_BATCH, pieces.size())
		eye.cull_mask = CROWD_LAYER
		if framing_needed: eye.global_position = target + view.basis.z * distance
		for i in range(first, end):
			var rid := pieces[i].get_instance()
			if skins[i]: RenderingServer.instance_attach_skeleton(rid, skins[i].get_skeleton())
			RenderingServer.instance_set_layer_mask(rid, pieces[i].layers | CROWD_LAYER)
			RenderingServer.instance_set_transform(rid, poses[i])
			RenderingServer.instance_set_visible(rid, true)
			RenderingServer.instance_set_scenario(rid, world_3d.scenario)
		# A cancelled viewport won't resume _draw_once. Restore surviving
		# borrowed instances on exit; a freed mesh node already freed its RID.
		var release := func() -> void:
			for i in range(first, end):
				if not is_instance_valid(pieces[i]): continue
				var piece := pieces[i]
				if seated:
					piece.free() # only our shell; never mutate the original party mesh
					continue
				var rid := piece.get_instance()
				RenderingServer.instance_set_scenario(rid, RID())
				# Keep its own SkinReference bound, off-scenario. Detaching it
				# destroys the renderer's per-instance deformation buffers just
				# before ENTER_TREE binds this same skin again. On cancellation
				# the mesh node owns (and frees) the instance and skin reference.
				RenderingServer.instance_set_layer_mask(rid, piece.layers)
				RenderingServer.instance_set_visible(rid, shown)
			if is_instance_valid(eye):
				eye.transform = view # the private camera is directly under this viewport
				eye.cull_mask = mask
		tree_exiting.connect(release, CONNECT_ONE_SHOT)
		await _draw_once()
		tree_exiting.disconnect(release)
		release.call()


func _restore_lamps() -> void:
	for lamp: Light3D in _lamp_layers:
		if is_instance_valid(lamp): lamp.layers = _lamp_layers[lamp]
	_lamp_layers.clear()


func _restore_layers() -> void:
	for piece in _saved_layers:
		if is_instance_valid(piece): piece.layers = _saved_layers[piece]
	_saved_layers.clear()


func _exit_tree() -> void:
	_restore_layers()
