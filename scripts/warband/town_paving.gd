extends RefCounted
## Setts laid outward from the cooking hearth. Adjacent courses use exactly
## the same bed line; the small cut between stones is filled, never see-through.
const PAINT := preload("res://scripts/world/shaders/hearthstone.gdshader")
const SLOTS := 192
const FIELD := [Color("94846b"), Color("848477"), Color("908470"), Color("787d7e"), Color("998b78")]
const KERB := [Color("315860"), Color("39636a"), Color("41686e")]
const FIRED := [Color("a95936"), Color("aa633c"), Color("b97749")]

static func lay(parent: Node3D, span: Vector2, cell: float, ragged: float, seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := span * 0.5
	# A joint can stop anywhere along the course without needing its neighbour
	# to stop there too. Both use the same polygonal arc between the slots.
	var inner := 0.0
	var row := 0
	var vertex_offset := 0
	var bed_line := _course(inner, half, ragged)
	while inner < half.y - 0.001:
		var edging := row == 3 or row == 7 or row == 8
		var depth := cell * (0.33 if edging else rng.randf_range(0.58, 0.80))
		var outer := minf(inner + depth, half.y)
		if half.y - outer < 0.26:
			outer = half.y
		var next_line := _course(outer, half, ragged)
		var mid_r := (inner + outer) * 0.5
		var slot_width := TAU * mid_r / SLOTS
		var wanted := cell * (0.52 if edging else 1.07)
		var slots_per_block := maxi(2, roundi(wanted / slot_width))
		var first := rng.randi_range(0, SLOTS - 1)
		var end := first + SLOTS
		while first < end:
			var count := mini(end - first, maxi(1, roundi(slots_per_block * rng.randf_range(0.79, 1.27))))
			if end - first - count < slots_per_block * 0.5:
				count = end - first
			var palette: Array = FIRED if row == 7 else (KERB if edging else FIELD)
			var ink: Color = palette[rng.randi_range(0, palette.size()-1)]
			if mid_r < 1.25:
				ink = ink.darkened(0.32) # spent fuel and ash inside the stone kerb
			# The thin courses take a cut brass border. Keep material selection
			# constant over the triangles; RGB is still the mason's stone tint.
			ink.a = 0.0 if row == 7 else (0.5 if edging else 1.0)
			_block(mesh, vertex_offset, first, count, bed_line, next_line, outer-inner, slot_width, ink)
			vertex_offset += 3*(count+1)
			first += count
		inner = outer
		bed_line = next_line
		row += 1
	var view := MeshInstance3D.new()
	view.name = "Paving"
	view.mesh = mesh.commit()
	var pigment := ShaderMaterial.new()
	pigment.shader = PAINT
	pigment.set_shader_parameter("grain", preload("res://assets/world/textures/terrain_noise.png"))
	pigment.set_shader_parameter("rock", preload("res://assets/world/textures/granite.png"))
	pigment.set_shader_parameter("stone_normal", preload("res://assets/world/textures/granite_n.png"))
	view.material_override = pigment
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(view)

## An ellipse only at the perimeter: round about the fire, opening out into
## the wider east/west market. The weathered edge stays a continuous course.
static func _course(radius: float, half: Vector2, ragged: float) -> PackedVector3Array:
	var points := PackedVector3Array()
	points.resize(SLOTS)
	var spread := smoothstep(2.0, half.y, radius)
	for slot in SLOTS:
		var a := TAU * float(slot) / SLOTS
		var rim := 1.0 + spread * ragged * (0.27*sin(5.0*a) + 0.14*cos(9.0*a))
		points[slot] = Vector3(cos(a)*radius*lerpf(1.0, half.x/half.y, spread)*rim, 0.017, sin(a)*radius*rim)
	return points


static func _block(mesh: SurfaceTool, start: int, first: int, count: int, inner: PackedVector3Array,
		outer: PackedVector3Array, width: float, slot_width: float, ink: Color) -> void:
	# UV is measured in metres from the middle of this stone, UV2 its half
	# extents. The shader therefore cuts a centimetre joint on any size stone.
	var extent := Vector2(count * slot_width, width) * 0.5
	mesh.set_color(ink)
	mesh.set_uv2(extent)
	for i in count + 1:
		var x := -extent.x + slot_width*i
		var k := (first+i) % SLOTS
		var across := (outer[k]-inner[k]).normalized()
		var along := Vector3(-across.z, 0.0, across.x)
		var u := x / extent.x
		var cap := 1.0-u*u
		# An eased crown on the rubbed middle, flush along the entire
		# boundary. Its light turns with the court instead of lying flat.
		var crown := 0.012
		mesh.set_normal((Vector3.UP-across*(cap*2.0*crown/extent.y)).normalized())
		mesh.set_uv(Vector2(x, -extent.y))
		mesh.add_vertex(inner[k])
		mesh.set_normal((Vector3.UP+along*(u*2.0*crown/extent.x)).normalized())
		mesh.set_uv(Vector2(x, 0.0))
		mesh.add_vertex(0.5*(inner[k]+outer[k]) + Vector3.UP*cap*crown)
		mesh.set_normal((Vector3.UP+across*(cap*2.0*crown/extent.y)).normalized())
		mesh.set_uv(Vector2(x, extent.y))
		mesh.add_vertex(outer[k])
		if i == 0:
			continue
		var p := start + (i-1)*3
		for band in 2:
			var a := p + band
			mesh.add_index(a)
			mesh.add_index(a+1)
			mesh.add_index(a+4)
			if band != 0 or inner[k].x != 0.0 or inner[k].z != 0.0:
				mesh.add_index(a)
				mesh.add_index(a+4)
				mesh.add_index(a+3)
