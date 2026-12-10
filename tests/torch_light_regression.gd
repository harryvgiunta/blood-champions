extends SceneTree
## The hand torch: an off-hand item whose whole point is that it is light.
##
## It has to be a real catalog piece (legal in the off hand, refused in the main),
## carried until equipped, and a burning brand on the
## body that wears it: bright enough to light the wood, gone the moment the piece
## comes off. This drives the real world scene for the last three.

const EquipmentRules = preload("res://scripts/equipment_rules.gd")
const State = preload("res://scripts/player_state.gd")
const QuartermasterScript = preload("res://scripts/warband/quartermaster_menu.gd")

const TEST_SAVE := "user://torch_state.json"
const WARBAND_SAVE := "user://torch_warband.json"
const WORLD := "res://scenes/warband_world.tscn"
## Bright enough to be a torch in a wood, not a glow-worm: the trail's own torches
## are 3.4 over 16 m.
const MIN_ENERGY := 7.0
const MIN_RANGE := 20.0

class FallenWarden extends Node3D:
	func gear_items() -> Array[String]:
		return ["wolf_bone"]

var warband
var state
var game
var checks := 0
var failures := 0


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("TORCH_FAIL  ", message)


func _initialize() -> void:
	call_deferred("run")


func _remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func run() -> void:
	_remove(TEST_SAVE)
	_remove(WARBAND_SAVE)
	state = root.get_node("PlayerState")
	warband = root.get_node("Warband")
	state.save_path = TEST_SAVE
	state.reset(false)
	warband.save_path = WARBAND_SAVE
	warband.reset_state()

	var watch := Timer.new()
	watch.wait_time = 240.0
	watch.one_shot = true
	watch.timeout.connect(func() -> void:
		check(false, "the torch test did not finish inside its watchdog")
		_finish())
	root.add_child(watch)
	watch.start()

	_check_catalog()
	await _check_world()

	_finish()


# --- the item --------------------------------------------------------------

func _check_catalog() -> void:
	check(State.ITEMS.has("torch_hand"), "the catalog carries a hand torch")
	var item: Dictionary = State.ITEMS.get("torch_hand", {})
	check(str(item.get("name", "")) == "Hand Torch", "the torch is named (%s)" % item.get("name"))
	check(EquipmentRules.allowed(item, "off"), "the torch is legal in the off hand")
	check(not EquipmentRules.allowed(item, "main"), "the torch is never a main hand")
	check(EquipmentRules.auto_slot(item, {}) == "off", "a fresh equip puts it in the off hand")
	# No counter sells a torch any more: the keepers trade in medicine, and a
	# held piece comes out of the field. The piece itself is unchanged, and the
	# drop this test walks below is how a body gets one.
	check(not QuartermasterScript.STOCK.has("torch_hand"),
		"the quartermaster's counter sells no torch")
	check(not State.ITEMS["torch_hand"].has("supply"),
		"and the torch is not medicine either")


# --- the light -------------------------------------------------------------

func _check_world() -> void:
	game = load(WORLD).instantiate()
	root.add_child(game)
	await create_timer(1.6).timeout
	await create_timer(0.4).timeout

	var player_id: int = game.controller.player_for_peer(1)
	check(player_id > 0, "the human owns a character")
	var body = game.controller.body_for_peer(1)
	check(body != null, "the body is live")

	warband.fit_armory(player_id, "main", "hatchet_makeshift", true)
	var field: Vector3 = game._grounded_post(game.town.to_global(Vector3(0, 0, game.town.WALL_RADIUS + 10.0)))
	body.teleport_to(field, 0.0)
	game.sync_field_access(body)
	var pack = warband.pack_of(player_id)
	var ground = game.spawn_pickup("torch_hand", body.global_position)
	check(game.loot.quick_loot(ground, 1).ok and pack.count("torch_hand") == 1, "a field torch enters the pack")
	var worn: Dictionary = warband.equip_player(player_id, "off", "torch_hand")
	check(bool(worn.get("ok", false)), "the torch goes into the off hand (%s)" % str(worn.get("reason", "")))
	await create_timer(0.5).timeout

	var torch = body.get_node_or_null("HandTorch")
	check(torch != null, "the body carries its torch")
	if torch == null:
		return
	check(torch.lit(), "a worn torch is lit")
	check(torch.flame_visible(), "the flame is on the rig")
	check(torch.light_energy() >= MIN_ENERGY,
		"the torch is bright (%.1f energy)" % torch.light_energy())
	check(torch.light_range() >= MIN_RANGE,
		"the torch reaches (%.1f m)" % torch.light_range())
	var light := body.get_node_or_null("HandTorch/TorchLight") as Light3D
	check(light != null and light.visible, "the light node is on and visible")

	var back: String = warband.unequip_player(player_id, "off")
	check(back == "torch_hand", "the off hand gives the torch back (%s)" % back)
	await create_timer(0.5).timeout
	check(not torch.lit(), "an empty off hand is not lit")
	check(not torch.flame_visible(), "the flame is gone with the piece")
	check(pack.count("torch_hand") == 1, "the torch returned to its owner's pack")

	# A dropped torch is still a torch: put it back in the hand, let the hand go,
	# put the piece in the dirt, and find the burning brand on the ground.
	var again: Dictionary = warband.equip_player(player_id, "off", "torch_hand")
	check(bool(again.get("ok", false)), "the torch can be taken up again (%s)"
		% str(again.get("reason", "")))
	await create_timer(0.3).timeout
	var drop: Dictionary = game.inventory_action("drop", "worn", "off", "torch_hand")
	check(drop.ok and warband.roster.equipped_of(player_id).off.is_empty() and pack.count("torch_hand") == 0,
		"dropping the worn torch moves that one copy to the ground")
	var dropped = null
	for pickup in game.pickups:
		if is_instance_valid(pickup) and str(pickup.item_id) == "torch_hand":
			dropped = pickup
			break
	check(dropped != null, "a dropped torch lies on the ground")
	if dropped != null:
		var ground_light := dropped.get_node_or_null("TorchLight") as OmniLight3D
		check(ground_light != null and ground_light.visible,
			"a dropped torch keeps its light on")
		if ground_light != null:
			check(ground_light.light_energy >= MIN_ENERGY,
				"the ground torch is as bright as the hand torch (%.1f)"
				% ground_light.light_energy)
			check(ground_light.omni_range >= MIN_RANGE,
				"the ground torch reaches as far (%.1f m)" % ground_light.omni_range)
	_check_ground_focus(body)


## Drive the live local eye, input and prompt on an empty stretch.
func _check_ground_focus(body) -> void:
	var at: Vector3 = body.global_position + Vector3.UP * 40.0
	body.global_position = at
	var near_drop: WarbandPickup = game.spawn_pickup("bandage_linen", at + Vector3.LEFT * 0.45)
	var sighted: WarbandPickup = game.spawn_pickup("shield_kite", at + Vector3.RIGHT * 2.0)
	var camera: Camera3D = game.controller.camera_rig.camera
	var eye := at + Vector3(0.0, 2.0, 3.0)
	camera.look_at_from_position(eye, near_drop.global_position)
	game._update_prompt()
	check(game.prompt_text().contains(near_drop.label_text()), "the ray details the near linen, not the shield")
	camera.look_at_from_position(eye, sighted.global_position)
	game._update_prompt()
	var hint: String = game.prompt_text()
	check(hint.contains(sighted.label_text()) and hint.contains("RMB") and not hint.contains("G / K")
		and not hint.contains(near_drop.label_text()), "the farther shield is the click, not the nearest-piece key")
	game._open_menu()
	game._update_prompt()
	game._try_loot()
	check(game.prompt_text().is_empty() and not near_drop.collected, "an open ledger owns both focus and keys")
	game.menu.close()
	camera.look_at_from_position(eye, eye + Vector3.BACK)
	game._update_prompt()
	check(not game.prompt_text().contains(sighted.label_text()) and not game.prompt_text().contains(near_drop.label_text()),
		"looking away hides item detail even inside quick-take reach")
	camera.look_at_from_position(eye, sighted.global_position)
	game._update_prompt()
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	var pack = warband.pack_of(game.controller.player_for_peer(1))
	var count: int = pack.count(sighted.item_id)
	check(game._loot_click(click) and sighted.collected and not near_drop.collected,
		"the highlighted shield, not the nearer bandage outside its pile, answers RMB")
	check(pack.count(sighted.item_id) == count + 1 and game.prompt_text().is_empty(),
		"a click books once without dressing and clears the detail immediately")
	var remains := FallenWarden.new()
	remains.name = "Test Warden"
	game.add_child(remains)
	remains.global_position = at
	var id: int = game.loot.register_corpse(remains)
	camera.look_at_from_position(eye, eye + Vector3.BACK)
	game._update_prompt()
	check(game.prompt_text().contains("Test Warden") and game.prompt_text().contains("Search"),
		"G at a corpse names the remains, not the loose piece beside them")
	game._try_interact()
	check(game.paperdoll.showing_corpse() and not near_drop.collected, "G opens that corpse rather than taking its neighbour")
	game.paperdoll.close()
	game.loot.forget_corpse(id)
	game._try_loot()
	check(near_drop.collected, "the nearest-piece key takes the remaining linen")


func _finish() -> void:
	if is_instance_valid(game):
		game.queue_free()
	await process_frame
	_remove(TEST_SAVE)
	_remove(WARBAND_SAVE)
	print("TORCH_LIGHT_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)
