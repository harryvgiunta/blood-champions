extends SceneTree
## Real player damage paths, stepped without waiting a wall-clock minute.
const Body = preload("res://scripts/warband/warband_body.gd")
const SOURCE := 99
var field: Node3D
var checks := 0
var failures := 0
var next_slot := 1

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("ONE_HEALTH_GRACE_FAIL " + why)

func actor(authority := true):
	var body := Body.new()
	body.slot = next_slot
	next_slot += 1
	body.authoritative = authority
	field.add_child(body)
	body.configure(body.slot + 1, "Grace target", Vector3(body.slot * 3.0, 0.0, 0.0))
	body.rig.set_armor(Body.ArmorData.SET_IDS.find("naked"))
	body.rig.set_weapon("bow")
	body.rig.set_shield(false)
	body.process_mode = Node.PROCESS_MODE_DISABLED
	body.velocity.y = -0.01
	body.move_and_slide()
	return body

func advance(body, seconds: float) -> void:
	var ticks := floori(seconds / 0.25)
	for _tick in ticks:
		body.step(0.25, [])
	var remainder := seconds - ticks * 0.25
	if remainder > 0.0:
		body.step(remainder, [])

func hurt(body, amount: float) -> void:
	body.take_damage(amount, SOURCE, false, false)

func burst_and_boundaries() -> void:
	var body = actor()
	body.health = 20.0
	hurt(body, 19.0)
	check(body.health == 1.0 and not body.downed, "the first hit reaches one HP normally")
	var serial: int = body._hit_serial
	for _pellet in 8:
		body.receive_ranged(10.0, SOURCE, false, Vector3.FORWARD)
	body.receive_melee(10.0, SOURCE, body.global_position + Vector3.RIGHT * 3.0)
	hurt(body, 1000.0)
	check(body.health == 1.0 and not body.downed and body._hit_serial == serial,
		"same-frame ranged, melee and direct follow-ups cannot hurt or stagger the player")
	body.ward_seconds = 1.0
	body.ward_absorb = 1.0
	body.ward_stamina_scale = 1.0
	body.stamina = 100.0
	hurt(body, 100.0)
	check(body.stamina == 100.0, "an immune follow-up cannot charge the energy ward")
	body.ward_seconds = 0.0
	body.apply_hostile_status("poison", 0.25, 100.0, SOURCE)
	body.afflictions.advance(body, 0.25)
	check(body.health == 1.0, "poison damage uses the same immunity gate")
	check(is_equal_approx(body.heal_from_hit(9.0), 9.0), "healing still works during grace")
	advance(body, 0.499)
	hurt(body, 100.0)
	check(body.health == 10.0 and not body.downed, "grace lasts through 0.499 seconds even after healing")
	advance(body, 0.001)
	hurt(body, 1.0)
	check(body.health == 9.0, "damage resumes at 0.5 seconds; blocked hits did not extend grace")
	advance(body, 119.499)
	body.health = 2.0
	hurt(body, 1.0)
	hurt(body, 0.25)
	check(body.health == 0.75, "reaching one HP again at 119.999 seconds grants no second window")
	advance(body, 0.001)
	body.health = 2.0
	hurt(body, 1.0)
	hurt(body, 100.0)
	check(body.health == 1.0 and not body.downed, "a fresh crossing at exactly 120 seconds can trigger again")
	body.free()

func threshold_and_mitigation() -> void:
	var body = actor()
	body.health = 2.0
	body.take_damage(1.0, body.slot, false, false)
	hurt(body, 0.0)
	body.ward_seconds = 1.0
	body.ward_absorb = 1.0
	body.ward_stamina_scale = 1.0
	hurt(body, 1.0)
	check(body.health == 2.0, "self hits, zero damage and full absorption cannot reach the threshold")
	body.ward_absorb = 0.5
	hurt(body, 2.0)
	check(body.health == 1.0 and not body.downed, "grace uses health after mitigation, not incoming damage")
	body.ward_seconds = 0.0
	hurt(body, 10.0)
	check(body.health == 1.0, "rejected and fully absorbed hits did not consume the first grace window")
	body.free()
	body = actor()
	body.health = 2.0
	body.receive_melee(1.25, SOURCE, body.global_position + Vector3.RIGHT * 3.0, false, false)
	hurt(body, 1.0)
	check(body.health == 0.75 and not body.downed, "fractional damage crossing below one HP also protects the survivor")
	body.free()
	body = actor()
	body.health = 25.0
	hurt(body, 1000.0)
	check(not body.downed and body.alive and is_equal_approx(body.health, 1.0),
		"a directly lethal burst clamps the standing player to 1 HP and triggers temporary grace")
	hurt(body, 1000.0)
	check(not body.downed and is_equal_approx(body.health, 1.0),
		"follow-up lethal hits during the 0.5s immunity window cannot kill the saved player")
	advance(body, 0.5)
	hurt(body, 1000.0)
	check(body.downed and body.health == 0.0,
		"once grace expires, a lethal blow downs the player while on cooldown")
	hurt(body, 1.0)
	check(not body.alive, "a downed body gains no grace against its finisher")
	body.free()
	# Summoned clones (The Bois) never receive the player death-gate save.
	body = actor()
	body.is_boy = true
	hurt(body, 1000.0)
	check(body.downed and body.health == 0.0, "summoned clones do not trigger player death-gate grace")
	body.free()

func player_and_authority_isolation() -> void:
	var first = actor()
	var second = actor()
	for body in [first, second]:
		body.health = 2.0
		hurt(body, 1.0)
		hurt(body, 50.0)
	check(first.health == 1.0 and second.health == 1.0,
		"two players can independently trigger protection on the same frame")
	var guest = actor(false)
	guest.predicting = true
	var sample: Dictionary = second.snapshot()
	sample.peer = guest.peer_id
	guest.apply_snapshot(sample, 1)
	hurt(guest, 1000.0)
	advance(guest, 0.5)
	check(guest.health == 1.0 and not guest.downed, "a guest reads the protected health without resolving damage locally")
	advance(first, 0.5)
	hurt(first, 1.0)
	hurt(second, 1.0)
	check(first.downed and not second.downed and second.health == 1.0,
		"one player's elapsed window cannot expire another player's protection")
	first.free()
	second.free()
	guest.free()

func lifecycle_keeps_cooldown() -> void:
	var body = actor()
	body.health = 2.0
	hurt(body, 1.0)
	body.enter_downed(SOURCE)
	body.revive_from_downed()
	hurt(body, body.health - 1.0)
	hurt(body, 1.0)
	check(body.downed, "revival clears active grace but cannot refresh its cooldown")
	body.roguelite_hold_downed = true
	advance(body, 60.0)
	body.revive_from_downed()
	hurt(body, body.health - 1.0)
	hurt(body, 1.0)
	check(body.downed, "a clear-floor revive during the cooldown gives no new grace")
	body.roguelite_hold_downed = false
	hurt(body, 1.0)
	check(not body.alive, "a finisher still ends the downed body")
	advance(body, 59.999)
	body.revive()
	hurt(body, body.health - 1.0)
	hurt(body, 0.25)
	check(body.health == 0.75, "a full respawn does not reset the cooldown either")
	advance(body, 0.001)
	body.health = 2.0
	hurt(body, 1000.0)
	hurt(body, 1000.0)
	check(body.health == 1.0 and not body.downed, "the cooldown advances while downed and dead and rearms lethal protection")
	body.free()

func configured_duration() -> void:
	var body = actor()
	body.one_health_grace_seconds = 0.0
	body.health = 2.0
	hurt(body, 1.0)
	hurt(body, 1.0)
	check(body.downed, "zero duration disables the setting")
	body.free()
	body = actor()
	body.one_health_grace_seconds = 0.25
	body.one_health_grace_cooldown_seconds = 1.0
	body.health = 2.0
	hurt(body, 1.0)
	hurt(body, 100.0)
	check(body.health == 1.0, "a configured window still protects immediately")
	advance(body, 0.25)
	hurt(body, 0.25)
	check(body.health == 0.75, "the configured duration controls immunity expiry")
	advance(body, 0.749)
	body.health = 2.0
	hurt(body, 1.0)
	hurt(body, 0.25)
	check(body.health == 0.75, "the configured cooldown cannot finish early")
	advance(body, 0.001)
	body.health = 2.0
	hurt(body, 1.0)
	hurt(body, 100.0)
	check(body.health == 1.0, "the configured cooldown controls rearming")
	body.free()

func run() -> void:
	field = Node3D.new()
	root.add_child(field)
	var ground := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(200, 1, 200)
	collider.shape = shape
	ground.add_child(collider)
	ground.position.y = -0.5
	field.add_child(ground)
	await physics_frame
	burst_and_boundaries()
	threshold_and_mitigation()
	player_and_authority_isolation()
	lifecycle_keeps_cooldown()
	configured_duration()
	field.queue_free()
	await process_frame
	await process_frame
	print("ONE_HEALTH_GRACE_REGRESSION checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
