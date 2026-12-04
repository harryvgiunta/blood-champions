extends RefCounted
## Castings for the five clone rites. Y is the wheel axle, -Z is the march.
## UV2.x: 0 glass, 1 foil, 2 cloth, 3 articulated leg glass. UV2.y keys
## the joined pieces so their faces stay together as the casting fractures.
const Atelier := preload("res://scripts/vfx/atelier.gd")
const FOIL := Color(0.54, 0.89, 0.94) # Also the cool danger pigment.
const DEEP := Color(0.065, 0.15, 0.23)
const BOTTLE := Color(0.12, 0.39, 0.44)
const PALE := Color(0.49, 0.73, 0.69)
const OXBLOOD := Color(0.40, 0.071, 0.11)
const BRONZE := Color(0.56, 0.33, 0.16)
const SILVER := Color(0.55, 0.63, 0.66)

static func surface(id: String) -> Mesh:
	match id:
		"counterwheels": return Atelier.mesh(&"mirror/wheel", _wheel)
		"returning_falx": return Atelier.mesh(&"mirror/falx", _falx)
		"glass_march": return Atelier.mesh(&"mirror/duellist", _duellist)
		"scissor_gates": return Atelier.mesh(&"mirror/palisade", _palisade)
		"gambler_tiles": return Atelier.mesh(&"mirror/lozenge", _lozenge)
	return null

# A section specifies height, transverse radii and fore/aft displacement.
# Use the loft for the smoothly polished surfaces, not the cut bevels.
static func _form(p: Atelier.Pen, o: Vector3, sections: Array, sides: int, ink: Color, tag: Vector2) -> void:
	var rings: Array[PackedVector3Array] = []
	for profile: Vector4 in sections:
		var ring := PackedVector3Array()
		for j in sides:
			var a := TAU * j / sides
			ring.append(o + Vector3(profile.y*sin(a), profile.x, profile.w+profile.z*cos(a)))
		rings.append(ring)
	p.loft(rings, ink, tag)

# A thick die-cut blank with tapered bevels on BOTH sides. Rim order around
# the plate is corrected against the supplied face normal, never the camera.
static func _blank(p: Atelier.Pen, rim: PackedVector3Array, axis: Vector3, depth: float, bevel: float, ink: Color, tag: Vector2) -> void:
	if (rim[1]-rim[0]).cross(rim[2]-rim[1]).dot(axis) < 0.0:
		rim = rim.duplicate()
		rim.reverse()
	var c := Vector3.ZERO
	for v in rim: c += v
	c /= rim.size()
	var front := axis * depth
	for i in rim.size():
		var a := rim[i]
		var b := rim[(i+1)%rim.size()]
		var u := a.lerp(c, bevel)
		var v := b.lerp(c, bevel)
		p.quad(a-front*0.45, b-front*0.45, b+front*0.45, a+front*0.45, ink.darkened(0.19), tag)
		p.quad(a+front*0.45, b+front*0.45, v+front, u+front, ink, tag)
		p.quad(b-front*0.45, a-front*0.45, u-front, v-front, ink, tag)
		p.tri(u+front, v+front, c+front*1.24, ink, tag)
		p.tri(v-front, u-front, c-front*1.24, ink, tag)

static func _wheel(p: Atelier.Pen) -> void:
	_form(p, Vector3.ZERO, [Vector4(-0.118,0.085,0.085,0), Vector4(-0.094,0.27,0.27,0), Vector4(-0.057,0.405,0.405,0), Vector4(-0.019,0.486,0.486,0), Vector4(0.019,0.486,0.486,0), Vector4(0.057,0.405,0.405,0), Vector4(0.094,0.27,0.27,0), Vector4(0.118,0.085,0.085,0)], 24, BOTTLE, Vector2(0,0.12))
	# Four broad clamps bite over the ground edge. Their backs and bellies
	# bulge beyond the crown; the scallops between them expose the lens.
	for i in 4:
		var turn := Basis(Vector3.UP, i*PI*0.5)
		var shell: Array[PackedVector3Array] = []
		for j in 7:
			var u := j/6.0
			var a := -0.58+1.15*u
			var d := turn * Vector3(cos(a),0,sin(a))
			var h := 0.046+0.035*sin(PI*u)
			var inner := 0.422-0.12*sin(PI*u)
			shell.append(PackedVector3Array([d*inner+Vector3.UP*h*1.32, d*0.448+Vector3.UP*h, d*0.523+Vector3.UP*h*0.33, d*0.523-Vector3.UP*h*0.33, d*0.448-Vector3.UP*h, d*inner-Vector3.UP*h*1.32]))
		p.loft(shell, BRONZE if i%2 else SILVER, Vector2(1,0.22+i*0.14))
	_form(p, Vector3.ZERO, [Vector4(-0.153,0.071,0.071,0),Vector4(-0.11,0.14,0.14,0),Vector4(0.11,0.14,0.14,0),Vector4(0.153,0.071,0.071,0)], 8, OXBLOOD, Vector2(0,0.89))

static func _falx(p: Atelier.Pen) -> void:
	# One swept wedge, not a drawing of two crescents. The thickest part is
	# near the heel; the inner grind almost meets at the recurved toe.
	var prev := PackedVector3Array()
	for j in 25:
		var u := j/24.0
		var a := lerpf(-2.24,2.07,u)
		var d := Vector3(sin(a),0,cos(a))
		var spine := Vector3(sin(a)*0.79,0.025*sin(PI*u),cos(a)*0.52-0.08)
		var width := 0.014+0.29*pow(maxf(0.0,sin(PI*u)),0.74)*(1.3-0.65*u)
		var h := 0.008+width*0.29
		var ring := PackedVector3Array()
		for k: Vector2 in [Vector2(0,0.35),Vector2(0.16,1),Vector2(0.56,0.82),Vector2(1,0.045),Vector2(1,-0.045),Vector2(0.56,-0.82),Vector2(0.16,-1),Vector2(0,-0.35)]:
			ring.append(spine - d*(width*k.x) + Vector3.UP*(h*k.y))
		var tag := Vector2(0,0.12+0.17*floorf(j/6.1))
		if j > 0:
			for i in 8:
				var next := (i+1)%8
				var metal := i in [2,3,4] or j in [4,5]
				var tint := SILVER if i in [2,3,4] else (BRONZE if metal else (DEEP if i==7 else BOTTLE))
				p.quad(prev[i],ring[i],ring[next],prev[next],tint,Vector2(1.0 if metal else 0.0,tag.y))
		if j == 0 or j == 24:
			for k in range(1,7):
				if j == 0: p.tri(ring[0],ring[k],ring[k+1],SILVER,tag)
				else: p.tri(ring[0],ring[k+1],ring[k],SILVER,tag)
		prev = ring

static func _duellist(p: Atelier.Pen) -> void:
	# A leaning suit of empty parade armour. Feet overlap the greaves; the
	# elbows are pulled in rather than flanking the figure with ghost swords.
	for s: float in [-1.0,1.0]:
		var hip := Vector3(0.145*s,0,0.02)
		var stride := s*0.25
		_form(p, hip, [Vector4(0.035,0.094,0.154,stride-0.055),Vector4(0.14,0.10,0.133,stride),Vector4(0.23,0.07,0.077,stride+0.018),Vector4(0.44,0.116,0.13,stride-0.033),Vector4(0.52,0.11,0.12,stride-0.045)], 8, DEEP,Vector2(3,0.5+0.14*s))
		_form(p, hip, [Vector4(0.415,0.085,0.10,stride-0.033),Vector4(0.53,0.117,0.135,stride-0.045),Vector4(0.81,0.139,0.144,0.055*s),Vector4(0.94,0.116,0.127,0)], 8, BOTTLE,Vector2(3,0.46+0.14*s))
		var shoulder := Vector3(s*0.307,0,-0.045)
		_form(p, shoulder, [Vector4(0.96,0.069,0.092,-0.17-s*0.085),Vector4(1.07,0.089,0.11,-0.13-s*0.08),Vector4(1.13,0.096,0.093,0.045),Vector4(1.35,0.098,0.108,0)],8, DEEP,Vector2(0,0.66+0.11*s))
		_form(p, shoulder, [Vector4(1.23,0.145,0.146,0),Vector4(1.32,0.146,0.166,-0.027),Vector4(1.42,0.091,0.11,-0.031)], 10, SILVER,Vector2(1,0.60+0.11*s))
	_form(p, Vector3.ZERO,[Vector4(0.76,0.217,0.149,0.067),Vector4(0.82,0.28,0.18,0.045),Vector4(1.04,0.188,0.146,0),Vector4(1.23,0.285,0.207,-0.039),Vector4(1.36,0.30,0.166,-0.071),Vector4(1.43,0.134,0.12,-0.097)],12,BOTTLE,Vector2(0,0.34))
	_form(p, Vector3.ZERO,[Vector4(1.40,0.12,0.112,-0.10),Vector4(1.49,0.14,0.15,-0.12),Vector4(1.61,0.166,0.188,-0.122),Vector4(1.72,0.14,0.152,-0.112),Vector4(1.79,0.05,0.08,-0.073)],10,SILVER,Vector2(1,0.87))
	_blank(p,PackedVector3Array([Vector3(-0.143,1.64,-0.232),Vector3(0,1.67,-0.31),Vector3(0.143,1.64,-0.232),Vector3(0.103,1.56,-0.25),Vector3(0,1.49,-0.283),Vector3(-0.103,1.56,-0.25)]),Vector3.FORWARD,0.023,0.22,DEEP,Vector2(0,0.87))
	_mantle(p)

static func _mantle(p: Atelier.Pen) -> void:
	var courses: Array[PackedVector3Array] = []
	for k in 6:
		var t := k/5.0
		var ring := PackedVector3Array()
		# Both surfaces of the cloth have the SAME pleats, closing into
		# a scalloped thick hem. The folds turn back around the shoulders.
		for j in 34:
			var front := j < 17
			var u := (j if front else 33-j)/16.0
			var x := u*2.0-1.0
			var fold := cos(PI*(5.5*u+0.25*t))
			var y := 1.396 - t*(1.06-0.12*x+0.075*fold)-0.066*x*x*(1.0-t)
			var z := lerpf(0.143,0.37,t)-x*x*(0.21-0.11*t)+(0.021+t*0.099)*fold
			ring.append(Vector3(x*(0.296+0.083*t)-t*t*0.061,y,z+(0.014 if front else -0.014)))
		courses.append(ring)
	# A pleated cap is not convex: stitch the two lips of each hem directly.
	p.loft(courses, OXBLOOD, Vector2(2,0.2),false)
	for j in 16:
		var top := courses[0]
		var hem := courses[-1]
		p.quad(top[j],top[j+1],top[32-j],top[33-j],OXBLOOD,Vector2(2,0.2))
		p.quad(hem[33-j],hem[32-j],hem[j+1],hem[j],OXBLOOD,Vector2(2,0.2))

static func _palisade(p: Atelier.Pen) -> void:
	# Three lapped, scarf-jointed leaves. Rectangular roots key into the
	# sill; alternate leaves cross in FRONT of their neighbour's shoulder.
	for i in 3:
		var x := (i-1)*0.401
		var sign_x := 1.0 if i%2==0 else -1.0
		var z := -0.052*sign_x
		var h := 1.28 if i!=1 else 1.44
		var rim := PackedVector3Array()
		for v: Vector2 in [Vector2(-0.19,0.11),Vector2(0.16,0.08),Vector2(0.25,h*0.77),Vector2(0.165,h),Vector2(-0.10,h-0.12),Vector2(-0.239,h*0.49)]:
			rim.append(Vector3(x+sign_x*v.x,v.y,z))
		_blank(p,rim,Vector3.FORWARD,0.051,0.18,BOTTLE if i!=1 else PALE,Vector2(0,0.27+0.25*i))
	var sill := PackedVector3Array([Vector3(-0.65,0.07,0),Vector3(0.65,0.07,0),Vector3(0.62,0.185,0),Vector3(-0.62,0.219,0)])
	_blank(p,sill,Vector3.FORWARD,0.096,0.12,BRONZE,Vector2(1,0.13))

static func _diamond(o: Vector3, r: float) -> PackedVector3Array:
	return PackedVector3Array([o+Vector3.RIGHT*r,o+Vector3.FORWARD*r,o+Vector3.LEFT*r,o+Vector3.BACK*r])

static func _lozenge(p: Atelier.Pen) -> void:
	# A full-footprint solid die bed remains in place when the inset turns
	# edge-on. Foil shows BETWEEN the nine cushions on each face.
	_blank(p,_diamond(Vector3.ZERO,1.0),Vector3.UP,0.043,0.079,DEEP,Vector2(0,0))
	_blank(p,_diamond(Vector3.ZERO,0.848),Vector3.UP,0.053,0.056,BRONZE,Vector2(1,0.14))
	for side: float in [-1.0,1.0]:
		for i in range(-1,2):
			for j in range(-1,2):
				var o := Vector3((i+j)*0.272,0.060*side,(i-j)*0.272)
				var tint := BOTTLE if (i+j)%2==0 else PALE
				_blank(p,_diamond(o,0.259),Vector3.UP,0.048,0.20,tint,Vector2(0,0.22+0.075*((i+1)*3+j+1)))

static func vapour() -> Mesh:
	return Atelier.mesh(&"mirror/crucible_smoke", _smoke)

static func _smoke(p: Atelier.Pen) -> void:
	# One folded curl of furnace smoke; its envelope contracts into the
	# endpoint rather than spilling splinters into a neighbouring lane.
	var rings: Array[PackedVector3Array] = []
	for j in 13:
		var u := j/12.0
		var a := u*4.6
		var r := (1.0-u)*0.43
		var o := Vector3(cos(a)*r,u-0.5,sin(a)*r)
		var ring := PackedVector3Array()
		for i in 9:
			var b := TAU*i/9.0
			var w := 0.025 + 0.32*sin(PI*u)
			ring.append(o + Vector3(cos(b)*w,-0.16*w*cos(b-a),sin(b)*w))
		rings.append(ring)
	p.loft(rings,DEEP)
