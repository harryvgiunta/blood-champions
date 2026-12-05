extends RefCounted
## Watcher foundry. Each impression is cut once in its placement frame. The
## material tag travels in UV2.x; UV2.y is part lag, not a simulation clock.
const Studio := preload("res://scripts/vfx/atelier.gd")
enum Stock { BRONZE, SUN, ICE, BARK, SAPWOOD, STONE, MELT, WICK, SILK, WEIGHT }
const GOLD := Color(0.98, 0.61, 0.20)
const BRASS := Color(0.54, 0.32, 0.13)
const RIME := Color(0.38, 0.78, 0.88)
const RIND := Color(0.34, 0.22, 0.13)
const SAP := Color(0.74, 0.63, 0.30)
const SCORIA := Color(0.25, 0.17, 0.19)
const LAVA := Color(0.97, 0.40, 0.095)
const OPAL := Color(0.88, 0.54, 0.78)
static var _veil: ArrayMesh
static var _vapour: StandardMaterial3D

static func sun() -> Mesh:
	return Studio.mesh(&"watcher_ast_sun", _sun)

static func sun_stop() -> Mesh:
	return Studio.mesh(&"watcher_ast_stop", _sun_stop)

static func ice() -> Mesh:
	return Studio.mesh(&"watcher_ast_ice", _ice)

static func ice_spall() -> Mesh:
	return Studio.mesh(&"watcher_ast_spall", _ice_spall)

static func briar() -> Mesh:
	return Studio.mesh(&"watcher_ast_briar", _briar)

static func crater() -> Mesh:
	return Studio.mesh(&"watcher_ast_crater", _crater)

static func meteor() -> Mesh:
	return Studio.mesh(&"watcher_ast_meteor", _meteor)

static func mantle() -> Mesh:
	if _veil == null: _veil = _mantle()
	return _veil

static func mantle_paint() -> Material:
	if _vapour == null:
		_vapour = StandardMaterial3D.new()
		_vapour.vertex_color_use_as_albedo = true
		_vapour.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_vapour.roughness = 0.92
	return _vapour

static func lantern() -> Mesh:
	return Studio.mesh(&"watcher_ast_lantern", _lantern)

static func thread() -> Mesh:
	return Studio.mesh(&"watcher_ast_thread", _thread)

static func _radial(a: float) -> Vector3:
	return Vector3(cos(a), 0, sin(a))

# A shifted series of *horizontal* cuts. Displacing their centres shears the
# shoulders and draws a grain along the bow of the part. Split normals at cuts
# for the cleaved finish (in particular, not a smoothed-out ice spearhead).
static func _billet(p: Studio.Pen, path: PackedVector3Array, cuts: PackedVector2Array,
		sides: int, ink: Color, tag: Vector2, fluting := 0.0, twist := 0.0) -> void:
	var last := PackedVector3Array()
	for k in path.size():
		var ring := PackedVector3Array()
		var t := float(k) / (path.size() - 1)
		for i in sides:
			var a := TAU * i / sides + 0.21
			var f := 1.0 + fluting * (0.65 * cos(3.0*a + 0.7*t) + 0.35 * sin(5.0*a - t))
			ring.append(path[k] + Vector3(cos(a + t*twist)*cuts[k].x*f, 0, sin(a + t*twist)*cuts[k].y*f))
		for i in sides:
			var n := (i + 1) % sides
			if k > 0:
				var pigment := ink.darkened(0.04 * ((i * 5 + k) % 4))
				p.quad(last[i], ring[i], ring[n], last[n], pigment, tag)
			if k == 0: p.tri(path[k], ring[i], ring[n], ink.darkened(0.18), tag)
			if k == path.size() - 1: p.tri(path[k], ring[n], ring[i], ink, tag)
		last = ring

# Through-section of a falling fold of amber glass. A narrow lip curls back
# above the deep belly, with an actual re-entrant shadow under the lip. It
# stays continuous from throat to tip; the spaces *beside* it remain clear.
static func _sun(p: Studio.Pen) -> void:
	var profile := PackedVector2Array([Vector2(0.239,-0.035),Vector2(0.194,0.113),Vector2(0.120,0.181),
			Vector2(0.026,0.155),Vector2(0.105,0.088),Vector2(-0.056,0.073),Vector2(-0.212,0.119),
			Vector2(-0.236,0.053),Vector2(-0.125,-0.115),Vector2(0.027,-0.175),Vector2(0.166,-0.132)])
	var cap := Geometry2D.triangulate_polygon(profile)
	var last := PackedVector3Array()
	var tag := Vector2(Stock.SUN,0)
	# Sixteen spans hold the two turns of the lip even on a full-length spoke.
	const SPANS := 16
	for j in SPANS + 1:
		var t := float(j) / SPANS
		var end := 0.48+0.52*smoothstep(0.0,0.059,minf(t,1.0-t))
		var fold := sin(TAU*t*1.8+0.75*sin(8.0*t))
		var ring := PackedVector3Array()
		for section: Vector2 in profile:
			var v := section.rotated(0.68*fold) * end
			ring.append(Vector3(v.x*(0.86+0.14*fold), t, v.y + 0.018*fold))
		for i in profile.size():
			var n := (i+1)%profile.size()
			var ink := GOLD.lightened(0.31) if i < 3 else GOLD.darkened(0.38 if i == 3 or i >= 8 else 0.08)
			if j > 0: p.quad(last[i],ring[i],ring[n],last[n],ink,tag)
		if j == 0 or j == SPANS:
			for k in range(0,cap.size(),3):
				var a := ring[cap[k]]
				var b := ring[cap[k+1]]
				var c := ring[cap[k+2]]
				if j == 0: p.tri(a,b,c,GOLD,tag)
				else: p.tri(a,c,b,GOLD,tag)
		last = ring

# Flared, backwards-lipped pool of hot glass only at an actual clipped end.
static func _sun_stop(p: Studio.Pen) -> void:
	_billet(p, [Vector3(0,-0.27,0), Vector3(0,-0.12,0), Vector3(0,-0.044,0), Vector3.ZERO],
			[Vector2(0.10,0.08), Vector2(0.21,0.16), Vector2(0.266,0.25), Vector2(0.25,0.22)],
			11, GOLD, Vector2(Stock.SUN, 1), 0.035, 0.12)

# Striking point = origin. A long scooped back, offset break and lenticular
# cutting section, with two chipped fins tucked under the thick shoulder.
static func _ice(p: Studio.Pen) -> void:
	_billet(p, [Vector3(-0.08,-1.48,0.035), Vector3(-0.035,-1.29,0), Vector3(0,-0.98,0),
			Vector3(0.018,-0.71,0), Vector3(0.035,-0.42,-0.02), Vector3.ZERO],
			[Vector2(0.075,0.038),Vector2(0.185,0.105),Vector2(0.229,0.166),Vector2(0.212,0.175),
			Vector2(0.155,0.093), Vector2(0.009,0.008)], 7, RIME, Vector2(Stock.ICE,0), 0.048,-0.33)
	for i in 2:
		var d := _radial(0.72 + i*3.42)
		_billet(p, [d*0.19 + Vector3.DOWN*1.36, d*0.15 + Vector3.DOWN*1.12, d*0.07 + Vector3.DOWN*0.73],
				[Vector2(0.016,0.024),Vector2(0.080,0.064),Vector2(0.069,0.048)],
				5, RIME.lightened(0.18), Vector2(Stock.ICE, 0.6+i*0.2), 0.09,0.31)

static func _ice_spall(p: Studio.Pen) -> void:
	for i in 2:
		var at := _radial(0.4 + i*2.85) * (0.19 if i == 0 else 0.16)
		_billet(p, [at*1.12 + Vector3.DOWN*0.19, at + Vector3.DOWN*0.07, at*0.81],
				[Vector2(0.025,0.016),Vector2(0.052,0.040),Vector2(0.015,0.012)],
				5,RIME.lightened(0.24),Vector2(Stock.ICE,0),0.16,-0.29)

# The bay spans local x=0..1. A leaning burl rooted in that bay, with its
# bark peeled back at the fork. No arch straddles a safe doorway.
static func _briar(p: Studio.Pen) -> void:
	# Continuous shallow root skin tells the full width before the crown grows.
	_billet(p, [Vector3(0.50,-0.053,0),Vector3(0.50,0.066,0),Vector3(0.51,0.19,0.018)],
			[Vector2(0.5,0.11),Vector2(0.498,0.136),Vector2(0.368,0.066)],
			12,RIND.lightened(0.09),Vector2(Stock.BARK,0),0.0)
	_billet(p, [Vector3(0.26,-0.052,0),Vector3(0.27,0.15,-0.01),Vector3(0.31,0.58,0.02),
			Vector3(0.48,0.91,-0.025),Vector3(0.54,1.19,-0.015),Vector3(0.46,1.55,0.065),Vector3(0.53,1.82,0.08)],
			[Vector2(0.21,0.24),Vector2(0.204,0.239),Vector2(0.162,0.20),Vector2(0.151,0.18),
			Vector2(0.109,0.12),Vector2(0.065,0.07),Vector2(0.009,0.016)],11,RIND,Vector2(Stock.BARK,0.35),0.16,1.19)
	_billet(p, [Vector3(0.78,-0.047,0),Vector3(0.76,0.16,0.015),Vector3(0.66,0.48,0.07),
			Vector3(0.58,0.71,0.045),Vector3(0.65,0.97,0.02),Vector3(0.82,1.22,-0.065),Vector3(0.90,1.51,-0.08)],
			[Vector2(0.191,0.202),Vector2(0.178,0.183),Vector2(0.124,0.128),Vector2(0.125,0.134),
			Vector2(0.108,0.124),Vector2(0.060,0.071),Vector2(0.013,0.015)],9,RIND.lightened(0.13),Vector2(Stock.BARK,0.65),0.13,-1.06)
	# Ragged ribbons of freshly split wood have a dark back and a thick heel.
	for i in 3:
		var at := Vector3(0.49 if i != 1 else 0.68, 0.55+i*0.27, 0.055 if i%2 == 0 else -0.055)
		var v := Vector3(-0.19 if i != 1 else 0.17, 0.21, 0.065 if i != 1 else -0.07)
		_billet(p, [at,at+v*0.66,at+v+Vector3(0,0.09,0),at+v*0.96+Vector3(0,0.29,0)],
				[Vector2(0.075,0.084),Vector2(0.084,0.066),Vector2(0.052,0.043),Vector2(0.004,0.009)],
				5,SAP,Vector2(Stock.SAPWOOD,0.85),0.11,0.65)

# A sunk basin with overlapped, inward-facing plates. Build wedge solids,
# not wedge outlines. Slightly recessed orange subsoil shows in the breaks.
static func _crater(p: Studio.Pen) -> void:
	_billet(p, [Vector3.DOWN*0.06,Vector3.UP*0.026,Vector3.UP*0.045],
			[Vector2(0.96,0.96),Vector2(0.985,0.985),Vector2(0.91,0.91)], 27, LAVA.darkened(0.34),Vector2(Stock.MELT,0),0.0)
	# Fewer, wider shields leave visible fissures rather than hairline slivers.
	const PLATES := 11
	for i in PLATES:
		var a := TAU*i/PLATES
		var b := TAU*(i+1)/PLATES
		var l := _radial(a+0.030)
		var r := _radial(b-0.030)
		var m := _radial(lerpf(a,b,0.45))
		var h := 0.24 + 0.10*sin(i*2.12)
		var inner := m*(0.09+0.09*cos(i*1.7)) + Vector3.UP*0.062
		var v0 := l*0.56 + Vector3.UP*0.078
		var v1 := r*0.61 + Vector3.UP*0.081
		var v2 := r*0.88 + Vector3.UP*h
		var v3 := l*0.91 + Vector3.UP*(h+0.045)
		var toe := l*0.999 + Vector3.UP*0.018
		var end := r*0.995 + Vector3.UP*0.021
		var tag := Vector2(Stock.STONE,0.0)
		var ink := SCORIA.lightened(0.06*(i%4))
		p.tri(inner,v1,v0,ink.darkened(0.24),tag)
		p.quad(v0,v1,v2,v3,ink,tag)
		p.quad(v3,v2,end,toe,ink.darkened(0.13),tag)
		p.tri(v0,v3,toe,SCORIA,tag)
		p.tri(v1,end,v2,SCORIA,tag)
		p.quad(v0,toe,end,v1,SCORIA,tag)

# The meteor's pivot is its belly. Cooling basalt shields still float on the
# incandescent substrate; the truncation of one side is a fracture, not a tip.
static func _meteor(p: Studio.Pen) -> void:
	_billet(p, [Vector3(-0.05,-0.46,0),Vector3(-0.055,-0.32,0.025),Vector3(0,-0.10,0),
			Vector3(0.045,0.10,-0.015),Vector3(0.056,0.30,-0.035),Vector3(0.03,0.405,-0.025)],
			[Vector2(0.187,0.17),Vector2(0.407,0.32),Vector2(0.53,0.413),Vector2(0.51,0.43),
			Vector2(0.392,0.32),Vector2(0.27,0.217)],9,LAVA,Vector2(Stock.MELT,1),0.12,0.46)
	for i in 8:
		var d := _radial(TAU*i/8.0 + 0.14)
		var at := Vector3(d.x*0.395, 0.075*sin(i*1.42), d.z*0.313)
		_billet(p, [at*0.61+Vector3.DOWN*0.37,at+Vector3.DOWN*0.21,at+Vector3.UP*0.018,
				at*0.91+Vector3.UP*0.21,at*0.56+Vector3.UP*0.34],
				[Vector2(0.14,0.12),Vector2(0.219,0.183),Vector2(0.218,0.203),Vector2(0.204,0.182),Vector2(0.149,0.106)],
				5,SCORIA.lightened((i%3)*0.038),Vector2(Stock.STONE,1),0.21,0.52)

# A single open, hollow ablation wake, not transparent stacks through the
# stone. Alpha dies into the leading edge and along three torn leeward lips.
static func _mantle() -> ArrayMesh:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var pigments := PackedColorArray()
	var indices := PackedInt32Array()
	for j in 8:
		var t := j/7.0
		var smoke := Color(1.0,0.55,0.13).lerp(Color(0.34,0.24,0.28), t)
		for i in 18:
			var a := TAU*i/18.0
			var r := 0.38+0.275*sin(pow(t,0.72)*PI)-0.18*t + 0.055*sin(3.0*a+t*3.0)
			var y := -0.32 + t*(1.37 + 0.25*cos(a*3.0+0.3))
			points.append(Vector3(cos(a+t)*r+0.11*t,y,sin(a+t)*r*0.88-0.10*t*t))
			normals.append(_radial(a+t))
			pigments.append(Color(smoke, _wake_alpha(t,a)))
			if j > 0:
				var k := (j-1)*18+i
				var n := (j-1)*18+(i+1)%18
				indices.append_array(PackedInt32Array([k,n+18,k+18,k,n,n+18]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = pigments
	arrays[Mesh.ARRAY_INDEX] = indices
	var made := ArrayMesh.new()
	made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return made

static func _wake_alpha(t: float, a: float) -> float:
	return sin(t*PI)*(1.0-t*0.66)*(0.34+0.14*sin(3*a+t*5)+0.065*sin(5*a-t*5))

# Reservoir, bent bracket and counterweighted head. The lamp, not the whole
# post, rocks around the pin at y=1.55. Cable sockets remain at wick height.
static func _lantern(p: Studio.Pen) -> void:
	var foot := Vector3(-0.20,0,0.04)
	_billet(p, [foot,foot+Vector3.UP*0.075,foot+Vector3.UP*0.14,foot+Vector3.UP*0.23,
			foot+Vector3(-0.068,0.52,0),foot+Vector3(-0.084,1.30,0),foot+Vector3(-0.07,1.48,0),
			Vector3(-0.12,1.61,0.02),Vector3(0.013,1.63,0.0)],
			[Vector2(0.202,0.194),Vector2(0.212,0.204),Vector2(0.162,0.154),Vector2(0.09,0.084),
			Vector2(0.056,0.051),Vector2(0.04,0.038),Vector2(0.047,0.04),Vector2(0.055,0.044),Vector2(0.054,0.04)],
			8,BRASS.darkened(0.19),Vector2(Stock.BRONZE,0))
	_billet(p, [Vector3.UP*0.72,Vector3.UP*0.745,Vector3.UP*0.822,Vector3.UP*0.875,Vector3.UP*0.904],
			[Vector2(0.101,0.088),Vector2(0.183,0.153),Vector2(0.225,0.205),Vector2(0.216,0.19),Vector2(0.183,0.157)],
			10,BRASS,Vector2(Stock.BRONZE,1))
	_billet(p, [Vector3.UP*0.871,Vector3.UP*0.937,Vector3.UP*1.114,Vector3.UP*1.263,Vector3.UP*1.321],
			[Vector2(0.155,0.144),Vector2(0.194,0.171),Vector2(0.179,0.171),Vector2(0.125,0.110),Vector2(0.083,0.084)],
			9,OPAL,Vector2(Stock.WICK,1),0.02)
	for i in 4:
		var d := _radial(i*PI/2.0+0.4)
		_billet(p, [d*0.182+Vector3.UP*0.835,d*0.208+Vector3.UP*0.978,d*0.171+Vector3.UP*1.18,d*0.12+Vector3.UP*1.345],
				[Vector2(0.042,0.032),Vector2(0.033,0.026),Vector2(0.024,0.029),Vector2(0.037,0.039)],
				5,BRASS.darkened(0.2),Vector2(Stock.BRONZE,1))
	_billet(p, [Vector3.UP*1.303,Vector3.UP*1.346,Vector3.UP*1.394,Vector3.UP*1.472,Vector3.UP*1.56,Vector3.UP*1.605],
			[Vector2(0.192,0.18),Vector2(0.228,0.204),Vector2(0.183,0.15),Vector2(0.106,0.10),Vector2(0.04,0.039),Vector2(0.034,0.031)],
			10,BRASS,Vector2(Stock.BRONZE,1))
	_billet(p, [Vector3.UP*0.42,Vector3.UP*0.49,Vector3.UP*0.557,Vector3.UP*0.608,Vector3.UP*0.72],
			[Vector2(0.026,0.024),Vector2(0.094,0.086),Vector2(0.084,0.081),Vector2(0.025,0.026),Vector2(0.019,0.019)],
			8,BRASS,Vector2(Stock.WEIGHT,1))

static func _thread(p: Studio.Pen) -> void:
	# A tensioned film of wick oil, rounded triangular in section: broad at
	# the wicks, then gathering into overlapping folds between the posts.
	var path := PackedVector3Array()
	var cuts := PackedVector2Array()
	const SPANS := 12
	for j in SPANS + 1:
		var t := float(j) / SPANS
		var knuckle := 0.5 + 0.5*cos(3.0*TAU*t+0.81*sin(t*TAU))
		path.append(Vector3(0.011*sin(t*TAU),t,-0.034*sin(t*PI)))
		cuts.append(Vector2(0.125+0.090*knuckle,0.163-0.058*knuckle))
	_billet(p,path,cuts,5,OPAL,Vector2(Stock.SILK,0),0.09,2.45)
