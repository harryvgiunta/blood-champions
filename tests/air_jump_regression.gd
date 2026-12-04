extends SceneTree
## Real capsules, input edges, run cards and the two ends of the numbered frame
## stream. No display or network socket required.
const Actor = preload("res://scripts/warband/warband_body.gd")
const Controller = preload("res://scripts/warband/possession_controller.gd")
const RunPlayer = preload("res://scripts/roguelite/run_player.gd")
const DT := 1.0 / 60.0

var world := Node3D.new()
var host := Actor.new()
var controls := Controller.new()
var run_kit := RunPlayer.new()
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func box(center: Vector3, size: Vector3) -> void:
	var floor_body := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	floor_body.add_child(collider)
	floor_body.position = center
	world.add_child(floor_body)

func tick(count := 1) -> void:
	for i in count:
		host.step(DT, [host])
		host.rig.advance_animation(DT)

func space(echo := false, shift := false) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_SPACE
	event.pressed = true
	event.shift_pressed = shift
	event.echo = echo
	controls._unhandled_input(event)

func settle(at := Vector3.ZERO) -> void:
	host.spawn_point = at
	host.revive()
	tick(30)
	check(host.is_on_floor(), "The body stands on a physical floor")

func run() -> void:
	root.add_child(world)
	box(Vector3(0, -0.5, 0), Vector3(32, 1, 32))
	box(Vector3(-8, 2.65, 0), Vector3(3, 0.2, 3))
	host.authoritative = true
	world.add_child(host)
	host.configure(2, "Boots", Vector3.ZERO)
	host.rig.set_physics_process(false)
	controls.auto_simulate = false
	world.add_child(controls)
	controls.active_actor = host
	run_kit.bind(host, null, 2, 1, "", "")
	await physics_frame
	for stacks in range(6):
		if stacks > 0:
			check(run_kit.engine.add_mod("double_jump"), "The run accepts stack %d" % stacks)
		flight(stacks)
	ceiling_and_roll()
	life_boundaries()
	network_flight()
	run_kit.unbind()
	settle()
	host.position.x = 20.0 # Same height as the old floor, but beyond its edge.
	space()
	tick()
	check(not host.is_on_floor() and host.velocity.y < 0.0,
		"A handoff above a gap cannot launch from a cached floor on the other side")
	run_kit.free()
	world.free()
	print("AIR_JUMP_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func flight(stacks: int) -> void:
	settle()
	space()
	tick()
	check(not host.is_on_floor() and host.velocity.y > 6.0, "Normal takeoff is free at %d stacks" % stacks)
	var before := host.velocity.y
	for held in 10:
		space(true)
		tick()
		check(host.velocity.y < before, "Held Space does not fire an air jump")
		before = host.velocity.y
	for n in stacks:
		space(false, n % 2 == 1) # Holding sprint does not turn a paid kick into a second roll.
		tick()
		check(host.velocity.y > before + 0.5 and not host.roll.active,
			"Press %d/%d delivers a real new impulse" % [n + 1, stacks])
		tick(8)
		before = host.velocity.y
	for modifier in [false, true]:
		space(false, modifier)
		tick()
		check(host.velocity.y < before and not host.roll.active,
			"Neither Space nor Shift+Space buys a free lift after %d charges" % stacks)
		before = host.velocity.y
	tick(120)
	check(host.is_on_floor() and absf(host.position.y) < 0.02, "Gravity returns the capsule to support")
	space()
	tick(11)
	before = host.velocity.y
	space()
	tick()
	check((host.velocity.y > before) == (stacks > 0), "Actual landing refills this card, not an extra ground jump")

func ceiling_and_roll() -> void:
	settle(Vector3(-8, 0, 0))
	space()
	tick(2)
	space()
	var hit := false
	var top := host.position.y
	for frame in 20:
		tick()
		if host.is_on_ceiling():
			hit = true
			check(not host.air.grounded and host.air.spent == 1, "A ceiling does not replenish the kick")
		top = maxf(top, host.position.y)
	check(hit and top < 0.78, "The air kick hits the low roof; it cannot teleport the capsule through")
	settle()
	space(false, true)
	tick(10)
	check(host.roll.active and not host.is_on_floor(), "Ground Shift+Space still commits to its flip")
	var before := host.velocity.y
	space()
	tick()
	check(not host.roll.active and host.air.spent == 1 and host.velocity.y > before,
		"A separate press opens the flip into a paid kick before it lands")
	check(not host.rig._grounded and host.rig._air_time < 0.15,
		"Re-launch cues the takeoff posture without toggling the rig grounded")

func life_boundaries() -> void:
	host.enter_downed()
	var down_y := host.position.y
	space()
	tick(3)
	check(host.downed and host.position.y < down_y and host.velocity.y < 0.0,
		"A downed fighter falls instead of hanging or jumping")
	host.revive_from_downed()
	space()
	tick()
	check(host.velocity.y <= 0.0, "Revival above ground waits for actual support")
	tick(90)
	space()
	tick(8)
	host.reset_network_frames()
	space()
	var before := host.velocity.y
	tick()
	check(host.velocity.y < before, "Passing the seat in mid-air cannot refill the new owner's jumps")
	tick(90)
	space()
	tick(8)
	run_kit.unbind()
	run_kit.bind(host, null, 2, 1, "", "")
	run_kit.engine.add_mod("double_jump", 2)
	before = host.velocity.y
	space()
	tick()
	check(host.velocity.y < before, "A second run does not inherit the old flight")
	host.enter_downed()
	host.expendable = true # A hireling, unlike a held run soul, can be finished.
	host.take_damage(1.0, 1)
	check(not host.alive, "A finisher really ended the test life")
	host.spawn_point = Vector3(0, 2, 0)
	host.revive()
	space()
	tick()
	check(host.velocity.y < 0.0, "A respawn in the air is not a landing")

func network_flight() -> void:
	settle()
	var guest := Actor.new()
	world.add_child(guest)
	guest.rig.set_physics_process(false)
	guest.predicting = true
	guest.configure(2, "Guest", Vector3.ZERO)
	guest.apply_snapshot(host.snapshot(), 1)
	# Lose the takeoff packet. The next move carries both that press and its
	# exact original frame number, not a second reliable action.
	guest.predict_action("jump", false)
	guest.update_input(Vector2.ZERO, false)
	guest.predicted_step(DT, [guest])
	guest.update_input(Vector2.ZERO, false)
	guest.predicted_step(DT, [guest])
	var seq := guest.latest_prediction_seq()
	var redundant := guest.input_history()
	host.accept_network_input(Vector2.ZERO, false, seq, -1, redundant, guest.latest_jump_word())
	tick(2)
	check(host.position.distance_to(guest.position) < 0.01 and host.velocity.y > 6.0,
		"A lost ground press is recovered by the numbered history")
	# A small external shove makes the ACK disagree with the guest. It reaches
	# the owner after the first paid midair kick and must replay that press once.
	host.position.x += 0.38
	var verdict := {}
	for frame in 15:
		if frame == 10:
			guest.predict_action("jump", false)
		guest.update_input(Vector2.ZERO, false)
		seq = guest.latest_prediction_seq()
		redundant = guest.input_history()
		var word := guest.latest_jump_word()
		host.accept_network_input(Vector2.ZERO, false, seq, -1, redundant, word)
		host.accept_network_input(Vector2.ZERO, false, seq, -1, redundant, word)
		tick()
		guest.predicted_step(DT, [guest])
		if frame == 7:
			verdict = host.snapshot()
	check(guest.air.spent == 1 and host.air.spent == 1, "Duplicate datagrams cannot duplicate an air charge")
	guest.reconcile(verdict, [guest])
	check(guest.prediction_corrections == 1 and guest.position.distance_to(host.position) < 0.015
		and absf(guest.velocity.y - host.velocity.y) < 0.01 and guest.air.spent == 1,
		"Rewind of a real ACK replays the pending kick once, at its original frame")
	guest.reconcile(verdict, [guest])
	check(guest.prediction_corrections == 1, "A repeated ACK is not another replay")
	for n in 2:
		guest.predict_action("jump", false)
		guest.update_input(Vector2.ZERO, false)
		host.accept_network_input(Vector2.ZERO, false, guest.latest_prediction_seq(), -1,
			guest.input_history(), guest.latest_jump_word())
		var before := guest.velocity.y
		tick()
		guest.predicted_step(DT, [guest])
		check(guest.air.spent == 2 and host.air.spent == 2 and (guest.velocity.y > before) == (n == 0)
			and guest.position.distance_to(host.position) < 0.015,
			"Only one remaining paid kick after correction (press %d)" % (n + 1))
	# The host acquires another stack. The guest has not heard yet, so pose
	# and velocity at this ACK agree but the future it predicted is wrong.
	run_kit.engine.add_mod("double_jump")
	guest.update_input(Vector2.ZERO, false)
	host.accept_network_input(Vector2.ZERO, false, guest.latest_prediction_seq(), -1, guest.input_history())
	tick()
	guest.predicted_step(DT, [guest])
	verdict = host.snapshot()
	guest.predict_action("jump", false)
	guest.update_input(Vector2.ZERO, false)
	host.accept_network_input(Vector2.ZERO, false, guest.latest_prediction_seq(), -1,
		guest.input_history(), guest.latest_jump_word())
	tick()
	guest.predicted_step(DT, [guest])
	check(guest.air.spent == 2 and host.air.spent == 3, "Only the host initially knows about the new stack")
	guest.reconcile(verdict, [guest])
	check(guest.air.spent == 3 and guest.position.distance_to(host.position) < 0.015
		and absf(guest.velocity.y - host.velocity.y) < 0.01,
		"A budget-only correction evaluates the original denied press without a new key-down")
	guest.free()
