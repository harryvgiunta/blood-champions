extends SceneTree
## Real battlefield pickups, personal ownership, catalog models and worn slots.

const Contracts = preload("res://scripts/warband/warband_contracts.gd")
const Rules = preload("res://scripts/equipment_rules.gd")
const StateScript = preload("res://scripts/player_state.gd")
const LootScript = preload("res://scripts/warband/loot_vacuum.gd")
const PickupScript = preload("res://scripts/warband/warband_pickup.gd")
const GearDropScript = preload("res://scripts/warband/gear_drop.gd")
const Shield = preload("res://scripts/shield.gd")

const TEST_SAVE := "user://personal_loot_state.json"

const DROP_IDS := ["bow_long", "sword_great", "shield_tower", "focus_skull_death", "axe_makeshift"]
const QUICK_TAKE := "axe_makeshift"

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
		print("PERSONAL_LOOT_FAIL  ", message)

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
	var owner: int = warband.ensure_host_player()
	warband.enter_field(owner)
	_loot.collector_owner = func(peer: int) -> int: return owner if peer == 1 else -1

	check_drops_and_quick_loot()
	check_catalog_models()
	await check_gear_drop()
	check_unclaimed_drops()
	check_seven_slot_kit()

	_remove_test_save()
	print("PERSONAL_LOOT_REGRESSION checks=", checks, " failures=", failures)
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

## A physical drop swaps places with the owned piece in its slot.
func check_gear_drop() -> void:
	var player_id: int = _warband.ensure_host_player()
	_warband.grant_gear(player_id, "hatchet_makeshift")
	_warband.equip_player(player_id, "main", "hatchet_makeshift")

	var body := Vector3(6.0, 0.0, 6.0)
	var at: Vector3 = GearDropScript.drop_point(body, Vector3.FORWARD, 0.55)
	check(at.z < body.z - 0.5 and absf(at.y - body.y) < 0.001,
		"the piece lands in front of the body, on its own ground (%s)" % str(at))
	var field := Node3D.new()
	field.name = "DropField"
	root.add_child(field)
	var vacuum = LootScript.new()
	vacuum.name = "DropLoot"
	root.add_child(vacuum)
	vacuum.setup(_warband, field)
	vacuum.collector_owner = func(peer: int) -> int: return player_id if peer == 1 else -1
	# A mob's drop, not a player's: the same piece, put in the dirt on purpose.
	var drop := vacuum.spawn("sword_arming", at)
	check(drop != null and is_instance_valid(drop), "the dropped blade is a real node")
	if drop == null:
		return
	check(str(drop.item_id) == "sword_arming", "it keeps the catalog id it was held by")
	await _frames(2) # Let the one placement tick run before comparing resting poses.
	var tall := _tallest_part(drop)
	check(tall <= 0.25, "every part of the drop lies on the ground (%.2f m tall)" % tall)
	var first: Transform3D = _part_transform(drop)
	await _frames(4)
	var later: Transform3D = _part_transform(drop)
	check(first.is_equal_approx(later), "a drop does not spin, bob or float while it lies there")

	# The round trip a player makes with `K`: the piece walks back out of the world
	# and into the warband's hands.
	var back: Dictionary = vacuum.quick_loot(drop, 1)
	check(back.ok and _warband.roster.equipped_of(player_id).main == "sword_arming",
		"taking the sword equips it in place of the hatchet")
	check(not vacuum.quick_loot(drop, 1).ok and not _warband.pack_of(player_id).owns("sword_arming")
		and vacuum.pickups().size() == 1 and vacuum.pickups()[0].item_id == "hatchet_makeshift"
		and vacuum.pickups()[0].global_position == at, "only the replaced hatchet is on the ground")
	var pack = _warband.pack_of(player_id)
	var spare: int = pack.add("sword_arming")
	var duplicate := vacuum.spawn("sword_arming", at)
	check(vacuum.quick_loot(duplicate, 1).ok and pack.has_serial("sword_arming", spare)
		and vacuum.pickups().size() == 2 and vacuum.pickups()[1].item_id == "sword_arming",
		"same-name gear still exchanges one copy without consuming a spare")
	check(vacuum.quick_loot(vacuum.spawn("shield_wood", at), 1).ok and _warband.roster.equipped_of(player_id).off == "shield_wood",
		"an empty offhand fills immediately")
	check(vacuum.quick_loot(vacuum.spawn("sword_great", at), 1).ok and _warband.roster.equipped_of(player_id).off.is_empty()
		and vacuum.pickups().size() == 4 and vacuum.pickups()[2].item_id == "sword_arming" and vacuum.pickups()[3].item_id == "shield_wood",
		"a two-handed pickup grounds both owned hand items")
	check(vacuum.quick_loot(vacuum.pickups()[3], 1).ok and _warband.roster.equipped_of(player_id).main.is_empty()
		and _warband.roster.equipped_of(player_id).off == "shield_wood" and vacuum.pickups().back().item_id == "sword_great",
		"an offhand pickup puts down the incompatible two-handed item")
	await _check_deck_contacts(field, vacuum)

	check(StateScript.ITEMS.has("bandage_linen"), "the catalog carries a linen bandage")
	check(str(StateScript.ITEMS["bandage_linen"].get("category", "")) == "misc",
		"a bandage is not a worn slot")
	check(Rules.auto_slot(StateScript.ITEMS["bandage_linen"], {}).is_empty(),
		"and no hand or armour slot will ever take one")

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
		if StateScript.ITEMS[id].category == "jewelry":
			var owner: int = _warband.host_player_id
			check(not _warband.grant_gear(owner, id).ok and not _warband.pickup_gear(owner, id).ok
				and not _warband.pack_of(owner).owns(id), id + ": no ordinary copy without a rolled payload")
			a.setup(id, "", "run_armor")
		else:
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
		check(pickup.label_text() == str(StateScript.ITEMS[item_id]["name"]),
			"%s can name itself when focused" % item_id)
		check(_has_mesh(pickup), "%s has a visible mesh" % item_id)
		check(pickup.find_children("*", "Label3D", true, false).is_empty(),
			"%s does not advertise a permanent label" % item_id)
	check(_loot.describe().begins_with("drops=5"),
		"the vacuum sees all five drops, got %s" % _loot.describe())

	var pack = _warband.pack_of(_warband.ensure_host_player())
	var take: WarbandPickup = _drops[QUICK_TAKE]
	var taken_ids: Array[String] = []
	take.taken.connect(func(picked: WarbandPickup) -> void: taken_ids.append(picked.item_id))
	var changes := [0]
	_warband.changed.connect(func() -> void: changes[0] += 1)
	var result := _loot.quick_loot(take, 1)
	check(bool(result.get("ok", false)), "a human quick-loots the drop under the crosshair")
	check(str(result.get("item_id", "")) == QUICK_TAKE, "the pick names the piece")
	check(not pack.owns(QUICK_TAKE) and _warband.roster.equipped_of(_warband.host_player_id).main == QUICK_TAKE
		and _loot.pickups().size() == DROP_IDS.size() - 1, "the pickup replaces the issued bow without creating a tradable loan")
	check(take.collected, "the drop reports itself taken")
	check(take.get_parent() == null and not take.is_inside_tree(), "the drop left the world")
	check(taken_ids.size() == 1 and taken_ids[0] == QUICK_TAKE,
		"the drop announces its one take, got %s" % str(taken_ids))
	check(changes[0] == 1, "the pick notifies the warband once, got %d" % int(changes[0]))

	var again := _loot.quick_loot(take, 2)
	check(not bool(again.get("ok", true)), "a second pick of the same node is refused")
	check(str(again.get("message", "")).contains("already"),
		"the refusal explains itself, got %s" % str(again.get("message", "")))
	check(not pack.owns(QUICK_TAKE) and _loot.pickups().size() == DROP_IDS.size() - 1, "a refused pick pays nothing")
	check(taken_ids.size() == 1 and changes[0] == 1, "a refused pick announces nothing")

func check_unclaimed_drops() -> void:
	for id in DROP_IDS:
		if id == QUICK_TAKE:
			continue
		var drop: WarbandPickup = _drops[id]
		check(not _loot.quick_loot(drop, 1127).ok and drop.is_inside_tree() and not drop.collected,
			"an unknown peer cannot remove %s or credit the host" % id)
		check(_warband.pack_of(_warband.ensure_host_player()).count(id) == 0,
			"an unclaimed drop never enters anyone's pack")

# --- seven pieces, seven slots --------------------------------------------

func check_seven_slot_kit() -> void:
	_warband.reset_state()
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

	var player_id: int = _warband.ensure_host_player()
	_warband.enter_field(player_id)
	for slot in Rules.SLOTS:
		var item_id := str(kit[slot])
		_warband.grant_gear(player_id, item_id)
		var result: Dictionary = _warband.equip_player(player_id, slot, item_id)
		check(bool(result.get("ok", false)), "%s fits the %s slot" % [item_id, slot])

	var worn: Dictionary = _warband.roster.equipped_of(player_id)
	var filled := 0
	for slot in Rules.SLOTS:
		if not str(worn.get(slot, "")).is_empty():
			filled += 1
	check(filled == 7, "all seven slots are filled at once, got %d" % filled)
	check(str(worn.get("main", "")) == main_id and str(worn.get("off", "")) == off_id,
		"the hands hold the one-hander and the shield together")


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
