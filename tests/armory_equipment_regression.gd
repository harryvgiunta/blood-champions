extends SceneTree
## Starter Armory & Starter Armor regression:
## - Exactly 3 starter kits exist in Hearthstead's Armory (Gnarled Staff,
##   Makeshift Sword, Twig Bow).
## - Gnarled Staff is melee-only to start with ZERO free innate spell.
## - Selecting any starter equips its weapon AND its 5 zero-bonus starter armor pieces
##   (0% damage reduction, distinct silhouettes per class).
## - No Town Skill Lectern, no Starter Rites, no retired/non-starter weapons/shields, no keys.
## - Runs start with zero unearned F/G/RMB skills; looting/equipping real armor replaces
##   zero-bonus starter garb and grants real armor defense.

const Rules = preload("res://scripts/ability_rules.gd")
const State = preload("res://scripts/player_state.gd")
const StarterKits = preload("res://scripts/roguelite/starter_kits.gd")
const ArmorData = preload("res://scripts/armor_data.gd")
const Weapons = preload("res://scripts/roguelite/weapon_registry.gd")
const QM = preload("res://scripts/warband/armory_quartermaster.gd")
const WORLD := "res://scenes/warband_world.tscn"
const BASE := "user://armory_equipment_regression_"
const A := BASE + "a.json"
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
		push_error("ARMORY_EQUIP_FAIL: " + label)


func clean() -> void:
	for path in [A, CAMPAIGN, PURSE]:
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
	for _frame in 2400:
		if world.controller != null and world.controller.body_for_peer(1) != null and world.town != null and is_instance_valid(world.town.armory):
			break
		await physics_frame
	body = world.controller.body_for_peer(1)
	check(is_instance_valid(body), "living controlled body")
	if not is_instance_valid(body):
		quit(1)
		return
	player_id = world.controller.player_of(body)
	var hall = world.town.armory
	var fresh: Dictionary = band.to_dict()

	# 1. Exact 3 starter kits in Town Armory, no Skill Lectern, no Starter Rites, no non-starters.
	var expected_starters := ["staff_makeshift", "sword_makeshift", "bow_twig"]
	var got_armory := Weapons.armory_ids()
	var got_default := Weapons.default_ids()
	var sorted_expected := expected_starters.duplicate()
	got_armory.sort()
	got_default.sort()
	sorted_expected.sort()
	check(got_armory == sorted_expected, "armory_ids is strictly the 3 starter weapons")
	check(got_default == sorted_expected, "default_ids is strictly the 3 starter weapons")
	check(Weapons.SHIELD_KEYS.is_empty(), "town armory issues no shields")
	check(not hall.service_point("armory_skills").is_finite() and not world.town.service_point("armory_skills").is_finite(),
		"town Skill Lectern is completely removed")
	check(not hall.service_point("armory_starter:bow_twig:heron_flight").is_finite()
		and not hall.service_point("armory_starter:staff_fire:fireball").is_finite(),
		"town Starter Rites pedestals are completely removed")
	check(body.skill_id == "" and body.skill_f_id == "" and band.skill_for(player_id) == "" and band.skill_for(player_id, true) == "",
		"new character starts with zero unearned F/G skills")

	# 2. Initial spawn kit is Twig Bow + Forest Scout zero-bonus starter armor.
	check(main_hand() == "bow_twig" and body.rig.weapon == "bow" and body.rig.bow_index == 5,
		"fresh character spawns with Twig Bow")
	check(is_zero_approx(body.rig.armor_reduction()),
		"starter armor grants 0%% damage reduction (got %.4f)" % body.rig.armor_reduction())

	# 3. Every one of the 3 starter kits equips its weapon + distinct zero-bonus starter armor.
	#    Gnarled Staff is strictly melee to start (zero innate spell).
	var visual_signatures := {}
	for id: String in expected_starters:
		press(id)
		var worn: Dictionary = band.roster.equipped_of(player_id)
		var expected_armor := StarterKits.armor_for_weapon(id)
		check(worn.main == id and worn.off == "", "starter stand equips %s with empty offhand" % id)
		if id == "staff_makeshift":
			check(body.rig.staff_active and Rules.staff_cast(body.rig) == "" and not body.has_staff_cast(),
				"Gnarled Staff equips as melee staff with zero free innate spell")
			check(not body.cast_staff_primary(world, Vector3.FORWARD),
				"Gnarled Staff RMB cast is refused until a spell is unlocked")
		check(band.is_armory_issue(player_id, "main") and band.pack_of(player_id).counts().is_empty(),
			"%s issues no tradable pack copy" % id)
		var sig: Array[int] = []
		for slot: String in ArmorData.SLOTS:
			var piece_id: String = str(expected_armor[slot])
			check(worn[slot] == piece_id and bool(State.ITEMS[piece_id].get("starter_armor", false)),
				"%s dresses zero-bonus starter %s (%s)" % [id, slot, worn[slot]])
			sig.append(int(body.rig.armor_piece(slot)))
		check(is_zero_approx(body.rig.armor_reduction()),
			"%s starter armor provides 0.0%% defense (got %.4f)" % [id, body.rig.armor_reduction()])
		check(body.rig.starter_armor_mask == 31, "%s sets all 5 starter armor mask bits" % id)
		var bare_idx := ArmorData.SET_IDS.find("naked")
		var naked_hands: Array = body.rig._armor_meshes.get("hands", {}).get(bare_idx, [])
		if int(body.rig.armor_piece("chest")) in [ArmorData.NONE, bare_idx]:
			check(not naked_hands.is_empty() and naked_hands[0].visible,
				"%s keeps bare arms visible under short-sleeved shirt" % id)
		var naked_feet: Array = body.rig._armor_meshes.get("feet", {}).get(bare_idx, [])
		if int(body.rig.armor_piece("legs")) in [ArmorData.NONE, bare_idx]:
			check(not naked_feet.is_empty() and naked_feet[0].visible,
				"%s keeps bare lower legs visible under shorts" % id)
		visual_signatures[str(sig)] = true
		check(ledger.keys == 0, "selecting %s costs zero keys" % id)
	check(visual_signatures.size() == 3, "all 3 starter kits wear visually distinct starter armor silhouettes (%d)" % visual_signatures.size())

	# 4. Non-starter & retired starter weapons, shields, offhand requests, and field gear are all refused.
	for banned: String in ["staff_fire", "staff_bone", "hatchet_makeshift", "dagger_ironwood",
			"bow_long", "bow_short", "bow_recurve", "xbow_heavy", "xbow_auto",
			"sword_short", "sword_arming", "sword_great", "dagger_iron", "shield_wood",
			"shield_buckler", "shield_kite", "armor_plate_chest", "torch_hand"]:
		var verb := "armory_item:" + banned
		check(not hall.service_point(verb).is_finite() and not hall.use(body, verb),
			"non-starter has no stand or interaction in Starter Armory: " + banned)
		check(not QM.use(world.town, body, banned, "main").ok and not band.fit_armory(player_id, "main", banned, true).ok,
			"quartermaster and warband refuse non-starter town issue: " + banned)
	check(not band.fit_armory(player_id, "off", "sword_makeshift", true).ok,
		"town armory refuses offhand practice issues")

	# 5. Selected starter kit stays strictly session-level (no disk saves), and legacy saved
	#    skills/starter picks (e.g. Meteor / Fire Nova from pre-overhaul town saves) are stripped cleanly in town.
	press("sword_makeshift")
	var chosen_snap: Dictionary = band.to_dict(true)
	check(not band.save_state() and not band.load_state(),
		"town equipment does not read or write disk save files")
	band.from_dict(fresh)
	world.controller.refresh_gear(player_id)
	check(main_hand() == "bow_twig", "fresh state restores default Twig Bow")
	band.from_dict(chosen_snap)
	world.controller.refresh_gear(player_id)
	check(main_hand() == "sword_makeshift" and body.rig.held_main_id == "sword_makeshift"
		and body.rig.active_sword.skin == "makeshift" and is_zero_approx(body.rig.armor_reduction()),
		"snapshot restore keeps Makeshift Sword and its zero-bonus Vanguard starter garb")
	var legacy_saved: Dictionary = band.to_dict(true)
	legacy_saved.roster.players[0]["skill_id"] = "meteor"
	legacy_saved.roster.players[0]["skill_f_id"] = "fire_nova"
	legacy_saved.roster.players[0]["starter_picks"] = {"sword_makeshift": "three_strike", "staff_bone": "orrery_seed"}
	band.from_dict(legacy_saved, false, true)
	world.controller.refresh_gear(player_id)
	check(band.skill_for(player_id) == "" and band.skill_for(player_id, true) == ""
		and body.skill_id == "" and body.skill_f_id == "",
		"legacy saved Meteor/Fire Nova skills are stripped on town load")
	check(band.roster.starter_picks_of(player_id).is_empty() and band.starter_choices(player_id, main_hand()).is_empty(),
		"legacy saved starter_picks are stripped in town")
	check(not band.choose_skill(player_id, "meteor").ok and not band.choose_skill(player_id, "fire_nova", true).ok,
		"town refuses equipping skills directly onto the town profile")
	check(not body.combat.begin_throw() and not body.combat.begin_throw(true),
		"pressing F or G in town fires no skills")
	world.paperdoll.open(player_id)
	check(not world.paperdoll._shelves.cells.has("skill:F") and not world.paperdoll._shelves.cells.has("skill:G"),
		"town inventory shows no F/G skills after loading a legacy save")
	world.paperdoll.close()

	# 6. Entering a run carries starter weapon + zero-bonus starter armor + zero F/G skills;
	#    equipping real armor replaces starter garb and grants actual defense.
	body.global_position = world.town.service_point("roguelite_portal")
	var director = world.roguelite
	var started: Dictionary = director.start_run()
	check(started.ok and director.level == 1, "stage one opens with Makeshift Sword kit")
	if started.ok:
		var runner = director.player_for(body)
		check(runner.weapon_id == "sword_makeshift" and runner.armor.is_empty(),
			"run starts with Makeshift Sword and zero run-armor bonuses")
		check(body.skill_id == "" and body.skill_f_id == "",
			"run starts with zero unearned F/G active skills")
		check(is_zero_approx(body.rig.armor_reduction()),
			"starter garb still gives 0%% armor in floor 1 until replaced by real loot")
		var real_chest := {"uid": "test_plate", "slot": "chest", "set": ArmorData.SET_IDS.find("plate"),
			"item_id": "armor_plate_chest", "name": "Iron Plate Cuirass", "rarity": "rare",
			"level": 1, "stats": {"max_hp_flat": 25}}
		check(runner.pack_armor(real_chest) and director.inventory_action(1, "equip", "run_pack", real_chest.uid, "").ok,
			"real looted chest armor packs and equips through RunDirector")
		check(body.rig.armor_reduction() > 0.0 and (body.rig.starter_armor_mask & (1 << ArmorData.SLOTS.find("chest"))) == 0,
			"equipping real chest armor replaces starter chest mask bit and grants real armor defense (%.3f)" % body.rig.armor_reduction())
		# Bind Lectern skills during the run and verify refresh_gear preserves them,
		# while ending the run wipes every slot cleanly back to empty in town.
		body.bind_skill_slot("f", "meteor")
		body.bind_skill_slot("g", "fire_nova")
		body.bind_skill_slot("1", "fly")
		body.bind_skill_slot("rmb", "fire_ray")
		world.controller.refresh_gear(player_id)
		check(body.skill_id == "meteor" and body.skill_f_id == "fire_nova" and body.skill_for_slot("1") == "fly",
			"refresh_gear preserves active Lectern skill bindings during a live run")
		director._finish_run(false)

	# 7. After wipe, player returns to town with chosen starter kit + zero-bonus starter armor
	#    and an empty town skill profile (no Meteor, Fire Nova, or leftover 1-4/RMB bindings).
	check(main_hand() == "sword_makeshift" and band.is_in_town(player_id) and band.pack_of(player_id).counts().is_empty(),
		"wipe returns player to town with chosen starter weapon and clean pack")
	check(is_zero_approx(body.rig.armor_reduction()),
		"return to town restores zero-bonus starter garb")
	check(body.skill_id == "" and body.skill_f_id == ""
		and body.extra_skills == {"rmb": "", "1": "", "2": "", "3": "", "4": ""},
		"return to town clears F, G, RMB, and 1-4 run skill bindings")
	check(band.skill_for(player_id) == "" and band.skill_for(player_id, true) == "",
		"warband town profile keeps empty skill slots after wipe")

	world.queue_free()
	await process_frame
	await process_frame
	clean()
	print("ARMORY_EQUIPMENT_REGRESSION checks=%d failures=%d" % [checks, failed])
	quit(1 if failed else 0)
