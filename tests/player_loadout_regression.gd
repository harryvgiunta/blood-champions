extends SceneTree
## Run with --headless --script tests/player_loadout_regression.gd.
const Campaign = preload("res://scripts/warband/warband_state.gd")
const Save = preload("res://scripts/save_file.gd")
const State = preload("res://scripts/player_state.gd")
const Looks = preload("res://scripts/warband/warband_looks.gd")
const PATH := "user://player_loadout_regression.json"
var failed := 0

func _initialize() -> void:
	call_deferred("run")

func check(condition: bool, description: String) -> void:
	if not condition:
		failed += 1
		push_error(description)

func run() -> void:
	var local := Campaign.new()
	var host := Campaign.new()
	local.save_path = PATH
	var player := local.ensure_host_player()
	var pack := local.pack_of(player)
	check(local.is_in_town(player) and pack.add("staff_bone") < 0 and not local.grant_gear(player, "staff_bone").ok and not local.equip_player(player, "main", "staff_bone").ok, "Town cannot receive field gear through either the pack or campaign transactions.")
	local.enter_field(player)
	var spare_bow := pack.add("bow_long")
	var peer := local.enlist_player("Kai")
	local.enter_field(peer)
	var twin := local.enlist_player("Kai", [peer])
	check(peer != twin and local.enlist_player("kai", [twin]) == peer, "A rejoining guest must recover their own unoccupied character.")
	check(local.enlist_player("Aldous") != player, "A joining name must never grant access to the host character.")
	check(pack.has_serial("bow_long", spare_bow) and local.is_armory_issue(peer, "main"), "New guests receive issued starters without taking a host-owned spare.")
	var blade := pack.add("sword_short")
	var board := pack.add("shield_kite")
	var dagger := pack.add("dagger_iron")
	check(local.equip_player(player, "main", "sword_short").ok and local.equip_player(player, "off", "shield_kite").ok, "A one-hander and shield fit together.")
	check(pack.serials_of("bow_long") == [spare_bow], "Replacing a borrowed starter must not mint a saleable copy.")
	var before_invalid := local.to_dict()
	check(not local.equip_player(player, "off", "bow_long").ok and local.to_dict() == before_invalid, "Rejecting an off-hand bow cannot alter either equipped or carried copies.")
	check(not local.equip_player(peer, "main", "sword_short").ok, "A human cannot strip another player's only sword.")
	check(local.grant_gear(player, "staff_bone").count == 1 and local.grant_gear(player, "staff_bone").count == 1, "Each acquired copy is booked even when the player already owns one.")
	check(pack.count("staff_bone") == 2 and local.roster.equipped_of(player).off == "shield_kite" and local.roster.equipped_of(player).main == "sword_short", "Receiving gear must not equip it or displace a shield.")
	check(local.equip_player(player, "off", "dagger_iron").ok and pack.has_serial("shield_kite", board) and not pack.owns("dagger_iron"), "Swapping the shield for a dagger returns only the shield.")
	check(local.equip_player(player, "main", "staff_bone").ok and pack.count("staff_bone") == 1 and local.roster.equipped_of(player).off == "", "Equipping a staff releases the offhand dagger.")
	check(pack.has_serial("sword_short", blade) and pack.has_serial("dagger_iron", dagger), "Both displaced weapons keep their original copy identity.")
	check(not local.equip_player(player, "off", "shield_kite").ok and local.roster.equipped_of(player).main == "staff_bone", "Fitting a blocked off-slot cannot unequip the main weapon.")
	check_hand_pairs()
	var enemy := State.build_enemy_loadout("sword_short", "dagger_iron", {})
	check(enemy.off == "dagger_iron" and enemy.off_weapon.kind == "dagger", "A hostile dual-wield rig still receives its second blade.")
	check(not local.take_player_drop(peer, "worn", "main", "bow_long").ok, "An issued starter cannot be dropped for somebody else to sell.")
	local.grant_gear(peer, "bow_long")
	check(local.equip_player(peer, "main", "bow_long").ok and not local.is_armory_issue(peer, "main") and not local.pack_of(peer).owns("bow_long"), "Equipping an owned copy of a worn loan returns the loan to the armory.")
	check(local.take_player_drop(peer, "worn", "main", "bow_long").ok, "After an explicit replacement, the paid copy may be dropped.")
	check(not local.take_player_drop(player, "worn", "main", "sword_short").ok, "A stale drop cannot strip the replacement weapon.")
	check(local.take_player_drop(player, "worn", "main", "staff_bone").ok and pack.count("staff_bone") == 1, "Dropping worn gear must not return another copy to the pack.")
	check(not local.take_player_drop(player, "worn", "main", "staff_bone").ok and local.roster.equipped_of(player).main == "", "A spent worn drop cannot replay.")
	local.save_checkpoint("field", "trail", Vector3(3, 0, -90))
	check(local.save_state(), "Could not seal an isolated character save.")
	var local_books := local.to_dict()
	host.ensure_host_player()
	host.fit_armory(host.host_player_id, "main", "staff_fire", true)
	host.save_path = PATH + ".host"
	host.checkpoint = local.checkpoint.duplicate(true)
	host.enter_field(host.host_player_id, true)
	host.grant_gear(host.host_player_id, "wolf_pelt", 2)
	local.lend(host.to_dict(), 435)
	check(local.gold() == 435 and local.roster.equipped_of(local.host_player_id).main == "staff_fire", "The borrowed campaign exposes the host's gear and purse.")
	check(local.pack_of(local.host_player_id).count("wolf_pelt") == 2 and not local.pack_of(local.host_player_id).remove("wolf_pelt"), "A loan exposes carried copies without granting local authority over them.")
	check(not local.save_state() and not local.spend_gold(1) and not local.equip_player(local.host_player_id, "main", "sword_short").ok, "A loan cannot spend, write, or mutate the host's gear locally.")
	check(host.save_state() and host.load_state() and host.is_in_town(host.host_player_id) and host.pack_of(host.host_player_id).counts().is_empty() and host.practice_weapon_of(host.host_player_id) == "staff_fire", "A live expedition is replicated, but its loot cannot ride an old trail bookmark into the save.")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(host.save_path))
	host.fit_armory(host.host_player_id, "main", "dagger_ironwood", true)
	host.fit_armory(host.host_player_id, "off", "dagger_ironwood", true)
	local.lend(host.to_dict(), 12)
	var mirrored := local.roster.equipped_of(local.host_player_id)
	check(mirrored.main == "dagger_ironwood" and mirrored.off == mirrored.main and local.is_armory_issue(local.host_player_id, "off"), "A borrowed town snapshot dresses both issued weapons without creating stock.")
	check(local.is_in_town(local.host_player_id) and local.pack_of(local.host_player_id).counts().is_empty(), "A town snapshot drops all earlier mirrored field inventory.")
	local.end_loan()
	check(local.to_dict() == local_books and Save.inspect(PATH).data == local_books, "Repeated host mirrors must neither replace the guest's local file nor lose their original gear.")
	check(local.load_state() and local.to_dict() == local_books, "Reopening the sealed file must preserve every owned copy and guest.")
	check(local.roster.equipped_of(player).main == "" and local.pack_of(player).count("staff_bone") == 1, "Loading empty hands must not infer a weapon from the pack or reissue a starter.")
	check(local.load_state(true) and local.is_in_town(player) and local.pack_of(player).counts().is_empty() and local.roster.equipped_of(player).main == "bow_long", "An explicit town load discards even a valid trail checkpoint's gear and restores only practice equipment.")
	migrate(local)
	local.free()
	host.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	print("PLAYER_LOADOUT_REGRESSION failures=", failed)
	quit(0 if failed == 0 else 1)

func check_hand_pairs() -> void:
	var blades: Array[String] = []
	for id: String in State.ITEMS:
		if State.ITEMS[id].category == "1h": blades.append(id)
	for main_id in blades:
		for off_id in blades:
			var kit := State.build_loadout(main_id, off_id, {})
			var item: Dictionary = State.ITEMS[off_id]
			check(kit.main == main_id and kit.off == off_id and not kit.shield and kit.get("off_weapon") == {"kind":item.kind, "index":item.index}, "%s + %s must identify both weapons for the rig." % [main_id, off_id])
	for main_id in ["", "bow_long", "staff_fire", "sword_great"]:
		var kit := State.build_loadout(main_id, "dagger_iron", {})
		check(kit.off == "" and not kit.has("off_weapon"), "A second blade needs a one-handed main: " + main_id)
	for off_id in ["shield_wood", "focus_tome"]:
		check(State.build_loadout("", off_id, {}).off == off_id, "An empty main hand still leaves room for " + off_id)

func migrate(campaign) -> void:
	var old := {"version":21, "party_mode":"defensive", "roster":{"next_id":7, "mercenaries":[
		{"id":5,"name":"Hired","kit_locked":true,"equipped":{"main":"sword_great"}},
		{"id":1,"name":"Aldous","health":74.0,"equipped":{"main":"sword_short","off":"dagger_makeshift","head":"armor_mail_head"},
			"starter_picks":{"sword_short":"crosscut","shield_kite":"tidegate","shield_wood":"rim_hook"},
			"active_set":1,"weapon_sets":[{"main":"bow_twig","off":""},{"main":"sword_short","off":"dagger_makeshift"}],"hotbar_order":["dash"]},
		{"id":6,"name":"Kai","player":true,"equipped":{"main":"staff_fire"}},
		{"id":3,"name":"Unmarked","equipped":{"main":"staff_bone"}}]},
		"supplies":{"bandage":4},"stash":{"pooled":{"wolf_pelt":[5]}},
		"worn_copies":{"1:main:1":{"item":"sword_short","ordinal":9},"1:off:1":{"item":"dagger_makeshift","ordinal":7},
			"1:main:0":{"item":"bow_twig","ordinal":-2},"5:main:0":{"item":"sword_great","ordinal":0}}}
	old.checkpoint = {"id":"field", "area":"trail", "position":[0,0,-90]}
	check(Save.write(PATH, old) and campaign.load_state(), "A previous campaign must load without forcing a new campaign.")
	check(campaign.host_player_id == 1 and campaign.roster.ids() == [1,6] and campaign.enlist_player("Kai") == 6, "Keep the named original host and human guest, never a hired or unmarked body.")
	var gear: Dictionary = campaign.roster.equipped_of(1)
	check(gear.main == "sword_short" and gear.off == "dagger_ironwood" and gear.head == "armor_mail_head" and campaign.roster.health_of(1) == 74.0, "Migration recovers the legal raised pair and the character's health.")
	check(campaign.roster.starter_picks_of(1) == {"sword_short":"crosscut"}, "Loading an old book removes shield lessons but keeps the sword lesson.")
	var host_pack = campaign.pack_of(1)
	check(campaign.worn_copies["1:off"].ordinal == 7 and not host_pack.owns("dagger_ironwood") and host_pack.has_serial("wolf_pelt", 5) and host_pack.count("bow_twig") == 0 and not campaign.pack_of(6).owns("wolf_pelt"), "Migration keeps the raised offhand's serial, assigns shared stock once and retires loans.")
	check(campaign.supply_count("bandage") == 4 and campaign.worn_copies["1:main"].ordinal == 9, "Medicine and raised-copy claims must survive migration.")
	var expected_look := Looks.profile_for(6)
	check(campaign.save_state() and campaign.load_state() and Looks.profile_for(campaign.enlist_player("Kai")) == expected_look, "Character identity and appearance must survive the new save format.")
	var clean: Dictionary = Save.inspect(PATH).data
	var written: Dictionary = clean.roster.players[0]
	check(not clean.has("stash") and not clean.has("party_mode") and not clean.roster.has("mercenaries") and not written.has("weapon_sets") and not written.has("hotbar_order") and not clean.worn_copies.has("5:main:0"), "Old shared stock, companion, key, and stowed-hand state must not leave the migration boundary.")
	var previous: Dictionary = campaign.to_dict()
	campaign.lend(previous, 0)
	campaign.lend(previous, 0)
	check(campaign.to_dict() == previous, "Repeated migration-free snapshots must not mint any additional copies.")
	campaign.end_loan()
	var prior := {"version":22, "host_player_id":4, "roster":{"players":[{"player_id":8, "name":"Kai", "equipped":{"main":"bow_long"}}, {"player_id":4, "name":"Host", "equipped":{"main":""}}]}, "stash":{"pooled":{"arrow":[1,7], "sword_short":[2]}}, "worn_copies":{"8:main":{"item":"bow_long", "ordinal":-2}}}
	prior.checkpoint = old.checkpoint
	campaign.from_dict(prior)
	var migrated: Dictionary = campaign.to_dict()
	campaign.from_dict(migrated)
	check(campaign.to_dict() == migrated and campaign.pack_of(4).counts() == {"arrow":2, "sword_short":1} and campaign.pack_of(8).counts().is_empty(), "Previous shared spares survive only in the saved host's pack, even when the guest was listed first.")
	check(campaign.roster.equipped_of(4).main == "" and campaign.is_armory_issue(8, "main"), "The previous format preserves empty hands and does not turn a worn loan into paid gear.")
	prior.erase("checkpoint")
	campaign.from_dict(prior)
	check(campaign.pack_of(4).counts().is_empty() and campaign.is_in_town(8) and campaign.is_armory_issue(8, "main") and campaign.practice_weapon_of(8) == "bow_long", "Without a trail checkpoint old shared spares disappear, but a documented practice loan survives.")
	var shield_save := {"version":25, "host_player_id":1, "roster":{"players":[{"player_id":1, "practice_weapon":"sword_short", "practice_shield":"shield_wood"}]}}
	campaign.from_dict(shield_save)
	var record: Dictionary = campaign.to_dict().roster.players[0]
	check(record.equipped.off == "shield_wood" and record.practice_offhand == "shield_wood" and not record.has("practice_shield") and campaign.is_armory_issue(1, "off"), "An old practice shield becomes an offhand issue, not a spare or a legacy save field.")
	var retired := {"version":Campaign.SAVE_VERSION, "host_player_id":1,
		"checkpoint":old.checkpoint, "roster":{"players":[{"player_id":1, "name":"Aldous",
			"gear_area":"trail", "equipped":{"main":"bow_twig"}, "practice_weapon":"bow_twig",
			"pack":{"copies":{"bow_twig":[4], "bow_short":[2]}, "next_serial":{"bow_twig":5, "bow_short":3}}}]},
		"worn_copies":{"1:main":{"item":"bow_twig", "ordinal":3}}}
	campaign.from_dict(retired)
	check(campaign.roster.equipped_of(1).main != "bow_twig" and campaign.practice_weapon_of(1) != "bow_twig"
		and not campaign.pack_of(1).owns("bow_twig") and campaign.pack_of(1).has_serial("bow_short", 2),
		"Removed Twig Bow copies, equipped claims and practice choices are discarded without affecting legal gear.")
	check(campaign.save_state() and campaign.load_state() and not campaign.pack_of(1).owns("bow_twig")
		and campaign.pack_of(1).has_serial("bow_short", 2), "Saving and reopening cannot restore retired gear.")
