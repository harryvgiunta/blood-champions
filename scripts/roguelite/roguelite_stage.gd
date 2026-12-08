class_name RogueliteStage
extends Node3D
## One bounded island: the ground a run is fought on.
##
## Two of the three biomes are islands in the open: the wood's trees out of
## `TreeKit` and `WorldStyle`, the pit's dressed stone out of `RockKit` and
## primitives. The third, the Hollow Beneath, is not an island at all - it is one
## chamber of the Weeping Hollow's authored floor plan (`cave_room.gd`), cut out,
## roofed and sealed, so the run fights in the real cave rather than in a painted
## ring. Nothing here is a new asset pipeline, and nothing here touches the terrain
## heightfield: every stage stands off the field at its own height (`LIFT`).
##
## What makes an open island an island rather than a scene is its bound. The fight
## ring is `radius`; past it the ground runs on for `OUTER_DEPTH` as a darker band
## with a treeline planted in it, and the fog is three veils deep, so the edge
## reads as the edge of the world before a body ever reaches it. Walking out is
## allowed - the run warns, then puts the body back in the middle of the map at a
## price (`RunDirector._tick_bounds`) - and the solid wall stands at the far side
## of the band, inside the fog, only so that nothing walks off into the sky. It
## has no gate: the run's own portals are the way on. The chamber needs none of
## that: its walls are the Hollow's own rock, and a body walks into them.

const Geo = preload("res://scripts/geo.gd")
const RockKit = preload("res://scripts/world/rock_kit.gd")
const PIT_SHELL := "res://assets/world/blood_pit_amphitheatre.res"
const TreeKit = preload("res://scripts/world/tree_kit.gd")
const CampKit = preload("res://scripts/world/camp_kit.gd")
const FireFx = preload("res://scripts/world/fire_fx.gd")
const TextureLibrary = preload("res://scripts/world/texture_library.gd")
const WorldScatter = preload("res://scripts/world/scatter.gd")
const CampDressing = preload("res://scripts/warband/camp_dressing.gd")
const WorldStyleScript = preload("res://scripts/world/world_style.gd")
const CaveRoomScript = preload("res://scripts/roguelite/cave_room.gd")
const Relief = preload("res://scripts/world/stage_relief.gd")
const GroundShade = preload("res://scripts/world/ground_shade.gd")
const BriarLandmarks = preload("res://scripts/world/briar_landmarks.gd")
var _shade: GroundShade # Build-time only; the two ground materials retain the texture.
var _sky_tint := Color.WHITE

## A soft CPU budget: stop between authored operations, never inside an engine
## resource load/upload. Only the isolated gate build installs a frame clock.
const SLICE_USEC := 3000
signal _geometry_frame
var _build_view: SubViewport
var _build_space: RID
var _deadline_usec: int

## Out of sight above the campaign: each stage takes its own height so the corpse
## and prop of the last island can never be found on the next. The Hollow's
## chamber stands wholly on the lift, floor and roof alike.
const LIFT := 620.0
const STAGE_SPACING := 210.0
## How far the island's ground runs past its own turf. The fight ring is `radius`;
## the band outside it is walkable, and a body that stands in it is out of bounds:
## the run warns it, and pulls it back into the middle of the map at a price
## (`RunDirector`). The hard wall is out at `radius + OUTER_DEPTH`, inside the fog,
## where nothing stands by accident.
const OUTER_DEPTH := 12.0
## The ring both open biomes were dressed for. Everything they scatter - the trees
## of the wood, the litter and the leaves - is counted at this island and grown
## with the island's own area (`_growth`), so a bigger island is as thick with them
## as the small one was and not four times emptier.
const AUTHORED_RADIUS := 34.0
const Footprints = preload("res://scripts/roguelite/spawn_footprints.gd")
## Ordinary faction posts must fit even the largest ranked capsule (Gargoyle:
## 0.70 m radius at 1.50 boss scale). The Maw has its own larger hatch probe.
const MOB_RADIUS := 1.10
const CROWD_CLEARANCE := Footprints.CLEARANCE
var _spawn_solids := Footprints.new()
## How fine the island's turf is cut: nine rings of ninety-six spokes is 1,632
## triangles, and every ring is a little over three metres wide, so the wear the
## shader reads reads as patches instead of as a smear.
const FLOOR_RINGS := 9
const FLOOR_SPOKES := 96

const BIOMES := [
	{
		"id": "wilderness", "name": "THE BRIARWOOD", "subtitle": "WILDERNESS  ·  WATCHERS",
		"radius": 68.0, "wall_height": 7.0,
		"earth": Color(0.19, 0.21, 0.13), "sky": Color(0.11, 0.15, 0.17),
		"fog": Color(0.16, 0.22, 0.18, 0.30), "light": Color(0.72, 0.86, 0.72),
		"faction": "watchers",
		"grass": 0.34, "ferns": 0.05,
	},
	{
		"id": "caves", "name": "THE HOLLOW BENEATH", "subtitle": "CAVES  ·  DEMONS",
		"faction": "demons",
	},
	{
		"id": "arena", "name": "THE BLOOD PIT", "subtitle": "ARENA  ·  BLOOD CLONES",
		"radius": 31.0, "wall_height": 7.5,
		"earth": Color(0.27, 0.22, 0.17), "sky": Color(0.14, 0.09, 0.08),
		"fog": Color(0.30, 0.12, 0.09, 0.28), "light": Color(1.0, 0.62, 0.42),
		"faction": "clones",
		"grass": 0.06, "ferns": 0.0,
	},
]

var biome_id := "wilderness"
var radius := 34.0
var seed_value := 0
var stage_index := 0
var _rng := RandomNumberGenerator.new()
var _props: Node3D
var _dressing: Node3D
## The turf's own phases: three offsets that make the wear field of this island
## and no other, rolled once in `build` and shared by every vertex of the mesh.
var _floor_phase := Vector3.ZERO
## The ground grade of each biome, cached per stage: `TextureLibrary` keys a
## terrain material on its style's id, so the three islands share three materials.
var _floor_styles: Dictionary = {}
## The chamber the Hollow Beneath is fought in (`cave_room.gd`), or null on the
## two open islands.
var _cave = null
## Every point the chamber has handed out for a prop this level, so no two pieces
## of reward furniture stand in each other.
var _cave_taken: Array[Vector2] = []
## `slot|of|reach -> point` for the level's reward cluster, and `slot -> point`
## for its gates: a repeated ask is the same point, not a second ring.
var _cave_rewards: Dictionary = {}
var _cave_gates: Dictionary = {}
## Every piece of the wood's own raised ground this island stands, `[centre,
## radius]` in the island's frame (`stage_relief.gd`). Nothing that stands a body
## is put inside one: no tree, no boulder, no wave's post.
var _relief_sites: Array = []
## Which of the biome's four levels this island is: 0..3, the index into
## `VARIATIONS` the run handed this build.
var _variation := 0
## How thick this level's weather is, against the biome's own: the three fog veils
## are drawn at the biome's strengths times this.
var _fog_scale := 1.0

## Templates, not placements: the boundary and the interior use six recipes
## from the night style. The next run evicts all six, including their meshes.
static var _tree_seed: int
static var _tree_templates: Dictionary = {}
static var _pit_shell_mesh: ArrayMesh

## What each variation does to its biome's light and to the thickness of its
## weather. A level is a place: the four levels of one biome share its palette but
## not its sky, so a party can tell at a glance which one it has walked into. The
## pit has no variations and so no row here - it is the arena, and it is left as
## it was.
const VARIATION_AIR := {
	"wilderness": [
		# THE HIGH ROAD: the wood as it is.
		{"light": Color(1.0, 1.0, 1.0), "fog": 1.0},
		# THE TWIN TOWERS: a clear, colder night under the high spans.
		{"light": Color(0.88, 0.96, 1.1), "fog": 0.74},
		# THE MOUND: a thick, warm night in a clearing.
		{"light": Color(1.1, 0.98, 0.84), "fog": 1.3},
		# THE SHATTERED WAY: a dry, pale night down the avenue.
		{"light": Color(1.06, 0.94, 0.9), "fog": 0.86},
	],
}


static func biome(biome_key: String) -> Dictionary:
	for row in BIOMES:
		if str(row.id) == biome_key:
			return row
	return BIOMES[0]


## The variation changes the key and the depth of the haze, not the materials
## the builders read or the seed shared by host and guests.
func _set_weather(data: Dictionary) -> void:
	var rows: Array = VARIATION_AIR.get(str(data.id), [])
	var look: Dictionary = {} if rows.is_empty() else rows[_variation % rows.size()]
	_sky_tint = look.get("light", Color.WHITE)
	_fog_scale = float(look.get("fog", 1.0))


## The layout this island's raised ground is stood in: which of the biome's four
## variations this is, by name (`stage_relief.VARIATIONS`). The pit has none.
func _layout() -> String:
	var rows: Array = Relief.VARIATIONS.get(biome_id, [])
	if rows.is_empty():
		return ""
	return str(rows[_variation % rows.size()])


## What this island is called beyond its biome: the variation's own name, for
## anything that wants to say which of the four the party is standing on.
func variation_name() -> String:
	var name := _layout()
	if name.is_empty():
		return ""
	return name.replace("_", " ").to_upper()


static func centre_for(index: int) -> Vector3:
	return Vector3(0.0, LIFT + float(absi(index)) * STAGE_SPACING, 0.0)


## Build (or rebuild) the island. The node is expected to have been positioned
## at `centre_for(stage_index)` by the caller before `build`.
##
## `variation` picks which of the biome's four levels this is
## (`VARIATIONS` in `stage_relief.gd`): the layout its raised ground is stood in,
## the chamber the Hollow draws for it, and the light and air it is fought in. A
## variation is handed round rather than rolled, so the same run that walks into
## the Briarwood twice fights two different Briarwoods.
func build(biome_key: String, run_seed: int, index: int, variation: int = 0) -> void:
	_build_geometry(biome_key, run_seed, index, variation)


## The caller owns the private viewport (and discards it to cancel). Do not
## move this node to the live world until this await completes. Unlike awaiting
## SceneTree.process_frame directly, the resume signal belongs to the stage;
## freeing the viewport drops the wait instead of continuing on a dead room.
func build_staged(biome_key: String, run_seed: int, index: int, variation: int = 0) -> void:
	_build_view = get_viewport() as SubViewport
	assert(_build_view != null and get_world_3d() != get_tree().root.find_world_3d(),
		"Staged geometry requires a private World3D")
	_build_space = get_world_3d().space
	# The gate may originate in input or physics. Begin on the idle clock too,
	# so the first presented interval never contains two build budgets.
	await _checkpoint(true)
	await _build_geometry(biome_key, run_seed, index, variation)
	_build_view = null
	_build_space = RID()


func _pace() -> Callable:
	return _checkpoint if _build_view != null else Callable()


func _checkpoint(force_frame: bool = false) -> bool:
	if _build_view != null and (force_frame or Time.get_ticks_usec() >= _deadline_usec):
		get_tree().process_frame.connect(_resume_build, CONNECT_ONE_SHOT)
		await _geometry_frame
	return true


func _resume_build() -> void:
	if not is_inside_tree() or get_viewport() != _build_view or get_world_3d().space != _build_space:
		return
	var owner_node: Node = self
	while owner_node != null:
		if owner_node.is_queued_for_deletion():
			return
		owner_node = owner_node.get_parent()
	_deadline_usec = Time.get_ticks_usec() + SLICE_USEC
	_geometry_frame.emit()


func _build_geometry(biome_key: String, run_seed: int, index: int, variation: int) -> void:
	biome_id = biome_key
	stage_index = maxi(0, index)
	seed_value = run_seed
	_variation = posmod(variation, 4)
	var data := biome(biome_key)
	_set_weather(data)
	radius = float(data.get("radius", 34.0))
	_rng.seed = int(run_seed) + stage_index * 7919 + str(biome_key).hash() \
		+ _variation * 104729
	_floor_phase = Vector3(_rng.randf_range(0.0, TAU), _rng.randf_range(0.0, TAU),
		_rng.randf_range(0.0, TAU))
	_position_on_lift()
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_props = Node3D.new()
	_props.name = "Props"
	add_child(_props)
	_dressing = Node3D.new()
	_dressing.name = "Dressing"
	add_child(_dressing)
	_cave = null
	_cave_taken.clear()
	_cave_rewards.clear()
	_cave_gates.clear()
	_relief_sites.clear()
	_spawn_solids.cells.clear()
	# The Hollow Beneath is not a ring of turf under a lid: it is one room of the
	# Weeping Hollow's own floor plan, cut out and shut (`cave_room.gd`). It brings
	# its own ground, rock, roof, lights and props, so the island's floor, treeline
	# and ground cover belong to the two open islands only.
	if biome_key == "caves":
		await _build_cave_room()
		return
	_shade = GroundShade.new(str(data.id), radius + OUTER_DEPTH)
	await _build_floor(data)
	await _checkpoint()
	await _build_boundary(data)
	await _checkpoint()
	match biome_key:
		"arena":
			await _build_pit(data)
		_:
			# The wood's own high ground first, then its trees: a trunk planted out of
			# a terrace's stone is a tree in a rock, and the reservation handed back
			# by `_build_relief` is what stops one being planted there at all.
			await _build_relief()
			await _checkpoint()
			await _build_wood(data)
			await _checkpoint()
			await BriarLandmarks.plant(self, radius, seed_value, _pace())
	await _checkpoint()
	await _build_litter(data)
	await _checkpoint()
	await _scatter_ground_cover(data)


## One authored chamber of the Hollow, stood as the island: every way on shut, so
## the run fights in a room of the real cave rather than in a painted ring.
func _build_cave_room() -> void:
	var room = CaveRoomScript.new()
	room.name = "CaveChamber"
	_dressing.add_child(room)
	var picked := CaveRoomScript.pick_room(_rng, _variation)
	if picked.is_empty():
		push_error("cave island: the plan has no room to fight in")
		return
	await room.build_paced(picked, CaveRoomScript.SEED, str(_layout()), _pace())
	_cave = room
	radius = room.play_radius()


## A body is placed on an island by this, never by the heightfield: the island's
## own floor is the only ground under it.
func _position_on_lift() -> void:
	var wanted := centre_for(stage_index)
	if global_position.distance_squared_to(wanted) > 0.001:
		global_position = wanted


func floor_point(local: Vector2) -> Vector3:
	if _cave != null:
		return global_position + Vector3(local.x, _cave.height_at(local.x, local.y), local.y)
	return global_position + Vector3(local.x, 0.05, local.y)


## The ring a run's bodies are meant to fight in. Past it the ground still runs
## (`OUTER_DEPTH` of band and a treeline), which is exactly the state the run's
## out-of-bounds guard watches for. The chamber is its own room: its reach is the
## shortest way from its middle to a wall.
func play_radius() -> float:
	if _cave != null:
		return _cave.play_radius()
	return radius


## Whether a world point is still inside the fight: the ring on an island, the
## room's own rectangle in the Hollow.
func contains(point: Vector3) -> bool:
	if _cave != null:
		return _cave.contains(point)
	return Vector2(point.x - global_position.x, point.z - global_position.z).length() <= radius


## The middle of the island: where a body that strayed is put back.
func middle() -> Vector3:
	return floor_point(Vector2.ZERO)


func random_point(rng: RandomNumberGenerator, margin: float = 4.0,
		skip: Array[Vector3] = []) -> Vector3:
	# The timed queue shares its dice with loot and equipment. Spend the same
	# two placement rolls on a pit beat, however many candidates it rejects.
	var angle := rng.randf_range(0.0, TAU)
	var distance := sqrt(rng.randf()) * maxf(1.0, radius - margin)
	var at := Vector2.from_angle(angle) * distance
	if crowd_ground(at, margin):
		var foot := mob_foot(at)
		var clear := true
		for other in skip:
			if Vector2(other.x - foot.x, other.z - foot.z).length_squared() < 3.2 * 3.2:
				clear = false
				break
		if clear: return foot
	var search := RandomNumberGenerator.new()
	search.state = rng.state
	var posts := spread_points(search, 1, skip, margin, 5.5)
	return posts[0] if not posts.is_empty() else Vector3.INF


func mob_foot(at: Vector2) -> Vector3:
	if _cave != null:
		return global_position + Vector3(at.x, _cave.spawn_height(at, MOB_RADIUS), at.y)
	return floor_point(at)


## The posts a level's whole crowd stands on, when the level stands its whole crowd
## at once: `count` points spread over the ground the party has to clear, no two
## closer than the ground allows, none in a wall or on a terrace's stone, and none
## on the line the party already holds (`skip`, in world space, `keep_off` metres).
##
## `random_point` answers "somewhere out there" - the right answer for a wave that
## feeds in one body a beat, because each body only has to be somewhere. A crowd
## that is all on the island on the opening frame is a map to sweep, so the answer
## has to be "all of it": posted at random, forty bodies read as one knot at the
## middle and an empty island.
func spread_points(rng: RandomNumberGenerator, count: int,
		skip: Array[Vector3] = [], margin: float = 5.0,
		keep_off: float = 9.0) -> Array[Vector3]:
	var out: Array[Vector3] = []
	if count <= 0:
		return out
	var box := crowd_box(margin)
	# A small map cannot give the party nine metres and still hold a crowd: the
	# chamber is one room, and the party's line is a line in it, not a fortress.
	keep_off = minf(keep_off, play_radius() * 0.55)
	var held: Array[Vector2] = []
	for point in skip:
		held.append(Vector2(point.x - global_position.x, point.z - global_position.z))
	# One cell of the ground per body, a little under a cell wide: the posts then
	# read as a spread. A crowd too big for that gap closes up rather than losing a
	# body - an unposted body is a body the level can never be cleared of - so the
	# gap gives way three times before the party's line does.
	var gap := sqrt(maxf(1.0, box.get_area()) / float(count)) * 0.62
	var posts: Array[Vector2] = []
	for _pass in 3:
		posts = _crowd_pass(rng, count, box, margin, held, keep_off, maxf(gap, MOB_RADIUS * 2.0))
		if posts.size() >= count:
			break
		gap *= 0.5
	if posts.size() < count:
		# Tight quarters can relax the tactical spacing, not the bodies' widths.
		# Fill any remaining holes systematically: never synthesize an unchecked
		# point by jittering another post. Excess roster entries stay in the queue.
		var tight_margin := minf(margin, 1.6)
		box = crowd_box(tight_margin)
		var z := box.position.y
		while z < box.end.y and posts.size() < count:
			var x := box.position.x
			while x < box.end.x and posts.size() < count:
				var at := Vector2(x, z)
				if crowd_ground(at, tight_margin) and _apart(at, held, maxf(3.2, keep_off * 0.6)) \
						and _apart(at, posts, MOB_RADIUS * 2.0):
					posts.append(at)
				x += MOB_RADIUS
			z += MOB_RADIUS
	for at in posts:
		out.append(mob_foot(at))
	return out


## One pass over the crowd's box at `gap`: up to `count` free, unclaimed posts no
## closer to each other than `gap`, and no closer to the party's line than
## `keep_off`.
func _crowd_pass(rng: RandomNumberGenerator, count: int, box: Rect2, margin: float,
		held: Array[Vector2], keep_off: float, gap: float) -> Array[Vector2]:
	var posts: Array[Vector2] = []
	keep_off = maxf(3.2, keep_off)
	for _attempt in count * 64:
		if posts.size() >= count:
			break
		var at := Vector2(rng.randf_range(box.position.x, box.end.x),
			rng.randf_range(box.position.y, box.end.y))
		if not crowd_ground(at, margin):
			continue
		if _apart(at, posts, gap) and _apart(at, held, keep_off):
			posts.append(at)
	return posts


func _apart(at: Vector2, others: Array[Vector2], gap: float) -> bool:
	var gap_sq := gap * gap
	for other in others:
		if at.distance_squared_to(other) < gap_sq:
			return false
	return true


## The ground a level's whole crowd is spread through, in the stage's own frame:
## the island's ring as a square, or the chamber's own floor.
func crowd_box(margin: float) -> Rect2:
	if _cave != null:
		return _cave.crowd_box(margin)
	var reach := maxf(2.0, radius - margin)
	return Rect2(-reach, -reach, reach * 2.0, reach * 2.0)


## Whether a point of the stage's frame is ground a body can be posted on: inside
## the ring and off every terrace's stone on an island; clear of the rock, the
## plan's furniture and its own raised ground in the chamber.
func crowd_ground(at: Vector2, margin: float) -> bool:
	if _cave != null:
		return _cave.crowd_ground(at, margin)
	if at.length() > maxf(2.0, radius - margin):
		return false
	return not _spawn_solids.blocks(at) and not blocked(at, CROWD_CLEARANCE)


## Where the party stands when the portal drops them on a fresh island: a line on
## the entry side, or the chamber's own party line.
func entry_posts(count: int) -> Array[Vector3]:
	if _cave != null:
		return _cave.party_posts(count)
	var out: Array[Vector3] = []
	for index in count:
		var spread := (float(index) - float(maxi(1, count) - 1) * 0.5) * 2.0
		out.append(floor_point(Vector2(spread, radius * 0.62)))
	return out


## The yaw a body lands facing: into the room in the Hollow, and the open island's
## own default.
func entry_yaw() -> float:
	return _cave.entry_yaw() if _cave != null else 0.0


## The ring a cleared level's rewards stand on. Its anchor sits on the island's
## party side, a walk in from the entry line, and its slots are evenly spaced so
## a level's chests, the totem and the portals they unseal are one cluster a party
## can clear in a few paces - instead of props spread across the whole rim.
## `reach` widens the ring for a fixture that needs room of its own (the shop's
## stall); the slot order is the caller's. In the Hollow the room places them, and
## a repeated ask for the same slot is the same point.
func reward_point(slot: int, of: int = 3, reach: float = 2.5) -> Vector3:
	if _cave != null:
		var key := "%d|%d|%.2f" % [slot, of, reach]
		if _cave_rewards.has(key):
			return _cave_rewards[key]
		var placed := floor_point(_cave.reward_local(slot, of, reach, _cave_taken))
		_cave_rewards[key] = placed
		return placed
	var anchor := floor_point(Vector2(0.0, radius * 0.34))
	var angle := PI * 0.5 + TAU * float(slot) / float(maxi(1, of))
	return anchor + Vector3(cos(angle) * reach, 0.0, sin(angle) * reach)


## The island's rim, for portals, chests and the shop: evenly spaced around the
## back half so nothing lands on the party's own entry line. In the Hollow it is
## the party half of the room, placed by the room.
func rim_point(index: int, count: int, inset: float = 3.2) -> Vector3:
	if _cave != null:
		return floor_point(_cave.rim_local(index, count, inset))
	var angle := PI * (0.15 + 0.7 * (float(index) + 0.5) / float(maxi(1, count)))
	var distance := maxf(1.0, radius - inset)
	return floor_point(Vector2(cos(angle) * distance, sin(angle) * distance))


## Where the gate at `slot` stands. On an island it is the fan past the reward
## anchor the portals have always stood on; in the Hollow it is one of the three
## doors round the party's own line. `fan` and `reach` are the island's constants.
func gate_point(slot: int, fan: float, reach: float) -> Vector3:
	if _cave != null:
		if _cave_gates.has(slot):
			return _cave_gates[slot]
		var placed := floor_point(_cave.gate_local(slot, _cave_taken))
		_cave_gates[slot] = placed
		return placed
	var anchor := reward_point(0)
	var angle := PI * 0.5 + fan * (float(slot) - 1.0)
	return Vector3(anchor.x + cos(angle) * reach, anchor.y, anchor.z + sin(angle) * reach)


## The yaw a gate is turned to: into the room in the Hollow, and the island's own
## unturned frame elsewhere.
func gate_yaw(slot: int) -> float:
	return _cave.gate_yaw(slot) if _cave != null else 0.0


## Only the sealed chamber has local air; open places use their painted sky.
func air() -> Environment:
	return _cave.environment if _cave != null else null


## What the chamber is called ("THE OSSUARY"), or "" on an open island.
func room_label() -> String:
	return _cave.room_label() if _cave != null else ""


## Whether this stage is the Hollow's chamber rather than an open island.
func is_chamber() -> bool:
	return _cave != null


# --- ground ----------------------------------------------------------------

func _build_floor(data: Dictionary) -> void:
	# The wood blends turf and paths; the flat fighting bowl shades just
	# two painted layers. Both surfaces receive the same baked ground shade.
	var surface := _floor_mesh(data)
	await _checkpoint()
	var floor_material: Material
	if biome_id == "arena":
		var bowl := ShaderMaterial.new()
		bowl.shader = preload("res://scripts/roguelite/pit_floor.gdshader")
		bowl.set_shader_parameter("sand", TextureLibrary.texture("terrain_dirt"))
		await _checkpoint()
		bowl.set_shader_parameter("slate", TextureLibrary.texture("terrain_rock"))
		await _checkpoint()
		bowl.set_shader_parameter("brush", TextureLibrary.texture("terrain_noise"))
		floor_material = bowl
	else:
		floor_material = await TextureLibrary.terrain_material_paced(_floor_style(data), _pace())
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.name = "IslandFloor"
	floor_mesh.mesh = surface
	floor_mesh.material_override = floor_material
	add_child(floor_mesh)
	var earth := Geo.material(data.earth, 0.0, 0.94)
	var solid := StaticBody3D.new()
	solid.name = "IslandGround"
	add_child(solid)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	# The ground runs out past the turf on every side. The band outside the fight
	# is walkable ground the run warns about, not a fall into the sky, and the hard
	# wall stands at the far edge of it.
	box.size = Vector3((radius + OUTER_DEPTH) * 2.0, 0.7, (radius + OUTER_DEPTH) * 2.0)
	shape.shape = box
	shape.position = Vector3(0.0, -0.35, 0.0)
	solid.add_child(shape)
	# The band itself: the same earth, darker, starting exactly where the turf stops
	# and sharing its polygon, so the two planes meet without a seam or a fight for
	# the depth buffer. It is the ground a body is standing on when the run tells it
	# to go back, so it has to *be* ground and not a lip.
	var band := MeshInstance3D.new()
	band.name = "OuterBand"
	band.mesh = _band_mesh(radius + OUTER_DEPTH)
	# The ground is read from above and from the low camera behind a body, so the
	# annulus is double-sided like the turf's own shader rather than wound for one.
	var band_material := Geo.material(data.earth.darkened(0.34), 0.0, 0.97)
	band_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	band.material_override = band_material
	add_child(band)
	await _checkpoint()
	# The lip: one unlit stone drum under the turf, out of sight except at the
	# edge, so the island reads as a broken-off piece of the world rather than a
	# disc in the sky.
	var drum := Geo.cylinder(self, radius, radius * 0.97, 1.5,
		Vector3(0.0, -0.81, 0.0), earth, 48)
	drum.name = "IslandBase"
	# A rim of rock under the lip so the island reads as a broken-off piece of
	# the world rather than a disc in the sky.
	var rock := RockKit.mesh("outcrop", seed_value + 31)
	if rock != null:
		var underneath := Node3D.new()
		underneath.name = "Underside"
		add_child(underneath)
		var stone := Geo.material(data.earth.darkened(0.35), 0.0, 0.98)
		for index in 9:
			var angle := TAU * float(index) / 9.0
			var mesh := MeshInstance3D.new()
			mesh.mesh = rock
			mesh.material_override = stone
			mesh.position = Vector3(cos(angle) * radius * 0.86, -1.4,
				sin(angle) * radius * 0.86)
			mesh.scale = Vector3(4.0, 3.4, 4.0)
			mesh.rotation.y = _rng.randf_range(0.0, TAU)
			underneath.add_child(mesh)


## The island's turf: a flat fan of rings, one vertex colour per vertex. The
## colour's rgb is a broad value tint the terrain shader multiplies in; its alpha
## is the *wear* - how trodden the ground is at that point - and `terrain.gdshader`
## reads it as bare earth against the grass and the leaf litter. A mesh without a
## colour array hands the shader a white vertex, which would paint the whole island
## as dirt, so the wear lives here rather than in the material.
func _floor_mesh(data: Dictionary) -> ArrayMesh:
	var rings := FLOOR_RINGS
	var spokes := FLOOR_SPOKES
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var count := 1 + rings * spokes
	vertices.resize(count)
	normals.resize(count)
	colors.resize(count)
	vertices[0] = Vector3.ZERO
	normals[0] = Vector3.UP
	colors[0] = _floor_colour(data, 0.0, 0.0)
	var index := 1
	for ring in range(1, rings + 1):
		var reach := radius * float(ring) / float(rings)
		for spoke in spokes:
			var angle := TAU * float(spoke) / float(spokes)
			var x := cos(angle) * reach
			var z := sin(angle) * reach
			vertices[index] = Vector3(x, 0.0, z)
			normals[index] = Vector3.UP
			colors[index] = _floor_colour(data, x, z)
			index += 1
	# The centre fan, then a quad per cell. The winding is `terrain.gd`'s own:
	# the outer corner is the second vertex and the turned one the third, which is
	# the order the world's own field is wound in.
	for spoke in spokes:
		indices.append(0)
		indices.append(1 + spoke)
		indices.append(1 + (spoke + 1) % spokes)
	for ring in range(1, rings):
		var inner := 1 + (ring - 1) * spokes
		var outer := 1 + ring * spokes
		for spoke in spokes:
			var next := (spoke + 1) % spokes
			var a := inner + spoke
			var b := outer + spoke
			var c := inner + next
			var d := outer + next
			indices.append(a)
			indices.append(b)
			indices.append(c)
			indices.append(b)
			indices.append(d)
			indices.append(c)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _floor_colour(data: Dictionary, x: float, z: float) -> Color:
	# A glaze over metres of ground, not independent bright/dark fan vertices.
	# Keep the fighting space open in value; cool and quiet the ground at its lip.
	var bank := smoothstep(0.52, 1.0, Vector2(x, z).length() / radius)
	var value := lerpf(0.90, 1.0, _floor_noise(x, z, 0.10))
	return Color(value * (1.0 - 0.23 * bank), value * (1.0 - 0.16 * bank),
		value * (1.0 - 0.08 * bank), _floor_wear(data, x, z))


## The out-of-bounds band: a flat annulus from the turf's own edge to `outer`,
## cut on the same spokes as the turf so the two meet on one seam.
func _band_mesh(outer: float) -> ArrayMesh:
	var spokes := FLOOR_SPOKES
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for ring in 2:
		var reach := radius if ring == 0 else outer
		for spoke in spokes:
			var angle := TAU * float(spoke) / float(spokes)
			vertices.append(Vector3(cos(angle) * reach, 0.0, sin(angle) * reach))
			uvs.append(Vector2(cos(angle), sin(angle)) * (0.5 * reach / outer) + Vector2.ONE * 0.5)
			normals.append(Vector3.UP)
	for spoke in spokes:
		var next := (spoke + 1) % spokes
		var a := spoke
		var b := spokes + spoke
		var c := next
		var d := spokes + next
		indices.append(a)
		indices.append(b)
		indices.append(c)
		indices.append(b)
		indices.append(d)
		indices.append(c)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Wear is paint only: the central approach through the wood and the scoured
## fighting floor over the pit's shelves. No second mesh or raised trail.
func _floor_wear(data: Dictionary, x: float, z: float) -> float:
	var drift := _floor_noise(x, z, 0.105) - 0.5
	if str(data.get("id", "wilderness")) == "arena":
		# Silt in the bowl, chips of exposed bedrock, then a broken outer shelf.
		var shelf := smoothstep(0.50, 0.92, Vector2(x, z).length() / radius + drift * 0.45)
		return clampf(0.82 - 0.52 * shelf + 0.42 * drift, 0.0, 1.0)
	# A winding main tread opens into a clearing where the party lands. Its
	# shoulders (rather than the entire field) retain a little trampled litter.
	var spine := 0.13 * z + 2.8 * sin(z * 0.12 + _floor_phase.x)
	var trail := 1.0 - smoothstep(1.5, 6.3, absf(x - spine) + drift * 2.4)
	var clearing := 1.0 - smoothstep(3.0, 11.0, Vector2(x, z).length())
	return clampf(0.12 + 0.74 * maxf(trail, clearing) + 0.18 * drift, 0.0, 1.0)


## A smooth deterministic 0..1 field, seeded once per island. Three offset sines
## are cheaper than a noise texture read per vertex and cannot tile visibly.
func _floor_noise(x: float, z: float, scale: float) -> float:
	var a := sin(x * scale + _floor_phase.x) * 0.5 + 0.5
	var b := sin(z * scale * 1.31 + _floor_phase.y) * 0.5 + 0.5
	var c := sin((x + z) * scale * 0.77 + _floor_phase.z) * 0.5 + 0.5
	return a * 0.45 + b * 0.35 + c * 0.20


## Island-local grades. The wood exposes turf, leaves and clay; the pit uses
## that same height blend to let fractured slate protrude through packed silt.
## Each keeps its own style id for the material cache.
func _floor_style(data: Dictionary) -> WorldStyle:
	var key := "island_" + str(data.get("id", "wilderness"))
	var cached: WorldStyle = _floor_styles.get(key)
	if cached != null:
		return cached
	var style: WorldStyle = WorldStyleScript.night()
	style.id = key
	var ground: Dictionary = style.ground.duplicate()
	# Beyond a few body lengths, read the colour masses rather than each leaf.
	ground["detail_fade"] = Vector2(8.0, 34.0)
	ground["normal_strength"] = 0.68
	ground["blend_contrast"] = 0.44
	ground["blend_softness"] = 0.16
	match str(data.get("id", "wilderness")):
		"arena":
			# Ash-violet slate against pale worn ochre. On this flat mesh use
			# the unworn slot for the stone the silt leaves uncovered.
			ground["grass_texture"] = "terrain_rock"
			ground["grass_tint"] = Color("9596ad")
			ground["grass_dry_tint"] = Color("c3adac")
			ground["rock_tint"] = Color("ac9eae")
			ground["dirt_tint"] = Color("e0d1ce")
			ground["litter_cover"] = 0.0
			ground["dry_cover"] = 0.45
			ground["tile"] = 5.1
			ground["dirt_tile"] = 6.8
		_:
			ground["grass_tint"] = Color("b8d8cd")
			ground["grass_dry_tint"] = Color("e2d7aa")
			ground["litter_tint"] = Color("dec6aa")
			ground["dirt_tint"] = Color("e8d5b8")
			ground["rock_tint"] = Color("abbec4")
			ground["litter_cover"] = 0.38
			ground["dry_cover"] = 0.36
			ground["tile"] = 4.4
			ground["litter_tile"] = 3.8
			ground["dirt_tile"] = 6.1
	style.ground = ground
	_floor_styles[key] = style
	return style


## Grass, ferns and the rustle of them: the campaign's own ground cover, batched
## into the island's dressing. Counts come from the biome row, so the wood is
## thick with tufts and the pit has a few straws between the stones.
func _scatter_ground_cover(data: Dictionary) -> void:
	if _dressing == null:
		return
	var style: WorldStyle = _floor_style(data)
	var area := PI * radius * radius
	var cover := WorldStyle.new()
	cover.id = style.id
	cover.grass = style.grass.duplicate()
	cover.grass["count"] = roundi(area * float(data.get("grass", 0.3)))
	cover.grass["range"] = 64.0
	# The atlas already contains the pigment. Multiplying it by a second
	# near-black green made the sunlit clay look dotted with black stamps.
	var pit := biome_id == "arena"
	cover.grass["radius"] = radius
	# The lift is a plane. Neighbouring height probes cannot reject a clump.
	cover.grass["max_slope"] = 90.0
	cover.grass["tints"] = [Color("dac38e"), Color("dac99d"), Color("c6b489")] if pit else [
		Color("bbc6a3"), Color("98b7a9"), Color("d9cc95"), Color("bbc784")]
	cover.grass["shade_tint"] = Color("a08c73") if pit else Color("81978b")
	cover.grass["scale"] = Vector2(0.34, 0.67) if pit else Vector2(0.44, 0.90)
	# A clump's height window is the campaign's field, and this island stands six
	# hundred metres up in the sky: without its own window every candidate is
	# rejected as "out of range" and the floor comes back bare.
	cover.grass["height_range"] = Vector2(global_position.y - 60.0,
		global_position.y + 60.0)
	cover.ground_cover = {}
	for key in style.ground_cover:
		var cfg: Dictionary = (style.ground_cover[key] as Dictionary).duplicate()
		cfg["count"] = roundi(area * float(data.get("ferns", 0.04))) \
			if str(key) == "ferns" else 0
		cfg["range"] = 64.0
		cfg["radius"] = radius
		cfg["max_slope"] = 90.0
		cfg["tints"] = [Color("99b8a7"), Color("c2cd99")]
		cfg["shade_tint"] = Color("7b947f")
		cfg["height_range"] = cover.grass["height_range"]
		cover.ground_cover[key] = cfg
	var centre := global_position
	var inside := func(point: Vector2) -> Vector3:
		return Vector3(point.x, centre.y, point.y)
	var outside := func(point: Vector2) -> bool:
		var p := point - Vector2(centre.x, centre.z)
		if p.length() > radius - 2.0 or blocked(p, 0.5):
			return true
		if pit:
			return p.length() < radius * 0.74 # the fight scours the sand clean
		return _floor_wear(data, p.x, p.y) > 0.53 or _floor_noise(p.x, p.y, 0.24) < 0.36
	await GrassField.build_paced(_dressing, cover, inside, outside, seed_value + 977, Callable(), _pace())


## The edge of the island, and the reason a body can see it coming.
##
## The fight ring is `radius`. Planted on the band outside it is a treeline (or,
## under ground, a broken rock line) standing up into the weather, and the fog is
## three veils deep: a haze at the turf's edge, a wall of it behind the trees, and
## a thicker one at the far wall. A body may walk between the trees and out into
## the band - the run does not put an invisible wall at the edge of the fight - and
## `RunDirector` is what answers for it: a warning, then the middle of the map and
## a share of the body's life.
func _build_boundary(data: Dictionary) -> void:
	await _plant_bounds()
	await _checkpoint()
	var solid := StaticBody3D.new()
	solid.name = "IslandWall"
	add_child(solid)
	var outer := radius + OUTER_DEPTH
	var segments := 28
	var step := TAU / float(segments)
	var chord := 2.0 * (outer + 0.7) * sin(step * 0.5) + 0.6
	for index in segments:
		var angle := step * float(index)
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(chord, float(data.wall_height), 0.6)
		shape.shape = box
		shape.position = Vector3(cos(angle) * (outer + 0.9),
			float(data.wall_height) * 0.5, sin(angle) * (outer + 0.9))
		shape.rotation.y = -angle
		solid.add_child(shape)
	_build_boundary_mist(data)


## Three banks in one transparent submission. Their crests rise and fall at
## different bearings; density runs to zero *before* they meet the sky.
func _build_boundary_mist(data: Dictionary) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var spokes := 64
	var tint: Color = data.fog
	for bank in 3:
		var reach := radius + float([0.5, 3.4, OUTER_DEPTH + 1.1][bank])
		var first := bank * spokes * 3
		for i in spokes:
			var angle := TAU * float(i) / float(spokes)
			var phase := float(bank) * 1.8 + _floor_phase.x
			var roll := 0.50 + 0.29 * sin(3.0 * angle + phase) + 0.20 * sin(7.0 * angle - phase)
			var crest := float(data.wall_height) * (0.44 + 0.53 * roll)
			var density := (0.19 + 0.07 * bank) * (0.64 + 0.36 * roll) * _fog_scale
			var foot := Vector3(cos(angle) * reach, -0.45, sin(angle) * reach)
			for level in 3:
				var fraction := float(level) * 0.5
				tint.a = density * (1.0 - fraction) * (1.0 - fraction)
				st.set_color(tint)
				st.add_vertex(foot + Vector3.UP * fraction * crest)
			var a := first + i * 3
			var b := first + ((i + 1) % spokes) * 3
			for level in 2:
				for idx in [a, a + 1, b, b, a + 1, b + 1]:
					st.add_index(idx + level)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var fog := MeshInstance3D.new()
	fog.name = "BoundaryFog"
	fog.mesh = st.commit()
	fog.material_override = material
	fog.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(fog)


## The island's bound, planted. A line of solid trees standing in the band past
## the turf, with gaps wide enough to walk out through - which is the point,
## because what happens out there is the run's business and not an invisible
## wall's.
func _plant_bounds() -> void:
	var solid := StaticBody3D.new()
	solid.name = "BoundsSolids"
	solid.collision_layer = 1
	solid.collision_mask = 0
	add_child(solid)
	await _plant_bounds_wood(solid)


func _tree_variants(species: Dictionary, offset: int, limit: int = -1) -> Array[Dictionary]:
	if _tree_seed != seed_value:
		_tree_seed = seed_value
		_tree_templates.clear()
	var key := [species.id, offset, limit]
	if _tree_templates.has(key):
		return _tree_templates[key]
	var variants: Array[Dictionary] = []
	await TreeKit.fill_variants(variants, species, seed_value + offset, limit, _pace())
	# Don't publish a partial recipe, or pollute a different run's cache if a
	# second world started building during the yield.
	if _tree_seed == seed_value:
		_tree_templates[key] = variants
	return variants


## The wood's line: dead snags and briar pines, the two species that read as a
## treeline at night instead of a forest, two rows deep in the fog.
func _plant_bounds_wood(solid: StaticBody3D) -> void:
	var style: WorldStyle = WorldStyleScript.night()
	var planted := 0
	for species_id in ["hollow_snag", "briar_pine", "ironoak"]:
		var species: Dictionary = style.species_by_id(str(species_id))
		if species.is_empty():
			continue
		var variants := await _tree_variants(species, 617 + planted * 41, 2)
		# Two builds of each species and a dozen of each: enough trees to read as a
		# treeline from inside the ring, spaced far enough apart to walk out between.
		for variant in variants:
			var trunks: Array[Dictionary] = []
			var leaves: Array[Dictionary] = []
			# Seven trees a variant round the small ring - and the pit's ring is
			# still small, so its treeline is the seven it was planted with. The
			# wood's line follows the ring's length and not the island's area.
			for _copy in maxi(7, roundi(7.0 * sqrt(_growth()))):
				await _checkpoint()
				var angle := _rng.randf_range(0.0, TAU)
				var distance := radius + _rng.randf_range(1.0, OUTER_DEPTH - 2.0)
				var at := Vector3(cos(angle) * distance, 0.0, sin(angle) * distance)
				var scale_at := _rng.randf_range(0.95, 1.5)
				var xform := Transform3D(Basis(Vector3.UP, _rng.randf_range(0.0, TAU))
					.scaled(Vector3.ONE * scale_at), at)
				trunks.append({"transform": xform,
					"color": _pick(species.get("bark_tints", []), Color.WHITE, _rng)})
				if variant.get("leaves") != null:
					leaves.append({"transform": xform,
						"color": _pick(species.get("tints", []), Color.WHITE, _rng)})
				TreeKit.add_trunk_solids(solid, at, variant, scale_at)
				_spawn_solids.add_shape(solid.get_child(-1) as CollisionShape3D)
				_shade_tree(at, variant, scale_at)
			WorldScatter.cluster(_dressing, "Bounds_Trunk_%s_%d" % [species_id, planted],
				variant["trunk"], TextureLibrary.bark_material(String(variant["bark"])), trunks)
			if variant.get("leaves") != null and not leaves.is_empty():
				WorldScatter.cluster(_dressing, "Bounds_Leaves_%s_%d" % [species_id, planted],
					variant["leaves"], TextureLibrary.foliage_material_tuned(
						String(variant["leaves_texture"]), variant.get("wind", Vector2(0.08, 1.0))), leaves)
			planted += 1
			await _checkpoint()


func apply_lighting(atmosphere: WorldEnvironmentKit) -> void:
	if _cave != null:
		atmosphere.indoors(air())
	else:
		atmosphere.outdoors(biome_id, _sky_tint, _fog_scale)


# --- the two open biomes ---------------------------------------------------

## The wood's own raised ground: terraces with a span between them, towers, the
## plinths a body hops up and the walls it fights behind (`stage_relief.gd`),
## stood out of the island's stone and the wood's own timber.
##
## The ground the run has already claimed is passed in and kept out of: the
## party's own entry line, the reward cluster its chests and gates stand in, and
## the middle a stray body is put back on. What comes back is every footprint -
## `[centre, radius]` in the island's frame - and `blocked` is how the trees and
## the waves read it.
func _build_relief() -> void:
	var solid := StaticBody3D.new()
	solid.name = "ReliefSolids"
	solid.collision_layer = 1
	solid.collision_mask = 0
	add_child(solid)
	# The village kit's own stone and timber. A cold material can load both a
	# colour and a normal map; don't collect all three pairs into one slice.
	var granite := TextureLibrary.granite_material(Color(0.54, 0.50, 0.44))
	await _checkpoint()
	var paving := TextureLibrary.paving_material(Color(0.60, 0.56, 0.50))
	await _checkpoint()
	var timber := TextureLibrary.building_material("timber", Color("82735c"))
	await _checkpoint()
	_relief_sites = Relief.wood(self, solid, radius, _relief_keep(), granite, paving, timber,
		seed_value + 4231, _layout())
	for holder: CollisionShape3D in solid.get_children():
		_spawn_solids.add_shape(holder)


## The ground the run's own fixtures already stand on, as `[point, radius]` in the
## island's frame: the reward cluster (its anchor, the ring of chests round it and
## the fan the gates stand in), the entry line the party lands on, and the middle a
## body that strays is set back down on.
func _relief_keep() -> Array:
	return [
		[Vector2.ZERO, 11.0],
		[Vector2(0.0, radius * 0.34), 14.0],
		[Vector2(0.0, radius * 0.62), 11.0],
	]


## Whether a point of the island's frame is inside the ground the relief stands
## on, `margin` metres out from it: what a tree and a wave's post each ask before
## they are put anywhere.
func blocked(point: Vector2, margin: float = 0.0) -> bool:
	for entry in _relief_sites:
		if point.distance_to(entry[0]) < float(entry[1]) + margin:
			return true
	return false


## How much more island there is than the one the open biomes were dressed for,
## by area: 1.0 at `AUTHORED_RADIUS`, 4.0 on the wood's sixty-eight metre ring.
func _growth() -> float:
	var ratio := radius / AUTHORED_RADIUS
	return ratio * ratio


func _build_wood(_data: Dictionary) -> void:
	var style: WorldStyle = WorldStyleScript.night()
	var species_ids := ["ironoak", "briar_pine", "hollow_snag"]
	# The bark a body meets hangs off a real body: a collision shape parented to a
	# plain node is not in the physics world at all, which is why the wood's trees
	# could be walked straight through.
	var solid := StaticBody3D.new()
	solid.name = "WoodSolids"
	solid.collision_layer = 1
	solid.collision_mask = 0
	add_child(solid)
	var planted := 0
	for species_id in species_ids:
		var species: Dictionary = style.species_by_id(str(species_id))
		if species.is_empty():
			continue
		var variants := await _tree_variants(species, planted * 31 + 11)
		for variant in variants:
			var trunks: Array[Dictionary] = []
			var leaves: Array[Dictionary] = []
			# Four copies of every variant was the small island's wood. The count
			# grows with the island's own area, so the trees keep their spacing
			# instead of thinning to a fourth of it.
			var copies := maxi(2, roundi(4.0 * _growth()))
			for _copy in copies:
				await _checkpoint()
				var angle := _rng.randf_range(0.0, TAU)
				var distance := sqrt(_rng.randf()) * (radius - 5.0)
				var at := Vector3(cos(angle) * distance, 0.0, sin(angle) * distance)
				if absf(at.x) < 4.0 and at.z > radius * 0.35:
					continue
				# A trunk grown out of a terrace's stone is a tree in a rock: the
				# relief's footprints are handed back for exactly this.
				if blocked(Vector2(at.x, at.z), 1.8):
					continue
				var scale_at := _rng.randf_range(0.85, 1.25)
				var basis := Basis(Vector3.UP, _rng.randf_range(0.0, TAU)) .scaled(Vector3.ONE * scale_at)
				var xform := Transform3D(basis, at)
				trunks.append({"transform": xform,
					"color": _pick(species.get("bark_tints", []), Color.WHITE, _rng)})
				if variant.get("leaves") != null:
					leaves.append({"transform": xform,
						"color": _pick(species.get("tints", []), Color.WHITE, _rng)})
				# The trunk's collider stands where the trunk stands: the tree
				# itself is a multimesh cell, its bark is this one body.
				TreeKit.add_trunk_solids(solid, at, variant, scale_at)
				_spawn_solids.add_shape(solid.get_child(-1) as CollisionShape3D)
				_shade_tree(at, variant, scale_at)
			WorldScatter.cluster(_dressing, "Trunk_%s_%d" % [species_id, planted],
				variant["trunk"], TextureLibrary.bark_material(String(variant["bark"])), trunks)
			if variant.get("leaves") != null and not leaves.is_empty():
				WorldScatter.cluster(_dressing, "Leaves_%s_%d" % [species_id, planted],
					variant["leaves"], TextureLibrary.foliage_material_tuned(
						String(variant["leaves_texture"]), variant.get("wind", Vector2(0.08, 1.0))), leaves)
			planted += 1
			await _checkpoint()
	_scatter_rocks("boulder", roundi(10.0 * _growth()), 0.8, 1.7)
	_finish_ground_shade()


func _build_pit(_data: Dictionary) -> void:
	# The seed-independent stadium is indexed offline; lights, contact posts
	# and fight dressing below are still built at their original positions.
	var shell := MeshInstance3D.new()
	shell.name = "PaintedAmphitheatre"
	if _pit_shell_mesh == null:
		_pit_shell_mesh = load(PIT_SHELL) as ArrayMesh
	shell.mesh = _pit_shell_mesh
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_props.add_child(shell)
	await _checkpoint()
	var solid := StaticBody3D.new()
	solid.name = "PitPillars"
	add_child(solid)
	var fire := CampKit.Merged.new()
	var fire_rng := RandomNumberGenerator.new()
	fire_rng.seed = seed_value + 191
	var columns := 16
	for index in columns:
		await _checkpoint()
		var angle := TAU * float(index) / float(columns)
		var at := Vector3(cos(angle) * (radius - 3.0), 0.0, sin(angle) * (radius - 3.0))
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(1.2, 4.8, 1.2)
		shape.shape = box
		shape.position = at + Vector3(0.0, 2.4, 0.0)
		solid.add_child(shape)
		_spawn_solids.add_shape(shape)
		_shade.column(at, box.size.y, box.size.x * 0.5)
		if index % 4 == 0:
			var bowl_at := Vector3(cos(angle + 0.14) * (radius - 5.4), 0.0,
				sin(angle + 0.14) * (radius - 5.4))
			fire.group = Transform3D(Basis.IDENTITY, bowl_at)
			FireFx.flame_cards(fire, TextureLibrary.flame_material(), fire_rng, 1.30, 1.56)
			var light := OmniLight3D.new()
			light.light_color = Color(1.0, 0.58, 0.24)
			light.light_energy = 2.0
			light.omni_range = 12.0
			light.position = bowl_at + Vector3.UP * 1.9
			_props.add_child(light)
	fire.commit(_props, "BrazierFlames", false)
	# Broken stones scattered across the floor: cover, not decoration.
	_scatter_rocks("cobble", 9, 0.7, 1.4)
	await _checkpoint()
	await _dress_pit()
	WorldEnvironmentKit.budget_practicals(self)
	_finish_ground_shade()


func _shade_tree(at: Vector3, variant: Dictionary, scale_at: float) -> void:
	_shade.tree(at, float(variant.height) * scale_at, float(variant.base_radius) * scale_at,
		float(variant.radius) * scale_at, variant.leaves != null)


func _finish_ground_shade() -> void:
	# Keep the style cache immutable. The opaque annulus samples the same image
	# through its AO slot; the turf samples it in its existing terrain pass.
	var turf := $IslandFloor as MeshInstance3D
	var mat := turf.material_override.duplicate() as ShaderMaterial
	turf.material_override = mat
	var band := $OuterBand.material_override as StandardMaterial3D
	band.ao_texture = _shade.bind(mat, global_position)
	band.ao_light_affect = 1.0
	band.ao_enabled = true
	_shade = null


## The wardens' gallows, clootie trees and offerings stand inside the ruined
## galleries. Keep their solid footprints and the clear floor between them.
##
## Everything merges into one mesh per prop (`CampKit`), the colliders are the ones
## a body could lean on, and nothing hangs lower than a standing head: the ring is
## a fight, and a doodad must never fold a fighter into a crouch on its way past.
func _dress_pit() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + 5501
	var mats := await CampKit.materials_paced(_pace())
	var solid := StaticBody3D.new()
	solid.name = "PitDressing"
	solid.collision_layer = 1
	solid.collision_mask = 0
	add_child(solid)
	var iron := {"iron": mats["char"], "steel": mats["stone"]}
	# Gibbets between the columns: two forked posts, a crossbar, and the cage under
	# it. They stand at the rim, clear of the fighting ground in the middle.
	for index in 3:
		await _checkpoint()
		var angle := TAU * (float(index) + 0.5) / 3.0 + 0.35
		var at := Vector3(cos(angle) * (radius - 4.4), 0.0, sin(angle) * (radius - 4.4))
		_gibbet(_prop_host(at, rng), mats, iron, solid, rng)
	# Every other column carries a cage off its capital, on a chain, above the
	# shoulders: the colonnade is where the pit keeps what is left of the last
	# bodies it took.
	var hung := CampKit.Merged.new()
	for index in range(0, 16, 4):
		await _checkpoint()
		var pier_angle := TAU * float(index) / 16.0
		var pier := Vector3(cos(pier_angle), 0.0, sin(pier_angle)) * (radius - 3.0)
		var hook := pier + Vector3(-sin(pier_angle), 0.0, cos(pier_angle)) * 1.35
		hung.group = Transform3D.IDENTITY
		CampKit.add_beam(hung, pier + Vector3.UP * 4.82, hook + Vector3.UP * 4.86,
			0.085, iron["iron"], 5)
		hung.group = Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)), hook)
		CampKit.add_beam(hung, Vector3(0.0, 4.86, 0.0), Vector3(0.0, 4.42, 0.0), 0.026,
			mats["rag"], 4)
		_cage(hung, mats, iron, Vector3(0.0, 4.42, 0.0), rng)
	hung.commit(_props, "ColumnCages")
	await _checkpoint()
	# The wardens' string-work and their trees, along the rim either side of them.
	for index in 3:
		await _checkpoint()
		var angle := TAU * (float(index) + 0.5) / 3.0 - 0.45
		var at := Vector3(cos(angle) * (radius - 4.8), 0.0, sin(angle) * (radius - 4.8))
		CampKit.rag_tree(_prop_host(at, rng), mats, solid, 761 + index * 53)
	for index in 2:
		await _checkpoint()
		var angle := -PI * 0.5 + (0.85 if index == 0 else -0.85)
		var at := Vector3(cos(angle) * (radius - 5.6), 0.0, sin(angle) * (radius - 5.6))
		CampKit.wicker_effigy(_prop_host(at, rng), mats, solid, 811 + index * 29)
	await _checkpoint()
	var web_angle := PI * 0.5 + 0.32
	CampKit.charm_web(_prop_host(Vector3(cos(web_angle) * (radius - 5.2), 0.0,
		sin(web_angle) * (radius - 5.2)), rng), mats, solid, 3.4, 2.0, 877)
	# The small work: one merged batch, so a floor covered in bones, pots, masks and
	# stakes is a single mesh and not thirty.
	var clutter := CampKit.Merged.new()
	for index in 7:
		await _checkpoint()
		var angle := TAU * (float(index) + 0.25) / 7.0
		var distance := radius - rng.randf_range(6.0, 8.5)
		var at := Vector3(cos(angle) * distance, 0.0, sin(angle) * distance)
		var yaw := rng.randf_range(0.0, TAU)
		match index % 4:
			0:
				CampKit.bone_heap(clutter, mats, at, yaw, 913 + index)
			1:
				CampKit.pot_stack(clutter, mats, at, yaw, 947 + index)
			2:
				CampKit.mask_stake(clutter, mats, at, yaw, 971 + index)
			_:
				CampKit.skull_stakes(clutter, mats, at, yaw, 3, 0.7, 1009 + index)
	clutter.commit(self, "PitClutter", false)
	await _checkpoint()
	# The offering stone and its skull ring, on the entry side where a party walks
	# in and can see what kind of host the pit is.
	var offering_angle := PI * 0.5 + 0.9
	var offering_at := Vector3(cos(offering_angle) * (radius - 7.2), 0.0,
		sin(offering_angle) * (radius - 7.2))
	var offering := CampKit.Merged.new()
	CampKit.offering_stone(offering, mats, offering_at, rng.randf_range(0.0, TAU), 1031)
	CampKit.skull_ring(offering, mats, offering_at + Vector3(1.1, 0.0, 0.4), 1.5, 7, 1039)
	CampKit.add_collider(solid, Transform3D.IDENTITY, Vector3(1.5, 0.8, 1.1),
		offering_at + Vector3(0.0, 0.4, 0.0))
	offering.commit(self, "PitOffering")
	await _checkpoint()
	# A cauldron over coals, burning cold: the one light at the edge of the ring,
	# and the wrong colour for it.
	var cauldron_angle := -PI * 0.5 - 1.0
	var cauldron := Node3D.new()
	cauldron.position = Vector3(cos(cauldron_angle) * (radius - 6.4), 0.0,
		sin(cauldron_angle) * (radius - 6.4))
	add_child(cauldron)
	var pot := CampKit.Merged.new()
	CampKit.cauldron(pot, mats, Vector3.ZERO, rng.randf_range(0.0, TAU), 1.0)
	FireFx.flame_cards(pot, CampDressing.cold_flame(), rng, 0.40, 0.88)
	pot.commit(cauldron, "Cauldron")
	var glow := OmniLight3D.new()
	glow.light_color = Color(0.52, 0.68, 1.0)
	glow.light_energy = 1.4
	glow.omni_range = 9.0
	glow.position = Vector3(0.0, 1.4, 0.0)
	cauldron.add_child(glow)
	for holder: CollisionShape3D in solid.get_children():
		_spawn_solids.add_shape(holder)
	await _checkpoint()
	# The blood of the last fight, laid flat on the sand where the waves met.
	var stains := CampKit.Merged.new()
	var variants := CampDressing.stain_materials()
	for index in 9:
		var angle := rng.randf_range(0.0, TAU)
		var distance := sqrt(rng.randf()) * (radius - 6.0)
		var at := Vector3(cos(angle) * distance, 0.03, sin(angle) * distance)
		CampDressing.add_stain(stains, Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)),
			at), rng.randf_range(0.7, 1.9), rng.randf_range(0.8, 1.5),
			index % variants.size())
	stains.commit(self, "PitBlood", false)


## One prop host: the woodland's builders lay their geometry out around the host's
## own transform, so the host is what stands a prop somewhere.
func _prop_host(at: Vector3, rng: RandomNumberGenerator) -> Node3D:
	var host := Node3D.new()
	host.position = at
	host.rotation.y = rng.randf_range(0.0, TAU)
	add_child(host)
	return host


## Two forked posts, a crossbar and a hanging cage: the pit's own gallows, built to
## the camp's recipe. The cage's floor hangs at 2.6 m - above every standing head,
## which is what keeps the doodads off the fighters' shoulders - and the two posts
## are the only part of it a body can walk into.
func _gibbet(host: Node3D, mats: Dictionary, iron: Dictionary, solids: StaticBody3D,
		rng: RandomNumberGenerator) -> void:
	var m := CampKit.Merged.new()
	var base := host.transform
	for side in [-1.0, 1.0]:
		CampKit.add_ball(m, 0.26, Vector3(side * 1.25, 0.02, 0.0), mats["boulder_stone"],
			Vector3(1.2, 0.4, 1.2), 7, 4)
		CampKit.add_beam(m, Vector3(side * 1.25, -0.18, 0.0),
			Vector3(side * 1.18, 3.72, side * 0.04), 0.12, mats["twig_dark"], 6, 0.09)
		CampKit.add_collider(solids, base, Vector3(0.26, 3.6, 0.26),
			Vector3(side * 1.22, 1.8, 0.0))
	CampKit.add_beam(m, Vector3(-1.34, 3.64, 0.0), Vector3(1.34, 3.64, 0.02), 0.10,
		mats["drift"], 6, 0.085)
	# A cold lantern lashed under the crossbar: the gallows is the one thing out at
	# the rim that a body can see from the middle of the ring.
	CampKit.add_beam(m, Vector3(0.62, 3.60, 0.02), Vector3(0.62, 3.22, 0.02), 0.010,
		mats["rag"], 3)
	CampKit.add_ball(m, 0.085, Vector3(0.62, 3.14, 0.02), mats["ember"], Vector3(1.0, 1.5, 1.0), 7, 4)
	var lantern := OmniLight3D.new()
	lantern.light_color = Color(0.62, 0.78, 1.0)
	lantern.light_energy = 1.6
	lantern.omni_range = 9.0
	lantern.position = Vector3(0.62, 3.1, 0.02)
	host.add_child(lantern)
	# The rope, then the cage under it.
	CampKit.add_beam(m, Vector3(0.0, 3.60, 0.0), Vector3(0.02, 3.02, 0.0), 0.026,
		mats["rag"], 4)
	_cage(m, mats, iron, Vector3(0.02, 3.02, 0.0), rng)
	m.commit(host, "Gibbet")


## One iron gibbet cage hung from `top`: three hoops, eight bars, a barred floor and
## the bones of whoever was left in it. Its floor sits 1.14 m under `top`, so a cage
## hung off a column's capital clears every standing head in the ring.
func _cage(m, mats: Dictionary, iron: Dictionary, top: Vector3, rng: RandomNumberGenerator) -> void:
	for row in [0.0, -0.55, -1.06]:
		CampKit.add_ring(m, top + Vector3(0.0, row, 0.0), 0.0, 0.44, 0.50, iron["iron"],
			0.0, 12, 4)
	for bar in 8:
		var angle := TAU * float(bar) / 8.0
		var foot := top + Vector3(cos(angle) * 0.45, -1.06, sin(angle) * 0.45)
		CampKit.add_beam(m, foot, foot + Vector3(0.0, 1.06, 0.0), 0.022, iron["steel"], 4)
	CampKit.add_cyl_disc(m, 0.47, 0.05, top + Vector3(0.0, -1.08, 0.0), iron["iron"], 12)
	# What the cage was for.
	CampKit.add_skull(m, mats, top + Vector3(0.02, -0.88, 0.06), 0.4, 0.55, true)
	CampKit.add_beam(m, top + Vector3(-0.22, -0.62, -0.05), top + Vector3(0.24, -0.70, 0.12),
		0.026, mats["bone"], 3, 0.012)
	CampKit.add_beam(m, top + Vector3(-0.10, -0.78, 0.18), top + Vector3(0.14, -0.88, 0.24),
		0.020, mats["bone"], 3, 0.010)
	for strip in 3:
		CampKit.add_box(m, Vector3(0.10, rng.randf_range(0.28, 0.46), 0.02),
			top + Vector3(rng.randf_range(-0.3, 0.3), -0.45, 0.46), mats["rag"],
			rng.randf_range(-0.3, 0.3), 0.0, rng.randf_range(-0.2, 0.2))


func _scatter_rocks(kind: String, copies: int, min_scale: float, max_scale: float) -> void:
	var mesh := RockKit.mesh(kind, seed_value + kind.hash())
	if mesh == null:
		return
	var stone := Geo.material(Color(0.24, 0.23, 0.21), 0.0, 0.95)
	var instances: Array[Dictionary] = []
	for _index in copies:
		var angle := _rng.randf_range(0.0, TAU)
		var distance := _rng.randf_range(radius * 0.35, radius - 4.0)
		var scale_at := _rng.randf_range(min_scale, max_scale)
		var transform_at := Transform3D(
			Basis(Vector3.UP, _rng.randf_range(0.0, TAU)).scaled(Vector3(scale_at, scale_at * 0.7, scale_at)),
			Vector3(cos(angle) * distance, 0.0, sin(angle) * distance))
		instances.append({"transform": transform_at})
		_spawn_solids.add_bounds(transform_at * mesh.get_aabb())
	WorldScatter.batch(_dressing, "Rocks_%s" % kind, mesh, stone, instances, 20.0)


func _build_litter(data: Dictionary) -> void:
	# One small static surface per material, not one submission per pebble.
	var litter := CampKit.Merged.new()
	var bone := Geo.material(Color(0.72, 0.66, 0.53), 0.0, 0.75)
	# A pebble, not a hole: the second litter tone is mid-stone, never near-black,
	# because a flat dark decal on a lit floor reads as a gap in it.
	var stone := Geo.material(Color(0.34, 0.31, 0.26), 0.0, 0.95)
	for index in 20:
		var angle := _rng.randf_range(0.0, TAU)
		var distance := sqrt(_rng.randf()) * (radius - 3.0)
		var at := Vector3(cos(angle) * distance, 0.02, sin(angle) * distance)
		var size := Vector3(_rng.randf_range(0.16, 0.4), 0.05, _rng.randf_range(0.1, 0.24))
		CampKit.add_box(litter, size, at, bone if index % 3 == 0 else stone,
			_rng.randf_range(0.0, TAU), 0.0, _rng.randf_range(-0.1, 0.1))
	litter.commit(_dressing, "FloorLitter", false)
	if str(data.get("id", "wilderness")) == "wilderness":
		await _build_leaf_drifts()


## Fallen leaves in drifts, out of the foliage atlas the wood's own trees are
## painted from: a flat card of leaves lying on the turf is what makes a wood
## floor read as a wood floor rather than as a lawn, and two batched cards cost
## the island four draw calls. `UV2` is the foliage shader's wind weight, held at
## zero, so a leaf on the ground stays where it fell.
func _build_leaf_drifts() -> void:
	var leaves_id := "leaves_amber"
	var material := TextureLibrary.foliage_material_tuned(leaves_id, Vector2(0.0, 1.0))
	var cells := mini(2, TextureLibrary.cell_count(leaves_id))
	if cells <= 0:
		return
	var piles: Array = []
	for cell_index in cells:
		piles.append([] as Array[Dictionary])
	# Finger-length leaves tumble into small drifts, rather than printing
	# the same black crown-sized silhouette over the forest floor.
	var cards := roundi(420.0 * _growth())
	for _index in cards:
		if _index % 128 == 0:
			await _checkpoint()
		var angle := _rng.randf_range(0.0, TAU)
		var distance := sqrt(_rng.randf()) * (radius - 3.0)
		var size := _rng.randf_range(0.15, 0.37)
		var basis := Basis(Vector3.UP, _rng.randf_range(0.0, TAU)).scaled(
			Vector3(size, 1.0, size))
		var shade := _rng.randf_range(0.75, 1.05)
		(piles[_rng.randi_range(0, cells - 1)] as Array[Dictionary]).append({
			"transform": Transform3D(basis, Vector3(cos(angle) * distance, 0.022,
				sin(angle) * distance)),
			"color": Color(0.82 * shade, 0.74 * shade, 0.58 * shade)})
	for cell_index in cells:
		var instances: Array[Dictionary] = piles[cell_index]
		if instances.is_empty():
			continue
		await WorldScatter.batch_paced(_dressing, "LeafDrift_%d" % cell_index,
			_leaf_card(TextureLibrary.atlas_cell(leaves_id, cell_index)),
			material, instances, 48.0, {"cast_shadow": false}, _pace())


## One atlas cell laid flat: four vertices, two triangles, the cell's own rect as
## its UVs.
static func _leaf_card(cell: Rect2) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corners: Array[Vector2] = [Vector2(-0.5, -0.5), Vector2(0.5, -0.5),
		Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]
	var uvs: Array[Vector2] = [Vector2(cell.position.x, cell.end.y),
		Vector2(cell.end.x, cell.end.y), Vector2(cell.end.x, cell.position.y),
		Vector2(cell.position.x, cell.position.y)]
	for corner in [0, 1, 2, 0, 2, 3]:
		var point: Vector2 = corners[corner]
		st.set_normal(Vector3.UP)
		st.set_uv(uvs[corner])
		st.set_uv2(Vector2(0.0, 0.0))
		st.set_color(Color.WHITE)
		st.add_vertex(Vector3(point.x, 0.0, point.y))
	return st.commit()


static func _pick(values: Array, fallback: Color,
		rng: RandomNumberGenerator) -> Color:
	if values.is_empty():
		return fallback
	var value: Variant = values[rng.randi_range(0, values.size() - 1)]
	if value is Color:
		return value
	return fallback
