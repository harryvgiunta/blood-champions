extends SceneTree

const Geo = preload("res://scripts/geo.gd")
const Archer = preload("res://scripts/archer.gd")
const Bow = preload("res://scripts/bow.gd")
var failures := 0
var checks := 0
var emitted := 0

func _initialize() -> void:
	call_deferred("run")

func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(description)

func check_limbs(rig: Node3D, label: String) -> void:
	var joints: Dictionary = rig.get_joint_positions()
	for side in ["left", "right"]:
		var suffix := "l" if side == "left" else "r"
		for segment in [["shoulder","elbow","lowerarm"],["elbow","wrist","hand"],["hip","knee","calf"],["knee","ankle","foot"]]:
			var bone: int = rig.skeleton.find_bone(segment[2]+"_"+suffix)
			var rest_length: float = rig.skeleton.get_bone_rest(bone).origin.length()
			check(absf(joints[side+"_"+segment[0]].distance_to(joints[side+"_"+segment[1]])-rest_length)<0.001, label+" retains the imported anatomical segment length")

func advance_to(rig: Node3D, desired_phase: String) -> void:
	for step in 240:
		if rig.phase == desired_phase:
			return
		rig.advance_animation(1.0 / 60.0)
	check(false, "Animation must reach " + desired_phase)

func check_bows(holder: Node3D) -> void:
	for kind in 3:
		var bow := Bow.new()
		bow.bow_kind = kind
		bow.bow_length = Archer.BOW_DATA[kind].length
		holder.add_child(bow)
		var cord_length: float = bow._strings[0].basis.y.length()
		var wood_lengths: Array[float] = []
		for piece in bow._limbs:
			wood_lengths.append(piece.basis.y.length())
		for draw in [0.2, 0.65, 1.0]:
			bow.set_draw(draw)
			for cord in bow._strings:
				check(absf(cord.basis.y.length() - cord_length) < 0.0001, "Drawing must not stretch the bowstring")
			for index in bow._limbs.size():
				check(absf(bow._limbs[index].basis.y.length() - wood_lengths[index]) < 0.0001, "Bending must not stretch wood segments")
		bow.free()

## A crossbow is a gun, not a drawn bow: a prod of fixed-length segments, a
## string latched on a rail, a bolt riding that latch, a winch, and furniture
## baked into one instance. Each of those is what separates it from a bow wearing
## a stock, so each of those is what this checks - and a piece that started
## stretching its prod or losing its bolt to the wrong frame fails here.
func check_crossbows(holder: Node3D) -> void:
	for kind in [4, 5]:
		var row: Dictionary = Archer.BOW_DATA[kind]
		var piece := Bow.new()
		piece.bow_kind = kind
		piece.bow_length = float(row.length)
		piece.style = str(row.get("style", "bow"))
		holder.add_child(piece)
		check(piece.style == "crossbow", "the %s builds a crossbow" % row.name)
		check(piece._limbs.size() == Bow.CB_SEGMENTS * 2, "the %s's prod is a real chain" % row.name)
		check(piece.has_node("Furniture/Model"),
			"the %s's furniture is one baked instance" % row.name)
		check(piece.get_node_or_null("Winch") != null, "the %s rides its own winch" % row.name)
		check(piece._tip_caps[0].position.z < Bow.CB_PROD_Z,
			"the %s's prod bows away from the shooter" % row.name)
		piece.set_draw(1.0)
		var cocked_frame: float = piece.get_nock_position().z
		var bolt_tip: float = piece.get_arrow_origin().z
		var spans: Array[float] = []
		for limb in piece._limbs:
			spans.append((limb as MeshInstance3D).basis.y.length())
		piece.set_draw(0.0)
		check(piece.get_nock_position().z < cocked_frame - 0.30,
			"the %s's latch travels the rail (%.2f m)" % [row.name, cocked_frame - piece.get_nock_position().z])
		check(absf(bolt_tip - (cocked_frame - Bow.CB_BOLT_LENGTH)) < 0.001,
			"the %s's bolt rides the latch" % row.name)
		for index in spans.size():
			check(absf((piece._limbs[index] as MeshInstance3D).basis.y.length() - spans[index]) < 0.0001,
				"winding the %s must not stretch its prod" % row.name)
		piece.free()
	# The repeater is the armory's fast trigger, and the heavy is the slow one: a
	# repeater whose whole shot cycle is not under a bow's is a bow with a stock.
	var repeater := float(Archer.BOW_DATA[5].draw_seconds) + float(Archer.BOW_DATA[5].release_seconds) \
		+ float(Archer.BOW_DATA[5].recover_seconds)
	var scout := float(Archer.BOW_DATA[0].draw_seconds) + float(Archer.BOW_DATA[0].recover_seconds)
	check(repeater < scout * 0.5,
		"the repeater's shot cycle (%.2f s) is under half the scout bow's" % repeater)
	check(float(Archer.BOW_DATA[4].draw_seconds) > repeater,
		"and the windlass is still the slow piece")


## The crossbow's hold, on a real rig: both hands on the piece, the stock in the
## shoulder, the rail on the crosshair - and none of that changes when the trigger
## goes, because a semi-automatic's hands never leave the gun between shots.
func check_crossbow_hold(holder: Node3D) -> void:
	var rig := Archer.new()
	holder.add_child(rig)
	rig.set_physics_process(false)
	rig.set_locomotion(Vector3.ZERO, true)
	rig.aim_at(Vector3(0.0, 1.62, -26.0))
	rig.set_bow(5)
	for step in 8:
		rig.advance_animation(1.0 / 60.0)
	check(rig.is_crossbow(), "the repeater is a crossbow in the rig's hand")
	check(not rig._quiver.visible, "a crossbow carries no quiver on its back")
	check(rig.active_bow.nocked_arrow.visible, "and it stands latched with a bolt on the rail")
	rig.begin_draw()
	for step in 16:
		rig.advance_animation(1.0 / 60.0)
	check(rig.phase == "HOLDING", "the repeater charges on its short clock")
	var joints := rig.get_joint_positions()
	var piece: Node3D = rig.active_bow
	var shoulder: Vector3 = joints.right_shoulder
	var butt: Vector3 = piece.global_transform * Vector3(0.0, 0.0, Bow.CB_BUTT_Z)
	check(butt.distance_to(shoulder) < 0.17,
		"the butt sits in the shoulder (%.3f m)" % butt.distance_to(shoulder))
	var fore: Vector3 = piece.get_grip_position()
	check(joints.left_wrist.distance_to(fore) < 0.10,
		"the support hand is on the fore-end (%.3f m)" % joints.left_wrist.distance_to(fore))
	var trigger: Vector3 = piece.global_transform * Bow.CB_TRIGGER
	check(joints.right_wrist.distance_to(trigger) < 0.10,
		"the firing hand is on the grip (%.3f m)" % joints.right_wrist.distance_to(trigger))
	var line := (rig._aim_point - fore).normalized()
	check(piece.get_arrow_direction().dot(line) > 0.98,
		"the rail points down the crosshair (%.3f)" % piece.get_arrow_direction().dot(line))
	var before: Vector3 = piece.global_position
	var hand_before: Vector3 = joints.right_wrist
	var muzzle: Vector3 = piece.get_arrow_direction()
	rig.release_string()
	# The kick peaks a fifth of the way into the trigger's own clock; sample it
	# there rather than on the frames the stock is still moving.
	while rig._phase_time < rig.release_seconds() * 0.22:
		rig.advance_animation(1.0 / 480.0)
	var axis: Vector3 = piece.global_basis.z.normalized()
	var kicked: float = (piece.global_position - before).dot(axis)
	var rode: float = (rig.get_joint_positions().right_wrist - hand_before).dot(axis)
	check(kicked > 0.010, "the shot kicks the stock back into the shoulder (%.3f m)" % kicked)
	check(rode > kicked * 0.6, "both hands ride the kick instead of leaving the piece (%.3f m)" % rode)
	check(piece.get_arrow_direction().y > muzzle.y + 0.010,
		"the muzzle comes up through the kick (%.3f)" % (piece.get_arrow_direction().y - muzzle.y))
	check(not piece.nocked_arrow.visible, "and the bolt is gone off the rail")
	var cycle := 0.0
	while rig.phase != "READY" and cycle < 1.5:
		rig.advance_animation(1.0 / 240.0)
		cycle += 1.0 / 240.0
	check(rig.phase == "READY", "the piece is back at the trigger")
	check(cycle < 0.40, "in under half a second (%.2f s)" % cycle)
	check(piece.nocked_arrow.visible, "with the next bolt already fed")
	rig.queue_free()

func run() -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	check_bows(holder)
	check_crossbows(holder)
	check_crossbow_hold(holder)
	var a := Vector3(0.1, 1.2, -0.6)
	var b := Vector3(0.0, 1.5, -0.42)
	var beam := Geo.beam(holder, a, b, 0.02, Geo.material(Color.WHITE))
	check((beam.transform * Vector3(0, -0.5, 0)).is_equal_approx(a), "Diagonal beam must retain its first endpoint")
	check((beam.transform * Vector3(0, 0.5, 0)).is_equal_approx(b), "Diagonal beam must retain its second endpoint")
	var rig := Archer.new()
	holder.add_child(rig)
	rig.set_physics_process(false)
	rig.arrow_released.connect(func(_origin, _direction, _speed, _charge): emitted += 1)
	rig.aim_at(Vector3(0, 1.7, -30))
	check_limbs(rig, "carry")
	rig.set_locomotion(Vector3(0, 0, -5.0), true)
	for step in 12:
		rig.advance_animation(0.05)
		check_limbs(rig, "walking")
	rig.set_locomotion(Vector3.ZERO, true)
	rig.begin_draw()
	for step in 30:
		rig.advance_animation(1.0 / 60.0)
		check_limbs(rig, "raising")
	var progress := rig.draw_amount
	rig.set_bow(2)
	rig.set_armor(2)
	check(is_equal_approx(rig.draw_amount, progress) and rig.phase == "DRAWING", "Mid-draw swap preserves tension and state")
	advance_to(rig, "HOLDING")
	var joints := rig.get_joint_positions()
	var arrow_direction := rig.active_bow.get_arrow_direction()
	check(absf(rig.get_stance_forward().dot(arrow_direction)) < 0.25, "Torso must stand side-on, not square to the target")
	var foot_span: Vector3 = joints.left_foot - joints.right_foot
	check(foot_span.length() > 0.32 and foot_span.length() < 0.60, "Feet must form a stable human-width stance")
	check(absf(foot_span.normalized().dot(arrow_direction)) > 0.85, "Feet must align with the side-on stance")
	check(rig.string_hand.global_position.distance_to(joints.anchor) < 0.005, "Full draw must anchor at the jaw")
	check((joints.right_elbow - joints.right_wrist).dot(arrow_direction) < -0.10, "Draw elbow must sit behind the wrist")
	check(absf(joints.right_elbow.y - joints.right_wrist.y) < 0.22, "Draw elbow must remain near arrow height, not above the skull")
	var upper_direction: Vector3 = (joints.left_elbow - joints.left_shoulder).normalized()
	var lower_direction: Vector3 = (joints.left_wrist - joints.left_elbow).normalized()
	check(upper_direction.dot(lower_direction) > 0.90, "Bow arm must be nearly extended with a soft elbow")
	check_limbs(rig, "full draw")
	rig.set_bow(0)
	check(rig.phase == "HOLDING" and is_equal_approx(rig.draw_amount, 1.0), "Full-draw bow swap preserves hold")
	check(rig.bow_hand.global_position.distance_to(rig.active_bow.get_grip_position()) < 0.0001, "Bow stays in the real grip")
	check(rig.string_hand.global_position.distance_to(rig.active_bow.get_nock_position()) < 0.0001, "Fingers remain on the loaded string")
	var before_hand := rig.string_hand.global_position
	var before_bow := rig.bow_hand.global_position
	rig.release_string()
	rig.release_string()
	check(emitted == 1, "Repeated release emits exactly one projectile")
	advance_to(rig, "RECOVER")
	check((rig.string_hand.global_position - before_hand).dot(arrow_direction) < -0.09, "Release hand follows BACKWARD, never with the snapping string")
	check(rig.bow_hand.global_position.distance_to(before_bow) < 0.015, "Bow arm remains extended through follow-through")
	check(rig.string_hand.global_position.distance_to(rig.active_bow.get_nock_position()) > 0.50, "Released hand separates from the returning string")
	check_limbs(rig, "follow-through")
	advance_to(rig, "READY")
	rig.begin_draw()
	rig.advance_animation(0.5)
	rig.cancel_draw()
	rig.release_string()
	check(emitted == 1 and rig.phase == "READY", "Canceled draw never fires")
	# Uneven ground must alter the planted soles, not stretch either leg.
	rig.set_ground_sampler(func(point: Vector3) -> float: return point.x * 0.16 + point.z * 0.10)
	rig.begin_draw()
	advance_to(rig, "HOLDING")
	joints = rig.get_joint_positions()
	for side in ["left", "right"]:
		var foot: Vector3 = joints[side + "_foot"]
		check(absf(foot.y - (foot.x * 0.16 + foot.z * 0.10)) < 0.015, "Planted sole follows actual slope")
	check_limbs(rig, "slope")
	holder.queue_free()
	await process_frame
	print("RIG_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)
