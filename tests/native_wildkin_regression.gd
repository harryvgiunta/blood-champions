extends SceneTree
## Native art *and* controller contract, exercised through real 60 Hz movement,
## contact, release and replicated state. No network, random spawner or camera.
const Wildkin = preload("res://scripts/roguelite/bestiary_wildkin.gd")
const Arrow = preload("res://scripts/arrow.gd")
const DT := 1.0 / 60.0
const CASES := [["wolf", ""], ["cinder_devil", "claw"], ["cinder_devil", "dagger"],
	["cinder_devil", "sword"], ["cinder_devil", "bow"], ["hollow_warden", ""],
	["ossuary_stalker", ""], ["gallowsroot", ""]]

class Quarry extends CharacterBody3D:
	var alive := true
	var damage := 0.0
	func take_damage(amount: float, _source: int, _head := false) -> void:
		damage += amount

var failures := 0
var label := ""
var world := Node3D.new()
var quarry := Quarry.new()
var impact_times: Array[float] = []
var reward := -1
var remote_contacts := 0


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("%s: %s" % [label, message])


func shape(body: Node3D, size: Vector3, offset: Vector3) -> void:
	var box := BoxShape3D.new()
	box.size = size
	var collider := CollisionShape3D.new()
	collider.shape = box
	collider.position = offset
	body.add_child(collider)


func run() -> void:
	root.add_child(world)
	var floor_body := StaticBody3D.new()
	world.add_child(floor_body)
	shape(floor_body, Vector3(100, 1, 100), Vector3.DOWN * 0.5)
	quarry.collision_layer = 4
	quarry.collision_mask = 0
	world.add_child(quarry)
	shape(quarry, Vector3(1.1, 2.6, 1.1), Vector3.UP * 1.3)
	await physics_frame
	for row in CASES:
		await pair(str(row[0]), str(row[1]))
	world.free()
	print("NATIVE_WILDKIN_REGRESSION failures=%d" % failures)
	quit(1 if failures else 0)


func make(spec: Dictionary, remote: bool) -> Wildkin:
	var mob := Wildkin.new()
	mob.configure(spec)
	mob.safe_center = Vector3(1000, 0, 1000)
	mob.position = Vector3(0, 0.03, 2)
	world.add_child(mob)
	mob.set_physics_process(false)
	mob._visual.set_process(false)
	if remote:
		mob.mark_replica()
	return mob


func tick(mob: Wildkin) -> void:
	# Hold perception/decision cadence while ticking a real, already chosen
	# action. No double clock from the runner's rendering frame rate.
	mob._brain_frame = Engine.get_physics_frames()
	mob._sense_frame = Engine.get_physics_frames()
	mob._physics_process(DT)


func gait(actor: Wildkin, copy: Wildkin, info: Dictionary, size: float, direction: Vector3) -> void:
	var start := actor.position
	actor._move_intent = direction
	actor._move_speed = float(actor.profile.run_speed)
	for _i in 48:
		tick(actor)
	var travel := Vector3(actor._achieved_motion.x, 0.0, actor._achieved_motion.z)
	check(actor.is_on_floor() and (actor.position - start).dot(direction) > 0.30 and travel.dot(direction) > 0.0, "didn't achieve grounded travel %s" % direction)
	copy.apply_snapshot(actor.snapshot())
	for mob in [actor, copy]:
		var view = mob._visual
		var mode := "run" if travel.length() / size >= float(view._data.run_threshold) else "walk"
		var authored: Dictionary = info.clips.get(mode, info.clips.get("trot", {}))
		var rate := travel.length() * float(authored.duration) / (size * float(authored.stride))
		if direction == Vector3.BACK:
			rate = -rate
		check(view.get_clip_name() == authored.name and absf(float(view._player.speed_scale) - rate) < 0.025,
			"%s %s: %s @ %.4f; expected %s @ %.4f for %.3f m/s" % ["replica" if mob.replica else "host", direction, view.get_clip_name(), view._player.speed_scale, authored.name, rate, travel.length()])


func anatomy_spans(mob: Wildkin) -> Dictionary:
	# Unlike a standing height or an AABB, these rigid segments keep their
	# lengths when the jaw opens, a foot folds or the whole body rolls over.
	var skel: Skeleton3D = mob._visual._skeleton
	var tips := ["jaw", "front_toes_l", "hind_toes_r"] if mob.mob_id == "wolf" else ["jaw", "finger_l_2", "toe_r"]
	var spans := {}
	for tip: String in tips:
		var child := skel.find_bone(tip)
		var parent := skel.get_bone_parent(child) if child >= 0 else -1
		check(parent >= 0, "missing native landmark: " + tip)
		if parent >= 0:
			var a := skel.to_global(skel.get_bone_global_pose(parent).origin)
			var b := skel.to_global(skel.get_bone_global_pose(child).origin)
			spans[tip] = a.distance_to(b)
	return spans


func check_anatomy(mob: Wildkin, unit: Dictionary, size: float, phase: String) -> void:
	var spans := anatomy_spans(mob)
	for tip in spans:
		var expected := float(unit[tip]) * size
		check(expected > 0.01 and absf(spans[tip] - expected) < 0.003,
			"%s replica=%s %s span: %.4f m, expected %.4f m" % [phase, mob.replica, tip, spans[tip], expected])


func pair(species: String, arm: String) -> void:
	var spec := {"species":species, "weapon":arm}
	var actor := make(spec, false)
	var copy := make(spec, true)
	var visual = actor._visual
	var clipper: AnimationPlayer = visual._player
	var skeleton: Skeleton3D = visual._skeleton
	label = "%s/%s" % [species, arm]
	check(not visual.is_fitted() and clipper != null and skeleton != null, "not a native animated scene")
	if clipper == null or skeleton == null:
		actor.free()
		copy.free()
		return
	var path := str(visual._instance.scene_file_path)
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path.get_basename() + ".json"))
	check(path.ends_with("/ironwood_%s.glb" % species) and skeleton.get_bone_count() == int(info.bone_count), "wrong source or skeleton")
	for entry in info.clips.values():
		var name := str(entry.name)
		check(clipper.has_animation(name), "missing %s" % name)
		if clipper.has_animation(name):
			var clip := clipper.get_animation(name)
			check(absf(clip.length - float(entry.duration)) < 0.025 and (clip.loop_mode != Animation.LOOP_NONE) == bool(entry.loop), "clip contract %s" % name)
	var painted := false
	for mesh: MeshInstance3D in visual._instance.find_children("*", "MeshInstance3D", true, false):
		for surface in mesh.mesh.get_surface_count():
			var paint := mesh.get_active_material(surface) as StandardMaterial3D
			painted = painted or (paint != null and paint.albedo_texture != null)
	check(painted, "no authored texture bound")
	if arm not in ["", "claw"]:
		check(visual.held_item() == actor.held_weapon_id() and str(visual._hold.bone_name) == ("hand_l" if arm == "bow" else "hand_r"), "wrong catalog item or hand")
	actor.attacked.connect(func(body, amount, victim):
		impact_times.append(body._visual._player.current_animation_position)
		victim.take_damage(amount, 93))
	actor.defeated.connect(func(_body, gold): reward = gold)
	copy.attacked.connect(func(_body, _amount, _victim): remote_contacts += 1)
	copy.defeated.connect(func(_body, _gold): remote_contacts += 1)
	quarry.position = Vector3(0, 0, -10)
	await physics_frame
	actor.player = quarry
	actor._target = quarry
	var height := float(actor.profile.height)
	var unit_spans := anatomy_spans(actor)
	for rank in ["normal", "elite", "boss"]:
		label = "%s/%s/%s" % [species, arm, rank]
		var size := 1.0
		if rank != "normal":
			size = 1.30 if rank == "elite" else 1.50
			for mob in [actor, copy]:
				mob.apply_rank(rank == "boss")
		check(actor.scale.is_equal_approx(Vector3.ONE) and is_equal_approx(actor._collision.shape.height, height * size) and visual.scale.is_equal_approx(Vector3.ONE * size), "rank didn't scale shell and model separately")
		for mob in [actor, copy]: check_anatomy(mob, unit_spans, size, "living")
		actor.state = "CIRCLE"
		# The previous exchange leaves a live quarry in the lane and may leave
		# a retreating Cinder running its clip backwards. Test definite forward
		# and retreat travel, not the sign of a purely sideways hysteresis case.
		quarry.position = Vector3(20, 0, -20)
		await physics_frame
		actor.basis = Basis.IDENTITY
		actor._face_intent = Vector3.FORWARD
		actor.position = Vector3(0, 0.025, 2)
		actor.velocity = Vector3.ZERO
		gait(actor, copy, info, size, Vector3.FORWARD)
		gait(actor, copy, info, size, Vector3.BACK)
		actor._move_intent = Vector3.ZERO
		actor._move_speed = 0.0
		actor.velocity = Vector3.ZERO
		quarry.position = actor.position + Vector3.FORWARD * (9.0 if arm == "bow" else 1.55)
		actor.basis = Basis.IDENTITY
		await physics_frame
		var swings := 3 if species == "hollow_warden" else 1
		var seen := {}
		for _i in swings:
			actor._advance_senses(DT)
			actor._attack_cooldown = 0.0
			var offset := quarry.global_position - actor.global_position
			offset.y = 0.0
			actor._circle(DT, offset.length(), offset.normalized())
			check(actor.state == "WINDUP", "visible quarry didn't trigger a native attack")
			var entry: Dictionary = visual._attack_entry()
			var key := "shoot" if arm == "bow" else "attack"
			if actor._committed_attack in ["slash", "stab"]:
				key += "_" + actor._committed_attack
			check(entry.clip == info.clips[key].name and is_equal_approx(float(entry.impact), float(info.clips[key].impact)), "commit doesn't use its canonical clip/impact")
			copy.apply_snapshot(actor.snapshot())
			seen[entry.clip] = true
			exchange(actor, copy, entry, arm == "bow")
		check(seen.size() == swings, "missed authored attack from the warden exchange")
		# Direct gameplay damage may interrupt only on the authority. A real
		# stagger and the same packet must select the same native hit reaction.
		actor.stagger(0.4)
		tick(actor)
		copy.apply_snapshot(actor.snapshot())
		var stun_clip := visual.stagger_clip() as String
		if stun_clip.is_empty():
			stun_clip = str(info.clips.idle.name) # wolf braces; no fake hit take
		check(visual.get_clip_name() == stun_clip and copy._visual.get_clip_name() == stun_clip, "native stagger was not replayed")
		var hp := copy.health
		copy.take_damage(9999, 0)
		check(copy.health == hp and copy.alive, "replica accepted damage")
	actor._enter("CIRCLE")
	actor._advance_presentation()
	copy.apply_snapshot(actor.snapshot())
	actor.take_damage(1.0, 0)
	copy.apply_snapshot(actor.snapshot())
	for mob in [actor, copy]:
		var view = mob._visual
		view._animate(0.08)
		if info.clips.has("hit"):
			check(view.get_clip_name() == info.clips.hit.name and absf(view._player.current_animation_position - 0.08) < 0.005, "wound not sampled on native hit take")
		else:
			check(not is_zero_approx(view._lean.x), "wolf's planted recoil never moved")
	reward = -1
	actor.take_damage(9999, 0)
	copy.apply_snapshot(actor.snapshot())
	for mob in [actor, copy]:
		var view = mob._visual
		var duration := float(info.clips.death.duration)
		view._animate(duration * 0.5)
		check(view.get_clip_name() == info.clips.death.name and absf(float(view._player.current_animation_position) - duration * 0.5) < 0.025, "death not sampled before ragdoll")
		check_anatomy(mob, unit_spans, 1.50, "mid-collapse")
		view._animate(duration)
		check(view._death_held and view._skeleton.has_meta("corpse_ragdoll"), "no handoff of collapsed skeleton")
		check_anatomy(mob, unit_spans, 1.50, "limp handoff")
	# Physical bones must actually have driven the visible skeleton, not just
	# registered a simulator while the last keyed frame is still displayed.
	for _tick in 6: await physics_frame
	for mob in [actor, copy]: check_anatomy(mob, unit_spans, 1.50, "limp")
	check(reward == 0 and remote_contacts == 0, "practice death paid, or replica booked a contact")
	actor.free()
	copy.free()


func exchange(actor: Wildkin, copy: Wildkin, entry: Dictionary, ranged: bool) -> void:
	impact_times.clear()
	quarry.damage = 0.0
	var shots := actor.shots_fired
	var observed := false
	for _i in 150:
		tick(actor)
		if actor.state == "WINDUP":
			check(quarry.damage == 0.0 and actor.shots_fired == shots, "damage during tell")
		if not observed and (not impact_times.is_empty() or actor.shots_fired > shots):
			observed = true
			var sample: float = actor._visual._player.current_animation_position
			check(actor.state == "STRIKE" and absf(sample - float(entry.impact)) < 0.035, "contact missed the authored impact")
			copy.apply_snapshot(actor.snapshot())
			check(copy._visual.get_clip_name() == entry.clip and absf(float(copy._visual._player.current_animation_position) - sample) < 0.001, "wire replay drifted at impact")
			check_pose(actor, copy, str(entry.clip), sample)
			var p := copy.global_position
			for _j in 8:
				tick(copy)
			check(copy.global_position == p and copy.shots_fired == 0, "replica simulated host action")
		if actor.state == "CIRCLE":
			break
	check(observed, "no hit or loose")
	if ranged:
		check(impact_times.is_empty() and actor.shots_fired == shots + 1 and quarry.damage == 0.0, "release booked phantom or duplicate damage")
		for node in world.get_children():
			if node is Arrow:
				check(node.shooter == actor and node.has_meta("admin_practice"), "shaft lost practice attribution")
				for _i in 32:
					node._physics_process(DT)
				check(not node.flying and is_equal_approx(quarry.damage, actor._strike_damage()), "released shaft never hit its quarry")
				node.free()
	else:
		check(impact_times.size() == 1 and is_equal_approx(quarry.damage, actor._strike_damage()), "not exactly one ranked melee contact")


func check_pose(actor: Wildkin, copy: Wildkin, clip_name: String, time: float) -> void:
	# Compare with the imported rotation tracks, not another copy of the
	# runtime's correction. This catches a stable-looking but wrong bone basis.
	var visual = actor._visual
	var clip: Animation = visual._player.get_animation(clip_name)
	var samples := 0
	for track in clip.get_track_count():
		if clip.track_get_type(track) != Animation.TYPE_ROTATION_3D:
			continue
		var path := clip.track_get_path(track)
		if path.get_subname_count() != 1:
			continue
		var bone: int = visual._skeleton.find_bone(path.get_subname(0))
		if bone < 0:
			continue
		var q := clip.rotation_track_interpolate(track, time)
		for mob in [actor, copy]:
			var drawn: Quaternion = mob._visual._skeleton.get_bone_pose_rotation(bone)
			check(drawn.is_normalized() and absf(q.normalized().dot(drawn)) > 0.999, "native joint overwritten: %s" % path)
		samples += 1
	check(samples >= 3, "no independent authored bone samples")
