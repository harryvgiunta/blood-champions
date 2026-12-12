extends SceneTree
## Godot --headless --path . --script res://tools/bake_town_vista.gd
## Original skyline in town-local metres. The glacial outflow divides over
## two broken shelves; each cataract has a rolled lip and a flared bottom.
const Rock = preload("res://scripts/world/rock_kit.gd")
const Vista = preload("res://scripts/warband/town_vista.gd")
const CLIFF = preload("res://scripts/world/shaders/woodland_cliff.gdshader")
const FOAM = preload("res://scripts/world/shaders/town_falls.gdshader")
const SEED := 24851
const SOUTH := -64.0
var pen := SurfaceTool.new()
var water := SurfaceTool.new()
var rng := RandomNumberGenerator.new()
var blocks: Array[ArrayMesh] = []

func _initialize() -> void:
	rng.seed = SEED
	for i in 6: blocks.append(Rock.mesh("outcrop", SEED + 37 * i))
	pen.begin(Mesh.PRIMITIVE_TRIANGLES)
	water.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Main ridge. Deep notches leave two open windows to the blue peaks.
	for peak: Vector3 in [Vector3(-61, 26, 18), Vector3(-44, 38, 14), Vector3(-36, 31, 9),
			Vector3(-21, 33, 12), Vector3(-12, 20, 8), Vector3(3, 21, 8), Vector3(11, 35, 11),
			Vector3(23, 42, 10), Vector3(27, 28, 13), Vector3(49, 28, 16), Vector3(63, 32, 14)]:
		_stack(peak.x, SOUTH - 13.0, -3.0, peak.y, peak.z, peak.z * 0.82)
		for i in 5:
			var toe := peak.x + rng.randf_range(-0.93, 0.93) * peak.z
			_stack(toe, SOUTH - rng.randf_range(0.0, 6.0), -2.0, peak.y * rng.randf_range(0.39, 0.86),
				rng.randf_range(2.6, 6.4), rng.randf_range(3.2, 6.4))
	_pass(-29.0, 23.0, 5.2)
	_pass(12.5, 27.0, 7.2)
	var wall := ShaderMaterial.new()
	wall.shader = CLIFF
	wall.set_shader_parameter("stone", preload("res://assets/world/textures/granite.png"))
	wall.set_shader_parameter("relief", preload("res://assets/world/textures/granite_n.png"))
	wall.set_shader_parameter("moss", preload("res://assets/world/textures/terrain_grass.png"))
	wall.set_shader_parameter("noise_map", Vista.NOISE)
	pen.set_material(wall)
	pen.index()
	var mesh := pen.commit()
	var flow := ShaderMaterial.new()
	flow.shader = FOAM
	flow.set_shader_parameter("current", Vista.NOISE)
	water.set_material(flow)
	water.index()
	water.commit(mesh)
	mesh.resource_name = "KingfisherFalls"
	var err := ResourceSaver.save(mesh, Vista.FALLS, ResourceSaver.FLAG_COMPRESS)
	print("HEARTHSTEAD_FALLS surfaces=%d bounds=%s error=%s" % [mesh.get_surface_count(), mesh.get_aabb(), error_string(err)])
	quit(int(err != OK))


func _stack(x: float, z: float, bottom: float, top: float, width: float, depth: float) -> void:
	var stone := blocks[rng.randi_range(0, blocks.size() - 1)]
	var box := stone.get_aabb()
	var height := (top - bottom) / box.size.y
	var frame := Basis(Vector3.UP, rng.randf_range(-0.28, 0.28)).scaled_local(Vector3(width, height, depth))
	pen.append_from(stone, 0, Transform3D(frame, Vector3(x, bottom - height * box.position.y, z)))


func _pass(x: float, height: float, width: float) -> void:
	_stack(x, SOUTH - 4.0, -3.0, height - 0.55, width * 1.45, 9.0)
	# High buttresses enclose the source. Broken stone catches the spray
	# and hides the plunge pool below the trees, without adding a water plane.
	for hand in [-1, 1]:
		_stack(x + hand * width * 0.95, SOUTH, -2.0, height + rng.randf_range(2.0, 8.0), width * 0.56, 6.1)
		for i in 5:
			_stack(x + hand * width * rng.randf_range(0.3, 1.5), SOUTH + rng.randf_range(8.0, 14.0),
				-1.0, rng.randf_range(2.3, 6.0), rng.randf_range(1.5, 4.2), 3.3)
	for lane in 3:
		var share := [0.16, 0.58, 0.21][lane] as float
		var offset := [-0.48, -0.08, 0.38][lane] as float
		var lip := Vector3(x + width * offset, height, SOUTH - 4.0)
		var span := width * share
		for step in 24:
			var v := float(step) / 24.0
			var end := float(step + 1) / 24.0
			for u in 6:
				var left := float(u) / 6.0
				var right := float(u + 1) / 6.0
				for uv: Vector2 in [Vector2(left,v), Vector2(right,v), Vector2(right,end),
						Vector2(left,v), Vector2(right,end), Vector2(left,end)]:
					var fold := sin(uv.x * 13.0 + lane) * 0.16
					var t := uv.y
					var dx := (uv.x - 0.5) * span * (0.94 + 0.52 * t * t)
					var run := 11.0 * (1.0 - pow(1.0 - t, 4.0)) + 4.0 * t + fold
					water.set_uv(uv)
					water.set_uv2(Vector2(span, lane + 0.08 * x))
					water.set_normal(Vector3.BACK)
					water.add_vertex(lip + Vector3(dx, -height * t * t, run))
