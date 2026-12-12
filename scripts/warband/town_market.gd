extends RefCounted
## Hearthstead market. Original cuts, weaving patterns and silhouettes are authored
## here, in metres. +Z looks into the court; the hub turns the entire counter,
## so the deck and GablePaint (both installed later) follow the same frame.

const SKIN = preload("res://scripts/world/shaders/town_market.gdshader")
const GRAIN = preload("res://assets/world/textures/terrain_noise.png")
# UV2.x, shared with town_market.gdshader. UV2.y is free travel in the wind.
enum { WOOD, BRASS, GLASS, LINEN, PAINT, SAIL, BORDER, FLAG }
const TEAL := Color("088b91")
const CORAL := Color("e45031")
const SAFFRON := Color("ffb327")
const IVORY := Color("ffebbd")
const PETROL := Color("135461")
const DYES := [TEAL, CORAL, SAFFRON, IVORY]
const HONEY := Color("c78140")
const CEDAR := Color("9e522e")
const WALNUT := Color("683923")
const GILT := Color("f6b756")
const COPPER := Color("c97639")
const SIDES: Array[float] = [-1.0, 1.0]
const TOP := 0.98
const MAST_X := 1.19
const MAST_Z := -0.34
const TIE := 4.12
static var _material: ShaderMaterial


static func furnish(counter: Node3D, seat: int) -> void:
	var m := Batch.new()
	_trestle(m)
	_goods(m, seat)
	if seat >= 0:
		_canopy(m, seat)
	else:
		# The quartermaster's shelter and seal already live on TownDressing.
		_drape(m)
	_mount(counter, m, "MarketTrestle")


static func garlands(town: Node3D) -> void:
	var m := Batch.new()
	# Keep both the road and the portal's central sky entirely open. Only
	# ridge-to-ridge ties, no extra posts on the ground or on the aprons.
	var orla := town.get_node("VendorOrla") as Node3D
	var brann := town.get_node("VendorBrann") as Node3D
	var vey := town.get_node("VendorVey") as Node3D
	_span(m, orla, -1, town.get_node("OrlaStore") as Node3D, 1301, 0)
	_span(m, orla, 1, town.get_node("QuartermasterHall") as Node3D, 1331, 1)
	_span(m, brann, 1, town.get_node("BrannSmithy") as Node3D, 1307, 2)
	_span(m, vey, 1, town.get_node("VeyArmoury") as Node3D, 1313, 3)
	_mount(town, m, "MarketGarlands")


static func _mount(host: Node3D, m: Batch, label: String) -> void:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SKIN
		_material.set_shader_parameter("grain", GRAIN)
	var view := MeshInstance3D.new()
	view.name = label
	view.mesh = m.st.commit()
	view.material_override = _material
	view.extra_cull_margin = 0.20
	host.add_child(view)


## One indexed, opaque surface per fixture, one more for all four cords. Neither
## stock pieces nor the flying cloth need nodes, animation tracks or callbacks.
class Batch:
	var st := SurfaceTool.new()
	var count := 0

	func _init() -> void:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)

	func point(p: Vector3, normal: Vector3, dye: Color, finish: int, uv: Vector2,
			travel := 0.0) -> void:
		st.set_color(dye)
		st.set_normal(normal)
		st.set_uv(uv)
		st.set_uv2(Vector2(finish, travel))
		st.add_vertex(p)
		count += 1

	func tri(a: int, b: int, c: int) -> void:
		st.add_index(a)
		st.add_index(b)
		st.add_index(c)

	func quad(a: int, b: int, c: int, d: int) -> void:
		tri(a, b, c)
		tri(a, c, d)

	# Bevelled stock. Cross section is height × depth for long boards,
	# width × depth for uprights, width × height for end returns.
	func rail(a: Vector3, b: Vector3, w: float, d: float, dye: Color,
			finish := WOOD, cut := 0.013) -> void:
		var axis := a.direction_to(b)
		var hint := Vector3.UP if absf(axis.x) > 0.80 else Vector3.RIGHT
		var crosswise := (hint - axis*hint.dot(axis)).normalized()
		var deep := crosswise.cross(axis)
		var x := w*0.5
		var z := d*0.5
		var k := minf(cut, minf(x,z)*0.58)
		var section := PackedVector2Array([Vector2(x,-z+k), Vector2(x,z-k), Vector2(x-k,z),
			Vector2(-x+k,z), Vector2(-x,z-k), Vector2(-x,-z+k), Vector2(-x+k,-z), Vector2(x-k,-z)])
		var start := count
		var u := 0.0
		var v := 1.0 if finish == LINEN else a.distance_to(b)
		for i in 8:
			var p := section[i]
			var q := section[(i+1)%8]
			var left := crosswise*p.x + deep*p.y
			var right := crosswise*q.x + deep*q.y
			var normal := axis.cross(right-left).normalized()
			var next := u + p.distance_to(q)
			var paint := dye.lightened(0.075) if i%2 else dye
			var n := count
			point(a+left, normal, paint, finish, Vector2(u,0))
			point(a+right, normal, paint, finish, Vector2(next,0))
			point(b+right, normal, paint, finish, Vector2(next,v))
			point(b+left, normal, paint, finish, Vector2(u,v))
			quad(n,n+1,n+2,n+3)
			u = next
		for p in section:
			var offset := crosswise*p.x + deep*p.y
			point(a+offset, -axis, dye.darkened(0.10), finish, p)
			point(b+offset, axis, dye.darkened(0.10), finish, p)
		for i in range(1,7):
			var n := start + 32
			tri(n,n+2*i+2,n+2*i)
			tri(n+1,n+2*i+1,n+2*i+3)

	# Ferrules, cord, pegs, sprig stems. Start/end radii and both ends are
	# explicit so even a finial seen from above has a real return.
	func pin(a: Vector3, b: Vector3, r: float, dye: Color, finish := BRASS,
			sides := 8, end_radius := -1.0) -> void:
		var axis := a.direction_to(b)
		var u := axis.cross(Vector3.RIGHT if absf(axis.x) < 0.85 else Vector3.UP).normalized()
		var v := u.cross(axis)
		var tip := r if end_radius < 0.0 else end_radius
		var length := a.distance_to(b)
		var slope := (r-tip)/length
		var base := count
		for i in sides:
			var t := TAU*i/sides
			var radial := u*cos(t) + v*sin(t)
			var normal := (radial + axis*slope).normalized()
			var left := a + radial*r
			var right := b + radial*tip
			point(left, normal, dye, finish, Vector2(t*r,0))
			point(right, normal, dye, finish, Vector2(t*r,length))
			point(left, -axis, dye, finish, Vector2(cos(t),sin(t))*r)
			point(right, axis, dye, finish, Vector2(cos(t),sin(t))*tip)
			var j := base + 4*i
			var k := base + 4*((i+1)%sides)
			quad(j,k,k+1,j+1)
			if i > 0 and i < sides-1:
				tri(base+2,k+2,j+2)
				tri(base+3,j+3,k+3)

	# Wheel-thrown and blown profiles. Each point gives radius, height as
	# fractions of the dimensions, including the inside return on a bowl.
	func turn(at: Vector3, r: float, h: float, section: Array, dye: Color,
			finish: int, sides := 12) -> void:
		var scale := Vector2(r,h)
		var base := count
		for j in section.size():
			var p: Vector2 = section[j]
			var before: Vector2 = section[maxi(0,j-1)]
			var after: Vector2 = section[mini(j+1,section.size()-1)]
			var slope := ((after-before)*scale).normalized()
			for i in sides:
				var t := TAU*i/sides
				var radial := Vector3(cos(t),0,sin(t))
				var n := radial*slope.y - Vector3.UP*slope.x
				point(at + radial*p.x*r + Vector3.UP*h*p.y, n, dye, finish, Vector2(float(i)/sides,p.y))
				if j > 0:
					var a := base + (j-1)*sides
					var b := a + (i+1)%sides
					quad(a+i,b,b+sides,a+i+sides)
		for i in range(1,sides-1):
			tri(base,base+i+1,base+i)
			var last := count-sides
			tri(last,last+i,last+i+1)


static func _trestle(m: Batch) -> void:
	# Three sawn boards. Keep the original 2 × 0.90 m desk and 98 cm lip.
	for i in 3:
		var z := (i-1)*0.302
		var tone: Color = [Color("b96c34"), HONEY, Color("d89249")][i]
		m.rail(Vector3(-1,0.92,z),Vector3(1,0.92,z),0.12,0.296,tone)
	# Broad stretcher, underside apron, splayed feet and two short knee braces.
	m.rail(Vector3(-0.91,0.30,0),Vector3(0.91,0.30,0),0.135,0.105,CEDAR)
	for s in SIDES:
		m.rail(Vector3(-0.87,0.80,s*0.36),Vector3(0.87,0.80,s*0.36),0.14,0.135,WALNUT)
		m.rail(Vector3(-0.91,0.77,s*0.428),Vector3(0.91,0.77,s*0.428),0.025,0.02,COPPER,BRASS)
		var x := s*0.79
		m.rail(Vector3(x,0.30,-0.38),Vector3(x,0.30,0.38),0.14,0.105,HONEY)
		m.rail(Vector3(x,0.79,-0.415),Vector3(x,0.79,0.415),0.16,0.145,CEDAR)
		m.rail(Vector3(x,0.35,0),Vector3(s*0.39,0.88,0),0.085,0.095,CEDAR)
		for face in SIDES:
			var toe := Vector3(x,0.0,face*0.34)
			var heel := Vector3(x,0.79,face*0.17)
			m.rail(toe,heel,0.144,0.14,CEDAR)
			m.rail(toe.lerp(heel,0.068),toe.lerp(heel,0.17),0.157,0.155,COPPER,BRASS)
			# Domed bolt and plated shoulder at the end of the stretcher.
			m.pin(Vector3(x,0.30,face*0.372),Vector3(x,0.30,face*0.398),0.042,GILT,BRASS,8,0.023)
			m.rail(Vector3(x,0.735,face*0.433),Vector3(x,0.962,face*0.433),0.102,0.044,COPPER,BRASS)
			for y: float in [0.786,0.92]:
				m.pin(Vector3(x,y,face*0.44),Vector3(x,y,face*0.46),0.023,GILT,BRASS,8,0.013)
			m.pin(Vector3(x,0.974,face*0.322),Vector3(x,0.983,face*0.322),0.016,GILT)


# The painted fronts occupy x = ±0.48, z = 0.48 on all three vendors. Only
# the unsigned desk gets a hanging runner, in the colours of the dispensary.
static func _drape(m: Batch) -> void:
	for row in 5:
		var t := float(row)/4.0
		for i in 9:
			var u := float(i)/8.0
			var fold := sin(3.0*TAU*u)
			var p := Vector3((u-0.5)*0.68,0.979-t*(0.45+0.12*sin(PI*u)),0.457+t*(0.04+0.024*fold))
			m.point(p,Vector3(-0.57*t*cos(3.0*TAU*u),0.10,1).normalized(),PETROL,BORDER,Vector2(u,t))
			if i and row:
				var n := m.count-1
				m.quad(n-10,n-9,n,n-1)
	m.rail(Vector3(-0.36,0.98,0.44),Vector3(0.36,0.98,0.44),0.026,0.046,GILT,BRASS)


# --- Apothecary goods -------------------------------------------------------

const FLASK := [Vector2(0.57,0),Vector2(0.82,0.05),Vector2(1,0.26),Vector2(0.96,0.44),
	Vector2(0.78,0.56),Vector2(0.36,0.69),Vector2(0.32,0.87),Vector2(0.48,0.89),Vector2(0.45,1)]
const PHIAL := [Vector2(0.78,0),Vector2(1,0.08),Vector2(0.94,0.55),Vector2(0.82,0.64),
	Vector2(0.43,0.70),Vector2(0.40,0.87),Vector2(0.57,0.89),Vector2(0.54,1)]
const BOWL := [Vector2(0.62,0),Vector2(0.76,0.1),Vector2(0.97,0.82),Vector2(1,0.96),
	Vector2(0.87,1),Vector2(0.76,0.79),Vector2(0.55,0.34)]
const WINE := Color("be2034")
const JADE := Color("00a684")
const AMBER := Color("eb7219")

static func _bottle(m: Batch, at: Vector3, height: float, pigment: Color, tall := false) -> void:
	var radius := height*(0.204 if tall else 0.334)
	var up := Vector3.UP*height
	m.turn(at,radius,height,PHIAL if tall else FLASK,pigment,GLASS,10 if tall else 12)
	var neck := radius*(0.49 if tall else 0.40)
	m.pin(at+up*0.765,at+up*0.85,neck,GILT,BRASS,10)
	m.pin(at+up*0.99,at+up*1.133,neck*0.73,Color("c7874e"),WOOD,9,neck*0.92)
	# Round maker's seal inset in the belly, slightly proud of the glass.
	var seal := at + up*0.31 + Vector3.BACK*radius*0.89
	m.pin(seal,seal+Vector3.BACK*0.014,0.31*radius,GILT,BRASS,10)
	m.pin(seal+Vector3.BACK*0.012,seal+Vector3.BACK*0.018,0.21*radius,IVORY,PAINT,4)


static func _linens(m: Batch, at: Vector3, layers: int, accent: Color) -> void:
	for i in layers:
		var centre := at + Vector3(0.016*sin(4.1*i),0.033+0.063*i,0.011*cos(1.6*i))
		var along := Vector3(0.245-i*0.005,0,0.017*sin(2.8*i+0.61))
		var tint := accent if i == 0 else IVORY.lerp(Color.WHITE,0.18*i)
		m.rail(centre-along,centre+along,0.066,0.356,tint,LINEN,0.025)
		# Turn the loose edge back over the folded face.
		centre += Vector3(0,0.011,0.174)
		along *= 0.985
		m.rail(centre-along,centre+along,0.028,0.029,tint,LINEN)


static func _herbs(m: Batch, at: Vector3, size: float, bloom: Color) -> void:
	var h := 0.19*size
	var r := 0.144*size
	m.turn(at,r,h,BOWL,Color("bc603c"),PAINT)
	m.pin(at+Vector3.UP*h*0.77,at+Vector3.UP*h*0.87,r,TEAL,PAINT,12)
	m.pin(at+Vector3.UP*h*0.88,at+Vector3.UP*h*0.94,r*1.012,GILT,BRASS,12)
	var heart := at + Vector3.UP*h*0.92
	# Sage. A folded leaf catches two different lights either side of its
	# midrib. The outer whorl is open and low, the new growth almost upright.
	for i in 15:
		var angle := i*2.4
		var out := Vector3(cos(angle),0,sin(angle))
		var tangent := out.cross(Vector3.UP)
		var s := i/15.0
		var base := heart + out*r*(0.54-s*0.5)
		var reach := (out*(0.15-s*0.08) + Vector3.UP*(0.058+s*0.25))*size
		var tip := base + reach
		var middle := base + reach*0.53 + Vector3.UP*0.043*size
		var side := tangent*0.046*size
		var n := m.count
		var normal := tangent.cross(reach).normalized()
		var col := Color("1c7450").lerp(Color("aacc54"),s)
		m.point(base,normal,col.darkened(0.16),PAINT,Vector2.ZERO)
		m.point(middle-side,(normal-tangent).normalized(),col,PAINT,Vector2(0,0.5))
		m.point(middle+normal*0.019*size,normal,col.lightened(0.15),PAINT,Vector2(0.5,0.5))
		m.point(middle+side,(normal+tangent).normalized(),col,PAINT,Vector2(1,0.5))
		m.point(tip,normal,col.lightened(0.24),PAINT,Vector2.ONE)
		m.tri(n,n+1,n+2)
		m.tri(n+2,n+1,n+4)
		m.tri(n+2,n+4,n+3)
		m.tri(n,n+2,n+3)
	for i in 5:
		var flower := heart + Vector3(0.105*sin(2.4*i),0.30+0.048*cos(3.6*i),0.082*cos(2.4*i))*size
		var stalk := (flower-heart).normalized()*size
		m.pin(heart,flower,0.007*size,Color("598233"),PAINT,4)
		m.pin(flower-stalk*0.045,flower+stalk*0.035,0.016*size,bloom,PAINT,6,0.036*size)
		m.pin(flower+stalk*0.035,flower+stalk*0.062,0.036*size,IVORY,PAINT,6,0.009*size)


static func _goods(m: Batch, seat: int) -> void:
	match seat:
		0: # Orla: two different cuts of sage and bright flowering tips.
			_herbs(m, Vector3(-0.69,TOP,-0.13),1.08,SAFFRON)
			_herbs(m, Vector3(0.71,TOP,-0.16),0.91,CORAL)
			_linens(m, Vector3(-0.34,TOP,0.19),3,TEAL)
			_bottle(m, Vector3(0.305,TOP,0.015),0.36,JADE,true)
			_bottle(m, Vector3(0.46,TOP,0.22),0.27,AMBER)
			_bottle(m, Vector3(0.67,TOP,0.19),0.21,WINE)
		1: # Brann: tall tinctures on a raised shelf and a brass-bound mortar.
			m.rail(Vector3(-0.91,TOP+0.055,-0.19),Vector3(-0.115,TOP+0.055,-0.19),0.11,0.27,CEDAR)
			for i in 4:
				var dye: Color = [JADE,AMBER,WINE,TEAL][i]
				_bottle(m, Vector3(-0.80+i*0.19,TOP+0.11,-0.19),0.31+0.064*(i%2),dye,true)
			for i in 3:
				_bottle(m, Vector3(-0.76+i*0.235,TOP,0.146),0.28,WINE if i != 1 else JADE)
			var mortar := Vector3(0.37,TOP,0.092)
			m.turn(mortar,0.175,0.18,BOWL,COPPER,BRASS)
			m.pin(mortar,mortar+Vector3.UP*0.036,0.141,PETROL,PAINT,12)
			m.pin(mortar+Vector3.UP*0.067,mortar+Vector3(0.188,0.36,0),0.033,HONEY,WOOD,9,0.045)
			_herbs(m,Vector3(0.74,TOP,-0.18),0.78,SAFFRON)
		2, -1: # Vey and the dispensary: crated draughts and folded dressings.
			var desk := seat == -1
			_linens(m, Vector3(-0.48,TOP,0.09),3 if desk else 4,CORAL if desk else SAFFRON)
			_herbs(m, Vector3(-0.74,TOP,-0.264),0.72 if desk else 0.81,CORAL)
			var box := Vector3(0.52,TOP,-0.065)
			m.rail(box+Vector3(-0.318,0.024,0),box+Vector3(0.318,0.024,0),0.048,0.454,CEDAR)
			for s in SIDES:
				var end := box+Vector3(s*0.298,0.093,0)
				m.rail(end+Vector3.FORWARD*0.216,end+Vector3.BACK*0.216,0.035,0.143,CEDAR)
				var slat := box+Vector3(0,0.083,s*0.213)
				m.rail(slat+Vector3.LEFT*0.32,slat+Vector3.RIGHT*0.32,0.107,0.034,HONEY)
				var strap := box+Vector3(s*0.271,0,0.228)
				m.rail(strap,strap+Vector3.UP*0.14,0.043,0.018,GILT,BRASS)
			for i in 3:
				var p := box+Vector3((i-1)*0.183,0.048,-0.091)
				_bottle(m, p,0.318,WINE if desk else JADE,true)
				_bottle(m, p+Vector3.BACK*0.18,0.235,AMBER if i == 1 else WINE)


# --- Sailcloth --------------------------------------------------------------

const GORES := 7
const HALF_SPAN := 1.47
const RIDGE := 3.81
const EAVE := 3.14
const REACH := 1.16

static func _canopy(m: Batch, seat: int) -> void:
	# Two posts on the edges of the 2.60 m apron; support both projecting
	# eaves on cantilevers rather than putting posts on the customer's side.
	for side in SIDES:
		var foot := Vector3(side*MAST_X,0,MAST_Z)
		m.rail(foot,foot+Vector3.UP*3.82,0.128,0.128,CEDAR)
		for h: float in [0.12,0.71,2.59,2.72,3.64]:
			m.rail(foot+Vector3.UP*h,foot+Vector3.UP*(h+0.067),0.142,0.142,GILT if h>2.6 else COPPER,BRASS)
		var top := foot+Vector3.UP*TIE
		m.pin(foot+Vector3.UP*3.79,top,0.069,HONEY,WOOD)
		m.pin(top-Vector3.UP*0.07,top+Vector3.UP*0.048,0.082,GILT)
		m.pin(top+Vector3.UP*0.04,top+Vector3.UP*0.15,0.045,DYES[seat],PAINT,8,0.10)
		m.pin(top+Vector3.UP*0.15,top+Vector3.UP*0.31,0.10,GILT,BRASS,8,0.012)
		for face in SIDES:
			var end := foot + Vector3(0,EAVE-0.10,face*(REACH-0.075))
			m.rail(foot+Vector3.UP*2.68,end,0.075,0.09,HONEY)
			m.rail(foot+Vector3.UP*3.50,end,0.078,0.083,CEDAR)
			m.pin(end-Vector3.RIGHT*0.072,end+Vector3.RIGHT*0.072,0.032,GILT)
		var bar := Vector3(0,EAVE-0.084,MAST_Z+side*(REACH-0.075))
		m.pin(bar+Vector3.LEFT*1.41,bar+Vector3.RIGHT*1.41,0.042,WALNUT,WOOD)
	m.pin(Vector3(-1.45,RIDGE-0.042,MAST_Z),Vector3(1.45,RIDGE-0.042,MAST_Z),0.048,HONEY,WOOD)
	for i in GORES:
		var dye: Color = DYES[seat] if i%2 == 0 else IVORY
		var hem := PETROL if i%2 else dye
		if i == 3:
			hem = DYES[(seat+1)%3]
		for face in SIDES:
			_panel(m,i,face,dye,hem)


# The centre of each gore bellies up between stitched seams. All stitched
# edges share a position and wind weight (including the free hem's top row).
static func _panel(m: Batch, index: int, face: float, dye: Color, hem: Color) -> void:
	const STEPS := 6
	const ROWS := 6
	for j in ROWS+1:
		var t := float(j)/ROWS
		for i in STEPS+1:
			var u := float(i)/STEPS
			var x := HALF_SPAN*(2.0*(index+u)/GORES-1.0)
			var fold := sin(PI*u)
			var fullness := 0.135 - 0.019*fold + 0.027*sin(3.2*x+face*t)
			var y := lerpf(RIDGE,EAVE,t) - sin(PI*t)*fullness
			var dz := (RIDGE-EAVE + PI*cos(PI*t)*fullness)/REACH
			var normal := Vector3(-0.14*cos(PI*u)*sin(PI*t),1,face*dz).normalized()
			var p := Vector3(x,y,MAST_Z+face*t*REACH)
			var wind := sin(PI*t)*0.052 if j > 0 and j < ROWS else 0.0
			m.point(p,normal,dye,SAIL,Vector2(u,t),wind)
			if i and j:
				_patch(m,STEPS+1,face)
	# A curved drop and a little kick at the loose edge. A separate chart
	# lets the braid turn with the scallop, not clip off at the corners.
	for j in 4:
		var t := j/3.0
		for i in STEPS+1:
			var u := float(i)/STEPS
			var x := HALF_SPAN*(2.0*(index+u)/GORES-1.0)
			var drop := 0.19 + 0.154*sin(PI*u) + 0.018*cos(3.0*x)
			var flare := t*(0.059 + 0.029*sin(TAU*u) + 0.013*sin(4.0*x))
			var p := Vector3(x,EAVE-drop*t,MAST_Z+face*(REACH+flare))
			m.point(p,Vector3(-0.4*t*cos(TAU*u),0.16,face).normalized(),hem,BORDER,Vector2(u,t),0.058*t)
			if i and j:
				_patch(m,STEPS+1,face)


static func _patch(m: Batch, stride: int, face: float) -> void:
	var n := m.count-1
	if face > 0:
		m.quad(n-stride-1,n-stride,n,n-1)
	else:
		m.quad(n-stride-1,n-1,n,n-stride)


# --- The high strings -------------------------------------------------------

static func _span(m: Batch, stall: Node3D, hand: float, hall: Node3D, hall_seed: int, offset: int) -> void:
	var a := stall.transform*Vector3(hand*MAST_X,TIE,MAST_Z)
	# First two seeded cuts of VillageKit.keeper_hut; the tie passes through
	# the three protruding ridge poles, beyond the edge of the reed mats.
	var rng := RandomNumberGenerator.new()
	rng.seed = hall_seed
	var ridge := 3.36 + rng.randf_range(-0.08,0.20) + tan(0.52)*3.95 + rng.randf_range(-0.10,0.16)
	var b := hall.transform*Vector3(0,ridge+0.06,-4.06)
	m.pin(b+Vector3.FORWARD*0.066,b+Vector3.BACK*0.066,0.168,GILT,BRASS,10)
	var distance := a.distance_to(b)
	var sag := minf(0.86,0.091*distance)
	var count := maxi(6,roundi(distance/0.78))
	var normal := (b-a).cross(Vector3.UP).normalized()
	var left := a
	for i in count:
		var t := float(i+1)/count
		var right := a.lerp(b,t) - Vector3.UP*4.0*t*(1.0-t)*sag
		m.pin(left,right,0.016,Color("77492c"),PAINT,5)
		if i > 0 and i < count-1:
			_pennant(m,left,right,normal,i+offset)
		left = right


static func _pennant(m: Batch, a: Vector3, b: Vector3, normal: Vector3, index: int) -> void:
	var dye: Color = DYES[(index*3)%4]
	var length := 0.47 + 0.097*sin(2.61*index)
	var split := index%3 == 0
	for j in 4:
		var t := j/3.0
		for i in 5:
			var u := i/4.0
			var edge := absf(u-0.5)*2.0
			var width := lerpf(0.34,0.25 if split else 0.032,t)
			var p := a.lerp(b,0.5+(u-0.5)*2.0*width)
			var notch := 0.17*(1.0-edge) if split else 0.05*edge
			p.y -= t*length - t*t*notch
			p += normal*t*(0.087 + 0.046*sin(4.8*u+index))
			var n := (normal + Vector3.UP*0.18 - a.direction_to(b)*t*0.37*cos(4.8*u+index)).normalized()
			m.point(p,n,dye,FLAG,Vector2(u,t),t*0.124)
			if i and j:
				_patch(m,5,1.0)
