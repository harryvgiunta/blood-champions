extends RefCounted
## A committed attack carries its opening through delayed swings, volleys and
## projectiles. An attack already in flight cannot consume a later Ambush.
const Backstab = preload("res://scripts/backstab_ability.gd")
const Feedback = preload("res://scripts/skills/skill_feedback.gd")
const HitFeedback = preload("res://scripts/vfx/hit_feedback.gd")
const Silver = preload("res://scripts/skills/avatar.gdshader")
const Grapple = preload("res://scripts/skills/grapple.gd")
const FLIGHT := 3.0
const AVATAR := 8.0
const AVATAR_DAMAGE_MULT := 4.0 # +300% damage during uncontrolled Avatar rampage
const AVATAR_ATTACK_RATE := 1.25 # +25% attack speed frenzy
const AVATAR_MOVE_MULT := 1.35 # +35% move speed
const AVATAR_SCAN_RANGE := 32.0
const LIFT := 0.25

class Strike:
	var power := 1.0
	var rear: Dictionary
	var origin: Vector3
	var _announced := false

	func factor(target: Node3D) -> float:
		return power * (2.0 if rear.has(target.get_instance_id()) else 1.0)

	## Price checks can run more than once, even for a blocked blow. Only the
	## first paid rear contact of the entire attack gets the accent.
	func landed(target: Node3D, paid: float, at := Vector3.INF) -> void:
		if _announced or paid <= 0.0 or not rear.has(target.get_instance_id()): return
		_announced = true
		if not at.is_finite():
			at = target.get_aim_position() if target.has_method("get_aim_position") else target.global_position + Vector3.UP
		var stage := target.get_parent()
		while stage != null and not stage is Node3D: stage = stage.get_parent()
		Feedback.emit(stage, "ambush", "impact", at, at.direction_to(origin), 0.72, 0.28)

var hidden := false
var fly_left := 0.0
var _fly_duration := FLIGHT
var avatar_left := 0.0
var root_left := 0.0
var grapple := Grapple.new()
var remote_pull := false
var _coated: Dictionary = {}
var _avatar_target: Node3D = null
var _avatar_scan_cd := 0.0
var _avatar_swing_idx := 0
var _avatar_query := PhysicsShapeQueryParameters3D.new()
var _avatar_sphere := SphereShape3D.new()
static var _silver: ShaderMaterial

func activate(actor, id: String, rank: int = 1) -> void:
	match id:
		"ambush":
			hidden = true
			actor.rig.hide()
		"fly":
			actor.crouch.crouch_requested = false
			actor.slide.reset()
			actor.roll.reset()
			actor.jump_requested = false
			actor.air.strike_flight = false
			_fly_duration = FLIGHT + 1.0 * float(maxi(0, rank - 1))
			fly_left = _fly_duration
		"avatar":
			_set_avatar(actor, AVATAR)

func reveal(actor) -> void:
	if not hidden: return
	hidden = false
	actor.rig.show()

func clear(actor) -> void:
	reveal(actor)
	grapple.clear()
	remote_pull = false
	root_left = 0.0
	fly_left = 0.0
	_set_avatar(actor, 0.0)

func receive(actor, invisible: bool, flight: float, avatar: float) -> void:
	hidden = invisible
	actor.rig.visible = not hidden
	fly_left = flight
	_set_avatar(actor, avatar)

func advance(actor, dt: float) -> void:
	if root_left > 0.0:
		root_left -= dt
		if root_left < 0.000001: root_left = 0.0
	if fly_left > 0.0:
		fly_left -= dt
		if fly_left < 0.000001:
			fly_left = 0.0
			actor.velocity.y = 0.0
			if actor.get("fly_ascend") != null:
				actor.fly_ascend = false
	if avatar_left > 0.0:
		var left := avatar_left - dt
		_set_avatar(actor, left if left > 0.000001 else 0.0)

## The input is already in world space. Pitch only the forward/back component;
## strafing stays level. The initial lift also works from a standstill.
func flight_velocity(actor, direction: Vector3, speed: float) -> Vector3:
	var ray: Vector3 = actor.combat.launch_direction
	if ray.is_zero_approx():
		ray = actor.get_aim_position().direction_to(actor.combat.aim_point)
	var forward := Vector3(ray.x, 0.0, ray.z).normalized()
	var travel := direction
	if absf(ray.y) > 0.12:
		travel += (ray - forward) * direction.dot(forward)
	if bool(actor.get("fly_ascend")):
		travel.y = maxf(travel.y, 0.90) + 0.20
	if fly_left > _fly_duration - LIFT:
		travel.y = maxf(travel.y, 0.65)
	return travel.limit_length() * speed

## Record facing *before* revealing the caster. Otherwise enemies can turn
## around during the wind-up and erase a correctly positioned opening attack.
static func commit(actor, opening := true) -> Strike:
	if not is_instance_valid(actor): return null
	var effects = actor.get("skill_effects")
	if effects == null or not actor.authoritative or not actor.combat.damage_enabled: return null
	if not actor.is_boy and effects.avatar_left <= 0.0 and not effects.hidden: return null
	var strike := Strike.new()
	if actor.is_boy:
		var boy_mult := 1.0
		var boy_owner = actor.get_parent().get("caster") if is_instance_valid(actor.get_parent()) else null
		if is_instance_valid(boy_owner) and is_instance_valid(boy_owner.get("roguelite")):
			boy_mult = maxf(0.1, 1.0 + float(boy_owner.roguelite.engine.stat("minion_damage_mult")))
		strike.power *= boy_mult
	if effects.avatar_left > 0.0: strike.power *= AVATAR_DAMAGE_MULT
	if effects.hidden and opening:
		strike.origin = actor.get_aim_position()
		var sphere := SphereShape3D.new()
		sphere.radius = 120.0 # The maximum aiming ray.
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = sphere
		query.transform = Transform3D(Basis.IDENTITY, actor.global_position)
		query.collision_mask = actor.combat.target_mask
		for contact in actor.get_world_3d().direct_space_state.intersect_shape(query, 512):
			var target := contact.collider as Node3D
			if target != null and Backstab.is_behind(actor.global_position, target):
				strike.rear[contact.collider_id] = true
		effects.reveal(actor)
	return strike

func _set_avatar(actor, seconds: float) -> void:
	var was_active := avatar_left > 0.0
	avatar_left = seconds
	if was_active == (avatar_left > 0.0): return
	actor.rig.avatar_rate = AVATAR_ATTACK_RATE if avatar_left > 0.0 else 1.0
	# End a short hit flash before changing the overlay it will restore.
	HitFeedback.stop(actor)
	if was_active:
		_avatar_target = null
		_avatar_scan_cd = 0.0
		if not actor.is_boy:
			actor.move_direction = Vector2.ZERO
			actor.run_requested = false
		for mesh in _coated:
			if is_instance_valid(mesh) and mesh.material_overlay == _silver:
				mesh.material_overlay = _coated[mesh]
		_coated.clear()
		return
	if _silver == null:
		_silver = ShaderMaterial.new()
		_silver.shader = Silver
	if not actor.is_boy and actor.get("combat") != null:
		actor.combat.stop_block()
		actor.combat.stagger_time = 0.0
	# Overlay only: the imported mesh, its textures, and other instances stay intact.
	for mesh: MeshInstance3D in actor.rig.find_children("*", "MeshInstance3D", true, false):
		if mesh.skin == null and mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF: continue
		_coated[mesh] = mesh.material_overlay
		mesh.material_overlay = _silver


## Autonomous Silver Avatar Berserker AI: takes complete control of the player's
## character for the 8-second duration, charging relentlessly at the nearest
## hostile and unleashing continuous weapon attacks!
func drive_avatar_berserk(actor, dt: float) -> void:
	if avatar_left <= 0.0 or not is_instance_valid(actor) or actor.is_boy:
		return
	if not actor.alive or actor.downed or actor.floor_pending:
		return
	var combat = actor.combat
	var rig = actor.rig
	if not is_instance_valid(combat) or not is_instance_valid(rig):
		return
	# Unstoppable silver juggernaut: immune to stagger & guard lock.
	combat.stagger_time = 0.0
	combat.stop_block()
	actor.crouch.crouch_requested = false
	actor.jump_requested = false

	_avatar_scan_cd -= dt
	if _avatar_scan_cd <= 0.0 or not _valid_avatar_target(actor, _avatar_target):
		_avatar_scan_cd = 0.14
		_avatar_target = _find_avatar_target(actor)

	var aim: Vector3
	var move_dir := Vector2.ZERO
	var engage := false
	var ranged: bool = rig.staff_active or rig.weapon == "bow"
	var reach := 11.5 if ranged else clampf(float(rig.melee_reach("right")) * 0.85, 1.4, 3.2)

	if _valid_avatar_target(actor, _avatar_target):
		aim = _avatar_target.get_aim_position() if _avatar_target.has_method("get_aim_position") \
			else _avatar_target.global_position + Vector3.UP * 0.9
		var flat := Vector2(aim.x - actor.global_position.x, aim.z - actor.global_position.z)
		var dist := flat.length()
		if dist > reach:
			move_dir = flat / dist
		elif dist > 0.35 and not ranged:
			move_dir = (flat / dist) * 0.45
		engage = dist <= reach + 0.55
	else:
		# No visible target in range: rampage straight ahead looking for foes!
		var fwd: Vector3 = -rig.global_basis.z
		var flat_fwd := Vector2(fwd.x, fwd.z)
		move_dir = flat_fwd.normalized() if flat_fwd.length_squared() > 0.001 else Vector2(0.0, -1.0)
		aim = actor.global_position + Vector3(move_dir.x, 0.0, move_dir.y) * 8.0 + Vector3.UP * 1.1

	actor.move_direction = move_dir
	actor.run_requested = move_dir.length_squared() > 0.16
	actor.input_age = 0.0
	combat.set_aim(aim)

	if not engage or actor.ability.active:
		if rig.phase in ["DRAWING", "HOLDING"]:
			rig.cancel_draw()
		return

	if rig.staff_active:
		var sw: Node3D = actor.roguelite.director.world \
			if (is_instance_valid(actor.roguelite) and is_instance_valid(actor.roguelite.director) and is_instance_valid(actor.roguelite.director.world)) \
			else actor.get_parent() as Node3D
		if not actor.cast_staff_primary(sw, aim) and not rig.has_melee("right"):
			combat.begin_melee("right", "diagonal_right")
	elif rig.weapon == "bow":
		if rig.phase in ["DRAWING", "HOLDING"]:
			if rig.draw_amount >= 0.85:
				combat.release_draw()
		else:
			combat.begin_draw()
	else:
		if not rig.has_melee("right"):
			var variants := ["diagonal_right", "diagonal_left", "overhead"]
			var v: String = variants[_avatar_swing_idx % variants.size()]
			_avatar_swing_idx += 1
			combat.begin_melee("right", v)
		if rig.weapon == "dual" and not rig.has_melee("left"):
			combat.begin_melee("left", "diagonal_left")


func _valid_avatar_target(actor, unit) -> bool:
	if not is_instance_valid(unit) or unit == actor or unit.is_queued_for_deletion() or not unit.is_inside_tree():
		return false
	if unit.get("replica") == true:
		return false
	if unit.has_method("receive_training_hit"):
		return true
	return unit.get("alive") == true and unit.has_method("take_damage")


func _find_avatar_target(actor) -> Node3D:
	var best: Node3D = null
	var best_d2 := AVATAR_SCAN_RANGE * AVATAR_SCAN_RANGE
	var origin: Vector3 = actor.global_position
	var run = actor.roguelite
	if is_instance_valid(run) and is_instance_valid(run.director) and run.director.has_method("live_mobs"):
		for mob in run.director.live_mobs():
			if not _valid_avatar_target(actor, mob):
				continue
			var d2 := origin.distance_squared_to((mob as Node3D).global_position)
			if d2 < best_d2:
				best_d2 = d2
				best = mob as Node3D
		if best != null:
			return best
	if actor.is_inside_tree():
		var space: PhysicsDirectSpaceState3D = actor.get_world_3d().direct_space_state
		if space != null:
			_avatar_sphere.radius = AVATAR_SCAN_RANGE
			_avatar_query.shape = _avatar_sphere
			_avatar_query.collision_mask = 2
			_avatar_query.transform = Transform3D(Basis.IDENTITY, origin + Vector3.UP)
			for entry in space.intersect_shape(_avatar_query, 128):
				var unit = entry.get("collider")
				if not _valid_avatar_target(actor, unit):
					continue
				var d2 := origin.distance_squared_to((unit as Node3D).global_position)
				if d2 < best_d2:
					best_d2 = d2
					best = unit as Node3D
	return best
