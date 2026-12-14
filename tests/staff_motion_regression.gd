extends SceneTree
## Two staff sweep rows, the retained overhead, real skinned grips and wire poses.
## Timing/held/bonus coverage lives in attack_repeat_regression --case=staff.
const Archer = preload("res://scripts/archer.gd")
const Kit = preload("res://scripts/player_state.gd")
const Staff = preload("res://scripts/staff.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const SkinSamples = preload("res://tests/melee_skin_samples.gd")
const PHASE_STEP := 1.0 / 48.0
var world := Node3D.new()
var host := Archer.new()
var guest := Archer.new()
var skin := SkinSamples.new()
var failures := 0
var checks := 0
var contacts := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("STAFF_MOTION_FAIL " + message)

func dress(item: String) -> void:
	for rig in [host, guest]:
		rig.end_melee()
		rig.apply_loadout(Kit.build_loadout(item, "", {}))
		rig.set_locomotion(Vector3.ZERO, true)
		rig.aim_at(Vector3(0, 1.2, -20))
		rig.advance_animation(0.3)

func run() -> void:
	root.add_child(world)
	for rig in [host, guest]:
		world.add_child(rig)
		rig.set_physics_process(false)
		rig.set_process(false)
	skin.bind(host)
	host.melee_sweep.connect(contact)
	for item in ["staff_fire", "staff_bone"]:
		var high := sweep(item, "diagonal_right")
		var low := sweep(item, "diagonal_left")
		check(high - low > 0.18, "%s: return cut crosses the waist below the chest cut (%.3f m vs %.3f m)" % [item, low, high])
		overhead(item)
		for variant in ["spin_slash", "diagonal_right", "diagonal_left", "overhead"]:
			circle(item, variant)
	world.free()
	print("STAFF_MOTION_REGRESSION checks=", checks, " failures=", failures)
	quit(int(failures != 0))

func contact(hand: String, _old_base: Vector3, _old_tip: Vector3,
		base: Vector3, tip: Vector3, radius: float) -> void:
	contacts += 1
	var window := host._melee_window(hand)
	check(host._right_melee_time >= window.x - 0.00001 and host._right_melee_time <= window.y + 0.00001,
		"the chamber and recovery cannot award extra hits")
	var held := host.active_staff as Node3D
	var model := held.get_node("Model") as MeshInstance3D
	var bounds := model.mesh.get_aabb()
	check(hand == "right" and radius > 0.0, "staff emits a physical main-hand shaft sweep")
	check(base.distance_to(held.to_global(Vector3(0, 0, Staff.SHAFT_START))) < 0.0001,
		"paid sample starts on the visible wood heel")
	check(tip.distance_to(model.to_global(Vector3(0, 0, bounds.position.z))) < 0.0001,
		"paid sample reaches the actual mesh head, not a sword socket or nominal length")

func grasp(rig: Archer, label: String, wide: bool) -> void:
	var held := rig.active_staff as Staff
	var right := rig._bone_world(rig._arms[1][2]) * rig._sword_grip
	var left := rig._bone_world(rig._arms[0][2]) * rig._sword_grip_left
	var a := held.to_local(right.origin)
	var b := held.to_local(left.origin)
	for palm: Vector3 in [a, b]:
		check(Vector2(palm.x, palm.y).length() < 0.008, label + ": both palms remain on the shaft axis")
		check(palm.z < Staff.SHAFT_START and palm.z > Staff.SHAFT_START - float(held.blade_length),
			label + ": neither hand slips past the finite wood")
	for socket: Transform3D in [right, left]:
		check(socket.basis.z.normalized().dot(held.global_basis.z.normalized()) > 0.99,
			label + ": each wrist grips across the same rigid bar")
	if wide:
		check(a.z - b.z > 0.40 and a.z - b.z < 0.49, label + ": sweep uses separated hands, not a sword hilt clasp")
		var centre := Staff.SHAFT_START-float(held.blade_length)*0.5
		check(absf((a.z+b.z)*0.5-centre) < 0.02,
			label + ": the separated palms straddle the shaft midpoint, not the striking head")
		for side in ["l", "r"]:
			var pads := skin.sample(rig, held, side)
			check(pads.x < 0.035 and pads.y < 0.0, label + ": skinned fingers and opposed thumb touch wood " + str(pads))
	var heel := rig.get_blade_base("right")
	var head := rig.get_blade_tip("right")
	check(minf(heel.y, head.y) > rig.global_position.y + 0.025,
		label + ": both ends remain above the floor")
	var face := rig.head_hitbox_center()
	check(Geometry3D.get_closest_point_to_segment(face, heel, head).distance_to(face) > 0.18,
		label + ": neither end cuts through the head")

func sweep(item: String, variant: String) -> float:
	dress(item)
	contacts = 0
	check(host.begin_melee("right", variant), item + ": starts " + variant)
	var duration := host.melee_seconds("right")
	guest.apply_animation_state(host.get_animation_state())
	var load_tip := Vector3.ZERO
	var follow_tip := Vector3.ZERO
	var load_chest := Basis.IDENTITY
	var height := 0.0
	var count := 0
	var side := 1.0 if variant == "diagonal_right" else -1.0
	var previous := -host.active_staff.global_basis.z.normalized()
	var wrist := host._bone_world(host._arms[1][2]).basis.get_rotation_quaternion()
	for frame in range(1, 49):
		host.advance_animation(duration * PHASE_STEP)
		guest.advance_animation(duration * PHASE_STEP)
		var p := float(frame) * PHASE_STEP
		var label := "%s %s p=%.3f" % [item, variant, p]
		var axis := -host.active_staff.global_basis.z.normalized()
		check(axis.angle_to(previous) < 0.8, label + ": no end-for-end pop through a wrist change")
		previous = axis
		var next_wrist := host._bone_world(host._arms[1][2]).basis.get_rotation_quaternion()
		check(wrist.angle_to(next_wrist) < 1.25, label + ": driving hand rolls without snapping around the shaft")
		wrist = next_wrist
		var joints := host.get_joint_positions()
		var shoulders: Vector3 = (joints.left_shoulder + joints.right_shoulder) * 0.5
		var hips := host._bone_world(host._bones.pelvis).origin
		check(host._sleeve_gap(hips, shoulders, host.get_blade_base("right"), host.get_blade_tip("right")) > 0.20,
			label + ": the bar orbits outside the body throughout the cut")
		var live := p >= 0.30 and p <= 0.65
		grasp(host, label, live)
		# Send the actual packed animation payload. Late snapshots must retain
		# the committed clock even if the replica has different local haste.
		guest.run_rate_scale = 3.0
		guest.apply_animation_state(host.pack_animation_state(host.get_animation_state()))
		check(absf(guest.melee_progress_for("right") - host.melee_progress_for("right")) < 0.001,
			label + ": replica uses the committed phase, not its own haste")
		check(guest.get_blade_tip("right").distance_to(host.get_blade_tip("right")) < 0.035
			and guest.get_blade_base("right").distance_to(host.get_blade_base("right")) < 0.035,
			label + ": host and replica draw the same shaft endpoints")
		if not live: continue
		check(absf(axis.y) < 0.45, label + ": contact stays a sweep, not an overhead chop")
		var leading := host.get_blade_base("right") if side > 0 else host.get_blade_tip("right")
		if count == 0:
			load_tip = leading
			load_chest = host._bone_world(host._bones.spine_03).basis.orthonormalized()
		follow_tip = leading
		height += (host._bone_world(host._arms[0][2]) * host._sword_grip_left.origin).y
		count += 1
		if p > 0.62:
			check((-side * axis).dot(Vector3.FORWARD) > 0.70, label + ": striking end follows through toward the target")
			var chest := host._bone_world(host._bones.spine_03).basis.orthonormalized()
			check(load_chest.get_rotation_quaternion().angle_to(chest.get_rotation_quaternion()) > 0.35,
				label + ": torso unwinds with the arms")
	check((load_tip.y - follow_tip.y) * side > 0.15, item + " " + variant + ": high heel falls, low head rises")
	check(load_tip.x * side > 0.10 and follow_tip.x * side < -0.10,
		item + " " + variant + ": the striking end crosses the target from chamber to follow-through")
	check(contacts >= 6, item + " " + variant + ": real contact window emits chronological shaft samples")
	host.advance_animation(0.02)
	check(not host.is_melee(), item + ": complete recovery returns control")
	grasp(host, item + " recovered carry", false)
	return height / maxi(count, 1)

## A technique takes the full clock; an on-hit whirlwind has only the
## recovery. Neither may rotate the aim, detach a hand or restart on receipt.
func circle(item: String, variant: String) -> void:
	dress(item)
	var skill := variant == "spin_slash"
	var label := item + " " + variant
	var duration: float
	var start := 0.0
	if skill:
		host.begin_ability(Rules.by_id(variant), Vector3.FORWARD)
		duration = host.ability_duration
	else:
		check(host.begin_melee("right", variant), label + ": admit before proc")
		duration = host.melee_seconds("right")
		start = host._melee_window("right").y
		host.advance_animation(start)
		host.show_staff_whirlwind()
	var before := contacts
	var previous := host._model.global_basis.x.normalized()
	var angle := 0.0
	var radius := 0.0
	for frame in range(1, 49):
		host.advance_animation((duration - start) * PHASE_STEP)
		var direction := host._model.global_basis.x.normalized()
		angle += previous.signed_angle_to(direction, Vector3.UP)
		previous = direction
		check(host.global_basis.is_equal_approx(Basis.IDENTITY), label + ": aim stays fixed")
		var leading := host.get_blade_base("right") if variant == "diagonal_right" else host.get_blade_tip("right")
		radius = maxf(radius, leading.slide(Vector3.UP).length())
		grasp(host, label + " frame %d" % frame, false)
		if frame == 24:
			var packed := host.pack_animation_state(host.get_animation_state())
			guest.apply_animation_state(packed)
			guest.apply_animation_state(packed)
			check(host.get_blade_tip("right").distance_to(guest.get_blade_tip("right")) < 0.045,
				label + ": late replica joins the same turn")
	check(absf(absf(angle) - TAU) < 0.01 and radius > 1.20, label + ": one wide revolution, radius %.3f" % radius)
	check(contacts == before, label + ": spin adds no ordinary contacts")
	check(host.begin_melee("right", "diagonal_right"), label + ": back in control")
	host.advance_animation(host.melee_seconds("right") * 0.8)
	check(host.staff_whirlwind_progress() == 0.0, label + ": a later swing does not inherit the proc")

func overhead(item: String) -> void:
	dress(item)
	check(host.begin_melee("right", "overhead"), item + ": overhead remains available")
	var duration := host.melee_seconds("right")
	var window := host._melee_window("right") / duration
	check(window.distance_to(Vector2(0.495, 0.595)) < 0.0001,
		item + ": overhead keeps its original normalized windup and descent")
	guest.apply_animation_state(host.get_animation_state())
	var crest := 0.0
	for frame in range(1, 48):
		host.advance_animation(duration * PHASE_STEP)
		guest.advance_animation(duration * PHASE_STEP)
		var p := float(frame) * PHASE_STEP
		if p < window.x:
			crest = maxf(crest, host.get_blade_tip("right").y)
			grasp(host, "%s overhead gather p=%.3f" % [item, p], false)
		if p < 0.28: continue
		check(host.current_clip() == str(host._profile.clips.overhead.name),
			item + ": overhead retains its existing authored clip")
		var state := host.get_animation_state()
		state.draw = -2.0
		state.time = p * 2.0
		guest.apply_animation_state(state)
		check(host.get_blade_tip("right").distance_to(guest.get_blade_tip("right")) < 0.035
			and host.get_blade_base("right").distance_to(guest.get_blade_base("right")) < 0.035,
			item + ": faster overhead preserves the two-second trajectory at equal phase %.3f" % p)
		var held := host.active_staff as Node3D
		var a := held.to_local(host._bone_world(host._arms[1][2]) * host._sword_grip.origin)
		var b := held.to_local(host._bone_world(host._arms[0][2]) * host._sword_grip_left.origin)
		check(absf(a.z - b.z - 0.23) < 0.015,
			item + ": overhead keeps its original support station, not the new sweep clasp")
	check(crest > host.head_hitbox_center().y + 0.5, item + ": clear overhead lift before the descent")
	host.advance_animation(duration)
