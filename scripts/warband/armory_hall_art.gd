extends RefCounted
## Vey's guildhall, entered directly from the square through its +Z gable.
## The flags, approach lights and world solids are permanent architecture;
## nothing here depends on whether the gallery has put out its stock.

const Kit = preload("res://scripts/world/village_kit.gd")
const Surfaces = preload("res://scripts/world/texture_library.gd")
const Geo = preload("res://scripts/geo.gd")
const LETTER := preload("res://assets/ui/fonts/IMFellEnglish-Regular.ttf")
const STANDARD := preload("res://assets/world/textures/armory_kingfisher.svg")
const ENTRY_HALF_WIDTH := 3.30
const ENTRY_HEIGHT := 4.60
const SIDES: Array[float] = [-1.0, 1.0]
const EAVE := 5.85
const RIDGE := 10.65
const PAVING_LIFT := 0.035 # town lifts the visible flags above the terrain
static var _paints: Dictionary = {}
static var _cloth_mesh: ArrayMesh
static var _window_mesh: ArrayMesh


static func _palette() -> Dictionary:
	if not _paints.is_empty():
		return _paints
	var glass := Geo.material(Color("ffd695"), 0.08, 0.49)
	glass.emission_enabled = true
	glass.emission = Color("ffae57")
	glass.emission_energy_multiplier = 1.15
	var pane := Geo.material(Color("a4c4ba"), 0.03, 0.58)
	pane.emission_enabled = true
	pane.emission = Color("8cb6b1")
	pane.emission_energy_multiplier = 0.42
	var cloth := StandardMaterial3D.new()
	cloth.albedo_texture = STANDARD
	cloth.roughness = 0.95
	cloth.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_paints = {
		"ashlar": Surfaces.building_material("stone", Color("fff1d2")),
		"cut": Surfaces.boulder_material(Color("fff0cd")),
		"pave": Surfaces.paving_material(Color("dddfcb")),
		"oak": Surfaces.building_material("timber", Color("d0a176")),
		"plank": Surfaces.building_material("wood", Color("edca94")),
		"shingle": Surfaces.building_material("roof", Color("74c4c6")),
		"iron": Geo.material(Color("3c4447"), 0.55, 0.65),
		"brass": Geo.material(Color("cfa766"), 0.48, 0.53),
		"ivory": Geo.material(Color("ffe6af"), 0.14, 0.59),
		"blue": Geo.material(Color("115467"), 0.09, 0.62),
		"glass": glass, "pane": pane, "cloth": cloth,
	}
	return _paints


## Convex cut stock with an eased lip. The section is given in the joiner's XY
## drawing plane. Emit directly into the VillageKit material buckets, so even
## the dozens of individually cut stones don't make dozens of draw calls.
class Joinery extends Kit.Merged:
	# Kit appends indexed primitive meshes. Keep hand-drawn triangles together
	# until indexed: an unindexed run mixed into an indexed bucket is invisible.
	var blanks: Dictionary = {}
	var windows: Array[Transform3D] = []

	func build_mesh() -> ArrayMesh:
		for mat: Material in blanks:
			var pen: SurfaceTool = blanks[mat]
			pen.index()
			var saved := group
			group = Transform3D.IDENTITY # the carver already placed every vertex
			add(pen.commit(), Transform3D.IDENTITY, mat)
			group = saved
		blanks.clear()
		return super.build_mesh()

	func tri(mat: Material, a: Vector3, b: Vector3, c: Vector3, out: Vector3) -> void:
		var st: SurfaceTool = blanks.get(mat)
		if st == null:
			st = SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			blanks[mat] = st
		var n := (b-a).cross(c-a).normalized()
		var reverse := n.dot(out) > 0.0 # clockwise front faces in Godot
		if not reverse:
			n = -n
		var normal := (group.basis * n).normalized()
		var reference := Vector3.UP if absf(normal.y) < 0.85 else Vector3.BACK
		var tangent := normal.cross(reference).normalized()
		var bitangent := normal.cross(tangent)
		for v: Vector3 in [a, c if reverse else b, b if reverse else c]:
			var pt := group * v
			st.set_normal(normal)
			st.set_tangent(Plane(tangent, 1.0))
			st.set_uv(Vector2(pt.dot(tangent), pt.dot(bitangent)))
			st.add_vertex(pt)

	func cut(mat: Material, outline: PackedVector2Array, z: float, depth: float, lip: float) -> void:
		var mid := Vector2.ZERO
		for p in outline:
			mid += p
		mid /= float(outline.size())
		var centre := Vector3(mid.x, mid.y, z - depth * 0.5)
		var back := Vector3.FORWARD * depth
		var inset := minf(depth * 0.27, 0.045)
		for i in outline.size():
			var p := outline[i]
			var q := outline[(i+1) % outline.size()]
			var a := Vector3(p.x, p.y, z - inset)
			var b := Vector3(q.x, q.y, z - inset)
			var end_a := p.lerp(mid, lip)
			var end_b := q.lerp(mid, lip)
			var f := Vector3(end_a.x, end_a.y, z)
			var g := Vector3(end_b.x, end_b.y, z)
			var front := Vector3(mid.x, mid.y, z)
			var side := (a+b)*0.5 - centre
			side.z = 0.0
			tri(mat, front, f, g, Vector3.BACK)
			tri(mat, f, g, b, side + Vector3.BACK)
			tri(mat, f, b, a, side + Vector3.BACK)
			var tail := back + Vector3.BACK*inset
			tri(mat, a, b, b+tail, side)
			tri(mat, a, b+tail, a+tail, side)
			tri(mat, front+back, a+tail, b+tail, Vector3.FORWARD)


static func _box(m: Joinery, mat: Material, at: Vector3, size: Vector3) -> void:
	Kit.add_box(m, size, at, mat)


## Sawn rectangular stock, with its long grain on the Y axis of its frame.
static func _rail(m: Joinery, mat: Material, a: Vector3, b: Vector3, w: float, d: float) -> void:
	var v := b-a
	var y := v.normalized()
	var hint := Vector3.BACK if absf(y.z) < 0.85 else Vector3.RIGHT
	var x := y.cross(hint).normalized()
	var frame := m.push(Transform3D(Basis(x, y, x.cross(y)), (a+b)*0.5))
	_box(m, mat, Vector3.ZERO, Vector3(w, v.length(), d))
	m.group = frame


static func _type(m: Joinery, mat: Material, words: String, at: Vector3, width: float, height: float) -> void:
	var letters := TextMesh.new()
	letters.font = LETTER
	letters.text = words
	letters.font_size = 72
	letters.depth = 0.012
	var bounds := letters.get_aabb()
	var s := minf(width/bounds.size.x, height/bounds.size.y)
	m.add(letters, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*s), at - bounds.get_center()*s), mat)


## Thick arch with real radial joints, separated enough for their cut edges to
## read under oblique light. Spring/rise can describe a door or a lancet.
static func _arch(m: Joinery, stone: Material, spring: float, rx: float, ry: float,
		band: float, z: float, count: int) -> void:
	for i in count:
		var a := PI*(i + 0.018)/count
		var b := PI*(i + 0.982)/count
		var key := i == (count >> 1)
		var cap := band * (1.32 if key else 1.0)
		m.cut(stone, [Vector2(rx*cos(a), spring + ry*sin(a)),
			Vector2((rx+band)*cos(a), spring + (ry+cap)*sin(a)),
			Vector2((rx+band)*cos(b), spring + (ry+cap)*sin(b)),
			Vector2(rx*cos(b), spring + ry*sin(b))],
			z + (0.035 if key else 0.0), band*0.94, 0.07)


## A real pleated hanging: the tip, scalloped top and woven emblem all take
## the fold. Front-facing geometry only; the reverse is against the wall.
static func _cloth() -> ArrayMesh:
	if _cloth_mesh != null:
		return _cloth_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const COLS := 16
	const ROWS := 4
	for j in ROWS+1:
		var v := float(j)/ROWS
		for i in COLS+1:
			var u := float(i)/COLS
			var fold := cos(u*TAU*2.75+v*0.6)
			var hem := 0.15 * absf(2*u-1) * v
			var sag := -0.035*sin(u*TAU)*sin(u*TAU)*(1-v)
			st.set_uv(Vector2(u,v))
			st.add_vertex(Vector3(u-0.5, -v + hem + sag, 0.04*fold + 0.035*v))
	for j in ROWS:
		for i in COLS:
			var p := j*(COLS+1)+i
			for idx: int in [p,p+1,p+COLS+2, p,p+COLS+2,p+COLS+1]:
				st.add_index(idx)
	st.generate_normals()
	st.generate_tangents()
	_cloth_mesh = st.commit()
	return _cloth_mesh


static func _standard(m: Joinery, p: Dictionary, at: Vector3, w: float, h: float) -> void:
	m.add(_cloth(), Transform3D(Basis.IDENTITY.scaled(Vector3(w,h,w)), at), p.cloth)
	var pole := at + Vector3.UP*0.025
	Kit.add_beam(m, pole-Vector3.RIGHT*w*0.62, pole+Vector3.RIGHT*w*0.62, 0.042, p.brass, 8)
	for side in SIDES:
		var end := pole + Vector3.RIGHT*side*w*0.64
		Kit.add_ball(m, 0.073, end, p.brass, Vector3(1.2,0.85,0.85), 8, 4)
		_box(m, p.iron, end+Vector3.FORWARD*0.10, Vector3(0.07,0.10,0.27))


static func _lantern(m: Joinery, p: Dictionary, at: Vector3, radius: float) -> void:
	var r := radius
	var base := m.push(Transform3D(Basis.IDENTITY, at))
	Kit.add_beam(m, Vector3.DOWN*r, Vector3.UP*r, r*0.80, p.glass, 8, r)
	Kit.add_beam(m, Vector3.DOWN*r*1.23, Vector3.DOWN*r*0.97, r*0.83, p.iron, 8, r*0.99)
	Kit.add_beam(m, Vector3.UP*r*0.97, Vector3.UP*r*1.43, r*1.13, p.iron, 8, r*0.65)
	for i in 8:
		var direction := Vector3(sin(i*TAU/8),0,cos(i*TAU/8))
		Kit.add_beam(m, direction*r*0.81-Vector3.UP*r, direction*r+Vector3.UP*r,
			r*0.057, p.brass, 5)
	Kit.add_ball(m, r*0.26, Vector3.DOWN*r*1.31, p.brass, Vector3(1.0,1.5,1.0), 6, 3)
	m.group = base


## Size, orientation and placement come from the same stock for both the
## visible structure and the camera/body sweep. `at` is in the joiner's frame.
static func _solid_box(m: Joinery, solid: StaticBody3D, mat: Material, at: Vector3,
		size: Vector3, roll: float = 0.0) -> void:
	Kit.add_box(m,size,at,mat,0.0,0.0,roll)
	Kit.add_collider(solid,m.group,size,at,0.0,0.0,roll)


static func _body(parent: Node3D, label: String) -> StaticBody3D:
	var solid := StaticBody3D.new()
	solid.name = label
	solid.collision_layer = 1
	solid.collision_mask = 0
	parent.add_child(solid)
	return solid


static func _light(parent: Node3D, label: String, pos: Vector3, colour: Color, power: float, reach: float) -> void:
	var lamp := OmniLight3D.new()
	lamp.name = label
	lamp.position = pos
	lamp.light_color = colour
	lamp.light_energy = power
	lamp.omni_range = reach
	lamp.omni_attenuation = 0.74
	lamp.shadow_enabled = false
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = 15.0
	lamp.distance_fade_length = 6.0
	parent.add_child(lamp)


## The jambs are the ends of the two masonry wings, not a door set in
## front of a wall. Nothing spans the opening below the lintel, even on
## the room-facing side; an eye coming off the square sees the gallery.
static func _entry(m: Joinery, p: Dictionary, solid: StaticBody3D, root: Node3D, half: Vector2) -> void:
	var frame := m.push(Transform3D(Basis.IDENTITY,Vector3(0,0,half.y)))
	const JAMB := 0.64
	var wing_start := ENTRY_HALF_WIDTH+JAMB
	var wing := half.x - 0.40 - wing_start
	# The king post and raking braces articulate the broad gable from the square.
	_box(m,p.oak,Vector3(0,(EAVE+RIDGE)*0.5,0.04),Vector3(0.38,RIDGE-EAVE,0.19))
	_box(m,p.oak,Vector3(0,EAVE+0.04,0.06),Vector3(2*half.x,0.27,0.22))
	for s in SIDES:
		_rail(m,p.oak,Vector3(0,EAVE+0.14,0.07),
			Vector3(s*half.x*0.52,lerpf(RIDGE,EAVE,0.52)-0.15,0.07),0.26,0.20)
		_solid_box(m,solid,p.ashlar,Vector3(s*(wing_start+wing*0.5),EAVE*0.5,-0.20),
			Vector3(wing,EAVE,0.40))
		# Square jamb; the timber cap projects only above lintel height.
		var pier_x := s*(ENTRY_HALF_WIDTH+JAMB*0.5)
		_solid_box(m,solid,p.cut,Vector3(pier_x,EAVE*0.5,-0.20),Vector3(JAMB,EAVE,0.88))
		_solid_box(m,solid,p.oak,Vector3(pier_x,ENTRY_HEIGHT+0.20,-0.20),Vector3(0.83,0.40,0.96))
		_standard(m,p,Vector3(s*(ENTRY_HALF_WIDTH+2.38),4.78,0.13),1.46,3.27)
		var lamp := Vector3(pier_x,3.03,0.78)
		_rail(m,p.iron,lamp+Vector3(0,0.54,-0.58),lamp+Vector3.UP*0.54,0.08,0.09)
		_rail(m,p.iron,lamp+Vector3(0,0.16,-0.58),lamp+Vector3.UP*0.54,0.05,0.06)
		_rail(m,p.brass,lamp+Vector3.UP*0.29,lamp+Vector3.UP*0.54,0.03,0.03)
		_lantern(m,p,lamp,0.22)
		_light(root,"PorchWest" if s < 0 else "PorchEast",m.group * lamp,Color("ffc57f"),2.6,8.0)
		for i in 2:
			var bay := m.push(Transform3D(Basis.IDENTITY,Vector3(s*(ENTRY_HALF_WIDTH+wing*(0.46+i*0.35)),2.73,0)))
			m.windows.append(m.group)
			m.group = bay
	var lintel := EAVE - ENTRY_HEIGHT
	_solid_box(m,solid,p.oak,Vector3(0,ENTRY_HEIGHT+lintel*0.5,-0.20),
		Vector3(2*ENTRY_HALF_WIDTH,lintel,0.82))
	m.push(Transform3D(Basis.IDENTITY,Vector3(0,ENTRY_HEIGHT+lintel*0.5,0.26)))
	m.cut(p.blue,[Vector2(-2.83,-0.29),Vector2(-2.65,-0.49),Vector2(2.65,-0.49),
		Vector2(2.83,-0.29),Vector2(2.83,0.29),Vector2(2.65,0.49),
		Vector2(-2.65,0.49),Vector2(-2.83,0.29)],0.06,0.13,0.05)
	_type(m,p.ivory,"ARMORY",Vector3(0,0,0.09),4.55,0.61)
	for s in SIDES:
		_box(m,p.brass,Vector3(0,s*0.40,0.071),Vector3(5.13,0.027,0.024))
	m.group = frame


## Hammerbeam frames. Each raking lower rib changes slope through a pair of
## knees; the horizontal end blocks, drop pendants and straps articulate the
## load path. Nothing meets the floor except the wall piers at either end.
static func _truss(m: Joinery, p: Dictionary, w: float, z: float) -> void:
	for side in SIDES:
		var toe := Vector3(side*(w-0.55),3.90,z)
		var knee := Vector3(side*w*0.76,6.34,z)
		var elbow := Vector3(side*w*0.47,7.33,z)
		var crown := Vector3(0,8.05,z)
		_rail(m,p.oak,toe,knee,0.27,0.34)
		_rail(m,p.oak,knee,elbow,0.25,0.34)
		_rail(m,p.oak,elbow,crown,0.23,0.32)
		var eave := Vector3(side*(w-0.33),EAVE-0.15,z)
		var peak := Vector3(0,RIDGE-0.18,z)
		_rail(m,p.oak,eave,peak,0.30,0.38)
		for joint: Vector3 in [knee,elbow]:
			var roof_y := lerpf(RIDGE-0.19,EAVE-0.15,absf(joint.x)/(w-0.33))
			_rail(m,p.oak,joint-Vector3.UP*0.20,Vector3(joint.x,roof_y,z),0.22,0.29)
			_box(m,p.brass,joint+Vector3.UP*0.14,Vector3(0.30,0.065,0.37))
			Kit.add_beam(m,joint-Vector3.UP*0.40,joint-Vector3.UP*0.18,0.045,p.oak,6,0.15)
		_rail(m,p.oak,Vector3(eave.x,knee.y-0.53,z),Vector3(knee.x,knee.y-0.53,z),0.23,0.38)
		_box(m,p.cut,Vector3(toe.x,3.68,z),Vector3(0.68,0.33,0.79))
	_rail(m,p.oak,Vector3(0,7.85,z),Vector3(0,RIDGE-0.13,z),0.30,0.34)


## Frame recessed coloured lights in pale stone; unlike an alpha card this
## catches grazing light and reads as a deep reveal from beside the wall.
static func _window(m: Joinery, p: Dictionary) -> void:
	const R := 0.53
	const H := 1.04
	var points := PackedVector2Array([Vector2(-R,0),Vector2(R,0)])
	for i in 11:
		var t := PI*i/10.0
		points.append(Vector2(R*cos(t), H+0.77*sin(t)))
	m.cut(p.pane,points,0.032,0.065,0.018)
	_arch(m,p.cut,H,R,0.77,0.12,0.12,7)
	for s in SIDES:
		_box(m,p.cut,Vector3(s*(R+0.06),H*0.5,0.06),Vector3(0.12,H,0.13))
	_box(m,p.cut,Vector3(0,-0.05,0.06),Vector3(1.43,0.13,0.26))
	_box(m,p.iron,Vector3(0,0.89,0.053),Vector3(0.055,1.78,0.046))
	for y: float in [0.34,0.83,1.17]:
		_box(m,p.iron,Vector3(0,y,0.052),Vector3(1.05,0.04,0.039))
	for s in SIDES:
		_rail(m,p.iron,Vector3(0,1.17,0.055),Vector3(s*0.38,1.54,0.055),0.045,0.041)


## Shallow work ledges bolted to the masonry. The vise, finishing stone and
## blank bars are part of the room, not more inventory to compete for focus.
static func _bench(m: Joinery, p: Dictionary, solid: StaticBody3D) -> void:
	_solid_box(m,solid,p.plank,Vector3(0,0.98,0.20),Vector3(3.36,0.16,0.42))
	for s in SIDES:
		_rail(m,p.oak,Vector3(s*1.26,0.29,0),Vector3(s*1.26,0.89,0.34),0.11,0.13)
		_box(m,p.iron,Vector3(s*1.26,0.93,0.22),Vector3(0.09,0.048,0.44))
	for i in 3:
		_box(m,p.iron,Vector3(-0.6+i*0.045,1.082+i*0.045,0.18),Vector3(1.13-i*0.09,0.044,0.095))
	_box(m,p.iron,Vector3(0.80,1.20,0.22),Vector3(0.34,0.31,0.26))
	for s in SIDES:
		_box(m,p.iron,Vector3(0.80+s*0.115,1.40,0.22),Vector3(0.10,0.14,0.32))
	Kit.add_beam(m,Vector3(0.24,1.22,0.22),Vector3(0.72,1.22,0.22),0.039,p.brass,8)
	Kit.add_beam(m,Vector3(0.29,1.08,0.22),Vector3(0.29,1.39,0.22),0.023,p.iron,6)


static func _aisle(m: Joinery, p: Dictionary, half: Vector2, solid: StaticBody3D) -> void:
	var d := half.y
	var w := half.x
	var pitch := 2*(d-0.72)/6.0
	for s in SIDES:
		# At either side +Z in this local frame looks into the room.
		var wall := m.push(Transform3D(Basis(Vector3.UP,-s*PI/2), Vector3(s*(w-0.40),0,0)))
		_solid_box(m,solid,p.cut,Vector3(0,0.19,0.07),Vector3(2*d-0.80,0.38,0.16))
		_box(m,p.oak,Vector3(0,3.64,0.075),Vector3(2*d-0.80,0.14,0.20))
		for i in 7:
			var x := -d+0.72+i*pitch
			_solid_box(m,solid,p.ashlar,Vector3(x,1.85,0.11),Vector3(0.63,3.70,0.36))
			_solid_box(m,solid,p.cut,Vector3(x,0.24,0.16),Vector3(0.84,0.48,0.51))
			_solid_box(m,solid,p.oak,Vector3(x,4.68,0.105),Vector3(0.39,2.24,0.32))
			if i == 6:
				continue
			var bay := m.push(Transform3D(Basis.IDENTITY, Vector3(x+pitch*0.5,0,0)))
			for side in SIDES:
				var reveal := m.push(Transform3D(Basis.IDENTITY, Vector3(side*pitch*0.245,3.91,0.01)))
				m.windows.append(m.group)
				m.group = reveal
			if i % 2 == 0:
				_standard(m,p,Vector3(0,3.49,0.11),1.06,2.20)
			else:
				_bench(m,p,solid)
			m.group = bay
		m.group = wall


static func _catch_wall(m: Joinery, p: Dictionary, half: Vector2, solids: StaticBody3D) -> void:
	var w := half.x
	var d := half.y
	var front := m.push(Transform3D(Basis.IDENTITY,Vector3(0,0,-d+0.4)))
	# Paired beds of sacrificial split billets with replaceable plank faces.
	# A separate world collider coincides with the wood, in front of the masonry.
	var lane := w*(5.0/19.0)
	var bay := minf(lane*1.68,8.4)
	for s in SIDES:
		var x := s*lane
		var left := x - bay*0.5
		_box(m,p.oak,Vector3(x,1.94,0.16),Vector3(bay,3.88,0.32))
		for i in 23:
			var height := 3.18 + 0.09*cos(i*2.3)
			var centre := Vector3(left+bay*(i+0.5)/23,height*0.5+0.11,0.34 + 0.008*sin(i*3.1))
			_box(m,p.plank,centre,Vector3(bay/23-0.014,height,0.19))
		for edge in SIDES:
			_box(m,p.oak,Vector3(x+edge*(bay*0.5-0.11),1.87,0.34),Vector3(0.21,3.74,0.24))
		_box(m,p.iron,Vector3(x,0.42,0.452),Vector3(bay,0.10,0.046))
		_box(m,p.cut,Vector3(x,3.85,0.19),Vector3(bay+0.13,0.18,0.39))
		_box(m,p.blue,Vector3(x,3.63,0.34),Vector3(1.22,0.42,0.06))
		_type(m,p.ivory,"I" if s < 0.0 else "II",Vector3(x,3.63,0.389),0.71,0.29)
		Kit.add_collider(solids, m.group, Vector3(bay,3.86,0.47),Vector3(x,1.93,0.235))
	_standard(m,p,Vector3(0,7.70,0.14),2.00,4.21)
	m.group = front
	# Brass toes set flush into the flags. The line stays perpendicular to fire;
	# a thin stone frame leads the eye to both butts without any rails to hop.
	var line_z := -d*(10.8/19.0)
	for s in SIDES:
		var x := s*lane
		_box(m,p.brass,Vector3(x,0.005,line_z),Vector3(bay*0.84,0.01,0.09))
		for edge in SIDES:
			_box(m,p.brass,Vector3(x+edge*bay*0.414,0.005,line_z-0.30),Vector3(0.07,0.01,0.60))


static func _pendant(m: Joinery, p: Dictionary, z: float) -> void:
	# A hanging iron corona, its three slings converging on a ridge purlin.
	var hub := Vector3(0,5.43,z)
	Kit.add_ring(m,hub,0,0.91,1.02,p.iron,0,24,5)
	for i in 6:
		var radial := Vector3(cos(i*TAU/6),0,sin(i*TAU/6))*0.955
		var mount := hub+radial
		if i % 2 == 0:
			Kit.add_beam(m,mount,hub+Vector3.UP*1.27,0.028,p.iron,5)
		_lantern(m,p,mount-Vector3.UP*0.22,0.17)
	Kit.add_beam(m,hub+Vector3.UP*1.27,Vector3(0,RIDGE-0.30,z),0.03,p.iron,6)


static func build_room(root: Node3D, half: Vector2) -> void:
	if root.has_node("GuildSolids"):
		return
	var p := _palette()
	var solid := _body(root,"GuildSolids")
	var m := Joinery.new()
	var w := half.x
	var d := half.y
	var floor_size := Vector3(2*w,0.44,2*d)
	_box(m,p.pave,Vector3.DOWN*0.22,floor_size)
	# These flags are visual only. The town terrain (preview: ground slab)
	# supports the entire aisle and approach without a seam at the threshold.
	var rise := RIDGE-EAVE
	var run := w-0.12
	var slope := atan2(rise,run)
	_entry(m,p,solid,root,half)
	for s in SIDES:
		var side_at := Vector3(s*(w-0.20),EAVE*0.5,0)
		var flank := Vector3(0.40,EAVE,2*d)
		_solid_box(m,solid,p.ashlar,side_at,flank)
		var end := Vector3(0,EAVE*0.5,s*(d-0.20))
		if s < 0:
			_solid_box(m,solid,p.ashlar,end,Vector3(2*w-0.80,EAVE,0.40))
		var end_frame := m.push(Transform3D(Basis(Vector3.UP,PI if s > 0.0 else 0.0),end-Vector3.UP*EAVE*0.5))
		m.cut(p.plank,[Vector2(-w+0.20,EAVE),Vector2(w-0.20,EAVE),Vector2(0,RIDGE)],0.19,0.39,0.0)
		_box(m,p.oak,Vector3(0,EAVE,0.17),Vector3(2*w-0.40,0.23,0.16))
		m.group = end_frame
		# Triangular gable closes the space above the rectangular end wall too.
		var plug := ConvexPolygonShape3D.new()
		var points := PackedVector3Array()
		for thick: float in [-0.20,0.20]:
			var z := end.z + thick
			points.append(Vector3(-w+0.20,EAVE,z))
			points.append(Vector3(w-0.20,EAVE,z))
			points.append(Vector3(0,RIDGE,z))
		plug.points = points
		var collision := CollisionShape3D.new()
		collision.shape = plug
		solid.add_child(collision)
		# The boarded soffit continues past the masonry; a thin shingle course
		# sheds over the verge. The camera meets the pitch, not a flat ceiling.
		var roof_run := run+0.66
		var length := roof_run/cos(slope)+0.04
		var at := Vector3(s*roof_run*0.5,RIDGE-tan(slope)*roof_run*0.5,0)
		_solid_box(m,solid,p.plank,at,Vector3(length,0.30,2*d+1.12),-s*slope)
		var roof_normal := Vector3(s*sin(slope),cos(slope),0)
		_solid_box(m,solid,p.shingle,at+roof_normal*0.19,Vector3(length,0.08,2*d+1.12),-s*slope)
		for i in range(1,5):
			var k := i*0.20
			_box(m,p.oak,Vector3(s*run*k,lerpf(RIDGE,EAVE,k)-0.20,0),Vector3(0.21,0.25,2*d-0.78))
	for i in 7:
		_truss(m,p,w,lerpf(-d+0.72,d-0.72,i/6.0))
	_box(m,p.oak,Vector3(0,RIDGE-0.18,0),Vector3(0.34,0.31,2*d-0.80))
	_aisle(m,p,half,solid)
	_catch_wall(m,p,half,solid)
	_box(m,p.iron,Vector3(0,RIDGE+0.22,0),Vector3(0.34,0.10,2*d+1.15))
	# A double border and a small brass marquetry compass in the entry bay.
	# The centre avenue is meant for bodies, not for columns or a display table.
	for s in SIDES:
		for x: float in [1.96,2.09]:
			_box(m,p.brass,Vector3(s*x,0.004,d*0.21),Vector3(0.036,0.008,d*1.47))
	var seal := Vector3(0,0.01,d*0.795)
	Kit.add_ring(m,seal,0,0.80,0.85,p.brass,0,48,4)
	for i in 8:
		var turn := m.push(Transform3D(Basis(Vector3.UP,i*PI/4)*Basis(Vector3.RIGHT,-PI/2),seal))
		var tip := 0.73 if i%2 == 0 else 0.50
		m.cut(p.brass,[Vector2(-0.064,0.18),Vector2(0,tip),Vector2(0.064,0.18),Vector2(0,0.09)],0.002,0.008,0.01)
		m.group = turn
	for i in 3:
		var z := (i-1)*d*0.58
		_pendant(m,p,z)
		_light(root,"CoronaLight%d" % (i+1),Vector3(0,4.85,z),Color("ffdbab"),3.1,17.8)
	m.commit(root,"GuildStoneAndJoinery")
	# Twenty-eight identical lancets. Carve and index one in its local frame,
	# not every stone of every opening synchronously as the town is created.
	if _window_mesh == null:
		var window := Joinery.new()
		_window(window, p)
		_window_mesh = window.build_mesh()
	var windows := MultiMesh.new()
	windows.transform_format = MultiMesh.TRANSFORM_3D
	windows.mesh = _window_mesh
	windows.instance_count = m.windows.size()
	for i in m.windows.size():
		windows.set_instance_transform(i, m.windows[i])
	var lancets := MultiMeshInstance3D.new()
	lancets.name = "GuildLancets"
	lancets.multimesh = windows
	root.add_child(lancets)
