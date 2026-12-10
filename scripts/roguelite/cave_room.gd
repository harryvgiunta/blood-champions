class_name CaveRoom
extends Node3D
## One chamber of the Weeping Hollow: the room the Hollow Beneath is fought in.
##
## The Hollow authors the cave. `cave_plan.gd` names every room it is dug from -
## the watchers' den, the drowned gallery, the ossuary, the pale garden, the black
## mere, the bone chapel, the rooted hall, the old workings, the demons' ring and
## Gorehorn's lair - and the rooms are drawn by the floor surface
## (`cave_floor.gd`), the rock skin (`cave_rock.gd`) and the dressing
## (`cave_dressing.gd`). This node builds **one** of them, exactly as the floor
## plan lays it, and nothing else: the room's own ground, the rock nearest it on
## every side, the vaulted roof over it, the dripstone and breakdown grown in it,
## the lights the plan hangs and the props it stands. It is the same cave the
## Hollow's floor would have been; the island just uses it for a fight.
##
## The run walks one room, not eleven areas, so the ways out of the chamber are
## shut: the rock of the walls is drawn straight on across every opening the plan
## cut (`Rock.skin(index, true)`), a collision of the room's own keeps a body from
## walking out through one, and the rubble that came down with it lies at its foot.
## The chamber reads as what it is - a hall whose ways on collapsed - and the fight
## has nowhere to go but into itself.
##
## The room stands at its parent's origin, with its own floor's middle on it: the
## plan's coordinates are offsets inside `_node`, so the floor, the skin, the props
## and a body's post are authored at the plan's coordinates and never moved by
## hand. The stage asks this node for every point it needs (`party_posts`,
## `crowd_ground`, `reward_local`, `gate_local`), so the run never has to know the
## plan.

const Layout = preload("res://scripts/world/cave_plan.gd")
const Floor = preload("res://scripts/world/cave_floor.gd")
const Rock = preload("res://scripts/world/cave_rock.gd")
const Dressing = preload("res://scripts/world/cave_dressing.gd")
const CaveKit = preload("res://scripts/world/cave_kit.gd")
const VillageKit = preload("res://scripts/world/village_kit.gd")
const Relief = preload("res://scripts/world/stage_relief.gd")
const FormationData = preload("res://scripts/world/cave_formation_data.gd")
const Footprints = preload("res://scripts/roguelite/spawn_footprints.gd")

## The lift every body in the world is spawned clear of its ground by.
const SPAWN_LIFT := 0.12
## How far apart the bodies of one line stand, at most; and the closest the line
## may be squeezed in a narrow room.
const SPREAD := 4.4
const TIGHT := 1.9
## How far in from the rock a body's post stands, and how close two posts may be.
const WALL_MARGIN := 2.2
const POST_GAP := 1.9
## The floor a body wants past the end of its own line to circle round it.
const CIRCLE := 2.4
## The smallest a room may be across either way to hold a fight: the party's own
## line (three bodies at `SPREAD`), the wall margin at both ends of it, and a
## stride of floor past each end to circle round. Narrower than this and the
## room is a passage the plan cut as an apse or a niche - the apses are six
## metres across - and a party landing in one has its line against the rock with
## the gates on top of its own posts.
const MIN_SIDE := SPREAD * 2.0 + WALL_MARGIN * 2.0 + CIRCLE * 2.0
## How far a post keeps off anything already standing in the room - the dripstone
## that stops a body, a light, a prop, a way out.
const STOP_CLEARANCE := 0.9
## The gap a reward prop keeps from another prop and from the room's own stone,
## and the gap a gate keeps, in metres.
const PROP_GAP := 2.8
const GATE_GAP := 3.8
## How far behind the party's own line a gate stands and how far off it the two
## flanking gates stand, before the room's own width narrows them.
const GATE_BACK := 3.0
const GATE_FLANK := 4.0
## How thick the collision that shuts a way out stands, and how far it runs past
## the opening's jambs.
const SEAL_THICK := 1.0
const SEAL_JAMB := 1.2
## How far from the room's middle a line stands, along its long axis. The fight
## opens at a distance the room does not decide: a hall the size of the lair would
## put the two lines forty metres apart - ten seconds of walking before anybody is
## in reach - and a chamber the size of the apse would put them in each other's
## faces. So a line stands a share of the room's length out, floored and capped
## here.
const LINE_NEAR := 6.0
const LINE_REACH := 15.0
## Every room's rock, formations, lights and props are grown from the plan and the
## room's own index (`cave_dressing.gd`); the chamber's lights and props are drawn
## from this seed, the way the plan draws them.
const SEED := 6607
## How far the chamber's raised ground keeps off the middle of anything the plan
## stands in the room. The plan's own keep-out radii are the *crowd's* - a body
## keeps `CROWD_CLEAR` off a prop's whole footprint - and the plan's fixtures are
## drawn at the floor's size, so a keeper's blood ring is a disc twenty-four metres
## across and a pool is half a hall. A terrace is stone laid on the floor: it may
## be built to the edge of a pool or across a ring of old blood, it may not be
## built on top of the thing standing there. So the clearance is the fixture's own
## middle and a stride, not its extent.
const FIXTURE_CLEAR := 4.0

## Plan-space wall boxes, not bodies. Only indexed by the authored room whose
## neighbours determine its ring: a new seed or lift cannot add an entry.
static var _wall_rings: Dictionary[int, Array] = {}
## Keep the last mounted stand warm across a teardown, not every room in the plan.
static var _last_stand: FormationData

## The room this chamber was built from (`Layout.ROOMS` id), or "".
var room_id := ""
## The area of the floor it belongs to (`Layout.AREAS` key).
var area := ""
## The room's index in `Layout.ROOMS`, or -1.
var index := -1
## The camera's air while the eye is in here, over the world's own sky.
var environment: Environment = null

## The room in the cave's frame: where the plan cut it.
var _rect := Rect2()
var _inner := Rect2()
## The room's middle on the floor: how far the plan's frame is from this node's.
var _offset := Vector3.ZERO
## Everything the room draws, in the plan's frame.
var _node: Node3D = null
## The rock the room is cut into: its colliders.
var _solids: StaticBody3D = null
## What no post may stand on: `[point, radius]` (cave x/z) for the ways out and
## everything the plan stands in the room.
var _keep_out: Array = []
## What already stops a body in the room: `[at, radius, tall]` for every formation
## grown tall enough to stop one.
var _stops: Array = []
var _spawn_solids := Footprints.new() # Same plan frame as the built colliders.
## The chamber's own raised ground - the terraces, the span between them and the
## plinths up to them (`stage_relief.gd`) - as `[point, radius]` in the plan's
## frame that no post, prop or gate may be put inside.
var _relief: Array = []
## Which of the Hollow's four variations this chamber was stood as: the layout its
## raised ground is built in (`stage_relief.LAYOUTS`).
var _relief_layout := "gallery"
## The party's line in the plan's frame, and the two axes of the room's own
## crossing: `_inward` runs from that line to the middle, `_across` picks the
## other side of it.
var _party_line := Vector2.ZERO
var _inward := Vector2(0.0, 1.0)
var _across := Vector2(1.0, 0.0)
var _rng := RandomNumberGenerator.new()
var _stone_stand: Dressing.FormationStand
var _prepared: FormationData
## A phase with a void interface records whether its checkpoint cancelled it.
var _build_pace := Callable()
var _phase_ok := true


## Divert only the imported breakdown/dripstone from the prop builder. The
## pool kerb, water, fungi and timber keep their own materials and bounds.
class RoomProp extends VillageKit.Structure:
	var stone: Material
	var stand: Dressing.FormationStand

	func add(mesh: Mesh, local: Transform3D, material: Material) -> void:
		if material == stone:
			if stand != null: # otherwise already in the prepared cell
				stand.add(mesh, base * group * local, material)
		else:
			super.add(mesh, local, material)


# --- the plan -------------------------------------------------------------------

## Every room of the Hollow a bout can be fought in: the halls and chambers the
## plan cuts (`Layout.ROOMS`), not the ways between them - a tunnel is a passage,
## not a room to fight in - and never a room too narrow for the party's own line
## (`MIN_SIDE`): the apses, the niches and the glades the plan cuts as add-ons are
## rooms to walk through, not rooms to stand three bodies a side in a fight.
static func room_ids() -> Array[String]:
	var out: Array[String] = []
	for room in Layout.ROOMS:
		if bool(room.get("tunnel", false)):
			continue
		var rect: Rect2 = room["rect"]
		if minf(rect.size.x, rect.size.y) < MIN_SIDE:
			continue
		out.append(str(room["id"]))
	return out


## A chamber for this island: one of `room_ids()` in the pool this variation draws
## from, chosen with `rng`. The four variations of the Hollow are four *kinds* of
## hall - the deep ones, the keepers' ring, the middling chambers, and whatever
## else the plan cuts - so a party that walks into the cave twice fights in two
## different parts of it rather than in the same hall with a new seed. A pool that
## is empty falls back to the whole set: a variation can never stand a room that is
## not there.
static func pick_room(rng: RandomNumberGenerator, variation: int = 0) -> String:
	var ids := room_ids()
	if ids.is_empty():
		return ""
	var pool: Array[String] = []
	for id in ids:
		if _pool_of(str(id)) == posmod(variation, 4):
			pool.append(id)
	if pool.is_empty():
		return ids[rng.randi() % ids.size()]
	return pool[rng.randi() % pool.size()]


## Which of the four variations a chamber belongs to. The pools are a partition,
## not four overlapping sets - each hall answers to exactly one of them - so the
## four levels of the Hollow are four parts of it and never the same hall twice:
## the keepers' ring first (the chambers round the lair, and the lair itself),
## then the deepest halls, then the middling ones, then everything else.
static func _pool_of(id: String) -> int:
	var room: Dictionary = Layout.room(id)
	var rect: Rect2 = room.get("rect", Rect2())
	var floor := rect.size.x * rect.size.y
	if str(room.get("area", "")) == "ring" or id == "lair":
		return 1
	if floor >= POOL_DEEP:
		return 0
	if floor >= POOL_MID:
		return 2
	return 3


## The floor area, on the built plan, that splits the Hollow's halls into the deep
## ones, the middling ones and the small ones a variation draws from.
const POOL_DEEP := 6000.0
const POOL_MID := 2400.0


# --- reading -----------------------------------------------------------------

## What the HUD calls the chamber: the area's own name (`THE OSSUARY`).
func room_label() -> String:
	return Layout.area_name(area)


## Whether a world point is inside the chamber: under its roof and over its floor.
func contains(point: Vector3) -> bool:
	if _node == null:
		return false
	var local := to_local(point) + _offset
	if local.y < Floor.LOW - 3.0 or local.y > Layout.TOP + 6.0:
		return false
	return _rect.has_point(Vector2(local.x, local.z))


## The world post of each body of a party of `count` on the party's own line, each
## on the ground under it. The stage drops the party here when the island opens.
func party_posts(count: int) -> Array[Vector3]:
	return _world_posts(_line_posts(_party_line, count, []))


## The yaw the party faces when it lands: toward the room's middle.
func entry_yaw() -> float:
	return _yaw_towards(_inward)


## The yaw of the gate at `slot`: toward the room's middle.
func gate_yaw(slot: int) -> float:
	return _yaw_towards(_rect.get_center() - _gate_plan(slot))


## The chamber's floor as the box a level's whole crowd is spread through,
## `margin` metres in from the rock, in the stage's own frame. The room is a
## rectangle, so its inset is the ground there is; a margin bigger than the room
## can spare is clipped rather than inverted.
func crowd_box(margin: float) -> Rect2:
	var inset := minf(margin, minf(_inner.size.x, _inner.size.y) * 0.25)
	var box := _inner.grow(-inset)
	return Rect2(box.position - _rect.get_center(), box.size)


## Whether a point of the stage's frame is floor a body can be posted on: inside
## the rock and clear of the plan's own furniture and raised ground.
func crowd_ground(point: Vector2, margin: float = 0.0) -> bool:
	if not crowd_box(margin).has_point(point): return false
	var plan := _plan(point)
	if _spawn_solids.blocks(plan): return false
	# The plan's fixture circles already include CROWD_CLEAR. Relief circles
	# describe the stone itself: leave space for the whole ranked capsule.
	for entry in _keep_out:
		if plan.distance_to(entry[0]) < float(entry[1]): return false
	for entry in _relief:
		if plan.distance_to(entry[0]) < float(entry[1]) + Footprints.CLEARANCE: return false
	return true


## Where a reward prop stands: `slot` of `of` round an anchor on the party's half
## of the room, `reach` metres out. `taken` carries the points already handed out
## this level, so nothing lands on anything else; a point too close to the room's
## own stone is settled to the nearest clear spot.
func reward_local(slot: int, of: int, reach: float, taken: Array) -> Vector2:
	var anchor := _party_line.lerp(_rect.get_center(), 0.45)
	var angle := PI * 0.5 + TAU * float(slot) / float(maxi(1, of))
	var at := anchor + (_across * cos(angle) + _inward * sin(angle)) * reach
	at = _settle_prop(at, taken, PROP_GAP)
	taken.append(at)
	return _local(at)


## Where the gate at `slot` stands: one behind the party's line and two flanking
## it, all inside the room's own walls. `taken` carries the level's props and the
## gates already placed, so a gate never stands in a chest.
func gate_local(slot: int, taken: Array) -> Vector2:
	var at := _settle_prop(_gate_plan(slot), taken, GATE_GAP)
	taken.append(at)
	return _local(at)


## A point on the room's party half for a fixture that asks for the island's rim:
## spread across the entry end, `inset` metres in from the rock.
func rim_local(index: int, count: int, inset: float) -> Vector2:
	var along := (float(index) + 0.5) / float(maxi(1, count))
	var across_reach := minf(_inner.size.x, _inner.size.y)
	var at := _party_line - _inward * minf(inset, 3.0) \
		+ _across * (along - 0.5) * across_reach * 0.6
	return _local(_settle_prop(at, [], PROP_GAP))


## The floor's own height at a point of the room, in the room's frame: what a
## prop, a post or a body's feet stand on.
func height_at(x: float, z: float) -> float:
	var plan := _plan(Vector2(x, z))
	return Floor.height(plan.x, plan.y) - _offset.y


## Bound the actual contact triangles beneath the new body. The analytic
## height at its centre can be below a facet, particularly on a pit's rim.
## Every triangle in the footprint lies below its highest grid vertex.
func spawn_height(local: Vector2, radius: float) -> float:
	var uv := (_plan(local) - _rect.position) / Floor.STEP
	var pad := Vector2.ONE * (radius / Floor.STEP)
	var low := Vector2i((uv - pad).floor())
	var high := Vector2i((uv + pad).ceil())
	var highest := -INF
	for x in range(low.x, high.x + 1):
		for z in range(low.y, high.y + 1):
			var p := _rect.position + Vector2(x, z) * Floor.STEP
			highest = maxf(highest, Floor.height(p.x, p.y))
	return highest - _offset.y + SPAWN_LIFT


## The chamber's reach, for anything that wants one number: the shortest way from
## the middle of its inner rectangle to a wall.
func play_radius() -> float:
	return minf(_inner.size.x, _inner.size.y) * 0.5


# --- the build ---------------------------------------------------------------

## Cut the chamber `id` out of the plan. The node is already in the tree at the
## stage's origin: the rock, the floor and a body's post are all read in the cave's
## own frame and offset once, here.
func build(id: String, seed_value: int = SEED, layout: String = "gallery") -> void:
	build_paced(id, seed_value, layout, Callable())


## Build in plan order; the caller owns the frame budget and the partial room
## on cancellation. Without a checkpoint the same recipe runs to completion inline.
## `pace(true)` requests a real frame while a chosen kit import is in flight.
func build_paced(id: String, seed_value: int, layout: String, pace: Callable = Callable()) -> bool:
	_build_pace = pace
	_phase_ok = true
	var complete := await _build_room(id, seed_value, layout, pace)
	_build_pace = Callable()
	return complete


func _build_room(id: String, seed_value: int, layout: String, pace: Callable) -> bool:
	room_id = id
	_relief_layout = layout
	index = Layout.room_index(id)
	if index < 0:
		push_error("cave room: the Hollow has no room '%s'" % id)
		return false
	_rng = RandomNumberGenerator.new()
	_rng.seed = seed_value
	var room: Dictionary = Layout.ROOMS[index]
	area = str(room["area"])
	var kit_reads := CaveKit.begin_room_load(area)
	if pace.is_valid() and not await pace.call(): return false
	_rect = room["rect"]
	_inner = _rect.grow(-WALL_MARGIN)
	var middle := _rect.get_center()
	_offset = Vector3(middle.x, Floor.height(middle.x, middle.y), middle.y)
	if pace.is_valid() and not await pace.call(): return false
	_node = Node3D.new()
	_node.name = "Room"
	_node.position = -_offset
	add_child(_node)
	_party_line = _line_centre(-1.0)
	_inward = (middle - _party_line).normalized()
	_across = Vector2(-_inward.y, _inward.x)
	_keep_out = Layout.crowd_keep_out(index)
	if pace.is_valid() and not await pace.call(): return false
	_prepared = _formations_for(seed_value)
	if pace.is_valid() and not await pace.call(): return false
	# Do other setup during I/O, but never join an unfinished GLB/texture
	# ticket from a paced build. The stage owns both the frame and its lifetime.
	if pace.is_valid():
		while CaveKit.room_load_pending(kit_reads):
			if not await pace.call(true): return false
	if _prepared == null:
		if not await Dressing.prepare_growth(index, pace): return false
		_stops = Dressing.grown_stops(index)
		_stone_stand = Dressing.FormationStand.new()
	else:
		_stops = _prepared.stops
	await _build_shell()
	if not _phase_ok: return false
	# The rock skin over the walls and roof, the dripstone and breakdown grown
	# around it, and the colliders that stand in the way of a body: the plan's own
	# room dressing, on one room, with every way out closed over.
	if not await Dressing.dress_room(_node, index, _stone_stand, true, _prepared, pace): return false
	if not await _partition_solids(_node.get_node("RockSolids"), pace): return false
	_build_brackets()
	if pace.is_valid() and not await pace.call(): return false
	_build_rope()
	if pace.is_valid() and not await pace.call(): return false
	if not await _build_lights(pace): return false
	await _build_props()
	if not _phase_ok: return false
	await _plant_formations()
	if not _phase_ok: return false
	await _build_relief()
	if not _phase_ok: return false
	# The arch skin has now read its piers from the relief builder's output.
	if not await _partition_solids(_solids, pace): return false
	_node.move_child(_solids, -1)
	_build_air()
	return true


func _formations_for(seed_value: int) -> FormationData:
	# Noncanonical cave-ins have different cell membership and dense/sparse
	# thresholds. Keep the original source path for those callers.
	if seed_value != SEED or not Layout.has_baked_skin(room_id):
		return null
	var path := FormationData.DIR.path_join(room_id + ".res")
	if _last_stand == null or _last_stand.resource_path != path:
		_last_stand = load(path) as FormationData
	return _last_stand


func _plant_formations() -> void:
	_phase_ok = await _mount_formations(_build_pace)


func _mount_formations(pace: Callable) -> bool:
	if _prepared != null:
		return await Dressing.FormationStand.mount(_node, _prepared, CaveKit.formation_material(area), pace)
	if not await _stone_stand.plant(_node, pace): return false
	_stone_stand = null
	return true


## Keep the scanned floor and rock skin lit. A single matte backing surface
## closes the gap if the shoulder camera skims between the relief and collider.
func _build_shell() -> void:
	_phase_ok = await _mount_shell(_build_pace)


func _mount_shell(pace: Callable) -> bool:
	var stone := Dressing.stone(area)
	if pace.is_valid() and not await pace.call(): return false
	_solids = _world_body()
	_solids.name = "Rock"
	# Own bodies before any yield; entering the tree is part of the mount cost.
	_node.add_child(_solids)
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.name = "Shell"
	floor_mesh.mesh = Floor.mesh(index)
	floor_mesh.material_override = stone["floor"]
	floor_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_node.add_child(floor_mesh)
	if pace.is_valid() and not await pace.call(): return false
	# A body per patch, not many shapes in a single room-sized compound.
	var floor_root := Node3D.new()
	floor_root.name = "WalkableFloor"
	_node.add_child(floor_root)
	for shape in Floor.collision(index):
		var body := _world_body()
		var holder := CollisionShape3D.new()
		holder.shape = shape
		body.add_child(holder)
		floor_root.add_child(body)
		if pace.is_valid() and not await pace.call(): return false
	var backing := VillageKit.Merged.new()
	var dark := StandardMaterial3D.new()
	dark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dark.albedo_color = Color(0.038, 0.058, 0.087)
	# The rock over the room's ceiling, from the rock's own top down to the room's.
	var top: float = Rock.ceiling(index)
	var ceiling := Vector3(_rect.size.x, maxf(0.05, Layout.TOP - top), _rect.size.y)
	var ceiling_at := Vector3(_rect.get_center().x, (top + Layout.TOP) * 0.5, _rect.get_center().y)
	VillageKit.add_box(backing, ceiling, ceiling_at, dark)
	_box_collider(ceiling, ceiling_at)
	# The rock the room is cut into. Every cell of it within the plan's own
	# `WALL_CELLS` of the room, whether the plan's full floor would have given it
	# to this room or to a neighbour: here there is no neighbour to draw it.
	var tall := Layout.TOP - Floor.LOW
	if not await _prepare_ring(pace): return false
	for block in _wall_rings[index]:
		var wall: Rect2 = block
		var size := Vector3(wall.size.x, tall, wall.size.y)
		var at := Vector3(wall.get_center().x, (Layout.TOP + Floor.LOW) * 0.5, wall.get_center().y)
		VillageKit.add_box(backing, size, at, dark)
		_box_collider(size, at)
		if pace.is_valid() and not await pace.call(): return false
	backing.commit(_node, "RockBacking", false)
	if pace.is_valid() and not await pace.call(): return false
	return await _seal_the_ways(pace)


## Every rock cell within `Layout.WALL_CELLS` of the room that is not some room's
## own floor, merged greedily into the fewest boxes - the same merge the plan's
## rock colliders use, read from this room's side of the plan instead of the
## floor's.
func _prepare_ring(pace: Callable) -> bool:
	if _wall_rings.has(index):
		return true
	var cells := Layout.cells_of(_rect).grow(Layout.WALL_CELLS)
	var cols := cells.size.x
	var rows := cells.size.y
	if cols <= 0 or rows <= 0:
		_wall_rings[index] = [] as Array[Rect2]
		return true
	var open := PackedByteArray()
	open.resize(cols * rows)
	for row in rows:
		for col in cols:
			# A cell of any room's floor is a room, not this room's rock: a way out
			# is left open here and shut by `_seal_the_ways`.
			open[row * cols + col] = 0 if Layout.cell_room(cells.position.x + col,
				cells.position.y + row) < 0 else 1
		if pace.is_valid() and not await pace.call(): return false
	var used := PackedByteArray()
	used.resize(cols * rows)
	var out: Array[Rect2] = []
	for row in rows:
		var col := 0
		while col < cols:
			var key := row * cols + col
			if open[key] != 0 or used[key] != 0:
				col += 1
				continue
			var width := 1
			while col + width < cols and open[key + width] == 0 and used[key + width] == 0:
				width += 1
			var depth := 1
			while row + depth < rows:
				var whole := true
				var base := (row + depth) * cols + col
				for step in width:
					if open[base + step] != 0 or used[base + step] != 0:
						whole = false
						break
				if not whole:
					break
				depth += 1
			for dz in depth:
				var base := (row + dz) * cols + col
				for dx in width:
					used[base + dx] = 1
			out.append(_cell_rect(cells.position.x + col, cells.position.y + row, width, depth))
			col += width
		if pace.is_valid() and not await pace.call(): return false
	out.make_read_only()
	_wall_rings[index] = out
	return true


## A run of raster cells as a rectangle in the cave's frame.
func _cell_rect(x: int, z: int, width: int, depth: int) -> Rect2:
	return Rect2(Layout.BOUNDS.position + Vector2(float(x), float(z)) * Layout.CELL,
		Vector2(float(width), float(depth)) * Layout.CELL)


## Shut every way out of the room: rock across the opening, jamb to jamb, from
## under the floor to over the roof. The rock the eye sees across that opening is
## the room's own wall, carried straight on through where the passage used to be
## (`Rock.skin(index, true)`) - so the chamber reads as a hall whose ways on
## collapsed, not as a room with a box bricked into each door. Nothing is drawn
## here at all: what a hole in a wall needs is what stops a body, which is a
## collider, and the rubble that came down with it lying inside at its foot.
func _seal_the_ways(pace: Callable) -> bool:
	var tall := Layout.TOP - Floor.LOW
	var middle := _rect.get_center()
	for door: Dictionary in Layout.room_openings(index):
		var mid: Vector2 = door["mid"]
		var wide := float(door["width"]) + SEAL_JAMB * 2.0
		# A way out is cut in a wall that faces along one axis: a vertical face
		# (x held) opens along z, and the other way round.
		var on_x := absf(mid.x - _rect.position.x) < 0.05 or absf(mid.x - _rect.end.x) < 0.05
		var out := Vector2(signf(mid.x - middle.x), 0.0) if on_x \
			else Vector2(0.0, signf(mid.y - middle.y))
		var size := Vector3(SEAL_THICK, tall, wide) if on_x else Vector3(wide, tall, SEAL_THICK)
		# The rock the eye sees across the opening is the room's own wall, carried on
		# through it (`Rock.skin(index, true)`), so there is nothing to draw here: what
		# the hole needs is what stops a body, and that is a collider alone.
		var at: Vector3 = Vector3(mid.x, (Layout.TOP + Floor.LOW) * 0.5, mid.y) \
			+ Vector3(out.x, 0.0, out.y) * (SEAL_THICK * 0.5 + 0.05)
		_box_collider(size, at)
		_rubble(mid, out, float(door["width"]))
		if pace.is_valid() and not await pace.call(): return false
	return true


## The rubble at a sealed way's foot: the chips and slabs that came down with the
## rock, scattered along the line the way used to open on, each set on the ground it
## lies on. It is debris, not a barricade - the rock behind it is the room's own
## wall, carried on across the opening (`cave_rock.gd`), so nothing here is drawn
## to hide a box face. The pieces a body can walk into carry a collider.
func _rubble(face: Vector2, out: Vector2, wide: float) -> void:
	var material := CaveKit.formation_material(area) if _stone_stand != null else null
	var along := Vector2(-out.y, out.x)
	var pieces := ["BoulderA", "BoulderB", "BoulderC", "Slab", "Talus"]
	var count := 3 + _rng.randi_range(0, 3)
	for piece_index in count:
		var flat: Vector2 = face + along * _rng.randf_range(-wide * 0.5, wide * 0.5) \
			- out * _rng.randf_range(0.35, 1.9)
		var size := _rng.randf_range(0.45, 1.05)
		var spin := Basis(Vector3.UP, _rng.randf_range(0.0, TAU)) \
			* Basis(Vector3.RIGHT, _rng.randf_range(-0.2, 0.2))
		var ground := Vector3(flat.x, Floor.height(flat.x, flat.y), flat.y)
		# Consume the same piece roll even if its draw is baked: the next
		# piece (and its collider) must see exactly the original stream.
		var piece: String = pieces[_rng.randi() % pieces.size()]
		if _stone_stand != null:
			_stone_stand.add(CaveKit.formation(piece),
				Transform3D(spin.scaled_local(Vector3.ONE * size), ground), material)
		if size >= 0.85:
			VillageKit.add_post_collider(_solids, Transform3D.IDENTITY, 0.5 * size, 0.8 * size, ground)


## A large fan of pale gills and two smaller colonies. The roots follow the
## wall field; no foliage or new light stands between a bow and its target.
func _build_brackets() -> void:
	var faces_x := _inward.x > 0.5
	var far_wall := "e" if faces_x else "s"
	var sides := [far_wall, "n" if faces_x else "w", "s" if faces_x else "e"]
	var stations := [0.58, 0.67, 0.34]
	var instances: Array[Dictionary] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + index * 31
	for colony in sides.size():
		var mount := Layout.wall_point(room_id, sides[colony], stations[colony])
		var inward: Vector3 = mount["inward"]
		var tangent := Vector3.UP.cross(inward)
		var facing := Basis(tangent, Vector3.UP, inward)
		# Wall points are already 5 cm proud of the collider face.
		var root: Vector3 = mount["at"] - inward * 0.05
		var leader := 3.6 if colony == 0 else 2.4
		for bracket in (7 if colony == 0 else 3):
			var spread := sqrt(float(bracket)) * leader * 0.62
			var angle := 2.40 * bracket + 0.40 * colony
			var at := root + tangent * (cos(angle) * spread + rng.randf_range(-0.20, 0.20))
			at.y = Floor.height(at.x, at.z) + 3.6 + sin(angle) * spread * 0.38
			var size := leader * (1.0 if bracket == 0 else rng.randf_range(0.49, 0.88))
			at += inward * (Rock.relief(index, at.x, at.y, at.z) - size * 0.11)
			var basis := facing.rotated(inward, rng.randf_range(-0.24, 0.24)).scaled_local(Vector3(size * 1.28, size, size))
			instances.append({"transform": Transform3D(basis, at)})
	WorldScatter.batch(_node, "PearlShelves", CaveKit.flora("Shelf"),
		CaveKit.flora_material(Color(0.62, 0.84, 0.71), 1.12), instances, 32.0,
		{"cast_shadow": false, "sort": false})


## The rope down the shaft of a chamber the plan opens - the room the party was
## lowered into, and the night falling down it on the fight.
func _build_rope() -> void:
	for landing in Layout.LANDINGS:
		if str(landing["room"]) != room_id:
			continue
		var rope: Vector3 = landing["rope"]
		Dressing.rope(_node, landing, Rock.roof_height(index, rope.x, rope.z))


func _build_lights(pace: Callable) -> bool:
	# Neutral grazing light models the shoulders against cool distant rock;
	# the little amber patches below still belong to actual fires.
	var rake := DirectionalLight3D.new()
	rake.name = "VaultBounce"
	var beam := _across + _inward * 0.38
	rake.basis = Basis.looking_at(Vector3(beam.x, -0.68, beam.y), Vector3.UP)
	rake.light_color = Color(0.96, 0.89, 0.77)
	rake.light_energy = 0.77
	rake.light_specular = 0.18
	rake.shadow_enabled = false
	_node.add_child(rake)
	var needs_torch := true
	for spec in Layout.LIGHTS:
		if spec["room"] == room_id and spec["kind"] not in ["witch", "fungus"]:
			needs_torch = false
			break
	var hearth_dressed := false
	for order in Layout.LIGHTS.size():
		var spec: Dictionary = Layout.LIGHTS[order]
		if str(spec["room"]) != room_id:
			continue
		var light_seed := SEED + 11 + order * 13
		# In a hall lit only by cold growth, kindle one wall bracket. Keep the
		# fungus mesh and its luminous gills, trading its lamp rather than adding one.
		if needs_torch:
			if spec["kind"] == "fungus":
				for glow in Dressing.light(_node, spec, light_seed):
					glow.free()
				if pace.is_valid() and not await pace.call(): return false
			spec = spec.duplicate()
			spec["kind"] = "sconce"
			needs_torch = false
		_localize_lamps(Dressing.light(_node, spec, light_seed))
		if pace.is_valid() and not await pace.call(): return false
		if not hearth_dressed and spec["kind"] in ["fire", "brazier"]:
			_hearth_rats(spec["at"])
			hearth_dressed = true
			if pace.is_valid() and not await pace.call(): return false
	return true


## Small scale cue at the first hearth. Grounded in its level pad, drawn as
## one nearby group with the kit's resting/sniffing pose; no bodies or AI.
func _hearth_rats(hearth: Vector3) -> void:
	var instances: Array[Dictionary] = []
	for point: Vector2 in [Vector2(1.65, -0.5), Vector2(1.95, -0.73), Vector2(-1.1, 1.62)]:
		var x := hearth.x + point.x
		var z := hearth.z + point.y
		var at := Vector3(x, Floor.height(x, z), z)
		var facing := Basis(Vector3.UP, atan2(point.x, point.y) + point.x * 0.31)
		instances.append({"transform": Transform3D(facing, at)})
	WorldScatter.batch(_node, "HearthRats", CaveKit.fauna("Rat"), CaveKit.fauna_material(1),
		instances, 32.0, {"cast_shadow": false, "sort": false, "visible_end": 18.0})


## The full delve scales fire energy by PLAN² to reach across several rooms.
## An isolated chamber wants little islands of light, with cool rock between.
func _localize_lamps(lamps: Array[Light3D]) -> void:
	for lamp in lamps:
		var omni := lamp as OmniLight3D
		if omni == null:
			continue
		omni.omni_range *= 0.34
		omni.light_energy *= 0.13
		if omni is FireFlicker:
			(omni as FireFlicker).base_energy = omni.light_energy


## Each fixture owns its bounds and local-light list; its loose atlas stones
## join the cell's other matching formations. Collision remains the plan's.
func _build_props() -> void:
	_phase_ok = await _mount_props(_build_pace)


func _mount_props(pace: Callable) -> bool:
	var solids: StaticBody3D = null
	for order in Layout.PROPS.size():
		var spec: Dictionary = Layout.PROPS[order]
		if str(spec["room"]) != room_id:
			continue
		if solids == null:
			solids = _world_body()
			solids.name = "Solids"
			_node.add_child(solids)
		var clutter := RoomProp.new()
		clutter.stone = CaveKit.formation_material(area)
		clutter.stand = _stone_stand
		_localize_lamps(Dressing.prop(_node, clutter, solids, spec, SEED + 501 + order * 17))
		if pace.is_valid() and not await pace.call(): return false
		clutter.commit(_node, "Prop%d" % order, false)
		if pace.is_valid() and not await pace.call(): return false
	if solids != null:
		if not await _partition_solids(solids, pace): return false
		_node.move_child(solids, -1)
	return true


## The chamber's own raised ground: terraces with a span between them, the plinths
## a body hops up and the walls it fights behind (`stage_relief.gd`), stood out of
## the cave's own rock on the floor the plan laid.
##
## Everything the level stands is kept out of it - the ways out, the lights and the
## props the plan places, and the party's own line - so nothing is buried and
## nobody is put down inside a terrace. What comes back is the footprint of every
## piece, and `_clear_gap` is what keeps a wave post, a chest or a gate out of one.
##
## The dripstone grown in the room is deliberately **not** kept out. It is the
## rock these terraces are cut from, it stands as thick as a wall in places (a
## hundred formations in one hall), and keeping it clear would mean no bridge on
## any cave floor. It costs nothing to build over: a formation shorter than a
## terrace is inside its stone and invisible, and one taller than it is drawn
## standing through the cap - rock through rock, collided where it is drawn.
func _build_relief() -> void:
	_phase_ok = await _mount_relief(_build_pace)


func _mount_relief(pace: Callable) -> bool:
	var stone := Dressing.stone(area)
	var keep: Array = []
	for entry in _keep_out:
		keep.append([entry[0], minf(float(entry[1]), FIXTURE_CLEAR)])
	# The line the party lands on is the one piece of floor this must not take: a
	# body put down on a ramp is a body that starts the level walking backwards.
	# The keep is the line's own width and no more - the three posts are settled off
	# the relief anyway (`_clear`), so a wider circle here only rules out the middle
	# of every hall, which is where a bridge belongs.
	keep.append([_party_line, SPREAD])
	var first_relief_solid := _solids.get_child_count()
	var timber: Material = VillageKit.materials()["timber"]
	if pace.is_valid() and not await pace.call(): return false
	_relief = Relief.cave(_node, _solids, _inner, keep,
		func(x: float, z: float) -> float: return Floor.height(x, z),
		stone["wall"], stone["wall"], timber, SEED + 9109, _relief_layout)
	if pace.is_valid() and not await pace.call(): return false
	# The shared layout owns the passages and their physics. Read the actual
	# piers and lintel it built: in the cave, those blocks are eroded stone,
	# not three paving slabs viewed end-on. Keep one mesh per assembly.
	for arch in _node.find_children("Relief_Arch_*", "MeshInstance3D", false, false):
		_cut_stone_arch(arch as MeshInstance3D, first_relief_solid)
		if pace.is_valid() and not await pace.call(): return false
	return true


func _cut_stone_arch(arch: MeshInstance3D, first_solid: int) -> void:
	var bounds := arch.get_aabb().grow(0.05)
	var piers: Array[CollisionShape3D] = []
	var lintel: CollisionShape3D
	for i in range(first_solid, _solids.get_child_count()):
		var support := _solids.get_child(i) as CollisionShape3D
		if support == null or not support.shape is BoxShape3D or not bounds.has_point(support.position):
			continue
		var size := (support.shape as BoxShape3D).size
		if size.y > maxf(size.x, size.z):
			piers.append(support)
		else:
			lintel = support
	if lintel == null or piers.size() != 2:
		return
	var merged := VillageKit.Merged.new()
	var material := CaveKit.formation_material(area)
	var cap_size := (lintel.shape as BoxShape3D).size
	var crown := lintel.position.y + 0.23 * cap_size.y
	for i in piers.size():
		var pier := piers[i]
		var size := (pier.shape as BoxShape3D).size
		var foot := Floor.height(pier.position.x, pier.position.z) - 0.23
		# A fractured jamb with one load-bearing face and a fluted shoulder.
		# Both grow from below grade into the cap.
		var basis := pier.basis.rotated(Vector3.UP, PI * i)
		var at := Vector3(pier.position.x, foot, pier.position.z)
		_fit_formation(merged, "BoulderB", material, at, basis,
			Vector3(size.x * 0.98, crown - foot, size.z * 1.06))
		_fit_formation(merged, "Column", material, at + basis.z * size.z * 0.23, basis,
			Vector3(size.x * 0.84, crown - foot, size.z * 0.64))
	merged.add(_split_lintel(cap_size), lintel.transform, Dressing.stone(area)["wall"])
	arch.mesh = merged.build_mesh()


## Broken edges but a flat, solid crown. Simply stretching the kit boulder
## across here leaves the walkable top of the lintel hanging above its mesh.
func _split_lintel(size: Vector3) -> ArrayMesh:
	var rim := PackedVector2Array([Vector2(-0.50, -0.24), Vector2(-0.47, -0.50),
		Vector2(0.48, -0.50), Vector2(0.50, -0.31), Vector2(0.50, 0.43),
		Vector2(0.45, 0.50), Vector2(-0.48, 0.50), Vector2(-0.50, 0.32)])
	var upper := PackedVector3Array()
	var lower := PackedVector3Array()
	for corner in rim:
		upper.append(Vector3(corner.x, 0.5, corner.y) * size)
		lower.append(Vector3(corner.x * 0.95 + 0.012, -0.5,
			corner.y * 0.74 + corner.x * 0.13) * size)
	var stone := SurfaceTool.new()
	stone.begin(Mesh.PRIMITIVE_TRIANGLES)
	stone.set_smooth_group(-1)
	for i in rim.size():
		var j := (i + 1) % rim.size()
		for point in [Vector3.UP * size.y * 0.5, upper[i], upper[j],
				Vector3.DOWN * size.y * 0.5, lower[j], lower[i],
				lower[i], lower[j], upper[j], lower[i], upper[j], upper[i]]:
			stone.add_vertex(point)
	stone.generate_normals()
	return stone.commit()


## Anchor a kit piece by the middle of its measured base, not its modelling
## origin. A buried foot and overlapping crowns make contact on sloped floors.
func _fit_formation(merged: VillageKit.Merged, piece: String, material: Material, foot: Vector3,
		frame: Basis, size: Vector3) -> void:
	var mesh := CaveKit.formation(piece)
	var box := mesh.get_aabb()
	var basis := frame.scaled_local(size / box.size)
	var base := Vector3(box.get_center().x, box.position.y, box.get_center().z)
	merged.add(mesh, Transform3D(basis, foot - basis * base), material)


## Underground: no sky, a dim ambient that keeps the rock readable between the
## lamps, and a close haze, all of it the area's own air (`CaveKit.AREAS`). The
## haze is authored at the plan's drawn size and the floor is built `SCALE` times
## it, so the density comes off the same number the plan uses.
func _build_air() -> void:
	var look: Dictionary = CaveKit.AREAS.get(area, CaveKit.AREAS["mouth"])
	environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = look["fog"]
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = look["ambient"]
	environment.ambient_light_energy = 1.0
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	environment.fog_enabled = true
	environment.fog_light_color = look["fog"]
	environment.fog_light_energy = 1.0
	environment.fog_sky_affect = 0.0
	environment.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	# Godot 4.7 resets the density when the mode is written: the density goes last.
	environment.fog_density = float(look["haze"]) / Layout.SCALE
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = 1.12
	# Only HDR spell/fire cores bloom; the wet floor stays below the threshold.
	environment.glow_enabled = true
	environment.glow_intensity = 0.35
	environment.glow_bloom = 0.0
	environment.glow_hdr_threshold = 0.95


# --- the two lines -----------------------------------------------------------

## The middle of a line standing `side` of the room's own middle (-1 the party's,
## 1 the foes'), along the long axis, in the plan's frame.
func _line_centre(side: float) -> Vector2:
	var middle := _rect.get_center()
	var reach := clampf(maxf(_rect.size.x, _rect.size.y) * 0.3, LINE_NEAR, LINE_REACH)
	if _rect.size.x >= _rect.size.y:
		return Vector2(middle.x + reach * side, middle.y)
	return Vector2(middle.x, middle.y + reach * side)


## `count` posts on one line, spread across the room's short axis and settled off
## anything already standing there. `taken` carries the posts of both lines.
func _line_posts(centre: Vector2, count: int, taken: Array) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var across_x := _rect.size.x < _rect.size.y
	var room := _inner.size.x if across_x else _inner.size.y
	var n := maxi(count, 1)
	var spread := clampf(room / float(maxi(1, n - 1)), TIGHT, SPREAD)
	for post_index in n:
		var offset := (float(post_index) - float(n - 1) * 0.5) * spread
		var at := centre + (Vector2(offset, 0.0) if across_x else Vector2(0.0, offset))
		var settled := _settle(at, taken)
		taken.append(settled)
		out.append(settled)
	return out


## A post as close to `at` as the room allows, clear of everything standing in it.
func _settle(at: Vector2, taken: Array) -> Vector2:
	if _clear(at, taken):
		return at
	var best := at
	var best_gap := INF
	var x := _inner.position.x
	while x <= _inner.end.x:
		var z := _inner.position.y
		while z <= _inner.end.y:
			var spot := Vector2(x, z)
			if _clear(spot, taken):
				var gap := spot.distance_to(at)
				if gap < best_gap:
					best_gap = gap
					best = spot
					if best_gap <= 2.0:
						return best
			z += 1.0
		x += 1.0
	return best


## Whether a body may stand at a plan point and start a fight there: on the room's
## floor, off the ways out and everything the plan stands in it, off the dripstone
## that stops a body, and off the posts already placed.
func _clear(at: Vector2, taken: Array) -> bool:
	return _clear_gap(at, taken, POST_GAP)


## The same, for anything that keeps a wider gap: a chest, a stall, a gate.
func _clear_gap(at: Vector2, taken: Array, gap: float) -> bool:
	if not _inner.has_point(at):
		return false
	for entry in _keep_out:
		if at.distance_to(entry[0]) < float(entry[1]):
			return false
	for entry in _relief:
		if at.distance_to(entry[0]) < float(entry[1]):
			return false
	for stop in _stops:
		var piece: Vector3 = stop[0]
		if at.distance_to(Vector2(piece.x, piece.z)) < float(stop[1]) + STOP_CLEARANCE:
			return false
	for other in taken:
		if at.distance_to(other) < gap:
			return false
	return true


## A prop's point as close to `at` as the room allows, `gap` metres clear of
## everything else standing in it.
func _settle_prop(at: Vector2, taken: Array, gap: float) -> Vector2:
	if _clear_gap(at, taken, gap):
		return at
	# Index the existing 1 m lattice by its offsets from the inner corner.
	# Usually the winner is a few cells away. Once its distance is within
	# the search radius no unvisited cell can beat *or tie* it. Scan each
	# window in the original x/z order, including the first <= 1 m rule.
	var origin := _inner.position
	var last_x := floori(_inner.end.x - origin.x)
	var last_z := floori(_inner.end.y - origin.y)
	var cx := at.x - origin.x
	var cz := at.y - origin.y
	var radius := 2.0
	var best := at
	while true:
		var x0 := maxi(0, floori(cx - radius))
		var z0 := maxi(0, floori(cz - radius))
		var x1 := mini(last_x, ceili(cx + radius))
		var z1 := mini(last_z, ceili(cz + radius))
		best = at
		var best_gap := INF
		for x in range(x0, x1 + 1):
			for z in range(z0, z1 + 1):
				var spot := Vector2(origin.x + x, origin.y + z)
				var reach := spot.distance_to(at)
				if reach < best_gap and _clear_gap(spot, taken, gap):
					best = spot
					best_gap = reach
					if reach <= 1.0:
						return best
		if best_gap <= radius or (x0 == 0 and z0 == 0 and x1 == last_x and z1 == last_z):
			break
		radius *= 2.0
	return best


## The plan point a gate at `slot` would stand on before the room settles it: one
## behind the party's line and two flanking it, as far out as the room allows.
func _gate_plan(slot: int) -> Vector2:
	var flank := clampf(minf(_inner.size.x, _inner.size.y) * 0.5 - 0.9, 1.8, GATE_FLANK)
	return _party_line - _inward * GATE_BACK + _across * (float(slot) - 1.0) * flank


## The yaw that points a body's own forward (-Z) along `towards`.
func _yaw_towards(towards: Vector2) -> float:
	return atan2(-towards.x, -towards.y)


## A plan point in the room's frame, whose middle is the origin.
func _local(plan: Vector2) -> Vector2:
	return plan - _rect.get_center()


## A room-frame point back in the plan's frame.
func _plan(local: Vector2) -> Vector2:
	return local + _rect.get_center()


## Plan-frame posts as world posts, each on the ground under it.
func _world_posts(points: Array[Vector2]) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for at in points:
		out.append(_flat_to_world(at.x, at.y) + Vector3(0.0, SPAWN_LIFT, 0.0))
	return out


## A plan point on the room's floor, in the world.
func _flat_to_world(x: float, z: float) -> Vector3:
	return to_global(Vector3(x, Floor.height(x, z), z) - _offset)


func _world_body() -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	return body


## Dressing puts every grown stop on RockSolids; Relief adds assemblies across
## the hall to Rock. A single body bound encloses the empty space between them.
## Keep one body per occupied bin, leaving the first bin on the original body.
## All bodies use the same plan frame: move the holders, not their geometry.
func _partition_solids(source: StaticBody3D, pace: Callable) -> bool:
	var bins: Dictionary[Vector2i, StaticBody3D] = {}
	const WIDTH := Floor.CONTACT_CELLS * Floor.STEP
	for child in source.get_children():
		var holder := child as CollisionShape3D
		if holder == null:
			continue
		_spawn_solids.add_shape(holder)
		var at := holder.position
		var key := Vector2i(floori(at.x / WIDTH), floori(at.z / WIDTH))
		if not bins.has(key):
			bins[key] = source if bins.is_empty() else _world_body()
			if bins[key] != source:
				source.add_child(bins[key])
		if bins[key] != source:
			holder.reparent(bins[key], false)
		if pace.is_valid() and not await pace.call(): return false
	return true


## Roof, wall runs and door seals already have tight primitive bounds. Keep
## each as-is: grouping the ceiling with even one low wall encloses the hall.
func _box_collider(size: Vector3, at: Vector3) -> void:
	var body := _world_body()
	VillageKit.add_collider(body, Transform3D.IDENTITY, size, at)
	_solids.add_child(body)
