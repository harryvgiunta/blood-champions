extends SceneTree
## Lethal contact cost with live devils already in the world (no spawn clock).
## Run each route in a fresh process for a cold first death (not a cold spawn):
## Godot --path . --resolution 640x360 --script res://tests/lethal_contact_probe.gd -- overhead
## Other routes: head, horizontal, ordinary (fitted goat), ordinary-beast (native
## rig, the run's other devil ragdoll path). No --headless: use real mesh storage.
## --budget-ms gates the whole same-frame contact (including both burst kills)
## and each subsequent active gameplay frame of the overhead, not vsync or the
## time spent inspecting geometry. Run at real speed, without --fixed-fps.
## --title-ready presses the shipping Play button via tools/replay_entry.gd and
## keeps that world active. Set BC_LETHAL_PROFILE to the disposable APPDATA
## directory (packed run: BC_LETHAL_ENTRY may name an external copy of the helper).

const Mob = preload("res://scripts/devil_mob.gd")
const Actor = preload("res://scripts/warband/warband_body.gd")
const Arrow = preload("res://scripts/arrow.gd")
const Head = preload("res://scripts/severed_head.gd")
const Perf = preload("res://scripts/perf_probe.gd")
const Blood = preload("res://scripts/blood_fx.gd")
const CAUSE := {"ordinary": 0, "ordinary-beast": 0, "head": 1, "horizontal": 2, "overhead": 3}
var failures := 0
var budget_ms := 0.0
signal after_idle
const FIRST_RELEASE := 0.12
const SECOND_RELEASE := 0.19
const FOLLOW_SECONDS := 5.1 # Includes the 0.63 s turn, rest and ragdoll retirement.


# Open at the FIRST physics/idle signal of the displayed frame. Leave it open
# across catch-up ticks, deferred calls, idle publication and tween processing.
# Close before rendering/presenting; a blocking script/worker wait is paid work.
class FrameWatch extends Node:
	signal late_idle
	signal boundary(sim: float)
	var recording := false
	var sim := 0.0
	var started := 0
	var excluded := 0
	var peak := 0
	var peak_sim := 0.0
	var frames := 0
	var last_draw := 0
	var blank_primitives := 0
	var witness: SubViewport
	var living_image: Image
	var peak_draw_interval := 0

	func _ready() -> void:
		process_priority = 2147483647
		get_tree().physics_frame.connect(_begin_physics)
		get_tree().process_frame.connect(_begin)
		RenderingServer.frame_pre_draw.connect(_end)

	func _begin() -> void:
		if recording and started == 0:
			started = Time.get_ticks_usec()

	func _begin_physics() -> void:
		if recording:
			# Observe the preceding completed tick even when several land before
			# a draw. Exclude the observer, never the work between two ticks.
			var at := Time.get_ticks_usec()
			boundary.emit(sim)
			if started != 0:
				excluded += Time.get_ticks_usec() - at
			_begin()

	func _physics_process(delta: float) -> void:
		if recording:
			sim += delta

	func _process(_delta: float) -> void:
		late_idle.emit()

	func _end() -> void:
		if not recording:
			return
		var now := Time.get_ticks_usec()
		if last_draw != 0:
			peak_draw_interval = maxi(peak_draw_interval, now - last_draw)
		last_draw = now
		if started != 0:
			var paid := now - started - excluded
			if paid > peak:
				peak = paid
				peak_sim = sim
			frames += 1
		started = 0
		excluded = 0
		boundary.emit(sim)


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var title_ready := args.has("--title-ready")
	if title_ready:
		args.remove_at(args.find("--title-ready"))
	if args.size() == 3 and args[1] == "--budget-ms" and args[2].is_valid_float():
		budget_ms = args[2].to_float()
	if args.is_empty() or not CAUSE.has(args[0]) or DisplayServer.get_name() == "headless" \
			or (args.size() != 1 and not (is_finite(budget_ms) and budget_ms > 0.0)):
		push_error("Use a renderer and pass -- head|overhead|horizontal|ordinary|ordinary-beast [--budget-ms N]")
		quit(2)
		return
	if args[0] == "overhead" and OS.get_cmdline_args().has("--fixed-fps"):
		push_error("Overhead requires real-time rendered frames, not accelerated synthetic physics")
		quit(2)
		return
	var world := Node3D.new()
	if title_ready:
		var profile := OS.get_environment("BC_LETHAL_PROFILE").replace("\\", "/").simplify_path()
		var user_dir := OS.get_user_data_dir().replace("\\", "/").simplify_path()
		if profile.is_empty() or not user_dir.to_lower().begins_with(profile.to_lower() + "/"):
			push_error("--title-ready requires an isolated BC_LETHAL_PROFILE matching the engine's user data root")
			quit(2)
			return
		root.get_node("PlayerState").save_path = profile.path_join("purse.json")
		root.get_node("Warband").save_path = profile.path_join("band.json")
		root.get_node("Roguelite").save_path = profile.path_join("run.json")
		var helper := OS.get_environment("BC_LETHAL_ENTRY")
		var entry_script := load("res://tools/replay_entry.gd" if helper.is_empty() else helper)
		if entry_script == null:
			quit(2)
			return
		var entry: Dictionary = await entry_script.play(self)
		if entry.is_empty():
			push_error("Real Play button did not deliver the seated host")
			quit(1)
			return
		var game = entry.world
		game.add_child(world)
		var host: Node3D = game.controller.body_for_peer(1)
		# An isolated level floor above the occupied court: real current scene,
		# field, world simulation, renderer and UI; no hidden town or dummy mob.
		world.global_position = host.global_position + Vector3(-5, 8, -10)
		print("LETHAL_PLAY entry_us=", entry.usec, " draws=", entry.draws)
	else:
		root.add_child(world)
		current_scene = world
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.position = Vector3(2, 2, 4)
	camera.look_at(world.to_global(Vector3(0, 1, -1.5)))
	camera.make_current()
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20, 1, 20)
	shape.shape = box
	ground.position.y = -0.5
	ground.add_child(shape)
	world.add_child(ground)
	Blood.prewarm() # The world loads the shared palette, not a wound or corpse.
	print("LETHAL_CONTACT title_ready=", title_ready)
	print("LETHAL_CONTACT renderer=", RenderingServer.get_current_rendering_method(),
		" device=", RenderingServer.get_video_adapter_name())
	await batch(world, args[0], "first", 1)
	if args[0] == "overhead":
		# Tear down a submitted but unpublished pair; the next batch loads
		# replacement actors, and follows them all the way through settlement.
		await batch(world, args[0], "unload", 2)
	await batch(world, args[0], "repeat", 1)
	await batch(world, args[0], "burst", 2)
	if args[0] == "overhead":
		await batch(world, args[0], "isolated-draw", 1)
	world.queue_free()
	await process_frame
	if title_ready:
		root.get_node("GameFlow").leave_warband()
	print("LETHAL_CONTACT_PROBE failures=", failures)
	quit(0 if failures == 0 else 1)


func batch(world: Node3D, route: String, sample: String, count: int) -> void:
	var stage := Node3D.new()
	world.add_child(stage)
	var mobs: Array[Mob] = []
	var shafts: Array[Arrow] = []
	var fighter: Actor
	var swing := {}
	var watch: FrameWatch
	if route == "overhead" or sample == "first":
		watch = FrameWatch.new()
		world.add_child(watch) # Outlives the pending stage during the unload sample.
	if route in ["overhead", "horizontal"]:
		fighter = Actor.new()
		fighter.authoritative = true
		stage.add_child(fighter)
		fighter.configure(1, "Blade", Vector3.ZERO)
		fighter.ability.roll_sample = func(): return 1.0
		fighter.rig.set_weapon("sword")
		fighter.rig.set_sword(2)
		fighter.combat.set_aim(stage.to_global(Vector3(0, 1.2, -2)))
	for i in count:
		var mob := Mob.new()
		mob.mob_id = "beast" if route == "ordinary-beast" else "hell_goat"
		mob.position = Vector3((i - (count - 1) * 0.5) * 1.15, 0, -1.5)
		if route == "overhead":
			mob.rotation.y = 0.39 if i == 0 else -0.51
		stage.add_child(mob)
		mobs.append(mob)
		mob.health = 1.0 # All hits are lethal, even a reduced blow.
		mob.set_physics_process(false) # No AI moving the target during setup.
	await RenderingServer.frame_post_draw
	# A fresh CharacterBody needs a completed physics tick to enter the space's
	# broadphase. A draw can have happened before the first physics step.
	await physics_frame
	await physics_frame
	if sample == "first" and watch != null:
		# Measure the paid world with the same living actors and camera, like the
		# numbered-cast replay. No contact, corpse, stain or capture is prebuilt.
		watch.recording = true
		while watch.sim < 2.5:
			await RenderingServer.frame_post_draw
		print("LETHAL_IDLE peak_active_us=", watch.peak, " peak_draw_interval_us=", watch.peak_draw_interval)
		watch.recording = false
		watch.sim = 0.0
		watch.peak = 0
		watch.peak_sim = 0.0
		watch.frames = 0
		watch.last_draw = 0
		watch.peak_draw_interval = 0
	if sample == "isolated-draw":
		var camera := root.get_camera_3d()
		watch.witness = SubViewport.new()
		watch.witness.size = Vector2i(192, 192)
		watch.witness.transparent_bg = true
		watch.witness.world_3d = camera.get_world_3d()
		watch.witness.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		watch.add_child(watch.witness)
		var observer := Camera3D.new()
		observer.cull_mask = 1 << 19
		watch.witness.add_child(observer)
		observer.global_transform = camera.global_transform
		observer.look_at(mobs[0].global_position + Vector3.UP * float(mobs[0].profile.height) * 0.55)
		observer.fov = 30.0 # Resolve the silhouette, not a few dozen pixels.
		await RenderingServer.frame_post_draw
		watch.blank_primitives = watch.witness.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
		# Give this extra camera a normal live rig BEFORE its contact. Otherwise
		# the first corpse draw also allocates a previously blank court viewport's
		# lighting/shadow state, which no in-game kill does. Never prime a cut.
		for mob in mobs:
			# Only the differential-image specimen: compare two draws of the same
			# live pose, not consecutive samples of a moving idle clip. First,
			# repeat and same-tick pair above use normal animation throughout.
			mob._visual.process_mode = Node.PROCESS_MODE_DISABLED
			for body: MeshInstance3D in mob._visual.find_children("*", "MeshInstance3D", true, false):
				if body.is_visible_in_tree():
					body.layers |= 1 << 19
		for frame in 3:
			await RenderingServer.frame_post_draw
		check(watch.witness.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME) > watch.blank_primitives,
			"Witness camera didn't draw the living actor before the kill")
		watch.living_image = watch.witness.get_texture().get_image()
	if watch != null:
		# Last idle callback: no intervening gameplay tick can replace the held
		# body before its contact draw. The kills themselves are still contiguous.
		await watch.late_idle
		call_deferred("emit_signal", &"after_idle")
		await after_idle
	if sample == "isolated-draw":
		for mob in mobs:
			mob._visual.process_mode = Node.PROCESS_MODE_INHERIT
	if fighter != null:
		var variant := "overhead" if route == "overhead" else "diagonal_right"
		check(fighter.combat.begin_melee("right", variant), "Greatsword failed to start " + variant)
		swing = fighter.combat._swing_state("right")
	elif route == "head":
		for mob in mobs:
			var aim := mob.head_hitbox_center()
			# Aim through the real capsule, not over its crown if the standing
			# animation has put the head centre above it. Stay in the logical band.
			aim.y = minf(aim.y, mob.global_position.y + float(mob.profile.height) - 0.01)
			var out := aim - mob.global_position
			out.y = 0
			out = out.normalized() if out.length_squared() > 0.0001 else Vector3.FORWARD
			var shot := Arrow.new()
			stage.add_child(shot)
			var excluded: Array[RID] = []
			var axis := Vector3(mob.global_position.x, aim.y, mob.global_position.z)
			shot.launch(axis + out * 1.0, -out, 90.0, 24.0, excluded)
			shafts.append(shot)
	for mob in mobs:
		check(mob.alive and mob.health > 0, "Victim was not alive before " + sample)
	var originals: Array[Array] = []
	if route == "overhead" and sample != "unload":
		for mob in mobs:
			originals.append(capture_live(mob))
	Perf.enabled = true
	Perf.reset()
	var start := Time.get_ticks_usec()
	for i in count: # No frame, spawn, assertion or mesh inspection between kills.
		var mob := mobs[i]
		if route == "head":
			shafts[i]._physics_process(1.0 / 60.0) # One real authoritative ray sweep.
		elif fighter != null:
			# Start at the paid contact, not windup or finding a victim. State is the
			# one the equipped rig emitted; never call note_cleave or split directly.
			fighter.combat._resolve_melee_contact("right", swing, mob, mob.get_aim_position(), false)
		else:
			mob.take_damage(24.0, 0, false)
	var sync_us := Time.get_ticks_usec() - start
	var scopes := {}
	for row in Perf.rows():
		if row.name in ["mob.dead", "corpse.limp"] or str(row.name).begins_with("sever."):
			scopes[row.name] = int(scopes.get(row.name, 0)) + int(row.total_us)
	Perf.enabled = false
	var killed := 0
	for mob in mobs:
		verify(mob, route)
		if not mob.alive and mob.health == 0:
			killed += 1
	print("LETHAL_CONTACT route=%s sample=%s kills=%d sync_us=%d death_us=%d limp_us=%d" %
		[route, sample, killed, sync_us, scopes.get("mob.dead", -1), scopes.get("corpse.limp", -1)])
	if scopes.has("sever.extract"):
		print("LETHAL_EXTRACTION_US ", scopes)
	if budget_ms > 0.0:
		check(sync_us <= budget_ms * 1000.0, "%s %s: %.3f ms exceeds %.3f ms contact budget (%d kills)" %
			[route, sample, sync_us / 1000.0, budget_ms, killed])
	if sample == "unload":
		var old: WeakRef = weakref(stage)
		for mob in mobs:
			var split: Node = mob._visual.find_child("SplitBody", true, false)
			check(drawn(split, "HeldCutPose"), "Unload must start before the requested cut is published")
		var release := Time.get_ticks_usec()
		stage.free()
		var free_us := Time.get_ticks_usec() - release
		print("LETHAL_UNLOAD_US ", free_us)
		check(old.get_ref() == null, "Pending stage survived unload")
		check(budget_ms <= 0 or free_us <= budget_ms * 1000.0, "Pending stage unload exceeded budget")
		watch.recording = true
		watch._begin()
		while watch.sim < FIRST_RELEASE + SECOND_RELEASE:
			await RenderingServer.frame_post_draw
		finish_clock(watch, sample)
		watch.queue_free()
		return
	if route == "overhead":
		await follow_overhead(watch, mobs, originals, sample)
		watch.queue_free()
	elif watch != null:
		# The same first paid frame without any vertical worker publication.
		watch.recording = true
		watch._begin()
		while watch.sim < 0.5:
			await RenderingServer.frame_post_draw
		finish_clock(watch, sample)
		watch.queue_free()
	else:
		await RenderingServer.frame_post_draw
	# Keep the first specimen's resources resident for the repeated actors.
	stage.hide()
	stage.process_mode = Node.PROCESS_MODE_DISABLED
	await process_frame


func drawn(parent: Node, pattern: String) -> bool:
	if parent == null:
		return false
	if pattern == "HeldCutPose":
		var pose := parent.get_node_or_null(pattern) as Node3D
		if pose == null or not pose.is_visible_in_tree():
			return false
		for layer: MeshInstance3D in pose.get_children():
			if layer.is_visible_in_tree() and layer.mesh != null and layer.mesh.get_surface_count() > 0:
				return true
		return false
	var mesh := parent.find_child(pattern, true, false) as MeshInstance3D
	return mesh != null and mesh.is_visible_in_tree() and mesh.mesh != null \
		and mesh.mesh.get_surface_count() > 0 and mesh.get_aabb().size.length() > 0.01


func verify(mob: Mob, route: String) -> void:
	var visual: Node3D = mob._visual
	check(not mob.alive and mob.health == 0 and mob.state == "DEAD", route + " didn't kill the devil")
	check(int(mob.snapshot().k.w) == CAUSE[route], route + " didn't pay the expected network death cause")
	var sim := visual.find_child("CorpseRagdoll", true, false) as PhysicalBoneSimulator3D
	check(sim != null and sim.is_simulating_physics() and sim.get_child_count() > 0, route + " didn't start the ragdoll")
	var skull := visual.find_child("SeveredHead", true, false)
	var split := visual.find_child("SplitBody", true, false)
	check((skull != null) == (route == "head") and (split != null) == (route in ["overhead", "horizontal"]),
		route + " produced the wrong corpse")
	var skeleton := visual.find_child("Skeleton3D", true, false) as Skeleton3D
	var head := Head.head_bone(skeleton)
	if route == "head":
		check(drawn(skull, "GorePiece") and skull.find_child("ArrowTip", true, false) != null
			and head >= 0 and skeleton.get_bone_pose(head).basis.get_scale().x < 0.05, "Missing thrown head, shaft or stump")
	elif route == "horizontal":
		check(drawn(split, "GorePiece") and visual.find_child("BodyStump", true, false) != null,
			"Side chop didn't leave the upper piece and lower stump")
	elif route == "overhead":
		check(drawn(split, "HeldCutPose"), "Overhead didn't draw the lethal pose synchronously")
	else:
		check(head >= 0 and skeleton.get_bone_pose(head).basis.get_scale().x > 0.5,
			"Ordinary corpse didn't retain its head")


# Snapshot only cheap CPU state while the victim is alive. Keep references to
# the original imported surfaces; first read back their vertices AFTER all the
# paid frames, not here (which could prime the very renderer path under test).
func capture_live(mob: Mob) -> Array:
	var surfaces := []
	for part: MeshInstance3D in mob._visual.find_children("*", "MeshInstance3D", true, false):
		if not part.is_visible_in_tree() or part.mesh == null or part.has_meta("blood_stain"):
			continue
		var sk := part.get_node_or_null(part.skeleton) as Skeleton3D
		if sk == null and part.skin != null:
			continue
		var poses: Array[Transform3D] = []
		for bind in (part.skin.get_bind_count() if part.skin != null else 0):
			var name_key := part.skin.get_bind_name(bind)
			var bone := sk.find_bone(name_key) if not name_key.is_empty() else part.skin.get_bind_bone(bind)
			if bone < 0:
				poses.append(Transform3D.IDENTITY)
			else:
				poses.append(sk.get_bone_global_pose(bone) * part.skin.get_bind_pose(bind))
		for s in part.mesh.get_surface_count():
			surfaces.append({"part": part, "mesh": part.mesh, "s": s, "mat": part.get_active_material(s),
				"world": sk.global_transform if part.skin != null else part.global_transform, "poses": poses})
	check(not surfaces.is_empty(), "No original visible fitted skin to compare")
	return surfaces


## After all timed draws, reconstruct every corner twice: from the live actor
## sampled just before contact, and from the actual RID matrices of the held
## render instances. The latter also gives the exact box the sweep must use.
func check_pose(originals: Array, trace: OverheadTrace) -> void:
	var bounds := AABB(Vector3.INF, Vector3.ZERO)
	var claimed := {}
	for surface: Dictionary in trace.draws:
		var data: Array = surface.mesh.surface_get_arrays(surface.s)
		var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		var poses: Array = surface.poses
		var source := {}
		for j in originals.size():
			var row: Dictionary = originals[j]
			if row.mesh == surface.mesh and row.s == surface.s and row.mat == surface.mat and not claimed.has(j) \
					and row.world.is_equal_approx(surface.world):
				source = row
				claimed[j] = true
				break
		check(not source.is_empty(), "Held layer %s:%d %s at %s doesn't match original mesh/transform/material" % [surface.mesh.resource_name, surface.s, surface.mat, surface.world])
		if source.is_empty():
			return
		var match_pose := true
		var samples := PackedVector3Array()
		var inverse := trace.frame.affine_inverse()
		var lanes: int = data[Mesh.ARRAY_BONES].size() / points.size() if not poses.is_empty() else 0
		for i in points.size():
			var p := Vector3.ZERO if lanes else points[i]
			var expected := p
			for k in range(i * lanes, (i + 1) * lanes):
				var bind: int = data[Mesh.ARRAY_BONES][k]
				var w: float = data[Mesh.ARRAY_WEIGHTS][k]
				p += (poses[bind] * points[i]) * w
				expected += (source.poses[bind] * points[i]) * w
			var local: Vector3 = inverse * (surface.world * p)
			match_pose = match_pose and (trace.frame * local).distance_to(source.world * expected) < 0.002
			bounds = AABB(local, Vector3.ZERO) if bounds.position == Vector3.INF else bounds.expand(local)
			samples.append(local)
		trace.posed.append(samples)
		check(match_pose, "Frozen RID did not draw the original vertex positions")
	check(claimed.size() == originals.size(), "Original layers missing from frozen renderer")
	check(bounds.position.distance_to(trace.bounds.position) < 0.002 and bounds.end.distance_to(trace.bounds.end) < 0.002,
		"Temporary sweep does not use the exact posed bounds")


class OverheadTrace:
	var source_index := 0
	var split: Node3D
	var held: Node3D
	var draws: Array[Dictionary] = []
	var posed: Array[PackedVector3Array] = []
	var bounds: AABB
	var frame: Transform3D
	var materials: Array[Material] = []
	var pieces: Array[MeshInstance3D] = []
	var caps: Array[MeshInstance3D] = []
	var settled: Array[Transform3D] = []
	var published_at := -1.0
	var error := ""
	var first_draw := true

	func mesh_changed() -> void:
		error = "captured snapshot was mutated after contact"

	func observe(sim: float) -> void:
		if not error.is_empty():
			return
		if not is_instance_valid(split) or not split.is_visible_in_tree():
			error = "split holder vanished"
			return
		if first_draw:
			first_draw = false
			if not is_instance_valid(held) or not held.is_visible_in_tree():
				error = "snapshot did not survive to the actual contact draw"
				return
		if is_instance_valid(held) and held.is_visible_in_tree():
			if sim >= FIRST_RELEASE or split.get_child_count() != 1 or held.get_child_count() == 0:
				error = "held mesh late, changed or overlapping pieces"
			return
		if split.get_child_count() != 2:
			error = "gap or extra body during handoff"
			return
		if pieces.is_empty():
			if sim >= FIRST_RELEASE + 1.0 / Engine.physics_ticks_per_second:
				error = "no capped pair at first release tick"
				return
			published_at = sim
			for arm in split.get_children():
				var half := arm.find_child("GoreHalf", true, false) as MeshInstance3D
				var cap := arm.find_child("CutFace", true, false) as MeshInstance3D
				if half == null or cap == null or not half.is_ancestor_of(cap) \
						or arm.find_children("*", "MeshInstance3D", true, false).size() != 2:
					error = "not two individually capped halves"
					return
				pieces.append(half)
				caps.append(cap)
		var tilted := 0
		for i in 2:
			for part: MeshInstance3D in [pieces[i], caps[i]]:
				if not is_instance_valid(part) or not part.is_visible_in_tree() or part.mesh == null \
						or part.mesh.get_surface_count() == 0 or part.get_aabb().size.length() < 0.01:
					error = "a half or its cut face vanished"
					return
			var pose := pieces[i].global_transform
			var angle := pose.basis.y.angle_to(frame.basis.y)
			if angle > 0.001:
				tilted += 1
			if sim >= 1.1 and angle < deg_to_rad(70.0):
				error = "released half did not fall over"
			if sim >= FOLLOW_SECONDS - 0.25:
				if settled.size() == i:
					settled.append(pose)
				elif not settled[i].is_equal_approx(pose):
					error = "half did not settle on the floor"
		# Check actual motion, not that a tween containing two delays exists.
		# Sample either side of each release; allow one fixed step for dispatch.
		var step := 1.0 / Engine.physics_ticks_per_second
		if (sim < FIRST_RELEASE and tilted != 0) or (sim < SECOND_RELEASE and tilted > 1) \
				or (sim > FIRST_RELEASE + 2 * step and sim < SECOND_RELEASE and tilted != 1) \
				or (sim > SECOND_RELEASE + 2 * step and tilted != 2):
			error = "incorrect stagger (%d tilted at %.3f s)" % [tilted, sim]


func follow_overhead(watch: FrameWatch, mobs: Array[Mob], originals: Array[Array], sample: String) -> void:
	var traces: Array[OverheadTrace] = []
	var camera := root.get_camera_3d()
	for i in mobs.size():
		var trace := OverheadTrace.new()
		trace.source_index = i
		trace.split = mobs[i]._visual.find_child("SplitBody", true, false) as Node3D
		if trace.split != null:
			trace.held = trace.split.get_node_or_null("HeldCutPose") as Node3D
		if trace.held == null or not drawn(trace.split, "HeldCutPose"):
			check(false, "Missing directly held contact mesh: " + sample)
			continue
		trace.frame = trace.held.global_transform
		trace.bounds = trace.held.get("local_bounds")
		for layer: MeshInstance3D in trace.held.get_children():
			var rid: RID = layer.get("palette_rid")
			var poses: Array[Transform3D] = []
			if rid.is_valid():
				for b in RenderingServer.skeleton_get_bone_count(rid):
					poses.append(RenderingServer.skeleton_bone_get_transform(rid, b))
			if not layer.mesh.changed.is_connected(trace.mesh_changed):
				layer.mesh.changed.connect(trace.mesh_changed)
			for s in layer.mesh.get_surface_count():
				trace.materials.append(layer.get_active_material(s))
				trace.draws.append({"mesh":layer.mesh, "s":s, "world":layer.global_transform,
					"poses":poses, "mat":layer.get_active_material(s)})
		check(camera.is_position_in_frustum(trace.frame * trace.bounds.get_center()),
			"Contact pose not in camera")
		for row: Dictionary in originals[i]:
			check(not row.part.is_visible_in_tree(), "Original body still visible behind held mesh")
		if sample == "isolated-draw":
			# A separate real draw with ONLY this instance on the camera layer:
			# node visibility alone cannot prove the renderer submitted triangles.
			for layer: MeshInstance3D in trace.held.get_children():
				layer.layers |= 1 << 19
		traces.append(trace)
		watch.boundary.connect(trace.observe)
	watch.recording = true
	watch._begin() # Charge any deferred application on the contact frame, too.
	await RenderingServer.frame_post_draw
	if sample == "isolated-draw":
		check(watch.witness.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME) > watch.blank_primitives,
			"HeldCutPose submitted no triangles on contact")
		# Same isolated camera and rig one tick apart. Reject a bind-pose draw
		# even if the renderer owns the right matrix array but didn't bind it.
		var frozen := watch.witness.get_texture().get_image()
		if OS.get_environment("BC_CUT_WITNESS_DIR") != "":
			var dir := OS.get_environment("BC_CUT_WITNESS_DIR")
			watch.living_image.save_png(dir.path_join("cut-live.png"))
			frozen.save_png(dir.path_join("cut-held.png"))
		var shared := 0
		var covered := 0
		for y in frozen.get_height():
			for x in frozen.get_width():
				var before := watch.living_image.get_pixel(x, y).a > 0.5
				var after := frozen.get_pixel(x, y).a > 0.5
				covered += int(before or after)
				shared += int(before and after)
		check(shared > 10 and shared >= 0.90 * covered, "Frozen draw silhouette differs from the live rig (%d/%d)" % [shared, covered])
	while watch.sim < FOLLOW_SECONDS:
		await RenderingServer.frame_post_draw
	finish_clock(watch, sample)
	for i in traces.size():
		var trace := traces[i]
		check(trace.error.is_empty(), "%s victim %d: %s" % [sample, i, trace.error])
		check(trace.pieces.size() == 2 and trace.settled.size() == 2, "Did not observe publication and settlement")
		check_pose(originals[trace.source_index], trace)
		if trace.error.is_empty() and trace.pieces.size() == 2:
			check_halves(trace, mobs[trace.source_index].snapshot().k)
		print("LETHAL_RELEASE sample=%s victim=%d published_sim=%.3f" % [sample, i, trace.published_at])


func finish_clock(watch: FrameWatch, sample: String) -> void:
	watch.recording = false
	print("LETHAL_FOLLOW sample=%s frames=%d peak_active_us=%d at_sim=%.3f peak_draw_interval_us=%d" %
		[sample, watch.frames, watch.peak, watch.peak_sim, watch.peak_draw_interval])
	check(watch.frames > 1, "No active frames measured")
	check(budget_ms <= 0.0 or watch.peak <= budget_ms * 1000.0, "%s follow-on %.3f ms exceeds %.3f ms budget" %
		[sample, watch.peak / 1000.0, budget_ms])


# Inspect the meshes that were actually published, not a second build_sides()
# call. A pair of capped proxies or a result borrowed from another pose must
# not pass the early visibility gate. Both outputs retain the cut's local frame.
func check_halves(trace: OverheadTrace, cause: Vector4) -> void:
	var normal := Vector3.UP.cross(Vector3(cause.x, 0, cause.z)).normalized()
	var plane := trace.frame.basis.transposed() * normal
	var sides: Array[Dictionary] = [{}, {}]
	for i in 2:
		var half := trace.pieces[i]
		var lo := INF
		var hi := -INF
		for s in half.mesh.get_surface_count():
			var mat := half.get_active_material(s)
			check(trace.materials.has(mat), "Published a half with foreign material")
			var p: PackedVector3Array = half.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			if not sides[i].has(mat):
				sides[i][mat] = []
			sides[i][mat].append(p)
			for point in p:
				var depth := plane.dot(point) * (1.0 if i == 0 else -1.0)
				lo = minf(lo, depth)
				hi = maxf(hi, depth)
		check(absf(lo) < 0.002 and hi > 0.05, "Published half does not end at the blade plane")
	for s in trace.posed.size():
		var draw := trace.draws[s]
		var a: Array = draw.mesh.surface_get_arrays(draw.s)
		var pts: PackedVector3Array = trace.posed[s]
		var ix: Variant = a[Mesh.ARRAY_INDEX]
		var count: int = pts.size() if ix == null else ix.size()
		for k in 9:
			var at := k * (count - 1) / 8
			var point := pts[at if ix == null else int(ix[at])]
			var side := 0 if plane.dot(point) > 0 else 1
			if absf(plane.dot(point)) < 0.002:
				continue # Shared seam, not a witness for either side.
			var found := false
			for vertices: PackedVector3Array in sides[side].get(trace.materials[s], []):
				for v in vertices:
					if point.distance_squared_to(v) < 0.002 * 0.002:
						found = true
						break
				if found:
					break
			check(found, "Published half missing lethal-pose vertex on its original material")
