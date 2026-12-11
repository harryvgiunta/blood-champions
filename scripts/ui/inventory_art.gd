class_name InventoryArt
extends RefCounted
## A mod's subject is shared with its 3D reward specimen. Each motif is one
## immutable region, however many ranks, rows or players use it.
const Subject = preload("res://scripts/ui/reward_subject.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const Items = preload("res://scripts/player_state.gd")
const ATLAS = preload("res://assets/ui/inventory/motifs.png")
const EQUIPMENT = preload("res://assets/ui/inventory/equipment.png")
const ART_DIR := "res://assets/ui/inventory/"

static var _regions: Dictionary = {}
static var _equipment_regions: Dictionary = {}
static var _items: Dictionary[String, Texture2D] = {}
static var _icons: Dictionary[String, Texture2D] = {}


static func mod_icon(id: String) -> Texture2D:
	var row := Mods.get_mod(id)
	if row.is_empty():
		return null
	var subject := Subject.mod_form(id)
	if id == "hollow_crown":
		subject = "crown"
	elif id in ["storm_shot", "storm_claws", "chain_lightning", "conducting_bodies"]:
		subject = "storm"
	elif subject == "pendant" and row.family == Mods.FAMILY_PERK and id != "lucky_charm":
		# A generic charm on a body-wide perk can show what its bonus acts on.
		var surfaces := Mods.chest_surfaces_of(id)
		if surfaces.has(Mods.CHEST_LUCK): subject = "coin"
		elif surfaces.has(Mods.CHEST_HEALTH): subject = "healing_potion"
		elif surfaces.has(Mods.CHEST_CRITICAL): subject = "knife_fan"
		elif surfaces.has(Mods.CHEST_DAMAGE): subject = "warhammer"
		elif surfaces.has(Mods.CHEST_STAMINA): subject = "wind_font"
	if _icons.has(subject):
		return _icons[subject]
	if _regions.is_empty():
		_regions = _layout("motifs")
	if not _regions.has(subject):
		return item_icon(subject)
	var texture := _slice(ATLAS, _regions[subject])
	_icons[subject] = texture
	return texture


## Equipped, carried and corpse items use the same catalog portraits.
static func item_icon(id: String) -> Texture2D:
	if not Items.ITEMS.has(id):
		return null
	if _items.has(id):
		return _items[id]
	var path := "res://assets/ui/items/%s.png" % id
	var texture: Texture2D
	if ResourceLoader.exists(path):
		texture = load(path) as Texture2D
	else:
		if _equipment_regions.is_empty():
			_equipment_regions = _layout("equipment")
		texture = _slice(EQUIPMENT, _equipment_regions[id])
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
