extends SceneTree
## Real capsules, input edges, run cards and the two ends of the numbered frame
## stream. No display or network socket required.
const Actor = preload("res://scripts/warband/warband_body.gd")
const Controller = preload("res://scripts/warband/possession_controller.gd")
const RunPlayer = preload("res://scripts/roguelite/run_player.gd")
const Abilities = preload("res://scripts/warband/warband_abilities.gd")
const State = preload("res://scripts/player_state.gd")
const JumpEnergy = preload("res://scripts/vfx/jump_energy.gd")
const ProcFixture = preload("res://tests/combat_proc_fixture.gd")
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
	box(Vector3(8, 2.04, 0), Vector3(3, 0.2, 3)) # Upright capsule fits, strike hop doesn't.
	host.authoritative = true
	world.add_child(host)
	host.configure(2, "Boots", Vector3.ZERO)
	host.rig.set_physics_process(false)
	controls.auto_simulate = false
	world.add_child(controls)
	controls.active_actor = host
	await physics_frame
	flight(0) # Town: no run kit or perk.
	run_kit.bind(host, null, 2, 1, "sword_great")
	for stacks in range(6):
		if stacks > 0:
			check(run_kit.engine.add_mod("double_jump"), "The run accepts stack %d" % stacks)
		flight(stacks)
	ceiling_and_roll()
	life_boundaries()
	network_flight()
	await replica_jump_energy()
	await discipline_jump()
	heavy_skills()
	wheel_chop()
	await clone_slam()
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
	var clouds := get_node_count_in_group(JumpEnergy.GROUP)
	space()
	tick()
	check(not host.is_on_floor() and host.velocity.y > 6.0, "Normal takeoff is free at %d stacks" % stacks)
	check(get_node_count_in_group(JumpEnergy.GROUP) == clouds, "The initial ground jump draws no energy cloud")
	var before := host.velocity.y
	for held in 10:
		space(true)
		tick()
		check(host.velocity.y < before, "Held Space does not fire an air jump")
		before = host.velocity.y
	check(get_node_count_in_group(JumpEnergy.GROUP) == clouds, "Held Space does not turn takeoff into an air-jump cloud")
	var charges := 1 + stacks
	var headings := [Vector2.RIGHT, Vector2(-1, -1), Vector2.ZERO]
	var cardinal_speed := 0.0
	for n in charges:
		var heading: Vector2 = headings[n % headings.size()]
		host.accept_network_input(heading, false)
		clouds = get_node_count_in_group(JumpEnergy.GROUP)
		var feet: Vector3 = host.rig.global_position
		space(false, n % 2 == 1) # Holding sprint does not turn a paid kick into a second roll.
		tick()
		check(get_node_count_in_group(JumpEnergy.GROUP) == clouds + 1,
			"Each paid air jump draws one new cloud")
		var puff: Node3D = get_nodes_in_group(JumpEnergy.GROUP).back()
		check(puff.global_position.distance_to(feet + Vector3.DOWN * 0.12) < 0.001,
			"An air-jump cloud sits below the airborne feet, not on the floor")
		check(host.velocity.y > before + 0.5 and not host.roll.active,
			"Press %d/%d delivers a real new impulse" % [n + 1, charges])
		var flat := Vector2(host.velocity.x, host.velocity.z)
		if n == 0:
			cardinal_speed = flat.length()
			check(cardinal_speed >= Actor.WALK_SPEED, "The air jump launches sideways immediately")
		check(flat.is_equal_approx(heading.normalized() * cardinal_speed),
			"The kick replaces momentum: equal speed on diagonals, no drift on neutral")
		space(true)
		tick(8)
		check(get_node_count_in_group(JumpEnergy.GROUP) == clouds + 1
			and puff.global_position.distance_to(feet + Vector3.DOWN * 0.12) < 0.001,
			"Held Space adds no cloud, and the air-jump cloud stays behind as the player moves")
		before = host.velocity.y
	for modifier in [false, true]:
		clouds = get_node_count_in_group(JumpEnergy.GROUP)
		space(false, modifier)
		tick()
		check(get_node_count_in_group(JumpEnergy.GROUP) == clouds, "An exhausted jump draws no cloud")
		check(host.velocity.y < before and not host.roll.active,
			"Neither Space nor Shift+Space buys a free lift after %d charges" % charges)
		before = host.velocity.y
	tick(120)
	check(host.is_on_floor() and absf(host.position.y) < 0.02, "Gravity returns the capsule to support")
	space()
	tick(11)
	before = host.velocity.y
	space()
	tick()
	check(host.velocity.y > before and host.air.spent == 1, "Landing restores the airborne jump")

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
	run_kit.bind(host, null, 2, 1, "sword_great")
	run_kit.engine.add_mod("double_jump") # Two air jumps: one innate, one from the card.
	before = host.velocity.y
	space()
	tick()
	check(host.velocity.y < before, "A second run does not inherit the old flight")
	host.enter_downed()
	host._die(1)
	check(not host.alive, "death ends the current flight")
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
		var direction := Vector2(-0.6, 0.8) if frame == 10 else Vector2.ZERO
		if frame == 10:
			guest.predict_action("jump", false)
		guest.update_input(direction, false)
		seq = guest.latest_prediction_seq()
		redundant = guest.input_history()
		var word := guest.latest_jump_word()
		host.accept_network_input(direction, false, seq, -1, redundant, word)
		host.accept_network_input(direction, false, seq, -1, redundant, word)
		tick()
		guest.predicted_step(DT, [guest])
		if frame == 7:
			verdict = host.snapshot()
	check(guest.air.spent == 1 and host.air.spent == 1, "Duplicate datagrams cannot duplicate an air charge")
	var clouds := get_node_count_in_group(JumpEnergy.GROUP)
	guest.reconcile(verdict, [guest])
	check(guest.prediction_corrections == 1 and guest.position.distance_to(host.position) < 0.015
		and guest.velocity.distance_to(host.velocity) < 0.01 and guest.air.spent == 1,
		"Rewind replays the pending kick once with its original heading, even after WASD is released")
	check(get_node_count_in_group(JumpEnergy.GROUP) == clouds, "Correction replay does not redraw the paid kick")
	guest.reconcile(verdict, [guest])
	check(guest.prediction_corrections == 1, "A repeated ACK is not another replay")
	check(get_node_count_in_group(JumpEnergy.GROUP) == clouds, "A repeated ACK draws no second cloud")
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

func replica_jump_energy() -> void:
	settle()
	var guest := Actor.new()
	world.add_child(guest)
	guest.rig.set_physics_process(false)
	guest.apply_snapshot(host.snapshot(), 1)
	space()
	tick()
	var clouds := get_node_count_in_group(JumpEnergy.GROUP)
	var state := host.snapshot()
	guest.apply_snapshot(state, 2)
	check(get_node_count_in_group(JumpEnergy.GROUP) == clouds, "A remote player's initial jump draws no cloud")
	guest.apply_snapshot(state, 3)
	guest.apply_snapshot(state, 2)
	check(get_node_count_in_group(JumpEnergy.GROUP) == clouds, "Repeated ground-jump snapshots remain cloud-free")
	tick(8)
	space()
	tick()
	clouds = get_node_count_in_group(JumpEnergy.GROUP)
	guest.apply_snapshot(host.snapshot(), 4)
	check(get_node_count_in_group(JumpEnergy.GROUP) == clouds + 1, "A remote air jump draws a fresh cloud")
	guest.apply_snapshot(host.snapshot(), 5)
	guest.apply_snapshot(host.snapshot(), 4)
	check(get_node_count_in_group(JumpEnergy.GROUP) == clouds + 1, "Duplicate and old air-jump snapshots cannot repeat the cloud")
	var puff: Node = get_nodes_in_group(JumpEnergy.GROUP).back()
	var late := Actor.new()
	world.add_child(late)
	late.rig.set_physics_process(false)
	late.apply_snapshot(host.snapshot(), 4)
	check(get_node_count_in_group(JumpEnergy.GROUP) == clouds + 1, "Joining mid-flight does not invent an old jump")
	settle()
	space()
	for kick in 2:
		tick(8)
		space()
		tick()
	tick()
	clouds = get_node_count_in_group(JumpEnergy.GROUP)
	guest.apply_snapshot(host.snapshot(), 6)
	check(get_node_count_in_group(JumpEnergy.GROUP) == clouds, "A new flight epoch is a baseline, not a remote jump")
	puff._process(JumpEnergy.SECONDS)
	await process_frame
	check(not is_instance_valid(puff), "The energy cloud removes itself after dissipating")
	guest.free()
	late.free()

func start_reference_strike(id: String) -> bool:
	if not ProcFixture.prepare(host, "sword_great", id): return false
	# Reference arcs use the authored cadence. The beat may land just after
	# an exact tick boundary once the weapon interval is converted to a rate.
	host.rig.run_rate_scale = 1.0
	host.rig.run_rate_scale = host.rig.swing_interval("right", "diagonal_right") / float(Actor.AbilityRules.by_id(id).duration)
	return host.combat.begin_melee("right", "diagonal_right") and host.ability.active_id == id

func start_leaping_strike() -> void:
	check(start_reference_strike("fault_stamp"), "a greatsword attack procs its leaping discipline")

func takeoff_tick() -> bool:
	var now: float = host.ability.elapsed
	return host.ability.active and now < 0.15 and now + DT * host.ability.playback_rate >= 0.15

func step_to_takeoff() -> void:
	for frame in 64:
		if takeoff_tick(): return
		tick()
	check(false, "Fault Stamp reaches its authored 0.15 s takeoff beat")

func discipline_jump() -> void:
	settle()
	host.rig.apply_loadout(State.build_loadout("sword_great", "", {}))
	var abilities := Abilities.new()
	world.add_child(abilities)
	abilities.setup(world, controls)
	abilities.bind_body(host)
	var victim := Actor.new()
	victim.authoritative = true
	victim.slot = host.slot + 1
	world.add_child(victim)
	victim.configure(3, "Target", Vector3(0, 0, -1.4))
	victim.rig.set_physics_process(false)
	await physics_frame
	host.combat.aim_point = victim.get_aim_position()
	var hit_times: Array[float] = []
	victim.struck_by.connect(func(_who):
		hit_times.append(host.ability.elapsed)
		check(host.is_on_floor(), "The damaging ring lands after the capsule, not at the apex"))
	start_leaping_strike()
	var floor_y := host.position.y
	var apex := floor_y
	var launches := 0
	var land_time := 0.0
	var budget: int = host.air.capacity
	for frame in 64:
		var on_floor := host.is_on_floor()
		var takeoff := takeoff_tick()
		if takeoff:
			check(not host.combat.begin_melee("right", "diagonal_right"), "the attack cannot restart before contact")
		tick()
		apex = maxf(apex, host.position.y)
		if on_floor and not host.is_on_floor():
			launches += 1
			check(takeoff and host.velocity.y > 9.0 and host.velocity.y < 10.5,
				"Only the first tick crossing 0.15 launches the capsule")
		if not host.is_on_floor():
			check(host.air.spent == 0 and host.air.capacity == budget and host.rig.position.is_zero_approx(),
				"The rig rises with the collider without spending or granting an air jump")
		elif not on_floor:
			land_time = host.ability.elapsed
	check(launches == 1 and apex - floor_y > 0.70 and apex - floor_y < 1.0
		and land_time >= 0.45 and land_time < 0.49, "One full-height ballistic arc returns to support before impact")
	check(hit_times.size() == 1 and hit_times[0] >= 0.49 and hit_times[0] < 0.49 + DT
		and victim.health < victim.max_health, "Exactly one authoritative blow, on the authored damage beat")
	abilities.free()
	victim.free()

	settle()
	start_leaping_strike()
	step_to_takeoff()
	host.ability.cancel()
	tick()
	check(host.is_on_floor(), "Canceling on the last windup frame leaves no queued lift")
	settle(Vector3(8, 0, 0))
	start_leaping_strike()
	step_to_takeoff()
	tick()
	check(host.is_on_floor(), "A low roof skips the hop without canceling the strike")
	host.position.x = 0.0
	tick()
	check(host.is_on_floor() and host.ability.active, "Stepping clear after the beat cannot retry it")
	settle()
	start_leaping_strike()
	step_to_takeoff()
	host.position.x = 20.0
	tick()
	check(not host.is_on_floor() and host.velocity.y < 0.0, "The old floor cannot launch a body over a gap")
	settle()
	start_leaping_strike()
	step_to_takeoff()
	space()
	tick()
	check(host.velocity.y > 6.0, "A manual ground jump wins the strike's takeoff frame")
	settle()
	space()
	tick(8)
	start_leaping_strike()
	step_to_takeoff()
	var vy := host.velocity.y
	tick()
	check(absf(host.velocity.y - (vy - 20.0 * DT)) < 0.01 and host.air.spent == 0,
		"A cast in flight crosses the beat under gravity, without a second launch")
	space()
	tick()
	check(host.velocity.y > 5.0 and host.air.spent == 1, "An intentional air kick still works during the strike")
	network_meridian()

func network_meridian() -> void:
	settle()
	start_leaping_strike()
	var guest := Actor.new()
	world.add_child(guest)
	guest.rig.set_physics_process(false)
	guest.predicting = true
	guest.configure(2, "Guest", Vector3.ZERO)
	guest.apply_snapshot(host.snapshot(), 1)
	var verdict := {}
	var snapshot_next := false
	var withheld := 0
	for frame in 13:
		guest.update_input(Vector2.ZERO, false)
		guest.predicted_step(DT, [guest])
		# No movement frame on the takeoff tick. The host's cast and collision
		# still advance, and the next numbered ACK includes the real flight.
		var takeoff := takeoff_tick()
		if not takeoff:
			host.accept_network_input(Vector2.ZERO, false, guest.latest_prediction_seq())
		tick()
		if snapshot_next:
			verdict = host.snapshot()
		snapshot_next = takeoff
		if takeoff:
			withheld += 1
			check(host.velocity.y > 9.0 and guest.is_on_floor(), "Only the host launches on a held frame")
	check(withheld == 1 and not verdict.is_empty(), "exactly one takeoff frame withheld, followed by its airborne ACK")
	guest.reconcile(verdict, [guest])
	check(guest.prediction_corrections == 1 and guest.position.distance_to(host.position) < 0.01
		and absf(guest.velocity.y - host.velocity.y) < 0.01 and guest.air.spent == 0
		and guest.air.capacity == host.air.capacity and guest.air.strike_flight,
		"The owner replays strike gravity from the airborne ACK, not a second cast impulse or extra kick")
	guest.reconcile(verdict, [guest])
	check(guest.prediction_corrections == 1, "A duplicate airborne verdict is inert")
	guest.free()

func heavy_skills() -> void:
	for id: String in ["heavy_swing", "ground_breaker", "executioner", "fault_stamp", "meridian_fall", "wide_sweep"]:
		settle()
		host.rig.apply_loadout(State.build_loadout("sword_great", "", {}))
		if not start_reference_strike(id):
			check(false, "Failed to proc " + id)
			continue
		var fired: Array[float] = []
		var listen := func(_id, _cue, _index):
			fired.append(host.ability.elapsed)
			check(host.is_on_floor(), id + " pays on support")
		host.ability.cue.connect(listen)
		var origin := host.position
		var apex := 0.0
		var launches := 0
		var at := float(host.ability.active_definition.cues[0].at)
		var landed := 0.0
		for frame in 65:
			var grounded := host.is_on_floor()
			tick()
			if grounded and not host.is_on_floor(): launches += 1
			if not grounded and host.is_on_floor(): landed = (frame + 1) * DT
			apex = maxf(apex, host.position.y - origin.y)
		host.ability.cue.disconnect(listen)
		check(fired.size() == 1 and absf(fired[0] - at) <= DT, id + " retains its single paid beat")
		check(Vector2(host.position.x - origin.x, host.position.z - origin.z).length() < 0.01, id + " gains no forward travel")
		if id in ["wide_sweep", "ground_breaker", "meridian_fall"]:
			check(launches == 0 and apex < 0.01, id + " stays planted")
		else:
			check(launches == 1 and apex >= 0.65 and apex <= 1.0 and landed < at and at - landed < 0.04,
				"%s: one leap, apex %.3f m, landing %.3f vs cue %.3f" % [id, apex, landed, at])

func mouse(button: MouseButton) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = button
	press.pressed = true
	controls._mouse_press(press)
	if button == MOUSE_BUTTON_LEFT:
		press.pressed = false
		controls._mouse_release(press)

func wheel_chop() -> void:
	host.ability.roll_sample = func(): return 1.0
	host.rig.run_rate_scale = 1.0
	var landings: Array[float] = []
	var listen := func(): landings.append(host.rig._right_melee_time)
	host.overhead_landed.connect(listen)
	for mode: String in ["wheel", "branch", "haste", "roof", "cancel", "click"]:
		settle(Vector3(8, 0, 0) if mode == "roof" else Vector3.ZERO)
		var item := "branch_heavy" if mode == "branch" else "sword_great"
		host.rig.apply_loadout(State.build_loadout(item, "", {}))
		var rate: float = host.rig.run_rate_scale
		if mode == "haste": host.rig.run_rate_scale = 2.0
		mouse(MOUSE_BUTTON_LEFT if mode == "click" else MOUSE_BUTTON_WHEEL_DOWN)
		check(host.rig.has_melee("right") and (host.rig.is_diagonal_swing("right") if mode == "click" else host.rig.is_heavy_overhead()),
			mode + ": possession input started the intended ordinary cut")
		var contact: float = host.rig._melee_window("right").x
		var floor_y := host.position.y
		var apex := 0.0
		var launches := 0
		landings.clear()
		for frame in ceili(host.rig.melee_seconds("right") / DT) + 2:
			var grounded := host.is_on_floor()
			tick()
			if frame == 0 and mode != "click":
				var clip := "Sword_High_Chop" if mode == "branch" else "performance/greatsword_overhead"
				check(host.rig.current_clip() == clip, item + ": wheel cut uses the equipped weapon's take")
			apex = maxf(apex, host.position.y - floor_y)
			if grounded and not host.is_on_floor():
				launches += 1
				if mode == "cancel": host.combat.stop()
				if mode == "haste":
					var copy := preload("res://scripts/archer.gd").new()
					world.add_child(copy)
					copy.apply_loadout(State.build_loadout(item, "", {}))
					copy.receive_locomotion(host.velocity, false)
					copy.apply_animation_state(host.rig.pack_animation_state(host.rig.get_animation_state()))
					check(copy.is_heavy_overhead() and absf(copy._melee_window("right").x - contact) < 0.001,
						"A copy without the host's haste chambers and lands on the same hand clock")
					check(copy.current_clip() == "performance/greatsword_overhead" and is_equal_approx(
						copy._player.current_animation_position, host.rig._player.current_animation_position),
						"Haste replica is on the same physical key at takeoff")
					copy.free()
			if mode == "roof" and frame * DT > contact - 0.14:
				host.position.x = 0.0 # past the missed beat, just before the stroke
		host.rig.run_rate_scale = rate
		if mode in ["wheel", "branch", "haste", "cancel"]:
			check(launches == 1 and apex > 0.65 and apex < 1.0 and host.is_on_floor(), mode + ": one real capsule arc settles normally")
		else:
			check(launches == 0 and apex < 0.01, mode + ": no deferred jump or cosmetic landing")
		if mode in ["wheel", "branch", "haste"]:
			check(landings.size() == 1 and landings[0] <= contact and contact - landings[0] <= 0.05,
				"Only a supported wheel-down landing announces the ordinary ground accent")
		else:
			check(landings.is_empty(), mode + ": no normal impact accent")
	host.overhead_landed.disconnect(listen)

func clone_slam() -> void:
	var clone := preload("res://scripts/ranger_clone.gd").new()
	world.add_child(clone)
	clone.configure(3, 35, true, "direct")
	clone.spawn_at(Vector3(4, 0.08, 0))
	clone.auto_ai = false
	clone.rig.set_physics_process(false)
	clone.rig.apply_loadout(State.build_enemy_loadout("sword_great", "", {}))
	clone.ability_id = "executioner"
	await physics_frame
	for i in 30:
		clone._apply_motion(DT, Vector3.ZERO)
		clone.rig.advance_animation(DT)
	var start: Dictionary = clone.ability.activate_enemy(Actor.AbilityRules.by_id(clone.ability_id))
	check(start.ok and clone.ability.active_id == "executioner", "A clone can be issued the executioner strike")
	var floor_y := clone.position.y
	var apex := 0.0
	var landed := 0.0
	for i in 56:
		var grounded := clone.is_on_floor()
		clone.step(DT, [])
		clone.rig.advance_animation(DT)
		apex = maxf(apex, clone.position.y - floor_y)
		if not grounded and clone.is_on_floor(): landed = (i + 1) * DT
	check(apex > 0.65 and apex < 1.0 and landed >= 0.41 and landed < 0.46,
		"The stationary clone actually leaves its floor and lands at the shared cue")
	clone.free()
