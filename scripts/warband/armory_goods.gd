extends RefCounted
## Static, +Z-facing models for field pickups and rewards. The slot mesh in each character
## GLB is already in metric bind space; read its resource from the PackedScene,
## not from a running Archer or Skeleton3D. No clips, scripts or physics here.
const Catalog := preload("res://scripts/player_state.gd")
const Armor := preload("res://scripts/armor_data.gd")
const Sheet := preload("res://scripts/warband/armory_goods_sheet.gd")
const RANGER := "res://assets/characters/ironwood_ranger.glb"
const MAKESHIFT := "res://assets/characters/armor/ironwood_makeshift.glb"
const NAKED := "res://assets/characters/armor/ironwood_naked.glb"
const GOODS := "res://assets/props/armory_goods/armory_goods.glb"

# Reuse immutable local poses and resource pointers across pickup and reward nodes.
static var _sheets: Dictionary[String, Sheet] = {}

static func source_path(item: Dictionary) -> String:
	if item.category != "armor":
		return GOODS
	match Armor.SET_IDS[int(item["set"])]:
		"makeshift": return MAKESHIFT
		"naked": return RANGER if item.slot == "head" else NAKED
	return RANGER

static func bake_path(source: String) -> String:
	return GOODS.get_base_dir().path_join(source.get_file().get_basename() + "_display.res")

static func source_meshes(sheet: PackedScene) -> Dictionary:
	var state := sheet.get_state()
	var models := {}
	for i in state.get_node_count():
		if state.get_node_type(i) != &"MeshInstance3D":
			continue
		for p in state.get_node_property_count(i):
			if state.get_node_property_name(i, p) == &"mesh":
				models[String(state.get_node_name(i))] = state.get_node_property_value(i, p)
				break
	return models

# Rebind only material slots intentionally left empty by the baker. A source
# GLB's embedded PBR maps must not be serialized again in each display item.
static func _sheet(path: String) -> Sheet:
	if _sheets.has(path):
		return _sheets[path]
	var scene := load(path) as PackedScene
	var sheet := load(bake_path(path)) as Sheet
	if scene == null or sheet == null:
		push_error("Missing armory display sheet: " + path)
		return null
	var originals := source_meshes(scene)
	for parts: Array in sheet.items.values():
		for part: Dictionary in parts:
			if part.has("source"):
				part.mesh = originals[part.source]
			else:
				for s: int in part.get("paints", {}):
					var ref: Array = part.paints[s]
					var source: Mesh = originals[ref[0]]
					part.mesh.surface_set_material(s, source.surface_get_material(ref[1]))
	_sheets[path] = sheet
	return sheet

static func build(item_id: String) -> Node3D:
	var item: Dictionary = Catalog.ITEMS.get(item_id, {})
	if item.is_empty() or item.slot in ["main", "off"]:
		return null
	var sheet := _sheet(source_path(item))
	if sheet == null or not sheet.items.has(item_id):
		push_error("Missing baked armory piece: " + item_id)
		return null
	var root := Node3D.new()
	root.name = "Exhibit_" + item_id
	root.set_meta(&"item_id", item_id)
	for part: Dictionary in sheet.items[item_id]:
		var view := MeshInstance3D.new()
		view.name = part.name
		view.mesh = part.mesh
		view.transform = part.at
		view.material_override = part.get("override")
		root.add_child(view)
	return root

