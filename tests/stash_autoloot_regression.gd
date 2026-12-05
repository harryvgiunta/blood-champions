extends SceneTree
## Battlefield looting regression for Ghost of the Warband: a real drop node a
## battle can leave on the ground, the instant single-piece pick, the
## end-of-battle sweep into the infinite shared stash, and the proof that the
## shipping catalog can fill all seven worn slots and every weapon subtype.

const Contracts = preload("res://scripts/warband/warband_contracts.gd")
const Rules = preload("res://scripts/equipment_rules.gd")
const StateScript = preload("res://scripts/player_state.gd")
const StashScript = preload("res://scripts/warband/town_stash_model.gd")
const LootScript = preload("res://scripts/warband/loot_vacuum.gd")
const PickupScript = preload("res://scripts/warband/warband_pickup.gd")
const GearDropScript = preload("res://scripts/warband/gear_drop.gd")
const Shield = preload("res://scripts/shield.gd")

const TEST_SAVE := "user://stash_autoloot_state.json"

## The five drops the battle leaves behind. Values descend cleanly
## (360 / 340 / 280 / 260 / 18) so the stash order is unambiguous.
const DROP_IDS := ["bow_long", "sword_great", "shield_tower", "focus_skull_death", "axe_makeshift"]
const QUICK_TAKE := "axe_makeshift"
const DROPPER := 7

var checks := 0
var failures := 0

var _warband = null
var _field: Node3D = null
var _loot: WarbandLoot = null
## item id -> the drop node this battle left for it.
var _drops: Dictionary = {}

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("STASH_AUTOLOOT_FAIL  ", message)

func _initialize() -> void:
	call_deferred("run")

func _remove_test_save() -> void:
	if FileAccess.file_exists(TEST_SAVE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))

func run() -> void:
	_remove_test_save()
	var state = root.get_node("PlayerState")
	var warband = root.get_node("Warband")
	state.save_path = TEST_SAVE
	state.reset(false)
	warband.save_path = TEST_SAVE
	warband.reset_state()
	_warband = warband

	check_coverage()

	_field = Node3D.new()
	_field.name = "Battlefield"
	root.add_child(_field)
	_loot = LootScript.new()
	_loot.name = "Loot"
	root.add_child(_loot)
	_loot.setup(warband, _field)

	check_drops_and_quick_loot()
	check_catalog_models()
	await check_gear_drop()
	await check_dropper_lock()
	check_no_survivors()
	await check_sweep()
	check_infinite_stash()
	check_seven_slot_kit()

	_remove_test_save()
	print("STASH_AUTOLOOT_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)

# --- gear vocabulary -------------------------------------------------------

func check_coverage() -> void:
	check(Rules.SLOTS.size() == 7, "there are seven worn slots, and no neck or ring")
	var candidates := _slot_candidates()
	for slot in Rules.SLOTS:
		var ids: Array = candidates.get(slot, [])
		check(not ids.is_empty(), "the catalog can fill the %s slot" % slot)
		if not ids.is_empty():
			check(Rules.allowed(StateScript.ITEMS[ids[0]], slot),
				"%s is legal in the %s slot" % [ids[0], slot])
	var by_subtype := {}
	for item_id in StateScript.ITEMS:
		var subtype := Contracts.weapon_subtype(StateScript.ITEMS[item_id])
		if subtype != Contracts.WeaponSubType.NONE:
			by_subtype[subtype] = str(item_id)
	for subtype in Contracts.WeaponSubType.values():
		if int(subtype) == Contracts.WeaponSubType.NONE:
			continue
		check(by_subtype.has(subtype), "a %s exists: %s" % [
			str(Contracts.WEAPON_LABELS[subtype]), str(by_subtype.get(subtype, "none"))])

# --- what a body keeps when it falls --------------------------------------

## A mercenary never drops gear: nothing empties a slot when he goes down or dies,
## so the roster still answers what he wears and the warband's worth never walks
## out of the stash. What a piece on the ground *is* - the actual catalog mesh,
## no idle nameplate, no floating or turning - still matters for an enemy's drop, so
## that is the node this check builds.
func check_gear_drop() -> void:
	var merc_id: int = _warband.add_mercenary("Dropper")
	_warband.roster.equip(merc_id, "main", "sword_arming")
	_warband.roster.equip(merc_id, "off", "shield_buckler")
	var stash_before: int = _warband.stash.pooled_total()
	var gear: Dictionary = _warband.roster.equipped_of(merc_id)
	check(str(gear.get("main", "")) == "sword_arming"
		and str(gear.get("off", "")) == "shield_buckler",
		"a mercenary goes down wearing what he wore, got %s" % str(gear))
	check(_warband.stash.pooled_total() == stash_before,
		"and no piece of his leaves the warband's books")

	var body := Vector3(6.0, 0.0, 6.0)
	var at: Vector3 = GearDropScript.drop_point(body, Vector3.FORWARD, 0.55)
	check(at.z < body.z - 0.5 and absf(at.y - body.y) < 0.001,
		"the piece lands in front of the body, on its own ground (%s)" % str(at))
	# A battlefield of this check's own: the main vacuum's haul ledger is what the
	# battle report and the sweep checks are counted against.
	var field := Node3D.new()
	field.name = "DropField"
	root.add_child(field)
	var vacuum = LootScript.new()
	vacuum.name = "DropLoot"
	root.add_child(vacuum)
	vacuum.setup(_warband, field)
	# A mob's drop, not a mercenary's: the same piece, put in the dirt on purpose.
	var drop := vacuum.spawn("sword_arming", at)
	check(drop != null and is_instance_valid(drop), "the dropped blade is a real node")
	if drop == null:
		return
	check(str(drop.item_id) == "sword_arming", "it keeps the catalog id it was held by")
	check(PickupScript.is_weapon("sword_arming") and not PickupScript.is_weapon("armor_cloth_chest"),
		"a blade is a weapon and a rag is not")
	await _frames(2) # Let the one placement tick run before comparing resting poses.
	var tall := _tallest_part(drop)
	check(tall <= 0.25, "every part of the drop lies on the ground (%.2f m tall)" % tall)
	var first: Transform3D = _part_transform(drop)
	await _frames(4)
	var later: Transform3D = _part_transform(drop)
	check(first.is_equal_approx(later), "a drop does not spin, bob or float while it lies there")

	# The round trip a player makes with `K`: the piece walks back out of the world
	# and into the warband's hands.
	var back: Dictionary = vacuum.quick_loot(drop, 0)
	check(bool(back.get("ok", false)), "a drop on the floor can be picked back up")
	check(_warband.stash.pooled_count("sword_arming") == 1,
		"and the piece is a stash row again")
	await _check_deck_contacts(field, vacuum)

	# The dressing the squad fights with is a catalog piece, not worn gear: it goes
	# into the stash and stays there, which is what a field bandage is for.
	check(StateScript.ITEMS.has("bandage_linen"), "the catalog carries a linen bandage")
	check(str(StateScript.ITEMS["bandage_linen"].get("category", "")) == "misc",
		"a bandage is not a worn slot")
	check(Rules.auto_slot(StateScript.ITEMS["bandage_linen"], {}).is_empty(),
		"and no hand or armour slot will ever take one")

	# Leave the warband exactly as this test found it: the later checks count the
	# stash and the roster.
	_warband.roster.unequip(merc_id, "main")
	_warband.roster.unequip(merc_id, "off")
	_warband.stash.remove("sword_arming", 1)
	_warband.roster.remove(merc_id)
	field.queue_free()
	vacuum.queue_free()


# A thin tilted stage, with another walkable floor directly underneath its lip.
# Read the production meshes in slab space: a level sword can have its pivot on
# this slope while both the point and the grip are visibly wrong.
func _check_deck_contacts(field: Node3D, vacuum: WarbandLoot) -> void:
	field.transform = Transform3D(Basis.from_euler(Vector3(0.1, -0.8, 0.2)), Vector3(3, 2, -4))
	var heading := deg_to_rad(float(absi("sword_great".hash()) % 360))
	var deck := Transform3D(Basis(Vector3.UP, heading) * Basis(Vector3.BACK, 0.36),
		Vector3(18.0, 32.0, -12.0))
	var half_width := 1.50
	_add_slab(field, deck, Vector3(2.0 * half_width, 0.10, 3.0))
	_add_slab(field, deck.translated(Vector3.DOWN * 0.82), Vector3(8.0, 0.10, 8.0))
	var empty := deck.origin + Vector3(12.0, 0.0, 0.0)
	_add_slab(field, Transform3D(Basis.IDENTITY, empty + Vector3.DOWN * 8.0), Vector3(4, 0.1, 4))
	await _frames(2)
	var shield_depth := _held_shield_depth("shield_tower")
	for id: String in ["sword_great", "shield_tower"]:
		for lip: bool in [false, true]:
			# At the lip the pivot is OUTSIDE the top collider: its ray sees the
			# lower storey, but the inboard end/rim still bears on the upper one.
			var x := half_width + 0.07 if lip else 0.0
			var at := deck * Vector3(x, 0, 0) + Vector3.UP * (0.13 if lip else 0.48)
			var drop := vacuum.spawn(id, at)
			var replica := vacuum.spawn(id, drop.global_position)
			await _frames(2)
			var context := "%s on %s" % [id, "lip" if lip else "slope"]
			check(drop.global_position.distance_to(at) < 0.0001, context + ": command point moved")
			var first := _part_transform(drop)
			check(first.is_equal_approx(_part_transform(replica)), context + ": mirrored pose diverged")
			check(drop._rest_local.basis.y.dot(deck.basis.y) > 0.999,
				context + ": the whole modeled piece follows the supported plane, not a level pivot")
			var nearest := INF
			var lowest := INF
			var highest := -INF
			for part in drop.get_children():
				check(not part is Label3D, context + ": no standing loot signage")
				if not part is MeshInstance3D:
					continue
				var relative: Transform3D = deck.affine_inverse() * part.global_transform
				for vertex in part.mesh.get_faces():
					var p: Vector3 = relative * vertex
					lowest = minf(lowest, p.y)
					highest = maxf(highest, p.y)
					if absf(p.x) > half_width + 0.001:
						continue # An unsupported end may overhang.
					nearest = minf(nearest, p.y)
			check(nearest >= -0.003 and nearest < 0.012,
				context + ": lowest supported vertex is %f m from the slab" % nearest)
			# The tower's boss and raised rear grip survive the drop. Along the
			# slab normal its entire thickness, including the overhanging rim,
			# should equal the held shield's face-to-back extent, not a proxy cap.
			var thickness := highest - lowest
			if id == "shield_tower":
				check(absf(thickness - shield_depth) < 0.001, "%s: thickness %.4f, held %.4f" % [context, thickness, shield_depth])
			else:
				check(thickness < 0.32, context + ": the blade must lie flat on the slab")
			await _frames(3)
			check(not drop.is_physics_processing() and first.is_equal_approx(_part_transform(drop)),
				context + ": resting drop must not tick or drift")
			drop.collect()
			replica.collect()
	var void_drop := vacuum.spawn("shield_tower", empty)
	var low := INF
	await _frames(2)
	for child: MeshInstance3D in void_drop.find_children("*", "MeshInstance3D", true, false):
		for vertex in child.mesh.get_faces():
			low = minf(low, (child.global_transform * vertex).y)
	check(absf(low - empty.y) < 0.05
		and not void_drop.is_physics_processing(), "a void drop parks rather than seeking a remote floor")
	void_drop.collect()

func _held_shield_depth(id: String) -> float:
	# Measure the equipment itself in its native facing, independently of the
	# exhibit constructor, drop fit and slab pose being exercised above.
	var board := Shield.new()
	board.variant = int(StateScript.ITEMS[id].index)
	root.add_child(board)
	board.set_active(true)
	var front := INF
	var rear := -INF
	for part: MeshInstance3D in board.find_children("*", "MeshInstance3D", true, false):
		if part.is_visible_in_tree():
			for vertex in part.mesh.get_faces():
				var depth: float = (part.global_transform * vertex).z
				front = minf(front, depth)
				rear = maxf(rear, depth)
	board.free()
	return rear - front

func _add_slab(field: Node3D, top: Transform3D, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position.y = -size.y * 0.5
	body.add_child(collider)
	field.add_child(body)
	body.global_transform = top


# --- drops and the instant pick -------------------------------------------

## Exercise every catalog branch, including multisurface armor and loose goods
## cut from their cases. Only immutable geometry/material resources are shared.
func check_catalog_models() -> void:
	for id: String in StateScript.ITEMS:
		var a := PickupScript.new()
		a.setup(id)
		var meshes := a.find_children("*", "MeshInstance3D", true, false)
		check(not meshes.is_empty(), "%s has a three-dimensional catalog model" % id)
		check(a.find_children("*", "CollisionObject3D", true, false).is_empty()
			and a.find_children("*", "Label3D", true, false).is_empty(), "%s has no gameplay proxy or standing sign" % id)
		if id != "torch_hand" and not meshes.is_empty():
			var b := PickupScript.new()
			b.setup(id)
			var part := meshes[0] as MeshInstance3D
			var twin := b.get_child(0) as MeshInstance3D
			check(part.mesh == twin.mesh and part.mesh.get_surface_count() > 0
				and part.get_active_material(0) == twin.get_active_material(0), "%s shares its immutable surfaces" % id)
			var pbr := part.get_active_material(0) as BaseMaterial3D
			if pbr != null and pbr.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED:
				check(pbr.emission_enabled, "%s remains visible in shade" % id)
			b.free()
		a.free()

func check_drops_and_quick_loot() -> void:
	var index := 0
	for item_id in DROP_IDS:
		var pickup := _loot.spawn(item_id, Vector3(float(index) * 2.0, 0.0, 0.0))
		_drops[item_id] = pickup
		index += 1
		check(pickup != null and is_instance_valid(pickup), "%s drops as a real node" % item_id)
		if pickup == null:
			continue
		check(pickup.get_parent() == _field, "%s is parented into the battlefield" % item_id)
		check(pickup.is_inside_tree(), "%s lies in the world, not in a mode-local list" % item_id)
		check(pickup.item_id == item_id, "%s keeps its catalog id" % item_id)
		check(pickup.armed, "%s starts as open loot" % item_id)
		check(pickup.label_text() == str(StateScript.ITEMS[item_id]["name"]),
			"%s can name itself when focused" % item_id)
		check(_has_mesh(pickup), "%s has a visible mesh" % item_id)
		check(pickup.find_children("*", "Label3D", true, false).is_empty(),
			"%s does not advertise a permanent label" % item_id)
	check(_loot.describe().begins_with("drops=5"),
		"the vacuum sees all five drops, got %s" % _loot.describe())

	var stash: WarbandStash = _warband.stash
	var take: WarbandPickup = _drops[QUICK_TAKE]
	var taken_ids: Array[String] = []
	take.taken.connect(func(picked: WarbandPickup) -> void: taken_ids.append(picked.item_id))
	var changes := [0]
	_warband.changed.connect(func() -> void: changes[0] += 1)
	var result := _loot.quick_loot(take, 1)
	check(bool(result.get("ok", false)), "a human quick-loots the drop under the crosshair")
	check(str(result.get("item_id", "")) == QUICK_TAKE, "the pick names the piece")
	check(stash.pooled_count(QUICK_TAKE) == 1, "the piece becomes a stash row at once")
	check(stash.pooled_total() == 1, "one pick is one piece, got %d" % stash.pooled_total())
	check(take.collected, "the drop reports itself taken")
	check(take.get_parent() == null and not take.is_inside_tree(), "the drop left the world")
	check(taken_ids.size() == 1 and taken_ids[0] == QUICK_TAKE,
		"the drop announces its one take, got %s" % str(taken_ids))
	check(changes[0] == 1, "the pick notifies the warband once, got %d" % int(changes[0]))

	var again := _loot.quick_loot(take, 2)
	check(not bool(again.get("ok", true)), "a second pick of the same node is refused")
	check(str(again.get("message", "")).contains("already"),
		"the refusal explains itself, got %s" % str(again.get("message", "")))
	check(stash.pooled_count(QUICK_TAKE) == 1, "a refused pick pays nothing")
	check(taken_ids.size() == 1 and changes[0] == 1, "a refused pick announces nothing")

# --- the dropper's lock ----------------------------------------------------

func check_dropper_lock() -> void:
	var stash: WarbandStash = _warband.stash
	var locked := _loot.spawn("dagger_ironwood", Vector3(12.0, 0.0, 0.0), false, DROPPER)
	check(locked != null, "a disarmed drop still lands in the world")
	if locked == null:
		return
	check(not locked.armed, "a disarmed drop starts locked")
	check(locked.dropper_peer == DROPPER, "the lock names the dropper")
	check(locked.blocked_for(DROPPER), "the dropper is the only blocked collector")
	check(not locked.blocked_for(8), "another collector is never blocked")

	var refused := _loot.quick_loot(locked, DROPPER)
	check(not bool(refused.get("ok", true)), "the dropper cannot take back their own drop")
	check(stash.pooled_count("dagger_ironwood") == 0, "the refused pick keeps the stash clean")
	check(not locked.collected and locked.get_parent() == _field,
		"the blocked drop stays on the ground")

	var other := _loot.quick_loot(locked, 8)
	check(bool(other.get("ok", false)), "a second collector takes the locked drop at once")
	check(stash.pooled_count("dagger_ironwood") == 1, "that piece reaches the shared stash")

	var cooldown := _loot.spawn("club_makeshift", Vector3(14.0, 0.0, 0.0), false, DROPPER)
	check(cooldown != null, "a second disarmed drop exists")
	if cooldown == null:
		return
	var early := _loot.quick_loot(cooldown, DROPPER)
	check(not bool(early.get("ok", true)), "the lock holds while it is fresh")
	await create_timer(PickupScript.ARM_DELAY + 0.4).timeout
	check(cooldown.armed, "the lock expires on its own")
	check(not cooldown.blocked_for(DROPPER), "the dropper is no longer blocked")
	var retake := _loot.quick_loot(cooldown, DROPPER)
	check(bool(retake.get("ok", false)), "the dropper may take the piece back once the lock lifts")
	check(stash.pooled_count("club_makeshift") == 1, "the recovered piece is in the stash")

# --- no survivors ----------------------------------------------------------

func check_no_survivors() -> void:
	var stash: WarbandStash = _warband.stash
	var before := stash.pooled_total()
	var result := _loot.sweep([])
	check(not bool(result.get("ok", true)), "a battle with no survivors gathers nothing")
	check(int(result.get("collected", -1)) == 0, "the empty sweep collects nothing")
	check((result.get("item_ids", []) as Array).is_empty(), "the empty sweep names no items")
	check(int(result.get("skipped", -1)) == 4,
		"all four drops are reported left behind, got %d" % int(result.get("skipped", -1)))
	check(str(result.get("message", "")).contains("No survivors"),
		"the result says why, got %s" % str(result.get("message", "")))
	check(stash.pooled_total() == before, "the stash is untouched by an empty sweep")
	for item_id in _drops:
		if item_id == QUICK_TAKE:
			continue
		var pickup: WarbandPickup = _drops[item_id]
		check(is_instance_valid(pickup) and not pickup.collected and pickup.get_parent() == _field,
			"%s stays where it fell" % item_id)

# --- the sweep -------------------------------------------------------------

func check_sweep() -> void:
	var stash: WarbandStash = _warband.stash
	var merc_id: int = _warband.add_mercenary("Looter")
	stash.add("armor_makeshift_feet", 1)
	var worn: Dictionary = _warband.equip_merc(merc_id, "feet", "armor_makeshift_feet")
	check(bool(worn.get("ok", false)), "the looter wears a piece before the sweep")

	var survivor := Node3D.new()
	survivor.name = "Survivor"
	root.add_child(survivor)
	survivor.global_position = Vector3(6.0, 0.0, 0.0)
	var far := _loot.spawn("dagger_iron", Vector3(500.0, 0.0, 0.0))
	check(far != null, "a drop far off the battlefield exists")

	var retired: Array[int] = []
	_loot.drop_taken.connect(func(id: int) -> void: retired.append(id))
	var result := _loot.sweep([survivor])
	check(bool(result.get("ok", false)), "a sweep with a survivor standing succeeds")
	check(int(result.get("collected", 0)) == 4,
		"the sweep gathers the remaining four, got %d" % int(result.get("collected", 0)))
	check(retired.size() == 4 and not retired.has(far.drop_id),
		"a sweep tells guests exactly which four physical copies left")
	var expected: Array[String] = []
	for item_id in DROP_IDS:
		if item_id != QUICK_TAKE:
			expected.append(item_id)
	expected.sort()
	var got: Array = result.get("item_ids", [])
	var names_ok := got.size() == expected.size()
	for item_id in expected:
		if not item_id in got:
			names_ok = false
	check(names_ok, "the sweep names exactly the four drops, got %s" % str(got))
	check(int(result.get("skipped", 0)) == 1, "the drop 500 m away is out of reach")
	check(far != null and not far.collected and far.get_parent() == _field,
		"the unreachable drop stays in the world")
	check(stash.pooled_count("dagger_iron") == 0, "an unreachable drop never enters the stash")

	for item_id in DROP_IDS:
		check(stash.pooled_count(item_id) == 1, "%s reached the shared stash exactly once" % item_id)
	# axe_makeshift + dagger_ironwood + sword_makeshift from the manual picks, the
	# four swept pieces, and the worn boots are out of the pool.
	check(stash.pooled_total() == 7, "seven pooled pieces after the sweep, got %d" % stash.pooled_total())

	var expected_value := 0
	for item_id in ["axe_makeshift", "dagger_ironwood", "club_makeshift", "bow_long",
			"sword_great", "shield_tower", "focus_skull_death"]:
		expected_value += StashScript.value_of(item_id)
	check(_loot.battlefield_value() == expected_value,
		"the battlefield report values the haul by the stash rule, got %d of %d" % [
			_loot.battlefield_value(), expected_value])
	check(_loot.describe().begins_with("drops=1"),
		"only the unreachable drop is still lying there, got %s" % _loot.describe())

	var rows := stash.rows(_warband.roster)
	check(rows.size() == 8, "seven pooled ids plus the worn piece, got %d" % rows.size())
	var present := {}
	for row in rows:
		present[str(row["item_id"])] = true
	for item_id in DROP_IDS:
		check(present.has(item_id), "%s is a row after the sweep" % item_id)
	check(str(rows[0]["item_id"]) == "bow_long",
		"the most valuable piece is the first row, got %s" % str(rows[0].get("item_id", "")))
	check(int(rows[0]["value"]) == StashScript.value_of("bow_long"),
		"the first row is valued at the longbow's price")
	var descending := true
	for index in range(1, rows.size()):
		if int(rows[index - 1]["value"]) < int(rows[index]["value"]):
			descending = false
	check(descending, "swept rows come back sorted by value, highest first")
	var consistent := true
	for row in rows:
		if int(row["pooled"]) + (row["worn"] as Array).size() != int(row["total"]):
			consistent = false
	check(consistent, "pooled plus worn equals total on every row")

	var worn_row := _row_of(rows, "armor_makeshift_feet")
	check(not worn_row.is_empty(), "the worn piece keeps its row after the sweep")
	check(int(worn_row.get("pooled", -1)) == 0 and int(worn_row.get("total", -1)) == 1,
		"the worn piece is counted once, not pooled and not lost")
	var tags: Array = worn_row.get("tags", [])
	check(tags.size() == 1 and str(tags[0]) == "Looter Boots",
		"the equipped tag survives the sweep, got %s" % str(tags))

	var swept: Array = []
	for item_id in DROP_IDS:
		if item_id != QUICK_TAKE:
			swept.append(_drops[item_id])
	await process_frame
	for pickup in swept:
		check(not is_instance_valid(pickup), "the sweep freed the drop node")

	survivor.queue_free()

# --- the stash is infinite -------------------------------------------------

func check_infinite_stash() -> void:
	_warband.reset_state()
	var stash: WarbandStash = _warband.stash
	stash.add("club_makeshift", 1000)
	check(stash.pooled_count("club_makeshift") == 1000, "a thousand copies of one id are stored")
	var rows := stash.rows(_warband.roster)
	check(rows.size() == 1, "a thousand copies are one row, got %d" % rows.size())
	if rows.size() == 1:
		check(int(rows[0]["total"]) == 1000, "that row counts all thousand, got %d" % int(rows[0]["total"]))
		check(str(rows[0]["name"]) == str(StateScript.ITEMS["club_makeshift"]["name"]),
			"the row still reads its catalog name")
		check(int(rows[0]["value"]) == StashScript.value_of("club_makeshift"),
			"the row still reads its value")

	var ids: Array[String] = []
	for item_id in StateScript.ITEMS:
		ids.append(str(item_id))
	ids.sort()
	var added := 0
	while added < 500:
		stash.add(ids[added % ids.size()], 1)
		added += 1
	check(stash.pooled_total() == 1500,
		"1000 + 500 pieces are stored together, got %d" % stash.pooled_total())
	check(stash.pooled_ids().size() == ids.size(), "every catalog id is pooled")

	rows = stash.rows(_warband.roster)
	check(rows.size() == ids.size(), "one row per distinct id, got %d of %d" % [rows.size(), ids.size()])
	var total := 0
	var readable := true
	var descending := true
	for index in range(rows.size()):
		total += int(rows[index]["total"])
		if str(rows[index]["name"]).is_empty() or str(rows[index]["category"]).is_empty():
			readable = false
		if index > 0 and int(rows[index - 1]["value"]) < int(rows[index]["value"]):
			descending = false
	check(total == 1500, "the rows account for every piece, got %d" % total)
	check(readable, "every one of the %d rows has a name and a category" % rows.size())
	check(descending, "1500 pieces come back value-sorted, highest first")
	check(int(rows[0]["value"]) == StashScript.value_of("bow_long"),
		"the longbow leads the sorted stash, got %s" % str(rows[0].get("item_id", "")))
	check(int(_row_of(rows, "club_makeshift").get("total", 0)) > 1000,
		"the thousand-copy row grew with the mix instead of capping")

# --- seven pieces, seven slots --------------------------------------------

func check_seven_slot_kit() -> void:
	_warband.reset_state()
	var stash: WarbandStash = _warband.stash
	var candidates := _slot_candidates()
	var main_id := _first_of_category(candidates.get("main", []), "1h")
	var off_id := _first_of_category(candidates.get("off", []), "shield")
	check(not main_id.is_empty() and not off_id.is_empty(),
		"a one-hander and a shield can be worn together")
	var kit := {
		"head": _first(candidates, "head"),
		"chest": _first(candidates, "chest"),
		"hands": _first(candidates, "hands"),
		"legs": _first(candidates, "legs"),
		"feet": _first(candidates, "feet"),
		"main": main_id,
		"off": off_id,
	}
	check(not candidates.has("neck") and not candidates.has("ring1"),
		"the catalog has nothing for a neck or a ring")

	var merc_id: int = _warband.add_mercenary("Full Kit")
	for slot in Rules.SLOTS:
		var item_id := str(kit[slot])
		stash.add(item_id, 1)
		var result: Dictionary = _warband.equip_merc(merc_id, slot, item_id)
		check(bool(result.get("ok", false)), "%s fits the %s slot" % [item_id, slot])

	var worn: Dictionary = _warband.roster.equipped_of(merc_id)
	var filled := 0
	for slot in Rules.SLOTS:
		if not str(worn.get(slot, "")).is_empty():
			filled += 1
	check(filled == 7, "all seven slots are filled at once, got %d" % filled)
	check(str(worn.get("main", "")) == main_id and str(worn.get("off", "")) == off_id,
		"the hands hold the one-hander and the shield together")

	var rows := stash.rows(_warband.roster)
	var tagged := 0
	for row in rows:
		if int(row["total"]) == 1 and (row["tags"] as Array).size() == 1:
			tagged += 1
	check(rows.size() == 7 and tagged == 7,
		"seven worn pieces are seven tagged rows, got %d rows / %d tagged" % [rows.size(), tagged])

# --- helpers ---------------------------------------------------------------

## slot -> every catalog id legal in that slot, in catalog order. The single
## source of truth for "is the gear vocabulary complete".
func _slot_candidates() -> Dictionary:
	var out := {}
	for slot in Rules.SLOTS:
		out[slot] = []
	for item_id in StateScript.ITEMS:
		var item: Dictionary = StateScript.ITEMS[item_id]
		for slot in Rules.SLOTS:
			if Rules.allowed(item, slot):
				(out[slot] as Array).append(str(item_id))
	return out

func _first(candidates: Dictionary, slot: String) -> String:
	var ids: Array = candidates.get(slot, [])
	return "" if ids.is_empty() else str(ids[0])

func _first_of_category(ids: Array, category: String) -> String:
	for item_id in ids:
		if str(StateScript.ITEMS[item_id].get("category", "")) == category:
			return str(item_id)
	return ""

func _row_of(rows: Array, item_id: String) -> Dictionary:
	for row in rows:
		if str(row["item_id"]) == item_id:
			return row
	return {}

func _has_mesh(pickup: WarbandPickup) -> bool:
	for child in pickup.get_children():
		if child is MeshInstance3D and (child as MeshInstance3D).mesh != null:
			return true
	return false

## How far above the drop's own origin its highest part stands.
func _tallest_part(pickup: WarbandPickup) -> float:
	var top := 0.0
	for child in pickup.get_children():
		if child is MeshInstance3D:
			for vertex in child.mesh.get_faces():
				top = maxf(top, (child.global_transform * vertex).y - pickup.global_position.y)
	return top


func _part_transform(pickup: WarbandPickup) -> Transform3D:
	for child in pickup.get_children():
		if child is Node3D and not (child is Label3D):
			return (child as Node3D).global_transform
	return pickup.global_transform


func _frames(count: int) -> void:
	for _i in count:
		await physics_frame
