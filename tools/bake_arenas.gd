extends SceneTree
## Godot --headless --path . --script res://tools/bake_arenas.gd
## Recast sees the same exported floor, rim and cover used for static collision.
## Cave variants have their own compact floors and collision-backed tunnels.
const Layout = preload("res://scripts/roguelite/arena_layout.gd")
const DIR := "res://assets/world/arenas/"


func _initialize() -> void:
	_bake.call_deferred()


func _bake() -> void:
	var ids: Array[String] = []
	ids.assign(OS.get_cmdline_user_args())
	if ids.is_empty():
		for biome: String in ["wilderness", "caves"]:
			for variation in Layout.IDS.size():
				ids.append(Layout.asset_id(biome, variation))
		ids.append(Layout.Sanctuary.ID)
		ids.append(Layout.Causeway.ID)
		ids.append(Layout.Gorge.ID)
	for id: String in ids:
		var packed := load(DIR + id + ".glb") as PackedScene
		if packed == null:
			push_error("Missing Blender layout: " + id)
			quit(1)
			return
		var model := packed.instantiate() as Node3D
		model.scale = Vector3(Layout.XZ_SCALE, 1.0, Layout.XZ_SCALE)
		root.add_child(model)
		var source := NavigationMeshSourceGeometryData3D.new()
		for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			# Include the upright ward, not just the deck. Otherwise Recast
			# counts partially filled cells across diagonal notches as open.
			if id == Layout.Sanctuary.ID and not Layout.Sanctuary.solid(mesh.name):
				continue
			if id == Layout.Causeway.ID and not Layout.Causeway.solid(mesh.name):
				continue
			if id == Layout.Gorge.ID and not Layout.Gorge.solid(mesh.name):
				continue
			if str(mesh.name).begins_with("Roof"):
				continue
			var xf := mesh.global_transform
			var raw_faces := mesh.mesh.get_faces()
			var faces := PackedVector3Array()
			faces.resize(raw_faces.size())
			for i in raw_faces.size():
				faces[i] = xf * raw_faces[i]
			if str(mesh.name).begins_with("Tunnel"):
				# The passage is walkable, not its sealed exterior. Keep the
				# underside for headroom and sides for capsule erosion in Recast.
				var shell := PackedVector3Array()
				for i in range(0, faces.size(), 3):
					var normal := (faces[i + 2] - faces[i]).cross(faces[i + 1] - faces[i]).normalized()
					if normal.y > 0.5: continue
					shell.append(faces[i])
					shell.append(faces[i + 1])
					shell.append(faces[i + 2])
				faces = shell
			source.add_faces(faces, Transform3D.IDENTITY)
		var nav := NavigationMesh.new()
		nav.cell_size = 0.30
		nav.cell_height = 0.15
		# Allow one more raster cell at the star's sharp inside corners.
		nav.agent_radius = Layout.NAV_RADIUS + (nav.cell_size if id in [Layout.Sanctuary.ID, Layout.Causeway.ID, Layout.Gorge.ID] else 0.0)
		nav.agent_height = 5.0
		nav.agent_max_climb = 0.30
		nav.agent_max_slope = 35.0
		nav.region_min_size = 3.0
		nav.region_merge_size = 10.0
		nav.edge_max_length = 9.0
		nav.edge_max_error = 0.9
		nav.detail_sample_distance = 6.0
		nav.detail_sample_max_error = 0.15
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
