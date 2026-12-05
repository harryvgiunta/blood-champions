extends SceneTree
## From an imported checkout, including its shipped bank:
## Godot --headless --path . --script res://tools/bake_cast_meshes.gd
## Rebuild when a fixed cast sculpture changes. Pigments, shader clocks, node
## placement and collision are not assets and are never run by this baker.
const OUT := "res://assets/vfx/cast_meshes.res"
const Disciplines = preload("res://tools/bake_cast_disciplines.gd")
const Weapons = preload("res://tools/bake_cast_weapons.gd")
const Staff = preload("res://tools/bake_cast_staff.gd")
const Procs = preload("res://tools/bake_cast_procs.gd")

func _initialize() -> void:
	var pages := {}
	Disciplines.bake(pages)
	Weapons.bake(pages)
	Staff.bake(pages)
	Procs.bake(pages)
	pages.sort()
	var vertices := 0
	var i := 0
	for key in pages:
		var page := pages[key] as ArrayMesh
		if page == null or page.get_surface_count() == 0:
			push_error("Could not bake cast geometry: %s" % key)
			quit(1)
			return
		page.resource_scene_unique_id = "cast_%03d" % i
		for surface in page.get_surface_count():
			vertices += page.surface_get_array_len(surface)
		i += 1
	var bank := Resource.new()
	bank.set_meta(&"meshes", pages)
	var err := ResourceSaver.save(bank, OUT, ResourceSaver.FLAG_COMPRESS)
	if err == OK:
		print("BAKED_CAST_MESHES pages=%d vertices=%d bytes=%d" % [pages.size(), vertices, FileAccess.get_size(OUT)])
	else:
		push_error("Could not save cast bank: " + error_string(err))
	quit(0 if err == OK else 1)
