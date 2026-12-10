extends RefCounted
## Local avoidance for the feet. The caller still decides *where* it is allowed
## to go (including last sightings); this only tests headings against terrain.

const Walkway = preload("res://scripts/mob_walkway.gd")
const ArenaNav = preload("res://scripts/roguelite/arena_navigation.gd")

## How far ahead the lane is probed.
const PROBE := 2.1
## The longer lane a stuck body re-probes with.
const WIDE_PROBE := 2.9
## The fan of detour headings, in degrees off the desired one.
const FAN_DEGREES := [30.0, 60.0, 90.0, 120.0, 150.0]
## How long a chosen detour side survives before it is reconsidered.
const HOLD_SECONDS := 1.1
## A body slower than this while it wants to move is not moving.
const STUCK_SPEED := 0.30
## How long that has to last before the detour side flips.
const STUCK_SECONDS := 0.55
## Open paths and good detours need not be surveyed every physics tick. A new
## bearing or a fast body travelling past its surveyed lane invalidates early.
const SAMPLE_SECONDS := 0.10
const SAMPLE_TRAVEL_SQ := 0.70 * 0.70
## When running after a point, metres towards it count, not footsteps. A body
## can cover a lot of ground shuttling between the two sides of a corner.
const PROGRESS_METRES := 0.45
const TRACE_AFTER := 0.9
## A shallow cave pit is up to 1.35 m deep. Scramble only onto a measured
## walkable lip, never across a void or up onto another body.
const MAX_LIP := 1.4

## The side of the last detour: -1 left, +1 right, 0 undecided.
var side := 0.0
## The side a fresh detour starts on; the owner seeds it so a pack splits.
var bias := 1.0
## Optional non-physical boundary (the market's protected lanes).
var lane_allowed: Callable
var gravity := 18.0
## Flying bodies still avoid walls but need no walking surface beneath a lane.
var require_support := true

var _hold := 0.0
var _stuck := 0.0
## On an open lane, use the live bearing between surveys.
var _open := true
var _hop_until := -1
var _heading := Vector3.ZERO
var _last := Vector3.ZERO
var _bearing := Vector3.ZERO
var _last_frame := -1
var _next_frame := 0
var _goal := Vector3.INF
var _quarry := Vector3.INF
var _via := Vector3.INF
var _progress_at := Vector3.ZERO
var _wall_entry := Vector3.INF
var _leg_end := Vector3.INF
var _leg_dir := Vector3.ZERO
var _sweep: KinematicCollision3D
var _query := PhysicsRayQueryParameters3D.new()
var _arena: ArenaNav
var _arena_world: World3D
var _arena_revision := -1
var _arena_lookup_at := Vector3.INF
var _route := PackedVector3Array()
var _route_index := 0
var _route_goal := Vector3.INF
var _route_frame := 0
var _route_map := RID()
var _route_iteration := 0
var _route_transform := Transform3D.IDENTITY


func _init(mask: int = 1) -> void:
	_query.collision_mask = mask


func reset() -> void:
	side = 0.0
	_heading = Vector3.ZERO
	_open = true
	_hop_until = -1
	_hold = 0.0
	_stuck = 0.0
	_last_frame = -1
	_next_frame = 0
	_bearing = Vector3.ZERO
	_goal = Vector3.INF
	_quarry = Vector3.INF
	_via = Vector3.INF
	_wall_entry = Vector3.INF
	_leg_end = Vector3.INF
	_arena = null
	_arena_world = null
	_arena_revision = -1
	_clear_route()


func detouring() -> bool:
	return not _heading.is_zero_approx() or _via.is_finite()


## Keep the two body-height bands for overhangs and three low tracks spanning
## the body's width. The same footprint must fit the detour and the direct path.
func steer(owner: CharacterBody3D, desired: Vector3, probe_height: float, radius: float,
		goal := Vector3.INF) -> Vector3:
	if not owner.is_inside_tree():
		reset()
		return Vector3.ZERO
	var frame := Engine.get_physics_frames()
	var at := owner.global_position
	_find_arena(owner, at)
	if goal.is_finite():
		if is_instance_valid(_arena):
			_via = _arena_waypoint(owner, goal, frame)
			if not _via.is_finite():
				# A prepared/transferred map needs a sync. An unreachable island
				# is not permission to run straight across its missing floor.
				_heading = Vector3.ZERO
				_open = false
				_next_frame = 0
				return Vector3.ZERO
		else:
			if frame < _hop_until and not owner.is_on_floor():
				return _heading
			if frame >= _next_frame or goal.distance_squared_to(_quarry) >= SAMPLE_TRAVEL_SQ \
					or at.distance_squared_to(_last) >= SAMPLE_TRAVEL_SQ:
				_via = Walkway.waypoint(owner, goal)
				if _via == goal:
					_via = Vector3.INF
		_quarry = goal
		if _via.is_finite():
			goal = _via
			desired = goal - at
	else:
		_quarry = Vector3.INF
		_via = Vector3.INF
		if not _route.is_empty():
			_clear_route()
	var planar := Vector3(desired.x, 0.0, desired.z).normalized()
	if planar.is_zero_approx():
		reset()
		return Vector3.ZERO
	var chasing := goal.is_finite()
	var same_goal := chasing == _goal.is_finite() and (not chasing or goal.distance_squared_to(_goal) < PROBE * PROBE)
	if same_goal and frame < _next_frame and planar.dot(_bearing) > 0.96 and at.distance_squared_to(_last) < SAMPLE_TRAVEL_SQ:
		return planar if _open else _heading
	# The devil's decision clock may skip several physics frames, whereas a
	# blood spawn runs at full rate. Measure travel over the actual interval.
	var elapsed := (frame - _last_frame) * owner.get_physics_process_delta_time()
	# A strafe, a new order, a long pause or a warp is not a failed chase. A
	# moving quarry isn't a stalled body either: compare both feet to today's goal.
	var continuous := same_goal and _last_frame >= 0 and elapsed <= 2.1 \
		and at.distance_squared_to(_last) < 16.0 * 16.0
	var tracing := _wall_entry.is_finite()
	if not continuous:
		_progress_at = at
		_wall_entry = Vector3.INF
		_leg_end = Vector3.INF
		tracing = false
		_stuck = 0.0
		_heading = Vector3.ZERO
		side = 0.0
	elif chasing and not tracing:
		if _gap(_progress_at, goal) - _gap(at, goal) >= PROGRESS_METRES:
			_progress_at = at
			_stuck = 0.0
		else:
			_stuck += elapsed
	elif planar.dot(_bearing) > 0.7:
		_stuck = _stuck + elapsed if _gap(at, _last) < STUCK_SPEED * elapsed else 0.0
	else:
		_stuck = 0.0
	var pinned := _stuck >= STUCK_SECONDS
	_hold = maxf(0.0, _hold - elapsed)
	if not tracing and (_hold <= 0.0 or planar.dot(_bearing) < 0.5):
		side = 0.0
		_heading = Vector3.ZERO
	_goal = goal
	_last_frame = frame
	_next_frame = frame + maxi(1, roundi(SAMPLE_SECONDS * Engine.physics_ticks_per_second))
	_bearing = planar
	_last = at
	var lane := minf(PROBE, _gap(at, goal)) if chasing else PROBE
	var space := owner.get_world_3d().direct_space_state
	var floor_up := owner.get_floor_normal() if owner.is_on_floor() else Vector3.UP
	if floor_up.y < 0.5:
		floor_up = Vector3.UP
	var walkable := cos(owner.floor_max_angle)
	_open = false
	if chasing and owner.is_on_floor() and (tracing or _stuck >= TRACE_AFTER):
		if not tracing:
			_wall_entry = _progress_at
			side = side if side != 0.0 else bias
			_leg_dir = planar.rotated(Vector3.UP, side * PI * 0.5)
			_stuck = 0.0
		return _trace(owner, space, at, planar, probe_height, radius, floor_up, walkable)
	if pinned and not chasing:
		side = -side if side != 0.0 else bias
		_heading = Vector3.ZERO
		_stuck = 0.0
		lane = WIDE_PROBE
	# Being held by a packmate or braking at a ledge is not evidence of a
	# terrain obstruction. Only a real static flank can overrule clear rays.
	if not (pinned and _pressed_against_world(owner, planar)) \
			and _clear(space, at, planar, probe_height, radius, lane, floor_up, walkable):
		_heading = Vector3.ZERO
		_open = true
		return planar
	if not _heading.is_zero_approx() and _clear(space, at, _heading, probe_height, radius, lane, floor_up, walkable):
		_hold = HOLD_SECONDS
		return _heading
	if side == 0.0:
		side = bias
	# Try both directions at each angle, then remember the side that actually
	# fit. No array of ray parameters or candidate lanes to build per body.
	for angle: float in FAN_DEGREES:
		var turn := side
		for attempt in 2:
			var candidate := planar.rotated(Vector3.UP, turn * deg_to_rad(angle))
			if _clear(space, at, candidate, probe_height, radius, lane, floor_up, walkable):
				_heading = candidate
				side = turn
				_hold = HOLD_SECONDS
				return candidate
			turn = -turn
	_hold = HOLD_SECONDS
	_heading = Vector3.ZERO if chasing else planar.rotated(Vector3.UP, side * deg_to_rad(150.0))
	return _heading


func _clear_route() -> void:
	_route.clear()
	_route_index = 0
	_route_goal = Vector3.INF
	_route_frame = 0
	_route_map = RID()
	_route_iteration = 0
	_wall_entry = Vector3.INF
	_leg_end = Vector3.INF
	_next_frame = 0


func _find_arena(owner: CharacterBody3D, at: Vector3) -> void:
	var world := owner.get_world_3d()
	if _arena_revision == ArenaNav.revision and _arena_world == world:
		if is_instance_valid(_arena) and _arena.matches(owner):
			return
		if not is_instance_valid(_arena) and at.distance_squared_to(_arena_lookup_at) < 16.0 * 16.0:
			return
	var found := ArenaNav.for_body(owner)
	if found != _arena or _arena_world != world or _arena_revision != ArenaNav.revision:
		_clear_route()
		_via = Vector3.INF
		_heading = Vector3.ZERO
		_goal = Vector3.INF
		_stuck = 0.0
		_hop_until = -1
	_arena = found
	_arena_world = world
	_arena_revision = ArenaNav.revision
	_arena_lookup_at = at


func _arena_waypoint(owner: CharacterBody3D, goal: Vector3, frame: int) -> Vector3:
	if not _arena.synchronized():
		_clear_route()
		return Vector3.INF
	var map := owner.get_world_3d().navigation_map
	var iteration := NavigationServer3D.map_get_iteration_id(map)
	var at := owner.global_position
	var refresh := frame >= _route_frame or map != _route_map or iteration != _route_iteration \
		or _route_transform != _arena.global_transform or goal.distance_squared_to(_route_goal) > 4.0
	if not refresh and _route_index > 0 and _route_index < _route.size():
		var nearest := Geometry3D.get_closest_point_to_segment(at, _route[_route_index - 1], _route[_route_index])
		refresh = at.distance_squared_to(nearest) > 3.0 * 3.0
	if refresh:
		_route = ArenaNav.route(_arena, at, goal)
		_route_index = 1 if _route.size() > 1 else 0
		_route_goal = goal
		_route_map = map
		_route_iteration = iteration
		_route_transform = _arena.global_transform
		_route_frame = frame + maxi(1, roundi(0.5 * Engine.physics_ticks_per_second))
	if _route.is_empty():
		return Vector3.INF
	while _route_index < _route.size() - 1:
		var point := _route[_route_index]
		var arrived := _gap(at, point) < 0.65 and absf(at.y - point.y) < 0.8
		if not arrived and _route_index > 0:
			var leg := point - _route[_route_index - 1]
			leg.y = 0.0
			var past := at - point
			past.y = 0.0
			arrived = past.dot(leg) >= 0.0 and past.length_squared() < 1.0 \
				and absf(at.y - point.y) < 0.8
		if not arrived:
			break
		_route_index += 1
	return _route[_route_index]


## Keep a physical waypoint until the feet have taken the turn. Merely finding
## two metres of clear ray back into the pocket isn't a reason to turn around.
func _trace(owner: CharacterBody3D, space: PhysicsDirectSpaceState3D, at: Vector3, direct: Vector3,
		height: float, radius: float, floor_up: Vector3, walkable: float) -> Vector3:
	var gap := _gap(at, _goal)
	var ahead := minf(gap, PROBE)
	var lane_open := _clear(space, at, direct, height, radius, ahead, floor_up, walkable)
	if lane_open and (_gap(_wall_entry, _goal) - gap >= PROBE \
			or _clear(space, at, direct, height, radius, gap, floor_up, walkable)) \
			and _walkable_leg(owner, space, at, direct, minf(ahead, maxf(0.0, gap - radius - 0.5)), floor_up, walkable):
		_wall_entry = Vector3.INF
		_leg_end = Vector3.INF
		_progress_at = at
		_stuck = 0.0
		_heading = Vector3.ZERO
		_open = true
		return direct
	if not _via.is_finite() and _goal.y - at.y > 0.45 and _scramble(owner, space, at, direct, radius, walkable):
		_heading = direct
		_wall_entry = Vector3.INF
		_leg_end = Vector3.INF
		_progress_at = at
		_stuck = 0.0
		return direct
	if _leg_end.is_finite():
		var remaining := _leg_end - at
		remaining.y = 0.0
		if remaining.dot(_leg_dir) > 0.18 and _stuck < STUCK_SECONDS:
			_heading = remaining.normalized()
			return _heading
	var stride := maxf(1.25, 1.5 * radius)
	_stuck = 0.0
	_leg_end = Vector3.INF
	var candidate := _leg_dir.rotated(Vector3.UP, -side * PI * 0.5)
	var turn := side * PI * 0.25
	var inside_open := false
	var previous := Vector3.ZERO
	var best := Vector3.ZERO
	# Find the transition from wall to open ground, keeping the same hand on
	# the wall even at an inside corner. If we lost the wall altogether, take
	# the checked leg closest to the quarry, not another turn in empty space.
	for i in 8:
		var free := _clear(space, at, candidate, height, radius, stride, floor_up, walkable) \
			and _walkable_leg(owner, space, at, candidate, stride, floor_up, walkable)
		if i == 0:
			inside_open = free
			if inside_open:
				turn = -turn
		elif free != inside_open:
			best = candidate if free else previous
			break
		if free and (best.is_zero_approx() or candidate.dot(direct) > best.dot(direct)):
			best = candidate
		previous = candidate
		candidate = candidate.rotated(Vector3.UP, turn)
	if not best.is_zero_approx():
		_leg_dir = best
		_leg_end = at + best * stride
	_heading = best # No safe step: wait for a new survey, never walk an unchecked leg.
	return best


## A closed hole has no horizontal detour. Check the lip, headroom and the
## full body's passage above it before giving the grounded pursuer one lift.
func _scramble(owner: CharacterBody3D, space: PhysicsDirectSpaceState3D, at: Vector3,
		direct: Vector3, radius: float, walkable: float) -> bool:
	if Engine.get_physics_frames() < _hop_until:
		return false
	var step := direct * (radius + 1.1)
	if lane_allowed.is_valid() and not lane_allowed.call(at, step):
		return false
	_query.from = at + step + Vector3.UP * (MAX_LIP + 0.05)
	_query.to = at + step + Vector3.UP * 0.35
	var lip := space.intersect_ray(_query)
	if lip.is_empty() or lip.normal.y < walkable or not lip.collider is StaticBody3D:
		return false
	var rise: float = lip.position.y - at.y
	if rise > MAX_LIP:
		return false
	var apex := rise + 0.30
	var top := owner.global_transform.translated(Vector3.UP * apex)
	if owner.test_move(owner.global_transform, Vector3.UP * apex) or owner.test_move(top, step):
		return false
	owner.velocity.y = sqrt(2.0 * gravity * apex)
	_hop_until = Engine.get_physics_frames() + Engine.physics_ticks_per_second
	return true


## Recovery only. Test the real capsule/cylinder against the body's own mask
## (including moving blockers), and require actual support at the next foot.
func _walkable_leg(owner: CharacterBody3D, space: PhysicsDirectSpaceState3D, at: Vector3,
		direction: Vector3, distance: float, floor_up: Vector3, walkable: float) -> bool:
	if distance < 0.001:
		return true
	var step := direction * distance
	step.y = -step.dot(floor_up) / floor_up.y
	var lifted := owner.global_transform
	lifted.origin.y += 0.06
	if _sweep == null:
		_sweep = KinematicCollision3D.new()
	if owner.test_move(lifted, step, _sweep):
		if _sweep.get_normal().y < walkable or _sweep.get_collider() is CharacterBody3D:
			return false
	_query.from = at + step + Vector3.UP * maxf(0.5, distance * tan(owner.floor_max_angle))
	_query.to = at + step - Vector3.UP * 0.55
	var support := space.intersect_ray(_query)
	return not support.is_empty() and support.normal.y >= walkable


static func _gap(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _pressed_against_world(owner: CharacterBody3D, direction: Vector3) -> bool:
	for i in owner.get_slide_collision_count():
		var slide := owner.get_slide_collision(i)
		for j in slide.get_collision_count():
			var normal := slide.get_normal(j)
			if absf(normal.y) < 0.5 and normal.dot(direction) < -0.1 \
					and slide.get_collider(j) is StaticBody3D:
				return true
	return false


func _clear(space: PhysicsDirectSpaceState3D, at: Vector3, direction: Vector3, height: float,
		radius: float, lane: float, floor_up: Vector3, walkable: float) -> bool:
	# Track the supporting plane on the way up AND across a cave slope. A ray
	# that meets walkable floor further ahead hasn't found a wall.
	var step := direction * lane
	if lane_allowed.is_valid() and not lane_allowed.call(at, step):
		return false
	step.y = -step.dot(floor_up) / floor_up.y
	var chest := at + Vector3.UP * height
	if not _ray_clear(space, chest, step, walkable) \
			or not _ray_clear(space, chest + Vector3.UP * minf(0.55, height * 0.7), step, walkable):
		return false
	var low := at + Vector3.UP * clampf(radius * 0.5, 0.09, 0.24)
	var shoulder := direction.cross(Vector3.UP) * (radius + 0.035)
	shoulder.y = -shoulder.dot(floor_up) / floor_up.y
	if not _ray_clear(space, low, step, walkable) \
			or not _ray_clear(space, low + shoulder, step, walkable) \
			or not _ray_clear(space, low - shoulder, step, walkable):
		return false
	if require_support and is_instance_valid(_arena):
		# Navigation handles the long route, but a local avoidance fan must
		# never trade a blocked corner for an unsupported step off a bridge.
		var reach := maxf(0.65, lane * tan(acos(walkable)) + 0.15)
		for fraction in 2:
			var foot := at + step * (0.5 if fraction == 0 else 1.0)
			if not _supported(space, foot, walkable, reach) \
					or not _supported(space, foot + shoulder, walkable, reach) \
					or not _supported(space, foot - shoulder, walkable, reach):
				return false
	return true


func _supported(space: PhysicsDirectSpaceState3D, foot: Vector3, walkable: float, reach: float) -> bool:
	_query.from = foot + Vector3.UP * reach
	_query.to = foot - Vector3.UP * reach
	var hit := space.intersect_ray(_query)
	return not hit.is_empty() and hit.normal.y >= walkable and hit.collider is StaticBody3D


func _ray_clear(space: PhysicsDirectSpaceState3D, from: Vector3, step: Vector3, walkable: float) -> bool:
	_query.from = from
	_query.to = from + step
	var hit := space.intersect_ray(_query)
	return hit.is_empty() or hit.normal.y >= walkable
