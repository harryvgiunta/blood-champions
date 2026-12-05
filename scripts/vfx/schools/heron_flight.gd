extends RefCounted
## The string wears a folded wing for one beat. The trailing quills, on the
## other hand, have no world-space emitter: each belongs to a visible shaft.
const Atelier = preload("res://scripts/vfx/atelier.gd")
const PLUMAGE = preload("res://scripts/vfx/schools/heron_flight.gdshader")
const ID := "heron_flight"
const SLATE := Color("536884")
const INK := Color("2d405b")
const VANE := Color("24b3bb")
const CHALK := Color("e2dfc9")
# Long accent, clipped answer, high flourish. No timers schedule another shot.
const BANK := [-0.35, 0.84, 0.22]
const STRING_LIFE := [0.30, 0.23, 0.36]
const CUFF_LIFE := [0.66, 0.54, 0.77]

class Cuff extends MeshInstance3D:
	func stop() -> void:
		hide()
		queue_free()


static func cue(parent: Node3D, rig: Node3D, definition: Dictionary, cue_name: String,
		index: int, forward: Vector3, aim: Vector3) -> void:
	if definition.get("id", "") != ID or cue_name != "shot": return
	if not is_instance_valid(parent) or not is_instance_valid(rig): return
	var direction := forward.normalized()
	if not direction.is_finite() or direction.is_zero_approx(): direction = -rig.global_basis.z.normalized()
	var nock := rig.global_position + Vector3.UP * 1.34 + direction * 0.20
	var bow := rig.get(&"active_bow") as Node3D
	var socket := bow if is_instance_valid(bow) else rig
	if socket.has_method(&"get_nock_position"): nock = socket.call(&"get_nock_position")
	var line := aim - nock
	if socket.has_method(&"get_arrow_origin"):
		var tip: Vector3 = socket.call(&"get_arrow_origin")
		if not socket.has_method(&"get_nock_position"): nock = tip
		else: line = tip - nock
	if line.is_finite() and not line.is_zero_approx(): direction = line.normalized()
	var up := Vector3.BACK if absf(direction.y) > 0.99 else Vector3.UP
	var beat := posmod(index, 3)
	var frame := Basis.looking_at(-direction, up) * Basis(Vector3.BACK, BANK[beat])
	var mark := Atelier.flash(parent, Transform3D(frame, nock), _mesh(false), _paint(beat, false), STRING_LIFE[beat])
	mark.name = &"HeronNockShell"
	mark.custom_aabb = _bounds()


static func flight(arrow: Node3D, id: String, index: int) -> void:
	if id != ID or not is_instance_valid(arrow) or arrow.is_queued_for_deletion(): return
	if not arrow.has_signal(&"flight_stopped") or not arrow.get(&"flying"): return
	# _ready already built the carrier; launch has NOT necessarily written
	# velocity. Dress it now, including phase zero on a newly mirrored arrow.
	for carrier in arrow.get_children():
		if not carrier is Node3D or not carrier.has_node(^"ArrowTip"): continue
		if carrier.has_node(^"HeronQuillCuff"): return
		var beat := posmod(index, 3)
		var mat := _paint(beat, true)
		var cuff := Cuff.new()
		cuff.name = &"HeronQuillCuff"
		cuff.mesh = _mesh(true)
		cuff.material_override = mat
		cuff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cuff.custom_aabb = _bounds()
		cuff.position.z = -0.19
		cuff.rotation.z = BANK[beat]
		carrier.add_child(cuff)
		arrow.connect(&"flight_stopped", cuff.stop, CONNECT_ONE_SHOT)
		var clock := cuff.create_tween()
		clock.tween_property(mat, "shader_parameter/phase", 1.0, CUFF_LIFE[beat])
		clock.tween_callback(cuff.stop)
		return


static func _bounds() -> AABB:
	# Includes shader-side bank, sprung wrists and the longest trailing pinion.
	return AABB(Vector3(-1.1, -1.1, -0.24), Vector3(2.2, 2.2, 2.18))


static func _paint(beat: int, shaft: bool) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = PLUMAGE
	mat.set_shader_parameter(&"phase", 0.0)
	mat.set_shader_parameter(&"beat", float(beat))
	mat.set_shader_parameter(&"shaft", shaft)
	return mat


static func _mesh(shaft: bool) -> ArrayMesh:
	return Atelier.mesh(&"heron/split_quills" if shaft else &"heron/nock_shell", _draw.bind(shaft))


static func _draw(pen: Atelier.Pen, shaft: bool) -> void:
	# Angle around the socket, length, half-width. The projecting slate knife
	# has two shorter coverts beside it, not a mirrored pair of wings.
	var layout := [Vector3(-0.52, 1.47, 0.072), Vector3(0.48, 1.03, 0.068),
		Vector3(1.55, 0.73, 0.049), Vector3(3.62, 0.91, 0.060)] if shaft else [
		Vector3(-0.51, 0.95, 0.092), Vector3(0.22, 0.81, 0.089),
		Vector3(0.99, 0.61, 0.077), Vector3(3.32, 0.48, 0.093)]
	for i in layout.size():
		var feather: Vector3 = layout[i]
		var ink: Color = [SLATE, VANE, SLATE, VANE][i]
		for side in [-1, 1]:
			_web(pen, feather, i, float(side), ink if side > 0 else ink.lerp(INK, 0.34), shaft)
	# A single short oval scapular folds over the heel. Its copper ocellus is
	# painted in feather UV, so it follows the same hinge as the chalk mantle.
	var shoulder := Vector3(-0.20, 0.34 if shaft else 0.39, 0.12)
	var rings: Array[PackedVector3Array] = []
	for j in 11:
		var u := float(j) / 10.0
		var w := shoulder.z * (0.025 + pow(maxf(0.0, sin(PI * u)), 0.63))
		var spine := Vector3(0.077 + 0.10 * sin(PI * u) + 0.05 * u, 0.02 * u, shoulder.y * u)
		var ring := PackedVector3Array()
		for k in 12:
			var a := TAU * float(k) / 12.0
			ring.append(spine + Vector3(cos(a) * w * 0.49, sin(a) * w, 0.0))
		rings.append(ring)
	pen.loft(rings, CHALK, Vector2(shoulder.x, 4.0))


static func _web(pen: Atelier.Pen, feather: Vector3, finger: int, hand: float, ink: Color, shaft: bool) -> void:
	# Each web is two pens of unequal length folded around a ridge. In the
	# last third the hems part physically: the fork survives in silhouette.
	var rings: Array[PackedVector3Array] = []
	for j in 16:
		var u := float(j) / 15.0
		var fork := smoothstep(0.46, 0.98, u)
		var length_z := feather.y * (1.0 if hand > 0.0 else 0.84)
		var w := feather.z * (0.012 + pow(maxf(0.0, sin(PI * pow(u, 0.82))), 0.72))
		if j in [8, 11]: w *= 0.70 # nicks in the outer pennant only
		var keel := Vector3(0.026 + 0.135 * sin(PI * u) + (0.14 if shaft else 0.10) * u,
			0.15 * u * u + hand * (0.002 + fork * feather.z * 0.78), length_z * u)
		var lip := Vector3(-w * 0.38, hand * w * (1.35 if hand > 0.0 else 0.82), 0.057 * w / feather.z)
		# Top of the rachis, arched blade, thin outer cut, return underneath.
		rings.append(PackedVector3Array([keel + Vector3.RIGHT * w * 0.24,
			keel + lip * 0.50 + Vector3.RIGHT * w * 0.15, keel + lip,
			keel + lip * 0.54 - Vector3.RIGHT * w * 0.16, keel - Vector3.RIGHT * w * 0.10]))
	pen.loft(rings, ink, Vector2(feather.x, float(finger)))
