extends RefCounted
## Enter via the shipping Play button in a disposable profile. Wait for the
## first *visible* seated world; don't simulate a fixed amount of preload time.
static func play(tree: SceneTree, title_draws: int = 1) -> Dictionary:
	if tree.change_scene_to_file("res://title.tscn") != OK:
		return {}
	await tree.scene_changed
	for i in title_draws:
		await RenderingServer.frame_post_draw
	await tree.process_frame
	var socket := PacketPeerUDP.new()
	if socket.bind(0, "127.0.0.1") != OK:
		return {}
	tree.root.get_node("NetCache").host_port = socket.get_local_port()
	socket.close()
	var opened := Time.get_ticks_usec()
	var start_draw := Engine.get_frames_drawn()
	var title = tree.current_scene
	title.play_button.pressed.emit()
	await tree.scene_changed
	await RenderingServer.frame_post_draw
	var game = tree.current_scene
	if game.scene_file_path != "res://scenes/warband_world.tscn" or not is_instance_valid(game.controller.active_body(1)):
		return {}
	return {"world": game, "usec": Time.get_ticks_usec() - opened, "draws": Engine.get_frames_drawn() - start_draw}
