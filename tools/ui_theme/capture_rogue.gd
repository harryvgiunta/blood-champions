extends SceneTree
## Boots the real world, stands the party on the first island and writes its
## frames: Hearthstead, the walk-in Armory, and the
## island under a live wave. Art-direction verification only - this script
## changes nothing and the files it writes are gitignored.
##
##   .runtime/godot/Godot_v4.7.2-stable_win64_console.exe --path . \
##       --script res://tools/ui_theme/capture_rogue.gd --resolution 1440x900

const TOWN_OUT := "res://.runtime/capture_rogue_town.png"
const ISLAND_OUT := "res://.runtime/capture_rogue_island.png"
const PointerGate = preload("res://scripts/pointer_gate.gd")
const RewardAim = preload("res://tools/reward_aim_driver.gd")


func _initialize() -> void:
	# The shots frame the aiming HUD; the tool takes no pointer to get it.
	PointerGate.preview_aim = true
	var flow = root.get_node_or_null("/root/GameFlow")
	if flow != null:
		flow.world_start = "town"
		flow.active = false
	var scene: Node = load("res://scenes/warband_world.tscn").instantiate()
	root.add_child(scene)
	_run(scene)


func _run(scene: Node) -> void:
	for _frame in 90:
		await process_frame
	if is_instance_valid(scene.tips):
		scene.tips.hide()
	_capture(TOWN_OUT)
	var town = scene.get("town")
	if town != null:
		var visitor = scene.controller.active_body()
		var square: Vector3 = visitor.global_position
		var orbit = scene.controller.camera_rig
		var yaw: float = orbit.yaw
		orbit.yaw = town.armory.global_rotation.y
		visitor.teleport_to(town.armory.threshold_point() + town.armory.global_basis.z * 8.0, orbit.yaw)
		orbit.follow(visitor, true)
		for _frame in 20:
			await process_frame
		_capture("res://.runtime/capture_rogue_armory_approach.png")
		visitor.teleport_to(town.armory.to_global(Vector3(0, 0, 14)), orbit.yaw)
		orbit.follow(visitor, true)
		for _frame in 20:
			await process_frame
		_capture("res://.runtime/capture_rogue_armory.png")
		visitor.teleport_to(square, yaw)
		orbit.yaw = yaw
		orbit.follow(visitor, true)
	var run = scene.get("roguelite")
	if run != null:
		run.start_run()
		for _frame in 45:
			await process_frame
		run.tick(2.5)
		run.tick(2.5)
		for _frame in 90:
			await process_frame
		_capture(ISLAND_OUT)
		# The other two islands, built and stood on: the cave's dripstone and the
		# pit's colonnade are the two the first island never shows.
		var biomes := ["caves", "arena"]
		for index in biomes.size():
			run.stage_index = index + 1
			run.biome_id = str(biomes[index])
			run._build_stage()
			var body = scene.get("bodies")[0] if scene.get("bodies").size() > 0 else null
			if body != null:
				body.global_position = run.stage.entry_posts(1)[0]
			for _frame in 60:
				await process_frame
			_capture("res://.runtime/capture_rogue_%s.png" % str(biomes[index]))
		# The shop level: no wave, the stall, the rack and the portal to the boss.
		run.wave = 9
		run.level = 8
		run.level_cleared = true
		run._begin_level()
		for _frame in 60:
			await process_frame
		_capture("res://.runtime/capture_rogue_shop.png")
		# The three gates a cleared level stands, framed from the party's side on
		# the wood's neutral light: the grey ring, the black rock and bone, the red
		# flesh and ribs.
		run.stage_index = 0
		run.biome_id = "wilderness"
		# A combat clear, so the three doors carry promise cards rather than the
		# boss's hoard: level 12 stands the gates to level 13.
		run.level = 12
		run.wave = 3
		run.boss_level = false
		run.shop_level = false
		run.market_level = false
		run.active_contract = run._starter_contract()
		run._build_stage()
		run._clear_stage_props()
		run.level_cleared = true
		run._clear_level()
		if scene.get("bodies").size() > 0:
			var viewer = scene.get("bodies")[0]
			# Framed from the middle gate's own lintel, wherever the island put it.
			# Capture the rewarded view, not an empty point on an unclaimed floor.
			for serial in run._owed_chests.keys():
				var box: Node3D = run.prop_for_serial(serial)
				if not await _open_and_aim(scene, box, 0):
					quit(1)
					return
				if scene.roguelite_hud.draft_open():
					RewardAim.key(scene, KEY_G)
				if is_instance_valid(run.prop_for_serial(serial)):
					push_error("Gate capture did not settle chest %d" % serial)
					quit(1)
					return
			var gate_at := Vector3.ZERO
			for prop in run._props:
				if is_instance_valid(prop) \
						and str(prop.get_meta("roguelite_prop", "")) == "portal":
					gate_at = (prop as Node3D).global_position
					break
			viewer.global_position = gate_at + Vector3(0.0, 0.0, 6.6)
			viewer.rotation.y = 0.0
		for _frame in 45:
			await process_frame
		_capture("res://.runtime/capture_rogue_gates.png")
		# A fresh reward chest for the world-space item selection shot.
		run._clear_stage_props()
		run.level_cleared = false
		run._clear_level()
		for _frame in 30:
			await process_frame
		var chest: Node3D
		for prop in run._props:
			if is_instance_valid(prop) and str(prop.get_meta("roguelite_prop", "")) == "chest" \
					and not run._offers_for(int(prop.get_meta("serial")), run.local_peer()).is_empty():
				chest = prop
				break
		if chest == null or not await _open_and_aim(scene, chest, 1):
			push_error("Draft capture has no second reward under the reticle")
			quit(1)
			return
		if not scene.roguelite_hud.draft_open():
			push_error("Capture needs a choice chest, not an immediate payout")
			quit(1)
			return
		await RenderingServer.frame_post_draw
		_capture("res://.runtime/capture_rogue_draft.png")
		RewardAim.key(scene, KEY_G)
	quit()


func _open_and_aim(scene, chest: Node3D, index: int) -> bool:
	var body = scene.controller.active_body()
	var rig: PossessionCamera = scene.controller.camera_rig
	var serial := int(chest.get_meta("serial"))
	body.teleport_to(chest.global_position - scene.controller.view_forward() * 2.5, rig.yaw)
	rig.follow(body, true)
	RewardAim.key(scene, KEY_G)
	if scene.roguelite.prop_for_serial(serial) == null:
		return true # Immediate payout (key, gear or hoard); no draft to aim.
	return await RewardAim.aim(scene, index)


func _capture(path: String) -> void:
	var image := root.get_texture().get_image()
	if image == null:
		print("ROGUE_CAPTURE_MISS ", path)
		return
	image.save_png(path)
	print("ROGUE_CAPTURE_OK ", path, " ", image.get_size())
