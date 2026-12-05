extends RefCounted
## The ray node gives us a radius-scaled frame with local Y spanning the two
## solved endpoints. Author the flow in metres; never stretch a muzzle flare
## or a whole train of cells to fit a nearby wall.
const Brush := preload("res://scripts/vfx/schools/sunbreak_ray.gdshader")
const Shear := preload("res://scripts/vfx/schools/sunbreak_shear.gdshader")
const Flow := preload("res://assets/world/textures/terrain_noise.png") # Original, tiling linear fBm.
const RADIUS := 0.55 # Local unit at FireRay.BASE_RADIUS; _draw scales X/Z.
static var _meshes: Dictionary = {}


static func dress(node: MeshInstance3D, stage: StringName) -> Array[ShaderMaterial]:
	var driven: Array[ShaderMaterial] = []
	if stage not in [&"ray", &"release", &"tip"]:
		return driven
	if not _meshes.has(stage):
		_meshes[stage] = _build(stage)
	node.mesh = _meshes[stage]
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var paint := ShaderMaterial.new()
	paint.shader = Brush
	paint.set_shader_parameter(&"part", 0 if stage == &"ray" else (1 if stage == &"release" else 2))
	var offset := float(node.get_instance_id() % 97) * 0.19
	paint.set_shader_parameter(&"clock_offset", offset)
	if stage != &"release": paint.set_shader_parameter(&"flow_field", Flow)
	node.set_surface_override_material(0, paint)
	driven.append(paint)
	if stage == &"ray":
		var haze := ShaderMaterial.new()
		haze.shader = Shear
		haze.set_shader_parameter(&"clock_offset", offset)
		haze.set_shader_parameter(&"flow_field", Flow)
		node.set_surface_override_material(1, haze)
		driven.append(haze)
	return driven


static func _build(stage: StringName) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if stage == &"ray":
		# One joined skin. The shoulder sees into its pleated cross-section,
		# not down a stack of convex end faces. Use finer sampling at the mouth.
		var rings: Array[PackedVector3Array] = []
		for j in 113:
			var t := float(j) / 112.0
			var ring := PackedVector3Array()
			for k in 16:
				var angle := TAU * k / 16.0
				ring.append(Vector3(cos(angle), t * (0.28 + 0.72 * t), sin(angle)))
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
			for k in 18:
				var a := TAU * k / 18.0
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
		st = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		# The box faces only delimit optical integration inside the solved ray.
		var envelope := BoxMesh.new()
		envelope.size = Vector3(RADIUS * 2.0, 1.0, RADIUS * 2.0)
		st.append_from(envelope, 0, Transform3D(Basis.IDENTITY, Vector3.UP * 0.5))
		st.commit(mesh)
		mesh.custom_aabb = AABB(Vector3(-RADIUS, 0.0, -RADIUS), envelope.size)
	else:
		mesh.custom_aabb = mesh.get_aabb().grow(0.30)
	return mesh



static func _weld(st: SurfaceTool) -> void:
	const SECTION := [Vector2(0.03,0.002), Vector2(0.98,0.003), Vector2(1.0,0.008),
		Vector2(0.63,0.017), Vector2(0.31,0.020), Vector2(0.11,0.027), Vector2(0.02,0.029)]
	const SIDES := 52
	var rings: Array[PackedVector3Array] = []
	for row: Vector2 in SECTION:
		var ring := PackedVector3Array()
		for k in SIDES:
			var a := TAU*k/SIDES
			var feed := pow(maxf(0.0,cos(a+1.62)),15.0)
			var fork := pow(maxf(0.0,cos(a-0.48)),11.0)
			var spur := pow(maxf(0.0,cos(a-2.65)),9.0)
			var r := row.x*(0.093+0.275*feed+0.159*fork+0.127*spur)
			var bend := a+row.x*0.29*sin(a-0.54)
			ring.append(Vector3(cos(bend)*r,row.y,sin(bend)*r))
		rings.append(ring)
	_skin(st, rings)


# Smooth side normals from the actual neighbouring cross-sections. Both caps
# are triangulated inside the tiny end rings; no camera-facing surfaces.
static func _skin(st: SurfaceTool, rings: Array[PackedVector3Array]) -> void:
	var sides := rings[0].size()
	var last := rings.size() - 1
	for j in rings.size():
		for k in sides:
			var across := rings[j][(k + 1) % sides] - rings[j][(k + sides - 1) % sides]
			var along := rings[mini(j + 1, last)][k] - rings[maxi(0, j - 1)][k]
			st.set_normal(along.cross(across).normalized())
			st.set_uv(Vector2(float(j) / last, 0.0))
			st.add_vertex(rings[j][k])
			if j == last: continue
			var p := j * sides + k
			var q := j * sides + (k + 1) % sides
			_tri(st, p, q, p + sides)
			_tri(st, q, q + sides, p + sides)
	for k in range(1, sides - 1):
		_tri(st, 0, k + 1, k)
		var top := last * sides
		_tri(st, top, top + k, top + k + 1)


static func _tri(st: SurfaceTool, a: int, b: int, c: int) -> void:
	st.add_index(a)
	st.add_index(b)
	st.add_index(c)


