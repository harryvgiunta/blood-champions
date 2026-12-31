extends CharacterBody3D
## Host-authoritative or guest-replica raised skeleton ally.
## Uses the Archer 65-bone rig wrapped in SkeletonMesh and fights with the
## CloneAi profile: bow-to-blade range discipline, combo cuts with committed
## footwork, guard/parry answers, sidestep dodges, steering and simple weapon
## abilities fired through AbilityRunner.

signal sign_performed(definition: Dictionary, cue: String, index: int, heading: Vector3, aim: Vector3)
signal sign_contact(id: String, event: String, index: int, at: Vector3, normal: Vector3)
signal spell_released(spell: Node3D)
signal died(skeleton)

const Archer = preload("res://scripts/archer.gd")
const Combat = preload("res://scripts/combat.gd")
const Arrow = preload("res://scripts/arrow.gd")
const Hitbox = preload("res://scripts/hitbox.gd")
const DamageNumbers = preload("res://scripts/damage_numbers.gd")
const BloodFx = preload("res://scripts/blood_fx.gd")
const HitFeedback = preload("res://scripts/vfx/hit_feedback.gd")
const CorpseHold = preload("res://scripts/corpse_hold.gd")
const CorpsePhysics = preload("res://scripts/corpse_physics.gd")
const DodgeStep = preload("res://scripts/dodge_step.gd")
const Stamina = preload("res://scripts/stamina.gd")
const State = preload("res://scripts/player_state.gd")
const MobSteering = preload("res://scripts/mob_steering.gd")
const Elements = preload("res://scripts/elements.gd")
const CloneAi = preload("res://scripts/clone_ai.gd")
const AbilityRunner = preload("res://scripts/ability_runner.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const AbilityFx = preload("res://scripts/ability_fx.gd")
const AbilitySignatures = preload("res://scripts/ability_signatures.gd")
const SpellProjectile = preload("res://scripts/spell_projectile.gd")
const AirJump = preload("res://scripts/warband/air_jump_state.gd")
const SkeletonMesh = preload("res://scripts/skills/skeleton_mesh.gd")
const MinionImmolation = preload("res://scripts/skills/minion_immolation.gd")
const Feedback = preload("res://scripts/skills/skill_feedback.gd")


class SkeletonRig extends Archer:
	var element_frozen := false

	func advance_animation(delta: float) -> void:
		if not element_frozen:
			super(delta)

	func _attach_body_skin() -> void:
		if is_instance_valid(_skin_root):
			_skin_root.queue_free()
		_skin_meshes.clear()
		if skeleton != null:
			var bones := SkeletonMesh.attach(skeleton)
			_skin_root = bones
			_skin_meshes.append(bones)
		_hide_ranger_body()
		_apply_armor_visibility()

	func damage_reduction(_headshot: bool = false) -> float:
		return 0.0

	func melee_reach(hand: String = "") -> float:
		return super(hand) * body_scale()


const GROUP := &"skill_skeletons"
const BODY_RADIUS := 0.30
const BODY_HEIGHT := 1.80
const MAX_HEALTH := 80.0
const BLADE_RANGE := 11.0
const BOW_MIN_RANGE := 6.0
const CAST_ARROW_REACH := 26.0
const CAST_SPELL_REACH := 24.0
const CAST_MAX_VICTIMS := 5
const CAST_HOLD := 1.0
const CAST_GAP := 4.2
const ESCORT_STOP := 1.8
const ESCORT_RUN := 4.5
const HIT_MASK := 1 | 2 # Scenery + enemies; never players or allied summons.

const BLADE_CUTS := ["diagonal_right", "stab", "diagonal_left", "overhead"]
const HEAVY_CUTS := ["diagonal_right", "overhead", "diagonal_left", "overhead"]
const DAGGER_CUTS := ["stab", "diagonal_left", "stab", "overhead"]

## Fixed preset kits keep wire payloads to a single byte and match host/replica.
const KITS := [
	{"main": "sword_short", "off": "shield_buckler"},
	{"main": "bow_short", "off": ""},
	{"main": "sword_arming", "off": "shield_kite"},
	{"main": "staff_bone", "off": ""},
	{"main": "sword_great", "off": ""},
	{"main": "dagger_iron", "off": ""},
	{"main": "bow_recurve", "off": ""},
]
const MELEE_KITS := [0, 2, 4]
const RANGED_KITS := [1, 3, 6]
const EXTRA_KITS := [4, 3, 5, 2, 1, 0, 6]

## Simple, weapon-appropriate abilities verified against scripts/ability_rules.gd.
const ABILITY_POOLS := {
	"sword": ["quick_cut", "double_slash", "crosscut", "butchers_cut"],
	"shield": ["shield_shove", "shield_slam"],
	"two_hand": ["heavy_swing", "wide_sweep", "fault_stamp"],
	"dagger": ["quick_stab", "knife_work"],
	"bow": ["snap_shot", "twin_nock", "triple_volley", "piercing_shot"],
	"staff": ["splinter_bolt", "bone_spear", "grave_bloom"],
}

var skeleton_index := 0
var kit_index := 0
var seed_id := 0
var authoritative := true
var replica := false
var alive := true
var downed := false
var slot := -1
var health := MAX_HEALTH
var max_health := MAX_HEALTH
var stamina := Stamina.MAX
var state := "IDLE"
var bounds := INF
var ability_id := ""
var ability
var rig
var combat
var dodge
var caster
var crew
var damage_scale := 0.45
var aggro_range := 22.0

var _ai: Dictionary = CloneAi.profile(CloneAi.DEFAULT_TIER)
var _main_item := "sword_short"
var _issued_shield := false
var _issued_staff := -1
var _fight_rng := RandomNumberGenerator.new()
var _target: Node3D
var _escort_offset := Vector3.RIGHT * 1.6
var _guard_hold := 0.0
var _guard_cooldown := 0.0
var _guard_answered_swing := false
var _step_answered_swing := false
var _threat_clock := 0.0
var _step_cooldown := 0.0
var _attack_cooldown := 0.0
var _cast_wait := 0.0
var _cast_intent := 0.0
var _cast_aim := Vector3.ZERO
var _state_time := 0.0
var _swing_pending := false
var _swing_count := 0
var _swing_direction := Vector3.FORWARD
var _swing_point := Vector3.ZERO
var _swing_victim: Node3D
var _move_intent := Vector3.ZERO
var _move_speed := 0.0
var _facing_intent := Vector3.ZERO
var _achieved_velocity := Vector3.ZERO
var _motion_rate := 1.0
var _hit_serial := 0
var _hit_feedback: Node
var _guard_push := Vector3.ZERO
var _strike_flight := false
var _strike_support := KinematicCollision3D.new()
var _death_handled := false
var _body: Node3D
var _timer_label: Label3D
var _collider: CollisionShape3D
var _shape: CapsuleShape3D
var _query := PhysicsRayQueryParameters3D.new()
var _floor_query := PhysicsRayQueryParameters3D.new()
var _steering := MobSteering.new()
var _received_pose := false
var _applied_weapon := ""
var _last_timer_text := ""


static func pick_kit(serial: int, index: int) -> int:
	if index == 0:
		return MELEE_KITS[posmod(serial, MELEE_KITS.size())]
	if index == 1:
		return RANGED_KITS[posmod(serial + 1, RANGED_KITS.size())]
	return EXTRA_KITS[posmod(serial + index, EXTRA_KITS.size())]


func _ready() -> void:
	name = "RaisedSkeleton_%d" % skeleton_index
	collision_layer = 4 if authoritative else 0
	collision_mask = 1
	max_slides = 2
	floor_stop_on_slope = false
	floor_snap_length = 0.6
	floor_max_angle = deg_to_rad(46.0)
	_shape = CapsuleShape3D.new()
	_shape.radius = BODY_RADIUS
	_shape.height = BODY_HEIGHT
	_collider = CollisionShape3D.new()
	_collider.shape = _shape
	_collider.position.y = BODY_HEIGHT * 0.5
	add_child(_collider)
	_body = Node3D.new()
	_body.name = "SkeletonBody"
	add_child(_body)
	_timer_label = Label3D.new()
	_timer_label.name = "LifeTimer"
	_timer_label.position = Vector3(0.0, BODY_HEIGHT + 0.44, 0.0)
	_timer_label.font_size = 44
	_timer_label.pixel_size = 0.0055
	_timer_label.outline_size = 12
	_timer_label.outline_modulate = Color(0.04, 0.02, 0.07, 0.92)
	_timer_label.modulate = Color(0.84, 0.72, 1.0)
	_timer_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_timer_label.no_depth_test = true
	_timer_label.visible = false
	add_child(_timer_label)
	rig = SkeletonRig.new()
	rig.sparse_props = true
	rig.minion_lod = true
	rig.view_paced = true
	rig.set_pose_stride(2)
	rig.name = "SkeletonRig"
	rig.body_skin = {"node": "SkeletonBones", "height": 1.0}
	_body.add_child(rig)
	rig.set_shadow_cast(false)
	rig.set_physics_process(not authoritative)
	combat = Combat.new()
	add_child(combat)
	combat.setup(rig, global_position + Vector3.UP * 1.2)
	combat.actor = self
	combat.damage_enabled = false
	combat.target_mask = 0
	combat.shot.connect(_on_bow_released)
	rig.melee_sweep.connect(_on_melee_sweep)
	ability = AbilityRunner.new()
	ability.name = "SkeletonAbility"
	add_child(ability)
	ability.setup(self, rig, combat, 5.8)
	ability.cue.connect(_on_ability_cue)
	ability.finished.connect(func(id: String):
		if not ability.finished_normally and (AbilityRules.Traits.of(AbilityRules.by_id(id)) & AbilityRules.Traits.Trait.MOVEMENT) != 0:
			velocity.x = 0.0
			velocity.z = 0.0)
	dodge = DodgeStep.new()
	add_child(dodge)
	_query.collision_mask = 1
	_query.hit_from_inside = true
	_floor_query.collision_mask = 1
	if authoritative:
		add_to_group(GROUP)


func configure(idx: int, kit_idx: int, spawn_seed: int, is_auth: bool, owner_body,
		owner_crew, hp: float, dmg_scale: float, flank: Vector3) -> void:
	skeleton_index = idx
	kit_index = clampi(kit_idx, 0, KITS.size() - 1)
	seed_id = spawn_seed
	authoritative = is_auth
	replica = not is_auth
	caster = owner_body
	crew = owner_crew
	_escort_offset = flank
	damage_scale = dmg_scale
	max_health = maxf(20.0, hp)
	health = max_health
	stamina = Stamina.MAX
	alive = true
	downed = false
	state = "IDLE"
	_state_time = 0.0
	_death_handled = false
	_swing_pending = false
	_strike_flight = false
	_swing_count = 0
	_fight_rng.seed = 4129 + seed_id * 7919 + idx * 313
	_steering.bias = 1.0 if idx % 2 == 0 else -1.0
	_ai = CloneAi.profile(CloneAi.DEFAULT_TIER)
	_cast_wait = 0.35 + 0.45 * float(idx % 3)
	_cast_intent = 0.0
	_cast_aim = Vector3.ZERO
	_guard_answered_swing = false
	_step_answered_swing = false
	_threat_clock = 0.0
	_attack_cooldown = 0.0
	_step_cooldown = 0.0
	_guard_hold = 0.0
	_guard_cooldown = 0.0
	_guard_push = Vector3.ZERO
	if is_instance_valid(owner_body):
		bounds = owner_body.bounds
		combat.source_id = owner_body.combat.source_id
	else:
		combat.source_id = 800 + idx
	collision_layer = 4 if authoritative else 0
	rig.set_physics_process(not authoritative)
	_apply_kit()
	ability.reset()
	combat.damage_enabled = false
	combat.target_mask = 0
	combat.stop()
	combat.attack_progress = 1.0
	rig.set_hit_react(0.0)
	rig.set_roll(-1.0, Vector3.FORWARD)
	rig.set_step(-1.0, Vector3.FORWARD)
	rig.set_slide(-1.0, Vector3.FORWARD)
	rig.set_crouch(0.0)
	var pose: Dictionary = rig.get_animation_state()
	var phase := fposmod(float(idx) * 0.381966, 1.0)
	pose.locomotion_phase = phase
	pose.motion_time = phase * 2.0
	rig.apply_animation_state(pose)
	_body.rotation = Vector3.ZERO
	_body.position = Vector3.ZERO
	_body.visible = true


func spawn_at(point: Vector3, facing: Vector3 = Vector3.ZERO) -> void:
	global_position = point
	velocity = Vector3.ZERO
	_achieved_velocity = Vector3.ZERO
	_received_pose = true
	var flat := Vector3(facing.x, 0.0, facing.z)
	if flat.length_squared() > 0.0001:
		basis = Basis(Vector3.UP, atan2(-flat.x, -flat.z))


func _apply_kit() -> void:
	var preset: Dictionary = KITS[kit_index]
	_main_item = str(preset.main)
	var off := str(preset.off)
	var kit_state := State.build_enemy_loadout(_main_item, off, {})
	_issued_shield = bool(kit_state.get("shield", false))
	_issued_staff = int(kit_state.get("staff", -1))
	rig.apply_loadout(kit_state)
	_applied_weapon = str(rig.weapon)
	_roll_ability()


func _roll_ability() -> void:
	ability_id = ""
	if not bool(_ai.get("casts", false)):
		return
	var pool: Array = []
	if rig.staff_active:
		pool.append_array(ABILITY_POOLS.staff)
	elif rig.weapon == "bow":
		pool.append_array(ABILITY_POOLS.bow)
	elif rig.weapon == "dagger":
		pool.append_array(ABILITY_POOLS.dagger)
	elif rig.swings_two_handed():
		pool.append_array(ABILITY_POOLS.two_hand)
	else:
		pool.append_array(ABILITY_POOLS.sword)
		if _issued_shield and rig.shield_equipped:
			pool.append_array(ABILITY_POOLS.shield)
	var valid_pool: Array[String] = []
	for id: String in pool:
		var defn := AbilityRules.by_id(id)
		if not defn.is_empty() and AbilityRules.fits_rig(defn, rig):
			valid_pool.append(id)
	if not valid_pool.is_empty():
		ability_id = valid_pool[_fight_rng.randi_range(0, valid_pool.size() - 1)]


func set_time_left(seconds: float) -> void:
	if not is_instance_valid(_timer_label):
		return
	if not alive or seconds <= 0.0:
		_timer_label.visible = false
		return
	_timer_label.visible = true
	var next_txt := ("%ds" % ceili(seconds)) if seconds >= 10.0 else ("%ds" % maxi(1, ceili(seconds)))
	if next_txt != _last_timer_text:
		_last_timer_text = next_txt
		_timer_label.text = next_txt
		_timer_label.modulate = Color(1.0, 0.48, 0.36) if seconds <= 4.0 else Color(0.84, 0.72, 1.0)


func set_target(target: Node3D) -> void:
	_target = target


func current_target() -> Node3D:
	return _target


func get_display_name() -> String:
	return "Skeleton"


func role() -> String:
	return "skeleton"


func get_aim_position() -> Vector3:
	return global_position + Vector3(0.0, 1.2, 0.0)


func head_hitbox_center() -> Vector3:
	return rig.head_hitbox_center() if is_instance_valid(rig) else get_aim_position()


func head_hit_profile() -> Vector2:
	return rig.head_hit_profile() if is_instance_valid(rig) else Vector2(0.16, 0.12)


func blood_rig() -> Node3D:
	return _body if is_instance_valid(_body) else self


func blood_scale() -> float:
	return 1.0


func blood_weapon_anchor(_hand: String = "") -> Node3D:
	if is_instance_valid(rig) and rig.has_method("active_weapon_node"):
		return rig.active_weapon_node()
	return null


func _element_frozen() -> bool:
	_motion_rate = Elements.motion(self)
	rig.element_frozen = _motion_rate == 0.0
	if rig.element_frozen:
		_achieved_velocity = Vector3.ZERO
	return rig.element_frozen


func step(delta: float) -> void:
	if not authoritative or replica or not alive:
		if not alive and authoritative and not replica:
			CorpsePhysics.settle_root(self, delta)
		return
	MinionImmolation.step_minion(self, caster, delta)
	if _element_frozen():
		return
	dodge.advance(delta, is_on_floor())
	_step_ai(delta)
	_apply_motion(delta, _facing_intent)
	if is_instance_valid(rig) and alive and not rig.element_frozen:
		rig.advance_animation(delta)


func _step_ai(delta: float) -> void:
	_state_time += delta
	_attack_cooldown = maxf(0.0, _attack_cooldown - delta)
	_guard_cooldown = maxf(0.0, _guard_cooldown - delta)
	_step_cooldown = maxf(0.0, _step_cooldown - delta)
	_cast_wait = maxf(0.0, _cast_wait - delta)
	stamina = minf(Stamina.MAX, stamina + Stamina.REGEN_PER_SECOND * delta)
	combat.advance(delta)
	if not ability_id.is_empty() and ability.speed <= 0.0 and not ability.active_definition.has("strike_leap"):
		ability.advance(delta)
	if _cast_intent > 0.0:
		_cast_intent = maxf(0.0, _cast_intent - delta)
		if _cast_intent <= 0.0:
			_cast_wait = maxf(_cast_wait, 0.8)
	if ability.active:
		_enter_state("CAST")
		_move_intent = Vector3.ZERO
		_move_speed = 0.0
		_facing_intent = Vector3.ZERO
		return
	if not _target_alive(_target):
		_target = null
		if rig.phase in ["DRAWING", "HOLDING"]:
			rig.cancel_draw()
	_move_intent = Vector3.ZERO
	_move_speed = 0.0
	if _target == null:
		if combat.blocking:
			combat.stop_block()
		if is_instance_valid(caster):
			var goal: Vector3 = caster.global_position + _escort_offset
			var to_owner := goal - global_position
			to_owner.y = 0.0
			var dist := to_owner.length()
			if dist > ESCORT_STOP:
				_move_intent = _steer(to_owner.normalized(), goal)
				_move_speed = _pace(5.6 if dist > ESCORT_RUN else 3.2)
				_facing_intent = _move_intent
			else:
				_facing_intent = -caster.rig.global_basis.z if is_instance_valid(caster.rig) else Vector3.ZERO
		_enter_state("IDLE")
		return
	var to_target: Vector3 = _target.global_position - global_position
	to_target.y = 0.0
	var distance := to_target.length()
	var direction := to_target.normalized() if distance > 0.001 else Vector3.FORWARD
	if not rig.is_melee():
		combat.set_aim(_aim_point(_target, distance))
	_facing_intent = direction
	# Defensive blood-clone reactions: guard/parry or sidestep incoming swings.
	var threat: bool = _target_attacking(_target) and distance <= float(rig.melee_reach("right")) + 0.9
	if not threat:
		_guard_answered_swing = false
		_step_answered_swing = false
		_threat_clock = 0.0
	else:
		_threat_clock += delta
	var answerable: bool = threat and _threat_clock >= float(_ai.reaction)
	if combat.blocking:
		_guard_hold -= delta
		if _guard_hold <= 0.0 and not threat:
			combat.stop_block()
	elif answerable and not _guard_answered_swing and _guard_cooldown <= 0.0 \
			and combat.attack_progress >= 0.999:
		_guard_answered_swing = true
		if _fight_rng.randf() < float(_ai.guard_answer) and combat.start_block(-rig.global_basis.z):
			_guard_hold = 0.30
			_guard_cooldown = 0.9
	if answerable and not combat.blocking and not _step_answered_swing \
			and _step_cooldown <= 0.0 and dodge.can_step(is_on_floor(), false):
		_step_answered_swing = true
		if _fight_rng.randf() < float(_ai.step_chance):
			var tangent := Vector3(-direction.z, 0.0, direction.x)
			if skeleton_index % 2 != 0:
				tangent = -tangent
			if dodge.try_step(tangent, is_on_floor(), false):
				_step_cooldown = float(_ai.step_gap)
	if rig.has_melee("right"):
		_committed_footwork()
		_enter_state("STRIKE" if _swing_pending else "RECOVER")
		return
	if _try_ability(distance):
		_enter_state("CAST")
		_move_intent = Vector3.ZERO
		_move_speed = 0.0
		_facing_intent = Vector3.ZERO
		return
	var want_bow: bool = _main_item.begins_with("bow_") and distance > BLADE_RANGE
	if combat.attack_progress >= 0.999 and not combat.blocking and _cast_intent <= 0.0:
		if want_bow and rig.weapon != "bow":
			_equip_mode("bow")
		elif not want_bow and rig.weapon == "bow":
			_equip_mode("sword")
	if rig.weapon == "bow":
		_bow_step(distance, direction)
		_enter_state("CIRCLE" if rig.phase == "READY" else "SHOOT")
	else:
		_blade_step(distance, direction)
		if combat.blocking:
			_enter_state("GUARD")
		elif rig.is_melee():
			_enter_state("STRIKE" if _swing_pending else "RECOVER")
		else:
			_enter_state("CIRCLE")


func _equip_mode(mode: String) -> void:
	if rig.weapon == mode:
		return
	rig.set_weapon(mode)
	if mode != "bow":
		if _issued_staff >= 0:
			rig.set_staff(_issued_staff, true)
		if _issued_shield:
			rig.set_shield(true)
	_applied_weapon = str(rig.weapon)
	if authoritative and not replica:
		_roll_ability()


func _enter_state(next: String) -> void:
	if state != next:
		state = next
		_state_time = 0.0


func _pace(base: float) -> float:
	return base * float(_ai.speed)


func _bow_step(distance: float, direction: Vector3) -> void:
	if rig.phase == "READY" and (not _has_sight(_target) or not _clear_shot_from(rig.get_arrow_origin(), _target)):
		_move_intent = _steer(direction, _target.global_position)
		_move_speed = _pace(5.8)
		return
	if distance < BOW_MIN_RANGE:
		_move_intent = _steer(-direction)
		_move_speed = _pace(5.4)
	elif rig.draw_amount > 0.0 or rig.phase in ["DRAWING", "HOLDING"]:
		var tangent := Vector3(-direction.z, 0.0, direction.x) * 0.35
		if skeleton_index % 2 != 0:
			tangent = -tangent
		_move_intent = _steer(tangent)
		_move_speed = _pace(1.4)
	else:
		_move_intent = _steer(direction, _target.global_position)
		_move_speed = _pace(4.6)
	if combat.can_draw() and _cast_intent <= 0.0 and _has_sight(_target):
		combat.begin_draw()
	elif rig.draw_amount >= 0.92 and rig.phase in ["DRAWING", "HOLDING"]:
		combat.release_draw()


func _blade_step(distance: float, direction: Vector3) -> void:
	var reach: float = rig.melee_reach("right")
	if distance > reach * 0.80:
		_move_intent = _steer(direction, _target.global_position)
		_move_speed = _pace(5.8)
		return
	var tangent := Vector3(-direction.z, 0.0, direction.x) * 0.55
	if skeleton_index % 2 != 0:
		tangent = -tangent
	_move_intent = _steer(tangent) * tangent.length()
	_move_speed = _pace(2.6)
	if _attack_cooldown <= 0.0 and _cast_intent <= 0.0 \
			and combat.attack_progress >= 0.999 and not combat.blocking \
			and _has_sight(_target):
		var cuts: Array = BLADE_CUTS
		if rig.weapon == "dagger":
			cuts = DAGGER_CUTS
		elif rig.swings_two_handed() or rig.staff_active:
			cuts = HEAVY_CUTS
		var swing: String = cuts[(skeleton_index + _swing_count) % cuts.size()]
		var point := global_position + direction * maxf(distance, 0.5) + Vector3.UP
		combat.set_aim(point)
		if combat.begin_melee("right", swing):
			_swing_count += 1
			_swing_pending = true
			_swing_direction = direction
			_swing_point = point
			_swing_victim = _target
			_committed_footwork()
			_attack_cooldown = float(_ai.swing_gap)


func _committed_footwork() -> void:
	_facing_intent = _swing_direction
	_move_speed = 0.0
	_move_intent = Vector3.ZERO
	match str(rig.melee_variant("right")):
		"stab":
			if _swing_pending and (_swing_point - global_position).dot(_swing_direction) > _shape.radius * 2.0:
				_move_intent = _swing_direction
				_move_speed = _pace(2.2)
		"diagonal_right", "diagonal_left":
			_move_intent = _swing_direction.cross(Vector3.UP)
			if rig.melee_variant("right") == "diagonal_left":
				_move_intent = -_move_intent
			_move_speed = _pace(0.65 if _swing_pending else 1.25)


func _apply_motion(delta: float, facing_direction: Vector3) -> void:
	var desired := _move_intent * _move_speed
	var physical_cast: bool = ability.active and (ability.speed > 0.0 or ability.active_definition.has("strike_leap"))
	var cast_travel: Vector3 = ability.step_velocity(delta)
	var cast_speed := 0.0
	if physical_cast:
		cast_speed = ability.advance_with_lift(delta)
		if not ability.active and not ability.finished_normally:
			cast_travel = Vector3.ZERO
	if physical_cast:
		velocity.x = cast_travel.x
		velocity.z = cast_travel.z
		facing_direction = ability.direction
	elif dodge.active:
		var step_velocity: Vector3 = dodge.velocity()
		velocity.x = step_velocity.x
		velocity.z = step_velocity.z
	else:
		var control := 26.0 if is_on_floor() else 8.0
		velocity.x = move_toward(velocity.x, desired.x, control * delta)
		velocity.z = move_toward(velocity.z, desired.z, control * delta)
	var lift: float = combat.strike_lift(cast_speed, delta, not dodge.active and combat.stagger_time <= 0.0, _strike_support)
	if lift > 0.0:
		velocity.y = lift
		_strike_flight = true
	elif is_on_floor() and velocity.y <= 0.0:
		velocity.y = 0.0
	elif not is_on_floor():
		velocity.y -= (AirJump.STRIKE_GRAVITY if _strike_flight else 18.0) * delta
	if facing_direction.length_squared() > 0.0001:
		basis = Basis(Vector3.UP, lerp_angle(rotation.y, atan2(-facing_direction.x, -facing_direction.z),
			minf(delta * 10.0 * float(_ai.turn), 1.0)))
	var before := global_position
	var was_grounded := is_on_floor()
	if _strike_flight or velocity.length_squared() > 0.0001 or not is_on_floor():
		velocity *= _motion_rate
		move_and_slide()
		if _motion_rate > 0.001:
			velocity /= _motion_rate
	combat.after_strike_move(_strike_flight, not was_grounded and is_on_floor())
	if is_on_floor():
		_strike_flight = false
	if is_finite(bounds):
		position.x = clampf(position.x, -bounds, bounds)
		position.z = clampf(position.z, -bounds, bounds)
	_achieved_velocity = (global_position - before) / maxf(delta, 0.0001)
	if physical_cast and not ability.active:
		velocity.x = 0.0
		velocity.z = 0.0
	_present(_achieved_velocity, delta)


func _present(actual: Vector3, delta: float) -> void:
	rig.set_step(dodge.progress if dodge.active else -1.0, dodge.direction)
	var travel := Vector3(actual.x, 0.0, actual.z)
	var heading := travel
	if combat.blocking:
		var guard: Vector3 = combat.block_normal
		var yaw := atan2(-guard.x, -guard.z)
		if not _facing_intent.is_zero_approx():
			yaw = rotate_toward(yaw, atan2(-_facing_intent.x, -_facing_intent.z),
				delta * 10.0 * float(_ai.turn))
		combat.face_block(Vector3.FORWARD.rotated(Vector3.UP, yaw))
	if not _guard_push.is_zero_approx():
		if travel.dot(_guard_push) > 0.1 and travel.dot(_guard_push) > travel.dot(_move_intent.normalized()):
			heading = Vector3.ZERO
		else:
			_guard_push = Vector3.ZERO
	if heading.length_squared() <= 0.01 and not _facing_intent.is_zero_approx():
		var yaw := rotate_toward(float(rig.global_rotation.y), atan2(-_facing_intent.x, -_facing_intent.z),
			delta * 10.0 * float(_ai.turn))
		heading = Vector3.FORWARD.rotated(Vector3.UP, yaw)
	rig.set_locomotion(actual, is_on_floor(), heading)
	combat.set_motion(actual, travel.length_squared() > 0.16, is_on_floor())


func _on_melee_sweep(hand: String, _a: Vector3, _b: Vector3, _c: Vector3, _d: Vector3, _radius: float) -> void:
	if hand != "right" or not _swing_pending or not authoritative or replica or not alive:
		return
	_swing_pending = false
	_enter_state("RECOVER")
	_resolve_melee()


func _resolve_melee() -> void:
	var victim := _swing_victim
	if not _target_alive(victim) or not _has_sight(victim):
		return
	var to_target: Vector3 = victim.global_position - global_position
	if absf(to_target.y) >= _shape.height:
		return
	to_target.y = 0.0
	if to_target.length() > rig.melee_reach("right") + 0.45:
		return
	var min_dot := 0.15 if rig.is_diagonal_swing("right") else 0.80
	if to_target.length_squared() > 0.0001 and (-rig.global_basis.z).dot(to_target.normalized()) < min_dot:
		return
	var damage := _melee_damage()
	if damage > 0.0:
		_land_damage(victim, damage)


func _melee_damage() -> float:
	if rig.weapon == "bow":
		return 0.0
	return float(rig.swing_damage("right")) * _outgoing_scale()


func _outgoing_scale() -> float:
	return damage_scale * float(_ai.blow)


func _land_damage(victim: Node3D, base_damage: float, element := Elements.PHYSICAL) -> float:
	if base_damage <= 0.0 or not _target_alive(victim):
		return 0.0
	if is_instance_valid(crew):
		return crew.deal_damage(victim, base_damage, element)
	return 0.0


# --- simple weapon abilities -----------------------------------------------

func _try_ability(distance: float) -> bool:
	if ability_id.is_empty() or _cast_wait > 0.0 or ability == null or ability.active:
		return false
	if not _target_alive(_target):
		return false
	var definition := AbilityRules.by_id(ability_id)
	if definition.is_empty() or distance > _cast_reach(definition) or not _has_sight(_target):
		return false
	var kind := str(definition.get("effect", {}).get("kind", ""))
	if kind in ["barrage", "volley", "piercing_shot"] and rig.weapon == "bow" \
			and not _clear_shot_from(rig.get_arrow_origin(), _target):
		return false
	if not AbilityRules.fits_rig(definition, rig) or combat.blocking:
		return false
	_cast_aim = _aim_point(_target, distance)
	combat.set_aim(_cast_aim)
	_cast_intent = CAST_HOLD
	var answer: Dictionary = ability.activate_enemy(definition)
	if bool(answer.get("ok", false)):
		_cast_intent = 0.0
		_cast_wait = CAST_GAP
		return true
	if str(rig.phase) == "READY":
		_cast_intent = 0.0
		_cast_wait = 0.75
	return false


func _cast_reach(definition: Dictionary) -> float:
	var effect: Dictionary = definition.get("effect", {})
	match str(effect.get("kind", "")):
		"melee_arc", "melee_ring", "melee_wave":
			return _beat_radius(effect)
		"projectile":
			return CAST_SPELL_REACH
	return CAST_ARROW_REACH


func _beat_radius(effect: Dictionary) -> float:
	return maxf(float(effect.get("radius", 1.7)), float(rig.melee_reach("right")))


func _on_ability_cue(id: String, cue: String, index: int) -> void:
	if not authoritative or not alive or replica or ability == null or not ability.active:
		return
	if str(ability.active_id) != id:
		return
	var definition: Dictionary = ability.active_definition
	if definition.is_empty():
		return
	var effect: Dictionary = definition.get("effect", {})
	var aim: Vector3 = _cast_aim if _cast_aim != Vector3.ZERO else rig.global_position - rig.global_basis.z
	if str(effect.get("kind", "")) == "projectile":
		_cast_spell(definition, aim)
		return
	var bow := str(effect.get("kind", "")) in ["barrage", "volley", "piercing_shot"]
	if bow:
		if rig.weapon != "bow":
			return
		rig.aim_at(aim)
		rig.refresh_bow_pose()
	var heading: Vector3 = rig.get_arrow_origin().direction_to(aim) if bow else _cast_forward()
	if not AbilitySignatures.folded_bow(definition, index):
		AbilitySignatures.cue(_fx_parent(), rig, definition, cue, index, heading, aim)
		sign_performed.emit(definition, cue, index, heading, aim)
	match str(effect.get("kind", "")):
		"barrage", "volley", "piercing_shot":
			_cast_arrows(definition, index)
		"melee_arc", "melee_ring":
			_cast_blade(definition, cue, index)
		"melee_wave":
			_cast_wave(definition, cue, index)


func _cast_forward() -> Vector3:
	var forward := _cast_aim - global_position if _cast_aim != Vector3.ZERO else -global_basis.z
	forward.y = 0.0
	return forward.normalized() if forward.length_squared() > 0.0001 else Vector3.FORWARD


func _fx_parent() -> Node3D:
	var parent := get_parent()
	return parent if parent is Node3D else self


func _cast_damage(definition: Dictionary) -> float:
	return AbilityRules.damage_for(definition, rig) * _outgoing_scale()


func _cast_blade(definition: Dictionary, cue: String, index: int) -> void:
	if cue == "wind" or cue == "dash":
		return
	var effect: Dictionary = definition.get("effect", {})
	var radius := _beat_radius(effect)
	var arc := float(effect.get("arc_degrees", 360.0))
	var ring := str(effect.get("kind", "")) == "melee_ring" or arc >= 359.0
	var damage := _cast_damage(definition)
	var id := str(definition.id)
	var elem := str(definition.get("element", Elements.PHYSICAL))
	for victim in _beat_victims(global_position, radius, arc, ring):
		if _land_damage(victim, damage, elem) > 0.0:
			var at := _target_center(victim)
			var normal := at.direction_to(global_position + Vector3.UP * 0.95)
			sign_contact.emit(id, "impact", index, at, normal)


func _cast_wave(definition: Dictionary, cue: String, index: int) -> void:
	if cue != "wave":
		return
	var effect: Dictionary = definition.get("effect", {})
	var scales: Array = effect.get("wave_scales", [])
	var share := float(scales[index]) if index < scales.size() else 1.0
	var radius := _beat_radius(effect)
	var arc := float(effect.get("arc_degrees", 130.0))
	var per_wave := maxi(1, int(effect.get("victims_per_wave", 3)))
	var damage := _cast_damage(definition) * share
	var elem := str(definition.get("element", Elements.PHYSICAL))
	var struck := 0
	for victim in _beat_victims(global_position, radius, arc, false):
		if struck >= per_wave:
			break
		if _land_damage(victim, damage, elem) > 0.0:
			var at := _target_center(victim)
			sign_contact.emit(str(definition.id), "impact", index, at, at.direction_to(global_position + Vector3.UP * 0.95))
			struck += 1


func _cast_arrows(definition: Dictionary, index: int) -> void:
	if rig.weapon != "bow":
		return
	var effect: Dictionary = definition.get("effect", {})
	var kind := str(effect.get("kind", ""))
	var origin: Vector3 = rig.get_arrow_origin()
	var base := _cast_aim - origin
	if base.length_squared() < 0.0001:
		base = -rig.global_basis.z
	var profile: Dictionary = Archer.BOW_DATA[clampi(int(rig.bow_index), 0, Archer.BOW_DATA.size() - 1)]
	var speed := float(profile.speed) * float(effect.get("arrow_speed_scale", 1.0))
	var pierce := int(effect.get("pierce", 0))
	var shots := maxi(1, int(effect.get("shots", 1))) if kind == "volley" else 1
	var power: float = crew.power_scale() if is_instance_valid(crew) else 1.0
	var damage: float = _cast_damage(definition) * power
	var excluded: Array[RID] = [get_rid()]
	if is_instance_valid(rig.active_shield):
		excluded.append(rig.active_shield.get_rid())
	for shot in shots:
		var pattern := index if kind == "barrage" else shot
		var offsets: Vector2 = AbilityFx.shot_offsets(definition, pattern)
		var direction := AbilityFx.rotate_direction(base, offsets.x, offsets.y).normalized()
		var arrow := Arrow.new()
		arrow.source_id = combat.source_id
		arrow.ability_id = str(definition.id)
		arrow.hostile_visuals = false
		arrow.ability_index = pattern
		arrow.shooter = self
		arrow.hit_mask = HIT_MASK
		arrow.authoritative_damage = true
		_fx_parent().add_child(arrow)
		arrow.launch(origin, direction, speed, damage, excluded, origin, pierce)


func _cast_spell(definition: Dictionary, aim: Vector3) -> void:
	var effect: Dictionary = definition.get("effect", {})
	var power: float = crew.power_scale() if is_instance_valid(crew) else 1.0
	var base_damage := _cast_damage(definition)
	var elem := str(definition.get("element", Elements.PHYSICAL))
	var excluded: Array[RID] = [get_rid()]
	if is_instance_valid(rig.active_shield):
		excluded.append(rig.active_shield.get_rid())
	var ray := SpellProjectile.cast_ray(self, aim, excluded, HIT_MASK)
	var spell := SpellProjectile.new()
	spell.performance_id = str(definition.id)
	spell.hostile_visuals = false
	spell.kind = str(effect.get("projectile", "bone_spear"))
	spell.element = elem
	spell.hit_mask = HIT_MASK
	spell.shooter = self
	spell.source_id = combat.source_id
	spell.authoritative_damage = true
	_fx_parent().add_child(spell)
	spell.launch(ray.at, ray.direction, float(effect.get("speed", 22.0)),
		base_damage * power, excluded, HIT_MASK, true, global_position,
		float(effect.get("radius", 3.0)), int(effect.get("pierce", 0)))
	spell_released.emit(spell)
	spell.detonated.connect(_on_spell_detonated.bind(base_damage, elem, spell))


func _on_spell_detonated(centre: Vector3, _direction: Vector3, base_damage: float, elem: String, spell) -> void:
	if not is_instance_valid(spell) or not is_instance_valid(crew):
		return
	var radius := float(spell.blast_radius)
	if radius <= 0.0 or base_damage <= 0.0:
		return
	for victim in _beat_victims(centre, radius, 360.0, true, spell._victims):
		_land_damage(victim, base_damage, elem)


func _on_bow_released(origin: Vector3, direction: Vector3, speed: float, charge: float) -> void:
	if not authoritative or not alive or not direction.is_finite() or direction.length_squared() < 0.01:
		return
	var power: float = crew.power_scale() if is_instance_valid(crew) else 1.0
	var damage: float = Combat.damage_for(rig.bow_index, charge) * _outgoing_scale() * power
	var arrow := Arrow.new()
	arrow.source_id = combat.source_id
	arrow.shooter = self
	arrow.hostile_visuals = false
	arrow.hit_mask = HIT_MASK
	arrow.authoritative_damage = true
	_fx_parent().add_child(arrow)
	var excluded: Array[RID] = [get_rid()]
	if is_instance_valid(rig.active_shield):
		excluded.append(rig.active_shield.get_rid())
	arrow.launch(origin, direction.normalized(), speed, damage, excluded)
	var holder := _fx_parent()
	while holder != null and not holder.has_method("_keep_projectile"):
		holder = holder.get_parent()
	if holder != null:
		holder.call("_keep_projectile", arrow)


func _beat_victims(centre: Vector3, radius: float, arc: float, ring: bool,
		already_contacted: Dictionary = {}) -> Array[Node3D]:
	var out: Array[Node3D] = []
	if not is_instance_valid(crew):
		return out
	var forward := _cast_forward()
	var right := forward.cross(Vector3.UP)
	var half := deg_to_rad(clampf(arc, 0.0, 360.0)) * 0.5
	for candidate: Node3D in crew.enemies_near(centre, radius):
		if out.size() >= CAST_MAX_VICTIMS:
			break
		if already_contacted.has(candidate.get_instance_id()):
			continue
		var offset := candidate.global_position - centre
		offset.y = 0.0
		if not ring and half < PI - 0.01 and offset.length_squared() > 0.0001:
			if absf(atan2(offset.dot(right), offset.dot(forward))) > half:
				continue
		out.append(candidate)
	return out


# --- defense & death -------------------------------------------------------

func receive_melee(amount: float, source_id: int, attacker_position: Vector3, headshot: bool = false) -> int:
	DamageNumbers.begin_hit(self)
	if not alive or replica:
		return Combat.DEFENSE_NONE
	var outcome: int = combat.resolve_melee_defense(attacker_position)
	if outcome == Combat.DEFENSE_PARRY:
		return outcome
	if outcome == Combat.DEFENSE_BLOCK or outcome == Combat.DEFENSE_WEAK_BLOCK:
		stamina = maxf(0.0, stamina - combat.block_stamina_cost())
		var push := global_position - attacker_position
		push.y = 0.0
		if push.length_squared() > 0.000001:
			push = push.normalized() * Combat.BLOCK_PUSH_SPEED
			_guard_push = push.normalized()
			velocity.x = push.x
			velocity.z = push.z
		if outcome == Combat.DEFENSE_WEAK_BLOCK:
			take_damage(amount * Combat.WEAK_BLOCK_DAMAGE_SCALE, source_id, headshot, false)
		return outcome
	take_damage(amount, source_id, headshot)
	return Combat.DEFENSE_NONE


func take_damage(amount: float, source_id: int, headshot: bool = false, _react: bool = true) -> void:
	DamageNumbers.begin_hit(self)
	if not alive or replica:
		return
	var applied := amount * Hitbox.damage_multiplier(headshot)
	var before := health
	health = maxf(0.0, health - applied)
	HitFeedback.paid(self, before, health, rig)
	if health <= 0.0:
		_die(true)


func stagger(seconds: float) -> void:
	if not alive:
		return
	_swing_pending = false
	combat.stagger(seconds)
	rig.set_hit_react(seconds)
	dodge.reset()
	velocity.x = 0.0
	velocity.z = 0.0


func dismiss() -> void:
	if _death_handled:
		return
	_death_handled = true
	alive = false
	MinionImmolation.clear(self)
	if is_instance_valid(_timer_label):
		_timer_label.visible = false
	remove_from_group(GROUP)
	collision_layer = 0
	if is_inside_tree() and get_parent() is Node3D:
		Feedback.emit(get_parent(), "raise_dead", "impact", global_position + Vector3.UP * 0.85, Vector3.UP, 0.65, 0.35)
	queue_free()


func _die(announce: bool) -> void:
	if _death_handled:
		return
	HitFeedback.stop(self)
	MinionImmolation.clear(self)
	_death_handled = true
	alive = false
	if is_instance_valid(_timer_label):
		_timer_label.visible = false
	remove_from_group(GROUP)
	_enter_state("DEAD")
	_swing_pending = false
	_achieved_velocity = Vector3.ZERO
	velocity = Vector3.ZERO
	collision_layer = 0
	collision_mask = 1
	combat.stop()
	ability.cancel()
	dodge.reset()
	if is_instance_valid(rig):
		rig.enter_corpse_pose()
	var fall_dir := CorpsePhysics.fall_direction(self, velocity)
	var limp = CorpsePhysics.start_limp(_body, fall_dir) if is_instance_valid(_body) else null
	if limp != null:
		var fall := create_tween()
		fall.tween_interval(0.5)
		CorpseHold.append(fall, self)
	elif is_instance_valid(_body):
		var fall := create_tween()
		fall.tween_property(_body, "rotation:z", PI * 0.47, 0.5)
		CorpseHold.append(fall, self)
	if announce:
		died.emit(self)


# --- replica presentation --------------------------------------------------

func apply_replica_state(pos: Vector3, vel: Vector3, yaw: float, grounded: bool,
		hp: float, weapon_mode: String, anim: Dictionary) -> void:
	global_position = pos
	velocity = vel
	basis = Basis(Vector3.UP, yaw)
	health = hp
	_received_pose = true
	if weapon_mode in ["bow", "sword", "dagger"] and weapon_mode != _applied_weapon:
		_equip_mode(weapon_mode)
	rig.receive_locomotion(vel, grounded)
	rig.apply_animation_state(anim)
	if anim.phase == "ABILITY":
		ability.apply_snapshot({"active": true, "ability": int(anim.draw) >> 1,
			"time": anim.time, "mobile": bool(int(anim.draw) & 1)})
	elif ability.active:
		ability.apply_snapshot({})


# --- helpers ---------------------------------------------------------------

func _target_alive(candidate) -> bool:
	if not is_instance_valid(candidate) or candidate.is_queued_for_deletion():
		return false
	if candidate.has_method("receive_training_hit"):
		return true
	return candidate.get("alive") == true and candidate.get("downed") != true


func _target_center(unit: Node3D) -> Vector3:
	return unit.get_aim_position() if unit.has_method("get_aim_position") else unit.global_position + Vector3.UP


func _target_attacking(candidate: Node3D) -> bool:
	if not is_instance_valid(candidate):
		return false
	var other = candidate.get("combat")
	if other != null:
		var progress = other.get("attack_progress")
		if progress != null and float(progress) < 0.999:
			return true
	var other_state = candidate.get("state")
	return str(other_state) in ["WINDUP", "STRIKE"]


func _aim_point(candidate: Node3D, distance: float) -> Vector3:
	var point := _target_center(candidate)
	var speed := float(Archer.BOW_DATA[rig.bow_index].speed)
	var travel := distance / maxf(speed, 1.0)
	var tv = candidate.get("velocity")
	if typeof(tv) == TYPE_VECTOR3:
		point += tv * travel * float(_ai.lead)
	return point


func _has_sight(candidate: Node3D) -> bool:
	return is_instance_valid(candidate) and _clear_shot_from(global_position + Vector3.UP * 1.35, candidate)


func _clear_shot_from(origin: Vector3, candidate: Node3D) -> bool:
	_query.from = origin
	_query.to = _target_center(candidate)
	return get_world_3d().direct_space_state.intersect_ray(_query).is_empty()


func _steer(direction: Vector3, goal := Vector3.INF) -> Vector3:
	return _steering.steer(self, direction, _collider.position.y, _shape.radius, goal)


func _floor_height(point: Vector3) -> float:
	_floor_query.from = point + Vector3.UP * 1.2
	_floor_query.to = point - Vector3.UP * 2.6
	var hit := get_world_3d().direct_space_state.intersect_ray(_floor_query)
	return float(hit.position.y) if not hit.is_empty() else global_position.y
