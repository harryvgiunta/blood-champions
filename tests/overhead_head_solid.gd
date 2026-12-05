extends RefCounted
## A faceted, filled silhouette in the moving head frame, measured from the
## imported skin. This is not the combat head zone. In particular, the origin
## of this frame is near the neck, *not* the centre of the protected solid.
var normals := PackedVector3Array()
var offsets := PackedFloat32Array()
var frame := Transform3D.IDENTITY # unscaled: distances in this frame are world metres
var label := ""

var _skeleton: Skeleton3D
var _head: int
var _rest: Transform3D
var _bind: Array[Transform3D] = []
var _bones := PackedInt32Array()
var _vertices := PackedVector3Array()
var _weights := PackedFloat32Array()
var _slots := PackedInt32Array()
var _starts := PackedInt32Array()
var _posed := PackedVector3Array()
var _pose: Array[Transform3D] = []
var _rigid := true
var _rest_support := PackedFloat32Array()

func bind(part: MeshInstance3D, skel: Skeleton3D) -> bool:
	if part == null or not part.is_visible_in_tree() or part.mesh == null or part.skin == null:
		return false
	_skeleton = skel
	_head = skel.find_bone("Head")
	if _head < 0:
		return false
	_rest = skel.get_bone_global_rest(_head)
	label = str(part.name)
	# Axes first for cheap early-outs. The other normals bevel every edge and
	# corner; in particular don't turn a flat box above the ears into a crown.
	normals = PackedVector3Array([Vector3.UP,Vector3.DOWN,Vector3.RIGHT,Vector3.LEFT,Vector3.FORWARD,Vector3.BACK])
	for y in range(-2,3):
		for x in range(-2,3):
			for z in range(-2,3):
				var n := Vector3(x,y,z)
				if maxi(absi(x),maxi(absi(y),absi(z))) == 2 and n.length_squared() > 4.0:
					normals.append(n.normalized())
	for j in part.skin.get_bind_count():
		var b := skel.find_bone(part.skin.get_bind_name(j))
		if b < 0:
			b = part.skin.get_bind_bone(j)
		if b < 0 or b >= skel.get_bone_count():
			return false
		_bones.append(b)
		_bind.append(part.skin.get_bind_pose(j))
		_pose.append(skel.get_bone_global_rest(b)*_bind[j])
	# Keep the bind-mesh silhouette vertices, with their actual weights. The
	# plate is rigid; the skin is NOT (including neck and clavicle weights).
	# Sample every surface, including visor, cheek plates and crown ridge.
	var arrays: Array[Array] = []
	var best := PackedFloat32Array()
	best.resize(normals.size())
	best.fill(-INF)
	var pick: Array[Vector2i] = []
	pick.resize(normals.size())
	for s in part.mesh.get_surface_count():
		var a := part.mesh.surface_get_arrays(s)
		arrays.append(a)
		var vs: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var js: PackedInt32Array = a[Mesh.ARRAY_BONES]
		var ws: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
		if vs.is_empty() or js.is_empty() or js.size() != ws.size():
			return false
		var stride := js.size()/vs.size()
		for i in vs.size():
			var p := Vector3.ZERO
			for k in stride:
				var idx := stride*i+k
				if ws[idx] > 0:
					p += (_pose[js[idx]]*vs[i])*ws[idx]
					_rigid = _rigid and _bones[js[idx]] == _head
			p -= _rest.origin
			for n in normals.size():
				var d := normals[n].dot(p)
				if d > best[n]:
					best[n] = d
					pick[n] = Vector2i(s,i)
	if arrays.is_empty() or not is_finite(best[0]):
		return false
	_rest_support = best
	offsets.resize(normals.size())
	var seen := {}
	for key in pick:
		if seen.has(key):
			continue
		seen[key] = true
		var a := arrays[key.x]
		var vs: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var js: PackedInt32Array = a[Mesh.ARRAY_BONES]
		var ws: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
		var stride := js.size()/vs.size()
		_starts.append(_weights.size())
		_vertices.append(vs[key.y])
		for k in stride:
			var ix := key.y*stride+k
			if ws[ix] > 0:
				_slots.append(js[ix])
				_weights.append(ws[ix])
	_starts.append(_weights.size())
	_posed.resize(_vertices.size())
	return true

func update() -> void:
	var head := _skeleton.get_bone_global_pose(_head)
	var posed_basis := _skeleton.global_basis*head.basis*_rest.basis.inverse()
	frame = Transform3D(posed_basis.orthonormalized(),_skeleton.to_global(head.origin))
	if _rigid and posed_basis.get_scale().is_equal_approx(Vector3.ONE*posed_basis.x.length()):
		var scale_factor := posed_basis.x.length()
		for n in normals.size():
			offsets[n] = _rest_support[n]*scale_factor
		return
	var into := frame.affine_inverse()*_skeleton.global_transform
	for j in _pose.size():
		_pose[j] = into*_skeleton.get_bone_global_pose(_bones[j])*_bind[j]
	for i in _vertices.size():
		var p := Vector3.ZERO
		for j in range(_starts[i],_starts[i+1]):
			p += (_pose[_slots[j]]*_vertices[i])*_weights[j]
		_posed[i] = p
	for n in normals.size():
		var d := -INF
		var axis := normals[n]
		for p in _posed:
			d = maxf(d,axis.dot(p))
		offsets[n] = d
