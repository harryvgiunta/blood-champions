extends RefCounted
## The Briarwood. One growing season per layout, a new planting on every visit.
## Only the terrain survey and the species templates survive a teardown.
##
## Every tree is physically rooted in real earth:
## 1) Dense, continuous 360-degree surrounding woodland forest stratified across
##    the entire sculpted mossy hillside & closed interior forested crags via
##    Land.sample_bank, verified with an 8-point full-root-radius grounding check
##    so zero roots ever overhang a cliff edge.
## 2) Grounded interior clearing trees standing directly on flat grassy Floor
##    aprons and soil-rooted beside boulder copses (NEVER on top of rock), with
##    sculpted flared roots, grass-blended mossy root mounds, fern/hazel rings,
##    solid trunk colliders, and ArenaLayout solid registration so mobs never
##    spawn inside a trunk.

const Shade := preload("res://scripts/world/ground_shade.gd")
const Drift := preload("res://scripts/roguelite/arena_drift.gd")
const Land := preload("res://scripts/roguelite/arena_land.gd")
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
static var _trees := {} # species -> Array[Dictionary] of TreeKit variants
static var _shrubs: Array[Dictionary] = []
static var _mound_mesh: ArrayMesh = null
static var _mound_mat: Material = null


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

	func wear_at(local_xz: Vector2) -> float:
		var px := Vector2i(_pixel(local_xz)).clamp(Vector2i.ZERO, Vector2i(RES - 1, RES - 1))
		return paths.get_pixelv(px).r

	func trodden(point: Vector2, offset: Vector2, phase: float) -> bool:
		var p := point - offset
		var wear := wear_at(p)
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
	await _grove(layout, stand, field, style, shade, rng, pace)
	if not is_instance_valid(layout) or not is_instance_valid(stand):
		return
	if layout.id == "open_bowl":
		var oak_xz := Vector2(8.5 * layout.XZ_SCALE, -39.0 * layout.XZ_SCALE)
		var oak_y := INF
		for off: Vector2 in [Vector2.ZERO, Vector2(-8.0, 0.0), Vector2(8.0, 0.0), Vector2(10.5, 2.8), Vector2(-6.5, 2.8), Vector2(0.0, 3.6), Vector2(0.0, -3.0)]:
			var h := Land.sample_bank(layout.id, oak_xz + off)
			if bool(h.valid):
				oak_y = minf(oak_y, float(h.y))
		if not is_finite(oak_y):
			oak_y = 9.0
		await Oak.plant(stand, seed_value, pace, layout.XZ_SCALE, oak_y)
	var mask := shade.bind(ground, centre)
	var light_region: Vector3 = ground.get_shader_parameter("ground_light_region")
	var height_range := Vector2(centre.y - 8.0, centre.y + 8.0)
	style.grass.merge({"count": mini(4600, roundi(field.area * 0.42)), "clump_variants": 1,
		"scale": Vector2(0.84, 1.52), "density_falloff": Vector2.ONE}, true)
	style.ground_cover.ferns.merge({"count": mini(460, roundi(field.area * 0.040)), "scale": Vector2(0.78, 1.46)}, true)
	style.ground_cover.flowers["count"] = mini(340, roundi(field.area * (0.032 if layout.id == "open_bowl" else 0.018)))
	for cfg: Dictionary in [style.grass, style.ground_cover.ferns, style.ground_cover.flowers]:
		cfg.merge({"range": 34.0, "height_range": height_range, "max_slope": 90.0, "chunk_size": 40.0}, true)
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


static func _grove(layout, stand: Node3D, field: Field, style: WorldStyle, shade: Shade,
		rng: RandomNumberGenerator, pace: Callable) -> void:
	var trunks := {}
	var leaves := {}
	for species: String in SPECIES:
		if not _trees.has(species):
			var variants: Array[Dictionary] = []
			await TreeKit.fill_variants(variants, style.species_by_id(species), 48017 + species.hash(), 3, pace)
			_trees[species] = variants
		var v_list: Array = _trees[species]
		for vi in v_list.size():
			var key := "%s_%d" % [species, vi]
			trunks[key] = [] as Array[Dictionary]
			leaves[key] = [] as Array[Dictionary]
	if _shrubs.is_empty(): _shrubs = BushKit.build_variants("leaves_birch", 12445)
	_ensure_mound_assets()
	var bushes: Array[Dictionary] = []
	var mounds: Array[Dictionary] = []
	var fall := PackedVector3Array()
	if not is_instance_valid(layout) or not is_instance_valid(stand):
		return

	var hill_placed: Array[Vector2] = []
	var sites: Array = layout.metadata.dressing_points
	var feet: Array = layout.metadata.boundary_points
	var oak_avoid := Vector2(8.5 * layout.XZ_SCALE, -39.0 * layout.XZ_SCALE)
	var walk_center: Vector2 = layout.walk_box.get_center()
	var walk_half := maxf(layout.walk_box.size.x, layout.walk_box.size.y) * 0.5

	# -------------------------------------------------------------------------
	# 1. CONTINUOUS 360-DEGREE SURROUNDING WOODLAND FOREST & FORESTED CRAGS
	#    Stratified jittered grid over the ENTIRE BankSurface (outer hills AND
	#    interior mossy crags on twin_islands/ring) so there are ZERO bald gaps
	#    anywhere along the skyline and ZERO roots overhanging a cliff lip!
	# -------------------------------------------------------------------------
	var bbounds := Land.bank_bounds(layout.id)
	var step := 3.7
	var cols := maxi(1, int(ceil(bbounds.size.x / step)))
	var rows := maxi(1, int(ceil(bbounds.size.y / step)))
	var cell_i := 0
	for gz in rows:
		if gz % 4 == 0 and pace.is_valid():
			await pace.call()
			if not is_instance_valid(layout) or not is_instance_valid(stand):
				return
		for gx in cols:
			cell_i += 1
			var xz := Vector2(
				bbounds.position.x + (float(gx) + rng.randf_range(0.12, 0.88)) * step,
				bbounds.position.y + (float(gz) + rng.randf_range(0.12, 0.88)) * step)
			if is_finite(float(layout.sample_height(xz))):
				continue
			if layout.id == "open_bowl" and xz.distance_to(oak_avoid) < 9.0:
				continue
			var hit := Land.sample_bank(layout.id, xz)
			if not bool(hit.valid):
				continue
			var n: Vector3 = hit.normal
			if n.y < 0.62:
				continue
			# Interior crags (twin_islands, ring) sit inside walk_box: favor compact
			# sturdy pines & birches whose roots stay comfortably inside the crown.
			var inside_crag: bool = (layout.walk_box as Rect2).grow(-4.0).has_point(xz)
			# Taller, grander canopy trees further back up the ridge so multiple
			# tiers of forest rise continuously into the misty skyline.
			var dist_ratio := clampf((xz.distance_to(walk_center) - walk_half * 0.65) / 36.0, 0.0, 1.0)
			var picked := _pick_variant(layout.id, rng, false)
			var scale_at: float
			if inside_crag:
				scale_at = rng.randf_range(0.82, 1.24)
			elif rng.randf() < 0.24:
				# Mid-story saplings & young pines fill trunk-level gaps so no empty
				# sky slivers peek through the ridge behind the treeline!
				scale_at = rng.randf_range(0.68, 0.96)
			else:
				scale_at = lerpf(rng.randf_range(0.98, 1.50), rng.randf_range(1.26, 1.92), dist_ratio)
			var root_r := TreeKit.root_spread(picked.variant, scale_at)
			var min_sep := 3.4 if inside_crag else lerpf(3.7, 5.2, dist_ratio)
			if not _spaced(hill_placed, xz, min_sep):
				continue
			var grounded := _seat_hillside_tree(layout, xz, root_r)
			if not grounded.is_finite():
				continue
			hill_placed.append(xz)
			_emit_tree(picked, grounded, scale_at, trunks, leaves, shade, rng)
			# Forest-floor hazel & fern understory clustering naturally around hillside trunks.
			if rng.randf() < 0.42:
				var sb := xz + Vector2(rng.randf_range(-2.1, 2.1), rng.randf_range(-2.1, 2.1))
				var sh := Land.sample_bank(layout.id, sb)
				if bool(sh.valid) and (sh.normal as Vector3).y >= 0.44:
					_add_bush(Vector3(sb.x, float(sh.y) - 0.14, sb.y), rng.randf_range(0.85, 1.65), bushes, rng)

	# Frame the Windthrow Oak's granite erratics with dense mossy hazel undergrowth.
	if layout.id == "open_bowl":
		for k in 12:
			var a := TAU * float(k) / 12.0 + rng.randf_range(-0.2, 0.2)
			var r := rng.randf_range(4.2, 8.2)
			var bp := oak_avoid + Vector2(cos(a) * r, sin(a) * r * 0.55)
			var bh := Land.sample_bank(layout.id, bp)
			if bool(bh.valid) and (bh.normal as Vector3).y >= 0.42:
				_add_bush(Vector3(bp.x, float(bh.y) - 0.14, bp.y), rng.randf_range(0.95, 1.65), bushes, rng)

	# 1b) Lush rim-crest bushes & embankment foot scrub so the stone-to-forest
	#     transition overflows with mossy greenery & draping foliage.
	for i in sites.size():
		var ledge: Vector3 = layout.vector(sites[i])
		var foot: Vector3 = layout.vector(feet[i])
		var out_raw := Vector3(ledge.x - foot.x, 0.0, ledge.z - foot.z)
		if out_raw.length_squared() < 1e-4:
			continue
		var out := out_raw.normalized()
		var along := out.cross(Vector3.UP)
		shade.column(foot, ledge.y - foot.y, 2.2)
		for j in 7:
			var at := foot - out * rng.randf_range(0.35, 2.1) + along * rng.randf_range(-4.8, 4.8)
			_scrub(layout, at, bushes, rng)
		for j in 5:
			var cr := foot + out * rng.randf_range(2.2, 5.2) + along * rng.randf_range(-5.5, 5.5)
			var ch := Land.sample_bank(layout.id, Vector2(cr.x, cr.z))
			if bool(ch.valid) and (ch.normal as Vector3).y >= 0.40:
				_add_bush(Vector3(cr.x, float(ch.y) - 0.16, cr.z), rng.randf_range(0.85, 1.55), bushes, rng)
		if i % 2 == 0:
			fall.append(foot - out * 3.5 + Vector3.UP * 7.8)

	# -------------------------------------------------------------------------
	# 2. GROUNDED INTERIOR CLEARING TREES (rooted DIRECTLY into flat grassy
	#    Floor earth — NEVER on top of boulders and NEVER blocking combat lanes!)
	#    - Clearing-edge apron trees tucked close to the mossy bank
	#    - Soil-rooted boulder-copse companion trees beside boulders (turning
	#      bare rocks into mossy boulder + rooted tree + hazel thickets)
	#    - Generous outer meadow shade pockets clear of dirt paths & spawns
	# -------------------------------------------------------------------------
	var keep_clear: Array[Dictionary] = []
	for entry in [["Entry", 12.0], ["Reward", 17.0], ["Safe", 10.0], ["Gate0", 11.5], ["Gate1", 11.5], ["Gate2", 11.5]]:
		var mk: Vector3 = layout.marker(str(entry[0]))
		keep_clear.append({"xz": Vector2(mk.x, mk.z), "r": float(entry[1])})

	var boulders: Array[Dictionary] = []
	for rock: MeshInstance3D in layout.model.find_children("Cover*", "MeshInstance3D", true, false):
		var rbox: AABB = (stand.global_transform.affine_inverse() * rock.global_transform) * rock.get_aabb()
		var center := rbox.get_center()
		var rad := maxf(rbox.size.x, rbox.size.z) * 0.5
		if maxf(rbox.size.x, rbox.size.z) <= 8.0 * layout.XZ_SCALE:
			shade.column(center, rbox.size.y, rad)
			for j in 9:
				var angle := rng.randf_range(0.0, TAU)
				_scrub(layout, center + Vector3(cos(angle), 0, sin(angle)) * (rad + rng.randf_range(0.18, 0.85)), bushes, rng)
		boulders.append({"xz": Vector2(center.x, center.z), "r": rad})
		keep_clear.append({"xz": Vector2(center.x, center.z), "r": rad + 1.55})

	var solid := StaticBody3D.new()
	solid.name = "RootedTimber"
	solid.collision_layer = 1
	solid.collision_mask = 0
	stand.add_child(solid)

	var floor_placed: Array[Vector2] = []
	var edge_candidates: Array[Vector2] = []
	# 2a) Scan the flat grassy clearing apron & boulder margins strictly OUTSIDE
	#     the pre-baked NavigationMesh (_walk) so interior trees spill organically
	#     into the glade and beside boulders WITHOUT ever blocking a mob nav route!
	var wbox: Rect2 = layout.walk_box
	var a_step := 2.0
	var a_cols := maxi(1, int(ceil(wbox.size.x / a_step)))
	var a_rows := maxi(1, int(ceil(wbox.size.y / a_step)))
	for az in a_rows:
		for ax in a_cols:
			var cand := Vector2(
				wbox.position.x + (float(ax) + rng.randf_range(0.15, 0.85)) * a_step,
				wbox.position.y + (float(az) + rng.randf_range(0.15, 0.85)) * a_step)
			if is_finite(float(layout.sample_height(cand))) and layout.nav_clear(cand, 1.38):
				edge_candidates.append(cand)
	# Deterministic shuffle so apron trees distribute organically around the whole clearing.
	for idx in range(edge_candidates.size() - 1, 0, -1):
		var swap_i := rng.randi_range(0, idx)
		var tmp := edge_candidates[idx]
		edge_candidates[idx] = edge_candidates[swap_i]
		edge_candidates[swap_i] = tmp

	var max_floor_trees := 32 if layout.id == "open_bowl" else 26
	for cand_xz in edge_candidates:
		if floor_placed.size() >= max_floor_trees:
			break
		if not _spaced(floor_placed, cand_xz, 7.2):
			continue
		if not _floor_tree_allowed(layout, field, cand_xz, keep_clear):
			continue
		var y: float = layout.sample_height(cand_xz)
		var at := Vector3(cand_xz.x, y - 0.05, cand_xz.y)
		var picked := _pick_variant(layout.id, rng, true)
		var scale_at := rng.randf_range(0.88, 1.28)
		var tree: Dictionary = picked.variant
		# Keep full trunk collider strictly clear of every baked navmesh route!
		var trunk_r := TreeKit.trunk_footprint(tree, scale_at)
		if not layout.nav_clear(cand_xz, trunk_r + 1.15):
			continue
		_emit_tree(picked, at, scale_at, trunks, leaves, shade, rng)
		floor_placed.append(cand_xz)
		TreeKit.add_trunk_solids(solid, at, tree, scale_at)
		layout.register_solid(cand_xz, trunk_r + 0.35)
		# Soft grass-blended mossy earthen root mound cradling the buttress roots.
		var mound_r := maxf(1.45, TreeKit.trunk_footprint(tree, scale_at) * 2.65)
		var m_xf := Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(
			Vector3(mound_r, rng.randf_range(0.16, 0.24), mound_r)), Vector3(cand_xz.x, y - 0.02, cand_xz.y))
		mounds.append({"transform": m_xf, "color": Color("90a072").lerp(Color("a49a74"), rng.randf())})
		# Ring of woodland hazel & ferns nestled naturally between the roots.
		for k in 5:
			var a := float(k) * TAU / 5.0 + rng.randf_range(-0.32, 0.32)
			var sr := TreeKit.trunk_footprint(tree, scale_at) + rng.randf_range(0.50, 1.35)
			_scrub(layout, Vector3(cand_xz.x + cos(a) * sr, y, cand_xz.y + sin(a) * sr), bushes, rng)
		fall.append(at + Vector3.UP * (float(tree.height) * scale_at * 0.65))

	# Emit batched MultiMesh stands (one draw call per species variant).
	for species: String in SPECIES:
		var v_list: Array = _trees[species]
		for vi in v_list.size():
			var key := "%s_%d" % [species, vi]
			var v: Dictionary = v_list[vi]
			if not (trunks[key] as Array).is_empty():
				WorldScatter.cluster(stand, "Trunks_" + key, v.trunk, TextureLibrary.bark_material(v.bark), trunks[key])
			if v.leaves != null and not (leaves[key] as Array).is_empty():
				WorldScatter.cluster(stand, "Leaves_" + key, v.leaves,
					TextureLibrary.foliage_material_tuned(v.leaves_texture, v.wind * Vector2(1.38, 1)), leaves[key])
		if pace.is_valid(): await pace.call()
	if not mounds.is_empty():
		WorldScatter.cluster(stand, "RootMounds", _mound_mesh, _mound_mat, mounds)
	WorldScatter.cluster(stand, "Hazel", _shrubs[1].mesh,
		TextureLibrary.foliage_material_tuned("leaves_birch", Vector2(0.25, 1.1)), bushes)
	Drift.scatter(stand, fall, rng.randi(), false)


static func _pick_variant(id: String, rng: RandomNumberGenerator, living := false) -> Dictionary:
	var weights: Array = GROVES[id]
	var roll := rng.randi_range(1, int(weights[-1]) if living else 100)
	var species: String = SPECIES[weights.bsearch(roll)]
	var v_list: Array = _trees[species]
	var vi := rng.randi_range(0, v_list.size() - 1)
	return {"species": species, "key": "%s_%d" % [species, vi], "variant": v_list[vi]}


static func _emit_tree(picked: Dictionary, at: Vector3, size: float, trunks: Dictionary, leaves: Dictionary,
		shade: Shade, rng: RandomNumberGenerator) -> void:
	var species: String = picked.species
	var key: String = picked.key
	var v: Dictionary = picked.variant
	# Subtle natural lean (<= 2.8 deg) so groves look organic, never ramrod extruded.
	var tilt := Basis(Vector3.RIGHT, rng.randf_range(-0.048, 0.048)) * Basis(Vector3.FORWARD, rng.randf_range(-0.048, 0.048))
	var basis := (tilt * Basis(Vector3.UP, rng.randf_range(0.0, TAU))).scaled(Vector3.ONE * size)
	var xf := Transform3D(basis, at)
	var bark_tint: Color
	if species == "silver_birch":
		# Natural papery silver-grey bark (never glowing fluorescent white).
		bark_tint = Color("9c9689").lerp(Color("c4beb0"), rng.randf())
	else:
		bark_tint = Color("b2a28e").lerp(Color("ece4d8"), rng.randf())
	trunks[key].append({"transform": xf, "color": bark_tint})
	if v.leaves != null:
		var hue := Color("7e9e82").lerp(Color("eedc98"), rng.randf())
		leaves[key].append({"transform": xf, "color": hue})
	shade.tree(at, float(v.height) * size, float(v.base_radius) * size, float(v.radius) * size, v.leaves != null)


## Deterministically root a tree onto the mossy forest hillside or capped knoll
## in local arena coordinates. Verifies an 8-point double-ring root footprint so
## NO root buttress can ever hang over a vertical rock face or cliff rim!
static func _seat_hillside_tree(layout, xz: Vector2, root_reach: float) -> Vector3:
	if is_finite(float(layout.sample_height(xz))):
		return Vector3.INF
	var hit := Land.sample_bank(layout.id, xz)
	if not bool(hit.valid):
		return Vector3.INF
	var n: Vector3 = hit.normal
	if n.y < 0.62:
		return Vector3.INF
	var cy := float(hit.y)
	var min_inner_y := cy
	var r_inner := maxf(0.85, root_reach * 0.55)
	var r_mid := 1.35
	var r_outer := maxf(1.60, root_reach * 1.05)
	for i in 8:
		var a := TAU * float(i) / 8.0
		var dir := Vector2(cos(a), sin(a))
		# Check outer and mid root rings so NO sculpted root hangs over a cliff!
		for rad: float in [r_outer, r_mid]:
			var p_out := xz + dir * rad
			if is_finite(float(layout.sample_height(p_out))):
				return Vector3.INF
			var h_out := Land.sample_bank(layout.id, p_out)
			if not bool(h_out.valid) or (h_out.normal as Vector3).y < 0.45 or float(h_out.y) < cy - 0.90:
				return Vector3.INF
		# Inner ring anchors trunk seating to the lowest downhill side of the root collar.
		var p_in := xz + dir * r_inner
		var h_in := Land.sample_bank(layout.id, p_in)
		if not bool(h_in.valid) or (h_in.normal as Vector3).y < 0.50 or float(h_in.y) < cy - 0.68:
			return Vector3.INF
		min_inner_y = minf(min_inner_y, float(h_in.y))
	return Vector3(xz.x, minf(cy - 0.22, min_inner_y - 0.08), xz.y)


static func _floor_tree_allowed(layout, field: Field, xz: Vector2, keep_clear: Array[Dictionary]) -> bool:
	var cy: float = layout.sample_height(xz)
	if not is_finite(cy):
		return false
	if not layout.nav_clear(xz, 1.38):
		return false
	if field.wear_at(xz) > 0.14:
		return false
	for zone in keep_clear:
		if xz.distance_to(zone.xz as Vector2) < float(zone.r):
			return false
	# Verify surrounding earth is flat continuous meadow floor (never over a
	# terrace riser or drop); outer-edge roots may tuck cleanly against the
	# rising mossy embankment foot as long as >= 5 of 8 probes sit on flat Floor.
	var on_floor := 0
	for i in 8:
		var a := TAU * float(i) / 8.0
		var ry: float = layout.sample_height(xz + Vector2(cos(a), sin(a)) * 1.05)
		if is_finite(ry):
			if absf(ry - cy) > 0.28:
				return false
			on_floor += 1
	return on_floor >= 5


static func _spaced(existing: Array[Vector2], xz: Vector2, min_dist: float) -> bool:
	var min_sq := min_dist * min_dist
	for p in existing:
		if p.distance_squared_to(xz) < min_sq:
			return false
	return true


static func _ensure_mound_assets() -> void:
	if _mound_mesh != null:
		return
	# Soft low organic mossy earthen root mound: dark humus core fading smoothly
	# out to meadow-olive perimeter so it blends seamlessly into the turf.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const SIDES := 14
	var rings := [
		[0.0, 1.0, Color("7d7354")],
		[0.42, 0.72, Color("8d8b60")],
		[0.80, 0.20, Color("a2b47c")],
		[1.06, -0.35, Color("a8bc82")],
	]
	var pts: Array[PackedVector3Array] = []
	var cols: Array[Color] = []
	for r_idx in rings.size():
		var rad := float(rings[r_idx][0])
		var h := float(rings[r_idx][1])
		cols.append(rings[r_idx][2] as Color)
		var ring := PackedVector3Array()
		for i in SIDES:
			var a := TAU * float(i) / float(SIDES)
			var bump := 1.0 + 0.14 * sin(3.0 * a + float(r_idx)) + 0.08 * cos(5.0 * a)
			ring.append(Vector3(cos(a) * rad * bump, h, sin(a) * rad * bump))
		pts.append(ring)
	for r_idx in range(rings.size() - 1):
		var c0 := cols[r_idx]
		var c1 := cols[r_idx + 1]
		for i in SIDES:
			var j := (i + 1) % SIDES
			var a := pts[r_idx][i]
			var b := pts[r_idx][j]
			var c := pts[r_idx + 1][i]
			var d := pts[r_idx + 1][j]
			for tri: Array in [[a, c0, c, c1, b, c0], [b, c0, c, c1, d, c1]]:
				var v0: Vector3 = tri[0]
				var v1: Vector3 = tri[2]
				var v2: Vector3 = tri[4]
				if (v2 - v0).cross(v1 - v0).length_squared() < 1e-10:
					continue
				for k in [0, 2, 4]:
					var v: Vector3 = tri[k]
					# Explicit upward-dome smooth normal (never flipped by generate_normals).
					var vn := Vector3(v.x * 0.42, 1.0, v.z * 0.42).normalized()
					st.set_normal(vn)
					st.set_uv(Vector2(v.x, v.z) * 0.5 + Vector2(0.5, 0.5))
					st.set_color(tri[k + 1] as Color)
					st.add_vertex(v)
	st.index()
	_mound_mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = TextureLibrary.texture("terrain_litter")
	mat.albedo_color = Color.WHITE
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.98
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(0.45, 0.45, 0.45)
	_mound_mat = mat


static func _add_bush(at: Vector3, size: float, bushes: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(size, size * 0.78, size))
	bushes.append({"transform": Transform3D(basis, at), "color": Color("82a268").lerp(Color("bfd07c"), rng.randf())})


static func _scrub(layout, at: Vector3, bushes: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	at.y = float(layout.sample_height(Vector2(at.x, at.z)))
	if not is_finite(at.y): return
	at.y -= 0.10
	_add_bush(at, rng.randf_range(0.58, 1.18), bushes, rng)
