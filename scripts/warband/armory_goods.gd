extends RefCounted
## Static, +Z-facing goods for the town armory. The slot mesh in each character
## GLB is already in metric bind space; read its resource from the PackedScene,
## not from a running Archer or Skeleton3D. No clips, scripts or physics here.
const Catalog := preload("res://scripts/player_state.gd")
const Armor := preload("res://scripts/armor_data.gd")
const Bow := preload("res://scripts/bow.gd")
const RANGER := "res://assets/characters/ironwood_ranger.glb"
const MAKESHIFT := "res://assets/characters/armor/ironwood_makeshift.glb"
const NAKED := "res://assets/characters/armor/ironwood_naked.glb"
const GOODS := "res://assets/props/armory_goods/armory_goods.glb"
const LEATHER := {
	"head": ["Male_Ranger_Head_Hood"],
	"chest": ["Male_Ranger_Body", "Male_Ranger_Body_Belt_1", "Male_Ranger_Body_Belt_2", "Male_Ranger_Acc_Pauldron"],
	"hands": ["Male_Ranger_Arms_Bracer", "Armor_Leather_Hands"],
	"legs": ["Male_Ranger_Legs", "Ranger_Base_Calf"], "feet": ["Male_Ranger_Feet_Boots"],
}

# Each entry contains Mesh resources, never a node. Libraries load on demand.
static var _libraries: Dictionary = {}
static var _requests: Dictionary[String, bool] = {}
static var _joined: Dictionary[String, ArrayMesh] = {}
static var _tailored: Dictionary = {}
static var _bronze: StandardMaterial3D

static func _sheet_for(item: Dictionary) -> String:
	if item.category != "armor":
		return GOODS
	match Armor.SET_IDS[int(item["set"])]:
		"makeshift": return MAKESHIFT
		"naked": return RANGER if item.slot == "head" else NAKED
	return RANGER

# Live dressing polls instead of blocking inside load() on the first specimen
# from a new sheet. Synchronous callers (prepare_room, a direct loot request)
# can finish the very same request in _library. At most four fixed sheet IDs.
static func ready_to_mount(item_id: String) -> bool:
	var item: Dictionary = Catalog.ITEMS.get(item_id, {})
	if item.is_empty() or item.slot in ["main", "off"]:
		return true
	var path := _sheet_for(item)
	if _libraries.has(path):
		return true
	if not _requests.has(path):
		if ResourceLoader.load_threaded_request(path, "PackedScene") != OK:
			return true # let the ordinary builder report the missing sheet
		_requests[path] = true
	return ResourceLoader.load_threaded_get_status(path) != ResourceLoader.THREAD_LOAD_IN_PROGRESS

static func _library(path: String) -> Dictionary:
	if _libraries.has(path):
		return _libraries[path]
	var sheet: PackedScene
	if _requests.erase(path):
		sheet = ResourceLoader.load_threaded_get(path) as PackedScene
	else:
		sheet = load(path) as PackedScene
	if sheet == null:
		push_error("Armory goods: missing " + path)
		return {}
	var state := sheet.get_state()
	var models := {}
	for i in state.get_node_count():
		if state.get_node_type(i) != &"MeshInstance3D":
			continue
		for p in state.get_node_property_count(i):
			if state.get_node_property_name(i, p) == &"mesh":
				models[String(state.get_node_name(i))] = state.get_node_property_value(i, p)
				break
	_libraries[path] = models
	return models

static func _metal() -> StandardMaterial3D:
	if _bronze == null:
		_bronze = StandardMaterial3D.new()
		_bronze.albedo_color = Color("a48261")
		_bronze.metallic = 0.46
		_bronze.roughness = 0.53
	return _bronze

# Re-lay the two separate gloves of a T-pose side by side, pointing the fingers
# forward on the bench. This is rigid on each half, including tangent frames.
# The linen shirt and shorts are their actual outer garment surfaces only. The
# cast of the bare hand terminates at the wrist, rather than showing a torn arm.
static func _tailor(source: Mesh, part: String, slot: String, bare: bool) -> Mesh:
	if _tailored.has(part):
		return _tailored[part]
	var result := ArrayMesh.new()
	var left := Basis(Vector3.UP, PI * 0.43)
	var right := Basis(Vector3.UP, -PI * 0.43)
	for s in source.get_surface_count():
		var mat := source.surface_get_material(s)
		if bare and slot in ["chest", "legs"] and mat != null and mat.resource_name.contains("Skin"):
			continue
		var arr := source.surface_get_arrays(s)
		arr[Mesh.ARRAY_BONES] = null
		arr[Mesh.ARRAY_WEIGHTS] = null
		if slot == "hands":
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var tangents := PackedFloat32Array()
			if arr[Mesh.ARRAY_TANGENT] != null:
				tangents = arr[Mesh.ARRAY_TANGENT]
			for i in v.size():
				var h := signf(v[i].x)
				# The cast has a flat-cut cuff at the wrist (x=.70). Collapse
				# proximal forearm vertices inside that cuff, away from view.
				if bare and absf(v[i].x) < 0.70:
					v[i] = Vector3(h * 0.70, 1.445, -0.068)
				var turn := left if h < 0.0 else (right if h > 0.0 else Basis.IDENTITY)
				v[i] = turn * (v[i] - Vector3(h * 0.69, 1.44, -0.062)) + Vector3(h * 0.13, 0, 0)
				normals[i] = turn * normals[i]
				if not tangents.is_empty():
					var t := i * 4
					var tangent := turn * Vector3(tangents[t], tangents[t+1], tangents[t+2])
					tangents[t] = tangent.x
					tangents[t+1] = tangent.y
					tangents[t+2] = tangent.z
			arr[Mesh.ARRAY_VERTEX] = v
			arr[Mesh.ARRAY_NORMAL] = normals
			if not tangents.is_empty():
				arr[Mesh.ARRAY_TANGENT] = tangents
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		result.surface_set_material(result.get_surface_count()-1, mat)
	_tailored[part] = result
	return result

static func _mount(root: Node3D, part: String, mesh: Mesh, override: Material = null) -> void:
	var view := MeshInstance3D.new()
	view.name = part
	view.mesh = mesh
	view.material_override = override
	root.add_child(view)

static func _armor(root: Node3D, item: Dictionary) -> bool:
	var slot := String(item.slot)
	var set_name := String(Armor.SET_IDS[int(item["set"])])
	var bare := set_name == "naked"
	var cast := bare and slot in ["head", "feet", "hands"]
	var parts: Array = ["Armor_%s_%s" % [set_name.capitalize(), slot.capitalize()]]
	var path := _sheet_for(item)
	if set_name == "leather":
		parts = LEATHER[slot]
	elif bare and slot == "head":
		parts = ["Ranger_Head_SuperHero_Male", "Ranger_Head_Eyes"]
	var library := _library(path)
	for part: String in parts:
		var mesh: Mesh = library.get(part)
		if mesh == null:
			push_error("Armory goods: missing %s in %s" % [part, path])
			return false
		if slot == "hands" or (bare and slot in ["chest", "legs"]):
			mesh = _tailor(mesh, part, slot, bare)
		_mount(root, part, mesh, _metal() if cast else null)
	return true

# Keep independently imported surfaces shared. Only pieces repeating the same
# material need baking (e.g. earthen cast eyes, two belts, three real shafts).
static func _batch(root: Node3D, item_id: String) -> void:
	var cached: ArrayMesh = _joined.get(item_id)
	var uses := {}
	for child: MeshInstance3D in root.get_children():
		for s in child.mesh.get_surface_count():
			var mat := child.get_active_material(s)
			uses[mat] = int(uses.get(mat, 0)) + 1
	var tools := {}
	for child: MeshInstance3D in root.get_children():
		var repeated := false
		for s in child.mesh.get_surface_count():
			if int(uses[child.get_active_material(s)]) > 1:
				repeated = true
				break
		if not repeated:
			continue
		if cached != null:
			child.free()
			continue
		for s in child.mesh.get_surface_count():
			var mat := child.get_active_material(s)
			var surface: SurfaceTool = tools.get(mat)
			if surface == null:
				surface = SurfaceTool.new()
				surface.begin(Mesh.PRIMITIVE_TRIANGLES)
				tools[mat] = surface
			surface.append_from(child.mesh, s, child.transform)
		child.free()
	if cached != null:
		_mount(root, "JoinedFittings", cached)
	elif not tools.is_empty():
		var merged := ArrayMesh.new()
		for mat: Material in tools:
			var surface: SurfaceTool = tools[mat]
			surface.set_material(mat)
			surface.commit(merged)
		_joined[item_id] = merged
		_mount(root, "JoinedFittings", merged)

static func _frame(root: Node3D, envelope: Vector3, max_scale: float) -> void:
	var bounds: AABB
	var first := true
	for child: MeshInstance3D in root.get_children():
		var box := child.transform * child.mesh.get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
	var extent := bounds.size.max(Vector3.ONE * 0.001)
	var ratios := envelope / extent
	var scale_factor := minf(max_scale, ratios[ratios.min_axis_index()])
	var center := bounds.get_center()
	var offset := Vector3(center.x, bounds.position.y, center.z)
	for child: Node3D in root.get_children():
		child.position = (child.position - offset) * scale_factor
		child.basis = child.basis.scaled(Vector3.ONE * scale_factor)

static func build(item_id: String) -> Node3D:
	var item: Dictionary = Catalog.ITEMS.get(item_id, {})
	if item.is_empty() or item.slot in ["main", "off"]:
		return null
	var root := Node3D.new()
	root.name = "Exhibit_" + item_id
	root.set_meta(&"item_id", item_id)
	if item.category == "armor":
		if not _armor(root, item):
			root.free()
			return null
		_frame(root, Vector3(0.92, 0.94, 0.68), 1.55)
	else:
		# The small objects include their own fitted tray or stretcher in the
		# authored surface. The three arrow samples share the flight mesh.
		var model: Mesh = _library(GOODS).get(item_id)
		if model == null:
			push_error("Armory goods: no specimen for " + item_id)
			root.free()
			return null
		_mount(root, "Sample_" + item_id, model)
		if item_id == "arrow":
			var arrow := Bow.create_arrow_visual()
			var part := arrow.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
			var mesh := part.mesh
			arrow.free()
			for i in 3:
				_mount(root, "Shaft%d" % i, mesh)
				var shaft := root.get_child(-1) as MeshInstance3D
				shaft.rotation.y = -PI * 0.5
				shaft.position = Vector3(-Bow.ARROW_LENGTH * 0.5, 0.118 + i * 0.09, 0.125 - i * 0.12)
		_frame(root, Vector3(1.0, 0.87, 0.66), 2.0)
	_batch(root, item_id)
	return root
