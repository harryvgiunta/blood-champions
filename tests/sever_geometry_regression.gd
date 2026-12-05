extends SceneTree
## Run with --headless --path . --script res://tests/sever_geometry_regression.gd.
## The blade crosses both rows of a two-triangle strip at a known fraction.
## Expected corners come from the authored hinge and three named edges, not a
## second skinning/clipping implementation or a comparison between the two APIs.

const Sever = preload("res://scripts/severed_head.gd")
const STRIP := [Vector3(-1, 0, 0), Vector3(2, 0, 0), Vector3(-1, 2, 0), Vector3(2, 2, 0)]
# ABC averages just over 1/2; BDC just under. Each has only ONE majority corner.
# Do not use an exact 0.5 tie: mesh storage quantizes the weights to UNORM16.
const SHARE := [0.95, 0.38, 0.18, 0.93]
const TAB := [Vector3(0, -3, 0), Vector3(1, -2, 0), Vector3(0.4, -1, 0.6)]
const TAB_OFFSET := Vector3(3, 0, 0)
const PIVOT := Vector3.UP
const POS_EPS := 0.0006 # Includes packed source weights and frame round-trip.
const DIR_EPS := 0.003 # Renderer octahedral normal/tangent round-trip.
const COLOR_EPS := 2.1 / 255.0 # Two RGBA8 uploads, including interpolated seams.

class Victim extends Node3D:
	var rig := Skeleton3D.new()
	var cloth := StandardMaterial3D.new()
	var bend: float
	var lift: float
	var size_xyz: Vector3
	var cut_x: float
	var twist: float
	var frame: Transform3D
	var blade: Vector3

class ExpectedCorner:
	var p: Vector3
	var n: Vector3
	var uv: Vector2
	var uv2: Vector2
	var color: Color

var world := Node3D.new()
var strip := ArrayMesh.new()
var tab := ArrayMesh.new()
var skin := Skin.new()
var base_material := StandardMaterial3D.new()
var tab_material := StandardMaterial3D.new()
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, message: String) -> bool:
	if not ok:
		failures += 1
		push_error("SEVER_GEOMETRY: " + message)
	return ok


func _paint(i: int) -> ExpectedCorner:
	var c := ExpectedCorner.new()
	c.p = STRIP[i]
	c.n = Vector3(0, i * 0.23 - 0.3, 1).normalized()
	c.uv = Vector2(0.1 + 0.17 * i, 0.83 - 0.09 * i * i)
	c.uv2 = Vector2(0.7 - 0.13 * i, 0.05 + 0.11 * i)
	c.color = Color(0.12 + 0.17 * i, 0.9 - 0.07 * i * i, 0.23 + 0.08 * i, 0.97 - 0.19 * i)
	return c


func _make_source() -> void:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = PackedVector3Array(STRIP)
	a[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 1, 3, 2])
	a[Mesh.ARRAY_NORMAL] = PackedVector3Array()
	a[Mesh.ARRAY_TANGENT] = PackedFloat32Array()
	a[Mesh.ARRAY_TEX_UV] = PackedVector2Array()
	a[Mesh.ARRAY_TEX_UV2] = PackedVector2Array()
	a[Mesh.ARRAY_COLOR] = PackedColorArray()
	a[Mesh.ARRAY_CUSTOM0] = PackedFloat32Array()
	a[Mesh.ARRAY_BONES] = PackedInt32Array()
	a[Mesh.ARRAY_WEIGHTS] = PackedFloat32Array()
	for i in STRIP.size():
		var c := _paint(i)
		a[Mesh.ARRAY_NORMAL].append(c.n)
		a[Mesh.ARRAY_TANGENT].append_array(PackedFloat32Array([1, 0, 0, -1]))
		a[Mesh.ARRAY_TEX_UV].append(c.uv)
		a[Mesh.ARRAY_TEX_UV2].append(c.uv2)
		a[Mesh.ARRAY_COLOR].append(c.color)
		a[Mesh.ARRAY_CUSTOM0].append_array(PackedFloat32Array([c.uv.x, c.uv2.y, c.uv.y]))
		# Named bind zero is bone ONE; its nonzero weight is beyond slot four.
		a[Mesh.ARRAY_BONES].append_array(PackedInt32Array([1, 0, 0, 0, 0, 0, 0, 0]))
		a[Mesh.ARRAY_WEIGHTS].append_array(PackedFloat32Array([1.0 - SHARE[i], 0, 0, 0, SHARE[i], 0, 0, 0]))
	var flags := Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS | (Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	strip.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, flags)
	strip.surface_set_material(0, base_material)
	skin.add_named_bind(&"Tip", Transform3D(Basis.IDENTITY, -PIVOT))
	skin.add_bind(0, Transform3D.IDENTITY)
	# An unindexed, position-only rigid layer, wholly on the positive side.
	var sparse := []
	sparse.resize(Mesh.ARRAY_MAX)
	sparse[Mesh.ARRAY_VERTEX] = PackedVector3Array(TAB)
	tab.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, sparse)
	tab.surface_set_material(0, tab_material)


func _victim(second: bool) -> Victim:
	var v := Victim.new()
	v.bend = -0.93 if second else 0.67
	v.lift = -0.24 if second else 0.31
	v.size_xyz = Vector3(0.75, 1.6, 1.6) if second else Vector3(1.4, 0.8, 0.8)
	v.cut_x = 0.8 if second else -0.25
	v.twist = -0.43 if second else 0.59
	var yaw := Basis(Vector3.UP, -1.11 if second else 0.81)
	var origin := Vector3(7, 1, -4) if second else Vector3(-2, 3, 5)
	v.transform = Transform3D(yaw * Basis.from_scale(v.size_xyz), origin)
	v.blade = yaw.x
	v.frame = Transform3D(yaw * Basis(Vector3.UP, v.twist), origin + yaw.x * v.cut_x * v.size_xyz.x)
	world.add_child(v)
	v.rig.add_bone("Base")
	v.rig.add_bone("Tip")
	v.rig.set_bone_parent(1, 0)
	v.rig.set_bone_rest(1, Transform3D(Basis.IDENTITY, PIVOT))
	v.rig.set_bone_pose_position(1, PIVOT + Vector3.UP * v.lift)
	v.rig.set_bone_pose_rotation(1, Quaternion(Vector3.RIGHT, v.bend))
	v.add_child(v.rig)
	v.rig.force_update_all_bone_transforms()
	var fitted := MeshInstance3D.new()
	fitted.mesh = strip
	fitted.skin = skin
	fitted.skeleton = NodePath("..")
	v.rig.add_child(fitted)
	fitted.set_surface_override_material(0, v.cloth)
	var rigid := MeshInstance3D.new()
	rigid.skeleton = NodePath()
	rigid.mesh = tab
	rigid.position = TAB_OFFSET
	v.add_child(rigid)
	return v


func _expected(v: Victim) -> Array[ExpectedCorner]:
	var corners: Array[ExpectedCorner] = []
	for i in STRIP.size():
		var c := _paint(i)
		# Base is fixed. Tip turns around the line y=1, z=0 and rises by lift.
		var swung := (c.p - PIVOT).rotated(Vector3.RIGHT, v.bend) + PIVOT + Vector3.UP * v.lift
		var model := c.p.lerp(swung, SHARE[i])
		c.p = ((model - Vector3.RIGHT * v.cut_x) * v.size_xyz).rotated(Vector3.UP, -v.twist)
		# Y and Z have equal scale; the hinge's normal stays in the YZ plane.
		c.n = c.n.lerp(c.n.rotated(Vector3.RIGHT, v.bend), SHARE[i]).normalized().rotated(Vector3.UP, -v.twist)
		corners.append(c)
	# X is unchanged by the hinge: every left -> right crossing has exactly
	# this fraction. IDs 4,5,6 are AB, CB (shared diagonal), CD respectively.
	var t := (v.cut_x + 1.0) / 3.0
	for edge: Vector2i in [Vector2i(0, 1), Vector2i(2, 1), Vector2i(2, 3)]:
		var a := corners[edge.x]
		var b := corners[edge.y]
		var cut := ExpectedCorner.new()
		cut.p = a.p.lerp(b.p, t)
		cut.n = a.n.lerp(b.n, t).normalized()
		cut.uv = a.uv.lerp(b.uv, t)
		cut.uv2 = a.uv2.lerp(b.uv2, t)
		cut.color = a.color.lerp(b.color, t)
		corners.append(cut)
	for point: Vector3 in TAB:
		var c := ExpectedCorner.new()
		c.p = ((point + TAB_OFFSET - Vector3.RIGHT * v.cut_x) * v.size_xyz).rotated(Vector3.UP, -v.twist)
		corners.append(c)
	return corners


func _match_point(point: Vector3, corners: Array[ExpectedCorner], ids: Array) -> int:
	for id: int in ids:
		if point.distance_to(corners[id].p) <= POS_EPS:
			return id
	return -1


# Canonical cyclic order (NOT sorted): a flipped winding must fail. A clipped
# quad may legally have either diagonal; neither vertex nor face order matters.
func _triangle(a: int, b: int, c: int) -> Vector3i:
	if b < a and b < c:
		return Vector3i(b, c, a)
	if c < a and c < b:
		return Vector3i(c, a, b)
	return Vector3i(a, b, c)


func _surface(mesh: ArrayMesh, s: int, polygons: Array, corners: Array[ExpectedCorner], tangent: Vector3,
		painted: bool, label: String) -> void:
	var a := mesh.surface_get_arrays(s)
	if not _check(a.size() == Mesh.ARRAY_MAX and a[Mesh.ARRAY_VERTEX] != null, label + ": no vertices"):
		return
	var pts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	_check(mesh.surface_get_primitive_type(s) == Mesh.PRIMITIVE_TRIANGLES, label + ": not triangles")
	_check(a[Mesh.ARRAY_BONES] == null and a[Mesh.ARRAY_WEIGHTS] == null, label + ": still skinned")
	for channel: int in [Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2, Mesh.ARRAY_COLOR, Mesh.ARRAY_CUSTOM0]:
		var count := pts.size() * (4 if channel == Mesh.ARRAY_TANGENT else (3 if channel == Mesh.ARRAY_CUSTOM0 else 1))
		if not _check((a[channel] != null and a[channel].size() == count) if painted else a[channel] == null,
				"%s: channel %d has wrong layout" % [label, channel]):
			return
	var ids := []
	for polygon: Array in polygons:
		for id: int in polygon:
			if not ids.has(id):
				ids.append(id)
	if not _check(pts.size() == ids.size(), label + ": missing, duplicated or unused corners"):
		return
	var mapped := PackedInt32Array()
	for i in pts.size():
		var id := _match_point(pts[i], corners, ids)
		if not _check(id >= 0 and not mapped.has(id), "%s: unexpected corner %s" % [label, pts[i]]):
			return
		mapped.append(id)
		if painted:
			var c := corners[id]
			var at := "%s: corner %d " % [label, id]
			_check(c.n.distance_to(a[Mesh.ARRAY_NORMAL][i]) < DIR_EPS, at + "normal")
			_check(c.uv.distance_to(a[Mesh.ARRAY_TEX_UV][i]) < 0.001, at + "UV")
			_check(c.uv2.distance_to(a[Mesh.ARRAY_TEX_UV2][i]) < 0.001, at + "UV2")
			var extra: PackedFloat32Array = a[Mesh.ARRAY_CUSTOM0]
			var value := Vector3(extra[3*i], extra[3*i + 1], extra[3*i + 2])
			_check(value.distance_to(Vector3(c.uv.x, c.uv2.y, c.uv.y)) < 0.001, at + "custom shader coordinates")
			var col: Color = a[Mesh.ARRAY_COLOR][i]
			for ch in 4:
				_check(absf(col[ch] - c.color[ch]) <= COLOR_EPS, at + "RGBA"[ch])
			var ts: PackedFloat32Array = a[Mesh.ARRAY_TANGENT]
			var xyz := Vector3(ts[4 * i], ts[4 * i + 1], ts[4 * i + 2])
			_check(xyz.distance_to(tangent) < DIR_EPS and absf(ts[4 * i + 3] + 1.0) < DIR_EPS, at + "tangent XYZW")
	if not _check(a[Mesh.ARRAY_INDEX] != null, label + ": no index buffer"):
		return
	var ix: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	if not _check(ix.size() % 3 == 0, label + ": incomplete triangle"):
		return
	var faces: Array[Vector3i] = []
	for i in range(0, ix.size(), 3):
		for j in 3:
			if not _check(ix[i + j] >= 0 and ix[i + j] < mapped.size(), label + ": bad index"):
				return
		faces.append(_triangle(mapped[ix[i]], mapped[ix[i + 1]], mapped[ix[i + 2]]))
	for poly: Array in polygons:
		var tris := [_triangle(poly[0], poly[1], poly[2])]
		if poly.size() == 4:
			tris.append(_triangle(poly[0], poly[2], poly[3]))
			if not faces.has(tris[0]):
				tris = [_triangle(poly[0], poly[1], poly[3]), _triangle(poly[1], poly[2], poly[3])]
		for tri: Vector3i in tris:
			_check(faces.has(tri), "%s: missing triangle %s" % [label, tri])
			faces.erase(tri)
	_check(faces.is_empty(), label + ": extra faces")


func _inspect(piece: MeshInstance3D, v: Victim, kind: int, label: String) -> void:
	if not _check(is_instance_valid(piece) and piece.mesh is ArrayMesh, label + ": no rigid mesh"):
		return
	var corners := _expected(v)
	var mesh := piece.mesh as ArrayMesh
	var positive := kind == 1
	var polys := [[0, 1, 2]] # Owned piece.
	if positive:
		polys = [[4, 1, 5], [1, 3, 6, 5]]
	elif kind == 2:
		polys = [[0, 4, 5, 2], [5, 6, 2]]
	_check(mesh.get_surface_count() == (2 if positive else 1), label + ": surface count")
	var seen := []
	for s in mesh.get_surface_count():
		var mat := mesh.surface_get_material(s)
		var painted := mat == v.cloth
		if not _check((painted or (positive and mat == tab_material)) and not seen.has(mat), label + ": incorrect active material"):
			continue
		seen.append(mat)
		_surface(mesh, s, polys if painted else [[7, 8, 9]], corners,
			Vector3.RIGHT.rotated(Vector3.UP, -v.twist), painted, label)
	var used := []
	for poly: Array in polys:
		used.append_array(poly)
	if positive:
		used.append_array([7, 8, 9])
	var low := corners[int(used[0])].p
	var bounds := AABB(low, Vector3.ZERO)
	for id: int in used:
		bounds = bounds.expand(corners[id].p)
		if corners[id].p.y < low.y:
			low = corners[id].p
	var actual := piece.get_aabb()
	_check(actual.position.distance_to(bounds.position) < POS_EPS and actual.end.distance_to(bounds.end) < POS_EPS, label + ": bounds")
	var foot: Variant = piece.get("lowest")
	_check(foot is Vector3 and low.distance_to(foot) < POS_EPS, label + ": wrong fall pivot")
	var seam: Variant = piece.get("seam")
	if not _check(seam is PackedVector3Array, label + ": no cap seam"):
		return
	var seam_ids := [] if kind == 0 else [4, 5, 6]
	var found := {}
	for point: Vector3 in seam:
		var id := _match_point(point, corners, seam_ids)
		_check(id >= 0 and absf(v.blade.dot((v.frame * point) - v.frame.origin)) < POS_EPS, label + ": invalid seam point")
		found[id] = true
	_check(found.size() == seam_ids.size(), label + ": incomplete seam")


func _run() -> void:
	root.add_child(world)
	_make_source()
	var original := strip.surface_get_arrays(0)
	var a := _victim(false)
	var b := _victim(true)
	var batches := []
	var meshes := {strip.get_rid(): true, tab.get_rid(): true}
	# Keep all nine outputs alive. A-B-A tests two customers of the same source
	# and two identical requests; a mutable final mesh cannot serve either pair.
	var victims: Array[Victim] = [a, b, a]
	for v in victims:
		var batch := [Sever.build_piece(v, v.rig, v.frame, {1: true})]
		var halves := Sever.build_sides(v, v.rig, v.frame, v.blade)
		_check(halves.size() == 2, "build_sides must return positive, negative")
		batch.append_array(halves)
		batches.append(batch)
		for piece: MeshInstance3D in batch:
			if not _check(is_instance_valid(piece) and piece.mesh != null, "missing piece"):
				continue
			var rid := piece.mesh.get_rid()
			_check(not meshes.has(rid), "shared input/output mesh RID")
			meshes[rid] = true
			if piece.get_parent() == null:
				world.add_child(piece)
	for call_index in batches.size():
		var batch: Array = batches[call_index]
		for kind in mini(3, batch.size()):
			_inspect(batch[kind], victims[call_index], kind, "call %d %s" % [call_index, ["owned", "+", "-"][kind]])
	_check(strip.surface_get_arrays(0) == original and strip.surface_get_material(0) == base_material,
		"extraction modified the shared source")
	world.free()
	print("SEVER_GEOMETRY_REGRESSION failures=%d" % failures)
	quit(0 if failures == 0 else 1)
