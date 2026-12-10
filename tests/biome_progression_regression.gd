extends SceneTree
## One real twenty-stage expedition. Enemies die through their damage handlers;
## every human reward is opened and picked before the director can travel.
const Director = preload("res://scripts/roguelite/run_director.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const WORLD := "res://scenes/warband_world.tscn"
const GUEST := 1234567890
const SAVE := "user://biome_progression_%s.json"

class GuestWorld extends Node3D:
	var bodies: Array = []
	var guards: Array = []
	var town = null
	var atmosphere = null
	var warband = null
	var roguelite_hud = null
	var controller = null
	var flow = null

var failures := 0
var world
var run: Director
var guest: Director
var mirror: GuestWorld
var mirror_view: SubViewport
var receipt: Dictionary = {}
var guest_receipt: Dictionary = {}

func _initialize() -> void:
	call_deferred("execute")

func expect(ok: bool, text: String) -> void:
	if not ok:
		failures += 1
		push_error("BIOME_PROGRESSION: " + text)

func gates() -> Array:
	return run._props.filter(func(prop): return Props.prop_kind(prop) == "portal")

func check_boards() -> void:
	var preview := Director.new()
	preview.biome_id = "arena" # A detour must never become the campaign biome.
	var blood := 0
	for sample in 256:
		preview.run_seed = sample * 104729 + 17
		var next := 2 if sample % 2 == 0 else 12
		var destination := "wilderness" if next == 2 else "caves"
		var board := preview._gate_contracts(next)
		expect(board == preview._gate_contracts(next), "route board is seeded and repeatable")
		expect(board.size() == 3, "ordinary combat offers three choices")
		var pits := 0
		for contract in board:
			if contract.biome == "arena":
				pits += 1
			else:
				expect(contract.biome == destination, "combat cannot skip the locked biome")
		expect(pits <= 1, "a board replaces at most one destination with Blood Pit")
		blood += pits
		for fixed in [1, 6, 9, 10, 11, 16, 19, 20]:
			var fixed_board := preview._gate_contracts(fixed)
			expect(fixed_board.size() == 1, "fixed stage and transition have one gate")
			expect(fixed_board[0].biome == ("wilderness" if fixed <= 10 else "caves"),
				"fixed destinations cannot roll Blood Pit or the wrong biome")
			expect(fixed_board[0].trial == "open", "fixed stage has no combat trial surcharge")
	expect(blood >= 98 and blood <= 158, "Blood Pit frequency is approximately half, observed %d/256" % blood)
	expect(preview._gate_contracts(21).is_empty(), "there is no endless route after Cave")
	preview.free()

func check_palette() -> void:
	var stand := Node3D.new()
	root.add_child(stand)
	var seen: Array[Color] = []
	var rewards: Array = Mods.CHEST_SURFACES.duplicate()
	rewards.append_array([Mods.PAYOUT_HOARD, Mods.PAYOUT_ROLL, Mods.PAYOUT_CARDS])
	for reward in rewards:
		var chest := {"surface": reward if reward in Mods.CHEST_SURFACES else "",
			"tier": Mods.RARITY_COMMON,
			"payout": Mods.surface_payout(reward) if reward in Mods.CHEST_SURFACES else reward}
		var promised := {"contract": {"chest": chest}}
		var colour := Props.gate_glow(promised)
		expect(Props.REWARD_COLOURS.has(reward) and not seen.has(colour), "reward has its own readable hue: " + reward)
		seen.append(colour)
		var better := chest.duplicate()
		better.tier = Mods.RARITY_LEGENDARY
		expect(Props.gate_glow(better) == colour, "rarity never changes reward identity: " + reward)
		for biome in ["wilderness", "caves", "arena"]:
			var portal := Props.portal(stand, Vector3.ZERO, biome, biome, promised)
			expect(portal.get_node("Model").glow == colour and portal.get_node("Model").biome == biome,
				"actual portal model combines destination frame and reward hue")
			portal.free()
		var box := Props.chest(stand, Vector3.ZERO, "elite" if reward == Mods.PAYOUT_HOARD else "chest", chest)
		expect(box.get_node("Model").glow == colour, "the promised hue lands on the actual reward chest")
		box.free()
	for pair in [[Mods.PAYOUT_SKILLS, Mods.CHEST_ABILITY], [Mods.PAYOUT_KEYS, Mods.CHEST_KEY], [Mods.PAYOUT_GEAR, Mods.CHEST_GEAR]]:
		expect(Props.gate_glow({"payout": pair[0]}) == Props.gate_glow({"surface": pair[1]}),
			"a payout without a typed surface retains its actual reward identity")
	stand.free()

func mirror_state() -> void:
	var event := run.state()
	event["t"] = "state"
	event["active"] = run.wave_active
	event["keys_earned"] = run.keys_earned
	var before: Node = guest.stage
	var previous_field := guest._floor_serial
	guest.apply_event(event)
	expect(guest.level == run.level and guest.biome_id == run.biome_id and guest.run_biome_id == run.run_biome_id,
		"guest mirrors stage, detour and locked biome independently")
	expect(guest.stage_variation == run.stage_variation, "guest builds the host's exact shape")
	if previous_field != run._floor_serial:
		expect(guest.stage != before, "new field replaces guest geometry even in the same biome")
	var mounted: Node = guest.stage
	guest.apply_event(event)
	expect(guest.stage == mounted, "repeated state does not rebuild the mounted field")
	guest.advance_level("caves")
	expect(guest.level == run.level, "a guest cannot authorize travel")

func clear_encounter() -> void:
	if run.shop_level:
		return
	var floor_number := run.level
	if run.boss_level:
		run._clear_wave()
		run.advance_level()
		run._finish_run(true)
		expect(run.run_active and run.level == floor_number and not run.level_cleared and gates().is_empty(),
			"a living boss refuses clear, travel and victory")
		var boss = null
		for mob in run.live_mobs():
			if run._mob_specs[mob.get_instance_id()].get("boss", false):
				boss = mob
				break
		expect(is_instance_valid(boss), "fixed boss stage fields the real faction boss")
		if not is_instance_valid(boss):
			return
		boss.take_damage(1.0e7, 1)
		run.tick(0.01)
	else:
		# Drive the real encounter clocks; neither queue nor brood is discarded.
		for _beat in 256:
			if run.level_cleared or not run.run_active:
				break
			run.tick(2.0)
			for mob in run.live_mobs():
				if is_instance_valid(mob) and mob.alive:
					mob.take_damage(1.0e7, 1)
			run.tick(0.01)
	expect(run.run_active and run.level_cleared and not run._owed_chests.is_empty(),
		"actual encounter casualties stand the stage's owed rewards")

func claim_rewards() -> void:
	var floor_number := run.level
	var promised: Dictionary = run.active_contract.chest
	var owed := run._owed_chests.keys()
	expect(owed.size() >= 2 and gates().is_empty(), "both human souls must claim before any exit")
	for serial: int in owed:
		var owner := int(run._owed_chests[serial])
		var player = run.players[owner]
		var actor = player.body
		var box := run.prop_for_serial(serial)
		var payload := Props.payload_of(box)
		var payout := str(payload.payout)
		if payload.has("contract"):
			expect(Props.gate_glow(payload) == Props.gate_glow({"contract": {"chest": promised}}),
				"incoming gate hue matches the reward that actually stands")
			expect(str(payload.surface) == str(promised.get("surface", "")) and str(payload.tier) == str(promised.get("tier", "")),
				"the promised surface and tier survive combat and trading floors")
		var stranger = run.players[GUEST if owner == 1 else 1].body
		run._open_chest(serial, stranger)
		expect(run._owed_chests.has(serial), "another soul cannot spend this reward")
		actor.global_position = box.global_position + Vector3.BACK
		var offers := run._offers_for(serial, owner)
		var chosen := str(offers[0]) if not offers.is_empty() else ""
		var stacks := int(player.engine.stacks_of(chosen)) if payout == Mods.PAYOUT_CARDS else 0
		var keys := run.keys_earned
		var gold := run.gold()
		run._open_chest(serial, actor)
		if not offers.is_empty():
			expect(run._owed_chests.has(serial) and gates().is_empty(), "opening a draft does not settle its choice")
			expect(bool(run.choose_draft(owner, serial, 0).ok), "the owner takes the actual offered reward")
			if payout == Mods.PAYOUT_SKILLS:
				expect(world.warband.run_skill_ids(player.merc_id).has(chosen), "ability promise grants the chosen skill")
			else:
				expect(player.engine.stacks_of(chosen) == stacks + 1, "card promise grants the chosen upgrade")
		elif payout == Mods.PAYOUT_KEYS:
			expect(run.keys_earned == keys + Mods.payout_count(str(payload.tier)), "key promise banks the promised quantity")
		elif payout in [Mods.PAYOUT_GEAR, Mods.PAYOUT_HOARD] and run.run_active:
			expect(not player.armor.is_empty(), "gear/hoard promise grants actual armour")
		expect(run.gold() > gold, "claim pays real gold")
		expect(not run._owed_chests.has(serial), "a settled reward retires its debt")
		if run.run_active and not run._owed_chests.is_empty():
			run.advance_level()
			expect(run.level == floor_number and gates().is_empty(), "remaining human rewards still block travel")

func execute() -> void:
	check_boards()
	check_palette()
	var state = root.get_node("PlayerState")
	var band = root.get_node("Warband")
	var meta = root.get_node("Roguelite")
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
		if world.controller != null and not world.bodies.is_empty():
			break
		await physics_frame
	run = world.roguelite
	var merc := int(band.add_mercenary("Progression guest"))
	for _i in 4:
		await physics_frame
	world.controller.activate(GUEST, merc)
	seed(908217)
	expect(bool(run.start_run().ok), "real world opens stage one")
	expect(run.players.has(GUEST), "second human participates in reward ownership")
	run.run_wiped.connect(func(result, _best, _bank): receipt = result)
	mirror_view = SubViewport.new()
	mirror_view.world_3d = World3D.new()
	mirror_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(mirror_view)
	mirror = GuestWorld.new()
	mirror_view.add_child(mirror)
	guest = Director.new()
	mirror.add_child(guest)
	guest.world = mirror
	guest._client = true
	guest.run_wiped.connect(func(result, _best, _bank): guest_receipt = result)
	var last_shape: Dictionary = {}
	var last_stage: Node = null
	var visited: Array[int] = []
	for floor_number in range(1, 21):
		if not run.run_active or not run.players.has(GUEST):
			break
		await physics_frame
		await physics_frame
		visited.append(run.level)
		var campaign := "wilderness" if floor_number <= 10 else "caves"
		var local_stage := (floor_number - 1) % 10 + 1
		expect(run.level == floor_number and run.run_biome_id == campaign, "fixed global and local biome progress")
		expect(run.market_level == (local_stage == 6) and run.shop_level == (local_stage in [6, 9]) and run.boss_level == (local_stage == 10),
			"cadence is combat 1–5, market6, combat7–8, shop9, boss10")
		if local_stage in [1, 6, 9, 10]:
			expect(run.biome_id == campaign, "fixed stage cannot be a Blood Pit detour")
		expect(run.stage != last_stage, "every next stage replaces actual geometry")
		last_stage = run.stage
		expect(run.stage_variation >= 0 and run.stage_variation < 5, "shape uses one of five authored choices")
		if last_shape.has(run.biome_id):
			expect(last_shape[run.biome_id] != run.stage_variation, "no consecutive shape repeats within a biome")
		last_shape[run.biome_id] = run.stage_variation
		mirror_state()
		clear_encounter()
		if not run.run_active:
			break
		run.advance_level()
		expect(run.level == floor_number, "uncounted reward claims prevent advance")
		claim_rewards()
		if floor_number == 20:
			break
		var board := gates()
		var next := floor_number + 1
		var fixed := next in [6, 9, 10, 11, 16, 19, 20]
		expect(board.size() == (1 if fixed else 3), "physical gate count follows next-stage cadence")
		if board.is_empty():
			break
		var selected: Dictionary = Props.payload_of(board[0]).contract
		for gate in board:
			var payload := Props.payload_of(gate)
			expect(gate.get_node("Model").glow == Props.gate_glow(payload), "live gate model displays its real reward")
			if payload.biome == "arena":
				selected = payload.contract
		var forged := selected.duplicate(true)
		forged.chest["tier"] = "forged"
		run._advance(str(selected.biome), forged, false)
		expect(run.level == floor_number, "a fabricated contract cannot authorize travel")
		var forbidden := "wilderness" if next > 10 else "caves"
		run.advance_level(forbidden)
		expect(run.level == floor_number, "an arbitrary absent biome cannot be chosen")
		if fixed:
			run.advance_level("arena")
			expect(run.level == floor_number, "fixed stages reject arbitrary Blood Pit requests")
		if floor_number == 1:
			var retained: Node = run.stage
			run._advance(str(selected.biome), selected, true)
			expect(run.is_preparing() and run.stage == retained and run.level == 1,
				"private preparation retains the committed stage until ready")
			var deadline := Time.get_ticks_msec() + 30000
			while run.is_preparing() and Time.get_ticks_msec() < deadline:
				await process_frame
			expect(not run.is_preparing(), "prepared gate commits")
		else:
			run._advance(str(selected.biome), selected, false)
	expect(visited == range(1, 21), "the real lifecycle visits exactly twenty stages")
	expect(not run.run_active and receipt.get("reason") == "victory" and receipt.get("level") == 20,
		"final boss reward, not boss death, ends the expedition victoriously")
	expect(run.stage == null and gates().is_empty(), "victory leaves no level21 ground or portal")
	expect("Victory" in world.roguelite_hud._recap_title.text, "victory has its own visible outcome")
	if not receipt.is_empty():
		guest.apply_event(receipt)
		guest.apply_event(receipt)
		expect(not guest.run_active and guest.stage == null and guest_receipt.get("reason") == "victory",
			"guest settles the authoritative victory and ignores its replay")
	if run.run_active:
		run.admin_goto_town()
	mirror_view.queue_free()
	world.queue_free()
	await process_frame
	for kind in ["state", "band", "meta"]:
		var path := SAVE % kind
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("BIOME_PROGRESSION_REGRESSION failures=", failures)
	quit(1 if failures else 0)
