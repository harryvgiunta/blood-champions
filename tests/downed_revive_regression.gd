extends SceneTree
## GHOST OF THE WARBAND - the 10% overkill rule, the DOWNED body, the backwards
## crawl and the human five-second revive channel.
##
## Everything here runs on real `ArenaActor` bodies in a real scene tree and goes
## through the real damage funnels (`receive_melee` -> `take_damage`), because the
## rule being tested is where the damage lands, not what a helper returns. The
## crawl is driven by real physics frames, so a body that is not moved through its
## own collision cannot pass.

const Actor = preload("res://scripts/warband/warband_body.gd")
const Crawl = preload("res://scripts/warband/crawl_to_safety.gd")
const Revive = preload("res://scripts/warband/revive_channel.gd")
const Contracts = preload("res://scripts/warband/warband_contracts.gd")

## A blow the victim did not land itself: `receive_melee` refuses `source == slot`.
const KILLER_SLOT := 7

var failures := 0
var checks := 0
var scene: Node3D
var _downed_starts := 0
var _downed_ends := 0
var _kill_slots: Array = []
var _kill_sources: Array = []
var _cancels: Array = []

func _initialize() -> void:
	call_deferred("run")

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("DOWNED_REVIVE_FAIL  ",message)

func _frames(count: int) -> void:
	for frame in count:
		await physics_frame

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

## A live authoritative fighter. `slot` must be set before the node enters the
## tree: the rig's armour and the combat source id are bound in `_ready`.
func make_actor(slot: int, peer: int, point: Vector3):
	var body = Actor.new()
	body.slot = slot
	body.authoritative = true
	# This suite specifically exercises single-hit downed transitions & revives.
	body.one_health_grace_seconds = 0.0
	scene.add_child(body)
	body.configure(peer,"Downed %d" % slot,point)
	body.downed_started.connect(func(_slot: int): _downed_starts += 1)
	body.downed_ended.connect(func(_slot: int): _downed_ends += 1)
	body.killed.connect(func(killed_slot: int, source: int):
		_kill_slots.append(killed_slot)
		_kill_sources.append(source))
	return body

## A melee blow from five metres along +x: the crawl must run the other way.
func hit_from_plus_x(actor, amount: float) -> int:
	return actor.receive_melee(amount,KILLER_SLOT,actor.global_position + Vector3(5.0,0.0,0.0))

## The reason string of the most recent broken channel.
func _last_cancel_reason() -> String:
	if _cancels.is_empty():
		return ""
	return str(_cancels[_cancels.size()-1].reason)

func run() -> void:
	scene = Node3D.new()
	root.add_child(scene)
	box(Vector3(60,1,120),Vector3(0,-0.5,10))

	# --- the 10% overkill rule ---------------------------------------------
	# A bare fighter must take a blow at face value, or the boundary checks below
	# would be measuring armour instead of the rule.
	var exact = make_actor(1,101,Vector3(0,0,0))
	exact.rig.apply_loadout(preload("res://scripts/player_state.gd").build_loadout("staff_fire", "", {}))
	check(exact.combat.begin_staff(), "the standing player can attack with the equipped staff")
	exact.ability.cancel()
	check(is_zero_approx(exact.rig.damage_reduction(false)),"A bare fighter takes a blow at face value")
	hit_from_plus_x(exact,100.0)
	check(exact.downed,"A hit that overkills by exactly 0 downs the body")
	check(exact.alive,"A downed body is still alive enough to exist")
	check(is_zero_approx(exact.health),"A downed body sits at zero health")
	check(exact.health_state == Contracts.HealthState.DOWNED,"The health state is DOWNED, not DEAD")
	check(_downed_starts == 1,"downed_started fires once for one fall")

	var ten = make_actor(2,102,Vector3(0,0,4))
	hit_from_plus_x(ten,110.0)
	check(ten.downed and ten.alive,"A hit that overkills by exactly 10% still downs")

	# A campaign body is never killed by the blow itself: a lethal hit of any size
	# puts it on its chest, and the next blow - or the bleed clock - is what ends it.
	var heavy = make_actor(3,103,Vector3(0,0,8))
	var kills_before := _kill_slots.size()
	hit_from_plus_x(heavy,110.1)
	check(heavy.alive and heavy.downed,"A hit that overkills by 10.1% still only downs the body")
	check(heavy.health_state == Contracts.HealthState.DOWNED,"The downed body is DOWNED")
	check(_kill_slots.size() == kills_before,"no death is filed for a blow on its feet")
	hit_from_plus_x(heavy,1.0)
	check(not heavy.alive and not heavy.downed,"the next blow that lands ends it")
	check(heavy.health_state == Contracts.HealthState.DEAD,"A killed body is DEAD")
	check(_kill_slots.size() == kills_before + 1 and heavy.slot in _kill_slots,"killed fires for a real death")

	var soft = make_actor(4,104,Vector3(0,0,12))
	hit_from_plus_x(soft,40.0)
	check(is_equal_approx(soft.health,60.0) and soft.alive and not soft.downed,
		"A 40 damage hit on 100 health leaves the body standing at 60")

	# --- slow regeneration --------------------------------------------------
	# Every standing warband body knits one point of health every five seconds,
	# and nothing at all while it is on the ground.
	for tick in 49:
		soft.step(0.1,[soft])
	check(is_equal_approx(soft.health,60.0),"4.9 s on its feet heals nothing")
	soft.step(0.1,[soft])
	check(is_equal_approx(soft.health,61.0),
		"five seconds on its feet heals the contract's single point")
	for tick in 50:
		soft.step(0.1,[soft])
	check(is_equal_approx(soft.health,62.0),"the next point takes another five seconds")

	# --- a downed body cannot act ------------------------------------------
	check(exact.combat.attack_progress >= 1.0 - 0.001,"A downed body has no swing in flight")
	check(not exact.rig.is_melee(),"The rig holds no melee pose while downed")
	exact.set_block(true,Vector3.FORWARD)
	check(not exact.combat.blocking,"A downed body cannot raise a guard")
	check(not exact.combat.begin_staff() and not exact.ability.active, "a downed player cannot cast the same staff attack")
	exact.press_jump(true)
	check(not exact.jump_requested,"A downed body cannot jump or roll")
	check(exact.collision_layer != 0,"A downed body keeps its collision")
	check(exact.rig.visible,"A downed body keeps its model")
	var starts_before := _downed_starts
	exact.enter_downed(1)
	check(_downed_starts == starts_before,"Entering downed twice emits downed_started once")
	exact.step(1.0/60.0,[exact])
	check(exact.downed and exact.combat.attack_progress >= 1.0 - 0.001 and exact.jump_requested == false,
		"A downed tick advances nothing a body could act with")
	for tick in 100:
		exact.step(0.1,[exact])
	check(exact.downed and is_zero_approx(exact.health),
		"A downed body regenerates nothing: the bleed clock is its only clock")

	# --- the finisher rule --------------------------------------------------
	var chip = make_actor(5,105,Vector3(0,0,16))
	hit_from_plus_x(chip,100.0)
	check(chip.downed,"The chip fixture is downed before the follow-up")
	hit_from_plus_x(chip,5.0)
	check(not chip.alive and not chip.downed,
		"any blow on a downed body is a finisher: there is no chip damage on the floor")
	check(chip.health_state == Contracts.HealthState.DEAD,"The finished body is DEAD")

	# A downed player crawls on their own input, and only then.
	var crawler = make_actor(6,106,Vector3(0,0,20))
	hit_from_plus_x(crawler,100.0)
	var crawl = Crawl.new()
	scene.add_child(crawl)
	check(crawl.attach(crawler),"A downed body accepts a crawl")
	crawler.move_direction = Vector2.ZERO

	var manual_start: Vector3 = crawler.global_position
	await _frames(30)
	check(crawler.global_position.distance_to(manual_start) < 0.001,
		"A soul's downed body does not slide with no key held")
	crawler.move_direction = Vector2(-1.0,0.0)
	await _frames(60)
	check(crawler.global_position.x < manual_start.x - 0.5,
		"and one second of held keys drags it along the key's bearing")
	check(absf(crawler.global_position.z - manual_start.z) < 0.2,
		"The crawl stays on its bearing instead of wandering")
	crawler.move_direction = Vector2.ZERO

	crawler.revive_from_downed()
	check(not crawler.downed
		and is_equal_approx(crawler.health, 100.0 * Contracts.REVIVE_HEALTH_FRACTION),
		"A revive stands the body up on a twentieth of its pool")
	check(crawler.health_state == Contracts.HealthState.ALIVE and crawler.alive,
		"A revived body is ALIVE again")
	check(_downed_ends == 1,"downed_ended fires on a revive")
	var revived_at: Vector3 = crawler.global_position
	await _frames(30)
	check(crawler.global_position.distance_to(revived_at) < 0.01,"The crawl stops when the body is revived")

	var standing = make_actor(9,109,Vector3(0,0,28))
	var stand_crawl = Crawl.new()
	scene.add_child(stand_crawl)
	check(stand_crawl.attach(standing),"A standing body can be given a crawl")
	var stand_at: Vector3 = standing.global_position
	await _frames(30)
	check(standing.global_position.distance_to(stand_at) < 0.001,"A standing body is never moved by the crawl")

	# A wall on the soul's crawl line stops it: the drag uses the body's capsule.
	var walled = make_actor(10,110,Vector3(0,0,-20))
	box(Vector3(0.6,3,6),Vector3(-1.2,1.5,-20))
	hit_from_plus_x(walled,100.0)
	var wall_crawl = Crawl.new()
	scene.add_child(wall_crawl)
	wall_crawl.attach(walled)
	walled.move_direction = Vector2(-1.0,0.0)
	await _frames(120)
	check(walled.global_position.x < -0.25 and walled.global_position.x > -0.95,
		"The crawl slides up to the wall and stops instead of passing through it")
	walled.move_direction = Vector2.ZERO

	# --- the human five second revive --------------------------------------
	var patient = make_actor(11,111,Vector3(0,0,52))
	hit_from_plus_x(patient,100.0)
	var healer = make_actor(12,1,patient.global_position + Vector3(2.0,0,0))
	var channel = Revive.new()
	scene.add_child(channel)
	channel.set_bodies([healer,patient])
	var revived: Array = []
	channel.complete.connect(func(_peer: int, actor): revived.append(actor))
	channel.cancelled.connect(func(peer: int, _target, reason: String): _cancels.append({"peer": peer, "reason": reason}))
	check(channel.begin(1,patient),"A human peer opens a revive from two metres")
	check(is_zero_approx(channel.progress(1)),"A fresh channel reads zero")
	var ends_before_channel := _downed_ends
	for tick in 49:
		channel.tick(0.1)
	check(patient.downed,"4.9 s of channel is not enough")
	check(absf(channel.progress(1) - 0.98) < 0.001,"Progress reads back the channel's share of five seconds")
	check(_downed_ends == ends_before_channel,"A half held channel stands nobody up")
	var ends_before := _downed_ends
	var finished: Dictionary = channel.tick(0.1)
	check(not patient.downed,"One more tenth of a second revives the body")
	check(is_equal_approx(patient.health, 100.0 * Contracts.REVIVE_HEALTH_FRACTION),
		"and the revived body comes back on a twentieth of its pool (%.1f)" % patient.health)
	check(is_equal_approx(patient.health, WarbandContracts.REVIVE_HEALTH_FRACTION * 100.0),
		"a revive restores the contract's share of max health")
	check(patient.alive and patient.health_state == Contracts.HealthState.ALIVE,"The revived body is ALIVE")
	check(not channel.channeling(1),"The channel closes when it completes")
	check(revived.has(patient) and (finished.get("revived",[]) as Array).has(patient),
		"Completion reports the body it stood up")
	check(_downed_ends == ends_before + 1,"The revive emits downed_ended exactly once")

	var far_patient = make_actor(13,113,Vector3(0,0,58))
	hit_from_plus_x(far_patient,100.0)
	var guest = make_actor(15,115,far_patient.global_position + Vector3(1.0,0,0))
	channel.set_bodies([healer,guest,far_patient])
	check(not channel.begin(0,far_patient),"Peer zero cannot borrow a human's hands")
	check(channel.begin(115,far_patient),"the guest opens a channel from reach")
	check(not channel.begin(1,far_patient),"the distant host cannot use the guest's reach")
	check(not channel.channeling(1) and channel.channeling(115),"the refusal leaves the guest's channel open")
	channel.set_bodies([healer,far_patient])
	channel.tick(0.1)
	check(not channel.channeling(115) and _last_cancel_reason() == Revive.REASON_REVIVER_LOST,
		"disconnecting the guest cancels their hold")

	# A wall or a blow breaks a human hold without erasing the patient.
	var ally_channel = Revive.new()
	scene.add_child(ally_channel)
	var ally_patient = make_actor(20,120,Vector3(0,0,-30))
	hit_from_plus_x(ally_patient,100.0)
	var ally = make_actor(21,121,ally_patient.global_position + Vector3(1.2,0,0))
	ally_channel.set_bodies([ally,ally_patient])
	check(ally_channel.begin(121,ally_patient),"a nearby player starts a rescue")
	ally_channel.tick(2.0)
	var wall := box(Vector3(0.12,2,2), (ally.global_position + ally_patient.global_position) * 0.5 + Vector3.UP)
	await _frames(2)
	ally_channel.tick(0.1)
	check(not ally_channel.channeling(121) and ally_patient.downed,
		"a solid wall breaks a channel while the bodies are still within reach")
	check(not ally_channel.begin(121, ally_patient), "a wall prevents reopening the channel")
	wall.queue_free()
	await _frames(2)
	var results: Array = []
	ally_channel.resolved.connect(func(peer: int, id: int, target_peer: int, reason: String):
		results.append([peer, id, target_peer, reason]))
	check(ally_channel.begin(121, ally_patient, 81), "clear hands can start again")
	ally_channel.tick(2.0)
	hit_from_plus_x(ally,5.0)
	ally_channel.tick(0.1)
	check(not ally_channel.channeling(121) and results == [[121, 81, 120, Revive.REASON_HURT]],
		"a hit stops the exact hold, even with the same patient still nearby")
	check(ally_channel.begin(121, ally_patient, 82), "a fresh hold gets a fresh clock after a hit")
	ally_channel.tick(2.0)
	check(not ally_channel.release(121, 81, 120) and not ally_channel.release(121, 82, 111)
		and ally_channel.channeling(121), "a different press or patient cannot release this hold")
	check(ally_channel.release(121, 82, 120) and results.back() == [121, 82, 120, Revive.REASON_RELEASED],
		"the matching release ends the hold")
	check(ally_channel.begin(121, ally_patient, 83), "the same patient can be rescued on the next press")
	ally_channel.tick(4.9)
	check(ally_patient.downed, "the new press inherits no progress")
	ally_channel.tick(0.1)
	check(not ally_patient.downed and results.back() == [121, 83, 120, ""],
		"an uninterrupted hold stands the patient up and reports only that hold as complete")
	check(is_equal_approx(ally_patient.health,
		WarbandContracts.REVIVE_HEALTH_FRACTION * ally_patient.max_health),
		"a rescued body comes back on a twentieth of its pool (%.1f)" % ally_patient.health)

	# Breaking the channel restarts the clock: five seconds must be continuous.
	var walker_patient = make_actor(16,116,Vector3(0,0,64))
	hit_from_plus_x(walker_patient,100.0)
	var walker = make_actor(17,3,walker_patient.global_position + Vector3(2.0,0,0))
	channel.set_bodies([walker,walker_patient])
	check(channel.begin(3,walker_patient),"A human opens a channel on a nearby downed body")
	channel.tick(1.0)
	check(absf(channel.progress(3) - 0.2) < 0.001,"One second of channel is a fifth of the contract")
	walker.global_position = walker_patient.global_position + Vector3(6.0,0,0)
	channel.tick(0.1)
	check(not channel.channeling(3) and walker_patient.downed,"Walking out of reach cancels the channel")
	check(is_zero_approx(channel.progress(3)),"A cancelled channel reads zero, not its old progress")
	check(_last_cancel_reason() == Revive.REASON_OUT_OF_REACH,"The cancel names the out-of-reach reason")
	walker.global_position = walker_patient.global_position + Vector3(1.5,0,0)
	check(channel.begin(3,walker_patient),"A human can reopen the channel after being refused")
	channel.tick(2.0)
	walker.enter_downed(-1)
	channel.tick(0.1)
	check(not channel.channeling(3) and walker_patient.downed,"A downed reviver loses the channel")
	check(_last_cancel_reason() == Revive.REASON_REVIVER_DOWNED,"The cancel names the downed reviver")
	var last_healer = make_actor(31,31,walker_patient.global_position + Vector3(0,0,1.5))
	channel.set_bodies([last_healer,walker_patient])
	check(channel.begin(31,walker_patient), "another standing peer starts their own hold")
	channel.tick(4.9)
	hit_from_plus_x(walker_patient,1.0)
	channel.tick(0.1)
	check(not walker_patient.alive and not channel.channeling(31) and _last_cancel_reason() == Revive.REASON_DEAD,
		"even the last tenth cannot stand up a finished patient")

	# --- bleeding out -------------------------------------------------------
	var bleeder = make_actor(18,118,Vector3(0,0,70))
	hit_from_plus_x(bleeder,100.0)
	check(bleeder.downed,"The bleed fixture is downed")
	for tick in 299:
		bleeder.step(0.1,[bleeder])
	check(bleeder.downed and bleeder.alive,"29.9 s on the ground does not kill a downed body")
	bleeder.step(0.1,[bleeder])
	check(not bleeder.alive and not bleeder.downed,"30 s of bleed kills the body with no further hit")
	check(bleeder.health_state == Contracts.HealthState.DEAD,"The bled out body is DEAD")
	check(_kill_slots.has(18) and int(_kill_sources[_kill_slots.rfind(18)]) == KILLER_SLOT,
		"Bleeding out credits the slot that put the body down")

	# --- the town keeps its own ---------------------------------------------
	# A body knocked down on the square's ground is never carried off: the bleed
	# clock runs out into a stand-up instead of a death, and a blow on the body
	# cannot finish it. That is what lets a co-op party scrap in the town - which
	# it may - without a player losing their session to it.
	var town_body = make_actor(24,124,Vector3(0,0,80))
	town_body.home_ground = true
	hit_from_plus_x(town_body,100.0)
	check(town_body.downed and town_body.alive,"A blow on town ground downs the body as it would anywhere")
	var kills_before_town := _kill_slots.size()
	hit_from_plus_x(town_body,500.0)
	check(town_body.downed and town_body.alive,
		"and a finisher on the square does not end it")
	check(_kill_slots.size() == kills_before_town,"no death is filed for a blow in the town")
	for tick in 300:
		town_body.step(0.1,[town_body])
	check(not town_body.downed and town_body.alive,
		"the town's own clock stands the body back up")
	check(is_equal_approx(town_body.health,
		WarbandContracts.REVIVE_HEALTH_FRACTION * town_body.max_health),
		"on the contract's revive share (%.1f of %.1f)" % [
			town_body.health, town_body.max_health])
	check(town_body.health_state == Contracts.HealthState.ALIVE,
		"and the roster reads ALIVE again")
	check(town_body.home_ground == false,
		"the town's hold is cleared once the body is on its feet")
	# Off the square's ground the same body is the campaign's again.
	var wild_body = make_actor(25,125,Vector3(0,0,84))
	hit_from_plus_x(wild_body,100.0)
	for tick in 300:
		wild_body.step(0.1,[wild_body])
	check(not wild_body.alive,
		"a body downed off the square still bleeds out")

	# A run can hold a downed player past the normal bleed clock.
	var soul_body = make_actor(30,130,Vector3(0,0,104))
	soul_body.roguelite_hold_downed = true
	hit_from_plus_x(soul_body,100.0)
	for tick in 320:
		soul_body.step(0.1,[soul_body])
	check(soul_body.downed and soul_body.alive,
		"a run keeps the player down past the normal thirty-second bleed clock")

	# --- a replica reads the downed state back off the wire -----------------
	# The snapshot shape is unchanged: a body at zero health that is still alive
	# is downed, so no new field (and no extra datagram bytes) was needed.
	var replica = make_actor(19,111,Vector3(0,0,76))
	replica.authoritative = false
	var wire: Dictionary = patient.snapshot()
	wire["health"] = 0.0
	wire["alive"] = true
	replica.apply_snapshot(wire,1,[])
	check(replica.downed and replica.alive,"A replica reads a zero health living body as downed")
	check(replica.health_state == Contracts.HealthState.DOWNED,"The replica's health state is DOWNED")
	wire["health"] = 50.0
	replica.apply_snapshot(wire,2,[])
	check(not replica.downed and replica.health_state == Contracts.HealthState.ALIVE,
		"A replica stands the body back up when the revive reaches it")

	print("DOWNED_REVIVE_REGRESSION checks=%d failures=%d" % [checks,failures])
	quit(0 if failures == 0 else 1)
