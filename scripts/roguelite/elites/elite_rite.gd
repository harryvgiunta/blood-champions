extends Node3D
## A rite is a committed place, not a second AI. The host chooses both endpoints;
## the guest paints those samples and cannot select targets or spend damage.
const SOURCE_ID := 95
# Book times choreograph the complete warning (lift, aim, light) and space
# out casts. Only the negative, pre-release part plays at this faster tempo.
const RankBody = preload("res://scripts/roguelite/elites/rank_body.gd")
const Blast = preload("res://scripts/roguelite/blood_spawn_blast.gd")
const Shield = preload("res://scripts/shield.gd")
const Fx = preload("res://scripts/vfx/mesh_vfx.gd")
const Stock = preload("res://scripts/vfx/mesh_vfx_materials.gd")
const Palette = preload("res://scripts/vfx/vfx_palette.gd")
const Ribbon = preload("res://scripts/vfx/flight_ribbon.gd")

class Stream extends Node3D:
	var layers: Array[GPUParticles3D] = []
	var wake: Ribbon.Streak
	var active := false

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
var _charge: Node3D
var _colour: Color
var _clip_normal := Vector3.ZERO

func _ready() -> void:
	_ray.collision_mask = 1
	_ray.hit_from_inside = true
	global_transform = Transform3D(Basis.IDENTITY, origin)
	_colour = Palette.colour(rite)
	_on_build()
	if age < 0.0:
		_charge = Fx.charge(self, origin + Vector3.UP, _colour, windup)
		Fx.seek(_charge, windup + age)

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
	Fx.retire(_charge)
	Fx.cast(self, origin + Vector3.UP, facing, _colour)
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
	_clip_normal = Vector3.ZERO
	if a.is_equal_approx(b): return a
	_ray.from = a
	_ray.to = b
	var hit := get_world_3d().direct_space_state.intersect_ray(_ray)
	_clip_normal = hit.get("normal", Vector3.ZERO)
	return hit.position if not hit.is_empty() else b

func hurt_disc(centre: Vector3, radius: float, amount: float, receipt: int, height := 1.9) -> void:
	for body: Node3D in targets():
		var delta: Vector3 = body.global_position - centre
		if absf(delta.y) <= height and Vector2(delta.x, delta.z).length_squared() <= radius * radius:
			hurt_body(body, amount, receipt, centre + Vector3.UP * 0.27)

func hurt_line(a: Vector3, b: Vector3, width: float, amount: float, receipt: int, directional := false) -> void:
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
			hurt_body(body, amount, receipt, closest, segment if directional else Vector3.ZERO)

func hurt_body(body: Node3D, amount: float, receipt: int, source: Vector3, incoming := Vector3.ZERO) -> void:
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
	if not incoming.is_zero_approx() and body.has_method("block_ranged") and body.block_ranged(incoming, SOURCE_ID, caster, at):
		return
	if body.has_method("note_attacker"): body.note_attacker(caster)
	Shield.damage_ranged(body, amount * power, SOURCE_ID, false, incoming)

# Presentation follows the committed clock, never damage receipts or authority.
func _impact_at(previous: float, now: float, beat: float, at: Vector3, radius := 0.65, terrain := true, normal := Vector3.UP) -> void:
	if previous < beat and now >= beat and now - beat < 1.2:
		var contact := Fx.impact(self, at, _colour, radius, normal, terrain)
		Fx.seek(contact, now - beat)

func _stream(at: Vector3) -> Node3D:
	var carrier := Stream.new()
	add_child(carrier)
	carrier.position = at - origin
	carrier.layers.append(Fx.particles(carrier, "sharp_splinter", _colour, {"amount": 4, "life": 0.32, "size": 0.075, "speed": 0.55, "spread": 35.0, "one_shot": false}))
	carrier.layers.append(Fx.particles(carrier, "diamond_ember", _colour, {"amount": 4, "life": 0.48, "size": 0.10, "speed": 0.28, "one_shot": false}))
	carrier.wake = Ribbon.Streak.new()
	carrier.wake.install(Stock.mesh("trail_tube"), Stock.material(_colour, Stock.TRAIL))
	carrier.add_child(carrier.wake)
	carrier.wake.open(_colour, _colour, Ribbon.Style.SPELL, 0, "bone_spear")
	return carrier

func _stream_pose(carrier: Node3D, at: Vector3, active: bool) -> void:
	carrier.position = at - origin
	var stream := carrier as Stream
	for emitter in stream.layers:
		emitter.emitting = active
	if active:
		stream.wake.sample(at, age)
	elif stream.active:
		stream.wake.clear_history()
	stream.active = active

func _stroke_basis(a: Vector3, b: Vector3, width: float) -> Basis:
	return Basis.looking_at(a.direction_to(b)).scaled_local(Vector3(width, width, a.distance_to(b)))

# Only boundary rails: no filled route strips that cover escape gaps.
func _rail(parent: Node3D, a: Vector3, b: Vector3) -> MeshInstance3D:
	return Fx.line(parent, a, b, _colour, 0.038)

func _lane(a: Vector3, b: Vector3, width: float, paint: Material, rounded := true) -> Node3D:
	var node := MultiMeshInstance3D.new()
	var copies := MultiMesh.new()
	copies.transform_format = MultiMesh.TRANSFORM_3D
	copies.mesh = Stock.mesh("elongated_streak")
	copies.instance_count = 18 if rounded else 4
	node.multimesh = copies
	node.material_override = paint
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	var along := (b-a).slide(Vector3.UP).normalized()
	# Put the rail's outer surface on the booked feet-space boundary.
	var side := along.cross(Vector3.UP) * maxf(0.01,width-0.038)
	_lane_segment(copies, 0, a-side, b-side)
	_lane_segment(copies, 1, a+side, b+side)
	if rounded:
		for end in 2:
			var point := a if end == 0 else b
			var outward := -along if end == 0 else along
			var last := point + side
			for i in range(1,9):
				var angle := PI * i / 8.0
				var next := point + side*cos(angle) + outward*(side.length()*sin(angle))
				_lane_segment(copies, 2 + end*8 + i-1, last, next)
				last = next
	else:
		_lane_segment(copies, 2, a-side, a+side)
		_lane_segment(copies, 3, b-side, b+side)
	return node

func _lane_segment(copies: MultiMesh, index: int, a: Vector3, b: Vector3) -> void:
	copies.set_instance_transform(index, Transform3D(_stroke_basis(a,b,0.85), (a+b)*0.5-origin))
