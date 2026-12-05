extends RefCounted
## One presentation-only object, centred in a metre cube, +Z towards the viewer.
## No gameplay rigs, loot state, colliders, labels, lights or RNG draws.
const Exhibits = preload("res://scripts/warband/armory_exhibits.gd")
const FieldArt = preload("res://scripts/roguelite/breakable_art.gd")
const Radiance = preload("res://scripts/world/item_radiance.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const Skills = preload("res://scripts/ability_rules.gd")
const Bow = preload("res://scripts/bow.gd")
const Geo = preload("res://scripts/geo.gd")


const Catalog = preload("res://scripts/player_state.gd")
# Resources only: never hold a node from an island. Identical drops, including
# any number of sealed fortunes, instance the same meshes and lit materials.
static var _patterns: Dictionary[String, PackedScene] = {}


static func build(id: String, kind: String, tier: String) -> Node3D:
	var colour: Color = Mods.RARITY_COLOUR.get(tier, Color("ebcf92"))
	var form := "sealed_scroll"
	if kind == "skill":
		form = _skill_form(id)
	elif kind != "fortune":
		form = _mod_form(id)
	var key := "%s:%s" % [form, colour.to_html()]
	if form in ["ring", "pendant"]:
		key += ":%d" % posmod(id.hash(), 360) # The stone cut's enamel.
	if _patterns.has(key):
		return _patterns[key].instantiate() as Node3D
	var root := Node3D.new()
	root.name = "Specimen"
	var sculpture := Node3D.new()
	root.add_child(sculpture)
	match form:
		"sealed_scroll": _scroll(sculpture)
		"ring", "pendant": _jewel(sculpture, form == "pendant", colour, id)
		"shaft", "paired_shafts", "volley", "barrage", "rain":
			_arrows(sculpture, form)
		"blade_pair", "blade_wheel", "knife_fan": _blades(sculpture, form)
		"crystal", "rime": _crystals(sculpture, form == "rime")
		"warhammer": _hammer(sculpture)
		"fire_seed": _ember(sculpture)
		"coin", "coin_pair", "coin_triple": _mint(sculpture, form)
		"bell": _bell(sculpture)
		"powder_keg", "life_font", "wind_font", "guild_cache", "breach_seal":
			# Mount just the imported PBR mesh. A specimen is not a damageable
			# field vessel and must not allocate its per-instance debris buffers.
			var mesh := FieldArt.specimen_mesh(form)
			if mesh != null:
				Geo.mesh_node(sculpture, mesh, null)
		_:
			# The equipped piece, not a flat render of the inventory icon.
			var row: Dictionary = Catalog.ITEMS.get(form, {})
			var object := Exhibits.build_hand(form, row) if row.get("slot", "") in ["main", "off"] else Exhibits.build(form)
			if object != null:
				if form == "focus_tome":
					object.rotate_x(1.18) # Face the worked cover towards +Z, not the spine.
				sculpture.add_child(object)
	if form in ["sealed_scroll", "ring", "pendant", "fire_seed", "coin", "coin_pair", "coin_triple", "bell", "crystal", "rime", "warhammer"]:
		Geo.bake_parts(sculpture)
	# Include every nested transform: a display boot starts at its sole and
	# a flight shaft starts at its nock; neither is a centred pivot.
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


static func _skill_form(id: String) -> String:
	match id:
		"barrage": return "barrage"
		"triple_volley": return "volley"
		"rain_of_ash": return "rain"
		"piercing_shot": return "shaft"
		"snap_shot": return "bow_short"
		"skewer": return "javelin_iron"
		"lunge_thrust": return "sword_arming"
		"shield_charge": return "shield_kite"
		"energy_shield": return "ring"
		"shield_slam": return "shield_tower"
		"rebuke": return "shield_wood"
		"shield_bash", "shield_shove": return "shield_buckler"
		"bone_spear": return "staff_bone"
		"fireball": return "fire_seed"
		"grave_bloom": return "focus_skull_death"
		"ember_ward": return "breach_seal"
		"fire_ray": return "staff_fire"
		"cinder_lance": return "javelin_iron"
		"ground_breaker": return "warhammer"
		"executioner": return "axe_makeshift"
		"butchers_cut": return "throwing_axe"
		"double_slash": return "blade_pair"
		"spin_slash": return "blade_wheel"
		"gut_hook": return "hatchet_makeshift"
		"backstab": return "dagger_ironwood"
		"knife_work": return "knife_fan"
		"three_strike": return "blade_wheel"
		"stone_skin": return "armor_plate_chest"
		"dash", "charge": return "wind_font"
	return _family_piece(Skills.type_of(Skills.by_id(id)))


static func _family_piece(family: String) -> String:
	match family:
		"dagger": return "dagger_iron"
		"two_hand": return "sword_great"
		"sword", "melee": return "sword_arming"
		"bow", "ranged": return "bow_recurve"
		"shield": return "shield_kite"
		"staff": return "staff_fire"
	return "focus_tome"


static func _mod_form(id: String) -> String:
	# Specific subjects beat family tags. Thus a coin shot, a blood charge
	# and a volley read as three different things from the very same shelf.
	match id:
		"double_nock", "double_tap", "split_shot", "split_fletching": return "paired_shafts"
		"scatter_shot", "arrow_nova", "spiral_shot": return "volley"
		"rapid_fire", "streak", "wind_up": return "xbow_auto"
		"heavy_caliber", "big_shot", "glass_cannon": return "xbow_heavy"
		"steady_draw", "long_flight", "eagle_eye": return "bow_long"
		"quick_draw", "fast_shot": return "bow_short"
		"broadhead", "piercing_points", "piercing_wave", "spike_strike": return "shaft"
		"dagger_arc": return "throwing_axe"
		"mace_shot", "brute_force": return "club_makeshift"
		"slow_hammer": return "warhammer"
		"burn_shot", "burn_claws", "ember_spread", "crit_blast": return "fire_seed"
		"chill_shot", "glass_springs": return "rime"
		"gemstone", "rising_star": return "crystal"
		"storm_shot", "storm_claws", "chain_lightning", "conducting_bodies": return "staff_fire"
		"health_shot", "health_is_power", "regenerator", "vitality": return "healing_potion"
		"thick_blood", "blood_high", "bleed_shot", "bloodletting", "bloodstorm": return "ichor_vial"
		"bloodthirst", "bleed_claws", "opening_vein": return "wolf_tooth"
		"hex_shot", "piercing_hex", "grim_harvest": return "focus_skull_death"
		"black_hole", "repulsion", "shockwave", "damage_aura", "aura_shot": return "breach_seal"
		"sticky_charge", "splash_shot", "grenadier", "sticky_throw", "throw_burst", "exploding_enemies": return "powder_keg"
		"money_shot", "money_is_power", "misers_tithe", "lucky_single", "bribe": return "coin"
		"double_trouble", "up_the_ante", "lucky_pair": return "coin_pair"
		"collectors_bounty", "lucky_triple": return "coin_triple"
		"big_chests", "bonus_chest", "bonus_chests", "care_package", "faulty_chests", "collector", "hoarder", "rare_treasure", "special_delivery", "streamer_loot", "rich_ground": return "guild_cache"
		"field_dressing": return "bandage_linen"
		"red_ledger", "checklist", "widened_bar", "level_up": return "focus_tome"
		"black_contract", "riot_oath": return "sealed_scroll"
		"banquet_bell": return "bell"
		"hollow_crown", "anti_crit": return "armor_plate_head"
		"lead_lining", "fortified_plate", "juggernaut": return "armor_plate_chest"
		"heavy_robes", "copper_lungs": return "armor_cloth_chest"
		"power_punch", "brawler", "light_hands", "quick_hands": return "armor_leather_hands"
		"sharp_claws", "big_claws", "iron_claws": return "wolf_paw"
		"hunters_luck", "hunter_pace": return "wolf_pelt"
		"salvagers_luck", "hunters_focus": return "wolf_tooth"
		"spinning_blade", "whirlwind_edge", "blender": return "blade_wheel"
		"dagger_dash", "homing_blades": return "dagger_throwing"
		"triple_throw", "layered_throw", "throw_ring": return "knife_fan"
		"heavy_throw", "throw_shove": return "throwing_axe"
		"fleet_roll", "featherstep", "lightfoot", "slipstream", "double_jump": return "wind_font"
		"parry_master", "braced_guard", "hard_target": return "shield_buckler"
		"bulwark", "shield_wall": return "shield_tower"
		"spell_siphon", "arcane_focus", "echo_cast": return "focus_skull_life"
		"coral_amulet", "adrenaline_amulet": return "pendant"
	if id.begins_with("ring_of_") or id.ends_with("_ring"):
		return "ring"
	var row := Mods.get_mod(id)
	var tags: Array = row.get("tags", [])
	for family in ["dagger", "two_hand", "sword", "bow", "shield", "staff", "melee", "ranged"]:
		if tags.has(family):
			return _family_piece(family)
	if Mods.chest_surfaces_of(id).has(Mods.CHEST_SPEED):
		return "armor_leather_feet"
	match str(row.get("family", "")):
		Mods.FAMILY_SHOT: return "shaft"
		Mods.FAMILY_HAND: return "sword_short"
		Mods.FAMILY_ABILITY: return "focus_tome"
	return "pendant"


static func _arrows(parent: Node3D, form: String) -> void:
	var count := int({"paired_shafts": 2, "volley": 3, "barrage": 5, "rain": 4}.get(form, 1))
	for i in count:
		var lane := i - (count - 1.0) * 0.5
		var arrow := Bow.create_arrow_visual()
		parent.add_child(arrow)
		var tilt := 0.45 + lane * 0.22 if form != "rain" else 2.62
		arrow.basis = Basis(Vector3.BACK, tilt) * Basis(Vector3.RIGHT, PI * 0.5) * Basis.from_scale(Vector3(4, 4, 1))
		arrow.position = Vector3(lane * (0.23 if form == "rain" else 0.07), sin(i * 1.5) * 0.10, -absf(lane) * 0.03)


static func _jewel(parent: Node3D, pendant: bool, colour: Color, id: String) -> void:
	var gold := Geo.material(Color("b68749"), 0.74, 0.32)
	var gem := Geo.material(colour.lerp(Color.from_hsv(float(posmod(id.hash(), 360)) / 360.0, 0.72, 0.92), 0.72), 0.28, 0.29)
	var band := TorusMesh.new()
	band.rings = 28
	band.ring_segments = 8
	band.inner_radius = 0.28 if pendant else 0.23
	band.outer_radius = 0.32 if pendant else 0.33
	var hoop := Geo.mesh_node(parent, band, gold)
	hoop.rotation.x = 1.16
	var signet := Geo.sphere(parent, 0.155, Vector3(0, -0.30 if pendant else 0.23, 0.11), gem,
		Vector3(0.83, 1.24 if pendant else 0.77, 0.72))
	signet.rotation.z = 0.18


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


static func _blades(parent: Node3D, form: String) -> void:
	var item := "dagger_throwing" if form == "knife_fan" else "sword_short"
	var piece := Exhibits.build_hand(item, Catalog.ITEMS[item])
	if piece == null:
		return
	var count := 2 if form == "blade_pair" else 3
	for i in count:
		var blade := piece if i == 0 else piece.duplicate() as Node3D
		parent.add_child(blade)
		var lane := i - (count - 1.0) * 0.5
		blade.rotation.z = i * TAU / count if form == "blade_wheel" else lane * 0.74
		blade.position = Vector3(lane * 0.024, 0.0, i * 0.025)


static func _crystals(parent: Node3D, frost: bool) -> void:
	var quartz := Geo.material(Color("82e0f1") if frost else Color("ce507b"), 0.37, 0.23)
	var foot := Geo.material(Color("477995") if frost else Color("773351"), 0.36, 0.42)
	var count := 3 if frost else 1
	for i in count:
		var stem := Node3D.new()
		parent.add_child(stem)
		var lane := i - (count - 1.0) * 0.5
		stem.rotation.z = lane * -0.4 + 0.08
		stem.position = Vector3(lane * 0.17, -absf(lane) * 0.12, -absf(lane) * 0.08)
		Geo.cylinder(stem, 0.06, 0.18, 0.29, Vector3.DOWN * 0.145, foot, 5)
		Geo.cylinder(stem, 0.18, 0.15, 0.34, Vector3.UP * 0.17, quartz, 5)
		Geo.cylinder(stem, 0.15, 0.0, 0.26, Vector3.UP * 0.47, quartz, 5)


static func _hammer(parent: Node3D) -> void:
	var iron := Geo.material(Color("82949b"), 0.72, 0.43)
	var wood := Geo.material(Color("795237"), 0.1, 0.76)
	var brass := Geo.material(Color("ce994c"), 0.68, 0.36)
	var haft := Node3D.new()
	parent.add_child(haft)
	haft.rotation.z = -0.29
	Geo.cylinder(haft, 0.068, 0.057, 0.80, Vector3.DOWN * 0.1, wood)
	Geo.box(haft, Vector3(0.62, 0.24, 0.23), Vector3.UP * 0.30, iron)
	Geo.box(haft, Vector3(0.13, 0.26, 0.25), Vector3.UP * 0.30, brass)
	Geo.cylinder(haft, 0.081, 0.076, 0.065, Vector3.DOWN * 0.49, brass)


static func _mint(parent: Node3D, form: String) -> void:
	var gold := Geo.material(Color("d5a044"), 0.8, 0.33)
	var bronze := Geo.material(Color("88542c"), 0.7, 0.38)
	var count := 3 if form == "coin_triple" else (2 if form == "coin_pair" else 1)
	for i in count:
		var coin := Node3D.new()
		parent.add_child(coin)
		coin.position = Vector3(i * 0.32, sin(i * 2.1) * 0.18, i * 0.14)
		coin.rotation = Vector3(1.31, -0.13 + i * 0.11, -0.16)
		Geo.cylinder(coin, 0.31, 0.31, 0.055, Vector3.ZERO, gold, 24)
		Geo.cylinder(coin, 0.255, 0.244, 0.018, Vector3.UP * 0.036, bronze, 24)
		Geo.cylinder(coin, 0.19, 0.13, 0.034, Vector3.UP * 0.059, gold, 4)


static func _ember(parent: Node3D) -> void:
	var coal := Geo.material(Color("923921"), 0.20, 0.58)
	var fire := Geo.material(Color("ffac40"), 0.12, 0.35)
	Geo.sphere(parent, 0.28, Vector3.ZERO, coal)
	for i in 5:
		var yaw := i * TAU / 5
		var at := Vector3(sin(yaw) * 0.16, 0.26, cos(yaw) * 0.16)
		var tip := Geo.cylinder(parent, 0.13, 0.008, 0.43 + 0.12 * sin(i), at, fire, 5)
		tip.rotation.z = -0.33


static func _bell(parent: Node3D) -> void:
	var brass := Geo.material(Color("ae8248"), 0.68, 0.42)
	Geo.sphere(parent, 0.13, Vector3.DOWN * 0.26, brass)
	Geo.cylinder(parent, 0.34, 0.21, 0.22, Vector3.DOWN * 0.11, brass, 20)
	Geo.cylinder(parent, 0.21, 0.14, 0.25, Vector3.UP * 0.124, brass, 20)
	Geo.sphere(parent, 0.11, Vector3.UP * 0.27, brass)
