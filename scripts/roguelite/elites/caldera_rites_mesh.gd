extends RefCounted
## One cached, depth-writing surface per motif. Sections are in local metres;
## only the caller stretches a section to meet the surveyed ground.
const A = preload("res://scripts/vfx/atelier.gd")
const BASALT := Color(0.22, 0.18, 0.23)
const CLAST := Color(0.35, 0.25, 0.24)
const BRONZE := Color(0.56, 0.34, 0.21)
const ENAMEL := Color(0.83, 0.71, 0.51)
const LAVA := Color(0.99, 0.38, 0.10)
const BRINE := Color(0.64, 0.77, 0.29)

# A tapered casting with rounded-square sections. Curvature and section size
# are independent: a cutting face can overhang its heel without becoming a pin.
static func _casting(p: A.Pen, centers: PackedVector3Array, sizes: PackedVector2Array,
		ink: Color, tag := Vector2.ZERO, square := 0.66, sides := 10) -> void:
	var rows: Array[PackedVector3Array] = []
	for j in centers.size():
		var row := PackedVector3Array()
		for k in sides:
			var a := TAU * (k + 0.5) / sides
			var x := cos(a)
			var z := sin(a)
			row.append(centers[j] + Vector3(signf(x) * pow(absf(x), square) * sizes[j].x, 0,
				signf(z) * pow(absf(z), square) * sizes[j].y))
		rows.append(row)
	p.loft(rows, ink, tag)

# Surf cross-section: inner bank, swelling crown, overhanging nose, hollow
# under the lip and a hot foot. A transverse cut has two sides even edge-on.
static func _breaker(p: A.Pen, x0: float, x1: float, z0: float, height: float, seed: float) -> void:
	var profile := PackedVector2Array([Vector2(-0.23,0.02), Vector2(-0.26,0.29), Vector2(-0.23,0.57),
		Vector2(-0.17,0.80),Vector2(-0.05,0.96),Vector2(0.09,1.0),Vector2(0.21,0.92),
		Vector2(0.27,0.77),Vector2(0.24,0.66),Vector2(0.14,0.64),Vector2(0.075,0.74),
		Vector2(-0.005,0.67),Vector2(-0.025,0.49),Vector2(0.055,0.32),Vector2(0.19,0.15),Vector2(0.24,0.035)])
	var rows: Array[PackedVector3Array] = []
	for j in 21:
		var u := j / 20.0
		var taper := 0.055 + 0.945 * pow(sin(PI * clampf(u,0.0001,0.9999)),0.54)
		var h := height * taper * (0.82 + 0.16*cos(11.2*u+seed) + 0.12*sin(17.5*u-seed))
		var root := Vector3(lerpf(x0,x1,u),0.02,z0 + 0.07*sin(TAU*u + seed))
		var row := PackedVector3Array()
		for q in profile:
			row.append(root + Vector3(q.y * 0.12 * taper * sin(6.8*u-seed),q.y*h,
				q.x * taper + q.y * 0.065 * sin(8.9*u + seed)))
		rows.append(row)
	var tag := Vector2(1,seed)
	p.loft(rows,LAVA,tag,false)
	# A fan through the centre would bridge the re-entrant fold. Close only
	# the material in the cross-section, leaving the hollow under the nose.
	var cap := Geometry2D.triangulate_polygon(profile)
	for end in 2:
		var rim := rows[0 if end == 0 else rows.size()-1]
		for face in range(0,cap.size(),3):
			var a := rim[cap[face]]
			var b := rim[cap[face+1]]
			var c := rim[cap[face+2]]
			var flip := ((b-a).cross(c-a).x > 0.0) == (end == 0)
			p.tri(a,c if flip else b,b if flip else c,LAVA,tag)

static func front(p: A.Pen) -> void:
	_breaker(p,-1.0,0.44,-0.10,1.57,0.37)
	_breaker(p,-0.37,1.0,0.075,1.21,0.82)

# A shallow, swept heap of fines. The high side is rolled toward the vent;
# the other side runs out over the actual ground rather than outlining it.
static func _wash(p: A.Pen, start: Vector3, end: Vector3, width: float, ink: Color, seed: float) -> void:
	var side := (end-start).cross(Vector3.UP).normalized()
	var rows: Array[PackedVector3Array] = []
	for j in 7:
		var u := j/6.0
		var bulge := 0.09+0.91*sin(PI*u)
		var at := start.lerp(end,u) + side*(0.11*bulge*bulge)
		rows.append(PackedVector3Array([at+side*(width*bulge),at+side*(0.45*width*bulge)+Vector3.UP*(0.055*bulge),
			at-side*(width*bulge)+Vector3.UP*0.012,at-Vector3.UP*0.009]))
	p.loft(rows,ink,Vector2(10,seed))

# The windup is clinker shouldering up along the fault, not flame at full height.
static func bank(p: A.Pen) -> void:
	_wash(p,Vector3(-0.96,0.030,-0.16),Vector3(-0.17,0.030,-0.015),0.13,LAVA,0.18)
	_wash(p,Vector3(0.18,0.029,0.09),Vector3(0.94,0.029,0.14),0.086,BRONZE,0.71)
	for i in 5:
		var x := -0.79 + i * 0.39
		var base := Vector3(x,0.014,0.052*sin(1.9*i))
		_casting(p,PackedVector3Array([base,base+Vector3(0.0,0.049,0.014),base+Vector3(0.055,0.083,-0.045)]),
			PackedVector2Array([Vector2(0.18,0.10),Vector2(0.21,0.14),Vector2(0.11,0.062)]),CLAST,Vector2(5,i*0.16))

# One advected shelf with a vaulted upwind head. The underside hangs in folds
# rather than being the bottoms of a circle of balls. The lee stays open.
static func _shelf(p: A.Pen, base: Vector3, span: Vector3, seed: float) -> void:
	var rows: Array[PackedVector3Array] = []
	for j in 23:
		var u := j / 22.0
		var taper := 0.025+0.975*pow(sin(clampf(u,0.0001,0.9999)*PI),0.48)
		var ridge := Vector3((2.0*u-1.0)*span.x,0.095*cos(7.1*u+seed),0.28*sin(PI*u)+0.21*sin(5.4*u+seed))
		var row := PackedVector3Array()
		for k in 22:
			var a := TAU*k/22.0
			var lobe := 0.81+0.14*cos(3.0*a-9.4*u+seed)+0.065*cos(5.0*a+18.6*u+seed)
			var wave := 0.09*sin(2.0*a-13.0*u+seed)
			row.append(base+ridge+taper*Vector3(wave,span.y*lobe*sin(a),
				span.z*(lobe*cos(a)+0.13*sin(a)+0.17*cos(12.0*u+0.9*sin(a)))))
		rows.append(row)
	p.loft(rows,Color(0.46,0.49,0.42),Vector2(2,seed))

static func cloud(p: A.Pen) -> void:
	_shelf(p,Vector3(0,-0.10,-0.39),Vector3(2.08,0.66,1.28),0.31)
	_shelf(p,Vector3(-0.26,0.30,-0.56),Vector3(1.33,0.52,0.84),1.84)
	_shelf(p,Vector3(0.44,-0.16,0.37),Vector3(1.36,0.43,0.70),3.40)

# The same seed pairs each pendant with its landing. Shape is in metres;
# the shader only scales fall distance when there is a ceiling over the cast.
static func rain(p: A.Pen) -> void:
	for i in 26:
		var seed := fposmod(0.19+i*0.75488,1.0)
		var a := i*2.39996
		var pos := Vector3(cos(a),0,sin(a))*(2.01*sqrt((i+0.5)/26.0))
		var r := 0.052 + 0.050*seed
		var unit := Vector2(r,r*0.91)
		_casting(p,PackedVector3Array([pos,pos+Vector3.UP*r*0.50,pos+Vector3.UP*r*1.26,
			pos+Vector3(0.015,r*2.25,-0.012),pos+Vector3(0.031,r*3.2,-0.026)]),
			PackedVector2Array([unit*0.32,unit,unit*0.92,unit*0.46,unit*0.12]),BRINE,Vector2(3,seed),1.0,8)
		# A slightly hollow crown squashes into a dark wet coin. The top ring
		# curls back inwards before the cap, so there is a real impact lip.
		var rows: Array[PackedVector3Array] = []
		for ring in [Vector2(0.73,0.01),Vector2(1,0.12),Vector2(1.08,0.77),Vector2(0.77,0.65),Vector2(0.49,0.19)]:
			var row := PackedVector3Array()
			for j in 10:
				var ang := TAU*j/10.0
				var kick := 0.86+0.14*cos(3.0*ang+a)
				row.append(pos + r*Vector3(2.1*cos(ang)*ring.x*kick,ring.y*(1.8+1.25*sin(3.0*ang+a)),2.0*sin(ang)*ring.x*kick))
			rows.append(row)
		p.loft(rows,BRINE,Vector2(4,seed))

static func acid_mark(p: A.Pen) -> void:
	# Wind-scoured crescents sit just inside the committed 2.25 m footprint.
	for i in 8:
		var rows: Array[PackedVector3Array] = []
		for j in 7:
			var u := j/6.0
			var a := TAU*i/8.0+0.64*u
			var radial := Vector3(cos(a),0,sin(a))
			var spread := 0.015+0.14*sin(u*PI)
			var base := radial*(2.21-0.06*u)+Vector3.UP*0.035
			rows.append(PackedVector3Array([base+radial*0.025,base+Vector3.UP*(0.025+spread*0.18),
				base-radial*spread,base-Vector3.UP*0.022]))
		p.loft(rows,BRINE,Vector2(10,i/8.0))

static func stone(p: A.Pen) -> void:
	# Fresh lava is below the broken capstone, never an orange stroke ON it.
	var base := Vector3(0,0.008,0)
	_casting(p,PackedVector3Array([base,Vector3(-0.03,0.093,0),Vector3(0.045,0.16,-0.05)]),
		PackedVector2Array([Vector2(0.94,0.46),Vector2(0.99,0.48),Vector2(0.88,0.42)]),LAVA,Vector2(6,0))
	var footprint := PackedVector2Array([Vector2(-0.98,-0.54),Vector2(-0.23,-1.0),Vector2(0.73,-0.87),
		Vector2(1,-0.26),Vector2(0.80,0.31),Vector2(0.91,0.64),Vector2(-0.16,1.0),Vector2(-0.90,0.77)])
	for i in 3:
		var x := (i-1)*0.66
		var h := 0.27+0.065*cos(2.9*i)
		var rows: Array[PackedVector3Array] = []
		for ring in [Vector2(0.80,0.06),Vector2(0.98,0.36),Vector2(0.94,0.52),Vector2(1,0.63),Vector2(0.92,0.94),Vector2(0.73,1.0)]:
			var row := PackedVector3Array()
			for q in footprint:
				row.append(Vector3(x+q.x*0.35*ring.x+0.055*q.y+0.045*ring.y*sin(i*1.7),
					ring.y*(h+0.09*q.y*cos(i*2.6)+0.035*q.x),q.y*0.58*ring.x+0.06*sin(i*2.7)))
			rows.append(row)
		p.loft(rows,BASALT if i != 1 else CLAST,Vector2(5,i*0.37))

static func bell(p: A.Pen) -> void:
	_wash(p,Vector3(-0.80,0.038,-0.35),Vector3(-0.20,0.038,-0.48),0.15,BRONZE,0.43)
	_wash(p,Vector3(0.84,0.038,0.40),Vector3(0.22,0.038,0.56),0.13,BRONZE,0.90)
	# Two forked, load-bearing basalt piers. The throat and the clearance
	# around the hanging bronze are empty space all the way through.
	for side: float in [-1.0,1.0]:
		for end: float in [-1.0,1.0]:
			_casting(p,PackedVector3Array([Vector3(side*0.76,0.018,end*0.32),Vector3(side*0.76,0.11,end*0.32),
				Vector3(side*0.69,0.60,end*0.18),Vector3(side*0.65,1.48,end*0.075),Vector3(side*0.57,2.04,end*0.057)]),
				PackedVector2Array([Vector2(0.21,0.22),Vector2(0.20,0.20),Vector2(0.12,0.13),Vector2(0.093,0.085),Vector2(0.135,0.12)]),BASALT,Vector2(5,0.71))
	_casting(p,PackedVector3Array([Vector3.UP*1.99,Vector3.UP*2.10,Vector3.UP*2.22]),
		PackedVector2Array([Vector2(0.59,0.11),Vector2(0.70,0.16),Vector2(0.59,0.11)]),BRONZE)
	# A continuous section, inside crown -> deep mouth -> heavy turned lip ->
	# outer skin -> suspension. The endpoints close above, not across the mouth.
	var rows: Array[PackedVector3Array] = []
	for q in [Vector2(0.055,1.63),Vector2(0.215,1.52),Vector2(0.25,1.23),Vector2(0.34,0.96),
		Vector2(0.425,0.78),Vector2(0.484,0.74),Vector2(0.516,0.77),Vector2(0.525,0.85),Vector2(0.465,0.91),
		Vector2(0.39,0.97),Vector2(0.31,1.19),Vector2(0.295,1.48),Vector2(0.32,1.53),Vector2(0.30,1.62),
		Vector2(0.23,1.74),Vector2(0.12,1.79),Vector2(0.083,1.85),Vector2(0.087,2.10)]:
		var row := PackedVector3Array()
		for k in 20:
			var a := TAU*k/20.0
			var flute := 1.0+0.055*cos(5.0*a)*smoothstep(0.91,1.13,q.y)
			row.append(Vector3(cos(a)*q.x*flute,q.y,sin(a)*q.x*flute))
		rows.append(row)
	p.loft(rows,BRONZE,Vector2(7,0))
	_casting(p,PackedVector3Array([Vector3.UP*0.48,Vector3.UP*0.55,Vector3.UP*0.66,Vector3.UP*0.77,
		Vector3.UP*0.81,Vector3.UP*1.80]),PackedVector2Array([Vector2(0.07,0.07),Vector2(0.15,0.14),Vector2(0.18,0.17),
		Vector2(0.13,0.12),Vector2(0.052,0.05),Vector2(0.05,0.05)]),ENAMEL,Vector2(8,0))

static func chime(p: A.Pen) -> void:
	# The toll lifts a forward-facing pressure scarp, not a filled damage disc.
	var rows: Array[PackedVector3Array] = []
	for j in 7:
		var u := j/6.0
		var x := -1.0+2.0*u
		var h := 0.16+0.10*sin(PI*u)+0.044*sin(6.9*u)
		rows.append(PackedVector3Array([Vector3(x,0.025,-0.165),Vector3(x,h*0.70,-0.092),
			Vector3(x,h,0.01),Vector3(x,h*0.83,0.075),Vector3(x,0.042,0.145),Vector3(x,0.016,0.085)]))
	p.loft(rows,ENAMEL,Vector2(9,0))

static func jaw(p: A.Pen) -> void:
	# Four furnace pistons; blunt cutting tables overlap their sockets. Leave
	# the air channels open between housings, including from directly above.
	for i in 4:
		var z := -1.19+i*0.79
		var lift := 0.085*sin(i*2.61)
		_casting(p,PackedVector3Array([Vector3(-0.075,0.025,z),Vector3(-0.075,0.14,z),Vector3(-0.15,0.29,z),
			Vector3(-0.17,0.49+lift,z),Vector3(-0.12,0.58+lift,z)]),PackedVector2Array([Vector2(0.31,0.23),Vector2(0.33,0.30),
			Vector2(0.25,0.26),Vector2(0.24,0.30),Vector2(0.18,0.22)]),BASALT,Vector2(5,i*0.2))
		_casting(p,PackedVector3Array([Vector3(-0.095,0.46+lift,z),Vector3(-0.08,0.61+lift,z),Vector3(-0.02,0.69+lift,z)]),
			PackedVector2Array([Vector2(0.20,0.21),Vector2(0.23,0.22),Vector2(0.16,0.17)]),BRONZE)
		_casting(p,PackedVector3Array([Vector3(0.01,0.58+lift,z),Vector3(0.08,0.72+lift,z),Vector3(0.19,0.83+lift,z),
			Vector3(0.32,0.87+lift,z+0.025),Vector3(0.39,0.90+lift,z+0.04)]),PackedVector2Array([Vector2(0.17,0.16),Vector2(0.22,0.21),
			Vector2(0.26,0.24),Vector2(0.23,0.22),Vector2(0.14,0.15)]),ENAMEL,Vector2(11,i*0.2))

static func tracks(p: A.Pen) -> void:
	# Two scuffed guides, never a stripe through the open escape slot.
	for side: float in [-1.0,1.0]:
		for i in 3:
			var x := 0.14+i*0.34
			var base := Vector3(x,0.023,side*1.34)
			_casting(p,PackedVector3Array([base,base+Vector3(-0.025,0.037,0),base+Vector3(0.048,0.07,-side*0.024)]),
				PackedVector2Array([Vector2(0.14,0.115),Vector2(0.12,0.14),Vector2(0.055,0.077)]),BRONZE,Vector2(10,i/3.0))
