extends RefCounted
## Hand-local grasp of the Ranger deform rig. Fit against the *weighted skin*,
## not the animation's fists: the exported naked palm occupies X -33..+18 mm
## at the old right socket (X -14 mm). A 28 mm radius hilt belongs outside it.
## The palm, pad and thumbnail turn with the hand; this layer never writes a
## hand, wrist, arm, bone length, clip, animation clock or world transform.

enum { SLIM, STEEL, HIDE, BRANCH }
const RADII := [0.019, 0.028, 0.032, 0.036]
const DIGITS := ["index", "middle", "ring", "pinky", "thumb"]
const JOINTS := ["01", "02", "03", "04_leaf"]
## Incremental MCP/PIP/DIP flexion in the hand's sagittal section, in degrees.
## Each row fits the actual skinned triangle surfaces against that grip size.
const FLEX := [
	[Vector3(51,42,62), Vector3(39,55,64), Vector3(30,57,59), Vector3(12,65,42)],
	[Vector3(45,34,50), Vector3(39,45,52), Vector3(32,45,47), Vector3(17,48,35)],
	[Vector3(42,32,46), Vector3(37,41,48), Vector3(32,41,42), Vector3(16,45,33)],
	[Vector3(39,30,43), Vector3(36,38,45), Vector3(31,38,39), Vector3(15,42,31)],
]
## Thumb sweeps across the proximal side of the handle: azimuth in the palm's
## XY cross-section and tilt toward the index (Z), per metacarpal/phalanx.
const OPPOSITION := [
	[Vector3(-86,-21,79), Vector3(29,4,-56)],
	[Vector3(-101,-28,71), Vector3(27,9,-57)],
	[Vector3(-106,-32,68), Vector3(26,11,-59)],
	[Vector3(-112,-36,65), Vector3(24,12,-60)],
]
var _armature: Skeleton3D
var _ids := PackedInt32Array()
var _turns: Array[Quaternion] = []

static func socket_center(side: int, size: int) -> Vector3:
	# X is the inner palm surface plus the radius, Y is the crease just below
	# the knuckles. Z leaves the index pad behind the steel crossguard.
	return Vector3((0.029 + float(RADII[size])) * (1 if side == 0 else -1), 0.097, 0.014)

func bind(armature: Skeleton3D) -> void:
	_armature = armature
	_ids.resize(40)
	_turns.resize(40 * RADII.size())
	for side in 2:
		var suffix := "_l" if side == 0 else "_r"
		var mirror := -1.0 if side == 0 else 1.0
		var palm := armature.get_bone_global_rest(armature.find_bone("hand"+suffix)).affine_inverse()
		for finger in DIGITS.size():
			var base := side * 20 + finger * 4
			for joint in 4:
				_ids[base+joint] = armature.find_bone(DIGITS[finger]+"_"+JOINTS[joint]+suffix)
			for size in RADII.size():
				var parent := Basis.IDENTITY
				var bend := 0.0
				for joint in 4:
					var id := _ids[base+joint]
					var rest := palm * armature.get_bone_global_rest(id)
					var worn := parent * armature.get_bone_rest(id).basis.orthonormalized()
					if joint < 3:
						var turn: Basis
						if finger < 4:
							bend += deg_to_rad(FLEX[size][finger][joint]) * mirror
							turn = Basis(Vector3.BACK,bend)
						else:
							var next := palm * armature.get_bone_global_rest(_ids[base+joint+1])
							var yaw := deg_to_rad(OPPOSITION[size][0][joint])
							var tilt := deg_to_rad(OPPOSITION[size][1][joint])
							var opposition := Vector3(mirror*sin(yaw)*cos(tilt),cos(yaw)*cos(tilt),sin(tilt))
							turn = Basis(Quaternion((next.origin-rest.origin).normalized(),opposition))
						worn = turn * rest.basis.orthonormalized()
					_turns[size*40+base+joint] = (parent.transposed()*worn).get_rotation_quaternion().normalized()
					parent = worn

func wrap(side: int, size: int, weight: float = 1.0) -> void:
	var base := side*20
	for i in range(base,base+20):
		var q := _turns[size*40+i]
		if weight < 1.0:
			q = _armature.get_bone_pose_rotation(_ids[i]).slerp(q,weight)
		_armature.set_bone_pose_rotation(_ids[i],q)
