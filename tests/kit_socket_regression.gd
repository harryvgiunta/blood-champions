extends SceneTree
## End-to-end presentation regression: dress a WarbandBody from the real item
## rows, aim through the actual shoulder eye, and feed its wire state to a guest.
## Distances are in the equipped mesh's local space, not a roomy wrist sphere.

const Body = preload("res://scripts/warband/warband_body.gd")
const Eye = preload("res://scripts/warband/possession_camera.gd")
const State = preload("res://scripts/player_state.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const Thrown = preload("res://scripts/thrown_weapon.gd")
const Staff = preload("res://scripts/staff.gd")
const NetLimits = preload("res://scripts/net_limits.gd")
const Rack = preload("res://scripts/roguelite/weapon_registry.gd")
const Procs = preload("res://tests/combat_proc_fixture.gd")

var host: Body
var guest: Body
var eye: Eye
class Room extends Node3D:
	var projectiles: Array = []

var world := Room.new()
var stream := preload("res://scripts/warband/warband_session.gd").new()
var checks := 0
var failures := 0
var host_releases := 0
var guest_releases := 0
var missile: Thrown
var tick := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func actor(authority: bool) -> Body:
	var body := Body.new()
	body.authoritative = authority
	world.add_child(body)
	body.configure(1,"Socket",Vector3.ZERO)
	body.set_process(false)
	body.set_physics_process(false)
	body.rig.set_physics_process(false)
	return body

func run() -> void:
	root.add_child(world)
	stream.world = world
	var floor_body := StaticBody3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80,0.5,80)
	var collider := CollisionShape3D.new()
	collider.shape = box
	floor_body.add_child(collider)
	floor_body.position.y = -0.25
	world.add_child(floor_body)
	host = actor(true)
	guest = actor(false)
	eye = Eye.new()
	world.add_child(eye)
	eye.set_process(false)
	eye.follow(host,true)
	host.rig.weapon_thrown.connect(_on_release)
	guest.rig.weapon_thrown.connect(func(_o,_d,_s,_c,_w,_i): guest_releases += 1)
	for tick in 60:
		await physics_frame
		host.velocity = Vector3.DOWN * 4.0
		host.move_and_slide()
		if host.is_on_floor(): break
	host.velocity = Vector3.ZERO
	host.rig.set_locomotion(Vector3.ZERO,host.is_on_floor())
	check(host.is_on_floor(),"Swap fixture is grounded on a real floor")
	for pitch in [Eye.LOOK_UP,0.0,Eye.LOOK_DOWN]:
		eye.swap()
		eye.rotate_view(0.73,pitch-eye.pitch)
		eye.update(0.4)
		var ray := eye.aim_ray()
		var direction: Vector3 = ray.direction
		check(direction.dot(-eye.camera.global_basis.z)>0.9999,"Centre ray follows the active camera shoulder")
		host.rig.aim_at(ray.origin+direction*40.0)
		host.combat.aim_point = ray.origin+direction*40.0
		for shield in ["shield_buckler","shield_kite","shield_tower","shield_wood"]:
			await board(shield,direction)
		for id in ["staff_fire","staff_bone"]:
			staff(id,direction)
		for id in Rack.all_ids():
			var piece := Rack.get_weapon(id)
			if piece.item_kind in ["sword", "dagger", "staff", "bow"]:
				throw_piece(id)
	check(guest_releases == 0,"No remote draw, release or return re-emits a throw")
	stream.free()
	world.queue_free()
	await process_frame
	print("KIT_SOCKET_REGRESSION checks=",checks," failures=",failures)
	quit(0 if failures == 0 else 1)

func dress(main: String, off: String = "") -> void:
	host.rig.apply_loadout(State.build_loadout(main,off,{}))
	if host.rig.staff_active:
		# The first five physics keys still contain the previous kit's pose.
		# A settled guard alone would never catch a long heel appearing in dirt.
		for frame in 5:
			check(mesh_lowest(host.rig.active_staff)>host.global_position.y-0.002,main+" clears the floor throughout the grounded swap")
			host.rig.advance_animation(1.0/60.0)
	host.rig.advance_animation(0.2)
	snapshot()

func snapshot() -> void:
	# The campaign envelope: tick, batch, mounted field.
	var entries := [[1,host.pack_body_snapshot()]]
	var batch: Array = NetLimits.batches(entries,[tick, 1])[0]
	var packet := var_to_bytes([tick,batch,1])
	check(packet.size()<=NetLimits.PAYLOAD,"Equipped body fits the RPC payload: %d bytes" % packet.size())
	var wire: Array = bytes_to_var(packet)
	guest.apply_snapshot(Body.unpack_body_snapshot(wire[1][0][1]),int(wire[0]))
	tick += 1

func settle() -> void:
	# A zero-dt snapshot applies the new clip but consumes none of its blend.
	for frame in 10:
		host.rig.advance_animation(1.0/60.0)
		guest.rig.advance_animation(1.0/60.0)
	snapshot()

func board(id: String, direction: Vector3) -> void:
	dress("sword_short",id)
	host.stamina = host.max_stamina
	await physics_frame
	await physics_frame
	check_board(host.rig,id+" carry")
	check(host.combat.start_block(direction),id+" enters parry from carry")
	settle()
	await physics_frame
	await physics_frame
	for rig in [host.rig,guest.rig]:
		check_board(rig,id+" guard")
		var disc: Node3D = rig.active_shield
		check(-disc.global_basis.z.dot(direction)>0.999,id+" barrier faces actual high/low camera ray on both peers")
		check(disc.global_basis.x.dot(rig.global_basis.x)>0.999,id+" rim does not roll over at the pole")
	var state: Dictionary = host.rig.get_animation_state()
	var pitched_size := var_to_bytes(host.rig.pack_animation_state(state)).size()
	state.draw = 0.0
	check(var_to_bytes(host.rig.pack_animation_state(state)).size()==pitched_size,"Pitched GUARD costs exactly a level GUARD on the wire")
	state.erase("draw")
	guest.rig.apply_animation_state(state)
	check(absf(guest.rig._block_normal.y)<0.0001,"Legacy guard without lift is level")
	snapshot() # restore the live pitch after the legacy decode check
	var host_elbow: Vector3 = host.rig.to_local(host.rig.get_joint_positions().left_elbow)
	var guest_elbow: Vector3 = guest.rig.to_local(guest.rig.get_joint_positions().left_elbow)
	var skill: String = {"shield_buckler":"shield_bash","shield_kite":"shield_charge","shield_tower":"shield_slam","shield_wood":"shield_bash"}[id]
	var definition := Rules.by_id(skill)
	if not Procs.prepare(host,"sword_short",skill):
		check(false,"Could not grant the shield attack "+skill)
		return
	if not host.block_ranged(-direction, -1, null, host.get_aim_position()) or host.ability.active_id != skill:
		check(false,"The shield block did not trigger "+skill)
		return
	host.set_block(false, Vector3.ZERO)
	# The same fitted board goes from guarding to striking on both peers.
	var to_cue: float = float(definition.cues[0].at) / host.ability.playback_rate
	while to_cue>0.0001:
		# The continuity limit is per authored animation frame, independent of
		# how quickly the triggering weapon traverses the performance.
		var dt := minf(to_cue, 1.0 / (60.0 * maxf(1.0,host.ability.playback_rate)))
		host.rig.advance_animation(dt)
		host.ability.advance(dt)
		guest.rig.advance_animation(dt)
		snapshot()
		var a: Vector3 = host.rig.to_local(host.rig.get_joint_positions().left_elbow)
		var b: Vector3 = guest.rig.to_local(guest.rig.get_joint_positions().left_elbow)
		check(a.distance_to(host_elbow)<0.25 and b.distance_to(guest_elbow)<0.25,
			"%s elbow traces a continuous guard-to-bash arc at %.3fs, pitch %.2f: host %s -> %s, guest %s -> %s" % [id,host.rig._phase_time,direction.y,host_elbow,a,guest_elbow,b])
		host_elbow = a
		guest_elbow = b
		to_cue -= dt
	snapshot()
	await physics_frame
	await physics_frame
	check_board(host.rig,id+" skill impact")
	var tail: float = (host.ability.duration - host.ability.elapsed) / host.ability.playback_rate + 0.001
	host.rig.advance_animation(tail)
	host.ability.advance(tail)

func check_board(rig, label: String) -> void:
	var disc = rig.active_shield
	var bar := disc.get_node("Visual/GripBar") as MeshInstance3D
	check(bar.is_visible_in_tree(),label+" has a real handle even on the wooden board")
	var cylinder := bar.mesh as CylinderMesh
	var palm := bar.to_local(rig.bow_hand.global_position)
	check(Vector2(palm.x,palm.z).length()<cylinder.top_radius+0.004 and absf(palm.y)<cylinder.height*0.5,
		"%s palm on the rendered %.0f mm bar, not the board centre: %s" % [label,cylinder.top_radius*2000,palm])
	var socket: Transform3D = rig._bone_world(rig._arms[0][2])*rig._sword_grip_left
	check(absf(socket.basis.z.normalized().dot(bar.global_basis.y.normalized()))>0.998,label+" grip runs along the bar")

func staff(id: String, direction: Vector3) -> void:
	dress(id)
	check(host.rig.staff_active and guest.rig.staff_active,id+" equipped on host and replica")
	for guarded in [false,true]:
		host.rig.set_blocking(guarded,direction)
		settle()
		for rig in [host.rig,guest.rig]:
			var held: Node3D = rig.active_staff
			for hand in [rig.bow_hand,rig.string_hand]:
				check_shaft(held,hand.global_position,id+" two-hand carry/guard")
			check(mesh_lowest(held)>rig.global_position.y-0.002,id+" actual shaft and heel clear the ground")
			var support: Transform3D = rig._bone_world(rig._arms[0][2])*rig._sword_grip_left
			check(support.basis.z.normalized().dot(held.global_basis.z.normalized())>0.998,id+" supporting fingers close across, not along, the shaft")
	host.rig.set_blocking(false)
	# Only the selected staff starter drives the hands; extra spells layer effects.
	for skill in Rules.starter_options_for_item(State.ITEMS[id]):
		var definition := Rules.by_id(skill)
		if Rules.on_melee_hit(definition): continue # Imbues retain the swing, not a cast pose.
		if not Procs.prepare(host,id,skill) or not host.combat.begin_staff() or host.ability.active_id != skill:
			check(false,id+" could not start "+skill)
			return
		# Advance across the attack/hold, not just the instant first key.
		# The fireball rolls across the half-turn between poses six frames
		# apart; sample each physics key, including that short bracer wind.
		var keys := maxi(8,ceili(float(definition.duration)*60)) if skill=="fireball" else 8
		var step: float = host.ability.duration / host.ability.playback_rate / keys
		for frame in range(1,keys):
			host.rig.advance_animation(step)
			host.ability.advance(step)
			guest.rig.advance_animation(step)
			snapshot()
			var rig = host.rig
			for r in [rig, guest.rig]:
				check(r.current_clip() == "performance/" + skill and is_equal_approx(r._player.current_animation_position, float(frame) / keys),
					skill+" samples the equipped performance at the cast beat")
			check_shaft(rig.active_staff,rig.string_hand.global_position,skill+" casting hand")
			if skill=="fireball":
				for body in [host,guest]:
					var r = body.rig
					var ulna: int = r._arms[1][1]
					var deviation: float = r.skeleton.get_bone_pose_rotation(ulna).angle_to(r.skeleton.get_bone_rest(ulna).basis.get_rotation_quaternion())
					check(deviation<deg_to_rad(172.0),"The fireball winds over the bracer without inverting the forearm (key %d, %.1f degrees)" % [frame, rad_to_deg(deviation)])
			if frame==floori(keys*0.5):
				for body in [host,guest]:
					var r = body.rig
					var head: Vector3 = r.active_staff.to_local(r.cast_origin())
					check(head.distance_to(Vector3(0,0,Staff.SHAFT_START-r.active_staff.blade_length))<0.001,skill+" cue originates inside the actual staff head")
					if skill == "fireball":
						var free: Vector3 = r.active_staff.to_local(r.bow_hand.global_position)
						check(Vector2(free.x,free.y).length()>0.07,skill+" retains the open casting hand")
		host.rig.advance_animation(step*1.1)
		host.ability.advance(step*1.1)
		check(host.rig.phase=="READY",skill+" returns to carry")

func check_shaft(held: Node3D, palm: Vector3, label: String) -> void:
	var local := held.to_local(palm)
	check(Vector2(local.x,local.y).length()<Staff.SHAFT_RADIUS+0.005 and local.z<=Staff.SHAFT_START and local.z>=Staff.SHAFT_START-held.blade_length,
		"%s palm meets the finite, 6 cm wide shaft: %s" % [label,local])

func mesh_lowest(piece: Node3D) -> float:
	var lowest := INF
	for node in piece.find_children("*","MeshInstance3D",true,false):
		var part := node as MeshInstance3D
		for surface in part.mesh.get_surface_count():
			var vertices: PackedVector3Array = part.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			for vertex in vertices:
				lowest = minf(lowest,part.to_global(vertex).y)
	return lowest

func throw_piece(id: String) -> void:
	dress(id)
	var rig = host.rig
	var held: Node3D = rig.main_hand_prop()
	var held_index: int = rig.throw_weapon_index()
	var entry: Dictionary = State.ITEMS[id]
	check(held_index==int(entry.index),id+" uses the catalog piece")
	if rig.weapon=="dagger":
		check(guest.rig.dagger_index==held_index,id+" actual replica has the same knife")
	for full in [false,true]:
		check(rig.begin_throw(),id+" enters throw")
		var load_left: float = rig.charge_seconds()*(1.01 if full else 0.43)
		var keys := 0
		while load_left>0.00001:
			var dt := minf(1.0/60.0,load_left)
			rig.advance_animation(dt)
			if keys%3==0:
				snapshot()
			else:
				guest.rig.advance_animation(dt)
			if id=="javelin_iron" and keys<8:
				for body in [host,guest]:
					var j: Dictionary = body.rig.get_joint_positions()
					for a in [[j.left_shoulder,j.left_elbow],[j.left_elbow,j.left_wrist]]:
						for b in [[j.right_shoulder,j.right_elbow],[j.right_elbow,j.right_wrist]]:
							var near := Geometry3D.get_closest_points_between_segments(a[0],a[1],b[0],b[1])
							check(near[0].distance_to(near[1])>0.024*body.rig.body_scale(),"Javelin guide clears the loaded arm on entry")
			keys += 1
			load_left -= dt
		snapshot()
		check(rig.phase==("T_HOLD" if full else "T_DRAW"),id+" chamber uses the charge clock")
		if entry.kind == "bow":
			check(held.get_grip_position().distance_to(rig.bow_hand.global_position) < 0.01,
				id + " stays at the support palm")
		elif entry.kind == "staff":
			var grip := held.to_local(rig.string_hand.global_position)
			check(Vector2(grip.x, grip.y).length() < 0.035 and grip.z < Staff.SHAFT_START,
				id + " stays on the staff shaft")
		else:
			var local := held.to_local(rig.string_hand.global_position)
			var radius := 0.021 if rig.weapon=="dagger" else 0.032
			check(Vector2(local.x,local.y).length()<radius and absf(local.z)<0.058,id+" palm on the real leather wrap")
		var old := held.global_transform
		var charge: float = rig.draw_amount
		var before := host_releases
		rig.release_throw()
		snapshot()
		check(host_releases==before+1 and is_instance_valid(missile),id+" emits exactly one launch")
		check(not held.visible and rig.phase=="T_RELEASE" and guest.rig.phase=="T_RELEASE",id+" leaves the hand on both peers")
		if missile != null:
			check(missile._visual.global_position.distance_to(old.origin)<0.001 and missile._visual.global_basis.is_equal_approx(old.basis),id+" starts in the actual held socket, including partial loads")
			var base := 24.0 if entry.kind in ["bow", "staff"] else float(rig.profile_for_hand("right").throw_speed)
			check(is_equal_approx(missile.velocity.length(), base * 2.0 * lerpf(0.45, 1.0, charge)),
				id + " doubles actual flight speed at both partial and full charge")
			match entry.kind:
				"dagger": check(missile._visual.dagger_kind==held_index,id+" does not turn into another knife in flight")
				"sword": check(missile._visual.skin==held.skin,id+" retains the held sword skin at release")
				"staff": check(missile._visual.staff_kind==held_index,id+" retains the staff head")
				"bow": check(missile._visual.bow_kind==held_index and not missile._visual.nocked_arrow.visible,id+" flies without an arrow")
			missile._fly(0.15)
			# The campaign and the run set their own gravity; the fanout must
			# not silently default to the campaign weight on a guest.
			if id=="javelin_iron":
				check((-missile._visual.global_basis.z.normalized()).dot(missile.velocity.normalized())>0.998,"Javelin flies point first instead of cartwheeling")
			world.projectiles.assign([missile])
			var births := stream.collect_new_missiles()
			check(births.size()==1,id+" publishes the throw itself")
			if births.size()==1:
				var event: Array = bytes_to_var(var_to_bytes(births[0]))
				check(NetLimits.fits([event]),id+" throw event fits a datagram")
				var children := world.get_child_count()
				stream.receive_throw(event)
				stream.receive_throw(event)
				var replica := world.get_child(-1) as Thrown
				check(world.get_child_count()==children+1 and replica!=null,id+" guest receives one thrown mesh, not an arrow")
				if replica!=null:
					check(replica.weapon_index==missile.weapon_index and not replica.authoritative_damage and replica.hit_mask==0 and replica.piece_id.is_empty(),id+" copy cannot damage or become loot")
					check(replica._visual.get_script() == held.get_script(), id + " guest sees the equipped weapon family")
					if entry.kind == "sword":
						check(replica._visual.skin==held.skin,id+" retains the held skin on the guest flight")
					check(replica._visual.global_transform.is_equal_approx(missile._visual.global_transform),id+" late birth matches the actual flight sample")
					missile._fly(0.05)
					replica._fly(0.05)
					check(replica.global_position.distance_to(missile.global_position)<0.001,id+" guest retains host arc")
					replica.queue_free()
			world.projectiles.clear()
			missile.queue_free()
			missile = null
		# Sample the same 60 Hz bodies and 20 Hz wire boundary as the live
		# game. Sending delta=0 snapshots instead of that frame's advance
		# exposed the one-handed chop outrunning the replica's elbow.
		var previous: Dictionary = guest.rig.get_joint_positions()
		var frame := 0
		while rig.phase=="T_RELEASE":
			rig.advance_animation(1.0/60.0)
			if frame%3==2:
				snapshot()
			else:
				guest.rig.advance_animation(1.0/60.0)
			var joints: Dictionary = guest.rig.get_joint_positions()
			for side in ["left_elbow","right_elbow"]:
				check(joints[side].distance_to(previous[side])<0.25*guest.rig.body_scale(),
					"%s %s follows release on 20 Hz snapshots (frame %d)" % [id,side,frame])
			previous = joints
			frame += 1
		check(held.visible and rig.phase=="T_RECOVER",id+" same piece returns during recovery")
		if rig.swings_two_handed():
			# The long steel returns to a low hand while the chop is still
			# unfolding. Measure the mesh, not only the hand or first key.
			while rig.phase=="T_RECOVER":
				check(mesh_lowest(held)>rig.global_position.y-0.002,id+" returned mesh clears the floor")
				rig.advance_animation(1.0/30.0)
		else:
			rig.advance_animation(rig.RECOVER_SECONDS)
		check(rig.phase=="READY",id+" returns to ready for the grounded kit swap")

func _on_release(origin: Vector3,direction: Vector3,speed: float,_charge: float,weapon: String,index: int) -> void:
	host_releases += 1
	missile = Thrown.new()
	missile.equip(host, weapon, index)
	missile.hit_mask = 0
	missile.gravity_scale = 1.35 if weapon=="sword" and index in [5,6] else 1.0
	world.add_child(missile)
	missile.set_physics_process(false)
	missile.launch(origin,direction,speed,0.0,[])
