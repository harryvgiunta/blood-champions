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

## Inspect the transform rows uploaded to the render batch, not the solver's
## control points. Headless mesh storage retains this bulk buffer as well.
func check_limb_chain(bow: Bow, segments: int) -> PackedFloat32Array:
	var batch := bow.get_node("Limbs") as MultiMeshInstance3D
	var lengths := PackedFloat32Array()
	var mesh := batch.multimesh
	var rows := mesh.buffer
	check(mesh.instance_count == segments * 2 and rows.size() == segments * 24,
		"both full limbs are in the rendered batch")
	if rows.size() != segments * 24:
		return lengths
	# A laminated section has a small lip either side of its unit span.
	# Measure the real imported cross section, not a primitive's radius.
	var section := mesh.mesh.get_aabb()
	check(section.position.y <= -0.5 and section.end.y >= 0.5 and section.size.y < 1.1,
		"the rendered stave covers the span between both joints")
	var section_radius := section.size.x*0.5
	for side in 2:
		var previous := Vector3(0, 0.004, Bow.CB_PROD_Z) if bow.style == "crossbow" else Vector3.ZERO
		var previous_radius := INF
		for joint in segments:
			var i := (side * segments + joint) * 12
			var centre := Vector3(rows[i+3], rows[i+7], rows[i+11])
			var axis := Vector3(rows[i+1], rows[i+5], rows[i+9])
			var radius := Vector3(rows[i], rows[i+4], rows[i+8]).length() * section_radius
			check(axis.length() > 0.01 and radius > 0.0 and radius < previous_radius,
				"the drawn section has length and tapers towards the tip")
			check((centre - axis * 0.5).distance_to(previous) < 0.0001,
				"the drawn section meets the previous joint")
			previous = centre + axis * 0.5
			previous_radius = radius
			lengths.append(axis.length())
		var cord := bow._strings[side].transform
		check(previous.distance_to(bow._tip_caps[side].position) < 0.0001
			and previous.distance_to(cord.origin - cord.basis.y * 0.5) < 0.0001,
			"wood, cap and cord meet at the tip")
		check((cord.origin + cord.basis.y * 0.5).distance_to(bow.nock.position) < 0.0001,
			"the cord ends at the nock")
	return lengths

func check_bows(holder: Node3D) -> void:
	for kind in 3:
		var bow := Bow.new()
		bow.bow_kind = kind
		bow.bow_length = Archer.BOW_DATA[kind].length
		holder.add_child(bow)
		var cord_length: float = bow._strings[0].basis.y.length()
		var wood_lengths := check_limb_chain(bow, Bow.SEGMENTS)
		for draw in [0.2, 0.65, 1.0]:
			bow.set_draw(draw)
			for cord in bow._strings:
				check(absf(cord.basis.y.length() - cord_length) < 0.0001, "Drawing must not stretch the bowstring")
			var lengths := check_limb_chain(bow, Bow.SEGMENTS)
			for index in mini(wood_lengths.size(), lengths.size()):
				check(absf(lengths[index] - wood_lengths[index]) < 0.0001, "Bending must not stretch wood segments")
		bow.free()

## A crossbow is a gun, not a drawn bow: a prod of fixed-length segments, a
## string latched on a rail, a bolt riding that latch, a winch, and furniture
## baked into one instance. Each of those is what separates it from a bow wearing
## a stock, so each of those is what this checks - and a piece that started
## stretching its prod or losing its bolt to the wrong frame fails here.
func check_crossbows(holder: Node3D) -> void:
	for kind in [3, 4]:
		var row: Dictionary = Archer.BOW_DATA[kind]
		var piece := Bow.new()
		piece.bow_kind = kind
		piece.bow_length = float(row.length)
		piece.style = str(row.get("style", "bow"))
		holder.add_child(piece)
		check(piece.style == "crossbow", "the %s builds a crossbow" % row.name)
		check(piece.has_node("Furniture/Model"),
			"the %s's furniture is one baked instance" % row.name)
		check(piece.get_node_or_null("Winch") != null, "the %s rides its own winch" % row.name)
		var winch_at := Vector3(0.046, 0.006, 0.090) if kind == 4 else Vector3(0.0, -0.010, 0.245)
		check(piece._mechanism.position.is_equal_approx(winch_at),
			"the compacted %s keeps its own side crank or twin windlass" % row.name)
		check(piece._tip_caps[0].position.z < Bow.CB_PROD_Z,
			"the %s's prod bows away from the shooter" % row.name)
		piece.set_draw(1.0)
		var cocked_frame: float = piece.get_nock_position().z
		var bolt_tip: float = piece.get_arrow_origin().z
		var spans := check_limb_chain(piece, Bow.CB_SEGMENTS)
		piece.set_draw(0.0)
		check(piece.get_nock_position().z < cocked_frame - 0.30,
			"the %s's latch travels the rail (%.2f m)" % [row.name, cocked_frame - piece.get_nock_position().z])
		check(absf(bolt_tip - (cocked_frame - Bow.CB_BOLT_LENGTH)) < 0.001,
			"the %s's bolt rides the latch" % row.name)
		var fired_spans := check_limb_chain(piece, Bow.CB_SEGMENTS)
		for index in mini(spans.size(), fired_spans.size()):
			check(absf(fired_spans[index] - spans[index]) < 0.0001,
				"winding the %s must not stretch its prod" % row.name)
		piece.free()


## The crossbow's hold, on a real rig: both hands on the piece, the stock in the
## shoulder, the rail on the crosshair - and none of that changes when the trigger
## goes, because a semi-automatic's hands never leave the gun between shots.
func check_crossbow_hold(holder: Node3D) -> void:
	var rig := Archer.new()
	holder.add_child(rig)
	rig.set_physics_process(false)
	rig.set_locomotion(Vector3.ZERO, true)
	rig.aim_at(Vector3(0.0, 1.62, -26.0))
	rig.set_bow(4)
	for step in 8:
		rig.advance_animation(1.0 / 60.0)
	check(rig.is_crossbow(), "the repeater is a crossbow in the rig's hand")
	check(not rig._quiver.visible, "a crossbow carries no quiver on its back")
	check(rig.active_bow.nocked_arrow.visible, "and it stands latched with a bolt on the rail")
	rig.begin_draw()
	for step in 16:
		rig.advance_animation(1.0 / 60.0)
	check(rig.phase == "HOLDING" and is_zero_approx(rig.charge_seconds()), "the repeater needs no draw time")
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
	check(cycle < 0.50, "in under half a second (%.2f s)" % cycle)
	check(piece.nocked_arrow.visible, "with the next bolt already fed")
	rig.queue_free()

## Measure the equipped meshes against the imported knuckles, not a weapon-name
## pose table. The catalog's longbow is its war bow, not a separate rig variant.
func check_ranged_hands(holder: Node3D) -> void:
	var actor := preload("res://scripts/warband/warband_body.gd").new()
	holder.add_child(actor)
	var rig: Archer = actor.rig
	var replica := Archer.new()
	holder.add_child(replica)
	var eye := preload("res://scripts/warband/possession_camera.gd").new()
	holder.add_child(eye)
	eye.pitch = 0.0
	eye.follow(actor,true)
	var ids := ["bow_short","bow_recurve","bow_long","xbow_heavy","xbow_auto"]
	for view in 2:
		if view == 1:
			eye.swap()
		eye.update(1.0)
		var ray := eye.aim_ray()
		var aim: Vector3 = ray.origin+ray.direction*14.0
		check(signf(actor.to_local(ray.origin).x) == eye.side,"The equipped-hand bench is over the selected shoulder")
		for id: String in ids:
			var row: Dictionary = preload("res://scripts/player_state.gd").ITEMS[id]
			rig.set_bow(row.index)
			replica.set_bow(row.index)
			for posture in 3:
				var travel := Vector3(2.5,0.0,-3.0) if posture == 1 else Vector3.ZERO
				for subject: Archer in [rig,replica]:
					subject.set_locomotion(travel,true,aim-subject.global_position)
					subject.set_cover(false,Vector3.FORWARD,1.0 if posture == 2 else 0.0,false,Vector3.ZERO)
					subject.aim_at(aim)
					subject.advance_animation(0.25)
				var label := "%s shoulder %d posture %d" % [id,eye.side,posture]
				var carry := rig.bow_hand.global_position
				rig.begin_draw()
				if rig.is_crossbow():
					check(rig.phase == "HOLDING" and rig.draw_amount == 1.0,label+" loaded on the press")
				else:
					check(carry.distance_to(rig.bow_hand.global_position) < 0.025,label+" no support-hand pop at press")
					advance_ranged_smooth(rig,minf(rig.charge_seconds()*0.75,0.50),label+" raise")
				check_ranged_contact(rig,label+" drawing")
				rig.advance_animation(rig.charge_seconds())
				check(rig.phase == "HOLDING",label+" reaches held use")
				check_ranged_contact(rig,label+" hold")
				replica.apply_animation_state(rig.pack_animation_state(rig.get_animation_state()))
				replica.advance_animation(0.18)
				check_ranged_contact(replica,label+" wire hold")
				var hand := rig.string_hand.global_position
				var rail := rig.active_bow.get_arrow_direction()
				rig.release_string()
				rig.advance_animation(rig.release_seconds()*0.24)
				if rig.is_crossbow():
					check_ranged_contact(rig,label+" kick")
				rig.advance_animation(rig.release_seconds()*0.76+0.0001)
				if not rig.is_crossbow():
					check((hand-rig.string_hand.global_position).dot(rail) > 0.055,label+" fingers leave the snapping cord")
				advance_ranged_smooth(rig,rig.recover_beat(0.69),label+" retrieval")
				check_ranged_contact(rig,label+" reload")
				rig.advance_animation(rig.recover_seconds())
				check(rig.phase == "READY",label+" completes the existing cycle")
	eye.free()
	replica.free()
	actor.free()


## Catch a wrist flipping its roll or a support elbow switching sides between
## good-looking endpoints. Sample the same authored arc density at every rate.
func advance_ranged_smooth(rig: Archer, seconds: float, label: String) -> void:
	var remaining := seconds
	var peak_turn := 0.0
	var peak_elbow := 0.0
	var peak_time := 0.0
	var peak_side := ""
	var rate: float = float(Archer.BOW_DATA[rig.bow_index].get("attack_rate", 1.0)) * rig.extra_attack_rate
	while remaining > 0.000001:
		var step := minf(remaining,1.0/(60.0*rate))
		var left := rig.bow_hand.global_basis.get_rotation_quaternion()
		var right := rig.string_hand.global_basis.get_rotation_quaternion()
		var elbow := rig._bone_world(rig._arms[0][1]).origin
		rig.advance_animation(step)
		var l_turn := left.angle_to(rig.bow_hand.global_basis.get_rotation_quaternion())
		var r_turn := right.angle_to(rig.string_hand.global_basis.get_rotation_quaternion())
		if maxf(l_turn,r_turn) > peak_turn:
			peak_time = rig._phase_time
			peak_side = "support" if l_turn > r_turn else "drawing"
			peak_turn = maxf(l_turn,r_turn)
		peak_elbow = maxf(peak_elbow,elbow.distance_to(rig._bone_world(rig._arms[0][1]).origin))
		remaining -= step
	check(peak_turn < deg_to_rad(80.0),label+" %s wrist rolls continuously (max %.1f degrees/sample at %.3f s)" % [peak_side,rad_to_deg(peak_turn),peak_time])
	check(peak_elbow < 0.13,label+" support elbow stays on its bend plane (max %.3f m/sample)" % peak_elbow)


func check_ranged_contact(rig: Archer, label: String) -> void:
	var piece := rig.active_bow
	var left := rig._bone_world(rig._arms[0][2])
	var right := rig._bone_world(rig._arms[1][2])
	check((left*rig._palm_left).distance_to(piece.get_grip_position()) < 0.002,label+" support palm contacts the grip")
	var right_at := piece.to_global(Bow.CB_TRIGGER) if rig.is_crossbow() else piece.get_nock_position()
	check((right*rig._palm_right).distance_to(right_at) < 0.012,label+" firing palm contacts the grip or nock")
	var support_pad := rig._bone_world(rig.skeleton.find_bone("index_04_leaf_l")).origin
	check(support_pad.distance_to(piece.get_support_finger_position()) < 0.029,label+" support fingers wrap the fitted grip")
	var pad := rig._bone_world(rig.skeleton.find_bone("index_04_leaf_r")).origin
	if rig.is_crossbow():
		check(pad.distance_to(piece.to_global(Bow.CB_TRIGGER_FACE)) < 0.022,label+" index pad reaches metal trigger")
		var elbow := rig._bone_world(rig._arms[0][1]).origin
		check(piece.to_local(elbow).y < piece.grip.position.y-0.025,label+" elbow bears the fore-end from below")
		if rig.phase == "HOLDING":
			var shoulder := rig._bone_world(rig._arms[1][0]).origin
			check(shoulder.distance_to(piece.to_global(Bow.CB_BUTT)) < 0.13,label+" plate meets the shoulder pocket")
	else:
		var cord := piece._strings[1].global_transform
		var nearest := Geometry3D.get_closest_point_to_segment(pad,cord*Vector3(0,-0.5,0),cord*Vector3(0,0.5,0))
		check(nearest.distance_to(pad) < 0.023,label+" index pad hooks the real upper string")
	for side in 2:
		var lower := rig._bone_world(rig._arms[side][1])
		var wrist := left if side == 0 else right
		var knuckle := rig._bone_world(rig.skeleton.find_bone("middle_01_"+("l" if side == 0 else "r"))).origin
		var ulna := lower.origin.direction_to(wrist.origin)
		check(ulna.dot(wrist.origin.direction_to(knuckle)) > 0.80,label+" wrist continues the forearm")
		var twist := absf(lower.basis.z.slide(ulna).angle_to(wrist.basis.z.slide(ulna)))
		check(twist < deg_to_rad(68.0),label+" wrist does not take a half-turn at the joint")


## Sample a partial shot, its hand-carried arrow and an immediate second
## press. A remote can receive the new draw without ever seeing READY.
func check_quiver_link(holder: Node3D) -> void:
	var rig := Archer.new()
	var guest := Archer.new()
	for r in [rig,guest]:
		holder.add_child(r)
		r.set_physics_process(false)
		r.set_locomotion(Vector3.ZERO,true)
		r.set_body_height(0.91)
		r.aim_at(Vector3(0,1.47,-20))
	for kind in 3:
		rig.set_bow(kind)
		guest.set_bow(kind)
		rig.begin_draw()
		rig.advance_animation(rig.charge_seconds()*0.74)
		rig.release_string()
		rig.advance_animation(rig.release_seconds())
		var bow := rig.active_bow
		var shaft := rig._quiver.get_node("QuiverArrow") as Node3D
		var tip := shaft.get_node("ArrowTip") as Node3D
		var scale_m := rig.body_scale()
		var dt := rig.recover_seconds()/100.0
		var lift := 0.0
		for i in 100:
			if i in [38,52,62,70]:
				var hand := rig.string_hand.global_position
				var nearest := Geometry3D.get_closest_point_to_segment(hand,shaft.global_position,tip.global_position)
				check(shaft.is_visible_in_tree() and not bow.nocked_arrow.visible and hand.distance_to(nearest) < 0.02*scale_m,
					"retrieved arrow stays in the posed fingers, not on the bow")
				check(absf(shaft.global_position.distance_to(tip.global_position)/scale_m-Bow.ARROW_LENGTH) < 0.002,
					"full-length arrow never stretches during pickup")
				if i == 38: lift = rig._quiver.to_local(shaft.global_position).y
				if i == 52: check(rig._quiver.to_local(shaft.global_position).y-lift > 0.55,"shaft emerges from the case")
				if i == 70: check(shaft.global_position.distance_to(bow.get_nock_position()) < 0.035,"nock arrives before the prop changes")
				guest.apply_animation_state(rig.pack_animation_state(rig.get_animation_state()))
				var copy := guest._quiver.get_node("QuiverArrow") as Node3D
				check(copy.is_visible_in_tree() and copy.global_position.distance_to(shaft.global_position) < 0.025,
					"guest can join the quiver pass without a local press")
			rig.advance_animation(dt)
		check(rig.phase == "READY" and not shaft.visible and bow.nocked_arrow.visible,"exactly one shaft after nocking")
		rig.advance_animation(0.05)
		var before := bow.get_grip_position()
		rig.begin_draw()
		guest.apply_animation_state(rig.pack_animation_state(rig.get_animation_state()))
		check(before.distance_to(bow.get_grip_position()) < 0.01 and before.distance_to(guest.active_bow.get_grip_position()) < 0.02,
			"consecutive draw preserves the high grip across READY on both peers")
		rig.advance_animation(rig.charge_seconds())
		rig.release_string()
		rig.advance_animation(rig.release_seconds()+rig.recover_seconds())
		rig.advance_animation(0.50)
		check(rig.bow_hand.global_position.y < rig.get_joint_positions().left_shoulder.y-0.18,
			"the arm lowers after shooting stops")
	rig.free()
	guest.free()

func run() -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	check_bows(holder)
	check_crossbows(holder)
	check_crossbow_hold(holder)
	check_quiver_link(holder)
	check_ranged_hands(holder)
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
