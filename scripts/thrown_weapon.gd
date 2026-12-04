extends Node3D
## A thrown sword or dagger. Flight and damage follow the arrow projectile:
## swept ray collision, gravity after launch, head-zone multiplier, and no
## damage from an authority-disabled replica.

signal impacted(enemy_hit: bool, impact_position: Vector3)

const Sword = preload("res://scripts/sword.gd")
const Dagger = preload("res://scripts/dagger.gd")
const BloodFx = preload("res://scripts/blood_fx.gd")
const Hitbox = preload("res://scripts/hitbox.gd")
const ImpactRules = preload("res://scripts/impact_rules.gd")
const SfxScript = preload("res://scripts/audio/sfx.gd")
const Perf = preload("res://scripts/perf_probe.gd")
const GRAVITY := Vector3(0.0, -4.0, 0.0)
const SPIN_SPEED := 11.0
var weapon := "sword"
var weapon_index := 0
var blade_length := 1.0
## The salvage cleaver shares the short sword's numeric profile but not its mesh.
var makeshift_blade := false
## The catalog id of the copy this blade stands for, so a body it sticks in can
## hand the same piece back (`K`) instead of guessing one.
var piece_id := ""
## True once a body has taken this blade into itself: the scene's projectile
## keeping never frees it, and its own flight clock stops.
var lodged := false
var velocity := Vector3.ZERO
var flying := true
var age := 0.0
var damage := 0.0
var source_id := -1
## The body that threw this weapon; mobs read it through `note_attacker`.
var shooter: Node3D
var hit_mask := 1 | 2
var authoritative_damage := true
## The arena's reading of this throw: whether it rolled a crit, how heavy the arc
## is, and the proc coefficient the on-hit chain reads. A campaign throw leaves
## all three at the defaults and flies exactly as it always did.
var crit := false
var proc_coeff := 1.0
## How much this piece takes a body apart: a hatchet and a javelin name a cleave
## on the body before the blow, so the shared gore path does the rest.
var gore_mult := 1.0
var impact_scale := 1.0
var gravity_scale := 1.0
## `(target, position, damage, crit, proc_coeff)` on the authority.
var on_hit: Callable = Callable()
## `(impact_position) -> multiplier`, asked at the body the blade is about to land
## in. Danger Close and Eagle Eye are the only rows that read it.
var damage_filter: Callable = Callable()
## Backward reconciliation for a blade a client threw (see `arrow.gd`).
var lag_comp = null
var lag_ticks := 0
var _visual: Node3D
var _release_rotation := Quaternion.IDENTITY
var _release_scale := Vector3.ONE
var _query := PhysicsRayQueryParameters3D.new()

func _ready() -> void:
	_query.collision_mask = hit_mask
	if weapon == "dagger":
		var dagger := Dagger.new()
		dagger.blade_length = blade_length
		dagger.dagger_kind = weapon_index
		_visual = dagger
	else:
		var sword := Sword.new()
		sword.sword_kind = weapon_index
		if weapon_index==0 and is_instance_valid(shooter):
			var rig: Variant = shooter.get("rig")
			if is_instance_valid(rig) and rig.has_method("throw_visual_basis"):
				makeshift_blade = rig.sword_skin=="makeshift"
		sword.skin = "makeshift" if makeshift_blade else ""
		sword.blade_length = blade_length
		_visual = sword
	add_child(_visual)

func launch(origin: Vector3, direction: Vector3, speed: float, shot_damage: float, excluded: Array[RID]) -> void:
	global_position = origin
	velocity = direction.normalized() * speed
	damage = shot_damage
	_query.exclude = excluded
	_face_velocity(direction)
	if is_instance_valid(shooter):
		var rig: Variant = shooter.get("rig")
		if is_instance_valid(rig) and rig.has_method("throw_visual_basis"):
			var held: Basis = rig.throw_visual_basis()
			var local := global_basis.inverse()*held
			_release_rotation = local.orthonormalized().get_rotation_quaternion()
			_release_scale = local.get_scale()
	_visual.basis = Basis(_release_rotation).scaled_local(_release_scale)
	# A blade let go of: the throw's own whoosh, from the hand that spent it.
	SfxScript.thrown(origin)

## Keep the tangent frame defined even for a vertical release. Transport the
## existing frame along the arc rather than changing the roll at either pole.
func _face_velocity(direction: Vector3) -> void:
	if direction.length_squared() > 0.000001:
		global_basis = Basis(Quaternion(-global_basis.z.normalized(),direction.normalized()))*global_basis

func _pose_flight() -> void:
	# A spear follows the tangent; a hatchet tumbles in the plane of its
	# edge (+X), not sideways about its poll. Both start in the held frame.
	var turn := _release_rotation
	if weapon == "sword" and weapon_index == 6:
		turn = turn.slerp(Quaternion.IDENTITY,smoothstep(0.0,0.12,age))
	else:
		turn *= Quaternion(Vector3.UP,fposmod(SPIN_SPEED*age,TAU))
	_visual.basis = Basis(turn).scaled_local(_release_scale)

func _physics_process(delta: float) -> void:
	Perf.begin("missile")
	_fly(delta)
	Perf.end()

func _fly(delta: float) -> void:
	age += delta
	if not flying:
		if age > 10.0:
			queue_free()
		return
	_pose_flight()
	var gravity := GRAVITY * maxf(gravity_scale, 0.0)
	var next := global_position + velocity * delta + gravity * (0.5 * delta * delta)
	velocity += gravity * delta
	var from := global_position
	_query.from = from
	_query.to = next
	# Sweep the tumbling weapon against terrain, props and enemy bodies.
	var hit := get_world_3d().direct_space_state.intersect_ray(_query)
	if not hit.is_empty() and authoritative_damage and lag_comp != null and lag_ticks > 0:
		if lag_comp.refuses(int(hit.collider_id),lag_comp.latest_tick() - lag_ticks,
				from,next,0.05):
			global_position = next
			_face_velocity(velocity)
			return
	if hit.is_empty() and authoritative_damage and lag_comp != null and lag_ticks > 0:
		if _lag_historical_hit(from,next):
			return
	if not hit.is_empty():
		global_position = hit.position
		flying = false
		var collider: Object = hit.collider
		if collider.has_method("receive_training_hit"):
			if authoritative_damage:
				collider.call("receive_training_hit", velocity, damage)
			reparent(collider.training_anchor(int(hit.shape)), true)
			impacted.emit(false, hit.position)
			return
		if collider.has_method("receive_relic_hit"):
			if authoritative_damage:
				collider.call("receive_relic_hit", _filtered(hit.position), source_id)
			visible = false
			impacted.emit(false, hit.position)
			return
		var hit_enemy := collider.has_method("take_damage")
		if hit_enemy:
			if authoritative_damage:
				var headshot := Hitbox.is_headshot(collider as Node, hit.position)
				if is_instance_valid(shooter) and collider.has_method("note_attacker"):
					collider.note_attacker(shooter)
				if collider.has_method("note_impact"):
					collider.note_impact(ImpactRules.projectile_force(velocity) * impact_scale)
				# A heavy thrown piece is the one ranged blow that can take a body
				# in two: it names the chop before the damage, exactly as a
				# two-handed blade does.
				if gore_mult >= 1.5 and collider.has_method("note_cleave"):
					collider.note_cleave(velocity, "horizontal")
				_apply_body_hit(collider, hit.position, headshot)
				# A body takes the blade with it: the piece stays where it landed
				# and is the thrower's to pull back out (`WarbandBody.lodge_weapon`).
				if not piece_id.is_empty() and collider.has_method("lodge_weapon") \
						and bool(collider.lodge_weapon(self, piece_id)):
					return
			visible = false
		impacted.emit(hit_enemy, global_position)
		return
	global_position = next
	_face_velocity(velocity)
	if age > 8.0 or global_position.y < -30.0:
		queue_free()


func _apply_body_hit(target: Object, at: Vector3, headshot: bool) -> void:
	var amount := _filtered(at)
	var before: Variant = target.get("health")
	target.take_damage(amount, source_id, headshot)
	if not is_instance_valid(target):
		return
	var paid := amount if before == null else float(before) - float(target.get("health"))
	if paid <= 0.0:
		return
	BloodFx.impact(self, at, velocity, paid, headshot)
	if on_hit.is_valid():
		on_hit.call(target, at, paid, crit, proc_coeff)


## The wound's own price, asked at the point the blade is about to land in.
func _filtered(at: Vector3) -> float:
	if not damage_filter.is_valid():
		return damage
	return maxf(0.0, damage * maxf(0.0, float(damage_filter.call(at))))


## A body the thrower's frame put under this swept blade, resolved now.
func _lag_historical_hit(from: Vector3, to: Vector3) -> bool:
	var tick: int = lag_comp.latest_tick() - lag_ticks
	for candidate in lag_comp.candidates(tick):
		if not is_instance_valid(candidate) or not candidate.has_method("take_damage"):
			continue
		if candidate.get("alive") != true or candidate.has_meta("ironwood_player"):
			continue
		if _query.exclude.has(candidate.get_rid()) \
				or not lag_comp.segment_hits(candidate.get_instance_id(),tick,from,to,0.05):
			continue
		var point: Vector3 = lag_comp.position_at(candidate.get_instance_id(),tick)
		if not point.is_finite():
			continue
		global_position = to
		flying = false
		visible = false
		if authoritative_damage:
			var headshot := Hitbox.is_headshot(candidate,point+Vector3.UP*1.1)
			if is_instance_valid(shooter) and candidate.has_method("note_attacker"):
				candidate.note_attacker(shooter)
			if candidate.has_method("note_impact"):
				candidate.note_impact(ImpactRules.projectile_force(velocity))
			_apply_body_hit(candidate, point, headshot)
		impacted.emit(true,point)
		return true
	return false
