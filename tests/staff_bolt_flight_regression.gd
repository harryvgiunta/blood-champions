extends SceneTree
## One host physics space: real staff cues, run upgrades, ray sweeps and blast
## callback. The small counting colliders let us distinguish one paid injury
## from two injuries that happen to add up to the same health loss.

const Actor = preload("res://scripts/warband/warband_body.gd")
const Abilities = preload("res://scripts/warband/warband_abilities.gd")
const Player = preload("res://scripts/roguelite/run_player.gd")
const Director = preload("res://scripts/roguelite/run_director.gd")
const State = preload("res://scripts/player_state.gd")
const Bolt = preload("res://scripts/spell_projectile.gd")
const Controller = preload("res://scripts/warband/possession_controller.gd")
const Clone = preload("res://scripts/ranger_clone.gd")
const ARMOR := {"head": 0, "chest": 0, "hands": 0, "legs": 0, "feet": 0}
const STEP := 1.0 / 60.0

class Target extends StaticBody3D:
	var alive := true
	var health := 1000.0
	var injuries: Array[float] = []
	func get_aim_position() -> Vector3:
		return global_position
	func take_damage(amount: float, _source: int, _head: bool) -> void:
		injuries.append(amount)
		health -= amount
	func paid_once(amount: float) -> bool:
		return injuries.size() == 1 and is_equal_approx(injuries[0], amount)

var failures := 0
var world := Node3D.new()
var actor := Actor.new()
var abilities := Abilities.new()
var player := Player.new()
var director := Director.new()
var lane := Node3D.new()
var marks: Array[Dictionary] = []
var bodies: Array[bool] = []
var blasts: Array[Vector3] = []

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, text: String) -> void:
	if not ok:
		failures += 1
		push_error("STAFF_BOLT_FLIGHT_FAIL  " + text)

func run() -> void:
	root.add_child(world)
	actor.authoritative = true
	world.add_child(actor)
	actor.configure(1, "Staff", Vector3(12, 30, 9))
	actor.set_process(false)
	actor.set_physics_process(false)
	actor.rig.set_physics_process(false)
	actor.combat.set_motion(Vector3.ZERO, false, true)
	actor.combat.grounded = true
	actor.combat.target_mask = 2
	actor.combat.damage_enabled = true
	world.add_child(abilities)
	abilities.setup(world, null)
	abilities.bind_body(actor)
	world.add_child(lane)
	await reticle_cast()
	await blocked_muzzle(false)
	await blocked_muzzle(true)
	close_aim()
	await clone_cast()
	await bone_lane()
	await orrery_lane()
	await around_corner(false)
	await around_corner(true)
	await burst(false)
	await burst(true)
	await lonely_point_and_mirror()
	player.free()
	director.free()
	world.free()
	print("STAFF_BOLT_FLIGHT_REGRESSION failures=", failures)
	quit(int(failures != 0))

func equip_starter() -> void:
	actor.ability.reset()
	actor.rig.apply_loadout(State.build_loadout("staff_fire", "", ARMOR, {}, true))
	actor.rig.set_ability_loadout([])
	actor.stamina = actor.max_stamina
	actor.combat.clear_camera_ray()

func wind_starter() -> void:
	var started := actor.try_ability(0)
	check(started.ok and actor.ability.active_id == "fireball", "a plain equipped staff grants Fireball")
	actor.rig.advance_animation(.49)

func release_starter() -> Bolt:
	var before := abilities.missiles().size()
	actor.ability.advance(.51)
	check(abilities.missiles().size() == before + 1, "the starter cue releases once")
	if abilities.missiles().size() != before + 1:
		return null
	var shot: Bolt = abilities.missiles().back()
	observe(shot)
	return shot

func reticle_cast() -> void:
	equip_starter()
	var controller := Controller.new()
	controller.active_actor = actor
	controller._bodies_root = world
	var camera := Controller.CameraRig.new()
	world.add_child(camera)
	camera.set_process(false)
	camera.pitch = -.06
	camera.follow(actor, true)
	controller.camera_rig = camera
	var ray := camera.aim_ray()
	var dummy := target(ray.origin + ray.direction * 27.0)
	await physics_frame
	await physics_frame
	var reticle := controller.aim_sample()
	check(reticle.target == dummy, "the offset shoulder camera actually picks the narrow target")
	controller._aim(actor, reticle.point, reticle.origin)
	wind_starter()
	var shot := release_starter()
	if shot:
		check(shot.global_position.distance_to(actor.rig.cast_origin()) < .001
			and is_equal_approx(shot.velocity.length(), 22.0), "the open shot leaves the posed head at authored speed")
		for _i in 100:
			shot._fly(STEP)
			if not shot.flying: break
		check(blasts.size() == 1 and blasts[0].distance_to(reticle.point) < .015
			and dummy.paid_once(shot.damage), "the starter lands on the reticle, not below it")
	controller.free()
	camera.free()
	clear_lane()

func blocked_muzzle(blocking_unit: bool) -> void:
	equip_starter()
	var chest := actor.get_aim_position()
	var far := target(chest + Vector3.FORWARD * 14.0)
	actor.combat.set_aim(far.global_position)
	wind_starter()
	actor.rig.aim_at(far.global_position)
	var head: Vector3 = actor.rig.cast_origin()
	var middle := chest.lerp(head, .55)
	var blocker: StaticBody3D = Target.new() if blocking_unit else StaticBody3D.new()
	blocker.collision_layer = 2 if blocking_unit else 1
	solid(blocker, middle, Vector3.ONE * .12)
	await physics_frame
	await physics_frame
	var shot := release_starter()
	if shot:
		check((shot.global_position - middle).dot(head - chest) < 0.0,
			"the release is on the caster side of the intervening collider")
		shot._fly(STEP)
		check(not shot.flying and bodies == [blocking_unit] and blasts.size() == 1
			and blasts[0].distance_to(middle) <= .11 and far.injuries.is_empty(),
			"the first swept hit owns the close contact: body=%s" % blocking_unit)
	clear_lane()

func close_aim() -> void:
	equip_starter()
	# Point on the caster-depth plane, with the staff extended beyond it:
	# this produced a bolt travelling from its head back through the caster.
	actor.combat.set_aim(actor.get_aim_position())
	wind_starter()
	var shot := release_starter()
	if shot:
		check(shot.global_position.distance_to(actor.get_aim_position()) < .001 and
			shot.velocity.normalized().dot(-actor.rig.global_basis.z.normalized()) > .999,
			"a degenerate near aim retracts and fires forward, never through the caster")
		shot.queue_free()

func clone_cast() -> void:
	var clone := Clone.new()
	clone.auto_ai = false
	clone.position = Vector3(25, 30, -20)
	world.add_child(clone)
	clone.rig.set_physics_process(false)
	clone.rig.apply_loadout(State.build_loadout("staff_fire", "", ARMOR))
	clone.rig.set_ability_loadout(["cinder_lance"])
	clone.combat.grounded = true
	var victim := target(clone.get_aim_position() + Vector3.FORWARD * 20.0)
	victim.collision_layer = 4 # Hostile clone's mask, not the party bolt mask.
	clone._cast_aim = victim.global_position
	var released: Array[Bolt] = []
	clone.spell_released.connect(func(spell): released.append(spell))
	var started: Dictionary = clone.ability.activate(0)
	check(started.ok, "the clone commits its equipped staff skill")
	await physics_frame
	await physics_frame
	clone.ability.advance(.51)
	check(released.size() == 1, "one host clone cue produces one physical bolt")
	if released.size() == 1:
		var shot := released[0]
		observe(shot)
		shot._fly(1.0)
		check(victim.paid_once(shot.damage), "a clone hits its committed point on the party layer")
		clone.replica = true
		clone.ability.cue.emit("cinder_lance", "cast", 0)
		check(released.size() == 1, "a replica cue does not issue a second clone bolt")
		shot.queue_free()
	clone.free()
	clear_lane()

func cast(id: String, mods: Array) -> Bolt:
	actor.ability.reset()
	var item := "staff_bone" if id == "bone_spear" else "staff_fire"
	actor.rig.apply_loadout(State.build_loadout(item, "", ARMOR, {}, true))
	if id == "orrery_seed": actor.rig.starter_choices = {"staff": id}
	# Fireball is the automatic slot following the equipped fire rite.
	actor.rig.set_ability_loadout(["cinder_lance" if id == "fireball" else id])
	player.bind(actor, director, 1, 1, item, "")
	for mod in mods:
		player.engine.add_mod(mod, 1)
	actor.combat.aim_point = actor.rig.cast_origin() + Vector3.RIGHT * 50.0
	actor.stamina = actor.max_stamina
	var before := abilities.missiles().size()
	var started := actor.try_ability(1 if id == "fireball" else 0)
	if started.ok:
		actor.ability.advance(0.51)
	check(started.ok and actor.ability.active_id == id and abilities.missiles().size() == before + 1,
		"%s really releases one bolt" % id)
	if abilities.missiles().size() != before + 1:
		return null
	var shot: Bolt = abilities.missiles().back()
	observe(shot)
	return shot

func observe(shot: Bolt) -> void:
	shot.set_physics_process(false)
	marks.clear()
	bodies.clear()
	blasts.clear()
	shot.ink_contact.connect(func(at, normal, radius, continues, resume, outgoing):
		marks.append({"at": at, "normal": normal, "radius": radius,
			"continues": continues, "resume": resume, "outgoing": outgoing}))
	shot.impacted.connect(func(body, _at): bodies.append(body))
	shot.detonated.connect(func(at, _dir): blasts.append(at))

func target(at: Vector3) -> Target:
	var unit := Target.new()
	unit.collision_layer = 2
	solid(unit, at, Vector3(.04, .6, .04))
	director._mobs.append(unit)
	return unit

func solid(body: StaticBody3D, at: Vector3, size: Vector3) -> void:
	var box := BoxShape3D.new()
	box.size = size
	var shape := CollisionShape3D.new()
	shape.shape = box
	body.add_child(shape)
	lane.add_child(body)
	body.global_position = at

func clear_lane() -> void:
	player.unbind()
	director._mobs.clear()
	for child in lane.get_children():
		child.free()

func bone_lane() -> void:
	var shot := cast("bone_spear", ["piercing_hex"])
	if not shot: return
	var from := shot.global_position
	var v := shot.velocity
	var amount := shot.damage
	var a := target(from + Vector3.RIGHT * .12)
	var b := target(from + Vector3.RIGHT * .18)
	solid(StaticBody3D.new(), from + Vector3.RIGHT * .53, Vector3(.02, 1, 1))
	await physics_frame
	await physics_frame
	shot._fly(STEP)
	check(a.paid_once(amount) and b.paid_once(amount) and shot.pierce == 2,
		"Bone Spear + Piercing Hex resolves the two thin bodies in one tick")
	check(bodies == [true, true] and marks.size() == 2, "each pierce reports one continued mark")
	if marks.size() == 2:
		check(marks[0].continues and marks[1].continues and marks[0].at.x < marks[1].at.x,
			"pierce surfaces are in travel order")
		check(shot.global_position.distance_to(from + v * STEP) < .0001
			and shot.velocity.is_equal_approx(v)
			and shot.global_position.is_equal_approx(marks[1].resume) and shot.velocity.is_equal_approx(marks[1].outgoing),
			"the last mark resumes the mirror at the end of the full directed sweep")
	shot._fly(STEP)
	check(not shot.flying and bodies == [true, true, false] and blasts.is_empty(),
		"a point lance stops at the wall without announcing a blast")
	clear_lane()

func around_corner(blocked: bool) -> void:
	var shot := cast("cinder_lance", ["ricochet_rounds"])
	if not shot: return
	var from := shot.global_position
	var amount := shot.damage
	var a := target(from + Vector3.RIGHT * .15)
	var corner := a.global_position + Vector3.LEFT * .02
	var b := target(corner + Vector3.BACK * .38)
	# Closer than the old unqueried exit nudge: on the departing bounce
	# (blocked) or directly behind the second pierced body (open).
	var wall := corner + Vector3.BACK * (.045 if blocked else .42)
	solid(StaticBody3D.new(), wall, Vector3(.16, 1, .01))
	await physics_frame
	await physics_frame
	shot._fly(.026)
	check(a.paid_once(amount) and (b.injuries.is_empty() if blocked else b.paid_once(amount * shot.bounce_scale)),
		"the real hop pays only the bodies before the wall: blocked=%s" % blocked)
	check(not shot.flying and marks.size() == (2 if blocked else 3) and blasts.is_empty(),
		"hop, optional pierce and terminal wall resolve within the same tick")
	if marks.size() >= 2:
		check(marks[0].continues and marks[0].outgoing.normalized().dot(Vector3.BACK) > .99
			and marks[0].resume.distance_to(marks[0].at) < .001,
			"the initial contact carries the actual outgoing turn, not the incoming velocity")
		check(not marks.back().continues and absf(marks.back().at.z - wall.z + .005) < .002
			and marks.back().normal.dot(Vector3.FORWARD) > .99,
			"the contact sequence ends on the near face of the wall")
	clear_lane()

func burst(wall_first: bool) -> void:
	var shot := cast("fireball", ["ricochet_rounds", "ricochet_rounds"])
	if not shot: return
	var from := shot.global_position
	var amount := shot.damage
	var a := target(from + Vector3.RIGHT * .14)
	var b := target(from + Vector3(.12, 0, .4))
	var bystander := target(from + Vector3.UP)
	director._mobs.erase(bystander) # Splash receiver, not a ricochet candidate.
	if wall_first:
		solid(StaticBody3D.new(), from + Vector3(.12, 0, .25), Vector3(.16, 1, .01))
	await physics_frame
	await physics_frame
	shot._fly(.04)
	var hop := amount * shot.bounce_scale
	check(a.paid_once(amount) and b.paid_once(hop) and bystander.paid_once(hop),
		"one real area, not area plus direct or a second injury to the first body")
	check(marks.size() == 2 and blasts.size() == 1 and marks.back().at == blasts[0]
		and bodies == [true, not wall_first] and is_equal_approx(marks.back().radius, shot.blast_radius)
		and not marks.back().continues, "the terminal wall or body is the sole blast centre")
	clear_lane()

func orrery_lane() -> void:
	var shot := cast("orrery_seed", [])
	if not shot: return
	var at := shot.global_position
	var first := target(at + Vector3.RIGHT * 0.3)
	var second := target(at + Vector3.RIGHT * 1.0)
	var near := target(at + Vector3(1, 0, 1.4))
	var outside := target(at + Vector3(1, 0, 3.5))
	await physics_frame
	await physics_frame
	shot._fly(0.12)
	check(shot._school == "orrery_seed" and marks.size() == 2 and marks[0].continues and is_zero_approx(marks[0].radius)
		and not marks[1].continues and is_equal_approx(marks[1].radius, shot.blast_radius) and blasts.size() == 1,
		"the seed slips one body with a nick, then its second contact opens the orrery")
	check(first.paid_once(shot.damage) and second.paid_once(shot.damage) and near.paid_once(shot.damage) and outside.injuries.is_empty(),
		"the blast pays nearby bodies but does not double-book the one already pierced")
	clear_lane()

func lonely_point_and_mirror() -> void:
	var at := Vector3(20, 10, 31)
	var a := target(at + Vector3.RIGHT * .15)
	var shot := Bolt.new()
	world.add_child(shot)
	shot.launch(at, Vector3.RIGHT, 24, 11, [], 3, true, at, 0)
	shot.bounces = 1
	shot.bounce_provider = director.bounce_target
	observe(shot)
	await physics_frame
	await physics_frame
	shot._fly(STEP)
	check(not shot.flying and a.paid_once(11) and bodies == [true] and marks.size() == 1 and blasts.is_empty(),
		"a zero-radius terminal with an unspendable hop pays just the point injury")
	abilities.apply_staff_fx({"beat": "flight", "id": "cinder_lance", "merc": 1, "seq": 7,
		"at": at, "velocity": Vector3.RIGHT * 24.0})
	var guest: Bolt = abilities._staff_mirrors[Vector2i(1, 7)]
	observe(guest)
	guest._fly(STEP)
	var skin := guest.get_node(^"SpellVisual") as MeshInstance3D
	var solved := guest.global_position
	guest._draw_between(0.5)
	check(skin.global_position.distance_to(at.lerp(solved, 0.5)) < .0001 and guest.global_position == solved,
		"an intermediate draw moves the skin, never the simulated tip")
	var half_span := skin.scale.y
	guest._draw_between(1.0)
	check(half_span > 0.0 and half_span < 0.1 and is_equal_approx(skin.scale.y, 2.0 * half_span),
		"the wake grows over the drawn distance instead of appearing behind the hand at full length")
	check(guest.flying and guest.global_position.x > a.global_position.x and a.paid_once(11),
		"the mirror flies through local collision without predicting a hit")
	var resume := at + Vector3.BACK
	var outgoing := Vector3.UP * 24.0
	abilities.apply_staff_fx({"beat": "contact", "id": "cinder_lance", "merc": 1, "seq": 7,
		"at": a.global_position, "normal": Vector3.LEFT, "radius": 0.0,
		"resume": resume, "velocity": outgoing})
	guest._draw_between(0.0)
	check(skin.global_position.is_equal_approx(resume) and skin.global_basis.y.normalized().dot(Vector3.UP) > .99,
		"a host correction immediately cuts both the visible pivot and its heading")
	guest._fly(STEP)
	check(guest.global_position.distance_to(resume + outgoing * STEP) < .0001
		and guest.velocity == outgoing and a.paid_once(11), "guest resumes the host's outgoing ray without paying a hit")
	guest._fly(5.0)
	check(guest.is_queued_for_deletion() and guest.flying and marks.is_empty() and blasts.is_empty() and bodies.is_empty(),
		"expiry is a quiet end, never an invented impact")
	var expiring := Bolt.new()
	world.add_child(expiring)
	expiring.launch(at, Vector3.RIGHT, 24, 11, [], 3, true, at, 3)
	expiring.age = 4.999
	observe(expiring)
	expiring._fly(STEP)
	check(expiring.is_queued_for_deletion() and expiring.flying and a.paid_once(11)
		and bodies.is_empty() and marks.is_empty() and blasts.is_empty(),
		"a host hitch cannot invent a terminal receipt beyond the bolt's remaining lifetime")
	clear_lane()
