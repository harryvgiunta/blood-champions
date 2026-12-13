extends SceneTree

const Archer = preload("res://scripts/archer.gd")
const Kit = preload("res://scripts/player_state.gd")
var support_skin := preload("res://tests/melee_skin_samples.gd").new()
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("run")

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)

func check_limbs(rig: Node3D, joints: Dictionary) -> void:
	for side in ["left","right"]:
		var suffix := "l" if side == "left" else "r"
		for segment in [["shoulder","elbow","lowerarm"],["elbow","wrist","hand"],["hip","knee","calf"],["knee","ankle","foot"]]:
			var bone: int = rig.skeleton.find_bone(segment[2]+"_"+suffix)
			var rest_length: float = rig.skeleton.get_bone_rest(bone).origin.length()
			check(absf(joints[side+"_"+segment[0]].distance_to(joints[side+"_"+segment[1]])-rest_length)<0.002,"Animation preserves the imported bone lengths and connected joints")

## Chest centre between the shoulder joints, used for the torso lean measure.
func _test_chest(joints: Dictionary, _rig: Node3D) -> Vector3:
	return (joints.left_shoulder+joints.right_shoulder)*0.5

func check_two_hand_grip(rig: Node3D) -> void:
	# BowHand is the string weapon's grip marker, not a blade's support
	# palm. Measure skinned pads against the actual hilt material instead.
	var touch := support_skin.sample(rig, rig.active_sword, "l")
	check(touch.x < 0.035 and touch.y < 0.0 and touch.z >= 0.068 and touch.z <= 0.31,
		"Opposed support pads wrap the real greatsword hilt (gap %.3f, depth %.3f)" % [touch.x, touch.z])

func check_overhead(rig: Node3D, size: int) -> void:
	rig.set_weapon("sword")
	rig.set_sword(size)
	rig.set_locomotion(Vector3.ZERO,true)
	rig.advance_animation(0.3)
	check(rig.begin_melee(),"Selected sword starts its authored overhead attack")
	var previous: Dictionary = rig.get_joint_positions()
	var highest_hand := -INF
	var lowest_tip_after_load := INF
	var highest_tip := -INF
	var lowest_pelvis := INF
	var highest_pelvis := -INF
	var loaded := false
	var duration: float = Archer.SWORD_DATA[size].seconds
	for frame in int(round(duration*120.0)):
		rig.advance_animation(1.0/120.0)
		var joints: Dictionary = rig.get_joint_positions()
		check_limbs(rig,joints)
		for side in ["left","right"]:
			check(joints[side+"_elbow"].distance_to(previous[side+"_elbow"])<0.18,"Authored elbows move continuously without an IK pole flip")
		var palm_y: float = rig.string_hand.global_position.y
		highest_hand = maxf(highest_hand,palm_y-joints.anchor.y)
		loaded = loaded or palm_y>joints.anchor.y+0.06
		highest_tip = maxf(highest_tip,rig.get_blade_tip().y)
		if loaded:
			lowest_tip_after_load = minf(lowest_tip_after_load,rig.get_blade_tip().y)
		var pelvis: float = (joints.left_hip.y+joints.right_hip.y)*0.5
		lowest_pelvis = minf(lowest_pelvis,pelvis)
		highest_pelvis = maxf(highest_pelvis,pelvis)
		if size == 2:
			check_two_hand_grip(rig)
		previous = joints
	check(highest_hand>0.06,"Sword loads overhead above the head before chopping")
	check(highest_tip-lowest_tip_after_load>0.8,"The loaded blade travels down through a substantial chopping arc")
	check(highest_pelvis-lowest_pelvis>0.015,"Heavy attack transfers body weight instead of moving only the hands")
	check(rig.phase=="READY","The complete authored windup, strike and recovery return to ready")

func sole_mark(rig: Node3D, side: int, tread: bool) -> Vector3:
	var mirror := 1.0 if side == 0 else -1.0
	if tread:
		return rig._bone_world(rig._leg_bones[side*5+3]) * Vector3(-0.062*mirror, 0.048, -0.018)
	return rig._bone_world(rig._legs[side][2]) * Vector3(-0.026*mirror, 0.029, 0.086)

func check_diagonal(rig: Node3D, size: int, variant: String, hand: String = "right", dagger: bool = false) -> float:
	rig.set_weapon("sword")
	rig.set_sword(size)
	if hand == "left":
		var blade: String = ["sword_short", "sword_arming"][size]
		rig.apply_loadout(Kit.build_enemy_loadout(blade,"dagger_iron" if dagger else blade,{}))
	elif dagger:
		rig.set_weapon("dagger")
	rig.set_locomotion(Vector3.ZERO,true)
	rig.advance_animation(0.4)
	check(rig.begin_melee(hand,variant),"The %s %s diagonal cut starts" % [hand,variant])
	# The rear heel rolls. Its travel is not slippage: the front sole and
	# rear tread must hold their own starting marks while it rises.
	var rear := 1 if (Vector3(rig.get_joint_positions().right_ankle) - Vector3(rig.get_joint_positions().left_ankle)).dot(rig.global_basis.z) > 0.0 else 0
	var front_heel := sole_mark(rig, 1-rear, false)
	var rear_ball := sole_mark(rig, rear, true)
	var heel_start := sole_mark(rig, rear, false).y
	var heel_lift := 0.0
	var plant_slip := 0.0
	var lean_low := INF
	var lean_high := -INF
	var carry_forward: Vector3 = -rig.global_basis.z
	carry_forward.y = 0.0
	carry_forward = carry_forward.normalized()
	var carry_shoulder: Vector3 = rig.get_joint_positions()[hand+"_shoulder"]
	var carry_tip: float = (rig.get_blade_tip(hand)-carry_shoulder).dot(carry_forward)
	var windup_tip := -INF
	var window: Vector2 = rig._melee_window(hand)
	var duration: float = rig.melee_seconds(hand)
	var arm_side := "right" if hand == "right" else "left"
	var previous: Dictionary = rig.get_joint_positions()
	var entry := Vector3.ZERO
	var exit := Vector3.ZERO
	var previous_azimuth := 0.0
	var swept := 0.0
	var lowest := INF
	var highest := -INF
	var pelvis_low := INF
	var pelvis_high := -INF
	var loaded_hips := Vector3.ZERO
	var driven_hips := Vector3.ZERO
	var bent_knees := false
	var finish_stance := 0.0
	var in_window := false
	var load_tip_forward := INF
	var load_wrist_up := -INF
	var load_wrist_forward := INF
	var entry_forward := 0.0
	var exit_forward := 0.0
	var chain: Array[Dictionary] = []
	var head_gaze := INF
	var wrist_fold := 0.0
	var knuckle: int = rig.skeleton.find_bone("middle_01_l" if hand == "left" else "middle_01_r")
	for frame in int(ceil(duration*120.0))+1:
		rig.advance_animation(1.0/120.0)
		var joints: Dictionary = rig.get_joint_positions()
		check_limbs(rig,joints)
		for side in ["left","right"]:
			check(joints[side+"_elbow"].distance_to(previous[side+"_elbow"])<0.25,
				"Diagonal %s %d elbows remain continuous through recovery" % [variant,size])
		previous = joints
		if not rig.has_melee(hand):
			break
		var time: float = rig._left_melee_time if hand == "left" else rig._right_melee_time
		var tip: Vector3 = rig.get_blade_tip(hand)
		var blade: Vector3 = tip-rig.get_blade_base(hand)
		var azimuth := atan2(blade.x,-blade.z)
		var pelvis: float = (joints.left_hip.y+joints.right_hip.y)*0.5
		pelvis_low = minf(pelvis_low,pelvis)
		pelvis_high = maxf(pelvis_high,pelvis)
		var hips: Vector3 = (joints.left_hip+joints.right_hip)*0.5
		var swing_forward: Vector3 = -rig.global_basis.z
		swing_forward.y = 0.0
		swing_forward = swing_forward.normalized()
		if time < window.x:
			# The last windup frame is the cocked pose: wrist above the
			# shoulder, hand held back, blade loaded behind the shoulder plane.
			var load_shoulder: Vector3 = joints[arm_side+"_shoulder"]
			var load_wrist: Vector3 = joints[arm_side+"_wrist"]
			load_tip_forward = (rig.get_blade_tip(hand)-rig.global_position).dot(swing_forward)
			windup_tip = maxf(windup_tip,(rig.get_blade_tip(hand)-load_shoulder).dot(swing_forward))
			load_wrist_up = load_wrist.y-load_shoulder.y
			load_wrist_forward = (load_wrist-load_shoulder).dot(swing_forward)
		if time >= window.x and time <= window.y:
			# A perfectly connected elbow and a tip following the correct arc
			# can still leave the fingers pointing back up the forearm.
			var wrist: Vector3 = joints[arm_side+"_wrist"]
			var forearm: Vector3 = wrist-joints[arm_side+"_elbow"]
			var palm: Vector3 = rig._bone_world(knuckle).origin-wrist
			wrist_fold = maxf(wrist_fold,forearm.angle_to(palm))
			lowest = minf(lowest,tip.y-rig.global_position.y)
			highest = maxf(highest,tip.y-rig.global_position.y)
			var left_bend: float = (joints.left_hip-joints.left_knee).angle_to(joints.left_ankle-joints.left_knee)
			var right_bend: float = (joints.right_hip-joints.right_knee).angle_to(joints.right_ankle-joints.right_knee)
			bent_knees = bent_knees or (left_bend+right_bend)*0.5 < deg_to_rad(125.0)
			driven_hips = hips
			finish_stance = absf((joints.left_foot-joints.right_foot).dot(-rig.global_basis.z))
			if size == 2 and hand == "right" and not dagger:
				check_two_hand_grip(rig)
			plant_slip = maxf(plant_slip, maxf(sole_mark(rig, 1-rear, false).distance_to(front_heel), sole_mark(rig, rear, true).distance_to(rear_ball)))
			heel_lift = maxf(heel_lift, sole_mark(rig, rear, false).y - heel_start)
			var torso_lean := atan2((_test_chest(joints,rig)-hips).dot(swing_forward),(_test_chest(joints,rig)-hips).y)
			lean_low = minf(lean_low,torso_lean)
			lean_high = maxf(lean_high,torso_lean)
			if not in_window:
				in_window = true
				entry = tip
				entry_forward = (tip-rig.global_position).dot(swing_forward)
				loaded_hips = hips
			else:
				swept += wrapf(azimuth-previous_azimuth,-PI,PI)
			exit = tip
			exit_forward = (tip-rig.global_position).dot(swing_forward)
			previous_azimuth = azimuth
			# Kinetic chain telemetry: hip line, hilt direction and blade
			# azimuth in the swing frame, plus the head's own gaze.
			var swing_right: Vector3 = swing_forward.cross(Vector3.UP)
			var hip_dir: Vector3 = joints.right_hip-joints.left_hip
			hip_dir.y = 0.0
			var hand_dir: Vector3 = joints[arm_side+"_wrist"]-rig.global_position
			hand_dir.y = 0.0
			var hip_turn := atan2(hip_dir.dot(swing_forward),hip_dir.dot(swing_right))
			var chest_dir: Vector3 = joints.right_shoulder-joints.left_shoulder
			chest_dir.y = 0.0
			var head_forward: Vector3 = rig._bone_world(rig._bones.Head).basis.z
			head_gaze = minf(head_gaze,head_forward.dot(swing_forward))
			chain.append({
				"pelvis":hip_turn,
				"chest":atan2(chest_dir.dot(swing_forward),chest_dir.dot(swing_right)),
				"hand":atan2(hand_dir.dot(swing_right),hand_dir.dot(swing_forward)),
				"tip":azimuth,
				"hilt":(joints[arm_side+"_wrist"]-rig.global_position).dot(swing_right),
			})
	if size < 2 or dagger or hand == "left":
		check(wrist_fold < deg_to_rad(110.0),"The striking palm does not fold back over a one-hand cut (%.0f deg, %s %s)" % [rad_to_deg(wrist_fold),hand,variant])
	check(load_wrist_up>0.18,"The diagonal cocks the wrist above the shoulder before cutting (up %.3f, size %d %s %s)" % [load_wrist_up,size,hand,variant])
	check(load_tip_forward<0.05,"The diagonal backswing loads the blade behind the body plane (tip %.3f, wrist up %.3f, size %d %s %s)" % [load_tip_forward,load_wrist_up,size,hand,variant])
	var two_hand_load := size == 2 and hand == "right" and not dagger
	check(load_wrist_forward<(0.40 if two_hand_load else 0.18),"The diagonal draws the hand back instead of extending it forward (f %.3f, size %d %s %s)" % [load_wrist_forward,size,hand,variant])
	# The wind-up leaves the weapon where the carry holds it: it lifts and pulls
	# back into the cock. A tip that leads forward first reads as presenting the
	# sword before the swing.
	check(windup_tip-carry_tip<0.15,"The wind-up lifts the weapon out of its carry instead of pushing it forward past the shoulder (%.3f m, size %d %s %s)" % [windup_tip-carry_tip,size,hand,variant])
	check(exit_forward-entry_forward>0.30,"The backswing releases forward through the active cut")
	check(absf(swept)>deg_to_rad(105.0),"Diagonal blade traverses a broad frontal arc")
	check(swept < 0.0 if variant == "diagonal_right" else swept > 0.0,"Opposite diagonal variants mirror the cut direction")
	check(entry.y-exit.y > 0.35,"The active stroke descends instead of sweeping a level plane")
	check(entry.distance_to(exit) > (0.7 if dagger else 1.2+0.5*size),"The blade follows a size-scaled cross-front path")
	check(lowest > 0.25 and highest < 2.7,"The diagonal stays above the actor-relative floor and below an implausible high load")
	# The kinetic chain: hips, then chest, then hand, then the blade tip. At the
	# frame where the hand is halfway across the body the hips must already be
	# through their unwind, and the tip must still be catching up.
	var tip_span := wrapf(float(chain[-1].tip)-float(chain[0].tip),-PI,PI)
	var hand_span := wrapf(float(chain[-1].hand)-float(chain[0].hand),-PI,PI)
	var half_tip := INF
	for sample in chain:
		var hand_fraction: float = clampf(wrapf(float(sample.hand)-float(chain[0].hand),-PI,PI)/hand_span,0.0,1.0)
		if hand_fraction < 0.5:
			continue
		half_tip = clampf(wrapf(float(sample.tip)-float(chain[0].tip),-PI,PI)/tip_span,0.0,1.0)
		break
	check(half_tip <= 0.5,"The blade tip lags the hilt so it arrives at the end of the arc (tip %.2f, size %d %s %s)" % [half_tip,size,hand,variant])
	# The body drives the cut: the hips and chest carry a real share of the
	# turn instead of the arm orbiting a dead torso.
	var hip_turn := 0.0
	var chest_turn := 0.0
	for index in range(1,chain.size()):
		hip_turn += wrapf(float(chain[index].pelvis)-float(chain[index-1].pelvis),-PI,PI)
		chest_turn += wrapf(float(chain[index].chest)-float(chain[index-1].chest),-PI,PI)
	check(absf(hip_turn)>deg_to_rad(20.0),"The pelvis turns through the strike instead of holding still (%.0f deg, size %d %s %s)" % [rad_to_deg(absf(hip_turn)),size,hand,variant])
	check(absf(chest_turn)>deg_to_rad(35.0),"The chest unwinds past the target with the cut (%.0f deg, size %d %s %s)" % [rad_to_deg(absf(chest_turn)),size,hand,variant])
	check(signf(chest_turn)==signf(hip_turn),"The chest follows the hips in the same direction (%.0f/%.0f deg, size %d %s %s)" % [rad_to_deg(chest_turn),rad_to_deg(hip_turn),size,hand,variant])
	var hilt_travel := absf(float(chain[-1].hilt)-float(chain[0].hilt))
	check(hilt_travel>0.20,"The hilt travels across the body instead of orbiting one hip (%.2f m, size %d %s %s)" % [hilt_travel,size,hand,variant])
	check(head_gaze>0.62,"The head keeps the target in view instead of dropping through the strike (gaze %.2f, size %d %s %s)" % [head_gaze,size,hand,variant])
	check(pelvis_high-pelvis_low>0.10,"Diagonal body motion lowers and raises the hips, rather than making an idle-sized bob")
	check(bent_knees,"The active stroke is driven through flexed knees, not locked upright legs")
	check(plant_slip < 0.035, "The lead sole and rear tread keep their marks during the paid cut (%.3f m, size %d %s %s)" % [plant_slip,size,hand,variant])
	check(heel_lift > 0.045, "The rear heel lifts through the drive (%.3f m, size %d %s %s)" % [heel_lift,size,hand,variant])
	check(lean_low>-0.06,"The strike never leans the torso backwards (low %.0f deg, size %d %s %s)" % [rad_to_deg(lean_low),size,hand,variant])
	check(lean_high>deg_to_rad(4.0),"The strike drives the chest forward over the stance (high %.0f deg, size %d %s %s)" % [rad_to_deg(lean_high),size,hand,variant])
	check((driven_hips-loaded_hips).dot(-rig.global_basis.z)>0.02,"The hips shift weight forward from the loaded leg through the cut")
	check(finish_stance>0.25,"The stance stays staggered through the cut instead of squaring up")
	check(rig.phase == "READY","The diagonal cut and both hands recover to ready")
	return entry.distance_to(exit)

func check_scaled_diagonal(rig: Node3D, height: float) -> void:
	rig.set_locomotion(Vector3.ZERO,true)
	rig.aim_at(rig.global_position+Vector3(0,1.2,-10))
	rig.apply_loadout(Kit.build_loadout("sword_short", "", {}))
	rig.set_body_height(height)
	rig.advance_animation(0.5)
	var length_world := float(Archer.SWORD_DATA[0].length)*height
	check(rig.begin_melee("right","diagonal_right"),"The %.2fx ranger starts a shortsword cut" % height)
	# Include partial takeover, the fully solved strike, release, and the first ready pose.
	for frame in int(ceil(rig.melee_seconds("right")*120.0))+2:
		rig.advance_animation(1.0/120.0)
		var wrist: Transform3D = rig._bone_world(rig._arms[1][2])
		var span: float = rig.get_blade_base("right").distance_to(rig.get_blade_tip("right"))
		check(wrist.basis.get_scale().distance_to(Vector3.ONE*height)<0.002,
			"The %.2fx wrist keeps its world scale at frame %d" % [height,frame])
		check(absf(span-length_world)<0.002 and rig.active_sword.visible,
			"The socketed shortsword spans %.3f m, not %.3f m, at frame %d" % [length_world,span,frame])

## Read actual sockets and soles, not timeline keys. A relabelled overhead,
## an arm-only action or a replica silently falling back to MELEE must fail.
func check_technique(rig: Archer, replica: Archer, size: int, height: float) -> void:
	var hew := size == 2
	var variant := "hewing_cut" if hew else "rising_return"
	for body in [rig,replica]:
		body.apply_loadout(Kit.build_loadout("sword_great" if hew else "sword_makeshift", "", {}))
		body.set_body_height(height)
		body.set_locomotion(Vector3.ZERO,true)
		body.aim_at(Vector3(0,1.2,-10))
		body.advance_animation(0.5)
	check(rig.begin_melee("right",variant),"The equipped grip accepts %s" % variant)
	var stance := rig.get_joint_positions()
	var duration := rig.melee_seconds("right")
	var load_tip := Vector3.ZERO
	var exit_tip := Vector3.ZERO
	var max_slip := 0.0
	var max_reach := 0.0
	for frame in range(1,101):
		rig.advance_animation(duration/100.0)
		replica.advance_animation(duration/100.0)
		if frame == 1 or frame % 5 == 0:
			replica.apply_animation_state(rig.pack_animation_state(rig.get_animation_state()))
		var joints := rig.get_joint_positions()
		for side in ["left","right"]:
			var sole: Vector3 = joints[side+"_foot"]
			max_slip = maxf(max_slip,sole.distance_to(stance[side+"_foot"]))
		if frame == 32:
			load_tip = rig.get_blade_tip()
		if frame == 66:
			exit_tip = rig.get_blade_tip()
		if frame in [40,50,60]:
			check(replica.melee_variant("right") == variant and replica.in_strike_window(),
				"The packed phase restores %s in contact, not overhead" % variant)
			check(replica.get_blade_tip().distance_to(rig.get_blade_tip()) < 0.035*height,
				"%s replica and host show the same physical strike" % variant)
		if frame >= 32 and frame <= 66:
			for side in (["left","right"] if hew else ["right"]):
				var shoulder: Vector3 = joints[side+"_shoulder"]
				var elbow: Vector3 = joints[side+"_elbow"]
				var wrist: Vector3 = joints[side+"_wrist"]
				max_reach = maxf(max_reach,shoulder.distance_to(wrist)/(
					shoulder.distance_to(elbow)+elbow.distance_to(wrist)))
			if hew:
				check_two_hand_grip(rig)
	var rise := (exit_tip.y-load_tip.y)/height
	var cross := (exit_tip-load_tip).dot(rig.global_basis.x)/height
	check(rise < -1.0 and cross > 0.65 if hew else rise > 0.75 and cross < -0.65,
		"%s %sx: live steel crosses the front on its authored incline (up %.2f, across %.2f)" % [variant,height,rise,cross])
	check(max_slip < 0.055*height,"%s planted stance, max sole travel %.3f" % [variant,max_slip])
	check(max_reach < 0.97,"%s keeps bend room in every striking elbow (%.3f)" % [variant,max_reach])
	check(rig.phase == "READY" and replica.phase == "READY","The technique returns both bodies to carry")

func check_running(rig: Node3D, weapon: String, size: int) -> void:
	rig.set_weapon(weapon)
	rig.set_sword(size)
	rig.set_locomotion(Vector3(0,0,-8.5),true)
	rig.advance_animation(0.4)
	var low := Vector2(INF,INF)
	var high := Vector2(-INF,-INF)
	var flight := 0
	for frame in 120:
		rig.advance_animation(1.0/120.0)
		var joints: Dictionary = rig.get_joint_positions()
		check_limbs(rig,joints)
		for side in 2:
			var prefix := "left" if side == 0 else "right"
			var hand_z: float = joints[prefix+"_wrist"].z-joints[prefix+"_shoulder"].z
			low[side] = minf(low[side],hand_z)
			high[side] = maxf(high[side],hand_z)
		if joints.left_foot.y>0.02 and joints.right_foot.y>0.02:
			flight += 1
		if weapon=="sword" and size==2:
			check_two_hand_grip(rig)
	if weapon=="bow" or size!=2:
		check(high.x-low.x>0.25 and high.y-low.y>0.25,"The authored sprint drives both arms, including the weapon arm")
	check(flight>0,"The sprint has genuine flight rather than accelerated walking")

func check_cover_poses(holder: Node3D) -> void:
	for action in ["peek","draw","release"]:
		var rig := Archer.new()
		holder.add_child(rig)
		rig.set_physics_process(false)
		rig.set_ground_sampler(func(_point: Vector3) -> float: return 0.0)
		rig.set_cover(true,Vector3.BACK,0.0,true,Vector3.ZERO)
		rig.aim_at(Vector3(0,1.4,12))
		if action in ["draw","release"]:
			rig.begin_draw()
			rig.advance_animation(0.8)
			if action == "release":
				rig.release_string()
				rig.advance_animation(0.08)
		else:
			rig.advance_animation(0.2)
		for crouch in [0.0,1.0]:
			for lean in [Vector3.UP,Vector3.LEFT,Vector3.RIGHT]:
				rig.set_cover(true,Vector3.BACK,crouch,true,Vector3.ZERO)
				rig._update_pose(0.0)
				var neutral_head: Vector3 = rig._bone_world(rig._bones.Head).origin
				var neutral_chest: Vector3 = (rig._bone_world(rig._arms[0][0]).origin+rig._bone_world(rig._arms[1][0]).origin)*0.5
				var neutral_basis: Basis = rig._bone_world(rig._bones.spine_03).basis
				var neutral_joints := rig.get_joint_positions()
				rig.set_cover(true,Vector3.BACK,crouch,true,lean)
				rig._update_pose(0.0)
				var direction: Vector3 = Vector3.FORWARD if lean == Vector3.UP else lean
				var head_motion: Vector3 = rig._bone_world(rig._bones.Head).origin-neutral_head
				var chest_motion: Vector3 = (rig._bone_world(rig._arms[0][0]).origin+rig._bone_world(rig._arms[1][0]).origin)*0.5-neutral_chest
				var torso_turn: Basis = rig._bone_world(rig._bones.spine_03).basis*neutral_basis.inverse()
				var articulation: float = torso_turn.get_rotation_quaternion().get_angle()
				var max_articulation := 0.31 if lean==Vector3.UP else 0.40
				check(head_motion.dot(direction)>0.0 and chest_motion.dot(direction)>0.0 and articulation>0.12 and articulation<max_articulation,"Cover %s visibly articulates toward %s without excessive torso tilt, including crouch %.0f" % [action,lean,crouch])
				var joints := rig.get_joint_positions()
				check_limbs(rig,joints)
				check(joints.left_foot.distance_to(neutral_joints.left_foot)<0.02 and joints.right_foot.distance_to(neutral_joints.right_foot)<0.02,"Lean weight transfer keeps both feet planted")
				rig.set_cover(true,Vector3.BACK,crouch,false,Vector3.ZERO)
				rig._update_pose(0.0)
				check(rig._bone_world(rig._bones.Head).origin.distance_to(neutral_head)<0.002,"Removing the lean restores the action pose without accumulated offsets")
		var observer := Archer.new()
		holder.add_child(observer)
		observer.set_physics_process(false)
		observer.set_cover(true,Vector3.BACK,1.0,true,Vector3.LEFT)
		rig.set_cover(true,Vector3.BACK,1.0,true,Vector3.LEFT)
		rig._update_pose(0.0)
		observer.apply_animation_state(rig.get_animation_state())
		observer.advance_animation(0.2)
		observer.apply_animation_state(rig.get_animation_state())
		check(observer._bone_world(observer._bones.Head).origin.distance_to(rig._bone_world(rig._bones.Head).origin)<0.005,"Replicated %s reconstructs the crouched lean on the real skeleton" % action)
		observer.queue_free()
		if action == "peek":
			rig.aim_at(Vector3(0,1.4,-12))
			rig.set_cover(true,Vector3.BACK,0.0,false,Vector3.UP*0.5)
			rig._update_pose(0.0)
			check(absf(rig.global_basis.z.z)<0.1,"A partial peek turns through an intermediate facing instead of snapping")
			rig.set_cover(true,Vector3.BACK,0.0,true,Vector3.UP)
			rig._update_pose(0.0)
			check((-rig.global_basis.z).dot(Vector3.FORWARD)>0.99,"An idle top peek faces over the obstacle toward the aim point")
			rig.set_cover(true,Vector3.BACK,1.0,false,Vector3.ZERO)
			rig._update_pose(0.0)
			check((-rig.global_basis.z).dot(Vector3.BACK)>0.99,"Retucking restores the protected outward facing")
		rig.queue_free()

## The greatsword's raised block: both hands on one hilt in front of the chest,
## the blade standing up over the face with its flat turned to the blow, and no
## steel inside its owner. This is the pose the authored wrist could not give:
## the socket hangs the sword off the main hand, so a chest-height hilt across
## the body is a metre and a half of steel through the ribs.
func check_guard(rig: Node3D, size: int) -> void:
	rig.set_weapon("sword")
	rig.set_sword(size)
	rig.set_locomotion(Vector3.ZERO,true)
	rig.advance_animation(0.3)
	rig.set_blocking(true,Vector3.FORWARD)
	var forward: Vector3 = -rig.global_basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var closest_torso := INF
	var flat_forward := INF
	var palms_ahead := INF
	var right := forward.cross(Vector3.UP)
	for frame in 90:
		rig.advance_animation(1.0/60.0)
		check(rig.is_blocking(),"The guard stays raised for the whole loop")
		check_two_hand_grip(rig)
		var joints: Dictionary = rig.get_joint_positions()
		var base: Vector3 = rig.get_blade_base("right")
		var tip: Vector3 = rig.get_blade_tip("right")
		var blade: Vector3 = (tip-base).normalized()
		check(blade.y > 0.55 and absf(blade.dot(right)) > 0.35,
			"The guard lays the blade on the diagonal across the front rather than standing it straight up or pointing it at the attacker (%.2f up, %.2f across)"
				% [blade.y,absf(blade.dot(right))])
		check((base-rig.global_position).dot(forward) > 0.22,
			"The hilt is held out in front of the chest, not inside it (%.3f)" % (base-rig.global_position).dot(forward))
		check(tip.y-rig.global_position.y > 1.9,"The held blade covers the head (tip %.2f)" % (tip.y-rig.global_position.y))
		var chest_a: Vector3 = (joints.left_hip+joints.right_hip)*0.5
		var chest_b: Vector3 = (joints.left_shoulder+joints.right_shoulder)*0.5
		for step in 9:
			var point: Vector3 = base.lerp(tip,float(step)/8.0)
			closest_torso = minf(closest_torso,
				point.distance_to(Geometry3D.get_closest_point_to_segment(point,chest_a,chest_b)))
		flat_forward = minf(flat_forward,rig.active_sword.global_basis.y.dot(forward))
		palms_ahead = minf(palms_ahead,minf(
			(joints.right_wrist-rig.global_position).dot(forward),
			(joints.left_wrist-rig.global_position).dot(forward)))
	check(closest_torso > 0.16,"No part of the held blade passes through the torso (%.3f)" % closest_torso)
	check(flat_forward > 0.55,"The flat of the blade faces the blow it is raised against (%.2f)" % flat_forward)
	check(palms_ahead > 0.14,"Both hands work in front of the body (%.3f)" % palms_ahead)
	rig.set_blocking(false)
	rig.advance_animation(0.2)


## The run carry: a blade held in one hand hangs forward from the fist, below
## the horizontal but ahead of the runner, out past the leg and clear of the
## dirt, on both sides at once. A blade that points back over the fist puts the
## hilt forward and the tip behind it, and the piece reads as held upside down;
## the old carry pitched every socket at the ground, which on a dual pair
## pointed both blades down the legs and drove the off hand's tip through the
## floor.
func check_run_carry(rig: Node3D) -> void:
	rig.apply_loadout(Kit.build_enemy_loadout("sword_arming","sword_arming",{}))
	var speed := Vector3(0,0,-6.4)
	rig.set_locomotion(speed,true)
	rig.advance_animation(0.4)
	var lowest_steel := INF
	var closest_leg := INF
	var leading := INF
	var hanging := INF
	var canting := INF
	var sampled := 0
	for frame in 120:
		rig.set_locomotion(speed,true)
		rig.advance_animation(1.0/90.0)
		if rig._carry_blend < 0.999:
			continue
		sampled += 1
		var joints: Dictionary = rig.get_joint_positions()
		var forward: Vector3 = -rig.global_basis.z
		forward.y = 0.0
		forward = forward.normalized()
		var side_axis: Vector3 = rig.global_basis.x.normalized()
		var legs := [["left_hip","left_knee"],["left_knee","left_ankle"],
			["right_hip","right_knee"],["right_knee","right_ankle"]]
		for hand in ["left","right"]:
			var base: Vector3 = rig.get_blade_base(hand)
			var tip: Vector3 = rig.get_blade_tip(hand)
			var blade: Vector3 = (tip-base).normalized()
			lowest_steel = minf(lowest_steel,minf(base.y,tip.y))
			leading = minf(leading,blade.dot(forward))
			hanging = minf(hanging,blade.y)
			canting = minf(canting,absf(blade.dot(side_axis)))
			for leg in legs:
				for step in 9:
					var point: Vector3 = base.lerp(tip,float(step)/8.0)
					closest_leg = minf(closest_leg,point.distance_to(
						Geometry3D.get_closest_point_to_segment(point,joints[leg[0]],joints[leg[1]])))
	check(sampled > 60,"The sprint reaches its carry on both hands")
	check(lowest_steel > 0.22,"Neither carried blade reaches the dirt at a sprint (%.3f)" % lowest_steel)
	check(closest_leg > 0.08,"Neither carried blade passes through a leg (%.3f)" % closest_leg)
	check(leading > 0.60,"Both carried blades point ahead of the runner (%.2f)" % leading)
	check(hanging > -0.60,"Neither carried blade hangs straight down off the fist (%.2f)" % hanging)
	check(canting > 0.15,"Both carried blades cant out away from the body (%.2f)" % canting)
	rig.set_off_weapon("",0,false)
	rig.set_weapon("sword")
	rig.set_locomotion(Vector3.ZERO,true)
	rig.advance_animation(0.2)


## A correct tip and socket can still mask a half-turn at the wrist. Read the
## visible joints during both handoffs and after each hand has cut separately.
func check_paired_carry(rig: Archer, main: String, off: String) -> void:
	var label := main+"/"+off
	rig.apply_loadout(Kit.build_loadout(main,off,{}))
	check(rig.weapon == "dual",label+" equips both hands")
	rig.set_locomotion(Vector3.ZERO,true)
	rig.advance_animation(0.3)
	var worst_wrist := 0.0
	var worst_twist := 0.0
	var worst_fold := 0.0
	var worst_step := 0.0
	var edge_alignment := 1.0
	var previous := {}
	for beat: String in ["idle","run","stop","guard","lower","right","left"]:
		var frames := 240 if beat == "idle" else (60 if beat == "run" else 20)
		rig.set_locomotion(Vector3.FORWARD*6.4 if beat == "run" else Vector3.ZERO,true)
		if beat == "guard" or beat == "lower":
			rig.set_blocking(beat == "guard",Vector3.FORWARD)
		if beat == "right" or beat == "left":
			check(rig.begin_melee(beat,"diagonal_"+beat),label+" "+beat+" starts its cut")
			frames += ceili(60.0*rig.melee_seconds(beat))
		for frame in frames:
			rig.advance_animation(1.0/60.0)
			for arm in 2:
				var chain := rig._arms[arm]
				# Measure the resting arm throughout the other hand's attack,
				# and the swinging arm from its last key into the ready hold.
				if rig.has_melee("left" if arm == 0 else "right"):
					for bone in chain: previous.erase(bone)
					continue
				var wrist := rig._bone_world(chain[2]).origin
				var ulna := wrist-rig._bone_world(chain[1]).origin
				var middle := rig._bone_world(rig._bones.middle_01_l if arm == 0 else rig._bones.middle_01_r).origin
				var q := rig.skeleton.get_bone_pose_rotation(chain[2])
				var rest := rig.skeleton.get_bone_rest(chain[2]).basis.get_rotation_quaternion()
				worst_wrist = maxf(worst_wrist,q.angle_to(rest))
				worst_fold = maxf(worst_fold,ulna.angle_to(middle-wrist))
				# Separate roll around the forearm's local +Y from elbow flexion.
				var fore := rig.skeleton.get_bone_rest(chain[1]).basis.get_rotation_quaternion().inverse() * rig.skeleton.get_bone_pose_rotation(chain[1])
				worst_twist = maxf(worst_twist,2.0*atan2(absf(fore.y),absf(fore.w)))
				var hand := "left" if arm == 0 else "right"
				var model := rig.blood_weapon_anchor(hand).get_node("Model") as MeshInstance3D
				# Only the main axe has its sculpture turned around the shaft.
				var sign_x := -1.0 if arm == 1 and rig.swing_weapon_class(hand) != "axe" else 1.0
				edge_alignment = minf(edge_alignment,sign_x*model.global_basis.x.normalized().dot(wrist.direction_to(middle)))
				for bone in chain:
					var turn := rig.skeleton.get_bone_pose_rotation(bone)
					if previous.has(bone): worst_step = maxf(worst_step,turn.angle_to(previous[bone]))
					previous[bone] = turn
	check(worst_wrist < deg_to_rad(80.0),label+" wrists stay near neutral (%.1f degrees)" % rad_to_deg(worst_wrist))
	check(worst_twist < deg_to_rad(65.0),label+" no wound-up forearm (%.1f degrees)" % rad_to_deg(worst_twist))
	check(worst_fold < deg_to_rad(75.0),label+" palms follow the forearms (%.1f degrees)" % rad_to_deg(worst_fold))
	check(worst_step < deg_to_rad(25.0),label+" no joint snap between holds (%.1f degrees/frame)" % rad_to_deg(worst_step))
	check(edge_alignment > 0.95,label+" both grips follow the knuckles (%.2f)" % edge_alignment)
	var before := rig._bone_world(rig._arms[0][2])
	check(rig.begin_melee("left","stab"),label+" offhand thrust starts")
	var press := rig._bone_world(rig._arms[0][2])
	check(before.origin.distance_to(press.origin) < 0.01 and before.basis.get_rotation_quaternion().angle_to(press.basis.get_rotation_quaternion()) < deg_to_rad(5.0),label+" offhand thrust leaves from the visible grasp")
	rig.advance_animation(rig.melee_seconds("left")+0.2)

func run() -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	var rig := Archer.new()
	holder.add_child(rig)
	support_skin.bind(rig)
	rig.set_physics_process(false)
	rig.aim_at(Vector3(0,1.2,-10))
	for size in 3:
		check_overhead(rig,size)
	for variant in ["diagonal_right","diagonal_left"]:
		var previous_span := 0.0
		for size in 3:
			var span := check_diagonal(rig,size,variant)
			check(span > previous_span+0.25,"Each larger sword visibly broadens the cut")
			previous_span = span
		check_diagonal(rig,0,variant,"right",true)
		check_diagonal(rig,0,variant,"left",true)
		for size in 2:
			check_diagonal(rig,size,variant,"left")
	# Elevated actors use the same body-relative path, not an absolute floor clamp.
	rig.position.y = 7.0
	rig.aim_at(Vector3(0,8.2,-10))
	check_diagonal(rig,1,"diagonal_right")
	rig.position.y = 0.0
	rig.aim_at(Vector3(0,1.2,-10))
	for weapon in ["bow","sword"]:
		rig.set_weapon(weapon)
		rig.set_locomotion(Vector3(0,0,-8.5),false)
		var shortest_fold := INF
		for progress in [0.0,0.15,0.3,0.45,0.6,0.75,0.9,1.0]:
			rig.set_roll(progress,Vector3.FORWARD)
			var joints := rig.get_joint_positions()
			check_limbs(rig,joints)
			shortest_fold = minf(shortest_fold,joints.left_hip.distance_to(joints.left_ankle))
		check(shortest_fold<0.55,"Authored roll folds the knees rather than rotating a straight mannequin")
		rig.set_roll(-1.0,Vector3.FORWARD)
	check_running(rig,"bow",1)
	check_running(rig,"sword",1)
	check_running(rig,"sword",2)
	check_guard(rig,2)
	check_guard(rig,4)
	check_run_carry(rig)
	check_paired_carry(rig,"axe_makeshift","hatchet_makeshift")
	check_paired_carry(rig,"sword_arming","sword_arming")
	check_paired_carry(rig,"sword_arming","dagger_iron")
	check_paired_carry(rig,"dagger_iron","sword_arming")
	var replica := Archer.new()
	holder.add_child(replica)
	replica.set_physics_process(false)
	for height in [0.86,1.14]:
		check_scaled_diagonal(rig,height)
		for size in [0,2]:
			check_technique(rig,replica,size,height)
	check_cover_poses(holder)
	holder.queue_free()
	await process_frame
	print("ACTION_POSE_REGRESSION checks=",checks," failures=",failures)
	quit(0 if failures==0 else 1)
