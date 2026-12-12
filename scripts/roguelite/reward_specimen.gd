extends RefCounted
## One presentation-only object, centred in a metre cube, +Z towards the viewer.
## No gameplay rigs, loot state, colliders, labels, lights or RNG draws.
const Exhibits = preload("res://scripts/warband/armory_exhibits.gd")
const Metal = preload("res://scripts/roguelite/portal_seal.gd")
const Radiance = preload("res://scripts/world/item_radiance.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const Geo = preload("res://scripts/geo.gd")


const Catalog = preload("res://scripts/player_state.gd")
# Resources only: never hold a node from an island. Identical drops, including
# any number of sealed fortunes, instance the same meshes and lit materials.
static var _patterns: Dictionary[String, PackedScene] = {}
static var _badges: Dictionary[String, Mesh] = {}
static var _tints: Dictionary[String, Color] = {}


## A rack changes its subject in place. A chest, counter or dropped item takes
## an independent instance of the same die, not the whole gallery or a sprite.
static func mount_badge(part: MeshInstance3D, id: String) -> void:
	if _badges.is_empty():
		var gallery := (load("res://assets/props/gates/reward_badges.glb") as PackedScene).instantiate()
		var report: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/props/gates/reward_badges.json"))
		for item: MeshInstance3D in gallery.get_children():
			var key := String(item.name).trim_prefix("Badge_")
			_badges[key] = item.mesh
			_tints[key] = Color(report.badges[key].tint)
		gallery.free()
	part.mesh = _badges[id]
	part.material_override = Metal.finish(part.mesh, _tints[id])
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func build(id: String, kind: String, tier: String) -> Node3D:
	# Rarity belongs to the halo and inscription. The metal and the jewel
	# identify the reward at every rank, including when it leaves the chest.
	if kind != "gear" and kind != "fortune":
		var badge := Node3D.new()
		badge.name = "Specimen"
		var part := MeshInstance3D.new()
		mount_badge(part, id)
		badge.add_child(part)
		badge.set_meta("bounds", part.get_aabb())
		return badge
	var colour: Color = Mods.RARITY_COLOUR.get(tier, Color("ebcf92"))
	var form := id if kind == "gear" else "sealed_scroll"
	var key := "%s:%s" % [form, colour.to_html()]
	if _patterns.has(key):
		return _patterns[key].instantiate() as Node3D
	var root := Node3D.new()
	root.name = "Specimen"
	var sculpture := Node3D.new()
	root.add_child(sculpture)
	if kind == "fortune":
		_scroll(sculpture)
		Geo.bake_parts(sculpture)
	else:
		var row: Dictionary = Catalog.ITEMS.get(form, {})
		var object := Exhibits.build_hand(form, row) if row.get("slot", "") in ["main", "off"] else Exhibits.build(form)
		if object != null:
			sculpture.add_child(object)
	# Include every nested transform: a display boot starts at its sole.
	var box: AABB
	var first := true
	for part: MeshInstance3D in sculpture.find_children("*", "MeshInstance3D", true, false):
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var pose := part.transform
		var parent := part.get_parent() as Node3D
		while parent != sculpture:
			pose = parent.transform * pose
			parent = parent.get_parent() as Node3D
		var bounds := pose * part.get_aabb()
		box = bounds if first else box.merge(bounds)
		first = false
	if first or box.get_longest_axis_size() <= 0.00001:
		push_error("Missing solid reward specimen for %s (%s)" % [id, form])
		root.free()
		# An absent catalog mesh remains a sealed reward, never an empty or
		# infinite pick volume. The scroll itself uses no catalog resources.
		return build("", "fortune", tier)
	var factor := 1.0 / box.get_longest_axis_size()
	sculpture.scale = Vector3.ONE * factor
	sculpture.position = -box.get_center() * factor
	root.set_meta("bounds", AABB(-box.size * (factor * 0.5), box.size * factor))
	Radiance.apply(sculpture, colour, {})
	for child in root.find_children("*", "", true, false):
		child.owner = root
	var pattern := PackedScene.new()
	if pattern.pack(root) == OK:
		_patterns[key] = pattern
	return root


static func _scroll(parent: Node3D) -> void:
	# A bound roll of vellum, with a contrasting wax seal and a raised stamp.
	var paper := Geo.material(Color("dbbe85"), 0.02, 0.83)
	var leather := Geo.material(Color("533329"), 0.1, 0.65)
	var wax := Geo.material(Color("b62436"), 0.17, 0.32)
	var gilt := Geo.material(Color("d8af61"), 0.67, 0.35)
	var roll := Node3D.new()
	parent.add_child(roll)
	roll.rotation.z = -0.70
	Geo.cylinder(roll, 0.17, 0.18, 0.88, Vector3.ZERO, paper, 16)
	for end in [-1.0, 1.0]:
		Geo.cylinder(roll, 0.129, 0.129, 0.008, Vector3.UP * end * 0.442, leather, 16)
		Geo.cylinder(roll, 0.10, 0.10, 0.011, Vector3.UP * end * 0.447, paper, 16)
	Geo.cylinder(roll, 0.18, 0.184, 0.17, Vector3.ZERO, leather, 16)
	var stamp := Geo.cylinder(roll, 0.133, 0.119, 0.07, Vector3.BACK * 0.18, wax, 10)
	stamp.rotation.x = PI / 2
	var star := Geo.cylinder(roll, 0.069, 0.034, 0.022, Vector3.BACK * 0.222, gilt, 4)
	star.rotation.x = PI / 2
