extends SceneTree
## Real run body constructors and their normal strike/launch/move paths. Run:
## godot --headless --path . --script res://tests/elite_rank_regression.gd
const Watcher = preload("res://scripts/warband/cage_watcher.gd")
const Bowman = preload("res://scripts/warband/watcher_archer.gd")
const Caster = preload("res://scripts/warband/watcher_caster.gd")
const Demon = preload("res://scripts/devil_mob.gd")
const Clone = preload("res://scripts/ranger_clone.gd")
const Arrow = preload("res://scripts/arrow.gd")
const Fire = preload("res://scripts/warband/demon_fire.gd")
const Hitbox = preload("res://scripts/hitbox.gd")

var failures := 0
var strike_amount := 0.0

var corpses: Array[Dictionary] = []
var fields: Array[Node3D] = []

func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func run() -> void:
	await physics_frame
	for species in Demon.PROFILES:
		pair(Demon, species)
	pair(Watcher, "hollow_runt")
	pair(Bowman, "hollow_warden")
	pair(Caster, "hollow_warden")
	pair(Clone, "ranger_clone")
	# All pairs fall concurrently. Check after the simulator bakes the pose,
	# not just while the skin still has the original animation underneath it.
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(240, 1, 60)
	shape.shape = box
	floor_body.position = Vector3(80, -0.5, 0)
	floor_body.add_child(shape)
	root.add_child(floor_body)
	for _poll in 40:
		await create_timer(0.25).timeout
		if corpses.all(func(row): return row.skeleton.has_meta("corpse_limp_pose")):
			break
	for row in corpses:
		var skeleton: Skeleton3D = row.skeleton
		check(skeleton.has_meta("corpse_limp_pose"), row.note + " didn't settle")
		var span := _skull_span(row)
		check(absf(span / float(row.live_span) - 1.0) < 0.015,
			"%s settled skull: %.4f m living, %.4f m held" % [row.note, row.live_span, span])
	for field in fields:
		field.free()
	floor_body.free()
	print("ELITE_RANK_REGRESSION failures=%d" % failures)
	quit(1 if failures else 0)


func spawn(field: Node3D, script: Script, species: String, x: float, remote := false):
	var pen := Node3D.new()
	field.add_child(pen)
	pen.position.x = x
	var mob = script.new()
	mob.name = "RogueTest_02_0004" # same variant roll in separate worlds
	if script != Clone:
		mob.mob_id = species
	pen.add_child(mob)
	if script == Clone:
		mob.configure(4, 2, not remote, "scene")
		mob._equip_mode("sword")
	elif remote:
		mob.mark_replica()
	if script == Watcher:
		mob.arm("club_makeshift")
	return mob


func collision(mob) -> CollisionShape3D:
	return mob._collider if mob is Clone else mob._collision


func reach(mob) -> float:
	return mob.rig.melee_reach("right") if mob is Clone else float(mob.profile.reach)


func blow(mob) -> float:
	return mob._melee_damage() if mob is Clone else mob._strike_damage()


func pair(script: Script, species: String) -> void:
	var field := Node3D.new()
	field.position.x = fields.size() * 19.0
	fields.append(field)
	root.add_child(field)
	var normal = spawn(field, script, species, -12.0)
	var ranked = spawn(field, script, species, 0.0)
	var copy = spawn(field, script, species, 12.0, true)
	var base := collision(normal).shape as CapsuleShape3D
	var height := base.height
	var radius := base.radius
	var base_reach := reach(normal)
	var base_blow := blow(normal)
	var base_zone: Vector2 = normal.head_hit_profile()
	var base_head: Vector3 = normal.to_local(normal.head_hitbox_center())
	var kit: String = ranked.held_weapon_id() if script == Clone else str(ranked.weapon_item) if ranked is Watcher else str(ranked.mob_id)
	ranked.health *= 0.7
	var wounded := float(ranked.health)
	for boss in [false, true]:
		var size := 1.5 if boss else 1.3
		var power := 1.65 if boss else 1.35
		var note := "%s/%s: " % [species, "boss" if boss else "elite"]
		for mob in [ranked, copy]:
			mob.apply_rank(boss)
			mob.apply_rank(boss) # repeated mark / upgraded elite must never stack
			var collider := collision(mob)
			var cap := collider.shape as CapsuleShape3D
			check(cap != base and is_equal_approx(cap.height, height * size) and is_equal_approx(cap.radius, radius * size), note + "wrong instance capsule")
			check(is_equal_approx(collider.position.y, cap.height / 2.0), note + "feet not on the capsule base")
			check(mob.scale.is_equal_approx(Vector3.ONE) and collider.scale.is_equal_approx(Vector3.ONE), note + "scaled a physics transform")
			check(is_equal_approx(reach(mob), base_reach * size), note + "strike reach")
			check(is_equal_approx(blow(mob), base_blow * power), note + "blow")
			var head: Vector3 = mob.head_hitbox_center()
			var zone: Vector2 = mob.head_hit_profile()
			check(mob.to_local(head).y > base_head.y * 1.15 and is_equal_approx(zone.y, base_zone.y * size), note + "unscaled head")
			check(Hitbox.is_headshot(mob, head) and not Hitbox.is_headshot(mob, head + Vector3.UP * (zone.y + 0.05)), note + "head boundary")
			var chest: Vector3 = mob.to_local(mob.get_aim_position())
			check(chest.is_finite() and chest.y > 0.0 and chest.y < cap.height, note + "aim off torso")
			check(mob.rank_tag_height() > maxf(cap.height, mob.to_local(head).y + zone.y), note + "tag overlaps body")
		if ranked is Watcher:
			check(ranked.weapon_item == kit and ranked.variant_signature() == normal.variant_signature(), note + "replaced variant or arm")
			check(is_equal_approx(ranked.body_scale(), normal.body_scale() * size), note + "lost species fit")
		elif ranked is Clone:
			check(ranked.held_weapon_id() == kit and is_equal_approx(ranked.rig.body_scale(), size), note + "replaced clone kit or stride")
		elif ranked._visual.is_fitted():
			check(ranked.mob_id == kit and is_equal_approx(ranked._visual.drawn_height(), normal._visual.drawn_height() * size), note + "lost fitted rig scale")
		else:
			ranked._visual.set_motion(Vector3.RIGHT * 3.0, true)
			check(is_equal_approx(ranked._visual._speed, 3.0 / size), note + "imported clip ignores stride length")
		check(is_equal_approx(ranked.health, wounded), note + "rank healed owner")
		check(is_equal_approx(base.height, height) and is_equal_approx(base.radius, radius) and is_equal_approx(blow(normal), base_blow) and is_equal_approx(reach(normal), base_reach), note + "rank bled into normal sibling")
	var normal_speed := drive(normal)
	check(normal_speed > 0.0 and is_equal_approx(drive(ranked), normal_speed * 1.15), species + ": actual boss travel speed")
	if ranked is Bowman or ranked is Clone:
		var normal_shot := loose(normal, copy)
		check(normal_shot > 0.0 and is_equal_approx(loose(ranked, copy), normal_shot * 1.65), species + ": shaft payload")
	if ranked is Caster:
		ranked._cast_aim = copy.global_position
		ranked._resolve_cast("fireball")
		var missile = ranked._cast_missile
		check(is_instance_valid(missile) and is_equal_approx(float(missile.spell.damage), float(Fire.SPELLS.fireball.damage) * 1.65), species + ": spell payload or shared row mutation")
	elif not ranked is Bowman:
		if ranked is Clone:
			ranked._equip_mode("sword")
		strike(ranked, copy, base_reach * 1.4, base_blow * 1.65)
	# A gate surcharge must affect real movement and strikes once, without
	# modifying the profile used by another instance of the same species.
	var prior := blow(normal)
	var peer_blow := blow(ranked)
	normal.apply_trial(1.5, 1.5)
	check(is_equal_approx(drive(normal), normal_speed * 1.5), species + ": faster gate travel")
	check(is_equal_approx(blow(normal), prior * 1.5) and is_equal_approx(blow(ranked), peer_blow), species + ": local gate damage")
	plant(ranked, copy)
	normal.free()
	death_pair(ranked, copy, species)


func death_pair(actor, copy, species: String) -> void:
	copy.apply_snapshot(actor.snapshot(), 700)
	var probes := []
	for mob in [actor, copy]:
		var rig = mob.rig if mob is Clone else mob._visual.rig if mob is Watcher else mob._visual._rig
		var sk: Skeleton3D = rig.skeleton if rig != null else mob._visual._skeleton
		if rig != null:
			# Put a non-neutral solve on the skeleton. Cancelling a cut, hit or
			# draw into READY before the fall would move these landmarks.
			rig.set_hit_react(0.23)
		var row := _skull_probe(mob, sk)
		var note := species + (" guest" if mob == copy else " host")
		check(not row.is_empty(), note + " missing rigid visible skull vertices")
		if row.is_empty():
			continue
		row.note = note
		row.live_span = _skull_span(row)
		row.hand = sk.find_bone("hand_r") if rig != null else sk.find_bone("front_paw_r")
		row.hand_at_hit = mob.to_local(sk.to_global(sk.get_bone_global_pose(row.hand).origin))
		probes.append(row)
		corpses.append(row)
	# Exercise a hidden clone and a small devil on a guest; keep the armed
	# watchers visible to cover their disarm in the very same death receipt.
	if copy is Clone or species == "spawn":
		copy.mob_lod_sweep(200.0, 200.0)
		check(not copy.visible, species + " guest fixture was not parked")
	actor.take_damage(99999.0, 0)
	copy.apply_snapshot(actor.snapshot(), 701)
	for row in probes:
		var sk: Skeleton3D = row.skeleton
		var mob: Node3D = row.mob
		check(mob.visible and sk.has_meta("corpse_ragdoll"), row.note + " missing corpse handoff")
		check(absf(_skull_span(row) / float(row.live_span) - 1.0) < 0.005,
			row.note + " skull resized on the death receipt")
		var hand := mob.to_local(sk.to_global(sk.get_bone_global_pose(row.hand).origin))
		check(hand.distance_to(row.hand_at_hit) < 0.004, row.note + " resampled the lethal pose")


## Two distant vertices driven rigidly by the head, from the mesh this actor
## really draws. Use its inverse bind, not a ranger-sized test socket: the
## beast has its own skull and the fitted skins have their own bind frames.
func _skull_probe(mob: Node3D, sk: Skeleton3D) -> Dictionary:
	var head := sk.find_bone("Head")
	if head < 0:
		head = sk.find_bone("head")
	if head < 0:
		return {}
	for mesh: MeshInstance3D in mob.find_children("*", "MeshInstance3D", true, false):
		if mesh.skin == null or not mesh.is_visible_in_tree() or mesh.get_node_or_null(mesh.skeleton) != sk:
			continue
		var bind := -1
		for j in mesh.skin.get_bind_count():
			if mesh.skin.get_bind_name(j) == sk.get_bone_name(head):
				bind = j
				break
		if bind < 0:
			continue
		for surface in mesh.mesh.get_surface_count():
			var arrays := mesh.mesh.surface_get_arrays(surface)
			if arrays[Mesh.ARRAY_BONES] == null or arrays[Mesh.ARRAY_WEIGHTS] == null:
				continue
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			var stride := joints.size() / verts.size()
			var first := Vector3.INF
			for v in verts.size():
				for k in stride:
					var slot := v * stride + k
					if joints[slot] != bind or weights[slot] < 0.99999:
						continue
					if not first.is_finite():
						first = verts[v]
					elif first.distance_squared_to(verts[v]) > 0.0036:
						var inverse_bind := mesh.skin.get_bind_pose(bind)
						return {"mob":mob, "skeleton":sk, "head":head,
							"a":inverse_bind * first, "b":inverse_bind * verts[v]}
	return {}


func _skull_span(row: Dictionary) -> float:
	var sk: Skeleton3D = row.skeleton
	var frame := sk.global_transform * sk.get_bone_global_pose(row.head)
	return (frame * Vector3(row.a)).distance_to(frame * Vector3(row.b))


func drive(mob) -> float:
	# Feed a full-speed intent into the live integrator. Long enough for even
	# the airborne acceleration to reach cruise, without running another brain.
	mob._move_intent = Vector3.RIGHT
	mob.velocity = Vector3.ZERO
	if mob is Clone:
		mob._move_speed = mob._pace(5.8)
		# This lane has no floor yet: at 8 m/s² the fast gate needs more
		# than one second to reach cruise, unlike a normal or ranked clone.
		mob._apply_motion(2.0, Vector3.ZERO)
	else:
		mob._move_speed = float(mob.profile.run_speed)
		mob._drive(1.0)
	return mob.velocity.x


func loose(mob, target) -> float:
	var origin: Vector3
	if mob is Clone:
		mob._equip_mode("bow")
		origin = mob.rig.get_arrow_origin()
		mob._on_bow_released(origin, Vector3.FORWARD, 30.0, 1.0)
	else:
		mob._target = target
		mob._resolve_strike()
		origin = mob._bow_origin()
	for child in mob.get_parent().get_children():
		if child is Arrow:
			if mob is Clone or mob._rank_size != 1.0:
				check(child.global_position.distance_to(origin) < 0.15, "shaft did not leave the bow")
			return child.damage
	return 0.0


func strike(mob, target, gap: float, expected: float) -> void:
	strike_amount = 0.0
	mob.attacked.connect(func(_caster, amount, _victim): strike_amount += amount)
	var forward: Vector3 = -mob.rig.global_basis.z.normalized() if mob is Clone else -mob.global_basis.z.normalized()
	target.global_position = mob.global_position + forward * gap
	if mob is Clone:
		mob._swing_victim = target
		mob._resolve_melee()
	else:
		mob._target = target
		mob._resolve_strike()
	check(is_equal_approx(strike_amount, expected), "scaled melee did not contact its extended range")
	target.global_position += forward * 3.0
	if mob is Clone:
		mob._resolve_melee()
	else:
		mob._resolve_strike()
	check(is_equal_approx(strike_amount, expected), "scaled melee reached beyond its weapon")


func plant(mob, copy) -> void:
	mob.state = "CIRCLE"
	mob.velocity = Vector3(3.0, 0.0, 2.0)
	mob.hold_elite_rite(true)
	mob._physics_process(1.0 / 60.0)
	check(mob.state in ["CAST", "RITE"] and mob.velocity.x == 0.0 and mob.velocity.z == 0.0 and mob.velocity.y < 0.0, "rite did not plant a falling caster")
	copy.hold_elite_rite(true)
	check(not copy._rite_held, "replica took control of an external action")
	mob.stagger(0.4)
	check(mob.state == "STAGGER", "rite masked the normal stagger")
	mob._physics_process(1.0 / 60.0)
	check(mob.velocity.x == 0.0 and mob.velocity.z == 0.0, "stagger released a still-active cast's feet")
	mob.hold_elite_rite(false) # conductor cancels a staggered windup, not its flinch
	check(not mob._rite_held and mob.state == "STAGGER", "releasing channel cancelled the stagger")
