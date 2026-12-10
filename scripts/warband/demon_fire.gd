class_name DemonFire
extends RefCounted
## The Hollow watcher's fire rites: a projectile, cone, burning patch or held
## ray. Bow watchers can draw the rites that reach their bow ring.
##
## `devil_mob.gd` owns the clock and the tell - a cast is a third action beside a
## swing and a guard, and the windup is what a player answers. This file owns what
## a cast is: how far it reaches, how long it takes, what it costs the demon to
## have spent it, and what it leaves in the world. The wave spec names the rite.
##
## A raised shield can catch incoming fire. Burning ground has no incoming
## direction; it still reaches the body through armour and the usual damage rules.
##
## A spell resolves at the point and down the line it was loosed on - a target
## that leaves is not chased. The caster owns the damage callbacks; a replica's
## copy runs no casting AI and spawns no damaging effect.
##
## The Hollow's rites have their own paint; the held ray shares the staff's art.

const InfernalRites = preload("res://scripts/vfx/schools/infernal_rites.gd")
const FireRayScript = preload("res://scripts/fire_ray.gd")
const SfxScript = preload("res://scripts/audio/sfx.gd")

## Every blow a demon's fire books is attributed to the demon family, beside the
## camp's watchers (90), the trail's cultists (91) and the wilderness (92): the
## reduction and the record name an attacker family by number.
const DAMAGE_SOURCE := 93
## How far off its own ground a body may stand and still be inside a blast or a
## cone: a step up a stair is still the same fire.
const VERTICAL_SLACK := 2.4

## id -> shape, range, windup, cooldown, damage, radius. `range` is how far the
## demon will begin the cast; `radius` is what the spell covers where it lands.
const SPELLS := {
	# 18 damage in a 1.6 m blast, thrown at 12 m/s. The flight is real, so the
	# blast lands on the ground the target stood on, not on the body.
	"fireball": {"shape": "projectile", "range": 16.0, "windup": 0.7,
		"cooldown": 9.0, "damage": 18.0, "radius": 1.6, "speed": 12.0},
	# 14 damage through everything standing in a 7 m cone 50 degrees wide, after
	# a 1.25 s rear-back the eye can answer.
	"hellfire_breath": {"shape": "cone", "range": 7.0, "windup": 1.25,
		"cooldown": 11.0, "damage": 14.0, "radius": 7.0, "arc_degrees": 50.0},
	# 6 damage a tick every 0.6 s for 3 s in a 2.6 m patch, blooming 1.2 s after
	# the hand comes up: the one the party walks out of.
	"ember_rain": {"shape": "hazard", "range": 13.0, "windup": 1.2,
		"cooldown": 14.0, "damage": 6.0, "radius": 2.6, "tick": 0.6,
		"duration": 3.0},
	# The Hollow caster's held ray: 5 damage every 0.2 s for 1.2 s down a fixed
	# 14 m line - 30 in all to anything still standing in it. The watcher's own
	# version of the Ember Staff's Fire Ray, down to the shared `fire_ray.gd`
	# node that draws it, so a caster met on the road and a player's ray are the
	# same light and the same line.
	"fire_ray": {"shape": "beam", "range": 14.0, "windup": 0.85,
		"cooldown": 11.0, "damage": 5.0, "radius": 0.55, "tick": 0.2,
		"duration": 1.2},
}
## How far off a ray's axis a body's aim point may sit and still be inside it:
## the flesh around the line, the same guarantee `Combat.BEAM_BODY_MARGIN` gives
## the player's ray.
const LINE_BODY_SLACK := 0.5
## The fire rites an enemy caster may draw: the Hollow's own three and the
## Ember Staff's Fire Ray. One pool, so the watcher caster and the casting
## archer cannot offer different spells from the same wood; the archer's own
## picker drops a rite that cannot reach its bow ring (`watcher_archer.HOLD_NEAR`).
const RITE_POOL := ["fire_ray", "fireball", "hellfire_breath", "ember_rain"]


# --- the projectile ---------------------------------------------------------

## A fireball in the air. It travels at the spell's speed to the point it was
## aimed at and then hands that point to `on_land` - the body's own blast. Nothing
## steers it, so a body that has stepped out of the blast is missed and one that
## has not is hit; and a demon freed mid-flight hands nothing anywhere.
class Projectile extends Node3D:
	const Perf = preload("res://scripts/perf_probe.gd")

	var spell: Dictionary = {}
	## `func(at: Vector3, row: Dictionary)`: the body's blast at the landing point.
	var on_land := Callable()
	## The line it is flying down.
	var velocity := Vector3.ZERO
	var aim := Vector3.ZERO
	## The longest a fireball may stay in the air, whatever the world does to it.
	var life := 6.0
	var world_query: PhysicsRayQueryParameters3D

	func _ready() -> void:
		InfernalRites.missile(self, velocity)

	func _physics_process(delta: float) -> void:
		Perf.begin("missile")
		_flight(delta)
		Perf.end()

	func _flight(delta: float) -> void:
		life -= delta
		var next := global_position.move_toward(aim, velocity.length() * delta)
		if world_query != null and not next.is_equal_approx(global_position):
			world_query.from = global_position
			world_query.to = next
			var hit := get_world_3d().direct_space_state.intersect_ray(world_query)
			if not hit.is_empty():
				aim = Vector3(hit.position) + Vector3(hit.normal) * 0.02
				_land(hit.normal)
				return
		global_position = next
		if global_position.distance_squared_to(aim) <= 0.0001 or life <= 0.0:
			_land()

	func _land(normal := Vector3.UP) -> void:
		set_physics_process(false)
		global_position = aim
		if on_land.is_valid():
			# This shot's private row keeps the flight even if its caster moves.
			spell["normal"] = normal
			spell["incoming"] = velocity
			on_land.call(global_position, spell)
		queue_free()


# --- the burning ground -----------------------------------------------------

## A patch of burning ground. It ticks every `tick` seconds for `duration`, each
## tick handing its own footprint to `on_tick` - the body's own burn - then goes
## out on its own: the party can walk out of it and the demon that made it can die
## beside it, and the patch still puts itself away.
class Patch extends Node3D:
	## How long the last tick's fire takes to leave the ground, so it goes out
	## instead of blinking: no damage is dealt once the clock has run out.
	const FADE := 0.35

	var spell: Dictionary = {}
	## `func(at: Vector3, row: Dictionary)`: one tick of the body's fire.
	var on_tick := Callable()
	var _left := 3.0
	var _tick_left := 0.6
	var _paint: Array[ShaderMaterial] = []

	func _ready() -> void:
		_left = maxf(0.1, float(spell.get("duration", 3.0)))
		_tick_left = maxf(0.05, float(spell.get("tick", 0.6)))

	## Install the fire and pay its first tick only after placement at the locked target.
	func start() -> void:
		_paint = InfernalRites.patch(self, float(spell.get("radius", 2.0)))
		_burn()

	func _physics_process(delta: float) -> void:
		_left -= delta
		if _left <= 0.0:
			_expire()
			return
		_tick_left -= delta
		if _tick_left <= 0.0:
			_tick_left += maxf(0.05, float(spell.get("tick", 0.6)))
			_burn()

	func _burn() -> void:
		if on_tick.is_valid():
			on_tick.call(global_position, spell)

	## Out: the last tick has burned, so the fire stops hurting and fades off the
	## ground. `set_physics_process(false)` is the whole of "no more damage".
	func _expire() -> void:
		set_physics_process(false)
		var tween := create_tween()
		tween.set_parallel(true)
		for ink in _paint:
			tween.tween_property(ink, "shader_parameter/dissolve_progress", 1.0, FADE).from(0.0).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		tween.set_parallel(false)
		tween.tween_callback(queue_free)


# --- the table --------------------------------------------------------------

## One spell's row, copied: a caller that reads or scales it cannot write the
## table. An unknown id answers `{}`, which every caller here treats as no cast.
static func spell(spell_id: String) -> Dictionary:
	return (SPELLS.get(spell_id, {}) as Dictionary).duplicate(true)


## Whether a demon at `distance` may begin this spell.
static func in_range(row: Dictionary, distance: float) -> bool:
	return not row.is_empty() and distance <= float(row.get("range", 0.0))


## Whether `point` stands inside the cone a body at `origin` opens down `forward`.
static func in_cone(origin: Vector3, forward: Vector3, point: Vector3,
		row: Dictionary) -> bool:
	if absf(point.y - origin.y) > VERTICAL_SLACK:
		return false
	var offset := Vector3(point.x - origin.x, 0.0, point.z - origin.z)
	var distance := offset.length()
	if distance > float(row.get("radius", 0.0)):
		return false
	var flat := Vector3(forward.x, 0.0, forward.z)
	# A body standing in the demon's own footprint is inside its fire.
	if distance < 0.35 or flat.length_squared() < 0.000001:
		return true
	var half := deg_to_rad(float(row.get("arc_degrees", 50.0))) * 0.5
	return absf(flat.normalized().angle_to(offset / distance)) <= half


## Whether `point` stands inside a blast or a patch of `radius` at `at`.
static func inside(point: Vector3, at: Vector3, radius: float) -> bool:
	if absf(point.y - at.y) > VERTICAL_SLACK:
		return false
	return Vector2(point.x - at.x, point.z - at.z).length() <= radius


## Everyone a demon's fire can burn: the bodies its own melee picks from. The
## caster answers for the list, so a patch reads the live party rather than a copy
## taken when the spell was thrown.
static func bodies(caster: Node3D) -> Array:
	if is_instance_valid(caster) and caster.has_method("fire_targets"):
		return caster.fire_targets()
	return []


## Only the explicitly staged sparring field adds cover to these old area
## spells. A ground patch tests from its burning patch, not its caster's feet.
static func _behind_cover(caster: Node3D, origin: Vector3, victim: Node3D) -> bool:
	if not is_instance_valid(caster) or not caster.has_meta(&"admin_practice"):
		return false
	var point := victim.global_position + Vector3.UP * 0.75
	if victim.has_method("get_aim_position"):
		point = victim.get_aim_position()
	return cover_clips(caster, origin, point)


static func cover_clips(caster: Node3D, origin: Vector3, point: Vector3) -> bool:
	if origin.distance_squared_to(point) < 0.0001:
		return false
	var query := PhysicsRayQueryParameters3D.create(origin, point, 1)
	query.hit_from_inside = true
	return not caster.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## A zero incoming vector is burning ground, not a guardable attack.
static func wound(victim, amount: float, caster: Node3D, incoming := Vector3.ZERO) -> bool:
	if not is_instance_valid(victim) or amount <= 0.0:
		return false
	if victim.get("alive") == false:
		return false
	# A body on the ground is out of the fight: the same rule the melee path
	# applies before it books a blow (`world_scene._on_enemy_attack`), so fire
	# cannot finish a body that is already down and cannot walk out.
	if victim.get("downed") == true:
		return false
	if not victim.has_method("take_damage"):
		return false
	# A watcher's fire is booked to the camp's own family (90), not to the
	# demons: the number is what the reduction and the kill record read. A body
	# that names no source is the goatman's 93.
	var source := DAMAGE_SOURCE
	if is_instance_valid(caster) and caster.has_method("fire_damage_source"):
		source = int(caster.fire_damage_source())
	if not incoming.is_zero_approx() and victim.has_method("block_ranged") \
			and victim.block_ranged(incoming, source, caster, victim.get_aim_position()):
		return false
	if is_instance_valid(caster) and victim.has_method("note_attacker"):
		victim.note_attacker(caster)
	if victim.has_method("receive_ranged"):
		victim.receive_ranged(amount, source, false, incoming)
	else:
		victim.take_damage(amount, source)
	return true


# --- the telegraph ----------------------------------------------------------

## The chest mark and the fixed footprint share one owner. Interrupting the
## real cast erases both; neither mark can tick or resolve anything.
static func telegraph(parent: Node3D, at: Vector3, row: Dictionary,
		feet: Vector3 = Vector3.INF, forward: Vector3 = Vector3.FORWARD,
		target: Vector3 = Vector3.INF) -> Node3D:
	if not is_instance_valid(parent):
		return null
	var root := Node3D.new()
	root.name = "DemonCastTell"
	parent.add_child(root)
	root.global_position = at
	var seconds := maxf(0.1, float(row.get("windup", 0.5)))
	InfernalRites.tell(root, row, seconds, feet, forward, target)
	return root


# --- the spell shapes -------------------------------------------------------

## A fireball from `from` to the point the target stood on when the cast began.
## `on_land` is the body's blast; the projectile frees itself once it has handed
## the point over, whether the demon that threw it still lives or not.
static func launch(parent: Node3D, from: Vector3, aim: Vector3, row: Dictionary,
		on_land: Callable, stop_at_cover := false) -> Node3D:
	if not is_instance_valid(parent) or row.is_empty():
		return null
	var shot := Projectile.new()
	shot.spell = row
	shot.on_land = on_land
	if stop_at_cover:
		shot.world_query = PhysicsRayQueryParameters3D.new()
		shot.world_query.collision_mask = 1
		shot.world_query.hit_from_inside = true
	shot.aim = aim
	shot.velocity = (aim - from).normalized() * float(row.get("speed", 12.0))
	parent.add_child(shot)
	shot.global_position = from
	SfxScript.rite("fireball", "cast", from, true)
	return shot


## The breath: a cone `radius` long and `arc_degrees` wide down `forward`, burning
## everything standing in it. `origin` is the body's own feet - the ground the cone
## is measured on. Returns the number of bodies it caught.
static func breath(parent: Node3D, origin: Vector3, forward: Vector3, row: Dictionary,
		caster: Node3D) -> int:
	var reach := float(row.get("radius", 0.0))
	var caught := 0
	for victim in bodies(caster):
		if not is_instance_valid(victim) or not (victim is Node3D):
			continue
		if not in_cone(origin, forward, (victim as Node3D).global_position, row):
			continue
		if _behind_cover(caster, origin + Vector3.UP, victim):
			continue
		if wound(victim, float(row.get("damage", 0.0)), caster, forward):
			caught += 1
	if is_instance_valid(parent):
		var flat := Vector3(forward.x, 0.0, forward.z)
		if flat.length_squared() > 0.000001:
			InfernalRites.release(parent, origin, flat, reach, float(row.get("arc_degrees", 50.0)))
	SfxScript.rite("hellfire_breath", "cast", origin, true)
	return caught


## The blast where a fireball lands: everything of `radius` round the point takes
## the spell's damage, and the ground is lit for the beat it takes to read.
## Returns the number of bodies it caught.
static func blast(parent: Node3D, at: Vector3, row: Dictionary, caster: Node3D) -> int:
	var caught := scorch(at, row, caster, row.get("incoming", Vector3.ZERO))
	if is_instance_valid(parent):
		InfernalRites.release(parent, at, row.get("normal", Vector3.UP), float(row.get("radius", 0.0)))
	SfxScript.rite("fireball", "impact", at, true)
	return caught


## One tick of burning ground. A patch is a place, not an explosion: the same wound
## without a bloom, because one that flashed on every tick would read as five
## fireballs. Returns the number of bodies it burned.
static func burn(at: Vector3, row: Dictionary, caster: Node3D) -> int:
	return scorch(at, row, caster)


## Everything of the spell's `radius` round `at`, wounded once.
static func scorch(at: Vector3, row: Dictionary, caster: Node3D, incoming := Vector3.ZERO) -> int:
	var radius := float(row.get("radius", 0.0))
	var caught := 0
	for victim in bodies(caster):
		if not is_instance_valid(victim) or not (victim is Node3D):
			continue
		if not inside((victim as Node3D).global_position, at, radius):
			continue
		if _behind_cover(caster, at + Vector3.UP * 0.12, victim):
			continue
		if wound(victim, float(row.get("damage", 0.0)), caster, incoming):
			caught += 1
	return caught


## Ember rain: burning ground blooms at `at` - the point the target stood on when
## the hand went up - and ticks its damage to whoever is still standing in it.
## `on_tick` is the body's burn.
static func ember_rain(parent: Node3D, at: Vector3, row: Dictionary,
		on_tick: Callable) -> Node3D:
	if not is_instance_valid(parent) or row.is_empty():
		return null
	var patch := Patch.new()
	patch.spell = row
	patch.on_tick = on_tick
	parent.add_child(patch)
	patch.global_position = at
	# The bloom: the ground catching, once, where it caught - and the first tick,
	# burned where the patch actually stands rather than at the node's origin.
	patch.start()
	SfxScript.rite("ember_rain", "impact", at, true)
	return patch


## The held ray: the same `fire_ray.gd` node the Ember Staff's spell spawns, but
## with the caster's own answers. The line is frozen at the point and heading the
## windup was loosed on; the body may walk on and the fire stays where it was.
## `on_tick` is the watcher's own line scorch, handed to the ray as a callable.
static func ray(parent: Node3D, caster: Node3D, origin: Vector3,
		forward: Vector3, row: Dictionary) -> Node3D:
	if not is_instance_valid(parent) or not is_instance_valid(caster) or row.is_empty():
		return null
	var tick := maxf(float(row.get("tick", 0.2)), 0.05)
	var beam := FireRayScript.new()
	beam.name = "DemonFireRay"
	beam.lock_line(origin, forward)
	parent.add_child(beam)
	beam.launch(caster, null, null, float(row.get("damage", 5.0)) / tick,
		float(row.get("duration", 1.2)), tick, float(row.get("range", 14.0)),
		float(row.get("radius", 0.55)), 0.0)
	beam.set_hold_source(func() -> bool:
		return is_instance_valid(caster) and caster.get("alive") != false)
	beam.set_wound_source(func(at_origin: Vector3, direction: Vector3,
			length: float, width: float, amount: float) -> void:
		line_scorch(caster, at_origin, direction, length, width, amount))
	SfxScript.rite("fire_ray", "beam", origin, true)
	return beam


## Everything inside the ray's line: a body's aim point must lie within `radius`
## of the segment (plus the flesh around it) and between the mouth and the wall
## the ray stopped at. One tick, one wound per body; `wound` owns the downed rule,
## the armour and the source family.
static func line_scorch(caster: Node3D, origin: Vector3, direction: Vector3,
		length: float, radius: float, damage: float, cover := false) -> int:
	if direction.length_squared() < 0.000001:
		return 0
	var dir := direction.normalized()
	var caught := 0
	for victim in bodies(caster):
		if not is_instance_valid(victim) or not (victim is Node3D):
			continue
		var point: Vector3 = (victim as Node3D).global_position
		if victim.has_method("get_aim_position"):
			point = victim.get_aim_position()
		var along := (point - origin).dot(dir)
		if along < -radius or along > length + radius:
			continue
		var closest := origin + dir * clampf(along, 0.0, length)
		if point.distance_to(closest) > radius + LINE_BODY_SLACK:
			continue
		if (cover and cover_clips(caster, origin, point)) or _behind_cover(caster, origin, victim):
			continue
		if wound(victim, damage, caster, dir):
			caught += 1
	return caught
