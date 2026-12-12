extends RefCounted
## Visuals only: the square keeps the service roots, nameplates, light and fire FX.

const Kit = preload("res://scripts/world/village_kit.gd")
const Geo = preload("res://scripts/geo.gd")
const WAY_SKIN = preload("res://scripts/world/shaders/town_waygate.gdshader")
const PortalSeal = preload("res://scripts/roguelite/portal_seal.gd")
const SPRAY = preload("res://scripts/world/shaders/town_spray.gdshader")

# Original Hearthstead sign cuts; source is this script (LICENSE.md §2).
# All the coloured cuts, nailheads, plank edges and motifs use one paint,
# including the timber returns. No transparent cards, fonts, or sign textures.
enum Mark { HERBALIST, DRAUGHT, HELM, SCALES }
static var _paint: StandardMaterial3D

class Board:
	var pen := SurfaceTool.new()
	var frame: Transform3D
	var width: float
	var depth := 0.0

	func _init():
		pen.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Coordinates on a signwriter's 100 x 72 grid; +Z is the painted face.
	func cut(rgb: String, path: PackedFloat32Array) -> void:
		var points := PackedVector2Array()
		for i in range(0, path.size(), 2):
			points.append(Vector2(path[i], path[i+1]))
		var indices := Geometry2D.triangulate_polygon(points)
		pen.set_color(Color(rgb))
		pen.set_normal(frame.basis.z.normalized())
		for i in range(0, indices.size(), 3):
			# The drawing grid has its origin at top left. Godot culls the
			# counterclockwise face; restore screen-clockwise triangulation.
			for j in 3:
				var p := points[indices[i+j]]
				pen.add_vertex(frame * Vector3((p.x-50.0)*width*0.01, (36.0-p.y)*width*0.01, depth))
		depth += 0.0018

	func stock(path: PackedFloat32Array, thickness: float) -> void:
		cut("534433", path)
		# Close the sawn back too: the little counter signs can be seen from
		# behind. A fan suffices for this convex blank (the motifs can be concave).
		var tail := Vector3(0,0,-thickness)
		pen.set_normal(-frame.basis.z.normalized())
		for i in range(2, path.size()-2, 2):
			for k: int in [0, i+2, i]:
				pen.add_vertex(frame * (Vector3((path[k]-50.0)*width*0.01, (36.0-path[k+1])*width*0.01, 0)+tail))
		pen.set_color(Color("5d503e"))
		for i in range(0, path.size(), 2):
			var j := (i+2) % path.size()
			var a := Vector3((path[i]-50.0)*width*0.01, (36.0-path[i+1])*width*0.01, 0)
			var b := Vector3((path[j]-50.0)*width*0.01, (36.0-path[j+1])*width*0.01, 0)
			var back := Vector3.FORWARD * thickness
			pen.set_normal((frame.basis * (b-a).cross(back)).normalized())
			for p: Vector3 in [a, a+back, b+back, a, b+back, b]:
				pen.add_vertex(frame * p)

	func sign(at: Transform3D, size: float, mark: int, thickness: float = 0.055) -> void:
		frame = at
		width = size
		depth = 0.0
		var field: String = ["45614e", "834e3d", "425c68", "586562"][mark]
		stock([0,8, 13,2, 87,1, 100,9, 98,57, 87,64, 50,72, 11,64, 1,56], thickness)
		cut("b39968", [2,8, 14,4, 86,3, 98,10, 96,54, 85,61, 50,69, 13,61, 3,55])
		cut(field, [5,10, 15,6, 84,5, 95,11, 93,53, 82,59, 50,66, 16,59, 6,53])
		# Short brush tracks and the two pegs remain legible close to a board;
		# the ivory silhouette in the middle is what survives a walk across town.
		for x: float in [11.0, 89.0]:
			cut("423e33", [x-2,12, x+1,11, x+2,14, x,16, x-2,15])
			cut("d2baa0", [x-1,12, x+1,12, x,13])
		cut("c2a56e", [11,47, 25,50, 14,49])
		cut("b19a71", [78,49, 90,45, 85,48])
		match mark:
			Mark.HERBALIST:
				# A sage sprig, broad opposing leaves and a pale cut stem.
				cut("d7bd83", [37,56, 44,44, 55,28, 64,17, 54,34, 40,56])
				cut("eee0b1", [47,44, 31,40, 24,28, 38,30, 45,35])
				cut("ccb782", [48,42, 56,33, 74,31, 67,41, 57,45])
				cut("e4d5a1", [53,33, 41,27, 38,16, 48,20, 54,26])
				cut("f2dfac", [55,30, 58,18, 70,11, 66,23])
				cut("81906d", [30,32, 43,39, 37,37])
			Mark.DRAUGHT:
				cut("e6d8b1", [40,15, 59,15, 59,21, 55,22, 57,30, 68,40, 70,48, 64,55, 37,55, 30,49, 32,40, 44,29, 45,22, 40,21])
				cut("af6751", [35,40, 47,38, 64,40, 66,47, 61,52, 39,52, 34,48])
				cut("f4e3ad", [39,38, 47,31, 44,38, 38,45])
				cut("bca075", [43,11, 57,10, 56,15, 44,15])
			Mark.HELM:
				cut("e2ce9d", [28,34, 31,24, 39,17, 48,14, 49,10, 55,11, 54,15, 62,18, 70,27, 72,36, 68,52, 60,58, 60,42, 54,43, 52,55, 48,58, 46,43, 39,41, 37,55, 31,51])
				cut("f9e4b3", [31,32, 38,22, 48,17, 46,26, 43,31])
				cut("80908b", [54,18, 62,22, 68,32, 55,30])
				cut("41515a", [31,35, 46,34, 46,39, 34,38])
				cut("41515a", [55,35, 69,34, 66,38, 54,39])
			Mark.SCALES:
				cut("e8d29f", [47,48, 48,24, 24,27, 22,23, 47,19, 49,13, 52,15, 53,19, 78,22, 76,26, 52,24, 53,48, 63,53, 63,55, 37,55, 37,53])
				for x: float in [27.0,73.0]:
					cut("d4b37a", [x,24, x+2,24, x+10,39, x+7,39])
					cut("d4b37a", [x,24, x+2,24, x-7,39, x-9,39])
					cut("f1deb0", [x-12,38, x+12,38, x+8,44, x,47, x-8,44])


static func _mount(board: Board, batch: Kit.Merged) -> void:
	if _paint == null:
		_paint = Geo.material(Color.WHITE, 0.0, 0.91)
		_paint.vertex_color_use_as_albedo = true
		_paint.vertex_color_is_srgb = true
	batch.add(board.pen.commit(), Transform3D.IDENTITY, _paint)


## Existing bundles on the doorway carry the panels. The houses have a common
## rim but each house can be picked out without reading across the square.
static func gable_marks(town: Node3D) -> void:
	var board := Board.new()
	var signs := {"OrlaStore": Mark.HERBALIST, "BrannSmithy": Mark.DRAUGHT,
		"VeyArmoury": Mark.HELM, "QuartermasterHall": Mark.DRAUGHT}
	for hall_name: String in signs:
		var hall := town.get_node(NodePath(hall_name)) as Node3D
		var face := Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 3.20, -3.44))
		board.sign(hall.transform * face, 1.88, signs[hall_name], 0.32)
	# Smaller seals cover the actual trading trestles, below their goods and
	# well below the faces of the keepers. No new signposts in the paths.
	var stalls := {"VendorOrla": Mark.HERBALIST, "VendorBrann": Mark.DRAUGHT, "VendorVey": Mark.SCALES}
	for stall_name: String in stalls:
		var stall := town.get_node(NodePath(stall_name)) as Node3D
		board.sign(stall.transform.translated_local(Vector3(0,0.66,0.48)), 0.96, stalls[stall_name])
	var m := Kit.Merged.new()
	_mount(board, m)
	m.commit(town, "GablePaint", false)


static func trade_mark(batch: Kit.Merged, at: Vector3, width: float, mark: int) -> void:
	var board := Board.new()
	board.sign(Transform3D(Basis.IDENTITY, at), width, mark)
	_mount(board, batch)
	# Two short outriggers nail the stock to the awning's front rail. They
	# share its timber surface and do not put a post on either approach.
	var timber: Material = Kit.materials()["timber"]
	for x: float in [-0.32,0.32]:
		var nail := at + Vector3(x*width,width*0.24,-0.035)
		Kit.add_beam(batch,nail+Vector3(0,0.10,-0.48),nail,0.036,timber,6)

# Inner and outer cut lines up the right jamb to the crown. The shoulder kicks
# out like a buttress before the voussoirs turn inward over the passage.
const INNER := [Vector2(1.76, 0.00), Vector2(1.77, 0.60), Vector2(1.80, 1.93),
	Vector2(1.72, 2.74), Vector2(1.41, 3.42), Vector2(0.82, 3.94), Vector2(0.23, 4.18)]
const OUTER := [Vector2(2.50, -0.04), Vector2(2.42, 0.58), Vector2(2.30, 2.03),
	Vector2(2.47, 3.03), Vector2(2.03, 3.87), Vector2(1.14, 4.52), Vector2(0.39, 4.79)]
const DEPTH := [0.51, 0.40, 0.37, 0.44, 0.39, 0.36]


## Chisel a convex outline in the XY plane, with a broad sloping facet at
## each edge. The same cut works for the stone joints, inlay and edged steel.
## Write directly to material buckets rather than making one node per stone.
class Relief:
	var surfaces: Dictionary = {}

	func piece(material: Material, outline: PackedVector2Array, z: float, deep: float,
			bevel: float = 0.12) -> void:
		var st: SurfaceTool = surfaces.get(material)
		if st == null:
			st = SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			surfaces[material] = st
		var centre := Vector2.ZERO
		for point in outline:
			centre += point
		centre /= float(outline.size())
		var interior := Vector3(centre.x, centre.y, z)
		for i in outline.size():
			var a := outline[i]
			var b := outline[(i+1) % outline.size()]
			var fa := a.lerp(centre, bevel)
			var fb := b.lerp(centre, bevel)
			var waist_a := Vector3(a.x, a.y, z)
			var waist_b := Vector3(b.x, b.y, z)
			for side: float in [-1.0, 1.0]:
				var rise := Vector3.BACK * deep * side
				var lip_a := waist_a + rise * 0.68
				var lip_b := waist_b + rise * 0.68
				var face_a := Vector3(fa.x, fa.y, z) + rise
				var face_b := Vector3(fb.x, fb.y, z) + rise
				_tri(st, interior, interior + rise, face_a, face_b)
				_tri(st, interior, lip_a, face_a, face_b)
				_tri(st, interior, lip_a, face_b, lip_b)
			_tri(st, interior, waist_a + Vector3.BACK*deep*0.68, waist_a - Vector3.BACK*deep*0.68, waist_b - Vector3.BACK*deep*0.68)
			_tri(st, interior, waist_a + Vector3.BACK*deep*0.68, waist_b - Vector3.BACK*deep*0.68, waist_b + Vector3.BACK*deep*0.68)

	func _tri(st: SurfaceTool, interior: Vector3, a: Vector3, b: Vector3, c: Vector3) -> void:
		var normal := (b-a).cross(c-a).normalized()
		var swap := normal.dot(a-interior) > 0.0
		if not swap:
			normal = -normal
		for v: Vector3 in [a, c if swap else b, b if swap else c]:
			st.set_normal(normal)
			st.add_vertex(v)

	func commit(host: Node3D, label: String) -> void:
		var batch := Kit.Merged.new()
		batch.surfaces = surfaces
		batch.commit(host, label)


static func waygate(portal: Node3D) -> void:
	var sculpt := Relief.new()
	var granite := TextureLibrary.boulder_material(Color("4f8895"))
	var light_cut := TextureLibrary.boulder_material(Color("ffe4bd"))
	var bronze := Geo.material(Color("efac4c"), 0.62, 0.29)
	var enamel := Geo.material(Color("11a7ac"), 0.23, 0.19)
	enamel.emission_enabled = true
	enamel.emission = Color("12e8df")
	enamel.emission_energy_multiplier = 0.77
	for hand: float in [-1.0, 1.0]:
		var mirror := Vector2(hand, 1.0)
		for i in INNER.size()-1:
			var a: Vector2 = INNER[i] * mirror
			var b: Vector2 = OUTER[i] * mirror
			var c: Vector2 = OUTER[i+1] * mirror
			var d: Vector2 = INNER[i+1] * mirror
			var mid := (a+b+c+d)*0.25
			var z: float = DEPTH[i] + (0.012 * hand if i % 2 else 0.0)
			# A clipped heel and a break on the outside shoulder of each cut.
			var outline := PackedVector2Array([a, b.lerp(a, 0.14), b.lerp(c, 0.12), c, d])
			for j in outline.size():
				outline[j] = outline[j].lerp(mid, 0.014)
			sculpt.piece(light_cut if i == 0 or i == 3 else granite, outline, 0.0, z, 0.15)
			# Brass feather cuts on both faces follow the turn of the arch; no
			# writing to read and no ornament hanging into the doorway.
			var axis := ((c+d-a-b)*0.5).normalized()
			var across := ((b+c-a-d)*0.5).normalized()
			var h := minf((c+d-a-b).length()*0.18, 0.37)
			for face: float in [-1.0, 1.0]:
				# Brass lining follows each block's cut and depth, not a
				# floating ring. Keep a notch at the mortar bed.
				var foot := a.lerp(d, 0.037)
				var head := d.lerp(a, 0.037)
				sculpt.piece(bronze, [foot + across*0.035, foot + across*0.095,
					head + across*0.095, head + across*0.035], face*(z+0.006), 0.025, 0.06)
				var tip := mid + axis*h
				var heel := mid - axis*h
				var shoulder := mid - across*0.14
				sculpt.piece(bronze, [tip, mid + across*0.064, heel, shoulder], face*(z+0.012), 0.018)
				sculpt.piece(enamel, [tip.lerp(mid,0.24), mid, heel.lerp(mid,0.26), shoulder.lerp(mid,0.48)], face*(z+0.032), 0.008)
		# A swept kingfisher wing breaks the heavy outline of each shoulder.
		# The three vanes rise away from the gap and the start prompt.
		for index in 3:
			var root := Vector2(1.48 + 0.27*index, 3.93 - 0.39*index) * mirror
			var tip := Vector2(2.51 + 0.19*index, 4.85 - 0.54*index) * mirror
			var angle := (tip - root).normalized()
			var rib := Vector2(-angle.y*hand, absf(angle.x))
			var vane := [root - rib*0.16, root + rib*0.14, root.lerp(tip,0.54) + rib*0.14,
				tip, root.lerp(tip,0.49) - rib*0.18]
			sculpt.piece(bronze, vane, 0.0, 0.20)
			sculpt.piece(granite, [root + angle*0.10, root.lerp(tip,0.53) + rib*0.085,
				root.lerp(tip,0.84), root.lerp(tip,0.49) - rib*0.10], 0.0, 0.224)
	# A proud wedge locks the two halves. Its eye and the long descending
	# needle form a single landmark when the little stones are too far to read.
	sculpt.piece(light_cut, [Vector2(-0.39,4.79), Vector2(0.0,5.06), Vector2(0.39,4.79),
		Vector2(0.23,4.17), Vector2(0.0,4.01), Vector2(-0.23,4.17)], 0.0, 0.54)
	for face: float in [-1.0, 1.0]:
		sculpt.piece(bronze, [Vector2(0,4.96), Vector2(0.25,4.66), Vector2(0,4.12), Vector2(-0.25,4.66)], face*0.555, 0.035)
		sculpt.piece(enamel, [Vector2(0,4.86), Vector2(0.135,4.65), Vector2(0,4.38), Vector2(-0.135,4.65)], face*0.598, 0.035, 0.72)
	sculpt.commit(portal, "CarvedWaystones")
	_add_threshold(portal)
	PortalSeal.new().mount(portal, "Compass", "expedition", Vector3(0.0, 1.92, -0.5), 1.34, Color("52e5ff"))
	_add_spray(portal)


static func _add_spray(portal: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4407
	var points := SurfaceTool.new()
	points.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 54:
		var side := 1.0 if i % 2 else -1.0
		var root := Vector3(side * rng.randf_range(1.12, 2.57), rng.randf_range(-0.35, 0.48), rng.randf_range(0.44, 1.16))
		points.set_color(Color("ffb449") if i % 3 == 0 else Color("78fafa"))
		points.set_uv2(Vector2(rng.randf(), rng.randf()))
		for uv: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.ZERO, Vector2.ONE, Vector2.DOWN]:
			points.set_uv(uv)
			points.add_vertex(root)
	var paint := ShaderMaterial.new()
	paint.shader = SPRAY
	var sparks := Geo.mesh_node(portal, points.commit(), paint)
	sparks.name = "WaygateSpray"
	sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sparks.custom_aabb = AABB(Vector3(-3.0, -0.5, -0.1), Vector3(6.0, 5.2, 1.8))


static func _add_threshold(portal: Node3D) -> void:
	var rim := PackedVector2Array(INNER)
	rim.append(Vector2(0.0, 4.12))
	for i in range(INNER.size()-1, -1, -1):
		rim.append(INNER[i] * Vector2(-1.0, 1.0))
	# Closing the sill in shorter sections gives it the same continuous bow
	# as the upper cut. The centre recedes half a metre behind the jambs.
	rim.append(Vector2(-0.82, 0.06))
	rim.append(Vector2(0.0, 0.08))
	rim.append(Vector2(0.82, 0.06))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var focus := Vector2(0.0, 1.92)
	var loops := 7
	_threshold_vertex(st, focus, 0.0)
	for ring in range(1, loops+1):
		var r := float(ring)/float(loops)
		for point in rim:
			_threshold_vertex(st, focus.lerp(point, r), r)
		var first := 1 + (ring-1)*rim.size()
		for i in rim.size():
			var j := (i+1) % rim.size()
			var prev := 0 if ring == 1 else first+i-rim.size()
			for v: int in [prev, first+j, first+i]:
				st.add_index(v)
			if ring > 1:
				for v: int in [prev, first+j-rim.size(), first+j]:
					st.add_index(v)
	var skin := ShaderMaterial.new()
	skin.shader = WAY_SKIN
	skin.set_shader_parameter("tempest", preload("res://assets/props/gates/portal_tempest.png"))
	skin.set_shader_parameter("vision", preload("res://assets/world/briar_vision.png"))
	skin.set_shader_parameter("brush_grain", preload("res://assets/world/textures/terrain_noise.png"))
	var node := Geo.mesh_node(portal, st.commit(), skin)
	node.name = "BeyondTheSill"
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func _threshold_vertex(st: SurfaceTool, point: Vector2, radius: float) -> void:
	st.set_normal(Vector3.BACK)
	st.set_uv(Vector2(0.5 + point.x/3.65, point.y/4.20))
	st.set_uv2(Vector2(radius, 0.0))
	st.add_vertex(Vector3(point.x, point.y, -0.58*(1.0-radius*radius)))


static func hearth(fire: Node3D) -> void:
	var m := Kit.Structure.new()
	var mats := Kit.materials()
	# The dark hollow is made of spent fuel, not a disc pasted over the paving.
	# Pairs of snapped billets cross in two courses under the kettle.
	for i in 6:
		var angle := 0.4 + (1.45 if i >= 3 else 0.0)
		var along := Vector3(cos(angle), 0, sin(angle))
		var base := Vector3(-along.z, 0, along.x) * (float(i%3)-1.0)*0.27
		base.y = 0.19 + (0.17 if i >= 3 else 0.0)
		var a := base - along*(0.61 + 0.065*(i%2))
		var b := base + along*(0.53 + 0.08*(i%3))
		Kit.add_beam(m, a, b, 0.135, mats["char"], 7, 0.105)
		Kit.add_beam(m, a-along*0.11, a, 0.115, mats["bark"], 7, 0.137)
		# A fissure confined to the top of a billet, not a whole glowing log.
		var crack := Vector3.UP * 0.113
		Kit.add_beam(m, a.lerp(b,0.25)+crack, a.lerp(b,0.74)+crack, 0.021, mats["ember"], 4, 0.007)
	Kit.cauldron(m, mats, Vector3(0.10, 0.09, -0.11), 0.64, 1.15)
	Kit.add_ring(m, Vector3(0.10, 1.48, -0.11), 0.38, 0.39, 0.421, mats["iron"], PI*0.5, 16, 4)
	m.commit(fire, "CookingHearth")
