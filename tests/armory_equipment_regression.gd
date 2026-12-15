extends SceneTree
## Real interaction/roster/rig/runner regression. Isolated campaign, purse and
## personal files; neither this nor `--script` may write the player's ledger.
## With a renderer, -- --capture-picker saves .runtime/armory-picker.png.
const Rules = preload("res://scripts/ability_rules.gd")
const State = preload("res://scripts/player_state.gd")
const Skills = preload("res://scripts/skills/skill_rules.gd")
const Roster = preload("res://scripts/warband/warband_roster.gd")
const LECTERN := "armory_skills"

const QM = preload("res://scripts/warband/armory_quartermaster.gd")
const Meta = preload("res://scripts/roguelite/roguelite_meta.gd")
const WORLD := "res://scenes/warband_world.tscn"
const BASE := "user://armory_equipment_regression_"
const A := BASE + "a.json"
const B := BASE + "b.json"
const CAMPAIGN := BASE + "band.json"
const PURSE := BASE + "purse.json"
var failed := 0
var checks := 0
var world
var body
var band
var ledger
var player_id: int

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		push_error(label)

func clean() -> void:
	for path in [A, B, CAMPAIGN, PURSE]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func point(id: String) -> void:
	body.global_position = world.town.armory.service_point("armory_item:" + id)
	body.velocity = Vector3.ZERO

func press(id: String, off_hand: bool = false) -> void:
	point(id)
	var event := InputEventKey.new()
	event.keycode = KEY_R
	event.pressed = true
	event.shift_pressed = off_hand
	world._unhandled_input(event)

func main_hand() -> String:
	return str(band.roster.equipped_of(player_id).main)


func learn(weapon: String, ability: String) -> void:
	var gallery = world.town.armory
	var service := "armory_starter:%s:%s" % [weapon, ability]
	var at: Vector3 = gallery.service_point(service)
	check(at.is_finite() and gallery.service_at(at, body) == service,
		"a wielded %s offers %s at a real stand" % [weapon, ability])
	if not at.is_finite(): return
	body.global_position = at
	body.velocity = Vector3.ZERO
	world._try_interact()
	check(Rules.primary_starter(body.rig) == ability, "the equipped weapon uses the chosen " + ability)

func field_visible(id: String) -> bool:
	var field: MeshInstance3D = world.town.armory.weapon_field(id)
	return is_instance_valid(field) and field.visible and not field.is_queued_for_deletion()

func _old_books() -> void:
	var roster := Roster.new()
	roster.from_dict({"players": [
		{"player_id": 1, "starter_picks": {"staff_fire":"ember_edge", "staff_bone":"splinter_bolt"}},
		{"player_id": 2, "starter_picks": {"staff_fire":"ember_edge"}, "skill_id":"throw"},
		{"player_id": 3, "starter_picks": {"staff_bone":"ember_edge"}},
		{"player_id": 4, "skill_id":"not_a_skill"},
		{"player_id": 5, "skill_id":["meteor"]},
		{"player_id": 6, "skill_id":"arrow_rain"},
		{"player_id": 7, "skill_id":"fan_of_knives"},
		{"player_id": 8, "skill_id":"meteor", "skill_f_id":["fly"]},
		{"player_id": 9, "skill_id":"ambush", "skill_f_id":"unknown"},
		{"player_id": 10, "skill_id":"the_boys", "skill_f_id":"avatar"},
	]})
	roster.from_dict(roster.to_dict())
	check(roster.find(1).skill_id == "ember_edge" and roster.starter_picks_of(1) == {"staff_bone":"splinter_bolt"},
		"An old Ember lesson migrates exactly once and preserves the other staff's starter")
	check(roster.find(6).skill_id == "arrow_rain", "Closing a lectern offer does not overwrite a saved binding")
	check(roster.find(7).skill_id == "fan_of_knives", "An existing primary pick is not displaced by the secondary default")
	for id in [1, 6, 7, 8, 9]:
		check(roster.find(id).skill_f_id == Skills.DEFAULT_F, "Missing or malformed second skill uses its own default: %d" % id)
	check(roster.find(10).skill_id == "the_boys" and roster.find(10).skill_f_id == "avatar",
		"Each character keeps its two saved choices")
	for id in [2, 3, 4, 5]:
		check(roster.find(id).skill_id == "throw" and roster.starter_picks_of(id).is_empty(),
			"Explicit Throw wins; malformed skills and never-legal Ember picks grant nothing: %d" % id)

func _key(picker, key: Key) -> void:
	var event := InputEventKey.new()
	event.pressed = true
	event.keycode = key
	picker._input(event)

func _skills() -> void:
	var hall = world.town.armory
	check(body.skill_id == "throw" and band.skill_for(player_id) == "throw" and body.skill_f_id == "fan_of_knives" \
		and band.skill_for(player_id, true) == "fan_of_knives", "A new character begins with Throw and Fan of Knives")
	check(not hall.use(body, "armory_skill:meteor") and not hall.choose_skill(body, "armory_skill:meteor").ok \
		and not hall.use(body, "armory_skill:f:meteor") and not hall.choose_skill(body, "armory_skill:f:meteor").ok,
		"A weapon pedestal is not a skill lectern")
	var at: Vector3 = world.town.service_point(LECTERN)
	check(at.is_finite() and world.town.service_at(at, body) == LECTERN, "The lectern has a real walk-up interaction")
	if not at.is_finite(): return
	body.global_position = at
	check(hall.prompt_line(body).begins_with("R - ") and hall.prompt_line(body).contains("F: Throw") \
		and hall.prompt_line(body).contains("G: Fan of Knives"), "A new reader sees the control and both bindings")
	check(not hall.use(body, "armory_skill:meteor:extra") and not hall.use(body, "armory_skill:f:f:meteor") \
		and not band.choose_skill(player_id, "fireball").ok and not band.choose_skill(player_id, "fireball", true).ok \
		and not band.choose_skill(-1, "meteor").ok, "Reject a malformed ID, a weapon starter and a missing character")
	world._try_interact()
	check(hall.picking_skill() and world.town.panels_open() and not world.controller.input_enabled, "R opens a modal picker and gates gameplay immediately")
	if not hall.picking_skill(): return
	var picker = hall.skill_picker
	await process_frame
	await process_frame
	for id: String in Skills.IDS:
		var row: Button = picker.find_child(id, true, false)
		if id in ["shield_ricochet", "arrow_rain", "barrage"]:
			check(row == null and not hall.can_use(body, "armory_skill:" + id) and not hall.can_use(body, "armory_skill:f:" + id) \
				and not band.choose_skill(player_id, id).ok and not band.choose_skill(player_id, id, true).ok,
				"Retired lectern choice cannot be selected: " + id)
			continue
		check(row != null and row.icon != null and hall.can_use(body, "armory_skill:" + id) \
			and hall.can_use(body, "armory_skill:f:" + id), "A staff can choose either binding for " + id)
		if row == null: continue
		row.pressed.emit()
		check(picker._description.text == Skills.description(id) and picker._growth.text == Skills.growth(id) \
			and picker._equip.disabled == (id == "throw") and picker._equip_secondary.disabled == (id == Skills.DEFAULT_F) \
			and body.skill_id == "throw" and body.skill_f_id == Skills.DEFAULT_F, "Preview without committing " + id)
	_key(picker, KEY_HOME)
	_key(picker, KEY_RIGHT)
	check(picker._description.text == Skills.description(Skills.lectern_ids[1]), "Right moves to the next offer")
	_key(picker, KEY_END)
	await process_frame
	var last: Button = picker.find_child(Skills.lectern_ids.back(), true, false)
	check(last != null and last.has_focus() and picker._list.get_global_rect().grow(1).encloses(last.get_global_rect()),
		"End brings the last skill fully into view")
	if OS.get_cmdline_user_args().has("--capture-picker"):
		if DisplayServer.get_name() == "headless":
			check(false, "--capture-picker requires a rendered window")
		else:
			await create_timer(.2).timeout # Let the selected icon finish fading in.
			await RenderingServer.frame_post_draw
			var dir := ProjectSettings.globalize_path("res://.runtime")
			var image := root.get_texture().get_image()
			check(DirAccess.make_dir_recursive_absolute(dir) == OK and image.save_png(dir.path_join("armory-picker.png")) == OK,
				"Save the rendered picker")
	_key(picker, KEY_ESCAPE)
	world._tick_frame(0.0)
	check(not world.town.panels_open() and world.controller.input_enabled and band.skill_for(player_id) == "throw", "Escape cancels and releases input")
	world._try_interact()
	picker.find_child("meteor", true, false).pressed.emit()
	point("staff_fire")
	_key(picker, KEY_G)
	check(body.skill_f_id == Skills.DEFAULT_F and not hall.picking_skill(), "A stale panel cannot equip after leaving the lectern")
	body.global_position = at
	world._try_interact()
	picker.find_child("pyromancer", true, false).pressed.emit()
	_key(picker, KEY_F)
	world._tick_frame(0.0)
	check(body.skill_id == "pyromancer" and body.skill_f_id == Skills.DEFAULT_F, "F equips only the primary skill")
	world._try_interact()
	picker.find_child("ember_edge", true, false).pressed.emit()
	_key(picker, KEY_ENTER)
	world._tick_frame(0.0)
	check(not hall.picking_skill() and body.skill_id == "ember_edge" and band.skill_for(player_id) == "ember_edge" \
		and body.skill_f_id == Skills.DEFAULT_F, "Enter equips the previewed skill on F only")
	world._try_interact()
	picker._equip_secondary.pressed.emit()
	world._tick_frame(0.0)
	world._try_interact()
	check(body.skill_id == "ember_edge" and body.skill_f_id == "ember_edge" and picker._equip.disabled and picker._equip_secondary.disabled,
		"Clicking G can bind the same skill on both keys; both buttons then disable")
	_key(picker, KEY_G)
	check(hall.picking_skill(), "The keyboard cannot reapply a disabled binding")
	picker.find_child("grapple_hook", true, false).pressed.emit()
	_key(picker, KEY_G)
	world._tick_frame(0.0)
	check(not hall.picking_skill() and body.skill_id == "ember_edge" and body.skill_f_id == "grapple_hook" \
		and band.skill_for(player_id, true) == "grapple_hook", "G equips the preview separately from F")

func run() -> void:
	clean()
	var purse = root.get_node("PlayerState")
	purse.save_path = PURSE
	purse.reset(false)
	ledger = root.get_node("Roguelite")
	ledger.save_path = A
	ledger.reset(false)
	band = root.get_node("Warband")
	band.save_path = CAMPAIGN
	band.reset_state()
	var flow = root.get_node("GameFlow")
	flow.active = false
	flow.world_start = "town"
	world = load(WORLD).instantiate()
	root.add_child(world)
	current_scene = world
	for frame in 2400:
		if world.controller != null and world.controller.body_for_peer(1) != null and world.town != null and is_instance_valid(world.town.armory):
			break
		await physics_frame
	body = world.controller.body_for_peer(1)
	check(is_instance_valid(body), "living controlled body")
	if not is_instance_valid(body):
		quit(1)
		return
	player_id = world.controller.player_of(body)
	var fresh: Dictionary = band.to_dict()
	press("staff_fire")
	check(main_hand() == "staff_fire" and body.rig.staff_active, "the staff replaces the starting weapon")
	_old_books()
	await _skills()
	check(Rules.staff_cast(body.rig) == "fireball" and ledger.keys == 0,
		"the free Ember skill keeps Fireball as the right-click base cast")
	check(not band.choose_starter(player_id, "staff_fire", "ember_edge").ok \
		and not world.town.armory.starter_rows(body).any(func(row): return row.ability == "ember_edge"),
		"Ember Edge is not a staff starter, even for its former owner")
	press("staff_bone")
	check(Rules.starter_options_for_item(State.ITEMS.staff_bone) == ["fireball", "splinter_bolt", "orrery_seed"],
		"Bone Staff keeps its original starter lessons without Ember Edge")
	check(not band.choose_starter(player_id, "staff_bone", "ember_edge").ok,
		"the authority rejects Ember Edge while holding the Bone Staff")
	check(not world.town.armory.starter_rows(body).any(func(row): return row.ability == "ember_edge"),
		"Bone Staff's actual Starter Rites do not offer Ember Edge")
	learn("staff_bone", "splinter_bolt")
	check(Rules.staff_cast(body.rig) == "splinter_bolt", "Bone Staff retains its chosen spell starter")
	press("bow_long")
	check(main_hand() == "bow_long" and body.rig.weapon == "bow" and body.skill_id == "ember_edge" and body.skill_f_id == "grapple_hook",
		"the bow replaces the staff without replacing F or G")
	body.pending_shot_seq = 71
	world.controller.apply_action(player_id, "throw", {"aim": "invalid", "shot_seq": 72})
	check(body.pending_shot_seq == 71, "A non-Throw skill cannot steal or retire a pending bow sequence")
	body.pending_shot_seq = 0
	press("staff_fire")
	check(Rules.primary_starter(body.rig) == "fireball" and body.skill_id == "ember_edge", "switching weapons preserves both bindings")
	band.save_state()
	band.from_dict(fresh)
	world.controller.refresh_gear(player_id)
	check(body.skill_id == "throw" and body.skill_f_id == Skills.DEFAULT_F and band.load_state() \
		and band.skill_for(player_id) == "ember_edge" and body.skill_id == "ember_edge" \
		and band.skill_for(player_id, true) == "grapple_hook" and body.skill_f_id == "grapple_hook",
		"campaign restore redresses the live body with both saved skills")
	check(band.roster.starter_picks_of(player_id).get("staff_bone") == "splinter_bolt",
		"saving the Ember Staff choice preserves the Bone Staff's independent lesson")
	press("staff_fire")
	check(body.skill_id == "ember_edge" and Rules.staff_cast(body.rig) == "fireball",
		"equipping the restored staff retains both the manual skill and its base cast")
	press("bow_long")
	world.town.armory.prepare_room()
	point("shield_buckler")
	var keys_at_bow: int = ledger.keys
	check(not QM.use(world.town, body, "shield_buckler", "off").ok and main_hand() == "bow_long" and ledger.keys == keys_at_bow,
		"an unlocked shield still cannot evict a two-handed bow or debit its owner")
	press("sword_arming", true)
	check(main_hand() == "bow_long" and body.rig.held_off_id.is_empty() and ledger.keys == keys_at_bow,
		"free access still refuses an incompatible offhand without falling back to the main hand")
	for id in QM.Weapons.armory_ids():
		check(ledger.is_unlocked(id) and not field_visible(id), "a new zero-key player has no seal on " + id)
	point("bow_long")
	check(not QM.use(world.town, body, "sword_arming", "main").ok, "wrong pedestal refused")
	press("sword_arming")
	check(main_hand() == "sword_arming" and body.rig.weapon == "sword" and ledger.keys == 0, "R immediately fits the unlocked sword without keys")
	learn("sword_arming", "crosscut")
	check(Rules.primary_starter(body.rig) == "crosscut" and ledger.keys == 0,
		"a free lesson replaces the primary starter")
	press("hatchet_makeshift")
	check(Rules.primary_starter(body.rig) == "quick_cut", "another weapon in the same family retains its own starter")
	learn("hatchet_makeshift", "amber_hew")
	check(not band.choose_starter(player_id, "hatchet_makeshift", "silk_reprise").ok and Rules.primary_starter(body.rig) == "amber_hew",
		"an axe refuses the sword discipline even though both have the same family")
	press("sword_arming")
	check(ledger.keys == 0 and ledger.is_unlocked("sword_arming"), "repeated selection never spends a key")
	point("sword_arming")
	check(world.town.armory.prompt_line(body).contains("Shift+R"), "a one-handed main reveals the second hand choice at the stand")
	press("sword_arming", true)
	check(main_hand() == "sword_arming" and body.rig.held_off_id == "sword_arming" and band.is_armory_issue(player_id, "off") and ledger.keys == 0 and not band.pack_of(player_id).owns("sword_arming"),
		"both practice hands are available without minting a tradable copy")
	check(Rules.primary_starter(body.rig) == "quick_cut" and not band.choose_starter(player_id, "sword_arming", "crosscut").ok,
		"a matching pair neither auto-selects Three Strike nor accepts the displaced alternate")
	press("dagger_ironwood")
	check(main_hand() == "dagger_ironwood" and body.rig.weapon == "dual" and body.rig.main_hand_kind == "dagger", "R fits the dagger in the main hand beside the selected sword")
	check(Rules.primary_starter(body.rig) == "quick_stab", "the dagger does not inherit a sword lesson")
	check(body.rig.held_off_id == "sword_arming" and not world.town.armory.starter_rows(body).any(func(row): return row.weapon == "sword_arming"),
		"a different main preserves the offhand sword without teaching its lesson")
	var gallery = world.town.armory
	var alternate := "armory_starter:dagger_ironwood:needle_rush"
	var dual_rite := "armory_starter:dagger_ironwood:three_strike"
	var middle: Vector3 = gallery.service_point(alternate)
	gallery._refresh_bay()
	var stand = gallery.starter_bay.get_node("Rite1")
	check(gallery.starter_rows(body).map(func(row): return row.ability) == ["quick_stab", "three_strike", "moth_stitch"]
		and gallery.service_at(middle, body) == dual_rite and stand.title.text == "THREE STRIKE"
		and stand.prompt.text.contains("DUAL WIELD") and not gallery.starter_bay.get_node("Rite3").visible,
		"a mixed pair replaces only the middle lesson, on the stand and at its interaction point")
	var stale := "armory_starter:sword_arming:crosscut"
	check(not world.town.armory.use(body, stale), "the other weapon's pedestal cannot change this kit")
	press("shield_wood")
	check(not band.pack_of(player_id).owns("sword_arming"), "replacing a practice weapon grants no copy")
	gallery._refresh_bay()
	check(stand.ability == "needle_rush" and gallery.service_at(middle, body) == alternate
		and not band.choose_starter(player_id, "dagger_ironwood", "three_strike").ok,
		"a shield restores the original stand even with the same main and chosen starter, and rejects a stale dual pick")
	# A different, nonexistent personal file has the same default access, but
	# does not inherit the first player's currency.
	ledger.award_keys(7)
	ledger.save_path = B
	ledger.load_meta()
	check(not field_visible("sword_arming") and ledger.is_unlocked("sword_arming") and ledger.keys == 0,
		"switching to a new profile keeps practice access without borrowing keys")
	press("sword_arming", true)
	check(main_hand() == "dagger_ironwood" and body.rig.held_off_id == "sword_arming" and ledger.keys == 0,
		"a second player's zero-key profile can fit the offhand independently")
	learn("dagger_ironwood", "three_strike")
	check(stand.seal.visible and ledger.keys == 0, "taking the dual lesson marks the middle stand for free")
	press("shield_wood")
	check(Rules.primary_starter(body.rig) == "quick_stab", "the dual lesson grants nothing with a shield")
	check(band.save_state() and band.load_state(), "save and restore with the dual lesson stowed")
	press("sword_arming", true)
	check(Rules.primary_starter(body.rig) == "three_strike", "the saved dual lesson returns with the offhand weapon")
	press("sword_arming")
	check(ledger.keys == 0 and main_hand() == "sword_arming" and body.rig.held_off_id == "sword_arming", "R selects the same weapon for the main hand")
	ledger.save_meta()
	var other := Meta.new()
	other.save_path = B
	other.load_meta()
	check(other.keys == 0 and other.is_unlocked("sword_arming"), "another player's zero-key profile reloads with access")
	other.free()
	ledger.save_path = A
	ledger.load_meta()
	band.from_dict(fresh)
	press("sword_arming")
	check(main_hand() == "sword_arming" and ledger.keys == 7, "first player's balance survives free fitting on a fresh band")
	band.award_gold(1000)
	var purse_before: int = band.gold()
	var keys_before: int = ledger.keys
	ledger.unlocked.append("armor_plate_chest") # A stale unlock is not an armory entitlement.
	for id: String in ["armor_plate_chest", "armor_naked_chest", "torch_hand", "focus_tome", "wolf_pelt", "arrow", "healing_potion"]:
		var verb := "armory_item:" + id
		check(not world.town.armory.service_point(verb).is_finite() and not world.town.armory.use(body, verb),
			"retired stand has no footprint or interaction: " + id)
		check(not QM.use(world.town, body, id, "off").ok and not band.fit_armory(player_id, str(QM.State.ITEMS.get(id, {}).get("slot", "")), id, true).ok,
			"neither the counter nor an old direct issue request can supply " + id)
	ledger.unlocked.erase("armor_plate_chest")
	check(band.gold() == purse_before and ledger.keys == keys_before and band.pack_of(player_id).counts().is_empty(),
		"retired counters change neither purse, key balance nor physical ownership")
	press("shield_wood")
	check(main_hand() == "sword_arming" and body.rig.held_off_id == "shield_wood" and band.is_armory_issue(player_id, "off") and ledger.keys == keys_before,
		"the wooden shield is a free offhand issue")
	var sheet = world.paperdoll
	sheet.open(player_id)
	sheet.slot_rows.off.button.pressed.emit()
	check(sheet.action_buttons.unequip.is_visible_in_tree() and not sheet.action_buttons.drop.visible, "an issued shield can be returned, not dropped")
	sheet.action_buttons.unequip.pressed.emit()
	sheet.close()
	check(band.save_state() and band.load_state() and main_hand() == "sword_arming" and band.roster.equipped_of(player_id).off.is_empty() and not band.pack_of(player_id).owns("shield_wood"),
		"returning the shield clears the saved selection without taking the weapon or creating stock")
	press("shield_buckler")
	check(body.rig.held_off_id == "shield_buckler" and not field_visible("shield_buckler") and ledger.keys == keys_before,
		"the unlocked buckler fits without spending the retained balance")
	check(not world.town.armory.service_point("armory_starter:shield_buckler:shield_shove").is_finite() and not band.choose_starter(player_id, "shield_buckler", "shield_shove").ok,
		"a selected shield has no lesson or stale starter action")
	learn("sword_arming", "quick_cut")
	check(not band.roster.starter_picks_of(player_id).has("sword_arming"), "choosing the stock lesson removes the override")
	learn("sword_arming", "silk_reprise")
	# The fresh band loaded above has its own default primary binding. Select the
	# imbue again, this time with a sword and shield, before saving its kit.
	body.global_position = world.town.service_point(LECTERN)
	check(gallery.use(body, "armory_skill:ember_edge") and band.skill_for(player_id) == "ember_edge" \
		and gallery.use(body, "armory_skill:f:big_arrow") and band.skill_for(player_id, true) == "big_arrow",
		"A sword and shield can bind Ember Edge and Big Arrow alongside Silk Reprise")
	# The campaign saves practice access and the chosen lesson, not saleable kit.
	band.save_state()
	band.from_dict(fresh)
	check(band.load_state() and main_hand() == "sword_arming" and band.roster.equipped_of(player_id).off == "shield_buckler" and band.is_armory_issue(player_id, "off"), "both practice issues survive a campaign reload")
	check(band.roster.starter_picks_of(player_id).get("sword_arming") == "silk_reprise",
		"a campaign reload preserves this character's exact weapon starter")
	body.global_position = world.town.service_point("roguelite_portal")
	var director = world.roguelite
	var started: Dictionary = director.start_run()
	check(started.ok and director.level == 1, "stage one opens")
	if started.ok:
		check(director.gold() == State.STARTING_CREDITS and band.gold() == State.STARTING_CREDITS,
			"the opening floor replaces the accumulated town balance with starting gold")
		band.award_gold(37, true)
		check(not director.start_run().ok and director.gold() == State.STARTING_CREDITS + 37,
			"a rejected second start cannot erase a live run's earnings")
		var runner = director.player_for(body)
		check(not band.choose_skill(player_id, "throw").ok and not band.choose_skill(player_id, "throw", true).ok \
			and body.skill_id == "ember_edge" and body.skill_f_id == "big_arrow",
			"The chosen skills reach the run and neither can be changed in the field")
		check(runner.weapon_id == "sword_arming" and body.rig.held_off_id == "shield_buckler" and runner.armor.is_empty() and not world.inventory_action("drop", "worn", "off", "shield_buckler").ok,
			"stage one fields the practice pair but cannot drop an issued shield")
		check(runner.ability_level("silk_reprise") == 1 and runner.ability_level("shield_shove") == 0,
			"the run grants only the selected weapon technique")
		check(band.grant_gear(player_id, "shield_kite").ok and band.equip_player(player_id, "off", "shield_kite").ok and not band.pack_of(player_id).owns("shield_buckler") and not band.is_armory_issue(player_id, "off"),
			"a physical shield can replace the practice shield in the field without putting the loan in the pack")
		director._finish_run(false)
	press("dagger_ironwood")
	check(main_hand() == "dagger_ironwood" and body.rig.held_off_id == "shield_buckler" and band.pack_of(player_id).counts().is_empty(), "another one-hander keeps the shield without making loot")
	press("staff_fire")
	check(body.rig.staff_active and band.roster.equipped_of(player_id).off.is_empty() and not band.pack_of(player_id).owns("shield_buckler"),
		"a staff returns the practice shield without minting a copy")
	press("sword_arming")
	press("dagger_ironwood", true)
	check(band.save_state() and band.load_state() and body.rig.held_main_id == "sword_arming" and body.rig.held_off_id == "dagger_ironwood" and band.is_armory_issue(player_id, "off"),
		"a mixed weapon pair survives campaign reload as practice issues")
	body.global_position = world.town.service_point("roguelite_portal")
	if director.start_run().ok:
		check(director.gold() == State.STARTING_CREDITS and ledger.keys == keys_before,
			"starting over after a wipe resets gold but keeps banked keys")
		purse.load_state()
		check(band.gold() == State.STARTING_CREDITS, "reloading the purse cannot restore the previous run's gold")
		var runner = director.player_for(body)
		check(runner.weapon_id == "sword_arming" and body.rig.held_off_id == "dagger_ironwood" and runner.ability_level("silk_reprise") == 1 and runner.ability_level("quick_stab") == 0,
			"floor one keeps the offhand blade and grants only the main sword's chosen technique")
		director._finish_run(false)
	else:
		check(false, "a paired weapon kit may enter the field")
	for id in QM.Weapons.all_ids():
		press(id)
		check(main_hand() == id and ledger.keys == keys_before and not band.pack_of(player_id).owns(id),
			"every catalog weapon can be selected without keys or minting loot: " + id)
	press("sword_arming")
	for id: String in QM.State.ITEMS:
		if QM.State.ITEMS[id].category != "1h": continue
		var previous_main := main_hand()
		press(id, true)
		check(main_hand() == previous_main and body.rig.held_off_id == id and band.is_armory_issue(player_id, "off"),
			"the catalogue stand fits an offhand without replacing the main: " + id)
		press(id)
		check(main_hand() == id and body.rig.held_off_id == id and not band.pack_of(player_id).owns(id),
			"the same stand supplies a matching practice pair: " + id)
	world.queue_free()
	await process_frame
	await process_frame
	clean()
	print("ARMORY_EQUIPMENT_REGRESSION checks=%d failures=%d" % [checks, failed])
	quit(1 if failed else 0)
