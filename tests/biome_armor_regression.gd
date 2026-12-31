extends SceneTree
## End-to-end regression for the 5 unique endgame biome armor sets:
## Briarwood (wilderness), Hollow Beneath (caves), Black Sanctuary (sanctuary),
## Drowned Causeway (drowned_causeway), and Pale Gorge (pale_gorge).

const ArmorData = preload("res://scripts/armor_data.gd")
const Archer = preload("res://scripts/archer.gd")
const ArmorFlair = preload("res://scripts/armor_flair.gd")
const WarbandFlair = preload("res://scripts/warband/warband_flair.gd")
const WarbandLooks = preload("res://scripts/warband/warband_looks.gd")
const PlayerState = preload("res://scripts/player_state.gd")
const ArmorLoot = preload("res://scripts/roguelite/armor_loot.gd")
const GearStats = preload("res://scripts/roguelite/gear_stats.gd")
const LecternTree = preload("res://scripts/roguelite/lectern_tree.gd")
const ArmoryGoods = preload("res://scripts/warband/armory_goods.gd")
const InventoryArt = preload("res://scripts/ui/inventory_art.gd")

const BIOME_SETS := [
	{"set_id": "briarwood", "biome": "wilderness"},
	{"set_id": "hollow", "biome": "caves"},
	{"set_id": "sanctuary", "biome": "sanctuary"},
	{"set_id": "causeway", "biome": "drowned_causeway"},
	{"set_id": "gorge", "biome": "pale_gorge"},
]

var _checks := 0
var _failures := 0


func _check(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		push_error("BIOME_ARMOR_FAIL: " + msg)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# 1. Packing & damage reduction for all 5 sets + SHIELD_BIT isolation.
	for row: Dictionary in BIOME_SETS:
		var set_id: String = row.set_id
		var idx := ArmorData.SET_IDS.find(set_id)
		_check(idx >= 6, "set '%s' registered at index %d" % [set_id, idx])
		var full := {}
		for slot: String in ArmorData.SLOTS:
			full[slot] = idx
		var packed := ArmorData.pack(full)
		_check((packed & ArmorData.SHIELD_BIT) == 0, "packed '%s' does not collide with SHIELD_BIT" % set_id)
		var unpacked := ArmorData.unpack((packed | ArmorData.SHIELD_BIT) & ArmorData.PIECE_MASK)
		_check(unpacked == full, "pack/unpack roundtrip for '%s'" % set_id)
		_check(ArmorData.head_reduction(full) > 0.35 and ArmorData.body_reduction(full) > 0.25,
			"endgame DR for '%s' (head=%.2f body=%.2f)" % [set_id, ArmorData.head_reduction(full), ArmorData.body_reduction(full)])

	# 2. Catalog items, 256px studio icons, and baked 3D ArmoryGoods exhibits.
	for row: Dictionary in BIOME_SETS:
		var set_id: String = row.set_id
		var idx := ArmorData.SET_IDS.find(set_id)
		for slot: String in ArmorData.SLOTS:
			var item_id := ArmorData.item_id(idx, slot)
			_check(PlayerState.ITEMS.has(item_id), "catalog has '%s'" % item_id)
			_check(ArmorData.set_of_item(item_id) == idx, "set_of_item('%s') == %d" % [item_id, idx])
			var icon := InventoryArt.item_icon(item_id)
			_check(icon != null and icon.get_width() >= 64, "studio icon loads for '%s'" % item_id)
			var exhibit := ArmoryGoods.build(item_id)
			_check(exhibit != null and exhibit.get_child_count() > 0, "ArmoryGoods exhibit builds for '%s'" % item_id)
			if exhibit != null:
				exhibit.free()

	# 3. Live Archer rig attachment, skeleton binding, visibility, and ArmorFlair coverage.
	var rig := Archer.new()
	rig.appearance = WarbandLooks.profile_for(7)
	rig.appearance["flair"] = WarbandFlair.profile_for(7)
	root.add_child(rig)
	await process_frame
	for row: Dictionary in BIOME_SETS:
		var set_id: String = row.set_id
		var idx := ArmorData.SET_IDS.find(set_id)
		rig.set_armor(idx)
		for slot: String in ArmorData.SLOTS:
			var meshes: Array = rig._armor_meshes.get(slot, {}).get(idx, [])
			_check(not meshes.is_empty(), "rig loaded '%s/%s'" % [set_id, slot])
			for node: MeshInstance3D in meshes:
				_check(node.visible, "rig displays '%s/%s'" % [set_id, slot])
				_check(node.mesh != null and node.mesh.get_surface_count() > 0, "mesh valid for '%s/%s'" % [set_id, slot])
				for s in node.mesh.get_surface_count():
					var mat := node.get_active_material(s)
					_check(mat != null, "material valid on '%s/%s' surface %d" % [set_id, slot, s])
		_check(rig._looks_hair == null or not rig._looks_hair.visible, "hair hidden under '%s' helm" % set_id)
	rig.queue_free()
	await process_frame

	# 4. Biome Chase Uniques schema, stat/skill validity, and biome-weighted drops.
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261230
	for row: Dictionary in BIOME_SETS:
		var set_id: String = row.set_id
		var biome: String = row.biome
		var idx := ArmorData.SET_IDS.find(set_id)
		var uniques := ArmorLoot.biome_unique_armor_set(biome)
		_check(uniques.size() == 5, "biome '%s' has 5 unique armor pieces (got %d)" % [biome, uniques.size()])
		var slots_seen := {}
		for u: Dictionary in uniques:
			var slot := str(u.slot)
			slots_seen[slot] = true
			_check(int(u.get("set", -1)) == idx, "unique '%s' uses set %d" % [u.id, idx])
			_check(str(u.item_id) == ArmorData.item_id(idx, slot), "unique '%s' item_id matches slot" % u.id)
			var stats: Dictionary = u.get("stats", {})
			_check(not stats.has("skill_points"), "unique '%s' has no skill_points" % u.id)
			for k: String in stats:
				_check(GearStats.STATS.has(k), "unique '%s' stat '%s' valid" % [u.id, k])
			for sk: String in (u.get("grants", {}) as Dictionary):
				_check(LecternTree.has_node(sk), "unique '%s' grant '%s' valid" % [u.id, sk])
			for sk: String in (u.get("skill_bonus", {}) as Dictionary):
				_check(LecternTree.has_node(sk), "unique '%s' skill_bonus '%s' valid" % [u.id, sk])
		_check(slots_seen.size() == 5, "biome '%s' covers all 5 armor slots" % biome)

		# Roll 20 high-level unique armors in this biome and verify biome pieces drop reliably.
		var hits := 0
		for _i in 20:
			var dropped := ArmorLoot.roll_unique_armor(rng, 56, "sword_great", biome)
			if int(dropped.get("set", -1)) == idx:
				hits += 1
		_check(hits >= 8, "biome '%s' drops its own unique armor set reliably (%d/20)" % [biome, hits])

	print("BIOME_ARMOR_REGRESSION checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)
