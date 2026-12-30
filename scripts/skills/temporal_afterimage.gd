extends Node3D
## Temporal Afterimage: leaves a stationary ghostly clone of the caster for 6s
## (+0.5s/rank) that takes 300% increased damage (4.0x), deals 25% damage (0.25x),
## attacks with your normal attack, and inherits one of your unlocked active
## skills at random!

const Rules = preload("res://scripts/skills/skill_rules.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const State = preload("res://scripts/player_state.gd")
const SkillRunner = preload("res://scripts/skills/skill_runner.gd")
const MinionImmolation = preload("res://scripts/skills/minion_immolation.gd")
const Sfx = preload("res://scripts/audio/sfx.gd")

const KEY := &"temporal_afterimage"
const GROUP := &"skill_afterimages"
const ID := "temporal_afterimage"
const BASE_LIFE := 6.0
const LIFE_PER_LEVEL := 0.5
const DAMAGE_DEALT_MULT := 0.25
const DAMAGE_TAKEN_MULT := 4.0 # +300% increased damage taken
const RANGE := 26.0
const SCAN_INTERVAL := 0.16
const CAST_GAP_SECONDS := 0.42
const FORBIDDEN_SKILLS := [
	"temporal_afterimage", "the_boys", "summon_demon", "raise_dead",
	"fly", "grapple_hook", "spectral_orbit",
]
const SELF_BUFF_SKILLS := ["ember_edge", "avatar", "ambush"]
const CLOSE_SKILLS := ["bladestorm", "earthquake", "fire_nova", "phoenix", "fan_of_knives", "blade_dance", "earthsplitter"]
const MID_SKILLS := ["soul_harvest", "corpse_explosion"]
const GHOST_TINT := Color("7be6ff")
const CHRONO_VIOLET := Color("a96eff")

var caster
var clone = null
var anchor_pos := Vector3.ZERO
var chosen_skill := ""
var left := BASE_LIFE
var _target = null
var _skill_cd := 0.0
var _cast_gap := 0.0
var _scan_left := 0.0
var _field := 0
var _run_id := 0
var _world: Node3D
var _query: PhysicsShapeQueryParameters3D
var _ray: PhysicsRayQueryParameters3D
var _ring: MeshInstance3D
var _clock := 0.0


static func summon(world: Node3D, stage: Node3D, actor, level: int = 1) -> Node3D:
	if not is_instance_valid(actor) or not actor.authoritative or bool(actor.get("is_boy")) \
			or not _standing(actor) or bool(actor.get("floor_pending")) \
			or not is_instance_valid(stage) or stage.is_queued_for_deletion():
		return null
	var run = actor.roguelite
	if run != null and (not is_instance_valid(run.director) or run.director.is_client() \
			or not run.director.is_running() or run.director.stage != stage):
		return null
	clear(actor)
	var host = new()
	host.caster = actor
	host._world = world
	host.anchor_pos = actor.global_position
	var rank := clampi(level, 1, Rules.MAX_LEVEL + 8)
	var dur := BASE_LIFE + LIFE_PER_LEVEL * float(maxi(0, rank - 1))
	if run != null:
		host._field = run.director.pose_field()
		host._run_id = run.get_instance_id()
		var dur_mult := 1.0 + maxf(-0.5, float(run.engine.stat("minion_duration_mult")))
		dur *= dur_mult
	host.left = dur
	host.top_level = true
	actor.set_meta(KEY, host)
	actor.tree_exiting.connect(host._dismiss)
	stage.add_child(host)
	host._deploy()
	return host


static func active_of(actor) -> Node3D:
	if not is_instance_valid(actor) or not actor.has_meta(KEY):
		return null
	var node: Variant = actor.get_meta(KEY)
	return node as Node3D if is_instance_valid(node) else null


static func clear(actor) -> void:
	if is_instance_valid(actor) and actor.has_meta(KEY):
		var node = actor.get_meta(KEY)
		if is_instance_valid(node) and node.has_method("_dismiss"):
			node._dismiss()


static func time_left(actor) -> float:
	var node := active_of(actor)
	return float(node.get("left")) if node != null else 0.0


static func _standing(unit) -> bool:
	return is_instance_valid(unit) and not unit.is_queued_for_deletion() and unit.is_inside_tree() \
		and unit.alive and not unit.downed


func _pick_random_skill() -> String:
	var candidates: Array[String] = []
	for slot_key in ["f", "g", "1", "2", "3", "4", "rmb"]:
		var sk := str(caster.skill_for_slot(slot_key)) if caster.has_method("skill_for_slot") else ""
		if not sk.is_empty() and sk not in FORBIDDEN_SKILLS and not candidates.has(sk) and Rules.valid(sk):
			candidates.append(sk)
	if is_instance_valid(caster.roguelite) and caster.roguelite.has_method("unlocked_active_skills"):
		for sk: String in caster.roguelite.unlocked_active_skills():
			if sk not in FORBIDDEN_SKILLS and not candidates.has(sk) and Rules.valid(sk):
				candidates.append(sk)
	if candidates.is_empty():
		return ""
	var idx := 0
	if is_instance_valid(caster.roguelite) and caster.roguelite.engine != null:
		idx = caster.roguelite.engine.rng.randi_range(0, candidates.size() - 1)
	else:
		idx = randi_range(0, candidates.size() - 1)
	return candidates[idx]


func _deploy() -> void:
	_ray = PhysicsRayQueryParameters3D.new()
	_ray.collision_mask = 1
	_ray.hit_from_inside = true
	var sphere := SphereShape3D.new()
	sphere.radius = RANGE
	_query = PhysicsShapeQueryParameters3D.new()
	_query.collision_mask = 2
	_query.shape = sphere

	chosen_skill = _pick_random_skill()

	var body = caster.get_script().new()
	clone = body
	body.is_boy = true
	body.slot = caster.slot
	body.authoritative = true
	body.appearance = caster.appearance.duplicate(true)
	body.voice_id = caster.voice_id
	body.bounds = caster.bounds
	body.set_meta(&"is_temporal_afterimage", true)
	body.set_meta(&"copy_damage_dealt_mult", DAMAGE_DEALT_MULT)
	body.set_meta(&"copy_damage_taken_mult", DAMAGE_TAKEN_MULT)
	body.set_meta(&"afterimage_skill", chosen_skill)
	add_child(body)
	body.remove_meta(&"ironwood_player")
	body.configure(0, "%s (Afterimage)" % str(caster.display_name), anchor_pos)
	# Grant ONLY the single randomly chosen skill (plus native staff primary if holding a staff).
	body.skill_id = chosen_skill
	body.skill_f_id = ""
	if body.get("extra_skills") is Dictionary:
		body.extra_skills = {"rmb": "", "1": "", "2": "", "3": "", "4": ""}
	body.combat.target_mask = 2
	body.rig.global_rotation.y = caster.rig.global_rotation.y
	body.combat.set_aim(caster.combat.aim_point)

	if is_instance_valid(caster.rig):
		var kit := State.build_loadout(
			str(caster.rig.held_main_id),
			str(caster.rig.held_off_id),
			caster.rig.armor_pieces.duplicate(),
			int(caster.rig.starter_armor_mask))
		kit["gear_stats"] = caster.rig.gear_stats.duplicate()
		if caster.rig.starter_choices is Dictionary:
			kit["starter_choices"] = caster.rig.starter_choices.duplicate()
		body.rig.apply_loadout(kit)
		body.rig.scale = caster.rig.scale
		body.rig.run_rate_scale = caster.rig.run_rate_scale
		body.rig.run_off_rate_scale = caster.rig.run_off_rate_scale
		body.rig.run_spell_rate_scale = caster.rig.run_spell_rate_scale
		body.rig.run_compact_rate = caster.rig.run_compact_rate
		body.rig.bow_draw_scale = caster.rig.bow_draw_scale
		body.rig.bow_no_nock = caster.rig.bow_no_nock

	var skill_ranks: Dictionary = {}
	if is_instance_valid(caster.roguelite) and caster.roguelite.has_method("effective_skill_level"):
		if not chosen_skill.is_empty():
			skill_ranks[chosen_skill] = maxi(1, int(caster.roguelite.effective_skill_level(chosen_skill)))
		var native := AbilityRules.staff_cast(body.rig) if is_instance_valid(body.rig) else ""
		if not native.is_empty():
			skill_ranks[native] = maxi(1, int(caster.roguelite.effective_skill_level(native)))
	if not skill_ranks.is_empty():
		body.set_meta(&"boy_skill_ranks", skill_ranks)

	body.rig.gear_stats.assign(caster.rig.gear_stats)
	body.apply_trinkets(caster.rig.trinkets)
	var life_mult := 1.0 + maxf(-0.5, float(caster.roguelite.engine.stat("minion_life_mult"))) if is_instance_valid(caster.roguelite) else 1.0
	body.max_health = caster.max_health * life_mult
	body.health = body.max_health
	body.max_stamina = caster.max_stamina
	body.refill_stamina()
	MinionImmolation.sync(body, caster, MinionImmolation.DEFAULT_BASE_RADIUS, maxf(0.5, float(body.rig.scale.y)))
	if caster.ember_edge != null and float(caster.ember_edge.left) > 0.0:
		body.ember_edge.copy_from(body, caster.ember_edge)
	body.downed_started.connect(_on_clone_downed.unbind(1))
	body.killed.connect(_on_clone_downed.unbind(2))
	body.add_to_group(GROUP)
	if is_instance_valid(_world):
		_world._wire_projectiles(body)
		if is_instance_valid(_world.abilities):
			_world.abilities.bind_body(body)
	_apply_afterimage_visuals(body)
	Sfx.play("ember_fold", anchor_pos + Vector3.UP)


func _apply_afterimage_visuals(body: Node3D) -> void:
	# Ghostly translucent temporal shimmer overlay on clone rig + spinning chrono floor ring!
	var ghost_mat := StandardMaterial3D.new()
	ghost_mat.albedo_color = Color(GHOST_TINT.r, GHOST_TINT.g, GHOST_TINT.b, 0.42)
	ghost_mat.emission_enabled = true
	ghost_mat.emission = CHRONO_VIOLET
	ghost_mat.emission_energy_multiplier = 1.65
	ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ghost_mat.roughness = 0.25
	if DisplayServer.get_name() != "headless" and is_instance_valid(body.rig):
		var stack: Array[Node] = [body.rig]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
				(n as MeshInstance3D).material_overlay = ghost_mat
			for ch in n.get_children():
				stack.append(ch)
	_ring = MeshInstance3D.new()
	_ring.name = "TemporalAnchorRing"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.56
	torus.outer_radius = 0.68
	torus.rings = 24
	torus.ring_segments = 8
	_ring.mesh = torus
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Color(GHOST_TINT.r, GHOST_TINT.g, GHOST_TINT.b, 0.78)
	rmat.emission_enabled = true
	rmat.emission = GHOST_TINT
	rmat.emission_energy_multiplier = 2.8
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring.material_override = rmat
	_ring.position = anchor_pos + Vector3.UP * 0.08
	add_child(_ring)


func _same_field() -> bool:
	var run = caster.roguelite
	if run == null:
		return _run_id == 0
	return is_instance_valid(run) and run.get_instance_id() == _run_id \
		and is_instance_valid(run.director) and run.director.pose_field() == _field \
		and run.director.stage == get_parent()


func _physics_process(delta: float) -> void:
	left -= delta
	_clock += delta
	if left <= 0.000001 or not _standing(caster) or caster.floor_pending \
			or get_parent().is_queued_for_deletion() or not _standing(clone) or not _same_field():
		_dismiss()
		return
	if is_instance_valid(_ring):
		_ring.rotation.y += delta * 2.8
		var pulse := 1.0 + sin(_clock * 6.5) * 0.06
		_ring.scale = Vector3(pulse, 1.0, pulse)
	if _skill_cd > 0.0:
		_skill_cd = maxf(0.0, _skill_cd - delta)
	if _cast_gap > 0.0:
		_cast_gap = maxf(0.0, _cast_gap - delta)
	_scan_left -= delta
	if _scan_left <= 0.0:
		_scan_left = SCAN_INTERVAL
		_scan()
	_drive_stationary(delta)
	clone.step(delta, [clone])
	# Keep the Temporal Afterimage strictly stationary at its cast anchor!
	clone.global_position.x = anchor_pos.x
	clone.global_position.z = anchor_pos.z
	clone.velocity.x = 0.0
	clone.velocity.z = 0.0
	MinionImmolation.step_minion(clone, caster, delta, MinionImmolation.DEFAULT_BASE_RADIUS, maxf(0.5, float(clone.rig.scale.y)))


func _scan() -> void:
	_target = null
	if not is_instance_valid(clone):
		return
	var origin: Vector3 = clone.get_aim_position()
	_query.transform = Transform3D(Basis.IDENTITY, anchor_pos)
	var best_score := INF
	for hit in get_world_3d().direct_space_state.intersect_shape(_query, 256):
		var unit = hit.collider
		if not _enemy(unit):
			continue
		var at := _aim(unit)
		var d := origin.distance_squared_to(at)
		var penalty := RANGE * RANGE if unit.has_method("receive_training_hit") else 0.0
		if d <= RANGE * RANGE and d + penalty < best_score:
			_ray.from = origin
			_ray.to = at
			if get_world_3d().direct_space_state.intersect_ray(_ray).is_empty():
				best_score = d + penalty
				_target = unit


func _enemy(unit) -> bool:
	if not is_instance_valid(unit) or unit.is_queued_for_deletion() or not unit.is_inside_tree() \
			or not (unit.collision_layer & 2) or unit.get("replica") == true:
		return false
	if unit.has_method("receive_training_hit"):
		return true
	if unit.get("alive") != true or not unit.has_method("take_damage"):
		return false
	var run = caster.roguelite
	return run == null or unit.has_meta(&"admin_practice") or run.director.fortune_field(run, unit) == _field


static func _aim(unit) -> Vector3:
	return unit.get_aim_position() if unit.has_method("get_aim_position") else unit.global_position + Vector3.UP


func _drive_stationary(_delta: float) -> void:
	if not is_instance_valid(clone):
		return
	clone.update_input(Vector2.ZERO, false)
	var engaged := _enemy(_target)
	var rig = clone.rig
	var combat = clone.combat
	if not engaged:
		if rig.phase in ["DRAWING", "HOLDING"]:
			rig.cancel_draw()
		return
	var aim := _aim(_target)
	combat.set_aim(aim)
	var flat := Vector2(aim.x - clone.global_position.x, aim.z - clone.global_position.z)
	var distance := flat.length()
	if flat.length_squared() > 0.001:
		rig.global_rotation.y = atan2(-flat.x, -flat.y)

	# Cast its single randomly chosen skill whenever off cooldown!
	if not chosen_skill.is_empty() and _skill_cd <= 0.0 and _cast_gap <= 0.0 \
			and combat.stagger_time <= 0.0 and is_instance_valid(_world):
		var range_ok := true
		if chosen_skill in CLOSE_SKILLS and distance > 6.5:
			range_ok = false
		elif chosen_skill in MID_SKILLS and distance > 15.0:
			range_ok = false
		elif chosen_skill in SELF_BUFF_SKILLS and absf(float(clone.active_skill_time(chosen_skill))) > 0.05:
			range_ok = false
		if range_ok:
			var launched := false
			if chosen_skill == "throw":
				launched = combat.begin_throw(false)
			else:
				launched = SkillRunner.launch_slot(_world, clone, "f", aim, true)
			if launched:
				_skill_cd = _skill_cooldown_for(chosen_skill)
				combat.set_skill_cooldown(false, _skill_cd)
				_cast_gap = CAST_GAP_SECONDS

	# Perform the caster's normal attack from the stationary anchor!
	if clone.ability.active:
		return
	if rig.staff_active:
		clone.cast_staff_primary(_world, aim)
	elif rig.weapon == "bow":
		if rig.phase in ["DRAWING", "HOLDING"]:
			if rig.draw_amount >= 0.9:
				combat.release_draw()
		else:
			combat.begin_draw()
	else:
		var melee_r := maxf(1.8, float(rig.melee_reach("right")) + 0.35)
		if distance <= melee_r:
			combat.begin_melee()
			if rig.weapon == "dual":
				combat.begin_melee("left")


func _skill_cooldown_for(sk: String) -> float:
	var run = clone.bonus_run() if is_instance_valid(clone) and clone.has_method("bonus_run") else null
	var rank := Rules.level(clone) if is_instance_valid(clone) else 1
	if is_instance_valid(run) and run.has_method("effective_skill_level"):
		rank = maxi(rank, int(run.effective_skill_level(sk)))
	var cdr := clampf(float(run.engine.stat("throw_cooldown_reduction")), -0.5, 0.7) if is_instance_valid(run) else 0.0
	var cd := Rules.cooldown(sk, rank) * (1.0 - cdr)
	if sk in ["fireball", "bone_spear", "fire_ray"] and is_instance_valid(run):
		cd /= maxf(0.35, float(run.spell_cast_scale()))
	return maxf(0.25, cd)


func _on_clone_downed() -> void:
	_dismiss()


func _dismiss() -> void:
	if is_queued_for_deletion():
		return
	queue_free()
	_detach()
	if is_instance_valid(clone):
		MinionImmolation.clear(clone)
		clone.remove_from_group(GROUP)
		clone.combat.damage_enabled = false
		clone.collision_layer = 0
		clone.hide()
		clone.queue_free()
		clone = null


func _detach() -> void:
	if is_instance_valid(caster) and caster.has_meta(KEY) and caster.get_meta(KEY) == self:
		caster.remove_meta(KEY)


func _exit_tree() -> void:
	_detach()
