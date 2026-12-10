extends "res://tests/shortsword_swing_regression.gd"
## IRONWOOD_BLOOD_SWORD_FRAMES: absolute output directory, 30 fps per named encounter.
const Spawn = preload("res://scripts/roguelite/blood_spawn.gd")
const START_DISTANCE := 3.35
const LEVEL_AIM := Vector3(0, 1.25, -16)
const BEAT := 1.0 / 30.0
const EDGE_ALLOWANCE := 0.02 # Two centimetres from the steel centreline.
var defeats := 0

func solid(at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var box := BoxShape3D.new()
	box.size = size
	var collider := CollisionShape3D.new()
	collider.shape = box
	body.add_child(collider)
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = at
	world.add_child(body)
	return body

func blood(hatchling: bool, at: Vector3) -> Spawn:
	var unit := Spawn.new()
	unit.configure({"form": 0, "hatchling": hatchling, "seed": 53}, 1.0, 1.0, 1.0)
	unit.position = at
	unit.rotation.y = PI
	world.add_child(unit)
	unit.defeated.connect(func(_enemy, _reward): defeats += 1)
	return unit

## Distance from the finite steel segment to a flat-ended, upright cylinder.
## Along a segment, squared distance to a convex solid has a monotone derivative;
## bisect on its sign, projecting onto the actual cap/disk/flank at every point.
func cylinder_gap(base: Vector3, tip: Vector3, collider: CollisionShape3D) -> float:
	var shell := collider.shape as CylinderShape3D
	var p0 := base - collider.global_position
	var edge := tip - base
	var low := 0.0
	var high := 1.0
	var separation := Vector3.ZERO
	for i in 16:
		var t := (low + high) * 0.5
		var p := p0 + t * edge
		var disk := Vector2(p.x, p.z).limit_length(shell.radius)
		separation = p - Vector3(disk.x, clampf(p.y, -shell.height * 0.5, shell.height * 0.5), disk.y)
		if separation.length_squared() < 0.0000000001: return 0.0
		if separation.dot(edge) > 0.0: high = t
		else: low = t
	return separation.length()

func run() -> void:
	setup_fighter()
	solid(Vector3.DOWN * 0.2, Vector3(20, 0.4, 20))
	capture_dir = OS.get_environment("IRONWOOD_BLOOD_SWORD_FRAMES")
	if not capture_dir.is_empty():
		if DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(capture_dir) != OK:
			push_error("A display and writable frame directory are required")
			quit(2)
			return
		stage()
		var eye := root.get_camera_3d()
		eye.size = 2.8
		eye.position = Vector3(4.2, 1.95, 0.6)
		eye.look_at(Vector3(0, 0.98, -1.28))
	for hatchling: bool in [false, true]:
		for variant: String in ["diagonal_right", "diagonal_left"]:
			await encounter(hatchling, variant, hatchling == (variant == "diagonal_right"))
	await exclusions()
	world.queue_free()
	await process_frame
	await root.get_node("Audio").finish_playback()
	print("SHORTSWORD_BLOOD_SPAWN_REGRESSION checks=", checks, " failures=", failures)
	quit(int(failures != 0))

func encounter(hatchling: bool, variant: String, level_aim: bool) -> void:
	var label := "%s_%s_%s" % ["mini" if hatchling else "normal", variant, "level" if level_aim else "direct"]
	var unit := blood(hatchling, Vector3.FORWARD * START_DISTANCE)
	unit.targets = [actor]
	unit.hunt(actor)
	var collider := unit.get_node("Hurtbox") as CollisionShape3D
	var shell := collider.shape as CylinderShape3D
	check(is_equal_approx(shell.height, 0.418 if hatchling else 0.76)
		and is_equal_approx(shell.radius, 0.2585 if hatchling else 0.47), label + ": unexpanded Blood Spawn cylinder")
	var handle: Spawn.Visual.Handle = unit._handle
	var batch := handle._form
	if batch == null or batch.multimesh.mesh == null or handle._skin.index < 0:
		check(false, label + ": missing instanced Gullet mesh/VAT")
		unit.free()
		return
	var health_before := unit.health
	var defeats_before := defeats
	var started := false
	var at_start := INF
	var at_receipt := INF
	var receipt := -1
	var receipt_tick := -1
	var gaps := PackedFloat32Array()
	var cut_steps := 0
	var frame := 0
	var visible := true
	var enter_range := 1.52 if hatchling else 1.85
	actor.combat.set_aim(LEVEL_AIM)
	for tick in 180:
		await physics_frame
		if not level_aim and unit.alive: actor.combat.set_aim(unit.get_aim_position())
		if not started and -unit.position.z <= enter_range:
			at_start = -unit.position.z
			check(unit.is_on_floor() and absf(unit.position.y) < 0.025, label + ": real approach on the floor")
			started = actor.combat.begin_melee("right", variant)
			if not started: break
		for sub in 4: # Actual combat clock at 240 Hz, creature physics at 60 Hz.
			step()
			if not started: continue
			cut_steps += 1
			if cut_steps * STEP > actor.rig.melee_seconds("right"): continue
			visible = visible and model.is_visible_in_tree()
			var tip := model.to_global(local_point)
			gaps.append(cylinder_gap(actor.rig.get_blade_base("right"), tip, collider))
			if receipt == -1 and unit.health < health_before:
				receipt = gaps.size() - 1
				receipt_tick = tick
				at_receipt = -unit.position.z
		if not capture_dir.is_empty() and tick % 2 == 0:
			await capture("%s_%04d" % [label, frame])
			frame += 1
		if cut_steps * STEP >= 1.10: break # Finish the actual death animation on its own clock.
	var best := INF
	var closest := -1
	if receipt >= 0:
		var radius := roundi(BEAT / STEP)
		for i in range(maxi(0, receipt - radius), mini(gaps.size(), receipt + radius + 1)):
			if gaps[i] < best:
				best = gaps[i]
				closest = i
	print("SHORTSWORD_SAMPLE %s cylinder=%.3fr/%.3fh start=%.3fm paid_at=%.3fm HP=%.0f->%.0f" % [
		label, shell.radius, shell.height, at_start, at_receipt, health_before, unit.health],
		" receipt=%.4fs video_frame=%d gap_at_receipt=%.3fm closest_gap=%.3fm offset=%.1fms" % [
		(receipt + 1) * STEP, ceili(receipt_tick * 0.5), gaps[receipt] if receipt >= 0 else INF, best,
		(closest - receipt) * STEP * 1000.0])
	check(started and receipt >= 0 and unit._hit_serial == 1 and defeats == defeats_before + 1,
		label + ": one ordinary attack pays one damage receipt and one defeat")
	check(not unit.alive and unit.state == "DEAD" and handle._pose.r == Spawn.Visual.Clip.DEAD and handle._pose.g >= 0.99,
		label + ": shipped VAT plays through the collapse")
	check(visible and best <= EDGE_ALLOWANCE,
		"%s: visible steel misses the occupied cylinder by %.3f m within one video frame of payment" % [label, best])
	unit.free()

func exclusions() -> void:
	actor.combat.set_aim(LEVEL_AIM)
	for situation: String in ["behind", "far", "wall"]:
		var at := Vector3.BACK * 1.2 if situation == "behind" else Vector3.FORWARD * (3.2 if situation == "far" else 1.25)
		var wall: StaticBody3D
		if situation == "wall": wall = solid(Vector3(0, 1.0, -0.68), Vector3(1.8, 2.0, 0.12))
		var unit := blood(true, at)
		await physics_frame
		await physics_frame
		for variant: String in ["diagonal_left", "diagonal_right"]:
			check(actor.combat.begin_melee("right", variant), situation + ": start " + variant)
			for tick in 42:
				await physics_frame
				for sub in 4: step()
			check(unit.alive and unit.health == unit.max_health and unit._hit_serial == 0,
				"%s: %s cannot wound isolated hatchling" % [variant, situation])
		unit.free()
		if wall != null: wall.free()
