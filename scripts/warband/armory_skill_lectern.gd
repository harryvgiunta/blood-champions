extends RefCounted
## Turn the reader toward the open doorway, clear of both the compass avenue
## and the full width of the first stock aisle. +Z is the face of the book.

const Kit = preload("res://scripts/world/village_kit.gd")
const Tex = preload("res://scripts/world/texture_library.gd")
const Geo = preload("res://scripts/geo.gd")
const Plasma = preload("res://scripts/warband/armory_plasma.gd")
const Display = preload("res://assets/ui/fonts/PirataOne-Regular.ttf")
const Letter = preload("res://assets/ui/fonts/IMFellEnglish-Regular.ttf")
const BASE := Vector3(3.90, 0, 14.8)
const YAW := -.70
const SEAL := Vector3(0, 2.02, -.12)
const AQUA := Color("56f1d4")


static func build(gallery: Node3D, solids: StaticBody3D) -> void:
	var stand := Node3D.new()
	stand.name = "SkillLectern"
	stand.position = BASE
	stand.rotation.y = YAW
	gallery.add_child(stand)
	Kit.add_collider(solids, stand.transform, Vector3(1.55, 1.10, 1.10), Vector3.UP * .55)
	var m := Kit.Merged.new()
	var stone := Tex.granite_material(Color("86796c"))
	var oak := Tex.building_material("wood", Color("875736"))
	var gilt := Geo.material(Color("e2b366"), .54, .43)
	var enamel := Geo.material(Color("103f48"), .21, .55)
	var vellum := Geo.material(Color("efd49b"), 0, .85)
	var glass := Geo.material(AQUA, .15, .32)
	glass.emission_enabled = true
	glass.emission = AQUA
	# A woven approach with a little reading star at the visitor's feet.
	Kit.add_box(m, Vector3(1.66, .018, 2.70), Vector3(0, .014, .73), enamel)
	Kit.add_ring(m, Vector3(0, .031, 1.50), 0, .34, .37, gilt, 0, 26)
	for i in 4:
		Kit.add_box(m, Vector3(.05, .01, .57 if i % 2 == 0 else .38), Vector3(0, .034, 1.50), gilt, i * PI / 4)
	Kit.add_cyl_disc(m, .70, .14, Vector3.UP * .10, stone, 8)
	Kit.add_beam(m, Vector3.UP * .17, Vector3.UP * .90, .49, oak, 8, .30)
	Kit.add_cyl_disc(m, .51, .045, Vector3.UP * .23, gilt, 8)
	Kit.add_box(m, Vector3(1.54, .12, 1.06), Vector3.UP * .94, oak, 0, .21)
	# The two leaves of a clasped folio, rolled up from a central binding.
	Kit.add_beam(m, Vector3(0, .95, .48), Vector3(0, 1.15, -.46), .045, gilt)
	for side: float in [-1.0, 1.0]:
		Kit.add_box(m, Vector3(.021, .008, 2.66), Vector3(side * .77, .026, .73), gilt)
		Kit.add_box(m, Vector3(.67, .11, .88), Vector3(side * .35, 1.086, 0), vellum, 0, .21, side * .12)
		for line in 6:
			var z := line * .091 - .17
			Kit.add_box(m, Vector3(.36 if line == 5 else .47, .008, .019), Vector3(side * .35, 1.15 - z * .213, z), oak, 0, .21, side * .12)
		Kit.add_box(m, Vector3(.09, .014, .24), Vector3(side * .45, 1.06, .52), enamel, 0, .21)
		Kit.add_beam(m, Vector3(side * .49, .15, -.34), Vector3(side * .76, 2.92, -.34), .042, gilt, 8)
		Kit.add_ball(m, .077, SEAL + Vector3(side * .66, 0, 0), glass)
		Kit.add_box(m, Vector3(.14, .14, .09), Vector3(side * 1.10, 3.08, -.20), glass, 0, 0, PI / 4)
	Kit.add_ring(m, SEAL, 0, .62, .69, gilt, PI / 2, 40)
	Kit.add_ring(m, SEAL, 0, .53, .55, glass, PI / 2, 40)
	Kit.add_box(m, Vector3(2.54, .79, .15), Vector3(0, 3.08, -.34), gilt)
	Kit.add_box(m, Vector3(2.47, .72, .05), Vector3(0, 3.08, -.25), enamel)
	m.commit(stand, "IlluminatedFolio")
	stand.add_child(Plasma.shell(AABB(SEAL - Vector3(.46, .46, .12), Vector3(.92, .92, .24)), AQUA))
	_label(stand, "F / G", SEAL + Vector3.BACK * .24, .009, Display)
	_label(stand, "Skill Lectern", Vector3(0, 3.19, -.20), .0069, Display)
	_label(stand, "R   ·   ANY WEAPON", Vector3(0, 2.91, -.20), .0029, Letter)


static func _label(parent: Node3D, text: String, at: Vector3, pitch: float, font: Font) -> void:
	var title := Label3D.new()
	title.font = font
	title.font_size = 54
	title.pixel_size = pitch
	title.position = at
	title.modulate = Color("fff1c6")
	title.outline_modulate = Color("122326")
	title.outline_size = 6
	title.text = text
	title.double_sided = false
	title.visibility_range_end = 22.0
	title.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(title)
