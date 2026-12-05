extends "res://scripts/roguelite/elites/elite_rite.gd"
## Five committed workings. Placement and contacts are world-space; only the
## final mesh transforms are relative to this (possibly lifted) cast root.
const Atelier = preload("res://scripts/vfx/atelier.gd")
const Art = preload("res://scripts/roguelite/elites/caldera_rites_mesh.gd")
const Ink = preload("res://scripts/roguelite/elites/caldera_rites.gdshader")
const BOOK := {
	"cinder_tempest": {"label":"Cinder Tempest", "windup":1.05, "duration":2.05, "range":8.2},
	"vitriol_cloud": {"label":"Vitriol Cloud", "windup":1.15, "duration":2.38, "range":16.0},
	"slag_causeway": {"label":"Slag Causeway", "windup":0.95, "duration":2.08, "range":15.0},
	"black_bells": {"label":"Black Bells", "windup":1.20, "duration":3.48, "range":15.0},
	"kiln_jaws": {"label":"Kiln Jaws", "windup":1.05, "duration":1.66, "range":13.0},
}
const FRONT_GAP := 0.60
const FRONT_LIVE := 0.43
const SHOWER_GAP := 0.75
const SHOWER_RADIUS := 2.25
const SLAB_GAP := 0.19
const SLAB_LIVE := 0.37
const CHORDS := 20
const BELL_START := 0.55
const BELL_END := 5.05
const BELL_TRAVEL := 1.03
const BELL_GAP := 1.08
const JAW_CLOSE := 0.34
const JAW_GAP := 0.85

class Piece:
	var a: Vector3
	var b: Vector3
	var foot: Vector3
	var axis: Vector3
	var beat: int
	var hot := false
	var drawing: MeshInstance3D
	var tell: MeshInstance3D

class Toll:
	var foot: Vector3
	var beat: int
	var sounded := false
	var tower: MeshInstance3D
	var rim: MultiMeshInstance3D
	var bearings := PackedVector3Array()
	var limits := PackedFloat32Array()
	var near_y := PackedFloat32Array()
	var middle_y := PackedFloat32Array()
	var edge_y := PackedFloat32Array()
	var points := PackedVector3Array()

var _cuts: Array[Piece] = []
var _tolls: Array[Toll] = []
var _clapper: AudioStreamPlayer3D
var _pigment: ShaderMaterial
var _hot_pigment: ShaderMaterial
var _direction: Vector3
var _across: Vector3
var _patch: Vector3
var _cloud: MeshInstance3D
var _rain: MeshInstance3D
var _border: MeshInstance3D
var _cloud_y: float
var _cloud_depth: float

func _on_build() -> void:
	_pigment = ShaderMaterial.new()
	_pigment.shader = Ink
	# Sections in different ranks can be live and charred on the same frame.
	# Share two paints per cast; never copy a material per segment or per beat.
	if rite in ["cinder_tempest", "slag_causeway", "kiln_jaws"]:
		_hot_pigment = _pigment.duplicate()
		_hot_pigment.set_shader_parameter(&"contact_hot", true)
	_direction = (target - origin).slide(Vector3.UP).normalized()
	if _direction.is_zero_approx():
		_direction = facing.slide(Vector3.UP).normalized()
	if _direction.is_zero_approx():
		_direction = Vector3.FORWARD
	_across = _direction.cross(Vector3.UP)
	match rite:
		"cinder_tempest": _lay_fronts()
		"vitriol_cloud": _gather_cloud()
		"slag_causeway": _lay_stones()
		"black_bells": _hang_bells()
		"kiln_jaws": _set_jaws()
	# Start in the real windup pose even on the frame the node is attached.
	_on_step(-windup, -windup)

func _on_step(previous: float, now: float) -> void:
	_pigment.set_shader_parameter(&"seconds", now)
	if _hot_pigment:
		_hot_pigment.set_shader_parameter(&"seconds", now)
	match rite:
		"cinder_tempest": _light_fronts(previous, now)
		"vitriol_cloud": _shower(previous, now)
		"slag_causeway": _split_stones(previous, now)
		"black_bells": _ring_bells(previous, now)
		"kiln_jaws": _strike_jaws(previous, now)

func _stamp(label: String, key: StringName, draw: Callable, foot: Vector3) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = label
	node.mesh = Atelier.mesh(key, draw)
	node.material_override = _pigment
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	node.position = foot - origin
	return node

func _new_cut(a: Vector3, b: Vector3, beat: int) -> Piece:
	var cut := Piece.new()
	cut.a = a
	cut.b = b
	cut.foot = (a + b) * 0.5
	cut.axis = (b - a).slide(Vector3.UP).normalized()
	cut.beat = beat
	_cuts.append(cut)
	return cut

func _paint_cut(cut: Piece, hot: bool) -> void:
	if cut.hot == hot:
		return
	cut.hot = hot
	cut.drawing.material_override = _hot_pigment if hot else _pigment
	if cut.tell:
		cut.tell.material_override = cut.drawing.material_override

# X follows the surface from a to b. Shearing instead of pitching keeps fire
# and teeth upright and preserves their claimed width in the horizontal plane.
func _across_basis(a: Vector3, b: Vector3, height: float = 1.0) -> Basis:
	var half := (b - a) * 0.5
	var normal := half.cross(Vector3.UP).normalized()
	return Basis(half, Vector3.UP * height, normal)

func _reachable(a: Vector3, b: Vector3) -> bool:
	var from := a + Vector3.UP * 0.8
	var to := b + Vector3.UP * 0.8
	return clip_end(from, to).distance_squared_to(to) < 0.045

func _during(previous: float, now: float, start: float, span: float) -> bool:
	return now >= start and previous <= start + span

# Four separate flaming ramparts at each radius. The change of bearing is small
# enough that adjacent ranks do not seal each other's escape routes.
func _lay_fronts() -> void:
	var turn := (seed_value % 181) * 0.005
	for rank in 3:
		var radius := 2.65 + rank * 2.36
		for i in 4:
			var radial := _direction.rotated(Vector3.UP, turn + i * PI / 2.0 + rank * 0.16)
			var tangent := radial.cross(Vector3.UP)
			var center := floor_at(origin + radial * radius)
			var half := 0.98 + rank * 0.39
			var a := floor_at(center - tangent * half)
			var b := floor_at(center + tangent * half)
			if not _reachable(origin, center) or not _reachable(center, a) or not _reachable(center, b) or absf(b.y - a.y) > 1.4:
				continue
			var cut := _new_cut(a, b, rank)
			cut.drawing = _stamp("Eruption", &"caldera/front", Art.front, cut.foot)
			cut.drawing.custom_aabb = cut.drawing.mesh.get_aabb().grow(0.24)
			cut.tell = _stamp("StokedBank", &"caldera/bank", Art.bank, cut.foot)
			cut.tell.basis = _across_basis(a,b)

func _light_fronts(previous: float, now: float) -> void:
	for cut in _cuts:
		var beat := cut.beat * FRONT_GAP
		var t := now - beat
		_paint_cut(cut, t >= 0.0 and t <= FRONT_LIVE)
		cut.tell.visible = t < FRONT_LIVE + 0.16
		cut.drawing.visible = t >= -0.25 and t < FRONT_LIVE + 0.17
		if cut.drawing.visible:
			var draw := smoothstep(-0.25,-0.08,t) * (1.0 - 0.42*smoothstep(-0.08,0.0,t))
			var burst := smoothstep(-0.012,0.082,t)
			var settle := 1.0 - smoothstep(FRONT_LIVE-0.035,FRONT_LIVE+0.17,t)
			var h := (0.13*draw + burst*(1.05-0.16*smoothstep(0.08,0.21,t))) * settle
			cut.drawing.basis = _across_basis(cut.a,cut.b,maxf(0.012,h))
		if not mirror and _during(previous,now,beat,FRONT_LIVE):
			hurt_line(cut.a + Vector3.UP * 0.7, cut.b + Vector3.UP * 0.7, 0.43, 14.0, cut.beat)

# Look upward in world space over the *whole* cloud, not downward from a
# guessed absolute altitude. The visible cave vault sags up to 1.75m below
# its backing collider (cave_rock.gd); reserve that too when a roof is found.
func _gather_cloud() -> void:
	_patch = floor_at(target)
	if not _reachable(origin, _patch):
		return
	var crown := _patch.y + 4.95
	for i in 9:
		var offset := Vector3.ZERO if i == 8 else _direction.rotated(Vector3.UP, TAU * i / 8.0) * 2.29
		var base := floor_at(_patch + offset) + Vector3.UP * 0.14
		var top := base + Vector3.UP * 7.2
		var limit := clip_end(base, top)
		if limit.y < top.y - 0.20:
			crown = minf(crown, limit.y - 1.82)
	if crown <= _patch.y + 0.42:
		return
	_cloud_depth = minf(1.0, (crown - _patch.y) * 0.23)
	_cloud_y = crown - _cloud_depth * 1.04
	_cloud = _stamp("SquallShelf", &"caldera/cloud", Art.cloud, _patch)
	_cloud.custom_aabb = _cloud.mesh.get_aabb().grow(0.12)
	_border = _stamp("EtchedAcidRim", &"caldera/acid", Art.acid_mark, _patch)
	var e := floor_at(_patch + Vector3.RIGHT * SHOWER_RADIUS)
	var w := floor_at(_patch + Vector3.LEFT * SHOWER_RADIUS)
	var n := floor_at(_patch + Vector3.BACK * SHOWER_RADIUS)
	var s := floor_at(_patch + Vector3.FORWARD * SHOWER_RADIUS)
	var grade := Basis((e-w)/(2.0*SHOWER_RADIUS),Vector3.UP,(n-s)/(2.0*SHOWER_RADIUS))
	_border.basis = grade
	_rain = _stamp("VitriolDownpour", &"caldera/rain", Art.rain, _patch)
	_rain.basis = grade
	var fall_height := maxf(0.12, _cloud_y - _patch.y - _cloud_depth * 0.39)
	_pigment.set_shader_parameter(&"fall_height", fall_height)
	_rain.custom_aabb = AABB(Vector3(-2.4,-0.08,-2.4),Vector3(4.8,fall_height+0.56,4.8))

func _shower(previous: float, now: float) -> void:
	if not _cloud:
		return
	var gather := smoothstep(-windup, -0.12, now)
	var clear := 1.0 - smoothstep(2.04,2.38,now)
	var mass := (0.16 + 0.84 * gather) * maxf(clear,0.015)
	var beat := fposmod(now, SHOWER_GAP)
	var laden := (0.5+0.5*cos(TAU*beat/SHOWER_GAP)) * gather * clear
	_cloud.position = _patch - origin + Vector3.UP * (_cloud_y - _patch.y - _cloud_depth*(0.15*(1.0-gather)+0.065*laden))
	_cloud.rotation.y = 0.12*(1.0 - gather) + 0.085*(1.0 - clear)
	_cloud.scale = Vector3(mass, mass*_cloud_depth*(0.94+0.06*laden), mass*(0.91+0.09*gather))
	_rain.visible = now >= 0.0 and now < 2.18 and beat <= 0.68
	_border.visible = now < 2.08
	_pigment.set_shader_parameter(&"volley", beat)
	if not mirror:
		for i in 3:
			if _during(previous,now,i * SHOWER_GAP + 0.42,0.10):
				hurt_disc(_patch, SHOWER_RADIUS, 10.0, i)

func _lay_stones() -> void:
	for i in 8:
		var lateral := 0.46 * sin(i * 1.8)
		var center := floor_at(origin + _direction * (1.6 + i * 1.89) + _across * lateral)
		if not _reachable(origin, center):
			break
		var crosswise := _across.rotated(Vector3.UP, 0.23 * cos(i * 2.1))
		var a := floor_at(center - crosswise)
		var b := floor_at(center + crosswise)
		if not _reachable(a,b) or absf(a.y - b.y) > 1.35:
			break
		var cut := _new_cut(a,b,i)
		cut.drawing = _stamp("ScoriaTread", &"caldera/stone", Art.stone, cut.foot)

func _split_stones(previous: float, now: float) -> void:
	for cut in _cuts:
		var beat := cut.beat * SLAB_GAP
		var t := now - beat
		_paint_cut(cut, t >= 0.0 and t <= SLAB_LIVE)
		var lift := smoothstep(-0.022,0.098,t)
		var rebound := 1.0 - 0.17*smoothstep(0.10,0.19,t)
		var wake := 0.25 + 0.27*smoothstep(-0.54,-0.14,t) - 0.14*smoothstep(-0.14,-0.025,t)
		var sink := 1.0 - smoothstep(SLAB_LIVE-0.045,0.57,t)
		cut.drawing.visible = t < 0.58
		cut.drawing.basis = _across_basis(cut.a,cut.b,maxf(0.035,(wake+lift*rebound*2.9)*sink))
		if not mirror and _during(previous,now,beat,SLAB_LIVE):
			# A short rounded tread, not a beam in the gaps between stones.
			var half := (cut.b - cut.a) * 0.33
			hurt_line(cut.foot - half + Vector3.UP * 0.7, cut.foot + half + Vector3.UP * 0.7, 0.54, 16.0, 0)

func _hang_bells() -> void:
	var patch := floor_at(target)
	if not _reachable(origin, patch):
		return
	for i in 3:
		var foot := floor_at(patch + _direction.rotated(Vector3.UP, TAU * i / 3.0 + 0.30) * 3.4)
		if not _reachable(patch,foot) or not _reachable(origin,foot):
			continue
		var bell := Toll.new()
		bell.foot = foot
		bell.beat = i
		bell.tower = _stamp("StandingResonator", &"caldera/bell", Art.bell, foot)
		# Each tower has one independently posed shell/clapper pair; the twenty
		# travelling chords still use the one cast-wide material.
		bell.tower.material_override = _pigment.duplicate()
		bell.tower.custom_aabb = bell.tower.mesh.get_aabb().grow(0.49)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = Atelier.mesh(&"caldera/chime", Art.chime)
		mm.instance_count = CHORDS
		mm.visible_instance_count = 0
		if not _clapper:
			_clapper = AudioStreamPlayer3D.new()
			_clapper.stream = preload("res://assets/audio/sfx/defense/parry_01.ogg")
			_clapper.bus = &"Reverb"
			_clapper.volume_db = -9.0
			_clapper.unit_size = 4.0
			_clapper.max_distance = 33.0
			add_child(_clapper)
		bell.rim = MultiMeshInstance3D.new()
		bell.rim.name = "PressureCrown"
		bell.rim.multimesh = mm
		bell.rim.material_override = _pigment
		bell.rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(bell.rim)
		bell.rim.position = foot - origin
		bell.points.resize(CHORDS)
		_tolls.append(bell)

# Each spoke is surveyed once, spread over the second before its own toll.
# A reconstructed live wave can still fill its cache immediately.
func _survey(bell: Toll, count: int) -> void:
	var foot := bell.foot
	for j in range(bell.bearings.size(), count):
		var bearing := _direction.rotated(Vector3.UP, TAU * j / CHORDS)
		var edge := floor_at(foot + bearing * BELL_END)
		var stopped := clip_end(foot + Vector3.UP * 0.8, edge + Vector3.UP * 0.8)
		bell.limits.append((stopped - foot).slide(Vector3.UP).length())
		bell.bearings.append(bearing)
		bell.near_y.append(floor_at(foot + bearing * BELL_START).y - foot.y)
		bell.middle_y.append(floor_at(foot + bearing * ((BELL_START + BELL_END) * 0.5)).y - foot.y)
		bell.edge_y.append(edge.y - foot.y)

func _wave_y(bell: Toll, spoke: int, u: float) -> float:
	if u < 0.5:
		return lerpf(bell.near_y[spoke], bell.middle_y[spoke], u * 2.0)
	return lerpf(bell.middle_y[spoke], bell.edge_y[spoke], u * 2.0 - 1.0)

func _ring_bells(previous: float, now: float) -> void:
	for bell in _tolls:
		var beat := bell.beat * BELL_GAP
		var t := now - beat
		if bell.bearings.size() < CHORDS and t >= -1.0 and (t <= BELL_TRAVEL or not mirror):
			_survey(bell, ceili(CHORDS * clampf(1.0 + t,0.0,1.0)))
		# Pitch the existing struck-metal take down into three falling tolls.
		# Late reconstructions show the live wave without replaying old strikes.
		if released and not bell.sounded and t >= 0.0:
			bell.sounded = true
			if t < 0.13:
				_clapper.position = bell.foot - origin + Vector3.UP
				_clapper.pitch_scale = 0.67 - 0.085 * bell.beat
				_clapper.play()
		var raise := smoothstep(-windup,-windup + 0.34,now)
		var fade := 1.0 - smoothstep(BELL_TRAVEL,BELL_TRAVEL + 0.26,t)
		var live := maxf(0.0,t)
		var wind := smoothstep(-0.54,-0.16,t)
		var stroke := smoothstep(-0.16,0.0,t)
		var shell := (-0.075*wind+0.24*sin(17.0*live))*exp(-4.2*live)
		var clapper := (-0.24*wind+0.56*stroke*cos(18.7*live))*exp(-4.8*live)
		var casting := bell.tower.material_override as ShaderMaterial
		casting.set_shader_parameter(&"swing",Vector2(shell,clapper))
		bell.tower.scale = Vector3(1.0,maxf(0.014,raise*fade),1.0)
		bell.tower.visible = fade > 0.012
		bell.rim.visible = t >= 0.0 and t <= BELL_TRAVEL
		if bell.rim.visible:
			_draw_rim(bell, clampf(t / BELL_TRAVEL,0.0,1.0))
		if not mirror and _during(previous,now,beat,BELL_TRAVEL):
			_sweep_rim(bell, clampf((previous - beat) / BELL_TRAVEL,0.0,1.0), clampf(t / BELL_TRAVEL,0.0,1.0))

func _draw_rim(bell: Toll, u: float) -> void:
	var radius := lerpf(BELL_START,BELL_END,u)
	for i in CHORDS:
		bell.points[i] = bell.bearings[i] * radius + Vector3.UP * _wave_y(bell,i,u)
	var used := 0
	for i in CHORDS:
		var j := (i+1) % CHORDS
		if radius > minf(bell.limits[i],bell.limits[j]) + 0.015:
			continue
		var a := bell.points[i]
		var b := bell.points[j]
		bell.rim.multimesh.set_instance_transform(used,Transform3D(_across_basis(a,b), (a+b)*0.5))
		used += 1
	bell.rim.multimesh.visible_instance_count = used

func _sweep_rim(bell: Toll, early: float, late: float) -> void:
	var lo := lerpf(BELL_START,BELL_END,early)
	var hi := lerpf(BELL_START,BELL_END,late)
	for body: Node3D in targets():
		var offset := body.global_position - bell.foot
		var flat := offset.slide(Vector3.UP)
		var r := flat.length()
		if r < lo - 0.23 or r > hi + 0.23 or r <= 0.001:
			continue
		var sector := fposmod(_direction.signed_angle_to(flat / r, Vector3.UP),TAU) * CHORDS / TAU
		var i := floori(sector) % CHORDS
		var j := (i + 1) % CHORDS
		if r > minf(bell.limits[i],bell.limits[j]) + 0.015:
			continue
		var u := clampf(inverse_lerp(BELL_START,BELL_END,r),0.0,1.0)
		var y := lerpf(_wave_y(bell,i,u),_wave_y(bell,j,u),sector - floorf(sector))
		if absf(offset.y - y) <= 1.05:
			hurt_body(body,12.0,bell.beat,bell.foot + Vector3.UP * 0.85)

func _set_jaws() -> void:
	var patch := floor_at(target)
	if not _reachable(origin,patch):
		return
	var bias := 1.0 if seed_value % 2 == 0 else -1.0
	for beat in 2:
		# Aim the first bank across the marked foot (not safely astride it).
		# For the answer beat the escape slot switches sides by 3.2 metres.
		var middle := patch + _across * bias * (1.60 if beat == 0 else -1.60) + _direction * beat * 0.70
		for sign_x in [-1.0,1.0]:
			var outward: Vector3 = _across * sign_x
			var a := floor_at(middle + outward * 3.90)
			var b := floor_at(middle + outward * 1.46)
			if not _reachable(patch,a) or not _reachable(a,b) or absf(a.y - b.y) > 1.35:
				continue
			var cut := _new_cut(a,b,beat)
			cut.drawing = _stamp("FurnaceJaw", &"caldera/jaw", Art.jaw, a)
			cut.tell = _stamp("RatchetTracks", &"caldera/tracks", Art.tracks, a)
			cut.tell.basis = Basis(b - a,Vector3.UP,cut.axis.cross(Vector3.UP))

func _strike_jaws(previous: float, now: float) -> void:
	for cut in _cuts:
		var beat := cut.beat * JAW_GAP
		var t := now - beat
		_paint_cut(cut, t >= 0.0 and t <= JAW_CLOSE)
		var before := clampf((previous - beat) / JAW_CLOSE,0.0,1.0)
		var close := clampf(t / JAW_CLOSE,0.0,1.0)
		var slide := close * close * (1.0 - smoothstep(JAW_CLOSE+0.10,JAW_CLOSE+0.42,t))
		var preview := smoothstep(-0.72, -0.30, t) if cut.beat != 0 else smoothstep(-windup,-0.30,t)
		var load := smoothstep(-0.23,-0.025,t)*(1.0-smoothstep(0.0,0.15,t))
		var rock := sin(maxf(t-JAW_CLOSE,0.0)*32.0)*exp(-12.0*maxf(t-JAW_CLOSE,0.0))
		var stand := (0.10+0.90*preview-0.18*load-0.15*rock)*(1.0-smoothstep(JAW_CLOSE+0.12,JAW_CLOSE+0.44,t))
		cut.drawing.visible = stand > 0.012 and t >= -windup
		cut.tell.visible = t >= -windup and t <= JAW_CLOSE
		cut.drawing.position = cut.a.lerp(cut.b,slide) - origin
		cut.drawing.basis = Basis(cut.axis,Vector3.UP * maxf(0.012,stand),cut.axis.cross(Vector3.UP))
		if not mirror and _during(previous,now,beat,JAW_CLOSE):
			var first := cut.a.lerp(cut.b,before * before)
			var last := cut.a.lerp(cut.b,close * close)
			for body: Node3D in targets():
				var local := body.global_position - first
				var along := local.dot(cut.axis)
				if along < -0.41 or along > (last-first).dot(cut.axis) + 0.58 or absf(local.dot(_direction)) > 1.49:
					continue
				var at := first.lerp(last,clampf(along / maxf(0.001,(last-first).dot(cut.axis)),0.0,1.0))
				if absf(body.global_position.y - at.y) <= 1.18:
					hurt_body(body,17.0,cut.beat,at + Vector3.UP * 0.76)
