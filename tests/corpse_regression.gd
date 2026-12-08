extends SceneTree
## Corpse regression: every mob kind keeps its corpse where it fell for the
## shared five-minute default instead of vanishing after a few seconds, falls
## under gravity, settles into a held pose, stops blocking collision, and still
## retires at its original size, and frees when the shared clock runs out.

var failures := 0
var checks := 0
## The whole regression is a handful of physics frames and about twelve seconds
## of waits; a scene that is still running well past that is stalled, not slow.
## The budget sits under the harness's kill so a stalled run fails here, on its
## own clock and with its own report, instead of being terminated by the runner
## with no failing check in the log.
const BUDGET_SECONDS := 60.0
## Rendered: Godot --path . --resolution 1280x720 --script res://tests/corpse_regression.gd -- --scale-gallery
## The same measured actors are photographed alive, falling and settled.
var gallery := false


## Measure two actual vertices weighted entirely to the same bind. Their world
## separation is independent of posture (unlike a whole-body vertical AABB).
## Sample inside skeleton_updated: between frames Godot restores the unmodified
## animation pose, which would conceal a scale bug in the falling skin.
class SkinMeasure:
	var sk: Skeleton3D
	var part: MeshInstance3D
	var bone := -1
	var span := Vector3.ZERO
	var live := 0.0
	var max_error := 0.0
	var frames := 0

	func attach(body: Node3D) -> void:
		sk = preload("res://scripts/corpse_physics.gd").skeleton_in(body)
		if sk == null:
			return
		for mesh: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
			if not mesh.is_visible_in_tree() or not preload("res://scripts/severed_head.gd").skins_to(mesh, sk):
				continue
			for surface in mesh.mesh.get_surface_count():
				var data := mesh.mesh.surface_get_arrays(surface)
				if data.is_empty() or data[Mesh.ARRAY_BONES] == null:
					continue
				var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
				var binds: PackedInt32Array = data[Mesh.ARRAY_BONES]
				var weights: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS]
				var lanes := binds.size() / points.size()
				var first := {}
				for i in range(0, points.size(), 4):
					var j := i * lanes
					if weights[j] < 0.99999:
						continue
					var bind := binds[j]
					if not first.has(bind):
						first[bind] = points[i]
						continue
					var delta: Vector3 = points[i] - first[bind]
					var axis := mesh.skin.get_bind_pose(bind).basis * delta
					var name_key := mesh.skin.get_bind_name(bind)
					var id := sk.find_bone(name_key) if not name_key.is_empty() else mesh.skin.get_bind_bone(bind)
					if id < 0:
						continue
					var length_m := (sk.global_basis * sk.get_bone_global_pose(id).basis * axis).length()
					if length_m > live:
						part = mesh
						bone = id
						span = axis
						live = length_m
		if bone >= 0:
			sk.skeleton_updated.connect(sample)

	func relative_error() -> float:
		if bone < 0 or not part.is_visible_in_tree():
			return INF
		var actual := (sk.global_basis * sk.get_bone_global_pose(bone).basis * span).length()
		return absf(actual / live - 1.0)

	func sample() -> void:
		if sk.has_meta("corpse_ragdoll"):
			max_error = maxf(max_error, relative_error())
			frames += 1


func _setup_gallery(stage: Node3D) -> void:
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 12.0
	camera.position = Vector3(2.0, 12.0, 21.0)
	stage.add_child(camera)
	camera.look_at(Vector3(1.5, 1.0, 2.0))
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55.0, 20.0, 0.0)
	sun.shadow_enabled = true
	stage.add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60.0, 60.0)
	ground.mesh = plane
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.32, 0.32, 0.32)
	ground.material_override = material
	stage.add_child(ground)


func _photo(phase_name: String) -> void:
	await RenderingServer.frame_post_draw
	var folder := ProjectSettings.globalize_path("res://.runtime/corpse-scale")
	DirAccess.make_dir_recursive_absolute(folder)
	var image := root.get_texture().get_image()
	check(image != null and image.save_png(folder.path_join(phase_name + ".png")) == OK,
		"Writes the " + phase_name + " scale fixture")


func _initialize() -> void:
	call_deferred("run")


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("CORPSE_FAIL  ", message)


func pause(seconds: float) -> void:
	await create_timer(seconds).timeout


func run() -> void:
	var watchdog := create_timer(BUDGET_SECONDS)
	watchdog.timeout.connect(_on_watchdog)
	await _check_loose_piece_sweeps()
	if OS.get_cmdline_user_args().has("--loose-piece-sweeps"):
		print("LOOSE_PIECE_SWEEPS checks=%d failures=%d" % [checks, failures])
		quit(0 if failures == 0 else 1)
		return
	var CorpseHold = load("res://scripts/corpse_hold.gd")
	var CorpsePhysics = load("res://scripts/corpse_physics.gd")
	var ImpactRules = load("res://scripts/impact_rules.gd")
	var Mob = load("res://scripts/devil_mob.gd")
	var ForestMob = load("res://scripts/forest_mob.gd")
	var CageWatcher = load("res://scripts/warband/cage_watcher.gd")

	check(is_equal_approx(CorpseHold.SECONDS, 300.0),
		"A corpse lies in the world for five minutes by default")

	# Attack-style force: a right diagonal sends the victim left across the
	# blade travel, its mirror sends it right, overhead pushes away and an
	# arrow keeps its flight direction.
	var forward := Vector3(0.0, 0.0, -1.0)
	var right := forward.cross(Vector3.UP)
	var contact := Vector3.ZERO + forward * 1.5
	var right_cut: Vector3 = ImpactRules.melee_force(Vector3.ZERO, forward, right,
		contact, "diagonal_right", 1.0)
	var left_cut: Vector3 = ImpactRules.melee_force(Vector3.ZERO, forward, right,
		contact, "diagonal_left", -1.0)
	var overhead: Vector3 = ImpactRules.melee_force(Vector3.ZERO, forward, right,
		contact, "overhead", 1.0)
	var arrow: Vector3 = ImpactRules.projectile_force(Vector3(1.0, 0.0, 0.0))
	check(right_cut.dot(right) < -0.5,
		"A right-hand diagonal shoves the victim left across the swing")
	check(left_cut.dot(right) > 0.5,
		"A left-hand diagonal shoves the victim right across the swing")
	check(overhead.dot(forward) > 0.8,
		"An overhead shoves the victim away from the attacker")
	check(arrow.length() > 0.1 and arrow.normalized().x > 0.9,
		"A projectile keeps its travel direction as the corpse force")

	var fixture := Node3D.new()
	fixture.name = "CorpseFixture"
	root.add_child(fixture)
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	floor_body.collision_mask = 0
	var floor_shape := CollisionShape3D.new()
	var floor_box := BoxShape3D.new()
	floor_box.size = Vector3(60.0, 1.0, 60.0)
	floor_shape.shape = floor_box
	floor_shape.position = Vector3(0.0, -0.5, 0.0)
	floor_body.add_child(floor_shape)
	fixture.add_child(floor_body)
	await physics_frame
	gallery = OS.get_cmdline_user_args().has("--scale-gallery")
	if gallery:
		_setup_gallery(fixture)

	var pack = Mob.new()
	pack.mob_id = "hell_goat"
	var spawn = Mob.new()
	spawn.mob_id = "spawn"
	var succubus = Mob.new()
	succubus.mob_id = "succubus"
	var beast = Mob.new()
	beast.mob_id = "beast"
	var watcher = ForestMob.new()
	watcher.mob_id = "hollow_warden"
	var runt = CageWatcher.new()
	runt.mob_id = "hollow_runt"
	runt.force_variant_index = 1
	var boss = CageWatcher.new()
	boss.mob_id = "gallowsroot"
	var clone := preload("res://scripts/ranger_clone.gd").new()
	pack.note_impact(Vector3(1.0, 0.0, 0.0))
	var corpses := [
		["Hellish goat man", pack, Vector3(-6.0, 0.12, 0.0)],
		["Spawn", spawn, Vector3(0.0, 0.12, 0.0)],
		["Succubus", succubus, Vector3(3.0, 0.12, 0.0)],
		["Beast", beast, Vector3(6.0, 0.12, 0.0)],
		["Hollow warden", watcher, Vector3(9.0, 0.12, 0.0)],
		["Runt", runt, Vector3(-4.0, 0.12, 4.0)],
		["Boss watcher", boss, Vector3(0.0, 0.12, 4.0)],
		["Elite clone", clone, Vector3(4.0, 0.12, 4.0)],
	]
	for entry in corpses:
		var body = entry[1]
		body.position = entry[2]
		fixture.add_child(body)
	clone.configure(1, 3, true, "scene")
	boss.apply_rank(true)
	beast.apply_rank(false)
	clone.apply_rank(false)
	await physics_frame
	await physics_frame
	if gallery:
		await _photo("alive")
	# A photo resumes after draw, whereas physics_frame fires at the *start*
	# of a step. Start every kill on the physics clock so one complete step
	# flushes its deferred collision changes before they are asserted.
	await physics_frame
	var probes: Array[SkinMeasure] = []

	for entry in corpses:
		var label := str(entry[0])
		var body = entry[1]
		check(body.alive, label + " starts alive")
		var probe := SkinMeasure.new()
		probe.attach(body._body)
		check(probe.live > 0.025, label + " supplies a measurable patch of visible skin")
		probes.append(probe)
		body.take_damage(99999.0, 0, false)
		await physics_frame
		check(not body.alive, label + " dies")
		check(body.collision_layer == 0, label + " corpse stops colliding")
		check(body.collision_mask == 1, label + " corpse still catches the world floor")
		check(CorpsePhysics.is_limp(body._body), label + " hands its live rig to the ragdoll")
		check((body as Node3D).scale.is_equal_approx(Vector3.ONE),
			label + " corpse root keeps its scale while it is held")
		if body == pack:
			var goat_sim := pack._visual.find_child("CorpseRagdoll", true, false) as PhysicalBoneSimulator3D
			var goat_pelvis_body: PhysicalBone3D = null
			if goat_sim != null:
				for child in goat_sim.get_children():
					if child is PhysicalBone3D \
							and str((child as PhysicalBone3D).bone_name).to_lower() == "pelvis":
						goat_pelvis_body = child as PhysicalBone3D
			check(goat_pelvis_body != null
					and (goat_pelvis_body.linear_velocity.x > 0.05
						or goat_pelvis_body.angular_velocity.z < -0.05),
				"A killing blow's force drives the corpse along its direction")
	if gallery:
		await pause(0.18)
		await _photo("falling")
	# Rigged mobs hand their skeleton to the shared ragdoll.
	check(CorpsePhysics.is_limp(watcher._visual), "A watcher corpse is a physical ragdoll")
	var watcher_sim := watcher._visual.find_child("CorpseRagdoll", true, false) as PhysicalBoneSimulator3D
	var watcher_bones := watcher_sim.get_child_count() if watcher_sim != null else 0
	check(watcher_bones >= 10, "The watcher ragdoll builds its driven bone chain")
	# The goat is no longer an animal on the imported skeleton he shipped with:
	# he wears a fitted skin on the warband's own rig, so his corpse has to hang
	# on the ranger's 65 bones and fall as the shared ragdoll a ranger's does.
	var goat_skeleton := pack._visual.find_child("Skeleton3D", true, false) as Skeleton3D
	var goat_bones := -1 if goat_skeleton == null else goat_skeleton.get_bone_count()
	check(goat_bones == 65,
		"The goat corpse stands on the warband's own 65-bone rig (%d)" % goat_bones)
	check(CorpsePhysics.is_limp(pack._visual),
		"A fitted skin's corpse is a limp ragdoll like a ranger's")
	if watcher_bones > 0:
		var first_bone := watcher_sim.get_child(0) as PhysicalBone3D
		check(first_bone != null and first_bone.collision_layer == 0 and first_bone.collision_mask == 1,
			"Corpse bones stop blocking fighters while still colliding with the world")

	# The authored poses are held, not reset by a fake delete.
	check(pack._visual.is_dead(), "A fitted devil enters its corpse ragdoll")
	check(watcher._visual.is_dead(), "A watcher enters its corpse ragdoll")

	# The root still catches the world even when the fitted rig dies in midair.
	var falling = Mob.new()
	falling.mob_id = "hell_goat"
	falling.position = Vector3(-9.0, 5.0, 0.0)
	fixture.add_child(falling)
	await physics_frame
	await physics_frame
	falling.take_damage(99999.0, 0, false)
	await pause(1.6)
	check(falling.global_position.y < 0.6 and falling.is_on_floor(),
		"A fitted devil killed in the air settles on the floor")

	# --- A killing arrow takes the head with it. ---
	var spared = Mob.new()
	spared.mob_id = "hell_goat"
	spared.position = Vector3(-12.0, 0.12, 0.0)
	fixture.add_child(spared)
	var plain = Mob.new()
	plain.mob_id = "hell_goat"
	plain.position = Vector3(-15.0, 0.12, 0.0)
	fixture.add_child(plain)
	var cut = Mob.new()
	cut.mob_id = "hell_goat"
	cut.position = Vector3(-18.0, 0.12, 0.0)
	fixture.add_child(cut)
	var beheaded_replica = Mob.new()
	beheaded_replica.mob_id = "hell_goat"
	beheaded_replica.position = Vector3(-24.0, 0.12, 0.0)
	beheaded_replica.mark_replica()
	fixture.add_child(beheaded_replica)
	await physics_frame
	await physics_frame

	spared.note_arrow_headshot(Vector3(0.0, 0.0, -45.0), 5.0)
	spared.take_damage(5.0, 0, true)
	check(spared.alive, "A headshot that does not kill leaves the head on the body")
	spared.take_damage(999.0, 0, false)
	check(spared._visual.find_child("SeveredHead", true, false) == null,
		"A headshot a body survived is never spent on a later kill")

	plain.take_damage(999.0, 0, false)
	check(plain._visual.find_child("SeveredHead", true, false) == null,
		"A body kill leaves the head on the corpse")
	var plain_skeleton := plain._visual.find_child("Skeleton3D", true, false) as Skeleton3D
	var plain_head := _head_bone(plain_skeleton)
	check(plain_head >= 0 and plain_skeleton.get_bone_pose(plain_head).basis.get_scale().x > 0.5,
		"An untouched head bone keeps its volume")

	# The real thing: a live arrow at the head, the blow kills, the head goes.
	var Arrow = load("res://scripts/arrow.gd")
	var aim: Vector3 = cut.head_hitbox_center()
	var facing: Vector3 = aim - cut.global_position
	facing.y = 0.0
	facing = facing.normalized()
	var shot: Node3D = Arrow.new()
	fixture.add_child(shot)
	var excluded: Array[RID] = []
	shot.launch(aim + facing * 0.9, -facing, 32.0, 60.0, excluded)
	await pause(0.3)
	var cut_skeleton := cut._visual.find_child("Skeleton3D", true, false) as Skeleton3D
	var cut_head := _head_bone(cut_skeleton)
	check(not cut.alive, "The killing headshot kills the body")
	check(cut_head >= 0 and cut_skeleton.get_bone_pose(cut_head).basis.get_scale().x < 0.05,
		"The corpse keeps a head bone with no volume left")
	check(cut_head >= 0 and cut_skeleton.get_bone_parent(cut_head) >= 0,
		"The stump stays jointed on the neck instead of flying with the head")
	var flight = cut._visual.find_child("SeveredHead", true, false)
	check(flight != null, "A killing headshot throws a head into the world")
	if flight != null:
		var piece := flight.find_child("GorePiece", true, false) as MeshInstance3D
		check(piece != null and piece.mesh != null
				and piece.mesh.get_surface_count() > 0
				and _vertices(piece.mesh) > 0,
			"The thrown piece is a mesh of its own, carrying the rig's surfaces")
		check(flight.get_child_count() == 2,
			"The arrow that killed it leaves the body with the head")
	await pause(1.2)
	if flight != null and is_instance_valid(flight):
		check((flight as Node3D).global_position.distance_to(cut.global_position) > 0.6,
			"The thrown head travels clear of the corpse")
		check((flight as Node3D).global_position.y < 0.9,
			"The thrown head comes down to the ground")
	await pause(1.4)
	if flight != null and is_instance_valid(flight):
		check(not flight.is_physics_processing(),
			"A head that has come to rest stops being simulated")

	# Replay the actual lethal arrow's cause, rather than hand-building a packet
	# which could keep passing after the authority stopped sending the sever.
	beheaded_replica.apply_snapshot(cut.snapshot(), 1)
	check(not beheaded_replica.alive, "A replica dies from the death snapshot")
	check(beheaded_replica._visual.find_child("SeveredHead", true, false) != null,
		"A replica throws the head its death snapshot names")


	# --- every rig family loses the head that flew -------------------------
	# The stump is only believable if the corpse draws nothing where the head was:
	# each species poses its own skeleton, and one that wrote the head back after
	# the sever would leave a face on the corpse with a head in the air beside it.
	var rest := []
	var slots := ["succubus", "spawn", "beast", "gargoyle"]
	for index in slots.size():
		var body = Mob.new()
		body.mob_id = slots[index]
		rest.append([slots[index], body, Vector3(-24.0, 0.12, 10.0 + 3.0 * index)])
	var forest_species := ["hollow_warden", "ossuary_stalker", "gallowsroot"]
	for index in forest_species.size():
		var species: String = forest_species[index]
		var body = ForestMob.new()
		body.mob_id = species
		rest.append([species, body, Vector3(-21.0, 0.12, 10.0 + 3.0 * index)])
	var watcher_body = CageWatcher.new()
	watcher_body.mob_id = "hollow_warden"
	rest.append(["cage_watcher", watcher_body, Vector3(-24.0, 0.12, 28.0)])
	for entry in rest:
		entry[1].position = entry[2]
		fixture.add_child(entry[1])
	await physics_frame
	await physics_frame
	for entry in rest:
		entry[1].note_arrow_headshot(Vector3(0.0, 0.0, -45.0), 200.0)
		entry[1].take_damage(200.0, 0, true)
	await physics_frame
	await physics_frame
	for entry in rest:
		var label := str(entry[0])
		var visual: Node3D = entry[1]._visual
		var skeleton := visual.find_child("Skeleton3D", true, false) as Skeleton3D
		var head := _head_bone(skeleton)
		check(not entry[1].alive, label + " dies to the arrow")
		check(head >= 0 and skeleton.get_bone_pose(head).basis.get_scale().x < 0.05,
			label + " corpse keeps no head where the head was")
		check(visual.find_child("SeveredHead", true, false) != null,
			label + " threw the head into the world")

	# --- a two-handed overhead takes the body in two ----------------------
	# `SeveredBody`: the bones above the cut own the piece, the corpse keeps its
	# lower half, the guts spill under the cut, and the piece lands beside it.
	var cleaved = Mob.new()
	cleaved.mob_id = "hell_goat"
	cleaved.position = Vector3(-18.0, 0.12, 12.0)
	fixture.add_child(cleaved)
	var cleaved_warden = ForestMob.new()
	cleaved_warden.mob_id = "hollow_warden"
	cleaved_warden.position = Vector3(-18.0, 0.12, 18.0)
	fixture.add_child(cleaved_warden)
	var stabbed = Mob.new()
	stabbed.mob_id = "hell_goat"
	stabbed.position = Vector3(-18.0, 0.12, 24.0)
	fixture.add_child(stabbed)
	var bisected = Mob.new()
	bisected.mob_id = "hell_goat"
	bisected.position = Vector3(-12.0, 0.12, 12.0)
	fixture.add_child(bisected)
	var low_cut = Mob.new()
	low_cut.mob_id = "spawn"
	low_cut.position = Vector3(-12.0, 0.12, 18.0)
	fixture.add_child(low_cut)
	await physics_frame
	await physics_frame
	cleaved.note_cleave(Vector3(0.0, 0.0, -1.0))
	cleaved.take_damage(999.0, 0, false)
	cleaved_warden.note_cleave(Vector3(0.0, 0.0, -1.0))
	cleaved_warden.take_damage(999.0, 0, false)
	stabbed.take_damage(999.0, 0, false)
	bisected.note_cleave(Vector3(0.0, 0.0, -1.0), "vertical")
	bisected.take_damage(999.0, 0, false)
	check(bisected._visual.find_child("HeldCutPose", true, false) != null,
		"Overhead contact immediately freezes the lethal body")
	low_cut.note_cleave(Vector3(0.0, 0.0, -1.0), "vertical")
	low_cut.take_damage(999.0, 0, false)
	await physics_frame
	await physics_frame
	# A synthetic physics tick needn't take a real tick's worth of CPU time.
	# Observe the same worker publication as the renderer, with a wall deadline.
	var deadline := Time.get_ticks_msec() + 2000
	while bisected._visual.find_child("HeldCutPose", true, false) != null and Time.get_ticks_msec() < deadline:
		await process_frame
	var cleaved_skeleton := cleaved._visual.find_child("Skeleton3D", true, false) as Skeleton3D
	var collapsed := 0
	var solid := 0
	for index in (cleaved_skeleton.get_bone_count() if cleaved_skeleton != null else 0):
		if cleaved_skeleton.get_bone_pose(index).basis.get_scale().x < 0.05:
			collapsed += 1
		else:
			solid += 1
	var holder = cleaved._visual.find_child("SplitBody", true, false)
	var piece := holder.find_child("GorePiece", true, false) as MeshInstance3D \
		if holder != null else null
	check(not cleaved.alive, "The two-handed chop kills the body")
	check(holder != null and piece != null and piece.mesh != null
			and piece.mesh.get_surface_count() > 0,
		"A two-handed overhead takes the upper body off as a piece")
	check(collapsed > 0 and solid > 0,
		"The corpse keeps its lower half and loses the bones above the cut")
	check(cleaved._visual.find_child("Entrails", true, false) != null,
		"The guts spill on the floor under the cut")
	check(stabbed._visual.find_child("SplitBody", true, false) == null,
		"A blow that is not a two-handed overhead does not split the body")
	check(cleaved_warden._visual.find_child("SplitBody", true, false) != null,
		"A side chop also splits an upright warden on its native forest rig")
	var halves_holder = bisected._visual.find_child("SplitBody", true, false)
	# Two arms, each carrying its own half and the meat its cut face is made of.
	var halves: int = halves_holder.get_child_count() if halves_holder != null else 0
	var halves_drawn := 0
	if halves_holder != null:
		for arm in halves_holder.get_children():
			if arm.find_child("GoreHalf", true, false) != null \
					and arm.find_child("CutFace", true, false) != null:
				halves_drawn += 1
	check(halves == 2 and halves_drawn == 2,
		"An overhead slices the body into two halves, each with its cut face")
	# A half is a half: the two pieces carry the body once between them, no half
	# carries the whole posed mesh, and the blade's plane is the only place the
	# two of them meet.
	var half_vertices: Array = []
	var first_side := {}
	var shared := {}
	if halves_holder != null:
		for arm in halves_holder.get_children():
			var arm_piece := arm.find_child("GoreHalf", true, false) as MeshInstance3D
			var total := 0
			if arm_piece != null and arm_piece.mesh != null:
				for surface in arm_piece.mesh.get_surface_count():
					var arrays := arm_piece.mesh.surface_get_arrays(surface)
					if arrays.is_empty():
						continue
					var points = arrays[Mesh.ARRAY_VERTEX]
					if points == null:
						continue
					total += points.size()
					for vertex in points.size():
						var point: Vector3 = points[vertex]
						var key := _quantized(point)
						if half_vertices.is_empty():
							first_side[key] = point
						elif first_side.has(key):
							shared[key] = point
			half_vertices.append(total)
	var body_vertices := 0
	for node in bisected._visual.find_children("*", "MeshInstance3D", true, false):
		var drawn := node as MeshInstance3D
		if drawn.mesh == null or drawn.has_meta("blood_stain"):
			continue
		var split := false
		var parent := drawn.get_parent()
		while parent != null:
			if str(parent.name) == "SplitBody":
				split = true
				break
			parent = parent.get_parent()
		if split:
			continue
		body_vertices += _vertices(drawn.mesh)
	check(half_vertices.size() == 2 and body_vertices > 0
			and int(half_vertices[0]) < body_vertices
			and int(half_vertices[1]) < body_vertices,
		"Each half carries its own side of the cut, not the whole posed body")
	check(shared.size() >= 3 and _coplanar(shared.values()),
		"The two halves meet only along the blade's plane")
	check(bisected._visual.find_child("BodyStump", true, false) == null,
		"A sliced body is replaced by its halves instead of keeping a stump")
	check(not low_cut.alive and low_cut._visual.find_child("SplitBody", true, false) == null,
		"The low-slung spawn dies but has too little height to bisect")
	await pause(0.9)
	if holder != null and is_instance_valid(holder):
		check((holder as Node3D).global_position.y < 1.2,
			"The upper body comes down to the floor")

	# The old four-second corpse is the exact behavior this replaces: every
	# body must still be lying there well past it.
	await pause(5.2)
	for entry in corpses:
		var label := str(entry[0])
		var body = entry[1]
		check(is_instance_valid(body) and not body.is_queued_for_deletion(),
			label + " corpse is still lying there after five seconds")
		check(is_instance_valid(body) and body.is_inside_tree(),
			label + " corpse stays in the scene instead of being unparented")
		check(is_instance_valid(body) and body.collision_layer == 0,
			label + " corpse never re-enables collision")
	if gallery:
		await _photo("settled")
	for index in probes.size():
		var probe := probes[index]
		var label := str(corpses[index][0])
		check(probe.frames > 1 and probe.max_error < 0.02,
			"%s falling skin: %.1f%% size change (%d final poses)" % [label, 100.0 * probe.max_error, probe.frames])
		check(is_instance_valid(probe.sk) and probe.sk.has_meta("corpse_limp_pose") and probe.relative_error() < 0.02,
			label + " settled skin has the same dimensions as in life")
	# The ragdoll retires after settling and leaves its baked pose in place.
	var goat_visual: Node3D = pack._visual if is_instance_valid(pack) else null
	check(is_instance_valid(goat_visual) and not CorpsePhysics.is_limp(goat_visual),
		"The fitted goat ragdoll retires after settling")
	var goat_head_world := _bone_world(goat_visual, "Head")
	var goat_pelvis_world := _bone_world(goat_visual, "pelvis")
	check(goat_head_world.y < 0.6 and goat_pelvis_world.y < 0.6,
		"The goat corpse lies on the ground")
	var goat_spread := Vector2(goat_head_world.x - goat_pelvis_world.x,
		goat_head_world.z - goat_pelvis_world.z).length()
	check(goat_spread > 0.35,
		"The goat torso topples as one body instead of melting in place")

	await pause(0.4)
	var held_head := _bone_world(goat_visual, "Head")
	check(held_head.distance_to(goat_head_world) < 0.05, "The settled limp pose is held for the corpse lifetime")

	# Check every last visible frame, not just the intact root at removal.
	var retiring := probes.back() as SkinMeasure
	CorpseHold.hold(clone, 0.15)
	var retire_error := 0.0
	while is_instance_valid(clone):
		retire_error = maxf(retire_error, retiring.relative_error())
		await process_frame
	check(retire_error < 0.02, "Retiring an elite keeps the skin intact until removal")
	check(not is_instance_valid(clone), "The short hold frees the actual fallen mob")
	check(is_instance_valid(fixture), "The fixture survives its own corpse tear-down")

	fixture.queue_free()
	await process_frame
	print("CORPSE_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)


## An isolated world patch: no kill, rig, ragdoll or random launch needed to
## exercise the same active motion used by a real cut. All measurements are in
## metres against real colliders, including a path whose *center* misses.
func _check_loose_piece_sweeps() -> void:
	var patch := Node3D.new()
	root.add_child(patch)
	var at := Vector3(100, 10, 0)
	_loose_box(patch, at, Vector3(0.04, 3, 1))
	_loose_box(patch, at + Vector3(0, 0, 3), Vector3(0.04, 3, 1), 2)
	var floor_top := at + Vector3(5, 0, 0)
	_loose_box(patch, floor_top - Vector3.UP * 0.02, Vector3(6, 0.04, 4))
	var slope := _loose_box(patch, at + Vector3(0, 0, 8), Vector3(12, 0.1, 3))
	slope.rotation.z = deg_to_rad(15.0)
	var normal := slope.global_basis.y
	var surface := slope.global_position + normal * 0.05
	await physics_frame
	await physics_frame

	var fast := Vector3.RIGHT * 150.0 # 2.5 m/tick across a 4 cm wall
	var wall = _loose_head(patch, at - Vector3.RIGHT, fast)
	wall._physics_process(1.0 / 60.0)
	check(wall.global_position.x < at.x - 0.18 and wall._motion.velocity.x < 0.0
			and absf(wall._motion.velocity.x) < fast.x * 0.5,
		"The full flight segment catches a thin wall and sheds normal speed")
	var graze = _loose_head(patch, at + Vector3(-1, 0, 0.60), fast)
	graze._physics_process(1.0 / 60.0)
	check(graze._motion.velocity.z > 0.1,
		"The finite radius catches a wall edge outside the center line")
	var ignored = _loose_head(patch, at + Vector3(-1, 0, 3), fast)
	ignored._physics_process(1.0 / 60.0)
	check(ignored.global_position.x > at.x + 1.0, "Loose pieces pass through the combat layer")
	var drop = _loose_head(patch, floor_top + Vector3.UP, Vector3.DOWN * 150.0)
	drop._physics_process(1.0 / 60.0)
	check(drop.global_position.y >= floor_top.y + 0.18 and drop._motion.velocity.y > 0.0,
		"A fast fall cannot cross a thin raised floor")
	var parked = _loose_head(patch, floor_top + Vector3(0, 0.22, 1), Vector3.ZERO)

	var start := surface + normal * 0.202
	var roller = _loose_head(patch, start, Vector3.ZERO)
	for tick in 60:
		if not roller.is_physics_processing():
			break
		roller._physics_process(1.0 / 60.0)
	var rolled: Vector3 = roller.global_position
	check(roller.is_physics_processing() and rolled.x < start.x - 0.45
			and absf(normal.dot(rolled - surface) - 0.2) < 0.025,
		"Released from rest on a 15 degree slope, the sphere follows it downhill at its radius")

	# No ground within the old placement ray: the turn must keep falling
	# until the raised slab supports the actual tipped extent.
	var torso := Node3D.new()
	patch.add_child(torso)
	torso.global_position = floor_top + Vector3.UP * 5.0
	var piece := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.5, 1.6, 0.4)
	piece.mesh = mesh
	torso.add_child(piece)
	var body_script := preload("res://scripts/severed_body.gd")
	body_script._fall(torso, torso.global_transform, piece, Vector3.RIGHT, 82.0, 0.0, 0.0,
		Vector3(-0.25, -0.8, 0.2))
	for tick in 75:
		await physics_frame
	var height := torso.global_position.y - floor_top.y
	check(height > 0.35 and height < 0.46 and torso.global_basis.y.x > 0.9,
		"An airborne body piece finishes its turn on the real slab rather than an invented floor")
	check(torso.get_child_count(true) == torso.get_child_count(),
		"The settled body piece has retired its sweep proxy")
	check(not parked.is_physics_processing() and absf(parked.global_position.y - floor_top.y - 0.2) < 0.02,
		"A sphere stops querying once supported and quiet on the raised slab")
	patch.free()
	check(not is_instance_valid(roller) and not is_instance_valid(torso),
		"Tearing down the scene frees both moving and settled loose pieces")


func _loose_head(patch: Node3D, at: Vector3, speed: Vector3):
	var head := preload("res://scripts/severed_head.gd").new()
	patch.add_child(head)
	head.setup(patch, Vector3.RIGHT, Transform3D(Basis.IDENTITY, at), Transform3D.IDENTITY,
		0.2, null, -1, null, 10.0)
	head._motion.velocity = speed
	return head


func _loose_box(patch: Node3D, at: Vector3, size: Vector3, layer := 1) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	collider.shape = box
	body.add_child(collider)
	patch.add_child(body)
	body.global_position = at
	return body


## The vertex count of a mesh, on any `Mesh`. Godot 3's `surface_get_array_len`
## is gone in Godot 4 and was never on a primitive (`CylinderMesh`, `TorusMesh`):
## the one answer every `Mesh` gives is `surface_get_arrays`, whose
## `Mesh.ARRAY_VERTEX` is the count. A surface that answers no vertex array -
## an unset mesh, a proxy with nothing drawn - counts as none instead of
## erroring the check it is read in.
func _vertices(mesh: Mesh) -> int:
	if mesh == null:
		return 0
	var total := 0
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		if arrays.is_empty():
			continue
		var points = arrays[Mesh.ARRAY_VERTEX]
		if points is PackedVector3Array:
			total += (points as PackedVector3Array).size()
	return total


## The deforming head bone of a rig, the same rule `SeveredHead` uses: the outer
## bone wins where a rig carries an empty `head` helper under `Head`.
func _head_bone(skeleton: Skeleton3D) -> int:
	if skeleton == null:
		return -1
	var found := -1
	for index in skeleton.get_bone_count():
		if skeleton.get_bone_name(index).to_lower() != "head":
			continue
		if found < 0:
			found = index
			continue
		var parent := skeleton.get_bone_parent(found)
		while parent >= 0:
			if parent == index:
				found = index
				break
			parent = skeleton.get_bone_parent(parent)
	return found


func _bone_world(visual: Node3D, bone_name: String) -> Vector3:
	if not is_instance_valid(visual):
		return Vector3.INF
	var skeleton := visual.find_child("Skeleton3D", true, false) as Skeleton3D
	if skeleton == null:
		return Vector3.INF
	var bone := skeleton.find_bone(bone_name)
	if bone < 0:
		return Vector3.INF
	return skeleton.get_global_transform() * skeleton.get_bone_global_pose(bone).origin


## A corner of a piece, quantised to a tenth of a millimetre: two halves that
## wrote the same corner of the body are found as one.
func _quantized(point: Vector3) -> Vector3i:
	return Vector3i(roundi(point.x * 10000.0), roundi(point.y * 10000.0),
		roundi(point.z * 10000.0))


## True when every point lies in one plane: the two halves of one body only share
## a corner where the blade's plane went through it.
func _coplanar(points: Array) -> bool:
	var first: Vector3 = points[0]
	var second := Vector3.ZERO
	var spread := false
	for index in range(1, points.size()):
		var other: Vector3 = points[index]
		if other.distance_to(first) > 0.001:
			second = other
			spread = true
			break
	if not spread:
		return true
	var normal := Vector3.ZERO
	for index in range(1, points.size()):
		var other: Vector3 = points[index]
		var cross := (second - first).cross(other - first)
		if cross.length_squared() > 0.000001:
			normal = cross.normalized()
			break
	if normal == Vector3.ZERO:
		return true
	for point in points:
		var at: Vector3 = point
		if absf(normal.dot(at - first)) > 0.002:
			return false
	return true


func _on_watchdog() -> void:
	# A run that never reached its own `quit` is a failure, and it says so on its
	# own clock: the harness's kill leaves no failing check behind, only a hang.
	check(false, "The corpse regression reaches its own finish inside its budget")
	print("CORPSE_REGRESSION checks=%d failures=%d watchdog=stalled"
		% [checks, failures])
	quit(1)
