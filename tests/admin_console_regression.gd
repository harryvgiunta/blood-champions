extends SceneTree
## The admin console: a window over the loop's own calls, not a second loop.
##
## What this owns: that the world builds the console and `F9` opens and closes
## it; that god mode is the body's switch and a body under it takes no blow; that
## the console kills a wave and empties the queue so the level clears; that a
## granted row lands on the engine and stops at its cap, and that an unavailable
## row cannot be granted; that a weapon is opened on the
## player's ledger and worn in their main hand; that an ability gains ranks
## for this run; that the gates and the chest are re-stood and
## rolled from the console's own seed; that a floor can be jumped to and the
## square returned to; and that base gear reaches the rig without losing loot.

const WORLD := "res://scenes/warband_world.tscn"
const TEST_STATE := "user://admin_console_state.json"
const TEST_WARBAND := "user://admin_console_warband.json"
const TEST_META := "user://admin_console_meta.json"

const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const Weapons = preload("res://scripts/roguelite/weapon_registry.gd")
const State = preload("res://scripts/player_state.gd")
const Armor = preload("res://scripts/armor_data.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const DirectorScript = preload("res://scripts/roguelite/run_director.gd")
const BodyScript = preload("res://scripts/warband/warband_body.gd")

var game
var run
var body
var meta
var checks := 0
var failures := 0


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("ADMIN_FAIL  ", message)


func _initialize() -> void:
	call_deferred("execute")


func _remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func execute() -> void:
	_remove(TEST_STATE)
	_remove(TEST_WARBAND)
	_remove(TEST_META)
	await _open_world()
	_check_window()
	await _check_arena()
	_check_catalogues()
	_check_field_gear()
	_check_gates_and_chests()
	_check_travel()
	await _check_boards()
	BodyScript.god_mode = false
	game.queue_free()
	await process_frame
	_remove(TEST_STATE)
	_remove(TEST_WARBAND)
	_remove(TEST_META)
	print("ADMIN_CONSOLE_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)


func _open_world() -> void:
	var state = root.get_node("PlayerState")
	var warband = root.get_node("Warband")
	var flow = root.get_node("GameFlow")
	meta = root.get_node("Roguelite")
	state.save_path = TEST_STATE
	state.reset(false)
	warband.save_path = TEST_WARBAND
	warband.reset_state()
	meta.save_path = TEST_META
	meta.reset(false)
	flow.active = false
	flow.world_start = "town"
	game = load(WORLD).instantiate()
	root.add_child(game)
	current_scene = game
	var waited := 0.0
	while waited < 40.0 and (game.get("controller") == null or game.bodies.size() < 1):
		await physics_frame
		waited += 0.016
	run = game.get("roguelite")
	check(game.bodies.size() >= 1, "the world stands a body up")
	check(run != null, "the world owns a run director")
	if game.bodies.size() >= 1:
		body = game.bodies[0]


## The window itself: the world builds one, it starts shut, and the world's own
## keys open and close it.
func _check_window() -> void:
	check(game.admin_console != null, "the world builds an admin console")
	check(not game.admin_console.is_open(), "and it starts shut")
	check(not game._panel_open(), "so the world calls no panel open")
	game.admin_console.open()
	check(game.admin_console.is_open(), "the console opens")
	check(str(game.admin_console._tab) == "arena", "on the arena board")
	check(game.admin_console._left.get_child_count() > 0, "with its switches built")
	check(game._panel_open(), "and the world counts it as a panel")
	check(game.admin_console.close_top(), "Escape shuts it")
	check(not game.admin_console.is_open(), "and it is gone")
	check(not game.admin_console.close_top(), "a second Escape falls through")
	game.admin_console.toggle()
	check(game.admin_console.is_open(), "toggle opens it again")
	game.admin_console.close()
	# The key itself, through the world's own handler: the console's door is one
	# line in the scene's input, and a window nobody can raise is no window.
	var f9 := InputEventKey.new()
	f9.keycode = KEY_F9
	f9.pressed = true
	game._unhandled_input(f9)
	check(game.admin_console.is_open(), "F9 raises the console")
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	game._unhandled_input(escape)
	check(not game.admin_console.is_open(), "Escape sets it down again")


func _check_arena() -> void:
	var start: Dictionary = run.start_run()
	check(bool(start.get("ok", false)), "the portal opens a run: %s"
		% str(start.get("message", "")))
	check(run.is_running(), "the director is live")
	check(run.players.has(1), "the body has a run runtime")

	# God mode is the body's own switch: the console presses it, and no damage
	# path in the game can reach a body under it.
	BodyScript.god_mode = false
	game.admin_console._on_god()
	check(BodyScript.god_mode, "the console turns god mode on")
	var before := float(body.health)
	body.take_damage(50.0, 99)
	check(is_equal_approx(float(body.health), before),
		"a body in god mode takes no blow (%0.1f -> %0.1f)" % [before, float(body.health)])
	check(not bool(body.downed), "and is never put down")
	check(is_equal_approx(body.pay_cost(0.5), 0.0), "and pays no price for the edge of the ring")
	game.admin_console._on_god()
	check(not BodyScript.god_mode, "the console turns it off again")
	body.take_damage(6.0, 99)
	check(float(body.health) < before, "a body out of god mode takes the blow (%0.1f)"
		% float(body.health))

	# The opening map fields the full faction and then hatches a separate pack.
	# The console must kill both lists and cancel what has not yet hatched.
	await physics_frame
	await physics_frame
	run.tick(1.5)
	check(run._blood_live() == 0, "early floor 1 holds the initial brood hatch past 1.5s")
	run.tick(2.5)
	var landed: int = run.live_mobs().size()
	check(landed >= 4, "the wave stands on the map (%d bodies)" % landed)
	check(int(run.state().get("roster", 0)) == landed - run._blood_live(),
		"all of the faction roster is standing alongside the brood")
	check(run._queue.is_empty() and run._blood_live() >= 2 and run._brood_pending() > 0,
		"the console faces live beasts and a partially hatched brood")
	# The press itself, through the button the board built: the wiring is the one
	# thing a direct call cannot prove.
	game.admin_console.open()
	var kills_before: int = int(run.total_kills)
	var kill_button := _find_button(game.admin_console._left, "KILL EVERYTHING")
	check(kill_button != null, "the arena board wires a kill press")
	if kill_button != null:
		kill_button.pressed.emit()
	check(run.live_mobs().is_empty(), "the press empties the field")
	check(run._queue.is_empty() and run._brood_pending() == 0, "both inbound queues are empty")
	check(int(run.total_kills) > kills_before, "the bodies are booked as kills (%d -> %d)"
		% [kills_before, int(run.total_kills)])
	run.tick(0.2)
	check(run.level_cleared, "the level clears with the field empty")
	run.tick(4.0)
	check(run.live_mobs().is_empty(), "the cancelled brood stays clear after another spawn beat")
	var again: Dictionary = run.admin_kill_all()
	check(not bool(again.get("ok", true)), "a cleared level has nothing left to kill")
	game.admin_console.close()


func _check_catalogues() -> void:
	var player = run.players.get(1)
	check(player != null, "the run runtime is readable")
	if player == null:
		return
	# Every row the pool holds is one press away, and the row's own cap is still
	# the cap: the console is a shortcut, not a second rule.
	var started := int(player.engine.stacks_of("broadhead"))
	var grant: Dictionary = run.admin_grant_mod(1, "broadhead", 2)
	check(bool(grant.get("ok", false)), "the console grants an upgrade")
	check(int(player.engine.stacks_of("broadhead")) == started + 2, "two stacks land")
	var cap := Mods.max_stacks("broadhead")
	var fill: Dictionary = run.admin_grant_mod(1, "broadhead", 99)
	check(bool(fill.get("ok", false)), "a fill to the cap is taken")
	check(int(player.engine.stacks_of("broadhead")) == cap,
		"and stops at the row's own cap (%d)" % cap)
	var over: Dictionary = run.admin_grant_mod(1, "broadhead", 1)
	check(not bool(over.get("ok", true)), "a maxed row is refused")
	var nonsense: Dictionary = run.admin_grant_mod(1, "not_a_row", 1)
	check(not bool(nonsense.get("ok", true)), "an unknown row is refused")

	# The board may catalogue unfinished rows, but cannot sell them as live effects.
	var inert := ""
	for raw in Mods.all():
		if not bool((raw as Dictionary).get("ready", true)):
			inert = str((raw as Dictionary).get("id", ""))
			break
	check(not inert.is_empty(), "the pool carries rows the loop does not offer yet")
	if not inert.is_empty():
		check(not Mods.ready_of(inert), "%s is one of them" % inert)
		var denied: Dictionary = run.admin_grant_mod(1, inert, 1)
		check(not denied.ok and player.engine.stacks_of(inert) == 0,
			"the console refuses a catalogued row that cannot pay a live effect")

	# Each grant replaces the player's one main weapon.
	check(Weapons.has("sword_short"), "the shortsword is in the armory")
	var steel: Dictionary = run.admin_give_weapon(1, "sword_short")
	check(bool(steel.get("ok", false)), "the console opens and wears a weapon: %s"
		% str(steel.get("message", "")))
	check(player.weapon_id == "sword_short", "the granted sword replaces the weapon in hand")
	check(str(body.rig.weapon) != "bow", "and the body is holding steel")
	var bow: Dictionary = run.admin_give_weapon(1, "bow_short")
	check(bool(bow.get("ok", false)), "a bow opens too")
	check(player.weapon_id == "bow_short" and game.warband.roster.equipped_of(player.player_id).main == "bow_short",
		"the bow replaces the sword on the field and on the character sheet")
	check(str(body.rig.weapon) == "bow", "which puts the bow back in the body's hands")

	# Grants obey this player's carried gear, and stop at the run rank cap.
	check(not AbilityRules.by_id("barrage").is_empty(), "Barrage is in the catalog")
	var level := int(player.ability_level("barrage"))
	for next in range(level + 1, AbilityRules.MAX_PROC_LEVEL + 1):
		var skill: Dictionary = run.admin_give_ability(1, "barrage")
		check(bool(skill.get("ok", false)) and player.ability_level("barrage") == next,
			"the console grants Barrage rank %d" % next)
	check(not run.admin_give_ability(1, "barrage").ok and player.ability_level("barrage") == AbilityRules.MAX_PROC_LEVEL,
		"even the console cannot award an extra rank beyond the cap")
	check(not run.admin_give_ability(1, "shield_bash").ok and player.ability_level("shield_bash") == 0,
		"a bow user cannot be granted a shield proc")
	check(meta.get("unlocked_abilities") == null,
		"nothing about it reaches the player's ledger")


func _check_field_gear() -> void:
	var player = run.players[1]
	var id: int = player.player_id
	var band = game.warband
	var pack = band.pack_of(id)
	var helmet: int = pack.add("armor_leather_head")
	check(band.equip_player(id, "head", "armor_leather_head").ok, "an owned helmet is worn")
	var piece := {"uid":"admin-mail", "slot":"chest", "item_id":"armor_mail_chest",
		"name":"Mail Hauberk", "level":3, "set":Armor.SET_IDS.find("mail"), "stats":{"max_hp_flat":12}}
	var before: float = body.max_health
	check(player.pack_armor(piece) and run.inventory_action(1, "equip", "run_pack", piece.uid, "").ok
		and body.max_health == before + 12, "a rolled chest piece adds life")
	check(not run.admin_equip_gear("arrow").ok and not run.admin_equip_gear("armor_plate_feet", "chest").ok
		and not run.admin_equip_armor_set("unknown").ok and player.armor_piece("chest") == piece,
		"invalid gear and slots leave the worn piece alone")
	check(run.admin_equip_gear(piece.item_id).ok and player.armor_piece("chest").is_empty()
		and player.packed_armor.get(piece.uid) == piece and body.max_health == before
		and body.rig.armor_piece("chest") == piece.set, "the same base item stows the original and removes its life bonus")
	check(run.admin_equip_armor_set("plate").ok and pack.has_serial("armor_leather_head", helmet)
		and not pack.owns(piece.item_id), "a full set returns the owned helmet but not the preview loan")
	for slot in Armor.SLOTS:
		check(body.rig.armor_piece(slot) == Armor.SET_IDS.find("plate") and band.is_armory_issue(id, slot),
			"the field rig wears plain plate on " + slot)
	check(not run.admin_equip_gear("shield_kite").ok and body.rig.held_main_id == "bow_short"
		and not pack.owns("shield_kite"), "a blocked off hand neither changes the bow nor grants stock")
	check(run.admin_equip_gear("sword_short").ok and run.admin_equip_gear("shield_kite").ok
		and body.rig.shield_equipped and player.weapon_id == "sword_short", "the run sees both newly fitted hands")
	check(run.admin_equip_gear("bow_short").ok and not body.rig.shield_equipped
		and not pack.owns("shield_kite"), "a two-handed switch retires the preview shield")


func _check_gates_and_chests() -> void:
	check(run.level_cleared and _count_props("chest") == 1,
		"non-milestone floor 1 clears to its personal Skill Chest before revealing the forward gate")
	check(bool(run.admin_goto_level(5).get("ok", false)), "jumps to Act 1 boss floor 5")
	check(bool(run.admin_kill_all().get("ok", false)), "empties Act 1 boss floor 5")
	run.tick(0.2)
	check(run.level_cleared and _count_props("portal") == 0, "Act 1 boss floor 5 clear stands chests before gates")
	check(not bool(run.admin_stand_gates(false).ok), "an admin re-stand cannot bypass the unclaimed rewards")
	_check_opener_deal()
	for serial in run._owed_chests.keys():
		var chest: Node3D = run.prop_for_serial(serial)
		body.global_position = chest.global_position + Vector3.BACK
		run._open_chest(serial, body)
		if not run._offers_for(serial, 1).is_empty():
			check(bool(run.choose_draft(1, serial, 0, str(run._offers_for(serial, 1)[0])).ok), "the admin's body settles its own reward")
	var gates := _count_gates()
	check(gates == 2, "settled Act 1 boss rewards reveal two branching biome portals (%d)" % gates)
	check(_count_market_portals() == 0, "no separate market portal stands when camp is on every floor")
	var restood: Dictionary = run.admin_stand_gates(false)
	check(bool(restood.get("ok", false)), "the console re-stands the gates")
	check(_count_gates() == 2 and _count_market_portals() == 0, "and both branching biome portals stand")
	var rolled: Dictionary = run.admin_stand_gates(true)
	check(bool(rolled.get("ok", false)), "the console rolls the gates")
	check(int(run._gate_salt) == 1, "the roll moves the route seed")
	check(_count_gates() == 2 and _count_market_portals() == 0, "and both fresh branching biome portals stand")

	# The chest: re-stood with its own three cards, and rolled onto the promise
	# the level is now paid by.
	var before_promise := str(run._active_chest_spec().get("surface", "")) + "/" \
		+ str(run._active_chest_spec().get("tier", ""))
	var restood_chest: Dictionary = run.admin_stand_chests(false)
	check(bool(restood_chest.get("ok", false)), "the console re-stands the chest")
	check(_count_props("portal") == 0, "re-standing the chest withdraws the old gates")
	_check_opener_deal()
	var rolled_chest: Dictionary = run.admin_stand_chests(true)
	check(bool(rolled_chest.get("ok", false)), "the console rolls the chest")
	check(str(run._active_chest_spec().get("surface", "")) == str(rolled_chest.get("surface", "")),
		"the contract now names the surface the chest shows")
	check(str(run._active_chest_spec().get("tier", "")) == str(rolled_chest.get("tier", "")),
		"and the tier it was rolled at")
	var after_promise := str(run._active_chest_spec().get("surface", "")) + "/" \
		+ str(run._active_chest_spec().get("tier", ""))
	check(not after_promise.is_empty(), "the promise is written (%s -> %s)"
		% [before_promise, after_promise])
	_check_opener_deal()


func _check_travel() -> void:
	var jump: Dictionary = run.admin_goto_level(6)
	check(bool(jump.get("ok", false)), "the console jumps floors")
	check(int(run.level) == 6, "level 6 is live (%d)" % int(run.level))
	check(int(run.stage_index) == 1, "and the depth block moved with it (%d)" % int(run.stage_index))
	check(run.stage != null and is_instance_valid(run.stage), "a fresh island was built")
	check(int(run.stage.stage_index) == 1, "the stage is the second block's own")
	check(bool(run.wave_active), "and the floor's wave is opening")
	var back: Dictionary = run.admin_goto_level(3)
	check(int(run.level) == 3 and int(run.stage_index) == 0,
		"level 3 is back on the first island (%d/%d)" % [int(run.level), int(run.stage_index)])
	var market: Dictionary = run.admin_goto_market()
	check(bool(market.get("ok", false)) and bool(run.market_level)
		and bool(run.shop_level) and int(run.level) == 3,
		"the console visits the uncounted market without changing the level")
	check(_count_gates() > 0 and _count_market_portals() == 0,
		"the market re-stands the next-level gates and not another shop door")
	check(not bool(run.admin_stand_chests(false).ok), "the market keeps no reward chest to re-deal")
	var boss: Dictionary = run.admin_goto_level(5)
	check(int(run.level) == 5 and bool(run.boss_level), "level 5 opens a boss")
	run._enter_level(5, 0, "arena", {}, null)
	check(not run._queue.is_empty() and run._live_mobs() == 0, "the pit boss has not arrived yet")
	var bank := int(meta.keys)
	check(bool(run.admin_kill_all().ok), "the arena clear handles a still-inbound boss")
	run.tick(0.05)
	check(run.level_cleared and meta.keys == bank and _count_props("portal") == 0,
		"a pre-arrival boss clear stands personal hoards and seals the gate")
	check(not run._owed_chests.is_empty() and not run._owed_chests.values().has(0),
		"boss clears stand personal Warden's Hoards with no legacy shared Key chest")
	check(bool(run.admin_stand_chests(true).ok) and not run._owed_chests.is_empty(),
		"re-dealing boss floor stands fresh personal Warden's Hoards")
	var saw_boss_gear := false
	for serial in run._owed_chests.keys():
		var hoard: Node3D = run.prop_for_serial(serial)
		body.global_position = hoard.global_position + Vector3.BACK
		run._open_chest(serial, body)
		var guard := 0
		while run._owed_chests.has(serial) and guard < 6:
			guard += 1
			var cur: Node3D = run.prop_for_serial(serial)
			if cur == null:
				break
			var hp_payout := str(Props.payload_of(cur).get("payout", ""))
			if hp_payout == Mods.PAYOUT_GEAR:
				saw_boss_gear = true
			check(hp_payout in [Mods.PAYOUT_GEAR, Mods.PAYOUT_SKILLS], "the boss re-deals unified Skill + Gear slides")
			var h_offers: Array = run._offers_for(serial, 1)
			if h_offers.is_empty():
				break
			run.choose_draft(1, serial, 0, str(h_offers[0]))
	check(saw_boss_gear, "the boss re-deals the personal gear hoard inside the unified chest")
	check(meta.keys == bank and _count_gates() == 2 and _count_market_portals() == 0,
		"the re-dealt Act 1 boss settles cleanly with two branching biome gates and no legacy key bounty")
	var town: Dictionary = run.admin_goto_town()
	check(bool(town.get("ok", false)), "the console walks the party home")
	check(not run.is_running(), "the run closes")
	check(run.players.is_empty(), "and no runtime is left bound")
	check(body.bounds < 2000.0, "the world's own bound is back (%0.1f)" % body.bounds)
	var again: Dictionary = run.admin_goto_town()
	check(bool(again.get("ok", false)), "calling it in the square is harmless")
	check(str(again.get("message", "")).contains("Hearthstead"), "and says where the party is")
	# The square is a floor too: the admin console can fit any catalog weapon on
	# the host in town without disturbing the saved starter practice kit.
	var square: Dictionary = run.admin_give_weapon(1, "dagger_iron")
	check(bool(square.get("ok", false)), "a weapon fits from the square via admin console")
	check(game.warband.roster.equipped_of(game.controller.player_for_peer(1)).main == "dagger_iron",
		"the dagger is worn by the host in town")


## The streamlined admin console boards: legacy Upgrades / Weapons / Abilities
## tabs are gone, replaced by direct Give [x] Gold (including 999999 gold) plus
## Travel, Gear fitting room, and Bestiary.
func _check_boards() -> void:
	var console = game.admin_console
	console.open()
	check(console._tab_buttons.keys().size() == 4
		and console._tab_buttons.has("arena") and console._tab_buttons.has("travel")
		and console._tab_buttons.has("gear") and console._tab_buttons.has("bestiary")
		and not console._tab_buttons.has("upgrades")
		and not console._tab_buttons.has("weapons")
		and not console._tab_buttons.has("abilities"),
		"streamlined admin console drops legacy Upgrades/Weapons/Abilities tabs")
	check(_find_button(console._left, "RE-SPAWN GATES") == null
		and _find_button(console._left, "RE-SPAWN CHEST") == null,
		"arena tab removes obsolete gate/chest re-spawn buttons")
	# Give [x] Gold works directly from the Arena tab in town and in runs.
	var gold_box: LineEdit = console._left.find_child("GoldAmount", true, false) as LineEdit
	var give_btn := _find_button(console._left, "GIVE GOLD")
	check(gold_box != null and give_btn != null, "arena tab exposes custom gold input and GIVE GOLD button")
	if gold_box != null and give_btn != null:
		var gold_before: int = int(run.gold())
		gold_box.text = "999999"
		give_btn.pressed.emit()
		check(int(run.gold()) == gold_before + 999999 and int(game.warband.gold()) == gold_before + 999999,
			"Give [x] gold grants 999999 gold to the shared purse (%d -> %d)" % [gold_before, int(run.gold())])
		var quick_1k := _find_button(console._left, "+1,000")
		check(quick_1k != null, "quick +1,000 gold preset button exists")
		if quick_1k != null:
			quick_1k.pressed.emit()
			check(int(run.gold()) == gold_before + 1000999, "quick preset adds 1,000 gold")
		check(not bool(run.admin_give_gold(0).get("ok", true)) and not bool(run.admin_give_gold(-50).get("ok", true)),
			"non-positive gold amounts are cleanly refused")
	console._on_tab("travel")
	check(_find_button(console._left, "VISIT MARKET") == null, "travel tab drops legacy VISIT MARKET button")
	check(_find_button(console._left, "NEXT BOSS") != null and _find_button(console._left, "TO HEARTHSTEAD") != null,
		"travel tab retains floor/boss/town navigation")
	await _check_gear_board(console)
	console._on_tab("arena")
	check(not bool(console._filter.visible), "the arena board hides the catalogue filter")
	console.close()
	check(not console.is_open(), "the console shuts")
	await _check_bestiary(console)


func _check_gear_board(console) -> void:
	var band = game.warband
	var id: int = game.controller.player_for_peer(1)
	var keys: int = meta.keys
	var held_main: String = str(band.roster.equipped_of(id).main)
	await process_frame
	await process_frame
	_board_click(console._tab_buttons.gear)
	await process_frame
	await process_frame
	check(console._tab == "gear", "the Gear tab opens in town")
	if console._tab != "gear": return
	var offered := {}
	for row: Button in console._list.get_children():
		offered[row.text.get_slice("·", 0).strip_edges()] = row.icon
	for item: Dictionary in State.ITEMS.values():
		check(offered.has(item.name) == State.EquipmentRules.allowed(item, item.slot)
			and (not offered.has(item.name) or offered[item.name] != null), "gear catalogue eligibility and icon: " + item.name)
	console._on_search_changed("torch_hand")
	await process_frame
	await process_frame
	_board_click(console._list.get_child(0))
	await create_timer(0.25).timeout # HandTorch polls the worn slot every 0.2 s.
	check(body.rig.held_off_id == "torch_hand" and body.get_node("HandTorch").flame_visible()
		and console._gear_preview.rig._torch.is_visible_in_tree(), "the field torch lights in town and appears on the figure")
	var groups: OptionButton = console._group_select
	for i in groups.item_count:
		if groups.get_item_text(i) == "Off-Hand": _pick_board_option(groups, i)
	console._on_search_changed("sword_arming")
	await process_frame
	await process_frame
	_board_click(console._list.get_child(0))
	check(body.rig.held_main_id == held_main and body.rig.held_off_id == "sword_arming"
		and body.rig.weapon == "dual" and not console._gear_preview.rig._torch.visible,
		"the Off-Hand filter replaces the torch, not the main weapon")
	console._on_search_changed("")
	await process_frame
	await process_frame
	var sets: OptionButton = console._left.find_child("ArmorSet", true, false)
	_pick_board_option(sets, Armor.SET_IDS.find("makeshift"))
	await process_frame
	_board_click(_find_button(console._left, "EQUIP SET"))
	for slot in Armor.SLOTS:
		check(body.rig.armor_piece(slot) == Armor.SET_IDS.find("makeshift")
			and console._gear_preview.rig.armor_piece(slot) == body.rig.armor_piece(slot),
			"the figure and the town character both show makeshift " + slot)
	var saved_chest: String = str(band.to_dict(true).roster.players[0].equipped.chest)
	check(band.is_in_town(id) and band.pack_of(id).counts().is_empty() and meta.keys == keys
		and saved_chest != "armor_makeshift_chest" and bool(State.ITEMS.get(saved_chest, {}).get("starter_armor", false)),
		"fitting creates no town stock, bill or saved admin armor")
	var mirror = preload("res://scripts/warband/warband_state.gd").new()
	mirror.lend(band.to_dict(), band.gold())
	check(mirror.roster.equipped_of(id) == band.roster.equipped_of(id), "a guest sees the host's live outfit")
	mirror.free()
	var preview = console._gear_preview
	var angle: float = preview.rig.rotation.y
	var drag := InputEventMouseMotion.new()
	drag.position = preview.get_global_transform_with_canvas() * (preview.size * 0.5)
	drag.relative = Vector2(30, 0)
	drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(drag, true)
	check(not is_equal_approx(preview.rig.rotation.y, angle), "dragging turns the preview")
	var path := OS.get_environment("IRONWOOD_GEAR_PROOF")
	if not path.is_empty() and DisplayServer.get_name() != "headless":
		await process_frame
		await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(path) == OK, "save the Gear board")


## Walk the real GUI in the square: keys and pointer events enter the viewport,
## not the board callbacks. The receipt and the host's field must agree.
func _check_bestiary(console) -> void:
	_board_key(KEY_F9)
	await process_frame
	await process_frame
	_board_click(console._tab_buttons.bestiary)
	await process_frame
	await process_frame
	check(console._tab == "bestiary", "pointer opens the F9 Bestiary tab")
	if console._tab != "bestiary":
		return
	var board = console._bestiary
	var rows: Array = run.admin_mob_catalog()
	var demo: Dictionary = {}
	var offered := {}
	for child in console._list.get_children():
		if child is Button:
			offered[str(child.get_meta("mob_id"))] = true
	check(offered.size() == rows.size(), "one selectable row per director specimen")
	for row: Dictionary in rows:
		check(offered.has(row.id), "catalogue exposes %s" % row.id)
		if demo.is_empty() and row.ranks.has("normal") and row.ranks.has("elite"):
			demo = row
	check(not demo.is_empty(), "at least one specimen offers an elite encounter")
	if demo.is_empty():
		return
	check(console._group_select.item_count > 2, "the Bestiary offers family filters")
	check(board._body.get_selected_id() == 1, "the living host is the initial target")
	_board_click(console._scroll, MOUSE_BUTTON_WHEEL_DOWN)
	check(console._scroll.scroll_vertical > 0, "mouse wheel moves the catalogue")
	_board_click(console._search_box)
	_board_key(KEY_PAGEUP)
	check(console._scroll.scroll_vertical == 0, "Page Up returns to the first specimens")
	var family: OptionButton = console._group_select
	var chosen := 0
	for i in range(1, family.item_count):
		if family.get_item_text(i) == demo.group:
			chosen = i
	check(chosen > 0, "the chosen specimen's group is offered")
	_pick_board_option(family, chosen)
	var visible_count := 0
	for child in console._list.get_children():
		if child is Button:
			visible_count += 1
	check(visible_count > 0 and visible_count < rows.size(), "the selected family narrows the catalogue")
	await process_frame # Let the family popup hand keyboard focus back to the viewport.
	_board_click(console._search_box)
	_board_key(KEY_Z, 122)
	_board_key(KEY_Z, 122)
	_board_key(KEY_Z, 122)
	check(console._search_box.text == "zzz", "the no-match query actually entered the search field: %s" % console._search_box.text)
	_board_click(board._spawn)
	check(run.admin_spawned_count() == 0, "a click in the edit frame cannot spawn the old preview")
	await process_frame
	check(board._spawn.disabled and board._choice.is_empty(), "empty results cannot spawn a stale selection")
	_board_click(console._search_box)
	console._search_box.select_all()
	for letter in str(demo.id):
		_board_key(letter.to_upper().unicode_at(0), letter.unicode_at(0))
	await process_frame
	await process_frame
	var specimen := _find_button(console._list, str(demo.name))
	check(specimen != null, "typing the id finds its real catalogue row")
	if specimen == null:
		return
	_board_click(specimen)
	check(board._choice.id == demo.id and board._description.text == demo.description,
		"the lit row's description is the preview")
	var rank_index: int = demo.ranks.find("elite")
	_pick_board_option(board._rank, rank_index)
	_pick_board_option(board._count, board._count.get_item_index(2))
	check(board._preview.text.contains("2 × Elite") and board._preview.text.contains(str(demo.name)),
		"count and rank reach the encounter preview")
	var before: int = run.admin_spawned_count()
	_board_click(board._spawn)
	check(run.admin_spawned_count() == before + 2,
		"the spawn click fields both practice threats: %s" % console._status.text)
	check(board._field.text.contains("%d practice" % (before + 2)), "the field count follows the action")
	await _capture_bestiary(console)
	_board_click(board._dismiss)
	check(run.admin_spawned_count() == 0, "the dismiss click empties only the practice field")
	var guest_peer := 7
	var guest_id: int = game.warband.enlist_player("Training visitor", [game.controller.player_for_peer(1)])
	var visitor = game.spawn_peer(guest_peer, guest_id)
	check(is_instance_valid(visitor), "a second peer can take its actual field body")
	if not is_instance_valid(visitor):
		return
	await create_timer(0.35).timeout
	var guest_option: int = board._body.get_item_index(guest_peer)
	check(guest_option > 0, "the open board picks up a new guest without reopening")
	if guest_option <= 0:
		return
	_pick_board_option(board._body, guest_option)
	check(board._preview.text.contains("Guest %d" % guest_peer), "preview identifies the chosen guest")
	# A field body alone is not proof of a live connection. Refuse the selected
	# peer without silently substituting the host's body.
	_board_click(board._spawn)
	check(run.admin_spawned_count() == 0 and console._status.text.contains("connected"),
		"the disconnected visitor's refusal reaches the board: %s" % console._status.text)
	_pick_board_option(board._body, board._body.get_item_index(1))
	# No ground under this connected target: never fall back to the origin.
	var actor = game.controller.body_for_peer(1)
	var feet: Vector3 = actor.global_position
	actor.global_position = feet + Vector3.UP * 60.0
	_board_click(board._spawn)
	actor.global_position = feet
	check(run.admin_spawned_count() == 0 and console._status.text.contains("ground")
		and console._status.get_theme_color("font_color") == console.BLOOD,
		"unsafe placement has an actionable refusal: %s" % console._status.text)
	# Lose the target between the live readout and the click: the service's
	# refusal is visible, and refresh must not substitute a different player.
	var player_id: int = game.controller.player_for_peer(1)
	game.remove_peer(1)
	_board_click(board._spawn)
	check(console._status.get_theme_color("font_color") == console.BLOOD
		and console._status.text.contains("body"), "the lost-target refusal is printed in the footer")
	check(board._spawn.disabled and run.admin_spawned_count() == 0, "losing the target disables spawn")
	body = game.spawn_peer(1, player_id, feet)
	_board_click(console._search_box)
	_board_key(KEY_ESCAPE)
	check(not console.is_open(), "Escape closes with focus inside the search field")
	# The same real controls under the director's read-only flag; never tick a
	# fake guest simulation or send a remote admin request.
	run._client = true
	console.open()
	check(console._bestiary._spawn.disabled and console._bestiary._dismiss.disabled,
		"guests may inspect the Bestiary but both host actions are disabled")
	console._on_tab("gear")
	var original: Dictionary = game.warband.to_dict()
	check(console._list.get_child(0).disabled and _find_button(console._left, "EQUIP SET").disabled
		and not run.admin_equip_gear("armor_plate_head").ok and not run.admin_equip_armor_set("mail").ok
		and original == game.warband.to_dict(), "guests can inspect but cannot change the kit")
	console._on_tab("arena")
	check(_find_button(console._left, "KILL EVERYTHING").disabled,
		"legacy host switches are disabled for guests too")
	console.close()
	run._client = false


func _board_click(control: Control, button := MOUSE_BUTTON_LEFT) -> void:
	var point := control.get_global_transform_with_canvas() * (control.size * 0.5)
	var hover := InputEventMouseMotion.new()
	hover.position = point
	root.push_input(hover, true)
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button
		event.position = point
		event.pressed = down
		root.push_input(event, true)


func _board_key(code: Key, unicode := 0) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.unicode = unicode
		event.pressed = down
		root.push_input(event, true)


func _pick_board_option(box: OptionButton, index: int) -> void:
	_board_click(box)
	var menu := box.get_popup()
	check(menu.visible, "click opens the %s menu" % box.name)
	if menu.visible:
		menu.set_focused_item(index)
		_board_key(KEY_ENTER)
	check(box.selected == index, "Enter selects the requested %s" % box.name)


## Opt in with IRONWOOD_BESTIARY_PROOF=<absolute directory> and a windowed
## renderer. Capture the actual console, then rehearse a compact viewport.
func _capture_bestiary(console) -> void:
	var folder := OS.get_environment("IRONWOOD_BESTIARY_PROOF")
	if folder.is_empty() or DisplayServer.get_name() == "headless":
		return
	DirAccess.make_dir_recursive_absolute(folder)
	_board_click(console._search_box)
	console._search_box.select_all()
	_board_key(KEY_BACKSPACE)
	var original := root.content_scale_size
	var window_size := root.size
	for view in ["ledger", "compact"]:
		if view == "compact":
			root.content_scale_size = Vector2i(960, 620)
			root.size = root.content_scale_size
		await process_frame
		await process_frame
		console._bestiary._dismiss.grab_focus()
		await RenderingServer.frame_post_draw
		var path := folder.path_join("bestiary-%s.png" % view)
		check(root.get_texture().get_image().save_png(path) == OK, "saved the rendered Bestiary: " + path)
		var frame: Control = console._frame
		check(console._shell.get_rect().encloses(frame.get_global_rect()), "the %s window fits the viewport" % view)
	root.content_scale_size = original
	root.size = window_size
	await process_frame
	await process_frame


## The first button under `node` wearing `text`, the way a player finds it: by
## reading the board.
func _find_button(node: Node, text: String) -> Button:
	for child in node.get_children():
		if child is Button and str((child as Button).text) == text:
			return child
		var found := _find_button(child, text)
		if found != null:
			return found
	return null


func _count_props(kind: String) -> int:
	var count := 0
	for prop in run._props:
		if is_instance_valid(prop) and Props.prop_kind(prop) == kind:
			count += 1
	return count


func _count_gates() -> int:
	var count := 0
	for prop in run._props:
		if is_instance_valid(prop) and Props.prop_kind(prop) == "portal" \
				and not bool(Props.payload_of(prop).get("market", false)) \
				and not bool(Props.payload_of(prop).get("blood_arena", false)) \
				and not bool(Props.payload_of(prop).get("optional", false)):
			count += 1
	return count


func _count_market_portals() -> int:
	var count := 0
	for prop in run._props:
		if is_instance_valid(prop) and Props.prop_kind(prop) == "portal" \
				and bool(Props.payload_of(prop).get("market", false)):
			count += 1
	return count


## The next-level lintels' promises, as the party reads them.
func _gate_labels() -> PackedStringArray:
	var out := PackedStringArray()
	for prop in run._props:
		if not is_instance_valid(prop) or Props.prop_kind(prop) != "portal":
			continue
		if bool(Props.payload_of(prop).get("market", false)):
			continue
		out.append(str(Props.payload_of(prop).get("label", "")))
	out.sort()
	return out


func _check_opener_deal() -> void:
	var unified_boxes := 0
	var gear_slides := 0
	var skill_slides := 0
	for serial in run._owed_chests:
		var payload := Props.payload_of(run.prop_for_serial(serial))
		check(run._owed_chests[serial] == 1 and payload.get("owner") == 1, "the admin's opener box is personal")
		if bool(payload.get("unified", false)):
			unified_boxes += 1
			for sl in (payload.get("slides", []) as Array):
				var sp: Dictionary = sl
				if str(sp.get("payout", "")) == Mods.PAYOUT_GEAR:
					check((sp.get("offers", {}) as Dictionary).get(1, []).size() == 3,
						"the opener gear slide deals three PoE gear offers")
					gear_slides += 1
				elif str(sp.get("payout", "")) == Mods.PAYOUT_SKILLS:
					skill_slides += 1
	check(unified_boxes == 1 and skill_slides == 1 and gear_slides >= 1,
		"an opener deal stands one unified personal chest with Skill + Gear slides (unified=%d skill=%d gear=%d)" % [unified_boxes, skill_slides, gear_slides])
