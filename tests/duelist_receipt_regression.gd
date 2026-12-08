extends SceneTree
## A performed stroke and the shoulder left at a blink belong to the sending
## pose, even when the sign is parented to a differently oriented replica.
const Abilities = preload("res://scripts/warband/warband_abilities.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const Ink = preload("res://scripts/vfx/action_ink.gd")
const Frames = Ink.Frames
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func run() -> void:
	var stage := Node3D.new()
	root.add_child(stage)
	stage.rotation.y = -.35
	var actor := Body.new()
	actor.name = "Remote"
	stage.add_child(actor)
	actor.position = Vector3(-14, 4, 1)
	actor.rotation.y = -1.4
	var replica: Node3D = actor.rig
	var mirror := Abilities.new()
	stage.add_child(mirror)
	mirror.setup(stage, null)
	var sign := Abilities.SignPose.new()
	replica.add_child(sign)
	sign.set_meta(&"sign_source_rig", replica)
	sign.global_transform = Transform3D(Basis(Vector3.UP, 1.17), Vector3(972, 15, -318))
	var pose := sign.global_transform
	var heading := -pose.basis.z
	var grip := pose * Vector3(.04, 1.27, -.40)
	var tip := pose * Vector3(-.41, 1.03, -.91)
	var edge := Transform3D(Basis.looking_at(heading), grip.lerp(tip, .56))
	sign.event = {"right": [grip, tip]}
	var steel := Frames.weapon(sign, "right", heading)
	check(steel.origin.distance_to(grip) < .002 and (steel.origin - steel.basis.z).distance_to(tip) < .002,
		"Signed blade lost the received grip, length or direction")
	check(_socket(sign, "crosscut", "edge", heading).is_equal_approx(edge), "Cut missed the signed steel midpoint")
	sign.event = {}
	var fallback := _socket(sign, "crosscut", "blade", Vector3.ZERO)
	check(fallback.is_finite() and fallback.basis.determinant() > .99 and fallback.origin.distance_to(pose.origin) > .8,
		"Absent blade lost its fallback grip or frame")
	sign.event = {"right": [grip, grip]}
	var collapsed := _socket(sign, "crosscut", "blade", Vector3.ZERO)
	check(collapsed.is_finite() and collapsed.basis.determinant() > .99 and collapsed.origin.distance_to(grip) < .002,
		"Zero-length signed blade lost its real grip or made a singular basis")

	var eye := Camera3D.new()
	stage.add_child(eye)
	eye.look_at_from_position(pose.origin + Vector3(2, 2, 4), grip)
	eye.make_current()
	var optical := DisplayServer.get_name() != "headless"
	var first := {"seq": 1, "clone": "Remote", "tick": 11, "id": "crosscut", "cue": "arc", "index": 0,
		"pose": pose, "direction": heading, "aim": grip + heading, "right": [grip, tip]}
	mirror.apply_sign(first)
	if not optical:
		# Headless explicitly culls all ink. Exercise the socket's second-stroke
		# contract with the same station a visible first beat leaves on the rig.
		replica.set_meta(&"stroke_station", {"id":"crosscut", "feet":pose.origin, "tip":tip, "edge":edge, "ms":Time.get_ticks_msec()})
	else:
		check(replica.has_meta(&"stroke_station"), "First signed stroke did not retain a station on its source")
	var second := first.duplicate()
	second.seq = 2
	second.index = 1
	second.right = [grip + pose.basis.x * .2, pose * Vector3(.47, 1.51, -.82)]
	sign.event = second
	check(_socket(sign, "crosscut", "crossing", heading).is_equal_approx(edge), "Second signed pass lost the first edge")
	check(not _socket(sign, "moth_stitch", "stitch", heading).origin.is_finite(), "A different performance borrowed the station")
	sign.remove_meta(&"sign_source_rig")
	check(not _socket(sign, "crosscut", "crossing", heading).origin.is_finite(), "Another source borrowed the first caster's station")
	sign.set_meta(&"sign_source_rig", replica)
	sign.global_position += Vector3.RIGHT * 5
	check(not _socket(sign, "crosscut", "crossing", heading).origin.is_finite(), "A discontinuous pose bridged a discarded stroke")
	sign.global_transform = pose
	mirror.apply_sign(second)
	if optical: _expect_page("crosscut", "arc", 1, "crossing", edge.origin)

	var joints: Dictionary = replica.get_joint_positions()
	var mid: Vector3 = (joints.left_shoulder + joints.right_shoulder) * .5
	var fallback_chest := sign.to_global(replica.to_local(mid)) - Vector3.UP * .13
	check(_socket(sign, "backstab", "chest", heading).origin.distance_to(fallback_chest) < .002,
		"Unsampled shoulders were not fitted into the signed frame")
	var arrival := pose.translated(Vector3(7, 0, -4))
	var signed_mid := arrival * Vector3(.33, 1.57, -.23)
	var arrival_chest := signed_mid - Vector3.UP * .13
	var shoulders := {"left_shoulder": signed_mid + arrival.basis.x * .18, "right_shoulder": signed_mid - arrival.basis.x * .18}
	sign.global_transform = arrival
	sign.set_meta(&"sign_joints", shoulders)
	var chest := _socket(sign, "backstab", "chest", heading)
	check(chest.origin.distance_to(arrival_chest) < .002 and chest.basis.y.dot(Vector3.UP) > .999,
		"Reentry lost its signed shoulders or world vertical")
	mirror.apply_sign({"seq":3, "clone":"Remote", "tick":12, "id":"backstab", "cue":"reentry", "index":0,
		"pose":arrival, "joints":shoulders, "direction":heading, "aim":signed_mid+heading})
	if optical: _expect_page("backstab", "reentry", 0, "chest", arrival_chest)

	# A duplicate contact does not draw again, even if the repeated payload
	# names a new position. No actor/runner or damage call is needed to draw it.
	var at := grip + heading
	var normal := Vector3.RIGHT
	var hit := {"seq":4, "clone":"Remote", "tick":13, "id":"double_slash", "cue":"impact", "index":1, "at":at, "normal":normal}
	var health_before := actor.health
	check(Ink.has_event("double_slash", "impact", 1), "Booked slash contact has no impact page")
	mirror.apply_sign(hit)
	hit.at = at + Vector3.UP * 4
	mirror.apply_sign(hit)
	check(mirror._last_sign == 4 and actor.health == health_before and not actor.ability.active,
		"Replaying an impact booked gameplay or advanced the receipt clock")
	if optical: _expect_page("double_slash", "impact", 1, "contact", at, normal)
	print("DUELIST_RECEIPT_REGRESSION failures=", failures)
	quit(1 if failures else 0)


func _socket(sign: Node3D, id: String, anchor: String, heading: Vector3) -> Transform3D:
	return Frames.socket(sign, id, anchor, heading, Vector3.INF, Vector3.INF, {})


func _expect_page(id: String, event: String, index: int, anchor: String, at: Vector3, normal := Vector3.ZERO) -> void:
	var matched := 0
	for recipe: Dictionary in Ink.pages(id, event, index):
		if recipe.anchor != anchor: continue
		for draw in get_nodes_in_group(Ink.ACTIVE):
			if draw.mesh != recipe.mesh: continue
			matched += 1
			if normal.is_zero_approx():
				check(draw.global_position.distance_to(at) < .002, "%s/%s missed its signed %s" % [id, event, anchor])
			else:
				var offset: Vector3 = draw.global_position - at
				check(offset.length() < .04 and offset.slide(normal).length() < .002 and draw.global_basis.y.dot(normal) > .999,
					"Contact ink left the booked point or faced away from its normal")
	check(matched == 1, "%s/%s drew %d copies at %s" % [id, event, matched, anchor])
