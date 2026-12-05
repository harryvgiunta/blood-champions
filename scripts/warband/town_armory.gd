extends Node3D
## The guildhall shares Hearthstead's ground. The shell, fixtures and collision
## are permanent on every peer; only dressing the individual stands is staged.

const State = preload("res://scripts/player_state.gd")
const Registry = preload("res://scripts/roguelite/weapon_registry.gd")
const Armor = preload("res://scripts/armor_data.gd")
const Hall = preload("res://scripts/warband/armory_hall_art.gd")
const Exhibits = preload("res://scripts/warband/armory_exhibits.gd")
const Radiance = preload("res://scripts/world/item_radiance.gd")
const Quartermaster = preload("res://scripts/warband/armory_quartermaster.gd")
const Dummy = preload("res://scripts/warband/training_dummy.gd")
const Geo = preload("res://scripts/geo.gd")
const Tex = preload("res://scripts/world/texture_library.gd")
const TYPE = preload("res://assets/ui/fonts/IMFellEnglish-Regular.ttf")
const HALF := Vector2(19, 19)
const LECTERN := Vector3(-6, 0, 14.35)
const FRONT := Vector3(0, 0, 1.55)
const FIRST_X := 2.75
const PITCH_X := 1.92
const FIRST_Z := 10.5
const LAST_Z := -8.4
const COLUMNS := 8
const TOP := 0.84
const FOOT_REACH := 0.93
const FLOOR_SLOP := 0.48
const DRESS_DISTANCE := 22.0 # metres from the nearest face, not the centre
const ITEM := "armory_item:"
const ZONE_MELEE := "EDGE & HAFT"
const ZONE_BOW := "BOWYER"
const ZONE_GUARD := "SHIELD WALL"
const ZONE_FOCUS := "FOCUS & FLAME"
const ZONE_STORES := "FIELD STORES"

var town
var _planned := false
# Signed column and row -> full service word. These two lookups are the only
# catalog work in the proximity path, including in a completely full hall.
var _grid: Dictionary = {}
var _feet: Dictionary = {}
var _stands: Dictionary = {}
var _rows: Array = []
var _pitch_z := 0.0
var _stock: Node3D
var _unmounted: Array[String] = []
static var _plinths: Dictionary[String, Mesh] = {} # three fixed styles
var _exhibit_palette := {}
var _los: PhysicsRayQueryParameters3D
var _focus: Node3D
var _focus_name: Label3D
var _focus_detail: Label3D
var _focused := ""
var _last_reader := 0
var _next_read := 0
var _caption := ""

func setup(host_town) -> void:
	town = host_town
	_build_fixtures()


## Geometric only. No visit registration, camera cuts or body ownership.
func contains(point: Vector3) -> bool:
	var p := to_local(point)
	if p.y < -0.15 or absf(p.x) > HALF.x - .4 or absf(p.z) > HALF.y - .4:
		return false
	return p.y < lerpf(Hall.RIDGE, Hall.EAVE, absf(p.x) / HALF.x) - .15


func threshold_point() -> Vector3:
	return to_global(Vector3(0, 0, HALF.y))


func _row_of(id: String) -> Dictionary:
	if State.ITEMS.has(id):
		return State.ITEMS[id]
	return Registry.get_weapon(id)


func _zone(row: Dictionary) -> String:
	var category := str(row.get("category", ""))
	if category == "armor":
		var set_id := int(row.get("set", -1))
		if set_id >= 0 and set_id < Armor.SET_IDS.size():
			return str(Armor.SET_IDS[set_id]).to_upper() + "  /  HARNESS"
		return "WARDROBE"
	match category:
		"1h", "2h": return ZONE_MELEE
		"bow", "ammo": return ZONE_BOW
		"shield": return ZONE_GUARD
		"staff", "focus": return ZONE_FOCUS
	if row.get("slot") == Registry.RANGED:
		return ZONE_BOW
	if row.get("slot") == Registry.MELEE:
		return ZONE_MELEE
	return ZONE_STORES


func _plan() -> void:
	if _planned:
		return
	_planned = true
	var ids := State.ITEMS.keys()
	for id in Registry.all_ids():
		if not State.ITEMS.has(id):
			ids.append(id)
	ids.sort()
	var groups := {}
	for id: String in ids:
		var zone := _zone(_row_of(id))
		if not groups.has(zone):
			groups[zone] = []
		groups[zone].append(id)
	var wings := [[], []]
	var zones := groups.keys()
	zones.sort()
	for zone in zones:
		var pieces: Array = groups[zone]
		var harness := str(_row_of(str(pieces[0])).get("category", "")) == "armor"
		if harness:
			pieces.sort_custom(func(a, b): return Armor.SLOTS.find(_row_of(a).get("slot")) < Armor.SLOTS.find(_row_of(b).get("slot")))
		var side := 1 if harness else -1
		var wing: Array = wings[1 if harness else 0]
		for first in range(0, pieces.size(), COLUMNS):
			wing.append({"zone": zone, "side": side, "pieces": pieces.slice(first, first + COLUMNS)})
	var banks := maxi(wings[0].size(), wings[1].size())
	_pitch_z = (FIRST_Z - LAST_Z) / maxi(1, banks - 1)
	for wing: Array in wings:
		for row_index in wing.size():
			var row: Dictionary = wing[row_index]
			row["z"] = FIRST_Z - row_index * _pitch_z
			_rows.append(row)
			for col in row.pieces.size():
				var id: String = row.pieces[col]
				var service := ITEM + id
				var base := Vector3(row.side * (FIRST_X + col * PITCH_X), 0, row.z)
				_grid[Vector2i(row.side * (col + 1), row_index)] = service
				_feet[service] = base + FRONT


## A world-space foot point, not the centre of a collision box. Asking a route
## question can plan the numbered bays but must never instantiate their art.
func service_point(service: String) -> Vector3:
	match service:
		"armory_book": return to_global(LECTERN + FRONT)
	if service.begins_with(ITEM):
		_plan()
		if _feet.has(service):
			return to_global(_feet[service])
	return Vector3.INF


static func _near(feet: Vector3, at: Vector3, reach: float) -> bool:
	var height := feet.y - at.y
	return height >= -.12 and height <= FLOOR_SLOP and Vector2(feet.x-at.x, feet.z-at.z).length_squared() <= reach * reach


func service_at(point: Vector3) -> String:
	var feet := to_local(point)
	if absf(feet.y) > FLOOR_SLOP or absf(feet.x) > HALF.x or absf(feet.z) > HALF.y:
		return ""
	if _near(feet, LECTERN + FRONT, FOOT_REACH):
		return "armory_book"
	_plan()
	var col := roundi((absf(feet.x) - FIRST_X) / PITCH_X)
	if col < 0 or col >= COLUMNS:
		return ""
	var row := roundi((FIRST_Z + FRONT.z - feet.z) / _pitch_z)
	var key := Vector2i((col + 1) * signi(roundi(feet.x)), row)
	var service: String = _grid.get(key, "")
	if not service.is_empty() and _near(feet, _feet[service], FOOT_REACH):
		return service
	return ""


func _build_fixtures() -> void:
	_plan()
	Hall.build_room(self, HALF)
	_stock = Node3D.new()
	_stock.name = "GuildStock"
	add_child(_stock)
	var solids := StaticBody3D.new()
	solids.name = "ExhibitPlinths"
	solids.collision_layer = 1
	solids.collision_mask = 0
	add_child(solids)
	var slab := BoxShape3D.new()
	slab.size = Vector3(1.65, TOP, 1.20)
	for row: Dictionary in _rows:
		_build_row(row, solids, slab)
	_build_book(solids, slab)
	for index in 2:
		var dummy := Dummy.new()
		dummy.name = "PracticeHide" if index == 0 else "PracticeStraw"
		dummy.style = index
		dummy.position = Vector3(-5 if index == 0 else 5, 0, -15.8)
		add_child(dummy)
	_focus = Node3D.new()
	_focus.name = "SelectedPlaque"
	add_child(_focus)
	# One visiting reader, one plate. No plate or text draws on idle stands.
	var plate := Node3D.new()
	_focus.add_child(plate)
	plate.position = Vector3(0, .48, .66)
	plate.rotation.x = -.24
	Geo.box(plate, Vector3(1.54, .38, .035), Vector3.ZERO, Geo.material(Color("ad8a4f"), .55, .5))
	Geo.box(plate, Vector3(1.50, .34, .012), Vector3(0, 0, .018), Geo.material(Color("302922"), .24, .7))
	_focus_name = _letter(plate, "", Vector3(0, .095, .03), .0026)
	_focus_detail = _letter(plate, "", Vector3(0, -.066, .03), .00175)
	_focus_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_focus_detail.width = 1.43 / _focus_detail.pixel_size
	_focus.hide()


func _build_row(row: Dictionary, solids: StaticBody3D, slab: Shape3D) -> void:
	var style := "harness" if row.side > 0 else "arms"
	if row.zone in [ZONE_FOCUS, ZONE_STORES]:
		style = "reliquary"
	var bench := Node3D.new()
	bench.name = str(row.zone).validate_node_name() + "_" + str(_rows.find(row))
	_stock.add_child(bench)
	var mesh := _plinth(style)
	# One instanced array per bench, not a fresh set of wood and steel draws at every plinth.
	var inst := MultiMesh.new()
	inst.transform_format = MultiMesh.TRANSFORM_3D
	inst.mesh = mesh
	inst.instance_count = row.pieces.size()
	var line := MultiMeshInstance3D.new()
	line.name = "Pedestals"
	line.multimesh = inst
	bench.add_child(line)
	for i in row.pieces.size():
		var id: String = row.pieces[i]
		var service := ITEM + id
		var base: Vector3 = _feet[service] - FRONT
		inst.set_instance_transform(i, Transform3D(Basis.IDENTITY, base))
		_block(solids, slab, base)
		var stand := Node3D.new()
		stand.name = id.validate_node_name()
		stand.position = base
		bench.add_child(stand)
		_stands[service] = stand
		_unmounted.append(service)
	var title := _letter(bench, str(row.zone), Vector3(row.side * 6.3, .023, row.z + 2.48), .0040)
	title.rotation.x = -PI / 2.0


## The expensive part is the specimen (a baked hand model or imported goods),
## not the shared plinth. Keep gameplay ready even when the host is elsewhere.
func _mount(service: String) -> void:
	var stand: Node3D = _stands[service]
	var specimen := Exhibits.build(service.trim_prefix(ITEM))
	if specimen == null:
		return # the catalog builder has reported the missing visual
	Radiance.apply(specimen, Color("e4bd80"), _exhibit_palette)
	specimen.position = Vector3.UP * TOP
	stand.add_child(specimen)


## One live mount per draw, nearest first even after a camera/seat change. If
## its asset is still loading, leave it queued; the fixture is already usable.
func _dress_nearest(eye: Vector3) -> void:
	var nearest := 0
	var best := INF
	for i in _unmounted.size():
		var foot: Vector3 = _feet[_unmounted[i]]
		var distance := eye.distance_squared_to(foot)
		if distance < best:
			nearest = i
			best = distance
	var service := _unmounted[nearest]
	if Exhibits.ready_to_mount(service.trim_prefix(ITEM)):
		_unmounted.remove_at(nearest)
		_mount(service)


## Deterministic full dressing for tools which survey every exhibit at once.
func prepare_room() -> void:
	while not _unmounted.is_empty():
		_mount(_unmounted.pop_back())


func _plinth(style: String) -> Mesh:
	if _plinths.has(style):
		return _plinths[style]
	var model := Node3D.new()
	var stone := Tex.granite_material(Color("8b8685"))
	var oak := Tex.building_material("wood", Color("9f8b79"))
	var steel := Geo.material(Color("474747"), .58, .56)
	var brass := Geo.material(Color("a7804f"), .64, .51)
	var trim := steel if style == "arms" else brass
	# Low heel, recessed body, capped lip. Reliquaries rise from a faceted
	# baluster; harness forms sit over open trestles; steel has a stone pier.
	Geo.box(model, Vector3(1.57,.13,1.10), Vector3(0,.065,0), stone)
	match style:
		"reliquary":
			var stem := Geo.cylinder(model,.39,.25,.47,Vector3(0,.37,0),oak,8)
			stem.scale.x = 1.4
			Geo.cylinder(model,.43,.39,.07,Vector3(0,.18,0),brass,8)
		"harness":
			for side in [-1, 1]:
				var leg := Geo.box(model, Vector3(.23,.55,.86), Vector3(side*.51,.37,0), oak)
				leg.rotation.z = side * .13
			Geo.box(model, Vector3(1.2,.09,.17),Vector3(0,.30,0),steel)
		_:
			Geo.box(model,Vector3(1.31,.47,.88),Vector3(0,.365,0),stone)
			Geo.box(model,Vector3(1.34,.065,.91),Vector3(0,.235,0),steel)
	Geo.box(model,Vector3(1.60,.11,1.14),Vector3(0,.645,0),trim)
	Geo.box(model,Vector3(1.65,.14,1.20),Vector3(0,TOP-.07,0),oak)
	var skin := Geo.bake_parts(model).mesh
	_plinths[style] = skin
	model.free()
	return skin


func _build_book(solids: StaticBody3D, slab: Shape3D) -> void:
	var desk := Node3D.new()
	desk.name = "AbilityLectern"
	desk.position = LECTERN
	add_child(desk)
	Geo.mesh_node(desk, _plinth("reliquary"), null)
	_block(solids, slab, LECTERN)
	var binding := Geo.material(Color("69392b"), .04, .82)
	var paper := Geo.material(Color("d4b68b"), .01, .88)
	var volume := Node3D.new()
	volume.name = "OpenVolume"
	desk.add_child(volume)
	for side in [-1, 1]:
		var leaf := Node3D.new()
		leaf.position = Vector3(side*.23, TOP+.12, .02)
		leaf.rotation.z = side*.14
		volume.add_child(leaf)
		Geo.box(leaf, Vector3(.48,.06,.69),Vector3.ZERO,binding)
		Geo.box(leaf, Vector3(.44,.065,.64),Vector3(0,.061,0),paper)
		for k in 5:
			Geo.box(leaf,Vector3(.31 if k < 4 else .19,.001,.009),Vector3(0,.095,-.20 + k*.065),binding)
	Geo.bake_parts(volume)
	_letter(desk, "The Ability Book", Vector3(0,.50,.615),.0023)


func _block(solids: StaticBody3D, shape: Shape3D, at: Vector3) -> void:
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position = at + Vector3.UP * TOP * .5
	solids.add_child(collider)


func _letter(parent: Node3D, text: String, at: Vector3, size_m: float) -> Label3D:
	var letter := Label3D.new()
	letter.text = text
	letter.font = TYPE
	letter.font_size = 38
	letter.pixel_size = size_m
	letter.outline_size = 3
	letter.modulate = Color("f4dfb3")
	letter.outline_modulate = Color("211914")
	letter.double_sided = false
	letter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	letter.visibility_range_end = 12.5
	letter.position = at
	parent.add_child(letter)
	return letter


func _controlled(actor) -> bool:
	return is_instance_valid(actor) and actor is WarbandBody and actor.alive and actor.health > 0.0 and not actor.downed and actor.peer_id > 0 \
		and town.controller != null and town.controller.active_body(actor.peer_id) == actor


func _local(actor) -> bool:
	return town.controller != null and town.controller.active_body() == actor


## Use re-reads the actual body's feet; never trust a point or item in a packet.
## The service footprint is strictly in the open front aisle. The eye trace on
## action additionally refuses a use across world geometry (including the door).
func can_use(actor, service: String) -> bool:
	if service.is_empty() or not _controlled(actor) or service_at(actor.global_position) != service:
		return false
	if town.host != null and town.host.roguelite != null and town.host.roguelite.is_running():
		return false
	if _los == null:
		_los = PhysicsRayQueryParameters3D.new()
		_los.collision_mask = 1
	_los.from = actor.global_position + Vector3.UP * 1.28
	_los.to = service_point(service) + Vector3.UP * 1.22
	if service.begins_with(ITEM) or service == "armory_book":
		_los.to -= global_basis.z * FRONT.z
	return get_world_3d().direct_space_state.intersect_ray(_los).is_empty()


func prompt_line(actor) -> String:
	if not _controlled(actor):
		_focus_on("")
		return ""
	var service := service_at(actor.global_position)
	_focus_on(service)
	match service:
		"armory_book": return "G — Read the Ability Book"
	if not service.begins_with(ITEM):
		return ""
	var now := Time.get_ticks_msec()
	if now >= _next_read or _last_reader != actor.get_instance_id():
		_caption = Quartermaster.caption(town, actor, service.trim_prefix(ITEM))
		_last_reader = actor.get_instance_id()
		_next_read = now + 175
	return _caption


func _focus_on(service: String) -> void:
	if _focused == service:
		return
	_focused = service
	_next_read = 0
	if not is_instance_valid(_focus):
		return
	var stand: Node3D = _stands.get(service)
	_focus.visible = is_instance_valid(stand)
	if _focus.visible:
		_focus.global_position = stand.global_position
		var id := service.trim_prefix(ITEM)
		var row := _row_of(id)
		_focus_name.text = str(row.get("name", id))
		_focus_detail.text = str(row.get("summary", ""))


func use(actor, service: String) -> bool:
	if not can_use(actor, service) or not _local(actor):
		return false
	_next_read = 0
	if town.host != null and town.host.flow != null:
		var session = town.host.flow.session
		if session != null and session.role() != "offline":
			return session.armory_use(actor, service)
	if not actor.authoritative:
		return false
	match service:
		"armory_book":
			town._open_forge("abilities")
			return true
	if service.begins_with(ITEM):
		var result: Dictionary = Quartermaster.use(town, actor, service.trim_prefix(ITEM))
		if town.hud != null:
			town.hud.set_status(str(result.message), 2.8)
		return bool(result.ok)
	return false


func _process(_delta: float) -> void:
	if _stock == null or not is_visible_in_tree():
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var eye := to_local(camera.global_position)
	var gap := Vector3(maxf(absf(eye.x) - HALF.x, 0), maxf(absf(eye.y) - Hall.RIDGE, 0), maxf(absf(eye.z) - HALF.y, 0))
	# A spectator and a split party each see the stock near their own camera.
	# Hide only the fine stock at distance, never the building or its lights.
	_stock.visible = gap.length_squared() <= (DRESS_DISTANCE + 8) ** 2
	if not _unmounted.is_empty() and gap.length_squared() <= DRESS_DISTANCE ** 2:
		_dress_nearest(eye)
	if not _focused.is_empty():
		var rider = town.controller.focus_body() if town.controller != null else null
		if not is_instance_valid(rider) or service_at(rider.global_position) != _focused:
			_focus_on("")
