extends RefCounted
## Host-side backward reconciliation: one second of real hitbox geometry.
##
## The host records every damageable body's upright hurtbox once per tick.
## When a client reports the tick it was drawing, the host tests the swing, the
## skill or the shaft against those historical hurtboxes instead of against the
## bodies that have moved on since — the strike still lands where the shooter
## saw the target, and a blow aimed at where a body is *now* but was not *then*
## is refused.
##
## Geometry is tested arithmetically rather than by moving the physics bodies:
## Godot rebuilds a body's broadphase entry during the physics step, so a body
## teleported inside a running frame is invisible to a query until the next one.
## Testing the recorded dimensions has no such lag, is identical on every machine
## and cannot disturb the simulation it is measuring.

## History depth in ticks. The clamp is one second at 60 Hz.
const MAX_HISTORY_TICKS := 60
## Ceiling on frames kept, so a stalled clock cannot grow the buffer.
const MAX_FRAMES := 96
## Slack added to a capsule test when refusing a contact the shooter never saw.
const REJECT_MARGIN := 0.35

var frames: Array = []
var tests := 0
var accepts := 0
var rejects := 0

var _shapes: Dictionary = {}


## Appends `bodies` at `tick` and drops everything older than `history_ticks`.
func record(tick: int, bodies: Array, history_ticks: int = MAX_HISTORY_TICKS) -> void:
	if not frames.is_empty() and int(frames[-1].tick) == tick:
		return
	var nodes: Array = []
	var positions := PackedVector3Array()
	var radii := PackedFloat32Array()
	var axes := PackedFloat32Array()
	var offsets := PackedVector3Array()
	var flat := PackedByteArray()
	var rids: Array[RID] = []
	for body in bodies:
		if not is_instance_valid(body) or not body is CollisionObject3D:
			continue
		if body.get("alive") == false:
			continue
		# A parked body is past the fog wall and never replicated, so no client
		# can have seen it: recording its capsule would spend the host's tick on
		# a body outside every view.
		if body.get("dormant") == true:
			continue
		var capsule := capsule_of(body)
		if capsule.is_empty():
			continue
		nodes.append(body)
		rids.append(body.get_rid())
		positions.append(body.global_position)
		radii.append(capsule.radius)
		axes.append(capsule.axis)
		offsets.append(capsule.offset)
		flat.append(int(capsule.flat))
	frames.append({"tick": tick, "nodes": nodes, "rids": rids, "pos": positions,
		"radius": radii, "axis": axes, "offset": offsets, "flat": flat})
	var oldest := tick - maxi(history_ticks, 1)
	while frames.size() > 1 and int(frames[0].tick) < oldest:
		frames.pop_front()
	while frames.size() > MAX_FRAMES:
		frames.pop_front()


## The damage volume of one body, read from its own collision shape. The shape
## values are read live every tick so a crouching body records its real height.
func capsule_of(body: CollisionObject3D) -> Dictionary:
	var id := body.get_instance_id()
	var shape_node = _shapes.get(id)
	if not is_instance_valid(shape_node):
		shape_node = null
		for child in body.get_children():
			if child is CollisionShape3D and (child.shape is CapsuleShape3D or child.shape is SphereShape3D
					or child.shape is CylinderShape3D or child.shape is BoxShape3D):
				shape_node = child
				break
		if shape_node == null:
			_shapes.erase(id)
			return {}
		_shapes[id] = shape_node
	if shape_node.disabled:
		return {}
	var shape: Shape3D = shape_node.shape
	# Gameplay hurtboxes are upright. Sizes are baked into the resource or
	# inherited as a uniform scale; yaw still rotates an off-centre shape.
	var world: Transform3D = shape_node.global_transform
	var offset: Vector3 = world.origin - body.global_position
	var size := world.basis.x.length()
	if shape is CapsuleShape3D:
		var capsule: CapsuleShape3D = shape
		return {"radius": capsule.radius * size, "axis": (capsule.height * 0.5 - capsule.radius) * size,
			"offset": offset, "flat": false}
	if shape is CylinderShape3D:
		var cylinder: CylinderShape3D = shape
		return {"radius": cylinder.radius * size, "axis": cylinder.height * 0.5 * size,
			"offset": offset, "flat": true}
	if shape is BoxShape3D:
		var box: BoxShape3D = shape
		return {"radius": maxf(box.size.x, box.size.z) * 0.5 * size, "axis": box.size.y * 0.5 * size,
			"offset": offset, "flat": false}
	if shape is SphereShape3D:
		var sphere: SphereShape3D = shape
		return {"radius": sphere.radius * size, "axis": 0.0, "offset": offset, "flat": false}
	return {}


func latest_tick() -> int:
	return int(frames[-1].tick) if not frames.is_empty() else -1


func oldest_tick() -> int:
	return int(frames[0].tick) if not frames.is_empty() else -1


## The recorded frame the host resolves against for `tick`: the newest one at or
## before it, or the oldest one when the request predates the history.
func frame_for(tick: int) -> Dictionary:
	if frames.is_empty():
		return {}
	var chosen: Dictionary = frames[0]
	for frame in frames:
		if int(frame.tick) <= tick:
			chosen = frame
		else:
			break
	return chosen


func _index_of(frame: Dictionary, instance_id: int) -> int:
	var nodes: Array = frame.nodes
	for index in nodes.size():
		var body = nodes[index]
		if is_instance_valid(body) and body.get_instance_id() == instance_id:
			return index
	return -1


## Where a body stood at `tick`, or `INF` when it was not recorded.
func position_at(instance_id: int, tick: int) -> Vector3:
	var frame := frame_for(tick)
	if frame.is_empty():
		return Vector3.INF
	var index := _index_of(frame,instance_id)
	return frame.pos[index] if index >= 0 else Vector3.INF


## Every body alive in that frame, for a swing that has to find its own victims.
func candidates(tick: int) -> Array:
	var frame := frame_for(tick)
	return (frame.nodes as Array).duplicate() if not frame.is_empty() else []


## Swept blade against a historical hurtbox.
func segment_hits(instance_id: int, tick: int, from: Vector3, to: Vector3, thickness: float) -> bool:
	var frame := frame_for(tick)
	if frame.is_empty():
		return false
	var row := _index_of(frame,instance_id)
	return row >= 0 and segment_hits_row(frame,row,from,to,thickness)


## Sweeps already have the row from iterating frame.nodes. Use its matching
## recorded geometry directly; neither the tick nor the body needs a search.
func segment_hits_row(frame: Dictionary, row: int, from: Vector3, to: Vector3, thickness: float) -> bool:
	tests += 1
	var hit := _touches_segment(frame, row, from, to, maxf(thickness, 0.0))
	if hit:
		accepts += 1
	return hit


func _touches_segment(frame: Dictionary, row: int, from: Vector3, to: Vector3, thickness: float) -> bool:
	var centre: Vector3 = frame.pos[row] + frame.offset[row]
	var half := float(frame.axis[row])
	var radius := float(frame.radius[row])
	if frame.flat[row]:
		return _cylinder_segment(from - centre, to - centre, radius, half, thickness)
	var reach := radius + thickness
	if from == to:
		return _axis_gap(from - centre, half).length_squared() <= reach * reach
	if half == 0.0:
		var point := Geometry3D.get_closest_point_to_segment(centre, from, to)
		return point.distance_squared_to(centre) <= reach * reach
	var axis := Vector3.UP * half
	var points := Geometry3D.get_closest_points_between_segments(from, to, centre - axis, centre + axis)
	return points[0].distance_squared_to(points[1]) <= reach * reach


## Vector from the closest point of the upright axis to a local point.
func _axis_gap(point: Vector3, half: float) -> Vector3:
	point.y -= clampf(point.y, -half, half)
	return point


## Vector from the closest point on the solid cylinder to a local point.
func _cylinder_gap(point: Vector3, radius: float, half: float) -> Vector3:
	var flank := Vector2(point.x, point.z)
	var gap := flank - flank.limit_length(radius)
	return Vector3(gap.x, point.y - clampf(point.y, -half, half), gap.y)


func _cylinder_segment(start: Vector3, end: Vector3, radius: float, half: float, thickness: float) -> bool:
	var extent := half + thickness
	if minf(start.y, end.y) > extent or maxf(start.y, end.y) < -extent:
		return false
	var travel := end - start
	var lo := 0.0
	var hi := 1.0
	if travel.y != 0.0:
		var a := (-extent - start.y) / travel.y
		var b := (extent - start.y) / travel.y
		lo = maxf(lo, minf(a, b))
		hi = minf(hi, maxf(a, b))
	# Closest side approach within the face heights (plus the sweep radius).
	var lateral := Vector2(travel.x, travel.z)
	var t := lo
	if lateral.length_squared() > 0.0:
		t = clampf(-Vector2(start.x, start.z).dot(lateral) / lateral.length_squared(), lo, hi)
	elif travel.y != 0.0:
		t = clampf(-start.y / travel.y, lo, hi)
	var gap := _cylinder_gap(start + travel * t, radius, half)
	var limit := thickness * thickness
	if gap.length_squared() <= limit:
		return true
	if thickness == 0.0 or travel.y == 0.0 or Vector2(gap.x, gap.z).length_squared() > limit:
		return false
	# Only a thick sweep skimming the rim remains. Squared distance to the
	# solid is convex; gap.dot(travel) gives the sign of its derivative.
	for step in 24:
		if gap.dot(travel) > 0.0:
			hi = t
		else:
			lo = t
		t = (lo + hi) * 0.5
		gap = _cylinder_gap(start + travel * t, radius, half)
		if gap.length_squared() <= limit:
			return true
	return false


## Radial skill or blast against a historical hurtbox.
func sphere_hits(instance_id: int, tick: int, centre: Vector3, radius: float) -> bool:
	var frame := frame_for(tick)
	if frame.is_empty():
		return false
	var row := _index_of(frame,instance_id)
	return row >= 0 and sphere_hits_row(frame,row,centre,radius)


func sphere_hits_row(frame: Dictionary, row: int, centre: Vector3, radius: float) -> bool:
	tests += 1
	var origin: Vector3 = frame.pos[row] + frame.offset[row]
	var local := centre - origin
	var half := float(frame.axis[row])
	var body_radius := float(frame.radius[row])
	var hit: bool
	if frame.flat[row]:
		hit = _cylinder_gap(local, body_radius, half).length_squared() <= radius * radius
	else:
		var reach := body_radius + radius
		hit = _axis_gap(local, half).length_squared() <= reach * reach
	if hit:
		accepts += 1
	return hit


## True when the shooter's own view of `instance_id` cannot explain a contact.
## Used only to refuse contacts the client never had; a body with no recorded
## history is always allowed.
func refuses(instance_id: int, tick: int, from: Vector3, to: Vector3, thickness: float) -> bool:
	var frame := frame_for(tick)
	if frame.is_empty():
		return false
	var row := _index_of(frame, instance_id)
	if row < 0:
		return false
	if not _touches_segment(frame, row, from, to, thickness + REJECT_MARGIN):
		rejects += 1
		return true
	return false


func clear() -> void:
	frames.clear()
	_shapes.clear()
