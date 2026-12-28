extends RefCounted
## Seat loadouts arrive over the wire, so only real catalog ids that are legal
## for the requested hand may be applied. Both the arena and the open world use
## this one validator; a malformed kit leaves the existing presentation alone.

const ArmorData = preload("res://scripts/armor_data.gd")
const State = preload("res://scripts/player_state.gd")
const Rules = preload("res://scripts/equipment_rules.gd")
const Abilities = preload("res://scripts/ability_rules.gd")

# Peers run the same catalogue. The low two bytes identify the exact main and
# off items; the high byte is the selected main-hand starter (zero = default).
static var _ids := State.ITEMS.keys()
static var _codes := _hand_codes()

static func _hand_codes() -> Dictionary:
	var codes := {"": 0}
	assert(_ids.size() <= 255)
	for index in _ids.size():
		codes[_ids[index]] = index + 1
	return codes

static func pack_hands(main: String, off: String, starter: int) -> int:
	return int(_codes.get(main, 0)) | (int(_codes.get(off, 0)) << 8) | ((starter + 1) << 16)

static func restore_hands(rig, packed: int) -> void:
	var main := packed & 255
	var off := (packed >> 8) & 255
	if main > _ids.size() or off > _ids.size():
		return
	var main_id: String = _ids[main - 1] if main else ""
	var choices := {}
	var pick := Abilities.by_index((packed >> 16) - 1)
	if not pick.is_empty():
		choices[Abilities.starter_family_for_item(State.ITEMS.get(main_id, {}))] = pick.id
	# A pose snapshot replaces only the hands, not the run's wearable bonuses.
	apply(rig, {"main": main_id, "off": _ids[off - 1] if off else "", "starter_choices": choices}, true)

static func hand(value: Variant, slot: String) -> String:
	if typeof(value) != TYPE_STRING:
		return ""
	var id := str(value)
	var item: Dictionary = State.ITEMS.get(id,{})
	if item.is_empty() or not Rules.allowed(item,slot):
		return ""
	return id

## Validate the complete hand pair before touching the rig. Invalid wire data must
## not undress a valid character or switch a mesh independently of the main item.
static func apply(rig, loadout: Dictionary, hands_only := false) -> void:
	if rig == null or not loadout.has("main"):
		return
	var main_raw: Variant = loadout.main
	var off_raw: Variant = loadout.get("off", "")
	if not main_raw is String or not off_raw is String:
		return
	var main := hand(main_raw, "main")
	var off := hand(off_raw, "off")
	if main != main_raw or off != off_raw:
		return
	if not off.is_empty() and not Rules.off_allowed(State.ITEMS.get(main, {}), State.ITEMS[off]):
		return
	var pieces: Dictionary = rig.armor_pieces
	var armor: Variant = loadout.get("armor")
	if armor is int and armor >= 0 and armor <= ArmorData.PIECE_MASK:
		pieces = ArmorData.unpack(armor)
	var starter_mask := int(rig.starter_armor_mask) if hands_only else int(loadout.get("starter_armor_mask", 0))
	var kit := State.build_loadout(main, off, pieces, starter_mask)
	if hands_only:
		kit["gear_stats"] = rig.gear_stats # Never accept stat values from a wire kit.
	var choices: Variant = loadout.get("starter_choices")
	if choices is Dictionary:
		kit["starter_choices"] = choices
	rig.apply_loadout(kit)
