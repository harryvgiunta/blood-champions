extends SceneTree
## Godot --headless --path . --script res://tools/bake_cave_floors.gd [-- --check]
## Bake the field before bake_cave_plan.gd: the latter's rock skins sample it.
## Neither this source field nor its room geometry reads an existing bake.
const Floor = preload("res://scripts/world/cave_floor.gd")
const Data = preload("res://scripts/world/cave_floor_data.gd")
const Plan = preload("res://scripts/world/cave_plan.gd")

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var check := "--check" in OS.get_cmdline_user_args()
	var source := Floor.new()
	source.bake_field()
	if check:
		var saved := load(Floor.FIELD_PATH) as Floor
		if saved == null or not _same_buckets(source.features, saved.features) \
				or not _same_buckets(source.pads, saved.pads):
			_fail("Hollow floor field differs: missing bucket, changed row or changed feature order")
			return
		# Neither the field nor its public point query is clipped to the plan.
		if not _same_probes(source, Plan.BOUNDS.grow(Floor.BUCKET * 2.0)):
			return
	else:
		var err := DirAccess.make_dir_recursive_absolute(Floor.FLOOR_DIR)
		if err != OK:
			_fail("Cannot create floor bake directory: " + error_string(err))
			return
		if not _save(source, Floor.FIELD_PATH):
			return
	var room = load("res://scripts/roguelite/cave_room.gd")
	for id: String in room.room_ids():
		var index := Plan.room_index(id)
		var made := source.bake_room(index)
		var path := Floor.floor_path(id)
		if check:
			var saved := load(path) as Data
			if saved == null or not _same_floor(made, saved):
				_fail("Hollow floor mesh or contact tiles differ: " + id)
				return
			if not _same_probes(source, Plan.ROOMS[index].rect):
				return
		elif not _save(made, path):
			return
		print("HOLLOW_FLOOR %s: %d contact tiles" % [id, made.tiles.size()])
	print("HOLLOW_FLOORS_MATCH" if check else "BAKED_HOLLOW_FLOORS")
	quit()


## Dictionary insertion order across distinct buckets is irrelevant; the order,
## type and exact precision of every contribution *inside* a bucket matter.
func _same_buckets(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for cell in a:
		if not b.has(cell) or var_to_bytes(a[cell]) != var_to_bytes(b[cell]):
			return false
	return true


func _same_probes(source: Floor, rect: Rect2) -> bool:
	for x: float in [rect.position.x - 0.375, rect.position.x, rect.get_center().x + 0.125, rect.end.x]:
		for z: float in [rect.position.y, rect.get_center().y + 0.1875, rect.end.y, rect.end.y + 0.25]:
			if source.sample(x, z) != Floor.height(x, z):
				_fail("Hollow height differs at (%s, %s)" % [x, z])
				return false
	return true


func _same_floor(a: Data, b: Data) -> bool:
	if b.mesh == null or b.mesh.get_surface_count() != 1 or b.mesh.surface_get_material(0) != null:
		return false
	# All packed vertex/normal/index buffers, not merely the mesh bounds.
	if a.mesh.get("_surfaces") != b.mesh.get("_surfaces"):
		return false
	if a.tiles.size() != b.tiles.size() or b.tiles.is_empty():
		return false
	for i in a.tiles.size():
		var tile := b.tiles[i]
		if tile == null or tile.backface_collision != a.tiles[i].backface_collision \
				or tile.get_faces() != a.tiles[i].get_faces():
			return false
	return true


func _save(resource: Resource, path: String) -> bool:
	var err := ResourceSaver.save(resource, path, ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		_fail("Cannot save %s: %s" % [path, error_string(err)])
	return err == OK


func _fail(message: String) -> void:
	push_error(message)
	quit(1)
