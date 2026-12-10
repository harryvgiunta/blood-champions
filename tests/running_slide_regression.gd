extends SceneTree

const Actor = preload("res://scripts/warband/warband_body.gd")
const Run = preload("res://scripts/roguelite/run_player.gd")
const Spawn = preload("res://scripts/roguelite/blood_spawn.gd")
const DT := 1.0/60.0
const FORWARD := Vector2(0,-1)
var failures := 0
var checks := 0
var scene: Node3D
var actor
var floor_body: StaticBody3D

func _initialize() -> void:
	call_deferred("run")

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)

func box(size: Vector3, center: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = center
	body.collision_layer = 1
	body.collision_mask = 0
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	body.add_child(collider)
	scene.add_child(body)
	return body

func drive(frames: int, motion: Vector2 = Vector2.ZERO, fast: bool = false, held_crouch: bool = false) -> void:
	for frame in frames:
		await physics_frame
		actor.move_direction = motion
		actor.run_requested = fast
		actor.input_age = 0.0
		if held_crouch:
			actor.set_crouch(true)
		actor.step(DT,[actor])
		actor.rig.advance_animation(DT)

func relocate(point: Vector3 = Vector3(0,0,6)) -> void:
	actor.spawn_point = point
	actor.revive()
	await drive(25)
	check(actor.is_on_floor(),"Fixture settles on the isolated box floor")

func begin_slide() -> void:
	await relocate()
	await drive(24,FORWARD,true)
	check(Vector2(actor.get_real_velocity().x,actor.get_real_velocity().z).length()>6.0,"Fixture achieves real sprint velocity before crouch")
	actor.set_crouch(true)
	check(actor.slide.active,"Crouching during an achieved sprint starts a running slide")

func capsule_clear() -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = actor.cover._capsule
	query.collision_mask = 1
	query.exclude = [actor.get_rid(),floor_body.get_rid()]
	query.transform = actor.cover._collider.global_transform
	return scene.get_world_3d().direct_space_state.intersect_shape(query,1).is_empty()

func limb_error(rig: Node3D, joints: Dictionary) -> float:
	var largest := 0.0
	for side in ["left","right"]:
		var suffix := "l" if side == "left" else "r"
		for segment in [["shoulder","elbow","lowerarm"],["elbow","wrist","hand"],["hip","knee","calf"],["knee","ankle","foot"]]:
			var bone: int = rig.skeleton.find_bone(segment[2]+"_"+suffix)
			var rest_length: float = rig.skeleton.get_bone_rest(bone).origin.length()
			var actual_length: float = joints[side+"_"+segment[0]].distance_to(joints[side+"_"+segment[1]])
			largest = maxf(largest,absf(actual_length-rest_length))
	return largest

func check_replica_pose() -> void:
	var replica = Actor.new()
	scene.add_child(replica)
	replica.set_process(false)
	replica.rig.set_physics_process(false)
	var state: Dictionary = actor.snapshot()
	replica.apply_snapshot(state)
	# Settle the observer's initial authored-clip blend, then reapply the exact
	# authoritative animation clock. Never compare fields instead of the pose.
	replica.rig.advance_animation(0.25)
	replica.apply_snapshot(state)
	replica.collision_layer = 0
	replica.collision_mask = 0
	var source: Dictionary = actor.rig.get_joint_positions()
	var observed: Dictionary = replica.rig.get_joint_positions()
	var largest := 0.0
	for joint in source:
		var expected: Vector3 = actor.rig.to_local(source[joint])
		var actual: Vector3 = replica.rig.to_local(observed[joint])
		largest = maxf(largest,expected.distance_to(actual))
	check(largest<0.025,"Actor snapshots reconstruct the actual sliding skeleton (largest joint error %.4f m)" % largest)
	check(limb_error(replica.rig,observed)<0.003,"The replicated slide preserves connected imported limb lengths")
	replica.free()

func deceleration_and_pose() -> void:
	await begin_slide()
	var start: Vector3 = actor.position
	var previous_speed := INF
	var previous_progress := -1.0
	var first_speed := 0.0
	var decelerates := true
	var progresses := true
	var drains := true
	var samples := 0
	var max_limb_error := 0.0
	var feet := {}
	var max_foot_drift := 0.0
	var replicated := false
	for frame in 70:
		var before: Vector3 = actor.position
		var stamina_before: float = actor.stamina
		await drive(1,Vector2.ZERO,false,true)
		if not actor.slide.active:
			break
		var displacement: Vector3 = actor.position-before
		var actual_speed := Vector2(displacement.x,displacement.z).length()/DT
		if samples==0:
			first_speed = actual_speed
		decelerates = decelerates and actual_speed<=previous_speed+0.03
		progresses = progresses and actor.slide.progress>previous_progress
		drains = drains and absf(stamina_before-actor.stamina-19.0*DT)<0.002
		previous_speed = actual_speed
		previous_progress = actor.slide.progress
		samples += 1
		var joints: Dictionary = actor.rig.get_joint_positions()
		max_limb_error = maxf(max_limb_error,limb_error(actor.rig,joints))
		if actor.slide.progress>0.35 and actor.slide.progress<0.65:
			for foot in ["left_foot","right_foot"]:
				var local_foot: Vector3 = actor.rig.to_local(joints[foot])
				if not feet.has(foot):
					feet[foot] = local_foot
				max_foot_drift = maxf(max_foot_drift,local_foot.distance_to(feet[foot]))
			if not replicated:
				check_replica_pose()
				replicated = true
	check(samples>15 and samples<65 and not actor.slide.active,"The slide lasts a finite interval rather than ending instantly or looping")
	check(decelerates and progresses and previous_speed<first_speed*0.65,"Actual planar slide speed meaningfully decays monotonically while progress advances")
	check(drains,"Sliding without held Shift still spends the ordinary 19 stamina per second")
	check(start.z-actor.position.z>2.0 and absf(actor.position.x-start.x)<0.05,"Released WASD retains substantial forward slide momentum without lateral drift")
	check(actor.cover.crouch_requested and actor.cover.crouched and actor.cover._capsule.height<1.2,"Natural completion retains physical crouch instead of standing")
	check(max_limb_error<0.003,"Sliding never stretches imported arms or legs (error %.4f m)" % max_limb_error)
	check(replicated and feet.size()==2 and max_foot_drift<0.10,"Mid-slide feet stay body-relative rather than cycling a running gait (drift %.4f m)" % max_foot_drift)
	var rest: Vector3 = actor.position
	await drive(20)
	check(actor.position.distance_to(rest)<0.25,"No-input momentum stops after the finite slide")
	var restarted := false
	for frame in 65:
		await drive(1,FORWARD,true,true)
		restarted = restarted or actor.slide.active
	check(not restarted and actor.cover.crouched and Vector2(actor.velocity.x,actor.velocity.z).length()<2.3,"Held crouch intent and Shift never retrigger or sprint out of the ending crouch")
	actor.set_crouch(false)
	await drive(20)
	check(not actor.cover.crouched and actor.cover._capsule.height>1.79,"A new uncrouch request restores standing when headroom is clear")

func steering() -> void:
	await begin_slide()
	var entry: Vector3 = actor.slide.direction
	var previous: Vector3 = entry
	var greatest_turn := 0.0
	var largest_step := 0.0
	for frame in 25:
		await drive(1,Vector2.RIGHT)
		if not actor.slide.active:
			break
		var direction: Vector3 = actor.slide.direction
		greatest_turn = maxf(greatest_turn,entry.angle_to(direction))
		largest_step = maxf(largest_step,previous.angle_to(direction))
		previous = direction
	check(greatest_turn>0.05 and greatest_turn<deg_to_rad(50) and largest_step<deg_to_rad(6),"Steering bends the slide gradually within a bounded forward cone")
	var before: Vector3 = actor.position
	await drive(8,Vector2(0,1))
	check((actor.position-before).dot(entry)>0.1,"Reverse WASD cannot instantly reverse retained slide momentum")

func eligibility() -> void:
	await relocate()
	actor.run_requested = true
	actor.set_crouch(true)
	await drive(2,Vector2.ZERO,true)
	check(not actor.slide.active and actor.cover.crouch_requested,"Stationary Shift+C is an ordinary crouch, not a slide")
	await relocate()
	await drive(20,FORWARD)
	actor.set_crouch(true)
	check(not actor.slide.active and actor.cover.crouch_requested,"Walking into crouch does not slide")
	await relocate()
	await drive(20,FORWARD)
	actor.run_requested = true
	actor.set_crouch(true)
	check(not actor.slide.active,"Pressing Shift and crouch before achieving sprint speed cannot manufacture momentum")
	await relocate()
	await drive(24,FORWARD,true)
	actor.stamina = 0.0
	actor._exhausted = true
	actor.set_crouch(true)
	check(not actor.slide.active,"An exhausted runner cannot start a slide from residual velocity")
	await relocate()
	await drive(24,FORWARD,true)
	actor.press_jump(false)
	await drive(3,FORWARD,true)
	check(not actor.is_on_floor(),"Airborne eligibility fixture really left the floor")
	actor.set_crouch(true)
	check(not actor.slide.active,"Airborne sprint-crouch cannot begin a slide")
	await relocate()
	await drive(24,FORWARD,true)
	actor.press_jump(true)
	check(actor.roll.active,"Rolling eligibility fixture starts a real roll")
	actor.set_crouch(true)
	check(actor.roll.active and not actor.slide.active,"Crouch cannot replace an active roll with a running slide")
	await relocate()
	var wall := box(Vector3(8,3,0.4),Vector3(0,1.5,4.9))
	await drive(3)
	actor.toggle_cover(Vector3.FORWARD)
	await drive(20)
	check(actor.cover.active,"Cover eligibility fixture attaches to real wall geometry")
	await drive(12,Vector2.RIGHT,true)
	actor.set_crouch(true)
	check(actor.cover.active and not actor.slide.active and actor.cover.crouch_requested,"Fast attached movement still crouches in cover rather than becoming a running slide")
	wall.free()

func wall_stop() -> void:
	await begin_slide()
	var wall_z: float = actor.position.z-1.8
	var wall := box(Vector3(6,3,0.3),Vector3(0,1.5,wall_z))
	var stayed_in_front := true
	var stopped_at := -1
	for frame in 25:
		await drive(1,FORWARD,true)
		# The physics solver permits sub-safe_margin contact penetration before recovery.
		stayed_in_front = stayed_in_front and actor.position.z>=wall_z+0.45-actor.safe_margin
		if not actor.slide.active and stopped_at<0:
			stopped_at = frame
	check(stopped_at>=0 and stopped_at<20,"Blocked forward travel terminates the slide before its normal timeout")
	check(stayed_in_front,"A fast slide stops at a thin wall within the solver's contact tolerance, without tunneling")
	check(actor.cover.crouched and not actor.slide.active,"A wall-stopped slide remains crouched")
	wall.free()

# All four lanes start on the *same level runway*. Starting an actor sprinting
# on each ramp instead would give the solver four different entry velocities.
func runway_pass(angle: float, lip: bool = false) -> Dictionary:
	var ramp: StaticBody3D
	if not lip:
		var tilt := Basis(Vector3.RIGHT, angle)
		# Local near/top edge of the box joins the runway exactly at (0, 6, 0).
		ramp = box(Vector3(8, 0.5, 18), Vector3(0, 6, 0) + tilt * Vector3(0, -0.25, -9))
		ramp.basis = tilt
	await relocate(Vector3(0, 6, 4))
	for frame in 45:
		await drive(1, FORWARD, true)
		if actor.position.z <= 0.85:
			break
	var start: Vector3 = actor.position
	var incoming: Vector3 = actor.get_real_velocity()
	actor.set_crouch(true)
	check(actor.slide.active and start.z > 0.4 and incoming.z < -6.0,
		"Real sprint starts on level support before the ramp or edge")
	var frames := 0
	var previous_speed := INF
	var smooth := true
	var samples := 0
	while actor.slide.active and frames < 55:
		var before_z: float = actor.position.z
		await drive(1)
		frames += 1
		# Measure only the interior: crossing the bevel and acquiring the new
		# plane is a real change of contact, not sustained acceleration.
		if not lip and before_z < -0.6:
			var achieved := (before_z - float(actor.position.z)) / DT
			if samples > 0:
				smooth = smooth and achieved <= previous_speed + 0.07 and achieved >= previous_speed - 0.8
			previous_speed = achieved
			samples += 1
	var result := {"speed": -incoming.z, "start": start.z, "distance": start.z - actor.position.z,
		"rise": actor.position.y - start.y, "frames": frames}
	if lip:
		check(not actor.is_on_floor() and not actor.slide.active and frames < 20,
			"Loss of actual support ends active slide travel at the elevated lip")
	else:
		check(frames == 45 and actor.is_on_floor() and actor.get_floor_normal().dot(ramp.basis.y) > 0.99,
			"Slide completes its authored clock on verified %.0f-degree support" % rad_to_deg(angle))
		check(samples >= 12 and smooth, "Actual forward speed bleeds smoothly on sustained %.0f-degree support" % rad_to_deg(angle))
		ramp.free()
	return result

func grade_and_lip() -> void:
	var deck := box(Vector3(8, 0.5, 12), Vector3(0, 5.75, 6))
	var flat := await runway_pass(0.0)
	var up := await runway_pass(deg_to_rad(16))
	var down := await runway_pass(deg_to_rad(-16))
	var edge := await runway_pass(0.0, true)
	for lane: Dictionary in [up, down, edge]:
		check(absf(lane.speed - flat.speed) < 0.02 and absf(lane.start - flat.start) < 0.02,
			"Grade comparisons have equal achieved entry speed and runway length")
	check(absf(flat.distance - 4.7625) < 0.04, "Flat travel integrates the original 10.5 to 2.2 m/s curve")
	check(up.rise > 0.65 and up.distance < flat.distance - 0.18,
		"Ascending verified ground bleeds actual forward distance: %.2f vs %.2f m" % [up.distance, flat.distance])
	check(down.rise < -0.65 and down.distance > flat.distance + 0.12 and down.distance < flat.distance * 1.22,
		"Descending retains bounded travel: %.2f vs %.2f m" % [down.distance, flat.distance])
	deck.free()

func fractional_clock() -> void:
	for ticks: float in [0.45, 1.45]:
		await begin_slide()
		actor.slide.duration = ticks * DT
		actor.slide.contact_damage = 1.0
		var start: Vector3 = actor.position
		var mob = spawn_at(start)
		var hp: float = mob.health
		await drive(ceili(ticks))
		var distance := start.z - float(actor.position.z)
		check(not actor.slide.active and absf(distance - 6.35 * ticks * DT) < 0.003,
			"A %.2f-tick slide moves only the time it owns, including the last fraction" % ticks)
		await drive(2)
		check(mob.health == hp - 1.0, "Final fractional travel can pay contact but never pays twice")
		mob.free()
	actor.slide.duration = actor.slide.DURATION
	actor.slide.contact_damage = 0.0

func headroom_and_cancellation() -> void:
	await begin_slide()
	await drive(13)
	var roof := box(Vector3(8,0.2,12),Vector3(actor.position.x,1.4,actor.position.z))
	await drive(1)
	actor.press_jump(false)
	await drive(2)
	check(actor.slide.active and actor.is_on_floor() and capsule_clear(),"A headroom-blocked jump leaves the ongoing slide intact instead of forcing an unsafe stand")
	actor.set_crouch(false)
	await drive(5)
	check(not actor.slide.active and actor.cover.crouched and capsule_clear(),"Uncrouching cancels slide but preserves a safe crouched capsule beneath a ceiling")
	var before: Vector3 = actor.position
	actor.press_jump(false)
	await drive(4)
	check(actor.is_on_floor() and actor.position.y-before.y<0.03 and actor.velocity.y<=0 and capsule_clear(),"A blocked crouched jump cannot expand or take off through overhead geometry")
	roof.free()
	await drive(20)
	check(not actor.cover.crouched and actor.cover._capsule.height>1.79,"The pending stand completes after overhead clearance returns")
	for roll_requested in [false,true]:
		await begin_slide()
		await drive(8)
		actor.press_jump(roll_requested)
		await drive(2)
		check(not actor.slide.active and not actor.cover.crouch_requested and not actor.is_on_floor(),"Successful %s cancels the slide and releases crouch" % ("roll" if roll_requested else "jump"))
		check(actor.roll.active==roll_requested,"Slide cancellation preserves the requested jump versus modifier-roll action")

func combat_and_lifecycle() -> void:
	await begin_slide()
	await drive(8)
	check(actor.combat.begin_draw(),"Grounded sliding still permits a bow draw")
	await drive(5)
	check(actor.slide.active and actor.rig.phase in ["DRAWING","HOLDING"],"Bow drawing coexists with continued slide motion")
	actor.combat.stop()
	actor.rig.set_weapon("sword")
	check(actor.combat.begin_melee(),"Grounded sliding still permits a sword swing")
	await drive(2)
	check(actor.slide.active and actor.rig.phase=="MELEE","Starting a grounded sword swing does not silently cancel the slide")
	actor.take_damage(1000.0,actor.slot+1)
	# A campaign body goes DOWN on a lethal blow, and going down is what clears
	# the slide; the finisher is the next blow that lands.
	check(actor.downed and actor.alive and not actor.slide.active and actor.rig.slide_progress<0.0,
		"Going down immediately clears physical and visible sliding")
	actor.take_damage(1.0,actor.slot+1)
	check(not actor.alive and not actor.slide.active and actor.rig.slide_progress<0.0,
		"A finisher leaves no slide behind either")
	actor.set_crouch(true)
	check(not actor.slide.active,"Dead crouch intent cannot restart sliding")
	actor.revive()
	check(actor.alive and not actor.slide.active and not actor.cover.crouch_requested and actor.rig.slide_progress<0.0,"Revive removes stale slide and crouch intent")
	await drive(25)
	var before: Vector3 = actor.position
	await drive(10)
	check(actor.position.distance_to(before)<0.02 and actor.cover._capsule.height>1.79,"Revived actors stand still without residual slide displacement")
	actor.rig.set_weapon("bow")
	await begin_slide()
	actor.revive()
	check(not actor.slide.active and actor.rig.slide_progress<0.0,"Direct revive of a living slider also resets its movement and pose")

# Freeze AI, not the collision shape or damage receiver. A slain spawn still
# leaves its normal last_hitter and emits its normal defeated signal.
func spawn_at(at: Vector3):
	var mob := Spawn.new()
	mob.configure({"form": 1, "seed": 31}, 1.0, 1.0, 1.0)
	mob.position = at
	scene.add_child(mob)
	mob.set_physics_process(false)
	return mob

func paid_slides(run_kit) -> void:
	await begin_slide()
	var mob = spawn_at(actor.position + Vector3.FORWARD)
	var full: float = mob.health
	await drive(48)
	check(mob.health == full, "A slide with no damage card crosses without a hit")
	check(run_kit.take_mod("damage_slide").ok, "First slide card acquired normally")
	await begin_slide()
	mob.position = actor.position + Vector3.FORWARD
	# A remote soul's movement frames are consumed on the host. Holding the
	# first frame must not advance the slide, and later overlaps must not tick.
	actor.frame_driven = true
	var start: Vector3 = actor.position
	await drive(2)
	check(actor.position.distance_to(start) < 0.02 and mob.health == full, "No contact from missing remote frames")
	for i in 48:
		actor.accept_network_input(Vector2.ZERO, false, 100 + i)
		await drive(1)
	check(actor.ack_seq == 147 and mob.health == full - 12 and mob.last_hitter == actor.slot,
		"Host spends exactly one 12-point contact on the remote soul's slot")
	actor.frame_driven = false
	actor.set_crouch(false)
	await drive(30, FORWARD, true)
	actor.set_crouch(true)
	check(actor.slide.active, "A fresh sprint-crouch starts a second slide without a revive")
	check(run_kit.take_mod("damage_slide").ok, "Second slide card acquired normally")
	mob.position = actor.position + Vector3.FORWARD
	var credited: Array[int] = []
	mob.defeated.connect(func(dead, _reward): credited.append(dead.last_hitter))
	await drive(30)
	check(not mob.alive and credited == [actor.slot], "New slide can kill the same body, once, with normal defeat credit")
	mob.free()

func swept_lane() -> void:
	await begin_slide()
	await drive(12) # The actual collider is now fully crouched.
	var start: Vector3 = actor.position
	var first = spawn_at(start + Vector3.FORWARD * 1.2)
	var second = spawn_at(start + Vector3.FORWARD * 2.7)
	var beyond = spawn_at(start + Vector3.FORWARD * 4.3)
	var shielded = spawn_at(start + Vector3.FORWARD * 4.04)
	var wide = spawn_at(start + Vector3(0.85, 0, -2.0))
	var upper = spawn_at(start + Vector3(0, 1.4, -2.0))
	var dead = spawn_at(start + Vector3.FORWARD * 1.6)
	dead.take_damage(100.0, 71)
	dead.collision_layer = 2 # Even a retained corpse collider is not a target.
	var party = Actor.new()
	party.authoritative = true
	party.position = start + Vector3.FORWARD * 1.4
	scene.add_child(party)
	var wall := box(Vector3(6, 3, 0.08), start + Vector3(0, 1.5, -3.9))
	var ceiling := box(Vector3(4, 0.10, 3), start + Vector3(0, 1.32, -2))
	var hp: float = second.health
	await physics_frame
	# Stress CCD with a five-metre tick. Use the real body integrator: collision
	# travel stops short of four metres and neither interior target overlaps
	# the starting or ending capsule. No direct damage callback in the fixture.
	var audio = root.get_node("Audio")
	audio.last_event = ""
	actor._integrate(DT, {"replace": Vector3.FORWARD * 300.0}, [actor])
	var travelled: float = start.z - actor.position.z
	check(travelled > 3.4 and travelled < 3.65, "High-speed body stops on the actual thin wall")
	check(first.health == hp - 24 and second.health == hp - 24, "Both interior contacts pay exactly two acquired stacks")
	check(audio.last_event == "body", "Paid capsule contact plays the low local body impact")
	check(beyond.health == hp and shielded.health == hp, "Neither truncated travel nor a hostile shell protruding through the wall can hit")
	check(wide.health == hp and upper.health == hp, "No inflated radius or vertical damage column above the crouched capsule")
	check(dead.last_hitter == 71 and party.health == party.max_health, "No payment against corpse or party")
	for obj in [first, second, beyond, shielded, wide, upper, dead, party, wall, ceiling]:
		obj.free()

func unpaid_controls(run_kit) -> void:
	await begin_slide()
	var start: Vector3 = actor.position
	var mob = spawn_at(start + Vector3.FORWARD * 0.8)
	actor.authoritative = false
	actor.predicting = true
	for i in 15:
		await physics_frame
		actor.update_input(Vector2.ZERO, false)
		actor.predicted_step(DT, [actor])
	check(start.z - actor.position.z > 1.0 and mob.health == mob.max_health,
		"Owning peer physically predicts the slide through the mob without damaging it")
	actor.predicting = false
	actor.authoritative = true
	# A real move last tick can leave a stale floor flag if a stage lifts the
	# body between inputs. Do not start a slide at the old floor's sprint speed.
	await relocate()
	await drive(24, FORWARD, true)
	actor.position.y += 3.0
	mob.position = actor.position
	actor.set_crouch(true)
	check(not actor.slide.active, "No startup in midair off stale ground contact")
	await drive(5, FORWARD, true, true)
	check(not actor.is_on_floor() and mob.health == mob.max_health, "An airborne crouch overlapping a mob never pays")
	await relocate()
	var wall := box(Vector3(4, 3, 0.10), actor.position + Vector3(0, 1.5, -1.5))
	await drive(30, FORWARD, true)
	mob.position = actor.position
	actor.set_crouch(true)
	await drive(4, FORWARD, true, true)
	check(not actor.slide.active and mob.health == mob.max_health, "Blocked sprint-crouch pays nothing even in overlap")
	wall.free()
	await begin_slide()
	mob.position = actor.position
	actor.reset_network_frames() # Same reset that detaches a spectator.
	await drive(3)
	check(not actor.slide.active and mob.health == mob.max_health, "Released body inherits no slide payment")
	await begin_slide()
	mob.position = actor.position
	run_kit.unbind()
	await drive(8)
	check(mob.health == mob.max_health, "Leaving the run discards the card even during a slide")
	mob.free()

func run() -> void:
	Engine.physics_ticks_per_second = 60
	scene = Node3D.new()
	root.add_child(scene)
	floor_body = box(Vector3(44,1,44),Vector3(0,-0.5,0))
	actor = Actor.new()
	actor.slot = 3 # Nonzero, and intentionally different from the driving peer.
	actor.authoritative = true
	scene.add_child(actor)
	actor.configure(7,"Slide regression",Vector3(0,0,6))
	actor.ability.roll_sample = func(): return 1.0
	actor.set_process(false)
	actor.rig.set_physics_process(false)
	await deceleration_and_pose()
	await steering()
	await eligibility()
	await wall_stop()
	await grade_and_lip()
	await fractional_clock()
	await headroom_and_cancellation()
	await combat_and_lifecycle()
	var run_kit := Run.new()
	run_kit.bind(actor, null, actor.peer_id, actor.slot + 1, "bow_long")
	await paid_slides(run_kit)
	await swept_lane()
	await unpaid_controls(run_kit)
	run_kit.free()
	print("RUNNING_SLIDE_REGRESSION checks=",checks," failures=",failures)
	scene.queue_free()
	await process_frame
	quit(0 if failures==0 else 1)
