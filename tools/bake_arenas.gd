extends SceneTree
## Godot --headless --path . --script res://tools/bake_arenas.gd
## Recast sees the same exported floor, rim and cover used for static collision.
## One mesh per shape is shared by Forest and Cave; roofs are above actor height.
const IDS := ["open_bowl", "ring", "twin_islands", "terraces", "crossroads"]
const DIR := "res://assets/world/arenas/"


func _initialize() -> void:
	_bake.call_deferred()


func _bake() -> void:
	for id: String in IDS:
		var packed := load(DIR + id + ".glb") as PackedScene
		if packed == null:
			push_error("Missing Blender layout: " + id)
			quit(1)
			return
		var model := packed.instantiate() as Node3D
		root.add_child(model)
		var source := NavigationMeshSourceGeometryData3D.new()
		for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			if not str(mesh.name).begins_with("Roof"):
				source.add_faces(mesh.mesh.get_faces(), model.global_transform.affine_inverse() * mesh.global_transform)
		var nav := NavigationMesh.new()
		nav.cell_size = 0.25
		nav.cell_height = 0.125
		nav.agent_radius = 1.5
		nav.agent_height = 5.0
		nav.agent_max_climb = 0.25
		nav.agent_max_slope = 35.0
		nav.region_min_size = 2.0
		nav.region_merge_size = 8.0
		nav.edge_max_length = 8.0
		nav.edge_max_error = 0.6
		nav.detail_sample_distance = 6.0
		nav.detail_sample_max_error = 0.125
		NavigationServer3D.bake_from_source_geometry_data(nav, source)
		if nav.get_polygon_count() == 0:
			push_error("Empty arena navigation: " + id)
			model.free()
			quit(1)
			return
		var path := DIR + id + "_navigation.res"
		if ResourceSaver.save(nav, path) != OK:
			push_error("Cannot save arena navigation: " + path)
			model.free()
			quit(1)
			return
		print("ARENA_BAKE ", id, " polygons=", nav.get_polygon_count(), " vertices=", nav.get_vertices().size())
		model.free()
	print("ARENA_BAKE failures=0")
	quit(0)
