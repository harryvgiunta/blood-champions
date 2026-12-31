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

## Every next-level forward gate; optional detour & market portals are excluded.
func gates() -> Array:
	return run._props.filter(func(prop): return Props.prop_kind(prop) == "portal" \
		and not bool(Props.payload_of(prop).get("market", false)) \
		and not bool(Props.payload_of(prop).get("blood_arena", false)) \
		and not bool(Props.payload_of(prop).get("biome_detour", false)) \
		and not bool(Props.payload_of(prop).get("optional", false)))

func blood_arena_portal() -> Node3D:
	for prop in run._props:
		if Props.prop_kind(prop) == "portal" and bool(Props.payload_of(prop).get("blood_arena", false)):
			return prop
	return null

func market_portal() -> Node3D:
	for prop in run._props:
		if Props.prop_kind(prop) == "portal" and bool(Props.payload_of(prop).get("market", false)):
			return prop
	return null

func gate_contracts() -> Array:
	var out: Array = []
	for gate in gates():
		out.append(Props.payload_of(gate).get("contract", {}))
	return out

func check_boards() -> void:
	var preview := Director.new()
	preview.biome_id = "arena" # A detour must never become the campaign biome.
	for sample in 32:
		preview.run_seed = sample * 104729 + 17
		preview.run_biome_id = "wilderness"
		preview.visited_biomes = ["wilderness"]
		for next in range(1, Director.FINAL_LEVEL + 1):
			var act_idx := int((next - 1) / Director.LEVELS_PER_ISLAND)
			var is_transition := next > 1 and (next - 1) % Director.LEVELS_PER_ISLAND == 0
			# Keep visited_biomes aligned with act_idx before checking each floor's board.
			while preview.visited_biomes.size() > maxi(1, act_idx + (0 if is_transition else 1)):
				preview.visited_biomes.pop_back()
			if not is_transition and preview.visited_biomes.size() < act_idx + 1:
				for b: String in Director.RUN_BIOMES:
					if b not in preview.visited_biomes:
						preview.visited_biomes.append(b)
						preview.run_biome_id = b
						break
			var board := preview._gate_contracts(next)
			expect(board == preview._gate_contracts(next), "route board is seeded and repeatable on floor %d" % next)
			if is_transition:
				var expected_choices := mini(2, Director.RUN_BIOMES.size() - preview.visited_biomes.size())
				expect(board.size() == expected_choices, "biome transition floor %d offers %d unvisited biome portal(s) (got %d)" % [next, expected_choices, board.size()])
				var seen_dest := {}
				for c: Dictionary in board:
					expect(c.biome in Director.RUN_BIOMES and c.biome not in preview.visited_biomes,
						"branching floor %d offers only unvisited main biomes (%s)" % [next, str(c.biome)])
					expect(not seen_dest.has(c.biome), "branching portals offer distinct destinations")
					seen_dest[c.biome] = true
					expect(bool(c.get("biome_choice", false)), "branching portal marks biome_choice=true")
					expect(c.kind == "combat", "biome opener floor %d is combat" % next)
				if not board.is_empty():
					var picked: String = str(board[0].biome)
					preview.visited_biomes.append(picked)
					preview.run_biome_id = picked
			else:
				expect(board.size() == 1, "in-act floor %d stands one forward gate" % next)
				var contract: Dictionary = board[0]
				expect(contract.biome == preview.run_biome_id, "floor %d stays locked to biome %s" % [next, preview.run_biome_id])
				expect(contract.chest.payout == Mods.PAYOUT_GEAR, "floor %d promises a PoE gear chest" % next)
				expect(contract.chest.surface != Mods.CHEST_KEY, "gates never promise a Key chest")
				expect(contract.kind == ("boss" if next % Director.BOSS_EVERY == 0 else "combat"), "floor %d kind matches 5-floor boss cadence" % next)
	expect(preview._gate_contracts(Director.FINAL_LEVEL + 1).is_empty(), "there is no route beyond the 5th biome boss")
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
		for biome in ["wilderness", "caves", "arena", "drowned_causeway", "pale_gorge"]:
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
	expect(guest.level == run.level and guest.biome_id == run.biome_id and guest.run_biome_id == run.run_biome_id
		and guest.visited_biomes == run.visited_biomes,
		"guest mirrors stage, detour, locked biome, and visited biome history independently")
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
	# Verify every cleared floor stands an owed Skill Chest (plus gear chests on milestone/boss floors).
	expect(run.run_active and run.level_cleared and not run._owed_chests.is_empty(),
		"actual encounter casualties stand the stage's owed Skill Chest on floor %d" % run.level)

func trade_at_camp() -> void:
	var stalls := run._props.filter(func(prop): return Props.prop_kind(prop) == Props.PEDDLER)
	var lecterns := run._props.filter(func(prop): return Props.prop_kind(prop) == Props.LECTERN)
	expect(stalls.size() == 1 and lecterns.size() == 1, "entry camp stands both Peddler and Arcane Lectern")
	if stalls.is_empty(): return
	var stall: Node3D = stalls[0]
	var serial := int(stall.get_meta("serial"))
	var host_stock := run.shop_wares_for(serial, 1).duplicate(true)
	var stock := run.shop_wares_for(serial, GUEST)
	var guest_run = run.players[GUEST]
	expect(not host_stock.is_empty() and not stock.is_empty(), "both players can read their personal Peddler shelf")
	if host_stock.is_empty() or stock.is_empty(): return
	var buy_idx := stock.find_custom(func(w): return str(w.get("tab", "")) == "gear" and not w.get("sold", false))
	if buy_idx < 0: return
	var ware: Dictionary = stock[buy_idx]
	var purse := run.gold()
	if purse < int(ware.price):
		run._earn_gold(int(ware.price) - purse + 50, guest_run)
		purse = run.gold()
	guest_run.body.global_position = stall.global_position + Vector3.BACK
	var packet := {"t": "buy", "serial": serial, "index": buy_idx, "quote": run.shop_quote(ware, 1)}
	run.handle_request(GUEST, packet)
	expect(run.gold() == purse, "a guest cannot spend the purse with a quote naming the host")
	packet.quote = run.shop_quote(ware, GUEST)
	run.handle_request(GUEST, packet)
	run.handle_request(GUEST, packet)
	var sold: Dictionary = run.shop_wares_for(serial, GUEST)[buy_idx]
	expect(sold.id == ware.id and sold.get("sold", false) and not str(sold.get("buyer", "")).is_empty(),
		"the purchased PoE gear row identifies its buyer on the guest's shelf")
	expect(run.gold() == purse - int(ware.price),
		"a repeated purchase spends the shared purse exactly once")
	expect(run.shop_wares_for(serial, 1) == host_stock,
		"a guest's purchase never marks the host's shelf")

func claim_rewards() -> void:
	var floor_number := run.level
	var owed := run._owed_chests.keys()
	var boss := floor_number % Director.BOSS_EVERY == 0
	var unified_owners: Array[int] = []
	expect(not run._owed_chests.values().has(0), "bosses stand personal unified reward chests with no legacy shared Key chest")
	expect(owed.size() == 2 and gates().is_empty(), "both players receive one unified personal chest before the forward gate opens (owed=%d)" % owed.size())
	for serial: int in owed:
		var owner := int(run._owed_chests[serial])
		var claimant := owner
		var player = run.players[claimant]
		var actor = player.body
		var box := run.prop_for_serial(serial)
		var payload := Props.payload_of(box)
		unified_owners.append(owner)
		var slides: Array = payload.get("slides", [])
		expect(bool(payload.get("unified", false)) and not slides.is_empty(),
			"every floor deals one unified slide-by-slide personal chest")
		expect(str(payload.get("offer_kind", "")) == "skill",
			"unified chest opens on Slide 1: Skill Path (1 SP/floor)")
		if boss:
			var has_gear_slide := false
			for sl in slides:
				if str((sl as Dictionary).get("payout", "")) == Mods.PAYOUT_GEAR:
					has_gear_slide = true
			expect(has_gear_slide, "boss floors include a PoE gear slide inside the unified chest")
		var stranger = run.players[GUEST if owner == 1 else 1].body
		stranger.global_position = box.global_position + Vector3.RIGHT
		run._open_chest(serial, stranger)
		expect(run._owed_chests.has(serial), "another player cannot spend this reward")
		actor.global_position = box.global_position + Vector3.BACK
		var gold := run.gold()
		var had_gear_slide := false
		run._open_chest(serial, actor)
		expect(run._owed_chests.has(serial) and not gates().is_empty(),
			"touching a unified chest opens exit portals immediately while leaving slides pending")
		var guard := 0
		while run._owed_chests.has(serial) and guard < 6:
			guard += 1
			var cur_box := run.prop_for_serial(serial)
			if cur_box == null:
				break
			var cur_payload := Props.payload_of(cur_box)
			var cur_payout := str(cur_payload.get("payout", ""))
			var offers := run._offers_for(serial, claimant)
			if offers.is_empty():
				break
			var pick_idx := 1 if offers.size() > 1 else 0
			var chosen := str(offers[pick_idx])
			var gear: Dictionary = cur_payload.get("gear", {}).get(chosen, {})
			if cur_payout == Mods.PAYOUT_GEAR:
				had_gear_slide = true
			var claim_res: Dictionary = run.choose_draft(owner, serial, pick_idx, chosen)
			expect(bool(claim_res.ok), "the owner claims unified slide %d (floor=%d owner=%d payout=%s idx=%d id=%s msg=%s)" % [
				guard, floor_number, owner, cur_payout, pick_idx, chosen, str(claim_res.get("message", ""))])
			if run.run_active and cur_payout == Mods.PAYOUT_GEAR and not gear.is_empty():
				if str(gear.get("slot", "")) == "main":
					expect(player.weapon_piece.get("uid") == chosen, "weapon offer equips onto weapon_piece")
				else:
					expect(player.armor_piece(str(gear.slot)).get("uid") == chosen, "armor/jewelry offer equips into its slot")
		world.roguelite_hud.close_all()
		var paid_gold := run.gold() if run.run_active else int(receipt.get("gold", 0))
		if had_gear_slide:
			expect(paid_gold > gold, "gear/boss unified chest pays real gold")
		expect(not run._owed_chests.has(serial), "a settled unified chest retires its debt")
		if serial != owed.back():
			expect(run.run_active and run.level == floor_number and not gates().is_empty() and receipt.is_empty(),
				"portals remain open after first chest touch so players are never stuck waiting on extra chests")
			if not run.run_active: return
	for seat in [1, GUEST]:
		expect(unified_owners.count(seat) == 1, "each player received one unified personal reward chest")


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
	var visited_realms: Array[String] = []
	var bosses_slain: Dictionary = {}
	for floor_number in range(1, Director.FINAL_LEVEL + 1):
		if not run.run_active or not run.players.has(GUEST):
			break
		await physics_frame
		await physics_frame
		visited.append(run.level)
		var local_stage := (floor_number - 1) % Director.LEVELS_PER_ISLAND + 1
		var act_idx := int((floor_number - 1) / Director.LEVELS_PER_ISLAND)
		if floor_number == 1:
			expect(run.run_biome_id == "wilderness", "Loop 0 Floor 1 starts in The Briarwood")
		if local_stage == 1:
			expect(run.run_biome_id not in visited_realms, "act %d enters an unvisited biome (%s)" % [act_idx + 1, run.run_biome_id])
			visited_realms.append(run.run_biome_id)
		var campaign := run.run_biome_id
		expect(run.level == floor_number and run.stage_index == act_idx and run.visited_biomes == visited_realms,
			"global floor, act index, and visited biomes stay aligned on floor %d" % floor_number)
		expect(not run.market_level and not run.shop_level and run.boss_level == (local_stage == Director.BOSS_EVERY),
			"each biome has four combat floors and a fifth-floor boss; the market is not counted")
		if local_stage in [1, Director.BOSS_EVERY]:
			expect(run.biome_id == campaign, "opener and boss stages cannot be a Blood Pit detour")
		expect(run.stage != last_stage, "every next stage replaces actual geometry")
		last_stage = run.stage
		mirror_state()
		if run.boss_level:
			var audio = root.get_node("Audio")
			expect(audio.music_track == audio.BOSS_TRACK, "all boss floors use the game's boss theme")
			for mob in run.live_mobs():
				var bspec: Dictionary = run._mob_specs.get(mob.get_instance_id(), {})
				if bool(bspec.get("boss", false)):
					bosses_slain[campaign] = str(bspec.get("species", ""))
					break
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
					expect(spec.species in ["brimstone_ram", "ashen_gargoyle"], "the Caldera boss belongs to the Caldera")
					var at: Vector3 = run._mob_events[str(mob.name)].at
					var altar: Vector3 = run.stage.global_position
					if mob is Director.FlyingScript:
						altar.y += mob.flight_clearance()
					expect(at.distance_to(altar) < 0.5, "the Caldera boss opens at the pentagram at its standing or flying height")
		elif run.biome_id == "drowned_causeway":
			expect(run.stage.is_causeway() and guest.stage.is_causeway(), "host and guest mount Drowned Causeway on floor %d" % floor_number)
			if run.boss_level:
				expect(bosses_slain.get("drowned_causeway", "") == "sea_captain", "Drowned Causeway boss floor guarantees Rotten Sea Captain")
		elif run.biome_id == "pale_gorge":
			expect(run.stage.is_gorge() and guest.stage.is_gorge(), "host and guest mount Pale Gorge on floor %d" % floor_number)
			if run.boss_level:
				expect(bosses_slain.get("pale_gorge", "") == "glacier_sovereign", "Pale Gorge boss floor guarantees Glacier Sovereign")
		else:
			expect(run.stage_variation >= 0 and run.stage_variation < Director.FLOOR_SHAPES, "shape belongs to the rotation")
			if last_shape.has(run.biome_id):
				expect(last_shape[run.biome_id] != run.stage_variation, "no consecutive shape repeats within a biome")
			last_shape[run.biome_id] = run.stage_variation
			var used: Array = cycle.get_or_add(run.biome_id, [])
			if used.size() == Director.FLOOR_SHAPES: used.clear()
			expect(run.stage_variation not in used, "a layout repeated before the other maps were visited")
			used.append(run.stage_variation)
		clear_encounter()
		if not run.run_active:
			break
		run.advance_level()
		expect(run.level == floor_number, "uncounted reward claims prevent advance on floor %d" % floor_number)
		claim_rewards()
		if floor_number == 4:
			trade_at_camp()
		if floor_number == 6:
			expect(bool(run.admin_stand_chests().ok), "the admin can re-deal a settled biome opener")
			claim_rewards()
		if floor_number == Director.FINAL_LEVEL:
			break
		var board := gates()
		expect(market_portal() == null, "no separate market portal stands beside the forward gate")
		var next := floor_number + 1
		var is_branch := (next - 1) % Director.LEVELS_PER_ISLAND == 0
		var expected_gates := mini(2, Director.RUN_BIOMES.size() - visited_realms.size()) if is_branch else 1
		expect(board.size() == expected_gates,
			"floor %d -> %d opens %d forward gate(s) (got %d)" % [floor_number, next, expected_gates, board.size()])
		if board.is_empty():
			break
		# Pick the second choice on Act 2->3 so both portal slots are exercised!
		var pick_gate_idx := 1 if (is_branch and board.size() >= 2 and act_idx == 1) else 0
		var selected: Dictionary = Props.payload_of(board[pick_gate_idx]).contract
		for gate in board:
			var payload := Props.payload_of(gate)
			expect(gate.get_node("Model").glow == Props.gate_glow(payload), "live gate model displays its real reward/biome glow")
		var forged := selected.duplicate(true)
		forged.chest["tier"] = "forged"
		run._advance(str(selected.biome), forged, false)
		expect(run.level == floor_number, "a fabricated contract cannot authorize travel")
		var offered_set := board.map(func(g): return str(Props.payload_of(g).get("biome", "")))
		var forbidden := ""
		for b: String in Director.RUN_BIOMES:
			if b not in offered_set:
				forbidden = b
				break
		if not forbidden.is_empty():
			run.advance_level(forbidden)
			expect(run.level == floor_number, "an arbitrary absent biome cannot be chosen")
		if next % Director.LEVELS_PER_ISLAND in [0, 1]:
			expect(blood_arena_portal() == null, "boss and biome transitions never spawn an optional Blood Arena portal")
			run.advance_level("arena")
			expect(run.level == floor_number, "fixed stages reject arbitrary Blood Pit requests")
		if floor_number in [1, 5, 10, 20, 24]:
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
	expect(visited == range(1, Director.FINAL_LEVEL + 1), "the real lifecycle visits all twenty-five stages")
	var sorted_visited := visited_realms.duplicate()
	sorted_visited.sort()
	var sorted_all := Director.RUN_BIOMES.duplicate()
	sorted_all.sort()
	expect(sorted_visited == sorted_all, "a full 25-floor run visits all 5 biomes with zero repeats (%s)" % str(visited_realms))
	expect(bosses_slain.size() == 5 and bosses_slain.get("wilderness") == "the_lich"
		and bosses_slain.get("drowned_causeway") == "sea_captain"
		and bosses_slain.get("pale_gorge") == "glacier_sovereign",
		"all 5 signature biome bosses were fought (%s)" % str(bosses_slain))
	var final_gates := gates()
	var has_victory_gate := false
	var has_loop_gate := false
	var loop_target_biome := ""
	for fg in final_gates:
		var fp := Props.payload_of(fg)
		if bool(fp.get("victory", false)):
			has_victory_gate = true
		if bool(fp.get("loop_advance", false)) and int(fp.get("target_loop", 0)) == 1:
			has_loop_gate = true
			loop_target_biome = str(fp.get("biome", ""))
	expect(run.run_active and final_gates.size() == 2 and has_victory_gate and has_loop_gate
		and loop_target_biome in Director.RUN_BIOMES and loop_target_biome != run.run_biome_id,
		"the 5th biome boss opens Claim Victory and Begin Loop 1 (targeting a fresh random biome '%s')" % loop_target_biome)
	expect(run.claim_victory(), "stepping through the Victory portal settles victory")
	expect(not run.run_active and receipt.get("reason") == "victory" and receipt.get("level") == Director.FINAL_LEVEL,
		"the Victory portal ends the expedition in victory at floor %d" % Director.FINAL_LEVEL)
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
