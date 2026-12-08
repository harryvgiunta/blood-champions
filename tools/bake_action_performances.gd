extends SceneTree
## From an imported checkout: Godot --headless --path . --script res://tools/bake_action_performances.gd
## Append -- --report to write all landmark measurements to .runtime/action_performances.json.
const Score = preload("res://tools/action_direction/performance_score.gd")
const Fit = preload("res://tools/action_direction/performance_fit.gd")
const Trace = preload("res://tools/action_direction/performance_trace.gd")
const RANGER := "res://assets/characters/ironwood_ranger.glb"
const OUTPUT := "res://assets/characters/action_performances.res"
const STAGING := "res://assets/characters/.action_performances.baking.res"
const JOINTS := 65

var sk: Skeleton3D
var player: AnimationPlayer
var sk_path: NodePath
var fit := Fit.new()
var trace := Trace.new()
# Landmark snapshots are the check on the *serialized* bank, not another input
# to the solver. In particular no pose or pole from frame N feeds frame N+1.
var witnesses := {}
var reports: Array[Dictionary] = []

func _initialize() -> void:
	_run.call_deferred()

func _fail(message: String) -> bool:
	push_error("Action bake: " + message)
	return false

func _run() -> void:
	quit(0 if _bake() else 1)

func _bind() -> bool:
	var scene := ResourceLoader.load(RANGER, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if scene == null:
		return _fail("Import the shipped Ranger before baking")
	var model := scene.instantiate()
	root.add_child(model)
	var skeletons := model.find_children("*", "Skeleton3D", true, false)
	var players := model.find_children("*", "AnimationPlayer", true, false)
	if players.size() != 1 or skeletons.size() != 1:
		return _fail("Expected exactly one Ranger skeleton and AnimationPlayer")
	sk = skeletons[0] as Skeleton3D
	player = players[0] as AnimationPlayer
	var anim_root := player.get_node_or_null(player.root_node)
	if anim_root == null or sk.get_bone_count() != JOINTS:
		return _fail("Cannot bind the 65-joint Ranger to its player root")
	sk_path = anim_root.get_path_to(sk)
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	return fit.setup(sk) and trace.setup(sk)

func _check_source(score: Score) -> bool:
	if not player.has_animation(score.source):
		return _fail("%s: Ranger has no imported clip '%s'" % [score.id, score.source])
	var clip := player.get_animation(score.source)
	if clip.length <= 0 or not is_finite(clip.length) or clip.get_track_count() == 0:
		return _fail("%s: empty source %s" % [score.id, score.source])
	for i in clip.get_track_count():
		var path := clip.track_get_path(i)
		if clip.track_get_type(i) not in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D] \
				or path.get_subname_count() != 1 or path.get_concatenated_names() != StringName(str(sk_path)) \
				or sk.find_bone(path.get_subname(0)) < 0 or clip.track_get_key_count(i) == 0:
			return _fail("%s: unexpected Ranger source track %s" % [score.id, path])
	return true

func _snapshot() -> Array[Transform3D]:
	var result: Array[Transform3D] = []
	result.resize(JOINTS)
	for b in JOINTS:
		result[b] = sk.get_bone_pose(b)
	return result

func _restore(snapshot: Array[Transform3D]) -> void:
	for b in JOINTS:
		sk.set_bone_pose(b, snapshot[b])

func _record(score: Score) -> Animation:
	var frames: Array = []
	var retained := {}
	var inputs: Array[Dictionary] = []
	var uses := {}
	for t: float in score.times:
		var key := score.sample(t)
		if key.is_empty() or not is_finite(key.src) or key.src < 0.0 or key.src > 1.0:
			_fail("%s p=%.9f: invalid interpolated source" % [score.id, t])
			return null
		inputs.append(key)
		uses[key.src] = uses.get(key.src, 0) + 1
	var before_fit := {} # Capture only repeated source times, never a fitted frame.
	player.play(score.source, 0.0)
	var duration := player.get_animation(score.source).length
	var root_bone := sk.find_bone("root")
	var root_rest := sk.get_bone_rest(root_bone)
	trace.begin(score.id, score.source, score.seconds)
	for index in inputs.size():
		var p := score.times[index]
		var key := inputs[index]
		var src := float(key.src)
		if before_fit.has(src):
			_restore(before_fit[src])
		else:
			# Match Archer's manual sampler. Imported immutable channels can be
			# absent, so seeking without the reset leaks the last fitted pose.
			sk.reset_bone_poses()
			player.seek(src * duration, true)
			if uses[src] > 1:
				before_fit[src] = _snapshot()
		if not fit.apply(key):
			_fail("%s at p=%.9f src=%.9f: could not fit source" % [score.id, p, src])
			return null
		var frame := _snapshot()
		if not frame[root_bone].is_equal_approx(root_rest):
			_fail("%s at %.9f: root drift" % [score.id, p])
			return null
		for b in JOINTS:
			if not frame[b].is_finite() or not sk.get_bone_pose_scale(b).is_equal_approx(Vector3.ONE):
				_fail("%s at %.9f: nonrigid pose on %s" % [score.id, p, sk.get_bone_name(b)])
				return null
		frames.append(frame)
		var landmark := score.landmarks.has(p)
		if landmark:
			retained[p] = frame
		trace.measure(p, src, landmark, fit.max_foot_error, fit.max_hand_error)
	witnesses[score.id] = retained
	reports.append(trace.report)
	trace.summary()
	return _encode(score, frames)

# Set each complete, canonicalized track in one write. The serialized 3D key
# format is [time, transition, x, y, z (, w)]. Keep constant channels as one
# absolute key so a seek cannot inherit a finger or translation from another clip.
func _encode(score: Score, frames: Array) -> Animation:
	var clip := Animation.new()
	clip.resource_name = score.id
	clip.resource_scene_unique_id = "clip_" + score.id
	clip.length = 1.0
	clip.step = 1.0 / (60.0 * score.seconds)
	clip.loop_mode = Animation.LOOP_NONE
	var clock := PackedFloat32Array(score.times)
	for b in JOINTS:
		var path := NodePath("%s:%s" % [sk_path, sk.get_bone_name(b)])
		var pos := PackedFloat32Array()
		var rot := PackedFloat32Array()
		var first: Transform3D = frames[0][b]
		var first_q := first.basis.get_rotation_quaternion().normalized()
		var previous_q := first_q
		var fixed_pos := true
		var fixed_rot := true
		for i in frames.size():
			var pose: Transform3D = frames[i][b]
			var pt := pose.origin
			var q := pose.basis.get_rotation_quaternion().normalized()
			if previous_q.dot(q) < 0.0:
				q = -q
			previous_q = q
			fixed_pos = fixed_pos and pt.distance_squared_to(first.origin) < 1e-14
			fixed_rot = fixed_rot and q.is_equal_approx(first_q)
			pos.append_array(PackedFloat32Array([clock[i], 1.0, pt.x, pt.y, pt.z]))
			rot.append_array(PackedFloat32Array([clock[i], 1.0, q.x, q.y, q.z, q.w]))
		if fixed_pos:
			pos.resize(5)
		if fixed_rot:
			rot.resize(6)
		var t := clip.add_track(Animation.TYPE_POSITION_3D)
		clip.track_set_path(t, path)
		clip.set("tracks/%d/keys" % t, pos)
		t = clip.add_track(Animation.TYPE_ROTATION_3D)
		clip.track_set_path(t, path)
		clip.set("tracks/%d/keys" % t, rot)
	return clip

func _playback(bank: AnimationLibrary, scores: Array) -> bool:
	if bank.get_animation_list().size() != scores.size() or player.add_animation_library(&"performance", bank) != OK:
		return _fail("Cannot bind serialized performance library")
	for score: Score in scores:
		var path := "performance/" + score.id
		if not player.has_animation(path):
			return _fail("Missing serialized clip " + path)
		player.play(path, 0.0)
		var poses: Dictionary = witnesses[score.id]
		# Deliberately seek backwards, including the held/end frames.
		for i in range(score.landmarks.size() - 1, -1, -1):
			var t := score.landmarks[i]
			var expected: Array = poses[t]
			sk.reset_bone_poses()
			player.seek(t, true)
			for b in JOINTS:
				var actual := sk.get_bone_pose(b)
				var target: Transform3D = expected[b]
				# Compare bases (not angle_to on nearly identical float quats).
				if actual.origin.distance_to(target.origin) > 0.00005 \
						or actual.basis.x.distance_to(target.basis.x) > 0.0002 \
						or actual.basis.y.distance_to(target.basis.y) > 0.0002:
					return _fail("%s @ %.9f: manual player disagrees on %s" % [path, t, sk.get_bone_name(b)])
	return true

func _report() -> bool:
	if not OS.get_cmdline_user_args().has("--report"):
		return true
	var folder := ProjectSettings.globalize_path("res://.runtime")
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		return _fail("Cannot create report directory " + folder)
	var f := FileAccess.open(folder.path_join("action_performances.json"), FileAccess.WRITE)
	if f == null:
		return _fail("Cannot open requested report: " + error_string(FileAccess.get_open_error()))
	f.store_string(JSON.stringify(reports, "\t", true, true))
	f.flush()
	return f.get_error() == OK

func _bake() -> bool:
	var scores := Score.load_all()
	if scores.size() != 55 or not _bind():
		return false
	for score: Score in scores:
		if not _check_source(score):
			return false
	var bank := AnimationLibrary.new()
	for score: Score in scores:
		var clip := _record(score)
		if clip == null or bank.add_animation(score.id, clip) != OK:
			return _fail("Aborting before publication: " + score.id)
	player.stop()
	var err := ResourceSaver.save(bank, STAGING, ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		return _fail("Cannot stage bank: " + error_string(err))
	# Preserve an existing asset UID on repeat bakes; never load or modify a
	# cached library held by an autoload. Publish only the playback-checked file.
	if FileAccess.file_exists(OUTPUT):
		var uid := ResourceLoader.get_resource_uid(OUTPUT)
		if uid != ResourceUID.INVALID_ID:
			err = ResourceSaver.set_uid(STAGING, uid)
	var saved := ResourceLoader.load(STAGING, "AnimationLibrary", ResourceLoader.CACHE_MODE_IGNORE) as AnimationLibrary
	var ok := err == OK and saved != null and _playback(saved, scores) and _report()
	var tmp := ProjectSettings.globalize_path(STAGING)
	if ok:
		err = DirAccess.rename_absolute(tmp, ProjectSettings.globalize_path(OUTPUT))
		if err == OK:
			print("BAKED_ACTION_PERFORMANCES count=%d bytes=%d path=%s" % [scores.size(), FileAccess.get_size(OUTPUT), OUTPUT])
			return true
	DirAccess.remove_absolute(tmp)
	return _fail("Did not publish performance bank%s" % (": " + error_string(err) if err != OK else ""))
