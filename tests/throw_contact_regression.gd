extends SceneTree
## Physics fixtures for the two separate contracts: where the visible steel
## stops, and where the original throw ray may actually book a wound/pickup.

const Blade = preload("res://scripts/thrown_weapon.gd")
const Archer = preload("res://scripts/archer.gd")
const Session = preload("res://scripts/warband/warband_session.gd")
const Dummy = preload("res://scripts/warband/training_dummy.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const Limits = preload("res://scripts/net_limits.gd")
const STEP := 1.0/60.0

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
	check(end.is_empty() and copy.is_queued_for_deletion() and not copy.visible, "Lodged host steel retires its replica instead of creating another recoverable piece")
	check(body.take_lodged()=="javelin_iron" and body.take_lodged().is_empty(), "There is exactly one piece to recover")
