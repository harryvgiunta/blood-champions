extends SceneTree
## Run with --headless --script tests/player_loadout_regression.gd.
const Campaign = preload("res://scripts/warband/warband_state.gd")
const Cache = preload("res://scripts/net_cache.gd")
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
	check_guest_cache()
	check_guest_ownership()
	check_legacy_guests()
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

func check_guest_cache() -> void:
	var cache := Cache.new()
	var reopened := Cache.new()
	var other := Cache.new()
	cache.save_path = PATH + ".client"
	reopened.save_path = cache.save_path
	other.save_path = PATH + ".other"
	var token := cache.guest_identity()
	check(RegEx.create_from_string("^[0-9a-f]{32}$").search(token) != null and token == cache.guest_identity(),
		"A guest gets one stable, lowercase 128-bit token.")
	cache.remember("Ranger", "127.0.0.1", 7999)
	cache.remember_host("Different", 8111)
	cache.reset()
	reopened.load_cache()
	check(reopened.guest_identity() == token and other.guest_identity() != token,
		"Form changes and a restart preserve identity, but a separate install has its own token.")
	for path in [cache.save_path, cache.save_path + ".identity", other.save_path + ".identity"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	cache.free()
	reopened.free()
	other.free()

func check_guest_ownership() -> void:
	var campaign := Campaign.new()
	campaign.save_path = PATH + ".guests"
	var first_key := "first install".sha256_text()
	var second_key := "second install".sha256_text()
	var first := campaign.enlist_player("Ranger", [], first_key)
	var second := campaign.enlist_player("Ranger", [first], second_key)
	check(first != second and first != campaign.host_player_id and second != campaign.host_player_id,
		"Same-name guests get separate characters.")
	campaign.enter_field(first)
	campaign.enter_field(second)
	campaign.grant_gear(first, "staff_fire", 2)
	campaign.grant_gear(second, "sword_short", 3)
	check(campaign.equip_player(first, "main", "staff_fire").ok and campaign.equip_player(second, "main", "sword_short").ok,
		"Each Ranger can wear a different acquired weapon.")
	campaign.save_checkpoint("field", "trail", Vector3(3, 0, -90))
	var disk := JSON.stringify(campaign.to_dict(true))
	var wire := JSON.stringify(campaign.to_dict())
	check(disk.contains(first_key) and disk.contains(second_key) and not wire.contains(first_key) and not wire.contains(second_key)
		and not JSON.stringify(campaign.roster.records()).contains(first_key), "Guest digests belong only in private saves, not snapshots or public character records.")
	campaign.reset_state()
	check(campaign.load_state(), "Guest ownership must survive reopening the host save.")
	var back_second := campaign.enlist_player("rAnGeR", [], second_key)
	var back_first := campaign.enlist_player("Ranger", [back_second], first_key)
	check(back_second == second and back_first == first and campaign.roster.count() == 3,
		"Reverse reconnect and case changes must not swap or duplicate the Rangers.")
	check(campaign.roster.equipped_of(back_second).main == "sword_short" and campaign.pack_of(back_second).count("sword_short") == 2
		and campaign.roster.equipped_of(back_first).main == "staff_fire" and campaign.pack_of(back_first).count("staff_fire") == 1,
		"Each reconnect recovers its own worn gear and spare copies.")
	campaign.lend(campaign.to_dict(), 0)
	campaign.end_loan()
	check(campaign.enlist_player("RANGER", [first], second_key) == second and campaign.enlist_player("Renamed", [], first_key) == first,
		"Borrowing a campaign preserves local bindings, even across a display name change.")
	var stranger := campaign.enlist_player("Ranger", [], "another install".sha256_text())
	check(stranger not in [first, second] and campaign.pack_of(stranger).counts().is_empty(),
		"A different token cannot claim either disconnected Ranger by name.")
	var occupied := campaign.enlist_player("Ranger", [first], first_key)
	check(occupied not in [first, second, stranger] and campaign.enlist_player("Ranger", [occupied], first_key) == first,
		"A duplicate connection cannot take an occupied record or replace its binding.")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(campaign.save_path))
	campaign.free()

func check_legacy_guests() -> void:
	var campaign := Campaign.new()
	var key := "legacy install".sha256_text()
	campaign.from_dict({"host_player_id":1, "roster":{"players":[
		{"player_id":1, "name":"Ranger"}, {"player_id":2, "name":"RANGER"}, {"player_id":3, "name":"ranger"}]}})
	var fresh := campaign.enlist_player("Ranger", [], key)
	check(fresh > 3 and campaign.enlist_player("ranger", [], key) == fresh,
		"Ambiguous legacy names must not give either character to the first token.")
	var other := "other legacy install".sha256_text()
	check(campaign.enlist_player("Ranger", [2], other) == 3, "Only an available, unbound legacy guest can be adopted, never the host.")
	campaign.from_dict(campaign.to_dict(true))
	check(campaign.enlist_player("ranger", [], other) == 3 and campaign.enlist_player("Ranger") == 2,
		"A saved adoption outranks an unbound namesake; name-only callers cannot take a bound character.")
	campaign.free()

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
