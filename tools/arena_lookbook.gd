extends SceneTree
## Paired with arena_lookbook.py. Render the actual run, including both markets,
## shops, bosses and a Blood Pit, rather than a standalone material preview.

const Body := preload("res://scripts/warband/warband_body.gd")
const SEED := 982451653
var game
var output: String
var lens: Camera3D
var plate: SubViewport
var seen := {}


func _initialize() -> void:
	_tour.call_deferred()


func _tour() -> void:
	var sandbox := OS.get_environment("ARENA_PROFILE").replace("\\", "/").simplify_path()
	output = OS.get_environment("ARENA_OUT")
	var user := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if output.is_empty() or sandbox.is_empty() or not user.begins_with(sandbox.to_lower() + "/") or DisplayServer.get_name() == "headless":
		push_error("Use python tools/arena_lookbook.py on a display with a disposable profile")
		quit(2)
		return
	root.get_node("PlayerState").reset(false)
	root.get_node("Warband").reset_state()
	root.get_node("Roguelite").reset(false)
	root.get_node("GameFlow").active = false
	root.get_node("GameFlow").world_start = "town"
	Body.god_mode = true
	seed(SEED)
	game = load("res://scenes/warband_world.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	var director: RunDirector = game.roguelite
	# One additional eye in the same World3D: no HUD, no duplicate scenery.
	plate = SubViewport.new()
	plate.size = root.size
	plate.world_3d = game.get_world_3d()
	plate.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(plate)
	lens = Camera3D.new()
	lens.fov = 62.0
	plate.add_child(lens)
	seed(SEED)
	for number in range(1, director.FINAL_LEVEL + 1):
		var result := director.start_run() if number == 1 else director.admin_goto_level(number)
		if not result.ok:
			push_error(str(result))
			quit(1)
			return
		await _photograph(director)
	director.wave = 2
	director._begin_island("arena")
	director._begin_level()
	await _photograph(director)
	plate.queue_free()
	game.queue_free()
	await process_frame
	await root.get_node("Audio").finish_playback()
	print("ARENA_LOOKBOOK sets=", seen.size())
	quit(0)


func _photograph(director: RunDirector) -> void:
	var stage: RogueliteStage = director.stage
	var key := "blood_pit" if stage.arena_layout == null else ArenaLayout.asset_id(stage.biome_id, stage._variation)
	var label := "%02d_%s" % [director.level, key]
	var rig: PossessionCamera = game.controller.camera_rig
	rig.yaw = stage.entry_yaw()
	rig.pitch = PossessionCamera.FOLLOW_PITCH
	for i in 10: await physics_frame
	await _save(root, label + "_play")
	var record := {"name": label, "level": director.level, "seed": director.run_seed,
		"biome": stage.biome_id, "shape": key, "stands": {}}
	# Only the scenery. Pooled effects and horde slots under the stage
	# legitimately have no mesh until the first live instance arrives.
	var scenery := stage.get_node("Dressing") if stage.arena_layout == null else stage.arena_layout
	for item: MultiMeshInstance3D in scenery.find_children("*", "MultiMeshInstance3D", true, false):
		var kind := str(item.name).get_slice("_", 0)
		record.stands[kind] = record.stands.get(kind, 0) + item.multimesh.instance_count
	print("ARENA_PLATE ", JSON.stringify(record))
	if seen.has(key): return
	seen[key] = true
	var entry := stage.entry_posts(1)[0]
	var from := entry + Vector3(2.7, 0.78, 0.0)
	lens.look_at_from_position(from, from + Vector3(-0.45, 0.11, -1.0))
	await _save(plate, key + "_ground")
	# The terrace safe post can be directly under a tunnel. Look inward
	# from the entry shelf instead, keeping the vaulted crown in the plate.
	var detail := entry + Vector3(-2.0, 1.58, -2.0)
	var target := stage.global_position + Vector3(0, 9.0, 0)
	lens.look_at_from_position(detail, target)
	await _save(plate, key + "_skyline")
	if key not in ["open_bowl", "cave_open_bowl", "blood_pit"]: return
	# Exercise the real shoulder swap, then observe a fixed lens over time.
	var press := InputEventKey.new()
	press.keycode = KEY_X
	press.pressed = true
	var first := rig.side
	game.controller._unhandled_input(press)
	for i in 5:
		for j in 12: await physics_frame
		await _save(plate, key + "_motion%d" % i)
	if rig.side == first: push_error("Shoulder input did not reach the play camera")
	await _save(root, key + "_alternate")
	game.controller._unhandled_input(press)


func _save(view: Viewport, label: String) -> void:
	if view == plate: plate.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	if image.save_png(output.path_join(label + ".png")) != OK:
		push_error("Failed to save " + label)
