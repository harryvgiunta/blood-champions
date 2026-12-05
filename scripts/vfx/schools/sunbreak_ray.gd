extends RefCounted
## The ray node gives us a radius-scaled frame with local Y spanning the two
## solved endpoints. Author the flow in metres; never stretch a muzzle flare
## or a whole train of cells to fit a nearby wall.
const Atelier := preload("res://scripts/vfx/atelier.gd")
const Brush := preload("res://scripts/vfx/schools/sunbreak_ray.gdshader")
const PAGES := {&"ray": &"sunbreak/ray", &"release": &"sunbreak/release", &"tip": &"sunbreak/tip"}


static func dress(node: MeshInstance3D, stage: StringName) -> Array[ShaderMaterial]:
	var driven: Array[ShaderMaterial] = []
	if not PAGES.has(stage):
		return driven
	node.mesh = Atelier.mesh(PAGES[stage])
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var paint := ShaderMaterial.new()
	paint.shader = Brush
	paint.set_shader_parameter(&"part", 0 if stage == &"ray" else (1 if stage == &"release" else 2))
	var offset := float(node.get_instance_id() % 97) * 0.19
	paint.set_shader_parameter(&"clock_offset", offset)
	node.material_override = paint
	driven.append(paint)
	return driven


static func _build(stage: StringName) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if stage == &"ray":
		# Extra stations at the ends resolve the socket and the pointed air tip;
		# the travelling heat is shaded in metres between these stations.
		var rings: Array[PackedVector3Array] = []
		for j in 41:
			var t := smoothstep(0.0, 1.0, float(j) / 40.0)
			var ring := PackedVector3Array()
			for k in 8:
				var angle := TAU * k / 8.0
				ring.append(Vector3(cos(angle), t, sin(angle)))
			rings.append(ring)
		_skin(st, rings)
	elif stage == &"release":
		# A backwash folding INTO the mouth. Nothing on this one-shot projects
		# forward: it cannot herald a contact behind a wall at point-blank range.
		var lips: Array[PackedVector3Array] = []
		for j in 6:
			var r: float = [0.018, 0.074, 0.137, 0.142, 0.098, 0.031][j]
			var y: float = [-0.142, -0.116, -0.078, -0.052, -0.023, 0.0][j]
			var lip := PackedVector3Array()
			for k in 12:
				var a := TAU * k / 12.0
				var fold := 1.0 + 0.22 * sin(3.0 * a - j * 0.47) + 0.09 * cos(2.0 * a)
				lip.append(Vector3(cos(a) * r * fold, y, sin(a) * r * fold))
			lips.append(lip)
		_skin(st, lips)
	else:
		# One shallow splash with narrow runnels growing out of the same weld.
		# No second opaque button sitting in front of the beam endpoint.
		_weld(st)
	var mesh := st.commit()
	if stage == &"ray":
		# The stored X/Z coordinates are unit spokes, not the shaded radius.
		mesh.custom_aabb = AABB(Vector3(-0.18, 0.0, -0.18), Vector3(0.36, 1.0, 0.36))
	else:
		mesh.custom_aabb = mesh.get_aabb().grow(0.07)
	return mesh



static func _weld(st: SurfaceTool) -> void:
	# Scorched edge, copper lip and raised liquid centre. Keep the silhouette
	# larger than the axial filament so it reads beyond the socket end-on.
	const SECTION := [Vector2(0.99, 0.005), Vector2(1.0, 0.018),
		Vector2(0.68, 0.035), Vector2(0.32, 0.041), Vector2(0.06, 0.050)]
	const SIDES := 24
	var rings: Array[PackedVector3Array] = []
	for row: Vector2 in SECTION:
		var ring := PackedVector3Array()
		for k in SIDES:
			var a := TAU*k/SIDES
			var feed := pow(maxf(0.0,cos(a+1.62)),15.0)
			var fork := pow(maxf(0.0,cos(a-0.48)),11.0)
			var spur := pow(maxf(0.0,cos(a-2.65)),9.0)
			var r := row.x * (0.173 + 0.25 * feed + 0.19 * fork + 0.13 * spur)
			var bend := a+row.x*0.29*sin(a-0.54)
			ring.append(Vector3(cos(bend)*r,row.y,sin(bend)*r))
		rings.append(ring)
	_skin(st, rings, false)


# The socket needs a rear face when viewed down-axis; the weld sits on stone
# and needs no underside. All the shading comes from spokes or section UV.
static func _skin(st: SurfaceTool, rings: Array[PackedVector3Array], close_base := true) -> void:
	var sides := rings[0].size()
	var last := rings.size() - 1
	for j in rings.size():
		st.set_uv(Vector2(float(j) / last, 0.0))
		for k in sides:
			st.add_vertex(rings[j][k])
			if j == last: continue
			var p := j * sides + k
			var q := j * sides + (k + 1) % sides
			_tri(st, p, q, p + sides)
			_tri(st, q, q + sides, p + sides)
	for k in range(1, sides - 1):
		if close_base:
			_tri(st, 0, k + 1, k)
		var top := last * sides
		_tri(st, top, top + k, top + k + 1)


static func _tri(st: SurfaceTool, a: int, b: int, c: int) -> void:
	st.add_index(a)
	st.add_index(b)
	st.add_index(c)


