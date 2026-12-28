extends SceneTree
## Work delivered by one fireball blast, not the size of BloodSurface's cache.
## Four paid receipts on two different fitted skins. The same blast lands again
## before any stain expires. The flat floor removes terrain shape as a reason
## to upload a different mesh for every drop. No clock or renderer timings.

const Actor = preload("res://scripts/warband/warband_body.gd")
const Watcher = preload("res://scripts/warband/cage_watcher.gd")
const Surface = preload("res://scripts/blood_surface.gd")
const Fx = preload("res://scripts/blood_fx.gd")
const Arrow = preload("res://scripts/arrow.gd")
const Equipment = preload("res://scripts/player_state.gd")
const CENTRE := Vector3(0, 0.95, -12)
const DAMAGE := 12.0
# Allows a main patch and three variants, or one shared shape per victim per
# blast. Applies to NEW floor geometry, not the number of stains we can show.
const FLAT_MESH_BUDGET := 4

var world := Node3D.new()
var caster := Actor.new()
var victims: Array[Watcher] = []
var failures := 0
var seen_floor_meshes := {}


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func watcher_at(species: String, offset: Vector3) -> Watcher:
	var mob := Watcher.new()
	mob.name = "ContactWatcher%d" % world.get_child_count()
	mob.mob_id = species
	mob.health_pool = 5000.0
	mob.position = Vector3(CENTRE.x, 0, CENTRE.z) + offset
	world.add_child(mob)
	mob.guard_between_swings = false
	mob.set_physics_process(false)
	return mob


func run() -> void:
	root.add_child(world)
	current_scene = world
	var floor_body := StaticBody3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40, 1, 40)
	var shape := CollisionShape3D.new()
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position.y = -0.5
	world.add_child(floor_body)
	Fx.prewarm() # As in world_scene: warm materials, NOT the bodies or field.
	check(ResourceLoader.has_cached("res://scripts/blood_field.gd"),
		"the first wound must not synchronously open the field script and its garment data")
	caster.authoritative = true
	world.add_child(caster)
	caster.configure(1, "Caster", Vector3.ZERO)
	caster.combat.target_mask = Watcher.WATCHER_LAYER
	for offset in [Vector3.LEFT, Vector3.RIGHT, Vector3.BACK, Vector3.FORWARD]:
		var species := Watcher.STALKER_ID if victims.size() == 3 else Watcher.WARDEN_ID
		victims.append(watcher_at(species, offset * 2.0))
	var outside := watcher_at(Watcher.WARDEN_ID, Vector3.RIGHT * 7.0)
	for _tick in 4:
		await physics_frame
	var ground_counts := {}
	var wound_amounts := {}
	for beat in range(1, 3):
		var before := Surface.measurements
		var paid: int = caster.combat.ability_blast(CENTRE, 3.0, DAMAGE)
		var measured := Surface.measurements - before
		check(paid == victims.size(), "blast %d paid %d of four bodies" % [beat, paid])
		for mob in victims:
			check(is_equal_approx(mob.health, mob.max_health - beat * DAMAGE),
				"blast %d did not pay exactly one wound to %s" % [beat, mob.name])
		check(outside.health == outside.max_health, "out-of-range watcher took damage")
		check(measured == 0, "blast %d synchronously measured %d garments" % [beat, measured])
		# Allow presentation through the next frame; health above must be immediate.
		await process_frame
		await physics_frame
		var marks := _floor_marks()
		var previous := seen_floor_meshes.size()
		for mark in marks:
			seen_floor_meshes[mark.mesh.get_instance_id()] = true
		var fresh := seen_floor_meshes.size() - previous
		print("HIT_CONTACT_COST beat=", beat, " shell_builds=", measured,
			" floor_marks=", marks.size(), " new_floor_meshes=", fresh)
		check(fresh <= FLAT_MESH_BUDGET, "blast %d exposed %d new flat-floor meshes (budget %d)"
			% [beat, fresh, FLAT_MESH_BUDGET])
		for mob in victims:
			# Even the light wound keeps its main splat and two satellite drops.
			# Reusing their geometry is fine; yesterday's marks aren't this hit.
			var count := _ground_near(marks, mob)
			check(count >= int(ground_counts.get(mob, 0)) + 3,
				"missing ground spatter at %s on beat %d" % [mob.name, beat])
			ground_counts[mob] = count
			var tint_amount := _wound_tint_on_worn_skin(mob)
			check(tint_amount > float(wound_amounts.get(mob, 0.0)),
				"missing or unstacked armor blood tint on %s on beat %d (got %.3f)"
				% [mob.name, beat, tint_amount])
			wound_amounts[mob] = tint_amount
			check(not _has_floating_wound(mob),
				"unexpected floating BloodSoak mesh on %s on beat %d" % [mob.name, beat])
		check(_ground_near(marks, outside) == 0 and is_zero_approx(_wound_tint_on_worn_skin(outside)),
			"miss painted the out-of-range watcher")
	await _dressed_arrow()
	_check_steel()
	world.queue_free()
	await process_frame
	await _check_ledge()
	print("HIT_CONTACT_COST_REGRESSION failures=", failures)
	quit(0 if failures == 0 else 1)


## The other cold consumer is a shaft clipped against a dressed player's
## posed cloth before recoil. Use the cast lane's armour, not a synthetic skin.
func _dressed_arrow() -> void:
	var kit := {"head": 2, "chest": 1, "hands": 1, "legs": 1, "feet": 1}
	caster.rig.apply_loadout(Equipment.build_loadout("sword_arming", "", kit))
	await physics_frame
	var sk: Skeleton3D = caster.rig.skeleton
	var bone := sk.find_bone("spine_02")
	check(bone >= 0, "dressed receiver exposes its live chest")
	if bone < 0:
		return
	var aim := (sk.global_transform * sk.get_bone_global_pose(bone)).origin
	var arrow := Arrow.new()
	arrow.source_id = caster.slot + 1
	arrow.hit_mask = 4
	arrow.gravity_scale = 0.0
	world.add_child(arrow)
	arrow.set_physics_process(false)
	var before := Surface.measurements
	var health := caster.health
	var excluded: Array[RID] = []
	arrow.launch(aim + Vector3.BACK * 2.0, Vector3.FORWARD, 40.0, DAMAGE, excluded)
	arrow._physics_process(0.075)
	check(caster.health < health and not arrow.flying, "the dressed body pays the terminal shot")
	var mount := arrow.get_parent() as BoneAttachment3D
	check(arrow.is_visible_in_tree() and mount != null and mount.get_parent() == sk \
		and sk.find_bone(mount.bone_name) >= 0, "shaft seats on the posed wearer, not the capsule")
	var smear := false
	for part: MeshInstance3D in arrow.find_children("*", "MeshInstance3D", true, false):
		if part.get_meta("blood_stain", "") == "coating" and part.mesh != null:
			smear = true
	check(smear, "a seated shaft carries its blood")
	check(Surface.measurements == before, "first shaft seat and wound used the worn panels without measuring")


## Independent hits need distinct poses, not newly triangulated steel stains.
func _check_steel() -> void:
	var blade: Node3D = caster.rig.blood_weapon_anchor("right")
	check(is_instance_valid(blade), "the dressed actor has a stainable blade")
	if not is_instance_valid(blade): return
	var shared: Mesh
	var count := 0
	for amount: float in [12.0, 32.0]:
		Fx.stain_weapon(caster.rig, amount, "right")
		var mark := blade.get_child(-1) as GeometryInstance3D
		check(mark != null and mark.get_meta("blood_stain", "") == "coating", "the paid blow paints the held blade")
		if mark == null: return
		var surface: Mesh
		if mark is MultiMeshInstance3D:
			surface = mark.multimesh.mesh
			check(mark.multimesh.instance_count == (4 if amount >= 30 else 3), "keep the smear and every droplet")
		elif mark is MeshInstance3D: surface = mark.mesh
		check(surface != null and (shared == null or shared == surface), "a second hit must not build another droplet surface")
		shared = surface
		count += 1
	print("STEEL_RECEIPTS ", count)


func _floor_marks() -> Array[MeshInstance3D]:
	var marks: Array[MeshInstance3D] = []
	for node in world.find_children("*", "MeshInstance3D", true, false):
		var mark := node as MeshInstance3D
		if mark.get_meta("blood_stain", "") == "splat" and mark.is_visible_in_tree() \
				and not mark.is_queued_for_deletion() and mark.mesh != null and mark.mesh.get_surface_count() > 0:
			marks.append(mark)
	return marks


func _ground_near(marks: Array[MeshInstance3D], mob: Watcher) -> int:
	var count := 0
	for mark in marks:
		var centre := mark.to_global(mark.get_aabb().get_center())
		# The satellites can scatter 0.95 m on both axes. The four
		# neighbourhoods are disjoint (adjacent victims are sqrt(8) m apart).
		if absf(centre.y) < 0.08 and centre.distance_to(mob.global_position) < 1.40:
			count += 1
	return count


func _wound_tint_on_worn_skin(mob: Watcher) -> float:
	var best := 0.0
	for node in mob.blood_rig().find_children("*", "MeshInstance3D", true, false):
		var skin := node as MeshInstance3D
		if skin.skin == null or not skin.is_visible_in_tree():
			continue
		for surface in skin.mesh.get_surface_count():
			var mat := skin.get_active_material(surface)
			if mat == null:
				continue
			var next := mat.next_pass as ShaderMaterial
			while next != null:
				if next.has_meta("blood_tint"):
					best = maxf(best, float(next.get_shader_parameter(&"amount")))
					break
				next = next.next_pass as ShaderMaterial
	return best


func _has_floating_wound(mob: Watcher) -> bool:
	for node in mob.find_children("*", "MeshInstance3D", true, false):
		if node.get_meta("blood_stain", "") == "wound":
			return true
	return false


## A high contact beside the lip of a tilted, lifted floor. The next island
## replaces the floor, not the scene or its blood field.
func _check_ledge() -> void:
	var scene := Node3D.new()
	scene.position = Vector3(3, 620, 5)
	root.add_child(scene)
	current_scene = scene
	var ledge := StaticBody3D.new()
	ledge.rotation.z = deg_to_rad(15.0)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4, 1, 4)
	shape.shape = box
	shape.position.y = -0.5
	ledge.add_child(shape)
	scene.add_child(ledge)
	await physics_frame
	await physics_frame
	var edge := ledge.to_global(Vector3(1.94, 0, 0))
	var field := Fx.field_for(scene)
	Fx.impact(scene, edge + Vector3.UP * 1.8, Vector3.UP, 36.0, true)
	check(field.surface_stain_count() > 0, "a head-height impact drops blood to the floor")
	Fx.wound(scene, null, edge + Vector3.UP, 36.0, false, true)
	field.footprint(edge, Vector3.RIGHT, 1.0)
	var kinds := {}
	for mark: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		var kind := str(mark.get_meta("blood_stain", ""))
		if kind.is_empty(): continue
		kinds[kind] = true
		for vertex: Vector3 in mark.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			var p := ledge.to_local(mark.to_global(vertex))
			if p.y < -0.001 or p.y > 0.015 or maxf(absf(p.x), absf(p.z)) > 2.001:
				check(false, "%s left the supporting face at %s" % [kind, p])
				break
	check(kinds.has_all(["splat", "pool", "footprint"]) and field.is_in_blood(edge),
		"the ledge still carries spatter, a live pool and a print")
	ledge.queue_free()
	await process_frame
	await process_frame
	check(field.surface_stain_count() == 0 and not field.is_in_blood(edge),
		"spatter and pools cannot hang over a replacement floor")
	scene.queue_free()
