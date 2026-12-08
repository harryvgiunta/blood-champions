extends SceneTree
## Exercise the *consumer* of an ability chest. A receipt, a ledger entry and
## even the actor's dressed loadout can all be right while the numbered key
## paints (and fires) a different skill. Never write any of those three here.
## Uses the director's real open/choose gateway, not the current draft gesture.

const WORLD := "res://scenes/warband_world.tscn"
const Skills = preload("res://scripts/ability_rules.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const State = preload("res://scripts/player_state.gd")
const SEED := 414

var game
var run
var body
var merc := 0
var checks := 0
var failures := 0
var paths: Array[String] = []

func _initialize() -> void:
	call_deferred("_execute")

func check(ok: bool, message: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		print("CHEST_HOTBAR_FAIL  ", message)
		push_error(message)
	return ok

func _execute() -> void:
	create_timer(90.0).timeout.connect(func():
		check(false, "watchdog expired before the consumer checks finished")
		quit(1))
	for singleton in ["PlayerState", "Warband", "Roguelite"]:
		var store = root.get_node(singleton)
		var path := "user://chest_hotbar_%d_%s.json" % [OS.get_process_id(), singleton]
		paths.append(path)
		store.save_path = path
		if singleton == "Warband": store.reset_state()
		else: store.reset(false)
	var flow = root.get_node("GameFlow")
	flow.active = false
	flow.world_start = "town"
	game = load(WORLD).instantiate()
	root.add_child(game)
	current_scene = game
	while not is_instance_valid(game.controller) or not is_instance_valid(game.controller.active_body()):
		await physics_frame
	run = game.roguelite
	seed(SEED)
	if check(bool(run.start_run().ok), "the normal starter party entered a run"):
		body = game.controller.active_body()
		merc = game.controller.merc_of(body)
		await _settle()
		check(_tile_index("snap_shot") >= 0, "the default bow already has its numbered starter")
		run.admin_kill_all()
		run.tick(0.2)
		if check(run.level_cleared, "clearing the first wave stood its reward"):
			var pick: String = await _first_pick()
			if not pick.is_empty():
				await _other_hand()
				await _full_row()
				check(bool(run.admin_goto_town().ok), "the return through town closed the run")
				await _settle()
				check(_tile_index(pick) == -1 and not game.warband.run_skill_ids(merc).has(pick),
					"the previous island's award is neither visible nor owned in town: " + pick)
	game.queue_free()
	await process_frame
	for path in paths:
		if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("CHEST_HOTBAR_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)

func _settle() -> void:
	# The shipped HUD samples its actor once per physics frame. Don't force a
	# repaint here: stale state in the actual world HUD is exactly this bug.
	await physics_frame
	await physics_frame
	await process_frame
	await process_frame

func _box() -> Node3D:
	for prop in run._props:
		if Props.prop_kind(prop) == "chest":
			var payload := Props.payload_of(prop)
			if int(payload.get("owner", 0)) == 1 and payload.get("offer_kind") == "skill":
				return prop
	return null

func _offers(box: Node3D) -> Array:
	return run.offers_of(Props.payload_of(box), 1)

func _claim(box: Node3D, id: String) -> Dictionary:
	var serial := int(box.get_meta("serial"))
	var offers := _offers(box)
	var index := offers.find(id)
	if not check(index >= 0 and not game.warband.is_skill_open(merc, id),
		"selected an unopened actual offer %s from %s" % [id, offers]): return {}
	body.global_position = box.global_position + Vector3.BACK
	run._open_chest(serial, body)
	var result: Dictionary = run.choose_draft(1, serial, index)
	print("CHEST_HOTBAR_CLAIM seed=", run.run_seed, " serial=", serial, " offers=", offers,
		" pick=", id, " answer=", result, " keys=", game.warband.assigned_keys(merc))
	# The chooser UI normally dismisses itself after this gateway returns.
	game.roguelite_hud.close_all()
	if result.get("ok", false):
		var title := str(Skills.by_id(id).name).to_lower()
		# The last owed chest immediately replaces the temporary payout banner
		# with the route announcement. Inspect the named receipt here and the
		# persistent numbered tile in _tile(), not the unrelated route text.
		check(title in str(result.get("message", "")).to_lower(), "the reward receipt names the selected skill: " + title)
		check(game.warband.run_skill_ids(merc).has(id) and run.prop_for_serial(serial) == null,
			"the island paid %s to the possessed merc and spent that chest" % id)
	return result

func _tile_index(id: String) -> int:
	var tiles: Array = game.hud.ability_tiles()
	for i in tiles.size():
		var tile = tiles[i]
		if tile.is_visible_in_tree() and tile._definition.get("id", "") == id: return i
	return -1

func _tile(id: String, index: int, phase: String) -> bool:
	var tiles: Array = game.hud.ability_tiles()
	if not check(index >= 0 and index < tiles.size(), "%s: %s has an assigned number" % [phase, id]): return false
	var tile = tiles[index]
	var shown := str(tile._definition.get("id", ""))
	if not check(tile.is_visible_in_tree() and shown == id and tile._key.is_visible_in_tree()
		and tile._key.text == str((index + 1) % 10), "%s: key %d should visibly show %s, actually %s" % [phase, index+1, id, shown]): return false
	check(tile._definition.get("name") == Skills.by_id(id).get("name"), "%s: the numbered tile names %s" % [phase, id])
	var texture := Skills.icon_texture(id)
	return check(texture != null and tile._icon.is_visible_in_tree() and tile._icon.texture == texture,
		"%s: key %d carries the catalog icon for %s" % [phase, index+1, id])

func _key(index: int) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = KEY_0 if index == 9 else KEY_1 + index
		event.physical_keycode = event.keycode
		event.pressed = down
		root.push_input(event, true)

func _first_pick() -> String:
	var box := _box()
	if not check(is_instance_valid(box), "the first floor really dealt a private skill chest"): return ""
	# This is the original floor-one deal, never re-stood. If its guaranteed
	# fitting offer is for the hatchet rather than the bow, raise it BEFORE
	# paying. The chosen skill must work the instant its real box is spent.
	var id := _fitting_offer(box)
	if id.is_empty():
		run.swap_hands(body)
		id = _fitting_offer(box)
	if not check(not id.is_empty(), "the first-floor deal fits the starting kit"): return ""
	if not check(game.warband.assigned_keys(merc).size() < Skills.slots_for(body.rig), "the fresh run has a free key"): return ""
	if not check(bool(_claim(box, id).get("ok", false)), "the first-floor choice was accepted"): return ""
	await _settle()
	var index := int(game.warband.assigned_keys(merc).find(id))
	await _fire(id, index, "immediately after the first pick")
	check(_tile_index("focus") >= 0, "with free keys left, the award did not erase the automatic Focus starter")
	check(bool(game.controller.refresh_gear(merc)), "the roster refresh found its run body")
	await _settle()
	_tile(id, index, "after roster refresh")
	return id

func _fitting_offer(box: Node3D) -> String:
	for offer in _offers(box):
		if Skills.fits_rig(Skills.by_id(str(offer)), body.rig): return str(offer)
	return ""

func _fire(id: String, index: int, context: String) -> void:
	if not _tile(id, index, context): return
	check(body.ability.definition(index).get("id", "") == id, "this number routes to the chosen definition")
	var blocker := str(body.ability.blocker(index))
	if not check(blocker.is_empty(), "the fitted skill can fire: " + blocker): return
	var serial := int(body.ability.activation_serial)
	_key(index)
	await _settle()
	check(body.ability.activation_serial == serial + 1 and body.ability.active_id == id,
		"pressing %d actually started %s on the chooser; got %s" % [index+1, id, body.ability.active_id])
	print("CHEST_HOTBAR_KEY phase=", context, " key=", (index+1)%10, " pick=", id,
		" active=", body.ability.active_id, " merc=", merc, " hand=", body.rig.weapon)
	while body.ability.active: await physics_frame

func _other_hand() -> void:
	# Pick a weapon-specific deal with that hand STOWED. Shipping rules may
	# hide the skill then; it must survive and fire when that weapon comes up.
	var player = run.player_of_peer(1)
	for deal in 24:
		if not check(run.admin_stand_chests(false).ok, "the console re-stood the skill deal"): return
		var box := _box()
		if not check(is_instance_valid(box), "the alternate-hand pick has a real chest"): return
		for raw in _offers(box):
			var id := str(raw)
			var definition := Skills.by_id(id)
			var first := Skills.fits_gear(definition, State.ITEMS.get(player.weapon_ids[0], {}), {})
			var second := Skills.fits_gear(definition, State.ITEMS.get(player.weapon_ids[1], {}), {})
			if first == second: continue
			if Skills.fits_rig(definition, body.rig): run.swap_hands(body)
			if not check(not Skills.fits_rig(definition, body.rig), "this choice needs the stowed hand"): return
			if not check(bool(_claim(box, id).get("ok", false)), "alternate-hand choice accepted"): return
			var index := int(game.warband.assigned_keys(merc).find(id))
			if not check(index >= 0, "the award kept its assignment while not executable"): return
			run.swap_hands(body)
			await _settle()
			if not check(Skills.fits_rig(definition, body.rig), "the matching weapon is now raised"): return
			await _fire(id, index, "after raising the other hand")
			return
	check(false, "no seed-dealt offer specific to one of the two hands")

func _full_row() -> void:
	# Reach capacity by spending real boxes. The shipped game can bank the
	# sixth choice in the skill book and explain the full bar; no replacement
	# policy is required and the check never edits a key to free up room.
	var width := Skills.slots_for(body.rig)
	for turn in width:
		var old: Array = game.warband.assigned_keys(merc)
		var full := old.size() == width and not old.has("")
		if not check(bool(run.admin_stand_chests(false).ok), "a real repeat chest stands"): return
		var box := _box()
		if not check(is_instance_valid(box) and not _offers(box).is_empty(), "repeat chest offers a skill"): return
		var id := str(_offers(box)[0])
		var answer := _claim(box, id)
		if not check(bool(answer.get("ok", false)), "the chosen skill was paid: " + str(answer)): return
		await _settle()
		var index := int(game.warband.assigned_keys(merc).find(id))
		if full:
			if index < 0:
				var explanation := str(answer.get("message", "")).to_lower()
				check("bar" in explanation and ("full" in explanation or "take one off" in explanation),
					"the reward receipt explains why the banked skill has no free key: " + explanation)
				var in_book := false
				for entry in game.warband.ability_book(merc):
					if entry.id == id: in_book = bool(entry.open)
				check(in_book, "the full-bar pick is open in the recipient's skill book")
			for previous in old:
				check(game.warband.is_skill_open(merc, previous), "a full bar never erased previously paid " + str(previous))
			return
	check(false, "the fixture reached and exercised a genuinely full bar")
