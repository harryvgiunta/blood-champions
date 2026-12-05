extends "res://scripts/roguelite/elites/elite_rite.gd"
## The Watcher's instruments. All solved points below are world points; only
## _stamp converts to the cast's frame. The cast clock is relative to release.
const Engraving := preload("res://scripts/roguelite/elites/astral_rites_art.gd")
const Enamel := preload("res://scripts/roguelite/elites/astral_rites.gdshader")
const BOOK := {
	"sunspokes": {"label": "Sunspokes", "windup": 1.05, "duration": 0.95, "range": 14.0},
	"rime_javelins": {"label": "Rime Javelins", "windup": 1.45, "duration": 1.85, "range": 20.0, "lock_at_release": true},
	"thorn_stair": {"label": "Thorn Stair", "windup": 1.10, "duration": 2.28, "range": 12.0},
	"comet_steps": {"label": "Comet Steps", "windup": 1.0, "duration": 1.94, "range": 16.0},
	"lantern_cages": {"label": "Lantern Cages", "windup": 1.15, "duration": 1.67, "range": 14.0},
}
const CHEST := Vector3.UP * 0.95
const ICE_SPEED := 18.0
const CRATER_RADIUS := 1.62

class Stroke:
	var a: Vector3
	var b: Vector3
	var beat: float

	func _init(start: Vector3, finish: Vector3, at: float) -> void:
		a = start
		b = finish
		beat = at

class Shard:
	var ground: Vector3
	var perch: Vector3
	var direction: Vector3
	var travel: float
	var delay: float

class Fall:
	var foot: Vector3
	var clearance: float
	var impact: float
	var surface: Basis

class PrintBatch:
	var copies: MultiMesh
	var drawn := 0

var _ink := ShaderMaterial.new()
var _batches: Array[PrintBatch] = []
var _primary: PrintBatch
var _secondary: PrintBatch
var _wake: PrintBatch
var _axis: Vector3
var _across: Vector3
var _strokes: Array[Stroke] = []
var _shards: Array[Shard] = []
var _falls: Array[Fall] = []
var _lamps := PackedVector3Array()
var _ice_aim_set := false

func _on_build() -> void:
	_ink.shader = Enamel
	_axis = Vector3(facing.x, 0, facing.z).normalized()
	if _axis.is_zero_approx():
		_axis = Vector3.FORWARD
	_across = _axis.cross(Vector3.UP)
	match rite:
		"sunspokes": _lay_sun()
		"rime_javelins": _raise_ice()
		"thorn_stair": _sow_stair()
		"comet_steps": _mark_falls()
		"lantern_cages": _hang_lamps()
	# A restored active cast still receives the release point before we solve
	# the trajectories. Do not fire on construction.
	_on_step(-windup, -windup)

func _on_release() -> void:
	if rite == "rime_javelins":
		_lock_ice()

func _on_step(previous: float, now: float) -> void:
	_ink.set_shader_parameter(&"rite_age", now)
	for batch in _batches:
		batch.drawn = 0
	match rite:
		"sunspokes": _sun_step(previous, now)
		"rime_javelins": _ice_step(previous, now)
		"thorn_stair": _stair_step(previous, now)
		"comet_steps": _comet_step(previous, now)
		"lantern_cages": _lantern_step(previous, now)
	for batch in _batches:
		batch.copies.visible_instance_count = batch.drawn

func _edition(surface: Mesh, count: int, title: String, solid_shadow := false, paint: Material = null) -> PrintBatch:
	var batch := PrintBatch.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = surface
	mm.instance_count = count
	mm.visible_instance_count = 0
	batch.copies = mm
	var print_node := MultiMeshInstance3D.new()
	print_node.name = title
	print_node.multimesh = mm
	print_node.material_override = paint if paint != null else _ink
	print_node.extra_cull_margin = 0.20 # flexing tips, lenses and pendulum outside rest bounds
	if not solid_shadow:
		print_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(print_node)
	_batches.append(batch)
	return batch

func _stamp(batch: PrintBatch, world: Vector3, frame: Basis) -> void:
	batch.copies.set_instance_transform(batch.drawn, Transform3D(frame, world - origin))
	batch.drawn += 1

# Long strokes are authored along +Y, with side thickness in real metres.
func _shaft(direction: Vector3, length_m: float, radius_scale: float) -> Basis:
	var axis_y := direction.normalized()
	var axis_x := axis_y.cross(Vector3.UP if absf(axis_y.y) < 0.9 else Vector3.BACK).normalized()
	return Basis(axis_x * radius_scale, axis_y * length_m, axis_x.cross(axis_y) * radius_scale)

func _clear_span(a: Vector3, b: Vector3) -> bool:
	return clip_end(a, b).distance_squared_to(b) <= 0.0036

func _site(hint: Vector3) -> Vector3:
	# Sample close to the reference storey, not down from the sky through a
	# bridge. A near ray gives the platform precedence over the stage sampler.
	var low := hint - Vector3.UP * 1.7
	var point := clip_end(hint + Vector3.UP * 0.90, low)
	if point.distance_squared_to(low) < 0.0036:
		point = floor_at(hint)
	if not point.is_finite() or absf(point.y - hint.y) > 1.55:
		return Vector3.INF
	if not _clear_span(origin + CHEST, point + CHEST):
		return Vector3.INF
	return point

func _overlaps(previous: float, now: float, start: float, end: float) -> bool:
	return now >= start and previous < end

func _lay_sun() -> void:
	_primary = _edition(Engraving.sun(), 10, "AmberChannels")
	_secondary = _edition(Engraving.sun_stop(), 10, "TrappedSunlight")
	var throat := origin + CHEST
	for i in 10:
		var dir := _axis.rotated(Vector3.UP, i * TAU / 10.0)
		var end := clip_end(throat, throat + dir * 14.0)
		if end.distance_to(throat) > 0.95:
			_strokes.append(Stroke.new(throat + dir * 0.80, end, 0.0))

func _sun_step(previous: float, now: float) -> void:
	for stroke in _strokes:
		var span := stroke.a.distance_to(stroke.b)
		var dir := stroke.a.direction_to(stroke.b)
		var reached := minf(span, maxf(now, 0.0) * 65.0)
		if now < 0.0:
			var tension := smoothstep(-windup, 0, now)
			_stamp(_primary, stroke.a, _shaft(dir, span, 0.26 + 0.14 * tension))
		elif reached > 0.001:
			var burn := 1.0 - smoothstep(0.62, duration, now)
			if burn > 0.015:
				_stamp(_primary, stroke.a, _shaft(dir, reached, burn))
				# No end flash in midair: a shortened original 14 m ray is the
				# only witness of a wall. Seat the meniscus on its incoming side.
				if reached >= span and stroke.b.distance_squared_to(origin + CHEST) < 13.99 * 13.99:
					_stamp(_secondary, stroke.b, _shaft(dir, burn, burn))
		if not mirror and reached > 0.0 and _overlaps(previous, now, 0.0, 0.62):
			hurt_line(stroke.a, stroke.a + dir * reached, 0.30, 15.0, 1)

func _raise_ice() -> void:
	_primary = _edition(Engraving.ice(), 5, "SuspendedRime", true)
	_secondary = _edition(Engraving.ice_spall(), 5, "CleavedRime")
	for i in 5:
		var offset := float(i - 2)
		var foot := _site(origin + _across * offset * 0.88 + _axis * (0.98 - absf(offset) * 0.46))
		if not foot.is_finite(): continue
		var head := clip_end(foot + Vector3.UP * 0.18, foot + Vector3.UP * (2.95 + (i % 2) * 0.42))
		head.y -= 0.22
		if head.y - foot.y < 1.45: continue
		var shard := Shard.new()
		shard.ground = foot
		shard.perch = head
		shard.delay = i * 0.07
		_shards.append(shard)

func _lock_ice() -> void:
	for shard in _shards:
		shard.direction = shard.perch.direction_to(target + CHEST)
		if shard.direction.is_zero_approx(): shard.direction = _axis
		var end := clip_end(shard.perch, shard.perch + shard.direction * 24.0)
		shard.travel = shard.perch.distance_to(end)
	_ice_aim_set = true

func _ice_step(previous: float, now: float) -> void:
	if now >= 0.0 and not _ice_aim_set: _lock_ice()
	for shard in _shards:
		if now < shard.delay:
			var lift := smoothstep(-windup, -0.65, now)
			var tip := shard.ground.lerp(shard.perch, lift)
			var dir := Vector3.UP
			# Cock the head toward the bearing, not the player's moving body.
			# All tips have reached their perches by -0.65 and stay there.
			dir = dir.slerp(_axis, 0.58 * smoothstep(-0.88, -0.34, now))
			if lift > 0.005:
				# Keep the point pinned; the compressed heel opens only on this shard's release.
				_stamp(_primary, tip, _shaft(dir, 0.84 * lift, lift))
			continue
		var t1 := now - shard.delay
		var t0 := maxf(0, previous - shard.delay)
		var dist := minf(t1 * ICE_SPEED, shard.travel)
		var tip := shard.perch + shard.direction * dist
		if dist < shard.travel:
			_stamp(_primary, tip, _shaft(shard.direction, 1.0, 1.0))
		else:
			# Splinter into the contact by collapsing back along the incoming ray.
			var splinter := 1.0 - smoothstep(0.0, 0.19, t1 - shard.travel / ICE_SPEED)
			if splinter > 0.015:
				_stamp(_primary, tip, _shaft(shard.direction, splinter, splinter))
				if shard.travel < 23.99:
					var kick := 1.0 - splinter
					_stamp(_secondary, tip - shard.direction * (0.06 + 0.23 * kick) - Vector3.UP * 0.05 * kick * kick,
							_shaft(shard.direction, splinter, splinter * (1.0 + 0.35 * kick)))
		if not mirror and t0 * ICE_SPEED < dist:
			hurt_line(shard.perch + shard.direction * t0 * ICE_SPEED, tip, 0.26, 16.0, 2)

func _sow_stair() -> void:
	_primary = _edition(Engraving.briar(), 21, "GnarledRootstock", true)
	var distance := Vector2(target.x - origin.x, target.z - origin.z).length()
	var first := maxf(1.8, distance - 3.1)
	for row in 3:
		var centre := origin + _axis * (first + 3.1 * row)
		centre.y = target.y
		var points := PackedVector3Array()
		for j in 10:
			points.append(_site(centre + _across * ((j - 4.5) * 1.4)))
		var door := 5 if (row + posmod(seed_value, 2)) % 2 == 0 else 2
		for j in 9:
			if j == door or j == door + 1: continue
			var left := points[j]
			var right := points[j + 1]
			if not left.is_finite() or not right.is_finite() or absf(left.y - right.y) > 0.8: continue
			if not _clear_span(left + CHEST, right + CHEST): continue
			var mid := (left + right) * 0.5
			if not _clear_span(mid + Vector3.UP * 0.1, mid + Vector3.UP * 2.1): continue
			_strokes.append(Stroke.new(left, right, row * 0.56))

func _stair_step(previous: float, now: float) -> void:
	for stroke in _strokes:
		var t := now - stroke.beat
		# A shallow bud lifts on the approaching row only. Keep the doorway bare.
		var bud := lerpf(0.15, 0.27, smoothstep(-0.44, 0.0, t))
		var grown := lerpf(bud, 1.0, smoothstep(0.0, 0.17, t))
		grown *= 1.0 - smoothstep(0.72, 1.1, t)
		if grown > 0.01:
			# Shear the entire bay to the height difference; both roots stay
			# planted even on a sloped bank.
			_stamp(_primary, stroke.a + Vector3.UP * 0.055,
					Basis(stroke.b - stroke.a, Vector3.UP * grown, -_axis))
		if not mirror and _overlaps(previous, now, stroke.beat + 0.10, stroke.beat + 0.72):
			hurt_line(stroke.a + CHEST, stroke.b + CHEST, 0.30, 12.0, 10 + roundi(stroke.beat / 0.56))

func _mark_falls() -> void:
	_primary = _edition(Engraving.crater(), 3, "StarWells", true)
	_secondary = _edition(Engraving.meteor(), 3, "FallingStars", true)
	_wake = _edition(Engraving.mantle(), 3, "AblationMantles", false, Engraving.mantle_paint())
	for i in 3:
		var foot := _site(target + _axis * (3.45 * i))
		if not foot.is_finite(): continue
		var head := clip_end(foot + Vector3.UP * 0.2, foot + Vector3.UP * 6.2)
		if head.y - foot.y < 1.5: continue
		# Fit the crater to the supporting plane. Never stand the entire
		# circle halfway up a cliff because one sample fell off its edge.
		var dx := _site(foot + Vector3.RIGHT * 0.60)
		var dz := _site(foot + Vector3.BACK * 0.60)
		var normal := Vector3.UP
		if dx.is_finite() and dz.is_finite() and maxf(absf(dx.y-foot.y), absf(dz.y-foot.y)) < 0.4:
			normal = (dz - foot).cross(dx - foot).normalized()
		var tangent := _across.slide(normal).normalized()
		var fall := Fall.new()
		fall.foot = foot
		fall.impact = 0.32 + i * 0.50
		fall.clearance = head.y - foot.y - 0.16
		fall.surface = Basis(tangent, normal, tangent.cross(normal))
		_falls.append(fall)

func _comet_step(previous: float, now: float) -> void:
	for fall in _falls:
		var t := now - fall.impact
		var fade := 1.0 - smoothstep(0.18, 0.55, t)
		if fade > 0.005:
			# Only the next basin banks up before its impact; do not expand the footprint.
			var bank := lerpf(0.34, 0.57, smoothstep(-0.32, -0.035, t))
			var raised := lerpf(bank, 1.74, smoothstep(-0.035, 0.08, t)) * fade
			var frame := fall.surface.scaled_local(Vector3(CRATER_RADIUS, raised, CRATER_RADIUS))
			_stamp(_primary, fall.foot + Vector3.UP * 0.065, frame)
		if t >= -0.32 and t <= 0.12:
			var s := clampf((t + 0.32) / 0.32, 0.0, 1.0)
			var body_size := minf(1.0, fall.clearance / 4.6) * (1.0 - smoothstep(0.0, 0.12, t))
			var height := maxf(0.0, fall.clearance - body_size * 2.10) * (1.0 - s * s)
			if body_size > 0.01:
				# Core turns end-over-end; ablated matter keeps travelling up its
				# lee, then spreads and loses height as the core seats in the basin.
				var pivot := fall.foot + Vector3.UP * (height + body_size * 0.43)
				var tilt := Basis(Vector3(0.79,0.35,0.5).normalized(), s * 4.6 + fall.impact)
				_stamp(_secondary, pivot, tilt.scaled(Vector3.ONE * body_size))
				var crush := smoothstep(-0.05, 0.075, t)
				var plume := Vector3(1.0+0.31*crush, 0.84+0.20*s-0.55*crush, 1.0+0.31*crush) * body_size
				_stamp(_wake, pivot, Basis(Vector3.UP, -0.93*s+fall.impact).scaled_local(plume))
		if not mirror and _overlaps(previous, now, fall.impact, fall.impact + 0.11):
			hurt_disc(fall.foot, CRATER_RADIUS, 17.0, 20 + roundi((fall.impact - 0.32) / 0.50), 1.6)

func _hang_lamps() -> void:
	_primary = _edition(Engraving.lantern(), 6, "GiltWickPosts", true)
	_secondary = _edition(Engraving.thread(), 4, "OilChannels")
	var seats := PackedVector3Array()
	for side in 2:
		for row in 3:
			var post := _site(target + _across * (-3.6 if side == 0 else 3.6) + _axis * ((row - 0.5) * 3.0))
			if post.is_finite() and not _clear_span(post + Vector3.UP * 0.1, post + Vector3.UP * 1.68):
				post = Vector3.INF
			seats.append(post)
			if post.is_finite(): _lamps.append(post)
	for bay in 2:
		for weave in 2:
			var a := seats[bay + weave] + Vector3.UP * 1.02
			var b := seats[3 + bay + 1 - weave] + Vector3.UP * 1.02
			if a.is_finite() and b.is_finite() and _clear_span(a, b):
				_strokes.append(Stroke.new(a, b, bay * 0.92))

func _lantern_step(previous: float, now: float) -> void:
	var arrival := 0.18 + 0.82 * smoothstep(-windup, -0.88, now)
	var collapse := 1.0 - smoothstep(1.36, duration, now)
	if collapse > 0.01:
		for post in _lamps:
			_stamp(_primary, post, Basis.IDENTITY.scaled(Vector3(1, arrival * collapse, 1)))
	for lane in _strokes:
		var t := now - lane.beat
		# Only announce connected pairs. First X is shown during the cast;
		# second X begins to thread at +0.04, 0.88 s before it goes hot.
		if t >= -0.88 and t < 0.52:
			var radius := 0.32 + 0.18 * smoothstep(-0.88, 0.0, t) if t < 0.0 else 1.0
			radius *= 1.0 - smoothstep(0.38, 0.52, t)
			var dir := lane.a.direction_to(lane.b)
			_stamp(_secondary, lane.a, _shaft(dir, lane.a.distance_to(lane.b), maxf(radius, 0.01)))
		if not mirror and _overlaps(previous, now, lane.beat, lane.beat + 0.38):
			hurt_line(lane.a, lane.b, 0.28, 14.0, 30 + roundi(lane.beat / 0.92))
