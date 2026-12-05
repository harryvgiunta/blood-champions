extends SceneTree
## Godot --headless --path . --script res://tools/bake_cave_stands.gd [-- --check]
## Bake after the floor/plan. Use the actual sealed room builder so doorway
## rubble, grown rock and each prop's loose stones all share the same 32 m bins.
const Data = preload("res://scripts/world/cave_formation_data.gd")

class SourceRoom extends CaveRoom:
	var output := FormationData.new()

	func _formations_for(_seed_value: int) -> FormationData:
		return null # always run the recipe, never read the output being checked

	func _plant_formations() -> void:
		var kit := CaveKit._scene(CaveKit.FORMATIONS)
		var names: Dictionary[Mesh, String] = {}
		for label: String in kit:
			names[kit[label].mesh] = label.trim_prefix("Formation_")
		_stone_stand.visit_groups(
			func(mesh: Mesh, poses: Array[Transform3D]) -> void:
				output.draws.append({"piece": names[mesh], "poses": poses}),
			func(cell: Vector2i, mesh: ArrayMesh) -> void:
				output.draws.append({"cell": cell, "mesh": mesh}))
		output.stops = _stops
		output.tips = Dressing._grow(index).tips
		_stone_stand = null

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var check := "--check" in OS.get_cmdline_user_args()
	if not check and DirAccess.make_dir_recursive_absolute(Data.DIR) != OK:
		push_error("Cannot create " + Data.DIR)
		quit(1)
		return
	for id in CaveRoom.room_ids():
		var room := SourceRoom.new()
		root.add_child(room)
		room.build(id)
		var baked := room.output
		room.free()
		var path := Data.DIR.path_join(id + ".res")
		if baked.draws.is_empty() or (check and not _same(load(path) as Data, baked)):
			push_error("Formation recipe mismatch: " + id)
			quit(1)
			return
		if not check:
			var err := ResourceSaver.save(baked, path, ResourceSaver.FLAG_COMPRESS)
			if err != OK:
				push_error("Could not write %s: %s" % [path, error_string(err)])
				quit(1)
				return
		print("HOLLOW_STAND %s: %d draws, %d stops" % [id, baked.draws.size(), baked.stops.size()])
	print("HOLLOW_STANDS_MATCH" if check else "BAKED_HOLLOW_STANDS")
	quit()

func _same(saved: Data, source: Data) -> bool:
	if saved == null or saved.draws.size() != source.draws.size() or saved.stops != source.stops or saved.tips != source.tips:
		return false
	for i in source.draws.size():
		var a := source.draws[i]
		var b := saved.draws[i]
		if a.has("cell"):
			# Packed vertex attributes, index order, local bounds and LODs.
			if a.cell != b.get("cell") or a.mesh.get("_surfaces") != b.mesh.get("_surfaces"):
				return false
		elif a != b: # original GLB identity and every transform in order
			return false
	return true
