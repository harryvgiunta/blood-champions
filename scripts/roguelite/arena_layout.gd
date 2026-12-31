class_name ArenaLayout
extends Node3D
## Physics, placement and navigation read the same Blender-authored surfaces.

const IDS := ["open_bowl", "ring", "twin_islands", "terraces", "crossroads"]
const Sanctuary := preload("res://scripts/roguelite/black_sanctuary.gd")
const Causeway := preload("res://scripts/roguelite/drowned_causeway.gd")
const Gorge := preload("res://scripts/roguelite/pale_gorge.gd")
const DIR := "res://assets/world/arenas/"
const Navigation = preload("res://scripts/roguelite/arena_navigation.gd")
const Land := preload("res://scripts/roguelite/arena_land.gd")
const Woodland := preload("res://scripts/roguelite/arena_woodland.gd")
const Caverns := preload("res://scripts/roguelite/arena_caverns.gd")
const CELL := 4.0
const CONTACT_LIFT := 0.12
const NAV_RADIUS := 1.5
## Scale every floor to 3x its authored playable area (sqrt(3) along X and Z,
## keeping Y = 1.0 so slopes stay gentle and vertical clearances stay exact).
const AREA_SCALE := 3.0
const XZ_SCALE := 1.7320508
static var _floors: Dictionary = {}
static var _walks: Dictionary = {}
static var _collisions: Dictionary = {}
static var _stone_feet: Dictionary = {}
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
var _solids: Array[Vector3] = [] # (x, z, radius) for rooted interior tree trunks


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
	if biome == "sanctuary":
		return Sanctuary.ID
	if biome == Causeway.ID:
		return Causeway.ID
	if biome == Gorge.ID:
		return Gorge.ID
	var shape: String = IDS[posmod(variation, IDS.size())]
	return "cave_" + shape if biome == "caves" else shape


func build(biome: String, variation: int, seed_value: int, pace: Callable = Callable()) -> void:
	_biome = biome
	var resource_id := asset_id(biome, variation)
	var sanctuary := resource_id == Sanctuary.ID
	var causeway := resource_id == Causeway.ID
	var gorge := resource_id == Gorge.ID
	var bespoke := sanctuary or causeway or gorge
	id = resource_id.trim_prefix("cave_")
	metadata = JSON.parse_string(FileAccess.get_file_as_string(DIR + resource_id + ".json"))
	assert(int(metadata.get("schema", 0)) == 1, "Unsupported Blender arena metadata")
	_scale_metadata(metadata)
	var packed := load(DIR + resource_id + ".glb") as PackedScene
	assert(packed != null, "Missing Blender arena: " + resource_id)
	model = packed.instantiate() as Node3D
	model.name = "Model"
	model.scale = Vector3(XZ_SCALE, 1.0, XZ_SCALE)
	add_child(model)
	if pace.is_valid(): await pace.call(true)
	var forest := biome == "wilderness"
	var area: String = ["rooted", "gallery", "workings", "ring", "ossuary"][posmod(variation, IDS.size())]
	var ground_mat: Material
	var wall_mat: Material
	if sanctuary:
		ground_mat = Sanctuary.pavement()
	elif causeway:
		ground_mat = Causeway.pavement()
	elif gorge:
		ground_mat = Gorge.pavement()
	elif forest:
		if _forest_style == null:
			_forest_style = WorldStyle.night()
			_forest_style.id = "blender_forest_arenas"
			_forest_style.ground = _forest_style.ground.duplicate()
			_forest_style.ground["grass_tint"] = Color("b8d8cd")
			_forest_style.ground["grass_dry_tint"] = Color("e2d7aa")
			_forest_style.ground["litter_tint"] = Color("dec6aa")
			_forest_style.ground["detail_fade"] = Vector2(20, 88)
			_forest_style.ground["dirt_tint"] = Color("e8d5b8")
			_forest_style.ground["normal_strength"] = 0.68
		var terrain := await TextureLibrary.terrain_material_paced(_forest_style, pace)
		ground_mat = terrain.duplicate() # Paths and shadows belong to this floor.
		wall_mat = Land.woodland_stone()
	else:
		if pace.is_valid():
			var tickets := CaveKit.begin_room_load(area)
			while CaveKit.room_load_pending(tickets): await pace.call(true)
		ground_mat = CaveKit.rock_material(area, "floor")
		wall_mat = CaveKit.rock_material(area, "wall")
	var indexing := not _floors.has(resource_id)
	var rock_feet: Dictionary = metadata.get("rock_feet", {})
	_floor = SurfaceIndex.new() if indexing else _floors[resource_id]
	for piece: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var label := str(piece.name)
		var roof := label.begins_with("Roof")
		var floor_piece := label.begins_with("Floor")
		var is_solid_bespoke := (sanctuary and Sanctuary.solid(label)) \
			or (causeway and Causeway.solid(label)) \
			or (gorge and Gorge.solid(label))
		if bespoke and not is_solid_bespoke:
			# Only the skirt and coping are in place. The other meshes are
			# local casting masters, neither obstructions nor walkable ground.
			piece.visible = not label.contains("_")
			continue
		# On Briarwood wilderness arenas, the sculpted organic mossy embankment
		# (HighBank) visually replaces the flat vertical Blender Boundary* box
		# while keeping Boundary*Collision intact for physics and path bounds.
		var hide_raw_boundary := forest and label.begins_with("Boundary")
		piece.visible = floor_piece if bespoke else (not (forest and roof) and not hide_raw_boundary)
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
			# Bake horizontal scale into collision geometry so StaticBody3D keeps
			# exact identity scale (no non-uniform physics scaling warnings/drift).
			body.transform = Transform3D.IDENTITY
			var shape := CollisionShape3D.new()
			var col_key := "%s|%s" % [resource_id, label]
			if not _collisions.has(col_key):
				if rock_feet.has(label):
					_cache_stone(col_key, piece.mesh, transform_at, rock_feet[label])
				else:
					var scaled_faces := _transform_faces(piece.mesh.get_faces(), transform_at)
					var trimesh := ConcavePolygonShape3D.new()
					trimesh.set_faces(scaled_faces)
					_collisions[col_key] = trimesh
			shape.shape = _collisions[col_key]
			body.add_child(shape)
			if rock_feet.has(label):
				var foot := CollisionShape3D.new()
				foot.shape = _stone_feet[col_key]
				foot.position = vector(rock_feet[label].center)
				body.add_child(foot)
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
	if sanctuary:
		environment = await Sanctuary.build(self, seed_value, pace)
		return
	if causeway:
		environment = await Causeway.build(self, seed_value, pace)
		return
	if gorge:
		environment = await Gorge.build(self, seed_value, pace)
		return
	await Land.raise_bank(self, resource_id, _floor.faces, wall_mat, pace)
	if forest:
		await Woodland.build(self, _floor.faces, ground_mat, seed_value, pace)
	else:
		environment = await Caverns.build(self, area, seed_value, pace)


static func _transform_faces(faces: PackedVector3Array, xf: Transform3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(faces.size())
	for i in faces.size():
		out[i] = xf * faces[i]
	return out


static func _scale_xz_vec(arr: Array) -> void:
	if arr.size() >= 3:
		arr[0] = float(arr[0]) * XZ_SCALE
		arr[2] = float(arr[2]) * XZ_SCALE


static func _scale_metadata(meta: Dictionary) -> void:
	if meta.has("markers") and meta.markers is Dictionary:
		for key in meta.markers:
			if meta.markers[key] is Array:
				_scale_xz_vec(meta.markers[key])
	for list_key in ["boundary_points", "dressing_points"]:
		if meta.has(list_key) and meta[list_key] is Array:
			for pt in meta[list_key]:
				if pt is Array:
					_scale_xz_vec(pt)
	if meta.has("rock_feet") and meta.rock_feet is Dictionary:
		for label in meta.rock_feet:
			var rf: Dictionary = meta.rock_feet[label]
			if rf.has("center") and rf.center is Array:
				_scale_xz_vec(rf.center)
			if rf.has("radius"):
				rf["radius"] = float(rf.radius) * XZ_SCALE
	if meta.has("layout") and meta.layout is Dictionary:
		var lay: Dictionary = meta.layout
		if lay.has("tunnels") and lay.tunnels is Array:
			for tun in lay.tunnels:
				if tun is Dictionary:
					if tun.has("start") and tun.start is Array: _scale_xz_vec(tun.start)
					if tun.has("end") and tun.end is Array: _scale_xz_vec(tun.end)
					if tun.has("width_m"): tun["width_m"] = float(tun.width_m) * XZ_SCALE
		if lay.has("stations") and lay.stations is Array:
			for st in lay.stations:
				if st is Array: _scale_xz_vec(st)
		if lay.has("placements") and lay.placements is Dictionary:
			for grp in lay.placements:
				var rows: Variant = lay.placements[grp]
				if rows is Array:
					for row in rows:
						if row is Array and row.size() >= 3:
							_scale_xz_vec(row)


## One continuous contact around the foot, not two competing colliders on
## every facet. Keep the actual crown triangles for climbing and sightlines.
static func _cache_stone(col_key: String, mesh: Mesh, xf: Transform3D, profile: Dictionary) -> void:
	var foot := CylinderShape3D.new()
	foot.radius = float(profile.radius)
	foot.height = float(profile.height)
	_stone_feet[col_key] = foot
	var shoulder := vector(profile.center).y + foot.height * 0.5
	var faces := _transform_faces(mesh.get_faces(), xf)
	var crown := PackedVector3Array()
	for i in range(0, faces.size(), 3):
		if maxf(faces[i].y, maxf(faces[i + 1].y, faces[i + 2].y)) <= shoulder + 0.001:
			continue
		for j in 3: crown.append(faces[i + j])
	var top := ConcavePolygonShape3D.new()
	top.set_faces(crown)
	_collisions[col_key] = top


func marker(label: String) -> Vector3:
	return vector(metadata.markers[label])


func sample_height(at: Vector2) -> float:
	return _floor.height(at)


func register_solid(xz: Vector2, radius: float) -> void:
	_solids.append(Vector3(xz.x, xz.y, radius))


## True when `at` and an 8-point clearance ring around it stay completely off
## the pre-baked NavigationMesh so planted clearing-apron trunks never block
## any mob/boss navigation path.
func nav_clear(at: Vector2, clearance: float) -> bool:
	if is_finite(_walk.height(at)):
		return false
	for i in 8:
		if is_finite(_walk.height(at + Vector2.from_angle(i * TAU / 8.0) * clearance)):
			return false
	return true


func ground(at: Vector2, margin: float = 0.0) -> bool:
	var height := sample_height(at)
	var navigable := _walk.height(at)
	if not is_finite(height) or not is_finite(navigable) or absf(navigable - height) > 0.6:
		return false
	for s: Vector3 in _solids:
		var clearance := s.z + maxf(margin, 0.85)
		if (at - Vector2(s.x, s.y)).length_squared() < clearance * clearance:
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
