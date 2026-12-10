extends SceneTree
## One standing fighter and one damageable body. Set IRONWOOD_SHORTSWORD_CAPTURE
## to a directory when running this test via tools/run_tests.py for static-camera PNGs.
const Body = preload("res://scripts/warband/warband_body.gd")
const Mob = preload("res://scripts/devil_mob.gd")
const Kit = preload("res://scripts/player_state.gd")
const STEP := 1.0 / 240.0
const FRONT := Vector3(0, 0, -1.18)
const SIDES := ["diagonal_right", "diagonal_left", "diagonal_right"]

var world := Node3D.new()
var actor := Body.new()
var target: Mob
var model: MeshInstance3D
var local_point := Vector3.ZERO
var capture_dir := ""
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("SHORTSWORD_SWING_FAIL " + message)

func stage() -> void:
	root.canvas_cull_mask = 0
	var floor_mesh := MeshInstance3D.new()
	var floor_plane := PlaneMesh.new()
	floor_plane.size = Vector2(30, 30)
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color("586461")
	floor_plane.material = floor_mat
	floor_mesh.mesh = floor_plane
	world.add_child(floor_mesh)
	var air := WorldEnvironment.new()
	air.environment = Environment.new()
	air.environment.background_mode = Environment.BG_COLOR
	air.environment.background_color = Color("556574")
	air.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	air.environment.ambient_light_color = Color.WHITE
	air.environment.ambient_light_energy = 0.85
	air.environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	world.add_child(air)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, 72, -8)
	sun.shadow_enabled = true
	world.add_child(sun)
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 3.25
	camera.position = Vector3(4.1, 2.05, 0.95)
	camera.look_at(Vector3(0, 1.14, FRONT.z * 0.5))
	camera.make_current()
	actor._label.hide()

func capture(label: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	check(image.save_png(capture_dir.path_join(label + ".png")) == OK, "save " + label)

## Centre of the foremost steel vertices, measured independently of the rig's
## socket API. Cache in mesh space; sample its actual transform on each frame.
func bind_point() -> Vector3:
	var z := INF
	var total := Vector3.ZERO
	var count := 0
	for surface in model.mesh.get_surface_count():
		var verts: PackedVector3Array = model.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
		for v in verts:
			if v.z < z - 0.0002:
				z = v.z
				total = Vector3.ZERO
				count = 0
			if absf(v.z - z) <= 0.0002:
				total += v
				count += 1
	return total / count

func step() -> void:
	actor.rig.advance_animation(STEP)
	actor.combat.advance(STEP)

func setup_fighter() -> void:
	seed(31271)
	root.add_child(world)
	current_scene = world
	actor.authoritative = true
	world.add_child(actor)
	actor.configure(1, "Ranger", Vector3.ZERO)
	actor.ability.roll_sample = func(): return 1.0
	actor.rig.apply_loadout(Kit.build_loadout("sword_short", "", {}))
	actor.rig.set_physics_process(false)
	actor.rig.set_process(false)
	actor.combat.target_mask = 2
	actor.combat.set_motion(Vector3.ZERO, false, true)
	actor.combat.set_aim(Vector3(0, 1.25, -16))
	model = actor.rig.active_sword.get_node("Model")
	local_point = bind_point()

func run() -> void:
	setup_fighter()
	target = Mob.new()
	target.mob_id = "hell_goat"
	target.position = FRONT
	target.rotation.y = PI
	world.add_child(target)
	target.process_mode = Node.PROCESS_MODE_DISABLED
	target.disable_mode = CollisionObject3D.DISABLE_MODE_KEEP_ACTIVE
	target.max_health = 500.0
	target.health = target.max_health
	capture_dir = OS.get_environment("IRONWOOD_SHORTSWORD_CAPTURE")
	if not capture_dir.is_empty():
		if DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(capture_dir) != OK:
			push_error("A display and writable capture directory are required")
			quit(2)
			return
		stage()
	await physics_frame
	await physics_frame
	for i in 120: step()
	for index in SIDES.size():
		await front_swing(index)
	# A front victim would spend the one-hand cap and mask a broken exclusion.
	for offset in [Vector3.BACK * 1.3, Vector3.FORWARD * 3.0]:
		target.position = offset
		await physics_frame
		await physics_frame
		for variant: String in ["diagonal_right", "diagonal_left"]:
			var hp := target.health
			check(actor.combat.begin_melee("right", variant), "start isolated miss: " + variant)
			for tick in ceili(0.62 / STEP): step()
			check(is_equal_approx(hp, target.health), "%s misses lone target at %s" % [variant, offset])
	world.queue_free()
	await process_frame
	await root.get_node("Audio").finish_playback()
	print("SHORTSWORD_SWING_REGRESSION checks=", checks, " failures=", failures)
	quit(int(failures != 0))

func front_swing(index: int) -> void:
	var variant: String = SIDES[index]
	var side := 1.0 if variant == "diagonal_right" else -1.0
	var label := "%d_%s" % [index + 1, variant]
	if not actor.combat.begin_melee("right", variant):
		check(false, label + ": successive main-hand attack refused")
		return
	var duration: float = actor.rig.melee_seconds("right")
	var window: Vector2 = actor.rig._melee_window("right")
	var start_hp := target.health
	var collider: CollisionShape3D = target._collision
	var capsule := collider.shape as CapsuleShape3D
	var half_axis := Vector3.UP * (capsule.height * 0.5 - capsule.radius)
	var axis_high := actor.to_local(collider.to_global(half_axis))
	var axis_low := actor.to_local(collider.to_global(-half_axis))
	var receipt_count := 0
	var receipt_time := -1.0
	var receipt_tip := Vector3.ZERO
	var receipt_separation := INF
	var cross_time := -1.0
	var cross_point := Vector3.ZERO
	var cross_base := Vector3.ZERO
	var before_x := 0.0
	var after_x := 0.0
	var previous := Vector3.ZERO
	var previous_base := Vector3.ZERO
	var loaded := Vector3.ZERO
	var finish := Vector3.ZERO
	var floor_before_cross := INF
	var upward_reversal := 0.0
	var visible := true
	var socket_error := 0.0
	var samples := 0
	var chest_gap := INF
	var prior_hp := start_hp
	var got_load := false
	var got_follow := false
	for frame in range(1, ceili(duration / STEP) + 3):
		step()
		var t := frame * STEP
		var tip := actor.to_local(model.to_global(local_point))
		var base: Vector3 = actor.to_local(actor.rig.get_blade_base("right"))
		# At payment, compare the entire steel segment with the actual capsule
		# surface. Negative is penetration; positive is air between the two.
		if target.health != prior_hp:
			receipt_count += 1
			receipt_time = t
			receipt_tip = tip
			prior_hp = target.health
			var nearest := Geometry3D.get_closest_points_between_segments(base, tip, axis_low, axis_high)
			receipt_separation = nearest[0].distance_to(nearest[1]) - capsule.radius
			if not capture_dir.is_empty(): await capture(label + "_paid")
		if not capture_dir.is_empty() and not got_load and t >= window.x - STEP:
			got_load = true
			await capture(label + "_1_load")
		if t < window.x - 0.00001 or t > window.y + 0.00001: continue
		visible = visible and model.is_visible_in_tree()
		socket_error = maxf(socket_error, model.to_global(local_point).distance_to(actor.rig.get_blade_tip("right")))
		if samples == 0: loaded = tip
		if cross_time < 0:
			floor_before_cross = minf(floor_before_cross, tip.y)
			upward_reversal = maxf(upward_reversal, tip.y - floor_before_cross)
			if samples > 0 and side * previous.x > 0.0 and side * tip.x <= 0.0:
				var f := previous.x / (previous.x - tip.x)
				cross_time = t - (1.0 - f) * STEP
				cross_point = previous.lerp(tip, f)
				cross_base = previous_base.lerp(base, f)
				before_x = previous.x
				after_x = tip.x
				if not capture_dir.is_empty(): await capture(label + "_2_crossing")
		var chest := Geometry3D.get_closest_points_between_segments(base, tip,
			FRONT + Vector3.UP * 1.12, FRONT + Vector3.UP * 1.60)
		chest_gap = minf(chest_gap, chest[0].distance_to(chest[1]))
		finish = tip
		previous = tip
		previous_base = base
		samples += 1
		if not capture_dir.is_empty() and not got_follow and t >= window.y - STEP:
			got_follow = true
			await capture(label + "_3_follow")
	print("SHORTSWORD_SAMPLE ", label,
		" bracket_x=%.3f->%.3f cross=%.3fs" % [before_x, after_x, cross_time],
		" tip_y=%.3f tip_forward=%.3f base_y=%.3f base_forward=%.3f" % [cross_point.y, -cross_point.z, cross_base.y, -cross_base.z],
		" chest_axis_min=%.3f active_y=%.3f->%.3f rise=%.3f" % [chest_gap, loaded.y, finish.y, upward_reversal],
		" receipt=%.3fs hp_delta=%.1f receipt_tip=%s signed_surface_gap=%.3fm cross_minus_receipt=%.1fms" % [
			receipt_time, start_hp - target.health, receipt_tip, receipt_separation, 1000.0 * (cross_time - receipt_time)])
	check(visible and socket_error < 0.065, label + ": combat tip stays on visible steel")
	check(side * loaded.x > 0.24 and side * finish.x < -0.24 and cross_time > 0.0,
		label + ": blade crosses from loaded flank to opposite flank during the paid cut")
	check(cross_point.y >= 1.04 and cross_point.y <= 1.70 and -cross_point.z >= 0.91 and chest_gap < 0.27,
		label + ": actual forward crossing puts steel in the standing target's chest band")
	check(loaded.y - cross_point.y > 0.10 and cross_point.y - finish.y > 0.07 and upward_reversal < 0.14,
		label + ": steel descends into and out of contact, without scooping up from below")
	check(receipt_count == 1 and is_equal_approx(start_hp - target.health, 30.0), label + ": exactly one ordinary 30 HP hit")
	check(receipt_separation <= 0.075,
		"%s: at payment the blade must touch the target, not empty air (surface gap %.3f m)" % [label, receipt_separation])
	check(receipt_time >= window.x - STEP and receipt_time <= window.y + STEP and absf(receipt_time - cross_time) < 0.075,
		label + ": actual hit and visible passage are in the same strike beat")
