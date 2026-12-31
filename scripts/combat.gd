extends Node
## Manual bow and sword combat shared by the frontier and authoritative arena actors.

signal shot(origin: Vector3, direction: Vector3, speed: float, charge: float)
signal thrown(origin: Vector3, direction: Vector3, speed: float, charge: float, weapon: String, weapon_index: int, secondary: bool)
signal skill_requested(point: Vector3, secondary: bool)
signal clash(position: Vector3)
signal defense_resolved(defender_slot: int, position: Vector3, parried: bool)

const Archer = preload("res://scripts/archer.gd")
const SkillRules = preload("res://scripts/skills/skill_rules.gd")
const SkillEffects = preload("res://scripts/skills/skill_effects.gd")
const Traits = preload("res://scripts/attack_traits.gd")
const Elements = preload("res://scripts/elements.gd")
const AirJump = preload("res://scripts/warband/air_jump_state.gd")
const ActionInk = preload("res://scripts/vfx/action_ink.gd")
const BloodFx = preload("res://scripts/blood_fx.gd")
const BladeTrail = preload("res://scripts/blade_trail.gd")
const SfxScript = preload("res://scripts/audio/sfx.gd")
const CombatReceipts = preload("res://scripts/warband/combat_receipts.gd")
const Geo = preload("res://scripts/geo.gd")
const Hitbox = preload("res://scripts/hitbox.gd")
const ImpactRules = preload("res://scripts/impact_rules.gd")
const ItemPassives = preload("res://scripts/item_passives.gd")
const Stamina = preload("res://scripts/stamina.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const BOW_STAMINA := 12.0
const THROW_COOLDOWN := 5.0
const MIN_THROW_COOLDOWN := 0.25
const THROW_DAMAGE := 2.0
const DAGGER_STAMINA := 8.0
const ONE_HAND_STAMINA := 14.0
const TWO_HAND_STAMINA := 24.0
## Bow damage at full draw, in catalog `index` order: the three forged bows and
## the arena's two crossbows. The scout bow is priced for a rapid hand - almost
## a recurve's shaft (35) on a nock clock (`Archer.BOW_DATA`'s
## `recover_seconds`) that runs at half a war bow's.
const BASE_DAMAGE := [35.0, 38.0, 60.0, 90.0, 16.0, 11.0]
## How far from a body an aim point may lie and still be a place that body could
## be shooting at. The longest ray either mode casts is 120 m, so this is the
## sanity bound with room to spare, not a reach.
const AIM_REACH := 400.0
const PARRY_WINDOW := 0.25
const PARRY_STAGGER := 0.8
# Attack interruption is a roll against the share of max health a hit removed.
# A chip under the floor never breaks a swing; a hit at the certain fraction
# always does; the chance ramps linearly between, so a pack of small enemies
# can be traded through while a big hit still lands with weight.
const HIT_STAGGER_FLOOR_FRACTION := 0.05
const HIT_STAGGER_CERTAIN_FRACTION := 0.50
const HIT_STAGGER_MIN := 0.08
const HIT_STAGGER_MAX := 0.62
const HIT_STAGGER_PER_FRACTION := 1.2
# The rig's recoil is presentation only: it rides the same curve but stays
# short enough that a shrugged-off chip still reads as a hit, not a stagger.
const HIT_REACT_MAX := 0.42
const BLOCK_STAMINA := 22.0
const DAGGER_BLOCK_STAMINA := 30.0
const SHIELD_BLOCK_STAMINA := 18.0
const DUAL_BLOCK_SECONDS := 1.0
const WEAK_BLOCK_DAMAGE_SCALE := 0.5
const BLOCK_PUSH_SPEED := 5.5
const BLOCK_FACING_DOT := 0.35
## The guard is a cone around the look direction, in three dimensions. A weapon
## covers a narrower cone than a board: 52 degrees off the guard line is the
## edge of a blade's cover, 66 the edge of a shield's.
const BLOCK_HALF_ANGLE := deg_to_rad(52.0)
const SHIELD_BLOCK_HALF_ANGLE := deg_to_rad(66.0)
## Where a blow's direction is measured from: the chest, so a strike over the
## head and one at the belly are different directions from one attacker.
const BLOCK_CHEST_HEIGHT := 1.15
## How far above the chest a landing counts as a full "from above": a head-high
## contact is a blow a level guard does not answer.
const BLOCK_RISE_METRES := 0.55
## The guard's own direction, set by `face_block` from the way the body looks.
var block_normal := Vector3.BACK
const CLASH_FACING_DOT := 0.35
const CLASH_BOUNCE_SPEED := 4.5
const CLASH_BOT_DELAY := 0.4
const DEFENSE_NONE := 0
const DEFENSE_PARRY := 1
const DEFENSE_BLOCK := 2
const DEFENSE_WEAK_BLOCK := 3
var rig
var aim_point := Vector3.ZERO
var attack_progress := 1.0
var melee_progress := 1.0:
	set(value):
		melee_progress = value
		# Existing callers and tests reset the single-weapon recovery through
		# this field. Keep that behavior; per-hand dual recovery is explicit.
		if is_instance_valid(rig) and rig.weapon != "dual":
			_set_melee_progress("right",value)
var movement_mode := "STANDING"
var grounded := false
var actor: CharacterBody3D
# The rig's weapon_thrown signal carries no slot. Only a physical throw sets it.
var _throw_secondary := false
## Per body, not per weapon. Neither haste nor changing gear resets these clocks.
var throw_cooldown := 0.0
var skill_f_cooldown := 0.0
var release_strike: SkillEffects.Strike
var target_mask := 2
var source_id := -1
var damage_enabled := true
## Backward reconciliation: the host's hitbox history, the rewind its owner
## needs for this fighter and the tick the host is simulating right now.
## `lag_ticks` is 0 for every body the host drives itself.
var lag_rewind = null
var lag_ticks := 0
var lag_tick := 0
## Incoming stagger multiplier from worn trinkets (1.0 is unmodified).
var stagger_scale := 1.0
## Who answers "may this body loose a shaft?" An invalid gate means the body never
## counts ammunition - the arena's bots and the frontier's ranger have no quiver
## of their own. The warband installs one gate on every body it adopts, and it
## reads the party's shared quiver, so a spent quiver keeps the string down.
var ammo_gate: Callable = Callable()
## Only human bodies install this gate. Enemy AI keeps its own attack decisions.
var weapon_attack: Callable
## The admitted staff action also owns the kind of any earned repeat.
var staff_melee := false
var _basic_bow_draw := false

static func _melee_stamina(kit, hand: String = "right") -> float:
	if hand == "right" and (kit.staff_active or kit.swings_two_handed()):
		return TWO_HAND_STAMINA
	var kind: String = kit.off_weapon_kind if hand == "left" else kit.main_hand_kind
	return DAGGER_STAMINA if kind == "dagger" else ONE_HAND_STAMINA

func _pay_attack(base_cost: float) -> bool:
	return not weapon_attack.is_valid() or (_human_ready() and Stamina.spend(actor, base_cost))

func _human_ready() -> bool:
	return not weapon_attack.is_valid() or (actor.get("authoritative") == true \
		and actor.get("alive") == true and actor.get("downed") == false and not actor.get("ability").active)

func begin_staff() -> bool:
	if not weapon_attack.is_valid() or not _human_ready() or not rig.staff_active \
			or not rig.hands_ready_for_action() or stagger_time > 0.0 or rig.is_consuming():
		return false
	staff_melee = false
	update_aim()
	return bool(weapon_attack.call(0.0, 1.0))
# The last validated camera-ray muzzle. Arrows leave along this line instead of
# converging from the animated bow tip to the crosshair point.
var launch_origin := Vector3.INF
var launch_direction := Vector3.ZERO
## Horizontal camera look direction from the latest valid camera ray, preserved
## across close-range shoulder-parallax hits so melee stays facing the view.
var camera_forward := Vector3.ZERO
const CAMERA_MUZZLE_FORWARD := 0.08
var blocking := false
var block_time := 0.0
var stagger_time := 0.0
var clash_cooldown := 0.0
const MAX_SWEEP_STEPS := 32
const MAX_SWEEP_CONTACTS := 32
const CLEAVE_ANGLE_PADDING := deg_to_rad(12.0)
const CLEAVE_BOTTOM := -0.25
const CLEAVE_TOP := 1.85
const MAX_CLEAVE_CONTACTS := 128
## The most bodies one attack may strike. A weapon swing stops dealing damage at
## its cap - one body for every one-handed piece (blades, clubs, daggers, either
## hand of a dual pair), two for a two-hander (the greatsword, the heavy branch, a
## staff) - and one item-skill activation (every beat of a whirlwind, one blast)
## stops at `ABILITY_MAX_VICTIMS`.
const ONE_HAND_MAX_VICTIMS := 1
const TWO_HAND_MAX_VICTIMS := 2
const ABILITY_MAX_VICTIMS := 10
## How far off a beam's own axis a body's aim point may sit and still count as
## inside it: a body is a capsule, so the line's width is its radius plus this.
const BEAM_BODY_MARGIN := 0.5
## A capped cut strikes bodies in the order it crosses them; bodies inside one
## degree of the sweep are crossed together, and the nearest of them goes first.
const CLEAVE_ORDER_STEP := deg_to_rad(1.0)
const SHORTSWORD_SHIN_HEIGHT := 0.24
const SHORTSWORD_LOW_AIM := 0.75
const SHORTSWORD_GUIDE_DOT := cos(deg_to_rad(12.0))
# A place sampled once, not a unit to follow. Only the rig sees this correction.
var _shortsword_guide := Vector3.INF
var _shortsword_press_aim := Vector3.ZERO
var _cleave_query := PhysicsShapeQueryParameters3D.new()
static var _cleave_slices: Dictionary[int, CleaveSlice] = {}
var _melee_query := PhysicsShapeQueryParameters3D.new()
var _melee_shape := CapsuleShape3D.new()
var _blast_query := PhysicsShapeQueryParameters3D.new()
var _blast_shape := SphereShape3D.new()
var _sight_query := PhysicsRayQueryParameters3D.new()
# Camera projectile lanes include fighters; melee occlusion is scenery-only.
var _melee_sight_query := PhysicsRayQueryParameters3D.new()
var _launch_query := PhysicsShapeQueryParameters3D.new()
var _launch_shape := SphereShape3D.new()
var left_melee_progress := 1.0
var right_melee_progress := 1.0
var _left_swing_seconds := float(Archer.dagger_profile(0).seconds)
var _right_swing_seconds := 1.0
var _swings: Dictionary = {}
var _chop_takeoff_pending := false
var _chop_landing_pending := false
## Rig seconds at the last write of each hand's recovery copy (see `_recovery_elapsed`).
var _recovery_stamp := {"left":0.0, "right":0.0}

func _swing_state(hand: String) -> Dictionary:
	if not _swings.has(hand):
		var excluded: Array[RID] = []
		_swings[hand] = {"active":false, "weapon":"", "damage":0.0,
			"victims":{}, "exclude":excluded, "blocked":false,
			"diagonal":false, "reach":0.0, "half_angle":0.0, "side":1.0, "cut":0.0,
			"max_victims":ONE_HAND_MAX_VICTIMS}
	return _swings[hand]

## One swing clock: the rig's. `Combat` keeps a copy of each hand's recovery -
## the HUD, the snapshot and `attack_progress` read it - and every gate reads
## it through here, where it is answered off the rig instead of off a second
## timer:
##
##   * a hand the rig is swinging reports the rig's own clip progress, so a cut
##     can never outlast the animation that performs it;
##   * when equipment changes mid-recovery, the tail drains on the rig's
##     own motion clock;
##   * so a copy that was left behind - the body was not stepped for a while:
##     a paused frame, a downed body, a guest's predicted body - heals on the
##     rig's clock instead of freezing the gate shut. Before this the copy was a
##     second clock advanced only by `ArenaActor.step`, and any frame the rig
##     animated without stepping the body left it mid-swing for good: every
##     click after it was refused, silently. That is the report "clicking after
##     playing for a while makes it impossible to attack".
func melee_progress_for(hand: String) -> float:
	if is_instance_valid(rig) and rig.has_melee(hand):
		return float(rig.melee_progress_for(hand))
	var stored := left_melee_progress if hand == "left" else right_melee_progress
	if stored >= 1.0 or not is_instance_valid(rig):
		return stored
	var seconds := _left_swing_seconds if hand == "left" else _right_swing_seconds
	return minf(1.0,stored + _recovery_elapsed(hand) / maxf(seconds,0.001))

## Rig seconds since this hand's recovery copy was last written. The copy's own
## tail is measured on the motion clock the clip runs on, so it cannot be held
## still by a frame that never reached `advance()`.
func _recovery_elapsed(hand: String) -> float:
	var now := _rig_seconds()
	var stamp := float(_recovery_stamp.get(hand,0.0))
	if now < stamp:
		# A snapshot rewound the rig's animation clock. The tail restarts from
		# here instead of waiting for the clock to climb back to its old value.
		_recovery_stamp[hand] = now
		return 0.0
	return now - stamp

## The rig's animation clock, or 0 for a `Combat` that was never handed one.
func _rig_seconds() -> float:
	return float(rig.motion_seconds()) if is_instance_valid(rig) else 0.0

func _set_melee_progress(hand: String, value: float) -> void:
	if hand == "left":
		left_melee_progress = value
	else:
		right_melee_progress = value
	_recovery_stamp[hand] = _rig_seconds()

## One hand's recovery this frame: the rig's clip while it swings, its own clock
## for the tail. A bare `Combat` with no rig falls back to draining the copy by
## the frame delta.
func _recovered(hand: String, delta: float) -> float:
	if is_instance_valid(rig):
		return melee_progress_for(hand)
	var stored := left_melee_progress if hand == "left" else right_melee_progress
	if stored >= 1.0:
		return 1.0
	var seconds := _left_swing_seconds if hand == "left" else _right_swing_seconds
	return minf(1.0,stored + delta / maxf(seconds,0.001))

func _sync_display_progress() -> void:
	if is_instance_valid(rig) and rig.weapon == "dual":
		if rig.has_melee("right"):
			melee_progress = melee_progress_for("right")
		elif rig.has_melee("left"):
			melee_progress = melee_progress_for("left")
		else:
			melee_progress = minf(melee_progress_for("left"),melee_progress_for("right"))
	else:
		melee_progress = melee_progress_for("right")

func setup(archer: Node3D, initial_aim: Vector3) -> void:
	rig = archer
	aim_point = initial_aim
	rig.arrow_released.connect(_on_rig_shot)
	rig.weapon_thrown.connect(_on_rig_throw)
	rig.melee_started.connect(_on_melee_started)
	rig.melee_sweep.connect(_on_melee_sweep)
	rig.loadout_changed.connect(_on_loadout_changed)
	rig.staff_obstructed = _staff_obstructed
	_melee_query.shape = _melee_shape
	_melee_query.margin = 0.001
	_cleave_query.margin = 0.0
	_blast_query.shape = _blast_shape
	_blast_query.margin = 0.0
	_melee_sight_query.collision_mask = 1
	_melee_sight_query.hit_from_inside = true
	_launch_shape.radius = 0.02
	_launch_query.shape = _launch_shape
	_launch_query.collision_mask = 1
	_launch_query.margin = 0.001

func set_aim(point: Vector3) -> void:
	if point.is_finite():
		aim_point = point
		update_aim()

func clear_camera_ray(clear_view: bool = false) -> void:
	launch_origin = Vector3.INF
	launch_direction = Vector3.ZERO
	if clear_view:
		camera_forward = Vector3.ZERO

func set_camera_ray(ray_origin: Vector3, ray_direction: Vector3) -> void:
	# Physics arrows follow the exact center crosshair, not a converging line
	# from the animated bow. The muzzle is relocated onto that camera ray only
	# when the point and its link to the rendered tip are clear. Otherwise
	# keep the rendered tip instead of shooting through geometry.
	clear_camera_ray()
	if not is_instance_valid(actor) or not is_instance_valid(rig):
		return
	if not ray_origin.is_finite() or not ray_direction.is_finite():
		return
	var direction := ray_direction.normalized()
	if direction.length_squared() < 0.5:
		return
	var cam_flat := Vector3(direction.x, 0.0, direction.z)
	if cam_flat.length_squared() >= 0.0001:
		camera_forward = cam_flat.normalized()
	var anchor: Vector3 = actor.global_position
	var crouch = actor.get("crouch")
	anchor.y += crouch.camera_height() if is_instance_valid(crouch) else 1.2
	if ray_origin.distance_squared_to(anchor) > 256.0:
		return
	var anchor_offset := anchor - ray_origin
	var actor_depth := maxf(0.0,anchor_offset.dot(direction))
	# A legitimate shoulder-camera ray passes within a shoulder offset of the
	# actor. When a remote peer is sprinting/rolling under internet latency,
	# their predicted camera ray can sit >2 m laterally from the host's lagged
	# position: re-anchor cleanly onto the host body aimed at `aim_point`
	# instead of silently discarding the camera ray and firing crooked.
	if (anchor_offset - direction * actor_depth).length() > 2.0:
		var reanchored := aim_point - anchor
		if not reanchored.is_finite() or reanchored.length_squared() <= 0.04:
			return
		ray_origin = anchor
		direction = reanchored.normalized()
		anchor_offset = Vector3.ZERO
		actor_depth = 0.0
	var aim_depth := (aim_point-ray_origin).dot(direction)
	if not is_finite(aim_depth) or aim_depth <= actor_depth + CAMERA_MUZZLE_FORWARD + 0.02:
		return
	var min_depth := actor_depth + CAMERA_MUZZLE_FORWARD
	var max_depth := aim_depth - 0.02
	var tip: Vector3 = rig.get_arrow_origin()
	var tip_depth := (tip-ray_origin).dot(direction)
	var space := actor.get_world_3d().direct_space_state
	var excluded: Array[RID] = [actor.get_rid()]
	var path_end := ray_origin + direction * max_depth
	# Prefer the camera-ray point nearest the rendered arrow tip so the visual
	# relocation is short. The capsule-depth muzzle is the fallback.
	for depth in [clampf(tip_depth,min_depth,max_depth),clampf(actor_depth+0.12,min_depth,max_depth)]:
		var origin := ray_origin + direction * float(depth)
		if not _launch_point_clear(space,origin,excluded):
			continue
		if not _launch_line_clear(space,origin,path_end,excluded):
			continue
		if not _launch_line_clear(space,tip,origin,excluded):
			continue
		launch_origin = origin
		launch_direction = direction
		return

func _launch_point_clear(space: PhysicsDirectSpaceState3D, point: Vector3, excluded: Array[RID]) -> bool:
	_launch_query.transform = Transform3D(Basis.IDENTITY,point)
	_launch_query.motion = Vector3.ZERO
	_launch_query.collision_mask = 1 | target_mask
	_launch_query.exclude = excluded
	return space.intersect_shape(_launch_query,1).is_empty()

func _launch_line_clear(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, excluded: Array[RID]) -> bool:
	if from.distance_squared_to(to) < 0.000001:
		return true
	_sight_query.from = from
	_sight_query.to = to
	_sight_query.collision_mask = 1 | target_mask
	_sight_query.exclude = excluded
	return space.intersect_ray(_sight_query).is_empty()

func can_draw() -> bool:
	# A leap is not a reason to lower the bow: the string is drawn with the arms,
	# so a body running or in the air keeps shooting. Only a roll, a stagger or a
	# spent quiver keeps it down.
	return rig.weapon == "bow" and rig.hands_ready_for_action() \
		and rig._roll_progress < 0.0 and stagger_time <= 0.0 and not quiver_empty()

## True when the gate itself is the reason the string will not come up, so a
## caller can say "out of arrows" instead of "the bow would not draw".
func quiver_empty() -> bool:
	return ammo_gate.is_valid() and not bool(ammo_gate.call())

func begin_draw(arrows: int = 1, basic_only: bool = false) -> bool:
	if not _human_ready() or not can_draw():
		return false
	if weapon_attack.is_valid() and not Stamina.can_pay(actor, BOW_STAMINA * arrows):
		return false
	stop_block()
	rig.begin_draw()
	_basic_bow_draw = basic_only
	if arrows > 1: rig.stack_nock(arrows - 1)
	if rig.is_crossbow():
		# Commit through the ordinary release gate now, not on button-up.
		release_draw()
	else:
		update_aim()
	return true

static func throw_interval(reduction: float, skill_id: String = "throw", rank := 1) -> float:
	var base := THROW_COOLDOWN if skill_id == "throw" else SkillRules.cooldown(skill_id, rank)
	return maxf(MIN_THROW_COOLDOWN, base * (1.0 - reduction))

func _skill(secondary: bool) -> String:
	return actor.skill_for(secondary) if is_instance_valid(actor) and actor.has_method("skill_for") else ""

func skill_interval(secondary := false) -> float:
	var id := _skill(secondary)
	if id.is_empty():
		return MIN_THROW_COOLDOWN
	var run = actor.bonus_run() if (is_instance_valid(actor) and actor.has_method("bonus_run")) else (actor.get("roguelite") if is_instance_valid(actor) else null)
	var reduction: float = run.engine.stat("throw_cooldown_reduction") if is_instance_valid(run) else 0.0
	var rank := SkillRules.level(actor)
	if is_instance_valid(run) and run.has_method("effective_skill_level") and id != "throw":
		rank = maxi(rank, int(run.effective_skill_level(id)))
	return throw_interval(reduction, id, rank)

func skill_cooldown(secondary := false) -> float:
	return skill_f_cooldown if secondary else throw_cooldown

func set_skill_cooldown(secondary: bool, seconds: float) -> void:
	if secondary: skill_f_cooldown = maxf(0.0, seconds)
	else: throw_cooldown = maxf(0.0, seconds)

## An instant skill does not steal the weapon's action. In particular the
## player may keep a spell or bow button held.
func _instant_skill(predicted: bool, secondary: bool) -> bool:
	var id := _skill(secondary)
	if id.is_empty():
		return false
	if not actor.alive or actor.downed or actor.floor_pending or rig.weapon == "none" \
			or stagger_time > 0.0 or rig.is_consuming() or not _throw_available(secondary):
		return false
	if predicted:
		if damage_enabled or not actor.predicting: return false
	elif not actor.authoritative or not damage_enabled:
		return false
	if not Stamina.spend_price(actor, skill_stamina(actor)): return false
	set_skill_cooldown(secondary, skill_interval(secondary))
	if not predicted: skill_requested.emit(aim_point, secondary)
	return true

## Both slots share the basic attack discount. Their saving is a flat amount off
## that price, once per activation regardless of the number of echoes.
static func skill_stamina(body) -> float:
	var base := BOW_STAMINA if body.rig.weapon == "bow" else _melee_stamina(body.rig)
	var run = body.bonus_run() if (is_instance_valid(body) and body.has_method("bonus_run")) else (body.roguelite if is_instance_valid(body) else null)
	if not is_instance_valid(run): return base
	return maxf(0.0, Stamina.cost(body, base) - run.engine.stat("skill_stamina_flat"))

func _throw_available(secondary: bool) -> bool:
	if skill_cooldown(secondary) > 0.000001: return false
	var run = actor.get("roguelite") if is_instance_valid(actor) else null
	return not is_instance_valid(run) or run.has_throw(secondary)

func can_throw(secondary := false) -> bool:
	return rig.can_prepare_throw() and stagger_time <= 0.0 \
		and melee_progress >= 1.0-0.000001 and _throw_available(secondary)

## The press commits the selected skill, with no second input or draw timer.
func begin_throw(secondary := false) -> bool:
	var id := _skill(secondary)
	if id.is_empty():
		return false
	if id != "throw":
		return _instant_skill(false, secondary)
	return _human_ready() and _throw_weapon(secondary, weapon_attack.is_valid())

func _throw_weapon(secondary: bool, pay_stamina: bool) -> bool:
	if not can_throw(secondary):
		return false
	var price := skill_stamina(actor) if pay_stamina else 0.0
	if pay_stamina and actor.stamina < price:
		return false
	stop_block()
	if not rig.begin_throw():
		return false
	if pay_stamina and not Stamina.spend_price(actor, price):
		rig.cancel_draw()
		return false
	_throw_secondary = secondary
	update_aim()
	rig.release_throw()
	return true

## A melee proc launches a copy without interrupting the swing, redirecting
## the player's aim, or resetting the hand's independent recovery clock.
func can_trigger_throw(secondary := false) -> bool:
	return not _skill(secondary).is_empty() and rig.weapon != "none" and stagger_time <= 0.0 \
		and _throw_available(secondary) and actor.stamina >= skill_stamina(actor)

func trigger_throw(at: Vector3, secondary := false) -> void:
	var id := _skill(secondary)
	if id.is_empty():
		return
	var origin: Vector3 = rig.get_throw_origin()
	var direction := origin.direction_to(at)
	if direction.is_zero_approx() or not _throw_available(secondary) or not Stamina.spend_price(actor, skill_stamina(actor)):
		return
	set_skill_cooldown(secondary, skill_interval(secondary))
	if id != "throw":
		skill_requested.emit(at, secondary)
	else:
		_emit_throw(origin, direction, rig.throw_speed(), 1.0, rig.throw_weapon_name(), rig.throw_weapon_index(), secondary)

## A guard is a stance of the arm, not of the feet: it goes up standing, walking,
## running, sliding or in the air, and a leap carries the one already raised. What
## refuses it outright is the body rather than the ground - a stagger, a flip
## already under way, no blade in hand - and the pool is the caller's rule
## (`WarbandBody.set_block` checks the player's stamina first).
##
## `interrupt` is the player's own press, and it is the reflex action: the guard
## takes the hands from whatever they were doing - a cut's recovery, a throw, a
## skill, a drink - and the cut it interrupts deals no further blows. Left false
## an enemy with busy hands refuses the guard and finishes its swing.
func start_block(forward: Vector3, interrupt: bool = false) -> bool:
	if blocking:
		return true
	if stagger_time > 0.0 or not rig.can_guard() or rig._roll_progress >= 0.0:
		return false
	if is_instance_valid(actor) and actor.get("alive") == false:
		return false
	if rig.is_ability() and not rig.is_spell_pose() and not interrupt:
		return false
	if interrupt and (not rig.hands_ready_for_action() or rig.is_melee() or rig.is_consuming()):
		# A reflex guard closes the ordinary hand action, even a released
		# throw's recovery. A spell running behind that hand is unaffected.
		stop_for_action()
		rig.finish_recovery()
	blocking = true
	block_time = 0.0
	_set_block_normal(forward)
	rig.set_blocking(true,forward)
	return true

func stop_block() -> void:
	if not blocking:
		return
	blocking = false
	block_time = 0.0
	if is_instance_valid(rig):
		rig.set_blocking(false)

## Take a held guard down whatever the player is holding. No landed blow does
## this: a raised blade meets every blow it can pay for, so the crowd is stood off
## by the guard the player is holding rather than by clicking the button again
## between blows. The callers are the forced drops - an empty pool
## (`WarbandBody._resolve_motion`) and a stagger (`stagger`) - and who else it
## applies to is the caller's rule.
func break_guard() -> void:
	stop_block()

func face_block(forward: Vector3) -> void:
	if blocking and is_instance_valid(rig):
		_set_block_normal(forward)
		rig.face_block(forward)


## The direction the guard is held in, as a unit vector. A guard raised to the
## sky is `Vector3.UP`; a level one is the way the body looks. Invalid or empty
## answers the body's own facing, so a caller with no eye still blocks forward.
func _set_block_normal(forward: Vector3) -> void:
	if forward.is_finite() and forward.length_squared() > 0.000001:
		block_normal = forward.normalized()
		return
	var flat: Vector3 = -rig.global_basis.z if is_instance_valid(rig) else Vector3.FORWARD
	block_normal = flat.normalized()


## `contact` is where the blow would land, when the caller knows it. The guard has
## to cover *that*: a raised guard meets what falls on the head and misses what
## comes at the chest, and a level one is the other way round.
func resolve_melee_defense(attacker_position: Vector3, contact: Vector3 = Vector3.INF) -> int:
	if not is_instance_valid(rig) or rig._roll_progress >= 0.0:
		return DEFENSE_NONE
	if is_instance_valid(actor) and actor.get("alive") == false:
		return DEFENSE_NONE
	var origin: Vector3 = actor.global_position if is_instance_valid(actor) else rig.global_position
	var to_attacker := attacker_position - origin
	to_attacker.y = 0.0
	var forward: Vector3 = -rig.global_basis.z
	forward.y = 0.0
	var facing := to_attacker.length_squared() <= 0.000001 or forward.length_squared() <= 0.000001 \
		or forward.normalized().dot(to_attacker.normalized()) >= BLOCK_FACING_DOT
	# The guard is a cone around the way the body is *looking*, in three
	# dimensions. What has to be covered is the strike itself: its bearing comes
	# from where the attacker stands, its height from where the blow would land.
	# A guard held up therefore stops what falls on the head and leaves the belly
	# open, and a guard held level does not answer a blow from directly above.
	var guard := block_normal
	if guard.length_squared() < 0.000001:
		guard = forward.normalized() if forward.length_squared() > 0.000001 else Vector3.FORWARD
	var bearing := to_attacker
	if bearing.length_squared() <= 0.000001:
		bearing = guard
	bearing = bearing.normalized()
	var rise := 0.0
	if contact.is_finite():
		rise = clampf((contact.y - origin.y - BLOCK_CHEST_HEIGHT) / BLOCK_RISE_METRES,-1.0,1.0)
	var needed := (bearing + Vector3.UP * rise).normalized()
	var cone := cos(SHIELD_BLOCK_HALF_ANGLE if rig.shield_equipped else BLOCK_HALF_ANGLE)
	var in_guard := needed.length_squared() <= 0.000001 or needed.dot(guard) >= cone
	# The wheel raises a paid, directional guard for a dual wielder. Without it,
	# retain the strike-window parry and the matched-sword passive.
	if rig.weapon == "dual":
		if blocking:
			return DEFENSE_BLOCK if not rig.is_melee() and in_guard else DEFENSE_NONE
		if rig.in_strike_window() and facing:
			return DEFENSE_PARRY
		if rig.has_method("dual_block_chance") \
				and randf() < float(rig.dual_block_chance()):
			return DEFENSE_BLOCK
		return DEFENSE_NONE
	if not blocking or rig.is_melee() or not in_guard:
		return DEFENSE_NONE
	# A shield is a full block inside its cone and never parries.
	if rig.shield_equipped:
		return DEFENSE_BLOCK
	# A dagger cannot set a proper edge or lever: it never parries and only
	# softens a hit. Swords retain the timing-based parry/block split.
	if rig.weapon == "dagger":
		return DEFENSE_WEAK_BLOCK
	return DEFENSE_PARRY if block_time <= PARRY_WINDOW else DEFENSE_BLOCK

func block_stamina_cost() -> float:
	if rig.shield_equipped:
		return SHIELD_BLOCK_STAMINA
	return DAGGER_BLOCK_STAMINA if rig.weapon == "dagger" else BLOCK_STAMINA

static func stagger_chance(amount: float, max_health: float = 100.0) -> float:
	if max_health <= 0.0:
		return 1.0
	var fraction := maxf(amount,0.0)/max_health
	return clampf((fraction-HIT_STAGGER_FLOOR_FRACTION) \
		/(HIT_STAGGER_CERTAIN_FRACTION-HIT_STAGGER_FLOOR_FRACTION),0.0,1.0)

## The chance this blow staggers, with the piece that landed it counted: a blunt
## head adds its weight (`ItemPassives.stagger_bonus`) on top of the damage roll,
## so a club that takes a sixth of a pool still rocks the body it lands on.
static func stagger_chance_for(amount: float, max_health: float = 100.0,
		weapon_class: String = "") -> float:
	return clampf(stagger_chance(amount,max_health)+ItemPassives.stagger_bonus(weapon_class),
		0.0,1.0)

## How long a landed stagger holds a body, unrolled: the damage ramp, then the
## striking piece's own hold on top of it, inside the same ceiling.
static func stagger_seconds(amount: float, max_health: float = 100.0,
		weapon_class: String = "") -> float:
	var fraction := maxf(amount,0.0)/max_health if max_health > 0.0 else 1.0
	var base := clampf(HIT_STAGGER_MIN+fraction*HIT_STAGGER_PER_FRACTION,
		HIT_STAGGER_MIN,HIT_STAGGER_MAX)
	return minf(base*(1.0+ItemPassives.stagger_hold(weapon_class)),HIT_STAGGER_MAX)

func stagger_from_damage(amount: float, max_health: float = 100.0,
		weapon_class: String = "") -> float:
	# Returns the rig's visible recoil in every case. Only a landed roll also
	# cancels the swing, guard and movement: the fraction of max health carries
	# the weight, so 5% chips are traded through and 50% hits always interrupt -
	# a blunt head rolls for far more of that line than its damage alone earns.
	var seconds := stagger_seconds(amount,max_health,weapon_class) \
		* clampf(stagger_scale,0.0,1.0)
	if randf() >= stagger_chance_for(amount,max_health,weapon_class):
		return minf(seconds,HIT_REACT_MAX)
	stagger(seconds)
	return seconds

## The same roll for a body with no `Combat` of its own - a mob. An edge does not
## break a line however hard it lands, so only a piece with weight of its own
## rolls at all; `0.0` means this blow did not stagger it.
static func blunt_stagger(amount: float, max_health: float, weapon_class: String) -> float:
	if ItemPassives.stagger_bonus(weapon_class) <= 0.0:
		return 0.0
	if randf() >= stagger_chance_for(amount,max_health,weapon_class):
		return 0.0
	return stagger_seconds(amount,max_health,weapon_class)

func stagger(seconds: float) -> void:
	stagger_time = maxf(stagger_time,seconds)
	_clear_shortsword_guide()
	_interrupt_performance()
	stop_block()
	for hand in ["left","right"]:
		var state := _swing_state(hand)
		state.active = false
		state.blocked = false
		state.victims.clear()
		state.exclude.clear()
	left_melee_progress = 1.0
	right_melee_progress = 1.0
	attack_progress = 1.0
	melee_progress = 1.0
	if is_instance_valid(rig) and rig.is_melee():
		rig.end_melee()
	if is_instance_valid(rig) and rig.is_ability():
		rig.cancel_ability()

func release_draw() -> void:
	if rig.phase not in ["DRAWING", "HOLDING"]:
		return
	update_aim()
	if weapon_attack.is_valid():
		if not _human_ready() or quiver_empty() or stagger_time > 0.0 \
				or not _pay_attack(BOW_STAMINA * rig.nock_arrows()):
			rig.cancel_draw()
			return
		if not _basic_bow_draw and weapon_attack.call(get_attack_interval(), clampf(rig.draw_amount, 0.0, 1.0)):
			return
	_release_string()

func _release_string() -> void:
	if launch_origin.is_finite() and launch_direction.length_squared() > 0.5:
		rig.release_string(launch_origin,launch_direction)
	else:
		rig.release_string()

func _on_loadout_changed() -> void:
	staff_melee = false
	_basic_bow_draw = false
	_clear_shortsword_guide()
	stop_block()

## An explicit interrupt applies even if another pose has taken the hands.
func stop() -> void:
	_interrupt_performance()
	stop_for_action()

func _interrupt_performance() -> void:
	if not is_instance_valid(actor):
		return
	var run = actor.get("roguelite")
	if is_instance_valid(run): run.clear_extra_attacks()
	var runner = actor.get("ability")
	if is_instance_valid(runner):
		runner.cancel()

## Release the current hands/pose without cancelling detached spell gameplay.
func stop_for_action(keep_swings: bool = false) -> void:
	clear_camera_ray()
	_basic_bow_draw = false
	# `keep_swings` is for the cancellations the feet cause: a jump that turns
	# into a roll, or a roll committed mid-cut, takes the body's footing and
	# nothing else. The blade already swinging keeps its clock and its contact.
	if not keep_swings:
		_clear_shortsword_guide()
		_chop_takeoff_pending = false
		_chop_landing_pending = false
		for hand in ["left","right"]:
			var state := _swing_state(hand)
			state.active = false
			state.blocked = false
			state.victims.clear()
			state.exclude.clear()
	stop_block()
	rig.cancel_draw()
	# A roll keeps the paid cut; hand transitions normally end it.
	if not keep_swings and rig.is_melee():
		rig.end_melee()
	if rig.is_ability():
		rig.cancel_ability()
	_sync_display_progress()

## Take-off interrupts consumables and clears idle bow state, not a held draw,
## skill, guard or swing. Keep the per-hand recovery clocks running.
func stop_for_airborne() -> void:
	if rig.is_ability() or rig.phase in ["DRAWING", "HOLDING", "T_DRAW", "T_HOLD"]:
		return
	rig.cancel_draw()
	_sync_display_progress()

func begin_melee(hand: String = "right", variant: String = "overhead") -> bool:
	var key := "left" if hand == "left" else "right"
	# A blade is swung with the hands, not the feet: a body at a run, in the air
	# or in the middle of a roll keeps its cut. Only a stagger takes the swing
	# away - and starting one never stops a run, a jump or a roll.
	if stagger_time > 0.0 or not _human_ready():
		return false
	if key == "left":
		if rig.weapon != "dual":
			return false
	elif rig.weapon not in ["sword","dagger","dual"]:
		return false
	if not rig.accepts_melee_variant(key, variant):
		return false
	var requested := variant
	if melee_progress_for(key) < 1.0 - 0.000001 or not rig.can_begin_melee(key):
		return false
	var other_active: bool = rig.is_melee()
	if other_active and rig.weapon != "dual":
		return false
	if not _pay_attack(_melee_stamina(rig, key)):
		return false
	if other_active:
		# Overlapping dual swing: the other hand keeps its clock and contacts.
		stop_block()
	else:
		stop_for_action()
	update_aim()
	staff_melee = bool(rig.staff_active)
	# Weapon techniques perform with the main hand. An offhand press always
	# pays for its own swing and can still trigger the usual contact effects.
	if key == "right" and weapon_attack.is_valid() and weapon_attack.call(rig.swing_interval(key, requested), 1.0):
		rig.commit_swing_variant(requested)
		return true
	if not rig.begin_melee(key,requested):
		return false
	_set_melee_progress(key,0.0)
	attack_progress = 0.0
	_sync_display_progress()
	# The swing is heard when it is committed, not when it lands: every body
	# that swings - the soul, an ally, a cultist, a bot in the yard - comes
	# through here, so this is the one place a whoosh belongs. The hand matters:
	# the off hand of a dual pair may be the dagger, and a dagger must not sound
	# like the sword beside it. The variant matters too: a stab is a push, not
	# an arc.
	var sound_at := _sound_point()
	SfxScript.swing(rig, sound_at, key, requested)
	if damage_enabled:
		CombatReceipts.record_fx("swing", sound_at, [SfxScript.swing_event(rig, key, requested), source_id])
	return true


## Where a swing is heard from: chest height on the body, so a listener hears a
## body at its own distance rather than at the ground under it.
func _sound_point() -> Vector3:
	if is_instance_valid(actor):
		return actor.global_position + Vector3.UP * 1.2
	if is_instance_valid(rig):
		return rig.global_position
	return Vector3.ZERO

## Only a movement authority calls these. The press arms one beat on the
## actual swing clock, not a timer that survives a guard/swap or roof denial.
func strike_lift(cast_speed: float, dt: float, allowed: bool, support: KinematicCollision3D) -> float:
	var speed := cast_speed
	var normal := false
	if _chop_takeoff_pending:
		if not rig.is_heavy_overhead():
			_chop_takeoff_pending = false
		else:
			var window: Vector2 = rig.chop_flight_window()
			var before: float = rig.chop_clock()
			if before + dt >= window.x:
				_chop_takeoff_pending = false
				speed = AirJump.strike_speed(before, window.y, dt)
				normal = true
	if speed <= 0.0 or not allowed or not AirJump.can_lift(actor, support, speed, dt):
		if normal and rig.is_greatsword_overhead(): ActionInk.cancel_load(rig, ActionInk.ORDINARY)
		return 0.0
	_chop_landing_pending = normal
	return speed

func after_strike_move(strike_flight: bool, landed: bool) -> void:
	if not _chop_landing_pending:
		return
	if not strike_flight or not rig.is_heavy_overhead():
		_chop_landing_pending = false
	elif landed:
		_chop_landing_pending = false
		var world_parent := actor.get_parent() as Node3D
		if world_parent != null and rig.is_greatsword_overhead():
			ActionInk.cancel_load(rig, ActionInk.ORDINARY)
			ActionInk.beat(world_parent, rig, ActionInk.ORDINARY, "land", 0, -rig.global_basis.z)
		actor.emit_signal(&"overhead_landed")


func _on_melee_started(hand: String) -> void:
	if hand == "right":
		_chop_takeoff_pending = rig.is_heavy_overhead()
		_chop_landing_pending = false
		if rig.is_greatsword_overhead() and is_instance_valid(actor) and actor.get("authoritative") == true:
			ActionInk.prepare(actor.get_parent() as Node3D, rig, ActionInk.ORDINARY, null, -rig.global_basis.z)
	var state := _swing_state(hand)
	state.active = true
	state.blocked = false
	state.weapon = rig.weapon
	state.damage = rig.swing_damage(hand)
	state.strike = SkillEffects.commit(actor)
	# The arena's swing layer: damage mods, the crit roll and the knockback share
	# of the blow are decided here, once per cut, on the authority. A campaign
	# body answers the plain number and this block changes nothing.
	state.crit = false
	state.knockback = 1.0
	state.magnetic_weld = false
	state.preserve_corpse = false
	var extra_reach := 0.0
	var extra_victims := 0
	var force_cleave := false
	var heavy_cleave := false
	var extra_half_angle := 0.0
	if is_instance_valid(actor) and actor.has_method("roguelite_melee_swing"):
		var swing: Dictionary = actor.roguelite_melee_swing(
			float(state.damage), hand, rig.melee_variant(hand))
		state.damage = float(swing.get("damage", state.damage))
		state.crit = bool(swing.get("crit", false))
		state.knockback = float(swing.get("knockback", 1.0))
		state.magnetic_weld = bool(swing.get("magnetic_weld", false))
		state.preserve_corpse = bool(swing.get("preserve_corpse", false))
		# Big Claws buys reach, and it is bought for this hand alone: the cost of
		# the row is paid on the cut it widens.
		extra_reach = maxf(0.0, float(swing.get("reach", 0.0)))
		extra_victims = maxi(0, int(swing.get("extra_victims", 0)))
		force_cleave = bool(swing.get("force_cleave", false))
		heavy_cleave = bool(swing.get("heavy_cleave", false))
		extra_half_angle = maxf(0.0, float(swing.get("extra_half_angle", 0.0)))
	state.staff = hand == "right" and rig.swing_weapon_class(hand) == "staff"
	# Broad staff cuts share the feet-to-torso sector with other melee sweeps:
	# a horizontal shaft must not pass harmlessly over short grounded foes.
	# Overheads and thrusts retain their precise moving-weapon contacts.
	state.diagonal = rig.is_diagonal_swing(hand)
	state.variant = rig.melee_variant(hand)
	state.cleave = state.diagonal or force_cleave or state.variant in ["rising_return", "hewing_cut"]
	state.follows_edge = state.diagonal and hand == "right" and rig.is_one_hand_shortsword()
	state.reach = rig.melee_reach(hand) + extra_reach
	state.half_angle = minf(PI * 0.49, rig.melee_half_angle(hand) + extra_half_angle)
	# Whether the piece in the main hand is swung with both: a two-handed
	# overhead that kills is the one cut that takes a body in two.
	state.two_handed = (hand == "right" and not state.staff and rig.swings_two_handed()) or heavy_cleave
	state.side = -1.0 if state.variant == "diagonal_left" else 1.0
	state.forward = _melee_forward(actor.global_position if is_instance_valid(actor) else rig.global_position)
	state.cut = 0.0
	state.max_victims = _swing_victim_cap(hand) + extra_victims
	# Snapshot lag window for this swing so a later RPC/frame cannot overwrite it mid-cut.
	state.lag_ticks = lag_ticks
	state.victims.clear()
	state.exclude.clear()
	if is_instance_valid(actor):
		state.exclude.append(actor.get_rid())
	if state.follows_edge and damage_enabled and is_instance_valid(actor) and rig._roll_progress < 0.0:
		_guide_shortsword_height(rig.melee_reach(hand), state.exclude)
	var seconds: float = rig.melee_seconds(hand)
	if hand == "left":
		_left_swing_seconds = seconds
	else:
		_right_swing_seconds = seconds

## A distant crosshair can pass over a short foe. Only the first body on the
## shin-high line may suggest a lower cut; the normal chest-to-contact scenery
## check still applies. A close crosshair stays literal unless it touches that body.
func _guide_shortsword_height(reach: float, excluded: Array[RID]) -> void:
	var feet: Vector3 = rig.global_position
	var flat := aim_point - feet
	flat.y = 0.0
	var depth := flat.length()
	if depth < 0.01:
		return
	var direction := flat / depth
	var shin := feet + Vector3.UP * SHORTSWORD_SHIN_HEIGHT
	var query := PhysicsRayQueryParameters3D.create(shin, shin + direction * reach, 1 | target_mask, excluded)
	query.hit_from_inside = true
	var space := actor.get_world_3d().direct_space_state
	var hit := space.intersect_ray(query)
	var unit: CollisionObject3D = hit.get("collider")
	if not _strikeable(unit) or not (unit.collision_layer & target_mask) or not unit.has_method("get_aim_position"):
		return
	var centre: Vector3 = unit.call("get_aim_position")
	if centre.y > feet.y + SHORTSWORD_LOW_AIM:
		return
	if depth <= reach and not centre.is_equal_approx(aim_point):
		# Straddle the reported surface by a centimetre, including its ceiling.
		var inward := aim_point.direction_to(centre) * 0.01
		query.from = aim_point - inward
		query.to = aim_point + inward
		if space.intersect_ray(query).get("collider") != unit:
			return
	_melee_sight_query.from = feet + Vector3.UP * (1.0 - 0.45 * rig._crouch_amount)
	_melee_sight_query.to = centre
	_melee_sight_query.exclude = excluded
	if not space.intersect_ray(_melee_sight_query).is_empty():
		return
	_shortsword_press_aim = aim_point
	_shortsword_guide = feet + direction * clampf((centre - feet).dot(direction), 0.01, reach)
	_shortsword_guide.y = centre.y
	rig.aim_at(_shortsword_guide, false) # begin_melee solves the initial pose after its signal.

func _clear_shortsword_guide() -> void:
	if _shortsword_guide != Vector3.INF:
		_shortsword_guide = Vector3.INF
		rig.aim_at(aim_point, false)

func _presentation_aim() -> Vector3:
	if _shortsword_guide == Vector3.INF:
		if is_instance_valid(rig) and rig.weapon in ["sword", "dagger", "dual"]:
			var feet_pos: Vector3 = rig.global_position
			var to_aim: Vector3 = aim_point - feet_pos
			to_aim.y = 0.0
			var dist_sq := to_aim.length_squared()
			if camera_forward.length_squared() > 0.5:
				if dist_sq < 1.25 * 1.25 and (dist_sq < 0.0001 or to_aim.normalized().dot(camera_forward) < 0.75):
					return Vector3(feet_pos.x + camera_forward.x * 2.5, aim_point.y, feet_pos.z + camera_forward.z * 2.5)
			else:
				var face: Vector3 = -rig.global_basis.z
				face.y = 0.0
				if face.length_squared() >= 0.0001 and dist_sq < 0.85 * 0.85:
					var f := face.normalized()
					if dist_sq < 0.0001 or to_aim.normalized().dot(f) < 0.35:
						return Vector3(feet_pos.x + f.x * 2.5, aim_point.y, feet_pos.z + f.z * 2.5)
		return aim_point
	if rig.has_melee("right") and rig._roll_progress < 0.0:
		var feet: Vector3 = rig.global_position
		var flat := aim_point - feet
		flat.y = 0.0
		var direction := flat.normalized()
		var to_guide := _shortsword_guide - feet
		to_guide.y = 0.0
		var chest := feet + Vector3.UP * BLOCK_CHEST_HEIGHT
		if direction.dot(to_guide.normalized()) >= SHORTSWORD_GUIDE_DOT \
				and chest.direction_to(aim_point).dot(chest.direction_to(_shortsword_press_aim)) >= SHORTSWORD_GUIDE_DOT:
			var point := feet + direction * to_guide.dot(direction)
			point.y = _shortsword_guide.y
			return point
	_shortsword_guide = Vector3.INF
	return aim_point

## How many bodies one swing of `hand` may strike: two for a two-handed piece in
## the main hand, one for everything else - the off hand of a dual pair is always
## a one-hander.
func _swing_victim_cap(hand: String) -> int:
	if hand == "right" and (rig.swings_two_handed() or rig.swing_weapon_class(hand) == "staff"):
		return TWO_HAND_MAX_VICTIMS
	return ONE_HAND_MAX_VICTIMS

## True once a swing has struck as many bodies as its weapon allows.
func _swing_spent(state: Dictionary) -> bool:
	return state.victims.size() >= int(state.get("max_victims", ONE_HAND_MAX_VICTIMS))

func _can_damage_melee(hand: String, state: Dictionary) -> bool:
	# No roll gate: a cut thrown mid-roll is still a cut, and the blade samples
	# it emits are the ones the body's own sweep produced.
	return damage_enabled and state.active and not state.blocked \
		and is_instance_valid(actor) and actor.get("alive") != false \
		and rig.weapon == state.weapon and rig.has_melee(hand) \
		and not _swing_spent(state)

## Resolves one blade sample against the present world, then against the world
## the client's owner was drawing: a body that stepped out of the cut since the
## shooter's frame still takes the blow it saw land.
func _on_melee_sweep(hand: String, previous_base: Vector3, previous_tip: Vector3,
		current_base: Vector3, current_tip: Vector3, radius: float) -> void:
	var state := _swing_state(hand)
	if not _can_damage_melee(hand,state) or radius <= 0.0:
		return
	# Present and rewound sector contacts share one crossing order and cap.
	# Both worlds consume the same angular interval, not just its final angle.
	if bool(state.get("cleave", state.diagonal)) or (not state.staff and rig._roll_progress >= 0.0):
		_sweep_cleave(hand, state, previous_tip, current_tip)
		return
	_sweep_blade(hand,state,previous_base,previous_tip,current_base,current_tip,radius)
	_lag_melee_strike(hand,state,previous_base,previous_tip,current_base,current_tip,radius)
	if _can_damage_melee(hand, state):
		var progress: float = rig.melee_cut_progress(hand)
		var assist_at := 0.38 if str(state.get("variant", "")) == "stab" else 0.62
		if progress >= assist_at:
			_sweep_frontal_assist(hand, state)

func _sweep_blade(hand: String, state: Dictionary, previous_base: Vector3, previous_tip: Vector3,
		current_base: Vector3, current_tip: Vector3, radius: float) -> void:
	# Precision attacks still follow the blade. Daggers retain their short
	# thrust envelope; broad diagonal cuts use the frontal sweep above.
	var reach := 0.0
	var thicken := 0.0
	if rig.swing_weapon_class(hand) == "dagger":
		reach = 0.38
		thicken = 0.06
	if reach > 0.0:
		var previous_length := (previous_tip-previous_base).length()
		var current_length := (current_tip-current_base).length()
		if previous_length > 0.0001:
			previous_tip += (previous_tip-previous_base)/previous_length*reach
		if current_length > 0.0001:
			current_tip += (current_tip-current_base)/current_length*reach
		radius += thicken
	# Translation is continuous (cast_motion), not discrete overlap sampling.
	# Subdivide rotation only. A small conservative capsule expansion encloses
	# both endpoint orientations, including stationary and very fast samples.
	var blade_change := (current_tip - current_base) - (previous_tip - previous_base)
	var steps := clampi(ceili(blade_change.length() / (radius * 0.25)), 1, MAX_SWEEP_STEPS)
	var space := actor.get_world_3d().direct_space_state
	for step in steps:
		var start_fraction := float(step) / steps
		var end_fraction := float(step + 1) / steps
		var base_from := previous_base.lerp(current_base, start_fraction)
		var tip_from := previous_tip.lerp(current_tip, start_fraction)
		var base_to := previous_base.lerp(current_base, end_fraction)
		var tip_to := previous_tip.lerp(current_tip, end_fraction)
		_sweep_capsule(space,hand,state,base_from,tip_from,base_to,tip_to,radius)
		if not _can_damage_melee(hand,state):
			return

## World-only sweep through chamber and recovery. A loose capsule rejects empty
## space cheaply; only a tight swept segment may stop the staff at scenery.
func _staff_obstructed(a: Vector3, b: Vector3, c: Vector3, d: Vector3, radius: float) -> bool:
	if not is_instance_valid(actor) or not actor.is_inside_tree():
		return false
	var space := actor.get_world_3d().direct_space_state
	_melee_query.collision_mask = 1
	_melee_query.exclude = _swing_state("right").exclude
	if not _staff_segment_obstructed(space, a, b, c, d, radius):
		return false
	var travel := maxf(a.distance_to(c), b.distance_to(d))
	var steps := clampi(ceili(travel / (radius * 0.25)), 1, MAX_SWEEP_STEPS)
	if steps == 1:
		return true
	for step in steps:
		var before := float(step) / steps
		var after := float(step + 1) / steps
		if _staff_segment_obstructed(space, a.lerp(c, before), b.lerp(d, before),
				a.lerp(c, after), b.lerp(d, after), radius):
			return true
	return false


func _staff_segment_obstructed(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3,
		c: Vector3, d: Vector3, radius: float) -> bool:
	var start := (a+c)*0.5
	var end := (b+d)*0.5
	var axis := (end-start).normalized()
	if axis.is_zero_approx():
		return false
	var tangent := axis.cross(Vector3.RIGHT if absf(axis.x) < 0.9 else Vector3.FORWARD).normalized()
	_melee_shape.radius = radius+0.5*maxf(a.distance_to(c),b.distance_to(d))
	_melee_shape.height = start.distance_to(end)+2.0*_melee_shape.radius
	_melee_query.transform = Transform3D(Basis(tangent,axis,tangent.cross(axis)),(start+end)*0.5)
	_melee_query.motion = Vector3.ZERO
	return not space.intersect_shape(_melee_query, 1).is_empty()

## Unit-radius slice shared by every hand. The physics hull and the rewind test
## use the same footprint. Five-degree chords stay within 3 mm at 3 m reach.
class CleaveSlice:
	var hull := ConvexPolygonShape3D.new()
	var rim := PackedVector2Array()

	func _init(degrees: int) -> void:
		var facets := ceili(degrees / 5.0)
		rim.resize(facets + 2) # Apex, then the outer arc in order.
		for i in facets + 1:
			var angle := deg_to_rad(degrees * (float(i) / facets - 0.5))
			rim[i + 1] = Vector2(sin(angle), -cos(angle))
		var points := PackedVector3Array()
		points.resize(rim.size() * 2)
		for i in rim.size():
			points[2*i] = Vector3(rim[i].x, CLEAVE_BOTTOM, rim[i].y)
			points[2*i+1] = Vector3(rim[i].x, CLEAVE_TOP, rim[i].y)
		hull.margin = 0.0
		hull.points = points

	func overlaps_disc(at: Vector2, radius_squared: float) -> bool:
		if Geometry2D.is_point_in_polygon(at, rim):
			return true
		var previous := rim[-1]
		for corner in rim:
			if at.distance_squared_to(Geometry2D.get_closest_point_to_segment(at, previous, corner)) <= radius_squared:
				return true
			previous = corner
		return false

## Stable horizontal forward vector for melee sweeps and cones.
## When the shoulder camera's aim_point hits a hugging foe or the ground right
## beside/behind the player's torso, fall back to camera/character facing so
## point-blank swings never twist sideways or backwards.
func _melee_forward(origin: Vector3) -> Vector3:
	var face: Vector3 = -rig.global_basis.z if is_instance_valid(rig) else Vector3.FORWARD
	face.y = 0.0
	var has_face: bool = face.length_squared() >= 0.0001
	if has_face:
		face = face.normalized()
	var to_aim: Vector3 = aim_point - origin
	to_aim.y = 0.0
	var dist_sq := to_aim.length_squared()
	if camera_forward.length_squared() > 0.5:
		if dist_sq < 1.25 * 1.25:
			if dist_sq < 0.0001 or to_aim.normalized().dot(camera_forward) < 0.75:
				return camera_forward
		elif to_aim.normalized().dot(camera_forward) < 0.0:
			return camera_forward
		return to_aim.normalized()
	if dist_sq < 0.85 * 0.85:
		if has_face and (dist_sq < 0.0001 or to_aim.normalized().dot(face) < 0.35):
			return face
		return to_aim.normalized() if dist_sq >= 0.0001 else Vector3.FORWARD
	return to_aim.normalized()


## Scenery-only melee sight check: vertical walls/pillars block, while gentle
## floor slopes under low or point-blank targets do not swallow a hit.
func _melee_line_clear(space: PhysicsDirectSpaceState3D, contact: Vector3, excluded: Array) -> bool:
	var chest: Vector3 = actor.global_position + Vector3(0, 1.0 - 0.45 * float(rig._crouch_amount), 0)
	var rids: Array[RID] = []
	for item in excluded:
		if item is RID:
			rids.append(item)
	_melee_sight_query.from = chest
	_melee_sight_query.to = contact
	_melee_sight_query.exclude = rids
	var ray_hit: Dictionary = space.intersect_ray(_melee_sight_query)
	if ray_hit.is_empty():
		return true
	if float((ray_hit.get("normal", Vector3.ZERO) as Vector3).y) > 0.65:
		var raised := Vector3(contact.x, maxf(contact.y, actor.global_position.y + 0.55), contact.z)
		if raised.y > contact.y + 0.02:
			_melee_sight_query.to = raised
			return space.intersect_ray(_melee_sight_query).is_empty()
	return false


## Point-blank and frontal lane guarantee for overhead chops and thrusts:
## runs after precision blade contact (preserving headshots) so enemies right on
## top of the player or inside weapon reach never slip under or around the arc.
func _sweep_frontal_assist(hand: String, state: Dictionary) -> void:
	if not _can_damage_melee(hand, state):
		return
	var forward: Vector3 = state.get("forward", Vector3.ZERO) as Vector3
	if forward.length_squared() < 0.5:
		forward = _melee_forward(actor.global_position)
	var right := forward.cross(Vector3.UP)
	var reach := maxf(0.8, float(state.reach))
	var is_stab := str(state.get("variant", "")) == "stab"
	var half_width := 0.42 if is_stab else 0.58
	var space := actor.get_world_3d().direct_space_state
	_blast_shape.radius = reach * 0.55 + half_width
	_blast_query.transform = Transform3D(Basis.IDENTITY, actor.global_position + forward * (reach * 0.45) + Vector3.UP * 0.85)
	_blast_query.collision_mask = target_mask
	_blast_query.exclude = state.exclude
	var hits := space.intersect_shape(_blast_query, MAX_CLEAVE_CONTACTS)
	if hits.is_empty():
		return
	var origin := actor.global_position
	var candidates: Array[Dictionary] = []
	for hit in hits:
		var body: CollisionObject3D = hit.collider
		if body == actor or not _strikeable(body) or state.victims.has(body.get_instance_id()):
			continue
		var owner_id := body.shape_find_owner(hit.shape)
		var centre := body.to_global(body.shape_owner_get_transform(owner_id).origin)
		var dy := centre.y - origin.y
		if dy < CLEAVE_BOTTOM - 0.55 or dy > CLEAVE_TOP + 0.55:
			continue
		var flat := centre - origin
		flat.y = 0.0
		var along := flat.dot(forward)
		var across := absf(flat.dot(right))
		# Include enemies hugging the chest (-0.12m) out to full weapon reach.
		if along < -0.12 or along > reach + 0.35:
			continue
		var lane_half := half_width + (0.22 if along < 0.75 else 0.12)
		if across > lane_half:
			continue
		hit.centre = centre
		hit.dist_sq = flat.length_squared()
		candidates.append(hit)
	if candidates.size() > 1:
		candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.dist_sq) < float(b.dist_sq))
	for hit in candidates:
		if not _can_damage_melee(hand, state):
			return
		var unit = hit.collider
		if state.victims.has(unit.get_instance_id()):
			continue
		var contact: Vector3 = hit.centre
		if unit.has_method("get_aim_position"):
			contact.y = unit.get_aim_position().y
		contact.y = clampf(contact.y, origin.y + CLEAVE_BOTTOM + 0.05, origin.y + CLEAVE_TOP - 0.05)
		if not _melee_line_clear(space, contact, state.exclude):
			continue
		state.exclude.append(hit.rid)
		_resolve_melee_contact(hand, state, unit, contact, false)


func _sweep_cleave(hand: String, state: Dictionary, previous_tip: Vector3, current_tip: Vector3) -> void:
	# Sweep a body-height sector in the same direction and active interval as
	# the visible diagonal. It reaches point-blank and short foes without
	# demanding that a thin animated blade cross their exact height.
	var forward := _melee_forward(rig.global_position)
	var right := forward.cross(Vector3.UP)
	var cut: float = rig.melee_cut_curve(hand)
	var angle_from: float
	var angle_to: float
	var padding := CLEAVE_ANGLE_PADDING
	if state.follows_edge and rig._roll_progress < 0.0:
		# The two shoulders put the visible point at different bearings even at
		# the same clip time. Sweep between rendered samples, not an ideal arc.
		var before := previous_tip - actor.global_position
		var after := current_tip - actor.global_position
		angle_to = atan2(after.dot(right), after.dot(forward))
		angle_from = angle_to + angle_difference(angle_to, atan2(before.dot(right), before.dot(forward)))
		padding = 0.0
	else:
		angle_from = state.side * lerpf(state.half_angle,-state.half_angle,state.cut)
		angle_to = state.side * lerpf(state.half_angle,-state.half_angle,cut)
	state.cut = cut
	var low := maxi(-90, floori(rad_to_deg(minf(angle_from,angle_to)-padding)))
	var high := mini(90, ceili(rad_to_deg(maxf(angle_from,angle_to)+padding)))
	if high <= low:
		return
	var width := high - low
	if not _cleave_slices.has(width):
		_cleave_slices[width] = CleaveSlice.new(width)
	var slice := _cleave_slices[width]
	var middle := forward.rotated(Vector3.UP, -deg_to_rad((low + high) * 0.5))
	var reach := float(state.reach)
	_cleave_query.shape = slice.hull
	_cleave_query.transform = Transform3D(Basis(middle.cross(Vector3.UP)*reach, Vector3.UP, -middle*reach), actor.global_position)
	_cleave_query.collision_mask = target_mask
	var swing_lag := int(state.get("lag_ticks", lag_ticks))
	var frame: Dictionary = lag_rewind.frame_for(lag_tick - swing_lag) if swing_lag > 0 and is_instance_valid(lag_rewind) else {}
	# A recorded body gets one pose: the one the guest saw. Unrecorded bodies
	# and practice fixtures still participate in the live physics query, keeping
	# `state.exclude` intact so the attacker and already-hit fixtures stay excluded.
	if frame.is_empty():
		_cleave_query.exclude = state.exclude
	else:
		var merged_exclude: Array[RID] = []
		merged_exclude.assign(state.exclude)
		merged_exclude.append_array(frame.rids)
		_cleave_query.exclude = merged_exclude
	var space := actor.get_world_3d().direct_space_state
	var hits := space.intersect_shape(_cleave_query,MAX_CLEAVE_CONTACTS)
	var seen_rids: Dictionary = {}
	for hit in hits:
		var body: CollisionObject3D = hit.collider
		var owner_id := body.shape_find_owner(hit.shape)
		hit.centre = body.to_global(body.shape_owner_get_transform(owner_id).origin)
		seen_rids[hit.rid] = true
	# Point-blank chest/shoulder overlap once the swing crosses into the frontal sector:
	# ensures foes crowding directly on top of the player are never missed by the
	# 0-width wedge apex while never hitting foes behind the player's back.
	if cut >= 0.30:
		_blast_shape.radius = 0.58
		_blast_query.transform = Transform3D(Basis.IDENTITY, actor.global_position + forward * 0.38 + Vector3.UP * 0.85)
		_blast_query.collision_mask = target_mask
		_blast_query.exclude = _cleave_query.exclude
		for pb_hit in space.intersect_shape(_blast_query, 16):
			if seen_rids.has(pb_hit.rid):
				continue
			var pb_body: CollisionObject3D = pb_hit.collider
			var pb_owner := pb_body.shape_find_owner(pb_hit.shape)
			var pb_centre := pb_body.to_global(pb_body.shape_owner_get_transform(pb_owner).origin)
			var pb_flat := pb_centre - actor.global_position
			pb_flat.y = 0.0
			if pb_flat.dot(forward) < -0.12:
				continue
			pb_hit.centre = pb_centre
			seen_rids[pb_hit.rid] = true
			hits.append(pb_hit)
	if not frame.is_empty():
		_append_rewound_cleave_hits(hits, state, frame, slice)
	_sort_cleave_hits(hits,forward,right,float(state.side))
	for hit in hits:
		if not _can_damage_melee(hand,state):
			return
		var unit = hit.collider
		if unit == actor or not _strikeable(unit) or state.victims.has(unit.get_instance_id()):
			continue
		var contact: Vector3 = hit.centre
		if unit.has_method("get_aim_position"):
			contact.y = unit.get_aim_position().y + float(hit.get("height_shift", 0.0))
		contact.y = clampf(contact.y,actor.global_position.y+CLEAVE_BOTTOM+0.05,
			actor.global_position.y+CLEAVE_TOP-0.05)
		# Scenery occludes each target, not the entire crowd: hitting a wall on
		# one flank cannot swallow the clear part of the same cut.
		if not _melee_line_clear(space, contact, state.exclude):
			continue
		state.exclude.append(hit.rid)
		_resolve_melee_contact(hand,state,unit,contact,false)

## Rewind contributes the recorded capsules to the same sector, not a second
## endpoint-only cut after the present world has already spent the victim cap.
func _append_rewound_cleave_hits(hits: Array[Dictionary], state: Dictionary,
		frame: Dictionary, slice: CleaveSlice) -> void:
	var to_slice := _cleave_query.transform.affine_inverse()
	var reach := float(state.reach)
	var nodes: Array = frame.nodes
	var bottom := actor.global_position.y+CLEAVE_BOTTOM
	var top := actor.global_position.y+CLEAVE_TOP
	for row in nodes.size():
		var unit = nodes[row]
		if not is_instance_valid(unit) or not unit is CollisionObject3D or not _strikeable(unit):
			continue
		if (unit.collision_layer & target_mask) == 0 or state.exclude.has(unit.get_rid()) \
				or state.victims.has(unit.get_instance_id()):
			continue
		var position: Vector3 = frame.pos[row]
		if not position.is_finite():
			continue
		var centre: Vector3 = position+frame.offset[row]
		var axis := float(frame.axis[row])
		var radius := float(frame.radius[row])
		var local := to_slice * centre
		var planar := Vector2(local.x, local.z)
		if planar.length_squared() > (1.0 + radius / reach) ** 2:
			continue
		var vertical_gap := maxf(0.0,maxf(bottom-centre.y-axis,centre.y-axis-top))
		if vertical_gap > radius or (frame.flat[row] and vertical_gap > 0.0):
			continue
		var disc_squared := (radius*radius - vertical_gap*vertical_gap) / (reach*reach)
		if slice.overlaps_disc(planar, disc_squared):
			hits.append({"collider":unit, "rid":frame.rids[row], "centre":centre,
				"height_shift":position.y-unit.global_position.y})

## Put a cleave's sector contacts in the order the cut crosses them: from the
## loaded side along the sweep, a `CLEAVE_ORDER_STEP` at a time, nearest first
## inside one step. A capped swing is spent on the first bodies of this order,
## so which bodies a crowd loses depends neither on the frame rate nor on the
## physics server's own hit order.
func _sort_cleave_hits(hits: Array[Dictionary], forward: Vector3, right: Vector3,
		side: float) -> void:
	if hits.size() < 2:
		return
	var origin := actor.global_position
	for hit in hits:
		var offset: Vector3 = hit.centre - origin
		offset.y = 0.0
		var along := -side*atan2(offset.dot(right),offset.dot(forward))
		hit.order = Vector2(snappedf(along,CLEAVE_ORDER_STEP),offset.length_squared())
	hits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.order < b.order)

func _sweep_capsule(space: PhysicsDirectSpaceState3D, hand: String, state: Dictionary,
		base_from: Vector3, tip_from: Vector3, base_to: Vector3, tip_to: Vector3,
		radius: float) -> void:
	var blade_from := tip_from - base_from
	var blade_to := tip_to - base_to
	var blade := (blade_from + blade_to) * 0.5
	var center := (base_from + tip_from) * 0.5
	var motion := (base_to + tip_to) * 0.5 - center
	var padding := (blade_to - blade_from).length() * 0.25
	_melee_shape.radius = radius + padding
	_melee_shape.height = blade.length() + 2.0 * _melee_shape.radius
	var axis := blade.normalized() if blade.length_squared() > 0.000001 else Vector3.UP
	var tangent := axis.cross(Vector3.RIGHT if absf(axis.x) < 0.9 else Vector3.FORWARD).normalized()
	var pose := Transform3D(Basis(tangent, axis, tangent.cross(axis)), center)
	_melee_query.transform = pose
	_melee_query.motion = Vector3.ZERO
	var world_fraction := 1.0
	var world_blocked_wall := false
	_melee_query.collision_mask = 1
	_melee_query.exclude = state.exclude
	# cast_motion ignores initial overlaps; test those explicitly first.
	# Only solid walls/cover block a blade — grazing the walkable floor beneath
	# your feet during a downward or low swing must never cancel damage.
	var rest_world: Dictionary = space.get_rest_info(_melee_query)
	if not rest_world.is_empty() and float((rest_world.get("normal", Vector3.ZERO) as Vector3).y) <= 0.65:
		state.blocked = true
		return
	_melee_query.motion = motion
	if not motion.is_zero_approx():
		var world_cast := space.cast_motion(_melee_query)
		if world_cast[0] < 1.0:
			_melee_query.transform.origin = center + motion * world_cast[1]
			_melee_query.motion = Vector3.ZERO
			var cast_world: Dictionary = space.get_rest_info(_melee_query)
			if cast_world.is_empty() or float((cast_world.get("normal", Vector3.ZERO) as Vector3).y) <= 0.65:
				world_fraction = world_cast[0]
				world_blocked_wall = true
			_melee_query.transform = pose
	_melee_query.collision_mask = target_mask
	for contact in MAX_SWEEP_CONTACTS:
		if not _can_damage_melee(hand,state):
			return
		_melee_query.exclude = state.exclude
		_melee_query.transform = pose
		_melee_query.motion = Vector3.ZERO
		var hit := space.get_rest_info(_melee_query)
		if hit.is_empty():
			if motion.is_zero_approx():
				break
			_melee_query.motion = motion
			var target_cast := space.cast_motion(_melee_query)
			if target_cast[1] >= world_fraction or target_cast[1] >= 1.0:
				break
			_melee_query.transform.origin = center + motion * target_cast[1]
			_melee_query.motion = Vector3.ZERO
			hit = space.get_rest_info(_melee_query)
			if hit.is_empty():
				break
		# Exclude every visited collider so dead/non-damageable bodies cannot
		# monopolize the bounded query loop. Victims persist for the whole swing.
		state.exclude.append(hit.rid)
		var unit = instance_from_id(hit.collider_id)
		if not _strikeable(unit) or state.victims.has(unit.get_instance_id()):
			continue
		# A contact the shooter's own frame could not have produced is not a hit:
		# the body was never under their blade.
		var swing_lag := int(state.get("lag_ticks", lag_ticks))
		if swing_lag > 0 and is_instance_valid(lag_rewind) \
				and lag_rewind.refuses(unit.get_instance_id(), lag_tick - swing_lag,
					base_to, tip_to, radius):
			continue
		# The contact is on the actual blade query, never an actor-centered hit
		# fallback. This ray also prevents a windup starting through thin cover.
		_melee_sight_query.from = actor.global_position + Vector3(0, 1.1, 0)
		_melee_sight_query.to = hit.point
		_melee_sight_query.exclude = state.exclude
		if not space.intersect_ray(_melee_sight_query).is_empty():
			continue
		# A diagonal still pays one ordinary blow, just as it did in the
		# assisted sector. Precision strokes keep the shared headshot rule.
		var headshot: bool = not rig.is_diagonal_swing(hand) and (Hitbox.blade_headshot(unit,base_from,tip_from,radius) \
			or Hitbox.blade_headshot(unit,base_to,tip_to,radius))
		_resolve_melee_contact(hand,state,unit,hit.point,headshot)
	if world_blocked_wall and world_fraction < 1.0:
		# An authored animation may continue beyond a wall; it must not resume
		# damage on the far side in the next sample of this same swing.
		state.blocked = true

## Adds precision-blade victims from the world the client was drawing, sweeping
## the full `prev -> curr` blade motion rather than endpoint-only.
func _lag_melee_strike(hand: String, state: Dictionary, prev_base: Vector3, prev_tip: Vector3,
		base: Vector3, tip: Vector3, radius: float) -> void:
	var swing_lag := int(state.get("lag_ticks", lag_ticks))
	if swing_lag <= 0 or not is_instance_valid(lag_rewind) or not _can_damage_melee(hand,state):
		return
	var frame: Dictionary = lag_rewind.frame_for(lag_tick - swing_lag)
	if frame.is_empty():
		return
	var space := actor.get_world_3d().direct_space_state
	var nodes: Array = frame.nodes
	for row in nodes.size():
		var candidate = nodes[row]
		if not _can_damage_melee(hand,state):
			return
		if not is_instance_valid(candidate) or not candidate is CollisionObject3D \
				or not candidate.has_method("take_damage"):
			continue
		if candidate.get("alive") != true:
			continue
		if (lag_rewind.row_layer(frame, row, candidate) & target_mask) == 0:
			continue
		if state.victims.has(candidate.get_instance_id()) or state.exclude.has(candidate.get_rid()):
			continue
		var historical: Vector3 = frame.pos[row]
		if not historical.is_finite():
			continue
		if not lag_rewind.swept_segment_hits_row(frame, row, prev_base, prev_tip, base, tip, radius):
			continue
		var centre: Vector3 = historical + frame.offset[row]
		var half := float(frame.axis[row])
		var contact: Vector3 = centre
		if base != tip:
			if half > 0.0001:
				var axis_vec := Vector3.UP * half
				contact = Geometry3D.get_closest_points_between_segments(base, tip,
					centre - axis_vec, centre + axis_vec)[0]
			else:
				contact = Geometry3D.get_closest_point_to_segment(centre, base, tip)
		_melee_sight_query.from = actor.global_position + Vector3(0, 1.1, 0)
		_melee_sight_query.to = contact
		_melee_sight_query.exclude = state.exclude
		if not space.intersect_ray(_melee_sight_query).is_empty():
			continue
		state.exclude.append(candidate.get_rid())
		var shift: Vector3 = candidate.global_position - historical
		var head_at: Vector3 = lag_rewind.historical_head_point(frame, row)
		var headshot := false
		if not rig.is_diagonal_swing(hand):
			if head_at.is_finite():
				var head_dist := Geometry3D.get_closest_point_to_segment(head_at, base, tip).distance_to(head_at) if base != tip else head_at.distance_to(contact)
				headshot = head_dist <= radius + 0.24
			else:
				headshot = Hitbox.blade_headshot(candidate, base + shift, tip + shift, radius) \
					or Hitbox.is_headshot(candidate, contact + shift)
		_resolve_melee_contact(hand,state,candidate,contact,headshot)


func _impact_force(state: Dictionary, at: Vector3, unit: Node3D) -> Vector3:
	if bool(state.get("magnetic_weld", false)):
		var toward: Vector3 = actor.global_position - unit.global_position
		toward.y = 0.0
		if toward.length_squared() > 0.001:
			return toward.normalized() * 1.5
		return Vector3.ZERO
	var style := str(state.get("variant", "overhead"))
	if style == "ability":
		var origin: Vector3 = state.get("force_origin", actor.global_position)
		return ImpactRules.radial_force(origin, unit.global_position)
	var forward: Vector3 = aim_point - actor.global_position
	forward.y = 0.0
	if forward.length_squared() < 0.0001:
		forward = -rig.global_basis.z
		forward.y = 0.0
	forward = forward.normalized()
	var right := forward.cross(Vector3.UP)
	return ImpactRules.melee_force(actor.global_position, forward, right, at, style,
		float(state.get("side", 1.0))) * float(state.get("knockback", 1.0))


## Scenery accepts a physical contact, not the creature interface (no homing,
## backstab target, clash, blood, lifesteal or kill). Rewound actors stay actors.
func _strikeable(unit: Object) -> bool:
	if not is_instance_valid(unit):
		return false
	if unit.has_method("take_damage") or unit.has_method("receive_relic_hit"):
		return unit.get("alive") == true
	return unit.has_method("receive_training_hit")


func _resolve_melee_contact(hand: String, state: Dictionary, unit: Node3D,
		at: Vector3, headshot: bool) -> int:
	var target_combat = unit.get("combat")
	if is_instance_valid(target_combat) and _can_clash_with(unit,target_combat):
		_resolve_clash(unit,target_combat,at)
		return DEFENSE_NONE
	state.victims[unit.get_instance_id()] = true
	var element: String = state.get("element", Elements.PHYSICAL)
	var damage: float = state.damage * Elements.multiplier(unit, element, actor)
	var strike: SkillEffects.Strike = state.get("strike")
	var event := int(state.get("event", Traits.Hit.MELEE if state.get("melee_foley", true) else Traits.Hit.AREA))
	var contact_bonus := 0.0
	var fire_share := 0.0
	if damage > 0.0 and is_instance_valid(actor) and actor.has_method("melee_contact_bonus"):
		contact_bonus = actor.melee_contact_bonus(hand, event)
		if contact_bonus > 0.0:
			# Pay the mixed blow through defense once. Keep the unexposed fire
			# for nearby targets, which each have their own vulnerabilities.
			var fire := contact_bonus * Elements.multiplier(unit, Elements.FIRE, actor)
			damage += fire
			fire_share = fire / damage
	if strike != null:
		var factor := strike.factor(unit)
		damage *= factor
		contact_bonus *= factor
	# Danger Close and Eagle Eye: the two rows that read the range to the body a
	# blow is landing on, asked here because this is where the range is known.
	if is_instance_valid(actor) and actor.has_method("roguelite_proximity"):
		var proximity := maxf(0.0, float(actor.roguelite_proximity(at)))
		damage *= proximity
		contact_bonus *= proximity
	if unit.has_method("receive_training_hit"):
		unit.call("receive_training_hit", _impact_force(state, at, unit), damage)
		if strike != null: strike.landed(unit, damage, at)
		CombatReceipts.record_target_ping(source_id, at)
		if damage > 0.0 and actor.has_method("note_attack_landed"):
			actor.note_attack_landed(unit, hand, damage, bool(state.get("crit", false)), event, at, contact_bonus)
		return DEFENSE_NONE
	if unit.has_method("receive_cover_hit"):
		var cv_variant := str(state.get("variant", ""))
		var is_heavy := bool(state.get("two_handed", false)) or bool(state.get("heavy_cleave", false)) \
			or cv_variant in ["overhead", "ability", "heavy_swing", "ground_breaker", "fault_stamp", "executioner"] \
			or event == Traits.Hit.AREA
		unit.call("receive_cover_hit", damage, source_id, is_heavy, _impact_force(state, at, unit))
		if strike != null: strike.landed(unit, damage, at)
		CombatReceipts.record_target_ping(source_id, at, unit.get("alive") == false)
		return DEFENSE_NONE
	if unit.has_method("receive_relic_hit"):
		unit.call("receive_relic_hit", damage, source_id)
		if strike != null: strike.landed(unit, damage, at)
		CombatReceipts.record_target_ping(source_id, at, unit.get("alive") == false)
		return DEFENSE_NONE
	var outcome := DEFENSE_NONE
	# Name the striker before the blow lands so a mob can turn on the ranger
	# that hit it, even a backstab it never saw coming.
	if is_instance_valid(actor) and unit.has_method("note_attacker"):
		unit.note_attacker(actor)
	var variant := str(state.get("variant", ""))
	# The piece behind a swung blow is named too: a blunt head rocks a body that
	# the same reach in an edge would only cut (`Combat.stagger_chance_for`). A
	# skill is its own blow with its own stagger, so it names nothing.
	if is_instance_valid(rig) and variant != "ability" and unit.has_method("note_strike"):
		unit.note_strike(rig.swing_weapon_class(hand), at)
	if unit.has_method("note_impact"):
		unit.note_impact(_impact_force(state, at, unit))
	# A two-handed sword is the one blade that takes a body apart: an overhead
	# slices it in half, a side chop opens it across. Name it on the victim
	# before the blow lands, so a killing cut can spend it.
	if is_instance_valid(actor) and bool(state.get("two_handed", false)) \
			and not bool(state.get("magnetic_weld", false)) \
			and not bool(state.get("preserve_corpse", false)) \
			and variant in ["overhead", "diagonal_left", "diagonal_right"] \
			and unit.has_method("note_cleave"):
		unit.note_cleave(at - actor.global_position,
			"vertical" if variant == "overhead" else "horizontal")
	var before: Variant = unit.get("health")
	if unit.has_method("receive_melee"):
		outcome = int(unit.receive_melee(damage,source_id,actor.global_position,headshot))
	else:
		unit.take_damage(damage,source_id,headshot)
	if variant != "ability" and before != null and is_instance_valid(rig) and is_instance_valid(unit) \
			and float(unit.get("health")) < float(before):
		BladeTrail.landed(rig, hand)
	if outcome == DEFENSE_PARRY:
		_block_feedback(unit,at,true,hand)
	elif outcome == DEFENSE_BLOCK:
		_block_feedback(unit,at,false,hand)
	elif outcome == DEFENSE_WEAK_BLOCK:
		_block_feedback(unit,at,false,hand,false)
	else:
		if not is_instance_valid(unit):
			return outcome
		var paid := damage if before == null else float(before) - float(unit.get("health"))
		if paid <= 0.0:
			return outcome
		var killed_by_contact := _unit_is_dead(unit)
		# Unmitigated contact: directional spray at the wound and the blade
		# that opened it. The target's take_damage owns body and floor blood.
		BloodFx.impact(actor,at,at-actor.global_position,damage,headshot)
		BloodFx.stain_weapon(rig,damage,hand)
		# A blade opens a body; a club does not. `Sfx` reads the piece that just
		# spent the blow, so a landed makeshift club thuds instead of cutting and
		# a dagger's cut stays small.
		# Remote blasts and beam ticks share this damage path, not its foley.
		var melee_foley := bool(state.get("melee_foley", true))
		if melee_foley:
			SfxScript.landed(rig, at, hand)
		if strike != null: strike.landed(unit, paid, at)
		if actor.has_method("note_weapon_blood"):
			actor.note_weapon_blood(damage)
		# The one edge the receiver cannot see: the bearer's own blow landed.
		# `AnnointCatalog.Trigger.HIT` procs roll from here, and the wrist is
		# named because a dual pair keeps two clocks.
		if actor.has_method("note_attack_landed"):
			actor.note_attack_landed(unit, hand, paid, bool(state.get("crit", false)), event, at, contact_bonus, element, fire_share)
		if killed_by_contact:
			# The kill throws blood back over the body that landed it.
			BloodFx.spatter_kill(actor,rig,at,damage)
		CombatReceipts.enrich_contact(unit, at, at - actor.global_position,
			SfxScript.landed_event(rig, hand) if melee_foley else "", hand,
			variant != "ability", killed_by_contact, true, source_id)
	return outcome

## One radial beat of an item skill: an arc in front of the body or a full
## ring around it. Reuses the melee contact path so blocks, armor, blood and
## damage numbers behave exactly like an authored swing. Returns victims hit.
## `victims` is shared across every beat of one activation (a travelling lunge
## sweeps the same dictionary each tick), so no body is ever struck twice and the
## whole activation strikes at most `ABILITY_MAX_VICTIMS` bodies. `max_victims`
## lowers that ceiling for one beat: a wave that may only reach three bodies
## passes 3 and keeps the rest of the skill's budget for the waves after it.
func ability_strike(radius: float, arc_degrees: float, damage: float,
		stagger_seconds: float = 0.0, ring: bool = false,
		require_sight: bool = true, victims: Dictionary = {},
		max_victims: int = ABILITY_MAX_VICTIMS, extra_victims: int = 0,
		on_contact: Callable = Callable(), heading: Vector3 = Vector3.ZERO,
		element := Elements.PHYSICAL, strike: SkillEffects.Strike = null) -> int:
	if not is_instance_valid(actor):
		return 0
	var cap := clampi(max_victims + maxi(0, extra_victims), 1,
		ABILITY_MAX_VICTIMS + 6)
	var frame: Dictionary = lag_rewind.frame_for(lag_tick - lag_ticks) if lag_ticks > 0 and is_instance_valid(lag_rewind) else {}
	var struck := _ability_area(actor.global_position+Vector3.UP*0.95,radius,damage,
		stagger_seconds,arc_degrees,ring,require_sight,victims,cap,true,on_contact,heading,element,frame,strike)
	struck += _lag_area_strike(actor.global_position+Vector3.UP*0.95,radius,damage,
		stagger_seconds,arc_degrees,ring,require_sight,victims,cap,true,on_contact,heading,element,frame,strike)
	return struck


## The same strike with the run's cleave budget on top of the authored cap. The
## row says "one more body", so the extra is added after the skill's own ceiling.
func ability_strike_cleave(radius: float, arc_degrees: float, damage: float,
		stagger_seconds: float, ring: bool, require_sight: bool,
		victims: Dictionary, extra_victims: int, on_contact: Callable = Callable(),
		heading: Vector3 = Vector3.ZERO, element := Elements.PHYSICAL, strike: SkillEffects.Strike = null) -> int:
	return ability_strike(radius, arc_degrees, damage, stagger_seconds, ring,
		require_sight, victims, ABILITY_MAX_VICTIMS, extra_victims, on_contact, heading, element, strike)

## Sample the actual travelled segment; lag-compensated and present contacts
## share the activation's victim set and cap with its closing beat.
func sweep_ability_lane(start: Vector3, end: Vector3, heading: Vector3, radius: float,
		arc: float, damage: float, stagger_seconds: float, victims: Dictionary, extra: int, element: String,
		strike: SkillEffects.Strike = null) -> void:
	var count := maxi(1, ceili(start.distance_to(end) / maxf(radius * 0.6, 0.1)))
	var cap := ABILITY_MAX_VICTIMS + mini(6, extra)
	var frame: Dictionary = lag_rewind.frame_for(lag_tick - lag_ticks) if lag_ticks > 0 and is_instance_valid(lag_rewind) else {}
	for i in count:
		if victims.size() >= cap: break
		var centre := start.lerp(end, float(i) / count) + Vector3.UP * 0.95
		_ability_area(centre, radius, damage, stagger_seconds, arc, false, false, victims, cap, true, Callable(), heading, element, frame, strike)
		_lag_area_strike(centre, radius, damage, stagger_seconds, arc, false, false, victims, cap, true, Callable(), heading, element, frame, strike)

## A blast centred away from the caster (a fireball burst). Sight is ignored:
## the explosion owns the space it fills. Recorded bodies are evaluated at the
## guest's single historical pose (never the union of live + rewound volumes).
func ability_blast(centre: Vector3, radius: float, damage: float,
		stagger_seconds: float = 0.0, already_contacted: Dictionary = {}, element := Elements.FIRE,
		strike: SkillEffects.Strike = null) -> int:
	var victims := already_contacted.duplicate()
	var cap := victims.size() + ABILITY_MAX_VICTIMS
	var frame: Dictionary = lag_rewind.frame_for(lag_tick - lag_ticks) if lag_ticks > 0 and is_instance_valid(lag_rewind) else {}
	var struck := _ability_area(centre,radius,damage,stagger_seconds,360.0,true,false,victims,
		cap, false, Callable(), Vector3.ZERO, element, frame, strike)
	struck += _lag_area_strike(centre,radius,damage,stagger_seconds,360.0,true,false,victims,
		cap, false, Callable(), Vector3.ZERO, element, frame, strike)
	return struck


## One tick of a held beam: every body whose aim point lies inside the line
## `origin -> origin + direction * length`, within `radius` of it, takes this
## tick's share of the damage. Recorded bodies evaluate against the single
## historical frame rather than the union of live + rewound capsules.
func ability_beam(origin: Vector3, direction: Vector3, length: float,
		radius: float, damage: float, stagger_seconds: float = 0.0,
		strike: SkillEffects.Strike = null, max_victims: int = 0) -> int:
	if not damage_enabled or not is_instance_valid(actor) \
			or not is_instance_valid(rig) or actor.get("alive") == false:
		return 0
	if length <= 0.01 or radius <= 0.0:
		return 0
	var line := direction.normalized()
	if line.length_squared() < 0.5:
		return 0
	var space := actor.get_world_3d().direct_space_state
	if space == null:
		return 0
	var frame: Dictionary = lag_rewind.frame_for(lag_tick - lag_ticks) if lag_ticks > 0 and is_instance_valid(lag_rewind) else {}
	var excluded: Array[RID] = [actor.get_rid()]
	var query_excluded: Array[RID] = excluded.duplicate()
	if not frame.is_empty():
		query_excluded.append_array(frame.rids)
	var centre := origin + line * (length * 0.5)
	_blast_shape.radius = length * 0.5 + radius + BEAM_BODY_MARGIN
	_blast_query.transform = Transform3D(Basis.IDENTITY, centre)
	_blast_query.collision_mask = target_mask
	_blast_query.exclude = query_excluded
	var hits := space.intersect_shape(_blast_query, MAX_CLEAVE_CONTACTS)
	var victim_cap: int = mini(ABILITY_MAX_VICTIMS, max_victims) if max_victims > 0 else ABILITY_MAX_VICTIMS
	if hits.size() > victim_cap or max_victims > 0:
		# A capped beam always hits the targets nearest the caster before stopping.
		hits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return _distance_from(a, origin) < _distance_from(b, origin))
	var victims: Dictionary = {}
	var state := {
		"active": true, "blocked": false, "weapon": rig.weapon,
		"damage": damage, "diagonal": false, "reach": length,
		"strike": strike,
		"victims": victims, "exclude": excluded, "variant": "ability",
		"force_origin": origin,
		"melee_foley": false,
		"event": Traits.Hit.TICK,
		"element": Elements.FIRE,
	}
	var struck := 0
	for hit in hits:
		if struck >= victim_cap:
			break
		var unit = hit.get("collider")
		if not _strikeable(unit) or unit == actor:
			continue
		if victims.has(unit.get_instance_id()):
			continue
		var contact: Vector3 = unit.get_aim_position() if unit.has_method("get_aim_position") \
			else unit.global_position
		var along := (contact - origin).dot(line)
		if along < -radius or along > length + radius:
			continue
		var closest := origin + line * clampf(along, 0.0, length)
		if contact.distance_to(closest) > radius + BEAM_BODY_MARGIN:
			continue
		# Scenery only: a body on the far side of a wall is not in the beam.
		_melee_sight_query.from = origin
		_melee_sight_query.to = contact
		_melee_sight_query.exclude = excluded
		if not space.intersect_ray(_melee_sight_query).is_empty():
			continue
		state["force_origin"] = closest
		var outcome := _resolve_melee_contact("right",state,unit,contact,false)
		struck += 1
		if outcome == DEFENSE_NONE and stagger_seconds > 0.0:
			var target_combat = unit.get("combat")
			if is_instance_valid(target_combat) and target_combat.has_method("stagger"):
				target_combat.stagger(stagger_seconds)
			elif unit.has_method("stagger"):
				unit.stagger(stagger_seconds)
	# Lag-compensated beam contacts for guests whose view trails moving mobs.
	if not frame.is_empty() and struck < victim_cap:
		var nodes: Array = frame.nodes
		var beam_end := origin + line * length
		var beam_candidates: Array = []
		for row in nodes.size():
			var candidate = nodes[row]
			if not is_instance_valid(candidate) or not candidate is CollisionObject3D or not _strikeable(candidate) or candidate == actor:
				continue
			if (lag_rewind.row_layer(frame, row, candidate) & target_mask) == 0 or victims.has(candidate.get_instance_id()):
				continue
			var t: float = lag_rewind.segment_hit_t(frame, row, origin, beam_end, radius)
			if t < 0.0:
				continue
			beam_candidates.append([t, row, candidate])
		if beam_candidates.size() > 1:
			beam_candidates.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
		for item in beam_candidates:
			if struck >= victim_cap:
				break
			var row := int(item[1])
			var candidate = item[2]
			var hist_centre: Vector3 = frame.pos[row] + frame.offset[row]
			if not hist_centre.is_finite():
				continue
			_melee_sight_query.from = origin
			_melee_sight_query.to = hist_centre
			_melee_sight_query.exclude = excluded
			if not space.intersect_ray(_melee_sight_query).is_empty():
				continue
			var along := clampf((hist_centre - origin).dot(line), 0.0, length)
			state["force_origin"] = origin + line * along
			var outcome := _resolve_melee_contact("right", state, candidate, hist_centre, false)
			struck += 1
			if outcome == DEFENSE_NONE and stagger_seconds > 0.0:
				var target_combat = candidate.get("combat")
				if is_instance_valid(target_combat) and target_combat.has_method("stagger"):
					target_combat.stagger(stagger_seconds)
				elif candidate.has_method("stagger"):
					candidate.stagger(stagger_seconds)
	return struck


## The same radial beat against the bodies as their owner last saw them.
func _lag_area_strike(centre: Vector3, radius: float, damage: float,
		stagger_seconds: float, arc_degrees: float, ring: bool,
		require_sight: bool, victims: Dictionary = {},
		max_victims: int = ABILITY_MAX_VICTIMS, melee_foley: bool = true,
		on_contact: Callable = Callable(), heading: Vector3 = Vector3.ZERO,
		element := Elements.PHYSICAL, preselected_frame: Variant = null, strike: SkillEffects.Strike = null) -> int:
	if lag_ticks <= 0 or not is_instance_valid(lag_rewind) or not damage_enabled:
		return 0
	if not is_instance_valid(actor) or actor.get("alive") == false or radius <= 0.0:
		return 0
	var frame: Dictionary = preselected_frame if preselected_frame is Dictionary else lag_rewind.frame_for(lag_tick - lag_ticks)
	if frame.is_empty():
		return 0
	var space := actor.get_world_3d().direct_space_state
	var forward: Vector3 = _melee_forward(centre) if heading.is_zero_approx() else Vector3(heading.x, 0.0, heading.z).normalized()
	if forward.length_squared() < 0.0001:
		forward = _melee_forward(centre)
	var right := forward.cross(Vector3.UP)
	var half := deg_to_rad(clampf(arc_degrees,0.0,360.0))*0.5
	var struck := 0
	var nodes: Array = frame.nodes
	var matched: Array = []
	for row in nodes.size():
		var candidate = nodes[row]
		if not is_instance_valid(candidate) or not candidate is CollisionObject3D or not candidate.has_method("take_damage"):
			continue
		if candidate == actor or candidate.get("alive") != true:
			continue
		# Strictly enforce target_mask so co-op AoEs (mask=2) can NEVER damage teammates (layer=4).
		if (lag_rewind.row_layer(frame, row, candidate) & target_mask) == 0:
			continue
		if victims.has(candidate.get_instance_id()) or candidate.get_rid() == actor.get_rid():
			continue
		var historical: Vector3 = frame.pos[row]
		if not historical.is_finite():
			continue
		if not lag_rewind.sphere_hits_row(frame,row,centre,radius):
			continue
		if not ring and arc_degrees < 359.5:
			var offset: Vector3 = historical - centre
			offset.y = 0.0
			var planar_dist := offset.length()
			var body_angle := asin(clampf(0.42 / maxf(planar_dist, 0.42), 0.0, 1.0)) if planar_dist < 0.85 and offset.dot(forward) >= -0.15 else 0.0
			if absf(atan2(offset.dot(right),offset.dot(forward))) > half + body_angle:
				continue
		matched.append([historical.distance_squared_to(centre), row, candidate])
	if matched.size() > max_victims - victims.size():
		matched.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	for item in matched:
		if victims.size() >= max_victims:
			break
		var row := int(item[1])
		var candidate = item[2]
		var historical: Vector3 = frame.pos[row]
		var contact: Vector3 = historical+Vector3.UP*0.95
		if require_sight:
			_melee_sight_query.from = actor.global_position+Vector3(0,1.1-0.45*rig._crouch_amount,0)
			_melee_sight_query.to = contact
			_melee_sight_query.exclude = [actor.get_rid()]
			if not space.intersect_ray(_melee_sight_query).is_empty():
				continue
		victims[candidate.get_instance_id()] = true
		var state := {
			"active": true, "blocked": false, "weapon": rig.weapon,
			"damage": damage, "diagonal": false, "reach": radius, "strike": strike,
			"victims": victims, "exclude": [actor.get_rid()],
			"variant": "ability", "force_origin": centre,
			"melee_foley": melee_foley,
			"element": element,
		}
		_resolve_melee_contact("right",state,candidate,contact,false)
		if on_contact.is_valid(): on_contact.call(contact, contact.direction_to(centre))
		struck += 1
		if stagger_seconds > 0.0:
			var target_combat = candidate.get("combat")
			if is_instance_valid(target_combat) and target_combat.has_method("stagger"):
				target_combat.stagger(stagger_seconds)
			elif candidate.has_method("stagger"):
				candidate.stagger(stagger_seconds)
	return struck


func _ability_area(centre: Vector3, radius: float, damage: float,
		stagger_seconds: float, arc_degrees: float, ring: bool,
		require_sight: bool, victims: Dictionary = {},
		max_victims: int = ABILITY_MAX_VICTIMS, melee_foley: bool = true,
		on_contact: Callable = Callable(), heading: Vector3 = Vector3.ZERO,
		element := Elements.PHYSICAL, lag_frame: Variant = null, strike: SkillEffects.Strike = null) -> int:
	if not damage_enabled or not is_instance_valid(actor) or not is_instance_valid(rig):
		return 0
	if actor.get("alive") == false or radius <= 0.0:
		return 0
	var area_exclude: Array[RID] = [actor.get_rid()]
	var state := {
		"active": true, "blocked": false, "weapon": rig.weapon,
		"damage": damage, "diagonal": false, "reach": radius, "strike": strike,
		"victims": victims, "exclude": area_exclude,
		"variant": "ability", "force_origin": centre,
		"melee_foley": melee_foley, "element": element,
	}
	var forward: Vector3 = _melee_forward(centre) if heading.is_zero_approx() else Vector3(heading.x, 0.0, heading.z).normalized()
	if forward.length_squared() < 0.0001:
		forward = _melee_forward(centre)
	var right := forward.cross(Vector3.UP)
	var half := deg_to_rad(clampf(arc_degrees,0.0,360.0))*0.5
	_blast_shape.radius = radius
	_blast_query.transform = Transform3D(Basis.IDENTITY,centre)
	_blast_query.collision_mask = target_mask
	# Recorded bodies evaluate ONLY at their single historical pose in `_lag_area_strike`
	# so guests never get double live+rewound envelopes or lose `max_victims` slots.
	if lag_frame is Dictionary and not (lag_frame as Dictionary).is_empty():
		var query_exclude: Array[RID] = []
		query_exclude.assign(state.exclude)
		query_exclude.append_array((lag_frame as Dictionary).rids)
		_blast_query.exclude = query_exclude
	else:
		_blast_query.exclude = state.exclude
	var space := actor.get_world_3d().direct_space_state
	var hits := space.intersect_shape(_blast_query,MAX_CLEAVE_CONTACTS)
	# More bodies than this beat may still strike: the nearest go first.
	if hits.size() > max_victims - victims.size():
		hits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return _distance_from(a, centre) < _distance_from(b, centre))
	var hit_count := 0
	for hit in hits:
		if victims.size() >= max_victims:
			break
		var unit = hit.collider
		if not _strikeable(unit) or state.victims.has(unit.get_instance_id()):
			continue
		var offset: Vector3 = unit.global_position - centre
		offset.y = 0.0
		if not ring and float(arc_degrees) < 359.5:
			var planar_dist := offset.length()
			var body_angle := asin(clampf(0.42 / maxf(planar_dist, 0.42), 0.0, 1.0)) if planar_dist < 0.85 and offset.dot(forward) >= -0.15 else 0.0
			var angle := atan2(offset.dot(right),offset.dot(forward))
			if absf(angle) > half + body_angle:
				continue
		var contact: Vector3 = unit.get_aim_position() if unit.has_method("get_aim_position") \
			else unit.global_position
		if require_sight and not _melee_line_clear(space, contact, state.exclude):
			continue
		state.exclude.append(hit.rid)
		var outcome := _resolve_melee_contact("right",state,unit,contact,false)
		if on_contact.is_valid(): on_contact.call(contact, contact.direction_to(centre))
		hit_count += 1
		if outcome == DEFENSE_NONE and stagger_seconds > 0.0:
			var target_combat = unit.get("combat")
			if is_instance_valid(target_combat) and target_combat.has_method("stagger"):
				target_combat.stagger(stagger_seconds)
			elif unit.has_method("stagger"):
				unit.stagger(stagger_seconds)
	return hit_count

## How far a shape-query contact's body stands from `point`; INF for a contact
## whose body is gone.
func _distance_from(hit: Dictionary, point: Vector3) -> float:
	var unit = hit.get("collider")
	if not is_instance_valid(unit) or not unit is Node3D:
		return INF
	return (unit as Node3D).global_position.distance_to(point)

func _unit_is_dead(unit: Node) -> bool:
	var flag = unit.get("alive")
	if flag != null:
		return not bool(flag)
	return unit.has_method("is_dead") and bool(unit.is_dead())

func _can_clash_with(unit: Node, target_combat) -> bool:
	if target_combat == self or not is_instance_valid(target_combat) \
			or not is_instance_valid(actor) or not is_instance_valid(rig):
		return false
	var other_rig = target_combat.rig
	if not is_instance_valid(other_rig) or other_rig.weapon != "sword" \
			or not other_rig.in_strike_window():
		return false
	# A staff uses the sword input mode, not the blade-on-blade bounce. Test
	# both ends: which physics sample noticed the contact first is immaterial.
	if rig.swing_weapon_class("right") == "staff" or other_rig.swing_weapon_class("right") == "staff":
		return false
	if rig.weapon != "sword" or not rig.in_strike_window():
		return false
	var delta: Vector3 = unit.global_position - actor.global_position
	delta.y = 0.0
	if delta.length_squared() < 0.000001:
		return false
	var direction := delta.normalized()
	var forward: Vector3 = -rig.global_basis.z
	forward.y = 0.0
	var other_forward: Vector3 = -other_rig.global_basis.z
	other_forward.y = 0.0
	return forward.length_squared() > 0.000001 and other_forward.length_squared() > 0.000001 \
		and forward.normalized().dot(direction) >= CLASH_FACING_DOT \
		and other_forward.normalized().dot(-direction) >= CLASH_FACING_DOT

func _resolve_clash(unit: Node, target_combat, at: Vector3) -> void:
	var delta: Vector3 = unit.global_position - actor.global_position
	delta.y = 0.0
	var direction: Vector3 = -rig.global_basis.z
	if delta.length_squared() > 0.000001:
		direction = delta.normalized()
	if actor.has_method("clash_bounce"):
		actor.clash_bounce(-direction)
	if unit.has_method("clash_bounce"):
		unit.clash_bounce(direction)
	abort_melee_to_neutral()
	target_combat.abort_melee_to_neutral()
	# Only the detecting bot waits; the other may swing first next frame.
	# Symmetric delays would make two bots re-clash forever in lockstep.
	clash_cooldown = CLASH_BOT_DELAY
	target_combat.clash_cooldown = 0.0
	SfxScript.defense(at, true)
	CombatReceipts.record_defense(at, CombatReceipts.DefenseKind.CLASH, "parry", -1, source_id)
	clash.emit(at)

func abort_melee_to_neutral() -> void:
	for hand in ["left","right"]:
		var state := _swing_state(hand)
		state.active = false
		state.blocked = false
		state.victims.clear()
		state.exclude.clear()
	left_melee_progress = 1.0
	right_melee_progress = 1.0
	attack_progress = 1.0
	melee_progress = 1.0
	if is_instance_valid(rig) and rig.is_melee():
		rig.end_melee()

func abort_swing(hand: String) -> void:
	var state := _swing_state(hand)
	state.active = false
	state.blocked = false
	state.victims.clear()
	state.exclude.clear()
	_set_melee_progress(hand,1.0)
	if is_instance_valid(rig):
		rig.abort_melee(hand)
	_sync_display_progress()
	attack_progress = melee_progress

func _block_feedback(unit: Node, at: Vector3, parried: bool,
		hand: String, reset_attacker: bool = true) -> void:
	var defender_slot := int(unit.get("slot")) if unit.get("slot") != null else -1
	defense_resolved.emit(defender_slot,at,parried)
	# Steel met steel - or wood, or a knife: the guard that took the blow says
	# what it was made of, so the impact is heard as the shield the defender is
	# actually holding rather than as one generic clash.
	SfxScript.defense(at, parried, unit)
	var def_kind := CombatReceipts.DefenseKind.PARRY if parried else (
		CombatReceipts.DefenseKind.BLOCK if reset_attacker else CombatReceipts.DefenseKind.WEAK_BLOCK)
	CombatReceipts.record_defense(at, def_kind, SfxScript.defense_event(parried, unit),
		defender_slot, source_id)
	if not parried and reset_attacker:
		# A held block knocks aside the swing that contacted it. A dual wielder's
		# other hand keeps its own clock and can continue into the opening.
		abort_swing(hand)
	elif parried and is_instance_valid(actor) and actor.has_method("stagger"):
		actor.stagger(PARRY_STAGGER)

static func spawn_impact(parent: Node3D, at: Vector3, kind: String) -> void:
	if not is_instance_valid(parent):
		return
	var color := Color("ffd37a")
	if kind == "parry":
		color = Color("bff4ff")
	elif kind == "block":
		color = Color("9fc9ff")
	var mat := Geo.material(color,0.3,0.25)
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 3.5
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var root := Node3D.new()
	root.name = "DefenseImpact"
	parent.add_child(root)
	root.global_position = at
	var directions := [
		Vector3.RIGHT,Vector3.LEFT,Vector3.UP,Vector3.DOWN,Vector3.FORWARD,Vector3.BACK,
		(Vector3.RIGHT+Vector3.UP).normalized(),(Vector3.LEFT+Vector3.UP).normalized(),
		(Vector3.FORWARD+Vector3.RIGHT).normalized(),(Vector3.BACK+Vector3.LEFT).normalized()]
	for direction in directions:
		var beam := Geo.beam(root,Vector3.ZERO,direction*0.42,0.016,mat,4)
		beam.scale = Vector3.ONE*0.2
		var tween := beam.create_tween()
		tween.set_parallel(true)
		tween.tween_property(beam,"scale",Vector3.ONE*1.25,0.15)
		tween.tween_property(beam,"transparency",1.0,0.18)
	var core := Geo.sphere(root,0.10,Vector3.ZERO,mat)
	core.scale = Vector3.ONE*0.3
	var core_tween := core.create_tween()
	core_tween.set_parallel(true)
	core_tween.tween_property(core,"scale",Vector3.ONE*2.4,0.12)
	core_tween.tween_property(core,"transparency",1.0,0.16)
	var life := root.create_tween()
	life.tween_interval(0.22)
	life.tween_callback(root.queue_free)

func set_motion(actual_velocity: Vector3, running: bool, on_ground: bool) -> void:
	grounded = on_ground
	if Vector2(actual_velocity.x, actual_velocity.z).length_squared() <= 0.01:
		movement_mode = "STANDING"
	else:
		movement_mode = "RUNNING" if running else "WALKING"

func get_attack_interval(hand: String = "") -> float:
	if rig.weapon in ["sword","dagger","dual"] and rig.phase not in ["RELEASE", "RECOVER", "T_RELEASE", "T_RECOVER"]:
		return rig.melee_seconds(hand)
	if rig.weapon == "bow":
		return (rig.release_seconds() + rig.recover_seconds()) / maxf(rig.bow_cycle_rate(), 0.01)
	return Archer.RELEASE_SECONDS + Archer.RECOVER_SECONDS

func advance(delta: float) -> void:
	if throw_cooldown > 0.0:
		throw_cooldown = maxf(0.0, throw_cooldown - delta)
	if skill_f_cooldown > 0.0:
		skill_f_cooldown = maxf(0.0, skill_f_cooldown - delta)
	if stagger_time > 0.0:
		stagger_time = maxf(0.0,stagger_time-delta)
	if clash_cooldown > 0.0:
		clash_cooldown = maxf(0.0,clash_cooldown-delta)
	if blocking:
		if not rig.can_guard() or rig._roll_progress >= 0.0 \
				or (is_instance_valid(actor) and actor.get("alive") == false):
			stop_block()
		else:
			block_time += delta
			if rig.weapon == "dual" and block_time >= DUAL_BLOCK_SECONDS - 0.000001:
				stop_block()
	# Melee recovery is per hand and never gates a bow draw.
	if left_melee_progress < 1.0 or (is_instance_valid(rig) and rig.has_melee("left")):
		_set_melee_progress("left",_recovered("left",delta))
	if right_melee_progress < 1.0 or (is_instance_valid(rig) and rig.has_melee("right")):
		_set_melee_progress("right",_recovered("right",delta))
	_sync_display_progress()
	# Bow readiness follows the actual release/re-nock animation, not a second timer.
	if rig.weapon == "bow" or rig.phase in ["RELEASE", "RECOVER", "T_RELEASE", "T_RECOVER"]:
		attack_progress = rig.get_recovery_progress()
	else:
		attack_progress = melee_progress
	update_aim()

func update_aim() -> void:
	var fetching: bool = rig.phase == "RECOVER" and rig.weapon == "bow" and not rig.is_crossbow()
	if rig.phase in ["RELEASE","RECOVER","T_RELEASE","T_RECOVER"] and not fetching and not rig.repeater_shouldered():
		return
	# The camera point itself is never changed: movement, the reticle and every
	# combat query still read it. A committed shortsword can present a lower cut.
	# A draw or a throw is read off the hand right after this, so it turns now;
	# a swing is re-solved by the rig's own clock later this same frame (with its
	# sweeps), so solving its turn here would be thrown away.
	rig.aim_at(_presentation_aim(), not rig.view_paced and (not rig.is_melee() or not rig.is_physics_processing()))

## Whether `point` is a place the body standing at `at` could be aiming at.
##
## The bound is measured **from the body**, never from the world origin. An
## absolute one (`point.length_squared() > 1000000.0`, i.e. more than 1 km from
## (0,0,0)) was shared by every mode's aim gate, and the campaign is 1,374 m of
## lane with the town past its end: past that mark every swing, draw, throw and
## guard was refused before it started - from any distance, on every body the
## soul entered, while the bots beside it swung freely. A frame that is not a
## place at all (a NaN, or a coordinate off the edge of the world) is still
## refused, which is the only thing this check was ever for.
static func aim_point_valid(at: Vector3, point: Vector3) -> bool:
	if not point.is_finite():
		return false
	return point.distance_squared_to(at) <= AIM_REACH * AIM_REACH

## All flat points join the base before draw strength and gear scaling.
static func damage_for(bow_index: int, charge: float, scale: float = 1.0,
		flat: float = 0.0) -> float:
	var power := 1.0 if Archer.crossbow_profile(bow_index) else clampf(charge, 0.0, 1.0)
	var base := float(BASE_DAMAGE[clampi(bow_index, 0, BASE_DAMAGE.size() - 1)]) + flat
	return base * power * maxf(scale, 0.0)

static func bow_damage(archer, charge: float, shot_bonus: float = 0.0) -> float:
	return damage_for(archer.bow_index, charge, archer.ranged_scale(), archer.flat_bonus("flat_ranged") + shot_bonus)

## Double a normal main-hand hit. Never inherit a previous overhead or volley.
static func throw_damage(archer) -> float:
	return THROW_DAMAGE * (bow_damage(archer, 1.0) if archer.weapon == "bow" else archer.melee_damage("right"))


func _predict_ready() -> bool:
	var ab = actor.get("ability") if is_instance_valid(actor) else null
	return not damage_enabled and is_instance_valid(actor) and bool(actor.get("predicting")) \
		and actor.get("alive") == true and actor.get("downed") == false \
		and (ab == null or not ab.locks_actions())


## Client-side cosmetic prediction for staff casts (zero damage authority):
## begins the staff cast pose on Frame 0 so holding/clicking RMB feels immediate.
func predict_staff() -> bool:
	if not _predict_ready() or not rig.staff_active or not rig.hands_ready_for_action() \
			or stagger_time > 0.0 or rig.is_consuming():
		return false
	var primary_cast := AbilityRules.staff_cast(rig)
	if primary_cast.is_empty():
		return false
	var definition := AbilityRules.by_id(primary_cast)
	if definition.is_empty() or not AbilityRules.is_spell(definition):
		return false
	if not Stamina.can_pay(actor, float(definition.stamina_cost), true):
		return false
	Stamina.spend(actor, float(definition.stamina_cost), true)
	stop_block()
	staff_melee = false
	update_aim()
	var run = actor.bonus_run() if (is_instance_valid(actor) and actor.has_method("bonus_run")) else actor.get("roguelite")
	var cast_rate: float = rig.spell_attack_rate() * (run.spell_cast_scale() if is_instance_valid(run) else 1.0)
	var facing: Vector3 = aim_point - rig.global_position
	facing.y = 0.0
	if facing.length_squared() < 0.0001:
		facing = -rig.global_basis.z
		facing.y = 0.0
	if facing.length_squared() < 0.0001:
		facing = Vector3.FORWARD
	rig.ability_rate = maxf(cast_rate, 0.01)
	rig.show_spell_pose(definition, facing.normalized(), 0.0)
	return true


## Client-side cosmetic prediction for melee swings (zero damage authority).
func predict_melee(hand: String = "right", variant: String = "overhead") -> bool:
	if not _predict_ready() or stagger_time > 0.0:
		return false
	var key := "left" if hand == "left" else "right"
	if key == "left":
		if rig.weapon != "dual": return false
	elif rig.weapon not in ["sword", "dagger", "dual"]:
		return false
	if not rig.accepts_melee_variant(key, variant):
		return false
	if melee_progress_for(key) < 1.0 - 0.000001 or not rig.can_begin_melee(key):
		return false
	var other_active: bool = rig.is_melee()
	if other_active and rig.weapon != "dual":
		return false
	var cost := _melee_stamina(rig, key)
	if not Stamina.can_pay(actor, cost):
		return false
	Stamina.spend(actor, cost)
	if other_active:
		stop_block()
	else:
		stop_for_action()
	update_aim()
	staff_melee = bool(rig.staff_active)
	if not rig.begin_melee(key, variant):
		return false
	_set_melee_progress(key, 0.0)
	attack_progress = 0.0
	_sync_display_progress()
	SfxScript.swing(rig, _sound_point(), key, variant)
	return true


## Client-side cosmetic prediction for bow/crossbow draw (zero damage authority).
func predict_draw(arrows: int = 1, basic_only: bool = false) -> bool:
	if not _predict_ready() or not can_draw():
		return false
	if not Stamina.can_pay(actor, BOW_STAMINA * arrows):
		return false
	stop_block()
	rig.begin_draw()
	_basic_bow_draw = basic_only
	if arrows > 1:
		rig.stack_nock(arrows - 1)
	if rig.is_crossbow():
		predict_release_draw()
	else:
		update_aim()
	return true


## Client-side cosmetic prediction for bow/crossbow release (spawns local visual
## arrow via `shot` signal; host resolves actual damage and reconciles via shot_seq).
func predict_release_draw() -> bool:
	if not _predict_ready() or rig.phase not in ["DRAWING", "HOLDING"]:
		return false
	if quiver_empty() or stagger_time > 0.0 or not Stamina.spend(actor, BOW_STAMINA * rig.nock_arrows()):
		rig.cancel_draw()
		return false
	update_aim()
	_release_string()
	return true


## Predict the aimed projectile on the same press that goes to the host.
func predict_throw(secondary := false) -> bool:
	if _skill(secondary) != "throw": return _instant_skill(true, secondary)
	return _predict_ready() and _throw_weapon(secondary, true)


func _on_rig_shot(origin: Vector3, direction: Vector3, speed: float, charge: float) -> void:
	attack_progress = 0.0
	if rig.release_index == 0: release_strike = SkillEffects.commit(actor)
	shot.emit(origin, direction, speed, clampf(charge, 0.0, 1.0))
	if rig.release_index + 1 == rig.release_count: release_strike = null

func _on_rig_throw(origin: Vector3, direction: Vector3, speed: float, charge: float,
		weapon_name: String, weapon_index: int) -> void:
	set_skill_cooldown(_throw_secondary, skill_interval(_throw_secondary))
	attack_progress = 0.0
	_emit_throw(origin, direction, speed, clampf(charge, 0.0, 1.0), weapon_name, weapon_index, _throw_secondary)

func _emit_throw(origin: Vector3, direction: Vector3, speed: float, charge: float,
		weapon_name: String, weapon_index: int, secondary: bool) -> void:
	release_strike = SkillEffects.commit(actor)
	thrown.emit(origin, direction, speed, charge, weapon_name, weapon_index, secondary)
	release_strike = null
