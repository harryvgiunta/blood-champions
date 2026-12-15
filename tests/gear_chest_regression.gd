extends SceneTree
## Real Gear chests, physical aiming, explicit equipment and a one-shot ground return.
## Optional rendered proof: IRONWOOD_GEAR_PROOF=<directory>, with mouse capture off.

const World = preload("res://scenes/warband_world.tscn")
const Aim = preload("res://tools/reward_aim_driver.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const Armor = preload("res://scripts/armor_data.gd")
const Loot = preload("res://scripts/roguelite/armor_loot.gd")
const State = preload("res://scripts/player_state.gd")
const Equipment = preload("res://scripts/equipment_rules.gd")
const Exhibits = preload("res://scripts/warband/armory_exhibits.gd")
const VISITOR := 901

var game
var director
var player
var body
var stranger
var paths: Array[String] = []
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("_execute")

func check(ok: bool, message: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		push_error("GEAR_CHEST_FAIL  " + message)
	return ok

func _execute() -> void:
	OS.set_environment("IRONWOOD_MOUSE_CAPTURE", "0")
	Aim.PointerGate.configure()
	Aim.PointerGate.preview_aim = true
	for singleton in ["PlayerState", "Warband", "Roguelite"]:
		var store = root.get_node(singleton)
		var path := "user://gear_chest_%d_%s.json" % [OS.get_process_id(), singleton]
		paths.append(path)
		store.save_path = path
		if singleton == "Warband": store.reset_state()
		else: store.reset(false)
	var flow = root.get_node("GameFlow")
	flow.active = false
	flow.world_start = "town"
	game = World.instantiate()
	root.add_child(game)
	current_scene = game
	for frame in 100:
		if is_instance_valid(game.controller) and is_instance_valid(game.controller.active_body()): break
		await physics_frame
	director = game.roguelite
	if check(is_instance_valid(game.controller.active_body()) and director.start_run().ok, "the champion enters a real expedition"):
		player = director.players[1]
		body = player.body
		director.admin_kill_all()
		director.tick(0.2)
		var visitor := int(game.warband.enlist_player("Gear witness"))
		game.spawn_peer(VISITOR, visitor)
		director.peer_field_ready(VISITOR)
		stranger = game.controller.body_for_peer(VISITOR)
		# These upgrades enlarge ordinary drafts and preserve their leftovers,
		# but must not turn a Gear chest into more than three offers / one grant.
		player.take_mod("big_chests")
		player.take_mod("faulty_chests")
		for index in Mods.PAYOUT_BY_TIER.size():
			await _chest(str(Mods.PAYOUT_BY_TIER.keys()[index]), index)
	game.queue_free()
	await process_frame
	for path in paths:
		if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	Aim.PointerGate.preview_aim = false
	print("GEAR_CHEST_REGRESSION checks=", checks, " failures=", failures)
	quit(int(failures != 0))

func _inventory() -> Array:
	return [player.inventory_snapshot(), game.warband.pack_of(player.player_id).counts().duplicate(),
		game.warband.roster.equipped_of(player.player_id).duplicate(), player.engine.stacks.duplicate(),
		director._worn_armor(player), str(body.rig.held_main_id), str(body.rig.held_off_id)]

func _total_gear() -> int:
	var total: int = player.packed_armor.size() + player.armor.size()
	for count in game.warband.pack_of(player.player_id).counts().values(): total += int(count)
	for slot in Equipment.SLOTS:
		if not game.warband.roster.find(player.player_id).equipped[slot].is_empty() and not game.warband.is_armory_issue(player.player_id, slot):
			total += 1
	return total + game.pickups.size()

func _chest(tier: String, chosen_index: int) -> void:
	var hud = game.roguelite_hud
	hud.close_all()
	game.paperdoll.close()
	var at: Vector3 = director.stage.reward_point(0, 1, 8.0)
	var before := _inventory()
	var chest: Node3D = director._stand_reward_chest(Mods.promise(Mods.CHEST_GEAR, tier), 1, at)
	var serial := int(chest.get_meta("serial"))
	var payload: Dictionary = Props.payload_of(chest)
	var offers: Array = director._offers_for(serial, 1)
	if not check(offers.size() == 3 and payload.get("offer_kind") == "gear", tier + " stands exactly three Gear offers"): return
	var descriptors: Dictionary = payload.gear.duplicate(true)
	check(_inventory() == before, "standing a chest rolls but grants nothing")
	check(descriptors.size() == 3 and offers[0] != offers[1] and offers[1] != offers[2], "three distinct stable identities belong to the chest")
	check(str(descriptors[offers[0]].slot) in Armor.SLOTS and str(descriptors[offers[1]].slot) in Armor.SLOTS
		and descriptors[offers[0]].slot != descriptors[offers[1]].slot and str(descriptors[offers[2]].slot) in ["ring", "neck"],
		"two distinct armor slots and a jewel leave both hands alone")
	var wire: Dictionary = bytes_to_var(var_to_bytes(payload))
	check(director.offers_of(wire, 1) == offers and wire.gear == descriptors, "wire snapshots preserve all offer identities and complete pieces")
	for id: String in offers:
		var piece: Dictionary = descriptors[id]
		var item: Dictionary = State.ITEMS[piece.item_id]
		check(piece.uid == id and item.slot == piece.slot and item.category in ["armor", "jewelry"], "no hand item can enter the deal")
		check(int(piece.level) == director.level and not piece.stats.is_empty(), "every choice has a level and rolled stats")
		check(Loot.rarity_of(piece) == tier, "armor and jewelry retain the grade of the chest, even with an extra stat")
		if piece.slot in Armor.SLOTS:
			check(Loot.quality_rank(int(piece.set)) >= mini(5, Loot.quality_rank(int(director._worn_armor(player)[piece.slot])) + Mods.tier_rank(tier)), "tier raises armor quality, not quantity")
	body.teleport_to(at + Vector3.BACK * 2.6, 0.0)
	game.controller.camera_rig.follow(body, true)
	Aim.face(game, 0.0, 0.12)
	stranger.teleport_to(at + Vector3.RIGHT * 2.0, 0.0)
	check(not director.choose_draft(1, serial, chosen_index, str(offers[chosen_index])).ok, "choosing before opening is refused")
	director._open_chest(serial, stranger)
	check(not director._chest_paid.get(serial, {}).has(VISITOR) and director._offers_for(serial, VISITOR).is_empty()
		and not director.choose_draft(VISITOR, serial, 0, str(offers[0])).ok, "another owner cannot open, inspect as their own, or claim the chest")
	stranger.teleport_to(at + Vector3.RIGHT * 12.0, 0.0)
	var gold_before := int(director.gold())
	director._open_chest(serial, body)
	var paid_gold := int(director.gold())
	check(paid_gold > gold_before and _inventory() == before, "opening pays gold but grants no item or active stats")
	check(director._owed_chests.has(serial) and not director._users.get(serial, {}).has(1), "the choice still holds its exit obligation")
	await create_timer(0.75).timeout
	if not check(hud.draft_count() == 3, "exactly three physical specimens rise from the live chest"): return
	for index in 3:
		var exhibit = hud._draft.exhibits[index]
		var sample: Node3D = exhibit.get_node("Specimen")
		var piece: Dictionary = descriptors[offers[index]]
		var catalog: Node3D = Exhibits.build(piece.item_id)
		var meshes: Array = []
		if catalog is MeshInstance3D: meshes.append(catalog.mesh)
		for part: MeshInstance3D in catalog.find_children("*", "MeshInstance3D", true, false): meshes.append(part.mesh)
		var actual := sample.find_children("*", "MeshInstance3D", true, false)
		var genuine := not actual.is_empty()
		for part: MeshInstance3D in actual: genuine = genuine and meshes.has(part.mesh)
		check(genuine and sample.is_visible_in_tree() and exhibit.pick_box.has_volume(), "visible offer uses its actual equipment geometry, not a scroll or card")
		catalog.free()
		if not check(await Aim.aim(game, index), "the live camera can aim at each Gear specimen"): return
		var reading := ""
		for label: Label3D in exhibit.detail.find_children("*", "Label3D", true, false): reading += label.text + " "
		check(reading.contains(str(piece.name)) and reading.contains(Equipment.slot_label(piece.slot))
			and reading.contains("LV %d" % int(piece.level)) and not reading.contains("RANK "), "gear labels show name, dedicated slot and level, not fake mod ranks")
		for bonus in Loot.GearStats.lines(piece.stats):
			check(reading.replace("\n", " ").contains(bonus), "the inscription quotes each exact stat before claiming")
		if index == chosen_index: await _capture("gear-" + tier)
	Aim.key(game, KEY_ESCAPE)
	check(hud.draft_count() == 0 and _inventory() == before and director.prop_for_serial(serial) == chest, "cancel closes the choice without granting or spending it")
	director._open_chest(serial, body)
	check(director._offers_for(serial, 1) == offers and Props.payload_of(chest).gear == descriptors
		and int(director.gold()) == paid_gold and _inventory() == before, "reopening preserves the same pieces and pays nothing again")
	check(not director.choose_draft(1, serial, 0, str(offers[1])).ok and _inventory() == before, "a stale index/identity pair cannot grant its new neighbor")
	body.teleport_to(at + Vector3.BACK * 7.0, 0.0)
	check(not director.choose_draft(1, serial, chosen_index, str(offers[chosen_index])).ok and _inventory() == before, "walking away cannot remotely claim the gear")
	body.teleport_to(at + Vector3.BACK * 2.6, 0.0)
	game.controller.camera_rig.follow(body, true)
	hud.close_all()
	director._open_chest(serial, body)
	await create_timer(0.75).timeout
	if not check(await Aim.aim(game, chosen_index), "the intended choice is under the real aiming ray"): return
	var chosen: Dictionary = descriptors[offers[chosen_index]]
	var total := _total_gear()
	var packed: Dictionary = player.packed_armor.duplicate(true)
	var pack: Dictionary = game.warband.pack_of(player.player_id).counts().duplicate()
	var worn: Dictionary = player.armor.duplicate(true)
	var props_before: int = director._props.size()
	Aim.key(game, KEY_R)
	check(director.prop_for_serial(serial) == null and not director._owed_chests.has(serial), "one confirmed choice spends and releases its chest")
	check(_total_gear() == total + 1 and director._props.size() == props_before - 1, "one grant only, with no random bonus or Faulty Chests leftovers")
	check(player.packed_armor == packed and game.warband.pack_of(player.player_id).counts() == pack,
		"picking a reward leaves carried spares untouched")
	worn[chosen.slot] = chosen
	check(player.armor == worn and player.engine.gear_stats == Loot.GearStats.total(worn), "the chosen piece is active immediately")
	check(player.engine.stacks == before[3] and body.rig.held_main_id == before[5]
		and body.rig.held_off_id == before[6], "claiming gear never changes upgrade ranks or hands")
	if chosen.slot in Armor.SLOTS:
		check(body.rig.armor_piece(chosen.slot) == int(chosen.set), "the chosen armor is visible on the rig")
	else:
		check(not director.collect_inventory_drop(1, chosen.item_id, {}).ok and player.armor_piece(chosen.slot) == chosen,
			"a bare catalog ID cannot displace an owned jewel")
	var claimed := _inventory()
	check(not director.choose_draft(1, serial, chosen_index, str(chosen.uid)).ok and _inventory() == claimed, "a duplicate choice cannot grant twice")
	hud.close_all()
	if chosen_index != 1 and player.armor_piece(chosen.slot) == chosen: await _equip_and_drop(chosen)

func _equip_and_drop(piece: Dictionary) -> void:
	var sheet = game.paperdoll
	if not check(game.inventory_action("unequip", "run_worn", piece.slot, piece.uid).ok,
		"the newly equipped reward can be put away for manual inspection"): return
	sheet.open(player.player_id)
	await process_frame
	await process_frame
	if not check(sheet.run_pack_rows.has(piece.uid) and sheet.slot_rows.has("neck") and sheet.slot_rows.has("ring"),
		"the carried reward and both jewelry slots are accessible during the run"): return
	var tile: Control = sheet.run_pack_rows[piece.uid]
	tile.grab_focus()
	sheet._shelves.ensure_control_visible(tile)
	await process_frame
	var slot := str(piece.slot)
	check(not director.inventory_action(1, "equip", "run_pack", piece.uid, "stale-slot").ok
		and player.packed_armor.has(piece.uid), "explicit equip also refuses a stale expected slot identity")
	await _capture("gear-inventory-carried-" + slot)
	_click(sheet.action_buttons.equip, MOUSE_BUTTON_LEFT)
	check(player.armor_piece(slot) == piece and not player.packed_armor.has(piece.uid)
		and player.engine.gear_stats == Loot.GearStats.total(player.armor), "the explicit Equip button restores one copy of the stats")
	check(sheet.slot_rows[slot].run_piece == piece, "the worn inventory slot displays the equipped instance")
	await process_frame
	await process_frame
	var worn_tile: Control = sheet.slot_rows[slot].button
	worn_tile.grab_focus()
	sheet._shelves.ensure_control_visible(worn_tile)
	await process_frame
	_click(worn_tile, MOUSE_BUTTON_RIGHT)
	check(player.armor_piece(slot).is_empty() and not player.packed_armor.has(piece.uid), "right-click removes the owned worn instance rather than silently packing it")
	var drop = null
	var copies := 0
	for candidate in game.pickups:
		if candidate.run_payload.get("piece", {}).get("uid") == piece.uid:
			drop = candidate
			copies += 1
	if not check(copies == 1 and drop != null, "right-click creates exactly one real ground pickup for the same piece"): return
	check(not game.inventory_for_peer(1, "drop", "run_worn", slot, piece.uid).ok, "replaying the old worn identity cannot drop another copy")
	check(game.loot.quick_loot(drop, 1).ok and not game.loot.quick_loot(drop, 1).ok
		and player.armor_piece(slot) == piece and not player.packed_armor.has(piece.uid),
		"the ground instance refills the slot and can be collected only once")
	await _capture("gear-inventory-refilled-" + slot)
	sheet.close()

func _click(control: Control, button: MouseButton) -> void:
	var point := control.get_global_rect().get_center()
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button
		event.pressed = down
		event.position = point
		game.get_viewport().push_input(event, true)

func _capture(view: String) -> void:
	var folder := OS.get_environment("IRONWOOD_GEAR_PROOF")
	if folder.is_empty() or DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(folder)
	check(root.get_texture().get_image().save_png(folder.path_join(view + ".png")) == OK, "saved rendered Gear proof: " + view)
