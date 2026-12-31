class_name RogueliteProps
extends RefCounted
## The interactive furniture of an island: reward chests, the shop and the biome
## portals.
##
## Props carry the payload the director rolled. Navigation and service names
## stay visible; a reward's detail is local to the player inspecting it.

const Geo = preload("res://scripts/geo.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const CardArt = preload("res://scripts/roguelite/card_art.gd")
const Specimen = preload("res://scripts/roguelite/reward_specimen.gd")
const ChestVisual = preload("res://scripts/roguelite/chest_visual.gd")
const GateVisual = preload("res://scripts/roguelite/gate_visual.gd")
## The plaque's name is set in the ledger's display face, like every other
## heading in the game.
const DISPLAY_FONT: FontFile = preload("res://assets/ui/fonts/PirataOne-Regular.ttf")

const META := "roguelite_prop"
const GEAR_STALL := "gear_stall"
const PEDDLER := "peddler"
const LECTERN := "lectern"
const RISK_SHRINE := "risk_shrine"

const INK := Color(0.96, 0.90, 0.74)
const MUTED := Color(0.74, 0.68, 0.56)

## Reward identity, not rarity or destination. Both lids and portals use these
## readable hues; the label still names the surface and the promised tier.
const REWARD_COLOURS := {
	Mods.CHEST_WEAPONS: Color(0.58, 0.73, 0.94),
	Mods.CHEST_DAMAGE: Color(1.0, 0.16, 0.08),
	Mods.CHEST_HEALTH: Color(0.18, 0.90, 0.26),
	Mods.CHEST_STAMINA: Color(0.10, 0.85, 0.72),
	Mods.CHEST_SPEED: Color(0.08, 0.55, 1.0),
	Mods.CHEST_LUCK: Color(0.73, 0.95, 0.12),
	Mods.CHEST_CRITICAL: Color(1.0, 0.16, 0.66),
	Mods.CHEST_ABILITY: Color(0.58, 0.24, 1.0),
	Mods.CHEST_ATTACK: Color(1.0, 0.43, 0.08),
	Mods.CHEST_KEY: Color(1.0, 0.82, 0.12),
	Mods.CHEST_GEAR: Color(0.72, 0.94, 1.0),
	Mods.PAYOUT_HOARD: Color(1.0, 0.61, 0.47),
	Mods.PAYOUT_ROLL: Color(0.88, 0.72, 0.96),
	Mods.PAYOUT_CARDS: Color(0.96, 0.93, 0.80),
}


static func tag_prop(node: Node3D, kind: String, payload: Dictionary) -> Node3D:
	node.set_meta(META, kind)
	node.set_meta("payload", payload)
	return node


static func prop_kind(node) -> String:
	if node == null or not is_instance_valid(node) or not (node is Node):
		return ""
	return str(node.get_meta(META, ""))


static func payload_of(node) -> Dictionary:
	if node == null or not is_instance_valid(node) or not (node is Node):
		return {}
	var raw: Variant = node.get_meta("payload", {})
	return raw if raw is Dictionary else {}


# --- chest -----------------------------------------------------------------

## A reward chest. `style` is the prop's own build: `"chest"` for the island's
## own, `"mini"` for a cache a Buried Cache or a kill pays for, and `"elite"` for
## the box a boss leaves.
##
## What the chest promises rides the payload (`surface`, `tier`); its model
## shares the gate's reward-category hue, while the detail names the rarity.
## A chest stood with an `offers` table opens a draft of three for the body
## it was stood for, exactly as it opens its lid.
##
## A co-op level stands one chest per player; focusing it shows its promise and
## owner's name together, without crowding the other boxes or the open draft.
const TREASURE_MOUND_SCENE := "res://assets/props/treasure_mound/ironwood_treasure_mound.glb"

static func chest(parent: Node3D, at: Vector3, style: String = "chest",
		payload: Dictionary = {}) -> Node3D:
	var root := Node3D.new()
	root.name = "TreasureMoundChest" if style == "treasure_mound" else "RewardChest"
	parent.add_child(root)
	# Props are handed a world point and stand on it: the island they hang from
	# has its own transform, so a local assignment would double it.
	root.global_position = at
	var tier := str(payload.get("tier", ""))
	var glow := Color(1.0, 0.84, 0.28) if style == "treasure_mound" else gate_glow(payload)
	var top := float(ChestVisual.TOPS.get(style, 0.91))
	var plate: float = {"mini": 1.15, "elite": 2.00, "treasure_mound": 2.45}.get(style, 1.70)
	var vault: Vector3 = ChestVisual.VAULT.get(style, ChestVisual.VAULT["chest"])
	if style == "treasure_mound":
		top = 2.15
		vault = Vector3(3.2, 2.15, 3.2)
		var loaded := false
		if ResourceLoader.exists(TREASURE_MOUND_SCENE):
			var packed := load(TREASURE_MOUND_SCENE) as PackedScene
			if packed != null:
				var mound := packed.instantiate() as Node3D
				mound.name = "Model"
				root.add_child(mound)
				loaded = true
		if not loaded:
			var fallback := ChestVisual.new()
			fallback.name = "Model"
			fallback.scale = Vector3.ONE * 1.45
			root.add_child(fallback)
			fallback.setup("elite", glow)
		var beacon := OmniLight3D.new()
		beacon.light_color = Color(1.0, 0.82, 0.34)
		beacon.light_energy = 3.2
		beacon.omni_range = 10.5
		beacon.position = Vector3(0.0, 1.65, 0.0)
		root.add_child(beacon)
	else:
		# The prop itself: an authored, Cycles-textured chest, one of three.
		var model: Node3D = ChestVisual.new()
		model.name = "Model"
		root.add_child(model)
		model.setup(style, glow)
	var text := str(payload.get("label", ""))
	if text.is_empty():
		text = "SUNKEN TREASURE HOARD" if style == "treasure_mound" else "REWARD CHEST"
		if style == "mini":
			text = "CACHE"
		elif style == "elite":
			text = "WARDEN'S HOARD"
	var detail := focus_detail(root, root, AABB(Vector3(-vault.x * 0.5, 0, -vault.z),
		Vector3(vault.x, top, vault.z * 2.0)).grow(0.09))
	detail.add_line(text, Vector3(0.0, top + 0.42, 0.0), glow, tier, plate)
	# Whose box it is, on its own plate above the promise. Only a chest stood for
	# a name wears one: the mini caches a kill drops belong to whoever reaches
	# them.
	var owner := str(payload.get("owner_name", ""))
	if not owner.is_empty():
		var ink: Variant = payload.get("owner_colour", INK)
		detail.add_line(owner.to_upper(), Vector3(0.0, top + 1.02, 0.0),
			ink if ink is Color else INK, "", 1.10)
	tag_prop(root, "chest", payload.merged({"style": style}, true))
	return root




# --- shop ------------------------------------------------------------------

## The keeper displays three upgrades or a full row of personal armour.
static func shop(parent: Node3D, at: Vector3, wares: Array, payload: Dictionary = {}) -> Node3D:
	var gear := payload.has("shop_serial")
	var root := Node3D.new()
	root.name = "GearStall" if gear else "ShopIsland"
	tag_prop(root, GEAR_STALL if gear else "shop", payload)
	parent.add_child(root)
	# Props are handed a world point and stand on it: the island they hang from
	# has its own transform, so a local assignment would double it.
	root.global_position = at
	var wood := Geo.material(Color(0.28, 0.20, 0.13), 0.0, 0.88)
	var cloth := Geo.material(Color("28557a") if gear else Color(0.24, 0.30, 0.28), 0.0, 0.94)
	Geo.box(root, Vector3(2.4, 0.14, 1.0), Vector3(0.0, 1.05, 0.0), wood)
	for side in [-1.0, 1.0]:
		Geo.cylinder(root, 0.10, 0.10, 1.05,
			Vector3(float(side) * 1.05, 0.52, 0.0), wood, 7)
	Geo.box(root, Vector3(2.6, 0.06, 1.2), Vector3(0.0, 2.1, 0.0), cloth)
	for side in [-1.0, 1.0]:
		Geo.cylinder(root, 0.08, 0.08, 2.1,
			Vector3(float(side) * 1.2, 1.05, -0.5), wood, 6)
	var samples := Node3D.new()
	samples.name = "Samples"
	root.add_child(samples)
	update_stock(root, wares)
	var compacts := false
	for ware: Dictionary in wares:
		if ware.get("compact", false):
			compacts = true
			break
	if gear:
		_plaque(root, "COMMON  ·  UNCOMMON", Vector3(0.0, 0.89, 0.52),
			REWARD_COLOURS[Mods.CHEST_GEAR], Mods.RARITY_UNCOMMON, 1.85)
	elif compacts:
		_plaque(root, "GREED COMPACTS", Vector3(0.0, 0.89, 0.52),
			_rarity_colour(Mods.RARITY_GREED), Mods.RARITY_GREED, 1.85)
	_plaque(root, str(payload.get("label", "THE SHOP ISLAND")).to_upper(),
		Vector3(0.0, 2.58, 0.0), REWARD_COLOURS[Mods.CHEST_GEAR] if gear else Color(0.86, 0.70, 0.35),
		Mods.RARITY_UNCOMMON if gear else Mods.RARITY_LEGENDARY, 2.00)
	return root




# --- portal ----------------------------------------------------------------

## The doorway mesh names its destination; the light names its actual reward.
static func portal(parent: Node3D, at: Vector3, biome_id: String,
		biome_name: String, payload: Dictionary = {}) -> Node3D:
	var root := Node3D.new()
	root.name = "Gate_%s" % biome_id
	parent.add_child(root)
	# Props are handed a world point and stand on it: the island they hang from
	# has its own transform, so a local assignment would double it.
	root.global_position = at
	# A chamber's gate turns to face the party's line; an island's payload says 0.
	root.rotation.y = float(payload.get("yaw", 0.0))
	# The small shopping portal is the same doorway at a smaller scale.
	var span := float(payload.get("scale", 1.0))
	if not is_equal_approx(span, 1.0):
		root.scale = Vector3.ONE * span
	# The door itself: coursed granite, black rock hung with bone, or a body
	# turned inside out, with the promise's sheet standing in its opening.
	var model: Node3D = GateVisual.new()
	model.name = "Model"
	root.add_child(model)
	var reward := _reward_id(payload)
	var glow := gate_glow(payload)
	var contract: Dictionary = payload.get("contract", {})
	var visual_biome := "caves" if bool(payload.get("loop_advance", false)) else biome_id
	var visual_kind := "boss" if bool(payload.get("loop_advance", false)) else str(payload.get("kind", contract.get("kind", "combat")))
	model.setup(visual_biome, glow, reward, visual_kind)
	# The plates hang clear above the lintel: a sign through a beam is a sign no
	# one reads.
	_plaque(root, biome_name, Vector3(0.0, 4.74, 0.0), glow,
		Mods.RARITY_EPIC, 2.10)
	var contract_label := str(payload.get("label", ""))
	if not contract_label.is_empty():
		# Give the challenge its own line instead of shrinking the whole price.
		contract_label = contract_label.replace("  ·  2X  ·  ", "\n2X  ·  ")
		_plaque(root, contract_label, Vector3(0.0, 4.10, 0.0),
			glow, Mods.RARITY_COMMON, 2.70)
	tag_prop(root, "portal", payload.merged({"biome": biome_id}, true))
	return root


## A gate contains a contract; a chest is already its payout payload.
static func _reward_id(payload: Dictionary) -> String:
	var contract: Dictionary = payload.get("contract", {})
	var chest: Dictionary = payload if payload.has("surface") or payload.has("payout") else contract.get("chest", {})
	var surface := str(chest.get("surface", ""))
	if not surface.is_empty(): return surface
	var payout := str(chest.get("payout", Mods.PAYOUT_ROLL))
	match payout:
		Mods.PAYOUT_SKILLS: return Mods.CHEST_ABILITY
		Mods.PAYOUT_KEYS: return Mods.CHEST_KEY
	return payout


const BIOME_CHOICE_COLOURS := {
	"wilderness": Color(0.36, 0.84, 0.44),
	"caves": Color(0.95, 0.34, 0.24),
	"sanctuary": Color(1.0, 0.48, 0.14),
	"drowned_causeway": Color(0.10, 0.82, 0.88),
	"pale_gorge": Color(0.55, 0.86, 1.0),
}


static func gate_glow(payload: Dictionary) -> Color:
	if bool(payload.get("victory", false)) or bool((payload.get("contract", {}) as Dictionary).get("victory", false)):
		return Color(1.0, 0.93, 0.56)
	if bool(payload.get("loop_advance", false)) or bool((payload.get("contract", {}) as Dictionary).get("loop_advance", false)):
		return Color(1.0, 0.22, 0.62)
	if bool(payload.get("blood_arena", false)) or bool((payload.get("contract", {}) as Dictionary).get("blood_arena", false)):
		return Color(1.0, 0.72, 0.16)
	if bool(payload.get("biome_choice", false)) or bool((payload.get("contract", {}) as Dictionary).get("biome_choice", false)):
		var choice_id := str(payload.get("biome", (payload.get("contract", {}) as Dictionary).get("biome", "")))
		if BIOME_CHOICE_COLOURS.has(choice_id):
			return BIOME_CHOICE_COLOURS[choice_id]
	if bool(payload.get("biome_detour", false)) or bool((payload.get("contract", {}) as Dictionary).get("biome_detour", false)):
		var detour_id := str(payload.get("biome", (payload.get("contract", {}) as Dictionary).get("biome", "")))
		if detour_id == "drowned_causeway":
			return Color(0.10, 0.82, 0.88)
		if detour_id == "pale_gorge":
			return Color(0.55, 0.86, 1.0)
	if bool(payload.get("risk", false)):
		return _rarity_colour(str(payload.get("tier", Mods.RARITY_COMMON)))
	return REWARD_COLOURS.get(_reward_id(payload), REWARD_COLOURS[Mods.PAYOUT_ROLL])


# --- helpers ---------------------------------------------------------------

## Hit volumes live with the models, never on the camera-facing lettering.
## Only the local soul's interaction selection may show a detail group.
class ItemDetail extends Node3D:
	var bounds: AABB
	var _lines: Array[Callable] = []

	func add_line(text: String, at: Vector3, ink: Color, tier: String, width: float) -> void:
		_lines.append(RogueliteProps._plaque.bind(self, text, at, ink, tier, width))

	func set_quote(text: String, tier: String) -> void:
		_lines.clear()
		for plaque in get_children():
			remove_child(plaque)
			plaque.queue_free()
		add_line(text, Vector3.UP * 0.46, RogueliteProps._rarity_colour(tier), tier, 2.2)
		if visible:
			reveal()

	func reveal() -> void:
		# A drop changes hands without allocating any sign at all unless this
		# viewport actually inspects it. Re-selecting does not re-build the text.
		for draw_line in _lines:
			draw_line.call()
		_lines.clear()
		show()


static func focus_detail(parent: Node3D, prop: Node3D, bounds: AABB) -> ItemDetail:
	var detail := ItemDetail.new()
	detail.name = "FocusDetail"
	detail.bounds = bounds
	detail.hide()
	parent.add_child(detail)
	if not prop.has_meta(&"item_details"):
		prop.set_meta(&"item_details", [])
	var details: Array = prop.get_meta(&"item_details")
	details.append(detail)
	return detail


static func update_stock(shop_root: Node3D, wares: Array) -> void:
	var samples := shop_root.get_node("Samples")
	var gear := prop_kind(shop_root) == GEAR_STALL
	var shown := 0
	for ware: Dictionary in wares:
		if not gear and shown == 3:
			break
		if ware.get("compact", false) or str(ware.get("kind", "")) in ["supply", "weapon"] or ware.has("piece") != gear:
			continue
		# The model and its glow can be reused across rolls. The inscription
		# belongs to the individual roll, even when its price hasn't changed.
		var id := str(ware.piece.item_id) if gear else str(ware.id)
		var tier := str(ware.rarity)
		var key := id + "_" + tier if gear else id
		var sample := samples.get_node_or_null(NodePath(key)) as Node3D
		if sample == null:
			sample = Node3D.new()
			sample.name = key
			samples.add_child(sample)
			var object := Specimen.build(id, "gear" if gear else "mod", tier)
			object.scale = Vector3.ONE * (0.42 if gear else 0.64)
			sample.add_child(object)
			var bounds: AABB = object.transform * object.get_meta("bounds")
			sample.position = Vector3(0.0, 1.12 - bounds.position.y if gear else 1.48, 0.06)
			focus_detail(sample, shop_root, bounds.grow(0.02 if gear else 0.07))
		if sample.get_meta("price", -1) != ware.price or (gear and sample.get_meta("offer", "") != ware.id):
			sample.set_meta("price", ware.price)
			if gear: sample.set_meta("offer", ware.id)
			var detail := sample.get_node("FocusDetail") as ItemDetail
			detail.set_quote("%s  ·  %s  ·  %d GOLD" % [ware.name, tier.capitalize(), ware.price], tier)
		sample.position.x = (shown - 2) * 0.46 if gear else (shown - 1) * 0.78
		sample.visible = not ware.get("sold", false)
		if sample.get_index() != shown:
			samples.move_child(sample, shown)
		shown += 1
	for index in range(shown, samples.get_child_count()):
		samples.get_child(index).hide()


## The plate a prop hangs its name on: the tier's rendered plaque standing as a
## camera billboard, with the words laid over it in the display face. `width` is
## the plate's width in metres; the type is scaled to fit inside it, so a long
## contract line and a two-word name both sit on their plate.
static func _plaque(parent: Node3D, text: String, at: Vector3, colour: Color,
		rarity: String = "", width: float = 2.2) -> Node3D:
	var root := Node3D.new()
	root.name = "Plaque"
	root.position = at
	parent.add_child(root)
	var plate := Sprite3D.new()
	plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	plate.texture = CardArt.plaque(rarity)
	plate.modulate = CardArt.paint_tint(rarity, true)
	plate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	plate.no_depth_test = true
	plate.render_priority = 2
	plate.pixel_size = width / 1024.0
	root.add_child(plate)
	var label := Label3D.new()
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	label.text = text
	label.font = DISPLAY_FONT
	label.font_size = 64
	# PirataOne advances about 0.46 em. The plate keeps two fifths of its width
	# clear as margin, so the name sits *on* a sign rather than filling it.
	var advance := 0.46 * 64.0
	var fitting := width * 0.60 / maxf(1.0, float(text.length()) * advance)
	label.pixel_size = clampf(fitting, 0.0008, 0.0024)
	if text.contains("\n"):
		var bounds := DISPLAY_FONT.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, 64)
		label.pixel_size = minf(width * 0.72 / bounds.x, width * 0.16 / bounds.y)
	label.modulate = colour.lightened(0.35)
	label.outline_modulate = Color(0.02, 0.02, 0.03, 0.62)
	label.outline_size = 8
	label.render_priority = 3
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	root.add_child(label)
	return root


static func _rarity_colour(rarity: String) -> Color:
	return Mods.RARITY_COLOUR.get(rarity, Color(0.86, 0.90, 0.82))


# --- entry camp props & risk shrine ----------------------------------------

## The wandering Peddler at the start of every floor: weapons, PoE gear & supplies.
static func peddler(parent: Node3D, at: Vector3, payload: Dictionary = {}) -> Node3D:
	var root := Node3D.new()
	root.name = "PeddlerStall"
	parent.add_child(root)
	root.global_position = at
	root.rotation.y = float(payload.get("yaw", 0.0))
	var wood := Geo.material(Color(0.26, 0.17, 0.10), 0.0, 0.88)
	var dark_wood := Geo.material(Color(0.17, 0.11, 0.07), 0.0, 0.90)
	var brass := Geo.material(Color(0.84, 0.66, 0.30), 0.78, 0.30)
	var iron := Geo.material(Color(0.24, 0.25, 0.28), 0.75, 0.42)
	var cloth := Geo.material(Color(0.58, 0.22, 0.11), 0.0, 0.92)
	var cream := Geo.material(Color(0.84, 0.76, 0.60), 0.0, 0.92)
	var steel := Geo.material(Color(0.72, 0.76, 0.82), 0.86, 0.28)
	# Counter slab, lower skirt, corner posts, and canopy rafters
	Geo.box(root, Vector3(2.9, 0.14, 1.18), Vector3(0.0, 1.00, 0.0), wood)
	Geo.box(root, Vector3(2.72, 0.84, 0.94), Vector3(0.0, 0.50, -0.02), dark_wood)
	Geo.box(root, Vector3(2.82, 0.08, 1.06), Vector3(0.0, 0.04, -0.02), iron)
	for side in [-1.0, 1.0]:
		Geo.cylinder(root, 0.075, 0.085, 2.38, Vector3(side * 1.32, 1.19, -0.50), wood, 8)
		Geo.cylinder(root, 0.06, 0.07, 2.18, Vector3(side * 1.32, 1.09, 0.50), wood, 8)
		# Brass post finials
		Geo.sphere(root, 0.08, Vector3(side * 1.32, 2.40, -0.50), brass)
	# Striped pitched awning canopy + valance trim
	var awning := Node3D.new()
	awning.position = Vector3(0.0, 2.26, 0.02)
	awning.rotation.x = 0.16
	root.add_child(awning)
	for s in 5:
		var sx := -1.2 + float(s) * 0.60
		Geo.box(awning, Vector3(0.58, 0.07, 1.48), Vector3(sx, 0.0, 0.0), cloth if (s % 2 == 0) else cream)
	Geo.box(awning, Vector3(3.04, 0.14, 0.06), Vector3(0.0, -0.07, 0.72), cloth)
	Geo.box(awning, Vector3(3.06, 0.04, 0.07), Vector3(0.0, -0.14, 0.72), brass)
	# Counter goods: stacked coin tray, corked glass potion flasks, resting blade & crate beside counter
	Geo.cylinder(root, 0.17, 0.19, 0.05, Vector3(-0.88, 1.10, 0.10), brass, 12)
	for c in 3:
		Geo.cylinder(root, 0.045, 0.045, 0.04, Vector3(-0.92 + float(c) * 0.05, 1.14, 0.08 + float(c % 2) * 0.04), brass, 8)
	# Red healing potion flask with neck and cork
	Geo.sphere(root, 0.10, Vector3(0.84, 1.17, 0.10), Geo.material(Color(0.84, 0.16, 0.22), 0.12, 0.22))
	Geo.cylinder(root, 0.04, 0.035, 0.11, Vector3(0.84, 1.29, 0.10), Geo.material(Color(0.82, 0.86, 0.90), 0.1, 0.18), 8)
	Geo.cylinder(root, 0.035, 0.03, 0.05, Vector3(0.84, 1.36, 0.10), wood, 8)
	# Rested longsword on display stand
	Geo.box(root, Vector3(0.05, 0.03, 1.02), Vector3(0.0, 1.11, 0.06), steel)
	Geo.box(root, Vector3(0.28, 0.05, 0.05), Vector3(0.0, 1.11, -0.22), brass)
	Geo.box(root, Vector3(0.04, 0.04, 0.22), Vector3(0.0, 1.11, -0.35), dark_wood)
	Geo.box(root, Vector3(0.62, 0.56, 0.56), Vector3(-1.72, 0.28, -0.10), wood)
	Geo.box(root, Vector3(0.66, 0.05, 0.60), Vector3(-1.72, 0.54, -0.10), iron)
	# Hanging wrought-iron lantern
	Geo.cylinder(root, 0.015, 0.015, 0.24, Vector3(1.12, 2.02, 0.52), iron, 6)
	Geo.box(root, Vector3(0.16, 0.04, 0.16), Vector3(1.12, 1.90, 0.52), iron)
	Geo.box(root, Vector3(0.12, 0.18, 0.12), Vector3(1.12, 1.79, 0.52), _emissive(Color(1.0, 0.78, 0.36), 2.6))
	Geo.box(root, Vector3(0.16, 0.04, 0.16), Vector3(1.12, 1.68, 0.52), iron)
	var lantern := OmniLight3D.new()
	lantern.light_color = Color(1.0, 0.78, 0.42)
	lantern.light_energy = 1.8
	lantern.omni_range = 6.5
	lantern.position = Vector3(1.12, 1.79, 0.52)
	root.add_child(lantern)
	_plaque(root, "WEAPONS  ·  GEAR  ·  SUPPLIES", Vector3(0.0, 2.64, 0.0), Color(0.98, 0.84, 0.56), Mods.RARITY_COMMON, 1.85)
	_plaque(root, "PEDDLER", Vector3(0.0, 2.98, 0.0), Color(1.0, 0.78, 0.34), Mods.RARITY_LEGENDARY, 1.45)
	tag_prop(root, PEDDLER, payload.merged({"label": "Peddler"}, true))
	return root


## The arcane Lectern at the start of every floor: unlock & level tiered skills/passives with gold.
static func lectern(parent: Node3D, at: Vector3, payload: Dictionary = {}) -> Node3D:
	var root := Node3D.new()
	root.name = "ArcaneLectern"
	parent.add_child(root)
	root.global_position = at
	root.rotation.y = float(payload.get("yaw", 0.0))
	var stone := Geo.material(Color(0.20, 0.21, 0.27), 0.18, 0.80)
	var dark_stone := Geo.material(Color(0.13, 0.14, 0.19), 0.22, 0.74)
	var gilt := Geo.material(Color(0.86, 0.70, 0.34), 0.82, 0.28)
	var leather := Geo.material(Color(0.28, 0.14, 0.34), 0.0, 0.82)
	var page_glow := _emissive(Color(0.56, 0.74, 1.0), 2.2)
	# Tiered octagonal stone plinth & ribbed column with gilt collar
	Geo.cylinder(root, 0.62, 0.72, 0.14, Vector3(0.0, 0.07, 0.0), dark_stone, 8)
	Geo.cylinder(root, 0.46, 0.56, 0.16, Vector3(0.0, 0.22, 0.0), stone, 8)
	Geo.cylinder(root, 0.22, 0.30, 0.86, Vector3(0.0, 0.73, 0.0), stone, 8)
	for i in 4:
		var ang := i * PI * 0.5
		Geo.box(root, Vector3(0.05, 0.78, 0.09), Vector3(cos(ang) * 0.26, 0.72, sin(ang) * 0.26), gilt)
	Geo.cylinder(root, 0.38, 0.28, 0.10, Vector3(0.0, 1.20, 0.0), gilt, 8)
	# Sloped reading desk holding an open illuminated grimoire + flanking wax candles
	var desk := Node3D.new()
	desk.position = Vector3(0.0, 1.32, 0.02)
	desk.rotation.x = -0.44
	root.add_child(desk)
	Geo.box(desk, Vector3(1.04, 0.06, 0.68), Vector3.ZERO, dark_stone)
	Geo.box(desk, Vector3(1.08, 0.03, 0.05), Vector3(0.0, 0.035, 0.33), gilt)
	Geo.box(desk, Vector3(0.84, 0.07, 0.52), Vector3(0.0, 0.055, 0.0), leather)
	Geo.cylinder(desk, 0.035, 0.035, 0.54, Vector3(0.0, 0.08, 0.0), gilt, 8).rotation.x = PI * 0.5
	var left_page := Geo.box(desk, Vector3(0.35, 0.035, 0.44), Vector3(-0.19, 0.095, 0.0), page_glow)
	left_page.rotation.z = -0.10
	var right_page := Geo.box(desk, Vector3(0.35, 0.035, 0.44), Vector3(0.19, 0.095, 0.0), page_glow)
	right_page.rotation.z = 0.10
	for side in [-1.0, 1.0]:
		Geo.cylinder(root, 0.04, 0.04, 0.26, Vector3(side * 0.46, 1.28, -0.18), Geo.material(Color(0.92, 0.88, 0.78), 0.0, 0.75), 8)
		Geo.sphere(root, 0.035, Vector3(side * 0.46, 1.44, -0.18), _emissive(Color(1.0, 0.82, 0.42), 2.8))
	var light := OmniLight3D.new()
	light.light_color = Color(0.56, 0.72, 1.0)
	light.light_energy = 2.0
	light.omni_range = 6.5
	light.position = Vector3(0.0, 1.88, 0.20)
	root.add_child(light)
	_plaque(root, "VIEW & SPEND SP  [T]", Vector3(0.0, 2.24, 0.0), Color(0.74, 0.86, 1.0), Mods.RARITY_COMMON, 1.75)
	_plaque(root, "SKILL TREE", Vector3(0.0, 2.58, 0.0), Color(0.78, 0.62, 1.0), Mods.RARITY_EPIC, 1.48)
	tag_prop(root, LECTERN, payload.merged({"label": "Skill Tree"}, true))
	return root


## Post-clear portal Risk Shrine: empowers the NEXT level to 2x/3x/4x/5x
## of its entire roster (monsters, elites & bosses) for a Common, Uncommon,
## Rare, or Legendary Risk Shrine Chest on clear.
static func risk_shrine(parent: Node3D, at: Vector3, payload: Dictionary = {}) -> Node3D:
	var root := Node3D.new()
	root.name = "RiskShrine"
	parent.add_child(root)
	root.global_position = at
	var mult := clampi(int(payload.get("mult", 2)), 2, 5)
	var tier := str(payload.get("tier", Mods.RARITY_COMMON))
	var tier_col := _rarity_colour(tier)
	var obsidian := Geo.material(Color(0.11, 0.09, 0.13), 0.28, 0.52)
	var brass := Geo.material(Color(0.74, 0.30, 0.22), 0.74, 0.32)
	var gem_col := Color(0.95, 0.10, 0.12).lerp(tier_col, 0.58)
	var crystal_mat := _emissive(gem_col, 2.8)
	# Tiered hex plinth, fluted pillar, iron brazier bowl & curved obsidian claws
	Geo.cylinder(root, 0.88, 0.98, 0.16, Vector3(0.0, 0.08, 0.0), obsidian, 6)
	Geo.cylinder(root, 0.64, 0.74, 0.14, Vector3(0.0, 0.23, 0.0), brass, 6)
	Geo.cylinder(root, 0.30, 0.44, 0.92, Vector3(0.0, 0.76, 0.0), obsidian, 6)
	Geo.cylinder(root, 0.54, 0.36, 0.16, Vector3(0.0, 1.28, 0.0), brass, 6)
	for i in 4:
		var ang := i * PI * 0.5 + PI * 0.25
		var horn := Geo.box(root, Vector3(0.08, 0.68, 0.08), Vector3(cos(ang) * 0.44, 1.56, sin(ang) * 0.44), obsidian)
		horn.rotation.z = -cos(ang) * 0.26
		horn.rotation.x = sin(ang) * 0.26
		Geo.box(root, Vector3(0.04, 0.18, 0.04), Vector3(cos(ang) * 0.50, 1.82, sin(ang) * 0.50), brass)
	# Faceted octahedron crystal tinted by promised chest rarity + dark brass halo ring
	var gem_mesh := SphereMesh.new()
	gem_mesh.radius = 0.22
	gem_mesh.height = 0.66
	gem_mesh.radial_segments = 4
	gem_mesh.rings = 1
	var gem := Geo.mesh_node(root, gem_mesh, crystal_mat, Vector3(0.0, 1.94, 0.0))
	gem.name = "SigilGem"
	gem.rotation.y = PI * 0.25
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.36
	ring_mesh.outer_radius = 0.41
	var ring := Geo.mesh_node(root, ring_mesh, brass, Vector3(0.0, 1.94, 0.0))
	ring.name = "SigilRing"
	ring.rotation.x = PI * 0.38
	var light := OmniLight3D.new()
	light.name = "ShrineLight"
	light.light_color = gem_col.lightened(0.12)
	light.light_energy = 2.6
	light.omni_range = 8.5
	light.position = Vector3(0.0, 2.05, 0.0)
	root.add_child(light)
	var sub_text := "%d× NEXT LEVEL\n%s CHEST" % [mult, tier.to_upper()]
	var sub_plaque := _plaque(root, sub_text, Vector3(0.0, 2.66, 0.0), tier_col, tier, 2.35)
	sub_plaque.name = "ShrineSubPlaque"
	var title_plaque := _plaque(root, "%d× RISK SHRINE" % mult, Vector3(0.0, 3.12, 0.0), Color(1.0, 0.28, 0.22), Mods.RARITY_GREED, 1.90)
	title_plaque.name = "ShrineTitlePlaque"
	tag_prop(root, RISK_SHRINE, payload.merged({"label": "%d× Risk Shrine" % mult, "mult": mult, "tier": tier}, true))
	return root


static func _emissive(color: Color, energy: float) -> StandardMaterial3D:
	var mat := Geo.material(color, 0.0, 0.25)
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = energy
	return mat


static func set_shrine_spent(node: Node3D, mult: int = 0, tier: String = "") -> void:
	if node == null or not is_instance_valid(node):
		return
	var p := payload_of(node)
	var m := mult if mult >= 2 else clampi(int(p.get("mult", 2)), 2, 5)
	var t := tier if not tier.is_empty() else str(p.get("tier", Mods.RARITY_COMMON))
	var col := _rarity_colour(t)
	var light := node.get_node_or_null("ShrineLight") as OmniLight3D
	if light != null:
		light.light_energy = 0.75
		light.light_color = col.darkened(0.25)
	var gem := node.get_node_or_null("SigilGem") as MeshInstance3D
	if gem != null:
		gem.material_override = _emissive(col.darkened(0.35), 0.9)
	var sub := node.get_node_or_null("ShrineSubPlaque")
	if sub != null:
		for child in sub.get_children():
			if child is Label3D:
				(child as Label3D).text = "PORTAL EMPOWERED\n%d× NEXT LEVEL" % m
				(child as Label3D).modulate = col.lightened(0.25)
	var title := node.get_node_or_null("ShrineTitlePlaque")
	if title != null:
		for child in title.get_children():
			if child is Label3D:
				(child as Label3D).modulate = Color(0.76, 0.54, 0.50)
