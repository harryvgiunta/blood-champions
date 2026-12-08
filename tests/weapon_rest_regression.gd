extends SceneTree
## A quiet READY body is still armed. Drive the public combat/animation clocks;
## measure the visible piece and the joints, not an IK target or a clip name.
const Archer = preload("res://scripts/archer.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const Skills = preload("res://scripts/ability_rules.gd")
const DT := 0.05
const BEFORE := 59 # 2.95 s after the last activity
const FULL := 76   # 3.80 s

var host: Body
var rig: Archer
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func advance(frames: int) -> void:
	for frame in frames:
		rig.advance_animation(DT)
		host.combat.advance(DT)

func stand(frames: int) -> void:
	for frame in frames:
		# The owner submits neutral controls every tick, not just on release.
		rig.set_roll(-1.0, Vector3.FORWARD)
		rig.set_cover(false, Vector3.ZERO, 0.0, false, Vector3.ZERO)
		rig.set_locomotion(Vector3.ZERO, true)
		advance(1)

func axis(actor: Archer, hand := "right") -> Vector3:
	if actor.weapon == "bow":
		return actor.active_bow.get_arrow_direction()
	return actor.get_blade_base(hand).direction_to(actor.get_blade_tip(hand))

func visible_kit(expected: Array) -> bool:
	# Inspect *all* built pieces, not just the rig's active pointers: a stale
	# second sword or bow left behind during a change is a real visible ghost.
	var seen: Array = []
	for node in rig.get_children():
		if node is Archer.Sword or node is Archer.Dagger or node is Archer.Bow or node is Archer.Staff:
			if (node as Node3D).is_visible_in_tree(): seen.append(node)
	if seen.size() != expected.size(): return false
	for node in expected:
		if node not in seen: return false
	return true

func family(kind: String) -> void:
	var expected: Array
	match kind:
		"dual":
			rig.set_off_weapon("sword", 0, true)
			check(rig.set_weapon("dual"), "Both steel pieces equip")
			expected = [rig.active_sword, rig.active_off_weapon]
		"pole":
			rig.set_weapon("sword")
			rig.set_staff(0, true)
			expected = [rig.active_staff]
		"bow":
			rig.set_staff(0, false)
			rig.set_weapon("bow")
			expected = [rig.active_bow]
		_:
			rig.set_weapon("sword")
			rig.set_sword(1)
			expected = [rig.active_sword]
	rig.set_locomotion(Vector3.FORWARD * 2.0, true)
	advance(FULL)
	rig.set_locomotion(Vector3.ZERO, true)
	var root_pose := rig.global_transform
	stand(BEFORE)
	for repeat in 16: rig.advance_animation(0.0)
	var ready := rig.get_joint_positions()
	var ready_axis := axis(rig)
	check(rig.phase == "READY" and rig._rest_weight < 0.001 and visible_kit(expected),
		"%s: travel earns no rest; after stopping the old ready grip lasts 3 s" % kind)
	if kind == "sword": check(ready_axis.y > 0.35, "Before the delay the real sword is still raised")
	var off_axis := axis(rig, "left") if kind == "dual" else Vector3.ZERO
	stand(FULL - BEFORE)
	var relaxed := rig.get_joint_positions()
	var angle := rad_to_deg(ready_axis.angle_to(axis(rig)))
	var wrist := "left_wrist" if kind == "bow" else "right_wrist"
	var shift: float = ready[wrist].distance_to(relaxed[wrist])
	check(angle > 12.0 and shift > 0.045, "%s: actual weapon turns %.1f deg; holding wrist moves %.3f m" % [kind, angle, shift])
	if kind == "dual":
		check(off_axis.angle_to(axis(rig, "left")) > 0.2 and ready.left_wrist.distance_to(relaxed.left_wrist) > 0.045,
			"Dual: the second blade and its own wrist settle too")
	check(rig.phase == "READY" and rig._rest_weight > 0.99 and visible_kit(expected),
		"%s: same kit, full rest, gameplay READY at 3.8 s" % kind)
	var drift := 0.0
	var height_error := 0.0
	for frame in 12:
		advance(1)
		var j := rig.get_joint_positions()
		for foot in ["left_foot", "right_foot"]:
			drift = maxf(drift, relaxed[foot].distance_to(j[foot]))
			height_error = maxf(height_error, absf(j[foot].y))
	check(rig.global_transform.is_equal_approx(root_pose) and drift < 0.04 and height_error < 0.055,
		"%s: no root motion; planted soles drift %.3f m, ground error %.3f m" % [kind, drift, height_error])
	if kind == "bow":
		check(host.combat.begin_draw() and rig.phase == "DRAWING", "Full rest accepts a bow draw on the press")
		host.combat.stop()

func awake(label: String) -> void:
	check(rig.phase == "READY" and rig._rest_weight < 0.001 and axis(rig).y > 0.35,
		"%s: still in the raised ready grip before the new delay expires" % label)

func interruptions() -> void:
	# Each activity interrupts a fully relaxed, stationary swordsman. Carrying
	# the old idle time through even one interruption fails the next ready gate.
	for action in ["guard", "crouch", "roll", "air", "travel", "gear", "hit", "ability"]:
		match action:
			"guard": check(host.combat.start_block(Vector3.FORWARD), "Rest accepts guard")
			"crouch": rig.set_cover(false, Vector3.ZERO, 1.0, false, Vector3.ZERO)
			"roll": rig.set_roll(0.35, Vector3.FORWARD)
			"air": rig.set_locomotion(Vector3.ZERO, false) # Apex: zero velocity is not planted.
			"travel": rig.set_locomotion(Vector3.FORWARD * 2.0, true)
			"gear": rig.set_sword(0) # Same weapon mode, different piece.
			"hit": rig.set_hit_react(0.40)
			"ability": rig.begin_ability(Skills.by_id("quick_cut"), Vector3.FORWARD)
		var held: bool = action in ["guard", "crouch", "roll", "air", "travel"]
		advance(FULL if held else 1)
		check(rig._rest_weight < 0.01, "%s takes priority over rest" % action)
		match action:
			"guard": host.combat.stop_block()
			"crouch": rig.set_cover(false, Vector3.ZERO, 0.0, false, Vector3.ZERO)
			"roll": rig.set_roll(-1.0, Vector3.FORWARD)
			"air", "travel": rig.set_locomotion(Vector3.ZERO, true)
			"hit": advance(7)
			"ability":
				check(rig.is_ability(), "The equipped arm is performing the skill")
				for frame in 100:
					if not rig.is_ability(): break
					advance(1)
		# Gear already used a tick. Leave two ticks of headroom at boundaries.
		stand(BEFORE - 2)
		awake(action)
		stand(FULL - BEFORE + 4)
		check(rig._rest_weight > 0.99 and axis(rig).y < 0.20, "%s: the standing sword settles again" % action)

func wire() -> Dictionary:
	var packet := host.pack_body_snapshot()
	# Compare encoded bytes, not field count or the much looser MTU. Original
	# 18-value neutral pose, with the two running seconds at double precision.
	var legacy := ["READY", 0.0, false, 0.1, Vector3.ZERO, 0.0, 0.0, 0.0,
		Vector3.ZERO, Vector3.ZERO, Quaternion.IDENTITY, 0.0, -1.0, Vector4.ZERO,
		0.1, 0.1, 0.0, 0.0]
	if rig.phase == "READY":
		check(packet.size() == 26 and var_to_bytes(packet[16]).size() <= var_to_bytes(legacy).size(),
			"Rest fits the original body/animation packet (including the running stride scalar)")
	return Body.unpack_body_snapshot(bytes_to_var(var_to_bytes(packet)))

func round_trip() -> void:
	var peer := Body.new()
	root.add_child(peer)
	peer.rig.set_physics_process(false)
	peer.set_process(false)
	var remote: Archer = peer.rig
	var packet := wire()
	check(packet.grounded, "Host is physically grounded in the packed body snapshot")
	peer.apply_snapshot(packet, 10) # No history and no 3 s of peer time.
	# A roster change can have its own short equipment blend. It must not cost
	# the joiner another inactivity delay. Advance both clocks equally.
	for frame in 6:
		advance(1)
		remote.advance_animation(DT)
		peer.apply_snapshot(wire(), 11 + frame)
	check(remote.phase == "READY" and axis(remote).angle_to(axis(rig)) < 0.12
		and remote.get_joint_positions().right_wrist.distance_to(rig.get_joint_positions().right_wrist) < 0.055,
		"Joining a rested host shows its relaxed blade AND arm, without waiting out the delay locally")
	var rested_axis := axis(remote)
	check(host.combat.begin_melee() and rig.has_melee("right"), "Full rest accepts the stationary attack on the press")
	advance(4)
	peer.apply_snapshot(wire(), 20)
	check(remote.has_melee("right") and remote._rest_weight < 0.01 and axis(remote).angle_to(rested_axis) > 0.15,
		"Host attack wakes the observer: %s w=%.3f, blade moved %.1f degrees" % [remote.phase,remote._rest_weight,rad_to_deg(axis(remote).angle_to(rested_axis))])
	for frame in 100:
		if not rig.is_melee(): break
		advance(1)
	advance(BEFORE - 1)
	awake("stationary attack recovery")
	peer.apply_snapshot(wire(), 24)
	var raised := axis(rig)
	var wrist: Vector3 = rig.get_joint_positions().right_wrist
	for frame in 18:
		advance(1)
		if rig._rest_weight >= 0.45: break
	var half := rig._rest_weight
	check(half >= 0.45 and half < 0.95 and rig.phase == "READY" and raised.angle_to(axis(rig)) > 0.15
		and wrist.distance_to(rig.get_joint_positions().right_wrist) > 0.02,
		"After a stationary swing the actual arm and blade pass through an intermediate rest pose")
	packet = wire()
	peer.apply_snapshot(packet, 30)
	var half_axis := axis(remote)
	check(half_axis.angle_to(axis(rig)) < 0.16, "The observer sees the host's actual halfway grip")
	var half_wrist: Vector3 = remote.get_joint_positions().right_wrist
	for tick in range(31, 55):
		peer.apply_snapshot(packet, tick) # Fresh tick, same host sample, NO elapsed animation time.
	check(remote.phase == "READY" and absf(remote._rest_weight - half) < 0.025 and half_axis.angle_to(axis(remote)) < 0.015
		and half_wrist.distance_to(remote.get_joint_positions().right_wrist) < 0.005,
		"Zero-dt rest reapplication: w=%.3f (host %.3f), drift %.2f deg, %.3f m" % [remote._rest_weight,half,rad_to_deg(half_axis.angle_to(axis(remote))),half_wrist.distance_to(remote.get_joint_positions().right_wrist)])
	check(host.combat.begin_melee() and rig.has_melee("right"), "Half-rest accepts a second attack on the press")
	peer.free()

func run() -> void:
	var ground := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20, 1, 20)
	collider.shape = box
	ground.add_child(collider)
	ground.position.y = -0.5
	root.add_child(ground)
	host = Body.new()
	host.authoritative = true
	host.position = Vector3(2, 0.08, 1)
	root.add_child(host)
	rig = host.rig
	rig.set_physics_process(false)
	host.set_process(false)
	await physics_frame
	await physics_frame
	host.apply_floor_snap()
	host.combat.grounded = host.is_on_floor()
	host.combat.set_aim(host.position + Vector3(0, 1.5, -20))
	check(is_equal_approx(Archer.REST_DELAY, 3.0), "The quiet delay is three simulation seconds")
	for kind in ["dual", "pole", "bow", "sword"]: family(kind)
	interruptions()
	round_trip()
	host.free()
	ground.free()
	print("WEAPON_REST_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
