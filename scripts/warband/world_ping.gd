class_name WorldPing
extends Node3D
## Short-lived 3D tactical beacon dropped by any player in co-op (or solo).
## Pulses a translucent vertical shaft, an expanding ground ring, and a crisp
## billboarded callout label, then cleans itself up automatically.

const DURATION := 4.5
const KIND_MOVE := 0
const KIND_ENEMY := 1
const KIND_LOOT := 2

const COLORS := {
	KIND_MOVE: Color(0.45, 0.85, 0.78, 0.88),
	KIND_ENEMY: Color(0.95, 0.32, 0.28, 0.92),
	KIND_LOOT: Color(0.94, 0.76, 0.38, 0.92),
}

const TITLES := {
	KIND_MOVE: "HERE",
	KIND_ENEMY: "THREAT",
	KIND_LOOT: "LOOT",
}

var kind := KIND_MOVE
var owner_label := ""
var _elapsed := 0.0
var _beam: MeshInstance3D = null
var _ring: MeshInstance3D = null
var _label: Label3D = null
var _beam_mat: StandardMaterial3D = null
var _ring_mat: StandardMaterial3D = null


static func spawn(parent: Node3D, at: Vector3, ping_kind: int = KIND_MOVE, who: String = "") -> Node3D:
	if not is_instance_valid(parent) or not at.is_finite():
		return null
	var beacon := new()
	beacon.name = "WorldPing_%d" % Time.get_ticks_usec()
	beacon.kind = clampi(ping_kind, KIND_MOVE, KIND_LOOT)
	beacon.owner_label = who.strip_edges()
	parent.add_child(beacon)
	beacon.global_position = at
	beacon._build()
	return beacon


func _build() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var color: Color = COLORS.get(kind, COLORS[KIND_MOVE])
	var beam_mesh := CylinderMesh.new()
	beam_mesh.top_radius = 0.045
	beam_mesh.bottom_radius = 0.14
	beam_mesh.height = 4.2
	beam_mesh.radial_segments = 10
	_beam_mat = StandardMaterial3D.new()
	_beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam_mat.no_depth_test = false
	_beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_beam_mat.albedo_color = Color(color.r, color.g, color.b, 0.55)
	_beam = MeshInstance3D.new()
	_beam.mesh = beam_mesh
	_beam.material_override = _beam_mat
	_beam.position.y = 2.1
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_beam)

	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.42
	ring_mesh.outer_radius = 0.54
	ring_mesh.rings = 18
	ring_mesh.ring_segments = 8
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.albedo_color = color
	_ring = MeshInstance3D.new()
	_ring.mesh = ring_mesh
	_ring.material_override = _ring_mat
	_ring.position.y = 0.08
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ring)

	_label = Label3D.new()
	var caption := str(TITLES.get(kind, "HERE"))
	_label.text = "%s\n%s" % [caption, owner_label] if not owner_label.is_empty() else caption
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.fixed_size = true
	_label.pixel_size = 0.0024
	_label.font_size = 24
	_label.outline_size = 6
	_label.modulate = Color(color.r, color.g, color.b, 1.0)
	_label.position.y = 2.35
	add_child(_label)


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= DURATION:
		queue_free()
		return
	var fade := 1.0 - smoothstep(DURATION - 0.85, DURATION, _elapsed)
	var pulse := 0.75 + 0.25 * sin(_elapsed * 7.5)
	if _beam != null and _beam_mat != null:
		var color: Color = COLORS.get(kind, COLORS[KIND_MOVE])
		_beam_mat.albedo_color = Color(color.r, color.g, color.b, 0.52 * fade * pulse)
	if _ring != null and _ring_mat != null:
		var ring_cycle := fmod(_elapsed * 1.4, 1.0)
		var s := lerpf(0.65, 2.2, ring_cycle)
		_ring.scale = Vector3(s, 1.0, s)
		var color: Color = COLORS.get(kind, COLORS[KIND_MOVE])
		_ring_mat.albedo_color = Color(color.r, color.g, color.b, (1.0 - ring_cycle) * 0.85 * fade)
	if _label != null:
		_label.modulate.a = fade
