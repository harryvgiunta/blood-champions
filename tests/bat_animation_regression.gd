extends SceneTree
## Real imported bat motion, sampled deterministically without a game scene.
const Visual = preload("res://scripts/flying_mob_visual.gd")
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, text: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("BAT_ANIMATION_FAIL " + text)

func _pose(skeleton: Skeleton3D) -> Array[Transform3D]:
	var result: Array[Transform3D] = []
	for index in skeleton.get_bone_count():
		result.append(skeleton.get_bone_pose(index))
	return result

func _same_pose(a: Array[Transform3D], b: Array[Transform3D]) -> bool:
	for index in a.size():
		if not a[index].is_equal_approx(b[index]):
			return false
	return true

func _advance(player: AnimationPlayer, seconds: float) -> void:
	# AnimationPlayer updates cross-fade weights on successive evaluations.
	# One large advance can cross the blend while still applying its old weight.
	var remaining := seconds
	while remaining > 0.000001:
		var delta := minf(remaining, 1.0 / 60.0)
		player.advance(delta)
		remaining -= delta

func _sample(visual, state: String, elapsed: float) -> void:
	visual.set_combat(state, elapsed)
	visual._animate(1.0 / 60.0)

func _materials(node: Node) -> void:
	if node is MeshInstance3D:
		var mesh := node as MeshInstance3D
		check(mesh.skin != null, "bat remains a skinned authored mesh")
		for index in mesh.mesh.get_surface_count():
			var material := mesh.get_active_material(index) as StandardMaterial3D
			check(material != null, "bat surface preserves its imported PBR material")
			if material != null:
				check(material.albedo_texture != null and material.normal_texture != null
					and material.roughness_texture != null, "bat retains pigment, normal and roughness atlases")
	for child in node.get_children():
		_materials(child)

func run() -> void:
	var bat := Visual.new()
	bat.mob_id = "screech_bat"
	root.add_child(bat)
	bat.set_process(false)
	var player: AnimationPlayer = bat._player
	var skeleton: Skeleton3D = bat._skeleton
	check(player != null and skeleton != null, "real bat GLB provides player and skeleton")
	if player == null or skeleton == null:
		bat.free()
		quit(1)
		return
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for entry in [["ScreechBat_Spray", 0.6], ["ScreechBat_Death", 1.4], ["ScreechBat_Attack", 1.2]]:
		check(player.has_animation(entry[0]), "imported clip exists: " + str(entry[0]))
		if not player.has_animation(entry[0]):
			bat.free()
			quit(1)
			return
		check(absf(player.get_animation(entry[0]).length - float(entry[1])) < 0.001,
			"imported clip keeps authored duration: " + str(entry[0]))
	check(player.get_animation("ScreechBat_Spray").loop_mode == Animation.LOOP_LINEAR,
		"sustained spray is a loop")
	check(player.get_animation("ScreechBat_Death").loop_mode == Animation.LOOP_NONE,
		"airborne death plays once")
	_materials(bat._instance)
	var root_index := skeleton.find_bone("root")
	var wing := skeleton.find_bone("wing_arm_r")
	var pelvis := skeleton.find_bone("pelvis")
	var jaw := skeleton.find_bone("jaw")
	check(root_index >= 0 and wing >= 0 and pelvis >= 0 and jaw >= 0, "authored deformation hierarchy survives import")
	if root_index < 0 or wing < 0 or pelvis < 0 or jaw < 0:
		bat.free()
		quit(1)
		return
	var initial_root := skeleton.get_bone_pose(root_index)
	var initial_model: Transform3D = bat._instance.transform
	_sample(bat, "CAST", 0.25)
	check(bat._clip == "ScreechBat_Attack" and absf(player.current_animation_position - 0.25) < 0.001,
		"anticipation samples the original attack before the half-second release")
	_sample(bat, "CAST", 0.65)
	var first_wing := skeleton.get_bone_pose_rotation(wing)
	var first_jaw := skeleton.get_bone_pose_rotation(jaw)
	_sample(bat, "CAST", 0.95)
	check(first_wing.angle_to(skeleton.get_bone_pose_rotation(wing)) > 0.5,
		"active scream contains a real wing power cycle")
	check(first_jaw.angle_to(Quaternion.IDENTITY) > 0.5
		and skeleton.get_bone_pose_rotation(jaw).angle_to(Quaternion.IDENTITY) > 0.5,
		"jaw stays open throughout the sustained scream")
	# Both user-specified ordinary endpoints and both longer boss endpoints.
	for duration in [0.3, 2.0, 2.5, 4.0]:
		_sample(bat, "CAST", 0.5 + duration - 0.01)
		check(bat._clip == "ScreechBat_Spray"
			and absf(player.current_animation_position - fposmod(duration - 0.01, 0.6)) < 0.001,
			"spray remains animated until authoritative CAST ends at %.2fs" % duration)
	_sample(bat, "CAST", 0.67)
	var first_cycle := _pose(skeleton)
	_sample(bat, "CAST", 3.67)
	check(_same_pose(first_cycle, _pose(skeleton)), "long CAST loops the real imported pose without freezing or phase drift")
	_sample(bat, "CAST", 1.1 - 0.0001)
	var seam_before := skeleton.get_bone_pose_rotation(wing)
	_sample(bat, "CAST", 1.1 + 0.0001)
	check(seam_before.angle_to(skeleton.get_bone_pose_rotation(wing)) < 0.005, "spray wingbeat crosses its loop seam continuously")
	for elapsed in [0.0, 0.175, 0.35]:
		_sample(bat, "RECOVER", elapsed)
		check(bat._clip == "ScreechBat_Attack" and absf(player.current_animation_position - (0.85 + elapsed)) < 0.001,
			"recovery samples original Attack 0.85..1.2, not a second anticipation")
	_sample(bat, "CIRCLE", 0.0)
	check(bat._clip == "ScreechBat_Idle", "recovery exits cleanly into flight")
	# Exercise sustained achieved motion with a scaled, yawed presentation parent.
	bat.scale = Vector3.ONE * 5.0
	bat.rotation.y = 0.7
	var visual_basis := bat.basis
	for index in 360:
		bat.set_motion(Vector3(9.0, 3.0, -6.0), false)
		bat._animate(1.0 / 60.0)
	check(bat.basis.is_equal_approx(visual_basis), "bank never changes physics-facing or boss scale ownership")
	check(bat._instance.position.is_equal_approx(initial_model.origin)
		and bat._instance.basis.get_scale().is_equal_approx(initial_model.basis.get_scale()),
		"bank composes from imported basis without model-root drift or accumulating scale")
	check(absf(bat._flight_tilt.y) > 0.05 and absf(bat._flight_tilt.y) <= 0.28
		and absf(bat._flight_tilt.x) <= 0.16, "achieved travel produces a modest visible bank and climb pitch")
	check(skeleton.get_bone_pose(root_index).is_equal_approx(initial_root), "long flight and spray keep authored root stationary")
	bat.die()
	player.advance(0.0)
	var death_start := skeleton.get_bone_pose_rotation(pelvis)
	_advance(player, 0.65)
	check(death_start.angle_to(skeleton.get_bone_pose_rotation(pelvis)) > 0.4,
		"death visibly rolls and buckles the authored body, not just the visual root")
	_advance(player, 0.75)
	var final_pose := _pose(skeleton)
	player.advance(3.0)
	bat._animate(3.0)
	check(_same_pose(final_pose, _pose(skeleton)), "death holds its final limp pose after playback ends")
	_sample(bat, "CAST", 3.0)
	check(bat._clip == "ScreechBat_Death" and _same_pose(final_pose, _pose(skeleton)),
		"late replicated CAST cannot restart spray after death")
	check(skeleton.get_bone_pose(root_index).is_equal_approx(initial_root)
		and bat._instance.position.is_equal_approx(initial_model.origin), "death delegates all root travel to gameplay physics")
	var metadata: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/characters/flying/ironwood_screech_bat.json"))
	check(float(metadata.root_translation_drift) == 0.0 and float(metadata.death_ground_clearance_m) >= 0.0
		and float(metadata.death_ground_clearance_m) < 0.03, "measured final skin rests above ground with zero authored root drift")
	bat.free()
	print("BAT_ANIMATION_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)
