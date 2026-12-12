extends SceneTree
## Real player receivers: ailments cannot bypass authority, survive a new life,
## stack fifty venom doses, or let a petrified owner's prediction keep running.
const Body = preload("res://scripts/warband/warband_body.gd")
const Limits = preload("res://scripts/net_limits.gd")
var failures := 0
var checks := 0
var field: Node3D

func _initialize() -> void: call_deferred("run")

func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("OCULAR_STATUS: " + why)

func actor(remote := false):
	var body := Body.new()
	body.authoritative = not remote
	field.add_child(body)
	body.configure(2 if remote else 1, "Ailment target", Vector3.ZERO)
	body.rig.set_armor(Body.ArmorData.SET_IDS.find("naked"))
	body.predicting = remote
	return body

func run() -> void:
	field = Node3D.new()
	root.add_child(field)
	var ground := StaticBody3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(50, 1, 50)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	ground.add_child(collider)
	ground.position.y = -0.5
	field.add_child(ground)
	var host = actor()
	var guest = actor(true)
	guest.position.x = 20.0
	await physics_frame
	await physics_frame
	for body in [host, guest]:
		body.velocity.y = -0.01
		body.move_and_slide()
	var life: float = host.health
	for _i in 50: host.apply_hostile_status("poison", 5.0, 4.0, 96)
	for delta in [0.37, 0.63, 0.91, 3.09]: host.afflictions.advance(host, delta)
	check(is_equal_approx(life - host.health, 20.0), "fifty refreshed bites still deal exactly one five-second poison dose")
	host.afflictions.advance(host, 1.0)
	check(is_equal_approx(life - host.health, 20.0), "the final poison remainder is paid once, never after expiry")
	host.health = host.max_health
	host.apply_hostile_status("poison", 1.25, 4.0, 96)
	for _i in 5: host.afflictions.advance(host, 0.25)
	check(is_equal_approx(host.max_health - host.health, 5.0), "fractional venom lifetime pays its short final tick")
	host.clear_hostile_status()
	host.rig.set_armor(Body.ArmorData.SET_IDS.find("plate"))
	host.health = host.max_health
	host.take_damage(20.0, 96, false, false)
	var protected: float = host.max_health - host.health
	host.health = host.max_health
	host.apply_hostile_status("corrosion", 3.0, 0.5, 96)
	host.take_damage(20.0, 96, false, false)
	var corroded: float = host.max_health - host.health
	check(corroded > protected and corroded < 20.0, "corrosion weakens equipped armor without deleting it or amplifying beyond an unarmored hit")
	host.afflictions.advance(host, 3.0)
	host.health = host.max_health
	host.take_damage(20.0, 96, false, false)
	check(is_equal_approx(host.max_health - host.health, protected), "armor protection returns when the vitreous film expires")
	for seconds in [0.5, 1.0, 1.25, 3.0]:
		host.clear_hostile_status()
		host.apply_hostile_status("petrify", seconds, 0.0, 96)
		var at: Vector3 = host.global_position
		for _i in roundi(seconds / 0.05) - 1:
			host.update_input(Vector2.RIGHT, true)
			host.press_jump(false)
			host.step(0.05, [])
		check(Vector2(host.position.x - at.x, host.position.z - at.z).length() < 0.01
			and not host.jump_requested and host.combat.stagger_time > 0.0,
			"petrification blocks movement and jumps for the requested %.2f seconds" % seconds)
		host.step(0.1, [])
		check(host.afflictions.petrify_left <= 0.0 and host.combat.stagger_time <= 0.0,
			"the %.2f-second stare releases the player's actions" % seconds)
		host.update_input(Vector2.RIGHT, true)
		host.step(0.1, [])
		check(host.velocity.x > 0.0, "movement resumes after the stare without another reset")
	host.clear_hostile_status()
	host.apply_hostile_status("petrify", 9.0, 0.0, 96)
	check(is_equal_approx(host.afflictions.petrify_left, 3.0), "stare cannot exceed its three-second upper bound")
	host.apply_hostile_status("poison", 4.0, 3.0, 96)
	host.apply_hostile_status("corrosion", 4.0, 0.4, 96)
	var packet: Array = bytes_to_var(var_to_bytes(host.pack_body_snapshot()))
	var sample := Body.unpack_body_snapshot(packet)
	sample.peer = 2
	guest.apply_snapshot(sample, 10)
	check(not guest.prediction_active() and guest.afflictions.petrify_left > 0.0,
		"a petrified guest stops prediction from the authoritative body packet")
	var copy_life: float = guest.health
	guest.apply_hostile_status("poison", 100.0, 1000.0, 96)
	check(Limits.message_size([100, [[1, packet]]]) <= Limits.PAYLOAD, "all three ailments fit the complete body RPC budget")
	guest.afflictions.advance(guest, 20.0)
	check(guest.health == copy_life and guest.afflictions.poison_left <= 4.0,
		"a replica neither applies a new ailment nor simulates venom damage")
	host.clear_hostile_status()
	sample = host.snapshot()
	sample.peer = 2
	guest.apply_snapshot(sample, 11)
	check(guest.prediction_active() and guest.afflictions.packet() == null,
		"the terminal status sample clears all effects and restores owner prediction")
	host.apply_hostile_status("poison", 4.0, 4.0, 96)
	host.apply_hostile_status("corrosion", 4.0, 0.5, 96)
	host.apply_hostile_status("petrify", 2.0, 0.0, 96)
	host.enter_downed(96)
	check(host.afflictions.packet() == null, "downing clears venom, corrosion and paralysis before any finisher tick")
	host.revive_from_downed()
	check(host.afflictions.packet() == null and host.combat.stagger_time == 0.0, "revival never inherits hostile control locks")
	host.god_mode = true
	host.apply_hostile_status("petrify", 2.0, 0.0, 96)
	host.apply_hostile_status("poison", 4.0, 4.0, 96)
	check(host.afflictions.packet() == null, "development invulnerability also blocks hostile ailments")
	field.queue_free()
	await process_frame
	await process_frame
	print("OCULAR_STATUS_REGRESSION checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
