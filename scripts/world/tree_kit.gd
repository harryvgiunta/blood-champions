class_name TreeKit
extends RefCounted
## Procedural, deterministic tree meshes for the stylised woodland.
##
## One bark surface and, on living trees, one canopy surface. The canopy carries
## solid leaf masses and their cutout fringe together. Vertex colour is pigment,
## not baked sunlight; UV2 holds foliage kind/phase and bend weight. Ground is y=0.
##
## Species keys consumed here: `form`, `height`, `trunk`, `crown`, `leaves`,
## `wind`, `variants`. See WorldStyle.default_trees(). Adding a species with one
## of the four forms needs no changes in this file.
##
## Budgets (triangles, trunk + leaves): broadleaf 1400, conifer 900, birch 800,
## snag 700. Branches, silhouette planes and peripheral sprays share that budget.

const BARK_UV_METRES := 2.0
const TRUNK_SIDES := 8
const BRANCH_SIDES := 5

## The trunk's own profile, as a fraction of the species' base radius at a given
## height. Every trunk is the same six-ring tube: a flare that dies out inside the
## first metre, a nearly straight lower run, then the taper to the tip. The mesh
## and the collision are both cut from these numbers, so the bark a body meets is
## the bark that is drawn - a collider built from a species table can be neither.
const TRUNK_RINGS := 6
const TRUNK_RING_CURVE := 0.94
const TRUNK_TAPER_CURVE := 0.9
const TRUNK_TIP_TAPER := 0.22
const SNAG_TIP_TAPER := 0.34
const TRUNK_FLARE := 0.24
const TRUNK_FLARE_FALLOFF := 2.4

const BUDGETS := {
	"broadleaf": 1400,
	"conifer": 900,
	"birch": 800,
	"snag": 700,
}


## Each variant has its own seed. Callers that plant only a prefix can skip
## building the remaining meshes without changing any of the planted trees.
static func build_variants(species: Dictionary, seed: int, limit: int = -1) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	fill_variants(result, species, seed, limit, Callable())
	return result


static func fill_variants(result: Array[Dictionary], species: Dictionary, seed: int,
		limit: int, pace: Callable) -> void:
	var variant_count := maxi(1, int(species.get("variants", 3)))
	if limit >= 0:
		variant_count = mini(variant_count, limit)
	for index in range(variant_count):
		if pace.is_valid():
			await pace.call()
		var rng := RandomNumberGenerator.new()
		rng.seed = seed + index * 104729
		result.append(_build_one(species, rng))


static func _build_one(species: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var form := String(species.get("form", "broadleaf"))
	var dims := _dimensions(species, rng, form)
	var trunk_data := _build_trunk(rng, dims, form)
	var trunk_mesh: ArrayMesh = trunk_data["mesh"]
	var tips: Array[Vector3] = trunk_data["tips"]
	var leaves_mesh: ArrayMesh = null
	match form:
		"conifer":
			leaves_mesh = _conifer_leaves(species, rng, dims)
		"birch", "broadleaf":
			leaves_mesh = _deciduous_leaves(species, rng, dims, tips, form == "birch")
		"snag":
			# Dead trees stay bare: the texture contract has no snag foliage, and
			# the bare branch silhouette is the point of the form.
			leaves_mesh = null
		_:
			leaves_mesh = _deciduous_leaves(species, rng, dims, tips, false)

	var box: AABB = trunk_mesh.get_aabb()
	if leaves_mesh != null:
		box = box.merge(leaves_mesh.get_aabb())
	var height := maxf(box.end.y, 0.1)
	var radius := maxf(maxf(absf(box.position.x), absf(box.end.x)), maxf(absf(box.position.z), absf(box.end.z)))
	return {
		"trunk": trunk_mesh,
		"leaves": leaves_mesh,
		"height": height,
		"radius": maxf(radius, 0.1),
		# The tube's own numbers, kept beside the mesh: `radius` above is the whole
		# trunk mesh's box, which carries the branch tips out to the crown and says
		# nothing about where the bark is. Trunk collision and its planting rule
		# read these instead.
		"base_radius": float(dims["base_radius"]),
		"trunk_height": float(dims["trunk_height"]),
		"form": form,
		"bark": String(species.get("bark", "bark_oak")),
		"leaves_texture": String(species.get("leaves", "")),
		"wind": species.get("wind", Vector2(0.15, 1.0)),
	}


## The flare the trunk's first rings are built with: widest at the ground, gone
## inside the first metre.
static func _ring_flare(y: float) -> float:
	return 1.0 + TRUNK_FLARE * exp(-y * TRUNK_FLARE_FALLOFF)


## How far the trunk has closed in at ring `t` (0 at the ground, 1 at the tip).
static func _ring_taper(t: float, form: String) -> float:
	return lerpf(1.0, SNAG_TIP_TAPER if form == "snag" else TRUNK_TIP_TAPER,
		pow(t, TRUNK_TAPER_CURVE))


## Where ring `index`'s vertices sit above the tree's own origin.
static func _ring_height(index: int, trunk_height: float) -> float:
	if index <= 0:
		return 0.0
	return trunk_height * pow(float(index) / float(TRUNK_RINGS - 1), TRUNK_RING_CURVE)


## The radius of the drawn trunk at local height `y`, in the mesh's own units.
##
## The tube is a straight run between its ring vertices, so this is the surface the
## bark shows. It is what a collider and a planting rule have to ask, because the
## species table's `trunk` is the taper before the flare, and a trunk mesh's own
## box is the branch tips.
static func trunk_radius_at(variant: Dictionary, y: float) -> float:
	var trunk_height := float(variant.get("trunk_height", 0.0))
	var base_radius := float(variant.get("base_radius", 0.0))
	if trunk_height <= 0.0 or base_radius <= 0.0:
		return 0.0
	var form := String(variant.get("form", "broadleaf"))
	y = clampf(y, 0.0, trunk_height)
	var low_y := 0.0
	var low_radius := base_radius * _ring_taper(0.0, form) * _ring_flare(0.0)
	for index in range(1, TRUNK_RINGS):
		var high_y := _ring_height(index, trunk_height)
		var high_radius := base_radius * _ring_taper(float(index) / float(TRUNK_RINGS - 1), form) \
			* _ring_flare(high_y)
		if y <= high_y:
			return lerpf(low_radius, high_radius, (y - low_y) / maxf(high_y - low_y, 0.000001))
		low_y = high_y
		low_radius = high_radius
	return low_radius


## The bark's footprint on the ground, scaled: the number a planting rule keeps off
## the walked line and a path steers around.
static func trunk_footprint(variant: Dictionary, scale: float) -> float:
	return trunk_radius_at(variant, 0.0) * scale


## Horizontal reach of the sculpted surface root buttresses at this scale.
static func root_spread(variant: Dictionary, scale: float) -> float:
	return maxf(1.35, float(variant.get("base_radius", 0.35)) * 3.25 * scale)


## The bark a body meets, as collision: one cylinder on the trunk's own footprint.
##
## The species table's taper is the tube *before* its flare, and a trunk mesh's own
## box is the branch tips out at the crown - a collider cut from either is not the
## tree. The nominal radius let a body's boots stand inside the flare (an ironoak's
## bark is a fifth wider at the ground than its taper says) and on the lane the box
## made every ironoak a two-metre invisible pillar with a tree painted in the middle
## of it. Use the bark's widest drawn ring for the standing capsule instead.
static func add_trunk_solids(parent: Node3D, at: Vector3, variant: Dictionary, scale: float) -> void:
	var top := float(variant.get("trunk_height", 0.0)) * scale
	if parent == null or top <= 0.0:
		return
	_trunk_solid(parent, at + Vector3(0.0, top * 0.5, 0.0), trunk_footprint(variant, scale), top)


static func _trunk_solid(parent: Node3D, centre: Vector3, radius: float, height: float) -> void:
	var shape := CylinderShape3D.new()
	shape.radius = maxf(radius, 0.02)
	shape.height = maxf(height, 0.05)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = centre
	parent.add_child(collision)


static func _dimensions(species: Dictionary, rng: RandomNumberGenerator, form: String) -> Dictionary:
	var height_range: Vector2 = species.get("height", Vector2(8.0, 12.0))
	var height := rng.randf_range(height_range.x, height_range.y)
	var trunk_spec: Vector2 = species.get("trunk", Vector2(0.04, 0.62))
	var crown_spec: Vector2 = species.get("crown", Vector2(0.28, 0.5))
	var base_radius := maxf(0.09, height * trunk_spec.x)
	var trunk_height := height * clampf(trunk_spec.y, 0.25, 1.0)
	var crown_radius := maxf(0.5, height * crown_spec.x)
	var crown_height := height * clampf(crown_spec.y, 0.12, 0.95)
	# Slight lean keeps a forest from looking extruded; the top displaces by at
	# most ~2% of the tree height.
	var lean := Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)) * height * 0.018
	return {
		"height": height,
		"trunk_height": trunk_height,
		"base_radius": base_radius,
		"crown_radius": crown_radius,
		"crown_height": crown_height,
		"crown_base": height - crown_height,
		"lean": lean,
	}


static func _build_trunk(rng: RandomNumberGenerator, dims: Dictionary, form: String) -> Dictionary:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var height: float = dims["height"]
	var trunk_height: float = dims["trunk_height"]
	var base_radius: float = dims["base_radius"]
	var crown_radius: float = dims["crown_radius"]
	var crown_height: float = dims["crown_height"]
	var crown_base: float = dims["crown_base"]

	# Subterranean root collar + six trunk rings: extends 1.15 m below ground so
	# trunks seated on sloped woodland hillsides never hover or show an open base.
	var path := PackedVector3Array()
	var radii := PackedFloat32Array()
	path.append(Vector3(0.0, -1.15, 0.0))
	radii.append(base_radius * (1.0 + TRUNK_FLARE) * 1.38)
	for ring_index in range(TRUNK_RINGS):
		var t := float(ring_index) / float(TRUNK_RINGS - 1)
		var y := _ring_height(ring_index, trunk_height)
		path.append(_spine_at(y, dims))
		radii.append(base_radius * _ring_taper(t, form) * _ring_flare(y))
	# Deadwood is grey heartwood between peat-brown bark strips, not birch white.
	var bark := Color("897b65") if form == "snag" else Color.WHITE
	_add_tube(st, path, radii, TRUNK_SIDES, true, BARK_UV_METRES, bark, true)
	# Sculpted gnarled surface root buttresses gripping outward into earth.
	_add_roots(st, rng, base_radius, form, bark)
	var tips: Array[Vector3] = []
	var rotation := rng.randf_range(0.0, TAU)
	var count := 3 if form == "birch" else rng.randi_range(4, 5)
	if form == "conifer":
		# The swept needle fans grow directly from the full-height leader. No
		# naked spikes through the first skirt and no hidden interior branches.
		count = 0
	for i in count:
		var angle := rotation + TAU * i / float(count) + rng.randf_range(-0.20, 0.20)
		var ray := Vector3(cos(angle), 0.0, sin(angle))
		var side := Vector3(-ray.z, 0.0, ray.x)
		var level := (float(i) + rng.randf_range(0.1, 0.8)) / float(count)
		var start := _spine_at(trunk_height * lerpf(0.57, 0.94, level), dims)
		var end_y := crown_base + crown_height * lerpf(0.24, 0.54, level)
		var reach := crown_radius * rng.randf_range(0.47, 0.66)
		var radius := base_radius * lerpf(0.50, 0.28, level)
		if form == "snag":
			start = _spine_at(trunk_height * lerpf(0.32, 0.86, level), dims)
			reach = height * rng.randf_range(0.12, 0.24) * (1.0 - 0.28 * level)
			end_y = minf(height * 0.95, start.y + reach * rng.randf_range(0.40, 1.1))
		var end := _spine_at(end_y, dims) + ray * reach
		# A load-bearing elbow then a rising fork, rather than a straight cone.
		var elbow := start.lerp(end, 0.48) + side * reach * rng.randf_range(-0.19, 0.19)
		elbow.y = lerpf(start.y, end_y, 0.24)
		var split := elbow.lerp(end, 0.57) + side * reach * 0.13
		_add_tube(st, PackedVector3Array([start, elbow, split, end]),
			PackedFloat32Array([radius, radius * 0.76, radius * 0.46, radius * 0.22]),
			BRANCH_SIDES, true, BARK_UV_METRES, bark)
		tips.append(end)
		if form == "snag":
			var hook := elbow + (ray * 0.23 - side * 0.43) * reach + Vector3.UP * reach * 0.50
			var break_at := hook + (side * -0.20 + Vector3.UP * 0.11) * reach
			break_at.y = minf(break_at.y, height * 0.97)
			_add_tube(st, PackedVector3Array([elbow, hook, break_at]),
				PackedFloat32Array([radius * 0.65, radius * 0.38, radius * 0.24]),
				4, true, BARK_UV_METRES, bark)
	if form == "snag":
		# The snapped leader is split along the grain, with two unequal lips.
		var tip := path[-1]
		var grain := Vector3(cos(rotation), 0.0, sin(rotation))
		for i in 2:
			var offset := grain * radii[-1] * (0.39 if i == 0 else -0.51)
			var lip := tip + offset * 2.2
			lip.y = lerpf(trunk_height, height, 0.94 if i == 0 else 0.46)
			_add_tube(st, PackedVector3Array([tip + offset - Vector3.UP * base_radius * 0.25, lip]),
				PackedFloat32Array([radii[-1] * 0.66, radii[-1] * 0.25]), 4, true,
				BARK_UV_METRES, Color("aea184"))
	elif form != "conifer":
		# Hide the flat trunk cap inside a living leader that actually meets the
		# central lobe (on rowan the nominal trunk stops low in its crown).
		var end := _spine_at(crown_base + crown_height * 0.63, dims)
		var crook := path[-1].lerp(end, 0.48) + Vector3(cos(rotation), 0, sin(rotation)) * base_radius * 0.7
		_add_tube(st, PackedVector3Array([path[-2].lerp(path[-1], 0.7), crook, end]),
			PackedFloat32Array([radii[-1] * 1.23, radii[-1] * 0.74, radii[-1] * 0.32]),
			BRANCH_SIDES, true, BARK_UV_METRES, bark)

	# Bark uses a normal map, so trunks/branches need tangents. UVs are already
	# present on every vertex; generate_tangents() keeps them untouched.
	st.generate_tangents()
	# Share identical tube corners across triangles in each instanced trunk.
	# Index *after* MikkTSpace so bark seams with different tangents stay split.
	st.index()
	return {"mesh": st.commit(), "tips": tips}


## The tips of the scaffold own the side crowns. A high overlapping leader ties
## them together, so even from underneath there is a ceiling, not a cloud of cards.
static func _deciduous_leaves(species: Dictionary, rng: RandomNumberGenerator, dims: Dictionary,
		tips: Array[Vector3], birch: bool) -> ArrayMesh:
	var atlas := String(species.get("leaves", ""))
	if atlas.is_empty():
		return null
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h: float = dims.height
	var r: float = dims.crown_radius
	var depth: float = dims.crown_height
	var flex := 1.0 / h
	var old_leaf := Color("56774e")
	var new_leaf := Color("92aa5c")
	if birch:
		old_leaf = Color("7c995b")
		new_leaf = Color("b4bd6c")
	elif atlas == "leaves_amber":
		old_leaf = Color("ac7546")
		new_leaf = Color("ddb45e")
	var lead := _spine_at(h - depth * 0.40, dims)
	_lobe(st, rng, atlas, lead, r * (0.56 if birch else 0.71), depth * 0.40,
		old_leaf.lerp(new_leaf, 0.49), new_leaf, flex, birch)
	for i in tips.size():
		var tip := tips[i]
		var ray := (tip - _spine_at(tip.y, dims)).normalized()
		var side := Vector3(-ray.z, 0.0, ray.x)
		var size := r * rng.randf_range(0.49, 0.64)
		var colour := old_leaf.lerp(new_leaf, rng.randf_range(0.08, 0.46))
		_lobe(st, rng, atlas, tip, size, depth * (0.29 if birch else 0.27),
			colour, new_leaf, flex, birch)
		# A secondary fan slips below and beside the main mass, never detached.
		if i % 2 == 0:
			var low := tip + size * (ray * 0.44 + side * 0.48 - Vector3.UP * 0.21)
			_lobe(st, rng, atlas, low, size * 0.72, depth * (0.16 if birch else 0.13),
				colour, new_leaf, flex, birch)
	st.index()
	return st.commit()


## A lobe has a sloped cap, an irregular shoulder, and a closed undercut skirt.
## Real sprays project through the lip; alpha never punches holes in its bulk.
static func _lobe(st: SurfaceTool, rng: RandomNumberGenerator, atlas: String, center: Vector3,
		radius: float, lift: float, pigment: Color, flush: Color, flex: float, birch: bool) -> void:
	var n := 7 if birch else 9
	var phase := rng.randf_range(0.0, TAU)
	var axis := Vector3(cos(phase), 0, sin(phase))
	var tilt := radius * rng.randf_range(-0.18, 0.18)
	var top := center + Vector3.UP * lift + axis * tilt
	var bottom := center - Vector3.UP * lift * (0.82 if birch else 0.62) - axis * tilt
	var shoulders := PackedVector3Array()
	var rims := PackedVector3Array()
	for i in n:
		var angle := phase + TAU * i / float(n) + rng.randf_range(-0.09, 0.09)
		var radial := Vector3(cos(angle), 0, sin(angle))
		var stretch := radial * (0.88 if birch else 1.0) + axis * (0.20 * radial.dot(axis))
		rims.append(center + stretch * radius * rng.randf_range(0.81, 1.06)
			+ Vector3.UP * lift * rng.randf_range(-0.28, 0.13))
		shoulders.append(center + stretch * radius * rng.randf_range(0.47, 0.72) + axis * tilt
			+ Vector3.UP * lift * rng.randf_range(0.56, 0.77))
	var cells := TextureLibrary.cell_count(atlas)
	for i in n:
		var j := (i + 1) % n
		var cell := TextureLibrary.atlas_cell(atlas, rng.randi_range(0, cells - 1))
		var lip := rims[i].lerp(rims[j], 0.43)
		var face := Vector3(lip.x - center.x, 0, lip.z - center.z).normalized()
		var shoulder := (face + Vector3.UP * 0.68).normalized()
		var young := pigment.lerp(flush, rng.randf_range(0.14, 0.36))
		_leaf_panel(st, top, shoulders[i], shoulders[j], shoulder, cell, young, flex)
		_leaf_panel(st, shoulders[i], rims[i], rims[j], shoulder, cell, pigment, flex)
		_leaf_panel(st, shoulders[i], rims[j], shoulders[j], shoulder, cell, pigment, flex)
		_leaf_panel(st, rims[i], bottom, rims[j], (face - Vector3.UP).normalized(), cell, pigment, flex)
		# A shingled edge: some sprays lie across the cap; others hang past the
		# rim. Their inner half stays inside the supporting plane as it sways.
		var crosswise := Vector3(-face.z, 0, face.x)
		var sweep := face * (0.79 if birch else 0.67) - Vector3.UP * (0.61 if birch else 0.74)
		var size := radius * rng.randf_range(0.38, 0.57)
		var at := lip + sweep * size * 0.17
		_add_card(st, at, crosswise, sweep, size, size * (1.24 if birch else 0.83), cell,
			Color.WHITE, Color.WHITE, Vector2(0, _bend(at, flex)))
		if i % 2 == 0:
			at = shoulders[i].lerp(rims[j], 0.48) + shoulder * size * 0.10
			_add_card(st, at, crosswise, sweep, size * 0.86, size * 0.74, cell,
				Color.WHITE, Color.WHITE, Vector2(0, _bend(at, flex)))


## A whorl is a continuous pleated mantle: ridges descend from the leader into
## forked fans and turn under at the last needles. Offset the valleys at each
## level so sky comes between the boughs, not through the stem.
static func _conifer_leaves(species: Dictionary, rng: RandomNumberGenerator, dims: Dictionary) -> ArrayMesh:
	var atlas := String(species.get("leaves", ""))
	if atlas.is_empty():
		return null
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h: float = dims.height
	var r: float = dims.crown_radius
	var depth: float = dims.crown_height
	var count := 6
	var step := depth / float(count + 1)
	var phase := rng.randf_range(0, TAU)
	var cells := TextureLibrary.cell_count(atlas)
	for level in count:
		var y := float(dims.crown_base) + step * level
		var center := _spine_at(y, dims)
		var peak := _spine_at(minf(y + step * 2.30, h), dims)
		var hub := center + Vector3.UP * step * 0.55
		var radius := r * pow(1.0 - float(level) / count, 0.84)
		var fans := 8 - floori(level * 0.60)
		phase += rng.randf_range(0.36, 0.81)
		var valleys := PackedVector3Array()
		for i in fans:
			var angle := phase + TAU * i / float(fans)
			valleys.append(center + Vector3(cos(angle), 0, sin(angle)) * radius * rng.randf_range(0.49, 0.68)
				+ Vector3.UP * step * rng.randf_range(0.35, 0.64))
		for i in fans:
			var left := valleys[i]
			var right := valleys[(i + 1) % fans]
			var angle := phase + TAU * (i + rng.randf_range(0.39, 0.61)) / float(fans)
			var face := Vector3(cos(angle), 0, sin(angle))
			var crosswise := Vector3(-face.z, 0, face.x)
			var ridge := center + face * radius * 0.59 + Vector3.UP * step * rng.randf_range(0.80, 1.08)
			var tip := center + face * radius * rng.randf_range(0.88, 1.08) + Vector3.UP * step * rng.randf_range(-0.12, 0.18)
			var cell := TextureLibrary.atlas_cell(atlas, rng.randi_range(0, cells - 1))
			var col := Color("466b5c").lerp(Color("76965e"), rng.randf_range(0.12, 0.65))
			var up := (face + Vector3.UP).normalized()
			_leaf_panel(st, peak, left, ridge, up, cell, col, 1.0 / h)
			_leaf_panel(st, peak, ridge, right, up, cell, col, 1.0 / h)
			_leaf_panel(st, ridge, left, tip, up, cell, col, 1.0 / h)
			_leaf_panel(st, ridge, tip, right, up, cell, col, 1.0 / h)
			_leaf_panel(st, hub, left, tip, Vector3.DOWN, cell, col, 1.0 / h)
			_leaf_panel(st, hub, tip, right, Vector3.DOWN, cell, col, 1.0 / h)
			var sweep := (face * 0.69 - Vector3.UP * 0.72).normalized()
			var width := radius * PI / float(fans)
			var at := ridge.lerp(tip, 0.80) + Vector3.UP * width * 0.14
			_add_card(st, at, crosswise, sweep, width, minf(step * 0.76, radius * 0.56), cell,
				Color.WHITE, Color.WHITE, Vector2(0, _bend(at, 1.0 / h)))
	st.index()
	return st.commit()


static func _bend(p: Vector3, inverse_height: float) -> float:
	return clampf((p.y * inverse_height - 0.22) * 1.18, 0.0, 1.0)


## Each flat brush-plane keeps its fold but takes some of its normal from the
## bough as a whole. UV2.x=2 distinguishes opaque pigment from cutout sprays
## (and from BushKit/ground foliage, whose phase stays in [0,1]).
static func _leaf_panel(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, outward: Vector3,
		cell: Rect2, pigment: Color, flex: float) -> void:
	var n := (b - a).cross(c - a).normalized()
	if n.dot(outward) < 0.0:
		n = -n
	n = n.lerp(outward, 0.32).normalized()
	_add_triangle(st, a, b, c, n, n, n, cell.position + cell.size * Vector2(0.50, 0.02),
		cell.position + cell.size * Vector2(0.01, 0.94), cell.end,
		Vector2(2, _bend(a, flex)), Vector2(2, _bend(b, flex)), Vector2(2, _bend(c, flex)),
		pigment, pigment, pigment)


static func _add_card(st: SurfaceTool, center: Vector3, right: Vector3, up: Vector3,
		half_width: float, half_height: float, cell: Rect2,
		top_colour: Color, bottom_colour: Color, wind_uv: Vector2) -> void:
	var normal := right.cross(up)
	if normal.length_squared() < 1e-10:
		return
	normal = normal.normalized()
	var p0 := center - right * half_width - up * half_height
	var p1 := center + right * half_width - up * half_height
	var p2 := center + right * half_width + up * half_height
	var p3 := center - right * half_width + up * half_height
	var u0 := cell.position.x
	var u1 := cell.end.x
	var v0 := cell.position.y
	var v1 := cell.end.y
	# UV v grows downward in the atlas; bottom corners use v1.
	_add_triangle(st, p0, p1, p2, normal, normal, normal,
		Vector2(u0, v1), Vector2(u1, v1), Vector2(u1, v0),
		wind_uv, wind_uv, wind_uv, bottom_colour, bottom_colour, top_colour)
	_add_triangle(st, p0, p2, p3, normal, normal, normal,
		Vector2(u0, v1), Vector2(u1, v0), Vector2(u0, v0),
		wind_uv, wind_uv, wind_uv, bottom_colour, top_colour, top_colour)


## Emits a triangle with Godot's clockwise front-face convention: the emitted
## winding is chosen so the face is visible from the side its hand-authored
## normal points toward. Degenerate triangles are dropped.
static func _add_triangle(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3,
		n0: Vector3, n1: Vector3, n2: Vector3,
		uv0: Vector2, uv1: Vector2, uv2: Vector2,
		w0: Vector2, w1: Vector2, w2: Vector2,
		c0: Color, c1: Color, c2: Color) -> void:
	var face := (p1 - p0).cross(p2 - p0)
	if face.length_squared() < 1e-12:
		return
	if face.dot(n0) > 0.0:
		var tp := p1
		p1 = p2
		p2 = tp
		var tn := n1
		n1 = n2
		n2 = tn
		var tuv := uv1
		uv1 = uv2
		uv2 = tuv
		var tw := w1
		w1 = w2
		w2 = tw
		var tc := c1
		c1 = c2
		c2 = tc
	_vertex(st, p0, n0, uv0, w0, c0)
	_vertex(st, p1, n1, uv1, w1, c1)
	_vertex(st, p2, n2, uv2, w2, c2)


static func _vertex(st: SurfaceTool, point: Vector3, normal: Vector3, uv: Vector2, wind_uv: Vector2, colour: Color) -> void:
	st.set_normal(normal if normal.length_squared() > 1e-12 else Vector3.UP)
	st.set_uv(uv)
	st.set_uv2(wind_uv)
	st.set_color(colour)
	st.add_vertex(point)


## Tapered tube through `path`. Rings are built on stable tangent frames, UVs run
## once around and every 2 m along the tube, normals are radial. `cap_end` fans
## the tip closed so bark never shows a see-through hole.
static func _add_tube(st: SurfaceTool, path: PackedVector3Array, radii: PackedFloat32Array,
		sides: int, cap_end: bool, uv_metres: float, colour: Color, earth_stain: bool = false) -> void:
	var ring_count := path.size()
	if ring_count < 2 or radii.size() != ring_count or sides < 3:
		return
	var distance := PackedFloat32Array()
	distance.resize(ring_count)
	distance[0] = 0.0
	for index in range(1, ring_count):
		distance[index] = distance[index - 1] + path[index].distance_to(path[index - 1])

	var rings: Array = []
	var ring_normals: Array = []
	var ring_uvs: Array = []
	var tangents: Array[Vector3] = []
	for index in range(ring_count):
		var tangent: Vector3
		if index == 0:
			tangent = path[1] - path[0]
		elif index == ring_count - 1:
			tangent = path[index] - path[index - 1]
		else:
			tangent = path[index + 1] - path[index - 1]
		tangent = _safe_normal(tangent, Vector3.UP)
		tangents.append(tangent)
		var reference := Vector3.UP
		if absf(tangent.dot(reference)) > 0.95:
			reference = Vector3.RIGHT
		var right := _safe_normal(tangent.cross(reference), Vector3.RIGHT)
		var up := _safe_normal(right.cross(tangent), Vector3.UP)
		var ring := PackedVector3Array()
		var normals := PackedVector3Array()
		var uvs := PackedVector2Array()
		for side in range(sides + 1):
			var angle := TAU * float(side) / float(sides)
			var radial := right * cos(angle) + up * sin(angle)
			ring.append(path[index] + radial * radii[index])
			normals.append(radial.normalized())
			uvs.append(Vector2(float(side) / float(sides), distance[index] / uv_metres))
		rings.append(ring)
		ring_normals.append(normals)
		ring_uvs.append(uvs)

	var zero_wind := Vector2.ZERO
	for index in range(ring_count - 1):
		var ring_a: PackedVector3Array = rings[index]
		var ring_b: PackedVector3Array = rings[index + 1]
		var normals_a: PackedVector3Array = ring_normals[index]
		var normals_b: PackedVector3Array = ring_normals[index + 1]
		var uvs_a: PackedVector2Array = ring_uvs[index]
		var uvs_b: PackedVector2Array = ring_uvs[index + 1]
		for side in range(sides):
			var next := side + 1
			var a0 := ring_a[side]
			var a1 := ring_a[next]
			var b0 := ring_b[side]
			var b1 := ring_b[next]
			var ca0 := _stain_colour(colour, a0.y) if earth_stain else colour
			var ca1 := _stain_colour(colour, a1.y) if earth_stain else colour
			var cb0 := _stain_colour(colour, b0.y) if earth_stain else colour
			var cb1 := _stain_colour(colour, b1.y) if earth_stain else colour
			_add_triangle(st, a0, a1, b0, normals_a[side], normals_a[next], normals_b[side],
				uvs_a[side], uvs_a[next], uvs_b[side],
				zero_wind, zero_wind, zero_wind, ca0, ca1, cb0)
			_add_triangle(st, a1, b1, b0, normals_a[next], normals_b[next], normals_b[side],
				uvs_a[next], uvs_b[next], uvs_b[side],
				zero_wind, zero_wind, zero_wind, ca1, cb1, cb0)

	if cap_end:
		var last_ring: PackedVector3Array = rings[ring_count - 1]
		var last_uvs: PackedVector2Array = ring_uvs[ring_count - 1]
		var center := path[ring_count - 1]
		var tangent := tangents[ring_count - 1]
		var center_uv := Vector2(0.5, distance[ring_count - 1] / uv_metres)
		for side in range(sides):
			var next := side + 1
			_add_triangle(st, center, last_ring[side], last_ring[next],
				tangent, tangent, tangent,
				center_uv, last_uvs[side], last_uvs[next],
				zero_wind, zero_wind, zero_wind, colour, colour, colour)


static func _stain_colour(base: Color, y: float) -> Color:
	if y >= 1.45:
		return base
	var t := clampf((y - 0.05) / 1.40, 0.0, 1.0)
	var damp := Color(base.r * 0.54, base.g * 0.56, base.b * 0.44, base.a)
	return damp.lerp(base, smoothstep(0.0, 1.0, t))


static func _add_roots(st: SurfaceTool, rng: RandomNumberGenerator, base_radius: float,
		form: String, bark: Color) -> void:
	var root_count := 5 if form == "broadleaf" else 4
	var phase := rng.randf_range(0.0, TAU)
	var reach_lo := 2.1 if form == "broadleaf" else (1.85 if form == "conifer" else 1.95)
	var reach_hi := 2.95 if form == "broadleaf" else (2.55 if form == "conifer" else 2.70)
	var start_hi := 0.88 if form == "broadleaf" else (0.68 if form == "conifer" else 0.58)
	for i in root_count:
		var ang := phase + TAU * float(i) / float(root_count) + rng.randf_range(-0.24, 0.24)
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var side := Vector3(-dir.z, 0.0, dir.x)
		var reach := base_radius * rng.randf_range(reach_lo, reach_hi)
		var bend := side * reach * rng.randf_range(-0.20, 0.20)
		var y0 := clampf(base_radius * rng.randf_range(1.10, 1.75), 0.34, start_hi)
		var p0 := dir * (base_radius * 0.42) + Vector3(0.0, y0, 0.0)
		var p1 := dir * (base_radius * 1.08 + reach * 0.22) + bend * 0.45 + Vector3(0.0, y0 * 0.28, 0.0)
		var p2 := dir * (reach * 0.84) + bend + Vector3(0.0, rng.randf_range(-0.10, 0.02), 0.0)
		var p3 := dir * (reach * 1.08) + bend * 1.12 + Vector3(0.0, -1.28, 0.0)
		var r0 := base_radius * rng.randf_range(0.48, 0.60)
		_add_tube(st, PackedVector3Array([p0, p1, p2, p3]),
			PackedFloat32Array([r0, r0 * 0.72, r0 * 0.42, r0 * 0.16]),
			5, true, BARK_UV_METRES, bark.darkened(0.08), true)


static func _spine_at(y: float, dims: Dictionary) -> Vector3:
	var height: float = dims["height"]
	var lean: Vector2 = dims["lean"]
	var t := clampf(y / maxf(height, 0.001), 0.0, 1.0)
	var curve := pow(t, 1.6)
	return Vector3(lean.x * curve, y, lean.y * curve)


static func _safe_normal(value: Vector3, fallback: Vector3) -> Vector3:
	if value.length_squared() < 1e-12:
		return fallback
	return value.normalized()
