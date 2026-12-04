extends SceneTree
## Real interaction/roster/rig/runner regression. Isolated campaign, purse and
## personal files; neither this nor `--script` may write the player's ledger.

const QM = preload("res://scripts/warband/armory_quartermaster.gd")
const Meta = preload("res://scripts/roguelite/roguelite_meta.gd")
const State = preload("res://scripts/player_state.gd")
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
var merc: int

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

func press(id: String) -> void:
	point(id)
	world._try_interact() # the real G dispatcher

func main_hand() -> String:
	return str(band.roster.equipped_of(merc).main)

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
		if world.controller != null and world.controller.active_body() != null and world.town != null and is_instance_valid(world.town.armory):
			break
		await physics_frame
	body = world.controller.active_body()
	check(is_instance_valid(body), "living controlled body")
	if not is_instance_valid(body):
		quit(1)
		return
	merc = world.controller.merc_of(body)
	var fresh: Dictionary = band.to_dict()
	body.global_position = world.town.armory.service_point("armory_enter")
	world._try_interact()
	check(world.town.armory.contains(body.global_position), "G enters the hall")
	var cost := int(ledger.unlock_cost_of("sword_arming"))
	ledger.award_keys(cost + 2)
	point("wolf_pelt")
	check(not QM.use(world.town, body, "sword_arming").ok, "wrong pedestal refused")
	point("sword_arming")
	band.roster.set_kit_locked(merc, true)
	check(not QM.use(world.town, body, "sword_arming").ok and ledger.keys == cost + 2, "locked kit refused before purchase")
	band.roster.set_kit_locked(merc, false)
	press("sword_arming")
	check(main_hand() == "sword_arming" and band.roster.active_weapon_set(merc) == 1 and body.rig.weapon == "sword", "G immediately wears a melee unlock")
	press("sword_arming")
	check(ledger.keys == 2 and ledger.is_unlocked("sword_arming"), "one permanent debit for repeated G")
	press("dagger_ironwood")
	check(main_hand() == "dagger_ironwood" and body.rig.weapon == "dagger", "free blade equips from an empty shelf")
	var before := int(band.gold())
	check(not band.sell_gear("sword_arming").ok and band.gold() == before, "swapping an issued piece cannot fund the purse")
	# A previously nonexistent personal file must NOT inherit the ledger A
	# left in memory. The host campaign, even while wearing the piece, isn't a key.
	ledger.save_path = B
	ledger.load_meta()
	check(not ledger.is_unlocked("sword_arming") and ledger.keys == 0, "fresh local profile has no borrowed keys")
	point("sword_arming")
	check(not QM.use(world.town, body, "sword_arming").ok and main_hand() == "dagger_ironwood", "second player is not lent first player's purchase")
	ledger.award_keys(cost)
	press("sword_arming")
	check(ledger.keys == 0 and main_hand() == "sword_arming", "second file pays its own price")
	var other := Meta.new()
	other.save_path = B
	other.load_meta()
	check(other.keys == 0 and other.is_unlocked("sword_arming"), "second player's sealed receipt reloads")
	other.free()
	ledger.save_path = A
	ledger.load_meta()
	band.from_dict(fresh)
	press("sword_arming")
	check(main_hand() == "sword_arming" and ledger.keys == 2, "first player's durable right arms a fresh band for free")
	band.spend_gold(band.gold())
	point("armor_plate_chest")
	check(not QM.use(world.town, body, "armor_plate_chest").ok and not band.stash.owns("armor_plate_chest", band.roster), "empty purse cannot acquire armor")
	band.award_gold(250)
	# A genuine stashed two-hander makes both pairs unavailable to a shield.
	band.stash.add("sword_great")
	band.equip_merc(merc, "main", "sword_great")
	before = band.gold()
	point("shield_buckler")
	check(not QM.use(world.town, body, "shield_buckler").ok and band.gold() == before and main_hand() == "sword_great", "impossible offhand fit changes neither purse nor hand")
	press("sword_arming")
	before = band.gold()
	press("armor_plate_chest")
	press("armor_plate_chest")
	check(band.gold() == before - int(State.ITEMS.armor_plate_chest.price) and body.rig.armor_piece("chest") == 2, "worn armor bought once and visible")
	var rag_cost := 0 if band.stash.owns("armor_naked_chest", band.roster) else int(State.ITEMS.armor_naked_chest.price)
	press("armor_naked_chest")
	check(band.roster.equipped_of(merc).chest == "armor_naked_chest" and band.stash.pooled_count("armor_plate_chest") == 1, "rags restore the slot and release armor")
	press("armor_plate_chest")
	check(band.gold() == before - int(State.ITEMS.armor_plate_chest.price) - rag_cost, "existing armor re-equipped without repurchase")
	var peer_merc := int(band.add_mercenary("Guest", {"off": "shield_kite"}))
	band.roster.set_player(peer_merc, true)
	point("shield_kite")
	check(not QM.use(world.town, body, "shield_kite").ok and band.roster.equipped_of(peer_merc).off == "shield_kite", "no theft from another player's worn slot")
	band.roster.remove(peer_merc)
	press("bow_long")
	press("shield_wood")
	check(main_hand() == "sword_arming" and body.rig.shield_equipped and band.roster.active_weapon_set(merc) == 1, "shield raises the compatible melee set, preserving the bow")
	before = band.gold()
	var held := int(band.supply_count("potion"))
	press("wolf_pelt")
	press("arrow")
	check(band.gold() == before and band.stash.pooled_count("wolf_pelt") == 0 and band.stash.pooled_count("arrow") == int(fresh.stash.pooled.get("arrow", []).size()), "ammo and salvage inspect without sale")
	press("healing_potion")
	check(band.gold() == before - int(State.ITEMS.healing_potion.price) and band.supply_count("potion") == held + 1, "medicine charges its real price into real stock")
	# Reopen campaign gear, then actually enter the first island wearing it.
	band.save_state()
	band.from_dict(fresh)
	check(band.load_state() and main_hand() == "sword_arming" and band.roster.equipped_of(merc).off == "shield_wood", "saved active set and offhand reopen")
	body.global_position = world.town.armory.service_point("armory_exit")
	world._try_interact()
	var director = world.roguelite
	var started: Dictionary = director.start_run()
	check(started.ok and director.level == 1, "stage one opens")
	if started.ok:
		var runner = director.player_for(body)
		check(runner._active_slot == "melee" and runner.melee_id == "sword_arming" and body.rig.shield_equipped and body.rig.armor_piece("chest") == 2, "stage one wears the selected blade, fitted shield and armor")
		director.swap_hands(body)
		check(runner.ranged_id == "bow_long" and body.rig.weapon == "bow" and not body.rig.shield_equipped, "TAB raises carried bow without shield")
		director.swap_hands(body)
		check(body.rig.weapon == "sword" and body.rig.shield_equipped and body.rig.armor_piece("chest") == 2, "TAB restores blade, shield and cuirass together")
		director._finish_run(false)
	body.global_position = world.town.armory.service_point("armory_enter")
	world._try_interact()
	press("dagger_ironwood")
	check(main_hand() == "dagger_ironwood" and not band.sell_gear("sword_arming").ok, "save/reload cannot wash an issued serial into sale stock")
	world.queue_free()
	await process_frame
	await process_frame
	clean()
	print("ARMORY_EQUIPMENT_REGRESSION checks=%d failures=%d" % [checks, failed])
	quit(1 if failed else 0)
