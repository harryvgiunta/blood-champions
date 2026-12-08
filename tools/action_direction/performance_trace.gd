extends RefCounted
## Measurements in Ranger skeleton metres, before runtime aim, capsule flight or
## terrain placement. The 1 m probe on the actual grip axis is a common ruler
## for comparing swings, not a claim about the length of the equipped weapon.
const META := "res://assets/characters/ironwood_ranger.json"

var sk: Skeleton3D
var bone := {}
var probe_local: Vector3
var report := {}
var marks: Array[Dictionary] = []
var _prior_probe: Vector3
var _prior_hand: Vector3
var _prior_forward: Vector3
var _first := true

func setup(skeleton: Skeleton3D) -> bool:
	sk = skeleton
	for i in sk.get_bone_count():
		bone[String(sk.get_bone_name(i))] = i
	for name_ in ["pelvis", "Head", "spine_03", "hand_l", "hand_r", "foot_l", "foot_r",
			"ball_l", "ball_r", "ball_leaf_l", "ball_leaf_r"]:
		if not bone.has(name_):
			push_error("Cannot measure missing Ranger landmark: " + name_)
			return false
	var meta: Variant = JSON.parse_string(FileAccess.get_file_as_string(META))
	if not meta is Dictionary or not meta.get("sword_grip") is Dictionary:
		push_error("Cannot resolve Ranger grip metadata: " + META)
		return false
	var pos: Variant = meta.sword_grip.get("position")
	var rot: Variant = meta.sword_grip.get("rotation")
	if not pos is Array or pos.size() != 3 or not rot is Array or rot.size() != 4:
		push_error("Malformed Ranger grip")
		return false
	var q := Quaternion(rot[0], rot[1], rot[2], rot[3])
	probe_local = Vector3(pos[0], pos[1], pos[2]) + q.normalized() * Vector3.FORWARD
	return q.is_finite() and q.is_normalized() and probe_local.is_finite()

func begin(id: String, source: String, seconds: float) -> void:
	_first = true
	marks = []
	report = {"id": id, "source": source, "seconds": seconds, "samples": 0,
		"probe_travel_m": 0.0, "right_wrist_travel_m": 0.0, "pelvis_turn_deg": 0.0,
		"sole_min_m": INF, "sole_max_m": -INF, "highest_lower_sole_m": -INF,
		"foot_fit_error_max_m": 0.0, "hand_clamp_max_m": 0.0, "landmarks": marks}

func _pose(b: String) -> Transform3D:
	return sk.get_bone_global_pose(bone[b])

# The same five in-boot tread landmarks as bake_watcher_locomotion and Archer.
# This is the height of the lowest landmark, not a skinned-mesh bounding box.
func _sole(side: String) -> float:
	var s := 1.0 if side == "l" else -1.0
	var foot := _pose("foot_" + side)
	var ball := _pose("ball_" + side)
	var tip := _pose("ball_leaf_" + side)
	return minf(minf((foot * Vector3(-0.026*s, 0.029, 0.086)).y,
			(foot * Vector3(0.042*s, 0.079, 0.060)).y), minf((foot * Vector3(-0.033*s, 0.092, 0.054)).y,
			minf((ball * Vector3(-0.062*s, 0.048, -0.018)).y, (tip * Vector3(-0.007*s, 0.034, -0.003)).y)))

func _xyz(v: Vector3) -> Array:
	return [v.x, v.y, v.z]

func measure(p: float, src: float, landmark: bool, foot_error: float, hand_error: float) -> void:
	var wrist := _pose("hand_r")
	var probe := wrist * probe_local
	var hip := _pose("pelvis")
	# Unwrap skeleton-space pelvis yaw, not Euler angles of the tilted bone.
	var facing := (hip.basis * sk.get_bone_global_rest(bone.pelvis).basis.inverse()) * Vector3.BACK
	facing.y = 0.0
	if not _first:
		report.probe_travel_m += probe.distance_to(_prior_probe)
		report.right_wrist_travel_m += wrist.origin.distance_to(_prior_hand)
		if facing.length_squared() > 0.0001 and _prior_forward.length_squared() > 0.0001:
			report.pelvis_turn_deg += rad_to_deg(_prior_forward.signed_angle_to(facing, Vector3.UP))
	_prior_probe = probe
	_prior_hand = wrist.origin
	_prior_forward = facing
	_first = false
	var left := _sole("l")
	var right := _sole("r")
	report.samples += 1
	report.sole_min_m = minf(report.sole_min_m, minf(left, right))
	report.sole_max_m = maxf(report.sole_max_m, maxf(left, right))
	report.highest_lower_sole_m = maxf(report.highest_lower_sole_m, minf(left, right))
	report.foot_fit_error_max_m = maxf(report.foot_fit_error_max_m, foot_error)
	report.hand_clamp_max_m = maxf(report.hand_clamp_max_m, hand_error)
	if landmark:
		marks.append({"p": p, "src": src, "hip": _xyz(hip.origin), "head": _xyz(_pose("Head").origin),
			"chest": _xyz(_pose("spine_03").origin), "left_wrist": _xyz(_pose("hand_l").origin),
			"right_wrist": _xyz(wrist.origin), "probe": _xyz(probe), "sole_y": [left, right]})

func summary() -> void:
	var beats := PackedStringArray()
	for m in marks:
		beats.append("%.5f:%.3f/%.3f" % [m.p, m.hip[1], m.probe[1]])
	print("%s <- %s | %.3fs %d samples | 1m-probe travel %.3fm, wrist %.3fm, pelvis turn %.1fdeg | sole [%.4f,%.4f]m | foot miss %.4fm, hand clamp %.4fm | p:hipY/probeY %s" % [
		report.id, report.source, report.seconds, report.samples, report.probe_travel_m,
		report.right_wrist_travel_m, report.pelvis_turn_deg, report.sole_min_m, report.sole_max_m,
		report.foot_fit_error_max_m, report.hand_clamp_max_m, ", ".join(beats)])
