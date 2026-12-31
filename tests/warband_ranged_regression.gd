extends SceneTree
## GHOST OF THE WARBAND: bows, arrows and the crosshair.
##
## The warband mode had no projectile spawner. A body could equip a bow, draw it,
## let go - and nothing existed: `combat.shot` was listened to by the frontier and
## the arena, and by nobody here. The camera was also its own design: no shoulder
## offset, and an eye that looked *at* the body's head, so the reticle sat on the
## character you were aiming past. This test owns both halves of that:
##
##   1. **A shot exists.** LMB held and released puts one physical arrow in the
##      world, carrying the bow's own charge damage.
##   2. **It goes where the crosshair points.** The arrow starts on the centre
##      view ray and flies down it - the ray the controller aims the body with is
##      the ray the missile travels.
##   3. **It bites.** A watcher standing on that ray loses health to it.
##   4. **The shoulder.** `X` crosses the eye to the other side of the body (the
##      frontier's 0.70 m, eased), and the reticle ray still resolves its own aim
##      point afterwards.
##   5. **Thrown steel.** F pressed spawns a real thrown blade.
##   6. **The endless quiver.** Arrows are unlimited: a shot spends no shaft, an
##      empty quiver does not keep the string down, and the HUD carries no count.
##   7. **Archers carry arrows.** A trail archer's corpse is a resupply: the bow
##      it fired and the shafts it was drawing from are on the body.
##
## The pair stand on a plate hung in empty air above the camp, so no tree, prop or
## cage bar can be the thing that stopped an arrow.

const WORLD := "res://scenes/warband_world.tscn"
const WatcherScript = preload("res://scripts/warband/cage_watcher.gd")
const State = preload("res://scripts/player_state.gd")

const TEST_SAVE := "user://warband_ranged_state.json"
const WARBAND_SAVE := "user://warband_ranged_warband.json"
## The plate the range stands on, and how far out the dummy is.
const PLATE_Y := 40.0
const RANGE := 12.0
const SETTLE_FRAMES := 40

var game
var warband
var controller
var body
var target
var checks := 0
var failures := 0


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("RANGED_FAIL  ", message)


func _initialize() -> void:
	call_deferred("run")


func _remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func run() -> void:
	_remove(TEST_SAVE)
	_remove(WARBAND_SAVE)
	var state = root.get_node("PlayerState")
	warband = root.get_node("Warband")
	state.save_path = TEST_SAVE
	state.reset(false)
	warband.save_path = WARBAND_SAVE
	warband.reset_state()
	var flow = root.get_node("GameFlow")
	flow.active = false
	# The town start: no cages, no lesson, no card - this is the ranged system.
	flow.world_start = "town"

	game = load(WORLD).instantiate()
	root.add_child(game)
	await create_timer(0.8).timeout
	controller = game.controller
	check(controller != null, "the world owns a player controller")

	await build_range()
	await settle(SETTLE_FRAMES)
	await check_bow()
	await check_shoulder()
	await check_quiver()
	await check_auto_crossbow()
	await check_throw()
	await check_archer_drop()

	print("WARBAND_RANGED_REGRESSION checks=", checks, " failures=", failures)
	_finish()
	quit(0 if failures == 0 else 1)


func _finish() -> void:
	if is_instance_valid(game):
		game.queue_free()
	_remove(TEST_SAVE)
	_remove(WARBAND_SAVE)


func settle(frames: int) -> void:
	for index in frames:
		await physics_frame


# --- the range -------------------------------------------------------------

## A plate in empty air, one body with a bow on it, one watcher straight down the
## view. Nothing in the camp can stand between them.
func build_range() -> void:
	var plate := StaticBody3D.new()
	plate.name = "RangedPlate"
	plate.collision_layer = 1
	plate.collision_mask = 0
	plate.position = Vector3(0.0, PLATE_Y - 0.5, 0.0)
	game.add_child(plate)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(120.0, 1.0, 120.0)
	shape.shape = box
	plate.add_child(shape)

	var player_id: int = controller.player_for_peer(1)
	check(player_id > 0, "the host has a player record")
	body = controller.body_for_peer(1)
	check(body != null, "and that body is on the field")
	body.ability.roll_sample = func(): return 1.0
	body.global_position = Vector3(0.0, PLATE_Y + 0.3, 0.0)
	game.sync_field_access(body)
	# The camera looks down -Z at yaw 0, which is where the dummy stands.
	controller.camera_rig.yaw = 0.0
	controller.camera_rig.pitch = 0.08
	controller.camera_rig.side = 1
	controller.camera_rig._offset = 0.70

	target = WatcherScript.new()
	target.name = "RangedDummy"
	target.mob_id = "hollow_warden"
	target.health_pool = 400.0
	target.position = Vector3(0.0, PLATE_Y + 0.3, -RANGE)
	game.add_child(target)
	target.global_position = Vector3(0.0, PLATE_Y + 0.3, -RANGE)

	# The bow, worn through the same roster path every gear change uses.
	warband.grant_gear(player_id, "bow_short")
	var worn: Dictionary = warband.equip_player(player_id, "main", "bow_short")
	check(bool(worn.get("ok", false)), "the body can wear a bow (%s)" % str(worn.get("message", "")))
	await settle(2)
	check(str(body.rig.weapon) == "bow", "and the rig is holding it (%s)" % str(body.rig.weapon))


# --- 1/2/3. the shot -------------------------------------------------------

func check_bow() -> void:
	for index in 4:
		await physics_frame
	var before: int = game.projectiles.size()

	# Stand the dummy where the crosshair actually points. A shoulder camera's
	# reticle is off the body's own axis, so "in front of the body" is not the
	# same place as "under the crosshair".
	var look: Dictionary = controller.aim_sample()
	var look_origin: Vector3 = look["origin"]
	var look_view: Vector3 = (look["point"] - look_origin).normalized()
	var seen: Vector3 = look["point"]
	var reach: float = look_origin.distance_to(seen)
	var stand: Vector3 = look_origin + look_view * maxf(reach - 6.0, 6.0)
	target.global_position = Vector3(stand.x, float(PLATE_Y) + 0.3, stand.z)
	await settle(8)

	# Now the ray must be on the dummy, and the shot must leave down that ray.
	var aim: Dictionary = controller.aim_sample()
	var origin: Vector3 = aim["origin"]
	var point: Vector3 = aim["point"]
	var view: Vector3 = (point - origin).normalized()
	check((point - (target as Node3D).global_position).length() < 2.0,
		"the crosshair is on the dummy (%.2f m from its feet)"
		% (point - (target as Node3D).global_position).length())

	var pack = warband.pack_of(controller.player_for_peer(1))
	pack.add("arrow", 3)
	var quiver_before: int = pack.count("arrow")
	check(not game.hud.purse_line().contains("arrows"),
		"the strip carries no quiver count: arrows are unlimited (%s)" % game.hud.purse_line())

	var released: Array[float] = []
	var receipt := func(_at, _direction, _speed, charge): released.append(charge)
	body.combat.shot.connect(receipt)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	controller._mouse_press(press)
	check(str(body.rig.phase) in ["DRAWING", "HOLDING"],
		"LMB draws the bow (%s)" % str(body.rig.phase))
	# Let the held trigger loose at full draw; the direct fraction cases live
	# in held_attack_regression. This range still checks the paid collision.
	for tick in 90:
		await physics_frame
		if not released.is_empty(): break
	check(released.size() == 1 and is_equal_approx(released[0], 1.0),
		"the held bow automatically releases one full-charge arrow")
	body.combat.shot.disconnect(receipt)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	controller._mouse_release(release)
	await physics_frame
	await physics_frame

	check(game.projectiles.size() == before + 1,
		"a released string puts an arrow in the world (%d -> %d)"
		% [before, game.projectiles.size()])
	check(pack.count("arrow") == quiver_before, "a shot spends no stored shafts")
	var arrow = null
	if game.projectiles.size() > before:
		arrow = game.projectiles[game.projectiles.size() - 1]
	check(arrow != null and bool(arrow.get("flying")), "and it is a flying missile")
	if arrow == null:
		return
	check(body.combat.launch_origin.is_finite(),
		"the shot is relocated onto the camera ray, not fired from the bow")
	var off_ray: float = ((arrow.global_position - origin).cross(view)).length()
	check(off_ray < 0.06, "the arrow starts on the centre view ray (%.3f m off)" % off_ray)
	var along: float = arrow.velocity.normalized().dot(view)
	check(along > 0.999, "and flies down it (%.5f dot)" % along)
	var damage: float = float(arrow.get("damage"))
	check(damage > 0.0, "with the bow's own charge damage (%.1f)" % damage)

	var health_before := float(target.health)
	await create_timer(0.7).timeout
	check(float(target.health) < health_before,
		"the arrow bites the watcher on the ray (%.0f -> %.0f)"
		% [health_before, float(target.health)])
	print("RANGED_SHOT off_ray=%.3f dot=%.5f damage=%.1f health=%.0f"
		% [off_ray, along, damage, float(target.health)])


# --- 4. the shoulder -------------------------------------------------------

func check_shoulder() -> void:
	var start: Dictionary = controller.camera_rig.aim_ray()
	var side_before: int = controller.camera_rig.side
	var keys := InputEventKey.new()
	keys.keycode = KEY_X
	keys.pressed = true
	controller._command(keys)
	check(controller.camera_rig.side == -side_before,
		"X swaps the shoulder (%d -> %d)" % [side_before, controller.camera_rig.side])
	await settle(SETTLE_FRAMES)
	var moved: Dictionary = controller.camera_rig.aim_ray()
	var travel: float = moved["origin"].distance_to(start["origin"])
	check(travel > 1.0 and travel < 2.0,
		"and the eye crosses to the other side of the body (%.2f m)" % travel)

	# The crosshair is still the aim: the point the controller would hand a shot
	# lies on the projected centre ray, whichever shoulder the eye is over.
	var aim: Dictionary = controller.aim_sample()
	var origin: Vector3 = aim["origin"]
	var point: Vector3 = aim["point"]
	var offset: float = ((point - origin).normalized() - moved["direction"]).length()
	check(offset < 0.001, "the aim point is the reticle's own ray (%.5f off)" % offset)
	# The body is off the centre line now: the reticle is not on your own head.
	var to_body: Vector3 = (body.global_position + Vector3.UP * 1.65 - origin).normalized()
	check(to_body.dot(moved["direction"]) < 0.999,
		"the eye is not aimed at its own body any more (%.4f dot)" % to_body.dot(moved["direction"]))
	controller.camera_rig.swap()
	await settle(SETTLE_FRAMES)
	print("RANGED_SHOULDER travel=%.2f" % travel)


# --- 5. thrown steel -------------------------------------------------------

func check_throw() -> void:
	var player_id: int = controller.player_for_peer(1)
	warband.grant_gear(player_id, "dagger_ironwood")
	var worn: Dictionary = warband.equip_player(player_id, "main", "dagger_ironwood")
	check(bool(worn.get("ok", false)), "the body can wear a dagger")
	body.skill_id = "throw"
	await settle(3)
	# Booking the throw also prunes expired bolts from the preceding burst.
	var before: Array = game.projectiles.duplicate()
	var keys := InputEventKey.new()
	keys.keycode = KEY_F
	keys.pressed = true
	controller._command(keys)
	check(not game.projectiles.is_empty() and not before.has(game.projectiles.back()), "town throw launches before key-up")
	var release := InputEventKey.new()
	release.keycode = KEY_F
	release.pressed = false
	controller._input(release)
	await physics_frame
	await physics_frame
	var launched: Array = game.projectiles.filter(func(missile): return not before.has(missile))
	check(launched.size() == 1, "a throw launches exactly one new missile (%d)" % launched.size())
	if launched.size() == 1:
		var thrown = launched[0]
		check(str(thrown.get("weapon")) == "dagger",
			"and it is the dagger that left the hand (%s)" % str(thrown.get("weapon")))
		check(is_equal_approx(thrown.damage, 2.0 * body.rig.melee_damage("right")),
			"a town tap doubles the dagger hit without a wind-up")
		var guest_id: int = warband.enlist_player("Field recipient", [player_id])
		var recipient = game.spawn_peer(117, guest_id, body.global_position + Vector3.RIGHT)
		check(recipient.lodge_weapon(thrown, thrown.piece_id) and warband.roster.equipped_of(player_id).main.is_empty(),
			"lodging debits the actual worn dagger before making it recoverable")
		recipient.floor_pending = true
		check(not controller.apply_action(guest_id, "loot_stuck") and not recipient.lodged_pieces().is_empty(),
			"a loading player cannot collect the lodged item")
		recipient.floor_pending = false
		check(controller.apply_action(guest_id, "loot_stuck") and not controller.apply_action(guest_id, "loot_stuck")
			and warband.roster.equipped_of(guest_id).main == "dagger_ironwood" and not warband.pack_of(guest_id).owns("dagger_ironwood"),
			"the recipient equips the single recovered dagger")
		check_field_interactions(recipient)
		var town_post: Vector3 = game.town.global_position
		body.teleport_to(town_post, 0)
		game.sync_field_access(body)
		warband.fit_armory(player_id, "main", "dagger_ironwood", true)
		for post: Vector3 in [town_post, recipient.global_position + Vector3.RIGHT]:
			body.teleport_to(post, 0)
			game.sync_field_access(body)
			game._on_body_thrown(post + Vector3.UP, Vector3.FORWARD, 12, 1, "dagger", int(State.ITEMS.dagger_ironwood.index), false, body)
			var issued = game.projectiles.back()
			check(issued.piece_id.is_empty() and not recipient.lodge_weapon(issued, issued.piece_id),
				"practice throws can deal damage but never mint transferable equipment")


## The same field, with two patients and no ground drops. Exercise the host
## resolver and the guest's HUD separately; no network clock or sleeps needed.
func check_field_interactions(patient) -> void:
	var other_id: int = warband.enlist_player("Other patient")
	var other = game.spawn_peer(118, other_id, body.global_position + Vector3.LEFT * 2.0)
	var player_id: int = controller.player_of(body)
	patient.enter_downed()
	other.enter_downed()
	check(controller.act("revive", true) and game.revive.target_of(1) == patient,
		"a legacy press still opens on the nearest teammate")
	controller.act("revive", false)
	var named := {"pressed":true, "id":14, "target_peer":118}
	other.floor_pending = true
	check(not controller.apply_action(player_id, "revive", named) and not game.revive.channeling(1),
		"refusing the named patient never substitutes the nearer one")
	other.floor_pending = false
	check(controller.apply_action(player_id, "revive", named) and game.revive.target_of(1) == other,
		"the host validates the requested patient, not its own nearest patient")
	controller.apply_action(player_id, "revive", {"pressed":false, "id":14, "target_peer":118})
	body.floor_pending = true
	check(not controller.apply_action(player_id, "revive", named)
		and game.nearest_standing_body(body.global_position) == null,
		"a loading helper cannot channel or be targeted")
	body.floor_pending = false

	var old_view: int = body.view_tick
	game._client = true
	body.authoritative = false
	game.hud.set_status("")
	game._try_loot()
	check(game.hud.status_line().is_empty(), "K with no replica copy predicts neither failure nor recovery")
	game.interaction_reply({"kind":"loot_stuck", "ok":false})
	check(game.hud.status_line().contains("Nothing"), "the host can refuse the guest's recovery")
	game.interaction_reply({"kind":"loot_stuck", "ok":true})
	check(game.hud.status_line().contains("Pulled"), "the host can confirm recovery without a replica copy")

	var key := InputEventKey.new()
	key.keycode = KEY_R
	key.pressed = true
	game._input(key)
	var first: int = game._revive_hold.get("id", 0)
	game._tick_revive(2.0)
	check(first > 0 and not game.prompt_text().contains("%"), "a pending press has no speculative progress")
	key.pressed = false
	game._input(key)
	var start := {"kind":"revive", "id":first, "target_peer":117, "state":"started", "tick":100}
	game.interaction_reply(start)
	check(not game._reviving, "a late acceptance cannot reopen a released press")
	key.pressed = true
	game._input(key)
	var second: int = game._revive_hold.get("id", 0)
	game.interaction_reply({"kind":"revive", "id":second, "target_peer":117, "state":"refused"})
	check(second > first and not game._reviving and game.prompt_text().is_empty(),
		"a refusal clears the new press even with two nearby patients")
	game._input(key)
	start.id = game._revive_hold.get("id", 0)
	game.interaction_reply(start)
	game.interaction_reply({"kind":"revive", "id":first, "target_peer":117, "state":"cancelled"})
	game.interaction_reply({"kind":"revive", "id":start.id, "target_peer":118, "state":"complete"})
	body.view_tick = 250
	game._tick_revive(0.01)
	check(game.prompt_text().contains(patient.display_name) and game.prompt_text().contains("50%"),
		"the host start tick counts late time and only the matching hold can stop progress")
	body.view_tick = 440
	game._tick_revive(6.0)
	check(game._reviving and game.prompt_text().contains("99%") and patient.downed,
		"even past five seconds the guest awaits a host outcome and R release still works")
	game.interaction_reply({"kind":"revive", "id":start.id, "target_peer":117,
		"state":"cancelled", "reason":"hurt"})
	check(not game._reviving and game.prompt_text().is_empty() and game.hud.status_line().contains("interrupted"),
		"a host-side hit stops the guest HUD without a local damage prediction")
	game._input(key)
	start.id = game._revive_hold.get("id", 0)
	game.interaction_reply(start)
	game._tick_revive(0.1)
	key.pressed = false
	game._input(key)
	game.interaction_reply({"kind":"revive", "id":start.id, "target_peer":117, "state":"complete"})
	check(not game._reviving and not game.hud.status_line().contains("revived"),
		"releasing at 99% retires the hold before a late result arrives")
	key.pressed = true
	game._input(key)
	start.id = game._revive_hold.get("id", 0)
	game.interaction_reply(start)
	game.interaction_reply({"kind":"revive", "id":start.id, "target_peer":117, "state":"complete"})
	check(not game._reviving and game.hud.status_line().contains("revived") and patient.downed,
		"a matching completion confirms success without standing up a replica ahead of its snapshot")
	game._input(key)
	controller.active_actor = null
	game._tick_revive(0.01)
	check(not game._reviving and game.prompt_text().is_empty(), "losing the local hero drops a pending hold")
	controller.active_actor = body
	body.view_tick = old_view
	body.authoritative = true
	game._client = false
	patient.revive_from_downed()
	game.remove_peer(118)


# --- 6. the endless quiver --------------------------------------------------

## Arrows are unlimited. A bow is never refused for want of a shaft: the quiver
## is not read, a shot spends nothing, and the HUD has no arrow count to run out.
func check_quiver() -> void:
	await settle(SETTLE_FRAMES)
	check(str(body.rig.weapon) == "bow",
		"the body still holds the bow for the quiver run (%s)" % str(body.rig.weapon))

	var pack = warband.pack_of(controller.player_for_peer(1))
	pack.remove("arrow", pack.count("arrow"))
	check(pack.count("arrow") == 0, "the pack contains no shafts")

	var refusals := [0]
	controller.draw_refused.connect(func(_peer: int) -> void: refusals[0] += 1)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	await settle(4)
	var before: int = game.projectiles.size()
	controller._mouse_press(press)
	await physics_frame
	check(not bool(body.combat.quiver_empty()),
		"an empty quiver is not the body's state any more")
	check(str(body.rig.phase) in ["DRAWING", "HOLDING"],
		"the string comes up with no shaft in any quiver (%s)" % str(body.rig.phase))
	controller._mouse_release(release)
	await settle(4)
	check(game.projectiles.size() == before + 1,
		"and the arrow leaves (%d -> %d)" % [before, game.projectiles.size()])
	check(refusals[0] == 0, "nothing refuses a shot (%d line(s))" % int(refusals[0]))
	check(pack.count("arrow") == 0, "the bow fires without stored ammunition")
	check(not game.hud.purse_line().contains("arrows"),
		"the strip carries no quiver count (%s)" % game.hud.purse_line())
	# The nock-and-recover clock (0.95 s) has to run out before the next section
	# asks the hands for anything else: this test's neighbour throws a blade, and
	# a bow still recovering refuses the throw.
	await create_timer(1.2).timeout
	print("RANGED_QUIVER unlimited=1")


# --- 8. the automatic crossbow ---------------------------------------------

## Both crossbows fire on press and repeat only after their own reload.
func check_auto_crossbow() -> void:
	var player_id: int = controller.player_for_peer(1)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false

	warband.grant_gear(player_id, "xbow_auto")
	var worn: Dictionary = warband.equip_player(player_id, "main", "xbow_auto")
	check(bool(worn.get("ok", false)),
		"the body can wear the automatic crossbow (%s)" % str(worn.get("message", "")))
	await settle(4)
	check(str(body.rig.weapon) == "bow" and bool(body.rig.is_automatic()),
		"the repeater answers as an automatic in the hands (%s)" % str(body.rig.weapon))

	var shots := [0]
	body.combat.shot.connect(func(_origin: Vector3, _direction: Vector3, _speed: float,
			_charge: float) -> void: shots[0] += 1)
	var before: int = shots[0]
	controller._mouse_press(press)
	check(shots[0] == before + 1, "the first bolt fires on press")
	# One repeater cycle is about 0.46 s (recoil and reload). A second and a
	# half of held button must put more than one bolt in the air with no release.
	await create_timer(1.5).timeout
	var held: int = shots[0] - before
	check(held >= 2, "a held trigger keeps firing the repeater (%d bolt(s))" % held)
	controller._mouse_release(release)
	check(shots[0] == before + held, "button-up never launches another bolt")
	await create_timer(0.35).timeout
	var stopped: int = shots[0]
	await create_timer(0.9).timeout
	check(shots[0] == stopped,
		"and letting go ends the burst (%d -> %d)" % [stopped, shots[0]])

	# The heavy uses the same trigger, with a much longer reload.
	await create_timer(0.6).timeout
	warband.grant_gear(player_id, "xbow_heavy")
	worn = warband.equip_player(player_id, "main", "xbow_heavy")
	check(bool(worn.get("ok", false)),
		"the body can wear the windlass crossbow (%s)" % str(worn.get("message", "")))
	await settle(4)
	check(body.rig.is_automatic(), "the heavy repeats while held")
	var heavy_before: int = shots[0]
	controller._mouse_press(press)
	check(shots[0] == heavy_before + 1, "the heavy fires on the same tick as the press")
	await create_timer(0.55).timeout
	check(shots[0] == heavy_before + 1 and body.rig.phase == "RECOVER", "the heavy is reloading, not charging")
	controller._mouse_release(release)
	await create_timer(0.85).timeout
	check(shots[0] == heavy_before + 1 and body.rig.phase == "READY", "button-up finishes reload without firing again")
	print("RANGED_AUTO_CROSSBOW held=%d stopped=%d heavy=%d"
		% [held, stopped - before, heavy_before])


# --- 7. what an archer leaves behind ---------------------------------------

## The trail's archers are the wood's only resupply. A dead one carries the bow it
## was firing and a bunch of its own shafts, and the world registers the body's
## kit so the corpse screen can hand them over.
func check_archer_drop() -> void:
	var archer = load("res://scripts/warband/watcher_archer.gd").new()
	archer.name = "RangedArcherProbe"
	archer.mob_id = "hollow_warden"
	game.add_child(archer)
	await settle(2)
	check(is_instance_valid(archer), "an archer body stands up")
	var kit: Array = []
	if is_instance_valid(archer) and archer.has_method("gear_items"):
		kit = archer.gear_items()
	var shafts := 0
	for entry in kit:
		if str(entry) == "arrow":
			shafts += 1
	check(shafts >= 10 and shafts <= 20,
		"the archer's corpse carries its own quiver of 10-20 shafts (%d)" % shafts)
	check(kit.has("bow_short"), "and the bow it was firing (%s)" % str(kit))
	check(kit.has("bandage_linen"), "beside the dressing every warden wears")
	var corpse := int(game.loot.register_corpse(archer))
	check(corpse != 0, "the world registers the body as a container")
	var on_body: Array = game.loot.corpse_items(corpse)
	check(on_body.count("arrow") == shafts,
		"and books every shaft on it (%d)" % on_body.count("arrow"))
	# The bunch is the body's own, never a roll at the kill: across a trail's worth
	# of archer names every quiver lands inside 10-20, and both bounds occur.
	var counts: Array[int] = []
	for index in 60:
		counts.append(int(archer.carried_arrows(archer.mob_id, "WardenArcher%d" % index)))
	check(counts.min() == 10 and counts.max() == 20,
		"archer quivers span 10-20 shafts, got %d-%d" % [counts.min(), counts.max()])
	archer.queue_free()
	print("RANGED_ARCHER_DROP kit=%s" % str(kit))
