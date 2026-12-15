extends Node3D
## The guildhall shares Hearthstead's ground. The shell, fixtures and collision
## are permanent on every peer; only dressing the individual stands is staged.

const State = preload("res://scripts/player_state.gd")
const Registry = preload("res://scripts/roguelite/weapon_registry.gd")
const Hall = preload("res://scripts/warband/armory_hall_art.gd")
const Exhibits = preload("res://scripts/warband/armory_exhibits.gd")
const Radiance = preload("res://scripts/world/item_radiance.gd")
const Quartermaster = preload("res://scripts/warband/armory_quartermaster.gd")
const Dummy = preload("res://scripts/warband/training_dummy.gd")
const Plasma = preload("res://scripts/warband/armory_plasma.gd")
const StarterBay = preload("res://scripts/warband/armory_starter_bay.gd")
const Skills = preload("res://scripts/skills/skill_rules.gd")
const Lectern = preload("res://scripts/warband/armory_skill_lectern.gd")
const Picker = preload("res://scripts/warband/armory_skill_picker.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const Geo = preload("res://scripts/geo.gd")
const Tex = preload("res://scripts/world/texture_library.gd")
const TYPE = preload("res://assets/ui/fonts/IMFellEnglish-Regular.ttf")
const HALF := Vector2(19, 19)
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
const STARTER := "armory_starter:"
const SKILL := "armory_skill:"
# Both orders use the same free lectern service, never an offhand request.
const SKILL_F := SKILL + "f:"
const SKILL_STATION := "armory_skills"
# A small shared ward palette, rather than one shader material per exhibit.
const WARD_TINTS := [Color("699ff0"), Color("c484eb"), Color("49d3be"), Color("f29b72")]
const ZONE_MELEE := "EDGE & HAFT"
const ZONE_BOW := "BOWYER"
const ZONE_STAFF := "STAVES"
const ZONE_SHIELD := "SHIELDS"

var town
var starter_bay: StarterBay
var skill_picker: Picker
var _reader: WarbandBody
var _resume_reader := false
var _reading_spot := Lectern.BASE + FRONT.rotated(Vector3.UP, Lectern.YAW)
var _ledger: RogueliteMeta
var _field_bounds: Dictionary[String, AABB] = {}
var _fields: Dictionary[String, MeshInstance3D] = {}
var _shown_main := ""
var _shown_starter := ""
var _shown_dual := false
# Immutable plans by grip and main item; never cache a visitor's access.
var _rites_by_grip := {false: {}, true: {}}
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
static var _plinths: Dictionary[String, Mesh] = {}
var _exhibit_palette := {}
var _los: PhysicsRayQueryParameters3D
var _focus: Node3D
var _focus_name: Label3D
var _focus_detail: Label3D
var _focused := ""
var _focused_rite_foot := Vector3.INF
var _last_reader := 0
var _next_read := 0
var _caption := ""

func setup(host_town) -> void:
	town = host_town
	_ledger = get_node("/root/Roguelite") as RogueliteMeta
	_ledger.meta_changed.connect(_on_meta_changed)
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
	return State.ITEMS[id]


func _plan() -> void:
	if _planned:
		return
	_planned = true
	var groups := {ZONE_MELEE: [], ZONE_BOW: [], ZONE_STAFF: [], ZONE_SHIELD: []}
	for id in Registry.armory_ids():
		if Registry.armory_slot(id) == "off":
			groups[ZONE_SHIELD].append(id)
			continue
		var school := Registry.class_of(id)
		var zone := ZONE_BOW if school == Registry.RANGED else (ZONE_STAFF if school == Registry.STAFF else ZONE_MELEE)
		groups[zone].append(id)
	var wings := [[], []]
	for zone: String in groups:
		var pieces: Array = groups[zone]
		for first in range(0, pieces.size(), COLUMNS):
			var side := -1 if wings[0].size() <= wings[1].size() else 1
			wings[0 if side < 0 else 1].append({"zone": zone, "side": side, "pieces": pieces.slice(first, first + COLUMNS)})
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
	if service == SKILL_STATION or _skill_order(service):
		return to_global(_reading_spot)
	if service.begins_with(STARTER):
		var slot := _starter_slot(service)
		if slot >= 0:
			return to_global(StarterBay.base(slot) + FRONT)
	if service.begins_with(ITEM):
		_plan()
		if _feet.has(service):
			return to_global(_feet[service])
	return Vector3.INF


static func _near(feet: Vector3, at: Vector3, reach: float) -> bool:
	var height := feet.y - at.y
	return height >= -.12 and height <= FLOOR_SLOP and Vector2(feet.x-at.x, feet.z-at.z).length_squared() <= reach * reach


func service_at(point: Vector3, actor = null) -> String:
	var feet := to_local(point)
	if absf(feet.y) > FLOOR_SLOP or absf(feet.x) > HALF.x or absf(feet.z) > HALF.y:
		return ""
	if _near(feet, _reading_spot, 1.10):
		return SKILL_STATION
	# Only ask for a visitor's hands at the rites, never in the stock lookup
	# (or on the far side of town). Default to this machine's seat, not its camera.
	if absf(feet.z - (StarterBay.BAY_Z + FRONT.z)) <= FOOT_REACH:
		if actor == null and town != null and town.controller != null:
			actor = town.controller.body_for_peer(town.controller.local_peer_id)
		if _can_study(actor):
			var item_id := _study_item(actor)
			for row in _rite_plan(item_id, actor.rig.weapon == "dual"):
				if _near(feet, StarterBay.base(row.slot) + FRONT, FOOT_REACH):
					return row.service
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
	starter_bay = StarterBay.new()
	starter_bay.name = "StarterRites"
	add_child(starter_bay)
	starter_bay.setup()
	Lectern.build(self, solids)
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
	var style := "reliquary" if row.zone == ZONE_STAFF else "arms"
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

## The expensive part is the baked weapon model, not its plinth.
func _mount(service: String) -> void:
	var stand: Node3D = _stands[service]
	var specimen := Exhibits.build(service.trim_prefix(ITEM))
	if specimen == null:
		return # the catalog builder has reported the missing visual
	Radiance.apply(specimen, Color("e4bd80"), _exhibit_palette)
	specimen.position = Vector3.UP * TOP
	stand.add_child(specimen)
	var id := service.trim_prefix(ITEM)
	if not Registry.is_default(id):
		# Bounds are measured in the exhibit root's space. The field belongs to
		# the stand, as a sibling, leaving the entire baked hierarchy untouched.
		_field_bounds[id] = specimen.transform * (specimen.get_meta("display_bounds") as AABB)
		_sync_field(id)


func weapon_field(id: String) -> MeshInstance3D:
	return _fields.get(id)


func _sync_field(id: String) -> void:
	var locked := not _ledger.is_unlocked(id)
	var field := weapon_field(id)
	if field == null and locked:
		field = Plasma.shell(_field_bounds[id], WARD_TINTS[id.hash() % WARD_TINTS.size()])
		_stands[ITEM + id].add_child(field)
		_fields[id] = field
	if field != null:
		field.visible = locked


func _on_meta_changed() -> void:
	for id: String in _field_bounds:
		_sync_field(id)
	_next_read = 0
	_refresh_bay()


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
	# A staff uses a faceted baluster; steel stands on a stone pier.
	Geo.box(model, Vector3(1.57,.13,1.10), Vector3(0,.065,0), stone)
	match style:
		"reliquary":
			var stem := Geo.cylinder(model,.39,.25,.47,Vector3(0,.37,0),oak,8)
			stem.scale.x = 1.4
			Geo.cylinder(model,.43,.39,.07,Vector3(0,.18,0),brass,8)
		_:
			Geo.box(model,Vector3(1.31,.47,.88),Vector3(0,.365,0),stone)
			Geo.box(model,Vector3(1.34,.065,.91),Vector3(0,.235,0),steel)
	Geo.box(model,Vector3(1.60,.11,1.14),Vector3(0,.645,0),trim)
	Geo.box(model,Vector3(1.65,.14,1.20),Vector3(0,TOP-.07,0),oak)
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
	letter.visibility_range_end = 12.5
	letter.position = at
	parent.add_child(letter)
	return letter


func _controlled(actor) -> bool:
	return is_instance_valid(actor) and actor is WarbandBody and actor.alive and actor.health > 0.0 and not actor.downed and actor.peer_id > 0 \
		and town.controller != null and town.controller.body_for_peer(actor.peer_id) == actor


func _local(actor) -> bool:
	return town.controller != null and town.controller.body_for_peer(town.controller.local_peer_id) == actor


## The host can validate a remote visitor without changing the local display.
func _can_study(actor) -> bool:
	return _controlled(actor) and is_instance_valid(actor.rig) \
		and (_local(actor) or (actor.authoritative and not town.warband.lent)) \
		and not (town.host != null and town.host.roguelite != null and town.host.roguelite.is_running())


func _study_item(actor) -> String:
	var id := str(actor.rig.held_main_id)
	if not Registry.has(id) or (_local(actor) and not _ledger.is_unlocked(id)):
		return ""
	return id


## Both the physical footprint and the visible row come from this item plan.
## Never derive an option from a broad ability tag (axes and clubs share one).
func _rite_plan(id: String, dual: bool) -> Array[Dictionary]:
	var plans: Dictionary = _rites_by_grip[dual]
	if plans.has(id):
		return plans[id]
	var plan: Array[Dictionary] = []
	var item: Dictionary = State.ITEMS.get(id, {})
	if not Registry.has(id):
		return plan
	var options := Rules.starter_options_for_item(item, dual)
	for index in mini(options.size(), StarterBay.PLACES.size()):
		var ability: String = options[index]
		var slot := index
		plan.append({"weapon": id, "ability": ability, "slot": slot,
			"service": STARTER + id + ":" + ability})
	plans[id] = plan
	return plan


## Decode catalog identities, not local rows: a host and a guest with entirely
## different hands must agree on the point at which the press took place.
func _starter_slot(service: String) -> int:
	var words := service.split(":")
	if words.size() != 3 or words[0] != "armory_starter":
		return -1
	for row in _rite_plan(words[1], words[2] == Rules.DUAL_STARTER):
		if row.ability == words[2]:
			return row.slot
	return -1


func starter_rows(actor) -> Array[Dictionary]:
	if not _can_study(actor):
		return []
	return _starter_rows(_study_item(actor), Rules.primary_starter(actor.rig), actor.rig.weapon == "dual")


func _starter_rows(main: String, primary: String, dual: bool) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for place in _rite_plan(main, dual):
		var row := place.duplicate()
		row["selected"] = row.ability == primary
		rows.append(row)
	return rows


func _refresh_bay() -> void:
	var actor = town.controller.body_for_peer(town.controller.local_peer_id) if town.controller != null else null
	var studying := is_instance_valid(actor) and contains(actor.global_position) and _can_study(actor)
	var main := _study_item(actor) if studying else ""
	var chosen := Rules.primary_starter(actor.rig) if not main.is_empty() else ""
	var dual: bool = not main.is_empty() and actor.rig.weapon == "dual"
	if _shown_main == main and _shown_starter == chosen and _shown_dual == dual:
		return
	_shown_main = main
	_shown_starter = chosen
	_shown_dual = dual
	starter_bay.show_rows(_starter_rows(main, chosen, dual))


func choose_starter(actor, service: String) -> Dictionary:
	if not service.begins_with(STARTER) or not can_use(actor, service) or not actor.authoritative or town.warband.lent:
		return {"ok": false, "message": "Approach a matching Starter Rite in your living body."}
	var words := service.split(":")
	var result: Dictionary = town.warband.choose_starter(town.controller.player_of(actor), words[1], words[2])
	if _local(actor) and result.get("ok", false):
		_refresh_bay()
	return result


static func _skill_id(service: String) -> String:
	return service.trim_prefix(SKILL_F if service.begins_with(SKILL_F) else SKILL)


static func _skill_order(service: String) -> bool:
	return service.begins_with(SKILL) and Skills.lectern_ids.has(_skill_id(service))


func choose_skill(actor, service: String) -> Dictionary:
	if not _skill_order(service) or not can_use(actor, service) or not actor.authoritative:
		return {"ok": false, "message": "Approach the Skill Lectern in your living body."}
	return town.warband.choose_skill(town.controller.player_of(actor), _skill_id(service), service.begins_with(SKILL_F))


func picking_skill() -> bool:
	return is_instance_valid(skill_picker) and skill_picker.visible


func close_picker() -> void:
	if not picking_skill(): return
	skill_picker.hide()
	_reader = null
	if _resume_reader:
		_resume_reader = false
		town.controller.input_enabled = true


func _open_picker(actor: WarbandBody) -> bool:
	if town.panels_open() or (town.host != null and town.host._panel_open()):
		return false
	if skill_picker == null:
		skill_picker = Picker.new()
		skill_picker.name = "SkillPicker"
		add_child(skill_picker)
		skill_picker.dismissed.connect(close_picker)
		skill_picker.equipped.connect(_submit_skill)
	_reader = actor
	var player_id: int = town.controller.player_of(actor)
	skill_picker.open(town.warband.skill_for(player_id), town.warband.skill_for(player_id, true))
	# Apply the existing scene gate now, not one frame after the opening R.
	if town.host != null:
		town.host._tick_frame(0.0)
	else:
		_resume_reader = town.controller.input_enabled
		town.controller.input_enabled = false
	return true


func _submit_skill(id: String, secondary: bool) -> void:
	var actor := _reader
	close_picker()
	if not _controlled(actor) or not _local(actor) or service_at(actor.global_position, actor) != SKILL_STATION:
		if town.hud != null:
			town.hud.set_status("Return to the Skill Lectern to equip a skill.", 2.8)
		return
	use(actor, (SKILL_F if secondary else SKILL) + id)


## Use re-reads the actual body's feet; never trust a point or item in a packet.
## The service footprint is strictly in the open front aisle. The eye trace on
## action additionally refuses a use across world geometry (including the door).
func can_use(actor, service: String) -> bool:
	var station := SKILL_STATION if _skill_order(service) else service
	if service.is_empty() or not _controlled(actor) or actor.floor_pending or service_at(actor.global_position, actor) != station:
		return false
	if town.host != null and town.host.roguelite != null and town.host.roguelite.is_running():
		return false
	if _los == null:
		_los = PhysicsRayQueryParameters3D.new()
		_los.collision_mask = 1
	_los.from = actor.global_position + Vector3.UP * 1.28
	if station == SKILL_STATION:
		_los.to = to_global(Lectern.BASE + Vector3.UP * 1.55)
	else:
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
	if service == SKILL_STATION:
		return "R - Skill Lectern   ·   " + Picker.binding_text(actor.skill_id, actor.skill_f_id)
	if service.begins_with(STARTER):
		var words := service.split(":")
		var item: Dictionary = State.ITEMS[words[1]]
		return "R - Primary starter: %s for %s" % [Rules.by_id(words[2]).name, item.name]
	if not service.begins_with(ITEM):
		return ""
	var now := Time.get_ticks_msec()
	if now >= _next_read or _last_reader != actor.get_instance_id():
		var id := service.trim_prefix(ITEM)
		_caption = Quartermaster.caption(town, actor, id)
		if Registry.has(id):
			_caption += " · Main-hand lesson at Starter Rites."
		else:
			_caption += " · Guard to block incoming shots."
		_last_reader = actor.get_instance_id()
		_next_read = now + 175
	return _caption


func _focus_on(service: String) -> void:
	if _focused == service:
		return
	_focused = service
	if service.begins_with(STARTER):
		_focused_rite_foot = StarterBay.base(_starter_slot(service)) + FRONT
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


func use(actor, service: String, off_hand: bool = false) -> bool:
	if not can_use(actor, service) or not _local(actor):
		return false
	if service == SKILL_STATION:
		return _open_picker(actor)
	# A swap between reading a prompt and pressing R must not silently take
	# a different weapon's lesson from under the same pair of feet.
	if service.begins_with(STARTER) and _focused.begins_with(STARTER) and _focused != service \
			and _near(to_local(actor.global_position), _focused_rite_foot, FOOT_REACH):
		return false
	_next_read = 0
	var slot := Registry.armory_slot(service.trim_prefix(ITEM)) if service.begins_with(ITEM) else "main"
	if off_hand and service.begins_with(ITEM):
		slot = "off"
	if town.host != null and town.host.flow != null:
		var session = town.host.flow.session
		if session != null and session.role() != "offline":
			return session.armory_use(actor, service, slot)
	if not actor.authoritative:
		return false
	if service.begins_with(STARTER) or service.begins_with(SKILL):
		var result := choose_skill(actor, service) if service.begins_with(SKILL) else choose_starter(actor, service)
		if town.hud != null:
			town.hud.set_status(str(result.message), 2.8)
		return bool(result.ok)
	if service.begins_with(ITEM):
		var result: Dictionary = Quartermaster.use(town, actor, service.trim_prefix(ITEM), slot)
		if town.hud != null:
			town.hud.set_status(str(result.message), 2.8)
		return bool(result.ok)
	return false


func _process(_delta: float) -> void:
	if picking_skill() and (not is_visible_in_tree() or not _controlled(_reader) or _reader.floor_pending or not _local(_reader) \
			or service_at(_reader.global_position, _reader) != SKILL_STATION \
			or (town.host != null and town.host.roguelite != null and town.host.roguelite.is_running())):
		close_picker()
	elif picking_skill():
		# The reader may reopen before the guest's last receipt arrives.
		skill_picker.sync_binding(_reader.skill_id, _reader.skill_f_id)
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
	if gap.is_zero_approx() or starter_bay.visible:
		_refresh_bay()
	if not _focused.is_empty():
		var rider = town.controller.body_for_peer(town.controller.local_peer_id) if town.controller != null else null
		if not is_instance_valid(rider):
			_focus_on("")
		elif _focused.begins_with(STARTER):
			# Keep the last shown word until the HUD reads a new one or the
			# visitor leaves. A dress notification is not an acknowledgement.
			if not _near(to_local(rider.global_position), _focused_rite_foot, FOOT_REACH):
				_focus_on("")
		elif service_at(rider.global_position, rider) != _focused:
			_focus_on("")
