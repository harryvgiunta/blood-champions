extends SceneTree
## Player ownership, authority-side controls, and the real shoulder camera.
const Controller = preload("res://scripts/warband/possession_controller.gd")
const Arrow = preload("res://scripts/arrow.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")

const TEST_SAVE := "user://possession_regression_state.json"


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
	var host_id: int = warband.ensure_host_player()
	var guest_id: int = warband.enlist_player("Guest", [host_id])
	warband.fit_armory(host_id, "main", "sword_makeshift", true)
	warband.fit_armory(guest_id, "main", "bow_twig", true)
	warband.roster.set_health(guest_id, 37.0)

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
	var events: Array = []
	controller.possession_changed.connect(func(peer_id: int, player_id: int):
		events.append([peer_id, player_id]))
	var host = controller.spawn_player(1, host_id, Vector3.ZERO, true)
	var guest_peer := 730
	var guest = controller.spawn_player(guest_peer, guest_id, Vector3(8, 0, 0), true)
	await physics_frame
	check(controller.is_inside_tree() and bodies_root.is_inside_tree(),
		"the controller and its bodies live in the real tree")
	check(controller.body_for_peer(1) == host and controller.player_of(host) == host_id,
		"the host controls its own character")
	check(controller.body_of(guest_id) == guest and controller.player_for_peer(guest_peer) == guest_id,
		"a network peer is distinct from its saved character ID")
	check(is_equal_approx(guest.health, 37.0), "joining restores the guest's saved health")
	check(controller.spawn_player(1, host_id, Vector3(5, 0, 0), true) == host,
		"repeated assignment does not move or replace the host")
	check(controller.spawn_player(guest_peer + 1, host_id, Vector3.ZERO, true) == null
		and controller.spawn_player(1, guest_id, Vector3.ZERO, true) == null,
		"a bound peer or character cannot be claimed again")
	check(events == [[1, host_id], [guest_peer, guest_id]] and controller.bodies().size() == 2,
		"repeated or conflicting assignments do not register extra bodies")
	check(camera.get_parent() == controller.camera_rig,
		"the mode's camera is adopted by the possession rig, not duplicated")

	check(controller.active_actor == host and host.is_local and not guest.is_local,
		"only the host's character receives local input")
	check(host.rig.weapon == "sword" and guest.rig.weapon == "bow",
		"both bodies wear the weapon of their own character")
	check_camera(controller)
	check_free_look(controller)
	await check_live_input(controller, host_id, guest_id)
	await check_wire_movement(controller, host_id)
	await check_moving_camera(controller, host_id)
	await check_zoom(controller)
	await check_camera_clearance(controller)
	await check_strafe(controller)
	warband.fit_armory(host_id, "main", "staff_fire", true)
	host.revive()
	controller._unhandled_input(mouse_event(MOUSE_BUTTON_RIGHT, true))
	check(host.ability.casting_spell and host.ability.active_id == AbilityRules.primary_starter(host.rig)
		and not host.rig.has_melee("right"), "staff right click casts its starter without a physical swing")
	# A spectator can follow the living teammate, but cannot drive or attack as them.
	host.take_damage(300.0, 99)
	check(host.alive and host.downed and controller.active_actor == host,
		"a downed player retains control of their crawl")
	host.take_damage(1.0, 99)
	await physics_frame
	await physics_frame
	check(not host.alive and controller.body_for_peer(1) == host and controller.player_for_peer(1) == host_id,
		"death does not transfer ownership")
	check(controller.focus_body() == guest and controller.watched_peer() == guest_peer,
		"the camera can spectate the remaining player")
	check(not controller.act("staff", guest.position) and not guest.is_local,
		"a spectator cannot send an attack from the watched character")
	controller.remove_player(guest_peer)
	check(controller.body_for_peer(guest_peer) == null and controller.body_of(guest_id) == null,
		"a departed peer leaves no controllable body")
	check(events.back() == [guest_peer, -1], "disconnect notifies the scene")
	host.revive()
	# Revive places the capsule above the floor. Medicine requires a landed body.
	for tick in 60:
		await physics_frame
		if host.is_on_floor() and controller.camera_rig.active_body() == host:
			break
	check(host.is_on_floor(), "the revived character landed before using medicine")
	check(controller.camera_rig.active_body() == host, "revival returns the view to the same character")
	host.health = host.max_health * 0.5
	var stock: int = warband.add_supply("bandage")
	controller._unhandled_input(key_event(KEY_Z))
	check(host.consume_kind == "bandage" and warband.supply_count("bandage") == stock - 1,
		"the medicine key spends one bandage for the active player")

	_remove_test_save()
	print("POSSESSION_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)

func check_camera(controller) -> void:
	var rider = controller.active_actor
	check(controller.camera_rig.active_body() == rider, "the camera rides the possessed body")
	check(controller.camera_rig.camera.current, "the possession camera is the active camera")
	var ray: Dictionary = controller.camera_rig.aim_ray()
	var origin: Vector3 = ray.get("origin", Vector3.ZERO)
	var direction: Vector3 = ray.get("direction", Vector3.ZERO)
	check(origin.distance_to(controller.camera_rig.camera.global_position) < 0.001,
		"the aim ray starts at the camera")
	check(is_equal_approx(direction.length(), 1.0), "the aim ray is a unit direction")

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
func check_zoom(controller) -> void:
	var rig = controller.camera_rig
	# A body swings off the floor, and a fresh seat is airborne until the first
	# physics tick: the plain-wheel contrast below would read a refusal instead.
	for tick in 8:
		await physics_frame
	var actor = controller.active_actor
	if actor == null:
		check(false, "the zoom needs a possessed body")
		return
	check(actor.rig.weapon == "sword",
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

func check_live_input(controller, host_id: int, guest_id: int) -> void:
	var host = controller.body_of(host_id)
	var guest = controller.body_of(guest_id)
	check(not controller._command(key_event(KEY_R)) and not controller._command(key_event(KEY_T)),
		"the skill controller leaves R for world interactions and T unbound")
	check(not controller.apply_action(guest_id, "cover", Vector3.FORWARD), "the host rejects a retired cover command")
	for keycode in [KEY_BRACKETLEFT, KEY_BRACKETRIGHT, KEY_F1, KEY_F2, KEY_1, KEY_0, KEY_TAB]:
		controller._unhandled_input(key_event(keycode))
	check(controller.active_actor == host and host.rig.weapon == "sword" and not guest.is_local,
		"retired keys neither change character nor replace the main weapon")
	var aim: Vector3 = guest.position + Vector3(0, 1.5, -12)
	check(not controller.apply_action(guest_id, "ability", 0) and not controller.apply_action(guest_id, "swap_set")
		and not controller.apply_action(guest_id, "step", Vector3.RIGHT), "retired network verbs cannot activate a skill or sidestep")
	check(controller.apply_action(guest_id, "draw", aim) and guest.rig.phase in ["DRAWING", "HOLDING"],
		"a bow press draws the remote player's bow on the host")
	controller.apply_action(guest_id, "release", aim)
	check(guest.rig.phase != "DRAWING", "the host releases that same player's bow")
	await physics_frame

func held_key(code: Key, down: bool, shift := false) -> void:
	var event := key_event(code, down)
	event.shift_pressed = shift
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func check_strafe(controller: Controller) -> void:
	var actor := controller.active_actor
	actor.revive()
	controller.camera_rig.rotate_view(0.65 - controller.camera_rig.yaw, 0.0)
	for tick in 30: await physics_frame
	var forward := controller.view_forward()
	var right := forward.cross(Vector3.UP)
	for key in [KEY_Q, KEY_E]:
		var side := right if key == KEY_E else -right
		var start := actor.global_position
		var wind := actor.stamina
		held_key(key, true)
		for tick in 36: await physics_frame
		var travel := actor.global_position - start
		check(travel.dot(side) > 2.5 and absf(travel.dot(forward)) < 0.05 and actor.is_on_floor()
			and (-actor.rig.global_basis.z).dot(forward) > 0.99 and actor.stamina == wind,
			"Holding %s strafes continuously without turning or spending stamina" % OS.get_keycode_string(key))
		held_key(KEY_W, true)
		for tick in 3: await physics_frame
		check(actor.move_direction.is_equal_approx(Vector2(side.x + forward.x, side.z + forward.z).normalized()),
			"Forward and strafe combine without a diagonal speed bonus")
		var shot := Arrow.new()
		actor.get_parent().add_child(shot)
		shot.hit_mask = actor.collision_layer
		shot.gravity_scale = 0.0
		shot.launch(actor.global_position + Vector3.UP * 1.2 + forward * 4.0, -forward, 24.0, 10.0, [])
		held_key(KEY_SHIFT, true)
		held_key(KEY_SPACE, true, true)
		held_key(KEY_SPACE, false, true)
		held_key(KEY_SHIFT, false)
		held_key(key, false)
		start = actor.global_position
		for tick in 14: await physics_frame
		travel = actor.global_position - start
		check(actor.roll.active and not actor.is_on_floor() and travel.dot(side) > 1.6
			and absf(travel.dot(forward)) < 0.05, "A strafe dive clears the attack lane even while W stays held")
		check(shot.flying and (shot.global_position - start).dot(forward) < 0.0 and actor.health == actor.max_health,
			"The incoming projectile passes the original position without hitting the diving player")
		shot.queue_free()
		held_key(KEY_W, false)
		for tick in 50: await physics_frame
		check(actor.velocity.is_zero_approx() and actor.is_on_floor(), "Released strafe does not restart after the dive")

# --- movement arrives from the wire path ----------------------------------

func check_wire_movement(controller, player_id: int) -> void:
	var actor = controller.active_actor
	check(actor != null and actor.authoritative, "the driven body is authoritative")
	# A menu is up, so no keyboard intent competes with the wire: this loop
	# injects the same frame a client would send, one per physics tick.
	controller.input_enabled = false
	var start: Vector3 = actor.global_position
	for tick in 12:
		controller.apply_move(player_id, Vector2(0, -1), false)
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
		controller.apply_move(player_id, Vector2(0, -1), false)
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
func check_moving_camera(controller: Controller, player_id: int) -> void:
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
			controller.apply_move(player_id, Vector2.UP if sprint else Vector2.ZERO, sprint)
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
