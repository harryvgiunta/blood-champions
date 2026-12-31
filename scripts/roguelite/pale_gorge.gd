extends RefCounted
## The Pale Gorge (Shattered Glacier) biome arena assembly, sheer-ice lane
## evaluation, destructible monolith descriptors, and faction post placement.

const Drift := preload("res://scripts/roguelite/arena_drift.gd")
const ID := "pale_gorge"
const DIR := "res://assets/world/pale_gorge/"
const SKY_PATH := "res://assets/world/skies/pale_gorge.png"

const FLOOR_SHADER := preload("res://scripts/world/shaders/glacier_floor.gdshader")
const ICE_SHADER := preload("res://scripts/world/shaders/glacier_ice.gdshader")
const CHASM_SHADER := preload("res://scripts/world/shaders/glacier_chasm.gdshader")

const CHASM_MIST_Y := -26.0
## Matches `sun_direction` metadata embedded in assets/world/skies/pale_gorge.png.
const SUN_TOWARD := Vector3(0.436810, 0.669131, -0.601217)
const MAX_ICE_PATCHES := 8

const GLACIER_RAM := {"kind": "gorge", "species": "glacier_ram", "cost": 5.5}
const FROST_VALKYRIE := {"kind": "flying", "species": "frost_valkyrie", "cost": 3.0}
const SHARD_HOUND := {"kind": "gorge", "species": "shard_hound", "cost": 1.6, "can_elite": false}


static func solid(label: String) -> bool:
	return label.begins_with("Floor") or label.begins_with("Boundary") or label.begins_with("Cover")


static func _map(key: String) -> Texture2D:
	return load(DIR + key + ".png") as Texture2D


static func _layout_of(target):
	if target == null:
		return null
	if target is ArenaLayout:
		return target
	if "arena_layout" in target:
		return target.arena_layout
	return null


static func _to_world(stage, lay, local_pos: Vector3) -> Vector3:
	if lay != null and lay.is_inside_tree():
		return lay.to_global(local_pos)
	if stage != null and stage is Node3D and stage.is_inside_tree():
		return stage.to_global(local_pos)
	return local_pos


static func _to_local_xz(stage, lay, world_pos: Vector3) -> Vector2:
	var local: Vector3
	if lay != null and lay.is_inside_tree():
		local = lay.to_local(world_pos)
	elif stage != null and stage is Node3D and stage.is_inside_tree():
		local = stage.to_local(world_pos)
	else:
		local = world_pos
	return Vector2(local.x, local.z)


static func pavement(layout = null) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = FLOOR_SHADER
	mat.set_shader_parameter("snow_albedo", _map("snow_ice_albedo"))
	mat.set_shader_parameter("snow_normal", _map("snow_ice_normal"))
	mat.set_shader_parameter("snow_orm", _map("snow_ice_orm"))
	mat.set_shader_parameter("ice_scratches", _map("ice_scratches"))

	var rects := PackedVector4Array()
	var angles := PackedFloat32Array()
	rects.resize(MAX_ICE_PATCHES)
	angles.resize(MAX_ICE_PATCHES)
	for i in MAX_ICE_PATCHES:
		rects[i] = Vector4.ZERO
		angles[i] = 0.0

	var count := 0
	var lay = _layout_of(layout)
	if lay != null:
		var patches := ice_patches_world(lay)
		count = mini(patches.size(), MAX_ICE_PATCHES)
		for i in count:
			var p: Dictionary = patches[i]
			rects[i] = Vector4(float(p.x), float(p.z), float(p.rx), float(p.rz))
			angles[i] = float(p.angle)

	mat.set_shader_parameter("patch_count", count)
	mat.set_shader_parameter("patch_rect", rects)
	mat.set_shader_parameter("patch_angle", angles)
	return mat


static func _ice_material(stem: String = "glacier_wall", uv_scale: float = 0.28,
		snow_cap: float = 0.78) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = ICE_SHADER
	mat.set_shader_parameter("albedo_tex", _map(stem + "_albedo"))
	mat.set_shader_parameter("normal_tex", _map(stem + "_normal"))
	mat.set_shader_parameter("orm_tex", _map(stem + "_orm"))
	mat.set_shader_parameter("crack_tex", _map("ice_scratches"))
	mat.set_shader_parameter("uv_scale", uv_scale)
	mat.set_shader_parameter("snow_cap_strength", snow_cap)
	mat.set_shader_parameter("damage_ratio", 0.0)
	return mat


## Convenience material builder for runtime GlacierMonolith destructible cover instances.
static func monolith_material() -> ShaderMaterial:
	return _ice_material("monolith", 0.42, 0.45)


static func _chasm_rock_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("dce7f2")
	mat.albedo_texture = _map("chasm_rock_albedo")
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3.ONE * 0.16
	mat.normal_enabled = true
	mat.normal_texture = _map("chasm_rock_normal")
	mat.normal_scale = 0.85
	var orm := _map("chasm_rock_orm")
	mat.ao_enabled = true
	mat.ao_texture = orm
	mat.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	mat.ao_light_affect = 0.55
	mat.roughness_texture = orm
	mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	mat.roughness = 0.88
	mat.metallic_texture = orm
	mat.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	mat.metallic = 0.15
	return mat


static func _coping_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("f2f8fd")
	mat.albedo_texture = _map("snow_ice_albedo")
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3.ONE * 0.28
	mat.normal_enabled = true
	mat.normal_texture = _map("snow_ice_normal")
	mat.normal_scale = 0.55
	var orm := _map("snow_ice_orm")
	mat.ao_enabled = true
	mat.ao_texture = orm
	mat.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	mat.roughness_texture = orm
	mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	mat.roughness = 0.72
	return mat


static func _materials() -> Dictionary:
	var ice_wall := _ice_material("glacier_wall", 0.26, 0.76)
	var ice_spire := _ice_material("glacier_wall", 0.30, 0.68)
	var ice_arch := _ice_material("glacier_wall", 0.24, 0.82)
	var ice_fang := _ice_material("glacier_wall", 0.18, 0.74)
	return {
		"Ice": ice_wall,
		"CliffIce": ice_wall,
		"Spire_Ice": ice_spire,
		"IceArch_Ice": ice_arch,
		"ChasmFang_Ice": ice_fang,
		"Rock": _chasm_rock_material(),
		"Coping": _coping_material(),
	}


static func _places(rows: Array, span_scale: float = 1.0) -> Array[Dictionary]:
	var instances: Array[Dictionary] = []
	for row: Array in rows:
		var basis := Basis(Vector3.UP, float(row[3])) * Basis.from_scale(Vector3(span_scale, 1.0, span_scale)) * float(row[4])
		var pose := Transform3D(basis, Vector3(float(row[0]), float(row[1]), float(row[2])))
		instances.append({"transform": pose})
	return instances


static func build(layout, seed_value: int, pace: Callable) -> Environment:
	var root := Node3D.new()
	root.name = "PaleGorge"
	layout.add_child(root)

	# Bind floor shader with exact scaled sheer-ice patch ellipses so visuals match physics.
	var floor_mat := pavement(layout)
	for piece: MeshInstance3D in layout.model.find_children("Floor*", "MeshInstance3D", true, false):
		piece.material_override = floor_mat

	# Build instanced placement sets for all static architectural castings.
	var span_groups := ["IceArch", "Spire", "ChasmFang"]
	var placements := {}
	var raw_placements: Dictionary = layout.metadata.layout.get("placements", {})
	for group: String in raw_placements:
		var s: float = layout.XZ_SCALE if group in span_groups else 1.0
		placements[group] = _places(raw_placements[group], s)

	var mats := _materials()
	for master: MeshInstance3D in layout.model.find_children("*_*", "MeshInstance3D", true, false):
		var label := str(master.name)
		# Monolith_Ice is reserved as a hero mesh for runtime GlacierMonolith destructibles.
		if label == "Monolith_Ice":
			continue
		var group := label.get_slice("_", 0)
		if not placements.has(group):
			continue
		var finish := label.get_slice("_", 1)
		var paint: Material = mats.get(label, mats.get(finish, mats.Ice))
		WorldScatter.cluster(root, label, master.mesh, paint, placements[group])
		if pace.is_valid(): await pace.call()

	var skirt := layout.model.find_child("IceCliffSkirt", true, false) as MeshInstance3D
	if skirt != null:
		skirt.material_override = mats.CliffIce
	var coping := layout.model.find_child("IceCoping", true, false) as MeshInstance3D
	if coping != null:
		coping.material_override = mats.Coping

	_chasm_mist(root)
	_diamond_dust(root, layout, seed_value)
	return _alpine_atmosphere(root)


static func _chasm_mist(root: Node3D) -> void:
	var sea := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(280.0, 280.0)
	plane.subdivide_width = 64
	plane.subdivide_depth = 64
	var mist := ShaderMaterial.new()
	mist.shader = CHASM_SHADER
	mist.set_shader_parameter("mist_noise", TextureLibrary.texture("terrain_noise"))
	mist.set_shader_parameter("detail_tex", _map("ice_scratches"))
	sea.name = "ChasmMist"
	sea.mesh = plane
	sea.material_override = mist
	sea.position.y = CHASM_MIST_Y
	sea.extra_cull_margin = 2.0
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(sea)


static func _diamond_dust(root: Node3D, layout, seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ 0x71ce
	var origins := PackedVector3Array()
	var nav_pts: Array = layout.metadata.get("navigation_test_points", [])
	var s: float = layout.XZ_SCALE
	for i in nav_pts.size():
		if i % 2 == 0:
			var pt: Array = nav_pts[i]
			origins.append(Vector3(float(pt[0]) * s, rng.randf_range(0.6, 2.8), float(pt[2]) * s))
	# Add subtle chasm updraft origins over the twin voids so diamond dust glitters in the air.
	for side in [-1.0, 1.0]:
		for z_off in [-6.0, 0.0, 6.0]:
			origins.append(Vector3(side * 22.0 * s, rng.randf_range(-1.5, 2.0), z_off * s))
	if origins.is_empty():
		origins.append(Vector3(0.0, 1.5, 0.0))
	Drift.scatter(root, origins, seed_value, true)
	var dust := root.get_node_or_null("CressetEmbers") as MultiMeshInstance3D
	if dust != null and dust.multimesh != null:
		dust.name = "DiamondDust"
		var quad := dust.multimesh.mesh as QuadMesh
		if quad != null:
			quad.size = Vector2(0.055, 0.055)
		for idx in dust.multimesh.instance_count:
			var prev := dust.multimesh.get_instance_color(idx)
			var glint := Color("c8eeff").lerp(Color("ffffff"), rng.randf())
			glint.a = prev.a
			dust.multimesh.set_instance_color(idx, glint)


static func _alpine_atmosphere(root: Node3D) -> Environment:
	var sun := DirectionalLight3D.new()
	sun.name = "AlpineSun"
	sun.basis = Basis.looking_at(-SUN_TOWARD.normalized(), Vector3.UP)
	sun.light_color = Color("fffaf0")
	sun.light_energy = 1.45
	sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	root.add_child(sun)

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
	air.ambient_light_color = Color("8cb7db")
	air.ambient_light_energy = 0.62
	air.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	air.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	air.tonemap_exposure = 0.88
	air.glow_enabled = true
	air.glow_intensity = 0.34
	air.glow_hdr_threshold = 1.08
	air.fog_enabled = true
	air.fog_mode = Environment.FOG_MODE_DEPTH
	air.fog_depth_begin = 48.0
	air.fog_depth_end = 220.0
	air.fog_depth_curve = 1.32
	air.fog_light_color = Color("cde7f7")
	air.fog_sky_affect = 0.0
	air.fog_density = 0.62
	return air


## Returns stage-local and world sheer-ice ellipse descriptors scaled by XZ_SCALE.
static func ice_patches_world(stage) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var lay = _layout_of(stage)
	if lay == null:
		return out
	var raw: Array = lay.metadata.get("layout", {}).get("ice_patches", [])
	var s: float = lay.XZ_SCALE
	for entry in raw:
		if not (entry is Dictionary):
			continue
		var cx := float(entry.get("x", 0.0)) * s
		var cz := float(entry.get("z", 0.0)) * s
		var rx := float(entry.get("rx", 1.0)) * s
		var rz := float(entry.get("rz", 1.0)) * s
		var ang := float(entry.get("angle", 0.0))
		out.append({
			"center": _to_world(stage, lay, Vector3(cx, 0.0, cz)),
			"local": Vector2(cx, cz),
			"x": cx,
			"z": cz,
			"rx": rx,
			"rz": rz,
			"angle": ang,
		})
	return out


## Pure deterministic 0.0..1.0 sheer-ice slipperiness check matching glacier_floor.gdshader.
static func sheer_ice_factor(stage, world_pos: Vector3) -> float:
	var lay = _layout_of(stage)
	if lay == null:
		return 0.0
	var pt := _to_local_xz(stage, lay, world_pos)
	var raw: Array = lay.metadata.get("layout", {}).get("ice_patches", [])
	var s: float = lay.XZ_SCALE
	var best := 0.0
	for entry in raw:
		if not (entry is Dictionary):
			continue
		var cx := float(entry.get("x", 0.0)) * s
		var cz := float(entry.get("z", 0.0)) * s
		var rx := maxf(float(entry.get("rx", 1.0)) * s, 0.001)
		var rz := maxf(float(entry.get("rz", 1.0)) * s, 0.001)
		var ang := float(entry.get("angle", 0.0))
		var dx := pt.x - cx
		var dz := pt.y - cz
		var ca := cos(ang)
		var sa := sin(ang)
		var lx := dx * ca + dz * sa
		var lz := -dx * sa + dz * ca
		var r := Vector2(lx / rx, lz / rz).length()
		if r < 1.0:
			best = maxf(best, 1.0 - smoothstep(0.76, 1.0, r))
	return best


## Returns world-space {pos, yaw, scale} entries for the 12 Destructible Frozen Monoliths.
static func monolith_specs(stage) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var lay = _layout_of(stage)
	if lay == null:
		return out
	var raw: Array = lay.metadata.get("layout", {}).get("monoliths", [])
	var s: float = lay.XZ_SCALE
	for row in raw:
		if not (row is Array) or row.size() < 5:
			continue
		var lx := float(row[0]) * s
		var lz := float(row[2]) * s
		var ground_y: float = lay.sample_height(Vector2(lx, lz))
		if not is_finite(ground_y):
			ground_y = float(row[1])
		out.append({
			"pos": _to_world(stage, lay, Vector3(lx, ground_y, lz)),
			"yaw": float(row[3]),
			"scale": float(row[4]),
		})
	return out


## Extracts the reusable Monolith_Ice hero mesh from layout.model for GlacierMonolith actors.
static func monolith_mesh(layout) -> Mesh:
	var lay = _layout_of(layout)
	if lay == null or lay.model == null:
		return null
	var node := lay.model.find_child("Monolith_Ice", true, false) as MeshInstance3D
	return node.mesh if node != null else null


static func _clear(foot: Vector3, held: Array[Vector3], gap: float) -> bool:
	var gap_sq := gap * gap
	for point in held:
		if point.distance_squared_to(foot) < gap_sq:
			return false
	return true


## Places Glacier-Rams along wide charge lanes (stations 0..3), Frost-Valkyries on
## flank overlook ice shelves (stations 4..5 + flank ledges), and Shard-Hound packs
## across open shelves via spread_points().
static func posts(ground, rng: RandomNumberGenerator, rolls: Array[Dictionary],
		skip: Array[Vector3], margin: float, keep_off: float) -> Array[Vector3]:
	var stations: Array = ground.arena_layout.metadata.layout.get("stations", [])
	var s: float = ground.arena_layout.XZ_SCALE

	# Wide charge-lane anchors (first 4 stations) for Glacier-Rams.
	var ram_anchors: Array[Vector2] = []
	for i in mini(4, stations.size()):
		ram_anchors.append(Vector2(float(stations[i][0]), float(stations[i][2])))

	# Flank overlook shelf anchors (stations 4..5 + secondary overlook flanks) for Frost-Valkyries.
	var valkyrie_anchors: Array[Vector2] = []
	for i in range(4, stations.size()):
		valkyrie_anchors.append(Vector2(float(stations[i][0]), float(stations[i][2])))
	for flank: Vector2 in [
		Vector2(-33.0, -9.5), Vector2(33.0, -9.5),
		Vector2(-33.0, 9.5), Vector2(33.0, 9.5),
	]:
		valkyrie_anchors.append(flank * s)

	var reserved: Array[Vector3] = skip.duplicate()
	var positions: Array[Vector3] = []
	var free: Array[int] = []
	var ram_idx := 0
	var valk_idx := 0
	var boss_idx := 0

	for i in rolls.size():
		var spec := rolls[i]
		var species := str(spec.get("species", ""))
		var at := Vector3.INF

		if bool(spec.get("boss", false)) or species == "glacier_sovereign":
			var center_pt: Vector3 = ground.reward_point(0, 1, 0.0) if boss_idx == 0 \
				else ground.reward_point(boss_idx, 4, 4.5)
			if center_pt.is_finite():
				at = center_pt
				boss_idx += 1
		elif species == GLACIER_RAM.species:
			while ram_idx < ram_anchors.size():
				var anchor := ram_anchors[ram_idx]
				ram_idx += 1
				if not ground.crowd_ground(anchor, minf(margin, 2.0)):
					continue
				var foot: Vector3 = ground.mob_foot(anchor)
				if foot.is_finite() and _clear(foot, reserved, minf(keep_off, 5.5)):
					at = foot
					break
		elif species == FROST_VALKYRIE.species:
			while valk_idx < valkyrie_anchors.size():
				var anchor := valkyrie_anchors[valk_idx]
				valk_idx += 1
				if not ground.crowd_ground(anchor, minf(margin, 2.0)):
					continue
				var foot: Vector3 = ground.mob_foot(anchor)
				if foot.is_finite() and _clear(foot, reserved, minf(keep_off, 5.0)):
					at = foot
					break

		positions.append(at)
		if at.is_finite():
			reserved.append(at)
		else:
			free.append(i)

	var other: Array[Vector3] = ground.spread_points(rng, free.size(), reserved, margin, keep_off)
	for i in other.size():
		positions[free[i]] = other[i]
	if other.size() < free.size():
		positions.resize(free[other.size()])
	return positions
