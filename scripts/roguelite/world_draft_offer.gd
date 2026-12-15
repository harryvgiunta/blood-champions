extends Node3D
## One solid reward and its removable inscription. All text lives under Detail;
## a switch hides the whole inscription, not just the take prompt.
const Specimens = preload("res://scripts/roguelite/reward_specimen.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const Skills = preload("res://scripts/ability_rules.gd")
const AbilityCopy = preload("res://scripts/ui/ability_copy.gd")
const Ledger = preload("res://scripts/ui/ledger_theme.gd")
const Art = preload("res://scripts/roguelite/card_art.gd")
const ArmorLoot = preload("res://scripts/roguelite/armor_loot.gd")
const Equipment = preload("res://scripts/equipment_rules.gd")
const Catalog = preload("res://scripts/player_state.gd")
const PLATE_SIZE := Vector2(5.32, 1.32)
const DETAIL_WIDTH := 4.65
const BODY_EM := 0.166
const LINE_HEIGHT := BODY_EM * 1.22
const PLATE_TOP := 0.27

# A soft halo separates small, bright objects from sky and foliage even on the
# Compatibility renderer (no bloom). It sits behind the solid and is never picked.
static var _halos: Dictionary[Color, QuadMesh] = {}
static var _falloff: GradientTexture2D

var offer_id: String
var rank := 1
var staff_starter := false
var focus := 0.0
var detail := Node3D.new()
var _inscription := Node3D.new()
var _plate_height: float
var focus_ring := MeshInstance3D.new()
var pick_box: AABB


func build(id: String, kind: String, chest_tier: String, index: int, count: int, next_rank: int = 1, is_staff_starter: bool = false, piece: Dictionary = {}) -> void:
	offer_id = id
	rank = next_rank
	staff_starter = is_staff_starter
	var skill := kind == "skill"
	var gear := kind == "gear"
	var row: Dictionary = Catalog.ITEMS[str(piece.item_id)] if gear else (Skills.by_id(id) if skill else Mods.get_mod(id))
	var tier := chest_tier if skill or gear else Mods.rarity_of(id)
	var colour: Color = Mods.RARITY_COLOUR.get(tier, Ledger.BONE)
	var words: String
	var status := ""
	var tint := Color.WHITE
	if skill:
		var copy := AbilityCopy.new(row, rank, staff_starter)
		words = copy.compact()
		status = _wrap(copy.status, BODY_EM)
		tint = copy.tint
	elif gear:
		words = ArmorLoot.offer_description(piece)
	elif row.get("manual_offer", false):
		words = "Gain: %s\nCost: %s" % [row.benefit, row.cost]
	else:
		words = Mods.description_of(id)
	var lines := _wrap(words, BODY_EM)
	var text_lines := lines.count("\n") + 1
	var status_lines := 0 if status.is_empty() else status.count("\n") + 1
	var below := -0.38 - text_lines * LINE_HEIGHT
	var prompt_y := minf(-0.79, below - status_lines * LINE_HEIGHT - 0.14)
	_plate_height = maxf(PLATE_SIZE.y, 0.50 - prompt_y)
	var sample := Specimens.build(str(piece.item_id) if gear else id, kind, tier)
	add_child(sample)
	# A small margin around the measured solid keeps even a single shaft a
	# practical target without letting the gap between offers select either.
	var solid: AABB = sample.get_meta("bounds")
	var margin := Vector3(0.095, 0.095, 0)
	pick_box = AABB(solid.position - margin, solid.size + 2.0 * margin)
	var halo := MeshInstance3D.new()
	halo.mesh = _halo(colour)
	halo.position.z = solid.position.z - 0.025
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(halo)
	var ring := TorusMesh.new()
	ring.inner_radius = 0.27
	ring.outer_radius = 0.305
	ring.rings = 36
	ring.ring_segments = 6
	var enamel := StandardMaterial3D.new()
	enamel.albedo_color = colour
	enamel.emission_enabled = true
	enamel.emission = colour
	enamel.emission_energy_multiplier = 1.7
	focus_ring.mesh = ring
	focus_ring.material_override = enamel
	focus_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	focus_ring.position.y = pick_box.position.y + 0.04
	focus_ring.rotation.x = 0.25
	focus_ring.hide()
	add_child(focus_ring)
	detail.name = "Detail"
	detail.hide()
	add_child(detail)
	detail.add_child(_inscription)
	# A secondary, depth-tested plate in the reading space below the hand;
	# it has no hit target and never substitutes for the reward's silhouette.
	var plate := Sprite3D.new()
	plate.texture = Art.plaque(tier)
	plate.modulate = Art.paint_tint(tier, true)
	plate.pixel_size = 1.0
	plate.scale = Vector3(PLATE_SIZE.x / plate.texture.get_width(), _plate_height / plate.texture.get_height(), 1.0)
	plate.position = Vector3(0, PLATE_TOP - _plate_height * 0.5, -0.035)
	plate.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	plate.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Close to a box the opener's own body stands in this reading space, and a
	# third-person shoulder covers the middle of it. The inscription is read, not
	# hidden: it ignores depth and draws over the island, exactly as the props'
	# own plaques (`roguelite_props._plaque`) do.
	plate.no_depth_test = true
	plate.render_priority = 2
	_inscription.add_child(plate)
	_stamp(str(piece.name) if gear else str(row.get("name", id)), Ledger.FONT_DISPLAY, 0.27, 0.0, Ledger.BONE)
	var family := Equipment.slot_label(str(piece.slot)) if gear else (Skills.family_label(row) if skill else Mods.family_label_of(id))
	var grade: String
	if skill:
		grade = "%s %d/%d" % ["NEW" if rank == 1 else "LEVEL UP", rank, Skills.MAX_PROC_LEVEL]
	elif gear:
		grade = "LV %d" % int(piece.level)
	elif id == "level_up_skill":
		grade = "F/G LV %d/%d" % [rank + 1, Mods.max_stacks(id) + 1]
	else:
		grade = "RANK %d/%d" % [rank, Mods.max_stacks(id)]
	_stamp("%s  /  %s  ·  %s  ·  %d OF %d" % [tier.to_upper(), family, grade, index + 1, count], Ledger.FONT_BODY, 0.148, -0.24, colour)
	_stamp(lines, Ledger.FONT_BODY, BODY_EM, below + text_lines * LINE_HEIGHT * 0.5, Ledger.BONE, text_lines)
	if status_lines > 0:
		_stamp(status, Ledger.FONT_BODY, BODY_EM, below - status_lines * LINE_HEIGHT * 0.5, tint, status_lines)
	_stamp("R / LMB / A  TAKE     ·     ESC / B  BACK", Ledger.FONT_BODY, 0.13, prompt_y, colour)


func _ready() -> void:
	set_process(detail.is_visible_in_tree())
	detail.visibility_changed.connect(func(): set_process(detail.is_visible_in_tree()))


# The hand owns the camera-facing Detail transform. Keep its inscription inside
# the viewport when aiming at an outer specimen, without moving any pick box.
func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or camera.is_position_behind(detail.global_position): return
	var top := camera.unproject_position(detail.to_global(Vector3(-PLATE_SIZE.x * 0.5, PLATE_TOP, 0)))
	var end := camera.unproject_position(detail.to_global(Vector3(PLATE_SIZE.x * 0.5, PLATE_TOP - _plate_height, 0)))
	var pixels := end - top
	var area := get_viewport().get_visible_rect().grow(-10.0)
	var fit := minf(1.0, minf(area.size.x / pixels.x, area.size.y * 0.48 / pixels.y))
	var desired := top + Vector2(pixels.x * (1.0 - fit) * 0.5, 0.0)
	var shift := (desired.clamp(area.position, area.end - pixels * fit) - desired) * (PLATE_SIZE.x / pixels.x)
	_inscription.scale = Vector3.ONE * fit
	_inscription.position = Vector3(shift.x, PLATE_TOP * (1.0 - fit) - shift.y, 0)


static func _halo(colour: Color) -> QuadMesh:
	if not _halos.has(colour):
		if _falloff == null:
			var gradient := Gradient.new()
			gradient.offsets = PackedFloat32Array([0.0, 0.44, 1.0])
			gradient.colors = PackedColorArray([Color(1, 1, 1, 0.76), Color(1, 1, 1, 0.30), Color(1, 1, 1, 0)])
			gradient.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CUBIC
			_falloff = GradientTexture2D.new()
			_falloff.width = 64
			_falloff.height = 64
			_falloff.fill = GradientTexture2D.FILL_RADIAL
			_falloff.fill_from = Vector2(0.5, 0.5)
			_falloff.fill_to = Vector2(1, 0.5)
			_falloff.gradient = gradient
		var glow := StandardMaterial3D.new()
		glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		glow.albedo_texture = _falloff
		glow.albedo_color = colour
		var mesh := QuadMesh.new()
		mesh.size = Vector2(1.65, 1.65)
		mesh.material = glow
		_halos[colour] = mesh
	return _halos[colour]


func _wrap(words: String, em: float) -> String:
	var result := PackedStringArray()
	for paragraph in words.split("\n"):
		var line := ""
		for word in paragraph.split(" ", false):
			var candidate := (line + " " + word).strip_edges()
			if not line.is_empty() and Ledger.FONT_BODY.get_string_size(candidate, HORIZONTAL_ALIGNMENT_LEFT, -1, 64).x * em / 64.0 > DETAIL_WIDTH:
				result.append(line)
				line = word
			else:
				line = candidate
		result.append(line)
	return "\n".join(result)


func _stamp(words: String, font: Font, em: float, y: float, ink: Color, max_lines: int = 1) -> void:
	var label := Label3D.new()
	label.font = font
	label.font_size = 64
	var size := font.get_multiline_string_size(words, HORIZONTAL_ALIGNMENT_CENTER, -1, 64)
	label.pixel_size = minf(em / 64.0, minf(DETAIL_WIDTH / maxf(1.0, size.x), em * max_lines * 1.22 / maxf(1.0, size.y)))
	label.text = words
	label.modulate = ink
	label.outline_modulate = Color("150f12")
	label.outline_size = 10
	label.no_depth_test = true
	label.render_priority = 3 # Over the plate it is stamped on, never under it.
	label.position.y = y
	_inscription.add_child(label)
