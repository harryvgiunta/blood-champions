extends SceneTree
## The material, primary hit, and secondary burst have separate contact rules.

const Blade = preload("res://scripts/thrown_weapon.gd")
const Archer = preload("res://scripts/archer.gd")
const Session = preload("res://scripts/warband/warband_session.gd")
const Dummy = preload("res://scripts/warband/training_dummy.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const Limits = preload("res://scripts/net_limits.gd")
const STEP := 1.0/60.0
const History = preload("res://scripts/lag_compensation.gd")

class Target extends StaticBody3D:
	var alive := true
	var health := 100.0
	var hits := 0
	var source := -1
	func take_damage(amount: float, who: int, _headshot: bool) -> void:
		hits += 1
		source = who
		health -= amount
		alive = health > 0.0

class Town extends Node3D:
	var armory := Node3D.new()

class Room extends Node3D:
	var town := Town.new()
	var projectiles: Array = []

var world := Room.new()
var stream := Session.new()
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func shot(kind: String, index: int, at: Vector3, direction: Vector3, speed: float, mask: int) -> Blade:
	var blade := Blade.new()
	blade.weapon = kind
	blade.weapon_index = index
	blade.blade_length = Archer.dagger_profile(index).length if kind == "dagger" else Archer.SWORD_DATA[index].length
	blade.gravity_scale = 0.0
	blade.hit_mask = mask
	blade.source_id = 3
	world.add_child(blade)
	blade.set_physics_process(false)
	blade.launch(at, direction, speed, 7, [])
	return blade

func slab(at: Vector3, size: Vector3, tilt: float = 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	collider.shape = box
	body.add_child(collider)
	body.position = at
	body.rotation.z = tilt
	world.add_child(body)
	return body

func nearest_material(blade: Blade, point: Vector3, normal: Vector3) -> float:
	var part := blade._visual.get_node("Model") as MeshInstance3D
	var least := INF
	for s in part.mesh.get_surface_count():
		var vertices: PackedVector3Array = part.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
		for vertex in vertices:
			least = minf(least, normal.dot(part.to_global(vertex)-point))
	return least

func birth(blade: Blade) -> Array:
	world.projectiles.assign([blade])
	return bytes_to_var(var_to_bytes(stream.collect_new_missiles()[0]))

func run() -> void:
	root.add_child(world)
	world.add_child(world.town)
	world.town.add_child(world.town.armory)
	stream.world = world
	var wall := slab(Vector3(0,2,0), Vector3(3,4,0.08))
	var slope := slab(Vector3(7,4,0), Vector3(6,0.08,6), 0.37)
	var side := slab(Vector3(-10,2,0), Vector3(0.06,3,4))
	var dummy := Dummy.new()
	dummy.name = "PracticeHide"
	dummy.position.x = 20
	world.town.armory.add_child(dummy)
	var body := Body.new()
	body.authoritative = true
	world.add_child(body)
	body.configure(1, "Target", Vector3(30,0,0))
	body.collision_layer = 2 # Same query bit as the pell, but never a material hit.
	await physics_frame
	await physics_frame
	balance_and_flight()
	wall_and_slope(wall,slope)
	var axe := shot("sword",5,side.global_position+Vector3.LEFT*0.34,Vector3.FORWARD,12,1)
	for i in 8:
		axe._fly(STEP)
		if not axe.flying: break
	check(not axe.flying and absf(nearest_material(axe,side.global_position+Vector3.LEFT*0.03,Vector3.LEFT))<0.001, "The turning haft clips a parallel wall the entire socket ray misses")
	pell_end_before_birth(dummy)
	body_booking(body)
	await wide_throw()
	stream._reset_world_trackers()
	stream.free()
	world.queue_free()
	await process_frame
	print("THROW_CONTACT_REGRESSION checks=",checks," failures=",failures)
	quit(1 if failures else 0)

func balance_and_flight() -> void:
	for spec in [["sword",5],["dagger",0],["dagger",1]]:
		var blade := shot(spec[0],spec[1], Vector3(1,6,3), Vector3.UP, 16.0, 0)
		blade.gravity_scale = 1.35
		var origin := blade.global_position
		var v := blade.velocity
		var initial := blade._visual.to_global(blade._balance)
		check(blade._visual.global_position.is_equal_approx(origin), "The fitted pivot does not move the released socket")
		if spec[0] == "sword":
			check(blade._balance.z < -0.35 and blade._balance.x > 0.01, "The axe balances out toward its offset head")
		else:
			check(blade._balance.z < -0.01 and blade._balance.z > -blade.blade_length, "The knife balances between hand and point")
		blade._fly(0.13)
		var delta := v*blade.age + blade.GRAVITY*(0.5*blade.gravity_scale*blade.age*blade.age)
		check(blade._visual.to_global(blade._balance).distance_to(initial+delta)<0.0001 and blade._visual.global_position.distance_to(origin+delta)>0.007, "The balance follows the ballistic arc; the handle turns around it")
		var packet := birth(blade)
		stream.receive_throw(packet)
		var copy := world.get_child(-1) as Blade
		for i in 6:
			blade._fly(STEP)
			copy._fly(STEP)
		check(copy._visual.global_transform.is_equal_approx(blade._visual.global_transform) and is_equal_approx(copy.age,blade.age), "Late mirror keeps the full attitude and age, including at vertical release")
		copy.free()
		blade.free()

func wall_and_slope(wall: StaticBody3D, slope: StaticBody3D) -> void:
	var at := wall.global_position + Vector3.BACK*1.67
	var spear := shot("sword",6,at,Vector3.FORWARD,24.0,1)
	var packet := birth(spear)
	stream.receive_throw(packet)
	var copy := world.get_child(-1) as Blade
	spear._fly(STEP)
	copy._fly(STEP)
	check(not spear.flying and copy.flying, "A visible spear point catches a wall over a metre ahead of the damage ray; a mirror never solves it")
	var face := wall.global_position + Vector3.BACK*0.04
	check(absf(nearest_material(spear,face,Vector3.BACK)) < 0.001, "The actual spear point meets, but does not cross, the face")
	var rest := stream._throw_rest(spear)
	check(Limits.fits([packet[3],rest]), "The terminal receipt fits one datagram")
	stream.receive_throw_end(packet[3],bytes_to_var(var_to_bytes(rest)))
	check(not copy.flying and copy._visual.global_transform.is_equal_approx(spear._visual.global_transform), "Host contact seats an already flying mirror")
	var axe := shot("sword",5,slope.global_position+Vector3.UP*2, Vector3.DOWN, 11.0, 1)
	for i in 24:
		axe._fly(STEP)
		if not axe.flying: break
	var normal := slope.global_basis.y
	check(not axe.flying and axe._visual.global_basis.y.normalized().dot(normal)>0.9999 and absf(nearest_material(axe,slope.global_position+normal*0.04,normal))<0.001, "The axe lies on the actual lifted slope with its lowest material on the plane")

func pell_end_before_birth(dummy: Dummy) -> void:
	# Already inside the sewn shoulder at release, before the first 20 Hz scan.
	var spear := shot("sword",6,dummy.get_aim_position()+Vector3.BACK,Vector3.FORWARD,20,3)
	var packet := birth(spear) # Simulate a delayed datagram, not delivered yet.
	spear._fly(STEP)
	check(not spear.flying and spear.get_parent()==dummy._pivot and dummy.is_physics_processing(), "Near-muzzle material alone catches and rocks the moving pad")
	var rest := stream._throw_rest(spear)
	stream.receive_throw_end(packet[3],bytes_to_var(var_to_bytes(rest)))
	var count := dummy._pivot.get_child_count()
	var copy := dummy._pivot.get_child(-1) as Blade
	stream.receive_throw_end(packet[3],rest)
	stream.receive_throw(packet)
	check(copy!=null and copy!=spear and not copy.flying and copy.piece_id.is_empty() and not copy.authoritative_damage and copy.hit_mask==0, "End-before-birth seats only an inert copy at the validated fixture")
	if copy == null:
		return
	check(count==dummy._pivot.get_child_count() and stream._throw_mirrors.get(packet[3])==copy, "Duplicate ends and a tardy birth cannot resurrect or double the blade")
	dummy._physics_process(STEP)
	check(copy._visual.global_transform.is_equal_approx(spear._visual.global_transform), "The two seated meshes follow the same moving sewn surface")

func body_booking(body: Body) -> void:
	var hp := body.health
	body.rig.set_sword(1)
	body.rig.set_weapon("sword")
	body.rig.set_shield(true)
	body.set_block(true, Vector3.BACK)
	var wind := body.stamina
	var blocked := shot("sword", 6, body.global_position + Vector3(0, 1, 1.68), Vector3.FORWARD, 60, 3)
	blocked.piece_id = "javelin_iron"
	blocked._fly(0.05)
	check(not blocked.flying and not blocked.lodged and body.lodged_pieces().is_empty()
		and body.health == hp and body.stamina == wind - Body.Combat.SHIELD_BLOCK_STAMINA,
		"an incoming javelin hits the raised shield without lodging a recoverable weapon in the player")
	body.set_block(false, Vector3.ZERO)
	var spear := shot("sword",6,body.global_position+Vector3(0,1,1.68),Vector3.FORWARD,20,3)
	spear.piece_id = "javelin_iron"
	var packet := birth(spear)
	stream.receive_throw(packet)
	var copy := world.get_child(-1) as Blade
	spear._fly(STEP)
	check(spear.flying and body.health==hp and body.lodged_pieces().is_empty(), "The same point across a real body cannot book early damage or a pickup")
	for i in 8:
		spear._fly(STEP)
		if not spear.flying: break
	check(spear.lodged and body.health<hp and body.lodged_pieces()==["javelin_iron"], "Only the original ray spends the hit and lodges exactly one catalog piece")
	var end := stream._throw_rest(spear)
	stream.receive_throw_end(packet[3],end)
	stream.receive_throw(packet)
	check(not end.has("pose") and copy.is_queued_for_deletion() and not copy.visible, "Lodged host steel retires its replica instead of creating another recoverable piece")
	check(body.take_lodged()=="javelin_iron" and body.take_lodged().is_empty(), "There is exactly one piece to recover")


func target(at: Vector3, layer := 2, shapes := 1) -> Target:
	var unit := Target.new()
	unit.collision_layer = layer
	unit.position = at
	for i in shapes:
		var shape := CollisionShape3D.new()
		var sphere := SphereShape3D.new()
		sphere.radius = 0.30
		shape.shape = sphere
		unit.add_child(shape)
	world.add_child(unit)
	return unit


func wide_throw() -> void:
	var at := Vector3(48, 2, 0)
	var primary := target(at + Vector3.RIGHT * 0.87)
	var neighbour := target(at + Vector3.RIGHT * 1.95, 2, 2)
	neighbour.health = 2.0
	var distant := target(at + Vector3.RIGHT * 3.1)
	var ally := target(at + Vector3(1.1, 0.6, 0), 4)
	var caster := target(at + Vector3.LEFT * 0.55)
	var covered := target(at + Vector3(0.9, 0, -1.1))
	slab(at + Vector3(1, 0, -0.65), Vector3(2, 2, 0.04))
	var miss := target(at + Vector3(10.94, 0, 0))
	var past := target(at + Vector3(20.85, 0, 0))
	var history := History.new()
	history.record(1, [past])
	past.position.x += 5.0
	history.record(2, [past])
	var wall_at := at + Vector3.RIGHT * 30.0
	slab(wall_at, Vector3(5, 3, 0.06))
	var near_wall := target(wall_at + Vector3(1.2, 0, 0.5))
	var behind := target(wall_at + Vector3(0.3, 0, -0.4))
	await physics_frame
	await physics_frame
	var hits: Array = []
	var kills: Array = []
	var blade := shot("dagger", 2, at + Vector3.BACK * 2.0, Vector3.FORWARD, 68, 7)
	blade.shooter = caster
	blade.on_hit = func(unit, _where, _paid, _crit, _proc): hits.append(unit)
	blade.on_splash = func(unit, died, _paid):
		if died: kills.append(unit)
	blade._fly(0.06) # Both endpoints miss the target, even with padding.
	blade._fly(STEP)
	check(not blade.flying and hits == [primary] and primary.health == 93.0 and primary.hits == 1,
		"a fast flank graze inside three body radii pays one full direct hit")
	check(neighbour.hits == 1 and is_equal_approx(neighbour.health, -0.8) and neighbour.source == 3 and kills == [neighbour],
		"a two-shape neighbour takes only 40% and credits its kill to the thrower")
	check(distant.hits == 0 and ally.hits == 0 and caster.hits == 0 and covered.hits == 0,
		"splash respects distance, cover, the thrower and the party")
	var wide := shot("dagger", 2, at + Vector3(10, 0, 2), Vector3.FORWARD, 68, 3)
	wide._fly(0.06)
	check(wide.flying and miss.hits == 0, "outside triple width the throw continues without a phantom burst")
	var late := shot("dagger", 2, at + Vector3(20, 0, 2), Vector3.FORWARD, 68, 3)
	late.lag_comp = history
	late.lag_ticks = 1
	late._fly(0.06)
	check(not late.flying and past.hits == 1 and past.health == 93.0, "rewind accepts the same wide graze")
	var wall_hit := shot("dagger", 2, wall_at + Vector3.BACK * 2.0, Vector3.FORWARD, 68, 3)
	wall_hit._fly(0.06)
	check(not wall_hit.flying and near_wall.hits == 1 and is_equal_approx(near_wall.health, 97.2) and behind.hits == 0,
		"an impact on scenery splashes only the near side, never catching a body through the wall")
	var close := shot("dagger", 0, miss.position + Vector3.LEFT * 0.65, Vector3.FORWARD, 60, 3)
	close._fly(STEP)
	check(not close.flying and miss.health == 93.0, "an overlap at release counts even if the throw immediately exits")
	var receipt: Dictionary = bytes_to_var(var_to_bytes(stream._throw_rest(blade)))
	check(receipt.has("splash") and receipt.splash.is_equal_approx(blade.global_position) and not receipt.has("pose"),
		"a body impact sends only the actual burst location to the guest")
	stream.receive_throw_end(405, receipt)
	stream.receive_throw_end(405, receipt)
	check(primary.hits == 1 and neighbour.hits == 1 and not stream._throw_mirrors.has(405),
		"a replicated impact without a birth cannot repeat damage or create loot")
