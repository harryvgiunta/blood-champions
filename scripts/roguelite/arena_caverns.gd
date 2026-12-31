extends RefCounted
## The compact Hollow. All sockets and scatter are in the imported plan's
## frame, never the lift's world space. Only the stands and lamps survive the
## build; motion is in the kit shaders, not a second simulation of the room.

# The four pools pick out each plan from the entry looking down -Z. The two
# higher keys (even indices) also carry a shaft; the passages get their own
# smaller lights. Leave headroom in Compatibility's per-mesh light budget.
const LOOKS := {
	"rooted": { # Bowl: amber skylights through a garden of broad green caps.
		"key": Color("ffda95"), "fill": Color("93eadd"), "gills": Color("9af99e"),
		"pools": [Vector3(-6, 8, 9), Vector3(18, 5, 14), Vector3(5, 9, -13), Vector3(-19, 5, -17)]},
	"gallery": { # Annulus: water-polished basalt and a blue organ of columns.
		"key": Color("89eaff"), "fill": Color("ffc99c"), "gills": Color("5feaff"),
		"pools": [Vector3(4, 8, 15), Vector3(22, 5, 0), Vector3(-6, 8, -16), Vector3(-22, 5, 0)]},
	"workings": { # Twin islands: copper dust, block falls over the two rifts.
		"key": Color("ffbd77"), "fill": Color("9dc9ea"), "gills": Color("ffab55"),
		"pools": [Vector3(-15, 8, -4), Vector3(-22, 5, 7), Vector3(16, 8, 6), Vector3(21, 5, -10)]},
	"ring": { # Terraces: a hanging rose-violet crown echoing the sunken court.
		"key": Color("e2b1ff"), "fill": Color("ffb390"), "gills": Color("ed98dd"),
		"pools": [Vector3(-12, 9, -1), Vector3(6, 5, 23), Vector3(13, 8, 3), Vector3(-6, 5, -23)]},
	"ossuary": { # Crossroads: pale ribs and silver silk across the transepts.
		"key": Color("b8dcff"), "fill": Color("ffda9b"), "gills": Color("b4ccff"),
		"pools": [Vector3(-2, 9, 10), Vector3(-24, 5, 1), Vector3(3, 8, -14), Vector3(24, 5, -1)]},
}
const CHIPS := ["BoulderA", "BoulderB", "BoulderC", "Slab"]
const FAUNA := ["Bat", "Rat", "Spider", "Moth"]
const MAP_SIZE := 192
const MAP_SPAN := 125.0

var _layout # ArenaLayout preloads this script.
var _root := Node3D.new()
var _area: String
var _look: Dictionary
var _rng := RandomNumberGenerator.new()
var _vault: TriangleMesh
var _walls: Array[TriangleMesh] = []
var _stands: Dictionary = {}
var _light := PackedByteArray()
var _floors: Array[MeshInstance3D] = []


static func build(layout: Node3D, area: String, seed_value: int, pace: Callable) -> Environment:
	var room := new()
	room._layout = layout
	room._area = area
	room._look = LOOKS[area]
	room._rng.seed = seed_value ^ area.hash()
	return await room._compose(pace)


func _compose(pace: Callable) -> Environment:
	_root.name = "CaveDressing"
	_layout.add_child(_root)
	_light.resize(MAP_SIZE * MAP_SIZE)
	_light.fill(255)
	# Native triangle trees for just the original rock shells. No waits on
	# physics registration, and no chance of hitting another stage or a prop.
	var cover: Dictionary = {}
	var passages: Dictionary = {}
	var inverse: Transform3D = _layout.global_transform.affine_inverse()
	for node: MeshInstance3D in _layout.model.find_children("*", "MeshInstance3D", true, false):
		var label := str(node.name)
		if label.begins_with("Floor"):
			_floors.append(node)
			continue
		if label == "RoofEnclosure" or label == "CoverTerraceRockRisers": continue
		var pose := inverse * node.global_transform
		var surface := TriangleMesh.new()
		surface.create_from_faces(pose * node.mesh.get_faces())
		if label == "RoofFracturedVault":
			_vault = surface
		elif label.begins_with("Boundary"):
			_walls.append(surface)
		elif label.begins_with("Tunnel"):
			passages[label] = surface
		elif label.begins_with("Cover"):
			cover[label] = [surface, pose * node.mesh.get_aabb()]
		if pace.is_valid(): await pace.call()
	for label: String in cover:
		if label == "CoverCentralSpire":
			_organ(cover[label][0])
		else:
			_outcrop(cover[label][0], cover[label][1])
		if pace.is_valid(): await pace.call()
	var tunnels: Array = _layout.metadata.layout.tunnels
	for i in tunnels.size():
		_passage(tunnels[i], passages["TunnelFracturedPassage%d" % i])
		if pace.is_valid(): await pace.call()
	var feet: Array = _layout.metadata.boundary_points
	var crests: Array = _layout.metadata.dressing_points
	# Even coverage of every loop (including the central spire and both
	# inter-causeway holes) with a hard cap independent of rim tessellation.
	var count := mini(feet.size(), 64)
	for i in count:
		var index := floori(float(i * feet.size()) / count)
		_rim(_layout.vector(feet[index]), _layout.vector(crests[index]), i)
		if i % 4 == 3 and pace.is_valid(): await pace.call()
	await _ceiling(pace)
	_light_court()
	_bind_contacts()
	if pace.is_valid(): await pace.call()
	for piece: String in _stands:
		_upload(piece, _stands[piece])
		if pace.is_valid(): await pace.call()
	return _air()


# --- Floor and rock contacts -------------------------------------------------

func _ground(at: Vector3) -> Vector3:
	at.y = _layout.sample_height(Vector2(at.x, at.z))
	return at


func _roof(at: Vector3) -> Vector3:
	# Start below even the lowest edge, so this is the underside, not the
	# second skin 1.08 m above it.
	return _vault.intersect_ray(Vector3(at.x, 0, at.z), Vector3.UP).get("position", Vector3.INF)


func _wall_hit(start: Vector3, end: Vector3) -> Vector3:
	var at := Vector3.INF
	for wall in _walls:
		var hit := wall.intersect_segment(start, end)
		if not hit.is_empty():
			at = hit.position
			end = at
	return at


# A small one-channel field for soft contacts, not projected outdoor shadows.
# Keep it on the room's own floor material, not the shared area preset.
func _shade(at: Vector3, radius: float, depth: float) -> void:
	var c := (Vector2(at.x, at.z) / MAP_SPAN + Vector2.ONE * 0.5) * MAP_SIZE - Vector2.ONE * 0.5
	var r := radius * MAP_SIZE / MAP_SPAN
	var inv := 1.0 / (r * r)
	var left := maxi(0, ceili(c.x - r))
	var right := mini(MAP_SIZE, floori(c.x + r) + 1)
	for z in range(maxi(0, ceili(c.y - r)), mini(MAP_SIZE, floori(c.y + r) + 1)):
		var row := 1.0 - (z - c.y) * (z - c.y) * inv
		for x in range(left, right):
			var amount := row - (x - c.x) * (x - c.x) * inv
			if amount > 0.0:
				var index := z * MAP_SIZE + x
				_light[index] = mini(_light[index], 255 - roundi(depth * amount * 255.0))


func _bind_contacts() -> void:
	var image := Image.create_from_data(MAP_SIZE, MAP_SIZE, false, Image.FORMAT_R8, _light)
	image.generate_mipmaps()
	var paint := CaveKit.rock_material(_area, "floor").duplicate() as ShaderMaterial
	paint.set_shader_parameter("ground_light", ImageTexture.create_from_image(image))
	paint.set_shader_parameter("ground_scale", 1.0 / MAP_SPAN)
	for node in _floors: node.material_override = paint


# A fan of scree runs out from a solid. The leading chips are nearly flush;
# never put a prop-sized boulder in the path, even off the eroded navmesh.
func _scree(foot: Vector3, inward: Vector3, count: int) -> void:
	var along := Vector3.UP.cross(inward)
	for i in count:
		var spread := _rng.randf_range(-1.0, 1.0)
		var at := _ground(foot + along * spread + inward * _rng.randf_range(0.15, 1.9))
		if not at.is_finite() or absf(at.y - foot.y) > 0.035: continue
		var width := _rng.randf_range(0.09, 0.29)
		var height := _rng.randf_range(0.045, 0.11)
		var piece: String = CHIPS[_rng.randi_range(0, CHIPS.size() - 1)]
		_put(piece, at - Vector3.UP * 0.018, _turn().scaled_local(Vector3(width, height, width)))
		_shade(at, width + 0.32, 0.34)


func _outcrop(rock: TriangleMesh, box: AABB) -> void:
	var centre := _ground(box.get_center())
	if not centre.is_finite(): return
	var radius := maxf(box.size.x, box.size.z) * 0.5
	_shade(centre, radius + 1.65, 0.65)
	var yaw := _rng.randf_range(0.0, TAU)
	for i in 3:
		var dir := Vector3.BACK.rotated(Vector3.UP, yaw + TAU * i / 3.0)
		var low := centre + Vector3.UP * 0.23
		var hit := rock.intersect_segment(low + dir * (radius + 1.0), low)
		if hit.is_empty(): continue
		var foot := _ground(hit.position)
		if not foot.is_finite(): continue
		var face := _facing(dir)
		_put("Talus" if i == 0 else "Flowstone", foot - Vector3.UP * 0.05,
			face.scaled_local(Vector3(0.82, 0.32, 0.45)))
		_scree(foot, dir, 3)
		if i == 0:
			var caps := _ground(foot + dir * 0.32)
			if caps.is_finite(): _put("CapCluster", caps - Vector3.UP * 0.016, _turn() * 0.56)
		elif i == 1 and _area == "workings":
			var rat := _ground(foot + dir * 0.65)
			if rat.is_finite(): _put("Rat", rat, face, Color(0, _rng.randf(), 0.8, 0))
		# Recast at bracket height: the cover tapers sharply above the foot.
		var high := centre + Vector3.UP * minf(box.size.y * 0.42, 1.35)
		var shelf := rock.intersect_segment(high + dir * (radius + 1.0), high)
		if not shelf.is_empty() and (i == 0 or _area == "rooted"):
			_bracket(shelf.position, shelf.normal, _rng.randf_range(0.68, 1.03))


func _bracket(at: Vector3, normal: Vector3, size: float) -> void:
	# Shelf is authored back at z=0, growing out along local +Z.
	var x := Vector3.UP.cross(normal).normalized()
	var basis := Basis(x, normal.cross(x), normal)
	_put("Shelf", at - normal * (0.065 * size), basis * size)


func _rim(edge: Vector3, crest: Vector3, i: int) -> void:
	# This pair is a wall section, NOT two floor sockets. Its direction works
	# on the inner loops too, where 'towards the room centre' is backwards.
	var inward := Vector3(edge.x - crest.x, 0, edge.z - crest.z).normalized()
	var face := _facing(inward)
	var low := edge + Vector3.UP * 0.3
	var toe := _wall_hit(low + inward * 2.6, low - inward)
	if toe.is_finite():
		var foot := _ground(toe + inward * 0.09)
		if foot.is_finite():
			_shade(foot, 2.45, 0.46)
			var piece: String = ["Flowstone", "StalagmiteSquat", "Talus", "StalagmiteStump"][i % 4]
			_put(piece, foot - Vector3.UP * 0.06, face.scaled_local(Vector3(1.1, 0.44, 0.38)))
			_scree(foot, inward, 3 if _area == "workings" else 2)
	if i % 3 == 0 or _area == "rooted":
		var ledge := edge + Vector3.UP * _rng.randf_range(1.4, 3.4)
		var socket := _wall_hit(ledge + inward * 3.0, ledge - inward)
		if socket.is_finite(): _bracket(socket, inward, _rng.randf_range(1.0, 1.65))
	# Sit on the inboard half of the crest, in front of any outer crags.
	var top := edge.lerp(crest, 0.46)
	top.y = crest.y
	top = _wall_hit(top + Vector3.UP * 1.5, top - Vector3.UP * 2.0)
	if not top.is_finite(): return
	var roof := _roof(top)
	if not roof.is_finite(): return
	var gap := roof.y - top.y
	var width := _rng.randf_range(1.15, 1.9)
	var root := top - Vector3.UP * 0.34
	if _area == "rooted" and i % 3 != 0:
		_put("CapGiant", root, _turn() * minf(width, gap * 0.32))
	elif _area == "workings" and i % 4 != 0:
		_put(CHIPS[i % 3], root, face.scaled_local(Vector3(2.3, width * 1.8, 1.35)))
	elif i % 5 == 0 or (_area == "ossuary" and i % 2 == 0):
		_column(root, roof, width)
	else:
		var height := minf(gap, _rng.randf_range(3.4, 8.5))
		_put("StalagmiteTall", root, _turn().scaled_local(Vector3(width, height / 2.4, width)))
	if i % 3 == 1:
		_hang("Curtain", top + inward * 0.85, face, width, gap * 0.56)


# --- Vault, landmarks and passage lintels -----------------------------------

func _column(root: Vector3, roof: Vector3, width: float) -> void:
	var scale_y := (roof.y - root.y + 0.4) / 6.0
	_put("Column", root, _turn().scaled_local(Vector3(width, scale_y, width)))


func _organ(spire: TriangleMesh) -> void:
	# An uneven circle of pipes joining the actual impassable centre to the
	# vault. Only the annulus has this much solid rock inside the play lanes.
	var s: float = _layout.XZ_SCALE
	for i in 13:
		var dir := Vector3.BACK.rotated(Vector3.UP, TAU * i / 13.0)
		var site := dir * _rng.randf_range(3.1, 5.6) * s
		var hit := spire.intersect_ray(site + Vector3.UP * 18, Vector3.DOWN)
		if hit.is_empty(): continue
		var base: Vector3 = hit.position - Vector3.UP * 0.8
		var roof := _roof(site)
		if i % 3 == 1:
			_put("StalagmiteTall", base, _turn().scaled_local(Vector3(2.8, 3.1, 2.8)))
		else:
			_column(base, roof, _rng.randf_range(1.25, 2.3))
		_bracket(hit.position, dir, 2.6)


func _passage(spec: Dictionary, shell: TriangleMesh) -> void:
	var start: Vector3 = _layout.vector(spec.start)
	var end: Vector3 = _layout.vector(spec.end)
	var centre := (start + end) * 0.5
	var axis := start.direction_to(end)
	var face := _facing(axis)
	var half_width := float(spec.width_m) * 0.5
	var clear := float(_layout.metadata.layout.tunnel_min_full_width_headroom_m)
	var s: float = _layout.XZ_SCALE
	_lamp(centre + Vector3.UP * 4.9, _look.gills, 3.0, 9.5 * s)
	for sign_x: float in [-1.0, 1.0]:
		var side := face.x * sign_x
		# Small floor chips OUTSIDE each mouth. Leave the whole width, not
		# merely the three tested capsule paths, open to its full 6.2 metres.
		for sign_z: float in [-1.0, 1.0]:
			var mouth := centre + (end - start) * (0.5 * sign_z)
			var foot := mouth + side * (half_width + 0.12)
			_scree(foot, axis * sign_z, 5)
			_shade(foot, 1.85, 0.48)
		for j in 5:
			var line := start.lerp(end, (j + 0.5) / 5.0)
			_shade(line + side * half_width, 2.2, 0.49)
			var socket := line + side * _rng.randf_range(0.35, 1.9)
			var hit := shell.intersect_ray(socket, Vector3.UP)
			if hit.is_empty(): continue
			var at: Vector3 = hit.position
			var drop := at.y - line.y - clear - 0.05
			if j % 2 == 0:
				_put("StalactiteRibbed", at + Vector3.UP * 0.09,
					_turn().scaled_local(Vector3(0.84, drop, 0.84)))
			else:
				_threads(shell, socket, 8, line.y + clear)
		# The torn round web bites both the sloping haunch and the roof.
		var web := centre + axis * (sign_x * 4.56) + side * (half_width * 0.61)
		var crown := shell.intersect_ray(web, Vector3.UP)
		if not crown.is_empty():
			var at: Vector3 = crown.position
			at.y = maxf(at.y - 0.16, centre.y + clear + 0.62)
			_put("Silk", at, face.scaled_local(Vector3(2.85, 1.18, 1)))
			if _area == "ossuary":
				_put("Spider", at, Basis(face.x, -axis, Vector3.UP) * 2.25, Color(0, _rng.randf(), 1, 0))


func _hang(piece: String, site: Vector3, face: Basis, width: float, drop: float) -> void:
	var socket := _roof(site)
	if not socket.is_finite(): return
	# Keep all the big pendants above even the exterior crowns of the
	# passages. Broad roots are buried farther into the angled roof skin.
	var length := minf(drop, socket.y - 10.1)
	var size_y := length / -CaveKit.formation(piece).get_aabb().position.y
	_put(piece, socket + Vector3.UP * (width * 0.18), face.scaled_local(Vector3(width, size_y, width)))


func _ceiling(pace: Callable) -> void:
	var s: float = _layout.XZ_SCALE
	for i in 24:
		var angle := TAU * i / 24.0
		var dir := Vector3.BACK.rotated(Vector3.UP, angle)
		var at := dir * _rng.randf_range(19, 28) * s
		var length := _rng.randf_range(3.0, 6.4)
		var piece := "StalactiteCarrot"
		match _area:
			"rooted":
				at = dir * _rng.randf_range(12, 23) * s
				length *= 0.72
			"gallery":
				at = dir * _rng.randf_range(9, 11) * s
				piece = "Curtain"
			"workings":
				# Two ragged seams along the guarded gaps between bridges.
				at = Vector3((i % 12 - 5.5) * 1.8 * s, 0, (7.65 if i < 12 else -7.65) * s)
				piece = "StalactiteRibbed"
				length *= 1.45
			"ring":
				at = dir * (10.0 if i % 2 == 0 else 11.6) * s
				length = 10.4 if i % 2 == 0 else 6.9
				if i % 2 == 1: piece = "Curtain"
			"ossuary":
				# Six pairs of ribs down each arm of the cross.
				at = Vector3((6 if i % 2 == 0 else -6) * s, 0, (i % 12 - 5.5) * 4.5 * s)
				if i >= 12: at = at.rotated(Vector3.UP, PI * 0.5)
				length *= 1.45
		var frame := _facing(dir)
		_hang(piece, at, frame, _rng.randf_range(1.8, 3.0), length)
		_hang("StalactiteRibbed", at + frame.x * 1.3, _turn(), 1.35, length * 0.52)
		if i % 4 == 0 or (_area == "gallery" and i % 2 == 0):
			_threads(_vault, at + dir * 2.2, 12, 10.0)
		if i % 4 == 3 and pace.is_valid(): await pace.call()


func _threads(surface: TriangleMesh, site: Vector3, count: int, bottom: float) -> void:
	for i in count:
		var at := site + Vector3(_rng.randf_range(-0.65, 0.65), 0, _rng.randf_range(-0.65, 0.65))
		var hit := surface.intersect_ray(at, Vector3.UP)
		if hit.is_empty(): continue
		var socket: Vector3 = hit.position
		var length := minf(socket.y - bottom - 0.1, _rng.randf_range(0.38, 2.75))
		if length > 0.12:
			_put("Glowworms", socket, Basis.IDENTITY, Color(length, _rng.randf(), _rng.randf(), 0))


# --- Air, light and small life ----------------------------------------------

func _light_court() -> void:
	var s: float = _layout.XZ_SCALE
	for i in 4:
		var raw_at: Vector3 = _look.pools[i]
		var at := Vector3(raw_at.x * s, raw_at.y, raw_at.z * s)
		if i % 2 == 0:
			_lamp(at, _look.key, 4.4, 19.0 * s)
			var roof := _roof(at)
			var drop := roof.y - _ground(at).y
			_put("DustShaft", roof - Vector3.UP * drop * 0.5, Basis.from_scale(Vector3(1.35, drop, 1.35)))
			# Tiny silhouettes high in the light, distinct from combat bats.
			for j in (9 if _area == "workings" else 4):
				var centre := at + Vector3.UP * _rng.randf_range(-0.2, 0.9)
				_put("Bat", centre, _turn() * 1.2, Color(1, _rng.randf(), _rng.randf(), _rng.randf_range(1.3, 2.9)))
		else:
			_lamp(at, _look.fill, 3.2, 16.0 * s)
		for j in (14 if _area == "rooted" else 6):
			var moth := at - Vector3.UP * _rng.randf_range(1.2, 3.3)
			_put("Moth", moth, _turn() * 2.45, Color(1, _rng.randf(), 1, _rng.randf_range(0.24, 0.72)))


func _lamp(at: Vector3, tint: Color, energy: float, reach: float) -> void:
	var lamp := OmniLight3D.new()
	lamp.name = "CavernLight%d" % _root.get_child_count()
	lamp.position = at
	lamp.light_color = tint
	lamp.light_energy = energy
	lamp.omni_range = reach
	lamp.shadow_enabled = false
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = clampf(reach * 0.58, 8.0, 14.0)
	lamp.distance_fade_length = 7.0
	_root.add_child(lamp)


func _air() -> Environment:
	var look: Dictionary = CaveKit.AREAS[_area]
	var air := Environment.new()
	air.background_mode = Environment.BG_COLOR
	air.background_color = look.fog
	air.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	air.ambient_light_color = look.ambient
	air.ambient_light_energy = 1.12
	air.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	air.fog_enabled = true
	air.fog_light_color = look.fog
	air.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	air.fog_density = float(look.haze) * 0.23 / _layout.XZ_SCALE
	air.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	air.tonemap_exposure = 1.12
	air.glow_enabled = false
	return air


# --- One stand per kit mesh -------------------------------------------------

func _facing(direction: Vector3) -> Basis:
	return Basis(Vector3.UP.cross(direction), Vector3.UP, direction)


func _turn() -> Basis:
	return Basis(Vector3.UP, _rng.randf_range(0.0, TAU))


func _put(piece: String, at: Vector3, basis: Basis, data := Color.WHITE) -> void:
	if not _stands.has(piece): _stands[piece] = [] as Array[Dictionary]
	_stands[piece].append({"transform": Transform3D(basis, at), "data": data})


func _upload(piece: String, entries: Array[Dictionary]) -> void:
	var mesh: Mesh
	var paint: Material
	match piece:
		"CapCluster", "CapGiant", "Shelf":
			mesh = CaveKit.flora(piece)
			paint = CaveKit.flora_material(_look.gills, 1.85)
		"Silk":
			mesh = QuadMesh.new()
			paint = CaveKit.web_material()
		"DustShaft":
			var shaft := CylinderMesh.new()
			shaft.height = 1.0
			shaft.top_radius = 1.12
			shaft.bottom_radius = 3.7
			shaft.radial_segments = 16
			shaft.cap_top = false
			shaft.cap_bottom = false
			mesh = shaft
			paint = CaveKit.shaft_material(_look.key, 1.0)
		"Glowworms":
			_animated(piece, entries, _strip(), CaveKit.glow_material(_look.gills), 3.0)
			return
		"Bat", "Moth", "Rat", "Spider":
			_animated(piece, entries, CaveKit.fauna(piece), CaveKit.fauna_material(FAUNA.find(piece)), 4.0)
			return
		_:
			mesh = CaveKit.formation(piece)
			paint = CaveKit.formation_material(_area)
	WorldScatter.cluster(_root, piece, mesh, paint, entries)


# WorldScatter uses INSTANCE_COLOR. Winged meshes need their baked vertex
# colours undisturbed, plus INSTANCE_CUSTOM and bounds for their whole path.
func _animated(piece: String, entries: Array[Dictionary], mesh: Mesh, paint: Material, travel: float) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = entries.size()
	var bounds := AABB()
	for i in entries.size():
		var pose: Transform3D = entries[i].transform
		mm.set_instance_transform(i, pose)
		mm.set_instance_custom_data(i, entries[i].data)
		var box := pose * mesh.get_aabb()
		bounds = box if i == 0 else bounds.merge(box)
	mm.custom_aabb = bounds.grow(travel)
	var stand := MultiMeshInstance3D.new()
	stand.name = piece
	stand.multimesh = mm
	stand.material_override = paint
	stand.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	stand.visibility_range_end = 42.0
	_root.add_child(stand)


# Split at the shader's bulb/thread boundary so only the head flares.
func _strip() -> ArrayMesh:
	var strip := SurfaceTool.new()
	strip.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for t: float in [0.0, 0.1199, 0.12, 0.42, 0.72, 1.0]:
		for side: float in [-0.5, 0.5]:
			strip.set_uv(Vector2(side, t))
			strip.add_vertex(Vector3(side, -t, 0))
	return strip.commit()
