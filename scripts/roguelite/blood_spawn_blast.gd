extends RefCounted
## A burst owns a single overlap query. Bite uses the same world-occlusion rule,
## but only tests the quarry it was already committed to.

const Elements = preload("res://scripts/elements.gd")
const VICTIM_LAYERS := 2 | 4
const SOURCE_ID := 94  # Hostile family, never a party slot.
const MAX_SHAPES := 512  # Includes child hurt areas as well as physical bodies.
const MAX_PUSH := 5.0


static func aim_of(body: Node3D) -> Vector3:
	if body.has_method("get_aim_position"):
		return body.call("get_aim_position")
	return body.global_position + Vector3.UP * 0.4


static func living(body) -> bool:
	return is_instance_valid(body) and body.is_inside_tree() and not body.is_queued_for_deletion() \
		and body.has_method("take_damage") and body.get("alive") == true \
		and body.get("downed") != true and body.get("replica") != true


static func clear_line(space: PhysicsDirectSpaceState3D, origin: Vector3, end: Vector3) -> bool:
	if origin.is_equal_approx(end):
		return true
	var ray := PhysicsRayQueryParameters3D.create(origin, end, 1)
	ray.hit_from_inside = true
	return space.intersect_ray(ray).is_empty()


static func _root_of(shape_owner: Node) -> Node3D:
	# Hurt areas can implement forwarding methods themselves. The actor, not
	# the forwarding proxy or individual shape index, is the receipt key.
	var root: Node3D
	var node := shape_owner
	while node != null:
		if node is Node3D and node.has_method("take_damage") and "alive" in node:
			root = node as Node3D
		node = node.get_parent()
	return root


static func resolve(source: CharacterBody3D, origin: Vector3, radius: float,
		damage: float, in_sanctuary: Callable) -> void:
	if not source.is_inside_tree() or source.get("replica") == true:
		return
	var volume := SphereShape3D.new()
	volume.radius = radius
	var overlap := PhysicsShapeQueryParameters3D.new()
	overlap.shape = volume
	overlap.transform.origin = origin
	overlap.collision_mask = VICTIM_LAYERS
	overlap.collide_with_areas = true
	overlap.exclude = [source.get_rid()]
	var space := source.get_world_3d().direct_space_state
	var seen := {}
	for hit in space.intersect_shape(overlap, MAX_SHAPES):
		if not is_instance_valid(hit.collider):
			continue
		var body := _root_of(hit.collider as Node)
		if body == source or not living(body) or seen.has(body):
			continue
		seen[body] = true
		if in_sanctuary.call(body.global_position):
			continue
		# A practice rupture must not farm the surrounding real encounter.
		if source.has_meta(&"admin_practice") and not body.has_meta(&"admin_practice") and not body is WarbandBody:
			continue
		var end := aim_of(body)
		var offset := end - origin
		var distance := offset.length()
		if distance >= radius or not clear_line(space, origin, end):
			continue
		var falloff := 1.0 - distance / radius
		var impulse := Vector3(offset.x, 0.0, offset.z).normalized() * (falloff * MAX_PUSH)
		if not body.has_method("apply_blast_impulse") and body.has_method("note_impact"):
			body.call("note_impact", impulse)
		# Always use the target's own damage/death path, including other blots.
		# No faction, roster, or original-quarry filter belongs here.
		var previous_health: Variant = body.get("health")
		body.call("take_damage", damage * falloff * Elements.exposure(body, Elements.FIRE), SOURCE_ID, false)
		if not living(body) or (previous_health != null and body.get("health") >= previous_health):
			continue  # No physical reaction to a dodge or a fully absorbed blow.
		if body.has_method("apply_blast_impulse"):
			body.call("apply_blast_impulse", impulse)
		elif body is CharacterBody3D:
			# note_impact on existing mobs records a *death* impulse. A survivor
			# receives a real horizontal kick, not a translation through a wall.
			var actor := body as CharacterBody3D
			actor.velocity += bounded_kick(actor.velocity, impulse)


static func bounded_kick(current: Vector3, force: Vector3) -> Vector3:
	# Simultaneous bursts don't accumulate arbitrarily high radial speeds.
	# Preserve any faster pre-existing motion rather than braking the runner.
	var direction := force.normalized()
	return direction * minf(force.length(), maxf(0.0, MAX_PUSH - current.dot(direction)))
