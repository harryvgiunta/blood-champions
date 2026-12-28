extends RefCounted
## The Briarwood. One growing season per layout, a new planting on every visit.
## Only the terrain survey and the five species templates survive a teardown.

const Shade := preload("res://scripts/world/ground_shade.gd")
const Drift := preload("res://scripts/roguelite/arena_drift.gd")
const Oak := preload("res://scripts/world/briar_landmarks.gd")
const SPECIES := ["ironoak", "briar_pine", "silver_birch", "amber_rowan", "hollow_snag"]
# Cumulative weights: oak clearing, dark pines, riverside birches, copper
# terraces, old mixed wood. Deliberately few snags in the living canopy.
const GROVES := {
	"open_bowl": [42, 65, 83, 96], "ring": [17, 74, 84, 91],
	"twin_islands": [15, 36, 81, 95], "terraces": [18, 31, 51, 95],
	"crossroads": [27, 51, 70, 87],
}
static var _fields := {}
static var _trees := {}
static var _shrubs: Array[Dictionary] = []


## Sample actual triangle area instead of rejecting most of a bounding disc
## (and doing four additional height queries per tuft). Vertical risers aren't
## floor; every exported floor face already satisfies the walking slope limit.
class Field:
	var faces: PackedVector3Array
	var cumulative := PackedFloat64Array()
	var area := 0.0
	var origin: Vector2
	var span: Vector2
	var paths: Image
	var paint: ImageTexture
	const RES := 192

	func survey(layout, triangles: PackedVector3Array, pace: Callable) -> void:
		faces = triangles
		for i in range(0, faces.size(), 3):
			if i % 768 == 0 and pace.is_valid(): await pace.call()
			area += absf((faces[i + 1] - faces[i]).cross(faces[i + 2] - faces[i]).y) * 0.5
			cumulative.append(area)
		var box: Rect2 = layout.walk_box.grow(1.0)
		origin = box.position
		span = box.size
		paths = Image.create(RES, RES, false, Image.FORMAT_RG8)
		var entry := _post(layout, "Entry")
		var reward := _post(layout, "Reward")
		var gate := _post(layout, "Gate1")
		# Worn paths lead somewhere. In particular don't paint a fake path
		# down a terrace riser or direct the player into the central spire.
		var s: float = layout.XZ_SCALE
		var routes := []
		match layout.id:
			"open_bowl":
				routes = [[entry, Vector2(-2, 13) * s, reward, Vector2(2, -12) * s, gate]]
			"ring":
				for side in [-1, 1]:
					routes.append([entry, Vector2(side * 13, 19) * s, Vector2(side * 21, 6) * s,
						Vector2(side * 21, -9) * s, Vector2(side * 13, -19) * s, gate])
			"twin_islands":
				routes = [[entry, Vector2(-20, 0) * s, reward, gate],
					[entry, Vector2(-13, 17) * s, Vector2(13, 17) * s, Vector2(20, 12) * s, reward],
					[Vector2(-20, 0) * s, Vector2(-20, -13) * s, Vector2(-12, -17) * s, gate]]
			"terraces":
				for side in [-1, 1]:
					routes.append([entry, Vector2(0, 20) * s, Vector2(side * 12, 14) * s,
						Vector2(side * 19, 7) * s, Vector2(side * 19, 0) * s, reward])
					routes.append([Vector2(side * 19, 0) * s, Vector2(side * 18, -7) * s,
						Vector2(side * 11, -16) * s, Vector2(0, -20) * s, gate])
			"crossroads":
				routes = [[entry, Vector2(1, 11) * s, reward, Vector2(-1, -11) * s, gate],
					[Vector2(-29, 0) * s, reward, Vector2(14, 1) * s, Vector2(29, -1) * s]]
		routes.append([_post(layout, "Gate0"), gate, _post(layout, "Gate2")])
		for route: Array in routes:
			for i in range(1, route.size()):
				var a: Vector2 = route[i - 1]
				var b: Vector2 = route[i]
				var steps := ceili(a.distance_to(b))
				for j in steps:
					var p := a.lerp(b, float(j) / steps)
					_daub(p, 2.8 + 0.48 * sin(p.dot(Vector2(0.41, 0.33))), 0.90)
				if pace.is_valid(): await pace.call()
		_daub(reward, 9.0, 1.0)
		_daub(entry, 5.2, 0.97)
		for slot in 3: _daub(_post(layout, "Gate%d" % slot), 4.8, 1.0)
		paths.generate_mipmaps()
		paint = ImageTexture.create_from_image(paths)

	func _post(layout, label: String) -> Vector2:
		var at: Vector3 = layout.marker(label)
		return Vector2(at.x, at.z)

	func _pixel(p: Vector2) -> Vector2:
		return (p - origin) / span * RES

	func _daub(p: Vector2, radius: float, pressure: float) -> void:
		var centre := _pixel(p) - Vector2.ONE * 0.5
		var reach := Vector2.ONE * RES * radius / span
		var lo := Vector2i((centre - reach).ceil()).max(Vector2i.ZERO)
		var hi := Vector2i((centre + reach).floor()).min(Vector2i.ONE * (RES - 1))
		for y in range(lo.y, hi.y + 1):
			for x in range(lo.x, hi.x + 1):
				var d := ((Vector2(x, y) - centre) / reach).length_squared()
				var wear := pressure * (1.0 - smoothstep(0.06, 1.0, d))
				if wear > paths.get_pixel(x, y).r:
					paths.set_pixel(x, y, Color(wear, wear * 0.26, 0.0))

	func sample(rng: RandomNumberGenerator, lift: Vector3) -> Vector3:
		var start := cumulative.bsearch(rng.randf() * area) * 3
		var a := faces[start]
		var edge := faces[start + 1].lerp(faces[start + 2], rng.randf())
		return lift + a.lerp(edge, sqrt(rng.randf())) - Vector3.UP * 0.025

	func trodden(point: Vector2, offset: Vector2, phase: float) -> bool:
		var p := point - offset
		var wear := paths.get_pixelv(Vector2i(_pixel(p))).r
		var patch := sin(0.57 * p.x + phase) * cos(0.42 * p.y) + 0.45 * sin(p.x - p.y * 1.7)
		return wear > 0.42 + 0.12 * patch or patch < -0.86


static func build(layout, faces: PackedVector3Array, ground: ShaderMaterial, seed_value: int, pace: Callable) -> void:
	var stand := Node3D.new()
	stand.name = "ForestDressing"
	layout.add_child(stand)
	if not _fields.has(layout.id):
		var survey := Field.new()
		await survey.survey(layout, faces, pace)
		_fields[layout.id] = survey
	var field: Field = _fields[layout.id]
	var centre := stand.global_position
	var offset := Vector2(centre.x, centre.z)
	ground.set_shader_parameter("ground_map", field.paint)
	ground.set_shader_parameter("ground_map_origin", field.origin + offset)
	ground.set_shader_parameter("ground_map_size", field.span)
	ground.set_shader_parameter("vertex_wear", 0.56)
	var shade := Shade.new("wilderness", maxf(field.span.x, field.span.y) * 0.5)
	var style := WorldStyle.frontier()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ layout.id.hash()
	await _grove(layout, stand, style, shade, rng, pace)
	if layout.id == "open_bowl":
		await Oak.plant(stand, seed_value, pace, layout.XZ_SCALE)
	var mask := shade.bind(ground, centre)
	var light_region: Vector3 = ground.get_shader_parameter("ground_light_region")
	var height_range := Vector2(centre.y - 8.0, centre.y + 8.0)
	style.grass.merge({"count": mini(11500, roundi(field.area * 0.96)), "clump_variants": 1,
		"scale": Vector2(0.72, 1.35), "density_falloff": Vector2.ONE}, true)
	style.ground_cover.ferns.merge({"count": mini(900, roundi(field.area * 0.065)), "scale": Vector2(0.68, 1.32)}, true)
	style.ground_cover.flowers["count"] = mini(800, roundi(field.area * (0.064 if layout.id == "open_bowl" else 0.032)))
	for cfg: Dictionary in [style.grass, style.ground_cover.ferns, style.ground_cover.flowers]:
		cfg.merge({"range": 135.0, "height_range": height_range, "max_slope": 90.0, "chunk_size": 28.0}, true)
	var exclude := field.trodden.bind(offset, rng.randf_range(0.0, TAU))
	await GrassField.build_paced(stand, style, Callable(), exclude, seed_value ^ 977, field.sample.bind(centre), pace)
	for child in stand.get_children():
		if not child is MultiMeshInstance3D: continue
		var mat := child.material_override as ShaderMaterial
		if mat == null: continue
		if mat.shader == TextureLibrary.GRASS_SHADER:
			mat.set_shader_parameter("ground_light", mask)
			mat.set_shader_parameter("ground_light_region", light_region)
		if mat.shader == TextureLibrary.GRASS_SHADER or mat.shader == TextureLibrary.FOLIAGE_SHADER:
			child.extra_cull_margin = 0.8


static func _grove(layout, stand: Node3D, style: WorldStyle, shade: Shade,
		rng: RandomNumberGenerator, pace: Callable) -> void:
	var trunks := {}
	var leaves := {}
	for species: String in SPECIES:
		if not _trees.has(species):
			var variants: Array[Dictionary] = []
			await TreeKit.fill_variants(variants, style.species_by_id(species), 48017 + species.hash(), 1, pace)
			_trees[species] = variants[0]
		trunks[species] = [] as Array[Dictionary]
		leaves[species] = [] as Array[Dictionary]
	if _shrubs.is_empty(): _shrubs = BushKit.build_variants("leaves_birch", 12445)
	var bushes: Array[Dictionary] = []
	var fall := PackedVector3Array()
	var sites: Array = layout.metadata.dressing_points
	for i in sites.size():
		if i % 8 == 0 and pace.is_valid(): await pace.call()
		var ledge: Vector3 = layout.vector(sites[i])
		var foot: Vector3 = layout.vector(layout.metadata.boundary_points[i])
		var out := Vector3(ledge.x - foot.x, 0, ledge.z - foot.z).normalized()
		var along := out.cross(Vector3.UP)
		shade.column(foot, ledge.y - foot.y, 2.2)
		# Three staggered depths, rooted *inside* the physical bank to fill the wider rim.
		for layer in 3:
			var at := foot + out * (0.65 + 1.35 * layer) + along * rng.randf_range(-2.6, 2.6)
			at.y += rng.randf_range(1.6, 2.9) + float(layer) * 0.9
			_plant(layout.id, at, rng.randf_range(0.92, 1.68), trunks, leaves, shade, rng)
		for j in 5:
			var at := foot - out * rng.randf_range(0.36, 1.65) + along * rng.randf_range(-3.6, 3.6)
			_scrub(layout, at, bushes, rng)
		if i % 3 == 0: fall.append(foot - out * 3.5 + Vector3.UP * 7.0)
	# Root live trunks in the boulder pockets. Their footprints are inside
	# existing cover, not new obstacles placed across a baked route.
	var solid := StaticBody3D.new()
	solid.name = "RootedTimber"
	solid.collision_mask = 0
	stand.add_child(solid)
	for rock: MeshInstance3D in layout.model.find_children("Cover*", "MeshInstance3D", true, false):
		var box: AABB = (stand.global_transform.affine_inverse() * rock.global_transform) * rock.get_aabb()
		if maxf(box.size.x, box.size.z) > 8.0 * layout.XZ_SCALE: continue
		var at := box.get_center()
		shade.column(at, box.size.y, box.size.x * 0.5)
		# The split crown supports the flare; the lower stone stays exposed.
		# Small chunks and the needle-like monoliths only support scrub.
		if box.size.y >= 2.8 and box.size.y < 5.0:
			at.y = box.position.y + box.size.y * 0.58
			var scale_at := rng.randf_range(0.97, 1.25)
			var tree := _plant(layout.id, at, scale_at, trunks, leaves, shade, rng, true)
			TreeKit.add_trunk_solids(solid, at, tree, scale_at)
			fall.append(at + Vector3.UP * 7.1)
		for j in 8:
			var angle := rng.randf_range(0.0, TAU)
			_scrub(layout, at + Vector3(cos(angle), 0, sin(angle)) * box.size.x * 0.5, bushes, rng)
		if pace.is_valid(): await pace.call()
	for species: String in SPECIES:
		var v: Dictionary = _trees[species]
		WorldScatter.cluster(stand, "Trunks_" + species, v.trunk, TextureLibrary.bark_material(v.bark), trunks[species])
		if v.leaves != null:
			WorldScatter.cluster(stand, "Leaves_" + species, v.leaves,
				TextureLibrary.foliage_material_tuned(v.leaves_texture, v.wind * Vector2(1.38, 1)), leaves[species])
		if pace.is_valid(): await pace.call()
	WorldScatter.cluster(stand, "Hazel", _shrubs[1].mesh,
		TextureLibrary.foliage_material_tuned("leaves_birch", Vector2(0.25, 1.1)), bushes)
	Drift.scatter(stand, fall, rng.randi(), false)


static func _plant(id: String, at: Vector3, size: float, trunks: Dictionary, leaves: Dictionary,
		shade: Shade, rng: RandomNumberGenerator, living := false) -> Dictionary:
	var weights: Array = GROVES[id]
	var roll := rng.randi_range(1, int(weights[-1]) if living else 100)
	var species: String = SPECIES[weights.bsearch(roll)]
	var v: Dictionary = _trees[species]
	var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * size)
	var xf := Transform3D(basis, at)
	trunks[species].append({"transform": xf, "color": Color("bbac99").lerp(Color.WHITE, rng.randf())})
	if v.leaves != null:
		var hue := Color("96ae96").lerp(Color("fbebb1"), rng.randf())
		leaves[species].append({"transform": xf, "color": hue})
	shade.tree(at, v.height * size, v.base_radius * size, v.radius * size, v.leaves != null)
	return v


static func _scrub(layout, at: Vector3, bushes: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	at.y = layout.sample_height(Vector2(at.x, at.z))
	if not is_finite(at.y): return
	at.y -= 0.10
	var size := rng.randf_range(0.55, 1.14)
	var basis := Basis(Vector3.UP, rng.randf_range(0, TAU)).scaled(Vector3(size, size * 0.78, size))
	bushes.append({"transform": Transform3D(basis, at), "color": Color("9ab578").lerp(Color("ced88b"), rng.randf())})
