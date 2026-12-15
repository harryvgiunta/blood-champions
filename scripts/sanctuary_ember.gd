extends Node3D
## An ember rises nearly vertically, then falls under gravity. Yaw alone
## seeks, at a fixed angular speed: the player can cross its turning circle.
## Replicas extrapolate the latest bearing but never steer or resolve a hit.
signal finished
const Fx := preload("res://scripts/vfx/mesh_vfx.gd")
const Sfx := preload("res://scripts/audio/sfx.gd")
const Fire := preload("res://scripts/warband/demon_fire.gd")
const MobSenses := preload("res://scripts/mob_senses.gd")
const ID := "sanctuary_ember"
const RISE := 0.6
const LIFT := 3.25
const SPEED := 7.8
const TURN := deg_to_rad(22.0)
const LIFE := 3.6
const COLOUR := Color("ff7616")

var caster: CharacterBody3D
var quarry: CharacterBody3D
var heading := 0.0
var elapsed := 0.0
var _serial := 0
var _damage := 0.0
var _speed := SPEED
var _summit := 0.0
var _fall := 0.0
var _floor_y := 0.0
var _revision := 0
var _sent_heading := 0.0
var _next_update := RISE
var _query := PhysicsRayQueryParameters3D.new()
var _shadow: Node3D

func launch(owner_body: CharacterBody3D, target: CharacterBody3D, from: Vector3, side: float,
		serial: int, damage: float, floor_y: float) -> void:
	caster = owner_body
	quarry = target
	_serial = serial
	_damage = damage
	_floor_y = floor_y
	_summit = from.y + LIFT
	var offset := target.global_position - from
	offset.y = 0.0
	heading = atan2(-offset.x, -offset.z) + side * 0.16
	# Ease from rest into forward travel over the rise. At the crown the
	# coal has travelled half a rise's worth at cruising speed.
	_speed = clampf(offset.length() / 1.25, 2.6, SPEED)
	var descent := clampf(offset.length() / _speed - RISE * 0.5, 0.95, 2.25)
	_fall = (_summit - floor_y - 0.85) / (descent * descent)
	_query.collision_mask = 1 | 4
	_mount(caster, from)
	_send("release")

func _mount(parent: Node3D, at: Vector3) -> void:
	name = "SeekingEmber"
	top_level = true
	parent.add_child(self)
	global_position = at
	Fx.flight(self, COLOUR).scale = Vector3.ONE * 0.53
	_shadow = Fx.ground(self, Transform3D(Basis.IDENTITY, at), 0.49, COLOUR)
	_shadow.visible = false

func _send(cue: String) -> void:
	_sent_heading = heading
	_revision += 1
	caster.fire_stage.emit({"spell": ID, "cast": _serial, "cue": cue, "at": global_position,
		"revision": _revision, "elapsed": elapsed, "yaw": heading, "speed": _speed,
		"floor": _floor_y, "summit": _summit, "fall": _fall})

static func mirror(parent: Node3D, event: Dictionary, age: float) -> Node3D:
	var shot = load("res://scripts/sanctuary_ember.gd").new()
	shot._mount(parent, event.at)
	shot.apply_receipt(event, age)
	return shot

func apply_receipt(event: Dictionary, age: float) -> void:
	global_position = event.at
	elapsed = event.elapsed
	heading = event.yaw
	_speed = event.speed
	_summit = event.summit
	_fall = event.fall
	_floor_y = event.floor
	_advance(age)
	if elapsed >= LIFE or global_position.y < _floor_y: finish()

func _physics_process(delta: float) -> void:
	if is_queued_for_deletion(): return
	if caster == null:
		_advance(delta)
		if elapsed >= LIFE or global_position.y < _floor_y: finish()
		return
	if not caster.alive or caster.is_queued_for_deletion():
		finish()
		return
	var before := global_position
	if elapsed >= RISE and MobSenses.can_target(quarry) and caster._is_hostile(quarry):
		var offset := quarry.global_position - before
		if offset.x * offset.x + offset.z * offset.z > 0.01:
			heading = rotate_toward(heading, atan2(-offset.x, -offset.z), TURN * delta)
	_advance(delta)
	_query.from = before
	_query.to = global_position
	var hit := get_world_3d().direct_space_state.intersect_ray(_query)
	if not hit.is_empty() or elapsed >= LIFE:
		if not hit.is_empty():
			global_position = hit.position
			impact(caster.get_parent(), global_position)
		_send("end" if not hit.is_empty() else "cancel")
		finish()
		var victim := hit.get("collider") as CharacterBody3D
		if victim != null and caster.targets.has(victim) and caster._is_hostile(victim):
			Fire.wound(victim, _damage, caster, before.direction_to(global_position))
	elif elapsed >= _next_update and absf(angle_difference(_sent_heading, heading)) >= 0.045:
		# The arc is analytic. Send corrections for real turns only, not a
		# stream of reliable position packets for every coal in the sky.
		_next_update = elapsed + 0.25
		_send("contact")

static func _travel_time(t: float) -> float:
	return t * t / (2.0 * RISE) if t < RISE else t - RISE * 0.5

func _advance(delta: float) -> void:
	var travel := _speed * (_travel_time(elapsed + delta) - _travel_time(elapsed))
	elapsed += delta
	var point := global_position + Vector3.FORWARD.rotated(Vector3.UP, heading) * travel
	var t := elapsed - RISE
	point.y = _summit - t * t * (LIFT / (RISE * RISE) if t < 0.0 else _fall)
	global_position = point
	_shadow.visible = t >= 0.0
	if _shadow.visible: _shadow.global_position = Vector3(point.x, _floor_y + 0.045, point.z)

static func impact(parent: Node3D, at: Vector3) -> void:
	Fx.impact(parent, at, COLOUR, 0.65)
	Sfx.rite("fireball", "impact", at)

func finish() -> void:
	if is_queued_for_deletion(): return
	finished.emit()
	Fx.retire(self)
