extends Node3D
## One metal sign. The model's XY plane is also its hit surface; text, inlay and
## hotbar mark all inherit the *same* transform, never independent billboards.

const Art = preload("res://scripts/roguelite/card_art.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const Skills = preload("res://scripts/ability_rules.gd")
const Ledger = preload("res://scripts/ui/ledger_theme.gd")
const Metal = preload("res://scripts/roguelite/world_draft_plate.gdshader")
const SIZE := Vector2(2.70, 1.10)
const BODY_WIDTH := 2.12
const FACE_DEPTH := 0.014

var offer_id: String
var focus := 0.0
var _metal := ShaderMaterial.new()
var _prompt: Label3D


func build(id: String, kind: String, chest_tier: String, index: int, count: int) -> void:
	offer_id = id
	var skill := kind == "skill"
	var row: Dictionary = Skills.by_id(id) if skill else Mods.get_mod(id)
	var tier := chest_tier if skill else Mods.rarity_of(id)
	if tier.is_empty():
		tier = Mods.RARITY_COMMON
	var colour: Color = Mods.RARITY_COLOUR.get(tier, Ledger.BONE)
	var family := "ability" if skill else Mods.family_of(id)
	var metal := QuadMesh.new()
	metal.size = SIZE
	_metal.shader = Metal
	_metal.set_shader_parameter("metal", Art.plaque(tier))
	_metal.set_shader_parameter("tier", colour)
	metal.material = _metal
	var face := MeshInstance3D.new()
	face.mesh = metal
	face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(face)

	# A familiar skill glyph, or the actual cast-metal family seal for a mod.
	var mark := Sprite3D.new()
	mark.texture = Skills.icon_texture(id) if skill else Art.sigil(family)
	if mark.texture == null:
		mark.texture = Art.sigil(family)
	if mark.texture != null:
		mark.pixel_size = 0.42 / maxf(mark.texture.get_width(), mark.texture.get_height())
	mark.position = Vector3(-0.86, 0.235, FACE_DEPTH)
	mark.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	add_child(mark)

	var line := "%s   /   %s" % [tier.capitalize(), Skills.family_label(row) if skill else Mods.family_label_of(id)]
	_stamp(line, Ledger.FONT_BODY, 0.100, Vector2(0.21, 0.357), 1.60, colour)
	_stamp(str(row.get("name", id)).capitalize() if skill else str(row.get("name", id)),
		Ledger.FONT_DISPLAY, 0.205, Vector2(0.22, 0.17), 1.70, Ledger.BONE)
	if row.get("manual_offer", false):
		# Both lines fit independently: a long benefit must never ellipsize the cost.
		_stamp("Gain: " + str(row.benefit), Ledger.FONT_BODY, 0.130, Vector2(0, -0.045), BODY_WIDTH, Ledger.BONE)
		_stamp("Cost: " + str(row.cost), Ledger.FONT_BODY, 0.130, Vector2(0, -0.205), BODY_WIDTH, colour)
	else:
		var text := str(row.get("description", ""))
		var effect := _whole_bargain(text) if tier == Mods.RARITY_GREED else _brief(text, 0.145)
		_stamp(effect, Ledger.FONT_BODY, 0.145, Vector2(0, -0.13), BODY_WIDTH, Color("f1ebd8"))
	_prompt = _stamp("%02d / %02d   ·   ENTER / A TAKE   ·   ESC / B BACK" % [index + 1, count], Ledger.FONT_BODY,
		0.092, Vector2(0, -0.382), BODY_WIDTH, colour.lightened(0.15))
	_prompt.visible = false


# Older Greed rows use prose rather than explicit terms. Share the whole bargain
# across both lines; _stamp fits their width without silently cutting the risk.
func _whole_bargain(text: String) -> String:
	var middle := floori(text.length() * 0.5)
	var before := text.rfind(" ", middle)
	var after := text.find(" ", middle)
	var cut := before if after < 0 or (before >= 0 and middle - before <= after - middle) else after
	return text if cut < 0 else text.left(cut) + "\n" + text.substr(cut + 1)


# Measure the actual face, not characters. A brief never spills onto another
# offer; show the first two lines of its catalog effect without cutting words.
func _brief(text: String, em: float) -> String:
	var lines := PackedStringArray([""])
	for word in text.split(" ", false):
		var last := lines.size() - 1
		var candidate := (lines[last] + " " + word).strip_edges()
		if Ledger.FONT_BODY.get_string_size(candidate, HORIZONTAL_ALIGNMENT_LEFT, -1, 64).x * em / 64.0 <= BODY_WIDTH:
			lines[last] = candidate
		elif last == 0:
			lines.append(word)
		else:
			lines[last] = lines[last].trim_suffix(",") + "…"
			break
	return "\n".join(lines)


func _stamp(words: String, font: Font, em: float, at: Vector2, width: float, ink: Color) -> Label3D:
	var label := Label3D.new()
	label.font = font
	label.font_size = 64
	var measured := font.get_multiline_string_size(words, HORIZONTAL_ALIGNMENT_CENTER, -1, 64).x
	label.pixel_size = minf(em / 64.0, width / maxf(1.0, measured))
	label.text = words
	label.modulate = ink
	label.outline_modulate = Color("140f0c")
	label.outline_size = 5
	label.position = Vector3(at.x, at.y, FACE_DEPTH)
	add_child(label)
	return label


func light(amount: float, selected: bool) -> void:
	if focus != amount:
		focus = amount
		_metal.set_shader_parameter("focus", amount)
	_prompt.visible = selected
