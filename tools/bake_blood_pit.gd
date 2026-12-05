extends SceneTree
## Re-index the Blood Pit after editing the amphitheatre recipe, arena radius or
## outer depth: Godot --headless --path . --script res://tools/bake_blood_pit.gd
## The saved mesh includes the original paint and grain; no lights or blockers.
const Art = preload("res://scripts/roguelite/blood_pit_art.gd")

func _initialize() -> void:
	var mesh := Art.new().make_mesh(float(RogueliteStage.biome("arena").radius), RogueliteStage.OUTER_DEPTH)
	var err := ResourceSaver.save(mesh, RogueliteStage.PIT_SHELL, ResourceSaver.FLAG_COMPRESS)
	print("BAKE_BLOOD_PIT ", mesh.surface_get_array_len(0), " vertices: ", error_string(err))
	quit(int(err != OK))
