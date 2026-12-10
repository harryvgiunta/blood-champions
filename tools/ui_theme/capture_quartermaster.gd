extends SceneTree
## Opens the quartermaster over the running world and writes one frame.
const OUT := "res://media/concept/game_quartermaster.png"
var scene: Node

func _initialize() -> void:
	var flow = root.get_node_or_null("/root/GameFlow")
	if flow != null:
		flow.world_start = "camp"
		flow.active = true
	scene = load("res://scenes/warband_world.tscn").instantiate()
	root.add_child(scene)
	_run()

func _run() -> void:
	for _i in 60:
		await process_frame
	var card = root.find_child("TutorialCard", true, false)
	if card != null and card.has_method("close"):
		card.close()
	scene.town.quartermaster.open()
	for _i in 10:
		await process_frame
	var image := root.get_texture().get_image()
	image.save_png(OUT)
	print("QM_CAPTURE_OK ", image.get_size())
	quit()
