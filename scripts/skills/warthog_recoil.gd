extends RefCounted
## The Medieval A-10 Warthog (Bow + Recoil/Fire).
##
## - Jet-Engine Recoil: Every arrow fired blasts the archer backward along the
##   opposite firing vector; multishot & attack speed stack recoil into literal
##   aerial rocket propulsion.
## - Railgun Velocity Scaling: Bow damage scales directly with current 3D
##   movement speed (+12% per m/s, up to 5.5x at Mach 2), infusing fiery
##   afterburner damage and granting railgun projectile speed & pierce at speed.
## - Scroll Payoff — Full-Auto Mag Dump: Cuts gravity to near-zero (8%) for
##   2.0 seconds and unleashes 20 blazing arrows in 0.5 seconds, launching you
##   into orbit or holding you aloft as a hovering strafing gunship!

const ProcFx = preload("res://scripts/roguelite/proc_fx.gd")
const Sfx = preload("res://scripts/audio/sfx.gd")

const BASE_SHOT_RECOIL := 11.5
const EXTRA_ARROW_RECOIL := 4.5
const MAG_DUMP_ARROWS := 20
const MAG_DUMP_DURATION := 0.50
const MAG_DUMP_INTERVAL := MAG_DUMP_DURATION / float(MAG_DUMP_ARROWS)
const MAG_DUMP_ARROW_RECOIL := 2.2
const MAG_DUMP_LOW_G_DURATION := 2.0
const MAG_DUMP_COOLDOWN := 6.0
const LOW_G_FACTOR := 0.08
const SPEED_DMG_PER_MS := 0.12
const MAX_SPEED_DMG_MULT := 5.5
const MAX_HORIZ_SPEED := 42.0
const MAX_VERT_SPEED := 26.0
const RECOIL_AIR_WINDOW := 1.8
const AFTERBURNER_COLOR := Color("ff7b24")


static func current_speed(actor: Node3D) -> float:
	if not is_instance_valid(actor):
		return 0.0
	if actor is CharacterBody3D:
		return (actor as CharacterBody3D).velocity.length()
	var vel: Variant = actor.get("velocity")
	return (vel as Vector3).length() if vel is Vector3 else 0.0


static func speed_damage_multiplier(speed: float) -> float:
	return clampf(1.0 + maxf(0.0, speed) * SPEED_DMG_PER_MS, 1.0, MAX_SPEED_DMG_MULT)


static func railgun_bonus_pierce(speed: float) -> int:
	if speed >= 24.0:
		return 2
	if speed >= 14.0:
		return 1
	return 0


static func railgun_speed_bonus(speed: float) -> float:
	return clampf(maxf(0.0, speed - 6.0) * 0.03, 0.0, 0.85)


static func shot_recoil_vector(direction: Vector3, shot_count: int = 1, per_arrow_override: float = -1.0) -> Vector3:
	var dir := direction.normalized() if direction.length_squared() > 0.0001 else Vector3.FORWARD
	var mag := per_arrow_override if per_arrow_override > 0.0 \
		else (BASE_SHOT_RECOIL + EXTRA_ARROW_RECOIL * float(maxi(0, shot_count - 1)))
	return -dir * mag


static func spawn_afterburner_fx(stage: Node3D, origin: Vector3, direction: Vector3, strong: bool = false) -> void:
	if not is_instance_valid(stage):
		return
	var dir := direction.normalized() if direction.length_squared() > 0.0001 else Vector3.FORWARD
	ProcFx.flare(stage, origin, AFTERBURNER_COLOR, 0.28 if strong else 0.16)
	if strong:
		ProcFx.shockwave_arc(stage, origin, dir, AFTERBURNER_COLOR)
		Sfx.play("cinder_loose", origin)


## Stateful 20-arrow-in-0.5s rotary-cannon mag dump + 2.0s near-zero gravity controller.
class MagDumpController extends RefCounted:
	var active := false
	var remaining_arrows := 0
	var fired_arrows := 0
	var fire_accum := 0.0
	var cooldown_left := 0.0
	var aim_fallback := Vector3.ZERO
	var total_dumps := 0

	func can_trigger() -> bool:
		return not active and cooldown_left <= 0.0001

	func reset() -> void:
		active = false
		remaining_arrows = 0
		fired_arrows = 0
		fire_accum = 0.0
		cooldown_left = 0.0

	func begin(actor: Node3D, run, director, aim_point: Vector3, cdr: float = 0.0) -> bool:
		if not can_trigger() or not is_instance_valid(actor):
			return false
		active = true
		remaining_arrows = MAG_DUMP_ARROWS
		fired_arrows = 0
		fire_accum = 0.0
		aim_fallback = aim_point
		total_dumps += 1
		cooldown_left = maxf(1.5, MAG_DUMP_COOLDOWN * (1.0 - clampf(cdr, -0.5, 0.7)))
		if actor.has_method("activate_warthog_low_gravity"):
			actor.activate_warthog_low_gravity(MAG_DUMP_LOW_G_DURATION)
		Sfx.play("ember_fold", actor.global_position + Vector3.UP)
		# Immediate frame-0 first rotary arrow so scroll feels instant!
		_fire_one(actor, run, director)
		return true

	func step(dt: float, actor: Node3D, run, director) -> int:
		if cooldown_left > 0.0:
			cooldown_left = maxf(0.0, cooldown_left - dt)
		if not active:
			return 0
		if not is_instance_valid(actor) or actor.get("alive") == false or actor.get("downed") == true:
			active = false
			remaining_arrows = 0
			return 0
		var rig = actor.get("rig")
		if not is_instance_valid(rig) or str(rig.weapon) != "bow":
			active = false
			remaining_arrows = 0
			return 0
		fire_accum += dt
		var burst := 0
		while remaining_arrows > 0 and fire_accum >= MAG_DUMP_INTERVAL:
			fire_accum -= MAG_DUMP_INTERVAL
			if _fire_one(actor, run, director):
				burst += 1
		if remaining_arrows <= 0:
			active = false
		return burst

	func _fire_one(actor: Node3D, run, director) -> bool:
		if remaining_arrows <= 0:
			return false
		remaining_arrows -= 1
		fired_arrows += 1
		var live_aim := aim_fallback
		var combat = actor.get("combat")
		if is_instance_valid(combat) and combat.get("aim_point") is Vector3 and (combat.aim_point as Vector3).is_finite():
			live_aim = combat.aim_point as Vector3
		if is_instance_valid(director) and director.has_method("fire_warthog_mag_arrow"):
			return bool(director.fire_warthog_mag_arrow(actor, run, live_aim, fired_arrows))
		return false
