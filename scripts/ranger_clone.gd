extends CharacterBody3D
## Host-authoritative ranger clone: a crimson-black mirror of the player that
## fights with a random paperdoll kit. The body keeps the player rig and combat
## clocks, so it draws, cuts, guards and parries exactly like a ranger; the AI is
## the arena bot's range discipline plus a guard reaction and a sidestep.
##
## The frontier and the delve both own it:
## - frontier: `attack_mode = "scene"` routes melee through `attacked`, so the
##   controller resolves the live ranger's guard and damage;
## - delve: `attack_mode = "direct"` strikes the delve actor and reports the
##   outcome through `struck`, on the same contract as every other mob.

signal defeated(enemy: Node3D, reward: int)
signal attacked(attacker: CharacterBody3D, amount: float, victim: Node3D)
signal arrow_fired(origin: Vector3, direction: Vector3, speed: float, damage: float)
signal sign_performed(definition: Dictionary, cue: String, index: int, heading: Vector3, aim: Vector3)
signal sign_contact(id: String, event: String, index: int, at: Vector3, normal: Vector3)
signal spell_released(spell: Node3D)
signal died(clone)
signal struck(target, amount: float, position: Vector3, outcome)
signal overhead_landed

const Archer = preload("res://scripts/archer.gd")
const Combat = preload("res://scripts/combat.gd")
const NetReplication = preload("res://scripts/net_replication.gd")
const Arrow = preload("res://scripts/arrow.gd")
const Hitbox = preload("res://scripts/hitbox.gd")
const DamageNumbers = preload("res://scripts/damage_numbers.gd")
const CombatReceipts = preload("res://scripts/warband/combat_receipts.gd")
const BloodFx = preload("res://scripts/blood_fx.gd")
const HitFeedback = preload("res://scripts/vfx/hit_feedback.gd")
const CorpseHold = preload("res://scripts/corpse_hold.gd")
const CorpsePhysics = preload("res://scripts/corpse_physics.gd")
const DodgeStep = preload("res://scripts/dodge_step.gd")
const Stamina = preload("res://scripts/stamina.gd")
const State = preload("res://scripts/player_state.gd")
const MobSenses = preload("res://scripts/mob_senses.gd")
const MobSteering = preload("res://scripts/mob_steering.gd")
const MobWander = preload("res://scripts/mob_wander.gd")
const MobLod = preload("res://scripts/mob_lod.gd")
const Elements = preload("res://scripts/elements.gd")
const CloneAi = preload("res://scripts/clone_ai.gd")
const AbilityRunner = preload("res://scripts/ability_runner.gd")
const AirJump = preload("res://scripts/warband/air_jump_state.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const AbilityFx = preload("res://scripts/ability_fx.gd")
const AbilitySignatures = preload("res://scripts/ability_signatures.gd")
const EnemyAbilityVfx = preload("res://scripts/vfx/enemy_ability_vfx.gd")
const SpellProjectile = preload("res://scripts/spell_projectile.gd")
const RankBody = preload("res://scripts/roguelite/elites/rank_body.gd")
const MobArchetypes = preload("res://scripts/roguelite/elites/mob_archetypes.gd")

## The catalog measures the blade on a ranger. The enlarged clone carries
## that same blade on its scaled hand socket; decisions and contact must agree.
class CloneRig extends Archer:
	# The rig independently emits blade sweeps and arrow releases. Hold
	# its clock too, without changing the culler's processing switches.
	var element_frozen := false

	func advance_animation(delta: float) -> void:
		if not element_frozen:
			super(delta)

	func melee_reach(hand: String = "") -> float:
		return super(hand) * body_scale()

const MAX_HEALTH := 100.0
const GOLD := 14
const KIND := 8
const BODY_RADIUS := 0.30
const BODY_HEIGHT := 1.80
## The heavy blade returns to its overhead between sweeps; lighter pieces can
## thrust off either side. The rig supplies each cut's duration and hit window.
const BLADE_CUTS := ["diagonal_right", "stab", "diagonal_left", "overhead"]
const HEAVY_CUTS := ["diagonal_right", "overhead", "diagonal_left", "overhead"]
const DAGGER_CUTS := ["stab", "diagonal_left", "stab", "overhead"]
## Inside this distance the clone puts the bow away and closes to blade reach,
## so a party is never kept at arm's length by a circling archer.
const BLADE_RANGE := 11.0
## The bow only fires backwards of this: closer than that the clone advances
## through its own shot lane instead of backing off.
const BOW_MIN_RANGE := 6.0
## The brain's own clocks - swing cadence, guard share, reaction delay, sidestep
## cadence, pace, turn, sight, bow lead and blow weight - are `CloneAi`'s: this
## body reads one tier and spends it, so the pit can be retuned without touching a
## clock. The rig's telegraph and strike are its clip's and stay as authored.

## The item skills a clone may roll for itself. A clone is a duellist with a
## ranger's kit, so it performs the beats that are a blade, a bow or a staff: the
## shapes this body can aim and the scene can resolve from its own `attacked`
## road. Enemy skills share the same authored attack definitions as players.
const CASTABLE_KINDS := AbilityRules.AI_KINDS
## One beat's reach for a ground skill is its radius; an aimed one is allowed to
## pick a body out of the middle distance.
const CAST_ARROW_REACH := 28.0
const CAST_SPELL_REACH := 26.0
## Bodies one clone beat may reach, on top of what the definition asks for: a pit
## of four bodies does not need a skill that sweeps a crowd of twelve.
const CAST_MAX_VICTIMS := 6
## How long a clone that has decided to cast holds its hands off its blade. A cut
## is performed from a whole stance, so the brain reserves the body: no new swing
## starts until the clip it is already inside has finished, and if the stance never
## comes the hold expires and the fight carries on.
const CAST_HOLD := 1.2

## What a clone is issued, one rung per depth block - one block is ten levels,
## `stage_index + 1` in the director - so the kit steps on the same beat the run
## does and never mid-block. A body in the first block carries what an unblooded
## ranger can lift: a short bow, a plain blade, a dagger, leather or cloth. Mail
## arrives in the second block, plate in the third, the long bow and the great
## sword in the fourth, and the fire staff at the fifth and every block after.
## `armor` indexes `ArmorData.SET_IDS` (0 leather, 1 mail, 2 plate, 3 cloth).
const DEPTH_KIT := [
	{  # depth 1 - levels 1..10
		"main": ["bow_short", "sword_short", "dagger_iron"],
		"armor": [0, 3],
	},
	{  # depth 2 - levels 11..20: the recurve, the arming sword, the bone staff
		"main": ["bow_short", "bow_recurve", "sword_short", "sword_arming",
			"dagger_iron", "staff_bone"],
		"armor": [0, 1, 3],
	},
	{  # depth 3 - levels 21..30: the great sword, and plate on the body
		"main": ["bow_short", "bow_recurve", "sword_short", "sword_arming",
			"sword_great", "dagger_iron", "staff_bone"],
		"armor": [0, 1, 2, 3],
	},
	{  # depth 4 - levels 31..40: the long bow
		"main": ["bow_short", "bow_recurve", "bow_long", "sword_short",
			"sword_arming", "sword_great", "dagger_iron", "staff_bone"],
		"armor": [0, 1, 2, 3],
	},
	{  # depth 5 - levels 41 and on: the fire staff
		"main": ["bow_short", "bow_recurve", "bow_long", "sword_short",
			"sword_arming", "sword_great", "dagger_iron", "staff_fire",
			"staff_bone"],
		"armor": [0, 1, 2, 3],
	},
]
const OFF_POOL := ["shield_buckler","shield_kite","shield_tower"]
const FOCUS_POOL := ["focus_tome","focus_skull"]

var kind := KIND
var clone_id := 0
## How deep the body stands, and the only thing its kit is picked by: a shallow
## clone is issued a short bow or a plain blade, a deep one the great weapons and
## the plate. The run's own curve scales the pool, so depth is not a second pool.
var depth := 1
## What one of its blows is worth against a ranger's own. A clone carries a real
## kit and hits with it; the island sets this so a wave of them is a fight and not
## a firing squad.
var damage_scale := 1.0
## Which `CloneAi` tier this body fights on. `-1` takes the session's tier when
## `configure` runs; a spawner that wants a body of its own writes it first.
var ai_tier := -1
## The resolved knobs, read every tick. A clone is born on `Hard` and is never
## left with an empty table, so a body built without `configure` still fights.
var _ai: Dictionary = CloneAi.profile(CloneAi.DEFAULT_TIER)
## The item skill this body rolled for itself when its kit was issued (empty
## below `Medium`, where the tier performs nothing), and the runner that owns the
## beat: the stamina, the committed pose and the cue clock.
var ability_id := ""
var ability
## The brain's own wait between attempts, not a skill cooldown.
var _cast_wait := 0.0
## Seconds left on a decided performance: while it runs the hands keep off the
## blade so the stance the skill needs can arrive.
var _cast_intent := 0.0
var _cast_aim := Vector3.ZERO
var authoritative := true
var replica := false
var auto_ai := true
var attack_mode := "scene"
var bounds := 143.0
var alive := true
var _impact_force := Vector3.ZERO
var health := MAX_HEALTH
var max_health := MAX_HEALTH
var _hit_serial := 0
var _hit_feedback: Node
var _stream_left := -1
## Slot of the ranger whose damage landed last.
var last_hitter := -1
var stamina := Stamina.MAX
var state := "IDLE"
var targets: Array = []
## The director owns the wave roster. Its order survives the frontier's
## awareness radius and leash, but doesn't grant a usable shot through rock.
var wave_pursuit := false
var fallback_target
var home := Vector3.ZERO
var aggro_range := 30.0
var leash := 42.0
var rig
var combat
var dodge

var _main_item := "sword_short"
var _issued_shield := false
var _issued_staff := -1
var _fight_rng := RandomNumberGenerator.new()
var _target
var _retarget := 0.0
var _guard_hold := 0.0
var _guard_cooldown := 0.0
## Set once this blow has had its one guard answer rolled, so the decision is not
## re-asked every frame the attacker's swing is in the air: a fifth of a chance
## polled sixty times a second is a certainty.
var _guard_answered_swing := false
## The same, for the sidestep: a share polled every frame is a certainty too.
var _step_answered_swing := false
## How long this attacker's wind-up has been in the air, against the tier's
## `reaction`: a clone slower to notice never answers a short one at all.
var _threat_clock := 0.0
var _step_cooldown := 0.0
var _attack_cooldown := 0.0
var _state_time := 0.0
var _swing_pending := false
var _swing_count := 0
var _swing_direction := Vector3.FORWARD
var _swing_point := Vector3.ZERO
var _swing_victim
var _move_intent := Vector3.ZERO
var _move_speed := 0.0
var _facing_intent := Vector3.ZERO
var _achieved_velocity := Vector3.ZERO
var _motion_rate := 1.0
var _guard_push := Vector3.ZERO
var _strike_flight := false
var _strike_support := KinematicCollision3D.new()
var _net_grounded := true
var _net_position := Vector3.ZERO
var _received_pose := false
## Buffered server states for the replica's delayed render.
var _timeline = NetReplication.mob_timeline()
var _death_handled := false
var _body: Node3D
var _collider: CollisionShape3D
var _rank_size := 1.0
var _rank_pace := 1.0
var _rank_power := 1.0
var _rite_held := false
var _shape: CapsuleShape3D
var _query := PhysicsRayQueryParameters3D.new()
var _floor_query := PhysicsRayQueryParameters3D.new()
var _steering := MobSteering.new()
## The cry the pack raised or the blow that named its striker. The clone hunts
## those bodies past its aggro range and leash until the clocks run out.
var _senses := MobSenses.new()
## The stretch of trail this clone patrols when nothing is in sight.
var _wander := MobWander.new()
## Tick budget: the further from the nearest ranger, the rarer the tick.
var _lod := MobLod.new()
## Presentation band last applied (0 shadowed, 1 animate-only, 2 resting).
var _present_band := -1
## Distance to the eye this machine draws through (`MobCuller.view_distance`), or
## -1 while nothing has measured it: what a body is drawn at is that camera's
## business, what it is simulated at is every soul's.
var _view_distance := -1.0
## Parked by `MobCuller`: no tick, no draw, no state change while it is true.
var dormant := false
## Whether this clone has already called the pack to the fight.
var _woke := false


func _ready() -> void:
	name = "RangerClone"
	collision_layer = 2
	collision_mask = 1
	# One slide per move: the clone steers its own lane.
	max_slides = 2
	# A body on a slope must keep its horizontal motion: the default stop
	# cancels it the moment the ground tilts, which read as crawling.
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
	_body.name = "CloneBody"
	add_child(_body)
	rig = CloneRig.new()
	# configure() dresses both authority and replica with the issued kit, including
	# the bow/blade pair the brain can swap between. Don't construct the armoury.
	rig.sparse_props = true
	rig.name = "RangerRig"
	_body.add_child(rig)
	rig.set_ground_sampler(_floor_height)
	combat = Combat.new()
	add_child(combat)
	combat.setup(rig, global_position + Vector3(0,1.2,0))
	combat.actor = self
	# The clone's damage is resolved by its owner scene, never by the shared
	# sweep: the frontier player body is not a Combat actor.
	combat.damage_enabled = false
	combat.target_mask = 0
	combat.shot.connect(_on_bow_released)
	rig.melee_sweep.connect(_on_melee_sweep)
	# The skill runner is the shared one, on the same contract as a ranger's: it
	# owns *when* a beat happens and this body owns *what* it does, because a
	# clone's beats land on rangers and not on the wood's mobs.
	ability = AbilityRunner.new()
	ability.name = "CloneAbility"
	add_child(ability)
	ability.setup(self, rig, combat, 5.8)
	ability.cue.connect(_on_ability_cue)
	ability.activated.connect(_on_ability_activated)
	ability.finished.connect(func(id: String):
		EnemyAbilityVfx.cancel(rig)
		if not ability.finished_normally and (AbilityRules.Traits.of(AbilityRules.by_id(id)) & AbilityRules.Traits.Trait.MOVEMENT) != 0:
			velocity.x = 0.0
			velocity.z = 0.0)
	dodge = DodgeStep.new()
	add_child(dodge)
	_query.collision_mask = 1
	_floor_query.collision_mask = 1
	# Clones answer and raise the same pack alarm as every other wilderness
	# body, so a woken wave fights together.
	add_to_group(MobSenses.GROUP)


func apply_rank(boss: bool) -> void:
	if not is_node_ready():
		await ready
	var size := RankBody.size(boss)
	if is_equal_approx(size, _rank_size):
		return
	RankBody.resize_capsule(_collider, size / _rank_size)
	_rank_size = size
	_rank_pace = RankBody.pace(boss)
	_rank_power = RankBody.power(boss)
	rig.set_body_height(size)


## After rank, _pace and _outgoing_scale cover every gait and kit attack
## without editing the shared AI tier or the ability performance clock.
func apply_trial(speed: float, damage: float) -> void:
	_rank_pace *= speed
	damage_scale *= damage
	if damage != 1.0:
		set_meta(&"trial_damage", damage)


func rank_tag_height() -> float:
	return RankBody.tag_height(self, _collider, head_hitbox_center(), head_hit_profile().y)


func hold_elite_rite(active: bool) -> void:
	if replica or not authoritative or not alive or active == _rite_held:
		return
	if not active:
		_rite_held = false
		_set_rite_stance(false)
		if state == "RITE": _enter_state("CIRCLE")
		return
	if state not in ["CIRCLE", "IDLE", "RETURN", "GUARD"] or combat.stagger_time > 0.0:
		return
	# A ready-state decision can precede a numbered shot/sweep by one tick.
	# Disarm it before handing the feet to the external windup.
	_swing_pending = false
	combat.stop()
	dodge.reset()
	_rite_held = true
	_enter_state("RITE")
	_set_rite_stance(true)
	_move_intent = Vector3.ZERO
	_move_speed = 0.0
	velocity.x = 0.0
	velocity.z = 0.0


func _set_rite_stance(active: bool) -> void:
	# A planted half-crouch, not a guard or a second weapon action.
	rig.set_crouch(0.45 if active else 0.0)


func _step_rite_hold(delta: float) -> bool:
	if not _rite_held:
		return false
	if combat.stagger_time > 0.0:
		_enter_state("STAGGER")
		_set_rite_stance(false)
		combat.advance(delta)
	_state_time += delta
	_apply_motion(delta, _facing_intent)
	return true


## `mode` is `"scene"` for the frontier and `"direct"` for the delve.
func configure(id: int, next_depth: int, is_authoritative: bool, mode: String = "scene") -> void:
	clone_id = maxi(0,id)
	depth = maxi(1,next_depth)
	authoritative = is_authoritative
	replica = not is_authoritative
	attack_mode = mode
	auto_ai = mode == "scene"
	rig.element_frozen = false
	# The session's tier unless the spawner named one before configuring: a run
	# that wants a body of its own writes `ai_tier` first, and everything else
	# follows the dial `CloneAi.set_tier` turns.
	if ai_tier < 0:
		ai_tier = CloneAi.current_tier
	ai_tier = CloneAi.clamp_tier(ai_tier)
	_ai = CloneAi.profile(ai_tier)
	_steering.bias = 1.0 if clone_id % 2 == 0 else -1.0
	_lod = MobLod.new(clone_id * 3)
	aggro_range = 40.0 if mode == "direct" else 30.0
	leash = 60.0 if mode == "direct" else 42.0
	_roll_loadout()
	max_health = _pool_health()
	health = max_health
	stamina = Stamina.MAX
	alive = true
	state = "IDLE"
	_state_time = 0.0
	_death_handled = false
	_impact_force = Vector3.ZERO
	_swing_pending = false
	_strike_flight = false
	_swing_count = 0
	_reset_footwork()
	_target = null
	_retarget = 0.0
	_guard_answered_swing = false
	_step_answered_swing = false
	_threat_clock = 0.0
	_attack_cooldown = 0.0
	_step_cooldown = 0.0
	_cast_wait = 0.0
	_cast_intent = 0.0
	_cast_aim = Vector3.ZERO
	ability.reset()
	combat.source_id = 400 + clone_id
	combat.damage_enabled = false
	combat.target_mask = 0
	combat.stop()
	combat.attack_progress = 1.0
	rig.set_hit_react(0.0)
	# Give the group different lead feet and breaths, not different stride
	# lengths: the shared rig's measured walk/jog stride still owns cadence.
	var initial_pose: Dictionary = rig.get_animation_state()
	var offset := fposmod(float(clone_id) * 0.618034,1.0)
	initial_pose.locomotion_phase = offset
	initial_pose.motion_time = offset * 2.0
	rig.apply_animation_state(initial_pose)
	rig.set_roll(-1.0,Vector3.FORWARD)
	rig.set_step(-1.0,Vector3.FORWARD)
	rig.set_slide(-1.0,Vector3.FORWARD)
	rig.set_crouch(0.0)
	_net_position = global_position
	_received_pose = false
	_steering.reset()
	_senses.clear()
	_wander.reset()
	_woke = false
	_body.rotation = Vector3.ZERO
	_body.position = Vector3.ZERO
	_body.visible = true


## Move this body onto another `CloneAi` tier, in place. A live body keeps its
## pool, kit and health - only its brain is retuned - so a menu or a lab can walk
## the ladder while the pit is fighting. Returns the tier now in force.
func set_ai_tier(tier: int) -> int:
	ai_tier = CloneAi.clamp_tier(tier)
	_ai = CloneAi.profile(ai_tier)
	return ai_tier


## The name of the tier this body fights on, for a plate or a log line.
func ai_tier_name() -> String:
	return CloneAi.name_of(ai_tier)


func spawn_at(point: Vector3, facing: Vector3 = Vector3.ZERO) -> void:
	global_position = point
	home = point
	_net_position = point
	_received_pose = true
	velocity = Vector3.ZERO
	alive = true
	health = max_health
	stamina = Stamina.MAX
	_death_handled = false
	_impact_force = Vector3.ZERO
	_swing_pending = false
	_strike_flight = false
	_swing_count = 0
	_reset_footwork()
	_threat_clock = 0.0
	_step_answered_swing = false
	_guard_answered_swing = false
	_cast_wait = 0.0
	_cast_intent = 0.0
	_cast_aim = Vector3.ZERO
	ability.cancel()
	state = "IDLE"
	_state_time = 0.0
	collision_layer = 2
	collision_mask = 1
	_target = null
	_steering.reset()
	_senses.clear()
	_wander.reset()
	_woke = false
	var flat := Vector3(facing.x,0.0,facing.z)
	if flat.length_squared() > 0.0001:
		basis = Basis(Vector3.UP,atan2(-flat.x,-flat.z))


func _reset_footwork() -> void:
	_move_intent = Vector3.ZERO
	_move_speed = 0.0
	_facing_intent = Vector3.ZERO
	_achieved_velocity = Vector3.ZERO
	_guard_push = Vector3.ZERO
	_guard_hold = 0.0
	_guard_cooldown = 0.0
	_net_grounded = true
	_fight_rng.seed = 7109 + clone_id * 7919 + depth * 131
	_timeline.clear()
	_swing_victim = null
	rig.cut_locomotion()
	rig.set_locomotion(Vector3.ZERO,true,Vector3.ZERO)


func get_display_name() -> String:
	return "Ranger clone"


func role() -> String:
	return "ranger"


func get_aim_position() -> Vector3:
	if _rank_size != 1.0:
		return rig._chest.global_position
	return global_position + Vector3(0,1.2,0)


func head_hitbox_center() -> Vector3:
	return rig.head_hitbox_center() if is_instance_valid(rig) else get_aim_position()


func head_hit_profile() -> Vector2:
	return rig.head_hit_profile() if is_instance_valid(rig) else Vector2(0.16,0.12)


func blood_rig() -> Node3D:
	return _body if is_instance_valid(_body) else self


func blood_scale() -> float:
	return _rank_size


func blood_strike_point() -> Vector3:
	if is_instance_valid(rig):
		if _rank_size != 1.0:
			return rig.get_arrow_origin() if rig.weapon == "bow" else rig.get_blade_tip("right")
		return rig.global_position + Vector3(0,1.25,0) - rig.global_basis.z * 0.45
	return get_aim_position()


func blood_weapon_anchor(_hand: String = "") -> Node3D:
	if is_instance_valid(rig) and rig.has_method("active_weapon_node"):
		return rig.active_weapon_node()
	return null


## The catalog id the clone would leave behind: its main-hand piece.
func held_weapon_id() -> String:
	return _main_item


## A patrol is one ranger, not a band: two clones never share a patch.
func wanders_packed() -> bool:
	return false


## How far the patrol strays from the spot it was posted to.
func wander_radius() -> float:
	return 15.0


func pack_family() -> String:
	return "ranger"


## Distance to the closest ranger, for the tick budget.
func _nearest_ranger() -> float:
	var best := INF
	if is_instance_valid(fallback_target):
		best = global_position.distance_squared_to(fallback_target.global_position)
	for candidate in targets:
		if is_instance_valid(candidate):
			best = minf(best, global_position.distance_squared_to(candidate.global_position))
	if best == INF:
		return INF
	return sqrt(best)


## A distant idle rig may sleep; an authoritative attack still needs its
## animation clock (and its strike sample) when the guest is the only witness.
func _cull_presentation(nearest: float) -> void:
	var band := MobLod.band(nearest)
	if not is_instance_valid(rig):
		return
	var tick_rig: bool = band < 2 or (authoritative and not replica and rig.phase != "READY")
	if rig.is_physics_processing() != tick_rig:
		rig.set_physics_process(tick_rig)
		rig.set_process(tick_rig and rig.view_paced)
	if band == _present_band:
		return
	_present_band = band
	if rig.has_method("set_shadow_casting"):
		rig.set_shadow_casting(band == 0)


## The culler's only call into a parked body: one distance check per sweep.
## The pursuit, the bow ladder, the rig sampling and the swept move are all
## behind the physics process `mob_sleep` turns off.
##
## `eye_distance` is measured from every body a soul could be inside - the tick
## budget follows the fight, whoever is in it. `view_distance` is measured from
## this machine's own camera, and is the only one the presentation bands read.
func mob_lod_sweep(eye_distance: float = -1.0, view_distance: float = -1.0) -> void:
	if not alive:
		return
	if view_distance >= 0.0:
		_view_distance = view_distance
	var nearest := eye_distance if eye_distance >= 0.0 else _nearest_ranger()
	_cull_presentation(_present_distance(nearest))
	if not MobLod.dormant(nearest, dormant):
		if dormant:
			mob_wake()
		return
	if dormant:
		return
	if replica or _may_sleep():
		mob_sleep()


## How far this body is from the eye that draws it: the camera on this machine
## when the culler has measured one, and the nearest ranger as the fallback for a
## clone swept without a scene behind it.
func _present_distance(nearest: float) -> float:
	return _view_distance if _view_distance >= 0.0 else nearest


## Only a calm body with its feet down may park. A clone that is hunting has to
## keep running, and one parked mid-air would hang there. A replica runs no AI
## at all, so it parks on distance alone.
func _may_sleep() -> bool:
	return not (wave_pursuit and hunting()) and not _senses.aggressive() and is_on_floor()


## Parked: the clone keeps its loadout, health, patrol and corpse, and loses its
## physics process and its draw call. Nothing outside `MobSenses` can see it
## from here, and the frontier's fog is opaque well before it.
func mob_sleep() -> void:
	if dormant:
		return
	dormant = true
	if not replica:
		# Nothing banked from before the sleep; the first frame back is granted.
		_lod.resume()
		set_physics_process(false)
	visible = false


func mob_wake() -> void:
	if not dormant:
		return
	dormant = false
	_lod.resume()
	set_physics_process(true)
	visible = true
	# Re-apply the presentation band for the distance it woke at.
	_present_band = -1


func assign_territory(shared, ring_slot: int, pack_group: String) -> void:
	_wander.assign(shared, ring_slot, pack_group)


## The pool this body is born with, before any scene's own scale. One place for
## the formula, because `configure` and `apply_difficulty` both set it and two
## copies of the curve are two curves that can drift apart. Depth is *not* in it:
## it already picks the kit, and the run's `life` carries how deep the party is -
## counting depth twice made a level-two clone worth two wardens.
func _pool_health(life: float = 1.0) -> float:
	return maxf(1.0, MAX_HEALTH * maxf(0.01, life))


## The run's floor applied to the body: `life` multiplies the pool its depth gave
## it, and the verb sets from the depth rather than compounding, so a body scaled
## twice is the floor's body, not its square. `rate` is accepted for the shared
## dialect with the devils and spent on nothing: a clone's step and swing clocks
## are its `CloneAi` tier's, and a floor that scaled both would be two hands on
## one dial.
func apply_difficulty(life: float, _rate: float = 1.0) -> void:
	if not alive:
		return
	max_health = _pool_health(life)
	health = max_health


## Commit to a body. A clone's own rule is proximity (`aggro_range`), so a scene
## that hands it a quarry seats it in the roster the brain walks and wakes the
## body: from there the chase, the guard and the swing are the brain's own.
func hunt(target: Node3D) -> void:
	if replica or not authoritative or not alive or not MobSenses.can_target(target) or not _target_alive(target):
		return
	if wave_pursuit and not targets.has(target):
		return
	mob_wake()
	fallback_target = target
	if not targets.has(target):
		targets.append(target)
	_target = target
	# The brain re-picks its quarry on a timer; a body that has just been handed
	# one takes it on its next tick instead of finishing the old interval.
	_retarget = 0.0


## True while the clone is pursuing a living target.
func hunting() -> bool:
	return alive and _engaged(_target)


func _roll_loadout() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9001 + clone_id * 7919 + depth * 131
	# The kit is the depth block's, not the die's and not the level's: a body in
	# the first ten levels is issued what an unblooded clone can lift, and the
	# great blades and the plate only come out in the blocks that follow.
	var rung: Dictionary = DEPTH_KIT[clampi(depth - 1, 0, DEPTH_KIT.size() - 1)]
	var kit: Array = rung.get("main", ["sword_short"])
	var sets: Array = rung.get("armor", [0])
	_main_item = str(kit[rng.randi_range(0,kit.size() - 1)])
	var off := ""
	if _main_item in ["sword_short","sword_arming","dagger_iron"]:
		var roll := rng.randf()
		if roll < 0.35:
			off = str(OFF_POOL[rng.randi_range(0,OFF_POOL.size() - 1)])
		elif roll < 0.45:
			off = str(FOCUS_POOL[rng.randi_range(0,FOCUS_POOL.size() - 1)])
	var pieces := {}
	for slot in ["head","chest","hands","legs","feet"]:
		pieces[slot] = int(sets[rng.randi_range(0,sets.size() - 1)])
	var kit_state := State.build_enemy_loadout(_main_item, off, pieces)
	_issued_shield = bool(kit_state.get("shield",false))
	_issued_staff = int(kit_state.get("staff",-1))
	rig.apply_loadout(kit_state)
	_roll_ability(rng)
	_tint_rig()


## The one item skill this body performs, rolled off the same seed as its kit so
## a replica, a reload and a re-configure all name the same beat. Only the tiers
## from `Medium` up issue one, and only a skill this body's hands can actually
## perform: the grants table fits a skill to the hand that holds it, so a bow
## clone rolls a bow's beats and a greatsword clone rolls the great blade's.
func _roll_ability(rng: RandomNumberGenerator) -> void:
	ability_id = ""
	if not bool(_ai.get("casts", false)):
		return
	var pool: Array[String] = []
	for definition in AbilityRules.ABILITIES:
		var effect: Dictionary = definition.get("effect", {})
		if not CASTABLE_KINDS.has(str(effect.get("kind", ""))):
			continue
		# A skill that sweeps its own lane only reaches it by moving the body
		# (the lunge's dash); this brain commits its beat on the spot, so a
		# travelling skill would cut the air it never crossed.
		if bool(effect.get("path_damage", false)):
			continue
		if not AbilityRules.fits_rig(definition, rig):
			continue
		pool.append(str(definition.get("id", "")))
	if pool.is_empty():
		return
	ability_id = pool[rng.randi_range(0,pool.size() - 1)]


## Clone paint lives on instances. Reuse one tuned copy per source material
## on this rig; never recolour a shared weapon mesh or its ammunition.
func _tint_rig() -> void:
	var red := 0.30 + 0.05 * float(clone_id % 3)
	var black := 0.015 + 0.008 * float(clone_id % 2)
	var palette := {}
	for node in rig.find_children("*", "GeometryInstance3D", true, false):
		if node is MultiMeshInstance3D:
			var batch := node as MultiMeshInstance3D
			if batch.multimesh == null or batch.multimesh.mesh == null:
				continue
			var surface := batch.multimesh.mesh.surface_get_material(0) as StandardMaterial3D
			if surface != null:
				batch.material_override = _clone_paint(surface, red, black, palette)
		elif node is MeshInstance3D:
			var piece := node as MeshInstance3D
			if piece.mesh == null or piece.get_parent().name == &"NockedArrow":
				continue
			if piece.material_override != null:
				var paint := piece.material_override as StandardMaterial3D
				if paint != null:
					piece.material_override = _clone_paint(paint, red, black, palette)
				continue
			for i in piece.mesh.get_surface_count():
				var source := piece.get_active_material(i) as StandardMaterial3D
				if source != null:
					piece.set_surface_override_material(i, _clone_paint(source, red, black, palette))


func _clone_paint(source: StandardMaterial3D, red: float, black: float, palette: Dictionary) -> StandardMaterial3D:
	if not palette.has(source):
		var tuned := source.duplicate() as StandardMaterial3D
		tuned.albedo_color = Color(red, black, black, 1.0)
		tuned.emission_enabled = true
		tuned.emission = Color(0.55, 0.02, 0.02)
		tuned.emission_energy_multiplier = 0.35
		palette[source] = tuned
	return palette[source]


func _element_frozen() -> bool:
	_motion_rate = Elements.motion(self)
	rig.element_frozen = _motion_rate == 0.0
	if rig.element_frozen:
		_achieved_velocity = Vector3.ZERO
	return rig.element_frozen


func _physics_process(delta: float) -> void:
	if dormant:
		return
	if not alive:
		if authoritative and not replica:
			CorpsePhysics.settle_root(self, delta)
		return
	if replica or not authoritative or not auto_ai:
		return
	if _element_frozen() or _step_rite_hold(delta):
		return
	var nearest := _nearest_ranger()
	_cull_presentation(_present_distance(nearest))
	var ordered := wave_pursuit and not targets.is_empty()
	if not ordered and is_finite(nearest) and nearest >= MobLod.DORMANT_DISTANCE:
		return
	var budget := _lod.slice(minf(nearest, MobLod.DORMANT_DISTANCE - 1.0) if ordered else nearest,
		delta, not ordered and not _senses.aggressive())
	dodge.advance(delta,is_on_floor())
	if budget > 0.0:
		_step_ai(budget,targets)
	# LOD banks decisions, not metres. Sweep once per physics frame and give
	# the rig that frame's displacement, never displacement / banked AI time.
	_apply_motion(delta,_facing_intent)


## The delve drives wave members through this entry point.
func step(delta: float, actors: Array = [], _peers: Array = []) -> void:
	if not authoritative or replica or not alive:
		return
	if _element_frozen() or _step_rite_hold(delta):
		return
	dodge.advance(delta,is_on_floor())
	_step_ai(delta,actors)
	_apply_motion(delta,_facing_intent)


func _step_ai(delta: float, candidates: Array) -> void:
	_state_time += delta
	_attack_cooldown = maxf(0.0,_attack_cooldown - delta)
	_guard_cooldown = maxf(0.0,_guard_cooldown - delta)
	_step_cooldown = maxf(0.0,_step_cooldown - delta)
	_retarget -= delta
	_senses.age(delta)
	if _target != null and not MobSenses.can_target(_target):
		_target = null
		if rig.phase in ["DRAWING", "HOLDING"]:
			rig.cancel_draw()
	stamina = minf(Stamina.MAX,stamina + Stamina.REGEN_PER_SECOND * delta)
	combat.advance(delta)
	# Travelling and jumping skills advance with the physical capsule, never
	# in banked AI slices. Stationary casts keep the decision clock.
	if not ability_id.is_empty() and ability.speed <= 0.0 and not ability.active_definition.has("strike_leap"):
		ability.advance(delta)
	_cast_wait = maxf(0.0,_cast_wait - delta)
	if _cast_intent > 0.0:
		_cast_intent = maxf(0.0,_cast_intent - delta)
		if _cast_intent <= 0.0:
			# The stance never came. The fight is not owed a longer wait: swing,
			# and decide again once this exchange has been paid for.
			_cast_wait = maxf(_cast_wait,1.0)
	if ability.active:
		# A skill owns the feet until its clock finishes. Ordinary pursuit
		# yields; _apply_motion consumes any authored travel instead.
		_enter_state("CAST")
		_move_intent = Vector3.ZERO
		_move_speed = 0.0
		_facing_intent = Vector3.ZERO
		return
	var roster: Array = candidates
	if roster.is_empty() and is_instance_valid(fallback_target):
		roster = [fallback_target]
	if _retarget <= 0.0 or not _engaged(_target):
		_target = _nearest(roster)
		_retarget = 0.35
	if _engaged(_target):
		if not _woke:
			_woke = true
			MobSenses.alert_pack(self,_target,_target.global_position)
			MobSenses.alert_packmates(self,_target,_target.global_position,_wander.group)
	else:
		_woke = false
	_move_intent = Vector3.ZERO
	_move_speed = 0.0
	if not _engaged(_target):
		if wave_pursuit and rig.phase in ["DRAWING", "HOLDING"]:
			rig.cancel_draw()
		_target = null
		if combat.blocking:
			combat.stop_block()
		# A calm clone walks its patrol: the trail it was posted to, not a
		# statue on one spot.
		var outside: bool = _wander.outside(self)
		var patrol: Vector3 = _wander.step(self)
		_enter_state("RETURN" if outside else "IDLE")
		if patrol.length_squared() > 0.0001:
			_move_intent = _steer(patrol)
			_move_speed = _pace(4.2 if outside else 2.6)
		_facing_intent = _move_intent
		return
	if wave_pursuit and combat.stagger_time > 0.0:
		_enter_state("STAGGER")
		return
	var to_target: Vector3 = _target.global_position - global_position
	to_target.y = 0.0
	var distance := to_target.length()
	var direction := to_target.normalized() if distance > 0.001 else Vector3.FORWARD
	if not rig.is_melee():
		combat.set_aim(_aim_point(_target,distance))
	_facing_intent = direction
	var threat: bool = _target_attacking(_target) and distance <= float(rig.melee_reach("right")) + 0.9
	if threat and wave_pursuit:
		threat = _wave_melee_lane(_target, float(rig.melee_reach("right")) + 0.9)
	if not threat:
		_guard_answered_swing = false
		_step_answered_swing = false
		_threat_clock = 0.0
	else:
		_threat_clock += delta
	# A clone that is slower to notice simply never answers a short wind-up: the
	# tier's `reaction` is how much of one has to pass before its hands move.
	var answerable: bool = threat and _threat_clock >= float(_ai.reaction)
	if combat.blocking:
		_guard_hold -= delta
		if _guard_hold <= 0.0 and not threat:
			combat.stop_block()
	elif answerable and not _guard_answered_swing and _guard_cooldown <= 0.0 \
			and combat.attack_progress >= 0.999:
		# One answer per blow, and only the tier's share of wind-ups earn it: the
		# roll is spent the moment the swing is seen, never again while it is in
		# the air.
		_guard_answered_swing = true
		if _fight_rng.randf() < float(_ai.guard_answer) and combat.start_block(-rig.global_basis.z):
			_guard_hold = 0.30
			_guard_cooldown = 0.9
	if answerable and not combat.blocking and not _step_answered_swing \
			and _step_cooldown <= 0.0 and dodge.can_step(is_on_floor(),false):
		# The same one roll, on the feet instead of the guard.
		_step_answered_swing = true
		if _fight_rng.randf() < float(_ai.step_chance):
			var tangent := Vector3(-direction.z,0.0,direction.x)
			if clone_id % 2 != 0:
				tangent = -tangent
			if dodge.try_step(tangent,is_on_floor(),false):
				_step_cooldown = float(_ai.step_gap)
	if rig.has_melee("right"):
		# Keep the tell's original line and quarry until recovery finishes.
		_committed_footwork()
		_enter_state("STRIKE" if _swing_pending else "RECOVER")
		return
	var fight_gap: float = global_position.distance_to(_target.global_position) if wave_pursuit else distance
	var want_bow: bool = fight_gap > BLADE_RANGE and (not wave_pursuit or not combat.quiver_empty())
	if _try_ability(fight_gap):
		_enter_state("CAST")
		_move_intent = Vector3.ZERO
		_move_speed = 0.0
		_facing_intent = Vector3.ZERO
		return
	if combat.attack_progress >= 0.999 and not combat.blocking and _cast_intent <= 0.0:
		if want_bow and rig.weapon != "bow":
			_equip_mode("bow")
		elif not want_bow and rig.weapon == "bow":
			_equip_mode("dagger" if _main_item == "dagger_iron" else "sword")
	if rig.weapon == "bow":
		_bow_step(distance,direction)
		_enter_state("CIRCLE" if rig.phase == "READY" else "SHOOT")
	else:
		_blade_step(distance,direction)
		if combat.blocking:
			_enter_state("GUARD")
		elif rig.is_melee():
			_enter_state("STRIKE" if _swing_pending else "RECOVER")
		else:
			_enter_state("CIRCLE")


func _enter_state(next: String) -> void:
	if state != next:
		state = next
		_state_time = 0.0


func _equip_mode(mode: String) -> void:
	if rig.weapon == mode:
		return
	rig.set_weapon(mode)
	if mode != "bow":
		if _issued_staff >= 0:
			rig.set_staff(_issued_staff,true)
		if _issued_shield:
			rig.set_shield(true)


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
		velocity.x = move_toward(velocity.x,desired.x,control * delta)
		velocity.z = move_toward(velocity.z,desired.z,control * delta)
	var lift: float = combat.strike_lift(cast_speed, delta, not dodge.active and not _rite_held \
		and combat.stagger_time <= 0.0, _strike_support)
	if lift > 0.0:
		velocity.y = lift
		_strike_flight = true
	elif is_on_floor() and velocity.y <= 0.0:
		velocity.y = 0.0
	elif not is_on_floor():
		velocity.y -= (AirJump.STRIKE_GRAVITY if _strike_flight else 18.0) * delta
	if facing_direction.length_squared() > 0.0001:
		basis = Basis(Vector3.UP,lerp_angle(rotation.y,atan2(-facing_direction.x,-facing_direction.z),
			minf(delta * 10.0 * float(_ai.turn),1.0)))
	var before := global_position
	var was_grounded := is_on_floor()
	if _strike_flight or MobLod.moving(self): # A stationary takeoff must still sweep.
		MobLod.slide_at_rate(self, _motion_rate)
	combat.after_strike_move(_strike_flight, not was_grounded and is_on_floor())
	if is_on_floor():
		_strike_flight = false
	position.x = clampf(position.x,-bounds,bounds)
	position.z = clampf(position.z,-bounds,bounds)
	_achieved_velocity = (global_position - before) / maxf(delta,0.0001)
	if physical_cast and not ability.active:
		velocity.x = 0.0
		velocity.z = 0.0
	_present(_achieved_velocity,delta)


func _present(actual: Vector3, delta: float) -> void:
	rig.set_step(dodge.progress if dodge.active else -1.0,dodge.direction)
	var travel := Vector3(actual.x,0.0,actual.z)
	var heading := travel
	if combat.blocking:
		# Set the guard *after* its parent turns: visual and defense normal now
		# agree, even on the frame the clone raises the blade while circling.
		var guard: Vector3 = combat.block_normal
		var yaw := atan2(-guard.x,-guard.z)
		if not _facing_intent.is_zero_approx():
			yaw = rotate_toward(yaw,atan2(-_facing_intent.x,-_facing_intent.z),
				delta * 10.0 * float(_ai.turn))
		combat.face_block(Vector3.FORWARD.rotated(Vector3.UP,yaw))
	if not _guard_push.is_zero_approx():
		# Displacement still drives stride under a block. After lowering it,
		# don't turn onto the last of the shove; resume on voluntary travel.
		if travel.dot(_guard_push) > 0.1 and travel.dot(_guard_push) > travel.dot(_move_intent.normalized()):
			heading = Vector3.ZERO
		else:
			_guard_push = Vector3.ZERO
	if heading.length_squared() <= 0.01 and not _facing_intent.is_zero_approx():
		# Once planted (or riding a shove) settle back onto the quarry, not
		# the old strafe heading. This turns the stance, never the gait clock.
		var yaw := rotate_toward(float(rig.global_rotation.y),atan2(-_facing_intent.x,-_facing_intent.z),
			delta * 10.0 * float(_ai.turn))
		heading = Vector3.FORWARD.rotated(Vector3.UP,yaw)
	rig.set_locomotion(actual,is_on_floor(),heading)
	combat.set_motion(actual,travel.length_squared() > 0.16,is_on_floor())


## Every pace this brain keeps, on the tier's own speed: the closing run, the
## circling walk, the shot lane and the patrol.
func _pace(base: float) -> float:
	return base * float(_ai.speed) * _rank_pace


func _run_to_quarry(direction: Vector3) -> void:
	_move_intent = _steer(direction, _target.global_position)
	_move_speed = _pace(5.8)


## The bow is a walking weapon here: the clone closes the gap between shots
## instead of orbiting at range, and only plants its feet while the string is
## drawn. A ranger who holds a corridor cannot be circled forever.
func _bow_step(distance: float, direction: Vector3) -> void:
	if wave_pursuit and rig.phase == "READY":
		# The tier's old engagement range is still its shooting range. Beyond
		# that, or with either eyes or arrow rest behind cover, run to a lane.
		if global_position.distance_to(_target.global_position) > aggro_range * float(_ai.sight) \
				or not _has_sight(_target) or not _clear_shot_from(rig.get_arrow_origin(), _target):
			_run_to_quarry(direction)
			return
	if distance < BOW_MIN_RANGE:
		_move_intent = _steer(-direction)
		_move_speed = _pace(5.4)
	elif rig.draw_amount > 0.0 or rig.phase in ["DRAWING","HOLDING"]:
		var tangent := Vector3(-direction.z,0.0,direction.x) * 0.35
		if clone_id % 2 != 0:
			tangent = -tangent
		_move_intent = _steer(tangent)
		_move_speed = _pace(1.4)
	else:
		_move_intent = _steer(direction, _target.global_position)
		_move_speed = _pace(4.6)
	if combat.can_draw() and _cast_intent <= 0.0 and (wave_pursuit or _has_sight(_target)):
		combat.begin_draw()
	elif rig.draw_amount >= 0.92 and rig.phase in ["DRAWING","HOLDING"]:
		combat.release_draw()


func _blade_step(distance: float, direction: Vector3) -> void:
	var reach: float = rig.melee_reach("right")
	if distance > reach * 0.80 or (wave_pursuit and not _wave_melee_lane(_target, reach * 0.80)):
		_run_to_quarry(direction)
	else:
		var tangent := Vector3(-direction.z,0.0,direction.x) * 0.55
		if clone_id % 2 != 0:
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
			var swing: String = cuts[(clone_id + _swing_count) % cuts.size()]
			var point := global_position + direction * maxf(distance,0.5) + Vector3.UP
			combat.set_aim(point)
			if combat.begin_melee("right",swing):
				_swing_count += 1
				_swing_pending = true
				_swing_direction = direction
				_swing_point = point
				_swing_victim = _target
				_committed_footwork()
				# The tier's own cadence. The telegraph and the strike are the
				# rig's clip and stay as authored; this is the wait after it.
				_attack_cooldown = float(_ai.swing_gap)


## The overhead plants, a thrust takes a short step into the committed line,
## and a sweep transfers weight toward its returning flank. These are ordinary
## accelerated capsule moves: a wall can shorten a step, never its clip.
func _committed_footwork() -> void:
	_facing_intent = _swing_direction
	_move_speed = 0.0
	_move_intent = Vector3.ZERO
	match str(rig.melee_variant("right")):
		"stab":
			if _swing_pending and (_swing_point-global_position).dot(_swing_direction) > _shape.radius * 2.0:
				_move_intent = _swing_direction
				_move_speed = _pace(2.2)
		"diagonal_right", "diagonal_left":
			_move_intent = _swing_direction.cross(Vector3.UP)
			if rig.melee_variant("right") == "diagonal_left":
				_move_intent = -_move_intent
			_move_speed = _pace(0.65 if _swing_pending else 1.25)


## Consume only the first sample of this committed cut's authored strike
## window. Even a short dagger thrust between AI ticks lands exactly once.
## Combat's shared sweep still deals no damage: the clone's owner resolves it.
func _on_melee_sweep(hand: String, _a: Vector3, _b: Vector3, _c: Vector3, _d: Vector3, _radius: float) -> void:
	if hand != "right" or not _swing_pending or not authoritative or replica or not alive:
		return
	_swing_pending = false
	_enter_state("RECOVER")
	_resolve_melee()


func _resolve_melee() -> void:
	var victim = _swing_victim
	if not MobSenses.can_target(victim) or not _target_alive(victim):
		return
	var to_target: Vector3 = victim.global_position - global_position
	if wave_pursuit and (not targets.has(victim) or not _wave_melee_lane(victim, float(rig.melee_reach("right")) + 0.45)):
		return
	if not wave_pursuit and (absf(to_target.y) >= _shape.height or not _has_sight(victim)):
		return
	to_target.y = 0.0
	if to_target.length() > rig.melee_reach("right") + 0.45:
		return
	var min_dot := 0.15 if rig.is_diagonal_swing("right") else 0.80
	if to_target.length_squared() > 0.0001 and (-rig.global_basis.z).dot(to_target.normalized()) < min_dot:
		return
	var damage := _melee_damage()
	if damage <= 0.0:
		return
	if attack_mode == "scene":
		attacked.emit(self,damage,victim)
		return
	var outcome := Combat.DEFENSE_NONE
	if victim.has_method("receive_melee"):
		outcome = int(victim.receive_melee(damage,combat.source_id,global_position,false))
	elif victim.has_method("take_damage"):
		victim.take_damage(damage,combat.source_id)
	if outcome == Combat.DEFENSE_PARRY:
		stagger(Combat.PARRY_STAGGER)
	struck.emit(victim,damage,global_position,outcome)


func _melee_damage() -> float:
	if rig.weapon == "bow":
		return 0.0
	return float(rig.swing_damage("right")) * _outgoing_scale()


func _outgoing_scale() -> float:
	return damage_scale * float(_ai.blow) * _rank_power


# --- the skill it rolled ---------------------------------------------------
#
# `AbilityRunner` owns *when*: the stamina, the committed pose, the
# rig's own clip and the cue clock. This body owns *what a beat does*, exactly as
# `WarbandAbilities` does for a ranger - but with the pit's targets and the pit's
# roads. A blade beat is announced through `attacked`, so the ranger's guard,
# armour, blood and damage numbers stay the world's business on the same contract
# the clone's sword already uses; an arrow is a real shaft and a spell a real orb,
# both authoritative, on the mask the clone's own bow already fires down.

## Attempt the rolled skill. The tier's willingness, the hand that must hold the
## piece, the stance and the sight are all asked before the runner is touched: a
## refused key costs a fraction of a second, never a swing.
func _try_ability(distance: float) -> bool:
	if ability_id.is_empty() or _cast_wait > 0.0:
		return false
	if ability == null or ability.active:
		return false
	if not _engaged(_target):
		return false
	var definition := AbilityRules.by_id(ability_id)
	if definition.is_empty() or distance > _cast_reach(definition):
		return false
	var kind := str(definition.get("effect", {}).get("kind", ""))
	if wave_pursuit and kind in ["melee_arc", "melee_ring", "melee_wave"]:
		if not _wave_melee_lane(_target, _cast_reach(definition)):
			return false
	elif not _has_sight(_target):
		return false
	if wave_pursuit and kind in ["barrage", "volley", "piercing_shot"] and rig.weapon == "bow" \
			and not _clear_shot_from(rig.get_arrow_origin(), _target):
		return false
	if not AbilityRules.fits_rig(definition, rig):
		# The hands do not hold the piece this skill is fired from right now - a
		# bow skill while the blade is out. Wait rather than re-asking every frame.
		_cast_wait = 0.5
		return false
	if combat.blocking:
		return false
	# The aim is committed before the key, not after: a bow skill's first cue fires
	# inside `activate` itself, and a beat aimed at nothing is a shot into the dirt.
	_cast_aim = _aim_point(_target,distance)
	_cast_intent = CAST_HOLD
	var answer: Dictionary = ability.activate_enemy(definition)
	if bool(answer.get("ok", false)):
		_cast_intent = 0.0
		_cast_wait = float(_ai.cast_gap)
		return true
	if str(rig.phase) == "READY":
		# A whole stance and still refused: it is the skill's own clock or a spent
		# pool, and neither is bought by holding the blade still.
		_cast_intent = 0.0
		_cast_wait = 0.75
	return false


## How far out the body commits to what it rolled: a ground beat reaches its own
## radius, a spell or an arrow is aimed at whatever the eye can see.
func _cast_reach(definition: Dictionary) -> float:
	var effect: Dictionary = definition.get("effect", {})
	match str(effect.get("kind", "")):
		"melee_arc", "melee_ring", "melee_wave":
			# The decision and the cut are the same measure: a clone that committed
			# a metre outside its own reach would whiff a skill it paid for.
			return _beat_radius(effect)
		"projectile":
			return CAST_SPELL_REACH
	return CAST_ARROW_REACH




func _on_ability_activated(id: String, _definition: Dictionary) -> void:
	if authoritative and not replica:
		EnemyAbilityVfx.prepare(rig, id, ability)


## One performed beat, resolved from the definition the runner is holding so a
## hand swapped mid-skill can never leave the wrong effect behind.
func _on_ability_cue(id: String, cue: String, index: int) -> void:
	if not authoritative or not alive or replica or ability == null or not ability.active:
		return
	if str(ability.active_id) != id:
		return
	var definition: Dictionary = ability.active_definition
	if definition.is_empty():
		return
	var effect: Dictionary = definition.get("effect", {})
	var aim: Vector3 = _cast_aim if _cast_aim != Vector3.ZERO \
		else rig.global_position - rig.global_basis.z
	if str(effect.get("kind", "")) == "projectile":
		_cast_spell(definition, aim)
		return
	var bow := str(effect.get("kind", "")) in ["barrage", "volley", "piercing_shot"]
	if bow:
		if rig.weapon != "bow": return
		rig.aim_at(aim)
		rig.refresh_bow_pose()
	var heading := _cast_forward()
	if bow: heading = rig.get_arrow_origin().direction_to(aim)
	if not AbilitySignatures.folded_bow(definition, index) and EnemyAbilityVfx.cue(
			_fx_parent(), rig, definition, cue, index, heading, aim):
		sign_performed.emit(definition, cue, index, heading, aim)
	match str(effect.get("kind", "")):
		"barrage", "volley", "piercing_shot":
			_cast_arrows(definition, index)
		"melee_arc", "melee_ring":
			_cast_blade(definition, cue, index)
		"melee_wave":
			_cast_wave(definition, cue, index)


## Every activation keeps the point it was committed to: a beat's cues may fire
## inside `activate` itself, before the caller sees the answer, so the aim is set
## by the brain before the key is pressed and cleared by nothing else.


## The line a beat is drawn and thrown down: the aim point it committed to, or
## the body's own facing when there was nobody to aim at.
func _cast_forward() -> Vector3:
	var forward := _cast_aim - global_position if _cast_aim != Vector3.ZERO \
		else -global_basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.0001:
		return Vector3.FORWARD
	return forward.normalized()


## The world a beat's art is drawn into: the scene's own root, never the body, so
## a crescent stays where it was cut.
func _fx_parent() -> Node3D:
	var world = get_parent()
	return world if world is Node3D else self


## What one beat is worth: the definition's own price, in the clone's hand.
func _cast_damage(definition: Dictionary) -> float:
	return AbilityRules.damage_for(definition, rig) * _outgoing_scale()


## A blade beat: an arc in front or a ring around, whoever the roster has inside
## it. The wind-up and the dash are presentation - the ring and the thrust cut.
func _cast_blade(definition: Dictionary, cue: String, index: int) -> void:
	if cue == "wind" or cue == "dash":
		return
	var effect: Dictionary = definition.get("effect", {})
	var radius := _beat_radius(effect)
	var arc := float(effect.get("arc_degrees", 360.0))
	var ring := str(effect.get("kind", "")) == "melee_ring" or arc >= 359.0
	var damage := _cast_damage(definition)
	var id := str(definition.id)
	for victim in _beat_victims(global_position, radius, arc, ring):
		var at: Vector3 = victim.get_aim_position() if victim.has_method("get_aim_position") else victim.global_position
		var contact := _show_blade_contact.bind(id, "impact", index, at, at.direction_to(global_position + Vector3.UP * 0.95))
		_land_beat(victim, damage, contact)


func _show_blade_contact(id: String, event: String, index: int, at: Vector3, normal: Vector3) -> void:
	EnemyAbilityVfx.impact(_fx_parent(), id, at, normal, 0.55, index, event)
	sign_contact.emit(id, event, index, at, normal)


## The reach of a ground beat. The definition authors the shape, but a skill is
## performed with the blade the body already holds: a shove's own 1.7 m would cut
## short of where this clone's arm ends, and every cast would be thrown from a
## metre the sword cannot reach.
func _beat_radius(effect: Dictionary) -> float:
	return maxf(float(effect.get("radius", 1.7)), float(rig.melee_reach("right")))


## One wave of a three-strike necklace: its own share of the damage, its own
## reach across the rank, and its own victim count.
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
	var struck := 0
	for victim in _beat_victims(global_position, radius, arc, false):
		if struck >= per_wave:
			break
		var at: Vector3 = victim.get_aim_position() if victim.has_method("get_aim_position") else victim.global_position
		_land_beat(victim, damage, _show_blade_contact.bind(str(definition.id), "impact", index, at, at.direction_to(global_position + Vector3.UP * 0.95)))
		struck += 1


## Barrage / fan volley / piercing shot: a real shaft per beat, down the line the
## body committed to, with the authored spread and the arrow's own pierce.
func _cast_arrows(definition: Dictionary, index: int) -> void:
	if rig.weapon != "bow":
		return
	var effect: Dictionary = definition.get("effect", {})
	var kind := str(effect.get("kind", ""))
	var origin: Vector3 = rig.get_arrow_origin()
	var base := _cast_aim - origin
	if base.length_squared() < 0.0001:
		base = -rig.global_basis.z
	var profile: Dictionary = Archer.BOW_DATA[
		clampi(int(rig.bow_index),0,Archer.BOW_DATA.size() - 1)]
	var speed := float(profile.speed) * float(effect.get("arrow_speed_scale", 1.0))
	var pierce := int(effect.get("pierce", 0))
	var shots := maxi(1, int(effect.get("shots", 1))) if kind == "volley" else 1
	var damage := _cast_damage(definition)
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
		arrow.hostile_visuals = true
		arrow.ability_index = pattern
		arrow.shooter = self
		# Layer 8 is the shield: a raised or carried shield takes the shaft first.
		arrow.hit_mask = 1 | 4 | 8
		arrow.authoritative_damage = true
		get_parent().add_child(arrow)
		arrow.launch(origin, direction, speed, damage, excluded, origin, pierce)
		arrow_fired.emit(origin, direction, speed, damage)


## Fireball / bone spear / lance: a real orb, authoritative, and its blast is
## resolved here because a clone's `Combat` owns no target set of its own.
func _cast_spell(definition: Dictionary, aim: Vector3) -> void:
	var effect: Dictionary = definition.get("effect", {})
	var damage := _cast_damage(definition)
	var mask := 1 | 4 | 8
	var excluded: Array[RID] = [get_rid()]
	if is_instance_valid(rig.active_shield):
		excluded.append(rig.active_shield.get_rid())
	var ray := SpellProjectile.cast_ray(self, aim, excluded, mask)
	EnemyAbilityVfx.release(_fx_parent(), rig, str(definition.id), ray.at, ray.direction)
	var spell := SpellProjectile.new()
	spell.performance_id = str(definition.id)
	spell.hostile_visuals = true
	spell.kind = str(effect.get("projectile", "fireball"))
	spell.hit_mask = mask
	spell.shooter = self
	spell.source_id = combat.source_id
	spell.authoritative_damage = true
	get_parent().add_child(spell)
	spell.launch(ray.at, ray.direction, float(effect.get("speed", 22.0)),
		damage, excluded, mask, true, global_position,
		float(effect.get("radius", 3.0)), int(effect.get("pierce", 0)))
	spell_released.emit(spell)
	spell.set_meta("clone_blast_damage", damage)
	spell.detonated.connect(_on_clone_spell_detonated.bind(spell))


## The burst owns the space it fills: everything of the roster inside the radius
## takes the authored blow, on the same road a swing does.
func _on_clone_spell_detonated(centre: Vector3, _direction: Vector3, spell) -> void:
	if not is_instance_valid(spell):
		return
	var radius := float(spell.blast_radius)
	var damage := float(spell.get_meta("clone_blast_damage", 0.0))
	if radius <= 0.0 or damage <= 0.0:
		return
	for victim in _beat_victims(centre, radius, 360.0, true, spell._victims, false):
		_land_beat(victim, damage)


## Who one beat reaches: the roster this body is already fighting, filtered by the
## shape around `centre`. A beat is a swing's cousin, so it reads the same roster
## the blade does instead of sweeping the world for bodies it never engaged.
func _beat_victims(centre: Vector3, radius: float, arc: float, ring: bool,
		already_contacted: Dictionary = {}, melee := true) -> Array:
	var out: Array = []
	var seen := {}
	var forward := _cast_forward()
	var right := forward.cross(Vector3.UP)
	var half := deg_to_rad(clampf(arc,0.0,360.0)) * 0.5
	for candidate in targets:
		if out.size() >= CAST_MAX_VICTIMS:
			break
		if not _target_alive(candidate) or candidate == self:
			continue
		var key: int = candidate.get_instance_id()
		if already_contacted.has(key) or seen.has(key):
			continue
		var offset: Vector3 = candidate.global_position - centre
		offset.y = 0.0
		if offset.length() > radius:
			continue
		if wave_pursuit and melee and not _wave_melee_lane(candidate, radius):
			continue
		if not ring and half < PI - 0.01 and offset.length_squared() > 0.0001:
			if absf(atan2(offset.dot(right),offset.dot(forward))) > half:
				continue
		seen[key] = true
		out.append(candidate)
	return out


## Put one beat's damage on one body, down the road this clone already uses: the
## frontier and the pit resolve the live ranger's guard and armour from `attacked`,
## the delve's direct mode strikes the actor and reports through `struck`.
func _land_beat(victim, damage: float, contact: Callable = Callable()) -> void:
	if damage <= 0.0 or not _target_alive(victim):
		return
	if attack_mode == "scene":
		# Practice and frontier scenes can still refuse the target (e.g. an
		# intervening wall). Don't treat emitting a request as a booked hit.
		var witness := Callable()
		if contact.is_valid() and victim.has_signal("struck_by"):
			witness = contact.unbind(1)
			victim.connect("struck_by", witness, CONNECT_ONE_SHOT)
		attacked.emit(self, damage, victim)
		if witness.is_valid() and is_instance_valid(victim) and victim.is_connected("struck_by", witness):
			victim.disconnect("struck_by", witness)
		return
	var outcome := Combat.DEFENSE_NONE
	var resolved := true
	if victim.has_method("receive_melee"):
		outcome = int(victim.receive_melee(damage, combat.source_id, global_position, false))
	elif victim.has_method("take_damage"):
		victim.take_damage(damage, combat.source_id)
	else:
		resolved = false
	if resolved and contact.is_valid():
		contact.call()
	struck.emit(victim, damage, global_position, outcome)


func _on_bow_released(origin: Vector3, direction: Vector3, speed: float, charge: float) -> void:
	if not authoritative or not alive:
		return
	if not direction.is_finite() or direction.length_squared() < 0.01:
		return
	var damage := Combat.damage_for(rig.bow_index,charge) * _outgoing_scale()
	var arrow := Arrow.new()
	arrow.source_id = combat.source_id
	arrow.shooter = self
	# Layer 8 is the shield: a raised or carried shield takes the shaft first.
	arrow.hit_mask = 1 | 4 | 8
	arrow.authoritative_damage = true
	get_parent().add_child(arrow)
	var excluded: Array[RID] = [get_rid()]
	if is_instance_valid(rig.active_shield):
		excluded.append(rig.active_shield.get_rid())
	arrow.launch(origin,direction.normalized(),speed,damage,excluded)
	var holder := get_parent()
	while holder != null and not holder.has_method("_keep_projectile"):
		holder = holder.get_parent()
	if holder != null:
		holder.call("_keep_projectile", arrow)
	arrow_fired.emit(origin,direction,speed,damage)


func note_impact(force: Vector3) -> void:
	_impact_force = Vector3(force.x, 0.0, force.z)


func take_damage(amount: float, source_id: int, headshot: bool = false, _react: bool = true) -> void:
	DamageNumbers.begin_hit(self)
	if not alive or replica:
		return
	# Being hit is not something a parked body can miss: it wakes and turns.
	mob_wake()
	last_hitter = source_id
	var applied: float = amount * Hitbox.damage_multiplier(headshot) * (1.0 - rig.damage_reduction(headshot))
	applied = MobArchetypes.filter_damage(self, applied)
	var before := health
	health = maxf(0.0,health - applied)
	HitFeedback.paid(self, before, health, rig)
	DamageNumbers.spawn(self, get_aim_position(), applied, false, headshot, "SLAIN" if health <= 0.0 else "")
	BloodFx.wound(self,blood_rig(),get_aim_position(),applied,headshot,health <= 0.0,blood_scale())
	CombatReceipts.record_damage(self, get_aim_position(), applied, source_id, headshot,
		health <= 0.0, false, health)
	if health <= 0.0:
		_die(true)


## Swords, daggers and staves meet the clone's guard here; arrows use take_damage.
func receive_melee(amount: float, source_id: int, attacker_position: Vector3, headshot: bool = false) -> int:
	DamageNumbers.begin_hit(self)
	if not alive or replica:
		return Combat.DEFENSE_NONE
	mob_wake()
	var outcome: int = combat.resolve_melee_defense(attacker_position)
	if outcome == Combat.DEFENSE_PARRY:
		return outcome
	if outcome == Combat.DEFENSE_BLOCK or outcome == Combat.DEFENSE_WEAK_BLOCK:
		stamina = maxf(0.0,stamina - combat.block_stamina_cost())
		var push := global_position - attacker_position
		push.y = 0.0
		if push.length_squared() > 0.000001:
			push = push.normalized() * Combat.BLOCK_PUSH_SPEED
			_guard_push = push.normalized()
			velocity.x = push.x
			velocity.z = push.z
		# The guard stays up: a clone's blade meets every blow it can pay for, and
		# its own `_guard_hold` clock is what finally lowers it.
		if outcome == Combat.DEFENSE_WEAK_BLOCK:
			take_damage(amount * Combat.WEAK_BLOCK_DAMAGE_SCALE,source_id,headshot,false)
		return outcome
	take_damage(amount,source_id,headshot)
	return Combat.DEFENSE_NONE


func stagger(seconds: float) -> void:
	if not alive:
		return
	mob_wake()
	if _rite_held:
		_enter_state("STAGGER")
		_set_rite_stance(false)
	_swing_pending = false
	combat.stagger(seconds)
	rig.set_hit_react(seconds)
	dodge.reset()
	velocity.x = 0.0
	velocity.z = 0.0


func snapshot() -> Dictionary:
	var rig_state: Array = rig.pack_animation_state(rig.get_animation_state()) if is_instance_valid(rig) else []
	if attack_mode == "direct":
		return {"kind":KIND,"id":clone_id,"role":"ranger","pos":global_position,"yaw":rotation.y,
			"state":state,"time":_state_time,"health":health,"alive":alive,
			"weapon":str(rig.weapon),"depth":depth,"max_health":max_health,"anim":rig_state,
			"hit":_hit_serial,
			"v":_achieved_velocity,"g":is_on_floor()}
	return {"kind":KIND,"id":clone_id,"max_health":max_health,"weapon":str(rig.weapon),
		"p":global_position,"y":rotation.y,"v":_achieved_velocity,"g":is_on_floor(),
		"s":state,"t":_state_time,"h":health,"a":alive,"depth":depth,"x":Vector4(-1,0,0,-1),
		"anim":rig_state,"hit":_hit_serial}


var _applied_payload_tick := -1

func mark_replica() -> void:
	replica = true
	authoritative = false
	auto_ai = false
	if not _received_pose:
		visible = false
		collision_layer = 0

func set_streamed(value: bool, tick: int = -1) -> void:
	if value:
		return
	_stream_left = maxi(_stream_left, tick)
	_received_pose = false
	_applied_payload_tick = -1
	_timeline.clear()
	visible = false
	collision_layer = 0
	HitFeedback.stop(self)


func _apply_replica_pose(pose: Dictionary, pose_tick: int, cut: bool) -> void:
	_applied_payload_tick = pose_tick
	velocity = pose.vel
	_net_grounded = bool(pose.grounded)
	var was_planting := state == "RITE"
	state = str(pose.state)
	if alive and was_planting != (state == "RITE"):
		_set_rite_stance(state == "RITE")
	_state_time = float(pose.time)
	var weapon := str(pose.weapon)
	if alive and weapon in ["bow", "sword", "dagger"]:
		_equip_mode(weapon)
	if alive and pose.has("anim") and typeof(pose.anim) in [TYPE_DICTIONARY, TYPE_ARRAY]:
		if cut:
			rig.cut_locomotion()
		rig.receive_locomotion(velocity, _net_grounded)
		rig.apply_animation_state(pose.anim)
		EnemyAbilityVfx.observe_pose(rig, pose_tick)
		if not rig.is_ability():
			AbilitySignatures.observe_pose(_fx_parent(), rig, pose_tick)


func apply_snapshot(snapshot_state: Dictionary, tick: int = -1) -> void:
	authoritative = false
	replica = true
	auto_ai = false
	if tick >= 0 and tick <= _stream_left:
		return
	var living := bool(snapshot_state.get("alive",snapshot_state.get("a",alive)))
	if _death_handled and living:
		return # A delayed live packet cannot stand a settling ragdoll up.
	if tick >= 0 and (tick < _timeline.newest_tick() or (tick == _timeline.newest_tick() and living)):
		return # Reject the old action/stride as well as its position.
	visible = true
	if living:
		collision_layer = 2
	var had_pose := _received_pose
	var previous_health := health
	var issued_id := int(snapshot_state.get("id",clone_id))
	var issued_depth := int(snapshot_state.get("depth",depth))
	if issued_id != clone_id or issued_depth != depth:
		# A boss or a late join may start with the local wave's kit. Its clip
		# duration, hands and reach must instead be the authority's pieces.
		clone_id = issued_id
		depth = issued_depth
		_roll_loadout()
	var next_position: Vector3 = snapshot_state.get("pos",snapshot_state.get("p",_net_position))
	_net_position = next_position
	var next_velocity: Vector3 = snapshot_state.get("v",velocity)
	var yaw := float(snapshot_state.get("yaw",snapshot_state.get("y",rotation.y)))
	var at := tick if tick >= 0 else _timeline.newest_tick() + 1
	var now := Time.get_ticks_msec()/1000.0
	var pose_payload := {
		"vel": next_velocity,
		"grounded": bool(snapshot_state.get("g", true)),
		"state": str(snapshot_state.get("state", snapshot_state.get("s", state))),
		"time": float(snapshot_state.get("time", snapshot_state.get("t", _state_time))),
		"weapon": str(snapshot_state.get("weapon", "")),
	}
	if snapshot_state.has("anim"):
		pose_payload["anim"] = snapshot_state.anim
	var discontinuity: bool = not had_pose or not _timeline.started
	if discontinuity:
		_timeline.reset_to(next_position, next_velocity, yaw, at, now, pose_payload)
		global_position = next_position
		basis = Basis(Vector3.UP, yaw)
		_received_pose = true
		_applied_payload_tick = -1
	else:
		var restarts: int = _timeline.restarts
		_timeline.push(at, next_position, next_velocity, yaw, now, pose_payload)
		if _timeline.restarts != restarts:
			discontinuity = true
			global_position = next_position # A blink is not a stride.
		basis = Basis(Vector3.UP, float(_timeline.sample().yaw))
	max_health = float(snapshot_state.get("max_health",max_health))
	var next_health := float(snapshot_state.get("health",snapshot_state.get("h",health)))
	if not living or tick < 0 or tick >= int(get_meta(&"receipt_hp_tick", -1)):
		health = next_health
	alive = living
	if discontinuity or not alive or tick < 0 or not _timeline.has_advanced:
		_apply_replica_pose(pose_payload, at, discontinuity)
	HitFeedback.observe(self, int(snapshot_state.get("hit", _hit_serial)), not had_pose, rig)
	if had_pose and not CombatReceipts.client_receipt_driven and previous_health - health > 0.01:
		var applied := previous_health - health
		DamageNumbers.spawn(self, get_aim_position(), applied, false, false, "SLAIN" if health <= 0.0 else "")
		BloodFx.wound(self,blood_rig(),get_aim_position(),applied,
			false,health <= 0.0,blood_scale())
	if not alive and not _death_handled:
		_die(false)


func _process(delta: float) -> void:
	if not replica or not alive or not _timeline.started:
		return
	var before := global_position
	_timeline.advance(delta)
	var sample: Dictionary = _timeline.sample()
	global_position = sample.pos
	basis = Basis(Vector3.UP, float(sample.yaw))
	if sample.has("payload"):
		var ptick := int(sample.get("payload_tick", -1))
		if ptick != _applied_payload_tick:
			_apply_replica_pose(sample.payload, ptick, false)
	if is_instance_valid(rig):
		rig.set_playout_travel((global_position-before)/maxf(delta,0.0001))


func _die(announce: bool) -> void:
	if _death_handled:
		return
	HitFeedback.stop(self)
	_death_handled = true
	# Preserve the frame that was struck, before the rite, guard, swing and
	# ability cancellations request a return to ready. A parked replica also
	# needs to show its corpse when the camera returns; dead rigs don't LOD.
	if is_instance_valid(rig):
		rig.enter_corpse_pose()
	mob_wake()
	hold_elite_rite(false)
	alive = false
	_enter_state("DEAD")
	_swing_pending = false
	_achieved_velocity = Vector3.ZERO
	var fall_dir := _impact_force if _impact_force.length_squared() > 0.0001 \
		else CorpsePhysics.fall_direction(self, velocity)
	velocity = Vector3.ZERO
	collision_layer = 0
	collision_mask = 1
	combat.stop()
	ability.cancel()
	EnemyAbilityVfx.cancel(rig)
	dodge.reset()
	var limp = CorpsePhysics.start_limp(_body, fall_dir) if is_instance_valid(_body) else null
	var fall: Tween
	if limp != null:
		fall = create_tween()
		fall.tween_interval(0.5)
		CorpseHold.append(fall,self)
	elif is_instance_valid(_body):
		fall = create_tween()
		fall.tween_property(_body,"rotation:z",PI * 0.47,0.5)
		CorpseHold.append(fall,self)
	if announce:
		defeated.emit(self,GOLD)
		died.emit(self)


func _nearest(candidates: Array):
	var nearest = null
	var best := INF
	for candidate in candidates:
		if candidate == self or not _target_alive(candidate) or not _within_aggro(candidate):
			continue
		var offset: Vector3 = candidate.global_position - global_position
		offset.y = 0.0
		var distance := offset.length_squared()
		if distance < best:
			best = distance
			nearest = candidate
	return nearest


func _within_aggro(candidate) -> bool:
	if not MobSenses.can_target(candidate):
		return false
	if wave_pursuit:
		return targets.has(candidate)
	# A landed blow is a fight the clone cannot lose by distance: it walks the
	# whole way to whoever hit it, past the aggro range and past its leash.
	if _senses.aggressive() and candidate == _senses.target:
		return true
	# The tier's own eyes: a shallow clone notices a ranger later. The leash is
	# the scene's and is never scaled - how far a body may be led is a place's
	# rule, not a brain's.
	if global_position.distance_to(candidate.global_position) > aggro_range * float(_ai.sight):
		return false
	return global_position.distance_to(home) <= leash


func _engaged(candidate) -> bool:
	return _target_alive(candidate) and _within_aggro(candidate)


func _target_alive(candidate) -> bool:
	# Warband bodies stay alive while downed. Neither a last-known quarry
	# nor a committed attack beat may keep hitting the body on the floor.
	if not is_instance_valid(candidate) or candidate.is_queued_for_deletion() or candidate.get("alive") == false or candidate.get("downed") == true:
		return false
	return not (candidate.has_method("is_downed") and candidate.is_downed())


func _target_attacking(candidate) -> bool:
	var unit = candidate
	if is_instance_valid(candidate) and candidate.has_meta("ironwood_damage_target"):
		unit = candidate.get_meta("ironwood_damage_target")
	if not is_instance_valid(unit):
		return false
	var other = unit.get("combat")
	if other == null:
		return false
	var progress = other.get("attack_progress")
	if progress == null:
		return false
	return float(progress) < 0.999


func _aim_point(candidate, distance: float) -> Vector3:
	var point: Vector3 = candidate.global_position + Vector3(0,1.0,0)
	var speed := float(Archer.BOW_DATA[rig.bow_index].speed)
	var travel := distance / maxf(speed,1.0)
	var target_velocity = candidate.get("velocity")
	if typeof(target_velocity) == TYPE_VECTOR3:
		point += target_velocity * travel * float(_ai.lead)
	return point


## A second storey can be inside the blade's planar circle with a head in
## plain sight. A cut needs its actual reach and no floor between the bodies.
func _wave_melee_lane(candidate, reach: float) -> bool:
	var feet: Vector3 = candidate.global_position
	var rise := absf(feet.y - global_position.y)
	if rise >= _shape.height or global_position.distance_squared_to(feet) > reach * reach:
		return false
	if rise > floor_snap_length:
		_query.from = global_position + Vector3.UP * 0.15
		_query.to = feet + Vector3.UP * 0.15
		_query.hit_from_inside = true
		if not get_world_3d().direct_space_state.intersect_ray(_query).is_empty():
			return false
	return _has_sight(candidate)


func _has_sight(candidate) -> bool:
	if not is_instance_valid(candidate):
		return false
	return _clear_shot_from(global_position + Vector3.UP * (1.35 * _rank_size), candidate)


func _clear_shot_from(origin: Vector3, candidate) -> bool:
	_query.hit_from_inside = wave_pursuit
	_query.from = origin
	_query.to = candidate.global_position + Vector3(0,1.1,0)
	return get_world_3d().direct_space_state.intersect_ray(_query).is_empty()


func _steer(direction: Vector3, goal := Vector3.INF) -> Vector3:
	return _steering.steer(self,direction,_collider.position.y,_shape.radius,goal)


## A landed blow names its striker before it applies damage. The clone takes up
## the fight wherever the ranger runs to, exactly like every wilderness mob.
func note_attacker(attacker: Node3D) -> void:
	if not alive or replica or not MobSenses.can_target(attacker):
		return
	_senses.notice(attacker,attacker.global_position)
	_target = attacker
	_retarget = 0.0
	_woke = true
	MobSenses.alert_pack(self,attacker,attacker.global_position)


## A neighbour woke or was struck within earshot: take up the same hunt.
func hear_alert(attacker: Node3D, at: Vector3) -> void:
	if not alive or replica or not MobSenses.can_target(attacker) or not attacker is CharacterBody3D:
		return
	mob_wake()
	_target = attacker
	_senses.hear(attacker, at)
	if _target_alive(_target):
		_woke = true


func _floor_height(point: Vector3) -> float:
	_floor_query.from = point + Vector3(0,1.2,0)
	_floor_query.to = point - Vector3(0,2.6,0)
	var hit := get_world_3d().direct_space_state.intersect_ray(_floor_query)
	return float(hit.position.y) if not hit.is_empty() else global_position.y
