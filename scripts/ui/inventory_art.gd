class_name InventoryArt
extends RefCounted
## A portrait and its casting share a catalog id, never a generic family motif.
const Items = preload("res://scripts/player_state.gd")
const ATLAS = preload("res://assets/ui/inventory/motifs.png")
const EQUIPMENT = preload("res://assets/ui/inventory/equipment.png")
const ART_DIR := "res://assets/ui/inventory/"

static var _regions: Dictionary = {}
static var _equipment_regions: Dictionary = {}
static var _items: Dictionary[String, Texture2D] = {}
static var _icons: Dictionary[String, Texture2D] = {}


static func mod_icon(id: String) -> Texture2D:
	if _icons.has(id):
		return _icons[id]
	if _regions.is_empty():
		_regions = _layout("motifs")
	if _regions.has(id):
		_icons[id] = _slice(ATLAS, _regions[id])
	else:
		return null
	return _icons[id]


## Equipped, carried and corpse items use the same catalog portraits.
static func item_icon(id: String) -> Texture2D:
	if not Items.ITEMS.has(id):
		return null
	if _items.has(id):
		return _items[id]
	var icon_key := str((Items.ITEMS[id] as Dictionary).get("icon_id", id))
	var path := "res://assets/ui/items/%s.png" % icon_key
	var texture: Texture2D
	if ResourceLoader.exists(path):
		texture = load(path) as Texture2D
	else:
		if _equipment_regions.is_empty():
			_equipment_regions = _layout("equipment")
		if _equipment_regions.has(icon_key):
			texture = _slice(EQUIPMENT, _equipment_regions[icon_key])
		elif _equipment_regions.has("bow_short"):
			texture = _slice(EQUIPMENT, _equipment_regions["bow_short"])
	_items[id] = texture
	return texture


static func _layout(sheet: String) -> Dictionary:
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ART_DIR + sheet + ".json"))
	return manifest.regions


static func _slice(atlas: Texture2D, rect: Array) -> AtlasTexture:
	var slice := AtlasTexture.new()
	slice.atlas = atlas
	slice.region = Rect2(rect[0], rect[1], rect[2], rect[3])
	slice.filter_clip = true
	return slice
