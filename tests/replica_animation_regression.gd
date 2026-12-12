extends SceneTree
## Snapshot-driven rigs: a body whose pose arrives on the wire must run its own
## clocks at frame rate. Holding the pose between 20 Hz samples is what made a
## replicated jump flip read as stop-motion.

const Archer = preload("res://scripts/archer.gd")
const DodgeRoll = preload("res://scripts/dodge_roll.gd")
const Clone = preload("res://scripts/ranger_clone.gd")
const Looks = preload("res://scripts/warband/warband_looks.gd")

const FRAME := 1.0/60.0
const SNAPSHOT_FRAMES := 3
const POSE_EPSILON := 0.0001

var checks := 0
var failures := 0

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("REPLICA_ANIMATION_FAIL  ",message)

func _initialize() -> void:
	call_deferred("run")

## The furthest any joint moved since the previous sample.
func _pose_distance(a: Dictionary, b: Dictionary) -> float:
	var farthest := 0.0
	for key in a:
		if key == "anchor":
			continue
		farthest = maxf(farthest,a[key].distance_to(b[key]))
	return farthest

func _build(holder: Node3D) -> Archer:
	var rig := Archer.new()
	holder.add_child(rig)
	rig.set_physics_process(false)
	rig.aim_at(Vector3(0,1.2,-10))
	return rig

## Drive `source` as the authority and `replica` as a peer: a snapshot every
## third frame, one animation advance every frame.
func _test_flip(holder: Node3D) -> void:
	var source := _build(holder)
	var replica := _build(holder)
	var frames := int(ceil(DodgeRoll.DURATION/FRAME))+4
	var measured := 0
	var moved := 0
	var stalls := 0
	var rewinds := 0
	var longest_hold := 0
	var hold := 0
	var previous: Dictionary = replica.get_joint_positions()
	var previous_roll := -1.0
	for frame in frames:
		var elapsed := frame*FRAME
		if frame % SNAPSHOT_FRAMES == 0:
			var progress := elapsed/DodgeRoll.DURATION
			if progress >= 1.0:
				progress = -1.0
			source.set_roll(progress,Vector3.FORWARD)
			replica.apply_animation_state(source.get_animation_state())
		var before_roll: float = replica._roll_progress
		replica.advance_animation(FRAME)
		var joints: Dictionary = replica.get_joint_positions()
		var distance := _pose_distance(previous,joints)
		previous = joints
		var active := elapsed < DodgeRoll.DURATION*0.97
		if before_roll < previous_roll-0.0001 and before_roll >= 0.0:
			rewinds += 1
		previous_roll = before_roll
		if not active:
			continue
		measured += 1
		if distance > POSE_EPSILON:
			moved += 1
			hold = 0
		else:
			stalls += 1
			hold += 1
			longest_hold = maxi(longest_hold,hold)
	check(measured > 35,"The flip window covers the authored roll")
	check(stalls == 0,"A replicated flip moves its pose on every frame, not only on snapshot frames (%d of %d frames held)" % [stalls,measured])
	check(moved >= SNAPSHOT_FRAMES*3,"The pose advances several times between two snapshots")
	check(longest_hold <= 1,"No pose is held for a whole snapshot interval")
	check(rewinds == 0,"The flip clock never runs backwards on a snapshot")

func _test_wire_authority(holder: Node3D) -> void:
	var source := _build(holder)
	var replica := _build(holder)
	# The loops keep the wire as their authority: a sample reconstructs the
	# owner's crouched draw pose on the replica, and local frames between two
	# samples never invent a pose of their own.
	source.set_cover(true,Vector3.BACK,1.0,true,Vector3.LEFT)
	source.aim_at(Vector3(0,1.4,12))
	source.begin_draw()
	source.advance_animation(0.8)
	source._update_pose(0.0)
	replica.set_cover(true,Vector3.BACK,1.0,true,Vector3.LEFT)
	replica.apply_animation_state(source.get_animation_state())
	replica.advance_animation(0.2)
	replica.apply_animation_state(source.get_animation_state())
	check(replica._bone_world(replica._bones.Head).origin.distance_to(source._bone_world(source._bones.Head).origin) < 0.005,"A replicated draw rebuilds the owner's crouched pose exactly")
	replica.set_cover(false,Vector3.BACK,0.0,false,Vector3.ZERO)
	replica.set_locomotion(Vector3(0,0,-5.0),true)
	var strides: Array[float] = []
	for frame in 30:
		replica.advance_animation(FRAME)
		strides.append(replica._locomotion_phase)
	var stalled := 0
	for index in range(1,strides.size()):
		if absf(strides[index]-strides[index-1]) < 0.000001:
			stalled += 1
	check(stalled == 0,"A replicated stride keeps advancing between samples")

func _test_roll_takeover(holder: Node3D) -> void:
	var source := _build(holder)
	var replica := _build(holder)
	# A second flip can begin before the peer ever sampled the idle frame
	# between them; the new roll must take over instead of sticking at the end.
	source.set_roll(1.0,Vector3.FORWARD)
	replica.apply_animation_state(source.get_animation_state())
	replica.advance_animation(FRAME)
	check(replica._roll_progress >= 1.0-0.0001,"The first flip reaches its last frame")
	source.set_roll(0.0,Vector3.FORWARD)
	replica.apply_animation_state(source.get_animation_state())
	check(replica._roll_progress < 0.2,"A new flip takes the clock over from a finished one")
	# ...and a local body keeps its authoritative clock instead of doubling it.
	var local := _build(holder)
	local.set_locomotion(Vector3(0,0,-8.5),true)
	local.set_roll(0.25,Vector3.FORWARD)
	for frame in SNAPSHOT_FRAMES:
		local.advance_animation(FRAME)
	check(is_equal_approx(local._roll_progress,0.25),"A locally driven flip is not advanced twice")
	local.set_roll(-1.0,Vector3.FORWARD)
	check(local._roll_progress < 0.0,"The local roll clears on the authoritative value")

# Compare the same patch of leather on consecutive frames; comparing ankle
# origins would count a heel-to-toe roll as sliding. The points are in the
# boot's bind frames, so these sample the actual solved bones at either height.
func _patches(rig: Archer, side: int) -> Array[Vector3]:
	var mirror := 1.0 if side == 0 else -1.0
	return [rig._bone_world(rig._legs[side][2])*Vector3(-0.026*mirror,0.029,0.086),
		rig._bone_world(rig._leg_bones[side*5+3])*Vector3(-0.062*mirror,0.048,-0.018)]

func _test_shoes(holder: Node3D, player_id: int) -> void:
	var rig := Archer.new()
	rig.appearance = Looks.profile_for(player_id)
	var height := float(rig.appearance.height)
	holder.add_child(rig)
	rig.set_physics_process(false)
	rig.set_ground_sampler(func(_at: Vector3) -> float: return 0.0)
	var steps: Array[float] = []
	var prior: Array = [[],[]]
	var prior_patch := [-1,-1]
	for frame in 180:
		var travel := Vector3.FORWARD*1.7
		rig.position += travel*FRAME
		rig.set_locomotion(travel,true)
		rig.advance_animation(FRAME)
		for side in 2:
			var shoes := _patches(rig,side)
			var i := 0 if shoes[0].y < shoes[1].y else 1
			if frame > 16 and prior_patch[side] == i:
				var old: Vector3 = prior[side][i]
				if maxf(absf(old.y),absf(shoes[i].y)) < 0.022*height:
					steps.append(Vector2(old.x-shoes[i].x,old.z-shoes[i].z).length())
			prior[side] = shoes
			prior_patch[side] = i
	steps.sort()
	var median := steps[steps.size()/2] if not steps.is_empty() else INF
	var p90 := steps[int(steps.size()*0.90)] if not steps.is_empty() else INF
	check(steps.size() > 80 and median < 0.006*height and p90 < 0.028*height,
		"Loaded boot displacement (%.2f height, %d samples): median %.4f, P90 %.4f m" % [height,steps.size(),median,p90])
	# Warp into an idle facing the other way. Compare a boot in LOCAL space
	# before and after a second large cut; no old plant is allowed to survive.
	rig.global_position += Vector3(27,0,-32)
	rig.set_locomotion(Vector3.ZERO,true,Vector3.BACK)
	rig._update_pose(0.0)
	var a := rig.to_local(_patches(rig,0)[0])
	rig.global_position += Vector3(-42,0,9)
	rig.set_locomotion(Vector3.ZERO,true,Vector3.BACK)
	rig._update_pose(0.0)
	var warp_error := a.distance_to(rig.to_local(_patches(rig,0)[0]))
	check(warp_error < 0.001,"Idle shoe error across two warps: %.5f m" % warp_error)
	print("GAIT_PLANT height=%.2f n=%d median_m=%.5f p90_m=%.5f warp_m=%.6f" % [height,steps.size(),median,p90,warp_error])
	rig.free()

func _test_stride_change(holder: Node3D) -> void:
	var rig := _build(holder)
	rig.set_locomotion(Vector3.FORWARD*5.0,true)
	for frame in 24:
		rig.advance_animation(FRAME)
	var jog := rig.get_joint_positions()
	rig.set_locomotion(Vector3.FORWARD*8.5,true)
	rig._update_pose(0.0)
	var sprint := rig.get_joint_positions()
	var entry := maxf(jog.left_ankle.distance_to(sprint.left_ankle),jog.right_ankle.distance_to(sprint.right_ankle))
	check(entry < 0.006,"Sprint starts on the jog's actual loaded legs: %.4f m discontinuity" % entry)
	var previous := sprint
	var max_step := 0.0
	for frame in 10:
		rig.advance_animation(FRAME)
		sprint = rig.get_joint_positions()
		max_step = maxf(max_step,previous.left_ankle.distance_to(sprint.left_ankle))
		previous = sprint
	check(max_step > 0.01 and max_step < 0.36,"Outgoing and incoming sprint legs keep moving, max step %.4f m" % max_step)
	rig.set_locomotion(Vector3.ZERO,true)
	for frame in 8:
		rig.advance_animation(FRAME)
	var idle := rig.current_clip()
	var changed := 0
	for frame in 16:
		rig.set_locomotion(Vector3.RIGHT*(0.09 if frame%2 == 0 else 0.11),true,Vector3.ZERO)
		rig.advance_animation(FRAME)
		if rig.current_clip() != idle:
			changed += 1
	check(changed == 0,"Wall jitter does not chatter the idle clip: %d switches" % changed)
	rig.set_weapon("bow")
	rig.begin_draw()
	rig.set_locomotion(Vector3.BACK*1.7,true,Vector3.ZERO)
	for frame in 20:
		rig.advance_animation(FRAME)
	var phase := rig._locomotion_phase
	rig.advance_animation(FRAME)
	var reverse_step := wrapf(rig._locomotion_phase-phase,-0.5,0.5)
	check(absf(reverse_step+1.7*FRAME/Archer.WALK_STRIDE) < 0.0001,
		"An aimed backstep rolls the authored stride backwards by its actual travel (%.5f cycles)" % reverse_step)
	print("GAIT_TRANSITION sprint_entry_m=%.5f max_ankle_step_m=%.4f reverse_step_cycles=%.5f" % [entry,max_step,reverse_step])
	rig.free()

# The old fall loop spread both arms almost straight out after 150 ms.
# Measure the silhouette and motion in rig space, not the capsule's ascent.
func _test_jump_arc(holder: Node3D) -> void:
	var source := _build(holder)
	var replica := _build(holder)
	var apex: Dictionary
	var widest := 0.0
	var error := 0.0
	for frame in 66:
		var velocity := Vector3(0, 7.0 - 20.0 * frame * FRAME, -5)
		source.set_locomotion(velocity, false)
		if frame % SNAPSHOT_FRAMES == 0:
			replica.receive_locomotion(velocity, false)
			replica.apply_animation_state(source.get_animation_state())
		source.advance_animation(FRAME)
		replica.advance_animation(FRAME)
		var joints := replica.get_joint_positions()
		if frame >= 10:
			widest = maxf(widest, absf(joints.left_wrist.x - joints.right_wrist.x))
			error = maxf(error, _pose_distance(joints, source.get_joint_positions()))
		if frame == 20:
			apex = joints
		elif frame == 35:
			check(apex.right_ankle.y - joints.right_ankle.y > 0.20, "The trailing heel unfolds on descent")
			check(apex.right_wrist.distance_to(joints.right_wrist) > 0.10, "The arms counter-swing past the apex")
	check(widest < 1.05, "Jump and long fall keep the arms tucked (%.3f m across)" % widest)
	check(error < 0.005, "The observer follows the jump between snapshots (%.4f m)" % error)
	source.free()
	replica.free()

func _test_slide_jump(holder: Node3D) -> void:
	var rig := _build(holder)
	rig.set_cover(false,Vector3.ZERO,1.0,false,Vector3.ZERO)
	rig.set_slide(0.5,Vector3.FORWARD)
	rig.set_locomotion(Vector3.FORWARD*5.0,true)
	for frame in 12:
		rig.advance_animation(FRAME)
	var folded := rig.get_joint_positions()
	rig.set_cover(false,Vector3.ZERO,0.0,false,Vector3.ZERO)
	rig.set_slide(-1.0,Vector3.FORWARD)
	rig.set_locomotion(Vector3(0,6,-5),false)
	rig._update_pose(0.0)
	var ankles := rig.get_joint_positions()
	var jump_pop := maxf(folded.left_ankle.distance_to(ankles.left_ankle),folded.right_ankle.distance_to(ankles.right_ankle))
	check(jump_pop < 0.008,"Slide-to-air source ankle pop %.4f m" % jump_pop)
	rig.set_weapon("bow")
	rig.begin_draw()
	for frame in 18:
		rig.advance_animation(FRAME)
	var air := rig.get_joint_positions()
	rig.relaunch_air_pose()
	var seen := 0.0
	for frame in 8:
		rig.advance_animation(FRAME)
		ankles = rig.get_joint_positions()
		seen = maxf(seen,ankles.left_knee.distance_to(air.left_knee))
	check(seen > 0.025 and rig._display_lower_clip == "Jump_Start", "An airborne draw re-kicks its leg (%.3f m)" % seen)
	print("GAIT_AIR slide_exit_pop_m=%.5f re_kick_knee_m=%.4f" % [jump_pop,seen])
	rig.free()

func _test_clone_playout(holder: Node3D) -> void:
	var clone := Clone.new()
	var pen := Node3D.new()
	holder.add_child(pen)
	pen.position = Vector3(6,0,3)
	pen.add_child(clone)
	clone.configure(7,5,false)
	clone.apply_rank(true)
	clone.set_process(false)
	clone.rig.set_physics_process(false)
	var packet: Dictionary = clone.snapshot()
	packet.g = true
	packet.v = Vector3.FORWARD*4.0
	var anim: Dictionary = clone.rig.get_animation_state()
	anim.locomotion_phase = 0.21
	packet.anim = clone.rig.pack_animation_state(anim)
	clone.apply_snapshot(packet,60)
	clone._process(FRAME)
	var before := float(clone.rig._locomotion_phase)
	packet.p += Vector3.FORWARD*0.27
	anim.locomotion_phase = 0.55
	packet.anim = clone.rig.pack_animation_state(anim)
	clone.apply_snapshot(packet,64)
	var repeated := absf(float(clone.rig._locomotion_phase)-before)
	check(repeated < 0.00001,"New action packet cannot yank delayed shoes forward (%.5f cycles)" % repeated)
	packet.p += Vector3(35,0,-28)
	packet.v = Vector3.ZERO
	clone.apply_snapshot(packet,68)
	clone._process(FRAME)
	clone.rig.advance_animation(FRAME)
	var error := clone.global_position.distance_to(packet.p)
	check(error < 0.001 and absf(float(clone.rig._locomotion_phase)-0.55) < 0.0001,
		"Replica cuts to the destination and reseeds without marching through the blink (%.5f m)" % error)
	print("GAIT_REPLICA packet_step_cycles=%.6f cut_error_m=%.6f" % [repeated,error])
	pen.free()

func run() -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	_test_flip(holder)
	_test_wire_authority(holder)
	_test_roll_takeover(holder)
	_test_shoes(holder,15) # Actual 0.86-scale recruit, face and gear flair included.
	_test_shoes(holder,189) # Actual 1.14-scale recruit.
	_test_stride_change(holder)
	_test_jump_arc(holder)
	_test_slide_jump(holder)
	_test_clone_playout(holder)
	holder.queue_free()
	await process_frame
	print("REPLICA_ANIMATION_REGRESSION checks=",checks," failures=",failures)
	quit(0 if failures==0 else 1)
