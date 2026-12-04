extends SceneTree
## Phase 1 regression for the soul: one player, many bodies.
##
## Every check runs against real `ArenaActor` bodies added to this SceneTree, the
## real `Warband` router and the real camera rig - never a pure function stand-in.
## The list the ticket asks for, in order: eight gear-distinct bodies, peer 2
## refused on peer 1's body, both peers keeping a body through a cycle, downed
## bodies skipped and never re-enterable, the camera riding and swooping, the
## soul ejected by a router state change and by a real `take_damage`, the peer
## released when the squad is gone, and `server_apply` unable to steal a body.

const Contracts = preload("res://scripts/warband/warband_contracts.gd")
const Controller = preload("res://scripts/warband/possession_controller.gd")
const State = preload("res://scripts/player_state.gd")
const ArmorData = preload("res://scripts/armor_data.gd")

const TEST_SAVE := "user://possession_regression_state.json"

## Eight legally equipped mercenaries whose main hands are all different: the
## only thing that may differ between bodies is what they carry.
const KITS: Array[Dictionary] = [
	{"main": "bow_short", "head": "armor_leather_head", "chest": "armor_leather_chest",
		"legs": "armor_leather_legs", "feet": "armor_leather_feet"},
	{"main": "bow_recurve", "head": "armor_mail_head", "chest": "armor_mail_chest",
		"hands": "armor_leather_hands", "feet": "armor_leather_feet"},
	{"main": "bow_long", "head": "armor_plate_head", "chest": "armor_plate_chest",
		"legs": "armor_plate_legs", "feet": "armor_plate_feet"},
	{"main": "sword_arming", "off": "shield_kite", "chest": "armor_mail_chest",
		"hands": "armor_mail_hands", "legs": "armor_leather_legs"},
	{"main": "sword_great", "head": "armor_plate_head", "chest": "armor_plate_chest",
		"feet": "armor_mail_feet"},
	{"main": "dagger_iron", "off": "sword_short", "chest": "armor_cloth_chest",
		"legs": "armor_cloth_legs", "feet": "armor_cloth_feet"},
	{"main": "staff_fire", "off": "focus_tome", "head": "armor_cloth_head",
		"hands": "armor_cloth_hands"},
	{"main": "sword_short", "off": "dagger_iron", "feet": "armor_makeshift_feet",
		"legs": "armor_makeshift_legs"},
]

var checks := 0
var failures := 0

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("POSSESSION_FAIL  ", message)

func _initialize() -> void:
	call_deferred("run")
	call_deferred("_watchdog")

## A regression that dies mid-run must not hold the harness open forever.
func _watchdog() -> void:
	await create_timer(120.0).timeout
	push_error("possession regression timed out")
	print("POSSESSION_REGRESSION checks=", checks, " failures=", failures + 1)
	quit(1)

func _remove_test_save() -> void:
	if FileAccess.file_exists(TEST_SAVE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))

func key_event(code: Key, pressed: bool = true) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	return event

func mouse_event(button: MouseButton, pressed: bool, ctrl: bool = false) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = Vector2(720, 450)
	event.ctrl_pressed = ctrl
	return event

func run() -> void:
	_remove_test_save()
	var state = root.get_node("PlayerState")
	var warband = root.get_node("Warband")
	state.save_path = TEST_SAVE
	state.reset(false)
	warband.save_path = TEST_SAVE
	warband.reset_state()
	# The soul layer is one key per place on the field, whatever the cap is: this
	# harness stands a wide field so every kit class is exercised, and the shipped
	# game fields three (`Contracts.MAX_DEPLOYMENT_CAP`).
	warband.deployment_cap = KITS.size()

	var merc_ids: Array[int] = []
	for index in KITS.size():
		var merc_id: int = warband.add_mercenary("Soul %d" % (index + 1), KITS[index])
		merc_ids.append(merc_id)
	check(merc_ids.size() == 8, "eight mercenaries join the warband")
	check(warband.alive_merc_ids().size() == 8, "and all eight are living bodies")

	# --- the arena, built in the real tree --------------------------------
	var arena := Node3D.new()
	arena.name = "PossessionFixture"
	root.add_child(arena)
	var ground := StaticBody3D.new()
	ground.name = "Ground"
	ground.collision_layer = 1
	var floor_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(120, 1, 120)
	floor_shape.shape = box
	floor_shape.position.y = -0.5
	ground.add_child(floor_shape)
	arena.add_child(ground)
	var bodies_root := Node3D.new()
	bodies_root.name = "Bodies"
	arena.add_child(bodies_root)
	var camera := Camera3D.new()
	camera.name = "ModeCamera"
	camera.current = true
	arena.add_child(camera)
	var controller = Controller.new()
	controller.name = "Soul"
	arena.add_child(controller)
	controller.setup(warband, camera, bodies_root)
	# The mode owns the pointer; the controller only reads it.
	controller.input_enabled = true
	# A HUD retargets on this signal, so every transfer and release must reach it.
	var events: Array = []
	controller.possession_changed.connect(func(peer_id: int, merc_id: int):
		events.append([peer_id, merc_id]))

	var spawn_points: Array[Vector3] = []
	for index in 8:
		spawn_points.append(Vector3(float(index) * 3.0 - 10.5, 0.0, 0.0))
	var bodies: Array = controller.spawn_mercenaries(spawn_points, true)
	await physics_frame
	check(controller.is_inside_tree() and bodies_root.is_inside_tree(),
		"the controller and its bodies live in the real tree")
	check(bodies.size() == 8, "eight real WarbandBody bodies are fielded, got %d" % bodies.size())
	check(controller.bodies().size() == 8, "the controller keeps all eight bodies")
	check(camera.get_parent() == controller.camera_rig,
		"the mode's camera is adopted by the possession rig, not duplicated")

	check_bodies(warband, controller, merc_ids)
	check_opposition(warband, controller, merc_ids, events)
	check_cycle(warband, controller, merc_ids)
	check_camera(warband, controller, merc_ids)
	check_free_look(controller)
	await check_zoom(controller, merc_ids)
	await check_router_eject(warband, controller, merc_ids)
	await check_health_eject(warband, controller, merc_ids)
	check_squad_release(warband, controller, merc_ids, events)
	check_server_apply(warband, controller, merc_ids)
	await check_live_input(warband, controller, merc_ids)
	await check_wire_movement(warband, controller, merc_ids)
	await check_moving_camera(controller, merc_ids[6])
	await check_camera_clearance(controller)
	# A retired body's arrows keep the retired source even after a new hire
	# enters a now-shorter field. No live neighbour owns the old shots.
	var outgoing = controller.body_of(merc_ids[2])
	if is_instance_valid(outgoing):
		var old_source: int = outgoing.slot
		outgoing.queue_free()
		await process_frame
		var new_id: int = warband.add_mercenary("Replacement", KITS[2])
		var recruits: Array = controller.spawn_mercenaries([Vector3(8, 0, 6)] as Array[Vector3], true, [new_id])
		check(recruits.size() == 1 and int(recruits[0].combat.source_id) != old_source,
			"a replacement never inherits a dismissed body's impacts")
		var sources := {}
		for member in controller.bodies(): sources[int(member.slot)] = true
		check(sources.size() == controller.bodies().size(), "sources stay unique after a mid-party dismissal")

	_remove_test_save()
	print("POSSESSION_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)

# --- eight bodies, eight kits ----------------------------------------------

func check_bodies(warband, controller, merc_ids: Array[int]) -> void:
	var mains: Dictionary = {}
	for index in merc_ids.size():
		var merc_id := merc_ids[index]
		var actor = controller.body_of(merc_id)
		check(actor != null, "mercenary %d has a body" % merc_id)
		if actor == null:
			continue
		check(actor.alive and actor.authoritative, "body %d is a live authoritative fighter" % merc_id)
		check(actor.is_inside_tree(), "body %d is in the scene tree" % merc_id)
		check(warband.souls.has_body(merc_id), "body %d is registered with the soul router" % merc_id)
		check(warband.souls.body_node(merc_id) == actor, "the router points at the spawned body")
		check(controller.merc_of(actor) == merc_id, "the body maps back to its mercenary")

		var kit: Dictionary = KITS[index]
		var main_id := str(kit.get("main", ""))
		mains[main_id] = true
		var loadout: Dictionary = controller.seat_loadout(merc_id)
		check(str(loadout.get("main", "")) == main_id,
			"body %d wears its own main hand, got '%s'" % [merc_id, str(loadout.get("main", ""))])
		check(str(loadout.get("off", "")) == str(kit.get("off", "")),
			"body %d wears its own off hand" % merc_id)

		# The rig itself must carry that hand: index, mode and armour bits.
		var item: Dictionary = State.ITEMS[main_id]
		var category := str(item.get("category", ""))
		var index_of := int(item.get("index", 0))
		if category == "bow":
			check(actor.rig.weapon == "bow" and actor.rig.bow_index == index_of,
				"body %d holds its bow index %d" % [merc_id, index_of])
		elif category == "staff":
			check(actor.rig.weapon == "sword" and actor.rig.staff_active,
				"body %d holds its staff" % merc_id)
		elif str(item.get("kind", "")) == "dagger":
			check(actor.rig.weapon == "dagger", "body %d holds its dagger" % merc_id)
		else:
			# A one-hander over a legal off-hand weapon is carried in dual.
			var dual := index_of <= 1 and str(kit.get("off", "")) in ["dagger_iron", "sword_short"]
			var expected_mode := "dual" if dual else "sword"
			check(actor.rig.weapon == expected_mode and actor.rig.sword_index == index_of,
				"body %d holds its sword index %d in %s mode" % [merc_id, index_of, expected_mode])

		var pieces := {}
		for slot in ArmorData.SLOTS:
			var worn := str(kit.get(slot, ""))
			pieces[slot] = int(State.ITEMS.get(worn, {}).get("set", ArmorData.NONE)) \
				if not worn.is_empty() else ArmorData.NONE
		var packed := ArmorData.pack(pieces)
		check(int(loadout.get("armor", -1)) == packed,
			"body %d's seat loadout carries its packed armour" % merc_id)
		check(actor.rig.armor_bits() == packed,
			"body %d wears exactly the armour its record names" % merc_id)
		check(str(actor.rig.trinkets.get("off", "")) == str(kit.get("off", "")),
			"body %d wears its own off-hand piece" % merc_id)
	check(mains.size() == 8, "all eight bodies carry a different main hand")

# --- peer 2 cannot take peer 1's body --------------------------------------

func check_opposition(warband, controller, merc_ids: Array[int], events: Array) -> void:
	var first: Dictionary = controller.activate(1, merc_ids[0])
	check(bool(first.get("ok", false)), "peer 1 enters body A")
	var body_a = controller.body_of(merc_ids[0])
	check(warband.souls.body_of(1) == merc_ids[0], "the router records peer 1 inside A")
	check(warband.possessed_by(1) == merc_ids[0], "the warband mirror records the possession")
	check(body_a.is_local, "the possessed body takes player input")
	check(not body_a.predicting, "the host body is simulated, never predicted")
	check(controller.active_actor == body_a, "the controller's active body is A")

	var stolen: Dictionary = controller.activate(2, merc_ids[0])
	check(not bool(stolen.get("ok", false)), "peer 2 is refused body A")
	check(str(stolen.get("reason", "")) == SoulRouter.REASON_OCCUPIED,
		"the refusal names the occupied rule, got '%s'" % str(stolen.get("reason", "")))
	check(warband.souls.body_of(1) == merc_ids[0], "a refusal leaves peer 1 where it was")
	check(warband.souls.body_of(2) == -1, "a refusal does not put peer 2 anywhere")
	check(warband.souls.occupied_by(merc_ids[0]) == 1, "A stays peer 1's body")
	check(controller.active_actor == body_a, "a refusal does not move the local camera")

	var second: Dictionary = controller.activate(2, merc_ids[1])
	check(bool(second.get("ok", false)), "peer 2 enters body B instead")
	var body_b = controller.body_of(merc_ids[1])
	check(not body_b.is_local, "a remote peer's body is not local")
	check(controller.active_actor == body_a, "peer 2's entry did not take local control")
	check(warband.possessed_by(2) == merc_ids[1], "the mirror holds both peers")
	check(events.size() == 2 and events[0] == [1, merc_ids[0]] and events[1] == [2, merc_ids[1]],
		"possession_changed fired for each successful transfer only")

# --- cycling ---------------------------------------------------------------

func check_cycle(warband, controller, merc_ids: Array[int]) -> void:
	var before_one: int = warband.souls.body_of(1)
	var before_two: int = warband.souls.body_of(2)
	var next: Dictionary = controller.cycle(1, 1)
	check(bool(next.get("ok", false)), "peer 1 cycles forward")
	var now_one: int = warband.souls.body_of(1)
	check(now_one != before_one, "cycling forward changed peer 1's body")
	check(warband.souls.body_state(now_one) == Contracts.HealthState.ALIVE,
		"the new body is alive")
	check(warband.souls.occupied_by(before_one) == 0, "the old body is released")
	check(warband.souls.occupied_by(now_one) == 1, "the new body is peer 1's")
	check(warband.souls.body_of(2) == before_two, "peer 1's cycle never touches peer 2")
	check(controller.body_of(before_one).is_local == false,
		"the released body stops taking player input")

	var back: Dictionary = controller.cycle(1, -1)
	check(bool(back.get("ok", false)), "peer 1 cycles backward")
	var now_back: int = warband.souls.body_of(1)
	check(now_back != now_one and warband.souls.body_state(now_back) == Contracts.HealthState.ALIVE,
		"cycling backward lands on another living body")

	var second_cycle: Dictionary = controller.cycle(2, 1)
	check(bool(second_cycle.get("ok", false)), "peer 2 cycles forward")
	check(warband.souls.body_of(2) != warband.souls.body_of(1),
		"two souls never share a body after a cycle")
	check(warband.souls.occupied_by(warband.souls.body_of(2)) == 2, "peer 2 owns its body")
	check(warband.souls.occupied_by(warband.souls.body_of(1)) == 1, "peer 1 owns its body")

	# A downed body is skipped by the ring and refused by a direct ask.
	check(warband.souls.body_of(3) == -1, "no third peer has entered anything")
	var victim := merc_ids[3]
	warband.souls.set_body_state(victim, Contracts.HealthState.DOWNED)
	check(warband.souls.body_state(victim) == Contracts.HealthState.DOWNED, "body D is downed")
	for step in 10:
		var direction := 1 if step % 2 == 0 else -1
		var result: Dictionary = controller.cycle(1, direction)
		check(bool(result.get("ok", false)), "cycle %d still finds a body" % step)
		var landed: int = warband.souls.body_of(1)
		check(landed != victim, "a cycle never lands on a downed body")
		check(warband.souls.body_state(landed) == Contracts.HealthState.ALIVE
			and controller.body_of(landed).alive, "every cycle lands on a living body")

	var refused: Dictionary = controller.direct(1, victim)
	check(not bool(refused.get("ok", false)), "a direct ask for a downed body is refused")
	check(str(refused.get("reason", "")) == SoulRouter.REASON_DOWNED,
		"the refusal names the downed rule")
	check(warband.souls.occupied_by(victim) == 0, "the downed body stays empty")
	warband.souls.set_body_state(victim, Contracts.HealthState.ALIVE)

# --- camera ----------------------------------------------------------------

func check_camera(warband, controller, merc_ids: Array[int]) -> void:
	# Nobody else may be standing in the body this test watches.
	warband.souls.release_peer(2, "camera test")
	var entry: Dictionary = controller.activate(1, merc_ids[0])
	check(bool(entry.get("ok", false)), "peer 1 enters body A for the camera")
	var rider = controller.body_of(merc_ids[0])
	check(controller.camera_rig.active_body() == rider, "the camera rides the possessed body")
	check(controller.camera_rig.camera.current, "the possession camera is the active camera")
	var ray: Dictionary = controller.camera_rig.aim_ray()
	var origin: Vector3 = ray.get("origin", Vector3.ZERO)
	var direction: Vector3 = ray.get("direction", Vector3.ZERO)
	check(origin.distance_to(controller.camera_rig.camera.global_position) < 0.001,
		"the aim ray starts at the camera")
	check(is_equal_approx(direction.length(), 1.0), "the aim ray is a unit direction")

	var target = controller.body_of(merc_ids[4])
	controller.camera_rig.swoop_to(target, 0.35)
	check(controller.camera_rig.active_body() == target, "a swoop retargets immediately")
	check(controller.camera_rig.camera.global_position.distance_to(controller.camera_rig.follow_point()) > 0.5,
		"the swoop has not arrived on its first frame")
	var arc_start: Vector3 = controller.camera_rig.camera.global_position
	var arc_end: Vector3 = controller.camera_rig.follow_point()
	for frame in 14:
		controller.camera_rig.update(0.035)
		if frame == 4:
			check(controller.camera_rig.camera.global_position.distance_to(arc_start.lerp(arc_end, 0.5)) < 0.08,
				"halfway through a clear swap the eye has crossed half the gap")
		if frame == 8:
			check(controller.camera_rig.camera.global_position.distance_to(arc_end) < 0.04 * arc_start.distance_to(arc_end),
				"the last tenth of the swap is a soft landing, not a catch-up frame")
	var settled: Vector3 = controller.camera_rig.camera.global_position
	check(settled.distance_to(controller.camera_rig.follow_point()) <= 1.0,
		"the swoop ends on the follow point, %.2f m away" % settled.distance_to(controller.camera_rig.follow_point()))
	check(settled.y > target.global_position.y + 0.5,
		"the settled camera stays above the body it rides")

	var second: Dictionary = controller.activate(1, merc_ids[2])
	check(bool(second.get("ok", false)), "peer 1 enters a third body")
	check(controller.camera_rig.active_body() == controller.body_of(merc_ids[2]),
		"a second activate retargets the camera")
	check(controller.camera_rig.camera.global_position.distance_to(
		controller.camera_rig.follow_point()) > 0.05, "that retarget starts an arc, not a cut")

# --- free look --------------------------------------------------------------

## The eye may look anywhere. The old range was -0.12..+0.95 rad, which is seven
## degrees of sky: a body walking under the canopy could not look at it, and could
## not look at the ground under its own feet either. Both poles are reachable now,
## the composed basis stays a rotation there, and the top of the arc is the sky
## over the shoulder rather than the inside of the body it is standing in.
func check_free_look(controller) -> void:
	var rig = controller.camera_rig
	var body = rig.active_body()
	check(body != null, "there is a body to look from")
	check(PossessionCamera.LOOK_UP <= -1.4 and PossessionCamera.LOOK_DOWN >= 1.4,
		"the arc covers eighty degrees either side of the horizon")

	# The sky.
	rig.rotate_view(0.0, -99.0)
	check(is_equal_approx(rig.pitch, PossessionCamera.LOOK_UP),
		"the look stops at the pole, not at the old ceiling")
	for frame in 20:
		rig.update(0.033)
	var eye: Vector3 = rig.camera.global_position
	var forward: Vector3 = -rig.camera.global_basis.z
	check(forward.y > 0.97, "looking up aims at the sky, forward.y %.3f" % forward.y)
	check(not is_nan(eye.x) and not is_nan(eye.y) and not is_nan(eye.z),
		"the eye at the pole is a real point")
	check(absf(rig.camera.global_basis.determinant() - 1.0) < 0.001,
		"the eye at the pole is still a rotation, not a degenerate basis")
	var flat := Vector2(eye.x - body.global_position.x, eye.z - body.global_position.z).length()
	check(flat >= PossessionCamera.BODY_STANDOFF - 0.02,
		"the top of the arc looks past the body, not through it (%.2f m out)" % flat)

	# The ground at the body's own feet.
	rig.pitch = PossessionCamera.LOOK_DOWN
	for frame in 20:
		rig.update(0.033)
	forward = -rig.camera.global_basis.z
	check(forward.y < -0.97, "looking down aims at the ground, forward.y %.3f" % forward.y)
	check(rig.camera.global_position.y > body.global_position.y,
		"looking down is from above the body, never through the floor")

	# The composed basis is the orbit at every angle: -Z is exactly -back, which is
	# what makes the reticle and the aim ray agree from boots to canopy.
	for angle in [PossessionCamera.LOOK_UP, -0.6, 0.0, 0.26, 1.2, PossessionCamera.LOOK_DOWN]:
		rig.pitch = float(angle)
		rig.update(0.033)
		var want: Vector3 = -rig._back()
		check(absf((-rig.camera.global_basis.z).dot(want) - 1.0) < 0.0005,
			"the eye looks along its own orbit at %.2f rad" % angle)
	rig.pitch = PossessionCamera.FOLLOW_PITCH

# --- ctrl + wheel: the eye in and out ---------------------------------------

## Ctrl + the wheel moves the eye along the boom the occlusion already resolves.
## The bare wheel is still the stab and the overhead, so the modifier is the whole
## difference between the two: a zoom that also swung would be a swing the player
## never asked for, and a wheel that zoomed without Ctrl would delete two cuts.
func check_zoom(controller, merc_ids: Array[int]) -> void:
	var rig = controller.camera_rig
	var entry: Dictionary = controller.activate(1, merc_ids[3])
	check(bool(entry.get("ok", false)), "peer 1 enters the sword body for the zoom")
	# A body swings off the floor, and a fresh seat is airborne until the first
	# physics tick: the plain-wheel contrast below would read a refusal instead.
	for tick in 8:
		await physics_frame
	var actor = controller.active_actor
	if actor == null:
		check(false, "the zoom needs a possessed body")
		return
	check(actor.rig.weapon in ["sword", "dagger", "dual"],
		"the wheel's own weapon is in its hands (%s)" % actor.rig.weapon)
	check(actor.is_on_floor(), "the sword body is standing")

	rig.zoom = 1.0
	rig.pitch = PossessionCamera.FOLLOW_PITCH
	var side_before: int = controller._next_swing_side
	var phase_before: String = actor.rig.phase
	for notch in 3:
		controller._unhandled_input(mouse_event(MOUSE_BUTTON_WHEEL_UP, true, true))
	check(rig.zoom < 0.7, "ctrl + wheel up pulls the eye in (zoom %.3f)" % rig.zoom)
	check(is_equal_approx(rig.boom_length(), PossessionCamera.FOLLOW_DISTANCE * rig.zoom),
		"the boom is the default distance times the zoom")
	check(controller._next_swing_side == side_before and actor.rig.phase == phase_before,
		"the zoom is not also a stab (%s)" % actor.rig.phase)
	controller._unhandled_input(mouse_event(MOUSE_BUTTON_WHEEL_DOWN, true, true))
	check(rig.zoom > 0.6 and rig.zoom < 0.86, "wheel down backs the zoom off (%.3f)" % rig.zoom)

	# The eye really is closer: the settled camera stands off the body's focus by
	# the zoomed boom, not by the one the mode was framed around.
	var focus: Vector3 = rig._focus_point()
	var zoomed: float = rig.zoom
	for frame in 30:
		rig.update(0.033)
	var near: float = rig.camera.global_position.distance_to(focus)
	rig.zoom = 1.0
	rig._boom = -1.0
	for frame in 30:
		rig.update(0.033)
	var far: float = rig.camera.global_position.distance_to(focus)
	check(near < far - 0.5,
		"a zoomed-in eye stands closer (%.2f m at zoom %.2f against %.2f m)"
			% [near, zoomed, far])

	# Both stops hold: the eye never reaches the body and never leaves the field.
	for notch in 40:
		rig.zoom_by(1)
	check(is_equal_approx(rig.zoom, PossessionCamera.ZOOM_MIN),
		"the closest zoom stops at ZOOM_MIN (%.3f)" % rig.zoom)
	for frame in 20:
		rig.update(0.033)
	var floor_distance: float = rig.camera.global_position.distance_to(rig._focus_point())
	check(floor_distance >= PossessionCamera.BODY_STANDOFF - 0.01,
		"the closest eye is still off the body (%.2f m)" % floor_distance)
	for notch in 80:
		rig.zoom_by(-1)
	check(is_equal_approx(rig.zoom, PossessionCamera.ZOOM_MAX),
		"the furthest zoom stops at ZOOM_MAX (%.3f)" % rig.zoom)

	# The same wheel with no modifier is the cut it always was. A wheel press never
	# touches `_next_swing_side` (that is the left click's alternation), so the
	# proof is the rig leaving READY on the same frame the button is pressed.
	rig.zoom = 1.0
	rig._boom = -1.0
	phase_before = actor.rig.phase
	controller._unhandled_input(mouse_event(MOUSE_BUTTON_WHEEL_UP, true))
	check(actor.rig.phase != phase_before,
		"a bare wheel is still a stab (%s -> %s)" % [phase_before, actor.rig.phase])
	check(is_equal_approx(rig.zoom, 1.0), "and a bare wheel never moves the eye")

	# A soul between bodies has no boom: the wheel is not a free-look camera.
	rig.clear()
	controller._unhandled_input(mouse_event(MOUSE_BUTTON_WHEEL_DOWN, true, true))
	check(is_equal_approx(rig.zoom, 1.0), "a soul with no body has no zoom")
	rig.follow(actor, true)

# --- eject on a router state change ---------------------------------------

## A downed body keeps its soul: the player crawls it themselves and waits to be
## picked up. Only a death moves the soul out.
func check_router_eject(warband, controller, merc_ids: Array[int]) -> void:
	controller.activate(1, merc_ids[0])
	var doomed := merc_ids[0]
	warband.souls.set_body_state(doomed, Contracts.HealthState.DOWNED)
	await physics_frame
	check(warband.souls.body_of(1) == doomed, "a downed body keeps its soul")
	check(warband.souls.occupied_by(doomed) == 1, "the downed body is still occupied")
	check(controller.merc_for_peer(1) == doomed, "the peer map still names the downed body")
	check(controller.active_actor == controller.body_of(doomed),
		"the controller keeps riding the downed body")
	warband.souls.set_body_state(doomed, Contracts.HealthState.DEAD)
	await physics_frame
	check(warband.souls.body_of(1) != doomed, "a dead body lets the soul go")
	check(warband.souls.occupied_by(doomed) == 0, "the dead body is unoccupied")
	var landed: int = warband.souls.body_of(1)
	if landed > 0:
		check(warband.souls.body_state(landed) == Contracts.HealthState.ALIVE,
			"the soul moved to a living body")
		check(controller.active_actor == controller.body_of(landed),
			"the controller follows the soul to the new body")
		check(controller.merc_for_peer(1) == landed, "the peer map names the new body")
	warband.souls.set_body_state(doomed, Contracts.HealthState.ALIVE)
	await physics_frame

# --- eject on real damage --------------------------------------------------

func check_health_eject(warband, controller, merc_ids: Array[int]) -> void:
	var entry: Dictionary = controller.activate(1, merc_ids[0])
	check(bool(entry.get("ok", false)), "peer 1 is back inside body A")
	var victim = controller.body_of(merc_ids[0])
	var before: int = warband.souls.body_of(1)
	# A campaign body is never killed by the blow itself: 300 damage on a 100
	# pool puts it on its chest for the whole bleed clock, whatever the hit was.
	victim.take_damage(300.0, 99)
	check(victim.alive and bool(victim.downed),
		"a blow that would be lethal drops a warband body instead of killing it")
	check(victim.rig.visible, "a downed body is still on screen")
	check(warband.souls.body_of(1) == before, "the downed body keeps its soul")
	check(warband.souls.body_state(before) == Contracts.HealthState.DOWNED,
		"the router records the body as downed, not dead")
	# A blow that lands on it while it is down is a finisher, and that is the only
	# thing here that ends a campaign body short of the bleed clock.
	victim.take_damage(1.0, 99)
	check(not victim.alive, "any blow that lands on a downed body finishes it")
	check(victim.rig.visible, "the corpse stays where it fell instead of vanishing")
	check(victim.rig.is_downed_pose(), "the corpse keeps the lie it fell in")
	check(victim.rig.corpse_still, "and it lies still instead of dragging itself along")
	var landed: int = warband.souls.body_of(1)
	check(landed != before and landed > 0, "the soul left the body the hit finished")
	check(warband.souls.body_state(before) == Contracts.HealthState.DEAD,
		"the finished body is dead in the router")
	check(warband.souls.occupied_by(before) == 0, "the dead body is unoccupied")
	check(controller.active_actor != victim, "the controller stopped riding the corpse")
	check(controller.active_actor != null and controller.active_actor.alive,
		"the soul is in a living body after the kill")
	var refused: Dictionary = controller.direct(1, before)
	check(not bool(refused.get("ok", false)), "a dead body cannot be re-entered")
	check(str(refused.get("reason", "")) == SoulRouter.REASON_DEAD, "the refusal names death")
	# The downed/revive worktree owns body health; the fixture stands the body
	# back up so the later ownership checks start from a clean squad.
	victim.revive()
	warband.souls.set_body_state(before, Contracts.HealthState.ALIVE)
	await physics_frame

# --- the squad is gone -----------------------------------------------------

func check_squad_release(warband, controller, merc_ids: Array[int], events: Array) -> void:
	var held: int = warband.souls.body_of(1)
	if held <= 0:
		controller.activate(1, merc_ids[5])
		held = warband.souls.body_of(1)
	for body_id in warband.souls.body_ids():
		if warband.souls.body_state(body_id) == Contracts.HealthState.ALIVE:
			# Dead, not downed: a downed body keeps its soul on purpose.
			warband.souls.set_body_state(body_id, Contracts.HealthState.DEAD)
	check(not warband.souls.is_possessed(1), "with every body gone the peer is released")
	check(warband.possessed_by(1) == -1, "the warband mirror forgets the possession")
	check(controller.active_actor == null, "no body takes input any more")
	check(not controller.camera_rig.has_target(), "the camera has nobody to ride")
	check(events.size() > 0 and events[-1] == [1, -1],
		"possession_changed reported the release to the HUD")
	var refused: Dictionary = controller.activate(1, merc_ids[2])
	check(not bool(refused.get("ok", false)), "a dead squad cannot be re-entered")
	check(str(refused.get("reason", "")) == SoulRouter.REASON_DEAD,
		"the refusal names death")
	for body_id in warband.souls.body_ids():
		warband.souls.set_body_state(body_id, Contracts.HealthState.ALIVE)

# --- server_apply ----------------------------------------------------------

func check_server_apply(warband, controller, merc_ids: Array[int]) -> void:
	var sync = controller.sync
	check(sync != null, "the controller owns the netcode half")
	warband.souls.release_peer(1, "test")
	warband.souls.release_peer(2, "test")
	var host_entry: Dictionary = controller.activate(1, merc_ids[0])
	check(bool(host_entry.get("ok", false)), "the host soul is inside body A")

	var steal: Dictionary = sync.server_apply(2, merc_ids[0])
	check(not bool(steal.get("ok", false)), "a remote peer cannot steal an occupied body")
	check(str(steal.get("reason", "")) == SoulRouter.REASON_OCCUPIED,
		"the steal is refused as occupied")
	check(warband.souls.body_of(1) == merc_ids[0], "the host's own soul is unchanged")
	check(warband.souls.occupied_by(merc_ids[0]) == 1, "the host still owns body A")
	check(warband.souls.body_of(2) == -1, "the thief gained nothing")
	check(controller.active_actor == controller.body_of(merc_ids[0]),
		"the host still controls its own body")

	var granted: Dictionary = sync.server_apply(2, merc_ids[1])
	check(bool(granted.get("ok", false)), "a free body is granted over the same path")
	check(warband.souls.body_of(2) == merc_ids[1], "peer 2 now holds body B")
	check(warband.souls.body_of(1) == merc_ids[0], "the host keeps body A")
	var peer_two_body = controller.body_of(merc_ids[1])
	check(peer_two_body.peer_id == 2 and not peer_two_body.is_local,
		"the granted body belongs to the remote peer")
	check(controller.active_actor == controller.body_of(merc_ids[0]),
		"the host did not take control of a peer's body")

# --- input reaches the possessed body -------------------------------------

func check_live_input(warband, controller, merc_ids: Array[int]) -> void:
	warband.souls.release_peer(2, "test")
	controller.activate(1, merc_ids[0])
	var before: int = warband.souls.body_of(1)
	controller._unhandled_input(key_event(KEY_BRACKETRIGHT))
	var after: int = warband.souls.body_of(1)
	check(after != before, "']' cycles the local soul through the real input handler")
	check(warband.souls.occupied_by(after) == 1, "']' moved the soul, it did not copy it")

	var ids: Array[int] = controller.living_merc_ids()
	check(ids.size() == 8, "all eight bodies are living and direct-selectable")
	controller._unhandled_input(key_event(KEY_F1))
	check(warband.souls.body_of(1) == ids[0], "F1 enters the first living body")
	controller._unhandled_input(key_event(KEY_F8))
	check(warband.souls.body_of(1) == ids[7], "F8 enters the eighth living body")
	check(controller.active_actor == controller.body_of(ids[7]),
		"F8 retargeted the camera and the input")

	# A bow body draws on LMB through the same handler the mode calls. What is in
	# its hands comes from its gear: `refresh_gear` re-dresses it from the roster,
	# and 1..5 - an admin leftover that spawned a bow, a sword, a shield and a
	# second blade out of nothing - must not answer at all.
	var bow_id := merc_ids[0]
	controller.activate(1, bow_id)
	for tick in 8:
		await physics_frame
	check(controller.active_actor != null and controller.active_actor.is_on_floor(),
		"the possessed body is standing before it draws")
	check(controller.refresh_gear(bow_id), "the roster kit re-dresses the body on demand")
	check(controller.active_actor.rig.weapon == "bow",
		"the shortbow is in its hands because its gear put it there")
	# 1/2/3 are the warband's ability slots now (deliberately not weapon keys);
	# 4 and 5 remain the admin leftovers this check exists to keep inert.
	for keycode in [KEY_4, KEY_5]:
		controller._unhandled_input(key_event(keycode))
	check(controller.active_actor.rig.weapon == "bow",
		"4-5 put no weapon on the possessed body")
	check(not controller.active_actor.rig.shield_equipped,
		"and no shield either")
	controller._unhandled_input(mouse_event(MOUSE_BUTTON_LEFT, true))
	check(controller.active_actor.rig.phase in ["DRAWING", "HOLDING"],
		"a left click starts a real bow draw on the possessed body")
	# Presses go through `_unhandled_input`, releases through `_input`, exactly
	# as the arena splits them.
	controller._input(mouse_event(MOUSE_BUTTON_LEFT, false))
	check(controller.active_actor.rig.phase != "DRAWING",
		"releasing the click leaves the draw")
	await physics_frame

# --- movement arrives from the wire path ----------------------------------

func check_wire_movement(warband, controller, merc_ids: Array[int]) -> void:
	var entry: Dictionary = controller.activate(1, merc_ids[6])
	check(bool(entry.get("ok", false)), "peer 1 enters the staff body")
	var actor = controller.active_actor
	check(actor != null and actor.authoritative, "the driven body is authoritative")
	# A menu is up, so no keyboard intent competes with the wire: this loop
	# injects the same frame a client would send, one per physics tick.
	controller.input_enabled = false
	var start: Vector3 = actor.global_position
	for tick in 12:
		controller.apply_move(merc_ids[6], Vector2(0, -1), false)
		await physics_frame
	controller.input_enabled = true
	var travelled: Vector3 = actor.global_position - start
	check(travelled.length() > 0.15, "a wired movement frame walks the possessed body (%.2f m)" % travelled.length())
	check(travelled.z < -0.1, "the body walks along the frame's direction, z=%.2f" % travelled.z)

	# The admin arena steps the squad itself, so `auto_simulate` must let it and
	# a same-tick double call must not integrate the bodies twice.
	controller.auto_simulate = false
	var frozen: Vector3 = actor.global_position
	for tick in 3:
		controller.apply_move(merc_ids[6], Vector2(0, -1), false)
		await physics_frame
	check(actor.global_position.distance_to(frozen) < 0.001,
		"auto_simulate off leaves stepping to the mode")
	var before_step: Vector3 = actor.global_position
	controller.physics_step(1.0 / 60.0)
	check(actor.global_position.distance_to(before_step) > 0.0,
		"physics_step advances the squad for the mode")
	var after_step: Vector3 = actor.global_position
	controller.physics_step(1.0 / 60.0)
	check(actor.global_position.distance_to(after_step) < 0.000001,
		"a second physics_step in the same tick does nothing")
	controller.auto_simulate = true

## Render both timelines against the real controller's 60 Hz integration. Drive
## draw time explicitly so a headless machine needn't have a 144 Hz display.
func check_moving_camera(controller: Controller, merc_id: int) -> void:
	var rig := controller.camera_rig
	var body := controller.active_actor
	var start := Vector3(0, body.global_position.y, -12)
	var rest_fov := rig.camera.fov
	controller.input_enabled = false
	rig.set_process(false)
	var peaks: Array[float] = []
	for hz: int in [60, 144]:
		body.global_position = start
		body.velocity = Vector3.ZERO
		rig.yaw = 0.0
		rig.pitch = PossessionCamera.FOLLOW_PITCH
		rig.follow(body, true)
		var resting_offset_z := rig.camera.global_position.z - body.global_position.z
		var frame := 1
		var worst_stride_error := 0.0
		var largest_fov_step := 0.0
		var last_eye := rig.camera.global_position
		var last_fov := rig.camera.fov
		for tick in 120:
			var sprint := tick < 60
			var before := body.global_position
			controller.apply_move(merc_id, Vector2.UP if sprint else Vector2.ZERO, sprint)
			await physics_frame
			var step_z := body.global_position.z - before.z
			while frame * 60 <= (tick + 1) * hz:
				var fraction := float(frame * 60 - tick * hz) / hz
				rig._present(1.0 / hz, fraction)
				var eye := rig.camera.global_position
				if tick >= 30 and tick < 59:
					# A sprint at cruise should advance on *every* draw, even
					# when there are three draws between two capsule positions.
					var expected := step_z * 60.0 / hz
					worst_stride_error = maxf(worst_stride_error, absf(eye.z - last_eye.z - expected))
				largest_fov_step = maxf(largest_fov_step, absf(rig.camera.fov - last_fov))
				last_eye = eye
				last_fov = rig.camera.fov
				frame += 1
			if tick == 59:
				check(body.global_position.z < start.z - 4.0, "the camera rode a real ground sprint")
				peaks.append(rig.camera.fov)
				var lead_z := rig.camera.global_position.z - body.global_position.z - resting_offset_z
				check(lead_z < -0.12 and lead_z > -0.4,
					"the sprint frames a little ground ahead, without trailing the body at %d Hz" % hz)
				# Warp after simulation, before the next draw. No journey via
				# the old shoulder, or one-frame FOV reset across the cut.
				body.global_position.x += 12.0
				rig._present(1.0 / hz, 0.25)
				check(absf(rig.camera.global_position.x - last_eye.x - 12.0) < 0.02,
					"a warp reseeds the eye on its first draw at %d Hz" % hz)
				check(absf(rig.camera.fov - last_fov) < 0.25, "a warp doesn't pulse the lens")
				last_eye = rig.camera.global_position
				last_fov = rig.camera.fov
		check(worst_stride_error < 0.005, "%d Hz stride error %.4f m" % [hz, worst_stride_error])
		check(peaks.back() > rest_fov + 2.0 and peaks.back() < rest_fov + 4.5,
			"sustained sprint widens the adopted lens modestly at %d Hz" % hz)
		check(absf(rig.camera.fov - rest_fov) < 0.2 and largest_fov_step < 0.25,
			"the lens opens and settles without pulses at %d Hz" % hz)
	check(absf(peaks[0] - peaks[1]) < 0.1, "sprint framing agrees at 60 and 144 Hz")
	# Smaller than CUT_DISTANCE: it is the real blink, not a distance trick,
	# that tells the follow eye to throw away its pre-integration endpoint.
	rig.begin_physics_step()
	var destination := body.global_position+Vector3.RIGHT*0.65
	body.teleport_to(destination,body.rig.global_rotation.y)
	rig._present(1.0/144.0,0.1)
	var blink_error := destination.distance_to(rig._draw_feet)
	check(blink_error < 0.001,"A 0.65 m blink at interpolation fraction .1 cuts the feet (%.5f m)" % blink_error)
	rig.rotate_view(0.8, -0.2)
	var ray := rig.aim_ray()
	var direction: Vector3 = ray.direction
	check(direction.dot(-rig._back()) > 0.9999 and rig.camera.global_position.is_equal_approx(ray.origin),
		"a shot after mouse motion gets the new centre ray without waiting for a draw")
	rig.set_process(true)
	controller.input_enabled = true

func check_camera_clearance(controller: Controller) -> void:
	var rig := controller.camera_rig
	var cam := rig.camera
	var body := controller.active_actor
	var feet := body.global_position
	var saved_near := cam.near
	controller.auto_simulate = false
	rig.set_process(false)
	rig.yaw = 0.0
	rig.pitch = 0.0
	rig.zoom = 1.0
	if rig.side < 0:
		rig.swap()
	cam.near = 0.30
	rig.follow(body, true)
	rig.update(1.0)
	var clear_eye := cam.global_position
	var focus := rig._focus_point()
	var viewport_size := cam.get_viewport().get_visible_rect().size
	# This sliver occupies the outer upper shoulder corner of the near plane,
	# but is above *both* the central aim ray and the focus-to-eye boom ray.
	var sliver := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.035, 0.035, 0.045)
	collision.shape = box
	sliver.add_child(collision)
	sliver.position = cam.project_position(viewport_size * Vector2(0.93, 0.16), cam.near)
	root.add_child(sliver)
	await physics_frame
	rig.update(0.0)
	check(cam.global_position.z < clear_eye.z - 0.18 and cam.global_position.z > clear_eye.z - 1.0,
		"a newly occupied near-plane corner retracts the drawn eye on the first solve")

	rig.rotate_view(PI * 0.5, 0.0)
	for frame in 30:
		rig.update(1.0 / 30.0)
	cam.near = 0.04
	rig.rotate_view(-PI * 0.5, 0.0)
	rig.aim_ray()
	check(cam.global_position.distance_to(clear_eye) < 0.01,
		"the narrow lens clears the sliver on the same fast turn")
	# Nothing but the optics changes between these reads, not even the tick.
	cam.near = 0.30
	rig.update(0.0)
	check(cam.global_position.z < clear_eye.z - 0.18,
		"the widened near plane cannot reuse the unobstructed narrow-lens cast")
	rig.rotate_view(PI * 0.5, 0.0)
	for frame in 30:
		rig.update(1.0 / 30.0)
	rig.rotate_view(-PI * 0.5, 0.0)
	var ray := rig.aim_ray()
	check(cam.global_position.z < clear_eye.z - 0.18 and cam.global_position.is_equal_approx(ray.origin)
			and Vector3(ray.direction).dot(Vector3.FORWARD) > 0.9999,
		"a release in the orbit input batch uses the cleared shoulder and new centre ray")

	# Start on the clear shoulder, then cross back into the same thin corner.
	rig.swap()
	for frame in 30:
		rig.update(1.0 / 30.0)
	check(cam.global_position.z > clear_eye.z - 0.01 and cam.global_position.x < focus.x,
		"the other shoulder clears the sliver")
	rig.swap()
	rig.update(0.6)
	check(cam.global_position.z < clear_eye.z - 0.18,
		"a fast shoulder crossing stops on the first draw in the sliver")

	# A shutting door is closer than the preferred body standoff. Even a zoom
	# reset and crossing to the other shoulder must leave the eye on our side.
	box.size = Vector3(2.0, 2.0, 0.06)
	sliver.global_position = focus + Vector3.BACK * 0.40
	await physics_frame
	rig.swap()
	rig.zoom_by(-3)
	rig.update(1.0 / 60.0)
	var stopped := cam.global_position
	check(stopped.z >= focus.z - 0.001 and stopped.z < sliver.global_position.z - box.size.z * 0.5,
		"a shut door beats the preferred minimum boom and body standoff immediately")
	sliver.queue_free()
	await process_frame
	await physics_frame
	rig.update(1.0 / 60.0)
	var recovered := cam.global_position.distance_to(focus) - stopped.distance_to(focus)
	check(recovered > 0.0 and recovered <= PossessionCamera.BOOM_OUT_RATE / 60.0 + 0.001,
		"removing a door releases only one draw of spring travel (%.3f m)" % recovered)
	for frame in 120:
		rig.update(1.0 / 30.0)
	check(absf(cam.global_position.z - focus.z - rig.boom_length()) < 0.01,
		"the spring returns all the way to the zoomed shoulder after the door opens")
	check(body.global_position.is_equal_approx(feet), "camera clearance never moves the rider")
	cam.near = saved_near
	rig.swap()
	rig.zoom = 1.0
	rig.set_process(true)
	controller.auto_simulate = true
