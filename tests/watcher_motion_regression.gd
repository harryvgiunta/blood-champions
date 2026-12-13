extends SceneTree
## From repo root, with APPDATA (Windows) / XDG_DATA_HOME (Linux) set to a
## disposable directory and IRONWOOD_MOUSE_CAPTURE=0:
## godot --headless --path . --fixed-fps 60 --script res://tests/watcher_motion_regression.gd
## For the same run drawn: omit --headless, add --resolution 800x600 before
## --script and append -- --capture. PNGs: .runtime/watcher-motion/.
const Watcher = preload("res://scripts/warband/cage_watcher.gd")
const DT := 1.0 / 60.0
const SPEED := 1.35
const OUT := "res://.runtime/watcher-motion/"
const DIRECTIONS := {"forward": Vector3.FORWARD, "left": Vector3.LEFT,
	"right": Vector3.RIGHT, "back": Vector3.BACK}
# Fixed material landmarks from the fitted skin inverse binds; the stalker and
# Gallowsroot's distal toe vertices belong to the ankle, not the ball joint.
# No gait state, phase, clip time or runtime floor/IK target is the oracle.
const SOLES := {
	"hollow_warden": [Vector3(-.0044,.0941,.0664), "ball", Vector3(-.0008,.0322,-.0240)],
	"ossuary_stalker": [Vector3(-.0035,.0573,.0860), "foot", Vector3(-.0089,.1715,.0108)],
	"gallowsroot": [Vector3(-.0036,.1387,.0384), "foot", Vector3(-.0046,.1820,.0103)],
}

var failures := 0
var checks := 0
var field := Node3D.new()
var camera: Camera3D
var caption: Label
var capture := false
var body: Watcher
var vis
var sk: Skeleton3D
var joints := PackedInt32Array()
var offsets := PackedVector3Array()
var shoulders := PackedInt32Array()
var standing_axis := Vector2.ZERO
var build := 1.0
var previous := PackedVector3Array()
var jump := 0.0
var jump_at := ""
var captures := 0
var hits := 0
var contact_tip := Vector3.ZERO

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(why)

func run() -> void:
	capture = OS.get_cmdline_user_args().has("--capture")
	if capture and DisplayServer.get_name() == "headless":
		push_error("--capture requires a rendered viewport")
		quit(1)
		return
	root.add_child(field)
	studio()
	var strides := {}
	for species: String in ["hollow_warden", "ossuary_stalker", "gallowsroot", "hollow_runt"]:
		if spawn(species):
			var prior := Vector3.ZERO
			var periods := {}
			for label: String in DIRECTIONS:
				var velocity: Vector3 = body.global_basis * DIRECTIONS[label] * SPEED
				periods[label] = await lane(label, prior, velocity)
				prior = velocity
			# A backstep is not a forward stride played backwards. Measure the
			# compact step, not the label of an AnimationPlayer track.
			check(periods.back < periods.forward * 0.89,
				"%s backstep spans the forward stride: %s" % [species, periods])
			strides[species] = Vector2(periods.left, build)
			await brake(prior)
			await pursuit(false)
			await pursuit(true)
			if species == "hollow_warden":
				await exchange()
		body.free()
	# Same clothed skeleton and the same speed/seed, but different leg lengths.
	if strides.has("hollow_runt") and strides.has("hollow_warden"):
		var small: Vector2 = strides.hollow_runt
		var big: Vector2 = strides.hollow_warden
		var ratio := small.x / maxf(big.x, 1.0)
		check(ratio < 0.85 and absf(ratio - small.y / big.y) < 0.15,
			"runt/warden observed left stride ratio %.3f vs build ratio %.3f" % [ratio, small.y / big.y])
	field.queue_free()
	await process_frame
	print("WATCHER_MOTION_REGRESSION checks=%d captures=%d failures=%d" % [checks, captures, failures])
	quit(1 if failures else 0)

func spawn(species: String) -> bool:
	var watcher = Watcher.new()
	watcher.name = "Motion3"
	watcher.mob_id = species
	watcher.safe_center = Vector3(-900, 0, -900)
	watcher.guard_scale = 0.0 # only the one explicit brace in the exchange
	watcher.weapon_item = "club_makeshift"
	# Identity and rotated cases distinguish world X/Z from actor right/back.
	watcher.rotation.y = 0.0 if species == "hollow_warden" else 1.08
	field.add_child(watcher)
	body = watcher
	vis = watcher._visual
	watcher.set_physics_process(false)
	vis.rig.set_physics_process(false)
	vis.configure_gait(412)
	vis.set_poise(false, false)
	sk = vis.rig.skeleton
	var skins: Array = vis.rig.skin_meshes()
	var mesh: MeshInstance3D = skins.front() if not skins.is_empty() else null
	var dressed: bool = mesh != null and mesh.skin != null and mesh.is_visible_in_tree() \
		and mesh.get_node_or_null(mesh.skeleton) == sk and vis.species() == species
	check(dressed, species + " requires a drawn watcher skin on the measured skeleton")
	if not dressed:
		return false
	build = vis.body_scale()
	var row: Array = SOLES["hollow_warden" if species == "hollow_runt" else species]
	joints.clear()
	offsets.clear()
	for side in ["l", "r"]:
		var mirror := Vector3(-1 if side == "r" else 1, 1, 1)
		joints.append(sk.find_bone("foot_" + side))
		joints.append(sk.find_bone(str(row[1]) + "_" + side))
		offsets.append(Vector3(row[0]) * mirror)
		offsets.append(Vector3(row[2]) * mirror)
	check(not joints.has(-1), species + " has no sole landmark joint")
	if joints.has(-1):
		return false
	previous.clear()
	for tick in 30:
		step(Vector3.ZERO)
	shoulders = PackedInt32Array([sk.find_bone("upperarm_l"), sk.find_bone("upperarm_r")])
	check(not shoulders.has(-1), species + " has no shoulder landmarks")
	if shoulders.has(-1):
		return false
	# The idle one-hand shoulder is loaded back. Compare against the owner's
	# line instead of requiring the neutral walk to keep the armed idle twist.
	standing_axis = flat(body.global_basis.x).normalized()
	standing_axis *= signf(shoulder_axis().dot(standing_axis))
	return true

# Planar centroid of heel and toe, with the lowest of the two for ground
# height. A rolling toe need not pin the heel, or vice versa.
func feet() -> PackedVector3Array:
	var pair := PackedVector3Array()
	for side in [0, 2]:
		var a := sk.global_transform * sk.get_bone_global_pose(joints[side]) * offsets[side]
		var b := sk.global_transform * sk.get_bone_global_pose(joints[side + 1]) * offsets[side + 1]
		pair.append(Vector3((a.x + b.x) * 0.5, minf(a.y, b.y), (a.z + b.z) * 0.5))
	return pair

func watch_jump(pair: PackedVector3Array) -> void:
	for side in 2:
		if previous.is_empty():
			continue
		var distance := previous[side].distance_to(pair[side])
		if distance > jump:
			jump = distance
			jump_at = "%s %s:%.3f foot%d guard=%s" % [vis.get_clip_name(), body.state,
				body._state_time, side, body.guard_up()]
	previous = pair

# A controlled flat-ground segment (not an AI steering test). The owner moves
# first; the presenter gets measured displacement, not a requested heading.
func step(velocity: Vector3) -> PackedVector3Array:
	var start := body.global_position
	body.global_position += velocity * DT
	vis.set_motion((body.global_position - start) / DT, true)
	vis.rig.advance_animation(DT)
	var pair := feet()
	watch_jump(pair)
	return pair

func flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)

func shoulder_axis() -> Vector2:
	var a := sk.get_bone_global_pose(shoulders[0]).origin
	var b := sk.get_bone_global_pose(shoulders[1]).origin
	return flat(sk.global_basis * (b - a)).normalized()

func lane(label: String, incoming: Vector3, velocity: Vector3) -> float:
	var tag := "%s_%s" % [vis.species(), label]
	var axis := velocity.normalized()
	jump = 0.0
	var show_reversal := capture and label == "right"
	if show_reversal:
		frame_body(body.global_position, label)
	for tick in 36:
		step(incoming.lerp(velocity, minf(1.0, (tick + 1.0) / 10.0)))
		if show_reversal and tick in [0, 4, 8, 12]:
			await save_frame("%s_reverse_%02d" % [vis.species(), tick])
	# Include actual switches in the continuity bound, but don't use their
	# blended frames to estimate a steady stride or demand a foot plant.
	var tracks := [PackedVector3Array(), PackedVector3Array()]
	var roots := PackedVector3Array()
	var min_facing := 1.0
	var lift_delta := Vector2(INF, -INF)
	for tick in 240:
		var pair := step(velocity)
		var separation := pair[0].y - pair[1].y
		lift_delta = Vector2(minf(lift_delta.x, separation), maxf(lift_delta.y, separation))
		if tick % 12 == 0:
			min_facing = minf(min_facing, shoulder_axis().dot(standing_axis))
		roots.append(body.global_position)
		for side in 2:
			tracks[side].append(pair[side])
	check(min_facing > 0.60, "%s shoulders turned away instead of stepping (dot %.2f)" % [tag, min_facing])
	check(lift_delta.x < -0.017 * build and lift_delta.y > 0.017 * build,
		"%s never exchanged support (L-R height %s)" % [tag, lift_delta])
	var travel := roots[0].distance_to(roots[-1])
	var mean_period := 0.0
	for side in 2:
		var trace: PackedVector3Array = tracks[side]
		var low := INF
		var high := -INF
		var floor_y := INF
		var top_y := -INF
		var plants := 0
		var longest := 0
		var stable := 0
		var history := PackedFloat32Array()
		for t in trace.size():
			var along := (trace[t] - roots[t]).dot(axis)
			history.append(along)
			low = minf(low, along)
			high = maxf(high, along)
			floor_y = minf(floor_y, trace[t].y)
			top_y = maxf(top_y, trace[t].y)
			if t < 4:
				continue
			# Several *consecutive* low-contact windows quieter than the body.
			# A low shoe sliding rigidly along at body speed cannot pass by
			# being the lowest shoe. Allow the forward clip more heel roll.
			var slip := flat(trace[t] - trace[t - 4]).length()
			var metres := flat(roots[t] - roots[t - 4]).length()
			if maxf(trace[t].y, trace[t - 4].y) < 0.10 * build \
					and slip < metres * (0.80 if label == "forward" else 0.60):
				plants += 1
				stable += 1
				longest = maxi(longest, stable)
			else:
				stable = 0
		# Count cycles from the foot moving through the middle of its *own*
		# travel, not the rig's reported phase. Hysteresis ignores ankle jitter.
		var loaded := false
		var crossings := PackedInt32Array()
		for t in history.size():
			if history[t] < lerpf(low, high, 0.35):
				loaded = true
			elif loaded and history[t] > lerpf(low, high, 0.65):
				crossings.append(t)
				loaded = false
		var period := 0.0
		if crossings.size() >= 2:
			period = float(crossings[-1] - crossings[0]) / float(crossings.size() - 1)
		mean_period += period * 0.5
		var diag := "%s foot%d root=%.2fm span=%.3fm y=[%.3f,%.3f] low/slow=%d longest=%d period=%.1ft" \
			% [tag, side, travel, high-low, floor_y, top_y, plants, longest, period]
		print(diag)
		check(high - low > 0.15 * build and period > 7, "no repeated signed steps: " + diag)
		check(top_y - floor_y > 0.022 * build and absf(floor_y) < 0.10 * build,
			"no swing clearance or misplaced floor: " + diag)
		check(plants >= 0.25 * trace.size() and longest >= 5, "shoe skates through stance: " + diag)
	check(jump < 0.20 * build + SPEED * DT, "%s foot teleported %.3fm/tick at %s" % [tag, jump, jump_at])
	# Real poses over one additional measured cycle, at the same times with
	# and without a display. Keep the camera fixed over each tile sequence.
	var cycle := clampi(roundi(mean_period), 8, 120)
	if capture:
		frame_body(body.global_position + velocity * cycle * DT * 0.5, label)
	var quarter_ticks := PackedInt32Array([0, cycle / 4, cycle / 2, 3 * cycle / 4])
	for t in cycle:
		step(velocity)
		if capture and quarter_ticks.has(t):
			await save_frame("%s_q%d" % [tag, quarter_ticks.find(t)])
	return mean_period

func brake(velocity: Vector3) -> void:
	var tag := str(vis.species()) + "_brake"
	jump = 0.0
	var planted := PackedVector3Array()
	var drift := 0.0
	if capture:
		frame_body(body.global_position, "back")
	for t in 65:
		var pair := step(velocity * maxf(0.0, 1.0 - float(t + 1) / 8.0))
		if t == 32:
			planted = pair
		if t > 32:
			for side in 2:
				drift = maxf(drift, flat(pair[side] - planted[side]).length())
		if capture and t in [0, 7, 32]:
			await save_frame("%s_%02d" % [tag, t])
	check(jump < 0.20 * build + SPEED * DT, "%s snapped %.3fm/tick" % [tag, jump])
	check(drift < 0.065 * build, "%s continues stepping at rest (%.3fm)" % [tag, drift])

# At chase speed a player-sized jog scaled to a tall warden used to take
# several metres per step. Measure successive swings on the *drawn* limbs,
# including a replica cutting diagonally with its shoulders still facing us.
func pursuit(oblique: bool) -> void:
	var origin := body.global_position
	var tag := str(vis.species()) + ("_oblique" if oblique else "_chase")
	var lane_axis := Vector3(-1, 0, -1).normalized() if oblique else Vector3.FORWARD
	var velocity := body.global_basis * lane_axis * float(body.profile.run_speed)
	var heading := velocity.normalized()
	var spans: Array[float] = []
	var loads := PackedInt32Array([0, 0])
	var swings := PackedInt32Array()
	var loaded := false
	body.replica = oblique
	for tick in 36:
		step(velocity * minf(1.0, tick / 12.0))
	jump = 0.0
	for tick in 180:
		var before := previous
		var pair := step(velocity)
		var lead := (pair[0] - pair[1]).dot(heading)
		if lead < -0.10 * build:
			loaded = true
		elif loaded and lead > 0.10 * build:
			swings.append(tick)
			loaded = false
		for side in 2:
			var slip := flat(pair[side] - before[side]).length()
			if pair[side].y < 0.045 * build and slip < 0.28 * velocity.length() * DT:
				loads[side] += 1
		if capture and tick >= 30 and tick < 62 and (tick - 30) % 4 == 0:
			frame_body(body.global_position, "forward")
			await save_frame("%s_%02d" % [tag, tick])
	for i in range(1, swings.size()):
		spans.append((swings[i] - swings[i - 1]) * velocity.length() * DT / build)
	print(tag, " cycles in rig metres=", spans, " quiet sole ticks=", loads, " jump=", jump)
	check(not spans.is_empty() and spans.min() > 0.95 and spans.max() < 2.90, tag + " lost its running cadence")
	check(loads[0] >= 20 and loads[1] >= 20, tag + " slides through support")
	check(jump < 0.24 * build + velocity.length() * DT, tag + " skipped a step")
	body.replica = false
	body.global_position = origin
	vis.rig.cut_locomotion()
	previous.clear()
	for tick in 30:
		step(Vector3.ZERO)

# Give control back to the real pursuit, brake, brace and attack clocks on a
# physical floor. Neither the state nor the strike timer is set by this test.
func exchange() -> void:
	var target := CharacterBody3D.new()
	field.add_child(target)
	target.global_position = body.global_position - body.global_basis.z * 4.4
	body.hunt(target)
	body.set_physics_process(false)
	body.attacked.connect(on_hit.bind(target))
	var braced := false
	var raised := false
	var loaded := false
	var recovered := false
	var start_tip := Vector3.ZERO
	var load_tip := Vector3.ZERO
	var opened := false
	var lost_hand := ""
	var guard_travel := 0.0
	var guarded_tip := Vector3.ZERO
	if capture:
		frame_body(target.global_position + body.global_basis.z * 1.7, "back")
	jump = 0.0
	# The brain staggers decisions by engine tick and instance id. Start on
	# the same assigned beat even after a PNG took a drawn frame to save.
	while (Engine.get_physics_frames() + body._phase + 1) % body.THINK_FRAMES != 0:
		await physics_frame
	for tick in 300:
		await physics_frame
		# One real physics tick and one close-up pose. Advance them here so
		# saving a frame cannot advance the fight behind the camera.
		var state_before := body.state
		var clip_before := str(vis.get_clip_name())
		var previous_feet := previous
		var old_jump := jump
		var origin := body.global_position
		body._physics_process(DT)
		vis.rig.set_physics_process(false)
		vis.rig.advance_animation(DT)
		watch_jump(feet())
		if jump > old_jump and jump >= 0.26 * build:
			print("EXCHANGE_JUMP ", state_before, "/", clip_before, " -> ", jump_at,
				" root=", body.global_position - origin, " soles=", previous_feet, " -> ", previous)
		# Decisions are published after presentation, so an opening WINDUP:0
		# may still show approach. Not so on the first STRIKE or its windup.
		if (body.state == "STRIKE" or (body.state == "WINDUP" and body._state_time > 0.0)) \
				and not vis.rig.has_melee("right") and lost_hand.is_empty():
			lost_hand = "%s:%.3f showing %s" % [body.state, body._state_time, vis.get_clip_name()]
		var tip: Vector3 = body.to_local(vis.strike_hand_position())
		if not braced and body._achieved_motion.length() > 1.1:
			body.brace(0.50)
			braced = true
			start_tip = tip
		if braced and body.guard_up() and vis.rig.is_blocking():
			guard_travel = maxf(guard_travel, tip.distance_to(start_tip))
			if not raised and guard_travel > 0.10 * build:
				raised = true
				guarded_tip = tip
				if capture:
					await save_frame("exchange_01_guard")
		if body.state == "WINDUP":
			if not opened:
				opened = true
				if capture:
					await save_frame("exchange_02_entry")
			if not loaded and body._state_time >= 0.85 * float(body.profile.effective_windup):
				loaded = true
				load_tip = tip
				if capture:
					await save_frame("exchange_03_loaded")
		if hits == 1 and capture and body.state == "STRIKE" and body._state_time < body.profile.strike * 0.34 + DT:
			await save_frame("exchange_04_contact")
		if body.state == "RECOVER":
			recovered = true
			if capture:
				await save_frame("exchange_05_recover")
			break
	check(braced and raised and guard_travel > 0.10 * build, "closing watcher never raised its piece")
	check(lost_hand.is_empty(), "committed hand disappeared at " + lost_hand)
	check(opened and loaded and recovered and hits == 1,
		"skipped exchange: open=%s load=%s hits=%d recovery=%s" % [opened, loaded, hits, recovered])
	check(load_tip.distance_to(contact_tip) > 0.18 * build and load_tip.distance_to(guarded_tip) > 0.12 * build,
		"guard/load/contact did not move the worn weapon")
	check(jump < 0.26 * build, "foot teleported through guard or stroke (%.3fm/tick at %s)" % [jump, jump_at])
	target.free()

func on_hit(attacker, amount: float, victim, quarry) -> void:
	hits += 1
	var due := float(attacker.profile.strike) * 0.34
	check(attacker == body and victim == quarry and amount > 0.0 and attacker.state == "STRIKE" \
		and attacker._state_time >= due and attacker._state_time < due + DT + 0.0001 \
		and vis.rig.in_strike_window("right"), "damage missed its committed hand's contact tick")
	contact_tip = body.to_local(vis.strike_hand_position())

func studio() -> void:
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 1, 80)
	shape.shape = box
	floor_body.position.y = -0.5
	floor_body.add_child(shape)
	field.add_child(floor_body)
	if not capture:
		return
	check(DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT)) == OK, "capture directory")
	var floor_mesh := MeshInstance3D.new()
	var slab := PlaneMesh.new()
	slab.size = Vector2(box.size.x, box.size.z)
	floor_mesh.mesh = slab
	floor_mesh.position.y = box.size.y * 0.5
	# Fixed half-metre paving: displacement is visible even in a single cycle.
	var tile := Image.create_empty(2, 2, false, Image.FORMAT_RGB8)
	tile.fill(Color(0.30, 0.32, 0.34))
	tile.set_pixel(0, 0, Color(0.26, 0.28, 0.30))
	tile.set_pixel(1, 1, Color(0.26, 0.28, 0.30))
	var paving := StandardMaterial3D.new()
	paving.albedo_texture = ImageTexture.create_from_image(tile)
	paving.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	paving.uv1_scale = Vector3(80, 80, 1)
	floor_mesh.material_override = paving
	floor_body.add_child(floor_mesh)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.16, 0.19, 0.23)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.91, 0.94, 1.0)
	env.ambient_light_energy = 0.9
	var room := WorldEnvironment.new()
	room.environment = env
	field.add_child(room)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-46, -28, 0)
	sun.shadow_enabled = true
	field.add_child(sun)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	field.add_child(camera)
	camera.current = true
	caption = Label.new()
	caption.position = Vector2(12, 8)
	caption.add_theme_font_size_override("font_size", 24)
	caption.add_theme_constant_override("outline_size", 4)
	caption.add_theme_color_override("font_outline_color", Color.BLACK)
	root.add_child(caption)

func frame_body(center: Vector3, direction: String) -> void:
	var height := 2.65 * build
	var focus := center + Vector3.UP * height * 0.5
	var view := Vector3(0.16, 0.18, -1.0) if direction in ["left", "right"] else Vector3(1.0, 0.20, -0.4)
	camera.size = height * 1.30
	camera.global_position = focus + body.global_basis * view * 7.0
	camera.look_at(focus)

func save_frame(tag: String) -> void:
	caption.text = tag.replace("_", " ") + "   |   0.5 m tiles"
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var ok := image != null and not image.is_empty() and image.save_png(OUT + tag + ".png") == OK
	check(ok, "failed to capture " + tag)
	if ok:
		captures += 1
