extends SceneTree
## Capture real selections on the unified inventory: worn gear, a replacement,
## and an acquired run upgrade. The rehearsal never writes into a campaign save.
##
##   .runtime/godot/Godot_v4.7.2-stable_win64_console.exe --path . \
##       --script res://tools/ui_theme/capture_gear.gd --resolution 1440x900
##
## Writes the weapon gallery and three inventory selections under media/concept/.

const OUT := {
	"armory": "res://media/concept/game_armory.png",
	"gear": "res://media/concept/game_gear.png",
	"upgrades": "res://media/concept/game_upgrades.png",
	"menu": "res://media/concept/game_gear_slot.png",
}

func _initialize() -> void:
	_capture.call_deferred()

func _capture() -> void:
	var paths := PackedStringArray()
	for singleton in ["PlayerState", "Warband", "Roguelite"]:
		var store = root.get_node(singleton)
		store.save_path = "user://inventory_capture_%d_%s.json" % [OS.get_process_id(), singleton]
		paths.append(store.save_path)
		if singleton == "Warband": store.reset_state()
		else: store.reset(false)
	var flow = root.get_node("GameFlow")
	flow.world_start = "town"
	flow.active = false
	var scene: Node = load("res://scenes/warband_world.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	var ok := await _run(scene)
	if scene.roguelite.is_running(): scene.roguelite.admin_goto_town()
	scene.queue_free()
	await process_frame
	await root.get_node("Audio").finish_playback()
	for path in paths:
		if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	quit(0 if ok else 1)

func _run(scene: Node) -> bool:
	for frame in 100:
		if is_instance_valid(scene.controller) and is_instance_valid(scene.controller.active_body()): break
		await physics_frame
	if not is_instance_valid(scene.controller) or not is_instance_valid(scene.controller.active_body()):
		push_error("No local player for inventory capture")
		return false
	var first: int = scene.controller.player_for_peer(1)
	var visitor = scene.controller.active_body()
	var square: Vector3 = visitor.global_position
	var orbit = scene.controller.camera_rig
	var yaw: float = orbit.yaw
	var hall = scene.town.armory
	orbit.yaw = hall.global_rotation.y
	visitor.teleport_to(hall.to_global(Vector3(0, 0, 14)), orbit.yaw)
	orbit.follow(visitor, true)
	for frame in 24: await process_frame
	if not await _write("armory"): return false
	visitor.teleport_to(square, yaw)
	orbit.yaw = yaw
	orbit.follow(visitor, true)
	var run = scene.roguelite
	if not _accepted(run.start_run()): return false
	var kit := {"head": "armor_mail_head", "chest": "armor_leather_chest"}
	for slot: String in kit:
		if not _accepted(scene.warband.grant_gear(first, kit[slot])): return false
		if not _accepted(scene.warband.equip_player(first, slot, kit[slot])): return false
	if not _accepted(scene.warband.grant_gear(first, "sword_short")): return false
	root.warp_mouse(Vector2(2, 2))
	var sheet = scene.paperdoll
	sheet.open(first)
	sheet.slot_rows.chest.button.grab_focus()
	if not await _write("gear"): return false
	sheet.pack_rows.sword_short.grab_focus()
	if not await _write("menu"): return false
	sheet.close()
	if not _accepted(run.admin_give_ability(1, "barrage")): return false
	for id in ["steady_draw", "crit_sharpshooter", "lucky_pair", "speed_demon", "bribe", "coral_amulet"]:
		if not _accepted(run.admin_grant_mod(1, id, 2 if id == "bribe" else 1)): return false
	sheet.open(first)
	sheet.mod_rows.lucky_pair.grab_focus()
	return await _write("upgrades")

func _accepted(result: Dictionary) -> bool:
	if result.get("ok", false): return true
	push_error(str(result))
	return false

func _write(page: String) -> bool:
	for frame in 3: await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var error := image.save_png(OUT[page])
	if error != OK:
		push_error("Could not save %s: %s" % [OUT[page], error_string(error)])
		return false
	print("GEAR_CAPTURE_OK ", page, " ", image.get_size())
	return true
