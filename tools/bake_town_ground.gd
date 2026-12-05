extends SceneTree
## Godot --headless --path . --script res://tools/bake_town_ground.gd
## Rebuild after changing the terrain recipe, town pad/footprint or paving.
const Terrain = preload("res://scripts/warband/terrain.gd")
const OUT := "res://assets/world/hearthstead_ground.res"

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	# Resolve scene scripts after the autoloads exist; no scene needs to run.
	var world = load("res://scripts/warband/world_scene.gd")
	var town = world.TownScript
	var at := Vector2(world.TOWN_AT.x, world.TOWN_AT.z)
	var pad: float = world.TOWN_PAD
	var pads := [
		{"rect": Rect2(at - Vector2.ONE * pad, Vector2.ONE * pad * 2.0), "y": Terrain.PAD_Y, "blend": 16.0},
		# Include the surrounding grid vertices so partial cells stay level.
		{"rect": Rect2(at + town.ARMORY_PLOT.position, town.ARMORY_PLOT.size).grow(Terrain.CELL),
			"y": Terrain.PAD_Y, "blend": 16.0},
	]
	# Clip only render faces wholly beneath the paved court, never the collider.
	var radius := minf(town.PAVING_SIZE.x, town.PAVING_SIZE.y) * 0.5 * (1.0 - float(town.PAVING_RAGGED))
	var data := Terrain.bake(pads, town.trodden_ground(world.TOWN_AT), Vector3(at.x, at.y, radius))
	var err := ResourceSaver.save(data, OUT, ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		push_error("Could not save Hearthstead ground: " + error_string(err))
	else:
		print("BAKED_TOWN_GROUND %d tiles, %d heights, %d collision faces" % [data.tiles.size(),
			data.heights.size(), data.ground.get_faces().size() / 3])
	quit(0 if err == OK else 1)
