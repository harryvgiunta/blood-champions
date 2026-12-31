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
const Rules = preload("res://scripts/ability_rules.gd")
const ProcFixture = preload("res://tests/combat_proc_fixture.gd")
const Elements = preload("res://scripts/elements.gd")
const ARMOR := {"head": 0, "chest": 0, "hands": 0, "legs": 0, "feet": 0}
const STEP := 1.0 / 60.0

class Target extends StaticBody3D:
	var alive := true
	var health := 1000.0
	var injuries: Array[float] = []
	func get_aim_position() -> Vector3:
		return global_position
	func take_damage(amount: float, _source: int, _head: bool = false) -> void:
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
	if DisplayServer.get_name() != "headless": await drawn_mirrors()
	player.free()
	director.free()
	world.free()
	print("STAFF_BOLT_FLIGHT_REGRESSION failures=", failures)
	quit(int(failures != 0))

func equip_starter() -> void:
	actor.ability.reset()
	actor.rig.apply_loadout(State.build_loadout("staff_fire", "", ARMOR))
	actor.stamina = actor.max_stamina
	actor.combat.clear_camera_ray()

func wind_starter() -> void:
	check(actor.combat.begin_staff() and actor.ability.active_id == "fireball", "a plain staff attack casts Fireball")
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
	clone.rig.apply_loadout(State.build_enemy_loadout("staff_fire", "", ARMOR))
	clone.combat.grounded = true
	var victim := target(clone.get_aim_position() + Vector3.FORWARD * 20.0)
	victim.collision_layer = 4 # Hostile clone's mask, not the party bolt mask.
	clone._cast_aim = victim.global_position
	var released: Array[Bolt] = []
	clone.spell_released.connect(func(spell): released.append(spell))
	var started: Dictionary = clone.ability.activate_enemy(Rules.by_id("cinder_lance"))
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
		shot.queue_free()
		var guard := Actor.new()
		guard.authoritative = true
		lane.add_child(guard)
		guard.configure(2, "Shield", victim.global_position + Vector3.BACK * 1.2 - Vector3.UP * 1.1)
		guard.rig.apply_loadout(State.build_loadout("sword_short", "shield_wood", ARMOR))
		guard.set_block(true, Vector3.BACK)
		guard.set_physics_process(false)
		clone.attack_mode = "direct"
		clone.targets = [guard, victim]
		await physics_frame
		await physics_frame
		var hp := guard.health
		var wind := guard.stamina
		var nearby := victim.health
		clone._cast_spell(Rules.by_id("fireball"), guard.get_aim_position())
		var ball := released.back() as Bolt
		observe(ball)
		ball._fly(1.0)
		check(not ball.flying and guard.health == hp and guard.stamina == wind - Actor.Combat.SHIELD_BLOCK_STAMINA
			and victim.health < nearby, "a shield stops a hostile fireball once while its blast still hits a bystander")
		clone.replica = true
		clone.ability.cue.emit("cinder_lance", "cast", 0)
		check(released.size() == 2, "a replica cue does not issue another clone bolt")
	clone.free()
	clear_lane()

func cast(id: String, mods: Array) -> Bolt:
	actor.ability.reset()
	var item := "staff_bone" if id == "bone_spear" else "staff_fire"
	actor.rig.apply_loadout(State.build_loadout(item, "", ARMOR))
	player.bind(actor, director, 1, 1, item)
	check(ProcFixture.prepare(actor, item, id), "equipped staff can perform " + id)
	for mod in mods:
		player.engine.add_mod(mod, 1)
	actor.combat.aim_point = actor.rig.cast_origin() + Vector3.RIGHT * 50.0
	actor.stamina = actor.max_stamina
	var before := abilities.missiles().size()
	var started: bool = actor.combat.begin_staff()
	if started:
		actor.ability.advance(0.51)
	var released: Array = abilities.missiles().slice(before)
	var expected := 1 if id == Rules.primary_starter(actor.rig) else 2
	check(started and released.size() == expected, "%s releases alongside the starter exactly once" % id)
	var chosen: Bolt
	for shot: Bolt in released:
		if shot.performance_id == id:
			check(chosen == null, "no duplicate " + id)
			chosen = shot
		else:
			check(shot.performance_id == Rules.primary_starter(actor.rig), "only the starter shares this release")
			shot.queue_free()
	check(chosen != null, "real staff attack produced " + id)
	if chosen != null: observe(chosen)
	return chosen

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
	var elem_mult := Elements.multiplier(a, shot.element, actor)
	check(a.paid_once(amount * elem_mult) and (b.injuries.is_empty() if blocked else b.paid_once(amount * shot.bounce_scale * elem_mult)),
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
	var elem_mult := Elements.multiplier(a, shot.element, actor)
	var hop := amount * shot.bounce_scale * elem_mult
	check(a.paid_once(amount * elem_mult) and b.paid_once(hop) and bystander.paid_once(hop),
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
	abilities.apply_staff_fx({"beat": "flight", "id": "cinder_lance", "player_id": 1, "seq": 7,
		"at": at, "velocity": Vector3.RIGHT * 24.0})
	var guest: Bolt = abilities._staff_mirrors[Vector2i(1, 7)]
	observe(guest)
	guest._fly(STEP)
	var skin := guest.get_node(^"SpellVisual") as MeshInstance3D
	var solved := guest.global_position
	guest._draw_between(0.5)
	check(skin.global_position.distance_to(at.lerp(solved, 0.5)) < .0001 and guest.global_position == solved,
		"an intermediate draw moves the skin, never the simulated tip")
	var half_span := skin.scale.z # The baked missile's longitudinal axis is -Z.
	guest._draw_between(1.0)
	check(half_span > 0.0 and half_span < 0.1 and is_equal_approx(skin.scale.z, 2.0 * half_span),
		"the wake grows over the drawn distance instead of appearing behind the hand at full length")
	check(guest.flying and guest.global_position.x > a.global_position.x and a.paid_once(11),
		"the mirror flies through local collision without predicting a hit")
	var resume := at + Vector3.BACK
	var outgoing := Vector3.UP * 24.0
	abilities.apply_staff_fx({"beat": "contact", "id": "cinder_lance", "player_id": 1, "seq": 7,
		"at": a.global_position, "normal": Vector3.LEFT, "radius": 0.0,
		"resume": resume, "velocity": outgoing})
	guest._draw_between(0.0)
	check(skin.global_position.is_equal_approx(resume) and (-skin.global_basis.z).normalized().dot(Vector3.UP) > .99,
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

# Exercise the receiver, including the aliases whose simulation kind is not
# their school. Isolate the swept air in the real framebuffer: neither the
# sculpted bolt nor a seal at the socket can supply these coloured pixels.
func drawn_mirrors() -> void:
	var eye := Camera3D.new()
	world.add_child(eye)
	var start := Vector3(0, 10, 0)
	eye.look_at_from_position(start + Vector3(2, 0, 18), start + Vector3.RIGHT * 2.0)
	eye.cull_mask = 1 << 19
	eye.make_current()
	for id in Rules.catalog_ids():
		var effect: Dictionary = Rules.by_id(id).get("effect", {})
		if effect.get("kind") != "projectile": continue
		var speed := float(effect.speed)
		var header := {"player_id": 1, "seq": 100 + Rules.index_of(id), "id": id}
		abilities.apply_staff_fx(header.merged({"beat": "flight", "at": start, "velocity": Vector3.RIGHT * speed}))
		var bolt: Bolt = abilities._staff_mirrors[Vector2i(1, header.seq)]
		bolt.set_physics_process(false)
		bolt.set_process(false)
		bolt._fly(0.24)
		bolt._draw_between(0.75)
		var tip := bolt._skin.global_position
		if Bolt.StaffInk.is_legacy_flight(id):
			check(bolt.performance_id == id and bolt._skin.mesh is ArrayMesh,
				"%s uses its baked legacy flight sculpture" % id)
			bolt.free()
			continue
		var recipes := Bolt.StaffInk.ActionInk.pages(id, "flight")
		var pieces := bolt._skin.find_children("*", "MeshInstance3D", true, false)
		check(bolt.performance_id == id and not recipes.is_empty() and not pieces.is_empty() \
			and pieces[0].mesh == recipes[0].mesh, "%s uses its exact paid page, not a simulation alias" % id)
		var ink := bolt._trail as MeshInstance3D
		check(ink != null, "%s mirror has a swept trail" % id)
		if ink == null:
			bolt.free()
			continue
		ink.layers = eye.cull_mask
		await process_frame
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		var scale2 := Vector2(image.get_size()) / root.get_visible_rect().size
		var bins := 0
		for i in range(2, 8):
			var mid := start.lerp(tip, i * 0.1)
			var pixel := Vector2i(eye.unproject_position(mid) * scale2)
			var clear := Vector2i(eye.unproject_position(mid + Vector3.UP * 1.8) * scale2)
			var c := image.get_pixelv(pixel)
			var bg := image.get_pixelv(clear)
			if maxf(absf(c.r - bg.r), maxf(absf(c.g - bg.g), absf(c.b - bg.b))) > 0.045: bins += 1
		check(bins >= 4, "%s replica draws coloured air down the interpolated leg" % id)
		var turn := start.lerp(tip, 0.5)
		var stop := turn + Vector3.UP * 0.2
		abilities.apply_staff_fx(header.merged({"beat": "contact", "at": turn, "normal": Vector3.LEFT,
			"radius": 0.0, "resume": turn + Vector3.UP * 0.4, "velocity": Vector3.UP * speed}))
		var base := float(effect.radius)
		var radius := base * 1.35 if base > 0.0 else 0.0
		abilities.apply_staff_fx(header.merged({"beat": "contact", "at": stop, "normal": Vector3.DOWN, "radius": radius}))
		var mark := _impression(id, "impact", stop + Vector3.DOWN * 0.017)
		check(mark != null and is_equal_approx(mark.global_basis.y.length(), 1.35 if base > 0.0 else 1.0),
			"%s terminal footprint changes only by the paid radius ratio" % id)
		mark = _impression(id, "pass", turn + Vector3.LEFT * 0.017)
		check(mark != null and is_equal_approx(mark.global_basis.y.length(), 1.0), "%s pass stays unit-sized" % id)
		ink.set_process(false)
		ink._process(0.016)
		await process_frame
		await RenderingServer.frame_post_draw
		var verts: PackedVector3Array = ink.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		check(ink.to_global((verts[0] + verts[1]) * 0.5).distance_to(turn) < 0.002 and
			ink.to_global((verts[-1] + verts[-2]) * 0.5).distance_to(stop) < 0.002,
			"%s terminal air stays between the confirmed turn and stop, not the overshoot" % id)
		ink.set_process(true)
		ink.layers = 1
	eye.free()


func _impression(id: String, event: String, at: Vector3) -> MeshInstance3D:
	for recipe: Dictionary in Bolt.StaffInk.ActionInk.pages(id, event):
		for node in get_nodes_in_group(Bolt.StaffInk.ActionInk.ACTIVE):
			if node is MeshInstance3D and node.is_visible_in_tree() and node.mesh == recipe.mesh and node.global_position.distance_to(at) < 0.001:
				return node
	return null
