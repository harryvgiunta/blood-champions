extends Node3D
## The walkable centreline of an authored raised crossing. The floor under a
## span and its deck share X/Z: taking the bearing alone cannot find a ramp.
## Points run from one ramp toe to the other (or to the far end of a tower).
static var _live: Array = []
var _marks := PackedVector2Array() # (distance along the road, surface height)
var _widths := PackedFloat32Array()
var _two_ends := true


static func install(parent: Node3D, points: PackedVector3Array, widths: PackedFloat32Array,
		two_ends := true) -> void:
	if not points[0].is_finite() or not points[-1].is_finite():
		return
	var road = new()
	var along := points[-1] - points[0]
	road.position = points[0]
	road.rotation.y = atan2(-along.z, along.x)
	for point in points:
		var diff: Vector3 = point - road.position
		road._marks.append(Vector2(Vector2(diff.x, diff.z).length(), diff.y))
	road._widths = widths
	road._two_ends = two_ends
	parent.add_child(road)


func _enter_tree() -> void:
	_live.append(self)


func _exit_tree() -> void:
	_live.erase(self)


static func waypoint(body: CharacterBody3D, goal: Vector3) -> Vector3:
	# Prefer getting off the current deck to getting onto a different one.
	# Privately prepared islands can coexist in another physics world.
	var entrance := Vector3.INF
	for road in _live:
		if road.get_world_3d() != body.get_world_3d():
			continue
		var at: Vector3 = road.to_local(body.global_position)
		var to: Vector3 = road.to_local(goal)
		var here: int = road._section(at)
		var there: int = road._section(to)
		if there < 0:
			var ashore: Vector3 = road._clear_toe(at, to)
			if ashore.is_finite():
				return ashore
		if here >= 0:
			return road._from_deck(at, to, here, there, goal)
		if there >= 0:
			entrance = road._entrance(at, to)
	return entrance if entrance.is_finite() else goal


func _section(foot: Vector3) -> int:
	if foot.x < -0.15 or foot.x > _marks[-1].x + 0.15:
		return -1
	for i in _widths.size():
		var a := _marks[i]
		var b := _marks[i + 1]
		if foot.x < a.x - 0.15 or foot.x > b.x + 0.15 or absf(foot.z) > _widths[i] * 0.5:
			continue
		var height := lerpf(a.y, b.y, clampf((foot.x - a.x) / (b.x - a.x), 0.0, 1.0))
		# Accept a foot on the slab, not a body beneath it or high above it.
		if absf(foot.y - height) <= 0.48:
			return i
	return -1


func _point(index: int) -> Vector3:
	return Vector3(_marks[index].x, _marks[index].y, 0.0)


func _exit(at: Vector3, to: Vector3) -> int:
	if not _two_ends:
		return 0
	# Ground travel to the toe plus travel along the road to the destination.
	return 0 if at.distance_to(_point(0)) + to.x < at.distance_to(_point(-1)) + _marks[-1].x - to.x else _marks.size() - 1


func _entrance(at: Vector3, to: Vector3) -> Vector3:
	return to_global(_point(_exit(at, to)))


## At the bottom, clear the ramp's shoulder before turning back underneath
## the span. Running straight back up the toe changes storeys all over again.
func _clear_toe(at: Vector3, to: Vector3) -> Vector3:
	var far := _two_ends and at.x > _marks[-1].x * 0.5
	var toe := _point(-1 if far else 0)
	var outward := 1.0 if far else -1.0
	var shoulder := _widths[-1 if far else 0] * 0.5 + 0.8
	if absf(at.x - toe.x) > 1.4 or absf(at.y - toe.y) > 0.65 or absf(at.z) >= shoulder \
			or (to.x - toe.x) * outward >= -1.4:
		return Vector3.INF
	var side := to.z if absf(to.z) > 0.1 else at.z
	toe.z = (shoulder + 0.6) * (-1.0 if side < 0.0 else 1.0)
	return to_global(toe)


func _from_deck(at: Vector3, to: Vector3, here: int, there: int, goal: Vector3) -> Vector3:
	if here == there:
		return goal
	var exit := _exit(to, at) if there < 0 else -1
	var dest := _marks[exit].x if there < 0 else to.x
	var step := (1 if exit > 0 else -1) if there < 0 else (1 if dest > at.x else -1)
	var next := here + 1 if step == 1 else here
	var junction := _point(next)
	if next == exit:
		# Walk through the toe onto the floor, including when the quarry is
		# directly underneath the deck we came from.
		junction.x += step * 0.8
	elif absf(junction.x - at.x) < 0.7:
		# Aim just past the seam rather than stopping *on* the section border.
		junction.x += step * 0.8
	return to_global(junction)
