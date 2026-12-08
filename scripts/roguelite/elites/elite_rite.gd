extends Node3D
## A rite is a committed place, not a second AI. The host chooses both endpoints;
## the guest paints those samples and cannot select targets or spend damage.
const SOURCE_ID := 95
# Book times choreograph the complete warning (lift, aim, light) and space
# out casts. Only the negative, pre-release part plays at this faster tempo.
const RankBody = preload("res://scripts/roguelite/elites/rank_body.gd")
const Blast = preload("res://scripts/roguelite/blood_spawn_blast.gd")

var rite := ""
var origin := Vector3.ZERO
var target := Vector3.ZERO
var facing := Vector3.FORWARD
var seed_value := 0
var authored_windup := 1.0
var windup: float:
	get: return authored_windup * RankBody.WINDUP_SCALE
var duration := 1.0
var age := 0.0
var mirror := false
var caster: Node3D
var director
var power := 1.0
var serial := 0
var released := false
var quarry: Node3D
var _receipts: Dictionary = {}
var _targets_tick := -1
var _targets: Array = []
var _ray := PhysicsRayQueryParameters3D.new()

func _ready() -> void:
	_ray.collision_mask = 1
	_ray.hit_from_inside = true
	global_transform = Transform3D(Basis.IDENTITY, origin)
	_on_build()

func _on_build() -> void: pass
func _on_release() -> void: pass
func _on_step(_previous: float, _now: float) -> void: pass

func _effect_time(seconds: float) -> float:
	return seconds / RankBody.WINDUP_SCALE if seconds < 0.0 else seconds

func sample(now: float) -> void:
	var previous := age
	age = clampf(now, -windup, duration)
	_on_step(_effect_time(previous), _effect_time(age))

func release(fixed_target: Vector3) -> void:
	if released: return
	target = fixed_target
	released = true
	var previous := age
	age = 0.0
	_on_release()
	_on_step(_effect_time(previous), 0.0)

func targets() -> Array:
	if mirror or not released or is_queued_for_deletion() or not is_instance_valid(director) \
		or not director.rites_open() or not is_instance_valid(caster) or not caster.get("alive"):
		return []
	var tick := Engine.get_physics_frames()
	if tick != _targets_tick:
		_targets_tick = tick
		_targets = director._standing_bodies()
	return _targets

func floor_at(at: Vector3) -> Vector3:
	# Start near the room floor, not above the vault (or the roof becomes the floor).
	var stage: Node3D = director.stage
	var plan := at
	if stage.has_method("floor_point"):
		var p := stage.to_local(at)
		plan = stage.floor_point(Vector2(p.x, p.z))
	_ray.from = plan + Vector3.UP * 1.2
	_ray.to = plan - Vector3.UP * 1.8
	var hit := get_world_3d().direct_space_state.intersect_ray(_ray)
	return hit.position if not hit.is_empty() and hit.normal.y > 0.45 else plan

func clip_end(a: Vector3, b: Vector3) -> Vector3:
	if a.is_equal_approx(b): return a
	_ray.from = a
	_ray.to = b
	var hit := get_world_3d().direct_space_state.intersect_ray(_ray)
	return hit.position if not hit.is_empty() else b

func hurt_disc(centre: Vector3, radius: float, amount: float, receipt: int, height := 1.9) -> void:
	for body: Node3D in targets():
		var delta: Vector3 = body.global_position - centre
		if absf(delta.y) <= height and Vector2(delta.x, delta.z).length_squared() <= radius * radius:
			hurt_body(body, amount, receipt, centre + Vector3.UP * 0.27)

func hurt_line(a: Vector3, b: Vector3, width: float, amount: float, receipt: int) -> void:
	if mirror or not released: return
	var segment := b - a
	var denom := maxf(1e-8, segment.length_squared())
	for body: Node3D in targets():
		# Torso capsule instead of an infinite column: high-flying missiles can
		# pass over your head; a low blade needn't intersect your chin to wound.
		var feet := body.global_position
		var torso := feet + Vector3.UP * 0.90
		var t := clampf((torso - a).dot(segment) / denom, 0.0, 1.0)
		var closest := a + t * segment
		torso.y = clampf(closest.y, feet.y + 0.24, feet.y + 1.48)
		t = clampf((torso - a).dot(segment) / denom, 0.0, 1.0)
		closest = a + t * segment
		if closest.distance_squared_to(torso) <= pow(width + 0.25, 2):
			hurt_body(body, amount, receipt, closest)

func hurt_body(body: Node3D, amount: float, receipt: int, source: Vector3) -> void:
	if mirror or not released or not director.rites_open() or is_queued_for_deletion() \
		or not Blast.living(body) or not is_instance_valid(caster) or caster.get("alive") != true \
		or amount <= 0.0 or not targets().has(body):
		return
	var victims: Dictionary = _receipts.get(receipt, {})
	if victims.has(body): return
	var at := Blast.aim_of(body)
	if clip_end(source, at).distance_squared_to(at) > 0.001: return
	victims[body] = true
	_receipts[receipt] = victims
	if body.has_method("note_attacker"): body.note_attacker(caster)
	body.take_damage(amount * power, SOURCE_ID, false)
