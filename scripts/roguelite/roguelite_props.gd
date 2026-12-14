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
static func chest(parent: Node3D, at: Vector3, style: String = "chest",
		payload: Dictionary = {}) -> Node3D:
	var root := Node3D.new()
	root.name = "RewardChest"
	parent.add_child(root)
	# Props are handed a world point and stand on it: the island they hang from
	# has its own transform, so a local assignment would double it.
	root.global_position = at
	var tier := str(payload.get("tier", ""))
	var glow := gate_glow(payload)
	# The prop itself: an authored, Cycles-textured chest, one of three.
	var model: Node3D = ChestVisual.new()
	model.name = "Model"
	root.add_child(model)
	model.setup(style, glow)
	var text := str(payload.get("label", ""))
	if text.is_empty():
		text = "REWARD CHEST"
		if style == "mini":
			text = "CACHE"
		elif style == "elite":
			text = "WARDEN'S HOARD"
	var top := float(ChestVisual.TOPS.get(style, 0.91))
	# The plate is a little wider than the box it names, not wider than the
	# player: a sign that eats the screen is not a sign.
	var plate: float = {"mini": 1.15, "elite": 2.00}.get(style, 1.70)
	var vault: Vector3 = ChestVisual.VAULT.get(style, ChestVisual.VAULT["chest"])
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
	# The door itself: coursed granite, black rock hung with bone, or a body
	# turned inside out, with the promise's sheet standing in its opening.
	var model: Node3D = GateVisual.new()
	model.name = "Model"
	root.add_child(model)
	var reward := _reward_id(payload)
	var glow: Color = REWARD_COLOURS.get(reward, REWARD_COLOURS[Mods.PAYOUT_ROLL])
	var contract: Dictionary = payload.get("contract", {})
	model.setup(biome_id, glow, reward, str(payload.get("kind", contract.get("kind", "combat"))))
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


static func gate_glow(payload: Dictionary) -> Color:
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
		if ware.get("compact", false) or ware.has("piece") != gear:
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
