extends Node3D
## One book-selected, catalog-backed spell. The field owns this root, including
## its tell, real combat effect, flight ribbon and impact tail.
signal stage(event: Dictionary)
signal finished

const Rules = preload("res://scripts/ability_rules.gd")
const Projectile = preload("res://scripts/spell_projectile.gd")
const Fire = preload("res://scripts/warband/demon_fire.gd")
const Ray = preload("res://scripts/fire_ray.gd")
const EnemyInk = preload("res://scripts/vfx/enemy_ability_vfx.gd")
const Fx = preload("res://scripts/vfx/mesh_vfx.gd")
const Palette = preload("res://scripts/vfx/vfx_palette.gd")
const Sfx = preload("res://scripts/audio/sfx.gd")
const IDS: Array[String] = ["fireball", "bone_spear", "cinder_lance", "grave_bloom", "fire_ray", "ember_rain"]
const IMPACT_TAIL := 1.2
const FLIGHT_LIFE := 5.0

## Keep the native swept flight, pierce budgets, shield intercept and victim
## accounting. Only membership and the hostile damage interface differ.
class PartyProjectile extends Projectile:
	var spell_owner: Node3D

	func _handle_hit(hit: Dictionary) -> Leg:
		var collider: Node3D = hit.collider
		var body: Node3D = collider.get("bearer") if collider.has_method("is_shield") else collider
		var terrain: bool = collider is StaticBody3D and (collider.collision_layer & 1) != 0 \
			and not collider.has_method("take_damage") and not collider.has_method("receive_training_hit") \
			and not collider.has_method("receive_relic_hit") and not collider.has_method("is_shield")
		if not terrain and not spell_owner.accepts(body):
			_excluded.append(hit.rid)
			_query.exclude = _excluded
			return Leg.PIERCE
		return super._handle_hit(hit)

	func _apply_direct(unit: Node3D, _at: Vector3, incoming: Vector3 = velocity, amount: float = damage) -> void:
		if spell_owner.accepts(unit):
			Fire.wound(unit, amount, shooter, incoming)

var tail := false
var spell_id: String:
	get: return str(_packet.get("spell", ""))
var replica: bool:
	get: return _replica
var _caster: Node3D
var _packet: Dictionary = {}
var _row: Dictionary = {}
var _effect: Node3D
var _tell: Node3D
var _replica := false
var _begun := false
var _released := false
var _terminal := false
var _revision := 0
var _left := -1.0
var _contact_normal := Vector3.UP


static func row(id: String, power: float, size: float) -> Dictionary:
	if not IDS.has(id):
		return {}
	var result: Dictionary
	if id in ["fire_ray", "ember_rain"]:
		result = Fire.spell(id)
		result.damage = float(result.damage) * power
	else:
		result = (Rules.by_id(id).effect as Dictionary).duplicate(true)
		result["shape"] = "projectile"
		result["kind"] = result.projectile
		result["damage"] = 10.0 * float(result.damage_scale) * power
		result["range"] = 22.0
		result["duration"] = FLIGHT_LIFE
	result["size"] = size
	result.radius = float(result.radius) * size
	result["windup"] = 0.5
	return result


static func eligible(distance: float, has_ground: bool) -> Array[String]:
	var choices: Array[String] = []
	for id in IDS:
		var reach := float(Fire.SPELLS[id].range) if id in ["fire_ray", "ember_rain"] else 22.0
		if distance <= reach and (id != "ember_rain" or has_ground):
			choices.append(id)
	return choices


func configure(caster: Node3D, packet: Dictionary) -> void:
	_caster = caster
	_packet = packet.duplicate(true)
	_row = _packet.row
	_packet["book"] = true
	_packet["revision"] = 0


func begin() -> void:
	if _begun or _terminal or not _held():
		return
	_begun = true
	if str(_row.shape) == "hazard":
		var target: Vector3 = _packet.target
		var query := PhysicsRayQueryParameters3D.create(target + Vector3.UP * 0.5, target + Vector3.DOWN * 80.0, 1)
		var ground := get_world_3d().direct_space_state.intersect_ray(query)
		if ground.is_empty():
			cancel()
			return
		_packet.target = ground.position
	if str(_row.shape) == "beam":
		_solve_warning()
	_draw_tell(0.0)
	_emit("begin")


func release(origin: Vector3) -> void:
	if not _begun or _released or _terminal:
		return
	if not _held():
		cancel()
		return
	_released = true
	_clear_tell()
	_packet.origin = origin
	_packet.at = origin
	var direction := origin.direction_to(_packet.target)
	if direction.is_zero_approx():
		direction = _packet.get("forward", Vector3.FORWARD)
	_packet.forward = direction
	match str(_row.shape):
		"projectile":
			_launch_projectile(origin, direction, false)
			Sfx.rite(str(_packet.spell), "cast", origin, true)
		"beam":
			_effect = Fire.ray(self, _caster, origin, direction, _row)
			_effect.set_hold_source(_held)
			_effect.set_wound_source(_beam_tick)
			_effect._solve_line()
			_effect._draw()
			_packet["length"] = _effect.beam_length
			_packet["wall"] = _effect._touches_wall
			_packet["normal"] = _effect._wall_normal
		"hazard":
			_packet.at = _packet.target
			_effect = Fire.ember_rain(self, _packet.target, _row, _burn)
	if is_instance_valid(_effect):
		_effect.tree_exiting.connect(_effect_ended)
	_emit("release")


func accepts(body: Node3D) -> bool:
	return _held() and is_instance_valid(body) and body != _caster and body.get("alive") != false \
		and body.get("downed") != true and Fire.bodies(_caster).has(body)


func _held() -> bool:
	return not _replica and not _terminal and _caster_active()


func _caster_active() -> bool:
	return is_instance_valid(_caster) and not _caster.is_queued_for_deletion() \
		and _caster.get("alive") != false and _caster.get("replica") != true \
		and _caster.get("resting") != true and _caster.get("dormant") != true


func _launch_projectile(origin: Vector3, direction: Vector3, visual: bool) -> void:
	var shot = Projectile.new() if visual else PartyProjectile.new()
	shot.kind = str(_row.kind)
	shot.performance_id = str(_packet.spell)
	shot.hostile_visuals = true
	shot.shooter = _caster
	shot.source_id = int(_caster.fire_damage_source()) if is_instance_valid(_caster) and _caster.has_method("fire_damage_source") else Fire.DAMAGE_SOURCE
	var excluded: Array[RID] = []
	if _caster is CollisionObject3D:
		excluded.append(_caster.get_rid())
	if not visual:
		shot.spell_owner = self
		shot.ink_contact.connect(_contact)
		shot.detonated.connect(_blast)
	add_child(shot)
	_effect = shot
	shot.launch(origin, direction, float(_row.speed), float(_row.damage), excluded,
		1 | 4 | 8, not visual, origin, float(_row.radius), int(_row.pierce), visual)
	shot._skin.scale = Vector3.ONE * float(_row.size)


func _beam_tick(origin: Vector3, direction: Vector3, length: float, radius: float, damage: float) -> void:
	if _held():
		Fire.line_scorch(_caster, origin, direction, length, radius, damage, true)


func _burn(at: Vector3, definition: Dictionary) -> void:
	_area(at, definition, Vector3.ZERO, {})


func _blast(at: Vector3, direction: Vector3) -> void:
	_area(at, _row, direction, _effect._victims)


func _area(at: Vector3, definition: Dictionary, incoming: Vector3, victims: Dictionary) -> void:
	if not _held():
		return
	var surface := at + (_contact_normal * 0.04 if str(definition.shape) == "projectile" else Vector3.UP * 0.12)
	for victim in Fire.bodies(_caster):
		if not accepts(victim) or victims.has(victim.get_instance_id()):
			continue
		if not Fire.inside(victim.global_position, at, float(definition.radius)):
			continue
		var aim: Vector3 = victim.get_aim_position() if victim.has_method("get_aim_position") else victim.global_position + Vector3.UP * 0.75
		if not Fire.cover_clips(_caster, surface, aim):
			Fire.wound(victim, float(definition.damage), _caster, incoming)


func _contact(at: Vector3, normal: Vector3, radius: float, continues: bool, resume: Vector3, outgoing: Vector3) -> void:
	_revision += 1
	_contact_normal = normal
	var event := _receipt("contact")
	event.merge({"at": at, "normal": normal, "radius": radius, "continues": continues,
		"resume": resume, "velocity": outgoing, "terrain": _effect.contact_terrain,
		"flight_age": _effect.age, "revision": _revision}, true)
	# The native projectile has already painted this impact on our root.
	tail = not continues
	stage.emit(event)
	Sfx.rite(str(_packet.spell), "pass" if continues else "impact", at, true)


func _effect_ended() -> void:
	if _terminal or _replica or is_queued_for_deletion():
		return
	_terminal = true
	_emit("end")
	if tail:
		_left = IMPACT_TAIL
	else:
		_finish()


func cancel() -> void:
	if is_queued_for_deletion():
		return
	_terminal = true
	if not _replica:
		_emit("cancel")
	process_mode = Node.PROCESS_MODE_DISABLED
	hide()
	_finish()


func _finish() -> void:
	finished.emit()
	queue_free()


func _physics_process(delta: float) -> void:
	if not _replica and not _caster_active():
		cancel()
		return
	if _left >= 0.0:
		_left -= delta
		if _left <= 0.0:
			_finish()


func _receipt(cue: String) -> Dictionary:
	var event := _packet.duplicate(true)
	event.cue = cue
	return event


func _emit(cue: String) -> void:
	stage.emit(_receipt(cue))


func _clear_tell() -> void:
	if is_instance_valid(_tell):
		_tell.hide()
		_tell.queue_free()
	_tell = null


func _solve_warning() -> void:
	var origin: Vector3 = _packet.origin
	var direction := origin.direction_to(_packet.target)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * float(_row.range), 1)
	query.hit_from_inside = true
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	_packet["length"] = origin.distance_to(hit.position) if not hit.is_empty() else float(_row.range)


func _draw_tell(age: float) -> void:
	_tell = Node3D.new()
	_tell.name = "GrimoireSpellTell"
	add_child(_tell)
	var origin: Vector3 = _packet.origin
	var target: Vector3 = _packet.target
	var colour := Palette.colour(str(_packet.spell))
	var seconds := float(_row.windup)
	Fx.charge(_tell, origin, colour, seconds)
	match str(_row.shape):
		"hazard":
			Fx.ground(_tell, Transform3D(Basis.IDENTITY, target + Vector3.UP * 0.055), float(_row.radius), colour, seconds)
		"beam":
			var end := origin + origin.direction_to(target) * float(_packet.get("length", _row.range))
			Fx.line(_tell, origin, end, colour, float(_row.radius) * 0.18, seconds)
		"projectile":
			Fx.line(_tell, origin, origin.move_toward(target, 2.0 * float(_row.size)), colour, 0.07 * float(_row.size), seconds)
	Fx.seek(_tell, age)


## Runtime load avoids a preload cycle with InfernalMirror's book dispatcher.
static func mirror(parent: Node3D, event: Dictionary, age: float) -> Node3D:
	var definition: Dictionary = event.row
	var cue := str(event.cue)
	var remaining := float(definition.windup) - age if cue == "begin" else float(definition.duration) - age
	if cue == "contact":
		remaining = (FLIGHT_LIFE - float(event.flight_age) if bool(event.continues) else IMPACT_TAIL) - age
	elif str(definition.shape) == "hazard" and cue == "release":
		remaining += Fire.Patch.FADE
	if remaining <= 0.0 or cue in ["end", "cancel"]:
		return null
	var node = load("res://scripts/grimoire_spell.gd").new()
	node._replica = true
	node.configure(null, event)
	parent.add_child(node)
	node._left = remaining
	if cue == "begin":
		node._draw_tell(age)
	elif cue == "contact":
		node.apply_contact(event, age)
	else:
		var presenter = load("res://scripts/roguelite/infernal_mirror.gd")
		match str(definition.shape):
			"projectile":
				node._launch_projectile(event.origin, event.forward, true)
				node._effect.age = age
				node._effect.resume_flight(event.origin + event.forward * float(definition.speed) * age,
					event.forward * float(definition.speed))
			"beam":
				node._effect = presenter._ray(node, event.origin, event.forward, definition, age, event)
			"hazard":
				node._effect = presenter._patch(node, event.at, definition, age)
	return node


func apply_contact(event: Dictionary, age: float) -> void:
	if not _replica:
		return
	_clear_tell()
	_packet = event.duplicate(true)
	_row = _packet.row
	var continues := bool(event.continues)
	tail = not continues
	_left = (FLIGHT_LIFE - float(event.flight_age) if continues else IMPACT_TAIL) - age
	if _left <= 0.0:
		if is_instance_valid(_effect):
			_effect.set_physics_process(false)
			_effect.hide()
		_finish()
		return
	if age < IMPACT_TAIL:
		var print_root := Node3D.new()
		add_child(print_root)
		EnemyInk.impact(print_root, str(event.spell), event.at, event.normal,
			maxf(0.55, float(event.radius)), 0, "pass" if continues else "impact")
		Fx.seek(print_root, age)
		Fx.expire(print_root, IMPACT_TAIL - age)
	if continues:
		if not is_instance_valid(_effect) or _effect.is_queued_for_deletion():
			_launch_projectile(event.resume, event.velocity, true)
		_effect.age = float(event.flight_age) + age
		_effect.resume_flight(event.resume + event.velocity * age, event.velocity, event.at)
	else:
		if is_instance_valid(_effect):
			_effect.set_physics_process(false)
			_effect.end_wake(event.at)
			_effect.hide()
			_effect.queue_free()
		_effect = null
