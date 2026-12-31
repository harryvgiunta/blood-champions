extends Node3D
## The Ember Staff's held ray: a beam of fire down the live crosshair that burns
## every body its line crosses for as long as the cast holds.
##
## `WarbandAbilities` spawns one on the `beam` cue and this node owns the rest:
## the line is re-read from the staff head and the crosshair every frame (the
## body turns while the ray is held), the beam stops at terrain, and the damage
## is paid on a fixed tick so a body in the line loses the authored DPS rather
## than one number whose size depends on the frame rate.
##
## The guest draws a separate line from the replicated staff and aim. That path
## shares the terrain clip and engraving, but has no combat or wound tick.

const StaffInk = preload("res://scripts/staff_ink.gd")
const Infernal = preload("res://scripts/vfx/schools/infernal_rites.gd")
const Stamina = preload("res://scripts/stamina.gd")
const Sfx = preload("res://scripts/audio/sfx.gd")
const BASE_RADIUS := 0.55
const CHANNEL_STAMINA_PER_SECOND := 215.0
const CHANNEL_MAX_SECONDS := 60.0
const CHANNEL_MIN_STAMINA := 35.0

## The body that owns the cast, the combat that resolves its blows and the rig
## the ray leaves from. All three are kept because the line is live, not baked.
var caster
var combat
var rig
## A stagger or death interrupts the owning cast and ends its beam.
var ability_id := "fire_ray"
## Damage a body inside the beam loses each second. The tick pays its share.
var damage_per_second := 0.0
var strike
## The whole cast, in seconds; `tick_seconds` is the cadence the damage is paid on.
var seconds := 1.2
var tick_seconds := 0.2
## How far the ray reaches, and how far off the line a body still counts as in it.
var reach := 16.0
var radius := BASE_RADIUS
var stagger := 0.0
## Maximum targets pierced per beam tick (0 = uncapped default).
var max_victims := 0
## Continuous hold-to-channel mode: lasts while key is held & stamina remains.
var channel_mode := false
var channel_stamina_per_sec := CHANNEL_STAMINA_PER_SECOND
var _channel_audio_clock := 0.0

## The line as it stands this frame, exposed for the scene and its regression.
var beam_origin := Vector3.ZERO
var beam_direction := Vector3.FORWARD
var beam_length := 0.0
var beam_hit := Vector3.ZERO
var _touches_wall := false
var _wall_normal := Vector3.UP
var _burn_age := 0.0
var _wall_age := 0.0
var _mirror := false
var _aim_sample := Vector3.ZERO
var _mirror_aim := Vector3.ZERO

var _left := 0.0
var _dealt := 0.0
var _tick_clock := 0.0
var _stopped := false
var _solved := false
var _opened := false
var interrupted := false # Authoritative end reason, carried by the beam end receipt.
var _excluded: Array[RID] = []
var _ray := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.UP, 1)
var _ink: MeshInstance3D
var _wall_ink: MeshInstance3D
var _ember_light: OmniLight3D
## A mob owns no `AbilityRunner` and no `Combat`: these two providers let a cast
## outside the player's kit drive the same ray. `hold` answers whether the ray
## may keep burning; `wound` applies one tick. A player's ray leaves both empty
## and reads its runner and its combat instead.
var _hold_source := Callable()
var _wound_source := Callable()
## A cast frozen on the line it was loosed down. The player's ray follows the
## crosshair; a mob's is a spell in the world, and stepping out of it is the
## answer - so its origin and direction no longer move with the caster.
var _locked := false
var _locked_origin := Vector3.ZERO
var _locked_direction := Vector3.FORWARD


func _ready() -> void:
	_ray.hit_from_inside = true
	_ink = Infernal.ray(self) if _locked else StaffInk.ray(self)
	set_process(not _locked) # The hostile ray has its own optical treatment.


func _process(delta: float) -> void:
	if not _ink.visible and not _touches_wall:
		return # No ink or hot mark before the first solved line.
	if _touches_wall:
		(_wall_ink as StaffInk).set_ray_heat(_burn_age, _wall_age)
		_wall_age += delta
	_burn_age += delta
	if is_instance_valid(_ember_light):
		_ember_light.light_energy = 2.75 + 0.42 * sin(12.5 * _burn_age) + 0.24 * sin(19.7 * _burn_age)


## Hand the ray its body and its numbers. Called once, after `add_child`, so
## `_ready` has already built the art.
func launch(owner_actor, owner_combat, owner_rig, dps: float, life: float,
		tick: float, beam_reach: float, beam_radius: float,
		beam_stagger: float = 0.0, beam_max_victims: int = 0) -> void:
	caster = owner_actor
	combat = owner_combat
	rig = owner_rig
	damage_per_second = maxf(dps, 0.0)
	seconds = maxf(life, 0.05)
	tick_seconds = maxf(tick, 0.05)
	reach = maxf(beam_reach, 0.5)
	radius = maxf(beam_radius, 0.05)
	stagger = maxf(beam_stagger, 0.0)
	max_victims = maxi(0, beam_max_victims)
	# The first tick is paid on the first frame: a beam that waits a fifth of a
	# second to hurt reads as a wind-up it does not have.
	_tick_clock = tick_seconds
	_left = seconds
	_excluded.clear()
	if is_instance_valid(caster) and caster is CollisionObject3D:
		_excluded.append(caster.get_rid())
	_ray.exclude = _excluded
	if not _locked:
		_solve_line()
		_draw() # Publish the real muzzle for the opening flash; no damage until a tick.


## Echoes use the same optical solve but don't replay the performed opening.
## All its pieces, including the floor brace, belong to this cast on each peer.
func open_ink(at: Vector3, direction: Vector3) -> void:
	if _locked or _stopped or _opened or not _solved: return
	_opened = true
	StaffInk.release(self, rig, ability_id, at, direction)
	_ember_light = StaffInk.ActionInk.carried_light(self, beam_origin, Color("ff9349"), 2.7, 2.75)


## Do not wait for an ability snapshot (or advance the replica's runner).
## The opening supplies aim; subsequent snapshots already carry every turn.
func launch_mirror(actor, aim: Vector3, life: float, beam_reach: float,
		beam_radius: float) -> void:
	_mirror = true
	caster = actor
	rig = actor.rig
	_left = life
	reach = beam_reach
	radius = beam_radius
	_aim_sample = actor.combat.aim_point
	_mirror_aim = aim
	if actor is CollisionObject3D:
		_excluded.append(actor.get_rid())
	_ray.exclude = _excluded
	_solve_line()
	_draw()


## Hand a non-player caster its two answers. Both are optional: the player's
## path is the runner and `Combat.ability_beam`, below.
func set_hold_source(source: Callable) -> void:
	_hold_source = source


## `wound(origin, direction, length, radius, damage)` applies one tick's share.
func set_wound_source(source: Callable) -> void:
	_wound_source = source


## Enable continuous hold-to-channel mode draining heavy stamina per second.
func set_channel_mode(drain_per_sec: float = CHANNEL_STAMINA_PER_SECOND) -> void:
	channel_mode = true
	channel_stamina_per_sec = maxf(25.0, drain_per_sec)
	seconds = CHANNEL_MAX_SECONDS
	_left = CHANNEL_MAX_SECONDS
	_channel_audio_clock = 0.0


## Freeze the ray's line where it was loosed, so a mob that keeps walking or
## turning leaves the fire exactly where the player learned to step out of it.
func lock_line(origin: Vector3, direction: Vector3) -> void:
	if direction.length_squared() < 0.0001:
		return
	_locked = true
	_locked_origin = origin
	_locked_direction = direction.normalized()


func _physics_process(delta: float) -> void:
	if _stopped:
		return
	if _mirror:
		_left -= delta
		if _left <= 0.0 or not is_instance_valid(caster) or not is_instance_valid(rig):
			_stop(_left > 0.0)
			return
		_solve_line(delta)
		_draw()
		return
	if not _held():
		_stop()
		return
	if channel_mode and is_instance_valid(caster) and caster.get("stamina") != null:
		var drain: float = Stamina.cost(caster, channel_stamina_per_sec * maxf(delta, 0.0), true)
		if float(caster.stamina) < drain:
			caster.stamina = 0.0
			_stop(false)
			return
		caster.stamina = maxf(0.0, float(caster.stamina) - drain)
		_channel_audio_clock += maxf(delta, 0.0)
		if _channel_audio_clock >= 1.15:
			_channel_audio_clock -= 1.15
			Sfx.play("ray", beam_origin)
	_solve_line()
	_draw()
	_left = maxf(0.0, _left - maxf(delta, 0.0))
	_tick_clock += maxf(delta, 0.0)
	while _tick_clock >= tick_seconds:
		_tick_clock -= tick_seconds
		var step := tick_seconds if channel_mode else minf(tick_seconds, seconds - _dealt)
		if step <= 0.0001:
			break
		_dealt += step
		if _wound_source.is_valid():
			_wound_source.call(beam_origin, beam_direction, beam_length, radius,
				damage_per_second * step)
		elif combat != null and is_instance_valid(combat) \
				and combat.has_method("ability_beam"):
			combat.ability_beam(beam_origin, beam_direction, beam_length,
				radius, damage_per_second * step, stagger, strike, max_victims)
	if is_zero_approx(_left):
		_stop(false)


## The cast is still the live one: a staggered, dead or swapped body has already
## dropped it, and so has the runner at the end of its clock.
func _held() -> bool:
	if caster == null or not is_instance_valid(caster):
		return false
	if _hold_source.is_valid():
		return bool(_hold_source.call())
	if rig == null or not is_instance_valid(rig):
		return false
	if combat == null or not is_instance_valid(combat):
		return false
	if caster.get("alive") == false:
		return false
	var runner = caster.get("ability")
	if runner == null or not is_instance_valid(runner):
		return false
	return bool(runner.active) and str(runner.active_id) == ability_id


## Where the ray starts, where it points, and how far it runs before the world
## stops it. The aim is read live: a beam follows the crosshair the way the
## staff head does, and a wall is a wall on every tick rather than at the press.
func _solve_line(delta: float = 0.0) -> void:
	var origin := Vector3.ZERO
	var direction := Vector3.ZERO
	if _locked:
		origin = _locked_origin
		direction = _locked_direction
	else:
		if is_instance_valid(rig) and rig.has_method("cast_origin"):
			origin = rig.cast_origin()
		elif is_instance_valid(rig) and rig is Node3D:
			origin = (rig as Node3D).global_position + Vector3.UP * 1.2
		if _mirror:
			var sample: Vector3 = caster.combat.aim_point
			if not sample.is_equal_approx(_aim_sample):
				_mirror_aim = sample
				_aim_sample = sample
			direction = _mirror_aim - origin
		elif combat != null and is_instance_valid(combat):
			direction = combat.aim_point - origin
		if direction.length_squared() < 0.0001:
			direction = -rig.global_basis.z if is_instance_valid(rig) \
				else Vector3.FORWARD
		direction = direction.normalized()
		if _mirror and _ink.visible and delta > 0.0 and not (is_instance_valid(caster) and caster.get("live_aim_predicted") == true):
			direction = beam_direction.slerp(direction, 1.0 - exp(-24.0 * delta)).normalized()
		# A staff head can already be on the far side of thin cover. Test the
		# socket's approach first; only the last exposed sliver reaches the wall.
		if is_instance_valid(caster) and caster.has_method("get_aim_position"):
			var chest: Vector3 = caster.get_aim_position()
			var arm := origin - chest
			var span := arm.length()
			if span > 0.001:
				_cast_segment(chest, arm / span, span)
				if _touches_wall:
					beam_origin = beam_hit.move_toward(chest, 0.02)
					beam_length = beam_origin.distance_to(beam_hit)
					return
	_cast_segment(origin, direction, reach)


## One solved segment supplies both the visible endpoints and the wound tick.
func _cast_segment(origin: Vector3, direction: Vector3, span: float) -> void:
	beam_origin = origin
	beam_direction = direction
	beam_length = span
	beam_hit = origin + direction * span
	_touches_wall = false
	_ray.from = origin
	_ray.to = beam_hit
	var hit := get_world_3d().direct_space_state.intersect_ray(_ray)
	if not hit.is_empty():
		_touches_wall = true
		_wall_normal = hit.normal if not (hit.normal as Vector3).is_zero_approx() else -direction
		beam_hit = hit.position
		beam_length = origin.distance_to(beam_hit)


# --- presentation ----------------------------------------------------------

## Stretch the unit-length engraving between the same endpoints the tick uses.
## Nothing spawns at maximum range: an unobstructed ray ends in open air.
func _draw() -> void:
	_solved = true
	if not _locked:
		# The opening page rides this *unit* live muzzle, not a stretched
		# beam or yesterday's snapshot aim. Its brace uses the actual rig.
		var facing := Basis.looking_at(beam_direction, Vector3.RIGHT if absf(beam_direction.y) > 0.999 else Vector3.UP)
		global_transform = Transform3D(facing, beam_origin)
	_ink.visible = beam_length > 0.0001
	if _ink.visible:
		var thickness := radius / BASE_RADIUS
		if _locked:
			# Hostile infernal geometry is native +Y, not a player performance.
			var frame := StaffInk.axis(beam_direction).scaled_local(Vector3(thickness, beam_length, thickness))
			_ink.global_transform = Transform3D(frame, beam_origin)
		else:
			# Offline ray is normalized from z=0 to -1. Only its longitudinal
			# axis pays the solved length; its cross section stays in metres.
			_ink.transform = Transform3D(Basis.from_scale(Vector3(thickness, thickness, beam_length)), Vector3.ZERO)
	if _touches_wall:
		var first_contact := _wall_ink == null
		if _wall_ink == null:
			_wall_ink = Infernal.ray_contact(self) if _locked else StaffInk.ray_contact(self)
		var contact := StaffInk.axis(_wall_normal).scaled(Vector3.ONE * (radius / BASE_RADIUS))
		_wall_ink.global_transform = Transform3D(contact, beam_hit)
		_wall_ink.visible = true
		if first_contact and not _locked:
			# The wall fitting owns the light. A free ray hides it, just like
			# the weld: full length in empty air is never a contact point.
			StaffInk.ActionInk.carried_light(_wall_ink, beam_hit + _wall_normal * 0.16, Color("ffac57"), 2.6, 2.8)
	else:
		_wall_age = 0.0
		if _wall_ink != null:
			_wall_ink.visible = false


func _stop(was_interrupted := true) -> void:
	if _stopped:
		return
	_stopped = true
	interrupted = was_interrupted
	set_process(false)
	set_physics_process(false)
	if _opened and interrupted:
		# One world-fixed remnant, at the last exposed muzzle even if the
		# performer turned or was interrupted between physics frames.
		var world := get_parent()
		while world != null and not world is Node3D:
			world = world.get_parent()
		if world is Node3D and not world.is_queued_for_deletion():
			StaffInk.ActionInk.beat(world, self, ability_id,
				"interrupt", 0, beam_direction, beam_origin + beam_direction, beam_origin)
	hide()
	queue_free()
