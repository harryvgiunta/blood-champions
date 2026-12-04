extends Node3D
## A short wake on the outer part of the actual weapon. Normal cuts supply the
## rig's strike-window substeps; skill cues sample the same hand's sockets.
## Both routes share one ribbon per hand and never draw a projected damage arc.

const Perf = preload("res://scripts/perf_probe.gd")
const MAX_TRAILS := 20
const MAX_SAMPLES := 16
const WINDOW := 0.078
const HEAT_SECONDS := 0.085
const RIGHT_KEY := &"_blade_wake_right"
const LEFT_KEY := &"_blade_wake_left"
const STEEL := Color("a4c6d0")
const HONEY := Color("ffbd67")
const IVORY := Color("fff4cd")

static var _material: StandardMaterial3D
static var _live := 0

var _rig: Node3D
var _hand := "right"
var _tint := STEEL
var _wood := false
var _skill_left := 0.0
var _heat := 0.0
var _clock := 0.0
var _bases := PackedVector3Array()
var _tips := PackedVector3Array()
var _times := PackedFloat32Array()
var _travel := PackedFloat32Array()
var _mesh: ImmediateMesh


static func _key(hand: String) -> StringName:
	return LEFT_KEY if hand == "left" else RIGHT_KEY


static func _existing(rig: Node3D, hand: String):
	if not rig.has_meta(_key(hand)):
		return null
	var trail = rig.get_meta(_key(hand))
	return trail if is_instance_valid(trail) and not trail.is_queued_for_deletion() else null


## Called before the resolver looks for victims: a miss still cuts the air,
## but only a paid contact can give it the brighter, broader leading edge.
static func sweep(rig: Node3D, hand: String, base_from: Vector3, tip_from: Vector3,
		base: Vector3, tip: Vector3) -> void:
	if not rig.is_inside_tree():
		return
	var trail = _existing(rig, hand)
	if trail == null:
		if _live >= MAX_TRAILS or tip_from.distance_squared_to(tip) < 0.0001:
			return
		trail = new()
		rig.add_child(trail)
		trail._bind(rig, hand)
	trail._push(base_from, tip_from)
	trail._push(base, tip)


static func landed(rig: Node3D, hand: String) -> void:
	var trail = _existing(rig, hand)
	if trail != null:
		trail._heat = HEAT_SECONDS


## AbilityFx parents the cue before calling start. A second cue renews the
## existing ribbon instead of stacking another surface over the same steel.
func start(rig, seconds: float, color: Color, hand: String = "right") -> void:
	var existing = _existing(rig, hand)
	var hold := clampf(seconds, 0.05, 3.0)
	if existing != null:
		existing._skill_left = maxf(existing._skill_left, hold)
		existing._tint = STEEL.lerp(color, 0.55)
		queue_free()
		return
	if _live >= MAX_TRAILS:
		queue_free()
		return
	_bind(rig, hand)
	_skill_left = hold
	_tint = STEEL.lerp(color, 0.55)
	_push(rig.get_blade_base(hand), rig.get_blade_tip(hand))


func _bind(rig: Node3D, hand: String) -> void:
	_rig = rig
	_hand = hand
	rig.set_meta(_key(hand), self)
	_live += 1
	_wood = rig.has_method("swing_weapon_class") and rig.call("swing_weapon_class", hand) in ["blunt", "staff"]
	top_level = true
	global_transform = Transform3D.IDENTITY
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_mesh = ImmediateMesh.new()
	var view := MeshInstance3D.new()
	view.name = "Ribbon"
	view.mesh = _mesh
	view.material_override = _material
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(view)


func _exit_tree() -> void:
	if _mesh != null:
		_live -= 1
		if is_instance_valid(_rig) and _rig.has_meta(_key(_hand)) and _rig.get_meta(_key(_hand)) == self:
			_rig.remove_meta(_key(_hand))


func _push(base: Vector3, tip: Vector3) -> void:
	if not base.is_finite() or not tip.is_finite() or base.distance_squared_to(tip) < 0.001:
		return
	var arc := 0.0
	if not _tips.is_empty():
		var step := _tips[-1].distance_to(tip)
		# Do not draw a line through a blink, a weapon swap or an idle hold.
		if _clock - _times[-1] > WINDOW or step > 1.6 or _bases[-1].distance_squared_to(base) > 1.0:
			_bases.clear()
			_tips.clear()
			_times.clear()
			_travel.clear()
		elif step < 0.008:
			return
		else:
			arc = _travel[-1] + step
	if _tips.size() == MAX_SAMPLES:
		_bases.remove_at(0)
		_tips.remove_at(0)
		_times.remove_at(0)
		_travel.remove_at(0)
	_bases.append(base)
	_tips.append(tip)
	_times.append(_clock)
	_travel.append(arc)


func _process(delta: float) -> void:
	if not is_instance_valid(_rig) or not _rig.is_inside_tree():
		queue_free()
		return
	if _skill_left > 0.0:
		_skill_left -= delta
		_push(_rig.call("get_blade_base", _hand), _rig.call("get_blade_tip", _hand))
	if (_times.is_empty() or _clock - _times[-1] >= WINDOW) and _skill_left <= 0.0:
		queue_free()
		return
	Perf.begin("fx.trail")
	_draw_ribbon()
	Perf.end()
	_clock += delta
	_heat = maxf(0.0, _heat - delta)


## Two bands share a ridge: a broad wash fading inwards and a very narrow
## incision at the tip. The tail is clipped *between* samples, so the swish
## has the same length cap even on a fast cut. No tip particles or lights.
func _draw_ribbon() -> void:
	_mesh.clear_surfaces()
	var last := _tips.size() - 1
	if last < 1 or _clock - _times[last] >= WINDOW:
		return
	var heat := _heat / HEAT_SECONDS
	var blade_length := _tips[last].distance_to(_bases[last])
	var length_cap := clampf(blade_length * (0.56 + 0.18 * heat), 0.20, 0.74)
	# Taper even the first two samples, before the swipe has filled its window.
	length_cap = minf(length_cap, maxf(_travel[last] - _travel[0], 0.00001))
	var width := minf(blade_length * 0.29, 0.22) * (0.80 + 0.45 * heat)
	var tint := Color("b69c7e") if _wood else _tint
	var hot := tint.lerp(HONEY, 0.42 + 0.45 * heat).lerp(IVORY, 0.40 + 0.36 * heat)
	var head_life := clampf(1.0 - (_clock - _times[last]) / WINDOW, 0.0, 1.0)
	var strength := head_life * (0.57 if _wood else 0.80) * (0.81 + 0.19 * heat)
	for edge in 2:
		_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		for i in range(last, -1, -1):
			var age := (_clock - _times[i]) / WINDOW
			var distance_share := (_travel[last] - _travel[i]) / length_cap
			var tail := maxf(age, distance_share) >= 1.0
			var tip := _tips[i]
			var base := _bases[i]
			if tail:
				var time_span := _times[i + 1] - _times[i]
				var t := clampf((_clock - WINDOW - _times[i]) / maxf(time_span, 0.00001), 0.0, 1.0)
				var arc_span := _travel[i + 1] - _travel[i]
				t = maxf(t, clampf((_travel[last] - length_cap - _travel[i]) / maxf(arc_span, 0.00001), 0.0, 1.0))
				tip = tip.lerp(_tips[i + 1], t)
				base = base.lerp(_bases[i + 1], t)
			var life := 1.0 - smoothstep(0.0, 1.0, maxf(age, distance_share))
			var across := (base - tip).normalized() * width * life
			var light := tint.lerp(hot, life * life)
			_vertex(tip + across * (0.17 if edge else 1.0), light, strength * life * (0.40 if edge else 0.0))
			_vertex(tip + across * (0.0 if edge else 0.17), light, strength * life * (1.0 if edge else 0.40))
			if tail:
				break
		_mesh.surface_end()


func _vertex(point: Vector3, color: Color, alpha: float) -> void:
	color.a = alpha
	_mesh.surface_set_color(color)
	_mesh.surface_add_vertex(point)
