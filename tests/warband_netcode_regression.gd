extends SceneTree
## GHOST OF THE WARBAND - the co-op netcode, on the shipped path.
##
## The smoothing is four pieces of the same idea, and each is checked on the code
## the game actually runs:
##
##   1. `InputRing` / `SnapshotTimeline` / `NetClock` - the primitives: a frame
##      history a correction replays from, a tick-keyed render buffer that
##      interpolates and dead-reckons, and the playout clock a peer names its
##      actions with.
##   2. `WarbandBody`'s frame stream - the host simulates one numbered frame per
##      tick, a tick with no frame holds the pose instead of inventing travel, and
##      the snapshot carries the acknowledgement the owner reconciles from.
##   3. Prediction - a predicting body integrates its own frame on the key and
##      reconciles a displacement, gliding the model instead of popping it.
##   4. `LagCompensation` - one second of capsules, so a guest's blade is judged
##      against the body that guest saw, and `PossessionController.arm_lag` is
##      what hands the window to the body resolving the blow.
##
## The socket itself (two ENet processes) belongs to `warband_session_regression`;
## this file is one process, no socket, no arena scene.

const NetReplication = preload("res://scripts/net_replication.gd")
const LagCompensation = preload("res://scripts/lag_compensation.gd")
const Actor = preload("res://scripts/warband/warband_body.gd")
const ControllerScript = preload("res://scripts/warband/possession_controller.gd")
const NetLimits = preload("res://scripts/net_limits.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const State = preload("res://scripts/player_state.gd")
const ArrowScript = preload("res://scripts/arrow.gd")
const CombatReceipts = preload("res://scripts/warband/combat_receipts.gd")
const UPnPHelper = preload("res://scripts/warband/upnp_helper.gd")
const WatcherScript = preload("res://scripts/warband/watcher_archer.gd")

const TEST_SAVE := "user://warband_netcode_state.json"
const WARBAND_SAVE := "user://warband_netcode_warband.json"
const STEP := 1.0 / 60.0

var checks := 0
var failures := 0
var scene: Node3D
var controller
var bodies: Array = []


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("WARBAND_NETCODE_FAIL  ", message)


func _initialize() -> void:
	call_deferred("run")


func _remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func box(size: Vector3, at: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = at
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var solid := BoxShape3D.new()
	solid.size = size
	shape.shape = solid
	body.add_child(shape)
	scene.add_child(body)
	return body


func run() -> void:
	_remove(TEST_SAVE)
	_remove(WARBAND_SAVE)
	var state = root.get_node("PlayerState")
	var warband = root.get_node("Warband")
	state.save_path = TEST_SAVE
	state.reset(false)
	warband.save_path = WARBAND_SAVE
	warband.reset_state()

	scene = Node3D.new()
	scene.name = "NetcodeHarness"
	root.add_child(scene)
	box(Vector3(60.0, 1.0, 60.0), Vector3(0.0, -0.5, 0.0))

	input_ring_checks()
	timeline_checks()
	mob_timeline_checks()
	clock_checks()
	link_checks()

	_build_field(warband)
	await physics_frame
	await physics_frame
	await frame_tick_checks()
	await prediction_checks()
	await lag_history_checks()
	lag_cylinder_checks()
	lag_sweep_work_checks()
	await lag_window_checks()
	remote_view_checks()
	datagram_checks()
	await holistic_netcode_checks()

	_remove(TEST_SAVE)
	_remove(WARBAND_SAVE)
	print("WARBAND_NETCODE_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)


# --- 1. the primitives -----------------------------------------------------

func input_ring_checks() -> void:
	var ring = NetReplication.InputRing.new()
	check(ring.push({"dir": Vector2.ZERO}) == 0, "the first recorded frame is sequence zero")
	ring.push({"dir": Vector2.RIGHT})
	ring.push({"dir": Vector2.LEFT})
	check(ring.latest_seq() == 2, "the ring counts the frames it recorded")
	check(int(ring.record_at(1).get("dir", Vector2.ZERO).x) == 1.0,
		"a frame is read back by its own number")
	ring.acknowledge(1)
	check(ring.record_at(1).is_empty(), "an acknowledged frame is dropped")
	check(not ring.record_at(2).is_empty(), "and the frame after it is kept")
	check(ring.after(0).size() == 1, "every unacknowledged frame is still replayable")
	ring.clear()
	check(ring.latest_seq() == -1 and ring.size() == 0, "clear empties the ring")


func timeline_checks() -> void:
	var timeline = NetReplication.SnapshotTimeline.new()
	timeline.configure(60.0)
	check(timeline.push(2, Vector3(2, 0, 0), Vector3.ZERO, 0.0, 0.0), "push accepts the first sample")
	timeline.reset_to(Vector3.ZERO, Vector3.ZERO, 0.0, 0, 0.0)
	timeline.push(10, Vector3(1.0, 0.0, 0.0), Vector3(6.0, 0.0, 0.0), 0.0, 0.1)
	timeline.push(11, Vector3(2.0, 0.0, 0.0), Vector3(6.0, 0.0, 0.0), 0.0, 0.116)
	check(timeline.newest_tick() == 11, "the timeline keeps the newest tick")
	check(not timeline.push(9, Vector3(-9, 0, 0), Vector3.ZERO, 0.0, 0.2),
		"a stale packet cannot rewind the buffer")
	# The delay floor is at least one tick, so the playout always renders behind
	# the newest sample: that is what turns uneven arrivals into motion.
	var early: Dictionary = timeline.sample()
	check(Vector3(early.pos).x <= 1.0 and Vector3(early.pos).x >= 0.0,
		"the playout renders at or behind the newest sample (%s)" % str(early.pos))
	timeline.advance(0.5)
	var late: Dictionary = timeline.sample()
	check(Vector3(late.pos).distance_to(Vector3(2.0, 0.0, 0.0)) <= 1.5,
		"a starved buffer dead-reckons along the last velocity instead of holding still")
	# A teleport restarts the buffer: a body that blinked must appear, not slide.
	timeline.push(40, Vector3(40.0, 0.0, 0.0), Vector3.ZERO, 0.0, 0.4)
	check(timeline.oldest_tick() == 40, "a jump larger than travel restarts the buffer")
	timeline.clear()
	check(timeline.newest_tick() == -1, "clear forgets every sample")


## The mob stream is one tick per physics frame like every other number on the
## wire - the bodies' own 60 Hz clock, sampled every fourth tick - and the knobs
## that are wall clock (the delay floor, the dead-reckoning window) are converted
## into it. It used to be numbered one per batch at 15 Hz, so a sender that
## dropped a banked interval on a hitch sent numbers that no longer mapped to
## elapsed time.
func mob_timeline_checks() -> void:
	var mobs = NetReplication.mob_timeline()
	check(is_equal_approx(mobs.tick_seconds, 1.0 / 60.0),
		"a mob timeline counts the simulation tick (%.4f s)" % mobs.tick_seconds)
	check(is_equal_approx(mobs.floor_delay_ticks, 8.0),
		"the mob delay floor is two 15 Hz intervals in ticks (%s)" % str(mobs.floor_delay_ticks))
	check(is_equal_approx(mobs.extrapolation_ticks, 8.0),
		"dead reckoning is that same window in ticks (%s)" % str(mobs.extrapolation_ticks))
	# A sample every fourth tick, arriving on time: an even 15 Hz stream on the
	# 60 Hz clock settles on its floor.
	mobs.reset_to(Vector3.ZERO, Vector3.ZERO, 0.0, 0, 0.0)
	var tick := 0
	for index in 4:
		tick += 4
		mobs.push(tick, Vector3(0.35 * float(index + 1), 0.0, 0.0),
			Vector3(5.25, 0.0, 0.0), 0.0, 4.0 / 60.0 * float(index))
	check(mobs.newest_tick() == 16, "the buffer keeps the simulation tick it was handed")
	check(is_equal_approx(mobs.delay_ticks, 8.0),
		"an even 15 Hz stream on the 60 Hz clock settles on the floor (%s)"
			% str(mobs.delay_ticks))
	# A stream keeps arriving: the playout must stay two intervals behind the
	# newest sample, not drift past it and extrapolate a stale mob.
	for frame in 60:
		if frame % 4 == 0:
			tick += 4
			mobs.push(tick, Vector3(0.35 * float(tick), 0.0, 0.0),
				Vector3(5.25, 0.0, 0.0), 0.0, 4.0 / 60.0 * float(tick))
		mobs.advance(1.0 / 60.0)
	var playout: float = mobs.render_tick()
	var lag_ticks := float(mobs.newest_tick()) - playout
	check(lag_ticks >= 5.0 and lag_ticks <= 11.0,
		"the mob renders two intervals behind (%s ticks)" % str(lag_ticks))

	# A body held against a wall reports its run speed and covers none of it. Dead
	# reckoning along that intent walked the replica through the wall and snapped
	# it back on the next packet - the pop a player reads as a mob jumping beside
	# cover. The travel between two samples is what carries forward.
	var walled = NetReplication.mob_timeline()
	walled.reset_to(Vector3(2.0, 0.0, 0.0), Vector3.ZERO, 0.0, 0, 0.0)
	walled.push(4, Vector3(2.0, 0.0, 0.0), Vector3(6.0, 0.0, 0.0), 0.0, 4.0 / 60.0)
	walled.push(8, Vector3(2.0, 0.0, 0.0), Vector3(6.0, 0.0, 0.0), 0.0, 8.0 / 60.0)
	check(is_zero_approx(Vector3(walled.samples[-1].vel).length()),
		"a blocked body carries no travel into its dead reckoning (%s)"
			% str(walled.samples[-1].vel))
	for frame in 20:
		walled.advance(1.0 / 60.0)
	var held: Dictionary = walled.sample()
	check(Vector3(held.pos).distance_to(Vector3(2.0, 0.0, 0.0)) < 0.05,
		"so a late packet leaves the replica where the body really is (%s)" % str(held.pos))

	# A body that does move keeps its real travel, and never more than the intent
	# it was measured against.
	var walking_mob = NetReplication.mob_timeline()
	walking_mob.reset_to(Vector3.ZERO, Vector3.ZERO, 0.0, 0, 0.0)
	walking_mob.push(4, Vector3(0.40, 0.0, 0.0), Vector3(9.0, 0.0, 0.0), 0.0, 4.0 / 60.0)
	check(is_equal_approx(Vector3(walking_mob.samples[-1].vel).x, 6.0),
		"a travelling body carries its own travel, under the intent it reported (%s)"
			% str(walking_mob.samples[-1].vel))


## The simulated link is a test instrument, so it is tested like one: off unless
## asked, holding for the delay it was given, in order, losing only what it was
## told may be lost. A harness that quietly misbehaves turns every other check in
## this file into a coin toss.
func link_checks() -> void:
	# The negative control: an ordinary launch runs with no link at all, so the
	# comparisons the deferral costs must not be hiding a queue.
	var asked = NetReplication.requested_link()
	check(asked.is_equal_approx(Vector3.ZERO),
		"no switch means no simulated link (%s)" % str(asked))

	var inline := []
	var plain = NetReplication.LagQueue.new()
	plain.defer(func(): inline.append(1), true)
	check(inline.size() == 1 and not plain.active(),
		"an inactive link calls the work inline and holds nothing")

	# A lambda made inside a loop captures the value it was made with. The sender
	# defers one per batch, so the alternative - every batch after the first
	# arriving as the last one - would be a harness that lies about what it sent.
	var link = NetReplication.LagQueue.new()
	link.configure(0.05, 0.02)
	var sent := []
	for index in 3:
		link.defer(func(): sent.append(index))
	check(sent.is_empty() and link.held == 3,
		"a configured link holds what it is given (%d held)" % link.held)
	link.release(Time.get_ticks_msec() / 1000.0 + 0.2)
	check(sent.size() == 3 and str(sent) == "[0, 1, 2]",
		"every held packet is released once, in the order it was deferred (%s)" % str(sent))
	check(link.held == 0 and link.released == 3, "and the queue empties (%d held)" % link.held)
	check(link.mean_wait() >= 0.05,
		"the wait it reports is time in the queue, not overshoot past due (%.3f s)"
			% link.mean_wait())

	# Loss is typed. A pose stream is `unreliable` and may vanish; a death, a leave
	# or a combat verb is `reliable` and must not, or the harness is failing the
	# game rather than measuring it.
	var lossy = NetReplication.LagQueue.new()
	lossy.configure(0.05, 0.0, 1.0)
	# Arrays, not counters: a lambda captures a local by value, so an `int`
	# accumulator inside one counts into a copy nobody can read. That is also the
	# property the loop test above relies on.
	var kept := []
	var went := []
	for index in 10:
		lossy.defer(func(): kept.append(index), true)
	for index in 10:
		lossy.defer(func(): went.append(index), false)
	check(lossy.discarded == 10 and kept.is_empty(),
		"a lossy packet at total loss is thrown away (%d discarded)" % lossy.discarded)
	lossy.release(Time.get_ticks_msec() / 1000.0 + 0.2)
	check(kept.is_empty() and went.size() == 10,
		"and a reliable one is always delivered (%d lossy arrived, %d reliable)"
			% [kept.size(), went.size()])
	check(lossy.drop > 0.0, "the loss rate it reports is the one it was configured with")

	# Jitter wider than the lag would time-travel a packet into the past.
	var clamped := NetReplication.LagQueue.new()
	clamped.configure(0.02, 0.5)
	check(clamped.jitter <= clamped.lag, "jitter is clamped to the lag (%.3f s)" % clamped.jitter)


func clock_checks() -> void:
	var clock = NetReplication.NetClock.new()
	clock.configure(60.0, 0.12)
	check(clock.newest_tick() == -1, "a fresh clock has no tick to name")
	clock.ingest(100, 1.0)
	clock.ingest(103, 1.05)
	clock.advance(STEP)
	check(clock.newest_tick() == 103, "the clock keeps the newest snapshot tick")
	var render := clock.render_tick()
	# The playout starts one configured delay behind the first packet and eases
	# toward the newest one; it must never sit on the newest itself.
	check(render < clock.newest_tick() and render >= clock.newest_tick() - 12,
		"the render tick trails the newest sample (%d)" % render)


# --- the field -------------------------------------------------------------

func _build_field(warband) -> void:
	var host: int = warband.ensure_host_player()
	var ranger: int = warband.enlist_player("Ranger", [host])
	var scout: int = warband.enlist_player("Scout", [host, ranger])
	controller = ControllerScript.new()
	controller.name = "Players"
	controller.auto_simulate = false
	scene.add_child(controller)
	var camera := Camera3D.new()
	scene.add_child(camera)
	controller.setup(warband, camera, scene)
	# Rewind history is needed on the authority while guests are present.
	controller.lag_tracking = true
	var posts: Array[Vector3] = [
		Vector3(0.0, 0.1, 0.0), Vector3(3.0, 0.1, 0.0), Vector3(-3.0, 0.1, 0.0)]
	var players := [ranger, scout, host]
	var peers := [107, 119, 1]
	for index in players.size():
		warband.enter_field(players[index])
		warband.grant_gear(players[index], "sword_short")
		warband.equip_player(players[index], "main", "sword_short")
		bodies.append(controller.spawn_player(peers[index], players[index], posts[index], true))
	check(bodies.size() == 3, "three bodies take the field (%d)" % bodies.size())
	for body in bodies:
		check(is_instance_valid(body) and body.authoritative,
			"each fielded body simulates on this machine")


## One simulation tick, on the physics clock: `physics_step` refuses a second
## call inside one frame, so a tick is one frame and the test waits for it.
func tick(delta: float = STEP) -> void:
	controller.physics_step(delta)


## `count` ticks, each on its own physics frame.
func run_ticks(count: int) -> void:
	for index in count:
		await physics_frame
		controller.physics_step(STEP)


# --- 2. the frame stream ---------------------------------------------------

func frame_tick_checks() -> void:
	var body = bodies[0]
	check(body.authoritative, "the body under test is an authoritative one")
	check(not body.predicting, "and it is not predicting")
	# A guest's numbered frames: the host applies exactly one per tick, in order,
	# and keeps the frames behind the newest to fill a lost datagram.
	var start: Vector3 = body.global_position
	body.accept_network_input(Vector2(0.0, -1.0), true, 0, -1, [])
	check(body.frame_driven, "a numbered frame marks the body as driven by its peer")
	await run_ticks(20)
	var walked: float = body.global_position.distance_to(start)
	check(walked > 0.05, "the host walks the body on the frame its peer sent (%.2f m)" % walked)
	# The acknowledgement names the frame that produced the pose, and rides the
	# snapshot the guest reconciles from.
	var snapshot: Dictionary = body.snapshot()
	check(snapshot.has("ack"), "the snapshot carries the acknowledgement")
	var ack: Array = snapshot.get("ack", [])
	check(int(ack[0]) == 0, "the acknowledgement names the frame it consumed (%s)" % str(ack[0]))
	var planar: Vector3 = ack[1]
	planar.y = body.global_position.y
	check(planar.distance_to(body.global_position) < 0.05,
		"and the pose that frame produced")
	# A re-delivered frame is not simulated twice.
	var before: Vector3 = body.global_position
	body.accept_network_input(Vector2(0.0, -1.0), true, 0, -1, [])
	await run_ticks(10)
	check(body.global_position.distance_to(before) < 0.05,
		"a repeated frame is refused, so the body is not walked twice")
	# A tick with no frame holds the pose: inventing travel is the correction no
	# guest can reconcile.
	before = body.global_position
	await run_ticks(10)
	check(body.global_position.distance_to(before) < 0.05,
		"a tick the peer sent no frame for holds the pose instead of inventing a walk")
	# A frame behind the newest, in the same packet, is simulated once, in order.
	body.accept_network_input(Vector2.DOWN, false, 4, -1,
		[[1, Vector2.RIGHT, true], [2, Vector2.LEFT, true], [3, Vector2.ZERO, false]])
	var directions := [Vector2.RIGHT, Vector2.LEFT, Vector2.ZERO, Vector2.DOWN]
	for index in directions.size():
		await run_ticks(1)
		check(body.ack_seq == index + 1 and body.move_direction == directions[index],
			"a recovered burst spends one real frame per tick, including turns and stops")
	# A body this machine drives itself has no frame stream and never holds.
	var idle = bodies[1]
	idle.move_direction = Vector2.ZERO
	var resting: Vector3 = idle.global_position
	body.accept_network_input(Vector2(0.0, 0.0), false, 5, -1, [])
	await run_ticks(5)
	check(idle.global_position.distance_to(resting) < 0.05,
		"a body with no peer frame stays where it stands")
	# A guest reconnects with the same character but a new peer and sequence zero.
	idle.accept_network_input(Vector2(0.0, -1.0), true, 700, -1, [])
	await run_ticks(4)
	var player_id: int = controller.player_for_peer(119)
	var reconnect_at: Vector3 = idle.global_position
	controller.remove_player(119)
	await process_frame
	idle = controller.spawn_player(415, player_id, reconnect_at, true)
	bodies[1] = idle
	check(controller.body_for_peer(119) == null and controller.player_for_peer(415) == player_id,
		"the new connection resumes the same character without the old peer's body")
	var holding: Vector3 = idle.global_position
	for step in 20:
		idle.accept_network_input(Vector2(0.0, -1.0), true, step, -1, [])
		await run_ticks(1)
	var walked_again: float = idle.global_position.distance_to(holding)
	check(walked_again > 0.05,
		"a returning guest walks on its own fresh frame numbers (%.2f m)"
			% walked_again)


# --- 3. prediction ---------------------------------------------------------

func prediction_checks() -> void:
	# A guest body: it integrates its own frame on the key and reconciles the
	# host's verdict. Built as its own body so the host's copy is untouched.
	var guest = Actor.new()
	guest.name = "GuestBody"
	scene.add_child(guest)
	guest.authoritative = false
	guest.predicting = true
	guest.is_local = true
	guest.configure(2, "Guest", Vector3(12.0, 0.1, 0.0))
	await physics_frame
	var spawn_state: Dictionary = guest.snapshot()
	var start: Vector3 = guest.global_position
	guest.update_input(Vector2(0.0, -1.0), true, 0)
	var first_seq: int = guest.latest_prediction_seq()
	check(first_seq >= 0, "the first input is numbered before it goes on the wire")
	guest.predicted_step(STEP, [guest])
	var moved: float = guest.global_position.distance_to(start)
	check(moved > 0.01, "the owning peer moves its body on the frame it sends (%.3f m)" % moved)
	var first_end: Vector3 = guest.position
	check(guest.input_history().is_empty(),
		"the newest frame is not repeated behind itself")
	guest.update_input(Vector2.RIGHT, false, 0)
	check(guest.latest_prediction_seq() == first_seq + 1 and guest.input_history() == [
		[first_seq, Vector2.UP, true]], "a turn carries the actual previous key and sprint state")
	guest.predicted_step(STEP, [guest])
	var second_end: Vector3 = guest.position
	# On a real join the first pose can be the spawn, already a few inputs
	# out of date, with no acknowledgement. It must not unwind that walk.
	guest.apply_snapshot(spawn_state, 10)
	check(guest.position == second_end, "a late initial spawn does not undo unacknowledged input")

	# The host's verdict: the same frame, but the body it simulates ended up a
	# stride away (a shove, a slope, a different collision). The guest takes the
	# displacement and glides its model instead of popping it.
	var shove := Vector3(0.4, 0.0, 0.0)
	var verdict := first_end + shove
	var state: Dictionary = guest.snapshot()
	state["ack"] = [first_seq, verdict, Vector3.ZERO]
	guest.apply_snapshot(state, 11)
	check(guest.prediction_corrections == 0,
		"a snapshot alone does not correct: the correction runs on the physics frame")
	guest.update_input(Vector2.ZERO, false, 0)
	var rig_before: Vector3 = guest.rig.global_position
	guest.predicted_step(STEP, [guest])
	check(guest.prediction_corrections == 1,
		"the displaced verdict produced exactly one correction")
	check(is_equal_approx(guest.prediction_drift, shove.length()),
		"an ack compares against the end of that exact frame, not the current position")
	check(not guest.history.is_empty(), "the correction is recorded for the drift readout")
	# The body is authoritative for its own translation, but the model trails it:
	# the rig is not allowed to teleport with the body.
	check(guest.rig.global_position.distance_to(rig_before) < 0.1,
		"the model does not pop the width of the correction")
	check(guest.input_history() == [[first_seq + 1, Vector2.RIGHT, false]],
		"a correction keeps the unacknowledged turn available to recover a lost packet")
	state = state.duplicate(true)
	state["ack"] = [first_seq + 1, second_end + shove, Vector3.ZERO]
	guest.apply_snapshot(state, 12)
	guest.update_input(Vector2.ZERO, false)
	guest.predicted_step(STEP, [guest])
	check(guest.prediction_corrections == 1 and guest.prediction_drift < 0.001,
		"the next ack does not apply the same shove twice")

	# A host-driven stance still takes input. On leaving it, predict from the
	# current authoritative pose rather than the delayed cover timeline.
	var cover_state: Dictionary = guest.snapshot()
	cover_state.cover = guest.cover.snapshot()
	cover_state.cover.active = true
	cover_state.position = guest.position + Vector3.RIGHT
	guest.apply_snapshot(cover_state, 13)
	var cover_seq: int = guest.latest_prediction_seq()
	for index in 3:
		guest.update_input(Vector2.RIGHT, false)
		guest.predicted_step(STEP, [guest])
	check(guest.latest_prediction_seq() == cover_seq + 3 and guest.position == cover_state.position,
		"cover steering has fresh frame numbers without a second local simulation")
	state = guest.snapshot()
	state.cover = guest.cover.snapshot()
	state.cover.active = false
	state.position = guest.position + Vector3.FORWARD
	guest.apply_snapshot(state, 14)
	guest.apply_snapshot(cover_state, 13)
	check(guest.prediction_active() and guest.position == state.position,
		"a reordered pose cannot drag the guest back into cover")
	# A received channel locks prediction (including jump replay), not just
	# presentation. The local body never spends a dose or drives its clock.
	guest.velocity = Vector3.ZERO
	guest.rig.begin_consumable("bandage")
	var wrapping: Dictionary = guest.snapshot()
	guest.rig.end_consumable()
	guest.apply_snapshot(wrapping, 15)
	var still: Vector3 = guest.position
	for i in 12:
		guest.predict_action("jump", false)
		guest.update_input(Vector2.RIGHT, true)
		guest.predicted_step(STEP, [guest])
	check(guest.rig.is_consuming() and Vector2(guest.position.x - still.x, guest.position.z - still.z).length() < 0.02 \
		and guest.position.y <= still.y + 0.01 and guest.velocity.y <= 0.0,
		"A replicated bandage prevents predicted sprint and jump")
	guest.apply_snapshot(state, 16)
	guest.update_input(Vector2.RIGHT, true)
	guest.predicted_step(STEP, [guest])
	check(guest.velocity.x > 0.0 and not guest.rig.is_consuming(), "Replicated completion releases movement")
	var downed_state := state.duplicate(true)
	downed_state.health = 0.0
	downed_state.position = guest.position + Vector3.LEFT
	guest.apply_snapshot(downed_state, 18)
	guest.apply_snapshot(state, 17)
	check(guest.downed and not guest.prediction_active() and guest.position == downed_state.position,
		"the guest follows its downed body and a late healthy pose cannot stand it back up")
	guest.queue_free()
	await process_frame


# --- 4. the rewind ---------------------------------------------------------

## Count real history selections, not elapsed time. All geometry, including
## the lookup that this counter observes, still comes from the shipped history.
class SweepHistory extends LagCompensation:
	var selections := 0

	func frame_for(tick: int) -> Dictionary:
		selections += 1
		return super(tick)


func lag_sweep_work_checks() -> void:
	var saved = controller.lag_history
	var history := SweepHistory.new()
	var caster = bodies[0]
	var target = bodies[2]
	var now: int = controller.sim_tick()
	# Only the older frame has a target under the blast. The other bodies
	# are real candidates too, but looking them up must not rescan the history.
	var current: Vector3 = target.global_position
	target.global_position = Vector3(20.0, 0.1, 0.0)
	var centre: Vector3 = target.get_aim_position()
	history.record(now - 1, bodies)
	target.global_position = current
	history.record(now, bodies)
	controller.lag_history = history
	controller.arm_lag(caster, -1)
	check(caster.combat.ability_blast(centre, 0.75, 0.0, 0.0) == 0 and history.selections == 0,
		"a host-local blast misses the old pose without consulting history")
	controller.arm_lag(caster, now - 1)
	check(caster.combat.ability_blast(centre, 0.75, 0.0, 0.0) == 1,
		"the same guest blast hits exactly the body in its historical footprint")
	check(history.selections <= 1,
		"one guest blast selects its historical frame at most once (%d selections)" % history.selections)
	controller.lag_history = saved
	controller.arm_lag(caster, -1)


func lag_history_checks() -> void:
	var history = LagCompensation.new()
	var body = bodies[2]
	body.global_position = Vector3(6.0, 0.1, 0.0)
	var shape: CollisionShape3D = null
	for child in body.get_children():
		if child is CollisionShape3D:
			shape = child
			break
	check(shape != null, "a body has the capsule the history reads")
	var capsule: Dictionary = history.capsule_of(body)
	check(not capsule.is_empty(), "the capsule is read from the body's own collision shape")
	history.record(100, [body])
	check(history.latest_tick() == 100, "a recorded frame names its tick")
	var here: Vector3 = body.get_aim_position()
	body.global_position = Vector3(9.0, 0.1, 0.0)
	# The blade swept where the body stood a moment ago.
	check(history.segment_hits(body.get_instance_id(), 100,
		Vector3(6.0, 1.0, -1.0), Vector3(6.0, 1.0, 1.0), 0.4),
		"a sweep at the historical pose hits the body")
	check(history.sphere_hits(body.get_instance_id(), 100, here, 0.5),
		"a blast centred on the historical chest hits the body")
	# A contact the shooter could not have seen is refused: the body was never at
	# the present pose at that tick.
	check(history.refuses(body.get_instance_id(), 100,
		Vector3(9.0, 1.0, -1.0), Vector3(9.0, 1.0, 1.0), 0.05),
		"a sweep at a pose the shooter never saw is refused")
	check(not history.refuses(body.get_instance_id(), 100,
		Vector3(6.0, 1.0, -1.0), Vector3(6.0, 1.0, 1.0), 0.4),
		"and a sweep that did meet it is allowed")
	check(history.position_at(body.get_instance_id(), 100).distance_to(Vector3(6.0, 0.1, 0.0)) < 0.2,
		"the historical position is the one it stood at")
	var unknown := 999999
	check(not history.refuses(unknown, 100, Vector3.ZERO, Vector3.ONE, 0.1),
		"a body with no history is never refused")
	check(history.candidates(100).size() == 1, "the frame lists the bodies it recorded")
	history.clear()
	check(history.latest_tick() == -1, "clear forgets the window")


func lag_cylinder_checks() -> void:
	var history := LagCompensation.new()
	var body := StaticBody3D.new()
	body.position = Vector3(8, 2, -5)
	body.rotation.y = PI * 0.5
	body.scale = Vector3.ONE * 2.0
	var holder := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = 0.5
	cylinder.height = 0.5
	holder.shape = cylinder
	holder.position = Vector3(1.5, 0.5, 0)
	body.add_child(holder)
	scene.add_child(body)
	var id := body.get_instance_id()
	var centre := Vector3(8, 3, -8)
	history.record(10, [body])
	body.position = Vector3.ZERO
	var side := centre + Vector3.RIGHT * 0.98
	check(history.segment_hits(id, 10, side + Vector3.FORWARD, side + Vector3.BACK, 0.0),
		"a blade clips the old cylinder flank at its yawed, scaled world offset")
	check(history.position_at(id, 10).is_equal_approx(Vector3(8, 2, -5)),
		"the historical root stays distinct from the collision centre")
	check(not history.sphere_hits(id, 10, Vector3(9.5, 2.5, -5), 0.1),
		"the untransformed local offset is not a second target")
	for sign_y: float in [-1.0, 1.0]:
		var off_face := centre + Vector3.UP * (0.75 * sign_y)
		check(not history.segment_hits(id, 10, off_face + Vector3.LEFT, off_face + Vector3.RIGHT, 0.2),
			"a blade outside the flat face misses on either end")
		check(not history.sphere_hits(id, 10, off_face, 0.2) and history.sphere_hits(id, 10, off_face, 0.3),
			"a blast reaches the cylinder end only with its own radius")
	var rim := centre + Vector3(1.08, 0.58, 0)
	check(not history.sphere_hits(id, 10, rim, 0.1) and history.sphere_hits(id, 10, rim, 0.12),
		"a blast outside both flank and lid must bridge the distance to the rim")
	var across_lid := centre + Vector3(0.8, 0.8, 0)
	var down_flank := centre + Vector3(1.3, 0.3, 0)
	check(history.segment_hits(id, 10, across_lid, down_flank, 0.08)
		and not history.segment_hits(id, 10, down_flank, across_lid, 0.065),
		"an oblique blade skims the rim only if its thickness bridges the diagonal gap")
	var high := centre + Vector3.UP
	check(history.refuses(id, 10, high + Vector3.LEFT, high + Vector3.RIGHT, 0.02),
		"rejecting a present contact adds only the rejection margin above the recorded lid")
	holder.disabled = true
	history.record(11, [body])
	check(not history.candidates(11).has(body) and history.sphere_hits(id, 10, side, 0.0),
		"disabling the hurtbox excludes new contacts without rewriting the older pose")
	holder.shape = SeparationRayShape3D.new()
	holder.disabled = false
	history.record(12, [body])
	check(not history.candidates(12).has(body), "an unsupported shape does not leave a point target")
	body.free()


func lag_window_checks() -> void:
	# The controller is what arms the window: a guest's action names the tick it
	# was drawing, and the body resolving the blow carries the rewind.
	var attacker = bodies[0]
	var view: int = controller.sim_tick()
	check(view > 30, "the harness has run enough ticks to rewind into (%d)" % view)
	controller.apply_action(controller.player_of(attacker), "stop", null, null, view)
	check(attacker.combat.lag_rewind == controller.lag_history,
		"an action arms the body with the host's capsule history")
	check(attacker.combat.lag_tick == controller.sim_tick(),
		"and with the tick the host is on")
	check(attacker.combat.lag_ticks == 0,
		"a peer acting on the newest tick needs no rewind")
	controller.apply_action(controller.player_of(attacker), "stop", null, null, view - 12)
	check(attacker.combat.lag_ticks == 12,
		"a peer drawing twelve ticks behind is rewound twelve ticks (%d)"
			% attacker.combat.lag_ticks)
	controller.apply_action(controller.player_of(attacker), "stop", null, null, 0)
	check(attacker.combat.lag_ticks == ControllerScript.MAX_LAG_TICKS,
		"the rewind is clamped to half a second (%d)" % attacker.combat.lag_ticks)
	# The host's own body is the present, whatever number a stale packet names.
	controller.apply_action(controller.player_of(attacker), "stop", null, null, -1)
	check(attacker.combat.lag_ticks == 0, "the host's own action is never rewound")
	# The history keeps the squad, and whatever the scene adds to it.
	var recorded: int = controller.lag_history.frames.size()
	check(recorded > 0, "the host records a frame per simulation tick (%d)" % recorded)
	# A solo party has nobody to rewind for: no guest, no sheet of capsules.
	controller.lag_tracking = false
	var settled: int = controller.lag_history.frames.size()
	await run_ticks(4)
	check(controller.lag_history.frames.size() == settled,
		"a host with no guest on it records nothing (%d -> %d)"
		% [settled, controller.lag_history.frames.size()])
	controller.lag_tracking = true


func remote_view_checks() -> void:
	var guest: Actor = bodies[0]
	var id: int = controller.player_of(guest)
	var origin := guest.global_position + Vector3.UP
	for forward: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]:
		guest.cover.normal = -forward
		var right := forward.cross(Vector3.UP)
		var point := origin + forward * 24.0 + Vector3.UP * 4.0
		controller.apply_move(id, Vector2.ZERO, false, point, origin, guest.ack_seq + 1, 0, [], 0, 1)
		var tangent: Vector3 = guest.cover.normal.cross(Vector3.UP)
		check(guest.cover.view_right.is_equal_approx(right) and tangent * guest.combat.cover_side == right,
			"Remote firing corridor follows the camera on wall %s" % forward)
		controller.apply_action(id, "stop", point, origin, -1, -1)
		check(tangent * guest.combat.cover_side == -right, "Swapping shoulder reverses the same cover edge")
	guest.cover.normal = Vector3.ZERO
	var session := WarbandSession.new()
	session._role = "host"
	session.controller = controller
	var old_tick: int = controller.lag_history.oldest_tick()
	session._on_peer_connected(201)
	check(old_tick >= 0 and controller.lag_history.candidates(old_tick).has(guest),
		"A second connection preserves an existing guest's rewind frame")
	session.free()


# --- 5. the datagram -------------------------------------------------------

func datagram_checks() -> void:
	var tick_id: int = controller.sim_tick()
	var entries: Array = []
	var named_bytes := 0
	for body in bodies:
		if not is_instance_valid(body):
			continue
		var id: int = controller.player_of(body)
		var named: Dictionary = body.snapshot()
		named_bytes = maxi(named_bytes, var_to_bytes([[id, named]]).size())
		var packed: Array = body.pack_body_snapshot()
		check(Actor.unpack_body_snapshot(bytes_to_var(var_to_bytes(packed))) == named,
			"the body's named values survive ENet serialization, including optional fields")
		entries.append([id, packed])
	var batches: Array = NetLimits.batches(entries, [tick_id])
	var largest := 0
	var payload := 0
	for batch in batches:
		largest = maxi(largest, var_to_bytes(batch).size())
		payload = maxi(payload, NetLimits.message_size([tick_id, batch]))
	print("BODY_WIRE_BYTES named_batch=%d packed_batch=%d rpc_payload=%d" % [named_bytes, largest, payload])
	check(payload <= NetLimits.PAYLOAD, "body batches fit the full RPC argument budget (%d/%d)" % [payload, NetLimits.PAYLOAD])
	check(not batches.is_empty(), "the batch splitter returns at least one batch")
	_busy_datagram(bodies[0], tick_id)


func _busy_datagram(body, tick_id: int) -> void:
	# Measure both a staff attack and a raised guard while an ACK and ward are live.
	body.revive()
	body.rig.apply_loadout(State.build_loadout("staff_fire", "", {}))
	body.accept_network_input(Vector2.ZERO, false, 7)
	body.step(STEP, [body])
	body.start_ward(AbilityRules.by_id("stone_skin"))
	check(body.combat.begin_staff() and body.ability.active, "the busy snapshot carries an accepted staff attack")
	_check_armed_packet(body, tick_id)
	body.ability.cancel()
	body.rig.apply_loadout(State.build_loadout("sword_short", "", {}))
	body.set_block(true, Vector3.FORWARD)
	check(body.combat.blocking, "the next snapshot carries a real held guard")
	_check_armed_packet(body, tick_id)


func _check_armed_packet(body, tick_id: int) -> void:
	var packed: Array = body.pack_body_snapshot()
	var named := Actor.unpack_body_snapshot(bytes_to_var(var_to_bytes(packed)))
	check(named == body.snapshot() and named.has("ack") and named.has("wi"),
		"the full skill/guard, styled ward and flight ACK round-trip together")
	var payload := NetLimits.message_size([tick_id, [[controller.player_of(body), packed]]])
	print("BODY_BUSY_PAYLOAD bytes=%d" % payload)
	check(payload <= NetLimits.PAYLOAD, "busy fighter fits with tick and array header (%d)" % payload)


# --- 6. holistic production netcode invariants -----------------------------

func holistic_netcode_checks() -> void:
	_check_continuous_timeline_velocity()
	_check_lag_queue_channel_isolation()
	await _check_lag_comp_friendly_fire_and_occlusion()
	_check_arrow_adoption_revival_and_projection()
	await _check_combat_receipts_integrity()
	_check_upnp_endpoint_parsing()


func _check_continuous_timeline_velocity() -> void:
	# 15 Hz (every 4 ticks) and 20 Hz (every 3 ticks) streams must advance at
	# constant velocity across all 60 Hz frames — zero sawtooth surge/freeze.
	for interval in [3, 4]:
		var tl = NetReplication.mob_timeline() if interval == 4 else NetReplication.SnapshotTimeline.new()
		if interval == 3:
			tl.configure(60.0)
		var speed := 6.0
		var expected_dx := speed * STEP
		var now_s := 0.0
		var prev_x := NAN
		var worst_err := 0.0
		for frame in 72:
			if frame % interval == 0:
				var pos := Vector3(float(frame) * expected_dx, 0.0, 0.0)
				tl.push(frame, pos, Vector3(speed, 0.0, 0.0), 0.0, now_s)
			tl.advance(STEP)
			now_s += STEP
			var s: Dictionary = tl.sample()
			if frame >= 24 and not s.is_empty():
				var cur_x := Vector3(s.pos).x
				if not is_nan(prev_x):
					worst_err = maxf(worst_err, absf((cur_x - prev_x) - expected_dx))
				prev_x = cur_x
		check(worst_err < 0.008,
			"SnapshotTimeline advances continuously at %d Hz without sawtooth drift (max_err=%.4fm)"
				% [int(60 / interval), worst_err])


func _check_lag_queue_channel_isolation() -> void:
	# Per-(peer_id, channel) reliable FIFO: retransmit stall on channel 0 must
	# NOT block reliable packets on channel 1.
	var q = NetReplication.LagQueue.new()
	q.configure(0.05, 0.0, 0.0, 77)
	var order: Array[String] = []
	var now := Time.get_ticks_msec() / 1000.0
	# Simulate a stalled retransmit on (peer=2, ch=0) while (peer=2, ch=1) stays clear.
	q._reliable_due[Vector2i(2, 0)] = now + 0.30
	q.defer(func(): order.append("ch0_a"), false, 2, 0)
	q.defer(func(): order.append("ch1_a"), false, 2, 1)
	q.release(now + 0.12)
	check(order == ["ch1_a"],
		"Reliable traffic on channel 1 delivers independently of channel 0 head-of-line delay (%s)" % str(order))
	q.release(now + 0.45)
	check(order == ["ch1_a", "ch0_a"],
		"Channel 0 reliable packet still delivers in order after delay (%s)" % str(order))


func _check_lag_comp_friendly_fire_and_occlusion() -> void:
	var attacker: Actor = bodies[0]
	var teammate: Actor = bodies[1]
	attacker.revive()
	teammate.revive()
	attacker.teleport_to(Vector3(0.0, 0.0, 0.0), 0.0)
	teammate.teleport_to(Vector3(1.2, 0.0, -1.0), 0.0)
	var foe := WatcherScript.new()
	foe.name = "LagFoe"
	foe.mob_id = "hollow_warden"
	scene.add_child(foe)
	foe.global_position = Vector3(-1.2, 0.0, -1.0)
	foe.max_health = 100.0
	foe.health = 100.0
	await physics_frame

	var hist := LagCompensation.new()
	hist.record(10, [attacker, teammate, foe])
	var frame: Dictionary = hist.frame_for(10)
	var mate_row: int = (frame.nodes as Array).find(teammate)
	var foe_row: int = (frame.nodes as Array).find(foe)
	check(mate_row >= 0 and hist.row_layer(frame, mate_row, teammate) == int(teammate.collision_layer),
		"LagCompensation records teammate collision_layer (%d)" % hist.row_layer(frame, mate_row, teammate))
	check(foe_row >= 0 and hist.row_layer(frame, foe_row, foe) == int(foe.collision_layer),
		"LagCompensation records foe collision_layer (%d)" % hist.row_layer(frame, foe_row, foe))

	# Move foe away from live area so ONLY lag-compensated rewind can hit it;
	# teammate stays right next to attacker on layer 4 and must take ZERO damage.
	foe.global_position = Vector3(-12.0, 0.0, -12.0)
	var mate_hp_before := float(teammate.health)
	var foe_hp_before := float(foe.health)
	attacker.combat.target_mask = 2
	attacker.combat.lag_rewind = hist
	attacker.combat.lag_tick = 16
	attacker.combat.lag_ticks = 6
	var hits: int = attacker.combat._lag_area_strike(Vector3(0.0, 1.0, -1.0), 3.0, 22.0, 0.0, 360.0, false, false)
	attacker.combat.lag_rewind = null
	attacker.combat.lag_ticks = 0
	check(hits == 1 and foe.health < foe_hp_before and is_equal_approx(teammate.health, mate_hp_before),
		"AoE lag-comp hits historical foe without friendly-firing layer-4 teammate (hits=%d foe=%.1f mate=%.1f)"
			% [hits, foe.health, teammate.health])

	# Verify segment_hit_t returns exact fraction along ray for wall-before-target clipping.
	var t_hit: float = hist.segment_hit_t(frame, foe_row, Vector3(-1.2, 1.0, 1.0), Vector3(-1.2, 1.0, -3.0), 0.02)
	check(t_hit > 0.25 and t_hit < 0.75,
		"LagCompensation.segment_hit_t reports parametric contact along the firing ray (t=%.3f)" % t_hit)
	foe.queue_free()
	await physics_frame


func _check_arrow_adoption_revival_and_projection() -> void:
	var arrow := ArrowScript.new()
	scene.add_child(arrow)
	var empty_excl: Array[RID] = []
	arrow.launch(Vector3(0.0, 1.5, 0.0), Vector3.FORWARD, 40.0, 10.0, empty_excl)
	arrow.predicted_cosmetic = true
	arrow.age = 0.20
	# Simulate a close-range cosmetic stop (e.g. predicted shaft stuck in a foe while
	# authoritative host arrow pierced through).
	arrow.flying = false
	arrow.visible = false
	arrow.adopt_authoritative(Vector3(0.0, 1.5, 0.0), Vector3.FORWARD, 40.0, {"g": 0.0}, 0.06)
	check(arrow.flying and arrow.visible and not arrow.predicted_cosmetic,
		"adopt_authoritative revives a close-range stopped predicted arrow so host pierces remain visible")
	# Projected position must advance by ONE-WAY downlink (0.06s * 40 = 2.4m), NOT full age (8.0m).
	var z_travel := absf(arrow.global_position.z)
	check(z_travel >= 2.1 and z_travel <= 2.7,
		"adopt_authoritative projects by one-way downlink (%.2fm vs 2.40m expected)" % z_travel)
	arrow.queue_free()


func _check_combat_receipts_integrity() -> void:
	var saved_recording := CombatReceipts.recording
	var saved_listener := CombatReceipts.local_hit_listener
	CombatReceipts.reset()

	# 1. Solo crit hitmarker fires ONCE (no double pulse when mark_critical runs same tick).
	var solo_pulses: Array = []
	CombatReceipts.recording = false
	CombatReceipts.local_hit_listener = func(src: int, head: bool, crit: bool, kill: bool) -> void:
		solo_pulses.append({"src": src, "head": head, "crit": crit, "kill": kill})
	var victim: Actor = bodies[1]
	CombatReceipts.record_damage(victim, victim.global_position + Vector3.UP, 25.0, 1, true, false)
	CombatReceipts.mark_critical(victim)
	await process_frame
	check(solo_pulses.size() == 1 and bool(solo_pulses[0].crit) and bool(solo_pulses[0].head),
		"Solo crit hitmarker folds into a single pulse (%s)" % str(solo_pulses))

	# 2. Same-tick multi-hit from two different attackers preserves distinct attacker slots!
	CombatReceipts.reset()
	CombatReceipts.recording = true
	CombatReceipts.local_hit_listener = Callable()
	CombatReceipts.record_damage(victim, victim.global_position + Vector3.UP, 15.0, 1, false, false)
	CombatReceipts.record_damage(victim, victim.global_position + Vector3.UP, 20.0, 2, false, false)
	CombatReceipts.mark_critical(victim)
	var batch := CombatReceipts.drain()
	var srcs: Array[int] = []
	var crit_count := 0
	for rec in batch:
		srcs.append(int(rec[6]))
		if (int(rec[5]) & CombatReceipts.FLAG_CRIT) != 0:
			crit_count += 1
	check(srcs == [1, 2] and crit_count == 1,
		"Same-tick multi-hit preserves distinct attacker slots and marks only the latest hit critical (srcs=%s crits=%d)"
			% [str(srcs), crit_count])

	CombatReceipts.reset()
	CombatReceipts.recording = saved_recording
	CombatReceipts.local_hit_listener = saved_listener


func _check_upnp_endpoint_parsing() -> void:
	var plain := UPnPHelper.parse_endpoint("100.88.1.2")
	check(plain.address == "100.88.1.2" and int(plain.port) == -1,
		"parse_endpoint keeps port=-1 for plain IPv4 (%s)" % str(plain))
	var with_port := UPnPHelper.parse_endpoint("100.88.1.2:9001")
	check(with_port.address == "100.88.1.2" and int(with_port.port) == 9001,
		"parse_endpoint splits host:port (%s)" % str(with_port))
	var ipv6 := UPnPHelper.parse_endpoint("[fd7a:115c:a1e0::1]:8844")
	check(ipv6.address == "fd7a:115c:a1e0::1" and int(ipv6.port) == 8844,
		"parse_endpoint splits bracketed IPv6:port (%s)" % str(ipv6))
	var bare_v6 := UPnPHelper.parse_endpoint("fd7a:115c:a1e0::1")
	check(bare_v6.address == "fd7a:115c:a1e0::1" and int(bare_v6.port) == -1,
		"parse_endpoint preserves unbracketed IPv6 without splitting on colons (%s)" % str(bare_v6))
