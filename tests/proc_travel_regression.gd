extends SceneTree
## Real layer-2 blood-spawn bodies and a layer-1 wall on a lifted floor. Only
## the projectile clock is advanced; neither frame timing nor mob AI picks a hit.

const Shot = preload("res://scripts/roguelite/proc_projectile.gd")
const Mob = preload("res://scripts/roguelite/blood_spawn.gd")
const PAID := 12.0
const Fx = preload("res://scripts/vfx/mesh_vfx.gd")
const SOURCE := 7
var failures := 0
var checks := 0


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, detail: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("PROC_TRAVEL_FAIL " + detail)


func solid(lane: Node3D, at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	collider.shape = box
	body.position = at
	body.add_child(collider)
	lane.add_child(body)
	return body


func mob(lane: Node3D, id: String, at: Vector3) -> Mob:
	var body := Mob.new()
	body.name = id
	body.position = at
	body.configure({"seed": 19}, 1.0, 1.0, 1.0)
	lane.add_child(body)
	body.set_physics_process(false)
	return body


func pass_lane(kind: String, dt: float, pierce: int, guest := false, initial := false) -> Array:
	var lane := Node3D.new()
	lane.position = Vector3(35.0, 17.0, -28.0)
	root.add_child(lane)
	current_scene = lane
	solid(lane, Vector3(4, -0.5, 0), Vector3(14, 1, 7))
	solid(lane, Vector3(5, 1.5, 0), Vector3(0.02, 3, 6))
	var source := mob(lane, "Thrower", Vector3.ZERO)
	var far := mob(lane, "Sheltered", Vector3(5.15, 0, 0)) # flank sticks through wall
	# Insert the second body first: physics result order is not travel order.
	var second := mob(lane, "Second", Vector3(3.35, 0, -0.64))
	second.health = PAID
	var offset := 1.6 if kind == "wave" else 0.89 # inside volume, outside centre ray
	var first := mob(lane, "First", Vector3.ZERO if initial else Vector3(2.25, 0, offset))
	var extra := first.get_node("Hurtbox").duplicate() as CollisionShape3D
	extra.position.x += 0.02
	first.add_child(extra)
	await physics_frame
	await physics_frame

	var shot := Shot.new()
	shot.kind = kind
	shot.source_id = SOURCE
	shot.shooter = source
	shot.pierce = pierce
	shot.radius = 1.4 if kind == "wave" else 0.45
	shot.life = 0.42 if kind == "wave" else 1.1
	shot.visual_only = guest
	var bookings := []
	shot.hit_callback = func(body: Mob, died: bool, amount: float) -> void:
		bookings.append([str(body.name), died, amount, body.last_hitter])
	lane.add_child(shot)
	shot.set_physics_process(false)
	var height := 0.9 if kind == "wave" else 1.1
	var speed := 18.0 if kind == "wave" else 20.0
	shot.launch(lane.to_global(Vector3.UP * height), Vector3.RIGHT, speed, PAID)
	var footprint := shot._visual.scale
	var monotone := true
	for i in 200:
		if shot.is_queued_for_deletion(): break
		var prior := shot.position.x
		shot._physics_process(dt)
		monotone = monotone and shot.position.x >= prior
	var detail := "%s (%s s, pierce %d, guest %s, overlap %s)" % [kind, dt, pierce, guest, initial]
	var expected := []
	if not guest:
		expected.append(["First", false, PAID, SOURCE])
		if kind == "wave" or pierce > 0:
			expected.append(["Second", true, PAID, SOURCE])
	check(bookings == expected, detail + " receipts: " + str(bookings))
	check(far.health == far.max_health and source.health == source.max_health,
		detail + " must spare the shooter and the body protruding through cover")
	check(shot.is_queued_for_deletion() and monotone, detail + " finite forward-only travel")
	if kind == "wave":
		check(shot._visual.scale.is_equal_approx(footprint), detail + " crest never widens beyond its booked sweep")
	if guest:
		check(is_equal_approx(shot.position.x, speed * shot.life), detail + " replica flies its life past the wall")
	elif initial:
		check(is_zero_approx(shot.position.x), detail + " a contact at birth spends no distance")
	elif kind == "wave" or pierce > 1:
		check(shot.position.x > 3.4 and shot.position.x < 5.0, detail + " reaches the wall, not the floor or the far side")
	lane.free()
	return bookings


func run() -> void:
	for kind: String in ["wave", "splinter"]:
		var coarse := await pass_lane(kind, 0.48, 3)
		var fine := await pass_lane(kind, 1.0 / 120.0, 3)
		check(coarse == fine, kind + " books the same ordered damage and kill at both step lengths")
	await pass_lane("splinter", 0.48, 0)
	await pass_lane("splinter", 0.48, 0, false, true)
	await pass_lane("wave", 0.48, 0, true)
	await bomb_ownership()
	print("PROC_TRAVEL_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)


func bomb_ownership() -> void:
	var lane := Node3D.new()
	lane.position = Vector3(20, 11, -8)
	root.add_child(lane)
	var floor_body := solid(lane, Vector3(0, -0.5, 0), Vector3(14, 1, 7))
	floor_body.rotation.z = 0.2
	await physics_frame
	await physics_frame
	var contacts: Array[Vector3] = []
	var bomb := Shot.new()
	bomb.kind = "bomb"
	bomb.delay = 0.2
	bomb.radius = 2.0
	bomb.hit_mask = 0
	lane.add_child(bomb)
	bomb.set_physics_process(false)
	bomb.detonated.connect(func(at: Vector3, _reach: float) -> void: contacts.append(at))
	var booked := lane.global_position + Vector3.UP
	bomb.launch(booked, Vector3.ZERO, 0.0, 0.0)
	bomb._physics_process(0.19)
	check(contacts.is_empty(), "bomb warning cannot authorize an early detonation")
	bomb._physics_process(0.02)
	bomb._detonate()
	check(contacts == [booked] and bomb.is_queued_for_deletion(), "one bomb booking owns exactly one detonation at its world point")
	var blast: Fx.Assembly
	for child in lane.get_children():
		if child is Fx.Assembly and child.name == "ProcBlastFront": blast = child
	check(blast != null and blast.global_position.is_equal_approx(booked),
		"bomb volume stays at its actual booking, not the floor sample")
	if blast != null:
		var normal := floor_body.global_basis.y
		var plane := floor_body.global_position + normal * 0.5
		check(blast.mark != null and blast.mark.global_basis.y.normalized().dot(normal) > 0.999
			and is_equal_approx((blast.mark.global_position - plane).dot(normal), 0.035),
			"heavy bomb mark sits on actual sloped support above a lifted stage")
	var guest := Shot.new()
	guest.kind = "bomb"
	guest.visual_only = true
	guest.delay = 0.1
	guest.life = 0.2
	lane.add_child(guest)
	guest.set_physics_process(false)
	guest.detonated.connect(func(at: Vector3, _reach: float) -> void: contacts.append(at))
	guest.launch(booked, Vector3.ZERO, 0.0, 0.0)
	var effects := get_node_count_in_group(Fx.EFFECTS)
	guest._physics_process(0.3)
	check(contacts.size() == 1 and get_node_count_in_group(Fx.EFFECTS) == effects,
		"replica expiry cannot synthesize a blast or contact receipt")
	var charge_ref: WeakRef = weakref(guest._visual)
	lane.free()
	check(charge_ref.get_ref() == null, "scene teardown cancels charge and persistent accents")
	await process_frame
