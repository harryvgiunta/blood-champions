extends RefCounted
## One finite hatch, independent of the faction roster and all of its dice.
## Posts are sampled once, on the first spawn beat (after the island's collision
## shapes have entered physics). Feet are checked again when each pack arrives.

const KIND := "blood_spawn"
const PACK := 3
const BEAT := 0.85
const MARGIN := 1.8
const BASE_RADIUS := 0.47
const BASE_HEIGHT := 0.76
const MAW_SIZE := 3.2
const MINI_SIZE := 0.55
const LITTER_COUNT := 10

# Placement uses the actual child volume, not a centre ray through a wall.
# The socket is measured between the open incisor vertices by the VAT bake.
class Litter:
	var jaw_center: Vector3
	const WIDTH := 5
	const LANES := WIDTH * 3
	var query := PhysicsShapeQueryParameters3D.new()
	var half_height: float

	func _init(open_center: Vector3) -> void:
		jaw_center = open_center * MAW_SIZE
		var shell := CylinderShape3D.new()
		shell.radius = BASE_RADIUS * MINI_SIZE + 0.035
		shell.height = BASE_HEIGHT * MINI_SIZE
		half_height = shell.height * 0.5
		query.shape = shell

	func socket(pose: Transform3D) -> Vector3:
		# The mother's teeth ride her supporting plane. The live child's
		# cylinder stays upright even when that mouth tips downhill.
		return pose * jaw_center - Vector3.UP * half_height

	func _clear(space: PhysicsDirectSpaceState3D, foot: Vector3, mask: int) -> bool:
		query.transform.origin = foot + Vector3.UP * half_height
		query.collision_mask = mask
		query.motion = Vector3.ZERO
		return space.intersect_shape(query, 1).is_empty()

	func _sweep(space: PhysicsDirectSpaceState3D, start: Vector3, end: Vector3) -> bool:
		query.transform.origin = start + Vector3.UP * half_height
		query.collision_mask = 1
		query.motion = end - start
		return space.cast_motion(query)[0] >= 1.0

	func lip(space: PhysicsDirectSpaceState3D, pose: Transform3D, jaw: Vector3) -> Vector3:
		# Check inside -> socket as well. A thin wall just behind the lip
		# must not permit delivering the litter on the other side.
		var inside := Vector3(pose.origin.x, jaw.y, pose.origin.z)
		if not _clear(space, inside, 1) or not _clear(space, jaw, 1 | 2 | 4) or not _sweep(space, inside, jaw):
			return Vector3.INF
		var feet := _floor_foot(space, jaw - pose.basis.z * 0.78, pose.origin.y)
		return feet if feet.is_finite() and _clear(space, feet, 1) and _sweep(space, jaw, feet) else Vector3.INF

	func _floor_foot(space: PhysicsDirectSpaceState3D, point: Vector3, level_y: float) -> Vector3:
		var ray := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 0.4,
			point - Vector3.UP * 2.5, 1)
		var hit := space.intersect_ray(ray)
		if hit.is_empty() or hit.normal.y < 0.72 or absf(hit.position.y - level_y) > 0.90:
			return Vector3.INF
		# Flatten the last few cm with gravity, not an uphill poke through
		# the ground. The cylinder's downhill edge also needs clearance.
		var slope: float = Vector3(hit.normal.x, 0.0, hit.normal.z).length() / hit.normal.y
		return hit.position + Vector3.UP * (0.035 + slope * (query.shape as CylinderShape3D).radius)

	func landing(space: PhysicsDirectSpaceState3D, pose: Transform3D, lip_foot: Vector3, lane: int) -> Vector3:
		# Three ranks of separated feet fanning out from the bevel of the lip.
		var side := float(lane % WIDTH - 2) * 0.84
		var depth := 1.38 + 0.77 * floorf(float(lane) / WIDTH)
		var point := socket(pose) + pose.basis * Vector3(side, 0.0, -depth)
		var feet := _floor_foot(space, point, pose.origin.y)
		if not feet.is_finite() or not _clear(space, feet, 1 | 2 | 4) or not _sweep(space, lip_foot, feet):
			return Vector3.INF
		return feet

	func has_room(space: PhysicsDirectSpaceState3D, pose: Transform3D) -> bool:
		var jaw := socket(pose)
		var lip_foot := lip(space, pose, jaw)
		if not lip_foot.is_finite():
			return false
		var clear := 0
		for lane in LANES:
			if landing(space, pose, lip_foot, lane).is_finite():
				clear += 1
				if clear == LITTER_COUNT:
					return true
			elif LANES - lane - 1 + clear < LITTER_COUNT:
				break
		return false

var posts: Array[Vector3] = []
var total := 0
var issued := 0
var cap := 0
var clock := 0.4
var safe_center := Vector3.ZERO
var safe_radius := 0.0
var safe_posts := PackedVector3Array()
var _post_count := 0
var _seed := 0
var _opening: Array[Vector3] = []
var _rng := RandomNumberGenerator.new()
var _clearance := PhysicsShapeQueryParameters3D.new()
var _adult_clearance := PhysicsShapeQueryParameters3D.new()
var _maw_pending := false


func _init(floor_seed: int, level: int, boss: bool, shop: bool,
		party: Array[Vector3], fixtures: Array[Vector3]) -> void:
	_seed = floor_seed
	_rng.seed = floor_seed
	_opening = party
	_maw_pending = not shop and level >= 3 and (boss or level % 3 == 0)
	_post_count = _rng.randi_range(4, 6)
	var depth := int((level - 1) / 5)
	total = _post_count * PACK if shop else (18 if boss else mini(54, 24 + depth * 6))
	cap = 6 if shop or boss else mini(20, 12 + depth * 2)
	if shop and not fixtures.is_empty():
		# Connect the real counters, gate mouths and entry line with a short
		# walkable pocket. A single enclosing circle steals both ends of a
		# narrow hall when the cave has settled one gate around an obstacle.
		safe_center = fixtures[0]
		safe_radius = 4.6
		for point in fixtures:
			var steps := ceili(_xz(point - safe_center).length() / safe_radius)
			for i in range(1, steps + 1):
				var p := safe_center.lerp(point, float(i) / steps)
				if not safe_posts.has(p):
					safe_posts.append(p)
	var body := CapsuleShape3D.new()
	body.radius = 0.60
	body.height = 1.3
	_clearance.shape = body
	if _maw_pending:
		var giant := CylinderShape3D.new()
		giant.radius = BASE_RADIUS * MAW_SIZE + 0.10
		giant.height = BASE_HEIGHT * MAW_SIZE
		_adult_clearance.shape = giant
		_adult_clearance.collision_mask = 1 | 2 | 4


func pending() -> int:
	return total - issued


## Resolve a point against *this island's* floor, not just the plane at LIFT:
## old ground can still await deletion on the first frame of a scene change.
func _feet(stage, local: Vector2, party: Array[Vector3], static_only := false, giant := false) -> Vector3:
	if not stage.crowd_ground(local, MARGIN):
		return Vector3.INF
	var at: Vector3 = stage.floor_point(local)
	if not stage.contains(at):
		return Vector3.INF
	if sheltered(at, 3.6):
		return Vector3.INF
	var gap := clampf(float(stage.play_radius()) * 0.45, 4.0, 9.0)
	for point in party:
		if _xz(at - point).length_squared() < gap * gap:
			return Vector3.INF
	var space: PhysicsDirectSpaceState3D = stage.get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.3,
		at - Vector3.UP * 1.4, 1)
	var floor_hit := space.intersect_ray(ray)
	if floor_hit.is_empty() or not stage.is_ancestor_of(floor_hit.collider) \
			or floor_hit.normal.y < 0.72 or absf(floor_hit.position.y - at.y) > 0.55:
		return Vector3.INF
	at = floor_hit.position + Vector3.UP * 0.10
	if giant:
		var shell := _adult_clearance.shape as CylinderShape3D
		var tilt: float = Vector3(floor_hit.normal.x, 0.0, floor_hit.normal.z).length() / floor_hit.normal.y
		at.y += shell.radius * tilt
		_adult_clearance.transform.origin = at + Vector3.UP * shell.height * 0.5
		if not space.intersect_shape(_adult_clearance, 1).is_empty():
			return Vector3.INF
		return at
	_clearance.transform.origin = at + Vector3.UP * 0.69
	# Nest selection is deterministic against the stage. The actual hatch also
	# tests moving colliders, including faction bodies that walked onto a nest.
	_clearance.collision_mask = 1 if static_only else (1 | 2 | 4)
	if not space.intersect_shape(_clearance, 1).is_empty():
		return Vector3.INF
	return at


func sheltered(at: Vector3, pad: float = 0.0) -> bool:
	if safe_radius <= 0.0:
		return false
	var radius_sq := (safe_radius + pad) * (safe_radius + pad)
	if _xz(at - safe_center).length_squared() <= radius_sq:
		return true
	for center in safe_posts:
		if _xz(at - center).length_squared() <= radius_sq:
			return true
	return false


static func _xz(at: Vector3) -> Vector2:
	return Vector2(at.x, at.z)


func _choose_posts(stage) -> void:
	var box: Rect2 = stage.crowd_box(MARGIN)
	var forward := Vector3.FORWARD.rotated(Vector3.UP, stage.entry_yaw())
	var near_party: Vector3 = stage.middle() if _opening.is_empty() else _opening[0]
	var approach := _xz(near_party + forward * 15.0 - stage.global_position)
	# Candidate generation is cheap; cast only for the best-ranked candidates.
	# Nearest the party's sightline first, then cover the unused room (maximin).
	var candidates: Array[Vector2] = []
	# Stratification keeps a small, playable corner of an irregular room from
	# being missed just because several rolls chose the same patch of rock.
	const GRID := 16
	for z in GRID:
		for x in GRID:
			var cell := Vector2(x + _rng.randf(), z + _rng.randf()) / GRID
			var local := box.position + cell * box.size
			if stage.crowd_ground(local, MARGIN):
				candidates.append(local)
	var gap := clampf(float(stage.play_radius()) * 0.35, 3.5, 10.0)
	while posts.size() < _post_count and not candidates.is_empty():
		var best := -1
		var best_score := -INF
		for index in candidates.size():
			var p := candidates[index]
			var score := -p.distance_squared_to(approach)
			if not posts.is_empty():
				score = INF
				for post in posts:
					score = minf(score, p.distance_squared_to(_xz(post - stage.global_position)))
				if score < gap * gap:
					continue
			if score > best_score:
				best_score = score
				best = index
		if best < 0:
			if posts.size() < 4 and gap > 2.6:
				gap = 2.6
				continue
			break
		var at := _feet(stage, candidates[best], _opening, true)
		candidates.remove_at(best)
		if at.is_finite():
			posts.append(at)


## Each beat spends at most a pack; no catch-up burst after a long frame.
## A now-occupied nest tries another before giving up its arrival. An impossible
## arrival never holds a cleared floor hostage, nor does it spawn inside a body.
func beat_due(delta: float) -> bool:
	if issued == total:
		return false
	clock -= delta
	if clock > 0.0:
		return false
	clock = BEAT
	return true


func hatch(stage, vacancies: int, party: Array[Vector3], spawn: Callable) -> void:
	if vacancies <= 0:
		return
	if posts.is_empty():
		_choose_posts(stage)
		if posts.is_empty():
			push_warning("Blood brood: no clear ground on %s" % stage.biome_id)
			issued = total
			return
	var landed: Array[Vector3] = []
	for _member in mini(PACK, mini(vacancies, pending())):
		var index := issued
		issued += 1
		var at := Vector3.INF
		# Even a six-live perimeter leaves a sentry at every nest. Combat
		# opens with pairs; subsequent arrivals are packed three to a nest.
		var opening_pack := 1 if cap == 6 else 2
		var cluster := opening_pack if index < posts.size() * opening_pack else PACK
		for other in posts.size():
			var nest := posts[(int(index / cluster) + other) % posts.size()]
			for attempt in 9:
				var offset := Vector2.ZERO if attempt == 0 else \
					Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(1.4, 3.8)
				var feet := _feet(stage, _xz(nest - stage.global_position) + offset, party, false, _maw_pending)
				if not feet.is_finite():
					continue
				var occupied := false
				for p in landed:
					if feet.distance_squared_to(p) < 1.8 * 1.8:
						occupied = true
						break
				if not occupied:
					at = feet
					break
			if at.is_finite():
				break
		if not at.is_finite():
			continue
		landed.append(at)
		var spec := {"kind": KIND, "seed": (_seed ^ (index * 104729)) & 0x7fffffff,
			"form": posmod(index + _seed, 4), "volatile": posmod(index + _seed, 5) == 0,
			"fast": posmod(index + int(_seed / 8), 7) < 4}
		if _maw_pending:
			_maw_pending = false
			# Her ten children spend nest slots, not an extra floor's worth of
			# rewards. Killing her in the load cancels those unissued bodies.
			issued = mini(total, issued + LITTER_COUNT)
			spec.merge({"species": "maw_matriarch", "matriarch": true, "elite": true,
				"form": 0, "volatile": false, "fast": true}, true)
			spawn.call(spec, at)
			break # Keep the rest of this pack off her feet on the landing tick.
		if safe_radius > 0.0:
			spec["safe_center"] = safe_center
			spec["safe_radius"] = safe_radius
			spec["safe_posts"] = safe_posts
		spawn.call(spec, at)
