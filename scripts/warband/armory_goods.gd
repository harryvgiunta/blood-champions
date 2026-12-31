extends RefCounted
## Static, +Z-facing models for field pickups and rewards. The slot mesh in each character
## GLB is already in metric bind space; read its resource from the PackedScene,
## not from a running Archer or Skeleton3D. No clips, scripts or physics here.
const Catalog := preload("res://scripts/player_state.gd")
const Armor := preload("res://scripts/armor_data.gd")
const Sheet := preload("res://scripts/warband/armory_goods_sheet.gd")
const Metal := preload("res://scripts/roguelite/portal_seal.gd")
const RANGER := "res://assets/characters/ironwood_ranger.glb"
const MAKESHIFT := "res://assets/characters/armor/ironwood_makeshift.glb"
const NAKED := "res://assets/characters/armor/ironwood_naked.glb"
const BIOME_ARMOR := {
	"briarwood": "res://assets/characters/armor/ironwood_briarwood.glb",
	"hollow": "res://assets/characters/armor/ironwood_hollow.glb",
	"sanctuary": "res://assets/characters/armor/ironwood_sanctuary.glb",
	"causeway": "res://assets/characters/armor/ironwood_causeway.glb",
	"gorge": "res://assets/characters/armor/ironwood_gorge.glb",
}
const GOODS := "res://assets/props/armory_goods/armory_goods.glb"
const BADGES := "res://assets/props/gates/reward_badges.glb"
const JEWELRY := {
	"ring_blood": {"casting":"ring_of_defense", "stone":Color("e51536")},
	"neck_ember": {"casting":"coral_amulet", "stone":Color("ff781a")},
}

# Reuse immutable local poses and resource pointers across pickup and reward nodes.
static var _sheets: Dictionary[String, Sheet] = {}
static var _badges := {}

# The gear and upgrade galleries share one set of authored dies, not a live scene.
static func badge_mesh(id: String) -> Mesh:
	if _badges.is_empty():
		_badges = source_meshes(load(BADGES) as PackedScene)
	return _badges["Badge_" + id]

static func source_path(item: Dictionary) -> String:
	if item.category == "jewelry":
		return BADGES
	if item.category != "armor":
		return GOODS
	var set_name := String(Armor.SET_IDS[int(item["set"])])
	if BIOME_ARMOR.has(set_name):
		return String(BIOME_ARMOR[set_name])
	match set_name:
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
	var root := Node3D.new()
	root.name = "Exhibit_" + item_id
	root.set_meta(&"item_id", item_id)
	if item.category == "jewelry":
		# Already a centred, +Z-facing solid. Seat it directly without a tray.
		var design: Dictionary = JEWELRY[item_id]
		var jewel := MeshInstance3D.new()
		jewel.name = "Jewelry_" + item_id
		jewel.mesh = badge_mesh(design.casting)
		jewel.material_override = Metal.finish(jewel.mesh, design.stone)
		jewel.position.y = -jewel.mesh.get_aabb().position.y
		root.add_child(jewel)
		return root
	var sheet := _sheet(source_path(item))
	var sheet_key := str(item.get("icon_id", item_id))
	if sheet == null or not sheet.items.has(sheet_key):
		push_error("Missing baked armory piece: " + item_id)
		root.free()
		return null
	for part: Dictionary in sheet.items[sheet_key]:
		var view := MeshInstance3D.new()
		view.name = part.name
		view.mesh = part.mesh
		view.transform = part.at
		view.material_override = part.get("override")
		root.add_child(view)
	return root

