extends "res://scripts/roguelite/elites/elite_rite.gd"
## Commit the diagrams once, on the terrain the cast was made on. A track's
## knots and clock drive its preview, moving mesh and swept damage alike.
const Atelier := preload("res://scripts/vfx/atelier.gd")
const Art := preload("res://scripts/roguelite/elites/mirror_rites_art.gd")
const SILVERING := preload("res://scripts/roguelite/elites/mirror_rites.gdshader")
const AIR := preload("res://scripts/roguelite/elites/mirror_rites_air.gdshader")
const BOOK := {
	"counterwheels": {"label": "Counterwheels", "windup": 1.05, "duration": 1.96, "range": 20.0},
	"returning_falx": {"label": "Returning Falx", "windup": 1.15, "duration": 2.66, "range": 18.0},
	"glass_march": {"label": "Glass March", "windup": 1.15, "duration": 2.35, "range": 18.0},
	"scissor_gates": {"label": "Scissor Gates", "windup": 1.30, "duration": 2.53, "range": 17.0},
	"gambler_tiles": {"label": "Gambler's Tiles", "windup": 1.22, "duration": 2.98, "range": 17.0},
}
const CHEST := Vector3(0, 0.95, 0)
const PANEL_HALF := 0.66
const PANEL_DEPTH := 0.12
const BEAT := 0.82
const HOT := 0.23
const TILE_RADIUS := 1.30
const TILE_PITCH := 1.96
# hurt_line includes the torso capsule. Mark the feet-space limit, not just the tip.
const TORSO_PAD := 0.25

class Track:
	var points := PackedVector3Array() # World positions at blade / torso height.
	var times := PackedFloat32Array()
	var radius: float
	var damage: float
	var spin: float
	var grounded: bool
	var group: int
	var heading := Vector3.FORWARD
	var art_frame := Basis.IDENTITY
	var art_key := 0.0

	func segment(t: float) -> int:
		return clampi(times.bsearch(t) - 1, 0, times.size() - 2)

	func sample(t: float, i: int) -> Vector3:
		return points[i].lerp(points[i+1], clampf(inverse_lerp(times[i], times[i+1], t), 0.0, 1.0))

class Pane:
	var foot: Vector3
	var slope: Vector2
	var group: int

var _tracks: Array[Track] = []
var _panes: Array[Pane] = []
var _pane_paints: Array[ShaderMaterial] = []
var _route_paint: ShaderMaterial
var _piece_paint: ShaderMaterial
var _pieces: MultiMesh
var _vapour: MultiMesh
var _forward: Vector3
var _side: Vector3
var _reach: float
var _hand: int

func _on_build() -> void:
	var delta := target - origin
	delta.y = 0.0
	_reach = delta.length()
	_forward = delta.normalized() if _reach > 0.02 else facing.slide(Vector3.UP).normalized()
	if _forward.is_zero_approx():
		_forward = Vector3.FORWARD
	_side = _forward.cross(Vector3.UP)
	_hand = 1 if (seed_value & 1) == 0 else -1
	match rite:
		"counterwheels": _cast_wheels()
		"returning_falx": _cast_falx()
		"glass_march": _cast_march()
		"scissor_gates": _cast_gates()
		"gambler_tiles": _cast_tiles()
	if not _tracks.is_empty():
		_make_routes()
		_piece_paint = _paint(0)
		_pieces = _batch(Art.surface(rite), _piece_paint, _tracks.size(), true)
		_vapour = _batch(Art.vapour(), _paint(3), _tracks.size(), true)
		_draw_tracks(age)
	elif not _panes.is_empty():
		_draw_tiles(age)

func _on_step(previous: float, now: float) -> void:
	if not _tracks.is_empty():
		_draw_tracks(now)
		if not mirror and now >= 0.0 and previous < now:
			var bodies: Array = targets() if rite == "scissor_gates" else []
			for tr in _tracks:
				_sweep(tr, maxf(0.0, previous), now, bodies)
	elif not _panes.is_empty():
		_draw_tiles(now)
		if not mirror and now >= 0.0 and previous < now:
			for beat in 4:
				var strike := beat * BEAT
				if now >= strike and previous < strike + HOT:
					_strike_tiles(beat)

func _new_track(start: Vector3, begin: float, width: float, hit: float, on_ground: bool, group: int) -> Track:
	var tr := Track.new()
	tr.points.append(start)
	tr.times.append(begin)
	tr.radius = width
	tr.damage = hit
	tr.grounded = on_ground
	tr.group = group
	return tr

func _clear(a: Vector3, b: Vector3) -> bool:
	return clip_end(a, b).distance_squared_to(b) < 0.0004

# Stop at the first blocked knot; never resume on the far side of a wall.
# On the floor use chest-height rays so dirt isn't mistaken for a wall.
func _append_knot(tr: Track, goal: Vector3, until: float) -> bool:
	var a := tr.points[-1]
	if tr.grounded:
		var foot := floor_at(Vector3(goal.x, a.y - CHEST.y, goal.z))
		goal = foot + CHEST
		if absf(goal.y - a.y) > 0.85:
			return false
	var v := goal - a
	if v.length_squared() < 0.0001:
		return false
	var hit := clip_end(a, goal)
	var fraction := clampf((hit - a).dot(v) / v.length_squared(), 0.0, 1.0)
	if tr.grounded:
		var edge := v.cross(Vector3.UP).normalized() * tr.radius
		for sign_edge in [-1.0, 1.0]:
			var offset := edge * float(sign_edge)
			var side_hit := clip_end(a + offset, goal + offset)
			fraction = minf(fraction, clampf((side_hit - (a + offset)).dot(v) / v.length_squared(), 0.0, 1.0))
	if fraction * v.length() > 0.025:
		tr.points.append(a + v * fraction)
		tr.times.append(lerpf(tr.times[-1], until, fraction))
	return fraction > 0.999

func _keep(tr: Track) -> void:
	if tr.points.size() > 1:
		tr.heading = (tr.points[1] - tr.points[0]).slide(Vector3.UP).normalized()
		_tracks.append(tr)

func _cast_wheels() -> void:
	var travel := clampf(_reach + 3.0, 9.0, 23.0)
	for blade in 5:
		var lane := blade - 2
		var sign_bend := _hand * (1 if blade % 2 == 0 else -1)
		var start := origin + CHEST + _side * lane * 0.19
		if lane != 0 and not _clear(origin + CHEST, start): continue
		var tr := _new_track(start, 0.0, 0.54, 14.0, false, 0)
		tr.spin = float(sign_bend) * 13.5
		for k in range(1, 25):
			var u := k / 24.0
			# The sine changes sides halfway downrange. Separation at the
			# far end is real, so a gap can be read between adjacent rims.
			var bend := sin(TAU * u) * sin(PI * u) * (1.12 + absf(lane) * 0.24)
			var p := start + _forward * (travel * u) + _side * (travel * lane * 0.13 * u + sign_bend * bend)
			p.y += (target.y-origin.y) * clampf(u*travel/maxf(_reach, 1.0), 0.0, 1.0)
			if not _append_knot(tr, p, u*1.72): break
		_keep(tr)

func _cast_falx() -> void:
	var throw_length := clampf(_reach, 4.0, 18.0)
	var start := origin + CHEST
	var far := start + _forward * throw_length
	far.y = target.y + CHEST.y
	var bow := _side * _hand * clampf(throw_length*0.25, 1.65, 4.1)
	var tr := _new_track(start, 0.0, 0.89, 17.0, false, 0)
	tr.spin = -_hand * 10.0
	# Two cubic throws sharing the tangent at the hook. The inside edge
	# comes back by a different corridor; never teleport a second missile.
	for k in range(1, 37):
		var p: Vector3
		var t: float
		if k <= 18:
			var u := k / 18.0
			p = start.bezier_interpolate(start.lerp(far, 0.42)-bow*0.63, far+_forward*1.7-bow, far, u)
			t = u * 1.05
		else:
			var u := (k-18) / 18.0
			p = far.bezier_interpolate(far-_forward*1.7+bow, start.lerp(far, 0.49)+bow*1.85, start, u)
			t = 1.05 + 1.37*u
		if not _append_knot(tr, p, t): break
	_keep(tr)

func _cast_march() -> void:
	if not _clear(origin + CHEST, target + CHEST): return
	var offsets := [0, -1, 1]
	for i in 3:
		var centre := target + _side * (int(offsets[i]) * _hand * 2.5)
		var axis := _forward * (-1.0 if i == 1 else 1.0)
		_ground_lane(centre-axis*4.7, axis*9.4, 0.71*i, 0.63, 0.53, 15.0, i)

func _cast_gates() -> void:
	if not _clear(origin + CHEST, target + CHEST): return
	for gate in 2:
		# Two diagonals, each with a pair of deliberately absent panels.
		var axis := _forward.rotated(Vector3.UP, (1.0 if gate == 0 else -1.0)*PI*0.25)
		var across := axis.cross(Vector3.UP)
		var gap_side := _hand * (1 if gate == 0 else -1)
		for i in range(-4, 5):
			if i*gap_side == 1 or i*gap_side == 2: continue
			var start := target + across * (i*1.30) - axis * 4.35
			_ground_lane(start, axis*8.7, 0.23*gate, 2.00, PANEL_HALF, 14.0, gate)

func _ground_lane(start: Vector3, travel: Vector3, begin: float, seconds: float, width: float, hit: float, group: int) -> void:
	var foot := floor_at(start)
	if absf(foot.y - target.y) > 2.7 or not _clear(target + CHEST, foot + CHEST): return
	var tr := _new_track(foot + CHEST, begin, width, hit, true, group)
	var knots := 6 if rite == "scissor_gates" else 12
	for k in range(1, knots + 1):
		var u := float(k) / knots
		if not _append_knot(tr, foot + travel*u, begin + seconds*u): break
	_keep(tr)

func _paint(motif: int) -> ShaderMaterial:
	var paint := ShaderMaterial.new()
	if motif in [1,3]:
		paint.shader = AIR
		paint.set_shader_parameter(&"smoke", motif == 3)
		paint.set_shader_parameter(&"panel", rite == "scissor_gates")
	else:
		paint.shader = SILVERING
		paint.set_shader_parameter(&"motif", motif)
		paint.set_shader_parameter(&"march", rite == "glass_march")
		paint.set_shader_parameter(&"gate", rite == "scissor_gates")
	paint.set_shader_parameter(&"seconds", age)
	return paint

func _batch(mesh: Mesh, paint: ShaderMaterial, count: int, custom: bool) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = custom
	mm.mesh = mesh
	mm.instance_count = count
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = paint
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.extra_cull_margin = 1.5
	add_child(node)
	return mm

func _make_routes() -> void:
	var pen := Atelier.Pen.new()
	for tr in _tracks:
		var p := tr.points.duplicate()
		tr.art_frame = Basis.looking_at(tr.heading if tr.grounded else _forward, Vector3.UP)
		tr.art_key = fposmod((tr.points[0]-origin).dot(_side)*0.83+tr.group*0.37,1.0)
		for i in p.size():
			p[i] -= origin
			if tr.grounded: p[i].y -= CHEST.y - 0.065
		var ink := Art.FOIL if tr.group % 2 == 0 and tr.spin >= 0.0 else Color(1.0, 0.37, 0.47)
		var panel := rite == "scissor_gates"
		var width := tr.radius if panel else tr.radius + TORSO_PAD
		# Split into actual timed chords. Shared mitres seal the strip at
		# each bend; no chord interpolation across the falx's apex.
		var last_edge := Vector3.ZERO
		for i in p.size()-1:
			# Knot 18 is the falx's shared hook. A throw clipped before it
			# shows only the outbound silver; do not split a shortened path in half.
			if rite == "returning_falx":
				ink = Art.FOIL if i < 18 else Color(1.0, 0.37, 0.47)
			var along := (p[i+1] - p[i]).slide(Vector3.UP).normalized()
			var edge := Vector3.UP.cross(along) * width
			if i == 0: last_edge = edge
			var next_edge := edge
			if i+2 < p.size():
				var following := (p[i+2]-p[i+1]).slide(Vector3.UP).normalized()
				next_edge = Vector3.UP.cross((along + following).normalized()) * width
			# Pen.quad's U runs from its first to second corner.
			pen.quad(p[i]-last_edge, p[i+1]-next_edge, p[i+1]+next_edge, p[i]+last_edge, ink, Vector2(tr.times[i],tr.times[i+1]))
			last_edge = next_edge
			if i == 0:
				_route_cap(pen, p[i], -along, width, panel, ink, tr.times[i])
			if i+2 == p.size():
				_route_cap(pen, p[i+1], along, width, panel, ink, tr.times[i+1])
	var lines := MeshInstance3D.new()
	lines.mesh = pen.finish()
	_route_paint = _paint(1)
	lines.material_override = _route_paint
	lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lines)

func _route_cap(pen: Atelier.Pen, point: Vector3, outward: Vector3, width: float, panel: bool, ink: Color, at: float) -> void:
	var side := outward.cross(Vector3.UP) * width
	var clock := Vector2(at, at)
	if panel:
		var tip := point + outward * PANEL_DEPTH
		pen.quad(point-side, tip-side, tip+side, point+side, ink, clock)
	else:
		var edge := point + side
		for i in range(1, 9):
			var angle := PI * i / 8.0
			var next := point + side*cos(angle) + outward*(width*sin(angle))
			pen.tri(point, edge, next, ink, clock)
			edge = next

func _draw_tracks(t: float) -> void:
	_route_paint.set_shader_parameter(&"seconds", t)
	_piece_paint.set_shader_parameter(&"seconds", t)
	var n := 0
	var wisps := 0
	for tr in _tracks:
		var end := float(tr.times[-1])
		if t > end + 0.19: continue
		var i := tr.segment(t)
		var at := tr.sample(t, i) - origin
		var start := float(tr.times[0])
		var local_time := t - start
		var closing := clampf((t-end)/0.19,0.0,1.0)
		var key := tr.art_key
		var basis: Basis
		if tr.grounded:
			at -= CHEST
			basis = tr.art_frame
		else:
			# Spin about the lens axle while that axle itself banks and rolls.
			# Clock the turn even in the launch rest, but never advance the knot.
			var flight := maxf(local_time,0.0)
			var spin_clock := flight-0.10*(1.0-exp(-8.0*flight))+0.20*minf(local_time,0.0)
			var bank := 0.46 + 0.63*sin(t*4.8+key*TAU)
			if rite == "returning_falx":
				bank = _hand*(0.48 + 2.65*spin_clock + 0.21*sin(t*4.0))
			basis = tr.art_frame * Basis(Vector3.FORWARD,bank) * Basis(Vector3.RIGHT,0.26*sin(3.2*t+key*TAU)) * Basis(Vector3.UP,tr.spin*spin_clock+key*TAU)
			basis = basis.scaled(Vector3.ONE*lerpf(0.60,1.0,smoothstep(-windup,-0.04,local_time)))
		var charge := smoothstep(-windup,0.0,local_time)
		_pieces.set_instance_transform(n, Transform3D(basis, at))
		_pieces.set_instance_custom_data(n, Color(charge,closing,key,float(local_time >= 0.0 and t <= end)))
		if closing > 0.0:
			var pivot := at + (Vector3.UP*(0.67 if rite=="scissor_gates" else 0.94) if tr.grounded else Vector3.ZERO)
			var breadth := tr.radius*(0.42 if rite=="scissor_gates" else 0.99)
			var size := Vector3(breadth,1.03 if tr.grounded else 0.57,breadth)
			_vapour.set_instance_transform(wisps, Transform3D(Basis(Vector3.UP,key*TAU).scaled(size),pivot))
			_vapour.set_instance_custom_data(wisps, Color(0,closing,0,1))
			wisps += 1
		n += 1
	_pieces.visible_instance_count = n
	_vapour.visible_instance_count = wisps

func _sweep(tr: Track, previous: float, now: float, bodies: Array) -> void:
	var start := maxf(previous, tr.times[0])
	var stop := minf(now, tr.times[-1])
	if start > stop: return
	for i in range(tr.segment(start), tr.segment(stop)+1):
		var a := tr.sample(start, i)
		var b := tr.sample(stop, i)
		if rite == "scissor_gates":
			_panel_hit(a, b, tr.heading, bodies, tr.damage)
		else:
			hurt_line(a, b, tr.radius, tr.damage, 0)

# Unlike a projectile, a moving panel sweeps a broad rectangle, not a
# capsule. Its short ends never round out into the adjacent missing panels.
func _panel_hit(a: Vector3, b: Vector3, axis: Vector3, bodies: Array, hit: float) -> void:
	var across := axis.cross(Vector3.UP)
	var run := (b-a).dot(axis)
	for body: Node3D in bodies:
		var delta := body.global_position - a
		var x := delta.dot(across)
		var z := delta.dot(axis)
		if absf(x) > PANEL_HALF or z < -PANEL_DEPTH or z > run + PANEL_DEPTH: continue
		var intercept := a.lerp(b, clampf(z/maxf(run,0.001), 0.0, 1.0))
		var above := body.global_position.y - (intercept.y - CHEST.y)
		if above >= -0.75 and above <= 1.45:
			hurt_body(body, hit, 0, intercept)

func _cast_tiles() -> void:
	if not _clear(origin + CHEST, target + CHEST): return
	var axis_u := (_side + _forward).normalized()
	var axis_v := (_side - _forward).normalized()
	var groups: Array[int] = [0, 0]
	for row in range(-2, 3):
		for col in range(-2, 3):
			var at := target + (axis_u*row + axis_v*col)*TILE_PITCH
			var pane := _lay_pane(at, posmod(row+col+(seed_value & 1), 2))
			if pane != null:
				_panes.append(pane)
				groups[pane.group] += 1
	for group in 2:
		var paint := _paint(2)
		paint.set_shader_parameter(&"pips", group+1)
		_pane_paints.append(paint)
		if groups[group] == 0: continue
		var mm := _batch(Art.surface(rite), paint, groups[group], false)
		var i := 0
		for pane in _panes:
			if pane.group != group: continue
			var x := _side * TILE_RADIUS + Vector3.UP * (TILE_RADIUS*pane.slope.x)
			var z := -_forward * TILE_RADIUS - Vector3.UP * (TILE_RADIUS*pane.slope.y)
			mm.set_instance_transform(i, Transform3D(Basis(x, Vector3.UP*TILE_RADIUS, z), pane.foot-origin+Vector3.UP*0.09))
			i += 1

func _lay_pane(at: Vector3, group: int) -> Pane:
	var foot := floor_at(at)
	if absf(foot.y-target.y) > 2.4: return null
	if at.distance_squared_to(target) > 0.01 and not _clear(target+CHEST, foot+CHEST): return null
	var slope := Vector2.ZERO
	# Reject folded/unsupported panes at a ledge rather than painting a
	# horizontal warning through the rock or above somebody's head.
	for i in 2:
		var axis := _side if i == 0 else _forward
		var a := floor_at(foot - axis*TILE_RADIUS)
		var b := floor_at(foot + axis*TILE_RADIUS)
		if absf(b.y-a.y) > TILE_RADIUS or absf((a.y+b.y)*0.5-foot.y) > 0.20: return null
		if not _clear(a+CHEST, b+CHEST): return null
		slope[i] = (b.y-a.y)/(2.0*TILE_RADIUS)
	var pane := Pane.new()
	pane.foot = foot
	pane.slope = slope
	pane.group = group
	return pane

func _draw_tiles(t: float) -> void:
	var closing := smoothstep(3.0*BEAT+HOT, duration, t)
	for group in _pane_paints.size():
		var flip := 0.0
		var heat := 0.0
		var struck := false
		for beat in range(group, 4, 2):
			var dt := t - beat*BEAT
			struck = struck or (dt >= 0.0 and dt <= HOT)
			var settle := 1.0 - smoothstep(HOT, HOT+0.22, dt)
			flip = maxf(flip, smoothstep(-0.31, 0.0, dt) * settle)
			# The next face catches the light on approach; only the booked
			# contact window gets the fully silvered striking face.
			if dt < 0.0 and (beat == 0 or dt >= -BEAT):
				heat = maxf(heat, 0.24 + 0.76*smoothstep(-0.68, -0.06, dt))
		var paint := _pane_paints[group]
		paint.set_shader_parameter(&"flip", flip)
		paint.set_shader_parameter(&"heat", heat)
		paint.set_shader_parameter(&"struck", struck)
		paint.set_shader_parameter(&"dissolve", closing)
		paint.set_shader_parameter(&"seconds", t)

func _strike_tiles(beat: int) -> void:
	for body: Node3D in targets():
		for pane in _panes:
			if pane.group != beat % 2: continue
			var d := body.global_position - pane.foot
			var x := d.dot(_side)
			var z := d.dot(_forward)
			if absf(x) + absf(z) > TILE_RADIUS: continue
			var above := d.y - x*pane.slope.x - z*pane.slope.y
			if above >= -0.30 and above <= 0.62:
				hurt_body(body, 11.0, beat, pane.foot+CHEST)
			break
