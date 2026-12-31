extends Node3D

signal impacted(enemy_hit: bool, impact_position: Vector3)
## The committed launch line for named skills and scoped training shafts.
signal special_launched
## Cosmetic terminal receipt. Bone-local TIP (not nock); never used for damage.
signal body_embedded(body: Node3D, bone: StringName, local_tip: Transform3D)
## Optical only: unlike impacted, also ends the wake of a confirmed guest seat.
signal flight_stopped
## Host-only solved surface receipt, including continuing pierces; never expiry.
signal ink_contact(at: Vector3, normal: Vector3, terrain: bool)

const Elements = preload("res://scripts/elements.gd")
const EmberEdge = preload("res://scripts/ember_edge.gd")
const Bow = preload("res://scripts/bow.gd")
const Shield = preload("res://scripts/shield.gd")
const BloodFx = preload("res://scripts/blood_fx.gd")
const Surface = preload("res://scripts/blood_surface.gd")
const Hitbox = preload("res://scripts/hitbox.gd")
const ImpactRules = preload("res://scripts/impact_rules.gd")
const SfxScript = preload("res://scripts/audio/sfx.gd")
const CombatReceipts = preload("res://scripts/warband/combat_receipts.gd")
const Perf = preload("res://scripts/perf_probe.gd")
const MobLod = preload("res://scripts/mob_lod.gd")
const ArrowPlumage = preload("res://scripts/vfx/arrow_plumage.gd")
const GRAVITY := Vector3(0.0, -4.0, 0.0)
const VISUAL_BLEND_SECONDS := 0.12
const STUCK_LIFETIME := 10.0 # Total age, including flight.
# Never tunnel through a crowd to finish a tick. Pathological clusters carry
# their remaining flight time forward, without aging or steering twice.
const MAX_CONTACTS_PER_TICK := 8
const MAX_LIVE_ARROWS := 48
static var _live_arrows: Array[Node3D] = []
var _pending_flight := 0.0
var velocity := Vector3.ZERO
var flying := true
var age := 0.0
var damage := 0.0
var strike
var element := Elements.PHYSICAL
var source_id := -1
var ability_id := ""
var ability_index := 0
var hostile_visuals := false
## The body that released this shaft. Mobs read it through `note_attacker` so
## a ranged hit from cover still names the archer.
var shooter: Node3D
var hit_mask := 1 | 2
var authoritative_damage := true
## True for a guest's Frame-0 locally predicted cosmetic shaft before the host's
## authoritative launch reconciles it. Stops visually on walls/mobs; zero damage.
var predicted_cosmetic := false
## Guest correlation sequence & peer echoed on authoritative launches for
## duplicate-free prediction adoption on the shooting client.
var shot_seq := 0
var shot_index := 0
var shooter_peer := 0
var pierce := 0
## The arena's own reading of this shaft. `crit` is whether the shot rolled one
## (damage is already multiplied by the shooter); `proc_coeff` is the profile's
## coefficient times the run's proc mods; `homing` is a turn rate and `bounces` a
## budget of fresh bodies. None of it is a campaign number, and a campaign shaft
## leaves all of it at the defaults below.
var crit := false
var proc_coeff := 1.0
## Force multiplier for the body it lands in (Heavy Caliber, a heavy profile):
## the corpse's fall and the gore spray read the same figure.
var impact_scale := 1.0
var homing := 0.0
## Corkscrew rate, radians a second, around the line it was loosed down. A bow's
## Spiral Shot writes it; a plain shaft leaves it at zero.
var spiral := 0.0
var _spiral_axis := Vector3.FORWARD
var homing_target: Node3D
var homing_provider: Callable = Callable()
var bounces := 0
## The share of its damage a shaft keeps on each hop.
var bounce_scale := 0.9
var bounce_provider: Callable = Callable()
## The damage a pierced body adds to the next one (`Piercing Wave`: +15% a body).
var pierce_growth := 0.0
## How hard the shaft falls: Fast Shot flattens it, Big Shot does not. One is the
## campaign's own arc.
var gravity_scale := 1.0
## `(impact_position) -> multiplier`, asked at the body it is about to land in.
## Danger Close and Eagle Eye are the only rows that need it: a row that reads the
## range cannot be priced at the string, only at the wound.
var damage_filter: Callable = Callable()
## `(target, position, damage, crit, proc_coeff)` on the authority, for the run's
## on-hit chain. Never called on a replica: a guest draws the flight, the host
## rolls the consequence.
var on_hit: Callable = Callable()
## Health a landed shaft pays the body that loosed it back, bound at launch off
## the bow's own row (`Archer.bow_heal_on_hit`). A wound for a wound: only the
## authority pays it, and a shaft that meets nothing pays nothing.
var heal_on_hit := 0.0
## Backward reconciliation for a shaft a client released: how far behind the
## host that peer was drawing, and the history to rewind targets to.
var lag_comp = null
var lag_ticks := 0
var _query := PhysicsRayQueryParameters3D.new()
var _exclude: Array[RID] = []
var _passed_units: Dictionary = {} # Instance IDs for providers; _exclude holds physics RIDs.
var _visual: Node3D
var bolt := false
var _shaft_length := Bow.ARROW_LENGTH
var _visual_start := Vector3.ZERO
var _spawn_position := Vector3.ZERO
var _visual_elapsed := VISUAL_BLEND_SECONDS
var _has_visual_start := false
var _streak: Node3D
var _flight_page: Node3D
var _page_start := Vector3.INF
var _page_span := 1.0
var _skill_core: MeshInstance3D
var _skill_spill: OmniLight3D
var _streak_world := Vector3.ZERO

func _ready() -> void:
	if is_instance_valid(shooter):
		var rig = shooter.get("rig")
		if is_instance_valid(rig) and rig.has_method("is_crossbow"):
			bolt = rig.is_crossbow()
	_shaft_length = Bow.CB_BOLT_LENGTH if bolt else Bow.ARROW_LENGTH
	_visual = Bow.create_bolt_visual() if bolt else Bow.create_arrow_visual()
	_visual.position.z = _shaft_length
	add_child(_visual)
	_query.collision_mask = hit_mask
	if not hostile_visuals:
		var kept: Array[Node3D] = []
		for a in _live_arrows:
			if is_instance_valid(a) and not a.is_queued_for_deletion():
				kept.append(a)
		var cap := 22 if MobLod.crowd_count >= 24 else MAX_LIVE_ARROWS
		while kept.size() >= cap:
			var oldest: Node3D = kept.pop_front()
			oldest.set("flying", false)
			oldest.queue_free()
		kept.append(self)
		_live_arrows = kept

func launch(origin: Vector3, direction: Vector3, speed: float, shot_damage: float, excluded: Array[RID], visual_start: Vector3 = Vector3.INF, pierce_count: int = 0) -> void:
	global_position = origin
	velocity = direction.normalized() * speed
	_spiral_axis = direction.normalized()
	damage = shot_damage
	pierce = maxi(pierce_count,0)
	_query.collision_mask = hit_mask
	_exclude = excluded.duplicate()
	_query.exclude = _exclude
	_face(direction)
	_spawn_position = origin
	_visual_start = visual_start
	_has_visual_start = visual_start.is_finite()
	_visual_elapsed = 0.0
	_place_visual()
	# Unlike _ready, launch is never called for a guest's contact-only seat.
	if ArrowPlumage.PALETTE.has(ability_id) and flying:
		if hostile_visuals:
			_skill_core = ArrowPlumage.hostile_flight(_visual, ability_id, ability_index)
			_skill_core.position = Vector3.FORWARD * _shaft_length
			_streak = ArrowPlumage.hostile_streak(get_parent(), ability_id, ability_index)
		else:
			var seat := Transform3D(Basis.IDENTITY, Vector3.FORWARD * _shaft_length)
			_flight_page = ArrowPlumage.ActionInk.mount(_visual, ability_id, "flight", seat, ability_index)
			if _flight_page != null:
				for piece in _flight_page.get_children():
					if piece is MeshInstance3D and piece.mesh != null:
						_page_span = maxf(_page_span, piece.mesh.get_aabb().end.z * global_basis.z.length())
				_page_start = _displayed_tip()
				_place_visual()
			_streak = ArrowPlumage.streak(get_parent(), ability_id, ability_index)
			if ability_index == 0:
				_skill_spill = ArrowPlumage.ActionInk.carried_light(_visual, _displayed_tip(), ArrowPlumage.tint(ability_id, 0), 1.55, 1.8)
		if _streak != null: _record_flight(_displayed_tip())
		flight_stopped.connect(_finish_streak, CONNECT_ONE_SHOT)
	# The bow lets go here, on every machine that owns an arrow: the live one on
	# the authority and the replica that draws the same shot on a guest.
	SfxScript.arrow(origin)
	if authoritative_damage and (not ability_id.is_empty() or has_meta(&"practice_epoch")):
		special_launched.emit()

func _record_flight(tip: Vector3) -> void:
	_streak_world = global_position
	_streak.sample(tip, age)

func _restart_wake(at: Vector3) -> void:
	if _streak == null and _skill_core == null and _flight_page == null: return
	_visual_elapsed = VISUAL_BLEND_SECONDS # The new leg no longer leaves the rest.
	if _flight_page != null: _page_start = at
	if _streak != null:
		_streak.clear_history()
		_record_flight(at)

func _finish_streak(linger := true) -> void:
	if is_instance_valid(_flight_page):
		_flight_page.hide()
		_flight_page.queue_free()
		_flight_page = null
	if is_instance_valid(_skill_core):
		_skill_core.hide()
		_skill_core.queue_free()
		_skill_core = null
	if is_instance_valid(_skill_spill):
		_skill_spill.hide()
		_skill_spill.queue_free()
		_skill_spill = null
	if is_instance_valid(_streak): _streak.finish(linger)
	_streak = null

func _exit_tree() -> void:
	_finish_streak(not flying) # Despawn, cap eviction or floor teardown is not a contact.

func _physics_process(delta: float) -> void:
	Perf.begin("missile")
	_fly(delta)
	Perf.end()

func _fly(delta: float) -> void:
	if flying and not authoritative_damage and (_streak != null or _skill_core != null or _flight_page != null):
		# A confirmed guest redirect may change the direction at precisely
		# our predicted point. Neither the old sleeve nor nock blend survives.
		if _streak_world.distance_squared_to(global_position) > 0.0001 or \
				(not velocity.is_zero_approx() and not (-global_basis.z.normalized()).is_equal_approx(velocity.normalized())):
			_restart_wake(global_position)
	age += delta
	_visual_elapsed = minf(_visual_elapsed + delta,VISUAL_BLEND_SECONDS)
	if not flying:
		set_physics_process(false)
		var rem := maxf(0.15, minf(3.0, STUCK_LIFETIME - age))
		var tr := get_tree()
		if tr != null:
			tr.create_timer(rem).timeout.connect(func() -> void:
				if is_instance_valid(self):
					queue_free())
		else:
			queue_free()
		return
	if homing > 0.0:
		_steer_homing(delta)
	if spiral != 0.0:
		velocity = velocity.rotated(_spiral_axis, spiral * delta)
	var fall := GRAVITY * maxf(gravity_scale, 0.0)
	var remaining := delta + _pending_flight
	_pending_flight = 0.0
	if not authoritative_damage and not predicted_cosmetic or hit_mask == 0:
		# A mirror integrates the host's course; it never judges a contact.
		global_position += velocity * remaining + fall * (0.5 * remaining * remaining)
		if _streak != null: _record_flight(_displayed_tip())
		velocity += fall * remaining
	elif predicted_cosmetic and not authoritative_damage:
		# Visual-only local predicted arrow: stops cleanly on walls/mobs with
		# zero gameplay damage, sound, blood, or authoritative callbacks.
		var from := global_position
		var next := from + velocity * remaining + fall * (0.5 * remaining * remaining)
		_query.from = from
		_query.to = next
		var hit := get_world_3d().direct_space_state.intersect_ray(_query) if from != next else {}
		if hit.is_empty():
			global_position = next
			if _streak != null: _record_flight(_displayed_tip())
			velocity += fall * remaining
		else:
			global_position = hit.position
			flying = false
			var collider: Object = hit.collider
			if collider != null and (collider.has_method("take_damage") or collider.has_method("receive_relic_hit")):
				visible = false
			_visual_elapsed = VISUAL_BLEND_SECONDS
			_place_visual()
			flight_stopped.emit()
	else:
		var contacts := 0
		while remaining > 0.0:
			var step := remaining
			# A chord across a vertical turnaround can have zero length despite
			# crossing a ceiling. Split just that sweep at its apex.
			if velocity.y > 0.0 and velocity.y + fall.y * step < 0.0:
				step = velocity.y / -fall.y
			var from := global_position
			var next := from + velocity * step + fall * (0.5 * step * step)
			var space := get_world_3d().direct_space_state
			var hit := {}
			if from != next:
				if lag_comp != null and lag_ticks > 0:
					var terrain_hit := {}
					var clipped_end := next
					if (hit_mask & 1) != 0:
						_query.from = from
						_query.to = next
						_query.collision_mask = 1
						terrain_hit = space.intersect_ray(_query)
						if not terrain_hit.is_empty():
							clipped_end = terrain_hit.position
					_query.from = from
					_query.to = clipped_end
					_query.collision_mask = hit_mask
					hit = space.intersect_ray(_query)
					if not hit.is_empty() and lag_comp.refuses(int(hit.collider_id),
							lag_comp.latest_tick() - lag_ticks, from, clipped_end, 0.02):
						hit = {}
					var hist_end := clipped_end
					if not hit.is_empty() and hit.collider != null \
							and (hit.collider.has_method("take_damage") or hit.collider.has_method("receive_relic_hit") \
							or hit.collider.has_method("receive_training_hit") or hit.collider.has_method("is_shield")):
						hist_end = hit.position
					var hist_elapsed := _lag_historical_hit(from, hist_end, step, fall)
					if hist_elapsed >= 0.0:
						if not flying or is_queued_for_deletion():
							return
						remaining = maxf(0.0, remaining - hist_elapsed)
						_face(velocity)
						_place_visual()
						contacts += 1
						if contacts >= MAX_CONTACTS_PER_TICK:
							_pending_flight = remaining
							break
						continue
					if hit.is_empty() and not terrain_hit.is_empty():
						hit = terrain_hit
				else:
					_query.from = from
					_query.to = next
					_query.collision_mask = hit_mask
					hit = space.intersect_ray(_query)
			if hit.is_empty():
				global_position = next
				if _streak != null: _record_flight(_displayed_tip())
				velocity += fall * step
				if step < remaining: velocity.y = 0.0 # Exactly the apex; no residual upward substep.
				remaining -= step
				continue
			var elapsed := _contact_time(from, next, hit.position, hit.normal, step, fall)
			velocity += fall * elapsed
			remaining -= elapsed
			_face(velocity)
			_handle_hit(hit)
			if not flying or is_queued_for_deletion(): return
			contacts += 1
			if contacts >= MAX_CONTACTS_PER_TICK:
				_pending_flight = remaining
				break
	_face(velocity)
	_place_visual()
	if age > 8.0 or global_position.y < -30.0:
		_finish_streak(false)
		queue_free()

# Solve the time to the swept contact plane under constant acceleration.
# Use the chord fraction for a start-inside hit (no normal) or a graze too
# ill-conditioned to invert. Neither path divides by the incoming speed.
func _contact_time(from: Vector3, to: Vector3, point: Vector3, normal: Vector3, step: float, fall: Vector3) -> float:
	var chord := to - from
	var offset := point - from
	var distance := offset.dot(normal)
	var speed := velocity.dot(normal)
	var acceleration := fall.dot(normal)
	if acceleration == 0.0 and absf(speed) > 0.000001:
		return clampf(distance / speed, 0.0, step)
	var disc := speed * speed + 2.0 * acceleration * distance
	if disc >= 0.0 and distance < 0.0:
		# Negative root: the shaft is entering the plane, not leaving it.
		var denom := speed - sqrt(disc)
		if denom < -0.000001:
			var time := 2.0 * distance / denom
			if time >= 0.0 and time <= step: return time
	return step * clampf(offset.dot(chord) / maxf(chord.length_squared(), 1.0e-20), 0.0, 1.0)

func _face(direction: Vector3) -> void:
	if direction.length_squared() < 1.0e-12: return # Keep the last facing at rest.
	var heading := direction.normalized()
	var up := Vector3.UP
	if absf(heading.y) > 0.99:
		up = global_basis.x.normalized().cross(heading)
		if up.length_squared() < 0.0001: up = Vector3.FORWARD
	global_basis = Basis.looking_at(heading, up).scaled_local(global_basis.get_scale())

func _handle_hit(hit: Dictionary) -> void:
	global_position = hit.position
	if ArrowPlumage.PALETTE.has(ability_id):
		var world := get_parent()
		while world != null and not world is Node3D: world = world.get_parent()
		var terrain: bool = hit.collider is CollisionObject3D and (hit.collider.collision_layer & 1) != 0
		if hostile_visuals:
			ArrowPlumage.hostile_contact(world as Node3D, ability_id, hit.position, hit.normal, terrain)
		else:
			ArrowPlumage.contact(world as Node3D, ability_id, hit.position, hit.normal, terrain)
		ink_contact.emit(hit.position, hit.normal, terrain)
	if _streak != null: _record_flight(hit.position)
	var collider: Object = hit.collider
	if collider.has_method("receive_training_hit"):
		# A pell catches even a piercing shaft. No body receipt, blood, heal,
		# proc, or kill. The stuck arrow keeps its normal expiry.
		flying = false
		if authoritative_damage:
			var base := _filtered(collider, hit.position)
			var fire := EmberEdge.projectile_fire(shooter, collider, base)
			if strike != null: fire *= strike.factor(collider)
			collider.call("receive_training_hit", velocity, base + fire.y)
			if strike != null: strike.landed(collider, base + fire.y, hit.position)
			if fire.x > 0.0:
				shooter.ember_edge.splash(shooter, collider, hit.position, fire.x, fire.y)
			CombatReceipts.record_target_ping(source_id, hit.position)
		var anchor: Node3D = collider.training_anchor(int(hit.shape))
		reparent(anchor, true)
		_visual_elapsed = VISUAL_BLEND_SECONDS
		_place_visual()
		# Seat the point in the padding (less deeply in the footing), but
		# keep the impact receipt at the swept contact, not inside the hull.
		_visual.global_position += velocity.normalized() * (0.04 if anchor == collider else 0.09)
		flight_stopped.emit()
		impacted.emit(false, hit.position)
		return
	if collider.has_method("receive_relic_hit"):
		if authoritative_damage:
			var amount := _filtered(collider, hit.position)
			collider.call("receive_relic_hit", amount, source_id)
			if strike != null: strike.landed(collider, amount, hit.position)
			CombatReceipts.record_target_ping(source_id, hit.position, collider.get("alive") == false)
		flying = false
		visible = false
		flight_stopped.emit()
		impacted.emit(false, hit.position)
		return
	var is_shield := collider.has_method("is_shield")
	var defender := Shield.intercept(collider, velocity, source_id, shooter, hit.position) if authoritative_damage else null
	if is_shield or defender != null:
		flying = false
		_visual_elapsed = VISUAL_BLEND_SECONDS
		_place_visual()
		if is_shield:
			reparent(collider as Node3D, true)
		else:
			hide() # The guard covered the body; no shaft in the wearer's skin.
		if defender == null: SfxScript.shaft_contact(hit.position, false, collider)
		flight_stopped.emit()
		impacted.emit(false, hit.position)
		return
	var damage_target: Object = collider.get_meta("ironwood_damage_target") if collider.has_meta("ironwood_damage_target") else null
	var hit_player := damage_target != null and is_instance_valid(damage_target) and damage_target.has_method("take_damage")
	var hit_enemy := collider.has_method("take_damage")
	# A relic's receipt above owns its knock; a refused lag hit stays silent.
	SfxScript.shaft_contact(hit.position, hit_player or hit_enemy)
	# A piercing shot punches through intact bodies before using any bounce.
	if hit_enemy and not hit_player and pierce > 0:
		var pierced_headshot: bool = Hitbox.is_headshot(collider as Node, hit.position)
		if authoritative_damage:
			_note_attacker(collider)
			_note_impact(collider)
			if pierced_headshot:
				_note_headshot(collider)
			_apply_body_hit(collider, hit.position, pierced_headshot)
		pierce -= 1
		# Piercing Wave pays the next body for every body already opened.
		damage *= 1.0 + maxf(pierce_growth, 0.0)
		_pass_body(hit)
		impacted.emit(true, hit.position)
		return
	flying = false
	# Damage reaction can recoil the skull or fold the body before take_damage
	# returns. Remember the surface actually crossed, in that bone's space.
	var rig := collider.get("rig") as Node3D if collider.has_meta("ironwood_player") else null
	var seat := Surface.shaft_seat(rig, hit.position, velocity) if is_instance_valid(rig) else {}
	var applied_hit := false
	var headshot := false
	if authoritative_damage:
		if hit_player:
			# The frontier controller owns the player's two-argument
			# take_damage; the bare CharacterBody has no damage method.
			damage_target.take_damage(damage)
			applied_hit = true
		elif hit_enemy:
			headshot = Hitbox.is_headshot(collider as Node, hit.position)
			_note_attacker(collider)
			_note_impact(collider)
			if headshot:
				_note_headshot(collider)
			applied_hit = _apply_body_hit(collider, hit.position, headshot)
	if applied_hit:
		if hit_player:
			BloodFx.impact(self, hit.position, velocity, damage, false)
		# A shaft that still has a bounce folded away leaves this body for
		# the next one instead of settling: it is one projectile with several
		# victims, not several projectiles.
		if hit_enemy and not hit_player and _try_bounce(hit):
			return
	_visual_elapsed = VISUAL_BLEND_SECONDS
	_place_visual()
	flight_stopped.emit()
	if collider.has_meta("ironwood_player") and collider is Node3D:
		visible = not seat.is_empty() and _mount_shaft(rig, seat.bone, seat.local_tip)
		if visible:
			BloodFx.stain_projectile(_visual, damage)
			if authoritative_damage: body_embedded.emit(collider, seat.bone, seat.local_tip)
	elif hit_enemy:
		visible = false
	impacted.emit(hit_enemy, hit.position)

## Reconcile a guest's Frame-0 predicted arrow with the host's authoritative
## launch: project only by one-way downlink transit (not full RTT), revive a
## close-range stopped prediction so pierces/ricochets/homing still render, and
## hand terminal/redirect control cleanly to the host.
func adopt_authoritative(origin: Vector3, heading: Vector3, speed: float,
		meta: Dictionary = {}, one_way_seconds: float = -1.0) -> void:
	predicted_cosmetic = false
	authoritative_damage = false
	hit_mask = 0
	if meta.has("g"):
		gravity_scale = float(meta.g)
	if meta.has("sc"):
		var s := float(meta.sc)
		if s > 0.05:
			scale = Vector3.ONE * s
	if meta.has("sp"):
		spiral = float(meta.sp)
	var dir := heading.normalized()
	if dir.length_squared() < 0.5:
		return
	var auth_vel := dir * speed
	var fall := GRAVITY * maxf(gravity_scale, 0.0)
	var t := clampf(one_way_seconds if one_way_seconds >= 0.0 else age * 0.5, 0.0, 0.22)
	var projected := origin + auth_vel * t + fall * (0.5 * t * t)
	var projected_vel := auth_vel + fall * t
	# Revive a close-range cosmetic stop so host pierces/ricochets/homing stay visible.
	var was_flying := flying
	flying = true
	visible = true
	if was_flying:
		_visual_start = _displayed_tip()
		_spawn_position = projected
		_has_visual_start = true
		_visual_elapsed = 0.0
	else:
		_has_visual_start = false
		_visual_elapsed = VISUAL_BLEND_SECONDS
	global_position = projected
	velocity = projected_vel
	_spiral_axis = dir
	_face(velocity)
	_place_visual()


## A mirror accepts a finished socket from the host. It neither measures skin
## nor queries physics, and cannot pay a wound or replay a launch sound.
func seat_mirrored(body: Node3D, bone: StringName, local_tip: Transform3D, seconds_left: float,
		stained_damage: float = 0.0) -> bool:
	if authoritative_damage or hit_mask != 0 or not is_instance_valid(body) or seconds_left <= 0.0:
		return false
	if not _mount_shaft(body.get("rig") as Node3D, bone, local_tip): return false
	flying = false
	age = STUCK_LIFETIME - clampf(seconds_left, 0.0, STUCK_LIFETIME)
	visible = true
	if stained_damage > 0.0:
		BloodFx.stain_projectile(_visual, stained_damage)
	flight_stopped.emit()
	return true

func _mount_shaft(rig: Node3D, bone: StringName, local_tip: Transform3D) -> bool:
	if not is_instance_valid(rig) or not local_tip.is_finite(): return false
	var sk := rig.get("skeleton") as Skeleton3D
	if not is_instance_valid(sk) or sk.find_bone(bone) < 0: return false
	# A stain owner can pool/free its own attachments independently of a
	# shaft's age or cap. The shaft owns this mount until it or its wearer goes.
	var mount := BoneAttachment3D.new()
	mount.bone_name = bone
	sk.add_child(mount)
	reparent(mount, false)
	transform = local_tip
	_visual_elapsed = VISUAL_BLEND_SECONDS
	_visual.transform = Transform3D(Basis.IDENTITY, Vector3.BACK * _shaft_length)
	tree_exiting.connect(mount.queue_free, CONNECT_ONE_SHOT)
	return true

## Turn the shaft toward the body the provider names. A homing shot re-acquires
## its target once its own is dead or was already pierced; the provider is the
## world's, because a projectile must not sweep the whole hostile list itself.
func _steer_homing(delta: float) -> void:
	if not is_instance_valid(homing_target) or _passed_units.has(homing_target.get_instance_id()):
		homing_target = null
		if homing_provider.is_valid():
			var found: Variant = homing_provider.call(global_position, _passed_units)
			if found is Node3D and is_instance_valid(found):
				homing_target = found
	if not is_instance_valid(homing_target):
		return
	var speed := velocity.length()
	if speed <= 0.01:
		return
	var wanted: Vector3 = ((homing_target as Node3D).global_position
		+ Vector3.UP * 1.15) - global_position
	if wanted.length_squared() <= 0.04:
		return
	var turn := clampf(homing * delta, 0.0, 1.0)
	velocity = velocity.lerp(wanted.normalized() * speed, turn)


## Fold away to another body inside the arena's 12 m ricochet reach. The arrow
## keeps one projectile's worth of life, loses a tenth of its damage per bounce
## and never returns to a body it has already opened.
func _try_bounce(hit: Dictionary) -> bool:
	if bounces <= 0 or not bounce_provider.is_valid():
		return false
	_pass_body(hit)
	var at: Vector3 = hit.position
	var found: Variant = bounce_provider.call(at, _passed_units, 12.0)
	if not is_instance_valid(found) or not (found is CollisionObject3D):
		return false
	var target := found as CollisionObject3D
	if target.is_queued_for_deletion() or _passed_units.has(target.get_instance_id()) or _exclude.has(target.get_rid()):
		return false
	var direction: Vector3 = (target.global_position + Vector3.UP * 1.1) - at
	if direction.length_squared() <= 0.0001:
		return false
	bounces -= 1
	# What a hop keeps of the blow. A campaign shaft keeps nine tenths of it; a
	# run's Ricochet names its own share at the engine (`HOP_SCALE`, 0.7).
	damage *= maxf(0.0, bounce_scale)
	flying = true
	velocity = direction.normalized() * maxf(velocity.length(), 12.0)
	_face(velocity)
	_restart_wake(at)
	homing_target = target
	impacted.emit(true, at)
	return true


# Start the next sweep exactly at the contact. A fixed escape nudge can
# cross a whole second target or thin wall for free. Overlapping fresh
# bodies must still be hittable even when the new ray starts inside them.
func _pass_body(hit: Dictionary) -> void:
	_passed_units[hit.collider_id] = true
	_exclude.append(hit.rid)
	_query.exclude = _exclude
	_query.hit_from_inside = true


## A paid receipt, before a bounce changes the shaft's damage. The shooter
## doesn't collect a hit (or its heal) from a corpse or an immune contact.
func _apply_body_hit(target: Object, at: Vector3, headshot: bool) -> bool:
	var amount := _filtered(target, at) * Elements.multiplier(target, element, shooter)
	var fire := EmberEdge.projectile_fire(shooter, target, amount)
	if strike != null: fire *= strike.factor(target)
	amount += fire.y
	var before: Variant = target.get("health")
	Shield.damage_ranged(target, amount, source_id, headshot, velocity)
	if not is_instance_valid(target):
		return false
	var paid := amount if before == null else float(before) - float(target.get("health"))
	if paid <= 0.0:
		return false
	if strike != null: strike.landed(target, paid, at)
	BloodFx.impact(self, at, velocity, paid, headshot)
	CombatReceipts.enrich_contact(target, at, velocity, "", "right", false, false, true, source_id)
	EmberEdge.projectile_hit(shooter, target, at, paid, amount, fire, on_hit, crit, proc_coeff)
	if not target.has_meta(&"admin_practice"):
		_pay_shooter()
	return true


## Health on hit: the bow that loosed this shaft pays its shooter back for the
## body it just opened. Only the authority pays - a replica draws the flight and
## none of its consequence - and a body that has no health of its own to mend
## (a mob, a fixture) is left alone rather than guessed at.
func _pay_shooter() -> void:
	if heal_on_hit <= 0.0 or not authoritative_damage:
		return
	if not is_instance_valid(shooter) or not shooter.has_method("heal_from_hit"):
		return
	shooter.heal_from_hit(heal_on_hit)


## The wound's own price: the shooter's range rows are asked here, at the point
## the shaft is about to open, and nowhere else.
func _filtered(target, at: Vector3) -> float:
	var amount := damage
	if strike != null: amount *= strike.factor(target)
	if damage_filter.is_valid(): amount *= maxf(0.0, float(damage_filter.call(at)))
	return maxf(0.0, amount)


## A body the shooter's frame put under this swept shaft, resolved nearest-first
## along `[from, to]` (already clipped to terrain so targets behind walls cannot
## be hit while moving targets in front of walls still connect). Returns elapsed
## substep seconds on a hit, or `-1.0` on a miss.
func _lag_historical_hit(from: Vector3, to: Vector3, step: float, fall: Vector3) -> float:
	var frame: Dictionary = lag_comp.frame_for(lag_comp.latest_tick() - lag_ticks)
	if frame.is_empty():
		return -1.0
	var nodes: Array = frame.nodes
	var best_row := -1
	var best_t := INF
	for row in nodes.size():
		var candidate = nodes[row]
		if not is_instance_valid(candidate) or not candidate is CollisionObject3D \
				or not candidate.has_method("take_damage"):
			continue
		if candidate.get("alive") != true or candidate == shooter:
			continue
		if (lag_comp.row_layer(frame, row, candidate) & hit_mask) == 0:
			continue
		if _exclude.has(frame.rids[row]) or _passed_units.has(candidate.get_instance_id()):
			continue
		var t: float = lag_comp.segment_hit_t(frame, row, from, to, 0.02)
		if t >= 0.0 and t < best_t:
			best_t = t
			best_row = row
	if best_row < 0:
		return -1.0
	var row := best_row
	var candidate = nodes[row]
	var point: Vector3 = frame.pos[row]
	if not point.is_finite():
		return -1.0
	var centre: Vector3 = point + frame.offset[row]
	var half := float(frame.axis[row])
	var axis_vec := Vector3.UP * half
	var hit_point := to
	if from != to:
		if half > 0.0001:
			var pair := Geometry3D.get_closest_points_between_segments(from, to,
				centre - axis_vec, centre + axis_vec)
			hit_point = pair[0]
		else:
			hit_point = Geometry3D.get_closest_point_to_segment(centre, from, to)
	var elapsed := _contact_time(from, to, hit_point, Vector3.ZERO, step, fall)
	velocity += fall * elapsed
	global_position = hit_point
	_face(velocity)
	if ArrowPlumage.PALETTE.has(ability_id):
		var world := get_parent()
		while world != null and not world is Node3D: world = world.get_parent()
		var outward := -velocity.normalized() if velocity.length_squared() > 0.001 else Vector3.UP
		if hostile_visuals:
			ArrowPlumage.hostile_contact(world as Node3D, ability_id, hit_point, outward, false)
		else:
			ArrowPlumage.contact(world as Node3D, ability_id, hit_point, outward, false)
		ink_contact.emit(hit_point, outward, false)
	if _streak != null: _record_flight(hit_point)
	var defender := Shield.intercept(candidate, velocity, source_id, shooter, hit_point) if authoritative_damage else null
	if defender != null:
		flying = false
		hide()
		flight_stopped.emit()
		impacted.emit(false, hit_point)
		return elapsed
	var head_at: Vector3 = lag_comp.historical_head_point(frame, row)
	var headshot := false
	if head_at.is_finite():
		headshot = hit_point.distance_to(head_at) <= 0.28
	else:
		var shifted_hit: Vector3 = hit_point + ((candidate as Node3D).global_position - point)
		headshot = Hitbox.is_headshot(candidate, shifted_hit)
	SfxScript.shaft_contact(hit_point, true)
	var fake_hit := {"collider": candidate, "collider_id": candidate.get_instance_id(),
		"rid": frame.rids[row], "position": hit_point}
	if pierce > 0:
		if authoritative_damage:
			_note_attacker(candidate)
			_note_impact(candidate)
			if headshot:
				_note_headshot(candidate)
			_apply_body_hit(candidate, hit_point, headshot)
		pierce -= 1
		damage *= 1.0 + maxf(pierce_growth, 0.0)
		_pass_body(fake_hit)
		impacted.emit(true, hit_point)
		return elapsed
	flying = false
	var applied_hit := false
	if authoritative_damage:
		_note_attacker(candidate)
		_note_impact(candidate)
		if headshot:
			_note_headshot(candidate)
		applied_hit = _apply_body_hit(candidate, hit_point, headshot)
	if applied_hit and _try_bounce(fake_hit):
		return elapsed
	_visual_elapsed = VISUAL_BLEND_SECONDS
	_place_visual()
	visible = false
	flight_stopped.emit()
	impacted.emit(true, hit_point)
	return elapsed


## Hands the shooter to a mob that implements `note_attacker` before the blow
## lands. Bodies that do not care (arena fighters, the player) are untouched.
func _note_attacker(collider: Object) -> void:
	if not is_instance_valid(shooter) or not is_instance_valid(collider):
		return
	if collider.has_method("note_attacker"):
		collider.note_attacker(shooter)


## The arrow's flight direction is the corpse's fall force.
func _note_impact(collider: Object) -> void:
	if collider != null and collider.has_method("note_impact"):
		collider.note_impact(ImpactRules.projectile_force(velocity) * impact_scale)


## A shaft that lands on the head names the headshot on the body before the blow
## lands, so a killing shot can take the head off with the arrow still in it.
## Bodies that do not care (the player, arena fighters) are untouched.
func _note_headshot(collider: Object) -> void:
	if is_instance_valid(collider) and collider.has_method("note_arrow_headshot"):
		collider.note_arrow_headshot(velocity, damage)

func _displayed_tip() -> Vector3:
	var tip := global_position
	if _has_visual_start and _visual_elapsed < VISUAL_BLEND_SECONDS:
		var blend := smoothstep(0.0,1.0,_visual_elapsed / VISUAL_BLEND_SECONDS)
		tip += (_visual_start - _spawn_position) * (1.0 - blend)
	return tip

func _place_visual() -> void:
	if not is_instance_valid(_visual):
		return
	var tip := _displayed_tip()
	# The root is the tip, even on the shorter quarrel.
	_visual.global_transform = Transform3D(global_basis,tip + global_basis.z * _shaft_length)
	_streak_world = global_position
	if _page_start.is_finite() and _flight_page != null:
		var travel := (tip - _page_start).dot(-global_basis.z.normalized())
		var t := clampf(travel / _page_span, 0.005, 1.0)
		var width := lerpf(0.16, 1.0, smoothstep(0.0, 0.45, t))
		_flight_page.scale = Vector3(width, width, t)
		if t >= 1.0: _page_start = Vector3.INF
