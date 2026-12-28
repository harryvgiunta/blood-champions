extends Node3D
## The Starter Armory in Hearthstead: six starter class pedestals (Ember Staff,
## Bone Staff, Twig Bow, Makeshift Hatchet, Makeshift Sword, Ironwood Shiv) and
## two practice dummies. Selecting any starter equips its weapon and zero-bonus
## class garb. Every stronger weapon and every skill is earned inside a run.

const State = preload("res://scripts/player_state.gd")
const Registry = preload("res://scripts/roguelite/weapon_registry.gd")
const StarterKits = preload("res://scripts/roguelite/starter_kits.gd")
const Hall = preload("res://scripts/warband/armory_hall_art.gd")
const Exhibits = preload("res://scripts/warband/armory_exhibits.gd")
const Radiance = preload("res://scripts/world/item_radiance.gd")
const Quartermaster = preload("res://scripts/warband/armory_quartermaster.gd")
const Dummy = preload("res://scripts/warband/training_dummy.gd")
const Geo = preload("res://scripts/geo.gd")
const Tex = preload("res://scripts/world/texture_library.gd")
const TYPE = preload("res://assets/ui/fonts/IMFellEnglish-Regular.ttf")

const HALF := Vector2(19, 19)
const FRONT := Vector3(0, 0, 1.65)
const AISLE_X := 5.2
const FIRST_Z := 7.0
const PITCH_Z := 6.8
const TOP := 0.84
const FOOT_REACH := 1.05
const FLOOR_SLOP := 0.48
const DRESS_DISTANCE := 22.0
const ITEM := "armory_item:"

const LEFT_STARTERS: Array[String] = ["staff_fire", "staff_bone", "bow_twig"]
const RIGHT_STARTERS: Array[String] = ["hatchet_makeshift", "sword_makeshift", "dagger_ironwood"]
const CLASS_LIGHTS := {
	"staff_fire": Color("ff7832"),
	"staff_bone": Color("94d8c8"),
	"bow_twig": Color("9ad458"),
	"hatchet_makeshift": Color("d85a3a"),
	"sword_makeshift": Color("6ba8e8"),
	"dagger_ironwood": Color("b86cf0"),
}

var town
var _planned := false
var _feet: Dictionary = {}
var _stands: Dictionary = {}
var _rows: Array = []
var _stock: Node3D
var _unmounted: Array[String] = []
static var _plinths: Dictionary[String, Mesh] = {}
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


func contains(point: Vector3) -> bool:
	var p := to_local(point)
	if p.y < -0.15 or absf(p.x) > HALF.x - .4 or absf(p.z) > HALF.y - .4:
		return false
	return p.y < lerpf(Hall.RIDGE, Hall.EAVE, absf(p.x) / HALF.x) - .15


func threshold_point() -> Vector3:
	return to_global(Vector3(0, 0, HALF.y))


func _row_of(id: String) -> Dictionary:
	return State.ITEMS[id]


func _plan() -> void:
	if _planned:
		return
	_planned = true
	_rows = [
		{"zone": "STAVES & BOW", "side": -1, "pieces": LEFT_STARTERS},
		{"zone": "BLADES & HAFT", "side": 1, "pieces": RIGHT_STARTERS},
	]
	for row: Dictionary in _rows:
		var side := int(row.side)
		var pieces: Array = row.pieces
		for idx in pieces.size():
			var id := str(pieces[idx])
			var service := ITEM + id
			var base := Vector3(side * AISLE_X, 0.0, FIRST_Z - float(idx) * PITCH_Z)
			_feet[service] = base + FRONT


func service_point(service: String) -> Vector3:
	if service.begins_with(ITEM):
		_plan()
		if _feet.has(service):
			return to_global(_feet[service])
	return Vector3.INF


static func _near(feet: Vector3, at: Vector3, reach: float) -> bool:
	var height := feet.y - at.y
	return height >= -.12 and height <= FLOOR_SLOP and Vector2(feet.x - at.x, feet.z - at.z).length_squared() <= reach * reach


func service_at(point: Vector3, _actor = null) -> String:
	var feet := to_local(point)
	if absf(feet.y) > FLOOR_SLOP or absf(feet.x) > HALF.x or absf(feet.z) > HALF.y:
		return ""
	_plan()
	var best := ""
	var best_sq := FOOT_REACH * FOOT_REACH
	for service: String in _feet:
		var at: Vector3 = _feet[service]
		var height := feet.y - at.y
		if height < -.12 or height > FLOOR_SLOP:
			continue
		var d2 := Vector2(feet.x - at.x, feet.z - at.z).length_squared()
		if d2 <= best_sq:
			best_sq = d2
			best = service
	return best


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
	var banner := _letter(self, "STARTER ARMORY   ·   CHOOSE YOUR CLASS KIT", Vector3(0.0, 3.85, 11.2), .0054)
	banner.modulate = Color("ffdca2")
	var sub := _letter(self, "6 STARTER KITS  ·  ZERO-BONUS CLASS GARB  ·  ALL UPGRADES EARNED IN RUNS", Vector3(0.0, 3.32, 11.2), .0025)
	sub.modulate = Color("d8ceb8")
	for index in 2:
		var dummy := Dummy.new()
		dummy.name = "PracticeHide" if index == 0 else "PracticeStraw"
		dummy.style = index
		dummy.position = Vector3(-5 if index == 0 else 5, 0, -15.8)
		add_child(dummy)
	_focus = Node3D.new()
	_focus.name = "SelectedPlaque"
	add_child(_focus)
	var plate := Node3D.new()
	_focus.add_child(plate)
	plate.position = Vector3(0, .48, .66)
	plate.rotation.x = -.24
	Geo.box(plate, Vector3(1.60, .44, .035), Vector3.ZERO, Geo.material(Color("ad8a4f"), .55, .5))
	Geo.box(plate, Vector3(1.56, .40, .012), Vector3(0, 0, .018), Geo.material(Color("302922"), .24, .7))
	_focus_name = _letter(plate, "", Vector3(0, .115, .03), .0026)
	_focus_detail = _letter(plate, "", Vector3(0, -.068, .03), .00165)
	_focus_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_focus_detail.width = 1.48 / _focus_detail.pixel_size
	_focus.hide()


func _build_row(row: Dictionary, solids: StaticBody3D, slab: Shape3D) -> void:
	var bench := Node3D.new()
	bench.name = str(row.zone).validate_node_name()
	_stock.add_child(bench)
	var pieces: Array = row.pieces
	for i in pieces.size():
		var id := str(pieces[i])
		var service := ITEM + id
		var base: Vector3 = _feet[service] - FRONT
		var style := "reliquary" if Registry.class_of(id) == Registry.STAFF else "arms"
		var plinth := MeshInstance3D.new()
		plinth.name = "Plinth_" + id
		plinth.mesh = _plinth(style)
		plinth.position = base
		bench.add_child(plinth)
		_block(solids, slab, base)
		var stand := Node3D.new()
		stand.name = id.validate_node_name()
		stand.position = base
		bench.add_child(stand)
		var kit := StarterKits.kit_for(id)
		var floor_tag := _letter(stand, "%s  ·  %s" % [str(State.ITEMS[id].name), str(kit.class_name)],
			Vector3(0, .024, 1.05), .0024)
		floor_tag.rotation.x = -PI / 2.0
		var accent_col: Color = CLASS_LIGHTS.get(id, Color("f0c878"))
		var accent_mat := StandardMaterial3D.new()
		accent_mat.albedo_color = accent_col
		accent_mat.roughness = 0.35
		accent_mat.metallic = 0.2
		accent_mat.emission_enabled = true
		accent_mat.emission = accent_col
		accent_mat.emission_energy_multiplier = 1.65
		Geo.box(stand, Vector3(1.66, .026, 1.21), Vector3(0.0, TOP - .145, 0.0), accent_mat)
		_stands[service] = stand
		_unmounted.append(service)
	var title := _letter(bench, str(row.zone), Vector3(int(row.side) * AISLE_X, .023, FIRST_Z + 2.85), .0040)
	title.rotation.x = -PI / 2.0


func _mount(service: String) -> void:
	var stand: Node3D = _stands[service]
	var specimen := Exhibits.build(service.trim_prefix(ITEM))
	if specimen == null:
		return
	Radiance.apply(specimen, Color("e4bd80"), _exhibit_palette)
	specimen.position = Vector3.UP * TOP
	stand.add_child(specimen)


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
	Geo.box(model, Vector3(1.57, .13, 1.10), Vector3(0, .065, 0), stone)
	match style:
		"reliquary":
			var stem := Geo.cylinder(model, .39, .25, .47, Vector3(0, .37, 0), oak, 8)
			stem.scale.x = 1.4
			Geo.cylinder(model, .43, .39, .07, Vector3(0, .18, 0), brass, 8)
		_:
			Geo.box(model, Vector3(1.31, .47, .88), Vector3(0, .365, 0), stone)
			Geo.box(model, Vector3(1.34, .065, .91), Vector3(0, .235, 0), steel)
	Geo.box(model, Vector3(1.60, .11, 1.14), Vector3(0, .645, 0), trim)
	Geo.box(model, Vector3(1.65, .14, 1.20), Vector3(0, TOP - .07, 0), oak)
	var skin := Geo.bake_parts(model).mesh
	_plinths[style] = skin
	model.free()
	return skin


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
	letter.visibility_range_end = 15.0
	letter.position = at
	parent.add_child(letter)
	return letter


func _controlled(actor) -> bool:
	return is_instance_valid(actor) and actor is WarbandBody and actor.alive and actor.health > 0.0 and not actor.downed and actor.peer_id > 0 \
		and town.controller != null and town.controller.body_for_peer(actor.peer_id) == actor


func _local(actor) -> bool:
	return town.controller != null and town.controller.body_for_peer(town.controller.local_peer_id) == actor


func can_use(actor, service: String) -> bool:
	if not service.begins_with(ITEM) or not _controlled(actor) or actor.floor_pending or service_at(actor.global_position, actor) != service:
		return false
	if town.host != null and town.host.roguelite != null and town.host.roguelite.is_running():
		return false
	if _los == null:
		_los = PhysicsRayQueryParameters3D.new()
		_los.collision_mask = 1
	_los.from = actor.global_position + Vector3.UP * 1.28
	_los.to = service_point(service) + Vector3.UP * 1.22 - global_basis.z * FRONT.z
	return get_world_3d().direct_space_state.intersect_ray(_los).is_empty()


func prompt_line(actor) -> String:
	if not _local(actor):
		return ""
	if not _controlled(actor):
		_focus_on("")
		return ""
	var service := service_at(actor.global_position, actor)
	_focus_on(service)
	if not service.begins_with(ITEM):
		return ""
	var now := Time.get_ticks_msec()
	if now >= _next_read or _last_reader != actor.get_instance_id():
		var id := service.trim_prefix(ITEM)
		_caption = Quartermaster.caption(town, actor, id)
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
		var kit := StarterKits.kit_for(id)
		_focus_name.text = "%s  ·  %s" % [str(row.get("name", id)), str(kit.class_name)]
		_focus_detail.text = str(kit.summary)


func use(actor, service: String, _off_hand: bool = false) -> bool:
	if not can_use(actor, service) or not _local(actor):
		return false
	_next_read = 0
	var slot := "main"
	if town.host != null and town.host.flow != null:
		var session = town.host.flow.session
		if session != null and session.role() != "offline":
			return session.armory_use(actor, service, slot)
	if not actor.authoritative:
		return false
	var result: Dictionary = Quartermaster.use(town, actor, service.trim_prefix(ITEM), slot)
	if town.hud != null:
		town.hud.set_status(str(result.message), 2.8)
	return bool(result.ok)


func _process(_delta: float) -> void:
	if _stock == null or not is_visible_in_tree():
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var eye := to_local(camera.global_position)
	var gap := Vector3(maxf(absf(eye.x) - HALF.x, 0), maxf(absf(eye.y) - Hall.RIDGE, 0), maxf(absf(eye.z) - HALF.y, 0))
	_stock.visible = gap.length_squared() <= (DRESS_DISTANCE + 8) ** 2
	if not _unmounted.is_empty() and gap.length_squared() <= DRESS_DISTANCE ** 2:
		_dress_nearest(eye)
	if not _focused.is_empty():
		var rider = town.controller.body_for_peer(town.controller.local_peer_id) if town.controller != null else null
		if not is_instance_valid(rider) or service_at(rider.global_position, rider) != _focused:
			_focus_on("")
