extends RefCounted
## Surrounding woodland hillsides, closed interior forest knolls, and cliff banks
## behind every playable rim. Follow *every* exposed floor edge (including interior
## loops), never its bounding box, and index the sculpted hillside triangles so
## every rim tree can be deterministically rooted into real mossy earth in local space.

const CLIFF := preload("res://scripts/world/shaders/woodland_cliff.gdshader")
const CELL := 4.0
static var _banks := {} # key -> [ArrayMesh, ConcavePolygonShape3D, BankSurface]


## Deterministic local-space XZ triangle index of the sculpted bank/hillside.
## Answers the exact height and surface normal at any (x, z) without physics
## raycasts, without waiting on physics_frame, and identically at y=0 or y=650.
class BankSurface extends RefCounted:
	var faces := PackedVector3Array()
	var normals := PackedVector3Array()
	var cells: Dictionary = {}
	var bounds := Rect2()
	var _started := false

	func add(a: Vector3, b: Vector3, c: Vector3) -> void:
		var raw := (c - a).cross(b - a)
		if raw.length_squared() < 1e-8:
			return
		var n := raw.normalized()
		if n.y <= 0.12:
			return
		var index := faces.size()
		faces.append(a)
		faces.append(b)
		faces.append(c)
		normals.append(n)
		var lo := Vector2(minf(a.x, minf(b.x, c.x)), minf(a.z, minf(b.z, c.z)))
		var hi := Vector2(maxf(a.x, maxf(b.x, c.x)), maxf(a.z, maxf(b.z, c.z)))
		var box := Rect2(lo, hi - lo)
		bounds = bounds.merge(box) if _started else box
		_started = true
		for gx in range(floori(lo.x / CELL), floori(hi.x / CELL) + 1):
			for gz in range(floori(lo.y / CELL), floori(hi.y / CELL) + 1):
				var bucket: PackedInt32Array = cells.get(Vector2i(gx, gz), PackedInt32Array())
				bucket.append(index)
				cells[Vector2i(gx, gz)] = bucket

	func sample(at: Vector2) -> Dictionary:
		var bucket: PackedInt32Array = cells.get(Vector2i(floori(at.x / CELL), floori(at.y / CELL)), PackedInt32Array())
		var best_y := -INF
		var best_n := Vector3.UP
		for index in bucket:
			var a := faces[index]
			var b := faces[index + 1]
			var c := faces[index + 2]
			var denom := (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
			if absf(denom) < 1e-7:
				continue
			var u := ((b.z - c.z) * (at.x - c.x) + (c.x - b.x) * (at.y - c.z)) / denom
			var v := ((c.z - a.z) * (at.x - c.x) + (a.x - c.x) * (at.y - c.z)) / denom
			var w := 1.0 - u - v
			if u >= -0.002 and v >= -0.002 and w >= -0.002:
				var y := u * a.y + v * b.y + w * c.y
				if y > best_y:
					best_y = y
					best_n = normals[index / 3]
		if best_y > -INF * 0.5:
			return {"valid": true, "y": best_y, "normal": best_n}
		return {"valid": false, "y": NAN, "normal": Vector3.UP}


static func sample_bank(key: String, at: Vector2) -> Dictionary:
	if not _banks.has(key):
		return {"valid": false, "y": NAN, "normal": Vector3.UP}
	var surf: BankSurface = _banks[key][2]
	if surf == null:
		return {"valid": false, "y": NAN, "normal": Vector3.UP}
	return surf.sample(at)


static func bank_bounds(key: String) -> Rect2:
	if not _banks.has(key):
		return Rect2()
	var surf: BankSurface = _banks[key][2]
	if surf == null:
		return Rect2()
	return surf.bounds


static func woodland_stone() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = CLIFF
	mat.set_shader_parameter("stone", TextureLibrary.texture("granite"))
	mat.set_shader_parameter("relief", TextureLibrary.texture("granite_n"))
	mat.set_shader_parameter("moss", TextureLibrary.texture("terrain_grass"))
	mat.set_shader_parameter("noise_map", TextureLibrary.texture("terrain_noise"))
	return mat


static func raise_bank(parent: Node3D, key: String, faces: PackedVector3Array,
		material: Material, pace: Callable) -> void:
	if not _banks.has(key):
		var rim := {}
		# In XZ a terrace riser is a shared edge, not a hole. Each adjacent
		# triangle cancels its neighbour even across a UV seam or a step.
		for i in range(0, faces.size(), 3):
			if i % 384 == 0 and pace.is_valid(): await pace.call()
			for j in 3:
				var a := faces[i + j]
				var b := faces[i + (j + 1) % 3]
				var u := Vector2(a.x, a.z)
				var v := Vector2(b.x, b.z)
				if not rim.erase(Vector4(v.x, v.y, u.x, u.y)):
					rim[Vector4(u.x, u.y, v.x, v.y)] = a
		var links := {}
		for edge: Vector4 in rim:
			links[Vector2(edge.x, edge.y)] = Vector2(edge.z, edge.w)
		var contours: Array[PackedVector3Array] = []
		for edge: Vector4 in rim:
			var start := Vector2(edge.x, edge.y)
			if not links.has(start): continue
			var loop := PackedVector3Array()
			var at := start
			while true:
				var next: Vector2 = links[at]
				links.erase(at)
				loop.append(rim[Vector4(at.x, at.y, next.x, next.y)])
				at = next
				if at == start: break
			contours.append(loop)
		var is_woodland := key != "blood_pit" and not key.begins_with("cave_")
		if is_woodland:
			await _sculpt_woodland(key, contours, pace, Callable(parent, "sample_height"))
		else:
			await _sculpt_cliff(key, contours, pace, Callable(parent, "sample_height"))
	_mount(parent, key, material)


## The pit's former box chords ran radially, leaving gaps between them. Root
## the new continuous escarpment inside the last strip of *visible* sand.
static func pit(parent: Node3D, outer: float, spokes: int, pace: Callable) -> void:
	const KEY := "blood_pit"
	if not _banks.has(KEY):
		var loop := PackedVector3Array()
		for i in spokes:
			var a := TAU * i / spokes
			loop.append(Vector3(cos(a), 0, sin(a)) * (outer - 1.15))
		await _sculpt_cliff(KEY, [loop], pace)
	_mount(parent, KEY, TextureLibrary.boulder_material(Color("92695f")))


static func _subdivide_loop(raw: PackedVector3Array, max_seg: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	var n := raw.size()
	for i in n:
		var a := raw[i]
		var b := raw[(i + 1) % n]
		var horiz := Vector2(b.x - a.x, b.z - a.z).length()
		var steps := maxi(1, ceili(horiz / max_seg))
		for s in steps:
			out.append(a.lerp(b, float(s) / float(steps)))
	return out


static func _loop_outward_dot_centroid(loop: PackedVector3Array) -> float:
	var count := loop.size()
	if count < 3:
		return 1.0
	var centre := Vector2.ZERO
	for p in loop:
		centre += Vector2(p.x, p.z)
	centre /= float(count)
	var score := 0.0
	for i in count:
		var p := loop[i]
		var incoming := loop[i - 1].direction_to(p).cross(Vector3.UP)
		var outgoing := p.direction_to(loop[(i + 1) % count]).cross(Vector3.UP)
		var outwards := -(incoming + outgoing).normalized()
		var from_c := Vector2(p.x - centre.x, p.z - centre.y)
		if from_c.length_squared() > 0.01:
			score += Vector2(outwards.x, outwards.z).dot(from_c.normalized())
	return score / float(count)


static func _sculpt_woodland(key: String, contours: Array[PackedVector3Array], pace: Callable,
		height_at: Callable) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Separate physics mesh starting above Blender's Boundary*Collision (y >= 3.3m)
	# so smooth lower-wall player/mob sliding & ring spire passage stay untouched
	# while the visual Escarpment drapes seamlessly flush down to y = -0.55m!
	var col_st := SurfaceTool.new()
	col_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var surf := BankSurface.new()
	var base := 0
	var col_base := 0
	for raw_loop in contours:
		if raw_loop.size() < 3:
			continue
		var loop := _subdivide_loop(raw_loop, 2.6)
		var count := loop.size()
		# Interior holes (twin_islands crags, ring central wooded hillock) have
		# outward vectors pointing inward toward the loop's own centroid.
		var is_interior := _loop_outward_dot_centroid(loop) < 0.0
		var raw_dirs: Array[Vector3] = []
		raw_dirs.resize(count)
		for i in count:
			var p := loop[i]
			var incoming := loop[i - 1].direction_to(p).cross(Vector3.UP)
			var outgoing := p.direction_to(loop[(i + 1) % count]).cross(Vector3.UP)
			var out_v := -(incoming + outgoing)
			if out_v.length_squared() < 1e-4:
				out_v = -incoming
			out_v.y = 0.0
			raw_dirs[i] = out_v.normalized()
		# Gently smooth outward normals for the upper embankment & hills so sharp
		# polygonal corners become rounded natural rocky-mossy woodland shoulders.
		var dirs: Array[Vector3] = raw_dirs.duplicate()
		for _s in 2:
			var nxt: Array[Vector3] = []
			nxt.resize(count)
			for i in count:
				var avg := dirs[(i - 1 + count) % count] * 0.25 + dirs[i] * 0.50 + dirs[(i + 1) % count] * 0.25
				avg.y = 0.0
				nxt[i] = avg.normalized() if avg.length_squared() > 1e-5 else dirs[i]
			dirs = nxt

		var reaches := PackedFloat32Array()
		reaches.resize(count)
		for i in count:
			var p := loop[i]
			var out_dir := dirs[i]
			var max_r := 14.0 if is_interior else 36.0
			var safe := 2.6
			var probe_d := 2.6
			while probe_d <= max_r:
				var toe := p + out_dir * probe_d
				if is_finite(float(height_at.call(Vector2(toe.x, toe.z)))):
					break
				safe = probe_d - 0.8
				probe_d += 2.0
			reaches[i] = maxf(2.4, safe)
		for _sm in 2:
			var nxt_r := reaches.duplicate()
			for i in count:
				nxt_r[i] = reaches[(i - 1 + count) % count] * 0.25 + reaches[i] * 0.50 + reaches[(i + 1) % count] * 0.25
			reaches = nxt_r

		if is_interior:
			# Transform interior boundary loops (twin_islands crags & ring central
			# hillock) into continuous organic mossy granite-and-earth wooded crags
			# starting flush with the meadow floor (y = -0.55) up to a forested dome.
			var centre := Vector3.ZERO
			for p in loop:
				centre += p
			centre /= float(count)
			var avg_r := 0.0
			for p in loop:
				avg_r += Vector2(p.x - centre.x, p.z - centre.z).length()
			avg_r /= float(count)
			var dome_y := centre.y + clampf(9.4 + avg_r * 0.16, 9.6, 12.2)
			var sides := 7
			var verts: Array[Vector3] = []
			for i in count:
				if i % 36 == 0 and pace.is_valid(): await pace.call()
				var p := loop[i]
				var to_c := Vector3(centre.x - p.x, 0.0, centre.z - p.z)
				var dist_c := to_c.length()
				var d_c := to_c / maxf(dist_c, 0.01)
				var d_raw := raw_dirs[i]
				var d_sm := dirs[i]
				var wave := sin(0.24 * p.x + 0.17 * p.z) * cos(0.13 * p.x - 0.23 * p.z)
				var crag := sin(0.75 * p.x - 0.62 * p.z) * 0.28 + cos(1.3 * p.x + 0.85 * p.z) * 0.14
				var lip_y := p.y + 9.0 + 0.70 * wave + 0.25 * crag
				var r0 := p + d_raw * 0.02 + Vector3.UP * -0.55
				var r1 := p + d_raw * 0.10 + Vector3.UP * (1.25 + 0.22 * crag)
				var r2 := p + (d_sm * 0.7 + d_c * 0.3).normalized() * minf(0.50 + maxf(0.0, crag * 0.45), dist_c * 0.15) + Vector3.UP * (3.55 + 0.35 * crag)
				var r3 := p + (d_sm * 0.5 + d_c * 0.5).normalized() * minf(1.25 + maxf(0.0, crag * 0.45), dist_c * 0.26) + Vector3.UP * (6.45 + 0.45 * wave)
				var r4 := p + (d_sm * 0.25 + d_c * 0.75).normalized() * minf(2.20, dist_c * 0.40) + Vector3.UP * (lip_y - p.y)
				var r5 := p + d_c * (dist_c * 0.62) + Vector3.UP * (lerpf(lip_y, dome_y, 0.62) + 0.45 * wave - p.y)
				var r6 := p + d_c * (dist_c * 0.82) + Vector3.UP * (lerpf(lip_y, dome_y, 0.90) + 0.25 * wave - p.y)
				verts.append_array([r0, r1, r2, r3, r4, r5, r6])
			var apex := Vector3(centre.x, dome_y + 0.45, centre.z)
			var apex_idx := base + count * sides
			var col_sides := sides - 2
			var col_apex_idx := col_base + count * col_sides
			for v in verts:
				st.add_vertex(v)
			st.add_vertex(apex)
			for i in count:
				for k in range(2, sides):
					col_st.add_vertex(verts[i * sides + k])
			col_st.add_vertex(apex)
			for i in count:
				var j := (i + 1) % count
				for k in sides - 1:
					var a := base + i * sides + k
					var b := base + j * sides + k
					var c := a + 1
					var d := b + 1
					st.add_index(a); st.add_index(c); st.add_index(b)
					st.add_index(b); st.add_index(c); st.add_index(d)
					if k >= 2:
						var ck := k - 2
						var ca := col_base + i * col_sides + ck
						var cb := col_base + j * col_sides + ck
						col_st.add_index(ca); col_st.add_index(ca + 1); col_st.add_index(cb)
						col_st.add_index(cb); col_st.add_index(ca + 1); col_st.add_index(cb + 1)
					# Only index the gentle wooded summit earth (k >= 4) so trees
					# never root on the steep rocky lower crag face.
					if k >= 4:
						surf.add(verts[i * sides + k], verts[i * sides + k + 1], verts[j * sides + k])
						surf.add(verts[j * sides + k], verts[i * sides + k + 1], verts[j * sides + k + 1])
				var top_a := base + i * sides + (sides - 1)
				var top_b := base + j * sides + (sides - 1)
				st.add_index(top_a); st.add_index(apex_idx); st.add_index(top_b)
				var ctop_a := col_base + i * col_sides + (col_sides - 1)
				var ctop_b := col_base + j * col_sides + (col_sides - 1)
				col_st.add_index(ctop_a); col_st.add_index(col_apex_idx); col_st.add_index(ctop_b)
				surf.add(verts[i * sides + sides - 1], apex, verts[j * sides + sides - 1])
			base = apex_idx + 1
			col_base = col_apex_idx + 1
		else:
			# Outer perimeter: seamless mossy crag embankment starting flush below
			# the meadow edge (y = -0.55) rising to an organic mossy bluff lip
			# (y = 8.9..10.0m at x ~ 2.4m) and sweeping 36m back into rolling wooded hills.
			var sides := 11
			var verts: Array[Vector3] = []
			for i in count:
				if i % 36 == 0 and pace.is_valid(): await pace.call()
				var p := loop[i]
				var d_raw := raw_dirs[i]
				var out_dir := dirs[i]
				var back := reaches[i]
				var wave := sin(0.14 * p.x + 0.11 * p.z) * cos(0.08 * p.x - 0.16 * p.z)
				var ridge := sin(0.065 * p.x - 0.085 * p.z) * 1.65 + cos(0.05 * p.x + 0.11 * p.z) * 1.35
				var crag := sin(0.72 * p.x + 0.58 * p.z) * 0.30 + cos(1.35 * p.x - 0.91 * p.z) * 0.16
				var lip := 9.0 + 0.95 * wave + 0.28 * crag
				var hill_gain := clampf((back - 4.0) / 24.0, 0.0, 1.0)
				# First two rings stay strictly along d_raw right outside Floor (zero gaps!).
				var v0 := p + d_raw * 0.02 + Vector3.UP * -0.55
				var v1 := p + d_raw * 0.12 + Vector3.UP * (1.25 + 0.22 * crag)
				var v2 := p + (d_raw * 0.5 + out_dir * 0.5).normalized() * minf(0.42 + maxf(0.0, crag * 0.45), back * 0.14) + Vector3.UP * (3.35 + 0.35 * crag)
				var v3 := p + out_dir * minf(0.95 + maxf(0.0, crag * 0.50), back * 0.22) + Vector3.UP * (5.95 + 0.45 * wave)
				var v4 := p + out_dir * minf(1.65 + maxf(0.0, crag * 0.45), back * 0.30) + Vector3.UP * (7.95 + 0.50 * wave)
				var v5 := p + out_dir * minf(2.60, back * 0.38) + Vector3.UP * lip
				var v6 := p + out_dir * minf(5.80, back * 0.48) + Vector3.UP * (lip + (0.95 + 0.55 * wave) * hill_gain + 0.35 * wave)
				var v7 := p + out_dir * minf(11.8, back * 0.60) + Vector3.UP * (lip + (2.35 + 0.95 * ridge) * hill_gain + 0.35 * wave)
				var v8 := p + out_dir * minf(19.8, back * 0.75) + Vector3.UP * (lip + (4.10 + 1.40 * ridge) * hill_gain)
				var v9 := p + out_dir * minf(29.5, back * 0.91) + Vector3.UP * (lip + (5.65 + 1.75 * ridge) * hill_gain)
				var v10 := p + out_dir * back + Vector3.UP * (lip - 3.8)
				verts.append_array([v0, v1, v2, v3, v4, v5, v6, v7, v8, v9, v10])
			var col_sides := sides - 2
			for v in verts:
				st.add_vertex(v)
			for i in count:
				for k in range(2, sides):
					col_st.add_vertex(verts[i * sides + k])
			for i in count:
				var j := (i + 1) % count
				for k in sides - 1:
					var a := base + i * sides + k
					var b := base + j * sides + k
					var c := a + 1
					var d := b + 1
					st.add_index(a); st.add_index(c); st.add_index(b)
					st.add_index(b); st.add_index(c); st.add_index(d)
					if k >= 2:
						var ck := k - 2
						var ca := col_base + i * col_sides + ck
						var cb := col_base + j * col_sides + ck
						col_st.add_index(ca); col_st.add_index(ca + 1); col_st.add_index(cb)
						col_st.add_index(cb); col_st.add_index(ca + 1); col_st.add_index(cb + 1)
					# Index the rolling mossy woodland hillside rings (k = 5..8)
					# so trees root exclusively on soft forest hillside earth!
					if k >= 5 and k <= 8:
						surf.add(verts[i * sides + k], verts[i * sides + k + 1], verts[j * sides + k])
						surf.add(verts[j * sides + k], verts[i * sides + k + 1], verts[j * sides + k + 1])
			base += count * sides
			col_base += count * col_sides
	st.generate_normals()
	var mesh := st.commit()
	var col_mesh := col_st.commit()
	_banks[key] = [mesh, col_mesh.create_trimesh_shape(), surf]


static func _sculpt_cliff(key: String, contours: Array[PackedVector3Array], pace: Callable,
		height_at: Callable = Callable()) -> void:
	const BACK := 3.34
	var pit_wall := not height_at.is_valid()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base := 0
	for loop in contours:
		var count := loop.size()
		var sides := 0
		for i in count:
			if i % 48 == 0 and pace.is_valid(): await pace.call()
			var p := loop[i]
			var incoming := loop[i - 1].direction_to(p).cross(Vector3.UP)
			var outgoing := p.direction_to(loop[(i + 1) % count]).cross(Vector3.UP)
			var outwards := -(incoming + outgoing).normalized()
			if not pit_wall:
				for cut in 4:
					var toe := p + outwards * (BACK + 0.25)
					if not is_finite(float(height_at.call(Vector2(toe.x, toe.z)))): break
					outwards *= 0.5
			var wave := sin(0.21 * p.x + 0.13 * p.z) * cos(0.09 * p.x - 0.24 * p.z)
			var chip := sin(1.83 * p.x + 1.19 * p.z)
			var crown := 10.5 + 1.72 * wave + 0.62 * chip
			if pit_wall: crown -= 2.7
			var root_y := -0.8 if pit_wall else 3.1
			var section := PackedVector2Array([
				Vector2(0.08, root_y), Vector2(0.18 + 0.09 * chip, crown * 0.49),
				Vector2(0.68 + 0.23 * wave, crown * 0.70), Vector2(0.42, crown * 0.83),
				Vector2(1.28 + 0.25 * chip, crown), Vector2(2.08, crown - 0.25 + 0.28 * wave),
				Vector2(2.92 + 0.20 * wave, crown * 0.66), Vector2(BACK, root_y - 0.5)])
			sides = section.size()
			for k in sides:
				var v := section[k]
				st.add_vertex(p + outwards * v.x + Vector3.UP * v.y)
				var a := base + i * sides + k
				var b := base + ((i + 1) % count) * sides + k
				var step := 1 if k + 1 < sides else 1 - sides
				for index in [a, a + step, b, b, a + step, b + step]: st.add_index(index)
		base += count * sides
	st.generate_normals()
	var mesh := st.commit()
	_banks[key] = [mesh, mesh.create_trimesh_shape(), null]


static func _mount(parent: Node3D, key: String, material: Material) -> void:
	var body := StaticBody3D.new()
	body.name = "IslandWall" if key == "blood_pit" else "HighBank"
	body.collision_layer = 1
	body.collision_mask = 0
	var view := MeshInstance3D.new()
	view.name = "Escarpment"
	view.mesh = _banks[key][0]
	view.material_override = material
	body.add_child(view)
	var hit := CollisionShape3D.new()
	hit.shape = _banks[key][1]
	body.add_child(hit)
	parent.add_child(body)
