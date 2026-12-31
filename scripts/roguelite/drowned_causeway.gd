extends RefCounted
## The Drowned Causeway (Flooded Sea-Fort) biome assembly, wet stone & tidewater
## materials, harbor cresset lighting, wave lanes, and enemy spawn posts.

const Drift := preload("res://scripts/roguelite/arena_drift.gd")
const ID := "drowned_causeway"
const DIR := "res://assets/world/drowned_causeway/"
const SKY_PATH := "res://assets/world/skies/drowned_causeway.png"
const MAPS := [
	"flagstone_albedo", "flagstone_normal", "flagstone_orm",
	"seawall_albedo", "seawall_normal", "seawall_orm",
	"hull_oak_albedo", "hull_oak_normal", "hull_oak_orm",
	"iron_albedo", "iron_normal", "iron_orm",
	"water_foam",
]
const FLOOR_SHADER := preload("res://scripts/world/shaders/drowned_floor.gdshader")
const WATER_SHADER := preload("res://scripts/world/shaders/drowned_water.gdshader")
const SURGE_SHADER := preload("res://scripts/world/shaders/drowned_surge.gdshader")
const WATER_Y := 0.24
const OUTER_OCEAN_Y := -0.35
const MOON_TOWARD := Vector3(-0.428885, 0.406737, -0.806613)

# Unscaled Blender fort footprint outline (converted to Godot X, Z = bx, -by),
# expanded slightly into the thick masonry seawall so TidewaterPlane stays tucked
# cleanly inside the perimeter without poking out over the lower outer ocean.
const COURT_POLYGON := [
	Vector2(-18.6, 38.6),
	Vector2(18.6, 38.6),
	Vector2(34.6, 24.4),
	Vector2(34.6, -22.4),
	Vector2(20.6, -38.6),
	Vector2(-20.6, -38.6),
	Vector2(-34.6, -22.4),
	Vector2(-34.6, 24.4),
]


static func solid(label: String) -> bool:
	return label.begins_with("Floor") or label.begins_with("Boundary") or label.begins_with("Cover")


static func _map(key: String) -> Texture2D:
	return load(DIR + key + ".png") as Texture2D


static func pavement() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = FLOOR_SHADER
	mat.set_shader_parameter("flagstone_albedo", _map("flagstone_albedo"))
	mat.set_shader_parameter("flagstone_normal", _map("flagstone_normal"))
	mat.set_shader_parameter("flagstone_orm", _map("flagstone_orm"))
	mat.set_shader_parameter("wear_noise", TextureLibrary.texture("terrain_noise"))
	mat.set_shader_parameter("water_y", WATER_Y)
	mat.set_shader_parameter("moon_dir", MOON_TOWARD)
	return mat


static func surge_material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = SURGE_SHADER
	mat.set_shader_parameter("foam_map", _map("water_foam"))
	mat.set_shader_parameter("normal_map", TextureLibrary.texture("water_normal"))
	return mat


static func wave_lanes(layout) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if layout == null:
		return out
	var meta: Dictionary = layout.metadata
	var lay: Dictionary = meta.get("layout", {})
	var raw_lanes: Array = lay.get("wave_lanes", [])
	var s: float = layout.XZ_SCALE
	var origin: Vector3 = layout.global_position if layout.is_inside_tree() else Vector3.ZERO
	for lane in raw_lanes:
		if not (lane is Dictionary):
			continue
		out.append({
			"id": str(lane.get("id", "mid")),
			"z": origin.z + float(lane.get("z", 0.0)) * s,
			"half_width": float(lane.get("half_width", 4.8)) * s,
			"x_min": origin.x + float(lane.get("x_min", -34.0)) * s,
			"x_max": origin.x + float(lane.get("x_max", 34.0)) * s,
			"y": origin.y + WATER_Y,
		})
	return out


static func posts(ground, rng: RandomNumberGenerator, rolls: Array[Dictionary], skip: Array[Vector3],
		margin: float, keep_off: float) -> Array[Vector3]:
	var lay: Dictionary = ground.arena_layout.metadata.layout
	var s: float = ground.arena_layout.XZ_SCALE
	var raw_perches: Array = lay.get("mortar_perches", [])
	var perch_order: Array[int] = []
	for i in raw_perches.size():
		perch_order.append(i)
	# Deterministic Fisher-Yates shuffle across perches, keeping pairs spread across W & E walls.
	for i in range(perch_order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := perch_order[i]
		perch_order[i] = perch_order[j]
		perch_order[j] = tmp
	var perch_cursor := 0

	# Stations are already XZ-scaled by ArenaLayout._scale_metadata().
	var stations: Array = lay.get("stations", [])
	var station_order: Array[int] = []
	for i in stations.size():
		station_order.append(i)
	for i in range(station_order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := station_order[i]
		station_order[i] = station_order[j]
		station_order[j] = tmp
	var station_cursor := 0

	var reserved: Array[Vector3] = skip.duplicate()
	var positions: Array[Vector3] = []
	var free: Array[int] = []
	var brute_spacing := maxf(6.5, keep_off * 0.65)
	var boss_idx := 0

	for i in rolls.size():
		var spec := rolls[i]
		var species := str(spec.get("species", ""))
		var at := Vector3.INF
		if bool(spec.get("boss", false)) or species == "sea_captain":
			var dais: Vector3 = ground.reward_point(0, 1, 0.0) if boss_idx == 0 \
				else ground.reward_point(boss_idx, 4, 4.5)
			if dais.is_finite():
				at = dais
				boss_idx += 1
		elif species == "abyssal_mortar":
			while perch_cursor < perch_order.size():
				var p: Array = raw_perches[perch_order[perch_cursor]]
				perch_cursor += 1
				var local_pt := Vector3(float(p[0]) * s, float(p[1]), float(p[2]) * s)
				var world_pt: Vector3 = ground.to_global(local_pt)
				if not _clear(world_pt, reserved, 3.0):
					continue
				at = world_pt
				spec["perch_yaw"] = float(p[3])
				spec["perched"] = true
				break
		elif species == "anchor_brute":
			while station_cursor < station_order.size():
				var st: Array = stations[station_order[station_cursor]]
				station_cursor += 1
				var foot: Vector3 = ground.mob_foot(Vector2(float(st[0]), float(st[2])))
				if not foot.is_finite() or not _clear(foot, reserved, brute_spacing):
					continue
				at = foot
				break
		positions.append(at)
		if at.is_finite():
			reserved.append(at)
		else:
			free.append(i)

	if not free.is_empty():
		var spread: Array[Vector3] = ground.spread_points(rng, free.size(), reserved, margin, keep_off)
		for i in spread.size():
			positions[free[i]] = spread[i]
		if spread.size() < free.size():
			positions.resize(free[spread.size()])
	return positions


static func _clear(foot: Vector3, held: Array[Vector3], gap: float) -> bool:
	var gap_sq := gap * gap
	for point in held:
		if point.distance_squared_to(foot) < gap_sq:
			return false
	return true


static func _pbr(stem: String, tint: Color, triplanar: bool, uv_scale: float,
		metallic_factor: float, normal_scale: float = 0.9, roughness_scale: float = 1.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.albedo_texture = _map(stem + "_albedo")
	mat.normal_enabled = true
	mat.normal_texture = _map(stem + "_normal")
	mat.normal_scale = normal_scale
	var orm := _map(stem + "_orm")
	mat.ao_enabled = true
	mat.ao_texture = orm
	mat.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	mat.ao_light_affect = 0.45
	mat.roughness_texture = orm
	mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	mat.roughness = roughness_scale
	if metallic_factor > 0.0:
		mat.metallic_texture = orm
		mat.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
		mat.metallic = metallic_factor
	else:
		mat.metallic = 0.0
	if triplanar:
		mat.uv1_triplanar = true
		mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3.ONE * uv_scale
	return mat


static func _materials() -> Dictionary:
	var stone := _pbr("seawall", Color("bcc6ce"), true, 0.24, 0.0, 0.95, 1.0)
	# Wave-lashed raw coastal basalt rock for outer SeaStacks (natural fractured granite, not brick ashlar!).
	var sea_stack := StandardMaterial3D.new()
	sea_stack.albedo_color = Color("3a4b56")
	sea_stack.albedo_texture = TextureLibrary.texture("granite")
	sea_stack.normal_enabled = true
	sea_stack.normal_texture = TextureLibrary.texture("granite_n")
	sea_stack.normal_scale = 1.15
	sea_stack.uv1_triplanar = true
	sea_stack.uv1_world_triplanar = true
	sea_stack.uv1_scale = Vector3.ONE * 0.14
	sea_stack.roughness = 0.72
	sea_stack.metallic = 0.0
	var oak := _pbr("hull_oak", Color("c8beb6"), false, 0.52, 1.0, 0.95, 1.0)
	var iron := _pbr("iron", Color("d2d6da"), false, 0.75, 1.0, 0.90, 1.0)
	var coals := StandardMaterial3D.new()
	coals.albedo_color = Color("5a1a08")
	coals.emission_enabled = true
	coals.emission = Color("ff6e1a")
	coals.emission_texture = TextureLibrary.texture("rock")
	coals.uv1_scale = Vector3.ONE * 2.4
	coals.emission_energy_multiplier = 4.8
	coals.roughness = 0.75
	return {
		"Stone": stone,
		"Oak": oak,
		"Iron": iron,
		"Coals": coals,
		"SeaStack_Stone": sea_stack,
	}


static func _places(rows: Array, span_scale: float = 1.0) -> Array[Dictionary]:
	var instances: Array[Dictionary] = []
	for row: Array in rows:
		var basis := Basis(Vector3.UP, float(row[3])) \
			* Basis.from_scale(Vector3(span_scale, 1.0, span_scale)) * float(row[4])
		var pose := Transform3D(basis, Vector3(float(row[0]), float(row[1]), float(row[2])))
		instances.append({"transform": pose})
	return instances


static func build(layout, seed_value: int, pace: Callable) -> Environment:
	var root := Node3D.new()
	root.name = "DrownedCauseway"
	layout.add_child(root)

	var span_groups := ["Bastion", "Arch"]
	var placements := {}
	var raw_placements: Dictionary = layout.metadata.layout.get("placements", {})
	for group: String in raw_placements:
		var s: float = layout.XZ_SCALE if group in span_groups else 1.0
		placements[group] = _places(raw_placements[group], s)

	var mats := _materials()
	for master: MeshInstance3D in layout.model.find_children("*_*", "MeshInstance3D", true, false):
		var group := str(master.name).get_slice("_", 0)
		var finish := str(master.name).get_slice("_", 1)
		if not placements.has(group):
			continue
		var paint: Material = mats.get(master.name, mats.get(finish, mats["Stone"]))
		WorldScatter.cluster(root, master.name, master.mesh, paint, placements[group])
		if pace.is_valid():
			await pace.call()

	var skirt := layout.model.get_node_or_null("SeaSkirt") as MeshInstance3D
	if skirt != null:
		skirt.material_override = mats["Stone"]

	_build_waters(root, layout.XZ_SCALE)
	if pace.is_valid():
		await pace.call()

	var braziers: Array[Dictionary] = placements.get("Brazier", [])
	await _fires_and_spray(root, braziers, layout.XZ_SCALE, seed_value, pace)
	return _storm_environment(root)


static func _build_waters(root: Node3D, xz_scale: float) -> void:
	# Ankle-deep black tidewater mesh clipped cleanly to the octagonal fort basin
	# so it fills the flooded court (y = WATER_Y) without poking past outer seawalls.
	var inner_mat := ShaderMaterial.new()
	inner_mat.shader = WATER_SHADER
	inner_mat.set_shader_parameter("normal_map", TextureLibrary.texture("water_normal"))
	inner_mat.set_shader_parameter("foam_map", _map("water_foam"))
	inner_mat.set_shader_parameter("moon_dir", MOON_TOWARD)
	inner_mat.set_shader_parameter("swell_amp", 0.022)
	inner_mat.set_shader_parameter("ripple_scale", 0.115)
	inner_mat.set_shader_parameter("ripple_speed", 0.055)
	inner_mat.set_shader_parameter("base_alpha", 0.78)
	inner_mat.set_shader_parameter("shore_foam_boost", 1.0)
	inner_mat.set_shader_parameter("dais_radius", 11.2 * xz_scale)
	inner_mat.set_shader_parameter("court_half", Vector2(33.8 * xz_scale, 23.8 * xz_scale))

	var tide := MeshInstance3D.new()
	tide.name = "TidewaterPlane"
	tide.mesh = _octagon_water_mesh(xz_scale, 28)
	tide.material_override = inner_mat
	tide.position.y = WATER_Y
	tide.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(tide)

	# Outer dark roaring storm ocean surrounding the sea-fort out to the sea-stacks.
	var outer_mat := ShaderMaterial.new()
	outer_mat.shader = WATER_SHADER
	outer_mat.set_shader_parameter("normal_map", TextureLibrary.texture("water_normal"))
	outer_mat.set_shader_parameter("foam_map", _map("water_foam"))
	outer_mat.set_shader_parameter("moon_dir", MOON_TOWARD)
	outer_mat.set_shader_parameter("deep_color", Color("03080c"))
	outer_mat.set_shader_parameter("shallow_color", Color("091720"))
	outer_mat.set_shader_parameter("swell_amp", 0.44)
	outer_mat.set_shader_parameter("ripple_scale", 0.065)
	outer_mat.set_shader_parameter("ripple_speed", 0.075)
	outer_mat.set_shader_parameter("base_alpha", 0.98)
	outer_mat.set_shader_parameter("shore_foam_boost", 0.0)

	var ocean := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(680.0, 680.0)
	plane.subdivide_width = 96
	plane.subdivide_depth = 96
	ocean.name = "StormOceanPlane"
	ocean.mesh = plane
	ocean.material_override = outer_mat
	ocean.position.y = OUTER_OCEAN_Y
	ocean.extra_cull_margin = 1.0
	ocean.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ocean)


static func _octagon_water_mesh(xz_scale: float, rings: int) -> ArrayMesh:
	var poly: Array[Vector2] = []
	for p: Vector2 in COURT_POLYGON:
		poly.append(p * xz_scale)
	# Subdivide each polygon edge into 4 segments for crisp vertex ripples.
	var rim: Array[Vector2] = []
	var segs := 4
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		for k in segs:
			rim.append(a.lerp(b, float(k) / float(segs)))
	var n := rim.size()
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var up := Vector3.UP
	var prev_ring: Array[Vector3] = []
	for r in range(1, rings + 1):
		var frac := float(r) / float(rings)
		var cur_ring: Array[Vector3] = []
		for i in n:
			var pt := rim[i] * frac
			cur_ring.append(Vector3(pt.x, 0.0, pt.y))
		if r == 1:
			var center := Vector3.ZERO
			for i in n:
				var j := (i + 1) % n
				_water_tri(tool, center, cur_ring[i], cur_ring[j], up)
		else:
			for i in n:
				var j := (i + 1) % n
				_water_tri(tool, prev_ring[i], cur_ring[i], cur_ring[j], up)
				_water_tri(tool, prev_ring[i], cur_ring[j], prev_ring[j], up)
		prev_ring = cur_ring
	return tool.commit()


static func _water_tri(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, up: Vector3) -> void:
	for p in [a, b, c]:
		tool.set_normal(up)
		tool.set_uv(Vector2(p.x * 0.05, p.z * 0.05))
		tool.add_vertex(p)


static func _fires_and_spray(root: Node3D, stands: Array[Dictionary], xz_scale: float,
		seed_value: int, pace: Callable) -> void:
	var fire := CampKit.Merged.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ 0x51a7
	var embers := PackedVector3Array()
	for entry in stands:
		var pose: Transform3D = entry.transform
		fire.group = pose
		FireFx.flame_cards(fire, TextureLibrary.flame_material(), rng, 1.85, 1.78)
		var at := pose * (Vector3.UP * 1.98)
		embers.append(at)
		var light := OmniLight3D.new()
		light.light_color = Color("ff923e")
		light.light_energy = 4.5
		light.omni_range = 13.0 * pose.basis.x.length()
		light.position = at
		root.add_child(light)
		if pace.is_valid():
			await pace.call()
	if not stands.is_empty():
		fire.commit(root, "HarborBrazierFlames", false)
		Drift.scatter(root, embers, seed_value, true)
	# Fine blowing coastal sea-spray mist drifting across the flooded causeway.
	var spray_origins := PackedVector3Array()
	for gx in [-26.0, -13.0, 0.0, 13.0, 26.0]:
		for gz in [-22.0, -8.0, 8.0, 22.0]:
			spray_origins.append(Vector3(gx * xz_scale, WATER_Y + 3.4, gz * xz_scale))
	_sea_spray(root, spray_origins, seed_value)
	WorldEnvironmentKit.budget_practicals(root)


static func _sea_spray(parent: Node3D, origins: PackedVector3Array, seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ 0x9c21
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.08, 0.08)
	var paint := ShaderMaterial.new()
	paint.shader = Drift.DRIFT
	paint.set_shader_parameter("sparks", true)
	var drops: Array[Dictionary] = []
	for origin in origins:
		for _i in 6:
			var offset := Vector3(rng.randf_range(-5.5, 5.5), rng.randf_range(-2.2, 2.6), rng.randf_range(-5.5, 5.5))
			var col := Color("7ca4ba").lerp(Color("c6e0ec"), rng.randf())
			col.a = rng.randf()
			drops.append({"transform": Transform3D(Basis.IDENTITY, origin + offset), "color": col})
	WorldScatter.cluster(parent, "SeaSprayMist", mesh, paint, drops)
	var stand := parent.get_node_or_null("SeaSprayMist") as MultiMeshInstance3D
	if stand != null:
		stand.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		stand.extra_cull_margin = 8.0


static func _storm_environment(root: Node3D) -> Environment:
	# Cool silver-blue directional moonlight matching the painted storm-rift sky.
	var key := DirectionalLight3D.new()
	key.name = "StormMoonKey"
	key.basis = Basis.looking_at(-MOON_TOWARD.normalized(), Vector3.UP)
	key.light_color = Color("b6d8f0")
	key.light_energy = 1.48
	key.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	root.add_child(key)

	# Subtle cool maritime back-rim light so wet barnacles, chains & ship hulls
	# read with dramatic form against the dark ocean without washing out shadows.
	var rim := DirectionalLight3D.new()
	rim.name = "StormSeaFill"
	rim.basis = Basis.looking_at(Vector3(0.45, -0.55, 0.70).normalized(), Vector3.UP)
	rim.light_color = Color("6b92ad")
	rim.light_energy = 0.52
	rim.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	root.add_child(rim)

	var sky_mat := PanoramaSkyMaterial.new()
	sky_mat.panorama = load(SKY_PATH) as Texture2D
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL

	var air := Environment.new()
	air.background_mode = Environment.BG_SKY
	air.sky = sky
	air.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	air.ambient_light_color = Color("5a7c96")
	air.ambient_light_energy = 0.76
	air.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	air.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	air.tonemap_exposure = 1.12
	air.glow_enabled = true
	air.glow_intensity = 0.52
	air.glow_hdr_threshold = 0.96
	air.fog_enabled = true
	air.fog_mode = Environment.FOG_MODE_DEPTH
	air.fog_depth_begin = 30.0
	air.fog_depth_end = 230.0
	air.fog_depth_curve = 1.55
	air.fog_light_color = Color("1f313e")
	air.fog_sky_affect = 0.0
	air.fog_density = 0.80
	return air
