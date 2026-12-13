extends SceneTree
## Run after the ranged carry hooks are installed. Drive the public rig clock;
## read the actual displayed string, tips, sockets and imported knuckles.
const Archer = preload("res://scripts/archer.gd")
const Bow = preload("res://scripts/bow.gd")
var failures := 0
var emitted := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func run() -> void:
	for height: float in [0.86, 1.14]:
		var r := Archer.new()
		r.appearance = {"height": height}
		root.add_child(r)
		r.set_physics_process(false)
		r.arrow_released.connect(func(_o, _d, _speed, _charge): emitted += 1)
		var heading := Vector3.FORWARD.rotated(Vector3.UP, 0.72)
		r.set_locomotion(Vector3.ZERO, true, heading)
		r.aim_at(r.global_position + Vector3.UP * 1.55 * height + heading * 20.0)
		for i in Archer.BOW_DATA.size():
			r.set_bow(i)
			for magical in (1 if r.is_crossbow() else 2):
				r.bow_no_nock = magical != 0
				check_cycle(r, height, "%s%s at %.2f" % [Archer.BOW_DATA[i].name,
					" Magical Nock" if r.bow_no_nock else "", height])
		r.free()
	print("REST_BOWS_REGRESSION failures=", failures)
	quit(1 if failures else 0)

func check_cycle(r: Archer, height: float, label: String) -> void:
	var before := emitted
	var piece := r.active_bow
	for _tick in 90:
		r.advance_animation(0.05)
	var left := r._bone_world(r._arms[0][2]) * r._palm_left
	var right := r._bone_world(r._arms[1][2]) * r._palm_right
	var ls := r._bone_world(r._arms[0][0]).origin
	var rs := r._bone_world(r._arms[1][0]).origin
	var mid := (ls + rs) * 0.5
	var side := (rs - ls).slide(Vector3.UP).normalized()
	var pad := r._bone_world(r._ranged_fingers[0][2]).origin
	check(left.distance_to(piece.get_grip_position()) < 0.002 * height, label + ": left palm on grip")
	check(pad.distance_to(piece.get_support_finger_position()) < 0.029 * height, label + ": index on wrap")
	if r.is_crossbow():
		var butt := piece.to_global(Bow.CB_BUTT)
		var face := piece.to_global(Bow.CB_TRIGGER_FACE)
		check(maxf(left.y, right.y) < mid.y - 0.24 * height and butt.y < rs.y - 0.19 * height, label + ": unshouldered")
		check(piece.get_arrow_direction().dot(-side) > 0.6, label + ": rail crosses body")
		check(right.distance_to(piece.to_global(Bow.CB_TRIGGER)) < 0.012 * height, label + ": palm on trigger grip")
		check(r._bone_world(r._ranged_fingers[1][2]).origin.distance_to(face) < 0.022 * height, label + ": index on trigger face")
		check(piece.nocked_arrow.visible and piece.normalized_draw > 0.99, label + ": crossbow rests loaded")
	else:
		check(left.y < ls.y - 0.36 * height and right.y < rs.y - 0.30 * height, label + ": arms hang low")
		check(right.distance_to(piece.get_nock_position()) > 0.32 * height, label + ": spare palm clear of cord")
		check(is_zero_approx(piece.normalized_draw) and piece.nock.position.is_equal_approx(Vector3.BACK * Bow.BRACE_DISTANCE), label + ": braced, not drawn")
		check(piece.nocked_arrow.visible and piece.nocked_arrow.position.is_equal_approx(piece.nock.position), label + ": ready display on string")
		for tip in [piece._tip_caps[0], piece._tip_caps[1], piece.arrow_tip]:
			var p: Vector3 = tip.global_position
			check((p - mid).dot(side) < -0.20 * height and p.y > r.global_position.y + 0.055 * height, label + ": limb and shaft clear of legs and floor")
	check(r.phase == "READY" and emitted == before, label + ": resting never looses")
	var rotation := piece.global_basis.orthonormalized().get_rotation_quaternion()
	r.begin_draw() # This immediately solves the pose with zero elapsed time.
	if r.is_crossbow():
		check(r.phase == "HOLDING" and r.draw_amount == 1.0 and piece.normalized_draw > 0.99, label + ": trigger is ready immediately")
		check(r.bow_hand.global_position.distance_to(piece.get_grip_position()) < 0.002 * height and r.string_hand.global_position.distance_to(piece.to_global(Bow.CB_TRIGGER)) < 0.012 * height, label + ": both hands stay on the raised stock")
	else:
		check(r.phase == "DRAWING" and left.distance_to(r.bow_hand.global_position) < 0.025 * height and right.distance_to(r.string_hand.global_position) < 0.025 * height, label + ": first press retains both hands")
		check(rotation.angle_to(piece.global_basis.orthonormalized().get_rotation_quaternion()) < deg_to_rad(8), label + ": first press retains piece orientation")
	check(emitted == before, label + ": raising never looses")
	if height > 1.0:
		r.advance_animation(r.charge_seconds())
		check(r.phase == "HOLDING" and piece.normalized_draw > 0.99, label + ": full charge")
	else:
		r.advance_animation(1.0 / 60.0) # A tap out of rest is also a real release.
	var origin := piece.get_arrow_origin()
	r.release_string()
	check(emitted == before + 1 and r.last_arrow_visual_origin.is_equal_approx(origin), label + ": only release emits, from real visual tip")
	r.advance_animation(r.release_seconds() + r.recover_seconds() + 0.001)
	check(r.phase == "READY" and emitted == before + 1, label + ": normal settle, no extra shot")
