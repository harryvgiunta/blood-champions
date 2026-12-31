extends SceneTree
## Three rolled floor-ten encounters. The lethal path is the world's bow-release
## wiring -> moving Arrow -> target hurtbox -> casualty signal, not a call to
## take_damage, a health edit, a forced wave clear or an empty battlefield.
const Director = preload("res://scripts/roguelite/run_director.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const WORLD := "res://scenes/warband_world.tscn"
const SAVE := "user://boss_outcome_%s.json"
const GUEST := 1234567890
var world
var run: Director
var meta
var failures := 0

func _initialize() -> void:
	call_deferred("execute")

func expect(ok: bool, line: String) -> void:
	if not ok:
		failures += 1
		push_error("BOSS_OUTCOME: " + line)

func gates() -> int:
	var count := 0
	for prop in run._props:
		if Props.prop_kind(prop) == "portal" \
				and not bool(Props.payload_of(prop).get("market", false)):
			count += 1
	return count

# Advance only the normal draw/re-nock clocks between range shots. The bow's
# own release supplies its muzzle, velocity and damage; physics flies the shot.
func bow_phase(shooter, phase_name: String) -> bool:
	for _i in 180:
		if shooter.rig.phase == phase_name: return true
		shooter.rig.advance_animation(1.0 / 60.0)
		shooter.combat.advance(1.0 / 60.0)
	return false

func fight(biome: String, peer: int) -> void:
	# Stand on the actual Act 1 boss encounter (Floor 5), without playing four unrelated floors.
	run._enter_level(Director.BOSS_EVERY, 0, biome, {}, null)
	await physics_frame
	await physics_frame
	run.tick(6.0) # the pit queues its duellist; all three gates have a live brood
	var boss
	for mob in run.live_mobs():
		if run._mob_specs[mob.get_instance_id()].get("boss", false):
			boss = mob
			break
	expect(is_instance_valid(boss) and run.wave_active and run.boss_level, biome + ": faction boss took the field")
	if not is_instance_valid(boss): return
	expect(run._brood_pending() > 0 or run._live_mobs() > 1, biome + ": the objective is not an empty field")
	var shooter = run.players[peer].body
	run.admin_give_weapon(peer, "bow_short")
	var player = run.players[peer]
	var worn: Dictionary = world.warband.roster.equipped_of(player.player_id)
	var equipped: bool = worn.main == "bow_short" and player.weapon_id == "bow_short" and shooter.rig.weapon == "bow"
	expect(equipped, biome + ": the shortbow is the shooter's equipped weapon")
	if not equipped: return
	shooter.ability.roll_sample = func(): return 1.0  # Measure ordinary shafts, not replacement attacks.
	if peer == GUEST:
		var host = run.players[1].body
		host.enter_downed()
		expect(host.alive and host.downed and not boss._target_alive(host), "the clone drops a downed quarry while the guest fights")
	var kills := run.total_kills
	var keys := run.keys_earned
	var bank := int(meta.keys)
	var own_kills := int(run.players[peer].kills)
	var observed_wound := false
	var pool := float(boss.health)
	var gold_before := run.gold()
	var bounty := Director.CloneScript.GOLD if biome == "arena" else int(boss.profile.gold)
	# Isolate the killer and its income: the escort is still alive, has its
	# normal colliders and is still owed/registered when the boss falls.
	for _beat in 450:
		if not boss.alive: break
		# Keep the stationary test shooter standing while verifying ordinary arrows
		# wound and kill the boosted Floor-10 boss end-to-end.
		shooter.health = shooter.max_health
		shooter.stamina = shooter.max_stamina
		for mob in run.live_mobs():
			if mob != boss: mob.set_physics_process(false)
		var aim: Vector3 = boss.get_aim_position()
		# Pick a clear, short firing lane using the same terrain/body mask as
		# the real shaft. This works in a room corner as well as on the wood.
		for side in 12:
			var from := aim + Vector3.BACK.rotated(Vector3.UP, TAU * side / 12.0) * 3.5
			var ray := PhysicsRayQueryParameters3D.create(from, aim, 1 | 2)
			var hit := boss.get_world_3d().direct_space_state.intersect_ray(ray) as Dictionary
			if hit.get("collider") != boss: continue
			shooter.global_position = from - Vector3.UP * 1.3
			shooter.combat.set_aim(hit.position)
			shooter.combat.set_camera_ray(from, from.direction_to(aim))
			if bow_phase(shooter, "READY") and shooter.combat.begin_draw() and bow_phase(shooter, "HOLDING"):
				shooter.combat.release_draw()
			break
		await physics_frame
		await physics_frame
		await physics_frame
		if not is_instance_valid(boss) or not run.run_active:
			expect(false, biome + ": encounter ended before the killing shot")
			return
		if boss.alive and float(boss.health) < pool: observed_wound = true
	expect(observed_wound and not boss.alive and boss.health == 0 and boss.last_hitter == shooter.slot,
		biome + ": ordinary paid hits wound and then kill the boss")
	if boss.alive: return
	await physics_frame
	await physics_frame
	expect(run.run_active and run.level_cleared and not run.wave_active and run.corpses.has(boss), biome + ": clear, not wipe")
	expect(run._queue.is_empty() and run._brood_pending() == 0 and run.live_mobs().is_empty() and run._mob_events.is_empty(),
		biome + ": no stranded escort, births, or late-join constructors")
	expect(run.total_kills == kills + 1 and int(run.players[peer].kills) == own_kills + 1, biome + ": the kill belongs only to the shooter")
	expect(run.keys_earned == keys and int(meta.keys) == bank, biome + ": killing the boss does not bank the keys")
	var expected_boss_gold := ceili(2.2 * bounty)
	var expected_clear_gold := 6 + 2 * run.level + 4 * run.stage_index
	if biome == "arena":
		expected_boss_gold = roundi(float(expected_boss_gold) * Director.BLOOD_ARENA_KILL_GOLD_MULT)
		expected_clear_gold = roundi(float(expected_clear_gold) * Director.BLOOD_ARENA_CLEAR_GOLD_MULT)
	expect(run.gold() == gold_before + expected_boss_gold + expected_clear_gold, biome + ": only boss casualty and floor gold; no escort income")
	world.roguelite_hud._refresh_level()
	expect("Boss defeated" in world.roguelite_hud._trial_label.text, biome + ": durable visible outcome")
	var debts := run._owed_chests.duplicate()
	var gold := run.gold()
	run.tick(20.0)
	expect(run.gold() == gold and run.keys_earned == keys and int(meta.keys) == bank and debts == run._owed_chests,
		biome + ": waiting neither pays the bounty nor deals another chest")
	expect(not debts.values().has(0) and debts.size() == run.player_peers().size() and gates() == 0,
		biome + ": one unified personal chest per player stands with no legacy shared Key chest")
	run.advance_level("caves")
	expect(run.level == Director.BOSS_EVERY, biome + ": travel refused while no chest has been touched")
	var claim_order := debts.keys()
	if peer == GUEST:
		expect(run.players[1].body.downed, "defeat did not bypass the first-lid revive")
		# Check downed host cannot open their own hoard before the living guest opens theirs.
		var host_serial: Variant = debts.find_key(1)
		if host_serial != null:
			var host_box := run.prop_for_serial(host_serial)
			var host = run.players[1].body
			host.global_position = host_box.global_position + Vector3.RIGHT
			run._open_chest(host_serial, host)
			expect(run._owed_chests.has(host_serial), "a downed host cannot open their own boss hoard")
		# Order a living guest's chest first so opening revives the downed host.
		var guest_serial: Variant = debts.find_key(GUEST)
		if guest_serial != null:
			claim_order.erase(guest_serial)
			claim_order.push_front(guest_serial)
	var hoards: Array[int] = []
	for serial: int in claim_order:
		var owner := int(debts[serial])
		var box := run.prop_for_serial(serial)
		var payload := Props.payload_of(box)
		var actor = run.players[owner].body
		if peer == GUEST:
			var stranger = run.players[1 if owner == GUEST else GUEST].body
			stranger.global_position = box.global_position + Vector3.RIGHT
			run._open_chest(serial, stranger)
			expect(run._owed_chests.has(serial), "another seat cannot spend the boss hoard")
		var slides: Array = payload.get("slides", [])
		for sl in slides:
			if str((sl as Dictionary).get("payout", "")) == Director.Mods.PAYOUT_GEAR:
				hoards.append(owner)
				break
		if slides.is_empty() and payload.payout == Director.Mods.PAYOUT_GEAR:
			hoards.append(owner)
		actor.global_position = box.global_position + Vector3.BACK
		run._open_chest(serial, actor)
		var guard := 0
		while run._owed_chests.has(serial) and guard < 6:
			guard += 1
			var cur_box := run.prop_for_serial(serial)
			if cur_box == null:
				break
			var cur_payload := Props.payload_of(cur_box)
			var kind_offer := str(cur_payload.get("offer_kind", ""))
			if kind_offer in ["gear", "skill"]:
				var offers: Array = run._offers_for(serial, owner)
				if offers.is_empty():
					break
				run.choose_draft(owner, serial, 0, str(offers[0]))
			else:
				break
		expect(not run._owed_chests.has(serial), "one eligible opener settles this reward")
		if peer == GUEST: expect(not run.players[1].body.downed, "the first real claim revives the host")
	hoards.sort()
	expect(hoards == run.player_peers(), biome + ": each player gets exactly one personal Warden's Hoard")
	expect(gates() == 2, biome + ": two branching unvisited biome portals stand after Act 1 boss")
	var offered_biomes: Array[String] = []
	for prop in run._props:
		if Props.prop_kind(prop) == "portal" and not bool(Props.payload_of(prop).get("market", false)):
			offered_biomes.append(str(Props.payload_of(prop).get("biome", "")))
	expect(offered_biomes.size() == 2 and offered_biomes[0] != offered_biomes[1], biome + ": branching portals offer two distinct unvisited biomes")
	var forbidden := "wilderness" if "wilderness" not in offered_biomes else "arena"
	run.advance_level(forbidden)
	expect(run.level == Director.BOSS_EVERY, "arbitrary unoffered biome travel is refused")
	var next_biome: String = offered_biomes[0]
	run.advance_level(next_biome)
	expect(run.level == Director.BOSS_EVERY + 1 and run.stage_index == 1 and run.biome_id == next_biome and not run.boss_level, biome + ": chosen branching biome is playable")

# A guest writes its own bank only for a new, live-field receipt. The host
# has already exercised the economic producer with real arrow casualties.
func guest_receipts() -> void:
	var guest := Director.new()
	root.add_child(guest)
	guest._client = true
	guest.run_active = true
	guest.run_seed = 781
	guest._floor_serial = 10
	var award := {"t": "keys", "seed": 781, "field": 10, "earned": 3, "amount": 3, "reason": "a legendary key chest"}
	var bank := int(meta.keys)
	guest.apply_event(award)
	guest.apply_event(award)
	expect(int(meta.keys) == bank + 3 and guest.keys_earned == 3, "guest banks a replayed bounty once")
	award.earned = 6
	guest._floor_serial += 1
	guest.apply_event(award)
	guest.run_active = false
	award.field = guest._floor_serial
	guest.apply_event(award)
	expect(int(meta.keys) == bank + 3, "stale field and torn-down guests cannot bank a bounty")
	guest.queue_free()

func execute() -> void:
	var state = root.get_node("PlayerState")
	var band = root.get_node("Warband")
	meta = root.get_node("Roguelite")
	state.save_path = SAVE % "state"
	state.reset(false)
	band.save_path = SAVE % "band"
	band.reset_state()
	meta.save_path = SAVE % "meta"
	meta.reset(false)
	var flow = root.get_node("GameFlow")
	flow.active = false
	flow.world_start = "town"
	world = load(WORLD).instantiate()
	root.add_child(world)
	current_scene = world
	for _frame in 1800:
		if world.controller != null and not world.bodies.is_empty(): break
		await physics_frame
	run = world.roguelite
	seed(48011)
	expect(is_instance_valid(run) and run.start_run().ok, "the real world starts a run")
	if is_instance_valid(run) and run.run_active:
		await fight("wilderness", 1)
		run.admin_goto_town()
		seed(48012)
		run.start_run()
		await fight("caves", 1)
		run.admin_goto_town()
		seed(48013)
		run.start_run()
		var player_id := int(band.enlist_player("Rowan", [world.controller.player_for_peer(1)]))
		world.spawn_peer(GUEST, player_id)
		run.peer_field_ready(GUEST)
		expect(run.players.has(GUEST) and run.run_of_player(player_id) == run.players[GUEST],
			"a player joining mid-run owns the guest shooter's runtime")
		if run.players.has(GUEST): await fight("arena", GUEST)
		if run.run_active:
			run.admin_goto_level(20)
			var bank := int(meta.keys)
			for player in run.players.values(): player.body.enter_downed()
			run.tick(0.02)
			expect(not run.run_active and not run.level_cleared and run._owed_chests.is_empty()
				and int(meta.keys) == bank, "a boss-floor party wipe leaves no bounty or hoards")
			var returned = world.controller.body_for_peer(GUEST)
			var ground: Vector3 = world._grounded_post(returned.global_position)
			expect(absf(returned.global_position.y - ground.y) < 1.0 and returned.roguelite == null,
				"the late joiner returns to campaign ground without a run runtime after the wipe")
			expect(band.is_in_town(player_id) and band.pack_of(player_id).counts().is_empty()
				and returned.rig.held_main_id == band.practice_weapon_of(player_id), "late guest wipe restores only town training gear")
	guest_receipts()
	world.queue_free()
	await process_frame
	for kind in ["meta", "state", "band"]:
		var path := SAVE % kind
		if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("BOSS_OUTCOME_REGRESSION failures=", failures)
	quit(1 if failures else 0)
