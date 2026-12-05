extends RefCounted
## The string sheds ONE pressure tuft on the paid beat. The much longer
## pinions belong to the individual booked shafts, not to rays cast by the bow.

const Atelier = preload("res://scripts/vfx/atelier.gd")
const VANES = preload("res://scripts/vfx/schools/falcon_volley.gdshader")
enum { BARRAGE, VOLLEY, ASH }
const FAMILY := {"barrage": BARRAGE, "triple_volley": VOLLEY, "rain_of_ash": ASH}
const FOLD_KEYS := [&"falcon_volley/fold/0", &"falcon_volley/fold/1", &"falcon_volley/fold/2"]
const DEEP := [Color("40646a"), Color("654456"), Color("48434a")]
const LIGHT := [Color("a4b8ae"), Color("ce9273"), Color("ae9992")]
# Travel before the launch plume loses coherence; time a parcel of air spends
# in its slipstream. Both are evaluated against the speed of the actual launch.
const DISTANCE := [23.0, 30.0, 38.0]
const RESIDENCE := [0.011, 0.018, 0.021]
const BREADTH := [0.14, 0.23, 0.21]

# Connect to the wake itself so the signal connection expires with it,
# including when the short pressure envelope ends well before the arrow lands.
class Wake extends MeshInstance3D:
	func stop() -> void:
		hide()
		queue_free()


static func cue(parent: Node3D, rig: Node3D, definition: Dictionary, cue_name: String,
		index: int, forward: Vector3, aim: Vector3) -> void:
	if index != 0 or not is_instance_valid(rig) or not is_instance_valid(parent): return
	var style := int(FAMILY.get(definition.get("signature", definition.id), -1))
	if style < 0 or cue_name != ("volley" if style == VOLLEY else "shot"): return
	var tip := rig.global_position + Vector3.UP * 1.26
	if rig.has_method(&"get_arrow_origin"): tip = rig.call(&"get_arrow_origin")
	var nock := tip
	var bow := rig.get(&"active_bow") as Node3D
	if is_instance_valid(bow) and bow.has_method(&"get_nock_position"):
		nock = bow.call(&"get_nock_position")
	elif rig.has_method(&"get_nock_position"):
		nock = rig.call(&"get_nock_position")
	var line := (aim - tip) if aim.is_finite() else forward
	if not line.is_finite() or line.is_zero_approx(): line = -rig.global_basis.z
	line = line.normalized()
	# The release unfurls FORWARD off the string; in flight +Z is trailing air.
	var up := Vector3.BACK if absf(line.y) > 0.999 else Vector3.UP
	var frame := Basis.looking_at(-line, up)
	var mat := _paint(style, 0.16 if style == BARRAGE else 0.20, 0.54 if style != ASH else 0.72)
	mat.set_shader_parameter(&"release", true)
	var seconds := 0.31 if style == BARRAGE else (0.24 if style == VOLLEY else 0.54)
	var hit := Atelier.flash(parent, Transform3D(frame, nock), _mesh(style), mat, seconds)
	hit.custom_aabb = AABB(Vector3(-0.55, -0.75, -0.09), Vector3(1.1, 1.45, 1.85))


static func flight(node: Node3D, id: String, index: int) -> void:
	if not is_instance_valid(node) or not FAMILY.has(id): return
	for carrier in node.get_children():
		if not carrier is Node3D or not carrier.has_node(^"ArrowTip"): continue
		if carrier.has_node(^"FalconFeatherWake"): return
		var feather := Wake.new()
		feather.name = &"FalconFeatherWake"
		feather.hide()
		carrier.add_child(feather)
		# Arrow builds its visual in _ready, then launch() sets velocity, on
		# both host and mirror. Read that receipt once, NOT a catalog speed.
		_open_flight.call_deferred(node.get_instance_id(), feather.get_instance_id(), int(FAMILY[id]), index)
		return


static func _open_flight(shot_id: int, wake_id: int, style: int, index: int) -> void:
	# An immediate impact or floor change can retire the shaft before idle.
	var node := instance_from_id(shot_id) as Node3D
	var feather := instance_from_id(wake_id) as Wake
	if node == null or feather == null or node.is_queued_for_deletion(): return
	var velocity: Vector3 = node.get(&"velocity")
	var speed := velocity.length()
	if speed < 0.001 or not node.get(&"flying"):
		feather.queue_free()
		return
	var span := clampf(speed * float(RESIDENCE[style]), 0.32, 2.45)
	var breadth := float(BREADTH[style]) * clampf(sqrt(speed / 72.0), 0.62, 1.32)
	var seconds := clampf(float(DISTANCE[style]) / speed, 0.18, 0.86)
	var mat := _paint(style, breadth, span)
	var slot := posmod(index, 3)
	if style == VOLLEY:
		# Each REAL primary banks and fans open a fraction later. No middle
		# or far packet is synthesized when the quiver only paid for one.
		mat.set_shader_parameter(&"lag", float(slot) * 0.012 / seconds)
		feather.rotation.z = -0.76 + float(slot) * 0.74
	else:
		feather.rotation.z = float(posmod(index, 8)) * 2.40
	feather.mesh = _mesh(style)
	feather.material_override = mat
	feather.position.z = -0.046
	feather.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	feather.custom_aabb = AABB(Vector3(-0.82, -0.82, -0.12), Vector3(1.64, 1.64, 3.25))
	feather.show()
	node.connect(&"flight_stopped", feather.stop, CONNECT_ONE_SHOT)
	var clock := feather.create_tween()
	clock.tween_property(mat, "shader_parameter/phase", 1.0, seconds)
	clock.tween_callback(feather.queue_free)


static func _paint(style: int, breadth: float, span: float) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = VANES
	mat.set_shader_parameter(&"phase", 0.0)
	mat.set_shader_parameter(&"style", style)
	mat.set_shader_parameter(&"breadth", breadth)
	mat.set_shader_parameter(&"span", span)
	return mat


static func _mesh(style: int) -> ArrayMesh:
	return Atelier.mesh(FOLD_KEYS[style])


# Cross-section of ONE side of the vane: proud shaft ridge, cambered outer
# web, turned lip and a tucked, shadowed underside. The other half shares the
# heel but gets its own shorter rachis and pulls away to leave a real V of air.
const WEB := [Vector2(-0.055, 0.00), Vector2(0.04, 0.27), Vector2(0.21, 0.35),
	Vector2(0.57, 0.25), Vector2(0.91, 0.01), Vector2(1.00, -0.17),
	Vector2(0.78, -0.20), Vector2(0.39, -0.04), Vector2(0.09, -0.16)]


static func _sculpt(pen, style: int) -> void:
	# A tight twin spiral for the pressure shot, one long primary for the
	# spread, and a broad half-rolled char husk with a torn, slumped hem.
	_vane(pen, style, 1.0, 1.0, 0.0, false)
	_vane(pen, style, -1.0, 0.83 if style != ASH else 0.74, 0.0, false)
	if style == BARRAGE:
		_vane(pen, style, 1.0, 0.68, 2.95, false)
	# A much softer folded air cuff, rolling up on the lee side. Same
	# trajectory as the vane, not a transparent duplicate of the core.
	_vane(pen, style, -1.0, 1.13, 2.10, true)


static func _vane(pen, style: int, hand: float, run: float, bank: float, mist: bool) -> void:
	var rings: Array[PackedVector3Array] = []
	var twist := 3.85 if style == BARRAGE else (1.34 if style == VOLLEY else 2.46)
	var sweep := 0.55 if style == BARRAGE else (0.96 if style == VOLLEY else 0.74)
	for j in 14:
		var t := float(j) / 13.0
		var z := t * run
		var theta := bank + twist * z + 0.19 * sin(z * PI)
		var radial := Vector3(cos(theta), sin(theta), 0.0)
		var crosswise := Vector3(-radial.y, radial.x, 0.0)
		var fullness := 0.024 + pow(maxf(0.0, sin(t * PI)), 0.65) * (0.55 + 0.8 * t)
		var split := smoothstep(0.56, 1.0, z) * hand * 0.56
		var bend := sweep * z + 0.19 * sin(PI * z)
		if style == ASH:
			bend += 0.23 * sin(3.5 * PI * z) * z
			fullness *= 1.15 + 0.20 * sin(4.4 * PI * z - 0.6 * hand)
		var heel := radial * bend + crosswise * split + Vector3.BACK * z
		var ring := PackedVector3Array()
		for v: Vector2 in WEB:
			var cut := 0.0
			if v.x > 0.55 and j in [8, 10]: cut = 0.18 if style != ASH else 0.33
			var spread := hand * (v.x - cut) * fullness * (0.94 if hand > 0 else 0.67)
			var crown := v.y * fullness * (1.85 if mist or style == ASH else 1.28)
			# Barb tips sweep further aft than the ridge. This gives the bites
			# thickness from the side as well as a hooked trailing silhouette.
			ring.append(heel + crosswise * spread + radial * crown + Vector3.BACK * absf(spread) * 0.082)
		rings.append(ring)
	var ink: Color = DEEP[style] if hand > 0.0 else LIGHT[style]
	pen.loft(rings, ink, Vector2(1.0 if mist else 0.0, 1.0 if hand < 0.0 else 0.0))
