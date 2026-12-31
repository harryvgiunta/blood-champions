extends RefCounted
## One authoritative cast. Only the travelling legs are replicated as FX;
## neither a predicted endpoint nor the set of enemies at launch awards a hit.

const Grapple = preload("res://scripts/skills/grapple.gd")
const SCENERY := 1
const BODIES := 2
const CONTACT_EPSILON := 0.001
const MAX_PIERCES := 64
const MAX_REFUNDS := 10

class Bolt:
	var at: Vector3
	var heading: Vector3
	var basis: Basis
	var left: float
	var returning := false
	var bounced := false

var _flying: Array[Bolt] = []
var _released := 0
var _bursts := 1
var _interval := 0.0
var _barrage_rng := RandomNumberGenerator.new()
var _offset: Vector3
var _radius: float
var _scenery_radius := 0.14
var _ground_sweep := false
var _speed: float
var _reach: float
var _damage: float
var _piercing := false
var _refunds := {}
var _hook: Grapple
var _chain_at := 0.0
# Only single-projectile skills (axe, javelin, shield) retain exclusions.
var _spent: Array[RID] = []
var _skipped: Array[RID] = []
var _sweep := PhysicsShapeQueryParameters3D.new()
var _capsule := CapsuleShape3D.new()
var _body_sweep := PhysicsShapeQueryParameters3D.new()
var _body_box := BoxShape3D.new()
var _preview := PhysicsShapeQueryParameters3D.new()
var _space: PhysicsDirectSpaceState3D


func begin(c) -> void:
	var rank: int = c.bonus
	_offset = c.origin - c.actor.global_position
	match c.id:
		"big_arrow":
			_radius = 0.38
			_speed = 17.0
			_reach = 90.0
			_damage = c.weapon_damage * (2.5 + 0.2 * rank)
		"grapple_hook":
			_hook = c.actor.skill_effects.grapple
			_hook.claim(c)
			_radius = 0.18
			_speed = 46.0
			_reach = 36.0
			_damage = c.weapon_damage * (3.0 + 0.25 * rank)
		"fan_of_knives":
			_radius = 0.45
			_ground_sweep = true
			_scenery_radius = 0.14
			_speed = 1.15 * c.actor.rig.throw_speed()
			_reach = 18.0
			_damage = 6.0
			_interval = 0.16
			# Double/Triple add individual fans, not recursive storms.
			if c.copy_index == 0:
				_bursts = 3 if c.level >= 11 else (2 if c.level >= 6 else 1)
		"impale":
			_radius = 0.14 + 0.01 * rank
			_speed = 96.0
			_reach = 30.0 + 2.0 * rank
			_damage = c.weapon_damage * (1.8 + 0.18 * rank)
			_piercing = true
		"whirling_axe":
			_radius = 0.55 + 0.04 * rank
			_speed = 26.0
			_reach = 13.0 + 0.6 * rank
			_damage = c.weapon_damage * (0.95 + 0.09 * rank)
			_piercing = true
		"shield_ricochet":
			_radius = 0.36
			_speed = 38.0
			_reach = 20.0
			_damage = c.weapon_damage * (0.9 + 0.05 * rank)
		"barrage":
			# Bow machine-gun stream: 12 arrows at Lv 1, +2 arrows per level (+ split_shots),
			# starting at 40% weapon damage (-60% penalty) and reducing the penalty by 5% per level.
			var extra_split := 0
			if is_instance_valid(c.run) and c.run.engine != null:
				extra_split = maxi(0, int(round(float(c.run.engine.stat("split_shots")))))
			var total_arrows := 12 + 2 * rank + extra_split
			var dmg_scale := (0.40 + 0.05 * float(rank)) if rank <= 12 else (1.0 + 0.03 * float(rank - 12))
			_radius = 0.13
			_speed = 92.0
			_reach = 46.0
			_damage = c.weapon_damage * dmg_scale
			_bursts = total_arrows
			_interval = clampf(0.054 - 0.0014 * float(rank), 0.036, 0.054)
			_barrage_rng.seed = int(c.get_instance_id()) ^ (rank * 7919) ^ (c.copy_index * 3571) ^ 0x42415252
		"bone_shrapnel":
			_radius = 0.09
			_speed = 46.0
			_reach = 11.0 + 0.5 * rank
			_damage = c.weapon_damage * (0.28 + 0.012 * rank)
	_capsule.radius = _scenery_radius if _ground_sweep else _radius
	_sweep.shape = _capsule
	_sweep.collision_mask = SCENERY if _ground_sweep else (SCENERY | BODIES)
	if _ground_sweep:
		_body_sweep.shape = _body_box
		_body_sweep.collision_mask = BODIES
	var sphere := SphereShape3D.new()
	sphere.radius = _scenery_radius if _ground_sweep else _radius
	_preview.shape = sphere
	_preview.collision_mask = SCENERY if _piercing else SCENERY | BODIES


func step(c, dt: float) -> bool:
	if _hook != null:
		if not _hook.owns(c): return true
		if _hook.attached:
			_chain(c, _hook.anchor)
			return false
	_space = c.get_world_3d().direct_space_state
	for i in range(_flying.size() - 1, -1, -1):
		if not _advance(c, _flying[i], _speed * dt):
			_flying.remove_at(i)
	# Give late releases just their fraction of the tick, even on a hitch.
	while _released < _bursts and c.elapsed >= _released * _interval:
		_release(c, _released, _speed * (c.elapsed - _released * _interval))
		_released += 1
	if _hook != null and _flying.is_empty() and _hook.owns(c):
		if _hook.attached:
			_chain(c, _hook.anchor)
			return false
		_hook.clear() # Range exhausted without a latch.
	return _flying.is_empty() and _released == _bursts


func _chain(c, tip: Vector3) -> void:
	if c.elapsed < _chain_at: return
	_chain_at = c.elapsed + 0.08
	c.fx("chain", c.actor.global_position + _offset, tip, 0.045, 0.10)


func _release(c, index: int, travel: float) -> void:
	var at: Vector3 = c.origin if (index == 0 or c.pinned_origin) else c.actor.global_position + _offset
	match c.id:
		"fan_of_knives":
			if not c.triggered:
				c.fx("ring", at - Vector3.UP * 0.35, c.forward, 5.8, 0.45)
			var count: int = 10 + 2 * c.bonus
			var gap := TAU / count
			# The second burst splits each gap. Storm divides it in thirds.
			var phase := gap * index / _bursts
			for i in count:
				_launch(c, at, c.forward.rotated(Vector3.UP, phase + gap * i), travel)
		"bone_shrapnel":
			var half: int = 4 + c.bonus
			for i in range(-half, half + 1):
				_launch(c, at, _spread(c, 44.0 * i / half), travel)
		"barrage":
			# True bow machine gun: fires directly out of the bow muzzle, tracks live crosshair aim,
			# and blooms into a tight, controllable rapid-fire cone with staccato bowstring audio!
			var muzzle := at
			if not c.pinned_origin and is_instance_valid(c.actor) and is_instance_valid(c.actor.rig) \
					and str(c.actor.rig.get("weapon")) == "bow" and c.actor.rig.has_method("get_arrow_origin"):
				muzzle = c.actor.rig.get_arrow_origin()
			var base_dir: Vector3 = c.direction
			if not c.pinned_origin and is_instance_valid(c.actor) and c.actor.get("combat") != null:
				var live_aim: Vector3 = c.actor.combat.aim_point
				if live_aim.is_finite() and live_aim.distance_squared_to(muzzle) > 0.25:
					base_dir = (live_aim - muzzle).normalized()
			var right_axis: Vector3 = base_dir.cross(Vector3.UP)
			if right_axis.length_squared() < 0.0001:
				right_axis = Vector3.RIGHT
			else:
				right_axis = right_axis.normalized()
			var up_axis: Vector3 = right_axis.cross(base_dir).normalized()
			# Smooth recoil ramp: tight initial lock-on (shots 0-2), settling into a usable +/-2.9° H / +/-1.7° V cone.
			var bloom := lerpf(0.45, 1.0, clampf(float(index) / 4.0, 0.0, 1.0))
			var yaw_deg := _barrage_rng.randf_range(-2.9, 2.9) * bloom
			var pitch_deg := _barrage_rng.randf_range(-1.7, 1.7) * bloom
			var dir := base_dir.rotated(up_axis, deg_to_rad(yaw_deg)).rotated(right_axis, deg_to_rad(pitch_deg)).normalized()
			if index == 0:
				c.fx("ring", muzzle, dir, 1.65, 0.20)
			elif index % 3 == 0:
				c.fx("ring", muzzle, dir, 0.85, 0.14)
			if index > 0 and index % 2 == 0:
				c.fx("release", muzzle, dir, 0.0, 0.0)
			_launch(c, muzzle, dir, travel)
		_:
			_launch(c, at, c.direction, travel)


func _spread(c, degrees: float) -> Vector3:
	# Rotate in the aim plane so even a steep shot keeps its full spread.
	var right: Vector3 = c.forward.cross(Vector3.UP)
	return c.direction.rotated(right.cross(c.direction).normalized(), deg_to_rad(degrees))


func _launch(c, at: Vector3, heading: Vector3, travel: float) -> void:
	var bolt := Bolt.new()
	bolt.at = at
	_leg(c, bolt, heading, _reach)
	if _advance(c, bolt, travel):
		_flying.append(bolt)


func _leg(c, bolt: Bolt, heading: Vector3, distance: float) -> void:
	bolt.heading = heading
	bolt.basis = Basis(Quaternion(Vector3.UP, heading))
	bolt.left = distance
	# One visual per straight leg. Clip to predicted cover/first body, but
	# sweep live physics below so a moving enemy can still dodge or intercept.
	_preview.transform = Transform3D(Basis.IDENTITY, bolt.at)
	_preview.motion = heading * distance
	var length := distance * _space.cast_motion(_preview)[0]
	c.fx("bolt", bolt.at, bolt.at + heading * length, _radius, length / _speed)


func _set_exclude(list: Array[RID]) -> void:
	_sweep.exclude = list
	if _ground_sweep:
		_body_sweep.exclude = list


# A sphere swept along a segment is a capsule. Empty lanes take one query;
# only occupied ones need a search. Nested prefixes include launch overlaps,
# thin walls and the actual convex sections of a training dummy. Rest info on
# the whole segment alone would pick the deepest contact, not the first one.
func _contact(bolt: Bolt, distance: float) -> Dictionary:
	var height := 2.0 * _capsule.radius + distance
	if not is_equal_approx(height, _capsule.height):
		_capsule.height = height
	_sweep.transform = Transform3D(bolt.basis, bolt.at + bolt.heading * (0.5 * distance))
	# A sweep spanning the centre of a body can have no usable rest normal.
	# Test overlap for bodies; only a surface attachment or bounce needs a normal.
	var overlaps := _space.intersect_shape(_sweep, 1)
	if not overlaps.is_empty():
		var hit: Dictionary = overlaps[0]
		if PhysicsServer3D.body_get_collision_layer(hit.rid) & SCENERY or (_hook != null and hit.collider is StaticBody3D):
			return _space.get_rest_info(_sweep)
		return hit
	if not _ground_sweep:
		return {}
	# Wide, ground-sweeping blade box for enemy bodies: hits small critters on
	# the floor and down slopes without colliding with the terrain underneath.
	var fwd := Vector3(bolt.heading.x, 0.0, bolt.heading.z)
	if fwd.is_zero_approx():
		fwd = Vector3.FORWARD
	else:
		fwd = fwd.normalized()
	var back_pad := 0.08
	var span := distance + _radius + back_pad
	var box_size := Vector3(2.0 * _radius, 2.0, span)
	if not _body_box.size.is_equal_approx(box_size):
		_body_box.size = box_size
	var box_basis := Basis.looking_at(fwd, Vector3.UP)
	var center := bolt.at + bolt.heading * (0.5 * (distance + _radius - back_pad)) + Vector3.UP * -0.35
	_body_sweep.transform = Transform3D(box_basis, center)
	var body_hits := _space.intersect_shape(_body_sweep, 1)
	return {} if body_hits.is_empty() else body_hits[0]


func _first(bolt: Bolt, distance: float) -> Dictionary:
	var hit := _contact(bolt, distance)
	if hit.is_empty():
		return hit
	var clear := 0.0
	var blocked := distance
	# Three bisection refinements resolve fast impacts within ~0.08m at 1/3 the physics cost.
	for _step in 3:
		if blocked - clear <= CONTACT_EPSILON:
			break
		var mid := (clear + blocked) * 0.5
		var earlier := _contact(bolt, mid)
		if earlier.is_empty():
			clear = mid
		else:
			blocked = mid
			hit = earlier
	hit.distance = clear
	return hit


func _advance(c, bolt: Bolt, travel: float) -> bool:
	# Carry unused travel across pierces, turns and shield hops. Never loop
	# indefinitely on coincident shapes. Skip non-targets only for this sweep.
	_skipped.clear()
	for _contact_index in MAX_PIERCES + 8:
		if travel <= 0.0:
			return true
		var length := minf(travel, bolt.left)
		if not _skipped.is_empty():
			_set_exclude(_skipped)
		var hit := _first(bolt, length)
		if not _skipped.is_empty():
			_set_exclude(_spent)
		var moved: float = hit.get("distance", length)
		bolt.at += bolt.heading * moved
		bolt.left -= moved
		travel -= moved
		if hit.is_empty():
			if bolt.left > CONTACT_EPSILON:
				return true
			if not _turn(c, bolt):
				return false
		elif PhysicsServer3D.body_get_collision_layer(hit.rid) & SCENERY:
			if _hook != null:
				var surface := instance_from_id(hit.collider_id) as Node3D
				_hook.latch(c, hit.point, _offset, surface, hit.normal)
				return false
			if not _wall(c, bolt, hit.normal):
				return false
		else:
			var unit := instance_from_id(hit.collider_id) as Node3D
			if not _eligible(c, unit, bolt.at):
				if _skipped.is_empty():
					_skipped.assign(_spent)
				_skipped.append(hit.rid)
				continue
			if _hook != null and unit is StaticBody3D:
				_hook.latch(c, hit.point, _offset, unit, hit.normal)
				c.hit(unit, _damage)
				return false
			if not _strike(c, bolt, unit, hit.rid):
				return false
			_skipped.clear()
	return false


func _eligible(c, unit: Node3D, at: Vector3) -> bool:
	return c.can_hit(unit) and c.clear_line(at, c.center(unit))


func _strike(c, bolt: Bolt, unit: Node3D, rid: RID) -> bool:
	if c.id == "big_arrow":
		# Scale from actual travel to first contact, not aim distance or
		# where the shooter happens to be standing when the shot lands.
		var paid: float = c.hit(unit, _damage * (1.0 + (_reach - bolt.left) / 20.0))
		if paid > 0.0 and c.can_hit(unit) and unit.has_method("stagger"):
			unit.stagger(2.0)
		return false
	if _hook != null:
		_hook.latch(c, c.center(unit), _offset, unit)
		c.hit(unit, _damage)
		return false
	if c.id == "fan_of_knives":
		var key := unit.get_instance_id()
		var paid: float = c.hit(unit, _damage, "physical", 0.40, 0.25 * c.bonus)
		if paid > 0.0 and c.level >= 5 and c.copy_index == 0 \
				and _refunds.size() < MAX_REFUNDS and not _refunds.has(key):
			_refunds[key] = true
			var combat = c.actor.combat
			combat.set_skill_cooldown(c.secondary, combat.skill_cooldown(c.secondary) - 0.2)
		return false
	c.hit(unit, _damage)
	if not _piercing and c.id != "shield_ricochet":
		return false
	_spent.append(rid)
	_set_exclude(_spent)
	if _piercing:
		return _spent.size() < MAX_PIERCES
	if _spent.size() >= 4 + c.bonus:
		return false
	var reach: float = 7.0 + 0.4 * c.bonus
	var best := reach * reach
	var next := Vector3.ZERO
	for candidate: CollisionObject3D in c.enemies(bolt.at, reach):
		if _spent.has(candidate.get_rid()):
			continue
		var delta: Vector3 = c.center(candidate) - bolt.at
		var d := delta.length_squared()
		if d > 0.000001 and d <= best and c.clear_line(bolt.at, bolt.at + delta):
			best = d
			next = delta
	if next.is_zero_approx():
		return false
	_preview.exclude = _spent
	_leg(c, bolt, next.normalized(), next.length())
	return true


func _wall(c, bolt: Bolt, normal: Vector3) -> bool:
	if bolt.returning:
		return false
	if c.id == "whirling_axe":
		return _turn(c, bolt)
	if c.id != "fan_of_knives" or c.level < 4 or bolt.bounced \
			or bolt.left <= CONTACT_EPSILON or normal.dot(bolt.heading) >= 0.0:
		return false
	bolt.bounced = true
	bolt.at += normal * (2.0 * CONTACT_EPSILON)
	_leg(c, bolt, bolt.heading.bounce(normal), bolt.left)
	return true


func _turn(c, bolt: Bolt) -> bool:
	if bolt.returning or not (c.id == "whirling_axe" or (c.id == "fan_of_knives" and c.level >= 8)):
		return false
	# Sample the caster at the turn, not at release: a sidestep changes the
	# line home. An axe may cut the same foe once more on the return leg.
	var home: Vector3 = c.actor.global_position + _offset - bolt.at
	if home.length_squared() < 0.0001:
		return false
	bolt.returning = true
	if _piercing:
		_spent.clear()
		_set_exclude(_spent)
	_leg(c, bolt, home.normalized(), minf(home.length(), _reach * 1.75))
	return true
