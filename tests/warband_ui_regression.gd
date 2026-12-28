extends SceneTree
## Exercise the shipped inventory, its authoritative actions and the actual rendered viewport.
const Rules = preload("res://scripts/ability_rules.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const State = preload("res://scripts/player_state.gd")
const Art = preload("res://scripts/ui/inventory_art.gd")
const Skills = preload("res://scripts/skills/skill_rules.gd")
const Equipment = preload("res://scripts/equipment_rules.gd")
const GROUPS := ["DAMAGE MODS", "ABILITIES", "UPGRADES", "GEAR"]
var game
var sheet
var who: int
var failures := 0
var checks := 0
var paths := PackedStringArray()
var capture_dir := "user://inventory-captures"

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		push_error("WARBAND_UI_FAIL  " + message)
	return ok

func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="): capture_dir = arg.trim_prefix("--capture-dir=")
	for singleton in ["PlayerState", "Warband", "Roguelite"]:
		var store = root.get_node(singleton)
		var path := "user://personal_inventory_%d_%s.json" % [OS.get_process_id(), singleton]
		paths.append(path)
		store.save_path = path
		if singleton == "Warband": store.reset_state()
		else: store.reset(false)
	var flow = root.get_node("GameFlow")
	flow.active = false
	flow.world_start = "town"
	game = load("res://scenes/warband_world.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	for frame in 100:
		if is_instance_valid(game.controller) and is_instance_valid(game.controller.active_body()): break
		await physics_frame
	if check(is_instance_valid(game.controller) and is_instance_valid(game.controller.active_body()), "local champion is present"):
		who = game.controller.player_for_peer(1)
		sheet = game.paperdoll
		if DisplayServer.get_name() != "headless": root.warp_mouse(Vector2(2, 2))
		_check_art()
		await _personal_gear()
		await _categories_and_details()
	game.queue_free()
	await process_frame
	for path in paths:
		if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("WARBAND_UI_REGRESSION checks=", checks, " failures=", failures)
	quit(int(failures != 0))

func _check_art() -> void:
	var missing := PackedStringArray()
	for id: String in State.ITEMS:
		if Art.item_icon(id) == null: missing.append(id)
	var used := {}
	for row in Mods.all():
		var icon := Art.mod_icon(row.id) as AtlasTexture
		if icon == null:
			missing.append(row.id)
			continue
		check(Rect2(Vector2.ZERO, icon.atlas.get_size()).encloses(icon.region) and icon.region.has_area(),
			"portrait lies inside the sheet: " + row.id)
		check(not used.has(icon.region), "inventory rewards have distinct portraits: " + row.id)
		used[icon.region] = true
	check(missing.is_empty(), "every collectible has an icon: " + ", ".join(missing))

func _layout() -> void:
	for frame in 3: await process_frame

func _words(parent: Node) -> String:
	var words := PackedStringArray()
	for label: Label in parent.find_children("*", "Label", true, false):
		if label.is_visible_in_tree(): words.append(label.text)
	return "\n".join(words)

func _action(tile: Button, verb: String) -> bool:
	tile.grab_focus()
	tile.pressed.emit()
	var action: Button = sheet.action_buttons[verb]
	if not check(action.is_visible_in_tree(), "%s is available for %s" % [verb, tile.accessibility_name]): return false
	action.pressed.emit()
	return true

func _right_click(tile: Button, selected_before: Button = null) -> void:
	await _layout()
	sheet._shelves.ensure_control_visible(tile)
	await _layout()
	if selected_before != null: selected_before.pressed.emit()
	var at := tile.get_global_rect().get_center()
	check(sheet._shelves.get_global_rect().has_point(at), "the right-click reaches a visible inventory tile")
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_RIGHT
		event.button_mask = MOUSE_BUTTON_MASK_RIGHT if pressed else 0
		event.pressed = pressed
		event.position = at
		event.global_position = at
		root.push_input(event, true)
		check(root.is_input_handled(), "inventory consumes right-button %s" % ("press" if pressed else "release"))
		check(int(game.controller._right_button) == 0, "right-clicking an inventory tile never starts a guard or offhand attack")
	await _layout()

func _pickup(id: String) -> bool:
	var actor = game.controller.active_body()
	var piece = game.spawn_pickup(id, actor.global_position)
	return check(piece != null and game.loot.quick_loot(piece, 1).ok, "a real world pickup collects " + id)

func _personal_gear() -> void:
	var pack = game.warband.pack_of(who)
	sheet.open(who)
	await _layout()
	var text := _words(sheet._shelves).split("\n")
	var index := -1
	for heading in GROUPS:
		var at := text.find(heading)
		check(at > index, "all four sections appear in reading order: " + str(heading))
		index = at
	var starter := Rules.primary_starter(game.controller.active_body().rig)
	check(sheet.ability_rows.has(starter) and sheet.slot_rows.main.item_id == "bow_twig", "starter and equipped weapon coexist on one screen")
	check(sheet.slot_rows.size() == Equipment.SLOTS.size(), "all seven worn slots remain distinct")
	for slot: String in Equipment.SLOTS:
		check(_words(sheet.slot_rows[slot].button.get_parent()).contains(Equipment.slot_label(slot)), "the worn slot has its plain label: " + slot)
	check(_words(sheet._column).contains("Right-click an owned item to drop it."), "the inventory explains its right-click drop gesture")
	var body = game.controller.active_body()
	check(not sheet._shelves.cells.has("skill:F") and not sheet._shelves.cells.has("skill:G"),
		"fresh characters show no unearned F/G skills before buying at a Lectern")
	body.skill_id = "throw"
	body.skill_f_id = "fan_of_knives"
	sheet.refresh()
	for binding: String in ["F", "G"]:
		var special: Button = sheet._shelves.cells.get("skill:" + binding)
		if not check(special != null and special.icon != null, "the inventory separates %s from the starter" % binding): return
		special.grab_focus()
		var id: String = body.skill_for(binding == "G")
		var interval: float = body.combat.skill_interval(binding == "G")
		check(sheet._detail._type.text.contains("[%s]" % binding) and not sheet._detail.actions.visible
			and sheet._detail._title.text == Skills.title(id) and sheet._hint.text.contains("Press " + binding)
			and sheet._detail._numbers.text.contains("Cooldown: %ss" % String.num(interval, 2))
			and sheet._detail._numbers.text.contains(Skills.growth(id)),
			"%s shows its own key, name, cooldown and growth without offering a sale" % binding)
	await _capture("equipped-skills")
	# Rebinding G alone must repaint its focused inspector, not merge with F.
	var previous: String = body.skill_f_id
	body.skill_f_id = body.skill_id
	sheet.refresh()
	check(sheet._shelves.cells["skill:G"].has_focus() and sheet._detail._title.text == Skills.title(body.skill_id)
		and sheet._detail._type.text.contains("[G]") and sheet._shelves.cells["skill:F"] != sheet._shelves.cells["skill:G"],
		"identical skills remain separately selectable and preserve G focus")
	body.skill_id = ""
	body.skill_f_id = ""
	sheet.refresh()
	var town_drops := _ground_count()
	var town_gear: Dictionary = game.warband.roster.equipped_of(who).duplicate()
	await _right_click(sheet.slot_rows.main.button)
	await _right_click(sheet.slot_rows.head.button)
	await _right_click(sheet.slot_rows.off.button)
	await _right_click(sheet._shelves._grids.damage.get_child(0))
	check(game.warband.roster.equipped_of(who) == town_gear and _ground_count() == town_drops,
		"town armory issue, restricted worn slots and empty category cannot be dropped")
	check(not game.warband.grant_gear(who, "armor_mail_chest").ok and pack.counts().is_empty(), "town cannot grant a wearable or keep field loot")
	sheet.close()
	if not check(game.roguelite.start_run().ok and not game.warband.is_in_town(who), "the run opens a real field inventory"): return
	sheet.open(who)
	var guest: int = game.warband.enlist_player("Visiting owner")
	game.warband.enter_field(guest)
	game.warband.grant_gear(guest, "staff_fire")
	for id in ["sword_short", "sword_great", "dagger_iron", "shield_buckler", "armor_mail_head"]:
		if not check(game.warband.grant_gear(who, id).ok, "stock the manual inventory with " + id): return
	if not check(sheet.pack_rows.has("sword_short") and not sheet.pack_rows.has("staff_fire"), "only the collector can see the carried copies"): return
	var sword: Button = sheet.pack_rows.sword_short
	sword.mouse_entered.emit()
	sword.pressed.emit()
	check(sheet.slot_rows.main.item_id == "bow_twig" and pack.count("sword_short") == 1, "inspecting a carried weapon never equips it")
	check(_words(sheet._detail).contains(State.ITEMS.sword_short.name) and _words(sheet._detail).contains(State.ITEMS.bow_twig.name)
		and sheet.action_buttons.equip.text == "Replace", "the inspector names both sides of the proposed replacement")
	var field_drops := _ground_count()
	await _right_click(sheet.slot_rows.main.button, sword)
	check(sheet.slot_rows.main.item_id == "bow_twig" and pack.count("sword_short") == 1 and _ground_count() == field_drops,
		"right-clicking an armory-issued weapon in the field does not drop it or the selected carried sword")
	await _layout()
	var row_before_equip: Rect2 = sheet._row.get_global_rect()
	var detail_before_equip: Rect2 = sheet._detail.get_global_rect()
	var shelves_before_equip: Rect2 = sheet._shelves.get_global_rect()
	if not _action(sword, "equip"): return
	await _layout()
	check(sheet._row.get_global_rect().is_equal_approx(row_before_equip)
		and sheet._detail.get_global_rect().is_equal_approx(detail_before_equip)
		and sheet._shelves.get_global_rect().is_equal_approx(shelves_before_equip),
		"equipping an item and showing status never resizes the inventory layout")
	if not _action(sheet.pack_rows.shield_buckler, "equip"): return
	check(sheet.slot_rows.main.item_id == "sword_short" and sheet.slot_rows.off.item_id == "shield_buckler", "explicit actions equip both legal slots")
	var dagger: Button = sheet.pack_rows.dagger_iron
	dagger.pressed.emit()
	check(sheet.action_buttons.equip.is_visible_in_tree() and sheet.action_buttons.equip_off.is_visible_in_tree(), "A carried one-hander offers either hand beside a one-handed main.")
	await _capture("hand-choice")
	check(not game.inventory_action("equip_off", "pack", "dagger_iron", "").ok and pack.owns("dagger_iron"), "An old offhand choice cannot silently replace a newly worn shield.")
	if not _action(dagger, "equip_off"): return
	check(sheet.slot_rows.main.item_id == "sword_short" and sheet.slot_rows.off.item_id == "dagger_iron" and game.controller.active_body().rig.held_off_id == "dagger_iron" and pack.owns("shield_buckler"), "Equipping offhand from the sheet dresses the run body and returns its shield.")
	if not _action(sheet.pack_rows.sword_great, "equip"): return
	check(sheet.slot_rows.main.item_id == "sword_great" and sheet.slot_rows.off.item_id == ""
		and pack.count("dagger_iron") == 1 and pack.count("sword_short") == 1, "a two-handed replacement returns both displaced owned weapons to this pack")
	sheet.pack_rows.shield_buckler.pressed.emit()
	check(not sheet.action_buttons.equip.visible and sheet.action_buttons.drop.visible, "incompatible offhand can be dropped but not equipped")
	var carried_drops := _ground_count()
	await _right_click(sheet.pack_rows.sword_short, sheet.pack_rows.shield_buckler)
	var loose = _ground("sword_short")
	if not check(loose != null and not sheet.pack_rows.has("sword_short") and pack.owns("shield_buckler")
		and _ground_count() == carried_drops + 1 and _ground_count("sword_short") == 1,
		"right-click drops exactly the clicked carried sword, not the previously selected shield"): return
	check(game.loot.quick_loot(loose, 1).ok and not game.loot.quick_loot(loose, 1).ok and not pack.owns("sword_short")
		and sheet.slot_rows.main.item_id == "sword_short" and _ground_count("sword_great") == 1,
		"taking a sword equips it and puts the previous weapon on the ground once")
	if not _action(sheet.slot_rows.main.button, "unequip"): return
	if not check(game.loot.quick_loot(_ground("sword_great"), 1).ok and sheet.slot_rows.main.item_id == "sword_great",
		"a pickup fills the empty main hand"): return
	if not _action(sheet.pack_rows.armor_mail_head, "equip"): return
	sheet.slot_rows.head.button.grab_focus()
	await _capture("equipped")
	var worn_drops := _ground_count()
	await _right_click(sheet.slot_rows.head.button, sheet.pack_rows.sword_short)
	var head = _ground("armor_mail_head")
	if not check(sheet.slot_rows.head.item_id != "armor_mail_head" and head != null and pack.count("armor_mail_head") == 0
		and pack.count("sword_short") == 1 and _ground_count() == worn_drops + 1 and _ground_count("armor_mail_head") == 1,
		"right-click removes exactly the worn headpiece, without packing it or dropping the selected sword"): return
	await _capture("right-click-worn-drop")
	check(game.loot.quick_loot(head, 1).ok and not game.loot.quick_loot(head, 1).ok and not pack.owns("armor_mail_head")
		and sheet.slot_rows.head.item_id == "armor_mail_head", "re-picking the headpiece fills its vacated slot once")
	var restricted_drops := _ground_count()
	var restricted_gear: Dictionary = game.warband.roster.equipped_of(who).duplicate()
	await _right_click(sheet.slot_rows.off.button, sheet.pack_rows.sword_short)
	await _right_click(sheet.slot_rows.hands.button, sheet.pack_rows.sword_short)
	check(game.warband.roster.equipped_of(who) == restricted_gear
		and pack.count("sword_short") == 1 and _ground_count() == restricted_drops,
		"empty and restricted worn tiles never fall through to the selected droppable item")
	sheet.close()
	check(not sheet.is_open(), "closing the only inventory returns control to the game")
	var at_point: Vector3 = game.controller.active_body().global_position
	var aimed = game.spawn_pickup("armor_makeshift_head", at_point)
	game.spawn_pickup("armor_leather_head", at_point)
	check(game.loot_for_peer(1, "drop_pile", aimed.drop_id) and game.warband.roster.equipped_of(who).head == aimed.item_id
		and _ground_count("armor_mail_head") == 1 and _ground_count("armor_leather_head") == 1,
		"the targeted helmet wins the pile without gathering the newly displaced copies")

func _ground(id: String):
	for piece in game.pickups:
		if is_instance_valid(piece) and not piece.collected and piece.item_id == id: return piece
	return null

func _ground_count(id: String = "") -> int:
	var count := 0
	for piece in game.pickups:
		if is_instance_valid(piece) and not piece.collected and (id.is_empty() or piece.item_id == id): count += 1
	return count

func _categories_and_details() -> void:
	var director = game.roguelite
	if not check(director.is_running(), "field equipment and upgrades share the same run"): return
	var player = director.player_of_peer(1)
	var starter := Rules.primary_starter(player.body.rig)
	sheet.open(who)
	var categories := {"steady_draw":"DamageGrid", "glass_cannon":"DamageGrid", "lucky_pair":"AbilityGrid", "speed_demon":"UpgradeGrid", "coral_amulet":"UpgradeGrid"}
	for id: String in categories:
		if not check(director.admin_grant_mod(1, id).ok and sheet.mod_rows.has(id), "grant is visible immediately: " + id): return
		var tile: Button = sheet.mod_rows[id]
		check(str(tile.get_parent().name) == categories[id] and tile.icon != null, "the actual gameplay effect of %s puts it in %s" % [id, categories[id]])
	if not check(sheet.ability_rows.has(starter), "the main weapon supplies its own starter"): return
	var seed_tile: Button = sheet.ability_rows[starter]
	seed_tile.grab_focus()
	if not check(director.admin_give_ability(1, starter).ok, "a compatible starter ranks up"): return
	await _layout()
	var shown: Button = sheet.ability_rows[starter]
	var desc := _words(sheet._detail)
	var hit := Rules.damage_for(Rules.by_id(starter), null) * Rules.proc_power(starter, 2)
	check(shown.has_focus() and shown.level == 2 and desc.contains(String.num(Rules.proc_chance(starter, 2) * 100.0, 1) + "%")
		and desc.contains(String.num(hit, 2) + " base damage"), "the open inspector keeps focus and shows the new roll and ranked damage")
	if not _action(shown, "drop"): return
	check(sheet.ability_rows[starter].level == 1 and not sheet.action_buttons.drop.visible, "only the paid rank leaves; the weapon's intrinsic rank stays")
	sheet.mod_rows.glass_cannon.grab_focus()
	check(not sheet.action_buttons.drop.visible and _words(sheet._detail).contains(Mods.description_of("glass_cannon")), "the full Greed bargain is readable and bound")
	var bound_drops := _ground_count()
	await _right_click(sheet.ability_rows[starter], sheet.mod_rows.speed_demon)
	await _right_click(sheet.mod_rows.glass_cannon, sheet.mod_rows.speed_demon)
	check(sheet.ability_rows[starter].level == 1 and sheet.mod_rows.has("glass_cannon") and sheet.mod_rows.has("speed_demon")
		and _ground_count() == bound_drops, "bound starter and Greed right-clicks cannot drop themselves or the selected upgrade")
	sheet.mod_rows.lucky_pair.grab_focus()
	await _capture("inventory")
	if not _action(sheet.mod_rows.lucky_pair, "drop"): return
	check(not sheet.mod_rows.has("lucky_pair") and player.engine.stacks_of("lucky_pair") == 0, "dropping an acquired extra attack removes its effect")
	# Worn bonuses affect real resource bars but not upgrade inventory or current life.
	var uid := "readable-mail"
	var piece := {"uid":uid,"slot":"chest","item_id":"armor_mail_chest","set":int(State.ITEMS.armor_mail_chest.set),
		"level":7,"name":"Oakheart Mail Hauberk","stats":{"damage_taken_flat":-2,"max_hp_flat":12,"stamina":10,"move_mult":0.05}}
	if not check(player.pack_armor(piece), "stock a carried armor piece for inspection"): return
	sheet.refresh()
	var before: float = player.body.max_health
	var stamina: float = player.body.max_stamina
	var speed: float = player.move_scale()
	var ranks: Dictionary = player.engine.stacks.duplicate()
	var tile: Button = sheet.run_pack_rows[uid]
	tile.grab_focus()
	check(player.armor_piece("chest").is_empty() and player.body.max_health == before, "inspection cannot activate gear")
	await _read_at_sizes(tile)
	var life: float = player.body.health
	if not _action(tile, "equip"): return
	check(str(player.armor_piece("chest").uid) == uid and player.body.max_health == before + 12 and player.body.health == life
		and player.body.max_stamina == stamina + 10 and is_equal_approx(player.move_scale(), speed + 0.05)
		and player.engine.stacks == ranks, "equip changes both pools and speed without free healing or a new card")
	if not _action(sheet.slot_rows.chest.button, "unequip"): return
	check(sheet.run_pack_rows.has(uid) and player.body.max_health == before and player.body.max_stamina == stamina
		and is_equal_approx(player.move_scale(), speed), "stowing the piece removes only its equipped bonuses")
	if not _action(sheet.run_pack_rows[uid], "equip"): return
	var armor_drops := _ground_count()
	await _right_click(sheet.slot_rows.chest.button, sheet.mod_rows.speed_demon)
	var dropped = _ground("armor_mail_chest")
	if not check(dropped != null and player.armor_piece("chest").is_empty() and not sheet.run_pack_rows.has(uid)
		and sheet.mod_rows.has("speed_demon") and _ground_count() == armor_drops + 1 and _ground_count("armor_mail_chest") == 1,
		"right-clicking worn run armor makes exactly one physical pickup and clears its slot"): return
	check(dropped.run_payload.get("piece", {}) == piece and player.body.max_health == before,
		"the ground pickup retains the complete roll without retaining its bonuses")
	await _capture("right-click-run-armor-drop")
	check(game.loot.quick_loot(dropped, 1).ok and not game.loot.quick_loot(dropped, 1).ok and not sheet.run_pack_rows.has(uid)
		and player.armor_piece("chest") == piece, "run armor re-pickup equips the exact instance once")
	check(player.body.max_health == before + 12 and player.engine.stacks == ranks, "picking up restores only the worn stats")
	if not _action(sheet.slot_rows.chest.button, "unequip"): return
	var packed_drops := _ground_count()
	await _right_click(sheet.run_pack_rows[uid], sheet.mod_rows.speed_demon)
	var packed_drop = _ground("armor_mail_chest")
	if not check(packed_drop != null and not sheet.run_pack_rows.has(uid) and player.armor_piece("chest").is_empty()
		and sheet.mod_rows.has("speed_demon") and _ground_count() == packed_drops + 1 and packed_drop.run_payload.get("piece", {}) == piece,
		"right-clicking carried run armor drops only that exact piece without equipping"): return
	if not check(game.loot.quick_loot(packed_drop, 1).ok and not game.loot.quick_loot(packed_drop, 1).ok, "the carried run armor drop is collectible once"): return
	check(player.armor_piece("chest") == piece, "picking up the carried drop equips it")
	if not _pickup("armor_mail_chest"): return
	var rolled = _ground("armor_mail_chest")
	if not check(rolled != null and rolled.floor_bound and rolled.run_payload.get("piece") == piece
		and player.armor_piece("chest").is_empty() and player.body.max_health == before,
		"plain armor displaces the rolled copy with all stats intact"): return
	check(game.loot.quick_loot(rolled, 1).ok and player.armor_piece("chest") == piece
		and _ground_count("armor_mail_chest") == 1 and _ground("armor_mail_chest").run_payload.is_empty(),
		"reclaiming rolled armor drops the plain copy rather than hiding it underneath")
	check(player.body.max_health == before + 12, "the swap restores exactly one life bonus")
	await _capture("right-click-slot-refilled")
	var replacement := piece.duplicate(true)
	replacement.uid = "second-mail"
	replacement.stats = {"damage_taken_flat":-1,"max_hp_flat":8}
	var other = game.spawn_pickup(replacement.item_id, player.body.global_position, false, replacement.name,
		"run_armor", {"kind":"run_armor", "piece":replacement})
	check(game.loot.quick_loot(other, 1).ok and player.armor_piece("chest") == replacement
		and player.body.max_health == before + 8 and player.body.max_stamina == stamina and not player.packed_armor.has(uid),
		"a second roll replaces all bonuses even when the visible armor stays the same")
	var dropped_rolls := 0
	for pickup in game.pickups:
		if pickup.run_payload.get("piece") == piece and pickup.floor_bound: dropped_rolls += 1
	check(dropped_rolls == 1, "the displaced rolled piece is on the current floor exactly once")
	sheet.close()
	await _layout()
	_check_sales(player, starter)
	if not check(director.admin_goto_town().ok, "the expedition returns to town"): return
	await _layout()
	sheet.open(who)
	check(game.warband.is_in_town(who) and sheet.pack_rows.is_empty() and sheet.run_pack_rows.is_empty()
		and sheet.slot_rows.main.item_id == "bow_twig" and sheet.slot_rows.chest.item_id != "armor_mail_chest",
		"town shows only the original starting weapon, not carried or worn expedition loot")
	sheet.close()

func _press_x(pressed: bool) -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_X
	key.pressed = pressed
	root.push_input(key, true)

func _check_sales(player, starter: String) -> void:
	var director = game.roguelite
	var actor = player.body
	var purse := int(director.gold())
	var old: WarbandPickup = game.pickups.back()
	if not check(old.pickup_kind == "run_armor" and old.rarity == Mods.RARITY_LEGENDARY, "replaced four-stat armor retains its grade"): return
	var at: Vector3 = actor.global_position + 40.0 * Vector3.UP
	actor.global_position = at
	check(not game.loot_for_peer(1, "sell", old.drop_id) and director.gold() == purse, "a distant copy cannot be sold")
	var material: WarbandPickup = game.spawn_pickup("wolf_pelt", at + Vector3.RIGHT * 0.3)
	var blade: WarbandPickup = game.spawn_pickup("sword_short", at + Vector3.LEFT * 1.5)
	var eye: Camera3D = game.controller.camera_rig.camera
	eye.look_at_from_position(at + Vector3(0, 2, 3), blade.global_position)
	game._update_prompt()
	check(game.prompt_text().contains("Hold X") and game.prompt_text().contains("20 gold"), "a common drop quotes its floor-one resale")
	var side := int(game.controller.camera_rig.side)
	_press_x(true)
	_press_x(false)
	check(game.controller.camera_rig.side == -side and not blade.collected, "tap X swaps shoulders without selling")
	_press_x(true)
	game._tick_sale(0.4)
	game._update_prompt()
	check(game.prompt_text().contains("50%") and director.gold() == purse, "an incomplete sale shows progress without payment")
	_press_x(false)
	_press_x(true)
	game._tick_sale(0.5)
	check(not blade.collected, "releasing X discards partial progress")
	game._open_menu()
	game._update_prompt()
	game._tick_sale(0.5)
	game.menu.close()
	check(not blade.collected and director.gold() == purse, "opening a panel cancels the sale")
	_press_x(false)
	_press_x(true)
	game._tick_sale(game.SELL_HOLD_SECONDS)
	_press_x(false)
	check(blade.collected and not material.collected and director.gold() == purse + 20
		and not game.loot_for_peer(1, "sell", blade.drop_id), "only the aimed copy sells once, never its nearer neighbour")
	check(game.loot_for_peer(1, "sell", material.drop_id) and director.gold() == purse + 40, "plain gear and materials pay equally")
	old.global_position = at
	check(game.loot_for_peer(1, "sell", old.drop_id) and director.gold() == purse + 40 + Mods.sell_price(Mods.RARITY_LEGENDARY, 1),
		"displaced armor pays for its roll without being re-equipped")
	if not check(player.gain_ability(starter, Mods.RARITY_EPIC) and player.gain_ability(starter), "a lesson follows an epic starter reward"): return
	var saved: Dictionary = player.inventory_snapshot()
	player.drop_upgrade("ability", starter)
	player.restore_inventory(saved)
	purse = director.gold()
	for price in [20, 150]:
		if not check(game.inventory_action("drop", "ability", starter).ok, "one earned rank leaves the inventory"): return
		var rank: WarbandPickup = game.pickups.back()
		if price == 150:
			check(game.loot_for_peer(1, "quick", rank.drop_id) and game.inventory_action("drop", "ability", starter).ok,
				"an earned rank can be picked up and dropped again")
			rank = game.pickups.back()
		purse += price
		check(game.loot_for_peer(1, "sell", rank.drop_id) and director.gold() == purse, "the latest rank retains its own grade")
	check(not game.inventory_action("drop", "ability", starter).ok, "no sale can be minted from the free starter")
	if not check(director.admin_goto_level(10).ok, "reach the Forest boss"): return
	if not check(player.take_mod("collectors_bounty").ok and game.inventory_action("drop", "mod", "steady_draw").ok,
		"drop a common damage upgrade with increased earnings"): return
	var upgrade: WarbandPickup = game.pickups.back()
	purse = director.gold()
	check(game.loot_for_peer(1, "sell", upgrade.drop_id) and director.gold() == purse + 200,
		"a level-ten common upgrade pays the exact quote, not a perk-boosted reward")

func _read_at_sizes(tile: Button) -> void:
	var base_scale := root.content_scale_size
	var base_size := root.size
	for window in [Vector2i(1440, 900), Vector2i(800, 500), Vector2i(640, 360)]:
		root.content_scale_size = window
		root.size = window
		await _layout()
		tile.grab_focus()
		await _layout()
		var screen := root.get_visible_rect().grow(1.0)
		var board: Rect2 = sheet._shelves.get_global_rect()
		var detail: Rect2 = sheet._detail.get_global_rect()
		check(screen.encloses(detail) and screen.encloses(board) and board.end.x < detail.position.x, "inspector remains on the right at %s" % window)
		var words := _words(sheet._detail)
		for bonus in ["-2 incoming damage per hit", "+12 max life", "+10 max stamina", "+5% move speed"]:
			check(words.contains(bonus), "rolled stat is readable at %s: %s" % [window, bonus])
		var scroll: ScrollContainer = sheet._detail._scroll
		var title: Label = sheet._detail._title
		scroll.scroll_vertical = 0
		check(scroll.get_global_rect().grow(1).encloses(title.get_global_rect()), "the complete title is inside the inspector at %s" % window)
		if window.y >= 500: check(not scroll.get_v_scroll_bar().visible, "all four bonus lines fit without scrolling at %s" % window)
		if scroll.get_v_scroll_bar().visible:
			scroll.grab_focus()
			var last: Label = sheet._detail._restriction
			var key := InputEventAction.new()
			key.action = "ui_page_down"
			key.pressed = true
			for page in 8:
				root.push_input(key)
				if scroll.get_global_rect().grow(1).encloses(last.get_global_rect()): break
			await _layout()
			check(scroll.get_global_rect().grow(1).encloses(last.get_global_rect()) and sheet._detail._title.text == tile.entry.name,
				"keyboard reading reaches the last line without changing the selected item at %s" % window)
			scroll.scroll_vertical = 0
		elif window.x == 1440:
			check(scroll.get_global_rect().grow(1).encloses(sheet._detail._restriction.get_global_rect()), "all lines of full-length armor text fit at desktop size")
		sheet._shelves.scroll_vertical = 0
		await _layout()
		check(detail.is_equal_approx(sheet._detail.get_global_rect()) and sheet._detail._title.text == tile.entry.name, "scrolling the inventory does not move or replace the inspection")
		if window.x == 800: await _capture("compact")
	root.content_scale_size = base_scale
	root.size = base_size
	await _layout()

func _capture(stem: String) -> void:
	await _layout()
	if DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if not check(image != null and not image.is_empty(), "the real inventory renders"): return
	var darkest := 1.0
	var brightest := 0.0
	var neutral := true
	for y in range(0, image.get_height(), 19):
		var c := image.get_pixel(3, y)
		neutral = neutral and absf(c.b - c.r) < 0.13
		darkest = minf(darkest, c.get_luminance())
		brightest = maxf(brightest, c.get_luminance())
	check(neutral and brightest - darkest > 0.05, "neutral basalt grain reaches the edge of the viewport")
	var dir := ProjectSettings.globalize_path(capture_dir)
	if not check(DirAccess.make_dir_recursive_absolute(dir) == OK, "create inventory capture directory"): return
	check(image.save_png(dir.path_join(stem + ".png")) == OK, "save actual " + stem + " viewport")
