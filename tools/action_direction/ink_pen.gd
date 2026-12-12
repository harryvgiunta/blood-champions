extends RefCounted
## Offline geometric vocabulary. All pieces of one beat occupy one uploaded
## indexed surface: UV2 = onset/end, CUSTOM0 = drift+material, CUSTOM1 = loft+heat.
const SIDES := 6
# Radians per second around a mounted page's local +Z. The parent retains
# the solved projectile heading and tip; a stationary spine can have a rotor.
var roll := 0.0
var _book: Dictionary
var _key: String
var _anchor: String
var _seconds: float
var _follow: bool
var _pos := PackedVector3Array()
var _norm := PackedVector3Array()
var _uv := PackedVector2Array()
var _age := PackedVector2Array()
var _ink := PackedColorArray()
var _velocity := PackedFloat32Array()
var _rise := PackedFloat32Array()
var _indices := PackedInt32Array()
var _drift := Vector3.ZERO
var _arc := Vector3.ZERO
var _timing := Vector2(0, 1)
var _bounds: AABB

static func page(book: Dictionary, key: String, anchor: String, seconds: float, follow := false):
	var pen = new()
	pen._book = book
	pen._key = key
	pen._anchor = anchor
	pen._seconds = seconds
	pen._follow = follow
	return pen

func motion(end_drift := Vector3.ZERO, arc := Vector3.ZERO, delay := 0.0, until := 1.0) -> void:
	_drift = end_drift
	_arc = arc
	_timing = Vector2(delay, until)

func _v(p: Vector3, n: Vector3, uv: Vector2, c: Color, kind: float, hot: float) -> void:
	_bounds = AABB(p, Vector3.ZERO) if _pos.is_empty() else _bounds.expand(p)
	_bounds = _bounds.expand(p + _drift).expand(p + _arc).expand(p + _drift + _arc)
	_pos.append(p)
	_norm.append(n)
	_uv.append(uv)
	_ink.append(c)
	_age.append(_timing)
	_velocity.append_array(PackedFloat32Array([_drift.x, _drift.y, _drift.z, kind]))
	_rise.append_array(PackedFloat32Array([_arc.x, _arc.y, _arc.z, hot]))

func _tri(a: int, b: int, c: int) -> void:
	_indices.append_array(PackedInt32Array([a, c, b]))

func _quad(a: int, b: int, c: int, d: int) -> void:
	_tri(a, b, c)
	_tri(a, c, d)

static func _ortho(axis: Vector3) -> Vector3:
	return axis.cross(Vector3.RIGHT if absf(axis.x) < 0.86 else Vector3.UP).normalized()

func face(a: Vector3, b: Vector3, c: Vector3, color: Color, hot := 0.2) -> void:
	var n := (b-a).cross(c-a).normalized()
	if n.is_zero_approx(): return
	var k := _pos.size()
	_v(a,n,Vector2.ZERO,color,0,hot)
	_v(b,n,Vector2(1,0),color,0,hot)
	_v(c,n,Vector2(0.5,1),color,0,hot)
	_tri(k,k+1,k+2)

func stroke(points: PackedVector3Array, width: float, color: Color, normal := Vector3.UP, hot := 1.0) -> void:
	if points.size() < 2 or width <= 0: return
	if points.size() == 2: points = PackedVector3Array([points[0],points[0].lerp(points[1],0.42),points[1]])
	var start := _pos.size()
	var prior := Vector3.ZERO
	for j in points.size():
		var u := float(j) / (points.size()-1)
		var axis := (points[mini(j+1,points.size()-1)]-points[maxi(j-1,0)]).normalized()
		if axis.is_zero_approx(): axis = Vector3.FORWARD
		var side := normal.cross(axis).normalized()
		if side.is_zero_approx(): side = _ortho(axis)
		if side.dot(prior) < 0: side = -side
		prior = side
		var wing := side * width * (0.06 + 0.44 * pow(maxf(0,sin(PI*u)),0.60))
		var n := axis.cross(side).normalized()
		_v(points[j]-wing,n,Vector2(u,0),color,1,hot)
		_v(points[j]+wing,n,Vector2(u,1),color,1,hot)
		if j > 0:
			var a := start + 2*j-2
			_quad(a,a+2,a+3,a+1)

func tube(points: PackedVector3Array, radius: float, color: Color, hot := 0.3) -> void:
	if points.size() < 2 or radius <= 0: return
	var k := _pos.size()
	var side := Vector3.ZERO
	for j in points.size():
		var axis := (points[mini(j+1,points.size()-1)]-points[maxi(j-1,0)]).normalized()
		if axis.is_zero_approx(): axis = Vector3.FORWARD
		side = side.slide(axis).normalized()
		if side.is_zero_approx(): side = _ortho(axis)
		var y := axis.cross(side)
		for i in SIDES:
			var a := TAU * i / SIDES
			var n := side * cos(a) + y * sin(a)
			_v(points[j]+n*radius,n,Vector2(float(j)/(points.size()-1),float(i)/SIDES),color,0,hot)
			if j > 0:
				var n0 := k+(j-1)*SIDES+i
				var n1 := k+(j-1)*SIDES+((i+1)%SIDES)
				_quad(n0,n1,n1+SIDES,n0+SIDES)

func shard(center: Vector3, axis: Vector3, length: float, width: float, color: Color, hot := 0.12) -> void:
	var dir := axis.normalized()
	if dir.is_zero_approx(): dir = Vector3.UP
	var x := _ortho(dir)*width*0.52
	var y := dir.cross(x)*0.78
	var h := dir*length
	var seam := center-h*0.12
	var belt := PackedVector3Array([seam+x,seam+y+h*0.14,seam-x*0.8,seam-y-h*0.11])
	for i in 4:
		var b := belt[(i+1)%4]
		face(belt[i],b,center+h*0.5,color,hot)
		face(b,belt[i],center-h*0.5+x*0.12,color.darkened(0.15),hot)

func hoop(center: Vector3, normal: Vector3, radius: float, width: float, color: Color, start := 0.0, sweep := TAU) -> void:
	var n := normal.normalized()
	if n.is_zero_approx(): n = Vector3.UP
	var x := _ortho(n)
	var y := n.cross(x)
	var path := PackedVector3Array()
	var count := maxi(4,ceili(32*absf(sweep)/TAU))
	for i in count+1:
		var a := start + sweep*i/count
		path.append(center+(x*cos(a)+y*sin(a))*radius)
	# Rings must still read when edge-on. A narrow faceted tube supplies a
	# real thickness for sonic collars as well as the front view of a halo.
	tube(path,width*0.5,color,0.88)

func spark(at: Vector3, dir: Vector3, length: float, width: float, color: Color) -> void:
	shard(at + dir.normalized()*length*0.36,dir,length,width,color,1.38)

func puff(at: Vector3, diameter: float, color: Color) -> void:
	var k := _pos.size()
	var corners := [Vector2(0,0), Vector2(1,0), Vector2(1,1), Vector2(0,1)]
	for uv: Vector2 in corners:
		# The GPU opens the quad in view space; CPU bounds still include it.
		_v(at,Vector3.UP,uv,color,2,diameter)
	_bounds = _bounds.expand(at+Vector3.ONE*diameter*0.5).expand(at-Vector3.ONE*diameter*0.5)
	_quad(k,k+1,k+2,k+3)

func finish() -> void:
	if _book.has(_key) or _indices.is_empty() or not _key.contains("/") or _seconds <= 0:
		push_error("Invalid or duplicate performance ink: " + _key)
		_book["!invalid"] = true
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _pos
	arrays[Mesh.ARRAY_NORMAL] = _norm
	arrays[Mesh.ARRAY_TEX_UV] = _uv
	arrays[Mesh.ARRAY_TEX_UV2] = _age
	arrays[Mesh.ARRAY_COLOR] = _ink
	arrays[Mesh.ARRAY_CUSTOM0] = _velocity
	arrays[Mesh.ARRAY_CUSTOM1] = _rise
	arrays[Mesh.ARRAY_INDEX] = _indices
	var surface := ArrayMesh.new()
	var flags := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT | Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT
	surface.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},flags)
	surface.custom_aabb = _bounds.grow(0.22)
	surface.resource_name = _key
	_book[_key] = {"mesh":surface,"anchor":_anchor,"seconds":_seconds,"follow":_follow}
	if roll != 0.0: _book[_key].roll = roll
