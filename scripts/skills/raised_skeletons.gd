extends Node3D
## Owns one raised skeleton squad on either host (under SkillCast) or guest
## (under the caster's world parent). Reuses the Blood Clone combat loop via
## RaisedSkeleton and replicates compactly over the owner's body snapshot.

const Skeleton = preload("res://scripts/skills/raised_skeleton.gd")
const MinionImmolation = preload("res://scripts/skills/minion_immolation.gd")
const Wire = preload("res://scripts/skills/raised_skeletons_wire.gd")
const Feedback = preload("res://scripts/skills/skill_feedback.gd")

const KEY := &"raised_dead"
const RANGE := 22.0
const SCAN_INTERVAL := 0.2

var caster
var cast
var members: Array = []
var serial := 0
var left := 0.0
var _host := false
var _scan_left := 0.0
var _targets: Array[Node3D] = []
var _scores := PackedFloat32Array()
var _origins := PackedVector3Array()
var _query: PhysicsShapeQueryParameters3D
var _ray: PhysicsRayQueryParameters3D


static func deploy(skill_cast, bodies: Array[Node3D], lifetime: float) -> Node3D:
	var owner_body = skill_cast.actor
	if not is_instance_valid(owner_body) or bodies.is_empty():
		return null
	clear(owner_body)
	var crew = new()
	crew._host = true
	crew.cast = skill_cast
	crew.left = lifetime
	crew.serial = (int(owner_body.get_meta(&"raised_serial", 0)) + 1) & 0xffff
	owner_body.set_meta(&"raised_serial", crew.serial)
	var total: int = mini(bodies.size() * skill_cast.copies, Wire.MAX_COUNT)
	crew._mount(owner_body, skill_cast, total)
	crew._setup_queries()
	var minion_dmg_mult := 1.0 + maxf(-0.5, float(skill_cast.run.engine.stat("minion_damage_mult"))) if is_instance_valid(skill_cast.run) else 1.0
	var minion_life_mult := 1.0 + maxf(-0.5, float(skill_cast.run.engine.stat("minion_life_mult"))) if is_instance_valid(skill_cast.run) else 1.0
	var dmg_scale := (0.45 + 0.045 * float(skill_cast.bonus)) * minion_dmg_mult
	var hp := maxf(Skeleton.MAX_HEALTH, float(owner_body.max_health) * (0.75 + 0.06 * float(skill_cast.bonus))) * minion_life_mult
	var facing: Vector3 = -owner_body.rig.global_basis.z if is_instance_valid(owner_body.rig) else Vector3.FORWARD
	for i in total:
		var corpse := bodies[i % bodies.size()]
		var angle := TAU * float(i) / float(total)
		var flank := Vector3.RIGHT.rotated(Vector3.UP, angle) * 1.65
		var kit_idx := Skeleton.pick_kit(crew.serial, i)
		var pos := corpse.global_position
		if i >= bodies.size():
			# Duplicate copies spread cleanly beside the claimed corpse.
			pos += Vector3.RIGHT.rotated(Vector3.UP, angle) * 0.75
		var skel = crew._spawn_member(i, pos, facing, kit_idx, hp, dmg_scale, flank)
		if is_instance_valid(skill_cast.world) and is_instance_valid(skill_cast.world.abilities):
			skill_cast.world.abilities.bind_skeleton(skel)
		Feedback.emit(skill_cast.get_parent(), "raise_dead", "impact", pos + Vector3.UP * 0.5, Vector3.UP, 0.85, 0.4)
	return crew


func _mount(actor, parent: Node, count: int) -> void:
	caster = actor
	caster.set_meta(KEY, self)
	if not caster.tree_exiting.is_connected(_dismiss):
		caster.tree_exiting.connect(_dismiss)
	members.resize(count)
	top_level = true
	parent.add_child(self)
	global_transform = Transform3D.IDENTITY


func _setup_queries() -> void:
	_targets.resize(members.size())
	_scores.resize(members.size())
	_origins.resize(members.size())
	_ray = PhysicsRayQueryParameters3D.new()
	_ray.collision_mask = 1
	_ray.hit_from_inside = true
	var sphere := SphereShape3D.new()
	sphere.radius = RANGE
	_query = PhysicsShapeQueryParameters3D.new()
	_query.collision_mask = 2
	_query.shape = sphere


func _spawn_member(i: int, at: Vector3, facing: Vector3, kit_idx: int, hp: float,
		dmg_scale: float, flank: Vector3):
	var skel := Skeleton.new()
	members[i] = skel
	add_child(skel)
	skel.configure(i, kit_idx, serial, _host, caster, self, hp, dmg_scale, flank)
	skel.spawn_at(at, facing)
	skel.set_time_left(left)
	if _host:
		MinionImmolation.sync(skel, caster)
	skel.died.connect(_drop.bind(i).unbind(1))
	return skel


func _process(delta: float) -> void:
	if _host:
		return
	left = maxf(0.0, left - delta)
	for skel in members:
		if skel != null and is_instance_valid(skel) and skel.alive:
			skel.set_time_left(left)


## Stepped directly by Necromancy.step(c, dt) so SkillCast owns lifetime and
## deterministic tests stepping only SkillCast also drive every skeleton.
func step_crew(delta: float) -> bool:
	if not _host:
		return false
	left -= delta
	if left <= 0.000001 or not is_instance_valid(caster) or not caster.alive or caster.downed:
		_dismiss()
		return true
	_scan_left -= delta
	if _scan_left <= 0.0:
		_scan_left = SCAN_INTERVAL
		_scan()
	var any_alive := false
	for i in members.size():
		var skel = members[i]
		if skel == null:
			continue
		if not is_instance_valid(skel) or not skel.alive:
			members[i] = null
			continue
		any_alive = true
		skel.set_time_left(left)
		skel.set_target(_targets[i])
		skel.step(delta)
	if not any_alive:
		_dismiss()
		return true
	return false


func deal_damage(victim: Node3D, base_damage: float, element: String) -> float:
	if cast == null or not is_instance_valid(cast):
		return 0.0
	return float(cast.hit(victim, base_damage, element))


func power_scale() -> float:
	if cast == null or not is_instance_valid(cast):
		return 1.0
	return float(cast._power)


func enemies_near(at: Vector3, radius: float) -> Array[Node3D]:
	if cast == null or not is_instance_valid(cast):
		return []
	return cast.enemies(at, radius)


func _scan() -> void:
	if cast == null or not is_instance_valid(cast):
		return
	_targets.fill(null)
	_scores.fill(INF)
	var active_count := 0
	for i in members.size():
		var skel = members[i]
		if skel != null and is_instance_valid(skel) and skel.alive:
			_origins[i] = skel.get_aim_position()
			active_count += 1
	if active_count == 0:
		return
	var pool: Array = []
	if is_instance_valid(cast.run) and is_instance_valid(cast.run.director) and cast.run.director.has_method("live_mobs"):
		pool = cast.run.director.live_mobs()
	if pool.is_empty() and _query != null:
		var origin: Vector3 = caster.global_position if is_instance_valid(caster) else global_position
		_query.transform = Transform3D(Basis.IDENTITY, origin)
		for hit in get_world_3d().direct_space_state.intersect_shape(_query, 256):
			pool.append(hit.collider)
	var range_sq := RANGE * RANGE
	for raw_u in pool:
		var unit := raw_u as Node3D
		if unit == null or not cast.can_hit(unit):
			continue
		var at: Vector3 = cast.center(unit)
		var penalty := range_sq if unit.has_method("receive_training_hit") else 0.0
		for i in members.size():
			var skel = members[i]
			if skel == null or not is_instance_valid(skel) or not skel.alive:
				continue
			var d := _origins[i].distance_squared_to(at)
			if d <= range_sq and d + penalty < _scores[i]:
				_scores[i] = d + penalty
				_targets[i] = unit
	for i in members.size():
		if _targets[i] != null and not _clear_line(_origins[i], cast.center(_targets[i])):
			_targets[i] = null


func _clear_line(a: Vector3, b: Vector3) -> bool:
	_ray.from = a
	_ray.to = b
	return get_world_3d().direct_space_state.intersect_ray(_ray).is_empty()


func _drop(i: int) -> void:
	var skel = members[i]
	members[i] = null
	if is_instance_valid(skel) and not _host:
		skel.queue_free()
	var any_live := false
	for entry in members:
		if entry != null and is_instance_valid(entry) and entry.alive:
			any_live = true
			break
	if not any_live:
		_dismiss()


func _dismiss() -> void:
	if is_queued_for_deletion():
		return
	for i in members.size():
		var skel = members[i]
		members[i] = null
		if is_instance_valid(skel):
			if _host and skel.alive:
				skel.dismiss()
			elif not _host:
				skel.queue_free()
	_detach()
	queue_free()


func _detach() -> void:
	if is_instance_valid(caster) and caster.has_meta(KEY) and caster.get_meta(KEY) == self:
		caster.remove_meta(KEY)


func _exit_tree() -> void:
	_detach()


static func tag(skel) -> int:
	var crew = skel.get_parent()
	return (crew.serial << 4) | crew.members.find(skel)


static func mirror(actor, ticket: int):
	if not is_instance_valid(actor) or not actor.has_meta(KEY):
		return null
	var crew = actor.get_meta(KEY)
	var i := ticket & 15
	if crew.serial != (ticket >> 4) or i >= crew.members.size():
		return null
	return crew.members[i]


static func clear(actor) -> void:
	if is_instance_valid(actor) and actor.has_meta(KEY):
		actor.get_meta(KEY)._dismiss()


static func _active_crew(actor):
	if not is_instance_valid(actor) or not actor.has_meta(KEY):
		return null
	var crew = actor.get_meta(KEY)
	if not is_instance_valid(crew) or crew.is_queued_for_deletion():
		return null
	if crew._host and (not is_instance_valid(crew.cast) or crew.cast.is_queued_for_deletion()):
		return null
	return crew


static func time_left(actor) -> float:
	var crew = _active_crew(actor)
	return float(crew.left) if crew != null else 0.0


static func pack(actor) -> Variant:
	if not is_instance_valid(actor) or not actor.authoritative:
		return null
	var crew = _active_crew(actor)
	if crew == null:
		return null
	var data := Wire.encode(crew)
	return data if not data.is_empty() else null


static func receive(actor, payload: Variant, _tick: int) -> void:
	if actor.authoritative or actor.is_boy:
		return
	if not Wire.valid(payload) or not actor.alive or actor.downed or actor.floor_pending:
		clear(actor)
		return
	var crew = actor.get_meta(KEY) if actor.has_meta(KEY) else null
	var generation: int = payload.decode_u16(0)
	if crew == null or crew.serial != generation:
		clear(actor)
		crew = new()
		crew.serial = generation
		crew._mount(actor, actor.get_parent(), Wire.MAX_COUNT)
	Wire.decode(crew, payload)
