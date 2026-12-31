extends RefCounted
## Cached procedural 3D skeleton mesh rigidly skinned to the Archer 65-bone Skeleton3D.
## Every segment is built directly from the rig's rest bone origins so joints meet cleanly
## across every locomotion, swing, bow, guard, cast and ragdoll animation.

const BONE_ALBEDO := Color("eee6d3")
const BONE_WARM := Color("d4c4a2")
const BONE_SHADE := Color("8b7d6c")
const BONE_DEEP := Color("4f4348")
const CAVITY_COLOR := Color("0f0818")
const SOUL_COLOR := Color("d6baff")
const SOUL_EMISSION := Color("a96cff")

static var _cached_mesh: ArrayMesh
static var _cached_skin: Skin
static var _bone_mat: StandardMaterial3D
static var _cavity_mat: StandardMaterial3D
static var _soul_mat: StandardMaterial3D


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

	# Godot 4 culls counter-clockwise faces (CW front faces in right-handed space).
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
	var cavity_surf := SurfaceBuf.new()
	var soul_surf := SurfaceBuf.new()

	func _init(target: Skeleton3D) -> void:
		skel = target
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
			var v := float(r) / float(rings)
			var phi := v * PI
			var sp := sin(phi)
			var cp := cos(phi)
			var row: Array = []
			for s in segs + 1:
				var u := float(s) / float(segs)
				var theta := u * TAU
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

	# Closed tapered tube sweeping an elliptical cross section along points.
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
				prev_x = (up_ref - t * up_ref.dot(t))
				if prev_x.length_squared() < 1e-6:
					prev_x = t.cross(Vector3.UP if absf(t.y) < 0.9 else Vector3.RIGHT)
				prev_x = prev_x.normalized()
			var z_axis := prev_x.cross(t).normalized()
			var u := float(i) / float(count - 1)
			var mid_w := sin(u * PI)
			var col := col_end.lerp(col_mid, mid_w)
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

	# Hourglass long bone (flared rounded condyles at both ends, slender mid-shaft).
	func long_bone(a: Vector3, b: Vector3, r_mid: float, r_start: float, r_end: float,
			bone_idx: int, segs := 5, condyle_axis := Vector3.FORWARD) -> void:
		var delta := b - a
		var length := delta.length()
		if length < 0.006:
			return
		var use_segs := clampi(segs, 4, 6)
		var pts: Array[Vector3] = [
			a,
			a + delta * 0.20,
			a + delta * 0.50,
			a + delta * 0.80,
			b,
		]
		var radii: Array[Vector2] = [
			Vector2(r_start * 0.92, r_start * 0.85),
			Vector2(r_start * 0.72, r_start * 0.68),
			Vector2(r_mid, r_mid * 0.92),
			Vector2(r_end * 0.76, r_end * 0.70),
			Vector2(r_end * 0.98, r_end * 0.86),
		]
		tube(bone_surf, pts, radii, use_segs, bone_idx, BONE_SHADE, BONE_ALBEDO, condyle_axis)
		if length >= 0.06:
			var rot := basis_along(delta, condyle_axis)
			ellipsoid(bone_surf, a, Vector3(r_start * 1.04, r_start * 0.88, r_start * 0.94), rot, bone_idx, BONE_WARM, BONE_SHADE, 5, 3)
			ellipsoid(bone_surf, b, Vector3(r_end * 1.12, r_end * 0.86, r_end * 0.92), rot, bone_idx, BONE_WARM, BONE_SHADE, 5, 3)

	# Individual vertebra drum with a protruding dorsal spinous process.
	func vertebra(pos: Vector3, up_dir: Vector3, radius: float, height: float, bone_idx: int) -> void:
		var rot := basis_along(up_dir, Vector3.FORWARD)
		ellipsoid(bone_surf, pos, Vector3(radius * 1.08, height * 0.58, radius * 0.95), rot, bone_idx, BONE_WARM, BONE_SHADE, 5, 3)
		# Dorsal fin pointing back (-Z) and slightly down.
		var back := Vector3(0.0, -height * 0.25, -radius * 1.65)
		var spine_pts: Array[Vector3] = [pos + Vector3(0.0, 0.0, -radius * 0.55), pos + back]
		var spine_r: Array[Vector2] = [Vector2(radius * 0.28, height * 0.36), Vector2(radius * 0.16, height * 0.20)]
		tube(bone_surf, spine_pts, spine_r, 5, bone_idx, BONE_SHADE, BONE_WARM, Vector3.UP)
		# Transverse wing processes.
		for s: float in [-1.0, 1.0]:
			var wing: Array[Vector3] = [pos, pos + Vector3(s * radius * 1.52, height * 0.08, -radius * 0.35)]
			var wing_r: Array[Vector2] = [Vector2(height * 0.28, radius * 0.26), Vector2(height * 0.16, radius * 0.15)]
			tube(bone_surf, wing, wing_r, 4, bone_idx, BONE_SHADE, BONE_WARM, Vector3.UP)

	func build_skull() -> void:
		var h := bid("Head")
		var head := bp("Head")
		# Cranium dome + sculpted occipital curve.
		ellipsoid(bone_surf, head + Vector3(0.0, 0.106, -0.008), Vector3(0.076, 0.090, 0.092), Basis.IDENTITY, h, BONE_ALBEDO, BONE_WARM, 12, 8)
		ellipsoid(bone_surf, head + Vector3(0.0, 0.114, -0.036), Vector3(0.064, 0.070, 0.064), Basis.IDENTITY, h, BONE_WARM, BONE_SHADE, 10, 6)
		# Sleek supraorbital brow ridge integrated tightly onto the forehead.
		var brow: Array[Vector3] = [
			head + Vector3(-0.056, 0.106, 0.054),
			head + Vector3(-0.028, 0.111, 0.074),
			head + Vector3(0.0, 0.103, 0.079),
			head + Vector3(0.028, 0.111, 0.074),
			head + Vector3(0.056, 0.106, 0.054),
		]
		var brow_r: Array[Vector2] = [
			Vector2(0.009, 0.010), Vector2(0.010, 0.011), Vector2(0.010, 0.010), Vector2(0.010, 0.011), Vector2(0.009, 0.010),
		]
		tube(bone_surf, brow, brow_r, 6, h, BONE_WARM, BONE_ALBEDO, Vector3.UP)
		# Dark recessed eye sockets + glowing pale-violet necromantic eyes clearly visible inside.
		for s: float in [-1.0, 1.0]:
			var sock := head + Vector3(s * 0.030, 0.088, 0.064)
			ellipsoid(cavity_surf, sock, Vector3(0.022, 0.019, 0.018), Basis.IDENTITY, h, CAVITY_COLOR, CAVITY_COLOR, 8, 5)
			# Orbital side rim bone frame.
			ellipsoid(bone_surf, head + Vector3(s * 0.053, 0.085, 0.054), Vector3(0.011, 0.024, 0.019), Basis.IDENTITY, h, BONE_WARM, BONE_SHADE, 6, 4)
			# Zygomatic cheekbone arch sweeping smoothly back toward temple.
			var cheek: Array[Vector3] = [
				head + Vector3(s * 0.025, 0.062, 0.068),
				head + Vector3(s * 0.055, 0.066, 0.048),
				head + Vector3(s * 0.062, 0.071, 0.010),
			]
			var cheek_r: Array[Vector2] = [Vector2(0.010, 0.011), Vector2(0.012, 0.012), Vector2(0.008, 0.010)]
			tube(bone_surf, cheek, cheek_r, 5, h, BONE_SHADE, BONE_ALBEDO, Vector3.UP)
			# Glowing undead eye ember seated cleanly inside the front of the dark socket.
			ellipsoid(soul_surf, head + Vector3(s * 0.030, 0.088, 0.077), Vector3(0.013, 0.009, 0.009), Basis.IDENTITY, h, SOUL_COLOR, SOUL_COLOR, 7, 4)
		# Nasal cavity (inverted dark void) + nasal bridge.
		ellipsoid(cavity_surf, head + Vector3(0.0, 0.064, 0.076), Vector3(0.011, 0.016, 0.014), Basis.IDENTITY, h, CAVITY_COLOR, CAVITY_COLOR, 6, 4)
		var nose_pts: Array[Vector3] = [head + Vector3(0.0, 0.095, 0.080), head + Vector3(0.0, 0.073, 0.086)]
		tube(bone_surf, nose_pts, [Vector2(0.007, 0.006), Vector2(0.007, 0.005)], 5, h, BONE_WARM, BONE_ALBEDO, Vector3.FORWARD)
		# Upper maxilla / muzzle + dark inner mouth cavity.
		ellipsoid(bone_surf, head + Vector3(0.0, 0.044, 0.050), Vector3(0.040, 0.018, 0.036), Basis.IDENTITY, h, BONE_WARM, BONE_SHADE, 8, 5)
		ellipsoid(cavity_surf, head + Vector3(0.0, 0.022, 0.048), Vector3(0.034, 0.015, 0.030), Basis.IDENTITY, h, CAVITY_COLOR, CAVITY_COLOR, 7, 4)
		# Upper teeth row.
		for ti in 6:
			var fx := (float(ti) - 2.5) * 0.0110
			var fz := 0.076 - absf(fx) * 0.34
			ellipsoid(bone_surf, head + Vector3(fx, 0.032, fz), Vector3(0.0049, 0.0080, 0.0048), Basis.IDENTITY, h, BONE_ALBEDO, BONE_WARM, 5, 3)
		# Hinged mandible (jaw bone) sweeping forward to a crisp chin + lower teeth.
		var jaw: Array[Vector3] = [
			head + Vector3(-0.050, 0.056, 0.006),
			head + Vector3(-0.046, 0.018, 0.024),
			head + Vector3(-0.029, 0.004, 0.064),
			head + Vector3(0.0, 0.002, 0.077),
			head + Vector3(0.029, 0.004, 0.064),
			head + Vector3(0.046, 0.018, 0.024),
			head + Vector3(0.050, 0.056, 0.006),
		]
		var jaw_r: Array[Vector2] = [
			Vector2(0.010, 0.012), Vector2(0.011, 0.014), Vector2(0.011, 0.013),
			Vector2(0.012, 0.014), Vector2(0.011, 0.013), Vector2(0.011, 0.014), Vector2(0.010, 0.012),
		]
		tube(bone_surf, jaw, jaw_r, 6, h, BONE_SHADE, BONE_ALBEDO, Vector3.UP)
		for ti in 6:
			var fx := (float(ti) - 2.5) * 0.0104
			var fz := 0.074 - absf(fx) * 0.36
			ellipsoid(bone_surf, head + Vector3(fx, 0.016, fz), Vector3(0.0046, 0.0072, 0.0046), Basis.IDENTITY, h, BONE_ALBEDO, BONE_WARM, 5, 3)

	func build_spine_and_ribcage() -> void:
		var pelvis := bp("pelvis")
		var s1 := bp("spine_01")
		var s2 := bp("spine_02")
		var s3 := bp("spine_03")
		var neck := bp("neck_01")
		var head := bp("Head")
		# Lumbar vertebrae (pelvis -> spine_02).
		vertebra(pelvis.lerp(s1, 0.50), s1 - pelvis, 0.032, 0.044, bid("spine_01"))
		vertebra(s1, s2 - s1, 0.031, 0.044, bid("spine_01"))
		vertebra(s1.lerp(s2, 0.55), s2 - s1, 0.030, 0.042, bid("spine_02"))
		# Thoracic vertebrae (spine_02 -> neck_01).
		for k in 4:
			var u := float(k) / 4.0
			var p := s2.lerp(s3, u * 1.4) if u < 0.7 else s3.lerp(neck, (u - 0.7) / 0.3)
			var bone_idx := bid("spine_02") if p.y < s3.y - 0.02 else bid("spine_03")
			vertebra(p, neck - s2, 0.029 - 0.002 * u, 0.040, bone_idx)
		vertebra(s3.lerp(neck, 0.62), neck - s3, 0.027, 0.038, bid("spine_03"))
		# Cervical vertebrae (neck_01 -> skull base, meeting continuously).
		for k in 4:
			var u := float(k) / 3.0
			vertebra(neck.lerp(head + Vector3(0.0, 0.028, -0.010), u), head - neck, 0.022, 0.027, bid("neck_01"))

		# Sternum shield plate curving down front of ribcage (spine_03).
		var sternum_pts: Array[Vector3] = [
			Vector3(0.0, 1.482, 0.098),
			Vector3(0.0, 1.425, 0.120),
			Vector3(0.0, 1.352, 0.124),
			Vector3(0.0, 1.280, 0.106),
		]
		var sternum_r: Array[Vector2] = [
			Vector2(0.029, 0.012), Vector2(0.024, 0.011), Vector2(0.021, 0.010), Vector2(0.012, 0.009),
		]
		tube(bone_surf, sternum_pts, sternum_r, 6, bid("spine_03"), BONE_WARM, BONE_ALBEDO, Vector3.RIGHT)

		# 7 pairs of curved flattened ribs (upper 4 on spine_03, lower 3 on spine_02).
		var rib_specs := [
			# [y_back, width_x, z_front, y_drop, connects_sternum, bone_name]
			[1.472, 0.118, 0.096, 0.014, true, "spine_03"],
			[1.426, 0.145, 0.118, 0.024, true, "spine_03"],
			[1.376, 0.156, 0.124, 0.032, true, "spine_03"],
			[1.326, 0.154, 0.118, 0.038, true, "spine_03"],
			[1.276, 0.146, 0.104, 0.044, true, "spine_02"],
			[1.226, 0.132, 0.080, 0.046, false, "spine_02"],
			[1.178, 0.114, 0.042, 0.042, false, "spine_02"],
		]
		for spec in rib_specs:
			var yb: float = spec[0]
			var wx: float = spec[1]
			var zf: float = spec[2]
			var yd: float = spec[3]
			var joins: bool = spec[4]
			var bidx := bid(str(spec[5]))
			var zb := -0.056 if yb > 1.38 else -0.040
			for s: float in [-1.0, 1.0]:
				var pts: Array[Vector3] = [
					Vector3(s * 0.018, yb, zb),
					Vector3(s * wx * 0.68, yb - yd * 0.15, zb - 0.024),
					Vector3(s * wx, yb - yd * 0.55, 0.012),
					Vector3(s * wx * 0.72, yb - yd * 0.90, zf * 0.80),
				]
				var rads: Array[Vector2] = [
					Vector2(0.011, 0.015), Vector2(0.010, 0.016), Vector2(0.009, 0.016), Vector2(0.009, 0.014),
				]
				if joins:
					pts.append(Vector3(s * 0.020, yb - yd * 0.66 if yb < 1.30 else yb - yd * 0.45, zf))
					rads.append(Vector2(0.008, 0.012))
				tube(bone_surf, pts, rads, 5, bidx, BONE_SHADE, BONE_ALBEDO, Vector3.UP)

		# Hollow ribcage! Only a small glowing violet soul-core floats inside the ribs.
		ellipsoid(soul_surf, Vector3(0.0, 1.36, 0.025), Vector3(0.028, 0.050, 0.024), Basis.IDENTITY, bid("spine_03"), SOUL_COLOR, SOUL_EMISSION, 6, 4)

		# Twin flat triangular scapulae (shoulder blades) on upper back.
		for s: float in [-1.0, 1.0]:
			var scap_c := Vector3(s * 0.105, 1.404, -0.088)
			ellipsoid(bone_surf, scap_c, Vector3(0.056, 0.076, 0.009), Basis(Vector3.UP, -s * 0.24), bid("spine_03"), BONE_WARM, BONE_SHADE, 6, 4)
			# Spine crest across shoulder blade toward acromion.
			var ridge: Array[Vector3] = [
				Vector3(s * 0.048, 1.430, -0.090),
				Vector3(s * 0.130, 1.456, -0.088),
				Vector3(s * 0.184, 1.464, -0.068),
			]
			tube(bone_surf, ridge, [Vector2(0.009, 0.008), Vector2(0.011, 0.009), Vector2(0.015, 0.012)], 5, bid("spine_03"), BONE_SHADE, BONE_ALBEDO, Vector3.UP)

		# Flatter S-curved clavicles sitting cleanly across top of chest.
		for side in ["l", "r"]:
			var s := 1.0 if side == "l" else -1.0
			var clav := bp("clavicle_" + side)
			var uarm := bp("upperarm_" + side)
			var pts: Array[Vector3] = [
				Vector3(s * 0.020, 1.482, 0.090),
				clav.lerp(uarm, 0.38) + Vector3(0.0, -0.006, 0.044),
				uarm + Vector3(0.0, 0.016, 0.0),
			]
			tube(bone_surf, pts, [Vector2(0.013, 0.011), Vector2(0.010, 0.010), Vector2(0.016, 0.013)], 6, bid("clavicle_" + side), BONE_SHADE, BONE_ALBEDO, Vector3.UP)

	func build_pelvis() -> void:
		var p := bp("pelvis")
		var pb := bid("pelvis")
		# Sacrum wedge in back (flat, tapered, not bulbous).
		ellipsoid(bone_surf, p + Vector3(0.0, 0.022, -0.042), Vector3(0.052, 0.068, 0.018), Basis.IDENTITY, pb, BONE_WARM, BONE_SHADE, 8, 5)
		# Pubic symphysis arch in front.
		var pubis: Array[Vector3] = [
			p + Vector3(-0.088, -0.008, -0.004),
			p + Vector3(-0.056, -0.056, 0.042),
			p + Vector3(0.0, -0.068, 0.056),
			p + Vector3(0.056, -0.056, 0.042),
			p + Vector3(0.088, -0.008, -0.004),
		]
		tube(bone_surf, pubis, [Vector2(0.020, 0.020), Vector2(0.018, 0.018), Vector2(0.022, 0.022), Vector2(0.018, 0.018), Vector2(0.020, 0.020)], 6, pb, BONE_SHADE, BONE_ALBEDO, Vector3.UP)
		# Flared butterfly iliac wing crests + hip sockets.
		for s: float in [-1.0, 1.0]:
			var wing_pts: Array[Vector3] = [
				p + Vector3(s * 0.042, 0.045, -0.045),
				p + Vector3(s * 0.118, 0.086, -0.010),
				p + Vector3(s * 0.132, 0.042, 0.048),
				p + Vector3(s * 0.094, -0.008, 0.034),
			]
			tube(bone_surf, wing_pts, [Vector2(0.018, 0.032), Vector2(0.020, 0.048), Vector2(0.018, 0.036), Vector2(0.022, 0.026)], 6, pb, BONE_SHADE, BONE_ALBEDO, Vector3.UP)
			# Ischial loop underneath hip socket.
			ellipsoid(bone_surf, p + Vector3(s * 0.088, -0.015, 0.005), Vector3(0.038, 0.042, 0.036), Basis.IDENTITY, pb, BONE_WARM, BONE_SHADE, 7, 5)

	func build_arms() -> void:
		for side in ["l", "r"]:
			var ua := bp("upperarm_" + side)
			var la := bp("lowerarm_" + side)
			var ha := bp("hand_" + side)
			# Humerus.
			long_bone(ua, la, 0.020, 0.035, 0.031, bid("upperarm_" + side), 8, Vector3.UP)
			# Forearm dual bones: thicker radius (thumb/front side) + thinner ulna (back/elbow side).
			var ulna_off := Vector3(0.0, -0.009, -0.014)
			var rad_off := Vector3(0.0, 0.009, 0.014)
			long_bone(la + ulna_off, ha + ulna_off * 0.80, 0.012, 0.022, 0.016, bid("lowerarm_" + side), 6, Vector3.UP)
			long_bone(la + rad_off * 0.60, ha + rad_off, 0.011, 0.017, 0.020, bid("lowerarm_" + side), 6, Vector3.UP)
			# Carpal block + metacarpals fanning to knuckle row.
			var hb := bid("hand_" + side)
			var mid := bp("middle_01_" + side)
			var palm_c := ha.lerp(mid, 0.30)
			ellipsoid(bone_surf, palm_c, Vector3(0.024, 0.015, 0.032), Basis.IDENTITY, hb, BONE_WARM, BONE_SHADE, 7, 4)
			for finger: String in ["index", "middle", "ring", "pinky", "thumb"]:
				var b1_name: String = finger + "_01_" + side
				if not bone_ids.has(b1_name):
					continue
				var k1 := bp(b1_name)
				long_bone(ha.lerp(k1, 0.25), k1, 0.0062, 0.0082, 0.0092, hb, 5, Vector3.UP)
				# Phalanges bound rigidly to each finger joint so grips curl realistically.
				for seg in [1, 2, 3]:
					var cur_name := "%s_0%d_%s" % [finger, seg, side]
					var nxt_name := "%s_0%d_%s" % [finger, seg + 1, side]
					if seg == 3:
						nxt_name = "%s_04_leaf_%s" % [finger, side]
					if bone_ids.has(cur_name) and bone_ids.has(nxt_name):
						var p_a := bp(cur_name)
						var p_b := bp(nxt_name)
						var r := 0.0064 - float(seg - 1) * 0.0012
						long_bone(p_a, p_b, r * 0.85, r * 1.15, r * 1.05, bid(cur_name), 5, Vector3.UP)

	func build_legs() -> void:
		for side in ["l", "r"]:
			var s := 1.0 if side == "l" else -1.0
			var th := bp("thigh_" + side)
			var ca := bp("calf_" + side)
			var fo := bp("foot_" + side)
			var ba := bp("ball_" + side)
			var leaf_name: String = "ball_leaf_" + side
			var toe_tip := bp(leaf_name) if bone_ids.has(leaf_name) else ba + Vector3(0.0, 0.0, 0.08)
			# Femoral head & angled neck into pelvis socket + femur shaft.
			var hip_head := th + Vector3(-s * 0.018, 0.006, 0.004)
			long_bone(hip_head, th + Vector3(s * 0.022, -0.028, 0.0), 0.019, 0.032, 0.024, bid("thigh_" + side), 7, Vector3.FORWARD)
			long_bone(th, ca, 0.024, 0.036, 0.038, bid("thigh_" + side), 8, Vector3.FORWARD)
			# Patella kneecap + thick front-inner tibia + slender outer fibula.
			ellipsoid(bone_surf, ca + Vector3(0.0, 0.006, 0.044), Vector3(0.025, 0.027, 0.017), Basis.IDENTITY, bid("calf_" + side), BONE_ALBEDO, BONE_SHADE, 7, 5)
			var tib_off := Vector3(-s * 0.007, 0.0, 0.008)
			var fib_off := Vector3(s * 0.023, -0.015, -0.012)
			long_bone(ca + tib_off, fo + tib_off * 0.7, 0.021, 0.034, 0.029, bid("calf_" + side), 7, Vector3.FORWARD)
			long_bone(ca + fib_off, fo + fib_off * 0.75, 0.0095, 0.014, 0.015, bid("calf_" + side), 5, Vector3.FORWARD)
			# Calcaneus heel + metatarsal arch rods + skeletal toes.
			var fb := bid("foot_" + side)
			ellipsoid(bone_surf, fo + Vector3(0.0, -0.040, -0.034), Vector3(0.028, 0.028, 0.042), Basis.IDENTITY, fb, BONE_WARM, BONE_SHADE, 7, 5)
			ellipsoid(bone_surf, fo.lerp(ba, 0.35) + Vector3(0.0, -0.012, 0.0), Vector3(0.034, 0.022, 0.044), Basis.IDENTITY, fb, BONE_WARM, BONE_SHADE, 6, 4)
			for ti in 5:
				var fx := (float(ti) - 2.0) * 0.017
				var len_scale := 1.0 - absf(float(ti) - 1.2) * 0.08
				var start := fo + Vector3(fx * 0.72, -0.024, 0.012)
				var knuckle := ba + Vector3(fx, 0.0, 0.0)
				var end := ba + Vector3(fx * 1.06, -0.002, maxf(0.042, (toe_tip - ba).z) * len_scale)
				long_bone(start, knuckle, 0.0068, 0.0095, 0.0090, fb, 5, Vector3.UP)
				long_bone(knuckle, end, 0.0060, 0.0085, 0.0065, bid("ball_" + side), 5, Vector3.UP)

	func build(bone_mat: Material, cavity_mat: Material, soul_mat: Material) -> ArrayMesh:
		build_skull()
		build_spine_and_ribcage()
		build_pelvis()
		build_arms()
		build_legs()
		var mesh := ArrayMesh.new()
		bone_surf.commit(mesh, bone_mat)
		cavity_surf.commit(mesh, cavity_mat)
		soul_surf.commit(mesh, soul_mat)
		return mesh


static func _get_bone_mat() -> StandardMaterial3D:
	if _bone_mat == null:
		_bone_mat = StandardMaterial3D.new()
		_bone_mat.albedo_color = Color.WHITE
		_bone_mat.vertex_color_use_as_albedo = true
		_bone_mat.vertex_color_is_srgb = true
		_bone_mat.roughness = 0.76
		_bone_mat.metallic = 0.0
		_bone_mat.metallic_specular = 0.25
		_bone_mat.cull_mode = BaseMaterial3D.CULL_BACK
	return _bone_mat


static func _get_cavity_mat() -> StandardMaterial3D:
	if _cavity_mat == null:
		_cavity_mat = StandardMaterial3D.new()
		_cavity_mat.albedo_color = CAVITY_COLOR
		_cavity_mat.roughness = 0.96
		_cavity_mat.metallic = 0.0
		_cavity_mat.cull_mode = BaseMaterial3D.CULL_BACK
	return _cavity_mat


static func _get_soul_mat() -> StandardMaterial3D:
	if _soul_mat == null:
		_soul_mat = StandardMaterial3D.new()
		_soul_mat.albedo_color = SOUL_COLOR
		_soul_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_soul_mat.emission_enabled = true
		_soul_mat.emission = SOUL_EMISSION
		_soul_mat.emission_energy_multiplier = 2.4
		_soul_mat.cull_mode = BaseMaterial3D.CULL_BACK
	return _soul_mat


static func _build_skin(skel: Skeleton3D) -> Skin:
	var skin := Skin.new()
	for i in skel.get_bone_count():
		skin.add_bind(i, skel.get_bone_global_rest(i).affine_inverse())
	return skin


## Attach the cached skeletal mesh directly to the Skeleton3D so local mesh space
## equals Skeleton3D space identically with zero Armature transform drift.
static func attach(skel: Skeleton3D) -> MeshInstance3D:
	if _cached_mesh == null:
		_cached_mesh = Builder.new(skel).build(_get_bone_mat(), _get_cavity_mat(), _get_soul_mat())
		_cached_skin = _build_skin(skel)
	var node := MeshInstance3D.new()
	node.name = "SkeletonBones"
	node.mesh = _cached_mesh
	node.skin = _cached_skin
	node.transform = Transform3D.IDENTITY
	node.skeleton = NodePath("..")
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	skel.add_child(node)
	return node
