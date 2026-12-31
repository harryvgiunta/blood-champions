class_name RogueliteCardArt
extends RefCounted
## The reward card's rendered art: rarity frames and the plate a
## world prop hangs its name on.
##
## `assets/ui/cards/cards.json` is the manifest `tools/build_reward_cards.py`
## writes; this reads it once, loads each texture once and hands the HUD a
## `Texture2D`. The two middle grades tint an existing painted plate until the
## manifest supplies their own; unknown or absent tiers still wear neutral.
##
## Nothing here decides what a card *says*: the catalogue owns the words, this
## owns only the pictures.

const DIR := "res://assets/ui/cards/"
const MANIFEST := DIR + "cards.json"
const FALLBACK_RARITY := "neutral"
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const GearStats = preload("res://scripts/roguelite/gear_stats.gd")
const PAINT_BASE := {
	"uncommon": "common",
	"normal": "common",
	"magic": "common",
	"rare": "legendary",
	"unique": "legendary",
}
const POE_COLOURS := {
	"normal": GearStats.NORMAL_COLOR,
	"magic": GearStats.MAGIC_COLOR,
	"rare": GearStats.RARE_COLOR,
	"unique": GearStats.UNIQUE_COLOR,
}

static var _frames: Dictionary = {}
static var _plaques: Dictionary = {}
static var _textures: Dictionary = {} # filename -> loaded texture
static var _margin := 48
static var _loaded := false


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	if not FileAccess.file_exists(MANIFEST):
		push_warning("card art manifest missing: %s" % MANIFEST)
		return
	var file := FileAccess.open(MANIFEST, FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not (parsed is Dictionary):
		return
	var data: Dictionary = parsed
	_margin = int(data.get("frame_margin", _margin))
	_frames = data.get("frames", {})
	_plaques = data.get("plaques", {})


static func _texture(row: Dictionary) -> Texture2D:
	var file := str(row.get("file", ""))
	if file.is_empty():
		return null
	if not _textures.has(file):
		var path := DIR + file
		_textures[file] = load(path) as Texture2D if ResourceLoader.exists(path) else null
	return _textures[file]


## The card's plate. `lit` is the state under the pointer; a rarity with no lit
## render reuses its idle one, and an unknown rarity falls to `neutral`.
static func frame(rarity: String, lit: bool) -> Texture2D:
	_load()
	var row: Dictionary = _frames.get(_paint_key(rarity, _frames), {})
	var texture := _texture(row.get("lit", {})) if lit else null
	if texture == null:
		texture = _texture(row.get("idle", {}))
	if texture == null:
		var neutral: Dictionary = _frames.get(FALLBACK_RARITY, {})
		texture = _texture(neutral.get("lit" if lit else "idle", neutral.get("idle", {})))
	return texture


## The 9-slice border, in texture pixels and in drawn pixels alike.
static func margin() -> int:
	_load()
	return _margin


## The plate a prop's name stands on, as a world billboard.
static func plaque(rarity: String) -> Texture2D:
	_load()
	var texture := _texture(_plaques.get(_paint_key(rarity, _plaques), {}))
	return texture if texture != null else _texture(_plaques.get(FALLBACK_RARITY, {}))

static func _paint_key(rarity: String, painted: Dictionary) -> String:
	if painted.has(rarity):
		return rarity
	var base := str(PAINT_BASE.get(rarity, FALLBACK_RARITY))
	return base if painted.has(base) else FALLBACK_RARITY


## Multiply the artwork only when borrowing a painted base. A directly
## rendered grade (including a future exact frame or plaque) needs no tint.
static func paint_tint(rarity: String, world_plaque: bool = false) -> Color:
	_load()
	var painted := _plaques if world_plaque else _frames
	if POE_COLOURS.has(rarity) and not painted.has(rarity):
		return POE_COLOURS[rarity]
	if PAINT_BASE.has(rarity) and not painted.has(rarity):
		return Mods.RARITY_COLOUR.get(rarity, Color.WHITE)
	return Color.WHITE


static func title_colour(rarity: String, fallback: Color) -> Color:
	if POE_COLOURS.has(rarity):
		return POE_COLOURS[rarity]
	return Mods.RARITY_COLOUR.get(rarity, fallback)


## The rarity a promise is drawn in. A chest with no tier (a cache, a hoard) has
## no rarity, and the plate still has to exist.
static func rarity_key(rarity: String) -> String:
	_load()
	return rarity if _frames.has(rarity) or PAINT_BASE.has(rarity) else FALLBACK_RARITY
