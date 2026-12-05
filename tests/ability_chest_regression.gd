extends SceneTree
## ABILITY chests: a skill is gated by a chest, not by a key.
##
## What this owns: that the `ability` surface pays skills (`PAYOUT_SKILLS`, never
## the mod pool) and is the rarest promise beside the key; that level one's chest
## is the island's first ABILITY chest; that its box lays out three skills the run
## has not opened, at least one of them one the body can perform with the pair it
## is wearing; that the pick is the run's - on a key whatever the hands hold, drawn
## by the bar only while the carried pair fits it, and gone from the player's ledger
## entirely - and that the set clears when the run ends; that a gate into a new
## island promises an ABILITY chest whatever trial it prices; that a re-stood box
## never offers a skill this run has already paid; and that a run which paid them
## all is promised a card chest instead of a box that would pay nothing.

const WORLD := "res://scenes/warband_world.tscn"
const TEST_STATE := "user://ability_chest_state.json"
const TEST_WARBAND := "user://ability_chest_warband.json"
const TEST_META := "user://ability_chest_meta.json"

const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const Specimen = preload("res://scripts/roguelite/reward_specimen.gd")
const DirectorScript = preload("res://scripts/roguelite/run_director.gd")
const State = preload("res://scripts/player_state.gd")
const PlayerScript = preload("res://scripts/roguelite/run_player.gd")
const ActorScript = preload("res://scripts/warband/warband_body.gd")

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
	await _check_first_chest()
	_check_kill_cache()
	_check_gate_promise()
	_check_no_repeat()
	await _check_mod_fan()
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
	for pair: Array in [["skill", "triple_volley"], ["skill", "shield_slam"], ["mod", "broadhead"],
			["mod", "rich_ground"], ["skill", "ember_ward"], ["skill", "charge"], ["mod", "sticky_charge"],
			["mod", "ring_of_precision"], ["mod", "field_dressing"], ["fortune", ""]]:
		var sample := Specimen.build(pair[1], pair[0], Mods.RARITY_COMMON)
		var field_kind: String = {"rich_ground": "guild_cache", "ember_ward": "breach_seal",
			"charge": "wind_font", "sticky_charge": "powder_keg"}.get(pair[1], "")
		if not field_kind.is_empty():
			var bodies := sample.find_children("*", "MeshInstance3D", true, false)
			check(bodies.size() == 1 and bodies[0].mesh == Specimen.FieldArt.specimen_mesh(field_kind),
				"the offer keeps its authored field mesh, never a live vessel or sealed fallback: " + field_kind)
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
	check(profiles.size() >= 5, "the shaft, volley, board, bandage, ring and sealed fortune have distinct profiles")


## The catalog's half: the surface, its payout, its rarity next to the key's, and
## the fact that it no longer owns a shelf of mod cards.
func _check_catalog() -> void:
	check(Mods.surface_payout(Mods.CHEST_ABILITY) == Mods.PAYOUT_SKILLS,
		"an ability surface pays a skill (%s)"
			% Mods.surface_payout(Mods.CHEST_ABILITY))
	check(Mods.SKILL_SURFACES.has(Mods.CHEST_ABILITY), "it is a skill surface")
	check(not Mods.CARD_SURFACES.has(Mods.CHEST_ABILITY),
		"and it owns no shelf of mod cards any more")
	check(not Mods.in_chest_surface("double_nock", Mods.CHEST_ABILITY),
		"an ability-family row is no longer promised as an ability chest")
	var key_weight := float(Mods.CHEST_SURFACE_WEIGHT.get(Mods.CHEST_KEY, 1.0))
	var ability_weight := float(Mods.CHEST_SURFACE_WEIGHT.get(Mods.CHEST_ABILITY, 1.0))
	check(ability_weight < 1.0,
		"an ability promise is rare on the board (%0.2f)" % ability_weight)
	check(is_equal_approx(ability_weight, key_weight),
		"as rare as the key's (%0.2f vs %0.2f)" % [ability_weight, key_weight])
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


## Level one's chest: the island's first ABILITY chest, three skills, one taken.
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
	# The wave is killed outright and the level clears, which stands the box.
	var killed: Dictionary = run.admin_kill_all()
	check(bool(killed.get("ok", false)), "the field is emptied")
	run.tick(0.2)
	check(run.level_cleared, "the level clears")
	var chest = _chest()
	check(chest != null, "the clear stands the level's box")
	if chest == null:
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
	var worn_main: Dictionary = State.ITEMS.get(str(player.ranged_id), {})
	var worn_off: Dictionary = State.ITEMS.get(str(player.melee_id), {})
	var fitting := 0
	for raw in offers:
		var definition: Dictionary = AbilityRules.by_id(str(raw))
		check(not definition.is_empty(), "an offer is a skill (%s)" % str(raw))
		check(not AbilityRules.is_automatic(str(raw)),
			"never a starter or a consumable (%s)" % str(raw))
		check(not _run_has(str(raw)),
			"and never one this run has already paid (%s)" % str(raw))
		if AbilityRules.fits_gear(definition, worn_main, worn_off):
			fitting += 1
	check(fitting >= 1,
		"at least one fits the pair the body is wearing (%d of %d)"
			% [fitting, offers.size()])
	# Walk up on each side of the orbit. Keep the source near the viewport
	# edge; no Control rect, assumed screen centre or direct grant in this test.
	var hud = game.roguelite_hud
	var rig = game.controller.camera_rig
	var forward: Vector3 = game.controller.view_forward()
	if is_instance_valid(game.tips):
		game.tips.hide()
	var right := forward.cross(Vector3.UP)
	var pick_index := offers.size() - 1
	var pick := str(offers[pick_index])
	for visit in 2:
		if visit == 1:
			_key(KEY_X)
		body.global_position = chest.global_position + right * (2.7 * int(rig.side)) + forward * 0.15
		rig.follow(body, true)
		_key(KEY_G)
		check(hud.draft_count() == offers.size(), "one world specimen for each dealt skill")
		var until := Time.get_ticks_msec() + 4000
		var all_visible := false
		while not all_visible and Time.get_ticks_msec() < until:
			await process_frame
			all_visible = true
			for i in offers.size():
				if not hud.draft_screen_point(i).is_finite():
					all_visible = false
					break
		check(all_visible, "all three solids can be clicked from shoulder %d" % int(rig.side))
		if not all_visible:
			return
		_hover(hud.draft_screen_point(0))
		_check_reading(hud, 0, "reading the first skill")
		await _capture_draft("ability-%s" % ("right" if int(rig.side) > 0 else "left"))
		if visit == 0:
			_key(KEY_RIGHT)
			_check_reading(hud, 1, "keyboard advances the inspection")
			var pad := InputEventJoypadButton.new()
			pad.button_index = JOY_BUTTON_DPAD_LEFT
			pad.pressed = true
			root.push_input(pad, true)
			_check_reading(hud, 0, "pad cycles the same hand")
			var point: Vector2 = hud.draft_screen_point(0)
			_click(point, true)
			_hover(Vector2(-1, -1))
			_check_reading(hud, -1, "leaving the viewport clears all detail immediately")
			await _capture_draft("ability-no-focus")
			_hover(point)
			_click(point, false)
			check(hud.draft_count() == offers.size(), "a release after losing its press does not pay")
			await _check_cover(hud, point)
			_key(KEY_ESCAPE)
			check(hud.draft_count() == 0 and run.prop_for_serial(serial) == chest,
				"stepping away releases the pointer and does not spend the chest")
		else:
			var point: Vector2 = hud.draft_screen_point(pick_index)
			_hover(point)
			_check_reading(hud, pick_index, "projection reads the actual offered id")
			_click(point, true)
			_click(point, false)
			check(hud.draft_count() == 0, "a paid draft releases its input immediately")
	check(_run_has(pick), "the skill is this run's from the pick onward (%s)" % pick)
	check(meta.get("unlocked_abilities") == null,
		"and nothing about it is written to the player's ledger")
	var fits := AbilityRules.fits_gear(AbilityRules.by_id(pick), worn_main, worn_off)
	check(Array(game.warband.assigned_keys(int(player.merc_id))).has(pick),
		"and the pick holds a key whatever the hands hold (%s, fits=%s)"
			% [pick, str(fits)])
	var dressed: Array = body.rig.ability_loadout
	check(dressed.has(pick),
		"the body's own rig is dressed with it (%s)" % pick)
	var drawn := false
	for grant in AbilityRules.granted(body.rig):
		if str((grant as Dictionary).get("id", "")) == pick:
			drawn = true
	check(drawn == fits,
		"and the bar draws it exactly when the carried pair fits it (%s, fits=%s)"
			% [pick, str(fits)])
	# The skill no hand of the pair can perform: it still takes its key, and the
	# bar draws it the moment a piece that fits is in the hands. A refused key
	# here is a skill the chest could pay and no hand could ever draw.
	var waiter := ""
	for raw in AbilityRules.unlockable_ids():
		var waiting_definition: Dictionary = AbilityRules.by_id(str(raw))
		if waiting_definition.is_empty() or _run_has(str(raw)):
			continue
		if not AbilityRules.fits_gear(waiting_definition, worn_main, worn_off) \
				and AbilityRules.fits_gear(waiting_definition,
					State.ITEMS["staff_fire"], {}):
			waiter = str(raw)
			break
	check(not waiter.is_empty(), "the catalog holds a skill for a hand this pair lacks")
	if not waiter.is_empty():
		var keyed_merc := int(player.merc_id)
		game.warband.note_run_skill(keyed_merc, waiter)
		var waiting: Dictionary = game.warband.toggle_ability(keyed_merc, waiter)
		check(bool(waiting.get("ok", false)),
			"a skill the pair cannot perform still takes a key (%s): %s" % [waiter,
				str(waiting.get("message", ""))])
		check(Array(game.warband.assigned_keys(keyed_merc)).has(waiter),
			"the key is the waiting skill's (%s)" % waiter)
		var shown := false
		for grant in AbilityRules.granted(body.rig):
			if str((grant as Dictionary).get("id", "")) == waiter:
				shown = true
		check(not shown,
			"the bar does not draw it while the pair cannot perform it (%s)" % waiter)
		# The piece that performs it comes to hand: the key comes alive.
		run._dress_weapon(body, keyed_merc, "staff_fire")
		shown = false
		for grant in AbilityRules.granted(body.rig):
			if str((grant as Dictionary).get("id", "")) == waiter:
				shown = true
		check(shown, "and draws it the moment a staff is in the hands (%s)" % waiter)
		run._apply_hands(player, str(player._active_slot))
	check(run._opened.has(serial), "the box is spent on the pick")
	check(run._opened.has("chest"), "and the gates unseal")
	check(player.armor.is_empty(), "an ability chest pays no armour (%d slots)"
		% player.armor.size())
	check(int(run.keys_earned) == 0, "and no keys")


func _hover(point: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	root.push_input(event, true)


func _click(point: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = point
	root.push_input(event, true)


func _check_reading(hud, selected: int, message: String) -> void:
	check(hud.draft_highlighted() == selected, message)
	for i in hud.draft_count():
		var plates: Array = hud._draft.exhibits[i].find_children("*", "Sprite3D", true, false)
		check(plates.size() == 1 and not plates[0].no_depth_test and plates[0].is_visible_in_tree() == (i == selected),
			message + ": only the inspected specimen has a visible, depth-tested plate")
		var labels: Array = hud._draft.exhibits[i].find_children("*", "Label3D", true, false)
		check(not labels.is_empty(), "a specimen has an inscription to inspect")
		for label: Label3D in labels:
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
	_check_reading(hud, -1, "moving cover takes the detail away from a stationary pointer")
	_key(KEY_ENTER)
	check(hud.draft_count() > 0, "a covered pointer cannot confirm a stale inspection")
	cover.queue_free()


func _key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = down
		root.push_input(event, true)


## Optional proof on the real renderer. Use an absolute output directory in
## IRONWOOD_DRAFT_PROOF; a normal headless regression never claims a render.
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
	var chest := _chest()
	if not is_instance_valid(chest):
		check(false, "the upgraded box stands")
		return
	var serial := int(chest.get_meta("serial"))
	var hud = game.roguelite_hud
	var forward: Vector3 = game.controller.view_forward()
	body.global_position = chest.global_position - forward * 1.8
	game.controller.camera_rig.follow(body, true)
	_key(KEY_G)
	var offers: Array = run._offers_for(serial, 1).duplicate()
	check(offers.size() > 3 and hud.draft_count() == offers.size(), "Big Chests shows its whole hand")
	if not await _face_ready(offers.size() - 1):
		return
	# Another grant caps the highlighted row after the lid rose. The refusal
	# must keep the surviving ID/index mapping on this very chest.
	var stale := str(offers[0])
	if not await _face_ready(0):
		return
	_hover(hud.draft_screen_point(0))
	_check_reading(hud, 0, "the larger mod hand exposes just one inscription")
	await _capture_draft("mod-oversized")
	player.engine.add_mod(stale, Mods.max_stacks(stale))
	_key(KEY_ENTER)
	var legal: Array = run._offers_for(serial, 1)
	check(run.prop_for_serial(serial) == chest and not legal.has(stale) and legal.size() > 0
		and hud.draft_count() == legal.size(), "a stale pick re-deals the legal alternatives without paying")
	if legal.is_empty() or not await _face_ready(legal.size() - 1):
		return
	var chosen := str(legal.back())
	var before := int(player.engine.stacks_of(chosen))
	_key(KEY_LEFT) # Wrap onto the final leaf, on the second row.
	_key(KEY_ENTER)
	check(int(player.engine.stacks_of(chosen)) == before + 1 and hud.draft_count() == 0,
		"the last real option is paid on keyboard confirm")
	chest = _chest()
	if not is_instance_valid(chest):
		check(false, "Faulty Chests leaves an unchosen option on the ground")
		return
	serial = int(chest.get_meta("serial"))
	body.global_position = chest.global_position - forward
	game.controller.camera_rig.follow(body, true)
	_key(KEY_G)
	check(hud.draft_count() == 1, "a one-off is still a world specimen")
	body.global_position -= forward * (run.INTERACT_REACH + 1.5)
	await process_frame
	await process_frame
	check(not hud.open_panels() and run.prop_for_serial(serial) == chest, "retreat leaves the lone reward untouched")
	body.global_position = chest.global_position - forward
	game.controller.camera_rig.follow(body, true)
	_key(KEY_G)
	if not await _face_ready(0):
		return
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_A
	pad.pressed = true
	root.push_input(pad, true)
	check(run.prop_for_serial(serial) == null and hud.draft_count() == 0,
		"gamepad confirmation spends the reopened single-offer chest")


func _face_ready(index: int) -> bool:
	var until := Time.get_ticks_msec() + 4000
	while Time.get_ticks_msec() < until:
		if game.roguelite_hud.draft_screen_point(index).is_finite():
			return true
		await process_frame
	check(false, "a real visible specimen is available for index %d" % index)
	return false


## A cache a kill pays for is stood a soul, like every other chest a level stands.
## It used to be one box for the whole party - the only chest in the game two souls
## could both open - and its rule was "spent once every soul has taken its look",
## which left it standing on every screen after the first soul was paid. A party of
## two is made here by hand: the world's controller is told a second soul is inside
## the band's second body, and a run runtime is bound to it, which is exactly the
## shape `player_peers()` reads.
func _check_kill_cache() -> void:
	if game == null or game.controller == null or body == null:
		check(false, "the world stands a body for the party check")
		return
	# A second soul, stood here rather than spawned: a body of the band's own kind
	# with a run runtime bound to it is the whole of what `player_peers()` reads.
	var guest_body = ActorScript.new()
	guest_body.slot = 1
	guest_body.name = "PartyGuest"
	game.add_child(guest_body)
	guest_body.configure(1, "Guest", (body as Node3D).global_position
		+ Vector3(2.0, 0.0, 0.0))
	var merc := int(game.controller.merc_of(body))
	check(merc > 0, "the band's body carries a mercenary (%d)" % merc)
	var guest_run: Variant = PlayerScript.new()
	game.add_child(guest_run)
	var pair: Dictionary = run.hand_pair_for(merc)
	guest_run.bind(guest_body, run, 2, merc, str(pair.get("ranged", "")),
		str(pair.get("melee", "")))
	var saved_players: Dictionary = run.players.duplicate()
	var saved_actors: Dictionary = game.controller._peer_actors.duplicate()
	run.players[2] = guest_run
	game.controller._peer_actors[2] = guest_body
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
	run.players = saved_players
	game.controller._peer_actors = saved_actors
	guest_run.queue_free()
	guest_body.queue_free()


## The door onto a new island promises the same chest, whatever its trial prices.
func _check_gate_promise() -> void:
	var contracts: Array = run._gate_contracts(DirectorScript.LEVELS_PER_ISLAND + 1)
	check(contracts.size() == 3, "three gates stand into the new island")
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
		if str(label).begins_with("ABILITY"):
			labelled += 1
	check(labelled == texts.size(),
		"and every one says so on its lintel (%s)" % str(texts.keys()))
	# The swarm trial still doubles the box: three doors, three prices.
	var doubled := 0
	for contract in contracts:
		var chest: Dictionary = (contract as Dictionary).get("chest", {})
		if int(chest.get("mult", 1)) > 1:
			doubled += 1
	check(doubled == 1, "one of the three is the swarm's 2X (%d)" % doubled)
	# A floor inside the block is not the island's first: it rolls a real surface.
	var inner: Array = run._gate_contracts(3)
	var inner_surfaces: Dictionary = {}
	for contract in inner:
		inner_surfaces[str((contract as Dictionary).get("chest", {}).get("surface", ""))] = true
	check(not (inner_surfaces.size() == 1 and inner_surfaces.has(Mods.CHEST_ABILITY)),
		"a mid-island door rolls the ordinary board (%s)" % str(inner_surfaces.keys()))


## A re-stood box draws from what this run has not paid: the skill just taken is
## out of the pool for the rest of the run.
func _check_no_repeat() -> void:
	var taken := ""
	for id in AbilityRules.unlockable_ids():
		if _run_has(str(id)):
			taken = str(id)
			break
	check(not taken.is_empty(), "a skill was taken from the first box (%s)" % taken)
	var restood: Dictionary = run.admin_stand_chests(false)
	check(bool(restood.get("ok", false)), "the console re-stands the box")
	var chest = _chest()
	check(chest != null, "a fresh box stands")
	if chest == null:
		return
	var offers: Array = run._offers_for(int(chest.get_meta("serial")), 1)
	check(offers.size() == 3, "and deals three skills again (%d)" % offers.size())
	check(not offers.has(taken),
		"never the one this run already paid (%s)" % taken)


## A run that has paid every skill is promised a card chest - a box that could
## pay nothing is not a promise - and the next run opens with the whole catalog
## again, because the set is the run's and never the player's.
func _check_exhausted() -> void:
	var warband = game.warband
	var merc := int((run.players.get(1) as Object).merc_id)
	for id in AbilityRules.unlockable_ids():
		warband.note_run_skill(merc, str(id))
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
	# The run ends: the set goes with it, and a new run promises skills again.
	warband.end_run()
	check(warband.run_skill_ids(merc).is_empty(),
		"the set is cleared when the run ends (%d left)" % warband.run_skill_ids(merc).size())
	check(run._ability_promise_available(),
		"so the next run has the whole catalog to promise")
	warband.begin_run()
	check(run._ability_promise_available(), "and the run that follows opens on it")


## Whether this run holds `ability_id` on the run's body.
func _run_has(ability_id: String) -> bool:
	var player = run.players.get(1)
	if player == null or not is_instance_valid(player):
		return false
	return game.warband.run_skill_ids(int(player.merc_id)).has(ability_id)


func _chest() -> Node3D:
	for prop in run._props:
		if is_instance_valid(prop) and Props.prop_kind(prop) == "chest":
			return prop
	return null
