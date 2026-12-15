extends SceneTree
## One real thirty-stage expedition. Enemies die through their damage handlers;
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
		var block := sample % 3
		var next := 2 + block * 10
		var destination: String = ["wilderness", "caves", "sanctuary"][block]
		var board := preview._gate_contracts(next)
		expect(board == preview._gate_contracts(next), "route board is seeded and repeatable")
		expect(board.size() == 3, "ordinary combat offers three choices")
		var pits := 0
		var doubled := 0
		for contract in board:
			if contract.chest.mult == 2:
				doubled += 1
				var price: Dictionary = contract.trial_params
				expect(price.has("id") and price.label.to_upper() in contract.label, "gate discloses the rolled challenge before travel")
				expect(contract.biome == "caves" or price.id != "bat", "only Cave destinations can promise an elite bat")
			else:
				expect(not contract.trial_params.has("id"), "no double challenge on another promise")
			expect(contract.chest.surface != Mods.CHEST_KEY, "random combat gates never promise a Key chest")
			if contract.biome == "arena":
				pits += 1
			else:
				expect(contract.biome == destination, "combat cannot skip the locked biome")
		expect(doubled == 1, "one challenge on every combat board")
		expect(pits <= 1, "a board replaces at most one destination with Blood Pit")
		blood += pits
		for fixed in [1, 3, 6, 9, 10, 11, 13, 16, 19, 20, 21, 23, 26, 29, 30]:
			var fixed_board := preview._gate_contracts(fixed)
			expect(fixed_board.size() == 1, "fixed stage and transition have one gate")
			expect(fixed_board[0].biome == ("wilderness" if fixed <= 10 else "caves" if fixed <= 20 else "sanctuary"),
				"fixed destinations cannot roll Blood Pit or the wrong biome")
			expect(fixed_board[0].trial == "open", "fixed stage has no combat trial surcharge")
			expect(fixed_board[0].chest.surface != Mods.CHEST_KEY, "no fixed gate or trading stop promises Key")
	expect(blood >= 98 and blood <= 158, "Blood Pit frequency is approximately half, observed %d/256" % blood)
	expect(preview._gate_contracts(31).is_empty(), "there is no route beyond the Sanctuary boss")
	preview.free()

func check_palette() -> void:
	var stand := Node3D.new()
	root.add_child(stand)
	var seen: Array[Color] = []
	var seals := {}
	var routes := {}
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
			var emblem := check_casting(portal.get_node("Model/Reward"))
			var route := check_casting(portal.get_node("Model/Route"))
			expect(seals.get_or_add(emblem, reward) == reward, "no two reward types share a casting")
			expect(routes.get_or_add(route, biome) == biome and route != emblem, "the destination is distinct from the reward")
			expect(portal.get_node("Model").glow == colour and portal.get_node("Model").biome == biome,
				"actual portal model combines destination frame and reward hue")
			portal.free()
		var box := Props.chest(stand, Vector3.ZERO, "elite" if reward == Mods.PAYOUT_HOARD else "chest", chest)
		expect(box.get_node("Model").glow == colour, "the promised hue lands on the actual reward chest")
		box.free()
	for kind in ["market", "shop", "boss"]:
		var portal := Props.portal(stand, Vector3.ZERO, "caves", "CAVES", {"kind": kind})
		var route := check_casting(portal.get_node("Model/Route"))
		expect(not routes.has(route), "special destination has its own casting: " + kind)
		routes[route] = kind
		portal.free()
	for pair in [[Mods.PAYOUT_SKILLS, Mods.CHEST_ABILITY], [Mods.PAYOUT_KEYS, Mods.CHEST_KEY], [Mods.PAYOUT_GEAR, Mods.CHEST_GEAR]]:
		expect(Props.gate_glow({"payout": pair[0]}) == Props.gate_glow({"surface": pair[1]}),
			"a payout without a typed surface retains its actual reward identity")
	stand.free()

func check_casting(seal: Node3D) -> Mesh:
	var front: MeshInstance3D = seal.get_node("Front")
	var back: MeshInstance3D = seal.get_node("Back")
	var bounds := front.mesh.get_aabb()
	expect(bounds.size.z > 0.10 and bounds.size.z < 0.65, "the seal has real depth without filling the doorway")
	expect(front.mesh == back.mesh and front.basis.z.dot(back.basis.z) < -0.99,
		"asymmetric marks read from both approaches")
	for face in [front, back]:
		var paint: ShaderMaterial = face.material_override
		for map in ["pigment", "relief", "finish"]:
			expect(paint.get_shader_parameter(map) is Texture2D, "the casting retains its " + map + " map")
	return front.mesh

func mirror_state() -> void:
	var event := run.state()
	event["t"] = "state"
	event["active"] = run.wave_active
	event["keys_earned"] = run.keys_earned
	event["kits"] = [run._inventory_event(run.players[GUEST])]
	var before: Node = guest.stage
	var previous_field := guest._floor_serial
	guest.apply_event(event)
	expect(guest.level == run.level and guest.biome_id == run.biome_id and guest.run_biome_id == run.run_biome_id,
		"guest mirrors stage, detour and locked biome independently")
	expect(guest.stage_variation == run.stage_variation, "guest builds the host's exact shape")
	expect(guest.active_contract == run.active_contract, "the guest inherits the chosen price and reward")
	expect(guest.stage.floor_number == run.level and run.stage.floor_number == run.level,
		"guest and host dress this floor, not the previous wave or the block number")
	var mirrored = guest.players.get(GUEST)
	expect(is_instance_valid(mirrored) and mirrored.inventory_snapshot() == event.kits[0].inventory,
		"the guest's field state restores their equipment, stacks and ranks")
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
		var keys := run.keys_earned
		var bank := int(root.get_node("Roguelite").keys)
		boss.take_damage(1.0e7, 1)
		run.tick(0.01)
		expect(run.keys_earned == keys and int(root.get_node("Roguelite").keys) == bank,
			"boss death stands the bounty without paying it")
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

func trade_at_market() -> void:
	var stalls := run._props.filter(func(prop): return Props.prop_kind(prop) == "shop")
	expect(stalls.size() == 1, "the wilderness market fields a stall")
	if stalls.is_empty(): return
	var stall: Node3D = stalls[0]
	var serial := int(stall.get_meta("serial"))
	var host_stock := run.shop_wares_for(serial, 1).duplicate(true)
	var stock := run.shop_wares_for(serial, GUEST)
	var guest_run = run.players[GUEST]
	expect(not host_stock.is_empty() and not stock.is_empty(), "both players can read their personal shelf")
	if host_stock.is_empty() or stock.is_empty(): return
	for row: Dictionary in stock:
		expect(Mods.row_fits_carrier(row.id, guest_run.carrier_tags()), "the guest's stall offers a usable upgrade")
	var ware: Dictionary = stock[0]
	var purse := run.gold()
	var owned := int(guest_run.engine.stacks_of(ware.id))
	var host_owned := int(run.players[1].engine.stacks_of(ware.id))
	guest_run.body.global_position = stall.global_position + Vector3.BACK
	var packet := {"t": "buy", "serial": serial, "index": 0, "quote": run.shop_quote(ware, 1)}
	run.handle_request(GUEST, packet)
	expect(run.gold() == purse and guest_run.engine.stacks_of(ware.id) == owned,
		"a guest cannot spend the purse with a quote naming the host")
	packet.quote = run.shop_quote(ware, GUEST)
	run.handle_request(GUEST, packet)
	run.handle_request(GUEST, packet)
	var sold: Dictionary = run.shop_wares_for(serial, GUEST)[0]
	expect(sold.id == ware.id and sold.get("sold", false) and not str(sold.get("buyer", "")).is_empty(),
		"the purchased row identifies its buyer on the guest's shelf")
	expect(guest_run.engine.stacks_of(ware.id) == owned + 1 and run.gold() == purse - int(ware.price),
		"a repeated purchase spends the shared purse and grants the guest exactly once")
	expect(run.shop_wares_for(serial, 1) == host_stock and run.players[1].engine.stacks_of(ware.id) == host_owned,
		"a guest's sale neither marks the host's shelf nor awards the host a stack")

func claim_rewards() -> void:
	var floor_number := run.level
	var promised: Dictionary = run.active_contract.chest
	var owed := run._owed_chests.keys()
	var opener := floor_number in [1, 11, 21]
	var boss := floor_number in [10, 20, 30]
	var copies := int(promised.get("mult", 1))
	var primary_owners: Array[int] = []
	var damage_owners: Array[int] = []
	if opener and run._ability_promise_available():
		expect(promised.get("surface") == Mods.CHEST_ABILITY, "the Damage bonus does not replace the opener's Ability promise")
	var key_serial: Variant = run._owed_chests.find_key(0)
	expect(run._owed_chests.values().count(0) == (1 if boss else 0), "only bosses owe one party chest")
	if key_serial != null:
		owed.erase(key_serial)
		owed.append(key_serial) # Leave only the Key between the expedition and victory.
	expect(owed.size() >= 2 and gates().is_empty(), "both players must claim before any exit")
	for serial: int in owed:
		var owner := int(run._owed_chests[serial])
		var claimant := owner if owner > 0 else 1
		var player = run.players[claimant]
		var actor = player.body
		var box := run.prop_for_serial(serial)
		var payload := Props.payload_of(box)
		var payout := str(payload.payout)
		if payload.has("contract"):
			primary_owners.append(owner)
			expect(payload.contract == run.active_contract, "primary reward retains the incoming contract")
			if boss: expect(payout == Mods.PAYOUT_HOARD, "each boss primary is a personal hoard")
			expect(Props.gate_glow(payload) == Props.gate_glow({"contract": {"chest": promised}}),
				"incoming gate hue matches the reward that actually stands")
			expect(str(payload.surface) == str(promised.get("surface", "")) and str(payload.tier) == str(promised.get("tier", "")),
				"the promised surface and tier survive combat and trading floors")
		elif payload.surface == Mods.CHEST_DAMAGE:
			damage_owners.append(owner)
			expect(opener and payload.tier == Mods.RARITY_COMMON and payout == Mods.PAYOUT_CARDS,
				"only a biome opener adds a separate common Damage card chest")
		if owner == 0:
			expect(boss and payload.surface == Mods.CHEST_KEY and payload.tier == Mods.RARITY_LEGENDARY
				and payout == Mods.PAYOUT_KEYS and int(payload.get("owner", 0)) <= 0 and not payload.has("contract"),
				"last boss debt is the party's legendary Key, separate from the hoard contract")
		else:
			var stranger = run.players[GUEST if owner == 1 else 1].body
			stranger.global_position = box.global_position + Vector3.RIGHT
			run._open_chest(serial, stranger)
			expect(run._owed_chests.has(serial), "another player cannot spend this reward")
		actor.global_position = box.global_position + Vector3.BACK
		var offers := run._offers_for(serial, claimant)
		if payload.surface == Mods.CHEST_DAMAGE and not payload.has("contract"):
			expect(not offers.is_empty() and offers.count("level_up_skill") == int(not player.mod_at_cap("level_up_skill")),
				"each opener Damage lid offers its owner an F/G rank while eligible")
			for id in offers:
				expect(Mods.in_chest_surface(id, Mods.CHEST_DAMAGE) and Mods.rarity_of(id) == Mods.RARITY_COMMON
					and Mods.row_fits_carrier(id, player.carrier_tags()), "bonus cards fit their owner's kit, surface and tier")
		var chosen := str(offers[0]) if not offers.is_empty() else ""
		var stacks := int(player.engine.stacks_of(chosen)) if payout == Mods.PAYOUT_CARDS else 0
		var rank_before := int(player.ability_level(chosen)) if payout == Mods.PAYOUT_SKILLS else 0
		var gear: Dictionary = payload.get("gear", {}).get(chosen, {})
		var keys := run.keys_earned
		var gold := run.gold()
		var packed := int(player.packed_armor.size())
		var bank := int(root.get_node("Roguelite").keys)
		run._open_chest(serial, actor)
		if not offers.is_empty():
			expect(run._owed_chests.has(serial) and gates().is_empty(), "opening a draft does not settle its choice")
			expect(bool(run.choose_draft(owner, serial, 0, chosen).ok), "the owner takes the actual offered reward")
			if payout == Mods.PAYOUT_SKILLS:
				expect(player.ability_level(chosen) == rank_before + 1, "ability promise grants one rank of the chosen skill")
			elif payout == Mods.PAYOUT_GEAR:
				expect(gear.slot not in ["main", "off"] and player.packed_armor.size() == packed
					and player.armor_piece(gear.slot).get("uid") == chosen, "gear promise equips only the chosen wearable")
			else:
				expect(player.engine.stacks_of(chosen) == stacks + 1, "card promise grants the chosen upgrade")
		elif payout == Mods.PAYOUT_KEYS:
			expect(owner == 0 and run.keys_earned == keys + 3 and int(root.get_node("Roguelite").keys) == bank + 3,
				"one legendary party chest banks exactly three keys")
		elif payout == Mods.PAYOUT_HOARD and run.run_active:
			expect(player.packed_armor.size() > packed, "hoard promise grants actual carried armour")
		var paid_gold := run.gold() if run.run_active else int(receipt.get("gold", 0))
		expect(paid_gold > gold, "claim pays real gold")
		expect(not run._owed_chests.has(serial), "a settled reward retires its debt")
		if serial != owed.back():
			run.advance_level()
			if boss: run._finish_run(true)
			expect(run.run_active and run.level == floor_number and gates().is_empty() and receipt.is_empty(),
				"each remaining debt, including the last party chest, still blocks travel and victory")
			if not run.run_active: return
	for seat in [1, GUEST]:
		expect(primary_owners.count(seat) == copies, "each player received the promised number of primary chests")
		expect(damage_owners.count(seat) == (1 if opener else 0), "each player gets exactly one bonus Damage lid per biome opener")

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
	var player_id := int(band.enlist_player("Progression guest", [world.controller.player_for_peer(1)]))
	world.spawn_peer(GUEST, player_id)
	expect(bool(run.admin_give_weapon(GUEST, "sword_short").ok), "the guest fields a melee kit for personal rewards")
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
	mirror.warband = band
	mirror.controller = PossessionController.new()
	mirror.controller.local_peer_id = GUEST
	mirror.controller.auto_simulate = false
	mirror.controller.input_enabled = false
	mirror.add_child(mirror.controller)
	mirror.controller.setup(band, null, mirror)
	mirror.bodies.append(mirror.controller.spawn_player(GUEST, player_id, world.controller.body_for_peer(GUEST).global_position, false))
	guest = Director.new()
	mirror.add_child(guest)
	guest.world = mirror
	guest._client = true
	guest.run_wiped.connect(func(result, _best, _bank): guest_receipt = result)
	var last_shape: Dictionary = {}
	var cycle := {}
	var last_stage: Node = null
	var visited: Array[int] = []
	for floor_number in range(1, 31):
		if not run.run_active or not run.players.has(GUEST):
			break
		await physics_frame
		await physics_frame
		visited.append(run.level)
		var campaign := "wilderness" if floor_number <= 10 else "caves" if floor_number <= 20 else "sanctuary"
		var local_stage := (floor_number - 1) % 10 + 1
		expect(run.level == floor_number and run.run_biome_id == campaign, "fixed global and local biome progress")
		expect(run.market_level == (local_stage in [3, 6]) and run.shop_level == (local_stage in [3, 6, 9]) and run.boss_level == (local_stage == 10),
			"each biome has two markets, a full shop and a tenth-floor boss")
		if local_stage in [1, 3, 6, 9, 10]:
			expect(run.biome_id == campaign, "fixed stage cannot be a Blood Pit detour")
		expect(run.stage != last_stage, "every next stage replaces actual geometry")
		last_stage = run.stage
		mirror_state()
		if run.boss_level:
			var audio = root.get_node("Audio")
			expect(audio.music_track == audio.BOSS_TRACK, "all boss floors use the game's boss theme")
		if run.biome_id == "sanctuary":
			expect(run.stage.arena_layout.id == "black_sanctuary" and guest.stage.arena_layout.id == "black_sanctuary",
				"the host and joining guest reach the Sanctuary on floor %d" % floor_number)
			if not run.shop_level:
				var species := run._roster.map(func(spec): return spec.species)
				for id in ["ashen_gargoyle", "brimstone_ram", "magma_salamander"]:
					expect(id in species, "floor %d fields %s" % [floor_number, id])
			for mob in run.live_mobs():
				var spec: Dictionary = run._mob_specs[mob.get_instance_id()]
				if spec.get("boss", false):
					expect(spec.species in ["brimstone_ram", "ashen_gargoyle"], "the final boss belongs to the Caldera")
					var at: Vector3 = run._mob_events[str(mob.name)].at
					var altar: Vector3 = run.stage.global_position
					if mob is Director.FlyingScript:
						altar.y += mob.flight_clearance()
					expect(at.distance_to(altar) < 0.5, "the boss opens at the pentagram at its standing or flying height")
		else:
			expect(run.stage_variation >= 0 and run.stage_variation < Director.FLOOR_SHAPES, "shape belongs to the rotation")
			if last_shape.has(run.biome_id):
				expect(last_shape[run.biome_id] != run.stage_variation, "no consecutive shape repeats within a biome")
			last_shape[run.biome_id] = run.stage_variation
			var used: Array = cycle.get_or_add(run.biome_id, [])
			if used.size() == Director.FLOOR_SHAPES: used.clear()
			expect(run.stage_variation not in used, "a layout repeated before the other maps were visited")
			used.append(run.stage_variation)
		if floor_number == 6: trade_at_market()
		clear_encounter()
		if not run.run_active:
			break
		run.advance_level()
		expect(run.level == floor_number, "uncounted reward claims prevent advance")
		claim_rewards()
		if floor_number == 11:
			expect(bool(run.admin_stand_chests().ok), "the admin can re-deal a settled biome opener")
			claim_rewards()
		if floor_number == 30:
			break
		var board := gates()
		if floor_number == 20:
			run._finish_run(true)
			expect(run.run_active and receipt.is_empty() and board.size() == 1 and run.keys_earned == 6,
				"the settled Cave opens one Sanctuary gate instead of paying victory")
		var next := floor_number + 1
		var fixed := next % 10 in [0, 1, 3, 6, 9]
		expect(board.size() == (1 if fixed else 3), "physical gate count follows next-stage cadence")
		if board.is_empty():
			break
		var selected: Dictionary = Props.payload_of(board[0]).contract
		for gate in board:
			var payload := Props.payload_of(gate)
			expect(gate.get_node("Model").glow == Props.gate_glow(payload), "live gate model displays its real reward")
			if next in [21, 30]:
				expect(payload.title == "BLACK SANCTUARY", "the Sanctuary entry and final gate name their destination")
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
		if floor_number in [1, 19, 20, 29]:
			var retained: Node = run.stage
			run._advance(str(selected.biome), selected, true)
			expect(run.is_preparing() and run.stage == retained and run.level == floor_number,
				"private preparation retains the committed stage until ready")
			var deadline := Time.get_ticks_msec() + 30000
			while run.is_preparing() and Time.get_ticks_msec() < deadline:
				await process_frame
			expect(not run.is_preparing(), "prepared gate commits")
		else:
			run._advance(str(selected.biome), selected, false)
	expect(visited == range(1, 31), "the real lifecycle visits all thirty stages")
	expect(not run.run_active and receipt.get("reason") == "victory" and receipt.get("level") == 30
		and receipt.get("keys_earned") == 9,
		"the final Key claim ends the expedition with three boss bounties banked exactly once")
	expect(run.stage == null and gates().is_empty(), "victory leaves no further ground or portal")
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
