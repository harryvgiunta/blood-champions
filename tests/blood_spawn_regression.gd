extends SceneTree
## Physical encounter, not a synthetic damage event: a volatile charges the
## player's capsule, arms and bursts in reach of a watcher, demon, clone and kin.
## A wall shelters a fifth body. Crossing interest twice must not detonate again.
const Spawn = preload("res://scripts/roguelite/blood_spawn.gd")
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

func blob(form: int, unstable: bool, swift: bool, at: Vector3):
	var body := Spawn.new()
	count += 1
	body.name = "BloodSpawn_%d" % count
	body.configure({"kind":"blood_spawn","form":form,"volatile":unstable,"fast":swift,"seed":count},1.0,1.0,1.0)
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

func run() -> void:
	field = Node3D.new()
	root.add_child(field)
	current_scene = field
	solid(Vector3(0,-0.5,0),Vector3(80,1,80))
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
	await support_and_edge()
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
