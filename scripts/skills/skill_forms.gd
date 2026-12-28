extends RefCounted
## Sculpted 3D procedural geometry builder for all F and G skill VFX.
## Produces paired indexed ArrayMeshes per silhouette:
##   - solid: closed/beveled 3D geometry with real normals (skill_ink.gdshader)
##   - energy: feathered volumetric fire, trails, slashes & rune discs (skill_energy.gdshader)
##
## Solid COLOR.g material classes: METAL=0.0, ROCK=0.33, BONE=0.67, RADIANT=1.0
## Energy COLOR.g style modes:     FIRE=0.0,  WAKE=0.33, GROUND=0.67, MIST=1.0

const X := Vector3.RIGHT
const Y := Vector3.UP
const Z := Vector3.BACK

const METAL := 0.0
const ROCK := 0.33
const BONE := 0.67
const RADIANT := 1.0

const E_FIRE := 0.0
const E_WAKE := 0.33
const E_GROUND := 0.67
const E_MIST := 1.0

# Animation channel IDs match skill_ink.gdshader and skill_energy.gdshader.
enum {
	BODY, SPIN, WAKE, BURST, CUT, WHIRL, CRACK, THREAD, SEAL, COUNTDOWN,
	WAVE, RAIN, FUNNEL, RIB, WALL, SPIRIT, PLUME, ASH, TUMBLE,
	CHAIN, REEL, LATCH, COMET, CINDER, PINION, ROCK_WAVE, ORBIT_BLADE, WING_FLAP
}

class Buffer:
	var pts := PackedVector3Array()
	var nrms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()

	func has_data() -> bool:
		return not idx.is_empty()

	func to_mesh() -> ArrayMesh:
		if idx.is_empty():
			return null
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = pts
		arrays[Mesh.ARRAY_NORMAL] = nrms
		arrays[Mesh.ARRAY_INDEX] = idx
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_TEX_UV2] = uv2s
		arrays[Mesh.ARRAY_COLOR] = cols
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return mesh

var _solid := Buffer.new()
var _energy := Buffer.new()
var _buf: Buffer
var _channel: int = BODY
var _phase := 0.0
var _mat := METAL


func _use_solid(channel: int = BODY, phase := 0.0, mat := METAL) -> void:
	_buf = _solid
	_channel = channel
	_phase = phase
	_mat = mat


func _use_energy(channel: int = WAKE, phase := 0.0, style := E_WAKE) -> void:
	_buf = _energy
	_channel = channel
	_phase = phase
	_mat = style


func _v(p: Vector3, n: Vector3, u: float, v: float, heat: float, alpha := 1.0) -> int:
	var i := _buf.pts.size()
	_buf.pts.append(p)
	_buf.nrms.append(n.normalized() if n.length_squared() > 0.000001 else Y)
	_buf.uvs.append(Vector2(u, v))
	_buf.uv2s.append(Vector2(_channel, _phase))
	_buf.cols.append(Color(clampf(heat, 0.0, 1.0), _mat, 0.0, clampf(alpha, 0.0, 1.0)))
	return i


func _tri(a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3,
		ua: Vector2, ub: Vector2, uc: Vector2, ha: float, hb: float, hc: float,
		aa := 1.0, ab := 1.0, ac := 1.0) -> void:
	var ia := _v(a, na, ua.x, ua.y, ha, aa)
	var ib := _v(b, nb, ub.x, ub.y, hb, ab)
	var ic := _v(c, nc, uc.x, uc.y, hc, ac)
	_buf.idx.append(ia)
	_buf.idx.append(ib)
	_buf.idx.append(ic)


func _flat_tri(a: Vector3, b: Vector3, c: Vector3, ha: float, hb := -1.0, hc := -1.0,
		alpha := 1.0, ua := Vector2(0.0, -1.0), ub := Vector2(0.0, 1.0), uc := Vector2(1.0, 0.0)) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-10:
		return
	n = n.normalized()
	if hb < 0.0: hb = ha
	if hc < 0.0: hc = ha
	_tri(a, b, c, n, n, n, ua, ub, uc, ha, hb, hc, alpha, alpha, alpha)


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, ha: float, hb := -1.0, hc := -1.0, hd := -1.0,
		alpha := 1.0, u0 := 0.0, u1 := 1.0) -> void:
	if hb < 0.0: hb = ha
	if hc < 0.0: hc = hb
	if hd < 0.0: hd = ha
	var n := (b - a).cross(d - a)
	if n.length_squared() < 1e-10:
		n = (c - b).cross(a - b)
	if n.length_squared() < 1e-10:
		return
	n = n.normalized()
	_tri(a, b, c, n, n, n, Vector2(u0, -1.0), Vector2(u1, -1.0), Vector2(u1, 1.0), ha, hb, hc, alpha, alpha, alpha)
	_tri(a, c, d, n, n, n, Vector2(u0, -1.0), Vector2(u1, 1.0), Vector2(u0, 1.0), ha, hc, hd, alpha, alpha, alpha)


## Solid double-beveled diamond/kite blade segment between `a` and `b`.
func _bevel_blade(a: Vector3, b: Vector3, side: Vector3, thickness: float, heat := 0.65, bulge := 0.36) -> void:
	var axis := b - a
	if axis.length_squared() < 1e-8:
		return
	var mid := a.lerp(b, bulge)
	var normal := side.cross(axis.normalized()).normalized() * thickness
	var l := mid - side
	var r := mid + side
	var top := mid + normal
	var bot := mid - normal
	# Faceted diamond prism with bright bevel edges.
	_flat_tri(a, top, l, heat * 0.45, heat * 0.85, heat * 0.95)
	_flat_tri(top, b, l, heat * 0.85, heat, heat * 0.95)
	_flat_tri(a, r, top, heat * 0.45, heat * 0.95, heat * 0.85)
	_flat_tri(r, b, top, heat * 0.95, heat, heat * 0.85)
	_flat_tri(a, l, bot, heat * 0.35, heat * 0.88, heat * 0.38)
	_flat_tri(l, b, bot, heat * 0.88, heat * 0.95, heat * 0.38)
	_flat_tri(a, bot, r, heat * 0.35, heat * 0.38, heat * 0.88)
	_flat_tri(bot, b, r, heat * 0.38, heat * 0.95, heat * 0.88)


## Closed swept 3D tube along any polyline using parallel transport frames.
func _tube(points: Array, radii: Array, sides: int, heat_a: float, heat_b := -1.0,
		closed := false, smooth := true, alpha := 1.0, u_scale := 1.0) -> void:
	if heat_b < 0.0: heat_b = heat_a
	var count := points.size()
	if count < 2:
		return
	var tangents: Array[Vector3] = []
	for i in count:
		var t: Vector3
		if closed:
			t = (points[(i + 1) % count] - points[(i - 1 + count) % count]).normalized()
		elif i == 0:
			t = (points[1] - points[0]).normalized()
		elif i == count - 1:
			t = (points[i] - points[i - 1]).normalized()
		else:
			t = (points[i + 1] - points[i - 1]).normalized()
		tangents.append(t if t.length_squared() > 1e-8 else -Z)
	var ref := Y if absf(tangents[0].y) < 0.9 else X
	var n0 := tangents[0].cross(ref).normalized()
	var rings: Array = []
	var normals: Array = []
	var cur_n := n0
	for i in count:
		var t := tangents[i]
		if i > 0:
			var axis := tangents[i - 1].cross(t)
			if axis.length_squared() > 1e-8:
				var angle := clampf(tangents[i - 1].angle_to(t), -PI, PI)
				cur_n = cur_n.rotated(axis.normalized(), angle).normalized()
		var cur_b := t.cross(cur_n).normalized()
		var r: float = radii[mini(i, radii.size() - 1)]
		var ring: Array[Vector3] = []
		var nring: Array[Vector3] = []
		for j in sides:
			var a := TAU * float(j) / float(sides)
			var dir := cur_n * cos(a) + cur_b * sin(a)
			ring.append(points[i] + dir * r)
			nring.append(dir)
		rings.append(ring)
		normals.append(nring)
	var segs := count if closed else count - 1
	for i in segs:
		var i2 := (i + 1) % count
		var u0 := float(i) / float(maxi(1, segs)) * u_scale
		var u1 := float(i + 1) / float(maxi(1, segs)) * u_scale
		var h0 := lerpf(heat_a, heat_b, float(i) / float(maxi(1, segs)))
		var h1 := lerpf(heat_a, heat_b, float(i + 1) / float(maxi(1, segs)))
		for j in sides:
			var j2 := (j + 1) % sides
			var v0 := float(j) / float(sides) * 2.0 - 1.0
			var v1 := float(j + 1) / float(sides) * 2.0 - 1.0
			var p00: Vector3 = rings[i][j]
			var p01: Vector3 = rings[i][j2]
			var p10: Vector3 = rings[i2][j]
			var p11: Vector3 = rings[i2][j2]
			if smooth:
				var n00: Vector3 = normals[i][j]
				var n01: Vector3 = normals[i][j2]
				var n10: Vector3 = normals[i2][j]
				var n11: Vector3 = normals[i2][j2]
				# Outward CCW winding: (p11 - p00) x (p10 - p00) points along +cur_n.
				_tri(p00, p11, p10, n00, n11, n10, Vector2(u0, v0), Vector2(u1, v1), Vector2(u1, v0), h0, h1, h1, alpha, alpha, alpha)
				_tri(p00, p01, p11, n00, n01, n11, Vector2(u0, v0), Vector2(u0, v1), Vector2(u1, v1), h0, h0, h1, alpha, alpha, alpha)
			else:
				_flat_tri(p00, p11, p10, h0, h1, h1, alpha, Vector2(u0, v0), Vector2(u1, v1), Vector2(u1, v0))
				_flat_tri(p00, p01, p11, h0, h0, h1, alpha, Vector2(u0, v0), Vector2(u0, v1), Vector2(u1, v1))
	if not closed:
		var r0: float = radii[0]
		var r1: float = radii[radii.size() - 1]
		if r0 > 0.002:
			for j in sides:
				var j2 := (j + 1) % sides
				_flat_tri(points[0], rings[0][j2], rings[0][j], heat_a)
		if r1 > 0.002:
			for j in sides:
				var j2 := (j + 1) % sides
				_flat_tri(points[count - 1], rings[count - 1][j], rings[count - 1][j2], heat_b)


## Revolved closed solid along local axis (start -> end). `profile` is Array[Vector2(z_along, radius)].
func _lathe_z(profile: Array, sides: int, heat_base: float, heat_tip := -1.0,
		z_offset := 0.0, smooth := true) -> void:
	if heat_tip < 0.0: heat_tip = heat_base
	var pts: Array[Vector3] = []
	var rads: Array[float] = []
	for p: Vector2 in profile:
		pts.append(Z * (p.x + z_offset))
		rads.append(maxf(0.001, p.y))
	_tube(pts, rads, sides, heat_base, heat_tip, false, smooth)


## Swept volumetric ribbon: UV.x goes u0..u1 along path, UV.y goes -1..+1 across.
func _ribbon(centers: Array, rights: Array, widths: Array, heat_a: float, heat_b := -1.0,
		alpha_a := 1.0, alpha_b := 1.0, u0 := 0.0, u1 := 1.0) -> void:
	if heat_b < 0.0: heat_b = heat_a
	var count := centers.size()
	if count < 2:
		return
	var prev_l := 0
	var prev_r := 0
	for i in count:
		var f := float(i) / float(count - 1)
		var u := lerpf(u0, u1, f)
		var h := lerpf(heat_a, heat_b, f)
		var a := lerpf(alpha_a, alpha_b, f)
		var c: Vector3 = centers[i]
		var r: Vector3 = rights[i]
		var w: float = widths[i]
		var n := Y
		if i < count - 1:
			n = (centers[i + 1] - c).cross(r).normalized()
		elif i > 0:
			n = (c - centers[i - 1]).cross(r).normalized()
		var il := _v(c - r * w, n, u, -1.0, h, a)
		var ir := _v(c + r * w, n, u, 1.0, h, a)
		if i > 0:
			_buf.idx.append_array(PackedInt32Array([prev_l, prev_r, ir, prev_l, ir, il]))
		prev_l = il
		prev_r = ir


## Geodesic craggy volcanic boulder / meteor with glowing magma crevices!
func _rock(center: Vector3, radii: Vector3, seed_v: float, base_heat: float,
		crack_heat: float, sub := 2) -> void:
	var phi := (1.0 + sqrt(5.0)) * 0.5
	var verts: Array[Vector3] = [
		Vector3(-1, phi, 0), Vector3(1, phi, 0), Vector3(-1, -phi, 0), Vector3(1, -phi, 0),
		Vector3(0, -1, phi), Vector3(0, 1, phi), Vector3(0, -1, -phi), Vector3(0, 1, -phi),
		Vector3(phi, 0, -1), Vector3(phi, 0, 1), Vector3(-phi, 0, -1), Vector3(-phi, 0, 1)
	]
	for i in verts.size():
		verts[i] = verts[i].normalized()
	var faces: Array[Vector3i] = [
		Vector3i(0,11,5), Vector3i(0,5,1), Vector3i(0,1,7), Vector3i(0,7,10), Vector3i(0,10,11),
		Vector3i(1,5,9), Vector3i(5,11,4), Vector3i(11,10,2), Vector3i(10,7,6), Vector3i(7,1,8),
		Vector3i(3,9,4), Vector3i(3,4,2), Vector3i(3,2,6), Vector3i(3,6,8), Vector3i(3,8,9),
		Vector3i(4,9,5), Vector3i(2,4,11), Vector3i(6,2,10), Vector3i(8,6,7), Vector3i(9,8,1)
	]
	for _s in sub:
		var cache := {}
		var next_faces: Array[Vector3i] = []
		for f: Vector3i in faces:
			var ab := _midpoint(verts, cache, f.x, f.y)
			var bc := _midpoint(verts, cache, f.y, f.z)
			var ca := _midpoint(verts, cache, f.z, f.x)
			next_faces.append(Vector3i(f.x, ab, ca))
			next_faces.append(Vector3i(f.y, bc, ab))
			next_faces.append(Vector3i(f.z, ca, bc))
			next_faces.append(Vector3i(ab, bc, ca))
		faces = next_faces
	var disp: Array[Vector3] = []
	var heats: Array[float] = []
	for p: Vector3 in verts:
		# Sharp ridged noise creates dark plates separated by glowing magma fissures!
		var w1 := sin(p.x * 4.3 + seed_v * 1.7) * cos(p.y * 3.9 - seed_v) * sin(p.z * 4.7 + seed_v * 0.6)
		var w2 := sin(p.x * 8.1 - p.z * 6.3 + seed_v * 2.3) * 0.45
		var ridge := w1 + w2
		var crack := 1.0 - clampf(absf(ridge) * 2.2, 0.0, 1.0)
		var r_scale := 0.86 + 0.24 * ridge - 0.14 * crack
		disp.append(center + Vector3(p.x * radii.x, p.y * radii.y, p.z * radii.z) * r_scale)
		heats.append(lerpf(base_heat, crack_heat, pow(crack, 1.6)))
	for f: Vector3i in faces:
		_flat_tri(disp[f.x], disp[f.y], disp[f.z], heats[f.x], heats[f.y], heats[f.z])


static func _midpoint(verts: Array[Vector3], cache: Dictionary, a: int, b: int) -> int:
	var key := Vector2i(mini(a, b), maxi(a, b))
	if cache.has(key):
		return cache[key]
	var i := verts.size()
	verts.append((verts[a] + verts[b]).normalized())
	cache[key] = i
	return i


## Jagged fractured basalt monolith bursting from the ground (earthsplitter/earthquake).
func _spike_boulder(foot: Vector3, tip: Vector3, base_r: float, sides: int, seed_v: float,
		base_heat: float, tip_heat: float) -> void:
	var axis := tip - foot
	var h := axis.length()
	if h < 0.02:
		return
	var up := axis / h
	var ref := X if absf(up.x) < 0.85 else Z
	var u := up.cross(ref).normalized()
	var w := up.cross(u).normalized()
	var rings: Array = []
	var strata := [0.0, 0.34, 0.72, 1.0]
	var scales := [1.05, 0.88, 0.44, 0.04]
	for s_i in strata.size():
		var f: float = strata[s_i]
		var r_base: float = base_r * scales[s_i]
		var ring: Array[Vector3] = []
		for j in sides:
			var ang := TAU * float(j) / float(sides) + f * 0.25 + seed_v
			var jag := 0.72 + 0.46 * absf(sin(ang * 2.5 + seed_v * 3.1 + f * 4.0))
			var dir := u * cos(ang) + w * sin(ang)
			ring.append(foot + up * (h * f) + dir * (r_base * jag))
		rings.append(ring)
	for s_i in rings.size() - 1:
		var h0 := lerpf(base_heat, tip_heat, strata[s_i])
		var h1 := lerpf(base_heat, tip_heat, strata[s_i + 1])
		for j in sides:
			var j2 := (j + 1) % sides
			_flat_tri(rings[s_i][j], rings[s_i + 1][j], rings[s_i + 1][j2], h0, h1, h1)
			_flat_tri(rings[s_i][j], rings[s_i + 1][j2], rings[s_i][j2], h0, h1, h0)


## Centered unit XZ UV[0..1] disc for ground rune sigils, scorch craters & molten coal beds.
func _uv_disc(radius: float, segs: int, y := 0.0, heat := 0.85, alpha := 1.0) -> void:
	var c := _v(Vector3(0.0, y, 0.0), Y, 0.5, 0.5, heat, alpha)
	for i in segs:
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var d0 := Vector3(sin(a0), 0.0, -cos(a0))
		var d1 := Vector3(sin(a1), 0.0, -cos(a1))
		var i0 := _v(d0 * radius + Y * y, Y, 0.5 + d0.x * 0.5, 0.5 + d0.z * 0.5, heat, alpha)
		var i1 := _v(d1 * radius + Y * y, Y, 0.5 + d1.x * 0.5, 0.5 + d1.z * 0.5, heat, alpha)
		_buf.idx.append_array(PackedInt32Array([c, i0, i1]))


## Smooth feathered perimeter ring (UV.y = -1..+1 radially across band width).
func _soft_ring(radius: float, half_w: float, segs: int, y := 0.0, heat := 0.9, alpha := 1.0) -> void:
	var prev_in := 0
	var prev_out := 0
	for i in segs + 1:
		var u := float(i) / float(segs)
		var d := _radial(u * TAU)
		var ii := _v(d * maxf(0.01, radius - half_w) + Y * y, Y, u, -1.0, heat, alpha)
		var io := _v(d * (radius + half_w) + Y * y, Y, u, 1.0, heat, alpha)
		if i > 0:
			_buf.idx.append_array(PackedInt32Array([prev_in, prev_out, io, prev_in, io, ii]))
		prev_in = ii
		prev_out = io


static func _radial(angle: float) -> Vector3:
	return Vector3(sin(angle), 0.0, -cos(angle))


## Smoothly feathered multi-vane 3D projectile slipstream tucked behind the head.
func _soft_wake(start_z: float, len_z: float, head_w: float, vanes := 4, fire := false, alpha := 0.85) -> void:
	for i in vanes:
		var base_ang := TAU * float(i) / float(vanes) + 0.35
		_use_energy(WAKE, float(i) * 1.17, E_FIRE if fire else E_WAKE)
		var centers: Array[Vector3] = []
		var rights: Array[Vector3] = []
		var widths: Array[float] = []
		var steps := 10
		for j in steps + 1:
			var u := float(j) / float(steps)
			var twist := base_ang + u * (1.8 if fire else 1.15)
			var side := X.rotated(Z, twist)
			centers.append(Z * (start_z + u * len_z) + side * (0.04 * (1.0 - u)))
			rights.append(side.cross(Z).normalized())
			widths.append(head_w * (0.55 + 0.45 * sin(u * PI * 0.72)) * (1.0 - 0.65 * u * u))
		_ribbon(centers, rights, widths, 0.95, 0.42, alpha, 0.05)


# ==============================================================================
#  PROJECTILES & WEAPONS
# ==============================================================================

func _bolt(form: String) -> void:
	match form:
		"whirling_axe":
			_axe()
		"shield_ricochet":
			_shield()
		"meteor":
			_meteor_bolt()
		"big_arrow":
			_big_arrow()
		"grapple_hook":
			_grapple(true)
		"bone_shrapnel":
			_bone_shrapnel()
		"impale":
			_impale_spear()
		"barrage":
			_barrage_bolt()
		"fan_of_knives":
			_kukri_knife()
		_:
			_throwing_star()


func _kukri_knife() -> void:
	# Bold horizontal-spinning forged steel war-kukri with wide twin crescent energy arcs!
	_use_solid(SPIN, 0.0, METAL)
	# Heavy pommel & wrapped hilt
	_lathe_z([
		Vector2(1.48, 0.12), Vector2(1.28, 0.26), Vector2(0.95, 0.18),
		Vector2(0.48, 0.21), Vector2(0.35, 0.27)
	], 8, 0.40, 0.56)
	# Swept steel crossguard
	_tube([
		Vector3(-0.82, 0.0, 0.30), Vector3(-0.28, 0.0, 0.42),
		Vector3(0.28, 0.0, 0.42), Vector3(0.82, 0.0, 0.30)
	], [0.08, 0.17, 0.17, 0.08], 6, 0.58, 0.74)
	# Broad curved beveled kukri blade loft: hilt -> swelling belly -> razor hooked tip
	var zs: Array[float] = [0.34, -0.26, -0.98, -1.68, -2.32]
	var xs: Array[float] = [0.0, -0.10, -0.02, 0.26, 0.72]
	var ws: Array[float] = [0.32, 0.56, 0.78, 0.54, 0.03]
	var ts: Array[float] = [0.16, 0.15, 0.13, 0.09, 0.02]
	var hs: Array[float] = [0.54, 0.72, 0.88, 0.96, 1.0]
	for i in zs.size() - 1:
		var c0 := Vector3(xs[i], 0.0, zs[i])
		var c1 := Vector3(xs[i + 1], 0.0, zs[i + 1])
		var spine0 := c0 + Y * ts[i]
		var spine1 := c1 + Y * ts[i + 1]
		var bot0 := c0 - Y * ts[i]
		var bot1 := c1 - Y * ts[i + 1]
		var l0 := c0 - X * ws[i]
		var l1 := c1 - X * ws[i + 1]
		var r0 := c0 + X * ws[i]
		var r1 := c1 + X * ws[i + 1]
		_flat_tri(spine0, spine1, r1, hs[i], hs[i + 1], hs[i + 1])
		_flat_tri(spine0, r1, r0, hs[i], hs[i + 1], hs[i])
		_flat_tri(spine0, l1, spine1, hs[i], hs[i + 1], hs[i + 1])
		_flat_tri(spine0, l0, l1, hs[i], hs[i], hs[i + 1])
		_flat_tri(bot0, r1, spine1, hs[i] * 0.65, hs[i + 1], hs[i + 1])
		_flat_tri(bot0, r0, r1, hs[i] * 0.65, hs[i], hs[i + 1])
		_flat_tri(bot0, bot1, l1, hs[i] * 0.65, hs[i + 1] * 0.65, hs[i + 1])
		_flat_tri(bot0, l1, l0, hs[i] * 0.65, hs[i + 1], hs[i])
	# Twin glowing sweeping steel-cyan spin crescents matching the full hit width!
	_use_energy(SPIN, 0.0, E_WAKE)
	for j in 2:
		var pts: Array[Vector3] = []
		var rts: Array[Vector3] = []
		var ws_arc: Array[float] = []
		for i in 19:
			var u := float(i) / 18.0
			var out := _radial(float(j) * PI + u * 2.85)
			pts.append(out * 1.28)
			rts.append(out)
			ws_arc.append(0.52 * sin(u * PI))
		_ribbon(pts, rts, ws_arc, 1.0, 0.62, 0.96, 0.16)
	_soft_wake(0.28, 1.0, 1.15, 4, false, 0.90)


func _throwing_star() -> void:
	_use_solid(TUMBLE, 0.0, METAL)
	_lathe_z([Vector2(-0.42, 0.04), Vector2(-0.18, 0.42), Vector2(0.18, 0.42), Vector2(0.42, 0.04)], 10, 0.62, 0.35)
	for i in 4:
		var ang := i * PI * 0.5
		var rad := X.rotated(Z, ang)
		var tan_v := rad.cross(Z)
		_bevel_blade(rad * 0.32, rad * 1.95 - tan_v * 0.72, tan_v * 0.42, 0.14, 0.84, 0.38)
	_soft_wake(0.15, 1.0, 0.58, 3, false, 0.68)


func _bone_shrapnel() -> void:
	# Jagged asymmetric cracked ivory bone splinter with glowing violet fracture.
	_use_solid(TUMBLE, 0.0, BONE)
	_rock(Z * 0.2, Vector3(0.48, 0.36, 1.35), 2.4, 0.22, 0.88, 1)
	_spike_boulder(Z * 0.6, -Z * 2.45 + X * 0.22, 0.48, 6, 1.1, 0.28, 0.82)
	_spike_boulder(Z * 0.4, Z * 1.75 - X * 0.38 + Y * 0.24, 0.36, 5, 3.2, 0.22, 0.72)
	_soft_wake(0.25, 1.0, 0.46, 3, false, 0.66)


func _impale_spear() -> void:
	# Heavy fluted steel war-lance with glowing cyan rune fuller & trailing slipstream strictly behind (+Z)!
	_use_solid(BODY, 0.0, METAL)
	_lathe_z([
		Vector2(-3.55, 0.04), Vector2(-2.2, 0.44), Vector2(-1.4, 0.62),
		Vector2(-0.8, 0.38), Vector2(0.6, 0.30), Vector2(6.2, 0.22),
		Vector2(6.9, 0.38), Vector2(7.35, 0.05)
	], 10, 0.58, 0.34)
	for i in 3:
		var ang := TAU * float(i) / 3.0
		var r := X.rotated(Z, ang)
		var tan_v := r.cross(Z)
		_bevel_blade(-Z * 3.1, -Z * 0.6 + r * 1.12, tan_v * 0.24, 0.14, 0.82, 0.58)
		_bevel_blade(Z * 4.4, Z * 6.8 + r * 0.96, tan_v * 0.18, 0.10, 0.58, 0.46)
	# Crisp open torus cyan rune collar flush on shaft.
	_use_solid(BODY, 0.0, RADIANT)
	var ic_pts: Array[Vector3] = []
	var ic_r: Array[float] = []
	for j in 14:
		var a := TAU * float(j) / 14.0
		ic_pts.append(Vector3(cos(a) * 0.32, sin(a) * 0.32, -0.82))
		ic_r.append(0.038)
	_tube(ic_pts, ic_r, 6, 0.72, 0.72, true)
	# Sleek tapered helical slipstream strictly BEHIND spear (no rear turbine!).
	_soft_wake(0.08, 1.0, 0.78, 4, false, 0.80)


func _barrage_bolt() -> void:
	_use_solid(BODY, 0.0, METAL)
	_lathe_z([
		Vector2(-3.3, 0.04), Vector2(-1.5, 0.52), Vector2(-1.0, 0.34),
		Vector2(4.4, 0.26), Vector2(5.1, 0.06)
	], 8, 0.62, 0.34)
	for i in 3:
		var r := X.rotated(Z, TAU * float(i) / 3.0)
		var tan_v := r.cross(Z)
		_bevel_blade(-Z * 3.0, -Z * 0.8 + r * 0.95, tan_v * 0.22, 0.11, 0.82, 0.6)
		_bevel_blade(Z * 2.5, Z * 4.8 + r * 0.96, tan_v * 0.18, 0.08, 0.65, 0.55)
	_soft_wake(0.05, 1.0, 0.65, 3, false, 0.78)


func _big_arrow() -> void:
	# Colossal forged ballista great-arrow: welded swept broadhead barbs, runic steel inlays & stabilizers.
	_use_solid(BODY, 0.0, METAL)
	_lathe_z([
		Vector2(1.05, 0.34), Vector2(1.48, 0.54), Vector2(1.78, 0.35),
		Vector2(3.6, 0.33), Vector2(3.85, 0.46), Vector2(4.1, 0.33),
		Vector2(6.0, 0.31), Vector2(6.35, 0.44), Vector2(6.65, 0.30),
		Vector2(8.55, 0.28), Vector2(9.05, 0.40), Vector2(9.35, 0.14)
	], 14, 0.42, 0.32)
	_lathe_z([Vector2(-1.02, 0.03), Vector2(0.45, 0.46), Vector2(1.25, 0.60), Vector2(1.65, 0.36)], 12, 0.68, 0.48)
	for i in 4:
		var ang := float(i) * PI * 0.5
		var out := X.rotated(Z, ang)
		var side := out.cross(Z).normalized()
		# Continuous broadhead wing + swept locking barb welded into the collar!
		_bevel_blade(-Z * 0.96, Z * 2.25 + out * 1.18, side * 0.26, 0.16, 0.72, 0.56)
		_bevel_blade(Z * 1.15 + out * 0.26, Z * 2.28 + out * 1.15, side * 0.18, 0.11, 0.58, 0.45)
		# Heavy sculpted rear stabilizer fletching fins!
		_bevel_blade(Z * 5.85 + out * 0.24, Z * 8.45 + out * 1.22, side * 0.20, 0.08, 0.66, 0.52)
		_bevel_blade(Z * 7.25 + out * 0.26, Z * 8.95 + out * 0.98, side * 0.14, 0.06, 0.52, 0.48)
	# Open glowing sky-blue torus rune bands seated flush on the steel shaft.
	_use_solid(BODY, 0.0, RADIANT)
	for z_pos: float in [1.48, 3.85, 6.35, 8.98]:
		var rc_pts: Array[Vector3] = []
		var rc_r: Array[float] = []
		var rad := 0.39 if z_pos < 2.0 else 0.36 if z_pos > 8.0 else 0.33
		for j in 16:
			var a := TAU * float(j) / 16.0
			rc_pts.append(Vector3(cos(a) * rad, sin(a) * rad, z_pos))
			rc_r.append(0.036)
		_tube(rc_pts, rc_r, 6, 0.65, 0.65, true)
	_soft_wake(0.18, 1.0, 1.05, 5, false, 0.76)


func _axe() -> void:
	# Heavy forged 3D double-bitted battle axe with thick beveled crescent heads & rune edge.
	_use_solid(SPIN, 0.0, METAL)
	_tube([Z * 1.25, -Z * 0.92], [0.11, 0.11], 8, 0.48, 0.62)
	_lathe_z([Vector2(-0.78, 0.17), Vector2(-0.46, 0.26), Vector2(-0.18, 0.17)], 10, 0.66, 0.78)
	_lathe_z([Vector2(1.05, 0.18), Vector2(1.30, 0.05)], 8, 0.85, 0.92)
	for s: float in [-1.0, 1.0]:
		var neck := -Z * 0.48 + X * s * 0.16
		var prev_top := Vector3.ZERO
		var prev_bot := Vector3.ZERO
		var prev_edge := Vector3.ZERO
		for i in 11:
			var u := float(i) / 10.0
			var curve_z := (u - 0.5) * 1.08
			var reach_x := s * (0.86 - 0.14 * cos(u * PI))
			var edge := -Z * 0.48 + X * reach_x + Z * curve_z
			var thick := 0.14 * (1.0 - 0.4 * absf(u - 0.5) * 2.0)
			var mid_x := s * (0.48 - 0.08 * cos(u * PI))
			var mid_z := -Z * 0.48 + Z * curve_z * 0.65
			var top_v := X * mid_x + mid_z + Y * thick
			var bot_v := X * mid_x + mid_z - Y * thick
			if i > 0:
				_flat_tri(neck + Y * 0.16, prev_top, top_v, 0.42, 0.62, 0.68)
				_flat_tri(prev_top, prev_edge, edge, 0.66, 0.98, 0.98)
				_flat_tri(prev_top, edge, top_v, 0.66, 0.98, 0.68)
				_flat_tri(neck - Y * 0.16, bot_v, prev_bot, 0.36, 0.52, 0.56)
				_flat_tri(prev_bot, edge, prev_edge, 0.56, 0.96, 0.96)
				_flat_tri(prev_bot, bot_v, edge, 0.56, 0.52, 0.96)
			prev_top = top_v
			prev_bot = bot_v
			prev_edge = edge
	# Glowing sweeping golden spin ring!
	_use_energy(SPIN, 0.0, E_WAKE)
	for j in 2:
		var pts: Array[Vector3] = []
		var rts: Array[Vector3] = []
		var ws: Array[float] = []
		for i in 19:
			var u := float(i) / 18.0
			var out := _radial(float(j) * PI + u * 2.65)
			pts.append(out * 0.95)
			rts.append(out)
			ws.append(0.32 * sin(u * PI))
		_ribbon(pts, rts, ws, 0.96, 0.45, 0.92, 0.08)
	_soft_wake(0.35, 1.0, 0.62, 3, false, 0.55)


func _shield() -> void:
	# Thick domed celestial round shield with raised riveted rim, steel ribs & radiant core.
	_use_solid(SPIN, 0.0, METAL)
	var segs := 24
	for i in segs:
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var d0 := _radial(a0)
		var d1 := _radial(a1)
		# Outer forged rim thickness + beveled lip.
		_quad(d0 * 0.88 - Y * 0.10, d1 * 0.88 - Y * 0.10, d1 * 1.02 + Y * 0.06, d0 * 1.02 + Y * 0.06, 0.55, 0.55, 0.92, 0.92)
		_quad(d0 * 1.02 + Y * 0.06, d1 * 1.02 + Y * 0.06, d1 * 1.02 - Y * 0.08, d0 * 1.02 - Y * 0.08, 0.92, 0.92, 0.48, 0.48)
		_flat_tri(d0 * 0.88 - Y * 0.10, -Y * 0.12, d1 * 0.88 - Y * 0.10, 0.35, 0.25, 0.35)
		if i % 3 == 0:
			_bevel_blade(Y * 0.26, d0 * 0.94 + Y * 0.04, d0.cross(Y) * 0.10, 0.07, 0.92, 0.5)
	_use_solid(SPIN, 0.0, RADIANT)
	# Rich sky-blue recessed celestial face & domed central boss (ribs pop clearly!).
	for i in segs:
		var d0 := _radial(TAU * float(i) / float(segs))
		var d1 := _radial(TAU * float(i + 1) / float(segs))
		_flat_tri(d0 * 0.88 + Y * 0.04, d1 * 0.88 + Y * 0.04, Y * 0.22, 0.34 + 0.12 * (i % 2), 0.34 + 0.12 * ((i + 1) % 2), 0.68)
	_use_solid(SPIN, 0.0, METAL)
	for i in 8:
		var d := _radial(TAU * float(i) / 8.0)
		_bevel_blade(Y * 0.28, d * 0.96 + Y * 0.09, d.cross(Y) * 0.10, 0.06, 0.38, 0.5)
	_tube([Y * 0.04, Y * 0.22, Y * 0.34], [0.22, 0.19, 0.05], 12, 0.44, 0.62)
	_use_energy(SPIN, 0.0, E_WAKE)
	_soft_ring(1.06, 0.26, 28, 0.04, 0.96, 0.72)
	_soft_wake(0.35, 1.0, 0.78, 3, false, 0.58)


func _meteor_bolt() -> void:
	# Craggy tumbling volcanic meteor boulder with molten cracks + roaring volumetric fireball shell!
	_use_solid(TUMBLE, 0.0, ROCK)
	_rock(Vector3.ZERO, Vector3(1.12, 1.04, 1.18), 3.7, 0.10, 0.94, 2)
	# Trailing roaring volumetric fire wake strictly BEHIND the falling meteor (start_z = 0.0!).
	_soft_wake(0.0, 1.0, 1.35, 6, true, 0.92)
	_soft_wake(0.08, 1.0, 1.85, 4, true, 0.50)


func _comet() -> void:
	# Pyromancer giant volcanic siege mortar with dark forged iron bands & roaring comet trail!
	_use_solid(COMET, 0.0, ROCK)
	_rock(Vector3.ZERO, Vector3(1.12, 1.06, 1.18), 7.1, 0.10, 0.96, 2)
	# Dark gunmetal iron reinforcing straps hugging the siege boulder (no white rings!).
	_use_solid(COMET, 0.0, METAL)
	for band_i in 2:
		var ring_pts: Array[Vector3] = []
		var ring_r: Array[float] = []
		for j in 18:
			var a := TAU * float(j) / 18.0
			var p := Vector3(cos(a) * 1.10, 0.0, sin(a) * 1.10)
			if band_i == 1:
				p = Vector3(p.x, p.z, 0.0)
			ring_pts.append(p)
			ring_r.append(0.068)
		_tube(ring_pts, ring_r, 6, 0.05, 0.11, true)
	# Roaring inner fire wake curving smoothly back along the parabola.
	for i in 5:
		var phase := float(i) * 1.2566
		_use_energy(COMET, phase, E_FIRE)
		var pts: Array[Vector3] = []
		var rts: Array[Vector3] = []
		var ws: Array[float] = []
		for j in 19:
			var u := float(j) / 18.0
			var side := X.rotated(Z, phase + u * 2.2)
			pts.append(side * (0.36 * (1.0 - u)))
			rts.append(side.cross(Z).normalized())
			ws.append(1.28 * (1.0 - u * 0.42))
		_ribbon(pts, rts, ws, 0.98, 0.42, 0.95, 0.04)
	# Outer longer curling smoke-fire ribbon wake.
	for i in 4:
		var phase := float(i) * 1.5708 + 0.6
		_use_energy(COMET, phase, E_WAKE)
		var pts: Array[Vector3] = []
		var rts: Array[Vector3] = []
		var ws: Array[float] = []
		for j in 19:
			var u := float(j) / 18.0
			var side := X.rotated(Z, phase - u * 1.9)
			pts.append(side * (0.55 + u * 0.45))
			rts.append(side.cross(Z).normalized())
			ws.append(0.95 + u * 0.55)
		_ribbon(pts, rts, ws, 0.68, 0.16, 0.56, 0.0)


func _grapple(flying: bool) -> void:
	# Chunky forged 3D interlocking torus-oval chain links (alternating orthogonal planes!).
	for i in 100:
		var rot := PI * (0.25 + 0.5 * float(i % 2))
		var side := X.rotated(Z, rot)
		var pts: Array[Vector3] = []
		var rads: Array[float] = []
		for j in 12:
			var a := TAU * float(j) / 12.0
			pts.append(side * (1.78 * cos(a)) + Z * (4.65 * sin(a)))
			rads.append(0.68)
		_use_solid(REEL if flying else CHAIN, 4.0 + float(i) * 8.0, METAL)
		_tube(pts, rads, 6, 0.48, 0.88, true, true)
	# Subtle luminous cyan energy core filament running down the hollow center of the chain.
	_use_energy(REEL if flying else CHAIN, 0.0, E_WAKE)
	var line_p: Array[Vector3] = [Vector3.ZERO, -Z]
	var line_r: Array[Vector3] = [X, X]
	_ribbon(line_p, line_r, [0.42, 0.42], 0.92, 0.92, 0.52, 0.52)
	# Heavy forged 3-talon grappling anchor claw! Zero disconnected shards!
	_use_solid(BODY if flying else LATCH, 0.0, METAL)
	_lathe_z([
		Vector2(-1.45, 0.08), Vector2(-0.65, 0.88), Vector2(0.45, 1.02),
		Vector2(1.95, 0.72), Vector2(2.65, 0.88), Vector2(3.05, 0.35)
	], 12, 0.94, 0.55)
	# Glowing lock collar ring.
	_use_solid(BODY if flying else LATCH, 0.0, RADIANT)
	_lathe_z([Vector2(0.18, 0.98), Vector2(0.55, 1.16), Vector2(0.92, 0.98)], 12, 0.98, 0.96)
	# Three thick curved barbed anchor flukes welded cleanly into the shank!
	_use_solid(BODY if flying else LATCH, 0.0, METAL)
	for i in 3:
		var ang := float(i) * TAU / 3.0
		var out := X.rotated(Z, ang)
		var fluke_pts: Array[Vector3] = [
			-Z * 0.45 + out * 0.35,
			Z * 0.25 + out * 1.48,
			Z * 1.25 + out * 1.88,
			Z * 2.15 + out * 1.32,
			Z * 2.45 + out * 0.78,
		]
		var fluke_r := [0.46, 0.44, 0.38, 0.26, 0.06]
		_tube(fluke_pts, fluke_r, 6, 0.62, 0.98)
		# Barb spur curving back off tip.
		_bevel_blade(fluke_pts[2], fluke_pts[3] - out * 0.48, out.cross(Z) * 0.26, 0.14, 0.96, 0.4)


func _cut(form: String) -> void:
	# Multi-layered sculpted 3D crescent slash arc with razor leading edge + swirling volumetric smear.
	var full := form == "whirl"
	var hot := form == "sear"
	for wing in (2 if full else 1):
		var yaw := float(wing) * PI
		# Thick sculpted metallic/energy bevel blade arc along the sweep.
		_use_solid(WHIRL if full else CUT, yaw, RADIANT if hot else METAL)
		var steps := 24
		var arc_pts: Array[Vector3] = []
		var arc_r: Array[float] = []
		for i in steps + 1:
			var u := float(i) / float(steps)
			var ang := (u - 0.5) * 2.78
			var dir := _radial(ang)
			var h_wave := 0.08 * sin(u * TAU)
			arc_pts.append(dir * 1.03 + Y * h_wave)
			arc_r.append(maxf(0.008, 0.032 * sin(u * PI)))
		_tube(arc_pts, arc_r, 8, 0.62, 0.50, false, true)
		# Layered broad volumetric trailing slash sheets!
		for layer in 3:
			_use_energy(WHIRL if full else CUT, yaw + float(layer) * 0.6, E_FIRE if hot else E_WAKE)
			var cs: Array[Vector3] = []
			var rs: Array[Vector3] = []
			var ws: Array[float] = []
			for i in steps + 1:
				var u := float(i) / float(steps)
				var dir := _radial((u - 0.5) * 2.78 + float(layer) * 0.05)
				var taper := maxf(0.02, sin(u * PI))
				cs.append(dir * (0.94 - float(layer) * 0.13) + Y * (float(layer - 1) * 0.065 + 0.08 * sin(u * TAU)))
				rs.append((dir + Y * (0.28 * float(layer - 1))).normalized())
				ws.append((0.18 + float(layer) * 0.11) * taper)
			_ribbon(cs, rs, ws, 1.0 - float(layer) * 0.18, 0.55 - float(layer) * 0.12, 0.94 - float(layer) * 0.22, 0.12)
	# Bladestorm gets actual orbiting forged 3D curved steel swords slashing around the caster!
	if full:
		_use_solid(ORBIT_BLADE, 0.0, METAL)
		for b in 3:
			var ang := TAU * float(b) / 3.0
			var dir := _radial(ang)
			var tan_v := dir.cross(Y).normalized()
			var hilt := dir * 0.62 - tan_v * 0.22
			var tip := dir * 1.18 + tan_v * 0.62
			_bevel_blade(hilt, tip, dir * 0.11 + Y * 0.05, 0.045, 0.96, 0.35)
			_use_solid(ORBIT_BLADE, ang, METAL)


func _burst(form: String) -> void:
	# 3D explosive solid debris shards (rocks for shatter/stone, steel sparks for spark, fiery embers for flare).
	var mat := ROCK if form == "shatter" else METAL
	_use_solid(BURST, 0.0, mat)
	var shards := 14 if form == "shatter" else 10
	for i in shards:
		var ang := float(i) * 2.39996
		var side := X.rotated(Z, ang)
		var dir := (side + Y * (0.35 + 0.45 * absf(sin(float(i) * 1.9))) - Z * (0.25 + 0.5 * absf(cos(float(i) * 2.7)))).normalized()
		var base_p := dir * 0.18
		var tip_p := dir * (0.72 + 0.34 * absf(cos(float(i) * 3.1)))
		_use_solid(BURST, float(i) * 0.17, BONE if (form == "shatter" and i % 2 == 0) else mat)
		_bevel_blade(base_p, tip_p, side.cross(dir).normalized() * (0.11 if form == "shatter" else 0.048), 0.06, 0.92, 0.38)
	# Volumetric radial flame/energy flare streaks!
	for i in 12:
		var ang := float(i) * 2.39996 + 0.3
		var side := X.rotated(Z, ang)
		var ray := (side - Z * (0.32 + 0.5 * absf(sin(float(i) * 4.1)))).normalized()
		var length := 0.55 + 0.48 * absf(cos(float(i) * 3.7))
		_use_energy(BURST, float(i) * 0.21, E_FIRE if form == "flare" else E_WAKE)
		_ribbon([ray * 0.06, ray * length * 0.48, ray * length],
			[side.cross(ray).normalized(), side.cross(ray).normalized(), side.cross(ray).normalized()],
			[0.14 if form == "flare" else 0.07, 0.22 if form == "flare" else 0.10, 0.02],
			1.0, 0.45, 0.96, 0.0)


func _thread() -> void:
	# Vivid braided 3D necrotic siphon tendrils flowing life & stamina back to the caster!
	for strand in 5:
		var phase := float(strand) * TAU / 5.0
		_use_energy(THREAD, phase, E_MIST if strand >= 3 else E_WAKE)
		var pts: Array[Vector3] = []
		var rts: Array[Vector3] = []
		var ws: Array[float] = []
		var steps := 24
		for j in steps + 1:
			var u := float(j) / float(steps)
			var ang := 7.2 * u + phase
			var rad := sin(u * PI) * (0.68 + 0.24 * sin(float(strand) * 2.9 + u * 7.2))
			var side := X.rotated(Z, ang)
			pts.append(side * rad - Z * u)
			rts.append(side.cross(Z).normalized())
			ws.append((0.26 if strand == 0 else 0.18) * (0.44 + 0.56 * sin(u * PI)))
		_ribbon(pts, rts, ws, 0.72, 0.42, 0.92, 0.74)
		if strand < 3:
			_use_solid(THREAD, phase, RADIANT)
			var t_pts: Array[Vector3] = []
			var t_r: Array[float] = []
			for j in 17:
				var u := float(j) / 16.0
				var ang := 7.2 * u + phase
				var side := X.rotated(Z, ang)
				t_pts.append(side * (sin(u * PI) * 0.52) - Z * u)
				t_r.append(0.09 * (0.38 + 0.62 * sin(u * PI)))
			_tube(t_pts, t_r, 6, 0.68, 0.48, false, true)
