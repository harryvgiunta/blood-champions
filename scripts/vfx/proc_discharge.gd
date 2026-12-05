extends RefCounted
## One conductor mesh per receipt: contact positions determine even the vertex
## count and fork placement, so no fixed bank page or endpoint cache fits it.
## Once solved, the shader opens it in order without rebuilding the mesh.
const INK := preload("res://scripts/vfx/proc_discharge.gdshader")
const MAX_LINKS := 9 # Blood Arc: 3 + its six stacks.
const HOP_SECONDS := 0.055
const LEADER_SECONDS := 0.080
const LINK_SECONDS := 0.34


static func draw(parent: Node3D, label: String, origin: Vector3, points: Array,
		colour: Color) -> void:
	if not is_instance_valid(parent) or not origin.is_finite():
		return
	var pen := SurfaceTool.new()
	pen.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cursor := origin
	var hops := 0
	var base := 0
	for entry in points:
		if not entry is Vector3:
			continue
		var contact: Vector3 = entry
		if not contact.is_finite() or contact.distance_squared_to(cursor) < 0.0001:
			continue
		var delay := hops * HOP_SECONDS
		if hops == 0:
			base = _bead(pen, base, Vector3.ZERO, delay)
		var salt := absi(hash(contact)) % 997
		base = _link(pen, base, cursor - origin, contact - origin, delay, salt)
		base = _bead(pen, base, contact - origin, delay + LEADER_SECONDS)
		cursor = contact
		hops += 1
		if hops >= MAX_LINKS:
			break
	if hops == 0:
		return
	var mark := MeshInstance3D.new()
	mark.name = label
	mark.top_level = true
	mark.position = origin
	mark.mesh = pen.commit()
	mark.extra_cull_margin = 0.16 # Allow for the shader-expanded bead/ribbon.
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var paint := ShaderMaterial.new()
	paint.shader = INK
	paint.set_shader_parameter(&"pigment", colour)
	paint.set_shader_parameter(&"leader_seconds", LEADER_SECONDS)
	paint.set_shader_parameter(&"age", 0.0)
	mark.material_override = paint
	parent.add_child(mark)
	var duration := (hops - 1) * HOP_SECONDS + LINK_SECONDS
	var clock := mark.create_tween()
	clock.tween_property(paint, ^"shader_parameter/age", duration, duration)
	clock.tween_callback(mark.queue_free)


static func _link(pen: SurfaceTool, base: int, a: Vector3, b: Vector3,
		delay: float, salt: int) -> int:
	var span := b - a
	var length := span.length()
	var axis := span / length
	var side := axis.cross(Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT).normalized()
	var lift := axis.cross(side)
	var steps := clampi(ceili(length * 2.5), 5, 18)
	var throw_m := minf(length * 0.091, 0.29)
	var path := PackedVector3Array([a])
	for j in range(1, steps):
		var t := float(j) / steps
		# Two scales of kink. Fade their envelope, never perturb the contacts.
		var kink := side * (sin(salt + j * 2.43) + 0.50 * sin(salt + j * 0.85))
		kink += lift * (0.81 * sin(0.7 * salt + j * 1.94))
		path.append(a.lerp(b, t) + kink * throw_m * sin(PI * t))
	path.append(b)
	var width := clampf(length * 0.055, 0.017, 0.105)
	base = _ribbon(pen, base, path, Vector2(0, 1), delay, width)
	# A failed leader peels away from a real kink. No invented destination bead
	# or hot return stroke on the fork; even on a long link it dies close by.
	var k := clampi(roundi(steps * (0.31 + 0.04 * (salt % 7))), 1, steps - 1)
	var reach := minf(length * 0.16, 0.60)
	var out := (side if salt % 2 == 0 else -side) * 0.62 + lift * 0.26
	var start := path[k]
	var fork := PackedVector3Array([start, start + (axis * 0.21 + out * 0.50) * reach,
		start + (axis * 0.62 + out * 0.53) * reach, start + (axis * 0.85 + out) * reach])
	var u := float(k) / steps
	return _ribbon(pen, base, fork, Vector2(u, u + 0.22), delay, -width * 0.55)


## UV is (progress along the link, signed cross-section); NORMAL is the local
## conductor tangent. UV2 packs onset and half-width (negative = fork, 0 = bead).
static func _ribbon(pen: SurfaceTool, base: int, path: PackedVector3Array,
		window: Vector2, delay: float, width: float) -> int:
	var last := path.size() - 1
	for j in path.size():
		var t := float(j) / last
		var tangent := (path[mini(j + 1, last)] - path[maxi(j - 1, 0)]).normalized()
		var taper := lerpf(1.0, 0.08, t) if width < 0 else 0.56 + 0.44 * sin(t * PI)
		for across in [-1.0, 1.0]:
			pen.set_normal(tangent)
			pen.set_uv(Vector2(lerpf(window.x, window.y, t), across))
			pen.set_uv2(Vector2(delay, width * taper))
			pen.add_vertex(path[j])
		if j > 0:
			_quad(pen, base + j * 2 - 2)
	return base + path.size() * 2


static func _bead(pen: SurfaceTool, base: int, at: Vector3, delay: float) -> int:
	for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2.ONE]:
		pen.set_normal(Vector3.UP)
		pen.set_uv(corner)
		pen.set_uv2(Vector2(delay, 0.0))
		pen.add_vertex(at)
	_quad(pen, base)
	return base + 4


static func _quad(pen: SurfaceTool, base: int) -> void:
	pen.add_index(base)
	pen.add_index(base + 2)
	pen.add_index(base + 1)
	pen.add_index(base + 1)
	pen.add_index(base + 2)
	pen.add_index(base + 3)
