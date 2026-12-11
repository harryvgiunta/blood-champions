class_name ArenaLayout
extends Node3D
## Blender-authored Forest ground and compact Cave variants. Physics, placement
## and navigation all read the exported surfaces, including solid tunnel shells.

const IDS := ["open_bowl", "ring", "twin_islands", "terraces", "crossroads"]
const DIR := "res://assets/world/arenas/"
const Navigation = preload("res://scripts/roguelite/arena_navigation.gd")
const CELL := 4.0
const CONTACT_LIFT := 0.12
const NAV_RADIUS := 1.5
static var _floors: Dictionary = {}
static var _walks: Dictionary = {}
static var _collisions: Dictionary = {}
static var _trees: Dictionary = {}
static var _forest_style: WorldStyle

var id := ""
var metadata: Dictionary = {}
var model: Node3D
var floor_bodies: Array[StaticBody3D] = []
var navigation: NavigationRegion3D
var environment: Environment
var walk_box := Rect2()
var _floor: SurfaceIndex
var _walk: SurfaceIndex
var _biome := "wilderness"


## XZ buckets of actual triangles, not an analytic approximation to the mesh.
## Shared per shape; no physics flush is needed before the opening crowd spawns.
class SurfaceIndex extends RefCounted:
	var faces := PackedVector3Array()
	var cells: Dictionary = {}
	var bounds := Rect2()
	var _started := false

	func add(a: Vector3, b: Vector3, c: Vector3) -> void:
		var pa := Vector2(a.x, a.z)
		var pb := Vector2(b.x, b.z)
		var pc := Vector2(c.x, c.z)
		if absf((pb - pa).cross(pc - pa)) < 0.00001:
			return
		var low := pa.min(pb).min(pc)
		var high := pa.max(pb).max(pc)
		var box := Rect2(low, high - low)
		bounds = bounds.merge(box) if _started else box
		_started = true
		var index := faces.size()
		faces.append(a)
		faces.append(b)
		faces.append(c)
		for z in range(floori(low.y / CELL), floori(high.y / CELL) + 1):
			for x in range(floori(low.x / CELL), floori(high.x / CELL) + 1):
				var key := Vector2i(x, z)
				if not cells.has(key): cells[key] = []
				cells[key].append(index)

	func height(at: Vector2) -> float:
		var key := Vector2i(floori(at.x / CELL), floori(at.y / CELL))
		var found := -INF
		for index: int in cells.get(key, []):
			var a := faces[index]
			var b := faces[index + 1]
			var c := faces[index + 2]
			var pa := Vector2(a.x, a.z)
			var ab := Vector2(b.x, b.z) - pa
			var ac := Vector2(c.x, c.z) - pa
			var ap := at - pa
			var area := ab.cross(ac)
			var u := ap.cross(ac) / area
			var v := ab.cross(ap) / area
			if u >= -0.0001 and v >= -0.0001 and u + v <= 1.0001:
				found = maxf(found, a.y + u * (b.y - a.y) + v * (c.y - a.y))
		return found if is_finite(found) else INF


static func vector(value: Array) -> Vector3:
	return Vector3(float(value[0]), float(value[1]), float(value[2]))


static func asset_id(biome: String, variation: int) -> String:
	var shape: String = IDS[posmod(variation, IDS.size())]
	return "cave_" + shape if biome == "caves" else shape


func build(biome: String, variation: int, seed_value: int, pace: Callable = Callable()) -> void:
	_biome = biome
	id = IDS[posmod(variation, IDS.size())]
	var resource_id := asset_id(biome, variation)
	metadata = JSON.parse_string(FileAccess.get_file_as_string(DIR + resource_id + ".json"))
	assert(int(metadata.get("schema", 0)) == 1, "Unsupported Blender arena metadata")
	var packed := load(DIR + resource_id + ".glb") as PackedScene
	assert(packed != null, "Missing Blender arena: " + resource_id)
	model = packed.instantiate() as Node3D
	model.name = "Model"
	add_child(model)
	if pace.is_valid(): await pace.call(true)
	var forest := biome == "wilderness"
	var area: String = ["rooted", "gallery", "workings", "ring", "ossuary"][posmod(variation, IDS.size())]
	var ground_mat: Material
	var wall_mat: Material
	if forest:
		if _forest_style == null:
			_forest_style = WorldStyle.night()
			_forest_style.id = "blender_forest_arenas"
			_forest_style.ground = _forest_style.ground.duplicate()
			_forest_style.ground["grass_tint"] = Color("b8d8cd")
			_forest_style.ground["litter_tint"] = Color("dec6aa")
			_forest_style.ground["dirt_tint"] = Color("e8d5b8")
			_forest_style.ground["normal_strength"] = 0.68
		ground_mat = await TextureLibrary.terrain_material_paced(_forest_style, pace)
		wall_mat = TextureLibrary.boulder_material(Color("98a58e"))
	else:
		ground_mat = CaveKit.rock_material(area, "floor")
		wall_mat = CaveKit.rock_material(area, "wall")
	var indexing := not _floors.has(resource_id)
	_floor = SurfaceIndex.new() if indexing else _floors[resource_id]
	for piece: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var label := str(piece.name)
		var roof := label.begins_with("Roof")
		var floor_piece := label.begins_with("Floor")
		piece.visible = not (forest and roof)
		piece.material_override = ground_mat if floor_piece else wall_mat
		if roof and not forest:
			piece.material_override = CaveKit.rock_material(area, "roof")
		var transform_at := global_transform.affine_inverse() * piece.global_transform
		if floor_piece and indexing:
			var vertices := piece.mesh.get_faces()
			for i in range(0, vertices.size(), 3):
				_floor.add(transform_at * vertices[i], transform_at * vertices[i + 1], transform_at * vertices[i + 2])
		if not (roof and forest):
			var body := StaticBody3D.new()
			body.name = label + "Collision"
			body.collision_layer = 1
			body.collision_mask = 0
			body.transform = transform_at
			var shape := CollisionShape3D.new()
			if not _collisions.has(piece.mesh):
				_collisions[piece.mesh] = piece.mesh.create_trimesh_shape()
			shape.shape = _collisions[piece.mesh]
			body.add_child(shape)
			add_child(body)
			if floor_piece: floor_bodies.append(body)
		if pace.is_valid(): await pace.call()
	if indexing: _floors[resource_id] = _floor
	walk_box = _floor.bounds
	var navmesh := load(DIR + resource_id + "_navigation.res") as NavigationMesh
	assert(navmesh != null and navmesh.get_polygon_count() > 0, "Bake arena navigation before play: " + resource_id)
	if not _walks.has(resource_id):
		var index := SurfaceIndex.new()
		var vertices := navmesh.get_vertices()
		for p in navmesh.get_polygon_count():
			var polygon := navmesh.get_polygon(p)
			for i in range(1, polygon.size() - 1):
				index.add(vertices[polygon[0]], vertices[polygon[i]], vertices[polygon[i + 1]])
		_walks[resource_id] = index
	_walk = _walks[resource_id]
	navigation = Navigation.new()
	navigation.name = "Navigation"
	navigation.navigation_mesh = navmesh
	add_child(navigation)
	if pace.is_valid(): await pace.call(true)
	if forest:
		await _dress_forest(seed_value, pace)
	else:
		await _dress_cave(area, seed_value, pace)


func marker(label: String) -> Vector3:
	return vector(metadata.markers[label])


func sample_height(at: Vector2) -> float:
	return _floor.height(at)


func ground(at: Vector2, margin: float = 0.0) -> bool:
	var height := sample_height(at)
	var navigable := _walk.height(at)
	if not is_finite(height) or not is_finite(navigable) or absf(navigable - height) > 0.6:
		return false
	# Recast already erodes by the enemy capsule; add the caller's extra margin.
	var extra := maxf(0.0, margin - NAV_RADIUS)
	if extra > 0.0:
		for i in 8:
			if not is_finite(_walk.height(at + Vector2.from_angle(i * TAU / 8.0) * extra)):
				return false
	return true


func foot(at: Vector2, radius: float = 0.0) -> Vector3:
	var height := sample_height(at)
	if not is_finite(height): return Vector3.INF
	# A capsule posted on a slope needs its entire footprint above the uphill
	# facet, not just a centre ray. This is used before physics registration.
	if radius > 0.0:
		for i in 8:
			var edge := sample_height(at + Vector2.from_angle(i * TAU / 8.0) * radius)
			if not is_finite(edge): return Vector3.INF
			height = maxf(height, edge)
	return to_global(Vector3(at.x, height + CONTACT_LIFT, at.y))


func _dress_forest(seed_value: int, pace: Callable) -> void:
	var dressing := Node3D.new()
	dressing.name = "ForestDressing"
	add_child(dressing)
	var style := WorldStyle.night()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ id.hash()
	var points: Array = metadata.dressing_points
	for species_id: String in ["ironoak", "briar_pine", "hollow_snag"]:
		var species := style.species_by_id(species_id)
		if not _trees.has(species_id):
			var variants: Array[Dictionary] = []
			await TreeKit.fill_variants(variants, species, 48017 + species_id.hash(), 1, pace)
			_trees[species_id] = variants[0]
		var variant: Dictionary = _trees[species_id]
		var trunks: Array[Dictionary] = []
		var leaves: Array[Dictionary] = []
		var phase := ["ironoak", "briar_pine", "hollow_snag"].find(species_id)
		for i in range(phase, points.size(), 3):
			var at := vector(points[i])
			var scale_at := rng.randf_range(0.85, 1.35)
			var transform_at := Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)).scaled(Vector3.ONE * scale_at), at)
			trunks.append({"transform": transform_at, "color": Color("a5af99")})
			leaves.append({"transform": transform_at, "color": Color("9caf82")})
		WorldScatter.cluster(dressing, "Trunks_" + species_id, variant.trunk, TextureLibrary.bark_material(variant.bark), trunks)
		if variant.leaves != null:
			WorldScatter.cluster(dressing, "Leaves_" + species_id, variant.leaves,
				TextureLibrary.foliage_material_tuned(variant.leaves_texture, variant.wind), leaves)
		if pace.is_valid(): await pace.call()
	var cover := WorldStyle.new()
	cover.id = "blender_arena_cover"
	cover.grass = style.grass.duplicate()
	cover.grass["count"] = 650
	cover.grass["radius"] = walk_box.size.length() * 0.5
	cover.grass["range"] = 75.0
	cover.grass["height_range"] = Vector2(global_position.y - 10, global_position.y + 15)
	cover.grass["max_slope"] = 35.0
	cover.grass["scale"] = Vector2(0.35, 0.7)
	cover.grass["tints"] = [Color("bbc6a3"), Color("98b7a9"), Color("d9cc95")]
	cover.ground_cover = {}
	var fern: Dictionary = style.ground_cover.get("ferns", {}).duplicate()
	fern.merge({"count": 85, "radius": cover.grass.radius, "range": 75.0,
		"height_range": cover.grass.height_range, "max_slope": 35.0}, true)
	cover.ground_cover["ferns"] = fern
	var centre := global_position
	var grounded := func(p: Vector2) -> Vector3:
		var local := p - Vector2(centre.x, centre.z)
		var height := sample_height(local)
		return Vector3(p.x, centre.y + height, p.y)
	var excluded := func(p: Vector2) -> bool:
		return not ground(p - Vector2(centre.x, centre.z), 1.5)
	await GrassField.build_paced(dressing, cover, grounded, excluded, seed_value + 977, Callable(), pace)


func _dress_cave(area: String, seed_value: int, pace: Callable) -> void:
	var dressing := Node3D.new()
	dressing.name = "CaveDressing"
	add_child(dressing)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ id.hash()
	var points: Array = metadata.dressing_points
	for piece: String in ["StalagmiteTall", "BoulderA", "Column"]:
		var instances: Array[Dictionary] = []
		var phase := ["StalagmiteTall", "BoulderA", "Column"].find(piece)
		for i in range(phase, points.size(), 3):
			var scale_at := rng.randf_range(1.1, 1.9)
			instances.append({"transform": Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU))
				.scaled(Vector3.ONE * scale_at), vector(points[i]))})
		WorldScatter.cluster(dressing, "Formations_" + piece, CaveKit.formation(piece), CaveKit.formation_material(area), instances)
		if pace.is_valid(): await pace.call()
	var fungi: Array[Dictionary] = []
	for i in range(0, points.size(), 4):
		var at := vector(points[i])
		fungi.append({"transform": Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)).scaled(Vector3.ONE * 0.9), at)})
	WorldScatter.cluster(dressing, "Fungi", CaveKit.flora("CapCluster"), CaveKit.flora_material(Color("62cdd7"), 1.4), fungi)
	var probes: Array = metadata.navigation_test_points
	for i in mini(6, probes.size()):
		var at := vector(probes[int(i * probes.size() / mini(6, probes.size()))])
		var lamp := OmniLight3D.new()
		lamp.name = "CavernLight%d" % i
		lamp.position = at + Vector3.UP * 6.5
		lamp.light_color = Color("88b5d1") if i % 2 == 0 else Color("d6b58e")
		lamp.light_energy = 3.2
		lamp.omni_range = 23.0
		lamp.shadow_enabled = false
		dressing.add_child(lamp)
	var look: Dictionary = CaveKit.AREAS[area]
	environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = look.fog
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = look.ambient
	environment.ambient_light_energy = 1.0
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	environment.fog_enabled = true
	environment.fog_light_color = look.fog
	environment.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	environment.fog_density = 0.009
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = 1.12
	environment.glow_enabled = true
	environment.glow_intensity = 0.35
	environment.glow_bloom = 0.0
	environment.glow_hdr_threshold = 0.95
