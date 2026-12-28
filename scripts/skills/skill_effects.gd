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
var avatar_left := 0.0
var root_left := 0.0
var grapple := Grapple.new()
var remote_pull := false
var _coated: Dictionary = {}
static var _silver: ShaderMaterial

func activate(actor, id: String) -> void:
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
			fly_left = FLIGHT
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
	if fly_left > FLIGHT - LIFT:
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
		strike.power *= 0.25 * boy_mult
	if effects.avatar_left > 0.0: strike.power *= 3.0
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
	actor.rig.avatar_rate = 0.5 if avatar_left > 0.0 else 1.0
	# End a short hit flash before changing the overlay it will restore.
	HitFeedback.stop(actor)
	if was_active:
		for mesh in _coated:
			if is_instance_valid(mesh) and mesh.material_overlay == _silver:
				mesh.material_overlay = _coated[mesh]
		_coated.clear()
		return
	if _silver == null:
		_silver = ShaderMaterial.new()
		_silver.shader = Silver
	# Overlay only: the imported mesh, its textures, and other instances stay intact.
	for mesh: MeshInstance3D in actor.rig.find_children("*", "MeshInstance3D", true, false):
		if mesh.skin == null and mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF: continue
		_coated[mesh] = mesh.material_overlay
		mesh.material_overlay = _silver
