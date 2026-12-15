extends SceneTree
## Real floor, wall and soft fighter capsules. Compare whole trajectories, not
## just the terminal speed (which was already the same on either heading).
const Actor = preload("res://scripts/warband/warband_body.gd")
const DT := 1.0 / 60.0
const TURN := PI / 4.0

var world := Node3D.new()
var host := Actor.new()
var guest := Actor.new()
var neighbour := Actor.new()
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func box(at: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	body.add_child(collider)
	body.position = at
	world.add_child(body)

func tick(body: Actor, dir: Vector2, sprint: bool, actors: Array) -> void:
	body.update_input(dir, sprint)
	if body.predicting:
		body.predicted_step(DT, actors)
	else:
		body.step(DT, actors)

func settle(body: Actor, at: Vector3) -> void:
	body.spawn_point = at
	body.revive()
	for i in 20:
		tick(body, Vector2.ZERO, false, [body])
	check(body.is_on_floor(), "The course starts on the solid floor")

func flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)

func rotated_courses() -> void:
	settle(host, Vector3(-8, 0, -4))
	settle(guest, Vector3(-8, 0, 2))
	var a := flat(host.position)
	var b := flat(guest.position)
	var worst_path := 0.0
	var worst_velocity := 0.0
	var brake_start := Vector2.ZERO
	for i in 68:
		var dir := Vector2.RIGHT if i < 18 else Vector2.DOWN if i < 48 else Vector2.ZERO
		var sprint := i >= 18 and i < 48
		tick(host, dir, sprint, [host])
		tick(guest, dir.rotated(TURN), sprint, [guest])
		worst_path = maxf(worst_path, (flat(host.position) - a).rotated(TURN).distance_to(flat(guest.position) - b))
		worst_velocity = maxf(worst_velocity, flat(host.velocity).rotated(TURN).distance_to(flat(guest.velocity)))
		if i == 0:
			check(is_equal_approx(host.velocity.x, 35.0 * DT), "The cardinal first stride keeps its traction")
		elif i == 17:
			check(is_equal_approx(host.velocity.x, Actor.WALK_SPEED), "The straight reaches the authored walk")
		elif i == 47:
			check(is_equal_approx(host.velocity.z, 8.5), "The corner reaches the authored sprint")
			brake_start = flat(host.position)
	check(worst_path < 0.002 and worst_velocity < 0.002,
		"Turning the course 45 degrees preserves every start, turn and braking frame (m=%f, m/s=%f)" % [worst_path, worst_velocity])
	var coast := flat(host.position).distance_to(brake_start)
	check(flat(host.velocity).is_zero_approx() and coast > 0.9 and coast < 1.1,
		"Releasing sprint coasts to rest in about one metre, not an instant stop (%f)" % coast)

func approach_and_rest(body: Actor) -> void:
	settle(body, Vector3.ZERO)
	neighbour.position = body.position + Vector3.RIGHT * 0.67
	var pack := [body, neighbour]
	for i in 8:
		tick(body, Vector2.RIGHT, false, pack)
	var gap := neighbour.position.x - body.position.x
	check(gap > 0.1 and gap < 0.46, "The soft capsules can approach inside a close measure (%f)" % gap)
	var peak_out := 0.0
	for i in 120:
		tick(body, Vector2.ZERO, false, pack)
		peak_out = maxf(peak_out, -body.velocity.x)
	gap = neighbour.position.x - body.position.x
	check(peak_out > 0.2 and peak_out <= 3.201 and gap > 0.45 and gap < 0.49 and flat(body.velocity).length() < 0.001,
		"After release the pair separates gently and stays at rest (peak=%f gap=%f)" % [peak_out, gap])

func wall_and_dive() -> void:
	settle(host, Vector3(5.2, 0, 0))
	for i in 20:
		tick(host, Vector2.RIGHT, false, [host])
	check(host.is_on_wall() and not host.crouch.crouched, "A wall stops travel without changing stance")
	var contact := host.position
	for i in 20:
		tick(host, Vector2.LEFT, false, [host])
	check(host.position.x < contact.x - 1.0, "Reversing direction walks straight away from the wall")
	neighbour.position = host.position + Vector3.BACK * 0.08
	host.update_input(Vector2.UP, false)
	host.press_jump(true)
	tick(host, Vector2.ZERO, false, [host, neighbour])
	check(host.roll.active, "A grounded dive starts beside a neighbour")
	check(flat(host.velocity).distance_to(flat(host.roll.velocity())) < 0.001, "A near neighbour cannot steer a dive")
	# The dive now starts a full stride farther from the wall. Give walking
	# its own interval rather than counting the roll's committed travel as walking.
	for i in ceili(host.roll.DURATION / DT):
		tick(host, Vector2.RIGHT, false, [host])
	for i in 30:
		tick(host, Vector2.RIGHT, false, [host])
	check(host.is_on_wall() and host.position.x < 5.65, "Walking after a dive cannot take the capsule through the wall")

func replay_pressure() -> void:
	# Same course in translated lanes, as if the owner were a half-metre out
	# at ACK. By the time the ACK arrives the neighbour has left the course.
	settle(guest, Vector3(0, 0, 0.5))
	tick(guest, Vector2.ZERO, false, [guest])
	var first := guest.latest_prediction_seq()
	neighbour.position = guest.position + Vector3.RIGHT * 0.12
	for i in 8:
		tick(guest, Vector2.ZERO, false, [guest, neighbour])
	settle(host, Vector3.ZERO)
	host.accept_network_input(Vector2.ZERO, false, first, -1, [])
	host.step(DT, [host])
	var ack := host.snapshot()
	neighbour.position = host.position + Vector3.RIGHT * 0.12
	for i in 8:
		host.accept_network_input(Vector2.ZERO, false, first + i + 1, -1, [])
		host.step(DT, [host, neighbour])
	neighbour.position = Vector3(10, 0, 10)
	var corrections := guest.prediction_corrections
	guest.reconcile(ack, [guest, neighbour])
	check(guest.prediction_corrections == corrections + 1 and guest.position.distance_to(host.position) < 0.002
		and flat(guest.velocity).distance_to(flat(host.velocity)) < 0.002, "An owned replay takes each frame's pressure once, not eight samples of today's neighbour")

func run() -> void:
	root.add_child(world)
	box(Vector3(0, -0.5, 0), Vector3(48, 1, 48))
	box(Vector3(6, 1.5, 0), Vector3(0.2, 3, 16))
	host.authoritative = true
	guest.predicting = true
	for body in [host, guest, neighbour]:
		world.add_child(body)
		body.rig.set_physics_process(false)
	await physics_frame
	rotated_courses()
	approach_and_rest(host)
	approach_and_rest(guest)
	wall_and_dive()
	replay_pressure()
	world.free()
	print("WARBAND_TRACTION_REGRESSION failures=%d" % failures)
	quit(1 if failures else 0)
