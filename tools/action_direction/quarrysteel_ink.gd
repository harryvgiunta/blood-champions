extends RefCounted
## Offline Quarry Steel score. All distances are metres in the named socket frame.
const Pen = preload("res://tools/action_direction/ink_pen.gd")

const SHALE := Color("403b3e")
const SLATE := Color("756b65")
const DUST := Color("947e67ad")
const IRON := Color("484f59")
const SILVER := Color("e0edef")
const OCHRE := Color("cd914a")
const BRASS := Color("e6bd6e")
const AMBER := Color("ff993b")
const ICE := Color("b2d9e4")
const TEAL := Color("379b98")
const WINE := Color("781c36")
const REED := Color("48ad83")

static func bake(book: Dictionary) -> void:
	_overhead(book)
	_heavy(book)
	_breaker(book)
	_stamp(book)
	_executioner(book)
	_meridian(book)
	_sweep(book)
	_spin(book)
	_choir(book)
	_hew(book)
	_reedwake(book)

# A forged cross section: two knife edges joined by an offset ridge and a keel.
# Width AND banking can vary along the path. No camera-oriented blade cards.
static func _foil(p, rail: PackedVector3Array, span: PackedVector3Array, back: Color, lip: Color, thickness: float, heat: float) -> void:
	var previous := PackedVector3Array()
	for i in rail.size():
		var tangent := rail[mini(i+1, rail.size()-1)] - rail[maxi(i-1, 0)]
		var normal := span[i].cross(tangent).normalized()
		var depth := minf(thickness, span[i].length() * 0.7)
		var section := PackedVector3Array([rail[i]-span[i], rail[i]+span[i]*0.46+normal*depth, rail[i]+span[i], rail[i]-normal*depth])
		if i > 0:
			for side in 4:
				var j := (side+1)%4
				var c := lip if side == 1 or side == 2 else back
				var hot := heat if side == 1 or side == 2 else heat*0.25
				p.face(previous[side], previous[j], section[j], c, hot)
				p.face(previous[side], section[j], section[side], c, hot)
		else:
			p.face(section[2], section[1], section[0], lip, heat)
			p.face(section[3], section[2], section[0], back, heat*0.25)
		previous = section
	p.face(previous[0], previous[1], previous[2], lip, heat)
	p.face(previous[0], previous[2], previous[3], back, heat*0.25)

# A spalled block: sheer bed on one side, broken pentagonal cleavage face on top.
# The top can slide sideways off its footprint, making an overturned plate.
static func _spall(p, foot: Vector3, size: Vector3, yaw: float, shear: Vector3, bed: Color, cut: Color) -> void:
	var base := PackedVector3Array()
	var lid := PackedVector3Array()
	var outline := PackedVector2Array([Vector2(-0.32,0.5),Vector2(0.5,0.28),Vector2(0.45,-0.43),Vector2(-0.25,-0.5),Vector2(-0.50,-0.29)])
	for i in outline.size():
		var offset := Vector3(outline[i].x*size.x, 0, outline[i].y*size.z).rotated(Vector3.UP,yaw)
		base.append(foot+offset)
		lid.append(foot+offset*0.88+shear+Vector3.UP*size.y*(0.56+0.11*i))
	var crown := foot+shear+Vector3.UP*size.y*1.08
	for i in base.size():
		var j := (i+1)%base.size()
		p.face(base[i], base[j], lid[j], bed, 0.03)
		p.face(base[i], lid[j], lid[i], bed, 0.03)
		p.face(lid[i], lid[j], crown, cut, 0.08)
		p.face(base[j], base[i], foot, bed, 0.0)

# Turbulence is integral to the baked silhouettes, not peer-local randomness.
static func _grain(i: int) -> float:
	return fposmod(sin(float(i)*53.377+7.81)*1129.2, 1.0)

static func _overhead(book: Dictionary) -> void:
	# The ordinary blow has a much longer clock than any of the anointments.
	var p = Pen.page(book,"greatsword_overhead/load","blade",1.4,true)
	for s in [-1.0,1.0]:
		var x := float(s)
		p.motion(Vector3(-0.035*x,0,-0.18),Vector3.ZERO,0.08,1.0)
		p.tube(PackedVector3Array([Vector3(x*0.105,0,-0.10),Vector3(x*0.078,0.032,-0.52),Vector3(x*0.047,0,-1.03)]),0.014,ICE,0.30)
	p.finish()
	p = Pen.page(book,"greatsword_overhead/descent","blade",0.42,true)
	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		var rail := PackedVector3Array([Vector3(s*0.055,0,-0.07),Vector3(s*0.16,0.04,-0.46),Vector3(s*0.19,0.07,-0.98),Vector3(s*0.046,0,-1.38)])
		var widths := PackedVector3Array([Vector3(s*0.009,0,0),Vector3(s*0.072,0.016,0),Vector3(s*0.088,0.033,0),Vector3(s*0.007,0,0)])
		_foil(p,rail,widths,Color("789da99e"),SILVER,0.028,0.55)
	p.finish()
	p = Pen.page(book,"greatsword_overhead/land","blade",0.14,true)
	p.shard(Vector3(0.061,0,-0.98),Vector3.FORWARD,0.77,0.065,Color("fff2ce"),0.88)
	p.finish()
	p = Pen.page(book,"greatsword_overhead/land@earth","support",0.35)
	# Break the short wedge into an irregular file of chips with daylight
	# between the tips. The longest facet points along the original cut.
	for i in 5:
		var side := -1.0 if i%2 == 0 else 1.0
		var at := Vector3(side*(0.025+0.028*i),0.025,-0.045-0.166*i)
		var lift := Vector3.UP*(0.083+0.063*_grain(i))
		p.motion(Vector3(side*(0.04+0.024*i),-0.024,-0.055-0.029*i),lift,0.034*i,0.82+0.044*i)
		var cut := Vector3(side*0.055,0.10+0.035*_grain(i),-0.13-0.016*i)
		p.shard(at+Vector3.UP*0.05,cut,cut.length(),0.091+0.045*_grain(i+4),Color("484245"),0.09)
		p.shard(at+Vector3(side*0.026,0.071,0.012),cut*0.83,cut.length()*0.72,0.043,Color("817769"),0.11)
	p.finish()

static func _heavy(book: Dictionary) -> void:
	var p = Pen.page(book,"heavy_swing/load","blade",0.38,true)
	# Copper scale loads on one cheek of the blade and draws out behind it.
	for i in 5:
		var f := i/4.0
		p.motion(Vector3(0.055+0.07*f,0,0.035),Vector3.ZERO,0.085*i,1.0)
		p.shard(Vector3(0.057,0.012,-0.18-f*1.06),Vector3(0.36,0,-1),0.29,0.085+0.03*f,OCHRE,0.25)
	p.finish()
	p = Pen.page(book,"heavy_swing/arc","blade",0.16,true)
	# During the catch the gilded belly unzips from the hilt out; don't keep
	# a monolithic trowel riding the low recovery pose.
	for i in 4:
		var f := i/4.0
		var z := -0.07-1.32*f
		var fan := Vector3(0.07+0.14*sin(PI*f),0.036+0.045*f,0)
		var center := Vector3(0.043,0.016,z)+fan*0.68
		var rail := PackedVector3Array([center,center+fan*0.32+Vector3.FORWARD*0.16,center+Vector3.FORWARD*0.31])
		p.motion(fan*0.27,Vector3.ZERO,0.016*i,0.42+0.19*i)
		_foil(p,rail,PackedVector3Array([fan*0.18,fan,fan*0.26]),Color("986033"),BRASS,0.035,0.45)
	p.finish()
	p = Pen.page(book,"heavy_swing/impact","contact_upright",0.39)
	# Four different splinters leave the strike and fall under world gravity.
	# The grit outruns the heavier chips; neither hangs where the next pose goes.
	for i in 14:
		var side := -1.0 if i%2 == 0 else 1.0
		var at := Vector3(side*(0.04+0.07*_grain(i)),0.08-0.06*(i%4),0.05*sin(i*1.9))
		var fling := Vector3(side*(0.23+0.54*_grain(i+1)),-0.74-0.21*_grain(i+6),0.26-0.57*_grain(i+8))
		var lift := Vector3(0,0.12+0.14*_grain(i+13),0)
		p.motion(fling,lift,0.014*i,0.74+0.018*i)
		if i%4 == 0:
			var split := Vector3(side*0.10,0.08+0.06*_grain(i),0.10-0.20*_grain(i+3))
			var rail := PackedVector3Array([at-split,at,at+split*0.87])
			var facet := Vector3(side*0.035,-0.049,-0.015)
			_foil(p,rail,PackedVector3Array([facet*0.18,facet,facet*0.31]),Color("79462a"),Color("d7a65d"),0.027,0.23)
		else:
			p.shard(at,Vector3(side*0.38,-0.63+0.18*_grain(i),0.49),0.105+0.075*_grain(i),0.055+0.02*_grain(i+9),Color("4a403c"),0.05)
	p.finish()

static func _breaker(book: Dictionary) -> void:
	var p = Pen.page(book,"ground_breaker/load","blade",0.42,true)
	# Lift: two geological strata squeeze into one pale line.
	for s in [-1.0,1.0]:
		var x := float(s)
		p.motion(Vector3(-x*0.08,0,-0.10),Vector3.ZERO,0.08,1.0)
		p.stroke(PackedVector3Array([Vector3(x*0.16,0,-0.13),Vector3(x*0.14,0.016,-0.63),Vector3(x*0.095,0.022,-1.17)]),0.042,Color("cfbb97"),Vector3.UP,0.32)
	p.finish()
	p = Pen.page(book,"ground_breaker/ring","blade",0.22,true)
	p.shard(Vector3(0.045,0.02,-0.73),Vector3.FORWARD,1.39,0.092,Color("fff6cf"),0.74)
	p.finish()
	p = Pen.page(book,"ground_breaker/impact@earth","support",0.78)
	var last := Vector3.UP*0.015 # Origin is the projected tip, not the feet.
	for i in 8:
		var side := -1.0 if i%2 == 0 else 1.0
		var at := Vector3(side*(0.045+0.075*_grain(i)),0.017,-0.14-0.29*i)
		var onset := 0.068*i
		p.motion(Vector3.ZERO,Vector3.ZERO,onset,1.0)
		p.tube(PackedVector3Array([last,at]),0.061,Color("393438"),0.0)
		p.stroke(PackedVector3Array([last+Vector3.UP*0.044,at+Vector3.UP*0.044]),0.037,Color("b49775"),Vector3.UP,0.10)
		p.motion(Vector3(side*0.19,-0.12,-0.06),Vector3.UP*(0.19+0.13*_grain(i)),onset,0.89+0.014*i)
		_spall(p,at,Vector3(0.23+0.17*_grain(11+i),0.21+0.15*_grain(22+i),0.31),side*0.45,Vector3(side*0.14,0,-0.06),SHALE,SLATE)
		# The dirt vents on the newly exposed *near* lip, rising behind each
		# slab. Solid clods give the smoke a visible velocity against pale dirt.
		var vent := at+Vector3(-side*0.083,0.07,0.106)
		p.motion(Vector3(-side*0.05,0.51,0.063),Vector3.UP*0.12,onset+0.035,onset+0.43)
		p.puff(vent,0.58,Color("695241e8"))
		p.motion(Vector3(-side*0.09,0.77+0.13*_grain(i),0.08),Vector3.UP*0.09,onset+0.055,minf(1.0,onset+0.52))
		p.puff(vent+Vector3.UP*0.13,0.66,Color("b7a083db"))
		for k in 3:
			var dirt := Vector3(side*(0.09+0.10*k),-0.10,0.09*k)
			p.motion(dirt,Vector3.UP*(0.39+0.12*k),onset+0.018*k,onset+0.42)
			p.shard(vent+Vector3(0.04*k,0,0),Vector3(side,1,0.23*k),0.082+0.025*k,0.051,Color("6c5643"),0.06)
		last = at
	p.finish()

static func _stamp(book: Dictionary) -> void:
	var p = Pen.page(book,"fault_stamp/load","blade",0.49,true)
	# A pair of rectangular jaws compresses toward the distal third, not a halo.
	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		p.motion(Vector3(-s*0.07,0,-0.28),Vector3.ZERO,0,1)
		p.tube(PackedVector3Array([Vector3(s*0.12,-0.056,-0.54),Vector3(s*0.12,0.075,-0.54),Vector3(s*0.12,0.075,-0.92),Vector3(s*0.12,0.015,-1.0)]),0.027,IRON,0.15)
		p.shard(Vector3(s*0.12,0.04,-0.74),Vector3.FORWARD,0.21,0.063,BRASS,0.28)
	p.finish()
	p = Pen.page(book,"fault_stamp/ring","tip",0.19,true)
	_spall(p,Vector3(0,-0.07,0.03),Vector3(0.23,0.14,0.27),0.12,Vector3(0,0,0.04),IRON,SLATE)
	p.finish()
	p = Pen.page(book,"fault_stamp/impact@earth","support",0.48)
	var foot := Vector3(0,0.013,-0.57)
	p.motion(Vector3.DOWN*0.17,Vector3.UP*0.09,0,0.72)
	_spall(p,foot+Vector3.UP*0.12,Vector3(0.37,0.42,0.33),0.09,Vector3(0.03,0,0),SHALE,Color("908c85"))
	for i in 6:
		var s := -1.0 if i%2 == 0 else 1.0
		var tier := floorf(i*0.5)
		var at := foot+Vector3(s*(0.28+0.15*tier),0,-0.04-tier*0.21)
		p.motion(Vector3(s*0.09,-0.11,0),Vector3.UP*(0.16+0.035*tier),0.075*i,1.0)
		_spall(p,at,Vector3(0.35,0.18,0.33),s*0.55,Vector3(s*0.10,0,0.06),IRON,Color("84796a"))
		var eject := Vector3(s*0.18,0.54+0.23*_grain(i),-0.13)
		p.motion(Vector3(s*0.18,0.01,0.05),eject,0.07+0.037*i,1.0)
		p.shard(at+Vector3.UP*0.08,eject,0.21,0.054,SLATE,0.18)
		p.spark(at+Vector3(s*0.06,0.04,0),eject,0.15,0.027,Color("f3c397"))
	p.finish()

static func _executioner(book: Dictionary) -> void:
	var p = Pen.page(book,"executioner/load","blade",0.46,true)
	# A square gore-coloured fuller holds steady as the whole weapon rises.
	for i in 3:
		p.motion(Vector3(0,0,-0.09),Vector3.ZERO,0.11*i,1.0)
		p.shard(Vector3(0.010,0.047,-0.32-0.40*i),Vector3.FORWARD,0.46,0.11,WINE,0.26)
	p.finish()
	p = Pen.page(book,"executioner/arc","tip",0.23,true)
	# Register the white arris to the actual low endpoint. The crown's red
	# fuller runs right down the back of it as the drop finishes below waist.
	var rail := PackedVector3Array([Vector3(0,0.016,1.23),Vector3(0,0.023,0.88),Vector3(0,0.021,0.18),Vector3(0,0.016,0.004)])
	var widths := PackedVector3Array([Vector3(0.048,0,0),Vector3(0.079,0,0),Vector3(0.072,0,0),Vector3(0.016,0,0)])
	_foil(p,rail,widths,Color("901a32"),Color("d43141"),0.045,0.43)
	p.tube(PackedVector3Array([rail[0]+widths[0],rail[1]+widths[1],rail[2]+widths[2],rail[3]]),0.020,Color("fff3e5"),0.77)
	p.finish()
	p = Pen.page(book,"executioner/arc@veil","edge",0.14)
	var veil := PackedVector3Array([Vector3(0,1.05,0.035),Vector3(0,0.63,0.015),Vector3(0,0.10,-0.024),Vector3(0,-0.11,-0.042)])
	p.motion(Vector3.DOWN*0.46,Vector3.ZERO,0,1)
	_foil(p,veil,widths,WINE,Color("b12b41"),0.041,0.29)
	p.finish()
	p = Pen.page(book,"executioner/impact@cleft","support",0.37)
	for side in [-1.0,1.0]:
		var s := float(side)
		var axis := Vector3(s*0.78,0,-s*0.63)
		for i in 7:
			var jet := axis.rotated(Vector3.UP,-0.21+0.07*i)*(0.84+0.37*_grain(i))+Vector3.UP*(0.13+0.22*_grain(21+i))
			p.motion(jet,Vector3.UP*(0.12+0.15*_grain(i+5)),0.018*i,0.65+0.055*i)
			p.spark(axis*(0.055+0.032*i)+Vector3.UP*0.052,jet,0.22+0.16*_grain(i+7),0.042,Color("ffd39c"))
		p.motion(axis*0.68+Vector3.UP*0.16,Vector3.UP*0.087,0.052,1.0)
		p.puff(axis*0.28+Vector3.UP*0.07,0.58,Color("ad8e7bd9"))
	p.finish()

static func _meridian(book: Dictionary) -> void:
	var p = Pen.page(book,"meridian_fall/load","blade",0.48,true)
	# Vernier teeth set the measuring edge while it hangs in profile.
	for i in 7:
		var z := -0.23-0.16*i
		var length := 0.16 if i%3 == 0 else 0.092
		p.motion(Vector3(0,0,-0.065),Vector3.ZERO,i*0.046,1.0)
		p.shard(Vector3(0.08,0.028,z),Vector3(1,0,-0.26),length,0.038,BRASS,0.35)
	p.tube(PackedVector3Array([Vector3(0.054,0.035,-0.20),Vector3(0.054,0.035,-1.33)]),0.023,TEAL,0.38)
	p.finish()
	p = Pen.page(book,"meridian_fall/arc","edge",0.23)
	# Shed the high dial first. By the time the tip plants, only the low
	# sector remains, not a brass arch hanging over the recovering hands.
	for k in 4:
		var rail := PackedVector3Array()
		var widths := PackedVector3Array()
		var brass_edge := PackedVector3Array()
		for i in 6:
			var f := (k+i/5.0)/4.0
			var angle := lerpf(-0.48,2.02,f)
			var spoke := Vector3(0.24*cos(angle),cos(angle),-sin(angle))
			var v := Vector3(-0.18,0.08,0.96)+spoke*1.34
			var w := spoke*(0.012+0.108*pow(sin(PI*f),2))
			rail.append(v)
			widths.append(w)
			brass_edge.append(v+w*1.48)
		p.motion(Vector3(0,-0.16,-0.09),Vector3.ZERO,0.036*k,0.26+0.218*k)
		_foil(p,rail,widths,TEAL,Color("a2e2ce"),0.05,0.45)
		p.tube(brass_edge,0.024,BRASS,0.50)
	p.finish()
	p = Pen.page(book,"meridian_fall/arc@needle","tip",0.24,true)
	p.shard(Vector3(0.026,0,0.15),Vector3.FORWARD,0.31,0.091,BRASS,0.49)
	p.finish()
	p = Pen.page(book,"meridian_fall/impact@earth","support",0.69)
	# The first amber incision shares the needle's touchdown point.
	for i in 7:
		var at := Vector3(0.075*sin(i*1.83),0.015,-0.255*i)
		var next := at+Vector3(0.075*sin((i+1)*1.83)-at.x,0,-0.255)
		p.motion(Vector3.ZERO,Vector3.ZERO,0.082*i,0.79+0.033*i)
		p.tube(PackedVector3Array([at,next]),0.047,Color("775129"),0.18)
		p.stroke(PackedVector3Array([at+Vector3.UP*0.038,next+Vector3.UP*0.038]),0.064,AMBER,Vector3.UP,0.73)
		var s := -1.0 if i%2 == 0 else 1.0
		p.motion(Vector3(s*(0.14+0.02*i),0.04,-0.10),Vector3.UP*(0.30+0.04*i),0.10+0.082*i,1.0)
		p.shard(at+Vector3.UP*0.07,Vector3(s,0.85,-0.21),0.21 if i%3 else 0.33,0.063,BRASS,0.33)
	p.finish()

static func _radial(angle: float) -> Vector3:
	return Vector3(sin(angle),0,-cos(angle))

static func _sweep(book: Dictionary) -> void:
	var p = Pen.page(book,"wide_sweep/load","blade",0.38,true)
	# Banked dark steel at the low shoulder. The bright edge is saved for the pass.
	var line := PackedVector3Array([Vector3(-0.045,0.024,-0.11),Vector3(-0.105,0.036,-0.43),Vector3(-0.17,0.056,-1.05),Vector3(-0.06,0.018,-1.34)])
	_foil(p,line,PackedVector3Array([Vector3.RIGHT*0.012,Vector3.RIGHT*0.055,Vector3.RIGHT*0.082,Vector3.RIGHT*0.014]),IRON,Color("8d9ca4"),0.036,0.22)
	p.finish()
	p = Pen.page(book,"wide_sweep/arc","chest",0.38)
	# One continuous 210-degree passage; the charcoal is its underside, not a
	# second trail coming back. The open rear quadrant stays empty for the brake.
	for bank in 3:
		var rail := PackedVector3Array()
		var width := PackedVector3Array()
		for j in 10:
			var f := (bank+j/9.0)/3.0
			var bulge := maxf(0.0,sin(PI*f))
			var out := _radial(lerpf(-1.89,1.77,f))
			rail.append(out*(1.21+0.44*bulge+0.29*f)+Vector3.UP*(-0.42+0.14*f))
			width.append((out+Vector3.UP*0.36)*(0.008+0.20*bulge))
		p.motion(Vector3.ZERO,Vector3.ZERO,bank*0.123,0.70+bank*0.15)
		_foil(p,rail,width,Color("3c424c"),SILVER,0.073,0.52)
	var end := _radial(1.77)*1.50+Vector3.DOWN*0.28
	for i in 9:
		var tangent := Vector3(-0.14+0.18*_grain(i),0.025+0.10*_grain(i+5),0.60+0.45*_grain(i+10))
		p.motion(tangent,Vector3.UP*(0.045+0.16*_grain(i+7)),0.31+0.029*i,1.0)
		p.shard(end+Vector3(0.12*_grain(i),0.11*_grain(i+3),i*0.037),tangent,0.10+0.15*_grain(i),0.044,SLATE,0.11)
	p.finish()

static func _spin(book: Dictionary) -> void:
	var p = Pen.page(book,"spin_slash/load","blade",0.06,true)
	p.shard(Vector3(-0.08,0,-0.74),Vector3.FORWARD,0.98,0.095,IRON,0.12)
	p.finish()
	p = Pen.page(book,"spin_slash/wind:0","blade",0.12,true)
	for s in [-1.0,1.0]:
		var x := float(s)
		p.motion(Vector3(0.065,0,-0.19),Vector3.ZERO,0,1)
		p.stroke(PackedVector3Array([Vector3(-0.34,x*0.09,-0.35),Vector3(-0.21,x*0.065,-0.69),Vector3(-0.05,x*0.039,-1.18)]),0.095,ICE,Vector3.UP,0.36)
	p.finish()
	p = Pen.page(book,"spin_slash/ring:1","chest",0.31)
	# Impeller: short pitched vanes between *separate* inner and outer tracks;
	# one turn swept in sectors, all at steel height, then clean air at the brake.
	for i in 6:
		var start := -1.92+TAU*i/6.0
		p.motion(Vector3.ZERO,Vector3.ZERO,0.061*i,0.60+0.069*i)
		for lane in 2:
			var rail := PackedVector3Array()
			var span := PackedVector3Array()
			for j in 7:
				var f := j/6.0
				var out := _radial(start+0.91*f-0.14*lane)
				rail.append(out*(0.88+0.77*lane+0.12*f)+Vector3.UP*(-0.43+0.13*f+0.055*lane))
				span.append((out+Vector3.UP*(0.40+0.40*lane))*(0.019+0.086*sin(PI*f)))
			_foil(p,rail,span,IRON if lane == 0 else Color("789fa7"),ICE if lane == 0 else SILVER,0.039,0.40)
		var root := _radial(start+0.60)*1.01+Vector3.DOWN*0.36
		var lip := _radial(start+0.21)*1.54+Vector3.DOWN*0.31
		p.shard(root.lerp(lip,0.5),lip-root,root.distance_to(lip),0.12,Color("5e8794"),0.18)
	p.finish()
	p = Pen.page(book,"spin_slash/ring:1@brake","chest",0.35,true)
	for i in 6:
		var at := Vector3(0.27+0.05*_grain(i),0.07,0.015*i)
		var jet := Vector3(0.31+0.23*_grain(i),0.08+0.10*_grain(i+4),0.23+0.18*_grain(i+9))
		p.motion(jet,Vector3.UP*0.09,0.48+0.032*i,1.0)
		if i%2 == 0:
			p.spark(at,jet,0.22,0.029,ICE)
		else:
			p.puff(at,0.23+0.06*_grain(i),Color("a0b6bb90"))
	p.finish()

static func _choir(book: Dictionary) -> void:
	var p = Pen.page(book,"cairn_choir/load","tip",0.42,true)
	# A rough, off-centre basalt fist around the split end of the 1.16 m limb.
	for i in 5:
		var a := TAU*i/5.0
		var at := Vector3(cos(a)*0.09,sin(a)*0.085,-0.025+0.04*i)
		p.motion(Vector3(-at.x,-at.y,0)*0.30,Vector3.ZERO,0.054*i,1.0)
		p.shard(at,Vector3(0.20*cos(a),0.20*sin(a),-1),0.27+0.07*_grain(i),0.14,SHALE,0.10)
		p.shard(at*1.33,Vector3(0.3,0,-1),0.17,0.035,BRASS,0.38)
	p.finish()
	p = Pen.page(book,"cairn_choir/ring:0","tip",0.37)
	for i in 7:
		var a := TAU*i/7.0
		var drift := Vector3(0.38*cos(a),0.31*sin(a),-0.29-0.23*_grain(i))
		p.motion(drift,Vector3.UP*(0.13+0.18*_grain(i)),0.035*i,1.0)
		p.shard(Vector3(0.065*cos(a),0.065*sin(a),0),drift,0.17+0.09*_grain(i+6),0.096,Color("6e6657"),0.12)
		p.spark(Vector3(0.08*cos(a),0.08*sin(a),-0.025),drift,0.106,0.03,BRASS)
	p.finish()
	p = Pen.page(book,"cairn_choir/ring:0@earth","support",0.45)
	# The near chorus: squat broken molars, unevenly spaced in a shallow bow.
	for i in 7:
		var x := (i-3)*0.29
		var at := Vector3(x,0.014,-0.71+0.30*x*x)
		p.motion(Vector3(0.06*x,-0.09,-0.07),Vector3.UP*(0.18+0.13*_grain(i)),absf(x)*0.085,1.0)
		_spall(p,at,Vector3(0.21+0.035*_grain(i),0.30+0.11*_grain(i+2),0.29),x*0.27,Vector3(x*0.06,0,-0.06),SHALE,Color("8b7b67"))
	p.finish()
	p = Pen.page(book,"cairn_choir/ring:1","tip",0.23,true)
	# Short recoil: exposed quartz left in the broken head, not a second full blow.
	p.motion(Vector3(0.025,0,0.12),Vector3.ZERO,0,1)
	p.shard(Vector3(0.04,0.018,0.065),Vector3(0.31,0,-1),0.29,0.089,Color("e7c790"),0.52)
	p.finish()
	p = Pen.page(book,"cairn_choir/ring:1@earth","support",0.58)
	# Further row answers the first. Tall incisors lean in toward its dust trough.
	for i in 8:
		var x := (i-3.5)*0.34
		var at := Vector3(x,0.035,-1.50+0.24*x*x)
		var tooth := Vector3(x*0.21,0.64+0.21*_grain(i),0.24)
		p.motion(Vector3(x*0.06,-0.15,-0.07),Vector3.UP*(0.25+0.10*_grain(i+3)),0.036*i,1.0)
		p.shard(at+tooth*0.31,tooth,tooth.length(),0.21+0.07*_grain(i+7),Color("6f6659"),0.07)
		p.shard(at+tooth*0.48+Vector3(0.04,0.0,0.045),tooth*0.9+Vector3.RIGHT*0.06,0.38,0.052,Color("c7a25e"),0.32)
		p.motion(Vector3(x*0.08,0.31,0.11),Vector3.UP*0.12,0.09+i*0.032,1.0)
		p.puff(at+Vector3(0,0.08,0.28),0.31+0.13*_grain(i),Color("c0925eaa"))
	p.finish()

static func _hew(book: Dictionary) -> void:
	var p = Pen.page(book,"amber_hew/load","blade",0.52,true)
	# The original axe's bit is on +X, centred 0.605 m out from the fist.
	# Hot resin first wets the bit, then hooks back into a fat, folded lip.
	p.tube(PackedVector3Array([Vector3(0.103,-0.028,-0.53),Vector3(0.123,0,-0.61),Vector3(0.107,0.032,-0.68)]),0.022,AMBER,0.75)
	for i in 3:
		var rail := PackedVector3Array()
		var width := PackedVector3Array()
		for j in 6:
			var f := (i+j/5.0)/3.0
			rail.append(Vector3(0.105-0.49*f,0.095*sin(PI*f),-0.60-0.26*f+0.10*f*f))
			width.append(Vector3(0,0.20,1)*(0.024+0.092*sin(PI*f)))
		p.motion(Vector3(0,0.04,-0.04),Vector3.ZERO,0.10+0.16*i,1.0)
		_foil(p,rail,width,Color("a64820"),AMBER,0.043,0.62)
	p.finish()
	p = Pen.page(book,"amber_hew/arc","edge",0.205)
	# The outside of a falling axe cut is convex; the broad fiery belly folds
	# over a darker resin core before tapering into the point of the beard.
	for i in 5:
		var rail := PackedVector3Array()
		var width := PackedVector3Array()
		var vein := PackedVector3Array()
		for j in 8:
			var f := (i+j/7.0)/5.0
			var a := -0.79+2.83*f
			var bent := Vector3(0.69*sin(a),cos(a),-0.72*sin(a))
			var at := bent*(0.78+0.15*f)+Vector3(-0.30,-0.07,0.35)
			var w := (bent+Vector3(0.07,0,0.07))*(0.012+0.205*pow(maxf(0,sin(PI*f)),0.70))
			rail.append(at)
			width.append(w)
			vein.append(at+w*0.75+Vector3(0.029,0,0.029))
		p.motion(Vector3(0.10,-0.18,-0.08),Vector3.ZERO,0.067*i,0.25+i*0.181)
		_foil(p,rail,width,Color("ab4920"),AMBER,0.058,0.60)
		p.tube(vein,0.024,Color("ffe09a"),0.70)
	p.finish()
	p = Pen.page(book,"amber_hew/impact","contact",0.69)
	for i in 12:
		var a := TAU*i/12.0
		var spoke := _radial(a)
		var e := Vector3(spoke.x*(0.37+0.26*_grain(i)),0.18+0.27*_grain(11+i),spoke.z*0.43)
		p.motion(e,Vector3.UP*(0.30+0.37*_grain(i+4)),0.045+0.017*i,0.89+0.01*i)
		p.shard(spoke*0.14+Vector3.UP*0.06,e,0.10+0.08*_grain(7+i),0.068,Color("db672c"),0.51)
		p.shard(spoke*0.14+Vector3.UP*0.077,e,0.069,0.032,Color("ffe19e"),0.76)
	p.finish()
	p = Pen.page(book,"amber_hew/impact@scorch","support",0.85)
	# A single rolling crust around the foot of the crack. Curve each crest
	# at its middle-flight radius so the pieces still join as they open out.
	for i in 24:
		var a := i*TAU/24.0
		var outward := _radial(a)
		var rail := PackedVector3Array()
		var breadth := PackedVector3Array()
		for k in 5:
			var f := k/4.0
			var radial := _radial(a+(f-0.5)*TAU/24.0)
			var curl := sin(PI*f)
			rail.append(outward*0.26+(radial-outward)*0.94+Vector3.UP*(0.055+0.033*curl))
			breadth.append((radial*0.70+Vector3.UP)*(0.044+0.037*curl))
		p.motion(outward*1.16,Vector3.UP*0.070,0.024,0.46)
		_foil(p,rail,breadth,Color("a85c34"),Color("ffce78"),0.033,0.47)
		if i%3 == 0:
			p.motion(outward*0.91+Vector3.UP*0.13,Vector3.UP*0.045,0.055,0.54)
			p.puff(outward*0.23+Vector3.UP*0.08,0.35,Color("b99870c4"))
	for i in 5:
		var a := 1.27*i+0.33*_grain(i)
		var out := _radial(a)
		var crosswise := _radial(a+PI*0.5)
		var root := out*0.07+Vector3.UP*0.022
		var knee := root+out*(0.26+0.14*_grain(i))+crosswise*0.11
		var terminal := knee+out*(0.28+0.17*_grain(i+1))-crosswise*0.07
		p.motion(Vector3.ZERO,Vector3.ZERO,0.025*i,1.0)
		p.stroke(PackedVector3Array([root,knee,terminal]),0.10,Color("412921"),Vector3.UP,0.025)
		p.stroke(PackedVector3Array([root+Vector3.UP*0.006,knee+Vector3.UP*0.006,knee+out*0.12]),0.034,Color("cb6336"),Vector3.UP,0.36)
		p.motion(out*(0.22+0.13*_grain(i+8))+Vector3.DOWN*0.035,Vector3.UP*(0.23+0.25*_grain(i)),0.04+0.035*i,0.76+0.045*i)
		_spall(p,knee,Vector3(0.12+0.05*_grain(i),0.095,0.16),a,out*0.04,SHALE,SLATE)
	p.finish()

static func _reedwake(book: Dictionary) -> void:
	# No windup slot: dash:0 begins the two-hand rear-hip gather. The shaft
	# never leaves the hand. Its pressure cone opens *behind* the iron point.
	var p = Pen.page(book,"reedwake/dash:0","blade",0.23,true)
	for i in 2:
		var rail := PackedVector3Array()
		var width := PackedVector3Array()
		for j in 34:
			var f := j/33.0
			var a := f*TAU*1.60+PI*i
			var radial := Vector3(cos(a),sin(a),0)
			var tangent := Vector3(-sin(a),cos(a),0)
			rail.append(radial*(0.073+0.048*sin(PI*f))+Vector3.FORWARD*(0.09+1.03*f))
			width.append((tangent+Vector3.BACK*0.62)*(0.009+0.029*sin(PI*f)))
		p.motion(Vector3.FORWARD*0.094,Vector3.ZERO,0.075*i,1.0)
		_foil(p,rail,width,REED if i == 0 else Color("8ebfb4"),Color("d9edd3"),0.018,0.39)
	p.finish()
	p = Pen.page(book,"reedwake/arc:1","tip",0.21,true)
	for i in 10:
		var a := TAU*i/10.0
		var radial := Vector3(cos(a),sin(a),0)
		var tangent := Vector3(-sin(a),cos(a),0)
		var rail := PackedVector3Array([radial*0.024+Vector3.FORWARD*0.075,radial*0.17+Vector3.BACK*0.25,radial*0.42+Vector3.BACK*0.72,radial*0.46+Vector3.BACK*(0.76+0.13*_grain(i))])
		var width := PackedVector3Array([tangent*0.006,tangent*0.046,tangent*0.108,tangent*0.045])
		p.motion(radial*0.075+Vector3.BACK*0.10,Vector3.ZERO,0.0,1.0)
		_foil(p,rail,width,Color("86c2b867"),Color("d7eee7ad"),0.021,0.43)
		if i%2 == 0:
			p.tube(PackedVector3Array([rail[2]-width[2],rail[2]+radial*0.02,rail[2]+width[2]]),0.017,SILVER,0.47)
	p.finish()
	p = Pen.page(book,"reedwake/arc:1@stream","tip",0.34)
	for i in 3:
		var rail := PackedVector3Array()
		var width := PackedVector3Array()
		for j in 15:
			var f := j/14.0
			var a := TAU*i/3.0+1.84*f
			var radial := Vector3(cos(a),sin(a),0)
			var tangent := Vector3(-sin(a),cos(a),0)
			rail.append(radial*(0.16+0.25*sin(PI*f))+Vector3.BACK*(0.43+1.29*f))
			width.append((radial*0.5+tangent)*(0.012+0.061*sin(PI*f)))
		p.motion(Vector3.BACK*(0.18+0.05*i),Vector3.ZERO,0.05*i,1.0)
		_foil(p,rail,width,REED if i != 1 else ICE,Color("d9f6d3"),0.026,0.44)
	p.finish()
	p = Pen.page(book,"reedwake/arc:1@heel","boot",0.44)
	for i in 6:
		var drag := Vector3(-0.05+0.11*_grain(i),0.07+0.10*_grain(1+i),0.25+0.22*_grain(4+i))
		var at := Vector3(0.045*sin(i*2.5),0.045,0.057*i)
		p.motion(drag,Vector3.UP*(0.08+0.11*_grain(8+i)),0.055*i,1.0)
		p.puff(at,0.16+0.14*_grain(i+6),DUST)
		p.shard(at,drag,0.086,0.034,SLATE,0.05)
	p.finish()
