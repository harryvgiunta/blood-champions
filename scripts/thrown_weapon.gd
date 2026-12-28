extends Node3D
## The socket ray keeps precise hits. Only hostiles get the wider sweep;
## the visible piece still settles against scenery on its own contact points.

signal impacted(enemy_hit: bool, impact_position: Vector3)

const Elements = preload("res://scripts/elements.gd")
const Archer = preload("res://scripts/archer.gd")
const Bow = preload("res://scripts/bow.gd")
const Staff = preload("res://scripts/staff.gd")
const Sword = preload("res://scripts/sword.gd")
const Dagger = preload("res://scripts/dagger.gd")
const Shield = preload("res://scripts/shield.gd")
const BloodFx = preload("res://scripts/blood_fx.gd")
const CombatReceipts = preload("res://scripts/warband/combat_receipts.gd")
const Hitbox = preload("res://scripts/hitbox.gd")
const ImpactRules = preload("res://scripts/impact_rules.gd")
const SfxScript = preload("res://scripts/audio/sfx.gd")
const Perf = preload("res://scripts/perf_probe.gd")
const ProcFx = preload("res://scripts/roguelite/proc_fx.gd")
const HOSTILES := 2
# A ray has no width. Widen a standard 0.30 m body to 0.90 m effective radius.
const HIT_RADIUS := 0.30 * (3.0 - 1.0)
const SPLASH_RADIUS := 1.5
const SPLASH_SHARE := 0.40
const GRAVITY := Vector3(0.0, -4.0, 0.0)
const SPIN_SPEED := 11.0
const REST_EXPIRY := 10.0 # From launch, not ten more seconds on a late receipt.
var weapon := "sword"
var weapon_index := 0
var blade_length := 1.0
## Cosmetic family only. A guest never receives the claimable instance ID.
var sword_skin := ""
## The catalog id of the copy this blade stands for, so a body it sticks in can
## hand the same piece back (`K`) instead of guessing one.
var piece_id := ""
var claim_piece := Callable() # Campaign-owned copy, debited only on successful lodging.
## True once a body has taken this blade into itself: the scene's projectile
## keeping never frees it, and its own flight clock stops.
var lodged := false
var velocity := Vector3.ZERO
var flying := true
var age := 0.0
var damage := 0.0
var strike
var source_id := -1
## The body that threw this weapon; mobs read it through `note_attacker`.
var shooter: Node3D
var hit_mask := 1 | 2
var authoritative_damage := true
var predicted_cosmetic := false
var shot_seq := 0
var shooter_peer := 0
## The arena's reading of this throw: whether it rolled a crit, how heavy the arc
## is, and the proc coefficient the on-hit chain reads. A campaign throw leaves
## all three at the defaults and flies exactly as it always did.
var crit := false
var proc_coeff := 1.0
## How much this piece takes a body apart: a hatchet and a javelin name a cleave
## on the body before the blow, so the shared gore path does the rest.
var gore_mult := 1.0
var impact_scale := 1.0
var gravity_scale := 1.0
## `(target, position, damage, crit, proc_coeff)` on the authority.
var on_hit: Callable = Callable()
var on_splash: Callable # Coatings and secondary kill credit; never a second attack roll.
var splash_at := Vector3.INF
## `(impact_position) -> multiplier`, asked at the body the blade is about to land
## in. Danger Close and Eagle Eye are the only rows that read it.
var damage_filter: Callable = Callable()
## Backward reconciliation for a blade a client threw (see `arrow.gd`).
var lag_comp = null
var lag_ticks := 0
var _visual: Node3D
var _visual_blend_offset := Vector3.ZERO
var _visual_blend_elapsed := 0.1
const VISUAL_BLEND_SECONDS := 0.06
var _release_rotation := Quaternion.IDENTITY
var _release_scale := Vector3.ONE
var _query := PhysicsRayQueryParameters3D.new()
var _material_query := PhysicsRayQueryParameters3D.new()
var _sweep: PhysicsShapeQueryParameters3D
var _sight: PhysicsRayQueryParameters3D
var _balance := Vector3.ZERO # Socket-local approximate centre of mass.
var _stations := PackedVector3Array()
var _vertices := PackedVector3Array()
static var _profiles := {} # Catalog geometry only, no per-shot transforms or nodes.

func claim_lodged_copy(target: Node3D) -> bool:
	return claim_piece.is_null() or (claim_piece.is_valid() and bool(claim_piece.call(target)))

func equip(actor, kind: String, index: int) -> void:
	shooter = actor
	source_id = actor.slot
	weapon = kind
	weapon_index = index
	var prop: Node3D = actor.rig.main_hand_prop()
	blade_length = prop.bow_length if prop is Bow else prop.blade_length

func _ready() -> void:
	_query.collision_mask = hit_mask
	if weapon == "bow":
		_visual = Archer.create_bow(weapon_index)
	elif weapon == "staff":
		var staff := Staff.new()
		staff.staff_kind = weapon_index
		staff.blade_length = blade_length
		_visual = staff
	elif weapon == "dagger":
		var dagger := Dagger.new()
		dagger.blade_length = blade_length
		dagger.dagger_kind = weapon_index
		_visual = dagger
	else:
		var sword := Sword.new()
		sword.sword_kind = weapon_index
		if weapon_index in [0, 5, 7] and is_instance_valid(shooter):
			var rig: Variant = shooter.get("rig")
			if is_instance_valid(rig) and rig.has_method("throw_visual_basis"):
				sword_skin = rig.sword_skin
		sword.skin = sword_skin
		sword.blade_length = blade_length
		_visual = sword
	add_child(_visual)
	if _visual is Bow:
		_visual.set_arrow_visible(false)
	if flying:
		_fit_piece()


## Measure the baked, socket-local solid, not the nominal reach (e.g. a cleaver
## and a short sword share an index). The centroid of each closed primitive is
## its signed tetrahedral first moment. Count iron more heavily than wood/hide;
## overlapping fittings needn't constitute a perfect watertight union here.
func _fit_piece() -> void:
	var key := [weapon, weapon_index, blade_length, sword_skin]
	if _profiles.has(key):
		_balance = _profiles[key][0]
		_stations = _profiles[key][1]
		_vertices = _profiles[key][2]
		return
	var mass := 0.0
	if _visual is Bow:
		# The unstrung ammunition is hidden. Include both flexible limbs, the
		# string, grip and fittings in the same cached solid as a rigid blade.
		var local := _visual.global_transform.affine_inverse()
		for part: MeshInstance3D in _visual.find_children("*", "MeshInstance3D", true, false):
			if part.is_visible_in_tree():
				mass += _measure(part.mesh, local * part.global_transform)
		var limbs: MultiMesh = _visual.get_node("Limbs").multimesh
		for i in limbs.instance_count:
			mass += _measure(limbs.mesh, limbs.get_instance_transform(i))
	else:
		var model := _visual.get_node("Model") as MeshInstance3D
		mass = _measure(model.mesh, model.transform)
	if mass > 0.0000001: _balance /= mass
	var axes := [Vector3.FORWARD, Vector3.BACK, Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN]
	var ends := PackedVector3Array()
	ends.resize(axes.size())
	var scores := PackedFloat32Array()
	scores.resize(axes.size())
	scores.fill(-INF)
	for vertex in _vertices:
		for i in axes.size():
			var distance := vertex.dot(axes[i])
			if distance > scores[i]:
				scores[i] = distance
				ends[i] = vertex
	for point in ends:
		if not _stations.has(point):
			_stations.append(point)
	_profiles[key] = [_balance, _stations, _vertices]

func _measure(mesh: Mesh, pose: Transform3D) -> float:
	var mass := 0.0
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if pose != Transform3D.IDENTITY:
			vertices = pose * vertices
		_vertices.append_array(vertices)
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var indexed := not indices.is_empty()
		var volume := 0.0
		var moment := Vector3.ZERO
		for i in range(0, indices.size() if indexed else vertices.size(), 3):
			var a := vertices[indices[i] if indexed else i]
			var b := vertices[indices[i+1] if indexed else i+1]
			var c := vertices[indices[i+2] if indexed else i+2]
			var six_volume := a.dot(b.cross(c))
			volume += six_volume
			moment += (a + b + c) * (0.25 * six_volume)
		var density := 7.0 if mesh.surface_get_material(surface).resource_name == "Metal" else 1.0
		_balance += moment * signf(volume) * density
		mass += absf(volume) * density
	return mass

func launch(origin: Vector3, direction: Vector3, speed: float, shot_damage: float, excluded: Array[RID]) -> void:
	global_position = origin
	velocity = direction.normalized() * speed
	damage = shot_damage
	_query.exclude = excluded
	_material_query.exclude = excluded
	if authoritative_damage and (hit_mask & HOSTILES) != 0:
		var sphere := SphereShape3D.new()
		sphere.radius = HIT_RADIUS
		_sweep = PhysicsShapeQueryParameters3D.new()
		_sweep.shape = sphere
		_sweep.collision_mask = HOSTILES
		_sweep.exclude = excluded
		_sight = PhysicsRayQueryParameters3D.new()
		_sight.collision_mask = 1
		_sight.hit_from_inside = true
	if not direction.is_zero_approx():
		global_basis = Basis(Quaternion(Vector3.FORWARD, direction.normalized()))
	if is_instance_valid(shooter):
		var rig: Variant = shooter.get("rig")
		if is_instance_valid(rig) and rig.has_method("throw_visual_basis"):
			var held: Basis = rig.throw_visual_basis()
			var local := global_basis.inverse()*held
			_release_rotation = local.orthonormalized().get_rotation_quaternion()
			_release_scale = local.get_scale()
	_pose_flight()
	# A blade let go of: the throw's own whoosh, from the hand that spent it.
	SfxScript.thrown(origin)

func _pose_flight() -> void:
	# The frame sent at birth is inertial. The head/pommel orbit a balance
	# point travelling on a translated copy of the original ballistic arc.
	var turn := _release_rotation
	if weapon == "sword" and weapon_index == 6:
		var tangent := global_basis.inverse() * velocity.normalized()
		if not tangent.is_zero_approx():
			turn = turn.slerp(Quaternion(Vector3.FORWARD, tangent.normalized()), smoothstep(0.0, 0.12, age))
	else:
		# The small pieces turn faster around their own measured balance.
		# Derive angle from absolute age so a delayed replica joins mid-turn.
		var rate := SPIN_SPEED
		if weapon == "dagger":
			rate *= 1.62 if weapon_index == 2 else 1.32
		elif sword_skin == "throwing_axe":
			rate *= 1.20
		elif sword_skin == "hatchet_makeshift":
			rate *= 1.09
		turn *= Quaternion(Vector3.UP,fposmod(rate*age,TAU))
	_visual.basis = Basis(turn).scaled_local(_release_scale)
	_visual.position = Basis(_release_rotation) * (_release_scale * _balance) - _visual.basis * _balance

func _physics_process(delta: float) -> void:
	Perf.begin("missile")
	_fly(delta)
	Perf.end()

func _fly(delta: float) -> void:
	age += delta
	if not flying:
		if age >= REST_EXPIRY:
			queue_free()
		return
	var start := _visual.global_transform
	var from := global_position
	var gravity := GRAVITY * maxf(gravity_scale, 0.0)
	var next := from + velocity * delta + gravity * (0.5 * delta * delta)
	velocity += gravity * delta
	global_position = next
	if _visual_blend_elapsed < VISUAL_BLEND_SECONDS:
		_visual_blend_elapsed = minf(VISUAL_BLEND_SECONDS, _visual_blend_elapsed + delta)
	_pose_flight()
	if _visual_blend_elapsed < VISUAL_BLEND_SECONDS and is_instance_valid(_visual):
		var blend := smoothstep(0.0, 1.0, _visual_blend_elapsed / VISUAL_BLEND_SECONDS)
		_visual.global_position += _visual_blend_offset * (1.0 - blend)
	if hit_mask == 0:
		_expire_flight()
		return
	if predicted_cosmetic and not authoritative_damage:
		_query.from = from
		_query.to = next
		_query.collision_mask = hit_mask
		var p_hit := get_world_3d().direct_space_state.intersect_ray(_query)
		if p_hit.is_empty():
			_expire_flight()
		else:
			global_position = p_hit.position
			flying = false
			var p_col: Object = p_hit.collider
			if p_col != null and (p_col.has_method("take_damage") or p_col.has_method("receive_relic_hit")):
				visible = false
		return
	var space := get_world_3d().direct_space_state
	_query.from = from
	_query.to = next
	_query.collision_mask = hit_mask
	var hit := space.intersect_ray(_query)
	var rewind := authoritative_damage and lag_comp != null and lag_ticks > 0
	var refused := not hit.is_empty() and rewind and bool(lag_comp.refuses(
		int(hit.collider_id), lag_comp.latest_tick() - lag_ticks, from, next,
		HIT_RADIUS if _hostile(hit.collider) else 0.05))
	if refused:
		hit = {}
	if not hit.is_empty():
		hit.fraction = _fraction(from, next, hit.position)
	hit = _scenery_sweep(space, hit, start, _visual.global_transform, age == delta)
	# Keep an aimed hit ahead of a graze, and stop the assist at the first
	# material contact. The broad volume must not snag floors or party members.
	if _sweep != null and (hit.is_empty() or _scenery(hit.collider)):
		var limit := float(hit.get("fraction", 1.0))
		if limit > 0.0:
			var aided := _sweep_hostiles(space, from, (next - from) * limit, rewind)
			if not aided.is_empty():
				aided.fraction *= limit
				hit = aided
	# Test historical targets along the terrain-clipped segment whenever no
	# non-scenery live hit won (including when a wall/floor stood behind the
	# moving target or a live mob hit was refused by lag rewind).
	if rewind and _sweep != null and (hit.is_empty() or _scenery(hit.collider)):
		var clipped_end: Vector3 = hit.position if not hit.is_empty() else next
		if _lag_historical_hit(from, clipped_end):
			return
	if not hit.is_empty():
		var end := _visual.global_transform
		flying = false
		var collider: Object = hit.collider
		global_position = hit.position
		if _scenery(collider):
			_land(hit, start, end, not collider.has_method("receive_training_hit"))
		if collider.has_method("receive_training_hit"):
			if authoritative_damage:
				var amount := _filtered(collider, hit.position)
				collider.call("receive_training_hit", velocity, amount)
				if strike != null: strike.landed(collider, amount, hit.position)
				CombatReceipts.record_target_ping(source_id, hit.position)
			reparent(collider.training_anchor(int(hit.shape)), true)
			impacted.emit(false, hit.position)
			return
		if collider.has_method("receive_relic_hit"):
			if authoritative_damage:
				var amount := _filtered(collider, hit.position)
				collider.call("receive_relic_hit", amount, source_id)
				if strike != null: strike.landed(collider, amount, hit.position)
				CombatReceipts.record_target_ping(source_id, hit.position, collider.get("alive") == false)
			visible = false
			impacted.emit(false, hit.position)
			return
		if authoritative_damage and Shield.intercept(collider, velocity, source_id, shooter, hit.position) != null:
			hide()
			impacted.emit(false, hit.position)
			return
		var hit_enemy := collider.has_method("take_damage")
		if hit_enemy:
			if authoritative_damage:
				var headshot := Hitbox.is_headshot(collider as Node, hit.position)
				if is_instance_valid(shooter) and collider.has_method("note_attacker"):
					collider.note_attacker(shooter)
				if collider.has_method("note_impact"):
					collider.note_impact(ImpactRules.projectile_force(velocity) * impact_scale)
				# A heavy thrown piece is the one ranged blow that can take a body
				# in two: it names the chop before the damage, exactly as a
				# two-handed blade does.
				if gore_mult >= 1.5 and collider.has_method("note_cleave"):
					collider.note_cleave(velocity, "horizontal")
				if _apply_body_hit(collider, hit.position, headshot):
					_splash(hit.position, hit.collider_id)
				# A body takes the blade with it: the piece stays where it landed
				# and is the thrower's to pull back out (`WarbandBody.lodge_weapon`).
				if not piece_id.is_empty() and is_instance_valid(collider) and collider.has_method("lodge_weapon") \
						and bool(collider.lodge_weapon(self, piece_id)):
					# The direct hit earned this piece. Bring the closest material
					# station to the wound rather than lodging an empty visual pivot.
					var pose := start.interpolate_with(end, hit.fraction)
					var nearest := pose * _stations[0]
					for station in _stations:
						var p := pose * station
						if p.distance_squared_to(hit.position) < nearest.distance_squared_to(hit.position):
							nearest = p
					pose.origin += hit.position - nearest
					_visual.global_transform = pose
					impacted.emit(true, hit.position)
					return
			visible = false
		elif _scenery(collider):
			# Keep the blast on the near side of the struck wall or floor.
			_splash(hit.position + hit.normal * 0.02, hit.collider_id)
		impacted.emit(hit_enemy, global_position)
		return
	_expire_flight()


func _expire_flight() -> void:
	if age > 8.0 or global_position.y < -30.0:
		queue_free()


static func _fraction(a: Vector3, b: Vector3, point: Vector3) -> float:
	return clampf((point-a).dot(b-a) / maxf(a.distance_squared_to(b), 1e-12), 0.0, 1.0)


static func _scenery(body: Object) -> bool:
	if not body is StaticBody3D or body.has_method("take_damage") or body.has_method("receive_relic_hit"):
		return false
	return (body.collision_layer & 1) != 0 or body.has_method("receive_training_hit")


## At most six short material chords per physics tick, and on release only,
## a grip-to-station check for a point already beyond a thin wall. A limb or
## relic touching any of these rays is never an additional combat candidate.
func _scenery_sweep(space: PhysicsDirectSpaceState3D, best: Dictionary, start: Transform3D,
		end: Transform3D, release: bool) -> Dictionary:
	_material_query.collision_mask = hit_mask & 3 # Terrain (1), training pell (2).
	if _material_query.collision_mask == 0:
		return best
	var earliest := float(best.get("fraction", INF))
	for point in _stations:
		var a := start * point
		var b := end * point
		if release:
			_material_query.from = start.origin
			_material_query.to = a
			var overlap := space.intersect_ray(_material_query)
			if not overlap.is_empty() and _scenery(overlap.collider):
				overlap.fraction = 0.0
				return overlap
		if a.distance_squared_to(b) < 1e-12:
			continue
		_material_query.from = a
		_material_query.to = b
		var contact := space.intersect_ray(_material_query)
		if contact.is_empty() or not _scenery(contact.collider):
			continue
		var t := _fraction(a, b, contact.position)
		if t < earliest:
			earliest = t
			contact.fraction = t
			best = contact
	return best


## Truncate rotation at the winning ray's time. On walkable ground lay the
## broad face down about the balance; on a wall/pell keep the incoming pose.
## Seat the actual lowest material on the contact plane in either case.
func _land(hit: Dictionary, start: Transform3D, end: Transform3D, set_down: bool) -> void:
	var pose := start.interpolate_with(end, hit.fraction)
	var n: Vector3 = hit.normal
	if set_down and n.y > 0.55:
		var balance := pose * _balance
		var forward := (-pose.basis.z).slide(n)
		if forward.length_squared() < 0.000001:
			forward = n.cross(pose.basis.x)
		pose.basis = Basis.looking_at(forward.normalized(), n)
		if _visual is Bow and _visual.style == "bow":
			pose.basis *= Basis(Vector3.FORWARD, PI * 0.5)
		pose.basis = pose.basis.scaled_local(_release_scale)
		pose.origin = balance - pose.basis * _balance
	var low := INF
	var local_n := pose.basis.transposed() * n
	for vertex in _vertices:
		low = minf(low, local_n.dot(vertex))
	pose.origin += n * (n.dot(hit.position - pose.origin) - low)
	_visual.global_transform = pose


# A body in a saved frame or an overlap list may already have been freed.
func _hostile(unit: Variant) -> bool:
	return is_instance_valid(unit) and unit != shooter and (unit.collision_layer & HOSTILES) != 0 \
		and not unit.has_meta(&"ironwood_player") and unit.has_method("take_damage") and unit.get("alive") != false


func _clear(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> bool:
	_sight.from = from
	_sight.to = to
	return from.is_equal_approx(to) or space.intersect_ray(_sight).is_empty()


## Cast the whole flight segment, not just the endpoints of a fast tick.
## cast_motion ignores initial overlaps, including a point-blank release.
func _sweep_hostiles(space: PhysicsDirectSpaceState3D, from: Vector3, motion: Vector3, rewind: bool) -> Dictionary:
	var skipped: Array[RID]
	for attempt in 8:
		_sweep.transform = Transform3D(Basis.IDENTITY, from)
		_sweep.motion = Vector3.ZERO
		var contact := space.get_rest_info(_sweep)
		var fraction := 0.0
		if contact.is_empty():
			_sweep.motion = motion
			fraction = space.cast_motion(_sweep)[1]
			if fraction >= 1.0: break
			_sweep.motion = Vector3.ZERO
			_sweep.transform.origin = from + motion * fraction
			contact = space.get_rest_info(_sweep)
			if contact.is_empty(): break
		var unit := instance_from_id(contact.collider_id) as CollisionObject3D
		if _hostile(unit):
			# Test the shape centre, not a flank protruding through thin cover.
			var owner_id := unit.shape_find_owner(contact.shape)
			var centre := unit.to_global(unit.shape_owner_get_transform(owner_id).origin)
			if _clear(space, _sweep.transform.origin, centre) and not (rewind and lag_comp.refuses(
					contact.collider_id, lag_comp.latest_tick() - lag_ticks, from, from + motion, HIT_RADIUS)):
				if attempt > 0: _sweep.exclude = _query.exclude
				contact.collider = unit
				contact.position = contact.point
				contact.fraction = fraction
				return contact
		# A training pad, breakable or covered target is not a combat catch.
		if attempt == 0: skipped = _query.exclude
		skipped.append(contact.rid)
		_sweep.exclude = skipped
	if not skipped.is_empty(): _sweep.exclude = _query.exclude
	return {}


static func show_splash(parent: Node3D, at: Vector3) -> void:
	if DisplayServer.get_name() != "headless":
		ProcFx.blast_front(parent, at, SPLASH_RADIUS, ProcFx.SPARK)


## A single physical shockwave on the host. The spent sphere can now serve
## as the overlap query. No headshots, lodging or on-hit chains from splash.
func _splash(at: Vector3, primary_id: int) -> void:
	if _sweep == null or damage <= 0.0: return
	splash_at = at
	show_splash(get_parent() as Node3D, at)
	var space := get_world_3d().direct_space_state
	(_sweep.shape as SphereShape3D).radius = SPLASH_RADIUS
	_sweep.motion = Vector3.ZERO
	_sweep.transform = Transform3D(Basis.IDENTITY, at)
	var spent := {primary_id: true}
	for hit in space.intersect_shape(_sweep, 128):
		var unit = hit.collider
		if spent.has(hit.collider_id) or not _hostile(unit): continue
		spent[hit.collider_id] = true
		var centre: Vector3 = unit.get_aim_position() if unit.has_method("get_aim_position") else unit.global_position
		if not _clear(space, at, centre): continue
		if is_instance_valid(shooter) and unit.has_method("note_attacker"):
			unit.note_attacker(shooter)
		if unit.has_method("note_impact"):
			unit.note_impact(ImpactRules.radial_force(at, centre))
		var amount := _filtered(unit, centre) * SPLASH_SHARE * Elements.multiplier(unit, Elements.PHYSICAL, shooter)
		var before: Variant = unit.get("health")
		unit.take_damage(amount, source_id, false)
		if is_instance_valid(unit) and (strike != null or on_splash.is_valid()):
			var paid := amount if before == null else float(before) - float(unit.health)
			if strike != null: strike.landed(unit, paid, centre)
			if paid > 0.0 and on_splash.is_valid(): on_splash.call(unit, unit.get("alive") == false, paid)


func _apply_body_hit(target: Object, at: Vector3, headshot: bool) -> bool:
	var amount := _filtered(target, at) * Elements.multiplier(target, Elements.PHYSICAL, shooter)
	var before: Variant = target.get("health")
	Shield.damage_ranged(target, amount, source_id, headshot, velocity)
	if not is_instance_valid(target):
		return true
	var paid := amount if before == null else float(before) - float(target.get("health"))
	if paid <= 0.0:
		return false
	if strike != null: strike.landed(target, paid, at)
	BloodFx.impact(self, at, velocity, paid, headshot)
	CombatReceipts.enrich_contact(target, at, velocity, "", "right", false, false, true, source_id)
	if on_hit.is_valid():
		on_hit.call(target, at, paid, crit, proc_coeff)
	return true


## The wound's own price, asked at the point the blade is about to land in.
func _filtered(target, at: Vector3) -> float:
	var amount := damage
	if strike != null: amount *= strike.factor(target)
	if damage_filter.is_valid(): amount *= maxf(0.0, float(damage_filter.call(at)))
	return maxf(0.0, amount)


## Reconcile a guest's Frame-0 predicted throw with the host's authoritative
## launch, projecting only by one-way downlink transit and gliding visually.
func adopt_authoritative(origin: Vector3, heading: Vector3, speed: float, g_scale: float,
		one_way_seconds: float = -1.0) -> void:
	predicted_cosmetic = false
	authoritative_damage = false
	hit_mask = 0
	gravity_scale = g_scale
	var dir := heading.normalized()
	if dir.length_squared() < 0.5:
		return
	var auth_vel := dir * speed
	var grav := GRAVITY * maxf(gravity_scale, 0.0)
	var t := clampf(one_way_seconds if one_way_seconds >= 0.0 else age * 0.5, 0.0, 0.22)
	var projected := origin + auth_vel * t + grav * (0.5 * t * t)
	var prev_pos := global_position
	var was_flying := flying
	flying = true
	visible = true
	global_position = projected
	velocity = auth_vel + grav * t
	if was_flying and prev_pos.distance_squared_to(projected) < 16.0:
		_visual_blend_offset = prev_pos - projected
		_visual_blend_elapsed = 0.0
	else:
		_visual_blend_offset = Vector3.ZERO
		_visual_blend_elapsed = VISUAL_BLEND_SECONDS
	_pose_flight()
	if _visual_blend_elapsed < VISUAL_BLEND_SECONDS and is_instance_valid(_visual):
		_visual.global_position += _visual_blend_offset


## A body the thrower's frame put under this swept blade, resolved nearest-first
## along the terrain-clipped segment `[from, to]`.
func _lag_historical_hit(from: Vector3, to: Vector3) -> bool:
	var frame: Dictionary = lag_comp.frame_for(lag_comp.latest_tick() - lag_ticks)
	if frame.is_empty():
		return false
	var nodes: Array = frame.nodes
	var excluded := _query.exclude
	var space := get_world_3d().direct_space_state
	var best_row := -1
	var best_t := INF
	var best_point := to
	for row in nodes.size():
		var candidate = nodes[row]
		if not _hostile(candidate) or excluded.has(frame.rids[row]):
			continue
		var t: float = lag_comp.segment_hit_t(frame, row, from, to, HIT_RADIUS)
		if t < 0.0 or t >= best_t:
			continue
		var feet: Vector3 = frame.pos[row]
		var centre: Vector3 = feet + frame.offset[row]
		if not centre.is_finite():
			continue
		var half := float(frame.axis[row])
		var hit_point := centre
		if from != to:
			if half > 0.0001:
				var axis_vec := Vector3.UP * half
				hit_point = Geometry3D.get_closest_points_between_segments(from, to,
					centre - axis_vec, centre + axis_vec)[0]
			else:
				hit_point = Geometry3D.get_closest_point_to_segment(centre, from, to)
		if not _clear(space, from, hit_point):
			continue
		best_t = t
		best_row = row
		best_point = hit_point
	if best_row < 0:
		return false
	var candidate = nodes[best_row]
	var feet: Vector3 = frame.pos[best_row]
	var hit_point := best_point
	global_position = hit_point
	flying = false
	if authoritative_damage and Shield.intercept(candidate, velocity, source_id, shooter, hit_point) != null:
		hide()
		impacted.emit(false, hit_point)
		return true
	if is_instance_valid(shooter) and candidate.has_method("note_attacker"):
		candidate.note_attacker(shooter)
	if candidate.has_method("note_impact"):
		candidate.note_impact(ImpactRules.projectile_force(velocity) * impact_scale)
	if gore_mult >= 1.5 and candidate.has_method("note_cleave"):
		candidate.note_cleave(velocity, "horizontal")
	var id: int = candidate.get_instance_id()
	var head_at: Vector3 = lag_comp.historical_head_point(frame, best_row)
	var headshot := head_at.is_finite() and hit_point.distance_to(head_at) <= 0.30
	if not head_at.is_finite():
		var shifted_hit: Vector3 = hit_point + ((candidate as Node3D).global_position - feet)
		headshot = Hitbox.is_headshot(candidate, shifted_hit)
	if _apply_body_hit(candidate, hit_point, headshot):
		_splash(hit_point, id)
	if not piece_id.is_empty() and is_instance_valid(candidate) and candidate.has_method("lodge_weapon") \
			and bool(candidate.lodge_weapon(self, piece_id)):
		impacted.emit(true, hit_point)
		return true
	visible = false
	impacted.emit(true, hit_point)
	return true
