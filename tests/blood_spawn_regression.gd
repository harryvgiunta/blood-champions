extends SceneTree
## Physical encounter, not a synthetic damage event: a volatile charges the
## player's capsule, arms and bursts in reach of a watcher, demon, clone and kin.
## A wall shelters a fifth body. Crossing interest twice must not detonate again.
const Spawn = preload("res://scripts/roguelite/blood_spawn.gd")
const PoseProbe = preload("res://tools/creature_pose_probe.gd")
const Ranger = preload("res://scripts/warband/warband_body.gd")
const Watcher = preload("res://scripts/warband/cage_watcher.gd")
const Demon = preload("res://scripts/devil_mob.gd")
const Clone = preload("res://scripts/ranger_clone.gd")
var field: Node3D
var checks := 0
var failures := 0
var detonations := 0
var defeats := 0
var count := 0
var finished_duels := 0
var recorded_cues: Array[Dictionary] = []

# A stationary, ranger-sized physical opponent that records *each* call, not
# a damage total that can conceal a second receipt in the same stroke.
class Witness extends CharacterBody3D:
	var alive := true
	var downed := false
	var replica := false
	var hits := 0
	var paid := 0.0

	func _ready() -> void:
		collision_layer = 4
		collision_mask = 1
		var capsule := CapsuleShape3D.new()
		capsule.radius = 0.30
		capsule.height = 1.8
		var collider := CollisionShape3D.new()
		collider.position.y = 0.9
		collider.shape = capsule
		add_child(collider)

	func take_damage(amount: float, _source: int, _head: bool) -> void:
		hits += 1
		paid += amount

	func get_aim_position() -> Vector3:
		return global_position + Vector3.UP * 0.9

func _initialize() -> void:
	call_deferred("run")

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("BLOOD_SPAWN_FAIL  " + message)

func frames(n: int) -> void:
	for i in n: await physics_frame

func solid(at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = at
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	field.add_child(body)
	return body

func blob(form: int, unstable: bool, swift: bool, at: Vector3, fixed_seed := -1):
	var body := Spawn.new()
	count += 1
	body.name = "BloodSpawn_%d" % count
	body.configure({"kind":"blood_spawn","form":form,"volatile":unstable,"fast":swift,
		"seed": count if fixed_seed < 0 else fixed_seed}, 1.0, 1.0, 1.0)
	body.position = at
	field.add_child(body)
	return body

func ranger(at: Vector3):
	var body := Ranger.new()
	body.slot = 0
	body.authoritative = true
	field.add_child(body)
	body.configure(1,"Witness",at)
	return body

func follow(body, hero) -> void:
	var band: Array[CharacterBody3D] = [hero]
	body.targets = band
	body.hunt(hero)

func fallen(_body, _reward) -> void:
	defeats += 1

func erupted(_body, _at, _radius) -> void:
	detonations += 1

# Render the old distance clock on a second, otherwise identical physical body.
# This reference exists only in the regression, never as a production toggle.
class PreviousGait extends Spawn:
	func _advance_gait(metres: float) -> void:
		_stride = fposmod(_stride + metres / (0.64 * body_size), 1.0)

func cadence_studio() -> Camera3D:
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 2.6
	field.add_child(camera)
	camera.position = Vector3(-1.2, 2.2, -4.2)
	camera.look_at(Vector3.UP * 0.35)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, 145, 0)
	field.add_child(sun)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(8, 68)
	var paving := StandardMaterial3D.new()
	paving.albedo_color = Color(0.25, 0.28, 0.31)
	plane.material = paving
	floor_mesh.mesh = plane
	floor_mesh.position.y = -0.01
	field.add_child(floor_mesh)
	var stripe := BoxMesh.new()
	stripe.size = Vector3(6, 0.01, 0.025)
	for metre in range(-31, 3):
		var mark := MeshInstance3D.new()
		mark.mesh = stripe
		mark.position.z = metre
		field.add_child(mark)
	var caption := Label.new()
	caption.name = "CadenceCaption"
	caption.text = "Before (100%)                    After (40%)     |     1 m marks"
	caption.position = Vector2(16, 12)
	field.add_child(caption)
	return camera

func cadence_route(swift: bool, camera: Camera3D) -> void:
	var spec := {"form": 2, "fast": swift, "seed": 953}
	var host := Spawn.new()
	var before := PreviousGait.new()
	var guest := Spawn.new()
	var seats: Array[Spawn] = [before, host, guest]
	var targets_here: Array[Witness] = []
	for i in 2:
		var actor := seats[i]
		actor.configure(spec, 1, 1, 1)
		actor.position = Vector3(1.05 if i == 0 else -1.05, 0.03, 0)
		field.add_child(actor)
		var target := Witness.new()
		target.position = actor.position + Vector3.FORWARD * 30
		field.add_child(target)
		targets_here.append(target)
		follow(actor, target)
	check(is_equal_approx(host.snapshot().q.x, 953.0 / 997.0), "cadence preserves the absolute seeded phase")
	# A late join in its own world, then 15 Hz packets into real guest playout.
	var remote := SubViewport.new()
	remote.own_world_3d = true
	field.add_child(remote)
	guest.replica = true
	guest.configure(spec, 1, 1, 1)
	remote.add_child(guest)
	var start_z := PackedFloat64Array([0, 0, 0])
	var last := PackedFloat64Array([0, 0, 0])
	var cycles := PackedFloat64Array([0, 0, 0])
	var chase_only := true
	for tick in 205:
		await physics_frame
		if camera != null: camera.position.z = host.position.z - 4.2
		if tick >= 60 and tick % 4 == 0:
			guest.apply_snapshot(host.snapshot(), tick)
			if tick == 60:
				check(is_equal_approx(guest._handle._pose.g, host._handle._pose.g), "late join adopts host gait without rescaling")
		if tick < 84: continue # settled, at full speed, both guest timeline endpoints populated
		for i in seats.size():
			var actor := seats[i]
			var pose: Color = actor._handle._skin.target_pose # submitted MultiMesh endpoint
			chase_only = chase_only and pose.r == Spawn.Visual.Clip.CHASE
			if tick == 84:
				start_z[i] = actor.position.z
			else:
				cycles[i] += wrapf(pose.g - last[i], -0.5, 0.5)
			last[i] = pose.g
	var speed := 6.825 if swift else 4.225
	check(chase_only, "all measured VAT samples are locomotion")
	for i in seats.size():
		var metres := start_z[i] - seats[i].position.z
		var rate := 1.0 if i == 0 else 0.4
		if i != 2:
			check(absf(metres - 2.0 * speed) < 0.002, "base chase speed %.3f m/s for two seconds" % speed)
		else:
			check(metres > speed, "guest really traversed the lane")
		check(absf(cycles[i] - metres * rate / 0.64) < 0.001, "%.2f m/s seat %d: %.5f cycles over %.5f m" % [speed, i, cycles[i], metres])
	print("BLOOD_CADENCE speed=", speed, " m/s, before/after/guest cycles=", cycles)
	for node in [before, host, remote, targets_here[0], targets_here[1]]: node.queue_free()
	await frames(2)

func pace_and_bite() -> void:
	var slow_target = ranger(Vector3(-13,0.03,-12))
	var fast_target = ranger(Vector3(13,0.03,-12))
	var slow = blob(3,false,false,Vector3(-13,0.08,0))
	var swift = blob(1,false,true,Vector3(13,0.08,0))
	follow(slow,slow_target)
	follow(swift,fast_target)
	await frames(76)
	check(-swift.position.z > -slow.position.z + 1.0 and slow.position.z < -1.0,
		"the swift charge gains ground on the slow charge")
	check(absf(slow.position.x + 13.0) < 0.1 and absf(swift.position.x - 13.0) < 0.1
		and slow.is_on_floor() and swift.is_on_floor(), "both charges bear straight down on their target on the ground")
	var entered := false
	var health_before: float = fast_target.health
	for i in 180:
		await physics_frame
		if swift.state == "BITE":
			entered = true
			break
	check(entered and fast_target.health == health_before,"the bite has a real anticipation, not contact damage on entry")
	fast_target.position.x += 4.0
	await frames(38)
	check(fast_target.health == health_before,"stepping out of the committed jaw misses the snap")
	await frames(125)
	check(slow_target.health < slow_target.max_health,"a bite lands on a target that stays in reach")
	for node in [slow,swift,slow_target,fast_target]: node.queue_free()
	await process_frame

func duel(form: int, swift: bool) -> void:
	var origin := Vector3(-15.0 + 8.0 * form, 0.02, 28.0 if swift else 18.0)
	var quarry := Witness.new()
	quarry.position = origin + Vector3.FORWARD * 1.02
	field.add_child(quarry)
	var host: Spawn = blob(form, false, swift, origin)
	follow(host, quarry)
	var guest := Spawn.new()
	guest.replica = true
	guest.configure({"form": form, "seed": host.phase_seed, "fast": swift}, 1.0, 1.0, 1.0)
	field.add_child(guest)
	host.add_collision_exception_with(guest) # both seats share the test's World3D
	guest.targets = [quarry]
	var bite_clip := -1.0
	for turn in 6:
		var jaw := turn % 2 == 0
		var expected := "BITE" if jaw else "STROKE"
		var prefix := "form %d swift=%s attempt %d: " % [form, swift, turn + 1]
		var receipt := quarry.hits
		for i in 180:
			await physics_frame
			if host.state == "BITE" or host.state == "STROKE": break
		check(host.state == expected and quarry.hits == receipt, prefix + "fresh committed tell before any damage")
		if host.state != expected: break
		var start := host.position
		var facing := host.basis
		var clip := float(host._handle._pose.r)
		if turn == 0:
			bite_clip = clip
		else:
			check((clip == bite_clip) == jaw, prefix + "same attacker samples alternate VAT clips")
		var wall: StaticBody3D
		if turn == 2 or turn == 3:
			# Inside radial reach, but behind the committed shoulder. No last-
			# instant turn, fresh quarry or 360-degree bite on either move.
			quarry.global_position = start + facing.z * 0.94
		elif turn == 5:
			# Drop real cover AFTER the tell succeeds. The attacking form must
			# test the wall at contact, not cache the initiation ray's answer.
			wall = solid(start - facing.z * 0.61 + Vector3.UP, Vector3(3.0, 2.0, 0.04))
			wall.basis = facing
		var landed_at := -1.0
		var mirrored := false
		for i in 115:
			await physics_frame
			if host.state != expected: break
			if quarry.hits > receipt and landed_at < 0.0: landed_at = host._age
			if not mirrored and host._age >= 0.14 and (turn == 1 or turn == 4):
				mirrored = true
				var snap := host.snapshot()
				var stamp := Engine.get_physics_frames()
				guest.set_streamed(false, stamp - 1)
				if not swift:
					recorded_cues.append({"form": form, "seed": host.phase_seed, "snapshot": snap})
				guest.apply_snapshot(snap, stamp)
				var mirror_pose: Color = guest._handle._pose
				check(mirror_pose.r == clip and absf(mirror_pose.g - host._handle._pose.g) < 0.001,
					prefix + "late-join pose samples the host's actual stroke and clock")
				guest.apply_snapshot(snap, stamp)
				guest.set_streamed(false, stamp + 1)
				check(guest._handle._skin.index == -1 and guest._handle._shadow.index == -1,
					prefix + "interest withdrawal removes both dense slots")
				guest.apply_snapshot(snap, stamp + 2)
				check(guest._handle._skin.index >= 0 and guest._handle._form.live.count(guest._handle._skin) == 1 \
					and guest._handle._skin.at.origin.distance_to(host._handle._skin.at.origin) < 0.012,
					prefix + "one animal at the current host foot after duplicate delivery")
				if turn == 4:
					host.take_damage(1.0, 0)
					guest.apply_snapshot(host.snapshot(), stamp + 3)
					guest.apply_snapshot(snap, stamp + 2) # out-of-order pre-wound sample
					check(host.state == "HIT" and guest._handle._pose.r == host._handle._pose.r
						and guest._handle._pose.r != clip, prefix + "wound cancels the bite on both seats immediately")
					break
		var should_hit := turn < 2
		check(quarry.hits - receipt == int(should_hit), prefix + "one contact for holding ground; none for evasion, wound or cover")
		if should_hit:
			var impact := host._bite_seconds * Spawn.SNAP if jaw else host._stroke_seconds * host._stroke.impact
			check(landed_at >= impact - 0.001 and landed_at < impact + 0.019, prefix + "damage on first physics tick crossing the VAT contact")
		if not jaw and form > 0:
			check(host.position.distance_to(start) < 0.06, prefix + "armed stroke reaches from planted support, not a renamed hop")
		if is_instance_valid(wall): wall.queue_free()
		# Let the next attempt commit naturally against the same body. Reset
		# only the witness's footing between choreographed evasions.
		if turn >= 2:
			quarry.global_position = host.global_position - host.basis.z * 1.00
	for node in [guest, host, quarry]: node.queue_free()
	finished_duels += 1

func quiet_chorus() -> void:
	# Audio admission uses wall time, including under --fixed-fps. Give the
	# real 140 ms window room to expire; never reset or substitute the mixer.
	var until := Time.get_ticks_msec() + 200
	while Time.get_ticks_msec() < until: await process_frame

func replay_foley() -> void:
	# Host and guest in duel() share one listener's budget. Audition those
	# same host packets on a quiet guest seat, one action at a time. Let the
	# window expire again before testing duplicates so the cap cannot hide
	# an actor that erroneously plays its attack twice on interest re-entry.
	var audio = root.get_node("Audio")
	var ear := AudioListener3D.new()
	field.add_child(ear)
	ear.make_current()
	var seats := {}
	await quiet_chorus()
	check(recorded_cues.size() == 8, "both committed tells were recorded in every live duel")
	for i in recorded_cues.size():
		var cue := recorded_cues[i]
		var form := int(cue.form)
		if not seats.has(form):
			var copy := Spawn.new()
			copy.replica = true
			copy.configure({"form": form, "seed": cue.seed}, 1.0, 1.0, 1.0)
			field.add_child(copy)
			seats[form] = copy
		var guest: Spawn = seats[form]
		var snap: Dictionary = cue.snapshot
		var tick := 4 * i + 2
		ear.global_position = Vector3(snap.p) + Vector3.UP
		guest.set_streamed(false, tick - 1)
		audio.last_event = ""
		guest.apply_snapshot(snap, tick)
		var expected := "jaw" if snap.s == "BITE" else ("body" if form == 0 else "claw")
		check(audio.last_event == expected and audio.last_event_position is Vector3
			and guest.get_aim_position().is_equal_approx(audio.last_event_position),
			"a quiet seat hears the committed move at the attacker's body")
		await quiet_chorus()
		audio.last_event = ""
		guest.apply_snapshot(snap, tick)
		guest.set_streamed(false, tick + 1)
		guest.apply_snapshot(snap, tick + 2)
		check(str(audio.last_event).is_empty(), "repeat and re-entry stay silent with a free voice slot")
	for body in seats.values(): body.queue_free()
	ear.queue_free()

func ranked_encounters() -> void:
	var bodies: Array[Spawn] = []
	var targets: Array[Witness] = []
	for i in 4:
		var spec := {"form": 1 if i == 1 else 2, "rank": ["normal", "elite", "boss", "normal"][i], "hatchling": i == 3}
		var host := Spawn.new()
		host.configure(spec, 1.0, 1.0, 1.0)
		host.position = Vector3(-22.0 + 8 * i, 0.04, -21.0)
		field.add_child(host)
		var target := Witness.new()
		target.position = host.position + Vector3.FORWARD * (Spawn.RADIUS * host.body_size + 0.47)
		field.add_child(target)
		follow(host, target)
		bodies.append(host)
		targets.append(target)
	await frames(53) # all four closing beats, before a second approach
	for i in 4:
		var s := bodies[i].body_size
		var shell := (bodies[i].get_node("Hurtbox") as CollisionShape3D).shape as CylinderShape3D
		check(is_equal_approx(s, [1.0, 1.30, 1.50, 0.55][i]) and bodies[i].scale.is_equal_approx(Vector3.ONE)
			and is_equal_approx(shell.radius, Spawn.RADIUS * s) and is_equal_approx(shell.height, Spawn.HEIGHT * s)
			and bodies[i]._handle._skin.at.basis.get_scale().is_equal_approx(Vector3.ONE * s),
			"size %s matches real collider and rendered VAT, never root scale" % s)
		check(targets[i].hits == 1 and is_equal_approx(targets[i].paid, [8.0, 10.8, 13.2, 8.0][i])
			and is_equal_approx(bodies[i].max_health, [28.0, 53.2, 86.8, 28.0][i]),
			"measured pool and one landed bite for rank or independent mini %d" % i)
	check(bodies[2]._bite_seconds < bodies[1]._bite_seconds and bodies[1]._bite_seconds < bodies[0]._bite_seconds,
		"higher explicit rank retimes the same jaw")
	# Do not reset the witness to a convenient posting after the bite. A
	# larger Hook/Strider has to set its shoulder and leave room for the nail.
	var landed := {}
	for beat in 100:
		await physics_frame
		for i in bodies.size():
			if bodies[i].state == "STROKE" and targets[i].hits == 2: landed[i] = true
		if landed.size() == bodies.size(): break
	check(landed.size() == bodies.size(), "ranked claws connect from the first bite's actual footing: %s" % [landed.keys()])
	for host in bodies: host.queue_free()
	for target in targets: target.queue_free()
	await frames(2)

func corpse_points(body: Spawn) -> Dictionary:
	# Decode incisor, striking tip and sole texels from the submitted draw,
	# including compression. A correctly sized slot alone can't prove this.
	var points := {}
	var played := {}
	PoseProbe.new(body)._vat(points, played)
	check(played.get("vat", {}).get("clip", "") == "death" and points.size() == 4,
		"form %d displays four addressed landmarks in the death VAT" % body.form)
	return points

func scaled_corpses() -> void:
	var slope := solid(Vector3(0, 4, 26), Vector3(12, 0.4, 10))
	slope.rotation.z = deg_to_rad(22.0)
	for row in [[{"form":0, "matriarch":true}, 3.2], [{"form":1, "rank":"elite"}, 1.3],
			[{"form":2, "rank":"boss"}, 1.5], [{"form":3, "hatchling":true}, 0.55]]:
		var spec: Dictionary = row[0]
		var size: float = row[1]
		var host := Spawn.new()
		host.configure(spec, 1, 1, 1)
		host.position = slope.position + Vector3.UP * 1.6
		field.add_child(host)
		for _tick in 60:
			await physics_frame
			if host.is_on_floor(): break
		check(host.contact_normal().dot(slope.basis.y) > 0.995 and host._squash > 0.5,
			"lethal landing loads the mantle on the measured slope")
		host.set_physics_process(false)
		var foot := host.global_position - Vector3.UP * host.contact_drop()
		var unit: Spawn = blob(host.form, false, false, Vector3(-24, 2, 26))
		unit.set_physics_process(false)
		var guest := Spawn.new()
		guest.replica = true
		guest.configure(spec, 1, 1, 1)
		field.add_child(guest)
		guest.set_physics_process(false)
		host.take_damage(10000, 0)
		unit.take_damage(10000, 0)
		# A first sighting *during* the compression. After that both seats
		# own their death playback; no more packets to mask a stuck squash.
		host._physics_process(0.05)
		unit._physics_process(0.05)
		guest.apply_snapshot(host.snapshot())
		var witness := corpse_points(host)
		var replay := corpse_points(guest)
		for key in witness:
			check(replay.has(key) and witness[key].distance_to(replay[key]) < 0.002,
				"first terminal packet places the %.2fx %s on the host's mantle" % [size, key])
		for step: float in [0.20, 0.25, 0.35]: # mid-collapse, last slice, hold
			for body: Spawn in [host, unit, guest]: body._physics_process(step)
			var authored := corpse_points(unit)
			for body: Spawn in [host, guest]:
				var points := corpse_points(body)
				for key in authored:
					var expected := foot + slope.basis * (unit.to_local(authored[key]) * size)
					check(points.has(key) and expected.distance_to(points[key]) < 0.005,
						"%.2fx %s at %.2fs, replica=%s: expected %s got %s" % [
							size, key, body._age, body.replica, expected, points.get(key)])
		for body: Spawn in [host, unit, guest]: body.queue_free()
		await frames(2)
	slope.queue_free()

func support_and_edge() -> void:
	var slope := solid(Vector3(26, 3.5, -19), Vector3(10, 0.4, 7))
	slope.rotation.z = deg_to_rad(22.0)
	var n := slope.basis.y
	var surface := slope.position + n * 0.2
	var grounded: Spawn = blob(2, false, true, surface + Vector3.UP * 0.5)
	await frames(56)
	var drawn: Transform3D = grounded._handle._skin.at
	var support_error := absf(n.dot(drawn.origin - surface))
	check(grounded.is_on_floor() and drawn.basis.y.dot(n) > 0.995 and support_error < 0.025,
		"draw sole meets measured incline while the hurt cylinder stays upright: %.4f m" % support_error)
	var cliff := solid(Vector3(23, 3.5, 4.0), Vector3(6, 0.5, 10))
	var quarry := Witness.new()
	quarry.position = Vector3(23, 3.76, -5)
	field.add_child(quarry)
	var runner: Spawn = blob(1, false, true, Vector3(23, 3.8, 6.2))
	follow(runner, quarry)
	var yaw_peak := 0.0
	var fell := false
	for _i in 160:
		var before := runner.rotation.y
		await physics_frame
		yaw_peak = maxf(yaw_peak, absf(angle_difference(runner.rotation.y, before)))
		fell = fell or runner.global_position.y < 3.72
	check(not fell and runner.position.z < 1.0 and runner.position.z >= -1.0 and quarry.hits == 0,
		"full-speed chase brakes on the last real ledge rather than walking out over a missing floor")
	# A chase reversal must not use a recoil/depenetration vector as its yaw.
	quarry.position = runner.position + Vector3.BACK * 3.0
	for _i in 30:
		var before := runner.rotation.y
		await physics_frame
		yaw_peak = maxf(yaw_peak, absf(angle_difference(runner.rotation.y, before)))
	check(yaw_peak < 0.17, "largest achieved yaw step was %.2f degrees" % rad_to_deg(yaw_peak))
	var base: Spawn = blob(0, false, false, Vector3(27, 0.03, 18))
	await frames(18)
	var top: Spawn = blob(0, false, false, base.position + Vector3.UP * 1.2)
	var skipped := false
	for _i in 140:
		await physics_frame
		skipped = skipped or top.get_collision_exceptions().has(base)
	check(not skipped and top.is_on_floor() and absf(top.position.y - base.position.y) < 0.05
		and Spawn._flat(top.position-base.position).length() >= Spawn.RADIUS * 1.9,
		"two solid crowd bodies shed a stacked landing sideways without crossing each other")
	print("BLOOD_SUPPORT slope_error_m=", support_error, " max_turn_deg=", rad_to_deg(yaw_peak))
	for actor in [slope, grounded, cliff, quarry, runner, top, base]: actor.queue_free()
	await frames(2)

func climb_basin_exit() -> void:
	var toe := Vector3(-17, 0, 18)
	var ramp := solid(toe, Vector3(6, 0.4, 8))
	ramp.rotation.x = deg_to_rad(38.0)
	ramp.position = toe - ramp.basis * Vector3(0, 0.2, 4)
	var hunter: Spawn = blob(1, false, true, toe + Vector3(0, 0.04, 0.8))
	var quarry := Witness.new()
	quarry.position = ramp.to_global(Vector3(0, 0.2, -2))
	field.add_child(quarry)
	await frames(24)
	# Feet are still on the flat bottom; the far end of a full-speed brake
	# lane is already 0.78 m above that plane. It isn't a missing floor.
	check(hunter.is_on_floor() and hunter._ground_ahead(Vector3.FORWARD, 1.8),
		"a continuous 38-degree exit supports the whole braking lane")
	follow(hunter, quarry)
	for tick in 240:
		await physics_frame
		if hunter.state == "BITE": break
	check(hunter.position.y > 2.0 and hunter.state == "BITE", "chase climbs from the basin bottom to a strike")
	for actor in [hunter, quarry, ramp]: actor.queue_free()
	await frames(2)

func crowd_pass() -> void:
	# A stationary live lead, followed nose-to-tail by two real pursuers. The
	# control has the same pace and posting, but no lead. A third lane closes
	# only the even seed's preferred (+X) shoulder with solid cover.
	var origin := Vector3(0, 0.03, -22)
	var gate := origin + Vector3.RIGHT * 9.0
	var open := origin + Vector3.LEFT * 9.0
	var fixtures: Array[Node] = []
	for x in [-3.4, 3.4]:
		fixtures.append(solid(origin + Vector3(x, 1, -2), Vector3(0.25, 2, 15)))
	fixtures.append(solid(gate + Vector3(0.85, 1, -2), Vector3(0.25, 2, 15)))
	var leads: Array[Spawn] = [blob(0, false, false, origin), blob(0, false, false, gate)]
	var hunters: Array[Spawn] = [blob(1, false, false, origin + Vector3.BACK * 1.40, 42),
		blob(2, false, false, origin + Vector3.BACK * 2.47, 42),
		blob(1, false, false, gate + Vector3.BACK * 1.40, 42),
		blob(1, false, false, open + Vector3.BACK * 1.40, 42)]
	var quarry: Array[Witness] = []
	for centre: Vector3 in [origin, gate, open]:
		var target := Witness.new()
		target.position = centre + Vector3.FORWARD * 7.5
		field.add_child(target)
		quarry.append(target)
	for i in hunters.size(): follow(hunters[i], quarry[maxi(0, i - 1)])
	var prev := PackedVector3Array()
	for hunter in hunters: prev.append(hunter.position)
	var crossing := PackedFloat32Array([INF, INF, INF, INF]) # at lead depth, not peak sway
	var touched := [false, false, false, false]
	var reached := [false, false, false, false]
	var max_step := 0.0
	var min_gap := INF
	var safe_feet := true
	var control_drift := 0.0
	var trace := OS.get_cmdline_user_args().has("--crowd-trace")
	for tick in 320:
		await physics_frame
		for i in hunters.size():
			var hunter := hunters[i]
			var at := hunter.position
			var x := at.x - (open.x if i == 3 else (gate.x if i == 2 else origin.x))
			max_step = maxf(max_step, Spawn._flat(at - prev[i]).length())
			prev[i] = at
			if at.z <= origin.z and not is_finite(crossing[i]): crossing[i] = x
			if hunter.state == "BITE": reached[i] = true
			for j in hunter.get_slide_collision_count():
				var hit := hunter.get_slide_collision(j)
				for k in hit.get_collision_count():
					if hit.get_collider(k) is Spawn and absf(hit.get_normal(k).y) < 0.5:
						touched[i] = true
			safe_feet = safe_feet and at.y > -0.02 and at.y < 0.19
			if i == 3:
				control_drift = maxf(control_drift, absf(x))
			else:
				var lead := leads[int(i == 2)]
				min_gap = minf(min_gap, Spawn._flat(at - lead.position).length())
				safe_feet = safe_feet and (x <= 0.85 - 0.125 - Spawn.RADIUS + 0.025 if i == 2
					else absf(x) <= 3.4 - 0.125 - Spawn.RADIUS + 0.025)
		min_gap = minf(min_gap, Spawn._flat(hunters[0].position - hunters[1].position).length())
		if trace and tick % 6 == 0: print("BLOOD_CROWD_TRACE tick=", tick, " feet=", prev)
		if not reached.has(false): break
	check(touched == [true, true, true, false], "only blocked hunters made real side contact with kin: %s" % [touched])
	check(is_finite(crossing[0]) and is_finite(crossing[1]) and crossing[0] * crossing[1] < 0.0
		and minf(absf(crossing[0]), absf(crossing[1])) > Spawn.RADIUS * 1.8,
		"queued hunters passed opposite shoulders at lead depth: %s" % [crossing])
	check(is_finite(crossing[2]) and crossing[2] < -Spawn.RADIUS * 1.8,
		"closing the preferred shoulder left a useful pass on the other side")
	check(not reached.has(false) and control_drift < 0.05,
		"every hunter reacquired and committed at the far end; no open-floor sidestep: %s" % [reached])
	check(min_gap > Spawn.RADIUS * 1.9 and max_step < 0.12 and safe_feet,
		"passes stay on the floor and outside cover, without crossing or skipping bodies")
	print("BLOOD_CROWD crossing_x=", crossing, " min_gap_m=", min_gap, " max_step_m=", max_step,
		" control_drift_m=", control_drift, " reached=", reached)
	for nodes in [hunters, leads, quarry, fixtures]:
		for node in nodes: node.queue_free()
	await frames(2)

func blocked_approaches() -> void:
	var centre := Vector3(18, 0.02, 18)
	# Two minis physically fit on opposite sides of the slat, but their
	# centre gap is already less than the bite's braking distance.
	var wall := solid(centre + Vector3.UP, Vector3(2.0, 2.0, 0.02))
	var hunter := Spawn.new()
	var quarry := Spawn.new()
	for mini: Spawn in [hunter, quarry]:
		mini.configure({"hatchling":true}, 1, 1, 1)
		mini.position = centre + Vector3.BACK * (0.28 if mini == hunter else -0.28)
		field.add_child(mini)
	follow(hunter, quarry)
	var flank := 0.0
	for tick in 300:
		await physics_frame
		flank = maxf(flank, absf(hunter.position.x - centre.x))
		if hunter.state == "BITE": break
	check(flank >= 1.0 and hunter.state == "BITE", "a close blocked bite rounds the slat before committing")
	for actor in [hunter, quarry, wall]: actor.queue_free()
	await frames(2)

	# There is no collider at the shop: the steering lanes, not a wall slide,
	# must lead around its inflated perimeter to an eligible fuse post.
	var volatile_hunter := Spawn.new()
	volatile_hunter.configure({"volatile":true, "safe_center":centre, "safe_radius":1.0}, 1, 1, 1)
	volatile_hunter.position = centre + Vector3.BACK * 7.0
	var witness := Witness.new()
	witness.position = centre + Vector3.FORWARD * 7.0
	field.add_child(volatile_hunter)
	field.add_child(witness)
	follow(volatile_hunter, witness)
	var nearest := INF
	for tick in 600:
		await physics_frame
		nearest = minf(nearest, Spawn._flat(volatile_hunter.position - centre).length())
		if volatile_hunter.state == "FUSE": break
	check(nearest >= 1.0 + Spawn.BLAST_RADIUS and volatile_hunter.state == "FUSE",
		"a volatile rounds protected shop ground and arms on the far side")
	for actor in [volatile_hunter, witness]: actor.queue_free()
	await frames(2)

func wall_and_practice_blast() -> void:
	var wall := solid(Vector3(-28, 1.5, 2), Vector3(2.8, 3, 0.35))
	var quarry := Witness.new()
	quarry.position = Vector3(-28, 0.02, -1)
	field.add_child(quarry)
	var hunter: Spawn = blob(1, false, true, Vector3(-28, 0.02, 5.8))
	follow(hunter, quarry)
	var flanked := 0.0
	var tunneled := false
	for _i in 300:
		await physics_frame
		var offset := hunter.global_position - wall.position
		flanked = maxf(flanked, absf(offset.x))
		tunneled = tunneled or (absf(offset.z) < 0.17 and absf(offset.x) < 1.39)
		if quarry.hits > 0: break
	check(not tunneled and flanked >= 1.4 and quarry.hits > 0, "a blocked pursuit rounds solid cover before striking")
	for node in [wall, quarry, hunter]: node.queue_free()
	await frames(2)
	var pad := Vector3(-28.0, 0.02, 5.0)
	var ordinary: Spawn = blob(0, false, false, pad + Vector3.RIGHT * 1.2)
	var training: Spawn = blob(0, false, false, pad + Vector3.LEFT * 1.2)
	training.set_meta(&"admin_practice", true)
	var source: Spawn = blob(2, true, false, pad)
	source.set_meta(&"admin_practice", true)
	var fighter = ranger(pad + Vector3.FORWARD * 1.4)
	follow(source, fighter)
	var old_hp: float = fighter.health
	await frames(105)
	check(ordinary.health == ordinary.max_health and (not is_instance_valid(training) or training.health < training.max_health)
		and fighter.health < old_hp, "practice rupture spares paid enemies but hits training kin and the fighter")
	for node in [ordinary, training, source, fighter]:
		if is_instance_valid(node): node.queue_free()
	await frames(2)

func check_guest_mount() -> void:
	var preview := SubViewport.new()
	preview.own_world_3d = true
	field.add_child(preview)
	var stage := Node3D.new()
	preview.add_child(stage)
	for seeded in [false, true]:
		var guest := Spawn.new()
		guest.configure({"form":2, "seed":953}, 1.0, 1.0, 1.0)
		guest.replica = true
		stage.add_child(guest)
		var snap := guest.snapshot()
		snap.s = "CHASE"
		if seeded: guest.apply_snapshot(snap, 10)
		var private_handle = guest._handle
		var hurtbox := guest.get_node("Hurtbox")
		stage.remove_child(guest)
		check(private_handle._skin.index == -1 and private_handle._form == null, "Private draw slot retires on detach")
		field.add_child(guest)
		if not seeded:
			check(not guest.visible, "An unannounced mounted replica stays hidden")
			guest.apply_snapshot(snap, 11)
		guest.pulse_receipt_hit()
		var live = guest._handle
		check(live != null and live._form.get_viewport() == field.get_viewport() and live._skin.index >= 0
			and live._form.live.count(live._skin) == 1 and live._skin.hit_left > 0.0,
			"Mounted Blood Spawn draws and receives impacts in the live viewport, seeded=%s" % seeded)
		check(guest.get_node("Hurtbox") == hurtbox and guest.collision_layer == 2,
			"Mount preserves the original replicated hurtbox")
		guest.free()
	preview.free()


func run() -> void:
	field = Node3D.new()
	root.add_child(field)
	current_scene = field
	check_guest_mount()
	solid(Vector3(0,-0.5,0),Vector3(80,1,80))
	var cadence_only := OS.get_cmdline_user_args().has("--cadence-only")
	var combined := OS.get_cmdline_user_args().has("--cadence-and-crowd")
	if cadence_only or combined or not OS.get_cmdline_user_args().has("--crowd-only"):
		var camera := cadence_studio() if (cadence_only or combined) and DisplayServer.get_name() != "headless" else null
		for swift in [false, true]: await cadence_route(swift, camera)
		if combined:
			if camera != null:
				var centre := Vector3(0, 0, -24.5)
				camera.size = 7.8
				camera.position = centre + Vector3(7, 11, 1)
				camera.look_at(centre)
				(field.get_node("CadenceCaption") as Label).text = "40% gait   |   Head-on split and reacquisition   |   1 m marks"
				var marker := Label3D.new()
				marker.text = "QUARRY"
				marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				marker.position = Vector3(0, 1.0, -29.5)
				field.add_child(marker)
			await crowd_pass()
		if cadence_only or combined:
			field.queue_free()
			await process_frame
			print("BLOOD_CADENCE_REGRESSION checks=", checks, " failures=", failures)
			quit(0 if failures == 0 else 1)
			return
	await crowd_pass()
	if OS.get_cmdline_user_args().has("--crowd-only"):
		print("BLOOD_CROWD_REGRESSION checks=", checks, " failures=", failures)
		quit(0 if failures == 0 else 1)
		return
	# A low blob on the left has line of sight. The body directly on the
	# opposite side of the right-hand wall does not, despite being nearer.
	solid(Vector3(1.12,1.35,0),Vector3(0.16,2.7,3.2))
	var hero = ranger(Vector3(0,0.03,-0.94))
	var demon := Demon.new()
	demon.mob_id = "hell_goat"
	demon.position = Vector3(-1.55,0.02,0.72)
	field.add_child(demon)
	demon.set_physics_process(false)
	var watcher := Watcher.new()
	watcher.mob_id = "hollow_warden"
	watcher.position = Vector3(0.35,0.02,1.55)
	field.add_child(watcher)
	watcher.set_physics_process(false)
	var clone := Clone.new()
	field.add_child(clone)
	clone.configure(8,1,true,"scene")
	clone.spawn_at(Vector3(-1.53,0.02,-0.67),Vector3.BACK)
	clone.set_physics_process(false)
	var kin = blob(2,false,false,Vector3(-0.70,0.02,1.47))
	kin.set_physics_process(false)
	var sheltered = blob(0,false,true,Vector3(1.80,0.03,0))
	sheltered.set_physics_process(false)
	var far = blob(3,false,true,Vector3(0.0,0.03,11.0))
	far.set_physics_process(false)
	await frames(3)
	var victims := [hero,watcher,demon,clone,kin,sheltered,far]
	var life := []
	for body in victims:
		body.max_health = 500.0
		body.health = 500.0
		life.append(float(body.health))
	var source = blob(1,true,true,Vector3(0,0.04,0.10))
	source.ruptured.connect(erupted)
	source.defeated.connect(fallen)
	follow(source,hero)
	var saw_fuse := false
	for tick in 240:
		await physics_frame
		if detonations > 0: break
		if is_instance_valid(source): saw_fuse = saw_fuse or source.state == "FUSE"
	check(saw_fuse,"contact gives the player a fuse before the area hit")
	check(detonations == 1 and defeats == 1,"the actual fuse resolves once and retires the charging body")
	for i in 5:
		check(is_instance_valid(victims[i]) and victims[i].health < life[i],
			"the radial hit crosses allegiance and damages %s" % [ ["player","watcher","demon","clone","Blood Spawn"][i] ])
	check(sheltered.health == life[5],"solid chamber cover blocks an otherwise in-range rupture")
	check(far.health == life[6],"a creature outside the pressure radius takes no damage")
	var after: float = hero.health
	await frames(12)
	check(hero.health == after and detonations == 1,"no second damage pass on an expended fuse")
	# A mortal wound inside the tell is a real counterplay, not a delayed
	# explosion from a queued timer. Flight/physics stay authoritative.
	var interrupted = blob(0,true,false,Vector3(0,0.03,0.22))
	interrupted.ruptured.connect(erupted)
	follow(interrupted,hero)
	var armed := false
	for i in 160:
		await physics_frame
		if is_instance_valid(interrupted) and interrupted.state == "FUSE": armed=true;break
	check(armed,"second volatile reaches its tell")
	if is_instance_valid(interrupted): interrupted.take_damage(10000,0,false)
	await frames(75)
	check(detonations == 1 and hero.health == after,"killing the armed blob prevents the pending blast")
	await pace_and_bite()
	await ranked_encounters()
	await scaled_corpses()
	await support_and_edge()
	await climb_basin_exit()
	await blocked_approaches()
	await wall_and_practice_blast()
	for form in 4:
		for swift in [false, true]: call_deferred("duel", form, swift)
	for i in 960:
		await physics_frame
		if finished_duels == 8: break
	check(finished_duels == 8, "all four forms finished the live duel at both paces")
	await replay_foley()
	# A guest can play both the reliable burst and repeated dead snapshots
	# without touching any gameplay pool on that machine.
	var remote = blob(3,true,true,Vector3(0,0.03,0.2))
	remote.mark_replica()
	var guest_hp: float = remote.health
	remote.take_damage(10000.0,0,false)
	check(remote.health == guest_hp,"a replica cannot book damage locally")
	remote.show_burst(remote.global_position,3.0)
	if is_instance_valid(remote): remote.show_burst(Vector3.ZERO,3.0)
	await frames(5)
	check(hero.health == after,"duplicate guest rupture presentation never hits the local player")
	field.queue_free()
	await process_frame
	print("BLOOD_SPAWN_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)
