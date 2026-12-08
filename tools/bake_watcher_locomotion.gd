extends SceneTree
## Rebuild the watcher-only AnimationLibrary from the imported, unmodified Ranger.
## Godot --headless --path . --script res://tools/bake_watcher_locomotion.gd
## Skeleton space here is Y-up, +Z toward the face and +X anatomical left.
const SOURCE := "res://assets/characters/ironwood_ranger.glb"
const OUTPUT := "res://assets/characters/watchers/watcher_locomotion.res"
const FPS := 60
const DUTY := 0.6
const SIDES := ["l", "r"]

var skel: Skeleton3D
var bone := {}
var neutral: Array[Transform3D] = []
var skel_path: NodePath

func _initialize() -> void:
	_bake.call_deferred()

func _bake() -> void:
	var scene := load(SOURCE) as PackedScene
	if scene == null:
		push_error("Import the shipped Ranger before baking.")
		quit(1)
		return
	var model := scene.instantiate()
	root.add_child(model)
	skel = model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var player := model.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	if skel.get_bone_count() != 65 or not player.has_animation("Idle_Loop"):
		push_error("Expected the shipped Ranger skeleton and Idle_Loop.")
		quit(1)
		return
	skel_path = player.get_node(player.root_node).get_path_to(skel)
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	player.play("Idle_Loop")
	player.seek(0.0, true)
	for i in skel.get_bone_count():
		bone[skel.get_bone_name(i)] = i
		neutral.append(skel.get_bone_pose(i))
	var library := AnimationLibrary.new()
	for spec in [["Watcher_Side_Left", Vector3.RIGHT, 0.64],
			["Watcher_Side_Right", Vector3.LEFT, 0.64], ["Watcher_Backstep", Vector3.FORWARD, 0.90]]:
		var clip := _make_clip(spec[0], spec[1], spec[2])
		if clip == null or library.add_animation(spec[0], clip) != OK:
			quit(1)
			return
	var err := ResourceSaver.save(library, OUTPUT, ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		push_error("Cannot save %s: %s" % [OUTPUT, error_string(err)])
	else:
		print("Wrote ", OUTPUT)
	quit(0 if err == OK else 1)

# Local rest-relative swing is NOT assumed to coincide with a limb hinge. All
# anatomical posing below uses skeleton-space axes, then writes parent-local TRS.
func _turn(id: int, axis: Vector3, angle: float) -> void:
	var pose := skel.get_bone_global_pose(id)
	pose.basis = Basis(axis, angle) * pose.basis
	skel.set_bone_global_pose(id, pose)

func _pose_upper(phase: float, lateral: bool) -> void:
	for i in neutral.size():
		skel.set_bone_pose(i, neutral[i])
	skel.reset_bone_pose(bone.root)
	skel.reset_bone_pose(bone.pelvis)
	var transfer := cos(TAU * (phase - 0.30)) # Loaded over the middle of stance.
	var exchange := sin(TAU * (phase - 0.30))
	var pelvis := skel.get_bone_global_rest(bone.pelvis)
	pelvis.origin += Vector3((0.106 if lateral else 0.073) * transfer,
			-0.107 + 0.015 * cos(2.0 * TAU * (phase - 0.30)), 0.009 * exchange)
	pelvis.basis = Basis(Vector3.BACK, -0.049 * transfer) * Basis(Vector3.UP,
			(0.049 if lateral else 0.104) * exchange) * pelvis.basis
	skel.set_bone_global_pose(bone.pelvis, pelvis)
	_turn(bone.spine_01, Vector3.RIGHT, 0.045) # Cautious, knees soft, slight lean forward.
	_turn(bone.spine_02, Vector3.BACK, 0.057 * transfer)
	_turn(bone.spine_03, Vector3.UP, -(0.08 if lateral else 0.16) * exchange)
	_turn(bone.neck_01, Vector3.UP, 0.032 * exchange)
	for side: String in SIDES:
		var sign_x := 1.0 if side == "l" else -1.0
		_turn(bone["upperarm_" + side], Vector3.BACK, sign_x * (0.045 + 0.041 * sign_x * transfer))
		_turn(bone["upperarm_" + side], Vector3.RIGHT, sign_x * (0.059 if lateral else 0.142) * exchange)
		_turn(bone["lowerarm_" + side], Vector3.RIGHT, -0.095 + sign_x * 0.038 * transfer)

# Aim the *measured* bind segment, preserving its twist and fixed length.
func _aim(id: int, child: int, end: Vector3) -> void:
	var t := skel.get_bone_global_pose(id)
	var rest := skel.get_bone_global_rest(id)
	var from := (skel.get_bone_global_rest(child).origin - rest.origin).normalized()
	t.basis = Basis(Quaternion(from, (end - t.origin).normalized())) * rest.basis
	skel.set_bone_global_pose(id, t)

# Boot contact landmarks in bone-local coordinates, shared with Archer._boot_low_point.
func _sole(side: String) -> float:
	var s := 1.0 if side == "l" else -1.0
	var foot := skel.get_bone_global_pose(bone["foot_" + side])
	var ball := skel.get_bone_global_pose(bone["ball_" + side])
	var tip := skel.get_bone_global_pose(bone["ball_leaf_" + side])
	return minf(minf((foot * Vector3(-0.026*s, 0.029, 0.086)).y,
			(foot * Vector3(0.042*s, 0.079, 0.060)).y), minf((foot * Vector3(-0.033*s, 0.092, 0.054)).y,
			minf((ball * Vector3(-0.062*s, 0.048, -0.018)).y, (tip * Vector3(-0.007*s, 0.034, -0.003)).y)))

func _pose_leg(side: String, phase: float, travel: Vector3, stride: float) -> bool:
	var thigh: int = bone["thigh_" + side]
	var calf: int = bone["calf_" + side]
	var foot: int = bone["foot_" + side]
	var ball: int = bone["ball_" + side]
	var tip: int = bone["ball_leaf_" + side]
	for id: int in [thigh, calf, foot, ball, tip]:
		skel.reset_bone_pose(id)
	var sign_x := 1.0 if side == "l" else -1.0
	var lateral := travel.x != 0.0
	var q := fposmod(phase - (0.0 if side == "l" else 0.5), 1.0)
	var swing := clampf((q - DUTY) / (1.0 - DUTY), 0.0, 1.0)
	var lift := sin(PI * swing) ** 2
	# During stance the sole moves opposite actual travel at constant speed.
	# Cubic recovery has the same velocity at takeoff and touchdown; neither
	# the lift nor the swing ankle roll adds a kink across the loop seam.
	var sweep := stride * (DUTY * 0.5 - q + smoothstep(0.0, 1.0, swing))
	var rest := skel.get_bone_global_rest(foot)
	var foot_pose := rest
	foot_pose.origin.x = sign_x * (0.226 if lateral else 0.132)
	foot_pose.origin.z += sign_x * (0.030 if lateral else 0.012)
	foot_pose.origin += travel * sweep
	foot_pose.basis = Basis(Vector3.RIGHT, (-0.050 if lateral else -0.128) * lift) * rest.basis
	skel.set_bone_global_pose(foot, foot_pose)
	_turn(ball, Vector3.RIGHT, -0.080 * lift)
	foot_pose.origin.y += (0.088 if lateral else 0.104) * lift - _sole(side)
	# Solve a two-link knee analytically; reject impossible targets instead of
	# stretching a thigh or writing a compensating translation onto the ankle.
	var hip := skel.get_bone_global_pose(thigh).origin
	var line := foot_pose.origin - hip
	var length := line.length()
	var a := skel.get_bone_rest(calf).origin.length()
	var b := skel.get_bone_rest(foot).origin.length()
	if length >= a + b or length <= absf(a - b):
		push_error("Unreachable %s foot at phase %.3f (%.4f m)" % [side, phase, length])
		return false
	var axis := line / length
	var pole := Vector3(0.12 * sign_x, 0, 1).slide(axis).normalized()
	var along := (a*a - b*b + length*length) / (2.0 * length)
	var knee := hip + axis * along + pole * sqrt(maxf(0.0, a*a - along*along))
	skel.reset_bone_pose(foot)
	_aim(thigh, calf, knee)
	_aim(calf, foot, foot_pose.origin)
	# Keep bind translation exactly. Only the solved orientation goes on the ankle.
	var solved := skel.get_bone_global_pose(foot)
	solved.basis = foot_pose.basis
	skel.set_bone_global_pose(foot, solved)
	return true

func _make_clip(label: String, travel: Vector3, stride: float) -> Animation:
	var clip := Animation.new()
	clip.resource_name = label
	clip.length = 1.0
	clip.step = 1.0 / FPS
	clip.loop_mode = Animation.LOOP_LINEAR
	for i in neutral.size():
		var path := NodePath("%s:%s" % [skel_path, skel.get_bone_name(i)])
		for kind: Animation.TrackType in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D]:
			clip.track_set_path(clip.add_track(kind), path)
	var start := Vector3.ZERO
	var travel_measured := 0.0
	var max_clearance := 0.0
	for frame in FPS + 1:
		var t := float(frame) / FPS
		var phase := fmod(t, 1.0)
		_pose_upper(phase, travel.x != 0.0)
		for side: String in SIDES:
			if not _pose_leg(side, phase, travel, stride):
				return null
			max_clearance = maxf(max_clearance, _sole(side))
		var left := skel.get_bone_global_pose(bone.foot_l).origin
		if frame == 0:
			start = left
		if frame == roundi(FPS * DUTY):
			travel_measured = (start - left).dot(travel) / DUTY
		for i in neutral.size():
			clip.position_track_insert_key(i*3, t, skel.get_bone_pose_position(i))
			clip.rotation_track_insert_key(i*3+1, t, skel.get_bone_pose_rotation(i).normalized())
			clip.scale_track_insert_key(i*3+2, t, skel.get_bone_pose_scale(i))
	# Preserve complete TRS coverage while storing static finger/scale channels once.
	for track in clip.get_track_count():
		var first: Variant = clip.track_get_key_value(track, 0)
		var constant := true
		for key in range(1, clip.track_get_key_count(track)):
			var value: Variant = clip.track_get_key_value(track, key)
			if not first.is_equal_approx(value):
				constant = false
				break
		if constant:
			for key in range(clip.track_get_key_count(track)-1, 0, -1):
				clip.track_remove_key(track, key)
	print("%s: %.4f m/cycle, %.4f m peak sole clearance" % [label, travel_measured, max_clearance])
	return clip
