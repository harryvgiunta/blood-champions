extends Node
## A grounded sprint-crouch burst. The owning controller still resolves all collisions.
const SlideSfx = preload("res://scripts/audio/sfx.gd")
const SkillEffects = preload("res://scripts/skills/skill_effects.gd")
const Crouch = preload("res://scripts/crouch.gd")
const CombatReceipts = preload("res://scripts/warband/combat_receipts.gd")
const DURATION := 0.75
const START_SPEED := 10.5
const END_SPEED := 2.2
const MIN_START_SPEED := 6.0
const STEER_ANGLE := PI / 5.0
const STEER_RATE := 1.5
# At maximum grade bias, travel changes by at most 1/8 of the start-to-end
# speed difference times the duration. Even the steepest descent still slows.
const MAX_GRADE_BIAS := 0.75
# The island's creature bodies, never the band's layer (4) or the world (1).
const HOSTILES := 2
const OVERLAP_BATCH := 16
var active := false
var direction := Vector3.FORWARD
var progress := 0.0
var speed := 0.0
## Per-instance tuning: a run's `slide_speed` and `slide_duration` land here, so
## the slide can be faster or longer without the archer's pose outrunning it -
## the rig reads `progress`, so a longer slide plays the same curve slower.
var duration := DURATION
var start_speed := START_SPEED
var end_speed := END_SPEED
var _start_direction := Vector3.FORWARD
var contact_damage := 0.0
var _strike: SkillEffects.Strike
var _collider: CollisionShape3D
var _contact := PhysicsShapeQueryParameters3D.new()
var _wall := PhysicsRayQueryParameters3D.new()
var _spent: Array[RID] = []
var _visited: Array[RID] = []
# Both the floor flag and real velocity still describe the old post after a warp.
var _travel_end := Vector3.INF

func _still_at_travel_end(body: CharacterBody3D) -> bool:
	return body.global_position.distance_squared_to(_travel_end) <= body.safe_margin * body.safe_margin

func setup_contacts(collider: CollisionShape3D) -> void:
	_collider = collider
	_contact.shape = collider.shape # Follow the live capsule as the body ducks.
	_contact.collision_mask = HOSTILES
	_wall.collision_mask = 1
	_wall.hit_from_inside = true

func try_start(body: CharacterBody3D, stance: Crouch, sprinting: bool, rolling: bool) -> bool:
	if active or not sprinting or rolling or not body.is_on_floor() \
		or stance.crouched or stance.crouch_requested:
		return false
	if not _still_at_travel_end(body):
		return false
	# Achieved movement, not requested velocity: sprinting into a wall cannot launch a slide.
	var travel := body.get_real_velocity()
	travel.y = 0.0
	if travel.length_squared() < MIN_START_SPEED * MIN_START_SPEED:
		return false
	direction = travel.normalized()
	_start_direction = direction
	progress = 0.0
	speed = start_speed
	active = true
	_strike = SkillEffects.commit(body) if contact_damage > 0.0 else null
	return true

func step(delta: float, body: CharacterBody3D, stance: Crouch, desired_direction: Vector3, rolling: bool) -> Vector3:
	if not active:
		return Vector3.ZERO
	if not body.is_on_floor() or not _still_at_travel_end(body) or not stance.crouch_requested or rolling:
		reset()
		return Vector3.ZERO
	# Commit only the part of the solver tick the slide owns. Keep it active
	# through that move and its one contact sweep; after_move closes the clock.
	if duration <= 0.0 or delta <= 0.0:
		reset()
		return Vector3.ZERO
	var previous := progress
	var remaining := (1.0 - progress) * duration
	var elapsed := minf(delta, remaining)
	progress = 1.0 if is_equal_approx(elapsed, remaining) else progress + elapsed / duration
	var desired := Vector3(desired_direction.x,0,desired_direction.z)
	if desired.length_squared() > 0.01 and desired.dot(_start_direction) >= -0.01:
		var angle := clampf(_start_direction.signed_angle_to(desired.normalized(),Vector3.UP),-STEER_ANGLE,STEER_ANGLE)
		var target := _start_direction.rotated(Vector3.UP,angle)
		var turn := clampf(direction.signed_angle_to(target,Vector3.UP),-STEER_RATE*elapsed,STEER_RATE*elapsed)
		direction = direction.rotated(Vector3.UP,turn).normalized()
	# The floor normal points downhill in plan. Sign the grade along the last
	# achieved heading, not the steering input (nor the 3D floor tangent, whose
	# dot with the normal would be zero). No accumulated momentum bank to replay.
	var achieved := body.get_real_velocity()
	achieved.y = 0.0
	var grade_bias := clampf(2.0 * body.get_floor_normal().dot(achieved.normalized()), -MAX_GRADE_BIAS, MAX_GRADE_BIAS)
	# Bias the interior of the authored linear curve by p*(1-p), sharing both
	# endpoints with flat. Integrate the quadratic exactly over this interval.
	var middle := 0.5 * (previous + progress)
	var span := progress - previous
	var bend := middle * (1.0 - middle) - span * span / 12.0
	speed = lerpf(start_speed, end_speed, middle - grade_bias * bend) * (elapsed / delta)
	return direction * speed

func after_move(body: CharacterBody3D, actual_velocity: Vector3) -> void:
	if active and (progress >= 1.0 or not body.is_on_floor()
			or (body.is_on_wall() and direction.dot(body.get_wall_normal()) < -0.01)
			or actual_velocity.dot(direction) < maxf(1.0,speed*0.35)):
		reset()
	_travel_end = body.global_position

func reset() -> void:
	_spent.clear()
	_travel_end = Vector3.INF
	active = false
	progress = 0.0
	speed = 0.0
	direction = Vector3.FORWARD
	_start_direction = Vector3.FORWARD

## Only the authority calls this, after collision resolution and the field bounds
## clamp. Follow the solver's legs, not the requested velocity or a chord across
## a corner. A final blocked tick can still have crossed a body *before* the wall.
func sweep_contacts(body: CharacterBody3D, before: Vector3, bounds: float, source: int) -> void:
	if not active or contact_damage <= 0.0 or not body.is_on_floor() \
			or (body.position - before).dot(direction) <= body.safe_margin:
		return
	var parent_basis := body.global_basis * body.basis.inverse()
	var to_parent := parent_basis.inverse()
	var pose := _collider.global_transform.translated(parent_basis * (before - body.position))
	var space := body.get_world_3d().direct_space_state
	var cursor := before
	var last := before
	var collisions := body.get_slide_collision_count()
	for leg in collisions + 1:
		var end := body.position
		if leg < collisions:
			cursor += to_parent * body.get_slide_collision(leg).get_travel()
			end = Vector3(clampf(cursor.x, -bounds, bounds), cursor.y, clampf(cursor.z, -bounds, bounds))
		var motion := parent_basis * (end - last)
		if not Vector2(motion.x, motion.z).is_zero_approx():
			_sweep_leg(space, pose, motion, body, source)
		pose.origin += motion
		last = end

func _sweep_leg(space: PhysicsDirectSpaceState3D, pose: Transform3D, motion: Vector3,
		body: CharacterBody3D, source: int) -> void:
	_visited.assign(_spent)
	_contact.exclude = _visited
	_contact.transform = pose
	_contact.motion = Vector3.ZERO
	# A cast ignores bodies already overlapping the start. Query those first,
	# then repeatedly cast past visited RIDs so two bodies in one step both count.
	var hits := space.intersect_shape(_contact, OVERLAP_BATCH)
	while active:
		for hit: Dictionary in hits:
			if not active:
				return # A damage receiver can synchronously end this body's slide.
			_visited.append(hit.rid)
			_pay_contact(space, hit, body, source)
		_contact.exclude = _visited
		# Drain this overlap (including more than one batch at a busy point)
		# before casting: the cast intentionally ignores initial penetration.
		if hits.size() == OVERLAP_BATCH:
			hits = space.intersect_shape(_contact, OVERLAP_BATCH)
			continue
		_contact.transform = pose
		_contact.motion = motion
		var fraction := space.cast_motion(_contact)[1]
		if fraction >= 1.0:
			break
		_contact.transform = pose.translated(motion * fraction)
		_contact.motion = Vector3.ZERO
		hits = space.intersect_shape(_contact, OVERLAP_BATCH)
		if hits.is_empty(): # A grazing cast without an actual overlap.
			break

func _pay_contact(space: PhysicsDirectSpaceState3D, hit: Dictionary, body: CharacterBody3D, source: int) -> void:
	var target := hit.collider as CollisionObject3D
	if not is_instance_valid(target) or target.is_queued_for_deletion() \
			or target.get("alive") != true or not target.has_method("take_damage") \
			or target.has_meta("ironwood_player") or _spent.has(hit.rid):
		return
	# A wide creature's capsule can stick through a thin wall. Its hit shape's
	# centre must be visible from the slider *at contact*, not at the end of
	# the move. The same check rejects an intervening floor.
	var shape_owner := target.shape_find_owner(hit.shape)
	_wall.from = _contact.transform.origin
	_wall.to = target.to_global(target.shape_owner_get_transform(shape_owner).origin)
	if not _wall.from.is_equal_approx(_wall.to) and not space.intersect_ray(_wall).is_empty():
		return
	_spent.append(hit.rid)
	var hp := float(target.get("health"))
	if target.has_method("note_attacker"):
		target.call("note_attacker", body)
	target.call("take_damage", contact_damage * (_strike.factor(target) if _strike != null else 1.0), source)
	if not is_instance_valid(target) or float(target.get("health")) < hp:
		SlideSfx.play("body", _wall.from)
		CombatReceipts.record_fx("slide", _wall.from, source)
		if _strike != null and is_instance_valid(target): _strike.landed(target, hp - float(target.get("health")))
