extends SceneTree
## Phase 0 contract regression for Ghost of the Warband: the shared enums line up
## with the vocabulary this game already ships, the 10% overkill and downed rules
## answer at every boundary, and each player's gear and the campaign's medicine
## survive transfers and reloads.

const Contracts = preload("res://scripts/warband/warband_contracts.gd")
const Rules = preload("res://scripts/equipment_rules.gd")
const StateScript = preload("res://scripts/player_state.gd")

const TEST_SAVE := "user://warband_contract_state.json"

var checks := 0
var failures := 0

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("WARBAND_FAIL  ", message)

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
	# An isolated, fresh armory ledger: only its default rows may issue copies.
	root.get_node("Roguelite").reset(false)

	check_slots()
	check_overkill()
	check_gear_transfer(warband)
	check_armory_copies(warband)
	check_player_records(warband)
	check_persistence(warband)

	_remove_test_save()
	print("WARBAND_CONTRACT_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)

# --- slots -----------------------------------------------------------------

func check_slots() -> void:
	var ids: Array[String] = []
	for slot in Contracts.SLOT_ORDER:
		ids.append(Contracts.slot_id(slot))
	# The page lists the steel first, in the order a body is armed. The wire ids
	# keep their own order, so the two only have to name the same seven slots.
	var listed := ids.duplicate()
	listed.sort()
	var known: Array = Rules.SLOTS.duplicate()
	known.sort()
	check(listed == known,
		"SlotType ids must be exactly EquipmentRules.SLOTS, got %s" % str(ids))
	check(ids.slice(0, 2) == ["main", "off"],
		"and the paperdoll order is steel first, got %s" % str(ids))
	check(Contracts.slot_id(Contracts.SlotType.BOOTS) == "feet", "BOOTS is the existing feet id")
	check(Contracts.slot_id(Contracts.SlotType.OFF_HAND) == "off", "OFF_HAND is the existing off id")
	check(Contracts.slot_from_id("feet") == Contracts.SlotType.BOOTS, "feet round-trips")
	check(Contracts.slot_from_id("nope") == -1, "unknown ids are refused")
	check(Contracts.slot_from_id("neck") == -1 and Contracts.slot_from_id("ring1") == -1,
		"and a neck or a ring is not a slot any more")
	check(Contracts.slot_label(Contracts.SlotType.OFF_HAND) == "Off-Hand",
		"labels read as the design does")

	# Every catalog item must map onto exactly one weapon subtype.
	check(Contracts.weapon_subtype(StateScript.ITEMS["bow_short"]) == Contracts.WeaponSubType.BOW, "shortbow is a bow")
	check(Contracts.weapon_subtype(StateScript.ITEMS["sword_great"]) == Contracts.WeaponSubType.TWO_HAND, "greatsword is two-handed")
	check(Contracts.weapon_subtype(StateScript.ITEMS["dagger_iron"]) == Contracts.WeaponSubType.ONE_HAND, "dagger is one-handed")
	check(Contracts.weapon_subtype(StateScript.ITEMS["shield_buckler"]) == Contracts.WeaponSubType.SHIELD, "buckler is a shield")
	check(Contracts.weapon_subtype(StateScript.ITEMS["staff_fire"]) == Contracts.WeaponSubType.STAFF, "ember staff is a staff")
	check(Contracts.weapon_subtype(StateScript.ITEMS["focus_tome"]) == Contracts.WeaponSubType.TOME, "ash tome is a tome")
	check(Contracts.weapon_subtype(StateScript.ITEMS["focus_skull"]) == Contracts.WeaponSubType.SKULL, "bone skull is a skull")
	check(Contracts.weapon_subtype(StateScript.ITEMS["bandage_linen"]) == Contracts.WeaponSubType.NONE, "a bandage is not a weapon")
	for item_id in StateScript.ITEMS:
		var item: Dictionary = StateScript.ITEMS[item_id]
		var subtype := Contracts.weapon_subtype(item)
		if str(item.get("category", "")) == "focus":
			check(subtype in [Contracts.WeaponSubType.SKULL, Contracts.WeaponSubType.TOME],
				"%s must be a skull or a tome" % item_id)
	check(Contracts.two_handed_item(StateScript.ITEMS["sword_great"]), "2H leaves no off hand")
	check(not Contracts.two_handed_item(StateScript.ITEMS["shield_buckler"]), "a shield is not two-handed")

# --- 10% overkill ----------------------------------------------------------

func check_overkill() -> void:
	var clean := Contracts.resolve_damage(100.0, 100.0, 100.0)
	check(int(clean["state"]) == Contracts.HealthState.DOWNED, "an exactly-lethal hit downs, never kills")
	check(bool(clean["downed"]) and not bool(clean["died"]), "exactly lethal sets downed")
	check(is_equal_approx(float(clean["overkill"]), 0.0), "exactly lethal is zero overkill")

	var light := Contracts.resolve_damage(100.0, 100.0, 105.0)
	check(int(light["state"]) == Contracts.HealthState.DOWNED, "-5% overkill downs")
	var edge := Contracts.resolve_damage(100.0, 100.0, 110.0)
	check(int(edge["state"]) == Contracts.HealthState.DOWNED, "exactly -10% still downs")
	check(is_equal_approx(float(edge["overkill"]), 10.0), "the edge overkill is 10")
	var heavy := Contracts.resolve_damage(100.0, 100.0, 110.01)
	check(int(heavy["state"]) == Contracts.HealthState.DEAD, "more than -10% kills outright")
	check(bool(heavy["died"]) and not bool(heavy["downed"]), "heavy overkill is a death")

	var survived := Contracts.resolve_damage(100.0, 100.0, 40.0)
	check(int(survived["state"]) == Contracts.HealthState.ALIVE, "a non-lethal hit stays alive")
	check(is_equal_approx(float(survived["health"]), 60.0), "non-lethal health is subtracted once")
	check(not bool(Contracts.resolve_damage(100.0, 100.0, 0.0)["ok"]), "a zero hit is not a hit")

	# The same rule measured against a bigger pool: 10% of 100 is 10, not 10% of
	# the damage. A 120-damage hit on 50 max health overkills by 70 and kills.
	var big := Contracts.resolve_damage(50.0, 50.0, 120.0)
	check(int(big["state"]) == Contracts.HealthState.DEAD, "threshold scales with max health")
	check(Contracts.finishes_downed(100.0, 10.0) == false, "a light blow cannot finish a downed body")
	check(Contracts.finishes_downed(100.0, 10.5) == true, "a heavy blow finishes a downed body")
	check(Contracts.REVIVE_CHANNEL_SECONDS == 5.0, "the revive channel is five seconds")

# --- gear hand-offs --------------------------------------------------------

func check_gear_transfer(warband) -> void:
	warband.reset_state()
	var roster = warband.roster
	var blade := "dagger_iron"
	var ash: int = warband.ensure_host_player()
	var corvin: int = warband.enlist_player("Corvin", [ash])
	warband.enter_field(ash)
	warband.enter_field(corvin)
	var giver = warband.pack_of(corvin)
	var receiver = warband.pack_of(ash)
	var serial: int = giver.add(blade)
	check(warband.equip_player(corvin, "main", blade).ok, "The giver can wear their own dagger.")
	var before: Dictionary = warband.to_dict()
	check(warband.equip_player(ash, "head", blade).get("ok") == false,
		"the receiver cannot wear a dagger as a helm")
	check(warband.to_dict() == before, "an invalid slot does not mutate either player's gear")
	check(not warband.equip_player(ash, "main", blade).ok and warband.to_dict() == before,
		"another player's worn dagger is not a spare")
	check(warband.unequip_player(corvin, "main") == blade and giver.serials_of(blade) == [serial], "Unequip returns the original copy to its owner.")
	check(not warband.equip_player(ash, "main", blade).ok and not warband.take_player_drop(ash, "pack", blade).ok, "Another player cannot equip or drop someone else's carried gear.")
	var dropped: Dictionary = warband.take_player_drop(corvin, "pack", blade)
	check(dropped.ok and dropped.item_id == blade and not giver.owns(blade) and not warband.take_player_drop(corvin, "pack", blade).ok, "Dropping consumes the giver's real copy once.")
	check(warband.grant_gear(ash, dropped.item_id).ok and receiver.count(blade) == 1 and roster.equipped_of(ash).main == "bow_twig", "The recipient carries the recovered copy without changing their loadout.")
	check(warband.equip_player(ash, "main", blade).ok and roster.equipped_of(ash).main == blade and not receiver.owns(blade), "The recipient can explicitly equip the transferred blade.")

	var worn: Dictionary = warband.to_dict()
	check(not warband.equip_player(ash, "off", blade).ok and warband.to_dict() == worn,
		"wearing a dagger does not supply a second copy for the off hand")
	check(not warband.equip_player(ash, "main", "sword_great").ok and warband.to_dict() == worn,
		"an unowned weapon cannot replace the worn blade")
	var second: int = receiver.add(blade)
	check(warband.equip_player(ash, "off", blade).ok and roster.equipped_of(ash).main == blade and roster.equipped_of(ash).off == blade and not receiver.owns(blade), "Two owned daggers can fill both hands.")
	receiver.add("shield_wood")
	check(warband.equip_player(ash, "off", "shield_wood").ok and roster.equipped_of(ash).main == blade and receiver.serials_of(blade) == [second],
		"a shield replaces only the offhand copy")
	warband.grant_gear(ash, "sword_great")
	check(roster.equipped_of(ash).main == blade and roster.equipped_of(ash).off == "shield_wood", "Taking a two-hander leaves both hands alone.")
	check(warband.equip_player(ash, "main", "sword_great").ok and roster.equipped_of(ash).off == "", "Equipping the two-hander clears the shield.")
	check(receiver.count(blade) == 2 and receiver.count("shield_wood") == 1 and giver.count(blade) == 0, "Both displaced pieces return to the recipient's pack.")
	check(not warband.equip_player(ash, "off", "shield_wood").ok and receiver.count("shield_wood") == 1, "The two-handed grip refuses a shield without spending it.")
	warband.equip_player(ash, "main", blade)
	warband.equip_player(ash, "off", blade)
	check(warband.take_player_drop(ash, "worn", "main", blade).ok and receiver.serials_of(blade) == [second] and roster.equipped_of(ash).off == "", "Dropping the main dagger drops one copy and packs the other under its original serial.")
	check(not warband.equip_player(ash, "off", blade).ok and receiver.serials_of(blade) == [second], "A weapon cannot be equipped offhand while the main hand is empty.")

func check_armory_copies(warband) -> void:
	warband.reset_state()
	var roster = warband.roster
	var ash: int = warband.ensure_host_player()
	var corvin: int = warband.enlist_player("Corvin", [ash])
	var starter := "sword_makeshift"
	var host_pack = warband.pack_of(ash)
	var guest_pack = warband.pack_of(corvin)
	check(host_pack.add(starter) < 0 and warband.fit_armory(ash, "main", starter, true).ok and warband.is_armory_issue(ash, "main"), "The town armory selects an issue and cannot create a physical copy.")
	check(warband.fit_armory(corvin, "main", starter, true).get("ok") == true,
		"a confirmed armory issue equips the second body without a spare")
	check(roster.equipped_of(ash)["main"] == starter and roster.equipped_of(corvin)["main"] == starter
		and warband.is_armory_issue(corvin, "main") and not host_pack.owns(starter),
		"a second issued starter sword does not strip the first body or leave a spare")
	check(not warband.fit_armory(ash, "off", starter, true).ok and not warband.fit_armory(corvin, "off", starter, true).ok, "Town armory issues only main-hand starter kits, never offhand loans.")
	check(roster.equipped_of(ash).chest == "armor_starter_sword_chest", "Selecting the starter sword equips zero-bonus starter garb.")
	check(warband.unequip_player(corvin, "main") == starter and not guest_pack.owns(starter) and warband.practice_weapon_of(corvin) == "", "Putting down a practice loan selects unarmed and never creates stock.")
	check(roster.equipped_of(corvin).off == "" and not warband.is_armory_issue(corvin, "off"), "Taking off the practice main leaves the offhand empty.")
	warband.enter_field(ash)
	warband.enter_field(corvin)
	check(not warband.fit_armory(ash, "main", "staff_makeshift", true).ok, "A stale armory action cannot change a field kit or its practice choice.")

	# Separately fitted ordinary copies remain distinct across a save and reload.
	var blade := "dagger_iron"
	var host_copy: int = host_pack.add(blade)
	var guest_copy: int = guest_pack.add(blade)
	check(warband.equip_player(ash, "main", blade).ok and warband.equip_player(corvin, "main", blade).ok,
		"both players take a real copy")
	var host_off_copy: int = host_pack.add(blade)
	check(warband.equip_player(ash, "off", blade).ok and not host_pack.owns(starter), "Owned offhand steel may replace an issue without converting the loan into a spare.")
	warband.save_checkpoint("field", "trail", Vector3(0, 0, -90))
	var saved_copy: Dictionary = warband.to_dict(true)
	warband.reset_state()
	warband.from_dict(saved_copy)
	warband.unequip_player(corvin, "main")
	check(warband.pack_of(corvin).serials_of(blade) == [guest_copy] and warband.roster.equipped_of(ash).main == blade, "Returning the guest's copy leaves the host's original in hand.")
	warband.unequip_player(ash, "main")
	check(warband.pack_of(ash).serials_of(blade) == [host_copy, host_off_copy] and warband.pack_of(corvin).serials_of(blade) == [guest_copy], "Removing the paired main after reload returns both original serials to the host alone.")
	warband.equip_player(ash, "main", blade)
	warband.grant_gear(ash, "shield_wood")
	warband.equip_player(ash, "off", "shield_wood")
	warband.grant_gear(ash, "armor_mail_head")
	warband.equip_player(ash, "head", "armor_mail_head")
	warband.grant_gear(ash, "arrow", 3)
	var notifications: Array = []
	var on_changed := func(): notifications.append(true)
	warband.changed.connect(on_changed)
	warband.enter_town(ash)
	warband.enter_town(ash)
	warband.changed.disconnect(on_changed)
	var town_gear: Dictionary = warband.roster.equipped_of(ash)
	check(notifications.size() == 1 and town_gear.main == starter and town_gear.off == "" and town_gear.head == "armor_starter_sword_head" and warband.pack_of(ash).counts().is_empty() and warband.is_armory_issue(ash, "main"), "Returning discards field gear once and restores the chosen starter kit and zero-bonus starter garb.")
	check(not warband.grant_gear(ash, blade).ok and not warband.take_player_drop(ash, "worn", "main", starter).ok and warband.pack_of(corvin).count(blade) == 1, "Town rejects stale field transactions without stripping another player still in the field.")
	warband.enter_town(corvin)
	check(warband.roster.equipped_of(corvin).main == "" and warband.pack_of(corvin).counts().is_empty(), "An unarmed practice choice stays unarmed on return.")

func check_player_records(warband) -> void:
	warband.reset_state()
	var host: int = warband.ensure_host_player()
	var balance: int = warband.gold()
	var first: int = warband.enlist_player("Traveler", [host])
	var second: int = warband.enlist_player("Traveler", [host, first])
	check(first > 0 and second > 0 and first != second and warband.roster.count() == 3,
		"two connected guests with the same display name get separate characters")
	check(warband.ensure_host_player() == host and warband.gold() == balance,
		"joining never replaces the host or charges the campaign purse")
	check(warband.enlist_player("Traveler", [host, second]) == first and warband.roster.count() == 3,
		"reconnecting resumes the available guest record instead of minting one")
	check(not warband.buy_gear("sword_short").ok and not warband.pack_of(host).owns("sword_short"),
		"the supply counter cannot sell a weapon")
	check(warband.buy_gear("bandage_linen").ok and warband.supply_count("bandage") == 1
		and not warband.pack_of(host).owns("bandage_linen"),
		"a purchased bandage is counted in campaign supplies, not a personal pack")

# --- persistence -----------------------------------------------------------

func check_persistence(warband) -> void:
	warband.reset_state()
	var host: int = warband.ensure_host_player()
	var guest: int = warband.enlist_player("Kestrel", [host])
	warband.enter_field(guest)
	warband.grant_gear(guest, "club_makeshift", 2)
	warband.save_checkpoint("field", "trail", Vector3(0, 0, -90))
	var before : String = warband.describe()
	var player_count: int = warband.roster.count()
	var snapshot: Dictionary = warband.to_dict(true)
	check(not warband.save_state() and not warband.load_state(),
		"warband state is strictly session-level and never reads or writes disk")
	warband.reset_state()
	check(warband.roster.count() == 0 and warband.supply_count("bandage") == 0 and warband.supply_count("potion") == 0,
		"reset clears the roster and supplies")
	warband.from_dict(snapshot)
	check(warband.roster.count() == player_count and warband.roster.name_of(guest) == "Kestrel", "player identities survive snapshot restore")
	check(warband.pack_of(guest).count("club_makeshift") == 2 and not warband.pack_of(host).owns("club_makeshift"), "The guest's pack survives snapshot restore without moving into the host's pack.")
	check(warband.describe() == before, "the snapshot round-trips exactly")
