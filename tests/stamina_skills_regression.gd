extends SceneTree
## Real reward, inventory and credited-kill consumers of the stamina upgrades.
## Optional real-display proof: -- --capture-dir=.runtime/stamina-skills
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const Player = preload("res://scripts/roguelite/run_player.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const State = preload("res://scripts/player_state.gd")
const Stamina = preload("res://scripts/stamina.gd")
const Card = preload("res://scripts/warband/skill_card.gd")
const Director = preload("res://scripts/roguelite/run_director.gd")
const BloodSpawn = preload("res://scripts/roguelite/blood_spawn.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const IDS := ["stamina_on_kill", "efficient_attacks", "efficient_abilities"]

var checks := 0
var failures := 0
var capture_dir := ""

func _initialize() -> void:
	call_deferred("execute")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("STAMINA_SKILLS_FAIL " + message)

func new_run(weapon: String, peer: int = 1) -> Player:
	var actor := Body.new()
	actor.authoritative = true
	actor.slot = peer + 7
	root.add_child(actor)
	actor.set_physics_process(false)
	actor.rig.set_physics_process(false)
	actor.rig.apply_loadout(State.build_loadout(weapon, "", {}))
	var player := Player.new()
	actor.add_child(player)
	player.bind(actor, null, peer, -1, weapon)
	player.set_physics_process(false)
	return player

func free_run(player: Player) -> void:
	var actor = player.body
	player.unbind()
	actor.free()

func execute() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="):
			capture_dir = arg.trim_prefix("--capture-dir=")
			if not capture_dir.is_empty() and capture_dir.is_relative_path():
				capture_dir = "res://".path_join(capture_dir)
			capture_dir = ProjectSettings.globalize_path(capture_dir)
			if DisplayServer.get_name() == "headless" or capture_dir.is_empty() \
					or DirAccess.make_dir_recursive_absolute(capture_dir) != OK:
				push_error("--capture-dir requires a real display and writable directory")
				quit(2)
				return
	if not capture_dir.is_empty():
		root.size = Vector2i(920, 580)
		root.get_node("PerfOverlay").set_open(false)
	var player := new_run("sword_short")
	check_rewards_and_stacks(player)
	check_inventory(player)
	check_kills(player)
	if not capture_dir.is_empty():
		await capture_cards(player)
	free_run(player)
	print("STAMINA_SKILLS_REGRESSION checks=", checks, " failures=", failures)
	quit(int(failures != 0))

func check_rewards_and_stacks(player: Player) -> void:
	for weapon in ["sword_short", "dagger_iron", "sword_great", "bow_short", "bow_long", "xbow_auto", "staff_fire", ""]:
		player.body.rig.apply_loadout(State.build_loadout(weapon, "", {}))
		player.set_weapon(weapon)
		player.engine.replace_stacks({})
		player.apply_stats()
		var offers := player.chest_draft(Mods.CHEST_STAMINA, Mods.RARITY_COMMON)
		for id in IDS:
			check(offers.has(id), "%s can receive %s from a Stamina chest" % [weapon, id])
		check(player.take_mod("efficient_attacks").ok, "the attack reduction is acquired")
		check(is_equal_approx(Stamina.cost(player.body, 25.0), 22.5)
			and is_equal_approx(Stamina.cost(player.body, 25.0, true), 25.0),
			"attack savings preserve fractional costs without discounting spells: " + weapon)
		for rank in range(1, 11):
			if rank <= 5:
				if rank > 1: check(player.take_mod("efficient_attacks").ok, "attack savings stack")
				check(player.take_mod("efficient_abilities").ok, "ability savings stack")
			check(player.take_mod("stamina_on_kill").ok, "kill stamina stacks through rank ten")
			var savings_rank := mini(rank, 5)
			check(is_equal_approx(player.engine.stat("stamina_on_kill"), 2.0 * rank)
				and is_equal_approx(Stamina.cost(player.body, 25.0), 25.0 * (1.0 - savings_rank * 0.1))
				and is_equal_approx(Stamina.cost(player.body, 25.0, true), 25.0 * (1.0 - savings_rank * 0.1)),
				"rank %d gives two stamina per stack without changing the reduction caps for %s" % [rank, weapon])
			if rank == 5:
				check(player.chest_draft(Mods.CHEST_STAMINA, Mods.RARITY_COMMON) == ["stamina_on_kill"],
					"kill stamina remains available after both cost reductions reach their caps")
		for id in IDS:
			check(not player.take_mod(id).ok, "another stack cannot exceed its stamina upgrade cap: " + id)
		check(player.chest_draft(Mods.CHEST_STAMINA, Mods.RARITY_COMMON).is_empty(),
			"a maxed Stamina chest cannot substitute unrelated cards")
	player.body.rig.apply_loadout(State.build_loadout("staff_fire", "", {}))
	player.set_weapon("staff_fire")
	player.apply_stats()
	var excluded: Array[String] = []
	for row in Mods.live_rows():
		if not IDS.has(row.id): excluded.append(str(row.id))
	var shop := Mods.roll_shelf(player.engine.rng, Mods.SOURCE_STALL, 1, 3, 0, excluded, player.carrier_tags())
	for id in IDS:
		check(shop.has(id), "ordinary first-island shops can sell " + id)

func check_inventory(player: Player) -> void:
	player.engine.replace_stacks({"stamina_on_kill": 2, "efficient_attacks": 3, "efficient_abilities": 4})
	player.apply_stats()
	var expected := {
		"stamina_on_kill": "Stamina per kill: " + String.num(4.0, 2),
		"efficient_attacks": "Attack stamina cost reduction: " + String.num(30.0, 2) + "%",
		"efficient_abilities": "Ability stamina cost reduction: " + String.num(40.0, 2) + "%",
	}
	var carried := {}
	for entry in Card.carried(player.body):
		carried[entry.id] = entry
	for id in IDS:
		check(carried.has(id), "the inventory contains the owned stamina card: " + id)
		if not carried.has(id): continue
		var entry: Dictionary = carried[id]
		check(entry.active and entry.group == Mods.INVENTORY_UPGRADE and entry.brief == expected[id],
			"the carried card shows its accumulated flat or percent effect: " + id)
	for id in ["fireball", "ember_edge"]:
		var entry := Card.ability_entry(id, 1, true, true)
		check(entry.stats.contains("Base stamina cost: " + String.num(float(Rules.by_id(id).stamina_cost), 2)),
			"the ability card exposes its authored stamina price: " + id)
		if id == "fireball":
			check(entry.stats.contains("guaranteed when affordable"), "manual spell text retains its affordability condition")
	var snapshot: Dictionary = player.inventory_snapshot()
	var restored := new_run("staff_fire", 2)
	restored.restore_inventory(snapshot)
	restored.restore_inventory(snapshot)
	check(restored.inventory_snapshot() == snapshot and is_equal_approx(Stamina.cost(restored.body, 25.0), 17.5)
		and is_equal_approx(Stamina.cost(restored.body, 25.0, true), 15.0)
		and is_equal_approx(restored.engine.stat("stamina_on_kill"), 4.0),
		"absolute inventory restoration preserves stacks and effects without duplicating them")
	check(restored.drop_upgrade("mod", "efficient_attacks") and is_equal_approx(Stamina.cost(restored.body, 25.0), 20.0),
		"dropping one reduction copy restores exactly ten percent of base attack cost")
	var actor = restored.body
	restored.unbind()
	check(is_equal_approx(Stamina.cost(actor, 25.0), 25.0)
		and is_equal_approx(Stamina.cost(actor, 25.0, true), 25.0), "ending a run removes both cost reductions")
	restored.bind(actor, null, 2, -1, "staff_fire")
	check(is_zero_approx(restored.engine.stat("stamina_on_kill"))
		and is_equal_approx(Stamina.cost(actor, 25.0), 25.0)
		and is_equal_approx(Stamina.cost(actor, 25.0, true), 25.0), "a new run inherits no stamina upgrades")
	free_run(restored)

func target(world: Node3D, director: Director) -> BloodSpawn:
	var enemy := BloodSpawn.new()
	enemy.configure({"form": 0}, 10.0, 1.0, 1.0)
	world.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.health = 10.0
	director._mob_specs[enemy.get_instance_id()] = {"kind": "blood_spawn"}
	return enemy

func check_kills(player: Player) -> void:
	var world := Node3D.new()
	root.add_child(world)
	var director := Director.new()
	director.world = world
	director.stage = world
	director.run_active = true
	player.director = director
	director.players[player.peer_id] = player
	var other := new_run("bow_long", 2)
	other.director = director
	director.players[other.peer_id] = other
	check(other.take_mod("stamina_on_kill").ok, "another player owns their own kill refund")
	player.body.stamina = 10.0
	other.body.stamina = 10.0
	var enemy := target(world, director)
	player.proc_hit(enemy, true, 10.0)
	check(player.body.stamina == 10.0 and player.kills == 0, "a living enemy cannot pay a kill refund")
	enemy.take_damage(10.0, player.body.slot)
	other.proc_hit(enemy, true, 10.0)
	check(other.body.stamina == 10.0 and other.kills == 0 and not enemy.has_meta(&"run_kill_booked"),
		"a foreign receipt cannot claim stamina or steal the credited killer's payout")
	player.hit_hook().call(enemy, enemy.global_position, 10.0, false, 1.0)
	check(player.body.stamina == 14.0 and player.kills == 1, "a credited projectile kill refunds four stamina at two stacks")
	player.proc_hit(enemy, true, 10.0)
	other.proc_hit(enemy, true, 10.0)
	check(player.body.stamina == 14.0 and other.body.stamina == 10.0 and player.kills == 1,
		"duplicate projectile/proc receipts and other players cannot pay for one corpse twice")
	var secondary := target(world, director)
	secondary.take_damage(10.0, player.body.slot)
	player.body.max_stamina = 17.0
	player.proc_hit(secondary, true, 10.0)
	check(player.body.stamina == 17.0 and player.kills == 2, "a secondary kill pays but clamps to the body's actual maximum")
	player.body.max_stamina = Stamina.MAX
	for state in ["downed", "dead"]:
		var fallen := target(world, director)
		fallen.take_damage(10.0, player.body.slot)
		player.body.stamina = 10.0
		player.body.downed = state == "downed"
		player.body.alive = state != "dead"
		player.proc_hit(fallen, true, 10.0)
		check(player.body.stamina == 10.0 and fallen.has_meta(&"run_kill_booked"),
			"a delayed kill is booked without restoring stamina while " + state)
		player.body.downed = false
		player.body.alive = true
		player.proc_hit(fallen, true, 10.0)
		check(player.body.stamina == 10.0, "reviving cannot collect a previously booked kill refund")
	var replica_receipt := target(world, director)
	replica_receipt.take_damage(10.0, player.body.slot)
	director._client = true
	player.proc_hit(replica_receipt, true, 10.0)
	director._client = false
	check(player.body.stamina == 10.0 and not replica_receipt.has_meta(&"run_kill_booked"),
		"a client receipt cannot spend a host-owned stamina payout")
	replica_receipt.set_meta(&"admin_practice", true)
	player.proc_hit(replica_receipt, true, 10.0)
	check(player.body.stamina == 10.0 and not replica_receipt.has_meta(&"run_kill_booked"),
		"practice enemies cannot generate stamina on kill")
	check(player.drop_upgrade("mod", "stamina_on_kill") and player.drop_upgrade("mod", "stamina_on_kill"),
		"both kill refund copies can be dropped")
	var dropped := target(world, director)
	dropped.take_damage(10.0, player.body.slot)
	player.proc_hit(dropped, true, 10.0)
	check(player.body.stamina == 10.0, "dropping the final refund copy stops stamina payouts immediately")
	for rank in range(1, 11):
		check(player.take_mod("stamina_on_kill").ok, "kill refund rank %d is earned" % rank)
		var ranked_target := target(world, director)
		ranked_target.take_damage(10.0, player.body.slot)
		player.body.stamina = 10.0
		player.proc_hit(ranked_target, true, 10.0)
		check(player.body.stamina == 10.0 + 2.0 * rank,
			"rank %d restores exactly %d stamina on a credited kill" % [rank, 2 * rank])
	player.director = null
	free_run(other)
	director.free()
	world.free()

func capture_cards(player: Player) -> void:
	player.engine.replace_stacks({"stamina_on_kill": 2, "efficient_attacks": 3, "efficient_abilities": 5})
	player.apply_stats()
	var cards := HBoxContainer.new()
	cards.position = Vector2(32, 32)
	cards.add_theme_constant_override("separation", 20)
	root.add_child(cards)
	for id in IDS:
		var card := Card.new()
		cards.add_child(card)
		card.compose(Card.mod_entry(id, player.engine.stacks_of(id), player.engine, "staff"))
	for frame in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	check(image != null and not image.is_empty(), "the rendered stamina cards provide a capture")
	if image != null and not image.is_empty():
		var path := capture_dir.path_join("stamina_skill_cards.png")
		check(image.save_png(path) == OK, "the stamina card capture is written")
		print("STAMINA_SKILLS_CAPTURE ", path)
	cards.free()
