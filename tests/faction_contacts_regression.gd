extends SceneTree
## Skin-space contact probes on real constructors and the hand clock the mob drives.
## The measured positions are on the live skeleton/held model, not animation labels.
const Demon = preload("res://scripts/devil_mob.gd")
const Watcher = preload("res://scripts/warband/cage_watcher.gd")
const Caster = preload("res://scripts/warband/watcher_caster.gd")
const Bowman = preload("res://scripts/warband/watcher_archer.gd")
const Fire = preload("res://scripts/warband/demon_fire.gd")
const DT := 1.0 / 120.0
var failures := 0
var samples := 0
var field: Node3D

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func spawn(script: Script, species: String, slot: int = 0):
	var body = script.new()
	body.mob_id = species
	body.name = "ContactProbe"
	if body is Watcher:
		body.force_variant_index = slot
	field.add_child(body)
	body.set_physics_process(false)
	return body

func run() -> void:
	field = Node3D.new()
	root.add_child(field)
	for species: String in Watcher.SPECIES_IDS:
		var rows := Watcher.table_for(species)
		for i in rows.size():
			var mob = spawn(Watcher, species, i)
			check(mob.variant.name == rows[i].name, "wrong authored body for %s/%d" % [species, i])
			if i % 3 > 0: mob.apply_rank(i % 3 == 2)
			if species == Watcher.RUNT_ID and i == 0:
				mob.arm_off("shield_wood")
				check(is_instance_valid(mob._visual.rig.active_shield) and mob.has_shield_visual(), "sparse runt lacks its equipped board")
			if species == Watcher.WARDEN_ID and i == 1: mob.arm("sword_makeshift")
			var move := str(rows[i].swing)
			if move == "slash": move = "diagonal_left" if i % 2 == 0 else "diagonal_right"
			stroke(mob, mob._visual.rig, move)
			mob.free()
	for species: String in Demon.PROFILES:
		var mob = spawn(Demon, species)
		if species == "beast":
			beast(mob)
		else:
			for j in 3:
				if j > 0: mob.apply_rank(j == 2)
				stroke(mob, mob._visual._rig, ["overhead", "diagonal_left", "stab" if species == "spawn" else "diagonal_right"][j])
		mob.free()
	for role in [Caster, Bowman, Demon]:
		for rank in 3:
			channel(role, rank)
	await cover()
	field.free()
	print("FACTION_CONTACTS_REGRESSION samples=%d failures=%d" % [samples, failures])
	quit(1 if failures else 0)

## Ancestors exposed on a bad first sample: distinguish a shoulder carried
## away by its parent from an IK twist or a changing local joint position.
func entry_chain(rig) -> Dictionary:
	var out := {"yaw":rig.global_rotation.y, "model":rig._model.transform, "skel":rig.skeleton.global_position}
	for joint in ["pelvis", "spine_03", "clavicle_r", "upperarm_r", "lowerarm_r", "hand_r"]:
		var i := int(rig._bones[joint])
		var local: Transform3D = rig.skeleton.get_bone_pose(i)
		out[joint] = [rig._bone_world(i).origin, local.origin, local.basis.get_rotation_quaternion()]
	return out

func stroke(mob, rig, move: String) -> void:
	var visual = mob._visual
	var h := float(rig.body_scale())
	var label := "%s/%s/%.2f" % [mob.mob_id, move, h]
	visual.set_motion(Vector3.ZERO, true)
	visual.set_combat("CIRCLE", 0.0)
	visual.set_support_normal(Vector3(0.18, 1.0, 0.10).normalized())
	for i in 30: rig.advance_animation(DT)
	var initial: Dictionary = rig.get_joint_positions()
	var arm: float = initial.right_elbow.distance_to(initial.right_shoulder)
	var fore: float = initial.right_elbow.distance_to(initial.right_wrist)
	var tip: Vector3 = visual.strike_hand_position()
	var wrist: Vector3 = initial.right_wrist
	var wrist_rotation: Quaternion = rig.skeleton.get_bone_pose_rotation(rig._arms[1][2])
	var carry := entry_chain(rig)
	var head: Vector3 = visual.head_hitbox_center()
	var max_wrist := 0.0
	var max_tip := 0.0
	var max_roll := 0.0
	var head_travel := 0.0
	var sole_depth := 0.0
	var arm_error := 0.0
	var load_point := tip
	var impact_point := tip
	var elapsed := 0.0
	var windup := float(mob.profile.windup)
	var strike := float(mob.profile.strike)
	var recover := float(mob.profile.recover)
	var paid := windup + strike * 0.34
	mob.profile.pose_pitch = -0.18
	visual.set_attack(move)
	while elapsed <= windup + strike + recover:
		var state := "WINDUP" if elapsed < windup else ("STRIKE" if elapsed < windup + strike else "RECOVER")
		var clock := elapsed if state == "WINDUP" else (elapsed - windup if state == "STRIKE" else elapsed - windup - strike)
		visual.set_combat(state, clock)
		rig.advance_animation(DT)
		var joints: Dictionary = rig.get_joint_positions()
		var next: Vector3 = visual.strike_hand_position()
		var turn: Quaternion = rig.skeleton.get_bone_pose_rotation(rig._arms[1][2])
		if wrist.distance_to(joints.right_wrist)/h > 0.23 or next.distance_to(tip)/h > 0.48 or wrist_rotation.angle_to(turn) > PI*0.5:
			print("CONTACT_STEP ", label, " ", state, " t=", clock, " action=", rig._right_melee_time, " d=", Vector3(wrist.distance_to(joints.right_wrist)/h, next.distance_to(tip)/h, rad_to_deg(wrist_rotation.angle_to(turn))))
			if elapsed == 0.0:
				print("ENTRY_CHAIN ", label, " from=", carry, " to=", entry_chain(rig))
		max_tip = maxf(max_tip, next.distance_to(tip) / h)
		max_wrist = maxf(max_wrist, wrist.distance_to(joints.right_wrist) / h)
		max_roll = maxf(max_roll, wrist_rotation.angle_to(turn))
		arm_error = maxf(arm_error, absf(arm - joints.right_shoulder.distance_to(joints.right_elbow)) / h)
		arm_error = maxf(arm_error, absf(fore - joints.right_elbow.distance_to(joints.right_wrist)) / h)
		head_travel = maxf(head_travel, head.distance_to(visual.head_hitbox_center()) / h)
		sole_depth = minf(sole_depth, rig.sole_clearance() / h)
		if state == "WINDUP": load_point = next
		if elapsed >= paid and elapsed - paid < DT: impact_point = next
		tip = next
		wrist = joints.right_wrist
		wrist_rotation = turn
		elapsed += DT
		samples += 1
	check(arm_error < 0.008, "%s stretched a shoulder/forearm %.3f m" % [label, arm_error])
	check(max_wrist < 0.23 and max_tip < 0.48, "%s snapped in 8.3 ms: wrist %.3f tip %.3f" % [label,max_wrist,max_tip])
	check(max_roll < deg_to_rad(90), "%s local wrist flipped %.1f degrees" % [label,rad_to_deg(max_roll)])
	check(head_travel > 0.035, "%s only the arm moved (head %.3f m)" % [label,head_travel])
	check(sole_depth > -0.065, "%s sole went %.3f m through the support plane" % [label,sole_depth])
	check(impact_point.distance_to(load_point) / h > 0.12, "%s still at chamber on payment" % label)
	print("STROKE ", label, " wrist/edge/sole=", Vector3(max_wrist,max_tip,sole_depth), " wrist_deg=", rad_to_deg(max_roll))
	visual.set_combat("CIRCLE", 0.0)

func beast(mob) -> void:
	mob.apply_rank(true)
	var visual = mob._visual
	# Independently seek the actual shipped bite, not the sampler's answer.
	var take = visual.resident(visual.SCENES.beast).instantiate()
	field.add_child(take)
	var player := take.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var skeleton := take.find_child("Skeleton3D", true, false) as Skeleton3D
	var jaw := skeleton.find_bone("jaw")
	player.play("Beast_Attack", 0.0)
	player.seek(0.82, true)
	var expected := skeleton.get_bone_global_pose(jaw)
	visual.set_combat("WINDUP", 0.0)
	visual._animate(DT)
	visual.set_combat("STRIKE", float(mob.profile.strike) * 0.34)
	visual.refresh_strike_pose()
	var actual: Transform3D = visual._skeleton.get_bone_global_pose(jaw)
	check(actual.origin.distance_to(expected.origin) < 0.002 and actual.basis.get_rotation_quaternion().angle_to(expected.basis.get_rotation_quaternion()) < 0.005, "beast jaw did not reach authored bite on damage tick")
	var tooth: Vector3 = visual.strike_hand_position()
	var hinge: Vector3 = visual._skeleton.to_global(actual.origin)
	check(tooth.distance_to(hinge) > 0.28 * mob._rank_size, "beast impact came from jaw hinge or paw, not teeth")
	take.free()

func channel(role: Script, rank: int) -> void:
	var species := "gargoyle" if role == Demon else ("hollow_runt" if role == Bowman else "ossuary_stalker")
	var host = spawn(role, species)
	var guest = spawn(role, species)
	if rank > 0:
		for body in [host, guest]: body.apply_rank(rank == 2)
	guest.mark_replica()
	var rig = guest._visual._rig if role == Demon else guest._visual.rig
	var visual = guest._visual
	var line := Vector3(0.0, 0.30, -1.0).normalized()
	var tell := 0.85
	host.aim_elite_rite(line * 6.0 + Vector3.UP, tell)
	host.hold_elite_rite(true)
	var idle: Vector3 = rig._bone_world(rig._arms[0][2]).origin
	var packet: Dictionary = host.snapshot()
	packet.g = true
	packet.t = tell * 0.95 # no opening packet, 7 missing intervals
	guest.apply_snapshot(packet, 28)
	rig.advance_animation(DT)
	var signed_hand: Vector3 = rig._bone_world(rig._arms[0][2]).origin
	check(signed_hand.distance_to(idle) > 0.12 * rig.body_scale(), "%s late CAST left idle hand (rank %d, displacement %.3f m)" % [species, rank, signed_hand.distance_to(idle)])
	var stale := packet.duplicate()
	stale.s = "WINDUP"
	stale.t = 0.05
	guest.apply_snapshot(stale, 24)
	check(guest.state == "CAST" and not rig.is_melee(), species + " stale attack overrode a channel")
	if role == Bowman:
		host._bow_pitch = 0.30
		host._commit_attack("bow")
		host.state = "WINDUP"
		packet = host.snapshot()
		packet.g = true
		packet.t = host._windup_seconds() - DT
		guest.apply_snapshot(packet, 60)
		for i in 12:
			guest._physics_process(DT)
			rig.advance_animation(DT)
		var nock: Vector3 = rig.active_bow.get_nock_position()
		var miss := nock.distance_to(rig.string_hand.global_position) / float(rig.body_scale())
		var bow_dir: Vector3 = rig.active_bow.get_arrow_direction()
		check(miss < 0.055 and bow_dir.dot(line) > 0.98, "rank %d late draw: fingers miss nock %.3f, aim dot %.3f" % [rank,miss,bow_dir.dot(line)])
	host.free()
	guest.free()

func cover() -> void:
	var caster = spawn(Caster, "hollow_warden")
	caster.set_meta(&"admin_practice", true)
	caster.safe_center = Vector3(900, 0, 900)
	var target = spawn(Watcher, "ossuary_stalker")
	target.position.z = -2.0
	caster._target = target
	caster.targets.append(target)
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(5, 3, 0.2)
	shape.shape = box
	wall.add_child(shape)
	wall.position = Vector3(0, 1.0, -1.0)
	field.add_child(wall)
	await physics_frame
	await physics_frame
	var origin: Vector3 = caster.global_position
	var cone: Dictionary = Fire.spell("hellfire_breath")
	var life := float(target.health)
	Fire.breath(null, origin, Vector3.FORWARD, cone, caster)
	check(is_equal_approx(target.health, life), "practice breath crossed solid cover")
	wall.free()
	await physics_frame
	Fire.breath(null, origin, Vector3.FORWARD, cone, caster)
	check(target.health < life, "uncovered practice breath could not reach the target")
