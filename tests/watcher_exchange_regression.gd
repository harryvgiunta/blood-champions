extends SceneTree
## One real bout, not a clip carousel. Optional rendered proof:
## godot --path . --fixed-fps 60 --resolution 800x450 --script res://tests/watcher_exchange_regression.gd -- --side-on
## The frames in .runtime/watcher-exchange are sampled from the same damage/AI
## run as the assertions. No clip, rig phase or character position is scrubbed.
const Watcher = preload("res://scripts/warband/cage_watcher.gd")
const OUT := "res://.runtime/watcher-exchange/"
const STEP := 1.0 / 60.0
var failures := 0
var hits := [0, 0]
var phases := []
var captures := {}
var camera: Camera3D
var capture := false

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func run() -> void:
	capture = OS.get_cmdline_user_args().has("--side-on")
	var field := Node3D.new()
	root.add_child(field)
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 1, 80)
	shape.shape = box
	floor_body.position.y = -0.5
	floor_body.add_child(shape)
	field.add_child(floor_body)
	if capture:
		setup_camera(field, floor_body, box.size)
	var hunter = spawn(field, "Exchange1", "ossuary_stalker", "club_makeshift", Vector3(0, 0.1, 2.4))
	var rival = spawn(field, "Exchange2", "hollow_warden", "dagger_ironwood", Vector3(0, 0.1, -2.4))
	rival.rotation.y = PI
	var guest = spawn(field, "Exchange3", "ossuary_stalker", "club_makeshift", Vector3(30, 0.1, 0))
	guest.mark_replica()
	guest.attacked.connect(func(_a, _b, _c): check(false, "guest booked a blow"))
	hunter.attacked.connect(on_blow.bind(0, rival))
	rival.attacked.connect(on_blow.bind(1, hunter))
	hunter.hunt(rival)
	rival.hunt(hunter)
	var seen := {}
	var saw_stab := false
	var previous := ""
	var received := false
	for frame in 1500:
		await physics_frame
		var state := str(hunter.state)
		var move := str(hunter._committed_attack)
		if state == "WINDUP" and previous != state:
			phases.append(move)
		if state == "STRIKE":
			seen[move] = true
		if rival.state == "STRIKE" and rival._committed_attack == "stab":
			saw_stab = true
		# Deliberately lose the first windup. The guest may join on STRIKE, but
		# not open another windup, advance the AI or land an extra hit.
		if frame % 4 == 0 and (received or state == "STRIKE"):
			var packet: Dictionary = hunter.snapshot()
			packet.p += Vector3(30, 0, 0) # keep the two worlds physically apart
			guest.apply_snapshot(packet, frame)
			if state == "STRIKE":
				check(guest._visual.rig.has_melee("right") and guest._visual.rig.melee_variant("right") == move,
					"guest did not join the committed %s at %.3f" % [move, hunter._state_time])
			received = true
		previous = state
		if capture:
			var focus: Vector3 = hunter.global_position.lerp(rival.global_position, 0.5) + Vector3.UP * 1.38
			var side: Vector3 = (rival.global_position - hunter.global_position).cross(Vector3.UP).normalized()
			if side.is_zero_approx():
				side = hunter.global_basis.x
			camera.global_position = focus + side * 7.4 + Vector3.UP * 0.60
			camera.look_at(focus)
			var tag := moment(hunter)
			if (tag.is_empty() or captures.has(tag)) and rival._committed_attack == "stab":
				tag = moment(rival)
			if not tag.is_empty() and not captures.has(tag):
				captures[tag] = true
				await RenderingServer.frame_post_draw
				var image := root.get_texture().get_image()
				check(image != null and image.save_png(OUT + tag + ".png") == OK, "failed to capture " + tag)
		if seen.has("diagonal_left") and seen.has("diagonal_right") and seen.has("overhead") and saw_stab \
				and hits.min() > 0 and state == "RECOVER" and hunter._state_time > 0.18:
			break
	check(received, "no guest strike packet")
	check(seen.has("diagonal_left") and seen.has("diagonal_right") and seen.has("overhead"),
		"one equipped club did not load both flanks and plant an overhead: %s" % str(phases))
	check(saw_stab, "the shiv did not step and thrust in this fight")
	check(hits.min() > 0 and hunter.health < hunter.max_health and rival.health < rival.max_health,
		"the bodies did not actually wound each other: %s" % str(hits))
	# Cross behind the committed line, still well inside the hurt radius.
	# It must spend this stroke at contact, not reacquire the quarry at its back.
	var evaded := false
	for frame in 360:
		await physics_frame
		if hunter.state != "STRIKE" or hunter._struck:
			continue
		check(hunter._target == rival, "the committed dodge target must be the rival")
		rival.set_physics_process(false)
		rival.global_position = hunter.global_position - hunter._strike_direction * 0.8
		var before := int(hits[0])
		for tick in 30:
			await physics_frame
			if hunter._struck:
				break
		evaded = hunter._struck and int(hits[0]) == before
		break
	check(evaded, "a dodge behind the strike was wounded, or its contact never resolved")
	print("WATCHER_EXCHANGE_REGRESSION moves=", phases, " hits=", hits, " captures=", captures.keys(), " failures=", failures)
	field.queue_free()
	await process_frame
	quit(1 if failures else 0)

func spawn(field: Node3D, label: String, species: String, piece: String, at: Vector3):
	var body = Watcher.new()
	body.name = label
	body.mob_id = species
	body.weapon_item = piece
	body.health_pool = 500.0 # survive long enough for several exchanges
	body.safe_center = Vector3(-900, 0, -900)
	body.position = at
	field.add_child(body)
	return body

func on_blow(attacker, amount: float, target, slot: int, opponent: CharacterBody3D) -> void:
	check(target == opponent and target != attacker, "a strike belongs to the opposed quarry, never to its source")
	var contact := float(attacker.profile.strike) * 0.34
	var clock := float(attacker._state_time)
	check(attacker.state == "STRIKE" and clock >= contact and clock - contact <= STEP + 0.0001,
		"contact outside physics tick: %.4f vs %.4f" % [clock, contact])
	var rig = attacker._visual.rig
	check(rig.has_melee("right") and rig.melee_variant("right") == attacker._committed_attack,
		"damage without its own committed arm")
	var window: Vector2 = rig._melee_window("right")
	var hand_time := float(rig.melee_cut_progress("right")) * float(rig.melee_seconds("right"))
	check(hand_time >= window.x and hand_time <= window.y + STEP,
		"%s hurt outside its authored window: %.3f vs %s" % [attacker._committed_attack, hand_time, window])
	hits[slot] += 1
	target.note_attacker(attacker)
	target.take_damage(amount, 90)

func moment(body) -> String:
	var key := str(body._committed_attack)
	match str(body.state):
		"CIRCLE":
			if body._achieved_motion.length() > 1.8:
				return "approach"
		"WINDUP":
			if float(body._state_time) >= float(body.profile.effective_windup) * 0.85:
				return key + "_load"
		"STRIKE":
			if body._struck:
				return key + "_contact"
		"RECOVER":
			if float(body._state_time) > float(body.profile.recover) * 0.25:
				return key + "_recovery"
	return ""

func setup_camera(field: Node3D, floor_body: Node3D, size: Vector3) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var plane := MeshInstance3D.new()
	var slab := BoxMesh.new()
	slab.size = size
	plane.mesh = slab
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.24, 0.25, 0.23)
	plane.material_override = mat
	floor_body.add_child(plane)
	var world := WorldEnvironment.new()
	var room := Environment.new()
	room.background_mode = Environment.BG_COLOR
	room.background_color = Color(0.18, 0.21, 0.24)
	room.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	room.ambient_light_color = Color(0.85, 0.89, 1.0)
	room.ambient_light_energy = 0.85
	world.environment = room
	field.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, 38, -8)
	sun.shadow_enabled = true
	field.add_child(sun)
	camera = Camera3D.new()
	camera.fov = 41
	field.add_child(camera)
	camera.current = true
