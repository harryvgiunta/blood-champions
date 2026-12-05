extends SceneTree
## Godot --headless --path . --script res://tools/bake_cave_plan.gd [-- --check]
## Bake plan cells, deterministic keep-out posts and each fightable room's
## sealed wall/roof panels. Rebuild after changing the plan, floor or rock recipe.
const Plan = preload("res://scripts/world/cave_plan.gd")
const Data = preload("res://scripts/world/cave_plan_data.gd")
const Rock = preload("res://scripts/world/cave_rock.gd")
const SkinData = preload("res://scripts/world/cave_skin_data.gd")
const OUT := "res://assets/world/cave/hollow_plan.res"

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var check := "--check" in OS.get_cmdline_user_args()
	var room = load("res://scripts/roguelite/cave_room.gd")
	var data := Data.new()
	data.sealed_rooms = PackedStringArray(room.room_ids())
	var start := Time.get_ticks_usec()
	data.cells = Plan.bake_cells()
	var raster_us := Time.get_ticks_usec() - start
	var posts := 0
	for den in Plan.DENS:
		var extra := Plan.bake_extra_posts(den)
		data.extra_posts[str(den.id)] = extra
		posts += extra.size()
	print("HOLLOW_PLAN %d cells (%d us), %d extra posts in %d dens (%d us)" % [
		data.cells.size(), raster_us, posts, data.extra_posts.size(), Time.get_ticks_usec() - start - raster_us])
	if check:
		var saved := load(OUT) as Data
		if saved == null or saved.cells != data.cells or saved.extra_posts != data.extra_posts or saved.sealed_rooms != data.sealed_rooms:
			push_error("Baked Hollow cells, den positions or room list differ from the plan")
			quit(1)
			return
	else:
		if not _save(data, OUT) or DirAccess.make_dir_recursive_absolute(Rock.SKIN_DIR) != OK:
			quit(1)
			return
	for id in data.sealed_rooms:
		var skin := SkinData.new()
		var before := Time.get_ticks_usec()
		skin.panels = Rock.bake_skin(Plan.room_index(id), true)
		var elapsed := Time.get_ticks_usec() - before
		var path := Rock.skin_path(id)
		if check:
			var saved := load(path) as SkinData
			if saved == null or not _same_panels(saved.panels, skin.panels):
				push_error("Baked panel data differs for " + id)
				quit(1)
				return
		elif not _save(skin, path):
			quit(1)
			return
		print("HOLLOW_SKIN %s %d panels (%d us)" % [id, skin.panels.size(), elapsed])
	print("HOLLOW_PLAN_MATCH" if check else "BAKED_HOLLOW_PLAN")
	quit()


func _save(resource: Resource, path: String) -> bool:
	var err := ResourceSaver.save(resource, path, ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		push_error("Could not save %s: %s" % [path, error_string(err)])
	return err == OK


## Compare the serialized surfaces: packed vertices, attributes, close indices,
## LOD distances and LOD index buffers, not just triangle counts or bounds.
func _same_panels(a: Array[ArrayMesh], b: Array[ArrayMesh]) -> bool:
	if a.size() != b.size() or a.is_empty():
		return false
	for i in a.size():
		var surfaces: Array = a[i].get("_surfaces")
		if surfaces.is_empty() or surfaces != b[i].get("_surfaces"):
			return false
	return true
