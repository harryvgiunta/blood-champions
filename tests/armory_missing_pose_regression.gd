extends "res://tools/armory_rehearsal.gd"
## A physical negative control: leave the gameplay press, hit, phase clocks,
## snapshots and visible bow intact. Only freeze the COPY'S actual arm bones.
## A sampler trusting the wire phase or an arrow birth would pass this shot.
## python tools/run_tests.py --only armory_missing_pose_regression

func _run() -> void:
	var user_dir := OS.get_user_data_dir().replace("\\", "/").simplify_path().to_lower()
	var sandbox := OS.get_environment("APPDATA" if OS.get_name() == "Windows" else "XDG_DATA_HOME").replace("\\", "/").simplify_path().to_lower()
	if DisplayServer.get_name() != "headless" or not sandbox.get_file().begins_with("ironwood-test-appdata-armory_missing_pose_regression") or not user_dir.begins_with(sandbox + "/"):
		push_error("Use python tools/run_tests.py --only armory_missing_pose_regression")
		quit(2)
		return
	_make_stage()
	portraits.append(Looks.profile_for(1))
	_case("bow_short", "", "shoot", 0)
	await _rehearse(plan.front())
	var live_owner := birth >= 0 and impact >= birth and paid >= impact and victim.health < hp_before
	var read_all: bool = row.samples.size() == 3 and active_packet
	var detected: bool = row.errors.has("frozen load pose 1") and row.errors.has("frozen live pose 1") and row.errors.has("frozen recover pose 1")
	var ok: bool = live_owner and read_all and detected
	if not ok: push_error("Frozen-arm control did not discriminate on a live hit: " + str([row.events, row.errors]))
	stage.queue_free()
	await process_frame
	await root.get_node("Audio").finish_playback()
	print("ARMORY_MISSING_POSE_REGRESSION failures=%d" % int(not ok))
	quit(int(not ok))

func _step(send: bool) -> void:
	super(send)
	if tick < 0: return
	var sk: Skeleton3D = actors[1].rig.skeleton
	for side in ["left", "right"]:
		var suffix := "_l" if side == "left" else "_r"
		for part in ["upperarm", "lowerarm", "hand"]:
			sk.set_bone_pose_rotation(sk.find_bone(part + suffix), baseline[1].local[side + "_" + part])
