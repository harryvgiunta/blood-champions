extends RefCounted
## A stitched travelling case. The fixed shafts leave a central lane for the
## full-size arrow which travels from the case to the string during recovery.
const PICKUP := 0.36
const CLEAR := 0.52
const SEATED := 0.71
const PALM := Vector3(0,0.31,0)
const FLETCHING := 0.095
const LIFT := Vector3(0,0.58,0)

## All beats are fractions of this bow's recovery, not wall time. Take the
## outside route above the shoulder rather than cutting through the head.
static func reach(case_frame: Transform3D, start: Vector3, nock: Vector3, shoulder: Vector3,
		side: Vector3, front: Vector3, fit: float, u: float) -> Vector3:
	var grip := case_frame*PALM
	var gate := shoulder+(side*0.18+Vector3.UP*0.29+front*0.07)*fit
	if u < PICKUP:
		return start.bezier_interpolate(gate,gate,grip,smoothstep(0.0,PICKUP,u))
	var high := case_frame*LIFT
	if u < CLEAR:
		return grip.lerp(high,smoothstep(0.41,CLEAR,u))
	var forward := shoulder+(front*0.38+side*0.06+Vector3.UP*0.25)*fit
	return high.bezier_interpolate(high+front*0.30*fit,forward,nock,smoothstep(CLEAR,SEATED,u))

## One rigid shaft. Let the grip slide along it during extraction, then
## turn the point forward and slide back to the nock as the fingers close.
static func arrow_pose(case_frame: Transform3D, palm: Vector3, seated: Transform3D, u: float) -> Transform3D:
	var turn := smoothstep(CLEAR,SEATED,u)
	var lifted := smoothstep(PICKUP,CLEAR,u)
	var grip := (case_frame*PALM).lerp(palm,smoothstep(PICKUP,0.41,u))
	var distance := lerpf(FLETCHING,0.66,lifted)*(1.0-turn)
	var case_axis := case_frame.basis.orthonormalized()*Basis(Vector3.RIGHT,-PI*0.5)
	var basis := case_axis.slerp(seated.basis.orthonormalized(),turn).scaled_local(seated.basis.get_scale())
	return Transform3D(basis,grip.lerp(seated.origin,smoothstep(0.68,SEATED,u))+basis.z*distance)

static var _mesh: ArrayMesh

static func mesh() -> ArrayMesh:
	if _mesh != null:
		return _mesh
	var pen := SurfaceTool.new()
	pen.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sections := [Vector2(-0.604,0.038), Vector2(-0.585,0.059),
		Vector2(-0.57,0.064), Vector2(-0.555,0.059), Vector2(-0.12,0.065),
		Vector2(-0.114,0.070), Vector2(-0.087,0.070), Vector2(-0.083,0.066),
		Vector2(0.106,0.075), Vector2(0.112,0.080), Vector2(0.141,0.081),
		Vector2(0.148,0.076), Vector2(0.210,0.080), Vector2(0.220,0.086),
		Vector2(0.230,0.086), Vector2(0.230,0.074), Vector2(0.165,0.070), Vector2(0.157,0.001)]
	var leather := Color("724b34")
	var braid := Color("ab8153")
	for row in sections.size()-1:
		var pigment := leather
		if row in [0, 1, 2, 4, 6, 8, 10, 12]: pigment = Color("4a392f")
		if row in [5, 9, 13, 14]: pigment = braid
		if row >= 15: pigment = Color("302c29")
		for k in 14:
			var a := TAU*k/14.0
			var b := TAU*(k+1)/14.0
			var ink := pigment.darkened(0.035 * (k % 3))
			_quad(pen, _edge(a,sections[row]), _edge(b,sections[row]),
				_edge(b,sections[row+1]), _edge(a,sections[row+1]), ink)
	# Split fletching and the hand-wound collar at the heel. Points stay inside
	# the case, as they would when the body reaches over the shoulder to nock.
	for i in 5:
		var angle := 2.4*i
		var foot := Vector3(cos(angle)*0.032,0.16,sin(angle)*0.028)
		var tip := foot + Vector3(cos(angle)*0.017, 0.232 + (i%3)*0.018, sin(angle)*0.013)
		var axis := (tip-foot).normalized()
		var r := axis.cross(Vector3.BACK).normalized()
		var s := axis.cross(r)
		for k in 6:
			var a := TAU*k/6.0
			var b := TAU*(k+1)/6.0
			var side := (r*cos(a)+s*sin(a))*0.0036
			var next := (r*cos(b)+s*sin(b))*0.0036
			_quad(pen, foot+side, foot+next, tip+next, tip+side, Color("957956"))
		for f in 3:
			var a := angle + TAU*f/3.0
			var wing := r*cos(a) + s*sin(a)
			var root := tip-axis*0.108
			var edge := tip-axis*0.045+wing*0.018
			_quad(pen, root, edge, tip-axis*0.012+wing*0.010,
				tip-axis*0.010, Color("e8cda7") if i%2 == 0 else Color("b58068"))
			_tri(pen, root+wing*0.0003, edge, root+axis*0.04+wing*0.008, Color("694735"))
	var hide := StandardMaterial3D.new()
	hide.vertex_color_use_as_albedo = true
	hide.vertex_color_is_srgb = true
	hide.cull_mode = BaseMaterial3D.CULL_DISABLED
	hide.roughness = 0.93
	pen.set_material(hide)
	_mesh = pen.commit()
	return _mesh

static func _edge(angle: float, section: Vector2) -> Vector3:
	return Vector3(cos(angle)*section.y, section.x, sin(angle)*section.y*0.77)

static func _tri(pen: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ink: Color) -> void:
	pen.set_normal((c-a).cross(b-a).normalized())
	pen.set_color(ink)
	pen.add_vertex(a)
	pen.add_vertex(b)
	pen.add_vertex(c)

static func _quad(pen: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, ink: Color) -> void:
	_tri(pen,a,b,c,ink)
	_tri(pen,a,c,d,ink)
