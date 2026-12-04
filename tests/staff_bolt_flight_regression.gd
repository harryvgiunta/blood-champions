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
	await bone_lane()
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

func cast(id: String, mods: Array) -> Bolt:
	actor.ability.reset()
	var item := "staff_bone" if id == "bone_spear" else "staff_fire"
	actor.rig.apply_loadout(State.build_loadout(item, "", ARMOR, {}, true))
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
		check(shot.global_position.distance_to(from + v * STEP + Bolt.GRAVITY * (0.5 * STEP * STEP)) < .0001
			and shot.velocity.is_equal_approx(v + Bolt.GRAVITY * STEP)
			and shot.global_position.is_equal_approx(marks[1].resume) and shot.velocity.is_equal_approx(marks[1].outgoing),
			"the last mark corrects a mirror to the full-tick ballistic pose, gravity paid once")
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
	var guest := Bolt.new()
	guest.mirror_school = "cinder_lance"
	world.add_child(guest)
	guest.launch(at, Vector3.RIGHT, 24, 11, [], 3, false, at, 0, 0, true)
	observe(guest)
	guest._fly(STEP)
	check(guest.flying and guest.global_position.x > a.global_position.x and a.paid_once(11),
		"the mirror flies through local collision without predicting a hit")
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
