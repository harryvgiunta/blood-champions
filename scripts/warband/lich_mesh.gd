extends RefCounted
## Cached procedural 3D mesh for The Lich, rigidly skinned to the Archer 65-bone
## Skeleton3D, plus the ornate Soul Crook scepter attached to active_staff.
##
## Silhouette cues: tall jagged ironwood-and-gilt crown with floating phylactery
## shard, gaunt bleached-ivory skull with burning tomb-jade eye embers, exposed
## ribcage cradling a pulsing phylactery heart, broad bone-spiked pauldrons,
## flared necromancer collar, and segmented tattered grave-cloth vestments bound
## per thigh/pelvis so every stride, cast, and ragdoll fall reads cleanly.

const BONE_ALBEDO := Color("e4dcc8")
const BONE_WARM := Color("c6b89b")
const BONE_SHADE := Color("7d7066")
const ROBE_DARK := Color("16121d")
const ROBE_MID := Color("272133")
const ROBE_HEM := Color("3b3044")
const ROBE_TRIM := Color("59483a")
const GOLD_BRIGHT := Color("c9a452")
const GOLD_DARK := Color("71572a")
const IRONWOOD := Color("231d21")
const CAVITY_COLOR := Color("09050e")
const SOUL_PHASE1 := Color("2ef2b4")
const SOUL_EMIT_PHASE1 := Color("14b98a")
const SOUL_PHASE2 := Color("7dfff0")
const SOUL_EMIT_PHASE2 := Color("2ce0c8")

const BONE_MAT_INDEX := 0
const VESTMENT_MAT_INDEX := 1
const CAVITY_MAT_INDEX := 2
const SOUL_MAT_INDEX := 3

static var _cached_mesh: ArrayMesh
static var _cached_skin: Skin


class SurfaceBuf:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var indices := PackedInt32Array()

	func _add_vert(p: Vector3, n: Vector3, c: Color, bone_idx: int) -> int:
		var i := verts.size()
		verts.append(p)
		norms.append(n.normalized() if n.length_squared() > 0.000001 else Vector3.UP)
		cols.append(c)
		bones.append(bone_idx)
		bones.append(0)
		bones.append(0)
		bones.append(0)
		weights.append(1.0)
		weights.append(0.0)
		weights.append(0.0)
		weights.append(0.0)
		return i

	# Godot 4 uses CW front faces in right-handed space.
	func tri(a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3,
			ca: Color, cb: Color, cc: Color, bone_idx: int) -> void:
		var ia := _add_vert(a, na, ca, bone_idx)
		var ib := _add_vert(b, nb, cb, bone_idx)
		var ic := _add_vert(c, nc, cc, bone_idx)
		var avg := na + nb + nc
		if (b - a).cross(c - a).dot(avg) > 0.0:
			indices.append(ia)
			indices.append(ic)
			indices.append(ib)
		else:
			indices.append(ia)
			indices.append(ib)
			indices.append(ic)

	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3,
			na: Vector3, nb: Vector3, nc: Vector3, nd: Vector3,
			ca: Color, cb: Color, cc: Color, cd: Color, bone_idx: int) -> void:
		tri(a, b, c, na, nb, nc, ca, cb, cc, bone_idx)
		tri(a, c, d, na, nc, nd, ca, cc, cd, bone_idx)

	func commit(mesh: ArrayMesh, mat: Material) -> void:
		if indices.is_empty():
			return
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = norms
		arrays[Mesh.ARRAY_COLOR] = cols
		arrays[Mesh.ARRAY_BONES] = bones
		arrays[Mesh.ARRAY_WEIGHTS] = weights
		arrays[Mesh.ARRAY_INDEX] = indices
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, mat)


class Builder:
	var skel: Skeleton3D
	var bone_ids := {}
	var bone_pos := {}
	var bone_surf := SurfaceBuf.new()
	var vest_surf := SurfaceBuf.new()
	var cavity_surf := SurfaceBuf.new()
	var soul_surf := SurfaceBuf.new()

	func _init(target: Skeleton3D = null) -> void:
		skel = target
		if skel == null:
			return
		for i in skel.get_bone_count():
			var bname := skel.get_bone_name(i)
			bone_ids[bname] = i
			bone_pos[bname] = skel.get_bone_global_rest(i).origin

	func bid(bname: String) -> int:
		return int(bone_ids.get(bname, 0))

	func bp(bname: String) -> Vector3:
		return bone_pos.get(bname, Vector3.ZERO)

	func basis_along(dir: Vector3, hint := Vector3.UP) -> Basis:
		var y := dir.normalized() if dir.length_squared() > 0.000001 else Vector3.UP
		var ref := hint if absf(y.dot(hint.normalized())) < 0.92 else Vector3.FORWARD
		var x := ref.cross(y).normalized()
		var z := y.cross(x).normalized()
		return Basis(x, y, z)

	func ellipsoid(surf: SurfaceBuf, center: Vector3, radii: Vector3, rot: Basis,
			bone_idx: int, col_top: Color, col_bot: Color, segs := 10, rings := 7) -> void:
		var grid: Array = []
		for r in rings + 1:
			var phi := float(r) / float(rings) * PI
			var sp := sin(phi)
			var cp := cos(phi)
			var row: Array = []
			for s in segs + 1:
				var theta := float(s) / float(segs) * TAU
				var unit := Vector3(sp * cos(theta), cp, sp * sin(theta))
				var local := Vector3(unit.x * radii.x, unit.y * radii.y, unit.z * radii.z)
				var nrm := Vector3(unit.x / maxf(radii.x, 0.001), unit.y / maxf(radii.y, 0.001), unit.z / maxf(radii.z, 0.001))
				row.append([center + rot * local, (rot * nrm).normalized(), col_bot.lerp(col_top, 0.5 + 0.5 * cp)])
			grid.append(row)
		for r in rings:
			for s in segs:
				var p00 = grid[r][s]
				var p10 = grid[r + 1][s]
				var p11 = grid[r + 1][s + 1]
				var p01 = grid[r][s + 1]
				if r > 0:
					surf.tri(p00[0], p01[0], p11[0], p00[1], p01[1], p11[1], p00[2], p01[2], p11[2], bone_idx)
				if r < rings - 1:
					surf.tri(p00[0], p11[0], p10[0], p00[1], p11[1], p10[1], p00[2], p11[2], p10[2], bone_idx)

	func tube(surf: SurfaceBuf, pts: Array[Vector3], radii: Array[Vector2], segs: int,
			bone_idx: int, col_end: Color, col_mid: Color, hint := Vector3.FORWARD, cap_ends := true) -> void:
		var count := pts.size()
		if count < 2:
			return
		var rings: Array = []
		var prev_x := Vector3.RIGHT
		for i in count:
			var t: Vector3
			if i == 0:
				t = pts[1] - pts[0]
			elif i == count - 1:
				t = pts[count - 1] - pts[count - 2]
			else:
				t = pts[i + 1] - pts[i - 1]
			if t.length_squared() < 1e-8:
				t = Vector3.UP
			t = t.normalized()
			var up_ref := hint if i == 0 else prev_x
			if i == 0:
				if absf(t.dot(up_ref.normalized())) > 0.92:
					up_ref = Vector3.RIGHT if absf(t.dot(Vector3.RIGHT)) < 0.9 else Vector3.UP
				prev_x = t.cross(up_ref).normalized()
			else:
				prev_x = up_ref - t * up_ref.dot(t)
				if prev_x.length_squared() < 1e-6:
					prev_x = t.cross(Vector3.UP if absf(t.y) < 0.9 else Vector3.RIGHT)
				prev_x = prev_x.normalized()
			var z_axis := prev_x.cross(t).normalized()
			var u := float(i) / float(count - 1)
			var col := col_end.lerp(col_mid, sin(u * PI))
			var rad: Vector2 = radii[i]
			var ring: Array = []
			for s in segs + 1:
				var ang := float(s) * TAU / float(segs)
				var ca := cos(ang)
				var sa := sin(ang)
				var off := prev_x * (ca * rad.x) + z_axis * (sa * rad.y)
				var nrm := prev_x * (ca / maxf(rad.x, 0.0005)) + z_axis * (sa / maxf(rad.y, 0.0005))
				ring.append([pts[i] + off, nrm.normalized(), col])
			rings.append(ring)
		for i in count - 1:
			for s in segs:
				var a = rings[i][s]
				var b = rings[i][s + 1]
				var c = rings[i + 1][s + 1]
				var d = rings[i + 1][s]
				surf.quad(a[0], b[0], c[0], d[0], a[1], b[1], c[1], d[1], a[2], b[2], c[2], d[2], bone_idx)
		if cap_ends:
			var t0 := (pts[0] - pts[1]).normalized()
			var t1 := (pts[count - 1] - pts[count - 2]).normalized()
			for s in segs:
				var a0 = rings[0][s]
				var b0 = rings[0][s + 1]
				surf.tri(pts[0], b0[0], a0[0], t0, t0, t0, col_end, col_end, col_end, bone_idx)
				var a1 = rings[count - 1][s]
				var b1 = rings[count - 1][s + 1]
				surf.tri(pts[count - 1], a1[0], b1[0], t1, t1, t1, col_end, col_end, col_end, bone_idx)

	# Double-sided cloth/plate ribbon with smooth vertex normals across quads.
	func panel(surf: SurfaceBuf, rows: Array, cols: Array[Color], bone_idx: int) -> void:
		var rcount := rows.size()
		if rcount < 2:
			return
		var ccount: int = (rows[0] as Array).size()
		var vnorms: Array = []
		for r in rcount:
			var nrow: Array = []
			for c in ccount:
				nrow.append(Vector3.ZERO)
			vnorms.append(nrow)
		for r in rcount - 1:
			var top: Array = rows[r]
			var bot: Array = rows[r + 1]
			for s in ccount - 1:
				var a: Vector3 = top[s]
				var b: Vector3 = top[s + 1]
				var c: Vector3 = bot[s + 1]
				var d: Vector3 = bot[s]
				var fn := (b - a).cross(d - a)
				if fn.length_squared() < 0.000001:
					fn = Vector3.FORWARD
				else:
					fn = fn.normalized()
				vnorms[r][s] = (vnorms[r][s] as Vector3) + fn
				vnorms[r][s + 1] = (vnorms[r][s + 1] as Vector3) + fn
				vnorms[r + 1][s + 1] = (vnorms[r + 1][s + 1] as Vector3) + fn
				vnorms[r + 1][s] = (vnorms[r + 1][s] as Vector3) + fn
		for r in rcount:
			for s in ccount:
				var n: Vector3 = vnorms[r][s]
				vnorms[r][s] = n.normalized() if n.length_squared() > 0.0001 else Vector3.FORWARD
		for r in rcount - 1:
			var top: Array = rows[r]
			var bot: Array = rows[r + 1]
			var c_top := cols[r]
			var c_bot := cols[r + 1]
			for s in ccount - 1:
				var a: Vector3 = top[s]
				var b: Vector3 = top[s + 1]
				var c: Vector3 = bot[s + 1]
				var d: Vector3 = bot[s]
				var na: Vector3 = vnorms[r][s]
				var nb: Vector3 = vnorms[r][s + 1]
				var nc: Vector3 = vnorms[r + 1][s + 1]
				var nd: Vector3 = vnorms[r + 1][s]
				surf.quad(a, b, c, d, na, nb, nc, nd, c_top, c_top, c_bot, c_bot, bone_idx)
				surf.quad(d, c, b, a, -nd, -nc, -nb, -na, c_bot, c_bot, c_top, c_top, bone_idx)

	func diamond(surf: SurfaceBuf, center: Vector3, radius: float, height: float,
			bone_idx: int, col_hi: Color, col_lo: Color) -> void:
		var top := center + Vector3(0.0, height * 0.5, 0.0)
		var bot := center - Vector3(0.0, height * 0.5, 0.0)
		var ring: Array[Vector3] = [
			center + Vector3(radius, 0.0, 0.0),
			center + Vector3(0.0, 0.0, radius),
			center + Vector3(-radius, 0.0, 0.0),
			center + Vector3(0.0, 0.0, -radius),
		]
		for i in 4:
			var a := ring[i]
			var b := ring[(i + 1) % 4]
			var n_up := (a - top).cross(b - top).normalized()
			surf.tri(top, a, b, n_up, n_up, n_up, col_hi, col_lo, col_lo, bone_idx)
			var n_dn := (b - bot).cross(a - bot).normalized()
			surf.tri(bot, b, a, n_dn, n_dn, n_dn, col_lo, col_lo, col_hi, bone_idx)

	func long_bone(a: Vector3, b: Vector3, r_mid: float, r_start: float, r_end: float,
			bone_idx: int, segs := 7, condyle_axis := Vector3.FORWARD) -> void:
		var delta := b - a
		if delta.length() < 0.006:
			return
		var pts: Array[Vector3] = [a, a + delta * 0.16, a + delta * 0.5, a + delta * 0.84, b]
		var radii: Array[Vector2] = [
			Vector2(r_start * 0.9, r_start * 0.82),
			Vector2(r_start * 0.72, r_start * 0.68),
			Vector2(r_mid, r_mid * 0.9),
			Vector2(r_end * 0.74, r_end * 0.68),
			Vector2(r_end * 0.95, r_end * 0.84),
		]
		tube(bone_surf, pts, radii, segs, bone_idx, BONE_SHADE, BONE_ALBEDO, condyle_axis)
		var rot := basis_along(delta, condyle_axis)
		ellipsoid(bone_surf, a, Vector3(r_start, r_start * 0.85, r_start * 0.9), rot, bone_idx, BONE_WARM, BONE_SHADE, 7, 4)
		ellipsoid(bone_surf, b, Vector3(r_end * 1.06, r_end * 0.85, r_end * 0.9), rot, bone_idx, BONE_WARM, BONE_SHADE, 7, 4)

	func vertebra(pos: Vector3, up_dir: Vector3, radius: float, height: float, bone_idx: int) -> void:
		var rot := basis_along(up_dir, Vector3.FORWARD)
		ellipsoid(bone_surf, pos, Vector3(radius * 1.06, height * 0.56, radius * 0.92), rot, bone_idx, BONE_WARM, BONE_SHADE, 7, 4)
		tube(bone_surf, [pos + Vector3(0.0, 0.0, -radius * 0.5), pos + Vector3(0.0, -height * 0.25, -radius * 1.75)],
			[Vector2(radius * 0.26, height * 0.34), Vector2(radius * 0.14, height * 0.18)], 4, bone_idx, BONE_SHADE, BONE_WARM, Vector3.UP)

	func build_skull_and_crown() -> void:
		var h := bid("Head")
		var head := bp("Head")
		# Gaunt elongated Lich cranium + angular cheekbones.
		ellipsoid(bone_surf, head + Vector3(0.0, 0.114, -0.006), Vector3(0.075, 0.102, 0.094), Basis.IDENTITY, h, BONE_ALBEDO, BONE_WARM, 12, 8)
		ellipsoid(bone_surf, head + Vector3(0.0, 0.130, -0.036), Vector3(0.064, 0.078, 0.066), Basis.IDENTITY, h, BONE_WARM, BONE_SHADE, 9, 6)
		# Heavy furrowed brow.
		var brow: Array[Vector3] = [
			head + Vector3(-0.062, 0.114, 0.052),
			head + Vector3(-0.030, 0.124, 0.076),
			head + Vector3(0.0, 0.106, 0.084),
			head + Vector3(0.030, 0.124, 0.076),
			head + Vector3(0.062, 0.114, 0.052),
		]
		tube(bone_surf, brow, [Vector2(0.011, 0.011), Vector2(0.012, 0.013), Vector2(0.012, 0.012), Vector2(0.012, 0.013), Vector2(0.011, 0.011)],
			6, h, BONE_WARM, BONE_ALBEDO, Vector3.UP)
		for s: float in [-1.0, 1.0]:
			ellipsoid(cavity_surf, head + Vector3(s * 0.031, 0.091, 0.065), Vector3(0.025, 0.022, 0.020), Basis.IDENTITY, h, CAVITY_COLOR, CAVITY_COLOR, 8, 5)
			ellipsoid(soul_surf, head + Vector3(s * 0.031, 0.092, 0.080), Vector3(0.015, 0.010, 0.009), Basis.IDENTITY, h, SOUL_PHASE1, SOUL_PHASE1, 7, 4)
			var cheek: Array[Vector3] = [
				head + Vector3(s * 0.025, 0.064, 0.070),
				head + Vector3(s * 0.059, 0.069, 0.048),
				head + Vector3(s * 0.066, 0.074, 0.006),
			]
			tube(bone_surf, cheek, [Vector2(0.010, 0.012), Vector2(0.013, 0.013), Vector2(0.009, 0.010)], 5, h, BONE_SHADE, BONE_ALBEDO, Vector3.UP)
		# Nasal cavity, maxilla, inner mouth void, hinged mandible & teeth.
		ellipsoid(cavity_surf, head + Vector3(0.0, 0.064, 0.077), Vector3(0.011, 0.017, 0.014), Basis.IDENTITY, h, CAVITY_COLOR, CAVITY_COLOR, 6, 4)
		ellipsoid(bone_surf, head + Vector3(0.0, 0.044, 0.052), Vector3(0.040, 0.018, 0.036), Basis.IDENTITY, h, BONE_WARM, BONE_SHADE, 8, 4)
		ellipsoid(cavity_surf, head + Vector3(0.0, 0.022, 0.050), Vector3(0.034, 0.017, 0.030), Basis.IDENTITY, h, CAVITY_COLOR, CAVITY_COLOR, 6, 4)
		for ti in 6:
			var fx := (float(ti) - 2.5) * 0.0112
			var fz := 0.078 - absf(fx) * 0.34
			ellipsoid(bone_surf, head + Vector3(fx, 0.032, fz), Vector3(0.0049, 0.0082, 0.0048), Basis.IDENTITY, h, BONE_ALBEDO, BONE_WARM, 4, 3)
			ellipsoid(bone_surf, head + Vector3(fx, 0.014, fz - 0.002), Vector3(0.0046, 0.0072, 0.0045), Basis.IDENTITY, h, BONE_ALBEDO, BONE_WARM, 4, 3)
		var jaw: Array[Vector3] = [
			head + Vector3(-0.052, 0.056, 0.006),
			head + Vector3(-0.046, 0.014, 0.026),
			head + Vector3(-0.028, -0.002, 0.066),
			head + Vector3(0.0, -0.006, 0.080),
			head + Vector3(0.028, -0.002, 0.066),
			head + Vector3(0.046, 0.014, 0.026),
			head + Vector3(0.052, 0.056, 0.006),
		]
		tube(bone_surf, jaw, [Vector2(0.010, 0.012), Vector2(0.011, 0.014), Vector2(0.011, 0.013),
			Vector2(0.013, 0.015), Vector2(0.011, 0.013), Vector2(0.011, 0.014), Vector2(0.010, 0.012)], 5, h, BONE_SHADE, BONE_ALBEDO, Vector3.UP)

		# Towering ironwood & tarnished-gold circlet crown + 7 jagged spires.
		var band: Array[Vector3] = []
		var band_r: Array[Vector2] = []
		for i in 17:
			var ang := float(i) * TAU / 16.0
			band.append(head + Vector3(sin(ang) * 0.082, 0.160 + cos(ang) * 0.006, cos(ang) * 0.100 - 0.012))
			band_r.append(Vector2(0.013, 0.020))
		tube(vest_surf, band, band_r, 6, h, GOLD_DARK, GOLD_BRIGHT, Vector3.UP, false)
		var spires := [
			[0.0, 0.165, 0.090, 0.255, 0.020],
			[0.52, 0.145, 0.072, 0.215, 0.017],
			[-0.52, 0.145, 0.072, 0.215, 0.017],
			[1.10, 0.130, 0.055, 0.185, 0.015],
			[-1.10, 0.130, 0.055, 0.185, 0.015],
			[2.35, 0.115, 0.048, 0.155, 0.014],
			[-2.35, 0.115, 0.048, 0.155, 0.014],
		]
		for sp in spires:
			var a: float = sp[0]
			var sy: float = sp[1]
			var sr: float = sp[2]
			var tip_h: float = sp[3]
			var base_w: float = sp[4]
			var bpos := head + Vector3(sin(a) * 0.082, sy, cos(a) * 0.098 - 0.012)
			var mid := bpos + Vector3(sin(a) * 0.028, tip_h * 0.55, cos(a) * 0.022)
			var tip := bpos + Vector3(sin(a) * 0.052, tip_h, cos(a) * 0.036 - sr * 0.22)
			tube(vest_surf, [bpos, mid, tip], [Vector2(base_w, base_w * 0.55), Vector2(base_w * 0.65, base_w * 0.35), Vector2(0.004, 0.004)],
				4, h, GOLD_DARK, GOLD_BRIGHT, Vector3.UP)
		# Floating crown phylactery gem hovering cleanly between the brow horns.
		diamond(soul_surf, head + Vector3(0.0, 0.268, 0.096), 0.026, 0.072, h, SOUL_PHASE1, SOUL_EMIT_PHASE1)

	func build_torso_and_mantle() -> void:
		var pelvis := bp("pelvis")
		var s1 := bp("spine_01")
		var s2 := bp("spine_02")
		var s3 := bp("spine_03")
		var neck := bp("neck_01")
		var head := bp("Head")
		var bs2 := bid("spine_02")
		var bs3 := bid("spine_03")
		var bpv := bid("pelvis")
		# Spine column.
		vertebra(pelvis.lerp(s1, 0.5), s1 - pelvis, 0.032, 0.044, bid("spine_01"))
		vertebra(s1, s2 - s1, 0.031, 0.044, bid("spine_01"))
		vertebra(s1.lerp(s2, 0.55), s2 - s1, 0.030, 0.042, bs2)
		for k in 4:
			var u := float(k) / 4.0
			var pos := s2.lerp(s3, u * 1.35) if u < 0.7 else s3.lerp(neck, (u - 0.7) / 0.3)
			vertebra(pos, neck - s2, 0.029, 0.040, bs2 if pos.y < s3.y - 0.02 else bs3)
		for k in 4:
			vertebra(neck.lerp(head + Vector3(0.0, 0.028, -0.01), float(k) / 3.0), head - neck, 0.022, 0.027, bid("neck_01"))

		# Sculpted sternum & ribcage around the glowing phylactery heart core.
		var sternum_pts: Array[Vector3] = [
			Vector3(0.0, 1.490, 0.104), Vector3(0.0, 1.425, 0.128),
			Vector3(0.0, 1.350, 0.130), Vector3(0.0, 1.275, 0.110),
		]
		tube(bone_surf, sternum_pts, [Vector2(0.030, 0.013), Vector2(0.024, 0.011), Vector2(0.021, 0.010), Vector2(0.013, 0.009)],
			6, bs3, BONE_WARM, BONE_ALBEDO, Vector3.RIGHT)
		var rib_specs := [
			[1.474, 0.128, 0.102, 0.014, true, "spine_03"],
			[1.426, 0.156, 0.124, 0.024, true, "spine_03"],
			[1.374, 0.168, 0.132, 0.032, true, "spine_03"],
			[1.322, 0.164, 0.124, 0.038, true, "spine_03"],
			[1.270, 0.152, 0.108, 0.044, true, "spine_02"],
			[1.220, 0.138, 0.084, 0.046, false, "spine_02"],
		]
		for spec in rib_specs:
			var yb: float = spec[0]
			var wx: float = spec[1]
			var zf: float = spec[2]
			var yd: float = spec[3]
			var bidx := bid(str(spec[5]))
			var zb := -0.056 if yb > 1.38 else -0.040
			for s: float in [-1.0, 1.0]:
				var pts: Array[Vector3] = [
					Vector3(s * 0.020, yb, zb),
					Vector3(s * wx * 0.70, yb - yd * 0.14, zb - 0.026),
					Vector3(s * wx, yb - yd * 0.56, 0.014),
					Vector3(s * wx * 0.72, yb - yd * 0.90, zf * 0.80),
				]
				var rads: Array[Vector2] = [Vector2(0.012, 0.016), Vector2(0.011, 0.017), Vector2(0.010, 0.017), Vector2(0.010, 0.015)]
				if bool(spec[4]):
					pts.append(Vector3(s * 0.022, yb - yd * (0.64 if yb < 1.30 else 0.45), zf))
					rads.append(Vector2(0.009, 0.013))
				tube(bone_surf, pts, rads, 5, bidx, BONE_SHADE, BONE_ALBEDO, Vector3.UP)
		# Dark recessed backing cavity + blazing phylactery heart crystal inside the ribs.
		ellipsoid(cavity_surf, Vector3(0.0, 1.358, -0.015), Vector3(0.095, 0.115, 0.048), Basis.IDENTITY, bs3, CAVITY_COLOR, CAVITY_COLOR, 7, 5)
		diamond(soul_surf, Vector3(0.0, 1.375, 0.055), 0.046, 0.128, bs3, SOUL_PHASE1, SOUL_EMIT_PHASE1)

		# Inner dark robe backing around torso/back (leaves front ribcage exposed!).
		var back_rows: Array = []
		for r in 4:
			var u := float(r) / 3.0
			var y := lerpf(1.50, 1.02, u)
			var w := lerpf(0.20, 0.16, u)
			var z := lerpf(-0.10, -0.09, u)
			back_rows.append([
				Vector3(-w, y, 0.04 - u * 0.01),
				Vector3(-w * 0.96, y, z * 0.72),
				Vector3(0.0, y, z - 0.02),
				Vector3(w * 0.96, y, z * 0.72),
				Vector3(w, y, 0.04 - u * 0.01),
			])
		panel(vest_surf, back_rows, [ROBE_DARK, ROBE_MID, ROBE_DARK, ROBE_HEM], bs2)

		# High flared Lich collar set cleanly behind the skull crown.
		var collar_rows: Array = []
		var collar_us: Array[float] = [0.0, 0.52, 0.86, 1.0]
		for r in collar_us.size():
			var u := collar_us[r]
			var y := lerpf(1.495, 1.725, u)
			var spread := lerpf(0.145, 0.258, u)
			var depth := lerpf(0.125, 0.210, u)
			collar_rows.append([
				Vector3(-spread * 0.76, y - u * 0.06, 0.045),
				Vector3(-spread, y, -depth * 0.45),
				Vector3(-spread * 0.58, y + u * 0.075, -depth),
				Vector3(0.0, y + u * 0.105, -depth * 1.12),
				Vector3(spread * 0.58, y + u * 0.075, -depth),
				Vector3(spread, y, -depth * 0.45),
				Vector3(spread * 0.76, y - u * 0.06, 0.045),
			])
		panel(vest_surf, collar_rows, [ROBE_DARK, ROBE_MID, ROBE_MID, GOLD_DARK], bs3)

		# Draped tattered cloak falling from the high shoulders behind the back.
		var cloak_rows: Array = []
		var cloak_us: Array[float] = [0.0, 0.30, 0.62, 0.90, 1.0]
		for r in cloak_us.size():
			var u := cloak_us[r]
			var y := lerpf(1.52, 0.34, u)
			var w := lerpf(0.24, 0.43, u)
			var z := lerpf(-0.12, -0.29 - sin(u * PI) * 0.04, u)
			var jag := -0.09 if r == 4 else (-0.015 if r == 3 else 0.0)
			cloak_rows.append([
				Vector3(-w, y + jag * 0.4, z + 0.08),
				Vector3(-w * 0.58, y + jag * 1.2, z),
				Vector3(0.0, y + jag * 0.2, z - 0.03),
				Vector3(w * 0.58, y + jag * 1.35, z),
				Vector3(w, y + jag * 0.5, z + 0.08),
			])
		panel(vest_surf, cloak_rows, [ROBE_DARK, ROBE_DARK, ROBE_MID, ROBE_MID, GOLD_DARK], bs2)

		# Broad bone-spiked blackened-gilt pauldrons + upper chest Mantle clasps.
		for side in ["l", "r"]:
			var s := 1.0 if side == "l" else -1.0
			var ua := bp("upperarm_" + side)
			var cl := bp("clavicle_" + side)
			var bua := bid("upperarm_" + side)
			var bcl := bid("clavicle_" + side)
			tube(bone_surf, [Vector3(s * 0.020, 1.490, 0.092), cl.lerp(ua, 0.36) + Vector3(0.0, -0.004, 0.045), ua + Vector3(0.0, 0.018, 0.0)],
				[Vector2(0.013, 0.011), Vector2(0.011, 0.010), Vector2(0.016, 0.013)], 5, bcl, BONE_SHADE, BONE_ALBEDO, Vector3.UP)
			# Layered domed pauldron plates hugging the shoulder socket.
			var p_center := ua + Vector3(s * 0.052, 0.058, 0.0)
			ellipsoid(vest_surf, p_center, Vector3(0.118, 0.088, 0.128), Basis(Vector3.FORWARD, -s * 0.32), bua, ROBE_MID, IRONWOOD, 8, 5)
			ellipsoid(vest_surf, p_center + Vector3(s * 0.018, 0.030, 0.0), Vector3(0.104, 0.042, 0.114), Basis(Vector3.FORWARD, -s * 0.42), bua, GOLD_BRIGHT, GOLD_DARK, 8, 4)
			# Two jagged pale-bone shoulder spikes curling upward/outward.
			tube(bone_surf, [p_center + Vector3(s * 0.042, 0.050, 0.022), p_center + Vector3(s * 0.120, 0.165, 0.008), p_center + Vector3(s * 0.175, 0.255, -0.018)],
				[Vector2(0.026, 0.022), Vector2(0.018, 0.015), Vector2(0.005, 0.005)], 5, bua, BONE_SHADE, BONE_ALBEDO, Vector3.UP)
			tube(bone_surf, [p_center + Vector3(s * 0.058, 0.036, -0.034), p_center + Vector3(s * 0.132, 0.120, -0.070), p_center + Vector3(s * 0.180, 0.170, -0.105)],
				[Vector2(0.020, 0.017), Vector2(0.013, 0.011), Vector2(0.004, 0.004)], 5, bua, BONE_SHADE, BONE_ALBEDO, Vector3.UP)

		# Heavy gilt waist sash & hanging skull reliquary.
		var belt: Array[Vector3] = []
		var belt_r: Array[Vector2] = []
		for i in 15:
			var ang := float(i) * TAU / 14.0
			belt.append(pelvis + Vector3(sin(ang) * 0.155, 0.030, cos(ang) * 0.112))
			belt_r.append(Vector2(0.024, 0.032))
		tube(vest_surf, belt, belt_r, 6, bpv, GOLD_DARK, GOLD_BRIGHT, Vector3.UP, false)
		diamond(vest_surf, pelvis + Vector3(0.0, 0.025, 0.128), 0.038, 0.078, bpv, GOLD_BRIGHT, GOLD_DARK)
		diamond(soul_surf, pelvis + Vector3(0.0, 0.025, 0.145), 0.018, 0.044, bpv, SOUL_PHASE1, SOUL_EMIT_PHASE1)

		# Front ornate dark tabard with crisp narrow gilt hem trim.
		var tabard_f: Array = [
			[pelvis + Vector3(-0.088, 0.005, 0.118), pelvis + Vector3(0.0, 0.005, 0.128), pelvis + Vector3(0.088, 0.005, 0.118)],
			[pelvis + Vector3(-0.102, -0.32, 0.132), pelvis + Vector3(0.0, -0.32, 0.145), pelvis + Vector3(0.102, -0.32, 0.132)],
			[pelvis + Vector3(-0.088, -0.56, 0.122), pelvis + Vector3(0.0, -0.60, 0.136), pelvis + Vector3(0.088, -0.56, 0.122)],
			[pelvis + Vector3(-0.082, -0.62, 0.118), pelvis + Vector3(0.0, -0.69, 0.134), pelvis + Vector3(0.082, -0.62, 0.118)],
		]
		panel(vest_surf, tabard_f, [GOLD_DARK, ROBE_DARK, ROBE_MID, GOLD_DARK], bpv)

	func build_pelvis_and_robes() -> void:
		var p := bp("pelvis")
		var pb := bid("pelvis")
		ellipsoid(bone_surf, p + Vector3(0.0, 0.020, -0.042), Vector3(0.056, 0.068, 0.020), Basis.IDENTITY, pb, BONE_WARM, BONE_SHADE, 7, 4)
		# Hip robe tassets with narrow gilt bottom trim bound per thigh.
		for side in ["l", "r"]:
			var s := 1.0 if side == "l" else -1.0
			var th := bp("thigh_" + side)
			var ca := bp("calf_" + side)
			var bth := bid("thigh_" + side)
			var waist_y := p.y + 0.01
			var mid_y := lerpf(th.y, ca.y, 0.55)
			var hem_y := ca.y - 0.16
			var trim_y := hem_y + 0.065
			var rows: Array = []
			var us: Array[float] = [0.0, 0.34, 0.68, 0.90, 1.0]
			var ys: Array[float] = [waist_y, th.lerp(ca, 0.18).y, mid_y, trim_y, hem_y]
			for r in us.size():
				var u := us[r]
				var y := ys[r]
				var flare := lerpf(0.0, 0.095, u)
				var jag := -0.075 if r == 4 else (-0.015 if r == 3 else 0.0)
				rows.append([
					Vector3(s * 0.030, y + jag * 0.3, 0.105 + flare),
					Vector3(s * (0.145 + flare), y + jag, 0.055 + flare * 0.4),
					Vector3(s * (0.165 + flare), y + jag * 0.2, -0.035),
					Vector3(s * (0.135 + flare), y + jag * 1.15, -0.105 - flare * 0.55),
					Vector3(s * 0.025, y + jag * 0.4, -0.115 - flare * 0.65),
				])
			panel(vest_surf, rows, [ROBE_DARK, ROBE_DARK, ROBE_MID, ROBE_HEM, GOLD_DARK], bth)

	func build_arms() -> void:
		for side in ["l", "r"]:
			var ua := bp("upperarm_" + side)
			var la := bp("lowerarm_" + side)
			var ha := bp("hand_" + side)
			long_bone(ua, la, 0.020, 0.034, 0.030, bid("upperarm_" + side), 7, Vector3.UP)
			# Tattered upper-arm bracer wraps on forearms for regal Lich silhouette.
			var cuff_a := la.lerp(ha, 0.16)
			var cuff_b := la.lerp(ha, 0.72)
			tube(vest_surf, [cuff_a, cuff_b], [Vector2(0.044, 0.040), Vector2(0.034, 0.030)], 7, bid("lowerarm_" + side), GOLD_DARK, ROBE_MID, Vector3.UP)
			long_bone(la + Vector3(0.0, -0.008, -0.012), ha + Vector3(0.0, -0.006, -0.010), 0.012, 0.021, 0.016, bid("lowerarm_" + side), 5, Vector3.UP)
			long_bone(la + Vector3(0.0, 0.008, 0.012), ha + Vector3(0.0, 0.008, 0.012), 0.011, 0.016, 0.019, bid("lowerarm_" + side), 5, Vector3.UP)
			var hb := bid("hand_" + side)
			var mid := bp("middle_01_" + side)
			ellipsoid(bone_surf, ha.lerp(mid, 0.30), Vector3(0.025, 0.016, 0.033), Basis.IDENTITY, hb, BONE_WARM, BONE_SHADE, 6, 4)
			for finger: String in ["index", "middle", "ring", "pinky", "thumb"]:
				var b1_name: String = finger + "_01_" + side
				if not bone_ids.has(b1_name):
					continue
				long_bone(ha.lerp(bp(b1_name), 0.25), bp(b1_name), 0.0065, 0.0085, 0.0095, hb, 4, Vector3.UP)
				for seg in [1, 2, 3]:
					var cur_name := "%s_0%d_%s" % [finger, seg, side]
					var nxt_name := "%s_04_leaf_%s" % [finger, side] if seg == 3 else "%s_0%d_%s" % [finger, seg + 1, side]
					if bone_ids.has(cur_name) and bone_ids.has(nxt_name):
						var r := 0.0066 - float(seg - 1) * 0.0012
						long_bone(bp(cur_name), bp(nxt_name), r * 0.85, r * 1.15, r * 1.05, bid(cur_name), 4, Vector3.UP)

	func build_legs() -> void:
		for side in ["l", "r"]:
			var s := 1.0 if side == "l" else -1.0
			var th := bp("thigh_" + side)
			var ca := bp("calf_" + side)
			var fo := bp("foot_" + side)
			var ba := bp("ball_" + side)
			var leaf_name: String = "ball_leaf_" + side
			var toe_tip := bp(leaf_name) if bone_ids.has(leaf_name) else ba + Vector3(0.0, 0.0, 0.08)
			long_bone(th, ca, 0.025, 0.036, 0.038, bid("thigh_" + side), 7, Vector3.FORWARD)
			ellipsoid(bone_surf, ca + Vector3(0.0, 0.006, 0.044), Vector3(0.026, 0.028, 0.018), Basis.IDENTITY, bid("calf_" + side), BONE_ALBEDO, BONE_SHADE, 6, 4)
			# Gilt-trimmed skeletal greave bands visible beneath the robe hems.
			long_bone(ca + Vector3(-s * 0.007, 0.0, 0.008), fo + Vector3(-s * 0.005, 0.0, 0.006), 0.022, 0.034, 0.029, bid("calf_" + side), 6, Vector3.FORWARD)
			long_bone(ca + Vector3(s * 0.023, -0.015, -0.012), fo + Vector3(s * 0.017, -0.012, -0.009), 0.010, 0.014, 0.015, bid("calf_" + side), 4, Vector3.FORWARD)
			var fb := bid("foot_" + side)
			ellipsoid(bone_surf, fo + Vector3(0.0, -0.040, -0.034), Vector3(0.029, 0.028, 0.042), Basis.IDENTITY, fb, BONE_WARM, BONE_SHADE, 6, 4)
			ellipsoid(bone_surf, fo.lerp(ba, 0.35) + Vector3(0.0, -0.012, 0.0), Vector3(0.035, 0.022, 0.044), Basis.IDENTITY, fb, BONE_WARM, BONE_SHADE, 6, 4)
			for ti in 5:
				var fx := (float(ti) - 2.0) * 0.017
				var end := ba + Vector3(fx * 1.06, -0.002, maxf(0.042, (toe_tip - ba).z))
				long_bone(fo + Vector3(fx * 0.72, -0.024, 0.012), ba + Vector3(fx, 0.0, 0.0), 0.0068, 0.0095, 0.009, fb, 4, Vector3.UP)
				long_bone(ba + Vector3(fx, 0.0, 0.0), end, 0.0060, 0.0085, 0.0065, bid("ball_" + side), 4, Vector3.UP)

	func build(mats: Array[Material]) -> ArrayMesh:
		build_skull_and_crown()
		build_torso_and_mantle()
		build_pelvis_and_robes()
		build_arms()
		build_legs()
		var mesh := ArrayMesh.new()
		bone_surf.commit(mesh, mats[BONE_MAT_INDEX])
		vest_surf.commit(mesh, mats[VESTMENT_MAT_INDEX])
		cavity_surf.commit(mesh, mats[CAVITY_MAT_INDEX])
		soul_surf.commit(mesh, mats[SOUL_MAT_INDEX])
		return mesh


static func make_soul_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = SOUL_PHASE1
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.emission_enabled = true
	mat.emission = SOUL_EMIT_PHASE1
	mat.emission_energy_multiplier = 2.8
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	return mat


static func _make_body_materials() -> Array[Material]:
	var bone := StandardMaterial3D.new()
	bone.albedo_color = Color.WHITE
	bone.vertex_color_use_as_albedo = true
	bone.vertex_color_is_srgb = true
	bone.roughness = 0.72
	bone.metallic_specular = 0.28
	var vest := StandardMaterial3D.new()
	vest.albedo_color = Color.WHITE
	vest.vertex_color_use_as_albedo = true
	vest.vertex_color_is_srgb = true
	vest.roughness = 0.56
	vest.metallic = 0.26
	var cavity := StandardMaterial3D.new()
	cavity.albedo_color = CAVITY_COLOR
	cavity.roughness = 0.96
	return [bone, vest, cavity, make_soul_material()]


static func _build_skin(skel: Skeleton3D) -> Skin:
	var skin := Skin.new()
	for i in skel.get_bone_count():
		skin.add_bind(i, skel.get_bone_global_rest(i).affine_inverse())
	return skin


## Attach a Lich body mesh with a private soul material so Phase 2 glow shifts
## affect only this body instance. Returns {"mesh": MeshInstance3D, "soul": mat}.
static func attach(skel: Skeleton3D) -> Dictionary:
	var soul_mat := make_soul_material()
	if _cached_mesh == null:
		_cached_mesh = Builder.new(skel).build(_make_body_materials())
		_cached_skin = _build_skin(skel)
	var node := MeshInstance3D.new()
	node.name = "LichBodyMesh"
	node.mesh = _cached_mesh
	node.skin = _cached_skin
	node.transform = Transform3D.IDENTITY
	node.skeleton = NodePath("..")
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	node.set_surface_override_material(SOUL_MAT_INDEX, soul_mat)
	skel.add_child(node)
	return {"mesh": node, "soul": soul_mat}


## Build the ornate two-handed Soul Crook aligned with Staff's local -Z axis
## (heel near -0.09, glowing phylactery head at -1.78).
static func build_scepter(soul_mat: StandardMaterial3D) -> Dictionary:
	var root := Node3D.new()
	root.name = "LichSoulCrook"
	var dummy := SurfaceBuf.new()
	var shaft_surf := SurfaceBuf.new()
	var bone_surf := SurfaceBuf.new()
	var b := Builder.new()
	# Twisted dark ironwood shaft running from heel (-0.08) to collar (-1.56).
	var shaft: Array[Vector3] = [
		Vector3(0.0, 0.0, -0.06),
		Vector3(0.008, 0.005, -0.45),
		Vector3(-0.010, -0.004, -0.92),
		Vector3(0.006, 0.006, -1.32),
		Vector3(0.0, 0.0, -1.58),
	]
	b.tube(shaft_surf, shaft, [Vector2(0.012, 0.012), Vector2(0.025, 0.025), Vector2(0.028, 0.028), Vector2(0.032, 0.032), Vector2(0.044, 0.044)],
		7, 0, IRONWOOD, GOLD_DARK, Vector3.UP)
	# Twin bone/gilt crescent horns cradling the floating phylactery orb at z = -1.78.
	for s: float in [-1.0, 1.0]:
		var horn: Array[Vector3] = [
			Vector3(s * 0.022, 0.0, -1.54),
			Vector3(s * 0.140, 0.0, -1.66),
			Vector3(s * 0.175, 0.0, -1.82),
			Vector3(s * 0.105, 0.0, -1.96),
			Vector3(s * 0.030, 0.0, -2.02),
		]
		b.tube(bone_surf, horn, [Vector2(0.026, 0.022), Vector2(0.024, 0.018), Vector2(0.020, 0.015), Vector2(0.013, 0.010), Vector2(0.005, 0.005)],
			6, 0, BONE_SHADE, BONE_ALBEDO, Vector3.UP)
		var back_prong: Array[Vector3] = [
			Vector3(s * 0.020, 0.0, -1.52),
			Vector3(s * 0.095, 0.0, -1.44),
			Vector3(s * 0.140, 0.0, -1.36),
		]
		b.tube(shaft_surf, back_prong, [Vector2(0.018, 0.015), Vector2(0.012, 0.010), Vector2(0.005, 0.005)], 5, 0, GOLD_DARK, GOLD_BRIGHT, Vector3.UP)
	# Heel finial spike.
	b.tube(bone_surf, [Vector3(0.0, 0.0, 0.06), Vector3(0.0, 0.0, -0.09)], [Vector2(0.005, 0.005), Vector2(0.024, 0.024)], 5, 0, BONE_SHADE, BONE_WARM, Vector3.UP)

	var shaft_mat := StandardMaterial3D.new()
	shaft_mat.albedo_color = Color.WHITE
	shaft_mat.vertex_color_use_as_albedo = true
	shaft_mat.vertex_color_is_srgb = true
	shaft_mat.roughness = 0.44
	shaft_mat.metallic = 0.50
	var bone_mat := StandardMaterial3D.new()
	bone_mat.albedo_color = Color.WHITE
	bone_mat.vertex_color_use_as_albedo = true
	bone_mat.vertex_color_is_srgb = true
	bone_mat.roughness = 0.68
	var mesh := ArrayMesh.new()
	shaft_surf.commit(mesh, shaft_mat)
	bone_surf.commit(mesh, bone_mat)
	var model := MeshInstance3D.new()
	model.name = "CrookModel"
	model.mesh = mesh
	model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	root.add_child(model)

	# Hovering phylactery gem nested inside the crescent horns.
	var orb_mesh := ArrayMesh.new()
	b.diamond(dummy, Vector3.ZERO, 0.088, 0.22, 0, Color.WHITE, Color.WHITE)
	dummy.commit(orb_mesh, soul_mat)
	var gem := MeshInstance3D.new()
	gem.name = "PhylacteryGem"
	gem.mesh = orb_mesh
	gem.position = Vector3(0.0, 0.0, -1.79)
	gem.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(gem)

	var light := OmniLight3D.new()
	light.name = "PhylacteryLight"
	light.light_color = SOUL_PHASE1
	light.light_energy = 1.65
	light.omni_range = 6.5
	light.position = Vector3(0.0, 0.0, -1.79)
	light.shadow_enabled = false
	light.distance_fade_enabled = true
	light.distance_fade_begin = 20.0
	light.distance_fade_length = 8.0
	root.add_child(light)
	return {"root": root, "gem": gem, "light": light}


## Build one small gilt-bone shard for The Lich's orbiting dorsal halo.
static func build_halo_shard(soul_mat: StandardMaterial3D) -> MeshInstance3D:
	var surf := SurfaceBuf.new()
	var b := Builder.new()
	b.diamond(surf, Vector3.ZERO, 0.075, 0.34, 0, GOLD_BRIGHT, GOLD_DARK)
	var mesh := ArrayMesh.new()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.WHITE
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.42
	mat.metallic = 0.52
	surf.commit(mesh, mat)
	var node := MeshInstance3D.new()
	node.name = "HaloShard"
	node.mesh = mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var core := MeshInstance3D.new()
	var cmesh := ArrayMesh.new()
	var csurf := SurfaceBuf.new()
	b.diamond(csurf, Vector3.ZERO, 0.036, 0.16, 0, Color.WHITE, Color.WHITE)
	csurf.commit(cmesh, soul_mat)
	core.mesh = cmesh
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(core)
	return node
