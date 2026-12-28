extends Node3D
## One floor-owned formation. Members are ordinary combat bodies but are never
## seated, registered with a run, or given a player's inventory or input stream.
const Rules = preload("res://scripts/skills/skill_rules.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const SeatLoadout = preload("res://scripts/seat_loadout.gd")
const Wire = preload("res://scripts/skills/the_boys_wire.gd")
const KEY := &"the_boys"
const GROUP := &"skill_boys"
const ID := "the_boys"
const LIFE := 8.0
const ATTACK_RATE := 2.0
const RANGE := 24.0
const SCAN_INTERVAL := 0.18

var caster
var members: Array = [] # Stable formation indices, including holes after a death.
var serial := 0
var left := LIFE
var _targets: Array = []
var _scores := PackedFloat32Array()
var _origins := PackedVector3Array()
var _scan_left := 0.0
var _query: PhysicsShapeQueryParameters3D
var _ray: PhysicsRayQueryParameters3D
var _field := 0
var _run_id := 0
var _host := false
var _world: Node3D

static func summon(world: Node3D, stage: Node3D, actor, level: int) -> void:
	if not actor.authoritative or actor.is_boy or not _standing(actor) or actor.floor_pending \
			or not actor.combat.damage_enabled or not is_instance_valid(stage) or stage.is_queued_for_deletion():
		return
	var run = actor.roguelite
	if run != null and (not is_instance_valid(run.director) or run.director.is_client() \
			or not run.director.is_running() or run.director.stage != stage):
		return
	clear(actor)
	var crew = new()
	crew._host = true
	crew.serial = (int(actor.get_meta(&"boys_serial", 0)) + 1) & 0xffff
	actor.set_meta(&"boys_serial", crew.serial)
	if run != null:
		crew._field = run.director.pose_field()
		crew._run_id = run.get_instance_id()
		var dur_mult := 1.0 + maxf(-0.5, float(run.engine.stat("minion_duration_mult")))
		crew.left = LIFE * dur_mult
	crew._mount(actor, stage, clampi(level, 1, Rules.MAX_LEVEL))
	crew._deploy(world)

func _mount(actor, stage: Node, count: int) -> void:
	caster = actor
	caster.set_meta(KEY, self)
	caster.tree_exiting.connect(_dismiss)
	members.resize(count)
	top_level = true # Body positions and their movement bounds are world-space.
	stage.add_child(self)

func _deploy(world: Node3D) -> void:
	_world = world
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
	var boy_abilities: Dictionary = {}
	var boy_skill_ranks: Dictionary = {}
	if is_instance_valid(caster.roguelite):
		boy_abilities = caster.roguelite.ability_levels.duplicate()
		if caster.roguelite.has_method("effective_skill_level"):
			var inspect_skills: Array[String] = []
			for sk_slot in ["rmb", "f", "g", "1", "2", "3", "4"]:
				var sk := str(caster.skill_for_slot(sk_slot)) if caster.has_method("skill_for_slot") else ""
				if not sk.is_empty() and not inspect_skills.has(sk):
					inspect_skills.append(sk)
			var primary_sk := AbilityRules.primary_starter(caster.rig)
			if not primary_sk.is_empty() and not inspect_skills.has(primary_sk):
				inspect_skills.append(primary_sk)
			for sk in inspect_skills:
				var eff := int(caster.roguelite.effective_skill_level(sk))
				if eff > 0:
					boy_skill_ranks[sk] = eff
					boy_abilities[sk] = maxi(int(boy_abilities.get(sk, 0)), eff)
	for i in members.size():
		var boy = _body(i, _post(i), caster.rig.packed_hand_kit, caster.rig.armor_bits())
		boy.set_meta(&"boy_level", members.size())
		if not boy_abilities.is_empty():
			boy.set_meta(&"boy_abilities", boy_abilities.duplicate())
		if not boy_skill_ranks.is_empty():
			boy.set_meta(&"boy_skill_ranks", boy_skill_ranks.duplicate())
		boy.rig.gear_stats.assign(caster.rig.gear_stats)
		boy.apply_trinkets(caster.rig.trinkets)
		# Dressing recomputes the campaign limits; restore the cast's actual pools.
		var life_mult := 1.0 + maxf(-0.5, float(caster.roguelite.engine.stat("minion_life_mult"))) if is_instance_valid(caster.roguelite) else 1.0
		boy.max_health = caster.max_health * life_mult
		boy.health = boy.max_health

		boy.max_stamina = caster.max_stamina
		boy.refill_stamina()
		boy.downed_started.connect(_drop.bind(i).unbind(1))
		boy.killed.connect(_drop.bind(i).unbind(2))
		world._wire_projectiles(boy)
		if is_instance_valid(world.abilities): world.abilities.bind_body(boy)

func _body(i: int, at: Vector3, hands: int, armor: int):
	var boy = caster.get_script().new()
	members[i] = boy
	boy.is_boy = true
	boy.slot = caster.slot
	boy.authoritative = _host
	boy.appearance = caster.appearance.duplicate(true)
	boy.voice_id = caster.voice_id
	boy.bounds = caster.bounds
	add_child(boy)
	boy.remove_meta(&"ironwood_player")
	boy.configure(0, caster.display_name, at)
	boy.skill_id = caster.skill_id
	boy.skill_f_id = caster.skill_f_id
	if caster.get("extra_skills") is Dictionary and boy.get("extra_skills") is Dictionary:
		boy.extra_skills = (caster.extra_skills as Dictionary).duplicate()
	boy.combat.target_mask = 2
	boy.rig.global_rotation.y = caster.rig.global_rotation.y
	boy.combat.set_aim(caster.combat.aim_point)
	boy.rig.set_armor_bits(armor)
	SeatLoadout.restore_hands(boy.rig, hands)
	if is_instance_valid(caster.rig) and caster.rig.starter_choices is Dictionary:
		boy.rig.starter_choices = caster.rig.starter_choices.duplicate()
	# Both authority and mirrors run the copied attack clocks at twice the
	# caster's rate. Bow recovery uses its own clock; crossbows use attack_rate.
	boy.rig.run_rate_scale = caster.rig.run_rate_scale * ATTACK_RATE
	boy.rig.run_off_rate_scale = caster.rig.run_off_rate_scale * ATTACK_RATE
	boy.rig.run_spell_rate_scale = caster.rig.run_spell_rate_scale * ATTACK_RATE
	if caster.roguelite != null:
		boy.rig.run_spell_rate_scale *= caster.roguelite.spell_cast_scale()
	boy.rig.run_compact_rate = caster.rig.run_compact_rate * ATTACK_RATE
	boy.rig.bow_draw_scale = caster.rig.bow_draw_scale
	boy.rig.bow_no_nock = caster.rig.bow_no_nock
	boy.add_to_group(GROUP)
	return boy

## Do not spawn on the far side of a wall or over the edge of a platform.
func _post(i: int) -> Vector3:
	var offset := _offset(i)
	var start: Vector3 = caster.global_position + Vector3.UP
	var hit := _trace(start, start + offset)
	if not hit.is_empty(): offset = offset.limit_length(maxf(0.0, start.distance_to(hit.position) - 0.4))
	hit = _trace(start + offset, start + offset - Vector3.UP * 3.0)
	return hit.position if not hit.is_empty() and hit.normal.y > 0.6 else caster.global_position

func _offset(i: int) -> Vector3:
	return caster.rig.global_basis.x.rotated(Vector3.UP, TAU * i / members.size()) * 1.4

func _trace(a: Vector3, b: Vector3) -> Dictionary:
	_ray.from = a
	_ray.to = b
	return get_world_3d().direct_space_state.intersect_ray(_ray)

static func _standing(unit) -> bool:
	return is_instance_valid(unit) and not unit.is_queued_for_deletion() and unit.is_inside_tree() \
		and unit.alive and not unit.downed

func _same_field() -> bool:
	var run = caster.roguelite
	if run == null: return _run_id == 0
	return is_instance_valid(run) and run.get_instance_id() == _run_id and is_instance_valid(run.director) \
		and run.director.pose_field() == _field and run.director.stage == get_parent()

func _physics_process(delta: float) -> void:
	left -= delta
	if left <= 0.000001 or not _standing(caster) or caster.floor_pending or get_parent().is_queued_for_deletion() \
			or (_host and (not caster.authoritative or not caster.combat.damage_enabled or not _same_field())):
		_dismiss()
		return
	if not _host: return
	_scan_left -= delta
	if _scan_left <= 0.0:
		_scan_left = SCAN_INTERVAL
		_scan()
	for i in members.size():
		var boy = members[i]
		if boy == null: continue
		if not _standing(boy):
			_drop(i)
			continue
		_drive(boy, i)
		boy.step(delta, members)

## One broad phase for the formation. Layer 2 includes both ordinary practice
## targets and live mobs; do not require a run, a roster or a wave entry.
func _scan() -> void:
	_query.transform = Transform3D(Basis.IDENTITY, caster.global_position)
	_targets.fill(null)
	_scores.fill(INF)
	for i in members.size():
		if _standing(members[i]): _origins[i] = members[i].get_aim_position()
	for hit in get_world_3d().direct_space_state.intersect_shape(_query, 512):
		var unit = hit.collider
		if not _enemy(unit): continue
		var at := _aim(unit)
		# A live foe always wins over a closer training fixture.
		var penalty := RANGE * RANGE if unit.has_method("receive_training_hit") else 0.0
		for i in members.size():
			if members[i] == null: continue
			var d := _origins[i].distance_squared_to(at)
			if d <= RANGE * RANGE and d + penalty < _scores[i] and _trace(_origins[i], at).is_empty():
				_scores[i] = d + penalty
				_targets[i] = unit

func _enemy(unit) -> bool:
	if not is_instance_valid(unit) or unit.is_queued_for_deletion() or not unit.is_inside_tree() \
			or not (unit.collision_layer & 2) or unit.get("replica") == true:
		return false
	if unit.has_method("receive_training_hit"): return true
	if unit.get("alive") != true or not unit.has_method("take_damage"): return false
	var run = caster.roguelite
	return run == null or unit.has_meta(&"admin_practice") or run.director.fortune_field(run, unit) == _field

static func _aim(unit) -> Vector3:
	return unit.get_aim_position() if unit.has_method("get_aim_position") else unit.global_position + Vector3.UP

func _drive(boy, i: int) -> void:
	var unit = _targets[i]
	var engaged := _enemy(unit)
	var rig = boy.rig
	var combat = boy.combat
	var ranged: bool = rig.staff_active or rig.weapon == "bow"
	var aim: Vector3 = _aim(unit) if engaged else caster.global_position + _offset(i)
	var to := Vector2(aim.x - boy.global_position.x, aim.z - boy.global_position.z)
	var distance := to.length()
	var reach := clampf(rig.melee_reach("right") * 0.78, 0.75, 1.45) if not ranged else 13.0
	var secondary: bool = boy.skill_id == ID
	var other: String = boy.skill_for(secondary)
	var can_cast: bool = engaged and not other.is_empty() and other not in [ID, "summon_demon", "raise_dead"] and combat.skill_cooldown(secondary) <= 0.0
	var close_cast := can_cast and other in ["bladestorm", "earthquake", "fire_nova", "phoenix", "soul_harvest"]
	var stop := minf(reach, 3.5) if close_cast else reach
	if not engaged: stop = 0.55
	boy.update_input(to.normalized() if distance > stop else Vector2.ZERO, distance > stop + 4.0)
	if not engaged:
		if rig.phase in ["DRAWING", "HOLDING"]: rig.cancel_draw()
		return
	combat.aim_point = aim
	if can_cast and (not close_cast or distance <= 4.0):
		combat.begin_throw(secondary)
	if distance > reach + 0.2 or boy.ability.active: return
	if rig.staff_active:
		boy.cast_staff_primary(_world, aim)
	elif rig.weapon == "bow":
		if rig.phase in ["DRAWING", "HOLDING"]:
			if rig.draw_amount >= 0.9: combat.release_draw()
		else:
			combat.begin_draw()
	else:
		combat.begin_melee()
		if rig.weapon == "dual": combat.begin_melee("left")

func _drop(i: int) -> void:
	var boy = members[i]
	members[i] = null
	if is_instance_valid(boy):
		boy.remove_from_group(GROUP)
		boy.combat.damage_enabled = false
		boy.collision_layer = 0
		boy.hide()
		boy.queue_free()
	if members.count(null) == members.size(): _dismiss()

func _dismiss() -> void:
	if is_queued_for_deletion(): return
	queue_free()
	_detach()
	for i in members.size():
		if members[i] != null: _drop(i)

func _detach() -> void:
	if is_instance_valid(caster) and caster.has_meta(KEY) and caster.get_meta(KEY) == self:
		caster.remove_meta(KEY)

func _exit_tree() -> void:
	_detach()

## A sign belongs to a particular generation and member. A delayed release
## must never play on the summoner or a replacement formation.
static func tag(boy) -> int:
	var crew = boy.get_parent()
	return (crew.serial << 4) | crew.members.find(boy)

static func mirror(actor, ticket: int):
	if not is_instance_valid(actor) or not actor.has_meta(KEY): return null
	var crew = actor.get_meta(KEY)
	var i := ticket & 15
	if crew.serial != (ticket >> 4) or i >= crew.members.size(): return null
	return crew.members[i]

static func clear(actor) -> void:
	if actor.has_meta(KEY): actor.get_meta(KEY)._dismiss()

static func time_left(actor) -> float:
	return actor.get_meta(KEY).left if actor.has_meta(KEY) else 0.0

static func pack(actor) -> Variant:
	if not actor.has_meta(KEY) or not actor.authoritative: return null
	return Wire.encode(actor.get_meta(KEY))

static func receive(actor, payload: Variant, tick: int) -> void:
	if actor.authoritative or actor.is_boy: return
	if not Wire.valid(payload) or not _standing(actor) or actor.floor_pending:
		clear(actor)
		return
	var crew = actor.get_meta(KEY) if actor.has_meta(KEY) else null
	var generation: int = payload.decode_u16(0)
	if crew == null or crew.serial != generation:
		clear(actor)
		crew = new()
		crew.serial = generation
		crew._mount(actor, actor.get_parent(), Rules.MAX_LEVEL)
	Wire.decode(crew, payload, tick)
