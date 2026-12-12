extends Node3D
## Starter techniques for the selected practice weapon.
## The gallery owns the visitor, service footprints and taking a rite. Nothing
## drawn here participates in physics or registers an interaction.

const Rules = preload("res://scripts/ability_rules.gd")
const AbilityCopy = preload("res://scripts/ui/ability_copy.gd")
const Plasma = preload("res://scripts/warband/armory_plasma.gd")
const Kit = preload("res://scripts/world/village_kit.gd")
const Tex = preload("res://scripts/world/texture_library.gd")
const Geo = preload("res://scripts/geo.gd")
const LETTER = preload("res://assets/ui/fonts/IMFellEnglish-Regular.ttf")
const BAY_Z := -12.2
# Keep the readers behind the last stock row, clear of the walk to the dummies.
const PLACES := [
	{"x": -8.0, "tint": Color("38d8df"), "role": "DEFAULT"},
	{"x": 0.0, "tint": Color("ff8651"), "role": "ALTERNATE"},
	{"x": 8.0, "tint": Color("bf8aff"), "role": "DISCIPLINE"},
	{"x": 4.0, "tint": Color("ffb541"), "role": "ON-HIT"},
]
const ICON_CENTER := Vector3(0, 2.14, 0)
const FIELD := AABB(Vector3(-.69, 1.44, -.25), Vector3(1.38, 1.40, .50))
const INK := Color("fff1cf")

class Stand extends Node3D:
	var icon: Sprite3D
	var title: Label3D
	var detail: Label3D
	var status: Label3D
	var prompt: Label3D
	var seal: MeshInstance3D
	var ability := ""
	var chosen := false

var _stands: Array[Stand] = []


static func base(index: int) -> Vector3:
	if index < 0 or index >= PLACES.size():
		return Vector3.INF
	return Vector3(PLACES[index].x, 0, BAY_Z)


func setup() -> void:
	if not _stands.is_empty():
		return
	hide()
	var paints := {
		"stone": Tex.granite_material(Color("a9a297")),
		"oak": Tex.building_material("wood", Color("826f58")),
		"enamel": Geo.material(Color("253942"), .10, .74),
		"brass": Geo.material(Color("cbab71"), .55, .46),
	}
	_build_sign(paints)
	var fixture := _fixture(paints)
	var seal := _votive_seal(paints)
	for i in PLACES.size():
		var stand := Stand.new()
		stand.name = "Rite%d" % i
		stand.position = base(i)
		stand.hide()
		add_child(stand)
		_stands.append(stand)
		Geo.mesh_node(stand, fixture, null)
		stand.seal = Geo.mesh_node(stand, seal, null)
		stand.seal.name = "ChosenSeal"
		stand.seal.hide()
		var mist := Plasma.shell(FIELD, PLACES[i].tint)
		stand.add_child(mist)
		stand.icon = Sprite3D.new()
		stand.icon.name = "RiteIcon"
		stand.icon.position = ICON_CENTER
		# Cutout writes depth: the icon doesn't sort on top of all the vapour
		# just because it has a transparent border. Keep the illustration unlit.
		stand.icon.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
		stand.icon.double_sided = false
		stand.icon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		stand.add_child(stand.icon)
		stand.title = _letter(stand, "", Vector3(0, 1.20, .862), .0047)
		stand.prompt = _letter(stand, "", Vector3(0, .96, .862), .0036)
		stand.detail = _letter(stand, "", Vector3(0, .80, .862), .0021)
		stand.status = _letter(stand, "", Vector3(0, .80, .862), .0021)
		for label: Label3D in [stand.detail, stand.status]:
			label.width = 2.68 / label.pixel_size
			label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


## Rows are {ability, selected, slot?}; weapon/service stay in the gallery.
func show_rows(rows: Array) -> void:
	if _stands.is_empty():
		setup()
	var shown := 0
	for i in rows.size():
		var row: Dictionary = rows[i]
		var slot := int(row.get("slot", i))
		var ability := str(row.get("ability", ""))
		if slot < 0 or slot >= _stands.size() or ability.is_empty():
			continue
		var stand := _stands[slot]
		var changed := ability != stand.ability
		if changed:
			var definition := Rules.by_id(ability)
			if definition.is_empty():
				continue
			stand.ability = ability
			stand.title.text = str(definition.name)
			_inscribe(stand, AbilityCopy.new(definition, 1, true))
			var texture := Rules.icon_texture(ability)
			stand.icon.texture = texture
			if texture != null:
				stand.icon.pixel_size = 1.16 / maxf(texture.get_width(), texture.get_height())
		var selected := bool(row.get("selected", false))
		if changed or selected != stand.chosen:
			stand.chosen = selected
			stand.seal.visible = selected
			var role: String = PLACES[slot].role
			stand.prompt.text = role + "   /   RANK 1" + ("   /   CHOSEN" if selected else "   /   G · TAKE")
			stand.prompt.modulate = Color("ffd380") if selected else Color("d6eaf0")
		shown |= 1 << slot
	for i in _stands.size():
		var used := (shown & (1 << i)) != 0
		if used != _stands[i].visible:
			_stands[i].visible = used
	if visible != (shown != 0):
		visible = shown != 0


# Reserve the lower field for the measured lines, below the brass rule. Keep
# one type size for both inks, even on the longer contact and poison lessons.
static func _inscribe(stand: Stand, copy: AbilityCopy) -> void:
	stand.detail.text = copy.compact()
	stand.status.text = copy.status
	stand.status.modulate = copy.tint
	stand.status.visible = not copy.status.is_empty()
	var width := stand.detail.width
	var size := stand.detail.font_size
	var height := LETTER.get_multiline_string_size(stand.detail.text, HORIZONTAL_ALIGNMENT_CENTER, width, size).y
	var extra := LETTER.get_multiline_string_size(copy.status, HORIZONTAL_ALIGNMENT_CENTER, width, size).y if stand.status.visible else 0.0
	var pitch := minf(.0021, .61 / (height + extra))
	stand.detail.pixel_size = pitch
	stand.status.pixel_size = pitch
	stand.status.position.y = stand.detail.position.y - height * pitch - .015


## A hanging station tablet, suspended from the transverse hammerbeam, not a
## lintel on posts in the avenue. All lettering faces the approach at +Z.
func _build_sign(p: Dictionary) -> void:
	var sign := Node3D.new()
	sign.name = "StarterRitesSign"
	sign.position.z = BAY_Z
	add_child(sign)
	var m := Kit.Merged.new()
	Kit.add_box(m, Vector3(5.94, 1.0, .14), Vector3(0, 4.02, 0), p.oak)
	Kit.add_box(m, Vector3(5.78, .85, .04), Vector3(0, 4.02, .085), p.enamel)
	for side: float in [-1.0, 1.0]:
		var x := side * 2.48
		Kit.add_beam(m, Vector3(x, 4.54, 0), Vector3(x, 7.86, 0), .026, p.brass, 6)
		Kit.add_ring(m, Vector3(x, 4.52, 0), 0, .078, .107, p.brass, PI / 2.0)
		Kit.add_box(m, Vector3(5.55, .028, .018), Vector3(0, 4.02 + side * .39, .112), p.brass)
		Kit.add_box(m, Vector3(.18, .18, .04), Vector3(side * 2.65, 4.02, .116), p.brass, 0, 0, PI / 4)
	m.commit(sign, "HangingTablet")
	_letter(sign, "Starter Rites", Vector3(0, 4.12, .126), .012)
	_letter(sign, "PRACTICE WEAPON TECHNIQUES", Vector3(0, 3.78, .126), .0032)


## A reading tablet under a brass astrolabe. The thin inlaid runner points
## out to the reader's feet; even the runner stops short of the stock benches.
static func _fixture(p: Dictionary) -> ArrayMesh:
	var m := Kit.Merged.new()
	Kit.add_box(m, Vector3(1.88, .022, 2.58), Vector3(0, .016, .48), p.enamel)
	for side: float in [-1.0, 1.0]:
		Kit.add_box(m, Vector3(.025, .009, 2.48), Vector3(side * .87, .03, .48), p.brass)
		Kit.add_beam(m, Vector3(side * .32, .036, 1.54), Vector3(0, .036, 1.34), .019, p.brass)
	Kit.add_cyl_disc(m, .83, .14, Vector3(0, .10, 0), p.stone, 8)
	Kit.add_beam(m, Vector3(0, .17, 0), Vector3(0, 1.06, 0), .64, p.oak, 8, .42)
	Kit.add_beam(m, Vector3(0, 1.04, 0), Vector3(0, 1.42, 0), .42, p.stone, 8, .79)
	Kit.add_cyl_disc(m, .79, .05, Vector3(0, 1.43, 0), p.brass, 8)
	# Front tablet is forward of the mist, even from shoulder height.
	# The stone cap flares to 0.79 m; put the whole inscription ahead of it
	# rather than letting the cap cut through the technique name at an angle.
	Kit.add_box(m, Vector3(2.93, 1.28, .12), Vector3(0, .74, .77), p.brass)
	Kit.add_box(m, Vector3(2.86, 1.21, .035), Vector3(0, .74, .836), p.enamel)
	Kit.add_box(m, Vector3(2.58, .012, .006), Vector3(0, .843, .855), p.brass)
	for side: float in [-1.0, 1.0]:
		Kit.add_beam(m, Vector3(side * .41, 1.44, -.09), ICON_CENTER + Vector3(side * .68, -.08, -.09), .049, p.brass, 7, .022)
	Kit.add_ring(m, ICON_CENTER + Vector3.FORWARD * .09, 0, .67, .72, p.brass, PI / 2.0, 36)
	return m.build_mesh()


## The chosen piece wears a real three-point crown on the halo as well as the
## written CHOSEN mark; no meaning rests on being able to tell two hues apart.
static func _votive_seal(p: Dictionary) -> ArrayMesh:
	var m := Kit.Merged.new()
	var at := ICON_CENTER + Vector3(0, .705, -.09)
	Kit.add_box(m, Vector3(.36, .07, .12), at, p.brass)
	for tooth in range(-1, 2):
		var stem := at + Vector3.RIGHT * tooth * .12
		Kit.add_beam(m, stem, stem + Vector3(tooth * .06, .20 if tooth == 0 else .14, 0), .071, p.brass, 4, .008)
	return m.build_mesh()


static func _letter(parent: Node3D, words: String, at: Vector3, pitch: float) -> Label3D:
	var label := Label3D.new()
	label.font = LETTER
	label.font_size = 42
	label.pixel_size = pitch
	label.outline_size = 4
	label.modulate = INK
	label.outline_modulate = Color("1d2022")
	label.double_sided = false
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	label.text = words
	label.position = at
	parent.add_child(label)
	return label
