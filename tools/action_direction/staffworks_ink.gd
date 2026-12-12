extends RefCounted
## Staff performances. All distances in socket metres except the ray's axial coordinate.
const Pen = preload("res://tools/action_direction/ink_pen.gd")
const IRON := Color("432c31")
const SLAG := Color("792e24")
const LAVA := Color("ff6826")
const GILT := Color("ffd477")
const WHITE := Color("fff1c5")
const SOOT := Color("40353ce0")
const HUSK := Color("291f35")
const LEAF := Color("454053")
const SPORE := Color("b4ff76")
const SAP := Color("40c47f")
const BONE := Color("eee1bc")
const CORTEX := Color("9f836a")
const MARROW := Color("bd0b32")
const CRIMSON := Color("fc1439")
const COLD := Color("57dfff")
const GLACIER := Color("257ac9")
const BRASS := Color("4cc53a")
const PATINA := Color("21643e")
const SKY := Color("c1ff8f")


static func bake(book: Dictionary) -> void:
	_fireball(book)
	_cinder_lance(book)
	_fire_ray(book)
	_grave_bloom(book)
	_bone_spear(book)
	_splinter_bolt(book)
	_orrery_seed(book)


# Cross section in the missile plane, or in the contact plane (+Y is normal).
static func _wheel(a: float) -> Vector3:
	return Vector3(cos(a), sin(a), 0)


static func _fan(a: float) -> Vector3:
	return Vector3(cos(a), 0, sin(a))


# A folded solid with unequal slopes, a knife edge and two pointed ends. The
# off-axis knee sets the curve. Width and depth vectors are half extents.
static func _keel(p, root: Vector3, knee: Vector3, tip: Vector3, width: Vector3,
		depth: Vector3, skin: Color, edge: Color, heat: float) -> void:
	var ring := PackedVector3Array([knee + width, knee + depth, knee - width, knee - depth * 0.55])
	for i in 4:
		var a := ring[i]
		var b := ring[(i + 1) % 4]
		p.face(root, b, a, skin.darkened(0.12) if i > 1 else skin, heat * 0.7)
		p.face(a, b, tip, edge if i == 1 else skin, heat)


static func _sphere_point(t: float, a: float) -> Vector3:
	return Vector3(cos(t) * cos(a), sin(t), cos(t) * sin(a))


# Broken clinker floes: glowing continuous melt underneath an offset skin of
# bevel-like inset plates. Drifting plates reveal more melt as the load swells.
static func _magma(p, at: Vector3, r: float, swell: bool) -> void:
	for row in 5:
		for col in 9:
			var a := TAU * col / 9.0 + 0.22 * sin(row * 1.9)
			var b := TAU * col / 9.0 + 0.22 * sin((row + 1) * 1.9)
			var step_a := TAU / 9.0
			var lo := -PI / 2 + PI * row / 5.0
			var hi := lo + PI / 5.0
			var u := _sphere_point(lo, a)
			var v := _sphere_point(lo, a + step_a)
			var w := _sphere_point(hi, b + step_a)
			var x := _sphere_point(hi, b)
			var n := (u + v + w + x).normalized()
			var base := r * (0.76 if swell else 0.91)
			p.motion(n * r * 0.20 if swell else Vector3.ZERO)
			if row != 0:
				p.face(at + u*base, at + v*base, at + w*base, GILT, 1.0)
			if row != 4:
				p.face(at + u*base, at + w*base, at + x*base, LAVA.lightened(0.16), 0.9)
			var ridge := n * base * (1.14 + 0.05 * sin(col * 7.8 + row))
			var verts := PackedVector3Array([u, v, w, x])
			for j in 4:
				if (j == 0 and row == 0) or (j == 2 and row == 4):
					continue
				var e := n.lerp(verts[j], 0.83) * base * 1.035
				var f := n.lerp(verts[(j+1)%4], 0.83) * base * 1.035
				p.face(at+e, at+f, at+ridge, SLAG.lerp(LAVA, 0.23 + 0.15*sin(col + row + j)), 0.3)
	p.motion()


# Molten flow has a rounded belly that pinches down to a tail. Sweep a
# scalloped section along a bent axis; there is no flat fin at any view angle.
static func _melt(p, start: Vector3, end: Vector3, bend: Vector3, radius: float, seed_angle: float, crust: Color, melt: Color) -> void:
	var axis := start.direction_to(end)
	var u := axis.cross(Vector3.RIGHT if absf(axis.x) < 0.8 else Vector3.BACK).normalized()
	var v := axis.cross(u)
	var prev := PackedVector3Array()
	for row in 5:
		var t := (row+1)/6.0
		var r := radius*pow(sin(PI*pow(t,0.69)),0.67)
		var c := start.lerp(end,t)+bend*sin(PI*t)
		var ring := PackedVector3Array()
		for j in 8:
			var a := TAU*j/8.0+0.19*sin(seed_angle+t*3.0)
			var lobes := 1.0+0.15*cos(3*a+seed_angle+2.9*t)+0.08*sin(2*a-3.4*t)
			ring.append(c+(u*cos(a)+v*sin(a))*r*lobes)
		for j in 8:
			var k := (j+1)%8
			var skin := crust.lerp(melt,0.5+0.5*cos(TAU*j/8.0+seed_angle-t*2.65))
			if row == 0:
				p.face(start,ring[k],ring[j],skin,0.68)
			else:
				p.face(prev[j],prev[k],ring[k],skin,0.58)
				p.face(prev[j],ring[k],ring[j],skin,0.58)
			if row == 4:
				p.face(ring[j],ring[k],end,skin,0.63)
		prev = ring


static func _fireball(book: Dictionary) -> void:
	var p = Pen.page(book, "fireball/load", "hand", 0.50, true)
	# A palm-sized seed hovers forward of the wrist. Accretion is seen in the
	# air around the seed, not by enlarging an opaque ball over both hands.
	var palm := Vector3(-0.04,0.13,-0.17)
	_magma(p,palm,0.126,true)
	for i in 6:
		var a := i*2.40
		var d := _wheel(a)
		var side := _wheel(a+PI/2)
		var start := palm+d*(0.30+0.06*sin(i))+Vector3.FORWARD*0.07
		p.motion(-d*0.19+side*0.036,side*0.10,0.025*(i%3),1.0)
		p.stroke(PackedVector3Array([start+side*0.105+d*0.04,start,start-side*0.073-d*0.045,start-side*0.080-d*0.082]),0.036,Color("ffbb888f"),Vector3.BACK,0.4)
		p.shard(start-side*0.073-d*0.045,side+d,0.044,0.022,GILT,0.72)
	p.finish()

	# A few beads of overflow hang in the scoop's plane as the wrist departs.
	p = Pen.page(book,"fireball/cast","staff",0.31)
	for i in 4:
		var d := _wheel(-2.5+i*0.66)
		var end := d*(0.30+0.05*i)+Vector3.BACK*(0.14+0.05*i)
		p.motion(d*0.13+Vector3(0.07,-0.17,0.16),Vector3.UP*0.14,0.015*i,0.9)
		_melt(p,d*0.11,end,_wheel(-1.4+i*0.66)*0.07,0.054+0.014*sin(i),float(i),LAVA,GILT)
	p.finish()

	p = Pen.page(book,"fireball/flight","missile",0.64,true)
	var core := Vector3.BACK*0.36
	_magma(p,core,0.36,false)
	# Overlapping rolls of boiling melt. These are already full-bodied in
	# the first 0.2 s, before a short shot can reach the rehearsal pier.
	for i in 6:
		var a := i*2.39996
		var d := _wheel(a)
		var side := _wheel(a+PI/2)
		var shoulder := core+d*0.19-Vector3.BACK*0.20
		var end := core+_wheel(a+0.94)*(0.22+0.09*sin(i))+Vector3.BACK*(0.70+0.39*absf(cos(i)))
		p.motion(Vector3.BACK*0.21-d*0.04,side*0.12)
		_melt(p,shoulder,end,d*0.23+side*0.12,0.145+0.039*sin(i*3.2),a,Color("c24418"),GILT)
		if i%2==0:
			p.motion(Vector3(0,-0.22,0.24)+side*0.04)
			_melt(p,end+Vector3.DOWN*0.14,end+Vector3.BACK*0.16+Vector3.UP*0.17,side*0.03,0.066,a,LAVA,GILT)
	# Gray-brown fringe, soot-black interior and a rusty illuminated base.
	# Vary transverse positions: broadside is a rolling plume; looking down
	# the shot the smoke still breaks the hot head's silhouette to one side.
	for j in 4:
		var c := Vector3(0.18*sin(1.8*j),0.14+j*0.13,0.69+j*0.47)
		var radius := 0.93+0.19*j
		p.motion(Vector3(0.11,0.21,0.28),Vector3.RIGHT*0.09*cos(j))
		p.puff(c+Vector3(0.16,0.18,0.10),radius*1.13,Color("705b53fa"))
		p.puff(c+Vector3(-0.17,0.04,-0.08),radius,Color("312c2dfb"))
		p.puff(c+Vector3(0.06,-0.075,-0.16),radius*0.80,Color("8f412cf2") if j<2 else SOOT)
	p.finish()

	p = Pen.page(book, "fireball/pass", "contact", 0.24)
	for i in 5:
		var d := _fan(i*2.40)
		p.motion(d*0.30 + Vector3.UP*0.20)
		p.shard(d*0.09+Vector3.UP*0.05, d+Vector3.UP, 0.16, 0.06, LAVA, 0.65)
	p.finish()

	# Impact has a root, a compressed rolling head, and a smoke tail. It
	# exhausts along the surface normal first, THEN spills along the face;
	# there is no doughnut of leaves. +Z hangs down on the frontal pier.
	p = Pen.page(book,"fireball/impact","contact",0.84)
	var root := Vector3.UP*0.035
	for i in 6:
		var d := _fan(i*2.39996)
		var side := _fan(i*2.39996+PI/2)
		var thrust := Vector3.UP*(0.68+0.14*i)+d*(0.43+0.24*sin(i*1.7))
		p.motion(Vector3.UP*0.22+d*0.26,side*0.16,0.013*(i%3),0.62+0.027*i)
		_melt(p,root+d*0.06,thrust,Vector3.UP*0.22+d*0.19,0.26+0.11*absf(sin(i*1.8)),1.3*i,Color("d2491c"),GILT)
		p.puff(thrust-d*0.10,0.78+0.21*sin(i),Color("ff903bef"))
	# Ballistic ropes tear into incandescent drops whose bulb leads the thin
	# neck. Only the furthest drops reach the fringe of the three-metre hit.
	for i in 9:
		var d := _fan(i*2.39996+0.50)
		var stem := root+d*(0.22+0.17*sin(i))+Vector3.UP*(0.16+0.045*(i%4))
		var fall := d*(0.53+0.22*sin(i))+Vector3.BACK*0.82+Vector3.UP*0.19
		var radius := 0.065+0.045*absf(sin(2.7*i))
		p.motion(fall+d*0.47,d*0.33+Vector3.UP*(0.42+0.19*sin(i)),0.04+0.024*(i%5),0.88+0.02*(i%4))
		_melt(p,stem+fall*0.32,stem-fall*0.09,Vector3.UP*0.055,radius,1.8*i,Color("c5441c"),GILT)
		if i%3==0:
			p.puff(stem+fall*0.24,radius*3.2,Color("ff9049cf"))
	# A heavy, uneven cauliflower of soot rises behind the jet on the wall.
	# Keep the lightest part of each roll on the hot, proximal side.
	for j in 5:
		var c := root+Vector3(sin(j*2.6)*0.16,0.20+0.11*j,-0.13*j)
		var drift := Vector3(0.46*sin(j*2.4),0.30+0.14*j,-0.30-0.16*j)
		var size := 0.89+0.17*j
		p.motion(drift,Vector3.UP*0.31,0.035*j,1.0)
		p.puff(c+Vector3(0.20,0.07,-0.12),size*1.20,Color("77625ade"))
		p.puff(c+Vector3(-0.19,0.04,0.03),size,Color("363135f3"))
		p.puff(c+Vector3(0.08,0.11,0.21),size*0.79,Color("974a32e5") if j<2 else SOOT)
	p.finish()


static func _cinder_lance(book: Dictionary) -> void:
	var p = Pen.page(book, "cinder_lance/load", "staff", 0.26, true)
	# Four clamping faces on the 15 cm fork. The die necks down to one point.
	for i in 4:
		var d := _wheel(PI*0.25+i*PI*0.5)
		p.motion(-d*0.085, Vector3.BACK*0.085)
		_keel(p, d*0.17+Vector3.BACK*0.28, d*0.14+Vector3.BACK*0.09, d*0.09+Vector3.FORWARD*0.24, _wheel(i*PI*0.5+0.75*PI)*0.063, d*0.034, LAVA, WHITE, 0.85)
	p.finish()

	p = Pen.page(book, "cinder_lance/cast", "staff", 0.29, true)
	for i in 19:
		var d := _wheel(i*2.4)
		var jet := (d*(0.4+0.26*sin(i*3.7))+Vector3.BACK*0.52).normalized()
		p.motion(jet*(0.31+0.22*cos(i))+Vector3.DOWN*0.08, Vector3.UP*0.12, 0.014*(i%5), 1.0)
		p.spark(d*0.08+jet*0.07, jet, 0.16+0.16*absf(sin(i)), 0.021+0.014*(i%2), WHITE if i%3==0 else LAVA)
	p.finish()

	p = Pen.page(book, "cinder_lance/flight", "missile", 0.67, true)
	# Every element shares the missile axis. Three fine cross sections leave
	# clear space between collars rather than outlining another body.
	for i in 3:
		var centre := Vector3.BACK*(0.36+i*0.49)
		p.motion(Vector3.BACK*0.075)
		p.hoop(centre,Vector3.BACK,0.074+0.012*i,0.012,Color("ff895bbb"))
	p.motion()
	_keel(p,Vector3.ZERO,Vector3.BACK*0.55,Vector3.BACK*1.93,Vector3.UP*0.043,Vector3.RIGHT*0.043,WHITE,WHITE,0.96)
	p.finish()

	# A pierce leaves only a hot burr. Arrested metal throws the full weld fan.
	for stop: bool in [false, true]:
		p = Pen.page(book, "cinder_lance/impact" if stop else "cinder_lance/pass", "contact", 0.34 if stop else 0.19)
		p.hoop(Vector3.UP*0.018, Vector3.UP, 0.11 if stop else 0.085, 0.028, LAVA)
		for i in (16 if stop else 5):
			var d := (_fan(i*2.39996)+Vector3.UP*(0.45+0.37*sin(i))).normalized()
			p.motion(d*(0.64 if stop else 0.26), Vector3.UP*0.12, 0.01*(i%3), 1.0)
			p.spark(Vector3.UP*0.05+d*0.065, d, 0.29 if stop else 0.13, 0.023, WHITE if i%4==0 else LAVA)
		p.finish()


static func _fire_ray(book: Dictionary) -> void:
	# Recoil vents peel to the far side BEFORE they stream back. Only small
	# broken-off embers reach shoulder depth; no luminous curtain at the grip.
	var p = Pen.page(book,"fire_ray/beam","staff",0.68,true)
	for i in 4:
		var foot := Vector3(0.11+0.02*i,0.025*i,0.05)
		var lip := Vector3(0.38+0.07*i,0.10+0.042*i,0.13+0.014*i)
		var ember := Vector3(0.63+0.11*i,0.17+0.08*i,0.45+0.09*i)
		p.motion(Vector3(0.12,0.07,0.15),Vector3.UP*0.046,0.04*i,0.70+0.065*i)
		_melt(p,foot,lip,Vector3.UP*0.047,0.047,i*1.91,LAVA,GILT)
		p.motion(Vector3(0.21,0.07,0.51),Vector3.UP*0.095,0.06+0.055*i,1.0)
		p.stroke(PackedVector3Array([lip,lip.lerp(ember,0.5)+Vector3.RIGHT*0.052,ember]),0.047,Color("f48a48dc"),Vector3.UP,0.60)
		p.spark(ember+Vector3.RIGHT*0.06,Vector3(0.42,0.11,0.87),0.14,0.028,GILT)
	p.finish()

	p = Pen.page(book, "fire_ray/beam@brace", "support", 2.40, true)
	# Two offset stress fractures starting under the braced stance, not a seal.
	for h: float in [-1.0, 1.0]:
		var heel := Vector3(0.085*h,0.024,0.04*h)
		var knee := heel+Vector3(0.21*h,0,0.19)
		var points := PackedVector3Array([heel,knee,knee+Vector3(0.14*h,0,0.017),knee+Vector3(0.22*h,0,0.22),knee+Vector3(0.41*h,0,0.31)])
		p.stroke(points,0.098,IRON,Vector3.UP,0.05)
		p.stroke(PackedVector3Array([heel+Vector3.UP*0.006,knee+Vector3.UP*0.006,points[2]+Vector3.UP*0.006,points[3]+Vector3.UP*0.006]),0.049,LAVA,Vector3.UP,0.61)
		p.stroke(PackedVector3Array([knee,knee+Vector3(-0.07*h,0,0.16),knee+Vector3(-0.04*h,0,0.34)]),0.044,SLAG,Vector3.UP,0.24)
	p.finish()

	p = Pen.page(book, "fire_ray/ray", "ray", 2.40, true)
	# Cross sections share a centre line. Mantle first, orange penumbra next,
	# white column last: no crossing strakes to subdivide the white into lozenges.
	# No cap/geometry outside the real interval, even when the muzzle meets cover.
	var radii := PackedFloat32Array([0.313,0.235,0.143])
	var colors := PackedColorArray([Color("cb362a"),Color("ff9139"),WHITE])
	for layer in 3:
		for s in 16:
			var t := s/16.0
			var u := (s+1)/16.0
			var offset := Vector3(0.012*sin(11.0*t),0.018*sin(10.0*t+0.3),-t)
			var next := Vector3(0.012*sin(11.0*u),0.018*sin(10.0*u+0.3),-u)
			var r := radii[layer]*(1.0+0.054*cos(t*23.0+layer))
			var rr := radii[layer]*(1.0+0.054*cos(u*23.0+layer))
			for lane in 9:
				var d := _wheel(TAU*lane/9.0)
				var e := _wheel(TAU*(lane+1)/9.0)
				var skin := colors[layer].darkened(0.075*(1.0+cos(lane*0.73))) if layer==0 else colors[layer]
				p.face(offset+d*r,offset+e*r,next+e*rr,skin,0.86)
				p.face(next+e*rr,next+d*rr,offset+d*r,skin,0.86)
				if s==15:
					p.face(next,next+e*rr,next+d*rr,skin,0.72)
	p.finish()

	p = Pen.page(book, "fire_ray/interrupt", "staff", 0.42)
	for i in 4:
		var drift := Vector3(0.12*sin(i*2.4),0.31+0.046*i,0.02*i)
		p.motion(drift,Vector3.RIGHT*0.09,i*0.023,1.0)
		p.puff(Vector3(0.09*sin(i),0.058*i,-0.070*i),0.49+0.095*i,Color("82736ad9") if i%2==0 else Color("443d41df"))
	p.finish()


# Capsule like an inverted poppy head: glossy black valves meet over a
# luminous green seed. The shut valves lift away from the kernel on load.
static func _pod(p, pos: Vector3, r: float, rising: bool) -> void:
	p.motion(Vector3.UP*0.12 if rising else Vector3.ZERO)
	p.shard(pos, Vector3.UP, r*2.3, r*1.14, SAP, 0.62)
	for i in 7:
		var d := _fan(i*TAU/7.0+0.22)
		var side := _fan(i*TAU/7.0+0.22+PI*0.5)
		p.motion(Vector3.UP*0.12+d*r*0.12 if rising else Vector3.ZERO, d*r*0.10)
		_keel(p,pos-Vector3.UP*r*1.4+d*r*0.09,pos+d*r*0.91,pos+Vector3.UP*r*1.2+d*r*0.30,side*r*0.46,d*r*0.25,HUSK,LEAF,0.09)
		p.tube(PackedVector3Array([pos+d*r*0.45-Vector3.UP*r*0.9,pos+d*r*1.17,pos+d*r*0.55+Vector3.UP*r*0.88]), r*0.052, SAP, 0.52)
		p.shard(pos+d*r*0.30+Vector3.UP*r*1.16,d+Vector3.UP, r*0.47,r*0.10,SPORE,0.65)
	p.motion()


static func _grave_bloom(book: Dictionary) -> void:
	var p = Pen.page(book, "grave_bloom/load", "left_hand", 0.34, true)
	var cup := Vector3(-0.14,0.18,-0.21)
	_pod(p,cup,0.127,true)
	for i in 5:
		var d := _fan(i*2.4)
		p.motion(Vector3.DOWN*(0.13+0.065*sin(i))+d*0.04,d*0.02,(i%3)*0.06,1.0)
		p.shard(cup+d*0.10-Vector3.UP*0.085,Vector3.UP,0.066,0.023,LEAF,0.06)
		if i%2==0:
			p.puff(cup+d*0.08-Vector3.UP*0.09,0.13,Color("58645788"))
	p.finish()

	# Free palm turns out and retreats; the casting print hangs a moment
	# rather than riding the hand back over the recoiling undertaker.
	p = Pen.page(book, "grave_bloom/cast", "left_hand", 0.51)
	for i in 7:
		var d := _wheel(i*2.39996)
		var twist := _wheel(i*2.39996+0.9)
		var pos := cup+Vector3.FORWARD*0.09
		p.motion(twist*0.20+Vector3.FORWARD*0.36,Vector3.UP*0.19,0.06+0.024*(i%4),0.88+0.02*(i%3))
		_keel(p,pos+d*0.09,pos+d*0.16,pos+twist*0.27+Vector3.FORWARD*0.08,_wheel(i*2.39996+PI*0.5)*0.063,Vector3.BACK*0.035,HUSK,LEAF,0.15)
		p.shard(pos+twist*0.22,d,0.075,0.041,SPORE,0.72)
	p.finish()

	p = Pen.page(book, "grave_bloom/flight", "missile", 1.04, true)
	_pod(p,Vector3.BACK*0.30,0.32,false)
	for i in 12:
		var a := i*0.87
		var d := _wheel(a)
		var bulb := d*(0.23+0.012*i)+Vector3.BACK*(0.49+i*0.108)
		p.motion(Vector3.BACK*0.17+Vector3.DOWN*0.13,_wheel(a+1.4)*0.09)
		p.tube(PackedVector3Array([bulb-d*0.09-Vector3.BACK*0.08,bulb-Vector3.BACK*0.04,bulb]),0.016,SAP,0.29)
		p.shard(bulb,Vector3.BACK,0.11,0.056,SPORE,0.69)
		if i%3==0:
			p.puff(bulb+Vector3.DOWN*0.11, 0.35+i*0.031, Color("505c599e"))
	p.finish()

	p = Pen.page(book,"grave_bloom/pass","contact",0.32)
	for i in 6:
		var d := _fan(2.4*i)
		p.motion(d*0.28+Vector3.UP*0.26,Vector3.UP*0.11)
		p.shard(d*0.10+Vector3.UP*0.04,d+Vector3.UP,0.09,0.056,SPORE,0.54)
	p.finish()

	# Outer black corolla splits first; the staggered spore heads lift and
	# spiral out of it. No plane, no decal, no assumed horizontal impact.
	p = Pen.page(book,"grave_bloom/impact","contact",0.96)
	for i in 11:
		var a := TAU*i/11.0
		var d := _fan(a)
		var side := _fan(a+PI/2)
		var reach := 1.28+0.38*sin(i*2.7)
		p.motion(d*reach, Vector3.UP*(0.64+0.24*cos(i)), 0, 0.82)
		_keel(p,d*0.12+Vector3.UP*0.08,d*0.58+Vector3.UP*0.28,d*1.10+Vector3.UP*0.66+side*0.34,side*0.27,Vector3.UP*0.14,HUSK,LEAF,0.1)
		for j in 3:
			var dir := _fan(a+j*0.15)
			var pos := dir*(0.25+j*0.23)+Vector3.UP*(0.17+0.13*j)
			p.motion(_fan(a+0.65)*(1.10+j*0.43)+Vector3.UP*(0.42+j*0.12), side*0.38+Vector3.UP*0.46, 0.05*j+0.014*(i%3), 1.0)
			p.shard(pos,side+Vector3.UP,0.13+0.04*j,0.074-j*0.009,SPORE if j==2 else SAP,0.64)
			if j==0:
				p.puff(pos,0.59,Color("689075af"))
	# Split spore sacs shed two low currents across the struck face. They
	# have no ground projection: on the frontal pier +Z is down the stone.
	for h: float in [-1.0,1.0]:
		for i in 4:
			var pos := Vector3(h*(0.14+0.12*i),0.17+0.07*sin(i),0.06+0.07*i)
			var slide := Vector3(h*(0.30+0.17*i),0.08,0.38+0.17*i)
			p.motion(slide,Vector3(h*0.17,0.22,0.04),0.11+0.037*i,1.0)
			p.puff(pos,0.72+0.12*i,Color("59645de0"))
			p.puff(pos+Vector3(h*0.09,0.045,0.12),0.50+0.08*i,Color("88ab79ae"))
	p.finish()

	# Bridge selects this page only for confirmed floor terrain; never project
	# a skirt down from a struck unit/vertical pier. Stay within the 4 m bloom.
	p = Pen.page(book,"grave_bloom/impact@fog","contact",1.07)
	for i in 12:
		var d := _fan(i*2.39996)
		p.motion(d*(1.24+0.75*absf(sin(i))), _fan(i*2.39996+PI/2)*0.28, 0.07+0.022*(i%4), 1.0)
		p.puff(d*0.47+Vector3.UP*0.21,0.83+0.24*sin(i*1.8),Color("6576639b"))
	p.finish()


# One ossified barb. Its honey-coloured cut and chalk cutting surface are
# different faces; the offset tip points back along the line of the cast.
static func _barb(p, pos: Vector3, d: Vector3, size: float) -> void:
	var side := Vector3.BACK.cross(d).normalized()
	_keel(p, pos+Vector3.FORWARD*size*0.47, pos+d*size*0.34, pos+d*size+Vector3.BACK*size*1.28, side*size*0.27, Vector3.BACK*size*0.37, BONE, CORTEX, 0.21)


static func _bone_spear(book: Dictionary) -> void:
	var p = Pen.page(book,"bone_spear/load","staff",0.46,true)
	# Paired fragments start off-line and run onto the spine in order, like
	# knuckles locking together. Never wrap the casting head in a face-level halo.
	for i in 6:
		var d := _wheel(i*PI*0.90+0.24)
		var gap := d*(0.17+0.034*i)+Vector3.BACK*0.09
		var joint := Vector3.BACK*(-0.46+i*0.132)
		p.motion(-gap, d*0.065, i*0.045, 0.72+i*0.042)
		_barb(p,joint+gap,d,0.15+i*0.008)
		p.shard(joint+gap,Vector3.BACK,0.16,0.083,CORTEX,0.18)
	p.motion(Vector3.ZERO,Vector3.ZERO,0.28,1.0)
	p.tube(PackedVector3Array([Vector3.FORWARD*0.58,Vector3.BACK*0.34]),0.039,CRIMSON,0.67)
	p.finish()

	p = Pen.page(book,"bone_spear/cast","staff",0.32)
	# Exposed marrow curls back between the newly seated bone plates.
	for i in 5:
		var a := TAU*i/5.0
		var d := _wheel(a)
		var side := _wheel(a+PI/2)
		p.motion(d*0.14+Vector3.BACK*0.28, side*0.14, 0,0.90)
		_keel(p,Vector3.FORWARD*0.25+d*0.04,d*0.15+Vector3.BACK*0.12,_wheel(a+0.65)*0.31+Vector3.BACK*(0.46+0.09*i),side*0.08,d*0.048,CRIMSON,MARROW,0.75)
	p.finish()

	p = Pen.page(book,"bone_spear/flight","missile",0.75,true)
	# Long asymmetric whalebone profile, dark medullary canal, alternating
	# reverse teeth. No projectile extends in front of its simulated nose.
	_keel(p,Vector3.ZERO,Vector3.BACK*0.56,Vector3.BACK*1.64,Vector3.RIGHT*0.135,Vector3.UP*0.10,BONE,CORTEX,0.35)
	p.tube(PackedVector3Array([Vector3(0,0.037,0.23),Vector3(0.015,0.103,0.56),Vector3(0.01,0.033,1.58)]),0.022,MARROW,0.08)
	for i in 7:
		var d := _wheel(i*PI*0.87)
		var node := Vector3.BACK*(0.42+0.143*i)
		_barb(p,node,d,0.25-i*0.016)
		p.tube(PackedVector3Array([node-d*0.078,node+Vector3.BACK*0.042,node+d*0.09]),0.028,CRIMSON,0.57)
	for i in 5:
		var d := _wheel(i*2.4)
		var chip := Vector3.BACK*(1.53+i*0.17)+d*0.12
		p.motion(Vector3.BACK*0.15+d*0.06,-d*0.048)
		p.shard(chip,Vector3.BACK+d*0.27,0.17+0.027*i,0.044,BONE,0.27)
		if i%2==0:
			p.puff(chip-Vector3.UP*0.07,0.30+i*0.035,Color("b0113485"))
	p.finish()

	p = Pen.page(book,"bone_spear/pass","contact",0.26)
	# Tooth and marrow stripped from the moving point, not a radial blast.
	for h: float in [-1.0,1.0]:
		var d := Vector3(h,0.68,0.23*h).normalized()
		p.motion(d*0.24,Vector3.UP*0.07)
		p.shard(Vector3.UP*0.09+d*0.07,d,0.24,0.052,BONE,0.22)
	p.puff(Vector3.UP*0.10,0.24,Color("d61439b5"))
	p.finish()

	p = Pen.page(book,"bone_spear/impact","contact",0.50)
	# Nose lodges, ribs shear off the upper haft and curl away; point-sized hit.
	_keel(p,Vector3.UP*0.016,Vector3.UP*0.26,Vector3(0.10,0.73,0.04),Vector3.RIGHT*0.105,Vector3.BACK*0.082,BONE,CORTEX,0.24)
	for i in 6:
		var d := _fan(2.39996*i)
		p.motion(d*(0.24+0.05*(i%3))+Vector3.UP*0.24,Vector3.UP*0.19,0.025*i,1.0)
		_keel(p,Vector3.UP*0.14,Vector3.UP*0.25+d*0.065,Vector3.UP*(0.36+i*0.036)+d*0.21,_fan(2.39996*i+PI/2)*0.049,d*0.038,CORTEX,BONE,0.17)
		p.spark(Vector3.UP*0.18+d*0.05,d+Vector3.UP,0.29,0.047,CRIMSON)
	p.finish()


static func _splinter_bolt(book: Dictionary) -> void:
	var p = Pen.page(book,"splinter_bolt/load","hand",0.28,true)
	# A frozen fork reads crosswise at the wrists, not as a miniature
	# of the overarm harpoon. Keep the tension edge pale.
	for h: float in [-1.0,1.0]:
		var elbow := Vector3(0.15*h,0.13,-0.10)
		p.motion(Vector3(-h*0.038,-0.018,-0.025),Vector3.UP*0.025)
		_keel(p,Vector3(0,0.20,-0.13),elbow,Vector3(h*0.29,0.035,-0.07),Vector3.UP*0.037,Vector3.BACK*0.032,GLACIER,COLD,0.20)
	p.motion(Vector3.ZERO,Vector3.ZERO,0.58,1.0)
	p.shard(Vector3(0,0.19,-0.14),Vector3(1,0.5,0),0.11,0.025,COLD,0.84)
	p.finish()

	p = Pen.page(book,"splinter_bolt/cast","hand",0.24,true)
	for h: float in [-1.0,1.0]:
		var split := Vector3(0.047*h,0.16,-0.13)
		var jolt := Vector3(0.25*h,0.07,0.13)
		p.motion(jolt,Vector3.UP*0.09)
		_keel(p,split,split+Vector3(0.10*h,-0.015,0.025),split+Vector3(0.23*h,-0.13,0.05),Vector3.UP*0.04,Vector3.BACK*0.035,GLACIER,COLD,0.24)
		for j in 3:
			var d := Vector3(h,0.7-j*0.64,-0.17*j).normalized()
			p.motion(d*0.21,Vector3.ZERO,0,0.70)
			p.spark(split+d*0.04,d,0.115+0.025*j,0.026,COLD)
	p.finish()

	p = Pen.page(book,"splinter_bolt/flight","missile",0.66,true)
	# One paid bolt. Five staggered stylets form one tight flechette brush,
	# all on the same carrier; air rails accent speed instead of a mist trail.
	for i in 5:
		var d := _wheel(i*2.39996)
		var side := _wheel(i*2.39996+PI/2)
		var at := d*(0.038*i)+Vector3.BACK*(0.092*i)
		var heel := at+d*0.035+Vector3.BACK*(0.50+0.06*(i%2))
		_keel(p,at,at+Vector3.BACK*0.34,heel,side*0.031,d*0.031,GLACIER,COLD,0.39)
		p.tube(PackedVector3Array([heel,heel+Vector3.BACK*0.20,heel+Vector3.BACK*(0.59+0.10*(i%3))]),0.013,Color("b6f5ffcc"),0.42)
	p.finish()

	p = Pen.page(book,"splinter_bolt/pass","contact",0.15)
	for i in 3:
		var d := Vector3(-0.75+i*0.27,0.62,-0.45+i*0.16).normalized()
		p.motion(d*0.17)
		p.spark(Vector3.UP*0.06+_fan(i)*0.045,d,0.14,0.018,COLD)
	p.finish()

	p = Pen.page(book,"splinter_bolt/impact","contact",0.29)
	for i in 5:
		var d := _fan(i*2.4)
		var pin := d*(0.036*i) + Vector3.UP*0.04
		_keel(p,pin,pin+Vector3.UP*0.10,pin+d*0.08+Vector3.UP*(0.21+0.025*i),d*0.028,_fan(i*2.4+PI/2)*0.025,GLACIER,COLD,0.24)
		p.motion(d*0.17+Vector3.UP*0.11,Vector3.ZERO,0.07,0.71)
		p.spark(pin+Vector3.UP*0.16,d+Vector3.UP,0.10,0.017,COLD)
		p.motion()
	p.finish()


# Machined band: broad brass face, inked inner bevel and a raised light edge.
# u/v are orthogonal unit vectors in the chosen gimbal, not camera billboards.
static func _orbit(u: Vector3, v: Vector3, a: float) -> Vector3:
	return u*cos(a)+v*sin(a)


static func _band(p, c: Vector3, u: Vector3, v: Vector3, r: float, half_width: float) -> void:
	var axis := u.cross(v).normalized()
	var n := 24
	for i in n:
		var e := _orbit(u,v,TAU*i/n)
		var f := _orbit(u,v,TAU*(i+1)/n)
		var a := c+e*r+axis*half_width
		var b := c+e*r-axis*half_width
		var x := c+f*r-axis*half_width
		var y := c+f*r+axis*half_width
		p.face(a,b,x,BRASS,0.24)
		p.face(x,y,a,BRASS,0.24)
	p.hoop(c+axis*half_width,axis,r,half_width*0.50,GILT)
	p.hoop(c-axis*half_width,axis,r,half_width*0.61,PATINA)


static func _sun(p, c: Vector3, r: float, base := BRASS) -> void:
	# Lathed jewel, faceted around an offset brilliant cut rather than a
	# single sprite or the fireball's broken rock. Keep a white polar cap.
	for i in 12:
		var a := TAU*i/12.0
		var b := TAU*(i+1)/12.0
		var e := c+_wheel(a)*r
		var f := c+_wheel(b)*r
		var x := c+_wheel(a+0.19)*r*0.80+Vector3.FORWARD*r*0.60
		var y := c+_wheel(b+0.19)*r*0.80+Vector3.FORWARD*r*0.60
		var j := c+_wheel(a-0.14)*r*0.74+Vector3.BACK*r*0.69
		var k := c+_wheel(b-0.14)*r*0.74+Vector3.BACK*r*0.69
		p.face(c+Vector3.FORWARD*r,x,y,WHITE,0.96)
		p.face(x,f,y,GILT,0.83)
		p.face(x,e,f,WHITE if i%4==0 else GILT,0.84)
		p.face(e,j,k,base,0.48)
		p.face(e,k,f,GILT,0.74)
		p.face(j,c+Vector3.BACK*r,k,GILT,0.78)


static func _orrery_seed(book: Dictionary) -> void:
	var p = Pen.page(book,"orrery_seed/load","staff",0.36,true)
	var hub := Vector3.FORWARD*0.095
	_sun(p,hub,0.104)
	var upper := Vector3(0.12,0.64,0.76).normalized()
	var u := Vector3.RIGHT.slide(upper).normalized()
	var v := upper.cross(u).normalized()
	_band(p,hub,u,v,0.29,0.027)
	_band(p,hub,Vector3.RIGHT,Vector3.UP,0.21,0.020)
	# A train of discrete gear teeth. Faster successive crank throws turn
	# them through progressively longer pitches. No flashing whole wheel.
	var stops := PackedFloat32Array([0.0,0.48,0.79,1.0])
	var turn := PackedFloat32Array([0.0,0.26,0.71,1.28])
	for k in 3:
		for i in 10:
			var a := i*TAU/10.0+turn[k]
			var b := i*TAU/10.0+turn[k+1]
			var d := _orbit(u,v,a)
			var dst := _orbit(u,v,b)
			var side := _orbit(u,v,a+PI/2)
			var arc := (_orbit(u,v,(a+b)*0.5)-(d+dst)*0.5)*0.32
			p.motion((dst-d)*0.32,arc,stops[k],stops[k+1])
			_keel(p,hub+d*0.275-side*0.023,hub+d*0.319,hub+d*0.351+side*0.012,side*0.035,upper*0.027,BRASS,GILT,0.45)
			if i==0 or i==5:
				p.shard(hub+d*0.36,upper,0.10,0.048,SKY,0.68)
	p.finish()

	p = Pen.page(book,"orrery_seed/cast","staff",0.39)
	# Escape wheel unlocks: the jaws part like a clock escapement, shedding
	# one chime of stars, while the actual orb goes with the launched seed.
	for h: float in [-1.0,1.0]:
		p.motion(Vector3(h*0.22,0.11,0.18),Vector3.UP*0.07)
		var jaw := Vector3(h*0.23,0.09,0.08)
		p.tube(PackedVector3Array([Vector3(h*0.10,-0.23,0.12),Vector3(h*0.27,-0.10,0.09),jaw,Vector3(h*0.10,0.15,-0.025)]),0.034,BRASS,0.32)
		p.shard(jaw,Vector3.UP,0.12,0.071,GILT,0.58)
		for i in 3:
			var d := Vector3(h*(0.72+i*0.10),0.25+i*0.30,0.20).normalized()
			p.motion(d*0.44,Vector3.UP*0.11,0.03*i,1.0)
			p.shard(jaw+d*0.10,Vector3.UP,0.17,0.032,WHITE,0.80)
			p.shard(jaw+d*0.10,Vector3.RIGHT,0.11,0.025,GILT,0.65)
	p.finish()

	p = Pen.page(book,"orrery_seed/flight","missile",0.96,true)
	hub = Vector3.BACK*0.32
	_sun(p,hub,0.218)
	_band(p,hub,u,v,0.295,0.018)
	_band(p,hub,Vector3.UP,Vector3(0.86,0,0.51).normalized(),0.267,0.013)
	# The satellite train is an actual helix around the line of flight. Bent
	# raised strokes on each station spell fork / cup / diamond, not spark dust.
	for i in 9:
		var a := i*0.91+0.36
		var r := 0.25+0.017*i
		var d := _wheel(a)
		var side := _wheel(a+PI/2)
		var at := d*r + Vector3.BACK*(0.57+i*0.173)
		var axial := Vector3.BACK*0.10
		p.motion((_wheel(a+0.88)-d)*r, (_wheel(a+0.44)-(d+_wheel(a+0.88))*0.5)*r)
		if i%3==0:
			p.tube(PackedVector3Array([at-side*0.062-axial*0.55,at,at+side*0.074-axial*0.69]),0.020,GILT,0.61)
			p.tube(PackedVector3Array([at,at+axial]),0.018,SKY,0.55)
		elif i%3==1:
			p.tube(PackedVector3Array([at-side*0.062-axial,at-side*0.062+axial*0.52,at+side*0.066+axial*0.71,at+side*0.064-axial*0.59]),0.019,SKY,0.57)
		else:
			p.tube(PackedVector3Array([at-axial,at+side*0.063,at+axial,at-side*0.063,at-axial]),0.019,BRASS,0.52)
			p.shard(at,d,0.06,0.029,WHITE,0.69)
	p.finish()

	p = Pen.page(book,"orrery_seed/pass","contact",0.29)
	# The first body sheds a single setting; no small starburst until it stops.
	p.hoop(Vector3.UP*0.08,Vector3(0.32,1,0.3).normalized(),0.145,0.024,BRASS,0.23,PI*1.68)
	p.motion(Vector3(0.23,0.33,0.09),Vector3.UP*0.12)
	p.shard(Vector3(0.09,0.12,0.05),Vector3.UP,0.15,0.054,SKY,0.62)
	p.finish()

	p = Pen.page(book,"orrery_seed/impact","contact",0.71)
	# A clock dial opens into an eight-point sunburst. Unequal major/minor
	# hands and orbiting brass segments sit proud of the real contact plane.
	var boss := Vector3.UP*0.23
	_sun(p,boss,0.19)
	for i in 8:
		var a := i*TAU/8.0+0.16
		var d := _fan(a)
		var side := _fan(a+PI/2)
		var length := 1.04 if i%2==0 else 0.54
		p.motion(d*(0.77 if i%2==0 else 0.49)+Vector3.UP*0.16, Vector3.UP*0.15, 0, 0.86)
		_keel(p,boss+d*0.13,boss+d*0.39+Vector3.UP*0.09,boss+d*length+Vector3.UP*0.15,side*0.125,Vector3.UP*0.088,BRASS,WHITE,0.68)
		p.motion(d*0.58+side*0.30+Vector3.UP*0.42,Vector3.UP*0.27,0.10+0.012*(i%3),1.0)
		p.tube(PackedVector3Array([boss+_fan(a-0.18)*0.69,boss+d*0.70,boss+_fan(a+0.18)*0.69]),0.044,BRASS,0.38)
		p.shard(boss+d*0.72,Vector3.UP,0.18,0.055,SKY,0.63)
	p.finish()
