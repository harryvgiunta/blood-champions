extends RefCounted
## The ward and walk surface mount like any other arena. Only the master
## castings are instanced; none of the architecture adds a second walk layer.

const Drift := preload("res://scripts/roguelite/arena_drift.gd")
const ID := "black_sanctuary"
const DIR := "res://assets/world/sanctuary/"
const MAPS := ["inlay", "magma", "throne", "chains", "pyre"]
const FLOOR := preload("res://scripts/world/shaders/sanctuary_floor.gdshader")
const GILT := preload("res://scripts/world/shaders/sanctuary_gilt.gdshader")
const MAGMA := preload("res://scripts/world/shaders/sanctuary_magma.gdshader")
const SKY := preload("res://scripts/world/shaders/sanctuary_sky.gdshader")
const MAGMA_Y := -4.2
const RAM := {"kind": "sanctuary", "species": "brimstone_ram", "cost": 5.5}
const SALAMANDER := {"kind": "sanctuary", "species": "magma_salamander", "cost": 1.5, "can_elite": false}
const ESCORT := [RAM, SALAMANDER, {"kind": "flying", "species": "ashen_gargoyle", "cost": 2.5}]


# The same placement pass runs in the private gate viewport and on direct
# travel. Read the actual perimeter and eroded walk surface, not physics rays
# against a map which may not yet be registered. Reserve the stone touchdown,
# never the lava, in the crowd's spacing pass.
static func posts(ground, rng: RandomNumberGenerator, rolls: Array[Dictionary], skip: Array[Vector3],
		margin: float, keep_off: float) -> Array[Vector3]:
	var stations: Array = ground.arena_layout.metadata.layout.stations
	var vents := _vents(ground, skip, keep_off)
	var reserved: Array[Vector3] = skip.duplicate()
	var positions: Array[Vector3] = []
	var free: Array[int] = []
	var rams := 0
	var clutch := 0
	for i in rolls.size():
		var spec := rolls[i]
		var at := Vector3.INF
		if i < stations.size() and spec.species != SALAMANDER.species:
			# Altar first, then one sentry for each stained-glass wing.
			at = ground.mob_foot(Vector2(stations[i][0], stations[i][2]))
		elif spec.species == RAM.species and rams < 2:
			var s: float = ground.arena_layout.XZ_SCALE
			at = ground.mob_foot((Vector2(-4, -5) if rams == 0 else Vector2(4, 4)) * s)
			rams += 1
		elif spec.species == SALAMANDER.species:
			while not vents.is_empty():
				var site: Dictionary = vents.pop_back()
				if not _clear(site.foot, reserved, 3.2): continue
				at = site.foot
				spec["vent"] = site.vent
				spec["delay"] = 0.18 + 0.36 * clutch
				clutch += 1
				break
		positions.append(at)
		if at.is_finite(): reserved.append(at)
		else: free.append(i)
	var other: Array[Vector3] = ground.spread_points(rng, free.size(), reserved, margin, keep_off)
	for i in other.size(): positions[free[i]] = other[i]
	if other.size() < free.size(): positions.resize(free[other.size()])
	return positions


static func _clear(foot: Vector3, held: Array[Vector3], gap: float) -> bool:
	for point in held:
		if point.distance_squared_to(foot) < gap * gap: return false
	return true


static func _vents(ground, skip: Array[Vector3], keep_off: float) -> Array[Dictionary]:
	var rim: Array = ground.arena_layout.metadata.boundary_points
	var sites: Array[Dictionary] = []
	for i in rim.size():
		var p := Vector2(rim[i][0], rim[i][2])
		var next: Array = rim[(i + 1) % rim.size()]
		var prev: Array = rim[i - 1]
		var inward := Vector2(next[2] - prev[2], prev[0] - next[0]).normalized()
		var landing := p + inward * 2.4
		if not ground.crowd_ground(landing, 1.8): continue
		var foot: Vector3 = ground.mob_foot(landing)
		var outside := p - inward * 3.2
		var vent: Vector3 = ground.to_global(Vector3(outside.x, MAGMA_Y, outside.y))
		if not foot.is_finite() or ground.contains(vent) or not _clear(foot, skip, keep_off): continue
		# Start on the approach, then spill over the two southern star points.
		sites.append({"foot": foot, "vent": vent, "distance": p.distance_squared_to(Vector2(0, 20.0 * ground.arena_layout.XZ_SCALE))})
	sites.sort_custom(func(a, b): return a.distance > b.distance)
	return sites


static func solid(label: String) -> bool:
	return label.begins_with("Floor") or label == "BoundaryWard"


static func _map(key: String) -> Texture2D:
	return load(DIR + key + ".png") as Texture2D


static func pavement() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = FLOOR
	mat.set_shader_parameter("paving", TextureLibrary.texture("rock"))
	mat.set_shader_parameter("relief", TextureLibrary.texture("rock_n"))
	mat.set_shader_parameter("basalt", CaveKit.texture("cave_basalt_albedo"))
	mat.set_shader_parameter("basalt_relief", CaveKit.texture("cave_basalt_normal"))
	mat.set_shader_parameter("wear", TextureLibrary.texture("terrain_noise"))
	mat.set_shader_parameter("seal", _map("inlay"))
	return mat


# Project the same scan in world space so adjacent castings don't all
# carry the same cracks. Keep the cavities and roughness in register.
static func _basalt() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("9793ab")
	mat.albedo_texture = CaveKit.texture("cave_basalt_albedo")
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3.ONE * 0.24
	mat.normal_enabled = true
	mat.normal_texture = CaveKit.texture("cave_basalt_normal")
	mat.normal_scale = 0.65
	mat.ao_enabled = true
	mat.ao_texture = CaveKit.texture("cave_basalt_orh")
	mat.roughness_texture = mat.ao_texture
	mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	mat.roughness = 0.78
	return mat


static func _materials() -> Dictionary:
	var gold := ShaderMaterial.new()
	gold.shader = GILT
	gold.set_shader_parameter("weather", TextureLibrary.texture("terrain_noise"))
	gold.set_shader_parameter("tool_marks", TextureLibrary.texture("granite_n"))
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color("966952")
	iron.albedo_texture = TextureLibrary.texture("granite")
	iron.uv1_scale = Vector3.ONE * 5.0
	iron.roughness = 0.46
	iron.metallic = 0.64
	var coals := StandardMaterial3D.new()
	coals.albedo_color = Color("75200c")
	coals.emission_enabled = true
	coals.emission = Color("ff580a")
	coals.emission_texture = TextureLibrary.texture("rock")
	coals.uv1_scale = Vector3.ONE * 2.5
	coals.emission_energy_multiplier = 5.0
	return {"Stone": _basalt(), "Gold": gold, "Coals": coals,
		"Bone": TextureLibrary.building_material("bone", Color("d8b58d")),
		"Socket": TextureLibrary.boulder_material(Color("170f1c")),
		"Window_Stone": TextureLibrary.building_material("stone", Color("544b60")),
		"Crag_Stone": TextureLibrary.boulder_material(Color("585265")),
		"Chain_Gold": iron}


static func _places(rows: Array, span_scale: float = 1.0) -> Array[Dictionary]:
	var instances: Array[Dictionary] = []
	for row: Array in rows:
		var basis := Basis(Vector3.UP, row[3]) * Basis.from_scale(Vector3(span_scale, 1.0, span_scale)) * float(row[4])
		var pose := Transform3D(basis, Vector3(row[0], row[1], row[2]))
		instances.append({"transform": pose})
	return instances


static func build(layout, seed_value: int, pace: Callable) -> Environment:
	var root := Node3D.new()
	root.name = "BlackSanctuary"
	layout.add_child(root)
	var span_groups := ["Arch", "Window", "Throne", "Chains", "Pyre", "Crag"]
	var placements := {}
	for group: String in layout.metadata.layout.placements:
		var s: float = layout.XZ_SCALE if group in span_groups else 1.0
		placements[group] = _places(layout.metadata.layout.placements[group], s)
	var mats := _materials()
	for master: MeshInstance3D in layout.model.find_children("*_*", "MeshInstance3D", true, false):
		var group := str(master.name).get_slice("_", 0)
		var finish := str(master.name).get_slice("_", 1)
		var paint: Material = mats.get(master.name, mats[finish])
		WorldScatter.cluster(root, master.name, master.mesh, paint, placements[group])
		if pace.is_valid(): await pace.call()
	layout.model.get_node("Skirt").material_override = mats.Window_Stone
	layout.model.get_node("Coping").material_override = mats.Gold
	var pane := QuadMesh.new()
	pane.size = Vector2(8.0, 16.0)
	for name: String in ["Throne", "Chains", "Pyre"]:
		var glass := StandardMaterial3D.new()
		glass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		glass.albedo_texture = _map(name.to_lower())
		glass.albedo_color = Color(1.55, 1.55, 1.55)
		WorldScatter.cluster(root, name, pane, glass, placements[name])
		if pace.is_valid(): await pace.call()
	await _fires(root, placements.Brazier, seed_value, pace)
	return _abyss(root)


static func _fires(root: Node3D, stands: Array[Dictionary], seed_value: int, pace: Callable) -> void:
	var fire := CampKit.Merged.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var embers := PackedVector3Array()
	for entry in stands:
		var pose: Transform3D = entry.transform
		fire.group = pose
		FireFx.flame_cards(fire, TextureLibrary.flame_material(), rng, 1.88, 1.72)
		var at := pose * (Vector3.UP * 1.9)
		embers.append(at)
		var light := OmniLight3D.new()
		light.light_color = Color("ff732b")
		light.light_energy = 3.2
		light.omni_range = 8.5 * pose.basis.x.length()
		light.position = at
		root.add_child(light)
		if pace.is_valid(): await pace.call()
	fire.commit(root, "BrazierFlames", false)
	Drift.scatter(root, embers, seed_value, true)
	WorldEnvironmentKit.budget_practicals(root)


static func _abyss(root: Node3D) -> Environment:
	var sea := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(560, 560)
	# Four-metre cells for broad swells; the finer flow stays in the shader.
	plane.subdivide_width = 110
	plane.subdivide_depth = 110
	var lava := ShaderMaterial.new()
	lava.shader = MAGMA
	lava.set_shader_parameter("flux", _map("magma"))
	lava.set_shader_parameter("eddies", TextureLibrary.texture("terrain_noise"))
	sea.extra_cull_margin = 0.5
	sea.name = "MagmaSea"
	sea.mesh = plane
	sea.material_override = lava
	sea.position.y = MAGMA_Y
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(sea)
	var key := DirectionalLight3D.new()
	key.basis = Basis.looking_at(Vector3(0.48, -0.8, -0.37), Vector3.UP)
	key.light_color = Color("ffdab9")
	key.light_energy = 1.05
	key.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	root.add_child(key)
	var sky := Sky.new()
	var paint := ShaderMaterial.new()
	paint.shader = SKY
	paint.set_shader_parameter("clouds", TextureLibrary.texture("terrain_noise"))
	sky.sky_material = paint
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	var air := Environment.new()
	air.background_mode = Environment.BG_SKY
	air.sky = sky
	air.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	air.ambient_light_color = Color("bcaed5")
	air.ambient_light_energy = 0.69
	air.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	air.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	air.glow_enabled = true
	air.glow_intensity = 0.48
	air.glow_hdr_threshold = 0.98
	air.fog_enabled = true
	air.fog_mode = Environment.FOG_MODE_DEPTH
	air.fog_depth_begin = 28
	air.fog_depth_end = 250
	air.fog_depth_curve = 1.78
	air.fog_light_color = Color("893437")
	air.fog_sky_affect = 0.0
	air.fog_density = 0.78
	return air
