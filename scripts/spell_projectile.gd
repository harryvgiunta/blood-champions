extends Node3D
## Host-authoritative staff bolt.
## The bolt pays point contacts; the scene pays the terminal area, skipping
## bodies already booked by this bolt.

signal detonated(centre: Vector3, direction: Vector3)
signal impacted(enemy_hit: bool, position: Vector3)
## One solved visual contact, after the authoritative bounce/pierce decision.
signal ink_contact(at: Vector3, normal: Vector3, radius: float, continues: bool,
		resume: Vector3, outgoing: Vector3)

const StaffInk = preload("res://scripts/staff_ink.gd")
const Elements = preload("res://scripts/elements.gd")
const EmberEdge = preload("res://scripts/ember_edge.gd")
const Shield = preload("res://scripts/shield.gd")
const Fx = preload("res://scripts/vfx/mesh_vfx.gd")
const Palette = preload("res://scripts/vfx/vfx_palette.gd")
const EnemyAbilityVfx = preload("res://scripts/vfx/enemy_ability_vfx.gd")
const Ribbon = preload("res://scripts/vfx/flight_ribbon.gd")
const PlayerRibbon = preload("res://scripts/vfx/player_flight_ribbon.gd")
const BloodFx = preload("res://scripts/blood_fx.gd")
const CombatReceipts = preload("res://scripts/warband/combat_receipts.gd")
const ImpactRules = preload("res://scripts/impact_rules.gd")
const MobLod = preload("res://scripts/mob_lod.gd")
const Perf = preload("res://scripts/perf_probe.gd")

# Above the combined authored pierce and hop budgets. At the cap stop at the
# last swept point, never advance blindly through the rest of a crowded lane.
const MAX_CONTACTS_PER_TICK := 16
const MAX_LIVE_PROJECTILES := 32
const WAKE_METRES := 3.0
static var _live_bolts: Array[Node3D] = []
enum Leg { STOP, PIERCE, BOUNCE }

var kind := "fireball"
## Set before add_child on a performed cast, including Echo and guest copies.
## This selects art only: e.g. splinter_bolt still sweeps as bone_spear.
var performance_id := ""
var hostile_visuals := false
## Sampled synchronously by the contact wire; never inferred from guest terrain.
var contact_terrain := false
var velocity := Vector3.ZERO
var flying := true
var age := 0.0
var damage := 0.0
var strike
var blast_radius := 3.0
var pierce := 0
var source_id := -1
var element := Elements.FIRE
var hit_mask := 1 | 2
var authoritative_damage := true
## The arena's on-hit chain for a staff's bolt. A campaign spell leaves it empty.
var crit := false
var proc_coeff := 1.0
var on_hit: Callable = Callable()
## A ranged bounce budget, shared by the bow and staff rows. A spell that folds
## to another body deals its direct hit there instead of detonating on the first.
var bounces := 0
var bounce_scale := 0.8
var bounce_provider: Callable = Callable()
var source_rig
## The caster's body; mobs read it through `note_attacker`.
var shooter: Node3D
## Backward reconciliation for guest-cast staff bolts.
var lag_comp = null
var lag_ticks := 0
var attacker_position := Vector3.ZERO
var visual_only := false
## A reliable staff mirror travels along the host's ray; it never queries local
## collisions or enters a hit callback.
var mirror_school := ""
var _query := PhysicsRayQueryParameters3D.new()
var _excluded: Array[RID] = []
var _victims: Dictionary = {}
var _school := "fireball"
var _performed := false
var _skin: MeshInstance3D
var _trail: Node3D
var _draw_from := Vector3.ZERO # local offset to the start of the last swept leg
var _wake_start := Vector3.ZERO
var _wake_metres := 0.0
var _opening := true


func _ready() -> void:
	_school = "grave_bloom" if kind == "bone" else kind
	if not performance_id.is_empty():
		_school = performance_id
		_performed = true
	elif not mirror_school.is_empty():
		_school = mirror_school
		_performed = true
	elif kind == "fireball" and is_instance_valid(shooter):
		# Older untagged bolts share the fireball simulation with Lance.
		# Infer its native skin only; an active runner is not a cue receipt.
		var casting = shooter.get("ability")
		if is_instance_valid(casting) and str(casting.get("active_id")) == "cinder_lance":
			_school = "cinder_lance"
	if not StaffInk.FLIGHTS.has(_school):
		_school = "fireball"
		_performed = false
	if hostile_visuals:
		_skin = Fx.flight(self, Palette.colour(_school), Palette.core(_school))
	else:
		_skin = StaffInk.flight(self, _school, _performed)
	set_process(DisplayServer.get_name() != "headless")
	_query.collision_mask = hit_mask
	_query.hit_from_inside = true
	if not hostile_visuals:
		var kept: Array[Node3D] = []
		for b in _live_bolts:
			if is_instance_valid(b) and not b.is_queued_for_deletion():
				kept.append(b)
		var cap := 16 if MobLod.crowd_count >= 24 else MAX_LIVE_PROJECTILES
		while kept.size() >= cap:
			var oldest: Node3D = kept.pop_front()
			oldest.set("flying", false)
			oldest.queue_free()
		kept.append(self)
		_live_bolts = kept


## A cast converges from the posed staff head to the first point on the reticle
## ray. Only the caster solves this; guests receive the resulting at/velocity.
static func cast_ray(caster, aim: Vector3, exclusions: Array[RID], mask: int,
		sight: Vector3 = Vector3.ZERO) -> Dictionary:
	var rig = caster.rig
	rig.aim_at(aim) # The release cue can precede the rig's own pose step.
	var head: Vector3 = rig.cast_origin()
	var chest: Vector3 = caster.get_aim_position()
	var space: PhysicsDirectSpaceState3D = caster.get_world_3d().direct_space_state
	var check := PhysicsRayQueryParameters3D.create(chest, head, mask, exclusions)
	check.hit_from_inside = true
	if chest.distance_squared_to(head) > 0.000001:
		var hit := space.intersect_ray(check)
		if not hit.is_empty():
			# The head has poked into or past cover (or a body). Start just
			# before the entry face and let the normal swept hit path own it.
			var entry: Vector3 = hit.position
			return {"at": entry.move_toward(chest, 0.02), "direction": chest.direction_to(head)}
	var from_chest := aim - chest
	if sight.is_zero_approx():
		sight = from_chest.normalized()
		if sight.is_zero_approx():
			sight = -rig.global_basis.z.normalized()
	var direction := aim - head
	var retract := direction.dot(sight) <= 0.001 or direction.dot(from_chest) <= 0.0
	if not retract and direction.dot(chest - head) > 0.0:
		# A clear but side-on socket can also aim *through* its owner's body
		# to a nearby mark across the other shoulder. Inspect the actual body,
		# not a fixed yaw limit that would reject clear steep or lateral casts.
		check.from = head
		check.to = aim
		check.collision_mask = caster.collision_layer
		check.exclude = []
		retract = space.intersect_ray(check).get("collider") == caster
	if retract:
		# Pull the muzzle back rather than firing back across the caster.
		head = chest
		direction = from_chest if from_chest.dot(sight) > 0.001 else sight
	return {"at": head, "direction": direction.normalized()}


func launch(origin: Vector3, direction: Vector3, launch_speed: float,
		launch_damage: float, exclusions: Array[RID], mask: int,
		authoritative: bool, caster_position: Vector3 = Vector3.ZERO,
		radius: float = 3.0, pierce_count: int = 0, only_visual: bool = false) -> void:
	var aim := direction.normalized()
	if aim.length_squared() < 0.5:
		aim = Vector3.FORWARD
	damage = launch_damage
	blast_radius = radius
	pierce = pierce_count
	hit_mask = mask
	authoritative_damage = authoritative
	visual_only = only_visual
	source_rig = null
	attacker_position = caster_position if caster_position.is_finite() else origin
	_query.collision_mask = mask
	_excluded = exclusions.duplicate()
	_query.exclude = _excluded
	if DisplayServer.get_name() != "headless":
		var colors: Array = StaffInk.FLIGHTS[_school]
		if hostile_visuals:
			_trail = Ribbon.take(get_parent(), colors[0], colors[1], Ribbon.Style.SPELL, 0, _school)
		elif not StaffInk.is_legacy_flight(_school):
			_trail = PlayerRibbon.take(get_parent(), colors[0], colors[1], PlayerRibbon.Style.SPELL, 0, _school)
	resume_flight(origin, aim * launch_speed)


## Spawn or reliable guest correction. Cut directly to this contact's outgoing
## line: blending across the old and new trajectories can draw through a wall.
func resume_flight(at: Vector3, outgoing: Vector3, contact_at: Vector3 = Vector3.INF) -> void:
	if contact_at.is_finite() and _skin is StaffInk: _skin.shed_corona()
	if not contact_at.is_finite() or not outgoing.is_equal_approx(velocity) or not _on_ray(_wake_start, at, outgoing):
		_wake_start = contact_at if contact_at.is_finite() else at
		# A correction may teleport the copy rather than advance it along the
		# reported ray. Never draw a sideways chord from the old collision.
		if not _on_ray(_wake_start, at, outgoing): _wake_start = at
		_opening = true
	global_position = at
	velocity = outgoing
	_face_flight()
	_draw_from = Vector3.ZERO
	_wake_metres = _wake_start.distance_to(at)
	_draw_between(1.0)


static func _on_ray(start: Vector3, at: Vector3, heading: Vector3) -> bool:
	var delta := at - start
	var forward := heading.normalized()
	var along := forward.dot(delta)
	return along >= -0.001 and (delta - forward * along).length_squared() < 0.0004


# The terminal packet already contains the host's hit point. If this copy led
# the collision, trim to it. With no receipt, retire the air quietly.
func end_wake(at: Vector3 = Vector3.INF) -> void:
	if not is_instance_valid(_trail): return
	if at.is_finite():
		if _on_ray(_wake_start, at, velocity):
			_trail.straight_leg(_wake_start, at, velocity.length())
		else:
			_trail.clear_history()
	_trail.finish(at.is_finite())
	_trail = null


func _exit_tree() -> void:
	end_wake()


func _face_flight() -> void:
	if not velocity.is_zero_approx():
		var aim := velocity.normalized()
		global_basis = Basis.looking_at(aim, Vector3.RIGHT if absf(aim.y) > 0.999 else Vector3.UP)


func _process(_delta: float) -> void:
	_draw_between(Engine.get_physics_interpolation_fraction())


func _draw_between(fraction: float) -> void:
	# The root is the simulated tip. Only its mesh moves between solved points;
	# no forward prediction, extra contact query, or transform on the wire.
	var offset := _draw_from * (1.0 - clampf(fraction, 0.0, 1.0))
	_skin.position = offset
	if _trail != null:
		_trail.straight_leg(_wake_start, _skin.global_position, velocity.length())
	if not hostile_visuals and _opening and is_instance_valid(_skin):
		# +Z is back along this leg. Width opens before length so the ember
		# is visible as it emerges, without a full-length tail behind the hand.
		var t := clampf((_wake_metres - offset.z) / WAKE_METRES, 0.0, 1.0)
		var width := lerpf(0.10, 1.0, smoothstep(0.0, 0.55, t))
		var length_scale := maxf(0.005, t)
		# ActionInk pages point down -Z; legacy and unperformed school sculptures use +Y.
		var uses_y := not _performed or StaffInk.is_legacy_flight(_school)
		_skin.scale = Vector3(width, length_scale, width) if uses_y else Vector3(width, width, length_scale)
		_opening = t < 1.0


func _physics_process(delta: float) -> void:
	Perf.begin("missile")
	_fly(delta)
	Perf.end()


func _fly(delta: float) -> void:
	if not flying or is_queued_for_deletion() or delta <= 0.0:
		return
	# Expiry isn't a contact. Only sweep the fraction the bolt is still alive.
	var remaining := minf(delta, maxf(0.0, 5.0 - age))
	age += delta
	# Staff rites are directed magic, not thrown shafts. The swept segment
	# is the same ray we aimed; travel time still comes from the rite's speed.
	var draw_start := global_position
	var end := draw_start + velocity * remaining
	if visual_only or not mirror_school.is_empty():
		global_position = end
	else:
		var space := get_world_3d().direct_space_state
		var pending_at := Vector3.INF
		var pending_normal := Vector3.ZERO
		for _step in MAX_CONTACTS_PER_TICK:
			if remaining <= 0.0:
				break
			var hit := {}
			if lag_comp != null and lag_ticks > 0:
				var terrain_hit := {}
				var clipped_end := end
				if (hit_mask & 1) != 0:
					_query.from = global_position
					_query.to = end
					_query.collision_mask = 1
					terrain_hit = space.intersect_ray(_query)
					if not terrain_hit.is_empty():
						clipped_end = terrain_hit.position
				_query.from = global_position
				_query.to = clipped_end
				_query.collision_mask = hit_mask
				hit = space.intersect_ray(_query)
				if not hit.is_empty() and hit.collider != null \
						and (hit.collider.has_method("take_damage") or hit.collider.has_method("receive_melee")) \
						and lag_comp.refuses(int(hit.collider_id), lag_comp.latest_tick() - lag_ticks, global_position, clipped_end, 0.08):
					hit = {}
				var hist_end := clipped_end
				if not hit.is_empty() and hit.collider != null \
						and (hit.collider.has_method("take_damage") or hit.collider.has_method("receive_melee") \
						or hit.collider.has_method("receive_relic_hit") or hit.collider.has_method("receive_training_hit") \
						or hit.collider.has_method("is_shield")):
					hist_end = hit.position
				var hist := _lag_historical_hit(global_position, hist_end)
				if not hist.is_empty():
					hit = hist
				elif hit.is_empty() and not terrain_hit.is_empty():
					hit = terrain_hit
			else:
				_query.from = global_position
				_query.to = end
				_query.collision_mask = hit_mask
				hit = space.intersect_ray(_query)
			if hit.is_empty():
				global_position = end
				break
			# Report the previous mark before solving the next contact. If no
			# further body intervenes the last mark instead carries the exact
			# end-of-tick pose, where its mirror must resume next tick.
			if pending_at.is_finite():
				_contact(pending_at, pending_normal, 0.0)
			var length := global_position.distance_to(end)
			var fraction := clampf(global_position.distance_to(hit.position) / length,
				0.0, 1.0) if length > 0.0 else 0.0
			remaining *= 1.0 - fraction
			global_position = hit.position
			var leg := _handle_hit(hit)
			if leg == Leg.STOP:
				return
			pending_at = hit.position
			pending_normal = hit.normal
			draw_start = hit.position # The contact print is already visible.
			if leg == Leg.BOUNCE:
				_wake_start = draw_start
				_opening = true
				_face_flight()
				end = global_position + velocity * remaining
			# A pierce retains this sweep's endpoint. No unswept exit nudge:
			# even a thin wall touching the far side of a body owns its hit.
		if pending_at.is_finite():
			_contact(pending_at, pending_normal, 0.0)
	_draw_from = to_local(draw_start)
	if _opening:
		_wake_metres = _wake_start.distance_to(global_position)
	if age >= 5.0 or global_position.y < -30.0:
		hide()
		queue_free()


func _handle_hit(hit: Dictionary) -> Leg:
	var collider: Node3D = hit.collider
	var unit := not collider.has_method("is_shield") and (
		collider.has_method("take_damage") or collider.has_method("receive_melee"))
	var enemy_hit := unit and collider.has_method("take_damage")
	# Classify this solved hit before a victim's own hit reaction can remove it.
	# Normal alone is not enough: a head, board, or practice pell is not a floor.
	var floor_hit: bool = not unit and collider is StaticBody3D \
		and (collider.collision_layer & 1) != 0 and hit.normal.y >= 0.5 \
		and not collider.has_method("is_shield") and not collider.has_method("receive_training_hit") \
		and not collider.has_method("receive_relic_hit")
	var leg := Leg.STOP
	var defender := Shield.intercept(collider, velocity, source_id, shooter, hit.position) if authoritative_damage else null
	if defender != null:
		_victims[defender.get_instance_id()] = true # The blast can still reach other bodies.
		enemy_hit = false
	elif authoritative_damage and unit and not _victims.has(collider.get_instance_id()):
		var incoming := velocity
		var amount := damage
		var id := collider.get_instance_id()
		_victims[id] = true # The provider must not choose this body, either.
		if _try_bounce(collider, hit.position):
			leg = Leg.BOUNCE
		elif pierce > 0:
			pierce -= 1
			leg = Leg.PIERCE
		if leg != Leg.STOP or blast_radius <= 0.0 or collider.has_method("block_ranged"):
			_apply_direct(collider, hit.position, incoming, amount)
		else:
			_victims.erase(id) # This body belongs to the area, not a point hit.
	elif authoritative_damage and not unit and blast_radius <= 0.0:
		var factor: float = strike.factor(collider) if strike != null else 1.0
		if collider.has_method("receive_training_hit"):
			var fire := EmberEdge.projectile_fire(shooter, collider, damage) * factor
			collider.call("receive_training_hit", velocity, damage * factor + fire.y)
			if strike != null: strike.landed(collider, damage * factor + fire.y, hit.position)
			if fire.x > 0.0:
				shooter.ember_edge.splash(shooter, collider, hit.position, fire.x, fire.y)
			CombatReceipts.record_target_ping(source_id, hit.position)
		elif collider.has_method("receive_relic_hit"):
			collider.call("receive_relic_hit", damage * factor, source_id)
			if strike != null: strike.landed(collider, damage * factor, hit.position)
			CombatReceipts.record_target_ping(source_id, hit.position, collider.get("alive") == false)
	if leg != Leg.STOP:
		_excluded.append(hit.rid) # Not the body we're aiming at next.
		_query.exclude = _excluded
		impacted.emit(enemy_hit, hit.position)
		return leg
	flying = false
	hide()
	end_wake(hit.position)
	if authoritative_damage:
		impacted.emit(enemy_hit, hit.position)
		_contact(hit.position, hit.normal, blast_radius, floor_hit)
		if blast_radius > 0.0:
			detonated.emit(hit.position, velocity.normalized())
	queue_free()
	return Leg.STOP


## Fold to the next body instead of detonating. The spell keeps one projectile's
## worth of life and loses `bounce_scale` of its damage on each hop.
func _try_bounce(collider: Object, at: Vector3) -> bool:
	if bounces <= 0 or not bounce_provider.is_valid():
		return false
	var found: Variant = bounce_provider.call(at, _victims, 12.0)
	if not found is CollisionObject3D or not is_instance_valid(found):
		return false
	var target: CollisionObject3D = found
	if target == collider or _victims.has(target.get_instance_id()) or _excluded.has(target.get_rid()):
		return false
	var aim: Vector3 = target.get_aim_position() if target.has_method("get_aim_position") \
		else target.global_position + Vector3.UP * 1.1
	var direction := aim - at
	if not direction.is_finite() or direction.length_squared() <= 0.0001:
		return false
	bounces -= 1
	damage *= maxf(0.0, bounce_scale)
	velocity = direction.normalized() * maxf(velocity.length(), 12.0)
	return true


func _lag_historical_hit(from: Vector3, to: Vector3) -> Dictionary:
	if lag_comp == null or lag_ticks <= 0:
		return {}
	var frame: Dictionary = lag_comp.frame_for(lag_comp.latest_tick() - lag_ticks)
	if frame.is_empty():
		return {}
	var nodes: Array = frame.nodes
	var best_row := -1
	var best_t := INF
	for row in nodes.size():
		var candidate = nodes[row]
		if not is_instance_valid(candidate) or not candidate is CollisionObject3D:
			continue
		if candidate.get("alive") != true or candidate == shooter:
			continue
		if not (candidate.has_method("take_damage") or candidate.has_method("receive_melee")):
			continue
		if (lag_comp.row_layer(frame, row, candidate) & hit_mask) == 0:
			continue
		if _excluded.has(frame.rids[row]) or _victims.has(candidate.get_instance_id()):
			continue
		var t: float = lag_comp.segment_hit_t(frame, row, from, to, 0.08)
		if t >= 0.0 and t < best_t:
			best_t = t
			best_row = row
	if best_row < 0:
		return {}
	var candidate = nodes[best_row]
	var centre: Vector3 = frame.pos[best_row] + frame.offset[best_row]
	if not centre.is_finite():
		return {}
	var hit_point := Geometry3D.get_closest_point_to_segment(centre, from, to) if from != to else to
	var normal := -velocity.normalized() if velocity.length_squared() > 0.001 else Vector3.UP
	return {
		"collider": candidate,
		"collider_id": candidate.get_instance_id(),
		"rid": frame.rids[best_row],
		"position": hit_point,
		"normal": normal,
	}


func _apply_direct(unit: Node3D, at: Vector3, incoming: Vector3 = velocity, amount: float = damage) -> void:
	var direction := incoming.normalized()
	if is_instance_valid(shooter) and unit.has_method("note_attacker"):
		unit.note_attacker(shooter)
	if unit.has_method("note_impact"):
		unit.note_impact(ImpactRules.projectile_force(direction, ImpactRules.SPELL_STRENGTH))
	var before: Variant = unit.get("health")
	amount *= Elements.multiplier(unit, element, shooter)
	var fire := EmberEdge.projectile_fire(shooter, unit, amount)
	if strike != null:
		var factor: float = strike.factor(unit)
		amount *= factor
		fire *= factor
	amount += fire.y
	var defense := 0
	if unit.has_method("receive_melee") and not unit.has_method("block_ranged"):
		defense = int(unit.receive_melee(amount, source_id, attacker_position, false))
	else:
		Shield.damage_ranged(unit, amount, source_id, false, incoming)
	if defense != 0 or not is_instance_valid(unit):
		return
	var paid := amount if before == null else float(before) - float(unit.get("health"))
	if paid <= 0.0:
		return
	if strike != null: strike.landed(unit, paid, at)
	if is_instance_valid(source_rig):
		BloodFx.impact(source_rig, at, direction, paid, false)
	CombatReceipts.enrich_contact(unit, at, direction, "", "right", false, false,
		is_instance_valid(source_rig), source_id)
	EmberEdge.projectile_hit(shooter, unit, at, paid, amount, fire, on_hit, crit, proc_coeff)


## WarbandAbilities is a plain Node, not a spatial root. Leave the print in
## the nearest world-space ancestor so freeing the missile cannot erase it.
func _contact(at: Vector3, outward: Vector3, radius: float, terrain := false) -> void:
	if flying and _skin is StaffInk: _skin.shed_corona()
	var world := get_parent()
	while world != null and not world is Node3D:
		world = world.get_parent()
	contact_terrain = terrain
	if hostile_visuals:
		EnemyAbilityVfx.impact(world as Node3D, _school, at, outward, maxf(0.55, radius), 0, "pass" if flying else "impact")
	else:
		StaffInk.contact(world as Node3D, _school, at, outward, radius, flying, terrain, _performed)
	if ink_contact.has_connections():
		ink_contact.emit(at, outward, radius, flying, global_position, velocity)
