extends RefCounted
## Find the worst signed face clearance on the *whole* drawn weapon mesh, not
## merely at its vertices. For p on a weapon triangle, f(p) = max(n.p - d)
## over the unit supporting planes of the head. Negative f is penetration in
## metres; outside, f is a conservative separation (not a Euclidean corner
## distance). A face whose three vertices all clear can still cut the crown.
const HeadSolid = preload("res://tests/overhead_head_solid.gd")
const PRECISION := 0.0001 # 0.1 mm termination of the triangle minimisation
class Batch:
	var faces := PackedVector3Array()
	var bounds: AABB
	var surface: String

var _model: MeshInstance3D
var _batches: Array[Batch] = []
var _axes := PackedVector3Array()
var _abs := PackedVector3Array()
var _ds := PackedFloat32Array()
var _into: Transform3D
var minimum := INF
var on_head := Vector3.ZERO # weapon witness relative to neck, in posed head axes, metres
var on_weapon := Vector3.ZERO # witness in rendered Model coords, incl. handle/heel
var surface := ""

func bind(model: MeshInstance3D) -> bool:
	if model == null or not model.is_visible_in_tree() or model.mesh == null:
		return false
	_model = model
	var mesh := model.mesh as ArrayMesh
	if mesh == null:
		return false
	for s in model.mesh.get_surface_count():
		var a := model.mesh.surface_get_arrays(s)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var idx = a[Mesh.ARRAY_INDEX]
		var count: int = v.size() if idx == null or idx.is_empty() else idx.size()
		if count % 3 != 0 or mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
			return false
		# The models are material batches of rigid parts running down local -Z.
		# Cache bins by station, but expand their bounds by the actual vertices:
		# a long triangle is never truncated to the station of its centroid.
		var bins := {}
		for j in range(0,count,3):
			var indexed: bool = idx != null and not idx.is_empty()
			var p := v[idx[j] if indexed else j]
			var q := v[idx[j+1] if indexed else j+1]
			var r := v[idx[j+2] if indexed else j+2]
			var station := floori((p.z+q.z+r.z)/(3.0*0.12))
			if not bins.has(station):
				var fresh := Batch.new()
				fresh.bounds = AABB(p,Vector3.ZERO)
				fresh.surface = "%s/s%d" % [model.name,s]
				bins[station] = fresh
				_batches.append(fresh)
			var batch: Batch = bins[station]
			batch.faces.append(p)
			batch.faces.append(q)
			batch.faces.append(r)
			batch.bounds = batch.bounds.expand(p).expand(q).expand(r)
	return not _batches.is_empty()

func _margin(p: Vector3) -> float:
	var m := -INF
	for i in _axes.size():
		m = maxf(m,_axes[i].dot(p)-_ds[i])
	return m

func _record(p: Vector3, tag: String) -> void:
	var value := _margin(p)
	if value < minimum:
		minimum = value
		on_head = _into*p
		on_weapon = p
		surface = tag

# Sutherland-Hodgman: is any of the *interior* of this triangle at margin <= h?
# Return a real point on the triangle if so. Covectors are deliberately not
# normalised in prop space: their scalar evaluations are still world metres.
func _witness(p: Vector3, q: Vector3, r: Vector3, h: float) -> Vector3:
	var poly := PackedVector3Array([p,q,r])
	for i in _axes.size():
		var axis := _axes[i]
		var d := _ds[i]+h
		var inside := 0
		for v in poly:
			if axis.dot(v) <= d:
				inside += 1
		if inside == 0:
			return Vector3.INF
		if inside == poly.size():
			continue
		var clipped := PackedVector3Array()
		var prev := poly[-1]
		var a := axis.dot(prev)-d
		for curr in poly:
			var b := axis.dot(curr)-d
			if (b <= 0.0) != (a <= 0.0):
				clipped.append(prev.lerp(curr,a/(a-b)))
			if b <= 0.0:
				clipped.append(curr)
			prev = curr
			a = b
		poly = clipped
	var centre := Vector3.ZERO
	for v in poly:
		centre += v
	return centre/float(poly.size())

func _triangle(p: Vector3, q: Vector3, r: Vector3, tag: String) -> void:
	var low := -INF
	for i in _axes.size():
		var n := _axes[i]
		low = maxf(low,minf(n.dot(p),minf(n.dot(q),n.dot(r)))-_ds[i])
		if low >= minimum-PRECISION:
			return
	var hit := _witness(p,q,r,minimum-PRECISION)
	if not hit.is_finite():
		return
	_record(hit,tag)
	while minimum-low > PRECISION:
		var mid := (minimum+low)*0.5
		hit = _witness(p,q,r,mid)
		if hit.is_finite():
			_record(hit,tag)
		else:
			low = mid

## Branch and bound against the best previous frame: most frames never visit
## even one weapon triangle. True means the caller should remember this pose.
func sample(head: HeadSolid) -> bool:
	var before := minimum
	_into = head.frame.affine_inverse()*_model.global_transform
	var transpose := _into.basis.transposed()
	_axes.resize(head.normals.size())
	_abs.resize(head.normals.size())
	_ds.resize(head.normals.size())
	for i in head.normals.size():
		var n := head.normals[i]
		_axes[i] = transpose*n
		_abs[i] = _axes[i].abs()
		_ds[i] = head.offsets[i]-n.dot(_into.origin)
	if not is_finite(minimum):
		_record(_batches[0].faces[0],_batches[0].surface)
	for batch in _batches:
		var centre := batch.bounds.get_center()
		var extent := batch.bounds.size*0.5
		var reject := false
		for i in _axes.size():
			if _axes[i].dot(centre)-_abs[i].dot(extent)-_ds[i] >= minimum-PRECISION:
				reject = true
				break
		if not reject:
			for j in range(0,batch.faces.size(),3):
				_triangle(batch.faces[j],batch.faces[j+1],batch.faces[j+2],batch.surface)
	return minimum < before
