extends SceneTree
## Rebuild the watcher-only AnimationLibrary from the imported, unmodified Ranger.
## Godot --headless --path . --script res://tools/bake_watcher_locomotion.gd
## Skeleton space here is Y-up, +Z toward the face and +X anatomical left.
const SOURCE := "res://assets/characters/ironwood_ranger.glb"
const OUTPUT := "res://assets/characters/watchers/watcher_locomotion.res"
const FPS := 60
# Contact pairs are centred on the same samples across every take. The walk
# double-supports for four frames; pursuit has ten frames of flight per step.
const MID := 0.30
const WALK_DUTY := 34.0 / FPS
const RUN_DUTY := 20.0 / FPS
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
	library.set_meta(&"midstance", MID)
	library.set_meta(&"support", Vector2(WALK_DUTY, RUN_DUTY))
	for spec in [["Watcher_Walk", Vector3.BACK, 1.36, 2.42],
			["Watcher_Side_Left", Vector3.RIGHT, 0.80, 1.48],
			["Watcher_Side_Right", Vector3.LEFT, 0.80, 1.48],
			["Watcher_Backstep", Vector3.FORWARD, 1.04, 1.80]]:
		for running in [false, true]:
			var label := str(spec[0]) + ("_Fast" if running else "")
			var clip := _make_clip(label, spec[1], spec[3 if running else 2], running)
			if clip == null or library.add_animation(label, clip) != OK:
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

func _pose_upper(phase: float, travel: Vector3, running: bool) -> void:
	for i in neutral.size():
		skel.set_bone_pose(i, neutral[i])
	skel.reset_bone_pose(bone.root)
	skel.reset_bone_pose(bone.pelvis)
	var lateral := travel.x != 0.0
	var beat := TAU * (phase - MID)
	var load := cos(beat)
	var reach := sin(beat) * (0.38 if lateral else travel.z)
	var pelvis := skel.get_bone_global_rest(bone.pelvis)
	# On a walk the body vaults over a straightening leg. On a run it
	# compresses on that very beat, rising only after the trailing push.
	var sway := (0.052 if lateral else 0.032) * (0.72 if running else 1.0)
	var sink := -0.103 - 0.031 * cos(2.0 * beat + 0.25) if running else -0.079 + 0.023 * cos(2.0 * beat)
	pelvis.origin += Vector3(sway * load, sink - (0.029 if lateral else 0.0), 0.011 * sin(2.0 * beat))
	var hip_turn := (0.162 if running else 0.115) * reach
	pelvis.basis = Basis(Vector3.BACK, 0.044 * load) * Basis(Vector3.UP, hip_turn) * pelvis.basis
	skel.set_bone_global_pose(bone.pelvis, pelvis)
	var pitch := (0.19 if running and travel.z > 0.0 else 0.085) + 0.016 * sin(2.0 * beat)
	_turn(bone.spine_01, Vector3.RIGHT, pitch)
	_turn(bone.spine_02, Vector3.BACK, -0.062 * load - travel.x * (0.10 if running else 0.05))
	_turn(bone.spine_02, Vector3.UP, -hip_turn)
	_turn(bone.spine_03, Vector3.UP, -0.103 * reach)
	_turn(bone.neck_01, Vector3.RIGHT, -pitch * 0.70)
	_turn(bone.neck_01, Vector3.UP, 0.085 * reach)
	# Opposite shoulder leads. Keep the loaded right arm closer to the
	# ribs; the free elbow drives further and follows the shoulder late.
	for side: String in SIDES:
		var s := 1.0 if side == "l" else -1.0
		var drive := (0.44 if running else 0.23) * (1.0 if side == "l" else 0.72)
		_turn(bone["clavicle_" + side], Vector3.UP, -0.045 * reach)
		_turn(bone["upperarm_" + side], Vector3.BACK, s * 0.09 + 0.04 * load)
		_turn(bone["upperarm_" + side], Vector3.RIGHT, (0.17 if running else 0.05) - s * drive * reach)
		_turn(bone["lowerarm_" + side], Vector3.RIGHT, (-0.65 if running else -0.24) + s * 0.10 * cos(beat - 0.38))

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

# Author the ankle in skeleton space. Sweep velocity matches across the
# loop and both contact edges. Roll about the heel on arrival and the ball
# of the foot at push-off, not about an ankle suspended above the floor.
func _ankle(side: String, phase: float, travel: Vector3, stride: float, running: bool) -> Transform3D:
	var foot: int = bone["foot_" + side]
	var ball: int = bone["ball_" + side]
	for part in ["thigh_", "calf_", "foot_", "ball_", "ball_leaf_"]:
		skel.reset_bone_pose(bone[part + side])
	var s := 1.0 if side == "l" else -1.0
	var lateral := travel.x != 0.0
	var duty := RUN_DUTY if running else WALK_DUTY
	var q := fposmod(phase - MID + 0.5 * duty + (0.5 if side == "r" else 0.0), 1.0)
	var swing := clampf((q - duty) / (1.0 - duty), 0.0, 1.0)
	var sweep := stride * (duty * 0.5 - q + smoothstep(0.0, 1.0, swing))
	var lift := sin(PI * swing) ** 2
	var roll := smoothstep(0.70 * duty, duty, q) * (1.0 - smoothstep(0.25, 0.90, swing))
	var land := 1.0 - smoothstep(0.0, 0.26 * duty, q) + smoothstep(0.65, 1.0, swing)
	var pitch := 0.0
	if travel.z > 0.0:
		pitch = (0.49 if running else 0.32) * roll - (0.065 if running else 0.12) * land
	elif travel.z < 0.0:
		pitch = 0.16 * land - 0.09 * roll
	else:
		pitch = 0.075 * roll
	var spin := Basis(Vector3.RIGHT, pitch)
	var pivot := Vector3(0.0, -0.095, 0.148 if pitch > 0.0 else -0.020)
	var pose := skel.get_bone_global_rest(foot)
	pose.origin.x = s * (0.253 if lateral else (0.082 if running else 0.109))
	pose.origin.z += 0.035 + s * (0.048 if lateral else 0.009)
	pose.origin += travel * sweep
	if lateral:
		# The closing shoe gathers under the body before changing direction.
		pose.origin.x = s * maxf(0.048, s * pose.origin.x)
	var clearance := (0.112 if lateral else 0.178) if running else (0.067 if lateral else 0.082)
	pose.origin.y = 0.103 + clearance * lift * (1.0 + 0.24 * sin(TAU * swing))
	pose.origin += pivot - spin * pivot
	pose.basis = spin * pose.basis
	_turn(ball, Vector3.RIGHT, -0.72 * maxf(0.0, pitch) * (1.0 - lift))
	return pose


func _pose_leg(side: String, foot_pose: Transform3D, phase: float) -> bool:
	var thigh: int = bone["thigh_" + side]
	var calf: int = bone["calf_" + side]
	var foot: int = bone["foot_" + side]
	var sign_x := 1.0 if side == "l" else -1.0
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

func _make_clip(label: String, travel: Vector3, stride: float, running: bool) -> Animation:
	var clip := Animation.new()
	clip.resource_name = label
	clip.length = 1.0
	clip.step = 1.0 / FPS
	clip.loop_mode = Animation.LOOP_LINEAR
	for i in neutral.size():
		var path := NodePath("%s:%s" % [skel_path, skel.get_bone_name(i)])
		for kind: Animation.TrackType in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D]:
			clip.track_set_path(clip.add_track(kind), path)
	var support_start := Vector3.ZERO
	var support_end := Vector3.ZERO
	var max_clearance := 0.0
	for frame in FPS + 1:
		var t := float(frame) / FPS
		var phase := fmod(t, 1.0)
		_pose_upper(phase, travel, running)
		var ankles := []
		var drop := 0.0
		for side: String in SIDES:
			var goal := _ankle(side, phase, travel, stride, running)
			ankles.append(goal)
			# Lower the shared pelvis for a long reach, leaving both knees
			# soft. Never stretch the shin or translate the ankle in its socket.
			var reach := skel.get_bone_rest(bone["calf_" + side]).origin.length() \
				+ skel.get_bone_rest(bone["foot_" + side]).origin.length() - 0.009
			var span := skel.get_bone_global_pose(bone["thigh_" + side]).origin - goal.origin
			drop = maxf(drop, span.y - sqrt(maxf(0.0, reach * reach - span.x * span.x - span.z * span.z)))
		var pelvis := skel.get_bone_global_pose(bone.pelvis)
		pelvis.origin.y -= drop
		skel.set_bone_global_pose(bone.pelvis, pelvis)
		for i in SIDES.size():
			if not _pose_leg(SIDES[i], ankles[i], phase):
				return null
			max_clearance = maxf(max_clearance, _sole(SIDES[i]))
		# Measure the flat part between heel strike and toe roll. This is
		# also the stride used for distance matching by the live mixer.
		if frame == roundi(MID * FPS) - 3:
			support_start = skel.get_bone_global_pose(bone.foot_l).origin
		if frame == roundi(MID * FPS) + 3:
			support_end = skel.get_bone_global_pose(bone.foot_l).origin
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
	var travel_measured := (support_start - support_end).dot(travel) * FPS / 6.0
	if absf(travel_measured - stride) > 0.001:
		push_error("%s measured %.4f m per cycle, wanted %.4f" % [label, travel_measured, stride])
		return null
	clip.set_meta(&"stride", stride)
	print("%s: %.4f m/cycle, %.4f m peak sole clearance" % [label, travel_measured, max_clearance])
	return clip
