extends SceneTree
## Real interaction/roster/rig/runner regression. Isolated campaign, purse and
## personal files; neither this nor `--script` may write the player's ledger.
const Rules = preload("res://scripts/ability_rules.gd")

const QM = preload("res://scripts/warband/armory_quartermaster.gd")
const Meta = preload("res://scripts/roguelite/roguelite_meta.gd")
const State = preload("res://scripts/player_state.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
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

func press(id: String, offhand: bool = false) -> void:
	point(id)
	var event := InputEventKey.new()
	event.keycode = KEY_G
	event.pressed = true
	event.shift_pressed = offhand
	world._unhandled_input(event)

func main_hand() -> String:
	return str(band.roster.equipped_of(merc).main)

func bar() -> Array[String]:
	var ids: Array[String] = []
	for slot in Rules.slots_for(body.rig):
		ids.append(str(body.ability.definition(slot).get("id", "")))
	return ids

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
	check(bar().has(ability), "the equipped body can fire the chosen " + ability)
	# The hand itself has not changed. Its HUD must invalidate the old skill
	# tile as well as the runner's grant, including its new icon and price.
	world.hud._refresh_skills()
	var slot := bar().find(ability)
	check(slot >= 0 and world.hud.ability_tiles()[slot]._icon.texture == Rules.icon_texture(ability),
		"the visible hotbar shows the technique just selected")

func field_visible(id: String) -> bool:
	var field: MeshInstance3D = world.town.armory.weapon_field(id)
	return is_instance_valid(field) and field.visible and not field.is_queued_for_deletion()

func dual_hands() -> void:
	check(band.fit_armory(merc, 0, "main", "bow_long", true).ok, "stage the stowed bow")
	check(band.fit_armory(merc, 1, "main", "hatchet_makeshift", true).ok, "stage a one-handed main")
	world._swap_weapon_set()
	press("dagger_ironwood", true)
	check(band.roster.active_weapon_set(merc) == 1 and main_hand() == "hatchet_makeshift" \
		and band.roster.equipped_of(merc).off == "dagger_ironwood" and body.rig.weapon == "dual" \
		and band.roster.weapon_set_pair(merc, 0).main == "bow_long",
		"Shift+G fits the offhand in the compatible set without replacing either main")
	var replica := Body.new()
	replica.authoritative = false
	root.add_child(replica)
	for id: String in State.ITEMS:
		if State.ITEMS[id].get("category") != "1h": continue
		ledger.grant_weapon(id)
		var previous_off: String = band.roster.equipped_of(merc).off
		press(id)
		check(main_hand() == id and band.roster.equipped_of(merc).off == previous_off,
			"G replaces only the main hand: " + id)
		press(id, true)
		check(main_hand() == id and band.roster.equipped_of(merc).off == id \
			and body.rig.weapon == "dual" and body.rig.held_main_id == id and body.rig.held_off_id == id \
			and body.rig.active_off_weapon.visible, "both hands can wield the same one-hander: " + id)
		var item: Dictionary = State.ITEMS[id]
		var expected: Dictionary = body.rig.DAGGER_DATA[item.index] if item.kind == "dagger" else body.rig.SWORD_DATA[item.index]
		check(body.rig.main_hand_kind == item.kind and body.rig.off_weapon_index == item.index \
			and is_equal_approx(body.rig.melee_base_damage("right"), expected.damage) \
			and is_equal_approx(body.rig.melee_base_damage("left"), expected.damage),
			"each hand retains the selected weapon's actual damage and model: " + id)
		replica.apply_snapshot(body.snapshot())
		check(replica.rig.weapon == "dual" and replica.rig.main_hand_kind == item.kind \
			and replica.rig.off_weapon_index == item.index \
			and is_equal_approx(replica.rig.melee_base_damage("right"), expected.damage) \
			and is_equal_approx(replica.rig.melee_base_damage("left"), expected.damage),
			"the body snapshot preserves both full weapon profiles: " + id)
		check(body.rig.blood_weapon_anchor("right") != body.rig.blood_weapon_anchor("left") \
			and body.rig.get_blade_base("right").distance_to(body.rig.get_blade_base("left")) > 0.1,
			"two identical weapons occupy separate hands: " + id)
		var pooled: int = band.stash.pooled_count(id)
		press(id, true)
		check(band.stash.pooled_count(id) == pooled, "repeated offhand selection creates no spare: " + id)
		for hand: String in ["right", "left"]:
			check(body.rig.begin_melee(hand, "overhead"), "%s can swing %s" % [hand, id])
			body.rig.abort_melee(hand)
		press("dagger_ironwood")
		check(body.rig.weapon == "dual" and body.rig.held_off_id == id and bar().has("quick_stab") \
			and body.rig.swing_weapon_class("right") == "dagger", "a dagger main keeps its attacks and starter beside " + id)
	replica.free()
	# Neither a bad slot nor an incompatible set can charge for an unlock.
	ledger.reset(false)
	var cost: int = ledger.unlock_cost_of("sword_arming")
	ledger.award_keys(cost)
	press("bow_long")
	world._swap_weapon_set()
	press("staff_fire")
	point("sword_arming")
	check(not QM.use(world.town, body, "sword_arming", "off").ok \
		and ledger.keys == cost and not ledger.is_unlocked("sword_arming") \
		and main_hand() == "staff_fire", "two two-handed sets refuse offhand purchase without payment")
	for id: String in ["sword_great", "bow_long", "staff_fire"]:
		point(id)
		check(not QM.use(world.town, body, id, "off").ok and ledger.keys == cost \
			and main_hand() == "staff_fire", "a two-handed weapon cannot occupy the offhand: " + id)
	press("hatchet_makeshift")
	band.roster.set_kit_locked(merc, true)
	press("sword_arming", true)
	check(ledger.keys == cost and not ledger.is_unlocked("sword_arming") \
		and band.roster.equipped_of(merc).off.is_empty(), "locked kits refuse offhand purchases")
	band.roster.set_kit_locked(merc, false)
	press("sword_arming", true)
	check(ledger.keys == 0 and ledger.is_unlocked("sword_arming") \
		and main_hand() == "hatchet_makeshift" and band.roster.equipped_of(merc).off == "sword_arming",
		"an offhand unlock pays once and leaves the main hand intact")
	press("sword_arming", true)
	check(ledger.keys == 0 and body.rig.weapon == "dual", "an unlocked offhand equips free")
	band.save_state()
	band.roster.unequip(merc, "off")
	check(band.load_state() and main_hand() == "hatchet_makeshift" \
		and band.roster.equipped_of(merc).off == "sword_arming", "the dual pair survives save and reload")
	var director = world.roguelite
	var started: Dictionary = director.start_run()
	check(started.ok, "a dual-wielding player enters the run")
	if started.ok:
		check(body.rig.weapon == "dual" and body.rig.held_main_id == "hatchet_makeshift" \
			and body.rig.held_off_id == "sword_arming", "the run carries both selected one-handers")
		director.swap_hands(body)
		check(body.rig.weapon == "bow" and not body.rig.off_weapon_active, "TAB stows both blades for the bow")
		director.swap_hands(body)
		check(body.rig.weapon == "dual" and body.rig.held_off_id == "sword_arming", "TAB restores the dual pair")
		director._finish_run(false)
	press("staff_fire")
	check(body.rig.staff_active and band.roster.equipped_of(merc).off.is_empty(),
		"equipping a two-hander clears the offhand")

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
	# Starting with the bow up, TAB and fit a staff into the hatchet's set.
	world._swap_weapon_set()
	press("staff_fire")
	check(main_hand() == "staff_fire" and band.roster.weapon_set_pair(merc, 0).main == "bow_long" and body.rig.staff_active,
		"the staff replaces the raised hatchet without displacing the bow")
	world._swap_weapon_set()
	check(main_hand() == "bow_long" and body.rig.weapon == "bow", "TAB brings the original bow back")
	press("staff_fire")
	check(main_hand() == "staff_fire" and band.roster.weapon_set_pair(merc, 1).main == "staff_fire",
		"equipping an open weapon never strips the stowed set, even for the same item")
	press("bow_long")
	world._swap_weapon_set()
	var cost := int(ledger.unlock_cost_of("sword_arming"))
	ledger.award_keys(cost + 2)
	world.town.armory.prepare_room()
	check(field_visible("sword_arming") and not field_visible("bow_long") and not field_visible("armor_plate_chest"),
		"only unopened weapon specimens carry a lock field")
	point("wolf_pelt")
	check(not QM.use(world.town, body, "sword_arming").ok, "wrong pedestal refused")
	point("sword_arming")
	band.roster.set_kit_locked(merc, true)
	check(not QM.use(world.town, body, "sword_arming").ok and ledger.keys == cost + 2, "locked kit refused before purchase")
	band.roster.set_kit_locked(merc, false)
	press("sword_arming")
	check(main_hand() == "sword_arming" and band.roster.active_weapon_set(merc) == 1 and body.rig.weapon == "sword", "G immediately wears a melee unlock")
	check(not field_visible("sword_arming"), "the key purchase removes the weapon field")
	learn("sword_arming", "crosscut")
	check(not bar().has("quick_cut") and bar().has("focus") and ledger.keys == 2,
		"a free lesson replaces the sword starter but leaves the body skill")
	press("hatchet_makeshift")
	check(bar().has("quick_cut") and not bar().has("crosscut"), "another weapon in the same family retains its own starter")
	learn("hatchet_makeshift", "amber_hew")
	check(not band.choose_starter(merc, "hatchet_makeshift", "silk_reprise").ok and bar().has("amber_hew"),
		"an axe refuses the sword discipline even though both have the same family")
	press("sword_arming")
	check(ledger.keys == 2 and ledger.is_unlocked("sword_arming"), "one permanent debit for repeated G")
	press("dagger_ironwood")
	check(main_hand() == "dagger_ironwood" and body.rig.weapon == "dagger", "free blade equips from an empty shelf")
	check(not bar().has("crosscut") and bar().has("quick_stab"), "the dagger does not inherit a sword lesson")
	var stale := "armory_starter:sword_arming:crosscut"
	check(not world.town.armory.use(body, stale), "the other weapon's pedestal cannot change this kit")
	var before := int(band.gold())
	check(not band.sell_gear("sword_arming").ok and band.gold() == before, "swapping an issued piece cannot fund the purse")
	# A previously nonexistent personal file must NOT inherit the ledger A
	# left in memory. The host campaign, even while wearing the piece, isn't a key.
	ledger.save_path = B
	ledger.load_meta()
	check(field_visible("sword_arming"), "swapping personal ledgers reseals a formerly open exhibit")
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
	world._swap_weapon_set() # choose the set to replace; leave the starter bow stowed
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
	world._swap_weapon_set() # bow up: the shield must seek the other, compatible set
	press("shield_wood")
	check(main_hand() == "sword_arming" and body.rig.shield_equipped and band.roster.active_weapon_set(merc) == 1, "shield raises the compatible melee set, preserving the bow")
	band.roster.set_kit_locked(merc, true)
	learn("sword_arming", "crosscut")
	learn("sword_arming", "quick_cut")
	check(not band.roster.starter_picks_of(merc).has("sword_arming") and not bar().has("crosscut"), "choosing the stock lesson removes the override")
	learn("sword_arming", "silk_reprise")
	band.roster.set_kit_locked(merc, false)
	learn("shield_wood", "tidegate")
	check(bar().has("silk_reprise") and not bar().has("shield_shove"), "each hand keeps its own discipline")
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
	check(band.roster.starter_picks_of(merc).get("sword_arming") == "silk_reprise" and band.roster.starter_picks_of(merc).get("shield_wood") == "tidegate",
		"a campaign reload preserves this mercenary's exact weapon and shield disciplines")
	body.global_position = world.town.service_point("roguelite_portal")
	var director = world.roguelite
	var started: Dictionary = director.start_run()
	check(started.ok and director.level == 1, "stage one opens")
	if started.ok:
		var runner = director.player_for(body)
		check(runner.active_set == 1 and runner.active_weapon_id() == "sword_arming" and body.rig.shield_equipped and body.rig.armor_piece("chest") == 2, "stage one wears the selected blade, fitted shield and armor")
		check(bar().has("silk_reprise") and bar().has("tidegate"), "the two chosen disciplines open the island with the kit")
		director.swap_hands(body)
		check(runner.active_weapon_id() == "bow_long" and body.rig.weapon == "bow" and not body.rig.shield_equipped, "TAB raises carried bow without shield")
		check(bar().has("snap_shot") and not bar().has("silk_reprise") and not bar().has("tidegate"), "stowed disciplines are not casts on the bow")
		director.swap_hands(body)
		check(body.rig.weapon == "sword" and body.rig.shield_equipped and body.rig.armor_piece("chest") == 2, "TAB restores blade, shield and cuirass together")
		check(bar().has("silk_reprise") and bar().has("tidegate"), "TAB back restores the choices, not the catalog defaults")
		director._finish_run(false)
	press("dagger_ironwood")
	check(main_hand() == "dagger_ironwood" and not band.sell_gear("sword_arming").ok, "save/reload cannot wash an issued serial into sale stock")
	dual_hands()
	world.queue_free()
	await process_frame
	await process_frame
	clean()
	print("ARMORY_EQUIPMENT_REGRESSION checks=%d failures=%d" % [checks, failed])
	quit(1 if failed else 0)
