extends SceneTree
## Blood Champions end to end: the player ledger, the armory, the upgrade engine,
## the town's two fixtures, and a fixed run from level one through a market,
## a shop, a boss, and the island after it.
##
## What this owns: that a new player has no keys and only the starters, that the
## rack opens a named weapon for its price and wears it out of the inventory, that
## the run carries the kit the town shows, that the stacking rules
## still answer, that a run writes its level and island, that a boss is the only
## key drop, that level 6 is the market and level 9 the shop, that the portal
## carries the party on, and that closing back onto the square restores the body.

const WORLD = "res://scenes/warband_world.tscn"
const TEST_STATE := "user://roguelite_regression_state.json"
const TEST_WARBAND := "user://roguelite_regression_warband.json"
const TEST_META := "user://roguelite_regression_meta.json"

const RewardAim = preload("res://tools/reward_aim_driver.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const Weapons = preload("res://scripts/roguelite/weapon_registry.gd")
const ProcEngineScript = preload("res://scripts/roguelite/proc_engine.gd")
const StageScript = preload("res://scripts/roguelite/roguelite_stage.gd")
const DirectorScript = preload("res://scripts/roguelite/run_director.gd")
const CorpseHold = preload("res://scripts/corpse_hold.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const ChestVisual = preload("res://scripts/roguelite/chest_visual.gd")
const GateVisual = preload("res://scripts/roguelite/gate_visual.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const State = preload("res://scripts/player_state.gd")
const ArmorData = preload("res://scripts/armor_data.gd")
const ArmorLoot = preload("res://scripts/roguelite/armor_loot.gd")
const ItemCard = preload("res://scripts/warband/item_card.gd")
const RunPlayerScript = preload("res://scripts/roguelite/run_player.gd")
const AbilityIndex = preload("res://scripts/roguelite/ability_index.gd")
const CloneScript = preload("res://scripts/ranger_clone.gd")
const CloneAi = preload("res://scripts/clone_ai.gd")
const DodgeStep = preload("res://scripts/dodge_step.gd")
const DodgeRoll = preload("res://scripts/dodge_roll.gd")
const RunningSlide = preload("res://scripts/running_slide.gd")
const Stamina = preload("res://scripts/stamina.gd")

const SparringBody = preload("res://scripts/warband/warband_body.gd")

## The six hands a body can hold, as `carrier_tags()` names them: the weapon
## family, the group it belongs to, and the wildcard. A chest deals every body
## its own hand from the surface its gate promised, out of the rows it has left.
const BODY_HANDS := [
	{"tags": ["bow", "ranged", "any"], "taken": []},
	{"tags": ["staff", "two_hand", "melee", "projectile", "any"], "taken": []},
	{"tags": ["sword", "melee", "any"], "taken": []},
	{"tags": ["dagger", "melee", "any"], "taken": []},
	{"tags": ["shield", "melee", "any"], "taken": []},
	{"tags": ["unarmed", "melee", "any"], "taken": []},
]

## A ranger rig that only records what it was handed, for the pit's loadout roll:
## the clone's own `_roll_loadout` needs a `rig` and nothing else of it.
class KitRig extends Node:
	var loadout: Dictionary = {}

	func apply_loadout(rolled: Dictionary) -> void:
		loadout = rolled


	## The rig fields the clone's skill roll reads (`AbilityRules.fits_rig`). A
	## bare Node answers null for them, which is not a shape the real rig has.
	var weapon := "sword"
	var staff_active := false
	var shield_equipped := false

	func swings_two_handed() -> bool:
		return false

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
		print("BLOOD_FAIL  ", message)


func _initialize() -> void:
	call_deferred("execute")


func _remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func execute() -> void:
	_remove(TEST_STATE)
	_remove(TEST_WARBAND)
	_remove(TEST_META)
	if OS.get_cmdline_user_args().has("--chest-rewards-only"):
		_check_ledger()
		_check_pool()
		_check_ladder()
		_check_speed_shelf()
		await _open_world()
		var player_id := int(game.controller.player_of(body))
		game.warband.fit_armory(player_id, "main", "xbow_heavy", true)
		game.controller.refresh_gear(player_id)
		seed(414)
		_check_run()
		run.admin_kill_all()
		run.tick(0.2)
		await _check_rewards()
		_check_kept_offers()
		game.queue_free()
		await process_frame
		_finish()
		return
	_check_ledger()
	_check_armory()
	_check_engine()
	_check_pool()
	_check_ability_index()
	_check_ladder()
	_check_speed_shelf()
	_check_armor_loot()
	_check_starter_ability()
	_check_clone_armoury()
	_check_clone_tiers()
	await _open_world()
	await _check_town()
	await _check_run()
	_check_faction_opening()
	await _check_ability_in_hand()
	await _check_waves()
	await _check_rewards()
	_check_kept_offers()
	_check_prop_models()
	_check_run_kit()
	await _check_portal()
	await _check_shop_and_boss()
	_check_arsenal_in_hand()
	await _check_double_chest()
	await _check_bounds()
	_check_island_carry()
	_check_close()
	_finish()


# --- pure systems ----------------------------------------------------------

func _check_ledger() -> void:
	meta = root.get_node("Roguelite")
	meta.save_path = TEST_META
	meta.reset(false)
	body = null
	check(meta.keys == 0, "a new player carries no keys")
	for id in Weapons.armory_ids():
		check(meta.is_unlocked(id), "a fresh player can select " + id + " without keys")
	check(meta.locked_ids().is_empty(), "the shared development build has no locked practice pieces")
	for id in ["missing_weapon", "armor_plate_chest", "healing_potion"]:
		check(not meta.is_unlocked(id), "default access does not authorize a non-armory item: " + id)
	# Existing purchased rights and keys survive development access and reload.
	meta.keys = 10
	meta.unlocked.assign(["xbow_heavy", "shield_tower", "armor_plate_chest"])
	check(meta.save_meta(), "an existing personal ledger can be saved")
	meta.unlocked.clear()
	meta.keys = 0
	meta.load_meta()
	check(meta.keys == 10 and meta.unlocked.has("xbow_heavy") and meta.unlocked.has("shield_tower"),
		"development defaults preserve the paid ledger instead of erasing it")
	check(not meta.unlocked.has("armor_plate_chest"), "stale non-armory entitlements remain rejected")
	for id in Weapons.armory_ids():
		check(meta.is_unlocked(id), "an existing profile can also select " + id)
	var repeat: Dictionary = meta.unlock_weapon("xbow_heavy")
	check(not repeat.get("ok", false) and meta.keys == 10, "an already available weapon cannot charge the player again")
	meta.save_meta()
	meta.load_meta()
	check(meta.keys == 10 and meta.unlocked.has("xbow_heavy"), "normal saves retain keys and purchased rights")
	check(meta.best_level == 0, "a fresh record is level zero")
	meta.note_run(12, 4)
	check(meta.best_level == 12 and meta.runs == 1, "a run books its deepest level")


func _check_armory() -> void:
	check(Weapons.has("bow_long") and Weapons.has("hatchet_makeshift"), "both starters are in the registry")
	check(Weapons.class_of("bow_long") == "ranged", "the starter bow is ranged")
	check(Weapons.class_of("hatchet_makeshift") == "melee", "the hatchet is melee")
	check(Weapons.class_of("staff_fire") == "staff", "staff and ranged are distinct classes")
	var heavy: Dictionary = Weapons.get_weapon("xbow_heavy")
	check(float(heavy.get("proc", 0.0)) == 1.5, "the heavy crossbow carries a 1.5 proc coefficient")
	check(int(heavy.get("pierce", 0)) >= 1, "and a pierce budget")
	var auto: Dictionary = Weapons.get_weapon("xbow_auto")
	check(float(auto.get("proc", 0.0)) == 0.5, "the repeater carries a 0.5 proc coefficient")
	check(float(auto.get("spread", 0.0)) > 0.0, "and a spread")
	check(Weapons.all_ids().size() >= 12, "every catalog blade and bow is registered (%d)" % Weapons.all_ids().size())
	check(Weapons.has("sword_great") and Weapons.has("bow_long") and Weapons.has("staff_fire"),
		"the world's own weapons are in the pool")
	check(Weapons.unlock_pool().is_empty(), "development access leaves no weapon to sell as an unlock")
	check(Mods.all().size() >= 20, "the upgrade pool is broad enough to draft from (%d)" % Mods.all().size())
	for rarity in Mods.RARITIES:
		var found := false
		for row in Mods.all():
			if str(row.rarity) == rarity:
				found = true
				break
		check(found, "the %s tier has rows" % rarity)


## Every new archetype has to be liftable: the rig builds a crossbow from a bow's
## data, a spear from a sword's and a throwing knife from a dagger's, and a loadout
## that crashes a rig is a weapon nobody can use.
func _check_arsenal_in_hand() -> void:
	var player_id := int(game.controller.player_of(body))
	for weapon_id in ["xbow_auto", "javelin_iron", "dagger_throwing", "axe_makeshift",
			"hatchet_makeshift", "bow_short"]:
		check(run._dress_weapon(body, player_id, weapon_id), "the rig takes %s" % weapon_id)
	check(str(body.rig.weapon) != "none", "the rig is holding something")
	check(Weapons.get_weapon("javelin_iron").get("archetype") == "javelin",
		"the javelin keeps its archetype")


func _check_engine() -> void:
	var engine = ProcEngineScript.new(77, 3)
	engine.add_mod("split_shot", 2)
	engine.add_mod("rapid_fire", 5)
	engine.add_mod("heavy_caliber", 1)
	check(int(engine.stats().split_shots) == 2, "two Arc Split stacks are +2 arrows")
	check(is_equal_approx(engine.attack_scale(), 1.0 + 0.06 * 5.0 - 0.03),
		"general haste offsets the Heavy Caliber penalty")
	check(is_equal_approx(engine.damage_multiplier(), 1.0 + 0.16 + 0.05 * 2.0),
		"split power and Heavy Caliber add rather than multiply")
	var plan: Dictionary = engine.on_weapon_fire(Weapons.get_weapon("bow_short"),
		Vector3.ZERO, Vector3.FORWARD)
	check(int(plan.get("shots", 0)) >= 3, "a split shot fires the fan")
	# Broadhead's point has to leave the pool, not just sit in it: a flat row is
	# added to each shaft's number, and it is a point rather than a share.
	var flat = ProcEngineScript.new(78, 1)
	flat.add_mod("broadhead", 3)
	var flat_plan: Dictionary = flat.on_weapon_fire(Weapons.get_weapon("bow_short"),
		Vector3.ZERO, Vector3.FORWARD)
	check(is_equal_approx(float(flat_plan.get("damage_add", 0.0)), 3.0),
		"three Broadhead stacks carry three points into the shot plan")
	check(is_equal_approx(flat.damage_multiplier(), 1.0),
		"and a flat point never turns into a share of the base")
	for rank in range(3, 11):
		var before: float = engine.damage_multiplier()
		check(engine.add_mod("split_shot") and engine.damage_multiplier() > before
			and engine.on_weapon_fire({}, Vector3.ZERO, Vector3.FORWARD).shots == 4,
			"Arc Split rank %d still adds power without spawning an unbounded fan" % rank)
	# Ten copies of a 15% proc must not reach the cap, let alone certainty.
	var chance = ProcEngineScript.new(11, 1)
	chance.add_mod("chain_lightning", 6)
	chance.stacks["chain_lightning"] = 100
	chance._dirty = true
	var rolled := 0
	for _index in 2000:
		if chance.chance_roll("chain_chance"):
			rolled += 1
	var rate := float(rolled) / 2000.0
	check(rate > 0.60 and rate < 0.72, "hyperbolic proc chance approaches 70%%, not 100%% (%.3f)" % rate)
	check(chance.stat("chain_chance") <= 0.70, "the chance curve is capped")
	var greed = ProcEngineScript.new(5, 1)
	greed.add_mod("glass_cannon", 10)
	check(greed.health_factor() > ProcEngineScript.MIN_HEALTH_FACTOR and greed.damage_multiplier() > 1.0,
		"even the last Glass Cannon still has a cost without deleting the pool")
	var draft_rng := RandomNumberGenerator.new()
	draft_rng.seed = 31
	var offers: Array = Mods.roll_shelf(draft_rng, Mods.SOURCE_WELD, 1, 3)
	check(offers.size() == 3, "a shelf rolls three")
	var unique := {}
	for id in offers:
		unique[id] = true
		check(Mods.rarity_of(str(id)) != Mods.RARITY_GREED, "a weld shelf holds no greed")
	check(unique.size() == 3, "a shelf never repeats a row")
	# The keys phase 3 added, read back from the engine rather than from the data.
	var hand = ProcEngineScript.new(21, 1)
	hand.add_mod("ring_of_precision", 2)
	hand.add_mod("power_punch", 3)
	check(absf(hand.crit_multiplier() - (2.0 + 0.25 * 2.0 + 0.2 * 3.0)) < 0.0001,
		"crit multiplier stacks on top of the base 2.0x")
	var marked := Node3D.new()
	root.add_child(marked)
	var triggers = ProcEngineScript.new(22, 1)
	triggers.add_mod("splash_shot", 1)
	triggers.add_mod("crit_blast", 1)
	triggers.add_mod("money_shot", 1)
	triggers.add_mod("health_shot", 1)
	var kinds := {}
	for request in triggers.on_hit({"kind": "ranged", "target": marked,
			"position": Vector3.ZERO, "damage": 100.0, "crit": true, "proc": 1.0}):
		kinds[str((request as Dictionary).get("kind", ""))] = true
	check(kinds.has("splash"), "a splash row always spills the blow")
	check(kinds.has("currency"), "a gold-on-hit row pays for the blow")
	check(kinds.has("heal"), "a leech row heals on the blow")
	var hurt := triggers.on_player_damaged(50.0, 1)
	check(hurt.has("requests"), "an incoming blow answers with its own requests")
	marked.free()


## The pool's own census and the ceiling its table prices. Every row is data, so
## the only way to know the data is the design is to add all of it and read the
## numbers back: a duplicated stack, a mis-transcribed tier or a row that forgot
## its multiplier all show up here and nowhere else.
func _check_pool() -> void:
	var ids := {}
	for row in Mods.all():
		var id := str(row.id)
		ids[id] = true
		check(not str(row.get("description", "")).is_empty(), "%s says what it does" % id)
		check(int(row.get("max_stacks", 0)) >= 1, "%s has a ceiling" % id)
	check(ids.size() == Mods.all().size(), "every row has its own id")
	var spent: Array[String] = []
	for row in Mods.live_rows():
		if not bool(row.get("manual_offer", false)):
			spent.append(str(row.id))
	var rng := RandomNumberGenerator.new()
	rng.seed = 7049
	check(Mods.pick_legal(rng, spent).is_empty(),
		"an exhausted ordinary pool pays nothing; it never forces a risky deal")
	for tier in [Mods.RARITY_UNCOMMON, Mods.RARITY_RARE]:
		var lucky := Mods.promise(Mods.CHEST_LUCK, tier)
		var bow: Dictionary = BODY_HANDS[0]
		var hand := Mods.deal(rng, lucky, 3, [], bow.tags)
		check(Mods.keeps_promise(lucky, [bow]) and hand.size() == 3,
			"a %s luck chest can really pay three different choices" % tier)
		for card in hand:
			check(Mods.rarity_of(card) == tier and not Mods.compact_ids().has(card),
				"the promised grade is on the cards, not just the chest")
	# At maximum stacks every derived number still has to be usable by combat.
	var ceiling = ProcEngineScript.new(4242, 1)
	for row in Mods.live_rows():
		var cap := 1 if row.get("manual_offer", false) else 10
		check(ceiling.add_mod(row.id, cap + 1) and ceiling.stacks_of(row.id) == cap
			and not ceiling.add_mod(row.id), "%s accepts every rank but no excess or duplicate signature" % row.id)
	check(is_finite(ceiling.attack_scale()) and ceiling.attack_scale() > 0.0,
		"combined benefits and drawbacks leave a finite attack cadence")
	check(ceiling.health_factor() >= ProcEngineScript.MIN_HEALTH_FACTOR,
		"a full build cannot erase the health pool")
	check(ceiling.stat("chain_chance") <= 0.7, "stacked trigger chance stays capped")




## The book must contain every playable technique, with no ID collision between
## the active catalog and the separate set of upgrades.
func _check_ability_index() -> void:
	var active := AbilityIndex.active_entries()
	var upgrades := AbilityIndex.upgrade_entries()
	var all_entries := AbilityIndex.entries()
	var listed: Array = active.map(func(row): return str(row.id))
	for id in AbilityRules.catalog_ids():
		check(listed.has(id), "the Ability Book includes " + id)
	var census := AbilityIndex.counts()
	check(int(census.upgrade) == upgrades.size() and int(census.live_upgrade) == upgrades.filter(
		func(row): return row.ready).size(), "the index excludes pending designs from its live count")
	check(not Mods.ready_of("not_a_real_mod"), "an unknown ID is not available")
	var ids := {}
	var dupes: Array[String] = []
	for entry in all_entries:
		var id := str(entry.get("id", ""))
		if ids.has(id):
			dupes.append(id)
		ids[id] = true
	check(dupes.is_empty(), "no id is both an ability and an upgrade (%s)" % str(dupes))
	var barrage := AbilityIndex.find("barrage")
	check(str(barrage.get("kind", "")) == AbilityIndex.KIND_ACTIVE
			and str(barrage.get("family", "")) == AbilityRules.TYPE_BOW,
		"Barrage is an active bow ability")
	var ball := AbilityIndex.find("fireball")
	check(str(ball.get("kind", "")) == AbilityIndex.KIND_ACTIVE
			and str(ball.get("family", "")) == AbilityRules.TYPE_STAFF,
		"Fireball is an active staff ability")
	var fleet := AbilityIndex.find("fleet_roll")
	check(str(fleet.get("kind", "")) == AbilityIndex.KIND_UPGRADE
			and str(fleet.get("verb", "")) == "roll"
			and not bool(fleet.get("ready", true)),
		"Fleet Roll is an unready roll upgrade, not an ability")
	var missing: Array[String] = []
	for row in Mods.all():
		var id := str(row.id)
		if Mods.family_of(id) != Mods.FAMILY_ABILITY:
			continue
		var tags := Mods.tags_of(id)
		if tags.is_empty():
			if Mods.verb_of(id).is_empty() or not Mods.VERB_ORDER.has(Mods.verb_of(id)):
				missing.append(id)
		elif not Mods.verb_of(id).is_empty():
			missing.append(id)
	check(missing.is_empty(), "every kit row names a known verb (%s)" % str(missing))
	var grouped := AbilityIndex.upgrades_by_verb()
	var grouped_count := 0
	for verb in Mods.VERB_ORDER:
		grouped_count += (grouped.get(verb, []) as Array).size()
	check(grouped_count == 19, "the verb groups hold every kit row (%d)" % grouped_count)
	check(Mods.family_label_of("fleet_roll") == "ABILITY  ·  ROLL",
		"the card label names the verb (%s)" % Mods.family_label_of("fleet_roll"))


## The ladder: what each surface may carry, what luck may move, and the one tier a
## surface guarantees.
func _check_ladder() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	# A weld on island one is commons, and a luck-stacked one on island nine is
	# still commons and epics: luck moves weight, never the shelf.
	var off_shelf := 0
	for _round in 120:
		for id in Mods.roll_shelf(rng, Mods.SOURCE_WELD, 1, 3, 0):
			if Mods.rarity_of(str(id)) != Mods.RARITY_COMMON:
				off_shelf += 1
		for id in Mods.roll_shelf(rng, Mods.SOURCE_WELD, 9, 3, 6):
			var tier := Mods.rarity_of(str(id))
			if tier == Mods.RARITY_LEGENDARY or tier == Mods.RARITY_GREED:
				off_shelf += 1
			if not Mods.ready_of(str(id)):
				off_shelf += 1
	check(off_shelf == 0, "a weld never carries a legendary, a greed row or a pending row")
	# The rule luck cannot bend, stated once for every unpromised source: the rows
	# it deals are always inside the tiers it lists for that island.
	var off_source := 0
	var drawn := 0
	for source in [Mods.SOURCE_WELD, Mods.SOURCE_STALL, Mods.SOURCE_HOARD,
			Mods.SOURCE_CACHE]:
		for island in [1, 3, 6]:
			var sells := Mods.source_tiers(source, island)
			for luck in [0, 8]:
				for id in Mods.roll_shelf(rng, source, island, 4, luck):
					drawn += 1
					if not Mods.ready_of(str(id)) or not sells.has(Mods.rarity_of(str(id))):
						off_source += 1
	check(off_source == 0,
		"a source only sells ready rows in its tiers (%d off shelf of %d)" % [off_source, drawn])
	# A boss's hoard pays the ceiling: one legendary, every time.
	var missing := 0
	for _round in 80:
		var found := false
		for id in Mods.hoard(rng, 2, 0, 6, []):
			if Mods.rarity_of(str(id)) == Mods.RARITY_LEGENDARY:
				found = true
		if not found:
			missing += 1
	check(missing == 0, "a boss's hoard always contains one legendary")
	# The roll itself: luck leans, and the chest's legendary stays the figure the
	# design names.
	var plain := Mods.tier_weights(Mods.RARITIES, 0, 5)
	var bent := Mods.tier_weights(Mods.RARITIES, 6, 5)
	var total := 0.0
	for grade in Mods.STANDARD_TIERS:
		total += float(plain.get(grade, 0.0))
	check(absf(total - 100.0) < 0.01, "the standard ladder deals a full roll without Greed")
	check(float(bent.get(Mods.RARITY_COMMON, 0.0))
		< float(plain.get(Mods.RARITY_COMMON, 0.0)),
		"six luck leans the roll away from common")
	check(float(bent.get(Mods.RARITY_LEGENDARY, 0.0)) <= Mods.LUCK_LEGENDARY_CAP + 0.001,
		"the legendary share has a ceiling")
	# A promise is a surface and a tier, and the chest lays out exactly that pair:
	# a band is one rarity, and every row on a surface's shelf is on it.
	check(Mods.promise(Mods.CHEST_ATTACK, Mods.RARITY_EPIC).tier == Mods.RARITY_EPIC,
		"a promise names the one tier it lays out")
	var off_surface := 0
	var short_shelves := 0
	for surface in Mods.CHEST_SURFACES:
		if Mods.surface_payout(surface) != Mods.PAYOUT_CARDS:
			continue
		for tier in Mods.STANDARD_TIERS:
			var bow: Dictionary = BODY_HANDS[0]
			var rows := Mods.shelf(surface, tier, bow.tags)
			var offered := Mods.keeps_promise(Mods.promise(surface, tier), [bow])
			if offered != (rows.size() >= Mods.SURFACE_MIN_ROWS):
				short_shelves += 1
			if rows.is_empty():
				continue
			for id in rows:
				if not Mods.in_chest_surface(str(id), surface):
					off_surface += 1
				if Mods.rarity_of(str(id)) != tier:
					off_surface += 1
				if not Mods.ready_of(str(id)):
					off_surface += 1
	check(off_surface == 0,
		"a surface's shelf only holds ready rows of its own surface and tier")
	check(short_shelves == 0,
		"and a promise is only offered where a whole hand fits (%d short)" % short_shelves)
	# A promise is absolute, not a roll. Island one's ladder row carries no
	# legendary at all, and a legendary chest promised there - an elite gate, a
	# lucky roll - once laid out nothing, because the tier the chest allowed was
	# re-weighted by the ladder; the luck ceiling then spent the promise's whole
	# mass on epics the promise never sold.
	var promise_rng := RandomNumberGenerator.new()
	promise_rng.seed = 2027
	var empty_promise := 0
	var off_promise := 0
	for _round in 120:
		var cards := Mods.deal(promise_rng,
			Mods.promise(Mods.CHEST_LUCK, Mods.RARITY_LEGENDARY), 3)
		if cards.is_empty():
			empty_promise += 1
		for id in cards:
			if Mods.rarity_of(str(id)) != Mods.RARITY_LEGENDARY:
				off_promise += 1
	check(empty_promise == 0,
		"a legendary promise lays out cards where the ladder has no legendary (%d empty)"
			% empty_promise)
	check(off_promise == 0,
		"and every card it lays out is a legendary (%d off)" % off_promise)
	# A chest deals each body its own hand, so a promise is only made where every
	# body in the party can lay out a whole one: a party-wide row count is what
	# promised an Ability epic chest to a dagger body whose own epic shelf is bare.
	var short_hands := 0
	for surface in Mods.CHEST_SURFACES:
		if Mods.surface_payout(surface) != Mods.PAYOUT_CARDS:
			continue
		for tier in Mods.STANDARD_TIERS:
			if not Mods.keeps_promise(Mods.promise(surface, tier), BODY_HANDS):
				continue
			for hand in BODY_HANDS:
				if Mods.deal(promise_rng, Mods.promise(surface, tier), 3,
						hand["taken"], hand["tags"]).size() < 3:
					short_hands += 1
	check(short_hands == 0,
		"and every body a promise is dealt to can lay out a whole hand (%d short)"
			% short_hands)
	# A body spends a shelf as it takes the rows, so the promise is asked with the
	# rows it has left: a shelf it has taken to its ceiling is not promised again.
	var bow_tags := ["bow", "ranged", "any"]
	var kept_hand := {"tags": bow_tags, "taken": []}
	var luck_legendary := Mods.promise(Mods.CHEST_LUCK, Mods.RARITY_LEGENDARY)
	var spent_shelf := Mods.shelf(Mods.CHEST_LUCK, Mods.RARITY_LEGENDARY, bow_tags)
	var spent_hand := {"tags": bow_tags, "taken": spent_shelf}
	check(spent_shelf.size() >= Mods.SURFACE_MIN_ROWS
		and Mods.keeps_promise(luck_legendary, [kept_hand]),
		"a legendary luck shelf a body can still fill is promised (%d rows)" % spent_shelf.size())
	check(not Mods.keeps_promise(luck_legendary, [spent_hand]),
		"and the same shelf spent to its ceiling is not")
	check(Mods.deal(promise_rng, luck_legendary, 3, spent_shelf, bow_tags).is_empty(),
		"a depleted luck shelf does not borrow other legendary rewards")
	check(not Mods.keeps_promise(Mods.promise(Mods.CHEST_STAMINA, Mods.RARITY_LEGENDARY), [kept_hand]),
		"movement and attack procs cannot replace stamina savings in a legendary promise")
	# The tier a gate rolls is the ladder's, and luck leans it: the same six points
	# of Streamer Loot that bend a roll bend a promise.
	var luck_rng := RandomNumberGenerator.new()
	luck_rng.seed = 1234
	var plain_epic := 0
	var lucky_legendary := 0
	for _round in 400:
		var rolled := str(Mods.roll_promise(luck_rng, 5, 0).get("tier", ""))
		if rolled == Mods.RARITY_EPIC:
			plain_epic += 1
		if str(Mods.roll_promise(luck_rng, 5, 6).get("tier", "")) == Mods.RARITY_LEGENDARY:
			lucky_legendary += 1
	check(plain_epic > 0, "an unmodified island 5 gate still promises epics (%d)" % plain_epic)
	check(lucky_legendary > 0,
		"and six points of luck promise legendaries (%d)" % lucky_legendary)
	check(Mods.raise_tier(Mods.RARITY_COMMON) == Mods.RARITY_EPIC
		and Mods.raise_tier(Mods.RARITY_LEGENDARY) == Mods.RARITY_LEGENDARY,
		"the elite trial raises a promise one rung and no further")
	check(Mods.payout_count(Mods.RARITY_COMMON) == 1
		and Mods.payout_count(Mods.RARITY_LEGENDARY) == 3,
		"a Key chest pays one per tier, three on a legendary")
	# The set floor a legendary Gear chest welds on is a set this island never
	# rolls: floor_add is the whole of that promise.
	var floor_rng := RandomNumberGenerator.new()
	floor_rng.seed = 99
	var early := ArmorLoot.roll_set(floor_rng, 1, ArmorData.NONE, 0)
	var raised := ArmorLoot.roll_set(floor_rng, 1, ArmorData.NONE, 5)
	check(ArmorLoot.quality_rank(early) <= ArmorLoot.quality_rank(raised),
		"a Gear chest's floor raises the set (%d -> %d)" % [
			ArmorLoot.quality_rank(early), ArmorLoot.quality_rank(raised)])
	check(ArmorLoot.quality_rank(raised) >= 4,
		"and an island-one row cannot answer it (%d)" % ArmorLoot.quality_rank(raised))
	for stop in [6, 9, 16, 19]:
		var common := Mods.stall_price(Mods.RARITY_COMMON, stop)
		check(common > 0 and common < Mods.stall_price(Mods.RARITY_EPIC, stop)
			and Mods.stall_price(Mods.RARITY_EPIC, stop) < Mods.stall_price(Mods.RARITY_LEGENDARY, stop),
			"the stall preserves a meaningful tier premium at stop %d" % stop)


## Speed rewards cover movement and spell casting. Every shelf key has a live
## engine value, and every offered row improves one of those speeds.
func _check_speed_shelf() -> void:
	check(Mods.CARD_SURFACES.has(Mods.CHEST_SPEED),
		"speed owns a shelf of cards")
	check(Mods.surface_payout(Mods.CHEST_SPEED) == Mods.PAYOUT_CARDS,
		"and a speed chest pays cards")
	check(Mods.surface_label(Mods.CHEST_SPEED) == "SPEED",
		"the gate's label names it (%s)" % Mods.surface_label(Mods.CHEST_SPEED))
	var keys: Array = Mods.CHEST_KEYS.get(Mods.CHEST_SPEED, [])
	check(keys.size() >= 4, "the surface reads movement and casting speed (%d keys)" % keys.size())
	var engine = ProcEngineScript.new(4242, 1)
	var answers := engine.stats()
	var silent: Array[String] = []
	for key in keys:
		if not answers.has(str(key)):
			silent.append(str(key))
	check(silent.is_empty(), "the engine answers every speed key (%s)" % str(silent))
	var rng := RandomNumberGenerator.new()
	rng.seed = 5150
	for tier in [Mods.RARITY_COMMON, Mods.RARITY_EPIC, Mods.RARITY_LEGENDARY]:
		var shelf: Array = Mods.shelf(Mods.CHEST_SPEED, tier)
		check(shelf.size() >= Mods.SURFACE_MIN_ROWS,
			"a speed chest lays out a whole hand at %s (%d)" % [tier, shelf.size()])
		var off := 0
		for id in shelf:
			for key in (Mods.get_mod(str(id)).get("stats", {}) as Dictionary):
				if not keys.has(str(key)):
					off += 1
		check(off == 0, "every %s speed row writes a speed key (%d off)" % [tier, off])
		var dealt: Array = Mods.deal(rng, Mods.promise(Mods.CHEST_SPEED, tier), 3)
		var wrong := 0
		for id in dealt:
			if Mods.rarity_of(str(id)) != tier:
				wrong += 1
		check(dealt.size() == 3 and wrong == 0,
			"and its cards are the promised tier (%d cards, %d off)" % [dealt.size(), wrong])
	# A movement row is a Speed card wherever its family sits: the two the pool
	# already shipped are the ones a player sees first, so they are not left off.
	check(Mods.in_chest_surface("speed_demon", Mods.CHEST_SPEED)
		and Mods.in_chest_surface("ring_of_swiftness", Mods.CHEST_SPEED),
		"Speed Demon and Ring Of Swiftness are speed cards too")
	var kit = RunPlayerScript.new()
	var plain := kit.movement()
	check(plain.is_empty(), "a body with no run asks for no tuning (%s)" % str(plain.size()))
	kit.free()


## The chest's armour: one piece at a random slot, a set the level's ladder can
## pay, and one to three welded modifiers - never none, and more of them the
## better the piece. All pure rolls, so the shape is checked without a world
## standing.
func _check_armor_loot() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 37191
	var hand_slots := {}
	for _draw in 96:
		var id := ArmorLoot.roll_hand_gear(rng)
		var row: Dictionary = State.ITEMS[id]
		hand_slots[str(row.get("kind"))] = true
	check(hand_slots.has("shield") and hand_slots.has("focus") and hand_slots.has("sword"),
		"expedition Gear chests can pay shields, focuses, and weapons, not just welded armor")
	rng.seed = 90210
	var samples := 400
	var early_rank := 0.0
	var late_rank := 0.0
	var early_mods := 0
	var late_mods := 0
	var most := 0
	var fewest := 99
	var naked := ArmorData.SET_IDS.find("naked")
	for _index in samples:
		for pair in [[5, 1], [95, 10]]:
			var level := int(pair[0])
			var piece: Dictionary = ArmorLoot.roll(rng, level, int(pair[1]))
			var slot := str(piece.get("slot", ""))
			check(ArmorData.SLOTS.has(slot), "a piece rolls a real slot (%s)" % slot)
			var set_index := int(piece.get("set", -1))
			check(set_index >= 0 and set_index < ArmorData.SET_IDS.size(),
				"a piece rolls a real set (%d)" % set_index)
			check(not (str(ArmorData.SET_IDS[set_index]) in ["naked", "cloth"]),
				"a chest never rolls a set that guards nothing (%s)"
				% str(ArmorData.SET_IDS[set_index]))
			check(int(piece.get("level", 0)) == level, "the piece carries its level")
			var mods := _piece_mods(piece)
			most = maxi(most, mods.size())
			fewest = mini(fewest, mods.size())
			for id in mods:
				check(Mods.has(str(id)) and Mods.ready_of(str(id)),
					"a welded modifier is a ready row (%s)" % str(id))
			if level == 5:
				early_rank += ArmorData.reduction_for(set_index, slot)
				early_mods += mods.size()
			else:
				late_rank += ArmorData.reduction_for(set_index, slot)
				late_mods += mods.size()
	check(most <= 3, "a piece welds at most three modifiers (%d)" % most)
	check(late_rank > early_rank,
		"level 95 pays better sets than level 5 (%.2f vs %.2f)" % [late_rank, early_rank])
	check(late_mods > early_mods,
		"and more welded modifiers (%d vs %d over %d pieces)" % [
			late_mods, early_mods, samples])
	check(fewest >= 1,
		"every piece a chest pays is welded at least once (fewest %d)" % fewest)
	# Quality is what buys the extra rows: the count rises with the piece's rank
	# and never passes three, whatever the chest that paid it.
	var count_rng := RandomNumberGenerator.new()
	count_rng.seed = 7
	var poorest := 0
	var richest := 0
	var ceiling := 0
	var floor_count := 99
	for _index in 400:
		poorest += ArmorLoot.modifier_count(count_rng, 2)
		ceiling = maxi(ceiling, ArmorLoot.modifier_count(count_rng, 7))
		richest += ArmorLoot.modifier_count(count_rng, 7)
		floor_count = mini(floor_count, ArmorLoot.modifier_count(count_rng, 5))
	check(ceiling == 3, "the best gear can weld three (%d)" % ceiling)
	check(richest > poorest, "and its pieces carry more rows (%d vs %d over 400)" % [
		richest, poorest])
	check(floor_count >= 1, "a plate piece always carries at least one")
	check(ArmorLoot.weld_rank(5, 2) > ArmorLoot.weld_rank(5, 0),
		"a legendary chest welds more onto the same set than a common one")
	# The weld band is commons and epics, and a long run maxes both. The piece
	# still welds one row its hands can carry, and never a row the body already
	# has at its ceiling: a shelfless fallback used to answer a bow row to a
	# sword body, `wear_armor` refused it, and the piece landed bare.
	var spent: Array = []
	for tier in [Mods.RARITY_COMMON, Mods.RARITY_EPIC]:
		for id in Mods.shelf("", tier, [], []):
			spent.append(str(id))
	var sword_hands := ["sword", "melee", "any"]
	var unwelded := 0
	for _index in 200:
		var piece: Dictionary = ArmorLoot.roll(rng, 40, 6, {}, 0, spent, sword_hands)
		var mods := _piece_mods(piece)
		unwelded += 1 if mods.is_empty() else 0
		for id in mods:
			check(not spent.has(str(id))
				and Mods.row_fits_carrier(str(id), sword_hands),
				"a spent weld band still pays a row this body can take (%s)"
				% str(id))
	check(unwelded == 0,
		"and no spent-band piece is ever unwelded (%d of 200)" % unwelded)
	# A floor by quality: a plate body is handed plate on every island, and no
	# chest ever hands out bare skin.
	var floored := true
	for _index in 120:
		floored = floored and ArmorLoot.roll_set(rng, 6, 2) == 2
	check(floored, "a plate body is handed plate, never a downgrade")
	var bare := 0
	for _index in 300:
		var piece: Dictionary = ArmorLoot.roll(rng, 60, 6)
		if int(piece.get("set", -1)) == naked:
			bare += 1
	check(bare == 0, "and no chest hands out bare skin")


## A piece's welded modifier ids, whatever array type arrived from the wire.
func _piece_mods(piece: Dictionary) -> Array:
	var raw: Variant = piece.get("mods", [])
	return raw if raw is Array else []


## Every label a composed card draws, in tree order: the words a player reads.
func _card_labels(root: Node) -> PackedStringArray:
	var out := PackedStringArray()
	for child in root.get_children():
		if child is Label:
			out.append((child as Label).text)
		out.append_array(_card_labels(child))
	return out


## The starter ability: a staff skill priced off the staff's own base, scaled by
## the rig's spell channel and upgraded by the pool's damage rows.
func _check_starter_ability() -> void:
	var ball: Dictionary = AbilityRules.by_id("fireball")
	check(not ball.is_empty(), "the starter spell exists")
	check(str(AbilityRules.STARTER_BY_FAMILY[AbilityRules.TYPE_STAFF]) == "fireball",
		"the staff starter is the fireball")
	for entry in [["bow_short", "snap_shot"], ["sword_great", "heavy_swing"], ["staff_fire", "fireball"]]:
		var item: Dictionary = State.ITEMS[entry[0]]
		check(AbilityRules.starter_options_for_item(item).has(entry[1]) and AbilityRules.fits_gear(
			AbilityRules.by_id(entry[1]), item, {}), "the equipped class can perform its starter: " + entry[0])
	var base := AbilityRules.damage_for(ball, null)
	check(is_equal_approx(base, 36.0) and is_equal_approx(ball.effect.radius, 3.0),
		"the starter pays 36 damage per body in a three-metre blast")
	# The family is the staff's: the spell fits a staff and nothing else.
	var staff_row: Dictionary = State.ITEMS["staff_fire"]
	var bow_row: Dictionary = State.ITEMS["bow_short"]
	check(AbilityRules.fits_gear(ball, staff_row, {}),
		"a staff performs the starter spell")
	check(not AbilityRules.fits_gear(ball, bow_row, {}),
		"a bow does not")
	# The pool upgrades it: the cast `damage_for` prices, through a run's own
	# planner - the same path a staff cast takes on a body in a run.
	var caster = RunPlayerScript.new()
	caster.bind(null, null, 1, 1, "staff_fire")
	check(is_equal_approx(float(caster.spell_plan(base).damage), base),
		"a neutral spell plan preserves the authored cast")
	caster.engine.add_mod("heavy_caliber", 1)
	check(is_equal_approx(float(caster.spell_plan(base).damage), base * 1.16),
		"the first Heavy Caliber applies once to the cast")
	caster.free()


## The pit's armoury, block by block. A deeper block keeps every kit the blocks
## before it issued, so a wave in the deep pit is still an array of duellists - a
## dagger, a short bow, a great sword and a fire staff in the same four bodies -
## and never a wall of the newest piece. A retired kit would quietly change what
## the pit is, so the ladder is checked rather than trusted.
func _check_clone_armoury() -> void:
	var ladder: Array = CloneScript.DEPTH_KIT
	check(ladder.size() >= 3, "the pit's armoury is a ladder of rungs (%d)" % ladder.size())
	for rung in range(1, ladder.size()):
		var earlier: Dictionary = ladder[rung - 1]
		var later: Dictionary = ladder[rung]
		var earlier_main: Array = earlier.get("main", [])
		var later_main: Array = later.get("main", [])
		var lost: Array[String] = []
		for item in earlier_main:
			if not later_main.has(item):
				lost.append(str(item))
		check(lost.is_empty(), "block %d still issues every kit of block %d (%s)" % [
			rung + 1, rung, str(lost)])
		var earlier_sets: Array = earlier.get("armor", [])
		var later_sets: Array = later.get("armor", [])
		var lost_sets: Array[int] = []
		for set_id in earlier_sets:
			if not later_sets.has(set_id):
				lost_sets.append(int(set_id))
		check(lost_sets.is_empty(), "and every armour set of block %d (%s)" % [
			rung, str(lost_sets)])
		check(later_main.size() + later_sets.size()
				> earlier_main.size() + earlier_sets.size(),
			"block %d adds a piece the block before it did not have" % (rung + 1))
	# The table is the contract; the roll is what a wave actually gets. A body in
	# the last block still rolls the first block's kit, and its own.
	var first_main: Array = (ladder[0] as Dictionary).get("main", [])
	var last_main: Array = (ladder[ladder.size() - 1] as Dictionary).get("main", [])
	var saw_first := false
	var saw_last := false
	for serial in 24:
		var clone = CloneScript.new()
		var rig := KitRig.new()
		clone.rig = rig
		clone.clone_id = serial
		clone.depth = ladder.size()
		clone._roll_loadout()
		var item := str(clone.get("_main_item"))
		saw_first = saw_first or first_main.has(item)
		saw_last = saw_last or last_main.has(item)
		clone.free()
		rig.free()
	check(saw_first, "a deep-pit body still rolls a first-block kit")
	check(saw_last, "and its own block's newest piece is in the mix")


## The pit's brain is a ladder, and a ladder is only a ladder if every rung is
## above the one under it: a typo in `CloneAi` would otherwise ship a "Very Easy"
## body that swings faster than a "Fuck you" one, and nothing would say so.
func _check_clone_tiers() -> void:
	var tiers: Array = CloneAi.TIERS
	check(tiers.size() == 6, "the pit's brain has six tiers (%d)" % tiers.size())
	var names: Array[String] = CloneAi.labels()
	check(names == ["Very Easy", "Easy", "Medium", "Hard", "Very Hard", "Fuck you"],
		"named shallowest first (%s)" % str(names))
	check(CloneAi.name_of(CloneAi.DEFAULT_TIER) == "Hard",
		"the default is Hard, the body the pit shipped")
	check(CloneAi.current_tier == CloneAi.DEFAULT_TIER,
		"and a fresh session stands on it")
	# Every tier carries the same knobs: the brain reads them unguarded, so a hole
	# in the table is an error at the first swing rather than a slow clone.
	var keys := ["name", "swing_gap", "blow", "guard_answer", "reaction",
		"step_gap", "step_chance", "speed", "turn", "sight", "lead"]
	for tier in tiers:
		var missing: Array[String] = []
		for key in keys:
			if not (tier as Dictionary).has(key):
				missing.append(str(key))
		check(missing.is_empty(), "%s carries every knob (%s)" % [
			str((tier as Dictionary).get("name", "?")), str(missing)])
	# Which way each knob has to move as the ladder gets deeper.
	var rising := ["blow", "guard_answer", "step_chance", "speed", "turn", "sight", "lead"]
	var falling := ["swing_gap", "reaction", "step_gap"]
	for index in range(1, tiers.size()):
		var before: Dictionary = tiers[index - 1]
		var after: Dictionary = tiers[index]
		for key in rising:
			check(float(after[key]) >= float(before[key]),
				"%s never falls from %s to %s" % [key, str(before["name"]), str(after["name"])])
		for key in falling:
			check(float(after[key]) <= float(before[key]),
				"%s never rises from %s to %s" % [key, str(before["name"]), str(after["name"])])
	# Hard is the authored body: every multiplier is the one the brain was written
	# with, and its swing is the pit's own - a fifth slower than the flat 0.85 s it
	# shipped with, which is the owner's change and not a drift.
	var hard: Dictionary = CloneAi.profile(CloneAi.DEFAULT_TIER)
	for key in ["blow", "speed", "turn", "sight"]:
		check(absf(float(hard[key]) - 1.0) < 0.0001, "Hard leaves %s at 1.0" % key)
	check(float(hard["swing_gap"]) > 0.85, "Hard swings slower than the flat 0.85 s it shipped with")
	check(absf(float(hard["swing_gap"]) - 1.05) < 0.0001, "at the tier table's 1.05 s")
	# A skill is the tier's own: nothing below `Medium` performs one, and among the
	# tiers that do, the deeper the body stands the more willing it is to spend the
	# beat rather than the blade.
	for index in tiers.size():
		var row: Dictionary = tiers[index]
		check(bool(row.get("casts", false)) == (index >= 2),
			"%s casts: %s" % [str(row["name"]), str(bool(row.get("casts", false)))])
	for index in range(3, tiers.size()):
		check(float(tiers[index]["cast_gap"]) < float(tiers[index - 1]["cast_gap"]),
			"%s performs a beat sooner than %s" % [
				str((tiers[index] as Dictionary)["name"]),
				str((tiers[index - 1] as Dictionary)["name"])])
	check(float(tiers[1]["cast_gap"]) == 0.0 and float(tiers[2]["cast_gap"]) > 0.0,
		"the first casting tier names a wait and the shy tiers name none")
	# A tier asked for outside the ladder lands on the default rather than nowhere.
	check(CloneAi.clamp_tier(-4) == CloneAi.DEFAULT_TIER, "a tier under the ladder is Hard")
	check(CloneAi.clamp_tier(99) == CloneAi.DEFAULT_TIER, "so is one past it")
	check(CloneAi.set_tier(7) == CloneAi.DEFAULT_TIER, "and set_tier refuses it the same way")
	check(CloneAi.set_tier(5) == 5 and CloneAi.current_tier == 5, "a real tier takes")
	check(CloneAi.cycle_tier() == 0, "and the ladder wraps from the deepest to the shallowest")
	CloneAi.set_tier(CloneAi.DEFAULT_TIER)


# --- the world and the square ----------------------------------------------

func _open_world() -> void:
	var state = root.get_node("PlayerState")
	var warband = root.get_node("Warband")
	var flow = root.get_node("GameFlow")
	state.save_path = TEST_STATE
	state.reset(false)
	warband.save_path = TEST_WARBAND
	warband.reset_state()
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
	check(game.get("roguelite_hud") != null, "and a plate")
	if game.bodies.size() >= 1:
		body = game.bodies[0]


func _check_town() -> void:
	var saved_at: Vector3 = body.global_position
	for service in ["roguelite_portal"]:
		var point: Vector3 = game.town.service_point(service)
		check(point != Vector3.ZERO, "the square has a %s" % service)
		check(game.town.service_at(point) == service, "and it resolves as its own service (%s)" % service)
		body.global_position = point
		check(not game.town.prompt_line(body).is_empty(), "the approach identifies its action")
		check(game.town.in_square(body) and absf(point.y - saved_at.y) < 0.25,
			"the %s stands on Hearthstead's playable ground" % service)
	body.global_position = saved_at
	check(game.town.armory.threshold_point().distance_to(
		game.town.service_point("roguelite_portal")) > 3.0,
		"the armory approach stays clear of the waygate")
	# The totem is gone from the square, and so is the altar's annoint page.
	check(game.town.service_point("roguelite_totem") == Vector3.ZERO,
		"the square has no unlock totem")
	check(game.town.service_at(game.town.global_position + Vector3(-5.5, 0.0, -1.5)) != "roguelite_totem",
		"nothing answers where the totem stood")
	check(game.town.service_point("altar") == Vector3.ZERO, "the square has no annoint altar")
	var player_id := int(game.controller.player_of(body))
	check(game.warband.roster.equipped_of(player_id).main == "bow_long", "the player's initial weapon is the bow")
	check(str(body.rig.weapon) == "bow", "the square holds the kit's own bow")
	check(int(body.rig.bow_index) == 2, "and it is the longbow's own piece")
	check(not game.warband.grant_gear(player_id, "sword_arming").ok and game.warband.pack_of(player_id).counts().is_empty(),
		"the town cannot mint a wearable or hold an earned pack")
	_use_armory_item("bow_long")
	# The stands are town services, accessible without an entry interaction.
	_use_armory_item("xbow_heavy")
	check(meta.is_unlocked("xbow_heavy") and game.warband.is_armory_issue(player_id, "main")
		and game.warband.pack_of(player_id).counts().is_empty(), "a training unlock issues no physical copy")
	check(game.warband.roster.equipped_of(player_id).main == "xbow_heavy", "the pedestal replaces the held weapon")

	var banked: int = meta.keys
	_use_armory_item("xbow_heavy")
	check(meta.keys == banked and game.warband.pack_of(player_id).count("xbow_heavy") == 0,
		"equipping an opened weapon twice neither charges keys nor produces a spare")
	# A free piece is arming, not a purchase: the staff and the makeshift dagger
	# are the player's from level one, so a body takes one up with no key spent
	# and no copy waiting on a shelf.
	var keys_before_free: int = int(meta.keys)
	_use_armory_item("staff_fire")
	check(int(meta.keys) == keys_before_free, "and spends no key opening it")
	check(game.warband.roster.equipped_of(player_id).main == "staff_fire", "the staff replaces the crossbow")
	_use_armory_item("dagger_ironwood")
	check(game.warband.roster.equipped_of(player_id).main == "dagger_ironwood", "the dagger replaces the staff")
	check(int(meta.keys) == keys_before_free, "with no key spent on either")
	_use_armory_item("xbow_heavy")
	body.global_position = saved_at


func _use_armory_item(id: String) -> void:
	var stand := "armory_item:" + id
	var at: Vector3 = game.town.service_point(stand)
	body.teleport_to(at, 0.0)
	check(game.town.service_at(body.global_position) == stand, "the approached plinth holds " + id)
	game._try_interact()


# --- one run ---------------------------------------------------------------

func _check_run() -> void:
	var start: Dictionary = run.start_run()
	check(bool(start.get("ok", false)), "the portal opens the run: %s" % str(start.get("message", "")))
	check(run.is_running(), "the director is live")
	# The wood still stands its entire faction roster at once. The additional
	# brood hatches a little later; it must not replace that opening crowd.
	check(run.stands_whole_map(), "level one is the wood, which stands its map")
	check(run._queue.is_empty(), "the wood holds no faction body back")
	var crowd: Array = run.live_mobs()
	check(crowd.size() == run._roster.size() and not crowd.is_empty(),
		"the whole wave is standing on the opening frame (%d of %d)"
		% [crowd.size(), run._roster.size()])
	var outside := 0
	var far := 0.0
	for mob in crowd:
		var at: Vector3 = (mob as Node3D).global_position
		if not run.stage.contains(at):
			outside += 1
		far = maxf(far, Vector2(at.x - run.stage.global_position.x,
			at.z - run.stage.global_position.z).length())
	check(outside == 0, "every body of the crowd stands on the island (%d outside)" % outside)
	check(far > run.stage.play_radius() * 0.45,
		"and the crowd is spread across it, not stacked in the middle (%.0f m of %.0f)"
		% [far, run.stage.play_radius()])
	check(run.level == 1 and run.wave == 1 and run.stage_index == 0, "the run starts at level 1, island 1")
	check(run.stage != null and is_instance_valid(run.stage), "an island was built")
	check(run.players.size() >= 1, "the body has a run runtime")
	var player = run.players.get(1)
	check(player != null and is_instance_valid(player), "the runtime is bound to peer 1")
	check(player.weapon_id == "xbow_heavy", "the run carries exactly the weapon held at the portal")
	check(int(body.rig.bow_index) == int(State.ITEMS.xbow_heavy.index), "the heavy crossbow is in the rig's hand")
	game.paperdoll.open(player.player_id)
	check(game.paperdoll.slot_rows.main.item_id == player.weapon_id and game.paperdoll.slot_rows.off.item_id == "",
		"the inventory matches the equipped two-handed crossbow")
	game.paperdoll.close()
	check(body.bounds > 1000.0, "the island lifts the world's bound")
	check(body.global_position.y > 600.0, "the body stands on the island, not in the wood")
	check(absf(body.global_position.y - StageScript.LIFT) < 2.0, "the first island sits at the lift")



## The three gates are a choice of *kind*, never a choice of wall. A faction's own
## weight is earned across the opening island: on level one every door is the
## yardstick's fight, and the caves' heavier pool and faster, heavier blow are what
## the party has by the island's last level. This is the line that "the demon rooms
## are impossible at low levels" crossed - the caves were handing a first-level
## party 1.6x the wood's pool and nearly twice its landed blows.
func _check_faction_opening() -> void:
	var home := str(run.biome_id)
	var home_level := int(run.level)
	run.level = 1
	run.biome_id = "wilderness"
	var wood_pool: float = run.depth_health() * run.faction_scale("health")
	var wood_blow: float = run.faction_scale("damage")
	check(is_equal_approx(run.faction_scale("health"), 1.0),
		"the wood is the yardstick's pool (%0.2f)" % run.faction_scale("health"))
	run.biome_id = "arena"
	check(is_equal_approx(run.faction_scale("damage"), 0.45),
		"the pit's authored 45%% blow is not ramped up (%0.2f)"
			% run.faction_scale("damage"))
	check(is_equal_approx(run.faction_scale("health"), 0.85),
		"and neither is its 85%% pool (%0.2f)" % run.faction_scale("health"))
	run.biome_id = "caves"
	var cave_pool: float = run.depth_health() * run.faction_scale("health")
	var cave_blow: float = run.faction_scale("damage")
	check(cave_pool <= wood_pool * 1.05,
		"level one's caves stand the wood's pool (%0.2f vs %0.2f)" % [cave_pool, wood_pool])
	check(cave_blow <= wood_blow * 1.05,
		"and the wood's blow (%0.2f vs %0.2f)" % [cave_blow, wood_blow])
	check(run.faction_scale("rate") <= 1.0,
		"and swing no faster than it (%0.2f)" % run.faction_scale("rate"))
	# By the end of the opening island the faction is fully itself, and those are
	# the numbers every level past ten is fought on.
	run.level = 10
	check(is_equal_approx(run.faction_scale("health"), 1.45),
		"the caves are their own pool by level ten (%0.2f)" % run.faction_scale("health"))
	check(is_equal_approx(run.faction_scale("damage"), 1.35),
		"and their own blow (%0.2f)" % run.faction_scale("damage"))
	check(is_equal_approx(run.faction_scale("rate"), 1.05),
		"and their own cadence (%0.2f)" % run.faction_scale("rate"))
	run.biome_id = "wilderness"
	check(is_equal_approx(run.faction_scale("damage"), 1.0),
		"the wood stays the yardstick at depth (%0.2f)" % run.faction_scale("damage"))
	run.biome_id = home
	run.level = home_level


## Inspecting is read-only. Equipping the exact packed piece activates its set
## and welds; selecting the worn slot must not strip it or its roster underlay.
func _check_run_kit() -> void:
	var opener = run.players[1]
	if opener.packed_armor.is_empty() and not opener.armor.is_empty():
		var worn: Dictionary = opener.armor.values()[0]
		check(game.inventory_action("unequip", "run_worn", worn.slot, worn.uid).ok, "put away the auto-equipped reward for inspection")
	check(not opener.packed_armor.is_empty(), "the owner has a carried piece to inspect")
	if opener.packed_armor.is_empty(): return
	var uid := str(opener.packed_armor.keys()[0])
	var piece: Dictionary = opener.packed_armor[uid]
	var slot := str(piece.slot)
	game.paperdoll.open(opener.player_id)
	var choice: Button = game.paperdoll.run_pack_rows.get(uid)
	check(choice != null, "the inventory lists this individual reward")
	if choice == null:
		game.paperdoll.close()
		return
	choice.pressed.emit()
	check(opener.packed_armor.has(uid), "inspection leaves the piece in the owner's pack")
	game.paperdoll.action_buttons.equip.pressed.emit()
	check(opener.armor_piece(slot) == piece and not opener.packed_armor.has(uid), "Equip moves this exact piece")
	check(int(body.rig.armor_piece(slot)) == int(piece.set), "the rig wears the newly selected set")
	for id in piece.mods:
		check(opener.engine.stacks_of(id) > 0, "the equipped weld is active: " + str(id))
	game.paperdoll.slot_rows[slot].button.pressed.emit()
	check(run.armor_for_player(opener.player_id).get(slot) == piece, "inspecting worn armor leaves it equipped")
	game.paperdoll.close()


## Exercise the staff's explicit ranged cast against a damageable receiver.
## Its spell channel stays separate from the staff's physical swings.
func _check_ability_in_hand() -> void:
	var runner = run.players[1]
	var previous := str(runner.weapon_id)
	check(run.admin_give_weapon(runner.peer_id, "staff_fire").ok, "equip the ember staff in the field")
	check(AbilityRules.primary_starter(body.rig) == "fireball", "the staff's primary is the chosen starter")
	var target := SparringBody.new()
	target.slot = 99
	target.authoritative = true
	game.add_child(target)
	target.configure(99, "Spell receiver", body.global_position + Vector3(0, 5, -3))
	target.collision_layer = 2
	target.set_physics_process(false)
	target.set_process(false)
	target.max_health = 500.0
	target.health = target.max_health
	await physics_frame
	var old_aim: Vector3 = body.combat.aim_point
	body.combat.aim_point = target.get_aim_position()
	# Exercise the real rig channel, not a test rig that returns the answer.
	body.rig.trinket_stats["spell_damage"] = 1.0
	var def := AbilityRules.by_id("fireball")
	var saved_stamina: float = body.stamina
	body.stamina = body.max_stamina
	var before: float = body.stamina
	var old_missiles: Array = game.abilities.missiles()
	var cast := bool(body.combat.begin_staff())
	check(cast, "the staff accepts an explicit ranged cast")
	if cast:
		check(body.rig.is_ability() and body.rig.current_clip() == "performance/fireball",
			"the press commits the real Fireball pose")
		check(is_equal_approx(before - body.stamina, Stamina.cost(body, float(def.stamina_cost), true)),
			"the manual cast pays its authored ability cost without a second weapon attack price")
		body.ability.advance(0.49 / body.ability.playback_rate)
		check(game.abilities.missiles().size() == old_missiles.size(), "no projectile before release")
		body.ability.advance(0.02 / body.ability.playback_rate)
		var ball = null
		for missile in game.abilities.missiles():
			if not old_missiles.has(missile) and missile.get("kind") == "fireball":
				ball = missile
		check(is_instance_valid(ball), "the half-second cast cue launches a new orb")
		if is_instance_valid(ball):
			check(is_equal_approx(ball.damage, 72.0) and is_equal_approx(ball.blast_radius, 3.0),
				"the staff channel doubles the payload without doubling its radius")
			for _tick in 60:
				if not ball.flying:
					break
				ball._physics_process(1.0 / 60.0)
			check(not ball.flying and is_equal_approx(target.max_health - target.health, 72.0),
				"the authoritative projectile lands and its blast spends the doubled damage once")
		body.ability.advance((float(def.duration) - body.ability.elapsed + 0.001) / body.ability.playback_rate)
		check(body.combat.begin_staff(), "the next primary can cast after the first finishes")
	body.ability.cancel()
	body.combat.aim_point = old_aim
	body.stamina = saved_stamina
	target.free()
	run.admin_give_weapon(runner.peer_id, previous)


func _check_waves() -> void:
	var gold_before: int = run.gold()
	# The pit still meters its crowd from a queue, and the queue's rhythm is the
	# tuned ten-to-one ramp at half scale: five seconds before the opening body,
	# four and a half before the next, down to half a second. The wood below fights
	# its level all at once, but the clock a pit's wave rides is unchanged.
	var rhythm: Array[float] = [5.0, 4.5, 4.0, 3.5, 3.0, 2.5, 2.0, 1.6, 1.1, 0.5]
	for step in rhythm.size():
		check(absf(run.spawn_interval(step) - rhythm[step]) < 0.001,
			"wait %d is %.1f s (%0.2f)" % [step + 1, rhythm[step], run.spawn_interval(step)])
	check(absf(run.spawn_interval(40) - DirectorScript.SPAWN_TAIL) < 0.001,
		"every body past the tenth comes at the half-second tail")
	# The first tick meets the map's faction roster, not a trickle of watchers.
	run.tick(0.05)
	check(not run._mobs.is_empty(), "the director stood the level's wave on the map")
	check(run._queue.is_empty(), "with nothing owed by the faction queue")
	var wave_total: int = run._roster.size()
	print("ROGUELITE_WAVE level=%d bodies=%d budget=%.1f" % [run.level, wave_total,
		run.wave_budget()])
	var opening_budget := DirectorScript.LEVEL_BUDGET * 0.5
	var spent := 0.0
	for spec in run._roster:
		spent += float(spec.cost)
	check(spent >= opening_budget and spent - float(run._roster.back().cost) < opening_budget,
		"the opening wave stops as soon as it spends half the normal budget")
	check(run.live_mobs().size() - run._blood_live() == wave_total,
		"the whole faction wave is on the field, not queued")
	var listed := 0
	for mob in run.live_mobs():
		if game.guards.has(mob):
			listed += 1
	check(listed == run.live_mobs().size() and listed > 0,
		"every body of the crowd is on the world's hostile list (%d of %d)"
		% [listed, run.live_mobs().size()])
	var first = run._mobs[0]
	check(first != null and is_instance_valid(first), "a mob exists")
	check(str(first.name).begins_with("Rogue"), "the mob carries a run name (%s)" % str(first.name))
	check(first.get("replica") != true, "a host wave is authoritative")
	# An island is an arena, not a town: its bodies name no safe ring, so a wave
	# engages a ranger standing in the middle of it instead of holding off from a
	# sanctuary that covers most of the ground.
	var ring: Variant = first.get("safe_center")
	check(ring is Vector3 and not (ring as Vector3).is_finite(),
		"a run mob is given no town safe ring")
	# A wave is put **on** the party the frame it lands, whatever the ground's own
	# sight range says: a 136 m island can drop a body well outside a watcher's
	# cone, and the handover - not the sighting - is what turns it. `hunting()` is
	# the sighted case, and either one is the wave engaging.
	var quarry: Variant = first.get("player")
	check(bool(first.hunting()) or (quarry != null and is_instance_valid(quarry)
			and bool(quarry.get("alive"))),
		"and it is on a standing ranger the moment it lands (%s)" % str(quarry))
	for family in ["res://scripts/devil_mob.gd", "res://scripts/ranger_clone.gd"]:
		var script = load(family)
		check(script != null and (script as GDScript).can_instantiate(),
			"%s loads" % family)
		var probe = (script as GDScript).new()
		check(probe.has_method("hunt") and probe.has_method("hunting"),
			"%s can acquire the wave's human targets" % family)
		probe.free()
	# Immediate aggro, in motion: the wave is already running at the party inside
	# the first second, at a run and not at the walk of its idle orbit.
	var charging := false
	for _frame in 60:
		await physics_frame
		for mob in run.live_mobs():
			if Vector2(mob.velocity.x, mob.velocity.z).length() > 2.5:
				charging = true
				break
		if charging:
			break
	check(charging, "a wave runs at the party the moment it lands")
	# Stand the body in front of the mob it is fighting (a mob's back is blind by
	# design) and let the two of them settle it on the physics clock.
	body.global_position = first.global_position \
		- (first as Node3D).global_basis.z * 2.4 + Vector3.UP * 1.0
	first.hunt(body)
	var health_before_blow: float = float(body.health)
	for _frame in 300:
		await physics_frame
		if float(body.health) < health_before_blow:
			break
	check(float(body.health) < health_before_blow,
		"the wave lands a blow on a standing body (%d -> %d)" % [
			int(health_before_blow), int(body.health)])
	# A proc chain: give the player a blood arc and hit the mob once.
	var player = run.players.get(1)
	var before := int(player.engine.mod_list().size())
	player.take_mod("chain_lightning")
	check(player.engine.stacks_of("chain_lightning") == 1, "the upgrade stack took")
	check(player.engine.mod_list().size() == before + 1, "and is listed")
	# The trickle may have fielded only one body: the chain needs a second to arc
	# to, so the queue gives one up for the check.
	if run.live_mobs().size() < 2 and not run._queue.is_empty():
		run._spawn_next()
	var second = first
	for mob in run._mobs:
		if is_instance_valid(mob) and mob != first:
			second = mob
			break
	second.global_position = first.global_position + Vector3(1.2, 0.0, 0.0)
	var chain_before: float = float(second.get("health"))
	run.execute_effect(player, {"kind": "chain", "target": first,
		"position": first.global_position, "damage": 4096.0, "proc": 1.0,
		"targets": 4})
	check(float(second.get("health")) < chain_before or second.get("alive") == false,
		"a chain arc spends damage on the next body")
	check(player.kills >= 1, "and the kill is booked to the shooter")
	player.take_mod("split_shot")
	# Arrows are unlimited in this game: no quiver is read and no shaft is spent.
	var arrows_before: int = game.projectiles.size()
	var fired: bool = run.fire(body, body.global_position + Vector3.UP * 1.4,
		Vector3.FORWARD, 60.0, 1.0)
	check(fired, "the director owns a run body's shot")
	check(game.projectiles.size() >= arrows_before + 2, "Arc Split puts more than one shaft in the air")
	var left: Vector3 = (game.projectiles[arrows_before].velocity as Vector3).normalized()
	var right: Vector3 = (game.projectiles[arrows_before + 1].velocity as Vector3).normalized()
	check(absf(left.dot(right) - 1.0) > 0.000001, "the split shafts carry a real spread")
	var newest = game.projectiles[game.projectiles.size() - 1]
	check(int(newest.get("pierce")) >= 1, "the heavy crossbow's pierce rides the arrow")
	check(absf(float(newest.get("proc_coeff")) - 1.5) < 0.001, "and its proc coefficient")
	check(run.admin_give_weapon(player.peer_id, "hatchet_makeshift").ok, "equip the throwing hatchet in the field")
	check(player.take_mod("melee_shockwave").ok, "the equipped hatchet accepts Crescent Wave")
	var throw_before: int = game.projectiles.size()
	var charged_before := int(player.throw_charges)
	var thrown_ok: bool = run.throw_weapon(body, body.global_position + Vector3.UP * 1.4,
		Vector3.FORWARD, 26.0, 1.0, "sword", 5)
	check(thrown_ok, "the director owns a run body's throw")
	check(game.projectiles.size() == throw_before + 1, "a throwing blade leaves the hand")
	check(player.throw_charges == charged_before - 1, "the throw spends one charge")
	var waves_before := _wave_count()
	var swing: Dictionary = player.melee_swing(Vector3.FORWARD)
	check(swing.has("crit"), "a swing answers its crit")
	check(_wave_count() == waves_before, "Crescent Wave stays inactive until a landed hit activates it")
	run.admin_give_weapon(player.peer_id, "xbow_heavy")
	# A level is not clear while a body is still owed. The pit is the gate that
	# queues its crowd, but the rule is the director's and this is the wood
	# reading it: one queued spec over an empty field, and the queue gives that
	# body up on the tick, at once, with no wait to sit through.
	var roll: int = run._rng.state
	var spec: Dictionary = run._pick_spec(false)
	run._queue.append(spec)
	for mob in run._mobs.duplicate():
		if is_instance_valid(mob) and mob.get("alive") != false:
			mob.take_damage(4096.0, 1)
	check(not run.level_cleared, "a level with a body still queued is not clear")
	run.tick(0.05)
	check(run.live_mobs().size() - run._blood_live() == 1,
		"the faction queue gives up its body at once, independent of the brood")
	check(run._queue.is_empty(), "and the queue gives it up")
	# A sweep now includes a finite second roster. Even between packs the
	# level still owes a fight, never an early chest. Drain it through tick,
	# not admin kill (which intentionally cancels all unfielded bodies).
	var brood = run._brood
	check(brood != null and brood.total == 12 and brood.cap == 6,
		"the first solo floor halves both nest arrivals and simultaneous attackers")
	var forms := {}
	var speeds := {}
	var fuses := {}
	for _round in 24:
		for mob in run.live_mobs():
			if mob.is_in_group("blood_spawn"):
				forms[mob.form] = true
				speeds[mob.fast] = true
				fuses[mob.volatile_body] = true
			mob.take_damage(4096.0, 1)
		if run._brood_pending() > 0:
			run.tick(0.01)
			check(not run.level_cleared and _prop_of("portal") == null,
				"an empty moment between packs cannot unseal the floor")
		run.tick(1.0)
		if run.level_cleared:
			break
		check(run._blood_live() <= brood.cap, "blood bodies obey their own live cap")
	check(forms.size() == 4 and speeds.size() == 2 and fuses.size() == 2,
		"the real hatch fields all four forms, both paces and volatile individuals")
	check(brood != null and brood.posts.size() >= 4 and brood.posts.size() <= 6,
		"the brood stalks the map from four to six distinct nests")
	var clear_gold: int = run.gold()
	run.tick(15.0)
	check(run.live_mobs().is_empty() and run.gold() == clear_gold,
		"a cleared floor stays empty and pays its clear once")
	run._rng.state = roll
	check(run.level_cleared, "and the level clears when the map is swept")
	check(run.gold() > gold_before,
		"kills paid gold (%d -> %d)" % [gold_before, run.gold()])
	check(run.gold() == int(game.warband.gold()),
		"and the run's purse is the one purse the town spends")
	check(run.keys_earned == 0, "a non-boss level pays no unlock keys")
	# An elite advertises its rank over its head while it fights. The corpse is
	# not an elite, so the tag leaves on the frame the body dies instead of
	# floating over the five-minute hold. The forced body is the test's, not the
	# run's: the director's RNG is put back where it was so the rest of the walk
	# is the same game it would have been.
	var elite_rng: int = run._rng.state
	var elite_spec: Dictionary = run._pick_spec(true)
	run._spawn_spec(elite_spec, body.global_position + Vector3(0.0, 0.0, 4.0))
	run._rng.state = elite_rng
	var elite = run._mobs[run._mobs.size() - 1]
	var rank_tag = elite.get_node_or_null(CorpseHold.RANK_TAG)
	check(rank_tag is Label3D and str(rank_tag.text) == "ELITE",
		"a forced elite wears its rank over the body")
	elite.take_damage(1.0e7, 1)
	await process_frame
	check(not is_instance_valid(rank_tag), "and the corpse carries no ELITE tag")
	check(is_instance_valid(elite), "while the body still lies where it fell")


func _wave_count() -> int:
	var count := 0
	for child in run.stage.get_children():
		if child is DirectorScript.ProcProjectile and child.kind == "wave":
			count += 1
	return count


func _prop_of(kind: String) -> Node3D:
	for prop in run._props:
		if is_instance_valid(prop) and Props.prop_kind(prop) == kind:
			return prop
	return null




## Every gate standing on the ground, in the order the director stood them.
func _gates() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for prop in run._props:
		if is_instance_valid(prop) and Props.prop_kind(prop) == "portal":
			out.append(prop)
	return out


## The one gate that leads to a biome.
func _gate(biome: String) -> Node3D:
	for gate in _gates():
		if str(Props.payload_of(gate).get("biome", "")) == biome:
			return gate
	return null


func _check_rewards() -> void:
	var primaries := _contracted_chests()
	check(primaries.size() == 1 and run._owed_chests.size() == 2,
		"the opener owes one contracted chest and one bonus chest")
	if primaries.size() != 1: return
	var chest := primaries[0]
	check(_prop_of("pedestal") == null,
		"no separate pedestal deals a draft")
	check(_prop_of("greed") == null,
		"no Greed Totem stands on the level: the bargain is the boss's hoard and the stall")
	check(_gates().is_empty() and not run._opened.has("chest"),
		"clearing the level creates no gate mesh or interaction")
	var saved_level: int = run.level
	run.advance_level("caves")
	check(run.level == saved_level, "there is no route past a sealed floor")
	var chest_serial := int(chest.get_meta("serial"))
	var chest_owner := int(Props.payload_of(chest).get("owner", 0))
	check(chest_owner == 1, "the box is stood for the soul that owns it (%d)" % chest_owner)
	check(not str(Props.payload_of(chest).get("owner_name", "")).is_empty(),
		"and it wears that soul's name on its own plate (%s)"
			% str(Props.payload_of(chest).get("owner_name", "")))
	var draft_table: Dictionary = run.draft_offers.get(chest_serial, {})
	check(draft_table.size() == 1 and draft_table.has(1),
		"the box carries one row, for its owner (%s)" % str(draft_table.keys()))
	var short_rows := 0
	for peer in draft_table:
		if (draft_table[peer] as Array).size() != 3:
			short_rows += 1
	check(short_rows == 0, "and that row is three cards (%d short)" % short_rows)
	# A stale promise with no eligible shelf stays empty instead of paying an
	# unrelated card at the same rarity.
	var probe_body = run.players.get(1)
	var bare: Array = []
	if probe_body != null:
		bare = probe_body.chest_draft(Mods.CHEST_CRITICAL, Mods.RARITY_LEGENDARY, 3)
	check(not Mods.keeps_promise(Mods.promise(Mods.CHEST_CRITICAL,
		Mods.RARITY_LEGENDARY)),
		"a surface with no legendary row is never promised at legendary")
	check(bare.is_empty(), "an empty promised shelf never receives unrelated filler")
	var exhausted: Dictionary = run._chest_offers(Mods.CHEST_CRITICAL, Mods.RARITY_LEGENDARY)
	check(exhausted.is_empty(), "no player's empty shelf creates a cross-category draft")
	var player = run.players.get(1)
	body.teleport_to(chest.global_position + Vector3.BACK * 2.5, 0.0)
	game.controller.camera_rig.follow(body, true)
	RewardAim.face(game, 0.0, 0.12)
	check(not bool(run.choose_draft(1, chest_serial, 0, str(draft_table[1][0])).ok), "an unopened box cannot be spent")
	run._open_chest(chest_serial, body)
	check(not run._opened.has(chest_serial), "the chest waits for its pick")
	check(_gates().is_empty(), "opening a draft without choosing still leaves the field gate-free")
	var chest_offers: Array = run._offers_for(chest_serial, 1)
	check(chest_offers.size() == 3, "the chest offers three promised rows")
	var chest_payload := Props.payload_of(chest)
	var promised := str(chest_payload.get("surface", ""))
	var promised_tier := str(chest_payload.get("tier", ""))
	# The primary opener is the island's promised technique.
	check(promised == Mods.CHEST_ABILITY and promised_tier == Mods.RARITY_COMMON,
		"level one opens on the island's first ABILITY chest, commons (%s/%s)"
			% [promised, promised_tier])
	check(str(chest_payload.get("payout", "")) == Mods.PAYOUT_SKILLS,
		"an ability surface pays a skill")
	check(str(chest_payload.get("offer_kind", "")) == "skill",
		"and its draft is drawn as a skill")
	for id in chest_offers:
		check(player.can_gain_ability(id) and AbilityRules.fits_gear(AbilityRules.by_id(id),
			State.ITEMS[player.weapon_id], {}), "the crossbow can use and improve the offered technique: " + str(id))
	var pick := str(chest_offers[0])
	var rank_before := int(player.ability_level(pick))
	body.global_position += Vector3.BACK * 6.0
	check(not bool(run.choose_draft(1, chest_serial, 0, pick).ok), "a chooser out of reach spends nothing")
	body.teleport_to(chest.global_position + Vector3.BACK * 2.5, 0.0)
	game.controller.camera_rig.follow(body, true)
	# Above, exercise the authority directly: a client could ask despite
	# being out of reach. The successful claim must come from the actual eye.
	if await RewardAim.aim(game, 0):
		RewardAim.key(game, KEY_G)
	check(run.prop_for_serial(chest_serial) == null, "confirming the aimed skill spends the chest")
	check(player.ability_level(pick) == rank_before + 1 and player.ability_levels.has(pick),
		"claiming the observed technique grants one rank to its owner")
	check(run._opened.has(chest_serial), "the chest opens on its pick")
	check(_gates().is_empty() and not run._opened.has("chest") and run._owed_chests.size() == 1,
		"the skill alone does not reveal a route past the unpaid Damage chest")
	if run._owed_chests.size() != 1: return
	var damage_serial := int(run._owed_chests.keys()[0])
	var damage: Node3D = run.prop_for_serial(damage_serial)
	var bonus := Props.payload_of(damage)
	check(bonus.get("owner") == 1 and bonus.get("surface") == Mods.CHEST_DAMAGE
		and bonus.get("tier") == Mods.RARITY_COMMON and bonus.get("payout") == Mods.PAYOUT_CARDS
		and bonus.get("contract", {}).is_empty(), "the bonus is a personal common Damage card chest without a gate contract")
	var cards: Array = run._offers_for(damage_serial, 1)
	check(cards.size() == 3, "the opener's Damage chest offers three cards")
	if cards.is_empty(): return
	for id in cards:
		check(Mods.rarity_of(id) == Mods.RARITY_COMMON and Mods.in_chest_surface(id, Mods.CHEST_DAMAGE),
			"the bonus offers a common Damage card: " + str(id))
	var stacks_before := int(player.engine.stacks_of(cards[0]))
	_claim_test_chest(damage, 1)
	check(player.engine.stacks_of(cards[0]) == stacks_before + 1 and run._opened.has("chest"),
		"claiming the Damage card adds its stack and unseals the portal")
	var gates := _gates()
	check(gates.size() == 3, "three gates stand on the cleared level (%d)" % gates.size())
	var biomes: Array[String] = []
	var factions: Array[String] = []
	for gate in gates:
		var payload := Props.payload_of(gate)
		biomes.append(str(payload.get("biome", "")))
		factions.append(str(payload.get("faction", "")))
	check(not biomes.has("caves") and biomes.count("arena") <= 1,
		"Forest gates cannot skip the biome; at most one is Blood Pit")
	check(factions.count("demons") == 0 and factions.count("clones") == biomes.count("arena"),
		"each destination fields its own faction")
	var trials: Array[String] = []
	var surfaces: Array[String] = []
	var doubles := 0
	var unpaid := 0
	var wrongly_elite := 0
	var broken_hands := 0
	var off_contract := 0
	var promise_rng := RandomNumberGenerator.new()
	promise_rng.seed = 8181
	for gate in gates:
		var contract: Dictionary = Props.payload_of(gate).get("contract", {})
		check(not contract.is_empty(), "the gate carries its contract")
		trials.append(str(contract.get("trial", "")))
		var contract_chest: Dictionary = contract.get("chest", {})
		var surface := str(contract_chest.get("surface", ""))
		var tier := str(contract_chest.get("tier", ""))
		surfaces.append(surface)
		if not Mods.CHEST_SURFACES.has(surface):
			unpaid += 1
		elif not Mods.keeps_promise(Mods.promise(surface, tier), run._party_hands()):
			unpaid += 1
		if str(Mods.surface_payout(surface)) == Mods.PAYOUT_CARDS \
				and not tier.is_empty():
			# The promise is dealt body by body: each body in the run gets a whole
			# hand of the promised surface and tier out of the rows it has left, so
			# a gate can only price a shelf the whole party can still use.
			for hand in run._party_hands():
				var dealt := Mods.deal(promise_rng, Mods.promise(surface, tier), 3,
					hand["taken"], hand["tags"])
				if dealt.size() < 3:
					broken_hands += 1
				for id in dealt:
					if Mods.rarity_of(str(id)) != tier or not Mods.in_chest_surface(str(id), surface):
						off_contract += 1
		if str(contract.get("trial", "")) == "elite" and tier == Mods.RARITY_COMMON:
			wrongly_elite += 1
		if int(contract_chest.get("mult", 1)) > 1:
			doubles += 1
	trials.sort()
	check(trials == ["double", "elite", "open"],
		"one gate each of open, elite and double (%s)" % str(trials))
	check(unpaid == 0,
		"every gate promises a real surface at a tier it can pay (%s)" % str(surfaces))
	check(not surfaces.has(Mods.CHEST_KEY), "no combat gate promises the boss's keys")
	check(surfaces[0] != surfaces[1] and surfaces[1] != surfaces[2]
		and surfaces[0] != surfaces[2],
		"the three gates promise three different chests (%s)" % str(surfaces))
	check(wrongly_elite == 0, "and an elite trial never promises a common chest")
	check(broken_hands == 0,
		"every body a gate's chest is dealt to draws a whole hand (%d short)"
			% broken_hands)
	check(off_contract == 0,
		"and every card in it is the rarity the gate promised (%d off)" % off_contract)
	check(doubles == 1, "exactly one gate promises a 2X chest (%d)" % doubles)
	check(str(Props.payload_of(gates[0]).get("title", "")) == str(StageScript.biome(biomes[0]).name),
		"a gate's lintel carries its own biome")
	var first_label := str(Props.payload_of(gates[0]).get("label", ""))
	check(not first_label.is_empty(), "and the contract line under it")
	var first_surface := str((Props.payload_of(gates[0]).get("contract", {}) as Dictionary)
		.get("chest", {}).get("surface", ""))
	check(first_label.find(Mods.surface_label(first_surface)) >= 0,
		"the lintel names the chest it promises (%s)" % first_label)
	var first_contract: Dictionary = Props.payload_of(gates[0]).contract
	var first_trial := str(first_contract.trial_params.get("label", first_contract.trial))
	check(first_label.find(first_trial.to_upper()) >= 0,
		"and the trial that prices it (%s)" % first_label)
	var closest := INF
	for first in gates.size():
		for second in range(first + 1, gates.size()):
			closest = minf(closest, gates[first].global_position.distance_to(gates[second].global_position))
	check(closest > 3.2, "the three gates stand apart (%.1f m)" % closest)
	# An ability chest pays no armour: a piece is the Gear chest's surface, and
	# its tier is the set floor.
	var opener = run.players.get(1)
	check(opener != null and opener.armor.is_empty() and opener.packed_armor.is_empty(),
		"an ability chest hands out no armour")
	var gear_payload := {"surface": Mods.CHEST_GEAR, "tier": Mods.RARITY_LEGENDARY,
		"payout": Mods.PAYOUT_GEAR, "style": "chest", "mult": 1}
	var gear_chest = run._stand_reward_chest(gear_payload, 1, run.stage.rim_point(2, 6))
	check(gear_chest != null, "a Gear chest stands where the director stands it")
	var gear_serial := int(gear_chest.get_meta("serial"))
	var before_welds: Dictionary = opener.engine.stacks.duplicate()
	var hand_pack = game.warband.pack_of(opener.player_id)
	var hands_before: Dictionary = hand_pack.counts().duplicate()
	var worn_before: Dictionary = game.warband.roster.equipped_of(opener.player_id).duplicate()
	body.global_position = gear_chest.global_position + Vector3.BACK
	var gear_offers: Array = run._offers_for(gear_serial, 1)
	run._open_chest(gear_serial, body)
	check(gear_offers.size() == 3 and opener.packed_armor.is_empty() and hand_pack.counts() == hands_before,
		"opening Gear offers three pieces without granting any of them")
	check(run.prop_for_serial(gear_serial) == gear_chest,
		"the Gear chest waits for its owner's selection")
	if gear_offers.size() != 3: return
	check(run.choose_draft(1, gear_serial, 0, str(gear_offers[0])).get("ok", false),
		"the owner chooses one of the actual gear offers")
	game.roguelite_hud.close_all()
	check(opener.armor.size() == 1 and opener.packed_armor.is_empty() and hand_pack.counts() == hands_before
		and game.warband.roster.equipped_of(opener.player_id) == worn_before,
		"only the selected armor is equipped, without granting bonus hand gear")
	if opener.armor.is_empty(): return
	var floor_rank := ArmorLoot.quality_rank(ArmorData.NONE) + Mods.tier_rank(
		Mods.RARITY_LEGENDARY)
	var gear_piece: Dictionary = opener.armor.values()[0]
	check(ArmorLoot.quality_rank(int(gear_piece.set)) >= floor_rank, "the equipped piece clears the tier floor")
	check(gear_piece.uid == gear_offers[0] and not _piece_mods(gear_piece).is_empty(), "a worn piece retains its identity and welds")
	for id in _piece_mods(gear_piece):
		check(opener.engine.stacks_of(id) == mini(Mods.max_stacks(id), int(before_welds.get(id, 0)) + 1),
			"a gear choice activates its welded stack: " + str(id))
	check(not run._props_by_serial.has(gear_serial),
		"the Gear chest is spent only after its choice")
	print("ROGUELITE_ARMOUR %s" % ArmorLoot.status_line(gear_piece))
	# The card is where the piece is read. A welded row that never reaches it
	# leaves the player holding what looks like plain armour.
	var card = ItemCard.new()
	card.compose(str(gear_piece.get("item_id", "")), null, "Carried this run.",
		1, "", -1, gear_piece)
	var drawn := _card_labels(card)
	var named := {}
	for line in drawn:
		named[str(line).trim_suffix(":").to_upper()] = true
	var welded_ids := _piece_mods(gear_piece)
	check(welded_ids.is_empty() or named.has("WELDED"),
		"a welded piece's card carries the WELDED section: %s" % ", ".join(drawn))
	for id in welded_ids:
		check(named.has(str(Mods.name_of(str(id))).to_upper()),
			"the card names the welded row %s: %s" % [str(id), ", ".join(drawn)])
	card.free()
	var packed_before: Dictionary = opener.packed_armor.duplicate(true)
	run._open_chest(gear_serial, body)
	run.refresh_runner_gear(body)
	check(opener.packed_armor == packed_before and opener.armor.size() == 1 and opener.armor_piece(gear_piece.slot) == gear_piece,
		"a spent chest and gear refresh neither grant nor equip another piece")
	# Two copies of one base piece are not interchangeable. Only worn welds
	# affect combat; dropping or swapping them cannot destroy capped ownership.
	var probe = RunPlayerScript.new()
	probe.engine = ProcEngineScript.new(4242, 9)
	probe.set_weapon("bow_long")
	var first := {"uid": "a", "slot": "head", "set": 2, "item_id": "armor_plate_head",
		"name": "Warden Sallet", "level": 40, "mods": ["rapid_fire", "vitality"]}
	var second := first.duplicate(true)
	second.uid = "b"
	second.mods = ["vitality"]
	var cap := Mods.max_stacks("vitality")
	probe.engine.add_mod("vitality", cap)
	check(probe.pack_armor(first) and probe.pack_armor(second) and probe.equip_packed("a"), "distinct copies fit one slot")
	check(is_equal_approx(probe.engine.stat("attack_mult"), float(Mods.get_mod("rapid_fire").stats.attack_mult))
		and not probe.can_drop_upgrade("mod", "rapid_fire"),
		"the sallet grants its exact attack rate but not a loose rank")
	check(probe.equip_packed("b") and probe.packed_armor.a == first and is_zero_approx(probe.engine.stat("attack_mult")),
		"replacing an identical base returns the right welds to the pack")
	check(probe.remove_worn("head", "a", false).is_empty() and probe.armor.head == second,
		"a stale worn selection cannot drop its replacement")
	check(probe.equip_packed("a") and probe.engine.stacks_of("rapid_fire") == 1, "rewearing never farms a weld")
	check(probe.drop_upgrade("mod", "vitality") and probe.engine.stacks_of("vitality") == cap,
		"removing a loose rank exposes the capped weld")
	probe.remove_worn("head", "a", true)
	check(probe.engine.stacks_of("vitality") == cap - 1 and probe.engine.stacks_of("rapid_fire") == 0,
		"removing armor preserves exactly the remaining acquired ranks")
	check(not probe.can_drop_upgrade("ability", "snap_shot"), "an innate attack cannot be dropped")
	probe.engine.add_mod("glass_cannon")
	check(not probe.drop_upgrade("mod", "glass_cannon") and probe.engine.stacks_of("glass_cannon") == 1,
		"Greed bargains cannot be discarded to escape their price")
	probe.free()
	# The shop's counter sells for the same gold the town spends.
	var wares := [{"id": "rapid_fire", "name": "Berserk Rate", "price": 10,
		"rarity": "common"}, {"id": "broadhead", "name": "Broadhead", "price": 10,
		"rarity": "common"}]
	var stock := {1: wares}
	var shop: Node3D = run._spawn_prop("shop", run.stage.rim_point(1, 6), {"stock": stock})
	run.shop_wares[int(shop.get_meta("serial"))] = stock
	var purse_before: int = run.gold()
	body.global_position = shop.global_position + Vector3.BACK
	# Even a stale ware cannot spend gold or mark itself sold on refusal.
	var unavailable: Dictionary = run.buy(int(shop.get_meta("serial")), 1, 1, run.shop_quote(wares[0], 1))
	check(not bool(unavailable.ok) and run.gold() == purse_before
		and not bool(wares[1].get("sold", false)), "a stale quote leaves the purse intact")
	var bought: Dictionary = run.buy(int(shop.get_meta("serial")), 0, 1, run.shop_quote(wares[0], 1))
	check(bool(bought.get("ok", false)), "the stall sells a ware")
	check(run.gold() == purse_before - 10, "and takes its price in gold")
	check(int(game.warband.gold()) == run.gold(), "from the shared purse")
	check(not (shop.get_node("Samples/rapid_fire") as Node3D).is_visible_in_tree()
		and (shop.get_node("Samples/broadhead") as Node3D).is_visible_in_tree(),
		"only the sample whose sale landed leaves the counter")


## The authored model stands on the prop's own origin: every plaque, the chest's
## lamp and the gate's promise sheet hang from that origin. The GLB lays its
## variants out along +x for the bake sheet, so a variant left where the sheet
## put it stands beside its own name.
func _check_prop_models() -> void:
	for style in ["chest", "mini", "elite"]:
		var visual: Node3D = ChestVisual.new()
		visual.setup(style, Color.WHITE)
		var box := _model_bounds(visual)
		check(box.size.x > 0.0 and absf(box.get_center().x) < 0.02,
			"the %s chest is centred on the prop its plate hangs from (%.2f m off)"
				% [style, box.get_center().x])
		visual.free()
	for biome in ["wilderness", "caves", "arena"]:
		var visual: Node3D = GateVisual.new()
		visual.setup(biome, Color.WHITE, Mods.CHEST_ABILITY, "combat")
		var box := _model_bounds(visual)
		check(box.size.x > 0.0 and absf(box.get_center().x) < 0.02,
			"the %s gate is centred on the prop its sheet and plates hang from (%.2f m off)"
				% [biome, box.get_center().x])
		visual.free()


## The authored model's bounds in the prop's own space. The variant node is the
## prop's first child; the plates, lamp and sheet that follow are the prop's own.
func _model_bounds(prop: Node3D) -> AABB:
	var model := prop.get_child(0) as Node3D
	if model == null:
		return AABB()
	var meshes: Array = []
	if model is MeshInstance3D:
		meshes.append(model)
	meshes.append_array(model.find_children("*", "MeshInstance3D", true, false))
	var total := AABB()
	var first := true
	for mesh_node in meshes:
		var placed: AABB = _relative(mesh_node, prop) * (mesh_node as MeshInstance3D).get_aabb()
		total = placed if first else total.merge(placed)
		first = false
	return total


func _relative(node: Node, ancestor: Node) -> Transform3D:
	var out := Transform3D.IDENTITY
	while node != null and node != ancestor:
		out = (node as Node3D).transform * out
		node = node.get_parent()
	return out


func _gate_ready() -> bool:
	var deadline := Time.get_ticks_msec() + 30000
	while run.is_preparing() and Time.get_ticks_msec() < deadline:
		await process_frame
	if run.is_preparing():
		check(false, "Timed out waiting for live gate activation")
		quit(1)
		return false
	return true


func _check_portal() -> void:
	# The dead of level one lie on its ground until another level begins: a gate
	# press is a new level's ground, and no corpse should walk through it.
	var old_corpses: Array = run.corpses.duplicate()
	check(not old_corpses.is_empty(), "the cleared level left its dead on the island")
	# The next combat stage remains Forest; the reward chooses the trial.
	check(run.biome_id == "wilderness", "the run opened in the wood (%s)" % run.biome_id)
	var gate := _gate("wilderness")
	check(gate != null, "a Forest reward gate is standing")
	check(int(Props.payload_of(gate).get("next_level", -1)) == run.level + 1,
		"each gate names the level behind it")
	var before_level: int = run.level
	var before_island: int = run.stage_index
	var stage_before = run.stage
	# The press a player actually makes: stand at the gate and use it.
	body.global_position = gate.global_position + Vector3(0.0, 0.0, 2.0)
	check(run.nearest_prop(body.global_position) == gate, "the gate is the prop in reach")
	check(run.interact(body), "the gate takes the press")
	if not await _gate_ready(): return
	check(run.level == before_level + 1, "the gate takes the next level")
	check(run.stage_index == before_island, "and the same depth block keeps its number")
	check(run.biome_id == "wilderness", "combat travel keeps the Forest biome")
	check(str(run.state().get("faction", "")) == "watchers",
		"the current biome's faction owns the wave")
	check(run.stage != null and is_instance_valid(run.stage) and run.stage != stage_before,
		"same-biome travel still builds fresh ground")
	check(run.level_cleared == false and run.wave_active, "the next level opens on its wave")
	check(body.global_position.y > 600.0, "the party stands on the island")
	check(run.stage.arena_layout != null, "Forest stage mounts its authored layout")
	check(not run.stage.floor_bodies().is_empty(), "the layout supplies physical ground")
	check(run.stage.contains(body.global_position), "the party lands inside the arena")
	for slot in 3:
		check(run.stage.contains(run.stage.gate_point(slot, 0.4189, 9.5)),
			"reward gate stands on reachable arena ground")
	await process_frame
	var lying := 0
	for corpse in old_corpses:
		if is_instance_valid(corpse):
			lying += 1
	check(lying == 0, "a new level clears the old corpses (%d still lying)" % lying)
	check(run.corpses.is_empty(), "and the director forgets them")
	await physics_frame
	run.tick(0.6)
	check(run._blood_live() >= 2 and run._brood.posts.size() >= 4,
		"the ordinary Forest fields its own brood pack")


## Walk up, read the real market's small print, step away. None of those UI
## verbs grants a perk, spends a coin or opens the exits instead of the chest.
func _check_unsigned_ledger() -> void:
	var stall := _prop_of("shop")
	if stall == null:
		return
	var serial := int(stall.get_meta("serial"))
	var wares: Array = run.shop_wares_for(serial, 1)
	var index := wares.find_custom(func(w): return w.get("compact", false))
	check(index >= DirectorScript.MARKET_WARES, "compacts supplement the ordinary wares")
	if index < 0:
		return
	var before := int(run.gold())
	var runner = run.player_of_peer(1)
	var held := int(runner.engine.total_stacks())
	body.global_position = stall.global_position + Vector3.BACK * 0.8
	# Aim the playing eye across the real counter without moving the body. G is
	# still the stall menu, but only the ware the reticle inspects gets a price.
	var eye := root.get_camera_3d()
	var previous := eye.global_transform
	var first := stall.get_node("Samples/" + str(wares[0].id)) as Node3D
	var second := stall.get_node("Samples/" + str(wares[1].id)) as Node3D
	var a := first.get_node("FocusDetail") as Node3D
	var b := second.get_node("FocusDetail") as Node3D
	var from := stall.global_position + Vector3(0, 1.6, 1.15)
	eye.look_at_from_position(from, first.global_position)
	game._update_prompt()
	check(a.is_visible_in_tree() and not b.is_visible_in_tree(), "only the first sample has its quote")
	eye.look_at(second.global_position)
	game._update_prompt()
	check(not a.is_visible_in_tree() and b.is_visible_in_tree(), "aim crosses to the second quote")
	eye.look_at(from + Vector3.BACK)
	game._update_prompt()
	check(not a.is_visible_in_tree() and not b.is_visible_in_tree(), "looking off the wares clears the quote")
	eye.global_transform = previous
	var hud = game.roguelite_hud
	check(run.interact(body) and hud._shop_open, "G opens a shop, not a purchase")
	var turn: Button = hud._overlay_body.get_node_or_null("TurnLedger")
	check(is_instance_valid(turn), "the stall offers its optional second page")
	if not is_instance_valid(turn):
		return
	turn.pressed.emit()
	check(hud._overlay_body.get_node("Cards").get_child_count() == DirectorScript.COMPACTS_PER_STOP, "the ledger has a bounded choice")
	var ware: Dictionary = wares[index]
	var terms := Mods.get_mod(str(ware.id))
	var copy := _card_labels(hud._shop_buttons[0])
	check("\n".join(copy).contains(str(terms.benefit)) and "\n".join(copy).contains(str(terms.cost)),
		"the actual purchase button shows both terms without relying on hover")
	check(hud.close_top() and run.gold() == before and runner.engine.total_stacks() == held
		and _gates().is_empty(), "declining a compact keeps purse, build and reward gates unchanged")
	var quote: Dictionary = run.shop_quote(ware, 1)
	for stale in [{"id": ""}, {"price": 0}, {"field": -1}, {"player_id": -1}]:
		check(not run.buy(serial, index, 1, quote.merged(stale, true)).ok, "reject stale terms: %s" % stale)
	game.warband.spend_gold(before)
	check(not run.buy(serial, index, 1, quote).ok and run.gold() == 0
		and runner.engine.total_stacks() == held, "an empty party purse cannot sign on credit")
	game.warband.award_gold(before)
	body.global_position += Vector3.RIGHT * 10.0
	check(not run.buy(serial, index, 1, quote).ok and run.gold() == before
		and runner.engine.total_stacks() == held, "walking away or replaying a stale price cannot seal the deal")


func _check_shop_and_boss() -> void:
	# Level six is the mid-block market: five combat levels first, then no wave,
	# a stall and a reward chest, no rack, and gates back to combat rather than a boss.
	# A market jump still replaces the ground and retires the previous corpses.
	var market_rng: int = run._rng.state
	run._spawn_spec(run._pick_spec(false), body.global_position + Vector3(0.0, 0.0, 4.0))
	run._rng.state = market_rng
	var market_corpse = run._mobs[run._mobs.size() - 1]
	market_corpse.take_damage(1.0e7, 1)
	run.admin_goto_level(6)
	# The free is queued for the end of the frame, so the corpse's own flag is
	# the evidence here: this function runs on the caller's frame.
	check(not is_instance_valid(market_corpse)
			or (market_corpse as Node).is_queued_for_deletion(),
		"a level begun on the same island clears the old corpse")
	check(run.market_level and run.shop_level and run.level == 6,
		"level 6 is the market level")
	check(not run.wave_active, "the market sends no wave")
	await _check_perimeter()
	check(_prop_of("shop") != null, "the market stall stands")
	_check_unsigned_ledger()
	check(_prop_of("rack") == null, "the market has no weapon rack")
	var market_chest := _prop_of("chest")
	check(market_chest != null, "the market stands a reward chest")
	var market_payload := Props.payload_of(market_chest)
	var market_surface := str(market_payload.get("surface", ""))
	check(Mods.CHEST_SURFACES.has(market_surface) and market_surface != Mods.CHEST_KEY,
		"the market rolls a non-Key reward (%s)" % market_surface)
	check(Mods.keeps_promise(Mods.promise(market_surface, str(market_payload.get("tier", ""))), run._party_hands()),
		"the market's advertised surface can pay its advertised grade")
	check(not str(market_payload.get("label", "")).is_empty(),
		"and says so on its lid (%s)" % str(market_payload.get("label", "")))
	check(str(run.state().get("kind", "")) == "market"
		and bool(run.state().get("market_level", false)),
		"the state names the market")
	check(_gates().is_empty(), "no exit exists before collecting the market reward")
	# Safe levels still pay the reward promised at their entrance.
	var market_serial := int(market_chest.get_meta("serial"))
	body.global_position = market_chest.global_position + Vector3.BACK * 1.6
	var market_player = run.players.get(1)
	var market_payout := str(market_payload.get("payout", ""))
	if market_payout == Mods.PAYOUT_CARDS:
		var market_table: Dictionary = run.draft_offers.get(market_serial, {})
		check(market_table.size() == 1 and market_table.has(1),
			"the market's box carries one row, for the soul it stands for (%s)" % str(
				market_table.keys()))
		run._open_chest(market_serial, body)
		var market_offers: Array = run._offers_for(market_serial, 1)
		check(market_offers.size() == 3,
			"the market's chest lays out three cards a body")
		var market_stacks: int = market_player.engine.total_stacks()
		check(run.choose_draft(1, market_serial, 0, str(market_offers[0])).get("ok", false),
			"the market's first card is taken")
		check(market_player.engine.total_stacks() == market_stacks + 1,
			"and it lands on the body")
	elif market_payout == Mods.PAYOUT_SKILLS:
		run._open_chest(market_serial, body)
		var skill_offers: Array = run._offers_for(market_serial, 1)
		var held_before := int(market_player.ability_level(str(skill_offers[0])))
		check(skill_offers.size() == 3,
			"the market's box lays out three skills a body (%d)" % skill_offers.size())
		check(run.choose_draft(1, market_serial, 0, str(skill_offers[0])).get("ok", false),
			"the market's first skill is taken")
		check(market_player.ability_level(str(skill_offers[0])) == held_before + 1,
			"the market awards a rank in the skill actually selected")
	else:
		check(market_payout == Mods.PAYOUT_GEAR, "the remaining market reward is a Gear choice")
		var packed_before: int = market_player.packed_armor.size()
		run._open_chest(market_serial, body)
		var gear_offers: Array = run._offers_for(market_serial, 1)
		check(gear_offers.size() == 3 and market_player.packed_armor.size() == packed_before,
			"the market Gear chest offers three pieces without granting on open")
		if gear_offers.size() != 3: return
		var chosen: Dictionary = Props.payload_of(run.prop_for_serial(market_serial)).gear[gear_offers[0]]
		check(run.choose_draft(1, market_serial, 0, str(gear_offers[0])).get("ok", false)
			and market_player.armor_piece(chosen.slot) == chosen and market_player.packed_armor.size() == packed_before,
			"the market equips only the chosen piece")
	var market_gates := _gates()
	check(run._opened.has("chest") and market_gates.size() == 3, "the spent market box reveals all three gates")
	var all_combat := true
	for gate in market_gates:
		if str(Props.payload_of(gate).get("kind", "")) != "combat":
			all_combat = false
	check(all_combat, "the market's gates lead back to combat")
	check(not run._props_by_serial.has(market_serial), "and the market's chest is spent")
	run._take_portal(int(market_gates[0].get_meta("serial")), body)
	if not await _gate_ready(): return
	check(run.level == 7 and run.wave_active and not run.shop_level
		and not run.market_level,
		"the market's gate opens level 7's wave")
	# The full shop has a larger stall and a reward chest, never replacement weapons.
	run.admin_goto_level(9)
	check(run.shop_level and not run.market_level and run.level == 9,
		"level 9 is the full shop level")
	check(not run.wave_active, "the shop level sends no wave")
	await _check_perimeter()
	check(_prop_of("shop") != null, "the shop stall stands")
	check(_prop_of("rack") == null, "the full shop has no weapon rack")
	var shop_chest := _prop_of("chest")
	check(shop_chest != null and Props.payload_of(shop_chest).get("surface") != Mods.CHEST_KEY,
		"the shop stands an ordinary reward, never the boss's Key chest")
	check(_gates().is_empty(), "the full shop also waits for its reward")
	_claim_test_chest(shop_chest, 1)
	var gates := _gates()
	check(gates.size() == 1, "the shop reveals one current-biome boss gate")
	var all_boss := true
	for gate in gates:
		if str(Props.payload_of(gate).get("kind", "")) != "boss":
			all_boss = false
	check(all_boss, "and every one of them leads to the boss")
	# The Forest boss cannot be replaced with a Cave or Blood Pit encounter.
	run._take_portal(int(_gate("wilderness").get_meta("serial")), body)
	if not await _gate_ready(): return
	check(run.level == 10 and run.boss_level, "level 10 is the boss")
	check(run.biome_id == "wilderness", "the boss closes the locked Forest biome")
	check(run.stage_index == 0, "the boss closes the first island")
	var has_boss := false
	for spec in run._roster:
		if bool((spec as Dictionary).get("boss", false)):
			has_boss = true
	check(has_boss, "the boss level's roster carries the faction's boss")
	var keys_before: int = int(meta.keys)
	await physics_frame
	await physics_frame
	var boss_blood := 0
	var mothers := 0
	var reserved_young := 0
	for _round in 60:
		run.tick(2.5)
		for mob in run.live_mobs():
			if mob.is_in_group("blood_spawn"):
				boss_blood += 1
				if mob.matriarch:
					mothers += 1
					reserved_young += mob._litter.count
				mob.take_damage(4096.0, 1)
		run.tick(0.2)
		if run._brood_pending() == 0 and run._blood_live() == 0:
			break
	check(mothers == 1 and reserved_young > 0 and boss_blood + reserved_young == roundi(18 * 0.25),
		"the matriarch and her unhatched young share the reduced Forest boss allowance")
	check(not run.level_cleared and int(meta.keys) == keys_before, "the brood is not the floor boss")
	check(run.live_mobs().size() > 1, "the boss still has an escort")
	for mob in run.live_mobs():
		if run._mob_specs[mob.get_instance_id()].get("boss", false):
			mob.take_damage(4096.0, 1)
			break
	run.tick(0.2)
	check(run.level_cleared and run.live_mobs().is_empty(), "the boss alone clears its level")
	check(int(meta.keys) == keys_before, "the boss's death does not bank its keys")
	var key_serial := 0
	for serial in run._owed_chests.keys():
		var reward: Node3D = run.prop_for_serial(serial)
		var payload := Props.payload_of(reward)
		if payload.get("surface") == Mods.CHEST_KEY:
			check(key_serial == 0 and int(run._owed_chests[serial]) == 0 and int(payload.get("owner", 0)) <= 0
				and payload.get("tier") == Mods.RARITY_LEGENDARY and not run.draft_offers.has(serial),
				"the boss stands one legendary party Key chest with no draft")
			key_serial = serial
		else:
			_claim_test_chest(reward, 1)
	check(key_serial > 0 and _gates().is_empty() and int(meta.keys) == keys_before,
		"the unclaimed Key still seals the Cave after all personal rewards are spent")
	if key_serial == 0: return
	var earned_before: int = run.keys_earned
	_claim_test_chest(run.prop_for_serial(key_serial), 1)
	run._open_chest(key_serial, body)
	check(run.prop_for_serial(key_serial) == null and int(meta.keys) == keys_before + 3
		and run.keys_earned == earned_before + 3, "opening the boss Key chest banks three keys exactly once")
	var out := _gate("caves")
	check(out != null and _gates().size() == 1, "one Cave gate stands past the Forest boss")
	run._take_portal(int(out.get_meta("serial")), body)
	if not await _gate_ready(): return
	check(run.level == 11 and run.stage_index == 1, "level 11 stands on island 2")
	check(run.biome_id == "caves" and run.run_biome_id == "caves", "the second biome is Cave")
	check(str(run.state().get("faction", "")) == "demons", "with demons behind it")
	check(run.stage != null and is_instance_valid(run.stage), "the new island is built")
	check(body.global_position.y > 600.0, "the party stands on the new island")
	check(run.stage.is_chamber() and run.stage.arena_layout != null,
		"the Cave mounts its authored arena layout")
	check(not run.stage.floor_bodies().is_empty() and run.stage.contains(body.global_position),
		"Cave arrival has physical ground under the party")
	check(run.stage.air() != null, "the Cave carries its enclosed atmosphere")
	# Exercise the Blood Pit through an actual paid combat board, not the boss transition.
	run.admin_kill_all()
	run.tick(0.05)
	for serial in run._owed_chests.keys():
		_claim_test_chest(run.prop_for_serial(serial), 1)
	for _roll in 64:
		if _gate("arena") != null:
			break
		run.admin_stand_gates(true)
	var blood_gate := _gate("arena")
	check(blood_gate != null, "a combat board can offer Blood Pit")
	if blood_gate == null:
		return
	run._take_portal(int(blood_gate.get_meta("serial")), body)
	if not await _gate_ready(): return
	check(run.level == 12 and run.biome_id == "arena" and run.run_biome_id == "caves",
		"Blood Pit does not replace Cave progression")
	# The pit's brain performs item skills from `Medium` up, and the session stands
	# on `Hard`: every clone this island lands carries one skill of its own, fit to
	# the hand that will fire it.
	await physics_frame
	await physics_frame
	for _round in 14:
		run.tick(2.5)
		if run.live_mobs().size() > run._blood_live():
			break
	var pit: Array = []
	for mob in run.live_mobs():
		if mob.has_method("ai_tier_name"):
			pit.append(mob)
	check(pit.size() == 1 and run._blood_live() > 0,
		"the pit fields its duellist without spending its place on the brood")
	var armed := 0
	var fit := 0
	for mob in pit:
		check(str(mob.ai_tier_name()) == CloneAi.name_of(CloneAi.current_tier),
			"a pit body fights on the session's tier (%s)" % str(mob.ai_tier_name()))
		var skill := str(mob.get("ability_id"))
		if skill.is_empty():
			continue
		armed += 1
		if AbilityRules.fits_rig(AbilityRules.by_id(skill), mob.rig):
			fit += 1
	check(armed == pit.size(), "every pit body carries a skill of its own (%d of %d)"
		% [armed, pit.size()])
	check(armed == fit, "and each is one their own hand can fire (%d of %d)" % [fit, armed])
	run.queue_clear()
	run._free_mobs()


## Walk the real shop clock while the party is at the desk. The brood is
## optional, but not fictitious; the exit and every actual trader must be
## inside the sanctuary even on the Hollow's offset and settled floor.
func _check_perimeter() -> void:
	var hatch = run._brood
	check(hatch != null and hatch.total >= 3 and hatch.total <= 5 and hatch.cap == 2,
		"the Forest trading perimeter has a quarter-sized brood")
	if hatch == null:
		return
	await physics_frame
	await physics_frame
	run.tick(0.6)
	check(run._blood_live() >= 1 and not run.wave_active, "the perimeter lands without sealing the shop")
	for prop in run._props:
		check(hatch.sheltered(prop.global_position, -3.4),
			"the entire interaction area of %s is protected" % Props.prop_kind(prop))
	for mob in run.live_mobs():
		check(not hatch.sheltered(mob.global_position, 3.4),
			"even a volatile perimeter spawn cannot burst into the shop")


## A double contract promises a 2X chest, and a chest is stood one a soul: a 2X
## promise under a party of two is four boxes, two for each player, each with its
## own three offers and its owner's name on the plate.
func _check_double_chest() -> void:
	run.queue_clear()
	run._free_mobs()
	run.wave_active = false
	run.level_cleared = false
	run._clear_stage_props()
	run.active_contract = {
		"kind": "combat", "biome": run.biome_id, "faction": "clones",
		"trial": "double",
		"trial_params": {"id": "swarm", "label": "Swarm", "budget_mult": 1.5, "live_cap_add": 6},
		"chest": {"surface": Mods.CHEST_ATTACK, "tier": Mods.RARITY_COMMON,
			"mult": 2},
		"label": "ATTACK  ·  COMMON  ·  2X  ·  SWARM",
	}
	# One soul at the table first: the promise is two boxes for that soul.
	run._clear_level()
	var contracted := _contracted_chests()
	check(contracted.size() == 2,
		"a 2X contract stands two boxes for the one soul in the run (%d)"
			% contracted.size())
	check(_chest_owners(contracted) == [1, 1],
		"both of them that soul's (%s)" % str(_chest_owners(contracted)))
	check(_chest_drafts(contracted) == 2,
		"each with the owner's full promised draft (%d)" % _chest_drafts(contracted))
	# A second soul joins the run. The promise doubles again, and neither player
	# can spend the other's box.
	var guest_peer := 1_203_456_789 # A real ENet peer isn't a seat number.
	var second := int(game.warband.enlist_player("Brine"))
	game.controller.spawn_player(guest_peer, second, body.global_position + Vector3.RIGHT * 2.0, true)
	run.peer_field_ready(guest_peer)
	check(run.players.has(guest_peer), "Seating a late guest adds it to the live run")
	run._clear_stage_props()
	run._clear_level()
	contracted = _contracted_chests()
	check(contracted.size() == 4,
		"a 2X contract under two players stands four boxes (%d)" % contracted.size())
	var owners := _chest_owners(contracted)
	check(owners.count(1) == 2 and owners.count(guest_peer) == 2,
		"two for each soul (%s)" % str(owners))
	check(_chest_drafts(contracted) == 4,
		"and every box deals the hand bought by its own opener (%d)"
			% _chest_drafts(contracted))
	# A press on somebody else's box spends nothing at all.
	var foreign = null
	for chest in contracted:
		if int(Props.payload_of(chest).get("owner", 0)) == guest_peer:
			foreign = chest
			break
	if foreign != null:
		var stacks_before: int = run.players.get(1).engine.total_stacks()
		run._open_chest(int(foreign.get_meta("serial")), body)
		check(run.players.get(1).engine.total_stacks() == stacks_before,
			"a player cannot open another player's chest")
		check(run.draft_offers.has(int(foreign.get_meta("serial"))),
			"and the box keeps its own owner's draft")
	check(_gates().is_empty(), "neither soul's unopened reward can reveal a gate")
	# A standing soul opens its own chest; the party member still on the
	# ground is raised by that first lid, before they claim their own.
	var fallen = run.players[guest_peer].body
	fallen.health = 0.0
	fallen.enter_downed(1)
	fallen.take_damage(50.0, 1)
	run.tick(0.2)
	check(fallen.alive and fallen.downed, "the downed guest is held for the chest")
	run._open_chest(foreign.get_meta("serial"), fallen)
	check(not run._level_raised and not run._chest_paid.has(foreign.get_meta("serial")),
		"a downed guest cannot pay or open a chest for their own revive")
	for serial in run._owed_chests.keys():
		if int(run._owed_chests[serial]) == 1:
			_claim_test_chest(run.prop_for_serial(serial), 1)
	check(not fallen.downed and is_equal_approx(fallen.health, fallen.max_health * 0.5),
		"a living opener's first lid raises the downed guest at half health")
	check(_gates().is_empty(), "the host cannot reveal the gates past a guest's boxes")
	# Disconnect partway through a two-box contract: keep the guest's first
	# purchase, retire only its outstanding personal box, never pay the host.
	_claim_test_chest(foreign, guest_peer)
	check(_gates().is_empty(), "an unclaimed second copy still seals the route")
	var purse: int = run.gold()
	run.peer_departed(guest_peer)
	game.controller.remove_player(guest_peer)
	check(_gates().size() == 3 and run.gold() == purse,
		"a departed chooser cannot strand the connected party or pay it again")


func _claim_test_chest(chest: Node3D, peer: int) -> void:
	if not is_instance_valid(chest):
		check(false, "the owed chest exists")
		return
	var actor = run.players[peer].body
	actor.global_position = chest.global_position + Vector3.BACK * 1.5
	var serial := int(chest.get_meta("serial"))
	run._open_chest(serial, actor)
	if not run._offers_for(serial, peer).is_empty():
		check(bool(run.choose_draft(peer, serial, 0, str(run._offers_for(serial, peer)[0])).ok), "the owner takes a remaining plaque")
		# The fixture calls the authority directly; close its local UI before the next interaction.
		if peer == run.local_peer() and game.roguelite_hud.draft_open():
			game.roguelite_hud.close_all()


## Every chest standing on the level that wears a contract: the level's main boxes.
func _contracted_chests() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for prop in run._props:
		if not is_instance_valid(prop) or Props.prop_kind(prop) != "chest":
			continue
		if not Props.payload_of(prop).get("contract", {}).is_empty():
			out.append(prop)
	return out


## The owner each of those boxes was stood for, in the order they stand.
func _chest_owners(chests: Array[Node3D]) -> Array:
	var out: Array = []
	for chest in chests:
		out.append(int(Props.payload_of(chest).get("owner", 0)))
	out.sort()
	return out


## Equipment may have granted Big Chests or Hoarder before this contract.
## A 2X promises two complete *personal* deals, not a reset to three plaques.
func _chest_drafts(chests: Array[Node3D]) -> int:
	var count := 0
	for chest in chests:
		var payload := Props.payload_of(chest)
		var owner := int(payload.get("owner", 0))
		var offers: Variant = run.draft_offers.get(int(chest.get_meta("serial")),
			payload.get("offers", {}))
		if not offers is Dictionary:
			continue
		var row: Variant = (offers as Dictionary).get(owner, [])
		var expected := maxi(1, 3 + roundi(float(run.players[owner].engine.stat("chest_offers"))))
		if row is Array and (row as Array).size() == expected:
			count += 1
	return count


## Faulty Chests: the cards a body walks away from do not vanish. Each stack
## keeps one, laid at the box's own feet as a one-card pickup with that soul's
## name on it. A chest with no stack behind it still spends what it was not
## asked for, so the two halves are checked against each other.
func _check_kept_offers() -> void:
	var hand = run.players.get(1)
	check(hand != null and is_instance_valid(hand), "the soul has a runtime")
	if hand == null or not is_instance_valid(hand) or run.stage == null:
		return
	var offered: Array[String] = ["steady_draw", "rapid_fire", "heavy_caliber"]
	# Without the row, the two cards the body did not take are only spent.
	var stale_hand := offered.duplicate()
	stale_hand.append("fleet_roll")
	var plain := _stand_test_chest(1, stale_hand)
	body.global_position = run.prop_for_serial(plain).global_position + Vector3.BACK
	run._open_chest(plain, body)
	var props_before: int = run._props.size()
	var unavailable: Dictionary = run.choose_draft(1, plain, stale_hand.size() - 1, str(stale_hand.back()))
	check(not bool(unavailable.ok) and hand.engine.stacks_of("fleet_roll") == 0,
		"even a stale pending draft card is refused; the valid choice remains")
	check(not (unavailable.get("offers", []) as Array).has("fleet_roll") and run._offers_for(plain, 1).has("steady_draw"),
		"the host withdraws only the ineligible plaque")
	var answer: Dictionary = run.choose_draft(1, plain, 0, str(offered[0]))
	check(bool(answer.get("ok", false)),
		"a card chest takes the choice (%s)" % str(answer.get("message", "")))
	check(_kept_cards() == 0 and run._props.size() == props_before - 1,
		"and a chest with no Faulty Chests behind it leaves nothing (%d props)" % run._props.size())
	# One stack, and the card walked past waits on the ground.
	hand.engine.add_mod("faulty_chests", 1)
	hand.apply_stats()
	var kept := _stand_test_chest(1, offered)
	body.global_position = run.prop_for_serial(kept).global_position + Vector3.BACK
	run._open_chest(kept, body)
	var picked: Dictionary = run.choose_draft(1, kept, 0, str(offered[0]))
	check(bool(picked.get("ok", false)),
		"the chest takes the choice (%s)" % str(picked.get("message", "")))
	var cards := _kept_cards()
	check(cards == 1, "one Faulty Chests stack keeps one card (%d)" % cards)
	var left := ""
	for prop in run._props:
		if not is_instance_valid(prop) or Props.prop_kind(prop) != "chest":
			continue
		var payload := Props.payload_of(prop)
		if str(payload.get("label", "")) != "AN UNCHOSEN CARD":
			continue
		check(int(payload.get("owner", 0)) == 1, "the kept card is the chooser's own")
		var row: Variant = (payload.get("offers", {}) as Dictionary).get(1, [])
		check(row is Array and (row as Array).size() == 1,
			"and it carries the one card it kept")
		if row is Array and (row as Array).size() == 1:
			left = str((row as Array)[0])
	check(not left.is_empty() and left != str(offered[0]),
		"the card kept is one the body did not take (%s)" % left)
	# Clean up: the shelf's own numbers belong to other checks.
	for id in offered + ["faulty_chests"]:
		hand.engine.stacks.erase(id)
	hand.engine._dirty = true
	hand.apply_stats()
	for prop in run._props.duplicate():
		if not is_instance_valid(prop) or Props.prop_kind(prop) != "chest":
			continue
		if str(Props.payload_of(prop).get("label", "")) != "AN UNCHOSEN CARD":
			continue
		run._props.erase(prop)
		run._props_by_serial.erase(int(prop.get_meta("serial")))
		prop.queue_free()


## A box standing on the level with a hand of cards for one soul.
func _stand_test_chest(peer: int, offers: Array[String]) -> int:
	var payload := {
		"payout": Mods.PAYOUT_CARDS, "style": "mini", "level": run.level,
		"owner": peer, "owner_name": run._peer_name(peer),
		"owner_colour": run._peer_colour(peer), "label": "A TESTED CHEST",
		"offers": {peer: offers},
	}
	var chest = run._spawn_prop("chest", run.stage.reward_point(0, 4, 3.2), payload)
	if chest == null:
		return 0
	var serial := int(chest.get_meta("serial"))
	run.draft_offers[serial] = payload["offers"]
	return serial


## How many cards are lying on the island because a chest was left half-taken.
func _kept_cards() -> int:
	var count := 0
	for prop in run._props:
		if not is_instance_valid(prop) or Props.prop_kind(prop) != "chest":
			continue
		if str(Props.payload_of(prop).get("label", "")) == "AN UNCHOSEN CARD":
			count += 1
	return count


## The draft is the run's, not the island's. Level eleven is a new depth block -
## new ground, new biome, new wave - and the body that walks onto it still holds
## every stack it fought for, on the same runtime it took them on.
func _check_island_carry() -> void:
	var hand = run.players.get(1)
	check(hand != null and is_instance_valid(hand), "the soul has a runtime")
	if hand == null or not is_instance_valid(hand):
		return
	check(bool(hand.take_mod("steady_draw").get("ok", false)), "a card lands on the body")
	var stacks := int(hand.engine.stacks_of("steady_draw"))
	check(stacks >= 1, "and is booked in its engine (%d)" % stacks)
	run.admin_goto_level(10)
	run.admin_kill_all()
	run.tick(0.05)
	for serial in run._owed_chests.keys():
		_claim_test_chest(run.prop_for_serial(serial), 1)
	var carried_health: float = body.max_health * 0.5
	var stamina_cap: float = body.max_stamina + 20.0
	body.health = carried_health
	body.max_stamina = stamina_cap
	body.stamina = 0.0
	body._exhausted = true
	run.advance_level("caves")
	check(body.health == carried_health, "the gate carries current health without healing")
	check(body.stamina == stamina_cap and not body._exhausted,
		"the gate restores the player's full stamina and clears sprint exhaustion")
	check(run.stage_index == 1 and run.level == 11,
		"level eleven is a new island (island %d, level %d)" % [run.stage_index, run.level])
	var carried = run.players.get(1)
	check(carried == hand, "the body keeps the runtime it took the card on")
	check(carried != null and is_instance_valid(carried)
		and int(carried.engine.stacks_of("steady_draw")) == stacks,
		"and the stack crosses the gate with it (%s)" % str(carried.engine.stacks if carried != null else {}))


## The island's edge is a warning, not a wall. A body that stands out past the
## fight ring is told to come back; one that does not is put in the middle of the
## map and pays a share of whatever life it had left. Both halves of it are the
## report the fix was made for, so both halves are checked.
func _check_bounds() -> void:
	var stage = run.stage
	check(is_instance_valid(stage) and stage.play_radius() > 0.0,
		"the island names the ring it is fought in")
	if not is_instance_valid(stage):
		return
	# A quiet island: a live wave would put the body on the dirt mid-check, and a
	# downed body has no bounds clock to run out. A standing drain or bleed would
	# move the pool under the arithmetic, so those are cleared too.
	run.queue_clear()
	run._free_mobs()
	run.wave_active = false
	run.elements.clear()
	run._zones.clear()
	if not bool(body.alive):
		body.revive()
	await physics_frame
	var centre: Vector3 = stage.global_position
	var outside: Vector3 = centre + Vector3(0.0, 0.2, stage.play_radius() + 3.0)
	# Out, and warned.
	var health_before: float = body.health
	body.global_position = outside
	for frame in 30:
		await physics_frame
	check(run._outside.size() == 1, "standing outside the ring starts a clock for that body")
	check(game.hud._status_label.text.begins_with("RETURN TO THE FIGHT"),
		"and the run says so before it costs anything: %s" % game.hud._status_label.text)
	# Back in, and forgiven.
	body.global_position = stage.middle()
	for frame in 20:
		await physics_frame
	check(run._outside.is_empty(), "walking back in clears the clock")
	check(body.health >= health_before - 1.0, "and costs nothing at all")
	# Out, and staying out: the run is left to act, so the body is not touched
	# again until it has been moved.
	body.global_position = outside
	var frames := 0
	var health_outside: float = body.health
	while frames < 460 and body.global_position.distance_to(stage.middle()) > 1.0:
		await physics_frame
		frames += 1
		if body.global_position.distance_to(stage.middle()) > 1.0:
			health_outside = body.health
	check(run._outside.is_empty() and body.global_position.distance_to(stage.middle()) < 1.0,
		"a body that will not come back is put in the middle of the island (%d frames)" % frames)
	var paid := health_outside * float(DirectorScript.BOUNDS_COST)
	check(absf(health_outside - body.health - paid) <= 0.6,
		"having paid %.0f%% of the life it had left (%.1f of %.1f)"
		% [float(DirectorScript.BOUNDS_COST) * 100.0, health_outside - body.health, health_outside])
	for frame in 10:
		await physics_frame
	# The Speed chest is the body's own feet: a card on the run has to reach the
	# three movement state machines, or the shelf is a plate of numbers that do
	# nothing. Each card here is one key, so one check a machine.
	var speed_hand = run.players.get(1)
	# The preceding market, gear and 2X chests roll real rewards, including
	# movement bonuses. Exercise the empty-engine case without losing that run.
	var earned_engine = speed_hand.engine
	speed_hand.engine = ProcEngineScript.new(run.run_seed, 1)
	body._tune_movement()
	check(absf(float(body.dodge.travel) - DodgeStep.TRAVEL) < 0.001
		and absf(float(body.roll.speed) - DodgeRoll.SPEED) < 0.001
		and absf(float(body.slide.duration) - RunningSlide.DURATION) < 0.001,
		"a run body walks, rolls and slides on its own constants before a card")
	check(bool(speed_hand.take_mod("lightfoot").get("ok", false))
		and bool(speed_hand.take_mod("long_roll").get("ok", false))
		and bool(speed_hand.take_mod("low_slide").get("ok", false)),
		"the Speed shelf deals a step, a roll and a slide card")
	body._tune_movement()
	check(absf(float(body.dodge.travel) - (DodgeStep.TRAVEL + 0.15)) < 0.001,
		"Lightfoot carries the side step %.2f m" % float(body.dodge.travel))
	check(absf(float(body.roll.speed) - (DodgeRoll.TRAVEL + 0.5) / DodgeRoll.DURATION) < 0.001,
		"Long Roll pays its metre on the roll's own clock (%.2f m/s)" % float(body.roll.speed))
	check(absf(float(body.slide.duration) - RunningSlide.DURATION * 1.07) < 0.001,
		"Low Slide runs the slide longer (%.2f s)" % float(body.slide.duration))
	speed_hand.engine = earned_engine
	speed_hand.apply_stats()
	body._tune_movement()


func _check_close() -> void:
	var town_point: Vector3 = game.town.global_position
	var runs_before: int = int(meta.runs)
	var keys_before := int(meta.keys)
	var gold_before := int(run.gold())
	var kills_before := int(meta.lifetime_kills)
	var kills := int(run.total_kills)
	var player_id := int(game.controller.player_of(body))
	var practice := str(game.warband.practice_weapon_of(player_id))
	var hud: RogueliteHud = game.roguelite_hud
	# A cold receipt used to build and theme an entire control tree in the
	# last hit. It should already exist, but not own Escape or the pointer.
	var page: Control = hud._root.find_child("RunRecap", false, false) as Control
	check(is_instance_valid(page) and not page.visible and not hud.close_top(),
		"the receipt is ready before the wipe, without taking input")
	for runner in run.players.values():
		runner.body.enter_downed(1)
	check(body.downed, "the seated fighter really fell")
	run._tick_down_check(0.0)
	check(body.roguelite == null, "a wipe removes the run's proc levels and modifiers")
	check(body.alive and not body.downed and body.health > 0 and game.controller.active_body() == body,
		"return revives the real body without changing its seat or waiting a frame")
	check(game.warband.is_in_town(player_id) and game.warband.pack_of(player_id).counts().is_empty(),
		"returning to town discards the entire field pack")
	check(body.rig.held_main_id == practice and body.rig.held_off_id.is_empty(), "only the selected training weapon returns")
	var town_kit: Dictionary = game.warband.roster.equipped_of(player_id)
	for slot in ArmorData.SLOTS:
		check(int(body.rig.armor_piece(slot)) == int(State.ITEMS.get(town_kit.get(slot, ""), {}).get("set", ArmorData.NONE)),
			"the town rig has no field armor in " + slot)
	check(is_instance_valid(page) and page.is_visible_in_tree() and not hud.open_panels(),
		"the same receipt is visible and non-modal on return")
	check(int(meta.keys) == keys_before and int(run.gold()) == gold_before
		and int(meta.lifetime_kills) == kills_before + kills, "the receipt records kills without repaying keys or gold")
	check(not run.is_running(), "the run closes")
	check(run.stage == null, "the island is gone")
	# The chest's kit went with the run: the page is the wardrobe's again.
	check(hud.close_top() and not hud.close_top(), "Escape dismisses only the local receipt, once")
	game.paperdoll.open(player_id)
	check(str(game.paperdoll.slot_rows.get("chest", {}).get("item_id", ""))
		== str(game.warband.roster.equipped_of(player_id).get("chest", "")),
		"the character page drops the run's kit when the run closes")
	game.paperdoll.close()
	check(int(meta.runs) == runs_before + 1, "the ledger books the run")
	check(int(meta.best_level) >= 11, "the deepest level is on the books (%d)" % int(meta.best_level))
	check(body.global_position.distance_to(town_point) < 60.0, "the body is back in the square")
	check(body.bounds < 2000.0, "and the world's bound is restored")
	check(game.roguelite_hud.open_panels() == false, "no plate is left open")
	check(AbilityRules.primary_family(body.rig) == AbilityRules.TYPE_BOW, "the restored crossbow uses its own starter")
	# The net surface a run needs, present even offline.
	var session_script = load("res://scripts/warband/warband_session.gd")
	check(session_script != null, "the session script still loads")
	var session = session_script.new()
	for method in ["send_roguelite_event", "send_roguelite_request", "receive_roguelite",
			"roguelite_request"]:
		check(session.has_method(method), "the session carries %s" % method)
	session.free()
	run.apply_event({"t": "gold", "total": 321})
	check(run.gold_mirror == 321, "the purse follows the host's total, not a delta")


func _finish() -> void:
	_remove(TEST_STATE)
	_remove(TEST_WARBAND)
	_remove(TEST_META)
	print("ROGUELITE_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)
