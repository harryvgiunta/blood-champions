extends RefCounted
## One channel (or its echo) owns five independent landings. The caster can
## change aim between launches, never the destination of a shell in flight.
const CHANNEL := 2.4
const SHOTS := 5
const INTERVAL := 0.55
const REACH := 40.0
const FLIGHT := 0.8
const HEIGHT := 6.0
const SEGMENTS := 24
const SHELL := 0.62
const BLAST := 3.5
const PATCH := 2.8
const BURN := 3.0
const BEAT := 0.5
const EPS := 0.000001

class Mortar:
	var at: Vector3
	var ground: Vector3
	var impact: float
	var next_burn := 0.0

var _released := 0
var _offset: Vector3
var _active: Array[Mortar] = []
var _sweep := PhysicsShapeQueryParameters3D.new()
var _down := PhysicsRayQueryParameters3D.new()


func begin(c) -> void:
	_offset = c.origin - c.actor.global_position
	var orb := SphereShape3D.new()
	orb.radius = SHELL
	_sweep.shape = orb
	_sweep.collision_mask = 1
	_down.collision_mask = 1
	_down.hit_from_inside = true


func step(c, _dt: float) -> bool:
	var now: float = c.elapsed + EPS
	while _released < SHOTS and now >= _released * INTERVAL:
		_launch(c, _released)
		_released += 1
	for i in range(_active.size() - 1, -1, -1):
		var shot := _active[i]
		if now < shot.impact:
			continue
		if shot.next_burn == 0.0:
			c.fx("impact", shot.at, Vector3.UP, BLAST, 0.42)
			c.blast(shot.at, BLAST, c.weapon_damage * (0.90 + 0.07 * c.bonus), "fire")
			if not shot.ground.is_finite():
				_active.remove_at(i)
				continue
			c.fx("ring", shot.ground, Vector3.UP, BLAST, 0.3)
			c.fx("storm", shot.ground, shot.ground, PATCH, BURN)
			shot.next_burn = shot.impact + BEAT
		# Reacquire occupants on the burn clock, without spawning more effects.
		var end := shot.impact + BURN
		while shot.next_burn <= minf(now, end + EPS):
			c.blast(shot.ground + Vector3.UP * SHELL, PATCH, c.weapon_damage * 0.13, "fire")
			shot.next_burn += BEAT
		if now >= end:
			_active.remove_at(i)
	return _released == SHOTS and _active.is_empty()


func _launch(c, index: int) -> void:
	var at: Vector3 = c.origin if index == 0 else c.actor.global_position + _offset
	var aim: Vector3 = c.aim_point if index == 0 else c.actor.combat.aim_point
	var space: PhysicsDirectSpaceState3D = c.get_world_3d().direct_space_state
	var to := at.move_toward(aim, REACH)
	var floor_at := _floor_below(space, to + Vector3.UP * 0.15)
	if floor_at.is_finite():
		to = at.move_toward(floor_at + Vector3.UP * SHELL, REACH)
	var shot := Mortar.new()
	var seconds := FLIGHT * _arc(space, at, to, shot)
	shot.impact = index * INTERVAL + seconds
	# Drop the patch from the actual contact, never through a roof or onto
	# the far side of the wall that stopped the shot.
	shot.ground = _floor_below(space, shot.at)
	_active.append(shot)
	if seconds > 0.0:
		c.fx("mortar", at, shot.at, SHELL, seconds)
		if shot.ground.is_finite():
			c.fx("tell", shot.ground, Vector3.UP, BLAST, seconds)


func _floor_below(space: PhysicsDirectSpaceState3D, at: Vector3) -> Vector3:
	_down.from = at
	_down.to = at - Vector3.UP * 12.0
	var hit := space.intersect_ray(_down)
	return hit.position if not hit.is_empty() and hit.normal.y > 0.35 else Vector3.INF


## Sweep only scenery at launch, so the warning and the one flight receipt
## agree on the clipped parabola. Live enemies are queried only at impact.
func _arc(space: PhysicsDirectSpaceState3D, at: Vector3, to: Vector3, shot: Mortar) -> float:
	shot.at = at
	_sweep.transform = Transform3D(Basis.IDENTITY, at)
	_sweep.motion = Vector3.ZERO
	# cast_motion ignores shapes already overlapping the launch sphere.
	if not space.intersect_shape(_sweep, 1).is_empty():
		return 0.0
	for i in SEGMENTS:
		var t := float(i + 1) / SEGMENTS
		var point := at.lerp(to, t) + Vector3.UP * (4.0 * t * (1.0 - t) * HEIGHT)
		_sweep.transform = Transform3D(Basis.IDENTITY, shot.at)
		_sweep.motion = point - shot.at
		var safe: float = space.cast_motion(_sweep)[0]
		if safe < 1.0:
			shot.at = shot.at.lerp(point, safe)
			return (i + safe) / SEGMENTS
		shot.at = point
	return 1.0
