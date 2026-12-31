extends SceneTree
## Exercise personal, weapon-compatible rewards through the live chest, including
## stale picks, independent co-op owners, new abilities, rank-ups and exhaustion.

const WORLD := "res://scenes/warband_world.tscn"
const TEST_STATE := "user://ability_chest_state.json"
const TEST_WARBAND := "user://ability_chest_warband.json"
const TEST_META := "user://ability_chest_meta.json"

const Aim = preload("res://tools/reward_aim_driver.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const Specimen = preload("res://scripts/roguelite/reward_specimen.gd")
const DirectorScript = preload("res://scripts/roguelite/run_director.gd")
const State = preload("res://scripts/player_state.gd")

var game
var run
var body
var meta
var checks := 0
var failures := 0
var swings := 0
var captured_proof := false


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("ABILITY_CHEST_FAIL  ", message)


func _initialize() -> void:
	call_deferred("execute")


func _remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func execute() -> void:
	_remove(TEST_STATE)
	_remove(TEST_WARBAND)
	_remove(TEST_META)
	_check_catalog()
	_check_specimens()
	await _open_world()
	captured_proof = OS.get_cmdline_user_args().has("--captured-reward-proof")
	if captured_proof and (not Aim.PointerGate.enabled or OS.get_environment("IRONWOOD_DRAFT_PROOF").is_empty()):
		check(false, "Captured proof needs a focused real display, mouse capture allowed, and IRONWOOD_DRAFT_PROOF")
		quit(1)
		return
	await _check_first_chest()
	_check_gate_promise()
	_check_rank_up()
	await _check_mod_fan()
	_check_kill_cache()
	_check_exhausted()
	game.queue_free()
	await process_frame
	_remove(TEST_STATE)
	_remove(TEST_WARBAND)
	_remove(TEST_META)
	print("ABILITY_CHEST_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)


## Draft, shop and unopened fortune displays scale the same local frame.
func _check_specimens() -> void:
	var profiles := {}
	var castings := {}
	var offers: Array = [["fortune", ""]]
	for row in Mods.all(): offers.append(["mod", row.id])
	for id in AbilityRules.catalog_ids(): offers.append(["skill", id])
	for pair: Array in offers:
		var sample := Specimen.build(pair[1], pair[0], Mods.RARITY_COMMON)
		if pair[0] != "fortune":
			var bodies := sample.find_children("*", "MeshInstance3D", true, false)
			check(bodies.size() == 1, "one solid casting, not a live field prop: " + pair[1])
			var die := (bodies[0] as MeshInstance3D).mesh
			check(not castings.has(die), "distinct rewards never share a silhouette: " + pair[1])
			castings[die] = true
			var stock := die.surface_get_material(0) as BaseMaterial3D
			check(stock != null and stock.albedo_texture != null and stock.normal_texture != null,
				"badge retains its metal pigment and relief: " + pair[1])
		var bounds := AABB()
		var first := true
		for part: MeshInstance3D in sample.find_children("*", "MeshInstance3D", true, false):
			check(part.mesh != null and not part.mesh is PlaneMesh and not part.mesh is QuadMesh,
				"%s is sculpted, not a textured plane" % str(pair))
			var pose := part.transform
			var p := part.get_parent() as Node3D
			while p != sample:
				pose = p.transform * pose
				p = p.get_parent() as Node3D
			var box := pose * part.get_aabb()
			bounds = box if first else bounds.merge(box)
			first = false
		check(bounds.has_volume() and bounds.get_center().length() < 0.01
			and absf(bounds.get_longest_axis_size() - 1.0) < 0.01, "%s has a centred metre frame" % str(pair))
		check(sample.find_children("*", "Sprite3D", true, false).is_empty()
			and sample.find_children("*", "CollisionObject3D", true, false).is_empty(),
			"a display adds neither a card nor a gameplay body")
		profiles[bounds.size.snapped(Vector3.ONE * 0.05)] = true
		if pair[0] == "fortune":
			var twin := Specimen.build("sealed", "fortune", Mods.RARITY_COMMON)
			var original: MeshInstance3D = sample.find_children("*", "MeshInstance3D", true, false)[0]
			var copy: MeshInstance3D = twin.find_children("*", "MeshInstance3D", true, false)[0]
			check(twin != sample and original.mesh == copy.mesh and original.get_active_material(0) == copy.get_active_material(0)
				and twin.get_meta("bounds").is_equal_approx(bounds), "sealed fortunes share art and framing, never a live node")
			twin.free()
		sample.free()
	check(profiles.size() >= 5, "cutout rewards retain distinct proportions, not uniform plaques")


## Skill chests and boss Key chests are both physical rewards, but only skills
## can appear on a route, even when the board has spent every ordinary surface.
func _check_catalog() -> void:
	check(Mods.surface_payout(Mods.CHEST_ABILITY) == Mods.PAYOUT_SKILLS,
		"an ability surface pays a skill (%s)"
			% Mods.surface_payout(Mods.CHEST_ABILITY))
	check(Mods.SKILL_SURFACES.has(Mods.CHEST_ABILITY), "it is a skill surface")
	check(not Mods.CARD_SURFACES.has(Mods.CHEST_ABILITY),
		"and it owns no shelf of mod cards any more")
	check(not Mods.in_chest_surface("double_nock", Mods.CHEST_ABILITY),
		"an ability-family row is no longer promised as an ability chest")
	var promised := Mods.CHEST_SURFACES.duplicate()
	promised.erase(Mods.CHEST_KEY)
	var spent: Array[String] = []
	for row in Mods.live_rows():
		spent.append(str(row.id))
	var rng := RandomNumberGenerator.new()
	rng.seed = 414
	for elite in [false, true]:
		var repeat := Mods.roll_promise(rng, 1, 0, [{"taken": spent}], elite, promised, false)
		check(repeat.surface == Mods.CHEST_GEAR,
			"an exhausted board repeats payable Gear rather than promising a boss Key: %s" % repeat)
	check(Mods.keeps_promise(Mods.promise(Mods.CHEST_ABILITY, Mods.RARITY_LEGENDARY)),
		"a skill promise is kept at every tier")
	check(AbilityRules.unlockable_ids().size() > 3,
		"the catalog is deeper than one hand (%d)" % AbilityRules.unlockable_ids().size())


func _open_world() -> void:
	var state = root.get_node("PlayerState")
	var warband = root.get_node("Warband")
	var flow = root.get_node("GameFlow")
	meta = root.get_node("Roguelite")
	state.save_path = TEST_STATE
	state.reset(false)
	warband.save_path = TEST_WARBAND
	warband.reset_state()
	meta.save_path = TEST_META
	meta.reset(false)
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
	if game.bodies.size() >= 1:
		body = game.bodies[0]


## The biome opener: floor 1 stands a personal PoE gear chest (gold + supplies + 3 gear offers),
## while skills & passives unlock deliberately via gold at the entry Arcane Lectern.
func _check_first_chest() -> void:
	var contract: Dictionary = run._starter_contract()
	check(str(contract.get("chest", {}).get("payout", "")) == Mods.PAYOUT_GEAR,
		"level one's contract promises a PoE GEAR chest (%s)" % str(contract.get("chest", {})))
	seed(414)
	var start: Dictionary = run.start_run()
	check(bool(start.get("ok", false)), "the portal opens a run: %s" % str(start.get("message", "")))
	# Entry camp stands Peddler + Lectern on floor 1.
	var has_shop := false
	var has_lectern := false
	for prop in run._props:
		var k := Props.prop_kind(prop)
		if k == Props.PEDDLER: has_shop = true
		elif k == Props.LECTERN: has_lectern = true
	check(has_shop and has_lectern, "floor 1 entry camp stands both Peddler and Arcane Lectern")
	var killed: Dictionary = run.admin_kill_all()
	check(bool(killed.get("ok", false)), "the field is emptied")
	run.tick(0.2)
	var f1_skill_chests: Array = run._props.filter(func(p): return Props.prop_kind(p) == "chest" and Props.payload_of(p).get("offer_kind") == "skill")
	check(run.level_cleared and f1_skill_chests.size() == 1 and not run._opened.has("chest"),
		"floor 1 clears with a personal Skill Chest sealing the gate until claimed")
	if not f1_skill_chests.is_empty():
		var f1sc: Node3D = f1_skill_chests[0]
		var f1sc_s := int(f1sc.get_meta("serial"))
		body.teleport_to(f1sc.global_position + Vector3.BACK * 2.0, 0.0)
		run._open_chest(f1sc_s, body)
		check(run._opened.has("chest"), "touching floor 1 Skill Chest immediately unseals the gate")
		check(not bool(run.skip_skill_chest(1, f1sc_s).ok), "floor 1 Skill Chest refuses banking SP")
		var f1_off: Array = run._offers_for(f1sc_s, 1)
		if not f1_off.is_empty():
			run.choose_draft(1, f1sc_s, 0, str(f1_off[0]))
		game.roguelite_hud.close_all()
	check(run._opened.has("chest"), "floor 1 exit gate stays unsealed after claiming Skill Chest")
	check(bool(run.admin_goto_level(5).get("ok", false)), "jumps to milestone floor 5 for the first reward chest")
	check(bool(run.admin_kill_all().get("ok", false)), "floor 5 is emptied")
	run.tick(0.2)
	check(run.level_cleared, "milestone floor 5 clears")
	var chest: Node3D = null
	for prop in run._props:
		var p := Props.payload_of(prop)
		if Props.prop_kind(prop) == "chest" and int(p.get("owner", 0)) == 1 and bool(p.get("unified", false)):
			chest = prop
			break
	check(chest != null, "the milestone floor 5 clear stands one unified personal reward chest")
	if chest == null:
		return
	var serial := int(chest.get_meta("serial"))
	var hud = game.roguelite_hud
	var locator: Control = hud.find_child("ChestLocator", true, false)
	check(is_instance_valid(locator), "the running HUD has a chest locator")
	body.teleport_to(chest.global_position + Vector3.BACK * 2.0, 0.0)
	var gold_before := int(run.gold())
	run._open_chest(serial, body)
	check(int(run.gold()) > gold_before and hud.draft_open(),
		"opening unified chest pays gold and opens Slide 1 (Skill Path)")
	var sk_offers: Array = run._offers_for(serial, 1)
	check(not sk_offers.is_empty(), "Slide 1 deals Skill Path offers")
	var sk_res: Dictionary = run.choose_draft(1, serial, 0, str(sk_offers[0]))
	check(sk_res.get("ok", false) and sk_res.has("next_slide"),
		"claiming Slide 1 advances smoothly to Slide 2 (PoE Gear Drop)")
	var payload: Dictionary = Props.payload_of(chest)
	var offers: Array = run._offers_for(serial, 1)
	check(offers.size() == 3 and payload.get("gear", {}).size() == 3,
		"three rolled PoE gear offers stand in Slide 2 (%d)" % offers.size())
	var pick_idx := 1 if offers.size() > 1 else 0
	var pick := str(offers[pick_idx])
	var award: Dictionary = run.choose_draft(1, serial, pick_idx, pick)
	hud.close_all()
	check(award.get("ok", false) and run.prop_for_serial(serial) == null,
		"claiming the final PoE gear slide spends the unified chest")
	check(run._opened.has("chest"), "claiming the unified chest unseals the forward gate")
	check(not run.admin_give_ability(1, "bone_spear").ok,
		"a crossbow cannot be awarded a staff-only spell, even by the host console")
	check(int(run.keys_earned) == 0, "ordinary floors pay no boss keys")


func _forward(pressed: bool) -> void:
	# The controller reads physical WASD state, not the transient key event.
	var event := InputEventKey.new()
	event.keycode = KEY_W
	event.physical_keycode = KEY_W
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _check_reading(hud, selected: int, message: String) -> void:
	check(hud.draft_highlighted() == selected, message)
	for i in hud.draft_count():
		var plates: Array = hud._draft.exhibits[i].find_children("*", "Sprite3D", true, false)
		check(plates.size() == 1 and plates[0].no_depth_test and plates[0].render_priority > 0
				and plates[0].is_visible_in_tree() == (i == selected),
			message + ": only the inspected specimen has a visible plate drawn over the world")
		var labels: Array = hud._draft.exhibits[i].find_children("*", "Label3D", true, false)
		check(not labels.is_empty(), "a specimen has an inscription to inspect")
		for label: Label3D in labels:
			check(label.no_depth_test and label.render_priority > plates[0].render_priority,
				message + ": the inscription is stamped over its plate and the player")
			check(label.is_visible_in_tree() == (i == selected), message + ": only the inspected inscription is visible")


func _check_cover(hud, point: Vector2) -> void:
	var camera := root.get_camera_3d()
	var cover := StaticBody3D.new()
	cover.collision_layer = 2 # In the draft's cover mask; not landscape for the camera boom.
	cover.collision_mask = 0
	var shape := CollisionShape3D.new()
	var stone := SphereShape3D.new()
	stone.radius = 0.38
	shape.shape = stone
	cover.add_child(shape)
	game.add_child(cover)
	cover.global_position = camera.project_ray_origin(point) + camera.project_ray_normal(point) * 1.1
	await physics_frame
	await physics_frame
	await process_frame
	_check_reading(hud, -1, "moving cover takes the detail away from a stationary reticle")
	_key(KEY_R)
	check(hud.draft_count() > 0, "a covered reticle cannot confirm a stale inspection")
	cover.queue_free()


func _key(code: Key) -> void:
	Aim.key(game, code)


## Run with -- --captured-reward-proof on a focused display and set
## IRONWOOD_DRAFT_PROOF to an absolute output directory. Headless never writes proof.
func _capture_draft(view: String) -> void:
	var folder := OS.get_environment("IRONWOOD_DRAFT_PROOF")
	if folder.is_empty() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(folder)
	var path := folder.path_join(view + ".png")
	check(root.get_texture().get_image().save_png(path) == OK, "saved actual draft view: " + path)


## Pure Gold / Supplies / PoE Gear chests through GearChoiceOverlay:
## equip via keyboard [1]/[2]/[3], quick-sell for exact gold, Esc/retreat cancel,
## and SUPPLY & GOLD CHEST (PAYOUT_HOARD) instant payout without upgrade cards.
func _check_mod_fan() -> void:
	var player = run.players[1]
	var chest: Node3D = run._stand_reward_chest(
		{"surface": "", "tier": Mods.RARITY_RARE, "payout": Mods.PAYOUT_GEAR, "style": "chest", "mult": 1},
		1, run.stage.reward_point(0, 1, 4.5))
	if not is_instance_valid(chest):
		check(false, "the PoE gear chest stands")
		return
	var serial := int(chest.get_meta("serial"))
	var hud = game.roguelite_hud
	var forward: Vector3 = game.controller.view_forward()
	body.global_position = chest.global_position - forward * 1.4
	game.controller.camera_rig.follow(body, true)
	run._open_chest(serial, body)
	var offers: Array = run._offers_for(serial, 1).duplicate()
	check(offers.size() == 3 and hud.draft_open(), "PoE gear chest opens GearChoiceOverlay with 3 offers")
	# Escape closes the overlay while leaving the chest standing on the floor.
	hud.close_top()
	check(not hud.draft_open() and run.prop_for_serial(serial) == chest,
		"Escape closes GearChoiceOverlay without spending the chest")
	# Reopen and quick-sell offer 0 for exact gold value.
	run._open_chest(serial, body)
	check(hud.draft_open(), "reopening chest restores GearChoiceOverlay")
	var payload := Props.payload_of(chest)
	var sell_uid := str(offers[0])
	var gold_before := int(run.gold())
	var expected_sell: int = preload("res://scripts/roguelite/gear_stats.gd").sell_price(payload.gear[sell_uid])
	var sold: Dictionary = run.sell_chest_offer(1, serial, 0, sell_uid)
	hud.close_all()
	check(sold.get("ok", false) and int(run.gold()) == gold_before + expected_sell
		and run.prop_for_serial(serial) == null,
		"quick-selling a chest offer pays exact gold and consumes the chest")
	# Supply & Gold Hoard chest pays elevated gold + bandages + potions immediately with no upgrade cards.
	var hoard: Node3D = run._stand_reward_chest(
		{"surface": "", "tier": Mods.RARITY_UNCOMMON, "payout": Mods.PAYOUT_HOARD, "style": "chest", "mult": 1},
		1, run.stage.reward_point(0, 1, 6.5))
	check(is_instance_valid(hoard), "Supply & Gold Hoard chest stands")
	if is_instance_valid(hoard):
		var h_serial := int(hoard.get_meta("serial"))
		var g_before := int(run.gold())
		var b_before := int(game.warband.supply_count("bandage"))
		var p_before := int(game.warband.supply_count("potion"))
		body.global_position = hoard.global_position - forward * 1.2
		run._open_chest(h_serial, body)
		check(run.prop_for_serial(h_serial) == null and not hud.draft_open()
			and int(run.gold()) > g_before and int(game.warband.supply_count("bandage")) > b_before
			and int(game.warband.supply_count("potion")) > p_before,
			"Supply & Gold Hoard chest pays gold, bandages and potions immediately without upgrade cards")


func _face_ready(index: int) -> bool:
	var aimed := await Aim.aim(game, index)
	check(aimed, "a real camera can bring reward %d under the reticle" % index)
	return aimed


## Kill caches belong to each human, including a peer that arrived mid-run.
func _check_kill_cache() -> void:
	if game == null or game.controller == null or body == null:
		check(false, "the world stands a body for the party check")
		return
	var id := int(game.warband.enlist_player("Chest guest"))
	var guest_body = game.controller.spawn_player(2, id, body.global_position + Vector3.RIGHT * 2.0, true)
	run.peer_field_ready(2)
	var guest_run = run.player_of_peer(2)
	check(run.player_peers().size() == 2,
		"the run sees two souls in the party (%s)" % str(run.player_peers()))
	var at: Vector3 = (guest_body as Node3D).global_position + Vector3(1.0, 0.0, 0.0)
	var props_before: int = run._props.size()
	run._spawn_wild_chest(at)
	var caches: Array = []
	for prop in run._props:
		if is_instance_valid(prop) and str(Props.payload_of(prop).get("style", "")) == "mini":
			caches.append(prop)
	check(caches.size() == 2, "a kill's cache stands a box a soul (%d)" % caches.size())
	var owners: Array = []
	var guest_box: Node3D = null
	for cache in caches:
		var owner := int(Props.payload_of(cache).get("owner", 0))
		owners.append(owner)
		if owner == 2:
			guest_box = cache
	check(owners.has(1) and owners.has(2),
		"each carrying its own soul's name (%s)" % str(owners))
	if guest_box != null:
		var serial := int(guest_box.get_meta("serial"))
		guest_body.global_position = guest_box.global_position + Vector3.BACK
		run._open_chest(serial, guest_body)
		var g_offers: Array = run._offers_for(serial, 2)
		if not g_offers.is_empty():
			run.choose_draft(2, serial, 0, str(g_offers[0]))
		check(not run._props_by_serial.has(serial),
			"the guest's cache is spent on the guest's own press")
		check(run._props.size() == props_before + 1,
			"and the host's own box is still waiting for the host (%d of %d)"
				% [run._props.size(), props_before + 2])
	# Put the field back the way every check behind this one expects it.
	for prop in run._props.duplicate():
		if is_instance_valid(prop) and str(Props.payload_of(prop).get("style", "")) == "mini":
			run._props.erase(prop)
			run._props_by_serial.erase(int(prop.get_meta("serial", 0)))
			prop.queue_free()
	_check_limited_skill_deals(guest_run)
	run.peer_departed(2)
	game.controller.remove_player(2)


## Personal co-op gear chests stay isolated across unlike weapons and peers.
func _check_limited_skill_deals(guest: RunPlayer) -> void:
	run.admin_give_weapon(guest.peer_id, "staff_fire")
	run.admin_stand_chests()
	var host_boxes := 0
	var guest_boxes := 0
	var guest_chest: Node3D = null
	for serial: int in run._owed_chests:
		var box_p := Props.payload_of(run.prop_for_serial(serial))
		if not bool(box_p.get("unified", false)):
			continue
		if int(run._owed_chests[serial]) == 1:
			host_boxes += 1
		elif int(run._owed_chests[serial]) == 2:
			guest_boxes += 1
			guest_chest = run.prop_for_serial(serial)
	check(host_boxes == 1 and guest_boxes == 1 and guest_chest != null,
		"each player receives one unified personal chest on re-deal")
	if guest_chest != null:
		var serial := int(guest_chest.get_meta("serial"))
		guest.body.global_position = guest_chest.global_position
		run._open_chest(serial, guest.body)
		var g_offers: Array = run._offers_for(serial, 2)
		check(g_offers.size() == 3, "late guest gets three personal offers on Slide 1")
		check(not run.choose_draft(1, serial, 0, str(g_offers[0])).ok,
			"host cannot steal the guest's open unified chest")


## Act transition offers 2 branching unvisited biome portals with PoE gear chests.
func _check_gate_promise() -> void:
	var contracts: Array = run._gate_contracts(DirectorScript.LEVELS_PER_ISLAND + 1)
	check(contracts.size() == 2 and contracts[0].biome != contracts[1].biome
		and not run.visited_biomes.has(contracts[0].biome) and not run.visited_biomes.has(contracts[1].biome),
		"two distinct unvisited biome transitions stand after act 1")
	check(str(contracts[0].chest.get("payout", "")) == Mods.PAYOUT_GEAR,
		"the biome transition promises a PoE gear chest")
	check(int(contracts[0].chest.get("mult", 1)) == 1, "the biome transition does not double the primary promise")
	for floor_number in [4, 7, 14, 17, 24]:
		var board: Array = run._gate_contracts(floor_number)
		var forward: Array = board.filter(func(c): return not bool(c.get("blood_arena", false)) and not bool(c.get("optional", false)))
		check(forward.size() == 1 and str(forward[0].chest.get("payout", "")) == Mods.PAYOUT_GEAR,
			"floor %d stands one single forward gear gate" % floor_number)


## Skill Points unlock nodes via Skill Chests / Tree Viewer (never gold, no refunds).
func _check_rank_up() -> void:
	var player = run.players[1]
	run._earn_gold(1500, player)
	check(not run.lectern_buy(1, "fireball").get("ok", false),
		"gold cannot buy undiscovered skill nodes")
	player.grant_skill_points(4)
	var buy_fb: Dictionary = player.discover_and_grant_node("fireball")
	check(buy_fb.get("ok", false) and player.effective_skill_level("fireball") >= 1,
		"discovering Fireball via Skill Chest / SP unlocks rank 1")
	check(not player.discover_and_grant_node("meteor").get("ok", false),
		"Meteor stays locked until Flame Nova, Fire Ray, and 6 Pyromancy points are unlocked")
	for _s in 2:
		player.discover_and_grant_node("pyro_spark")
	check(player.discover_and_grant_node("fire_nova").get("ok", false)
		and player.discover_and_grant_node("fire_ray").get("ok", false),
		"learning Flame Nova and Fire Ray with 3 Pyromancy points succeeds")
	player.discover_and_grant_node("pyro_spark")
	check(player.discover_and_grant_node("meteor").get("ok", false),
		"learning Flame Nova + Fire Ray + 6 Pyromancy points unlocks Meteor with Skill Points")
	check(not run.lectern_refund(1, "meteor").get("ok", false),
		"skill tree choices are permanent (no gold refunds)")


## Closing a run relinquishes all Lectern ranks and weapon pieces; a fresh run starts clean.
func _check_exhausted() -> void:
	var player = run.players[1]
	check(not player.lectern_ranks.is_empty(), "current run holds earned Lectern ranks")
	run._close_run()
	check(body.roguelite == null and run.players.is_empty(), "the completed run relinquishes all ranks")
	check(run.start_run().ok and run.players[1].lectern_ranks.is_empty() and run.players[1].ability_levels.is_empty(),
		"a fresh run starts with zero inherited ranks")


func _chest(surface: String, owner: int = 1) -> Node3D:
	for prop in run._props:
		if is_instance_valid(prop) and Props.prop_kind(prop) == "chest":
			var payload := Props.payload_of(prop)
			if payload.get("surface", "") == surface and payload.get("owner") == owner:
				return prop
	return null
