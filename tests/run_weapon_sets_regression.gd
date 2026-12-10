extends SceneTree
## Exercise the actual run/rig/projectile paths without editing a player's saves.
const Body = preload("res://scripts/warband/warband_body.gd")
const Director = preload("res://scripts/roguelite/run_director.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const QM = preload("res://scripts/warband/armory_quartermaster.gd")
const FILES := ["user://run_sets_purse.json", "user://run_sets_band.json", "user://run_sets_meta.json"]
var failures := 0
var world
var band
var actor
var director
var run
var merc := -1

func _initialize() -> void:
	call_deferred("execute")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func equip(index: int, main: String, off: String = "") -> void:
	var roster = band.roster
	roster.select_weapon_set(merc, index)
	roster.take_worn(merc, "main", index)
	roster.take_worn(merc, "off", index)
	if not main.is_empty(): check(roster.equip(merc, "main", main).ok, "fit " + main)
	if not off.is_empty(): check(roster.equip(merc, "off", off).ok, "fit " + off)

func execute() -> void:
	var purse = root.get_node("PlayerState")
	band = root.get_node("Warband")
	var meta = root.get_node("Roguelite")
	purse.save_path = FILES[0]
	band.save_path = FILES[1]
	meta.save_path = FILES[2]
	purse.reset(false)
	band.reset_state()
	meta.reset(false)
	var flow = root.get_node("GameFlow")
	flow.active = false
	flow.world_start = "town"
	world = load("res://scenes/warband_world.tscn").instantiate()
	root.add_child(world)
	current_scene = world
	for frame in 2400:
		if world.controller != null and is_instance_valid(world.controller.active_body()): break
		await physics_frame
	actor = world.controller.active_body()
	check(is_instance_valid(actor), "controlled body exists")
	if is_instance_valid(actor):
		director = world.roguelite
		merc = world.controller.merc_of(actor)
		equip(0, "staff_fire")
		equip(1, "xbow_heavy")
		var started: Dictionary = director.start_run()
		check(started.ok, "portal opens with two ranged-family weapons")
		if started.ok:
			run = director.player_for(actor)
			ranged_sets()
			fixed_kit_stops()
			melee_sets()
			guest_sets()
			director._close_run()
	world.free()
	for path in FILES:
		if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("RUN_WEAPON_SETS_REGRESSION failures=", failures)
	quit(int(failures > 0))

func ranged_sets() -> void:
	check(run.weapon_ids == ["staff_fire", "xbow_heavy"] and run.active_set == 1,
		"portal retains both ranged pieces and the roster's raised set")
	check(actor.rig.weapon == "bow" and run.carrier_tags().has("bow"), "raised crossbow has bow cards")
	var before: int = world.projectiles.size()
	director.fire(actor, actor.global_position + Vector3.UP, Vector3.FORWARD, 60.0, 1.0)
	check(world.projectiles.size() == before + 1, "crossbow fires one real bolt")
	var shot = world.projectiles.back()
	check(shot.pierce == 1 and is_equal_approx(shot.proc_coeff, 1.5), "bolt uses set 2 stats, not staff stats")
	director.swap_hands(actor)
	check(run.active_set == 0 and actor.rig.staff_active and run.carrier_tags().has("staff") \
		and not run.carrier_tags().has("bow"), "swap dresses staff and changes eligible card families")
	check(is_equal_approx(run.spell_plan(10.0).proc, 1.15), "staff ability reads set 1 coefficient")
	check(shot.on_hit.get_bound_arguments()[0].id == "xbow_heavy", "flight keeps firing profile after TAB")
	check(band.roster.active_weapon_set(merc) == 1, "run swap does not write campaign selection")

func fixed_kit_stops() -> void:
	var held: Array = run.weapon_ids.duplicate()
	var offhands: Array = run.offhand_ids.duplicate()
	var ledger = root.get_node("Roguelite")
	ledger.award_keys(20)
	var keys: int = ledger.keys
	for stop in [6, 9, 16, 19]:
		check(director.admin_goto_level(stop).ok, "enter trading stop %d" % stop)
		check(not director._props.any(func(prop): return Props.prop_kind(prop) == "rack"),
			"no weapon rack at trading stop %d" % stop)
		actor.teleport_to(director.stage.reward_point(1, 4, 3.2), 0.0)
		check(not QM.use(world.town, actor, "staff_fire").ok \
			and not QM.use(world.town, actor, "sword_arming").ok,
			"neither free nor locked weapons can replace the kit at stop %d" % stop)
		world.town.forge_panel.open("rack")
		check(not world.town.forge_panel.is_open(), "the removed rack cannot open a weapon menu")
		var raised: int = run.active_set
		world._swap_weapon_set()
		check(run.active_set == 1 - raised, "TAB still raises the other carried set")
		world._swap_weapon_set()
		check(run.weapon_ids == held and run.offhand_ids == offhands and ledger.keys == keys,
			"stops preserve both carried sets and spend no unlock keys")

func melee_sets() -> void:
	equip(0, "axe_makeshift", "shield_wood")
	director._show_worn_pair(run, band.roster.active_weapon_set(merc))
	check(run.active_set == 0 and actor.rig.shield_equipped, "the fixture projects the actual fitted set")
	director.swap_hands(actor)
	band.stash.add("dagger_throwing")
	var result: Dictionary = director._wear_hand(run, "melee", "dagger_throwing")
	check(result.ok and run.active_set == 1 and run.weapon_ids == ["axe_makeshift", "dagger_throwing"],
		"admin fits the raised run set even when different from the campaign selection")
	check(not actor.rig.shield_equipped and run.fits_carried_gear(Rules.by_id("shield_bash")),
		"shield skill fits the carried set; the dagger does not wear the stowed shield")
	var origin: Vector3 = actor.global_position + Vector3.UP
	director.throw_weapon(actor, origin, Vector3.FORWARD, 26.0, 1.0, "dagger", 2)
	var knife = world.projectiles.back()
	check(is_equal_approx(knife.proc_coeff, 1.3) and run.throw_charges == [3, 4], "knife spends only its charges")
	var knife_hit: Dictionary = run.melee_swing(Vector3.FORWARD)
	director.swap_hands(actor)
	var axe_hit: Dictionary = run.melee_swing(Vector3.FORWARD)
	check(is_equal_approx(axe_hit.knockback / knife_hit.knockback, 2.0 / 1.1), "same-family cuts use the raised piece's gore")
	director.throw_weapon(actor, origin, Vector3.FORWARD, 26.0, 1.0, "sword", 5)
	check(run.throw_charges == [2, 4] and knife.on_hit.get_bound_arguments()[0].id == "dagger_throwing",
		"axe charges and airborne knife identity are independent")
	director._tick_throw_regen(0.46)
	check(run.throw_charges == [2, 5], "stowed knife recharges on its own cadence")
	run.wear_armor({"slot": "chest", "set": 2, "mods": ["broadhead"]})
	director._show_worn_pair(run, band.roster.active_weapon_set(merc))
	director.refresh_runner_gear(actor)
	check(run.active_set == 0 and run.throw_charges == [2, 5], "unchanged fit and gear refresh don't refill a throw")
	equip(1, "axe_makeshift")
	director._show_worn_pair(run, band.roster.active_weapon_set(merc))
	check(run.active_set == 1 and not actor.rig.shield_equipped and run.throw_charges == [2, 3],
		"two identical axes retain distinct offhands and charge pools after rebind")
	director.swap_hands(actor)
	check(actor.rig.shield_equipped and run.active_set == 0, "identical main id cannot hide a set swap")
	check(actor.rig.armor_piece("chest") == 2, "run armor survives fit, roster refresh, and set swaps")

func guest_sets() -> void:
	var guest := Director.new()
	guest.world = world
	guest._client = true
	var replica := Body.new()
	root.add_child(replica)
	# State may be ahead of possession. Give this replica a different local kit
	# so success cannot come from binding the same copy of the roster by accident.
	guest.apply_event(director._hand_event(run, "hands"))
	equip(0, "", "dagger_throwing")
	equip(1, "")
	check(director.hand_pair_for(merc) == ["dagger_throwing", ""], "off-hand weapon stays in its own set")
	guest._add_runner(replica, 27, merc)
	var mirror = guest.player_for(replica)
	check(mirror.weapon_ids == run.weapon_ids and mirror.active_set == 0 and replica.rig.shield_equipped \
		and mirror.throw_charges == [2, 3], "late seated guest wears the host set with its charges, regardless of peer key")
	equip(1, "", "shield_wood")
	director._show_worn_pair(run, band.roster.active_weapon_set(merc))
	guest.apply_event(director._hand_event(run, "rebind"))
	check(mirror.active_set == 1 and mirror.active_profile().is_empty() and replica.rig.shield_equipped,
		"guest rebind can raise a shield-only set (no weapon id to validate)")
	check(band.ability_book(merc).any(func(row): return row.id == "shield_bash" and row.fits),
		"the skill book offers shield skills for the raised lone shield")
	actor.set_block(true, Vector3.FORWARD)
	check(actor.combat.blocking and actor.rig.is_blocking(), "a shield-only set can actually guard")
	actor.set_block(false, Vector3.FORWARD)
	director.swap_hands(actor)
	guest.apply_event(director._hand_event(run, "hands"))
	check(mirror.active_weapon_id() == "dagger_throwing" and not replica.rig.shield_equipped \
		and mirror.offhand_ids[0].is_empty(), "guest swap promotes an off-hand blade once without borrowing a shield")
	mirror.unbind()
	mirror.free()
	guest.players.clear()
	equip(0, "")  # Roster selects an empty set. The other now has just a shield.
	guest._add_runner(replica, 27, merc)
	mirror = guest.player_for(replica)
	check(mirror.active_set == 1 and replica.rig.shield_equipped, "portal falls back to shield-only set")
	guest.swap_hands(replica)
	check(mirror.active_set == 0 and not replica.rig.shield_equipped and mirror.active_weapon_id().is_empty(),
		"a bare set can be raised without replacing the occupied set")
	check(not replica.combat.start_block(Vector3.FORWARD), "two bare wrists cannot raise a guard")
	mirror.unbind()
	mirror.free()
	replica.free()
	guest.free()
