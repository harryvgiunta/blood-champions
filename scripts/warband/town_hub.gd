extends Node3D
## The campaign's first town: a stockade settlement on the north road.
##
## It is the loop's home end. A leaning stake ring stands on the field with the
## antler gate to the road and an open east passage to the guildhall:
## stick longhouses with their backs to the stakes, round wattle dwellings, an
## open stall, the wardens' offering ground, and a fire in the middle of it all.
## The five sworn mercenaries stand around that fire as real `WarbandBody` bodies
## under the real `PossessionController`, the local soul starts inside the first
## of them, and every service the loop needs is a node you can walk up to: the
## shared stash chest, the Gold recruiter's booth, the quartermaster's shop, the
## three keepers' counters (Orla, Brann, Vey), the Armory and the Start Run
## Portal.
##
## Behind every counter stands a keeper - an armoured humanoid, one of the five
## who run this place - and every one of them is a `G` away: there is no board of
## orders and no arrow over a head, because the town sells, buys and forges and
## has nothing to ask of anybody. Three archers of the watch hold the gate and
## shoot what comes up the road at it.
##
## There is no combat in the square itself: nothing hostile is fielded inside the
## stakes. The watch is the one armed thing here, and it only ever aims outward,
## at the world's own hostiles.
##
## Nothing here re-implements a service; this scene only places them and resolves
## which one a standing body is next to (`interact_at`).

const ControllerScript = preload("res://scripts/warband/possession_controller.gd")
const PointerGate = preload("res://scripts/pointer_gate.gd")
const ClearingScript = preload("res://scripts/warband/camp_clearing.gd")
const VillageKit = preload("res://scripts/world/village_kit.gd")
const SignKit = preload("res://scripts/world/sign_kit.gd")
const TerrainScript = preload("res://scripts/warband/terrain.gd")
const QuartermasterScript = preload("res://scripts/warband/quartermaster_menu.gd")
const VendorMenuScript = preload("res://scripts/warband/vendor_menu.gd")
const HudScript = preload("res://scripts/warband/warband_hud.gd")
const ScreenScript = preload("res://scripts/warband/warband_screen.gd")
const PaperdollScript = preload("res://scripts/warband/warband_paperdoll.gd")
const Geo = preload("res://scripts/geo.gd")
const Contracts = preload("res://scripts/warband/warband_contracts.gd")
const WarbandState = preload("res://scripts/warband/warband_state.gd")
const VoiceScript = preload("res://scripts/audio/voice.gd")
const FireFx = preload("res://scripts/world/fire_fx.gd")
const Landmark = preload("res://scripts/warband/town_landmarks.gd")
const FolkScript = preload("res://scripts/warband/town_folk.gd")
const GuardScript = preload("res://scripts/warband/town_guard.gd")
const DressingScript = preload("res://scripts/warband/town_dressing.gd")
const Perf = preload("res://scripts/perf_probe.gd")
const ForgePanelScript = preload("res://scripts/roguelite/town_forge_panel.gd")
const ArmoryScript = preload("res://scripts/warband/town_armory.gd")

## How close a body must stand to the chest, the desks and the run's two fixtures.
const SERVICE_REACH := 3.0
## The town is a ring now, not a room: this is the stake wall a body stands
## inside, and the dressing mirrors it so the two can never drift apart.
const WALL_RADIUS := 22.0
## The gap in the north wall the trail comes in through.
const NORTH_GATE_HALF := 5.0
## The stakes' lean, the gate's height and the seed the ring is rebuilt from.
const GATE_HEIGHT := 4.6
## Where the gate's name board hangs: east of the hide banner in the middle of the
## span, inside the posts.
const SIGN_BOARD_X := 2.7
const GATE_SEED := 19
const WALL_SEED := 7719
## The hall's +Z face looks west across the stockade into the passage between
## Brann's counter and Vey's longhouse. Leave the original north road alone.
const ARMORY_DOOR_X := WALL_RADIUS + 1.0
const ARMORY_LANE_Z := -3.0
const ARMORY_PLOT := Rect2(ARMORY_DOOR_X, ARMORY_LANE_Z - ArmoryScript.HALF.x,
	ArmoryScript.HALF.y * 2.0, ArmoryScript.HALF.x * 2.0)
const GATE_GAPS := [-0.05, 0.0, 0.05, atan2(WALL_RADIUS, ARMORY_LANE_Z)]
## Standalone bodies use an origin-centred square clamp. It must include the
## gallery's far firing line and leave the whole capsule on supported ground.
const BODY_BOUNDS := ARMORY_DOOR_X + ArmoryScript.HALF.y * 2.0 + 2.0
## How deep the wood the settlement is cut into runs outside its walls.
const WOOD_DEPTH := 20.0
const TOWN_WOOD_SEED := 7717
## How often the gold arrow re-reads who has business. The ledger moves without a
## signal when the world counts a kill, so a slow clock is the only honest way to
## ask again.
## Where the arrow hangs: over the name, high enough to clear the tallest rig.

## The square's standing services, arranged so no two 3 m rings overlap: walking
## the square always names exactly one thing.
const STASH_POINT := Vector3(-8.0, 0.0, 4.0)
const RECRUITER_POINT := Vector3(-8.0, 0.0, -6.0)
const QUARTERMASTER_POINT := Vector3(0.0, 0.0, -12.0)
const SIGN_POINT := Vector3(2.0, 0.0, 9.0)
const RUN_PORTAL_POINT := Vector3(0.0, 0.0, -8.0)

## The paved middle of the square: its size, the size of one laid stone, and how
## far the outer stones wander in and out of the course.
const PAVING_SIZE := Vector2(30.0, 26.0)
const PAVING_CELL := 0.92
const PAVING_RAGGED := 0.09
const PAVING_SEED := 4217
## The three keepers' counters, out on the market ring. Each keeps its own 3 m
## ring clear of every other service (the closest pair is Orla and the stash at
## 6.3 m), and all three stand inside the square's walkable bound so a body can
## always reach the stall it wants: Orla's bow rack west, Brann's anvil east,
## Vey's armour table at the back of the square.
const VENDOR_ORLA_POINT := Vector3(-14.0, 0.0, 2.0)
const VENDOR_BRANN_POINT := Vector3(14.0, 0.0, 0.0)
const VENDOR_VEY_POINT := Vector3(7.0, 0.0, -14.0)
## The three stalls in the order `State.VENDORS` and the counters below keep them.
const VENDOR_SERVICES := ["vendor_orla", "vendor_brann", "vendor_vey"]
## The keeper behind each counter, by the service `interact_at` resolves. This is
## the town's side of the dialogue: `VoiceLibrary.VOICES` holds what they say and
## `greet`/`done` are the two moments the square gives them - being walked up to,
## and taking your coin. A keeper with no recordings says nothing.
const KEEPER_VOICES := {
	"vendor_orla": "orla",
	"vendor_brann": "brann",
	"vendor_vey": "vey",
	"quartermaster": "quartermaster",
}

## The settlement inside the stakes: five timber halls, two round dwellings and
## an open stall, every one of them with its doorway to the fire and its back to
## the wall. The positions are solved against the service rings, the muster posts
## and the gate lane - the regression holds them to it - and the seeds pick a
## side-clutter variant that stays inside each hall's own plot.
const BUILDINGS := [
	{"name": "OrlaStore", "kind": "keeper", "at": Vector3(-13.60, 0.0, 11.01),
		"seed": 1301},
	{"name": "BrannSmithy", "kind": "keeper", "at": Vector3(14.66, 0.0, 8.81),
		"seed": 1307},
	{"name": "VeyArmoury", "kind": "keeper", "at": Vector3(13.67, 0.0, -9.93),
		"seed": 1313},
	{"name": "RecruiterHall", "kind": "keeper", "at": Vector3(-15.37, 0.0, -6.53),
		"seed": 1319},
	{"name": "QuartermasterHall", "kind": "keeper", "at": Vector3(-8.65, 0.0, -14.98),
		"seed": 1331},
	{"name": "NorthDwelling", "kind": "wattle", "at": Vector3(-8.60, 0.0, 16.20),
		"seed": 1901},
	{"name": "SouthDwelling", "kind": "wattle", "at": Vector3(0.64, 0.0, -18.29),
		"seed": 1907},
	{"name": "MarketStall", "kind": "frame", "at": Vector3(8.10, 0.0, 15.20),
		"seed": 1913},
]
## Eight fixed-seed plots; regenerated by tools/bake_town_buildings.gd.
const BUILDING_SHELLS := "res://assets/world/hearthstead_buildings.res"
static var _building_shells: MeshLibrary

## The wardens' own furniture, in the plots the halls left free: two totems
## framing the road in, the town's woodpile and drying rack behind the halls, a
## bound effigy on the wall's far side, and the offering ground in the north-west
## pocket between the stash and the gate lane.
const VILLAGE_PROPS := [
	{"name": "GateTotemWest", "kind": "totem", "at": Vector3(-5.0, 0.0, 18.75),
		"seed": 4301, "height": 4.4},
	{"name": "GateTotemEast", "kind": "totem", "at": Vector3(5.25, 0.0, 18.5),
		"seed": 4303, "height": 4.0},
	{"name": "Woodpile", "kind": "woodpile", "at": Vector3(-14.75, 0.0, -13.0),
		"seed": 4307},
	{"name": "DryingRack", "kind": "rack", "at": Vector3(-17.0, 0.0, 6.0),
		"seed": 4311},
	{"name": "BoundEffigy", "kind": "effigy", "at": Vector3(11.0, 0.0, -14.75),
		"seed": 4313},
	{"name": "OfferingGround", "kind": "offering", "at": Vector3(-5.5, 0.0, 9.75),
		"seed": 4317, "yaw": 30.0},
]

## The watch's posts: two archers at the shoulders of the gate - clear of the
## lane a body walks - and a third standing back inside the west post. All three
## have the gap in the stakes in front of them, because that is what a post at
## the gate is for. The gate is the only place a hostile can reach the wall, so
## it is the only post.
const GUARD_POSTS := [
	{"at": Vector3(-4.6, 0.0, 20.6), "yaw": PI},
	{"at": Vector3(4.6, 0.0, 20.6), "yaw": PI},
	{"at": Vector3(-4.2, 0.0, 16.2), "yaw": PI},
]

## Muster ring around the fire: one post per body the round can field.
const SPAWN_POSTS := [
	Vector3(-3.0, 0.0, 3.0), Vector3(-1.2, 0.0, 4.2), Vector3(0.8, 0.0, 4.4),
	Vector3(2.6, 0.0, 3.2), Vector3(3.4, 0.0, 1.0), Vector3(-4.4, 0.0, 1.2),
	Vector3(4.2, 0.0, -1.2), Vector3(-3.6, 0.0, -1.6),
]

## The world scene that embeds this town, or null when the town stands alone.
## Set before the node enters the tree.
##
## Embedded, the town is the far end of one continuous world: the world owns the
## bodies, the camera, the HUD, the night and the hostiles, the town's north wall
## is the gate the trail comes in through, and the square is cut into the same
## wood the clearing stands in. Alone, this is the square as its own scene - the
## preview the art and quartermaster regressions load.
var host: Node3D = null

var warband: WarbandState
var camera: Camera3D
var controller
var hud: WarbandHud
var screen: WarbandScreen
var paperdoll: WarbandPaperdoll
var stash_chest: Node3D
var recruiter_desk: Node3D
var quartermaster_desk: Node3D
var quartermaster
var vendor_orla: Node3D
var vendor_brann: Node3D
var vendor_vey: Node3D
var vendor_menu
var signpost: Node3D
var armory
var run_portal: Node3D
var forge_panel
## The keeper `interact_at` resolves by service id (`town_folk.gd`).
var keepers: Dictionary = {}
## The watch at the gate (`town_guard.gd`).
var guards: Array = []
## The stake count the ring came out at, for the settlement's own readout.
var palisade_stakes := 0
## The treeline around the square: `{trees, bushes, wall}` from the wood planner.
var wood: Dictionary = {}
var fire_light: OmniLight3D
var flame: MeshInstance3D
var bodies: Array = []

var _wood: StandardMaterial3D
var _earth: StandardMaterial3D
var _ember: StandardMaterial3D
var _iron: StandardMaterial3D
## Every wall, floor and hall collider in the town, on one body: the village kit
## registers each shape against the caller's own solid, so collision keeps one
## owner per scene.
var _solids: StaticBody3D

func _ready() -> void:
	warband = get_node_or_null("/root/Warband") as WarbandState
	if warband == null:
		push_error("TownHub needs the Warband autoload")
		return
	_build_materials()
	if host == null:
		seed_warband()
		_build_environment()
	_build_square()
	if host == null:
		_build_body_layer()
	_build_services()
	_build_wood()
	WorldEnvironmentKit.budget_practicals(self)
	if host == null:
		_build_ui()
		controller.possession_changed.connect(_on_possession_changed)
		controller.transfer_refused.connect(_on_transfer_refused)
		controller.possession_released.connect(_on_possession_released)
		_enter_first_body()
		# The pointer is the gate's business (`_process`): a hub that comes up in
		# the background must not take the desktop's cursor with it.
		print("TOWN_HUB_READY bodies=%d gold=%d stakes=%d buildings=%d keepers=%d guards=%d"
			% [bodies.size(), warband.gold(), palisade_stakes, BUILDINGS.size(),
				keepers.size(), guards.size()])


## Adopt the pieces the world owns. The world calls this once, after the town is
## in the tree and before the warband is placed here.
func embed(world: Node3D) -> void:
	host = world
	warband = world.warband
	controller = world.controller
	hud = world.hud
	screen = world.screen
	paperdoll = world.paperdoll


## Where the warband stands when the campaign starts in the town.
func spawn_posts() -> Array[Vector3]:
	return _spawn_points()


## Seat the bodies the world spawned around the fire: the square shows the whole
## living warband.
func place_warband(bodies_in: Array) -> void:
	bodies = bodies_in
	for actor in bodies:
		if not is_instance_valid(actor):
			continue
		var index := bodies.find(actor)
		var post: Vector3 = SPAWN_POSTS[index % SPAWN_POSTS.size()]
		actor.global_position = global_position + post
		actor.spawn_point = global_position + post


## Embedded, the world steps the bodies and writes the one HUD: the square only
## answers questions about what stands where.
func _physics_process(delta: float) -> void:
	Perf.begin("town.physics")
	_step_world(delta)
	Perf.end()


func _step_world(delta: float) -> void:
	if controller == null or host != null:
		return
	controller.physics_step(delta)
	_update_prompt()

func _process(delta: float) -> void:
	Perf.begin("town.process")
	if host == null:
		var wanted := PointerGate.wanted(_panel_open())
		if Input.mouse_mode != wanted:
			Input.mouse_mode = wanted
	Perf.end()

func _unhandled_input(event: InputEvent) -> void:
	if host != null:
		return
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_O:
			if screen.is_open():
				screen.close()
			else:
				_hide_panels()
				screen.open()
			get_viewport().set_input_as_handled()
		KEY_TAB:
			_swap_weapon_set()
			get_viewport().set_input_as_handled()
		KEY_I:
			if paperdoll.is_open():
				paperdoll.close()
			else:
				_hide_panels()
				paperdoll.open(controller.merc_for_peer(1))
			get_viewport().set_input_as_handled()
		KEY_ESCAPE:
			if _panel_open():
				_hide_panels()
				get_viewport().set_input_as_handled()
		KEY_G:
			_try_interact(event.shift_pressed)
			get_viewport().set_input_as_handled()

# --- the square ------------------------------------------------------------

func _build_materials() -> void:
	_wood = Geo.material(Color(0.20, 0.14, 0.09), 0.0, 0.85)
	_earth = Geo.material(Color(0.12, 0.105, 0.09), 0.0, 0.97)
	_iron = Geo.material(Color(0.28, 0.27, 0.26), 0.62, 0.5)
	_ember = StandardMaterial3D.new()
	_ember.albedo_color = Color(0.98, 0.62, 0.22)
	_ember.emission_enabled = true
	_ember.emission = Color(1.0, 0.52, 0.14)
	_ember.emission_energy_multiplier = 2.6

## Standalone preview; embedded Hearthstead uses the campaign's single sky.
func _build_environment() -> void:
	add_child(WorldEnvironmentKit.new())

func _build_square() -> void:
	_build_ground()
	_build_solids()
	_build_wall()
	_build_buildings()
	_build_village_props()
	_build_campfire()
	_build_guards()

## The square's worn ground, for the world's terrain (baked before the town is
## built), with the square's centre at `at`: the ring inside the stockade is
## trodden dirt round the paved middle, and the road comes in through the north
## gate on a worn line of its own.
static func trodden_ground(at: Vector3) -> Array:
	var road := PackedVector3Array([at + Vector3(0.0, 0.0, WALL_RADIUS + 9.0),
		at + Vector3(0.0, 0.0, WALL_RADIUS), at + Vector3(0.0, 0.0, 6.0)])
	return [
		{"point": at, "radius": WALL_RADIUS - 2.0, "strength": 0.8},
		{"points": road, "half_width": NORTH_GATE_HALF * 0.6, "strength": 0.9},
		{"points": PackedVector3Array([at + Vector3(8, 0, ARMORY_LANE_Z),
			at + Vector3(ARMORY_DOOR_X, 0, ARMORY_LANE_Z)]), "half_width": 2.3, "strength": 0.95},
	]

func _build_ground() -> void:
	# The world scene owns one ground for the whole map - a heightfield with this
	# square padded flat into it - so the square's own props keep standing at y = 0
	# and a second slab would only z-fight with the field.
	if host == null:
		var ground := StaticBody3D.new()
		ground.name = "Ground"
		add_child(ground)
		# Cover the entire preview's movement clamp, including the east annex.
		var span := (BODY_BOUNDS + 1.0) * 2.0
		var slab := BoxShape3D.new()
		slab.size = Vector3(span, 0.6, span)
		var shape := CollisionShape3D.new()
		shape.shape = slab
		shape.position = Vector3(0.0, -0.3, 0.0)
		ground.add_child(shape)
		Geo.box(ground, slab.size, Vector3(0.0, -0.3, 0.0), _earth)
	_build_paving()


## Individual bevels and chips in one opaque draw, not a grout texture on
## boxes that already have their own joints.
func _build_paving() -> void:
	preload("res://scripts/warband/town_paving.gd").lay(self, PAVING_SIZE, PAVING_CELL,
		PAVING_RAGGED, PAVING_SEED)


## The one solid body every wall, hall and prop in the town registers its shapes
## against. Built before anything that stands on it.
func _build_solids() -> void:
	_solids = StaticBody3D.new()
	_solids.name = "TownSolids"
	_solids.collision_layer = 1
	_solids.collision_mask = 0
	add_child(_solids)

## Cut the road gate and the smaller east passage out of both stakes and
## collision. The same stake planner owns the rails across either gap.
func _build_wall() -> void:
	var ring := Node3D.new()
	ring.name = "Palisade"
	add_child(ring)
	palisade_stakes = VillageKit.palisade(ring, VillageKit.materials(), _solids, Vector2.ZERO,
		WALL_RADIUS, GATE_GAPS, _ground_at, WALL_SEED)
	_build_north_gate()


## The field under a town-local point. The world pads this square flat, but the
## wall stands on its own ground, so the ring follows a slope instead of floating
## over one; a town standing alone has nothing but y = 0.
func _ground_at(x: float, z: float) -> Vector3:
	if host == null:
		return Vector3(x, 0.0, z)
	return TerrainScript.grounded(global_position + Vector3(x, 0.0, z)) - global_position


## The gate the trail comes in through: the village kit's own frame, so the town
## reads as a settlement cut into the same world as the clearing it began in. Two
## braziers hang on its posts - the one warm light in a gate that has to be found
## from the road.
func _build_north_gate() -> void:
	var gate := Node3D.new()
	gate.name = "NorthGate"
	gate.position = Vector3(0.0, 0.0, WALL_RADIUS)
	add_child(gate)
	VillageKit.gate(gate, VillageKit.materials(), _solids, NORTH_GATE_HALF, GATE_HEIGHT, GATE_SEED)
	# The road's name, painted on a board hung under the gate's tie beam: east of
	# the hide banner that holds the middle of the span, high enough to walk under.
	var sign_at := Vector3(SIGN_BOARD_X, GATE_HEIGHT - 0.90, 0.14)
	SignKit.plank_board(gate, "wood_road", sign_at, 0.0, "GateSign")
	var top := sign_at.y + SignKit.size_of("wood_road").y * 0.5 + 0.10
	SignKit.hangers(gate, "wood_road", GATE_HEIGHT - 0.33, top, [0.62, -0.62], 0.14)
	for side in [-1.0, 1.0]:
		# An iron bowl lashed to the post, with the fire of the gate in it.
		Geo.cylinder(gate, 0.24, 0.15, 0.20,
			Vector3(side * (NORTH_GATE_HALF + 0.02), 3.42, 0.0), _iron, 10)
		Geo.cylinder(gate, 0.17, 0.17, 0.05,
			Vector3(side * (NORTH_GATE_HALF + 0.02), 3.53, 0.0), _ember, 10)
		var light := _lamp(gate, Vector3(side * (NORTH_GATE_HALF + 0.02), 3.86, 0.0),
			Color(1.0, 0.66, 0.32), 2.4, 6.0)
		light.name = "GateBrazier%d" % (1 if side < 0.0 else 2)


## The settlement behind the stakes: the halls, the round dwellings and the one
## open stall, each with its doorway to the fire.
func _build_buildings() -> void:
	if _building_shells == null:
		_building_shells = load(BUILDING_SHELLS) as MeshLibrary
	for row in BUILDINGS:
		var at: Vector3 = row["at"]
		var node := Node3D.new()
		node.name = str(row["name"])
		node.position = at
		# A longhouse's door is on its local -Z and a round hut's on its local
		# +Z, so each one is turned to put that face on the fire and its back on
		# the stakes.
		node.rotation.y = atan2(-at.x, -at.z) if str(row["kind"]) == "wattle" \
			else atan2(at.x, at.z)
		add_child(node)
		var id := _building_shells.find_item_by_name(node.name)
		var view := MeshInstance3D.new()
		view.mesh = _building_shells.get_item_mesh(id)
		view.name = view.mesh.resource_name
		node.add_child(view)
		# The baker records the kit's shapes in the plot's frame. The town,
		# not the rendered hall, still owns every transformed shape.
		var shapes := _building_shells.get_item_shapes(id)
		for i in range(0, shapes.size(), 2):
			var holder := CollisionShape3D.new()
			holder.shape = shapes[i]
			holder.transform = node.transform * (shapes[i + 1] as Transform3D)
			_solids.add_child(holder)


## The wardens' own furniture, and the small litter of a place people live in.
## The litter is presentation only - one merged mesh, no collider - so it may lie
## under a counter's ring without standing in it.
func _build_village_props() -> void:
	var mats: Dictionary = VillageKit.materials()
	for row in VILLAGE_PROPS:
		var at: Vector3 = row["at"]
		var node := Node3D.new()
		node.name = str(row["name"])
		node.position = at
		# Every prop faces the fire unless its row names an angle of its own.
		node.rotation.y = deg_to_rad(float(row["yaw"])) if row.has("yaw") \
			else atan2(at.x, at.z)
		add_child(node)
		match str(row["kind"]):
			"totem":
				VillageKit.totem(node, mats, _solids, float(row.get("height", 4.4)),
					int(row["seed"]))
			"woodpile":
				VillageKit.woodpile(node, mats, _solids, int(row["seed"]))
			"rack":
				VillageKit.drying_rack(node, mats, _solids, int(row["seed"]))
			"effigy":
				VillageKit.effigy(node, mats, _solids, int(row["seed"]))
			"offering":
				VillageKit.sacrifice_ground(node, mats, _solids, int(row["seed"]))
	_build_litter()

func _build_litter() -> void:
	var mats: Dictionary = VillageKit.materials()
	var m := VillageKit.Structure.new()
	VillageKit.chopping_block(m, mats, Vector3(-13.15, 0.0, -12.2), 0.6)
	VillageKit.pot_stack(m, mats, Vector3(-11.4, 0.0, 8.2), 1.2, 4409)
	VillageKit.pot_stack(m, mats, Vector3(12.4, 0.0, 6.4), 2.6, 4421)
	VillageKit.bone_heap(m, mats, Vector3(-3.3, 0.0, 8.5), 0.9, 4423)
	m.commit(self, "TownLitter")

## Gaps in the wood planner cut both plantings and its outer collision wall.
## Keep crowns off the hall roof and trunks out of the open entrance.
func _build_wood() -> void:
	var solids := StaticBody3D.new()
	solids.name = "TownWoodCollision"
	solids.collision_layer = 1
	solids.collision_mask = 0
	add_child(solids)
	var mouth := Rect2(-NORTH_GATE_HALF - 1.5, WALL_RADIUS - 2.0,
		(NORTH_GATE_HALF + 1.5) * 2.0, WOOD_DEPTH + 12.0)
	wood = ClearingScript.plant_wood(self, WorldStyle.night(),
		Rect2(-WALL_RADIUS, -WALL_RADIUS, WALL_RADIUS * 2.0, WALL_RADIUS * 2.0),
		WOOD_DEPTH, [mouth, ARMORY_PLOT.grow(3.0)], [], TOWN_WOOD_SEED, solids, "TownWood")

func _build_campfire() -> void:
	var fire := Node3D.new()
	fire.name = "Campfire"
	add_child(fire)
	Landmark.hearth(fire)
	var mats: Dictionary = VillageKit.materials()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1217
	var merged := VillageKit.Merged.new()
	FireFx.flame_cards(merged, mats["flame"], rng, 1.22, 0.22)
	flame = merged.commit(fire, "FireTongues", false)
	FireFx.embers(fire, 0.22, 0.55, 26)
	fire_light = OmniLight3D.new()
	fire_light.name = "FireLight"
	fire_light.light_color = Color(1.0, 0.62, 0.28)
	# Morning sky lights the halls; the hearth warms the cookpot and the
	# people around it, not every thatched roof across the square.
	fire_light.light_energy = 3.2
	fire_light.omni_range = 8.5
	fire_light.omni_attenuation = 1.4
	fire_light.position = Vector3(0.0, 1.1, 0.0)
	add_child(fire_light)


## A lamp the square adds: never a shadow caster, never over the town's budget.
## The night is the world's to light; these only mark the doors.
func _lamp(parent: Node3D, at: Vector3, colour: Color, energy: float, reach: float) -> OmniLight3D:
	var light := OmniLight3D.new()
	light.light_color = colour
	light.light_energy = minf(energy, 3.2)
	light.omni_range = minf(4.0, reach) if energy < 1.5 else reach
	light.omni_attenuation = 1.3
	light.shadow_enabled = false
	light.position = at
	parent.add_child(light)
	return light


## The watch. Three static archers at the gate, all of them on the ground where a
## post can see down the road. Everything they are lives in `town_guard.gd`.
func _build_guards() -> void:
	guards.clear()
	for index in GUARD_POSTS.size():
		var row: Dictionary = GUARD_POSTS[index]
		var guard := GuardScript.new()
		guard.name = "Watch%d" % (index + 1)
		add_child(guard)
		guard.setup(host, row["at"], float(row["yaw"]))
		guards.append(guard)

# --- bodies ----------------------------------------------------------------

func _build_body_layer() -> void:
	camera = Camera3D.new()
	camera.name = "TownCamera"
	camera.current = true
	camera.fov = 59.0
	camera.near = 0.08
	camera.far = 140.0
	camera.position = Vector3(0.0, 4.5, 13.0)
	add_child(camera)
	controller = ControllerScript.new()
	controller.name = "Soul"
	controller.auto_simulate = false
	add_child(controller)
	controller.setup(warband, camera, self)
	bodies = controller.spawn_mercenaries(_spawn_points(), true)
	for actor in bodies:
		if not is_instance_valid(actor):
			continue
		actor.global_position = actor.spawn_point + Vector3(0.0, 0.1, 0.0)
		actor.bounds = BODY_BOUNDS

func _spawn_points() -> Array[Vector3]:
	var points: Array[Vector3] = []
	for post in SPAWN_POSTS:
		points.append(post)
	return points

func _enter_first_body() -> void:
	var ids: Array[int] = controller.living_merc_ids()
	if ids.is_empty():
		return
	controller.direct(1, ids[0])
	_refresh_hud()

func _on_possession_changed(peer_id: int, merc_id: int) -> void:
	if peer_id == 1:
		_refresh_hud()
		# The gear page and its hotbar belong to the body the soul is in.
		if paperdoll != null:
			paperdoll.follow_controlled(merc_id)
		hud.set_status("%s takes the soul." % warband.roster.name_of(merc_id), 2.0)

func _on_transfer_refused(_peer_id: int, merc_id: int, reason: String) -> void:
	hud.set_status("%s: %s" % [warband.roster.name_of(merc_id), reason], 3.0)

func _on_possession_released(_peer_id: int, reason: String) -> void:
	hud.set_body(null, "", -1)
	if paperdoll != null:
		paperdoll.follow_controlled(-1)
	hud.set_status("The soul is loose (%s)." % reason, 4.0)

func _on_possess_requested(merc_id: int) -> void:
	screen.close()
	controller.direct(1, merc_id)
	_refresh_hud()

## A recruit paid off from this town's own window (the standalone hub, where no
## world scene owns the field): his body leaves the square with the name.
func _on_release_requested(merc_id: int) -> void:
	var actor = controller.body_of(merc_id)
	if actor != null and is_instance_valid(actor):
		bodies.erase(actor)
		(actor as Node).queue_free()
	if controller.merc_for_peer(1) == merc_id:
		_enter_first_body()
	_refresh_hud()

func _refresh_hud() -> void:
	var merc_id := int(controller.merc_for_peer(1))
	hud.set_body(controller.active_body(1), warband.roster.name_of(merc_id), merc_id)

# --- services --------------------------------------------------------------

func _build_services() -> void:
	stash_chest = _build_stash_chest()
	recruiter_desk = _build_recruiter_desk()
	quartermaster_desk = _build_quartermaster_desk()
	vendor_orla = _build_vendor_counter("VendorOrla", VENDOR_ORLA_POINT,
		Color(0.94, 0.80, 0.52), 0)
	vendor_brann = _build_vendor_counter("VendorBrann", VENDOR_BRANN_POINT,
		Color(0.86, 0.62, 0.42), 1)
	vendor_vey = _build_vendor_counter("VendorVey", VENDOR_VEY_POINT,
		Color(0.72, 0.82, 0.96), 2)
	signpost = _build_signpost()
	_build_armory()
	run_portal = _build_run_portal()

	# Behind every counter, a keeper: a face and a kit, not a service.
	keepers = FolkScript.build(self, {
		"vendor_orla": vendor_orla, "vendor_brann": vendor_brann,
		"vendor_vey": vendor_vey, "recruiter": recruiter_desk,
		"quartermaster": quartermaster_desk,
	})

	# The keeper's counter is a service, not scenery of the HUD: the world embeds
	# the square without building the town's own panels.
	quartermaster = QuartermasterScript.new()
	quartermaster.name = "Quartermaster"
	add_child(quartermaster)
	quartermaster.configure(warband)
	# One panel walks from keeper to keeper; the town owns the layer above the HUD
	# so a stall opened by a standing body draws over both the square and the keys.
	var vendor_layer := CanvasLayer.new()
	vendor_layer.name = "VendorLayer"
	vendor_layer.layer = 9
	add_child(vendor_layer)
	vendor_menu = VendorMenuScript.new()
	vendor_menu.name = "VendorMenu"
	vendor_layer.add_child(vendor_menu)
	vendor_menu.configure(warband, 0)
	# A trade is the one thing the keeper answers besides being walked up to. The
	# panel is the same node for all three stalls, so the keeper is read off it at
	# the moment the coin lands rather than bound when the board was built.
	vendor_menu.purchased.connect(func(_item_id: String): _on_stall_traded())
	quartermaster.purchased.connect(func(_item_id: String): _speak_keeper("quartermaster", "done"))
	var forge_layer := CanvasLayer.new()
	forge_layer.name = "ForgeLayer"
	forge_layer.layer = 9
	add_child(forge_layer)
	forge_panel = ForgePanelScript.new()
	forge_panel.name = "ForgePanel"
	forge_layer.add_child(forge_panel)
	forge_panel.configure(self)
	DressingScript.build(self)


## A single building on the actual east plot, not a shopfront on Vey's hut.
func _build_armory() -> void:
	var centre := ARMORY_PLOT.get_center()
	armory = ArmoryScript.new()
	armory.position = Vector3(centre.x, ArmoryScript.Hall.PAVING_LIFT, centre.y)
	armory.rotation.y = -PI / 2.0
	armory.name = "ArmoryGallery"
	add_child(armory)
	armory.setup(self)


## The Start Run Portal: a stone arch with a sheet of the next run's own light.
## Its press opens the board that begins the run.
func _build_run_portal() -> Node3D:
	var portal := Node3D.new()
	portal.name = "RunPortal"
	portal.position = RUN_PORTAL_POINT
	add_child(portal)
	Landmark.waygate(portal)
	var light := OmniLight3D.new()
	light.light_color = Color(0.58, 0.82, 0.95)
	light.light_energy = 2.0
	light.omni_range = 6.8
	light.position = Vector3(0.0, 2.2, 1.2)
	portal.add_child(light)
	portal.add_child(_label("START RUN", Vector3(0.0, 5.4, 0.0),
		Color(0.72, 0.90, 0.96)))
	return portal


## The lectern and waygate have pages. Town equipment is selected in the hall.
func _open_forge(mode: String) -> void:
	_hide_panels()
	if forge_panel != null:
		forge_panel.open(mode)



func _build_stash_chest() -> Node3D:
	var chest := Node3D.new()
	chest.name = "StashChest"
	chest.position = STASH_POINT
	add_child(chest)
	Geo.box(chest, Vector3(1.5, 0.8, 0.95), Vector3(0.0, 0.4, 0.0), _wood)
	Geo.box(chest, Vector3(1.62, 0.24, 1.02), Vector3(0.0, 0.9, 0.0), _wood)
	for x in [-0.6, 0.6]:
		Geo.box(chest, Vector3(0.12, 0.86, 1.04), Vector3(x, 0.45, 0.0), _iron)
	Geo.box(chest, Vector3(0.22, 0.24, 0.1), Vector3(0.0, 0.62, 0.52), _iron)
	Geo.bake_parts(chest)
	chest.add_child(_label("STASH", Vector3(0.0, 1.45, 0.0), Color(0.95, 0.78, 0.48)))
	return chest

func _build_recruiter_desk() -> Node3D:
	var desk := Node3D.new()
	desk.name = "RecruiterDesk"
	desk.position = RECRUITER_POINT
	add_child(desk)
	Geo.box(desk, Vector3(2.0, 0.12, 0.9), Vector3(0.0, 0.92, 0.0), _wood)
	for x in [-0.82, 0.82]:
		Geo.box(desk, Vector3(0.14, 0.86, 0.8), Vector3(x, 0.43, 0.0), _wood)
	# The ledger and the purse: this is a place where names and gold are traded.
	Geo.box(desk, Vector3(0.46, 0.06, 0.34), Vector3(-0.45, 1.01, 0.0),
		Geo.material(Color(0.55, 0.52, 0.44), 0.0, 0.95))
	Geo.box(desk, Vector3(0.2, 0.1, 0.2), Vector3(0.55, 1.03, 0.0), _iron)
	Geo.bake_parts(desk)
	var lamp := _lamp(desk, Vector3(0.0, 1.5, 0.0), Color(1.0, 0.72, 0.42), 1.1, 5.0)
	lamp.name = "DeskLamp"
	return desk

## The keeper's counter: the band's medicine for gold - dressings and draughts
## into the warband's own stock. The desk is the recruiter's twin, so the square
## reads as one market.
func _build_quartermaster_desk() -> Node3D:
	var desk := Node3D.new()
	desk.name = "QuartermasterDesk"
	desk.position = QUARTERMASTER_POINT
	add_child(desk)
	Geo.box(desk, Vector3(2.0, 0.12, 0.9), Vector3(0.0, 0.92, 0.0), _wood)
	for x in [-0.82, 0.82]:
		Geo.box(desk, Vector3(0.14, 0.86, 0.8), Vector3(x, 0.43, 0.0), _wood)
	# The medicine chest: a folding of linen on the boards and a crate of
	# stoppered draughts beside it.
	var linen := Geo.material(Color(0.86, 0.82, 0.72), 0.0, 0.98)
	for index in 3:
		Geo.box(desk, Vector3(0.46, 0.05, 0.3),
			Vector3(-0.35, 0.985 + float(index) * 0.052, 0.0),
			linen)
	Geo.box(desk, Vector3(0.26, 0.2, 0.32), Vector3(0.5, 1.04, 0.0),
		Geo.material(Color(0.55, 0.44, 0.28), 0.3, 0.7))
	var potion := Geo.material(Color(0.62, 0.13, 0.12), 0.0, 0.35)
	for index in 2:
		Geo.cylinder(desk, 0.04, 0.045, 0.13,
			Vector3(0.44 + float(index) * 0.12, 1.2, 0.02),
			potion, 10)
	Geo.bake_parts(desk)
	var lamp := _lamp(desk, Vector3(0.0, 1.5, 0.0), Color(0.78, 0.84, 1.0), 0.95, 5.0)
	lamp.name = "DeskLamp"
	return desk

## One of the three market stalls: the same trestle as the recruiter's and the
## keeper's, dressed with the goods that stall actually trades in - Orla's hung
## herbs and folded linen, Brann's rows of draughts, Vey's stack of dressings.
## The keeper's name is over the *keeper* (`town_folk.gd`), not over the boards:
## a market is people, not labels. `seat` is the `PlayerState.VENDORS` index the
## counter opens.
func _build_vendor_counter(node_name: String, at: Vector3, accent: Color,
		seat: int) -> Node3D:
	var counter := Node3D.new()
	counter.name = node_name
	counter.position = at
	add_child(counter)
	var iron := Geo.material(Color(0.30, 0.29, 0.28), 0.6, 0.55)
	Geo.box(counter, Vector3(2.0, 0.12, 0.9), Vector3(0.0, 0.92, 0.0), _wood)
	for x in [-0.82, 0.82]:
		Geo.box(counter, Vector3(0.14, 0.86, 0.8), Vector3(x, 0.43, 0.0), _wood)
	# Every counter in the market trades in medicine now, so the goods on the
	# boards are what a band comes to buy: herb, linen and a stoppered draught.
	var linen := Geo.material(Color(0.86, 0.82, 0.72), 0.0, 0.98)
	var herb := Geo.material(Color(0.38, 0.44, 0.26), 0.0, 0.95)
	var draught := Geo.material(Color(0.62, 0.13, 0.12), 0.0, 0.35)
	match seat:
		0:
			# Orla: bundles of dried herb hung off the back bar, a folded stack of
			# boiled linen laid out in front of them.
			for index in 4:
				var slot_x := -0.76 + float(index) * 0.5
				Geo.beam(counter, Vector3(slot_x, 1.02, -0.26),
					Vector3(slot_x + 0.06, 1.58, -0.32), 0.016, _wood, 5)
				Geo.sphere(counter, 0.072, Vector3(slot_x + 0.06, 1.64, -0.32),
					herb, Vector3(0.8, 1.35, 0.8))
			for index in 3:
				Geo.box(counter, Vector3(0.46, 0.045, 0.34),
					Vector3(-0.34, 0.985 + float(index) * 0.046, 0.16), linen)
		1:
			# Brann: rows of stoppered draughts and the mortar that ground them.
			for row in 3:
				for column in 3:
					Geo.cylinder(counter, 0.045, 0.05, 0.16,
						Vector3(-0.54 + float(column) * 0.17, 1.03,
							-0.18 + float(row) * 0.16), draught, 10)
			Geo.sphere(counter, 0.11, Vector3(0.56, 1.01, 0.0), iron,
				Vector3(1.0, 0.55, 1.0))
		2:
			# Vey: the band's medicine in both hands - a stack of dressings for the
			# patrol and a crate of draughts to send out with it.
			for index in 4:
				Geo.box(counter, Vector3(0.52, 0.05, 0.42),
					Vector3(-0.36, 0.985 + float(index) * 0.052, -0.02), linen)
			for index in 4:
				Geo.cylinder(counter, 0.042, 0.048, 0.15,
					Vector3(0.40 + float(index % 2) * 0.11, 1.04,
						-0.12 + float(index / 2) * 0.15), draught, 10)
			Geo.box(counter, Vector3(0.34, 0.2, 0.36), Vector3(0.46, 0.96, -0.02), iron)
	Geo.bake_parts(counter)
	var lamp := _lamp(counter, Vector3(0.0, 1.5, 0.0), accent, 0.85, 4.5)
	lamp.name = "StallLamp"
	return counter

func _build_signpost() -> Node3D:
	var post := Node3D.new()
	post.name = "Signpost"
	post.position = SIGN_POINT
	add_child(post)
	Geo.cylinder(post, 0.13, 0.11, 3.0, Vector3(0.0, 1.5, 0.0), _wood, 8)
	# What the square offers, painted on a board nailed to the post's face and
	# turned to the fire - the one direction a body in this square comes from.
	# The extra half-turn is the board's painted side: `plank_board` cuts its
	# face on local -Z, so the board stands proud on +Z and looks back at the fire.
	var to_fire := atan2(-SIGN_POINT.x, -SIGN_POINT.z) + PI
	SignKit.plank_board(post, "square",
		Vector3(0.0, 2.30, 0.0) + Vector3(sin(to_fire), 0.0, cos(to_fire)) * 0.15,
		to_fire, "SquareBoard", false)
	return post

func _label(text: String, at: Vector3, color: Color) -> Label3D:
	var label := FolkScript.placard(text, color.lerp(Color("d8c6a6"), 0.50), 0.0048)
	label.position = at
	return label

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "HudLayer"
	add_child(layer)
	hud = HudScript.new()
	hud.name = "WarbandHud"
	layer.add_child(hud)
	hud.configure(warband)
	screen = ScreenScript.new()
	screen.name = "WarbandScreen"
	add_child(screen)
	screen.configure(warband, warband.souls)
	screen.possess_requested.connect(_on_possess_requested)
	screen.release_requested.connect(_on_release_requested)
	paperdoll = PaperdollScript.new()
	paperdoll.name = "Paperdoll"
	add_child(paperdoll)
	paperdoll.configure(warband)
	paperdoll.changed.connect(_on_paperdoll_changed)

# --- the keepers' business -------------------------------------------------

## Every counter a `G` opens is a panel here; nothing in the town is a board of
## orders, so there is no mouth to build and no arrow to hang. The keepers are
## nodes (`town_folk.gd`) and `interact_at` resolves which one is in reach.

# --- interaction -----------------------------------------------------------

## `TAB` quick-swaps the standing body's weapon set, exactly as the frontier does.
## A town standing alone (its own preview scene) gets the same key the campaign
## world binds, so the swap is never a world-only feature.
func _swap_weapon_set() -> void:
	if warband == null or controller == null:
		return
	var merc_id: int = controller.merc_for_peer(1)
	if merc_id <= 0:
		hud.set_status("No body to swap for.", 2.0)
		return
	var result: Dictionary = warband.swap_weapon_set(merc_id)
	if bool(result.get("ok", false)):
		controller.refresh_gear(merc_id)
	hud.set_status(str(result.get("message", "")), 2.0)


## The one `G` handler: which service the standing body is next to.
func _try_interact(offhand: bool = false) -> void:
	var actor = controller.active_body(1)
	if actor == null or not is_instance_valid(actor):
		hud.set_status("No body to act with.", 2.0)
		return
	if interact_at(1, actor.global_position, offhand).is_empty():
		hud.set_status("Nothing to use here.", 1.5)

## Resolve and use whichever service `point` is next to. Returns `"stash"`,
## `"recruiter"`, `"quartermaster"`, `"vendor_orla"`, `"vendor_brann"`,
## `"vendor_vey"`, an armory service, `"roguelite_portal"` or `""`, which is
## what a single `G` handler and the regression both drive instead of guessing
## at positions.
func interact_at(peer_id: int, point: Vector3, offhand: bool = false) -> String:
	var actor = controller.body_for_peer(peer_id) if is_instance_valid(controller) else null
	var service := service_at(point, actor)
	if service.begins_with("armory_"):
		if is_instance_valid(actor) and armory.service_at(actor.global_position, actor) == service:
			armory.use(actor, service, offhand)
			return service
		return ""
	# A counter being used is the one moment a keeper has a body's attention, so
	# that is when they speak. It goes before the panel opens: the line is the
	# greeting, the board is the service.
	_speak_keeper(service, "greet")
	match service:
		"stash":
			_hide_panels()
			paperdoll.open(controller.merc_for_peer(peer_id))
			hud.set_status("Choose a worn slot to see what fits it.", 2.5)
		"recruiter":
			# The board is the host's: an oath is a gold price on the host's purse
			# and a body in the host's band, so a guest standing at the desk is
			# told whose hire it is rather than shown a list it cannot buy from.
			if peer_id != 1:
				hud.set_status("The Gold Recruiter deals with the host.", 3.0)
				return service
			_hide_panels()
			screen.open()
			var hiring := "Hire from the recruiter board: every oath under the cap costs" \
				+ " nothing, and every body walks out in the kit the board sold it -" \
				+ " a level-one body, and that kit never changes."
			screen.set_status(hiring)
			hud.set_status(hiring, 5.0)
		"quartermaster":
			_hide_panels()
			quartermaster.open()
			hud.set_status("The quartermaster sells the band's medicine: dressings and draughts.", 4.0)
		"vendor_orla":
			_open_vendor(0)
		"vendor_brann":
			_open_vendor(1)
		"vendor_vey":
			_open_vendor(2)
		"roguelite_portal":
			_open_forge("portal")

	return service

## One keeper line, at the counter they are standing behind. Two cues exist
## today - `greet` and `done` - and both are rows in `VoiceLibrary`, so a keeper
## answering a question the player asked is a third row and one call here. The
## panel's own text is unchanged: the voice is on top of it, not instead of it.
func _speak_keeper(service: String, cue: String) -> void:
	if not KEEPER_VOICES.has(service):
		return
	VoiceScript.say(str(KEEPER_VOICES[service]), cue, service_point(service))


## A stall sale: whichever keeper the walking panel is pointed at answers it.
func _on_stall_traded() -> void:
	var index := clampi(vendor_menu.vendor_index(), 0, VENDOR_SERVICES.size() - 1)
	_speak_keeper(str(VENDOR_SERVICES[index]), "done")


## Open one keeper's stall. One panel serves all three, so opening a stall closes
## whatever was up and re-points the same board at that keeper's stock.
func _open_vendor(index: int) -> void:
	_hide_panels()
	vendor_menu.configure(warband, index)
	vendor_menu.open()
	hud.set_status("%s  ·  %s" % [vendor_menu.keeper_name(), vendor_menu.keeper_line()], 5.0)

## Whether a body is standing on the settlement's ground at all (the ring plus a
## stride): what decides whether the town's own prompt or the trail's is the one
## worth showing. `margin` widens the ring, which is what a rule that needs two
## answers - "is it a town body" now, and "has it left for good" - asks with, so a
## body on the line cannot flicker between them.
func in_square(actor, margin: float = 0.0) -> bool:
	if actor == null or not is_instance_valid(actor):
		return false
	var local: Vector3 = actor.global_position - global_position
	if absf(local.y) > 8.0:
		return is_instance_valid(armory) and armory.contains(actor.global_position)
	return metres_to_square(actor.global_position) <= maxf(0.0, margin)

## Both the market ring and the annex are town ground. Their footprints overlap
## at the open threshold; the road beyond the original north gate is unchanged.
func metres_to_square(point: Vector3) -> float:
	var local := to_local(point)
	var feet := Vector2(local.x, local.z)
	var to_ring := maxf(feet.length() - (WALL_RADIUS + 2.0), 0.0)
	var nearest := feet.clamp(ARMORY_PLOT.position, ARMORY_PLOT.end)
	return minf(to_ring, feet.distance_to(nearest))


## Whether one of the square's panels is open (the world owns the input, the
## square owns the panels it opens).
func panels_open() -> bool:
	return _panel_open()


## Close whatever the square opened, for the world's one `ESC` and `O`.
func close_panels() -> void:
	_hide_panels()


const COUNTERS := ["stash", "recruiter", "quartermaster", "vendor_orla", "vendor_brann", "vendor_vey", "roguelite_portal"]

## The nearest service whose ring holds `point`, or `""`.
func service_at(point: Vector3, actor = null) -> String:
	if is_instance_valid(armory):
		var selection: String = armory.service_at(point, actor)
		if not selection.is_empty():
			return selection
	if absf(point.y - global_position.y) > SERVICE_REACH + 1.0:
		return ""
	var best := ""
	var best_distance := INF
	for id: String in COUNTERS:
		var reach := SERVICE_REACH + (1.0 if id == "roguelite_portal" else 0.0)
		var distance := point.distance_squared_to(service_point(id))
		if distance <= reach * reach and distance < best_distance:
			best_distance = distance
			best = id
	return best

## Where a service stands, so a caller can walk to it without reading the scene.
func service_point(service: String) -> Vector3:
	if service.begins_with("armory_") and is_instance_valid(armory):
		return armory.service_point(service)
	match service:
		"stash":
			return stash_chest.global_position
		"recruiter":
			return recruiter_desk.global_position
		"quartermaster":
			return quartermaster_desk.global_position
		"vendor_orla":
			return vendor_orla.global_position
		"vendor_brann":
			return vendor_brann.global_position
		"vendor_vey":
			return vendor_vey.global_position
		"roguelite_portal":
			return run_portal.global_position if run_portal != null else Vector3.ZERO
	return Vector3.ZERO

## A paperdoll change has to reach the body standing in the square, or the
## mercenary keeps the old kit in the only place the player can see it.
func _on_paperdoll_changed() -> void:
	if paperdoll == null or paperdoll.selected_merc <= 0:
		return
	controller.refresh_gear(paperdoll.selected_merc)

## The key line for the square: what the body is standing at, as the one prompt
## under the crosshair. The town is where a player learns the two screens, so the
## counter under his nose names the one he is at; the screens themselves are
## taught by the keeper who tells him about them.
## The crosshair prompt for the counter the body stands at, or "".
func prompt_line(actor, service := "") -> String:
	if actor == null or not is_instance_valid(actor):
		return ""
	if service.is_empty():
		service = service_at(actor.global_position, actor)
	if service.begins_with("armory_"):
		return armory.prompt_line(actor)
	match service:
		"stash":
			return "G - shared stash"
		"recruiter":
			return "G - Gold recruiter"
		"quartermaster":
			return "G - quartermaster"
		"vendor_orla":
			return "G - Storekeeper Orla"
		"vendor_brann":
			return "G - Smith Brann"
		"vendor_vey":
			return "G - Quartermaster Vey"
		"roguelite_portal":
			return "G - START RUN PORTAL"
	return ""


func _update_prompt() -> void:
	if hud == null:
		return
	if _panel_open():
		hud.set_prompt("")
		return
	hud.set_prompt(prompt_line(controller.active_body(1)))

func _hide_panels() -> void:
	if screen != null and screen.is_open():
		screen.close()
	if paperdoll != null and paperdoll.is_open():
		paperdoll.close()
	if quartermaster != null and quartermaster.is_open():
		quartermaster.close()
	if vendor_menu != null and vendor_menu.is_open():
		vendor_menu.close()
	if forge_panel != null and forge_panel.is_open():
		forge_panel.close_panel()

func _panel_open() -> bool:
	return (screen != null and screen.is_open()) \
		or (paperdoll != null and paperdoll.is_open()) \
		or (quartermaster != null and quartermaster.is_open()) \
		or (vendor_menu != null and vendor_menu.is_open()) \
		or (forge_panel != null and forge_panel.is_open())

# --- seeding ---------------------------------------------------------------

## A first-run warband, so the square is playable from its first minute. An
## existing warband (from a save or the camp) is never touched. The world calls
## this only when the campaign starts in the town; a camp start has already stood
## its prisoners up. The body comes out of `seed_starting_band` carrying the pair
## the campaign issues; additional equipment comes from the hall or the run.
func seed_warband() -> void:
	if not warband.roster.is_empty():
		return
	warband.seed_starting_band()
