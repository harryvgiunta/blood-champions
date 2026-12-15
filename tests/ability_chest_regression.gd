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


## The biome opener: earn a skill and a Damage card through their own lids.
func _check_first_chest() -> void:
	var contract: Dictionary = run._starter_contract()
	check(str(contract.get("chest", {}).get("surface", "")) == Mods.CHEST_ABILITY,
		"level one's contract promises an ABILITY chest (%s)"
			% str(contract.get("chest", {}).get("surface", "")))
	check(str(contract.get("chest", {}).get("tier", "")) == Mods.RARITY_COMMON,
		"of commons")
	# The two fixed shoulder approaches test real occlusion; do not reroll the
	# surrounding scenery and dead wave on every rehearsal of the same views.
	seed(414)
	var start: Dictionary = run.start_run()
	check(bool(start.get("ok", false)), "the portal opens a run: %s"
		% str(start.get("message", "")))
	# Clearing the wave stands both personal rewards.
	var killed: Dictionary = run.admin_kill_all()
	check(bool(killed.get("ok", false)), "the field is emptied")
	run.tick(0.2)
	check(run.level_cleared, "the level clears")
	var chest := _chest(Mods.CHEST_ABILITY)
	var damage := _chest(Mods.CHEST_DAMAGE)
	check(chest != null and damage != null, "the clear stands personal Ability and Damage chests")
	if chest == null or damage == null:
		return
	var payload: Dictionary = Props.payload_of(chest)
	check(str(payload.get("surface", "")) == Mods.CHEST_ABILITY,
		"and it is the promised ABILITY chest (%s)" % str(payload.get("surface", "")))
	check(str(payload.get("payout", "")) == Mods.PAYOUT_SKILLS, "paying a skill")
	check(str(payload.get("offer_kind", "")) == "skill", "dealt as a skill draft")
	check(str(payload.get("label", "")).begins_with("ABILITY"),
		"the lid says what it is (%s)" % str(payload.get("label", "")))
	var serial := int(chest.get_meta("serial"))
	var offers: Array = run._offers_for(serial, 1)
	check(offers.size() == 3, "three skills stand on the lid (%d)" % offers.size())
	var player = run.players.get(1)
	check(offers.front() == AbilityRules.primary_starter(body.rig) and player.ability_level(offers.back()) == 0,
		"the opener shows an upgrade to the starter and a discovery")
	var seen := {}
	for raw in offers:
		var definition: Dictionary = AbilityRules.by_id(str(raw))
		check(not definition.is_empty(), "an offer is a skill (%s)" % str(raw))
		check(player.can_gain_ability(str(raw)), "every offer can grant a new rank: %s" % raw)
		check(not seen.has(raw), "the opening hand never repeats a skill: %s" % raw)
		seen[raw] = true
		check(player.fits_carried_gear(definition), "every opening offer fits the weapon in hand: %s" % raw)
	# The first approach starts out of reach, with the lid behind the camera.
	var hud = game.roguelite_hud
	var rig = game.controller.camera_rig
	# Approach from the Ability side so it is the nearer of the two real lids.
	var forward := damage.global_position - chest.global_position
	forward.y = 0.0
	forward = forward.normalized()
	if is_instance_valid(game.tips):
		game.tips.hide()
	if captured_proof:
		# Engage exactly as a player does. Do not forge armed/focus or take
		# capture away from another window. The real frame loop owns the mode.
		Aim.click(game, true)
		Aim.click(game, false)
		await create_timer(0.45).timeout
		check(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "engagement captured the active window")
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			return
	else:
		Aim.PointerGate.preview_aim = true
	body.rig.melee_started.connect(func(_hand): swings += 1)
	var locator: Control = hud.find_child("ChestLocator", true, false)
	if not is_instance_valid(locator):
		check(false, "the running HUD has a chest locator")
		return
	var yaw := atan2(-forward.x, -forward.z)
	var stand: Vector3 = chest.global_position - forward * 9.0
	body.teleport_to(stand, yaw)
	rig.follow(body, true)
	Aim.face(game, yaw + PI, 0.12)
	await create_timer(0.35).timeout
	check(rig.camera.is_position_behind(chest.global_position) and locator.is_visible_in_tree()
		and locator.get("target_serial") == serial, "the visible locator points to the chest behind the soul")
	await _capture_draft("01-locator-behind")
	Aim.face(game, yaw, 0.12)
	_forward(true)
	var walk_until := Time.get_ticks_msec() + 5000
	while body.global_position.distance_to(chest.global_position) > 2.65 and Time.get_ticks_msec() < walk_until:
		await physics_frame
	_forward(false)
	await create_timer(0.2).timeout
	check(body.global_position.distance_to(stand) > 3.0 and run._local_prop(body, false) == chest
		and game.hud._prompt_label.is_visible_in_tree() and "OPEN" in game.prompt_text(),
		"walking toward the indicated chest reveals its R prompt")
	await _capture_draft("02-open-prompt")
	var pick_index := offers.size() - 1
	var pick := str(offers[pick_index])
	for visit in 2:
		if visit == 1:
			_key(KEY_X)
			Aim.face(game, yaw, 0.12)
			# Re-open from the far lateral approach: an outer solid that merely
			# clamps to a viewport edge will never meet this shoulder's ray.
			body.teleport_to(chest.global_position + forward.cross(Vector3.UP) * (2.7 * int(rig.side)) + forward * 0.15, yaw)
			rig.follow(body, true)
		_key(KEY_R)
		check(hud.draft_count() == offers.size(), "one world specimen for each dealt skill")
		await create_timer(0.75).timeout
		check(not hud.open_panels() and game.controller.input_enabled, "a draft is not a pointer menu")
		check(game.hud._reticle.is_visible_in_tree() and not locator.is_visible_in_tree(),
			"opening R did not choose: gameplay reticle still up; locator yields to the hand")
		if captured_proof:
			check(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "a world choice never releases capture")
		if not await _face_ready(0):
			return
		_check_reading(hud, 0, "the first skill lies under the aiming reticle")
		await _capture_draft("ability-%s" % ("right" if int(rig.side) > 0 else "left"))
		if visit == 0:
			var side: int = rig.side
			_key(KEY_X)
			check(rig.side == -side and hud.draft_count() == offers.size(), "the eye can swap shoulders during a draft")
			if not await _face_ready(pick_index):
				return
			_key(KEY_X)
			if not await _face_ready(0):
				return
			_key(KEY_RIGHT)
			_key(KEY_ENTER)
			_check_reading(hud, 0, "old menu shortcuts neither cycle nor pay a world reward")
			Aim.click(game, true)
			Aim.turn(game, PI * 0.72, 0.0)
			await process_frame
			await process_frame
			_check_reading(hud, -1, "turning away clears all detail while capture stays held")
			await _capture_draft("ability-no-focus")
			Aim.click(game, false)
			Aim.click(game, true)
			Aim.click(game, false)
			_key(KEY_R)
			check(hud.draft_count() == offers.size(), "neither confirmation chooses empty air")
			if not await _face_ready(0):
				return
			Aim.click(game, true)
			Aim.key_edge(game, KEY_R, false)
			check(hud.draft_count() == offers.size(), "R release cannot finish a mouse press")
			if not await _face_ready(1):
				return
			if not await _face_ready(0):
				return
			Aim.click(game, false)
			check(hud.draft_count() == offers.size(), "returning to a lost press cannot confirm it")
			await _check_cover(hud, root.get_visible_rect().get_center())
			var equipped_before := str(player.weapon_id)
			if not await _face_ready(0):
				return
			Aim.click(game, true)
			_key(KEY_ESCAPE)
			Aim.click(game, false)
			check(hud.draft_count() == 0 and run.prop_for_serial(serial) == chest and player.weapon_id == equipped_before,
				"cancel leaves the box and held weapon unchanged")
		else:
			if not await _face_ready(pick_index):
				return
			_check_reading(hud, pick_index, "the far outer reward is under the centre ray")
			await _capture_draft("03-outer-reward")
			var level_before := int(player.ability_level(pick))
			var swings_before := swings
			Aim.click(game, true)
			check(hud.draft_count() == offers.size() and not game.controller._attack_held and swings == swings_before,
				"the confirm press is not an attack, a draw, or an early pick")
			Aim.click(game, false)
			check(hud.draft_count() == 0 and not game.controller._attack_held and swings == swings_before
				and player.ability_level(pick) == level_before + 1,
				"the release spends exactly one pick and no attack")
	await create_timer(0.4).timeout
	var damage_serial := int(damage.get_meta("serial"))
	check(run.prop_for_serial(serial) == null and locator.is_visible_in_tree()
		and locator.get("target_serial") == damage_serial and not run._opened.has("chest"),
		"collecting Ability leaves the locator on Damage and the gates sealed")
	var damage_payload := Props.payload_of(damage)
	check(damage_payload.get("payout") == Mods.PAYOUT_CARDS and damage_payload.get("tier") == Mods.RARITY_COMMON,
		"the bonus Damage chest pays common cards")
	var cards: Array = run._offers_for(damage_serial, 1)
	check(cards.count("level_up_skill") == 1, "the opening Damage hand includes one shared F/G level")
	for card in cards:
		check(Mods.in_chest_surface(card, Mods.CHEST_DAMAGE) and Mods.rarity_of(card) == Mods.RARITY_COMMON,
			"each bonus offer is a common Damage card: %s" % card)
	body.teleport_to(damage.global_position - forward * 1.8, yaw)
	Aim.face(game, yaw, 0.12)
	rig.follow(body, true)
	_key(KEY_R)
	check(cards.size() == 3 and hud.draft_count() == cards.size(), "the Damage lid shows its three dealt cards")
	if not await _face_ready(0):
		return
	_check_reading(hud, 0, "the first Damage card lies under the aiming reticle")
	var level_card := cards.find("level_up_skill")
	if level_card < 0 or not await _face_ready(level_card): return
	await _capture_draft("03-skill-level")
	var level_before := DirectorScript.SkillRules.level(body)
	_key(KEY_R)
	await create_timer(0.4).timeout
	check(DirectorScript.SkillRules.level(body) == level_before + 1 and run.prop_for_serial(damage_serial) == null
		and not locator.is_visible_in_tree(), "taking the Damage card spends the final chest and clears the locator")
	await _capture_draft("04-collected")
	_key(KEY_ESCAPE)
	await process_frame
	await process_frame
	check(game.menu.is_open() and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "the manual campaign menu still releases the pointer")
	if captured_proof:
		check(not game.hud._reticle.is_visible_in_tree(), "the pointer menu, unlike the world draft, hides the reticle")
	# Unlike a world reward, RESUME is a real pointer-operated GUI button.
	var resume: Button = game.menu.action_buttons()["resume"]
	var menu_swings := swings
	for down in [true, false]:
		var press := InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.pressed = down
		press.position = resume.get_global_rect().get_center()
		root.push_input(press, true)
	await process_frame
	await process_frame
	check(not game.menu.is_open() and game.controller.input_enabled and swings == menu_swings and not game.controller._attack_held,
		"a real menu button resumes the game without attacking")
	if captured_proof:
		check(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "the engaged player resumes captured look")
	check(player.ability_levels.has(pick), "the chosen technique is now owned: " + pick)
	check(not run.admin_give_ability(1, "bone_spear").ok,
		"a crossbow cannot be awarded a staff-only spell, even by the host console")
	check(run._opened.has(serial), "the box is spent on the pick")
	check(run._opened.has("chest"), "collecting both owed rewards unseals the gates")
	check(player.packed_armor.is_empty() and player.armor.is_empty(), "an ability chest pays no armour")
	check(int(run.keys_earned) == 0, "and no keys")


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


## Actual oversized and single-offer deals: Big Chests adds leaves; Faulty
## Chests stands one unchosen leaf in a new box. No fabricated offer arrays.
func _check_mod_fan() -> void:
	var player = run.players[1]
	player.take_mod("big_chests")
	player.take_mod("big_chests")
	player.take_mod("faulty_chests")
	run.active_contract["chest"]["surface"] = Mods.CHEST_ATTACK
	run.admin_stand_chests()
	var chest := _chest(Mods.CHEST_ATTACK)
	if not is_instance_valid(chest):
		check(false, "the upgraded box stands")
		return
	var serial := int(chest.get_meta("serial"))
	var hud = game.roguelite_hud
	var forward: Vector3 = game.controller.view_forward()
	body.global_position = chest.global_position - forward * 1.8
	game.controller.camera_rig.follow(body, true)
	_key(KEY_R)
	var offers: Array = run._offers_for(serial, 1).duplicate()
	check(offers.size() > 3 and hud.draft_count() == offers.size(), "Big Chests shows its whole hand")
	if not await _face_ready(offers.size() - 1):
		return
	# Another grant caps the highlighted row after the lid rose. The refusal
	# must keep the surviving ID/index mapping on this very chest.
	var stale := str(offers[0])
	if not await _face_ready(0):
		return
	# Aim inspected the solid itself, not the plate underneath it.
	_check_reading(hud, 0, "the larger mod hand exposes just one inscription")
	await _capture_draft("mod-oversized")
	player.engine.add_mod(stale, Mods.max_stacks(stale))
	_key(KEY_R)
	var legal: Array = run._offers_for(serial, 1)
	check(run.prop_for_serial(serial) == chest and not legal.has(stale) and legal.size() > 0
		and hud.draft_count() == legal.size(), "a stale pick re-deals the legal alternatives without paying")
	if legal.is_empty() or not await _face_ready(legal.size() - 1):
		return
	var chosen := str(legal.back())
	var before := int(player.engine.stacks_of(chosen))
	_key(KEY_R)
	check(int(player.engine.stacks_of(chosen)) == before + 1 and hud.draft_count() == 0,
		"the last real option is paid by aiming and confirming after a re-deal")
	chest = _chest("") # The Faulty Chests leftover has no surface; Damage is still owed.
	if not is_instance_valid(chest):
		check(false, "Faulty Chests leaves an unchosen option on the ground")
		return
	serial = int(chest.get_meta("serial"))
	body.global_position = chest.global_position - forward
	game.controller.camera_rig.follow(body, true)
	_key(KEY_R)
	check(hud.draft_count() == 1, "a one-off is still a world specimen")
	body.global_position -= forward * (run.INTERACT_REACH + 1.5)
	await process_frame
	await process_frame
	check(not hud.draft_open() and run.prop_for_serial(serial) == chest, "retreat leaves the lone reward untouched")
	body.global_position = chest.global_position - forward
	game.controller.camera_rig.follow(body, true)
	_key(KEY_R)
	if not await _face_ready(0):
		return
	Aim.click(game, true)
	_key(KEY_ESCAPE)
	Aim.click(game, false)
	check(not hud.draft_open() and not game.menu.is_open() and run.prop_for_serial(serial) == chest,
		"Escape during a press leaves the box without opening a second menu")
	_key(KEY_R)
	if not await _face_ready(0):
		return
	Aim.click(game, true)
	root.focus_exited.emit() # The window signal the draft actually subscribes to.
	Aim.click(game, false)
	check(not hud.draft_open() and run.prop_for_serial(serial) == chest, "losing focus cancels a held pick")
	_key(KEY_R)
	if not await _face_ready(0):
		return
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_A
	pad.pressed = true
	root.push_input(pad, true)
	pad.pressed = false
	root.push_input(pad, true)
	check(run.prop_for_serial(serial) == null and hud.draft_count() == 0,
		"gamepad confirmation spends the reopened single-offer chest")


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
		run._open_chest(serial, guest_body)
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


## Exhaust every eligible row except one on each of two unlike weapons. The
## host may not use the other player's rank or weapon to pad a short hand.
func _check_limited_skill_deals(guest: RunPlayer) -> void:
	var host: RunPlayer = run.players[1]
	var saved := host.ability_levels.duplicate()
	run.admin_give_weapon(guest.peer_id, "staff_fire")
	for id in AbilityRules.catalog_ids():
		if id != "triple_volley" and host.can_gain_ability(id):
			host.ability_levels[id] = AbilityRules.MAX_PROC_LEVEL
		if id != "bone_spear" and guest.can_gain_ability(id):
			guest.ability_levels[id] = AbilityRules.MAX_PROC_LEVEL
	var floor_before := int(run.level)
	for number in range(1, DirectorScript.FINAL_LEVEL + 1):
		run.level = number
		check(run._ability_offers(1) == ["triple_volley"], "short bow draft at floor %d" % number)
		check(run._ability_offers(2) == ["bone_spear"], "short staff draft at floor %d" % number)
	run.level = floor_before
	run.active_contract.chest.surface = Mods.CHEST_ABILITY
	run.admin_stand_chests()
	var chest := _chest(Mods.CHEST_ABILITY, 2)
	check(chest != null and _chest(Mods.CHEST_DAMAGE, 2) != null,
		"the late guest gets their own Ability and Damage chests on the next deal")
	if chest != null:
		var serial := int(chest.get_meta("serial"))
		guest.body.global_position = chest.global_position
		run._open_chest(serial, guest.body)
		run.admin_give_weapon(guest.peer_id, "bow_long")
		check(not run.choose_draft(2, serial, 0, "bone_spear").ok and not guest.ability_levels.has("bone_spear"),
			"replacing the staff before confirming cannot grant the obsolete spell")
	host.ability_levels = saved


## The single Cave transition promises its opening chest with no detour or trial.
func _check_gate_promise() -> void:
	var contracts: Array = run._gate_contracts(DirectorScript.LEVELS_PER_ISLAND + 1)
	check(contracts.size() == 1 and contracts[0].biome == "caves", "one Cave transition stands")
	var surfaces: Dictionary = {}
	var texts: Dictionary = {}
	for contract in contracts:
		var chest: Dictionary = (contract as Dictionary).get("chest", {})
		surfaces[str(chest.get("surface", ""))] = true
		texts[str((contract as Dictionary).get("label", ""))] = true
	check(surfaces.size() == 1 and surfaces.has(Mods.CHEST_ABILITY),
		"every door into a new island promises an ABILITY chest (%s)"
			% str(surfaces.keys()))
	var labelled := 0
	for label in texts:
		if "ABILITY" in str(label):
			labelled += 1
	check(labelled == texts.size(),
		"and every one says so on its lintel (%s)" % str(texts.keys()))
	# The transition is not a double trial or a Blood Pit opportunity.
	var doubled := 0
	for contract in contracts:
		var chest: Dictionary = (contract as Dictionary).get("chest", {})
		if int(chest.get("mult", 1)) > 1:
			doubled += 1
	check(doubled == 0, "the Cave transition does not double the primary promise")
	var saved_seed: int = run.run_seed
	for sample in 12:
		run.run_seed = 417 + sample
		for floor_number in [4, 7, 14, 17, 24, 27]:
			var board: Array = run._gate_contracts(floor_number)
			var ability := board.filter(func(gate): return gate.chest.surface == Mods.CHEST_ABILITY)
			check(board.size() == 3 and ability.size() == 1 and Mods.keeps_promise(ability.front().chest),
				"one payable Ability route alongside two alternatives after a market: %d" % floor_number)
	run.run_seed = saved_seed
	var player = run.players[1]
	var hand: Array = run._ability_offers(1)
	check(hand.size() == 3 and player.ability_level(hand[0]) > 0 and player.ability_level(hand[1]) > 0
		and hand[0] != hand[1] and player.ability_level(hand[2]) == 0,
		"after learning a second technique the next Ability chest offers both rank-ups and a new technique")


## Leave one eligible owned skill; a real re-deal must upgrade it instead of
## padding the hand with a different class or treating ownership as exhaustion.
func _check_rank_up() -> void:
	var player = run.players[1]
	var saved: Dictionary = player.ability_levels.duplicate()
	var chosen := str(player.ability_levels.keys()[0])
	for id in AbilityRules.catalog_ids():
		if id != chosen and player.can_gain_ability(id):
			player.ability_levels[id] = AbilityRules.MAX_PROC_LEVEL
	var before := int(player.ability_level(chosen))
	check(run.admin_stand_chests(false).ok, "a repeat ability reward stands")
	var chest := _chest(Mods.CHEST_ABILITY)
	check(chest != null and _chest(Mods.CHEST_DAMAGE) != null, "the re-deal stands both opening rewards")
	if chest == null:
		return
	var serial := int(chest.get_meta("serial"))
	check(run._offers_for(serial, 1) == [chosen], "one usable rank-up, with no filler")
	body.global_position = chest.global_position
	run._open_chest(serial, body)
	var award: Dictionary = run.choose_draft(1, serial, 0, chosen)
	check(award.ok and int(player.ability_level(chosen)) == before + 1,
		"taking the same skill increases its rank exactly once")
	check(AbilityRules.proc_power(chosen, before + 1) > AbilityRules.proc_power(chosen, before)
		or AbilityRules.proc_chance(chosen, before + 1) > AbilityRules.proc_chance(chosen, before),
		"the new rank improves the actual attack formula")
	check(not run.choose_draft(1, serial, 0, chosen).ok, "replaying the spent choice is refused")
	game.roguelite_hud.close_all()
	player.ability_levels = saved


## A run that has paid every skill is promised a card chest - a box that could
## pay nothing is not a promise - and the next run opens with the whole catalog
## again, because the set is the run's and never the player's.
func _check_exhausted() -> void:
	var player = run.players[1]
	for id in AbilityRules.catalog_ids():
		if player.can_gain_ability(id):
			player.ability_levels[id] = AbilityRules.MAX_PROC_LEVEL
	check(not run._ability_promise_available(),
		"with every skill paid this run there is none left to promise")
	var contract: Dictionary = run._starter_contract()
	check(str(contract.get("chest", {}).get("surface", "")) != Mods.CHEST_ABILITY,
		"so level one's contract falls back to a card chest (%s)"
			% str(contract.get("chest", {}).get("surface", "")))
	check(str(contract.get("chest", {}).get("surface", "")) == Mods.CHEST_ATTACK,
		"the teaching Attack chest")
	var gates: Array = run._gate_contracts(DirectorScript.LEVELS_PER_ISLAND + 1)
	var still_ability := 0
	for gate in gates:
		var chest: Dictionary = (gate as Dictionary).get("chest", {})
		if str(chest.get("surface", "")) == Mods.CHEST_ABILITY:
			still_ability += 1
	check(still_ability == 0,
		"and no door into a new island promises one (%d)" % still_ability)
	check(not run._gate_contracts(4).any(func(gate): return gate.chest.surface == Mods.CHEST_ABILITY),
		"after a market the board also skips abilities at cap")
	player.engine.add_mod("level_up_skill", Mods.max_stacks("level_up_skill"))
	var hand: Array = run._chest_offers(Mods.CHEST_DAMAGE, Mods.RARITY_COMMON)[1]
	check(not hand.has("level_up_skill") and not hand.is_empty(), "capped F/G skills leave room for other damage cards")
	run._close_run()
	check(body.roguelite == null and run.players.is_empty(), "the completed run relinquishes all ranks")
	check(run.start_run().ok and run.players[1].ability_levels.is_empty(), "a fresh run has no inherited ranks")
	check(run._ability_promise_available(), "the new run can earn abilities again")


func _chest(surface: String, owner: int = 1) -> Node3D:
	for prop in run._props:
		if is_instance_valid(prop) and Props.prop_kind(prop) == "chest":
			var payload := Props.payload_of(prop)
			if payload.get("surface", "") == surface and payload.get("owner") == owner:
				return prop
	return null
