extends SceneTree
## From an imported project: Godot --headless --path . --script res://tools/bake_town_buildings.gd
## Rebuild after changing Town.BUILDINGS, kit footprints, joinery or their palette.
const Kit = preload("res://scripts/world/village_kit.gd")
const Joinery = preload("res://tools/hearthstead_joinery.gd")
const SURFACE_BUDGET := 48

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var town = load("res://scripts/warband/town_hub.gd")
	var shell := MeshLibrary.new()
	var mats := Kit.materials()
	var workshop := Joinery.new()
	var surfaces := 0
	for i in town.BUILDINGS.size():
		var row: Dictionary = town.BUILDINGS[i]
		var plot := Node3D.new()
		var solids := StaticBody3D.new()
		match row.kind:
			"keeper": Kit.keeper_hut(plot, mats, solids, {"seed": row.seed, "name": row.name + "Shell", "pitch": 0.52})
			"wattle": Kit.wattle_hut(plot, mats, solids, 2.2, 2.35, row.seed)
			"frame": Kit.trader_frame(plot, mats, solids, row.seed)
		var view := plot.get_child(0) as MeshInstance3D if plot.get_child_count() == 1 else null
		if view == null or view.mesh == null or solids.get_child_count() == 0:
			push_error("Incomplete plot " + str(row.name))
			quit(1)
			return
		var shapes := []
		for holder: CollisionShape3D in solids.get_children():
			shapes.append(holder.shape)
			shapes.append(holder.transform)
		# Only the kit owns the seeded collider recipe and shell names. Replace
		# the disposable bushcraft mesh here, never in the shared builders.
		view.mesh = workshop.build(row, solids)
		if view.mesh == null or view.mesh.get_surface_count() == 0:
			push_error("Empty town shell: " + str(row.name))
			quit(1)
			return
		view.mesh.resource_name = view.name
		surfaces += view.mesh.get_surface_count()
		shell.create_item(i)
		shell.set_item_name(i, row.name)
		shell.set_item_mesh(i, view.mesh)
		shell.set_item_shapes(i, shapes)
		plot.free()
		solids.free()
	if surfaces > SURFACE_BUDGET:
		push_error("Town building surfaces: %d (budget %d)" % [surfaces, SURFACE_BUDGET])
		quit(1)
		return
	var err := ResourceSaver.save(shell, town.BUILDING_SHELLS, ResourceSaver.FLAG_COMPRESS)
	print("BAKE_TOWN_BUILDINGS ", shell.get_item_list().size(), " plots, ", surfaces, " surfaces: ", error_string(err))
	quit(int(err != OK))
