extends RefCounted
## Test-only LBS sampler. Landmarks are skin vertices on the volar pads, found
## once in the imported bind mesh (not joint tips, and not rig socket offsets).
const PADS := [Vector3(-.021,.201,.044), Vector3(-.016,.211,.020), Vector3(-.015,.201,-.011), Vector3(-.019,.180,-.034), Vector3(-.084,.110,.081)]
var _bones := PackedInt32Array()
var _points := PackedVector3Array()
var _weights := PackedFloat32Array()
var _surfaces := {}
var _stride := 0

func bind(rig) -> void:
	var hands := rig.find_child("Armor_Naked_Hands",true,false) as MeshInstance3D
	var arrays := hands.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	_stride = joints.size()/vertices.size()
	for side in ["l","r"]:
		var hb: int = rig.skeleton.find_bone("hand_"+side)
		var hi: Transform3D = rig.skeleton.get_bone_global_rest(hb).affine_inverse()
		var targets := PackedVector3Array()
		var closest := PackedInt32Array()
		var errors := PackedFloat32Array()
		for v: Vector3 in PADS:
			targets.append(v*Vector3(-1,1,1) if side=="l" else v)
			closest.append(-1)
			errors.append(INF)
		var neutral: Array[Transform3D] = []
		for j in hands.skin.get_bind_count():
			var b: int = rig.skeleton.find_bone(hands.skin.get_bind_name(j))
			neutral.append(hi*rig.skeleton.get_bone_global_rest(b)*hands.skin.get_bind_pose(j))
		for i in vertices.size():
			var p := Vector3.ZERO
			for k in _stride:
				var ix := i*_stride+k
				p += (neutral[joints[ix]]*vertices[i])*weights[ix]
			for t in targets.size():
				var d := p.distance_squared_to(targets[t])
				if d < errors[t]:
					errors[t] = d
					closest[t] = i
		for i in closest:
			for k in _stride:
				var ix := i*_stride+k
				_bones.append(rig.skeleton.find_bone(hands.skin.get_bind_name(joints[ix])))
				_points.append(hands.skin.get_bind_pose(joints[ix])*vertices[i])
				_weights.append(weights[ix])

## X: largest absolute skin-to-material distance; Y: thumb/finger opposition;
## Z: depth of the centre of the four pads on the real shaft.
func sample(rig, model: Node3D, side: String) -> Vector3:
	var mesh := (model.get_node("Model") as MeshInstance3D).mesh
	if not _surfaces.has(mesh):
		_surfaces[mesh] = mesh.generate_triangle_mesh()
	var solid: TriangleMesh = _surfaces[mesh]
	var into := model.global_transform.affine_inverse()*(rig.skeleton as Skeleton3D).global_transform
	var reach := 0.0
	var depth := 0.0
	var fingers := Vector2.ZERO
	var thumb := Vector2.ZERO
	for t in PADS.size():
		var p := Vector3.ZERO
		var offset := ((5 if side=="r" else 0)+t)*_stride
		for k in _stride:
			var i := offset+k
			if _weights[i] > 0:
				p += ((rig.skeleton as Skeleton3D).get_bone_global_pose(_bones[i])*_points[i])*_weights[i]
		p = into*p
		var radial := Vector2(p.x,p.y)
		var normal := radial.normalized()
		var axis := Vector3(0,0,p.z)
		# The shaft includes stepped binding, hide and crooked wood. Ask the
		# triangles from *outside in*, not an assumed common cylinder radius.
		var hit := solid.intersect_segment(axis+Vector3(normal.x,normal.y,0)*.15,axis)
		reach = maxf(reach,p.distance_to(hit["position"]) if not hit.is_empty() else INF)
		if t==4:
			thumb = normal
		else:
			fingers += normal
			depth += p.z*.25
	return Vector3(reach,thumb.dot(fingers.normalized()),depth)
